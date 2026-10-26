--[[
	UITheme
	UI 组件工厂：统一圆角、描边、字体、缩放。所有尺寸优先 UDim2.fromScale。
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))
local Util = require(script.Parent:WaitForChild("Util"))

local UITheme = {}
UITheme.Colors = Config.UI.COLORS


-- 给 TextScaled 控件加尺寸上限：小屏能放大，大屏不会变成巨型字
function UITheme.addTextConstraint(instance, maxSize)
	if instance == nil then return nil end
	local constraint = Instance.new("UITextSizeConstraint")
	constraint.MaxTextSize = maxSize or 26
	constraint.Parent = instance
	return constraint
end

function UITheme.frame(props)
	local frame = Instance.new("Frame")
	frame.BackgroundColor3 = props.color or UITheme.Colors.Surface
	frame.BackgroundTransparency = props.transparency or 0
	frame.BorderSizePixel = 0
	frame.Size = props.size or UDim2.fromScale(1, 1)
	frame.Position = props.position or UDim2.fromScale(0, 0)
	frame.AnchorPoint = props.anchorPoint or Vector2.new(0, 0)
	frame.ZIndex = props.zIndex or 1
	if props.name then frame.Name = props.name end
	if props.visible ~= nil then frame.Visible = props.visible end
	if props.clipsDescendants ~= nil then frame.ClipsDescendants = props.clipsDescendants end
	if props.rotation then frame.Rotation = props.rotation end
	if props.corner ~= false then
		Util.addCorner(frame, props.cornerRadius or Config.UI.CORNER_RADIUS)
	end
	if props.stroke then
		Util.addStroke(frame, props.strokeColor or UITheme.Colors.SurfaceAlt, props.strokeThickness or Config.UI.STROKE_THICKNESS)
	end
	return frame
end

function UITheme.label(props)
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.Font = props.font or Enum.Font.GothamBold
	label.Text = props.text or ""
	label.TextColor3 = props.color or UITheme.Colors.Text
	label.TextScaled = props.textScaled ~= false

	local labelConstraint = Instance.new("UITextSizeConstraint")
	labelConstraint.MaxTextSize = props.maxTextSize or 30
	labelConstraint.Parent = label	label.TextWrapped = props.wrapped or false
	label.TextXAlignment = props.xAlign or Enum.TextXAlignment.Center
	label.TextYAlignment = props.yAlign or Enum.TextYAlignment.Center
	label.Size = props.size or UDim2.fromScale(1, 1)
	label.Position = props.position or UDim2.fromScale(0, 0)
	label.AnchorPoint = props.anchorPoint or Vector2.new(0, 0)
	label.ZIndex = props.zIndex or 2
	label.TextSize = props.textSize or 24
	-- TextScaled 必须在所有文本属性设置完成后再赋值：
	-- 先设 TextScaled、再设 TextWrapped / TextXAlignment 会把 TextScaled 重置为 false，
	-- 导致小字按 TextSize 渲染被容器裁掉。
	label.TextScaled = props.textScaled ~= false
	if props.name then label.Name = props.name end
	return label
end

function UITheme.button(props)
	local button = Instance.new("TextButton")
	button.BackgroundColor3 = props.color or UITheme.Colors.AccentAlt
	button.BackgroundTransparency = props.transparency or 0
	button.BorderSizePixel = 0
	button.AutoButtonColor = true
	button.Font = props.font or Enum.Font.GothamBold
	button.Text = props.text or ""
	button.TextColor3 = props.textColor or Color3.fromRGB(12, 14, 20)
	button.TextScaled = props.textScaled ~= false
	button.TextSize = 24
	local buttonConstraint = Instance.new("UITextSizeConstraint")
	buttonConstraint.MaxTextSize = props.maxTextSize or 24
	buttonConstraint.Parent = button
	button.Size = props.size or UDim2.fromScale(0.3, 0.12)
	button.Position = props.position or UDim2.fromScale(0, 0)
	button.AnchorPoint = props.anchorPoint or Vector2.new(0, 0)
	button.ZIndex = props.zIndex or 3
	if props.name then button.Name = props.name end
	if props.visible ~= nil then button.Visible = props.visible end
	-- 同上：TextScaled 必须最后赋值，否则会被后设的文本属性重置
	button.TextScaled = props.textScaled ~= false
	if not button.TextScaled then button.TextSize = props.textSize or 24 end
	Util.addCorner(button, props.cornerRadius or Config.UI.CORNER_RADIUS)
	UITheme.addTextConstraint(button, props.maxTextSize or 24)
	if props.stroke then
		Util.addStroke(button, props.strokeColor or UITheme.Colors.SurfaceAlt, props.strokeThickness or Config.UI.STROKE_THICKNESS)
	end
	-- 按压反馈：UIScale 缩放（不改 Size，避免触发布局重排）。全局一处，所有按钮自动获得手感。
	if props.pressFx ~= false then
		local scale = Instance.new("UIScale")
		scale.Scale = 1
		scale.Parent = button
		-- 按压/回弹都用 Sine.Out：Back 会过冲到 1.05 左右，贴边的按钮会有一两像素裁边。
		-- 弹窗入场（UIBuilder.popIn）保留 Back，那是唯一需要"夸张"的地方。
		local function pressDown()
			if not button.Active then return end
			Util.tween(scale, { Scale = 0.94 }, 0.07, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
		end
		local function pressUp()
			Util.tween(scale, { Scale = 1 }, 0.15, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
		end
		button.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch then
				pressDown()
			end
		end)
		button.InputEnded:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch then
				pressUp()
			end
		end)
		button:GetPropertyChangedSignal("Active"):Connect(pressUp)
	end
	return button
end

function UITheme.textBox(props)
	local box = Instance.new("TextBox")
	box.BackgroundColor3 = props.color or UITheme.Colors.SurfaceAlt
	box.BorderSizePixel = 0
	box.ClearTextOnFocus = false
	box.Font = props.font or Enum.Font.Gotham
	box.PlaceholderText = props.placeholder or ""
	box.PlaceholderColor3 = UITheme.Colors.TextMuted
	box.Text = props.text or ""
	box.TextColor3 = UITheme.Colors.Text
	box.TextScaled = props.textScaled ~= false
	box.TextSize = 24
	box.Size = props.size or UDim2.fromScale(0.4, 0.12)
	box.Position = props.position or UDim2.fromScale(0, 0)
	box.AnchorPoint = props.anchorPoint or Vector2.new(0, 0)
	box.ZIndex = props.zIndex or 3
	if props.name then box.Name = props.name end
	Util.addCorner(box, props.cornerRadius or Config.UI.CORNER_RADIUS)
	return box
end

function UITheme.image(props)
	local image = Instance.new("ImageLabel")
	image.BackgroundColor3 = props.color or UITheme.Colors.SurfaceAlt
	image.BackgroundTransparency = props.transparency or 0
	image.BorderSizePixel = 0
	image.Image = props.image or ""
	image.ImageColor3 = props.imageColor or Color3.fromRGB(255, 255, 255)
	image.ScaleType = props.scaleType or Enum.ScaleType.Fit
	image.Size = props.size or UDim2.fromScale(0.3, 0.3)
	image.Position = props.position or UDim2.fromScale(0, 0)
	image.AnchorPoint = props.anchorPoint or Vector2.new(0, 0)
	image.ZIndex = props.zIndex or 2
	if props.name then image.Name = props.name end
	Util.addCorner(image, props.cornerRadius or Config.UI.CORNER_RADIUS)
	return image
end

function UITheme.page(name, parent)
	local page = UITheme.frame({
		name = name,
		size = UDim2.fromScale(1, 1),
		position = UDim2.fromScale(0, 0),
		color = UITheme.Colors.Background,
		corner = false,
		zIndex = 1,
	})
	page.Visible = false
	page.Parent = parent
	return page
end

return UITheme
