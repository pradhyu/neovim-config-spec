local config = require("buffer_buddy.config")
local pin = require("buffer_buddy.core.pin")
local tabs = require("buffer_buddy.core.tabs")
local uv = vim.uv or vim.loop

local M = {}

local WINBAR_EXPR = "%{%v:lua.require('buffer_buddy.ui.breadcrumbs').render()%}"
local HOME_DIR = (uv and uv.os_homedir and uv.os_homedir()) or vim.env.HOME or ""

-- Probe icon providers once (never re-run failed pcall(require) across runtimepath on every redraw!)
local _mini_icons_probed = false
local _mini_icons = nil
local _devicons_probed = false
local _devicons = nil
local _icon_cache = {} -- "filename\0ft" -> { icon, hl }
local _icon_cache_n = 0

local _excl_ft_ref = nil
local _excl_ft_set = {}
local _excl_bt_ref = nil
local _excl_bt_set = {}
local _render_cache = {} -- win -> { key = string, value = string }

local function get_excluded_sets(b_opts)
  local ft_list = b_opts.excluded_filetypes
  if ft_list ~= _excl_ft_ref then
    _excl_ft_ref = ft_list
    _excl_ft_set = {}
    for _, v in ipairs(ft_list or {}) do
      _excl_ft_set[v] = true
    end
  end
  local bt_list = b_opts.excluded_buftypes
  if bt_list ~= _excl_bt_ref then
    _excl_bt_ref = bt_list
    _excl_bt_set = {}
    for _, v in ipairs(bt_list or {}) do
      _excl_bt_set[v] = true
    end
  end
  return _excl_ft_set, _excl_bt_set
end

local function path_basename(p)
  if not p or p == "" then
    return ""
  end
  local clean = p:gsub("[/\\]+$", "")
  return clean:match("([^/\\]+)$") or clean
end

local function shorten_home(p)
  if HOME_DIR ~= "" and p:sub(1, #HOME_DIR) == HOME_DIR then
    local rest = p:sub(#HOME_DIR + 1)
    if rest == "" or rest:sub(1, 1) == "/" then
      return "~" .. rest
    end
  end
  return p
end

---Setup default highlight groups for breadcrumbs
function M.setup_highlights()
  local defs = {
    BufferBuddyBreadcrumbWorkspace = { link = "Special", default = true },
    BufferBuddyBreadcrumbDir = { link = "Directory", default = true },
    BufferBuddyBreadcrumbFile = { link = "Bold", default = true },
    BufferBuddyBreadcrumbSep = { link = "Comment", default = true },
    BufferBuddyBreadcrumbMod = { link = "DiagnosticWarn", default = true },
    BufferBuddyBreadcrumbRO = { link = "DiagnosticError", default = true },
    BufferBuddyBreadcrumbPin = { link = "DiagnosticHint", default = true },
    BufferBuddyBreadcrumbFolder = { link = "Directory", default = true },
  }
  for group, spec in pairs(defs) do
    vim.api.nvim_set_hl(0, group, spec)
  end
end

---Check if window or buffer is excluded from breadcrumbs
---@param win integer
---@param buf integer
---@return boolean
local function is_excluded(win, buf)
  if not win or type(win) ~= "number" or not vim.api.nvim_win_is_valid(win) then
    return true
  end
  if not buf or type(buf) ~= "number" or not vim.api.nvim_buf_is_valid(buf) then
    return true
  end

  -- Exclude floating windows
  local ok_cfg, win_config = pcall(vim.api.nvim_win_get_config, win)
  if not ok_cfg or (win_config and win_config.relative and win_config.relative ~= "") then
    return true
  end

  local ft = vim.bo[buf].filetype or ""
  local bt = vim.bo[buf].buftype or ""

  local b_opts = (config.options and config.options.breadcrumbs) or {}
  local ft_set, bt_set = get_excluded_sets(b_opts)
  if ft_set[ft] or bt_set[bt] then
    return true
  end

  return false
end

---Escape special statusline characters (%)
---@param str string
---@return string
local function escape_statusline(str)
  if not str then
    return ""
  end
  return str:gsub("%%", "%%%%")
end

---Get icon and highlight for a file (providers probed once; results memoized)
---@param buf integer
---@param filename string
---@return string icon, string hl_group
local function get_file_icon(buf, filename)
  local b_opts = (config.options and config.options.breadcrumbs) or {}
  if not b_opts.show_icon then
    return "", ""
  end

  local ft = vim.bo[buf].filetype or ""
  local cache_key = filename .. "\0" .. ft
  local cached = _icon_cache[cache_key]
  if cached then
    return cached[1], cached[2]
  end

  local icon, hl = nil, nil

  -- 1. Try mini.icons (probed once)
  if not _mini_icons_probed then
    _mini_icons_probed = true
    local ok_mini, mod = pcall(require, "mini.icons")
    if ok_mini and mod and mod.get then
      _mini_icons = mod
    end
  end
  if _mini_icons then
    icon, hl = _mini_icons.get("file", filename)
    if not icon and ft ~= "" then
      icon, hl = _mini_icons.get("filetype", ft)
    end
  end

  -- 2. Try nvim-web-devicons (probed once)
  if not icon then
    if not _devicons_probed then
      _devicons_probed = true
      local ok_dev, mod = pcall(require, "nvim-web-devicons")
      if ok_dev and mod and mod.get_icon then
        _devicons = mod
      end
    end
    if _devicons then
      local ext = filename:match("%.([^%.]+)$") or ""
      icon, hl = _devicons.get_icon(filename, ext, { default = true })
    end
  end

  icon = icon or "󰈔"
  hl = hl or "BufferBuddyBreadcrumbFile"
  if _icon_cache_n >= 512 then
    _icon_cache = {}
    _icon_cache_n = 0
  end
  _icon_cache[cache_key] = { icon, hl }
  _icon_cache_n = _icon_cache_n + 1
  return icon, hl
end

---Parse path into directory segments and filename
---@param full_path string
---@param cwd string
---@return string[] dirs, string filename
local function parse_path_segments(full_path, cwd)
  local rel_path = ""

  if cwd ~= "" and full_path:sub(1, #cwd) == cwd and full_path:sub(#cwd + 1, #cwd + 1) == "/" then
    rel_path = full_path:sub(#cwd + 2)
  else
    rel_path = shorten_home(full_path)
  end

  local parts = {}
  for part in string.gmatch(rel_path, "[^/]+") do
    table.insert(parts, part)
  end

  if #parts == 0 then
    return {}, path_basename(full_path)
  end

  local filename = table.remove(parts)
  local b_opts = (config.options and config.options.breadcrumbs) or {}
  local max_depth = b_opts.max_depth or 5

  if #parts > max_depth then
    local first = parts[1]
    local truncated = { first, "…" }
    local keep = math.max(0, max_depth - 2)
    for i = #parts - keep + 1, #parts do
      table.insert(truncated, parts[i])
    end
    parts = truncated
  end

  return parts, filename
end

---Render breadcrumb for a terminal buffer
---@param buf integer
---@return string
local function render_terminal(buf)
  local name = vim.api.nvim_buf_get_name(buf)
  local term_cmd = name:match("term://.*:(.+)$") or "terminal"
  local b_opts = (config.options and config.options.breadcrumbs) or {}
  local sep = b_opts.separator or "  "
  local parts = {
    " %#BufferBuddyBreadcrumbDir# Terminal%*",
    "%#BufferBuddyBreadcrumbSep#" .. sep .. "%*",
    "%#BufferBuddyBreadcrumbFile#" .. escape_statusline(path_basename(term_cmd)) .. "%*",
  }
  return table.concat(parts, "")
end

---Build the complete breadcrumb winbar string (cached per window by cheap state tuple)
---@param win integer
---@param buf integer
---@return string
function M.build_breadcrumb_string(win, buf)
  local b_opts = (config.options and config.options.breadcrumbs) or {}
  local ok_cwd, cwd = pcall(vim.fn.getcwd, win)
  if not ok_cwd or not cwd or cwd == "" then
    cwd = (uv and uv.cwd and uv.cwd()) or vim.fn.getcwd()
  end

  local ws_name = nil
  if b_opts.show_workspace and config.options.tab_scoping then
    local ok_tab, cur_tab = pcall(vim.api.nvim_win_get_tabpage, win)
    if ok_tab and vim.api.nvim_tabpage_is_valid(cur_tab) then
      ws_name = tabs.get_custom_tab_name and tabs.get_custom_tab_name(cur_tab) or nil
      if not ws_name or ws_name == "" then
        ws_name = path_basename(cwd)
      end
    end
  end

  local full_path = vim.api.nvim_buf_get_name(buf)
  local bt = vim.bo[buf].buftype or ""
  local ft = vim.bo[buf].filetype or ""
  local is_mod = b_opts.show_modified and vim.bo[buf].modified or false
  local is_ro = b_opts.show_readonly and (vim.bo[buf].readonly or not vim.bo[buf].modifiable) or false
  local pin_st = 0
  if b_opts.show_pin then
    if pin.is_global(buf) then
      pin_st = 2
    elseif pin.is_pinned(buf) then
      pin_st = 1
    end
  end

  local cache_key = string.format(
    "%d|%s|%s|%s|%s|%s|%s|%s|%d|%d|%s|%s",
    buf,
    full_path,
    cwd,
    ws_name or "",
    bt,
    ft,
    is_mod and "1" or "0",
    is_ro and "1" or "0",
    pin_st,
    b_opts.max_depth or 5,
    b_opts.show_icon and "1" or "0",
    b_opts.separator or "  "
  )
  local cached = _render_cache[win]
  if cached and cached.key == cache_key then
    return cached.value
  end

  local sep = b_opts.separator or "  "
  local folder_icon = b_opts.folder_icon or " "
  local segments = {}

  if ws_name and ws_name ~= "" then
    table.insert(segments, string.format("%%#BufferBuddyBreadcrumbWorkspace#󰓩 %s%%* ", escape_statusline(ws_name)))
    table.insert(segments, "%#BufferBuddyBreadcrumbSep#│ %*")
  end

  -- Terminal buffer handling
  if bt == "terminal" then
    table.insert(segments, render_terminal(buf))
    local out = table.concat(segments, "")
    _render_cache[win] = { key = cache_key, value = out }
    return out
  end

  -- Empty / Unnamed buffer
  if full_path == "" then
    table.insert(segments, "%#BufferBuddyBreadcrumbFile#[No Name]%*")
    local out = table.concat(segments, "")
    _render_cache[win] = { key = cache_key, value = out }
    return out
  end

  -- Directory hierarchy
  local dirs, filename = parse_path_segments(full_path, cwd)
  for _, dir in ipairs(dirs) do
    if dir == "…" then
      table.insert(segments, "%#BufferBuddyBreadcrumbSep#…%*")
      table.insert(segments, string.format("%%#BufferBuddyBreadcrumbSep#%s%%*", sep))
    else
      table.insert(segments, string.format("%%#BufferBuddyBreadcrumbFolder#%s%%*", folder_icon))
      table.insert(segments, string.format("%%#BufferBuddyBreadcrumbDir#%s%%*", escape_statusline(dir)))
      table.insert(segments, string.format("%%#BufferBuddyBreadcrumbSep#%s%%*", sep))
    end
  end

  -- File icon and name
  local icon, icon_hl = get_file_icon(buf, filename)
  if icon ~= "" then
    table.insert(segments, string.format("%%#%s#%s %%*", icon_hl, icon))
  end
  table.insert(segments, string.format("%%#BufferBuddyBreadcrumbFile#%s%%*", escape_statusline(filename)))

  -- Modified state indicator
  if is_mod then
    table.insert(segments, " %#BufferBuddyBreadcrumbMod#●%*")
  end

  -- Read-only indicator
  if is_ro then
    table.insert(segments, " %#BufferBuddyBreadcrumbRO#🔒%*")
  end

  -- Pin badge
  if pin_st == 2 then
    table.insert(segments, " %#BufferBuddyBreadcrumbPin#🌐%*")
  elseif pin_st == 1 then
    table.insert(segments, " %#BufferBuddyBreadcrumbPin#📌%*")
  end

  local out = " " .. table.concat(segments, "")
  _render_cache[win] = { key = cache_key, value = out }
  return out
end

---Render winbar expression
---@return string
function M.render()
  local b_opts = (config.options and config.options.breadcrumbs) or {}
  if not b_opts.enabled then
    return ""
  end

  local raw_win = vim.g.statusline_winid
  local win = raw_win and tonumber(raw_win) or vim.api.nvim_get_current_win()
  if not win or type(win) ~= "number" or not vim.api.nvim_win_is_valid(win) then
    return ""
  end

  local buf = vim.api.nvim_win_get_buf(win)
  if not buf or type(buf) ~= "number" or not vim.api.nvim_buf_is_valid(buf) or is_excluded(win, buf) then
    return ""
  end

  local ok, res = pcall(M.build_breadcrumb_string, win, buf)
  if not ok then
    return ""
  end
  return res or ""
end

---Toggle breadcrumbs on or off
function M.toggle()
  if M.is_enabled() then
    M.disable()
    vim.notify("[BufferBuddy] 🍞 Breadcrumbs Disabled", vim.log.levels.INFO)
  else
    M.enable()
    vim.notify("[BufferBuddy] 🍞 Breadcrumbs Enabled", vim.log.levels.INFO)
  end
end

---Enable breadcrumbs
function M.enable()
  config.options.breadcrumbs = config.options.breadcrumbs or {}
  config.options.breadcrumbs.enabled = true
  _render_cache = {}
  vim.o.winbar = WINBAR_EXPR
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_is_valid(win) then
      local buf = vim.api.nvim_win_get_buf(win)
      local target = is_excluded(win, buf) and "" or WINBAR_EXPR
      if vim.wo[win].winbar ~= target then
        pcall(function()
          vim.wo[win].winbar = target
        end)
      end
    end
  end
  pcall(vim.cmd, "redrawstatus!")
end

---Disable breadcrumbs
function M.disable()
  config.options.breadcrumbs = config.options.breadcrumbs or {}
  config.options.breadcrumbs.enabled = false
  _render_cache = {}
  vim.o.winbar = ""
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_is_valid(win) and vim.wo[win].winbar ~= "" then
      pcall(function()
        vim.wo[win].winbar = ""
      end)
    end
  end
  pcall(vim.cmd, "redrawstatus!")
end

---Check if breadcrumbs are currently enabled
---@return boolean
function M.is_enabled()
  return config.options.breadcrumbs and config.options.breadcrumbs.enabled == true or false
end

---Setup breadcrumbs winbar and autocommands
function M.setup()
  M.setup_highlights()

  if not config.options.breadcrumbs or not config.options.breadcrumbs.enabled then
    return
  end

  -- Set global winbar expression
  vim.o.winbar = WINBAR_EXPR

  local group = vim.api.nvim_create_augroup("BufferBuddyBreadcrumbs", { clear = true })

  -- Ensure winbar is set only when value actually differs (prevents redundant layout redraws)
  vim.api.nvim_create_autocmd({ "BufWinEnter", "WinEnter", "BufEnter" }, {
    group = group,
    callback = function(args)
      local win = vim.api.nvim_get_current_win()
      if is_excluded(win, args.buf) then
        if vim.wo[win].winbar ~= "" then
          pcall(function()
            vim.wo[win].winbar = ""
          end)
        end
      elseif config.options.breadcrumbs and config.options.breadcrumbs.enabled then
        if vim.wo[win].winbar ~= WINBAR_EXPR then
          pcall(function()
            vim.wo[win].winbar = WINBAR_EXPR
          end)
        end
      end
    end,
  })

  vim.api.nvim_create_autocmd("WinClosed", {
    group = group,
    callback = function(args)
      local wid = tonumber(args.match)
      if wid then
        _render_cache[wid] = nil
      end
    end,
  })

  -- Redraw on buffer modifications or write
  vim.api.nvim_create_autocmd({ "BufModifiedSet", "BufWritePost" }, {
    group = group,
    callback = function()
      if config.options.breadcrumbs and config.options.breadcrumbs.enabled then
        pcall(vim.cmd, "redrawstatus")
      end
    end,
  })
end

return M
