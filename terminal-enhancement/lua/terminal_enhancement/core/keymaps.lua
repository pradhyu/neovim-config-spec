local config = require("terminal_enhancement.config")
local link_resolver = require("terminal_enhancement.core.link_resolver")
local runner = require("terminal_enhancement.core.runner")

local M = {}

---Attach buffer-local keymaps to a newly opened terminal buffer
---@param buf integer
---@param win? integer
function M.attach_to_buffer(buf, win)
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return
  end

  local features = require("terminal_enhancement.core.features")
  if not features.is_enabled(buf) then
    return
  end

  local is_float = win and vim.api.nvim_win_is_valid(win) and (vim.api.nvim_win_get_config(win).relative ~= "")
  local b_opts = { buffer = buf, silent = true, noremap = true }
  local attached = vim.b[buf].term_enhance_attached_keymaps or {}

  local function set_buf_map(mode, lhs, rhs)
    vim.keymap.set(mode, lhs, rhs, b_opts)
    attached[mode .. "\0" .. lhs] = { mode, lhs }
  end

  -- Press <CR> in normal mode on an error line / file path to jump directly to it
  set_buf_map("n", "<CR>", function()
    if not link_resolver.open() then
      vim.cmd("normal! <CR>")
    end
  end)

  -- Quick-close handler for all terminal window types (float, horizontal split, vertical split)
  local function close_terminal_win()
    local target_win = vim.api.nvim_get_current_win()
    if vim.api.nvim_win_is_valid(target_win) then
      local tab_wins = vim.api.nvim_tabpage_list_wins(0)
      local cfg = vim.api.nvim_win_get_config(target_win)
      if cfg.relative ~= "" or #tab_wins > 1 then
        pcall(vim.api.nvim_win_close, target_win, true)
      else
        if vim.wo[target_win].winfixbuf then
          pcall(vim.api.nvim_set_option_value, "winfixbuf", false, { win = target_win })
        end
        pcall(vim.cmd, "bprevious")
      end
    end
  end

  -- Normal mode: 'q' or '<Esc><Esc><Esc>' hides/closes the terminal window (split or float)
  set_buf_map("n", "q", close_terminal_win)
  set_buf_map("n", "<Esc><Esc><Esc>", close_terminal_win)

  -- Terminal mode: <Esc><Esc> exits to normal mode (<C-\><C-n>)
  set_buf_map("t", "<Esc><Esc>", "<C-\\><C-n>")

  -- Terminal mode: <Esc><Esc><Esc> (Triple Esc) or <C-q> hides/closes the terminal window directly
  set_buf_map("t", "<Esc><Esc><Esc>", close_terminal_win)
  set_buf_map("t", "<C-q>", close_terminal_win)

  -- Floating window extra handler: '<Esc>' also closes in normal mode
  if is_float then
    set_buf_map("n", "<Esc>", close_terminal_win)
  end

  -- Maximize / Zoom toggle handler (<M-z>, <M-m>, <C-w>m, <C-w>z)
  local function toggle_zoom()
    require("terminal_enhancement.ui.window").toggle_zoom()
  end
  set_buf_map("n", "<M-z>", toggle_zoom)
  set_buf_map("n", "<M-m>", toggle_zoom)
  set_buf_map("n", "<C-w>m", toggle_zoom)
  set_buf_map("n", "<C-w>z", toggle_zoom)
  set_buf_map("t", "<M-z>", toggle_zoom)
  set_buf_map("t", "<M-m>", toggle_zoom)

  -- Lazy paged scrollback viewer (loads older output on demand from disk spool)
  set_buf_map("n", "gS", function()
    require("terminal_enhancement.core.lazy_scrollback").open_viewer(buf)
  end)

  -- Capture commands typed directly in the terminal on <CR> to update top command breadcrumb
  -- (reads 1 line synchronously before <CR> executes, updates UI via vim.schedule; zero overhead on stdout)
  vim.keymap.set("t", "<CR>", function()
    local bc_opts = (config.options and config.options.command_breadcrumb) or {}
    if bc_opts.enabled ~= false and bc_opts.capture_typed ~= false and vim.api.nvim_buf_is_valid(buf) then
      local ok_cur, cur = pcall(vim.api.nvim_win_get_cursor, 0)
      if ok_cur and cur and cur[1] and cur[1] >= 1 then
        local ok_l, lines = pcall(vim.api.nvim_buf_get_lines, buf, cur[1] - 1, cur[1], false)
        local line = ok_l and lines and lines[1] or nil
        if line and line ~= "" then
          vim.schedule(function()
            if vim.api.nvim_buf_is_valid(buf) then
              require("terminal_enhancement.ui.status_bar").record_typed_line(buf, line)
            end
          end)
        end
      end
    end
    return "<CR>"
  end, { buffer = buf, expr = true, silent = true, noremap = true })
  attached["t\0<CR>"] = { "t", "<CR>" }

  vim.b[buf].term_enhance_attached_keymaps = attached
end

---Detach buffer-local keymaps previously attached by terminal-enhancement
---@param buf integer
function M.detach_from_buffer(buf)
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return
  end

  local attached = vim.b[buf].term_enhance_attached_keymaps
  if type(attached) == "table" then
    for _, entry in pairs(attached) do
      pcall(vim.keymap.del, entry[1], entry[2], { buffer = buf })
    end
  end
  vim.b[buf].term_enhance_attached_keymaps = nil
end

---Setup global terminal navigation and smart link keybindings
function M.setup()
  local opts = config.options

  local features = require("terminal_enhancement.core.features")

  if opts.smart_navigation then
    local function term_nav(passthrough, action)
      return function()
        if not features.is_enabled(vim.api.nvim_get_current_buf()) then
          return passthrough
        end
        return action
      end
    end

    -- Exit terminal mode directly with <Esc><Esc> (passes through when disabled on current terminal)
    vim.keymap.set("t", "<Esc><Esc>", term_nav("<Esc><Esc>", "<C-\\><C-n>"), { expr = true, desc = "Exit terminal mode" })

    -- Window navigation directly from terminal mode (passes through when disabled on current terminal)
    vim.keymap.set("t", "<C-h>", term_nav("<C-h>", "<C-\\><C-n><C-w>h"), { expr = true, desc = "Navigate window left" })
    vim.keymap.set("t", "<C-j>", term_nav("<C-j>", "<C-\\><C-n><C-w>j"), { expr = true, desc = "Navigate window down" })
    vim.keymap.set("t", "<C-k>", term_nav("<C-k>", "<C-\\><C-n><C-w>k"), { expr = true, desc = "Navigate window up" })
    vim.keymap.set("t", "<C-l>", term_nav("<C-l>", "<C-\\><C-n><C-w>l"), { expr = true, desc = "Navigate window right" })
  end

  if opts.smart_link_resolver then
    -- Smart gf and click handler across all buffers
    local function is_special_ui_buf()
      local bt = vim.bo.buftype
      local ft = vim.bo.filetype
      if bt == "terminal" and not features.is_enabled(vim.api.nvim_get_current_buf()) then
        return true
      end
      return bt == "nofile" or ft == "ministarter" or ft == "snacks_dashboard" or ft == "dashboard" or ft == "alpha"
    end

    vim.keymap.set({ "n", "v" }, "gf", function()
      if is_special_ui_buf() then
        pcall(vim.cmd, "normal! gf")
        return
      end

      if not link_resolver.open() then
        pcall(vim.cmd, "normal! gf")
      end
    end, { desc = "Smart Link / File / Line Resolver" })

    vim.keymap.set("n", "<C-LeftMouse>", function()
      if is_special_ui_buf() then
        return
      end
      link_resolver.open()
    end, { desc = "Smart Click Link / File Resolver" })
  end

  -- List, switch, and filter terminals (Supports <leader>tl, <leader>ts, <leader>tc, <leader>st, <leader>t<Space>)
  vim.keymap.set("n", "<leader>tl", function()
    require("terminal_enhancement.core.terminal").filter_interactive()
  end, { desc = "List & Switch Terminals (Switcher)" })

  vim.keymap.set("n", "<leader>ts", function()
    require("terminal_enhancement.core.terminal").filter_interactive()
  end, { desc = "Switch & List Terminals (Switcher)" })

  vim.keymap.set("n", "<leader>tc", function()
    require("terminal_enhancement.core.terminal").filter_interactive()
  end, { desc = "Choose / Switch Terminal (Switcher)" })

  vim.keymap.set("n", "<leader>st", function()
    require("terminal_enhancement.core.terminal").filter_interactive()
  end, { desc = "Search / Switch Terminals (Live Filter)" })

  vim.keymap.set("n", "<leader>t<space>", function()
    require("terminal_enhancement.core.terminal").filter_interactive()
  end, { desc = "Terminal Switcher / Fuzzy Finder" })

  vim.keymap.set("n", "<leader>tS", function()
    require("terminal_enhancement.core.lazy_scrollback").open_viewer()
  end, { desc = "Open Lazy Terminal Scrollback (Paged)" })

  -- Direct switcher shortcuts
  vim.keymap.set("n", "<A-t>", function()
    require("terminal_enhancement.core.terminal").filter_interactive()
  end, { desc = "Terminal Switcher" })

  vim.keymap.set("t", "<A-t>", function()
    if not features.is_enabled(vim.api.nvim_get_current_buf()) then
      return "<A-t>"
    end
    vim.schedule(function()
      require("terminal_enhancement.core.terminal").filter_interactive()
    end)
    return ""
  end, { expr = true, desc = "Terminal Switcher (Direct from Terminal)" })

  vim.keymap.set("t", "<C-\\><C-l>", function()
    if not features.is_enabled(vim.api.nvim_get_current_buf()) then
      return "<C-\\><C-l>"
    end
    vim.schedule(function()
      require("terminal_enhancement.core.terminal").filter_interactive()
    end)
    return ""
  end, { expr = true, desc = "Terminal Switcher (Direct from Terminal)" })

  -- Rename active or chosen terminal
  vim.keymap.set("n", "<leader>tr", function()
    require("terminal_enhancement.core.terminal").rename_interactive()
  end, { desc = "Rename terminal" })

  -- Open terminal as full regular buffer in current window
  vim.keymap.set("n", "<leader>tB", function()
    require("terminal_enhancement.core.terminal").open_as_buffer()
  end, { desc = "Open terminal as regular buffer" })

  -- Kill / Terminate terminal selector
  vim.keymap.set("n", "<leader>tk", function()
    require("terminal_enhancement.core.terminal").kill_interactive()
  end, { desc = "Kill / Terminate terminal (Interactive)" })

  -- Kill process listening to a port (Bash / PowerShell)
  vim.keymap.set("n", "<leader>tp", function()
    require("terminal_enhancement.core.terminal").kill_port_interactive()
  end, { desc = "Kill process listening on port" })

  -- Send Interrupt (Ctrl+C / SIGINT) to terminal
  vim.keymap.set("n", "<leader>ti", function()
    require("terminal_enhancement.core.terminal").send_interrupt()
  end, { desc = "Send interrupt (Ctrl+C) to terminal" })

  -- Clean all hidden/background terminals
  vim.keymap.set("n", "<leader>tX", function()
    require("terminal_enhancement.core.terminal").kill_hidden()
  end, { desc = "Clean all hidden terminal buffers" })

  -- Tmux Multi-Environment Session Management (Local, WSL, SSH, Custom VM)
  vim.keymap.set("n", "<leader>tT", function()
    require("terminal_enhancement.ui.tmux_picker").open()
  end, { desc = "Tmux Session Manager (Local/WSL/SSH)" })

  vim.keymap.set("n", "<leader>tM", function()
    require("terminal_enhancement.ui.tmux_picker").switch_target_picker()
  end, { desc = "Tmux Target / VM Switcher" })

  vim.keymap.set("n", "<leader>tP", function()
    require("terminal_enhancement.ui.tmux_picker").open_project_picker()
  end, { desc = "Instant Tmux Project / Zoxide Session" })

  -- Send lines joined (single line, backslash \, backtick `, or &&)
  -- Uses <leader>tj* (not <leader>ts*) so <leader>ts in visual mode fires with zero timeoutlen delay
  vim.keymap.set({ "n", "v" }, "<leader>tj1", function()
    require("terminal_enhancement.core.runner").send_joined(nil, nil, "join_single")
  end, { desc = "Send lines combined into one line" })

  vim.keymap.set({ "n", "v" }, "<leader>tj\\", function()
    require("terminal_enhancement.core.runner").send_joined(nil, nil, "join_backslash")
  end, { desc = "Send lines as multi-line with \\ continuation" })

  vim.keymap.set({ "n", "v" }, "<leader>tj`", function()
    require("terminal_enhancement.core.runner").send_joined(nil, nil, "join_backtick")
  end, { desc = "Send lines as multi-line with ` continuation (PowerShell)" })

  vim.keymap.set({ "n", "v" }, "<leader>tj&", function()
    require("terminal_enhancement.core.runner").send_joined(nil, nil, "join_and")
  end, { desc = "Send lines chained with &&" })

  -- Performance & per-terminal enable/disable switches for the current terminal
  vim.keymap.set("n", "<leader>tE", function()
    require("terminal_enhancement.core.features").toggle_enabled()
  end, { desc = "Toggle Terminal Enhancement ON/OFF (per terminal)" })

  vim.keymap.set("n", "<leader>tL", function()
    require("terminal_enhancement.core.features").toggle_lite()
  end, { desc = "Terminal Lite mode toggle (send only)" })

  vim.keymap.set("n", "<leader>tF", function()
    require("terminal_enhancement.core.features").pick()
  end, { desc = "Terminal feature toggles (performance)" })

  -- Toggle Terminal Zoom / Maximize
  vim.keymap.set("n", "<leader>tz", function()
    require("terminal_enhancement.ui.window").toggle_zoom()
  end, { desc = "Toggle Terminal Zoom / Maximize" })
end

return M
