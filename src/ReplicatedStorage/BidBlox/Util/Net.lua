--[[
	Net
	客户端 / 服务端通信层。
	约定：
	  * 客户端只能"请求"，绝不直接改权威状态
	  * 所有 Remote 必须先在 REMOTE_NAMES 登记，否则 Net.getRemote 直接报错
]]

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = {}
Net.isServer = RunService:IsServer()
Net.isClient = RunService:IsClient()

Net.REMOTE_NAMES = {
	-- 客户端 -> 服务端
	SubmitBid           = { className = "RemoteEvent",    direction = "ClientToServer" },
	RequestStartAuction = { className = "RemoteEvent",    direction = "ClientToServer" },
	JoinRoom            = { className = "RemoteEvent",    direction = "ClientToServer" },
	LeaveRoom           = { className = "RemoteEvent",    direction = "ClientToServer" },
	SellItem            = { className = "RemoteEvent",    direction = "ClientToServer" },
	SellItems           = { className = "RemoteEvent",    direction = "ClientToServer" },
	ViewSelf            = { className = "RemoteEvent",    direction = "ClientToServer" },
	SelectLot           = { className = "RemoteEvent",    direction = "ClientToServer" },
	BuyUpgrade          = { className = "RemoteEvent",    direction = "ClientToServer" },
	UpdateSettings      = { className = "RemoteEvent",    direction = "ClientToServer" },
	RedeemCode          = { className = "RemoteEvent",    direction = "ClientToServer" },
	CommitHaul          = { className = "RemoteEvent",    direction = "ClientToServer" },
	-- 批 3：物品锁定 / 物品栏排序偏好
	LockItem            = { className = "RemoteEvent",    direction = "ClientToServer" },
	SetSortMode         = { className = "RemoteEvent",    direction = "ClientToServer" },
	-- 服务端 -> 客户端
	UpdateRoomState     = { className = "RemoteEvent",    direction = "ServerToClient" },
	SyncPlayerData      = { className = "RemoteEvent",    direction = "ServerToClient" },
	AuctionResult       = { className = "RemoteEvent",    direction = "ServerToClient" },
	BidFeed             = { className = "RemoteEvent",    direction = "ServerToClient" },
	GameEvent           = { className = "RemoteEvent",    direction = "ServerToClient" },
	-- 只读查询
	RequestSnapshot     = { className = "RemoteFunction", direction = "ClientToServer" },
}

local resolved = {}

--[[ 服务端启动自检：登记的 Remote 必须齐全且类型正确 ]]
function Net.validateRemotes()
	local root = ReplicatedStorage:FindFirstChild("BidBlox")
	local remotes = root and root:FindFirstChild("Remotes")
	if not remotes then
		return false, "ReplicatedStorage.BidBlox.Remotes is missing"
	end
	local problems = {}
	for name, spec in pairs(Net.REMOTE_NAMES) do
		local instance = remotes:FindFirstChild(name)
		if instance == nil then
			table.insert(problems, "missing remote: " .. name)
		elseif not instance:IsA(spec.className) then
			table.insert(problems, string.format("remote %s should be %s but is %s", name, spec.className, instance.ClassName))
		end
	end
	if #problems > 0 then
		return false, table.concat(problems, "; ")
	end
	return true, "ok"
end

function Net.getRemote(name)
	local spec = Net.REMOTE_NAMES[name]
	if spec == nil then
		error(string.format("BidBlox.Net: Undefined remote [%s]. Register it in Net.REMOTE_NAMES first.", tostring(name)))
	end
	local cached = resolved[name]
	if cached and cached.Parent then
		return cached
	end

	local root = ReplicatedStorage:WaitForChild("BidBlox", 10)
	assert(root, "BidBlox.Net: ReplicatedStorage.BidBlox not found")
	local remotes = root:WaitForChild("Remotes", 10)
	assert(remotes, "BidBlox.Net: Remotes folder not found")

	local instance = remotes:WaitForChild(name, 10)
	assert(instance, string.format("BidBlox.Net: Remote [%s] not found", name))
	assert(instance:IsA(spec.className), string.format("BidBlox.Net: Remote [%s] has wrong class", name))

	resolved[name] = instance
	return instance
end

-- ===== 服务端 API =====

--[[
	服务端兜底：登记的 Remote 实例缺失时按规格补建。
	场景：磁盘镜像里新增了 Remote（Rojo 只同步脚本，不建 ReplicatedStorage 里的实例），
	若等 Studio 里手工创建，Bootstrap 的 WaitForChild 会直接 assert 失败把服务端打挂。
	只在服务端调用；创建后实例会复制给客户端，客户端 WaitForChild 照常命中。
]]
function Net.ensureRemote(name)
	assert(Net.isServer, "Net.ensureRemote is server-only")
	local spec = Net.REMOTE_NAMES[name]
	if spec == nil then
		error(string.format("BidBlox.Net: Undefined remote [%s]. Register it in Net.REMOTE_NAMES first.", tostring(name)))
	end
	local root = ReplicatedStorage:WaitForChild("BidBlox", 10)
	if root == nil then return nil end
	local remotes = root:WaitForChild("Remotes", 10)
	if remotes == nil then return nil end
	local instance = remotes:FindFirstChild(name)
	if instance == nil then
		instance = Instance.new(spec.className)
		instance.Name = name
		instance.Parent = remotes
		print(string.format("BidBlox.Net: Remote [%s] missing, created at runtime", name))
	end
	resolved[name] = instance
	return instance
end

function Net.fireClient(player, name, ...)
	assert(Net.isServer, "Net.fireClient is server-only")
	Net.getRemote(name):FireClient(player, ...)
end

function Net.fireAllClients(name, ...)
	assert(Net.isServer, "Net.fireAllClients is server-only")
	local remote = Net.getRemote(name)
	assert(remote:IsA("RemoteEvent"), "FireAllClients requires a RemoteEvent")
	remote:FireAllClients(...)
end

--[[ 只发给指定的一批玩家（房间隔离的关键：不同房间的玩家看到不同状态）]]
function Net.fireClients(players, name, ...)
	assert(Net.isServer, "Net.fireClients is server-only")
	local remote = Net.getRemote(name)
	for _, player in ipairs(players) do
		if player and player.Parent then
			remote:FireClient(player, ...)
		end
	end
end

function Net.onServerEvent(name, callback)
	assert(Net.isServer, "Net.onServerEvent is server-only")
	return Net.getRemote(name).OnServerEvent:Connect(callback)
end

function Net.onServerInvoke(name, callback)
	assert(Net.isServer, "Net.onServerInvoke is server-only")
	local remote = Net.getRemote(name)
	assert(remote:IsA("RemoteFunction"), "OnServerInvoke requires a RemoteFunction")
	remote.OnServerInvoke = callback
end

-- ===== 客户端 API =====

function Net.fireServer(name, ...)
	assert(Net.isClient, "Net.fireServer is client-only")
	Net.getRemote(name):FireServer(...)
end

function Net.invokeServer(name, ...)
	assert(Net.isClient, "Net.invokeServer is client-only")
	return Net.getRemote(name):InvokeServer(...)
end

function Net.onClientEvent(name, callback)
	assert(Net.isClient, "Net.onClientEvent is client-only")
	return Net.getRemote(name).OnClientEvent:Connect(callback)
end

return Net
