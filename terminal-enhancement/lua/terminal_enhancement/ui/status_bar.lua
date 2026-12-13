local process = require("terminal_enhancement.core.process")
local config = require("terminal_enhancement.config")

local M = {}

---Store metadata per terminal buffer { cmd: string, duration: string, pid: number, shell: string, name: string }
local term_status_cache = {}

---Resolve the internal name/ID of a terminal instance
---@param buf integer
---@return string
local function get_internal_name(buf)
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return string.format("buf_%d", buf or 0)
  end

  local term_mod = package.loaded["terminal_enhancement.core.terminal"]
  if term_mod and term_mod.instances then
    for id, inst in pairs(term_mod.instances) do
      if inst and inst.buf == buf then
        return inst.id or tostring(id)
      end
    end
  end

  return string.format("buf_%d", buf)
end

---Resolve the Neovim buffer name for a terminal buffer
---@param buf integer
---@return string
local function get_buffer_name(buf)
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return ""
  end

  local raw = vim.api.nvim_buf_get_name(buf)
  if raw and raw ~= "" then
    if #raw > 40 then
      local shortened = vim.fn.pathshorten(raw)
      if #shortened <= 40 then
        return shortened
      end
      return raw:sub(1, 18) .. "..." .. raw:sub(-18)
    end
    return raw
  end

  local bname = vim.fn.bufname(buf)
  if bname and bname ~= "" then
    if #bname > 40 then
      return bname:sub(1, 18) .. "..." .. bname:sub(-18)
    end
    return bname
  end

  return string.format("term://%d", buf)
end

---Resolve a clean, human-readable buffer name for a terminal buffer
---@param buf integer
---@return string
local function get_buffer_display_name(buf)
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return "term"
  end

  -- 1. Check if terminal instance is registered with a custom ID or title
  local term_mod = package.loaded["terminal_enhancement.core.terminal"]
  if term_mod and term_mod.instances then
    for id, inst in pairs(term_mod.instances) do
      if inst and inst.buf == buf then
        if inst.title and inst.title ~= "" then
          local clean = inst.title:gsub("^%s*⚡%s*", ""):gsub("^%s+", ""):gsub("%s+$", "")
          if clean ~= "" then
            return clean
          end
        elseif inst.id and inst.id ~= "" then
          return inst.id
        end
      end
    end
  end

  -- 2. Check buffer-local terminal title variables set by terminal emulator
  local ok, b_title = pcall(function()
    return vim.b[buf].term_title
      or vim.b[buf].terminal_title
      or vim.b[buf].terminal_name
  end)
  if ok and b_title and type(b_title) == "string" and b_title ~= "" then
    local clean = b_title:gsub("[\r\n]", ""):gsub("%z", ""):gsub("^%s+", ""):gsub("%s+$", "")
    if clean ~= "" then
      -- If title is long (e.g. user@host: ~/path), extract base or last section
      if #clean > 30 then
        clean = clean:match("([^:/~]+)$") or clean:sub(1, 27) .. "..."
      end
      return clean
    end
  end

  -- 3. Parse Neovim's internal buffer name: term://<path>//<pid>:<cmd>
  local raw_name = vim.api.nvim_buf_get_name(buf)
  if raw_name and raw_name ~= "" then
    local term_cmd = raw_name:match("//%d+:(.+)$")
    if term_cmd and term_cmd ~= "" then
      local base_cmd = vim.fn.fnamemodify(term_cmd, ":t")
      if base_cmd and base_cmd ~= "" then
        return base_cmd
      end
      return term_cmd
    end

    local term_tail = raw_name:match("([^:/]+)$")
    if term_tail and term_tail ~= "" and not term_tail:match("^term://") then
      return term_tail
    end

    local b_short = vim.fn.fnamemodify(raw_name, ":t")
    if b_short ~= "" and not b_short:match("^term://") then
      return b_short
    end
  end

  return string.format("term-%d", buf)
end

---Resolve the current working directory for a terminal buffer
---@param buf integer
---@return string
local function get_terminal_directory(buf)
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return ""
  end

  local cwd = vim.fn.getcwd()
  if cwd and cwd ~= "" then
    local pretty_dir = vim.fn.fnamemodify(cwd, ":~")
    if #pretty_dir > 32 then
      local shortened = vim.fn.pathshorten(pretty_dir)
      if #shortened <= 32 then
        return shortened
      end
      return pretty_dir:sub(1, 14) .. "..." .. pretty_dir:sub(-14)
    end
    return pretty_dir
  end
  return ""
end

---Escape literal `%` characters so Neovim statusline/winbar never misparses command text
---@param s string
---@return string
local function escape_stl(s)
  return (tostring(s or ""):gsub("%%", "%%%%"))
end

---Extract the command typed at a shell prompt line (bash, zsh, fish, PowerShell, cmd.exe)
---@param line string
---@return string|nil
function M._extract_prompt_command(line)
  if type(line) ~= "string" or line == "" then
    return nil
  end
  local trimmed = vim.trim(line)
  if trimmed == "" then
    return nil
  end

  -- PowerShell prompt: `PS C:\Users\pk> dir /s`
  local ps_cmd = trimmed:match("^PS%s+[^>]*>%s*(.+)$")
  if ps_cmd then
    ps_cmd = vim.trim(ps_cmd)
    return ps_cmd ~= "" and ps_cmd or nil
  end

  -- Windows cmd.exe prompt: `C:\Users\pk> dir /s`
  local cmd_exe = trimmed:match("^[A-Za-z]:\\[^>]*>%s*(.+)$")
  if cmd_exe then
    cmd_exe = vim.trim(cmd_exe)
    return cmd_exe ~= "" and cmd_exe or nil
  end

  -- POSIX / Starship / Fish / Oh-My-Zsh prompts:
  -- e.g. `user@host:~/proj$ find /`, `❯ git status`, `➜  proj git:(main) cargo test`, `% ls`
  for _, sym in ipairs({ "❯", "➜", "λ", "%$", "#", "%%", ">" }) do
    local prefix, rest = trimmed:match("^(.-)" .. sym .. "%s+(.+)$")
    if prefix ~= nil and rest and #prefix <= 80 then
      local cleaned = vim.trim(rest)
      if cleaned ~= "" then
        return cleaned
      end
    end
  end

  return nil
end

---Format the top breadcrumb string for split/normal terminal windows (static winbar, zero per-redraw eval)
---@param buf integer
---@return string
function M.render_breadcrumb(buf)
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return ""
  end

  local bc_opts = (config.options and config.options.command_breadcrumb) or {}
  if bc_opts.enabled == false then
    return ""
  end

  local max_len = bc_opts.max_length or 60
  local cache = term_status_cache[buf] or {}
  local cwd = escape_stl(cache.cwd or get_terminal_directory(buf))
  local last_cmd = cache.cmd or ""
  local duration = escape_stl(cache.duration or "")
  local name = escape_stl(cache.internal_name or get_internal_name(buf))

  local parts = {}
  table.insert(parts, string.format(" %%#Keyword#󰆍 %s%%#StatusLine#", name))
  if cwd ~= "" then
    table.insert(parts, string.format(" %%#Comment#› %%#Directory#📁 %s%%#StatusLine#", cwd))
  end

  if last_cmd ~= "" then
    local c = last_cmd:gsub("\n.*$", ""):gsub("^%s+", ""):gsub("%s+$", "")
    if #c > max_len then
      c = c:sub(1, max_len - 3) .. "..."
    end
    table.insert(parts, string.format(" %%#Comment#› %%#Title#⚡ %s%%#StatusLine#", escape_stl(c)))
  end

  if duration ~= "" then
    table.insert(parts, string.format(" %%#DiagnosticInfo#⏱️ %s%%#StatusLine#", duration))
  end

  return table.concat(parts) .. " "
end

---Format the top title breadcrumb for floating terminal windows
---@param buf integer
---@return string|nil
function M.render_float_title(buf)
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return nil
  end

  local bc_opts = (config.options and config.options.command_breadcrumb) or {}
  if bc_opts.enabled == false then
    return nil
  end

  local max_len = bc_opts.max_length or 60
  local cache = term_status_cache[buf] or {}
  local last_cmd = cache.cmd or ""
  local duration = cache.duration or ""
  local name = cache.internal_name or get_internal_name(buf)
  local cwd = cache.cwd or get_terminal_directory(buf)

  if last_cmd ~= "" then
    local c = last_cmd:gsub("\n.*$", ""):gsub("^%s+", ""):gsub("%s+$", "")
    if #c > max_len then
      c = c:sub(1, max_len - 3) .. "..."
    end
    local dur_part = duration ~= "" and ("  ⏱️ " .. duration) or ""
    local cwd_part = cwd ~= "" and (" 📁 " .. cwd .. " ›") or ""
    return string.format(" 󰆍 %s ›%s ⚡ %s%s ", name, cwd_part, c, dur_part)
  end

  return nil
end

---Capture the command on the current cursor line (called on <CR> in terminal mode)
---@param buf integer
---@param line string
function M.record_typed_line(buf, line)
  local bc_opts = (config.options and config.options.command_breadcrumb) or {}
  if bc_opts.enabled == false or bc_opts.capture_typed == false then
    return
  end
  local cmd = M._extract_prompt_command(line)
  if cmd then
    M.record_command(buf, cmd)
  end
end

---Format a clean lower status bar string for a terminal window/buffer
---@param buf integer
---@return string
function M.render(buf)
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return ""
  end

  local cache = term_status_cache[buf] or {}
  local internal_name = escape_stl(cache.internal_name or get_internal_name(buf))
  local buf_name = escape_stl(cache.buf_name or get_buffer_name(buf))
  local shell = escape_stl(cache.shell or "term")
  local cwd = escape_stl(cache.cwd or get_terminal_directory(buf))
  local pid = cache.pid
  local last_cmd = cache.cmd or ""
  local duration = escape_stl(cache.duration or "")

  -- Clean and truncate command if needed
  if last_cmd ~= "" then
    local c = last_cmd:gsub("\n.*$", ""):gsub("^%s+", ""):gsub("%s+$", "")
    if #c > 45 then
      c = c:sub(1, 42) .. "..."
    end
    last_cmd = " ⚡ " .. escape_stl(c)
  end

  local dur_badge = (duration ~= "") and string.format(" %%#DiagnosticInfo#⏱️ %s%%#StatusLine#", duration) or ""
  local pid_str = pid and string.format(" %%#Comment#(PID %d)%%#StatusLine#", pid) or ""
  local cwd_str = (cwd ~= "") and string.format(" %%#Directory#📁 %s%%#StatusLine#", cwd) or ""
  local buf_badge = string.format("%%#Keyword# [ID: %s • Name: %s #%d • %s]%%#StatusLine#", internal_name, buf_name, buf, shell)
  local mode = vim.api.nvim_get_mode().mode
  local mode_str = (mode == "t") and "%#DiagnosticOk#🟢 TERMINAL%#StatusLine#" or "%#Comment#⚪ NORMAL%#StatusLine#"

  return string.format(
    "%s%s%%#Title#%s%%#StatusLine#%s%s %%=%s ",
    buf_badge, cwd_str, last_cmd, dur_badge, pid_str, mode_str
  )
end

---Format a clean string for floating window border footer (zero collision with Lualine/global statusline)
---@param buf integer
---@return string
function M.render_float_footer(buf)
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return ""
  end

  local cache = term_status_cache[buf] or {}
  local internal_name = cache.internal_name or get_internal_name(buf)
  local buf_name = cache.buf_name or get_buffer_name(buf)
  local shell = cache.shell or "term"
  local cwd = cache.cwd or get_terminal_directory(buf)
  local pid = cache.pid
  local last_cmd = cache.cmd or ""
  local duration = cache.duration or ""

  local cmd_str = ""
  if last_cmd ~= "" then
    local c = last_cmd:gsub("\n.*$", ""):gsub("^%s+", ""):gsub("%s+$", "")
    if #c > 35 then
      c = c:sub(1, 32) .. "..."
    end
    cmd_str = " ⚡ " .. c
  end

  local dur_str = (duration ~= "") and (" ⏱️ " .. duration) or ""
  local pid_str = pid and string.format(" (PID %d)", pid) or ""
  local cwd_str = (cwd ~= "") and (" 📁 " .. cwd) or ""
  local mode = vim.api.nvim_get_mode().mode
  local mode_icon = (mode == "t") and "🟢" or "⚪"

  return string.format(" %s [ID: %s • Name: %s #%d • %s]%s%s%s%s ",
    mode_icon, internal_name, buf_name, buf, shell, cwd_str, cmd_str, dur_str, pid_str)
end

---Rendered statusline cache: { [buf] = { mode = string, str = string } }
---Statusline exprs are re-evaluated on EVERY redraw (very frequent under heavy
---terminal output), so only rebuild when the mode or cached metadata changes.
local render_cache = {}

---Evaluated dynamically by Neovim on statusline/winbar redraws
---@return string
function M.draw()
  local win = vim.g.statusline_winid or vim.api.nvim_get_current_win()
  if not win or not vim.api.nvim_win_is_valid(win) then
    return ""
  end
  local buf = vim.api.nvim_win_get_buf(win)
  local mode = vim.api.nvim_get_mode().mode
  local c = render_cache[buf]
  if c and c.mode == mode then
    return c.str
  end
  local str = M.render(buf)
  render_cache[buf] = { mode = mode, str = str }
  return str
end

---Track last applied winbar/statusline/float config per window so identical values skip redundant redraws
local last_applied = {} -- win -> { mode, statusline, winbar, footer, title }

---Update the lower status bar / footer of a window (instant, flicker-free, diffed)
---@param win integer
---@param buf integer
function M.update_window(win, buf)
  if not win or not vim.api.nvim_win_is_valid(win) or not buf or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  render_cache[buf] = nil

  local prev = last_applied[win]
  local status_opts = config.options.status_bar or config.options.sticky_scroll or {}
  if status_opts.enabled == false or not require("terminal_enhancement.core.features").enabled(buf, "status_bar") then
    if not prev or prev.disabled ~= true or prev.buf ~= buf then
      pcall(vim.api.nvim_set_option_value, "statusline", "", { win = win })
      pcall(vim.api.nvim_set_option_value, "winbar", "", { win = win })
      local cfg = vim.api.nvim_win_get_config(win)
      if cfg.relative and cfg.relative ~= "" then
        pcall(vim.api.nvim_win_set_config, win, { footer = "" })
      end
      last_applied[win] = { buf = buf, disabled = true }
    end
    return
  end

  local cfg = vim.api.nvim_win_get_config(win)
  if cfg.relative and cfg.relative ~= "" then
    -- Floating Window: render top command breadcrumb in title + status in border footer
    local footer_text = M.render_float_footer(buf)
    local title_bc = M.render_float_title(buf) or ""
    if prev and prev.buf == buf and prev.is_float and prev.footer == footer_text and prev.title == title_bc then
      return
    end
    local win_cfg = {
      footer = footer_text,
      footer_pos = "left",
    }
    if title_bc ~= "" then
      win_cfg.title = title_bc
      win_cfg.title_pos = "left"
    end
    pcall(vim.api.nvim_win_set_config, win, win_cfg)
    if not prev or prev.winbar ~= "" then
      pcall(vim.api.nvim_set_option_value, "winbar", "", { win = win })
    end
    last_applied[win] = {
      buf = buf,
      is_float = true,
      footer = footer_text,
      title = title_bc,
      winbar = "",
    }
  else
    -- Split / Normal Window: pre-rendered static winbar (top command breadcrumb) + statusline
    -- (ZERO per-redraw Lua evals under heavy log output)
    local rendered = M.render(buf)
    local bc = M.render_breadcrumb(buf)
    local target_winbar = bc ~= "" and bc or (vim.o.laststatus == 3 and rendered or nil)
    if prev and prev.buf == buf and not prev.is_float and prev.statusline == rendered and prev.winbar == target_winbar then
      return
    end
    if not prev or prev.statusline ~= rendered then
      pcall(vim.api.nvim_set_option_value, "statusline", rendered, { win = win })
    end
    if target_winbar ~= nil and (not prev or prev.winbar ~= target_winbar) then
      pcall(vim.api.nvim_set_option_value, "winbar", target_winbar, { win = win })
    end
    last_applied[win] = {
      buf = buf,
      is_float = false,
      statusline = rendered,
      winbar = target_winbar,
    }
  end
end

---Update all windows showing this buffer
---@param buf integer
function M.update_buffer(buf)
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return
  end

  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == buf then
      M.update_window(win, buf)
    end
  end
end

---Record newly executed command and update status bar instantly
---@param bufnr integer
---@param cmd string
---@param duration? string
function M.record_command(bufnr, cmd, duration)
  if not bufnr or not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end

  local clean_cmd = cmd and vim.trim(cmd:gsub("\n.*$", "")) or ""
  term_status_cache[bufnr] = term_status_cache[bufnr] or {}
  term_status_cache[bufnr].cmd = clean_cmd
  if duration then
    term_status_cache[bufnr].duration = duration
  end
  term_status_cache[bufnr].pid = process.get_terminal_pid(bufnr)
  term_status_cache[bufnr].shell = process.detect_shell_type(bufnr)
  term_status_cache[bufnr].internal_name = get_internal_name(bufnr)
  term_status_cache[bufnr].buf_name = get_buffer_name(bufnr)
  term_status_cache[bufnr].cwd = get_terminal_directory(bufnr)
  term_status_cache[bufnr].name = get_buffer_display_name(bufnr)

  M.update_buffer(bufnr)
end

---Update duration for a buffer
---@param buf integer
---@param duration string
function M.record_duration(buf, duration)
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return
  end

  term_status_cache[buf] = term_status_cache[buf] or {}
  term_status_cache[buf].duration = duration
  term_status_cache[buf].internal_name = get_internal_name(buf)
  term_status_cache[buf].buf_name = get_buffer_name(buf)
  term_status_cache[buf].cwd = get_terminal_directory(buf)
  term_status_cache[buf].name = get_buffer_display_name(buf)

  M.update_buffer(buf)
end

---Track attached status bar augroups per buffer: { [buf] = { [win] = group_name } }
local attached_groups = {}

---Attach lower status bar to a terminal window (with WinClosed & BufWipeout cleanup; zero leaked augroups)
---@param buf integer
---@param win integer
function M.attach(buf, win)
  if not vim.api.nvim_buf_is_valid(buf) or not vim.api.nvim_win_is_valid(win) then
    return
  end

  if not require("terminal_enhancement.core.features").is_enabled(buf) then
    return
  end

  -- Seed status cache once so repeated renders avoid getcwd()/pathshorten()/pairs(instances)
  if not term_status_cache[buf] then
    term_status_cache[buf] = {
      pid = process.get_terminal_pid(buf),
      shell = process.detect_shell_type(buf),
      internal_name = get_internal_name(buf),
      buf_name = get_buffer_name(buf),
      cwd = get_terminal_directory(buf),
      name = get_buffer_display_name(buf),
    }
  end

  -- Initial fast render and clearing of sticky winbar
  M.update_window(win, buf)

  -- Minimalist event group: ONLY on focus / terminal mode transitions, ZERO overhead on scroll or typing
  local group_name = "TermEnhanceStatusBar_" .. buf .. "_" .. win
  local group = vim.api.nvim_create_augroup(group_name, { clear = true })
  attached_groups[buf] = attached_groups[buf] or {}
  attached_groups[buf][win] = group_name

  local function on_event()
    if not require("terminal_enhancement.core.features").is_enabled(buf) then
      M.detach(buf, win)
      return
    end
    if vim.api.nvim_win_is_valid(win) and vim.api.nvim_buf_is_valid(buf) then
      M.update_window(win, buf)
    else
      M.detach(buf, win)
    end
  end

  vim.api.nvim_create_autocmd({ "BufEnter", "TermEnter", "TermLeave" }, {
    group = group,
    buffer = buf,
    callback = on_event,
  })

  -- Only react to terminal mode entry/exit (ignore irrelevant n<->v/c transitions)
  vim.api.nvim_create_autocmd("ModeChanged", {
    group = group,
    pattern = { "*:t", "t:*" },
    callback = function()
      if vim.api.nvim_get_current_buf() == buf then
        on_event()
      end
    end,
  })

  vim.api.nvim_create_autocmd("WinClosed", {
    group = group,
    pattern = tostring(win),
    once = true,
    callback = function()
      M.detach(buf, win)
    end,
  })

  vim.api.nvim_create_autocmd("BufWipeout", {
    group = group,
    buffer = buf,
    once = true,
    callback = function()
      M.detach(buf, win)
      term_status_cache[buf] = nil
      attached_groups[buf] = nil
      render_cache[buf] = nil
    end,
  })
end

---Detach lower status bar and its autocmds from a specific terminal window
---@param buf integer
---@param win integer
function M.detach(buf, win)
  local group_name = "TermEnhanceStatusBar_" .. tostring(buf) .. "_" .. tostring(win)
  pcall(vim.api.nvim_del_augroup_by_name, group_name)
  if attached_groups[buf] then
    attached_groups[buf][win] = nil
  end
  if win then
    last_applied[win] = nil
  end
  render_cache[buf] = nil

  if win and vim.api.nvim_win_is_valid(win) then
    pcall(vim.api.nvim_set_option_value, "statusline", "", { win = win })
    pcall(vim.api.nvim_set_option_value, "winbar", "", { win = win })
    local cfg = vim.api.nvim_win_get_config(win)
    if cfg.relative and cfg.relative ~= "" then
      pcall(vim.api.nvim_win_set_config, win, { footer = "" })
    end
  end
end

---Detach lower status bar from all windows displaying this terminal buffer
---@param buf integer
function M.detach_buffer(buf)
  local seen = {}
  if attached_groups[buf] then
    for win, _ in pairs(attached_groups[buf]) do
      seen[win] = true
      M.detach(buf, win)
    end
    attached_groups[buf] = nil
  end
  if buf and vim.api.nvim_buf_is_valid(buf) then
    for _, win in ipairs(vim.fn.win_findbuf(buf)) do
      if not seen[win] then
        M.detach(buf, win)
      end
    end
  end
  render_cache[buf] = nil
end

---Toggle lower status bar on or off
function M.toggle()
  config.options.status_bar = config.options.status_bar or {}
  config.options.status_bar.enabled = not (config.options.status_bar.enabled ~= false)
  local state = config.options.status_bar.enabled and "ENABLED" or "DISABLED"
  local features = require("terminal_enhancement.core.features")

  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_is_valid(win) then
      local b = vim.api.nvim_win_get_buf(win)
      if vim.api.nvim_buf_is_valid(b)
        and (vim.bo[b].buftype == "terminal" or vim.bo[b].filetype:match("terminal"))
        and features.is_enabled(b) then
        pcall(vim.api.nvim_set_option_value, "winbar", "", { win = win })
        if config.options.status_bar.enabled then
          M.update_window(win, b)
        else
          pcall(vim.api.nvim_set_option_value, "statusline", "", { win = win })
        end
      end
    end
  end

  vim.notify(string.format("[TermEnhance] Terminal Lower Status Bar: %s", state), vim.log.levels.INFO)
end

return M
