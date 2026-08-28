--[[
	══════════════════════════════════════════════════════════════
	 ██╗██╗   ██╗███████╗████████╗ █████╗ ██████╗  ██████╗██╗  ██╗
	 ██║██║   ██╗██╔════╝╚══██╔══╝██╔══██╗██╔══██╗██╔════╝██║  ██║
	 ██║██║   ██╗█████╗     ██║   ███████║██████╔╝██║     ███████║
	 ██║╚██╗ ██╔╝██╔══╝     ██║   ██╔══██║██╔══██╗██║     ██╔══██║
	 ██║ ╚████╔╝ ███████╗   ██║   ██║  ██║██║  ██╗╚██████╗██║  ██║
	 ╚═╝  ╚═══╝  ╚══════╝   ╚═╝   ╚═╝  ╚═╝╚═╝  ╚═╝ ╚═════╝╚═╝  ╚═╝
	══════════════════════════════════════════════════════════════
	Strength Hub v1.0 · Velvet UI 版
	仅用于个人服务器进行测试
	══════════════════════════════════════════════════════════════
	UI 层已套用 Velvet UI Library (github.com/DexCodeSX/Velvet)
	  ▸ 深色玻璃拟态风格, 9 套内置主题实时切换
	  ▸ PC + 手机自适应, 侧边栏标签 (手机为图标栏)
	  ▸ 顶栏实时搜索, 按元素名过滤所有控件
	  ▸ 通知 / 日志 / 数据面板使用 Velvet 原生组件
	  ▸ RightShift 开关界面 (手机端点悬浮胶囊)

	后端逻辑与原版完全一致 (自动定位 Knit 服务, 不写死版本号):
	  ▸ 自动点击      —— 可调速度/每次连发数
	  ▸ 一键爆发      —— 50/100/200 连点瞬间刷力量
	  ▸ 自动买刀      —— 自动购买买得起的最高伤害 Cutter
	  ▸ 实时数据面板  —— 力量/等级/金钱/倍率/会话统计
	  ▸ 训练区监控    —— 显示当前训练区与倍率
	  ▸ 扭蛋票监控    —— 有票自动提醒
	  ▸ 远程扫描器    —— 一键列出游戏全部远程(含未知的)
	  ▸ 远程测试器    —— 手动调用任意远程(进阶玩法)
	  ▸ 远程监控台    —— 实时抓包所有进出通信
	  ▸ 通知捕获      —— 拦截游戏内通知
	  ▸ 防挂机 / 自动重连 / 无限跳 / 穿墙 / 移速
	  ▸ 配置保存      —— 记住你的设置

	使用方法:
	  1. 执行器执行本文件 (Velvet 库会自动从 GitHub 拉取)
	  2. PC 按 RightShift 开关界面; 手机端点右侧悬浮胶囊
	  3. 左侧标签切换: 主要/商店/数据/监控/玩家/设置
	══════════════════════════════════════════════════════════════
]]

-- ═══════════════════════════ Velvet UI 加载 ═══════════════════════════
local repo = "https://raw.githubusercontent.com/DexCodeSX/Velvet/main/"

local okVelvet, Velvet = pcall(function()
	return loadstring(game:HttpGet(repo .. "Library.lua"))()
end)
if not okVelvet or type(Velvet) ~= "table" then
	warn("[StrengthHub] Velvet UI 库加载失败, 脚本终止 (检查网络 / 执行器 HttpGet 支持)")
	return
end

local okIcons, Icons = pcall(function()
	return loadstring(game:HttpGet(repo .. "addons/Icons.lua"))()
end)
if okIcons and type(Icons) == "table" then
	pcall(function() Velvet:SetIcons(Icons) end)
end

-- ═══════════════════════════ 服务引用 ═══════════════════════════
local Players            = game:GetService("Players")
local ReplicatedStorage  = game:GetService("ReplicatedStorage")
local UserInputService   = game:GetService("UserInputService")
local RunService         = game:GetService("RunService")
local HttpService        = game:GetService("HttpService")
local TeleportService    = game:GetService("TeleportService")
local VirtualUser        = game:GetService("VirtualUser")

local LocalPlayer = Players.LocalPlayer
local placeId     = game.PlaceId

-- ═══════════════════════════ 配置 ═══════════════════════════
local Config = {
	-- 自动点击
	AutoClick     = false,
	ClickDelay    = 0.1,    -- 每轮间隔(秒) → 0.1 = 10轮/秒
	ClicksPerTick = 1,      -- 每轮发送次数
	-- 自动买刀
	AutoBuyCutter = false,
	BuyInterval   = 8,      -- 检查商店间隔(秒)
	BuyOnlyBetter = true,   -- 只买伤害比当前高的
	-- 玩家
	WalkSpeed     = 16,
	JumpPower     = 50,
	InfiniteJump  = false,
	Noclip        = false,
	-- 系统
	AntiAFK       = true,
	AutoRejoin    = true,
	-- 界面 (Velvet 内置主题名: Midnight / Catppuccin / TokyoNight / Dracula / Nord / Rose / Cyberpunk / Monochrome / Ocean)
	ThemeName     = "Midnight",
}

-- 会话统计
local Session = {
	startTime     = tick(),
	clicksSent    = 0,
	strengthStart = nil,
	levelStart    = nil,
	buyCount      = 0,
	notifications = 0,
}

-- 实时游戏状态
local GameState = {
	strength      = 0,
	clickAmount   = 0,
	level         = 0,
	levelProgress = 0,
	levelRequire  = 0,
	money         = 0,
	formattedStrength = "0",
	formattedLevel    = "0",
	training      = nil,   -- {name, mult, zone}
	gachaTickets  = 0,
	multipliers   = {},
}

-- ═══════════════════════════ 工具函数 ═══════════════════════════
local function fmtNum(n)
	if n == nil then return "0" end
	if type(n) ~= "number" then return tostring(n) end
	local abs = math.abs(n)
	if abs < 1000 then return string.format("%.0f", n) end
	-- 单位表与游戏内显示一致 (日志验证: 9.835e38 = "983.5Ud", 8.4e37 = "84Ud")
	local units = {"", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dd", "Ud"}
	local i = 1
	local v = n
	while math.abs(v) >= 1000 and i < #units do
		v = v / 1000
		i = i + 1
	end
	return string.format("%.2f%s", v, units[i])
end

-- table.pack 兼容 (部分执行器 Lua 版本较旧)
local function Pack(...)
	return {n = select("#", ...), ...}
end

local function round(n, d)
	local m = 10 ^ (d or 0)
	return math.floor(n * m + 0.5) / m
end

-- ═══════════════════════════ Knit 服务定位 ═══════════════════════════
-- 自动搜索 ReplicatedStorage.Packages._Index 下任意版本的 knit
local KnitServices = nil

local function FindKnitServices()
	pcall(function()
		local packages = ReplicatedStorage:WaitForChild("Packages", 10)
		if not packages then return end
		local index = packages:WaitForChild("_Index", 10)
		if not index then return end
		local deadline = tick() + 20
		while tick() < deadline do
			for _, child in ipairs(index:GetChildren()) do
				local knitFolder = child:FindFirstChild("knit")
				if knitFolder then
					local services = knitFolder:FindFirstChild("Services")
					if services then
						KnitServices = services
						return
					end
				end
			end
			task.wait(0.25)
		end
	end)
	return KnitServices
end
FindKnitServices()

-- 解析远程: 服务名 / RE|RF 文件夹 / 远程名
local function ResolveRemote(serviceName, folderName, remoteName)
	if not KnitServices then return nil end
	local ok, result = pcall(function()
		local svc = KnitServices:WaitForChild(serviceName, 5)
		if not svc then return nil end
		local folder = svc:WaitForChild(folderName, 5)
		if not folder then return nil end
		return folder:WaitForChild(remoteName, 5)
	end)
	if ok then return result end
	return nil
end

-- ═══════════════════════════ 远程缓存 ═══════════════════════════
local Remotes = {}

local function BuildRemotes()
	local defs = {
		{"StrengthService",      "RE", "ClickRequested"},
		{"StrengthService",      "RE", "StrengthChanged"},
		{"StrengthService",      "RE", "StrengthGained"},
		{"StrengthService",      "RE", "LevelUp"},
		{"StrengthService",      "RE", "GainPower"},
		{"TrainingService",      "RE", "TrainingStateChanged"},
		{"TrainingService",      "RE", "TrainingPulse"},
		{"TrainingService",      "RE", "TrainingBlocked"},
		{"CuttersShopService",   "RF", "GetShopState"},
		{"CuttersShopService",   "RF", "BuyCutter"},
		{"TutorialService",      "RF", "CompleteSixthStep"},
		{"DataService",          "RF", "GetData"},
		{"DataService",          "RE", "FriendBoostPercentUpdated"},
		{"LuckyGachaService",    "RE", "StateUpdated"},
		{"QuestProgressService", "RE", "StateUpdated"},
		{"NotificationService",  "RE", "NotificationRequested"},
		{"RebirtService",        "RE", "RebirthInfoUpdated"},
	}
	task.spawn(function()
		for _, def in ipairs(defs) do
			local remote = ResolveRemote(def[1], def[2], def[3])
			if remote then
				Remotes[def[3]] = remote
				Remotes[def[1] .. "." .. def[3]] = remote
			end
		end
	end)
end
BuildRemotes()

local function GetRemote(key)
	if Remotes[key] then return Remotes[key] end
	local svc, name = string.match(key, "^(%w+)%.(%w+)$")
	if svc then
		local remote = ResolveRemote(svc, "RE", name) or ResolveRemote(svc, "RF", name)
		if remote then Remotes[key] = remote end
	end
	return Remotes[key]
end

local function SafeFire(key, ...)
	local remote = GetRemote(key)
	if not remote then return false, "远程不存在: " .. key end
	local args = {...}
	local ok, err = pcall(function()
		remote:FireServer(unpack(args))
	end)
	return ok, err
end

-- 支持多返回值: InvokeServer 的所有返回都会传出
local function SafeInvoke(key, ...)
	local remote = GetRemote(key)
	if not remote then return false, "远程不存在: " .. key end
	local args = {...}
	local packed = Pack(pcall(function(...)
		return remote:InvokeServer(...)
	end, unpack(args)))
	if packed[1] then
		return true, unpack(packed, 2, packed.n)
	end
	return false, packed[2]
end

-- ═══════════════════════════ 通知系统 (Velvet 桥接) ═══════════════════════════
local function Notify(title, message, duration)
	-- 按标题标记自动映射 Velvet 通知类型配色
	local t = tostring(title or "")
	local ntype = "info"
	if t:find("❌") or t:find("⛔") or t:find("失败") then
		ntype = "error"
	elseif t:find("✅") or t:find("🎉") or t:find("完成") or t:find("已") then
		ntype = "success"
	elseif t:find("⚠") or t:find("注意") then
		ntype = "warning"
	end
	Velvet:Notify({
		Title   = t,
		Content = tostring(message),
		Duration = duration or 3,
		Type    = ntype,
	})
end

-- ═══════════════════════════ 日志系统 (实时推送 Velvet 日志面板) ═══════════════════════════
local Logs = {}
local MAX_LOGS = 150
local VelvetLog = nil -- UI 构建后指向「监控」页的日志元素

local function AddLog(direction, name, info)
	local entry = {
		dir = direction,
		name = tostring(name),
		info = tostring(info or ""),
		time = os.date("%H:%M:%S"),
	}
	table.insert(Logs, 1, entry)
	if #Logs > MAX_LOGS then table.remove(Logs) end
	if VelvetLog then
		pcall(function()
			local line = entry.time .. "  " .. entry.dir .. " " .. entry.name .. "  " .. entry.info
			if entry.dir == "→" then
				VelvetLog:Info(line)   -- 发送方向: 高亮
			else
				VelvetLog:Print(line)  -- 接收方向: 弱化
			end
		end)
	end
end

-- ═══════════════════════════ 状态监听 ═══════════════════════════
local StateChangedCallback = nil
local function OnStateChanged(fn) StateChangedCallback = fn end

task.spawn(function()
	local deadline = tick() + 30
	while not GetRemote("StrengthChanged") and tick() < deadline do task.wait(0.5) end

	-- 力量变化 (主力量数据源)
	local sc = GetRemote("StrengthChanged")
	if sc then
		sc.OnClientEvent:Connect(function(strength, gained, clickAmount, data)
			GameState.strength = strength or GameState.strength
			GameState.clickAmount = clickAmount or GameState.clickAmount
			if data then
				GameState.level         = data.Level or GameState.level
				GameState.levelProgress = data.LevelProgress or GameState.levelProgress
				GameState.levelRequire  = data.LevelRequirement or GameState.levelRequire
				GameState.formattedStrength = data.FormattedStrength or fmtNum(GameState.strength)
				GameState.formattedLevel    = data.FormattedLevel or tostring(GameState.level)
				GameState.multipliers = {
					Aura    = data.AuraStrengthMultiplier,
					Rebirth = data.RebirthStrengthMultiplier,
					Relic   = data.RelicStrengthMultiplier,
					Cutter  = data.CutterStrengthMultiplier,
					LootIdx = data.LootIndexStrengthMultiplier,
				}
			end
			if Session.strengthStart == nil then
				Session.strengthStart = GameState.strength
				Session.levelStart    = GameState.level
			end
			if StateChangedCallback then pcall(StateChangedCallback) end
		end)
		AddLog("←", "StrengthChanged", "监听已连接")
	end

	-- 升级
	local lu = GetRemote("LevelUp")
	if lu then
		lu.OnClientEvent:Connect(function(newLevel, oldLevel)
			Notify("🎉 升级!", "等级 " .. tostring(oldLevel) .. " → " .. tostring(newLevel), 4)
			AddLog("←", "LevelUp", oldLevel .. " → " .. newLevel)
			if StateChangedCallback then pcall(StateChangedCallback) end
		end)
	end

	-- 训练区状态
	local ts = GetRemote("TrainingStateChanged")
	if ts then
		ts.OnClientEvent:Connect(function(active, zone)
			if active and zone then
				GameState.training = {
					name = zone.DisplayName or zone.Id,
					mult = zone.Multiplier,
					zone = zone.Id,
					needRebirth = zone.RequiredRebirths,
				}
				AddLog("←", "TrainingStateChanged", (GameState.training.name or "?") .. " x" .. tostring(GameState.training.mult))
			else
				GameState.training = nil
			end
			if StateChangedCallback then pcall(StateChangedCallback) end
		end)
	end

	-- 训练脉冲
	local tp = GetRemote("TrainingPulse")
	if tp then
		tp.OnClientEvent:Connect(function(zone, gained, strength)
			if zone and GameState.training == nil then
				GameState.training = {
					name = zone.DisplayName or zone.Id,
					mult = zone.Multiplier,
					zone = zone.Id,
				}
			end
			if StateChangedCallback then pcall(StateChangedCallback) end
		end)
	end

	-- 训练受阻
	local tb = GetRemote("TrainingBlocked")
	if tb then
		tb.OnClientEvent:Connect(function(zone)
			if zone then
				Notify("⛔ 训练区锁定", (zone.DisplayName or "?") .. " · " .. tostring(zone.Reason or ""), 4)
				AddLog("←", "TrainingBlocked", tostring(zone.DisplayName) .. " " .. tostring(zone.Reason))
			end
		end)
	end

	-- 扭蛋状态
	local gs = GetRemote("LuckyGachaService.StateUpdated")
	if gs then
		gs.OnClientEvent:Connect(function(state)
			if state then
				local old = GameState.gachaTickets
				GameState.gachaTickets = state.Tickets or 0
				if state.Tickets and state.Tickets > 0 and old ~= state.Tickets then
					Notify("🎟️ 扭蛋票", "你有 " .. state.Tickets .. " 张票可以使用!", 5)
				end
			end
			if StateChangedCallback then pcall(StateChangedCallback) end
		end)
	end

	-- 游戏通知捕获
	local ns = GetRemote("NotificationRequested")
	if ns then
		ns.OnClientEvent:Connect(function(message, kind)
			Session.notifications = Session.notifications + 1
			Notify("📢 游戏通知", tostring(message), 4)
			AddLog("←", "Notification", tostring(message))
		end)
	end

	-- 转生信息
	local ri = GetRemote("RebirthInfoUpdated")
	if ri then
		ri.OnClientEvent:Connect(function(...)
			GameState.rebirthInfo = {...}
			if StateChangedCallback then pcall(StateChangedCallback) end
		end)
	end
end)

-- ═══════════════════════════ 金钱来源 ═══════════════════════════
local function RefreshMoneyFromTutorial()
	-- 日志分析: CompleteSixthStep 返回 (true, {Money=..., Strength=...})
	local ok, success, data = SafeInvoke("CompleteSixthStep")
	if ok and data and type(data) == "table" and data.Money then
		GameState.money = data.Money
		return data.Money
	end
	return nil
end

local function GetMoney()
	-- 优先 leaderstats
	local ok, result = pcall(function()
		local ls = LocalPlayer:FindFirstChild("leaderstats")
		if ls then
			for _, name in ipairs({"Money", "Coins", "Cash", "Gold", "Gems"}) do
				local stat = ls:FindFirstChild(name)
				if stat then return stat.Value end
			end
		end
		return nil
	end)
	if ok and result then return result end
	return GameState.money or 0
end

-- ═══════════════════════════ 核心功能 ═══════════════════════════

-- ---------- 1. 自动点击 ----------
task.spawn(function()
	while true do
		if Config.AutoClick then
			local clickRemote = GetRemote("ClickRequested")
			if clickRemote then
				for i = 1, Config.ClicksPerTick do
					local ok = pcall(function() clickRemote:FireServer() end)
					if ok then Session.clicksSent = Session.clicksSent + 1 end
				end
			else
				task.wait(1)
			end
		end
		task.wait(Config.ClickDelay)
	end
end)

-- 一键爆发
local function BurstClick(count)
	count = count or 50
	task.spawn(function()
		local clickRemote = GetRemote("ClickRequested")
		if not clickRemote then
			Notify("❌ 失败", "找不到 ClickRequested 远程", 3)
			return
		end
		Notify("⚡ 爆发开始", "连发 " .. count .. " 次点击!", 2)
		for i = 1, count do
			pcall(function() clickRemote:FireServer() end)
			Session.clicksSent = Session.clicksSent + 1
			if i % 10 == 0 then task.wait() end
		end
		Notify("✅ 爆发完成", "共发送 " .. count .. " 次", 3)
	end)
end

-- ---------- 2. 商店 / 自动买刀 ----------
local ShopState = nil
local ShopCallback = nil
local function OnShopUpdate(fn) ShopCallback = fn end

local function FetchShopState()
	local ok, result = SafeInvoke("GetShopState")
	if ok and type(result) == "table" then
		ShopState = result
		if ShopCallback then pcall(ShopCallback, result) end
		return result
	end
	return nil
end

local function GetCuttersSorted()
	if not ShopState or not ShopState.CuttersData then return {} end
	local list = {}
	for name, data in pairs(ShopState.CuttersData) do
		table.insert(list, {
			name = name,
			price = data.Price or 0,
			damage = data.DamageMult or 0,
			rarity = data.Rarity or "Common",
			owned = ShopState.OwnedCutters and ShopState.OwnedCutters[name] or false,
			zone = data.Zone,
		})
	end
	table.sort(list, function(a, b) return a.damage > b.damage end)
	return list
end

local function BuyCutter(name)
	local ok = SafeInvoke("BuyCutter", name)
	if ok then
		Session.buyCount = Session.buyCount + 1
		Notify("🛒 购买", "已发送购买: " .. name, 3)
		AddLog("→", "BuyCutter", name)
		task.delay(1, function()
			pcall(FetchShopState)
			pcall(RefreshMoneyFromTutorial)
		end)
	else
		Notify("❌ 购买失败", name, 3)
	end
	return ok
end

local function AutoBuyStep()
	local state = FetchShopState()
	if not state or not state.CuttersData then return end
	pcall(RefreshMoneyFromTutorial)
	local money = GetMoney()
	local currentMult = 0
	if ShopState.CurrentCutter and ShopState.CuttersData[ShopState.CurrentCutter] then
		currentMult = ShopState.CuttersData[ShopState.CurrentCutter].DamageMult or 0
	end
	local bestName, bestDamage = nil, -1
	for name, data in pairs(state.CuttersData) do
		local owned = state.OwnedCutters and state.OwnedCutters[name]
		if not owned and (data.Price or 0) > 0 and (data.Price or 0) <= money then
			local dmg = data.DamageMult or 0
			if (not Config.BuyOnlyBetter) or dmg > currentMult then
				if dmg > bestDamage then
					bestName, bestDamage = name, dmg
				end
			end
		end
	end
	if bestName then
		BuyCutter(bestName)
		Notify("🤖 自动买刀", "购买 " .. bestName .. " (伤害 x" .. fmtNum(bestDamage) .. ")", 4)
	end
end

task.spawn(function()
	while true do
		if Config.AutoBuyCutter then pcall(AutoBuyStep) end
		task.wait(Config.BuyInterval)
	end
end)

-- ---------- 3. 防挂机 ----------
local function StartAntiAFK()
	if not Config.AntiAFK then return end
	LocalPlayer.Idled:Connect(function()
		pcall(function()
			VirtualUser:CaptureController()
			VirtualUser:ClickButton2(Vector2.new())
		end)
	end)
end

-- ---------- 4. 自动重连 ----------
local function StartAutoRejoin()
	Players.PlayerRemoving:Connect(function(player)
		if player == LocalPlayer and Config.AutoRejoin then
			Notify("🔄 重连", "检测到掉线, 3秒后重新加入...", 3)
			task.wait(3)
			pcall(function() TeleportService:Teleport(placeId) end)
		end
	end)
end

-- ---------- 5. 玩家增强 ----------
task.spawn(function()
	while true do
		pcall(function()
			local char = LocalPlayer.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if hum then
				if hum.WalkSpeed ~= Config.WalkSpeed then hum.WalkSpeed = Config.WalkSpeed end
				if hum.JumpPower ~= Config.JumpPower then
					hum.UseJumpPower = true
					hum.JumpPower = Config.JumpPower
				end
			end
			if Config.Noclip and char then
				for _, part in ipairs(char:GetChildren()) do
					if part:IsA("BasePart") and part.CanCollide then
						part.CanCollide = false
					end
				end
			end
		end)
		task.wait(0.25)
	end
end)

UserInputService.JumpRequest:Connect(function()
	if Config.InfiniteJump then
		pcall(function()
			local char = LocalPlayer.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if hum then hum:ChangeState(Enum.HumanoidStateType.Jumping) end
		end)
	end
end)

-- ---------- 6. 远程扫描器 ----------
local function ScanAllRemotes()
	local found = {}
	if not KnitServices then return found end
	for _, svc in ipairs(KnitServices:GetChildren()) do
		for _, folder in ipairs(svc:GetChildren()) do
			for _, remote in ipairs(folder:GetChildren()) do
				if remote:IsA("RemoteEvent") or remote:IsA("RemoteFunction") then
					table.insert(found, {
						path = svc.Name .. "." .. folder.Name .. "." .. remote.Name,
						name = remote.Name,
						className = remote.ClassName,
						service = svc.Name,
						remote = remote,
					})
				end
			end
		end
	end
	table.sort(found, function(a, b) return a.path < b.path end)
	return found
end

-- ---------- 7. 远程监控 ----------
local RemoteSpyActive = false
local function StartRemoteSpy()
	if RemoteSpyActive then return end
	RemoteSpyActive = true
	-- 监听所有 Knit RemoteEvent 接收方向
	task.spawn(function()
		if not KnitServices then return end
		for _, svc in ipairs(KnitServices:GetChildren()) do
			for _, folder in ipairs(svc:GetChildren()) do
				for _, remote in ipairs(folder:GetChildren()) do
					if remote:IsA("RemoteEvent") then
						pcall(function()
							remote.OnClientEvent:Connect(function(...)
								local n = select("#", ...)
								AddLog("←", remote.Name, n .. " 参数 · " .. svc.Name)
							end)
						end)
					end
				end
			end
		end
	end)
	-- hook namecall 监听发送方向
	pcall(function()
		local OldNamecall
		OldNamecall = hookmetamethod(game, "__namecall", function(self, ...)
			local method = getnamecallmethod()
			if (method == "FireServer" or method == "InvokeServer")
				and (self:IsA("RemoteEvent") or self:IsA("RemoteFunction")) then
				local n = select("#", ...)
				AddLog("→", self.Name, method .. " · " .. n .. " 参数")
			end
			return OldNamecall(self, ...)
		end)
	end)
end

-- ═══════════════════════════ 配置持久化 ═══════════════════════════
local function SaveConfig()
	pcall(function()
		local data = HttpService:JSONEncode({
			ClickDelay = Config.ClickDelay,
			ClicksPerTick = Config.ClicksPerTick,
			BuyInterval = Config.BuyInterval,
			BuyOnlyBetter = Config.BuyOnlyBetter,
			WalkSpeed = Config.WalkSpeed,
			JumpPower = Config.JumpPower,
			ThemeName = Config.ThemeName,
		})
		if writefile then writefile("StrengthHub_Config.json", data) end
	end)
end

-- 滑块拖动会高频触发回调, 防抖后再写盘
local savePending = false
local function SaveConfigSoon()
	if savePending then return end
	savePending = true
	task.delay(0.8, function()
		savePending = false
		SaveConfig()
	end)
end

pcall(function()
	if readfile and isfile and isfile("StrengthHub_Config.json") then
		local data = HttpService:JSONDecode(readfile("StrengthHub_Config.json"))
		for k, v in pairs(data) do
			if Config[k] ~= nil and k ~= "AutoClick" then Config[k] = v end
		end
	end
end)

-- ═══════════════════════════════════════════════════════════════
--  Velvet UI 界面搭建
-- ═══════════════════════════════════════════════════════════════
local Window = Velvet:CreateWindow({
	Title      = "💪 STRENGTH HUB",
	SubTitle   = "v1.0 · Velvet",
	ToggleKey  = Enum.KeyCode.RightShift, -- PC 开关键 (手机端用悬浮胶囊)
	ToggleIcon = "dumbbell",
})

-- 应用保存的主题
if Config.ThemeName and Velvet.Themes and Velvet.Themes[Config.ThemeName] then
	pcall(function() Velvet:SetTheme(Velvet.Themes[Config.ThemeName]) end)
else
	Config.ThemeName = "Midnight"
end

-- ═══════════════ 标签页 1: 主要 ═══════════════
local tabMain = Window:AddTab("主要", "zap")

local secClick = tabMain:AddSection("自动点击")

secClick:AddToggle("AutoClick", {
	Text    = "自动点击",
	Default = Config.AutoClick,
	Tooltip = "自动发送点击远程, 持续获取力量",
	Callback = function(v)
		Config.AutoClick = v
		if v then
			Notify("⚡ 自动点击", "已开启 · 约 " .. round(1 / Config.ClickDelay, 1) .. " 轮/秒 x" .. Config.ClicksPerTick, 3)
		end
	end,
})

secClick:AddSlider("ClickDelay", {
	Text      = "点击间隔",
	Min       = 0.01,
	Max       = 1,
	Default   = Config.ClickDelay,
	Increment = 0.01,
	Suffix    = "s",
	Tooltip   = "每轮间隔(秒) → 0.1 = 10轮/秒",
	Callback  = function(v)
		Config.ClickDelay = v
		SaveConfigSoon()
	end,
})

secClick:AddSlider("ClicksPerTick", {
	Text     = "每次连发",
	Min      = 1,
	Max      = 20,
	Default  = Config.ClicksPerTick,
	Suffix   = "x",
	Tooltip  = "每轮发送次数",
	Callback = function(v)
		Config.ClicksPerTick = v
		SaveConfigSoon()
	end,
})

secClick:AddDivider()

secClick:AddButton({
	Text = "⚡ 一键爆发 50 连点",
	Callback = function() BurstClick(50) end,
})
secClick:AddButton({
	Text = "🔥 爆发 100 连点",
	Callback = function() BurstClick(100) end,
})
secClick:AddButton({
	Text = "💥 爆发 200 连点",
	Callback = function() BurstClick(200) end,
})

local secStatus = tabMain:AddSection("实时状态")
local mainStatLabel = secStatus:AddParagraph({
	Title   = "状态",
	Content = "等待数据同步...",
})

-- ═══════════════ 标签页 2: 商店 ═══════════════
local tabShop = Window:AddTab("商店", "shopping-cart")

local secAutoBuy = tabShop:AddSection("自动买刀")

secAutoBuy:AddToggle("AutoBuyCutter", {
	Text    = "自动买刀",
	Default = Config.AutoBuyCutter,
	Tooltip = "自动购买当前买得起的最高伤害 Cutter",
	Callback = function(v)
		Config.AutoBuyCutter = v
		if v then
			Notify("🛒 自动买刀", "已开启 · 每 " .. Config.BuyInterval .. " 秒检查一次", 3)
		end
	end,
})

secAutoBuy:AddToggle("BuyOnlyBetter", {
	Text     = "只买更高级",
	Default  = Config.BuyOnlyBetter,
	Tooltip  = "跳过伤害不比当前武器高的刀",
	Callback = function(v)
		Config.BuyOnlyBetter = v
		SaveConfigSoon()
	end,
})

secAutoBuy:AddSlider("BuyInterval", {
	Text     = "检查间隔",
	Min      = 2,
	Max      = 60,
	Default  = Config.BuyInterval,
	Suffix   = "s",
	Callback = function(v)
		Config.BuyInterval = v
		SaveConfigSoon()
	end,
})

secAutoBuy:AddButton({
	Text = "🔄 刷新商店数据",
	Callback = function()
		local state = FetchShopState()
		if state then
			Notify("✅ 商店", "已刷新 · 当前武器: " .. tostring(state.CurrentCutter or "?"), 3)
		else
			Notify("❌ 失败", "无法获取商店数据 (远程未就绪?)", 3)
		end
	end,
})

local secShopInfo = tabShop:AddSection("商店信息")
local shopInfoLabel = secShopInfo:AddParagraph({
	Content = "💰 金钱: 加载中...\n🔪 当前武器: 加载中...",
})

local secShopList = tabShop:AddSection("可购买列表")
local shopListLabel = secShopList:AddParagraph({
	Content = "(点击「刷新商店数据」显示)",
})

-- ═══════════════ 标签页 3: 数据 ═══════════════
local tabStats = Window:AddTab("数据", "activity")

local secLive = tabStats:AddSection("实时数据")
local statsInfo = secLive:AddParagraph({
	Content = "等待数据同步...",
})

local secMult = tabStats:AddSection("力量加成")
local multInfo = secMult:AddParagraph({
	Content = "等待数据同步...",
})

local secSession = tabStats:AddSection("会话统计")
local sessionInfo = secSession:AddParagraph({
	Content = "等待数据同步...",
})

-- ═══════════════ 标签页 4: 监控 ═══════════════
local tabLog = Window:AddTab("监控", "radio")

local secSpy = tabLog:AddSection("远程监控")

secSpy:AddToggle("RemoteSpy", {
	Text    = "远程监控",
	Default = false,
	Tooltip = "实时捕获所有进出远程通信 (开启后无需重启)",
	Callback = function(v)
		if v then StartRemoteSpy() end
	end,
})

local secScan = tabLog:AddSection("远程扫描")

secScan:AddParagraph({
	Content = "点击「扫描全部远程」列出游戏所有通信接口\n(可以发现转生/扭蛋等隐藏功能接口)",
})

local remoteScanLabel = secScan:AddParagraph({
	Content = "尚未扫描",
})

secScan:AddButton({
	Text = "🔍 扫描全部远程",
	Callback = function()
		local found = ScanAllRemotes()
		Notify("🔍 扫描完成", "共发现 " .. #found .. " 个远程, 详情见下方列表", 4)
		local lines = {"共发现 " .. #found .. " 个远程:"}
		for i, f in ipairs(found) do
			if i > 40 then
				table.insert(lines, "... 其余 " .. (#found - 40) .. " 个省略")
				break
			end
			table.insert(lines, "  " .. f.className .. " · " .. f.path)
		end
		for _, f in ipairs(found) do
			AddLog("🔍", f.name, f.className .. " " .. f.service)
		end
		remoteScanLabel:Set(table.concat(lines, "\n"))
	end,
})

secScan:AddButton({
	Text = "📋 复制扫描结果",
	Callback = function()
		local found = ScanAllRemotes()
		local lines = {}
		for _, f in ipairs(found) do
			table.insert(lines, f.path)
		end
		local text = table.concat(lines, "\n")
		if setclipboard then
			setclipboard(text)
			Notify("📋 已复制", #found .. " 个远程路径已复制到剪贴板", 3)
		else
			Notify("❌ 不支持", "当前执行器无剪贴板 API", 3)
		end
	end,
})

local secTester = tabLog:AddSection("远程测试器 (进阶)")

local testerInput = secTester:AddInput("RemoteTester", {
	Text        = "远程名称",
	Placeholder = "服务名.远程名 例: RebirtService.Rebirth",
	Callback = function(text, enterPressed)
		-- 回车确认后自动尝试 FireServer
		if enterPressed and text and #text > 0 then
			local ok, err = SafeFire(text)
			if ok then
				Notify("🧪 已发送", "FireServer → " .. text, 3)
			else
				Notify("🧪 失败", tostring(err), 3)
			end
		end
	end,
})

secTester:AddButton({
	Text = "▶ 发送 FireServer",
	Callback = function()
		local text = testerInput:Get()
		if text and #text > 0 then
			local ok, err = SafeFire(text)
			if ok then
				Notify("🧪 已发送", "FireServer → " .. text, 3)
			else
				Notify("🧪 失败", tostring(err), 3)
			end
		else
			Notify("🧪 提示", "请先在上方输入远程名称", 3)
		end
	end,
})

secTester:AddButton({
	Text = "▶ 调用 InvokeServer",
	Callback = function()
		local text = testerInput:Get()
		if text and #text > 0 then
			local ok, result = SafeInvoke(text)
			if ok then
				Notify("🧪 已调用", "返回: " .. tostring(result), 5)
				AddLog("🧪", text, "Invoke 返回: " .. tostring(result))
			else
				Notify("🧪 失败", tostring(result), 3)
			end
		else
			Notify("🧪 提示", "请先在上方输入远程名称", 3)
		end
	end,
})

local secCommLog = tabLog:AddSection("通信日志")

secCommLog:AddButton({
	Text = "🗑️ 清空日志",
	Callback = function()
		for i = #Logs, 1, -1 do Logs[i] = nil end
		if VelvetLog then pcall(function() VelvetLog:Clear() end) end
		Notify("🗑️ 已清空", "日志已清空", 2)
	end,
})

VelvetLog = secCommLog:AddLog({
	Height   = 160,
	MaxLines = 60,
})

-- ═══════════════ 标签页 5: 玩家 ═══════════════
local tabPlayer = Window:AddTab("玩家", "footprints")

local secMove = tabPlayer:AddSection("移动")

secMove:AddSlider("WalkSpeed", {
	Text     = "移动速度",
	Min      = 16,
	Max      = 200,
	Default  = Config.WalkSpeed,
	Callback = function(v)
		Config.WalkSpeed = v
		SaveConfigSoon()
	end,
})

secMove:AddSlider("JumpPower", {
	Text     = "跳跃高度",
	Min      = 50,
	Max      = 300,
	Default  = Config.JumpPower,
	Callback = function(v)
		Config.JumpPower = v
		SaveConfigSoon()
	end,
})

local secFunc = tabPlayer:AddSection("功能")

secFunc:AddToggle("InfiniteJump", {
	Text    = "无限跳跃",
	Default = false,
	Tooltip = "按住跳跃键一直跳",
	Callback = function(v)
		Config.InfiniteJump = v
	end,
})

secFunc:AddToggle("Noclip", {
	Text    = "穿墙模式",
	Default = false,
	Tooltip = "角色穿过所有物体 (关闭自动恢复)",
	Callback = function(v)
		Config.Noclip = v
		if not v then
			pcall(function()
				local char = LocalPlayer.Character
				if char then
					for _, part in ipairs(char:GetChildren()) do
						if part:IsA("BasePart") then part.CanCollide = true end
					end
				end
			end)
		end
	end,
})

secFunc:AddButton({
	Text = "🔄 重置角色",
	Callback = function()
		pcall(function()
			local char = LocalPlayer.Character
			if char then char:BreakJoints() end
		end)
	end,
})

-- ═══════════════ 标签页 6: 设置 ═══════════════
local tabSettings = Window:AddTab("设置", "settings")

local secTheme = tabSettings:AddSection("主题")

-- 从 Velvet 内置主题动态构建下拉列表 (9 套)
local themeNames = {}
if Velvet.Themes then
	for name in pairs(Velvet.Themes) do
		table.insert(themeNames, name)
	end
	table.sort(themeNames)
end
if #themeNames == 0 then
	themeNames = {"Midnight"}
end
if not table.find(themeNames, Config.ThemeName) then
	Config.ThemeName = themeNames[1]
end

secTheme:AddDropdown("ThemeName", {
	Text    = "UI 主题",
	Values  = themeNames,
	Default = Config.ThemeName,
	Tooltip = "实时重配色, 无需重开界面",
	Callback = function(v)
		Config.ThemeName = v
		if Velvet.Themes and Velvet.Themes[v] then
			pcall(function() Velvet:SetTheme(Velvet.Themes[v]) end)
		end
		SaveConfigSoon()
		Notify("🎨 主题", "已切换到 " .. v, 2)
	end,
})

local secSystem = tabSettings:AddSection("系统")

secSystem:AddToggle("AntiAFK", {
	Text    = "防挂机",
	Default = Config.AntiAFK,
	Tooltip = "阻止系统因空闲把你踢下线",
	Callback = function(v)
		Config.AntiAFK = v
	end,
})

secSystem:AddToggle("AutoRejoin", {
	Text    = "自动重连",
	Default = Config.AutoRejoin,
	Tooltip = "掉线后自动重新加入游戏",
	Callback = function(v)
		Config.AutoRejoin = v
	end,
})

secSystem:AddButton({
	Text = "💾 保存配置",
	Callback = function()
		SaveConfig()
		Notify("💾 已保存", "配置已写入本地文件", 3)
	end,
})

secSystem:AddButton({
	Text = "❌ 销毁脚本",
	Callback = function()
		Config.AutoClick = false
		Config.AutoBuyCutter = false
		Config.Noclip = false
		Config.InfiniteJump = false
		task.wait(0.1)
		VelvetLog = nil
		pcall(function() Velvet:Destroy() end)
	end,
})

-- ═══════════════════════════ 定时刷新 ═══════════════════════════
task.spawn(function()
	while true do
		pcall(function()
			local elapsed = tick() - Session.startTime
			local mins = math.floor(elapsed / 60)
			local secs = math.floor(elapsed % 60)
			local gained = 0
			if Session.strengthStart and GameState.strength then
				gained = GameState.strength - Session.strengthStart
			end

			mainStatLabel:Set(string.format(
				"💪 力量: %s (+%s)\n⭐ 等级: %s | 🖱️ 每击: %s\n📊 已发送 %d 次 | ⏱️ 运行 %d分%d秒",
				GameState.formattedStrength, fmtNum(gained),
				GameState.formattedLevel, fmtNum(GameState.clickAmount),
				Session.clicksSent, mins, secs
			))

			statsInfo:Set(string.format(
				"💪 力量: %s\n⭐ 等级: %s\n🖱️ 单击力量: %s\n💰 金钱: %s\n📊 升级: %s / %s\n🏋️ 训练区: %s\n🎟️ 扭蛋票: %d",
				GameState.formattedStrength,
				GameState.formattedLevel,
				fmtNum(GameState.clickAmount),
				fmtNum(GetMoney()),
				fmtNum(GameState.levelProgress),
				fmtNum(GameState.levelRequire),
				GameState.training and (GameState.training.name .. " x" .. tostring(GameState.training.mult)) or "无",
				GameState.gachaTickets
			))

			local m = GameState.multipliers or {}
			multInfo:Set(string.format(
				"✨ 力量加成:\n  光环 x%s | 转生 x%s\n  圣物 x%s | 砍刀 x%s\n  战利品索引 x%s",
				fmtNum(m.Aura or 1), fmtNum(m.Rebirth or 1),
				fmtNum(m.Relic or 1), fmtNum(m.Cutter or 1),
				fmtNum(m.LootIdx or 1)
			))

			local lvGained = 0
			if Session.levelStart and GameState.level then
				lvGained = GameState.level - Session.levelStart
			end
			sessionInfo:Set(string.format(
				"📈 会话统计:\n  发送点击: %d 次\n  力量增长: %s\n  等级增长: +%d\n  购买次数: %d\n  收到通知: %d",
				Session.clicksSent, fmtNum(gained), lvGained,
				Session.buyCount, Session.notifications
			))

			if ShopState and ShopState.CurrentCutter then
				local ownedCount, totalCount = 0, 0
				if ShopState.OwnedCutters then
					for _, owned in pairs(ShopState.OwnedCutters) do
						totalCount = totalCount + 1
						if owned then ownedCount = ownedCount + 1 end
					end
				end
				shopInfoLabel:Set(string.format(
					"💰 金钱: %s\n🔪 当前武器: %s\n📦 已拥有: %d / %d 把",
					fmtNum(GetMoney()),
					tostring(ShopState.CurrentCutter),
					ownedCount, totalCount
				))
			end
		end)
		task.wait(0.5)
	end
end)

-- 商店刷新回调
OnShopUpdate(function(state)
	pcall(function()
		if not state.CuttersData then return end
		local money = GetMoney()
		local cutters = GetCuttersSorted()
		local lines = {"可购买 (按伤害排序, ✅=买得起):"}
		local count = 0
		for _, c in ipairs(cutters) do
			if count >= 8 then break end
			if not c.owned then
				local afford = c.price <= money
				table.insert(lines, string.format("%s %s · 伤害x%s · %s%s",
					afford and "✅" or "❌", c.name, fmtNum(c.damage), fmtNum(c.price),
					afford and "" or " (钱不够)"))
				count = count + 1
			end
		end
		if count == 0 then table.insert(lines, "能买的都买完了!") end
		shopListLabel:Set(table.concat(lines, "\n"))
	end)
end)

-- ═══════════════════════════ 启动 ═══════════════════════════
StartAntiAFK()
StartAutoRejoin()

-- 初始拉取数据
task.delay(3, function()
	pcall(FetchShopState)
	pcall(RefreshMoneyFromTutorial)
end)

Notify("💪 Strength Hub", "脚本已加载! 按 RightShift 或点悬浮胶囊打开菜单", 5)
AddLog("✓", "System", "Strength Hub (Velvet UI) 初始化完成")

-- ═══════════════════════════ 全局 API ═══════════════════════════
-- 供外部/控制台调用
getgenv().StrengthHub = {
	Remotes   = Remotes,
	Config    = Config,
	GameState = GameState,
	Session   = Session,
	Logs      = Logs,
	Notify    = Notify,
	FetchShopState = FetchShopState,
	BuyCutter = BuyCutter,
	BurstClick = BurstClick,
	ScanAllRemotes = ScanAllRemotes,
	FmtNum    = fmtNum,
	GetMoney  = GetMoney,
	Velvet    = Velvet,
}
