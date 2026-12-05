local M = {}

---@class TermEnhanceOptions
---@field direction "float"|"horizontal"|"vertical" Default terminal direction
---@field float_opts table Floating window geometry (width, height, border)
---@field split_size table Split size ratios
---@field auto_insert boolean Enter insert mode automatically on terminal open
---@field clean_buffer boolean Disable numbers, signcolumn, foldcolumn in term buffers
---@field smart_navigation boolean Enable <Esc><Esc> and <C-h/j/k/l> terminal navigation
---@field smart_link_resolver boolean Enable smart click, <CR>, and gf file/URL resolution
---@field bracketed_paste boolean Wrap dispatched commands in bracketed paste escape codes
---@field auto_dedent boolean Auto dedent multi-line code blocks
---@field shell_continuation "auto"|"bash"|"powershell"
---@field markdown table Markdown prompt stripping and extraction options
---@field highlight table Flash highlight feedback on sent ranges
---@field history table Execution outcome recording & clipboard sync
---@field tools table<string, { cmd: string, direction?: string, desc?: string }>

M.defaults = {
  enabled = true, -- Default enabled state for terminal buffers (can be toggled per terminal via :TermEnable/:TermDisable/<leader>tE)
  direction = "float",
  float_opts = {
    width = 0.85,
    height = 0.80,
    border = "rounded",
    title = " Terminal ",
    title_pos = "center",
  },
  split_size = {
    horizontal = 15,
    vertical = 60,
  },
  auto_insert = true,
  clean_buffer = true,
  scrollback = 5000, -- Fallback scrollback when lazy_scrollback is disabled (nil = Neovim default)
  lazy_scrollback = {
    enabled = true,                 -- Keep live terminal buffer lean and spool full history to disk lazily (Linux/macOS/Windows)
    live_lines = 500,               -- Max lines kept in active :terminal buffer (dramatically lowers flood/redraw CPU)
    page_bytes = 64 * 1024,         -- Chunk size (~64 KB) loaded on demand when scrolling older history
    max_bytes = 50 * 1024 * 1024,   -- Hard cap per terminal log file (50 MB)
    flush_interval_ms = 150,        -- Async disk flush debounce
    flush_threshold_bytes = 64 * 1024,
    auto_open_on_top = true,        -- Auto-open paged scrollback when scrolling past line 1 in Normal mode
    keep_logs = true,               -- Keep <YYYY-MM-DD>_<buffer_name>.log files on disk after terminal closes
    retention_days = 7,             -- Auto-prune logs older than N days (7 = last 7 days; 0 or nil = keep forever)
    strip_ansi_on_write = true,     -- Write clean plain text (no ANSI escape noise) to log files
    log_dir = nil,                  -- Custom log directory (nil = stdpath("state")/terminal-enhancement/logs)
  },
  smart_navigation = true,
  smart_link_resolver = true,
  bracketed_paste = true,
  auto_dedent = true,
  auto_newline = true,
  shell_continuation = "auto", -- "auto" (detects bash/zsh vs pwsh), "bash" (\), "powershell" (`)
  -- Default join mode for :TermSendJoined when no argument is given:
  -- "continuation" (auto \ or `), "single" (one line), "backslash" (\), "backtick" (`), "and" (&&)
  send_join_mode = "continuation",

  -- Multiplexer & terminal backend ("auto", "neovim", "tmux", "zellij", "kitty", "wezterm", "snacks", "toggleterm")
  backend = "auto",
  tmux = {
    target = "{last}",
    default_target = "local",
    layout = "float", -- "float" | "horizontal" | "vertical" | "tab"
    targets = {
      ["local"] = {
        name = "local",
        desc = "Local Host Tmux",
        type = "local",
        cmd = { "tmux" },
      },
      ["wsl"] = {
        name = "wsl",
        desc = "WSL (Default Linux Distro)",
        type = "wsl",
        cmd = vim.fn.has("win32") == 1 and { "wsl.exe", "--", "tmux" } or { "wsl", "--", "tmux" },
      },
    },
  },
  kitty = {
    target = "recent:1",
  },
  wezterm = {
    pane_id = nil,
  },

  -- Terminal Lower Status Bar
  -- Performance switches for optional features. Sending to a terminal is always on.
  -- Toggle live per terminal: <leader>tL (lite mode), <leader>tF (feature picker),
  -- :TermLite, :TermFeature <name> [on|off|toggle]
  features = {
    status_bar = true,      -- statusline / float footer
    track_duration = true,  -- poll /proc after send to time the command
    capture_output = true,  -- capture output into history after send
    clipboard = true,       -- copy captured output to system clipboard
    flash = true,           -- flash-highlight sent source lines
    lazy_scrollback = true, -- lean live buffer + on-demand paged disk scrollback
  },
  -- Per-terminal overrides keyed by terminal ID, e.g.
  --   per_terminal = { htop = { enabled = false } }            -- completely disable plugin on this terminal
  --   per_terminal = { logs = { lite = true } }                -- send-only terminal
  --   per_terminal = { server = { status_bar = false, track_duration = false } }
  per_terminal = {},

  status_bar = {
    enabled = true,
    show_line_info = true,
    show_shell_badge = true,
  },
  command_breadcrumb = {
    enabled = true,       -- Show last fired command as a breadcrumb at the top (float title / split winbar)
    max_length = 60,      -- Truncate very long commands in the top breadcrumb
    capture_typed = true, -- Also capture commands typed directly in the terminal on <CR>
  },
  sticky_scroll = {
    enabled = false, -- Sticky winbar disabled to prevent flickering
  },

  -- Fish-like Ghost Text & Autocomplete
  autocomplete = {
    enabled = true,
    ghost_text = true,
  },

  -- Markdown & Prompt Extraction Engine
  markdown = {
    strip_prompts = true,          -- Automatically strip `$ `, `PS >`, `>>> `, `... ` prompts
    filter_output_lines = true,    -- Filter out tutorial output lines in mixed markdown code blocks
    prefer_inline = true,          -- Prefer executing inline `cmd` when cursor is on it
    strip_comments = false,        -- Strip comment lines from execution
  },

  -- Visual flash highlight feedback
  highlight = {
    enabled = true,
    hl_group = "IncSearch",
    duration = 150,
  },

  -- Outcome Recording & History Engine
  history = {
    enabled = true,
    max_entries = 100,
    capture_output = true,
    capture_timeout = 800,
    copy_output_to_clipboard = true,  -- Automatically copy terminal outcome to clipboard
    notify_on_copy = true,
    paste_output_to_buffer = false,   -- Automatically paste outcome below command as comment
    comment_prefix = nil,             -- Auto-detected by language (#, --, //)
  },

  tools = {
    lazygit = { cmd = "lazygit", direction = "float", desc = "LazyGit GUI" },
    htop = { cmd = "htop", direction = "float", desc = "Process Monitor (htop)" },
    agy = { cmd = "agy", direction = "float", desc = "Antigravity AI Agent CLI" },
    leaf = { cmd = "leaf -w %", direction = "float", desc = "Leaf Markdown Reader (Watch Mode)" },
    python = { cmd = "python3", direction = "horizontal", desc = "Python Interactive REPL" },
    node = { cmd = "node", direction = "horizontal", desc = "Node.js Interactive REPL" },
  },
}

M.options = vim.deepcopy(M.defaults)

function M.setup(user_opts)
  M.options = vim.tbl_deep_extend("force", M.defaults, user_opts or {})
  return M.options
end

return M
