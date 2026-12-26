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

--[[ Build a Pyramid -- haul blocks from the quarry to the pyramid, train, upgrade (123720558354386)

     BUILD   : lap after lap: hop onto the ground of the quarry, Pickup until your hands are full, hop to the
               part of the current pyramid layer with the most free cells, Place until your hands are empty.
               Nothing walks. About 24 blocks per 2.5s at Strength 806; the game's own bulk upgrades and
               Strength are what raise it. Hops land on the floor, not in the air.
     TRAIN   : StartBench on gym 1. The bench keeps paying after you leave it, so it runs beside the farm.
               Strength is the carry capacity (1 + level). Watches the stat and restarts the bench if it stops.
     UPGRADE : the cheaper next level of Bulk Pickup / Bulk Place, while a grab or a place is still smaller
               than your carry capacity. Fewer calls per lap; the capacity, not the call count, is the cap.
     KEEP    : the game's own AFK activity ping every few seconds (the game moves an idle player to an AFK
               server after 18 minutes) plus the usual Idled click.

     Probed and dead (do not re-probe):
       Pickup from 243 studs away         refused. Inside the Region:Quarry volume every call is answered
       Place on a cell 66 studs away      refused (range is 32 * (1 + 0.1 * placementRange level))
       StartBench from 109 studs away     refused; from 4 studs it starts
       hops (up to 371 studs)             all stuck, 20 of 20. No speed check, no snap-back
       call gap                           Pickup and Place answered at 0.02s; replies take ~0.07s, that is the pace
       codes                              WELCOME (500 Speed + 500 Strength), FREECODE (500 coins) one-time and spent,
                                          PYRAMID1500 FullyClaimed
     Facts the loop leans on:
       A refusal still returns the carry state ("count:units:...") as the second value, so the unit
       counter is read off every reply, refused or not. The first call after a 0.1s hop is refused
       (the server has not seen you arrive yet), so the phases retry instead of sleeping longer.
     Not wired (Robux): CommerceService, the SkipTiers products, gym 9.
     Not wired (not asked): placementRange (hopping makes range irrelevant), treadmills, gyms 2-8 (they need
       completed pyramids), the group free gift, muting the completion cutscene.
     UNPROVEN (prints its first outcome to F9): a pyramid completing mid-run (the loop waits for the reset),
       the bench surviving hundreds of laps (the watchdog restarts it), a layer change in the middle of a lap.

     RightControl opens / closes the panel. Stop: getgenv().pyramidStop() ]]

-- config ---------------------------------------------------------------------
local HOP_SETTLE = 0.1 -- after every teleport. Raise if the first Pickup/Place after a hop keeps being refused for more than a call or two
local CALL_GAP = 0.02 -- between Pickup / Place calls. 0.02 was fully answered; the reply time (~0.07s) is the real pace
local RETRY_GAP = 0.05 -- after a refusal that is not "full" / "empty"
local MISS_MAX = 6 -- refusals in a row before a phase gives up
local CALL_TIMEOUT = 5 -- an InvokeServer with no reply inside this is abandoned
local STAND_UP = 5 -- studs above a cell's centre to land on the pyramid (block top is 1.5 up, the root 3 above the feet)
local GROUND_UP = 3.5 -- studs above the quarry floor to land
local ARRIVE_NEAR = 15 -- a hop that ends further than this from its target did not stick
local RANGE_MARGIN = 2 -- a cell must be this far inside the place range
local SPACE_CELLS = 4 -- the next Place keeps this many cells off the last ones: the server fills extras within 3 of each
local SPACE_SECONDS = 1.2 -- ...for this long, until the replica shows them
local STALL_LAPS = 4 -- laps in a row that placed nothing before the toggle switches itself off and says why
local WAIT_POLL = 2 -- while the pyramid is complete / rebuilding
local BENCH_CHECK = 6 -- how often the bench is checked for still paying
local BENCH_SETTLE = 1.5 -- after StartBench, before the first reading
local UPGRADE_EVERY = 3
local UPGRADE_BACKOFF = 15 -- an upgrade the server did not take is not retried for this long
local AFK_EVERY = 4 -- the game's own client reports activity every 5s

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().pyramidStop then
	getgenv().pyramidStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[pyramid]", ...)
end

-- The panel strip is drained from a Heartbeat, which the engine calls with our own identity.
-- A loop thread that writes to the window directly throws "lacking capability Plugin" after its first task.wait.
local pending, lastSaid = {}, nil
local function say(msg, quiet)
	pending.now = msg
	if not quiet and msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

-- game -----------------------------------------------------------------------
local Services
do
	local packages = ReplicatedStorage:WaitForChild("Packages", 15)
	local index = packages and packages:WaitForChild("_Index", 15)
	for _, c in ipairs(index and index:GetChildren() or {}) do
		if c.Name:lower():find("knit") then -- the folder is versioned (sleitnick_knit@1.7.0): match inside the name
			local k = c:FindFirstChild("knit")
			Services = k and k:FindFirstChild("Services")
			if Services then
				break
			end
		end
	end
end
local Regions = workspace:WaitForChild("Regions", 15)
local Quarry = Regions and Regions:WaitForChild("Region:Quarry", 15)
-- Knit makes its remotes a moment after the server starts: wait for each one rather than indexing it
local function remote(service, kind, name, optional)
	local s = Services:WaitForChild(service, optional and 5 or 20)
	local k = s and s:WaitForChild(kind, optional and 5 or 20)
	local r = k and k:WaitForChild(name, optional and 5 or 20)
	if not r then
		if optional then
			warn("[pyramid] optional remote " .. service .. "." .. kind .. "." .. name .. " is missing; running without it")
			return nil
		end
		error(service .. "." .. kind .. "." .. name .. " never appeared")
	end
	return r
end
local ok, Pickup, Place, StartBench, StopBench, PurchaseUpgrade, AfkActivity, CarryChanged, BlockPlaced, StatValues, PR, UL, UCat, UE, PyramidConfig, CarryConfig, StatProgression, Suffixes = pcall(function()
	local Shared = ReplicatedStorage.Shared
	return remote("BookService", "RF", "Pickup"),
		remote("PyramidService", "RF", "Place"),
		remote("GymService", "RF", "StartBench"),
		remote("GymService", "RF", "StopBench"),
		remote("DataService", "RF", "PurchaseUpgrade"),
		remote("AFKService", "RE", "Activity", true),
		remote("BookService", "RE", "CarryStateChanged", true),
		remote("PyramidService", "RE", "BlockPlaced", true),
		remote("DataService", "RP", "StatValues", true),
		require(Shared.Placement.PyramidRuntime),
		require(Shared.Upgrades.UpgradeLevels),
		require(Shared.Config.UpgradeCatalog),
		require(Shared.Upgrades.UpgradeEffects),
		require(Shared.Config.PyramidConfig),
		require(Shared.Config.CarryConfig),
		require(Shared.Stats.StatProgression),
		require(Shared.Stats.Suffixes)
end)
if not (ok and Quarry) then
	warn("[pyramid] the game's remotes or modules were not found (" .. tostring(Pickup) .. "); it has probably been updated")
	return
end

local SUFFIX = {}
for i, s in ipairs(Suffixes) do
	SUFFIX[s] = 1000 ^ (i - 1)
end
local function parseNum(v) -- "1,100" -> 1100, "2.5K" -> 2500
	local s = tostring(v):gsub("[%$,%s]", "")
	local n, suf = s:match("^(%-?%d*%.?%d+)(%a*)$")
	local mult = n and SUFFIX[suf]
	return mult and tonumber(n) * mult or nil
end
assert(parseNum("1,100") == 1100 and parseNum("2.5K") == 2500 and parseNum("x") == nil)
local function fmt(n)
	if not n then
		return "-"
	end
	local i = 1
	while n >= 1000 and Suffixes[i + 1] do
		n, i = n / 1000, i + 1
	end
	return (i == 1 and "%d" or "%.2f"):format(n) .. Suffixes[i]
end

local units, coins = nil, nil -- carried blocks (read off every reply's receipt) and the coin balance (StatValues)
local stats = { laps = 0, placed = 0, grabs = 0, t0 = os.clock() }
local function seen(receipt)
	local u = type(receipt) == "string" and receipt:match("^%d+:(%d+)")
	if u then
		units = tonumber(u)
	end
end
local function capacity()
	return StatProgression.carryCapacityForLevel(CarryConfig.Capacity, player:GetAttribute("StrengthLevel"))
end
local function leaderstat(name)
	local ls = player:FindFirstChild("leaderstats")
	local v = ls and ls:FindFirstChild(name)
	return v and tostring(v.Value)
end

local conns = {}
if CarryChanged then
	table.insert(conns, CarryChanged.OnClientEvent:Connect(seen))
end
if StatValues then
	table.insert(conns, StatValues.OnClientEvent:Connect(function(t)
		if type(t) == "table" and parseNum(t.Coins) then
			coins = parseNum(t.Coins)
		end
	end))
end

-- world ----------------------------------------------------------------------
local recent = {} -- cells just placed on (and the extras the server added), kept clear of for a moment
local function nearRecent(x, z)
	local now = os.clock()
	for i = #recent, 1, -1 do
		local r = recent[i]
		if now - r.t > SPACE_SECONDS then
			table.remove(recent, i)
		elseif math.abs(r.x - x) <= SPACE_CELLS and math.abs(r.z - z) <= SPACE_CELLS then
			return true
		end
	end
	return false
end
local function mark(g, layer, s)
	local x, z = g.fromSlotIndex(layer, s)
	if x then
		recent[#recent + 1] = { x = x, z = z, t = os.clock() }
	end
end
if BlockPlaced then
	table.insert(conns, BlockPlaced.OnClientEvent:Connect(function(layer, slots)
		local c = PR.getContext(workspace)
		if c and type(slots) == "table" then
			for _, s in ipairs(slots) do
				mark(c.geometry, layer, s)
			end
		end
	end))
end

-- nearest free cell of the current layer to `at` (the finder the game's own ghost uses). reachFrom / reach
-- keep only cells the server will accept from where you stand; spaced skips cells next to the last Places
local function pickCell(at, radius, reachFrom, reach, spaced)
	local c = PR.getContext(workspace)
	if not c or c.model:GetAttribute("Complete") == true then
		return nil
	end
	local layer, gen = c.model:GetAttribute("CurrentLayer"), c.model:GetAttribute("PlacementGeneration")
	if not layer then
		return nil
	end
	local folder, g = c.model:FindFirstChild("Layer" .. layer), c.geometry
	local s = g.findNearestFreeSlot(layer, at, function(i)
		if not PR.isSlotFreeInReplica(folder, layer, i, nil, g) then
			return false
		end
		local x, z = g.fromSlotIndex(layer, i)
		if reachFrom and (g.getCellPosition(layer, x, z) - reachFrom).Magnitude > reach then
			return false
		end
		return not (spaced and nearRecent(x, z))
	end, radius)
	if not s then
		return nil
	end
	local x, z = g.fromSlotIndex(layer, s)
	return layer, s, gen, g.getCellPosition(layer, x, z), g
end

-- A spot over a free cell in the busiest part of the layer: the 3x3 patches (10x10 cells each) with the most
-- free cells. ponytail: counts the '0's of the occupancy masks, so a patch hanging over the layer's edge counts a
-- little high; the free-cell finder below it is what decides, this only picks where to start
local function bestSpot()
	local c = PR.getContext(workspace)
	local layer = c and c.model:GetAttribute("CurrentLayer")
	if not layer or c.model:GetAttribute("Complete") == true then
		return nil
	end
	local g, folder = c.geometry, c.model:FindFirstChild("Layer" .. layer)
	local side, patch = g.getLayerSide(layer), PyramidConfig.PatchSide
	local anchor
	if folder and folder:GetAttribute("OccupancyVersion") == 1 then
		local cols = g.getPatchColumns(layer)
		local free = {}
		for i = 1, cols * cols do
			local m = folder:GetAttribute("OccupiedPatch" .. i)
			free[i] = type(m) == "string" and select(2, m:gsub("0", "")) or 0
		end
		local best, bestScore = nil, 0
		for pz = 0, cols - 1 do
			for px = 0, cols - 1 do
				local score = 0
				for dz = -1, 1 do
					for dx = -1, 1 do
						local qx, qz = px + dx, pz + dz
						if qx >= 0 and qx < cols and qz >= 0 and qz < cols then
							score += free[qz * cols + qx + 1]
						end
					end
				end
				if score > bestScore then
					best, bestScore = { px, pz }, score
				end
			end
		end
		if best then
			anchor = g.getCellPosition(layer, math.min(best[1] * patch + patch // 2, side - 1), math.min(best[2] * patch + patch // 2, side - 1))
		end
	end
	anchor = anchor or g.getCellPosition(layer, side // 2, side // 2)
	local _, _, _, p = pickCell(anchor, side, nil, nil, false)
	return p and CFrame.new(p + Vector3.new(0, STAND_UP, 0))
end

local quarryStand = nil
local function findQuarryStand() -- the floor under the middle of the quarry volume, so hops land on the ground
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local skip = { Quarry }
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character then
			table.insert(skip, p.Character)
		end
	end
	params.FilterDescendantsInstances = skip
	local hit = workspace:Raycast(Quarry.Position, Vector3.new(0, -400, 0), params)
	local top = Quarry.Position.Y + Quarry.Size.Y / 2
	local y = hit and hit.Position.Y + GROUND_UP or Quarry.Position.Y
	quarryStand = CFrame.new(Quarry.Position.X, math.min(y, top), Quarry.Position.Z)
	return quarryStand
end

local function root()
	local c = player.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end
local function hop(cf) -- true when the move stuck
	local hrp = root()
	if not hrp then
		return false
	end
	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.CFrame = cf
	task.wait(HOP_SETTLE)
	hrp = root()
	return hrp ~= nil and (hrp.Position - cf.Position).Magnitude < ARRIVE_NEAR
end

-- the character: one claim, wrapped around everything that teleports, and nothing else
local busy, waiting = false, 0
local function claim(fn)
	waiting += 1
	while busy do
		task.wait()
	end
	waiting -= 1
	busy = true
	local good, err = pcall(fn)
	busy = false
	if not good then
		log("error: " .. tostring(err))
	end
	return good
end

local function callTimed(remote, ...) -- returns the first two replies, or nil when it errored or timed out
	local args, done, out = table.pack(...), false, nil
	task.spawn(function()
		out = table.pack(pcall(remote.InvokeServer, remote, table.unpack(args, 1, args.n)))
		done = true
	end)
	local deadline = os.clock() + CALL_TIMEOUT
	while not done and os.clock() < deadline do
		task.wait()
	end
	if done and out[1] then
		return out[2], out[3], out[4]
	end
	return nil
end

-- farm -----------------------------------------------------------------------
-- The server's real carry cap can sit under the client's formula (1 + StrengthLevel). When it refuses grabs while
-- you hold blocks, that is "full": the number is kept (until Strength changes) so the next lap does not hop to the
-- quarry for nothing, and the lap goes on to place what it holds.
local learned = nil -- { at = capacity() when learned, units = what the server held at }
local function fullAt()
	local cap = capacity()
	return learned and learned.at == cap and learned.units or cap
end
local function fill(alive) -- Pickup until the hands are full
	local miss = 0
	while alive() and (units == nil or units < fullAt()) do
		local good, receipt = callTimed(Pickup, Quarry)
		seen(receipt) -- a refusal carries the state too
		if good == true then
			miss = 0
			stats.grabs += 1
		else
			miss += 1
			if miss >= MISS_MAX then
				local hrp = root()
				if units and units > 0 then
					learned = { at = capacity(), units = units }
					log(("quarry refuses grabs at %d units (formula says %d): treating that as full"):format(units, capacity()))
					return nil
				end
				log(("quarry refused %d grabs with empty hands | stood %s | %s from the quarry centre | cap %d"):format(
					MISS_MAX, tostring(hrp and hrp.Position), hrp and math.floor((hrp.Position - Quarry.Position).Magnitude) or "?", capacity()))
				return "the quarry refused " .. MISS_MAX .. " grabs with empty hands"
			end
			task.wait(RETRY_GAP)
		end
		task.wait(CALL_GAP)
	end
end

local function drain(alive) -- Place until the hands are empty, moving to a fuller part of the layer when none is in reach
	local miss, moves = 0, 0
	while alive() and (units == nil or units > 0) do
		local hrp = root()
		if not hrp then
			return "wait"
		end
		local reach = UE.placeDistance(player, PyramidConfig.PlaceDistance) - RANGE_MARGIN
		local layer, s, gen, _, g = pickCell(hrp.Position, math.ceil(reach / PyramidConfig.BlockSize), hrp.Position, reach, true)
		if not layer then
			local cf = bestSpot()
			if not cf then
				return "wait" -- complete, rebuilding or not streamed in: keep the blocks and look again
			end
			moves += 1
			if moves > 3 then
				return "no free cell in reach after " .. (moves - 1) .. " moves"
			end
			if not hop(cf) then
				return "the hop onto the pyramid did not stick"
			end
		else
			local good, receipt, n = callTimed(Place, layer, s, gen)
			seen(receipt)
			if good == true then
				miss = 0
				stats.placed += n or 1
				mark(g, layer, s)
			else
				miss += 1
				if miss >= MISS_MAX then
					return "the pyramid refused " .. MISS_MAX .. " places"
				end
				task.wait(RETRY_GAP)
			end
		end
		task.wait(CALL_GAP)
	end
end

local function lap(alive) -- returns nil, or why it got nowhere ("wait" = not a failure)
	if not root() then
		return "wait"
	end
	if units == nil or units < fullAt() then
		if not hop(quarryStand or findQuarryStand()) then
			return "the hop to the quarry did not stick"
		end
		say("quarry: grabbing", true)
		local why = fill(alive)
		if why and units == 0 then
			-- the floor spot was refused with empty hands: the spot probe 2 proved (middle of the volume, in the air) once
			log("retrying the quarry from the middle of the volume")
			hop(CFrame.new(Quarry.Position + Vector3.new(0, 4, 0)))
			why = fill(alive)
		end
		if why then
			return why
		end
	end
	if not alive() then
		return nil
	end
	if units == 0 then
		return "nothing was picked up"
	end
	local cf = bestSpot()
	if not cf then
		return "wait"
	end
	say("pyramid: placing", true)
	if not hop(cf) then
		return "the hop onto the pyramid did not stick"
	end
	return drain(alive)
end

local farm = { on = false, gen = 0 }
local farmToggle
local function setFarm(state)
	farm.gen += 1
	farm.on = state
	if not state then
		return
	end
	local mine = farm.gen
	local function alive()
		return farm.on and farm.gen == mine
	end
	task.spawn(function()
		pcall(findQuarryStand)
		local stalled = 0
		while alive() do
			local before, why = stats.placed, nil
			claim(function()
				why = lap(alive)
			end)
			if not alive() then
				break
			end
			if why == "wait" then
				say("waiting: the pyramid is complete, rebuilding or not loaded")
				task.wait(WAIT_POLL)
			elseif stats.placed == before then
				stalled += 1
				say(why or "a lap placed nothing", true)
				if stalled >= STALL_LAPS then
					log("stopped: " .. tostring(why or "laps placed nothing"))
					say("stopped: " .. tostring(why or "laps placed nothing"))
					pcall(function()
						if farm.gen == mine then
							farmToggle:SetValue(false)
						end
					end)
					return
				end
			else
				stalled = 0
				stats.laps += 1
			end
			if waiting > 0 then
				task.wait() -- let a waiting bench start take the character between laps
			end
		end
	end)
end

-- train ----------------------------------------------------------------------
local function startBench() -- body for claim: hop to bench 1, start it, hop back
	local gym = workspace:FindFirstChild("Gym")
	local folder = gym and gym:FindFirstChild("1")
	local pp = folder and folder:FindFirstChild("PromptPart", true)
	local hrp = root()
	if not (pp and hrp) then
		say("bench: gym 1 is not loaded")
		return false
	end
	local back = hrp.CFrame
	if not hop(CFrame.new(pp.Position + Vector3.new(0, 3, 4))) then
		say("bench: the hop did not stick")
		hop(back)
		return false
	end
	local good = callTimed(StartBench, "1")
	hop(back)
	if good ~= true then
		say("bench: the server refused StartBench")
	end
	return good == true
end

local bench = { on = false, gen = 0 }
local function setBench(state)
	bench.gen += 1
	bench.on = state
	if not state then
		task.spawn(function()
			pcall(callTimed, StopBench) -- server state: it keeps training until told, even from far away
		end)
		return
	end
	local mine = bench.gen
	task.spawn(function()
		local last = nil
		while bench.on and bench.gen == mine do
			local now = leaderstat("Strength")
			if now == nil or now == last then -- not rising: (re)start it
				claim(function()
					if bench.on and bench.gen == mine then
						startBench()
					end
				end)
				task.wait(BENCH_SETTLE)
				last = leaderstat("Strength")
			else
				last = now
				say("bench: training", true)
			end
			task.wait(BENCH_CHECK)
		end
	end)
end

-- upgrade --------------------------------------------------------------------
local UPGRADES = { "bulkPickup", "bulkPlace" } -- placementRange is not wired: hopping makes range irrelevant
local upgrade = { on = false, gen = 0 }
local backoff = {}
local function setUpgrade(state)
	upgrade.gen += 1
	upgrade.on = state
	if not state then
		return
	end
	local mine = upgrade.gen
	task.spawn(function()
		while upgrade.on and upgrade.gen == mine do
			local best, bestCost
			for _, id in ipairs(UPGRADES) do
				local def = UCat.ById[id]
				local lvl = UL.fromPlayer(player, id)
				local cost = def and lvl < def.MaxLevel and def.Costs[lvl + 1]
				-- a grab / a place that already holds your whole capacity gains nothing from the next level
				if cost and 1 + lvl < capacity() and (backoff[id] or 0) <= os.clock() and coins and cost <= coins and (not bestCost or cost < bestCost) then
					best, bestCost = id, cost
				end
			end
			if best then
				local before = UL.fromPlayer(player, best)
				local reply = callTimed(PurchaseUpgrade, best)
				task.wait(0.5)
				if UL.fromPlayer(player, best) > before then
					log(("bought %s level %d for %s"):format(best, before + 1, fmt(bestCost)))
				else
					backoff[best] = os.clock() + UPGRADE_BACKOFF
					log(("%s was not bought (reply %s)"):format(best, tostring(reply)))
				end
			end
			task.wait(UPGRADE_EVERY)
		end
	end)
end

-- keep -----------------------------------------------------------------------
local afk = { on = false, gen = 0 }
local function setAfk(state)
	afk.gen += 1
	afk.on = state
	if not state then
		return
	end
	local mine = afk.gen
	task.spawn(function()
		while afk.on and afk.gen == mine do
			if AfkActivity then
				pcall(AfkActivity.FireServer, AfkActivity)
			end
			task.wait(AFK_EVERY)
		end
	end)
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Build a Pyramid", statusBar = true })
if not Window then
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "triangle")
local Build = Tab:AddLeftGroupbox("Pyramid", "triangle")
local Train = Tab:AddRightGroupbox("Train", "dumbbell")
local Up = Tab:AddRightGroupbox("Upgrades", "trending-up")
local Keep = Tab:AddRightGroupbox("Keep alive", "shield")

farmToggle = Build:AddToggle("Farm", {
	Text = "自动建造金字塔",
	Tooltip = "跳到采石场底层，抓满，跳到当前层最空的位置，放空。会移动角色：不要与自动训练的跳跃同时运行（它们轮流）",
	Default = false,
	Callback = setFarm,
})
Train:AddToggle("Bench", {
	Text = "自动训练力量（卧推 1）",
	Tooltip = "开始健身房 1 号卧推然后离开；任意位置持续收益。力量是你的携带容量。属性停止上升会重启，取消勾选或卸载会停止",
	Default = false,
	Callback = setBench,
})
Up:AddToggle("Upgrade", {
	Text = "自动升级（批量拾取/放置）",
	Tooltip = "在单次抓取/放置仍小于携带容量时，购买批量拾取或放置中更便宜的下一级。仅金币：不触碰 Robux 渠道",
	Default = false,
	Callback = setUpgrade,
})
Keep:AddToggle("Afk", {
	Text = "防挂机",
	Tooltip = "每隔几秒发送游戏自身的活动 ping。游戏会在 18 分钟后把闲置玩家移到挂机服务器",
	Default = true,
	Callback = setAfk,
})
setAfk(true) -- Default does not fire the callback, so arm it by hand

-- Calling a function out of a game module (PR.getContext, capacity) switches the calling thread to that script's
-- context, and a SetStatus after it throws "lacking capability Plugin" every beat. So the game's functions are
-- read on their own thread into plain values, and the Heartbeat below only touches those.
local info, infoLive = { layer = "-", cap = 0 }, true
task.spawn(function()
	while infoLive do
		pcall(function()
			local c = PR.getContext(workspace)
			info.layer = c and (c.model:GetAttribute("Complete") == true and "done" or c.model:GetAttribute("CurrentLayer")) or "-"
			info.cap = capacity()
		end)
		task.wait(0.5)
	end
end)

local note = "idle"
local nextStrip = 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	if pending.now then
		note, pending.now = pending.now, nil
	end
	local now = os.clock()
	if now < nextStrip then
		return
	end
	nextStrip = now + 0.5
	local mins = (now - stats.t0) / 60
	Window:SetStatus({
		{ "Coins", fmt(coins) },
		{ "Strength", leaderstat("Strength") or "-" },
		{ "Carry", (units or 0) .. "/" .. info.cap },
		{ "Layer", info.layer },
		{ "Placed", stats.placed },
		{ "Per min", mins > 0.2 and math.floor(stats.placed / mins) or "-" },
		{ "Laps", stats.laps },
		{ "Now", note },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("PyramidBuilder", {})

local VirtualUser = game:GetService("VirtualUser")
table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

-- close ----------------------------------------------------------------------
local function stopAll()
	infoLive = false
	setFarm(false)
	setUpgrade(false)
	setAfk(false)
	if bench.on then
		setBench(false) -- StopBench: the bench is server state and outlives the panel
	end
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().pyramidStop = nil
end)

getgenv().pyramidStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().pyramidStop = nil
end
