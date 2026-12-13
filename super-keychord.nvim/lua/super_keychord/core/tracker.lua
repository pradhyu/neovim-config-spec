local config = require("super_keychord.config")

local M = {}

---@class UsageRecord
---@field count integer Number of times used
---@field last_used integer Unix timestamp
---@field from_search? boolean Whether it was executed from the keychord search picker

---@type table<string, UsageRecord>
M.stats = {}

local cached_dir = nil
local cached_file = nil
local is_dirty = false
local save_timer = nil
local entry_count = 0
local MAX_STATS_ENTRIES = 500
local SAVE_DEBOUNCE_MS = 5000

---Get path to persistent stats JSON file (cached per storage_dir)
---@return string
local function get_stats_file()
  local dir = config.options.storage_dir or (vim.fn.stdpath("state") .. "/super-keychord")
  if cached_file and cached_dir == dir then
    return cached_file
  end
  if vim.fn.isdirectory(dir) == 0 then
    vim.fn.mkdir(dir, "p")
  end
  cached_dir = dir
  cached_file = dir .. "/usage.json"
  return cached_file
end

---Prune lowest-frecency stats when table grows beyond cap
local function prune_if_needed()
  if entry_count <= MAX_STATS_ENTRIES + 50 then
    return
  end
  local now = os.time()
  local items = {}
  local actual = 0
  for k, rec in pairs(M.stats) do
    actual = actual + 1
    local score = M.get_frecency_score(k, k, now)
    table.insert(items, { key = k, score = score, last_used = rec.last_used or 0 })
  end
  entry_count = actual
  if entry_count <= MAX_STATS_ENTRIES then
    return
  end
  table.sort(items, function(a, b)
    if a.score ~= b.score then
      return a.score < b.score
    end
    return a.last_used < b.last_used
  end)
  local to_remove = math.min(#items, entry_count - MAX_STATS_ENTRIES)
  for i = 1, to_remove do
    M.stats[items[i].key] = nil
    entry_count = entry_count - 1
  end
end

---Write stats JSON asynchronously via libuv
local function write_async()
  if not is_dirty then
    return
  end
  is_dirty = false
  local file = get_stats_file()
  local ok, encoded = pcall(vim.json.encode, M.stats)
  if not ok or not encoded then
    return
  end
  vim.uv.fs_open(file, "w", 420, function(open_err, fd)
    if open_err or not fd then
      return
    end
    vim.uv.fs_write(fd, encoded, 0, function()
      vim.uv.fs_close(fd, function() end)
    end)
  end)
end

local write_async_cb = vim.schedule_wrap(write_async)

---Schedule a debounced async save to disk (non-blocking during typing)
function M.save()
  is_dirty = true
  if not save_timer or save_timer:is_closing() then
    save_timer = vim.uv.new_timer()
  else
    save_timer:stop()
  end
  save_timer:start(SAVE_DEBOUNCE_MS, 0, write_async_cb)
end

---Synchronously flush dirty stats to disk (used on VimLeavePre or explicit flush)
function M.save_sync()
  if save_timer and not save_timer:is_closing() then
    pcall(save_timer.stop, save_timer)
  end
  if not is_dirty then
    return
  end
  is_dirty = false
  local file = get_stats_file()
  local ok, encoded = pcall(vim.json.encode, M.stats)
  if not ok or not encoded then
    return
  end
  local f = io.open(file, "w")
  if f then
    f:write(encoded)
    f:close()
  end
end

---Close debounced save timer cleanly on exit
function M.cleanup()
  if save_timer then
    if not save_timer:is_closing() then
      pcall(save_timer.stop, save_timer)
      pcall(save_timer.close, save_timer)
    end
    save_timer = nil
  end
end

---Record usage of a keychord (synchronous in-memory update, debounced async disk write)
---@param chord_key string Typically the display_lhs or raw_lhs (e.g. "<leader>e")
---@param from_search? boolean
function M.record_usage(chord_key, from_search)
  if not chord_key or chord_key == "" then return end

  local now = os.time()
  local rec = M.stats[chord_key]
  if not rec then
    rec = {
      count = 0,
      last_used = now,
      from_search = from_search or false,
    }
    M.stats[chord_key] = rec
    entry_count = entry_count + 1
  end

  rec.count = rec.count + 1
  rec.last_used = now
  if from_search then
    rec.from_search = true
  end

  prune_if_needed()
  M.save()
end

---Get usage record for a chord
---@param chord_key string
---@return UsageRecord|nil
function M.get_record(chord_key)
  return M.stats[chord_key]
end

---Calculate a frecency / priority score for an entry
---Higher score means it appears higher at the top
---@param chord_key string
---@param raw_lhs string
---@param now? integer Optional pre-fetched os.time()
---@return number score, integer count, boolean is_frequent
function M.get_frecency_score(chord_key, raw_lhs, now)
  local rec = M.stats[chord_key] or M.stats[raw_lhs]
  if not rec or rec.count <= 0 then
    return 0, 0, false
  end

  local ts = now or os.time()
  local age_seconds = math.max(0, ts - (rec.last_used or 0))

  -- Recency multiplier:
  -- Used in last 15 min: +100
  -- Used in last 2 hours: +50
  -- Used in last 24 hours: +20
  -- Used in last 7 days: +10
  local recency_boost = 0
  if age_seconds < 900 then
    recency_boost = 100
  elseif age_seconds < 7200 then
    recency_boost = 50
  elseif age_seconds < 86400 then
    recency_boost = 20
  elseif age_seconds < 604800 then
    recency_boost = 10
  end

  -- Search boost: if user specifically selected it via search, give small bonus
  local search_boost = rec.from_search and 15 or 0

  local score = (rec.count * 10) + recency_boost + search_boost
  return score, rec.count, true
end

---Load stats from disk
function M.load()
  local file = get_stats_file()
  local f = io.open(file, "r")
  if not f then return end
  local content = f:read("*a")
  f:close()

  if content and content ~= "" then
    local ok, data = pcall(vim.json.decode, content)
    if ok and type(data) == "table" then
      M.stats = data
      entry_count = 0
      for _ in pairs(M.stats) do
        entry_count = entry_count + 1
      end
      prune_if_needed()
    end
  end
end

return M
