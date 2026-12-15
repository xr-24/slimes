--!strict

local UserInputService = game:GetService("UserInputService")
local Controls = require("@game/ReplicatedStorage/Shared/Sim/ControlInput")
local Settings = require("@game/ReplicatedStorage/Shared/Config/Settings")

export type Action =
	"Form"
	| "Confirm"
	| "Team"
	| "Spectate"
	| "Pause"
	| "Debug"
	| "Pick1"
	| "Pick2"
	| "Pick3"
	| "Pick4"
	| "Pick5"
	| "Pick6"
	| "Pick7"
	| "Pick8"

local InputCollector = {}

local function resolveKey(name: string): Enum.KeyCode?
	local ok, code = pcall(function()
		return (Enum.KeyCode :: any)[name] :: Enum.KeyCode
	end)
	if ok and typeof(code) == "EnumItem" then
		return code :: Enum.KeyCode
	end
	return nil
end

function InputCollector.connect(
	onAction: (Action) -> (),
	isSuppressed: (() -> boolean)?,
	isOverlayBlocking: (() -> boolean)?,
	tryCycle: (() -> boolean)?
)
	local bindings = Settings.defaults().controls
	local down: { [Enum.KeyCode]: boolean } = {}
	local jumpPressed, dropPressed = false, false
	local cycling: {[Enum.KeyCode]: boolean} = {}
	local primaryHeld, altHeld = false, false
	local primaryPressed, altPressed = false, false
	local spacePressed = false
	local clickPosition: Vector2? = nil
	local rebindCallback: ((string) -> ())? = nil

	local keyLeft: Enum.KeyCode? = Enum.KeyCode.A
	local keyRight: Enum.KeyCode? = Enum.KeyCode.D
	local keyJump: Enum.KeyCode? = Enum.KeyCode.W
	local keyDrop: Enum.KeyCode? = Enum.KeyCode.S
	local keyForm: Enum.KeyCode? = Enum.KeyCode.B
	local keyTeam: Enum.KeyCode? = Enum.KeyCode.T
	local keySpectate: Enum.KeyCode? = Enum.KeyCode.G
	local keyPause: Enum.KeyCode? = Enum.KeyCode.M
	local keyDebug: Enum.KeyCode? = Enum.KeyCode.F3

	local function applyBindings(nextControls: Settings.ControlsConfig)
		bindings = table.clone(nextControls)
		keyLeft = resolveKey(bindings.MoveLeft) or Enum.KeyCode.A
		keyRight = resolveKey(bindings.MoveRight) or Enum.KeyCode.D
		keyJump = resolveKey(bindings.Jump) or Enum.KeyCode.W
		keyDrop = resolveKey(bindings.Drop) or Enum.KeyCode.S
		keyForm = resolveKey(bindings.CoreMenu) or Enum.KeyCode.B
		keyTeam = resolveKey(bindings.TeamMenu) or Enum.KeyCode.T
		keySpectate = resolveKey(bindings.Spectate) or Enum.KeyCode.G
		keyPause = resolveKey(bindings.Pause) or Enum.KeyCode.M
		keyDebug = resolveKey(bindings.Debug) or Enum.KeyCode.F3
	end
	applyBindings(bindings)

	local function clear()
		table.clear(down)
		table.clear(cycling)
		spacePressed = false
		clickPosition = nil
		jumpPressed, dropPressed = false, false
		primaryHeld, altHeld = false, false
		primaryPressed, altPressed = false, false
	end

	UserInputService.InputBegan:Connect(function(input, processed)
		local focusedBox = UserInputService:GetFocusedTextBox() ~= nil
		if rebindCallback then
			if not focusedBox and input.UserInputType == Enum.UserInputType.Keyboard then
				local cb = rebindCallback
				rebindCallback = nil
				if input.KeyCode.Name ~= "Unknown" and input.KeyCode ~= Enum.KeyCode.Escape then
					cb(input.KeyCode.Name)
				else
					cb("")
				end
			end
			return
		end

		if focusedBox or (processed and input.KeyCode ~= Enum.KeyCode.Space) then
			return
		end

		if input.UserInputType == Enum.UserInputType.Keyboard then
			local key = input.KeyCode
			if key == keyPause or key == Enum.KeyCode.P then
				if not down[key] then
					down[key] = true
					clear()
					onAction("Pause")
				end
				return
			elseif key == keyDebug and not down[key] then
				down[key] = true
				onAction("Debug")
				return
			end
		end

		if isOverlayBlocking and isOverlayBlocking() then
			clear()
			return
		end

		if isSuppressed and isSuppressed() then
			-- Allow core/vote/spectate selection while selector/vote is open
			if input.UserInputType == Enum.UserInputType.Keyboard and not down[input.KeyCode] then
				local key = input.KeyCode
				down[key] = true
				if key == keyForm or key == Enum.KeyCode.R then
					onAction("Form")
				elseif key == Enum.KeyCode.Return then
					onAction("Confirm")
				elseif key == keyTeam then
					onAction("Team")
				elseif key == keySpectate then
					onAction("Spectate")
				elseif key == Enum.KeyCode.One then
					onAction("Pick1")
				elseif key == Enum.KeyCode.Two then
					onAction("Pick2")
				elseif key == Enum.KeyCode.Three then
					onAction("Pick3")
				elseif key == Enum.KeyCode.Four then
					onAction("Pick4")
				elseif key == Enum.KeyCode.Five then
					onAction("Pick5")
				elseif key == Enum.KeyCode.Six then
					onAction("Pick6")
				elseif key == Enum.KeyCode.Seven then
					onAction("Pick7")
				elseif key == Enum.KeyCode.Eight then
					onAction("Pick8")
				end
			end
			return
		end

		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			primaryHeld, primaryPressed = true, true
			clickPosition = UserInputService:GetMouseLocation()
		elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
			altHeld, altPressed = true, true
			clickPosition = UserInputService:GetMouseLocation()
		elseif input.UserInputType == Enum.UserInputType.Keyboard and not down[input.KeyCode] then
			local key = input.KeyCode
			down[key] = true
			if key == keyJump then
				jumpPressed = true
			elseif key == keyDrop or key == Enum.KeyCode.Down then
				local shift = down[Enum.KeyCode.LeftShift] or down[Enum.KeyCode.RightShift]
				if shift and tryCycle and tryCycle() then
					cycling[key] = true
				else
					dropPressed = true
				end
			elseif key == Enum.KeyCode.Space then
				spacePressed = true
				clickPosition = UserInputService:GetMouseLocation()
			end

			if key == keyForm or key == Enum.KeyCode.R then
				onAction("Form")
			elseif key == Enum.KeyCode.Return then
				onAction("Confirm")
			elseif key == keyTeam then
				onAction("Team")
			elseif key == keySpectate then
				onAction("Spectate")
			elseif key == Enum.KeyCode.One then
				onAction("Pick1")
			elseif key == Enum.KeyCode.Two then
				onAction("Pick2")
			elseif key == Enum.KeyCode.Three then
				onAction("Pick3")
			elseif key == Enum.KeyCode.Four then
				onAction("Pick4")
			elseif key == Enum.KeyCode.Five then
				onAction("Pick5")
			elseif key == Enum.KeyCode.Six then
				onAction("Pick6")
			elseif key == Enum.KeyCode.Seven then
				onAction("Pick7")
			elseif key == Enum.KeyCode.Eight then
				onAction("Pick8")
			end
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		down[input.KeyCode] = nil
		cycling[input.KeyCode] = nil
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			primaryHeld = false
		elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
			altHeld = false
		end
	end)

	UserInputService.WindowFocusReleased:Connect(clear)
	UserInputService.TextBoxFocused:Connect(clear)

	local function sample(form: string): (Controls.Input, Vector2?)
		if isSuppressed and isSuppressed() then
			clear()
			return Controls.Idle, nil
		end
		local moveRight = if keyRight and down[keyRight] then 1 else 0
		local moveLeft = if keyLeft and down[keyLeft] then 1 else 0
		local jumpDown = (keyJump ~= nil and down[keyJump] == true)
		local dropDown = (keyDrop ~= nil and down[keyDrop] == true and not cycling[keyDrop])
			or (down[Enum.KeyCode.Down] == true and not cycling[Enum.KeyCode.Down])
		local primary, alt, slot = Controls.action(form, primaryHeld or primaryPressed, altHeld or altPressed,
			spacePressed or down[Enum.KeyCode.Space] == true, down[Enum.KeyCode.LeftShift] == true or down[Enum.KeyCode.RightShift] == true)
		local input: Controls.Input = {
			moveX = moveRight - moveLeft,
			jump = jumpPressed or jumpDown,
			drop = dropPressed or dropDown,
			primary = primary,
			alt = alt,
			slot = slot,
		}
		jumpPressed, dropPressed = false, false
		primaryPressed, altPressed = false, false
		spacePressed = false
		local click = clickPosition
		clickPosition = nil
		return input, click
	end

	local function beginRebind(cb: (string) -> ())
		clear()
		rebindCallback = cb
	end

	local function cancelRebind()
		rebindCallback = nil
	end

	return sample, applyBindings, beginRebind, cancelRebind
end

return InputCollector
