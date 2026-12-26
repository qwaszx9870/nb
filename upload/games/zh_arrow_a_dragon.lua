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

--[[ Arrow a Dragon -- catch, train, sell, upgrade and claim on their own (103805722276790)

     CATCH    : flies up, shoots the best-earning birds in range, solves the ring, lands when the bag is full
     TRAIN    : sits at your burner for heat and presses the boost in its window
     PLACE    : equip best after every landing; SELL walks the leftovers of the ticked rarities to your stall
     UPGRADE  : burner and aviary, the cheaper of the two ticked ones first. Cash only.
     GROW     : starts the next growth stage of every bird in your aviary
     CLAIMS   : quests, missions, stars, achievements, daily, playtime gifts, index, offline cash
     CRATES   : opens crates with keys, equips the arrow with the widest catch zone
     POTIONS  : drinks one whenever that kind is not already running

     Moves you only to sell: one hop to your own stall (~45 studs). The balloon is flown the way the
     game flies it; everything else is a remote that works from anywhere.

     How it works (probed through zbridge, 2026-12-21, v884). All under ReplicatedStorage.HSD:
       Balloons["Balloon_"..UserId]   attributes: State Parked/Boarding/Flying/Landing, Training, TrainRate,
                                      BoostAt/BoostUntil (server time), Burner, BurnerSub, PadCF, Nest
       Balloon:FireServer("fly"|"land"|"boost"|"aviary") or ("upgrade","shop")
       altitude is the client's: the table behind Client.Balloon.debug whose .cfg is yours, field .target
       Fire:FireServer(birdId, from, dir, serverTime, false, "pc")   range 170, 0.75s apart
       Catch (event)  Start / State / Caught / Escaped / Lost / Reject / BagFull / Chance
       Click:FireServer(hitTime, seq)  judged on ARRIVAL, so wait until hitTime; ring maths in HSD.CatchRules
       Hold:FireServer("equipbest") / ("grow", slot)
       Sell:InvokeServer("list") / ("sell", kind, size, mutation, kg)   within 26 studs of the stall
       Chair:Sit(humanoid) from 50 studs. Boost = rate 2-3 for 6s, window every ~8s: 95 heat/s against 53
       Profile "claimAll" "daily" "gifts" "gift" "use"; Quest "claim" "dclaim" "wclaim" "dbonus" "wstar";
       Rewards "index" "code"; Harpoons "open" "equip"
     PROBED AND DEAD: a Click sent early with a future time (two hearts lost), boost outside its window,
       selling from the raft (44 studs: "far").
     Flies and shoots only in zones your heat has unlocked. Zones 1 to 3 were tested live, 4 and up were not.
     Hops of 20/45/70 studs and glides of 30/100 held; no ceiling found.
     Profile calls under ~2s apart answer "Slow down!".
     NOT WIRED: feeding birds (Hold "feedmany"), placing one by one (equip best covers it), Robux (reclaim, second chance, skip timer, passes), group chest, lucky eggs, fusion.

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().arrowDragonStop() ]]

-- config ---------------------------------------------------------------------
local RANGE = 155 -- studs to a bird; the server allows 170, birds move while the shot travels
local FIRE_GAP = 0.8 -- seconds between shots; the server's cooldown is 0.75
local CLICK_GAP = 0.11 -- least seconds between two ring clicks; raise if clicks are ignored
local EDGE = 6 -- degrees inside the arc's leading edge to click at; raise if rings are missed early
local SKIP_BIRD = 20 -- seconds to leave a bird alone after the server refused it
local NO_BIRDS = 12 -- land with what is in the bag after this long without a bird in range
local FLIGHT_MAX = 180 -- and after this long in the air whatever happens
local HOP = 70 -- longest single teleport (what held live)
local HOP_SETTLE = 0.3 -- after a hop, for the server to see you; raise if selling says "far"
local PASS_GAP = 3 -- seconds between upgrade / grow / crate passes
local CLAIM_GAP = 30 -- seconds between claim passes
local REFUSED_WAIT = 60 -- leave a refused purchase or claim alone for this long
local PROFILE_GAP = 2 -- seconds between Profile calls; raise if the log says "Slow down!"
local CALL_TIMEOUT = 6-- a remote that has not answered by now counts as refused
local CODES = { "RELEASE", "ARROW", "DRAGON", "BIRDS", "HARPOON", "BLACKHOLE", "XMAS", "200K", "750K" }

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().arrowDragonStop then
	getgenv().arrowDragonStop() -- re-running must not stack a second panel/loop
end

-- world ----------------------------------------------------------------------
local HSD = game:GetService("ReplicatedStorage"):WaitForChild("HSD", 10)
local R = HSD and HSD:WaitForChild("Remotes", 10)
if not R then
	warn("[arrow] this is not Arrow a Dragon, or it has not loaded: no HSD.Remotes")
	return
end
local cfg = HSD:WaitForChild("Balloons"):WaitForChild("Balloon_" .. player.UserId, 20)
if not cfg then
	warn("[arrow] your balloon has not loaded yet; run this again in a moment")
	return
end
local Config = require(HSD.Config)
local CatchRules = require(HSD.CatchRules)
local Missions = require(HSD.Missions)
local IndexData = require(HSD.IndexData)
local BirdView = require(HSD.Client.BirdView)
local BalloonClient = require(HSD.Client.Balloon)
local Store = require(HSD.Client.UI.Store)

local running = true
local on = {} -- toggle idx -> state
local sellRarity = {} -- rarity -> true
local zonePick = 0 -- 0 = the highest one unlocked
local trainSeconds = 60
local stats = { caught = 0, lost = 0, sold = 0, earned = 0 }
local pending = {} -- loop threads leave notes here, the Heartbeat drains them
local mark, markAt = "idle", os.clock()
local function step(s)
	mark, markAt = s, os.clock()
end
local function note(s)
	pending.now = s
end
local function jitter(s, f)
	return s * (1 + (math.random() * 2 - 1) * (f or 0.25))
end
local function now()
	return workspace:GetServerTimeNow()
end
local function attr(name, default)
	local v = player:GetAttribute(name)
	return v == nil and default or v
end

local function fmt(n)
	local units = { "", "K", "M", "B", "T", "Qd", "Qn", "Sx", "Sp", "Oc", "No" }
	local i = 1
	while n >= 1000 and i < #units do
		n, i = n / 1000, i + 1
	end
	return (i == 1 and "%.0f%s" or "%.2f%s"):format(n, units[i])
end
assert(fmt(999) == "999" and fmt(2600000) == "2.60M")

-- An Obsidian multi dropdown hands back a map, a saved config may hand back a list.
local function ticked(picked, set)
	table.clear(set)
	for k, v in picked do
		if v == true then
			set[k] = true
		elseif type(v) == "string" then
			set[v] = true
		end
	end
	return set
end
assert(ticked({ Rare = true, Epic = false }, {}).Rare and ticked({ "Epic" }, {}).Epic)

-- InvokeServer with a deadline: a call the server never answers must not park a loop.
local function call(name, ...)
	local args, reply = table.pack(...), nil
	task.spawn(function()
		reply = table.pack(pcall(R[name].InvokeServer, R[name], table.unpack(args, 1, args.n)))
	end)
	local t0 = os.clock()
	while not reply and os.clock() - t0 < CALL_TIMEOUT do
		task.wait()
	end
	if reply and reply[1] then
		return table.unpack(reply, 2, reply.n)
	end
	return nil
end

-- The server answers "Slow down!" to Profile calls that follow each other closely. Only the shop
-- thread makes them, so a clock is enough.
local profileAt = 0
local function profile(...)
	task.wait(math.max(0, jitter(PROFILE_GAP, 0.15) - (os.clock() - profileAt)))
	profileAt = os.clock()
	return call("Profile", ...)
end

local function waitFor(secs, fn)
	local t0 = os.clock()
	while running and os.clock() - t0 < secs do
		if fn() then
			return true
		end
		task.wait()
	end
	return false
end

local function state()
	return cfg:GetAttribute("State")
end

local function rootPart()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = hum and hum.Health > 0 and char:FindFirstChild("HumanoidRootPart")
	return root or nil, hum
end

local function hopTo(cf)
	for _ = 1, 8 do
		local root, hum = rootPart()
		if not root then
			return false
		end
		if hum.Sit then
			hum.Sit = false
			task.wait(0.15)
		end
		local d = cf.Position - root.Position
		local last = d.Magnitude <= HOP
		player.Character:PivotTo(last and cf or CFrame.new(root.Position + d.Unit * HOP) * cf.Rotation)
		root.AssemblyLinearVelocity = Vector3.zero
		task.wait(HOP_SETTLE)
		if last then
			return (root.Position - cf.Position).Magnitude < 12
		end
	end
	return false
end

-- Your own chair: the nearest one to your pad, because base numbers are not stable across rejoins.
local function chair()
	local pads, pad = workspace:FindFirstChild("HSD_Pads"), cfg:GetAttribute("PadCF")
	local best, bestD = nil, 60
	for _, base in pads and pad and pads:GetChildren() or {} do
		local seat = base:FindFirstChild("Chair")
		if seat and seat:IsA("Seat") and (seat.Position - pad.Position).Magnitude < bestD then
			best, bestD = seat, (seat.Position - pad.Position).Magnitude
		end
	end
	return best
end

-- catch ----------------------------------------------------------------------
local events = {}
local conns = {}
table.insert(conns, R.Catch.OnClientEvent:Connect(function(kind, data)
	table.insert(events, { kind, data })
end))

local readAt = 0
local function nextEvent(secs)
	waitFor(secs, function()
		return #events > readAt
	end)
	if #events > readAt then
		readAt += 1
		return events[readAt][1], events[readAt][2]
	end
	return nil
end

local function solve(start)
	local animal = Config.Animals[start.kind]
	local rules = animal and animal.Catch or (Config.Lucky and Config.Lucky.Catch)
	local tolerance = rules and rules.Tolerance or 6
	local ring: any = table.clone(start)
	ring.Index = 1
	local seq, last, t0 = 0, 0, os.clock()
	while running and os.clock() - t0 < 30 do
		local edge = math.max(0, ring.Arc / 2 + tolerance - EDGE)
		local gap = ((CatchRules.target(ring) - CatchRules.angle(ring, ring.TStart)) * (ring.Spin or 1)) % 360
		local hit = math.max(ring.TStart + math.max(0, gap - edge) / ring.Speed, last + CLICK_GAP)
		while now() < hit do
			task.wait()
		end
		seq, last = seq + 1, hit
		R.Click:FireServer(hit, seq)
		local reply
		while not reply do
			local kind, data = nextEvent(2)
			if kind == "Caught" or kind == "Escaped" or kind == "Lost" then
				return kind, data
			elseif kind == "Chance" then
				R.SecondChance:FireServer("decline") -- a Robux offer that pauses the ring
			elseif kind == "State" and data.Seq == seq then
				reply = data
			elseif not kind then
				return "no answer to click " .. seq
			end
		end
		for _, field in { "Phase0", "TStart", "Speed", "Index", "Arc", "Spin", "Target" } do
			if reply[field] ~= nil then
				ring[field] = reply[field]
			end
		end
	end
	return "timed out"
end

local skipUntil = {} -- bird id -> clock
local function bestBird(from)
	local best, bestValue, bestD
	for _, bird in BirdView.flying() do
		local animal = Config.Animals[bird.kind]
		local d = (bird.rootCF.Position - from).Magnitude
		local zone = Config.Zones[bird.zone or 1]
		local unlocked = not zone or (attr("Heat", 0) >= (zone.Heat or 0))
		if d < RANGE and unlocked and os.clock() > (skipUntil[bird.id] or 0) then
			-- a bird with IncomeBestMul lists a price it never pays: it earns what your best bird earns
			local value = animal and (animal.IncomeBestMul and (animal.IncomeFloor or 0) or animal.Income) or 0
			if not best or value > bestValue or (value == bestValue and d < bestD) then
				best, bestValue, bestD = bird, value, d
			end
		end
	end
	return best
end

local lastShot = 0
local function shoot(bird)
	waitFor(jitter(FIRE_GAP, 0.1) - (os.clock() - lastShot), function()
		return false
	end)
	local cam = workspace.CurrentCamera.CFrame.Position
	table.clear(events)
	readAt = 0
	lastShot = os.clock()
	step("shot at " .. bird.kind)
	R.Fire:FireServer(bird.id, cam, (bird.rootCF.Position - cam).Unit, now(), false, "pc")
	local kind, data
	repeat
		kind, data = nextEvent(2)
	until not kind or kind == "Start" or kind == "Reject" or kind == "Locked" or kind == "Hop" or kind == "BagFull"
	if kind ~= "Start" then
		skipUntil[bird.id] = os.clock() + SKIP_BIRD
		return kind or "no answer"
	end
	step("ring for " .. data.kind)
	local result, got = solve(data)
	if not running then
		return "stopped"
	end
	if result == "Caught" then
		stats.caught += 1
		local name = type(got) == "table" and got.name or data.kind
		note("caught " .. name)
		print(("[arrow] caught %s (%s)"):format(name, type(got) == "table" and tostring(got.size) or "?"))
	else
		stats.lost += 1
		skipUntil[bird.id] = os.clock() + SKIP_BIRD
		note(data.kind .. ": " .. result)
		print(("[arrow] lost %s: %s"):format(data.kind, tostring(result)))
	end
	return result
end

local upvalues = debug.getupvalues or getupvalues
local function flightTable()
	for _, v in upvalues(BalloonClient.debug) do
		if type(v) == "table" and rawget(v, "cfg") == cfg then
			return v
		end
	end
	return nil
end

-- Middle of the wanted zone, never above what your heat allows.
local function aimHeight()
	local heat, zone = attr("Heat", 0), Config.Zones[1]
	for _, z in Config.ZoneOrder do
		if Config.Zones[z].Heat <= heat then
			zone = Config.Zones[z]
			if z == zonePick then
				break
			end
		end
	end
	return math.min((zone.Bottom + zone.Top) / 2, Config.flightMax(heat, player) - 3), zone
end

local function bagFull()
	return attr("Bag", 0) >= Config.bagCap(player)
end

local function land()
	if not running or state() ~= "Flying" then
		return true -- stopAll lands it when the script is stopping
	end
	step("landing")
	note("landing")
	local bag = attr("Bag", 0)
	R.Balloon:FireServer("land", nil)
	local ok = waitFor(30, function()
		return state() == "Parked"
	end)
	if ok then
		print(("[arrow] landed with %d birds"):format(bag))
	else
		warn("[arrow] the balloon did not land within 30s")
	end
	task.wait(0.4)
	return ok
end

local function flight()
	if state() ~= "Flying" then
		step("boarding")
		note("taking off")
		waitFor(30, function()
			return state() == "Parked" or state() == "Flying" -- a restart mid-flight finds it still landing
		end)
		if state() == "Parked" then
			R.Balloon:FireServer("fly", nil)
		end
		local up = waitFor(8, function()
			return state() == "Flying"
		end)
		if not running then
			return false
		end
		if not up then
			warn("[arrow] the balloon did not take off, state " .. tostring(state()))
			return false
		end
		task.wait(0.6)
	end
	local own = flightTable()
	if not own then
		warn("[arrow] could not find the balloon's controls; landing")
		land()
		return false
	end
	local t0, seen = os.clock(), os.clock()
	while running and on.Catch and state() == "Flying" and not bagFull() and os.clock() - t0 < FLIGHT_MAX do
		local height, zone = aimHeight()
		own.target = height
		local bird = bestBird(workspace.CurrentCamera.CFrame.Position)
		if bird then
			seen = os.clock()
			if shoot(bird) == "BagFull" then
				break
			end
		else
			step("looking for birds")
			note("looking for birds in " .. zone.Name)
			local altitude = own.platPos and own.platPos.Y - (cfg:GetAttribute("Ground") or 0) or height
			if math.abs(altitude - height) > 20 then
				seen = os.clock() -- still climbing
			elseif os.clock() - seen > NO_BIRDS then
				break
			end
			task.wait(0.2)
		end
	end
	return land()
end

-- ground ---------------------------------------------------------------------
local function sellPass()
	local list = call("Sell", "list")
	if type(list) ~= "table" then
		return
	end
	local rows = {}
	for _, bird in list do
		local animal = bird.k and Config.Animals[bird.k]
		if animal and not bird.e and sellRarity[animal.Rarity] then
			table.insert(rows, bird)
		end
	end
	if #rows == 0 then
		return
	end
	step("hop to the stall")
	note(("selling %d birds"):format(#rows))
	local pad = cfg:GetAttribute("PadCF")
	if not hopTo(pad * CFrame.new(Config.Sell.ShopLocal) * CFrame.new(0, 3, -8)) then
		warn("[arrow] did not reach the stall")
		return
	end
	for _, bird in rows do
		if not (running and on.Sell) then
			return
		end
		step("selling " .. bird.k)
		local ok, price = call("Sell", "sell", bird.k, bird.s or "", bird.m or "", bird.g)
		if ok == true then
			stats.sold += 1
			stats.earned += tonumber(price) or 0
			print(("[arrow] sold %s for $%s"):format(bird.k, fmt(tonumber(price) or 0)))
		else
			print(("[arrow] %s was not sold: %s"):format(bird.k, tostring(price or ok)))
		end
		task.wait(jitter(0.3))
	end
end

local function groundPass()
	if on.Place then
		step("equip best")
		R.Hold:FireServer("equipbest")
		task.wait(0.8) -- the leftovers are only known once the aviary has changed
	end
	if on.Sell then
		sellPass()
	end
end

-- train ----------------------------------------------------------------------
local boosted
local function trainFor(secs)
	local t0 = os.clock()
	while running and on.Train and os.clock() - t0 < secs and state() == "Parked" do
		step("training")
		if not cfg:GetAttribute("Training") then
			local seat, _, hum = chair(), rootPart()
			if not seat or not hum then
				note("no chair in sight")
				task.wait(1)
			else
				seat:Sit(hum)
				waitFor(1.5, function()
					return cfg:GetAttribute("Training")
				end)
			end
		else
			local opens, closes = cfg:GetAttribute("BoostAt"), cfg:GetAttribute("BoostUntil")
			if opens and closes and opens ~= boosted and now() >= opens and now() < closes - 0.3 then
				boosted = opens
				task.wait(math.random() * 0.5)
				R.Balloon:FireServer("boost")
			end
			note(("training, x%s"):format(tostring(cfg:GetAttribute("TrainRate") or 1)))
			task.wait(0.1)
		end
	end
end

-- farm -----------------------------------------------------------------------
-- One thread owns the character and the balloon, so nothing here can fight over either.
task.spawn(function()
	local groundAt, fails = 0, 0
	while running do
		local ok, err = pcall(function()
			if on.Catch then
				if rootPart() and flight() then
					fails = 0
				else
					fails += 1
					task.wait(math.min(30, 3 * fails))
				end
				groundPass()
				groundAt = os.clock()
				if on.Train and on.Catch then
					trainFor(trainSeconds)
				end
			elseif (on.Place or on.Sell) and state() == "Parked" and os.clock() - groundAt > 30 then
				groundPass()
				groundAt = os.clock()
			elseif on.Train and state() == "Parked" then
				trainFor(5)
			else
				step("idle")
			end
		end)
		if not ok then
			warn("[arrow] farm pass threw:", err)
			task.wait(2)
		end
		task.wait(0.1)
	end
end)

-- shop -----------------------------------------------------------------------
local refused = {} -- key -> when to try it again
local function ready(key, wait)
	if os.clock() < (refused[key] or 0) then
		return false
	end
	refused[key] = os.clock() + (wait or REFUSED_WAIT)
	return true
end

table.insert(conns, R.Balloon.OnClientEvent:Connect(function(what, ok, why, name)
	if what == "upgrade" or what == "aviary" then
		if ok == true then
			refused[what] = 0
			local text = what == "aviary" and "aviary level " .. tostring(name) or tostring(name)
			note("bought " .. text)
			print("[arrow] bought " .. text)
		elseif why ~= "money" then
			print(("[arrow] %s refused: %s"):format(what, tostring(why)))
		end
	end
end))

local function upgradePass()
	local offers = {}
	if on.Burner then
		local _, _, item = Config.burnerNext(cfg:GetAttribute("Burner"), cfg:GetAttribute("BurnerSub"))
		if item then
			table.insert(offers, { price = item.Price, key = "upgrade", arg = "shop" })
		end
	end
	if on.Aviary then
		local price = Config.Aviary.Price[attr("Aviary", 1) + 1]
		if price then
			table.insert(offers, { price = price, key = "aviary" })
		end
	end
	table.sort(offers, function(a, b)
		return a.price < b.price
	end)
	local pick = offers[1]
	if pick and attr("Money", 0) >= pick.price and ready(pick.key) then
		R.Balloon:FireServer(pick.key, pick.arg)
	end
end

local function growPass()
	local ends = string.split(attr("NestGrow", ""), ",")
	for slot, entry in string.split(cfg:GetAttribute("Nest") or "", ",") do
		local f = string.split(entry, "|")
		local busyUntil = tonumber(ends[slot]) or 0
		if f[1] ~= "" and busyUntil < now() and Config.growNext(f[1], tonumber(f[5])) and ready("grow" .. slot) then
			R.Hold:FireServer("grow", slot)
			print(("[arrow] growing %s in slot %d"):format(f[1], slot))
			task.wait(jitter(0.4))
		end
	end
end

local CHESTS = { "Wood", "Stone", "Gold", "Cloud", "Ice", "Galaxy" } -- in the order of the Keys attribute
local function cratePass()
	for i, n in string.split(attr("Keys", ""), ",") do
		local keys = tonumber(n) or 0
		if CHESTS[i] and keys > 0 and ready("chest" .. i, 2) then
			local ok, got = call("Harpoons", "open", CHESTS[i], math.min(3, keys))
			if ok ~= true then
				refused["chest" .. i] = os.clock() + REFUSED_WAIT
				print(("[arrow] %s crate refused: %s"):format(CHESTS[i], tostring(got)))
			else
				print(("[arrow] opened %d %s crate(s)"):format(math.min(3, keys), CHESTS[i]))
			end
			task.wait(jitter(0.6))
		end
	end
	local function score(id)
		local p = Config.harpoonPerks(id)
		return (p.instant and 1000 or 0) + p.clickLess * 50 + p.catchZone + (p.mutChance or 0) / 10
	end
	local worn = attr("HarpoonSkin", "")
	local best, bestScore = nil, worn ~= "" and score(worn) or 0
	for id, n in attr("Harpoons", ""):gmatch("([^,:]+):(%d+)") do
		if tonumber(n) > 0 and score(id) > bestScore then
			best, bestScore = id, score(id)
		end
	end
	if best and ready("equip" .. best) then
		local ok = call("Harpoons", "equip", best)
		print(("[arrow] arrow %s equipped: %s"):format(best, tostring(ok)))
	end
end

local function potionPass()
	for kind, secs in attr("Items", ""):gmatch("(%a+):(%d+):%d+") do
		if Config.Potions[kind] and not Config.potionOn(player, kind) and ready("potion" .. kind, 10) then
			local ok, text = profile("use", kind .. ":" .. secs)
			print(("[arrow] %s potion: %s"):format(kind, tostring(text or ok)))
		end
	end
end

-- claims ---------------------------------------------------------------------
-- "id|zone|rewardZone|p.c|p.c|p.c|x1[|x2]": p = progress, c = claimed
local function missionRow(text)
	local f = string.split(text or "", "|")
	if #f < 7 then
		return nil
	end
	local row = { id = tonumber(f[1]), z = tonumber(f[2]), rz = tonumber(f[3]), m = {}, x1 = tonumber(f[7]), x2 = tonumber(f[8]) or 0 }
	for i = 1, 3 do
		local p, c = f[i + 3]:match("^(%d+)%.(%d)$")
		row.m[i] = { p = tonumber(p) or 0, claimed = c == "1" }
	end
	return row
end
do
	local row = missionRow("2972|1|2|7.0|7.1|5.0|4|1")
	assert(row and row.m[2].claimed and row.m[1].p == 7 and row.x1 == 4 and row.x2 == 1)
end

local function quest(what, i)
	if ready(what .. i) then
		R.Quest:FireServer(what, i)
		print(("[arrow] claimed %s %d"):format(what, i))
		task.wait(jitter(0.6))
	end
end

local function claimPass()
	for i = 1, 3 do
		local id, progress = attr("Q" .. i, ""):match("^(%d+)|(%d+)$")
		local def = id and Config.questDef(tonumber(id))
		if def and tonumber(progress) >= def.need then
			quest("claim", i)
		end
	end
	local day, week = missionRow(attr("QD", "")), missionRow(attr("QW", ""))
	if day then
		local done = 0
		for i, def in Missions.daily(day.id, day.z, day.rz) do
			local m = day.m[i]
			done += m.claimed and 1 or 0
			if not m.claimed and m.p >= def.need then
				quest("dclaim", i)
			end
		end
		if done >= Missions.DAILY_N and day.x1 ~= 1 then
			quest("dbonus", 1)
		end
	end
	if week then
		for i, def in Missions.weekly(week.id, week.z, week.rz) do
			if not week.m[i].claimed and week.m[i].p >= def.need then
				quest("wclaim", i)
			end
		end
		local goal = Missions.STAR_GOALS[week.x2 + 1]
		if goal and week.x1 >= goal then
			quest("wstar", week.x2 + 1)
		end
	end
	if (tonumber(attr("ProfileAlert", 0)) or 0) > 0 and ready("claimAll") then
		print("[arrow] achievements:", tostring(profile("claimAll")))
	end
	if ready("daily", 600) then
		local ok, text = profile("daily")
		print("[arrow] daily:", tostring(text or ok))
	end
	local taken = {}
	for i in tostring(attr("GiftClaimed", "")):gmatch("%d+") do
		taken[tonumber(i)] = true
	end
	local info = profile("gifts")
	for i, gift in type(info) == "table" and info.gifts or {} do
		if not taken[i] and now() - attr("GiftT0", math.huge) >= gift.t and ready("gift" .. i) then
			local ok, text = profile("gift", i)
			print(("[arrow] gift %d: %s"):format(i, tostring(text or ok)))
		end
	end
	local claimed = {}
	for key in attr("IndexClaimed", ""):gmatch("[^,]+") do
		claimed[key] = true
	end
	for key, groups in { normal = IndexData.Zones, weather = IndexData.Weather } do
		for g, group in groups do
			local full = #group.Animals > 0
			for _, animal in group.Animals do
				full = full and Store.index[animal.Name] ~= nil
			end
			if full and not claimed[key .. ":" .. g] and ready("index" .. key .. g) then
				local ok, text = call("Rewards", "index", key, g)
				print(("[arrow] index %s %d: %s"):format(key, g, tostring(text or ok)))
			end
		end
	end
end

-- Nothing here touches the character, so it runs alongside the farm.
local offlineDone = false
task.spawn(function()
	local claimAt = 0
	while running do
		local passes = {
			{ on.Burner or on.Aviary, upgradePass },
			{ on.Grow, growPass },
			{ on.Crates, cratePass },
			{ on.Potions, potionPass },
		}
		if on.Claims and os.clock() >= claimAt then
			claimAt = os.clock() + CLAIM_GAP
			table.insert(passes, { true, claimPass })
			if not offlineDone then
				offlineDone = true
				R.OfflineCollect:FireServer()
			end
		end
		for _, pass in passes do
			if pass[1] and running then
				local ok, err = pcall(pass[2])
				if not ok then
					warn("[arrow] shop / claim pass threw:", err)
				end
			end
		end
		task.wait(jitter(PASS_GAP))
	end
end)

-- watchdog: a parked farm thread cannot report itself
task.spawn(function()
	while running do
		task.wait(5)
		if mark ~= "idle" and os.clock() - markAt > 45 then
			warn(("[arrow] stuck %ds at: %s"):format(math.floor(os.clock() - markAt), mark))
			task.wait(15)
		end
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Arrow a Dragon", statusBar = true })
if not Window then
	running = false
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	return -- panel_obsidian.lua already said why
end

local function toggle(box, idx, text, tip)
	box:AddToggle(idx, {
		Text = text,
		Tooltip = tip,
		Default = false,
		Callback = function(value)
			on[idx] = value
		end,
	})
end

local Tab = Window:AddTab("Main", "bird")
local Farm = Tab:AddLeftGroupbox("Farm", "target")
toggle(Farm, "Catch", "Auto catch", "Flies up, catches the best earners in range, lands when the bag is full. About 2 to 4s a bird.")
local zoneNames, zoneByName = { "Highest unlocked" }, { ["Highest unlocked"] = 0 }
for _, z in Config.ZoneOrder do
	local name = Config.Zones[z].Name
	table.insert(zoneNames, name)
	zoneByName[name] = z
end
Farm:AddDropdown("Zone", {
	Text = "区域",
	Tooltip = "尚未因热度解锁的区域会回退到已解锁的最高区域。",
	Values = zoneNames,
	Default = 1,
	Callback = function(name)
		zonePick = zoneByName[name] or 0
	end,
})
toggle(Farm, "Train", "Auto train", "Sits at your burner for heat and presses the boost. With Auto catch on, trains between flights.")
Farm:AddSlider("TrainSeconds", {
	Text = "飞行间隙训练",
	Default = trainSeconds,
	Min = 10,
	Max = 600,
	Rounding = 0,
	Suffix = "s",
	Callback = function(value)
		trainSeconds = value
	end,
})

local Birds = Tab:AddLeftGroupbox("Birds", "feather")
toggle(Birds, "Place", "Equip best", "Puts your best earners in the aviary after every landing.")
toggle(Birds, "Grow", "Auto grow", "Starts the next growth stage of every bird in the aviary: up to 3x its income.")
toggle(Birds, "Sell", "Sell leftovers", "After landing, sells birds you are holding of the rarities below. Cannot be undone. Turn on Equip best too.")
local rarities = {}
for name in Config.RarityRank do
	table.insert(rarities, name)
end
table.sort(rarities, function(a, b)
	return Config.RarityRank[a] < Config.RarityRank[b]
end)
sellRarity.Common, sellRarity.Uncommon, sellRarity.Rare = true, true, true
Birds:AddDropdown("SellRarity", {
	Text = "要出售的稀有度",
	Values = rarities,
	Default = { "Common", "Uncommon", "Rare" },
	Multi = true,
	Callback = function(picked)
		ticked(picked, sellRarity)
	end,
})

local Buy = Tab:AddRightGroupbox("Upgrade", "shopping-cart")
toggle(Buy, "Burner", "Burner", "More heat per second. With both on, the cheaper one is bought first.")
toggle(Buy, "Aviary", "Aviary", "One more bird earning per level. With both on, the cheaper one is bought first.")

local Extras = Tab:AddRightGroupbox("Extras", "gift")
toggle(Extras, "Claims", "Claim rewards", "Quests, missions, stars, achievements, daily, playtime gifts, index and offline cash.")
toggle(Extras, "Crates", "Open crates", "Spends every key, then equips the arrow with the widest catch zone.")
toggle(Extras, "Potions", "Use potions", "Drinks a heat or bag potion whenever that kind is not already running.")
local redeeming = false
Extras:AddButton({
	Text = "兑换代码",
	Func = function()
		if redeeming then
			return
		end
		redeeming = true
		task.spawn(function()
			local good = 0
			for _, code in CODES do
				if not running then
					break
				end
				local ok, text = call("Rewards", "code", code)
				good += ok == true and 1 or 0
				print(("[arrow] code %s: %s"):format(code, tostring(text or ok)))
				task.wait(jitter(1))
			end
			note(("%d of %d codes redeemed"):format(good, #CODES))
			redeeming = false
		end)
	end,
})

local nowNote, nextStrip = "idle", 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	if pending.now then
		nowNote, pending.now = pending.now, nil
	end
	local t = os.clock()
	if t < nextStrip then
		return
	end
	nextStrip = t + 0.5
	pcall(Window.SetStatus, Window, {
		{ "Heat", fmt(attr("Heat", 0)) },
		{ "Cash", ("$%s (+%s/s)"):format(fmt(attr("Money", 0)), fmt(attr("Income", 0))) },
		{ "Bag", ("%d/%d"):format(attr("Bag", 0), Config.bagCap(player)) },
		{ "Caught", ("%d (%d lost)"):format(stats.caught, stats.lost) },
		{ "Sold", ("%d ($%s)"):format(stats.sold, fmt(stats.earned)) },
		{ "Now", mark == "idle" and "idle" or nowNote },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

local VirtualUser = game:GetService("VirtualUser")
table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

-- last, so the autoload finds every control
Window:AddSettingsTab("ArrowADragon", {})

-- close ----------------------------------------------------------------------
local function stopAll()
	if not running then
		return
	end
	local flying = on.Catch and state() == "Flying"
	running = false
	table.clear(on)
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
	if flying then
		R.Balloon:FireServer("land", nil) -- do not leave the balloon hanging at our height
	end
end

Library:OnUnload(function()
	stopAll()
	getgenv().arrowDragonStop = nil
end)

getgenv().arrowDragonStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().arrowDragonStop = nil
end
