local config = require("terminal_enhancement.config")
local window_ui = require("terminal_enhancement.ui.window")
local process = require("terminal_enhancement.core.process")

local M = {}

---@class TermInstance
---@field id string
---@field buf integer
---@field win? integer
---@field job_id? integer
---@field cmd? string
---@field direction? string
---@field title? string

---@type table<string, TermInstance>
M.instances = {}

---@type string? Default target terminal ID or buffer string for sending text
M.default_target = nil

---Format a clean display title for any terminal buffer
---@param buf integer
---@param raw_name string
---@return string
local function format_term_display(buf, raw_name)
  local prog = raw_name:match("([^:/]+)$") or "terminal"
  local win = vim.fn.bufwinid(buf)
  local is_open = (win ~= -1)
  local state = is_open and string.format("Visible in Win #%d", win) or "Background"
  return string.format("Terminal [%s] (Buf #%d, %s)", prog, buf, state)
end

---Get all active terminals (both managed instances and any open terminal splits/buffers)
---Get all active terminals (both managed instances and any open terminal splits/buffers)
---@param opts? { deep?: boolean, fast?: boolean }
---@return table[] list of { id: string, title: string, is_open: boolean, is_default: boolean, buf: integer, chan: integer }
function M.get_active_terminals(opts)
  local list = {}
  local seen_bufs = {}
  local is_deep = opts and opts.deep == true
  local is_fast = (opts and opts.fast == true) and not is_deep

  local process = not is_fast and require("terminal_enhancement.core.process") or nil

  -- 1. Add managed instances
  for id, inst in pairs(M.instances) do
    if inst and inst.buf and vim.api.nvim_buf_is_valid(inst.buf) then
      local win = inst.win
      local win_on_screen = vim.fn.bufwinid(inst.buf)
      local is_open = (win ~= nil and vim.api.nvim_win_is_valid(win)) or (win_on_screen ~= -1)
      local is_default = (M.default_target == id or M.default_target == tostring(inst.buf))
      local chan = inst.job_id or vim.bo[inst.buf].channel or vim.b[inst.buf].terminal_job_id or 0

      local shell_type = is_fast and (inst.shell_type or "bash") or process.detect_shell_type(inst)
      local pid = is_fast and nil or process.get_terminal_pid(inst)
      local fg_proc = is_deep and process.get_foreground_process(inst) or nil
      local ports = is_deep and process.get_terminal_ports(inst) or {}
      local last_cmd, cmd_type = inst.last_command, "sent"
      if is_deep and not last_cmd then
        last_cmd, cmd_type = process.get_last_command(inst)
      end
      local cwd = inst.cwd or (is_deep and process.get_terminal_cwd(inst)) or (not is_fast and vim.fn.getcwd() or nil)

      local cmd_title = nil
      if last_cmd and last_cmd ~= "" then
        local c = last_cmd:gsub("\n.*$", ""):gsub("^%s+", ""):gsub("%s+$", "")
        if #c > 45 then c = c:sub(1, 42) .. "..." end
        cmd_title = c
      elseif fg_proc and fg_proc.comm and fg_proc.comm ~= "" and fg_proc.pid ~= pid then
        cmd_title = fg_proc.comm
      end

      local final_title = cmd_title and string.format("⚡ %s", cmd_title) or (inst.title or string.format("Terminal: %s", id))

      table.insert(list, {
        id = id,
        title = final_title,
        base_title = inst.title or id,
        buf = inst.buf,
        win = win or (win_on_screen ~= -1 and win_on_screen or nil),
        chan = chan,
        is_open = is_open,
        is_default = is_default,
        shell_type = shell_type,
        pid = pid,
        fg_proc = fg_proc,
        ports = ports,
        last_cmd = last_cmd,
        last_duration = inst.last_duration,
        cmd_type = cmd_type,
        cwd = cwd,
      })
      seen_bufs[inst.buf] = true
    end
  end

  -- 2. Discover any other open terminal buffers in Neovim (e.g. sidekick, split terminals, :terminal)
  local all_bufs = vim.api.nvim_list_bufs()
  for _, buf in ipairs(all_bufs) do
    if not seen_bufs[buf] and vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buftype == "terminal" then
      local b_name = vim.api.nvim_buf_get_name(buf)
      local win = vim.fn.bufwinid(buf)
      local is_open = (win ~= -1)
      local id_str = "buf_" .. buf
      local is_default = (M.default_target == id_str or M.default_target == tostring(buf))
      local chan = vim.bo[buf].channel or vim.b[buf].terminal_job_id or 0

      local shell_type = is_fast and "bash" or process.detect_shell_type(buf)
      local pid = is_fast and nil or process.get_terminal_pid(buf)
      local fg_proc = is_deep and process.get_foreground_process(buf) or nil
      local ports = is_deep and process.get_terminal_ports(buf) or {}
      local last_cmd, cmd_type = nil, nil
      if is_deep then
        last_cmd, cmd_type = process.get_last_command(buf)
      end
      local cwd = (is_deep and process.get_terminal_cwd(buf)) or (not is_fast and vim.fn.getcwd() or nil)

      local cmd_title = nil
      if last_cmd and last_cmd ~= "" then
        local c = last_cmd:gsub("\n.*$", ""):gsub("^%s+", ""):gsub("%s+$", "")
        if #c > 45 then c = c:sub(1, 42) .. "..." end
        cmd_title = c
      elseif fg_proc and fg_proc.comm and fg_proc.comm ~= "" and fg_proc.pid ~= pid then
        cmd_title = fg_proc.comm
      end

      local display_title = cmd_title and string.format("⚡ %s", cmd_title) or format_term_display(buf, b_name)

      -- Register into instances so it can be targeted and toggled seamlessly
      M.instances[id_str] = {
        id = id_str,
        buf = buf,
        win = (win ~= -1) and win or nil,
        job_id = chan,
        cmd = b_name,
        title = display_title,
        direction = "float",
      }

      table.insert(list, {
        id = id_str,
        title = display_title,
        base_title = "Buffer #" .. buf,
        buf = buf,
        win = (win ~= -1) and win or nil,
        chan = chan,
        is_open = is_open,
        is_default = is_default,
        shell_type = shell_type,
        pid = pid,
        fg_proc = fg_proc,
        ports = ports,
        last_cmd = last_cmd,
        cmd_type = cmd_type,
        cwd = cwd,
      })
      seen_bufs[buf] = true
    end
  end

  -- Sort: visible terminals first, default target at top
  table.sort(list, function(a, b)
    if a.is_default ~= b.is_default then
      return a.is_default and not b.is_default
    end
    if a.is_open ~= b.is_open then
      return a.is_open and not b.is_open
    end
    return a.id < b.id
  end)

  return list
end

---Set the default target terminal for code sending
---@param id string
---@param silent? boolean
function M.set_default_target(id, silent)
  local changed = (M.default_target ~= id)
  M.default_target = id
  if not silent and changed then
    vim.notify(string.format("[TermEnhance] Target terminal set to '%s'", id), vim.log.levels.INFO)
  end
end

---Get the default target terminal ID
---@return string
function M.get_default_target()
  return M.default_target or "default"
end

---Check if a terminal buffer belongs to a dedicated pinned/harness window (e.g. SuperHarness/agy)
---@param buf integer
---@return boolean
local function is_pinned_external_term(buf)
  if vim.b[buf].super_harness_session or vim.b[buf].super_harness_id then
    return true
  end
  local win = vim.fn.bufwinid(buf)
  if win ~= -1 and vim.api.nvim_win_is_valid(win) and vim.wo[win].winfixbuf then
    return true
  end
  local name = vim.api.nvim_buf_get_name(buf)
  if name:match("/agy$") or name:match(":agy$") then
    return true
  end
  return false
end

---Mark the terminal associated with `buf` as the active default send target (O(n), no I/O)
---@param buf integer
function M.set_default_from_buf(buf)
  if not buf or not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype ~= "terminal" then
    return
  end
  if not require("terminal_enhancement.core.features").is_enabled(buf) then
    return
  end
  if is_pinned_external_term(buf) then
    return
  end
  for id, inst in pairs(M.instances) do
    if inst and inst.buf == buf then
      M.default_target = id
      return
    end
  end
  local id_str = "buf_" .. buf
  local win = vim.fn.bufwinid(buf)
  M.instances[id_str] = {
    id = id_str,
    buf = buf,
    win = win ~= -1 and win or nil,
    job_id = vim.bo[buf].channel or vim.b[buf].terminal_job_id or 0,
    title = id_str,
    direction = "horizontal",
  }
  M.default_target = id_str
end

---Interactive prompt to select or change target terminal (shows all open & hidden terminals)
---@param on_selected? fun(id: string)
function M.select_target_terminal(on_selected)
  local active = M.get_active_terminals()

  local items = {}
  local hidden_count = 0
  for _, item in ipairs(active) do
    if not item.is_open then
      hidden_count = hidden_count + 1
    end
    local state = item.is_open and "🟢 Visible" or "⚪ Background"
    local def_badge = (M.default_target == item.id) and " [ACTIVE TARGET]" or ""
    table.insert(items, {
      id = item.id,
      label = string.format("%-14s %s%s", state, item.title, def_badge),
    })
  end

  table.insert(items, {
    id = "__new__",
    label = "➕ Create & Open New Terminal...",
  })

  if hidden_count > 0 then
    table.insert(items, {
      id = "__clean_hidden__",
      label = string.format("🧹 Clean %d Background / Hidden Terminal(s)...", hidden_count),
    })
  end

  if #active > 0 then
    table.insert(items, {
      id = "__rename__",
      label = "🏷️ Rename a Terminal...",
    })
    table.insert(items, {
      id = "__kill_menu__",
      label = "❌ Kill / Terminate Terminals...",
    })
  end

  vim.ui.select(items, {
    prompt = "Select Target Terminal for Code Execution:",
    format_item = function(item)
      return item.label
    end,
  }, function(choice)
    if not choice then
      return
    end

    if choice.id == "__new__" then
      local default_name = "term_" .. (#active + 1)
      vim.ui.input({ prompt = "New Terminal Name (e.g. python, node, term2): ", default = default_name }, function(name)
        if not name or name == "" then
          return
        end
        local clean_name = name:gsub("%s+", "_")
        local custom_title = string.format(" Terminal: %s ", clean_name)
        M.get_or_create(clean_name, nil, nil, custom_title)
        M.set_default_target(clean_name)
        -- Open the new terminal and keep it open
        M.toggle(clean_name, nil, nil, custom_title, true)
        if on_selected then
          on_selected(clean_name)
        end
      end)
    elseif choice.id == "__clean_hidden__" then
      M.kill_hidden()
    elseif choice.id == "__rename__" then
      M.rename_interactive()
    elseif choice.id == "__kill_menu__" then
      M.kill_interactive()
    else
      M.set_default_target(choice.id)
      if on_selected then
        on_selected(choice.id)
      end
    end
  end)
end

---Get or create a terminal instance as a listed visible buffer
---@param id? string
---@param cmd? string
---@param direction? "float"|"horizontal"|"vertical"
---@param title? string
---@return TermInstance
function M.get_or_create(id, cmd, direction, title)
  local term_id = id or "default"
  local inst = M.instances[term_id]

  if inst and vim.api.nvim_buf_is_valid(inst.buf) then
    if cmd and cmd ~= inst.cmd then
      inst.cmd = cmd
    end
    if direction then
      inst.direction = direction
    end
    if title then
      inst.title = title
    end
    return inst
  end

  -- Create listed buffer (visible in :ls, bufferline tabs, telescope buffers)
  local buf = vim.api.nvim_create_buf(true, false)
  vim.b[buf].term_enhance_id = term_id
  vim.api.nvim_set_option_value("buflisted", true, { buf = buf })
  vim.api.nvim_set_option_value("swapfile", false, { buf = buf })
  vim.api.nvim_set_option_value("bufhidden", "hide", { buf = buf })
  vim.api.nvim_set_option_value("filetype", "terminal", { buf = buf })

  -- Set buffer name for bufferline tab display
  pcall(vim.api.nvim_buf_set_name, buf, "term://" .. term_id)

  local command = cmd or vim.o.shell

  inst = {
    id = term_id,
    buf = buf,
    cmd = command,
    direction = direction or config.options.direction or "float",
    title = title or string.format(" Terminal: %s ", term_id),
  }

  M.instances[term_id] = inst

  -- If no default target is set yet, make this one the default
  if not M.default_target then
    M.default_target = term_id
  end

  return inst
end

---Toggle terminal window visibility
---@param id? string
---@param cmd? string
---@param direction? "float"|"horizontal"|"vertical"
---@param title? string
---@param focus? boolean (default true)
function M.toggle(id, cmd, direction, title, focus)
  if focus == nil then
    focus = true
  end

  local term_id = id or M.default_target or "default"
  local inst = M.get_or_create(term_id, cmd, direction, title)

  -- If window is currently open and valid, close/hide it
  if inst.win and vim.api.nvim_win_is_valid(inst.win) then
    pcall(vim.api.nvim_win_close, inst.win, true)
    inst.win = nil
    return
  end

  local orig_win = vim.api.nvim_get_current_win()

  -- Open window
  local dir = direction or inst.direction or config.options.direction or "float"
  local win = window_ui.create_window(inst.buf, dir, title or inst.title)
  inst.win = win
  M.set_default_target(term_id)

  -- Listen for window close event to keep inst.win in sync
  vim.api.nvim_create_autocmd("WinClosed", {
    pattern = tostring(win),
    once = true,
    callback = function()
      if inst.win == win then
        inst.win = nil
      end
    end,
  })

  -- If terminal job not spawned yet or terminated, start it only if not already a terminal buffer
  local is_term_buf = (vim.bo[inst.buf].buftype == "terminal")
  if is_term_buf and (not inst.job_id or inst.job_id <= 0) then
    inst.job_id = vim.b[inst.buf].terminal_job_id or vim.bo[inst.buf].channel or 0
  end

  if not is_term_buf and (not inst.job_id or inst.job_id <= 0) then
    local lazy_sb = require("terminal_enhancement.core.lazy_scrollback")
    vim.api.nvim_win_call(win, function()
      local ok, job = pcall(vim.fn.jobstart, inst.cmd or vim.o.shell, {
        term = true,
        on_stdout = function(_, data)
          lazy_sb.on_stdout(inst.buf, data)
        end,
        on_exit = function()
          lazy_sb.detach(inst.buf)
          if inst.win and vim.api.nvim_win_is_valid(inst.win) then
            pcall(vim.api.nvim_win_close, inst.win, true)
            inst.win = nil
          end
          if vim.api.nvim_buf_is_valid(inst.buf) then
            pcall(vim.api.nvim_buf_delete, inst.buf, { force = true })
          end
          M.instances[term_id] = nil
          if M.default_target == term_id then
            M.default_target = nil
          end
        end,
      })
      if ok then
        inst.job_id = job
        lazy_sb.attach(inst.buf, term_id)
      end
    end)
  end

  if focus and config.options.auto_insert then
    vim.cmd("startinsert")
  elseif not focus then
    -- Restore original window focus
    if orig_win and vim.api.nvim_win_is_valid(orig_win) then
      pcall(vim.api.nvim_set_current_win, orig_win)
    end
  end
end

---Explicitly hide a terminal window without terminating its job or closing the buffer
---@param id_or_buf? string|integer
function M.hide(id_or_buf)
  local target_id = id_or_buf and tostring(id_or_buf) or nil
  local inst = target_id and M.instances[target_id] or nil

  if not inst and not id_or_buf then
    -- Check if current window contains a terminal
    local cur_buf = vim.api.nvim_get_current_buf()
    if vim.bo[cur_buf].buftype == "terminal" or vim.bo[cur_buf].filetype == "terminal" then
      local cur_win = vim.api.nvim_get_current_win()
      if vim.api.nvim_win_is_valid(cur_win) then
        local tab_wins = vim.api.nvim_tabpage_list_wins(0)
        local cfg = vim.api.nvim_win_get_config(cur_win)
        if cfg.relative ~= "" or #tab_wins > 1 then
          pcall(vim.api.nvim_win_close, cur_win, true)
        else
          if vim.wo[cur_win].winfixbuf then
            pcall(vim.api.nvim_set_option_value, "winfixbuf", false, { win = cur_win })
          end
          pcall(vim.cmd, "bprevious")
        end
        return
      end
    end
    -- Otherwise hide default target if visible
    inst = M.instances[M.default_target or "default"]
  end

  if inst and inst.win and vim.api.nvim_win_is_valid(inst.win) then
    pcall(vim.api.nvim_win_close, inst.win, true)
    inst.win = nil
  elseif inst and inst.buf then
    local win = vim.fn.bufwinid(inst.buf)
    if win ~= -1 and vim.api.nvim_win_is_valid(win) then
      pcall(vim.api.nvim_win_close, win, true)
    end
  end
end

---Hide all open/visible terminal windows across current tab without terminating jobs
function M.hide_all()
  local count = 0
  for _, inst in pairs(M.instances) do
    if inst and inst.win and vim.api.nvim_win_is_valid(inst.win) then
      pcall(vim.api.nvim_win_close, inst.win, true)
      inst.win = nil
      count = count + 1
    end
  end

  -- Also check any visible terminal windows in current tab
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if vim.api.nvim_win_is_valid(win) then
      local buf = vim.api.nvim_win_get_buf(win)
      if vim.api.nvim_buf_is_valid(buf) and (vim.bo[buf].buftype == "terminal" or vim.bo[buf].filetype == "terminal") then
        local cfg = vim.api.nvim_win_get_config(win)
        local tab_wins = vim.api.nvim_tabpage_list_wins(0)
        if cfg.relative ~= "" or #tab_wins > 1 then
          pcall(vim.api.nvim_win_close, win, true)
          count = count + 1
        end
      end
    end
  end

  vim.notify(string.format("[TermEnhance] Hidden %d terminal window(s) (processes still running)", count), vim.log.levels.INFO)
end

---Explicitly show/open a terminal window (without creating duplicate sessions)
---@param id? string
---@param direction? "float"|"horizontal"|"vertical"
---@param focus? boolean
function M.show(id, direction, focus)
  local term_id = id or M.default_target or "default"
  local inst = M.instances[term_id]

  -- If already open and valid on screen, simply focus it
  if inst and inst.win and vim.api.nvim_win_is_valid(inst.win) then
    if focus ~= false then
      pcall(vim.api.nvim_set_current_win, inst.win)
      if config.options.auto_insert then
        vim.cmd("startinsert")
      end
    end
    return
  end

  if inst and inst.buf and vim.api.nvim_buf_is_valid(inst.buf) then
    local win_on_screen = vim.fn.bufwinid(inst.buf)
    if win_on_screen ~= -1 and vim.api.nvim_win_is_valid(win_on_screen) then
      inst.win = win_on_screen
      if focus ~= false then
        pcall(vim.api.nvim_set_current_win, win_on_screen)
        if config.options.auto_insert then
          vim.cmd("startinsert")
        end
      end
      return
    end
  end

  M.toggle(term_id, nil, direction, nil, focus ~= false)
end

---Unhide/show all currently hidden terminals
---@param direction? "float"|"horizontal"|"vertical"
function M.show_all(direction)
  local active = M.get_active_terminals()
  local count = 0
  for _, item in ipairs(active) do
    if not item.is_open then
      local ok, _ = pcall(function()
        M.show(item.id, direction or (item.direction or "float"), false)
      end)
      if ok then
        count = count + 1
      end
    end
  end
  if count == 0 then
    vim.notify("[TermEnhance] No hidden terminals to unhide.", vim.log.levels.INFO)
  else
    vim.notify(string.format("[TermEnhance] Unhidden %d terminal(s)", count), vim.log.levels.INFO)
  end
end

---Open interactive multi-select picker to inspect and unhide hidden terminals
function M.unhide_interactive()
  require("terminal_enhancement.ui.unhide_picker").open()
end

---Switch focus directly to a terminal (open it if closed)
---@param id_or_buf string|integer
---@param direction? "float"|"horizontal"|"vertical"
function M.focus(id_or_buf, direction)
  local target_id = tostring(id_or_buf)
  local inst = M.instances[target_id]
  local target_buf = inst and inst.buf or (type(id_or_buf) == "number" and id_or_buf or nil)

  if not inst and target_buf then
    for id, i in pairs(M.instances) do
      if i.buf == target_buf then
        inst = i
        target_id = id
        break
      end
    end
  end

  M.set_default_target(target_id)

  -- If window is already open and valid on screen, focus it directly
  if inst and inst.win and vim.api.nvim_win_is_valid(inst.win) then
    pcall(vim.api.nvim_set_current_win, inst.win)
    if config.options.auto_insert then
      vim.cmd("startinsert")
    end
    return
  end

  if target_buf then
    local win_on_screen = vim.fn.bufwinid(target_buf)
    if win_on_screen ~= -1 and vim.api.nvim_win_is_valid(win_on_screen) then
      pcall(vim.api.nvim_set_current_win, win_on_screen)
      if config.options.auto_insert then
        vim.cmd("startinsert")
      end
      return
    end
  end

  -- If not visible on screen, toggle/open it and focus
  M.toggle(target_id, nil, direction or (inst and inst.direction) or "float", nil, true)
end

---Open interactive Quick-Filter terminal picker to search and switch terminals
---@param opts? table
function M.filter_interactive(opts)
  require("terminal_enhancement.ui.term_picker").open(opts)
end

---Open terminal directly into the active editor window like a standard buffer
---@param id? string
function M.open_as_buffer(id)
  local term_id = id or M.default_target or "default"
  local inst = M.get_or_create(term_id)

  local cur_win = vim.api.nvim_get_current_win()
  if vim.wo[cur_win].winfixbuf then
    vim.cmd("botright split")
    cur_win = vim.api.nvim_get_current_win()
    pcall(vim.api.nvim_set_option_value, "winfixbuf", false, { win = cur_win })
  end

  vim.api.nvim_set_current_buf(inst.buf)
  window_ui.apply_terminal_styling(inst.buf, vim.api.nvim_get_current_win())

  if not inst.job_id or inst.job_id <= 0 then
    local lazy_sb = require("terminal_enhancement.core.lazy_scrollback")
    inst.job_id = vim.fn.jobstart(inst.cmd or vim.o.shell, {
      term = true,
      on_stdout = function(_, data)
        lazy_sb.on_stdout(inst.buf, data)
      end,
      on_exit = function()
        lazy_sb.detach(inst.buf)
        if vim.api.nvim_buf_is_valid(inst.buf) then
          pcall(vim.api.nvim_buf_delete, inst.buf, { force = true })
        end
        M.instances[term_id] = nil
        if M.default_target == term_id then
          M.default_target = nil
        end
      end,
    })
    if inst.job_id and inst.job_id > 0 then
      lazy_sb.attach(inst.buf, term_id)
    end
  end

  if config.options.auto_insert then
    vim.cmd("startinsert")
  end
end

---Send raw text/command into any target terminal (open split, visible window, or background instance)
---@param id? string
---@param text string
function M.send(id, text)
  local target_id = id or M.default_target or "default"
  local inst = M.instances[target_id]
  local just_started = false

  -- If target not registered or invalid, try to get/create
  if not inst then
    inst = M.get_or_create(target_id)
  end

  local chan = inst.job_id or (inst.buf and vim.bo[inst.buf].channel) or (inst.buf and vim.b[inst.buf].terminal_job_id)

  -- If terminal job is not running or window not visible and not open anywhere:
  local is_open = (inst.win and vim.api.nvim_win_is_valid(inst.win)) or (inst.buf and vim.fn.bufwinid(inst.buf) ~= -1)

  if not is_open or not chan or chan <= 0 then
    -- Open terminal split/float if not already visible anywhere
    M.toggle(target_id, nil, nil, nil, false)
    inst = M.instances[target_id]
    chan = inst.job_id or (inst.buf and vim.bo[inst.buf].channel) or (inst.buf and vim.b[inst.buf].terminal_job_id)
    just_started = true
  end

  local payload = text
  if text:gsub("\r?\n$", ""):find("\n", 1, true) and not text:match("^\27%[200~") then
    local shell_helper = require("terminal_enhancement.core.shell_helper")
    payload = shell_helper.wrap_bracketed_paste(text)
  end

  if not payload:match("\n$") then
    payload = payload .. "\n"
  end

  if just_started then
    -- Allow shell 60ms to initialize pty stdin
    vim.defer_fn(function()
      local active_chan = inst.job_id or (inst.buf and vim.bo[inst.buf].channel) or (inst.buf and vim.b[inst.buf].terminal_job_id)
      if active_chan and active_chan > 0 then
        vim.fn.chansend(active_chan, payload)
      end
    end, 60)
  else
    if chan and chan > 0 then
      vim.fn.chansend(chan, payload)
    end
  end

  local clean_cmd = text:gsub("\r", ""):gsub("\n$", "")
  inst.last_command = clean_cmd
  local uv = vim.uv or vim.loop
  local start_time = uv.hrtime()

  local features = require("terminal_enhancement.core.features")
  if inst.buf and vim.api.nvim_buf_is_valid(inst.buf)
    and (features.enabled(inst.buf, "status_bar") or features.enabled(inst.buf, "track_duration")) then
    local sticky = require("terminal_enhancement.ui.sticky_scroll")
    sticky.record_command(inst.buf, clean_cmd)

    -- Asynchronously monitor execution completion to compute exact command duration.
    -- Cancel any previous polling loop for this terminal via monotonic generation token!
    if features.enabled(inst.buf, "track_duration") and vim.fn.has("win32") == 0 and vim.fn.has("win64") == 0 then
      inst._poll_gen = (inst._poll_gen or 0) + 1
      local my_gen = inst._poll_gen
      local max_polls = 240 -- up to ~60s at the backed-off interval
      local poll_count = 0
      local root_pid = process.get_terminal_pid(inst)

      local function check_completion()
        if inst._poll_gen ~= my_gen then
          return
        end
        poll_count = poll_count + 1
        if not inst.buf or not vim.api.nvim_buf_is_valid(inst.buf) or poll_count > max_polls then
          return
        end

        local fg = process.get_foreground_process(inst)
        -- If still executing non-shell child process, continue polling
        if fg and fg.pid and fg.pid ~= root_pid then
          -- Back off: fast for short commands, then 250ms for long-running ones (log streams)
          vim.defer_fn(check_completion, poll_count < 10 and 100 or 250)
          return
        end

        -- If finished or idle
        local elapsed_ms = (uv.hrtime() - start_time) / 1e6
        local history_mod = require("terminal_enhancement.core.history")
        local dur_str = history_mod.format_duration(elapsed_ms)
        inst.last_duration = dur_str

        sticky.record_duration(inst.buf, dur_str)
      end

      vim.defer_fn(check_completion, 150)
    end
  end -- track_duration
end

---Kill and purge a terminal by ID or buffer number
---@param id_or_buf? string|integer
---@return boolean, string
function M.kill(id_or_buf)
  local target_id = id_or_buf or M.default_target or "default"
  local target_buf = nil
  local inst = nil

  if type(target_id) == "number" then
    target_buf = target_id
    for id, i in pairs(M.instances) do
      if i.buf == target_buf then
        inst = i
        target_id = id
        break
      end
    end
  else
    inst = M.instances[tostring(target_id)]
    if inst then
      target_buf = inst.buf
    else
      local b_num = tonumber(tostring(target_id):match("^buf_(%d+)$") or tostring(target_id))
      if b_num and vim.api.nvim_buf_is_valid(b_num) then
        target_buf = b_num
      end
    end
  end

  if not target_buf or not vim.api.nvim_buf_is_valid(target_buf) then
    return false, string.format("Terminal '%s' not found or already closed", tostring(id_or_buf or target_id))
  end

  -- Close any open window for this instance/buffer
  if inst and inst.win and vim.api.nvim_win_is_valid(inst.win) then
    pcall(vim.api.nvim_win_close, inst.win, true)
    inst.win = nil
  end
  local win_on_screen = vim.fn.bufwinid(target_buf)
  if win_on_screen ~= -1 and vim.api.nvim_win_is_valid(win_on_screen) then
    local tab_wins = vim.api.nvim_tabpage_list_wins(0)
    if #tab_wins > 1 then
      pcall(vim.api.nvim_win_close, win_on_screen, true)
    end
  end

  -- Terminate process tree and reclaim any listening ports
  local process = require("terminal_enhancement.core.process")
  local ports = process.get_terminal_ports(target_buf)
  local shell_type = process.detect_shell_type(target_buf)
  process.kill_tree(target_buf, 15, true)
  for _, p in ipairs(ports) do
    process.kill_port(p.port, 9, shell_type)
  end

  -- Stop job channel
  local chan = (inst and inst.job_id) or vim.bo[target_buf].channel or vim.b[target_buf].terminal_job_id or 0
  if chan and chan > 0 then
    pcall(vim.fn.jobstop, chan)
  end

  -- Delete buffer
  pcall(vim.api.nvim_buf_delete, target_buf, { force = true })

  -- Cleanup instance table
  if inst then
    M.instances[inst.id] = nil
  end
  for k, v in pairs(M.instances) do
    if v.buf == target_buf then
      M.instances[k] = nil
    end
  end

  -- Reset default_target if it matched
  if M.default_target == tostring(target_id) or M.default_target == tostring(target_buf) then
    M.default_target = nil
    local remaining = M.get_active_terminals()
    if #remaining > 0 then
      M.default_target = remaining[1].id
    end
  end

  return true, string.format("Killed terminal '%s' (Buf #%d)", tostring(target_id), target_buf)
end

---Kill all hidden/background terminal buffers to free memory and PTYs
---@return integer count of terminals killed
function M.kill_hidden()
  local all_bufs = vim.api.nvim_list_bufs()
  local killed_count = 0
  local process = require("terminal_enhancement.core.process")

  for _, buf in ipairs(all_bufs) do
    if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buftype == "terminal" then
      local win = vim.fn.bufwinid(buf)
      if win == -1 then
        -- This terminal is in the background: terminate process tree and reclaim ports
        local ports = process.get_terminal_ports(buf)
        local shell_type = process.detect_shell_type(buf)
        process.kill_tree(buf, 15, true)
        for _, p in ipairs(ports) do
          process.kill_port(p.port, 9, shell_type)
        end

        local chan = vim.bo[buf].channel or vim.b[buf].terminal_job_id or 0
        if chan and chan > 0 then
          pcall(vim.fn.jobstop, chan)
        end
        pcall(vim.api.nvim_buf_delete, buf, { force = true })

        -- Clean up instances
        for k, v in pairs(M.instances) do
          if v.buf == buf then
            M.instances[k] = nil
            if M.default_target == k or M.default_target == tostring(buf) then
              M.default_target = nil
            end
          end
        end

        killed_count = killed_count + 1
      end
    end
  end

  -- Pick remaining default target if reset
  if not M.default_target then
    local remaining = M.get_active_terminals()
    if #remaining > 0 then
      M.default_target = remaining[1].id
    end
  end

  if killed_count > 0 then
    vim.notify(string.format("[TermEnhance] 🧹 Cleaned %d hidden terminal(s). Freed PTYs and memory.", killed_count), vim.log.levels.INFO)
  else
    vim.notify("[TermEnhance] No hidden/background terminals found to clean.", vim.log.levels.INFO)
  end

  return killed_count
end

---Kill all active terminals (both visible and hidden)
---@return integer count of terminals killed
function M.kill_all()
  local active = M.get_active_terminals()
  local count = 0
  for _, item in ipairs(active) do
    local ok = M.kill(item.id)
    if ok then
      count = count + 1
    end
  end
  M.instances = {}
  M.default_target = nil
  vim.notify(string.format("[TermEnhance] 🧹 Terminated all %d active terminal(s).", count), vim.log.levels.INFO)
  return count
end

---Rename a terminal instance
---@param old_id string
---@param new_name string
---@return boolean, string
function M.rename(old_id, new_name)
  if not old_id or old_id == "" then
    return false, "Invalid terminal ID"
  end
  if not new_name or new_name == "" then
    return false, "New name cannot be empty"
  end

  local clean_name = new_name:gsub("%s+", "_")
  local inst = M.instances[old_id]

  if not inst then
    local b_num = tonumber(old_id:match("^buf_(%d+)$") or old_id)
    if b_num and vim.api.nvim_buf_is_valid(b_num) then
      for id, i in pairs(M.instances) do
        if i.buf == b_num then
          inst = i
          old_id = id
          break
        end
      end
    end
  end

  if not inst or not vim.api.nvim_buf_is_valid(inst.buf) then
    return false, string.format("Terminal '%s' not found", old_id)
  end

  -- Update buffer name
  pcall(vim.api.nvim_buf_set_name, inst.buf, "term://" .. clean_name)

  -- Update title
  local new_title = string.format(" Terminal: %s ", clean_name)
  inst.title = new_title
  inst.id = clean_name
  vim.b[inst.buf].term_enhance_id = clean_name

  -- Update M.instances table
  M.instances[old_id] = nil
  M.instances[clean_name] = inst

  -- Update default target if needed
  if M.default_target == old_id then
    M.default_target = clean_name
  end

  -- If floating window is open, update its title
  if inst.win and vim.api.nvim_win_is_valid(inst.win) then
    local cfg = vim.api.nvim_win_get_config(inst.win)
    if cfg.relative ~= "" then
      pcall(vim.api.nvim_win_set_config, inst.win, { title = new_title })
    end
  end

  return true, string.format("Terminal '%s' renamed to '%s'", old_id, clean_name)
end

---Interactive prompt to rename a terminal
---@param id? string
function M.rename_interactive(id)
  local active = M.get_active_terminals()
  if #active == 0 then
    vim.notify("[TermEnhance] No active terminals to rename.", vim.log.levels.INFO)
    return
  end

  local function prompt_new_name(target_id)
    vim.ui.input({ prompt = string.format("New name for '%s': ", target_id), default = target_id }, function(new_name)
      if not new_name or new_name == "" or new_name == target_id then
        return
      end
      local ok, msg = M.rename(target_id, new_name)
      if ok then
        vim.notify("[TermEnhance] 🏷️ " .. msg, vim.log.levels.INFO)
      else
        vim.notify("[TermEnhance] " .. msg, vim.log.levels.WARN)
      end
    end)
  end

  if id and id ~= "" then
    prompt_new_name(id)
    return
  end

  -- If cursor is currently in a terminal buffer, offer to rename this one directly
  local cur_buf = vim.api.nvim_get_current_buf()
  for _, item in ipairs(active) do
    if item.buf == cur_buf then
      prompt_new_name(item.id)
      return
    end
  end

  if #active == 1 then
    prompt_new_name(active[1].id)
  else
    local items = {}
    for _, item in ipairs(active) do
      table.insert(items, {
        id = item.id,
        label = string.format("%s (%s, Buf #%d)", item.title, item.is_open and "Visible" or "Background", item.buf),
      })
    end
    vim.ui.select(items, {
      prompt = "Select Terminal to Rename:",
      format_item = function(item)
        return item.label
      end,
    }, function(choice)
      if choice and choice.id then
        prompt_new_name(choice.id)
      end
    end)
  end
end

---Interactive multi-select floating prompt to kill specific or multiple terminals
function M.kill_interactive()
  require("terminal_enhancement.ui.kill_picker").open()
end

---Send a POSIX signal to a terminal's foreground process or process tree
---@param id_or_buf? string|integer
---@param signal? string|integer
---@return boolean, string
function M.send_signal(id_or_buf, signal)
  local target_id = id_or_buf or M.default_target or "default"
  local target_buf = nil
  local inst = M.instances[tostring(target_id)]
  if inst then
    target_buf = inst.buf
  elseif type(target_id) == "number" and vim.api.nvim_buf_is_valid(target_id) then
    target_buf = target_id
  else
    local cur_buf = vim.api.nvim_get_current_buf()
    if vim.bo[cur_buf].buftype == "terminal" then
      target_buf = cur_buf
    end
  end

  if not target_buf or not vim.api.nvim_buf_is_valid(target_buf) then
    return false, "Target terminal buffer not found"
  end

  local process = require("terminal_enhancement.core.process")
  local sig_num = process.normalize_signal(signal or 15)

  -- Send signal to the entire process tree of child processes
  local ok, msg, count = process.kill_tree(target_buf, sig_num, false)
  if ok and count > 0 then
    return true, string.format("Sent signal %d to %d process(es) in tree", sig_num, count)
  end

  local fg = process.get_foreground_process(target_buf)
  if fg and fg.pid > 0 then
    local s_ok, s_msg = process.send_signal(fg.pid, sig_num)
    return s_ok, string.format("Sent signal %d to '%s' (PID %d)", sig_num, fg.comm, fg.pid)
  end

  return process.kill_tree(target_buf, sig_num, false)
end

---Send interrupt (SIGINT / Ctrl+C) to a terminal
---@param id_or_buf? string|integer
---@return boolean, string
function M.send_interrupt(id_or_buf)
  local target_id = id_or_buf or M.default_target or "default"
  local target_buf = nil
  local inst = M.instances[tostring(target_id)]
  if inst then
    target_buf = inst.buf
  elseif type(target_id) == "number" and vim.api.nvim_buf_is_valid(target_id) then
    target_buf = target_id
  else
    local cur_buf = vim.api.nvim_get_current_buf()
    if vim.bo[cur_buf].buftype == "terminal" then
      target_buf = cur_buf
    end
  end

  local process = require("terminal_enhancement.core.process")
  return process.send_interrupt(target_buf or (inst or target_id))
end

---Kill the child process tree of a terminal without closing the terminal buffer
---@param id_or_buf? string|integer
---@param signal? string|integer
---@return boolean, string
function M.kill_tree(id_or_buf, signal)
  local target_id = id_or_buf or M.default_target or "default"
  local target_buf = nil
  local inst = M.instances[tostring(target_id)]
  if inst then
    target_buf = inst.buf
  elseif type(target_id) == "number" and vim.api.nvim_buf_is_valid(target_id) then
    target_buf = target_id
  else
    local cur_buf = vim.api.nvim_get_current_buf()
    if vim.bo[cur_buf].buftype == "terminal" then
      target_buf = cur_buf
    end
  end

  local process = require("terminal_enhancement.core.process")
  local ok, msg, count = process.kill_tree(target_buf or inst, signal or 15, false)
  return ok, msg
end

---Kill process listening on a port, using the shell type of the target terminal
---@param port integer
---@param signal? string|integer
---@param id_or_buf? string|integer
---@return boolean, string, table[]
function M.kill_port(port, signal, id_or_buf)
  local process = require("terminal_enhancement.core.process")
  local target_shell = "bash"
  if id_or_buf then
    local inst = M.instances[tostring(id_or_buf)]
    target_shell = process.detect_shell_type(inst or id_or_buf)
  else
    local cur_buf = vim.api.nvim_get_current_buf()
    if vim.bo[cur_buf].buftype == "terminal" then
      target_shell = process.detect_shell_type(cur_buf)
    elseif M.default_target and M.instances[M.default_target] then
      target_shell = process.detect_shell_type(M.instances[M.default_target])
    end
  end

  return process.kill_port(port, signal or 15, target_shell)
end

---Interactive prompt to kill a port
---@param id_or_buf? string|integer
function M.kill_port_interactive(id_or_buf)
  local process = require("terminal_enhancement.core.process")
  local target_buf = nil
  local inst = nil
  if id_or_buf then
    inst = M.instances[tostring(id_or_buf)]
    target_buf = inst and inst.buf or (type(id_or_buf) == "number" and id_or_buf or nil)
  else
    local cur_buf = vim.api.nvim_get_current_buf()
    if vim.bo[cur_buf].buftype == "terminal" then
      target_buf = cur_buf
    elseif M.default_target and M.instances[M.default_target] then
      inst = M.instances[M.default_target]
      target_buf = inst.buf
    end
  end

  local shell_type = process.detect_shell_type(target_buf or inst)
  local detected_ports = target_buf and process.get_terminal_ports(target_buf) or {}
  local default_port = (#detected_ports > 0) and tostring(detected_ports[1].port) or ""

  local prompt_label = string.format("Kill Port [%s]%s: ", shell_type, default_port ~= "" and (" (detected: " .. default_port .. ")") or "")

  vim.ui.input({ prompt = prompt_label, default = default_port }, function(input)
    if not input or input == "" then
      return
    end
    local port = tonumber(vim.trim(input))
    if not port then
      vim.notify(string.format("[TermEnhance] Invalid port: '%s'", input), vim.log.levels.WARN)
      return
    end
    local ok, msg = M.kill_port(port, 15, target_buf or inst)
    if ok then
      vim.notify("[TermEnhance] 🛑 " .. msg, vim.log.levels.INFO)
    else
      vim.notify("[TermEnhance] " .. msg, vim.log.levels.WARN)
    end
  end)
end

---Interactive prompt to send signal to terminal process
---@param id_or_buf? string|integer
function M.send_signal_interactive(id_or_buf)
  local items = {
    { sig = 15, label = "SIGTERM (15) - Graceful Termination" },
    { sig = 2,  label = "SIGINT  (2)  - Interrupt (Ctrl+C)" },
    { sig = 9,  label = "SIGKILL (9)  - Force Kill Immediately" },
    { sig = 1,  label = "SIGHUP  (1)  - Hangup / Reload" },
    { sig = 3,  label = "SIGQUIT (3)  - Quit & Core Dump" },
    { sig = 19, label = "SIGSTOP (19) - Pause / Suspend Process" },
    { sig = 18, label = "SIGCONT (18) - Resume / Continue Process" },
  }

  vim.ui.select(items, {
    prompt = "Select POSIX Signal to Send:",
    format_item = function(item)
      return item.label
    end,
  }, function(choice)
    if not choice then return end
    local ok, msg = M.send_signal(id_or_buf, choice.sig)
    if ok then
      vim.notify("[TermEnhance] 📡 " .. msg, vim.log.levels.INFO)
    else
      vim.notify("[TermEnhance] " .. msg, vim.log.levels.WARN)
    end
  end)
end

---Get diagnostic information about a terminal's shell, processes, and ports
---@param id_or_buf? string|integer
---@return table?
function M.get_terminal_info(id_or_buf)
  local target_id = id_or_buf or M.default_target or "default"
  local inst = M.instances[tostring(target_id)]
  local target_buf = inst and inst.buf or (type(target_id) == "number" and target_id or nil)
  if not target_buf then
    local cur_buf = vim.api.nvim_get_current_buf()
    if vim.bo[cur_buf].buftype == "terminal" then
      target_buf = cur_buf
    end
  end

  if not target_buf then
    return nil
  end

  local process = require("terminal_enhancement.core.process")
  local root_pid = process.get_terminal_pid(target_buf)
  local shell_type = process.detect_shell_type(target_buf)
  local tree = root_pid and process.get_process_tree(root_pid) or {}
  local fg = process.get_foreground_process(target_buf)
  local ports = process.get_terminal_ports(target_buf)

  return {
    id = inst and inst.id or ("buf_" .. target_buf),
    buf = target_buf,
    shell_type = shell_type,
    root_pid = root_pid,
    tree = tree,
    fg_process = fg,
    ports = ports,
  }
end

return M
