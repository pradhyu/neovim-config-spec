# Neovim Configuration Specification (`neovim-config-spec`)

A lightweight, declarative specification repository designed for AI-assisted pair programming and portable Neovim environment orchestration.

---

## 🎯 Purpose & Intent

Instead of maintaining a complex, machine-specific `~/.config/nvim` repository with hardcoded paths and symlinks across different devices, this repository takes a **spec-first approach**:

1. **Declarative Specification (`LAZY-SPEC.md`)**:
   * Documents all installed plugins, theme suites, custom utilities, and critical keymaps in a structured, portable format.
2. **AI-Driven Machine Provisioning**:
   * Enables an AI coding assistant (such as **Antigravity**, **Claude**, or **ChatGPT**) to read the specification and immediately configure or reconstruct a full LazyVim setup on any target machine with a single instruction.
3. **Advanced Terminal & AI Agent Workflow**:
   * Defines customized enhancements for in-editor terminals, including smart file/URI resolution (`gf`), seamless split navigation, and live theme previewing.

---

## 📂 Repository Contents

* **[`LAZY-SPEC.md`](file:///home/pkshrestha/git/neovim-config-spec/LAZY-SPEC.md)**: The core declarative specification of all plugins, options, keymaps, and AI agent integration.
* **[`key-mapping.md`](file:///home/pkshrestha/git/neovim-config-spec/key-mapping.md)**: Comprehensive keymapping reference and portable snippets (terminal escape, window navigation, and spec plugin bindings).
* **[`super-perf.nvim/SPEC.md`](file:///home/pkshrestha/git/super-perf.nvim/SPEC.md)** (`pradhyu/super-perf.nvim`, `~/git/super-perf.nvim`): Architecture and functional specification for `perf_lens`, the performance profiler, jitter lens, and optimization advisor.
* **[`super-terminal.nvim/PLAN.md`](file:///home/pkshrestha/git/super-terminal.nvim/PLAN.md)** (`pradhyu/super-terminal.nvim`, `~/git/super-terminal.nvim`): Architecture plan and implementation for `terminal_enhancement` — multi-direction terminals, dedicated tool runners, Tmux hub, and smart link navigation.
* **[`super-highlighter.nvim/SPEC.md`](file:///home/pkshrestha/git/super-highlighter.nvim/SPEC.md)** (`pradhyu/super-highlighter.nvim`, `~/git/super-highlighter.nvim`): High-performance 16-slot multi-keyword, pattern, regex, and Treesitter scope-aware visual highlighter (`smart_highlighter`) with git-branch bookmarks.
* **[`super-buffer.nvim/SPEC.md`](file:///home/pkshrestha/git/super-buffer.nvim/SPEC.md)** (`pradhyu/super-buffer.nvim`, `~/git/super-buffer.nvim`): Comprehensive buffer companion (`buffer_buddy`) for tab workspaces, hygiene sweeps, breadcrumbs, text transformations, pinning, scratchpads, and snapshots.
* **[`super-keychord.nvim/SPEC.md`](file:///home/pkshrestha/git/super-keychord.nvim/SPEC.md)** (`pradhyu/super-keychord.nvim`, `~/git/super-keychord.nvim`): Unified keychord discovery picker, command frequency cockpit, global keymap explorer, and interactive runtime remapper (merged `super-keychord` + `cmd-cockpit`).
* **[`super-harness.nvim/SPEC.md`](file:///home/pkshrestha/git/super-harness.nvim/SPEC.md)** (`~/git/super-harness.nvim`): Universal, agent-agnostic CLI AI harness orchestrator supporting Antigravity, Claude Code, Aider, Goose, Codex, Gemini CLI, OpenCode, and custom CLIs.
* **[`super-json.nvim/README.md`](https://github.com/pradhyu/super-json.nvim)** (`pradhyu/super-json.nvim`, `~/git/super-json.nvim`): All-in-one JSON workbench (`super_json`) with interactive Tree Explorer, live `jq` Query Playground, JSONPath breadcrumb, pure-Lua JSON Schema validation, semantic diff, and live Markdown-table-to-JSON preview.

### Highlight: `super-json.nvim`

![super-json.nvim JSON Tree Explorer and live JSONPath breadcrumb](images/super-json.png)

---

## 🚀 How to Reconstruct Neovim on a New Machine

On any new workstation with Neovim installed, provide `LAZY-SPEC.md` to your AI assistant with the following prompt:

```text
Please read LAZY-SPEC.md and configure my Neovim setup in ~/.config/nvim according to the specification.
```

The agent will automatically create the required Lua config files and sync all plugins via Lazy.
