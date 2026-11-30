local github = {
	url_limit = 256,
	manager_repository = "Ultrasigman/dice-have-no-eyes-mod-manager",
}

function github.repository(url)
	if type(url) ~= "string" or #url > github.url_limit then return end
	local link = url:match("^([^?#]*)")
	local host, owner, repo = link:match("^%s*https://([^/]+)/([A-Za-z0-9%-]+)/([A-Za-z0-9_.%-]+)/?%s*$")
	if not host or host:lower() ~= "github.com" or #owner > 39 then return end
	repo = repo:gsub("%.git$", "")
	if #repo == 0 or #repo > 100 or repo == "." or repo == ".." then return end
	return owner .. "/" .. repo
end

function github.valid_tag(tag)
	return type(tag) == "string" and #tag <= 64 and tag ~= "." and tag ~= ".." and tag:match("^[A-Za-z0-9_.%-]+$") ~= nil
end

function github.compare_versions(current, latest)
	local a, b, c = current:match("^v?(%d+)%.(%d+)%.(%d+)$")
	local x, y, z = latest:match("^v?(%d+)%.(%d+)%.(%d+)$")
	if not a or not x then return end
	local before, after = {a, b, c}, {x, y, z}
	for index = 1, 3 do
		local left = before[index]:gsub("^0+", "")
		local right = after[index]:gsub("^0+", "")
		if #left ~= #right then return #left < #right and -1 or 1 end
		if left ~= right then return left < right and -1 or 1 end
	end
	return 0
end

local function release_zip(repository, release)
	if type(release) ~= "table" or type(release.assets) ~= "table" then return end
	local tag = release.tag_name
	if not github.valid_tag(tag) then return end
	local selected
	for _, asset in ipairs(release.assets) do
		if type(asset) == "table" and asset.state == "uploaded" and type(asset.name) == "string"
			and asset.name:lower():match("%.zip$")
		then
			if selected then return end
			selected = asset
		end
	end
	if not selected or not selected.name:match("^[A-Za-z0-9_.%-]+$") then return end
	if repository == github.manager_repository and selected.name ~= "Mod-Manager-" .. tag .. ".zip" then return end
	local url = selected.browser_download_url
	if type(url) ~= "string" then return end
	local repo, path = url:match("^https://github%.com/([^/]+/[^/]+)(/releases/download/.+)$")
	if not repo or repo:lower() ~= repository:lower() or path ~= "/releases/download/" .. tag .. "/" .. selected.name then
		return
	end
	return {tag = tag, path = "/" .. repo .. path, size = selected.size, digest = selected.digest}
end

local function fetch(operation, input, limit)
	local ffi = require("ffi")
	local json = require("src.mod_manager.json")
	require("love.timer")
	require("love.data")
	local http = ffi.load("winhttp")
	local kernel = ffi.load("kernel32")
	ffi.cdef[[
	void *__stdcall WinHttpOpen(const uint16_t *, uint32_t, const uint16_t *, const uint16_t *, uint32_t);
	void *__stdcall WinHttpConnect(void *, const uint16_t *, uint16_t, uint32_t);
	void *__stdcall WinHttpOpenRequest(void *, const uint16_t *, const uint16_t *, const uint16_t *,
		const uint16_t *, const uint16_t **, uint32_t);
	int __stdcall WinHttpSetTimeouts(void *, int, int, int, int);
	int __stdcall WinHttpSetOption(void *, uint32_t, void *, uint32_t);
	int __stdcall WinHttpSendRequest(void *, const uint16_t *, uint32_t, void *, uint32_t, uint32_t, uintptr_t);
	int __stdcall WinHttpReceiveResponse(void *, void *);
	int __stdcall WinHttpQueryHeaders(void *, uint32_t, const uint16_t *, void *, uint32_t *, uint32_t *);
	int __stdcall WinHttpReadData(void *, void *, uint32_t, uint32_t *);
	int __stdcall WinHttpCloseHandle(void *);
	uint32_t __stdcall GetLastError(void);
	]]

	local function wide_ascii(value)
		local buffer = ffi.new("uint16_t[?]", #value + 1)
		for index = 1, #value do buffer[index - 1] = value:byte(index) end
		return buffer
	end

	local function check(ok)
		if ok then return end
		local code = tonumber(kernel.GetLastError())
		error(code == 12002 and "github_timeout" or ("WinHTTP error " .. code), 0)
	end

	local function with_handle(handle, operation)
		check(handle ~= nil)
		local ok, result, detail, retry_at = pcall(operation, handle)
		http.WinHttpCloseHandle(handle)
		if not ok then error(result, 0) end
		return result, detail, retry_at
	end

	local function response(session, host, path, accept, inspect)
		-- HTTPS with normal system certificate checks. No automatic redirects, cookies or credentials.
		return with_handle(http.WinHttpConnect(session, wide_ascii(host), 443, 0), function(connection)
			local request = http.WinHttpOpenRequest(connection, nil, wide_ascii(path), nil, nil, nil, 0x00800000)
			return with_handle(request, function(handle)
				local features = ffi.new("uint32_t[1]", 0x1 + 0x2 + 0x4)
				check(http.WinHttpSetOption(handle, 63, features, ffi.sizeof(features)) ~= 0)
				local headers = accept and wide_ascii("Accept: " .. accept .. "\r\n") or nil
				check(http.WinHttpSendRequest(handle, headers, headers and 0xffffffff or 0, nil, 0, 0, 0) ~= 0)
				check(http.WinHttpReceiveResponse(handle, nil) ~= 0)
				local status = ffi.new("uint32_t[1]")
				local size = ffi.new("uint32_t[1]", ffi.sizeof(status))
				check(http.WinHttpQueryHeaders(handle, 0x20000000 + 19, nil, status, size, nil) ~= 0)
				return inspect(tonumber(status[0]), handle)
			end)
		end)
	end

	local function header(request, query, name)
		local buffer = ffi.new("uint16_t[4096]")
		local size = ffi.new("uint32_t[1]", ffi.sizeof(buffer))
		if http.WinHttpQueryHeaders(request, query, name and wide_ascii(name) or nil, buffer, size, nil) == 0 then return end
		local ascii = {}
		for index = 0, tonumber(size[0]) / 2 - 1 do
			if buffer[index] > 127 then return end
			ascii[#ascii + 1] = string.char(buffer[index])
		end
		return table.concat(ascii)
	end

	local function redirect(request)
		local location = header(request, 33)
		if not location then return end
		local host, path = location:match("^https://([a-z%.%-]+)(/[!-~]+)$")
		if host ~= "release-assets.githubusercontent.com" and host ~= "objects.githubusercontent.com" then return end
		if path:find("[#\\]") then return end
		return host, path
	end

	local function problem(status, request)
		if status == 404 or status == 451 then return nil, "github_public" end
		if status == 403 or status == 429 then
			local now = os.time()
			local retry = tonumber(header(request, 65535, "Retry-After"))
			local remaining = header(request, 65535, "X-RateLimit-Remaining")
			local reset = remaining == "0" and tonumber(header(request, 65535, "X-RateLimit-Reset")) or nil
			return nil, "github_limit", math.max(now + (retry or (reset and 1 or 60)), reset or 0)
		end
		if status == 301 then return nil, "github_address" end
		return nil, "github_network"
	end

	local started = love.timer.getTime()
	local function read_body(request, max_bytes, too_large)
		local buffer = ffi.new("char[16384]")
		local received = ffi.new("uint32_t[1]")
		local chunks, total = {}, 0
		while love.timer.getTime() - started < 25 do
			check(http.WinHttpReadData(request, buffer, ffi.sizeof(buffer), received) ~= 0)
			local count = tonumber(received[0])
			if count == 0 then return table.concat(chunks) end
			total = total + count
			if total > max_bytes then return nil, too_large end
			chunks[#chunks + 1] = ffi.string(buffer, count)
		end
		return nil, "github_timeout"
	end

	local function latest(handle, repository)
		local api_path = "/repos/" .. repository
		local api_accept = "application/vnd.github+json"
		local metadata, reason, retry_at = response(handle, "api.github.com", api_path .. "/releases/latest", api_accept,
			function(status, request)
				if status == 404 then return nil, "github_no_release" end
				if status ~= 200 then return problem(status, request) end
				return read_body(request, 1024 * 1024, "github_network")
			end)
		if reason == "github_no_release" then
			return response(handle, "api.github.com", api_path, api_accept, function(status, request)
				if status == 200 then return nil, "github_no_release" end
				return problem(status, request)
			end)
		end
		if not metadata then return nil, reason, retry_at end
		local asset = release_zip(repository, json.decode(metadata))
		if not asset then return nil, "github_release_zip" end
		if type(asset.size) ~= "number" or asset.size < 22 or asset.size % 1 ~= 0 then return nil, "github_layout" end
		if asset.size > limit then return nil, "github_large" end
		if asset.digest == json.null then asset.digest = nil end
		return asset
	end

	local function download(handle, asset)
		local bytes, download_error, retry_at = response(handle, "github.com", asset.path, nil, function(status, request)
			if status == 200 then return read_body(request, limit, "github_large") end
			if status ~= 302 and status ~= 307 then return problem(status, request) end
			local host, location = redirect(request)
			if not host then return nil, "github_network" end
			return response(handle, host, location, nil, function(asset_status, asset_request)
				if asset_status ~= 200 then return problem(asset_status, asset_request) end
				return read_body(asset_request, limit, "github_large")
			end)
		end)
		if not bytes then return nil, download_error, retry_at end
		if #bytes ~= asset.size then return nil, "github_integrity" end
		if asset.digest then
			local actual = love.data.encode("string", "hex", love.data.hash("sha256", bytes))
			if type(asset.digest) ~= "string" or asset.digest:lower() ~= "sha256:" .. actual then
				return nil, "github_integrity"
			end
		end
		return {bytes = bytes, tag = asset.tag}
	end

	local session = http.WinHttpOpen(wide_ascii("Dice-Have-No-Eyes-Mod-Manager"), 1, nil, nil, 0)
	return with_handle(session, function(handle)
		check(http.WinHttpSetTimeouts(handle, 5000, 5000, 5000, 5000) ~= 0)
		if operation == "update" then return download(handle, input) end
		local asset, reason, retry_at = latest(handle, input)
		if not asset or operation == "check" then return asset, reason, retry_at end
		return download(handle, asset)
	end)
end

function github.request(operation, input, limit)
	local ok, release, reason, retry_at = pcall(fetch, operation, input, limit)
	if not ok then
		if release == "github_timeout" then return nil, "github_timeout" end
		print("Mod Manager GitHub: " .. tostring(release))
		return nil, "github_network"
	end
	return release, reason, retry_at
end

return github
