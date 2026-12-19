# Neovim Configuration Specification (`LAZY-SPEC.md`)

> **Note for AI Agents & LLMs:**
> This document is a standalone declarative specification for reproducing this Neovim environment on any machine. When instructed to configure a fresh machine or Neovim instance, read this spec and generate the corresponding Lua configuration files in `~/.config/nvim/`.

---

## 1. Base Setup & Foundation
* **Framework:** [LazyVim](https://www.lazyvim.org/) starter template.
* **Neovim Version:** `>= 0.10.0`
* **External CLI & Multiplexer Dependencies:**
  * `ripgrep` (`rg`) - for fast project search.
  * `fd` - for fast file search.
  * `tmux` (`>= 3.2`) with [TPM](https://github.com/tmux-plugins/tpm) and [tmux-sessionx](https://github.com/omerxx/tmux-sessionx) - fuzzy session manager with preview, window lists, zoxide navigation, and session creation/deletion.
  * `fzf` (`>= 0.53`) - fuzzy finder for terminal and tmux-sessionx.
  * `bat` - syntax-highlighted previewer for tmux-sessionx.
  * `zoxide` - smart directory jumper integrated with tmux-sessionx.
  * `agy` (Antigravity CLI) - for AI pair programming.
  * `leaf` (`leaf-markdown-viewer`) - terminal Markdown reader with interactive TOC, fuzzy picker, and watch mode.
  * `mermaid-cli` (`mmdc`) - for compiling Mermaid diagrams into terminal images.
  * `helix` (`hx`) - secondary modal editor.

---

## 2. Plugin Inventory & Specifications

### A. Projects & Multi-Workspace Management (VSCode-like)
* **`folke/snacks.nvim` (Projects & Search Suite)**:
  * Automatically indexes repositories in `~/git`, `~/projects`, `~/workspace`, and `~/.config`.
  * Detects project roots using `.git`, `package.json`, `Cargo.toml`, `go.mod`, `pyproject.toml`.
  * **Search & Grep Capabilities:**
    * `<leader>fb` / `<leader>,`: Search **Buffer Names & Paths** (finds buffers by file path / name).
    * `<leader>sB`: **Grep Open Buffers** (searches / greps actual text & content across all loaded buffers and active terminals).
    * `<leader>sb`: **Buffer Lines** (fuzzy search / grep text within current active buffer).
    * `<leader>/` or `<leader>sg`: **Live Grep** across entire project workspace.
    * `<leader>sw` / `<leader>sW`: **Grep Word** under cursor across workspace.
    * `<leader><space>` / `<leader>ff`: **Find Files** in workspace.
    * `<leader>fp` or `<leader>sp`: **Find & Switch Projects / Workspaces**.
  * **Commands & Fuzzy Palette:**
    * `<leader>:`: **Command History Picker** (fuzzy search previous commands with live preview).
    * `<leader>sC`: **All Commands Palette** (fuzzy search every Neovim & plugin command).
* **`folke/persistence.nvim` (Session & Workspace State)**:
  * Saves and restores full buffer lists, tab layouts, and cursor positions per project and per git branch (`branch = true`).
  * **Empty/Scratch Tab Guard (`User PersistenceSavePre`)**: Automatically closes non-active tabs containing only empty unnamed `[No Name]` or scratch (`nofile` / `prompt` / `quickfix` / `help`) buffers before `:mksession` runs so empty tabs never accumulate across restarts.
  * Keymaps:
    * `<leader>qs`: Restore current workspace session
    * `<leader>qS`: Select from saved workspace sessions
    * `<leader>ql`: Restore last session
    * `<leader>qd`: Don't save current session

### B. Color Schemes & Theme Switcher
* **`zaldih/themery.nvim`**: Interactive theme switcher with instant live preview.
  * Keymaps: `<leader>uC` or `<leader>uT` $\rightarrow$ `:Themery`
  * Preloaded theme list: `tokyonight-night`, `tokyonight-storm`, `tokyonight-moon`, `catppuccin-mocha`, `catppuccin-macchiato`, `catppuccin-frappe`, `catppuccin-latte`, `kanagawa-wave`, `kanagawa-dragon`, `kanagawa-lotus`, `rose-pine-main`, `rose-pine-moon`, `rose-pine-dawn`, `cyberdream`, `gruvbox`, `everforest`, `solarized-osaka`, `onedark`, `nightfox`, `duskfox`, `nordfox`, `carbonfox`, `terafox`.
* **Themes Installed:**
  1. `catppuccin/nvim` (`mocha`, `macchiato`, `frappe`, `latte`)
  2. `rebelot/kanagawa.nvim` (`wave`, `dragon`, `lotus`)
  3. `rose-pine/neovim` (`main`, `moon`, `dawn`)
  4. `EdenEast/nightfox.nvim` (`nightfox`, `duskfox`, `nordfox`, `carbonfox`, `terafox`)
  5. `scottmckendry/cyberdream.nvim` (Neon cyberpunk high contrast)
  6. `ellisonleao/gruvbox.nvim` (Hard/medium contrast)
  7. `neanias/everforest-nvim` (Earthy green tones)
  8. `craftzdog/solarized-osaka.nvim` (Modern solarized)
  9. `navarasu/onedark.nvim` (Deep / dark atom style)
  10. `folke/tokyonight.nvim` (Default LazyVim dark blue)

## C. AI & Agent Integration
* **`folke/sidekick.nvim`**:
  * Tools: `antigravity` (`cmd = { "agy" }`)
  * Keymaps:
    * `<leader>aa`: Toggle Antigravity terminal split
    * `<leader>as`: Send visual selection / buffer context to Antigravity
* **`folke/snacks.nvim`**:
  * Keymap: `<leader>ag` $\rightarrow$ Floating terminal running `agy` (85% width/height, rounded border).
* **`antigravity.nvim`**: Local remote RPC helper for Antigravity skills.

### D. Markdown & Documentation
* **`leaf` (Leaf Markdown Viewer)**:
  * Fast terminal-based Markdown reader with GUI-like interactive table of contents, fuzzy file picker, search, and live watch mode.
  * Installation: `brew install leaf-markdown-viewer` or `cargo install leaf-markdown-viewer` or direct binary from `github.com/RivoLink/leaf`.
  * Integration:
    * Run via `:TermTool leaf %` or `:TermTool leaf -w %` inside Neovim.
    * Keymap: `<leader>tm` (Launch Leaf in watch mode for active buffer).
* **`lazyvim.plugins.extras.lang.markdown`**:
  * **`MeanderingProgrammer/render-markdown.nvim`**: Full in-buffer rich rendering of Markdown tables, callout blocks (`> [!NOTE]`), interactive checkboxes, styled headings, and code block badges.
  * **`iamcco/markdown-preview.nvim`**: Real-time browser preview with synchronous scrolling and interactive Mermaid graphs.
* **`folke/snacks.nvim` (Image & Mermaid Rendering)**:
  * In-buffer graphical rendering of Mermaid diagrams (`flowchart`, `sequenceDiagram`, `erDiagram`, etc.) and image attachments directly within Ghostty/Kitty-compatible terminals via `mermaid-cli` (`mmdc`).

### E. Custom / Specialized Plugins Developed
* **`harness-use-neovim`** (Repo: `pkshrestha/harness-use-neovim`, Local: `~/git/harness-use-neovim`):
  * High-performance, 100% pure Lua remote bridge for Neovim pairing with AI harnesses (Antigravity, Claude, etc.) and terminal subshells.
  * **Key Features:**
    * Full RPC execution (`eval`, `expr`, `exec`, `keys`, `call`) with structured JSON or raw text return values.
    * Complete buffer, window, tab, cursor, and visual selection manipulation.
    * In-editor UI popups, toasts (`vim.notify`), and side-by-side diffs.
    * Seamless `$EDITOR` / `GIT_EDITOR` blocking wait mode (`nvim-cli.lua edit --wait`) eliminating nested Neovim sessions inside `:terminal`.
    * Autocmd event pub/sub streaming (`BufWritePost`, `CursorMoved`, `User`, etc.).
    * Dynamic hot-reloading (`:NvimCLIReload` or `nvim-cli.lua reload`) without restarting Neovim.
  * **Commands:** `:NvimCLI info`, `:NvimCLI reload`, `:NvimCLI socket`, `:NvimCLIReload`, `:NvimCLISocket`

* **`rest-master.nvim`** (Repo: `pkshrestha/rest-master`, Local: `~/git/rest-master`):
  * Powerful, native Neovim REST API client and HTTP request runner with live response split, syntax highlighting, environment variables, and header management.
  * **Commands:** `:RestMasterRun`, `:RestMasterEnv`, `:RestMasterHistory`, `:RestMasterHeaders`

* **`neovim-send-to-terminal`** (Repo: `pkshrestha/neovim-send-to-terminal`, Local: `~/git/neovim-send-to-terminal`):
  * Smart code/command dispatcher to active Neovim terminal buffers with markdown code-block awareness, command filtering, and multi-terminal target routing.
  * **Commands:** `:SendToTerminal`, `:SendToTerminalSelect`, `:SendToTerminalBlock`

* **`nepali-calendar.nvim`** (Repo: `pkshrestha/neovim-nepali-calendar`, Local: `~/git/neovim-nepali-calendar`):
  * Bikram Sambat (BS) Nepali calendar in Neovim with upcoming festival reminders, daily tithi, and date conversion (BS $\leftrightarrow$ AD).
  * **Keymaps:**
    * `<leader>nc`: Toggle Nepali Calendar popup
    * `<leader>nt`: Show today's Bikram Sambat date
    * `<leader>nu`: Update festivals and events
    * `<leader>ns`: Search Nepali festivals
    * `<leader>nd`: Date converter (BS $\leftrightarrow$ AD)

* **`json-plot.nvim`** (Local repo: `~/git/neovim-json-visualizer`):
  * In-editor JSON visualizer and data plotter.
  * **Commands:** `:JsonPlot`, `:JsonPlotReload`

* **`super-perf.nvim`** (Repo: `pradhyu/super-perf.nvim`, Local: `~/git/super-perf.nvim`, Lua module: `perf_lens`):
  * Performance profiler, frame-drop jitter detector, on-demand plugin manager, and automated optimization advisor.
  * **Commands:** `:PerfLens`, `:PerfLens plugins`, `:PerfLens advisor`, `:PerfLens waterfall`, `:PerfLens disable <plugin>`, `:PerfLens enable <plugin>`, `:PerfLens memory`, `:PerfLens export`
  * **Keymaps:**
    * `<leader>up`: Toggle Performance Lens Dashboard
    * `<leader>uP`: Interactive Plugin Manager & On-Demand Toggler
    * `<leader>ua`: Optimization Advisor Rules & Code Snippets
    * `<leader>uw`: Startup Waterfall Timeline View
    * `<leader>um`: Lua Memory and Garbage Collection

* **`super-terminal.nvim`** (Repo: `pradhyu/super-terminal.nvim`, Local: `~/git/super-terminal.nvim`, Lua module: `terminal_enhancement`):
  * Unified modern terminal suite: Multi-direction persistent terminals, intelligent Markdown/REPL code dispatcher, prompt stripping, stepper execution, execution outcome recording & clipboard sync, interactive process & port killer, dynamic renaming, and smart compiler/stacktrace link navigation.
  * **Key Features:**
    * **VS Code-Style Sticky Scroll:** Pinned terminal header (`winbar`) that stays fixed at the top when scrolling up through terminal output history, dynamically displaying the command that produced the visible output section (`📌 [Sticky Scroll] ⚡ <cmd> (L<start>-L<end>)`).
    * **Fish-Like Autocomplete & Dimmed Ghost Text:** Interactive command launcher (`:TermPrompt` / `<leader>tp` / `<leader>ti`) with real-time dimmed virtual text suggestions from plugin history, shell history (`~/.zsh_history`, `~/.bash_history`), and project scripts. Accept with `<Right>`, `<Tab>`, `<C-e>`, `<C-f>`, or word-by-word with `<Alt-Right>`.
    * **Last Fired Command as Name Across All Pickers:** Terminals dynamically display their most recent command or active foreground process with a `⚡ <command>` indicator across Switcher (`<leader>tl`), Unhide Picker (`<leader>tu`), and Process Manager (`<leader>tk`).
    * **Live Dual-Pane Terminal Output Preview:** Interactive selection modals show a real-time 60-line live buffer tail alongside process tree, listening ports, and PTY state.
    * **Smart Markdown & REPL Extraction:** Automatically strips shell prompts (`$ `, `PS >`, `>>> `, `... `), filters tutorial output lines, and extracts inline backtick commands (`` `cargo test` ``).
    * **Code Block & Step-Through Execution:** Send entire Markdown code fences, Treesitter statement blocks, or execute step-by-step (`<leader>tsn`) while auto-advancing to the next statement.
    * **Outcome Recording & Clipboard Sync:** Automatically captures terminal output, strips ANSI colors, auto-copies to system clipboard (`"+"`), and provides a float outcome inspection modal (`<leader>tso`, `<leader>tsh`).
    * **Multi-Line Continuation & Auto-Expansion:** Automatically detects `\` (Bash/Zsh) and `` ` `` (PowerShell) continuations. Selecting any single line of a multi-line command automatically captures and sends the entire command without premature line breaks.
    * **Atomic Bracketed Paste:** Wraps multi-line code blocks in `\e[200~ ... \e[201~` with auto-dedent to prevent premature execution.
    * **Multi-Select Process & Port Killer:** Floating UI (`<Space>`, `a`, `h`, `<CR>`) to selectively or batch terminate background terminal processes.
    * **Unhide & Show Picker:** Interactive multi-select checklist (`<leader>tu`) to check and restore hidden background terminals.
    * **One-Key Background Purge:** Instantly terminates hidden terminals and frees PTYs/memory (`:TermClean`).
    * **Dynamic Renaming:** Runtime terminal and buffer renaming (`term://<name>`).
    * **Dynamic Fullscreen Zoom & Maximize:** Pressing `<M-z>` (in Normal or Terminal mode), `<leader>tz`, or `:TermZoom` toggles the floating modal between its 85% centered geometry and **100% maximized full screen** (`col=0, row=0, 100% lines x 100% cols`). For split terminals, it toggles window maximization.
    * **Universal Quick-Close & Hide:** `q` (in Normal mode), `<C-q>` (in Terminal mode), `<Esc><Esc><Esc>`, or `:TermHide` closes/hides terminal windows without killing underlying jobs or deleting buffers (`bufhidden = "hide"`).
    * **Multi-Environment Tmux Session Manager:** In-Neovim Tmux manager supporting local Linux, Windows Subsystem for Linux (WSL) with arbitrary distro names (`Ubuntu`, `Debian`, `Arch`), and remote SSH VMs/hosts. Features interactive `Snacks.picker` live dual-pane preview displaying active sessions, attachment status, creation timestamps, and detailed window/pane lists. Attach cleanly in centered modal floats or splits, and detach (`Ctrl+b d`) cleanly back to Neovim without orphaned windows. Targets are fully configurable and dynamically registerable.
    * 📖 **Comprehensive Documentation:** Full configuration specs, command matrices, layout triggers (`<CR>`, `<C-v>`, `<C-s>`, `<C-t>`), and cross-platform workflows are documented in [super-terminal.nvim/README.md](file:///home/pkshrestha/git/super-terminal.nvim/README.md).
  * **Commands:** `:TermToggle`, `:TermHide`, `:TermHideAll`, `:TermShow`, `:TermShowAll`, `:TermUnhide`, `:TermUnhideAll`, `:TermShowPicker`, `:TermPrompt`, `:TermExec`, `:TermFloat`, `:TermSplit`, `:TermTool`, `:TermRun`, `:TermSend`, `:TermSendLine`, `:TermSendBlock`, `:TermSendStep`, `:TermSendFile`, `:TermOutcome`, `:TermHistory`, `:TermCopyOutput`, `:TermPasteOutput`, `:TermToggleCopy`, `:TermTogglePaste`, `:TermSendJoined`, `:TermSelect`, `:TermTarget`, `:TermRename`, `:TermBuffer`, `:TermList`, `:TermKill`, `:TermClean`, `:TermKillHidden`, `:TermKillAll`, `:TermPicker`, `:TermSwitch`, `:TermFind`, `:TermTmux`, `:TermTmuxTarget`, `:TermTmuxNew`, `:TermTmuxAdd`, `:TermTmuxProject`, `:TermTmuxWindows`, `:TermTmuxRename`, `:TermTmuxSend`, `:TermZoom`, `:TermMaximize`
  * **Keymaps:**
    * `<leader>tt`: Toggle Default Floating Terminal (Show if hidden, Hide if shown)
    * `<leader>tl`: Open interactive terminal list and live filter switcher (`:TermPicker` / `:TermList`)
    * `<leader>ti`: Open interactive terminal prompt with Fish-like live ghost text autocomplete (`:TermPrompt`)
    * `<leader>tp`: Run command with Fish-like autocomplete & history ghost text (`:TermPrompt`)
    * `<leader>tu`: Open interactive Unhide Picker to check and restore hidden terminals (`:TermUnhide`)
    * `<leader>tU`: Unhide and show all hidden terminal windows at once (`:TermShowAll`)
    * `<leader>tT`: Interactive Tmux Session Manager across Local/WSL/SSH (`:TermTmux`)
    * `<leader>tM`: Switch or Configure Tmux Targets / VMs (`:TermTmuxTarget`)
    * `<leader>tP`: Instant Tmux Project / Zoxide Session Creator (`:TermTmuxProject`)
    * `<leader>tz` / `<M-z>`: Toggle Terminal Zoom / Maximize to Fullscreen (`:TermZoom`)
    * `<leader>tZ`: Hide All Open Terminal Windows (Preserves background jobs)
    * `<leader>tf`: Toggle Centered Floating Terminal
    * `<leader>th`: Toggle Horizontal Bottom Split Terminal
    * `<leader>tv`: Toggle Vertical Right Split Terminal
    * `<leader>tss`: Send current line / inline command with prompt stripping (`:TermSend line`)
    * `<leader>tsb`: Send current code block (Markdown fence or Treesitter node) (`:TermSend block`)
    * `<leader>tsn`: Send command and step cursor to next executable line (`:TermSend step`)
    * `<leader>tsf`: Send entire buffer / file to terminal (`:TermSend file`)
    * `<leader>ts`: Send visual selection with Bracketed Paste (`:TermSend visual`)
    * `<leader>tS`: Send lines joined with `\` (Bash) or `` ` `` (PowerShell)
    * `<leader>tsh`: Show interactive execution history modal (`:TermHistory`)
    * `<leader>tso`: Show last outcome float modal (`:TermOutcome`)
    * `<leader>tsy`: Copy last outcome to system clipboard (`:TermCopyOutput`)
    * `<leader>tsp`: Paste last outcome as commented lines below command (`:TermPasteOutput`)
    * `<leader>tc`: Interactive prompt to select/change target terminal
    * `<leader>tr`: Rename terminal session
    * `<leader>tk`: Interactive Multi-Select Terminal Killer
    * `<leader>tX`: Clean all background/hidden terminal buffers
    * `<leader>tB`: Open terminal directly as a regular buffer in current window
    * `<leader>tg`: Open LazyGit Popup Terminal
    * `<leader>top`: Open htop Process Monitor Terminal
    * `<leader>tm`: Open Leaf Markdown Viewer in Watch Mode for current buffer

* **`omerxx/tmux-sessionx`** (GitHub: `https://github.com/omerxx/tmux-sessionx`, Config: `~/.config/tmux/tmux.conf`):
  * Premium fuzzy Tmux session manager with real-time pane previews, session killing, renaming, and Zoxide project jumping.
  * **Key Features:**
    * **Interactive Floating Fuzzy Finder:** Opens a centered floating modal window powered by `fzf --tmux` and `bat` syntax previews.
    * **Zoxide Directory Navigation:** Jump into any workspace or git repository registered in `zoxide` directly as a new or existing session.
    * **Workspace Indexing:** Automatically indexes repositories across `~/git`, `~/projects`, and `~/.config`.
    * **Session Controls:** Fast session creation (`<C-a>`), deletion (`<C-x>`), window expansion (`<C-w>`), and path navigation.
    * **Configuration & Keymaps:**
      * Keybinding: `<prefix>+o` (Prefix: `C-Space` or `C-b`).
      * Managed via TPM (`~/.config/tmux/plugins/tpm`) with `@sessionx-zoxide-mode 'on'`, `@sessionx-preview-location 'right'`, and 85% height / 80% width geometry.
    * **Windows & WSL Cross-Platform Bridge Architecture (Example: Fedora in WSL):**
      * **Scenario:** You run native Windows Neovim (`nvim.exe` or Neovide) on Windows 11, while your dev environment, compiler toolchains, Tmux, and `tmux-sessionx` run inside a **Fedora** WSL distribution (`wsl -d Fedora`).
      * **Configuration in `lua/plugins/terminal-enhancement.lua` (or `opts`):**
        ```lua
        tmux = {
          default_target = "wsl_fedora",
          layout = "float", -- "float" | "horizontal" | "vertical" | "tab"
          targets = {
            wsl_fedora = {
              distro = "Fedora",
              desc = "Fedora Linux (WSL)",
            },
          },
        }
        ```
      * **Execution Pipeline Under the Hood:**
        1. **Session Discovery:** Windows Neovim invokes:
           `wsl.exe -d Fedora -- tmux list-sessions -F "#{session_name}:#{session_windows}:#{session_attached}:#{session_created}"`
           Sessions running inside Fedora are fetched and rendered with window counts, attach states, and preview panes inside Neovim's `Snacks.picker`.
        2. **PTY Attachment:** When selecting or creating a session (e.g. `dev`), Windows Neovim calls:
           `vim.fn.termopen({ "wsl.exe", "-d", "Fedora", "--", "tmux", "attach-session", "-t", "dev" })`
           Windows ConPTY hooks directly into Fedora's Linux PTY, opening a centered 85% floating terminal with full 256color/RGB and mouse support.
        3. **In-Session `tmux-sessionx` Operation:**
           Inside the attached window, you are inside Fedora. Pressing `<prefix>+o` (`Ctrl+Space o` or `Ctrl+b o`) launches `tmux-sessionx`'s interactive fuzzy finder, searching Fedora's `zoxide` history, `~/git`, and `~/projects` with live `bat` syntax previews.
        4. **Clean Detach:**
           Pressing `Ctrl+b d` detaches the session inside Fedora, cleanly terminates the `wsl.exe` terminal job, and closes the floating window, instantly returning you to your Windows Neovim buffer.
      * **Available Commands in Windows Neovim:**
        * `:TermTmux wsl_fedora` $\rightarrow$ Open session manager targeting Fedora directly.
        * `:TermTmuxNew wsl_fedora` $\rightarrow$ Create and attach to a new named session inside Fedora.
        * `:TermTmuxTarget` $\rightarrow$ Switch active target between Fedora, other WSL distros, or remote SSH VMs.
        * `:TermTmuxAdd` $\rightarrow$ Interactive wizard to register another WSL distro (e.g. Debian, Ubuntu) on the fly without restarting Neovim.

* **`super-highlighter.nvim`** (Repo: `pradhyu/super-highlighter.nvim`, Local: `~/git/super-highlighter.nvim`, Lua module: `smart_highlighter`):
  * Ultra-fast, 16-slot multi-keyword, pattern, regex, and Treesitter scope-aware visual highlighter with floating HUD and match navigation.
  * **Key Features:**
    * **16-Slot Dynamic Palette:** Theme-adaptive light/dark color slots with high contrast and luminescence.
    * **Treesitter Scope Bounded Highlighting:** Confines highlight matches strictly to enclosing function/method/block AST scope (`<leader>hs`).
    * **All Open Buffers vs Current Buffer Scope:** Freely toggle between highlighting all open buffers or isolating matches to the current active buffer (`<leader>hb`, `<leader>hB`, or `b` / `B` in HUD).
    * **Presets Suite:** Instant activation for Log Analysis (`ERROR`, `WARN`, `INFO`, UUIDs, IPs), HTTP/REST APIs, SQL queries, JSON, and DevOps statuses (`<leader>hp`).
    * **Floating HUD Dashboard:** Visual manager with live occurrence counters, toggle switches, buffer scope modifiers, regex additions, and slot purges (`<leader>hm`).
    * **Code Bookmarks & Tag Categorization:** Highlight lines as bookmarks with automatic tag detection (`TODO:`, `FIXME:`, `WARN:`, `NOTE:`, `HACK:`) providing custom theme colors, gutter icons (`🔥`, `📌`, `⚠️`, `📝`, `⚡`, `🔖`), tinted line backgrounds, and badges (`<leader>hk`, `<leader>hK`).
    * **Interactive Bookmarks HUD, Bottom Pane & Tag Filtering:** Dedicated Bookmarks tab in HUD (`<leader>hm`, `t` to filter tags, `A` for all), fuzzy search with preview (`<leader>hl`, `<C-t>` to switch tags), bottom quickfix pane (`<leader>hL`, `t` to filter), and interactive tag filter selector (`<leader>ht`).
    * **Repo-Local Persistence & Auto-Persist:** Automatically saves active patterns and bookmarks to `.smart-highlighter.json` in the git repository root with relative paths, supporting seamless switching between multiple repos and worktrees.
  * **Commands:** `:SmartHighlightToggle`, `:SmartHighlightBuffer`, `:SmartHighlightGlobal`, `:SmartHighlightBufferScope`, `:SmartHighlightRegex`, `:SmartHighlightClear`, `:SmartHighlightHUD`, `:SmartHighlightPreset`, `:SmartHighlightScope`, `:SmartHighlightQuickfix`, `:SmartHighlightSearch`, `:SmartHighlightSave`, `:SmartHighlightLoad`, `:SmartHighlightExport`, `:SmartHighlightImport`, `:SmartHighlightAutoPersist`, `:SmartBookmarkToggle`, `:SmartBookmarkQuick`, `:SmartBookmarkNext`, `:SmartBookmarkPrev`, `:SmartBookmarkSearch`, `:SmartBookmarkBottom`, `:SmartBookmarkFilter`, `:SmartBookmarkExport`, `:SmartBookmarkImport`, `:SmartBookmarkClear`, `:SmartBookmarkHUD`
  * **Keymaps:**
    * `<leader>hh`: Toggle highlight on word under cursor or visual selection (default scope)
    * `<leader>hb`: Toggle highlight strictly for **CURRENT buffer only**
    * `<leader>hB`: Toggle default buffer scope mode (**All Buffers** ⟷ **Current Buffer Only**)
    * `<leader>hH`: Prompt for custom regex pattern to highlight
    * `<leader>hm`: Open interactive Floating HUD Manager
    * `<leader>hs`: Toggle Treesitter scope-bounded highlight
    * `<leader>hp`: Select & load preset (Logs, HTTP, SQL, JSON, DevOps)
    * `<leader>hq`: Export all active matches to Quickfix list (All Buffers)
    * `<leader>hf`: Fuzzy search matches across **All Open Buffers** via Telescope / Snacks (`<C-b>` to toggle)
    * `<leader>hF`: Search matches in **Current Buffer Only** via Telescope / Snacks
    * `<leader>hc`: Clear all highlights
    * `]h` / `[h`: Jump to next / previous match of current slot
    * `]H` / `[H`: Jump to next / previous match across ALL active slots
    * `<leader>hk`: Toggle bookmark on line (prompts for note, fallback to highlight)
    * `<leader>hK`: Quick toggle bookmark on line without note prompt
    * `<leader>hl`: Fuzzy search & list all bookmarks via Telescope / Snacks
    * `<leader>hL`: Open bookmarks in dedicated bottom list pane
    * `<leader>ht`: Filter bookmarks by tag (`TODO`, `FIXME`, `WARN`, etc.)
    * `<leader>hP`: Toggle auto-persist mode
    * `<leader>he` / `<leader>hE`: Export / import highlights & bookmarks to/from repo file
    * `<leader>hS` / `<leader>hR`: Quick save / reload session to/from disk
    * `<M-b>` / `<M-B>`: Option/Alt key shortcuts to toggle / quick bookmark
    * `<M-h>`: Option/Alt key shortcut to toggle highlight
    * `<M-m>`: Option/Alt key shortcut to open HUD manager
    * `]k` / `[k`: Jump to next / previous bookmark

* **`super-buffer.nvim`** (Repo: `pradhyu/super-buffer.nvim`, Local: `~/git/super-buffer.nvim`, Lua module: `buffer_buddy`):
  * Comprehensive buffer companion: Intelligent hygiene sweeper, text transformation toolkit, buffer pinning, floating scratchpads, in-memory snapshots, disk diffing, and buffer inspection.
  * **Key Features:**
    * **Intelligent Hygiene Sweepers:** Closes unmodified, hidden, dead, or other buffers while strictly protecting pinned buffers (`<leader>bC`, `<leader>bh`, `<leader>bo`).
    * **Buffer Pinning:** Lock crucial files so automated cleaners and mass closures never close them (`<leader>bp`).
    * **Transformation Toolkit:** Format/minify JSON, Base64 encode/decode, URL encode/decode, deduplicate lines, sort lines, strip trailing whitespace, and align Markdown tables (`<leader>bj`, `<leader>bt`).
    * **In-Memory Undo Snapshots:** Create named checkpoints for any buffer before risky refactoring and revert instantly (`<leader>bS`, `<leader>bR`).
    * **Live Diff Utilities:** Compare unsaved buffer changes against the saved file on disk, or diff against the system clipboard (`<leader>bd`, `<leader>bD`).
    * **Multi-Language Scratchpads:** Floating or split scratchpads in Markdown, Lua, SQL, JSON, Python, or Bash (`<leader>bs`).
    * **Buffer Inspector HUD:** Live dashboard displaying lines, words, LLM token estimations, encoding, fileformat, and one-touch action triggers (`<leader>bb`).
  * **Commands:** `:BufferBuddy`, `:BufferPin`, `:BufferUnpin`, `:BufferTogglePin`, `:BufferSweep`, `:BufferDiffDisk`, `:BufferDiffClipboard`, `:BufferScratch`, `:BufferSnapshot`, `:BufferRestore`, `:BufferTransform`, `:BufferJSON`
  * **Keymaps:**
    * `<leader>bj` / `<leader>Bj`: Format / Prettify JSON buffer or selection
    * `<leader>bt` / `<leader>Bt`: Trim trailing whitespace
    * `<leader>bs` / `<leader>Bs`: Open interactive Scratchpad selector
    * `<leader>bS` / `<leader>BS`: Create named in-memory Snapshot checkpoint
    * `<leader>bR` / `<leader>BR`: Revert buffer to a Snapshot checkpoint
    * `<leader>bc` / `<leader>Bc`: Close current buffer safely (preserving window layout)
    * `<leader>bC` / `<leader>BC`: Sweep all unmodified buffers
    * `<leader>bh` / `<leader>Bh`: Sweep all hidden buffers
    * `<leader>B` / `<leader>BB`: Open interactive Buffer Buddy Dashboard & Inspector
    * `<leader>Bp`: Toggle Pin on current buffer
    * `<leader>Bd`: Diff buffer vs saved disk file
    * `<leader>BD`: Diff buffer vs system clipboard
    * `<leader>Bo`: Sweep all other buffers

* **`super-keychord.nvim`** (Repo: `pradhyu/super-keychord.nvim`, Local: `~/git/super-keychord.nvim`, Lua modules: `super_keychord` + backwards-compatible `cmd_cockpit` shim):
  * Unified keychord discovery picker, command frequency cockpit, global keybinding matrix inspector, and interactive runtime remapper (merges `super-keychord` and `cmd-cockpit` under one single `vim.on_key` listener).
  * **Key Features:**
    * **Keychord Finder & Direct Execution:** Search all keymaps by description or partial chord via Snacks, Telescope, or `vim.ui.select`, with `<leader>` normalization and frecency top-ranking (`<leader>k?`, `<leader>sk`, `<leader>kn`, `<leader>kv`, `<leader>kb`).
    * **Command Tracker & Frecency Engine:** Tracks executed Ex commands and shortcuts with usage counts, timestamps, and Frecency ranking (`<leader>kf`).
    * **Global Keymap Matrix:** Inspects and searches all active keymaps across Normal, Visual, Insert, Terminal, and Commandline modes with collision detection (`<leader>km`).
    * **Runtime Remapper & Overrides:** Interactive remapping dialogue with instant validation and collision warnings (`<leader>kr`).
    * **Lua Overrides Export:** Cleanly exports all custom overrides to `~/.config/nvim/lua/config/keymap_overrides.lua` (`<leader>ke`).
    * **Interactive Cockpit HUD:** 3-tab dashboard with 1-9 instant execution keys and mode cycling (`<leader>kk`, `<leader>kc`, `<leader>C`).
  * **Commands:** `:SuperKeychord`, `:SuperKeychordNormal`, `:SuperKeychordBuffer`, `:CmdCockpit`, `:CmdFrequent`, `:CmdKeymaps`, `:CmdRemap`, `:CmdResetOverrides`, `:CmdExportOverrides`, `:CmdStats`
  * **Keymaps:**
    * `<leader>k?` / `<leader>sk`: Search all keychords
    * `<leader>kn` / `<leader>kv` / `<leader>kb`: Search normal / visual / buffer-local keychords
    * `<leader>kk` / `<leader>kc` / `<leader>C`: Open Command Cockpit Hub
    * `<leader>kf`: Open Frequent Commands launcher
    * `<leader>km`: Open Keymap Browser Matrix
    * `<leader>kr`: Open Interactive Remapper
    * `<leader>ks`: View Command Usage Analytics
    * `<leader>ke`: Export Overrides to Lua File

* **`super-harness.nvim`** (Repo: `pkshrestha/super-harness.nvim`, Local: `~/git/super-harness.nvim`):
  * Universal, agent-agnostic CLI AI harness orchestrator supporting 13+ built-in agents (`antigravity`/`agy`, `claude`, `aider`, `goose`, `codex`, `gemini`, `opencode`, `amp`, `copilot`, `kiro`, `cursor`, `cline`, `pi`) plus any custom CLI.
  * **Key Features:**
    * **Universal Adapter Engine:** Per-agent file references (`@path:L10-L20` vs `/add path`), native `--resume`/`--continue`/`--model`, bracketed paste, TUI-safe `submit_delay_ms`, and live output `status_detector` (`idle`, `thinking`, `executing`, `awaiting_input`, `errored`).
    * **Pluggable Backends & Layouts:** Neovim PTY (`nvim_term`), detached `tmux`, and `zellij` backends across `drawer`, `bottom`, `float`, `tab`, `background`, and `detached` layouts, plus Arena Broadcast Mode (`<leader>ab`) and smart modal escape (`<Esc><Esc>` / `<M-Esc>`).
    * **Context Pipeline & Context Tray:** Collect/stage files, visual selections, Treesitter AST scopes, LSP diagnostics, git diffs, open buffers, and quickfix lists with token estimates.
    * **Floating Markdown Prompt Composer:** Multi-line Vim prompt editor with live `@`-token expansion (`@file`, `@sel`, `@scope`, `@diag`, `@diff`, `@tray`), `<C-t>` token picker, and `<C-p>` template library (`<leader>ap`).
    * **Active Buffer Sync Shield:** Pre-prompt `:update` flush, `uv.fs_event` libuv file watcher, cursor/fold-preserving `:checktime` hot-reload, and side-by-side conflict diff guard.
    * **Native Review & Diff Engine:** Side-by-side baseline diffsplit (`a`/`r`/`e`/`A`/`R`), quickfix change-list (`]f`/`[f`), and PR-style inline review comments (`<leader>ac` → `<leader>aC`).
    * **Bidirectional RPC & Hot-Reload:** Injects `$NVIM` / `$SUPER_HARNESS_CONTEXT_FILE`, exposes `_G.SuperHarnessBridge`, 3-tab Control Center HUD (`<leader>ah`), Lualine statusline, and `:SuperHarnessReload`.
  * **Commands:** `:SuperHarness [toggle|open|resume|send|send-context|compose|prompt|history|broadcast|tray|review|quickfix|comment|dispatch-comments|sessions|pick|hud|slash|zoom|kill|status|reload]`, `:SuperHarnessReload`
  * **Keymaps:** `<leader>aa` (toggle), `<leader>aA` (toggle float), `<leader>an` (new named session), `<leader>aS` (switch session), `<leader>ah` (HUD), `<leader>ap` (composer), `<leader>as` (send selection/scope), `<leader>af` (send file), `<leader>ad` (diagnostics), `<leader>aD` (git diff), `<leader>at`/`<leader>aT` (context tray), `<leader>al` (prompt library), `<leader>aH` (history), `<leader>ab` (broadcast), `<leader>ar` (review), `<leader>ac`/`<leader>aC` (inline comments), `<leader>a/` (slash commands), `<leader>aR` (resume), `<leader>az` (zoom), `<leader>ax` (kill), `]f`/`[f` (changed files)

* **`super-json.nvim`** (Repo: `pradhyu/super-json.nvim`, Local: `~/git/super-json.nvim`, Lua module: `super_json`):
  * All-in-one JSON workbench and Markdown-to-JSON engine combining interactive Tree Explorer, live `jq` Query Playground, JSONPath breadcrumb, pure-Lua JSON Schema validation, semantic normalized diff, and live Markdown-table-to-JSON conversion.
  * **Key Features:**
    * **Interactive JSON Tree Explorer:** Collapsible sidebar or floating tree with type highlighting, array/object counts, live filtering (`/`), jump-to-source (`o`/`g`), and path yanking (`y`/`Y`).
    * **Live `jq` Query Playground:** 2-pane floating prompt and live debounced preview powered by `jq` (with pure-Lua path fallback), yank (`<C-y>`), split (`<C-s>`), replace (`<C-r>`), and history (`<C-p>`/`<C-n>`).
    * **Live JSONPath Breadcrumb & Yanking:** `changedtick`-cached recursive-descent AST parser displaying `$.path.under[0].cursor` in the winbar.
    * **Markdown → JSON & Live Preview:** Converts Markdown tables + YAML frontmatter defaults/schema (`camelCase` heading names, dot-notation nesting, `[]` array columns, type inference, and ```` ```test ```` blocks) into a live side-by-side JSON split with inline schema validation diagnostics.
    * **JSON Schema Validator & Semantic Diff:** Validates against local `$schema` or prompted schema files with line-accurate Neovim diagnostics, plus normalized key-sorted diffs against disk or clipboard.
  * **Commands:** `:SuperJson [hub|tree|jq|md|md_live|format|minify|sort|validate|schema|path|jq_path|diff|diff_clipboard|escape|unescape|inspect|breadcrumb|reload]`, `:SuperJsonReload`
  * **Keymaps:** `<leader>jh` (hub), `<leader>jt` (tree), `<leader>jq` (jq playground), `<leader>jm` (Markdown → JSON), `<leader>jM` (live Markdown → JSON preview), `<leader>jf` (format), `<leader>jF` (minify), `<leader>js` (sort keys), `<leader>jv`/`<leader>jV` (validate/schema), `<leader>jy`/`<leader>jY` (yank JSONPath / jq path), `<leader>jd`/`<leader>jD` (semantic diff disk/clipboard), `<leader>je`/`<leader>jE` (escape/unescape), `<leader>ji` (inspector HUD), `<leader>jb` (breadcrumb)

---

## 3. Core Keymaps & Custom Logic (`lua/config/keymaps.lua`)

### A. Smart `gf` & Link/File Resolver
Replaces standard `gf`, `<CR>` (in markdown/terminal), and `<C-LeftMouse>` with an intelligent multi-strategy resolver:
1. **Markdown Links:** Automatically extracts target from `[title](path_or_url)`.
2. **`file://` URIs & Line Ranges:** Strips `file://` and parses `#L17-L80`, `#L17-80`, `:17-100`, `:15:3`, `(15)`.
3. **Fuzzy & Hierarchical Search:**
   * Checks current working directory (`cwd`).
   * Searches parent folders up to `$HOME` (`vim.fs.find(..., { upward = true })`).
   * Checks `~/.config/nvim/` and `~/.config/nvim/lua/`.
   * Searches by basename across project root.
4. **Web URLs:** Opens `https?://` URLs via `vim.ui.open` (`gx`).
5. **Terminal Window Preservation:** When invoked from inside a terminal or sidekick split, switches focus to the main editor window before opening the target file.

### B. Additional Keybindings
* `<Esc><Esc>` in Terminal mode (`t`): Exits terminal mode to normal mode (replaces `<C-\><C-n>`).
* `<Esc><Esc><Esc>` in Terminal mode (`t`) / Normal mode (`n`): Quick-closes/hides the active terminal window (just like `q`).
* `<leader>*` in Normal mode: Ripgrep word under cursor across project using Telescope.
* `grepprg`: Set to `rg --vimgrep --smart-case`.

> [!NOTE]
> For the complete keymap matrix and portable snippets across plugins and external Neovim installs, see [`key-mapping.md`](file:///home/pkshrestha/git/neovim-config-spec/key-mapping.md).

---

## 4. Instructions for LLM Agent Configuring a New Machine

When asked to setup Neovim on another machine using this spec:
1. Ensure Neovim `>= 0.10` and `git` are installed.
2. If `~/.config/nvim` does not exist, clone the standard LazyVim starter.
3. Write `~/.config/nvim/lua/plugins/projects.lua` with the project picker and branch session persistence.
4. Write `~/.config/nvim/lua/plugins/colorschemes.lua` with the theme list and `themery.nvim`.
5. Write `~/.config/nvim/lua/plugins/antigravity.lua` with `sidekick.nvim` and `snacks.nvim` configs.
6. Write `~/.config/nvim/lua/config/keymaps.lua` containing the smart `gf` resolver and navigation keymaps.
 . Launch Neovim in headless mode or execute `nvim --headless "+Lazk! sync" +qa` to pull all plugins automatically.
