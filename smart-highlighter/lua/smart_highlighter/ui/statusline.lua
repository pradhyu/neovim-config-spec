local engine = require("smart_highlighter.core.engine")

local M = {}

local cache = {
  buf = -1,
  tick = -1,
  version = -1,
  result = "",
}

---Get formatted statusline string for active highlights (O(1) cached per buffer tick & slot version)
---@param buf? integer
---@return string
function M.get(buf)
  if next(engine.slots) == nil then
    return ""
  end

  local target_buf = buf or vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(target_buf) then
    return ""
  end

  local tick = vim.api.nvim_buf_get_changedtick(target_buf)
  local version = engine._slots_version
  if cache.buf == target_buf and cache.tick == tick and cache.version == version then
    return cache.result
  end

  local active_slots = 0
  local total_matches = 0

  for id, slot in pairs(engine.slots) do
    if slot.enabled then
      active_slots = active_slots + 1
      total_matches = total_matches + engine.count_matches(id, target_buf)
    end
  end

  local res = active_slots == 0 and "" or string.format("🎨 %d [%d]", active_slots, total_matches)
  cache.buf = target_buf
  cache.tick = tick
  cache.version = version
  cache.result = res
  return res
end

return M
