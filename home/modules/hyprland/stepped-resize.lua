-- Mouse resize moves splits between tiled windows in steps.
-- Floating windows resize smoothly.
--
-- Native drag starts as usual, frozen by an unreachable drag_threshold.
-- It supplies hit test, resize cursor, focus and button release.
-- A timer moves the splits: hl.on has no pointer motion event.

-- Must stay even: the middle, dwindle's default ratio, needs a step of its own.
local STEPS = 12
local TICK_MS = 8
local FROZEN_THRESHOLD_PX = 1000000
-- Test push that finds the split behind a window.
-- Large enough to tell a split from ones nested in it, which move by a fraction.
local PROBE_PX = 40
-- Dwindle keeps each side of a split above this share.
local RATIO_LIMIT = 0.05
-- Window geometry reaches Lua truncated to integers.
local ROUNDING_PX = 2
-- Visible part of the `windows` animation (animations.lua).
local GLIDE_MS = 300

local GUIDE_NAMESPACE = "quickshell-resize-guide"

local AXES = { "x", "y" }
local CROSS = { x = "y", y = "x" }

-- Set from press to release of button `owner`.
-- Floating resize sets `owner` alone.
local drag = nil
-- Splits of the last drag while their windows still glide.
local gliding = nil

-- Default flips a pair between side by side and stacked as its box turns wide or tall.
-- A flip mid-drag removes the dragged split.
-- Permanent: any later layout pass, even a workspace switch, would catch up on the flip.
hl.config({ dwindle = { preserve_split = true } })

local function tiles_of(ws)
    local tiles = {}
    for _, w in ipairs(hl.get_workspace_windows(ws)) do
        -- Hidden: group members behind the visible one.
        if not w.floating and not w.hidden then
            local at, size = w.at, w.size
            tiles[#tiles + 1] = {
                window = w,
                id = w.address,
                x = { from = at.x, to = at.x + size.x },
                y = { from = at.y, to = at.y + size.y },
            }
        end
    end
    return tiles
end

local function push_split(tile, axis, distance)
    hl.dispatch(hl.dsp.window.resize({
        x = axis == "x" and distance or 0,
        y = axis == "y" and distance or 0,
        relative = true,
        window = tile.window,
    }))
end

local function near(a, b)
    return math.abs(a - b) <= ROUNDING_PX
end

local function step_position(split, index)
    return split.from + (split.to - split.from) * index / STEPS
end

local function nearest_step(split, position)
    local index = math.floor((position - split.from) / (split.to - split.from) * STEPS + 0.5)
    return math.max(1, math.min(STEPS - 1, index))
end

-- Geometry of the split that moved between two tile lists, nil if none did.
local function moved_split(before, after, axis, distance)
    local new_box = {}
    for _, tile in ipairs(after) do
        new_box[tile.id] = tile[axis]
    end

    local split = { axis = axis, members = {}, from = math.huge, to = -math.huge }
    local workspace_from, workspace_to = math.huge, -math.huge
    local best_start, best_end = math.huge, math.huge
    for _, tile in ipairs(before) do
        local old, new = tile[axis], new_box[tile.id]
        workspace_from = math.min(workspace_from, old.from)
        workspace_to = math.max(workspace_to, old.to)
        if new and (new.from ~= old.from or new.to ~= old.to) then
            split.members[tile.id] = true
            split.from = math.min(split.from, old.from)
            split.to = math.max(split.to, old.to)
            local start_miss = math.abs(new.from - old.from - distance)
            if new.from ~= old.from and start_miss < best_start then
                best_start = start_miss
                split.second_from = old.from
                split.moved = new.from - old.from
            end
            local end_miss = math.abs(new.to - old.to - distance)
            if new.to ~= old.to and end_miss < best_end then
                best_end = end_miss
                split.first_to = old.to
            end
        end
    end
    if not split.second_from or not split.first_to then return nil end

    -- Tile boxes exclude gap and border. Outer edges carry no inner gap.
    local border = hl.get_config("general.border_size")
    local half_gap = (split.second_from - split.first_to) / 2
    split.from = split.from - (split.from == workspace_from and border or half_gap)
    split.to = split.to + (split.to == workspace_to and border or half_gap)
    split.position = (split.first_to + split.second_from) / 2
    local index = nearest_step(split, split.position)
    -- Exact step position drops the rounding error, so steps never drift.
    if near(step_position(split, index), split.position) then
        split.index = index
        split.position = step_position(split, index)
    end
    return split
end

-- Nearest split above `tile` in the layout tree, the one push_split moves.
-- Lua sees no dwindle tree, and boxes alone are ambiguous for three columns.
-- A test push and its undo run within one tick, before any frame.
local function read_split(ws, tile, axis)
    for _, direction in ipairs({ 1, -1 }) do
        local probe = direction * PROBE_PX
        local before = tiles_of(ws)
        push_split(tile, axis, probe)
        local split = moved_split(before, tiles_of(ws), axis, probe)
        if split then
            local pushed_to = split.position + probe
            if not near(split.moved, probe) then
                -- Dwindle stopped the push at its ratio limit.
                local limit = direction > 0 and 1 - RATIO_LIMIT or RATIO_LIMIT
                pushed_to = split.from + (split.to - split.from) * limit
            end
            push_split(tile, axis, split.position - pushed_to)
            return split
        end
        -- Nothing moved: no split on this axis, or already at its limit in this direction.
    end
    return nil
end

-- Split along one side of the grabbed tile, nil at the workspace edge.
local function find_split(ws, grabbed, axis, side)
    for _, tile in ipairs(tiles_of(ws)) do
        local split = read_split(ws, tile, axis)
        if split and split.members[grabbed.id] then
            local edge = side == "from" and split.second_from or split.first_to
            if near(edge, grabbed[axis][side]) then
                split.grab_position = split.position
                return split
            end
        end
    end
    return nil
end

-- Side nearer to the cursor first, as native resize picks its corner.
local function find_splits(ws, grabbed, cursor)
    local splits = {}
    for _, axis in ipairs(AXES) do
        local box = grabbed[axis]
        local near_side, far_side = "to", "from"
        if cursor[axis] < (box.from + box.to) / 2 then
            near_side, far_side = far_side, near_side
        end
        splits[#splits + 1] = find_split(ws, grabbed, axis, near_side) or find_split(ws, grabbed, axis, far_side)
    end
    return splits
end

-- Windows that may reach this split, the last one that did first.
-- Native drag target goes last: Hyprland skips the move animation for it.
local function movers(ws, split, grabbed)
    local first, rest, last = {}, {}, {}
    for _, tile in ipairs(tiles_of(ws)) do
        if split.members[tile.id] then
            local group = tile.id == split.mover and first or tile.id == grabbed.id and last or rest
            group[#group + 1] = tile
        end
    end
    table.move(rest, 1, #rest, #first + 1, first)
    return table.move(last, 1, #last, #first + 1, first)
end

local function move_to_step(ws, split, index, grabbed)
    for _, tile in ipairs(movers(ws, split, grabbed)) do
        local reached = read_split(ws, tile, split.axis)
        if reached and near(reached.from, split.from) and near(reached.to, split.to)
            and near(reached.position, split.position) then
            push_split(tile, split.axis, step_position(split, index) - split.position)
            split.mover = tile.id ~= grabbed.id and tile.id or nil
            split.position = step_position(split, index)
            split.index = index
            return
        end
    end
    -- Window closed or moved away mid-drag.
    split.lost = true
end

-- Strip at the default position, drawn by quickshell (windows/ResizeGuide.qml).
-- Monitor-local "axis,position,from,length" per split. No splits hides it.
local function show_guide(ws, splits, monitor)
    local parts = { "resize-guide", monitor.name }
    local tiles = tiles_of(ws)
    for _, split in ipairs(splits) do
        local cross = CROSS[split.axis]
        local from, to = math.huge, -math.huge
        for _, tile in ipairs(tiles) do
            if split.members[tile.id] then
                from = math.min(from, tile[cross].from)
                to = math.max(to, tile[cross].to)
            end
        end
        if not split.lost and from < to then
            parts[#parts + 1] = string.format("%s,%d,%d,%d", split.axis,
                math.floor(step_position(split, STEPS / 2) - monitor[split.axis] + 0.5),
                from - monitor[cross], to - from)
        end
    end
    hl.dispatch(hl.dsp.event(table.concat(parts, " ")))
end

local function on_tick()
    local cursor = hl.get_cursor_pos()
    if not drag or not drag.grabbed or not cursor then return end

    local moved = false
    if not drag.splits then
        local dx, dy = cursor.x - drag.cursor.x, cursor.y - drag.cursor.y
        if dx * dx + dy * dy <= drag.threshold * drag.threshold then return end
        drag.splits = find_splits(drag.workspace, drag.grabbed, drag.cursor)
        moved = true
    end

    for _, split in ipairs(drag.splits) do
        local wanted = split.grab_position + cursor[split.axis] - drag.cursor[split.axis]
        local index = nearest_step(split, wanted)
        if not split.lost and index ~= split.index then
            move_to_step(drag.workspace, split, index, drag.grabbed)
            moved = true
        end
    end
    if moved then
        show_guide(drag.workspace, drag.splits, drag.monitor)
    end
end

local ticker = hl.timer(on_tick, { timeout = TICK_MS, type = "repeat" })
ticker:set_enabled(false)

local function set_threshold(px)
    hl.config({ binds = { drag_threshold = px } })
end

local function contains(box, point, margin)
    return point.x >= box.x.from - margin and point.x < box.x.to + margin
        and point.y >= box.y.from - margin and point.y < box.y.to + margin
end

local function distance_outside(box, point)
    local dx = math.max(box.x.from - point.x, 0, point.x - box.x.to)
    local dy = math.max(box.y.from - point.y, 0, point.y - box.y.to)
    return math.sqrt(dx * dx + dy * dy)
end

local function border_grab_area()
    return hl.get_config("general.border_size") + hl.get_config("general.extend_border_grab_area")
end

local function floating_window_at(point)
    for _, w in ipairs(hl.get_windows({ floating = true })) do
        local ws = w.workspace
        if w.visible and (w.pinned or (ws and ws.visible)) then
            local at, size = w.at, w.size
            local box = { x = { from = at.x, to = at.x + size.x }, y = { from = at.y, to = at.y + size.y } }
            if contains(box, point, border_grab_area()) then return true end
        end
    end
    return false
end

-- What a resize at `point` would grab, nil where native resize handles it.
local function tiled_grab_at(point)
    local monitor = hl.get_monitor_at_cursor()
    if not monitor then return nil end
    local ws = monitor.active_special_workspace or monitor.active_workspace
    if not ws or ws.tiled_layout ~= "dwindle" or ws.has_fullscreen then return nil end

    local grabbed, distance = nil, math.huge
    for _, tile in ipairs(tiles_of(ws)) do
        local d = distance_outside(tile, point)
        if d < distance then
            grabbed, distance = tile, d
        end
    end
    if not grabbed or floating_window_at(point) then return nil end
    return { workspace = ws, monitor = monitor, grabbed = grabbed, cursor = point }
end

local function start_drag(owner, grab)
    drag = grab or {}
    drag.owner = owner
    if grab then
        drag.threshold = hl.get_config("binds.drag_threshold")
        set_threshold(FROZEN_THRESHOLD_PX)
        ticker:set_enabled(true)
    end
end

local function watch_glide(splits)
    gliding = splits
    hl.timer(function()
        if gliding == splits then gliding = nil end
    end, { timeout = GLIDE_MS, type = "oneshot" })
end

local function finish_drag()
    if drag.grabbed then
        ticker:set_enabled(false)
        set_threshold(drag.threshold)
        if drag.splits then
            show_guide(drag.workspace, {}, drag.monitor)
            watch_glide(drag.splits)
        end
    end
    drag = nil
end

-- Resize button action. Hyprland runs it again on release of the same button.
function stepped_resize(button)
    if drag then
        if drag.owner == button then finish_drag() end
        return
    end
    local cursor = hl.get_cursor_pos()
    start_drag(button, cursor and tiled_grab_at(cursor))
    return hl.dispatch(hl.dsp.window.resize())
end

-- Native border grab (resize_on_border) starts outside the window box or in its cut-off corner.
local function is_on_border(tile, point)
    if distance_outside(tile, point) > 0 then return true end
    local rounding = hl.get_config("decoration.rounding")
    local dx = math.max(tile.x.from + rounding - point.x, 0, point.x - tile.x.to + rounding)
    local dy = math.max(tile.y.from + rounding - point.y, 0, point.y - tile.y.to + rounding)
    return dx * dx + dy * dy > rounding * rounding
end

-- Lua sees final boxes. A moving border may appear anywhere along the dragged distance.
local function is_on_gliding_border(tile, point)
    for _, split in ipairs(gliding or {}) do
        local from = math.min(split.grab_position, split.position)
        local to = math.max(split.grab_position, split.position)
        if split.members[tile.id] and point[split.axis] >= from and point[split.axis] <= to then return true end
    end
    return false
end

-- Hyprland tests the press against the moving box and would resize freely where the tests here say no.
-- It handles the press right after the bind returns, before any timer.
local function block_native_border_grab()
    hl.config({ general = { resize_on_border = false } })
    hl.timer(function()
        hl.config({ general = { resize_on_border = true } })
    end, { timeout = 1, type = "oneshot" })
end

-- Open bar menu or launcher over the gap takes the press.
-- Click-through: own strip, screen corners (noblur) and, at rest, the narrow corner layers of the bar's namespace.
local function shell_covers(point, monitor)
    for _, layer in ipairs(hl.get_layers({ monitor = monitor })) do
        local above_windows = layer.layer >= 2
        local click_through = layer.namespace == GUIDE_NAMESPACE
            or layer.namespace == "quickshell-noblur"
            or (layer.namespace == "quickshell" and layer.w < monitor.width / monitor.scale)
        local box = {
            x = { from = layer.x, to = layer.x + layer.w },
            y = { from = layer.y, to = layer.y + layer.h },
        }
        if layer.mapped and above_windows and not click_through and contains(box, point, 0) then return true end
    end
    return false
end

-- Left button action. The press passes on. Hyprland itself starts the border grab.
function stepped_border_resize(button)
    if drag then
        if drag.owner == button then finish_drag() end
        return { ok = true, pass_event = true }
    end
    local cursor = hl.get_cursor_pos()
    local grab = cursor and tiled_grab_at(cursor)
    if not grab then
        return { ok = true, pass_event = true }
    end
    local covered = shell_covers(cursor, grab.monitor)
    if not covered and is_on_gliding_border(grab.grabbed, cursor) then
        return stepped_resize(button)
    end
    if covered or not is_on_border(grab.grabbed, cursor) then
        block_native_border_grab()
        return { ok = true, pass_event = true }
    end
    start_drag(button, grab)
    return { ok = true, pass_event = true, request_release = true }
end

-- quickshell fades the strip itself.
hl.layer_rule({ match = { namespace = GUIDE_NAMESPACE }, no_anim = true })
