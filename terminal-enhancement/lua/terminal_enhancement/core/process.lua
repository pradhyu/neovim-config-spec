local uv = vim.uv or vim.loop
local config = require("terminal_enhancement.config")
local is_windows = (vim.fn.has("win32") == 1 or vim.fn.has("win64") == 1)

local M = {}

-- In-memory TTL caches to eliminate system command lag (especially on macOS/BSD)
local CACHE_TTL_MS = 1500
local proc_info_cache = {}
local proc_tree_cache = {}
local cwd_cache = {}
local shell_type_cache = {}
local ports_cache = { timestamp = 0, data = {} }

local function maybe_prune_cache(tbl, max_entries)
  local n = 0
  for _ in pairs(tbl) do
    n = n + 1
    if n > max_entries then
      for k in pairs(tbl) do
        tbl[k] = nil
      end
      return
    end
  end
end

local function get_now_ms()
  return (uv.hrtime() / 1e6)
end

-- Standard POSIX Signal map
M.SIGNALS = {
  SIGHUP = 1,
  SIGINT = 2,
  SIGQUIT = 3,
  SIGKILL = 9,
  SIGUSR1 = 10,
  SIGUSR2 = 12,
  SIGTERM = 15,
  SIGSTOP = 19,
  SIGCONT = 18,
}

---Normalize signal representation into integer
---@param sig? string|integer
---@return integer
function M.normalize_signal(sig)
  if type(sig) == "number" then
    return sig
  end
  if not sig or sig == "" then
    return 15 -- SIGTERM default
  end

  local s = tostring(sig):upper():gsub("^SIG", "")
  local full = "SIG" .. s
  if M.SIGNALS[full] then
    return M.SIGNALS[full]
  end

  local num = tonumber(sig)
  if num then
    return num
  end

  return 15
end

---Safely read entire contents of a file
---@param path string
---@return string?
local function read_file(path)
  local f = io.open(path, "r")
  if not f then
    return nil
  end
  local content = f:read("*a")
  f:close()
  return content
end

---Check if a process is still alive
---@param pid integer
---@return boolean
function M.is_alive(pid)
  if not pid or pid <= 0 then
    return false
  end
  -- Signal 0 checks for existence without sending any actual signal
  local res, err = uv.kill(pid, 0)
  return res == 0 or err == "EPERM"
end

---Safely resolve terminal channel/job ID from table or buffer number
---@param inst_or_buf? table|integer
---@return integer?
local function resolve_channel(inst_or_buf)
  if type(inst_or_buf) == "table" then
    if inst_or_buf.job_id and inst_or_buf.job_id > 0 then
      return inst_or_buf.job_id
    end
    if inst_or_buf.buf and vim.api.nvim_buf_is_valid(inst_or_buf.buf) then
      local c = vim.bo[inst_or_buf.buf].channel
      if c and c > 0 then return c end
      local b_chan = vim.b[inst_or_buf.buf].terminal_job_id
      if b_chan and b_chan > 0 then return b_chan end
    end
  elseif type(inst_or_buf) == "number" and vim.api.nvim_buf_is_valid(inst_or_buf) then
    local c = vim.bo[inst_or_buf].channel
    if c and c > 0 then return c end
    local b_chan = vim.b[inst_or_buf].terminal_job_id
    if b_chan and b_chan > 0 then return b_chan end
  end
  return nil
end

---Detect shell type for a terminal instance, buffer, or command
---@param inst_or_buf? table|integer|string
---@return "powershell"|"bash"|"zsh"|"fish"
function M.detect_shell_type(inst_or_buf)
  -- 1. Check user preference override if configured
  local custom_pref = config.options and config.options.shell_continuation
  if custom_pref == "powershell" or custom_pref == "pwsh" then
    return "powershell"
  end

  local target_pid = nil
  local cmd_hint = nil

  if type(inst_or_buf) == "table" then
    cmd_hint = inst_or_buf.cmd
    local chan = resolve_channel(inst_or_buf)
    if chan then
      local ok_pid, pid = pcall(vim.fn.jobpid, chan)
      if ok_pid and pid and pid > 0 then target_pid = pid end
    end
  elseif type(inst_or_buf) == "number" and vim.api.nvim_buf_is_valid(inst_or_buf) then
    local chan = resolve_channel(inst_or_buf)
    if chan then
      local ok_pid, pid = pcall(vim.fn.jobpid, chan)
      if ok_pid and pid and pid > 0 then target_pid = pid end
    end
  elseif type(inst_or_buf) == "string" then
    cmd_hint = inst_or_buf
  end

  -- 2. Inspect running root process /proc/<pid>/comm or cmdline if pid is available (cached per PID)
  if target_pid and target_pid > 0 then
    if shell_type_cache[target_pid] then
      return shell_type_cache[target_pid]
    end
    local comm = read_file(string.format("/proc/%d/comm", target_pid))
    if comm then
      comm = vim.trim(comm):lower()
      local found = nil
      if comm:match("pwsh") or comm:match("powershell") then
        found = "powershell"
      elseif comm:match("zsh") then
        found = "zsh"
      elseif comm:match("fish") then
        found = "fish"
      elseif comm:match("bash") or comm:match("sh") then
        found = "bash"
      end
      if found then
        maybe_prune_cache(shell_type_cache, 128)
        shell_type_cache[target_pid] = found
        return found
      end
    end

    local cmdline = read_file(string.format("/proc/%d/cmdline", target_pid))
    if cmdline then
      cmdline = cmdline:lower()
      if cmdline:match("pwsh") or cmdline:match("powershell") then
        return "powershell"
      elseif cmdline:match("zsh") then
        return "zsh"
      elseif cmdline:match("fish") then
        return "fish"
      elseif cmdline:match("bash") then
        return "bash"
      end
    end
  end

  -- 3. Check cmdline hint
  cmd_hint = (cmd_hint or vim.o.shell or ""):lower()
  if cmd_hint:match("pwsh") or cmd_hint:match("powershell") then
    return "powershell"
  elseif cmd_hint:match("zsh") then
    return "zsh"
  elseif cmd_hint:match("fish") then
    return "fish"
  end

  return "bash"
end

---Get root shell PID for a terminal instance or buffer
---@param inst_or_buf? table|integer
---@return integer?
function M.get_terminal_pid(inst_or_buf)
  local chan = resolve_channel(inst_or_buf)
  if chan and chan > 0 then
    local ok_pid, pid = pcall(vim.fn.jobpid, chan)
    if ok_pid and pid and pid > 0 then
      return pid
    end
  end
  return nil
end

---Get direct child PIDs of a given process
---@param pid integer
---@return integer[]
function M.get_direct_children(pid)
  if not pid or pid <= 0 or is_windows then
    return {}
  end

  local children = {}
  local seen = {}

  -- 1. Check all thread tasks in /proc/<pid>/task/*/children (handles multi-threaded CLR/JVM/Rust runtimes)
  local task_dir = string.format("/proc/%d/task", pid)
  local handle = uv.fs_scandir(task_dir)
  if handle then
    while true do
      local name, _ = uv.fs_scandir_next(handle)
      if not name then break end
      local content = read_file(string.format("/proc/%d/task/%s/children", pid, name))
      if content and content ~= "" then
        for c in content:gmatch("%d+") do
          local c_num = tonumber(c)
          if c_num and not seen[c_num] then
            seen[c_num] = true
            table.insert(children, c_num)
          end
        end
      end
    end
  end

  -- 2. Fallback to pgrep -P <pid> ONLY when /proc is unavailable (macOS/BSD).
  -- Never run on Windows (avoids slow blocking MSYS2/Cygwin subprocess stalls).
  if #children == 0 and not handle and not is_windows and vim.fn.executable("pgrep") == 1 then
    local ok, pgrep_out = pcall(vim.fn.system, { "pgrep", "-P", tostring(pid) })
    if ok and vim.v.shell_error == 0 and pgrep_out and pgrep_out ~= "" then
      for line in pgrep_out:gmatch("%d+") do
        local c_num = tonumber(line)
        if c_num and not seen[c_num] then
          seen[c_num] = true
          table.insert(children, c_num)
        end
      end
    end
  end

  return children
end

---Get detailed process information
---@param pid integer
---@return { pid: integer, ppid: integer, comm: string, cmdline: string }?
function M.get_process_info(pid)
  if not pid or pid <= 0 or not M.is_alive(pid) then
    return nil
  end

  local now = get_now_ms()
  local cached = proc_info_cache[pid]
  if cached and (now - cached.time) < CACHE_TTL_MS then
    return cached.info
  end

  local comm = read_file(string.format("/proc/%d/comm", pid))
  comm = comm and vim.trim(comm) or nil

  local cmdline_raw = read_file(string.format("/proc/%d/cmdline", pid))
  local cmdline = ""
  if cmdline_raw then
    cmdline = cmdline_raw:gsub("%z", " "):gsub("%s+$", "")
  end

  local ppid = 0
  local stat = read_file(string.format("/proc/%d/stat", pid))
  if stat then
    local ppid_str = stat:match("%d+%s+%([^%)]+%)%s+%a%s+(%d+)")
    if ppid_str then
      ppid = tonumber(ppid_str) or 0
    end
  end

  -- macOS / BSD fallback when /proc doesn't exist (never run blocking `ps` on Windows)
  if not is_windows and (not comm or comm == "" or ppid == 0) and vim.fn.executable("ps") == 1 then
    local ok, ps_out = pcall(vim.fn.system, { "ps", "-p", tostring(pid), "-o", "ppid=,comm=,args=" })
    if ok and vim.v.shell_error == 0 and ps_out and ps_out ~= "" then
      local ppid_str, comm_str, args_str = ps_out:match("^%s*(%d+)%s+([^%s]+)%s+(.*)$")
      if ppid_str then
        ppid = tonumber(ppid_str) or ppid
        comm = comm or vim.fn.fnamemodify(comm_str, ":t")
        if cmdline == "" and args_str then
          cmdline = vim.trim(args_str)
        end
      end
    end
  end

  comm = comm or "unknown"
  if cmdline == "" then
    cmdline = comm
  end

  local info = {
    pid = pid,
    ppid = ppid,
    comm = comm,
    cmdline = cmdline,
  }

  proc_info_cache[pid] = { time = now, info = info }
  return info
end

---Recursively traverse and return the entire process tree starting from root_pid
---@param root_pid integer
---@return table[] list of process info tables { pid, ppid, comm, cmdline }
function M.get_process_tree(root_pid)
  if not root_pid or root_pid <= 0 then
    return {}
  end

  local now = get_now_ms()
  local cached = proc_tree_cache[root_pid]
  if cached and (now - cached.time) < CACHE_TTL_MS then
    return cached.tree
  end

  local tree = {}
  local queue = { root_pid }
  local seen = {}

  while #queue > 0 do
    local curr = table.remove(queue, 1)
    if not seen[curr] then
      seen[curr] = true
      local info = M.get_process_info(curr)
      if info then
        table.insert(tree, info)
      end
      local children = M.get_direct_children(curr)
      for _, child in ipairs(children) do
        if not seen[child] then
          table.insert(queue, child)
        end
      end
    end
  end

  proc_tree_cache[root_pid] = { time = now, tree = tree }
  return tree
end

---Get the active foreground child process of a terminal (non-shell command currently executing)
---@param inst_or_buf? table|integer
---@return { pid: integer, comm: string, cmdline: string }?
function M.get_foreground_process(inst_or_buf)
  local root_pid = M.get_terminal_pid(inst_or_buf)
  if not root_pid then
    return nil
  end

  local tree = M.get_process_tree(root_pid)
  if #tree <= 1 then
    return nil -- Only shell itself is running
  end

  -- Return the deepest descendant that is not a shell
  for i = #tree, 2, -1 do
    local proc = tree[i]
    local comm = proc.comm:lower()
    if not comm:match("bash") and not comm:match("zsh") and not comm:match("pwsh") and not comm:match("fish") and not comm:match("sh") then
      return proc
    end
  end

  return tree[#tree]
end

---Get the current working directory of a terminal process
---@param inst_or_buf? table|integer
---@return string?
function M.get_terminal_cwd(inst_or_buf)
  if is_windows then
    return nil
  end
  local pid = M.get_terminal_pid(inst_or_buf)
  if not pid or pid <= 0 then
    return nil
  end

  local now = get_now_ms()
  local cached = cwd_cache[pid]
  if cached and (now - cached.time) < CACHE_TTL_MS then
    return cached.cwd
  end

  local ok, cwd = pcall(uv.fs_readlink, string.format("/proc/%d/cwd", pid))
  if ok and cwd and cwd ~= "" then
    cwd_cache[pid] = { time = now, cwd = cwd }
    return cwd
  end

  -- macOS fallback via lsof (cached to prevent UI freezes)
  if vim.fn.executable("lsof") == 1 then
    local ok_lsof, lsof_out = pcall(vim.fn.system, { "lsof", "-a", "-p", tostring(pid), "-d", "cwd", "-Fn" })
    if ok_lsof and lsof_out and lsof_out ~= "" then
      local dir = lsof_out:match("n(/.+)")
      if dir and dir ~= "" then
        local clean_dir = vim.trim(dir)
        cwd_cache[pid] = { time = now, cwd = clean_dir }
        return clean_dir
      end
    end
  end

  return nil
end

---Get the last command executed or currently running in a terminal
---@param inst_or_buf? table|integer
---@return string? command, string? type ("running"|"history"|"sent")
function M.get_last_command(inst_or_buf)
  -- 1. If a foreground child process is actively executing (e.g. node, python, cargo, htop)
  local fg = M.get_foreground_process(inst_or_buf)
  if fg and fg.cmdline and fg.cmdline ~= "" then
    return fg.cmdline, "running"
  end

  -- 2. If instance has explicitly recorded last_command
  if type(inst_or_buf) == "table" and inst_or_buf.last_command and inst_or_buf.last_command ~= "" then
    return inst_or_buf.last_command, "sent"
  end

  -- 3. Parse terminal buffer lines backwards to find the last prompt command
  local buf = type(inst_or_buf) == "number" and inst_or_buf or (inst_or_buf and inst_or_buf.buf)
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return nil, nil
  end

  local line_count = vim.api.nvim_buf_line_count(buf)
  if line_count <= 0 then
    return nil, nil
  end

  local max_scan = math.min(line_count, 100)
  local lines = vim.api.nvim_buf_get_lines(buf, math.max(0, line_count - max_scan), line_count, false)

  for i = #lines, 1, -1 do
    local raw = lines[i] or ""
    -- Strip ANSI escape codes
    local line = raw:gsub("\27%[[0-9;]*[a-zA-Z]", ""):gsub("^%s+", ""):gsub("%s+$", "")
    if line ~= "" then
      -- Starship / Custom prompt arrows
      if line:find("❯") then
        local cmd = line:match("❯%s*(.+)$")
        if cmd and cmd ~= "" then return cmd, "history" end
      end
      if line:find("➜") then
        local cmd = line:match("➜%s*(.+)$")
        if cmd and cmd ~= "" then return cmd, "history" end
      end

      -- PowerShell prompt: PS ...> command
      local pwsh = line:match("^PS%s+[^>]*>%s*(.+)$")
      if pwsh and pwsh ~= "" then
        return pwsh, "history"
      end

      -- Unix prompt: ending with $, %, #, or >
      local unix = line:match("[%$%%#>]%s+([^%$%%#>].*)$")
      if unix and unix ~= "" then
        return unix, "history"
      end
    end
  end

  return nil, nil
end

---Parse system listening ports and return list of { port: integer, proto: string, pid: integer?, comm: string? }
---@param filter_pids? table<integer, boolean> optional PID lookup set
---@return table[]
function M.get_listening_ports(filter_pids)
  local now = get_now_ms()
  local all_ports = {}

  if ports_cache.timestamp > 0 and (now - ports_cache.timestamp) < (CACHE_TTL_MS * 2) then
    all_ports = ports_cache.data
  else
    local ports = {}
    local seen_keys = {}

    -- 1. Try ss -tulpnH (Linux)
    local ok, ss_out = pcall(vim.fn.system, { "ss", "-tulpnH" })
    if ok and ss_out and ss_out ~= "" then
      for line in ss_out:gmatch("[^\r\n]+") do
        local proto = line:match("^([TU][%a%d]+)") or "tcp"
        proto = proto:lower():match("udp") and "udp" or "tcp"

        local port_str = line:match(":(%d+)%s+")
        local port = tonumber(port_str)

        if port then
          local pids = {}
          for comm, pid_str in line:gmatch('"([^"]+)",pid=(%d+)') do
            local p = tonumber(pid_str)
            if p then
              table.insert(pids, { pid = p, comm = comm })
            end
          end

          if #pids == 0 then
            for pid_str in line:gmatch("pid=(%d+)") do
              local p = tonumber(pid_str)
              if p then
                table.insert(pids, { pid = p, comm = "unknown" })
              end
            end
          end

          if #pids > 0 then
            for _, proc in ipairs(pids) do
              local key = string.format("%s:%d:%d", proto, port, proc.pid)
              if not seen_keys[key] then
                seen_keys[key] = true
                table.insert(ports, {
                  port = port,
                  proto = proto,
                  pid = proc.pid,
                  comm = proc.comm,
                })
              end
            end
          else
            local key = string.format("%s:%d:0", proto, port)
            if not seen_keys[key] then
              seen_keys[key] = true
              table.insert(ports, {
                port = port,
                proto = proto,
                pid = nil,
                comm = nil,
              })
            end
          end
        end
      end
    end

    -- 2. Fallback to lsof -iTCP -sTCP:LISTEN -n -P (macOS & BSD & Linux)
    if #ports == 0 and vim.fn.executable("lsof") == 1 then
      local ok_lsof, lsof_out = pcall(vim.fn.system, { "lsof", "-iTCP", "-sTCP:LISTEN", "-n", "-P" })
      if ok_lsof and lsof_out and lsof_out ~= "" then
        for line in lsof_out:gmatch("[^\r\n]+") do
          local comm, pid_str, port_str = line:match("^([^%s]+)%s+(%d+)%s+.-TCP%s+.-:(%d+)%s+%(")
          if not port_str then
            comm, pid_str, port_str = line:match("^([^%s]+)%s+(%d+)%s+.-TCP%s+.-:(%d+)$")
          end
          local p = tonumber(pid_str)
          local port = tonumber(port_str)
          if port and p then
            local key = string.format("tcp:%d:%d", port, p)
            if not seen_keys[key] then
              seen_keys[key] = true
              table.insert(ports, {
                port = port,
                proto = "tcp",
                pid = p,
                comm = comm,
              })
            end
          end
        end
      end
    end

    ports_cache.timestamp = now
    ports_cache.data = ports
    all_ports = ports
  end

  if not filter_pids then
    return all_ports
  end

  local filtered = {}
  for _, p in ipairs(all_ports) do
    if p.pid and filter_pids[p.pid] then
      table.insert(filtered, p)
    end
  end
  return filtered
end

---Get all listening ports opened by processes in a specific terminal's process tree
---@param inst_or_buf? table|integer
---@return table[]
function M.get_terminal_ports(inst_or_buf)
  local root_pid = M.get_terminal_pid(inst_or_buf)
  if not root_pid then
    return {}
  end

  local tree = M.get_process_tree(root_pid)
  local pid_set = {}
  for _, proc in ipairs(tree) do
    pid_set[proc.pid] = true
  end

  return M.get_listening_ports(pid_set)
end

---Find all processes listening on a given port (TCP or UDP)
---@param port integer
---@param proto? "tcp"|"udp"
---@return table[] list of { pid: integer, comm: string }
function M.find_processes_on_port(port, proto)
  local p_num = tonumber(port)
  if not p_num then
    return {}
  end
  local protocol = proto or "tcp"
  local results = {}
  local seen = {}

  -- 1. Try fuser <port>/tcp or <port>/udp
  local ok, fuser_out = pcall(vim.fn.system, { "fuser", string.format("%d/%s", p_num, protocol) })
  if ok and fuser_out and fuser_out ~= "" then
    for pid_str in fuser_out:gmatch("(%d+)") do
      local p = tonumber(pid_str)
      if p and p ~= p_num and not seen[p] and M.is_alive(p) then
        seen[p] = true
        local info = M.get_process_info(p)
        table.insert(results, {
          pid = p,
          comm = info and info.comm or "process",
        })
      end
    end
  end

  -- 2. Check ss as reinforcement
  if #results == 0 then
    local ss_ports = M.get_listening_ports()
    for _, item in ipairs(ss_ports) do
      if item.port == p_num and item.pid and not seen[item.pid] and M.is_alive(item.pid) then
        seen[item.pid] = true
        table.insert(results, {
          pid = item.pid,
          comm = item.comm or "process",
        })
      end
    end
  end

  return results
end

---Send a signal to a process using native libuv with fallback to system kill
---@param pid integer
---@param signal? string|integer
---@return boolean, string
function M.send_signal(pid, signal)
  if not pid or pid <= 0 then
    return false, "Invalid PID"
  end

  local sig_num = M.normalize_signal(signal)

  -- Direct libuv kill (zero external process overhead)
  local res, err = uv.kill(pid, sig_num)
  if res == 0 then
    return true, string.format("Signal %d sent to PID %d", sig_num, pid)
  end

  -- Fallback to system kill command
  local ok = pcall(vim.fn.system, { "kill", "-" .. sig_num, tostring(pid) })
  if ok and vim.v.shell_error == 0 then
    return true, string.format("System kill -%d executed for PID %d", sig_num, pid)
  end

  return false, string.format("Failed to signal PID %d: %s", pid, err or "unknown error")
end

---Send interrupt (SIGINT / Ctrl+C) to a terminal
---@param inst_or_buf? table|integer
---@return boolean, string
function M.send_interrupt(inst_or_buf)
  local chan = nil
  if type(inst_or_buf) == "table" then
    chan = inst_or_buf.job_id or (inst_or_buf.buf and vim.bo[inst_or_buf.buf].channel) or (inst_or_buf.buf and vim.b[inst_or_buf.buf].terminal_job_id)
  elseif type(inst_or_buf) == "number" and vim.api.nvim_buf_is_valid(inst_or_buf) then
    chan = vim.bo[inst_or_buf].channel or vim.b[inst_or_buf].terminal_job_id
  end

  -- Send ETX (\x03, Ctrl+C) into the terminal PTY channel
  if chan and chan > 0 then
    pcall(vim.fn.chansend, chan, "\x03")
  end

  -- Also send SIGINT to foreground child process if one exists
  local fg = M.get_foreground_process(inst_or_buf)
  if fg and fg.pid > 0 then
    M.send_signal(fg.pid, 2) -- SIGINT
    return true, string.format("Sent SIGINT (Ctrl+C) to '%s' (PID %d)", fg.comm, fg.pid)
  end

  return true, "Sent Ctrl+C to terminal"
end

---Kill the entire process tree of a terminal (children first, then root if requested)
---@param inst_or_buf? table|integer
---@param signal? string|integer (default SIGTERM)
---@param kill_shell? boolean (whether to also terminate the root shell, default false)
---@return boolean, string, integer
function M.kill_tree(inst_or_buf, signal, kill_shell)
  local root_pid = M.get_terminal_pid(inst_or_buf)
  if not root_pid then
    return false, "No active terminal process found", 0
  end

  local sig_num = M.normalize_signal(signal or 15)
  local tree = M.get_process_tree(root_pid)
  local killed_count = 0

  -- Signal descendants from leaves to root (skip root_pid if kill_shell is false)
  for i = #tree, 1, -1 do
    local proc = tree[i]
    if proc.pid ~= root_pid or kill_shell then
      local ok = M.send_signal(proc.pid, sig_num)
      if ok then
        killed_count = killed_count + 1
      end
    end
  end

  return true, string.format("Sent signal %d to %d process(es) in tree", sig_num, killed_count), killed_count
end

---Kill any process listening on a specified port, respecting Bash or PowerShell conventions
---@param port integer
---@param signal? string|integer (default SIGTERM / 15)
---@param shell_type? "powershell"|"bash"
---@return boolean, string, table[]
function M.kill_port(port, signal, shell_type)
  local p_num = tonumber(port)
  if not p_num then
    return false, string.format("Invalid port number: '%s'", tostring(port)), {}
  end

  local sig_num = M.normalize_signal(signal or 15)
  local target_shell = shell_type or "bash"

  -- 1. Discover all processes bound to this port
  local procs = M.find_processes_on_port(p_num, "tcp")
  if #procs == 0 then
    -- Also check UDP
    local udp_procs = M.find_processes_on_port(p_num, "udp")
    for _, up in ipairs(udp_procs) do
      table.insert(procs, up)
    end
  end

  -- 2. Deliver signals to discovered processes
  if #procs > 0 then
    for _, p in ipairs(procs) do
      M.send_signal(p.pid, sig_num)
    end
  end

  -- 3. Shell-specific cleanup if needed
  if target_shell == "powershell" then
    local pids_str = {}
    for _, p in ipairs(procs) do
      table.insert(pids_str, tostring(p.pid))
    end
    if #pids_str > 0 and vim.fn.executable("pwsh") == 1 then
      local force_flag = (sig_num == 9) and " -Force" or ""
      pcall(vim.fn.system, {
        "pwsh",
        "-NoProfile",
        "-Command",
        string.format("Stop-Process -Id %s%s -ErrorAction SilentlyContinue", table.concat(pids_str, ","), force_flag),
      })
    end
  else
    -- Fallback to fuser -k
    if vim.fn.executable("fuser") == 1 then
      pcall(vim.fn.system, { "fuser", "-k", string.format("-%d", sig_num), string.format("%d/tcp", p_num) })
    end
  end

  if #procs == 0 then
    -- Even if ss/fuser didn't report pids, still try fuser -k as safety net
    if vim.fn.executable("fuser") == 1 then
      pcall(vim.fn.system, { "fuser", "-k", string.format("-%d", sig_num), string.format("%d/tcp", p_num) })
    end
    return true, string.format("Port %d cleanup command executed (no active PIDs discovered)", p_num), {}
  end

  local proc_desc = {}
  for _, p in ipairs(procs) do
    table.insert(proc_desc, string.format("'%s' (PID %d)", p.comm, p.pid))
  end

  return true, string.format("Killed port %d [%s] with signal %d (%s)", p_num, target_shell, sig_num, table.concat(proc_desc, ", ")), procs
end

---Generate shell-specific command string to kill a port or PID
---@param type "port"|"pid"
---@param target integer
---@param shell_type "powershell"|"bash"
---@param signal? string|integer
---@return string
function M.generate_shell_command(type, target, shell_type, signal)
  local sig = M.normalize_signal(signal or 15)
  if shell_type == "powershell" then
    if type == "port" then
      return string.format("Get-Process -Id (fuser %d/tcp 2>$null) -ErrorAction SilentlyContinue | Stop-Process -Force", target)
    else
      return string.format("Stop-Process -Id %d -Force", target)
    end
  else
    if type == "port" then
      return string.format("fuser -k -%d %d/tcp", sig, target)
    else
      return string.format("kill -%d %d", sig, target)
    end
  end
end

return M
