-- Automatic command registration for terminal_enhancement.nvim
local term_enh = require("terminal_enhancement")
local config = require("terminal_enhancement.config")

local function get_term_ids()
  local matches = {}
  for _, item in ipairs(term_enh.get_active_terminals({ fast = true })) do
    table.insert(matches, item.id)
  end
  return matches
end

vim.api.nvim_create_user_command("TermToggle", function(opts)
  local dir = opts.args ~= "" and opts.args:lower() or nil
  term_enh.toggle(dir)
end, {
  nargs = "?",
  complete = function()
    return { "float", "horizontal", "vertical" }
  end,
  desc = "Toggle persistent terminal (float, horizontal, vertical)",
})

vim.api.nvim_create_user_command("TermFloat", function()
  term_enh.toggle("float")
end, { desc = "Open floating terminal" })

vim.api.nvim_create_user_command("TermSplit", function(opts)
  local dir = opts.args ~= "" and opts.args:lower() or "horizontal"
  term_enh.toggle(dir)
end, {
  nargs = "?",
  complete = function()
    return { "horizontal", "vertical" }
  end,
  desc = "Open split terminal",
})

vim.api.nvim_create_user_command("TermHide", function(opts)
  local arg = opts.args ~= "" and opts.args or nil
  term_enh.hide(arg)
end, {
  nargs = "?",
  complete = get_term_ids,
  desc = "Hide terminal window (current or specified) without closing process",
})

vim.api.nvim_create_user_command("TermHideAll", function()
  term_enh.hide_all()
end, {
  desc = "Hide all open terminal windows without terminating background jobs",
})

vim.api.nvim_create_user_command("TermShow", function(opts)
  local arg = opts.args ~= "" and opts.args or nil
  term_enh.show(arg)
end, {
  nargs = "?",
  complete = get_term_ids,
  desc = "Show/open hidden terminal without restarting or killing session",
})

vim.api.nvim_create_user_command("TermShowAll", function(opts)
  local dir = opts.args ~= "" and opts.args:lower() or nil
  term_enh.show_all(dir)
end, {
  nargs = "?",
  complete = function()
    return { "float", "horizontal", "vertical" }
  end,
  desc = "Unhide and show all hidden terminal windows at once",
})

vim.api.nvim_create_user_command("TermUnhideAll", function(opts)
  local dir = opts.args ~= "" and opts.args:lower() or nil
  term_enh.show_all(dir)
end, {
  nargs = "?",
  complete = function()
    return { "float", "horizontal", "vertical" }
  end,
  desc = "Unhide and show all hidden terminal windows at once",
})

vim.api.nvim_create_user_command("TermUnhide", function()
  term_enh.unhide_picker()
end, {
  desc = "Interactive multi-select picker to inspect, check, and unhide hidden terminals",
})

vim.api.nvim_create_user_command("TermShowPicker", function()
  term_enh.unhide_picker()
end, {
  desc = "Interactive multi-select picker to inspect, check, and unhide hidden terminals",
})

vim.api.nvim_create_user_command("TermTool", function(opts)
  local tool = opts.args
  if tool == "" then
    vim.notify("[TermEnhance] Specify tool name: lazygit, htop, agy, python, node", vim.log.levels.WARN)
    return
  end
  term_enh.open_tool(tool)
end, {
  nargs = 1,
  complete = function(_, line)
    local matches = {}
    local input = line:match("TermTool%s+(.*)$") or ""
    for name, _ in pairs(config.options.tools) do
      if vim.startswith(name, input) then
        table.insert(matches, name)
      end
    end
    return matches
  end,
  desc = "Open dedicated tool terminal (lazygit, htop, agy, etc.)",
})

vim.api.nvim_create_user_command("TermPrompt", function(opts)
  term_enh.prompt({ initial_text = opts.args })
end, {
  nargs = "?",
  desc = "Interactive command bar with Fish-like live dimmed autocomplete & history ghost text",
})

vim.api.nvim_create_user_command("TermExec", function(opts)
  term_enh.prompt({ initial_text = opts.args })
end, {
  nargs = "?",
  desc = "Interactive command runner with Fish-like ghost text completion",
})

vim.api.nvim_create_user_command("TermRun", function(opts)
  if opts.args == "" then
    term_enh.prompt()
    return
  end
  term_enh.run(opts.args)
end, {
  nargs = "*",
  desc = "Run shell command in terminal (opens Fish ghost-text prompt if no command provided)",
})

vim.api.nvim_create_user_command("TermSend", function(opts)
  local subcmd = opts.args ~= "" and opts.args:lower() or nil

  if subcmd == "line" then
    term_enh.send_line()
  elseif subcmd == "block" then
    term_enh.send_block()
  elseif subcmd == "step" then
    term_enh.send_step()
  elseif subcmd == "file" then
    term_enh.send_file()
  elseif subcmd == "visual" then
    term_enh.send_visual()
  elseif subcmd == "single" or subcmd == "one" then
    local l1 = opts.range ~= 0 and opts.line1 or nil
    local l2 = opts.range ~= 0 and opts.line2 or nil
    term_enh.send_joined(l1, l2, "join_single")
  elseif subcmd == "backslash" or subcmd == "\\" then
    local l1 = opts.range ~= 0 and opts.line1 or nil
    local l2 = opts.range ~= 0 and opts.line2 or nil
    term_enh.send_joined(l1, l2, "join_backslash")
  elseif subcmd == "backtick" or subcmd == "`" then
    local l1 = opts.range ~= 0 and opts.line1 or nil
    local l2 = opts.range ~= 0 and opts.line2 or nil
    term_enh.send_joined(l1, l2, "join_backtick")
  elseif subcmd == "and" or subcmd == "&&" then
    local l1 = opts.range ~= 0 and opts.line1 or nil
    local l2 = opts.range ~= 0 and opts.line2 or nil
    term_enh.send_joined(l1, l2, "join_and")
  elseif subcmd == "joined" or subcmd == "continuation" then
    local l1 = opts.range ~= 0 and opts.line1 or nil
    local l2 = opts.range ~= 0 and opts.line2 or nil
    term_enh.send_joined(l1, l2, "join_continuation")
  elseif subcmd == "last" or subcmd == "outcome" then
    term_enh.show_last_output()
  elseif subcmd == "history" then
    term_enh.show_history()
  elseif subcmd == "copy_output" or subcmd == "copy" then
    term_enh.copy_last_output()
  elseif subcmd == "copy_command" or subcmd == "copy_cmd" then
    term_enh.copy_last_command()
  elseif subcmd == "paste_output" or subcmd == "paste" then
    term_enh.paste_last_output()
  elseif subcmd == "toggle_copy" then
    term_enh.toggle_copy_output()
  elseif subcmd == "toggle_paste" then
    term_enh.toggle_paste_output()
  elseif opts.range ~= 0 then
    term_enh.send_selection(opts.line1, opts.line2, "raw")
  else
    term_enh.send_line()
  end
end, {
  range = true,
  nargs = "?",
  complete = function()
    return {
      "line",
      "block",
      "step",
      "file",
      "visual",
      "single",
      "backslash",
      "backtick",
      "continuation",
      "and",
      "last",
      "outcome",
      "history",
      "copy_output",
      "copy_command",
      "paste_output",
      "toggle_copy",
      "toggle_paste",
    }
  end,
  desc = "Send code (line, block, step, file, visual) or manage outcome history",
})

vim.api.nvim_create_user_command("TermSendLine", function()
  term_enh.send_line()
end, { desc = "Send current line or inline command with prompt stripping" })

vim.api.nvim_create_user_command("TermSendBlock", function()
  term_enh.send_block()
end, { desc = "Send current code block (Markdown fence or Treesitter node)" })

vim.api.nvim_create_user_command("TermSendStep", function()
  term_enh.send_step()
end, { desc = "Send current command and step cursor to next line" })

vim.api.nvim_create_user_command("TermSendFile", function()
  term_enh.send_file()
end, { desc = "Send entire buffer/file to target terminal" })

vim.api.nvim_create_user_command("TermOutcome", function()
  term_enh.show_last_output()
end, { desc = "Show floating modal of the last terminal execution outcome" })

vim.api.nvim_create_user_command("TermHistory", function()
  term_enh.show_history()
end, { desc = "Show interactive terminal execution history" })

vim.api.nvim_create_user_command("TermCopyOutput", function()
  term_enh.copy_last_output()
end, { desc = "Copy last terminal execution outcome to clipboard" })

vim.api.nvim_create_user_command("TermPasteOutput", function()
  term_enh.paste_last_output()
end, { desc = "Paste last terminal execution outcome as commented lines below cursor" })

vim.api.nvim_create_user_command("TermToggleCopy", function()
  term_enh.toggle_copy_output()
end, { desc = "Toggle auto-copying outcome to clipboard" })

vim.api.nvim_create_user_command("TermTogglePaste", function()
  term_enh.toggle_paste_output()
end, { desc = "Toggle auto-pasting outcome into buffer" })

vim.api.nvim_create_user_command("TermSendJoined", function(opts)
  local arg = opts.args ~= "" and opts.args or nil
  local l1 = opts.range ~= 0 and opts.line1 or nil
  local l2 = opts.range ~= 0 and opts.line2 or nil
  term_enh.send_joined(l1, l2, arg)
end, {
  range = true,
  nargs = "?",
  complete = function()
    return { "single", "continuation", "backslash", "backtick", "and" }
  end,
  desc = "Send lines combined into one line (single), with \\ or ` continuation, or &&",
})

vim.api.nvim_create_user_command("TermSelect", function()
  term_enh.filter_interactive()
end, {
  desc = "Interactive quick-filter modal to search and switch target terminal",
})

vim.api.nvim_create_user_command("TermPicker", function(opts)
  local arg = opts.args ~= "" and opts.args or nil
  term_enh.filter_interactive({ use_snacks = (arg == "snacks") })
end, {
  nargs = "?",
  complete = function()
    return { "native", "snacks" }
  end,
  desc = "Open interactive live-filter terminal switcher: :TermPicker [native|snacks]",
})

vim.api.nvim_create_user_command("TermSwitch", function(opts)
  local arg = opts.args ~= "" and opts.args or nil
  if arg then
    term_enh.focus(arg)
  else
    term_enh.filter_interactive()
  end
end, {
  nargs = "?",
  complete = get_term_ids,
  desc = "Switch to terminal by name or open live filter picker: :TermSwitch [term_id]",
})

vim.api.nvim_create_user_command("TermFind", function()
  term_enh.filter_interactive()
end, {
  desc = "Live filter and search active terminals",
})

vim.api.nvim_create_user_command("TermTarget", function(opts)
  local arg = opts.args
  if arg and arg ~= "" then
    require("terminal_enhancement.core.terminal").set_default_target(arg)
  else
    term_enh.filter_interactive()
  end
end, {
  nargs = "?",
  complete = get_term_ids,
  desc = "Set or switch default target terminal for code execution",
})

vim.api.nvim_create_user_command("TermBuffer", function(opts)
  local arg = opts.args ~= "" and opts.args or nil
  require("terminal_enhancement.core.terminal").open_as_buffer(arg)
end, {
  nargs = "?",
  complete = get_term_ids,
  desc = "Open terminal directly into current window as a regular buffer",
})

vim.api.nvim_create_user_command("TermList", function()
  term_enh.filter_interactive()
end, {
  desc = "List and switch active terminal instances (Interactive Switcher)",
})

vim.api.nvim_create_user_command("TermKill", function(opts)
  local arg = opts.args ~= "" and opts.args or nil
  if arg then
    local ok, msg = term_enh.kill(arg)
    if ok then
      vim.notify("[TermEnhance] " .. msg, vim.log.levels.INFO)
    else
      vim.notify("[TermEnhance] " .. msg, vim.log.levels.WARN)
    end
  else
    term_enh.kill_interactive()
  end
end, {
  nargs = "?",
  complete = function()
    local matches = { "hidden", "all" }
    for _, id in ipairs(get_term_ids()) do
      table.insert(matches, id)
    end
    return matches
  end,
  desc = "Kill terminal buffer/process or open interactive kill selector",
})

vim.api.nvim_create_user_command("TermClean", function()
  term_enh.kill_hidden()
end, {
  desc = "Kill and purge all hidden/background terminal buffers",
})

vim.api.nvim_create_user_command("TermKillHidden", function()
  term_enh.kill_hidden()
end, {
  desc = "Kill and purge all hidden/background terminal buffers",
})

vim.api.nvim_create_user_command("TermKillAll", function()
  term_enh.kill_all()
end, {
  desc = "Kill and terminate all active terminal sessions",
})

vim.api.nvim_create_user_command("TermRename", function(opts)
  local arg = opts.args ~= "" and opts.args or nil
  term_enh.rename_interactive(arg)
end, {
  nargs = "?",
  complete = get_term_ids,
  desc = "Rename terminal session or open interactive rename prompt",
})

vim.api.nvim_create_user_command("TermKillPort", function(opts)
  local args = vim.split(vim.trim(opts.args), "%s+")
  local port = tonumber(args[1])
  local sig = args[2]

  if not port then
    term_enh.kill_port_interactive()
    return
  end

  local ok, msg = term_enh.kill_port(port, sig)
  if ok then
    vim.notify("[TermEnhance] 🛑 " .. msg, vim.log.levels.INFO)
  else
    vim.notify("[TermEnhance] " .. msg, vim.log.levels.WARN)
  end
end, {
  nargs = "*",
  desc = "Kill process listening on a port: :TermKillPort <port> [signal]",
})

vim.api.nvim_create_user_command("TermSignal", function(opts)
  local args = vim.split(vim.trim(opts.args), "%s+")
  local sig = args[1]
  local term_id = args[2]

  if not sig or sig == "" then
    term_enh.send_signal_interactive(term_id)
    return
  end

  local ok, msg = term_enh.send_signal(term_id, sig)
  if ok then
    vim.notify("[TermEnhance] 📡 " .. msg, vim.log.levels.INFO)
  else
    vim.notify("[TermEnhance] " .. msg, vim.log.levels.WARN)
  end
end, {
  nargs = "*",
  complete = function()
    return { "SIGTERM", "SIGKILL", "SIGINT", "SIGHUP", "SIGQUIT", "SIGSTOP", "SIGCONT" }
  end,
  desc = "Send POSIX signal to terminal process: :TermSignal <signal> [term_id]",
})

vim.api.nvim_create_user_command("TermInterrupt", function(opts)
  local arg = opts.args ~= "" and opts.args or nil
  local ok, msg = term_enh.send_interrupt(arg)
  if ok then
    vim.notify("[TermEnhance] ⚡ " .. msg, vim.log.levels.INFO)
  end
end, {
  nargs = "?",
  complete = get_term_ids,
  desc = "Send interrupt (Ctrl+C / SIGINT) to terminal",
})

vim.api.nvim_create_user_command("TermKillTree", function(opts)
  local args = vim.split(vim.trim(opts.args), "%s+")
  local term_id = args[1] ~= "" and args[1] or nil
  local sig = args[2]

  local ok, msg = term_enh.kill_tree(term_id, sig)
  if ok then
    vim.notify("[TermEnhance] 🛑 " .. msg, vim.log.levels.INFO)
  else
    vim.notify("[TermEnhance] " .. msg, vim.log.levels.WARN)
  end
end, {
  nargs = "*",
  complete = get_term_ids,
  desc = "Kill child process tree without closing terminal: :TermKillTree [term_id] [signal]",
})

vim.api.nvim_create_user_command("TermInfo", function(opts)
  local arg = opts.args ~= "" and opts.args or nil
  local info = term_enh.get_terminal_info(arg)
  if not info then
    vim.notify("[TermEnhance] No terminal found to inspect.", vim.log.levels.WARN)
    return
  end

  local is_enh = require("terminal_enhancement.core.features").is_enabled(info.buf)
  local lines = {
    string.format("Terminal Diagnostics for '%s' (Buf #%d):", info.id, info.buf),
    string.format(" • Plugin Enhanced: %s", is_enh and "ON" or "OFF"),
    string.format(" • Shell Type: %s", info.shell_type:upper()),
    string.format(" • Root Shell PID: %s", info.root_pid and tostring(info.root_pid) or "none"),
  }

  if info.fg_process and info.fg_process.pid ~= info.root_pid then
    table.insert(lines, string.format(" • Foreground Process: '%s' (PID %d)", info.fg_process.comm, info.fg_process.pid))
    table.insert(lines, string.format("   Command: %s", info.fg_process.cmdline))
  else
    table.insert(lines, " • Foreground Process: [Idle at shell prompt]")
  end

  if info.ports and #info.ports > 0 then
    local p_strs = {}
    for _, p in ipairs(info.ports) do
      table.insert(p_strs, string.format(":%d (%s, PID %s)", p.port, p.proto:upper(), tostring(p.pid or "unknown")))
    end
    table.insert(lines, string.format(" • Active Listening Ports: %s", table.concat(p_strs, ", ")))
  else
    table.insert(lines, " • Active Listening Ports: None")
  end

  if #info.tree > 1 then
    table.insert(lines, string.format(" • Process Tree (%d processes):", #info.tree))
    for idx, proc in ipairs(info.tree) do
      table.insert(lines, string.format("   [%d] PID %d: %s (%s)", idx, proc.pid, proc.comm, proc.cmdline:sub(1, 60)))
    end
  end

  vim.notify(table.concat(lines, "\n"), vim.log.levels.INFO)
end, {
  nargs = "?",
  complete = get_term_ids,
  desc = "Inspect terminal shell, process tree, and listening ports: :TermInfo [term_id]",
})

vim.api.nvim_create_user_command("TermStatusBarToggle", function()
  term_enh.toggle_status_bar()
end, {
  desc = "Toggle terminal lower status bar",
})

vim.api.nvim_create_user_command("TermStatus", function()
  term_enh.toggle_status_bar()
end, {
  desc = "Toggle terminal lower status bar",
})

vim.api.nvim_create_user_command("TermStickyToggle", function()
  term_enh.toggle_status_bar()
end, {
  desc = "Toggle terminal lower status bar (legacy alias)",
})

vim.api.nvim_create_user_command("TermSticky", function()
  term_enh.toggle_status_bar()
end, {
  desc = "Toggle terminal lower status bar (legacy alias)",
})

vim.api.nvim_create_user_command("TermZoom", function()
  term_enh.toggle_zoom()
end, {
  desc = "Toggle maximize / fullscreen zoom for active terminal window (float or split)",
})

vim.api.nvim_create_user_command("TermMaximize", function()
  term_enh.toggle_zoom()
end, {
  desc = "Toggle maximize / fullscreen zoom for active terminal window (float or split)",
})

-- SendToTerminal command compatibility & multiplexer dispatch
local send_subcommands = {
  line = function() term_enh.send_line() end,
  block = function() term_enh.send_block() end,
  visual = function() term_enh.send_visual() end,
  step = function() term_enh.send_step() end,
  file = function() term_enh.send_file() end,
  motion = function() term_enh.send_motion() end,
  select = function() term_enh.select_target() end,
  select_terminal = function() term_enh.select_target() end,
  history = function() term_enh.show_history() end,
  last = function() term_enh.show_last_output() end,
  show_last = function() term_enh.show_last_output() end,
  copy_output = function() term_enh.copy_last_output() end,
  copy_command = function() term_enh.copy_last_command() end,
  paste_output = function() term_enh.paste_last_output() end,
  toggle_paste = function() term_enh.toggle_paste_output() end,
  toggle_paste_output = function() term_enh.toggle_paste_output() end,
  toggle_copy = function() term_enh.toggle_copy_output() end,
  status = function()
    local opts = config.options
    local hist_opts = opts.history or {}
    local lines = {
      "=== Terminal Enhancement & Dispatch Status ===",
      string.format("  Backend:                 %s", opts.backend or "auto"),
      string.format("  Bracketed Paste:         %s", opts.bracketed_paste and "ON" or "OFF"),
      string.format("  History Tracking:        %s", hist_opts.enabled and "ON" or "OFF"),
      string.format("  Auto Paste Output:       %s", hist_opts.paste_output_to_buffer and "ON" or "OFF"),
      string.format("  Auto Copy Output:        %s", hist_opts.copy_output_to_clipboard and "ON" or "OFF"),
      string.format("  Active Terminals:        %d", #term_enh.get_active_terminals()),
    }
    vim.notify(table.concat(lines, "\n"), vim.log.levels.INFO)
  end,
}

vim.api.nvim_create_user_command("SendToTerminal", function(opts)
  local arg = opts.fargs[1] or "line"
  local handler = send_subcommands[arg]
  if handler then
    handler(opts.fargs)
  else
    vim.notify(string.format("[TermEnhance] Unknown SendToTerminal subcommand: %s", arg), vim.log.levels.ERROR)
  end
end, {
  nargs = "*",
  range = true,
  complete = function(arg_lead, cmd_line, _)
    local parts = vim.split(cmd_line, "%s+")
    if #parts <= 2 then
      local items = {
        "line", "block", "visual", "step", "file", "motion",
        "select", "select_terminal", "history", "last", "show_last",
        "copy_output", "copy_command", "paste_output",
        "toggle_paste", "toggle_paste_output", "toggle_copy", "status",
      }
      local matches = {}
      for _, item in ipairs(items) do
        if item:find("^" .. arg_lead) then
          table.insert(matches, item)
        end
      end
      return matches
    end
    return {}
  end,
  desc = "Send code snippets, manage terminal targets, toggle features, or inspect history",
})

-- Tmux Multi-Environment Session Manager Commands (Local, WSL, SSH, Custom VM)
local function get_tmux_target_names()
  local matches = {}
  for _, t in ipairs(term_enh.tmux.get_targets()) do
    table.insert(matches, t.name)
  end
  return matches
end

vim.api.nvim_create_user_command("TermTmux", function(opts)
  local arg = opts.args ~= "" and opts.args or nil
  term_enh.tmux_picker(arg)
end, {
  nargs = "?",
  complete = get_tmux_target_names,
  desc = "Interactive Tmux Session Manager (Local/WSL/SSH): :TermTmux [target]",
})

vim.api.nvim_create_user_command("TermTmuxTarget", function(opts)
  local arg = opts.args ~= "" and opts.args or nil
  if arg then
    term_enh.tmux.set_active_target(arg)
  else
    term_enh.tmux_targets()
  end
end, {
  nargs = "?",
  complete = get_tmux_target_names,
  desc = "Switch or inspect active Tmux Target / VM: :TermTmuxTarget [target]",
})

vim.api.nvim_create_user_command("TermTmuxNew", function(opts)
  local arg = opts.args ~= "" and opts.args or nil
  term_enh.tmux_new(arg)
end, {
  nargs = "?",
  complete = get_tmux_target_names,
  desc = "Create & attach to new Tmux session on target: :TermTmuxNew [target]",
})

vim.api.nvim_create_user_command("TermTmuxAdd", function()
  term_enh.tmux_add_target()
end, {
  desc = "Register a new Tmux Target (WSL Distro, SSH Host, or custom command)",
})

vim.api.nvim_create_user_command("TermTmuxProject", function(opts)
  local arg = opts.args ~= "" and opts.args or nil
  term_enh.tmux_project(arg)
end, {
  nargs = "?",
  complete = get_tmux_target_names,
  desc = "Instant Tmux session from project/workspace/zoxide: :TermTmuxProject [target]",
})

vim.api.nvim_create_user_command("TermTmuxWindows", function(opts)
  local parts = vim.split(vim.trim(opts.args), "%s+")
  local sess = parts[1] ~= "" and parts[1] or nil
  local tgt = parts[2]
  if sess then
    term_enh.tmux_windows(tgt or term_enh.tmux.active_target, sess)
  else
    term_enh.tmux_picker(tgt)
  end
end, {
  nargs = "*",
  desc = "Drill down into windows of a tmux session: :TermTmuxWindows <session> [target]",
})

vim.api.nvim_create_user_command("TermTmuxRename", function(opts)
  local parts = vim.split(vim.trim(opts.args), "%s+")
  local old_name = parts[1]
  local new_name = parts[2]
  local tgt = parts[3]
  if not old_name or not new_name then
    vim.notify("[TermEnhance] Usage: :TermTmuxRename <old_name> <new_name> [target]", vim.log.levels.WARN)
    return
  end
  local ok, msg = term_enh.tmux_rename(old_name, new_name, tgt)
  if ok then
    vim.notify("[TermEnhance] " .. msg, vim.log.levels.INFO)
  else
    vim.notify("[TermEnhance] " .. msg, vim.log.levels.WARN)
  end
end, {
  nargs = "+",
  desc = "Rename a tmux session: :TermTmuxRename <old_name> <new_name> [target]",
})

vim.api.nvim_create_user_command("TermTmuxSend", function(opts)
  local text = opts.args
  if text == "" then
    vim.notify("[TermEnhance] Usage: :TermTmuxSend <command_or_text>", vim.log.levels.WARN)
    return
  end
  local ok, msg = term_enh.tmux_send(text)
  if ok then
    vim.notify("[TermEnhance] " .. msg, vim.log.levels.INFO)
  else
    vim.notify("[TermEnhance] " .. msg, vim.log.levels.WARN)
  end
end, {
  nargs = "+",
  desc = "Send command headlessly to active tmux target session: :TermTmuxSend <text>",
})




-- Per-terminal plugin enable / disable switches
vim.api.nvim_create_user_command("TermEnable", function(opts)
  local arg = opts.args ~= "" and opts.args or nil
  term_enh.enable(arg)
end, {
  nargs = "?",
  complete = get_term_ids,
  desc = "Turn terminal-enhancement ON for current or specified terminal: :TermEnable [term_id]",
})

vim.api.nvim_create_user_command("TermDisable", function(opts)
  local arg = opts.args ~= "" and opts.args or nil
  term_enh.disable(arg)
end, {
  nargs = "?",
  complete = get_term_ids,
  desc = "Turn terminal-enhancement OFF for current or specified terminal: :TermDisable [term_id]",
})

vim.api.nvim_create_user_command("TermToggleEnable", function(opts)
  local arg = opts.args ~= "" and opts.args or nil
  term_enh.toggle_enabled(arg)
end, {
  nargs = "?",
  complete = get_term_ids,
  desc = "Toggle terminal-enhancement ON/OFF for current or specified terminal: :TermToggleEnable [term_id]",
})

-- Performance feature switches (per terminal)
vim.api.nvim_create_user_command("TermLite", function()
  require("terminal_enhancement.core.features").toggle_lite()
end, { desc = "Toggle lite mode (send-only, all optional features off) for current terminal" })

vim.api.nvim_create_user_command("TermFeature", function(opts)
  local features = require("terminal_enhancement.core.features")
  local name, state = opts.fargs[1], opts.fargs[2]
  if not name then
    return features.pick()
  end
  local value = nil
  if state == "on" then value = true elseif state == "off" then value = false end
  features.set(nil, name, value)
end, {
  nargs = "*",
  complete = function(_, line)
    local n = #vim.split(line, "%s+")
    if n <= 2 then
      return require("terminal_enhancement.core.features").order
    end
    return { "on", "off", "toggle" }
  end,
  desc = "Toggle a performance feature for current terminal: :TermFeature [name] [on|off|toggle]",
})

vim.api.nvim_create_user_command("TermScrollback", function(opts)
  local arg = opts.args ~= "" and opts.args or nil
  term_enh.scrollback(arg)
end, {
  nargs = "?",
  complete = function()
    local items = get_term_ids()
    for _, f in ipairs(require("terminal_enhancement.core.lazy_scrollback").list_logs()) do
      table.insert(items, f)
    end
    return items
  end,
  desc = "Open lazy paged scrollback viewer for current terminal or saved <buffer_name>.log",
})

vim.api.nvim_create_user_command("TermLog", function(opts)
  local ls = require("terminal_enhancement.core.lazy_scrollback")
  if opts.args ~= "" then
    return ls.open_viewer(opts.args)
  end
  local path = ls.get_log_path()
  if path then
    vim.notify("[TermEnhance] Log file: " .. path, vim.log.levels.INFO)
    return ls.open_viewer()
  end
  local logs = ls.list_logs()
  if #logs == 0 then
    vim.notify("[TermEnhance] No saved terminal logs in " .. ls.get_log_dir(), vim.log.levels.INFO)
    return
  end
  vim.ui.select(logs, { prompt = "Open Terminal Log (Lazy Paged):" }, function(choice)
    if choice then
      ls.open_viewer(choice)
    end
  end)
end, {
  nargs = "?",
  complete = function()
    return require("terminal_enhancement.core.lazy_scrollback").list_logs()
  end,
  desc = "View current or saved terminal <buffer_name>.log lazily on demand",
})

vim.api.nvim_create_user_command("TermLogPrune", function(opts)
  local ls = require("terminal_enhancement.core.lazy_scrollback")
  local days = opts.args ~= "" and tonumber(opts.args) or nil
  local removed = ls.prune_old_logs(days)
  local effective = days or (config.options.lazy_scrollback and config.options.lazy_scrollback.retention_days) or 7
  vim.notify(string.format("[TermEnhance] Pruned %d terminal log(s) older than %s day(s).", removed, tostring(effective)), vim.log.levels.INFO)
end, {
  nargs = "?",
  desc = "Prune saved terminal logs older than N days (default: config.lazy_scrollback.retention_days)",
})
