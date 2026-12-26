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

--[[ Bite for Items -- bite the walls, grab the loot behind them, sell it, buy better bites (124731807130219)

     FARM    : one run = break every wall of the rooms before the target room, hop to the loot in the rooms
               behind them, fill the bag, hop to the Sell stand, sell. Probed: the server only lets you pick
               up in room N once every wall of rooms 1..N-1 is broken (clearing room 3 alone did not open
               room 4, clearing 1-3 did), and walls grow back the moment you sell, so every run clears again.
               The target room is the deepest one whose walls fit the "Wall-breaking time per run" at your current
               strength (a bite hits for your BiteStrength and spills over into the next wall); type a
               number in "Max room" to cap it. Hops are verified and retried (the server reverts about one
               in three), and nothing walks.
     SELL    : "Auto Sell" (on by default). Off = the farm never sells: when the bag is full it hops into the lobby, which
               banks what you carry (the game flags it Banked and stops counting it against the carry cap; probed:
               no remote, no sale), and goes again. Banked loot stays yours and sells later, by hand or by switching
               Auto Sell on. Banking resets the walls like a sale does, so every lap clears again.
     BITE    : fires Bite at the server's cooldown (~7/s) from wherever you stand. Every bite adds the
               equipped bite's strength to BiteStrength, which is also the damage of the next bite.
     BUY     : BuyBite for the best cash bite you can afford (accepted from anywhere, auto-equips), then
               carry space when it is small next to the next bite. Walkspeed is optional (useless: nothing walks).
     REBIRTH : Rebirth the moment the game's own level check passes. Resets your bite -- off by default.
     CLAIM   : daily reward, playtime rewards, offline earnings. Quest Tokens are credited by the server;
               QUEST REWARDS spends them on the Bite / Cash / Speed ladders.

     Not wired (Robux): ClaimOfflineEarnings' "2X" button, Claim All (daily), lucky-block and aura Token items,
     the AutoClick pass (Bite(true)). Not built: Quality machine and relic crafting (server timers unseen, and
     a craft wants ~34 ingredient items while the bag holds 3).

     RightControl opens / closes the panel. Stop: getgenv().biteItemsStop() ]]

-- config ---------------------------------------------------------------------
local BITE_GAP = 0.14 -- between Bite calls. The server's cooldown is ~0.13s: 0.12 landed 5 of 6, 0.06 landed 3 of 6. Raise if bites go missing
local HOP_SETTLE = 0.35 -- after a CFrame hop, before anything is fired: the server must see you there
local HOP_TOL = 8 -- a hop counts as arrived inside this many studs
local HOP_TRIES = 6 -- reverted hops are retried this often (about one in three is undone)
local STAND = 2.5 -- studs in front of a wall's face while biting it (the server's reach is ~5.7 from the face)
local WALL_CONFIRM = 1.5 -- a wall's HP must move inside this or the hop is assumed reverted and redone
local WALL_RETRY = 4 -- re-hops per wall before the run is cut short at the room before it
local PICK_TIMEOUT = 2 -- an item must vanish inside this of pressing it
local PICK_GAP = 0.15 -- between presses
local ITEM_STRIKES = 2 -- an item that did not come after this many tries is skipped for the run
local SELL_CONFIRM = 2.5 -- the bag must empty inside this after SellItems
local SELL_TRIES = 3
local BANK_CONFIRM = 3 -- the bag must read empty (everything Banked) inside this after the hop into the lobby
local BUDGET_DEFAULT = 45 -- seconds of wall clearing a run may spend. Raise for deeper (richer) rooms, lower for quicker laps
local HOP_COST = 0.55 -- planning only: one hop and its settle
local UPGRADE_EVERY = 2
local UPGRADE_BACKOFF = 15 -- a purchase the server refused is not retried for this long
local CARRY_VS_BITE = 0.5 -- carry space is bought only when it costs under this fraction of the next bite
local CLAIM_EVERY = 15
local QUEST_EVERY = 20
local REBIRTH_EVERY = 3
local STUCK_AFTER = 30 -- the watchdog names the step a loop has sat in this long

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().biteItemsStop then
	getgenv().biteItemsStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[bite]", ...)
end

local seen = {}
local function first(name, ...) -- one console line per unproven branch
	if not seen[name] then
		seen[name] = true
		log(name, ...)
	end
end

-- The panel strip is drained from a Heartbeat, which the engine calls with our own identity.
-- A loop thread that writes to the window directly throws "lacking capability Plugin" after
-- its first task.wait.
local pending, lastSaid = {}, nil
local function say(msg, quiet, slot)
	pending[slot or "now"] = msg
	if not quiet and msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

-- breadcrumb: the watchdog thread (separate, so a parked farm thread can still be reported)
local mark, markAt = "idle", os.clock()
local function step(s)
	mark, markAt = s, os.clock()
end

-- game -----------------------------------------------------------------------
local Remotes = ReplicatedStorage:WaitForChild("Remotes", 15)
local ok, BiteConfig, WallConfig, CarryConfig, WalkConfig, WorldPortal, LevelConfig, RebirthBonus, PlaytimeConfig, QuestRewards, CodesConfig =
	pcall(function()
		local S = ReplicatedStorage.Shared
		return require(S.BiteConfig),
			require(S.WallConfig),
			require(S.CarryUpgradeConfig),
			require(S.WalkspeedUpgradeConfig),
			require(S.WorldPortalConfig),
			require(S.LevelConfig),
			require(S.RebirthBonus),
			require(S.PlaytimeRewardConfig),
			require(S.QuestRewardConfig),
			require(S.CodesConfig)
	end)
if not Remotes or not ok then
	warn("[bite] the game's modules did not load:", BiteConfig)
	return
end
local R = {}
for _, name in ipairs({
	"Bite", "SellItems", "BuyBite", "BuyUpgrade", "Rebirth", "AutoPlayRoute", "AutoPlayTeleport", "ClaimDailyReward",
	"ClaimPlaytimeReward", "GetOfflineEarnings", "ClaimOfflineEarnings", "BuyQuestReward", "RedeemCode",
}) do
	R[name] = Remotes:WaitForChild(name, 10)
end
local strengthStat = player:WaitForChild("stats"):WaitForChild("BiteStrength")
local cash = player:WaitForChild("leaderstats"):WaitForChild("Cash")
local rebirths = player.leaderstats:WaitForChild("Rebirths")

local SUFFIX = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }
local function fmt(n)
	local i = 1
	while n >= 1000 and i < #SUFFIX do
		n /= 1000
		i += 1
	end
	return ("%.3g"):format(n) .. SUFFIX[i]
end
assert(fmt(25000) == "25K" and fmt(1500) == "1.5K" and fmt(260e9) == "260B" and fmt(100) == "100", "fmt")

-- InvokeServer has no timeout, so a handler that never answers parks the thread for good.
local function callTimed(remote, timeout, ...)
	local done, r1, r2 = false, nil, nil
	local args = table.pack(...)
	task.spawn(function()
		local good, a, b = pcall(remote.InvokeServer, remote, table.unpack(args, 1, args.n))
		if good then
			r1, r2 = a, b
		end
		done = true
	end)
	local t0 = os.clock()
	while not done and os.clock() - t0 < timeout do
		task.wait()
	end
	return done, r1, r2
end

-- pure planning: how deep a run can go. hps[i] is the total wall HP of the i-th room of the route; a run
-- to room n has to clear rooms 1..n-1 (the loot behind room n's own walls is open once those are down).
local function clearCost(hp, strength)
	return HOP_COST + math.ceil(hp / strength) * BITE_GAP + (hp > strength and 2 * HOP_COST or 0)
end
local function planTarget(hps, strength, budget, cap)
	local total, best = 0, 1
	for n = 2, math.min(#hps, cap or #hps) do
		total += clearCost(hps[n - 1], strength)
		if total > budget then
			break
		end
		best = n
	end
	return best
end
assert(planTarget({ 1, 5, 15, 100 }, 1000, 10) == 4, "plan: everything fits")
assert(planTarget({ 1, 1e12, 1 }, 10, 5) == 2, "plan: a wall that never fits stops the run before it")
assert(planTarget({ 1, 5, 15, 100 }, 1000, 10, 2) == 2, "plan: the cap holds")
assert(planTarget({ 1 }, 1000, 10) == 1, "plan: one room")

-- state ----------------------------------------------------------------------
local stats = { runs = 0, reverts = 0, items = 0, earned = 0, bought = 0 }
local conns = {}
local farmOn, inRun = false, false

local function root()
	local c = player.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

-- A CFrame hop: the server undoes about a third of them, so confirm on where we actually are.
local function hop(pos, alive)
	for _ = 1, HOP_TRIES do
		if alive and not alive() then
			return false
		end
		local r = root()
		if not r then
			return false
		end
		r.CFrame = CFrame.new(pos)
		r.AssemblyLinearVelocity = Vector3.zero
		task.wait(HOP_SETTLE)
		r = root()
		if r and (r.Position - pos).Magnitude < HOP_TOL then
			return true
		end
		stats.reverts += 1
	end
	return false
end

-- bite -----------------------------------------------------------------------
local lastBite = 0
local function biteOnce() -- shared gate, so the Bite toggle and a wall clear never double-fire inside the cooldown
	local now = os.clock()
	if now - lastBite >= BITE_GAP then
		lastBite = now
		pcall(R.Bite.FireServer, R.Bite)
	end
end

local function runner(body) -- toggle setter: one thread per switch-on, a generation counter so off-then-on cannot double up
	local gen, on = 0, false
	return function(state)
		on = state
		gen += 1
		if not state then
			return
		end
		local mine = gen
		task.spawn(function()
			local function alive()
				return on and gen == mine
			end
			body(alive)
		end)
	end
end

local setBite = runner(function(alive)
	while alive() do
		biteOnce()
		task.wait(BITE_GAP)
	end
end)

-- world ----------------------------------------------------------------------
local route -- { start, rooms = { { room, position } } } from the server, the same one the game's AutoPlay walks
local routeWorld -- the world `route` (and `sellPos`) were read in: a portal trip leaves both pointing at the old world's rooms and lobby
local sellPos
local function worldCheck()
	local w = player:GetAttribute("CurrentWorld")
	if w ~= routeWorld then
		if routeWorld ~= nil then
			log(("world %s -> %s: route and sell stand dropped"):format(tostring(routeWorld), tostring(w)))
		end
		routeWorld, route, sellPos = w, nil, nil
	end
end
local function getRoute()
	worldCheck()
	if route then
		return route
	end
	local done, r = callTimed(R.AutoPlayRoute, 5)
	if done and type(r) == "table" and r.rooms and #r.rooms > 0 then
		route = r
		first("route", #r.rooms, "rooms from", r.rooms[1].room, "start", r.start)
	end
	return route
end

local function wallAttr(room, k)
	local got, name = pcall(WallConfig.attributeName, room, k)
	return got and name or ("R%dWall%dHP"):format(room, k)
end
local function wallHP(room, k)
	return player:GetAttribute(wallAttr(room, k)) or 0
end
local function roomHP(room)
	local hp = 0
	for k = 1, 8 do
		hp += wallHP(room, k)
	end
	return hp
end

local function roomWalls(room)
	local folder = workspace:FindFirstChild("Rooms")
	folder = folder and folder:FindFirstChild("Room" .. room)
	folder = folder and folder:FindFirstChild("Walls")
	local list = {}
	if folder then
		for _, w in ipairs(folder:GetChildren()) do
			local k = tonumber(w.Name:match("^Wall(%d+)$"))
			if k and w:IsA("BasePart") then
				list[#list + 1] = { k = k, part = w }
			end
		end
	end
	table.sort(list, function(a, b)
		return a.k < b.k
	end)
	return list
end

local function corridorDir() -- the way the rooms run, flat: -Z in world 1
	local r = route
	if r and #r.rooms >= 2 then
		local d = r.rooms[2].position - r.rooms[1].position
		d = Vector3.new(d.X, 0, d.Z)
		if d.Magnitude > 1 then
			return d.Unit
		end
	end
	return Vector3.new(0, 0, -1)
end

local function standPoint(wall)
	local thick = math.min(wall.Size.X, wall.Size.Z)
	local p = wall.Position - corridorDir() * (thick / 2 + STAND)
	return Vector3.new(p.X, wall.Position.Y - wall.Size.Y / 2 + 3, p.Z)
end

-- Break every wall of one room. false = cut short (reverted hops, respawn, switched off).
local function clearRoom(room, alive)
	for _, w in ipairs(roomWalls(room)) do
		local tries = 0
		while alive() and wallHP(room, w.k) > 0 do
			tries += 1
			if tries > WALL_RETRY then
				first("wall-stuck", "room", room, "wall", w.k, "hp", wallHP(room, w.k))
				return false
			end
			step(("clear room %d wall %d"):format(room, w.k))
			if not hop(standPoint(w.part), alive) then
				return false
			end
			local last, lastT = wallHP(room, w.k), os.clock()
			while alive() and wallHP(room, w.k) > 0 do
				biteOnce()
				task.wait(BITE_GAP)
				local hp = wallHP(room, w.k)
				if hp < last then
					last, lastT = hp, os.clock()
				elseif os.clock() - lastT > WALL_CONFIRM then
					break -- nothing landed: the hop was undone after we checked
				end
			end
		end
		if not alive() then
			return false
		end
	end
	return true
end

-- loot -----------------------------------------------------------------------
local function roomOf(inst)
	local n = inst
	while n and n ~= workspace do
		local num = n.Name:match("^Room(%d+)$")
		if num then
			return tonumber(num)
		end
		n = n.Parent
	end
	return nil
end

-- Loot Tools in hand and bag, stacks counted. A Tool the server has flagged Banked (it does that the moment you enter the
-- lobby: the "Items secured!" event) no longer counts against the carry cap, which is what the game's own bag HUD shows;
-- it is still yours and still sells. So: carried() = what fills the bag, holding() = everything you own.
local function lootCount(unbankedOnly)
	local total = 0
	for _, holder in ipairs({ player.Backpack, player.Character }) do
		if holder then
			for _, t in ipairs(holder:GetChildren()) do
				if t:IsA("Tool") and t:GetAttribute("Rarity") ~= nil and not (unbankedOnly and t:GetAttribute("Banked")) then
					total += math.max(1, t:GetAttribute("Count") or 1)
				end
			end
		end
	end
	return total
end
local function carried()
	return lootCount(true)
end
local function holding()
	return lootCount(false)
end

local function capacity()
	return player:GetAttribute("CarrySpace") or 3
end

-- items open to us in rooms first..last, deepest room first (deeper pays more)
local function lootList(first_, last, skip)
	local list = {}
	for _, it in ipairs(CollectionService:GetTagged("FloatingItem")) do
		local owner = it:GetAttribute("OwnerUserId")
		local room = it.Parent and roomOf(it)
		if room and room >= first_ and room <= last and (owner == nil or owner == player.UserId) and not skip[it] then
			list[#list + 1] = { inst = it, room = room }
		end
	end
	table.sort(list, function(a, b)
		return a.room > b.room
	end)
	return list
end

local function grab(item, alive)
	local prompt = item:FindFirstChildWhichIsA("ProximityPrompt", true)
	if not prompt then
		return nil -- not streamed in
	end
	step("grab " .. item.Name .. " / hop")
	if not hop(item:GetPivot().Position + Vector3.new(0, 3, 3), alive) then
		return false
	end
	step("grab " .. item.Name .. " / press")
	local t0 = os.clock()
	while alive() and item.Parent and os.clock() - t0 < PICK_TIMEOUT do
		pcall(fireproximityprompt, prompt)
		task.wait(PICK_GAP)
	end
	return item.Parent == nil
end

-- The stand is in the lobby, so it streams out while the farm is deep in the rooms: remember where it was,
-- and when we have never seen it, take the game's own trip back to the lobby so it streams in.
local function scanSellStand()
	local r = root()
	local best, bestD = nil, math.huge
	for _, d in ipairs(workspace:GetDescendants()) do
		if d:IsA("ProximityPrompt") and d.ActionText == "Sell Items" then
			local part = d:FindFirstAncestorWhichIsA("BasePart")
			if part then
				-- nearest to us: another world's lobby may still be streamed in
				local dist = r and (part.Position - r.Position).Magnitude or 0
				if dist < bestD then
					best, bestD = part, dist
				end
			end
		end
	end
	if best then
		sellPos = best.Position + Vector3.new(0, 3, 5)
		return true
	end
	return false
end
local function sellSpot()
	worldCheck()
	if not sellPos and not scanSellStand() then
		step("sell / back to the lobby to find the stand")
		pcall(R.AutoPlayTeleport.FireServer, R.AutoPlayTeleport)
		for _ = 1, 8 do
			task.wait(0.5)
			if scanSellStand() then
				break
			end
		end
	end
	return sellPos
end

local function sell(alive)
	local spot = sellSpot()
	if not spot then
		say("no Sell stand found")
		return false
	end
	step("sell / hop")
	if not hop(spot, alive) then
		return false
	end
	local c0 = cash.Value
	for try = 1, SELL_TRIES do
		local r = root()
		if try > 1 and not (r and (r.Position - spot).Magnitude < HOP_TOL) then
			first("sell-rehop", "was", r and (r.Position - spot).Magnitude)
			if not hop(spot, alive) then
				return false
			end
		end
		step("sell / fire")
		pcall(R.SellItems.FireServer, R.SellItems)
		local t0 = os.clock()
		while alive() and holding() > 0 and os.clock() - t0 < SELL_CONFIRM do
			task.wait(0.1)
		end
		if holding() == 0 then
			break
		end
	end
	task.wait(0.2)
	local got = cash.Value - c0
	stats.earned += math.max(0, got)
	if holding() == 0 then
		first("first-sale", "+" .. fmt(math.max(0, got)))
		return true
	end
	local r = root()
	log("sell failed: still holding", holding(), "distance to stand", r and math.floor((r.Position - spot).Magnitude))
	return false
end

-- Bank without selling: any hop into the lobby makes the server flag what you carry Banked (probed: no remote, no sale), which
-- empties the bag for the next lap. It also resets the walls, exactly like a sale does, so the next lap clears again.
local function bank(alive)
	local spot = sellSpot() -- a known lobby point: the Sell stand's front
	if not spot then
		say("no lobby spot found")
		return nil
	end
	local n = carried()
	step("bank / hop")
	if not hop(spot, alive) then
		return nil
	end
	local t0 = os.clock()
	while alive() and carried() > 0 and os.clock() - t0 < BANK_CONFIRM do
		task.wait(0.1)
	end
	if carried() > 0 then
		log("bank failed: still unbanked", carried())
		return nil
	end
	first("first-bank", n, "items secured")
	return n
end

-- farm -----------------------------------------------------------------------
local maxRoom, budget = 0, BUDGET_DEFAULT
local sellOn = true -- Auto Sell: off = clear and loot only, the bag is kept (Default = true does not fire the callback, so it is set here)

local function farmRun(alive)
	local rt = getRoute()
	if not rt then
		say("no route from the server, retrying")
		task.wait(2)
		return
	end
	local rooms = rt.rooms
	local hps = {}
	for i, r in ipairs(rooms) do
		hps[i] = roomHP(r.room)
	end
	local target = planTarget(hps, math.max(1, strengthStat.Value), budget, maxRoom > 0 and maxRoom or nil)
	say(("run: clear %d, loot room %d (str %s)"):format(target - 1, rooms[target].room, fmt(strengthStat.Value)), true) -- strip only: the console gets the run summary, and an idle loop would alternate two lines forever
	local reach = 1
	local t0, picked = os.clock(), 0
	-- A bite spills into the next walls, and standing on the lobby side of room 1 undoes the other rooms, so
	-- a room can be found regrown after the pass: check every room we count on and go round again (3 passes).
	for pass = 1, 3 do
		reach = 1
		for i = 1, target - 1 do
			if not alive() then
				return
			end
			if not clearRoom(rooms[i].room, alive) then
				break
			end
			reach = i + 1
		end
		local bad = {}
		for i = 1, reach - 1 do
			if roomHP(rooms[i].room) > 0 then
				bad[#bad + 1] = i
			end
		end
		if #bad == 0 then
			break
		end
		log(("pass %d: route rooms %s regrew, clearing again"):format(pass, table.concat(bad, ",")))
		if pass == 3 then
			reach = bad[1] -- give up on the rooms that will not stay down: loot only what is open
		end
	end
	if not alive() then
		return
	end
	local lastRoom = rooms[reach].room
	local tClear = os.clock()
	local skip, strikes = {}, {}
	local rescan = 0
	while alive() and carried() < capacity() do
		local list = lootList(rooms[1].room, lastRoom, skip)
		if #list == 0 then
			rescan += 1
			if rescan > 3 then
				break -- nothing left that we can reach; sell what we hold
			end
			task.wait(1)
		else
			local item = list[1].inst
			local got = grab(item, alive)
			if got then
				stats.items += 1
				picked += 1
			elseif got == false then
				strikes[item] = (strikes[item] or 0) + 1
				if strikes[item] >= ITEM_STRIKES then
					skip[item] = true
					first("item-skipped", item.Name, "room", list[1].room)
				end
			else
				skip[item] = true
			end
		end
	end
	local tLoot = os.clock()
	if alive() and not sellOn then
		if carried() >= capacity() then
			-- bag full: bank it (a hop into the lobby), which also resets the walls, and the next lap goes again
			local n = bank(alive)
			if n then
				stats.runs += 1
				log(("run %d: reached room %d, clear %.0fs, loot %.0fs (%d items), banked %d (stored %d), hops lost %d"):format(
					stats.runs, lastRoom, tClear - t0, tLoot - tClear, picked, n, holding(), stats.reverts
				))
			else
				task.wait(1)
			end
		else
			-- nothing left to take and the bag is not full: wait for loot to respawn. Walls stay broken, so the next lap is free.
			step("wait: bag " .. carried() .. "/" .. capacity() .. ", nothing reachable to loot")
			say(("bag %d/%d, nothing reachable to loot, waiting (Auto Sell is off)"):format(carried(), capacity()))
			task.wait(1)
		end
	elseif alive() and holding() > 0 then
		local c0 = stats.earned
		if not sell(alive) then
			task.wait(1) -- a failed sell must not spin: the bag is still full and the next run would just come back here
			return
		end
		stats.runs += 1
		log(("run %d: reached room %d, clear %.0fs, loot %.0fs (%d items), sell %.0fs, +%s, hops lost %d"):format(
			stats.runs, lastRoom, tClear - t0, tLoot - tClear, picked, os.clock() - tLoot, fmt(stats.earned - c0), stats.reverts
		))
	elseif alive() then
		task.wait(1)
	end
end

local setFarm = runner(function(alive)
	farmOn = true
	while alive() do
		inRun = true
		local good, err = pcall(farmRun, alive)
		inRun = false
		if not good then
			warn("[bite] run errored:", err)
			task.wait(1)
		end
		task.wait(0.1)
	end
	farmOn, inRun = false, false
	step("idle")
end)

-- buy ------------------------------------------------------------------------
local refused = {} -- name -> retry-after
local function ownedSet()
	local set = {}
	for name in tostring(player:GetAttribute("OwnedBites") or ""):gmatch("[^,]+") do
		set[name] = true
	end
	return set
end

local strengthByName = {}
for _, b in ipairs(BiteConfig.BITES) do
	strengthByName[b.name] = b.strength
end

local walkOn = false
local function upgradePass()
	local world = WorldPortal.unlockedWorldFromAttributes(player)
	local owned = ownedSet()
	local bestOwned = 0
	local list = BiteConfig.forWorld(world)
	for _, b in ipairs(list) do
		strengthByName[b.name] = b.strength
	end
	for name in pairs(owned) do
		bestOwned = math.max(bestOwned, strengthByName[name] or 0)
	end
	local now = os.clock()
	local money = cash.Value
	local pick, nextPrice
	for _, b in ipairs(list) do
		-- cash bites only: a bite with no cashPrice or a limited / special one is a Robux route
		if b.cashPrice and not b.special and not b.limitedId and not owned[b.name] and b.strength > bestOwned then
			if not nextPrice or b.cashPrice < nextPrice then
				nextPrice = b.cashPrice
			end
			if b.cashPrice <= money and (refused[b.name] or 0) <= now and (not pick or b.strength > pick.strength) then
				pick = b
			end
		end
	end
	if pick then
		step("buy bite " .. pick.name)
		local done, res = callTimed(R.BuyBite, 5, pick.name)
		if done and res then
			stats.bought += 1
			say(("bought %s (+%s per bite)"):format(pick.name, fmt(pick.strength)))
			return
		end
		refused[pick.name] = now + UPGRADE_BACKOFF
		first("buy-refused", pick.name, tostring(res))
		return
	end
	local carryCost = CarryConfig.nextCost(player:GetAttribute("CarrySpace") or CarryConfig.BASE_CAPACITY, world)
	if carryCost and carryCost <= money and (refused.carry or 0) <= now and (not nextPrice or carryCost <= nextPrice * CARRY_VS_BITE) then
		step("buy carry")
		local done, res = callTimed(R.BuyUpgrade, 5, "CarrySpace")
		if done and res then
			stats.bought += 1
			say("carry space +1")
		else
			refused.carry = now + UPGRADE_BACKOFF
		end
		return
	end
	if walkOn then
		local cost = WalkConfig.nextCost(player:GetAttribute("WalkSpeed") or WalkConfig.BASE_WALKSPEED)
		if cost and cost <= money and (refused.walk or 0) <= now then
			local done, res = callTimed(R.BuyUpgrade, 5, "Walkspeed")
			if not (done and res) then
				refused.walk = now + UPGRADE_BACKOFF
			end
		end
	end
end

local setBuy = runner(function(alive)
	while alive() do
		local good, err = pcall(upgradePass)
		if not good then
			warn("[bite] buy pass errored:", err)
		end
		task.wait(UPGRADE_EVERY)
	end
end)

-- rebirth --------------------------------------------------------------------
local setRebirth = runner(function(alive)
	while alive() do
		task.wait(REBIRTH_EVERY)
		if alive() and not inRun then
			local level = LevelConfig.getProgress(strengthStat.Value)
			if level >= RebirthBonus.requiredLevel(rebirths.Value) then
				local before = rebirths.Value
				step("rebirth")
				local done = callTimed(R.Rebirth, 8)
				task.wait(0.5)
				say(done and rebirths.Value > before and ("rebirthed (%d)"):format(rebirths.Value) or "rebirth refused", false, "now")
			end
		end
	end
end)

-- claim ----------------------------------------------------------------------
local function claimPass(state)
	if player:GetAttribute("DailyRewardReady") == true then
		local done, res = callTimed(R.ClaimDailyReward, 5)
		if done then
			first("daily", tostring(res))
		end
	end
	local mask = player:GetAttribute("PlaytimeClaimed") or 0
	local secs = player:GetAttribute("PlaytimeSeconds") or 0
	for i, rw in ipairs(PlaytimeConfig.REWARDS) do
		if bit32.band(bit32.rshift(mask, i - 1), 1) == 0 and secs >= rw.seconds then
			local _, res = callTimed(R.ClaimPlaytimeReward, 5, i)
			first("playtime", i, tostring(res))
			break -- the mask moves, so re-read it next pass
		end
	end
	if not state.offline then
		state.offline = true
		local done, owed = callTimed(R.GetOfflineEarnings, 5)
		if done and type(owed) == "table" and ((owed.bite or 0) > 0 or (owed.cash or 0) > 0) then
			callTimed(R.ClaimOfflineEarnings, 5) -- no argument: the "2X" button is a Robux product
			first("offline", "bite", owed.bite, "cash", owed.cash)
		end
	end
end

local setClaim = runner(function(alive)
	local state = {}
	while alive() do
		local good, err = pcall(claimPass, state)
		if not good then
			warn("[bite] claim pass errored:", err)
		end
		task.wait(CLAIM_EVERY)
	end
end)

local function questPass()
	local tokens = player:GetAttribute("Tokens") or 0
	local pick
	for _, ladder in ipairs(QuestRewards.LADDERS) do
		for _, rung in ipairs(ladder) do
			if rung.mode ~= "set" then
				break -- lucky blocks and auras are not ours to spend on
			end
			if player:GetAttribute("QuestRewardOwned_" .. rung.id) ~= true then
				local gate = rung.requires == nil or player:GetAttribute("QuestRewardOwned_" .. rung.requires) == true
				if gate and rung.cost <= tokens and (not pick or rung.cost < pick.cost) then
					pick = rung
				end
				break -- the ladder's next rung is the only one buyable
			end
		end
	end
	if pick then
		local done, res = callTimed(R.BuyQuestReward, 5, pick.id)
		say(("quest reward %s: %s"):format(pick.id, tostring(done and res)))
	end
end

local setQuest = runner(function(alive)
	while alive() do
		local good, err = pcall(questPass)
		if not good then
			warn("[bite] quest pass errored:", err)
		end
		task.wait(QUEST_EVERY)
	end
end)

local function redeemCodes()
	task.spawn(function()
		for code, info in pairs(CodesConfig.CODES) do
			if not (type(info) == "table" and info.expired) then
				local done, res, label = callTimed(R.RedeemCode, 5, tostring(code))
				log("code", code, done and tostring(res) or "no answer", label or "")
				task.wait(1.2) -- "TooFast" otherwise
			end
		end
	end)
end

-- watchdog -------------------------------------------------------------------
local dead = false
task.spawn(function()
	while not dead do
		task.wait(5)
		if (farmOn or inRun) and mark:sub(1, 5) ~= "wait:" and os.clock() - markAt > STUCK_AFTER then
			warn(("[bite] stuck %ds at: %s"):format(os.clock() - markAt, mark))
			markAt = os.clock()
		end
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Bite for Items", statusBar = true })
if not Window then
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "swords")
local Farm = Tab:AddLeftGroupbox("Farm", "swords")
local Spend = Tab:AddLeftGroupbox("Spend", "coins")
local Free = Tab:AddRightGroupbox("Free stuff", "gift")

Farm:AddToggle("Farm", {
	Text = "自动刷取（清场 + 拾取）",
	Tooltip = "先打破目标房间前每个房间的墙，然后跳到墙后战利品直到背包满。开启自动出售时在摊位出售（出售后墙会长回来，所以每次运行都会重新清场）。不走路",
	Default = false,
	Callback = function(state)
		setFarm(state)
		if not state then
			say("farm off")
		end
	end,
})
Farm:AddToggle("Sell", {
	Text = "自动出售",
	Tooltip = "开：刷取每次战利品行程后在摊位出售。关：从不卖；背包满时跳进大厅存入（游戏随后不再把它计入携带空间）再继续。已存战利品留给你稍后卖",
	Default = true,
	Callback = function(state)
		sellOn = state
		say(state and "Auto Sell on" or "Auto Sell off: farm will clear and loot only")
	end,
})
Farm:AddToggle("Bite", {
	Text = "自动咬",
	Tooltip = "从任意位置按服务器冷却咬。每次咬会把已装备咬的力量加到 BiteStrength。不花任何东西，可与刷取并行",
	Default = false,
	Callback = setBite,
})
Farm:AddInput("MaxRoom", {
	Text = "允许的最深房间（0=自动）",
	Tooltip = "运行最深的硬上限，沿路线计数（1 = 仅战利品房间 1）。留 0 则由下方时间限制决定",
	Default = "0",
	Numeric = true,
	Finished = true,
	Callback = function(text)
		maxRoom = math.max(0, math.floor(tonumber(text) or 0))
	end,
})
Farm:AddInput("Budget", {
	Text = "每次运行破墙时间（秒）",
	Tooltip = "每次运行必须先打破战利品房间前的每面墙。自动选择预计能在当前力量下于此秒数内破墙的最深房间。更高 = 更深房间、更富战利品、更长运行。实际运行约 1.4x",
	Default = tostring(BUDGET_DEFAULT),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		budget = math.max(5, tonumber(text) or BUDGET_DEFAULT)
	end,
})
local planLine = Farm:AddLabel("-", true)

Spend:AddToggle("Buy", {
	Text = "自动购买咬钩与容量",
	Tooltip = "用 BuyBite 购买能支付的最佳现金咬（自动装备），然后在价格低于下一个咬的一半时 +1 携带空间。绝不购买 Robux 咬和限定咬",
	Default = false,
	Callback = setBuy,
})
Spend:AddToggle("Walk", {
	Text = "也购买行走速度",
	Tooltip = "这里没有走路（都是跳跃），所以只有你自己跑动时才有关系",
	Default = false,
	Callback = function(state)
		walkOn = state
	end,
})
Spend:AddToggle("Rebirth", {
	Text = "自动重生",
	Tooltip = "游戏自带等级检查通过时立刻重生，在运行之间。重生会重置你的咬：不确定就关闭",
	Default = false,
	Callback = setRebirth,
})

Free:AddToggle("Claim", {
	Text = "自动领取奖励",
	Tooltip = "每日奖励、时长奖励和一次离线收益。绝不禁用 Robux 2X 或全部领取按钮",
	Default = false,
	Callback = setClaim,
})
Free:AddToggle("Quest", {
	Text = "自动领取任务奖励",
	Tooltip = "任务会自己支付代币。这里把它们用于咬、现金和速度倍率阶梯，最便宜优先。跳过幸运方块和光环",
	Default = false,
	Callback = setQuest,
})
Free:AddButton({
	Text = "兑换代码",
	Tooltip = "尝试游戏列表中未标记过期的每个兑换码。结果显示在 F9 控制台",
	Func = redeemCodes,
})

local note, nextStrip = "idle", 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	if pending.now then
		note, pending.now = pending.now, nil
	end
	local now = os.clock()
	if now < nextStrip then
		return
	end
	nextStrip = now + 0.5
	local plan = "-"
	if route then
		local hps = {}
		for i, r in ipairs(route.rooms) do
			hps[i] = roomHP(r.room)
		end
		plan = ("room %d"):format(route.rooms[planTarget(hps, math.max(1, strengthStat.Value), budget, maxRoom > 0 and maxRoom or nil)].room)
	end
	pcall(planLine.SetText, planLine, "Next run reaches: " .. plan)
	pcall(Window.SetStatus, Window, { -- ponytail: thrown "lacking capability Plugin" when loaded through the bridge; silence, not fix
		{ "Cash", fmt(cash.Value) },
		{ "Strength", fmt(strengthStat.Value) },
		{ "Bite", tostring(player:GetAttribute("EquippedBite") or "-") },
		{ "Bag", ("%d/%d (+%d banked)"):format(carried(), capacity(), holding() - carried()) },
		{ "Runs", stats.runs },
		{ "Sold", fmt(stats.earned) },
		{ "Hops lost", stats.reverts },
		{ "Now", note },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("BiteForItems", {})

-- Hops flash the "Gameplay Paused" banner every few seconds. This hides the banner only: Player.GameplayPaused
-- still goes true, so every wait above stays. pcall'd because older clients error on the index.
pcall(function()
	game:GetService("GuiService"):SetGameplayPausedNotificationEnabled(false)
end)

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
	setBite(false)
	setBuy(false)
	setRebirth(false)
	setClaim(false)
	setQuest(false)
	pcall(function()
		game:GetService("GuiService"):SetGameplayPausedNotificationEnabled(true)
	end)
	dead = true
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().biteItemsStop = nil
end)

getgenv().biteItemsStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().biteItemsStop = nil
end
