-- Opens cmd's window on workspace focused at call time,
-- even after switching away before window maps.
-- Exec rule matches via env token, survives `uwsm app` and forks.
-- Exec rule wins over static workspace rules (rules.20-preferred-workspaces).
-- Called from binds and from quickshell over `hyprctl eval`.
function launch_here(cmd)
    local ws = hl.get_active_workspace()
    if ws == nil then
        hl.exec_cmd(cmd)
        return
    end
    -- Without silent, Hyprland switches back to ws once window maps.
    hl.exec_cmd(cmd, { workspace = ws.addressable_name .. " silent", tag = "+launched-here" })
end

-- silent hands focus back to previous window, also on focused workspace.
-- window.open fires after that and refocuses window.
hl.on("window.open", function(w)
    if w == nil or not window_has_tag(w, "launched-here") then return end
    local ws, active = w.workspace, hl.get_active_workspace()
    if ws == nil or active == nil or ws.addressable_name ~= active.addressable_name then return end
    hl.dispatch(hl.dsp.focus({ window = w }))
end)
