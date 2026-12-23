require("folder-sort"):setup()

-- Status bar drops mode, hovered size, scroll percent and file position.
-- IDs from yazi's Status component.
Status:children_remove(1, Status.LEFT)
Status:children_remove(2, Status.LEFT)
Status:children_remove(5, Status.RIGHT)
Status:children_remove(6, Status.RIGHT)

-- Key hints in status bar, left of permissions.
local HINTS = {
	{ "~", "all keys" },
	{ "g Space", "go to path" },
	{ "z", "find" },
	{ "S", "search text" },
	{ "q", "quit" },
}

Status:children_add(function()
	local spans = {}
	for _, hint in ipairs(HINTS) do
		spans[#spans + 1] = ui.Span(hint[1]):bold()
		spans[#spans + 1] = ui.Span(" " .. hint[2] .. "   "):dim()
	end
	return ui.Line(spans)
end, 500, Status.RIGHT)

-- Left click on path bar opens path prompt, same as g Space.
function Header:click(event, up)
	if up or not event.is_left then
		return
	end
	ya.emit("cd", { interactive = true })
end

-- Yazi has no double-click event.
-- Two left clicks on one file within DOUBLE_CLICK_SECONDS count as one.
local DOUBLE_CLICK_SECONDS = 0.4

local last_url, last_time

function Entity:click(event, up)
	if up or event.is_middle then
		return
	end

	local file = self._file

	-- Ctrl+click toggles file and keeps rest of selection.
	-- is_ctrl comes from mouse-modifiers.patch.
	if event.is_left and event.is_ctrl then
		ya.emit("escape", { visual = true })
		ya.emit("reveal", { file.url })
		ya.emit("toggle", {})
		return
	end

	if event.is_right then
		ya.emit("reveal", { file.url })
		ya.emit("open", {})
		return
	end

	-- Plain click clears selection, as in GUI file managers.
	ya.emit("escape", { visual = true, select = true })
	ya.emit("reveal", { file.url })

	local now = ya.time()
	if last_url == tostring(file.url) and now - last_time < DOUBLE_CLICK_SECONDS then
		last_url = nil
		ya.emit(file.cha.is_dir and "enter" or "open", { hovered = true })
	else
		last_url, last_time = tostring(file.url), now
	end
end
