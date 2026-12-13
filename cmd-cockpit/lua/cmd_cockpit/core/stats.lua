local config = require("cmd_cockpit.config")

local M = {}

---@class CmdRecord
---@field id string
---@field cmd string
---@field count integer
---@field last_used integer
---@field pinned boolean
---@field kind? "cmd"|"keymap"
---@field keys? string

---@type table<string, CmdRecord>
M.records = {}

---@type integer Monotonic version incremented on any stats change
M._version = 0

local cached_dir = nil
local cached_file = nil
local is_dirty = false
local save_timer = nil
local record_count = 0
local SAVE_DEBOUNCE_MS = 5000

---Get storage file path (cached per configured storage_dir)
---@return string
local function get_history_file()
  local dir = config.options.storage_dir or (vim.fn.stdpath("state") .. "/cmd-cockpit")
  if cached_file and cached_dir == dir then
    return cached_file
  end
  if vim.fn.isdirectory(dir) == 0 then
    vim.fn.mkdir(dir, "p")
  end
  cached_dir = dir
  cached_file = dir .. "/history.json"
  return cached_file
end

---Calculate Frecency score (Frequency + Recency + Pin)
---@param record CmdRecord
---@param now? integer Optional pre-fetched os.time()
---@return number
function M.calculate_frecency(record, now)
  local ts = now or os.time()
  local delta_seconds = math.max(0, ts - (record.last_used or 0))

  -- Recency boost:
  -- Used in last 10 minutes: +50 bonus (jumps straight to top)
  -- Used in last hour: +20 bonus
  -- Used in last 24h: +5 bonus
  local recency_boost = 0
  if delta_seconds < 600 then
    recency_boost = 50
  elseif delta_seconds < 3600 then
    recency_boost = 20
  elseif delta_seconds < 86400 then
    recency_boost = 5
  end

  local pin_bonus = record.pinned and 1000 or 0
  return (record.count * 2) + recency_boost + pin_bonus
end

---Prune lowest-frecency unpinned entries when history exceeds max_history_entries
local function prune_if_needed()
  local max_entries = config.options.max_history_entries or 300
  if record_count <= max_entries + 25 then
    return
  end

  local now = os.time()
  local unpinned = {}
  local actual_count = 0
  for k, rec in pairs(M.records) do
    actual_count = actual_count + 1
    if not rec.pinned then
      table.insert(unpinned, { key = k, score = M.calculate_frecency(rec, now), last_used = rec.last_used or 0 })
    end
  end
  record_count = actual_count
  if record_count <= max_entries then
    return
  end

  table.sort(unpinned, function(a, b)
    if a.score ~= b.score then
      return a.score < b.score
    end
    return a.last_used < b.last_used
  end)

  local to_remove = math.min(#unpinned, record_count - max_entries)
  for i = 1, to_remove do
    M.records[unpinned[i].key] = nil
    record_count = record_count - 1
  end
end

---Asynchronously write encoded JSON payload to disk using libuv
local function write_async()
  if not is_dirty then
    return
  end
  is_dirty = false
  local file = get_history_file()
  local ok, encoded = pcall(vim.json.encode, M.records)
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

---Schedule a debounced async save (non-blocking during typing)
function M.save()
  is_dirty = true
  if not save_timer or save_timer:is_closing() then
    save_timer = vim.uv.new_timer()
  else
    save_timer:stop()
  end
  save_timer:start(SAVE_DEBOUNCE_MS, 0, write_async_cb)
end

---Synchronously flush dirty history to disk (used on VimLeavePre or explicit flush)
function M.save_sync()
  if save_timer and not save_timer:is_closing() then
    pcall(save_timer.stop, save_timer)
  end
  if not is_dirty then
    return
  end
  is_dirty = false
  local file = get_history_file()
  local ok, encoded = pcall(vim.json.encode, M.records)
  if not ok or not encoded then
    return
  end
  local f = io.open(file, "w")
  if f then
    f:write(encoded)
    f:close()
  end
end

---Close debounced save timer on exit
function M.cleanup()
  if save_timer then
    if not save_timer:is_closing() then
      pcall(save_timer.stop, save_timer)
      pcall(save_timer.close, save_timer)
    end
    save_timer = nil
  end
end

---Record execution of a command or keymap
---@param cmd string
---@param kind? "cmd"|"keymap"
---@param raw_keys? string
function M.record_command(cmd, kind, raw_keys)
  local trimmed = vim.trim(cmd)
  if trimmed == "" then
    return
  end

  -- Check if ignored
  for _, pat in ipairs(config.options.ignore_patterns or {}) do
    if trimmed:match(pat) then
      return
    end
  end

  local k_type = kind or "cmd"
  local id = trimmed

  if k_type == "keymap" then
    id = raw_keys or trimmed:match("^(<[^>]+>[^%s%(]+)") or trimmed:match("^([^%s%(]+)") or trimmed
  else
    -- Strip leading colon for Ex commands
    id = trimmed:gsub("^:", "")
  end

  local now = os.time()
  local rec = M.records[id]
  if rec then
    rec.count = rec.count + 1
    rec.last_used = now
    rec.kind = k_type
    rec.cmd = trimmed
    rec.keys = raw_keys or rec.keys or id
  else
    M.records[id] = {
      id = id,
      cmd = trimmed,
      count = 1,
      last_used = now,
      pinned = false,
      kind = k_type,
      keys = raw_keys or id,
    }
    record_count = record_count + 1
    prune_if_needed()
  end

  M._version = M._version + 1
  M.save()
end

---Toggle pin status for a command
---@param id_or_cmd string
---@return boolean
function M.toggle_pin(id_or_cmd)
  local rec = M.records[id_or_cmd]
  if not rec then
    for _, r in pairs(M.records) do
      if r.cmd == id_or_cmd or r.keys == id_or_cmd then
        rec = r
        break
      end
    end
  end

  if rec then
    rec.pinned = not rec.pinned
    M._version = M._version + 1
    M.save()
    return rec.pinned
  end
  return false
end

---Delete a command record
---@param id_or_cmd string
function M.delete_record(id_or_cmd)
  if M.records[id_or_cmd] then
    M.records[id_or_cmd] = nil
    record_count = math.max(0, record_count - 1)
    M._version = M._version + 1
    M.save()
    return
  end
  for k, r in pairs(M.records) do
    if r.cmd == id_or_cmd or r.keys == id_or_cmd then
      M.records[k] = nil
      record_count = math.max(0, record_count - 1)
      M._version = M._version + 1
      M.save()
      return
    end
  end
end

---Get top ranked commands sorted by frecency
---@param limit? integer
---@return CmdRecord[]
function M.get_top_commands(limit)
  local max_items = limit or 20
  local now = os.time()

  -- Fast O(N) path for statusline (limit == 1) without table allocation or sorting
  if max_items == 1 then
    local best = nil
    local best_score = -1
    local best_ts = -1
    for _, rec in pairs(M.records) do
      local score = M.calculate_frecency(rec, now)
      if score > best_score or (score == best_score and (rec.last_used or 0) > best_ts) then
        best = rec
        best_score = score
        best_ts = rec.last_used or 0
      end
    end
    return best and { best } or {}
  end

  local list = {}
  local scores = {}
  for _, rec in pairs(M.records) do
    table.insert(list, rec)
    scores[rec] = M.calculate_frecency(rec, now)
  end

  table.sort(list, function(a, b)
    local score_a = scores[a]
    local score_b = scores[b]
    if score_a ~= score_b then
      return score_a > score_b
    end
    return (a.last_used or 0) > (b.last_used or 0)
  end)

  local results = {}
  for i = 1, math.min(#list, max_items) do
    results[i] = list[i]
  end
  return results
end

---Load history from disk
function M.load()
  local file = get_history_file()
  local f = io.open(file, "r")
  if not f then
    return
  end
  local content = f:read("*a")
  f:close()

  if content and content ~= "" then
    local ok, data = pcall(vim.json.decode, content)
    if ok and type(data) == "table" then
      M.records = {}
      record_count = 0
      local now = os.time()
      for k, v in pairs(data) do
        if type(v) == "table" and (v.cmd or v.keys) then
          local id = v.id or k
          M.records[id] = {
            id = id,
            cmd = v.cmd or id,
            count = v.count or 1,
            last_used = v.last_used or now,
            pinned = v.pinned or false,
            kind = v.kind or "cmd",
            keys = v.keys or id,
          }
          record_count = record_count + 1
        end
      end
      prune_if_needed()
      M._version = M._version + 1
    end
  end
end

return M
