local stats = require("cmd_cockpit.core.stats")

local M = {}

local cache_version = -1
local cache_minute = -1
local cache_text = ""

---Get statusline summary (cached by stats version + 60s bucket for O(1) redraws)
---@return string
function M.get()
  local version = stats._version or 0
  local minute = math.floor(os.time() / 60)
  if version == cache_version and minute == cache_minute then
    return cache_text
  end

  local top = stats.get_top_commands(1)
  cache_version = version
  cache_minute = minute
  if #top > 0 then
    cache_text = string.format("⚡ %s (%d)", top[1].cmd, top[1].count)
  else
    cache_text = ""
  end
  return cache_text
end

return M
