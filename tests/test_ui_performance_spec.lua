-- Comprehensive UI responsiveness & performance regression test suite
-- Covers ALL 10 super-* Neovim plugins in ~/git (plus cmd-cockpit shim):
--   1. super-buffer.nvim      (buffer_buddy)
--   2. super-highlighter.nvim (smart_highlighter)
--   3. cmd-cockpit shim       (via super-keychord.nvim)
--   4. super-perf.nvim        (perf_lens)
--   5. super-keychord.nvim    (super_keychord)
--   6. super-terminal.nvim    (terminal_enhancement)
--   7. super-csv.nvim         (super-csv)
--   8. super-harness.nvim     (super_harness)
--   9. super-json.nvim        (super_json)
--  10. super-markdown.nvim    (super-markdown)
--  11. super-rest-master.nvim (super-rest-master)

local git_root = vim.fn.expand("~/git")
for _, repo in ipairs({
  "super-buffer.nvim",
  "super-csv.nvim",
  "super-harness.nvim",
  "super-highlighter.nvim",
  "super-json.nvim",
  "super-keychord.nvim",
  "super-markdown.nvim",
  "super-perf.nvim",
  "super-rest-master.nvim",
  "super-terminal.nvim",
}) do
  local p = git_root .. "/" .. repo
  if vim.fn.isdirectory(p) == 1 then
    vim.opt.rtp:append(p)
  end
end

local uv = vim.uv
local passed = 0
local failed = 0

local function assert_ok(cond, msg)
  if cond then
    passed = passed + 1
  else
    failed = failed + 1
    print("  FAIL: " .. tostring(msg))
  end
end

local function elapsed_ms(t0)
  return (uv.hrtime() - t0) / 1e6
end

local tmp_root = vim.fn.tempname()
vim.fn.mkdir(tmp_root, "p")

-- =============================================================================
-- 1. buffer-buddy
-- =============================================================================
print(">>> [1/11] Testing super-buffer.nvim (buffer_buddy) UI performance...")
do
  local bb = require("buffer_buddy")
  bb.setup({
    breadcrumbs = { enabled = true },
    tabs = { enabled = true },
  })
  local inspector = require("buffer_buddy.core.inspector")
  local statusline = require("buffer_buddy.ui.statusline")
  local breadcrumbs = require("buffer_buddy.ui.breadcrumbs")
  local tabs = require("buffer_buddy.core.tabs")

  -- Create a 5,000-line buffer
  local buf = vim.api.nvim_create_buf(true, false)
  local big_lines = {}
  for i = 1, 5000 do
    big_lines[i] = string.format("local item_%d = 'buffer buddy performance verification line %d'", i, i)
  end
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, big_lines)
  vim.api.nvim_set_current_buf(buf)

  -- Verify statusline.get() does NOT call nvim_buf_get_lines
  local orig_get_lines = vim.api.nvim_buf_get_lines
  local get_lines_calls = 0
  vim.api.nvim_buf_get_lines = function(...)
    get_lines_calls = get_lines_calls + 1
    return orig_get_lines(...)
  end

  local t0 = uv.hrtime()
  local sl_out = ""
  for _ = 1, 500 do
    sl_out = statusline.get(buf)
  end
  local sl_ms = elapsed_ms(t0)
  vim.api.nvim_buf_get_lines = orig_get_lines

  assert_ok(sl_out ~= "", "buffer-buddy statusline returns non-empty label")
  assert_ok(get_lines_calls == 0, "buffer-buddy statusline does 0 nvim_buf_get_lines copies (got " .. get_lines_calls .. ")")
  assert_ok(sl_ms < 50, string.format("500 buffer-buddy statusline calls < 50ms (took %.2fms)", sl_ms))
  assert_ok(inspector.get_token_estimate(buf) > 1000, "O(1) token estimate reflects 5000-line buffer")

  -- Verify breadcrumbs render caching
  local win = vim.api.nvim_get_current_win()
  vim.api.nvim_buf_set_name(buf, tmp_root .. "/src/core/perf_check.lua")
  local t1 = uv.hrtime()
  local bc_out = ""
  for _ = 1, 500 do
    bc_out = breadcrumbs.render(win)
  end
  local bc_ms = elapsed_ms(t1)
  assert_ok(bc_out:find("perf_check.lua", 1, true) ~= nil, "breadcrumbs renders filename")
  assert_ok(bc_ms < 50, string.format("500 cached breadcrumbs.render calls < 50ms (took %.2fms)", bc_ms))

  -- Verify Snacks integration idempotency guard
  tabs.install_snacks_picker_integration()
  assert_ok(tabs._snacks_installed == true or _G.Snacks == nil, "Snacks guard handled cleanly")

  print(string.format("  OK buffer-buddy (500x statusline=%.2fms, 500x breadcrumbs=%.2fms)", sl_ms, bc_ms))
  pcall(vim.api.nvim_buf_delete, buf, { force = true })
end

-- =============================================================================
-- 2. smart-highlighter
-- =============================================================================
print(">>> [2/11] Testing super-highlighter.nvim (smart_highlighter) UI performance...")
do
  local sh = require("smart_highlighter")
  local engine = require("smart_highlighter.core.engine")
  local session = require("smart_highlighter.core.session")
  local statusline = require("smart_highlighter.ui.statusline")
  local presets = require("smart_highlighter.core.presets")

  sh.setup({
    persistence = { enabled = false, auto_load = false, auto_persist = false },
  })
  engine.clear_all({ skip_save = true })

  -- Large buffer with 5,000 lines + one 20KB minified line
  local buf = vim.api.nvim_create_buf(true, false)
  local lines = {}
  for i = 1, 5000 do
    if i == 100 then
      lines[i] = string.rep("ERROR ", 3500) -- >20KB minified line
    elseif i % 10 == 0 then
      lines[i] = "2026-01-01T00:00:00 ERROR failed request #" .. i
    else
      lines[i] = "normal log message line " .. i
    end
  end
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.api.nvim_set_current_buf(buf)

  -- Zero-slot render_buffer must do ZERO nvim_buf_get_lines copies
  local orig_get_lines = vim.api.nvim_buf_get_lines
  local copies = 0
  vim.api.nvim_buf_get_lines = function(...)
    copies = copies + 1
    return orig_get_lines(...)
  end
  local t0 = uv.hrtime()
  for _ = 1, 500 do
    engine.render_buffer(buf)
  end
  local zero_slot_ms = elapsed_ms(t0)
  vim.api.nvim_buf_get_lines = orig_get_lines

  assert_ok(copies == 0, "smart-highlighter 0-slot render does 0 buffer copies (got " .. copies .. ")")
  assert_ok(zero_slot_ms < 25, string.format("500x 0-slot render_buffer < 25ms (took %.2fms)", zero_slot_ms))

  -- Add slot and verify minified line is skipped & count is accurate (499 matches on lines 10,20..5000 minus line 100)
  local slot_id = engine.add_slot("ERROR", { whole_word = true, skip_save = true })
  local cnt = engine.count_matches(slot_id, buf)
  assert_ok(cnt == 499, "count_matches skips 20KB minified line and counts 499 ERROR lines (got " .. cnt .. ")")

  -- Cached statusline.get() must be O(1)
  local t1 = uv.hrtime()
  local sl = ""
  for _ = 1, 500 do
    sl = statusline.get(buf)
  end
  local sl_ms = elapsed_ms(t1)
  assert_ok(sl:find("499", 1, true) ~= nil, "statusline shows 499 matches: " .. sl)
  assert_ok(sl_ms < 20, string.format("500x cached smart-highlighter statusline < 20ms (took %.2fms)", sl_ms))

  -- Batch preset load must render only ONCE (not 8x for 8 patterns)
  local render_calls = 0
  local orig_render_all = engine.render_all_buffers
  engine.render_all_buffers = function(...)
    render_calls = render_calls + 1
    return orig_render_all(...)
  end
  presets.load_preset("logs", true, { skip_save = true })
  engine.render_all_buffers = orig_render_all
  assert_ok(render_calls == 1, "load_preset('logs') coalesces 8 patterns into 1 render (got " .. render_calls .. ")")

  -- session.flush_save() must be a zero-I/O no-op when clean
  local save_calls = 0
  local orig_save = session.save_session
  session.save_session = function(...)
    save_calls = save_calls + 1
    return orig_save(...)
  end
  assert_ok(session.is_dirty() == false, "session is clean after skip_save operations")
  session.flush_save()
  session.save_session = orig_save
  assert_ok(save_calls == 0, "flush_save() skips disk write when clean (got " .. save_calls .. ")")

  engine.clear_all({ skip_save = true })
  pcall(vim.api.nvim_buf_delete, buf, { force = true })
  print(string.format("  OK smart-highlighter (500x 0-slot=%.2fms, 500x statusline=%.2fms, preset renders=%d)", zero_slot_ms, sl_ms, render_calls))
end

-- =============================================================================
-- 3. cmd-cockpit
-- =============================================================================
print(">>> [3/11] Testing cmd-cockpit shim UI performance...")
do
  local cc = require("cmd_cockpit")
  local cc_stats = require("cmd_cockpit.core.stats")
  local cc_statusline = require("cmd_cockpit.ui.statusline")
  local cc_tracker = require("cmd_cockpit.core.tracker")

  local cc_dir = tmp_root .. "/cmd-cockpit"
  cc.setup({
    storage_dir = cc_dir,
    track_history = true,
    track_keymaps = true,
    max_history_entries = 50,
    auto_apply_overrides = false,
  })

  -- Verify record_command does NOT perform sync io.open writes on every call
  local orig_io_open = io.open
  local write_opens = 0
  io.open = function(path, mode)
    if mode == "w" then
      write_opens = write_opens + 1
    end
    return orig_io_open(path, mode)
  end

  local t0 = uv.hrtime()
  for i = 1, 120 do
    cc_stats.record_command("TestCmd" .. i, "cmd")
  end
  local rec_ms = elapsed_ms(t0)
  io.open = orig_io_open

  assert_ok(write_opens == 0, "cmd-cockpit record_command performs 0 sync disk writes (got " .. write_opens .. ")")
  assert_ok(rec_ms < 50, string.format("120 record_command calls < 50ms (took %.2fms)", rec_ms))

  -- Verify max_history_entries pruning works
  local count = 0
  for _ in pairs(cc_stats.records) do
    count = count + 1
  end
  assert_ok(count <= 75, "cmd-cockpit history bounded near max_history_entries=50 (got " .. count .. ")")

  -- Verify cached statusline & O(N) top-1
  cc_stats.record_command("TopPinnedCmd", "cmd")
  cc_stats.toggle_pin("TopPinnedCmd")
  local t1 = uv.hrtime()
  local sl = ""
  for _ = 1, 1000 do
    sl = cc_statusline.get()
  end
  local sl_ms = elapsed_ms(t1)
  assert_ok(sl:find("TopPinnedCmd", 1, true) ~= nil, "cmd-cockpit statusline shows top pinned command: " .. sl)
  assert_ok(sl_ms < 15, string.format("1000x cached cmd-cockpit statusline < 15ms (took %.2fms)", sl_ms))

  -- Verify save_sync persists valid JSON
  cc_stats.save_sync()
  assert_ok(vim.fn.filereadable(cc_dir .. "/history.json") == 1, "cmd-cockpit save_sync writes history.json")

  -- Verify remap_modal did not leak global prompt_new_lhs
  require("cmd_cockpit.ui.remap_modal")
  assert_ok(_G.prompt_new_lhs == nil, "cmd-cockpit remap_modal has no global prompt_new_lhs leak")

  -- Verify vim.on_key uses cached keymaps (only 1 nvim_get_keymap call across multiple keys)
  cc_tracker.invalidate_cache()
  local orig_get_keymap = vim.api.nvim_get_keymap
  local km_calls = 0
  vim.api.nvim_get_keymap = function(...)
    km_calls = km_calls + 1
    return orig_get_keymap(...)
  end
  vim.api.nvim_feedkeys("jjjkkk", "tx", false)
  vim.api.nvim_get_keymap = orig_get_keymap
  assert_ok(km_calls <= 2, "cmd-cockpit caches nvim_get_keymap across keystrokes (got " .. km_calls .. ")")

  cc_stats.cleanup()
  print(string.format("  OK cmd-cockpit (120x record=%.2fms, 1000x statusline=%.2fms, keymap_calls=%d)", rec_ms, sl_ms, km_calls))
end

-- =============================================================================
-- 4. perf-lens
-- =============================================================================
print(">>> [4/11] Testing super-perf.nvim (perf_lens) UI performance...")
do
  local pl = require("perf_lens")
  local profiler = require("perf_lens.core.profiler")
  local event_loop = require("perf_lens.core.event_loop")
  local require_hook = require("perf_lens.core.require_hook")
  local autocmd_hook = require("perf_lens.core.autocmd_hook")
  local plugin_mgr = require("perf_lens.core.plugin_manager")

  pl.setup({
    enable_on_startup = true,
    track_autocmds = true,
    track_event_loop = true,
  })

  -- Verify autocmd_hook coalesces rapid CursorMoved bursts and keys by filetype (not file path)
  profiler.state.autocmd_stats = {}
  local buf = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_name(buf, tmp_root .. "/unique_file_path_12345.lua")
  vim.bo[buf].filetype = "lua"
  vim.api.nvim_set_current_buf(buf)

  for _ = 1, 200 do
    vim.api.nvim_exec_autocmds("CursorMoved", { buffer = buf })
  end
  vim.wait(30, function() return false end)

  local total_cm_count = 0
  local leaked_filepath = false
  for k, stat in pairs(profiler.state.autocmd_stats) do
    if k:find("unique_file_path_12345", 1, true) then
      leaked_filepath = true
    end
    if vim.startswith(k, "CursorMoved") then
      total_cm_count = total_cm_count + stat.count
    end
  end
  assert_ok(not leaked_filepath, "perf-lens autocmd_stats keys by filetype, not full filepath")
  assert_ok(total_cm_count <= 2, "200 rapid CursorMoved events coalesced to <= 2 samples (got " .. total_cm_count .. ")")

  -- Verify profiler.record_autocmd caps cardinality at 100
  for i = 1, 150 do
    profiler.record_autocmd("CustomEvt", "ft_" .. i, 1.0)
  end
  local key_total = 0
  for _ in pairs(profiler.state.autocmd_stats) do
    key_total = key_total + 1
  end
  assert_ok(key_total <= 105, "perf-lens autocmd_stats key cardinality bounded (got " .. key_total .. ")")

  -- Verify require_hook auto-disables after VimEnter + vim.schedule
  vim.api.nvim_exec_autocmds("VimEnter", {})
  vim.wait(50, function() return not require_hook.is_active() end)
  assert_ok(not require_hook.is_active(), "perf-lens require_hook auto-disables after startup")

  -- Verify event_loop starts and stops cleanly
  assert_ok(event_loop.is_running() == true, "perf-lens event_loop running")
  event_loop.stop()
  assert_ok(event_loop.is_running() == false, "perf-lens event_loop stopped cleanly")

  -- Verify plugin_manager caches persisted_disabled in memory
  plugin_mgr.invalidate_cache()
  local _ = plugin_mgr.get_persisted_disabled()
  local orig_open = io.open
  local disk_reads = 0
  io.open = function(...)
    disk_reads = disk_reads + 1
    return orig_open(...)
  end
  for _ = 1, 20 do
    plugin_mgr.get_persisted_disabled()
  end
  io.open = orig_open
  assert_ok(disk_reads == 0, "perf-lens plugin_manager serves cached disabled list with 0 disk reads (got " .. disk_reads .. ")")

  autocmd_hook.disable()
  pcall(vim.api.nvim_buf_delete, buf, { force = true })
  print(string.format("  OK perf-lens (200 CursorMoved -> %d sample, key_cap=%d, disk_reads=%d)", total_cm_count, key_total, disk_reads))
end

-- =============================================================================
-- 5. super-keychord.nvim
-- =============================================================================
print(">>> [5/11] Testing super-keychord.nvim UI performance...")
do
  local sk = require("super_keychord")
  local sk_tracker = require("super_keychord.core.tracker")
  local sk_listener = require("super_keychord.core.listener")

  local sk_dir = tmp_root .. "/super-keychord"
  sk.setup({
    storage_dir = sk_dir,
    track_usage = true,
  })

  -- record_usage must update memory synchronously with ZERO sync disk writes
  local orig_io_open = io.open
  local write_opens = 0
  io.open = function(path, mode)
    if mode == "w" then
      write_opens = write_opens + 1
    end
    return orig_io_open(path, mode)
  end

  local t0 = uv.hrtime()
  for i = 1, 100 do
    sk_tracker.record_usage("<leader>t" .. i, false)
  end
  local rec_ms = elapsed_ms(t0)
  io.open = orig_io_open

  assert_ok(write_opens == 0, "super-keychord record_usage performs 0 sync disk writes (got " .. write_opens .. ")")
  assert_ok(sk_tracker.get_record("<leader>t1") ~= nil and sk_tracker.get_record("<leader>t1").count == 1, "super-keychord updates in-memory stats synchronously")
  assert_ok(rec_ms < 30, string.format("100 super-keychord record_usage calls < 30ms (took %.2fms)", rec_ms))

  -- Verify listener caches keymaps across keystrokes
  sk_listener.invalidate_cache()
  local orig_get_keymap = vim.api.nvim_get_keymap
  local km_calls = 0
  vim.api.nvim_get_keymap = function(...)
    km_calls = km_calls + 1
    return orig_get_keymap(...)
  end
  vim.api.nvim_feedkeys("hlhlhl", "tx", false)
  vim.api.nvim_get_keymap = orig_get_keymap
  assert_ok(km_calls <= 2, "super-keychord listener caches nvim_get_keymap across keystrokes (got " .. km_calls .. ")")

  sk_tracker.save_sync()
  assert_ok(vim.fn.filereadable(sk_dir .. "/usage.json") == 1, "super-keychord save_sync writes usage.json")
  sk_tracker.cleanup()
  print(string.format("  OK super-keychord (100x record=%.2fms, keymap_calls=%d)", rec_ms, km_calls))
end

-- =============================================================================
-- 6. terminal-enhancement
-- =============================================================================
print(">>> [6/11] Testing super-terminal.nvim (terminal_enhancement) UI performance...")
do
  local process = require("terminal_enhancement.core.process")
  local status_bar = require("terminal_enhancement.ui.status_bar")
  local autocomplete = require("terminal_enhancement.core.autocomplete")
  local terminal = require("terminal_enhancement.core.terminal")

  -- Verify autocomplete.add_command updates in O(1) without reloading disk history
  autocomplete.refresh_cache()
  local orig_io_open = io.open
  local ac_disk_opens = 0
  io.open = function(...)
    ac_disk_opens = ac_disk_opens + 1
    return orig_io_open(...)
  end
  autocomplete.add_command("cargo test --release")
  local res = autocomplete.get_suggestion("CARGO TEST --REL")
  io.open = orig_io_open
  assert_ok(ac_disk_opens == 0, "autocomplete.add_command + get_suggestion performs 0 disk reads (got " .. ac_disk_opens .. ")")
  assert_ok(autocomplete.cached_commands[1] == "cargo test --release", "autocomplete.add_command prepends new command")
  assert_ok(autocomplete.cached_lower[1] == "cargo test --release", "autocomplete.add_command updates cached_lower")
  assert_ok(res.suggestion == "cargo test --release", "autocomplete matches precomputed lowercase")

  -- Verify get_active_terminals({ fast = true }) works without errors
  local fast_list = terminal.get_active_terminals({ fast = true })
  assert_ok(type(fast_list) == "table", "get_active_terminals({ fast = true }) returns table")

  -- Verify status_bar attach creates augroup and WinClosed cleans it up
  local sb_buf = vim.api.nvim_create_buf(false, true)
  local sb_win = vim.api.nvim_open_win(sb_buf, false, {
    relative = "editor",
    width = 40,
    height = 10,
    row = 1,
    col = 1,
  })
  status_bar.attach(sb_buf, sb_win)
  local grp_name = "TermEnhanceStatusBar_" .. tostring(sb_buf) .. "_" .. tostring(sb_win)
  local ok_grp_before = pcall(vim.api.nvim_get_autocmds, { group = grp_name })
  assert_ok(ok_grp_before == true, "status_bar augroup created on attach")
  vim.api.nvim_win_close(sb_win, true)
  local ok_grp_after = pcall(vim.api.nvim_get_autocmds, { group = grp_name })
  assert_ok(ok_grp_after == false, "status_bar augroup cleaned up on WinClosed (no leak)")
  pcall(vim.api.nvim_buf_delete, sb_buf, { force = true })

  -- Verify process.get_listening_ports caches empty results (doesn't re-spawn within TTL)
  local ports1 = process.get_listening_ports(false)
  local orig_system = vim.fn.system
  local sys_calls = 0
  vim.fn.system = function(...)
    sys_calls = sys_calls + 1
    return orig_system(...)
  end
  local ports2 = process.get_listening_ports(false)
  vim.fn.system = orig_system
  assert_ok(type(ports1) == "table" and type(ports2) == "table", "get_listening_ports returns table")
  assert_ok(sys_calls == 0, "get_listening_ports serves cached result (even if empty) with 0 shell spawns (got " .. sys_calls .. ")")

  print("  OK terminal-enhancement (ports cache, fast terminal list, status_bar cleanup, O(1) autocomplete)")
end

-- =============================================================================
-- 7. super-csv.nvim
-- =============================================================================
print(">>> [7/11] Testing super-csv.nvim UI performance...")
do
  local csv_parser = require("super-csv.engine.parser")
  local csv_modals = require("super-csv.ui.modals")

  local t0 = uv.hrtime()
  local parsed_rows = {}
  for i = 1, 2000 do
    parsed_rows[i] = csv_parser.parse_line(string.format('%d,"User, %d",active,%.2f,2026-12-18', i, i, i * 1.5), ",")
  end
  local parse_ms = elapsed_ms(t0)
  assert_ok(#parsed_rows == 2000 and #parsed_rows[1] == 5, "super-csv parses 2000 RFC4180 CSV rows accurately")
  assert_ok(parse_ms < 80, string.format("2000 CSV line parses < 80ms (took %.2fms)", parse_ms))

  local t1 = uv.hrtime()
  for i = 1, 2000 do
    local col = csv_parser.col_to_excel((i % 200) + 1)
    if i == 26 then
      assert_ok(col == "AA", "col_to_excel(27) == 'AA'")
    end
  end
  local col_ms = elapsed_ms(t1)
  assert_ok(col_ms < 15, string.format("2000 cached col_to_excel lookups < 15ms (took %.2fms)", col_ms))

  local hbuf, hwin = csv_modals.open_help()
  assert_ok(hwin and vim.api.nvim_win_is_valid(hwin), "super-csv colorful help modal opens cleanly")
  local hmarks = vim.api.nvim_buf_get_extmarks(hbuf, -1, 0, -1, { details = true })
  assert_ok(#hmarks >= 50, "super-csv help modal applies colorful extmark highlights (got " .. #hmarks .. ")")
  pcall(vim.api.nvim_win_close, hwin, true)
  print(string.format("  OK super-csv (2000 rows=%.2fms, 2000x col_to_excel=%.2fms, help_hl=%d)", parse_ms, col_ms, #hmarks))
end

-- =============================================================================
-- 8. super-harness.nvim
-- =============================================================================
print(">>> [8/11] Testing super-harness.nvim UI performance...")
do
  local sh = require("super_harness")
  local git = require("super_harness.context.git")
  local adapters = require("super_harness.adapters")
  local cheatsheet = require("super_harness.ui.cheatsheet")

  sh.setup({
    sync = { fs_watch = false, silent_autoread = false },
    ide = { enabled = false },
  })

  local harness_dir = git_root .. "/super-harness.nvim"
  local root1 = git.git_root(harness_dir)
  assert_ok(root1 ~= nil and root1 ~= "", "super-harness git_root resolves repository")

  local orig_system = vim.fn.system
  local git_spawns = 0
  vim.fn.system = function(...)
    git_spawns = git_spawns + 1
    return orig_system(...)
  end
  local t0 = uv.hrtime()
  for _ = 1, 200 do
    git.git_root(harness_dir)
    git.git_branch(harness_dir)
  end
  local git_ms = elapsed_ms(t0)
  vim.fn.system = orig_system
  assert_ok(git_spawns == 0, "super-harness cached git_root/branch spawns 0 subprocesses (got " .. git_spawns .. ")")
  assert_ok(git_ms < 20, string.format("200x cached git_root+branch < 20ms (took %.2fms)", git_ms))

  local t1 = uv.hrtime()
  for _ = 1, 50 do
    adapters.detect_installed()
  end
  local det_ms = elapsed_ms(t1)
  assert_ok(det_ms < 50, string.format("50x cached detect_installed < 50ms (took %.2fms)", det_ms))

  local cwin = cheatsheet.open()
  assert_ok(cwin and vim.api.nvim_win_is_valid(cwin), "super-harness cheatsheet opens cleanly")
  local cmarks = vim.api.nvim_buf_get_extmarks(cheatsheet._buf, cheatsheet._ns, 0, -1, { details = true })
  assert_ok(#cmarks >= 50, "super-harness cheatsheet applies rich colorful highlights (got " .. #cmarks .. ")")
  cheatsheet.close()
  print(string.format("  OK super-harness (200x git=%.2fms/0 procs, 50x detect=%.2fms, help_hl=%d)", git_ms, det_ms, #cmarks))
end

-- =============================================================================
-- 9. super-json.nvim
-- =============================================================================
print(">>> [9/11] Testing super-json.nvim UI performance...")
do
  local jp = require("super_json.core.parser")
  local jf = require("super_json.core.formatter")
  local jhelp = require("super_json.ui.help")

  local items = {}
  for i = 1, 400 do
    items[i] = string.format('{"id":%d,"status":"APPROVED","amount":%.2f,"tags":["a","b"]}', i, i * 3.25)
  end
  local payload = '{"claims":[' .. table.concat(items, ",") .. "]}"

  local t0 = uv.hrtime()
  local ast, err = jp.parse(payload)
  local parse_ms = elapsed_ms(t0)
  assert_ok(ast ~= nil and err == nil, "super-json parses 400-record JSON payload cleanly")
  assert_ok(parse_ms < 120, string.format("super-json AST parse (400 records) < 120ms (took %.2fms)", parse_ms))

  local stats = jp.stats(ast)
  assert_ok(stats and stats.objects >= 401, "super-json AST stats counts objects accurately")

  local minified = jf.encode_ast(ast)
  assert_ok(type(minified) == "string" and #minified > 1000, "super-json formatter encodes AST deterministically")

  local hwin = jhelp.open("table")
  assert_ok(hwin and vim.api.nvim_win_is_valid(hwin), "super-json colorful help modal opens cleanly")
  local hbuf = vim.api.nvim_win_get_buf(hwin)
  local hmarks = vim.api.nvim_buf_get_extmarks(hbuf, -1, 0, -1, { details = true })
  assert_ok(#hmarks >= 30, "super-json help modal applies colorful highlights (got " .. #hmarks .. ")")
  pcall(vim.api.nvim_win_close, hwin, true)
  print(string.format("  OK super-json (400-rec AST=%.2fms, objects=%d, help_hl=%d)", parse_ms, stats.objects, #hmarks))
end

-- =============================================================================
-- 10. super-markdown.nvim
-- =============================================================================
print(">>> [10/11] Testing super-markdown.nvim UI performance...")
do
  local md_toc = require("super-markdown.toc")
  local md_help = require("super-markdown.help")

  local buf = vim.api.nvim_create_buf(true, false)
  local md_lines = { "# Performance Spec" }
  for i = 1, 200 do
    md_lines[#md_lines + 1] = string.format("## Section %d", i)
    md_lines[#md_lines + 1] = "- [ ] REQ-" .. i .. ": Fast heading extraction"
  end
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, md_lines)
  vim.bo[buf].filetype = "markdown"

  local t0 = uv.hrtime()
  local headings = {}
  for _ = 1, 20 do
    md_toc.invalidate_cache(buf)
    headings = md_toc.get_headings(buf)
  end
  local toc_ms = elapsed_ms(t0)
  assert_ok(#headings == 201, "super-markdown extracts all 201 headings (got " .. #headings .. ")")
  assert_ok(toc_ms < 150, string.format("20x TOC extraction on 400-line doc < 150ms (took %.2fms)", toc_ms))

  md_help.open("editor")
  local hwin = vim.api.nvim_get_current_win()
  local hbuf = vim.api.nvim_win_get_buf(hwin)
  local hmarks = vim.api.nvim_buf_get_extmarks(hbuf, -1, 0, -1, { details = true })
  assert_ok(md_help.is_open() and #hmarks >= 100, "super-markdown colorful help popup renders rich highlights (got " .. #hmarks .. ")")
  md_help.close()
  pcall(vim.api.nvim_buf_delete, buf, { force = true })
  print(string.format("  OK super-markdown (20x 201-heading TOC=%.2fms, help_hl=%d)", toc_ms, #hmarks))
end

-- =============================================================================
-- 11. super-rest-master.nvim
-- =============================================================================
print(">>> [11/11] Testing super-rest-master.nvim UI performance...")
do
  local req_parser = require("super-rest-master.parser.request")
  local rest_cs = require("super-rest-master.ui.cheatsheet")

  local buf = vim.api.nvim_create_buf(true, false)
  local http_lines = {
    "@baseUrl = https://api.example.com",
    "@token = secret-token-123",
    "",
  }
  for i = 1, 60 do
    http_lines[#http_lines + 1] = "### request-" .. i
    http_lines[#http_lines + 1] = "GET {{baseUrl}}/items/" .. i
    http_lines[#http_lines + 1] = "Authorization: Bearer {{token}}"
    http_lines[#http_lines + 1] = ""
  end
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, http_lines)
  vim.bo[buf].filetype = "http"

  local t0 = uv.hrtime()
  local req = nil
  for _ = 1, 50 do
    req = req_parser.get_request_at_cursor(buf, 120)
  end
  local parse_ms = elapsed_ms(t0)
  assert_ok(req ~= nil and req.method == "GET", "super-rest-master parses HTTP request block at cursor")
  assert_ok(req and req.url:find("https://api.example.com/items/", 1, true) ~= nil, "super-rest-master interpolates @baseUrl variable")
  assert_ok(parse_ms < 100, string.format("50x request parses on 60-request buffer < 100ms (took %.2fms)", parse_ms))

  local cwin = rest_cs.open()
  assert_ok(cwin and vim.api.nvim_win_is_valid(cwin), "super-rest-master colorful cheatsheet opens cleanly")
  local cmarks = vim.api.nvim_buf_get_extmarks(rest_cs._buf, rest_cs._ns, 0, -1, { details = true })
  assert_ok(#cmarks >= 50, "super-rest-master cheatsheet applies rich colorful highlights (got " .. #cmarks .. ")")
  rest_cs.close()
  pcall(vim.api.nvim_buf_delete, buf, { force = true })
  print(string.format("  OK super-rest-master (50x parse=%.2fms, help_hl=%d)", parse_ms, #cmarks))
end

vim.fn.delete(tmp_root, "rf")

print(string.format("\n=============================================="))
print(string.format("UI Performance Suite: %d passed, %d failed", passed, failed))
print(string.format("=============================================="))
if failed > 0 then
  vim.cmd("cq 1")
end
