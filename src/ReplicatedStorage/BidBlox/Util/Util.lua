--[[
	Util
	通用工具：数值清洗、深拷贝、补间、格式化。纯函数，无状态。
]]

local TweenService = game:GetService("TweenService")
local Util = {}

--[[ 判断是否为可安全参与运算的有限数字（拦截 nil/字符串/NaN/±inf/table/boolean）]]
function Util.isFiniteNumber(value)
	if type(value) ~= "number" then return false end
	if value ~= value then return false end
	if value == math.huge or value == -math.huge then return false end
	return true
end

function Util.deepCopy(source, seen)
	if type(source) ~= "table" then return source end
	seen = seen or {}
	if seen[source] then return seen[source] end
	local copy = {}
	seen[source] = copy
	for key, value in pairs(source) do
		copy[key] = Util.deepCopy(value, seen)
	end
	return copy
end

function Util.addCorner(parent, radius)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = radius or UDim.new(0, 8)
	corner.Parent = parent
	return corner
end

function Util.addStroke(parent, color, thickness)
	local stroke = Instance.new("UIStroke")
	stroke.Color = color or Color3.fromRGB(255, 255, 255)
	stroke.Thickness = thickness or 1
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = parent
	return stroke
end

function Util.addPadding(parent, value)
	local pad = Instance.new("UIPadding")
	local v = value or UDim.new(0.03, 0)
	pad.PaddingTop = v
	pad.PaddingBottom = v
	pad.PaddingLeft = v
	pad.PaddingRight = v
	pad.Parent = parent
	return pad
end

function Util.tween(instance, properties, duration, style, direction)
	local info = TweenInfo.new(
		duration or 0.25,
		style or Enum.EasingStyle.Quad,
		direction or Enum.EasingDirection.Out
	)
	local tween = TweenService:Create(instance, info, properties)
	tween:Play()
	return tween
end

function Util.commaFormat(value)
	local number = math.floor(tonumber(value) or 0)
	local formatted = tostring(number)
	while true do
		local replaced
		formatted, replaced = string.gsub(formatted, "^(-?%d+)(%d%d%d)", "%1,%2")
		if replaced == 0 then break end
	end
	return formatted
end

function Util.round(value, decimals)
	local mult = 10 ^ (decimals or 0)
	return math.floor((tonumber(value) or 0) * mult + 0.5) / mult
end

--[[ 在区间内取随机浮点数 ]]
function Util.randomRange(min, max)
	return min + math.random() * (max - min)
end

--[[ 带超时的路径查找：复制顺序不确定时使用，绝不无限等待 ]]
function Util.waitForPath(root, path, timeout)
	local deadline = os.clock() + (timeout or 15)
	local current = root
	for _, segment in ipairs(string.split(path, ".")) do
		while true do
			local child = current:FindFirstChild(segment)
			if child ~= nil then
				current = child
				break
			end
			if os.clock() > deadline then
				return nil, segment
			end
			task.wait(0.1)
		end
	end
	return current, nil
end

--[[ 把 1..n 的列表压缩为可读字符串（调试用）]]
function Util.describeList(list, maxItems)
	local parts = {}
	for index, value in ipairs(list) do
		if maxItems and index > maxItems then
			table.insert(parts, "...")
			break
		end
		table.insert(parts, tostring(value))
	end
	return table.concat(parts, ", ")
end

return Util
