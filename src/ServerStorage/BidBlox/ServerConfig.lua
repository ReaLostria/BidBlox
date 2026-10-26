--[[
	ServerConfig
	服务端专用配置。放在 ServerStorage，客户端 ReplicatedStorage 里没有副本，
	正常玩家即使在 Studio / 执行器里翻 ReplicatedStorage 也看不到这些值。

	注意：客户端仍然可以看到 ReplicatedStorage.BidBlox.Config 里的一切，
	所以任何"不想被玩家知道"的数值都必须写在这个文件里，而不是 Config 里。
]]

local ServerConfig = {}

--[[ 测试账号：开发期专用，发布前必须把 ENABLED 改成 false ]]
ServerConfig.Testing = {
	ENABLED = true,
	ACCOUNT_IDS = { [314942171] = true },
	GRANT_COINS = 10000000,
	HIDE_FROM_LEADERBOARD = true,
}

--[[ 判定是否为测试账号（只认服务端拿到的 UserId，客户端无法伪造）]]
function ServerConfig.isTestAccount(userId)
	local testing = ServerConfig.Testing
	if testing.ENABLED ~= true then
		return false
	end
	local id = tonumber(userId)
	if id == nil then
		return false
	end
	return testing.ACCOUNT_IDS[id] == true
end

return ServerConfig
