local config = require("perf_lens.config")
local profiler = require("perf_lens.core.profiler")
local require_hook = require("perf_lens.core.require_hook")
local autocmd_hook = require("perf_lens.core.autocmd_hook")
local event_loop = require("perf_lens.core.event_loop")
local memory = require("perf_lens.core.memory")

local M = {}

---Initialize the perf_lens plugin
---@param user_opts? table
function M.setup(user_opts)
  local opts = config.setup(user_opts)

  -- Record initial setup phase
  profiler.record_phase("InitSetup")

  -- Enable require tracing (auto-disabled after startup unless opts.keep_require_hook == true)
  if opts.enable_on_startup then
    require_hook.enable()
  end

  -- Enable autocommand tracking
  if opts.track_autocmds then
    autocmd_hook.enable()
  end

  -- Enable event loop monitoring
  if opts.track_event_loop then
    event_loop.start()
  end

  -- Attach lifecycle milestone listeners in a dedicated augroup
  local lifecycle_group = vim.api.nvim_create_augroup("PerfLensLifecycle", { clear = true })

  vim.api.nvim_create_autocmd("UIEnter", {
    group = lifecycle_group,
    once = true,
    callback = function()
      profiler.record_phase("UIEnter")
    end,
  })

  vim.api.nvim_create_autocmd("VimEnter", {
    group = lifecycle_group,
    once = true,
    callback = function()
      profiler.record_phase("VimEnter")
      vim.schedule(function()
        profiler.record_phase("Ready")
        -- Restore raw _G.require once startup finishes to eliminate runtime require() overhead
        if not opts.keep_require_hook then
          require_hook.disable()
        end
      end)
    end,
  })

  -- If setup() is called after VimEnter (e.g. lazy-loaded), avoid keeping _G.require wrapped forever
  if vim.v.vim_did_enter == 1 and not opts.keep_require_hook then
    vim.schedule(function()
      require_hook.disable()
    end)
  end

  -- Release background libuv handles cleanly on exit
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = lifecycle_group,
    once = true,
    callback = function()
      event_loop.stop()
      autocmd_hook.disable()
      require_hook.disable()
    end,
  })

  profiler.state.initialized = true
end

---Toggle main performance dashboard (UI lazy-loaded on demand)
---@param view? "dashboard"|"plugins"|"advisor"|"waterfall"
function M.toggle_dashboard(view)
  require("perf_lens.ui.dashboard").toggle(view)
end

---Run Lua GC and return freed memory
function M.run_gc()
  return memory.collect_and_measure()
end

---Export current performance report to a JSON or Markdown file
---@param filepath? string
function M.export_report(filepath)
  local startup = require("perf_lens.analyzers.startup").analyze()
  local runtime = require("perf_lens.analyzers.runtime").analyze()
  local mem = memory.get_memory_usage()
  local recommendations = require("perf_lens.advisor.engine").generate_recommendations()

  local target = filepath or ("nvim-perf-report-" .. os.date("%Y%m%d-%H%M%S") .. ".json")
  local report = {
    timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
    neovim_version = tostring(vim.version()),
    startup = startup,
    runtime = runtime,
    memory = mem,
    recommendations = recommendations,
  }

  local file = io.open(target, "w")
  if file then
    file:write(vim.json.encode(report))
    file:close()
    vim.notify(string.format("[PerfLens] Exported report to %s", target), vim.log.levels.INFO)
  else
    vim.notify(string.format("[PerfLens] Failed to write report to %s", target), vim.log.levels.ERROR)
  end
end

return M
