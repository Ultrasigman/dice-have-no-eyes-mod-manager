local github = {url_limit = 256}

function github.repository(url)
	if type(url) ~= "string" or #url > github.url_limit then return end
	local link = url:match("^([^?#]*)")
	local host, owner, repo = link:match("^%s*https://([^/]+)/([A-Za-z0-9%-]+)/([A-Za-z0-9_.%-]+)/?%s*$")
	if not host or host:lower() ~= "github.com" or #owner > 39 then return end
	repo = repo:gsub("%.git$", "")
	if #repo == 0 or #repo > 100 or repo == "." or repo == ".." then return end
	return owner .. "/" .. repo
end

local function fetch(repository, limit)
	local ffi = require("ffi")
	require("love.timer")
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
		if not ok then error("WinHTTP error " .. tonumber(kernel.GetLastError()), 0) end
	end

	local function with_handle(handle, operation)
		check(handle ~= nil)
		local ok, result, detail = pcall(operation, handle)
		http.WinHttpCloseHandle(handle)
		if not ok then error(result, 0) end
		return result, detail
	end

	local function response(session, host, path, inspect)
		-- HTTPS with normal system certificate checks. No automatic redirects, cookies or credentials.
		return with_handle(http.WinHttpConnect(session, wide_ascii(host), 443, 0), function(connection)
			local request = http.WinHttpOpenRequest(connection, nil, wide_ascii(path), nil, nil, nil, 0x00800000)
			return with_handle(request, function(handle)
				local features = ffi.new("uint32_t[1]", 0x1 + 0x2 + 0x4)
				check(http.WinHttpSetOption(handle, 63, features, ffi.sizeof(features)) ~= 0)
				local headers = host == "api.github.com" and wide_ascii("Accept: application/vnd.github+json\r\n") or nil
				check(http.WinHttpSendRequest(handle, headers, headers and 0xffffffff or 0, nil, 0, 0, 0) ~= 0)
				check(http.WinHttpReceiveResponse(handle, nil) ~= 0)
				local status = ffi.new("uint32_t[1]")
				local size = ffi.new("uint32_t[1]", ffi.sizeof(status))
				check(http.WinHttpQueryHeaders(handle, 0x20000000 + 19, nil, status, size, nil) ~= 0)
				return inspect(tonumber(status[0]), handle)
			end)
		end)
	end

	local function problem(status)
		if status == 404 or status == 451 then return "github_public" end
		if status == 403 or status == 429 then return "github_limit" end
		if status == 301 then return "github_address" end
		return "github_network"
	end

	local started = love.timer.getTime()
	local session = http.WinHttpOpen(wide_ascii("Dice-Have-No-Eyes-Mod-Manager"), 1, nil, nil, 0)
	return with_handle(session, function(handle)
		check(http.WinHttpSetTimeouts(handle, 5000, 5000, 5000, 5000) ~= 0)
		local location, reason = response(handle, "api.github.com", "/repos/" .. repository .. "/zipball",
			function(status, request)
				-- GitHub allows this endpoint without authentication only for public resources.
				if status ~= 302 then return nil, problem(status) end
				local buffer = ffi.new("uint16_t[2048]")
				local size = ffi.new("uint32_t[1]", ffi.sizeof(buffer))
				if http.WinHttpQueryHeaders(request, 33, nil, buffer, size, nil) == 0 then return nil, "github_network" end
				local ascii = {}
				for index = 0, tonumber(size[0]) / 2 - 1 do
					if buffer[index] > 127 then return nil, "github_network" end
					ascii[#ascii + 1] = string.char(buffer[index])
				end
				return table.concat(ascii):match("^https://codeload%.github%.com(/[A-Za-z0-9_%%./%-]+)$"), "github_network"
			end)
		if not location then return nil, reason end
		return response(handle, "codeload.github.com", location, function(status, request)
			if status ~= 200 then return nil, problem(status) end
			local buffer = ffi.new("char[16384]")
			local received = ffi.new("uint32_t[1]")
			local chunks, total = {}, 0
			while love.timer.getTime() - started < 25 do
				check(http.WinHttpReadData(request, buffer, ffi.sizeof(buffer), received) ~= 0)
				local count = tonumber(received[0])
				if count == 0 then return table.concat(chunks) end
				total = total + count
				if total > limit then return nil, "github_large" end
				chunks[#chunks + 1] = ffi.string(buffer, count)
			end
			return nil, "github_network"
		end)
	end)
end

function github.download(repository, limit)
	local ok, bytes, reason = pcall(fetch, repository, limit)
	if not ok then
		print("Mod Manager GitHub: " .. tostring(bytes))
		return nil, "github_network"
	end
	return bytes, reason
end

return github
