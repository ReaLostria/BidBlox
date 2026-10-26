-- SettingsPage：音量设置（持久化）
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Net = require(BidBlox:WaitForChild("Util"):WaitForChild("Net"))
local Loc = require(BidBlox:WaitForChild("Util"):WaitForChild("Loc"))
local Config = require(BidBlox:WaitForChild("Config"))
local PlayerState = require(BidBlox:WaitForChild("Modules"):WaitForChild("PlayerState"))
local SoundManager = require(BidBlox:WaitForChild("Util"):WaitForChild("SoundManager"))

local SettingsPage = {}
local connections = {}
local pending = {}
local applying = false

local function apply()
	if applying then return end
	applying = true
	task.delay(0.25, function()
		local patch = {}
		for key, value in pairs(pending) do if value ~= nil then patch[key] = value end end
		if next(patch) ~= nil then Net.fireServer("UpdateSettings", patch) end
		pending = {}
		applying = false
	end)
end

local function renderSlider(slider, value01)
	local percent = math.clamp(math.floor((value01 or 0) * 100 + 0.5), 0, 100)
	slider.fill.Size = UDim2.fromScale(percent / 100, 1)
	slider.valueLabel.Text = Loc.get("VALUE_PERCENT", { tostring(percent) })
	slider.value = percent
end

local function bindSlider(slider, key)
	slider.track.MouseButton1Click:Connect(function()
		local mouseX = game:GetService("UserInputService"):GetMouseLocation().X
		local ratio = math.clamp((mouseX - slider.track.AbsolutePosition.X) / math.max(1, slider.track.AbsoluteSize.X), 0, 1)
		renderSlider(slider, ratio)
		pending[key] = ratio
		SoundManager.play("UIToggle", 0.7)
		if SoundManager.setSfxVolume then SoundManager.setSfxVolume(ratio) end
		apply()
	end)
	slider.minusButton.MouseButton1Click:Connect(function()
		local value = math.clamp(slider.value - 5, 0, 100)
		renderSlider(slider, value / 100); pending[key] = value / 100; SoundManager.play("UIToggle", 0.7); apply()
	end)
	slider.plusButton.MouseButton1Click:Connect(function()
		local value = math.clamp(slider.value + 5, 0, 100)
		renderSlider(slider, value / 100); pending[key] = value / 100; SoundManager.play("UIToggle", 0.7); apply()
	end)
end

local function render(elements)
	elements = elements or SettingsPage.elements
	if elements == nil then return end
	local settings = PlayerState.localPlayer.settings or {}
	renderSlider(elements.sfxSlider, settings.sfxVolume or Config.Audio.SFX_VOLUME)
	renderSlider(elements.musicSlider, settings.musicVolume or Config.Audio.MUSIC_VOLUME)
	local muted = settings.muted == true
	elements.muteButton.Text = Loc.get("SETTINGS_TOGGLE", {
		Loc.get("SETTINGS_MUTE"),
		Loc.get(muted and "TOGGLE_ON" or "TOGGLE_OFF"),
	})
	elements.muteButton.BackgroundColor3 = muted and Config.UI.COLORS.Negative or Config.UI.COLORS.SurfaceHi
end

function SettingsPage.onRegistered(frame, elements)
	SettingsPage.frame = frame
	SettingsPage.elements = elements
	bindSlider(elements.sfxSlider, "sfxVolume")
	bindSlider(elements.musicSlider, "musicVolume")
	elements.muteButton.MouseButton1Click:Connect(function()
		local settings = PlayerState.localPlayer.settings or {}
		pending.muted = not (settings.muted == true)
		SoundManager.play("UIToggle", 0.8)
		apply()
	end)
	elements.backButton.MouseButton1Click:Connect(function()
		PlayerState.requestView("Lobby")
	end)
	table.insert(connections, PlayerState.subscribe("localPlayer", function()
		render(elements)
	end))
end

function SettingsPage.onShow(frame, elements)
	SettingsPage.elements = elements
	pending = {}
	render(elements)
end
function SettingsPage.onHide() end

return SettingsPage
