-- BTM専用 ESP + 距離(studs)表示 完成版 (PlaceId: 115743386966044)
-- チラつき防止済み + ミミック属性/未変身判別対応

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer

local Config = {
	BTMPlaceId = 115743386966044,
	ScanInterval = 0.5,       -- キャラ・属性の監視間隔（秒）
	DistanceInterval = 0.15,  -- 距離テキストの更新間隔（秒）
	DefaultEnabled = true,
	MaxDistance = 0,          -- 0 = 無制限。例: 400 で 400 studs 以内のみ表示
	Colors = {
		Survivor     = Color3.fromRGB(0, 220, 255), -- 青
		Monster      = Color3.fromRGB(255, 50, 50),  -- 赤
		MimicPending = Color3.fromRGB(255, 185, 0),  -- 黄（未変身/判別待ち用）
	},
	ShowSelf = false,
	OnlyInBTMPlace = true,
}

local HL_NAME = "__BTM_ESP_HL"
local BB_NAME = "__BTM_ESP_BB"
local GUI_NAME = "__BTM_ESP_GUI"

local state = {
	Enabled = Config.DefaultEnabled,
	Tracked = {}, -- [Model] = { anchor = BasePart, baseText = string, color = Color3 }
}

local function hasHumanoid(model)
	return model and model:IsA("Model") and model:FindFirstChildOfClass("Humanoid") ~= nil
end

local function getMonsterInfo(model, plr)
	if not model or not model:IsA("Model") then
		return false, nil
	end

	local btmMonster = model:GetAttribute("BTMMonster")
	local monsterType = model:GetAttribute("MonsterType")
	local monsterId = model:GetAttribute("MonsterId")
	local isMimicAttr = model:GetAttribute("BTMMimic") == true
		or model:GetAttribute("MimicReveal") ~= nil
		or model:GetAttribute("MimicGrowTo") ~= nil
		or model:GetAttribute("MimicHandoverAt") ~= nil
		or model:GetAttribute("MimicHeadRoll") ~= nil

	local isMonster = (btmMonster ~= nil)
		or (monsterType ~= nil)
		or (monsterId ~= nil)
		or isMimicAttr

	if isMonster then
		local mType = btmMonster or monsterType or (isMimicAttr and "Mimic" or "Monster")
		local mState = model:GetAttribute("MonsterState")
		return true, {
			kind = "Monster",
			label = mState
				and string.format("[MONSTER] %s (%s)", tostring(mType), tostring(mState))
				or string.format("[MONSTER] %s", tostring(mType)),
		}
	end

	-- 変身前ミミックの保険：Player側にミミック兆候があるがモデルにまだ属性が付いていない場合
	if plr then
		local plrMimic = plr:GetAttribute("BTMMimic") == true
			or plr:GetAttribute("BTMMonster") == "Mimic"
			or plr:GetAttribute("MonsterType") == "Mimic"
		if plrMimic then
			return true, {
				kind = "MimicPending",
				label = string.format("[MIMIC?] %s", plr.DisplayName),
			}
		end
	end

	return false, nil
end

local function getAnchor(model)
	if not model then return nil end
	return model:FindFirstChild("HumanoidRootPart")
		or model:FindFirstChild("RootPart")
		or model.PrimaryPart
		or model:FindFirstChildWhichIsA("BasePart")
end

local function getOriginPosition()
	local myChar = Workspace:FindFirstChild(LocalPlayer.Name) or LocalPlayer.Character
	local myRoot = myChar and (myChar:FindFirstChild("HumanoidRootPart") or myChar:FindFirstChild("RootPart") or myChar.PrimaryPart)
	if myRoot and myRoot:IsA("BasePart") then
		return myRoot.Position
	end
	local cam = Workspace.CurrentCamera
	return cam and cam.CFrame.Position or nil
end

local function clearEspOnModel(model)
	if not model then return end
	local hl = model:FindFirstChild(HL_NAME)
	if hl then hl:Destroy() end
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BillboardGui") and desc.Name == BB_NAME then
			desc:Destroy()
		end
	end
end

local function clearAllEsp()
	for model in pairs(state.Tracked) do
		clearEspOnModel(model)
		state.Tracked[model] = nil
	end
	for _, child in ipairs(Workspace:GetChildren()) do
		if child:IsA("Model") and (child:FindFirstChild(HL_NAME) or child:FindFirstChildWhichIsA("BillboardGui", true)) then
			clearEspOnModel(child)
		end
	end
end

local function setEspVisible(model, entry, visible)
	local hl = model:FindFirstChild(HL_NAME)
	if hl then
		hl.Enabled = visible
	end
	local bb = entry.anchor and entry.anchor:FindFirstChild(BB_NAME)
	if bb and bb:IsA("BillboardGui") then
		bb.Enabled = visible
	end
end

local function applyEsp(model, baseText, color)
	if not hasHumanoid(model) then return end
	local anchor = getAnchor(model)
	if not anchor then return end

	local hl = model:FindFirstChild(HL_NAME)
	if not hl then
		hl = Instance.new("Highlight")
		hl.Name = HL_NAME
		hl.Adornee = model
		hl.OutlineColor = Color3.new(1, 1, 1)
		hl.FillTransparency = 0.55
		hl.OutlineTransparency = 0
		hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		hl.Parent = model
	end
	hl.FillColor = color
	hl.Enabled = true

	local bb = anchor:FindFirstChild(BB_NAME)
	local label
	if not bb then
		bb = Instance.new("BillboardGui")
		bb.Name = BB_NAME
		bb.Adornee = anchor
		bb.Size = UDim2.new(0, 220, 0, 46)
		bb.StudsOffset = Vector3.new(0, 5.2, 0)
		bb.AlwaysOnTop = true
		bb.Parent = anchor

		label = Instance.new("TextLabel")
		label.Name = "Label"
		label.Size = UDim2.new(1, 0, 1, 0)
		label.BackgroundTransparency = 1
		label.TextStrokeTransparency = 0.15
		label.Font = Enum.Font.GothamBold
		label.TextSize = 13
		label.TextWrapped = true
		label.Parent = bb

		local origin = getOriginPosition()
		if origin then
			local studs = math.floor((anchor.Position - origin).Magnitude + 0.5)
			label.Text = string.format("%s\n[%d studs]", baseText, studs)
		else
			label.Text = baseText
		end
	else
		label = bb:FindFirstChild("Label")
	end

	bb.Enabled = true

	if label then
		label.TextColor3 = color
	end

	state.Tracked[model] = {
		anchor = anchor,
		baseText = baseText,
		color = color,
	}
end

local function updateBtmEsp()
	if Config.OnlyInBTMPlace and game.PlaceId ~= Config.BTMPlaceId then
		clearAllEsp()
		return
	end

	local active = {}

	for _, plr in ipairs(Players:GetPlayers()) do
		if Config.ShowSelf or plr ~= LocalPlayer then
			local char = Workspace:FindFirstChild(plr.Name) or plr.Character
			if hasHumanoid(char) then
				active[char] = true
				local isMonster, info = getMonsterInfo(char, plr)
				if isMonster and info then
					local color = (info.kind == "MimicPending") and Config.Colors.MimicPending or Config.Colors.Monster
					applyEsp(char, info.label, color)
				else
					applyEsp(char, plr.DisplayName, Config.Colors.Survivor)
				end
			end
		end
	end

	for model in pairs(state.Tracked) do
		if not active[model] or not model.Parent then
			clearEspOnModel(model)
			state.Tracked[model] = nil
		end
	end
end

local function updateDistances()
	if not state.Enabled then return end
	local origin = getOriginPosition()
	if not origin then return end

	for model, entry in pairs(state.Tracked) do
		if not model or not model.Parent or not entry.anchor or not entry.anchor.Parent then
			state.Tracked[model] = nil
		else
			local dist = (entry.anchor.Position - origin).Magnitude
			local withinRange = (Config.MaxDistance <= 0) or (dist <= Config.MaxDistance)
			setEspVisible(model, entry, withinRange)

			if withinRange then
				local bb = entry.anchor:FindFirstChild(BB_NAME)
				local label = bb and bb:FindFirstChild("Label")
				if label then
					local studs = math.floor(dist + 0.5)
					local nextText = string.format("%s\n[%d studs]", entry.baseText, studs)
					if label.Text ~= nextText then
						label.Text = nextText
					end
					label.TextColor3 = entry.color
				end
			end
		end
	end
end

local function createGui()
	local parentGui
	pcall(function()
		if gethui then
			parentGui = gethui()
		end
	end)
	if not parentGui then
		local ok, cg = pcall(function() return CoreGui end)
		parentGui = (ok and cg) or LocalPlayer:WaitForChild("PlayerGui")
	end

	local old = parentGui:FindFirstChild(GUI_NAME)
	if old then old:Destroy() end

	local sg = Instance.new("ScreenGui")
	sg.Name = GUI_NAME
	sg.ResetOnSpawn = false
	sg.Parent = parentGui

	local frame = Instance.new("Frame")
	frame.Size = UDim2.new(0, 196, 0, 74)
	frame.Position = UDim2.new(1, -212, 0, 24)
	frame.BackgroundColor3 = Color3.fromRGB(22, 24, 30)
	frame.BorderSizePixel = 0
	frame.Active = true
	frame.Draggable = true
	frame.Parent = sg

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = frame

	local status = Instance.new("TextLabel")
	status.Size = UDim2.new(1, -16, 0, 22)
	status.Position = UDim2.new(0, 8, 0, 6)
	status.BackgroundTransparency = 1
	status.TextXAlignment = Enum.TextXAlignment.Left
	status.Font = Enum.Font.GothamBold
	status.TextSize = 12
	status.TextColor3 = Color3.fromRGB(220, 225, 235)
	status.Text = string.format("BTM ESP | Place:%d", game.PlaceId)
	status.Parent = frame

	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, -16, 0, 30)
	btn.Position = UDim2.new(0, 8, 0, 34)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 13
	btn.TextColor3 = Color3.new(1, 1, 1)
	btn.BorderSizePixel = 0
	btn.Parent = frame

	local btnCorner = Instance.new("UICorner")
	btnCorner.CornerRadius = UDim.new(0, 6)
	btnCorner.Parent = btn

	local function refresh()
		if state.Enabled then
			btn.Text = "BTM ESP: ON"
			btn.BackgroundColor3 = Color3.fromRGB(32, 145, 92)
		else
			btn.Text = "BTM ESP: OFF"
			btn.BackgroundColor3 = Color3.fromRGB(155, 48, 58)
		end
	end

	btn.MouseButton1Click:Connect(function()
		state.Enabled = not state.Enabled
		if not state.Enabled then
			clearAllEsp()
		else
			updateBtmEsp()
			updateDistances()
		end
		refresh()
	end)

	refresh()
end

createGui()

task.spawn(function()
	while true do
		if state.Enabled then
			updateBtmEsp()
		end
		task.wait(Config.ScanInterval)
	end
end)

task.spawn(function()
	while true do
		if state.Enabled then
			updateDistances()
		end
		task.wait(Config.DistanceInterval)
	end
end)
