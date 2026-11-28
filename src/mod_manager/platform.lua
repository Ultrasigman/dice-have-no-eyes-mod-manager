local platform = {move = os.rename}

if jit.os ~= "Windows" then return platform end

local ffi = require("ffi")
local kernel = ffi.load("kernel32")
local dialogs = ffi.load("comdlg32")
local user = ffi.load("user32")
local files = ffi.load("msvcrt")

ffi.cdef[[
typedef struct {
	uint32_t size;
	void *owner, *instance;
	const uint16_t *filter;
	uint16_t *custom_filter;
	uint32_t custom_filter_size, filter_index;
	uint16_t *file;
	uint32_t file_size;
	uint16_t *file_title;
	uint32_t file_title_size;
	const uint16_t *directory, *title;
	uint32_t flags;
	uint16_t file_offset, extension_offset;
	const uint16_t *default_extension;
	intptr_t user_data;
	void *hook;
	const uint16_t *template_name;
	void *reserved;
	uint32_t reserved_size, extended_flags;
} DHNE_OpenFileName;

int __stdcall MultiByteToWideChar(unsigned int, uint32_t, const char *, int, uint16_t *, int);
int __stdcall MoveFileW(const uint16_t *, const uint16_t *);
uint32_t __stdcall GetLastError(void);
void *__stdcall GetActiveWindow(void);
int __stdcall GetOpenFileNameW(DHNE_OpenFileName *);
uint32_t __stdcall CommDlgExtendedError(void);
void *_wfopen(const uint16_t *, const uint16_t *);
size_t fread(void *, size_t, size_t, void *);
int ferror(void *);
int fclose(void *);
]]

local function wide(value)
	local length = kernel.MultiByteToWideChar(65001, 8, value, #value, nil, 0)
	assert(length > 0, "invalid UTF-8 path")
	local buffer = ffi.new("uint16_t[?]", length + 1)
	assert(kernel.MultiByteToWideChar(65001, 8, value, #value, buffer, length) == length)
	return buffer
end

function platform.move(from, to)
	if kernel.MoveFileW(wide(from), wide(to)) ~= 0 then return true end
	return nil, "Windows error " .. tonumber(kernel.GetLastError())
end

function platform.choose_zip(limit)
	local path = ffi.new("uint16_t[32768]")
	local filter = wide("ZIP (*.zip)\0*.zip\0")
	local dialog = ffi.new("DHNE_OpenFileName")
	dialog.size = ffi.sizeof(dialog)
	dialog.owner = user.GetActiveWindow()
	dialog.filter = filter
	dialog.filter_index = 1
	dialog.file = path
	dialog.file_size = ffi.sizeof(path) / 2
	-- Explorer dialog, existing file/path, keep working directory.
	dialog.flags = 0x00080000 + 0x00001000 + 0x00000800 + 0x00000008
	if dialogs.GetOpenFileNameW(dialog) == 0 then
		local code = tonumber(dialogs.CommDlgExtendedError())
		assert(code == 0, "file dialog error " .. code)
		return
	end
	local file = files._wfopen(path, wide("rb"))
	assert(file ~= nil, "could not open ZIP")
	local buffer = ffi.new("char[?]", limit + 1)
	local length = tonumber(files.fread(buffer, 1, limit + 1, file))
	local failed = files.ferror(file) ~= 0
	files.fclose(file)
	assert(not failed, "could not read ZIP")
	return ffi.string(buffer, length)
end

return platform
