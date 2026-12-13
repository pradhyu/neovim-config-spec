local profiler = require("perf_lens.core.profiler")
local config = require("perf_lens.config")

local M = {}

local CHECK_INTERVAL_MS = 500
local MAX_REAL_STUTTER_MS = 5000 -- Ignore OS suspend / laptop sleep spikes

local timer = nil
local last_check = nil
local active = false

---Start event loop stutter monitor (zero main-loop vim.schedule wakeups when healthy)
function M.start()
  if active then
    return
  end
  active = true
  last_check = vim.uv.hrtime()

  timer = vim.uv.new_timer()
  timer:unref()
  -- Measure directly in the raw libuv timer callback; only wake the main loop if lag exceeds threshold
  timer:start(CHECK_INTERVAL_MS, CHECK_INTERVAL_MS, function()
    if not active then
      return
    end
    local now = vim.uv.hrtime()
    local delta_ms = (now - last_check) / 1e6
    last_check = now

    local block_ms = delta_ms - CHECK_INTERVAL_MS
    local threshold = (config.options and config.options.thresholds and config.options.thresholds.frame_drop_ms) or 16.6

    if block_ms >= threshold and block_ms < MAX_REAL_STUTTER_MS then
      vim.schedule(function()
        if active then
          profiler.record_frame_drop(block_ms, "Event Loop Lag")
        end
      end)
    end
  end)
end

---Stop event loop stutter monitor
function M.stop()
  active = false
  if timer then
    if not timer:is_closing() then
      pcall(timer.stop, timer)
      pcall(timer.close, timer)
    end
    timer = nil
  end
end

---Check if event loop monitor is running
---@return boolean
function M.is_running()
  return active
end

return M
