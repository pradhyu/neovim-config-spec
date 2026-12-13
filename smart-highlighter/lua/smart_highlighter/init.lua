local config = require("smart_highlighter.config")
local engine = require("smart_highlighter.core.engine")
local bookmarks = require("smart_highlighter.core.bookmarks")
local navigation = require("smart_highlighter.core.navigation")
local presets = require("smart_highlighter.core.presets")
local session = require("smart_highlighter.core.session")
local hud = require("smart_highlighter.ui.hud")
local picker = require("smart_highlighter.ui.picker")
local statusline = require("smart_highlighter.ui.statusline")

local M = {}

---Setup smart-highlighter plugin with user configuration
---@param user_opts? table
function M.setup(user_opts)
  config.setup(user_opts)
  engine.init()

  -- Auto filetype presets if enabled (scoped to the matching buffer; no global pollution or disk save)
  if config.options.presets.enabled and config.options.presets.auto_by_filetype then
    local group = vim.api.nvim_create_augroup("SmartHighlighterAutoPresets", { clear = true })
    vim.api.nvim_create_autocmd("FileType", {
      group = group,
      callback = function(args)
        local ft = vim.bo[args.buf].filetype
        local preset_name = config.options.presets.filetype_map[ft]
        if preset_name then
          presets.load_preset(preset_name, false, {
            scope = "buffer",
            target_buf = args.buf,
            skip_save = true,
          })
        end
      end,
    })
  end

  -- Reconcile highlights on TextChanged / BufWinEnter with a single reused libuv timer
  local render_group = vim.api.nvim_create_augroup("SmartHighlighterRender", { clear = true })
  if M._render_timer then
    pcall(function()
      M._render_timer:stop()
      M._render_timer:close()
    end)
    M._render_timer = nil
  end
  local render_timer = vim.uv.new_timer()
  M._render_timer = render_timer
  local dirty_bufs = {}

  local function debounced_render(buf)
    dirty_bufs[buf] = true
    if not render_timer or render_timer:is_closing() then
      return
    end
    render_timer:stop()
    render_timer:start(config.options.debounce_ms or 80, 0, vim.schedule_wrap(function()
      local pending = dirty_bufs
      dirty_bufs = {}
      for b, _ in pairs(pending) do
        if vim.api.nvim_buf_is_valid(b) and vim.api.nvim_buf_is_loaded(b) then
          engine.render_buffer(b)
        end
      end
    end))
  end

  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
    group = render_group,
    callback = function(args)
      if not engine.has_active_slots() then
        return
      end
      if not engine.is_buffer_enabled(args.buf) then
        return
      end
      debounced_render(args.buf)
    end,
  })

  vim.api.nvim_create_autocmd({ "BufWinEnter", "BufEnter" }, {
    group = render_group,
    callback = function(args)
      local buf = args.buf
      if engine.needs_render(buf) and engine.is_buffer_enabled(buf) then
        debounced_render(buf)
      end
      if args.event == "BufWinEnter" and bookmarks.has_bookmarks_for_buf(buf) then
        bookmarks.render_buffer(buf)
      end
    end,
  })

  vim.api.nvim_create_autocmd("BufReadPost", {
    group = render_group,
    callback = function(args)
      if bookmarks.has_bookmarks_for_buf(args.buf) then
        bookmarks.render_buffer(args.buf)
      end
    end,
  })

  vim.api.nvim_create_autocmd({ "BufWipeout", "BufDelete" }, {
    group = render_group,
    callback = function(args)
      dirty_bufs[args.buf] = nil
      engine.clear_buf_cache(args.buf)
      bookmarks.clear_buf_cache(args.buf)
    end,
  })

  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = render_group,
    callback = function()
      if M._render_timer and not M._render_timer:is_closing() then
        pcall(function()
          M._render_timer:stop()
          M._render_timer:close()
        end)
      end
      M._render_timer = nil
    end,
  })

  -- Auto-restore and auto-persist session
  local p_opts = config.options.persistence
  local p_enabled = (type(p_opts) == "table" and p_opts.enabled ~= false) or (p_opts == true)

  if p_enabled then
    local sess_group = vim.api.nvim_create_augroup("SmartHighlighterPersistence", { clear = true })

    -- Load session on startup
    if type(p_opts) ~= "table" or p_opts.auto_load ~= false then
      vim.api.nvim_create_autocmd("VimEnter", {
        group = sess_group,
        once = true,
        callback = function()
          session.load_session(nil, true)
        end,
      })
      -- If Neovim has already started (e.g. hot reload or lazy load), load immediately
      if vim.v.vim_did_enter == 1 then
        session.load_session(nil, true)
      end
    end

    -- Multi-repo / project switching on DirChanged
    vim.api.nvim_create_autocmd("DirChanged", {
      group = sess_group,
      callback = function()
        session.check_and_switch_project()
      end,
    })

    -- Flush auto-save on buffer write, focus lost, or exit
    vim.api.nvim_create_autocmd({ "BufWritePost", "FocusLost", "VimLeavePre" }, {
      group = sess_group,
      callback = function(args)
        session.flush_save()
        if args.event == "VimLeavePre" then
          session.cleanup()
        end
      end,
    })
  end
end

-- Forward Core APIs
M.toggle = engine.toggle_word
M.add_pattern = engine.add_slot
M.remove_slot = engine.remove_slot
M.toggle_slot = engine.toggle_slot
M.clear_all = engine.clear_all
M.get_slots = function() return engine.slots end
M.toggle_terminal = engine.toggle_terminal
M.enable_terminal = engine.enable_terminal
M.disable_terminal = engine.disable_terminal
M.is_terminal_enabled = engine.is_buffer_enabled

-- Forward Navigation APIs
M.jump_next = navigation.jump_next
M.jump_prev = navigation.jump_prev
M.jump_any_next = function() navigation.jump_any(true) end
M.jump_any_prev = function() navigation.jump_any(false) end

-- Forward Preset APIs
M.load_preset = presets.load_preset
M.select_preset = presets.select_preset_interactive

-- Forward Persistence APIs
M.save_session = session.save_session
M.load_session = session.load_session
M.export_session = session.save_session
M.import_session = session.load_session
M.toggle_auto_persist = session.toggle_auto_persist
M.find_project_root = session.find_project_root
M.get_git_branch = session.get_git_branch

-- Forward UI APIs
M.open_hud = hud.open
M.export_quickfix = picker.export_to_quickfix
M.open_bottom_pane = picker.open_bottom_pane
M.search_matches = picker.telescope_picker
M.statusline = statusline.get

---Prompt for custom regex to highlight
function M.add_regex_interactive()
  vim.ui.input({ prompt = "SmartHighlight Regex: " }, function(input)
    if input and input ~= "" then
      local id = engine.add_slot(input, { is_regex = true, whole_word = false, name = input })
      vim.notify(string.format("[SmartHighlight] Added regex to slot #%d: '%s'", id, input), vim.log.levels.INFO)
    end
  end)
end

---Toggle treesitter enclosing scope highlight for word under cursor
function M.toggle_scope()
  local id, action = engine.toggle_word(nil, true)
  if id and action == "added" then
    vim.notify(string.format("[SmartHighlight] Highlighted symbol within Treesitter scope (Slot #%d)", id), vim.log.levels.INFO)
  elseif id and action == "removed" then
    vim.notify(string.format("[SmartHighlight] Removed scope highlight (Slot #%d)", id), vim.log.levels.INFO)
  end
end

-- Forward Buffer Scope APIs
M.toggle_slot_scope = engine.toggle_slot_scope
M.set_default_scope = engine.set_default_scope

---Toggle default highlighting buffer scope (All Buffers ⟷ Current Buffer Only)
---@param scope? "all"|"current"|"toggle"
---@return string
function M.toggle_buffer_scope(scope)
  local new_scope = engine.set_default_scope(scope)
  local desc = new_scope == "all" and "All Open Buffers" or "Current Buffer Only"
  vim.notify(string.format("[SmartHighlight] Highlight scope: %s", desc), vim.log.levels.INFO)
  return new_scope
end

---Toggle highlight strictly for the CURRENT buffer
---@param custom_text? string
function M.toggle_current_buffer(custom_text)
  local id, action = engine.toggle_word(custom_text, false, "current")
  if id and action == "added" then
    vim.notify(string.format("[SmartHighlight] Highlighted in CURRENT buffer only (Slot #%d)", id), vim.log.levels.INFO)
  elseif id and action == "removed" then
    vim.notify(string.format("[SmartHighlight] Removed highlight (Slot #%d)", id), vim.log.levels.INFO)
  end
end

---Toggle highlight across ALL open buffers
---@param custom_text? string
function M.toggle_all_buffers(custom_text)
  local id, action = engine.toggle_word(custom_text, false, "all")
  if id and action == "added" then
    vim.notify(string.format("[SmartHighlight] Highlighted across ALL open buffers (Slot #%d)", id), vim.log.levels.INFO)
  elseif id and action == "removed" then
    vim.notify(string.format("[SmartHighlight] Removed highlight (Slot #%d)", id), vim.log.levels.INFO)
  end
end

-- Forward Bookmark APIs
M.add_bookmark = bookmarks.toggle_interactive
M.quick_add_bookmark = bookmarks.quick_add
M.toggle_bookmark = bookmarks.quick_toggle
M.toggle_global_bookmarks = bookmarks.toggle_global
M.delete_bookmark = bookmarks.remove_current
M.remove_bookmark = bookmarks.remove_bookmark
M.clear_bookmarks = bookmarks.clear_all
M.jump_bookmark = bookmarks.jump
M.jump_bookmark_next = function(tag) bookmarks.jump(true, tag) end
M.jump_bookmark_prev = function(tag) bookmarks.jump(false, tag) end
M.search_bookmarks = bookmarks.search_picker
M.bottom_pane_bookmarks = bookmarks.open_bottom_pane
M.filter_bookmarks = bookmarks.select_tag_filter
M.get_bookmarks = function() return bookmarks.bookmarks end
M.get_bookmark_tag_counts = bookmarks.get_tag_counts

return M
