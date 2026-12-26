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

--[[ Backflip for Eggs -- steal, place, hatch, equip, rebirth, train (88611017452341)

     EGGS    : hops to the best nest egg on any platform, steals it, hops back over the
               Lobby line and the egg is yours ~0.25s later. Nothing walks and the guardian
               never lands (its chase is simulated on OUR client and it reports the catch
               itself). Best = the game's own AnimalConfig.rateOf on the nest's scale and
               mutation, filtered by the rarities ticked.
     PLACE   : puts held eggs on free ground of your plot (placeEgg, ~0.3s apart). The plot takes
               PLOT_MAX_EGGS (20); once it is full nothing is fired and the farm keeps stealing
               into your hands, uncapped, so the best held egg drops in as each one hatches.
     HATCH   : hatchEgg the moment an egg's timer is up, one at a time.
     EQUIP   : fills free plot slots with your best stored animal, then swaps the worst
               placed one for a better stored one (unequipAnimal -> placeAnimal).
     REBIRTH : requestRebirth as soon as cash covers it (pulls the machine's stored cash first).
     UPGRADE : upgradePlot (+1 animal slot, 10 -> 20) as soon as cash covers PlotConfig.upgradeCost.
               With REBIRTH also on, whichever of the two costs less is bought first.
     TRAIN   : stands on the treadmill belt while nothing else needs you, and claims every
               boost the moment it is offered (about 2x for 2.5s).
     CASH    : hops onto the collection machine pad every 15s. Standing on it IS the collect.
     INDEX   : claimAllRewards when a discovered animal has an unclaimed reward (cash + speed).
     SELL    : stored animals of the ticked rarities, held on the sell pad (sellAnimal). Keeps any
               animal Equip would place. Eggs have no sell path at all.

     Probed and dead (do not re-probe):
       enterTreadmill from anywhere   pays 0, the server sends treadmillLeft after 5s
       firetouchinterest on the pad   pays 0, only standing on it collects
       hatchEgg before the timer      refused, silently
       requestSendToPlot while carrying  does nothing
       placeEgg/hatchEgg bursts under ~0.3s  drop the later ones
     Not wired (Robux): requestEggSkip, EGG_SKIP_PRODUCTS, REBIRTH_SKIP_PRODUCTS, speed gamepasses.

     Escape rule: the server refuses the claim when your pace is under
     EGG_CLAIM_PACE_FRACTION x the platform guardian's pace ("Too slow! Escaping that guardian
     needs 65B speed"). Platform 10 refused at 484 speed, 1 / 2 / 5 claimed. The script prefilters
     with SpeedConfig and, when the server refuses anyway, parks that platform and every one above it
     until your speed grows PARK_GAIN times.

     RightControl opens / closes the panel. Stop: getgenv().backflipEggsStop() ]]

-- config ---------------------------------------------------------------------
local SETTLE = 0.3 -- after a hop to a nest, before the press. The server reads where it thinks we are. Raise if presses fire and nothing lands
local LIFT = 3 -- studs above a nest part to land: close enough for the prompt, not inside the mesh
local OPEN_DIST = 30 -- what MaxActivationDistance is forced to before pressing. Finite: math.huge THROWS
local PRESS_WAIT = 0.6 -- per press attempt, wait this long for CarryingEgg. Probed: it lands well inside 0.2s
local CLAIM_TIMEOUT = 2.5 -- after the hop home, CarryingEgg must clear inside this. Probed 0.21 to 0.31s
local GAIN_WAIT = 1.0 -- carry cleared, then the inventory must gain the egg inside this or it was refused
local CARRY_MAX = 2 -- eggs held before the farm pauses so Place can drain them. Raise for fewer, longer batches
local BENCH_SECONDS = 20 -- a nest that would not press (taken by someone else) sits out this long
local PARK_GAIN = 1.5 -- a refused platform reopens when speed has grown by this factor
local PACE_MULT = 1.35 -- the chase multiplier the client gives you. Set 1 if a platform the prefilter allows keeps refusing
local PLACE_EQUIP_WAIT = 1 -- wait for EquipTool to land before placing
local PLACE_CONFIRM = 2 -- the held egg must leave the inventory inside this
local PLACE_FAILS = 2 -- consecutive failed placements before placing backs off FULL_HOLD
local FULL_HOLD = 15 -- placing rests this long after a "no room" the egg count did not predict, or until a hatch
local HATCH_GAP = 0.3 -- between hatchEgg calls; a faster burst drops the later ones
local HATCH_CONFIRM = 1.5
local SELL_GAP = 0.3 -- between sellAnimal calls; the game's own client drops sends under 0.25s
local PARK_AFTER = 1.5 -- the treadmill only takes you back after this long with nothing else moving you
local COLLECT_EVERY = 15
local GRID = 4 -- studs between candidate egg spots
local INSET = 8 -- keep spots this far from the plot ground's edge
local SPOT_CLEAR = 3.5 -- the server wants 2.5 between eggs; a little extra
local RATE_EDGE = 1.01 -- a stored animal must beat the worst placed one by this factor to swap
-- ponytail: no hatch-time cap. Every egg over 60 min is secret, divine or eternal (Manticore 9h,
-- Dragon 12h, Cerberus 24h), so a cap only ever hid the best ones.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().backflipEggsStop then
	getgenv().backflipEggsStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[backflip]", ...)
end

-- The panel strip is drained from a Heartbeat, which the engine calls with our own identity.
-- A loop thread that writes to the window directly throws "lacking capability Plugin" after
-- its first task.wait.
local pending, lastSaid = nil, nil
local placeOn = false -- Auto Place's switch, read by the farm's carry gate
local function say(msg)
	pending = msg
	if msg ~= lastSaid then
		lastSaid = msg
		log(msg) -- the strip only shows the latest; the console keeps the trail
	end
end

-- game -----------------------------------------------------------------------
local Remotes = ReplicatedStorage.Packages.Networker._remotes
local function ev(name)
	return Remotes[name].RemoteEvent
end

local ok, DS, SpeedConfig, AnimalConfig, EggConfig, RebirthConfig, GameConfig, PlotConfig = pcall(function()
	local libs = ReplicatedStorage.Libraries
	return require(ReplicatedStorage.Packages.DataService).client,
		require(libs.SpeedConfig),
		require(libs.AnimalConfig),
		require(libs.EggConfig),
		require(libs.RebirthConfig),
		require(libs.GameConfig),
		require(libs.PlotConfig)
end)
if not ok then
	warn("[backflip] the game's modules did not load:", DS)
	return
end
local Services = nil
pcall(function()
	Services = require(ReplicatedStorage.Libraries.Services)
end)

local function dget(key)
	local good, v = pcall(function()
		return DS:get(key)
	end)
	return good and v or nil
end

local function count(t)
	local n = 0
	for _ in pairs(t or {}) do
		n += 1
	end
	return n
end

local function wait_until(cond, secs)
	local dl = os.clock() + secs
	while os.clock() < dl do
		if cond() then
			return true
		end
		task.wait(0.03)
	end
	return cond() and true or false
end

local function ticked(values)
	local set = {}
	for k, v in pairs(values) do
		if type(v) == "string" then
			set[v] = true -- list form
		elseif v then
			set[k] = true -- map form
		end
	end
	return set
end
assert(ticked({ "a", "b" }).b and ticked({ a = true }).a and not ticked({ a = false }).a, "ticked reads both shapes")

-- world ----------------------------------------------------------------------
local function char()
	return player.Character
end
local function hrp()
	local c = char()
	return c and c:FindFirstChild("HumanoidRootPart")
end
local function hum()
	local c = char()
	return c and c:FindFirstChildOfClass("Humanoid")
end
local function plotModel()
	local id = player:GetAttribute("PlotId")
	local plots = workspace:FindFirstChild("Plots")
	return plots and id and plots:FindFirstChild(tostring(id))
end
local function ground()
	local plot = plotModel()
	local g = plot and plot:FindFirstChild("Plot", true)
	return g and g:IsA("BasePart") and g or nil
end
local function plotHome() -- lobby side of Workspace.Start (z 66.37): the plot is at z ~12
	local g = ground()
	return g and g.CFrame * CFrame.new(0, g.Size.Y / 2 + 3, 0) or nil
end
local function hop(cf)
	local r = hrp()
	if not (r and cf) then
		return false
	end
	r.CFrame = cf
	r.AssemblyLinearVelocity = Vector3.zero
	return true
end
local function carrying()
	return player:GetAttribute("CarryingEgg")
end
local function plotData()
	return dget("plot") or {}
end
local function plotEggs()
	return plotData().eggs or {}
end
local function plotAnimals()
	return plotData().animals or {}
end
local function eggCount()
	return count(dget("inventory")) -- every held egg is a Tool, this is its data twin
end
local fullUntil = 0 -- set by the server's "no room" and by placements that keep failing
-- The game's own placement preview refuses at PLOT_MAX_EGGS, so read the cap instead of learning
-- it from refusals: every refused placeEgg is a toast on screen.
local function plotFull()
	return count(plotEggs()) >= GameConfig.PLOT_MAX_EGGS or os.clock() < fullUntil
end

-- The one character. Loops that move it, or hold a Tool, take this per pass and never per loop.
local busy = false
local function claim(fn)
	if busy then
		return false
	end
	busy = true
	local good, err = pcall(fn)
	busy = false
	if not good then
		warn("[backflip]", err)
	end
	return true
end
local function withChar(fn, alive)
	local dl = os.clock() + 10
	while not claim(fn) do
		if os.clock() > dl or not alive() then
			return false
		end
		task.wait(0.03)
	end
	return true
end

local lastMove = 0 -- last time a job moved us; the treadmill waits PARK_AFTER past it

local function onBelt()
	local good, on = pcall(function()
		return Services.TreadmillClient:isOnTreadmill()
	end)
	return good and on == true
end
-- The client pins us to the belt every frame, so a hop while pinned is undone at once. Jump is
-- how the game itself lets go.
local function leaveBelt()
	if not onBelt() then
		return
	end
	local h = hum()
	if h then
		h.Jump = true
	end
	if not wait_until(function()
		return not onBelt()
	end, 1.5) then
		warn("[backflip] still pinned to the treadmill after jumping")
	end
end
local function enterBelt()
	local plot = plotModel()
	local belt = plot and plot:FindFirstChild("Treadmill")
	if belt and belt:IsA("BasePart") then
		hop(belt.CFrame * CFrame.new(0, belt.Size.Y / 2 + 3, 0))
		wait_until(onBelt, 2)
	end
end

-- The game's own reasons. "Too slow!" is the escape gate; the rest are for the console.
local tooSlowAt = 0
local collectedAt = 0
local notifyConn, collectConn
local function listen()
	notifyConn = ev("UI").OnClientEvent:Connect(function(a, b, text)
		if a == "triggerEffect" and b == "Notification" and type(text) == "string" then
			log("game says:", text)
			if text:find("Too slow") then
				tooSlowAt = os.clock()
			elseif text:find("no room") then
				fullUntil = os.clock() + FULL_HOLD
			end
		end
	end)
	collectConn = ev("PlotAnimals").OnClientEvent:Connect(function(a)
		if a == "collected" then
			collectedAt = os.clock()
		end
	end)
end

-- scoring --------------------------------------------------------------------
local RARITIES = { "common", "uncommon", "rare", "epic", "legendary", "mythic", "cosmic", "secret", "divine", "eternal" } -- Libraries.Rarities, minus admin
local rarityOn = {}
for _, r in ipairs(RARITIES) do
	rarityOn[r] = true
end

local function rateOf(id, scale, mutation, bestOwn)
	local good, r = pcall(AnimalConfig.rateOf, id, scale, bestOwn or 0, mutation or "")
	if good and type(r) == "number" then
		return r
	end
	local a = AnimalConfig.Animals[id]
	return a and (a.cashPerSecond or 0) * (scale or 1) or 0
end

-- Your pace while chased against the platform guardian's, the server's own EGG_CLAIM_PACE_FRACTION
-- rule as far as three probes show. Optimistic on purpose (PACE_MULT): a wrong "yes" costs one
-- refused steal and gets the platform parked, a wrong "no" would silently hide it.
local parked = {} -- platform -> speed at the refusal
local function speedNow()
	return dget("speed") or 0
end
local function claimable(n, speed)
	local p = EggConfig.Platforms[n]
	if not p then
		return false
	end
	local pace = SpeedConfig.walkSpeedFor(speed) * PACE_MULT
	if pace < SpeedConfig.guardianPace(p.guardian) * GameConfig.EGG_CLAIM_PACE_FRACTION then
		return false
	end
	local at = parked[n]
	return not (at and speed < at * PARK_GAIN)
end
do -- the probe's numbers at speed 484: 1, 2 and 5 claimed, 10 was refused
	local s = 484
	if not (claimable(1, s) and claimable(2, s) and claimable(5, s) and not claimable(10, s)) then
		warn("[backflip] the pace rule disagrees with the probe; balance may have changed")
	end
end

local benched = setmetatable({}, { __mode = "k" }) -- nest part -> retry-after

local function nests()
	local out = {}
	local root = workspace:FindFirstChild("EggSpawns")
	if not root then
		return out
	end
	local speed = speedNow()
	local now = os.clock()
	for _, pr in ipairs(root:GetDescendants()) do
		if pr:IsA("ProximityPrompt") and pr.Enabled and pr:GetAttribute("PromptId") == "StealEgg" then
			local part = pr.Parent
			if part and part:IsA("BasePart") and part:GetAttribute("EggState") == "Nest" and (benched[part] or 0) < now then
				local id = part:GetAttribute("EggId")
				local egg = EggConfig.Eggs[id]
				local animal = AnimalConfig.Animals[id]
				local a = part
				while a.Parent and a.Parent ~= root do
					a = a.Parent
				end
				local platform = tonumber(a.Name)
				if egg and animal and platform and rarityOn[animal.rarity] and claimable(platform, speed) then
					out[#out + 1] = {
						prompt = pr,
						part = part,
						platform = platform,
						id = id,
						score = rateOf(id, part:GetAttribute("EggScale"), part:GetAttribute("EggMutation")),
					}
				end
			end
		end
	end
	table.sort(out, function(x, y)
		return x.score > y.score
	end)
	return out
end

-- farm -----------------------------------------------------------------------
local stats = { stolen = 0, refused = 0, placed = 0, hatched = 0, swaps = 0, rebirths = 0, boosts = 0, upgrades = 0, sold = 0 }

local function stealOne(t)
	leaveBelt()
	if carrying() then -- a leftover carry; bank it before anything else
		hop(plotHome())
		wait_until(function()
			return not carrying()
		end, CLAIM_TIMEOUT)
	end
	local before = eggCount()
	local t0 = os.clock()
	if not hop(t.part.CFrame * CFrame.new(0, LIFT, 0)) then
		return "nochar"
	end
	task.wait(SETTLE)
	wait_until(function()
		return not player.GameplayPaused
	end, 3)
	local pr = t.prompt
	pcall(function()
		pr.RequiresLineOfSight = false
		pr.MaxActivationDistance = OPEN_DIST
	end)
	local got = false
	for _, how in ipairs({ "fire", "fire", "hold" }) do
		if how == "fire" then
			pcall(fireproximityprompt, pr)
		else
			pcall(function()
				pr:InputHoldBegin()
				task.wait(pr.HoldDuration + 0.15)
				pr:InputHoldEnd()
			end)
		end
		if wait_until(carrying, PRESS_WAIT) then
			got = true
			break
		end
	end
	if not got then
		hop(plotHome())
		return "nopress"
	end
	hop(plotHome())
	wait_until(function()
		return not carrying()
	end, CLAIM_TIMEOUT)
	if wait_until(function()
		return eggCount() > before
	end, GAIN_WAIT) then
		return "ok"
	end
	return tooSlowAt >= t0 and "slow" or "refused"
end

local function farmStep(alive)
	-- The pause only exists so Place can drain the hands. With Place off, or a full plot, nothing
	-- drains them, so the farm never stops: the hands become the queue, and Place drops the best
	-- of it in as each placed egg hatches.
	local held = eggCount()
	if placeOn and not plotFull() and held >= CARRY_MAX then
		say("holding " .. held .. " eggs, placing them")
		return 0.3
	end
	local list = nests()
	local t = list[1]
	if not t then
		say("no eligible nest (rarity or speed)")
		return 1
	end
	local res
	if not claim(function()
		res = stealOne(t)
	end) then
		return 0.05
	end
	lastMove = os.clock()
	if res == "ok" then
		stats.stolen += 1
		say(("stole %s (p%d) x%d"):format(t.id, t.platform, stats.stolen))
	elseif res == "slow" then
		stats.refused += 1
		local speed = speedNow()
		for p = t.platform, #EggConfig.Platforms do
			parked[p] = speed
		end
		say(("platform %d and up need more speed than %s"):format(t.platform, tostring(math.floor(speed))))
	elseif res == "nopress" or res == "refused" then
		benched[t.part] = os.clock() + BENCH_SECONDS
	end
	return 0.05
end

-- plot -----------------------------------------------------------------------
-- Egg spots are stored as x/z LOCAL to the ground part, so free space can be read straight off
-- the data instead of raycasting the plot.
local function freeSpot()
	local g = ground()
	if not g then
		return nil
	end
	local occupied = {}
	for _, e in pairs(plotEggs()) do
		if e.x and e.z then
			occupied[#occupied + 1] = Vector2.new(e.x, e.z)
		end
	end
	local hx, hz = g.Size.X / 2 - INSET, g.Size.Z / 2 - INSET
	local spots = {}
	for x = -hx, hx, GRID do
		for z = -hz, hz, GRID do
			spots[#spots + 1] = Vector2.new(x, z)
		end
	end
	for i = #spots, 2, -1 do
		local j = math.random(i)
		spots[i], spots[j] = spots[j], spots[i]
	end
	for _, s in ipairs(spots) do
		local free = true
		for _, o in ipairs(occupied) do
			if (o - s).Magnitude < SPOT_CLEAR then
				free = false
				break
			end
		end
		if free then
			return g.CFrame:PointToWorldSpace(Vector3.new(s.X, g.Size.Y / 2, s.Y))
		end
	end
	return nil
end

local function toolsWith(attr)
	local out = {}
	for _, where in ipairs({ player:FindFirstChildOfClass("Backpack"), char() }) do
		if where then
			for _, t in ipairs(where:GetChildren()) do
				if t:IsA("Tool") and t:GetAttribute(attr) then
					out[#out + 1] = t
				end
			end
		end
	end
	return out
end

local function equip(tool)
	local h = hum()
	if not h then
		return false
	end
	pcall(h.EquipTool, h, tool)
	wait_until(function()
		return tool.Parent == char()
	end, PLACE_EQUIP_WAIT)
	task.wait(0.1)
	return tool.Parent == char()
end

local function placeOne(tool)
	local key = tool:GetAttribute("EggKey")
	local spot = freeSpot()
	if not (spot and equip(tool)) then
		return false
	end
	ev("PlotEggs"):FireServer("placeEgg", spot, tool)
	return wait_until(function()
		local inv = dget("inventory")
		return not (inv and inv[key])
	end, PLACE_CONFIRM)
end

local placeFails = 0
local function placeStep(alive)
	if plotFull() then
		return 0.5
	end
	local tools = toolsWith("EggId")
	if #tools == 0 then
		return 0.4
	end
	table.sort(tools, function(a, b) -- best first: the plot may only have room for some
		return rateOf(a:GetAttribute("EggId"), a:GetAttribute("EggScale"), a:GetAttribute("EggMutation"))
			> rateOf(b:GetAttribute("EggId"), b:GetAttribute("EggScale"), b:GetAttribute("EggMutation"))
	end)
	withChar(function()
		for _, tool in ipairs(tools) do
			if not alive() or plotFull() then
				break
			end
			if placeOne(tool) then
				placeFails = 0
				stats.placed += 1
				say("placed " .. tostring(tool:GetAttribute("EggId")))
			else
				placeFails += 1
				if placeFails >= PLACE_FAILS then
					placeFails = 0
					fullUntil = os.clock() + FULL_HOLD
					say(("placing keeps failing with %d/%d on the plot, resting %ds"):format(count(plotEggs()), GameConfig.PLOT_MAX_EGGS, FULL_HOLD))
					break
				end
			end
			task.wait(0.05)
		end
	end, alive)
	return 0.2
end

local hatchBench = {}
local function hatchStep(alive)
	local now = workspace:GetServerTimeNow()
	local ready = {}
	for id, e in pairs(plotEggs()) do
		if type(e.hatchAt) == "number" and e.hatchAt <= now and (hatchBench[id] or 0) < os.clock() then
			ready[#ready + 1] = id
		end
	end
	if #ready == 0 then
		return 0.5
	end
	withChar(function()
		for _, id in ipairs(ready) do
			if not alive() then
				break
			end
			for _ = 1, 2 do
				ev("PlotEggs"):FireServer("hatchEgg", id)
				if wait_until(function()
					return plotEggs()[id] == nil
				end, HATCH_CONFIRM) then
					stats.hatched += 1
					fullUntil = 0
					break
				end
				task.wait(HATCH_GAP)
			end
			if plotEggs()[id] then
				hatchBench[id] = os.clock() + 5
			end
			task.wait(HATCH_GAP)
		end
	end, alive)
	return 0.2
end

-- The rate ranking of stored vs placed animals uses the game's own formula. Mimics read the
-- best own rate, so it is taken from the placed set.
local function ranked(t, bestOwn)
	local out = {}
	for key, a in pairs(t) do
		out[#out + 1] = { key = key, a = a, r = rateOf(a.animalId, a.scale, a.mutation, bestOwn) }
	end
	table.sort(out, function(x, y)
		return x.r > y.r
	end)
	return out
end
local function animalTool(key)
	for _, t in ipairs(toolsWith("AnimalKey")) do
		if t:GetAttribute("AnimalKey") == key then
			return t
		end
	end
	return nil
end
local function placeAnimal(key)
	local tool = animalTool(key)
	local spot = freeSpot()
	if not (tool and spot and equip(tool)) then
		return false
	end
	ev("AnimalTools"):FireServer("placeAnimal", spot, tool)
	return wait_until(function()
		return plotAnimals()[key] ~= nil
	end, PLACE_CONFIRM)
end

local function equipStep(alive)
	local stored = dget("storedAnimals") or {}
	if next(stored) == nil then
		return 1
	end
	local plot = plotModel()
	local cap = plot and plot:GetAttribute("Capacity") or 0
	local placed = plotAnimals()
	local bestOwn = 0
	pcall(function()
		bestOwn = AnimalConfig.bestOwnRate(placed)
	end)
	local best = ranked(stored, bestOwn)[1]
	local mine = ranked(placed, bestOwn)
	local worst = mine[#mine]
	withChar(function()
		if #mine < cap then
			if placeAnimal(best.key) then
				stats.swaps += 1
				say("placed " .. best.a.animalId)
			end
		elseif worst and best.r > worst.r * RATE_EDGE then
			ev("AnimalInventory"):FireServer("unequipAnimal", worst.key)
			if wait_until(function()
				return animalTool(worst.key) ~= nil
			end, 2) and placeAnimal(best.key) then
				stats.swaps += 1
				say(("swapped %s for %s"):format(worst.a.animalId, best.a.animalId))
			end
		end
	end, alive)
	return 1
end

-- Sells stored animals of the ticked rarities, the way a player does: hold it, stand on the pad,
-- confirm. A sale pays AnimalConfig.sellValue, 60s of that animal's income.
-- ponytail: always walks to the pad; sellAnimal from anywhere is untested and would skip the hop
local sellOn = {} -- rarity -> true, nothing ticked by default
local sellFails = 0
local function sellPad()
	local pads = workspace:FindFirstChild("Pads")
	for _, d in ipairs(pads and pads:GetDescendants() or {}) do
		if d:IsA("ProximityPrompt") and d:GetAttribute("PromptId") == "SellAnimal" then
			local anchor = d.Parent -- Pads.Sell.PromptAnchor: stand on the pad under it
			local pad = anchor and anchor.Parent
			return pad and pad:IsA("BasePart") and pad or anchor
		end
	end
	return nil
end
local function sellable()
	local stored = dget("storedAnimals") or {}
	local plot = plotModel()
	local cap = plot and plot:GetAttribute("Capacity") or 0
	local placed = plotAnimals()
	local bestOwn = 0
	pcall(function()
		bestOwn = AnimalConfig.bestOwnRate(placed)
	end)
	local mine = ranked(placed, bestOwn)
	local worst = mine[#mine]
	local out = {}
	-- Never sell what Equip would place: the best stored ones fill the free slots, and anything
	-- that beats the worst placed animal is a swap, not junk.
	for i, s in ipairs(ranked(stored, bestOwn)) do
		local def = AnimalConfig.Animals[s.a.animalId]
		local keep = i <= cap - #mine or (worst and s.r > worst.r * RATE_EDGE) or not def or def.bestMultiplier -- mimics sell for 0
		if not keep and sellOn[def.rarity] then
			out[#out + 1] = s
		end
	end
	return out
end
local function sellStep(alive)
	if next(sellOn) == nil then
		return 2
	end
	local list = sellable()
	local pad = sellPad()
	if #list == 0 or not (pad and pad:IsA("BasePart")) then
		return 3
	end
	withChar(function()
		leaveBelt()
		hop(pad.CFrame * CFrame.new(0, pad.Size.Y / 2 + 3, 0))
		lastMove = os.clock()
		task.wait(SETTLE)
		for _, s in ipairs(list) do
			if not alive() then
				break
			end
			local tool = animalTool(s.key)
			if tool and equip(tool) then
				ev("AnimalInventory"):FireServer("sellAnimal", s.key)
				if wait_until(function()
					return (dget("storedAnimals") or {})[s.key] == nil
				end, PLACE_CONFIRM) then
					sellFails = 0
					stats.sold += 1
					say(("sold %s x%d"):format(s.a.animalId, stats.sold))
				else
					sellFails += 1
				end
			end
			task.wait(SELL_GAP)
		end
		hop(plotHome())
		lastMove = os.clock()
	end, alive)
	if sellFails >= 3 then
		sellFails = 0
		say("the server keeps refusing sellAnimal: turn Auto Sell off and probe it")
		return 60
	end
	return 3
end

-- progress -------------------------------------------------------------------
local lastCollect = 0
local function storedCash()
	local plot = plotModel()
	if not plot then
		return 0
	end
	local base, at, rate = plot:GetAttribute("MachineBase"), plot:GetAttribute("MachineBaseAt"), plot:GetAttribute("MachineRate")
	if type(base) ~= "number" or type(at) ~= "number" or type(rate) ~= "number" then
		return 0
	end
	return base + rate * (workspace:GetServerTimeNow() - at)
end

local function collectNow(alive)
	local plot = plotModel()
	local machine = plot and plot:FindFirstChild("CollectionMachine")
	local pad = machine and machine:FindFirstChild("Collect")
	if not (pad and pad:IsA("BasePart")) then
		return
	end
	withChar(function()
		leaveBelt()
		local t0 = os.clock()
		hop(pad.CFrame * CFrame.new(0, pad.Size.Y / 2 + 3, 0)) -- standing on it is the collect
		wait_until(function()
			return collectedAt >= t0
		end, 1)
		hop(plotHome())
		lastMove = os.clock()
	end, alive)
	lastCollect = os.clock()
end

local function collectStep(alive)
	if os.clock() - lastCollect >= COLLECT_EVERY then
		collectNow(alive)
	end
	return 1
end

-- Rebirth and Upgrade spend one wallet. With both on, whichever costs less right now goes first:
-- early that is plot slots (10k, 100k, ...), once they outprice a rebirth it is rebirths.
local rebirthOn, upgradeOn = false, false
local function rebirthCost()
	local rb = dget("rebirths") or 0
	return not RebirthConfig.isMax(rb) and RebirthConfig.costFor(rb) or nil, rb
end
local function plotCap(plot)
	local cap = plot:GetAttribute("Capacity")
	if type(cap) ~= "number" or cap < 1 then
		return GameConfig.PLOT_CAPACITY_DEFAULT -- what the game's own upgrade button assumes
	end
	return math.floor(cap)
end
local function upgradeCost()
	local plot = plotModel()
	return plot and PlotConfig.upgradeCost(plotCap(plot)) or nil
end
local function outbid(mine, theirs, theirOn) -- the other purchase is on and cheaper: wait for it
	return theirOn and theirs ~= nil and theirs < mine
end
assert(outbid(100, 10, true) and not outbid(100, 10, false) and not outbid(10, 100, true) and not outbid(10, nil, true), "outbid")

local function rebirthStep(alive)
	local cost, rb = rebirthCost()
	if not cost then
		say("max rebirths")
		return 5
	end
	if outbid(cost, upgradeCost(), upgradeOn) then
		return 1
	end
	local cash = dget("cash") or 0
	if cash < cost and cash + storedCash() >= cost and os.clock() - lastCollect > 2 then
		collectNow(alive)
		cash = dget("cash") or 0
	end
	if cash >= cost then
		ev("Rebirth"):FireServer("requestRebirth")
		if wait_until(function()
			return (dget("rebirths") or 0) > rb
		end, 3) then
			stats.rebirths += 1
			say("rebirthed to " .. (rb + 1))
		end
	end
	return 1
end

local function upgradeStep(alive)
	local plot = plotModel()
	if not plot then
		return 2
	end
	local cap = plotCap(plot)
	local cost = PlotConfig.upgradeCost(cap)
	if not cost then
		say("plot at max capacity")
		return 10
	end
	if outbid(cost, rebirthCost(), rebirthOn) then
		return 1
	end
	if (dget("cash") or 0) >= cost then
		ev("PlotUpgrades"):FireServer("upgradePlot")
		if wait_until(function()
			return plotCap(plot) > cap
		end, 3) then
			stats.upgrades += 1
			say(("plot capacity %d -> %d"):format(cap, cap + 1))
		end
	end
	return 1
end

local boostConn
local function trainStep(alive)
	if os.clock() - lastMove < PARK_AFTER or busy or onBelt() then
		return 0.4
	end
	claim(enterBelt)
	return 0.5
end

local function indexStep(alive)
	local disc, claimed = dget("discoveredAnimals") or {}, dget("claimedAnimalRewards") or {}
	for id in pairs(disc) do
		local a = AnimalConfig.Animals[id]
		if a and a.reward and not claimed[id] then
			ev("Index"):FireServer("claimAllRewards")
			task.wait(1)
			break
		end
	end
	return 3
end

-- toggles --------------------------------------------------------------------
-- One generation counter per toggle: off-then-on inside one wait must not leave the sleeping
-- thread alive, and a stale thread must never act after its toggle went off.
local function loop(name, step)
	local on, gen = false, 0
	return function(state)
		on = state
		gen += 1
		local mine = gen
		if not state then
			return
		end
		local function alive()
			return on and gen == mine
		end
		task.spawn(function()
			while alive() do
				local good, wait = pcall(step, alive)
				if not good then
					warn("[backflip] " .. name .. ":", wait)
					wait = 2
				end
				task.wait(wait or 0.25)
			end
		end)
	end
end

local setFarm = loop("farm", farmStep)
local setPlaceLoop = loop("place", placeStep)
local function setPlace(state)
	placeOn = state
	setPlaceLoop(state)
end
local setHatch = loop("hatch", hatchStep)
local setEquip = loop("equip", equipStep)
local setSell = loop("sell", sellStep)
local setRebirthLoop = loop("rebirth", rebirthStep)
local function setRebirth(state)
	rebirthOn = state
	setRebirthLoop(state)
end
local setUpgradeLoop = loop("upgrade", upgradeStep)
local function setUpgrade(state)
	upgradeOn = state
	setUpgradeLoop(state)
end
local setCollect = loop("collect", collectStep)
local setIndex = loop("index", indexStep)
local setTrainLoop = loop("train", trainStep)

local function setTrain(state)
	if boostConn then
		boostConn:Disconnect()
		boostConn = nil
	end
	if state then
		boostConn = ev("Treadmill").OnClientEvent:Connect(function(m)
			if m == "boostOffered" then
				ev("Treadmill"):FireServer("claimBoost")
				stats.boosts += 1
			end
		end)
	elseif onBelt() then
		task.spawn(function()
			withChar(leaveBelt, function()
				return true
			end)
		end)
	end
	setTrainLoop(state)
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Backflip for Eggs", size = UDim2.fromOffset(560, 430), statusBar = true })
if not Window then
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "egg")
local Eggs = Tab:AddLeftGroupbox("Eggs", "egg")
local Animals = Tab:AddLeftGroupbox("Animals", "paw-print")
local Progress = Tab:AddRightGroupbox("Progress", "trending-up")

Eggs:AddToggle("Farm", {
	Text = "自动刷蛋",
	Tooltip = "跳到最佳巢蛋，偷走并跳过大厅线存入。守卫速度超过你的平台会跳过，并随速度增长重试",
	Default = false,
	Callback = setFarm,
})
local rarityNames = {}
for _, r in ipairs(RARITIES) do
	rarityNames[#rarityNames + 1] = r:sub(1, 1):upper() .. r:sub(2)
end
Eggs:AddDropdown("Rarity", {
	Text = "要拿的稀有度",
	Tooltip = "蛋孵化动物的稀有度。在勾选项中最高的每秒现金优先",
	Values = rarityNames,
	Default = rarityNames,
	Multi = true,
	Callback = function(picked)
		table.clear(rarityOn)
		for name in pairs(ticked(picked)) do
			rarityOn[name:lower()] = true
		end
	end,
})
Eggs:AddToggle("Place", {
	Text = "自动放置蛋",
	Tooltip = "把持有蛋放到地块空地，一次一个。工作时暂停刷取的下一次偷取",
	Default = false,
	Callback = setPlace,
})
Eggs:AddToggle("Hatch", {
	Text = "自动孵化蛋",
	Tooltip = "计时结束时立即孵化每个蛋。服务器拒绝提前孵化",
	Default = false,
	Callback = setHatch,
})
Animals:AddToggle("Equip", {
	Text = "自动装备最佳",
	Tooltip = "用最佳存放动物填满空闲地块槽位，然后用更好的存放动物替换最差已放置动物",
	Default = false,
	Callback = setEquip,
})
Animals:AddToggle("Sell", {
	Text = "自动出售动物",
	Tooltip = "在出售垫出售下方勾选稀有度的已存动物。绝不卖能填满空槽或强于你最差已放置动物的。蛋不能卖",
	Default = false,
	Callback = setSell,
})
Animals:AddDropdown("SellRarity", {
	Text = "要出售的稀有度",
	Tooltip = "出售会支付该动物 60 秒的收益",
	Values = rarityNames,
	Default = {},
	Multi = true,
	Callback = function(picked)
		table.clear(sellOn)
		for name in pairs(ticked(picked)) do
			sellOn[name:lower()] = true
		end
	end,
})

Progress:AddToggle("Rebirth", {
	Text = "自动重生",
	Tooltip = "现金足够时立刻重生，先收取机器存储的现金。重生只重置现金",
	Default = false,
	Callback = setRebirth,
})
Progress:AddToggle("Upgrade", {
	Text = "自动升级地块",
	Tooltip = "现金足够时立刻购买 +1 动物槽（最多 20）。同时开启自动重生时，先买两者中更便宜的",
	Default = false,
	Callback = setUpgrade,
})
Progress:AddToggle("Train", {
	Text = "自动训练",
	Tooltip = "没有其他任务时站在跑步机皮带上，并在每个增益出现时领取",
	Default = false,
	Callback = setTrain,
})
Progress:AddToggle("Collect", {
	Text = "自动收钱",
	Tooltip = "每 15 秒踩到收集机器垫上。站在上面即收集",
	Default = false,
	Callback = setCollect,
})
Progress:AddToggle("Index", {
	Text = "自动领取图鉴奖励",
	Tooltip = "发现动物有可领取的图鉴奖励（现金和速度）时领取",
	Default = false,
	Callback = setIndex,
})

-- "2 held, 20/20 placed, hatch 4m": a full plot is only a stall worth reading if you can see
-- when it ends.
local function eggStatus()
	local placed, soonest = 0, math.huge
	for _, e in pairs(plotEggs()) do
		placed += 1
		if type(e.hatchAt) == "number" then
			soonest = math.min(soonest, e.hatchAt)
		end
	end
	local s = ("%d held, %d/%d placed"):format(eggCount(), placed, GameConfig.PLOT_MAX_EGGS)
	if soonest < math.huge then
		local left = math.max(0, math.floor(soonest - workspace:GetServerTimeNow())) -- %d throws on a fraction
		s ..= left < 60 and (", hatch %ds"):format(left) or (", hatch %dm"):format(math.ceil(left / 60))
	end
	return s
end

local conns = {}
local note = "idle"
local nextStrip = 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	if pending then
		note, pending = pending, nil
	end
	local now = os.clock()
	if now < nextStrip then
		return
	end
	nextStrip = now + 0.5
	Window:SetStatus({
		{ "Speed", math.floor(speedNow()) },
		{ "Cash", math.floor(dget("cash") or 0) },
		{ "Rebirths", dget("rebirths") or 0 },
		{ "Eggs", eggStatus() },
		{ "Now", note },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

listen()

-- last, so the autoload finds every control
Window:AddSettingsTab("BackflipForEggs", {})

local VirtualUser = game:GetService("VirtualUser")
table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

-- close ----------------------------------------------------------------------
local function stopAll()
	setFarm(false)
	setPlace(false)
	setHatch(false)
	setEquip(false)
	setSell(false)
	setRebirth(false)
	setUpgrade(false)
	setCollect(false)
	setIndex(false)
	setTrain(false) -- also lets go of the belt
	for _, c in ipairs({ notifyConn, collectConn }) do
		if c then
			c:Disconnect()
		end
	end
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().backflipEggsStop = nil
end)

getgenv().backflipEggsStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().backflipEggsStop = nil
end
