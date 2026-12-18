-- Unified integration & colorful `?` cheatsheet test suite for all 10 super-* Neovim plugins in ~/git:
--   1. super-buffer.nvim      (buffer_buddy)
--   2. super-csv.nvim         (super-csv)
--   3. super-harness.nvim     (super_harness)
--   4. super-highlighter.nvim (smart_highlighter)
--   5. super-json.nvim        (super_json)
--   6. super-keychord.nvim    (super_keychord)
--   7. super-markdown.nvim    (super-markdown)
--   8. super-perf.nvim        (perf_lens)
--   9. super-rest-master.nvim (super-rest-master)
--  10. super-terminal.nvim    (terminal_enhancement)

local git_root = vim.fn.expand("~/git")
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

local PLUGINS = {
  {
    repo = "super-buffer.nvim",
    plugin_file = "plugin/buffer_buddy.lua",
    cmd = "BufferHelp",
    hl_group = "BufferBuddyHelpTitle",
    open = function()
      local cs = require("buffer_buddy.ui.cheatsheet")
      local win = cs.open()
      return win, cs._buf, cs._ns, cs.close
    end,
  },
  {
    repo = "super-csv.nvim",
    plugin_file = "plugin/super-csv.lua",
    cmd = "SuperCsv",
    hl_group = "SuperCsvHelpTitle",
    open = function()
      local modals = require("super-csv.ui.modals")
      local buf, win = modals.open_help()
      return win, buf, -1, function()
        if win and vim.api.nvim_win_is_valid(win) then
          vim.api.nvim_win_close(win, true)
        end
      end
    end,
  },
  {
    repo = "super-harness.nvim",
    plugin_file = "plugin/super_harness.lua",
    cmd = "SuperHarness",
    hl_group = "SuperHarnessHelpTitle",
    open = function()
      local cs = require("super_harness.ui.cheatsheet")
      local win = cs.open()
      return win, cs._buf, cs._ns, cs.close
    end,
  },
  {
    repo = "super-highlighter.nvim",
    plugin_file = "plugin/smart_highlighter.lua",
    cmd = "SmartHighlightHelp",
    hl_group = "SmartHighlightHelpTitle",
    open = function()
      local cs = require("smart_highlighter.ui.cheatsheet")
      local win = cs.open()
      return win, cs._buf, cs._ns, cs.close
    end,
  },
  {
    repo = "super-json.nvim",
    plugin_file = "plugin/super_json.lua",
    cmd = "SuperJson",
    hl_group = "SuperJsonHelpTitle",
    open = function()
      local help = require("super_json.ui.help")
      local win = help.open("table")
      local buf = vim.api.nvim_win_get_buf(win)
      return win, buf, -1, function()
        if win and vim.api.nvim_win_is_valid(win) then
          vim.api.nvim_win_close(win, true)
        end
      end
    end,
  },
  {
    repo = "super-keychord.nvim",
    plugin_file = "plugin/super_keychord.lua",
    cmd = "SuperKeychordHelp",
    hl_group = "SuperKeychordHelpTitle",
    open = function()
      local cs = require("super_keychord.ui.cheatsheet")
      local win = cs.open()
      return win, cs._buf, cs._ns, cs.close
    end,
  },
  {
    repo = "super-markdown.nvim",
    plugin_file = "plugin/super-markdown.lua",
    cmd = "SuperMarkdown",
    hl_group = "SuperMarkdownHelpSecEditor",
    open = function()
      local help = require("super-markdown.help")
      help.open("editor")
      local win = vim.api.nvim_get_current_win()
      local buf = vim.api.nvim_win_get_buf(win)
      return win, buf, -1, help.close
    end,
  },
  {
    repo = "super-perf.nvim",
    plugin_file = "plugin/perf_lens.lua",
    cmd = "PerfLensHelp",
    hl_group = "PerfLensHelpTitle",
    open = function()
      local cs = require("perf_lens.ui.cheatsheet")
      local win = cs.open()
      return win, cs._buf, cs._ns, cs.close
    end,
  },
  {
    repo = "super-rest-master.nvim",
    plugin_file = "plugin/super-rest-master.lua",
    setup = function()
      require("super-rest-master").setup({})
    end,
    cmd = "RestHelp",
    hl_group = "RestMasterHelpTitle",
    open = function()
      local cs = require("super-rest-master.ui.cheatsheet")
      local win = cs.open()
      return win, cs._buf, cs._ns, cs.close
    end,
  },
  {
    repo = "super-terminal.nvim",
    plugin_file = "plugin/terminal_enhancement.lua",
    setup = function()
      require("terminal_enhancement").setup({})
    end,
    cmd = "TermHelp",
    hl_group = "SuperTermHelpTitle",
    open = function()
      local cs = require("terminal_enhancement.ui.cheatsheet")
      local win = cs.open()
      return win, cs._buf, cs._ns, cs.close
    end,
  },
}

-- Add all 10 super-* repos to runtimepath
for _, p in ipairs(PLUGINS) do
  local dir = git_root .. "/" .. p.repo
  assert_ok(vim.fn.isdirectory(dir) == 1, p.repo .. " exists at " .. dir)
  vim.opt.rtp:append(dir)
end

-- Source plugin entrypoints & verify commands + colorful `?` cheatsheets
for idx, p in ipairs(PLUGINS) do
  print(string.format(">>> [%d/%d] Verifying %s...", idx, #PLUGINS, p.repo))
  local pf = git_root .. "/" .. p.repo .. "/" .. p.plugin_file
  local ok_src, err_src = pcall(vim.cmd.source, pf)
  assert_ok(ok_src, p.repo .. " plugin file sourced cleanly: " .. tostring(err_src))

  if p.setup then
    local ok_setup, err_setup = pcall(p.setup)
    assert_ok(ok_setup, p.repo .. " setup() succeeded: " .. tostring(err_setup))
  end

  assert_ok(vim.fn.exists(":" .. p.cmd) == 2, p.repo .. " registers :" .. p.cmd)

  local ok_open, win, buf, ns, close_fn = pcall(p.open)
  assert_ok(ok_open, p.repo .. " cheatsheet opened without error: " .. tostring(win))
  if ok_open then
    assert_ok(win ~= nil and vim.api.nvim_win_is_valid(win), p.repo .. " cheatsheet window is valid")
    assert_ok(buf ~= nil and vim.api.nvim_buf_is_valid(buf), p.repo .. " cheatsheet buffer is valid")
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    local marks = vim.api.nvim_buf_get_extmarks(buf, ns or -1, 0, -1, { details = true })
    assert_ok(#lines >= 15, p.repo .. " cheatsheet renders >= 15 lines (got " .. #lines .. ")")
    assert_ok(#marks >= 30, p.repo .. " cheatsheet applies >= 30 colorful extmark highlights (got " .. #marks .. ")")

    local hl = vim.api.nvim_get_hl(0, { name = p.hl_group, link = false })
    assert_ok(hl and hl.fg ~= nil, p.repo .. " defines vivid fg color on " .. p.hl_group)

    -- Verify ColorScheme event refreshes highlight groups without losing fg color
    pcall(vim.api.nvim_exec_autocmds, "ColorScheme", {})
    local hl_after = vim.api.nvim_get_hl(0, { name = p.hl_group, link = false })
    assert_ok(hl_after and hl_after.fg ~= nil, p.repo .. " retains vivid fg color after ColorScheme")

    -- Verify `?` keymap is mapped inside the cheatsheet buffer to close/toggle it
    local qmap = vim.fn.maparg("?", "n", false, true)
    assert_ok(type(qmap) == "table" and next(qmap) ~= nil, p.repo .. " maps '?' inside cheatsheet buffer")

    close_fn()
    assert_ok(not vim.api.nvim_win_is_valid(win), p.repo .. " cheatsheet closes cleanly")
    print(string.format("  OK %-24s (:%-18s lines=%2d, highlights=%3d)", p.repo, p.cmd, #lines, #marks))
  end
end

print("\n==============================================")
print(string.format("Super-* 10-Plugin Integration Suite: %d passed, %d failed", passed, failed))
print("==============================================")
if failed > 0 then
  vim.cmd("cq 1")
end
