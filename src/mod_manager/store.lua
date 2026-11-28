local fs = love.filesystem
local platform = require("src.mod_manager.platform")
local store = {zip_limit = 4 * 1024 * 1024}
local lua_limit = 2 * 1024 * 1024
local disabled = "mod-manager/disabled/"
local zip_mount = "mod-manager/import-view"

local known = {
	["src/game_state.lua"] = {"Animation Speed", "-- Animation Speed for Dice Have No Eyes."},
	["src/states/controls.lua"] = {"Roll Selected", "-- Roll Selected for Dice Have No Eyes."},
	["src/states/unlock.lua"] = {"Star Guts Pool", "-- Star Guts Pool for Dice Have No Eyes"},
}

local reserved = {con = true, prn = true, aux = true, nul = true}

local function valid_path(path)
	if #path > 180 or not path:match("^src/[%l%d_/-]+%.lua$") or path:find("//", 1, true)
		or path:find("/%.lua$") or path == "src/states/title.lua" or path:match("^src/mod_manager/")
	then
		return false
	end
	for name in path:sub(1, -5):gmatch("[^/]+") do
		if reserved[name] or name:match("^com[1-9]$") or name:match("^lpt[1-9]$") then return false end
	end
	return true
end

local function is_local(path)
	local origin = fs.getRealDirectory(path)
	if not origin then return false end
	local function normalize(value)
		return (value:gsub("\\", "/"):gsub("/+$", ""))
	end
	return normalize(origin) == normalize(fs.getSaveDirectory())
end

local function stamp(path)
	if not is_local(path) then return end
	local info = fs.getInfo(path)
	if not info then return end
	if info.type ~= "file" then return info.type end
	return info.size .. ":" .. info.modtime
end

local function walk(root, visit)
	for _, basename in ipairs(fs.getDirectoryItems(root)) do
		local path = root .. "/" .. basename
		local info = fs.getInfo(path)
		if info then
			if info.type == "directory" then
				walk(path, visit)
			else
				visit(path, info)
			end
		end
	end
end

local function name_of(path, prefix)
	local expected = known[path]
	if expected and prefix and prefix:sub(1, #expected[2]) == expected[2] then return expected[1] end
	return path:match("[^/]+$")
end

local function scan_entry(entries, path, active)
	if not valid_path(path) then return end
	local location = (active and "" or disabled) .. path
	if not is_local(location) then return end
	local entry = entries[path] or {path = path}
	entry.name = name_of(path, fs.read(location, 96))
	entry[active and "active" or "stored"] = stamp(location)
	entry.wanted = entry.active ~= nil
	entries[path] = entry
end

function store.scan()
	local entries = {}
	walk("src", function(path, info)
		if info.type == "file" then scan_entry(entries, path, true) end
	end)
	walk(disabled .. "src", function(path, info)
		if info.type == "file" then scan_entry(entries, path:sub(#disabled + 1), false) end
	end)
	return entries
end

local function import_archive(bytes, entries, repository)
	if type(bytes) ~= "string" or #bytes < 22 or #bytes > store.zip_limit or fs.getInfo(zip_mount) then
		return nil, "bad_zip"
	end
	local data = fs.newFileData(bytes, "dice-mod-manager-import.zip")
	if not fs.mount(data, zip_mount, true) then return nil, "bad_zip" end
	local ok, entry, problem = pcall(function()
		local root, search = zip_mount, zip_mount
		if repository then
			if bytes:sub(1, 4) ~= "PK\3\4" then return nil, "github_layout" end
			local roots = fs.getDirectoryItems(zip_mount)
			if #roots ~= 1 or not fs.getInfo(zip_mount .. "/" .. roots[1], "directory") then
				return nil, "github_layout"
			end
			root = zip_mount .. "/" .. roots[1]
			search = root .. "/src"
		end
		local path, source
		walk(search, function(file, info)
			local relative = file:sub(#root + 2)
			assert(not path and info.type == "file" and valid_path(relative), "invalid ZIP layout")
			assert(info.size > 0 and info.size <= lua_limit, "invalid Lua file size")
			path = relative
			source = assert(fs.read(file, lua_limit + 1))
			assert(#source == info.size, "incomplete ZIP entry")
		end)
		if not source or source:byte(1) == 27 or not loadstring(source, "@" .. path) then return nil, "bad_zip" end
		if entries[path] or stamp(path) or stamp(disabled .. path) then return nil, "conflict" end
		if repository then
			local _, build = ("\n" .. source):match("\n[ \t]*local[ \t]+supported_build[ \t]*=[ \t]*(['\"])([%w%.%-]+)%1")
			if build and build ~= BUILD_ID then return nil, "github_build" end
		end
		return {path = path, name = name_of(path, source), source = source, wanted = true}
	end)
	local unmounted = fs.unmount(data)
	if not ok or not unmounted then return nil, "bad_zip" end
	return entry, problem
end

function store.import_zip(bytes, entries)
	return import_archive(bytes, entries, false)
end

function store.import_repository(bytes, entries)
	local entry, reason = import_archive(bytes, entries, true)
	return entry, reason == "bad_zip" and "github_layout" or reason
end

function store.changed(entry)
	return entry.removing or entry.source ~= nil or entry.wanted ~= (entry.active ~= nil)
end

local function move(from, to)
	local profile = fs.getSaveDirectory() .. "/"
	assert(not stamp(to), "destination already exists: " .. to)
	assert(fs.createDirectory(assert(to:match("^(.+)/[^/]+$"))))
	local ok, reason = platform.move(profile .. from, profile .. to)
	assert(ok, to .. " — " .. tostring(reason))
end

local function staging_path()
	assert(fs.createDirectory("mod-manager/staging"))
	local path = ("mod-manager/staging/%d-%d.tmp"):format(os.time(), love.math.random(0, 999999999))
	assert(not fs.getInfo(path), path)
	return path
end

function store.apply(entries)
	local pending = {}
	for _, entry in pairs(entries) do
		if store.changed(entry) then pending[#pending + 1] = entry end
	end
	table.sort(pending, function(a, b) return a.path < b.path end)
	local moved, temporary, deletions = {}, {}, {}
	local ok, reason = pcall(function()
		for _, entry in ipairs(pending) do
			assert(not (entry.active and entry.stored), entry.path)
			assert(stamp(entry.path) == entry.active and stamp(disabled .. entry.path) == entry.stored,
				"mod files changed: " .. entry.path)
		end
		for _, entry in ipairs(pending) do
			local from = entry.active and entry.path or disabled .. entry.path
			local to = entry.wanted and entry.path or disabled .. entry.path
			if entry.removing then
				to = staging_path()
				deletions[#deletions + 1] = to
			elseif entry.source then
				from = staging_path()
				temporary[#temporary + 1] = from
				assert(fs.write(from, entry.source))
			end
			move(from, to)
			moved[#moved + 1] = {from = from, to = to}
		end
	end)
	if not ok then
		for index = #moved, 1, -1 do
			local operation = moved[index]
			local restored, err = pcall(move, operation.to, operation.from)
			if not restored then reason = tostring(reason) .. "\n" .. tostring(err) end
		end
	else
		for _, path in ipairs(deletions) do
			if not fs.remove(path) then print("Mod Manager could not remove staged file " .. path) end
		end
	end
	for _, path in ipairs(temporary) do fs.remove(path) end
	return ok, reason
end

return store
