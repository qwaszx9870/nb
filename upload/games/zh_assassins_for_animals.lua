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

--[[ Assassins for Animals -- strikes, trains, sells and buys by itself (90148168792537)

     CATCH   : jumps to the perch, strikes the most valuable animal in reach, comes straight home.
               The game accepts 8 strikes a minute, so the rest of the minute is free for training.
     TRAIN   : hits your own dummy between strikes and pops the bubbles. More range = richer zones.
     NEW     : strikes a species you have never caught before a richer one you have.
     EQUIP   : puts your best earners in the pen when the backpack has a better one.
     SELL    : sells what earns less than your weakest pen animal. Kept kinds are never sold.
     BUY     : the cheapest next dummy / sword / pen upgrade among the ticked ones.
     CLAIMS  : finished index zones, offline cash, daily bounties.

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().assassinsAnimalsStop()

     MECHANICS (probed live, v207; every remote is ReplicatedStorage.Net.*)
     - FieldEnter answers only on the strip in front of the field (teleport accepted), and is silently
       ignored while training: TrainAction "Leave" first. FieldState "Perch" {Stage, Edge, Range} follows.
     - Strike(id) says TooSoon for the first ~0.6s on the perch, then StrikeResult {Ok, Animal, Skip...}.
       8 accepted strikes per rolling 60s; the ninth is TooSoon until the oldest one ages out.
     - FieldHome is ignored until the reveal film would have ended: 3.0s for a species you own
       (Skip = true), 7-10s for a new one. Then FieldState "Home" {Destination}.
     - TrainAction "Enter" needs the body at the dummy (teleport accepted); "Boost" id pops a bubble;
       "Buy" level works from anywhere. SwordAction needs the body at the sword shop.
     - PenAction "EquipBest", SellList / SellItems, FarmUpgrade and IndexAction work from anywhere.
     - QuestAction "Claim" needs the body within 24 studs of the bounty board, OfflineAction in the pen.
     - The game rejoins you after ~17 idle minutes and counts only real input events: VirtualUser does
       not reach its timer, a VirtualInputManager key does.

     PROBED AND DEAD
     - Strike past your range (Range), a second strike in one trip (NotPerched), FieldLeave or FieldEnter
       during the reveal (ignored), training during the reveal (Deny), dummy or sword shop from afar (Far).

     NOT USED
     - Robux: PackBuy, PremiumAction, PlusAction, GiftBuy, ShopBuy, QuestAction "Skip" / "Reroll".
     - Left out on request: Krampus (KrampusTalk, ImpStrike), the Advent door (AdventOpen).
     - Not asked for: CodeRedeem, GiftClaim, EventClaim, ForgeAction, ShopEquip, LuckyArm.
     - PlaceEgg / PenSwap: EquipBest does the same job in one call. ZonePick: 0 already means your best zone. ]]

-- config ---------------------------------------------------------------------
local STRIKES, WINDOW = 8, 60.5 -- strikes the server takes per rolling minute; raise the window if TooSoon shows up
local PERCH_WAIT = 0.65 -- seconds on the perch before the first strike; raise if every first strike is TooSoon
local PATIENCE = 4 -- seconds to hold out for GOOD_SLOT; lower it for more training time
local GOOD_SLOT = 5 -- of 8 in your best zone. Strikes are the scarce thing, and slot 5 pays 5x slot 2
local TARGET_WAIT = 8 -- leave the perch after this long with nothing in reach
local HOME_EVERY = 0.55 -- FieldHome is limited to 2 a second
local HOME_MAX = 28 -- give up on a reveal after this long
local IN_OPEN = 0.65 -- how far out of its cave an animal must be; lower strikes earlier but gets refused
local BUY_EVERY = 2 -- seconds between money passes
local BAG_EVERY = 8 -- seconds between looks at the backpack, and only when it changed
local CLAIM_EVERY = 30 -- seconds between index / bounty refreshes
local REFUSED_WAIT = 60 -- leave a refused purchase or claim alone for this long
local BIG_SIZE = 5 -- "Big sizes" in Never sell means this multiplier and up (HUGE)
local AFK_EVERY = 240 -- seconds between fake key presses; the game's limit is ~1050
local STRIP = CFrame.new(0, 4, 24) -- in front of the field, where FieldEnter is accepted
local SWORD_SHOP = CFrame.new(-63, 4, 13)
local BOUNTY_BOARD = CFrame.new(38, 4, 19)

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local RS = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer

if getgenv and getgenv().assassinsAnimalsStop then
	getgenv().assassinsAnimalsStop() -- re-running must not stack a second panel/loop
end

-- world ----------------------------------------------------------------------
local Net = RS:WaitForChild("Net", 10)
local Shared = RS:WaitForChild("Shared", 10)
if not (Net and Shared and Net:FindFirstChild("FieldEnter")) then
	warn("[assassins] this is not Assassins for Animals, or it has not loaded: no Net.FieldEnter")
	return
end
local Config = Shared.Config
local FieldConfig = require(Config.FieldConfig)
local IndexConfig = require(Config.IndexConfig)
local QuestConfig = require(Config.QuestConfig)
local SwordConfig = require(Config.SwordConfig)
local TrainingConfig = require(Config.TrainingConfig)
local EggConfig = require(Config.EggConfig)
local FieldPath = require(Shared.FieldPath)
local PenArea = require(Shared.PenArea)
local Format = require(Shared.Format)
local Field = require(player:WaitForChild("PlayerScripts"):WaitForChild("Client").Controllers.FieldController)

local running = true
local on = {} -- every toggle's state, by its Idx
local keep = {} -- what Sell weak never touches, by the label in the dropdown
local conns = {}
local pending = {} -- loop threads leave notes here, the Heartbeat drains them
local stats = { catches = 0, fresh = 0, sold = 0 }
local mark, markAt = "idle", os.clock()
local function step(s)
	mark, markAt = s, os.clock()
end
local function note(s)
	pending.now = s
end
local function fmt(n)
	return Format.Number(n, 2)
end
local function num(name)
	return tonumber(player:GetAttribute(name)) or 0
end

local refused = {} -- key -> when to try it again
local function ready(key)
	return os.clock() >= (refused[key] or 0)
end
local function rest(key, seconds)
	refused[key] = os.clock() + (seconds or REFUSED_WAIT)
end

local function waitFor(seconds, test)
	local t0 = os.clock()
	repeat
		if test() then
			return true
		end
		task.wait()
	until not running or os.clock() - t0 > seconds
	return false
end

local function body()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = hum and hum.Health > 0 and char:FindFirstChild("HumanoidRootPart")
	return root or nil, hum
end
local function moveTo(cf)
	local root = body()
	if root then
		root.AssemblyLinearVelocity = Vector3.zero
		root.CFrame = cf
	end
	return root ~= nil
end

-- Last reply per remote: the loops clear the slot, fire, and wait for it to fill.
local reply = {}
local function listen(name, fn)
	table.insert(conns, Net[name].OnClientEvent:Connect(function(a, b)
		reply[name] = { a, b }
		if fn then
			fn(a, b)
		end
	end))
end
local function ask(name, answer, seconds, ...)
	reply[answer] = nil
	Net[name]:FireServer(...)
	waitFor(seconds, function()
		return reply[answer] ~= nil
	end)
	local r = reply[answer]
	if r then
		return r[1], r[2]
	end
	return nil, nil
end

-- The game's own listeners for an event, switched off while we drive it ourselves: they would play the
-- leap and the reveal film, and fight us over the camera and the body.
local mutedBy = {}
local function mute(event, state, source)
	if state and not mutedBy[event] then
		local list = {}
		mutedBy[event] = list
		pcall(function()
			for _, c in getconnections(event.OnClientEvent) do
				local f = c.Function
				if f and tostring(debug.info(f, "s")):find(source, 1, true) then
					c:Disable()
					table.insert(list, c)
				end
			end
		end)
	elseif not state and mutedBy[event] then
		for _, c in mutedBy[event] do
			pcall(c.Enable, c)
		end
		mutedBy[event] = nil
	end
end
local function muteFilm(state)
	mute(Net.FieldState, state, "LeapController")
	mute(Net.StrikeResult, state, "StrikeController")
end

-- train ----------------------------------------------------------------------
local function isTraining()
	return player:GetAttribute("Training") == true
end
local function leaveTraining()
	if not isTraining() then
		return true
	end
	Net.TrainAction:FireServer("Leave")
	return waitFor(1, function()
		return not isTraining()
	end)
end

listen("TrainState", function(what, info)
	if what == "Bubble" and on.Train and type(info) == "table" and info.Id then
		Net.TrainAction:FireServer("Boost", info.Id)
	end
end)

local function startTraining()
	local stations = workspace:FindFirstChild("TrainStations")
	local station = stations and stations:FindFirstChild(tostring(player.UserId))
	local origin = station and station:GetAttribute("Origin")
	if typeof(origin) ~= "CFrame" then
		note("no dummy on your plot yet")
		return false
	end
	step("starting training")
	moveTo(origin * CFrame.new(0, 3, 0))
	-- a Deny right after coming home is normal, the next try a quarter second later lands
	for _ = 1, 12 do
		if not running or isTraining() then
			break
		end
		ask("TrainAction", "TrainState", 0.25, "Enter")
		waitFor(0.1, isTraining)
	end
	if isTraining() then
		print("[assassins] training at " .. fmt(num("Range")) .. " range")
		return true
	end
	warn("[assassins] the dummy refused: " .. tostring(reply.TrainState and reply.TrainState[2]))
	return false
end

-- catch ----------------------------------------------------------------------
local found, claimed, indexKnown = {}, {}, false -- species caught, index zones claimed
listen("IndexState", function(state)
	if type(state) == "table" then
		found = type(state.Found) == "table" and state.Found or found
		claimed = type(state.Claimed) == "table" and state.Claimed or claimed
		indexKnown = true
	end
end)
listen("FieldState")
listen("StrikeResult")

local struck = {} -- when each recent strike was accepted
local function strikesLeft()
	while struck[1] and os.clock() - struck[1] > WINDOW do
		table.remove(struck, 1)
	end
	return STRIKES - #struck
end

local pin
local function unpin()
	if pin then
		pin:Disconnect()
		pin = nil
	end
end

local function leavePerch()
	unpin()
	if player:GetAttribute("FieldMode") ~= nil then
		Net.FieldLeave:FireServer()
		waitFor(2, function()
			return player:GetAttribute("FieldMode") == nil
		end)
	end
	moveTo(STRIP)
end

local function goHome()
	local t0 = os.clock()
	while running and os.clock() - t0 < HOME_MAX do
		local what, info = ask("FieldHome", "FieldState", HOME_EVERY)
		if what == "Home" then
			unpin()
			if type(info) == "table" and typeof(info.Destination) == "CFrame" then
				moveTo(info.Destination)
			end
			return os.clock() - t0
		end
	end
	unpin()
	return nil
end

local function enterField()
	local why = "no answer"
	for _ = 1, 8 do
		if not (running and moveTo(STRIP)) then
			return nil
		end
		task.wait(0.05)
		local what, info = ask("FieldEnter", "FieldState", 0.5)
		if what == "Perch" then
			return info
		elseif what == "Denied" then
			why = tostring(type(info) == "table" and info.Why or info)
		end
	end
	note("the field refused: " .. why)
	warn("[assassins] the field refused: " .. why)
	return nil
end

-- Mystery animals carry no slot, and FieldPath.Unpack turns that into slot 1: the cheapest. Ask the
-- index which animal this zone's Mystery is, or the best target on the field ranks last.
local function worth(w)
	local mystery = IndexConfig.Mystery(w.Stage)
	local slot = w.Slot
	if mystery and mystery.Id == w.Animal then
		slot = nil
	end
	return FieldConfig.BaseCash(w.Stage, slot)
end

local function bestTarget(edge)
	local now = workspace:GetServerTimeNow()
	local best, bestWorth, bestNew
	Field:Each(function(a, b)
		local w = type(a) == "table" and a or b
		w = type(w) == "table" and (w.walker or w) or nil
		if not (w and w.T0 and w.Id and FieldPath.InOpen(w, now, IN_OPEN)) then
			return
		end
		local at = FieldPath.Position(w, now)
		if not at or at.Z >= edge - 1 then
			return
		end
		local value = worth(w) or 0
		local new = on.New == true and indexKnown and not found[w.Animal]
		if not best or (new and not bestNew) or (new == bestNew and value > bestWorth) then
			best, bestWorth, bestNew = w, value, new
		end
	end)
	return best, bestWorth, bestNew
end

local function catchOnce()
	step("leaving the dummy")
	leaveTraining()
	muteFilm(true)
	step("entering the field")
	local perchInfo = enterField()
	if not perchInfo then
		rest("field", 5)
		return
	end
	local root, hum = body()
	if not root then
		return
	end
	local perch = FieldConfig.PerchCFrame(perchInfo.Stage) + Vector3.new(0, hum.HipHeight + root.Size.Y / 2, 0)
	unpin()
	pin = RunService.Heartbeat:Connect(function()
		root.CFrame = perch
		root.AssemblyLinearVelocity = Vector3.zero
	end)

	step("picking a target")
	local t0, result = os.clock(), nil
	local edge = FieldConfig.ReachEdge(num("Range"))
	local good = FieldConfig.BaseCash(perchInfo.Stage, GOOD_SLOT)
	while running and os.clock() - t0 < TARGET_WAIT do
		local target, value, new = bestTarget(edge)
		local waited = os.clock() - t0
		if target and waited > PERCH_WAIT and (new or value >= good or waited > PATIENCE) then
			local r = ask("Strike", "StrikeResult", 0.6, target.Id)
			if type(r) == "table" then
				result = r
				if r.Ok then
					break
				end
			end
			task.wait(0.2)
		end
		task.wait()
	end
	if not (result and result.Ok) then
		local why = result and tostring(result.Why) or "nothing in reach"
		print("[assassins] no strike: " .. why)
		note("no strike: " .. why)
		leavePerch()
		rest("field", 5) -- a strike the count missed (one of yours by hand) ages out meanwhile
		return
	end

	table.insert(struck, os.clock())
	stats.catches += 1
	local new = not result.Skip
	if new then
		stats.fresh += 1
	end
	found[result.Animal] = true
	step("waiting for the reveal")
	local took = goHome()
	local line = ("caught %s%s x%s %s: $%s/s"):format(
		new and "NEW " or "",
		tostring(result.Animal),
		tostring(result.Size or 1),
		tostring(result.Variant or "Normal"),
		fmt(result.Income)
	)
	note(line)
	print(("[assassins] %s (zone %s, home %s)"):format(line, tostring(result.Stage), took and ("%.1fs"):format(took) or "never came"))
	if not took then
		leavePerch()
	end
end

-- errands --------------------------------------------------------------------   things that need the body somewhere
local wantSword -- { id, cost } set by the money pass
local bounties = {}
listen("QuestState", function(state)
	if type(state) == "table" then
		bounties = state
	end
end)
listen("SwordResult")

local function swordErrand()
	local id = wantSword
	wantSword = nil
	if not id then
		return
	end
	step("buying a sword")
	moveTo(SWORD_SHOP)
	task.wait(0.4)
	local what, info = ask("SwordAction", "SwordResult", 1.5, "Buy", id)
	if what ~= "Bought" then
		rest("buysword")
		warn(("[assassins] sword %d was refused: %s %s"):format(id, tostring(what), tostring(info)))
		return
	end
	task.wait(0.3)
	ask("SwordAction", "SwordResult", 1.5, "Equip", id)
	note("bought sword " .. id)
	print(("[assassins] bought sword %d, holding sword %d"):format(id, num("Sword")))
end

local function bountyReady()
	local done, taken = tonumber(bounties.Done) or 0, tonumber(bounties.Claimed) or 0
	return on.Bounties and bounties.Unlocked and taken < done and taken < #QuestConfig.Rewards and ready("bounty")
end
local function offlineReady()
	return on.Offline and num("OfflineClaim") >= 5 and ready("offline")
end

local function errandDue()
	return wantSword ~= nil or bountyReady() or offlineReady()
end

local function errands()
	if not errandDue() then
		return
	end
	leaveTraining()
	local root = body()
	local from = root and root.CFrame
	swordErrand()
	if bountyReady() then
		rest("bounty", 15)
		step("claiming a bounty")
		moveTo(BOUNTY_BOARD)
		task.wait(0.4)
		local before = tonumber(bounties.Claimed) or 0
		ask("QuestAction", "QuestState", 2, "Claim")
		print(("[assassins] bounty claimed: %d -> %s"):format(before, tostring(bounties.Claimed)))
	end
	if offlineReady() then
		rest("offline", 15)
		step("claiming offline cash")
		local pen = PenArea.Pen(player:GetAttribute("Plot"))
		local center = pen and PenArea.Get(pen).center
		if center then
			local amount = num("OfflineClaim")
			moveTo(CFrame.new((typeof(center) == "CFrame" and center.Position or center) + Vector3.new(0, 3, 0)))
			task.wait(0.4)
			Net.OfflineAction:FireServer("Claim")
			local ok = waitFor(2, function()
				return num("OfflineClaim") < amount
			end)
			print(("[assassins] offline cash $%s: %s"):format(fmt(amount), ok and "claimed" or "refused"))
		end
	end
	if from and not (on.Catch or on.Train) then
		moveTo(from)
	end
end

-- farm -----------------------------------------------------------------------   one thread owns the body
local function farmCycle()
	local mode = player:GetAttribute("FieldMode")
	if (on.Catch or on.Train) and mode ~= nil then -- a run stopped halfway, or you are up there yourself
		step("coming home first")
		muteFilm(true)
		if mode == "Reveal" then
			goHome()
		else
			leavePerch()
		end
		return
	end
	if not body() then
		step("waiting for the character")
		task.wait(0.5)
		return
	end
	if mode == nil then
		errands()
	end
	if on.Catch and strikesLeft() > 0 and ready("field") then
		catchOnce()
		return
	end
	if not on.Catch then
		muteFilm(false)
	end
	if on.Train then
		if not isTraining() then
			if not ready("train") then
				task.wait(0.2)
				return
			end
			if not startTraining() then
				rest("train", 3)
				return
			end
		end
		if on.Catch then
			note(("training, next strike in %ds"):format(math.max(0, math.ceil(WINDOW - (os.clock() - (struck[1] or 0))))))
		else
			note("training")
		end
	elseif on.Catch then
		note("8 strikes used, waiting for the minute")
	end
	step("idle")
	task.wait(0.2)
end

task.spawn(function()
	while running do
		local ok, err = pcall(farmCycle)
		if not ok then
			unpin()
			warn("[assassins] farm cycle threw:", err)
			task.wait(2)
		end
	end
end)

-- buy ------------------------------------------------------------------------
listen("FarmState")
local function moneyPass()
	local rows = {}
	if on.BuyDummy then
		local level = num("TrainLevel") + 1
		local dummy = TrainingConfig.Levels[level]
		if dummy and dummy.Price then
			table.insert(rows, { key = "dummy", label = "dummy " .. level, price = dummy.Price, attr = "TrainLevel", remote = "TrainAction", args = { "Buy", level } })
		end
	end
	if on.BuyPen then
		local level = num("FarmLevel") + 1
		local price = EggConfig.FarmPrice(level)
		if price then
			table.insert(rows, { key = "pen", label = "pen level " .. level, price = price, attr = "FarmLevel", remote = "FarmUpgrade", args = { level } })
		end
	end
	if on.BuySword then
		local id = SwordConfig.NextPurchase(SwordConfig.Owned(player:GetAttribute("OwnedSwords")))
		local sword = id and SwordConfig.List[id]
		if sword and sword.Cost then
			table.insert(rows, { key = "sword", price = sword.Cost, id = id })
		end
	end
	table.sort(rows, function(a, b)
		return a.price < b.price
	end)
	for _, row in rows do
		if num("Money") >= row.price and ready("buy" .. row.key) then
			if row.key == "sword" then
				wantSword = row.id -- the farm thread goes to the shop
				return
			end
			local before = num(row.attr)
			Net[row.remote]:FireServer(table.unpack(row.args))
			if waitFor(2, function()
				return num(row.attr) > before
			end) then
				note("bought " .. row.label)
				print(("[assassins] bought %s for $%s"):format(row.label, fmt(row.price)))
			else
				rest("buy" .. row.key)
				warn(("[assassins] %s was refused"):format(row.label))
			end
			return
		end
	end
end

-- animals --------------------------------------------------------------------
local MUTATIONS, BIG, MYSTERY = "Mutations", "Big sizes", "Mystery"
local function kept(row, set)
	local variant = row.MU or row.V or "Normal"
	return (set[MUTATIONS] and variant ~= "Normal")
		or (set[BIG] and (tonumber(row.Sz) or 1) >= BIG_SIZE)
		or (set[MYSTERY] and row.T == MYSTERY)
		or false
end

-- What the backpack holds that beats the pen, and what is safe to sell. `rows` is the game's own list.
local function sortBag(rows, slots, set)
	local floor, inPen, better, weak = math.huge, 0, false, {}
	for _, r in rows do
		if r.Pen then
			inPen += 1
			floor = math.min(floor, tonumber(r.Inc) or 0)
		end
	end
	local full = inPen >= slots
	for _, r in rows do
		if not r.Pen and r.H ~= false then -- H = hatched
			if not full or (tonumber(r.Inc) or 0) > floor then
				better = true
			elseif not r.NS and not kept(r, set) then
				table.insert(weak, r.Id)
			end
		end
	end
	return better, weak
end
do
	local pen = { Id = "p", Pen = true, Inc = 10, H = true }
	local low = { Id = "a", Pen = false, Inc = 5, H = true, V = "Normal", Sz = 1 }
	local gold = { Id = "b", Pen = false, Inc = 5, H = true, MU = "Gold", V = "Gold", Sz = 1 }
	local better, weak = sortBag({ pen, low, gold }, 1, { [MUTATIONS] = true })
	assert(not better and #weak == 1 and weak[1] == "a")
	better, weak = sortBag({ pen, low, gold }, 2, {})
	assert(better and #weak == 0) -- a free slot: nothing is weak yet
	better, weak = sortBag({ pen, low, gold }, 1, {})
	assert(not better and #weak == 2)
end

local bagDirty = true
local function watchBag(bag)
	if bag:IsA("Backpack") then
		bagDirty = true
		table.insert(conns, bag.ChildAdded:Connect(function()
			bagDirty = true
		end))
	end
end
table.insert(conns, player.ChildAdded:Connect(watchBag)) -- a respawn brings a new Backpack
for _, child in player:GetChildren() do
	watchBag(child)
end
table.insert(conns, player:GetAttributeChangedSignal("PenMax"):Connect(function()
	bagDirty = true
end))
listen("SellData")
listen("EggEvent")

local function bagPass()
	if not (bagDirty and (on.Equip or on.Sell) and ready("bag")) then
		return
	end
	rest("bag", BAG_EVERY)
	local rows = ask("SellList", "SellData", 3)
	if type(rows) ~= "table" then
		return
	end
	bagDirty = false
	local better, weak = sortBag(rows, num("PenMax"), keep)
	if better and on.Equip then
		local before = num("IncomePerSecond")
		Net.PenAction:FireServer("EquipBest")
		task.wait(1.2)
		print(("[assassins] equip best: $%s/s -> $%s/s"):format(fmt(before), fmt(num("IncomePerSecond"))))
		bagDirty = true -- what counts as weak has just changed
		return
	end
	-- With Equip off a better animal may sit in the bag: it is never in `weak`, so selling stays safe.
	if on.Sell and #weak > 0 then
		local batch = table.move(weak, 1, math.min(#weak, 200), 1, {}) -- the server's cap per call
		reply.EggEvent = nil
		Net.SellItems:FireServer(batch)
		local info
		waitFor(3, function()
			local r = reply.EggEvent
			info = r and r[1] == "Sold" and r[2] or nil
			return info ~= nil
		end)
		if info then
			stats.sold += tonumber(info.N) or #batch
			note(("sold %d weak animals"):format(tonumber(info.N) or #batch))
			print(("[assassins] sold %s weak animals for $%s"):format(tostring(info.N), fmt(info.M)))
		else
			rest("bag")
			bagDirty = true
			warn(("[assassins] selling %d animals was not confirmed"):format(#batch))
		end
	end
end

-- claims ---------------------------------------------------------------------
local function claimPass()
	Net.IndexAction:FireServer("Refresh") -- New species needs it too, so it runs whatever is ticked
	if on.Index and waitFor(2, function()
		return indexKnown
	end) then
		task.wait(0.5)
		for _, zone in IndexConfig.Sections do
			local key = "index" .. tostring(zone.Id)
			if zone.Id ~= "ChristmasPrism" and not claimed[zone.Id] and IndexConfig.Complete(zone, found) and ready(key) then
				rest(key)
				ask("IndexAction", "IndexState", 2, "ClaimArea", zone.Id)
				print(("[assassins] index zone %s: %s"):format(tostring(zone.Id), claimed[zone.Id] and "claimed" or "refused"))
			end
		end
	end
	if on.Bounties then
		ask("QuestAction", "QuestState", 2, "Sync")
		if bounties.Unlocked and not bounties.Met then -- the talk that starts the list, once ever
			Net.QuestAction:FireServer("Met")
		end
	end
end

task.spawn(function()
	local nextClaims = 0
	while running do
		for name, pass in { money = moneyPass, bag = bagPass } do
			local ok, err = pcall(pass)
			if not ok then
				warn("[assassins] " .. name .. " pass threw:", err)
			end
		end
		if os.clock() >= nextClaims then
			nextClaims = os.clock() + CLAIM_EVERY
			local ok, err = pcall(claimPass)
			if not ok then
				warn("[assassins] claim pass threw:", err)
			end
		end
		task.wait(BUY_EVERY)
	end
end)

-- anti-AFK: the game's own timer only hears real input events, so press a key nothing is bound to
task.spawn(function()
	local VirtualInput = game:GetService("VirtualInputManager")
	while running do
		local ok, err = pcall(function()
			VirtualInput:SendKeyEvent(true, Enum.KeyCode.F13, false, game)
			task.wait(0.1)
			VirtualInput:SendKeyEvent(false, Enum.KeyCode.F13, false, game)
		end)
		if not ok then
			warn("[assassins] anti-AFK key failed:", err)
		end
		local t0 = os.clock()
		while running and os.clock() - t0 < AFK_EVERY do
			task.wait(1)
		end
	end
end)

-- watchdog: a parked farm thread cannot report itself
task.spawn(function()
	while running do
		task.wait(5)
		if mark ~= "idle" and os.clock() - markAt > HOME_MAX + 5 then
			warn(("[assassins] stuck %ds at: %s"):format(math.floor(os.clock() - markAt), mark))
			task.wait(15)
		end
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Assassins for Animals", statusBar = true })
if not Window then
	running = false
	for _, c in conns do
		c:Disconnect()
	end
	return -- panel_obsidian.lua already said why
end

local function toggle(box, idx, text, tip, default)
	on[idx] = default or false -- Default does not fire the Callback
	box:AddToggle(idx, {
		Text = text,
		Tooltip = tip,
		Default = default or false,
		Callback = function(state)
			on[idx] = state
			if idx == "Train" and not state then
				Net.TrainAction:FireServer("Leave")
			elseif idx == "Equip" or idx == "Sell" then
				bagDirty = true
			end
		end,
	})
end

local Tab = Window:AddTab("Main", "sword")
local Farm = Tab:AddLeftGroupbox("Farm", "sword")
toggle(Farm, "Catch", "Auto catch", "Strikes the richest animal in reach and comes straight home, reveal hidden. The game allows 8 strikes a minute.")
toggle(Farm, "Train", "Auto train", "Hits your dummy whenever no strike is due, and pops the bubbles.")
toggle(Farm, "New", "New species first", "Goes for animals missing from your index before richer ones. Their reveal takes 7-10s instead of 3s.", true)

local Claims = Tab:AddLeftGroupbox("Claims", "gift")
toggle(Claims, "Index", "Index rewards", "Claims a zone's reward once every animal in it is found.")
toggle(Claims, "Offline", "Offline cash", "Teleports to your pen and collects what it earned while you were away.")
toggle(Claims, "Bounties", "Daily bounties", "Teleports to the board and claims finished bounties. Opens at zone " .. QuestConfig.UnlockStage .. ".")

local Animals = Tab:AddRightGroupbox("Animals", "paw-print")
toggle(Animals, "Equip", "Equip best", "Puts your best earners in the pen whenever the backpack has a better one.")
toggle(Animals, "Sell", "Sell weak animals", "With the pen full, sells what earns less than your weakest pen animal. Cannot be undone.")
local function ticked(picked) -- a Multi dropdown hands over a map; a saved config can hand over a list
	local set = {}
	for k, v in picked do
		if type(k) == "number" then
			set[v] = true
		elseif v then
			set[k] = true
		end
	end
	return set
end
assert(ticked({ "a" }).a and ticked({ b = true }).b and not ticked({ c = false }).c)
local KINDS = { MUTATIONS, BIG, MYSTERY }
for _, kind in KINDS do
	keep[kind] = true
end
Animals:AddDropdown("Keep", {
	Text = "永不卖",
	Tooltip = "大尺寸代表倍率" .. BIG_SIZE .. " and up.",
	Values = KINDS,
	Default = KINDS,
	Multi = true,
	Callback = function(picked)
		local set = ticked(picked)
		table.clear(keep)
		for kind in set do
			keep[kind] = true
		end
		bagDirty = true
	end,
})

local Buy = Tab:AddRightGroupbox("Buy", "shopping-cart")
toggle(Buy, "BuyDummy", "Training dummies", "The next dummy as soon as you can pay. More range per hit.")
toggle(Buy, "BuySword", "Swords", "The next sword, equipped right away. Teleports to the shop.")
toggle(Buy, "BuyPen", "Pen slots", "The next pen level, +2 slots.")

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
		{ "Range", fmt(num("Range")) },
		{ "Income", "$" .. fmt(num("IncomePerSecond")) .. "/s" },
		{ "Caught", ("%d (%d new)"):format(stats.catches, stats.fresh) },
		{ "Sold", tostring(stats.sold) },
		{ "Now", nowNote },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("AssassinsForAnimals", {})

-- close ----------------------------------------------------------------------
local function stopAll()
	if not running then
		return
	end
	running = false
	table.clear(on)
	unpin()
	for _, c in conns do
		c:Disconnect()
	end
	table.clear(conns)
	if isTraining() then
		Net.TrainAction:FireServer("Leave")
	end
	muteFilm(false)
	-- Mid-trip the server still holds you on the field, and the film that would bring you back was muted.
	if player:GetAttribute("FieldMode") ~= nil then
		moveTo(STRIP)
		task.spawn(function()
			for _ = 1, 20 do
				if player:GetAttribute("FieldMode") == nil then
					break
				end
				Net[player:GetAttribute("FieldMode") == "Reveal" and "FieldHome" or "FieldLeave"]:FireServer()
				task.wait(0.6)
				if getgenv().assassinsAnimalsStop then
					break -- a new copy is running, and this would throw it off its own perch
				end
			end
		end)
	end
end

Library:OnUnload(function()
	stopAll()
	getgenv().assassinsAnimalsStop = nil
end)

getgenv().assassinsAnimalsStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().assassinsAnimalsStop = nil
end
