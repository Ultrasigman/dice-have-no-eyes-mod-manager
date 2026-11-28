local store = require("src.mod_manager.store")
local platform = require("src.mod_manager.platform")
local github = require("src.mod_manager.github")
local state = {}
local page_size = 5

local text = {
	en = {
		title = "Mods", back = "Back", import = "Choose ZIP…", apply = "Apply and restart",
		drop = "Drop a mod ZIP here to import it.", empty = "No mods installed.",
		on = "Enabled", off = "Disabled", enable = "Will enable", disable = "Will disable",
		undo = "Undo", removing = "Will remove", remove_count = "Mods to remove — %d.",
		conflict = "File conflict", imported = "Ready to import", pending = "Pending changes: %d",
		restart = "Restart game?", restart_message = "Restart the game to apply the selected changes.",
		trust = "Only import Lua mods from authors you trust.", restart_yes = "Restart",
		cancel = "Cancel", discard = "Discard changes?", discard_yes = "Discard",
		discard_message = "The pending changes will be lost.",
		bad_zip = "Use a ZIP with one valid Lua file at its game path under src/.",
		taken = "A mod already uses this path.", read_error = "Could not open the ZIP.",
		write_error = "Could not apply the changes. The list was refreshed.",
		github = "Import from GitHub…", github_link = "Public GitHub repository URL",
		github_paste = "Paste", github_check = "Check and import", github_checking = "Checking the latest release…",
		github_wait = "Wait for the previous check to finish.",
		github_address = "Enter a repository URL such as https://github.com/owner/repository.",
		github_network = "Could not download the release from GitHub.",
		github_public = "The repository or release is private or unavailable.",
		github_no_release = "This repository has no published release.",
		github_release_zip = "The latest release must have one attached installation ZIP.",
		github_limit = "GitHub denied the request or reached its rate limit. Try again later.",
		github_large = "The release ZIP exceeds 4 MiB.",
		github_layout = "The release ZIP must contain one Lua source file at its game path under src/.",
		github_integrity = "The downloaded ZIP does not match the published release file.",
		github_build = "The mod declares a different game build.",
		github_ready = "Release verified. Apply and restart to install it.",
	},
	ru = {
		title = "Моды", back = "Назад", import = "Выбрать ZIP…", apply = "Применить и перезапустить",
		drop = "Перетащи сюда ZIP с модом.", empty = "Моды пока не установлены.",
		on = "Включён", off = "Выключен", enable = "Включится", disable = "Выключится",
		undo = "Отменить", removing = "Будет удалён", remove_count = "Файлы модов к удалению — %d.",
		conflict = "Конфликт файлов", imported = "Готов к импорту", pending = "Изменения: %d",
		restart = "Перезапустить игру?", restart_message = "Для применения изменений нужно перезапустить игру.",
		trust = "Импортируй Lua-моды только от авторов, которым доверяешь.", restart_yes = "Перезапуск",
		cancel = "Отмена", discard = "Сбросить изменения?", discard_yes = "Сбросить",
		discard_message = "Изменения в списке будут сброшены.",
		bad_zip = "Нужен ZIP с одним Lua-файлом по его игровому пути внутри src/.",
		taken = "Другой мод уже занимает этот путь.", read_error = "Не удалось открыть ZIP.",
		write_error = "Не удалось применить изменения. Список обновлён.",
		github = "Импорт из GitHub…", github_link = "Ссылка на публичный репозиторий GitHub",
		github_paste = "Вставить", github_check = "Проверить и импортировать", github_checking = "Проверяем последний релиз…",
		github_wait = "Дождись окончания предыдущей проверки.",
		github_address = "Введи ссылку вида https://github.com/владелец/репозиторий.",
		github_network = "Не удалось скачать релиз с GitHub.",
		github_public = "Репозиторий или релиз закрыт или недоступен.",
		github_no_release = "В этом репозитории пока нет опубликованного релиза.",
		github_release_zip = "К последнему релизу должен быть прикреплён один установочный ZIP.",
		github_limit = "GitHub отклонил запрос или исчерпан лимит. Попробуй позже.",
		github_large = "ZIP релиза больше 4 МиБ.",
		github_layout = "В ZIP релиза нужен один исходный Lua-файл по игровому пути внутри src/.",
		github_integrity = "Скачанный ZIP не совпадает с опубликованным файлом релиза.",
		github_build = "Мод рассчитан на другую сборку игры.",
		github_ready = "Релиз проверен. Примени изменения и перезапусти игру, чтобы установить его.",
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

local function draw_trash(w, h)
	local x, y = w / 2, h / 2
	lg.push("all")
	lg.setColor(1, 0.78, 0.82, 1)
	lg.setLineWidth(1.5)
	lg.line(x - 8, y - 5, x + 8, y - 5)
	lg.line(x - 3, y - 5, x - 3, y - 8, x + 3, y - 8, x + 3, y - 5)
	lg.line(x - 6, y - 3, x - 5, y + 8, x + 5, y + 8, x + 6, y - 3)
	lg.line(x, y - 2, x, y + 5)
	lg.pop()
end

local function connect(controls)
	for index, item in ipairs(controls) do
		item.nav_up = controls[index - 1] or controls[#controls]
		item.nav_down = controls[index + 1] or controls[1]
		item.nav_left, item.nav_right = item.nav_up, item.nav_down
	end
end

function state:count_pending()
	local count, imported, removing = 0, false, 0
	for _, entry in pairs(self.entries) do
		if store.changed(entry) then count = count + 1 end
		if entry.source then imported = true end
		if entry.removing then removing = removing + 1 end
	end
	return count, imported, removing
end

function state:toggle_removal(entry)
	self.focus = entry.path
	if entry.source then
		self.entries[entry.path] = nil
		self.focus = nil
	else
		entry.removing = not entry.removing
	end
	self.status = nil
	self.rebuild = true
end

function state:stage_entry(entry, status)
	self.entries[entry.path] = entry
	self.status = status
	self.focus = entry.path
	self.rebuild = true
end

function state:import_zip(bytes)
	if self.k.busy_are_you_sure then return end
	local entry, reason = store.import_zip(bytes, self.entries)
	if not entry then
		self.status = reason == "conflict" and "taken" or "bad_zip"
		return
	end
	self:stage_entry(entry)
end

function state:open_github()
	local form = {link = "", previous_textinput = love.textinput, text_enabled = love.keyboard.hasTextInput()}
	form.callback = function(value)
		if not form.checking and value and not value:find("[^ -~]") and #form.link + #value <= github.url_limit then
			if not love.keyboard.isDown("lctrl", "rctrl", "lgui", "rgui") then
				form.link = form.link .. value
				form.status = nil
			end
		end
	end
	self.github_form = form
	love.textinput = form.callback
	love.keyboard.setTextInput(true)
	self.rebuild = true
end

function state:close_github()
	local form = self.github_form
	if not form then return end
	if love.textinput == form.callback then love.textinput = form.previous_textinput end
	love.keyboard.setTextInput(form.text_enabled)
	self.github_form = nil
	self.rebuild = true
end

function state:paste_github()
	local form = self.github_form
	if form.checking then return end
	local link = (love.system.getClipboardText() or ""):match("^%s*(.-)%s*$")
	if #link > github.url_limit or link:find("[^ -~]") then
		form.status = "github_address"
		return
	end
	form.link, form.status = link, nil
end

local github_worker = [[
local repository, limit, result = ...
local release, reason = require("src.mod_manager.github").download(repository, limit)
result:push(release or {reason = reason})
]]

function state:check_github()
	local form = self.github_form
	if form.checking then return end
	if self.github_job then
		form.status = "github_wait"
		return
	end
	local repository = github.repository(form.link)
	if not repository then
		form.status = "github_address"
		return
	end
	local result = love.thread.newChannel()
	local thread = love.thread.newThread(love.filesystem.newFileData(github_worker, "mod-manager-github-worker.lua"))
	thread:start(repository, store.zip_limit, result)
	self.github_job = {thread = thread, result = result, form = form}
	form.checking, form.status = true, "github_checking"
end

function state:poll_github()
	local job = self.github_job
	if not job then return end
	local result = job.result:pop()
	if not result and job.thread:isRunning() then return end
	self.github_job = nil
	if self.github_form ~= job.form then return end
	job.form.checking = nil
	if not result or not result.bytes then
		job.form.status = result and result.reason or "github_network"
		return
	end
	local entry, reason = store.import_release(result.bytes, self.entries)
	if entry then
		entry.release_tag = result.tag
		self:close_github()
		self:stage_entry(entry, "github_ready")
	else
		job.form.status = reason == "conflict" and "taken" or reason
	end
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
	local count, imported, removing = self:count_pending()
	if count == 0 then return end
	local l = words()
	local message = l.restart_message
	if removing > 0 then message = message .. "\n\n" .. l.remove_count:format(removing) end
	if imported then message = message .. "\n\n" .. l.trust end
	require("src.are_you_sure")(self.k)({
		title = l.restart, no = l.cancel, yes = l.restart_yes,
		message = message,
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

function state:build_github(w, h)
	local l, form = words(), self.github_form
	local width = math.min(w - 64, 640)
	local left, top = (w - width) / 2, h * 0.30
	self.back = text_button(self, l.cancel, left, top + 142, 120,
		function() self:close_github() end, "escape", "b")
	local paste = text_button(self, l.github_paste, left + width - 105, top + 34, 105,
		function() self:paste_github() end)
	local confirm = text_button(self, l.github_check, left + width - 252, top + 142, 252,
		function() self:check_github() end, "return")
	connect({self.back, paste, confirm})
	self.k.systems.ui:focus(paste)
	self.k:add_from_system("ui", {draw = function()
		lg.setColor(0.075, 0.045, 0.11, 1)
		lg.rectangle("fill", 0, 0, w, h)
		lg.setColor(1, 1, 1, 1)
		display:set_font("title", 32)
		display:print_shadowed(l.github, 0, top - 64, w, "center")
		label(l.github_link, left, top, width, 16)
		lg.setColor(0.15, 0.09, 0.22, 1)
		lg.rectangle("fill", left, top + 34, width - 116, 30, 3)
		lg.setColor(0.54, 0.36, 0.67, 1)
		lg.rectangle("line", left, top + 34, width - 116, 30, 3)
		if form.link == "" then
			lg.setColor(0.75, 0.66, 0.84, 1)
			label("https://github.com/owner/repository", left + 9, top + 41, width - 138, 15)
		else
			lg.setColor(1, 1, 1, 1)
			file_label(form.link, left + 9, top + 41, width - 138, 15)
		end
		if form.status then
			lg.setColor(1, 0.76, 0.65, 1)
			label(l[form.status], left, top + 83, width, 15)
		end
	end})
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
	self.rebuild = false
	if self.github_form then
		self:build_github(w, h)
		return
	end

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
	local nav, removal_buttons, focus = {}, {}, nil
	local function add(control)
		nav[#nav + 1] = control
		return control
	end

	self.back = add(text_button(self, l.back, left, 32, 100, function() self:request_back() end, "escape", "b"))
	if platform.choose_zip then
		add(text_button(self, l.github, left + width - 345, 76, 185, function() self:open_github() end))
		add(text_button(self, l.import, left + width - 150, 76, 150, function() self:pick_zip() end, "i"))
	end
	for index = first, math.min(#rows, first + page_size - 1) do
		local entry = rows[index]
		local conflicted = entry.active and entry.stored
		local y = 115 + (index - first) * (row_height + 5)
		local undo = entry.removing or entry.source
		local remove_width = undo and 90 or 40
		local row = add(button(self, {
			x = left, y = y, width = conflicted and width or width - remove_width - 8, height = row_height,
			click = function()
				if conflicted then return end
				if entry.removing then
					entry.removing = false
				else
					entry.wanted = not entry.wanted
				end
				self.focus = entry.path
				self.status = nil
				self.rebuild = true
			end,
			draw = function(rw, rh)
				local value = entry.wanted and l.on or l.off
				if conflicted then
					value = l.conflict
				elseif entry.removing then
					value = l.removing
				elseif entry.source and entry.wanted then
					value = l.imported
				elseif store.changed(entry) then
					value = entry.wanted and l.enable or l.disable
				end
				local name = entry.release_tag and (entry.name .. " " .. entry.release_tag) or entry.name
				file_label(name, 12, rh / 2 - 17, rw - 182, 16)
				lg.setColor(0.77, 0.72, 0.84, 1)
				file_label(entry.path, 12, rh / 2 + 2, rw - 182, 12)
				if entry.removing then
					lg.setColor(1, 0.72, 0.65, 1)
				else
					lg.setColor(entry.wanted and 0.75 or 0.94, entry.wanted and 1 or 0.74, 0.86, 1)
				end
				label(value, rw - 174, rh / 2 - 7, 158, 15, "right")
			end,
		}))
		if not conflicted then
			local x, button_y = left + width - remove_width, y + (row_height - 30) / 2
			local click = function() self:toggle_removal(entry) end
			if undo then
				removal_buttons[row] = text_button(self, l.undo, x, button_y, remove_width, click)
			else
				removal_buttons[row] = button(self, {
					x = x, y = button_y, width = remove_width, click = click, draw = draw_trash,
				})
			end
		end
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
	connect(nav)
	for row, removal in pairs(removal_buttons) do
		row.nav_right = removal
		removal.nav_left, removal.nav_right = row, row
		removal.nav_up = removal_buttons[row.nav_up] or row.nav_up
		removal.nav_down = removal_buttons[row.nav_down] or row.nav_down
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
end

function state:enter()
	screen_transition:fade_in()
	self.entries = store.scan()
	self.page, self.focus, self.status, self.target = 1, nil, nil, nil
	self:build()
	self.previous_drop = love.filedropped
	self.drop_handler = function(file)
		if self.k.busy_are_you_sure or self.github_form then return end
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
	self:close_github()
	if love.filedropped == self.drop_handler then love.filedropped = self.previous_drop end
	self.previous_drop, self.drop_handler, self.entries, self.k = nil, nil, nil, nil
end

function state:update(dt)
	self:poll_github()
	local form = self.github_form
	if form and not form.checking then
		if input.keyboard:just_pressed("backspace") then
			form.link = form.link:sub(1, -2)
			form.status = nil
		elseif input.keyboard:just_pressed("v") and love.keyboard.isDown("lctrl", "rctrl", "lgui", "rgui") then
			self:paste_github()
		end
	end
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
