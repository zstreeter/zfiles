package.path = "common/nvim/lua/?.lua;common/nvim/?.lua;" .. package.path
local Fixture = require("tests.rex_fixture")
local count = 0
local function check(name, fn)
	Fixture.with(function(f)
		local ok, err = xpcall(function()
			fn(f)
		end, debug.traceback)
		assert(ok, name .. ": " .. tostring(err))
	end)
	count = count + 1
end
local function fails(fn, text)
	local ok, err = pcall(fn)
	assert(not ok, "expected failure")
	assert(not tostring(err):find("private", 1, true), "error leaked transport content")
	if text then
		assert(tostring(err):find(text, 1, true), tostring(err))
	end
end
check("context and registration", function(f)
	assert(f.rex.available())
	f.rex.setup()
	vim.wait(20, function()
		return f.config.cli.mux.backend == "rex"
	end)
	assert(f.registered[1] == "rex" and f.config.cli.mux.backend == "rex")
end)
for _, name in ipairs({ "HERDR_ENV", "HERDR_PANE_ID", "TMUX", "ZELLIJ", "ZELLIJ_SESSION_NAME" }) do
	check("nested " .. name, function(f)
		vim.env[name] = "1"
		assert(not f.rex.selected() and not f.rex.available())
		f.rex.setup()
		assert(not f.registered and #f.rex.sessions() == 0 and #f.calls == 0)
	end)
end
check("missing context", function(f)
	vim.env.REX_BLOCK = nil
	f.rex.setup()
	assert(not f.rex.available() and not f.registered)
end)
check("missing binary stays selected and fails closed", function(f)
	f.missing.rex = true
	assert(f.rex.selected() and not f.rex.available())
	f.rex.setup()
	assert(f.registered)
	fails(function()
		f.new():start()
	end, "context")
	assert(#f.calls == 0)
end)
check("partial block id rejected", function(f)
	vim.env.REX_BLOCK = "block:editor"
	assert(not f.rex.available() and #f.rex.sessions() == 0)
end)
check("sessions use live predicates and process cwd", function(f)
	f.procs[2].cwd = "/tmp/project with spaces"
	local s = f.rex:sessions()
	assert(#s == 1 and s[1].cwd == f.procs[2].cwd and s[1].rex_pid == 20)
	assert(s[1].id == "rex " .. f.agent .. " 20" and s[1].mux_session == f.session)
	assert(vim.deep_equal(s[1].pids, { 20 }))
end)
check("cwd fallback", function(f)
	f.procs[2].cwd = false
	assert(f.rex.sessions()[1].cwd == "/tmp")
end)
for _, scenario in ipairs({
	"host",
	"nonterminal",
	"editor-only",
	"unknown",
	"dead",
	"foreground-missing",
	"background",
	"foreign-endpoint",
	"cwd-missing",
	"predicate-error",
	"nested-mux",
	"missing-anchor",
}) do
	check("discovery rejects " .. scenario, function(f)
		if scenario == "host" then
			f.blocks[2].host_id = "foreign"
		elseif scenario == "nonterminal" then
			f.blocks[2].creator_name = "document"
		elseif scenario == "editor-only" then
			table.remove(f.blocks, 2)
		elseif scenario == "unknown" then
			f.procs[2].cmd = "unknown"
		elseif scenario == "dead" then
			f.process.last_exit = { exit_code = 0 }
		elseif scenario == "foreground-missing" then
			f.process.foreground = vim.NIL
		elseif scenario == "background" then
			f.process.foreground.pid = 10
		elseif scenario == "foreign-endpoint" then
			f.who.endpoint = "ssh://example.invalid"
		elseif scenario == "cwd-missing" then
			f.procs[2].cwd = nil
			f.process.child.cwd = nil
			f.process.foreground.cwd = nil
		elseif scenario == "predicate-error" then
			f.tool.is_proc = function()
				error("predicate")
			end
		elseif scenario == "nested-mux" then
			f.procs[1].cmd = "/usr/bin/herdr"
		elseif scenario == "missing-anchor" then
			table.remove(f.blocks, 1)
		end
		assert(#f.rex.sessions() == 0)
	end)
end
for _, key in ipairs({ "whoami", "session.view", "process" }) do
	for _, bad in ipairs({ "not json", "null", "42", '"text"', "{}" }) do
		check(key .. " malformed " .. bad, function(f)
			f.outputs[key] = bad
			assert(#f.rex.sessions() == 0)
		end)
	end
end
for _, failure in ipairs({ "spawn", "wait", "exit" }) do
	check("transport " .. failure, function(f)
		f.errors.whoami = failure
		assert(#f.rex.sessions() == 0)
		fails(function()
			f.new():start()
		end)
	end)
end
check("foreground child remains discoverable but receives no agent input", function(f)
	f.procs[3] = { pid = 21, ppid = 20, cmd = "sh" }
	f.process.foreground.pid = 21
	local s = f.existing()
	assert(s:is_running())
	fails(function()
		s:send("do not execute")
	end, "input")
	fails(function()
		s:submit()
	end)
	assert(f.count("send") == 0 and f.count("send-key") == 0)
	f.process.foreground.pid = 20
	s:send("safe now")
	s:submit()
end)
check("unrelated foreground program hides background agent", function(f)
	f.procs[3] = { pid = 21, ppid = 10, cmd = "less" }
	f.process.foreground.pid = 21
	assert(#f.rex.sessions() == 0)
end)
for _, vertical in ipairs({ true, false }) do
	check("start geometry " .. tostring(vertical), function(f)
		f.config.cli.mux.split.vertical = vertical
		f.tool.cmd = { "pi", "--arg", "literal $(false); ' value" }
		f.tool.env = { REMOVE = false, NUMBER = 3, VALUE = "a b" }
		local s = f.new()
		assert(s:start() == nil and s.started and s.external and s.rex_pid == 20)
		local a = f.creation
		assert(a.session_id == f.session and a.anchor_id == f.editor and a.focus == false)
		assert(a.ratio == 0.55 and a.side == "after" and a.direction == (vertical and "horizontal" or "vertical"))
		assert(vim.deep_equal(a.layout.block.options.command, f.tool.cmd))
		assert(vim.deep_equal(a.layout.block.options.env, f.tool.env))
		assert(a.layout.block.options.env.TERM_PROGRAM == nil)
	end)
end
check("shell and command shortcuts preserve argv and focus", function(f)
	f.rex.open_pane()
	assert(f.creation.focus and f.creation.layout.block.options.command == nil)
	require("config.herdr").open_pane({ "printf", "%s", "literal $(false)" })
	assert(f.creation.layout.block.options.command[3] == "literal $(false)")
end)
for _, bad in ipairs({ 0, 1, -1, math.huge, "0.5" }) do
	check("invalid size " .. tostring(bad), function(f)
		f.config.cli.mux.split.size = bad
		fails(function()
			f.new():start()
		end, "size")
		assert(f.count("session.new_split") == 0)
	end)
end
check("invalid command, create mode and cwd", function(f)
	f.tool.cmd = {}
	fails(function()
		f.new():start()
	end, "command")
	f.tool.cmd = { "pi", 42 }
	fails(function()
		f.new():start()
	end, "argument")
	f.tool.cmd = { "pi" }
	f.missing_directory = true
	fails(function()
		f.new():start()
	end, "directory")
	f.config.cli.mux.create = "window"
	fails(function()
		f.new():start()
	end, "split")
	assert(f.count("session.new_split") == 0)
end)
for _, bad in ipairs({ false, "pi", { "" }, { "pi", "bad\0argument" } }) do
	check("invalid command shape " .. vim.inspect(bad), function(f)
		f.tool.cmd = bad
		fails(function()
			f.new():start()
		end)
		assert(f.count("session.new_split") == 0)
	end)
end
for _, bad in ipairs({ "not a table", { VALUE = true }, { [1] = "value" }, { ["BAD=NAME"] = "value" } }) do
	check("invalid env shape " .. vim.inspect(bad), function(f)
		f.tool.env = bad
		fails(function()
			f.new():start()
		end, "environment")
		assert(f.count("session.new_split") == 0)
	end)
end
check("invalid split response never guesses another target", function(f)
	for _, blocks in ipairs({ { f.editor }, { f.agent, f.editor } }) do
		f.outputs["session.new_split"] = vim.json.encode({ block_ids = blocks })
		local s = f.new()
		fails(function()
			s:start()
		end, "split")
		assert(not s.started)
	end
end)
check("malformed view structure and absent source process", function(f)
	f.outputs["session.view"] = vim.json.encode({ session_id = f.session, windows = { false, { layers = "bad" } } })
	assert(#f.rex.sessions() == 0)
	f.outputs["session.view"] = nil
	f.outputs.process = "{}"
	fails(function()
		f.new():start()
	end, "context")
	assert(f.count("session.new_split") == 0)
end)
check("Herdr and other mux markers precede inherited Rex context", function(f)
	vim.env.HERDR_ENV, vim.env.HERDR_PANE_ID = "1", "pane"
	local H = require("config.herdr")
	assert(H.available() and not f.rex.selected())
	H.setup()
	assert(f.registered[1] == "herdr")
	vim.env.TMUX = "nested"
	f.registered = nil
	H.setup()
	assert(not H.available() and not f.registered)
	fails(function()
		H.open_pane()
	end, "unsupported")
	assert(f.count("session.new_split") == 0)
end)
check("missing Herdr never dispatches into outer Rex", function(f)
	vim.env.HERDR_ENV = "1"
	f.missing.herdr = true
	local H = require("config.herdr")
	assert(not H.available() and not f.rex.selected())
	fails(function()
		H.open_pane()
	end, "herdr is unavailable")
	assert(#f.calls == 0)
end)
check("Pi focus retains the original non-Rex handler", function()
	vim.env.HERDR_ENV = "1"
	local old, called = package.loaded["sidekick.cli"], nil
	package.loaded["sidekick.cli"] = {
		toggle = function(opts)
			called = opts
		end,
	}
	local ok, err = pcall(require("config.herdr").focus_tool, "pi")
	package.loaded["sidekick.cli"] = old
	assert(ok, err)
	assert(called.name == "pi" and called.focus)
end)
for _, raw in ipairs({ "null", "{}", '{"block_ids":[]}', '{"block_ids":["short"]}', '{"block_ids":[null]}' }) do
	check("invalid create result " .. raw, function(f)
		f.outputs["session.new_split"] = raw
		local s = f.new()
		fails(function()
			s:start()
		end, "split")
		assert(not s.started and f.count("session.new_split") == 1)
	end)
end
check("delayed startup then send and submit", function(f)
	f.delay = 2
	local s = f.new()
	s:start()
	s:send("multi\nline\n")
	s:submit()
	assert(f.process_reads >= 3 and f.count("session.new_split") == 1)
	assert(f.count("send") == 1 and f.count("send-key") == 1)
end)
check("startup timeout never sends or recreates", function(f)
	f.delay = math.huge
	local s = f.new()
	fails(function()
		s:start()
		s:send("no")
		s:submit()
	end, "timeout")
	assert(not s.started and s.rex_block_id == f.agent)
	assert(f.count("session.new_split") == 1 and f.count("send") == 0 and f.count("send-key") == 0)
end)
check("explicit focus, multiline stdin, submit and moved session", function(f)
	local s = f.existing()
	f.session = "session:00000000-0000-0000-0000-000000000004"
	assert(s:attach() == nil)
	s:send("--option\nquote ' $(false)\n")
	s:submit()
	for _, call in ipairs(f.calls) do
		if call.key == "send" or call.key == "send-key" then
			assert(call.args[3] == f.session and call.args[5] == f.agent)
			if call.key == "send" then
				assert(#call.args == 5 and call.stdin == "--option\nquote ' $(false)\n")
			end
		end
	end
end)
for _, key in ipairs({ "focus", "send", "send-key", "capture", "session.new_split" }) do
	check("mutation failure " .. key, function(f)
		local s = f.existing()
		f.errors[key] = "exit"
		local actions = {
			focus = function()
				s:attach()
			end,
			send = function()
				s:send("private")
			end,
			["send-key"] = function()
				s:submit()
			end,
			capture = function()
				s:dump()
			end,
			["session.new_split"] = function()
				f.new():start()
			end,
		}
		fails(actions[key])
		if key == "send" then
			fails(function()
				s:submit()
			end)
			assert(f.count("send-key") == 0)
		end
	end)
end
for _, scenario in ipairs({ "exit", "replacement", "suspended", "removed" }) do
	check("stale " .. scenario, function(f)
		local s = f.existing()
		if scenario == "exit" then
			f.process.last_exit = { exit_code = 0 }
		elseif scenario == "replacement" then
			f.procs[2].pid = 25
			f.process.foreground.pid = 25
		elseif scenario == "suspended" then
			f.process.foreground.pid = 10
		elseif scenario == "removed" then
			table.remove(f.blocks, 2)
		end
		assert(not s:is_running())
		fails(function()
			s:send("no")
		end)
		fails(function()
			s:submit()
		end)
		assert(f.count("send") == 0 and f.count("send-key") == 0)
	end)
end
check("dump tail preserves blank lines and newline", function(f)
	local s = f.existing()
	assert(s:dump() == "one\n\nthree\n")
	f.config.cli.mux.dump = 2
	assert(s:dump() == "\nthree\n")
	f.outputs.capture = "one\ntwo"
	f.config.cli.mux.dump = 1
	assert(s:dump() == "two")
	f.outputs.capture = ""
	assert(s:dump() == "")
	f.config.cli.mux.dump = 0
	fails(function()
		s:dump()
	end, "count")
end)
print("rex backend: " .. count .. " cases passed")
