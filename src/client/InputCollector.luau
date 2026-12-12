--!strict

local UserInputService = game:GetService("UserInputService")
local Controls = require("@game/ReplicatedStorage/Shared/Sim/ControlInput")

export type Action = "Form" | "Confirm" | "Team" | "Debug"

local actions: { [Enum.KeyCode]: Action } = {
	[Enum.KeyCode.B] = "Form",
	[Enum.KeyCode.R] = "Form",
	[Enum.KeyCode.Return] = "Confirm",
	[Enum.KeyCode.T] = "Team",
	[Enum.KeyCode.F3] = "Debug",
}

local InputCollector = {}

function InputCollector.connect(onAction: (Action) -> ())
	local down: { [Enum.KeyCode]: boolean } = {}
	local jumpPressed, dropPressed = false, false
	local primaryHeld, altHeld = false, false
	local primaryPressed, altPressed = false, false
	local slot = 1

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			primaryHeld, primaryPressed = true, true
		elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
			altHeld, altPressed = true, true
		elseif input.UserInputType == Enum.UserInputType.Keyboard and not down[input.KeyCode] then
			local key = input.KeyCode
			down[key] = true
			if key == Enum.KeyCode.Space or key == Enum.KeyCode.W then
				jumpPressed = true
			elseif key == Enum.KeyCode.S then
				dropPressed = true
			elseif key == Enum.KeyCode.Q then
				slot = 3 - slot
			elseif key == Enum.KeyCode.One or key == Enum.KeyCode.Two then
				slot = if key == Enum.KeyCode.One then 1 else 2
			end
			local action = actions[key]
			if action then
				onAction(action)
			end
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		down[input.KeyCode] = nil
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			primaryHeld = false
		elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
			altHeld = false
		end
	end)

	local function clear()
		table.clear(down)
		jumpPressed, dropPressed = false, false
		primaryHeld, altHeld = false, false
		primaryPressed, altPressed = false, false
	end

	UserInputService.WindowFocusReleased:Connect(clear)
	UserInputService.TextBoxFocused:Connect(clear)

	local function sample(): Controls.Input
		local input = {
			moveX = (if down[Enum.KeyCode.D] then 1 else 0) - (if down[Enum.KeyCode.A] then 1 else 0),
			jump = jumpPressed or down[Enum.KeyCode.W] == true or down[Enum.KeyCode.Space] == true,
			drop = dropPressed or down[Enum.KeyCode.S] == true,
			primary = primaryHeld or primaryPressed,
			alt = altHeld or altPressed,
			slot = slot,
		}
		jumpPressed, dropPressed = false, false
		primaryPressed, altPressed = false, false
		return input
	end
	return sample, function(nextSlot: number)
		slot = nextSlot
	end
end

return InputCollector
