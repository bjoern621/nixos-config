-- Sort keys save order of current folder. Folder gets it back on every visit, also after restart.
-- Folders without saved order take default from yazi.toml.
-- Yazi keeps one order per tab, applies it to every folder and forgets it on quit.

local STATE_DIR = (os.getenv("XDG_STATE_HOME") or os.getenv("HOME") .. "/.local/state") .. "/yazi"
local STATE_FILE = STATE_DIR .. "/folder-sort"

-- One entry: "<by> <reverse> <folder>", closed by NUL and newline, since folder names may contain newlines.
local ENTRY_FORMAT = "%s %s %s\0\n"
local ENTRY_PATTERN = "(%l+) (%l+) ([^\0]+)\0\n"

-- Reads file on each call, so open yazi windows share orders.
local function load_orders()
	local orders = {}
	local file = io.open(STATE_FILE, "rb")
	if not file then
		return orders
	end
	for by, reverse, folder in file:read("a"):gmatch(ENTRY_PATTERN) do
		orders[folder] = { by = by, reverse = reverse == "true" }
	end
	file:close()
	return orders
end

local function save_orders(orders)
	local entries = {}
	for folder, order in pairs(orders) do
		entries[#entries + 1] = ENTRY_FORMAT:format(order.by, order.reverse, folder)
	end

	-- Rename swaps file in one step, so other windows never read half of it.
	local temp_path = STATE_FILE .. ".tmp"
	local file = io.open(temp_path, "wb")
	if not file then
		-- Yazi creates STATE_DIR on its first quit.
		os.execute(("mkdir -p '%s'"):format(STATE_DIR))
		file = assert(io.open(temp_path, "wb"))
	end
	file:write(table.concat(entries))
	file:close()
	assert(os.rename(temp_path, STATE_FILE))
end

local function default_order()
	return { by = rt.mgr.sort_by, reverse = rt.mgr.sort_reverse }
end

-- Search results share order of searched folder.
local function current_folder()
	local cwd = cx.active.current.cwd
	return tostring(cwd.spec.is_search and cwd.path or cwd)
end

local function current_order()
	return load_orders()[current_folder()] or default_order()
end

local function remember(form)
	local pref, default = cx.active.pref, default_order()
	local order = { by = form.by or pref.sort_by, reverse = form.reverse }
	if order.reverse == nil then
		order.reverse = pref.sort_reverse
	end

	local is_default = order.by == default.by and order.reverse == default.reverse
	local orders = load_orders()
	orders[current_folder()] = not is_default and order or nil
	save_orders(orders)
	return form
end

local function apply(form)
	local order = current_order()
	form.by, form.reverse = order.by, order.reverse
	return form
end

local function setup()
	ps.sub("key-sort", remember)
	-- Fires on folder change and on file updates, before yazi sorts.
	ps.sub("ind-sort", apply)
	-- ind-sort of a background tab sees folder of active tab.
	-- Switching to that tab sorts it again.
	ps.sub("tab", function() ya.emit("sort", current_order()) end)
end

return { setup = setup }
