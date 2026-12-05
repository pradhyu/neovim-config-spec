-- Per-feature, per-terminal performance switches.
--
-- Sending to a terminal is ALWAYS on. Everything optional that does work while a
-- terminal is busy can be disabled globally (config.features), per terminal ID
-- (config.per_terminal), or live for the current terminal (commands / keymaps).
--
-- Resolution order: buffer runtime override > per_terminal[id] > features (global)
local config = require("terminal_enhancement.config")

local M = {}

---Feature catalogue: name -> description
M.list = {
  status_bar = "Lower status bar / float footer (re-evaluated on every redraw)",
  track_duration = "Poll /proc after each send to measure command duration",
  capture_output = "Capture command output into history after each send",
  clipboard = "Copy captured output to the system clipboard",
  flash = "Flash-highlight the sent source lines",
  lazy_scrollback = "Lean live terminal buffer + lazy on-demand paged disk scrollback",
}

M.order = { "status_bar", "track_duration", "capture_output", "clipboard", "flash", "lazy_scrollback" }

local function term_id_for_buf(buf)
  if buf and buf > 0 and vim.api.nvim_buf_is_valid(buf) and vim.b[buf].term_enhance_id then
    return vim.b[buf].term_enhance_id
  end
  local term_mod = package.loaded["terminal_enhancement.core.terminal"]
  if term_mod and term_mod.instances then
    for id, inst in pairs(term_mod.instances) do
      if inst and inst.buf == buf then
        return id
      end
    end
  end
end

---Is the terminal-enhancement plugin enabled for this terminal buffer?
---Resolution order: buffer runtime override > per_terminal[id].enabled > config.enabled (default true)
---@param buf? integer terminal buffer (nil = global setting only)
---@return boolean
function M.is_enabled(buf)
  if buf and buf > 0 and vim.api.nvim_buf_is_valid(buf) then
    if vim.b[buf].term_enhance_enabled ~= nil then
      return vim.b[buf].term_enhance_enabled == true
    end
    local id = term_id_for_buf(buf)
    local per = id and config.options.per_terminal and config.options.per_terminal[id]
    if per and per.enabled ~= nil then
      return per.enabled == true
    end
  end
  if config.options.enabled ~= nil then
    return config.options.enabled == true
  end
  return true
end

---Is a feature enabled for this terminal buffer?
---@param buf? integer terminal buffer (nil = global setting only)
---@param name string
---@return boolean
function M.enabled(buf, name)
  if not M.is_enabled(buf) then
    return false
  end
  if buf and buf > 0 and vim.api.nvim_buf_is_valid(buf) then
    local o = vim.b[buf].term_enhance_features
    if o and o[name] ~= nil then
      return o[name]
    end
    local id = term_id_for_buf(buf)
    local per = id and config.options.per_terminal and config.options.per_terminal[id]
    if per then
      if per.lite and per[name] == nil then
        return false
      end
      if per[name] ~= nil then
        return per[name]
      end
    end
  end
  local g = config.options.features or {}
  if g[name] == nil then
    return true
  end
  return g[name]
end

local function refresh(buf)
  local sb = require("terminal_enhancement.ui.status_bar")
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    sb.update_window(win, buf)
  end
end

local function current_term_buf()
  local buf = vim.api.nvim_get_current_buf()
  if vim.bo[buf].buftype == "terminal" then
    return buf
  end
  local term_mod = package.loaded["terminal_enhancement.core.terminal"]
  local id = term_mod and term_mod.default_target
  local inst = id and term_mod.instances[id]
  if inst and inst.buf and vim.api.nvim_buf_is_valid(inst.buf) then
    return inst.buf
  end
end

---Resolve a terminal ID, buffer number, or nil (current/default terminal) to a valid buffer number
---@param id_or_buf? string|integer
---@return integer|nil
function M.resolve_term_buf(id_or_buf)
  if id_or_buf == nil then
    return current_term_buf()
  end
  if type(id_or_buf) == "number" then
    if id_or_buf > 0 and vim.api.nvim_buf_is_valid(id_or_buf) then
      return id_or_buf
    end
    return nil
  end
  if type(id_or_buf) == "string" then
    local term_mod = package.loaded["terminal_enhancement.core.terminal"] or require("terminal_enhancement.core.terminal")
    if term_mod and term_mod.instances and term_mod.instances[id_or_buf] then
      local b = term_mod.instances[id_or_buf].buf
      if b and vim.api.nvim_buf_is_valid(b) then
        return b
      end
    end
    local num = tonumber(id_or_buf) or tonumber(id_or_buf:match("^buf_(%d+)$"))
    if num and num > 0 and vim.api.nvim_buf_is_valid(num) then
      return num
    end
  end
  return nil
end

---Enable, disable, or toggle the entire terminal-enhancement plugin for a specific terminal buffer.
---When disabled: detaches buffer-local keymaps, restores window styling, detaches status bar/autocmds,
---and passes through global terminal-mode keymaps cleanly.
---@param id_or_buf? string|integer
---@param value? boolean true=enable, false=disable, nil=toggle
---@return boolean|nil new_state
function M.set_enabled(id_or_buf, value)
  local buf = M.resolve_term_buf(id_or_buf)
  if not buf then
    vim.notify("[TermEnhance] No terminal buffer found to enable/disable", vim.log.levels.WARN)
    return nil
  end

  local next_val = (value == nil) and (not M.is_enabled(buf)) or (value == true)
  vim.b[buf].term_enhance_enabled = next_val

  local window_ui = require("terminal_enhancement.ui.window")
  local keymaps = require("terminal_enhancement.core.keymaps")
  local status_bar = require("terminal_enhancement.ui.status_bar")
  local wins = vim.fn.win_findbuf(buf)

  if next_val then
    if #wins > 0 then
      for _, win in ipairs(wins) do
        if vim.api.nvim_win_is_valid(win) then
          window_ui.apply_terminal_styling(buf, win)
          keymaps.attach_to_buffer(buf, win)
        end
      end
    else
      keymaps.attach_to_buffer(buf, nil)
    end
  else
    keymaps.detach_from_buffer(buf)
    for _, win in ipairs(wins) do
      if vim.api.nvim_win_is_valid(win) then
        window_ui.restore_terminal_styling(buf, win)
      end
    end
    status_bar.detach_buffer(buf)
  end

  local id = term_id_for_buf(buf)
  local label = id and string.format("'%s' (#%d)", id, buf) or string.format("#%d", buf)
  vim.notify(
    string.format("[TermEnhance] Terminal %s: %s", label, next_val and "ENABLED" or "DISABLED"),
    vim.log.levels.INFO
  )
  return next_val
end

---Enable terminal-enhancement for a specific terminal (default: current terminal)
---@param id_or_buf? string|integer
---@return boolean|nil
function M.enable(id_or_buf)
  return M.set_enabled(id_or_buf, true)
end

---Disable terminal-enhancement for a specific terminal (default: current terminal)
---@param id_or_buf? string|integer
---@return boolean|nil
function M.disable(id_or_buf)
  return M.set_enabled(id_or_buf, false)
end

---Toggle terminal-enhancement ON/OFF for a specific terminal (default: current terminal)
---@param id_or_buf? string|integer
---@return boolean|nil
function M.toggle_enabled(id_or_buf)
  return M.set_enabled(id_or_buf, nil)
end

---Set a feature for a terminal buffer. value: true|false|nil(toggle)
function M.set(buf, name, value)
  buf = buf or current_term_buf()
  if not buf then
    vim.notify("[TermEnhance] No terminal buffer to configure", vim.log.levels.WARN)
    return
  end
  if not M.list[name] then
    vim.notify("[TermEnhance] Unknown feature: " .. tostring(name), vim.log.levels.ERROR)
    return
  end
  if value == nil then
    value = not M.enabled(buf, name)
  end
  local o = vim.b[buf].term_enhance_features or {}
  o[name] = value
  vim.b[buf].term_enhance_features = o
  refresh(buf)
  vim.notify(string.format("[TermEnhance] #%d %s: %s", buf, name, value and "ON" or "OFF"))
end

---Is the terminal in lite mode (all optional features off)?
function M.is_lite(buf)
  for _, name in ipairs(M.order) do
    if M.enabled(buf, name) then
      return false
    end
  end
  return true
end

---Toggle lite mode: turn all optional features off (or restore defaults)
function M.toggle_lite(buf)
  buf = buf or current_term_buf()
  if not buf then
    vim.notify("[TermEnhance] No terminal buffer to configure", vim.log.levels.WARN)
    return
  end
  if M.is_lite(buf) then
    vim.b[buf].term_enhance_features = nil
    -- if per_terminal config forces lite, explicitly turn things back on
    if M.is_lite(buf) then
      local o = {}
      for _, name in ipairs(M.order) do o[name] = true end
      vim.b[buf].term_enhance_features = o
    end
  else
    local o = {}
    for _, name in ipairs(M.order) do o[name] = false end
    vim.b[buf].term_enhance_features = o
  end
  refresh(buf)
  vim.notify(string.format("[TermEnhance] #%d Lite mode: %s", buf, M.is_lite(buf) and "ON (send only)" or "OFF"))
end

---Interactive picker to toggle individual features for the current terminal
function M.pick(buf)
  buf = buf or current_term_buf()
  if not buf then
    vim.notify("[TermEnhance] No terminal buffer to configure", vim.log.levels.WARN)
    return
  end
  local items = { "plugin" }
  vim.list_extend(items, M.order)
  table.insert(items, "lite")
  vim.ui.select(items, {
    prompt = string.format("Toggle feature for terminal #%d", buf),
    format_item = function(name)
      if name == "plugin" then
        return string.format("[%s] plugin          - enable/disable entire terminal-enhancement on this terminal", M.is_enabled(buf) and "x" or " ")
      end
      if name == "lite" then
        return string.format("[%s] lite            - all optional features off (send only)", M.is_lite(buf) and "x" or " ")
      end
      return string.format("[%s] %-15s - %s", M.enabled(buf, name) and "x" or " ", name, M.list[name])
    end,
  }, function(choice)
    if choice == "plugin" then
      M.toggle_enabled(buf)
    elseif choice == "lite" then
      M.toggle_lite(buf)
    elseif choice then
      M.set(buf, choice, nil)
    end
  end)
end

return M
