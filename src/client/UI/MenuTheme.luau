--!strict

local MenuTheme = {}

MenuTheme.Bg = Color3.fromRGB(17, 27, 36)
MenuTheme.BgDark = Color3.fromRGB(12, 20, 27)
MenuTheme.Border = Color3.fromRGB(62, 86, 100)
MenuTheme.ButtonBg = Color3.fromRGB(27, 41, 54)
MenuTheme.ButtonHover = Color3.fromRGB(39, 59, 77)
MenuTheme.Accent = Color3.fromRGB(116, 214, 186)
MenuTheme.AccentBg = Color3.fromRGB(34, 78, 68)
MenuTheme.DangerBg = Color3.fromRGB(82, 42, 42)
MenuTheme.Text = Color3.fromRGB(228, 236, 242)
MenuTheme.TextMuted = Color3.fromRGB(148, 174, 190)

function MenuTheme.panel(parent: Instance, name: string, size: UDim2, pos: UDim2, anchor: Vector2?): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.Size = size
	frame.Position = pos
	frame.AnchorPoint = anchor or Vector2.zero
	frame.BackgroundColor3 = MenuTheme.Bg
	frame.BackgroundTransparency = 0.04
	frame.BorderSizePixel = 0
	frame.Parent = parent
	local stroke = Instance.new("UIStroke")
	stroke.Color = MenuTheme.Border
	stroke.Thickness = 1
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = frame
	return frame
end

function MenuTheme.label(parent: Instance, name: string, text: string, size: number, pos: UDim2, sz: UDim2, align: Enum.TextXAlignment?): TextLabel
	local lbl = Instance.new("TextLabel")
	lbl.Name = name
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.Code
	lbl.Text = text
	lbl.TextSize = size
	lbl.TextColor3 = MenuTheme.Text
	lbl.TextXAlignment = align or Enum.TextXAlignment.Left
	lbl.Position = pos
	lbl.Size = sz
	lbl.Parent = parent
	return lbl
end

function MenuTheme.button(parent: Instance, name: string, text: string, pos: UDim2, sz: UDim2, bg: Color3?, fg: Color3?): TextButton
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Position = pos
	btn.Size = sz
	btn.BackgroundColor3 = bg or MenuTheme.ButtonBg
	btn.TextColor3 = fg or MenuTheme.Text
	btn.BorderSizePixel = 0
	btn.AutoButtonColor = true
	btn.Font = Enum.Font.Code
	btn.TextSize = 15
	btn.Text = text
	btn.Parent = parent
	local stroke = Instance.new("UIStroke")
	stroke.Color = MenuTheme.Border
	stroke.Thickness = 1
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = btn
	return btn
end

function MenuTheme.inputBox(parent: Instance, name: string, placeholder: string, pos: UDim2, sz: UDim2): TextBox
	local box = Instance.new("TextBox")
	box.Name = name
	box.Position = pos
	box.Size = sz
	box.BackgroundColor3 = MenuTheme.BgDark
	box.TextColor3 = MenuTheme.Text
	box.PlaceholderText = placeholder
	box.PlaceholderColor3 = MenuTheme.TextMuted
	box.BorderSizePixel = 0
	box.ClearTextOnFocus = false
	box.Font = Enum.Font.Code
	box.TextSize = 14
	box.TextXAlignment = Enum.TextXAlignment.Left
	box.Text = ""
	box.Parent = parent
	local stroke = Instance.new("UIStroke")
	stroke.Color = MenuTheme.Border
	stroke.Thickness = 1
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = box
	return box
end

return MenuTheme
