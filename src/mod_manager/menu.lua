local store = require("src.mod_manager.store")
local platform = require("src.mod_manager.platform")
local state = {}
local page_size = 5

local text = {
	en = {
		title = "Mods", back = "Back", import = "Choose ZIP…", apply = "Apply and restart",
		drop = "Drop a mod ZIP here to import it.", empty = "No mods installed.",
		on = "Enabled", off = "Disabled", enable = "Will enable", disable = "Will disable",
		conflict = "File conflict", imported = "Ready to import", pending = "Pending changes: %d",
		restart = "Restart game?", restart_message = "Restart the game to apply the selected changes.",
		trust = "Only import Lua mods from authors you trust.", restart_yes = "Restart",
		cancel = "Cancel", discard = "Discard changes?", discard_yes = "Discard",
		discard_message = "The pending changes will be lost.",
		bad_zip = "Use a ZIP with one valid Lua file at its game path under src/.",
		taken = "A mod already uses this path.", read_error = "Could not open the ZIP.",
		write_error = "Could not apply the changes. The list was refreshed.",
	},
	ru = {
		title = "Моды", back = "Назад", import = "Выбрать ZIP…", apply = "Применить и перезапустить",
		drop = "Перетащи сюда ZIP с модом.", empty = "Моды пока не установлены.",
		on = "Включён", off = "Выключен", enable = "Включится", disable = "Выключится",
		conflict = "Конфликт файлов", imported = "Готов к импорту", pending = "Изменения: %d",
		restart = "Перезапустить игру?", restart_message = "Для применения изменений нужно перезапустить игру.",
		trust = "Импортируй Lua-моды только от авторов, которым доверяешь.", restart_yes = "Перезапуск",
		cancel = "Отмена", discard = "Сбросить изменения?", discard_yes = "Сбросить",
		discard_message = "Изменения в списке будут сброшены.",
		bad_zip = "Нужен ZIP с одним Lua-файлом по его игровому пути внутри src/.",
		taken = "Другой мод уже занимает этот путь.", read_error = "Не удалось открыть ZIP.",
		write_error = "Не удалось применить изменения. Список обновлён.",
	},
}

local function words()
	return text[require("locale").get_code()] or text.en
end

function state.label()
	return words().title
end

local function label(value, x, y, width, size, align)
	display:set_font("ui", size)
	display:print_shadowed(value, x, y, width, align)
end

local function file_label(value, x, y, width, size)
	display:set_font("ui", size)
	local font = lg.getFont()
	local limit = width * display.print_scale
	if font:getWidth(value) > limit then
		local suffix = "…"
		repeat
			value = value:sub(2)
		until value == "" or font:getWidth(suffix .. value) <= limit
		value = suffix .. value
	end
	display:print_shadowed(value, x, y, width)
end

local function button(state, args)
	return state.k:add_from_system("ui", {
		click_type = "rect",
		order = 1,
		pos = vec2(args.x, args.y),
		size = vec2(args.width, args.height or 30),
		keyboard_button = args.key,
		gamepad_button = args.pad,
		suppress_gamepad_button_draw = true,
		click = function()
			if not state.k.busy_are_you_sure then args.click() end
		end,
		draw = function(self)
			local w, h = self.size:unpack()
			if self.hovered or self.system.gamepad_focus == self and input.mode == "gamepad" then
				lg.setColor(0.29, 0.14, 0.32, 1)
			else
				lg.setColor(0.15, 0.09, 0.22, 1)
			end
			lg.rectangle("fill", 0, 0, w, h, 3)
			lg.setColor(0.54, 0.36, 0.67, 1)
			lg.rectangle("line", 0, 0, w, h, 3)
			lg.setColor(1, 1, 1, 1)
			args.draw(w, h)
		end,
	})
end

local function text_button(state, value, x, y, width, click, key, pad)
	return button(state, {
		x = x, y = y, width = width, click = click, key = key, pad = pad,
		draw = function(w, h) label(value, 0, (h - 15) / 2, w, 15, "center") end,
	})
end

function state:count_pending()
	local count, imported = 0, false
	for _, entry in pairs(self.entries) do
		if store.changed(entry) then count = count + 1 end
		if entry.source then imported = true end
	end
	return count, imported
end

function state:import_zip(bytes)
	if self.k.busy_are_you_sure then return end
	local entry, reason = store.import_zip(bytes, self.entries)
	if not entry then
		self.status = reason == "conflict" and "taken" or "bad_zip"
		return
	end
	self.entries[entry.path] = entry
	self.status = nil
	self.focus = entry.path
	self.rebuild = true
end

function state:pick_zip()
	local ok, bytes = pcall(platform.choose_zip, store.zip_limit)
	if not ok then
		print("Mod Manager import: " .. tostring(bytes))
		self.status = "read_error"
	elseif bytes then
		self:import_zip(bytes)
	end
end

function state:request_back()
	if self.k.busy_are_you_sure then return end
	if self:count_pending() == 0 then
		self.target = "title"
		return
	end
	local l = words()
	require("src.are_you_sure")(self.k)({
		title = l.discard, message = l.discard_message, no = l.cancel, yes = l.discard_yes,
		effect = function() self.target = "title" end,
	})
end

function state:request_apply()
	if self.k.busy_are_you_sure then return end
	local count, imported = self:count_pending()
	if count == 0 then return end
	local l = words()
	require("src.are_you_sure")(self.k)({
		title = l.restart, no = l.cancel, yes = l.restart_yes,
		message = l.restart_message .. (imported and ("\n\n" .. l.trust) or ""),
		effect = function()
			local ok, problem = store.apply(self.entries)
			if ok then
				love.event.quit("restart")
			else
				print("Mod Manager apply: " .. tostring(problem))
				self.entries = store.scan()
				self.status = "write_error"
				self.rebuild = true
			end
		end,
	})
end

function state:build()
	local l = words()
	local w, h = display:dimensions_scaled()
	self.width, self.height = w, h
	self.camera = require("src.camera")()
	self.k = soup.kernel()
		:add_system("ui", require("src.systems.ui")({camera = self.camera}))
		:add_system("async", require("src.systems.async")({}))
	self.k.camera = self.camera
	self.k.state = self
	self.k:add(require("src.gamepad_cursor")())

	local width = math.min(w - 64, 680)
	local left = (w - width) / 2
	local row_height = math.min(50, (h - 188) / page_size - 5)
	local rows = {}
	for _, entry in pairs(self.entries) do rows[#rows + 1] = entry end
	table.sort(rows, function(a, b) return a.path < b.path end)
	self.pages = math.max(1, math.ceil(#rows / page_size))
	for index, entry in ipairs(rows) do
		if entry.path == self.focus then self.page = math.ceil(index / page_size) end
	end
	self.page = math.clamp(self.page, 1, self.pages)
	local first = (self.page - 1) * page_size + 1
	local nav, focus = {}, nil
	local function add(control)
		nav[#nav + 1] = control
		return control
	end

	self.back = add(text_button(self, l.back, left, 32, 100, function() self:request_back() end, "escape", "b"))
	if platform.choose_zip then
		add(text_button(self, l.import, left + width - 150, 32, 150, function() self:pick_zip() end, "i"))
	end
	for index = first, math.min(#rows, first + page_size - 1) do
		local entry = rows[index]
		local conflicted = entry.active and entry.stored
		local row = add(button(self, {
			x = left, y = 115 + (index - first) * (row_height + 5), width = width, height = row_height,
			click = function()
				if conflicted then return end
				entry.wanted = not entry.wanted
				self.focus = entry.path
				self.status = nil
				self.rebuild = true
			end,
			draw = function(rw, rh)
				local value = entry.wanted and l.on or l.off
				if conflicted then
					value = l.conflict
				elseif entry.source and entry.wanted then
					value = l.imported
				elseif store.changed(entry) then
					value = entry.wanted and l.enable or l.disable
				end
				file_label(entry.name, 12, rh / 2 - 17, rw - 182, 16)
				lg.setColor(0.77, 0.72, 0.84, 1)
				file_label(entry.path, 12, rh / 2 + 2, rw - 182, 12)
				lg.setColor(entry.wanted and 0.75 or 0.94, entry.wanted and 1 or 0.74, 0.86, 1)
				label(value, rw - 174, rh / 2 - 7, 158, 15, "right")
			end,
		}))
		if self.focus == entry.path then focus = row end
	end

	local function go_page(delta)
		self.page = math.clamp(self.page + delta, 1, self.pages)
		self.focus = nil
		self.rebuild = true
	end
	if self.page > 1 then add(text_button(self, "<", left, h - 68, 42, function() go_page(-1) end, "pageup")) end
	if self.page < self.pages then add(text_button(self, ">", left + 78, h - 68, 42, function() go_page(1) end, "pagedown")) end
	if self:count_pending() > 0 then
		add(text_button(self, l.apply, left + width - 280, h - 68, 280,
			function() self:request_apply() end))
	end
	for index, item in ipairs(nav) do
		item.nav_up = nav[index - 1] or nav[#nav]
		item.nav_down = nav[index + 1] or nav[1]
		item.nav_left, item.nav_right = item.nav_up, item.nav_down
	end
	self.k.systems.ui:focus(focus or self.back)

	self.k:add_from_system("ui", {draw = function()
		lg.setColor(0.075, 0.045, 0.11, 1)
		lg.rectangle("fill", 0, 0, w, h)
		lg.setColor(1, 1, 1, 1)
		display:set_font("title", 36)
		display:print_shadowed(l.title, 0, 21, w, "center")
		lg.setColor(0.8, 0.74, 0.86, 1)
		label(l.drop, left, 79, width, 15, "left")
		if #rows == 0 then label(l.empty, left, 145, width, 17, "center") end
		if self.pages > 1 then label(("%d/%d"):format(self.page, self.pages), left + 42, h - 61, 36, 13, "center") end
		local pending = self:count_pending()
		if pending > 0 then label(l.pending:format(pending), left + 128, h - 60, width - 414, 13, "left") end
		if self.status then
			lg.setColor(1, 0.76, 0.65, 1)
			label(l[self.status], left, h - 28, width, 14, "left")
		end
	end})
	self.rebuild = false
end

function state:enter()
	screen_transition:fade_in()
	self.entries = store.scan()
	self.page, self.focus, self.status, self.target = 1, nil, nil, nil
	self:build()
	self.previous_drop = love.filedropped
	self.drop_handler = function(file)
		if self.k.busy_are_you_sure then return end
		local ok, bytes = pcall(function()
			assert(file:open("r"))
			return file:read(store.zip_limit + 1)
		end)
		if file:isOpen() then file:close() end
		if ok and bytes then self:import_zip(bytes) else self.status = "read_error" end
	end
	love.filedropped = self.drop_handler
end

function state:exit()
	if love.filedropped == self.drop_handler then love.filedropped = self.previous_drop end
	self.previous_drop, self.drop_handler, self.entries, self.k = nil, nil, nil, nil
end

function state:update(dt)
	local w, h = display:dimensions_scaled()
	if not self.k.busy_are_you_sure and (self.rebuild or w ~= self.width or h ~= self.height) then self:build() end
	self.back.suppress_button = self.k.busy_are_you_sure
	self.k:update(dt)
	return self.target
end

function state:draw()
	self.camera:push()
	self.k:draw()
end

return state
