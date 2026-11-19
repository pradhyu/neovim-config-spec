local utils = require("terminal_enhancement.core.utils")
local config = require("terminal_enhancement.config")

local M = {}

---@class TermHistoryEntry
---@field id integer
---@field timestamp string
---@field src_bufnr integer|nil
---@field file string
---@field line_start integer
---@field line_end integer
---@field lang string
---@field command string
---@field output string
---@field status string ("running"|"completed")

---@type TermHistoryEntry[]
M.entries = {}
local next_id = 1

---Strip ANSI escape sequences and carriage returns from terminal text
---@param text string
---@return string
function M.strip_ansi(text)
  if not text or text == "" then
    return ""
  end

  local cleaned = text
    :gsub("\27%[[0-9;?]*[a-zA-Z]", "")
    :gsub("\27%]%d+;[^\a\27]*[\a\27\\]", "")
    :gsub("\27%([a-zA-Z]", "")
    :gsub("\r", "")

  return cleaned
end

---Determine the appropriate comment prefix for a language
---@param lang string
---@param opts? table
---@return string
function M.get_comment_prefix(lang, opts)
  opts = opts or config.options
  local hist_opts = opts.history or {}
  if hist_opts.comment_prefix then
    return hist_opts.comment_prefix
  end

  local norm = utils.normalize_lang(lang)
  if norm == "powershell" or norm == "pwsh" or norm == "ps1" or norm == "bash"
     or norm == "sh" or norm == "zsh" or norm == "fish" or norm == "python"
     or norm == "r" or norm == "ruby" or norm == "julia" then
    return "# "
  elseif norm == "lua" or norm == "sql" then
    return "-- "
  elseif norm == "javascript" or norm == "typescript" or norm == "c" or norm == "cpp"
     or norm == "rust" or norm == "go" or norm == "java" then
    return "// "
  end

  return "# "
end

---Format output lines with language-specific comment characters
---@param output string
---@param lang string
---@param command? string
---@param opts? table
---@return string[]
function M.format_commented_output(output, lang, command, opts)
  local prefix = M.get_comment_prefix(lang, opts)
  local raw_lines = utils.split_lines(output)
  local commented = {}

  local start_idx = 1
  if #raw_lines > 0 and command and command ~= "" then
    local first_line = utils.trim(raw_lines[1])
    local first_cmd_line = utils.trim(utils.split_lines(command)[1] or "")
    if first_line == first_cmd_line or first_line:match(vim.pesc(first_cmd_line) .. "$") then
      start_idx = 2
    end
  end

  for i = start_idx, #raw_lines do
    local l = raw_lines[i]
    if utils.is_blank(l) then
      table.insert(commented, utils.rtrim(prefix))
    else
      table.insert(commented, prefix .. l)
    end
  end

  return commented
end

---Paste commented output lines directly below the executed command in buffer
---@param bufnr integer
---@param line_end integer (1-indexed line after which to insert)
---@param output string
---@param lang string
---@param command? string
---@param opts? table
---@return boolean success
function M.paste_commented_output_to_buffer(bufnr, line_end, output, lang, command, opts)
  if not bufnr or not vim.api.nvim_buf_is_valid(bufnr) or not vim.bo[bufnr].modifiable then
    return false
  end

  local commented_lines = M.format_commented_output(output, lang, command, opts)
  if #commented_lines == 0 then
    return false
  end

  local total_lines = vim.api.nvim_buf_line_count(bufnr)
  local insert_idx = math.min(line_end, total_lines)

  vim.api.nvim_buf_set_lines(bufnr, insert_idx, insert_idx, false, commented_lines)

  -- Flash highlight the newly inserted output lines
  local highlighter = require("terminal_enhancement.core.highlighter")
  highlighter.flash_lines(bufnr, insert_idx + 1, insert_idx + #commented_lines, opts)

  return true
end

---Format duration into human readable string (e.g. 150ms, 1.25s, 2m 14s)
---@param duration_ms? number
---@return string
function M.format_duration(duration_ms)
  if not duration_ms or duration_ms < 0 then
    return ""
  end
  if duration_ms < 1000 then
    return string.format("%dms", math.floor(duration_ms))
  elseif duration_ms < 60000 then
    return string.format("%.2fs", duration_ms / 1000)
  else
    local mins = math.floor(duration_ms / 60000)
    local secs = (duration_ms % 60000) / 1000
    return string.format("%dm %.1fs", mins, secs)
  end
end

---Add a new history entry
---@param data table
---@return TermHistoryEntry
function M.add_entry(data)
  local opts = config.options
  local hist_opts = opts.history or {}
  if hist_opts.enabled == false then
    return nil
  end

  local uv = vim.uv or vim.loop
  local start_time = uv.hrtime()

  local entry = {
    id = next_id,
    timestamp = os.date("%Y-%m-%d %H:%M:%S"),
    start_hrtime = start_time,
    duration_ms = nil,
    duration_str = nil,
    src_bufnr = data.src_bufnr,
    file = data.file or "[buffer]",
    line_start = data.line_start or 1,
    line_end = data.line_end or 1,
    lang = data.lang or "sh",
    command = data.command or "",
    output = data.output or "",
    status = data.status or "running",
  }
  next_id = next_id + 1

  table.insert(M.entries, 1, entry)

  local max_entries = hist_opts.max_entries or 100
  while #M.entries > max_entries do
    table.remove(M.entries)
  end

  return entry
end

---Copy text to system clipboard and default register
---@param text string
---@param notify? boolean
function M.copy_to_clipboard(text, notify)
  if not text or text == "" then
    return
  end
  vim.fn.setreg("+", text)
  vim.fn.setreg('"', text)
  if notify ~= false then
    local lines = utils.split_lines(text)
    utils.notify(string.format("Outcome copied to clipboard! (%d line%s)", #lines, #lines == 1 and "" or "s"))
  end
end

---Update output for a history entry and optionally paste/copy
---@param entry_id integer
---@param raw_output string
---@param opts? table
function M.update_output(entry_id, raw_output, opts)
  opts = opts or config.options
  local hist_opts = opts.history or {}
  local cleaned = M.strip_ansi(raw_output)
  local uv = vim.uv or vim.loop

  for _, entry in ipairs(M.entries) do
    if entry.id == entry_id then
      entry.output = utils.trim(cleaned)
      entry.status = "completed"

      if entry.start_hrtime then
        local elapsed_ms = (uv.hrtime() - entry.start_hrtime) / 1e6
        entry.duration_ms = elapsed_ms
        entry.duration_str = M.format_duration(elapsed_ms)
      end

      if entry.output ~= "" then
        if hist_opts.copy_output_to_clipboard then
          M.copy_to_clipboard(entry.output, hist_opts.notify_on_copy)
        end

        if hist_opts.paste_output_to_buffer and entry.src_bufnr then
          M.paste_commented_output_to_buffer(entry.src_bufnr, entry.line_end, entry.output, entry.lang, entry.command, opts)
        end
      end
      break
    end
  end
end

---Capture output from terminal buffer after execution
---@param term_bufnr integer
---@param start_line_count integer
---@param entry_id integer
---@param opts? table
function M.capture_terminal_output(term_bufnr, start_line_count, entry_id, opts)
  opts = opts or config.options
  local hist_opts = opts.history or {}
  if not hist_opts.capture_output then
    return
  end
  local features = require("terminal_enhancement.core.features")
  if not features.enabled(term_bufnr, "capture_output") then
    return
  end
  if not features.enabled(term_bufnr, "clipboard") and hist_opts.copy_output_to_clipboard then
    opts = vim.tbl_deep_extend("force", opts, { history = { copy_output_to_clipboard = false } })
  end

  local timeout = hist_opts.capture_timeout or 800

  vim.defer_fn(function()
    if not vim.api.nvim_buf_is_valid(term_bufnr) then
      return
    end

    local cur_line_count = vim.api.nvim_buf_line_count(term_bufnr)
    if cur_line_count >= start_line_count then
      -- Cap captured output so log-spewing commands don't stall on huge
      -- strip_ansi/trim/clipboard work (setreg('+') is a synchronous provider call)
      local max_lines = hist_opts.max_capture_lines or 1000
      local from = math.max(0, start_line_count - 1, cur_line_count - max_lines)
      local lines = vim.api.nvim_buf_get_lines(term_bufnr, from, cur_line_count, false)
      local raw_text = table.concat(lines, "\n")
      M.update_output(entry_id, raw_text, opts)
    end
  end, timeout)
end

---Get the latest execution history entry
---@return TermHistoryEntry|nil
function M.get_last_entry()
  return M.entries[1]
end

---Copy the last command's outcome/output to clipboard
function M.copy_last_output()
  local entry = M.get_last_entry()
  if not entry or entry.output == "" then
    utils.notify("No output found in recent execution history.", vim.log.levels.WARN)
    return
  end
  M.copy_to_clipboard(entry.output, true)
end

---Copy the last executed command to clipboard
function M.copy_last_command()
  local entry = M.get_last_entry()
  if not entry or entry.command == "" then
    utils.notify("No recent command found in history.", vim.log.levels.WARN)
    return
  end
  M.copy_to_clipboard(entry.command, true)
end

---Paste the last command's outcome as commented lines below current line
---@param opts? table
function M.paste_last_output_to_current_buffer(opts)
  local entry = M.get_last_entry()
  if not entry or entry.output == "" then
    utils.notify("No output available to paste.", vim.log.levels.WARN)
    return
  end

  local bufnr = vim.api.nvim_get_current_buf()
  local cursor = vim.api.nvim_win_get_cursor(0)
  local cur_line = cursor[1]

  M.paste_commented_output_to_buffer(bufnr, cur_line, entry.output, entry.lang, entry.command, opts)
  utils.notify("Pasted commented output below cursor.")
end

---Open a floating window to inspect full details of a history entry
---@param entry TermHistoryEntry
function M.show_entry_float(entry)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].filetype = "markdown"

  local lines = {
    "# 📋 Execution Record #" .. tostring(entry.id),
    "",
    "- **🕒 Timestamp:** " .. entry.timestamp,
    entry.duration_str and ("- **⏱️ Duration:** `" .. entry.duration_str .. "` (" .. string.format("%.1f", entry.duration_ms or 0) .. "ms)") or "- **⏱️ Duration:** `Running...`",
    "- **📄 File:** `" .. entry.file .. "` (Lines " .. tostring(entry.line_start) .. "-" .. tostring(entry.line_end) .. ")",
    "- **💻 Language:** `" .. entry.lang .. "`",
    "- **⚡ Status:** `" .. entry.status:upper() .. "`",
    "",
    "## ⌨️ Command",
    "```" .. entry.lang,
  }

  for _, line in ipairs(utils.split_lines(entry.command)) do
    table.insert(lines, line)
  end
  table.insert(lines, "```")
  table.insert(lines, "")
  table.insert(lines, "## 📤 Output / Outcome")
  table.insert(lines, "```")

  if entry.output and entry.output ~= "" then
    for _, line in ipairs(utils.split_lines(entry.output)) do
      table.insert(lines, line)
    end
  else
    table.insert(lines, "(No output captured yet or blank output)")
  end
  table.insert(lines, "```")
  table.insert(lines, "")
  table.insert(lines, "──────── (Press 'y' to copy output, 'c' to copy command, 'p' to paste below, 'q' to close) ────────")

  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false

  local width = math.min(90, vim.o.columns - 4)
  local height = math.min(#lines + 2, vim.o.lines - 6)
  local row = math.floor((vim.o.lines - height) / 2)
  local col = math.floor((vim.o.columns - width) / 2)

  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    width = width,
    height = height,
    row = row,
    col = col,
    style = "minimal",
    border = "rounded",
    title = " 📋 Terminal Execution History ",
    title_pos = "center",
  })

  local function set_key(key, fn)
    vim.keymap.set("n", key, fn, { buffer = buf, nowait = true, silent = true })
  end

  set_key("q", function() pcall(vim.api.nvim_win_close, win, true) end)
  set_key("<Esc>", function() pcall(vim.api.nvim_win_close, win, true) end)
  set_key("y", function()
    M.copy_to_clipboard(entry.output, true)
  end)
  set_key("c", function()
    M.copy_to_clipboard(entry.command, true)
  end)
  set_key("p", function()
    pcall(vim.api.nvim_win_close, win, true)
    local cur_buf = vim.api.nvim_get_current_buf()
    local cursor = vim.api.nvim_win_get_cursor(0)
    M.paste_commented_output_to_buffer(cur_buf, cursor[1], entry.output, entry.lang, entry.command)
  end)
end

---Show floating window with the most recent execution outcome
function M.show_last_output()
  local entry = M.get_last_entry()
  if not entry then
    utils.notify("No execution history available yet.", vim.log.levels.WARN)
    return
  end
  M.show_entry_float(entry)
end

---Interactive history selection UI
function M.show_history_ui()
  if #M.entries == 0 then
    utils.notify("Execution history is empty.", vim.log.levels.INFO)
    return
  end

  vim.ui.select(M.entries, {
    prompt = "Execution History (Select to view outcome):",
    format_item = function(item)
      local cmd_preview = item.command:gsub("\n", " "):sub(1, 40)
      local filename = vim.fn.fnamemodify(item.file, ":t")
      local dur_str = item.duration_str and string.format(" [⏱️ %s]", item.duration_str) or ""
      return string.format("[%s] %s:%d [%s]%s -> %s", item.timestamp:sub(12), filename, item.line_start, item.lang:upper(), dur_str, cmd_preview)
    end,
  }, function(choice)
    if choice then
      M.show_entry_float(choice)
    end
  end)
end

---Clear all history records
function M.clear()
  M.entries = {}
  utils.notify("Execution history cleared.")
end

return M
