local S = laptop.S

local floor, random = math.floor, math.random
local fmt = string.format

local MAX_COUNT = 9999
local TIMEOUT = 300 -- Others may restart an abandoned game after 5 minutes

-- One legacy formspec position unit in image size units
local UNIT_X, UNIT_Y = 5 / 4, 15 / 13
local PITCH, GAP = 3.2, 0.2
local BOARD_SIZE = PITCH * 3 + GAP

local signs = {"X", "O"}
local sign_colors = {"#FF7A66", "#6CB8FF"}

local lines = {
	{1, 2, 3}, {4, 5, 6}, {7, 8, 9},
	{1, 4, 7}, {2, 5, 8}, {3, 6, 9},
	{1, 5, 9}, {3, 5, 7},
}

local function is_int(value, from, to)
	return type(value) == "number" and value >= from and value <= to and
			value == floor(value)
end

-- Returns the winning side and its line, 0 for a draw or nil
local function get_winner(board)
	for _, line in ipairs(lines) do
		local side = board[line[1]]
		if side ~= 0 and side == board[line[2]] and side == board[line[3]] then
			return side, line
		end
	end
	for i = 1, 9 do
		if board[i] == 0 then
			return
		end
	end
	return 0
end

-- The cell that completes a line of the given side
local function find_winning_cell(board, side)
	for _, line in ipairs(lines) do
		local own, free = 0, nil
		for _, i in ipairs(line) do
			if board[i] == side then
				own = own + 1
			elseif board[i] == 0 then
				free = i
			end
		end
		if own == 2 and free then
			return free
		end
	end
end

-- Doesn't look for forks, so it can be beaten
local function get_computer_cell(board)
	local cell = find_winning_cell(board, 2) or find_winning_cell(board, 1)
	if cell then
		return cell
	end

	-- The center and the corners have odd numbers
	local good, other = {}, {}
	for i = 1, 9 do
		if board[i] == 0 then
			local list = i % 2 == 1 and good or other
			list[#list + 1] = i
		end
	end
	if #good == 0 then
		good = other
	end
	return good[random(#good)]
end

local function make_move(data, cell)
	data.board[cell] = data.turn
	data.turn = 3 - data.turn
	local winner = get_winner(data.board)
	if winner then
		local key = winner == 0 and 3 or winner
		data.count[key] = math.min(data.count[key] + 1, MAX_COUNT)
	end
end

local function new_round(data, first)
	data.board = {0, 0, 0, 0, 0, 0, 0, 0, 0}
	data.first = first
	data.turn = first
	data.time = minetest.get_gametime()
	if data.computer and first == 2 then
		make_move(data, get_computer_cell(data.board))
	end
end

-- A new match forgets the players and the counters
local function new_match(data, computer)
	data.computer = computer
	data.players = {"", ""}
	data.count = {0, 0, 0} -- X wins, O wins, draws
	new_round(data, 1)
end

local function is_valid(data)
	local board, players, count = data.board, data.players, data.count
	if type(board) ~= "table" or type(players) ~= "table" or type(count) ~= "table" or
			type(data.computer) ~= "boolean" or type(data.time) ~= "number" or
			not is_int(data.first, 1, 2) or not is_int(data.turn, 1, 2) then
		return false
	end
	for i = 1, 9 do
		if not is_int(board[i], 0, 2) then
			return false
		end
	end
	for i = 1, 2 do
		if type(players[i]) ~= "string" or #players[i] > 20 then
			return false
		end
	end
	for i = 1, 3 do
		if not is_int(count[i], 0, MAX_COUNT) then
			return false
		end
	end
	-- The computer always answers at once
	return not data.computer or data.turn == 1 or get_winner(board) ~= nil
end

-- The stored data can be anything, start a new match if it is broken
local function get_game(mtos)
	local ram = mtos.bdev:get_ram_disk()
	if type(ram.tictactoe) ~= "table" then
		ram.tictactoe = {}
	end
	local data = ram.tictactoe
	if not is_valid(data) then
		new_match(data, true)
	end
	return data
end

-- Only the players may restart, unless the game was abandoned
local function can_restart(data, name)
	local players = data.players
	if players[1] == name or players[2] == name or
			(players[1] == "" and players[2] == "") then
		return true
	end
	local idle = minetest.get_gametime() - data.time
	return idle < 0 or idle >= TIMEOUT
end

-- The first move takes a free side, one player can't take both
local function can_move(data, name)
	local players = data.players
	local owner = players[data.turn]
	return owner == name or (owner == "" and players[3 - data.turn] ~= name)
end

local function draw_box(x, y, size, color)
	return fmt("box[%.3f,%.3f;%.3f,%.3f;%s]", x / UNIT_X, y / UNIT_Y,
			size / UNIT_X, size / UNIT_Y, color)
end

local function draw_board(board, winner, line, mono)
	local out = {}
	if mono then
		out[1] = draw_box(0, 0, BOARD_SIZE, "#000000FF")
	end
	out[#out + 1] = draw_box(0, 0, BOARD_SIZE, mono and mono .. "60" or "#22262EFF")

	local highlight = {}
	for _, i in ipairs(line or {}) do
		highlight[i] = true
	end

	local size = PITCH - GAP
	for i = 1, 9 do
		local x = (i - 1) % 3 * PITCH + GAP
		local y = floor((i - 1) / 3) * PITCH + GAP
		local bg = mono and "#000000FF" or "#3A404CFF"
		local color = mono or sign_colors[board[i]]
		if highlight[i] then
			bg = mono and mono .. "FF" or "#F2D9A0FF"
			color = mono and "#000000" or board[i] == 1 and "#C8321E" or "#1E62B0"
		end
		out[#out + 1] = draw_box(x, y, size, bg)

		if board[i] ~= 0 then
			out[#out + 1] = fmt("image[%.3f,%.3f;2.2,2.2;laptop_tictactoe_signs.png^\\[verticalframe:2:%d^\\[multiply:%s]",
					(x + 0.4) / UNIT_X, (y + 0.4) / UNIT_Y, board[i] - 1, color)
		elseif not winner then
			-- Buttons are smaller than their geometry by the slot spacing
			out[#out + 1] = fmt("image_button[%.3f,%.3f;%.3f,%.3f;blank.png;cell%d;;true;false]",
					x / UNIT_X, y / UNIT_Y, size / UNIT_X + 0.2, size / UNIT_Y + 2 / 15, i)
		end
	end
	return table.concat(out)
end

laptop.register_app("tictactoe", {
	app_name = S("Tic-Tac-Toe"),
	app_icon = "laptop_tictactoe_icon.png",
	app_info = S("Three in a Row Game"),

	formspec_func = function(app, mtos)
		local data = get_game(mtos)
		local theme = mtos.theme
		local winner, line = get_winner(data.board)

		local status
		if not winner then
			status = S("Turn: @1", signs[data.turn])
		elseif winner == 0 then
			status = S("Draw!")
		else
			status = S("@1 wins!", signs[winner])
		end

		return "container[0.4,0.9]" ..
				draw_board(data.board, winner, line, theme.monochrome_textcolor) .. "container_end[]" ..
				theme:get_label("9,1.45", data.players[1]) ..
				theme:get_label("9,2.75", data.computer and S("Computer") or data.players[2]) ..
				theme:get_label("9,7.1", S("New match:")) ..
				"style_type[label;font_size=*1.5]" ..
				theme:get_label("9,0.9", "X: " .. data.count[1]) ..
				theme:get_label("9,2.2", "O: " .. data.count[2]) ..
				theme:get_label("9,3.5", S("Draws: @1", data.count[3])) ..
				theme:get_label("9,4.6", status) ..
				"style_type[label;font_size=]" ..
				theme:get_button("9,5.5;4,1.2", "major", "new", S("New Game"), S("Start a new game")) ..
				theme:get_button("9,7.7;5.5,1", "minor", "computer", S("Against the computer")) ..
				theme:get_button("9,8.7;5.5,1", "minor", "two_players", S("Two players"))
	end,

	receive_fields_func = function(app, mtos, sender, fields)
		local data = get_game(mtos)
		local name = sender:get_player_name()

		if fields.new or fields.computer or fields.two_players then
			if not can_restart(data, name) then
				minetest.chat_send_player(name, S("Someone else is playing, try again later"))
			elseif fields.new then
				new_round(data, 3 - data.first)
			else
				new_match(data, fields.computer ~= nil)
			end
			return
		end

		if get_winner(data.board) or not can_move(data, name) then return end

		for i = 1, 9 do
			if fields["cell" .. i] and data.board[i] == 0 then
				data.players[data.turn] = name
				data.time = minetest.get_gametime()
				make_move(data, i)
				if data.computer and not get_winner(data.board) then
					make_move(data, get_computer_cell(data.board))
				end
				return
			end
		end
	end,
})
