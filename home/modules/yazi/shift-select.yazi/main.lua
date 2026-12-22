--- @sync entry
-- Shift+arrow range select. Visual mode keeps its anchor, so moving back shrinks range.
-- Arg: arrow step, such as prev or next.
return {
	entry = function(_, job)
		if not cx.active.mode.is_select then
			ya.emit("visual_mode", {})
		end
		ya.emit("arrow", { job.args[1] })
	end,
}
