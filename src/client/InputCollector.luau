--!strict

local UserInputService = game:GetService("UserInputService")

local StepPlayer = require("@game/ReplicatedStorage/Shared/Sim/StepPlayer")

export type Action = "Form" | "Team" | "Reset" | "Debug"

local actions: { [Enum.KeyCode]: Action } = {
	[Enum.KeyCode.B] = "Form",
	[Enum.KeyCode.T] = "Team",
	[Enum.KeyCode.R] = "Reset",
	[Enum.KeyCode.F3] = "Debug",
}

local InputCollector = {}

function InputCollector.connect(onAction: (Action) -> ())
	local down: { [Enum.KeyCode]: boolean } = {}
	local jumpPressed = false
	local dropPressed = false

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or input.UserInputType ~= Enum.UserInputType.Keyboard or down[input.KeyCode] then
			return
		end

		local key = input.KeyCode
		down[key] = true
		if key == Enum.KeyCode.Space or key == Enum.KeyCode.W then
			jumpPressed = true
		elseif key == Enum.KeyCode.S then
			dropPressed = true
		end

		local action = actions[key]
		if action then
			onAction(action)
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		down[input.KeyCode] = nil
	end)

	local function clear()
		table.clear(down)
		jumpPressed = false
		dropPressed = false
	end

	UserInputService.WindowFocusReleased:Connect(clear)
	UserInputService.TextBoxFocused:Connect(clear)

	return function(): StepPlayer.Input
		local input = {
			moveX = (if down[Enum.KeyCode.D] then 1 else 0) - (if down[Enum.KeyCode.A] then 1 else 0),
			jump = jumpPressed or down[Enum.KeyCode.W] == true or down[Enum.KeyCode.Space] == true,
			drop = dropPressed or down[Enum.KeyCode.S] == true,
		}
		jumpPressed = false
		dropPressed = false
		return input
	end
end

return InputCollector
