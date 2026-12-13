local profiler = require("perf_lens.core.profiler")

local M = {}

local monitored_events = {
  "CursorMoved",
  "CursorMovedI",
  "CursorHold",
  "CursorHoldI",
  "TextChanged",
  "TextChangedI",
  "BufEnter",
  "BufWinEnter",
  "BufReadPost",
  "LspAttach",
}

local HIGH_FREQ_EVENTS = {
  CursorMoved = true,
  CursorMovedI = true,
  TextChanged = true,
  TextChangedI = true,
}

local THROTTLE_NS = 150 * 1e6 -- 150ms minimum sampling interval for high-frequency events

local augroup = nil
local pending = {}
local last_sample_ns = {}

---Attach tracking listeners to critical Neovim events (coalesced & throttled)
function M.enable()
  if augroup then
    return
  end
  augroup = vim.api.nvim_create_augroup("PerfLensAutocmdTracker", { clear = true })
  pending = {}
  last_sample_ns = {}

  for _, event in ipairs(monitored_events) do
    local is_high_freq = HIGH_FREQ_EVENTS[event] == true
    vim.api.nvim_create_autocmd(event, {
      group = augroup,
      callback = function(args)
        -- Coalesce: at most one scheduled micro-tick measurement in flight per event
        if pending[event] then
          return
        end

        local t0 = profiler.now()
        if is_high_freq then
          local last = last_sample_ns[event] or 0
          if (t0 - last) < THROTTLE_NS then
            return
          end
          last_sample_ns[event] = t0
        end

        pending[event] = true
        local buf = args and args.buf
        vim.schedule(function()
          pending[event] = nil
          local delta_ms = profiler.elapsed_ms(t0)
          local ft = "*"
          if buf and vim.api.nvim_buf_is_valid(buf) then
            local bft = vim.bo[buf].filetype
            if bft and bft ~= "" then
              ft = bft
            end
          end
          profiler.record_autocmd(event, ft, delta_ms)
        end)
      end,
    })
  end
end

---Disable autocmd tracking
function M.disable()
  if augroup then
    vim.api.nvim_del_augroup_by_id(augroup)
    augroup = nil
  end
  pending = {}
  last_sample_ns = {}
end

return M
