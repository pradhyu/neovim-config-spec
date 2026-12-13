local pin = require("buffer_buddy.core.pin")
local uv = vim.uv or vim.loop

local M = {}

local _token_cache = {} -- buf -> { tick = integer, tokens = integer }

---Format bytes into human-readable string
---@param bytes integer
---@return string
local function format_bytes(bytes)
  if bytes < 1024 then
    return string.format("%d B", bytes)
  elseif bytes < 1024 * 1024 then
    return string.format("%.1f KB", bytes / 1024)
  else
    return string.format("%.2f MB", bytes / (1024 * 1024))
  end
end

---O(1) token estimate for statusline redraws (zero full-buffer copy, zero regex, zero disk stat)
---@param buf? integer
---@return integer
function M.get_token_estimate(buf)
  local target_buf = buf or vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(target_buf) then
    return 0
  end
  local tick = vim.api.nvim_buf_get_changedtick(target_buf)
  local cached = _token_cache[target_buf]
  if cached and cached.tick == tick then
    return cached.tokens
  end
  local line_count = vim.api.nvim_buf_line_count(target_buf)
  local bytes = vim.api.nvim_buf_get_offset(target_buf, line_count)
  if not bytes or bytes < 0 then
    bytes = 0
  end
  local tokens = math.ceil(bytes / 4)
  _token_cache[target_buf] = { tick = tick, tokens = tokens }
  return tokens
end

function M.clear_cache(buf)
  if buf then
    _token_cache[buf] = nil
  else
    _token_cache = {}
  end
end

---Get comprehensive metrics and inspection info for a buffer
---@param buf? integer
---@return table
function M.get_info(buf)
  local target_buf = buf or vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(target_buf) then
    return { valid = false }
  end

  local name = vim.api.nvim_buf_get_name(target_buf)
  local line_count = vim.api.nvim_buf_line_count(target_buf)
  local char_count = vim.api.nvim_buf_get_offset(target_buf, line_count)
  if not char_count or char_count < 0 then
    char_count = 0
  end

  local word_count = 0
  if line_count <= 20000 then
    local lines = vim.api.nvim_buf_get_lines(target_buf, 0, -1, false)
    for _, line in ipairs(lines) do
      for _ in line:gmatch("%S+") do
        word_count = word_count + 1
      end
    end
  else
    word_count = math.floor(char_count / 5)
  end

  -- LLM Token estimation: ~4 chars per token
  local est_tokens = math.ceil(char_count / 4)

  local file_size = char_count
  if name ~= "" and uv and uv.fs_stat then
    local st = uv.fs_stat(name)
    if st and st.size then
      file_size = st.size
    end
  elseif name ~= "" and vim.fn.filereadable(name) == 1 then
    file_size = vim.fn.getfsize(name)
  end

  local is_pinned = pin.is_pinned(target_buf)
  local is_modified = vim.bo[target_buf].modified
  local is_readonly = vim.bo[target_buf].readonly or not vim.bo[target_buf].modifiable
  local filetype = vim.bo[target_buf].filetype
  local encoding = vim.bo[target_buf].fileencoding ~= "" and vim.bo[target_buf].fileencoding or vim.o.encoding
  local fileformat = vim.bo[target_buf].fileformat
  local short_name = name ~= "" and (name:match("([^/\\]+)$") or name) or "[No Name]"

  return {
    valid = true,
    buf = target_buf,
    name = name ~= "" and name or "[No Name]",
    short_name = short_name,
    relative_path = name ~= "" and vim.fn.fnamemodify(name, ":~:.") or "[No Name]",
    lines = line_count,
    words = word_count,
    chars = char_count,
    tokens = est_tokens,
    size_bytes = file_size,
    size_formatted = format_bytes(file_size),
    is_pinned = is_pinned,
    is_modified = is_modified,
    is_readonly = is_readonly,
    filetype = filetype ~= "" and filetype or "text",
    encoding = encoding,
    fileformat = fileformat,
  }
end

return M
