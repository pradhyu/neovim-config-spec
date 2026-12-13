local stats = require("cmd_cockpit.core.stats")
local config = require("cmd_cockpit.config")

local M = {}

local tracker_ns = vim.api.nvim_create_namespace("cmd_cockpit_tracker")
local key_buffer = ""
local pending_match = nil
local pending_timer = nil
local idle_timer = nil

-- Per-(mode, buf) keymap + O(1) prefix cache (invalidated on BufEnter/BufDelete/LspAttach/overrides + TTL)
local MAP_CACHE_TTL_NS = 3 * 1e9
local map_cache = {}

---Invalidate cached keymap lookup & prefix tables
function M.invalidate_cache()
  map_cache = {}
end

local function ensure_timers()
  if not pending_timer or pending_timer:is_closing() then
    pending_timer = vim.uv.new_timer()
  end
  if not idle_timer or idle_timer:is_closing() then
    idle_timer = vim.uv.new_timer()
  end
end

local function stop_timers()
  if pending_timer and not pending_timer:is_closing() then
    pcall(pending_timer.stop, pending_timer)
  end
  if idle_timer and not idle_timer:is_closing() then
    pcall(idle_timer.stop, idle_timer)
  end
end

local function close_timers()
  if pending_timer then
    if not pending_timer:is_closing() then
      pcall(pending_timer.stop, pending_timer)
      pcall(pending_timer.close, pending_timer)
    end
    pending_timer = nil
  end
  if idle_timer then
    if not idle_timer:is_closing() then
      pcall(idle_timer.stop, idle_timer)
      pcall(idle_timer.close, idle_timer)
    end
    idle_timer = nil
  end
end

---Import recent command history from Neovim history table
local function import_recent_history()
  local total = vim.fn.histnr("cmd")
  if total > 0 then
    local count = math.min(total, 40)
    for i = count, 1, -1 do
      local cmd = vim.fn.histget("cmd", -i)
      if cmd and cmd ~= "" and not stats.records[cmd] then
        -- filter out noise
        if not cmd:match("^lua%s+require%('cmd_cockpit'") and not cmd:match("^CmdCockpit") then
          stats.records[cmd] = {
            id = cmd:gsub("^:", ""),
            cmd = cmd:gsub("^:", ""),
            count = 1,
            last_used = os.time() - 7200, -- historical timestamp
            pinned = false,
            kind = "cmd",
            keys = cmd:gsub("^:", ""),
          }
        end
      end
    end
  end
end

---Get all active keymaps (both global and buffer-local) with O(1) prefix set, cached per (mode, buf)
---@param mode string
---@return table<string, table>, table<string, boolean>
local function get_active_mappings(mode)
  local cur_buf = vim.api.nvim_get_current_buf()
  local leader = vim.g.mapleader or " "
  local cache_key = mode .. ":" .. tostring(cur_buf)
  local now = vim.uv.hrtime()
  local entry = map_cache[cache_key]
  if entry and entry.leader == leader and (now - entry.ts) < MAP_CACHE_TTL_NS then
    return entry.map_lookup, entry.prefix_set
  end

  local map_lookup = {}
  local prefix_set = {}

  local function index_lhs(lhs, map)
    map_lookup[lhs] = map
    local len = #lhs
    if len > 1 then
      for i = 1, len - 1 do
        prefix_set[lhs:sub(1, i)] = true
      end
    end
  end

  local function add_map(map)
    local lhs = map.lhs
    if not lhs or lhs == "" then
      return
    end
    index_lhs(lhs, map)

    -- Also store leader-normalized version
    if leader ~= "" and lhs:sub(1, #leader) == leader then
      local norm = "<leader>" .. lhs:sub(#leader + 1)
      index_lhs(norm, map)
    end
  end

  -- 1. Global mappings
  local global_maps = vim.api.nvim_get_keymap(mode)
  for _, map in ipairs(global_maps) do
    add_map(map)
  end

  -- 2. Buffer-local mappings
  if cur_buf and cur_buf > 0 and vim.api.nvim_buf_is_valid(cur_buf) then
    local buf_maps = vim.api.nvim_buf_get_keymap(cur_buf, mode)
    for _, map in ipairs(buf_maps) do
      add_map(map)
    end
  end

  map_cache[cache_key] = {
    ts = now,
    leader = leader,
    map_lookup = map_lookup,
    prefix_set = prefix_set,
  }
  return map_lookup, prefix_set
end

---Format display label for a keymap
---@param map table
---@return string, string
local function format_keymap_label(map)
  local leader = vim.g.mapleader or " "
  local display_lhs = map.lhs
  if leader ~= "" and display_lhs:sub(1, #leader) == leader then
    display_lhs = "<leader>" .. display_lhs:sub(#leader + 1)
  end

  local label = display_lhs
  if map.desc and map.desc ~= "" then
    label = string.format("%s (%s)", display_lhs, map.desc)
  elseif map.rhs and map.rhs ~= "" and map.rhs ~= "[Lua Function]" then
    local clean_rhs = map.rhs:gsub("<[cC][mM][dD]>", ""):gsub("<[cC][rR]>", ""):gsub("^:", "")
    label = string.format("%s (%s)", display_lhs, clean_rhs)
  end

  return label, display_lhs
end

local function fire_match(match)
  if not match then return end
  local label, raw_lhs = format_keymap_label(match)
  stats.record_command(label, "keymap", raw_lhs)
  pending_match = nil
  key_buffer = ""
end

local function on_pending_timeout()
  if pending_match then
    fire_match(pending_match)
  end
end

local function on_idle_timeout()
  key_buffer = ""
  pending_match = nil
end

local pending_cb = vim.schedule_wrap(on_pending_timeout)
local idle_cb = vim.schedule_wrap(on_idle_timeout)

---Initialize command and keymap tracking
function M.setup()
  -- Always clear any previous key hook cleanly
  pcall(vim.on_key, nil, tracker_ns)
  stop_timers()
  M.invalidate_cache()

  if not config.options.track_history then
    return
  end

  stats.load()
  import_recent_history()

  local group = vim.api.nvim_create_augroup("CmdCockpitTracker", { clear = true })

  -- Invalidate keymap cache when buffer/LSP mappings may change
  vim.api.nvim_create_autocmd({ "BufEnter", "BufDelete", "LspAttach" }, {
    group = group,
    callback = function()
      M.invalidate_cache()
    end,
  })

  -- 1. Capture Ex command on submit via CmdlineLeave
  vim.api.nvim_create_autocmd("CmdlineLeave", {
    group = group,
    callback = function()
      local ev = vim.v.event
      if not ev.abort and (ev.cmdtype == ":" or ev.cmdtype == nil) then
        local cmd = vim.fn.getcmdline()
        if not cmd or cmd == "" then
          cmd = vim.fn.histget("cmd", -1)
        end
        if cmd and cmd ~= "" then
          -- Filter out internal plugin evaluation / picker commands
          if not cmd:match("^lua%s+require%('cmd_cockpit'") and not cmd:match("^CmdCockpit") then
            stats.record_command(cmd, "cmd")
          end
        end
      end
    end,
  })

  -- 2. Track keybinding shortcuts via vim.on_key with dedicated namespace
  if config.options.track_keymaps then
    ensure_timers()
    vim.on_key(function(_, typed)
      if not typed or typed == "" then
        return
      end

      -- Check for escape / cancel sequences
      if typed == "\27" or typed == "\3" or typed == "\7" then
        stop_timers()
        if pending_match then
          fire_match(pending_match)
        end
        key_buffer = ""
        return
      end

      local mode = vim.api.nvim_get_mode().mode
      local first_char = mode:sub(1, 1)
      -- Only track in Normal or Visual mode
      if first_char ~= "n" and first_char ~= "v" and first_char ~= "V" and first_char ~= "\22" then
        if key_buffer ~= "" or pending_match then
          stop_timers()
          key_buffer = ""
          pending_match = nil
        end
        return
      end

      local base_mode = (first_char == "v" or first_char == "V") and first_char or "n"
      local map_lookup, prefix_set = get_active_mappings(base_mode)

      -- Check if 'typed' by itself is already a full composite key sequence (e.g. from feedkeys/macro)
      if #typed > 1 and map_lookup[typed] then
        stop_timers()
        fire_match(map_lookup[typed])
        return
      end

      local candidate = key_buffer .. typed
      local exact_match = map_lookup[candidate]
      local has_longer_prefix = prefix_set[candidate] == true

      stop_timers()

      if exact_match and not has_longer_prefix then
        -- 1. Exact leaf match: execute immediately!
        fire_match(exact_match)
      elseif exact_match and has_longer_prefix then
        -- 2. Exact match with potential longer variations (e.g. <leader>b vs <leader>bd)
        pending_match = exact_match
        key_buffer = candidate

        local timeout = (vim.o.timeoutlen > 0) and vim.o.timeoutlen or 500
        ensure_timers()
        pending_timer:start(timeout + 50, 0, pending_cb)
      elseif has_longer_prefix then
        -- 3. In the middle of typing a multi-key sequence
        key_buffer = candidate
        ensure_timers()
        idle_timer:start(3500, 0, idle_cb)
      else
        -- 4. No prefix and no match: if we had a pending match, fire it; otherwise reset
        if pending_match then
          fire_match(pending_match)
        end
        key_buffer = ""
      end
    end, tracker_ns)
  end

  -- Save history synchronously & clean up handles on exit
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = group,
    callback = function()
      pcall(vim.on_key, nil, tracker_ns)
      close_timers()
      stats.save_sync()
      stats.cleanup()
    end,
  })
end

return M
