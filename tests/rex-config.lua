local bindings, actions, calls = {}, {}, {}
local current, failure
local function call(name, args)
	calls[#calls + 1] = { name = name, args = args }
	if failure == name then
		return nil, "private error"
	end
	if name == "server.status" then
		return { host_id = current.server_host or "local" }
	end
	if name == "describe_block" then
		assert(args.session_id == current.session_id and args.block_id == current.block_id)
		return {
			block = {
				host_id = current.block_host or "local",
				creator_name = current.creator or "com.superlogical.terminal",
			},
		}
	end
	if name == "process" then
		assert(args.session_id == current.session_id and args.block_id == current.block_id)
		return current.process or { foreground = { cwd = "/tmp/project ' $(false)" } }
	end
	assert(args.session_id == current.session_id and args.focus)
	return { block_ids = { "new-block" } }
end
rex = {
	bind = function(key, action, args)
		assert(not bindings[key])
		bindings[key] = { action = action, args = args }
	end,
	action = function(action)
		assert(action.title and action.run and not actions[action.name])
		actions[action.name] = action
	end,
	call = call,
	block = {
		call = function(creator, method, args)
			assert(creator == "com.superlogical.terminal")
			return call(method, args)
		end,
	},
	session = {},
	layout = {
		block = function(block)
			return { block = block }
		end,
	},
}
for _, name in ipairs({ "describe_block", "new_split", "new_window" }) do
	rex.session[name] = function(args)
		return call(name, args)
	end
end
dofile("common/stow/rex/.config/rex/init.lua")
assert(#calls == 0, "config load mutated the server")
local cases = 0
local function run(name, ctx, err)
	current, failure, calls = ctx, err, {}
	return actions[name].run(ctx)
end
local function no_mutation(name, ctx, err)
	local ok, message = pcall(run, name, ctx, err)
	assert(not ok and not tostring(message):find("private", 1, true))
	for _, c in ipairs(calls) do
		assert(c.name ~= "new_split" and c.name ~= "new_window")
	end
	cases = cases + 1
end
for name, command in pairs({ zfiles_yazi = "yazi", zfiles_mail = "himalaya-tui", zfiles_scrollback = "rex-scrollback" }) do
	for _, suffix in ipairs({ "one", "two" }) do
		local ctx = { session_id = "session:" .. suffix, block_id = "block:" .. suffix }
		run(name, ctx)
		local c = calls[#calls]
		local options = c.args.layout.block.options
		assert(options.command[1] == command and options.cwd == "/tmp/project ' $(false)")
		if name == "zfiles_scrollback" then
			assert(
				c.name == "new_window" and options.command[2] == ctx.block_id and options.command[3] == ctx.session_id
			)
		else
			assert(c.name == "new_split" and c.args.anchor_id == ctx.block_id)
			assert(c.args.direction == "horizontal" and c.args.side == "after" and c.args.ratio == 0.55)
		end
		cases = cases + 1
	end
	no_mutation(name, {})
	no_mutation(name, { session_id = "s" })
	no_mutation(name, { session_id = "s", block_id = "b", block_host = "remote" })
	no_mutation(name, { session_id = "s", block_id = "b", creator = "document" })
	no_mutation(name, { session_id = "s", block_id = "b", process = {} })
	for _, err in ipairs({ "server.status", "describe_block", "process" }) do
		no_mutation(name, { session_id = "s", block_id = "b" }, err)
	end
	local ok = pcall(
		run,
		name,
		{ session_id = "s", block_id = "b" },
		name == "zfiles_scrollback" and "new_window" or "new_split"
	)
	assert(not ok, "failed creation was hidden")
	cases = cases + 1
end
run("zfiles_yazi", { session_id = "s", block_id = "b", process = { child = { cwd = "/tmp/fallback" } } })
assert(calls[#calls].args.layout.block.options.cwd == "/tmp/fallback")
assert(bindings["ctrl+a>ctrl+a"].action == "pane.send_key" and bindings["ctrl+a>ctrl+a"].args.key == "ctrl+a")
for key, direction in pairs({ h = "left", j = "down", k = "up", l = "right" }) do
	assert(bindings["ctrl+a>" .. key].action == "pane.focus." .. direction)
	assert(
		bindings["ctrl+a>r>" .. key].action == "pane.resize"
			and bindings["ctrl+a>r>" .. key].args.direction == direction
	)
end
for key, action in pairs({ y = "zfiles_yazi", m = "zfiles_mail", u = "zfiles_scrollback", space = "zfiles_scrollback" }) do
	assert(bindings["ctrl+a>" .. key].action == action)
end
assert(bindings["ctrl+a>v"].args.direction == "right" and bindings["ctrl+a>s"].args.direction == "down")
assert(bindings["ctrl+a>x"].action == "pane.close" and bindings["ctrl+a>f"].action == "pane.zoom")
print("rex config: " .. cases .. " action cases and all bindings passed")
