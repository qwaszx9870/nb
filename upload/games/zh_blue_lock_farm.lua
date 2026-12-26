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

--[[ Blue Lock Farm -- roll lockers, open them into players, keep the plot at its best (132767904294856)

     ROLL     : RequestConveyorRoll is free and paced only by the game's own cooldown, so the
                belt rolls non-stop and the locker's Purchase prompt is pressed only for one your
                filter wants: a minimum tier (the locker) and/or a minimum variant (the
                mutation) -- each "this and above", in the game's own order -- or, optionally,
                any locker whose average pull beats your weakest slot by 25% and costs at most
                30 min of income. A wanted locker you can't afford yet is held on the belt
                while income will cover it inside those 30 min (both inputs). With Buy matches
                off, the belt stops on the first match (or 25%-better locker) and waits for
                you to buy it. The AutoConveyor
                gamepass is all client-side and fires these same two remotes; you don't need it.
     LOCKERS  : open every ready locker (OpenBoxOnDropper -- the player lands on that same
                slot), level every slotted player to your cap, swap a bag player that's better at the
                cap onto your weakest slot (else fire the game's own Equip Best),
                then place: an empty slot gets your richest locker; otherwise the richest locker
                whose average pull beats your weakest player by 25% (input) replaces it.
                A placed locker can't be taken back out (the only other action on it is the
                Robux skip), so it is never the thing replaced.
     LEVELS   : RequestPlayerUnitLevelUp takes the SLOT, not the player -- only players on the
                plot can level. Cheapest $ per $/ball gained goes first, up to your cap.
     SELL     : every tier below your pick, bar the variants you keep. The merchant only sells
                your held item or a whole category, so each tool is equipped and sold as
                "HeldItem". The category sells would
                take keepers with them and are deliberately not wired. A locker sells for
                exactly what it cost.
     CRATES   : the pile at your conveyor's end is picked up (PickupCrateBox) and sold at your
                plot's sell NPC (SellCrate) -- two remotes, no walking once the server allows it.
                Polish on: every crate goes into your polisher instead (DepositCrate), which
                pays it back +30% as a shiny crate at its own speed; shiny crates are collected
                (CollectPolisherCrate) and sold with Polish off too, so off drains the queue.
                A crate the polisher refuses is sold instead, F9 says why, and deposits pause
                for a minute.
     GRADES   : RerollPlayerUnitGrade REPLACES a slotted player's grade (an A can roll F), so
                one player is rolled until it reaches your stop grade, then the next -- best
                $/ball first, or only the ones you pick. Cash (10 drops of that player a roll)
                or Grade tokens. Probed: works from anywhere, one roll per round trip (faster
                fires are dropped by the server); 3 unconfirmed in a row switch it off.
     TOWER    : Infinity Tower is fought by the server (a floor per ~1.5s) from the team you
                send with StartInfinityTowerBattle -- one run at a time, rewards rolled per
                floor when the last unit dies. Keeps a run going on the highest ENABLED tower
                your team clears floor 1 of. The only "rotation" is the order of the four
                (slot 1 fights first); per tower, Auto equip best simulates your 5 strongest in
                all 120 orders with the game's own battle module, or you set the 4 slots.
                Towers appear as they unlock (floor 250 of the one before). Picks are saved.
     TRAITS   : RerollPlayerUnitTrait, 1 Trait token a roll (tower floors drop them), grading's
                pace. Rolls until a unit lands any target trait, then the next -- slotted best
                first, the tower team, or picks. Out of tokens waits. Unprobed on the wire.
     SPAWNS   : variant tokens (server-wide race, rarest first), grade tokens and potions,
                woken by the node's own Occupied attribute rather than a scan.
     UPGRADES : every cash upgrade the game ships, bought by payback: price / (income x the
                share it adds). Luck, open time and conveyor tier get a weighted share (config);
                polisher speed counts only while Polish is on and there's a queue.

     Nothing in the dump says which remotes the server range-checks, so every action that
     might be is tried from where you stand first, confirmed on the world moving, and hopped
     to (then back) only on a miss; two hop-cured misses make that action hop first. F9 says
     which way each one went. Not wired: SkipBoxOnDropper / Skip All / Recover (dev products).

     Executor only: the panel is Obsidian (panel_obsidian.lua), fetched with HttpGet, which
     Studio blocks. RightControl opens / closes it (so does the Zegion logo). The Settings tab
     saves the toggles as configs; tower and trait picks keep their own file (SAVE_FILE).
     Stop: getgenv().blueLockFarmStop() ]]

-- config ---------------------------------------------------------------------
local CALL_TIMEOUT = 8 -- an InvokeServer that hasn't returned by now is abandoned
local CONFIRM = 1.2 -- remote-first confirm window before hopping, plus PING_MULT x live ping
local PING_MULT = 3 -- a 220ms ping waits 1.2 + 0.66s; raise if F9 keeps saying "arrived late"
local HOP_LOG_GAP = 15 -- per action: how often F9 explains a teleport
local HOP_LIFT = 3 -- studs above a target to land
local HOP_SETTLE = 0.25 -- after a hop, for the position to reach the server
local HOP_CURES = 2 -- misses a hop cured, in a row, before an action hops first...
local HOP_PROBE = 10 -- ...and while hopping, every Nth call tries remote again

local ROLL_SLACK = 0.05 -- on top of the game's own roll cooldown
local ROLL_TIMEOUT = 2 -- waiting for RollId to move after a roll
-- minutes of income: a "beats my weakest" buy may cost at most this much, and a wanted but
-- unaffordable locker is held on the belt only if income covers it this fast
local MAX_WAIT = 30
local SMART_STOCK = 3 -- "beats my weakest slot" buys stop at this many unplaced lockers

local ROSTER_GAP = 0.3 -- between locker passes that did something
local ROSTER_IDLE = 2 -- ...and that didn't
local LEVEL_GAP = 0.12 -- between level-ups; the dump shows 0.1-0.2s landing fine
local LEVEL_BATCH = 25 -- level-ups per pass before re-planning
local EQUIP_GAP = 3.5 -- the game's own Equip Best button refuses faster than 3s
local EQUIP_SETTLE = 1 -- after Equip Best, for the slots to replicate
-- percent: a locker replaces your weakest player (and gets bought for it) only if its
-- average pull beats that player by this much at your cap
local MARGIN = 25
local SELL_BATCH = 10 -- tools sold per pass

local CRATE_GAP = 3 -- between pile checks; a pure attribute read
local CRATE_MIN = 20 -- balls in the pile before it's worth two remotes
local DEPOSIT_PARK = 60 -- after the polisher refuses a crate, sell straight for this long

local GRADE_SLACK = 0.05 -- on top of the game's own reroll cooldown, counted from the fire
local GRADE_IDLE = 1 -- between checks when there's nothing to roll or nothing to pay with
local GRADE_CONFIRM = 3 -- a roll's reply; the probe saw 0.72s, raise if lag trips the strikes
local GRADE_STRIKES = 3 -- unconfirmed rolls in a row before grading switches itself off
local UNITS_GAP = 2 -- between checks for a changed line-up (the grading Units list)
local TOWER_GAP = 3 -- between run checks; a live run ticks every 0.75-1.5s on its own
local TOWER_IDLE = 6 -- no battle tick for this long = maybe no run; one GetState to be sure
local TOWER_POOL = 5 -- strongest (damage x health) units tried in every order: 5 = 120 sims
local SIM_TICKS = 20000 -- sim cap per team; a run this long is one the tower can't end
local TOWER_STRIKES = 3 -- refused starts in a row before a tower is skipped for TOWER_PARK
local TOWER_PARK = 120
local ALL_UNITS_GAP = 15 -- between rebuilds of the every-player lists (4 slot rows a tower);
-- raise it if the Tower tab stutters while auto-sell churns players
local SAVE_FILE = "BlueLockFarm_settings.json" -- tower and trait picks survive a re-paste

local SPAWN_CONFIRM = 0.8 -- tokens are a race: shorter remote-first window
local SPAWN_IDLE = 5 -- safety-net sweep when no Occupied signal fired

local UPG_GAP = 2
local MAX_PAYBACK = 20 -- minutes; an upgrade that pays back slower waits
local LUCK_WEIGHT = 0.5 -- luck share counts as this much income share (can't be priced)
local OPEN_WEIGHT = 0.5 -- open-time share saved, same idea
local ROLL_WEIGHT = 0.5 -- conveyor tier: expected roll value share, same idea
local GENERIC_GAIN = 0.02 -- an upgrade this script has no model for

local AFK_BEAT = 60 -- the game's own AntiAfk sends you to a reserved server after 15 min idle
local REJOIN_DELAY = 3
local WATCHDOG = 25
local DASH_GAP = 1

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local player = Players.LocalPlayer

if getgenv and getgenv().blueLockFarmStop then
	getgenv().blueLockFarmStop() -- re-running must not stack a second panel or loop
end

local function log(msg)
	print("[bluelock] " .. msg)
end

local pending -- last line a loop wants on the status row; drained on Heartbeat
local function say(msg)
	pending = msg
end

local mark, markAt = "idle", os.clock()
local function step(what)
	mark, markAt = what, os.clock()
end

-- pcall doesn't bound a yield: an InvokeServer that never returns parks the thread for good.
local function callTimed(remote, timeout, ...)
	if not remote then
		return nil
	end
	local args = table.pack(...)
	local done, res
	task.spawn(function()
		local ok, a, b = pcall(function()
			return remote:InvokeServer(table.unpack(args, 1, args.n))
		end)
		res = ok and { a, b } or false
		done = true
	end)
	local deadline = os.clock() + (timeout or CALL_TIMEOUT)
	repeat
		task.wait()
	until done or os.clock() > deadline
	return done and res or nil
end

local function waitFor(fn, timeout)
	local deadline = os.clock() + timeout
	repeat
		local ok, yes = pcall(fn)
		if ok and yes then
			return true
		end
		task.wait()
	until os.clock() > deadline
	return false
end

-- world ----------------------------------------------------------------------
-- The game's own modules, required rather than copied: prices, odds, the $/ball formula and
-- the save-data mirror all move with a balance patch.
local function shared(...)
	local ok, mod = pcall(function(...)
		local at = ReplicatedStorage
		for _, name in ipairs({ ... }) do
			at = at:WaitForChild(name, 10)
		end
		return require(at)
	end, ...)
	return ok and type(mod) == "table" and mod or nil
end

local Data = shared("Client", "Data", "ClientDataManager")
local BoxService = shared("Shared", "Services", "BoxService")
local UnitService = shared("Shared", "Services", "PlayerUnitService")
local InventoryService = shared("Shared", "Services", "InventoryService")
local CurrencyService = shared("Shared", "Services", "CurrencyService")
local ItemService = shared("Shared", "Services", "ItemService")
local Boxes = shared("Shared", "Core", "Storage", "Game", "BoxesLibrary")
local Variants = shared("Shared", "Core", "Storage", "Game", "VariantsLibrary")
local Upgrades = shared("Shared", "Core", "Storage", "Game", "UpgradesLibrary")
local Collectables = shared("Shared", "Core", "Storage", "Game", "CollectableObjectsLibrary")
local GradeService = shared("Shared", "Services", "GradeService") -- optional: grading refuses without it
local Grades = shared("Shared", "Core", "Storage", "Game", "GradesLibrary")
-- optional: the tower and traits refuse to start without them
local TowerService = shared("Shared", "Services", "InfinityTowerService")
local TowerBattle = shared("Shared", "Services", "InfinityTowerBattleService")
local Floors = shared("Shared", "Core", "Storage", "Game", "InfinityTowerFloorsLibrary")
local TraitService = shared("Shared", "Services", "TraitService")
local Traits = shared("Shared", "Core", "Storage", "Game", "TraitsLibrary")
local Constants = shared("Shared", "Constants")
local HitboxUtils = shared("Shared", "Utility", "HitboxUtils")
local NumberUtils = shared("Shared", "Utility", "NumberUtils")

if not (Data and BoxService and UnitService and InventoryService and Boxes and Variants and Upgrades and Constants and HitboxUtils) then
	warn("[bluelock] this isn't Blue Lock Farm, or the client hasn't booted")
	return
end

local Remotes = ReplicatedStorage:WaitForChild("Remotes", 10)
local R = setmetatable({}, {
	__index = function(t, name)
		local r = Remotes and Remotes:FindFirstChild(name)
		rawset(t, name, r)
		return r
	end,
})

local function data()
	return Data.GetData()
end
local function cash()
	local d = data()
	return d and d.Currency and d.Currency.Cash or 0
end
local function money(n)
	local ok, s = pcall(NumberUtils.AbbreviateNumber, n)
	return "$" .. (ok and s or tostring(math.floor(n)))
end

-- Per-tower and trait picks, one JSON file in the executor's workspace. Optional: no file
-- API means the picks last the session.
local HttpService = game:GetService("HttpService")
local saved = {}
pcall(function()
	if isfile and isfile(SAVE_FILE) then
		saved = HttpService:JSONDecode(readfile(SAVE_FILE))
	end
end)
if type(saved) ~= "table" then
	saved = {}
end
local function save()
	if writefile then
		pcall(function()
			writefile(SAVE_FILE, HttpService:JSONEncode(saved))
		end)
	end
end

-- Your plot's parts by tag + the game's own getInstPlot, never by path.
local function mine(inst)
	local ok, plot = pcall(HitboxUtils.getInstPlot, inst)
	return ok and plot ~= nil and plot.Name == player.Name
end
local function tagged(tag)
	for _, v in ipairs(CollectionService:GetTagged(tag)) do
		if mine(v) then
			return v
		end
	end
end
local function posOf(inst)
	if not inst then
		return nil
	end
	local ok, p = pcall(function()
		return inst:IsA("Model") and inst:GetPivot().Position or inst.Position
	end)
	return ok and p or nil
end

local function slots()
	local out = {}
	for _, p in ipairs(CollectionService:GetTagged("DropperBasePart")) do
		if p:GetAttribute("Unlocked") and mine(p) then
			table.insert(out, p)
		end
	end
	return out
end

local function backpack()
	return player:FindFirstChildOfClass("Backpack")
end
local function findTool(match)
	for _, holder in ipairs({ backpack(), player.Character }) do
		for _, t in ipairs(holder and holder:GetChildren() or {}) do
			if t:IsA("Tool") and match(t) then
				return t
			end
		end
	end
end

local function boxCount(box, variant)
	local inv = data().Inventory
	local b = inv and inv.Boxes and inv.Boxes[box]
	return b and b[variant] and b[variant].Amount or 0
end
local function crates()
	return data().Crates or {}
end

-- value ------------------------------------------------------------------------
-- $/ball is the game's own GetPlayerUnitCashPerDrop. Everything is compared at the level
-- auto-upgrade will take it to, so a fresh level-1 pull isn't judged against a levelled one.
local roster = { open = false, place = false, level = false, equip = false, sellLockers = false, sellUnits = false, cap = 10 }

local function value(name, variant, level, grade, trait)
	local ok, v = pcall(UnitService.GetPlayerUnitCashPerDrop, nil, {
		PlayerUnitName = name,
		PlayerUnitVariant = variant or "Normal",
		PlayerUnitLevel = level or 1,
		PlayerUnitGrade = grade,
		PlayerUnitTrait = trait, -- Fortune / Midas multiply cash
	})
	return ok and v or 0
end
local function target()
	return roster.level and roster.cap or 1
end
local function potential(name, variant, level, grade)
	return value(name, variant, math.max(level or 1, target()), grade)
end
local function slotPotential(p)
	return potential(p:GetAttribute("PlayerUnitName"), p:GetAttribute("PlayerUnitVariant"), p:GetAttribute("PlayerUnitLevel"), p:GetAttribute("PlayerUnitGrade"))
end

-- A locker's unit is its box's PlayerUnits by Chance (sums to 100); its variant is the locker's.
local function boxEV(box, variant)
	local b = Boxes[box]
	if not b then
		return 0
	end
	local ev = 0
	for unit, u in pairs(b.PlayerUnits) do
		ev = ev + (u.Chance or 0) / 100 * value(unit, variant, target())
	end
	return ev
end
-- boxEV reads Chance as a percentage; the library builds it from a table that sums to 100.
-- A patch that changes that would skew every locker ranking quietly, so say so once.
for name, b in pairs(Boxes) do
	local sum = 0
	for _, u in pairs(b.PlayerUnits or {}) do
		sum = sum + (u.Chance or 0)
	end
	if math.abs(sum - 100) > 0.5 then
		warn(("[bluelock] %s unit chances sum to %s, not 100 -- locker values are off"):format(name, sum))
	end
end

local function weakest()
	local best, bestV
	for _, p in ipairs(slots()) do
		if p:GetAttribute("Type") == "PlayerUnit" then
			local v = slotPotential(p)
			if not bestV or v < bestV then
				best, bestV = p, v
			end
		end
	end
	return best, bestV
end

local function incomePerSec()
	local total = 0
	for _, p in ipairs(slots()) do
		if p:GetAttribute("Type") == "PlayerUnit" then
			total = total
				+ value(p:GetAttribute("PlayerUnitName"), p:GetAttribute("PlayerUnitVariant"), p:GetAttribute("PlayerUnitLevel"), p:GetAttribute("PlayerUnitGrade"))
		end
	end
	local ok, mult = pcall(CurrencyService.GetCurrencyMultiplier, player, "Cash")
	return total / (Constants.DROP_COOLDOWN or 4) * (ok and mult or 1)
end

-- Every locker stack in the bag: { box, variant, amount, ev }.
local function lockers()
	local out = {}
	for box, variants in pairs((data().Inventory or {}).Boxes or {}) do
		for variant, v in pairs(variants) do
			if (v.Amount or 0) > 0 then
				table.insert(out, { box = box, variant = variant, amount = v.Amount, ev = boxEV(box, variant) })
			end
		end
	end
	return out
end
local function lockersWaiting()
	local n = 0
	for _, l in ipairs(lockers()) do
		n = n + l.amount
	end
	return n
end

local function emptySlot()
	for _, p in ipairs(slots()) do
		local t = p:GetAttribute("Type")
		if t ~= "Box" and t ~= "PlayerUnit" then
			return p
		end
	end
end

-- A locker is worth your weakest slot when its average pull beats that player by MARGIN%,
-- both at your cap. Every player scales by the same 1.18^level, so the level drops out.
-- One rule for the roll and the placer, so nothing gets bought that then never goes down.
local function beats(box, variant, w)
	return w ~= nil and Boxes[box] ~= nil and boxEV(box, variant) >= slotPotential(w) * (1 + MARGIN / 100)
end
-- Price brake and hold limit: MAX_WAIT minutes of income.
local function withinWait(amount)
	return amount <= incomePerSec() * MAX_WAIT * 60
end

-- Tiers in the game's own Index order, variants rarest last; both shown by display name.
-- rank() is the position in that order -- what "at least" and "below" compare.
local TIERS, VARIANTS, tierKey, variantKey = {}, {}, {}, {}
local tierRank, variantRank = {}, {}
do
	local list = {}
	for key, b in pairs(Boxes) do
		table.insert(list, { key = key, name = b.DisplayName or key, rank = b.Index or 0 })
	end
	table.sort(list, function(a, b)
		return a.rank < b.rank
	end)
	for i, e in ipairs(list) do
		table.insert(TIERS, e.name)
		tierKey[e.name] = e.key
		tierRank[e.key] = i
	end
	list = {}
	for key, v in pairs(Variants) do
		table.insert(list, { key = key, name = v.DisplayName or key, rank = v.Multiplier or 0 })
	end
	table.sort(list, function(a, b)
		return a.rank < b.rank
	end)
	for i, e in ipairs(list) do
		table.insert(VARIANTS, e.name)
		variantKey[e.name] = e.key
		variantRank[e.key] = i
	end
end
local ANY, NOTHING = "Any", "Nothing"

-- movement -------------------------------------------------------------------
local move = { tp = true, back = true, park = false }

local function root()
	local c = player.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end
local function humanoid()
	local c = player.Character
	return c and c:FindFirstChildOfClass("Humanoid")
end
local function hop(pos)
	local c = player.Character
	if not (c and pos) then
		return false
	end
	local ok = pcall(function()
		c:PivotTo(CFrame.new(pos + Vector3.new(0, HOP_LIFT, 0)))
	end)
	waitFor(function()
		return not player.GameplayPaused
	end, 3)
	return ok
end
local function goHome(back)
	if move.park then
		local station = posOf(tagged("RollConveyorPart"))
		if station then
			return hop(station + Vector3.new(0, 0, 6))
		end
	end
	if move.back and back and player.Character then
		pcall(function()
			player.Character:PivotTo(back)
		end)
	end
end

-- Everything that moves you or swaps the held tool shares one claim, re-entrant for the
-- thread holding it (a sell holds it, and its hop fallback claims again). Returns whether it RAN.
local owner
local function claim(fn)
	local me = coroutine.running()
	if owner == me then
		fn()
		return true
	end
	if owner then
		return false
	end
	owner = me
	local ok, err = pcall(fn)
	owner = nil
	if not ok then
		warn("[bluelock] claimed work failed: " .. tostring(err))
	end
	return true
end

-- One shape for every remote that might be range-checked: fire from where you are, confirm
-- on the world moving, on a miss hop next to `where`, fire again, go home. Returns true
-- (landed), false (refused either way), nil (someone else is moving you -- try later).
--
-- The remote-first window grows with live ping: a fixed 1.2s read every lag spike as "must
-- be range-checked" and teleported for an answer that was merely late.
local pingStat
pcall(function()
	pingStat = game:GetService("Stats").Network.ServerStatsItem["Data Ping"]
end)
local function pingMs()
	local ok, ms = pcall(function()
		return pingStat:GetValue()
	end)
	return ok and tonumber(ms) or 0
end

local route = {}
local function act(key, where, fire, confirm, timeout)
	local r = route[key]
	if not r then
		r = { hopFirst = false, cured = 0, n = 0, logged = -math.huge }
		route[key] = r
	end
	r.n = r.n + 1
	local remoteFirst = not r.hopFirst or r.n % HOP_PROBE == 0
	local window = (timeout or CONFIRM) + pingMs() / 1000 * PING_MULT
	if remoteFirst then
		pcall(fire)
		if waitFor(confirm, window) then
			if r.hopFirst then
				r.hopFirst = false
				log(key .. " works from anywhere again")
			end
			r.cured = 0
			return true
		end
	end
	if not (move.tp and where) then
		return false
	end
	local ok, lateRemote = false, false
	local ran = claim(function()
		local rt = root()
		local back = rt and rt.CFrame
		if not hop(where) then
			return
		end
		task.wait(HOP_SETTLE)
		local okC, early = pcall(confirm)
		if okC and early then -- a late answer to the remote try must not be paid twice
			lateRemote = remoteFirst
		else
			pcall(fire)
		end
		ok = waitFor(confirm, window)
		goHome(back)
	end)
	if not ran then
		return nil
	end
	-- A late answer to the remote try is lag, not range: the hop proved nothing, so it must
	-- not count toward hopping first (under a laggy connection it flapped every few rolls).
	if ok and remoteFirst and not lateRemote then
		r.cured = r.cured + 1
		if r.cured >= HOP_CURES and not r.hopFirst then
			r.hopFirst = true
			log(key .. " is range-checked -- hopping first from now on")
		end
	end
	-- Every teleport says why, once per HOP_LOG_GAP per action.
	if os.clock() - r.logged > HOP_LOG_GAP then
		r.logged = os.clock()
		local why = remoteFirst and ("no answer in %.1fs from where you stood (ping %dms)"):format(window, pingMs()) or "hopping first"
		local verdict
		if lateRemote then
			verdict = "that answer arrived during the teleport: lag, not range -- teleport wasted"
		elseif ok and remoteFirst then
			verdict = ("landed only after it: looks range-checked (%d/%d before hopping first)"):format(r.cured, HOP_CURES)
		elseif ok then
			verdict = "landed"
		else
			verdict = "refused there too: not a range problem"
		end
		log(("%s teleported -- %s; %s"):format(key, why, verdict))
	end
	return ok
end

-- Equip, run, unequip -- inside the claim, because two loops holding different tools
-- would each sell the other's.
local function holding(tool, fn)
	return claim(function()
		local hum = humanoid()
		if not (hum and tool and tool.Parent) then
			return
		end
		pcall(hum.EquipTool, hum, tool)
		waitFor(function()
			return tool.Parent == player.Character
		end, 1)
		fn()
		pcall(hum.UnequipTools, hum)
	end)
end

-- loops ----------------------------------------------------------------------
-- A generation counter per loop, in the loop's own table. Only the current generation may
-- end itself; alive() lets a long pass bail mid-list.
local loops = {}
local function looper(name, body, gapFn)
	local L = { name = name, on = false, gen = 0, inBody = false }
	function L.set(on)
		L.on = on
		L.gen = L.gen + 1
		if not on then
			return
		end
		local mine_ = L.gen
		task.spawn(function()
			local function alive()
				return L.on and L.gen == mine_
			end
			while alive() do
				L.inBody = true
				local ok, err = pcall(body, alive)
				L.inBody = false
				if not ok then
					warn(("[bluelock] %s loop: %s"):format(name, tostring(err)))
				end
				if alive() then
					task.wait(gapFn())
				end
			end
		end)
	end
	table.insert(loops, L)
	return L
end

local stats = { rolls = 0, bought = 0, opened = 0, levels = 0, placed = 0, replaced = 0, soldL = 0, soldU = 0, crates = 0, polished = 0, grades = 0, traits = 0, towerRuns = 0, towerEnds = 0, spawns = 0, lost = 0, upgrades = 0 }
local reserve = 0 -- every spender keeps this much cash

-- roll -----------------------------------------------------------------------
-- saving: the price of a pull Buy matches is holding until income covers it (MAX_WAIT at
-- most). Levels and upgrades leave it alone on top of your reserve, or they'd spend every
-- dollar the hold is waiting for. A Buy-off stop never saves: it has no end.
-- minTier / minVariant: game keys, nil = Any.
local roll = { buy = true, minTier = nil, minVariant = nil, either = false, smart = false, seenId = nil, judged = false, lastRoll = 0, saving = 0 }

-- "At least this tier" / "at least this variant"; both on Any matches nothing.
local function matches(box, variant)
	local mt, mv = roll.minTier, roll.minVariant
	if not (mt or mv) then
		return false
	end
	local t = mt ~= nil and (tierRank[box] or 0) >= tierRank[mt]
	local v = mv ~= nil and (variantRank[variant] or 0) >= variantRank[mv]
	if roll.either then
		return t or v
	end
	return (t or not mt) and (v or not mv)
end
do -- self-check: ranks follow the game's own order (Team Z lowest, Normal lowest)
	local low, high = tierKey[TIERS[1]], tierKey[TIERS[#TIERS]]
	roll.minTier, roll.minVariant = tierKey[TIERS[2]], nil
	assert(not matches(low, "Normal") and matches(high, "Normal"), "min tier compare")
	roll.minTier, roll.minVariant = nil, variantKey[VARIANTS[2]]
	assert(not matches(low, variantKey[VARIANTS[1]]) and matches(low, variantKey[VARIANTS[#VARIANTS]]), "min variant compare")
	roll.minTier, roll.minVariant = nil, nil
	assert(not matches(high, variantKey[VARIANTS[#VARIANTS]]), "Any + Any buys nothing")
end

local function wanted(box, variant)
	if matches(box, variant) then
		return true
	end
	if not roll.smart then
		return false
	end
	-- Only lockers the placer would actually use count toward the stock; a hunted keeper
	-- that sits in the bag mustn't switch the income rule off.
	local empty, w = emptySlot() ~= nil, weakest()
	local stock = 0
	for _, l in ipairs(lockers()) do
		if empty or beats(l.box, l.variant, w) then
			stock = stock + l.amount
		end
	end
	-- The price brake is for replacements only: a hunted locker is one you asked for, and an
	-- empty slot earns nothing (an empty plot's income is 0, which would brake every buy).
	if stock >= SMART_STOCK then
		return false
	end
	return empty or (beats(box, variant, w) and withinWait(BoxService.GetBoxPrice(box, variant)))
end

-- Every rule the belt judges a locker by, evaluated and worded: the Belt row redraws it live
-- while the belt is stopped, and F9 gets it once per stop.
local function tierName(key)
	return key and Boxes[key] and Boxes[key].DisplayName or tostring(key)
end
local function variantName(key)
	return key and Variants[key] and Variants[key].DisplayName or tostring(key)
end
local function explain(box, variant)
	local lines = {}
	local okP, price = pcall(BoxService.GetBoxPrice, box, variant)
	price = okP and price or 0
	local short = price + reserve - cash()
	local inc = incomePerSec()
	table.insert(
		lines,
		("%s %s -- price %s, cash %s%s"):format(
			variantName(variant),
			tierName(box),
			money(price),
			money(cash()),
			short > 0 and (", %s short (~%sm of income)"):format(money(short), inc > 0 and tostring(math.ceil(short / inc / 60)) or "?") or ", affordable"
		)
	)
	local mt, mv = roll.minTier, roll.minVariant
	if mt or mv then
		local parts = {}
		if mt then
			table.insert(parts, ("tier %s %s min %s"):format(tierName(box), (tierRank[box] or 0) >= tierRank[mt] and ">=" or "<", tierName(mt)))
		end
		if mv then
			table.insert(parts, ("variant %s %s min %s"):format(variantName(variant), (variantRank[variant] or 0) >= variantRank[mv] and ">=" or "<", variantName(mv)))
		end
		table.insert(lines, ("filter (%s): %s -> %s"):format(roll.either and "OR" or "AND", table.concat(parts, ", "), matches(box, variant) and "MATCH" or "no match"))
	else
		table.insert(lines, "filter: Any + Any -> matches nothing")
	end
	if not roll.smart then
		table.insert(lines, "better than weakest: off")
	else
		local w = weakest()
		if not w then
			table.insert(lines, "better than weakest: no player on a slot to compare with")
		else
			local ev, wv = boxEV(box, variant), slotPotential(w)
			local gain = wv > 0 and (ev / wv - 1) * 100 or math.huge
			table.insert(
				lines,
				("better than weakest: avg pull %s/ball vs slot %s (%s %s L%d grade %s) %s/ball, both at L%d = %+.0f%% (need +%s%%) -> %s"):format(
					money(ev),
					w.Name,
					variantName(w:GetAttribute("PlayerUnitVariant")),
					tostring(w:GetAttribute("PlayerUnitName")),
					w:GetAttribute("PlayerUnitLevel") or 1,
					tostring(w:GetAttribute("PlayerUnitGrade") or "-"),
					money(wv),
					target(),
					gain,
					tostring(MARGIN),
					beats(box, variant, w) and "BEATS" or "no"
				)
			)
		end
	end
	return table.concat(lines, "\n")
end

-- "bought", "skip", "match" (Buy off: stop here for you), "poor" (can't afford), "full",
-- or false (the server said no)
local function judge(part)
	local box, variant = part:GetAttribute("BoxName"), part:GetAttribute("Variant") or "Normal"
	if not roll.buy then
		-- You're buying by hand, so stop on the margin alone: no stock cap, no price brake (you
		-- judge the price), and no empty-slot rule, or an empty slot would stop every roll.
		local stop = box and (matches(box, variant) or (roll.smart and beats(box, variant, weakest())))
		return stop and "match" or "skip", box, variant
	end
	if not (box and wanted(box, variant)) then
		return "skip"
	end
	local price = BoxService.GetBoxPrice(box, variant)
	if cash() - price < reserve then
		return "poor", box, variant, price
	end
	if not (BoxService.HasBoxInventorySpace(player, 1) and InventoryService.HasInventorySpace(player, 1)) then
		return "full", box, variant
	end
	local before = boxCount(box, variant)
	step("buy " .. box .. " " .. variant)
	-- The bare remote is ignored (probed: cash and lockers untouched, from anywhere); the
	-- server wants the locker's own Purchase prompt pressed, which the game pairs with it.
	local ok = act("buy", posOf(part), function()
		local prompt = part:FindFirstChildWhichIsA("ProximityPrompt", true)
		if prompt and fireproximityprompt then
			fireproximityprompt(prompt)
		end
		R.PurchaseConveyorRoll:FireServer()
	end, function()
		return boxCount(box, variant) > before
	end)
	if ok then
		stats.bought = stats.bought + 1
		log(("bought %s %s for %s"):format(variant, box, money(price)))
		return "bought", box, variant
	end
	return false, box, variant
end

local rollLoop = looper("roll", function()
	local part = tagged("RollConveyorPart")
	if not part then
		say("no roll station on your plot yet")
		return
	end
	if player:GetAttribute("TutorialConveyorLock") then
		say("finish the game's tutorial first -- the belt is locked")
		return
	end
	local id = part:GetAttribute("RollId")
	if id ~= roll.seenId then
		roll.seenId, roll.judged, roll.heldCount, roll.stoppedOn = id, false, nil, nil
	end
	if not roll.judged then
		roll.saving = 0
		local verdict, box, variant, price = judge(part)
		local short = verdict == "poor" and price + reserve - cash()
		if verdict == "match" then
			-- No saving here: this hold has no end until you buy by hand, and reserving its
			-- price froze every level-up behind a 400M B11 Overflow nobody was buying.
			-- Buy matches is off: the belt stops on your pick and waits. Buying it by hand
			-- moves your locker count (the RollId doesn't), and that's when rolling resumes.
			local have = boxCount(box, variant)
			if not roll.heldCount then
				roll.heldCount = have
				roll.stoppedOn = { box = box, variant = variant }
				log(("belt STOPPED until you buy it:\n%s"):format(explain(box, variant)))
			end
			-- Follow the count DOWN: Auto place / Auto sell can take one of these out of the
			-- bag while you wait, and then your buy only brings it back level -- never above.
			roll.heldCount = math.min(roll.heldCount or have, have)
			if have <= roll.heldCount then
				say(("%s %s on the belt -- buy it to keep rolling"):format(variant, box))
				return
			end
		elseif short and withinWait(short) then
			roll.saving = price
			say(("holding %s %s on the belt -- %s short"):format(variant, box, money(short)))
			return
		elseif verdict == "full" then
			say("locker inventory full -- rolling on, buying nothing")
		end
		if roll.stoppedOn then
			roll.lastStop = ("%s %s (released -- rolling again)"):format(variantName(roll.stoppedOn.variant), tierName(roll.stoppedOn.box))
		end
		roll.judged, roll.stoppedOn = true, nil
	end
	local cd = BoxService.GetConveyorRollCooldown(player) + ROLL_SLACK
	local untilT = part:GetAttribute("RollCooldownUntil")
	local wait_ = math.max(roll.lastRoll + cd - os.clock(), untilT and untilT - workspace:GetServerTimeNow() or 0)
	if wait_ > 0 then
		task.wait(wait_)
	end
	step("roll")
	roll.lastRoll = os.clock()
	R.RequestConveyorRoll:FireServer()
	if waitFor(function()
		return part:GetAttribute("RollId") ~= id
	end, ROLL_TIMEOUT) then
		stats.rolls = stats.rolls + 1
	end
end, function()
	return 0.05
end)

-- lockers --------------------------------------------------------------------
-- One thread for the whole roster, in the order the request asks for: open -> level ->
-- Equip Best -> place -> sell. Two threads would have Equip Best moving a player the sell
-- pass is holding, so they don't get two.
local sell = { below = nil, keep = {}, guard = true } -- below: tier key, nil = sell nothing
local lastEquip = -math.huge

local function openReady(alive)
	local did = false
	for _, p in ipairs(slots()) do
		if not alive() then
			break
		end
		if p:GetAttribute("Type") == "Box" and BoxService.IsBoxReady(p:GetAttribute("BoxName"), p:GetAttribute("PlacedAt"), p:GetAttribute("Variant")) then
			step("open slot " .. p.Name)
			local res
			local ok = act("open", p.Position, function()
				res = callTimed(R.OpenBoxOnDropper, CALL_TIMEOUT, p)
			end, function()
				return p:GetAttribute("Type") == "PlayerUnit"
			end)
			if ok then
				stats.opened = stats.opened + 1
				did = true
				log(("opened slot %s: %s %s"):format(p.Name, tostring(p:GetAttribute("PlayerUnitVariant")), tostring(p:GetAttribute("PlayerUnitName") or (res and res[1]))))
			end
		end
	end
	return did
end

local function levelUp(alive)
	local cands = {}
	local maxL = math.min(roster.cap, Constants.MaxPlayerUnitLevel or 50)
	for _, p in ipairs(slots()) do
		local name = p:GetAttribute("PlayerUnitName")
		local lvl = p:GetAttribute("PlayerUnitLevel") or 1
		if p:GetAttribute("Type") == "PlayerUnit" and name and lvl < maxL then
			local variant, grade, trait = p:GetAttribute("PlayerUnitVariant"), p:GetAttribute("PlayerUnitGrade"), p:GetAttribute("PlayerUnitTrait")
			-- (player, unit, target level) -- DropperPlayerUnitHandler's own call shape
			local ok, cost = pcall(UnitService.GetLevelUpgradeCost, player, {
				PlayerUnitName = name,
				PlayerUnitVariant = variant,
				PlayerUnitGrade = grade,
				PlayerUnitTrait = trait,
			}, lvl + 1)
			cost = ok and tonumber(cost) or nil
			local gain = value(name, variant, lvl + 1, grade, trait) - value(name, variant, lvl, grade, trait)
			if cost and gain > 0 then
				table.insert(cands, { p = p, lvl = lvl, cost = cost, ratio = cost / gain })
			end
		end
	end
	table.sort(cands, function(a, b)
		return a.ratio < b.ratio
	end)
	local n, why = 0, nil
	for _, c in ipairs(cands) do
		if n >= LEVEL_BATCH or not alive() then
			break
		end
		local label = ("slot %s (%s L%d -> %d, %s)"):format(c.p.Name, tostring(c.p:GetAttribute("PlayerUnitName")), c.lvl, c.lvl + 1, money(c.cost))
		if cash() - c.cost >= reserve + roll.saving then
			step("level " .. label)
			local ok = act("level", c.p.Position, function()
				R.RequestPlayerUnitLevelUp:FireServer(c.p)
			end, function()
				return (c.p:GetAttribute("PlayerUnitLevel") or 1) > c.lvl
			end)
			if ok then
				n = n + 1
				stats.levels = stats.levels + 1
				task.wait(LEVEL_GAP)
			else
				why = why or ("%s: %s"):format(label, ok == nil and "busy teleporting elsewhere" or "server didn't take it")
			end
		elseif cash() - c.cost >= reserve then
			why = why or ("%s: saving %s for the locker held on the belt"):format(label, money(roll.saving))
		else
			why = why or ("%s: short %s"):format(label, money(c.cost + reserve - cash()))
		end
	end
	-- Say why a pass levelled nothing, once per new reason -- "it just doesn't level" otherwise
	-- has nothing in F9 to go on.
	if n == 0 and why and why ~= roster.lastWhy then
		roster.lastWhy = why
		log("not levelling -- " .. why)
		say("not levelling -- " .. why)
	elseif n > 0 then
		roster.lastWhy = nil
	end
	return n > 0
end

-- The game's Equip Best ranks by $/ball NOW; this script ranks at your level cap. They
-- disagree about a fresh level-1 pull, and Equip Best would bench it -- in the bag, where it
-- can't be levelled. So it fires only when some bag player beats your weakest slot both ways
-- (or a slot is empty), i.e. only swaps this script would make itself.
local disagreeLogged = {}
local function equipAgrees()
	local bag = {}
	for guid, u in pairs(data().PlayerUnits or {}) do
		if not u.Equipped then
			bag[guid] = u
		end
	end
	if next(bag) == nil then
		return false
	end
	if emptySlot() then
		return true, "a slot is empty"
	end
	-- The slot Equip Best would give up is the one lowest RIGHT NOW -- usually a fresh pull.
	-- Both tests are against that same slot, or a bag player that only beats some other slot
	-- at the cap would still get the fresh pull benched.
	local low, lowNow
	for _, p in ipairs(slots()) do
		if p:GetAttribute("Type") == "PlayerUnit" then
			local now = value(p:GetAttribute("PlayerUnitName"), p:GetAttribute("PlayerUnitVariant"), p:GetAttribute("PlayerUnitLevel"), p:GetAttribute("PlayerUnitGrade"))
			if not lowNow or now < lowNow then
				low, lowNow = p, now
			end
		end
	end
	if not low then
		return false -- every slot is a locker opening; nothing to swap
	end
	local lowPot = slotPotential(low)
	for guid, u in pairs(bag) do
		local now = value(u.PlayerUnitName, u.Variant, u.Level, u.Grade)
		local pot = potential(u.PlayerUnitName, u.Variant, u.Level, u.Grade)
		if now > lowNow and pot > lowPot then
			return true, ("%s %s L%d beats slot %s (%s)"):format(tostring(u.Variant), u.PlayerUnitName, u.Level or 1, low.Name, tostring(low:GetAttribute("PlayerUnitName")))
		elseif now > lowNow and not disagreeLogged[guid] then
			disagreeLogged[guid] = true
			log(("held Equip Best: it would swap %s %s (L%d) in for slot %s (%s), which is better at level %d"):format(
				tostring(u.Variant),
				u.PlayerUnitName,
				u.Level or 1,
				low.Name,
				tostring(low:GetAttribute("PlayerUnitName")),
				target()
			))
		end
	end
	return false
end

-- Once every slotted player is at the cap, "best now" and "best at the cap" are the same
-- ranking for the whole plot, so the game's own Equip Best can't bench a pull that's still
-- levelling -- let it arrange the plot its way, once per line-up. The signature is the
-- players, not their slots, so the game's own shuffle doesn't read as a new line-up.
local settledSig
local function settled()
	local maxL = math.min(roster.cap, Constants.MaxPlayerUnitLevel or 50)
	local who = {}
	for _, p in ipairs(slots()) do
		if p:GetAttribute("Type") == "PlayerUnit" then
			local lvl = p:GetAttribute("PlayerUnitLevel") or 1
			if roster.level and lvl < maxL then
				return nil -- still levelling: the gate alone decides
			end
			table.insert(who, ("%s/%s/%d"):format(tostring(p:GetAttribute("PlayerUnitName")), tostring(p:GetAttribute("PlayerUnitVariant")), lvl))
		end
	end
	if #who == 0 then
		return nil
	end
	table.sort(who)
	return table.concat(who, ";")
end

-- The one swap Equip Best can never make: a bag player better only at the cap (a fresh L1
-- pull that got benched) loses on $/ball now, so the game's ranking never puts it back --
-- and in the bag it can't level. Pick up the weakest slot and place it there by hand.
local function swapIn()
	local w, wv = weakest()
	if not w or emptySlot() or not InventoryService.HasInventorySpace(player, 1) then
		return false -- an empty slot is Equip Best's job
	end
	local guid, u, uv
	for g, x in pairs(data().PlayerUnits or {}) do
		if not x.Equipped then
			local v = potential(x.PlayerUnitName, x.Variant, x.Level, x.Grade)
			if v > wv and (not uv or v > uv) then
				guid, u, uv = g, x, v
			end
		end
	end
	if not guid then
		return false
	end
	local label = ("%s %s L%d"):format(tostring(u.Variant), u.PlayerUnitName, u.Level or 1)
	step("swap in " .. label)
	if not act("remove", w.Position, function()
		R.RemovePlayerUnitFromDropper:FireServer(w)
	end, function()
		return w:GetAttribute("Type") ~= "PlayerUnit"
	end) then
		return false
	end
	local function fire()
		R.PlacePlayerUnitOnDropper:FireServer(w, guid)
	end
	local function landed()
		return w:GetAttribute("Type") == "PlayerUnit" and w:GetAttribute("PlayerUnitName") == u.PlayerUnitName
	end
	-- The game's Place reads the held tool, like lockers; hold it in case the server checks.
	local tool = findTool(function(t)
		return t:GetAttribute("InventoryKey") == guid
	end)
	local ok
	if tool then
		holding(tool, function()
			ok = act("place", w.Position, fire, landed)
		end)
	else
		ok = act("place", w.Position, fire, landed)
	end
	if ok then
		log(("swapped %s onto slot %s -- better at level %d than what was there"):format(label, w.Name, target()))
	end
	return ok == true
end

local function equipBest()
	if os.clock() - lastEquip < EQUIP_GAP then
		return false
	end
	if swapIn() then
		lastEquip = os.clock()
		return true
	end
	local yes, why = equipAgrees()
	if not yes then
		local sig = settled()
		if not sig or sig == settledSig then
			return false
		end
		settledSig = sig
		yes, why = true, ("every slotted player is at level %d -- letting the game arrange the plot"):format(target())
	end
	step("equip best")
	log("Equip Best -- " .. why)
	lastEquip = os.clock()
	pcall(function()
		R.EquipBestPlayerUnits:FireServer()
	end)
	task.wait(EQUIP_SETTLE)
	return true
end

-- An empty slot loses nothing, so it takes the richest locker. A replacement takes the
-- richest locker that beats your weakest player by MARGIN%.
local function placeLocker()
	local bag = lockers()
	if #bag == 0 then
		return false
	end
	local slot, replacing, pick = emptySlot(), false, nil
	if slot then
		for _, l in ipairs(bag) do
			if not pick or l.ev > pick.ev then
				pick = l
			end
		end
	else
		local w = weakest()
		for _, l in ipairs(bag) do
			if beats(l.box, l.variant, w) and (not pick or l.ev > pick.ev) then
				pick = l
			end
		end
		if not (pick and InventoryService.HasInventorySpace(player, 1)) then
			return false
		end
		step("free slot " .. w.Name)
		if not act("remove", w.Position, function()
			R.RemovePlayerUnitFromDropper:FireServer(w)
		end, function()
			return w:GetAttribute("Type") ~= "PlayerUnit"
		end) then
			return false
		end
		slot, replacing = w, true
	end
	local box, variant = pick.box, pick.variant
	step(("place %s %s on slot %s"):format(variant, box, slot.Name))
	local function fire()
		R.PlaceBoxOnDropper:FireServer(slot, box, variant)
	end
	local function landed()
		return slot:GetAttribute("Type") == "Box"
	end
	-- The game's own Place reads the held tool; the remote carries the names anyway, but
	-- holding the matching locker costs nothing and covers a server that checks.
	local tool = findTool(function(t)
		return t:GetAttribute("InventoryType") == "Box" and t.Name == box and (t:GetAttribute("Variant") or "Normal") == variant
	end)
	local ok
	if tool then
		holding(tool, function()
			ok = act("place", slot.Position, fire, landed)
		end)
	else
		ok = act("place", slot.Position, fire, landed)
	end
	if ok then
		stats.placed = stats.placed + 1
		stats.replaced = stats.replaced + (replacing and 1 or 0)
		log(("placed %s %s on slot %s%s"):format(variant, box, slot.Name, replacing and " (replaced the weakest)" or ""))
	end
	return ok == true
end

local function sellable(tier, variant, v, wv)
	if not (tier and sell.below and (tierRank[tier] or math.huge) < tierRank[sell.below]) or sell.keep[variant or "Normal"] then
		return false
	end
	return not (sell.guard and wv and v > wv)
end

local function sellTool(tool, gone)
	local where = posOf(CollectionService:GetTagged("MerchantHitbox")[1])
	local ok
	holding(tool, function()
		ok = act("sell", where, function()
			R.MerchantSell:FireServer("HeldItem")
		end, gone)
	end)
	return ok
end

local function sellPass(alive)
	local _, wv = weakest()
	local n = 0
	local bp = backpack()
	for _, tool in ipairs(bp and bp:GetChildren() or {}) do
		if n >= SELL_BATCH or not alive() then
			break
		end
		local kind = tool:GetAttribute("InventoryType")
		if kind == "Box" and roster.sellLockers then
			local box, variant = tool.Name, tool:GetAttribute("Variant") or "Normal"
			if sellable(box, variant, boxEV(box, variant), wv) then
				local before = boxCount(box, variant)
				step("sell locker " .. variant .. " " .. box)
				if sellTool(tool, function()
					return boxCount(box, variant) < before
				end) then
					n = n + 1
					stats.soldL = stats.soldL + 1
				end
			end
		elseif kind == "PlayerUnit" and roster.sellUnits then
			local guid = tool:GetAttribute("InventoryKey")
			local u = guid and (data().PlayerUnits or {})[guid]
			if u and not u.Equipped then
				local tier = BoxService.GetBoxForPlayerUnit(u.PlayerUnitName)
				if sellable(tier, u.Variant, potential(u.PlayerUnitName, u.Variant, u.Level, u.Grade), wv) then
					step("sell player " .. u.PlayerUnitName)
					if sellTool(tool, function()
						return (data().PlayerUnits or {})[guid] == nil
					end) then
						n = n + 1
						stats.soldU = stats.soldU + 1
					end
				end
			end
		end
	end
	return n > 0
end

local rosterDid = false
local rosterLoop = looper("lockers", function(alive)
	rosterDid = false
	if roster.open and openReady(alive) then
		rosterDid = true
	end
	if roster.level and alive() and levelUp(alive) then
		rosterDid = true
	end
	if roster.equip and alive() and equipBest() then -- before place: judge the weakest on the best team
		rosterDid = true
	end
	if roster.place and alive() then
		if placeLocker() then
			rosterDid = true
		end
	end
	if (roster.sellLockers or roster.sellUnits) and alive() and sellPass(alive) then
		rosterDid = true
	end
end, function()
	return rosterDid and ROSTER_GAP or ROSTER_IDLE
end)

local function rosterSync()
	rosterLoop.set(roster.open or roster.place or roster.level or roster.equip or roster.sellLockers or roster.sellUnits)
end

-- crates ---------------------------------------------------------------------
-- Polish on: a crate goes into the polisher instead of the NPC. DepositCrate carries no guid,
-- so the server reads the HELD crate; the polisher turns PendingCash into PolishedCash at
-- Upgrades.CratePolisher's rate +30%, and Collect hands it back as one Shiny crate. Shiny
-- crates are never deposited (the game's own prompt refuses them), and collecting runs with
-- Polish off too, so switching it off drains the queue instead of stranding it there.
local crate = { min = CRATE_MIN, polish = false, parkUntil = 0 }

-- The server words its refusals only in a toast; keep the last one so a refused deposit can
-- say what the game said instead of guessing.
local toast = { text = "none", at = -math.huge }
local listeners = {}
for _, name in ipairs({ "TextNotificationRemote", "BigTextNotificationRemote" }) do
	local r = R[name]
	if r then
		table.insert(listeners, r.OnClientEvent:Connect(function(text)
			toast.text, toast.at = tostring(text), os.clock()
		end))
	end
end

local function depositWhy(tool, c)
	local char = player.Character
	local held = char and char:FindFirstChildOfClass("Tool")
	local p = data().Polisher or {}
	return ("deposit refused -- holding %s (%s, InventoryType=%s, Shiny=%s), %d balls, pending %s; game said: %s. Selling it, deposits paused %ds"):format(
		held and held.Name or "nothing",
		held == tool and "this crate" or "NOT this crate",
		tostring(tool:GetAttribute("InventoryType")),
		tostring(tool:GetAttribute("Shiny")),
		c.BallCount or 0,
		money(p.PendingCash or 0),
		os.clock() - toast.at < 10 and toast.text or "nothing",
		DEPOSIT_PARK
	)
end

local function crateCount()
	local n = 0
	for _ in pairs(crates()) do
		n = n + 1
	end
	return n
end
local function polisher()
	if ((data().Upgrades or {}).CratePolisherUnlock or 0) < 1 then
		return nil
	end
	return tagged("PolisherCollectPart")
end
local function polishRate(n)
	local u = Upgrades.CratePolisher
	local ok, r = pcall(u and u.GetCashPerSec, n or (data().Upgrades or {}).CratePolisher or 0)
	return ok and tonumber(r) or 0
end

local crateLoop = looper("crates", function(alive)
	local pile = tagged("ConveyorCollectPart")
	if pile and (pile:GetAttribute("PendingBallCount") or 0) >= crate.min then
		if InventoryService.HasInventorySpace(player, 1) then
			local before = crateCount()
			step("pick up crate")
			act("pickup", posOf(pile), function()
				R.PickupCrateBox:FireServer(pile)
			end, function()
				return crateCount() > before
			end)
		else
			say("inventory full -- can't pick up the crate pile")
		end
	end
	-- Before the sell pass, so the shiny crate goes out on this same lap.
	local pol = polisher()
	if pol and (pol:GetAttribute("PolishedBallCount") or 0) > 0 then
		if InventoryService.HasInventorySpace(player, 1) then
			local before = crateCount()
			step("collect polished crate")
			act("polish collect", posOf(pol), function()
				R.CollectPolisherCrate:FireServer(pol)
			end, function()
				return crateCount() > before
			end)
		else
			say("inventory full -- can't collect the polished crate")
		end
	end
	local npc = posOf(tagged("SellNPC"))
	for guid, c in pairs(crates()) do
		if not alive() then
			break
		end
		local tool = findTool(function(t)
			return t:GetAttribute("InventoryKey") == guid
		end)
		local function gone()
			return crates()[guid] == nil
		end
		local ok
		local deposit = crate.polish and pol and not c.Shiny and os.clock() >= crate.parkUntil
		-- ponytail: no tool, no deposit -- it waits for the Tool to replicate next lap
		if deposit and tool then
			step("deposit crate")
			holding(tool, function()
				ok = act("deposit", posOf(pol), function()
					R.DepositCrate:FireServer(pol)
				end, gone)
				if ok == false then -- read while the crate is still in hand
					log(depositWhy(tool, c))
				end
			end)
			if ok then
				stats.polished = stats.polished + 1
			elseif ok == false then
				crate.parkUntil = os.clock() + DEPOSIT_PARK
			end
		end
		-- A refused crate is sold on this lap rather than retried (and teleported for) forever.
		if not deposit or ok == false then
			step("sell crate")
			local function fire()
				R.SellCrate:FireServer(guid)
			end
			if tool then -- the game's own sell reads the held crate; the guid rides along regardless
				holding(tool, function()
					ok = act("crate sell", npc, fire, gone)
				end)
			else
				ok = act("crate sell", npc, fire, gone)
			end
			if ok then
				stats.crates = stats.crates + 1
			end
		end
	end
end, function()
	return CRATE_GAP
end)

-- grades ---------------------------------------------------------------------
-- RerollPlayerUnitGrade(guid, useTokens, currentGrade) is what the game's GradingGui fires;
-- it never crossed the wire in the dump, so both the guid arg and whether the server wants
-- you at the Grades shop are unproven. act() answers the second; GRADE_STRIKES answers the
-- first by switching off rather than spending on rolls that don't land.
local GRADES, gradeRank, gradeKey = {}, {}, {}
do
	local list = {}
	for key, g in pairs(Grades or {}) do
		if type(g) == "table" and g.Multiplier then
			table.insert(list, { key = key, m = g.Multiplier })
		end
	end
	table.sort(list, function(a, b)
		return a.m < b.m
	end)
	for i, e in ipairs(list) do
		GRADES[i], gradeRank[e.key], gradeKey[e.key] = e.key, i, e.key
	end
	-- self-check: the game's own order, F lowest; a rename just leaves the pick unranked
	assert(not (gradeRank.F and gradeRank.S and gradeRank.UR) or (gradeRank.F < gradeRank.S and gradeRank.S < gradeRank.UR), "grade order")
end
local PAY = { "Cash only", "Tokens only", "Tokens, then cash" }
local WHICH = { "Best first (all slots)", "Picked only" }
local grade = { stop = gradeRank.S and "S" or GRADES[#GRADES], pay = PAY[1], picked = false, want = {}, misses = 0, kill = false }

local function slotted()
	local out = {}
	for guid, u in pairs(data().PlayerUnits or {}) do
		if u.Equipped then
			table.insert(out, { guid = guid, u = u })
		end
	end
	table.sort(out, function(a, b)
		return a.guid < b.guid
	end)
	return out
end

-- The Units list: no grade or level in a label -- both move while you watch, and a rebuild
-- of the dropdown drops its ticks. Twins get #2 in guid order, so a label stays put.
local function unitLabels(list)
	local labels, key, seen = {}, {}, {}
	for _, e in ipairs(list or slotted()) do
		local base = ("%s (%s)"):format(tostring(e.u.PlayerUnitName), tostring(e.u.Variant or "Normal"))
		seen[base] = (seen[base] or 0) + 1
		local label = seen[base] > 1 and ("%s #%d"):format(base, seen[base]) or base
		table.insert(labels, label)
		key[label] = e.guid
	end
	return labels, key
end

-- Every player you own, slotted or not (the tower and traits take either), by name so the
-- list doesn't reshuffle as levels move.
local function allUnits()
	local out = {}
	for guid, u in pairs(data().PlayerUnits or {}) do
		table.insert(out, { guid = guid, u = u })
	end
	table.sort(out, function(a, b)
		local na, nb = tostring(a.u.PlayerUnitName), tostring(b.u.PlayerUnitName)
		if na ~= nb then
			return na < nb
		end
		return a.guid < b.guid
	end)
	return out
end

-- Below the stop grade, best first. Ranked WITHOUT the grade, or the unit being rolled would
-- change places with the next one every time it rolled up or down.
local function gradeTargets()
	local stop = gradeRank[grade.stop] or math.huge
	local out = {}
	for _, e in ipairs(slotted()) do
		if (gradeRank[e.u.Grade] or 0) < stop and (not grade.picked or grade.want[e.guid]) then
			e.v = potential(e.u.PlayerUnitName, e.u.Variant, e.u.Level, nil)
			table.insert(out, e)
		end
	end
	table.sort(out, function(a, b)
		return a.v > b.v
	end)
	return out
end

local function gradeTokens()
	return ((data().Tokens or {})[GradeService and GradeService.GRADE_TOKEN_NAME or "Grade"]) or 0
end
-- true = tokens, false = cash, nil + why = can't pay this roll
local function payWith(u)
	if grade.pay ~= "Cash only" and gradeTokens() >= 1 then
		return true
	end
	if grade.pay == "Tokens only" then
		return nil, "out of Grade tokens"
	end
	-- moved to PlayerUnitService; GradingGuiClient's own call shape
	local ok, cost = pcall(UnitService.GetGradeRerollCost, player, {
		PlayerUnitName = u.PlayerUnitName,
		PlayerUnitVariant = u.Variant,
		PlayerUnitLevel = u.Level,
		PlayerUnitTrait = u.Trait,
	})
	if not (ok and cost) then
		return nil, "can't price a roll"
	end
	if cash() - cost < reserve + roll.saving then
		return nil, "a roll costs " .. money(cost) .. " -- keeping the reserve"
	end
	return false
end

-- Every roll moves the grade or a pity counter (all of them tick, the rolled one resets), so
-- this changes even when F rolls F.
local function gradeSig(guid)
	local u = (data().PlayerUnits or {})[guid]
	if not u then
		return "gone"
	end
	local s = { tostring(u.Grade), tostring(gradeTokens()) }
	for _, g in ipairs(GradeService.PityGrades or {}) do
		table.insert(s, tostring((u.GradePity or {})[g]))
	end
	return table.concat(s, "/")
end
local function pityText(u)
	local out = {}
	for _, g in ipairs(GradeService.PityGrades or {}) do
		table.insert(out, ("%s %d/%d"):format(g, (u.GradePity or {})[g] or 0, GradeService.GetPityThreshold(g) or 0))
	end
	return table.concat(out, "  ")
end

-- Probed (2026-09-26): not range-checked, args right, and the pace is one roll per ROUND
-- TRIP -- fired faster than the reply (0.72s there), the rolls carry a stale third arg and
-- the server drops them: 0.5s gaps landed 3 of 6, 0.1s landed 1. That stale check is also
-- what keeps a roll in flight from rerolling an S that just landed, so no pipelining: fire,
-- wait for the reply, and the cooldown counts from the FIRE, not from the reply. No act():
-- nothing to hop for, and its hop-on-a-slow-reply teleported you to the shop every roll
-- under lag while holding the claim the token pickups need.
local gradeLoop
local rolledOn = { guid = nil, n = 0 }
local firedAt -- nil = the last pass didn't roll; idle on IDLE_GAP instead
gradeLoop = looper("grades", function()
	firedAt = nil
	if not (GradeService and R.RerollPlayerUnitGrade) then
		say("grades: this build has no GradeService / RerollPlayerUnitGrade")
		gradeLoop.set(false)
		grade.kill = true
		return
	end
	local e = gradeTargets()[1]
	if not e then
		say(grade.picked and "grades: no picked player on a slot below " .. grade.stop or "grades: every slotted player is " .. grade.stop .. " or better")
		return
	end
	local guid, u = e.guid, e.u
	local useTok, why = payWith(u)
	if useTok == nil then
		say("grades: " .. why)
		return
	end
	if rolledOn.guid ~= guid then
		rolledOn.guid, rolledOn.n = guid, 0
	end
	local before = gradeSig(guid)
	step("grade " .. tostring(u.PlayerUnitName))
	firedAt = os.clock()
	grade.tok = useTok -- a token roll's cooldown is x0.75 (TOKEN_COOLDOWN_MULT)
	pcall(function()
		R.RerollPlayerUnitGrade:FireServer(guid, useTok, u.Grade)
	end)
	local ok = waitFor(function()
		return gradeSig(guid) ~= before
	end, GRADE_CONFIRM)
	if ok then
		grade.misses = 0
		rolledOn.n = rolledOn.n + 1
		stats.grades = stats.grades + 1
		local now = (data().PlayerUnits or {})[guid] or u
		if (gradeRank[now.Grade] or 0) >= (gradeRank[grade.stop] or math.huge) then
			log(("graded %s %s to %s in %d rolls"):format(tostring(u.Variant), tostring(u.PlayerUnitName), tostring(now.Grade), rolledOn.n))
		end
		say(("grading %s: %s -> %s, %d rolls (%s)   %s"):format(tostring(u.PlayerUnitName), tostring(now.Grade), grade.stop, rolledOn.n, useTok and "token" or "cash", pityText(now)))
	elseif ok == false then
		grade.misses = grade.misses + 1
		if grade.misses >= GRADE_STRIKES then
			warn(("[bluelock] RerollPlayerUnitGrade: %d unconfirmed in a row -- arg or range wrong; grading switched off"):format(grade.misses))
			say("grades: switched off -- rolls weren't landing (F9)")
			gradeLoop.set(false)
			grade.kill = true -- the toggle is flipped on Heartbeat; this thread can't touch the panel
		end
	end
end, function()
	local ok, cd = pcall(function()
		return GradeService.GetRerollCooldown(player, grade.tok) -- token, potion, gamepass, weather
	end)
	if not firedAt then
		return GRADE_IDLE
	end
	return math.max(0, firedAt + (ok and tonumber(cd) or 0.75) + GRADE_SLACK - os.clock())
end)

-- tower ----------------------------------------------------------------------
-- Infinity Tower is a server battle. StartInfinityTowerBattle(tower, {guid x4}) and the
-- server ticks it every 0.75s (a floor clear ~1.46s) wherever you stand, until the last unit
-- dies; then it rolls one reward per floor and says so on InfinityTowerBattleEnded. One run
-- at a time, and the next tower opens at floor 250 of the one before. The game has no
-- rotation beyond the ORDER of the four: slot 1 fights until it dies, then slot 2, the
-- enemy keeping its damage. So the per-tower "rotation" is that order, and "equip best" is
-- nothing to equip -- the team rides along in the start call. The battle maths is a shared
-- module, so the best order is SIMULATED with the game's own AdvanceTick, not guessed.
-- State and helpers live in this one table: the main chunk is at Luau's 200-local limit.
local tower = { lastTick = -math.huge, floor = 0, name = nil, team = {}, plans = {}, strikes = {}, parkUntil = {}, last = nil, kill = false }
tower.list = {} -- game keys, lowest first
for key, f in pairs(Floors or {}) do
	if type(f) == "table" and f.LayoutOrder then
		table.insert(tower.list, key)
	end
end
table.sort(tower.list, function(a, b)
	return Floors[a].LayoutOrder < Floors[b].LayoutOrder
end)
tower.slotsN = Constants.InfinityTowerUnitSlots or 4
saved.tower = type(saved.tower) == "table" and saved.tower or {}
function tower.cfg(key)
	local c = saved.tower[key]
	if type(c) ~= "table" then
		c = { enabled = true, auto = true }
		saved.tower[key] = c
	end
	c.slots = type(c.slots) == "table" and c.slots or {}
	for i = 1, tower.slotsN do
		c.slots[i] = type(c.slots[i]) == "string" and c.slots[i] or "" -- "" not nil: JSON arrays can't hold holes
	end
	return c
end
function tower.title(key)
	return Floors[key] and Floors[key].DisplayName or tostring(key)
end
function tower.open(key)
	if not TowerService then
		return false, "no InfinityTowerService"
	end
	local ok, why = pcall(TowerService.GetPlayBlockReason, player, key)
	return ok and why == nil, ok and why or "can't read the unlock"
end
function tower.best(key)
	if not TowerService then
		return 0
	end
	local ok, n = pcall(TowerService.GetHighestFloor, player, key)
	return ok and n or 0
end
tower.texts = {} -- key -> Plan row text, drained on Heartbeat
function tower.who(guid)
	local u = (data().PlayerUnits or {})[guid]
	return u and tostring(u.PlayerUnitName) or "?"
end

-- What the server builds for each unit: the $/drop basis with the trait's Damage / Health
-- multiplier, health x8 (InfinityTowerBattleService).
function tower.fighter(guid)
	local ok, d, h = pcall(function()
		return TowerBattle.GetDamageFromCashPerDrop(UnitService.GetDamageBasis(player, guid)), TowerBattle.GetHealthFromCashPerDrop(UnitService.GetHealthBasis(player, guid))
	end)
	return ok and d and h and { Guid = guid, Damage = d, MaxHealth = h } or nil
end

-- Floor the team dies on, and the seconds it takes, on the server's own tick rules.
function tower.sim(key, team)
	local st = TowerBattle.GetInitialState(key, team)
	local secs = 0
	while not st.Dead and st.Ticks < SIM_TICKS do
		local _, ev = TowerBattle.AdvanceTick(st, key, team, player)
		secs = secs + TowerBattle.GetNextTickDelay(player, ev)
	end
	return st.Floor, secs
end

-- The TOWER_POOL strongest in every order; highest floor wins, then the quicker run.
-- ponytail: exhaustive over a pool of 5 (120 sims); a bigger pool is factorial -- swap in a
-- greedy order if TOWER_POOL ever needs to grow past 6.
function tower.bestTeam(key)
	local pool = {}
	for guid in pairs(data().PlayerUnits or {}) do
		local f = tower.fighter(guid)
		if f then
			f.power = f.Damage * f.MaxHealth -- the game's own Equip Best key
			table.insert(pool, f)
		end
	end
	table.sort(pool, function(a, b)
		return a.power > b.power
	end)
	for i = #pool, TOWER_POOL + 1, -1 do
		pool[i] = nil
	end
	local size = math.min(tower.slotsN, #pool)
	local best, bestFloor, bestSecs = {}, 0, 0
	local used, team, n = {}, {}, 0
	local function walk(depth)
		if depth > size then
			n = n + 1
			if n % 4 == 0 then
				task.wait() -- a sim is up to ~1000 ticks; 120 in one frame is a visible hitch
			end
			local ok, fl, secs = pcall(tower.sim, key, team)
			if ok and (fl > bestFloor or (fl == bestFloor and secs < bestSecs)) then
				best, bestFloor, bestSecs = table.clone(team), fl, secs
			end
			return
		end
		for i, f in ipairs(pool) do
			if not used[i] then
				used[i], team[depth] = true, f
				walk(depth + 1)
				used[i], team[depth] = false, nil
			end
		end
	end
	walk(1)
	return best, bestFloor, bestSecs
end

-- Auto off: the four slots you picked, in order; a sold one is skipped, a twin pick once.
function tower.pickedTeam(key)
	local team, seen = {}, {}
	for _, guid in ipairs(tower.cfg(key).slots) do
		local f = guid ~= "" and not seen[guid] and (data().PlayerUnits or {})[guid] and tower.fighter(guid)
		if f then
			seen[guid] = true
			table.insert(team, f)
		end
	end
	return team
end

function tower.plan(key)
	local team, fl, secs
	if tower.cfg(key).auto then
		team, fl, secs = tower.bestTeam(key)
	else
		team = tower.pickedTeam(key)
		if #team > 0 then
			local ok
			ok, fl, secs = pcall(tower.sim, key, team)
			if not ok then
				fl, secs = 0, 0
			end
		end
	end
	local p = { team = team or {}, floor = fl or 0, secs = secs or 0 }
	tower.plans[key] = p
	return p
end
function tower.planText(key)
	local open, why = tower.open(key)
	local head = ("best floor %d"):format(tower.best(key))
	if not open then
		return head .. "   locked: " .. tostring(why)
	end
	local p = tower.plans[key]
	if not p then
		return head .. "   not simulated yet"
	end
	if #p.team == 0 then
		return head .. (tower.cfg(key).auto and "   no players to send" or "   no slots picked")
	end
	local names = {}
	for _, f in ipairs(p.team) do
		table.insert(names, tower.who(f.Guid))
	end
	return ("%s   %s: %s\ndies on floor %d, ~%dm a run"):format(head, tower.cfg(key).auto and "best order" or "your order", table.concat(names, " > "), p.floor, math.floor(p.secs / 60 + 0.5))
end

function tower.onTick(_, info)
	tower.lastTick = os.clock()
	if type(info) == "table" then
		tower.floor = tonumber(info.Floor) or tower.floor
		tower.name = info.TowerName or tower.name
	end
end
function tower.onEnded(name, gotRewards, cashWon)
	tower.lastTick = -math.huge -- run over: the next lap starts another
	tower.name = type(name) == "string" and name or tower.name
	stats.towerEnds = stats.towerEnds + 1
	tower.last = ("%s ended on floor %d%s%s"):format(tower.title(tower.name), tower.floor, gotRewards and "" or " -- no rewards", (tonumber(cashWon) or 0) > 0 and (", " .. money(cashWon)) or "")
	log("tower: " .. tower.last)
end
-- Always listening, loop or not: a run you started by hand is still one run.
for name, fn in pairs({ InfinityTowerBattleTick = tower.onTick, InfinityTowerBattleEnded = tower.onEnded }) do
	local r = R[name]
	if r then
		table.insert(listeners, r.OnClientEvent:Connect(fn))
	end
end

function tower.start(key, p)
	local guids = {}
	for _, f in ipairs(p.team) do
		table.insert(guids, f.Guid)
	end
	local got
	-- Not proven range-free: the game only opens the picker inside the tower's hitbox, so act()
	-- tries from here and hops to the tower on a miss.
	local hitbox = CollectionService:GetTagged("TowerHitbox")[1]
	local ok = act("tower start", posOf(hitbox), function()
		task.spawn(function()
			local r = callTimed(R.StartInfinityTowerBattle, CALL_TIMEOUT, key, guids)
			if r and r[1] then
				got = r[1]
			end
		end)
	end, function()
		return got ~= nil or os.clock() - tower.lastTick < 1
	end, 3)
	if ok then
		tower.strikes[key] = 0
		tower.lastTick, tower.name, tower.floor, tower.team = os.clock(), key, 1, guids
		stats.towerRuns = stats.towerRuns + 1
		local names = {}
		for _, g in ipairs(guids) do
			table.insert(names, tower.who(g))
		end
		log(("tower: %s started -- %s, sim says floor %d (~%dm)"):format(tower.title(key), table.concat(names, " > "), p.floor, math.floor(p.secs / 60 + 0.5)))
	elseif ok == false then
		tower.strikes[key] = (tower.strikes[key] or 0) + 1
		if tower.strikes[key] >= TOWER_STRIKES then
			tower.strikes[key] = 0
			tower.parkUntil[key] = os.clock() + TOWER_PARK
			local _, why = tower.open(key)
			warn(("[bluelock] tower: %s refused %d starts -- skipped %ds. unlock: %s; game said: %s"):format(tower.title(key), TOWER_STRIKES, TOWER_PARK, tostring(why or "open"), os.clock() - toast.at < 10 and toast.text or "nothing"))
		end
	end
	return ok
end

tower.loop = looper("tower", function(alive)
	if not (TowerService and TowerBattle and #tower.list > 0 and R.StartInfinityTowerBattle) then
		say("tower: this build has no Infinity Tower")
		tower.loop.set(false)
		tower.kill = true
		return
	end
	if os.clock() - tower.lastTick < TOWER_IDLE then
		return -- a run is ticking
	end
	-- A quiet run (between ticks under lag, or started by hand) must not get a second start.
	step("tower state")
	local st = callTimed(R.GetInfinityTowerBattleState)
	if st and type(st[1]) == "table" then
		local s = st[1]
		tower.lastTick, tower.name, tower.floor = os.clock(), s.TowerName or tower.name, tonumber(s.Floor) or tower.floor
		tower.team = {}
		for _, u in ipairs(type(s.Units) == "table" and s.Units or {}) do
			table.insert(tower.team, u.Guid)
		end
		return
	end
	-- Highest enabled tower you can climb. A team that can't clear floor 1 earns nothing there.
	local skipped = {}
	for i = #tower.list, 1, -1 do
		local key = tower.list[i]
		if not alive() then
			return
		end
		if tower.cfg(key).enabled and tower.open(key) and os.clock() >= (tower.parkUntil[key] or 0) then
			step("tower plan " .. key)
			local p = tower.plan(key)
			tower.texts[key] = tower.planText(key)
			if #p.team == 0 then
				table.insert(skipped, tower.title(key) .. ": no team")
			elseif p.floor <= 1 then
				table.insert(skipped, tower.title(key) .. ": can't clear floor 1")
			else
				step("tower start " .. key)
				tower.start(key, p)
				return
			end
		end
	end
	say("tower: nothing to run" .. (#skipped > 0 and (" -- " .. table.concat(skipped, "; ")) or " -- no enabled tower is unlocked"))
end, function()
	return TOWER_GAP
end)

-- traits ---------------------------------------------------------------------
-- RerollPlayerUnitTrait(guid, currentTrait) is TraitGuiClient's own call: one Trait token a
-- roll, no cash route, TraitService cooldown 0.75s. The same shape as grading -- the current
-- trait rides along as the stale-roll guard -- so it runs grading's probed pace: fire, wait
-- for the reply, the next roll counted from the fire. Every trait multiplies cash, damage
-- or health (the tower reads the last two). The game's own auto-roll stops on the
-- ConfirmBeforeReroll traits, Assassin up; those are the default targets here. Tokens drop
-- from tower floors (1.5-2% a floor), so running out waits instead of switching off.
-- One table, like tower: the main chunk is at Luau's 200-local limit.
local trait = { want = {}, picks = {}, misses = 0, kill = false }
trait.labels, trait.keyOf, trait.labelFor = {}, {}, {}
if Traits and TraitService then
	local list = {}
	for key, t in pairs(Traits) do
		if type(t) == "table" and t.LayoutOrder then
			table.insert(list, key)
		end
	end
	table.sort(list, function(a, b)
		return Traits[a].LayoutOrder < Traits[b].LayoutOrder
	end)
	for _, key in ipairs(list) do
		local ok, pct = pcall(TraitService.GetPercent, key)
		local label = ("%s (%s)"):format(Traits[key].DisplayName or key, ok and pct or "?")
		table.insert(trait.labels, label)
		trait.keyOf[label], trait.labelFor[key] = key, label
	end
end
trait.WHICH = { "Best first (all slots)", "Tower team", "Picked only" }
trait.AFTER = { "Next unit", "Stop" }
saved.trait = type(saved.trait) == "table" and saved.trait or {}
trait.which = table.find(trait.WHICH, saved.trait.which) and saved.trait.which or trait.WHICH[1]
trait.after = table.find(trait.AFTER, saved.trait.after) and saved.trait.after or trait.AFTER[1]
if type(saved.trait.targets) == "table" then
	for _, key in ipairs(saved.trait.targets) do
		if trait.labelFor[key] then
			trait.want[key] = true
		end
	end
else
	for key in pairs(trait.labelFor) do
		trait.want[key] = Traits[key].ConfirmBeforeReroll == true or nil
	end
end
for _, guid in ipairs(type(saved.trait.picks) == "table" and saved.trait.picks or {}) do
	trait.picks[guid] = true
end
function trait.save()
	local targets, picks = {}, {}
	for key in pairs(trait.want) do
		table.insert(targets, key)
	end
	for guid in pairs(trait.picks) do
		table.insert(picks, guid)
	end
	saved.trait = { targets = targets, picks = picks, which = trait.which, after = trait.after }
	save()
end

function trait.tokens()
	return ((data().Tokens or {})[TraitService and TraitService.TRAIT_TOKEN_NAME or "Trait"]) or 0
end
-- Units still short of a target trait, in the order they'll be rolled.
function trait.targets()
	local units, out = data().PlayerUnits or {}, {}
	local function add(guid, v)
		local u = units[guid]
		if u and not trait.want[u.Trait] then
			table.insert(out, { guid = guid, u = u, v = v })
		end
	end
	if trait.which == "Tower team" then
		for i, guid in ipairs(tower.team) do
			add(guid, -i) -- slot 1 first: it fights the most floors
		end
	elseif trait.which == "Picked only" then
		for guid in pairs(trait.picks) do
			local u = units[guid]
			add(guid, u and potential(u.PlayerUnitName, u.Variant, u.Level, nil) or 0)
		end
	else
		for _, e in ipairs(slotted()) do
			add(e.guid, potential(e.u.PlayerUnitName, e.u.Variant, e.u.Level, nil))
		end
	end
	table.sort(out, function(a, b)
		if a.v ~= b.v then
			return a.v > b.v
		end
		return a.guid < b.guid
	end)
	return out
end
-- Moves on every roll: the trait, the token count, or a pity counter.
function trait.sig(guid)
	local u = (data().PlayerUnits or {})[guid]
	if not u then
		return "gone"
	end
	local s = { tostring(u.Trait), tostring(trait.tokens()) }
	for _, t in ipairs(TraitService.PityTraits or {}) do
		table.insert(s, tostring((u.TraitPity or {})[t]))
	end
	return table.concat(s, "/")
end
function trait.pity(u)
	local out = {}
	for _, t in ipairs(TraitService.PityTraits or {}) do
		table.insert(out, ("%s %d/%d"):format(Traits[t].DisplayName or t, (u.TraitPity or {})[t] or 0, TraitService.GetPityThreshold(t) or 0))
	end
	return table.concat(out, "  ")
end
function trait.text(key)
	return key and (Traits[key] and Traits[key].DisplayName or tostring(key)) or "none"
end

trait.rolling = { guid = nil, n = 0 }
trait.firedAt = nil -- nil = the last pass didn't roll
trait.loop = looper("traits", function()
	trait.firedAt = nil
	if not (TraitService and Traits and R.RerollPlayerUnitTrait) then
		say("traits: this build has no TraitService / RerollPlayerUnitTrait")
		trait.loop.set(false)
		trait.kill = true
		return
	end
	if not next(trait.want) then
		say("traits: tick at least one target trait")
		return
	end
	local e = trait.targets()[1]
	if not e then
		say(trait.which == "Tower team" and #tower.team == 0 and "traits: no tower team yet -- start a run first" or "traits: every unit in '" .. trait.which .. "' has a target trait")
		return
	end
	if trait.tokens() < 1 then
		say("traits: out of Trait tokens -- waiting (tower floors drop them)")
		return
	end
	local guid, u = e.guid, e.u
	if trait.rolling.guid ~= guid then
		trait.rolling.guid, trait.rolling.n = guid, 0
	end
	local before = trait.sig(guid)
	step("trait " .. tostring(u.PlayerUnitName))
	trait.firedAt = os.clock()
	pcall(function()
		R.RerollPlayerUnitTrait:FireServer(guid, u.Trait)
	end)
	local ok = waitFor(function()
		return trait.sig(guid) ~= before
	end, GRADE_CONFIRM)
	if ok then
		trait.misses = 0
		trait.rolling.n = trait.rolling.n + 1
		stats.traits = stats.traits + 1
		local now = (data().PlayerUnits or {})[guid] or u
		if trait.want[now.Trait] then
			log(("trait: %s %s rolled %s in %d rolls"):format(tostring(u.Variant), tostring(u.PlayerUnitName), trait.text(now.Trait), trait.rolling.n))
			if trait.after == "Stop" then
				say(("traits: %s landed on %s -- stopped"):format(tostring(u.PlayerUnitName), trait.text(now.Trait)))
				trait.loop.set(false)
				trait.kill = true
				return
			end
		end
		say(("trait %s: %s, %d rolls, %d tokens left   %s"):format(tostring(u.PlayerUnitName), trait.text(now.Trait), trait.rolling.n, trait.tokens(), trait.pity(now)))
	else
		trait.misses = trait.misses + 1
		if trait.misses >= GRADE_STRIKES then
			warn(("[bluelock] RerollPlayerUnitTrait: %d unconfirmed in a row -- traits switched off"):format(trait.misses))
			say("traits: switched off -- rolls weren't landing (F9)")
			trait.loop.set(false)
			trait.kill = true
		end
	end
end, function()
	if not trait.firedAt then
		return GRADE_IDLE
	end
	local ok, cd = pcall(TraitService.GetRerollCooldown, player)
	return math.max(0, trait.firedAt + (ok and tonumber(cd) or 0.75) + GRADE_SLACK - os.clock())
end)

-- spawns ---------------------------------------------------------------------
-- Variant tokens rank by their variant's multiplier (a server-wide race, so first); the
-- collectables by what they're worth to a farm.
local COLLECT_RANK = { CashPotion = 3, LuckPotion = 2, GradeToken = 1 }
local SPAWN_KINDS = { "Variant tokens" }
for key in pairs(Collectables or {}) do
	table.insert(SPAWN_KINDS, key)
end
table.sort(SPAWN_KINDS)
local spawn = { want = {}, poke = true, conns = {}, lastSweep = 0 }
for _, k in ipairs(SPAWN_KINDS) do
	spawn.want[k] = true
end

local function spawnInfo(node)
	if CollectionService:HasTag(node, "VariantTokenSpawn") then
		local v = node:GetAttribute("Variant")
		return "Variant tokens", 1000 + (Variants[v] and Variants[v].Multiplier or 0), R.CollectVariantTokenSpawn, v
	end
	local key = node:GetAttribute("ObjectKey")
	local item = Collectables and Collectables[key] and Collectables[key].ItemName
	return key, COLLECT_RANK[key] or 0, R.CollectCollectableObject, item
end

local function liveSpawns()
	local out = {}
	for _, tag in ipairs({ "VariantTokenSpawn", "CollectableObject" }) do
		for _, node in ipairs(CollectionService:GetTagged(tag)) do
			if node:IsA("BasePart") and node:GetAttribute("Occupied") == true then
				local kind, rank, remote, item = spawnInfo(node)
				if kind and spawn.want[kind] then
					table.insert(out, { node = node, rank = rank, remote = remote, item = item, kind = kind })
				end
			end
		end
	end
	table.sort(out, function(a, b)
		return a.rank > b.rank
	end)
	return out
end

local function itemAmount(item)
	if not (ItemService and item) then
		return 0
	end
	local ok, n = pcall(ItemService.GetAmountOfItem, player, item)
	if type(n) == "table" then -- the server keeps potions as { Amount = n }; the mirror may too
		n = n.Amount
	end
	return ok and tonumber(n) or 0
end

local spawnLoop = looper("spawns", function(alive)
	if not (spawn.poke or os.clock() - spawn.lastSweep > SPAWN_IDLE) then
		return
	end
	spawn.poke, spawn.lastSweep = false, os.clock()
	for _, s in ipairs(liveSpawns()) do
		if not alive() then
			break
		end
		local before = itemAmount(s.item)
		step("collect " .. tostring(s.item))
		local ok = act(s.kind == "Variant tokens" and "token" or "collectable", s.node.Position, function()
			s.remote:FireServer(s.node)
		end, function()
			return s.node:GetAttribute("Occupied") ~= true
		end, SPAWN_CONFIRM)
		if ok then
			-- Occupied clearing is also what someone else's grab looks like; the bag decides.
			if waitFor(function()
				return itemAmount(s.item) > before
			end, 1) then
				stats.spawns = stats.spawns + 1
				log("collected " .. tostring(s.item))
			else
				stats.lost = stats.lost + 1
			end
		elseif ok == nil then
			spawn.poke = true -- the claim was busy; come straight back
		end
	end
end, function()
	return 0.1
end)

local function spawnWatch(on)
	for _, c in ipairs(spawn.conns) do
		pcall(c.Disconnect, c)
	end
	table.clear(spawn.conns)
	if not on then
		return
	end
	local function poke()
		spawn.poke = true
	end
	local function watch(node)
		if node:IsA("BasePart") then
			table.insert(spawn.conns, node:GetAttributeChangedSignal("Occupied"):Connect(poke))
		end
	end
	for _, tag in ipairs({ "VariantTokenSpawn", "CollectableObject" }) do
		for _, node in ipairs(CollectionService:GetTagged(tag)) do
			watch(node)
		end
		table.insert(spawn.conns, CollectionService:GetInstanceAddedSignal(tag):Connect(function(node)
			watch(node)
			poke()
		end))
	end
	if R.VariantTokenSpawned then
		table.insert(spawn.conns, R.VariantTokenSpawned.OnClientEvent:Connect(poke))
	end
	poke()
end

-- upgrades -------------------------------------------------------------------
-- Payback = price / (income/s x the share of income this level adds). Luck, open time and
-- the conveyor tier don't pay cash directly, so their share is weighted (config).
local function amount(name, n)
	local u = Upgrades[name]
	local ok, a = pcall(u.GetAmount, n)
	return ok and a or 0
end

local function rollEV(tier)
	local ok, mult = pcall(Upgrades.ConveyorLuck.GetBoxMultipliers, tier)
	if not ok then
		return 0
	end
	local w, v = 0, 0
	for name, b in pairs(Boxes) do
		local wt = (b.Weight or 0) * (mult[name] or 0)
		w = w + wt
		v = v + wt * boxEV(name, "Normal")
	end
	return w > 0 and v / w or 0
end

local GAIN = {
	CrateCashBoost = function(n)
		return (amount("CrateCashBoost", n + 1) - amount("CrateCashBoost", n)) / (1 + amount("CrateCashBoost", n))
	end,
	PlayerUnitExpansion = function()
		return 1 / math.max(1, #slots())
	end,
	Luck = function(n)
		return LUCK_WEIGHT * (amount("Luck", n + 1) - amount("Luck", n)) / (1 + amount("Luck", n))
	end,
	OpenTimeBoost = function(n)
		return OPEN_WEIGHT * (amount("OpenTimeBoost", n + 1) - amount("OpenTimeBoost", n))
	end,
	-- ponytail: one tier ahead only; a tier that dips (tier 5 guts Manshine City) is never
	-- bought even when the one after it would pay. Look two ahead if that ever matters.
	ConveyorLuck = function(n)
		local now = rollEV(n + 1)
		return now > 0 and ROLL_WEIGHT * (rollEV(n + 2) / now - 1) or 0
	end,
	-- Speed pays nothing by itself: it turns queued cash into its +30% sooner. So it's worth
	-- the boost on the extra rate, and only while Polish is on and there's a queue to chew.
	CratePolisher = function(n)
		local inc = incomePerSec()
		if not (crate.polish and inc > 0 and ((data().Polisher or {}).PendingCash or 0) > 0) then
			return 0
		end
		return (Upgrades.CratePolisher.PolishCashBoost or 0.3) * (polishRate(n + 1) - polishRate(n)) / inc
	end,
}

-- Every cash upgrade the game lists, found in its own library: the Upgrades menu's rows plus
-- two buttons on your plot, the conveyor tier and the polisher's speed. The polisher unlock
-- is skipped: 150T behind 11 expansions, once, and a choice worth making by hand.
local UPG_NAMES, upgKey, upgWant = {}, {}, {}
for name, u in pairs(Upgrades) do
	if type(u) == "table" and type(u.GetPrice) == "function" and (not u.HiddenOnGui or name == "ConveyorLuck" or name == "CratePolisher") then
		local shown = u.DisplayName or name
		table.insert(UPG_NAMES, shown)
		upgKey[shown] = name
		upgWant[name] = name ~= "WalkSpeed"
	end
end
table.sort(UPG_NAMES)

local function upgradePlan()
	local income = incomePerSec()
	local best
	for name, on in pairs(upgWant) do
		local u = Upgrades[name]
		local n = (data().Upgrades or {})[name] or 0
		if on and u and not (u.MaxPurchases and n >= u.MaxPurchases) then
			local okP, price = pcall(u.GetPrice, n)
			local gain = GAIN[name] and GAIN[name](n) or GENERIC_GAIN
			if okP and price and gain > 0 and income > 0 then
				local payback = price / (income * gain)
				if not best or payback < best.payback then
					best = { name = name, n = n, price = price, payback = payback }
				end
			end
		end
	end
	return best
end

local upgLoop = looper("upgrades", function()
	local best = upgradePlan()
	if not best then
		return
	end
	if best.payback > MAX_PAYBACK * 60 then
		say(("next upgrade %s pays back in %dm -- waiting"):format(best.name, math.floor(best.payback / 60)))
		return
	end
	if cash() - best.price < reserve + roll.saving then
		return
	end
	step("upgrade " .. best.name)
	R.PurchaseUpgrade:FireServer(best.name)
	if waitFor(function()
		return ((data().Upgrades or {})[best.name] or 0) > best.n
	end, CONFIRM) then
		stats.upgrades = stats.upgrades + 1
		log(("upgraded %s to %d for %s (pays back in %ds)"):format(best.name, best.n + 1, money(best.price), math.floor(best.payback)))
	end
end, function()
	return UPG_GAP
end)

-- anti-afk -------------------------------------------------------------------
-- The game's own AntiAfk fires RejoinRemote after 15 minutes without input, which puts you
-- in a fresh RESERVED server -- and this script doesn't follow you there. The nudge is a
-- real input event, which is what resets that timer. The rejoin covers a disconnect; a
-- failed teleport draws an ErrorPrompt too, so it needs the connection actually gone.
--
-- The nudge is a keypress on a key nothing binds, and only after a minute without your own
-- input. It used to be a right-click (VirtualUser ClickButton2 + VirtualInputManager button 1),
-- and a right-button down/up is camera-drag in Roblox: landing in the middle of your own mouse
-- input it could leave the camera stuck to the mouse until Esc. A key can't touch the camera.
-- ponytail: VirtualInputManager only -- a client that ignores it gets no nudge; add
-- VirtualUser:SetKeyDown back if an idle kick ever shows up with this on.
local NUDGE_KEY = Enum.KeyCode.F15
local afk = { on = false, gen = 0, conns = {}, tpFail = -math.huge, rejoining = false, lastInput = os.clock() }
function afk.offline()
	local ok, gone = pcall(function()
		local nc = game:FindService("NetworkClient")
		return not (nc and nc:FindFirstChildWhichIsA("ClientReplicator"))
	end)
	return not ok or gone
end
function afk.nudge()
	if os.clock() - afk.lastInput < AFK_BEAT then
		return -- you're at the keyboard; your own input already feeds both idle timers
	end
	pcall(function()
		local vim = game:GetService("VirtualInputManager")
		vim:SendKeyEvent(true, NUDGE_KEY, false, game)
		vim:SendKeyEvent(false, NUDGE_KEY, false, game)
	end)
end
function afk.set(on)
	afk.gen = afk.gen + 1
	afk.on = on
	for _, c in ipairs(afk.conns) do
		pcall(c.Disconnect, c)
	end
	table.clear(afk.conns)
	if not on then
		return
	end
	local mine_ = afk.gen
	local function alive()
		return afk.on and afk.gen == mine_
	end
	table.insert(afk.conns, player.Idled:Connect(afk.nudge))
	table.insert(afk.conns, game:GetService("UserInputService").InputBegan:Connect(function(input)
		if input.KeyCode ~= NUDGE_KEY then -- our own nudge isn't you being here
			afk.lastInput = os.clock()
		end
	end))
	table.insert(afk.conns, game:GetService("TeleportService").TeleportInitFailed:Connect(function(who)
		if who == player then
			afk.tpFail = os.clock()
		end
	end))
	task.spawn(function()
		local overlay
		pcall(function()
			overlay = game:GetService("CoreGui"):WaitForChild("RobloxPromptGui", 10):WaitForChild("promptOverlay", 10)
		end)
		if overlay and alive() then
			table.insert(afk.conns, overlay.ChildAdded:Connect(function(child)
				if child.Name ~= "ErrorPrompt" or not alive() then
					return
				end
				task.wait(0.5)
				if alive() and os.clock() - afk.tpFail > 5 and afk.offline() and not afk.rejoining then
					afk.rejoining = true
					warn("[bluelock] disconnected -- rejoining in " .. REJOIN_DELAY .. "s")
					task.wait(REJOIN_DELAY)
					pcall(function()
						game:GetService("TeleportService"):Teleport(game.PlaceId, player)
					end)
					task.delay(30, function()
						afk.rejoining = false
					end)
				end
			end))
		end
		while alive() do
			task.wait(AFK_BEAT)
			if alive() then
				afk.nudge()
			end
		end
	end)
end

-- A separate thread: a loop parked in a yield can't report that it is.
local dogGen = 0
local function startDog()
	dogGen = dogGen + 1
	local mine_ = dogGen
	task.spawn(function()
		while dogGen == mine_ do
			local working = false
			for _, l in ipairs(loops) do
				working = working or (l.on and l.inBody)
			end
			if working and os.clock() - markAt > WATCHDOG then
				warn(("[bluelock] stuck %ds at: %s"):format(math.floor(os.clock() - markAt), mark))
				markAt = os.clock()
			end
			task.wait(5)
		end
	end)
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Blue Lock Farm", statusBar = true }) -- the game arg is the footer until the live name lands
if not Window then
	return -- panel_obsidian.lua already said why
end

-- A Multi dropdown hands its callback a map ({ Name = true }); a list is read too, because
-- SetValue takes one. Normalised into a set we own, translated through `key` (display name -> game key).
local function ticked(v, key)
	local set = {}
	for k, val in pairs(type(v) == "table" and v or {}) do
		local name = type(k) == "number" and val or (val == true and k)
		if type(name) == "string" then
			set[key and key[name] or name] = true
		end
	end
	return set
end
assert(ticked({ "a", "b" }).b and ticked({ a = true, b = false }).a and not ticked({ a = true, b = false }).b, "ticked reads both shapes")
assert(ticked({ ["Shown"] = true }, { Shown = "game" }).game, "ticked translates through key")
local function refill(set, v, key)
	table.clear(set)
	for k in pairs(ticked(v, key)) do
		set[k] = true
	end
end
-- A single dropdown: the game key for a pick, false for the "none" entry, nil for anything
-- else (a SetValues that dropped the pick re-fires nil; it must not wipe a good one).
local function pick(v, key, none)
	if v == nil then
		return nil
	end
	if v == none then
		return false
	end
	return key[v]
end
local function withNone(none, list)
	local out = { none }
	for _, v in ipairs(list) do
		table.insert(out, v)
	end
	return out
end
local function num(v, lo)
	local n = tonumber((tostring(v):gsub("[%$,%s]", "")))
	return n and n >= (lo or 0) and n or nil
end

local function ids(list)
	local m = {}
	for _, v in ipairs(list) do
		m[v] = v
	end
	return m
end
-- The grading Units list, kept in step with your slots from Heartbeat (see syncUnits).
local unitsDrop, unitKey, unitSig, unitsAt = nil, {}, nil, 0
local gradeToggle
local function unitsSig(labels, key)
	local s = {}
	for _, l in ipairs(labels) do
		table.insert(s, l .. "=" .. key[l]) -- the guid too: same labels, different players
	end
	return table.concat(s, "\0")
end

-- The Tower slots and the Traits units list: every player you own, kept in step from
-- Heartbeat (syncAll). Tower sections are added as towers unlock.
-- One table (Luau's 200-local limit): the rows the Heartbeat drain writes, and the lists.
local ui = { slotDrops = {}, shown = {}, planPara = {}, NONE = "(empty)", allAt = 0, sides = 0, note = "idle", stripAt = 0, last = setmetatable({}, { __mode = "k" }) }
ui.allLabels, ui.allKey = unitLabels(allUnits())
ui.allSig = unitsSig(ui.allLabels, ui.allKey)
-- Labels and the status strip are RichText: a "<" in an explain() line would start a tag.
-- Written only when the text changed, since every SetText re-measures and resizes its groupbox.
function ui.esc(s)
	return (tostring(s):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end
function ui.setText(label, text)
	if label and ui.last[label] ~= text then
		ui.last[label] = text
		label:SetText(ui.esc(text))
	end
end
assert(ui.esc("a<b>&c") == "a&lt;b&gt;&amp;c", "esc")
-- Status text for the strip: the first `lines` lines of a builder's text on one line, escaped.
ui.strip, ui.stripLines = { Belt = "off", Tower = "-", Traits = "-" }, { Belt = math.huge, Tower = 1, Traits = 1 }
function ui.flat(text, lines)
	local out = {}
	for line in tostring(text):gmatch("[^\n]+") do
		if #out >= (lines or 1) then
			break
		end
		table.insert(out, line)
	end
	return ui.esc(table.concat(out, "  |  "))
end
assert(ui.flat("a\nb\nc", 2) == "a  |  b" and ui.flat("a\nb") == "a", "flat")
function ui.labelOf(guid)
	for l, g in pairs(ui.allKey) do
		if g == guid then
			return l
		end
	end
end
function ui.addTower(key)
	ui.shown[key] = true
	local c = tower.cfg(key)
	-- Collapsed groupboxes, alternating sides: the Infinity Tower box is on the left, so the first tower goes right.
	ui.sides = ui.sides + 1
	local add = ui.sides % 2 == 1 and ui.towerTab.AddRightGroupbox or ui.towerTab.AddLeftGroupbox
	local box = add(ui.towerTab, ("%s (%s)"):format(tower.title(key), tostring(Floors[key].SubHeader or "")), "trophy", nil, true)
	-- Idx "Tower_<key>_..." is skipped by the config manager (see ui.ignore): these picks have their own file.
	box:AddToggle("Tower_" .. key .. "_On", {
		Text = "已启用",
		Tooltip = "自动塔会运行你队伍能爬上的最高启用塔",
		Default = c.enabled,
		Callback = function(on)
			c.enabled = on
			save()
		end,
	})
	box:AddToggle("Tower_" .. key .. "_Auto", {
		Text = "自动装备最佳",
		Tooltip = ("Your %d strongest, simulated in every order with the game's own battle maths -- the order that climbs highest goes. Off: the slots below, top to bottom"):format(TOWER_POOL),
		Default = c.auto,
		Callback = function(on)
			c.auto = on
			save()
		end,
	})
	for i = 1, tower.slotsN do
		local d = box:AddDropdown("Tower_" .. key .. "_Slot" .. i, {
			Text = "槽位 " .. i .. (i == 1 and " (first)" or ""),
			Tooltip = i == 1 and "Slot 1 fights first" or nil,
			Values = withNone(ui.NONE, ui.allLabels),
			Default = ui.labelOf(c.slots[i]) or ui.NONE,
			Callback = function(v)
				local g = pick(v, ui.allKey, ui.NONE)
				if g ~= nil then
					c.slots[i] = g or ""
					save()
				end
			end,
		})
		table.insert(ui.slotDrops, { drop = d, key = key, i = i })
	end
	ui.planPara[key] = box:AddLabel(ui.esc(tower.planText(key)), true)
	box:AddButton({
		Text = "模拟",
		Tooltip = "这座塔的队伍现在达到哪里",
		Func = function()
			task.spawn(function()
				local ok = pcall(tower.plan, key)
				tower.texts[key] = ok and tower.planText(key) or "simulation failed"
			end)
		end,
	})
end

do
	local Main = Window:AddTab("Farm", "house")

	local Roll = Main:AddLeftGroupbox("Roll", "refresh-cw")
	Roll:AddToggle("AutoRoll", {
		Text = "自动抽取",
		Tooltip = "按游戏自身冷却免费抽取；除非开启购买匹配，否则不买任何东西",
		Default = false,
		Callback = function(on)
			roll.saving, roll.seenId, roll.stoppedOn = 0, nil, nil -- no hold outlives the belt loop
			rollLoop.set(on)
		end,
	})
	Roll:AddToggle("BuyMatches", {
		Text = "购买匹配项",
		Tooltip = "开：购买匹配项（一分钟内能支付的就保留）。关：出现匹配时停止抽取直到你购买",
		Default = roll.buy,
		Callback = function(on)
			roll.buy = on
		end,
	})
	Roll:AddDropdown("MinTier", {
		Text = "最低等级",
		Tooltip = "此等级及以上",
		Values = withNone(ANY, TIERS),
		Default = ANY,
		Callback = function(v)
			local k = pick(v, tierKey, ANY)
			if k ~= nil then
				roll.minTier = k or nil
			end
		end,
	})
	Roll:AddDropdown("MinVariant", {
		Text = "最低变体",
		Tooltip = "此变体及更稀有的全部。任意+任意不买任何东西（除下方规则）",
		Values = withNone(ANY, VARIANTS),
		Default = ANY,
		Callback = function(v)
			local k = pick(v, variantKey, ANY)
			if k ~= nil then
				roll.minVariant = k or nil
			end
		end,
	})
	Roll:AddDropdown("MatchMode", {
		Text = "匹配",
		Values = { "Tier AND variant", "Tier OR variant" },
		Default = "Tier AND variant",
		Callback = function(v)
			if v then
				roll.either = v == "Tier OR variant"
			end
		end,
	})
	Roll:AddToggle("SmartBuy", {
		Text = "还购买强于最弱单位的",
		Tooltip = ("Anything better than my weakest slot, even if it doesn't match the filters above: fills an empty slot, or beats your weakest by the margin; stops at %d waiting"):format(
			SMART_STOCK
		),
		Default = roll.smart,
		Callback = function(on)
			roll.smart = on
		end,
	})
	Roll:AddInput("Margin", {
		Text = "强于（%）",
		Tooltip = "至少强于此百分比：平均值对比你最弱玩家，都在你的上限——用于购买和放置",
		Default = tostring(MARGIN),
		Numeric = true,
		Finished = true,
		Placeholder = "25",
		Callback = function(v)
			local n = num(v, 0)
			if n then
				MARGIN = n
			end
		end,
	})
	Roll:AddInput("MaxWait", {
		Text = "最大等待（分钟）",
		Tooltip = "最大等待/价格，以收入分钟计：最多持有买不起的目标储物柜这么久；一个 \"better\" buy may cost this much at most",
		Default = tostring(MAX_WAIT),
		Numeric = true,
		Finished = true,
		Placeholder = "30",
		Callback = function(v)
			local n = num(v, 0)
			if n then
				MAX_WAIT = n
			end
		end,
	})

	local Lock = Main:AddRightGroupbox("Lockers & players", "box")
	Lock:AddToggle("AutoOpen", {
		Text = "自动打开储物柜",
		Tooltip = "玩家落在同一槽位；然后升级 -> 装备最佳 -> 重新放置",
		Default = false,
		Callback = function(on)
			roster.open = on
			rosterSync()
		end,
	})
	Lock:AddToggle("AutoPlace", {
		Text = "自动放置储物柜",
		Tooltip = "空槽放入你最富有的储物柜；否则用超出你最弱玩家此差距的最富有储物柜替换（Roll）",
		Default = false,
		Callback = function(on)
			roster.place = on
			rosterSync()
		end,
	})
	Lock:AddToggle("AutoLevel", {
		Text = "自动升级玩家",
		Tooltip = "只处理地块上的玩家（远程占槽）；每 $/球 最便宜优先",
		Default = false,
		Callback = function(on)
			roster.level = on
			rosterSync()
		end,
	})
	Lock:AddInput("LevelCap", {
		Text = "等级上限",
		Tooltip = "停止升级玩家于此",
		Default = tostring(roster.cap),
		Numeric = true,
		Finished = true,
		Placeholder = "10",
		Callback = function(v)
			local n = num(v, 1)
			if n then
				roster.cap = math.floor(n)
			end
		end,
	})
	Lock:AddToggle("AutoEquip", {
		Text = "自动装备最佳",
		Tooltip = "达到上限的背包玩家会换到最弱槽位（即使 1 级）；否则在每次所有槽位玩家达到上限时调用游戏自带 EquipBestPlayerUnits",
		Default = false,
		Callback = function(on)
			roster.equip = on
			rosterSync()
		end,
	})

	local Loot = Window:AddTab("Sell & loot", "coins")
	local Sell = Loot:AddLeftGroupbox("Sell", "tag")
	Sell:AddToggle("SellLockers", {
		Text = "自动出售储物柜",
		Tooltip = "下方等级中未放置的储物柜；储物柜按原价出售",
		Default = false,
		Callback = function(on)
			roster.sellLockers = on
			rosterSync()
		end,
	})
	Sell:AddToggle("SellPlayers", {
		Text = "自动出售玩家",
		Tooltip = "背包里的玩家（从不包括槽位上的）来自下方等级",
		Default = false,
		Callback = function(on)
			roster.sellUnits = on
			rosterSync()
		end,
	})
	Sell:AddDropdown("SellBelow", {
		Text = "出售低于此等级的",
		Tooltip = "低于此等级的全部出售；此等级及以上保留。玩家的等级就是其储物柜的等级",
		Values = withNone(NOTHING, TIERS),
		Default = NOTHING,
		Callback = function(v)
			local k = pick(v, tierKey, NOTHING)
			if k ~= nil then
				sell.below = k or nil
			end
		end,
	})
	Sell:AddDropdown("KeepVariants", {
		Text = "保留变体",
		Tooltip = "永不卖这些变体",
		Values = VARIANTS,
		Default = {},
		Multi = true,
		AllowNull = true,
		Callback = function(v)
			refill(sell.keep, v, variantKey)
		end,
	})
	Sell:AddToggle("SellGuard", {
		Text = "保留强于最弱单位的",
		Tooltip = "永不卖任何强于我最弱槽位的东西",
		Default = sell.guard,
		Callback = function(on)
			sell.guard = on
		end,
	})

	local Map = Loot:AddRightGroupbox("Crates & spawns", "map-pin")
	Map:AddToggle("AutoCrates", {
		Text = "自动箱子",
		Tooltip = "拾取传送带的一堆并在出售 NPC 处出售；总是收集并出售抛光箱子",
		Default = false,
		Callback = function(on)
			crateLoop.set(on)
		end,
	})
	Map:AddToggle("Polish", {
		Text = "打磨箱子",
		Tooltip = "每个箱子都进抛光机（+30%，按其速度）而不是 NPC。关闭会排空排队项",
		Default = crate.polish,
		Callback = function(on)
			crate.polish = on
		end,
	})
	Map:AddInput("CrateMin", {
		Text = "在球处拾取",
		Default = tostring(crate.min),
		Numeric = true,
		Finished = true,
		Placeholder = tostring(CRATE_MIN),
		Callback = function(v)
			local n = num(v, 1)
			if n then
				crate.min = math.floor(n)
			end
		end,
	})
	Map:AddToggle("AutoSpawns", {
		Text = "自动代币与药水",
		Tooltip = "每个刷新节点的 Occupied 标志唤醒；变体优先，最稀有优先",
		Default = false,
		Callback = function(on)
			spawnWatch(on)
			spawnLoop.set(on)
		end,
	})
	Map:AddDropdown("SpawnKinds", {
		Text = "收集",
		Values = SPAWN_KINDS,
		Default = SPAWN_KINDS,
		Multi = true,
		AllowNull = true,
		Callback = function(v)
			refill(spawn.want, v)
		end,
	})

	local Gr = Window:AddTab("Grades", "star")
	local GrSec = Gr:AddLeftGroupbox("Grade reroll", "star")
	gradeToggle = GrSec:AddToggle("AutoGrade", {
		Text = "自动评级",
		Tooltip = "重抽一个槽位玩家直到达到停止评级，然后下一个。重抽会替换评级——A 可能变回 F",
		Default = false,
		Callback = function(on)
			grade.misses, grade.kill = 0, false
			gradeLoop.set(on)
		end,
	})
	GrSec:AddDropdown("GradeStop", {
		Text = "达到此等级停止",
		Tooltip = "此等级或更好不处理",
		Values = GRADES,
		Default = grade.stop,
		Callback = function(v)
			local k = pick(v, gradeKey)
			if k then
				grade.stop = k
			end
		end,
	})
	GrSec:AddDropdown("GradePay", {
		Text = "支付方式",
		Tooltip = "一次抽取为玩家 10 次掉落，并且总是保留你的储备（升级标签）",
		Values = PAY,
		Default = grade.pay,
		Callback = function(v)
			grade.pay = pick(v, ids(PAY)) or grade.pay
		end,
	})
	GrSec:AddDropdown("GradeWhich", {
		Text = "抽取哪些",
		Values = WHICH,
		Default = WHICH[1],
		Callback = function(v)
			local k = pick(v, ids(WHICH))
			if k then
				grade.picked = k == WHICH[2]
			end
		end,
	})
	local labels
	labels, unitKey = unitLabels()
	unitSig = unitsSig(labels, unitKey)
	-- Idx "GradeUnits" is skipped by the config manager (see ui.ignore): its labels follow your slots.
	unitsDrop = GrSec:AddDropdown("GradeUnits", {
		Text = "已选单位",
		Tooltip = "抽取哪些 = 仅已选。你槽位上的玩家。离开槽位的会被取消选择——回来时重新选",
		Values = labels,
		Default = {},
		Multi = true,
		AllowNull = true,
		Callback = function(v)
			-- Only labels on the current list: a SetValues that drops a tick re-fires this.
			table.clear(grade.want)
			for name in pairs(ticked(v)) do
				if unitKey[name] then
					grade.want[unitKey[name]] = true
				end
			end
		end,
	})

	ui.towerTab = Window:AddTab("Tower", "trophy")
	local TwSec = ui.towerTab:AddLeftGroupbox("Infinity Tower", "trophy")
	ui.towerToggle = TwSec:AddToggle("AutoTower", {
		Text = "自动塔",
		Tooltip = "保持一次运行——你队伍能清第 1 层的最高启用塔——结束后开始下一次。你刷取时服务器战斗；一次一个运行是游戏规则",
		Default = false,
		Callback = function(on)
			tower.kill = false
			table.clear(tower.parkUntil)
			table.clear(tower.strikes)
			tower.loop.set(on)
		end,
	})
	for _, key in ipairs(tower.list) do
		if tower.open(key) then
			ui.addTower(key)
		end
	end

	local Tr = Window:AddTab("Traits", "sparkles")
	local TrSec = Tr:AddLeftGroupbox("Trait reroll", "sparkles")
	ui.traitToggle = TrSec:AddToggle("AutoTrait", {
		Text = "自动特性",
		Tooltip = "重抽一个单位直到获得目标特性，然后下一个。重抽会替换特性；目标特性永不重抽。每次 1 个特性代币",
		Default = false,
		Callback = function(on)
			trait.misses, trait.kill = 0, false
			trait.loop.set(on)
		end,
	})
	local wantLabels = {}
	for _, l in ipairs(trait.labels) do
		if trait.want[trait.keyOf[l]] then
			table.insert(wantLabels, l)
		end
	end
	-- The trait picks below keep their own file (trait.save), so the config manager skips them (ui.ignore).
	TrSec:AddDropdown("TraitTargets", {
		Text = "目标特性",
		Tooltip = "这些中的任意一条都会结束该单位的抽取。默认：游戏重抽前会询问的项",
		Values = trait.labels,
		Default = wantLabels,
		Multi = true,
		AllowNull = true,
		Callback = function(v)
			table.clear(trait.want)
			for name in pairs(ticked(v)) do
				if trait.keyOf[name] then
					trait.want[trait.keyOf[name]] = true
				end
			end
			trait.save()
		end,
	})
	TrSec:AddDropdown("TraitWhich", {
		Text = "抽取哪些",
		Tooltip = "最佳优先：槽位玩家按 $/球。塔队：当前或上次运行的四个，槽位 1 优先",
		Values = trait.WHICH,
		Default = trait.which,
		Callback = function(v)
			local k = pick(v, ids(trait.WHICH))
			if k then
				trait.which = k
				trait.save()
			end
		end,
	})
	TrSec:AddDropdown("TraitAfter", {
		Text = "命中目标时",
		Tooltip = "下一个单位继续沿列表往下；停止会关闭自动特性",
		Values = trait.AFTER,
		Default = trait.after,
		Callback = function(v)
			local k = pick(v, ids(trait.AFTER))
			if k then
				trait.after = k
				trait.save()
			end
		end,
	})
	local keep = {}
	for guid in pairs(trait.picks) do
		local l = ui.labelOf(guid)
		if l then
			table.insert(keep, l)
		end
	end
	ui.traitUnits = TrSec:AddDropdown("TraitUnits", {
		Text = "已选单位",
		Tooltip = "抽取哪些 = 仅已选。你拥有的每个玩家",
		Values = ui.allLabels,
		Default = keep,
		Multi = true,
		AllowNull = true,
		Callback = function(v)
			-- Only labels on the current list: a SetValues that drops a tick re-fires this.
			table.clear(trait.picks)
			for name in pairs(ticked(v)) do
				if ui.allKey[name] then
					trait.picks[ui.allKey[name]] = true
				end
			end
			trait.save()
		end,
	})

	local Up = Window:AddTab("Upgrades", "trending-up")
	local UpSec = Up:AddLeftGroupbox("Permanent upgrades", "trending-up")
	UpSec:AddToggle("AutoUpgrades", {
		Text = "自动升级",
		Tooltip = "回本最快优先；查看标题了解幸运 / 开启时间 / 传送带等级的权重",
		Default = false,
		Callback = function(on)
			upgLoop.set(on)
		end,
	})
	local start = {}
	for _, shown in ipairs(UPG_NAMES) do
		if upgWant[upgKey[shown]] then
			table.insert(start, shown)
		end
	end
	UpSec:AddDropdown("UpgWhich", {
		Text = "哪些升级",
		Values = UPG_NAMES,
		Default = start,
		Multi = true,
		AllowNull = true,
		Callback = function(v)
			local set = ticked(v, upgKey)
			for name in pairs(upgWant) do
				upgWant[name] = set[name] == true
			end
		end,
	})
	UpSec:AddInput("MaxPayback", {
		Text = "最大回本（分钟）",
		Tooltip = "回本慢于此分钟数的升级会等待",
		Default = tostring(MAX_PAYBACK),
		Numeric = true,
		Finished = true,
		Placeholder = tostring(MAX_PAYBACK),
		Callback = function(v)
			local n = num(v, 0.1)
			if n then
				MAX_PAYBACK = n
			end
		end,
	})
	UpSec:AddInput("Reserve", {
		Text = "至少保留 $",
		Tooltip = "每个花费者——储物柜、等级、升级——都留下这么多",
		Default = "0",
		Finished = true,
		Placeholder = "0",
		Callback = function(v)
			local n = tostring(v):gsub("[%$,%s]", "")
			local ok, parsed = pcall(NumberUtils.AbbreviationToNumber, n)
			reserve = (ok and tonumber(parsed)) or tonumber(n) or reserve
		end,
	})
end

-- Loop threads lose the capability to write to the panel after their first yield, so they
-- leave text in upvalues and Heartbeat (our own identity) writes it.
-- Belt, Tower and Traits are status, not dashboard: they go to the strip (see the drain below).
local dashRow, dashText = {}, {}
do
	local Stats = Window:AddTab("Stats", "activity")
	dashRow.Plot = Stats:AddLeftGroupbox("Plot", "layout-grid"):AddLabel("reading...", true)
	dashRow.Session = Stats:AddLeftGroupbox("Session", "activity"):AddLabel("reading...", true)

	local Move = Stats:AddRightGroupbox("Teleport & idle", "footprints")
	Move:AddToggle("TpWhenFar", {
		Text = "需要时传送",
		Tooltip = "服务器需要你靠近时传送。关：仅远程；任何距离检查都会失败（F9 会显示）",
		Default = move.tp,
		Callback = function(on)
			move.tp = on
		end,
	})
	Move:AddToggle("TpBack", {
		Text = "传送后返回",
		Default = move.back,
		Callback = function(on)
			move.back = on
		end,
	})
	Move:AddToggle("TpPark", {
		Text = "在抽取站空闲",
		Tooltip = "传送后停在传送带旁而不是原位置",
		Default = move.park,
		Callback = function(on)
			move.park = on
		end,
	})
	Move:AddToggle("AntiAfk", {
		Text = "防挂机 + 重新进入",
		Tooltip = "同时停止游戏自带的 15 分钟切换到预约服务器",
		Default = true,
		Callback = function(on)
			afk.set(on)
		end,
	})
end

-- New towers get their section; the every-player lists follow sells and pulls. Slot picks
-- are held by guid, so a rebuilt list re-selects the same player under its new label.
function ui.syncAll()
	for _, key in ipairs(tower.list) do
		if not ui.shown[key] and tower.open(key) then
			ui.addTower(key)
			log(("tower: %s unlocked -- added to the Tower tab"):format(tower.title(key)))
		end
	end
	local labels, key = unitLabels(allUnits())
	local sig = unitsSig(labels, key)
	if sig == ui.allSig then
		return
	end
	ui.allSig, ui.allKey, ui.allLabels = sig, key, labels
	for _, s in ipairs(ui.slotDrops) do
		local c = tower.cfg(s.key)
		local g = c.slots[s.i]
		local l = g ~= "" and ui.labelOf(g) or nil
		if g ~= "" and not l then
			g = ""
			log(("tower: %s slot %d's player is gone -- slot emptied"):format(tower.title(s.key), s.i))
		end
		pcall(function()
			s.drop:SetValues(withNone(ui.NONE, labels))
			s.drop:SetValue(l or ui.NONE) -- re-fires the callback with the pick we just resolved
		end)
		c.slots[s.i] = g -- a SetValues that dropped the old label re-fired nil; put ours back
	end
	save()
	if ui.traitUnits then
		local picks, keep = table.clone(trait.picks), {}
		for guid in pairs(picks) do
			local l = ui.labelOf(guid)
			if l then
				table.insert(keep, l)
			end
		end
		pcall(function()
			ui.traitUnits:SetValues(labels)
			ui.traitUnits:SetValue(keep)
		end)
		table.clear(trait.picks)
		for guid in pairs(picks) do
			trait.picks[guid] = true
		end
	end
end

-- The Units list follows your slots. Rebuilt only when the line-up changes (a dropdown that
-- redraws under the cursor is unusable), and a pick that left its slot is dropped
-- from the ticks AND the set, so the panel never shows less than the script will roll.
local function syncUnits()
	local labels, key = unitLabels()
	local sig = unitsSig(labels, key)
	if sig == unitSig then
		return
	end
	unitSig, unitKey = sig, key
	local byGuid, keep = {}, {}
	for label, guid in pairs(key) do
		byGuid[guid] = label
	end
	for guid in pairs(grade.want) do
		if byGuid[guid] then
			table.insert(keep, byGuid[guid])
		else
			grade.want[guid] = nil
			local u = (data().PlayerUnits or {})[guid]
			log(("%s left its slot -- unpicked for grading"):format(u and tostring(u.PlayerUnitName) or "a picked player"))
		end
	end
	local want = table.clone(grade.want)
	pcall(function()
		unitsDrop:SetValues(labels)
		unitsDrop:SetValue(keep) -- the ticks, re-firing the callback with them
	end)
	table.clear(grade.want) -- those callbacks rebuilt the set from the ticks; put ours back
	for guid in pairs(want) do
		grade.want[guid] = true
	end
end

local drain = RunService.Heartbeat:Connect(function()
	if grade.kill then
		grade.kill = false
		pcall(gradeToggle.SetValue, gradeToggle, false)
	end
	if unitsDrop and os.clock() - unitsAt > UNITS_GAP then
		unitsAt = os.clock()
		pcall(syncUnits)
	end
	if tower.kill then
		tower.kill = false
		pcall(ui.towerToggle.SetValue, ui.towerToggle, false)
	end
	if trait.kill then
		trait.kill = false
		pcall(ui.traitToggle.SetValue, ui.traitToggle, false)
	end
	if ui.towerTab and os.clock() - ui.allAt > ALL_UNITS_GAP then
		ui.allAt = os.clock()
		local ok, err = pcall(ui.syncAll)
		if not ok then
			warn("[bluelock] tower/trait lists: " .. tostring(err))
		end
	end
	for key, text in pairs(tower.texts) do
		tower.texts[key] = nil
		pcall(ui.setText, ui.planPara[key], text)
	end
	for title, text in pairs(dashText) do
		dashText[title] = nil
		if dashRow[title] then
			pcall(ui.setText, dashRow[title], text)
		else
			ui.strip[title] = ui.flat(text, ui.stripLines[title])
		end
	end
	if pending then
		ui.note, pending = pending, nil
	end
	local now = os.clock()
	if now >= ui.stripAt then
		ui.stripAt = now + 0.5
		pcall(function()
			Window:SetStatus({
				{ "Cash", money(cash()) },
				{ "Income", money(incomePerSec()) .. "/s" },
				{ "Belt", ui.strip.Belt },
				{ "Tower", ui.strip.Tower },
				{ "Traits", ui.strip.Traits },
				{ "Now", ui.esc(ui.note) },
			})
		end)
	end
end)

local builders = {
	-- Live while stopped, so the "short" figure counts down as your cash comes in.
	Belt = function()
		if rollLoop.on and roll.stoppedOn then
			return "STOPPED -- buy it to keep rolling\n" .. explain(roll.stoppedOn.box, roll.stoppedOn.variant)
		end
		return (rollLoop.on and "rolling" or "off") .. (roll.lastStop and ("   last stop: " .. roll.lastStop) or "")
	end,
	Plot = function()
		local s = slots()
		local units, lockers = 0, 0
		for _, p in ipairs(s) do
			local t = p:GetAttribute("Type")
			units = units + (t == "PlayerUnit" and 1 or 0)
			lockers = lockers + (t == "Box" and 1 or 0)
		end
		local w, wv = weakest()
		local lines = {
			("cash %s   income %s/s"):format(money(cash()), money(incomePerSec())),
			("slots %d: %d players, %d opening   lockers in bag %d"):format(#s, units, lockers, lockersWaiting()),
			("weakest slot %s at %s/ball (cap %d)"):format(w and w.Name or "-", money(wv or 0), target()),
		}
		if polisher() then
			local p, rate = data().Polisher or {}, polishRate()
			local queued = p.PendingCash or 0
			table.insert(lines, ("polisher: pending %s (~%ds at %s/s)   polished %s"):format(money(queued), rate > 0 and math.floor(queued / rate) or 0, money(rate), money(p.PolishedCash or 0)))
		end
		table.insert(lines, ("grade tokens %d"):format(gradeTokens()))
		return table.concat(lines, "\n")
	end,
	Tower = function()
		local lines = {}
		if os.clock() - tower.lastTick < TOWER_IDLE then
			table.insert(lines, ("running %s, floor %d (best %d)"):format(tower.title(tower.name), tower.floor, tower.best(tower.name)))
		else
			table.insert(lines, tower.loop.on and "between runs" or "no run seen -- Auto tower is off")
		end
		if #tower.team > 0 then
			local names = {}
			for _, g in ipairs(tower.team) do
				table.insert(names, tower.who(g))
			end
			table.insert(lines, "team: " .. table.concat(names, " > "))
		end
		if tower.last then
			table.insert(lines, "last: " .. tower.last)
		end
		return table.concat(lines, "\n")
	end,
	Traits = function()
		local lines = { ("Trait tokens %d"):format(trait.tokens()) }
		local e = trait.targets()[1]
		if e then
			table.insert(lines, ("next: %s (now %s)   %s"):format(tostring(e.u.PlayerUnitName), trait.text(e.u.Trait), trait.pity(e.u)))
		else
			table.insert(lines, "nothing to roll in '" .. trait.which .. "'")
		end
		return table.concat(lines, "\n")
	end,
	Session = function()
		local on, hops = {}, {}
		for _, l in ipairs(loops) do
			if l.on then
				table.insert(on, l.name)
			end
		end
		for key, r in pairs(route) do
			if r.hopFirst then
				table.insert(hops, key)
			end
		end
		return table.concat({
			("rolls %d   bought %d   opened %d   placed %d (%d replaced)"):format(stats.rolls, stats.bought, stats.opened, stats.placed, stats.replaced),
			("levels %d   sold %d lockers, %d players   crates %d sold, %d polished   upgrades %d"):format(
				stats.levels,
				stats.soldL,
				stats.soldU,
				stats.crates,
				stats.polished,
				stats.upgrades
			),
			("grade rolls %d   trait rolls %d   tower runs %d started, %d ended"):format(stats.grades, stats.traits, stats.towerRuns, stats.towerEnds),
			("spawns %d (lost %d races)   hop first: %s"):format(stats.spawns, stats.lost, #hops > 0 and table.concat(hops, ", ") or "none"),
			("running: %s   at: %s"):format(#on > 0 and table.concat(on, ", ") or "nothing", mark),
		}, "\n")
	end,
}

local dashGen = 0
local function startDash()
	dashGen = dashGen + 1
	local mine_ = dashGen
	task.spawn(function()
		while dashGen == mine_ do
			for title, build in pairs(builders) do
				local ok, text = pcall(build)
				dashText[title] = ok and text or ("unreadable: " .. tostring(text))
			end
			task.wait(DASH_GAP)
		end
	end)
end

-- A starting Default = true doesn't fire the callback; arm it by hand.
afk.set(true)
startDog()
startDash()
say(("ready -- %d slots, cash %s"):format(#slots(), money(cash())))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- Last, so the autoload finds every control. Skipped: the lists that follow your line-up (their
-- labels change with it) and the tower / trait picks, which keep their own file (SAVE_FILE).
do
	local ignore = { "GradeUnits", "TraitUnits", "TraitTargets", "TraitWhich", "TraitAfter" }
	for _, key in ipairs(tower.list) do
		table.insert(ignore, "Tower_" .. key .. "_On")
		table.insert(ignore, "Tower_" .. key .. "_Auto")
		for i = 1, tower.slotsN do
			table.insert(ignore, "Tower_" .. key .. "_Slot" .. i)
		end
	end
	Window:AddSettingsTab("BlueLockFarm", ignore)
end

-- close ----------------------------------------------------------------------
local function stopAll()
	for _, l in ipairs(loops) do
		l.set(false)
	end
	spawnWatch(false)
	dogGen = dogGen + 1
	dashGen = dashGen + 1
	afk.set(false) -- a stopped script must not rejoin you
	for _, c in ipairs(listeners) do
		c:Disconnect()
	end
	pcall(drain.Disconnect, drain)
end

Library:OnUnload(function()
	stopAll()
	getgenv().blueLockFarmStop = nil
end)

getgenv().blueLockFarmStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().blueLockFarmStop = nil
end
