-- Cross-platform (Linux, macOS, Windows) lazy scrollback spool & paged viewer.
--
-- Keeps the active Neovim :terminal buffer lean (small `scrollback`, e.g. 500 lines)
-- while asynchronously spooling raw terminal output to a temp file via libuv (`vim.uv`).
-- Older lines are NEVER loaded into Neovim until the user scrolls up or opens `:TermScrollback`,
-- and even then only a single ~64 KB page is read from disk at a time.

local config = require("terminal_enhancement.config")

local M = {}

local uv = vim.uv or vim.loop

---@class LazySpool
---@field buf integer
---@field term_id string
---@field path string
---@field fd integer|nil
---@field pending string[]
---@field pending_bytes integer
---@field flushing boolean
---@field total_bytes integer
---@field truncated boolean
---@field flush_timer userdata|nil
---@field closed boolean

---@type table<integer, LazySpool>
M.spools = {}

---@type table<integer, table> viewer_buf -> viewer state
M.viewers = {}

local function get_opts()
  local ls = (config.options and config.options.lazy_scrollback) or {}
  return {
    enabled = ls.enabled ~= false,
    live_lines = ls.live_lines or 500,
    page_bytes = ls.page_bytes or (64 * 1024), -- 64 KB per lazy page
    max_bytes = ls.max_bytes or (50 * 1024 * 1024), -- 50 MB hard cap per terminal
    flush_interval_ms = ls.flush_interval_ms or 150,
    flush_threshold_bytes = ls.flush_threshold_bytes or (64 * 1024),
    auto_open_on_top = ls.auto_open_on_top ~= false,
    keep_logs = ls.keep_logs ~= false,
    retention_days = ls.retention_days ~= nil and ls.retention_days or 7,
    strip_ansi_on_write = ls.strip_ansi_on_write ~= false,
    log_dir = ls.log_dir,
  }
end

---Sanitize a string for safe use as a filename on Linux, macOS, and Windows
---@param s string
---@return string
function M._sanitize_filename(s)
  local cleaned = tostring(s or "term"):gsub('[<>:"/\\|%?%*%c%s]+', "_")
  cleaned = cleaned:gsub("^_+", ""):gsub("_+$", "")
  if cleaned == "" then
    cleaned = "term"
  end
  return cleaned:sub(1, 48)
end

---Join path segments cross-platform (works on Windows & POSIX)
---@param ... string
---@return string
local function join_path(...)
  if vim.fs and vim.fs.joinpath then
    return vim.fs.joinpath(...)
  end
  local sep = (vim.fn.has("win32") == 1 or vim.fn.has("win64") == 1) and "\\" or "/"
  return table.concat({ ... }, sep)
end

---Ensure the log directory exists (cross-platform: Linux, macOS, Windows)
---@return string
function M.get_log_dir()
  local opts = get_opts()
  local dir = opts.log_dir or join_path(vim.fn.stdpath("state"), "terminal-enhancement", "logs")
  if vim.fn.isdirectory(dir) == 0 then
    pcall(vim.fn.mkdir, dir, "p")
  end
  return dir
end

---Build a clean `<YYYY-MM-DD>_<buffer_name>.log` filename from a buffer and optional term_id
---@param buf integer
---@param term_id? string
---@return string
function M._log_filename(buf, term_id)
  local raw = ""
  if buf and vim.api.nvim_buf_is_valid(buf) then
    raw = vim.api.nvim_buf_get_name(buf) or ""
  end
  -- Strip `term://` prefix if present (e.g. `term://default` -> `default`)
  raw = raw:gsub("^term://", "")
  if raw == "" then
    raw = term_id or ("terminal_" .. tostring(buf or 0))
  end
  local base = M._sanitize_filename(raw)
  local date = os.date("%Y-%m-%d")
  return string.format("%s_%s.log", date, base)
end

---Strip ANSI escape sequences and normalize CRLF/CR for clean display
---Fast-paths plain text (no ESC / CR bytes) using C memchr via string.find.
---@param text string
---@return string
function M._clean_chunk(text)
  if not text or text == "" then
    return ""
  end
  local s = text
  local has_cr = s:find("\r", 1, true) ~= nil
  if has_cr then
    s = s:gsub("\r\n", "\n")
  end
  if s:find("\27", 1, true) ~= nil then
    s = s
      :gsub("\27%[[0-9;?]*[ -/]*[@-~]", "")
      :gsub("\27%][^\7\27]*[\7]", "")
      :gsub("\27%][^\27]*\27\\", "")
      :gsub("\27%([0-9A-Za-z]", "")
      :gsub("\27[=>]", "")
  end
  if has_cr and s:find("\r", 1, true) ~= nil then
    s = s:gsub("\r", "")
  end
  return s
end

---Format byte count into human-readable string
---@param bytes integer
---@return string
local function format_bytes(bytes)
  if bytes < 1024 then
    return string.format("%d B", bytes)
  elseif bytes < 1024 * 1024 then
    return string.format("%.1f KB", bytes / 1024)
  else
    return string.format("%.1f MB", bytes / (1024 * 1024))
  end
end

local function stop_timer(t)
  if t then
    pcall(function()
      t:stop()
      t:close()
    end)
  end
end

---Flush queued output chunks asynchronously to the spool file
---@param spool LazySpool
---@param cb? fun()
local function flush_spool(spool, cb)
  if not spool or (spool.closed and not spool.close_after_flush) or not spool.fd then
    if cb then cb() end
    return
  end
  if spool.flushing then
    if cb then cb() end
    return
  end
  if #spool.pending == 0 then
    if cb then cb() end
    return
  end

  local payload = table.concat(spool.pending)
  spool.pending = {}
  spool.pending_bytes = 0

  local opts = get_opts()
  if opts.strip_ansi_on_write then
    payload = M._clean_chunk(payload)
  end
  if spool.total_bytes >= opts.max_bytes then
    spool.truncated = true
    if cb then cb() end
    return
  end

  local remaining = opts.max_bytes - spool.total_bytes
  if #payload > remaining then
    payload = payload:sub(1, remaining)
    spool.truncated = true
  end

  spool.flushing = true
  local write_offset = spool.total_bytes
  spool.total_bytes = spool.total_bytes + #payload

  uv.fs_write(spool.fd, payload, write_offset, function(err)
    spool.flushing = false
    if err then
      if spool.close_after_flush then
        local fd = spool.fd
        spool.fd = nil
        if fd then pcall(uv.fs_close, fd) end
        if spool.unlink_after_close and spool.path then
          pcall(uv.fs_unlink, spool.path)
        end
      end
      if cb then vim.schedule(cb) end
      return
    end
    if #spool.pending > 0 and not spool.truncated then
      flush_spool(spool, cb)
    elseif spool.close_after_flush then
      local fd = spool.fd
      spool.fd = nil
      if fd then pcall(uv.fs_close, fd) end
      if spool.unlink_after_close and spool.path then
        pcall(uv.fs_unlink, spool.path)
      end
      if cb then vim.schedule(cb) end
    elseif cb then
      vim.schedule(cb)
    end
  end)
end

local pruned_once = false

---Prune saved `.log` files older than `retention_days` (default from config: 7 days; 0/nil disables pruning).
---Checks YYYY-MM-DD filename prefix first, falling back to file mtime. Never unlinks an actively open spool.
---@param days? integer
---@return integer removed_count
function M.prune_old_logs(days)
  local opts = get_opts()
  local retention = days ~= nil and days or opts.retention_days
  if type(retention) ~= "number" or retention <= 0 then
    return 0
  end

  local dir = M.get_log_dir()
  local handle = uv.fs_scandir(dir)
  if not handle then
    return 0
  end

  local active_paths = {}
  for _, sp in pairs(M.spools) do
    if sp and not sp.closed and sp.path then
      active_paths[sp.path] = true
    end
  end

  local cutoff = os.time() - (retention * 86400)
  local removed = 0

  while true do
    local name, typ = uv.fs_scandir_next(handle)
    if not name then
      break
    end
    if (typ == "file" or typ == nil) and name:match("%.log$") then
      local full = join_path(dir, name)
      if not active_paths[full] then
        local file_ts = nil
        local y, m, d = name:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)_")
        if y and m and d then
          file_ts = os.time({
            year = tonumber(y),
            month = tonumber(m),
            day = tonumber(d),
            hour = 23,
            min = 59,
            sec = 59,
          })
        else
          local st = uv.fs_stat(full)
          file_ts = st and st.mtime and st.mtime.sec or nil
        end

        if file_ts and file_ts < cutoff then
          local ok = pcall(uv.fs_unlink, full)
          if ok then
            removed = removed + 1
          end
        end
      end
    end
  end

  return removed
end

---Create an async disk spool for a terminal buffer
---@param buf integer
---@param term_id? string
---@return LazySpool|nil
function M.attach(buf, term_id)
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return nil
  end
  local opts = get_opts()
  if not opts.enabled then
    return nil
  end
  local features = require("terminal_enhancement.core.features")
  if not features.enabled(buf, "lazy_scrollback") then
    return nil
  end

  if M.spools[buf] and not M.spools[buf].closed then
    return M.spools[buf]
  end

  local dir = M.get_log_dir()
  if not pruned_once then
    pruned_once = true
    vim.schedule(function()
      pcall(M.prune_old_logs)
    end)
  end
  local filename = M._log_filename(buf, term_id)
  local path = join_path(dir, filename)

  -- Avoid clobbering another currently active terminal with the same buffer name
  for other_buf, other_sp in pairs(M.spools) do
    if other_buf ~= buf and not other_sp.closed and other_sp.path == path then
      local stem = filename:gsub("%.log$", "")
      path = join_path(dir, string.format("%s_buf%d.log", stem, buf))
      break
    end
  end

  -- Open with O_CREAT|O_WRONLY|O_TRUNC (0600 / 384). On Windows libuv sets FILE_SHARE_READ|WRITE automatically.
  local fd, err = uv.fs_open(path, "w", 384)
  if not fd or err then
    return nil
  end

  local spool = {
    buf = buf,
    term_id = term_id or ("buf_" .. buf),
    path = path,
    fd = fd,
    pending = {},
    pending_bytes = 0,
    flushing = false,
    total_bytes = 0,
    truncated = false,
    flush_timer = nil,
    closed = false,
    _opts = opts,
  }
  M.spools[buf] = spool

  -- Keep live terminal scrollback lean
  if vim.bo[buf].buftype == "terminal" then
    pcall(vim.api.nvim_set_option_value, "scrollback", opts.live_lines, { buf = buf })
  end

  -- Clean up spool when buffer is wiped
  local group = vim.api.nvim_create_augroup("TermEnhanceLazySpool_" .. buf, { clear = true })
  vim.api.nvim_create_autocmd({ "BufWipeout", "BufDelete" }, {
    group = group,
    buffer = buf,
    once = true,
    callback = function()
      M.detach(buf)
    end,
  })

  -- Optional: when user scrolls up to line 1 in Normal mode, offer/open lazy scrollback
  if opts.auto_open_on_top then
    local last_line = nil
    vim.api.nvim_create_autocmd("CursorMoved", {
      group = group,
      buffer = buf,
      callback = function()
        if vim.api.nvim_get_mode().mode ~= "n" then
          return
        end
        local sp = M.spools[buf]
        if not sp or sp.closed or sp.total_bytes <= 0 then
          return
        end
        local line = vim.api.nvim_win_get_cursor(0)[1]
        local total_lines = vim.api.nvim_buf_line_count(buf)
        -- Only trigger when moving upward INTO line 1 and the spool actually has more data than the live buffer
        if line == 1 and last_line and last_line > 1 and total_lines >= math.max(50, opts.live_lines - 10) then
          local ok_st, st = pcall(uv.fs_stat, sp.path)
          local disk_bytes = (ok_st and st and st.size) or sp.total_bytes
          if disk_bytes > 4096 then
            vim.schedule(function()
              if vim.api.nvim_buf_is_valid(buf) then
                M.open_viewer(buf)
              end
            end)
          end
        end
        last_line = line
      end,
    })
  end

  return spool
end

---Append raw stdout lines from jobstart on_stdout into the async spool (zero sync I/O, reusable timer)
---@param buf integer
---@param data string[]
function M.on_stdout(buf, data)
  local spool = M.spools[buf]
  if not spool or spool.closed or spool.truncated or not data or #data == 0 then
    return
  end

  local opts = spool._opts or get_opts()
  if (spool.total_bytes + spool.pending_bytes) >= opts.max_bytes then
    spool.truncated = true
    return
  end

  -- jobstart on_stdout passes an array of strings split on \n; joining with \n preserves lines
  local chunk = table.concat(data, "\n")
  if chunk == "" then
    return
  end

  table.insert(spool.pending, chunk)
  spool.pending_bytes = spool.pending_bytes + #chunk

  if spool.pending_bytes >= opts.flush_threshold_bytes then
    flush_spool(spool)
    return
  end

  -- Reuse a single libuv timer handle per spool (zero per-debounce timer allocation/close churn)
  if not spool.flush_timer then
    spool.flush_timer = uv.new_timer()
  end
  if spool.flush_timer and not spool._timer_armed then
    spool._timer_armed = true
    spool.flush_timer:start(opts.flush_interval_ms, 0, function()
      spool._timer_armed = false
      flush_spool(spool)
    end)
  end
end

---Get the log file path for a terminal buffer
---@param buf? integer
---@return string|nil
function M.get_log_path(buf)
  local features = require("terminal_enhancement.core.features")
  local target_buf = features.resolve_term_buf(buf)
  if not target_buf then
    return nil
  end
  local spool = M.spools[target_buf]
  return spool and spool.path or nil
end

---Close a terminal's log spool (flushes remaining bytes, closes fd cleanly on Windows,
---and keeps `<buffer_name>.log` on disk when `keep_logs = true`)
---@param buf integer
---@param force_delete? boolean
function M.detach(buf, force_delete)
  local spool = M.spools[buf]
  if not spool then
    return
  end
  M.spools[buf] = nil
  stop_timer(spool.flush_timer)
  spool.flush_timer = nil

  local opts = get_opts()
  local should_unlink = (force_delete or not opts.keep_logs)

  -- If an async write is currently in flight, defer closing the fd until it completes
  -- so we never race with fs_write (prevents EBADF & dropped tail bytes on fast-exiting commands).
  if spool.flushing and spool.fd then
    spool.closed = true
    spool.close_after_flush = true
    spool.unlink_after_close = should_unlink
    pcall(vim.api.nvim_del_augroup_by_name, "TermEnhanceLazySpool_" .. buf)
    return
  end

  -- Synchronously flush any remaining queued bytes before closing so the tail of the log isn't lost
  if spool.fd and #spool.pending > 0 and not spool.truncated then
    local payload = table.concat(spool.pending)
    if opts.strip_ansi_on_write then
      payload = M._clean_chunk(payload)
    end
    local remaining = opts.max_bytes - spool.total_bytes
    if remaining > 0 then
      if #payload > remaining then
        payload = payload:sub(1, remaining)
      end
      pcall(uv.fs_write, spool.fd, payload, spool.total_bytes)
      spool.total_bytes = spool.total_bytes + #payload
    end
  end

  spool.closed = true
  spool.pending = {}
  spool.pending_bytes = 0

  pcall(vim.api.nvim_del_augroup_by_name, "TermEnhanceLazySpool_" .. buf)

  local fd = spool.fd
  local path = spool.path
  spool.fd = nil

  if fd then
    pcall(uv.fs_close, fd)
  end

  if should_unlink and path and path ~= "" then
    pcall(uv.fs_unlink, path)
  end
end

---Clean up all open spools (called on VimLeavePre)
function M.cleanup_all()
  local bufs = {}
  for buf, _ in pairs(M.spools) do
    table.insert(bufs, buf)
  end
  for _, buf in ipairs(bufs) do
    M.detach(buf)
  end
end

---Read a single byte-range page from a spool file on disk (never loads entire file)
---@param path string
---@param offset integer 0-based byte offset
---@param length integer max bytes to read
---@return string[] lines, integer actual_start, integer actual_end, integer file_size
function M.read_page(path, offset, length)
  local st = uv.fs_stat(path)
  local file_size = (st and st.size) or 0
  if file_size <= 0 then
    return { "(scrollback is empty)" }, 0, 0, 0
  end

  local read_len = math.max(1024, length or (64 * 1024))
  local start_off = math.max(0, math.min(offset or 0, math.max(0, file_size - 1)))
  local to_read = math.min(read_len, file_size - start_off)
  if to_read <= 0 then
    start_off = math.max(0, file_size - read_len)
    to_read = file_size - start_off
  end

  local fd, err = uv.fs_open(path, "r", 438)
  if not fd or err then
    return { "(unable to read scrollback spool)" }, start_off, start_off, file_size
  end

  local raw = uv.fs_read(fd, to_read, start_off) or ""
  pcall(uv.fs_close, fd)

  local actual_start = start_off
  local actual_end = start_off + #raw

  -- Align to newline boundaries when starting in the middle of the file so we don't show a half-cut first line
  if actual_start > 0 then
    local first_nl = raw:find("\n", 1, true)
    if first_nl and first_nl < #raw then
      raw = raw:sub(first_nl + 1)
      actual_start = actual_start + first_nl
    end
  end

  local cleaned = M._clean_chunk(raw)
  local lines = vim.split(cleaned, "\n", { plain = true })
  return lines, actual_start, actual_end, file_size
end

---Render a specific byte offset page into the lazy scrollback viewer buffer
---@param vbuf integer
---@param vwin integer
---@param offset integer
---@param jump_pos? "top"|"bottom"
local function render_viewer_page(vbuf, vwin, offset, jump_pos)
  local vst = M.viewers[vbuf]
  if not vst or not vim.api.nvim_buf_is_valid(vbuf) then
    return
  end

  local lines, a_start, a_end, fsize = M.read_page(vst.path, offset, vst.page_bytes)
  vst.page_start = a_start
  vst.page_end = a_end
  vst.file_size = fsize

  local pct_start = fsize > 0 and math.floor((a_start / fsize) * 100) or 0
  local pct_end = fsize > 0 and math.floor((a_end / fsize) * 100) or 100
  local has_older = a_start > 0
  local has_newer = a_end < fsize

  local display = {}
  if has_older then
    table.insert(display, string.format("─── ▲ [OLDER OUTPUT ON DISK: press '[' or scroll up] (%s before this page) ───", format_bytes(a_start)))
  end
  for _, l in ipairs(lines) do
    table.insert(display, l)
  end
  if has_newer then
    table.insert(display, string.format("─── ▼ [NEWER OUTPUT ON DISK: press ']' or scroll down] (%s after this page) ───", format_bytes(fsize - a_end)))
  end

  vim.bo[vbuf].modifiable = true
  vim.api.nvim_buf_set_lines(vbuf, 0, -1, false, display)
  vim.bo[vbuf].modifiable = false

  if vwin and vim.api.nvim_win_is_valid(vwin) then
    local cfg = vim.api.nvim_win_get_config(vwin)
    if cfg.relative and cfg.relative ~= "" then
      local fname = vim.fn.fnamemodify(vst.path, ":t")
      local title = string.format(
        " %s (%d%%–%d%% of %s • %d lines loaded) ",
        fname, pct_start, pct_end, format_bytes(fsize), #lines
      )
      local footer = " [ / <C-b>: Older │ ] / <C-f>: Newer │ gg: Start │ G: Latest │ q: Back to Live "
      pcall(vim.api.nvim_win_set_config, vwin, {
        title = title,
        title_pos = "center",
        footer = footer,
        footer_pos = "center",
      })
    end

    local target_line = (jump_pos == "top") and (has_older and 2 or 1) or math.max(1, #display - (has_newer and 1 or 0))
    pcall(vim.api.nvim_win_set_cursor, vwin, { math.min(target_line, #display), 0 })
  end
end

---Open the lazy paged viewer on any log file path (never loads the entire file into memory)
---@param path string
---@param label? string
---@param term_buf? integer
function M.open_log_file(path, label, term_buf)
  if not path or path == "" or not uv.fs_stat(path) then
    vim.notify("[TermEnhance] Terminal log file not found: " .. tostring(path), vim.log.levels.WARN)
    return nil
  end

  local opts = get_opts()
  local st = uv.fs_stat(path)
  local fsize = (st and st.size) or 0
  local start_off = math.max(0, fsize - opts.page_bytes)

  local vbuf = vim.api.nvim_create_buf(false, true)
  vim.bo[vbuf].buftype = "nofile"
  vim.bo[vbuf].bufhidden = "wipe"
  vim.bo[vbuf].swapfile = false
  vim.bo[vbuf].filetype = "terminal_scrollback"

  local cols = vim.o.columns
  local rows = vim.o.lines - vim.o.cmdheight
  local width = math.floor(cols * 0.90)
  local height = math.floor(rows * 0.85)
  local row = math.max(1, math.floor((rows - height) / 2))
  local col = math.max(1, math.floor((cols - width) / 2))

  local vwin = vim.api.nvim_open_win(vbuf, true, {
    relative = "editor",
    width = width,
    height = height,
    row = row,
    col = col,
    style = "minimal",
    border = "rounded",
    title = " Lazy Scrollback ",
    title_pos = "center",
    zindex = 55,
  })
  vim.wo[vwin].wrap = false
  vim.wo[vwin].number = false
  vim.wo[vwin].cursorline = true

  M.viewers[vbuf] = {
    term_buf = term_buf,
    term_id = label or vim.fn.fnamemodify(path, ":t"),
    path = path,
    page_bytes = opts.page_bytes,
    page_start = start_off,
    page_end = fsize,
    file_size = fsize,
    win = vwin,
  }

  render_viewer_page(vbuf, vwin, start_off, "bottom")

  local function close_viewer()
    M.viewers[vbuf] = nil
    if vim.api.nvim_win_is_valid(vwin) then
      pcall(vim.api.nvim_win_close, vwin, true)
    end
  end

  local function page_older()
    local vst = M.viewers[vbuf]
    if not vst or vst.page_start <= 0 then
      vim.notify("[TermEnhance] Already at the beginning of log.", vim.log.levels.INFO)
      return
    end
    local prev_off = math.max(0, vst.page_start - vst.page_bytes)
    render_viewer_page(vbuf, vwin, prev_off, "bottom")
  end

  local function page_newer()
    local vst = M.viewers[vbuf]
    if not vst then return end
    local cur_st = uv.fs_stat(vst.path)
    local cur_size = (cur_st and cur_st.size) or vst.file_size
    if vst.page_end >= cur_size then
      vim.notify("[TermEnhance] Already at the latest output.", vim.log.levels.INFO)
      return
    end
    local next_off = math.min(math.max(0, cur_size - vst.page_bytes), vst.page_end)
    render_viewer_page(vbuf, vwin, next_off, "top")
  end

  local map_opts = { buffer = vbuf, silent = true, noremap = true }
  vim.keymap.set("n", "q", close_viewer, map_opts)
  vim.keymap.set("n", "<Esc>", close_viewer, map_opts)
  vim.keymap.set("n", "[", page_older, map_opts)
  vim.keymap.set("n", "<C-b>", page_older, map_opts)
  vim.keymap.set("n", "]", page_newer, map_opts)
  vim.keymap.set("n", "<C-f>", page_newer, map_opts)
  vim.keymap.set("n", "gg", function()
    render_viewer_page(vbuf, vwin, 0, "top")
  end, map_opts)
  vim.keymap.set("n", "G", function()
    local vst = M.viewers[vbuf]
    if not vst then return end
    local cur_st = uv.fs_stat(vst.path)
    local cur_size = (cur_st and cur_st.size) or 0
    render_viewer_page(vbuf, vwin, math.max(0, cur_size - vst.page_bytes), "bottom")
  end, map_opts)

  -- Seamless auto-paging when scrolling to the top/bottom sentinel line
  local vgroup = vim.api.nvim_create_augroup("TermEnhanceLazyViewer_" .. vbuf, { clear = true })
  vim.api.nvim_create_autocmd("CursorMoved", {
    group = vgroup,
    buffer = vbuf,
    callback = function()
      local vst = M.viewers[vbuf]
      if not vst or not vim.api.nvim_win_is_valid(vwin) then
        return
      end
      local cur_line = vim.api.nvim_win_get_cursor(vwin)[1]
      local line_count = vim.api.nvim_buf_line_count(vbuf)
      if cur_line == 1 and vst.page_start > 0 then
        page_older()
      elseif cur_line == line_count and vst.page_end < vst.file_size then
        page_newer()
      end
    end,
  })

  vim.api.nvim_create_autocmd("BufWipeout", {
    group = vgroup,
    buffer = vbuf,
    once = true,
    callback = function()
      M.viewers[vbuf] = nil
      pcall(vim.api.nvim_del_augroup_by_name, "TermEnhanceLazyViewer_" .. vbuf)
    end,
  })
  return vwin, vbuf
end

---List all saved `<buffer_name>.log` files in the terminal log directory
---@return string[] filenames
function M.list_logs()
  local dir = M.get_log_dir()
  local handle = uv.fs_scandir(dir)
  if not handle then
    return {}
  end
  local files = {}
  while true do
    local name, typ = uv.fs_scandir_next(handle)
    if not name then break end
    if (typ == "file" or typ == nil) and name:match("%.log$") then
      table.insert(files, name)
    end
  end
  table.sort(files, function(a, b) return a > b end)
  return files
end

---Open the lazy paged scrollback viewer for a terminal buffer or saved log filename
---@param buf_or_name? integer|string
function M.open_viewer(buf_or_name)
  -- Allow opening a saved `<buffer_name>.log` directly by filename or path
  if type(buf_or_name) == "string" and buf_or_name ~= "" then
    if uv.fs_stat(buf_or_name) then
      return M.open_log_file(buf_or_name)
    end
    local candidate = join_path(M.get_log_dir(), buf_or_name:match("%.log$") and buf_or_name or (buf_or_name .. ".log"))
    if uv.fs_stat(candidate) then
      return M.open_log_file(candidate)
    end
  end

  local features = require("terminal_enhancement.core.features")
  local target_buf = features.resolve_term_buf(buf_or_name)
  if not target_buf then
    vim.notify("[TermEnhance] No active terminal buffer found for scrollback.", vim.log.levels.WARN)
    return nil
  end

  local spool = M.spools[target_buf]
  if not spool or spool.closed then
    vim.notify("[TermEnhance] No lazy scrollback log attached to this terminal.", vim.log.levels.INFO)
    return nil
  end

  -- Flush any buffered bytes first, then open viewer showing the latest page
  flush_spool(spool, function()
    M.open_log_file(spool.path, spool.term_id, target_buf)
  end)
end

-- Ensure all temp spool files are cleaned up on Neovim exit (including Windows)
vim.api.nvim_create_autocmd("VimLeavePre", {
  group = vim.api.nvim_create_augroup("TermEnhanceLazyScrollbackCleanup", { clear = true }),
  callback = function()
    M.cleanup_all()
  end,
})

return M
