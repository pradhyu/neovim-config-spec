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

  local is_float = win and vim.api.nvim_win_is_valid(win) and (vim.api.nvim_win_get_config(win).relative ~= "")
  local b_opts = { buffer = buf, silent = true, noremap = true }

  -- Press <CR> in normal mode on an error line / file path to jump directly to it
  vim.keymap.set("n", "<CR>", function()
    if not link_resolver.open() then
      vim.cmd("normal! <CR>")
    end
  end, b_opts)

  -- Quick-close handler for all terminal window types (float, horizontal split, vertical split)
  local function close_terminal_win()
    local target_win = vim.api.nvim_get_current_win()
    if vim.api.nvim_win_is_valid(target_win) then
      local tab_wins = vim.api.nvim_tabpage_list_wins(0)
      local cfg = vim.api.nvim_win_get_config(target_win)
      if cfg.relative ~= "" or #tab_wins > 1 then
        pcall(vim.api.nvim_win_close, target_win, true)
      else
        vim.cmd("bprevious")
      end
    end
  end

  -- Normal mode: 'q' or '<Esc><Esc><Esc>' hides/closes the terminal window (split or float)
  vim.keymap.set("n", "q", close_terminal_win, b_opts)
  vim.keymap.set("n", "<Esc><Esc><Esc>", close_terminal_win, b_opts)

  -- Terminal mode: <Esc><Esc> exits to normal mode (<C-\><C-n>)
  vim.keymap.set("t", "<Esc><Esc>", "<C-\\><C-n>", b_opts)

  -- Terminal mode: <Esc><Esc><Esc> (Triple Esc) or <C-q> hides/closes the terminal window directly
  vim.keymap.set("t", "<Esc><Esc><Esc>", close_terminal_win, b_opts)
  vim.keymap.set("t", "<C-q>", close_terminal_win, b_opts)

  -- Floating window extra handler: '<Esc>' also closes in normal mode
  if is_float then
    vim.keymap.set("n", "<Esc>", close_terminal_win, b_opts)
  end

  -- Maximize / Zoom toggle handler (<M-z>, <M-m>, <C-w>m, <C-w>z)
  local function toggle_zoom()
    require("terminal_enhancement.ui.window").toggle_zoom()
  end
  vim.keymap.set("n", "<M-z>", toggle_zoom, b_opts)
  vim.keymap.set("n", "<M-m>", toggle_zoom, b_opts)
  vim.keymap.set("n", "<C-w>m", toggle_zoom, b_opts)
  vim.keymap.set("n", "<C-w>z", toggle_zoom, b_opts)
  vim.keymap.set("t", "<M-z>", toggle_zoom, b_opts)
  vim.keymap.set("t", "<M-m>", toggle_zoom, b_opts)
end

---Setup global terminal navigation and smart link keybindings
function M.setup()
  local opts = config.options

  if opts.smart_navigation then
    -- Exit terminal mode directly with <Esc><Esc>
    vim.keymap.set("t", "<Esc><Esc>", "<C-\\><C-n>", { desc = "Exit terminal mode" })

    -- Window navigation directly from terminal mode
    vim.keymap.set("t", "<C-h>", "<C-\\><C-n><C-w>h", { desc = "Navigate window left" })
    vim.keymap.set("t", "<C-j>", "<C-\\><C-n><C-w>j", { desc = "Navigate window down" })
    vim.keymap.set("t", "<C-k>", "<C-\\><C-n><C-w>k", { desc = "Navigate window up" })
    vim.keymap.set("t", "<C-l>", "<C-\\><C-n><C-w>l", { desc = "Navigate window right" })
  end

  if opts.smart_link_resolver then
    -- Smart gf and click handler across all buffers
    local function is_special_ui_buf()
      local bt = vim.bo.buftype
      local ft = vim.bo.filetype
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

  -- Direct switcher shortcuts
  vim.keymap.set("n", "<A-t>", function()
    require("terminal_enhancement.core.terminal").filter_interactive()
  end, { desc = "Terminal Switcher" })

  vim.keymap.set("t", "<A-t>", function()
    require("terminal_enhancement.core.terminal").filter_interactive()
  end, { desc = "Terminal Switcher (Direct from Terminal)" })

  vim.keymap.set("t", "<C-\\><C-l>", function()
    require("terminal_enhancement.core.terminal").filter_interactive()
  end, { desc = "Terminal Switcher (Direct from Terminal)" })

  vim.keymap.set("t", "<C-\\><C-l>", function()
    require("terminal_enhancement.core.terminal").filter_interactive()
  end, { desc = "Terminal Switcher (Direct from Terminal)" })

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

  -- Performance switches for the current terminal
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
