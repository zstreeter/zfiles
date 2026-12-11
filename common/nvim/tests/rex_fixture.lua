-- In-memory Rex transport; never connects to a server or starts a process.
local M = {}
function M.with(callback, installed)
	local modules = {
		"config.rex",
		"config.herdr",
		"sidekick.config",
		"sidekick.util",
		"sidekick.cli.procs",
		"sidekick.cli.session",
	}
	local saved, env = {}, {}
	for _, name in ipairs(modules) do
		saved[name] = package.loaded[name]
	end
	for _, name in ipairs({ "REX_BLOCK", "HERDR_ENV", "HERDR_PANE_ID", "TMUX", "ZELLIJ", "ZELLIJ_SESSION_NAME" }) do
		env[name] = vim.env[name] or false
		vim.env[name] = nil
	end
	local system, executable, directory = vim.system, vim.fn.executable, vim.fn.isdirectory
	local f = { calls = {}, outputs = {}, errors = {}, missing = {}, process_reads = 0, delay = 0 }
	f.editor = "block:00000000-0000-0000-0000-000000000001"
	f.agent = "block:00000000-0000-0000-0000-000000000002"
	f.session = "session:00000000-0000-0000-0000-000000000003"
	f.host = "local-host"
	f.who = { host_id = f.host, endpoint = "unix:///tmp/test-rex.sock" }
	f.blocks = {
		{ block_id = f.editor, creator_name = "com.superlogical.terminal", host_id = f.host },
		{ block_id = f.agent, creator_name = "com.superlogical.terminal", host_id = f.host },
	}
	f.process = { child = { pid = 10, cwd = "/tmp" }, foreground = { pid = 20, cwd = "/tmp" } }
	f.procs = { { pid = 10, ppid = 0, cmd = "zsh", cwd = "/tmp" }, { pid = 20, ppid = 10, cmd = "pi", cwd = "/tmp" } }
	f.tool = {
		name = "pi",
		cmd = { "pi" },
		is_proc = function(_, proc)
			return proc.cmd == "pi"
		end,
	}
	local Config = installed and require("sidekick.config") or { cli = {} }
	local old_mux, old_tools, old_get = Config.cli.mux, Config.tools, Config.get_tool
	Config.cli.mux = { enabled = true, backend = "tmux", create = "split", split = { vertical = true, size = 0.45 } }
	Config.tools = function()
		return { pi = f.tool }
	end
	Config.get_tool = function()
		return f.tool
	end
	f.config = Config
	package.loaded["sidekick.config"] = Config
	if not installed then
		package.loaded["sidekick.util"] = {
			error = function(message)
				error(message)
			end,
			exec = function()
				error("unexpected Herdr command")
			end,
		}
		package.loaded["sidekick.cli.session"] = {
			register = function(name, backend)
				f.registered = { name, backend }
			end,
		}
	end
	local function procs()
		local snapshot = vim.deepcopy(f.procs)
		return {
			walk = function(_, root)
				local ret, queue, visited = {}, { root }, {}
				while #queue > 0 do
					local next_pid = table.remove(queue, 1)
					assert(not visited[next_pid], "cycle in process fixture")
					visited[next_pid] = true
					for _, proc in ipairs(snapshot) do
						if proc.pid == next_pid then
							ret[#ret + 1] = proc
						end
						if proc.ppid == next_pid then
							queue[#queue + 1] = proc.pid
						end
					end
				end
				return ret
			end,
		}
	end
	package.loaded["sidekick.cli.procs"] = { new = procs }
	vim.env.REX_BLOCK = f.editor
	vim.fn.executable = function(name)
		if name == "rex" or name == "herdr" or name == "pi" then
			return f.missing[name] and 0 or 1
		end
		return executable(name)
	end
	vim.fn.isdirectory = function()
		return f.missing_directory and 0 or 1
	end
	vim.system = function(cmd, opts)
		assert(cmd[1] == "rex" and cmd[2] == "--autostart=false" and cmd[3] == "--timeout=2s")
		assert(opts.timeout == 2500 and opts.text)
		local args = vim.list_slice(cmd, 4)
		local key = args[1] == "api" and args[5] or args[1] == "block" and "process" or args[1]
		f.calls[#f.calls + 1] = { key = key, args = args, stdin = opts.stdin }
		if f.errors[key] == "spawn" then
			error("private spawn detail")
		end
		return {
			wait = function()
				if f.errors[key] == "wait" then
					error("private wait detail")
				end
				if f.errors[key] then
					return { code = 1, stdout = "private output", stderr = "private stderr" }
				end
				if f.outputs[key] then
					return { code = 0, stdout = f.outputs[key] }
				end
				local result
				if key == "whoami" then
					result = f.who
				elseif key == "session.view" then
					assert(args[4] == f.editor)
					result = { session_id = f.session, windows = { { layers = { { blocks = f.blocks } } } } }
				elseif key == "process" then
					assert(args[4] == f.session)
					if args[6] == f.editor then
						result = { child = { pid = 1 }, foreground = { pid = 1 } }
					else
						assert(args[6] == f.agent)
						f.process_reads = f.process_reads + 1
						result = f.process_reads <= f.delay and { child = { pid = 10 }, foreground = { pid = 10 } }
							or f.process
					end
				elseif key == "session.new_split" then
					f.creation = vim.json.decode(opts.stdin)
					assert(args[4] == f.session and args[6] == "-")
					result = { block_ids = { f.agent } }
				elseif key == "capture" then
					return { code = 0, stdout = "one\n\nthree\n" }
				elseif key == "send" or key == "send-key" or key == "focus" then
					result = {}
				else
					error("unexpected Rex operation: " .. key)
				end
				return { code = 0, stdout = vim.json.encode(result) }
			end,
		}
	end
	package.loaded["config.rex"], package.loaded["config.herdr"] = nil, nil
	f.rex = require("config.rex")
	f.new = function()
		local session = setmetatable({ tool = f.tool, cwd = "/tmp" }, f.rex)
		session:init()
		return session
	end
	f.existing = function()
		local session = setmetatable(assert(f.rex.sessions()[1]), f.rex)
		session:init()
		return session
	end
	f.count = function(key)
		local n = 0
		for _, call in ipairs(f.calls) do
			if call.key == key then
				n = n + 1
			end
		end
		return n
	end
	local ok, err = xpcall(function()
		callback(f)
	end, debug.traceback)
	-- Drain scheduled setup callbacks before restoring shared config.
	vim.wait(5, function()
		return false
	end)
	vim.system, vim.fn.executable, vim.fn.isdirectory = system, executable, directory
	Config.cli.mux, Config.tools, Config.get_tool = old_mux, old_tools, old_get
	for _, name in ipairs(modules) do
		package.loaded[name] = saved[name]
	end
	for name, value in pairs(env) do
		vim.env[name] = value ~= false and value or nil
	end
	assert(ok, err)
end
return M
