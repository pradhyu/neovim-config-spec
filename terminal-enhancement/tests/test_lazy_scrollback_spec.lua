-- Tests for terminal-enhancement cross-platform lazy scrollback & persistent <buffer_name>.log
local te = require("terminal_enhancement")
local ls = require("terminal_enhancement.core.lazy_scrollback")

local function assert_true(cond, msg)
  if not cond then
    error("ASSERTION FAILED: " .. (msg or "expected true"))
  end
end

local function assert_eq(a, b, msg)
  if a ~= b then
    error(string.format("ASSERTION FAILED: %s (expected %s, got %s)", msg or "", vim.inspect(b), vim.inspect(a)))
  end
end

local tmp_dir = vim.fn.tempname() .. "_te_lazy_sb_tests"

te.setup({
  lazy_scrollback = {
    enabled = true,
    live_lines = 500,
    page_bytes = 4096,
    max_bytes = 128 * 1024,
    flush_interval_ms = 20,
    flush_threshold_bytes = 4096,
    keep_logs = true,
    strip_ansi_on_write = true,
    log_dir = tmp_dir,
  },
})

print(">>> [Test 1] Windows-safe filename sanitization...")
local safe = ls._sanitize_filename('C:\\Users\\pk:term<>|?*"name')
assert_true(not safe:match('[<>:"/\\|%?%*]'), "Forbidden Windows chars remained: " .. safe)
print("✓ Windows filename sanitization passed: " .. safe)

print(">>> [Test 2] ANSI & Windows CRLF stripping (including plain-text fast path)...")
assert_eq(ls._clean_chunk("plain text\nline 2\n"), "plain text\nline 2\n", "Plain text fast path")
assert_eq(
  ls._clean_chunk("\27[31mERR\27[0m one\r\n\27]0;title\7two\r\n"),
  "ERR one\ntwo\n",
  "ANSI + CRLF stripping"
)
print("✓ ANSI & CRLF stripping passed")

print(">>> [Test 3] Persistent <buffer_name>.log spool & lazy single-page reads...")
local buf = vim.api.nvim_create_buf(true, false)
vim.api.nvim_buf_set_name(buf, "term://api_server")
local spool = ls.attach(buf, "api_server")
assert_true(spool ~= nil, "Spool should attach")
local expected_fname = os.date("%Y-%m-%d") .. "_api_server.log"
assert_eq(vim.fn.fnamemodify(spool.path, ":t"), expected_fname, "Log filename should be <YYYY-MM-DD>_<buffer_name>.log")

for i = 1, 500 do
  ls.on_stdout(buf, { string.format("\27[36mLOG_%04d\27[0m: %s\r", i, string.rep("x", 40)), "" })
end

local log_path = spool.path
ls.detach(buf)
vim.wait(1000, function() return not spool.flushing and spool.fd == nil end, 10)
local st = vim.uv.fs_stat(log_path)
assert_true(st and st.size > 20000, "Log file should persist after detach with full flushed bytes")

-- Read ONLY the last 4 KB page
local last_lines, a_start, a_end, fsize = ls.read_page(log_path, math.max(0, st.size - 4096), 4096)
assert_true(a_start > 0 and a_end == fsize, "Expected partial tail page")
assert_true(#last_lines < 120, "Should only load 1 page of lines, got " .. #last_lines)
assert_true(table.concat(last_lines, "\n"):find("LOG_0500", 1, true) ~= nil, "Missing tail line LOG_0500")
assert_true(table.concat(last_lines, "\n"):find("LOG_0001", 1, true) == nil, "Should not load LOG_0001 in tail page")

-- Read ONLY the first 4 KB page
local first_lines, s0, e0, _ = ls.read_page(log_path, 0, 4096)
assert_true(s0 == 0 and e0 <= 4096, "Expected first page 0..4096")
assert_true(table.concat(first_lines, "\n"):find("LOG_0001", 1, true) ~= nil, "Missing head line LOG_0001")
print(string.format("✓ Persistent api_server.log (%d bytes) & lazy paging passed", fsize))

print(">>> [Test 4] list_logs() & open_viewer() on persisted log...")
local logs = ls.list_logs()
assert_true(vim.tbl_contains(logs, expected_fname), "list_logs should include " .. expected_fname)
local vwin, vbuf = ls.open_viewer(expected_fname)
assert_true(vwin and vbuf and vim.api.nvim_buf_is_valid(vbuf), "Viewer should open")
local vcount = vim.api.nvim_buf_line_count(vbuf)
assert_true(vcount > 10 and vcount < 120, "Viewer should load only one page, got " .. vcount)
pcall(vim.api.nvim_win_close, vwin, true)
print("✓ Viewer opened persisted log lazily (" .. vcount .. " lines loaded)")

print(">>> [Test 5] max_bytes cap enforcement & perf benchmark (2 MB plain text)...")
local buf2 = vim.api.nvim_create_buf(true, false)
vim.api.nvim_buf_set_name(buf2, "term://flood_test")
local sp2 = ls.attach(buf2, "flood_test")
local big_chunk = string.rep("/usr/share/locale/en/LC_MESSAGES/example.mo\n", 1500) -- ~66 KB
local t0 = vim.uv.hrtime()
for _ = 1, 32 do
  local _ = ls._clean_chunk(big_chunk)
end
local clean_ms = (vim.uv.hrtime() - t0) / 1e6
assert_true(clean_ms < 50, string.format("2 MB plain-text fast path too slow: %.2fms", clean_ms))

for _ = 1, 10 do
  ls.on_stdout(buf2, { big_chunk })
end
ls.detach(buf2)
vim.wait(1000, function() return not sp2.flushing and sp2.fd == nil end, 10)
local st2 = vim.uv.fs_stat(sp2.path)
assert_true(st2 and st2.size > 0 and st2.size <= 128 * 1024, "Spool size out of bounds (expected 1..131072): " .. tostring(st2 and st2.size))
print(string.format("✓ max_bytes cap (%d bytes) & 2 MB clean fast-path (%.2f ms) passed", st2.size, clean_ms))

print(">>> [Test 6] End-to-end :terminal flood stays capped at live_lines=500...")
te.toggle("float", "e2e_term")
local inst = require("terminal_enhancement.core.terminal").instances["e2e_term"]
assert_true(inst and inst.job_id and inst.job_id > 0, "E2E terminal failed to start")
assert_true(ls.spools[inst.buf] ~= nil, "E2E spool did not attach")
vim.api.nvim_chan_send(inst.job_id, "find /usr 2>/dev/null | head -n 2000\n")
vim.wait(2500, function()
  local sp = ls.spools[inst.buf]
  local st3 = sp and vim.uv.fs_stat(sp.path)
  return st3 and st3.size > 30000
end, 50)
local live_lines = vim.api.nvim_buf_line_count(inst.buf)
assert_eq(vim.bo[inst.buf].scrollback, 500, "Terminal scrollback should be 500")
assert_true(live_lines <= 600, "Live terminal buffer exceeded bound: " .. live_lines)
print(string.format("✓ E2E terminal stayed lean (%d live lines) while spooling to disk", live_lines))

print(">>> [Test 7] Log retention pruning (retention_days = 7 vs 0)...")
local old_date = os.date("%Y-%m-%d", os.time() - (10 * 86400))
local recent_date = os.date("%Y-%m-%d", os.time() - (3 * 86400))
local old_file = tmp_dir .. "/" .. old_date .. "_stale.log"
local recent_file = tmp_dir .. "/" .. recent_date .. "_recent.log"
for _, p in ipairs({ old_file, recent_file }) do
  local f = assert(io.open(p, "w"))
  f:write("test\n")
  f:close()
end
-- retention_days = 0 disables pruning
assert_eq(ls.prune_old_logs(0), 0, "retention_days=0 should not prune anything")
assert_true(vim.uv.fs_stat(old_file) ~= nil, "Old log should remain when retention_days=0")
-- retention_days = 7 prunes 10-day-old file, keeps 3-day-old file
local pruned = ls.prune_old_logs(7)
assert_true(pruned >= 1, "Expected at least 1 old log pruned")
assert_true(vim.uv.fs_stat(old_file) == nil, "10-day-old log should be deleted")
assert_true(vim.uv.fs_stat(recent_file) ~= nil, "3-day-old log should be kept")
print(string.format("✓ Retention pruning passed (pruned %d old log(s), kept recent)", pruned))

print(">>> [Test 8] Top command breadcrumb (bash/zsh/PowerShell/cmd + float title & split winbar)...")
local sb = require("terminal_enhancement.ui.status_bar")
assert_eq(sb._extract_prompt_command("pk@arch:~/git/spec$ find /usr"), "find /usr", "bash prompt extraction")
assert_eq(sb._extract_prompt_command("❯ git status -sb"), "git status -sb", "starship/zsh prompt extraction")
assert_eq(sb._extract_prompt_command("PS C:\\Users\\pk> Get-ChildItem -Recurse"), "Get-ChildItem -Recurse", "PowerShell prompt extraction")
assert_eq(sb._extract_prompt_command("C:\\Projects> dir /s"), "dir /s", "Windows cmd.exe prompt extraction")
assert_eq(sb._extract_prompt_command("   "), nil, "blank line returns nil")

-- Floating window title breadcrumb
sb.record_command(inst.buf, "cargo test --all", "1.4s")
local fcfg = vim.api.nvim_win_get_config(inst.win)
local title_str = type(fcfg.title) == "table" and table.concat(vim.tbl_map(function(c) return c[1] end, fcfg.title)) or tostring(fcfg.title or "")
assert_true(title_str:find("cargo test --all", 1, true) ~= nil, "Float title missing command breadcrumb: " .. title_str)
assert_true(title_str:find("1.4s", 1, true) ~= nil, "Float title missing duration: " .. title_str)

-- Split window winbar breadcrumb
vim.cmd("botright 10split")
local swin = vim.api.nvim_get_current_win()
vim.api.nvim_win_set_buf(swin, inst.buf)
sb.update_window(swin, inst.buf)
local wb = vim.api.nvim_get_option_value("winbar", { win = swin })
assert_true(wb:find("cargo test --all", 1, true) ~= nil, "Split winbar missing command breadcrumb: " .. wb)
pcall(vim.api.nvim_win_close, swin, true)
print("✓ Top command breadcrumb passed (float title + split winbar)")

vim.fn.delete(tmp_dir, "rf")

print("\n====================================================")
print("🎉 ALL TERMINAL-ENHANCEMENT LAZY SCROLLBACK TESTS PASSED! 🎉")
print("====================================================")
