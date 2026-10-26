--[[
	SoundManager
	音效与音乐管理器（单例）。

	结构：
	  ReplicatedStorage/BidBlox/Audio/SFX   —— 音效占位 Sound
	  ReplicatedStorage/BidBlox/Audio/Music —— 音乐占位 Sound（当前为空）

	能力：
	  * play(name) / stop(name) / stopAll()
	  * setSfxVolume / setMusicVolume / setMuted（与设置模块联动）
	  * 音量与静音状态来自玩家数据（服务端持久化）

	容错：SoundId 为 0 或播放失败时静默跳过，绝不报错阻断游戏。
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))

local SoundManager = {}

SoundManager.sfxVolume = Config.Audio.SFX_VOLUME
SoundManager.musicVolume = Config.Audio.MUSIC_VOLUME
SoundManager.muted = false
SoundManager.sfxFolder = nil
SoundManager.musicFolder = nil

local activeMusic = nil

function SoundManager.init()
	local audio = BidBlox:FindFirstChild("Audio")
	SoundManager.sfxFolder = audio and audio:FindFirstChild("SFX") or nil
	SoundManager.musicFolder = audio and audio:FindFirstChild("Music") or nil
	return true
end

--[[ 按名称播放一次音效 ]]
function SoundManager.play(name, volumeScale)
	if SoundManager.muted then return false end
	local folder = SoundManager.sfxFolder
	if folder == nil then return false end

	local template = folder:FindFirstChild(name)
	if template == nil or not template:IsA("Sound") then
		return false
	end

	local effective = SoundManager.sfxVolume * (volumeScale or 1)
	if effective <= 0 then return false end

	-- 占位音效（SoundId 为空）直接返回：不创建实例、不触发资源加载
	if template.SoundId == "" or template.SoundId == "rbxassetid://0" then
		return false
	end

	-- 用临时副本播放，避免多次触发互相打断
	local sound = template:Clone()
	sound.Volume = math.clamp(effective, 0, 1)
	sound.Parent = SoundService

	sound:Play()
	task.delay(6, function()
		if sound and sound.Parent then sound:Destroy() end
	end)
	return true
end

function SoundManager.stop(name)
	if SoundManager.sfxFolder == nil then return false end
	for _, sound in ipairs(SoundService:GetChildren()) do
		if sound:IsA("Sound") and sound.Name == name then
			sound:Stop()
			sound:Destroy()
		end
	end
	return true
end

function SoundManager.setSfxVolume(value)
	SoundManager.sfxVolume = math.clamp(tonumber(value) or 0, 0, 1)
end

function SoundManager.setMusicVolume(value)
	SoundManager.musicVolume = math.clamp(tonumber(value) or 0, 0, 1)
	if activeMusic then
		activeMusic.Volume = SoundManager.muted and 0 or SoundManager.musicVolume
	end
end

function SoundManager.setMuted(muted)
	SoundManager.muted = muted == true
	if activeMusic then
		activeMusic.Volume = SoundManager.muted and 0 or SoundManager.musicVolume
	end
end

--[[ 一次性套用玩家保存的设置 ]]
function SoundManager.applySettings(settings)
	if type(settings) ~= "table" then return end
	SoundManager.setSfxVolume(settings.sfxVolume)
	SoundManager.setMusicVolume(settings.musicVolume)
	SoundManager.setMuted(settings.muted)
end

return SoundManager
