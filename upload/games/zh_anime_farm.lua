if not (getgenv().ZH_WINDUI and getgenv().ZH_OBSIDIAN) then
--[[ Zegion 全中文版 · 自动生成（含面板 + 全部游戏脚本）]]
getgenv().ZH_WINDUI = (function()
--[[ Zegion panel -- the shared chrome every game script builds its UI on.

     local panel = loadstring(game:HttpGet(PANEL_URL))()
     local Window, WindUI = panel({ game = "Wings for Brainrots", folder = "WingsRots" })
     if not Window then return end

     Everything brand-shaped lives in here and nowhere else: the topbar wording, the
     icon, the floating bubble, the topbar height, the live game name and the shade.
     Restyle once, every script picks it up the next time it's pasted.

     A script keeps its own Tabs, Sections and rows -- this only builds the window and
     hands it back. Each script fetches this itself rather than relying on the loader to
     install it, so every one of them still pastes and runs on its own.

     Keys:  RightControl  minimise / expand -- the body rolls up to a bare Zegion pill
            RightAlt      hide the window outright, for a screenshot

     Loops keep running under either one.

     The window is raised above the Roblox menu, so Esc no longer buries it -- see the
     "above" block for why that needs a reparent, a DisplayOrder and a blur flag rather
     than any one of the three. ]]

-- brand ----------------------------------------------------------------------
local BRAND = "Zegion"
local ICON = "solar:bolt-circle-bold" -- one mark for every script; verify names at api.iconify.design
local TOPBAR_H = 58 -- two stacked labels (16px over 13px); 44 is a one-line topbar and reads packed
-- The panel key rolls the body up and down -- minimise and expand, the Shade button on a
-- key. It used to hide the window outright, which is a bad default: WindUI only draws
-- its floating open button on touch devices, so on a PC the panel was simply GONE with
-- nothing left to click and no way back except re-pasting.
local KEY = Enum.KeyCode.RightControl
-- Hiding outright is still worth having -- for a screenshot, or to see what's under the
-- panel -- so it keeps a key, just not the one you'll hit by reflex. RightAlt sits next
-- to RightControl and Roblox binds neither, so both panel keys stay under one hand and
-- no game action is stolen by picking them.
local HIDE_KEY = Enum.KeyCode.RightAlt

-- Everything at once: WindUI keeps ONE UIScale on the ScreenGui, so this shrinks the
-- window, the rows, the text and the icons together and no layout constant below has to
-- change -- Size offsets stay in unscaled pixels and the panel just draws smaller.
-- 0.8 is about as far down as the 13px subtitle stays comfortable at 1080p; a script that
-- needs more room on screen passes its own opts.scale rather than shrinking everyone.
local SCALE = 0.8

local SHADE_TRIM = 12 -- fallback trailing space, only used if the left inset can't be read
local SHADE_MIN = 160 -- never shade narrower than the traffic lights + the shade button,
-- or there is nothing left to click and the window is unrecoverable
local SHADE_PAD = 0 -- extra height under the topbar. The topbar centres its content in
-- its OWN height, so anything added here is empty space below it and the pill reads
-- bottom-heavy. Raise only if the bar clips.

local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

-- windui ---------------------------------------------------------------------
-- Fetched, not vendored. Left alone, one launch is SEVEN requests to raw.githubusercontent:
-- the library, then six icon packs (lucide, solar, craft, geist, sfsymbols, gravity) its
-- bootstrap re-downloads even though main.lua already bundles every one of them. Any one
-- coming back empty ends the same way -- WindUI hands the nil straight to loadstring
-- (dist/main.lua:24496) and Opiumware reports "missing argument #3 to 'loadstring'"
-- from a stack with no line of your script in it. So loadWindUI runs the chunk with
-- `request` hidden, which makes WindUI take its bundled icons: one request per launch.
--
-- ponytail: the retry wraps the whole load, not just the fetch, in case a WindUI update
-- adds a startup request the `request` trick doesn't cover.
local WINDUI_URL = "https://raw.githubusercontent.com/Footagesus/WindUI/main/dist/main.lua"

local function loadWindUI()
	local env = getgenv and getgenv() or {}
	if env.ZegionWindUI then
		return env.ZegionWindUI -- second script this session: already paid for
	end
	if not game:IsLoaded() then
		game.Loaded:Wait() -- HttpGet during the join is flaky; don't burn tries on it
	end

	local last
	for attempt = 1, 5 do
		local ok, lib = pcall(function()
			local src = game:HttpGet(WINDUI_URL)
			if type(src) ~= "string" or #src < 1000 then
				error("raw.githubusercontent 返回空内容（触发限流）")
			end
			local chunk = assert(loadstring(src))
			-- WindUI ships all six icon packs inside main.lua and only downloads them again
			-- when the executor global `request` exists (its IsExploit(), dist/main.lua:24471).
			-- Hiding it for this one chunk makes a launch ONE request instead of seven. Nothing
			-- else in WindUI reads `request`; the proxy env leaves the real global alone.
			pcall(function()
				setfenv(chunk, setmetatable({ request = false }, { __index = getfenv(chunk) }))
			end)
			return chunk()
		end)
		if ok and lib then
			env.ZegionWindUI = lib
			return lib
		end
		last = tostring(lib)
		warn(("[zegion] WindUI 加载失败 %d/5：%s"):format(attempt, last))
		task.wait(2 * attempt) -- back off: a rate limit that outlasts 2s outlasts four more 2s tries too
	end
	return nil, last
end

-- shade ----------------------------------------------------------------------
-- WindUI's own Minimize hides the whole window and leaves nothing but the floating open
-- button, which it only draws on touch devices -- on a PC the window would be gone with
-- nothing left to click. Swapped for a shade: the body collapses to a bare Zegion pill
-- and the same button rolls it back down. Loops keep running either way.
--
-- The pill is sized to its CONTENT, not to the window: keeping the full width leaves a
-- 440-wide black slab with a title in the corner of it. The game name is dropped on the
-- way down for the same reason -- collapsed, the panel is brand only.
--
-- Main is anchored at its CENTRE, so a resize on its own moves all four edges: the pill
-- would land mid-screen, and rolling it back down near the top of the screen pushed the
-- bar off it with nothing left to click. Every resize is paired with a position nudge of
-- half the delta, pinning the TOP-LEFT instead, so the bar collapses where it stands.
local SHADE_TWEEN = TweenInfo.new(0.08, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

local function installShade(WindUI, Window, setAuthorVisible, shadeKey)
	-- Measured, not guessed, so the bar fits whatever the title happens to be. WindUI
	-- lays the topbar out as three frames: Left (icon + title, AutomaticSize "X"), Right
	-- (the traffic lights and this button) and Center. With ButtonsType "Mac" it
	-- positions Left after Right, so the right-hand edge of the widest child IS the end
	-- of the content. AbsoluteSize is post-UIScale while Size offsets are pre-scale,
	-- hence the divide.
	local function shadeSize(fullWidth)
		local topbar = Window.UIElements.Main.Main.Topbar
		local scale = tonumber(WindUI.UIScale) or 1
		if scale <= 0 then
			scale = 1
		end

		local edge, inset = 0, math.huge
		for _, child in ipairs(topbar:GetChildren()) do
			-- Center is the tab-strip slot: unused and invisible here, but when it IS
			-- used it's sized to fill the window, defeating the whole measurement.
			if child:IsA("GuiObject") and child.Visible and child.Name ~= "Center" then
				local left = child.AbsolutePosition.X - topbar.AbsolutePosition.X
				edge = math.max(edge, left + child.AbsoluteSize.X)
				inset = math.min(inset, left) -- the gap in front of the traffic lights
			end
		end

		-- Trailing space is the leading space, measured rather than picked: a constant
		-- that looks right at one title length is visibly lopsided at another.
		local trim = inset < math.huge and inset or SHADE_TRIM
		local w = math.clamp((edge + trim) / scale, SHADE_MIN, fullWidth)
		return UDim2.fromOffset(w, Window.Topbar.Height + SHADE_PAD)
	end

	Window:DisableTopbarButtons({ "Minimize" }) -- before ours, it reuses the same slot

	local shaded, fullSize, shadeTo = false, nil, nil
	-- Named rather than inlined into CreateTopbarButton so the key below drives the exact
	-- same path -- a second copy of this would be a second place for the shaded flag and
	-- the two cached sizes to drift out of step with the button's.
	local function toggle()
		local main = Window.UIElements.Main
		-- The window was closed; the connection outlives it by a frame or two.
		if not main.Parent then
			return
		end
		shaded = not shaded

		-- Author goes first and the measurement waits a frame for it: Topbar.Left is
		-- AutomaticSize "X", and AutomaticSize resolves during the layout pass, not on
		-- the assignment. Measuring in the same frame reads the width the label still
		-- had, and the pill comes out game-name wide.
		setAuthorVisible(not shaded)
		RunService.Heartbeat:Wait()

		-- Both read live on the way down: a window the user resized comes back its own
		-- size, and the bar is re-measured each time in case the title, the buttons or
		-- the UIScale have changed since. Kept in upvalues so the way back up doesn't
		-- have to re-derive either end -- see the note on mid-tween reads below.
		if shaded then
			fullSize = main.Size
			shadeTo = shadeSize(fullSize.X.Offset)
		end
		-- Topbar is the one child that stays. Going by name rather than by index keeps
		-- this working if WindUI reshuffles the body frames.
		for _, child in ipairs(main.Main:GetChildren()) do
			if child:IsA("GuiObject") and child.Name ~= "Topbar" then
				child.Visible = not shaded
			end
		end

		-- Both ends are known, so the delta is computed rather than read back off a
		-- frame that is still mid-tween from the last click.
		local from, to = shaded and fullSize or shadeTo, shaded and shadeTo or fullSize
		local p = main.Position
		Window:SetSize(to)
		-- Matched to SetSize's own tween, or the corner visibly slides while the size catches up.
		TweenService:Create(main, SHADE_TWEEN, {
			Position = UDim2.new(
				p.X.Scale,
				p.X.Offset + (to.X.Offset - from.X.Offset) / 2,
				p.Y.Scale,
				p.Y.Offset + (to.Y.Offset - from.Y.Offset) / 2
			),
		}):Play()
	end

	Window:CreateTopbarButton("折叠", "minus", toggle, 998, nil, Color3.fromHex("#F4C948")) -- same yellow the real Minimize used

	-- gameProcessed is the whole guard: the panel has a search bar, and without it the
	-- key shades the window from under you while you're typing in it.
	local conn
	conn = UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if not gameProcessed and input.KeyCode == shadeKey then
			toggle()
		end
	end)
	-- Re-pasting a script builds a whole new window; without this the old one's handler
	-- lives on and every panel ever opened this session answers the key.
	Window.UIElements.Main.Destroying:Connect(function()
		conn:Disconnect()
	end)

	return function()
		return shaded
	end
end

-- above ----------------------------------------------------------------------
-- The Roblox menu (Esc) is CoreGui, and CoreGui draws over PlayerGui whatever
-- DisplayOrder says -- so a panel living in PlayerGui is underneath it by construction
-- and no amount of ordering fixes that. Three things, and all three are needed:
--
--   * be in CoreGui at all. gethui() is the executor's own slot inside it, and is where
--     WindUI already puts itself on most executors -- this only moves the window when it
--     didn't, which is also the case where nothing else here would have helped.
--   * DisplayOrder above the core menu's. Roblox's own screens sit in single digits;
--     max int is not subtle, but there is nothing above it to collide with.
--   * OnTopOfCoreBlur, or the menu's blur is laid over the panel and you get a legible
--     window behind frosted glass. Newer clients only, hence the pcall.
--
-- WindUI splits its UI across FOUR sibling ScreenGuis -- the window ("WindUI") plus
-- separate ones for notifications, dropdown popups and tooltips. Raising only the window
-- buries every dropdown menu BEHIND the panel: the popup lives in "WindUI/Dropdowns" at a
-- default DisplayOrder while the window sat at max int. So raise all four, and keep the
-- overlays a hair ABOVE the window or they open underneath it.
local DISPLAY_ORDER = 2147483643 -- window; overlays sit just above, still under max int

local function lift(gui, order)
	if not gui or not gui:IsA("ScreenGui") then
		return false
	end
	if gethui and gui:IsDescendantOf(game:GetService("Players").LocalPlayer) then
		pcall(function()
			gui.Parent = gethui()
		end)
	end
	pcall(function()
		gui.DisplayOrder = order
	end)
	pcall(function()
		gui.OnTopOfCoreBlur = true
	end)
	return not gui:IsDescendantOf(game:GetService("Players").LocalPlayer)
end

-- Raise the window and its overlay siblings together. They share a parent (gethui, or
-- PlayerGui on executors without it); matching on the "WindUI" names keeps this to
-- WindUI's own guis and never touches Roblox's screens sitting next to them in CoreGui.
local function raise(mine)
	if not mine or not mine:IsA("ScreenGui") then
		return false
	end
	local parent = mine.Parent -- captured before lift() reparents mine into gethui
	local ok = lift(mine, DISPLAY_ORDER)
	for _, gui in ipairs(parent and parent:GetChildren() or {}) do
		if gui ~= mine and gui:IsA("ScreenGui") then
			if gui.Name == "WindUI/Dropdowns" or gui.Name == "WindUI/Tooltips" then
				lift(gui, DISPLAY_ORDER + 2) -- popups on top of the window, not under it
			elseif gui.Name == "WindUI/Notifications" then
				lift(gui, DISPLAY_ORDER + 1)
			end
		end
	end
	return ok
end

-- panel ----------------------------------------------------------------------
-- opts.game   the fallback subtitle, used until the live name lands (required)
-- opts.folder where WindUI saves configs -- keep whatever the script already used, or
--             configs saved under the old name are orphaned (required)
-- opts.size   window size, default 440x400
-- opts.key    minimise/expand key, default RightControl. NOTE: this used to be the
--             hide-outright key. Every script passes RightControl for "the panel key",
--             so the roles were swapped here rather than in twenty-one call sites.
-- opts.hideKey   hide the window outright, default RightAlt (was opts.shadeKey)
-- opts.scale  UI scale, default SCALE
local function panel(opts)
	local WindUI, why = loadWindUI()
	if not WindUI then
		warn("[zegion] WindUI 加载失败（" .. tostring(why) .. "）—— 面板未创建，未启动任何功能。")
		return nil
	end

	-- WindUI keeps its one window in WindUI.Window and never clears it: Window:Destroy() closes
	-- the UI and leaves the field set. With the library cached for the session (loadWindUI),
	-- every later CreateWindow is refused -- "You cannot create more than one window" -- and
	-- returns nil, which is every re-paste and every script after a closed one. By now the old
	-- panel's own Stop has run, so destroy whatever is left of it and clear the slot.
	local old = WindUI.Window
	if old then
		pcall(function()
			old:Destroy()
		end)
		WindUI.Window = nil
	end

	local Window = WindUI:CreateWindow({
		Title = BRAND,
		Author = opts.game, -- a second label under the title, stacked by WindUI's own layout
		Icon = ICON,
		Folder = opts.folder,
		Size = opts.size or UDim2.fromOffset(440, 400),
		HideSearchBar = opts.hideSearchBar, -- nil is WindUI's own default (shown)
		Topbar = { Height = TOPBAR_H, ButtonsType = "Mac" },
		OpenButton = { Title = BRAND, Enabled = true, Draggable = true },
	})
	if not Window then
		warn("[zegion] WindUI 打开窗口失败 —— 请重新进入服务器重置。未启动任何功能。")
		return nil
	end
	-- WindUI's own toggle is the hide-outright one, so it gets the secondary key. The
	-- primary key goes to the shade, below.
	Window:SetToggleKey(opts.hideKey or HIDE_KEY)
	-- After CreateWindow, not before: the UIScale instance is built with the window, and
	-- SetUIScale is what updates WindUI.UIScale itself -- which the shade measurement
	-- below reads to convert AbsoluteSize back into offsets.
	pcall(function()
		Window:SetUIScale(opts.scale or SCALE)
	end)

	-- Walk up from a frame we hold to find the window's ScreenGui; raise() lifts it and
	-- its "WindUI/*" overlay siblings, matched by name so Roblox's own CoreGui screens
	-- (which would reorder the player's actual game UI) are left alone.
	local mine = Window.UIElements.Main:FindFirstAncestorOfClass("ScreenGui")
	if mine and not raise(mine) then
		warn("[zegion] 面板仍在 PlayerGui 中 —— 缺少 gethui，Esc 菜单会盖住它")
	end

	-- WindUI selects nothing on its own, so a fresh panel opens on an empty body and the
	-- first tab has to be clicked before anything shows. Wrapped here rather than a
	-- SelectTab(1) at the bottom of all 14 scripts. A script that wants to land somewhere
	-- else just calls otherTab:Select() after its tabs exist -- last call wins.
	local rawTab, landed = Window.Tab, false
	function Window.Tab(self, cfg)
		local tab = rawTab(self, cfg)
		if not landed then
			landed = true
			tab:Select()
		end
		return tab
	end

	local isShaded
	local function setAuthorVisible(visible)
		local author = Window.UIElements.Main.Main.Topbar.Left.Title:FindFirstChild("Author")
		if author then
			author.Visible = visible
		end
	end
	isShaded = installShade(WindUI, Window, setAuthorVisible, opts.key or KEY)

	-- The live name, so a game that renames itself doesn't leave the panel lying --
	-- "Wings for Brainrots" ships as "+1 Wings for Brainrots", "Steal an Animal" is
	-- "Save Animals!" now. GetProductInfo is a yielding web call, so it runs after the
	-- window exists rather than in front of it: rate-limited or dead, it costs nothing
	-- but the fallback string.
	task.spawn(function()
		local ok, info = pcall(function()
			return game:GetService("MarketplaceService"):GetProductInfo(game.PlaceId)
		end)
		if ok and info and info.Name then
			Window:SetAuthor(info.Name)
			setAuthorVisible(not isShaded()) -- SetAuthor draws the label visible
		end
	end)

	return Window, WindUI
end

-- ponytail: deliberately NOT cached in getgenv. This file is one small request, and a
-- cached copy means editing it and re-pasting in the same session silently runs the old
-- one. WindUI is the expensive fetch and that IS cached, above.
return panel

end)()
getgenv().ZH_OBSIDIAN = (function()
--[[ Zegion panel (Obsidian) -- the same idea as panel.lua, for scripts that want the
     Obsidian look instead of WindUI. Loads Zegion's fork of Obsidian (obsidian/Library.lua).

     local panel = loadstring(game:HttpGet(PANEL_URL))()
     local Window, Library = panel({ game = "TP for Brainrots", size = UDim2.fromOffset(480, 320) })
     if not Window then return end

     Rows are Obsidian's own API, not WindUI's: Window:AddTab -> Tab:AddLeftGroupbox ->
     Groupbox:AddToggle("Idx", {Text, Default, Callback}). Nothing here translates between
     the two -- the callback timing and Set() re-entrancy differ, so an adapter would only
     hide a second set of quirks. panel.lua and every WindUI script are untouched.

     Open and close, the same on every platform:
       "-" button       top-right of the window, left of the drag icon: closes it (loops keep running)
       floating logo    a 56px draggable button, a third of the way in and a bit above the
                        middle of the screen (drag it anywhere). It is on
                        screen only while the window is closed; tap it to open the window
       RightControl     the same toggle from a keyboard
     Obsidian's own mobile Toggle/Lock buttons are turned off -- the logo replaces them.
     A window with a single tab hides its sidebar; a second tab brings it back as a 56px
     icon rail. Window:AddSettingsTab("Folder", { "IdxToNotSave" }) adds a Settings tab with
     the config manager (see "settings" below).
     Stop:  Library:Unload() -- runs every Library:OnUnload callback, then destroys the UI. ]]

-- brand ----------------------------------------------------------------------
local BRAND = "Zegion"
local KEY = Enum.KeyCode.RightControl -- open / close, same as the buttons
local DISPLAY_ORDER = 2147483643 -- Obsidian ships at 998, under the Esc menu's own screens
local MIN_WIDTH = 480 -- narrower and the title plus the search box run out of room beside the "-" and drag icon

-- Everything look-shaped lives here, so a restyle is one block. Warm charcoal with one
-- vermilion signal colour: an "on" toggle is the only saturated thing on screen. Swap
-- AccentColor alone for another signal (the design canvas tried #d8ff4f, #5cd1c4, #e8e3d8).
local PALETTE = {
	BackgroundColor = Color3.fromRGB(14, 13, 12), -- the ground
	MainColor = Color3.fromRGB(23, 22, 19), -- rows and groupboxes, one step up from the ground
	OutlineColor = Color3.fromRGB(46, 43, 37), -- borders visible without shouting
	AccentColor = Color3.fromRGB(255, 106, 61), -- toggles, tab underline, hover ring, the logo
	FontColor = Color3.fromRGB(236, 231, 221), -- warm off-white
}
local FONT = Enum.Font.RobotoMono -- Jura was tried and dropped: thin, squared strokes turn to mush at 11-14px. Obsidian's own default is Code
local RADIUS = 8 -- Obsidian ships 4; rows, boxes and buttons all follow it
local ICON = "zap" -- lucide's bolt: only the stand-in when the logo image cannot load

-- logo -----------------------------------------------------------------------
-- logo.png is a white mark on transparent, so ImageLabel.ImageColor3 tints it to whatever
-- AccentColor is. Executors cannot upload to Roblox, so the file is fetched once, written
-- next to the workspace and read back with getcustomasset; any missing piece falls back to
-- a lucide bolt, then to a plain "Z", so the buttons always exist.
local LOGO_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/logo.png"
local LOGO_DIR = "Zegion"
local LOGO_FILE = LOGO_DIR .. "/logo_v1.png" -- bump the suffix when logo.png changes, or the old copy is kept
local BUBBLE = 56 -- floating button; 44 is the touch-target floor, 56 reads on a phone
local BUBBLE_AT_X, BUBBLE_AT_Y = 0.346, 0.30 -- where its centre starts, as a fraction of the screen: a third of the way in, a bit above the middle
local RING_PX, RING_FADE = 1.5, 0.55 -- the bubble's light rim; raise the fade if it reads heavy, lower it if it still gets lost
local DRAG_SLOP = 8 -- px a press may wander and still count as a tap
local MIN_BTN = 28 -- title-bar "-" button, the size of Obsidian's drag icon beside it
local BTN_RIGHT = 46 -- its right edge's distance from the title bar's: the drag icon takes 10 + 28, then 8 of air
local MARK = 20 -- title-bar logo mark
local BAR_PAD = 34 -- room the mark takes off the left of the title holder: 8 + 20 + 6
local BAR_H = 48 -- Obsidian's title bar height, hardcoded in CreateWindow
local RAIL_W = 56 -- the icon-only sidebar a window gets once it has two tabs

local function logoAsset()
	if not (writefile and isfile and getcustomasset and makefolder and isfolder) then
		return nil
	end
	local ok, asset = pcall(function()
		if not isfolder(LOGO_DIR) then
			makefolder(LOGO_DIR)
		end
		if not isfile(LOGO_FILE) then
			local png = game:HttpGet(LOGO_URL)
			if type(png) ~= "string" or png:sub(2, 4) ~= "PNG" then
				error("logo.png 返回的不是 PNG 图片")
			end
			writefile(LOGO_FILE, png)
		end
		return getcustomasset(LOGO_FILE)
	end)
	return ok and asset or nil
end

-- Draws the mark into `btn` (a TextButton or TextLabel), whichever form is available.
local function drawMark(Library, btn, px, asset, fallbackSize)
	local scheme = Library.Scheme
	if asset then
		local img = Instance.new("ImageLabel")
		img.AnchorPoint = Vector2.new(0.5, 0.5)
		img.Position = UDim2.fromScale(0.5, 0.5)
		img.Size = UDim2.fromOffset(px, px)
		img.BackgroundTransparency = 1
		img.Image = asset
		img.ImageColor3 = scheme.AccentColor
		img.Parent = btn
		return
	end
	local glyph = Library:GetIcon(ICON)
	if glyph then
		local img = Instance.new("ImageLabel")
		img.AnchorPoint = Vector2.new(0.5, 0.5)
		img.Position = UDim2.fromScale(0.5, 0.5)
		img.Size = UDim2.fromOffset(px * 0.7, px * 0.7)
		img.BackgroundTransparency = 1
		img.ImageColor3 = scheme.AccentColor
		Library:ApplyLucideIcon(img, glyph)
		img.Parent = btn
	else
		btn.Text = "Z"
		btn.TextColor3 = scheme.AccentColor
		btn.TextSize = fallbackSize
		btn.Font = Enum.Font.Code
	end
end

-- Floating logo. Own press/drag handling rather than Obsidian's AddDraggableButton: that one
-- decides "tap" from the pointer's state at release and felt dead here. A press that moves
-- more than DRAG_SLOP drags the button; one that does not, opens the window on release.
-- Hidden while the window is open -- the window has its own "-".
local function installBubble(Library, asset)
	local UserInputService = game:GetService("UserInputService")
	local RunService = game:GetService("RunService")

	local view = Library.ScreenGui.AbsoluteSize
	if view.X < 100 or view.Y < 100 then
		view = workspace.CurrentCamera.ViewportSize
	end

	local btn = Instance.new("TextButton")
	btn.Name = "LogoBubble"
	btn.Size = UDim2.fromOffset(BUBBLE, BUBBLE)
	-- The fractions are of the whole screen; the ScreenGui starts below Roblox's top bar, so
	-- take its inset back out of y.
	local inset = game:GetService("GuiService"):GetGuiInset()
	btn.Position = UDim2.fromOffset(
		math.max(0, view.X * BUBBLE_AT_X - BUBBLE / 2),
		math.max(0, (view.Y + inset.Y) * BUBBLE_AT_Y - inset.Y - BUBBLE / 2)
	)
	btn.BackgroundColor3 = Library.Scheme.BackgroundColor
	btn.AutoButtonColor = false
	btn.BorderSizePixel = 0
	btn.Text = ""
	btn.Visible = false -- the Heartbeat below shows it once the window is closed
	local round = Instance.new("UICorner")
	round.CornerRadius = UDim.new(0, RADIUS + 6)
	round.Parent = btn
	-- A light rim, not OutlineColor: that one is dark-on-dark and vanished against night
	-- scenes and black floors. On bright ground the dark fill already carries the contrast
	-- and the rim reads as a crisp edge, so one stroke covers both. It follows the UICorner,
	-- so it traces the bubble's shape rather than boxing it.
	local ring = Instance.new("UIStroke")
	ring.Color = Library.Scheme.FontColor
	ring.Transparency = RING_FADE
	ring.Thickness = RING_PX
	ring.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	ring.Parent = btn
	drawMark(Library, btn, BUBBLE - 20, asset, 30)
	btn.Parent = Library.Floats

	local pressed, from, origin, moved
	btn.InputBegan:Connect(function(input)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			pressed, from, origin, moved = t, input.Position, btn.Position, false
		end
	end)
	Library:GiveSignal(UserInputService.InputChanged:Connect(function(input)
		if not pressed then
			return
		end
		local t = input.UserInputType
		if t ~= Enum.UserInputType.MouseMovement and t ~= pressed then
			return
		end
		local d = input.Position - from
		if not moved and math.sqrt(d.X * d.X + d.Y * d.Y) <= DRAG_SLOP then
			return
		end
		moved = true
		local size = Library.ScreenGui.AbsoluteSize
		btn.Position = UDim2.fromOffset(
			math.clamp(origin.X.Offset + d.X, 0, math.max(0, size.X - BUBBLE)),
			math.clamp(origin.Y.Offset + d.Y, 0, math.max(0, size.Y - BUBBLE))
		)
	end))
	Library:GiveSignal(UserInputService.InputEnded:Connect(function(input)
		if not pressed or input.UserInputType ~= pressed then
			return
		end
		local wasDrag = moved
		pressed = nil
		if not wasDrag then
			Library:Toggle(true)
		end
	end))

	-- Heartbeat, not a task loop: a resumed thread lacks the capability to write the hidden GUI.
	Library:GiveSignal(RunService.Heartbeat:Connect(function()
		local want = not Library.Toggled
		if btn.Visible ~= want then
			btn.Visible = want
		end
	end))
end

-- Title-bar controls: a "-" button that closes the window, and the logo mark beside it.
-- Obsidian doesn't expose its title bar, so it is found by shape: the 48px-tall, full-width,
-- transparent Frame directly under MainFrame; its title holder is whichever child carries
-- the TextLabel reading BRAND.
local function installTitleControls(Library, Window, asset)
	local topbar, label
	for _, c in ipairs(Window.MainFrame:GetChildren()) do
		if c:IsA("Frame") and c.BackgroundTransparency == 1 and c.Size == UDim2.new(1, 0, 0, BAR_H) then
			topbar = c
			break
		end
	end
	for _, d in ipairs(topbar and topbar:GetDescendants() or {}) do
		if d:IsA("TextLabel") and d.Text == BRAND then
			label = d
			break
		end
	end
	local holder = label and label.Parent
	if not holder then
		warn("[zegion] Obsidian 标题栏结构变了 —— 没有标题栏按钮。RightControl 仍可关闭。")
		return
	end

	-- Make room on the left for the mark; the holder centres its content in what's left.
	holder.Position = UDim2.fromOffset(BAR_PAD, 0)
	holder.Size = UDim2.new(0, holder.Size.X.Offset - BAR_PAD, 1, 0)

	-- And on the right for the "-": the search box lives in a wrapper that ends 49px from the
	-- right edge, just left of the drag icon. Pull that edge in by however far the button
	-- pushes past it, keeping the wrapper's left edge where it was.
	local pull = BTN_RIGHT + MIN_BTN + 8 - 49
	for _, c in ipairs(topbar:GetChildren()) do
		if c:IsA("Frame") and c.AnchorPoint == Vector2.new(1, 0.5) and c.Position.X.Offset == -49 then
			c.Position = UDim2.new(1, -49 - pull, 0.5, 0)
			c.Size = UDim2.new(c.Size.X.Scale, c.Size.X.Offset - pull, c.Size.Y.Scale, c.Size.Y.Offset)
			break
		end
	end

	local scheme = Library.Scheme
	local btn = Instance.new("TextButton")
	btn.Name = "Minimize"
	btn.AnchorPoint = Vector2.new(1, 0.5)
	btn.Position = UDim2.new(1, -BTN_RIGHT, 0.5, 0)
	btn.Size = UDim2.fromOffset(MIN_BTN, MIN_BTN)
	btn.BackgroundColor3 = scheme.MainColor
	btn.AutoButtonColor = false
	btn.BorderSizePixel = 0
	btn.Text = ""
	local round = Instance.new("UICorner")
	round.CornerRadius = UDim.new(0, RADIUS / 2)
	round.Parent = btn
	local ring = Instance.new("UIStroke")
	ring.Color = scheme.OutlineColor
	ring.Parent = btn
	local glyph = Library:GetIcon("minus")
	if glyph then
		local img = Instance.new("ImageLabel")
		img.AnchorPoint = Vector2.new(0.5, 0.5)
		img.Position = UDim2.fromScale(0.5, 0.5)
		img.Size = UDim2.fromOffset(MIN_BTN - 8, MIN_BTN - 8)
		img.BackgroundTransparency = 1
		img.ImageColor3 = scheme.FontColor
		Library:ApplyLucideIcon(img, glyph)
		img.Parent = btn
	else
		btn.Text = "-" -- icon pack unavailable: a plain dash still does the job
		btn.TextColor3 = scheme.FontColor
		btn.TextSize = 16
		btn.Font = Enum.Font.Code
	end
	btn.MouseEnter:Connect(function()
		ring.Color = scheme.AccentColor
	end)
	btn.MouseLeave:Connect(function()
		ring.Color = scheme.OutlineColor
	end)
	btn.MouseButton1Click:Connect(function()
		Library:Toggle(false)
	end)
	btn.Parent = topbar

	local mark = Instance.new("TextLabel")
	mark.Name = "Mark"
	mark.AnchorPoint = Vector2.new(0, 0.5)
	mark.Position = UDim2.new(0, 8, 0.5, 0)
	mark.Size = UDim2.fromOffset(MARK, MARK)
	mark.BackgroundTransparency = 1
	mark.Text = ""
	drawMark(Library, mark, MARK, asset, 16)
	mark.Parent = topbar
end

-- settings -------------------------------------------------------------------
-- Window:AddSettingsTab(folder, ignore) -- a "Settings" tab with Obsidian's config manager
-- (SaveManager): name, save, load, delete, autoload, import/export. Call it once, AFTER the
-- script has built the rest of its UI, because the autoload runs at the end of it and a
-- config can only restore controls that already exist. `folder` names the per-game config
-- folder under workspace/Zegion/. `ignore` lists Idx values that must not be saved, e.g. a
-- master switch, whose restore would flip everything else a second time.
--
-- Loading a config fires every control's callback, so a saved "Auto Click = on" starts
-- the loop. That is the point, and it is why autoload is something the user sets on
-- purpose: nothing loads until a config is marked autoload.
--
-- ponytail: SaveManager comes from upstream, unforked. Its load makes an empty
-- ObsidianLibSettings folder in workspace as a side effect; fork the file if that bothers you.
local SAVE_URL = "https://raw.githubusercontent.com/deividcomsono/Obsidian/main/addons/SaveManager.lua"
local SCALES = { "80%", "90%", "100%", "110%", "120%" }

local function addSettingsTab(Library, Window, folder, ignore, keyName)
	local ok, SaveManager = pcall(function()
		local src = game:HttpGet(SAVE_URL)
		if type(src) ~= "string" or #src < 1000 then
			error("raw.githubusercontent 返回空内容（触发限流）")
		end
		return assert(loadstring(src))()
	end)
	if not ok then
		warn("[zegion] SaveManager 加载失败（" .. tostring(SaveManager) .. "）—— 没有设置标签页。")
		return
	end

	SaveManager:SetLibrary(Library)
	SaveManager:IgnoreThemeSettings()
	SaveManager:SetFolder("Zegion/" .. folder)
	local skip = { "ZegionScale" }
	for _, idx in ipairs(ignore or {}) do
		skip[#skip + 1] = idx
	end
	SaveManager:SetIgnoreIndexes(skip)

	local Tab = Window:AddTab("设置", "settings")
	local Interface = Tab:AddLeftGroupbox("界面")
	Interface:AddDropdown("ZegionScale", {
		Text = "缩放比例",
		Values = SCALES,
		Default = "100%",
		Callback = function(v)
			pcall(function()
				Library:SetDPIScale(tonumber(tostring(v):match("%d+")))
			end)
		end,
	})
	Interface:AddLabel("打开 / 关闭：" .. keyName, true)

	SaveManager:BuildConfigSection(Tab)
	SaveManager:LoadAutoloadConfig()
end

-- size -----------------------------------------------------------------------
-- One window size for every Obsidian script, remembered between runs. A script no longer
-- picks its own: the last size you left a window at is used everywhere, and the first time
-- (or without file functions) it is DEFAULT_W x DEFAULT_H. Obsidian still clamps it to the
-- screen, so a phone gets a smaller window without anything being saved wrongly for a desktop
-- (the file is per machine).
local DEFAULT_W, DEFAULT_H = 640, 500
local MIN_HEIGHT = 240
local SIZE_FILE = LOGO_DIR .. "/window_size.txt"
local SIZE_SETTLE = 1.5 -- seconds a resize must sit still before it is written, so a drag is one write

local function loadSize()
	if not (isfile and readfile) then
		return DEFAULT_W, DEFAULT_H
	end
	local ok, w, h = pcall(function()
		if not isfile(SIZE_FILE) then
			return nil
		end
		local a, b = readfile(SIZE_FILE):match("^(%d+),(%d+)")
		return tonumber(a), tonumber(b)
	end)
	if ok and w and h and w >= MIN_WIDTH and h >= MIN_HEIGHT then
		return w, h
	end
	return DEFAULT_W, DEFAULT_H
end

local function watchSize(Library, Window)
	if not (writefile and makefolder and isfolder) then
		return
	end
	local RunService = game:GetService("RunService")
	local main = Window.MainFrame
	local saved = main.Size
	local seen, since = saved, os.clock()
	-- Heartbeat, not a task loop: a resumed thread lacks the capability to read the hidden GUI.
	Library:GiveSignal(RunService.Heartbeat:Connect(function()
		local now = main.Size
		if now ~= seen then
			seen, since = now, os.clock()
			return
		end
		if seen ~= saved and os.clock() - since >= SIZE_SETTLE then
			saved = seen
			pcall(function()
				if not isfolder(LOGO_DIR) then
					makefolder(LOGO_DIR)
				end
				writefile(SIZE_FILE, ("%d,%d"):format(seen.X.Offset, seen.Y.Offset))
			end)
		end
	end))
end

-- library --------------------------------------------------------------------
-- Obsidian keeps ONE ScreenGui and publishes itself as getgenv().Library, and a second
-- load does not unload the first -- two windows stack. So unload whatever is there before
-- fetching, and never cache: the library owns its own teardown, so a cached copy would be
-- one that Unload() had already gutted.
-- Zegion's fork (obsidian/Library.lua, edits marked FORK(zegion)), not deividcomsono's upstream.
local LIB_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/obsidian/Library.lua"

local function loadObsidian()
	local env = getgenv and getgenv() or {}
	local old = env.Library
	if old and old.Unload then
		pcall(function()
			old:Unload()
		end)
	end
	if not game:IsLoaded() then
		game.Loaded:Wait() -- HttpGet during the join is flaky; don't burn tries on it
	end

	local last
	for attempt = 1, 5 do
		local ok, lib = pcall(function()
			local src = game:HttpGet(LIB_URL)
			if type(src) ~= "string" or #src < 1000 then
				error("raw.githubusercontent 返回空内容（触发限流）")
			end
			return assert(loadstring(src))()
		end)
		if ok and lib then
			return lib
		end
		last = tostring(lib)
		warn(("[zegion] Obsidian 加载失败 %d/5：%s"):format(attempt, last))
		task.wait(2 * attempt)
	end
	return nil, last
end

-- panel ----------------------------------------------------------------------
-- opts.game  the footer, until the live name lands (required)
-- opts.size  accepted and ignored: one remembered size serves every script (see "size" above)
-- opts.key   open / close key, default RightControl
-- opts.statusBar  true reserves the 36px status strip; then Window:SetStatus({ {"Zone", 4}, ... })
--                 and Window:SetStatusAction("Unload", fn, true) fill it. Off by default: an
--                 empty strip is 36px of nothing
-- opts.scale UI scale, e.g. 0.9; default is Obsidian's own 100%
local function panel(opts)
	local Library, why = loadObsidian()
	if not Library then
		warn("[zegion] Obsidian 加载失败（" .. tostring(why) .. "）—— 面板未创建，未启动任何功能。")
		return nil
	end

	-- Palette first: elements read the scheme when they're built, so anything created by
	-- CreateWindow already comes out in it. The registry pass afterwards catches what
	-- Obsidian built at load (floats, tooltips, notifications).
	for key, color in pairs(PALETTE) do
		Library.Scheme[key] = color
	end

	local asset = logoAsset()

	local width, height = loadSize()
	local Window = Library:CreateWindow({
		Title = BRAND,
		Footer = opts.game,
		Size = UDim2.fromOffset(width, height),
		Font = FONT,
		CornerRadius = RADIUS,
		Center = true,
		AutoShow = true,
		Resizable = true,
		AlwaysOnTop = true, -- OnTopOfCoreBlur, or the Esc menu's blur frosts the panel
		ShowCustomCursor = false, -- Obsidian hides the Roblox cursor and draws a "+" crosshair while the window is open
		StatusBar = opts.statusBar == true, -- fork: the strip under the title bar; Window:SetStatus / SetStatusAction fill it
		ShowMobileButtons = false, -- its Toggle/Lock buttons; the floating logo replaces them
		ToggleKeybind = opts.key or KEY,
		NotifySide = "Right",
	})
	if not Window then
		warn("[zegion] Obsidian 打开窗口失败。未启动任何功能。")
		return nil
	end

	pcall(function()
		Library.ScreenGui.DisplayOrder = DISPLAY_ORDER
	end)

	Library:UpdateColorsUsingRegistry()

	-- Obsidian's own 100% unless a script asks. SetDPIScale takes a percent and rescales
	-- every UIScale it owns, so the window, rows, text and dropdowns move together and Size
	-- offsets stay in unscaled pixels.
	if opts.scale then
		pcall(function()
			Library:SetDPIScale(opts.scale * 100)
		end)
	end

	-- Sidebar (fork): one tab needs none. Counted as the script adds tabs, so a second tab
	-- brings it back without the script knowing.
	local tabs, addTab = 0, Window.AddTab
	Window.AddTab = function(self, ...)
		local tab = addTab(self, ...)
		tabs += 1
		if tabs < 2 then
			Window:SetSidebarHidden(true)
		else
			Window:SetSidebarRail(RAIL_W)
		end
		return tab
	end
	Window.AddSettingsTab = function(_, folder, ignore)
		addSettingsTab(Library, Window, folder, ignore, (opts.key or KEY).Name)
	end

	installTitleControls(Library, Window, asset)
	installBubble(Library, asset)
	watchSize(Library, Window)

	-- The live name, after the window exists: GetProductInfo yields, and rate-limited or
	-- dead it costs nothing but the fallback footer.
	task.spawn(function()
		local ok, info = pcall(function()
			return game:GetService("MarketplaceService"):GetProductInfo(game.PlaceId)
		end)
		if ok and info and info.Name then
			pcall(function()
				Window:SetFooter(info.Name)
			end)
		end
	end)

	return Window, Library
end

-- ponytail: deliberately not cached, for the same reason panel.lua isn't -- edit, re-paste,
-- and the old copy would silently run.
return panel

end)()

end
local __zh_oldGet = game.HttpGet
game.HttpGet = function(self, url, ...)
    if type(url) == "string" and url:find("raw.githubusercontent.com/odessan/Zegion/main/panel", 1, true) then
        if url:find("panel_obsidian.lua", 1, true) then
            return "return getgenv().ZH_OBSIDIAN"
        end
        return "return getgenv().ZH_WINDUI"
    end
    return __zh_oldGet(self, url, ...)
end

--[[ Anime Farm -- sell crates, level units, roll + buy + place + open boxes, upgrades, grades, rewards (81833593897486)
     PlaceVersion 15. Only Grade and Trait move the character (v15 made both rolls need you at the stand); every
     other remote below was accepted from 55-74 studs away (the plot is ~120 studs across).

     SELL    : PickupCrateBox(CollectPart) takes every pending ball as one crate Tool (889 balls = 27.3M in one go),
               then SellCrate(crate InventoryKey) pays it out, 0.1s later, from 55 studs off the sell NPC.
     LEVEL UP: RequestPlayerUnitLevelUp(dropper part). The cheapest payback first across every placed unit and
               every income upgrade, one spender, so two loops never fight over the cash. Payback of a level is
               cost / (0.12 x drop / 4s) and grows x1.205 a level, so low levels go first. Up to MaxPlayerUnitLevel 50.
               Same-frame bursts are dropped (5 sent, 1 taken); 0.25s apart all took.
     BOXES   : NewRequestConveyorRoll is free and re-rolls the belt every ~1s (RollCooldownUntil), replacing the
               box on it. Only a box whose expected level-1 drop (box's unit chances x variant multiplier) beats
               the weakest placed unit's CURRENT drop (levels included) by BOX_MARGIN is bought, so the plot never
               gets weaker (ranking by base drop instead swapped levelled units for Guild/Pirate boxes in the first
               live run): PurchaseConveyorRoll(box, variant,
               price). It is placed on a free slot (the weakest unit is removed to the backpack when there is none)
               with PlaceBoxOnDropper(part, box, variant), and OpenBoxOnDropper(part) (InvokeServer -> unit name,
               variant) the moment BoxService.IsBoxReady says so. The unit lands on that dropper.
     EQUIP   : RemovePlayerUnitFromDropper(part) + PlacePlayerUnitOnDropper(part, guid), our own rule. A free slot
               gets the best backpack unit at equal level (L1 drop); a full plot swaps the weakest placed unit
               (drop now) for it when its L1 drop is higher (strict, so no ping-pong) and judge() says the levelling
               pays back. NOT the game's EquipBestPlayerUnits: that ranks by drop now, so a fresh L1 Unbound GRYuno
               (1.57M, 20x at equal level) stayed in the backpack behind a L36 NIKakashi (4.04M), and it would put
               Kakashi straight back over Yuno after our swap. Live: Kakashi-over-Yuno swapped back in 2s, stayed.
               Droppers carry no guid and the data no dropper: unplace() reads which guid turned unequipped.
     UPGRADES: PurchaseUpgrade(name) from anywhere. Crate Cash and Base Expansion are ranked by payback with the
               level-ups; Conveyor Luck / Open Time / Luck have no income formula, so they count as +X% income
               (OTHER_VALUE). Walk Speed is never bought: nothing here walks.
     COMPARE : a unit's every stat is its level-1 drop (unit base x variant x grade x trait); damage and tower
               health follow it and every level scales all units by the same 1.12, so units compare exactly at
               an equal level. judge() weighs a box (or unit) against what it would push out at THAT unit's
               level and at L50, and counts price + levelling the new one up + the slot's income lost while the
               box opens. Verdict Replace / Keep current / Invest in both (empty slot). The buy and place rule
               ("Pays back", default) uses it; "Beats now" is the simpler L1-beats-current rule. The panel shows
               the belt's verdict; Print side-by-side (or getgenv().animeFarmCompare()) prints every unit.
     GRADE   : NewRerollPlayerUnitGrade(guid, useToken, currentGrade). A roll REPLACES the grade (D -> F seen),
               so it rolls the best placed unit only until it reaches the target, then moves to the next one.
               Pays with tokens (BestOf 2), cash (~10 x level-1 drop scaled by level, 993K at L21; capped at a %
               of cash per roll) or tokens then cash.
               v15 gate (client GUI and server): the unit must be OFF the plot and you within GradeService.
               ROLL_RANGE 25 of the GradingHitbox part (Workspace.Systems.Interactables.Grading, ~105 studs from the
               plot), unless you own Bluetooth (Mad Scientist craft: 10 BluetoothPotion + 100 of each token +
               Cursed + 5 Transcendent; or a BluetoothPotion). Refused silently, nothing spent. So a SESSION:
               teleport to the stall once, then per unit take it off its dropper, roll to the target, put it back
               (both remotes work from the stall, 174 studs off), next; home when nothing is left or an obby is due.
               The first version went home every 30 rolls and between units: it shuttled every ~30s.
               Live: DEAki F -> A in 10 token rolls, ~3.5s of travel a trip, unit back on its dropper.
               Stands on the ground just outside the stall on the side it came from (13 from the hitbox centre,
               in range); the centre itself is the awning. Twins (two fresh TIHange) made the trip take the wrong
               one off and give up every few seconds: it now rolls the twin. A removal the mirror confirmed late
               left the unit in the backpack: it now waits 3s more. Neither branch has been staged live.
     TRAIT   : RerollPlayerUnitTrait(guid, currentTrait), Trait tokens only, same stop-at-target rule, same v15
               gate and trip at the TraitsHitbox (~145 studs). Live: MAHimmel FortuneI -> FortuneIII in 16.
               A roll replaces, so running out of tokens mid-chase can leave a unit worse than it started.
     TOWER   : StartInfinityTowerBattle(tower, 4 guids) + SetInfinityTowerAutoBattle(tower, true); the server's
               Auto restarts each run. Units keep producing while they fight. Floors roll Trait/Grade tokens,
               cash, potions. The next tower needs floor 250 (locked start returns nil).
     WALLET  : one lock around every cash spend; without it a box bought between a level-up's check and the
               server got the level-up refused.
     REWARDS : ClaimAllIndexRewards (+2 grade tokens seen), ClaimPlaytimeReward(i) for each Claimable one,
               ClaimDailyReward, ClaimOfflineEarnings.
     OBBY    : one PivotTo straight onto Workspace.Systems.Obby.VictoryParts.<Easy|Medium|Hard>Obby (y ~370-406,
               ~400 studs off; 420 held) and the game's own circle check fires ClaimObbyBonus(part) within 0.2s;
               ours is the fallback. Fired from the plot it does nothing. Then PivotTo back to where you were,
               watched 2.5s: the obby's lava pulls you to its start just after you leave (2 of 3 claims), so it
               jumps again. Easy 2 Grade tokens / 5 min, Medium 5 + Luck buff / 10 min, Hard 5 + Grade Speed
               buff + 1 BluetoothPotion / 15 min = ~74 Grade tokens and 4 Bluetooth potions an hour.
               Live: Easy, Medium, Hard claimed, each ~1-3s away from the plot.
     ANTI-AFK: the game's AntiAfk fires RejoinRemote after 900s without InputBegan/Ended and teleports you to a
               reserved server (that is what ended the first bridge session). An F15 key event every 60s resets it
               (same kit and fix as blue_lock_farm.lua).

     Probed and dead (do not re-probe):
       PurchaseConveyorRoll at price 1        refused, the server charges the real price
       PurchaseConveyorRoll for a box not on the belt   refused (both at 1 and at the real price)
       PlaceBoxOnDropper keeping the box      no: the count drops by one like it should
       buy -> level -> sell to the merchant   unit sells for 20 drops, box for 35%: only Slayer/Pirate net a
                                              profit and the best case is ~290K per 41s slot, << the farm
       StartInfinityTowerBattle on a locked tower   returns nil (Pirate Island with Distant Castle best 214)
       Grade / trait roll on a placed unit, or from the plot   refused silently since v15 (see GRADE)
       ClaimPlaytimeReward(4) / (5) while Claimable   nothing happens (2026-11-15, v15 tiered rewards; the game's
                                              own button sends the same call); 1-3 claimed fine. Unresolved
     Movement (Z.moves 2026-11-14): hops kept to 40 studs, 80 reverted; glide pulled back at 30 studs/s. One 40
       hop undone 2026-11-15, so travel() drops to 60% per revert and walks the rest.
     Live test 2026-11-14: every toggle on, 4 min: 0 refusals, 38 crates, income 1.12M/s -> 2.87M/s; started
       once with an emptied slot (Equip Best refilled it, junk boxes stayed held).
     Live test 2026-11-15 (v15): every toggle on, 3 min, started with a slot emptied by hand: 0 WARN, slot refilled
       in 2s, 25 crates, grade and trait trips until both token pools ran out, every unit back on the plot.
     Not wired (Robux): SkipBoxOnDropper / Skip All (dev products SkipTimers / SkipAllTimers), AutoConveyor pass,
       BoxPurchaseProductId. Not wired (out of reach / unprobed): Crate Polisher (1.5e14 + 11 expansions),
       collectables, item rain, potions (UseItem: a BluetoothPotion would skip the stall trips), variant
       tokens, codes.
     The PS.Client.Controllers / JJK half of the decompile is a sibling game's kit (its Net remote does not exist
     here); everything above is ReplicatedStorage.Client.Core.

     RightControl opens / closes the panel. Stop: getgenv().animeFarmStop() ]]

-- config ---------------------------------------------------------------------
local SELL_EVERY = 6 -- between crate pickups. One crate holds every pending ball, so this is only how stale the cash is
local SELL_WAIT = 2 -- the crate Tool must show up inside this after PickupCrateBox
local SPEND_GAP = 0.3 -- between purchases. 0.25 apart all took; same-frame bursts are dropped
local SPEND_IDLE = 1 -- when nothing is worth buying, look again after this
local MAX_PAYBACK = 3600 -- seconds. A level-up or upgrade that takes longer to pay for itself waits (raise to spend harder)
local OTHER_VALUE = { ConveyorLuck = 0.15, OpenTimeBoost = 0.05, Luck = 0.05 } -- treated as +this share of income
local BACKOFF = 10 -- a purchase the server did not take is not retried for this long
local CONFIRM = 1.5 -- a purchase must show in the data inside this
local ROLL_SPARE = 0.05 -- added to RollCooldownUntil before the next roll
local BOX_MARGIN = 1.25 -- a box's expected L1 drop must beat the weakest placed unit's current drop by this factor (raise to buy fewer, better boxes)
local BOX_SHARE_DEFAULT = 50 -- % of cash one box may cost
local BOX_INV_CAP = 95 -- stop buying at this many boxes held (the game's cap is 100)
local OPEN_WAIT = 6 -- OpenBoxOnDropper is an InvokeServer; give up on it after this
local EQUIP_GAP = 3.2 -- between two unit swaps, so the level loop and the box loop see each one land
local GRADE_GAP = 0.8 -- fallback roll gap; the real one is GradeService.GetRerollCooldown (0.75s, x0.75 with a token)
local HOP_MAX = 40 -- studs per hop once a whole teleport was undone (Z.moves 2026-11-14: 40 held); a revert drops it to 60%
local HOP_GAP = 0.35 -- after a hop the position must still be there; a pull-back shows inside this
local WALK_TIMEOUT = 40 -- a walk (after a hop was undone) gives up after this
local STAND_IN = 4 -- studs from the spot in front of the stall to stop at; the server allows GradeService.ROLL_RANGE (25) from its centre
local STAND_OFF = 2 -- studs outside the stall's hitbox edge to stand (the spot is 13 from its centre)
local ARRIVE_SETTLE = 0.5 -- after arriving, before the first roll: the server has to see you there
local ROLL_DUD = 4 -- this many rolls in a row that spend nothing = the server is refusing; go home
local OBBY_CLAIM_WAIT = 3 -- the game's own circle check claims within 0.2s of landing; our ClaimObbyBonus after this
local OBBY_HOME_WATCH = 2.5 -- the obby's lava can pull you to its start just after you leave; watch this long, then jump again
local OBBY_POLL = 5 -- cooldowns are looked at this often (they are 5 / 10 / 15 minutes)
local GRADE_SHARE = 10 -- % of cash one cash grade roll may cost
local CLAIM_EVERY = 20
local AFK_BEAT = 60 -- an F15 key event this often resets the game's 900s AntiAfk rejoin
local WATCHDOG = 90 -- a loop whose breadcrumb has not moved this long is logged as stuck

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().animeFarmStop then
	getgenv().animeFarmStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[animefarm]", ...)
end

-- The strip is drained from a Heartbeat: a resumed loop thread that writes to the window throws
-- "lacking capability Plugin" after its first task.wait.
local pending, lastSaid = {}, {}
local function say(slot, msg, quiet)
	pending[slot] = msg
	if not quiet and msg ~= lastSaid[slot] then
		lastSaid[slot] = msg
		log(slot .. ": " .. msg)
	end
end

-- game -----------------------------------------------------------------------
local RS = ReplicatedStorage
local Remotes = RS:WaitForChild("Remotes", 15)
local ok, CDM, BS, PUS, US, UL, BL, VS, GL, PRS, PRL = pcall(function()
	return require(RS.Client.Data.ClientDataManager),
		require(RS.Shared.Services.BoxService),
		require(RS.Shared.Services.PlayerUnitService),
		require(RS.Shared.Services.UpgradesService),
		require(RS.Shared.Core.Storage.Game.UpgradesLibrary),
		require(RS.Shared.Core.Storage.Game.BoxesLibrary),
		require(RS.Shared.Services.VariantService),
		require(RS.Shared.Core.Storage.Game.GradesLibrary),
		require(RS.Shared.Services.PlaytimeRewardsService),
		require(RS.Shared.Core.Storage.Game.PlaytimeRewardsLibrary)
end)
if not Remotes or not ok then
	warn("[animefarm] the game's modules did not load:", CDM)
	return
end
local function R(name)
	return Remotes:WaitForChild(name, 10)
end
local MAX_LEVEL = require(RS.Shared.Constants).MaxPlayerUnitLevel or 50

local function data()
	return CDM.GetData()
end
local function cash()
	local d = data()
	return d and d.Currency and d.Currency.Cash or 0
end

local SUFFIX = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }
local function fmt(n)
	local i = 1
	while n >= 1000 and i < #SUFFIX do
		n /= 1000
		i += 1
	end
	return ("%.3g"):format(n) .. SUFFIX[i]
end
assert(fmt(25000) == "25K" and fmt(1500) == "1.5K" and fmt(100) == "100", "fmt")

local function ticked(values)
	local set = {}
	for k, v in pairs(values) do
		if type(v) == "string" then
			set[v] = true
		elseif v then
			set[k] = true
		end
	end
	return set
end
assert(ticked({ "a" }).a and ticked({ b = true }).b and not ticked({ c = false }).c, "ticked")

-- world ----------------------------------------------------------------------
local CollectionService = game:GetService("CollectionService")

local function root()
	local c = player.Character
	local h = c and c:FindFirstChildOfClass("Humanoid")
	if not (h and h.Health > 0) then
		return nil
	end
	return c:FindFirstChild("HumanoidRootPart"), h
end
local function flat(a, b)
	return Vector2.new(a.X - b.X, a.Z - b.Z).Magnitude
end

-- One whole-distance teleport first: 2026-11-15 plot -> Grading stall (105), plot -> obby finish (420) and obby ->
-- plot (379) all held (the 80-stud revert of 2026-11-14 did not come back). If one is undone, hops of hopMax
-- studs for the rest of the run, each judged, then Humanoid:MoveTo re-issued every second. No glide (pulled back
-- at 30 studs/s, slower than either).
local hopMax, jumpOk = HOP_MAX, true
local function travel(pos, tol)
	local r = root()
	if not r then
		return false
	end
	if jumpOk and flat(r.Position, pos) > tol then
		local p = pos + Vector3.new(0, 3, 0)
		r.CFrame = CFrame.new(p) * r.CFrame.Rotation
		r.AssemblyLinearVelocity = Vector3.zero
		task.wait(HOP_GAP)
		r = root()
		if not r then
			return false
		end
		if flat(r.Position, p) > 10 then
			jumpOk = false
			log(("a %d-stud teleport was undone; hopping from now on"):format(math.floor(flat(r.Position, pos))))
		end
	end
	local start = r.Position
	local n = flat(start, pos) > tol and math.ceil(flat(start, pos) / hopMax) or 0
	for i = 1, n do
		r = root()
		if not r then
			return false
		end
		local p = start:Lerp(pos, i / n) + Vector3.new(0, 3, 0)
		r.CFrame = CFrame.new(p) * r.CFrame.Rotation
		r.AssemblyLinearVelocity = Vector3.zero
		task.wait(HOP_GAP)
		r = root()
		if not r then
			return false
		end
		if flat(r.Position, p) > 10 then
			hopMax = math.max(15, math.floor(hopMax * 0.6))
			log(("a %d-stud hop was undone; hops are %d studs now, walking the rest"):format(math.floor(flat(start, pos) / n), hopMax))
			break
		end
	end
	local t0 = os.clock()
	while true do
		local r2, h = root()
		if not r2 then
			return false
		end
		if flat(r2.Position, pos) <= tol then
			return true
		end
		if os.clock() - t0 > WALK_TIMEOUT then
			return false
		end
		h:MoveTo(pos)
		task.wait(1)
	end
end

-- guid -> dropper of a unit off its slot on a roll trip: the slot is held for it, so neither the box loop nor
-- the equip pass fills it while it is away
local away = {}
local function isHeld(d)
	for _, p in pairs(away) do
		if p == d then
			return true
		end
	end
	return false
end

local function plot()
	local pm = workspace:FindFirstChild("Map") and workspace.Map:FindFirstChild("PlotModels")
	local p = pm and pm:FindFirstChild(player.Name)
	return p and p:FindFirstChild("Systems")
end

-- every dropper part of your plot, unlocked ones only
local function droppers()
	local out = {}
	local s = plot()
	local conv = s and s:FindFirstChild("TycoonConveyor") and s.TycoonConveyor:FindFirstChild("Conveyors")
	if not conv then
		return out
	end
	for _, c in ipairs(conv:GetChildren()) do
		local f = c:FindFirstChild("Droppers")
		for _, d in ipairs(f and f:GetChildren() or {}) do
			if d:IsA("BasePart") and d:GetAttribute("Unlocked") then
				out[#out + 1] = d
			end
		end
	end
	return out
end

local function unitOf(d, level)
	return {
		PlayerUnitName = d:GetAttribute("PlayerUnitName"),
		PlayerUnitVariant = d:GetAttribute("PlayerUnitVariant"),
		PlayerUnitLevel = level or d:GetAttribute("PlayerUnitLevel") or 1,
		PlayerUnitGrade = d:GetAttribute("PlayerUnitGrade"),
		PlayerUnitTrait = d:GetAttribute("PlayerUnitTrait"),
	}
end
local function dropOf(d, level)
	return PUS.GetPlayerUnitCashPerDrop(player, unitOf(d, level))
end

-- expected level-1 drop of a box, from its units' chances
local BOX_EV = {}
for name, b in pairs(BL) do
	if type(b) == "table" and b.BoxPrice and type(b.PlayerUnits) == "table" then
		local sum, w = 0, 0
		for _, u in pairs(b.PlayerUnits) do
			if type(u) == "table" then
				sum += (u.CashPerDrop or 0) * (u.Chance or 0)
				w += u.Chance or 0
			end
		end
		BOX_EV[name] = w > 0 and sum / w or 0
	end
end
assert(BOX_EV.Pirate and math.abs(BOX_EV.Pirate - 92.5) < 0.01, "Pirate EV is 92.5 (60x45 + 90x30 + 130x15 + 190x10)")
local function boxValue(name, variant)
	return (BOX_EV[name] or 0) * VS.GetMultiplier(variant or "Normal")
end

-- slots: free unlocked droppers, and the placed unit with the lowest drop as it is NOW (levels included).
-- A box is bought only when its level-1 expected drop beats that: the plot never gets weaker. Ranking by
-- level-1 drop instead (base value) swapped out levelled units for cheap Guild/Pirate boxes in the first run.
local function slotState()
	local free, weakest, weakVal, boxes, units = nil, nil, math.huge, 0, 0
	for _, d in ipairs(droppers()) do
		local t = d:GetAttribute("Type")
		if t == nil then
			if not isHeld(d) then
				free = free or d
			end
		elseif t == "Box" then
			boxes += 1
		elseif t == "PlayerUnit" then
			units += 1
			local v = dropOf(d)
			if v < weakVal then
				weakest, weakVal = d, v
			end
		end
	end
	return free, weakest, weakest and weakVal or 0, boxes, units
end

-- farm -----------------------------------------------------------------------
local stats = { sold = 0, soldBalls = 0, levels = 0, upgrades = 0, rolls = 0, bought = 0, placed = 0, opened = 0, graded = 0, obby = 0 }
local beat = {} -- loop -> { at = os.clock(), step = "..." }
local function step(loop, what)
	beat[loop] = { at = os.clock(), step = what }
end

local function waitFor(pred, secs)
	local t0 = os.clock()
	repeat
		if pred() then
			return true
		end
		task.wait(0.1)
	until os.clock() - t0 > secs
	return pred() and true or false
end

-- One wallet for every loop that spends cash (levels, upgrades, boxes, cash grade rolls). Without it a box bought
-- between a level-up's cash check and the server handling it got the level-up refused (cost 80.1M, cash 63.4M
-- after). First come, first served: a plain busy flag let back-to-back cash grade rolls re-take it in the
-- same instant they freed it, and rolling and levelling sat starved behind them for 100s+.
local nextTicket, serving = 0, 0
local function withWallet(fn)
	local mine = nextTicket
	nextTicket += 1
	while serving ~= mine do
		task.wait(0.03)
	end
	local good, a = pcall(fn)
	serving += 1
	if not good then
		error(a, 0)
	end
	return a
end

-- one generation counter per loop: flipping a toggle off and on never leaves two threads running
local gen = {}
local function loop(name, body)
	gen[name] = (gen[name] or 0) + 1
	local mine = gen[name]
	task.spawn(function()
		while gen[name] == mine do
			step(name, "tick")
			local good, err = pcall(body, function()
				return gen[name] == mine
			end)
			if not good then
				warn("[animefarm] " .. name .. ": " .. tostring(err))
				task.wait(2)
			end
		end
		beat[name] = nil
	end)
end
local function stop(name)
	gen[name] = (gen[name] or 0) + 1
	beat[name] = nil
end

-- sell -----------------------------------------------------------------------
local function crateTool()
	for _, where in ipairs({ player.Character, player:FindFirstChild("Backpack") }) do
		for _, t in ipairs(where and where:GetChildren() or {}) do
			if t:IsA("Tool") and t:GetAttribute("InventoryType") == "Crate" then
				return t
			end
		end
	end
	return nil
end

local function sellBody(alive)
	local s = plot()
	local cp = s and s:FindFirstChild("TycoonConveyor") and s.TycoonConveyor:FindFirstChild("CollectPart")
	if cp and not crateTool() and (cp:GetAttribute("PendingBallCount") or 0) > 0 then
		step("sell", "pickup")
		R("PickupCrateBox"):FireServer(cp)
		waitFor(crateTool, SELL_WAIT)
	end
	local tool = crateTool()
	if tool then
		-- the crate Tool carries its own payout ("Cash" = "27.34M"); a cash diff is muddied by the spend loop
		local key, worth, balls = tool:GetAttribute("InventoryKey"), tostring(tool:GetAttribute("Cash") or "?"), tool:GetAttribute("BallCount") or 0
		step("sell", "sell " .. tostring(key))
		R("SellCrate"):FireServer(key)
		if waitFor(function()
			return tool.Parent == nil
		end, 3) then
			stats.sold += 1
			stats.soldBalls += balls
			say("sell", ("sold a crate of %d balls for %s"):format(balls, worth))
		else
			say("sell", "WARN crate not sold (" .. tostring(key) .. ")")
		end
	end
	local t0 = os.clock()
	while alive() and os.clock() - t0 < SELL_EVERY do
		task.wait(0.25)
	end
end

-- spend: level-ups + upgrades, cheapest payback first ------------------------
local spendLevels, spendUpgrades = false, false
local upgradeOn = { CrateCashBoost = true, PlayerUnitExpansion = true, ConveyorLuck = true, OpenTimeBoost = true, Luck = true }
local UPGRADE_LABELS = {
	{ "PlayerUnitExpansion", "Base Expansion (+1 slot)" },
	{ "CrateCashBoost", "Crate Cash Boost" },
	{ "ConveyorLuck", "Conveyor Luck (better boxes)" },
	{ "OpenTimeBoost", "Open Time Boost" },
	{ "Luck", "Luck Boost" },
}
local refused = {} -- key -> os.clock() until which it is skipped

local function amount(u, n)
	local good, v = pcall(u.GetAmount, n)
	return good and tonumber(v) or 0
end

local function candidates()
	local list = {}
	local cps = PUS.GetCashPerSecond(player)
	local _, _, weakVal = slotState()
	if spendLevels then
		for _, d in ipairs(droppers()) do
			local lvl = d:GetAttribute("PlayerUnitLevel")
			if d:GetAttribute("Type") == "PlayerUnit" and lvl and lvl < MAX_LEVEL then
				local cost = PUS.GetLevelUpgradeCost(player, unitOf(d), lvl + 1)
				local gain = (dropOf(d, lvl + 1) - dropOf(d)) / 4
				if cost and gain > 0 then
					list[#list + 1] = { key = "L:" .. d:GetFullName(), cost = cost, payback = cost / gain, part = d, level = lvl }
				end
			end
		end
	end
	if spendUpgrades then
		local up = data().Upgrades or {}
		for name in pairs(upgradeOn) do
			local u = UL[name]
			local n = US.GetTimesPurchased(player, name)
			if u and (not u.MaxPurchases or n < u.MaxPurchases) then
				local good, cost = pcall(u.GetPrice, n)
				if good and cost then
					local gain
					if name == "CrateCashBoost" then
						gain = cps * (amount(u, n + 1) - amount(u, n)) / (1 + amount(u, n))
					elseif name == "PlayerUnitExpansion" then
						gain = math.max(weakVal, 1) / 4 -- a new slot ends up holding about what the weakest one does
					else
						gain = cps * (OTHER_VALUE[name] or 0.02)
					end
					if gain > 0 then
						list[#list + 1] = { key = "U:" .. name, cost = cost, payback = cost / gain, upgrade = name, have = up[name] or n }
					end
				end
			end
		end
	end
	table.sort(list, function(a, b)
		return a.payback < b.payback
	end)
	return list
end

local function spendBody(alive)
	local now = os.clock()
	local pick
	for _, c in ipairs(candidates()) do
		if not (refused[c.key] and refused[c.key] > now) then
			pick = c
			break
		end
	end
	if not pick or pick.payback > MAX_PAYBACK then
		say("spend", pick and ("next: %s pays back in %ds (> %ds)"):format(pick.upgrade or ("level " .. (pick.level + 1)), math.floor(pick.payback), math.floor(MAX_PAYBACK)) or "nothing to buy")
		task.wait(SPEND_IDLE)
		return
	end
	if pick.cost > cash() then
		say("spend", ("saving %s for %s"):format(fmt(pick.cost), pick.upgrade or (pick.part:GetAttribute("PlayerUnitName") .. " L" .. pick.level + 1)))
		task.wait(SPEND_IDLE)
		return
	end
	step("spend", pick.key)
	local took = withWallet(function()
	if pick.cost > cash() then
		return "skip" -- another loop spent it while we waited for the wallet
	end
	local took
	if pick.part and (pick.part:GetAttribute("Type") ~= "PlayerUnit" or pick.part:GetAttribute("PlayerUnitLevel") ~= pick.level) then
		return "skip" -- the box loop swapped this slot since the list was made; rank again
	elseif pick.part then
		local before = cash()
		R("RequestPlayerUnitLevelUp"):FireServer(pick.part)
		-- the level attribute lands before the cash mirror does; ranking again on the stale cash got the next
		-- level-up refused (3 times in a 3-minute soak), so wait for both
		took = waitFor(function()
			return (pick.part:GetAttribute("PlayerUnitLevel") or 0) > pick.level
		end, CONFIRM)
		if took then
			stats.levels += 1
			waitFor(function()
				return cash() ~= before
			end, 1) -- the level attribute lands before the cash mirror; ranking on stale cash gets the next one refused
		else
			log(("level-up refused: %s L%d cost %s, cash %s, now %s L%s"):format(tostring(pick.part:GetAttribute("PlayerUnitName")), pick.level, fmt(pick.cost), fmt(cash()), tostring(pick.part:GetAttribute("Type")), tostring(pick.part:GetAttribute("PlayerUnitLevel"))))
		end
	else
		local n = US.GetTimesPurchased(player, pick.upgrade)
		R("PurchaseUpgrade"):FireServer(pick.upgrade)
		took = waitFor(function()
			return US.GetTimesPurchased(player, pick.upgrade) > n
		end, CONFIRM)
		if took then
			stats.upgrades += 1
			say("spend", ("bought %s (%s, pays back in %ds)"):format(pick.upgrade, fmt(pick.cost), math.floor(pick.payback)))
		end
	end
	return took
	end)
	if took == "skip" then
		return
	end
	if not took then
		refused[pick.key] = os.clock() + BACKOFF
		say("spend", "WARN not taken: " .. pick.key)
	end
	if alive() then
		task.wait(SPEND_GAP)
	end
end

local function setSpend()
	if spendLevels or spendUpgrades then
		if not beat.spend then
			loop("spend", spendBody)
		end
	else
		stop("spend")
	end
end

-- boxes: roll, buy, place, open ---------------------------------------------
local boxOn, variantOn = {}, {}
local boxShare = BOX_SHARE_DEFAULT
local buying, placing, opening, equipping = false, false, false, false

-- A unit's L1 drop at its grade and trait, and its drop now
local function unitBase(u)
	local q = {
		PlayerUnitName = u.PlayerUnitName,
		PlayerUnitVariant = u.Variant,
		PlayerUnitLevel = 1,
		PlayerUnitGrade = u.Grade,
		PlayerUnitTrait = u.Trait,
	}
	local base = PUS.GetPlayerUnitCashPerDrop(player, q)
	q.PlayerUnitLevel = u.Level or 1
	return base, PUS.GetPlayerUnitCashPerDrop(player, q)
end

-- The best backpack unit AT EQUAL LEVEL (its L1 drop, which is the ratio between two units at any level), with
-- its drop now. Ranking by the drop now kept a L36 Unbound NIKakashi (4.04M) over a fresh Unbound GRYuno (1.57M
-- at L1, 20x Kakashi at equal level) in the backpack (live, 2026-11-15).
local function bestSpare()
	local best, bb, bv, bu
	for guid, u in pairs(data().PlayerUnits or {}) do
		if not u.Equipped and not away[guid] then
			local base, now = unitBase(u)
			if not bb or base > bb then
				best, bb, bv, bu = guid, base, now, u
			end
		end
	end
	return best, bv or 0, bb or 0, bu
end

-- RemovePlayerUnitFromDropper(part) -> the guid that came off. The dropper carries no guid and the data no
-- dropper, so it is whichever placed unit turned unequipped, `want` first: another loop taking a unit off in
-- the same instant must not be read as ours.
local function unplace(d, want)
	local before = {}
	for guid, u in pairs(data().PlayerUnits or {}) do
		if u.Equipped then
			before[guid] = true
		end
	end
	R("RemovePlayerUnitFromDropper"):FireServer(d)
	local off
	waitFor(function()
		if d:GetAttribute("Type") ~= nil then
			return false
		end
		local units = data().PlayerUnits or {}
		if want and before[want] and not (units[want] and units[want].Equipped) then
			off = want
			return true
		end
		for guid in pairs(before) do
			if not (units[guid] and units[guid].Equipped) then
				off = guid
				return true
			end
		end
		return false
	end, CONFIRM)
	return off
end

-- PlacePlayerUnitOnDropper(part, guid), probed 2026-11-15: puts that exact backpack unit on that dropper
local function place(d, guid)
	R("PlacePlayerUnitOnDropper"):FireServer(d, guid)
	return waitFor(function()
		local u = (data().PlayerUnits or {})[guid]
		return d:GetAttribute("Type") == "PlayerUnit" and u and u.Equipped and true or false
	end, CONFIRM)
end

-- boxes held, best value first: { name, variant, value }
local function heldBoxes()
	local out = {}
	for name, vars in pairs((data().Inventory or {}).Boxes or {}) do
		for variant, e in pairs(vars) do
			if (e.Amount or 0) > 0 and BOX_EV[name] then
				out[#out + 1] = { name = name, variant = variant, value = boxValue(name, variant) }
			end
		end
	end
	table.sort(out, function(a, b)
		return a.value > b.value
	end)
	return out
end

-- compare ----------------------------------------------------------------------
-- Every stat a unit has is one number: its level-1 drop = the box unit's CashPerDrop x variant x grade x trait
-- cash multiplier (PlayerUnitService.GetPlayerUnitCashPerDrop). Tower damage is that drop x the trait's damage
-- multiplier and tower health 8x it x the trait's health multiplier (GetInfinityTowerBattleState, probed). A
-- level multiplies all of it by the same 1.12, so two units compared at the SAME level differ by exactly the
-- ratio of their level-1 drops, at L1, L30 or L50 alike. No skills, equipment or synergies exist to weigh.
-- What differs is the price of getting there: a level costs drop(L-1) x sqrt(grade) x 0.25 x 1.2054^(L-2), so
-- levelling a fresh unit to L50 costs ~1.7 million of its own level-1 drops (catch-up to L30 ~14 thousand), and a
-- high grade levels cheaper per unit of income (cost grows with sqrt(grade), income with grade).
local LEVEL_STEP, COST_STEP = 1.12, 1.2053571428571428
local function gradeMult(g)
	return g and GL[g] and GL[g].Multiplier or 1
end
local function catchUp(base, grade, toLevel)
	local sum = 0
	for l = 2, toLevel do
		sum += base * LEVEL_STEP ^ (l - 2) * math.sqrt(gradeMult(grade)) * 0.25 * COST_STEP ^ (l - 2)
	end
	return sum
end
do -- catchUp must agree with the game's own price for one level
	local zoro = BL.Pirate.PlayerUnits.PIZoro
	local game7 = PUS.GetLevelUpgradeCost(player, { PlayerUnitName = "PIZoro", PlayerUnitVariant = "Normal" }, 7)
	local mine7 = catchUp(zoro.CashPerDrop, nil, 7) - catchUp(zoro.CashPerDrop, nil, 6)
	assert(game7 and math.abs(game7 - mine7) <= 1, "catchUp matches GetLevelUpgradeCost")
end

local buyRule = "Pays back" -- or "Beats now"
-- Weigh a new unit of level-1 drop `base` (a box's expected one, or a real unit) against what it would push out:
-- the weakest placed unit, or with a free slot the best backpack unit (Equip Best would put that there).
-- Returns verdict, a one-line reason, and the numbers for the side-by-side.
-- `fromLevel` is the new unit's level when it is a levelled backpack unit (a box's unit lands at 1).
local function judge(base, grade, price, openSecs, fromLevel)
	local free, weakest, weakVal = slotState()
	local inc, incLevel, incName
	if free then
		local spare, spareVal = bestSpare()
		if spare then
			local u = data().PlayerUnits[spare]
			inc, incLevel, incName = spareVal, u.Level or 1, u.PlayerUnitName .. " (backpack)"
		end
	elseif weakest then
		inc, incLevel, incName = weakVal, weakest:GetAttribute("PlayerUnitLevel") or 1, weakest:GetAttribute("PlayerUnitName")
	end
	local r = { base = base, price = price }
	if not inc then
		r.verdict, r.why = "Invest in both", "a slot is empty and nothing in the backpack would fill it"
		return r.verdict, r.why, r
	end
	r.incName, r.incLevel, r.incNow = incName, incLevel, inc
	r.incBase = inc / LEVEL_STEP ^ (incLevel - 1)
	fromLevel = fromLevel or 1
	local atLevel = math.max(incLevel, fromLevel)
	r.newAtLevel = base * LEVEL_STEP ^ (atLevel - 1)
	r.newAt50 = base * LEVEL_STEP ^ (MAX_LEVEL - 1)
	r.incAt50 = r.incBase * LEVEL_STEP ^ (MAX_LEVEL - 1)
	r.catchUp = catchUp(base, grade, atLevel) - catchUp(base, grade, fromLevel)
	r.lost = inc / 4 * (openSecs or 0) -- what the slot does not earn while the box opens
	local gain = (r.newAtLevel - inc) / 4
	r.payback = gain > 0 and (price + r.catchUp + r.lost) / gain or math.huge
	if buyRule == "Beats now" then
		if base > inc * BOX_MARGIN then
			r.verdict, r.why = "Replace", ("L1 %s beats %s's %s now"):format(fmt(base), incName, fmt(inc))
		else
			r.verdict, r.why = "Keep current", ("L1 %s is not %.2fx %s's %s"):format(fmt(base), BOX_MARGIN, incName, fmt(inc))
		end
	elseif r.newAtLevel <= inc * BOX_MARGIN then
		r.verdict, r.why = "Keep current", ("at L%d it would drop %s vs %s's %s"):format(incLevel, fmt(r.newAtLevel), incName, fmt(inc))
	elseif r.payback <= MAX_PAYBACK then
		r.verdict, r.why = "Replace", ("%.1fx %s at L%d; price + catch-up + open time paid back in %ds"):format(r.newAtLevel / inc, incName, incLevel, math.floor(r.payback))
	else
		r.verdict, r.why = "Keep current", ("%.1fx %s at equal level, but it pays back in %ds (> %ds)"):format(r.newAtLevel / inc, incName, math.floor(math.min(r.payback, 1e9)), math.floor(MAX_PAYBACK))
	end
	return r.verdict, r.why, r
end
local function openSecs(name, variant)
	local full = BS.GetBoxTimeToOpen(name, variant)
	local good, cut = pcall(BS.GetBoxTimerReduction, player, name, variant)
	return full - (good and cut or 0)
end

-- InvokeServer that cannot park the loop
local function invoke(remote, secs, ...)
	local args, done, res = table.pack(...), false, nil
	task.spawn(function()
		res = table.pack(pcall(remote.InvokeServer, remote, table.unpack(args, 1, args.n)))
		done = true
	end)
	waitFor(function()
		return done
	end, secs)
	if res and res[1] then
		return true, table.unpack(res, 2, res.n)
	end
	return false
end

local function openReady()
	for _, d in ipairs(droppers()) do
		if d:GetAttribute("Type") == "Box" then
			local name, at, variant = d:GetAttribute("BoxName"), d:GetAttribute("PlacedAt"), d:GetAttribute("Variant")
			if name and BS.IsBoxReady(name, at, variant) then
				step("box", "open " .. name)
				local _, got, gotVariant = invoke(R("OpenBoxOnDropper"), OPEN_WAIT, d)
				if got then
					stats.opened += 1
					say("box", ("opened %s %s -> %s %s"):format(variant, name, tostring(gotVariant), tostring(got)))
				else
					say("box", "WARN open refused: " .. name)
				end
			end
		end
	end
end

-- put the best held box that judge() says Replace / Invest in both for on a free slot (or the weakest unit's
-- slot). A held box is already paid for, so its price counts as 0.
local function placeBest()
	for _, b in ipairs(heldBoxes()) do
		local verdict = judge(b.value, nil, 0, openSecs(b.name, b.variant))
		if verdict == "Keep current" then
			return -- best first, so nothing after this one is worth a slot either
		end
		local free, weakest = slotState()
		local target = free
		if not target and weakest then
			step("box", "remove for " .. b.name)
			R("RemovePlayerUnitFromDropper"):FireServer(weakest)
			if waitFor(function()
				return weakest:GetAttribute("Type") == nil
			end, CONFIRM) then
				target = weakest
			end
		end
		if not target then
			return
		end
		step("box", "place " .. b.name)
		R("PlaceBoxOnDropper"):FireServer(target, b.name, b.variant)
		if waitFor(function()
			return target:GetAttribute("Type") == "Box"
		end, CONFIRM) then
			stats.placed += 1
			say("box", ("placed %s %s on %s"):format(b.variant, b.name, target.Parent.Parent.Name .. "/" .. target.Name))
		else
			say("box", "WARN place refused: " .. b.name)
			return
		end
	end
end

local function rollAndBuy()
	local s = plot()
	local belt = s and s:FindFirstChild("RollStation") and s.RollStation:FindFirstChild("ConveyorPart")
	if not belt or BS.GetTotalBoxInventoryAmount(player) >= BOX_INV_CAP then
		return
	end
	-- a held box worth a slot goes on first; no point rolling for another
	local held = heldBoxes()[1]
	if held and judge(held.value, nil, 0, openSecs(held.name, held.variant)) ~= "Keep current" then
		return
	end
	local untilT = belt:GetAttribute("RollCooldownUntil") or 0
	local left = untilT + ROLL_SPARE - workspace:GetServerTimeNow()
	if left > 0 then
		task.wait(math.min(left, 1.5))
	end
	local id = belt:GetAttribute("RollId")
	step("box", "roll")
	R("NewRequestConveyorRoll"):FireServer()
	if not waitFor(function()
		return belt:GetAttribute("RollId") ~= id
	end, 2) then
		return
	end
	stats.rolls += 1
	local name, variant = belt:GetAttribute("BoxName"), belt:GetAttribute("Variant")
	if not name or not boxOn[name] or not variantOn[variant] then
		return
	end
	local value, price = boxValue(name, variant), BS.GetConveyorBoxPrice(name, variant)
	local verdict, why = judge(value, nil, price, openSecs(name, variant))
	say("cmp", ("Belt: %s %s (L1 %s/drop, %s) -> %s: %s"):format(variant, name, fmt(value), fmt(price), verdict:upper(), why), true)
	if verdict == "Keep current" then
		say("buy", ("skip %s %s: %s"):format(variant, name, why), true)
		return
	end
	withWallet(function()
		if price > cash() * boxShare / 100 then
			say("buy", ("%s %s costs %s, over %d%% of cash"):format(variant, name, fmt(price), boxShare))
			return
		end
		local n = BS.GetTotalBoxInventoryAmount(player)
		step("box", "buy " .. name)
		R("PurchaseConveyorRoll"):FireServer(name, variant, price)
		if waitFor(function()
			return BS.GetTotalBoxInventoryAmount(player) > n
		end, CONFIRM) then
			stats.bought += 1
			say("buy", ("bought %s %s for %s (%s/drop at L1)"):format(variant, name, fmt(price), fmt(value)))
		else
			say("buy", "WARN buy refused: " .. variant .. " " .. name)
		end
	end)
end

-- Equip: one placement per pass, by our own rule, never the game's EquipBestPlayerUnits, which re-sorts every slot
-- by the drop NOW and would put a levelled weak unit straight back over a fresh strong one. A free slot gets the
-- best backpack unit at equal level. Full: that unit replaces the weakest placed one (lowest drop now) when it is
-- better at equal level (its L1 drop is higher: a strict order, so two units can never swap back and forth) AND
-- judge() says the levelling it needs pays back inside Max payback. The level loop then levels it first, since
-- a low level is the cheapest payback.
local lastSwap = -math.huge
local function equipPass()
	if os.clock() - lastSwap < EQUIP_GAP then
		return
	end
	local spare, _, base, u = bestSpare()
	if not spare then
		return
	end
	local free, weakest = slotState()
	local target, off, why = free, nil, "free slot"
	if not target then
		if not weakest or base <= dropOf(weakest, 1) then
			return
		end
		local verdict, reason = judge(base, u.Grade, 0, 0, u.Level or 1)
		if verdict ~= "Replace" then
			say("equip", ("keep %s over %s L%d: %s"):format(tostring(weakest:GetAttribute("PlayerUnitName")), u.PlayerUnitName, u.Level or 1, reason), true)
			return
		end
		lastSwap = os.clock()
		why = reason
		step("box", "swap out " .. tostring(weakest:GetAttribute("PlayerUnitName")))
		off = unplace(weakest)
		if not off then
			say("equip", "WARN remove refused: " .. tostring(weakest:GetAttribute("PlayerUnitName")))
			return
		end
		target = weakest
	end
	lastSwap = os.clock()
	step("box", "place " .. u.PlayerUnitName)
	if place(target, spare) then
		say("equip", ("placed %s %s L%d (%s)"):format(tostring(u.Variant), u.PlayerUnitName, u.Level or 1, why))
	else
		say("equip", "WARN place refused: " .. u.PlayerUnitName)
		if off then
			place(target, off) -- never leave the slot empty over a refused swap
		end
	end
end

local function boxBody(alive)
	if opening then
		openReady()
	end
	if placing and alive() then
		placeBest()
	end
	if equipping and alive() then
		equipPass()
	end
	if buying and alive() then
		rollAndBuy()
	else
		task.wait(0.5)
	end
end

local function setBox()
	if buying or placing or opening or equipping then
		if not beat.box then
			loop("box", boxBody)
		end
	else
		stop("box")
	end
end

-- grade ----------------------------------------------------------------------
local GRADE_ORDER = {}
for name, g in pairs(GL) do
	if type(g) == "table" and g.Multiplier then
		GRADE_ORDER[#GRADE_ORDER + 1] = name
	end
end
table.sort(GRADE_ORDER, function(a, b)
	return GL[a].Multiplier < GL[b].Multiplier
end)
local gradeTarget = "A"
local gradePay = "Tokens only" -- "Cash only" / "Tokens, then cash"
local gradeShare = GRADE_SHARE

-- roll trips -------------------------------------------------------------------
-- PlaceVersion 15 (2026-11-15) gates both rolls twice, in the client GUI and on the server alike: the unit must be
-- OFF the plot ("This unit is placed on your plot!") and you must stand within GradeService.ROLL_RANGE (25) of the
-- station's tagged hitbox (GradingHitbox / TraitsHitbox), unless you own Bluetooth (Mad Scientist craft, or a
-- BluetoothPotion). Both refusals are silent: no notification and nothing spent. Probed: placed unit at the
-- stand refused, backpack unit 105 studs off refused, backpack unit at the stand rolled (token 56 -> 55, F -> D).
-- So a trip takes the unit off its dropper (the slot is held for it), goes to the station, rolls a batch, comes
-- back and puts it on the same dropper. Grade and Trait both drive the character, so one trip at a time.
local GS = require(RS.Shared.Services.GradeService)
local TS = require(RS.Shared.Services.TraitService)
local moving = false
local obbyDue = function()
	return false -- set in the obby section: a ticked obby is ready, so a roll session goes home and lets it run
end

-- the dropper a unit sits on: the data has no dropper and the dropper no guid, so match what both carry. A twin
-- (same name, variant, level, grade, trait) is caught by unplace() handing back the other guid.
local function dropperOf(u)
	for _, d in ipairs(droppers()) do
		if
			d:GetAttribute("Type") == "PlayerUnit"
			and d:GetAttribute("PlayerUnitName") == u.PlayerUnitName
			and d:GetAttribute("PlayerUnitVariant") == u.Variant
			and (d:GetAttribute("PlayerUnitLevel") or 1) == (u.Level or 1)
			and d:GetAttribute("PlayerUnitGrade") == u.Grade
			and d:GetAttribute("PlayerUnitTrait") == u.Trait
		then
			return d
		end
	end
	return nil
end

-- The ground just outside a stall, on the side you come from. The hitbox is an invisible 22x22x16 box around the
-- whole stall, so its centre + a hop's lift stood you on the awning (roof y 15.4, ground 3.5).
local function standSpot(st, from)
	local dir = Vector3.new(from.X - st.Position.X, 0, from.Z - st.Position.Z)
	dir = dir.Magnitude > 0.1 and dir.Unit or Vector3.new(0, 0, 1)
	local p = st.Position + dir * (math.max(st.Size.X, st.Size.Z) / 2 + STAND_OFF)
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	rp.FilterDescendantsInstances = { player.Character }
	rp.RespectCanCollide = true
	local top = st.Position.Y + st.Size.Y / 2
	local hit = workspace:Raycast(Vector3.new(p.X, top, p.Z), Vector3.new(0, -top - 50, 0), rp)
	return Vector3.new(p.X, hit and hit.Position.Y or p.Y, p.Z) -- travel() adds the 3-stud lift
end

-- spec = { slot, tag, spent() -> number that drops when a roll is paid, blocked(u) -> reason or nil, roll(guid, u) }
-- Take a placed unit off its dropper (from anywhere: 174 studs from the slot at the stall, probed). Returns the
-- guid that is now off and held for, its data and its dropper, or nil.
local function takeOff(spec, guid)
	local u = (data().PlayerUnits or {})[guid]
	local d = u and u.Equipped and dropperOf(u)
	if not d then
		say(spec.slot, "WARN no dropper for " .. tostring(u and u.PlayerUnitName))
		return nil
	end
	away[guid] = d
	step(spec.slot, "unplace " .. u.PlayerUnitName)
	local off = unplace(d, guid)
	-- The slot emptied but the data mirror had not shown our unit unequipped inside CONFIRM: it is ours, just late.
	-- Giving up here left it in the backpack with nothing holding its slot (live, 2026-11-15: TIHange, slot empty).
	if
		not off
		and d:GetAttribute("Type") == nil
		and waitFor(function()
			local x = (data().PlayerUnits or {})[guid]
			return x ~= nil and not x.Equipped
		end, 3)
	then
		off = guid
	end
	-- Two fresh units from the same box (TIHange x2: same variant, L1, no grade, no trait) are twins on the plot,
	-- so dropperOf can hand back the other one's slot. That twin IS this unit in every way a roll cares about:
	-- roll it. Before this, the trip put it back and warned, and picked the same pair every few seconds.
	local twin = off and off ~= guid and (data().PlayerUnits or {})[off]
	if twin and twin.PlayerUnitName == u.PlayerUnitName and twin.Variant == u.Variant and twin.Level == u.Level and twin.Grade == u.Grade and twin.Trait == u.Trait then
		away[guid], away[off] = nil, d
		guid, u = off, twin
	end
	if off ~= guid then
		away[guid] = nil
		if off then
			place(d, off) -- someone else's unit came off this slot; put it back
		end
		say(spec.slot, "WARN could not take " .. u.PlayerUnitName .. " off its slot")
		return nil
	end
	return guid, u, d
end

local function putBack(spec, guid, u, d)
	step(spec.slot, "place back")
	local back = place(d, guid)
	if not back then
		back = place(d, guid) -- one retry: the slot can still be settling from the removal
	end
	if not back then
		say(spec.slot, "WARN could not put " .. u.PlayerUnitName .. " back (Auto Equip will)")
	end
	away[guid] = nil
end

-- One session per station: go once, then for each unit spec.pick() hands back, take it off its dropper, roll it
-- until it reaches the target (or the roll is blocked or refused), put it back, next. Home only when nothing is
-- left, the toggle goes off or an obby is due (Auto Obby must not starve behind a long chase). The first version
-- went home every 30 rolls and between units: a unit at F needs 20-40 single cash rolls to reach A, so the
-- character shuttled to the stall and back every half minute.
local function session(spec, alive)
	local st = CollectionService:GetTagged(spec.tag)[1]
	local r = root()
	if not (st and r) then
		say(spec.slot, "WARN no " .. (r and spec.tag or "character"))
		task.wait(3)
		return
	end
	local home = r.Position
	moving = true
	local held -- { guid, u, d } of the unit off its slot right now
	local good, err = pcall(function()
		step(spec.slot, "travel")
		if not (GS.CanReachRollStation(player, spec.tag) or travel(standSpot(st, home), STAND_IN)) then
			say(spec.slot, "WARN could not reach the " .. spec.tag)
			return
		end
		task.wait(ARRIVE_SETTLE)
		while alive() and not obbyDue() do
			local pick, why = spec.pick()
			if not pick then
				say(spec.slot, why)
				return
			end
			local guid, u, d = takeOff(spec, pick)
			if not guid then
				return
			end
			held = { guid, u, d }
			local duds = 0
			while alive() and duds < ROLL_DUD and not obbyDue() do
				local cur = data().PlayerUnits[guid]
				local blocked = cur and spec.blocked(cur)
				if not cur or blocked then
					say(spec.slot, blocked or "unit gone")
					break
				end
				local before = spec.spent()
				step(spec.slot, "roll " .. cur.PlayerUnitName)
				spec.roll(guid, cur)
				duds = waitFor(function()
					return spec.spent() < before
				end, 1) and 0 or duds + 1
			end
			putBack(spec, guid, u, d)
			held = nil
			if duds >= ROLL_DUD then
				say(spec.slot, ("WARN %d rolls in a row spent nothing: the server is refusing"):format(duds))
				return
			end
		end
	end)
	-- every path puts the unit back and comes home, a thrown error included
	if held then
		putBack(spec, held[1], held[2], held[3])
	end
	step(spec.slot, "home")
	travel(home, 4)
	moving = false
	if not good then
		error(err, 0)
	end
end

local function rollGap(useToken)
	local good, cd = pcall(GS.GetRerollCooldown, player, useToken)
	return (good and tonumber(cd) or GRADE_GAP) + 0.05
end

local gradeSpec
gradeSpec = {
	slot = "grade",
	tag = GS.HITBOX_TAG or "GradingHitbox",
	spent = function()
		local d = data()
		return (d.Tokens and d.Tokens.Grade or 0) + (gradeSpec.cash and cash() or 0)
	end,
	blocked = function(u)
		if gradeMult(u.Grade) >= gradeMult(gradeTarget) then
			return ("%s reached %s"):format(u.PlayerUnitName, tostring(u.Grade))
		end
		local tokens = data().Tokens and data().Tokens.Grade or 0
		gradeSpec.cash = not (gradePay ~= "Cash only" and tokens > 0)
		if not gradeSpec.cash then
			return nil
		elseif gradePay == "Tokens only" then
			return "out of grade tokens"
		end
		local cost = PUS.GetGradeRerollCost(player, {
			PlayerUnitName = u.PlayerUnitName,
			PlayerUnitVariant = u.Variant,
			PlayerUnitLevel = u.Level,
			PlayerUnitTrait = u.Trait,
		})
		if cost > cash() * gradeShare / 100 then
			return ("a cash roll costs %s, over %d%% of cash"):format(fmt(cost), gradeShare)
		end
		return nil
	end,
	roll = function(guid, u)
		local before, useToken = u.Grade, not gradeSpec.cash
		if useToken then
			R("NewRerollPlayerUnitGrade"):FireServer(guid, true, before)
		else
			withWallet(function()
				R("NewRerollPlayerUnitGrade"):FireServer(guid, false, before)
				task.wait(0.3) -- long enough for the charge to land in the cash mirror; the cooldown waits outside the lock
			end)
		end
		task.wait(rollGap(useToken))
		local now = (data().PlayerUnits or {})[guid]
		stats.graded += 1
		say("grade", ("%s %s: %s -> %s (%s)"):format(tostring(u.Variant), u.PlayerUnitName, tostring(before or "F"), tostring(now and now.Grade or "F"), useToken and "token" or "cash"))
	end,
}

-- the placed unit to roll next (best level-1 drop without its grade), or nil + why not
gradeSpec.pick = function()
	local target = gradeMult(gradeTarget)
	local pick, pv, pu
	for guid, u in pairs(data().PlayerUnits or {}) do
		if u.Equipped and gradeMult(u.Grade) < target then
			local v = PUS.GetPlayerUnitCashPerDrop(player, {
				PlayerUnitName = u.PlayerUnitName,
				PlayerUnitVariant = u.Variant,
				PlayerUnitLevel = u.Level or 1,
				PlayerUnitTrait = u.Trait,
			})
			if not pv or v > pv then
				pick, pv, pu = guid, v, u
			end
		end
	end
	if not pick then
		return nil, "every placed unit is at " .. gradeTarget .. " or better"
	end
	local why = gradeSpec.blocked(pu)
	if why then
		return nil, ("%s is %s; %s"):format(pu.PlayerUnitName, tostring(pu.Grade or "F"), why)
	end
	return pick
end

-- checked before leaving as well as at the stall, so nothing to roll never costs a walk
local function rollBody(spec)
	return function(alive)
		if moving or obbyDue() then
			task.wait(1)
			return
		end
		local pick, why = spec.pick()
		if not pick then
			say(spec.slot, why)
			task.wait(5)
			return
		end
		session(spec, alive)
	end
end
local gradeBody = rollBody(gradeSpec)

-- trait ----------------------------------------------------------------------
-- RerollPlayerUnitTrait(guid, currentTrait), one Trait token a roll (probed: token 5 -> 4, TraitPity +1). Like a
-- grade, a roll replaces the trait, so the best placed unit is rolled only until its cash multiplier reaches
-- the target. Trait tokens come from the Infinity Tower (5 from one 214-floor run). Same v15 gates as a grade
-- roll, at the Traits station: a trip (above).
local TL = require(RS.Shared.Core.Storage.Game.TraitsLibrary)
local function traitCash(t)
	return t and TL[t] and TL[t].CashMultiplier or 1
end
local TRAIT_ORDER = {}
for name, t in pairs(TL) do
	if type(t) == "table" and (t.CashMultiplier or 1) > 1 then
		TRAIT_ORDER[#TRAIT_ORDER + 1] = name
	end
end
table.sort(TRAIT_ORDER, function(a, b)
	return traitCash(a) < traitCash(b) or (traitCash(a) == traitCash(b) and a < b)
end)
local traitTarget = "FortuneIII"

local traitSpec = {
	slot = "trait",
	tag = TS.HITBOX_TAG or "TraitsHitbox",
	spent = function()
		return data().Tokens and data().Tokens.Trait or 0
	end,
	blocked = function(u)
		if traitCash(u.Trait) >= traitCash(traitTarget) then
			return ("%s reached %s"):format(u.PlayerUnitName, tostring(u.Trait))
		elseif (data().Tokens and data().Tokens.Trait or 0) < 1 then
			return "out of trait tokens (the tower drops them)"
		end
		return nil
	end,
	roll = function(guid, u)
		local before = u.Trait
		R("RerollPlayerUnitTrait"):FireServer(guid, before)
		local good, cd = pcall(TS.GetRerollCooldown, player)
		task.wait((good and tonumber(cd) or GRADE_GAP) + 0.05)
		local now = (data().PlayerUnits or {})[guid]
		say("trait", ("%s %s: %s -> %s"):format(tostring(u.Variant), u.PlayerUnitName, tostring(before or "none"), tostring(now and now.Trait or "none")))
	end,
}

traitSpec.pick = function()
	local d = data()
	local target = traitCash(traitTarget)
	local pick, pv
	for guid, u in pairs(d.PlayerUnits or {}) do
		if u.Equipped and traitCash(u.Trait) < target then
			local v = PUS.GetPlayerUnitCashPerDrop(player, {
				PlayerUnitName = u.PlayerUnitName,
				PlayerUnitVariant = u.Variant,
				PlayerUnitLevel = u.Level or 1,
				PlayerUnitGrade = u.Grade,
			})
			if not pv or v > pv then
				pick, pv = guid, v
			end
		end
	end
	if not pick then
		return nil, ("every placed unit has %s or better"):format(traitTarget)
	elseif (d.Tokens and d.Tokens.Trait or 0) < 1 then
		return nil, "no trait tokens (the tower drops them)"
	end
	return pick
end
local traitBody = rollBody(traitSpec)

-- infinity tower ---------------------------------------------------------------
-- StartInfinityTowerBattle(tower, { up to 4 guids }) (InvokeServer) and SetInfinityTowerAutoBattle(tower, true):
-- the server's Auto restarts a run the moment one ends (seen: ended at floor 214, back at floor 13 seconds later),
-- so this only starts it, keeps Auto on, and swaps in a better team or the next tower between runs. Units in
-- the tower keep producing on their droppers (13 equipped before and during). Each floor rolls a reward (3%
-- Trait token, 6% cash, 0.6% Grade token, potions; InfinityTowerFloorsLibrary) and enemies pay
-- BaseEnemyCash x 1.056^floor. The next tower needs floor 250 in the previous one: StartInfinityTowerBattle
-- on a locked tower returns nil (probed, Pirate Island at a best of 214).
local TF = require(RS.Shared.Core.Storage.Game.InfinityTowerFloorsLibrary)
local ITS = require(RS.Shared.Services.InfinityTowerService)
local TOWER_EVERY = 10
local TOWER_SWAP_FLOOR = 3 -- a team or tower swap only happens while a run is below this floor (nothing to lose)
local towerAuto = nil -- the tower we switched Auto on for, so teardown can switch it off again

local function bestTower()
	local best
	for name, t in pairs(TF) do
		if type(t) == "table" and t.LayoutOrder and not ITS.GetPlayBlockReason(player, name) then
			if not best or t.LayoutOrder > TF[best].LayoutOrder then
				best = name
			end
		end
	end
	return best
end

local function bestTeam()
	local list = {}
	for guid in pairs(data().PlayerUnits or {}) do
		list[#list + 1] = { guid = guid, dmg = PUS.GetDamageBasis(player, guid) * PUS.GetHealthBasis(player, guid) }
	end
	table.sort(list, function(a, b)
		return a.dmg > b.dmg
	end)
	local team, set = {}, {}
	for i = 1, math.min(4, #list) do
		team[i], set[list[i].guid] = list[i].guid, true
	end
	return team, set
end

local function towerBody(alive)
	local tower = bestTower()
	local okState, st = invoke(R("GetInfinityTowerBattleState"), 8)
	if okState and type(st) == "table" and st.TowerName then
		local team, set = bestTeam()
		local same = true
		for _, u in ipairs(st.Units or {}) do
			same = same and set[u.Guid] == true
		end
		same = same and #(st.Units or {}) == #team
		if (st.Floor or 0) <= TOWER_SWAP_FLOOR and (st.TowerName ~= tower or not same) then
			step("tower", "exit to swap")
			R("ExitInfinityTowerBattle"):FireServer(st.TowerName)
			say("tower", st.TowerName ~= tower and ("moving up to %s"):format(tower) or "swapping in a stronger team")
			task.wait(2)
			return
		end
		if st.AutoBattle ~= true then
			R("SetInfinityTowerAutoBattle"):FireServer(st.TowerName, true)
			towerAuto = st.TowerName
		end
		local hi = ITS.GetHighestFloor(player, st.TowerName)
		say("tower", ("%s floor %d (best %d)"):format(TF[st.TowerName] and TF[st.TowerName].DisplayName or st.TowerName, st.Floor or 0, hi), true)
	elseif tower then
		local team = bestTeam()
		if #team == 0 then
			say("tower", "no units")
		else
			step("tower", "start " .. tower)
			local good, res = invoke(R("StartInfinityTowerBattle"), 8, tower, team)
			if good and res then
				R("SetInfinityTowerAutoBattle"):FireServer(tower, true)
				towerAuto = tower
				say("tower", ("started %s with %d units, Auto on"):format(tower, #team))
			else
				say("tower", "WARN start refused: " .. tower)
			end
		end
	end
	local t0 = os.clock()
	while alive() and os.clock() - t0 < TOWER_EVERY do
		task.wait(0.5)
	end
end

local function stopTower()
	stop("tower")
	if towerAuto then
		pcall(function()
			R("SetInfinityTowerAutoBattle"):FireServer(towerAuto, false) -- give the player's own setting back; the run ends by itself
		end)
		towerAuto = nil
	end
end

-- obby -----------------------------------------------------------------------
-- Each obby's finish is a part in Workspace.Systems.Obby.VictoryParts (EasyObby / MediumObby / HardObby), up at
-- y ~370-406 and ~400 studs from the plot. The game's own ObbyBonusPart client fires ClaimObbyBonus(part) the moment
-- you are inside a small circle around it (radius 2.5) and the cooldown is up; the server wants you there (fired
-- from the plot: nothing). One PivotTo straight onto the finish holds from anywhere (420 studs, plot -> Hard,
-- claimed 0.2s after landing); the obby start <-> plot jump is the game's own Obby / Home button. After a claim
-- the obby's lava can pull you to its start a moment after you have jumped home, so the jump home is watched
-- and repeated. Rewards: Easy 2 Grade tokens / 5 min, Medium 5 + Luck potion buff / 10 min, Hard 5 + Grade
-- Speed buff + 1 BluetoothPotion / 15 min (ObbyBonusLibrary). It drives the character, so it shares `moving`
-- with the grade / trait trips.
local OBS = require(RS.Shared.Services.ObbyBonusService)
local OBBY_NAMES = { "EasyObby", "MediumObby", "HardObby" }
local OBBY_LABEL = { EasyObby = "Easy", MediumObby = "Medium", HardObby = "Hard" }
local obbyOn = { EasyObby = true, MediumObby = true, HardObby = true }
local obbySeen, obbyBench = {}, {}

-- the finish, or where it was last seen if streaming dropped it
local function finishOf(name)
	local s = workspace:FindFirstChild("Systems")
	local f = s and s:FindFirstChild("Obby") and s.Obby:FindFirstChild("VictoryParts")
	local p = f and f:FindFirstChild(name)
	if p then
		obbySeen[name] = p.CFrame
	end
	return p, obbySeen[name]
end

local function lastClaim(name)
	local b = data().ObbyBonuses
	return b and b[name] or 0
end

obbyDue = function()
	if not beat.obby then
		return false -- Auto Obby is off
	end
	for _, name in ipairs(OBBY_NAMES) do
		if obbyOn[name] and OBS.GetBonusCooldownTimeLeft(player, name) <= 0 and not (obbyBench[name] and obbyBench[name] > os.clock()) then
			return true
		end
	end
	return false
end

local function obbyRun(name)
	local r = root()
	local _, cf = finishOf(name)
	if not (r and cf) then
		say("obby", "WARN no " .. (r and OBBY_LABEL[name] .. " finish" or "character"))
		obbyBench[name] = os.clock() + 30
		return
	end
	local home, before = r.CFrame, lastClaim(name)
	moving = true
	local good, err = pcall(function()
		step("obby", "to " .. name)
		player.Character:PivotTo(cf * CFrame.new(0, 3, 0))
		r.AssemblyLinearVelocity = Vector3.zero
		if not waitFor(function()
			return lastClaim(name) ~= before
		end, OBBY_CLAIM_WAIT) then
			local part = finishOf(name)
			if part then
				R("ClaimObbyBonus"):FireServer(part)
			end
			waitFor(function()
				return lastClaim(name) ~= before
			end, 2)
		end
	end)
	-- every path jumps home, a thrown error included
	step("obby", "home")
	for _ = 1, 3 do
		local r2 = root()
		if not r2 then
			break
		end
		player.Character:PivotTo(home)
		r2.AssemblyLinearVelocity = Vector3.zero
		if waitFor(function()
			local r3 = root()
			return r3 ~= nil and (r3.Position - home.Position).Magnitude > 8
		end, OBBY_HOME_WATCH) then
			log("pulled back to the obby after jumping home; jumping again")
		else
			break
		end
	end
	moving = false
	if not good then
		error(err, 0)
	end
	if lastClaim(name) ~= before then
		stats.obby += 1
		say("obby", ("claimed %s obby (%d this run)"):format(OBBY_LABEL[name], stats.obby))
	else
		say("obby", "WARN " .. OBBY_LABEL[name] .. " obby not claimed; trying again in 60s")
		obbyBench[name] = os.clock() + 60
	end
end

local function obbyBody(alive)
	local waits = {}
	for _, name in ipairs(OBBY_NAMES) do
		if obbyOn[name] and alive() then
			local left = OBS.GetBonusCooldownTimeLeft(player, name)
			if left <= 0 and not moving and not (obbyBench[name] and obbyBench[name] > os.clock()) then
				obbyRun(name)
				task.wait(0.5)
			else
				waits[#waits + 1] = ("%s %s"):format(OBBY_LABEL[name], left > 0 and ("%d:%02d"):format(left // 60, math.floor(left % 60)) or "ready")
			end
		end
	end
	say("obby", #waits > 0 and table.concat(waits, ", ") or "nothing ticked", true)
	local t0 = os.clock()
	while alive() and os.clock() - t0 < OBBY_POLL do
		task.wait(0.5)
	end
end

-- rewards --------------------------------------------------------------------
local claimedOffline = false
local function claimBody(alive)
	step("claim", "index")
	R("ClaimAllIndexRewards"):FireServer()
	for _, r in ipairs(PRL.Rewards or {}) do
		local good, st = pcall(PRS.GetRewardState, player, r.Index)
		if good and st == "Claimable" then
			step("claim", "playtime " .. r.Index)
			R("ClaimPlaytimeReward"):FireServer(r.Index)
			say("claim", "playtime reward " .. r.Index)
			task.wait(0.5)
		end
	end
	R("ClaimDailyReward"):FireServer()
	if not claimedOffline then
		claimedOffline = true
		R("ClaimOfflineEarnings"):FireServer()
	end
	local t0 = os.clock()
	while alive() and os.clock() - t0 < CLAIM_EVERY do
		task.wait(0.5)
	end
end

-- anti-afk -------------------------------------------------------------------
local NUDGE_KEY = Enum.KeyCode.F15
local afkConns = {}
local lastInput = os.clock()
local function setAfk(on)
	for _, c in ipairs(afkConns) do
		pcall(c.Disconnect, c)
	end
	table.clear(afkConns)
	stop("afk")
	if not on then
		return
	end
	table.insert(afkConns, game:GetService("UserInputService").InputBegan:Connect(function(input)
		if input.KeyCode ~= NUDGE_KEY then
			lastInput = os.clock()
		end
	end))
	loop("afk", function(alive)
		local t0 = os.clock()
		while alive() and os.clock() - t0 < AFK_BEAT do
			task.wait(1)
		end
		if alive() and os.clock() - lastInput >= AFK_BEAT then
			pcall(function()
				local vim = game:GetService("VirtualInputManager")
				vim:SendKeyEvent(true, NUDGE_KEY, false, game)
				vim:SendKeyEvent(false, NUDGE_KEY, false, game)
			end)
		end
	end)
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Anime Farm", statusBar = true })
if not Window then
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "swords")
local Crates = Tab:AddLeftGroupbox("Crates", "package")
local Units = Tab:AddLeftGroupbox("Units", "users")
local Boxes = Tab:AddRightGroupbox("Boxes", "box")
local Upgrades = Tab:AddRightGroupbox("Upgrades", "trending-up")
local Misc = Tab:AddLeftGroupbox("Rewards", "gift")

Crates:AddToggle("Sell", {
	Text = "自动出售箱子",
	Tooltip = "每隔几秒从任意位置把整个收集器作为一个箱子拿起并出售",
	Default = false,
	Callback = function(on)
		if on then
			loop("sell", sellBody)
		else
			stop("sell")
		end
	end,
})

Units:AddToggle("Level", {
	Text = "自动升级",
	Tooltip = "升级已放置单位，回本最快优先（与自动升级一起排名），最高 50 级",
	Default = false,
	Callback = function(on)
		spendLevels = on
		setSpend()
	end,
})
Units:AddToggle("Equip", {
	Text = "自动装备最佳",
	Tooltip = "用最佳背包单位填满空槽，并在升级回本不超过最大回本时，把最弱已放置单位换成同等级更强的背包单位。自己放置单位：游戏的装备最佳按当前收益排名，会把升级过的弱单位放回去",
	Default = false,
	Callback = function(on)
		equipping = on
		setBox()
	end,
})
Units:AddToggle("Grade", {
	Text = "自动评级",
	Tooltip = "重抽最佳已放置单位的评级直到达到目标，然后下一个。游戏只能在评级台把单位从地块拿下来重抽：此功能会拿下、走过去、最多重抽 30 次、走回来并放回。会移动你的角色",
	Default = false,
	Callback = function(on)
		if on then
			loop("grade", gradeBody)
		else
			stop("grade")
		end
	end,
})
Units:AddDropdown("GradeTarget", {
	Text = "评级目标",
	Tooltip = "达到此等级或更好时停止抽取。A 2x、S 3x、SS 6.5x、X 8x、EX 10x、UR 14x",
	Values = GRADE_ORDER,
	Default = gradeTarget,
	Callback = function(v)
		gradeTarget = v
	end,
})
Units:AddDropdown("GradePay", {
	Text = "评级支付方式",
	Tooltip = "代币抽取取 2 次最佳且不花其他；现金抽取约为单位 1 级掉落的 10 倍，按等级缩放（21 级 993K），受下方百分比限制",
	Values = { "Tokens only", "Cash only", "Tokens, then cash" },
	Default = gradePay,
	Callback = function(v)
		gradePay = v
	end,
})
Units:AddInput("GradeShare", {
	Text = "每次现金评级最多花现金的百分比",
	Default = tostring(GRADE_SHARE),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		gradeShare = math.clamp(tonumber(text) or GRADE_SHARE, 1, 100)
	end,
})

local boxNames = {}
for name in pairs(BOX_EV) do
	boxNames[#boxNames + 1] = name
end
table.sort(boxNames, function(a, b)
	return BL[a].BoxPrice < BL[b].BoxPrice
end)
local boxLabels, boxByLabel = {}, {}
for _, name in ipairs(boxNames) do
	local label = ("%s (%s)"):format(BL[name].DisplayName or name, fmt(BL[name].BoxPrice))
	boxLabels[#boxLabels + 1] = label
	boxByLabel[label] = name
	boxOn[name] = true -- Default does not fire the callback
end
local variantNames = {}
for name, v in pairs(require(RS.Shared.Core.Storage.Game.VariantsLibrary)) do
	if type(v) == "table" and (v.Chance or 0) > 0 then
		variantNames[#variantNames + 1] = name
		variantOn[name] = true
	end
end
table.sort(variantNames, function(a, b)
	return VS.GetMultiplier(a) < VS.GetMultiplier(b)
end)

Boxes:AddToggle("Buy", {
	Text = "自动抽取并购买箱子",
	Tooltip = "重抽传送带（免费，约 1 秒）直到出现已勾选且期望掉落强于你最弱已放置单位的箱子，然后购买",
	Default = false,
	Callback = function(on)
		buying = on
		setBox()
	end,
})
Boxes:AddToggle("Place", {
	Text = "自动放置箱子",
	Tooltip = "把强于你最弱单位的持有箱子放到空槽，没有空槽时把最弱单位移回背包",
	Default = false,
	Callback = function(on)
		placing = on
		setBox()
	end,
})
Boxes:AddToggle("Open", {
	Text = "自动开箱",
	Tooltip = "计时结束时立即打开每个已放置箱子",
	Default = false,
	Callback = function(on)
		opening = on
		setBox()
	end,
})
Boxes:AddDropdown("BoxList", {
	Text = "要购买的箱子",
	Values = boxLabels,
	Default = boxLabels,
	Multi = true,
	Callback = function(picked)
		table.clear(boxOn)
		for label in pairs(ticked(picked)) do
			if boxByLabel[label] then
				boxOn[boxByLabel[label]] = true
			end
		end
	end,
})
Boxes:AddDropdown("Variants", {
	Text = "要购买的变体",
	Tooltip = "变体同时乘以价格和单位收益（金色 1.5x……邪恶 75x）以及开启时间",
	Values = variantNames,
	Default = variantNames,
	Multi = true,
	Callback = function(picked)
		table.clear(variantOn)
		for name in pairs(ticked(picked)) do
			variantOn[name] = true
		end
	end,
})
Boxes:AddInput("BoxShare", {
	Text = "每个箱子最多花现金的百分比",
	Default = tostring(BOX_SHARE_DEFAULT),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		boxShare = math.clamp(tonumber(text) or BOX_SHARE_DEFAULT, 1, 100)
	end,
})

Upgrades:AddToggle("Upgrades", {
	Text = "自动升级",
	Tooltip = "购买已勾选升级，按回本排名并与升级一起计算。永不购买行走速度",
	Default = false,
	Callback = function(on)
		spendUpgrades = on
		setSpend()
	end,
})
local upLabels, upByLabel = {}, {}
for _, row in ipairs(UPGRADE_LABELS) do
	upLabels[#upLabels + 1] = row[2]
	upByLabel[row[2]] = row[1]
end
Upgrades:AddDropdown("UpgradeList", {
	Text = "要购买的升级",
	Values = upLabels,
	Default = upLabels,
	Multi = true,
	Callback = function(picked)
		table.clear(upgradeOn)
		for label in pairs(ticked(picked)) do
			if upByLabel[label] then
				upgradeOn[upByLabel[label]] = true
			end
		end
	end,
})
Upgrades:AddInput("MaxPayback", {
	Text = "最大回本时间（秒）",
	Tooltip = "回本时间超过此值的升级会等待。调高会花得更多",
	Default = tostring(MAX_PAYBACK),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		MAX_PAYBACK = math.max(tonumber(text) or MAX_PAYBACK, 10)
	end,
})

Units:AddToggle("Trait", {
	Text = "自动特性（代币）",
	Tooltip = "用特性代币重抽最佳已放置单位的特性直到现金倍率达到目标，然后下一个。与自动评级同样的行程，去特性台。会移动你的角色",
	Default = false,
	Callback = function(on)
		if on then
			loop("trait", traitBody)
		else
			stop("trait")
		end
	end,
})
Units:AddDropdown("TraitTarget", {
	Text = "特性目标",
	Tooltip = "幸运 I 1.1x、II 1.3x、III / 刺客 1.5x、凤凰 1.75x、迈达斯 / 天使 2x、君主 3x 现金",
	Values = TRAIT_ORDER,
	Default = traitTarget,
	Callback = function(v)
		traitTarget = v
	end,
})

local Tower = Tab:AddRightGroupbox("Infinity Tower", "castle")
Tower:AddToggle("Tower", {
	Text = "自动无限塔",
	Tooltip = "用你最强的 4 个单位开始最高已解锁塔，并保持游戏自带自动开启，因此运行会自行重启。单位会在掉落器上持续生产。只在运行开始时替换队伍或塔",
	Default = false,
	Callback = function(on)
		if on then
			loop("tower", towerBody)
		else
			stopTower()
		end
	end,
})

-- the side-by-side: every unit at its level, at L1 and at L50, tower stats, and what the rest of L50 costs
local function printComparison()
	local rows = {}
	for guid, u in pairs(data().PlayerUnits or {}) do
		local lvl = u.Level or 1
		local now = PUS.GetCashPerDrop(player, guid)
		local base = now / LEVEL_STEP ^ (lvl - 1)
		rows[#rows + 1] = {
			name = ("%s %s %s/%s"):format(u.Variant or "Normal", u.PlayerUnitName, u.Grade or "F", u.Trait or "-"),
			lvl = lvl,
			now = now,
			base = base,
			at50 = base * LEVEL_STEP ^ (MAX_LEVEL - 1),
			dmg = PUS.GetDamageBasis(player, guid),
			hp = PUS.GetHealthBasis(player, guid) * 8,
			rest = catchUp(base, u.Grade, MAX_LEVEL) - catchUp(base, u.Grade, lvl),
			placed = u.Equipped,
		}
	end
	table.sort(rows, function(a, b)
		return a.base > b.base
	end)
	log(("%-38s %3s %9s %9s %9s %9s %9s %9s  %s"):format("unit (variant name grade/trait)", "L", "now/drop", "L1 base", "at L50", "tower dmg", "tower hp", "to L50", "where"))
	for _, r in ipairs(rows) do
		log(("%-38s %3d %9s %9s %9s %9s %9s %9s  %s"):format(r.name:sub(1, 38), r.lvl, fmt(r.now), fmt(r.base), fmt(r.at50), fmt(r.dmg), fmt(r.hp), fmt(r.rest), r.placed and "placed" or "backpack"))
	end
	local s = plot()
	local belt = s and s:FindFirstChild("RollStation") and s.RollStation:FindFirstChild("ConveyorPart")
	local name, variant = belt and belt:GetAttribute("BoxName"), belt and belt:GetAttribute("Variant")
	local lines = {}
	local function verdictLine(label, value, price, secs)
		local v, why, r = judge(value, nil, price, secs)
		local line = ("%s: L1 %s/drop -> %s. %s"):format(label, fmt(value), v:upper(), why)
		if r.incName then
			line ..= ("  [vs %s L%d: now %s vs %s at equal level; L50 %s vs %s; catch-up %s, open-time loss %s]"):format(r.incName, r.incLevel, fmt(r.incNow), fmt(r.newAtLevel), fmt(r.incAt50), fmt(r.newAt50), fmt(r.catchUp), fmt(r.lost))
		end
		log(line)
		lines[#lines + 1] = ("%s -> %s"):format(label, v:upper())
	end
	if name then
		verdictLine(("belt %s %s (%s)"):format(variant, name, fmt(BS.GetConveyorBoxPrice(name, variant))), boxValue(name, variant), BS.GetConveyorBoxPrice(name, variant), openSecs(name, variant))
	end
	for _, b in ipairs(heldBoxes()) do
		verdictLine(("held %s %s"):format(b.variant, b.name), b.value, 0, openSecs(b.name, b.variant))
	end
	say("cmp", #lines > 0 and table.concat(lines, " | ") or "nothing on the belt or in the inventory to compare", true)
end

local Compare = Tab:AddLeftGroupbox("Compare", "scale")
local cmpLabel = Compare:AddLabel("Roll the belt or press the button below", true)
Compare:AddDropdown("BuyRule", {
	Text = "购买 / 放置规则",
	Tooltip = "回本：在最弱单位的等级比较两个单位（游戏每级对每个单位同样乘 1.12），只有当箱子价格 + 新单位升级费 + 开启期间该槽位损失的收入能在最大回本内赚回时才买。现在更强：1 级新单位就必须比最弱已放置单位收益高",
	Values = { "Pays back", "Beats now" },
	Default = buyRule,
	Callback = function(v)
		buyRule = v
	end,
})
Compare:AddButton({
	Text = "并排打印（F9）",
	Func = function()
		pcall(printComparison)
	end,
})
getgenv().animeFarmCompare = printComparison

Misc:AddToggle("Claim", {
	Text = "自动领取奖励",
	Tooltip = "图鉴奖励、时长奖励解锁即领、每日登录、离线收益",
	Default = false,
	Callback = function(on)
		if on then
			loop("claim", claimBody)
		else
			stop("claim")
		end
	end,
})
Misc:AddToggle("Obby", {
	Text = "自动跑障碍赛",
	Tooltip = "每个已勾选障碍的冷却结束时跳到终点，让游戏领取，然后跳回原位置。简单 2 评级代币/5 分钟，中等 5 + 幸运增益/10 分钟，困难 5 + 评级速度增益 + 1 蓝牙药水/15 分钟。会移动角色约 1 秒",
	Default = false,
	Callback = function(on)
		if on then
			loop("obby", obbyBody)
		else
			stop("obby")
		end
	end,
})
Misc:AddDropdown("ObbyList", {
	Text = "障碍赛",
	Values = { "Easy", "Medium", "Hard" },
	Default = { "Easy", "Medium", "Hard" },
	Multi = true,
	Callback = function(picked)
		local set = ticked(picked)
		for _, name in ipairs(OBBY_NAMES) do
			obbyOn[name] = set[OBBY_LABEL[name]] == true
		end
	end,
})
Misc:AddToggle("AntiAfk", {
	Text = "防挂机",
	Tooltip = "15 分钟无输入后游戏会把玩家重新加入私人服务器。此功能在你离开时每分钟发送 F15 键",
	Default = true,
	Callback = setAfk,
})
setAfk(true) -- Default = true does not fire the callback

local conns = {}
local note = {}
local nextStrip = 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	for k, v in pairs(pending) do
		note[k], pending[k] = v, nil
		if k == "cmp" then
			pcall(cmpLabel.SetText, cmpLabel, v)
		end
	end
	local now = os.clock()
	if now < nextStrip then
		return
	end
	nextStrip = now + 0.5
	local _, _, _, opening_, units = slotState()
	pcall(Window.SetStatus, Window, {
		{ "Cash", fmt(cash()) },
		{ "Per sec", fmt(PUS.GetCashPerSecond(player)) },
		{ "Slots", ("%d units, %d boxes"):format(units, opening_) },
		{ "Sold", ("%d crates (%s balls)"):format(stats.sold, fmt(stats.soldBalls)) },
		{ "Levels", stats.levels .. " +" .. stats.upgrades .. " upg" },
		{ "Boxes", ("%d rolls, %d bought, %d opened"):format(stats.rolls, stats.bought, stats.opened) },
		{ "Spend", note.spend or "off" },
		{ "Box", note.buy or note.box or "off" },
		{ "Grade", note.grade or "off" },
		{ "Trait", note.trait or "off" },
		{ "Tower", note.tower or "off" },
		{ "Obby", note.obby or "off" },
	})
end))

-- watchdog: a loop whose breadcrumb stops moving is named with where it stopped
loop("watch", function()
	task.wait(15)
	for name, b in pairs(beat) do
		if name ~= "watch" and os.clock() - b.at > WATCHDOG then
			warn(("[animefarm] stuck: %s at '%s' for %ds"):format(name, b.step, math.floor(os.clock() - b.at)))
			b.at = os.clock()
		end
	end
end)

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

Window:AddSettingsTab("AnimeFarm", {})

-- close ----------------------------------------------------------------------
local function stopAll()
	for name in pairs(gen) do
		stop(name)
	end
	spendLevels, spendUpgrades, buying, placing, opening, equipping = false, false, false, false, false, false
	stopTower()
	setAfk(false)
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().animeFarmStop = nil
	getgenv().animeFarmCompare = nil
end)

getgenv().animeFarmStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().animeFarmStop = nil
end
