local S = laptop.S

local floor, random = math.floor, math.random
local min, max = math.min, math.max
local fmt = string.format

local CELLS = 16
local WIN_TILE = 11 -- 2^11 = 2048
local MAX_TILE = 17 -- 2^17 is the highest reachable tile
local MAX_SCORE = 4000000

-- One legacy formspec position unit in image size units
local UNIT_X, UNIT_Y = 5 / 4, 15 / 13
local PITCH, GAP = 2.4, 0.2
local BOARD_SIZE = PITCH * 4 + GAP

-- First cell, step to the next line and step inside of a line
local directions = {
	left = {first = 1, line = 4, step = 1, transform = "R90"},
	right = {first = 4, line = 4, step = -1, transform = "R270"},
	up = {first = 1, line = 1, step = 4, transform = "R0"},
	down = {first = 13, line = 1, step = -4, transform = "R180"},
}

local tile_colors = {
	"#F2EAD3", "#F2D9A0", "#F5B971", "#F2994A", "#E8703A", "#D9433F",
	"#A9CF62", "#57A85B", "#2B8F86", "#3B7FC4", "#7B52C7", "#B0408F",
}
local dark_text = {[1] = true, [2] = true, [3] = true, [4] = true, [7] = true}

-- Tiles are stored as powers of two, 0 is an empty cell
local function is_int(value, limit)
	return type(value) == "number" and value >= 0 and value <= limit and
			value == floor(value)
end

local function add_tile(board)
	local free = {}
	for i = 1, CELLS do
		if board[i] == 0 then
			free[#free + 1] = i
		end
	end
	if #free > 0 then
		board[free[random(#free)]] = random(10) == 1 and 2 or 1
	end
end

local function new_game(data)
	local board = {}
	for i = 1, CELLS do
		board[i] = 0
	end
	add_tile(board)
	add_tile(board)
	data.board = board
	data.score = 0
	data.endless = nil
end

local function is_valid(data)
	local board = data.board
	if type(board) ~= "table" or not is_int(data.score, MAX_SCORE) then
		return false
	end

	local count, tiles = 0, 0
	for _ in pairs(board) do
		count = count + 1
	end
	for i = 1, CELLS do
		if not is_int(board[i], MAX_TILE) then
			return false
		end
		tiles = tiles + board[i]
	end
	return count == CELLS and tiles > 0
end

-- The stored data can be anything, start a new game if it is broken
local function get_game(mtos)
	local ram = mtos.bdev:get_ram_disk()
	if type(ram["2048"]) ~= "table" then
		ram["2048"] = {}
	end
	local data = ram["2048"]
	if not is_valid(data) then
		new_game(data)
	end
	return data
end

-- The best score survives a reboot, computers without a disk keep it in RAM
local function get_best_store(mtos)
	local disk = mtos.bdev:get_hard_disk() or mtos.bdev:get_ram_disk()
	if type(disk["2048:best"]) ~= "table" then
		disk["2048:best"] = {}
	end
	local store = disk["2048:best"]
	if not is_int(store.score, MAX_SCORE) then
		store.score = 0
	end
	return store
end

-- Returns the new board, the gained score and whether anything has moved
local function slide(board, dir)
	local result, gained, moved = {}, 0, false
	for i = 1, CELLS do
		result[i] = 0
	end

	for line = 0, 3 do
		local first = dir.first + line * dir.line
		local target, last = first, 0
		for i = 0, 3 do
			local tile = board[first + i * dir.step]
			if tile > 0 and tile == last then
				-- A merged tile can't merge again in the same move
				result[target - dir.step] = tile + 1
				gained = gained + 2 ^ (tile + 1)
				last = 0
			elseif tile > 0 then
				result[target] = tile
				target = target + dir.step
				last = tile
			end
		end
	end

	for i = 1, CELLS do
		moved = moved or result[i] ~= board[i]
	end
	return result, gained, moved
end

-- Returns "won", "over" or nil if the game goes on
local function get_result(data)
	if not data.endless and max(unpack(data.board)) >= WIN_TILE then
		return "won"
	end
	for _, dir in pairs(directions) do
		local _, _, moved = slide(data.board, dir)
		if moved then
			return
		end
	end
	return "over"
end

local function draw_box(x, y, size, color)
	return fmt("box[%.3f,%.3f;%.3f,%.3f;%s]", x / UNIT_X, y / UNIT_Y,
			size / UNIT_X, size / UNIT_Y, color)
end

-- Digits are images, as the font size doesn't follow the tile size
local function draw_number(number, x, y, size, color)
	local text = fmt("%d", number)
	local width = min(size * 0.36, size * 0.84 / (#text * 1.2 - 0.2))
	local height = width * 1.4
	x = x + (size - width * (#text * 1.2 - 0.2)) / 2
	y = y + (size - height) / 2

	local out = {}
	for i = 1, #text do
		out[i] = fmt("image[%.3f,%.3f;%.3f,%.3f;laptop_2048_digits.png^\\[verticalframe:10:%s^\\[multiply:%s]",
				(x + (i - 1) * width * 1.2) / UNIT_X, y / UNIT_Y,
				width, height, text:sub(i, i), color)
	end
	return table.concat(out)
end

local function draw_board(board, mono)
	local out = {draw_box(0, 0, BOARD_SIZE, mono and "#000000FF" or "#4A4038FF")}
	if mono then
		out[2] = draw_box(0, 0, BOARD_SIZE, mono .. "60")
	end

	local size = PITCH - GAP
	for i = 1, CELLS do
		local x = (i - 1) % 4 * PITCH + GAP
		local y = floor((i - 1) / 4) * PITCH + GAP
		local tile = board[i]
		if mono then
			out[#out + 1] = draw_box(x, y, size, "#000000FF")
		end
		if tile == 0 then
			if not mono then
				out[#out + 1] = draw_box(x, y, size, "#63574CFF")
			end
		else
			local bg, text
			if mono then
				-- Higher tiles are brighter, the text switches to black halfway
				local dim = tile < 6
				bg = fmt("%s%02X", mono, dim and tile * 14 or min(tile * 23, 255))
				text = dim and mono or "#000000"
			else
				bg = tile_colors[min(tile, #tile_colors)] .. "FF"
				text = dark_text[tile] and "#4A4038" or "#FFFFFF"
			end
			out[#out + 1] = draw_box(x, y, size, bg)
			out[#out + 1] = draw_number(2 ^ tile, x, y, size, text)
		end
	end
	return table.concat(out)
end

local function draw_arrow(theme, x, y, name)
	return theme:get_button(x .. "," .. y .. ";1.9,1.9", "minor", name, "") ..
			fmt("image[%.2f,%.2f;1.3,1.3;laptop_2048_arrow.png^\\[transform%s^\\[multiply:%s]",
			x + 0.33, y + 0.32, directions[name].transform, theme.minor_textcolor)
end

laptop.register_app("2048", {
	app_name = "2048",
	app_icon = "laptop_2048_icon.png",
	app_info = S("Tile Merging Game"),

	formspec_func = function(app, mtos)
		local data = get_game(mtos)
		local theme = mtos.theme
		local result = get_result(data)

		local formspec = "container[0.4,0.9]" ..
				draw_board(data.board, theme.monochrome_textcolor) .. "container_end[]" ..
				"style_type[label;font_size=*1.5]" ..
				theme:get_label("9,0.9", S("Score: @1", data.score)) ..
				theme:get_label("9,1.6", S("Best: @1", get_best_store(mtos).score)) ..
				theme:get_button("9,2.6;4,1.2", "major", "new", S("New Game"), S("Start a new game"))

		if result == "won" then
			formspec = formspec .. theme:get_label("9,5.4", S("You win!")) ..
					theme:get_button("9,6.4;4,1.2", "major", "continue", S("Continue"))
		elseif result == "over" then
			formspec = formspec .. theme:get_label("9,5.4", S("Game over!"))
		else
			formspec = formspec .. draw_arrow(theme, 10.9, 5.4, "up") ..
					draw_arrow(theme, 9, 7.3, "left") ..
					draw_arrow(theme, 10.9, 7.3, "down") ..
					draw_arrow(theme, 12.8, 7.3, "right")
		end
		return formspec .. "style_type[label;font_size=]"
	end,

	receive_fields_func = function(app, mtos, sender, fields)
		local data = get_game(mtos)
		if fields.new then
			new_game(data)
			return
		end

		local result = get_result(data)
		if result == "won" and fields.continue then
			data.endless = true
		end
		if result then return end

		for name, dir in pairs(directions) do
			if fields[name] then
				local board, gained, moved = slide(data.board, dir)
				if moved then
					add_tile(board)
					data.board = board
					data.score = min(data.score + gained, MAX_SCORE)
					local best = get_best_store(mtos)
					best.score = max(best.score, data.score)
				end
				return
			end
		end
	end,
})
