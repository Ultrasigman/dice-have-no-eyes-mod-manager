local fs = love.filesystem
local utf8 = require("utf8")
local platform = require("src.mod_manager.platform")
local github = require("src.mod_manager.github")
local store = {zip_limit = 4 * 1024 * 1024}
local lua_limit = 2 * 1024 * 1024
local header_limit = 2048
local disabled = "mod-manager/disabled/"
local zip_mount = "mod-manager/import-view"
local manager_title = "src/states/title.lua"
local manager_core = {
	manager_title,
	"src/mod_manager/github.lua",
	"src/mod_manager/json.lua",
	"src/mod_manager/menu.lua",
	"src/mod_manager/platform.lua",
	"src/mod_manager/store.lua",
}

local function release_path(path)
	return "mod-manager/releases/" .. path .. ".txt"
end

local function digest(source)
	return love.data.encode("string", "hex", love.data.hash("sha256", source))
end

local reserved = {con = true, prn = true, aux = true, nul = true}

local function valid_path(path, manager)
	if #path > 180 or not path:match("^src/[%l%d_/-]+%.lua$") or path:find("//", 1, true)
		or path:find("/%.lua$") or (not manager and (path == manager_title or path:match("^src/mod_manager/")))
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

local function installed_digest(path)
	if not is_local(path) then return end
	local source = fs.read(path, lua_limit + 1)
	if source and #source <= lua_limit then return digest(source) end
end

local function read_release(path)
	local text = fs.read(release_path(path), 512)
	if not text then return end
	local repository, tag, hash = text:match("^([^\n]+)\n([^\n]+)\n([0-9a-f]+)\n$")
	if repository and github.repository("https://github.com/" .. repository) == repository
		and github.valid_tag(tag) and #hash == 64
	then
		return {repository = repository, tag = tag, digest = hash}
	end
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

local function valid_name(name)
	return name and name ~= "" and not name:find("%c") and utf8.len(name)
end

local function legacy_name(comment)
	local name = comment:match("^(.-) for Dice Have No Eyes%.?$")
		or comment:match("^(.-) for Dice Have No Eyes [0-9][0-9.]*$")
	if valid_name(name) then return name end

	local slug = comment:match("^dice%-have%-no%-eyes%-([a-z0-9][a-z0-9'%-]*)%.?$")
	if slug then
		return (slug:gsub("%-", " "):gsub("^%l", string.upper):gsub(" %l", string.upper))
	end
end

local function name_of(path, source)
	local header = (source or ""):sub(1, header_limit + 1)
	if #header > header_limit then header = header:match("^(.*)\n") or "" end
	header = header:gsub("^\239\187\191", "")
	local legacy
	for line in (header .. "\n"):gmatch("([^\n]*)\n") do
		line = line:gsub("[ \t\r]+$", "")
		local comment = line:match("^[ \t]*%-%-[ \t]*(.*)$")
		if comment then
			if comment:match("^%[=*%[") then break end
			local name = comment:match("^Mod Name:[ \t]*(.*)$")
			if valid_name(name) then return name end
			legacy = legacy or legacy_name(comment)
		elseif line ~= "" then
			break
		end
	end
	return legacy or path:match("[^/]+$")
end

local function declared_build(source)
	if not source then return end
	local declaration = "[ \t]*local[ \t]+supported_build[ \t]*=[ \t]*(['\"])([%w%.%-]+)%1"
	local _, build = source:match("^" .. declaration)
	if not build then _, build = source:match("\n" .. declaration) end
	return build
end

function store.build_mismatch(entry)
	local build = entry.build
	if entry.source then build = declared_build(entry.source) end
	return build ~= nil and build ~= BUILD_ID
end

local function scan_entry(entries, path, active)
	if not valid_path(path) then return end
	local location = (active and "" or disabled) .. path
	if not is_local(location) then return end
	local entry = entries[path] or {path = path}
	if active or not entry.active then
		local source = fs.read(location, lua_limit + 1)
		entry.name = name_of(path, source)
		entry.build = declared_build(source)
	end
	entry[active and "active" or "stored"] = stamp(location)
	entry.wanted = entry.active ~= nil
	entries[path] = entry
end

local function manager_version(source)
	local tag, suffix = source:match("^%-%- Mod Name: Mod Manager\r?\n%-%- Mod Version: (v%d+%.%d+%.%d+)([^\r\n]*)\r?\n")
	if tag and github.valid_tag(tag) and (suffix == "" or suffix == "-local") then
		return tag, suffix == "-local"
	end
end

local function scan_manager()
	local active = stamp(manager_title)
	if not active then return end
	local source = fs.read(manager_title, lua_limit + 1)
	if not source or #source > lua_limit then return end
	local tag, local_build = manager_version(source)
	if not tag then return end
	return {
		path = manager_title, name = "Mod Manager", manager = true, local_build = local_build,
		active = active, wanted = true, manager_digest = digest(source),
		release = {repository = github.manager_repository, tag = tag},
	}
end

function store.scan()
	local entries = {}
	walk("src", function(path, info)
		if info.type == "file" then scan_entry(entries, path, true) end
	end)
	walk(disabled .. "src", function(path, info)
		if info.type == "file" then scan_entry(entries, path:sub(#disabled + 1), false) end
	end)
	for path, entry in pairs(entries) do
		entry.release_stamp = stamp(release_path(path))
		if entry.release_stamp then
			local release = read_release(path)
			if release and installed_digest(entry.active and path or disabled .. path) == release.digest then
				entry.release = release
			else
				entry.unknown_release = true
			end
		end
	end
	entries[manager_title] = scan_manager()
	return entries
end

local function read_archive(bytes, read)
	if type(bytes) ~= "string" or #bytes < 22 or #bytes > store.zip_limit or fs.getInfo(zip_mount) then
		return nil, "bad_zip"
	end
	local data = fs.newFileData(bytes, "dice-mod-manager-import.zip")
	if not fs.mount(data, zip_mount, true) then return nil, "bad_zip" end
	local ok, entry = pcall(read)
	local unmounted = fs.unmount(data)
	if not ok or not unmounted or not entry then return nil, "bad_zip" end
	return entry
end

local function archive_source(file, info, path)
	assert(info.type == "file" and info.size > 0 and info.size <= lua_limit, "invalid Lua file size")
	local source = assert(fs.read(file, lua_limit + 1))
	assert(#source == info.size and source:byte(1) ~= 27 and loadstring(source, "@" .. path), "invalid Lua source")
	return source
end

local function import_archive(bytes)
	return read_archive(bytes, function()
		local path, source
		walk(zip_mount, function(file, info)
			local relative = file:sub(#zip_mount + 2)
			assert(not path and valid_path(relative), "invalid ZIP layout")
			path = relative
			source = archive_source(file, info, path)
		end)
		if source then return {path = path, name = name_of(path, source), source = source, wanted = true} end
	end)
end

local function new_entry(entry, entries)
	local path = entry.path
	if entries[path] or stamp(path) or stamp(disabled .. path) then return nil, "conflict" end
	entry.release_stamp = stamp(release_path(path))
	return entry
end

function store.import_zip(bytes, entries)
	local entry, reason = import_archive(bytes)
	if not entry then return nil, reason end
	return new_entry(entry, entries)
end

function store.import_release(bytes, entries, repository, tag, replacing)
	if type(bytes) ~= "string" or bytes:sub(1, 4) ~= "PK\3\4" then return nil, "github_layout" end
	if type(repository) ~= "string" or github.repository("https://github.com/" .. repository) ~= repository
		or not github.valid_tag(tag)
	then
		return nil, "github_layout"
	end
	local entry = import_archive(bytes)
	if not entry then return nil, "github_layout" end
	local path = entry.path
	local current = entries[path]
	local release = {repository = repository, tag = tag, digest = digest(entry.source)}
	if replacing and current ~= replacing then return nil, "github_update_path" end
	if current then
		if current.source or current.pending_release or current.removing or (current.active and current.stored) then
			return nil, "conflict"
		end
		local local_digest = installed_digest(current.active and path or disabled .. path)
		if replacing then
			if not current.release or current.release.repository ~= repository or local_digest ~= current.release.digest then
				return nil, "github_changed"
			end
			current.source = entry.source
		elseif current.release or local_digest ~= release.digest then
			return nil, "conflict"
		end
		current.pending_release = release
		return current
	end
	entry.pending_release = release
	return new_entry(entry, entries)
end

function store.import_manager(bytes, entry, tag)
	if not entry.manager or entry.pending_release or not github.valid_tag(tag)
		or github.compare_versions(entry.release.tag, tag) ~= -1
	then
		return nil, "github_version"
	end
	if type(bytes) ~= "string" or bytes:sub(1, 4) ~= "PK\3\4" then return nil, "github_layout" end
	local files = read_archive(bytes, function()
		local sources, size = {}, 0
		walk(zip_mount, function(file, info)
			local path = file:sub(#zip_mount + 2)
			assert((path == manager_title or path:match("^src/mod_manager/[a-z][a-z0-9_]*%.lua$"))
				and valid_path(path, true), "invalid manager path")
			size = size + info.size
			assert(size <= store.zip_limit, "manager ZIP is too large")
			sources[path] = archive_source(file, info, path)
		end)
		for _, path in ipairs(manager_core) do assert(sources[path], "missing manager file: " .. path) end
		local version, local_build = manager_version(sources[manager_title])
		assert(version == tag and not local_build, "manager version does not match the release")
		return sources
	end)
	if not files then return nil, "github_layout" end
	if installed_digest(manager_title) ~= entry.manager_digest then return nil, "github_changed" end

	local before, paths = {}, {}
	for path in pairs(files) do
		local hash = installed_digest(path)
		if not hash and stamp(path) then return nil, "github_changed" end
		before[path] = hash or false
		paths[#paths + 1] = path
	end
	table.sort(paths)
	entry.manager_update = {files = files, before = before, paths = paths}
	entry.pending_release = {tag = tag}
	return entry
end

function store.changed(entry)
	return entry.removing or entry.source ~= nil or entry.pending_release ~= nil or entry.wanted ~= (entry.active ~= nil)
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
		if not entry.manager and store.changed(entry) then pending[#pending + 1] = entry end
	end
	local manager = entries[manager_title]
	local update = manager and manager.manager_update
	table.sort(pending, function(a, b) return a.path < b.path end)
	local moved, temporary, deletions = {}, {}, {}
	local function relocate(from, to)
		move(from, to)
		moved[#moved + 1] = {from = from, to = to}
	end
	local function stash(from)
		local to = staging_path()
		relocate(from, to)
		deletions[#deletions + 1] = to
	end
	local function write(from_bytes, to)
		local from = staging_path()
		temporary[#temporary + 1] = from
		assert(fs.write(from, from_bytes))
		relocate(from, to)
	end
	local ok, reason = pcall(function()
		if update then
			for _, path in ipairs(update.paths) do
				local before = update.before[path]
				assert((before and installed_digest(path) == before) or (not before and not stamp(path)),
					"manager file changed: " .. path)
			end
		end
		for _, entry in ipairs(pending) do
			assert(not (entry.active and entry.stored), entry.path)
			assert(stamp(entry.path) == entry.active and stamp(disabled .. entry.path) == entry.stored,
				"mod files changed: " .. entry.path)
			assert(stamp(release_path(entry.path)) == entry.release_stamp, "release record changed: " .. entry.path)
			if entry.pending_release and (entry.active or entry.stored) then
				local from = entry.active and entry.path or disabled .. entry.path
				local expected = entry.release or entry.pending_release
				assert(installed_digest(from) == expected.digest, "mod contents changed: " .. entry.path)
			end
		end
		for _, entry in ipairs(pending) do
			local from = entry.active and entry.path or disabled .. entry.path
			local to = entry.wanted and entry.path or disabled .. entry.path
			if entry.removing then
				stash(from)
			elseif entry.source then
				if entry.active or entry.stored then stash(from) end
				write(entry.source, to)
			elseif from ~= to then
				relocate(from, to)
			end
			local record = release_path(entry.path)
			if entry.release_stamp and (entry.removing or entry.source or entry.pending_release) then
				stash(record)
			end
			if entry.pending_release and not entry.removing then
				local origin = entry.pending_release
				write(("%s\n%s\n%s\n"):format(origin.repository, origin.tag, origin.digest), record)
			end
		end
		if update then
			for _, path in ipairs(update.paths) do
				if update.before[path] then stash(path) end
				write(update.files[path], path)
			end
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
