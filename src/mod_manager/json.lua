local utf8 = require("utf8")
local json = {null = {}}
local escapes = {['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t"}

function json.decode(input)
	local position = 1
	local function skip_space()
		local _, last = input:find("^[ \t\r\n]*", position)
		position = last + 1
	end

	local function hex_quad()
		local text = input:sub(position, position + 3)
		assert(text:match("^%x%x%x%x$"), "invalid JSON Unicode escape")
		position = position + 4
		return tonumber(text, 16)
	end

	local function read_string()
		local fragments = {}
		position = position + 1
		while true do
			local special = assert(input:find('[%z\1-\31"\\]', position), "unterminated JSON string")
			fragments[#fragments + 1] = input:sub(position, special - 1)
			local char = input:sub(special, special)
			position = special + 1
			if char == '"' then return table.concat(fragments) end
			assert(char == "\\", "control character in JSON string")
			local escape = input:sub(position, position)
			position = position + 1
			if escape == "u" then
				local code = hex_quad()
				if code >= 0xd800 and code <= 0xdbff then
					assert(input:sub(position, position + 1) == "\\u", "missing JSON low surrogate")
					position = position + 2
					local low = hex_quad()
					assert(low >= 0xdc00 and low <= 0xdfff, "invalid JSON low surrogate")
					code = 0x10000 + (code - 0xd800) * 0x400 + low - 0xdc00
				end
				assert(code < 0xd800 or code > 0xdfff, "unpaired JSON surrogate")
				fragments[#fragments + 1] = utf8.char(code)
			else
				fragments[#fragments + 1] = assert(escapes[escape], "invalid JSON escape")
			end
		end
	end

	local function read_number()
		local start = position
		local integer = assert(input:match("^%-?%d+", position), "invalid JSON number")
		assert(not integer:match("^%-?0%d"), "invalid leading zero in JSON")
		position = position + #integer
		if input:sub(position, position) == "." then
			local fraction = assert(input:match("^%.%d+", position), "invalid JSON fraction")
			position = position + #fraction
		end
		if input:sub(position, position):match("[eE]") then
			local exponent = assert(input:match("^[eE][+%-]?%d+", position), "invalid JSON exponent")
			position = position + #exponent
		end
		return tonumber(input:sub(start, position - 1))
	end

	local literals = {["true"] = true, ["false"] = false, null = json.null}
	local function read_value(depth)
		assert(depth < 48, "too many nested JSON values")
		skip_space()
		local char = input:sub(position, position)
		if char == '"' then return read_string() end
		if char:match("[%d%-]") then return read_number() end
		if char == "{" or char == "[" then
			local value, object = {}, char == "{"
			local close = object and "}" or "]"
			position = position + 1
			skip_space()
			if input:sub(position, position) == close then
				position = position + 1
				return value
			end
			while true do
				local key = #value + 1
				if object then
					assert(input:sub(position, position) == '"', "invalid JSON object key")
					key = read_string()
					assert(value[key] == nil, "duplicate JSON object key")
					skip_space()
					assert(input:sub(position, position) == ":", "missing JSON colon")
					position = position + 1
				end
				value[key] = read_value(depth + 1)
				skip_space()
				local separator = input:sub(position, position)
				position = position + 1
				if separator == close then return value end
				assert(separator == ",", "invalid JSON separator")
				skip_space()
			end
		end
		local literal = input:match("^%l+", position)
		assert(literals[literal] ~= nil, "invalid JSON value")
		position = position + #literal
		return literals[literal]
	end

	local value = read_value(0)
	skip_space()
	assert(position == #input + 1, "trailing JSON data")
	return value
end

return json
