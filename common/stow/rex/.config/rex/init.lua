-- Hardware keyboard shortcuts; custom actions also appear in the touch palette.
rex.bind("ctrl+a>v", "pane.split", { direction = "right" })
rex.bind("ctrl+a>s", "pane.split", { direction = "down" })
rex.bind("ctrl+a>x", "pane.close")
rex.bind("ctrl+a>f", "pane.zoom")
rex.bind("ctrl+a>ctrl+a", "pane.send_key", { key = "ctrl+a" })
for key, direction in pairs({ h = "left", j = "down", k = "up", l = "right" }) do
	rex.bind("ctrl+a>" .. key, "pane.focus." .. direction)
	-- A sequence works in iOS 1.0.1, which does not advertise mode actions.
	rex.bind("ctrl+a>r>" .. key, "pane.resize", { direction = direction })
end

local function require_result(value, message)
	if type(value) ~= "table" then
		error("zfiles: " .. message, 0)
	end
	return value
end

local function source(ctx)
	if not ctx.session_id or not ctx.block_id then
		error("zfiles: select a terminal pane first", 0)
	end
	local server = require_result(rex.call("server.status"), "cannot read session host")
	local described = require_result(
		rex.session.describe_block({
			session_id = ctx.session_id,
			block_id = ctx.block_id,
		}),
		"cannot read source block"
	)
	local block = described.block
	if
		not server.host_id
		or type(block) ~= "table"
		or block.host_id ~= server.host_id
		or block.creator_name ~= "com.superlogical.terminal"
	then
		error("zfiles: these actions require a terminal on the session host", 0)
	end
	local process = require_result(
		rex.block.call("com.superlogical.terminal", "process", {
			session_id = ctx.session_id,
			block_id = ctx.block_id,
		}),
		"cannot read terminal directory"
	)
	local foreground = type(process.foreground) == "table" and process.foreground or {}
	local child = type(process.child) == "table" and process.child or {}
	local cwd = foreground.cwd or child.cwd
	if type(cwd) ~= "string" or cwd == "" then
		error("zfiles: terminal directory is unavailable", 0)
	end
	return cwd
end

local function open(ctx, command, window)
	local cwd = source(ctx)
	local args = {
		session_id = ctx.session_id,
		focus = true,
		layout = rex.layout.block({
			flavor = "com.superlogical.terminal.shell",
			options = { command = command, cwd = cwd },
		}),
	}
	if window then
		return require_result(rex.session.new_window(args), "cannot open scrollback tab")
	end
	args.anchor_id, args.direction, args.side, args.ratio = ctx.block_id, "horizontal", "after", 0.55
	return require_result(rex.session.new_split(args), "cannot open terminal pane")
end

rex.action({
	name = "zfiles_yazi",
	title = "Zfiles: Files (Yazi)",
	run = function(ctx)
		return open(ctx, { "yazi" })
	end,
})
rex.action({
	name = "zfiles_mail",
	title = "Zfiles: Mail",
	run = function(ctx)
		return open(ctx, { "himalaya-tui" })
	end,
})
rex.action({
	name = "zfiles_scrollback",
	title = "Zfiles: Search Scrollback",
	run = function(ctx)
		return open(ctx, { "rex-scrollback", ctx.block_id, ctx.session_id }, true)
	end,
})
rex.bind("ctrl+a>y", "zfiles_yazi")
rex.bind("ctrl+a>m", "zfiles_mail")
rex.bind("ctrl+a>u", "zfiles_scrollback")
rex.bind("ctrl+a>space", "zfiles_scrollback")
