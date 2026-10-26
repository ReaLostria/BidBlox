-- ItemViewport：在 ViewportFrame 里展示 3D 物品模型（拖拽旋转 / 滚轮缩放 / 空闲自转）
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(script.Parent.Parent.Config)

local ItemViewport = {}
ItemViewport.__index = ItemViewport

local AUTOSPIN_SPEED = 0.32
local PITCH_MIN, PITCH_MAX = -1.15, 1.15
local ZOOM_MIN, ZOOM_MAX = 0.55, 2.4

local function modelsFolder()
	local bb = game:GetService("ReplicatedStorage"):FindFirstChild("BidBlox")
	if not bb then
		return nil
	end
	local name = (Config.Items and Config.Items.MODELS_FOLDER) or "ItemModels"
	return bb:FindFirstChild(name)
end

function ItemViewport.mount(parent, options)
	local opts = options or {}
	local self = setmetatable({}, ItemViewport)
	self.yaw = opts.startAngle or 0
	self.pitch = opts.startPitch or 0.18
	self.zoom = 1
	self.height = 1
	self.autospin = opts.autospin ~= false

	local frame = opts.frame
	if frame then
		self.ownsFrame = false
	else
		frame = Instance.new("ViewportFrame")
		frame.Name = "ItemViewport"
		frame.BackgroundTransparency = 1
		frame.Size = UDim2.fromScale(1, 1)
		if parent then
			frame.Parent = parent
		end
		self.ownsFrame = true
	end
	self.frame = frame

	frame.BackgroundColor3 = Color3.fromRGB(52, 58, 74)
	frame.BackgroundTransparency = 0
	frame.Ambient = Color3.fromRGB(150, 155, 172)
	frame.LightColor = Color3.fromRGB(255, 250, 240)
	frame.LightDirection = Vector3.new(-0.35, -0.9, -0.3)

	local world = frame:FindFirstChildOfClass("WorldModel")
	if not world then
		world = Instance.new("WorldModel")
		world.Parent = frame
	end
	for _, child in ipairs(world:GetChildren()) do
		child:Destroy()
	end
	self.world = world

	local camera = frame:FindFirstChildOfClass("Camera")
	if not camera then
		camera = Instance.new("Camera")
		camera.Parent = frame
	end
	self.world = world
	camera.FieldOfView = 26
	frame.CurrentCamera = camera
	self.camera = camera

	local layer = Instance.new("TextButton")
	layer.Name = "InputLayer"
	layer.BackgroundTransparency = 1
	layer.Text = ""
	layer.AutoButtonColor = false
	layer.Size = UDim2.fromScale(1, 1)
	layer.ZIndex = frame.ZIndex + 1
	layer.Parent = frame
	self.layer = layer

	local lastMouse = nil
	local function pitchYaw(dx, dy)
		self.yaw = self.yaw - dx * 0.012
		self.pitch = math.clamp(self.pitch + dy * 0.010, PITCH_MIN, PITCH_MAX)
		self.dragging = true
		self:update()
	end

	self.conns = {}
	local function track(conn)
		self.conns[#self.conns + 1] = conn
		return conn
	end
	track(layer.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			lastMouse = UserInputService:GetMouseLocation()
			self.dragging = true
		end
	end))
	track(layer.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			lastMouse = nil
			self.dragging = false
		end
	end))
	track(UserInputService.InputChanged:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
			if not lastMouse then
				return
			end
			local now = UserInputService:GetMouseLocation()
			local dx, dy = now.X - lastMouse.X, now.Y - lastMouse.Y
			lastMouse = now
			if dx ~= 0 or dy ~= 0 then
				pitchYaw(dx, dy)
			end
		end
	end))
	track(UserInputService.InputChanged:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseWheel then
			self.zoom = math.clamp(self.zoom - input.Position.Z * 0.08, ZOOM_MIN, ZOOM_MAX)
			self:update()
		end
	end))
	self.spinConn = RunService.RenderStepped:Connect(function(dt)
		if self.autospin and not self.dragging and self.model then
			self.yaw = self.yaw + dt * AUTOSPIN_SPEED
			self:update()
		end
	end)

	return self
end

function ItemViewport:update()
	if not (self.camera and self.model) then
		return
	end
	-- 按视口宽高比取「刚好装下」的距离，避免大件被裁
	local size = self.frame and self.frame.AbsoluteSize or Vector2.new(300, 300)
	local aspect = 1
	if size.X > 0 and size.Y > 0 then
		aspect = size.X / size.Y
	end
	local maxDim = math.max(self.height or 1, 0.2)
	local halfTan = math.tan(math.rad(self.camera.FieldOfView) * 0.5)
	local fitV = maxDim / (2 * halfTan)
	local fitH = maxDim / (2 * halfTan * math.max(aspect, 0.05))
	local radius = math.max(fitV, fitH) * 1.18 * (self.zoom or 1)
	local cp, sp = math.cos(self.pitch), math.sin(self.pitch)
	local cy, sy = math.cos(self.yaw), math.sin(self.yaw)
	local offset = Vector3.new(radius * cp * sy, radius * sp, radius * cp * cy)
	self.camera.CFrame = CFrame.lookAt(offset, Vector3.new(0, 0, 0))
end

function ItemViewport:clear()
	if self.model then
		self.model:Destroy()
		self.model = nil
	end
end

local PARTICLE_STYLE = {
	Legendary = { texture = "rbxasset://textures/particles/sparkles_main.dds",
		color = Color3.fromRGB(255, 214, 96), rate = 9, speed = 0.55, size = 0.16, life = 1.4 },
	Mythic = { texture = "rbxasset://textures/particles/sparkles_main.dds",
		color = Color3.fromRGB(255, 84, 72), rate = 14, speed = 0.8, size = 0.20, life = 1.1 },
}

function ItemViewport:_spawnParticles(quality)
	local world = self.world
	if not world then return end
	local style = PARTICLE_STYLE[quality]
	local existing = world:FindFirstChild("QualityFx")
	if existing then existing:Destroy() end
	if not style then return end
	local holder = Instance.new("Part")
	holder.Name = "QualityFx"
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.CastShadow = false
	holder.Transparency = 1
	holder.Size = Vector3.new(0.1, 0.1, 0.1)
	holder.CFrame = CFrame.new(0, 0, 0)
	holder.Parent = world
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "Sparkles"
	emitter.Texture = style.texture
	emitter.Color = ColorSequence.new(style.color)
	emitter.Rate = style.rate
	emitter.Lifetime = NumberRange.new(style.life * 0.7, style.life)
	emitter.Speed = NumberRange.new(style.speed * 0.5, style.speed)
	emitter.SpreadAngle = Vector2.new(70, 70)
	emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, style.size), NumberSequenceKeypoint.new(1, 0) })
	emitter.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) })
	emitter.LightEmission = 0.6
	emitter.LightInfluence = 0
	emitter.Acceleration = Vector3.new(0, 0.35, 0)
	emitter.ZOffset = 1
	emitter.Parent = holder
	return holder
end

function ItemViewport:showModel(modelId, quality)
	self:clear()
	if not modelId then
		return nil
	end
	local holder = modelsFolder()
	if not holder then
		return nil
	end
	local template = holder:FindFirstChild(modelId)
	local used = modelId
	if not template and string.sub(modelId, -6) == "__worn" then
		local baseId = string.sub(modelId, 1, #modelId - 6)
		template = holder:FindFirstChild(baseId)
		if template then
			used = baseId
		end
	end
	if not template then
		local placeholderName = Config.Items and Config.Items.PLACEHOLDER_MODEL
		if placeholderName then
			template = holder:FindFirstChild(placeholderName)
			used = placeholderName
		end
	end
	if not template then
		return nil
	end

	local model = template:Clone()
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.Massless = true
		elseif d:IsA("Script") or d:IsA("LocalScript") then
			d:Destroy()
		end
	end
	if not model.PrimaryPart then
		model.PrimaryPart = model:FindFirstChildWhichIsA("BasePart")
	end
	model.Parent = self.world

	local ok, cf, size = pcall(function()
		return model:GetBoundingBox()
	end)
	if ok then
		local offset = -cf.Position
		for _, d in ipairs(model:GetDescendants()) do
			if d:IsA("BasePart") then
				d.CFrame = d.CFrame + offset
			end
		end
		self.height = math.max(size.X, size.Y, size.Z, 0.2)
	end
	self.model = model
	self:_spawnParticles(quality)
	self:update()
	return used
end

function ItemViewport:destroy()
	if self.conns then
		for _, conn in ipairs(self.conns) do
			pcall(function()
				conn:Disconnect()
			end)
		end
		self.conns = nil
	end
	if self.spinConn then
		self.spinConn:Disconnect()
		self.spinConn = nil
	end
	self:clear()
	if self.layer then
		self.layer:Destroy()
		self.layer = nil
	end
	if self.ownsFrame and self.frame then
		self.frame:Destroy()
	end
	self.frame = nil
end

return ItemViewport
