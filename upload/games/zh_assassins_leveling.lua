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

--[[ Assassins Leveling -- hop-run every stage for Wins, train on the best zone, buy blades and auras (120731410233153)

     WIN     : the game's win pad pays Wins by stage (3 worlds, 48 stages, up to 22.8B x2 for the last). The server wants every
               stage cleared in order, and the mobs are CLIENT clones, so a clear is a Humanoid at 0 Health: the script sets it,
               the game's own controller reports Limpio(stage, true), and a hop of 40 studs every 0.15s down the stage lane
               clears the lot in about 6s. At the last pad the game pays and the server sends you back to the hub. World 1
               stage 18 = 500k per run, World 2 stage 33 = 250M, World 3 stage 48 = 22.8B (all x2). Always the top world you
               have unlocked (Mundo "viajar" from the portal zone; a world opens by clearing the last stage of the one before).
     TRAIN   : the best AFK zone your rebirths open (x1.5 at 0, x3 at 2, x5 at 5, x8 at 9, x11 at 14, World 2 x12 at 14 ...).
               The server pays Strength for standing on it, so the script just hops onto it and stays.
     TAP     : Click:FireServer() at 5 a second. The server caps it there: 5/s tripled a zone's Strength, 10 and 20 a second
               paid the same.
     BLADES  : the next blade by Wins, pressed on its pad (hop next to it, fireproximityprompt, confirm on Daga_N). It
               equips itself. Blades 1-13 sit in World 1's hub, 14-26 in World 2's, 27-39 in World 3's.
     AURAS   : Aura_Equip(id) BUYS an aura you can afford (reqWins is the price) and equips it; the script buys the best
               multiplier it can pay for and keeps the best one equipped.
     QUESTS  : Misiones "pedir" lists them; every one with progress >= goal is claimed ("reclamar", tab, index), plus the
               all-done bonus.
     ITEMS   : pick the stat to maximise (strength, damage, crit, crit damage, health, speed, trophies): the script clears
               the slots and equips the owned items with the highest percentage for it ("limpiar" + "equipar" id). "Game's
               best" leaves it to the game's own "mejores".
     REBIRTH : Rebirth the moment the level meets RebirthMeta. Probed: Strength drops (297M -> 12M) and the level with it;
               Wins, blades and auras stay; MultRebirth +1 and the zone row after it opens.

     World 4 (stages 49-63) exists but the server stopped crediting Limpio at stage 52 with 1.4e19 Strength (51, recommended
     1.1e21, was credited; 52, 1.7e21, was not; 20s lingering changed nothing). A run that hops the whole lane and ends short of
     the last stage parks that world until Strength doubles and runs the world below (World 3: +22.8B in 7s). The Strength
     rule itself is a guess: the server side is not visible.

     Probed and dead: Limpio or WinPadToque fired from the lobby or from afar (silent); standing on a win pad without the
     stage clears (silent, 80s); Click above 5/s (no gain). Not wired (Robux): the x2 win pads, Aura_BuyRobux, the skip
     products, Offline x2.

     Hops: 40 studs/0.15s chains held in all three worlds with no revert and no kick (the lobby also took single hops of
     80). Slash per Click kicked a 300-stud one, so legs stay at 40.

     RightControl opens / closes the panel. Stop: getgenv().assassinsLevelingStop() ]]

-- config ---------------------------------------------------------------------
local HOP_STEP = 40 -- studs per hop in a win run. Held for 18/33/48 stages at 0.15s; raise only after a clean run
local HOP_GAP = 0.15 -- seconds between win-run hops; the mobs need a beat to spawn and die before the barrier
local LEG = 40 -- longest single hop outside a run (portal, blade pad, zone). Lobby hops of 80 held; 300 is a kick elsewhere
local LEG_GAP = 0.12
local TAP_GAP = 0.19 -- the server takes 5 clicks a second; faster pays nothing
local RUN_MAX_HOPS = 140 -- a run that is not paid by then gave up (a lane is under 80 hops)
local RUN_TIMEOUT = 60
local SPEND_EVERY = 3 -- aura and rebirth beat
local CLAIM_EVERY = 20 -- quest beat
local ITEMS_EVERY = 30
local ZONE_CHECK = 1
local PARK = 60 -- a blade or aura that was refused is left alone this long
local STUCK_AFTER = 40

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local VirtualUser = game:GetService("VirtualUser")
local player = Players.LocalPlayer

if getgenv and getgenv().assassinsLevelingStop then
	getgenv().assassinsLevelingStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[assassins]", ...)
end

local seen = {}
local function first(name, ...) -- one console line per unproven branch
	if not seen[name] then
		seen[name] = true
		log(name, ...)
	end
end

-- The panel strip is drained from a Heartbeat, which the engine calls with our own identity.
local pending, lastSaid = {}, nil
local function say(msg)
	pending.now = msg
	if msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

-- breadcrumb: the watchdog thread (separate, so a parked director can still be reported)
local mark, markAt = "idle", os.clock()
local function step(s)
	mark, markAt = s, os.clock()
end

-- game -----------------------------------------------------------------------
local Remotes = ReplicatedStorage:WaitForChild("Remotes", 15)
local Shared = ReplicatedStorage:WaitForChild("Shared", 15)
local function req(name)
	local m = Shared and Shared:WaitForChild(name, 15)
	local ok, v = pcall(require, m)
	return ok and v or nil
end
local Mundos, Armas, AuraData, Areas, Objetos, Pases = req("Mundos"), req("Armas"), req("AuraData"), req("Areas"), req("Objetos"), req("Pases")
if not (Remotes and Mundos and Armas and AuraData and Areas and Objetos and Pases) then
	warn("[assassins] the game's modules did not load")
	return
end
local R = {}
for _, name in ipairs({ "Click", "Rebirth", "Mundo", "Misiones", "Objetos", "Aura_Equip" }) do
	R[name] = Remotes:WaitForChild(name, 10)
end

local SUFFIX = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }
local function fmt(n)
	n = tonumber(n) or 0
	local i = 1
	while n >= 1000 and i < #SUFFIX do
		n /= 1000
		i += 1
	end
	return ("%.3g"):format(n) .. SUFFIX[i]
end
assert(fmt(25000) == "25K" and fmt(1500) == "1.5K" and fmt(260e9) == "260B" and fmt(100) == "100", "fmt")

local function attr(name, default)
	return tonumber(player:GetAttribute(name)) or default
end
local function wins()
	return attr("Wins", 0)
end
local function worldNow()
	return attr("Mundo", 1)
end
-- A world whose run stalled short of its last stage (the server stopped taking Limpio: World 4 at stage 52 with 1.4e19
-- Strength) is left alone until Strength has grown by WORLD_RETRY, and the run goes to the next world down.
local WORLD_RETRY = 2
local worldCap = {} -- [world] = Strength it stalled at
local function topWorld()
	local fuerza = attr("Fuerza", 0)
	for w = math.min(attr("MundoMax", 1), #Mundos.LISTA), 2, -1 do
		if not (worldCap[w] and fuerza < worldCap[w] * WORLD_RETRY) then
			return w
		end
	end
	return 1
end

-- state ----------------------------------------------------------------------
local dead, gen = false, 0
local winOn, trainOn, tapOn, bladesOn, aurasOn, questsOn, itemsOn, rebirthOn = false, false, false, false, false, false, false, false
local itemStat = "Auto"
local conns = {} -- RBXScriptConnections, disconnected on unload
local tokens = {} -- side-loop generation tokens; clearing the table ends the loops
local parked = {} -- [key] = os.clock() it may be tried again
local stats = { runs = 0, won = 0, blades = 0, auras = 0, rebirths = 0, claims = 0 }
local lastRun = 0

local function isParked(key)
	return (parked[key] or 0) > os.clock()
end

local function waitFor(cond, secs)
	local t = os.clock()
	while not cond() and os.clock() - t < secs do
		task.wait(0.1)
	end
	return cond()
end

-- movement: hops, legs only (see header) -----------------------------------------
local function character()
	local ch = player.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	local root = ch and ch:FindFirstChild("HumanoidRootPart")
	if hum and root and hum.Health > 0 then
		return hum, root
	end
	return nil, nil
end

-- true when we ended within 8 studs of pos
local function hopTo(pos)
	local _, root = character()
	if not root then
		return false
	end
	local from = root.Position
	local n = math.max(1, math.ceil((from - pos).Magnitude / LEG))
	for i = 1, n do
		local _, r = character()
		if not r then
			return false
		end
		r.CFrame = CFrame.new(from:Lerp(pos, i / n))
		r.AssemblyLinearVelocity = Vector3.zero
		task.wait(LEG_GAP)
	end
	task.wait(0.15)
	local _, r = character()
	return r ~= nil and (r.Position - pos).Magnitude < 8
end

-- the portal's own zone part: standing in it is what lets "viajar" through
local function portalPart()
	local _, root = character()
	if not root then
		return nil
	end
	local best, bd
	for _, p in ipairs(CollectionService:GetTagged("PortalMundo")) do
		local zp = p:FindFirstChild("ZonaPortal")
		local part = zp and zp:FindFirstChildWhichIsA("BasePart", true)
		if part then
			local d = (part.Position - root.Position).Magnitude
			if not bd or d < bd then
				best, bd = part, d
			end
		end
	end
	return best
end

local function lobby()
	return player:GetAttribute("EnLobby") == true
end
local backToHub -- defined with the win run, which owns the lane lookup

-- Every errand starts in the hub (the portal, the blade pads and the zones are all there): a run that was cut short
-- (a toggle restarts the director) leaves us mid-lane, where none of them is streamed in.
local function ensureWorld(w, alive)
	if not lobby() then
		backToHub(worldNow(), alive or function()
			return not dead
		end)
	end
	if worldNow() == w then
		return true
	end
	if attr("MundoMax", 1) < w then
		return false
	end
	for _ = 1, 3 do
		step("travel to world " .. w)
		local part = portalPart()
		if part and hopTo(part.Position + Vector3.new(0, 3, 0)) then
			task.wait(0.8)
			pcall(R.Mundo.FireServer, R.Mundo, "viajar", w)
			if waitFor(function()
				return worldNow() == w
			end, 6) then
				task.wait(2.5) -- the fade, then the hub streams in
				return true
			end
		end
		task.wait(1)
	end
	return false
end

-- win run --------------------------------------------------------------------
-- the lane is the first stage's arena z plus 9 (the pads sit 16 off the centre, so z+9 passes beside them), floor y plus 4.9
local function laneOf(w)
	local info = Mundos.get(w) -- any streamed arena of this world will do: every stage of a world sits on one line
	for _, p in ipairs(CollectionService:GetTagged("ArenaPieza")) do
		local s = p:GetAttribute("Stage")
		if s and s >= info.primero and s <= info.ultimo and p:GetAttribute("Pieza") == "arena" then
			return p.Position.Z + 9, p.Position.Y + 4.9
		end
	end
	return nil, nil
end

local function findPad(w, stage)
	local root = Mundos.raiz(w)
	local st = root and root:FindFirstChild("STAGES")
	if not st then
		return nil
	end
	local name = ("Stage%02d_WinPad"):format(stage)
	for _, d in ipairs(st:GetDescendants()) do
		if d.Name == name and d:IsA("Model") then
			return d:FindFirstChild("Touch")
		end
	end
	return nil
end

-- clones live in workspace._MobsLocal on OUR client; at 0 Health the game's own controller opens the barrier and reports Limpio
local function killMobs()
	local f = workspace:FindFirstChild("_MobsLocal")
	if not f then
		return
	end
	for _, h in ipairs(f:GetDescendants()) do
		if h:IsA("Humanoid") and h.Health > 0 then
			h.Health = 0
		end
	end
end

-- a run that did not get paid leaves us mid-lane with LimpioHasta set; hopping back west to the hub resets it
function backToHub(w, alive)
	local lane, y = laneOf(w)
	local _, root = character()
	if not (root and lane) then
		return
	end
	local x = root.Position.X
	while alive() and not lobby() and x > -40 do
		x = math.max(x - HOP_STEP, -36)
		local _, r = character()
		if not r then
			return
		end
		r.CFrame = CFrame.new(x, y, lane)
		task.wait(HOP_GAP)
	end
	task.wait(1)
end

local function winRun(w, alive)
	local info = Mundos.get(w)
	local top = info.ultimo
	local lane, y = laneOf(w)
	if not lane then
		return false, "lane not streamed"
	end
	local _, root = character()
	if not root then
		return false, "no character"
	end
	if not lobby() then
		backToHub(w, alive)
	end
	step(("win run %d / start"):format(w))
	local con = RunService.Heartbeat:Connect(killMobs)
	local w0, t0 = wins(), os.clock()
	local x, started, back, hops, pad, nextSearch = root.Position.X, false, 0, 0, nil, 0
	local paid, why = false, "timeout"
	local ok, err = pcall(function()
		while alive() and os.clock() - t0 < RUN_TIMEOUT and hops < RUN_MAX_HOPS do
			local _, r = character()
			if not r then
				why = "no character"
				return
			end
			if not pad and os.clock() >= nextSearch then
				pad = findPad(w, top)
				nextSearch = os.clock() + 0.4
			end
			local tx, tz
			if pad and pad.Position.X - x < 25 then
				tx, tz = pad.Position.X, pad.Position.Z
			else
				tx, tz = math.min(x + HOP_STEP, pad and (pad.Position.X - 15) or math.huge), lane
			end
			local tgt = Vector3.new(tx, y, tz)
			r.CFrame = CFrame.new(tgt)
			r.AssemblyLinearVelocity = Vector3.zero
			hops += 1
			step(("win run %d / hop %d x=%d lim=%s"):format(w, hops, tx, tostring(player:GetAttribute("LimpioHasta"))))
			task.wait(HOP_GAP)
			if not lobby() then
				started = true
			end
			if started and lobby() then
				paid = true -- the pad paid and the server sent us back to the hub
				return
			end
			local _, r2 = character()
			if not r2 then
				why = "no character"
				return
			end
			if r2.Position.X < tgt.X - 25 then -- pulled backward by more than a barrier bump
				-- the pad's payout sends us to the hub a beat before EnLobby flips: that is a win, not a pull-back
				if started and waitFor(lobby, 1.5) then
					paid = true
					return
				end
				back += 1
				first("run pulled back", ("wanted x=%.0f got x=%.0f"):format(tgt.X, r2.Position.X))
				if back >= 3 then
					why = "pulled back 3 times"
					return
				end
				x = r2.Position.X
			else
				x = math.max(tx, r2.Position.X)
			end
		end
	end)
	con:Disconnect()
	if not ok then
		first("win run error " .. tostring(err), err)
		why = tostring(err)
	end
	if paid then
		task.wait(0.4)
		local got = wins() - w0
		stats.runs += 1
		stats.won += got
		lastRun = os.clock() - t0
		say(("run %d: +%s Wins in %.1fs (world %d, stage %d)"):format(stats.runs, fmt(got), lastRun, w, top))
		first("run paid", "world", w, "stage", top, "hops", hops, "wins", got)
		return true
	end
	local lim = attr("LimpioHasta", 0)
	log("run not paid", why, "world", w, "hops", hops, "limpio", lim)
	if why == "timeout" and w > 1 and lim < top then -- hopped the whole lane and the server stopped crediting stages
		worldCap[w] = attr("Fuerza", 0)
		say(("world %d stalls at stage %d: running world %d until Strength doubles"):format(w, lim + 1, topWorld()))
	end
	backToHub(w, alive)
	return false, why
end

-- blades ---------------------------------------------------------------------
local function nextBlade()
	local n = Armas.siguiente(player)
	if not n then
		return nil, math.huge, 0
	end
	return n, Armas.precio(n), Armas.mundo(n)
end

local function bladePad(n)
	local pads = workspace:FindFirstChild("PADS")
	pads = pads and pads:FindFirstChild("Pads")
	if not pads then
		return nil
	end
	for _, p in ipairs(pads:GetChildren()) do
		if p:GetAttribute("Index") == n then
			local led = p:FindFirstChild("Led")
			local eq = led and led:FindFirstChild("Equipar")
			local prompt = eq and eq:FindFirstChild("Prompt")
			if prompt then
				return led, prompt
			end
		end
	end
	return nil
end

local function errandBlade(n, w, alive)
	local key = "blade" .. n
	step("blade " .. n .. " / world")
	if not ensureWorld(w, alive) then
		parked[key] = os.clock() + PARK
		first("blade world refused", n, w)
		return
	end
	local led, prompt
	waitFor(function()
		led, prompt = bladePad(n)
		return led ~= nil or not alive()
	end, 4)
	if not led then -- the pads stream with the hub: go to its spawn and look again
		local spawn = Mundos.losaSpawn(w)
		if spawn then
			hopTo(spawn.Position + Vector3.new(0, 4, 0))
		end
		waitFor(function()
			led, prompt = bladePad(n)
			return led ~= nil or not alive()
		end, 4)
	end
	if not led then
		parked[key] = os.clock() + PARK
		first("blade pad not found", n, w)
		return
	end
	step("blade " .. n .. " / hop")
	if not hopTo(led.Position + Vector3.new(0, 3, 4)) then
		parked[key] = os.clock() + PARK
		first("blade hop failed", n)
		return
	end
	prompt.RequiresLineOfSight = false
	step("blade " .. n .. " / press")
	local owned = function()
		return player:GetAttribute("Daga_" .. n) == true
	end
	local t = os.clock()
	while not owned() and os.clock() - t < 3 and alive() do
		pcall(fireproximityprompt, prompt)
		task.wait(0.15)
	end
	if owned() then
		stats.blades += 1
		say(("bought blade %d (%s Wins)"):format(n, fmt(Armas.precio(n))))
	else
		parked[key] = os.clock() + PARK
		first("blade refused", n, "wins", wins(), "price", Armas.precio(n))
	end
end

-- auras ----------------------------------------------------------------------
local function auraBody()
	local owned = player:GetAttribute("OwnedAuras") or 0
	local cur = attr("AuraMult", 1)
	local have = wins()
	local buy, buyMult
	local bestOwned, bestOwnedMult
	for id, a in pairs(AuraData.Auras) do
		local isOwned = AuraData.hasAura(owned, id) or a.reqWins == 0
		if isOwned then
			if not bestOwnedMult or a.mult > bestOwnedMult then
				bestOwned, bestOwnedMult = id, a.mult
			end
		elseif not a.exclusiva and not a.soloRegalo and a.reqWins < math.huge and a.reqWins <= have and a.mult > (buyMult or cur) and not isParked("aura" .. id) then
			buy, buyMult = id, a.mult
		end
	end
	if buy then
		step("aura " .. buy)
		pcall(R.Aura_Equip.FireServer, R.Aura_Equip, buy) -- buys and equips; never Aura_BuyRobux
		if waitFor(function()
			return AuraData.hasAura(player:GetAttribute("OwnedAuras") or 0, buy)
		end, 2.5) then
			stats.auras += 1
			say(("bought aura %s (x%s)"):format(buy, tostring(buyMult)))
		else
			parked["aura" .. buy] = os.clock() + PARK
			first("aura refused", buy, "wins", have, "price", AuraData.Auras[buy].reqWins)
		end
	elseif bestOwned and bestOwnedMult > cur then
		pcall(R.Aura_Equip.FireServer, R.Aura_Equip, bestOwned) -- an owned one is only equipped
	end
end

-- the cheapest thing still ahead (blade or aura), what Wins have to reach before TRAIN may take over
local function needWins()
	local need = math.huge
	if bladesOn then
		local n, price, w = nextBlade()
		if n and not isParked("blade" .. n) and attr("MundoMax", 1) >= w then
			need = math.min(need, price)
		end
	end
	if aurasOn then
		local owned, cur = player:GetAttribute("OwnedAuras") or 0, attr("AuraMult", 1)
		for id, a in pairs(AuraData.Auras) do
			if not AuraData.hasAura(owned, id) and not a.exclusiva and not a.soloRegalo and a.reqWins < math.huge and a.mult > cur and not isParked("aura" .. id) then
				need = math.min(need, a.reqWins)
			end
		end
	end
	return need
end

-- rebirth --------------------------------------------------------------------
local function rebirthBody()
	if attr("Nivel", 0) >= attr("RebirthMeta", math.huge) then
		step("rebirth")
		local before = attr("Rebirths", 0)
		pcall(R.Rebirth.FireServer, R.Rebirth)
		if waitFor(function()
			return attr("Rebirths", 0) > before
		end, 4) then
			stats.rebirths += attr("Rebirths", 0) - before
			say(("rebirthed to %d"):format(attr("Rebirths", 0)))
		else
			first("rebirth refused", "nivel", attr("Nivel", 0), "meta", attr("RebirthMeta", 0))
		end
	end
end

-- quests ---------------------------------------------------------------------
local questState
table.insert(conns, R.Misiones.OnClientEvent:Connect(function(kind, data)
	if kind == "estado" then
		questState = data
	end
end))

local function questBody()
	step("quests")
	questState = nil
	pcall(R.Misiones.FireServer, R.Misiones, "pedir")
	if not waitFor(function()
		return questState ~= nil
	end, 3) then
		first("quests: no estado")
		return
	end
	local st = questState
	for _, tab in ipairs({ "d", "s" }) do
		for i, q in ipairs(st[tab] or {}) do
			if not q.c and q.p >= q.meta then
				pcall(R.Misiones.FireServer, R.Misiones, "reclamar", tab, i)
				stats.claims += 1
				first("quest claimed", tab, i, q.k)
				task.wait(0.5)
			end
		end
	end
	if st.todas and not st.bonusCobrado then
		pcall(R.Misiones.FireServer, R.Misiones, "reclamar", "b", nil)
		stats.claims += 1
		first("quest bonus claimed")
	end
end

-- items ----------------------------------------------------------------------
-- The owned items with the highest percentage for `stat` first, then the best of the rest to fill what is left.
local function pickItems(list, inv, stat, slots)
	local chosen, used = {}, {}
	local function take(pred)
		local c = {}
		for _, it in ipairs(list) do
			if (inv[tostring(it.id)] or inv[it.id]) and not used[it.id] and pred(it) then
				c[#c + 1] = it
			end
		end
		table.sort(c, function(a, b)
			if a.valor ~= b.valor then
				return a.valor > b.valor
			end
			return a.id < b.id
		end)
		for _, it in ipairs(c) do
			if #chosen < slots then
				chosen[#chosen + 1] = it.id
				used[it.id] = true
			end
		end
	end
	take(function(it)
		return it.stat == stat
	end)
	take(function()
		return true
	end)
	return chosen
end
do
	local list = { { id = 1, stat = "a", valor = 3 }, { id = 2, stat = "b", valor = 9 }, { id = 3, stat = "a", valor = 5 } }
	local inv = { ["1"] = 1, ["2"] = 1, ["3"] = 1 }
	local p = pickItems(list, inv, "a", 2)
	assert(p[1] == 3 and p[2] == 1 and #p == 2, "pickItems stat first")
	p = pickItems(list, inv, "a", 3)
	assert(p[1] == 3 and p[2] == 1 and p[3] == 2, "pickItems fills with the rest")
	assert(#pickItems(list, { [2] = 1 }, "a", 3) == 1, "pickItems numeric keys, nothing of the stat")
end

local STAT_OF = { -- dropdown text -> the stat key in Shared.Objetos
	["Strength"] = "strength",
	["Damage"] = "damage",
	["Crit chance"] = "crit",
	["Crit damage"] = "critdamage",
	["Health"] = "health",
	["Speed"] = "speed",
	["Trophies"] = "trophies",
}

local itemState
table.insert(conns, R.Objetos.OnClientEvent:Connect(function(kind, data)
	if kind == "estado" then
		itemState = data
	end
end))

local function itemsBody()
	if itemStat == "Auto" then
		pcall(R.Objetos.FireServer, R.Objetos, "mejores", nil) -- the game's own pick
		return
	end
	step("items")
	itemState = nil
	pcall(R.Objetos.FireServer, R.Objetos, "pedir")
	if not waitFor(function()
		return itemState ~= nil
	end, 3) then
		first("items: no estado")
		return
	end
	local slots = 0
	for i = 1, Objetos.ESPACIOS + Objetos.ESPACIOS_PASE do
		if Pases.casillaObjeto(player, i) then
			slots += 1
		end
	end
	local want = pickItems(Objetos.LISTA, itemState.inv or {}, STAT_OF[itemStat] or itemStat, slots)
	local have = {}
	for _, id in ipairs(itemState.eq or {}) do
		if id ~= 0 then
			have[#have + 1] = id
		end
	end
	local a, b = table.clone(want), table.clone(have)
	table.sort(a)
	table.sort(b)
	if table.concat(a, ",") == table.concat(b, ",") then
		return
	end
	pcall(R.Objetos.FireServer, R.Objetos, "limpiar", nil)
	task.wait(0.5)
	for _, id in ipairs(want) do
		pcall(R.Objetos.FireServer, R.Objetos, "equipar", id)
		task.wait(0.5)
	end
	say(("items for %s: %s"):format(itemStat, table.concat(want, ",")))
end

-- training -------------------------------------------------------------------
local function bestZone()
	local reb = attr("Rebirths", 0)
	local best
	for _, a in ipairs(Areas.LISTA) do
		if Areas.abierta(player, a, reb) and (not best or a.mult > best.mult) then
			best = a
		end
	end
	return best
end

local function trainStep(alive)
	local a = bestZone()
	if not a then
		return
	end
	local w = a.mundo or 1
	step("train / world " .. w)
	if not ensureWorld(w, alive) then
		first("train world refused", a.nombre, w)
		task.wait(2)
		return
	end
	local suelo
	waitFor(function()
		suelo = Areas.suelo(a)
		return suelo ~= nil or not alive()
	end, 4)
	if not suelo then
		first("zone not streamed", a.nombre)
		task.wait(1)
		return
	end
	local _, root = character()
	if not root then
		return
	end
	local stand = suelo.Position + Vector3.new(0, suelo.Size.Y / 2 + 3, 0)
	if player:GetAttribute("Zona") ~= a.nombre or (root.Position - stand).Magnitude > 12 then
		step("train / hop onto " .. a.nombre)
		hopTo(stand)
		if waitFor(function()
			return player:GetAttribute("Zona") == a.nombre
		end, 3) then
			first("on zone", a.nombre, "rebirths", attr("Rebirths", 0))
		else
			first("zone not entered", a.nombre, "at", tostring(root.Position))
		end
	end
	say(("training on %s"):format(a.nombre))
	task.wait(ZONE_CHECK)
end

-- director -------------------------------------------------------------------
local function director(mine)
	local function alive()
		return gen == mine and not dead and (winOn or trainOn or bladesOn)
	end
	local fails = 0
	while alive() do
		local ok, err = pcall(function()
			if bladesOn then
				local n, price, w = nextBlade()
				if n and wins() >= price and attr("MundoMax", 1) >= w and not isParked("blade" .. n) then
					errandBlade(n, w, alive)
					return
				end
			end
			local need = needWins()
			-- both on: Wins until the next blade and aura are paid for, then Strength; nothing left to buy means Strength
			local wantWin = winOn and (not trainOn or (need < math.huge and wins() < need))
			if wantWin then
				local w = topWorld()
				if not ensureWorld(w, alive) then
					first("win world refused", w)
					task.wait(2)
					return
				end
				local done, why = winRun(w, alive)
				if done then
					fails = 0
				else
					fails += 1
					say("run failed: " .. tostring(why))
					task.wait(math.min(10, fails * 2))
				end
			elseif trainOn then
				trainStep(alive)
			else
				step("director / idle")
				task.wait(1)
			end
		end)
		if not ok then
			first("director error " .. tostring(err), err)
			task.wait(2)
		end
		step("director / idle")
		task.wait(0.1)
	end
end

local function refreshDirector()
	gen += 1
	if (winOn or trainOn or bladesOn) and not dead then
		local mine = gen
		task.spawn(director, mine)
	end
end

local function loopFlag(name, flagGet, every, body)
	return function(on)
		if on then
			local token = {} -- a re-toggle inside one beat must not leave the old thread running
			tokens[name] = token
			task.spawn(function()
				while flagGet() and not dead and tokens[name] == token do
					local ok, err = pcall(body)
					if not ok then
						first(name .. " error " .. tostring(err), err)
					end
					task.wait(every)
				end
			end)
		else
			tokens[name] = nil
		end
	end
end

local setTap = loopFlag("tap", function()
	return tapOn
end, TAP_GAP, function()
	pcall(R.Click.FireServer, R.Click)
end)
local setRebirth = loopFlag("rebirth", function()
	return rebirthOn
end, SPEND_EVERY, rebirthBody)
local setAuras = loopFlag("auras", function()
	return aurasOn
end, SPEND_EVERY, auraBody)
local setQuests = loopFlag("quests", function()
	return questsOn
end, CLAIM_EVERY, questBody)
local setItems = loopFlag("items", function()
	return itemsOn
end, ITEMS_EVERY, itemsBody)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Assassins Leveling", statusBar = true })
if not Window then
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "swords")
local Farm = Tab:AddLeftGroupbox("Farm", "swords")
local Spend = Tab:AddRightGroupbox("Spend and claim", "coins")

Farm:AddToggle("Win", {
	Text = "自动获胜",
	Tooltip = "在已解锁最高世界的关卡通道上跳跃奔跑：清掉你这边每个关卡的怪物，踩最后一个踏板拿胜利（世界 3 每次运行最多 22.8B x2），服务器会送回。每次约 6 秒",
	Default = false,
	Callback = function(state)
		winOn = state
		pcall(refreshDirector)
		if not state then
			say("win off")
		end
	end,
})
Farm:AddToggle("Train", {
	Text = "自动训练",
	Tooltip = "站在重生开启的最佳挂机区域并保持在那里（服务器为站在上面支付力量）。同时开启自动获胜时，胜利足够下一把刀剑和光环就训练，否则跑取胜利",
	Default = false,
	Callback = function(state)
		trainOn = state
		pcall(refreshDirector)
		if not state then
			say("train off")
		end
	end,
})
Farm:AddToggle("Tap", {
	Text = "自动点击",
	Tooltip = "每秒点击 5 次，服务器最多计算这么多（探测中使区域力量三倍；每秒 10 和 20 次支付相同）",
	Default = false,
	Callback = function(state)
		tapOn = state
		pcall(setTap, state)
	end,
})
local farmLine = Farm:AddLabel("-", true)

Spend:AddToggle("Rebirth", {
	Text = "自动重生",
	Tooltip = "等级达到游戏要求时立刻重生。减少力量和等级，保留胜利、刀剑和光环，并增加力量倍率和下一区域行",
	Default = false,
	Callback = function(state)
		rebirthOn = state
		pcall(setRebirth, state)
	end,
})
Spend:AddToggle("Blades", {
	Text = "自动购买刀剑",
	Tooltip = "胜利足够支付下一把刀剑时跳到其踏板（需要时前往其世界）并按下。它会自动装备",
	Default = false,
	Callback = function(state)
		bladesOn = state
		pcall(refreshDirector)
	end,
})
Spend:AddToggle("Auras", {
	Text = "自动购买光环",
	Tooltip = "用胜利能支付的最佳倍率光环购买并保持最佳装备。从不按 Robux 按钮",
	Default = false,
	Callback = function(state)
		aurasOn = state
		pcall(setAuras, state)
	end,
})
Spend:AddToggle("Quests", {
	Text = "自动领取任务",
	Tooltip = "领取每个已完成每日和每周任务，以及全部完成奖励。有些奖励会打开宠物或蛋窗口",
	Default = false,
	Callback = function(state)
		questsOn = state
		pcall(setQuests, state)
	end,
})
Spend:AddToggle("Items", {
	Text = "自动装备最佳物品",
	Tooltip = "把物品槽位保持在下方所选属性百分比最高的已有物品上",
	Default = false,
	Callback = function(state)
		itemsOn = state
		pcall(setItems, state)
	end,
})
Spend:AddDropdown("ItemStat", {
	Text = "物品优先级",
	Tooltip = "要最大化的属性。游戏最佳留给游戏自带装备最佳按钮选择",
	Values = { "Game's best", "Strength", "Damage", "Crit chance", "Crit damage", "Health", "Speed", "Trophies" },
	Default = "Game's best",
	Multi = false,
	Callback = function(value)
		if value == "Game's best" then
			itemStat = "Auto"
		elseif value then
			itemStat = value
		end
	end,
})

local note, nextStrip = "idle", 0
local lastW, lastS, lastAt, rateW, rateS = wins(), attr("Fuerza", 0), os.clock(), 0, 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	if pending.now then
		note, pending.now = pending.now, nil
	end
	local now = os.clock()
	if now < nextStrip then
		return
	end
	nextStrip = now + 0.5
	if now - lastAt >= 10 then -- measured rate over the last 10s
		rateW, rateS = (wins() - lastW) / (now - lastAt), (attr("Fuerza", 0) - lastS) / (now - lastAt)
		lastW, lastS, lastAt = wins(), attr("Fuerza", 0), now
	end
	pcall(farmLine.SetText, farmLine, ("world %d, %d runs (last %.1fs), %s Wins won"):format(worldNow(), stats.runs, lastRun, fmt(stats.won)))
	pcall(Window.SetStatus, Window, { -- ponytail: thrown "lacking capability Plugin" when loaded through the bridge; silence, not fix
		{ "Wins", fmt(wins()) },
		{ "Strength", fmt(attr("Fuerza", 0)) },
		{ "Rebirths", attr("Rebirths", 0) },
		{ "Blade", attr("ArmaPad", 1) },
		{ "Aura", "x" .. tostring(attr("AuraMult", 1)) },
		{ "Wins/s", fmt(rateW) },
		{ "Str/s", fmt(rateS) },
		{ "Now", note },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("AssassinsLeveling", {})

table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

-- watchdog: a parked director cannot report itself
task.spawn(function()
	while not dead do
		task.wait(5)
		if (winOn or trainOn or bladesOn) and os.clock() - markAt > STUCK_AFTER and mark ~= "director / idle" then
			warn(("[assassins] stuck %ds at: %s"):format(os.clock() - markAt, mark))
			markAt = os.clock()
		end
	end
end)

-- close ----------------------------------------------------------------------
local function stopAll()
	winOn, trainOn, tapOn, bladesOn, aurasOn, questsOn, itemsOn, rebirthOn = false, false, false, false, false, false, false, false
	gen += 1
	table.clear(tokens) -- the loops compare their own token against this table and end
	dead = true
	-- no server-side state to switch back: the game's own auto-click is not used and nothing is muted
end

Library:OnUnload(function()
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
	stopAll()
	getgenv().assassinsLevelingStop = nil
end)

getgenv().assassinsLevelingStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().assassinsLevelingStop = nil
end
