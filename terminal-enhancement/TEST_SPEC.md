# `terminal-enhancement.nvim` — Live Test Spec & Playground

Put your cursor on any block below and try the shortcuts, or watch the harness run through them in your live Neovim.

---

## 1. Per-Terminal Performance Switches (Send Is Always On)

Use **Lite Mode** on noisy log terminals while keeping full features on your other terminals.

| Action                              | Shortcut     | Command                       |
| :---------------------------------- | :----------- | :---------------------------- |
| Toggle Lite mode (current terminal) | `<leader>tL` | `:TermLite`                   |
| Pick individual features to toggle  | `<leader>tF` | `:TermFeature`                |
| Toggle one feature directly         | —            | `:TermFeature status_bar off` |

Available features: `status_bar`, `track_duration`, `capture_output`, `clipboard`, `flash`.

### Example `setup()` config
```lua
require("terminal_enhancement").setup({
  features = {
    status_bar = true,
    track_duration = true,
    capture_output = true,
    clipboard = true,
    flash = true,
  },
  per_terminal = {
    logs = { lite = true },                                -- send-only for heavy log output
    server = { status_bar = false, track_duration = false },
  },
  send_join_mode = "continuation", -- "single" | "continuation" | "backslash" | "backtick" | "and"
})
```

---

## 2. Automatic Target Tracking

Switching terminals via `<leader>tc` / `<leader>tl` / `:TermPicker` / `:TermToggle` or entering any `:terminal` buffer automatically updates the send target. The next `<leader>ts`, `<leader>tS`, or `<leader>tj*` goes to whichever terminal you last switched to.

---

## 3. Send Lines Combined Into One, or Multiline with `\` / `` ` ``

| Mode                                              | Shortcut (`n` / `v`)             | Command                       |
| :------------------------------------------------ | :------------------------------- | :---------------------------- |
| Combine into **one line**                         | `<leader>tj1`                    | `:'<,'>TermSendJoined single` |
| Multiline with **`\`** (Bash/Zsh) | `<leader>tj\` | `:'<,'>TermSendJoined backslash` |                               |
| Multiline with **`` ` ``** (PowerShell)           |                                  |                               |
| Chain with **`&&`**                               | `<leader>tj&`                    | `:'<,'>TermSendJoined and`    |

### Try it: Multi-line command (select lines or press in Normal mode inside block)
```bash
echo "Hello from"
  "terminal-enhancement"
  "single-line or backslash!"
```

### Try it: Chained commands (`<leader>tj&`)
```bash
echo "Step 1: starting"
echo "Step 2: middle"
echo "Step 3: done"
```

### Try it: Heavy log stress test (toggle `<leader>tL` on this terminal)
```bash
python3 -c "import time
for i in range(5000):
  print(f'[INFO] app.log line={i} status=ok payload=0123456789')
  if i % 200 == 0: time.sleep(0.01)"
```

---

## 4. In-Buffer Command Split & Join (`super-markdown.nvim`)

```bash
curl \
  -X POST \
  -H "Content-Type: application/json" \
  -d '{"ok": true}' \
  https://example.com/api
```

```powershell
Invoke-RestMethod `
  -Method Post `
  -Uri "https://example.com/api" `
  -Headers @{Authorization="Bearer token"}
```
