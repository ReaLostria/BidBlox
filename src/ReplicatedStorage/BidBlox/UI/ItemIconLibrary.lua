-- ItemIconLibrary
-- 运行时用 EditableImage 生成真正的位图图标（64x64 像素画）。
-- 这么做是因为本机访问不了资源 CDN：rbxassetid 一律 SslConnectFail，
-- 而 rbxasset:// 内置贴图只有笑脸/白圆这类通用图，做不了物品美术。
-- EditableImage 完全本地生成，不下载任何东西，所以离线也能显示真图。
--
-- 每个图标由 2~5 个基础形状叠加 + 描边 + 高光构成，
-- 目标是"小尺寸下可辨认"，而不是写实。

local AssetService = game:GetService("AssetService")

local ItemIconLibrary = {}

local SIZE = 64
local cache = {}          -- archetype -> Content
local failed = false      -- 环境不支持时降级

-- 关键字 -> 形状原型（按物品 id 匹配，先命中先返回）
local RULES = {
	{ "ring", { "ring", "necklace", "amulet", "watch", "compass" } },
	{ "crown", { "crown" } },
	{ "blade", { "dagger", "excalibur", "sword", "spoon" } },
	{ "shield", { "shield", "armor", "cloak", "shirt", "boots" } },
	{ "bottle", { "bottle", "potion", "mug", "can", "lamp" } },
	{ "hammer", { "hammer", "nail" } },
	{ "gem", { "orb", "gem", "feather", "flame", "crystal" } },
	{ "scroll", { "scroll", "map", "grimoire", "book" } },
	{ "crate", { "crate", "box", "chair", "sock" } },
}

-- 按体积兜底的顺序
local BY_CAPACITY = { "ring", "gem", "blade", "crate", "shield", "bottle" }

function ItemIconLibrary.archetypeFor(itemId, capacity)
	if type(itemId) == "string" then
		local lower = string.lower(itemId)
		for _, rule in ipairs(RULES) do
			for _, keyword in ipairs(rule[2]) do
				if string.find(lower, keyword, 1, true) then
					return rule[1]
				end
			end
		end
	end
	local index = math.clamp(math.floor(tonumber(capacity) or 1), 1, #BY_CAPACITY)
	return BY_CAPACITY[index]
end

-- ================= 像素绘制基础 =================
local function shade(color, factor)
	return Color3.new(
		math.clamp(color.R * factor, 0, 1),
		math.clamp(color.G * factor, 0, 1),
		math.clamp(color.B * factor, 0, 1)
	)
end

local Canvas = {}
Canvas.__index = Canvas

local function newCanvas()
	return setmetatable({ buf = buffer.create(SIZE * SIZE * 4) }, Canvas)
end

function Canvas:set(x, y, color, alpha)
	x = math.floor(x)
	y = math.floor(y)
	if x < 0 or y < 0 or x >= SIZE or y >= SIZE then return end
	local offset = (y * SIZE + x) * 4
	buffer.writeu8(self.buf, offset, math.floor(color.R * 255 + 0.5))
	buffer.writeu8(self.buf, offset + 1, math.floor(color.G * 255 + 0.5))
	buffer.writeu8(self.buf, offset + 2, math.floor(color.B * 255 + 0.5))
	buffer.writeu8(self.buf, offset + 3, alpha == nil and 255 or alpha)
end

function Canvas:ellipse(cx, cy, rx, ry, color, alpha)
	for y = math.floor(cy - ry), math.ceil(cy + ry) do
		for x = math.floor(cx - rx), math.ceil(cx + rx) do
			local dx = (x - cx) / math.max(0.001, rx)
			local dy = (y - cy) / math.max(0.001, ry)
			if dx * dx + dy * dy <= 1 then
				self:set(x, y, color, alpha)
			end
		end
	end
end

function Canvas:rect(x0, y0, x1, y1, color, alpha)
	for y = math.floor(y0), math.ceil(y1) do
		for x = math.floor(x0), math.ceil(x1) do
			self:set(x, y, color, alpha)
		end
	end
end

-- 描边：把已有不透明区域的边缘压暗（先收集再写，避免边画边改）
function Canvas:outline(color)
	local edges = {}
	for y = 0, SIZE - 1 do
		for x = 0, SIZE - 1 do
			local offset = (y * SIZE + x) * 4
			local alpha = buffer.readu8(self.buf, offset + 3)
			if alpha > 0 then
				local isEdge = false
				for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
					local nx, ny = x + d[1], y + d[2]
					if nx < 0 or ny < 0 or nx >= SIZE or ny >= SIZE then
						isEdge = true
					else
						local nOffset = (ny * SIZE + nx) * 4
						if buffer.readu8(self.buf, nOffset + 3) == 0 then isEdge = true end
					end
					if isEdge then break end
				end
				if isEdge then table.insert(edges, { x, y }) end
			end
		end
	end
	for _, e in ipairs(edges) do
		self:set(e[1], e[2], color)
	end
end

-- ================= 各形状 =================
-- 每个原型一套配色，形状和颜色双重区分
local PALETTE = {
	ring   = Color3.fromRGB(226, 190, 96),   -- 金
	crown  = Color3.fromRGB(238, 200, 72),   -- 亮金
	blade  = Color3.fromRGB(196, 206, 220),  -- 钢
	shield = Color3.fromRGB(176, 92, 74),    -- 铜红
	bottle = Color3.fromRGB(104, 190, 132),  -- 药绿
	hammer = Color3.fromRGB(150, 158, 168),  -- 铁灰
	gem    = Color3.fromRGB(96, 168, 226),   -- 蓝宝石
	scroll = Color3.fromRGB(214, 196, 150),  -- 羊皮纸
	crate  = Color3.fromRGB(158, 116, 74),   -- 木
}

local BASE = Color3.fromRGB(214, 178, 92)

local PAINTERS = {}

PAINTERS.ring = function(c, color)
	-- 一次性按半径生成环，避免"先画实心再挖洞"留下的描边伪影
	local outer, inner = 23.0, 12.0
	for y = 0, SIZE - 1 do
		for x = 0, SIZE - 1 do
			local dx, dy = x - 31.5, y - 32
			local d = math.sqrt(dx * dx + dy * dy)
			if d <= outer and d >= inner then
				-- 左上偏亮、右下偏暗，制造金属体积感
				local light = 1.0 - ((dx + dy) / (outer * 2)) * 0.5
				c:set(x, y, shade(color, light))
			end
		end
	end
	-- 高光弧
	for angle = -2.6, -1.5, 0.02 do
		local hx = 31.5 + math.cos(angle) * 18
		local hy = 32 + math.sin(angle) * 18
		c:ellipse(hx, hy, 2.2, 2.2, shade(color, 1.6), 200)
	end
end

PAINTERS.gem = function(c, color)
	-- 菱形宝石：上宽下尖
	for y = 12, 52 do
		local t = (y - 12) / 40
		local halfWidth = 20 * (1 - math.abs(t - 0.35) * 1.2)
		if halfWidth > 0 then
			c:rect(32 - halfWidth, y, 32 + halfWidth, y, color)
		end
	end
	c:rect(18, 22, 28, 30, shade(color, 1.35))
	c:rect(34, 24, 42, 28, shade(color, 1.2))
end

PAINTERS.blade = function(c, color)
	c:rect(29, 10, 35, 44, color)           -- 剑身
	c:rect(30, 12, 32, 40, shade(color, 1.4))
	c:rect(22, 44, 42, 49, Color3.fromRGB(120, 96, 60))  -- 护手
	c:rect(29, 49, 35, 56, Color3.fromRGB(90, 70, 44))   -- 柄
end

PAINTERS.shield = function(c, color)
	c:rect(16, 12, 48, 34, color)
	for y = 34, 52 do
		local t = (y - 34) / 18
		local halfWidth = 16 * (1 - t)
		c:rect(32 - halfWidth, y, 32 + halfWidth, y, color)
	end
	c:rect(20, 16, 30, 34, shade(color, 1.3))
	c:rect(30, 18, 44, 20, shade(color, 1.15))
end

PAINTERS.bottle = function(c, color)
	c:rect(26, 8, 38, 16, shade(color, 0.8))   -- 瓶口
	c:rect(24, 16, 40, 54, color)              -- 瓶身
	c:rect(26, 20, 32, 48, shade(color, 1.25)) -- 高光
	c:rect(34, 40, 40, 50, shade(color, 0.7))
end

PAINTERS.crate = function(c, color)
	c:rect(14, 16, 50, 50, color)
	for y = 22, 46, 8 do
		c:rect(14, y, 50, y + 1, shade(color, 0.65))
	end
	c:rect(14, 16, 16, 50, shade(color, 0.65))
	c:rect(48, 16, 50, 50, shade(color, 0.65))
	c:rect(18, 20, 26, 26, shade(color, 1.25))
end

PAINTERS.crown = function(c, color)
	c:rect(14, 30, 50, 50, color)
	for i = 0, 2 do
		local cx = 20 + i * 12
		for y = 14, 30 do
			local t = (y - 14) / 16
			local halfWidth = 5 * t
			c:rect(cx - halfWidth, y, cx + halfWidth, y, color)
		end
	end
	c:rect(18, 40, 46, 43, shade(color, 1.3))
	c:set(20, 46, Color3.fromRGB(200, 60, 60)); c:set(21, 46, Color3.fromRGB(200, 60, 60))
	c:set(32, 46, Color3.fromRGB(80, 140, 220)); c:set(33, 46, Color3.fromRGB(80, 140, 220))
	c:set(44, 46, Color3.fromRGB(90, 200, 120)); c:set(45, 46, Color3.fromRGB(90, 200, 120))
end

PAINTERS.hammer = function(c, color)
	c:rect(28, 20, 36, 56, Color3.fromRGB(120, 96, 60))  -- 柄
	c:rect(14, 12, 50, 28, color)                          -- 锤头
	c:rect(16, 14, 24, 24, shade(color, 1.3))
end

PAINTERS.scroll = function(c, color)
	c:rect(18, 16, 46, 50, color)
	c:rect(22, 22, 42, 24, shade(color, 0.7))
	c:rect(22, 30, 42, 32, shade(color, 0.7))
	c:rect(22, 38, 40, 40, shade(color, 0.7))
	c:ellipse(18, 33, 5, 18, shade(color, 0.85))
	c:ellipse(46, 33, 5, 18, shade(color, 0.85))
end

-- ================= 生成 =================
local function paint(archetype, color)
	local canvas = newCanvas()
	local painter = PAINTERS[archetype] or PAINTERS.gem
	painter(canvas, color)
	-- 环形自带明暗过渡，再描边会糊成一团
	if archetype ~= "ring" then
		canvas:outline(shade(color, 0.25))
	end
	return canvas
end

function ItemIconLibrary.get(archetype, tint)
	if failed then return nil end
	local key = archetype or "gem"
	if cache[key] then return cache[key] end

	local ok, content = pcall(function()
		local canvas = paint(key, tint or PALETTE[key] or BASE)
		local editable = AssetService:CreateEditableImage({ Size = Vector2.new(SIZE, SIZE) })
		editable:WritePixelsBuffer(Vector2.zero, Vector2.new(SIZE, SIZE), canvas.buf)
		return Content.fromObject(editable)
	end)

	if not ok or content == nil then
		failed = true
		warn("BidBlox: EditableImage unavailable, falling back to shape glyphs - " .. tostring(content):sub(1, 120))
		return nil
	end

	cache[key] = content
	return content
end

function ItemIconLibrary.isAvailable()
	return not failed
end

function ItemIconLibrary.clearCache()
	cache = {}
	failed = false
end

return ItemIconLibrary
