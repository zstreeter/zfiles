-- External Sidekick sessions on the local Rex server. Never target client focus.
local Config = require("sidekick.config")
local Procs = require("sidekick.cli.procs")
local M = { priority = 100 }
M.__index = M

local function present(value)
	return type(value) == "string" and value ~= ""
end

local function id(value, kind)
	return type(value) == "string"
		and value:match("^" .. kind .. ":%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$")
			~= nil
end

function M.other_mux()
	return present(vim.env.TMUX) or present(vim.env.ZELLIJ) or present(vim.env.ZELLIJ_SESSION_NAME)
end

function M.in_herdr()
	return vim.env.HERDR_ENV == "1" or present(vim.env.HERDR_PANE_ID)
end

function M.selected()
	return present(vim.env.REX_BLOCK) and not M.in_herdr() and not M.other_mux()
end

function M.available()
	return M.selected() and id(vim.env.REX_BLOCK, "block") and vim.fn.executable("rex") == 1
end

local function fail(message)
	error("rex: " .. message, 0)
end

-- Do not include argv/stdin/stderr in errors: agent input and env can be private.
local function run(args, stdin)
	local cmd = { "rex", "--autostart=false", "--timeout=2s" }
	vim.list_extend(cmd, args)
	local ok, result = pcall(function()
		return vim.system(cmd, { text = true, stdin = stdin, timeout = 2500 }):wait()
	end)
	if ok and type(result) == "table" and result.code == 0 and type(result.stdout) == "string" then
		return result.stdout
	end
end

local function json(args, stdin)
	local out = run(args, stdin)
	local ok, value = pcall(vim.json.decode, out or "")
	return ok and type(value) == "table" and value or nil
end

local function list(value)
	return type(value) == "table" and vim.islist(value) and value or {}
end

local function terminal(block, host)
	return type(block) == "table"
		and id(block.block_id, "block")
		and block.creator_name == "com.superlogical.terminal"
		and block.host_id == host
end

local function snapshot()
	if not M.available() then
		return
	end
	local who = json({ "whoami", "--json" })
	if not who or not present(who.host_id) or type(who.endpoint) ~= "string" or not who.endpoint:match("^unix:///") then
		return
	end
	local view = json({ "api", "call", "-s", vim.env.REX_BLOCK, "session.view" })
	if not view or not id(view.session_id, "session") then
		return
	end
	local blocks = {}
	for _, window in ipairs(list(view.windows)) do
		for _, layer in ipairs(list(type(window) == "table" and window.layers)) do
			for _, block in ipairs(list(type(layer) == "table" and layer.blocks)) do
				if terminal(block, who.host_id) then
					blocks[block.block_id] = block
				end
			end
		end
	end
	if blocks[vim.env.REX_BLOCK] then
		return { session = view.session_id, blocks = blocks }
	end
end

local function process(ctx, block)
	return json({ "block", "call", "-s", ctx.session, "-b", block, "process" })
end

local function pid(proc)
	return type(proc) == "table" and type(proc.pid) == "number" and proc.pid > 0 and proc.pid % 1 == 0
end

local function mux(proc)
	local executable = (proc.cmd or ""):match("^%s*(%S+)") or ""
	local name = executable:match("([^/]+)$")
	return name == "herdr" or name == "tmux" or name == "zellij"
end

local function match(ctx, block, procs, tools)
	local state = process(ctx, block)
	if not state or type(state.last_exit) == "table" or not pid(state.foreground) then
		return
	end
	local root = pid(state.child) and state.child or state.foreground
	local tree = procs:walk(root.pid)
	local names = vim.tbl_keys(tools)
	table.sort(names)
	for _, proc in ipairs(tree) do
		if mux(proc) then
			return
		end
	end
	for _, proc in ipairs(tree) do
		-- A suspended/background agent is alive but does not own this terminal.
		local owns_foreground = false
		for _, child in ipairs(procs:walk(proc.pid)) do
			owns_foreground = owns_foreground or child.pid == state.foreground.pid
		end
		if owns_foreground then
			for _, name in ipairs(names) do
				local tool = tools[name]
				local ok, matches = pcall(tool.is_proc, tool, proc)
				local cwd = proc.cwd or state.foreground.cwd or root.cwd
				if ok and matches and present(cwd) then
					return {
						id = "rex " .. block .. " " .. proc.pid,
						rex_block_id = block,
						rex_pid = proc.pid,
						rex_foreground_pid = state.foreground.pid,
						mux_session = ctx.session,
						cwd = cwd,
						tool = tool,
						pids = { proc.pid },
					}
				end
			end
		end
	end
end

function M.sessions()
	local ctx = snapshot()
	local ret = {}
	if ctx then
		local procs, tools = Procs.new(), Config.tools()
		for block in pairs(ctx.blocks) do
			if block ~= vim.env.REX_BLOCK then
				local state = match(ctx, block, procs, tools)
				if state then
					ret[#ret + 1] = state
				end
			end
		end
	end
	return ret
end

local function current(self, input)
	local ctx = snapshot()
	if not ctx or not ctx.blocks[self.rex_block_id] or self.rex_block_id == vim.env.REX_BLOCK then
		return
	end
	local state = match(ctx, self.rex_block_id, Procs.new(), { [self.tool.name] = self.tool })
	if
		state
		and (not self.rex_pid or self.rex_pid == state.rex_pid)
		and (not input or state.rex_foreground_pid == state.rex_pid)
	then
		return state
	end
end

local function alive(self, input)
	local state = current(self, input)
	if not state then
		fail(
			input and "agent does not own terminal input; wait or reattach"
				or "agent is no longer running here; reattach"
		)
	end
	return state
end

local function split(command, cwd, env, vertical, size, focus)
	if type(size) ~= "number" or not (size > 0 and size < 1) then
		fail("split size must be a fraction between 0 and 1")
	end
	if command then
		if type(command) ~= "table" or not vim.islist(command) or #command == 0 or command[1] == "" then
			fail("tool command must be a nonempty argv list")
		end
		for _, arg in ipairs(command) do
			if type(arg) ~= "string" or arg:find("\0", 1, true) then
				fail("invalid command argument")
			end
		end
	end
	if not present(cwd) or vim.fn.isdirectory(cwd) ~= 1 then
		fail("working directory is unavailable")
	end
	local ctx = snapshot()
	local source = ctx and process(ctx, vim.env.REX_BLOCK)
	if not source or not pid(source.child) or type(source.last_exit) == "table" then
		fail("local Rex terminal context is unavailable")
	end
	local options = { cwd = cwd, command = command }
	if env ~= nil and type(env) ~= "table" then
		fail("tool environment must be a table")
	end
	for key, value in pairs(env or {}) do
		if
			type(key) ~= "string"
			or not key:match("^[%a_][%w_]*$")
			or not (type(value) == "string" or type(value) == "number" or value == false)
		then
			fail("invalid tool environment override")
		end
	end
	if env and next(env) then
		options.env = env
	end
	local args = {
		session_id = ctx.session,
		anchor_id = vim.env.REX_BLOCK,
		direction = vertical and "horizontal" or "vertical",
		side = "after",
		ratio = 1 - size,
		focus = focus,
		layout = { block = { flavor = "com.superlogical.terminal.shell", options = options } },
	}
	local result = json({ "api", "call", "-s", ctx.session, "session.new_split", "-" }, vim.json.encode(args))
	local blocks = result and list(result.block_ids) or {}
	if #blocks ~= 1 or not id(blocks[1], "block") or blocks[1] == vim.env.REX_BLOCK then
		fail("split failed or returned an invalid result; inspect Rex before retrying")
	end
	return blocks[1], ctx.session
end

function M.open_pane(command)
	split(command, vim.fn.getcwd(), nil, true, 0.45, true)
end

function M:init()
	self.external = true
end

function M:start()
	if not self.tool.cmd then
		fail("tool command must be a nonempty argv list")
	end
	if Config.cli.mux.create ~= "split" then
		fail("only mux.create=split is supported")
	end
	local opts = Config.cli.mux.split
	self.rex_block_id, self.mux_session = split(self.tool.cmd, self.cwd, self.tool.env, opts.vertical, opts.size, false)
	local found
	vim.wait(3000, function()
		found = current(self)
		return found ~= nil
	end, 100)
	if not found then
		self.started = false
		fail("agent not recognized within startup timeout; inspect " .. self.rex_block_id .. " before retrying")
	end
	self.id, self.rex_pid, self.pids = found.id, found.rex_pid, found.pids
	self.started = true
end

function M:attach()
	local state = alive(self)
	if not run({ "focus", "-s", state.mux_session, self.rex_block_id }) then
		fail("focus failed")
	end
end

function M:is_running()
	return current(self) ~= nil
end

function M:send(text)
	self.rex_send_failed = true
	local state = alive(self, true)
	if not run({ "send", "-s", state.mux_session, "-b", self.rex_block_id }, text) then
		fail("send failed")
	end
	self.rex_send_failed = false
end

function M:submit()
	if self.rex_send_failed then
		fail("submission blocked after failed send")
	end
	local state = alive(self, true)
	if not run({ "send-key", "-s", state.mux_session, "-b", self.rex_block_id, "enter" }) then
		fail("submit failed")
	end
end

function M:dump()
	local count = Config.cli.mux.dump or 2000
	if type(count) ~= "number" or count < 1 or count % 1 ~= 0 then
		fail("dump line count must be a positive integer")
	end
	local state = alive(self)
	local out =
		run({ "capture", "-s", state.mux_session, "-b", self.rex_block_id, "--format=vt", "--unwrap", "--trim" })
	if not out then
		fail("capture failed")
	end
	local trailing = out:sub(-1) == "\n"
	local lines = vim.split(trailing and out:sub(1, -2) or out, "\n", { plain = true })
	return table.concat(vim.list_slice(lines, math.max(1, #lines - count + 1)), "\n") .. (trailing and "\n" or "")
end

function M.setup()
	if M.selected() then
		require("sidekick.cli.session").register("rex", M)
		vim.schedule(function()
			Config.cli.mux.backend = "rex"
		end)
	end
end

return M
