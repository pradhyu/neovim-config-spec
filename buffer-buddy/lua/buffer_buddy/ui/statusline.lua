local pin = require("buffer_buddy.core.pin")
local inspector = require("buffer_buddy.core.inspector")

local M = {}

---Get statusline badge for current buffer (pinned indicator + token estimation)
---@param buf? integer
---@return string
function M.get(buf)
  local target_buf = buf or vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(target_buf) then
    return ""
  end

  local parts = {}
  local pin_badge = pin.get_pin_badge(target_buf)
  if pin_badge ~= "" then
    table.insert(parts, pin_badge)
  end

  local tokens = inspector.get_token_estimate(target_buf)
  if tokens > 0 then
    table.insert(parts, string.format("~%dtk", tokens))
  end

  return table.concat(parts, " ")
end

---Get statusline badge for current workspace tab
---@return string
function M.get_workspace()
  local tabs = require("buffer_buddy.core.tabs")
  return tabs.get_workspace_label()
end

return M
