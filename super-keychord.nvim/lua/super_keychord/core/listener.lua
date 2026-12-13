local tracker = require("super_keychord.core.tracker")
local keychords = require("super_keychord.core.keychords")
local config = require("super_keychord.config")

local M = {}

local tracker_ns = vim.api.nvim_create_namespace("super_keychord_listener")
local key_buffer = ""
local pending_match = nil
local pending_timer = nil
local idle_timer = nil

-- Per-(mode, buf) keymap + O(1) prefix cache (invalidated on BufEnter/BufDelete/LspAttach + 3s TTL)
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

---Get mapping lookup table and O(1) prefix set for a mode (cached per mode + buffer)
---@param mode string
---@return table<string, table>, table<string, boolean>
local function get_mode_mappings(mode)
  local cur_buf = vim.api.nvim_get_current_buf()
  local leader = vim.g.mapleader or "\\"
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

    -- Also check leader-normalized representation
    if leader ~= "" and lhs:sub(1, #leader) == leader then
      local norm = "<leader>" .. lhs:sub(#leader + 1)
      index_lhs(norm, map)
    elseif lhs:sub(1, 1) == " " then
      local norm = "<leader>" .. lhs:sub(2)
      index_lhs(norm, map)
    end
  end

  local global_maps = vim.api.nvim_get_keymap(mode)
  for _, map in ipairs(global_maps) do
    add_map(map)
  end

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

local function fire_keychord(map)
  if not map then return end
  local display_lhs = keychords.normalize_chord(map.lhs)
  tracker.record_usage(display_lhs, false)
  pending_match = nil
  key_buffer = ""
end

local pending_cb = vim.schedule_wrap(function()
  if pending_match then
    fire_keychord(pending_match)
  end
end)

local idle_cb = vim.schedule_wrap(function()
  key_buffer = ""
  pending_match = nil
end)

---Setup background keystroke listener to track direct usage
function M.setup()
  pcall(vim.on_key, nil, tracker_ns)
  stop_timers()
  M.invalidate_cache()

  tracker.load()

  local group = vim.api.nvim_create_augroup("SuperKeychordPersistence", { clear = true })

  if not config.options.track_usage then
    close_timers()
    return
  end

  -- Invalidate keymap cache when buffer/LSP mappings may change
  vim.api.nvim_create_autocmd({ "BufEnter", "BufDelete", "LspAttach" }, {
    group = group,
    callback = function()
      M.invalidate_cache()
    end,
  })

  ensure_timers()

  -- Listen to live keys typed in Neovim
  vim.on_key(function(_, typed)
    if not typed or typed == "" then
      return
    end

    -- Escape / interrupt keys cancel pending sequence
    if typed == "\27" or typed == "\3" or typed == "\7" then
      stop_timers()
      if pending_match then
        fire_keychord(pending_match)
      end
      key_buffer = ""
      return
    end

    local mode = vim.api.nvim_get_mode().mode
    local first_char = mode:sub(1, 1)
    -- Only track Normal, Visual, or Operator pending modes
    if first_char ~= "n" and first_char ~= "v" and first_char ~= "V" and first_char ~= "\22" then
      if key_buffer ~= "" or pending_match then
        stop_timers()
        key_buffer = ""
        pending_match = nil
      end
      return
    end

    local base_mode = (first_char == "v" or first_char == "V") and first_char or "n"
    local map_lookup, prefix_set = get_mode_mappings(base_mode)

    -- If typed key by itself is a registered full keymap (or composite keystroke)
    if #typed > 1 and map_lookup[typed] then
      stop_timers()
      fire_keychord(map_lookup[typed])
      return
    end

    local candidate = key_buffer .. typed
    local exact_match = map_lookup[candidate]
    local has_longer_prefix = prefix_set[candidate] == true

    stop_timers()

    if exact_match and not has_longer_prefix then
      fire_keychord(exact_match)
    elseif exact_match and has_longer_prefix then
      pending_match = exact_match
      key_buffer = candidate
      local timeout = (vim.o.timeoutlen > 0) and vim.o.timeoutlen or 500
      ensure_timers()
      pending_timer:start(timeout + 50, 0, pending_cb)
    elseif has_longer_prefix then
      key_buffer = candidate
      ensure_timers()
      idle_timer:start(3000, 0, idle_cb)
    else
      if pending_match then
        fire_keychord(pending_match)
      end
      key_buffer = ""
    end
  end, tracker_ns)

  -- Persist synchronously & clean up handles on Neovim exit
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = group,
    callback = function()
      pcall(vim.on_key, nil, tracker_ns)
      close_timers()
      tracker.save_sync()
      tracker.cleanup()
    end,
  })
end

return M
