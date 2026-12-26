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

--[[ Build to Kill Zombie -- drive, hunt, roll, buy, upgrade, repeat (105011592530400)

     FARM   : launch, drive, return, repeat. The car is driven by the game's own physics
              step off Humanoid.MoveDirection (the path its mobile thumbstick uses), so the
              steering here is a real input, not a teleport -- the server's speed validator
              (RunValidationConfig: strikes end the run) never sees anything a hand wouldn't.
              Cash is 4 per 10 studs of validated distance plus CashPerKill per zombie.
     HUNT   : steers toward zombies AHEAD of you inside a forward cone, never back for one --
              every stud you drive is also cash, so a zombie behind you is a zombie missed.
              Priority picks which one: densest pack (default), furthest, nearest, richest.
              Walls and other cars are probed ahead and steered around; a car that stops
              moving reverses out; a run whose fuel is gone ends and relaunches by itself.
     NITRO  : holds the game's own Nitro button (its InputBegan handler) while the tank is
              full enough, and lets go before it runs dry. Only if your car has a Turbo part.
     ROLL   : presses Roll at your plot's stations until an item worth stopping for lands.
              Rolling is FREE (the price is on the Buy prompt, not the lever), so auto-roll on
              its own never spends a coin -- it stops at the first item >= "Stop at" and waits.
     BUY    : buys the displayed item when its rarity is ticked, or when it's a part your next
              blueprint is missing, and only when CashValue covers PartCatalog.Cost. Never
              short: an unaffordable Buy is the server's cue to offer the Robux InstantBuy.
     BUILD  : spawns the best blueprint you own every part for, if it's worth more than the
              car you have (sum of part costs). Off by default -- it replaces your build.
     SKILLS : buys the cheapest affordable skill-tree node in the branches you tick.
     REWARDS: weekly quests, offline earnings, the group chest, every live code.
     BOSS   : joins the battle when the alert opens; in battle, drives at the boss and
              detours for fuel cans when the tank runs low.

     Everything talks to the game through its own Packets module (one RemoteEvent, binary
     packets); the roll and buy stations are server-side ProximityPrompts.

     RightControl rolls it up to a bare Zegion pill, RightAlt hides it outright.
     Stop: getgenv().killZombieStop() ]]

-- config ---------------------------------------------------------------------
-- Steering. The planner picks an aim point at PLAN_BEAT; the steer runs every frame.
local PLAN_BEAT = 0.1
local LOOKAHEAD = 120 -- studs ahead along the run axis for the no-target aim point
-- StageConfig.CorridorHalfWidth is 400 around RouteOrigin; stay inside it with margin, a
-- car hugging the edge of the streamed corridor drives into terrain that isn't there yet.
local CORRIDOR = 320
-- steer = sin(heading error) * gain, clamped. Raise if it drifts wide of targets, lower if
-- it weaves -- the game's own turn rate already scales with speed.
local STEER_GAIN = 2.2

-- Hunting window. A zombie counts only if it's AHEAD_MIN..AHEAD_MAX studs ahead and no more
-- than CONE studs sideways per stud ahead (0.9 is about 42 degrees): sharp turns cost more
-- distance-cash than a 5-25 cash kill pays early on.
local AHEAD_MIN = 12
local AHEAD_MAX = 260
local CONE = 0.9
local CLUSTER = 25 -- radius a "densest" target counts neighbours in

-- Obstacles. Probe length grows with speed; a blocked probe swings the aim for AVOID_HOLD.
local PROBE_BASE = 18
local PROBE_PER_SPEED = 0.6
local AVOID_HOLD = 0.6

-- Unstick: slower than STUCK_SPEED for STUCK_TIME while the game is actually pushing us
-- (DriveForce non-zero) -> reverse for REVERSE_TIME with the wheel the other way.
local STUCK_SPEED = 3
local STUCK_TIME = 1.5
local REVERSE_TIME = 1.2

-- End of run: out of fuel and slower than END_SPEED for END_HOLD, or no validated distance
-- gained for GIVE_UP seconds whatever the fuel says (a wedged car shouldn't farm nothing).
local END_SPEED = 2
local END_HOLD = 2
local GIVE_UP = 25

local LAUNCH_TIMEOUT = 10 -- seconds from SpawnCar to sitting in the driver seat
local RETURN_TIMEOUT = 8
local LAUNCH_STRIKES = 3 -- refused launches in a row before the farm stops and says why
local SHOP_WINDOW = 20 -- most seconds the farm waits between runs for auto-roll to finish

-- Roll/buy stations. Both prompts have MaxActivationDistance 5, so we stand on the part.
local SETTLE = 0.25 -- after the hop, for the position to replicate before the press
local ROLL_CONFIRM = 1.5 -- waiting for our RollSpin after a press
-- Gap between rolls on one station. It starts at the spin animation's length (what a hand
-- does: roll again once it lands) and creeps down 10% per accepted roll -- the client
-- cancels a running spin when a new one arrives, so the server may well allow it -- and
-- backs off 1.5x on a press the server ignored. This is its floor.
local ROLL_GAP_MIN = 0.3
local BUY_CONFIRM = 3

-- Car upgrade. The Packets server drops a client past ~10 batches a second, so edits are
-- paced; each waits for the build mirror to show it before the next goes.
local EDIT_GAP = 0.15
local EDIT_CONFIRM = 3
-- Heavier blocks/weapons are allowed to cost this much of the estimated run distance
-- before the heaviest of them are given back. 1 = armour never costs distance.
local UPGRADE_FLOOR = 0.97

local NITRO_ON = 0.6 -- press when the tank is at least this full
local NITRO_OFF = 0.05 -- let go here; at 0 the game locks nitro until you release anyway

local FUEL_LOW = 0.4 -- in battle, detour for a fuel can below this fraction of the tank
local SKILL_POLL = 3
local QUEST_POLL = 60 -- the server pushes QuestsChanged on progress; this is only a resync
local BOSS_POLL = 1

local AFK_BEAT = 60
local REJOIN_DELAY = 3
local WATCHDOG = 30

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local player = Players.LocalPlayer

if getgenv and getgenv().killZombieStop then
	getgenv().killZombieStop() -- re-running must not stack a second panel or loop
end

local running = true

local function log(msg)
	print("[btkz] " .. msg)
end

local pending -- last thing a loop thread wanted on the status row; drained on Heartbeat
local function say(msg)
	pending = msg
end

local mark, markAt = "idle", os.clock()
local function step(what)
	mark, markAt = what, os.clock()
end

-- world ----------------------------------------------------------------------
-- Every packet the game uses is one require away, and the module cache is shared, so these
-- are the same objects its controllers hold: ids line up by construction.
local okP, Packets = pcall(function()
	return require(ReplicatedStorage:WaitForChild("Packages", 10):WaitForChild("Packets", 10))
end)
if not okP or type(Packets) ~= "table" or not Packets.SpawnCar then
	warn("[btkz] Packages.Packets didn't load -- wrong game, or the client hasn't booted yet")
	return
end

local Data = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Data")
local function need(name)
	local ok, m = pcall(require, Data:WaitForChild(name, 10))
	if not ok then
		warn("[btkz] couldn't require " .. name .. ": " .. tostring(m))
	end
	return ok and m or nil
end
local PartCatalog = need("PartCatalog")
local ZombieConfig = need("ZombieConfig")
local RollConfig = need("RollConfig")
local SkillConfig = need("SkillConfig")
local QuestConfig = need("QuestConfig")
local CodesConfig = need("CodesConfig")
local BlueprintConfig = need("BlueprintConfig")
local GamepassConfig = need("GamepassConfig")
if not (PartCatalog and ZombieConfig and RollConfig) then
	return
end

-- Controllers are only nice-to-have: BuildController for the inventory (blueprints),
-- UIController to close a confirm dialog we answered ourselves.
local function controller(name)
	local ok, m = pcall(function()
		return require(ReplicatedStorage.Controllers[name])
	end)
	return ok and type(m) == "table" and m or nil
end
local BuildController = controller("BuildController")
local UIController = controller("UIController")

local RARITIES = PartCatalog.Rarities -- Common .. Secret, the order every filter ranks by
local RANK = {}
for i, r in ipairs(RARITIES) do
	RANK[r] = i
end

local conns = {} -- packet + instance connections; all dropped in stopAll
local function on(name, fn)
	local p = Packets[name]
	if not (p and p.OnClientEvent) then
		warn("[btkz] no packet " .. name .. " -- the game renamed it")
		return
	end
	table.insert(
		conns,
		p.OnClientEvent:Connect(function(...)
			local ok, err = pcall(fn, ...)
			if not ok then
				warn("[btkz] " .. name .. " handler: " .. tostring(err))
			end
		end)
	)
end

local function fire(name, ...)
	local p = Packets[name]
	if not p then
		warn("[btkz] no packet " .. name)
		return false
	end
	return pcall(p.Fire, p, ...)
end

-- Response packets yield until the server answers and have no timeout we can trust; a
-- parked thread looks exactly like a dead one, so give up on a clock instead.
local function callTimed(fn, timeout)
	local done, res = false, nil
	task.spawn(function()
		local ok, r = pcall(fn)
		res = ok and r or nil
		done = true
	end)
	local t0 = os.clock()
	while not done and os.clock() - t0 < timeout do
		task.wait()
	end
	return done, res
end

local function cash()
	local v = player:FindFirstChild("CashValue")
	return v and v.Value or 0
end

local function humanoid()
	local c = player.Character
	return c and c:FindFirstChildOfClass("Humanoid")
end

local function rootPart()
	local c = player.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

local function flat(v)
	local f = Vector3.new(v.X, 0, v.Z)
	if f.Magnitude < 1e-3 then
		return nil
	end
	return f.Unit
end

local function myCar()
	local cars = workspace:FindFirstChild("Cars")
	if not cars then
		return nil
	end
	for _, m in ipairs(cars:GetChildren()) do
		if m:IsA("Model") and m:GetAttribute("DriverUserId") == player.UserId then
			return m
		end
	end
	return nil
end

local function seatedIn(car, hum)
	local seat = hum and hum.SeatPart
	return seat ~= nil and seat.Name == "DriverSeat" and seat:IsDescendantOf(car)
end

local plotCache
local function myPlot()
	if plotCache and plotCache.Parent and plotCache:GetAttribute("OwnerUserId") == player.UserId then
		return plotCache
	end
	plotCache = nil
	local game_ = workspace:FindFirstChild("Game")
	local plots = game_ and game_:FindFirstChild("Lobby") and game_.Lobby:FindFirstChild("Plots")
	for _, p in ipairs(plots and plots:GetChildren() or {}) do
		if p:GetAttribute("OwnerUserId") == player.UserId then
			plotCache = p
			return p
		end
	end
	return nil
end

-- zombies --------------------------------------------------------------------
-- A mirror of the server's zombie list, decoded from the same buffers ZombieController
-- reads (its table is a local). Snapshot/Moves/Spawned/Died, one clock with the game's.
local zombies = {} -- id -> { pos, cash }
local stats = { runs = 0, kills = 0, killCash = 0, runCash = 0, best = 0, bought = 0, rolls = 0 }

local function addZombie(id, variant, pos)
	local name = ZombieConfig.VariantOrder[variant]
	local def = name and ZombieConfig.Variants[name]
	zombies[id] = { pos = pos, cash = def and def.CashPerKill or 0 }
end

on("ZombieSnapshot", function(buf)
	table.clear(zombies)
	local o = 2
	for _ = 1, buffer.readu16(buf, 0) do
		local pos = Vector3.new(buffer.readf32(buf, o + 3), buffer.readf32(buf, o + 7), buffer.readf32(buf, o + 11))
		addZombie(buffer.readu16(buf, o), buffer.readu8(buf, o + 2), pos)
		o += 25 -- u16 id, u8 variant, 3xf32 pos, u8 yaw, u8 hp, f64 appear
	end
end)
on("ZombieMoves", function(buf)
	local o = 2
	for _ = 1, buffer.readu16(buf, 0) do
		local z = zombies[buffer.readu16(buf, o)]
		if z then
			z.pos = Vector3.new(buffer.readf32(buf, o + 2), buffer.readf32(buf, o + 6), buffer.readf32(buf, o + 10))
		end
		o += 15 -- u16 id, 3xf32 pos, u8 yaw
	end
end)
on("ZombieSpawned", function(id, variant, pos)
	addZombie(id, variant, pos)
end)
on("ZombieDied", function(id, killer, reward)
	zombies[id] = nil
	if killer == player.UserId and reward > 0 then
		stats.kills += 1
		stats.killCash += reward
	end
end)
-- We connected after the game's own ZombieSync, so ask again: the server re-sends the
-- snapshot to both listeners, and the game's controller just rebuilds what it had.
fire("ZombieSync")

-- Boss battle mirror: the boss position and the fuel cans that only spawn in battle.
local bosses, fuels = {}, {}
local function vecArg(...)
	for i = 1, select("#", ...) do
		local v = select(i, ...)
		if typeof(v) == "Vector3" then
			return v
		end
	end
	return nil
end
on("BossSpawned", function(id, ...)
	bosses[id] = vecArg(...)
end)
on("BossState", function(id, ...)
	bosses[id] = vecArg(...) or bosses[id]
end)
on("BossRemoved", function(id)
	bosses[id] = nil
end)
on("FuelSpawned", function(id, pos)
	fuels[id] = pos
end)
on("FuelCollected", function(id)
	fuels[id] = nil
end)
on("FuelRemoved", function(id)
	fuels[id] = nil
end)

-- drive ----------------------------------------------------------------------
-- Pure steering: throttle and wheel for a flat look/right basis and a flat unit direction
-- to the aim. Anything behind is a full-lock U-turn forward -- reverse top speed is 0.4x.
local function steerTo(look, right, to)
	local fwd, side = look:Dot(to), right:Dot(to)
	if fwd < 0 then
		return 1, side >= 0 and 1 or -1
	end
	return 1, math.clamp(side * STEER_GAIN, -1, 1)
end
do
	local L, R = Vector3.new(1, 0, 0), Vector3.new(0, 0, 1)
	local t, s = steerTo(L, R, L)
	assert(t == 1 and s == 0, "straight ahead steers straight")
	t, s = steerTo(L, R, Vector3.new(1, 0, 1).Unit)
	assert(t == 1 and s > 0, "target to the right steers right")
	t, s = steerTo(L, R, Vector3.new(-1, 0, -0.1).Unit)
	assert(t == 1 and s == -1, "target behind-left is a full left U-turn")
end

local farm = { on = false, gen = 0, strikes = 0, blueprint = false, upgrade = false, fillSlots = true }
local drive = {
	manual = false, -- steer whenever you're in your car, without the launch loop
	hunt = true,
	priority = "Densest ahead",
	nitro = false,
	aim = nil,
	target = nil,
	reverseUntil = 0,
	reverseSteer = 1,
	avoidUntil = 0,
	avoidDir = nil,
	stuckFor = 0,
	lastS = 0,
	nitroHeld = false,
	gen = 0,
}

local function driving()
	return drive.manual or farm.on
end

-- The Move lands in MoveDirection, which CarController's PhysicsStep reads on PreSimulation.
-- Bound one priority after the ControlModule so its per-frame zero doesn't win the frame.
local STEER_BIND = "ZegionKillZombieSteer"
local function steerFrame()
	if not driving() then
		return
	end
	local car, hum = myCar(), humanoid()
	local chassis = car and car.PrimaryPart
	if not (chassis and seatedIn(car, hum) and drive.aim) then
		return
	end
	local cf = chassis.CFrame
	local look, right = flat(cf.LookVector), flat(cf.RightVector)
	if not (look and right) then
		return
	end
	local t, s
	if os.clock() < drive.reverseUntil then
		t, s = -1, drive.reverseSteer
	else
		local to = flat(drive.aim - chassis.Position)
		if not to then
			return
		end
		t, s = steerTo(look, right, to)
	end
	drive.lastS = s
	hum:Move(look * t + right * s, false)
end
RunService:BindToRenderStep(STEER_BIND, Enum.RenderPriority.Input.Value + 1, steerFrame)

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true
local filterAt = 0
local function refreshFilter(car)
	if os.clock() - filterAt < 1 then
		return
	end
	filterAt = os.clock()
	local list = { car } -- other cars stay in: they're obstacles too
	local zf = workspace:FindFirstChild("ClientZombies")
	if zf then
		table.insert(list, zf) -- we want to hit these
	end
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character then
			table.insert(list, p.Character)
		end
	end
	for _, v in ipairs(CollectionService:GetTagged("CarRayIgnore")) do
		table.insert(list, v) -- the game's own "not solid for cars" set
	end
	rayParams.FilterDescendantsInstances = list
end

local function wall(from, dir, len)
	local hit = workspace:Raycast(from, dir * len, rayParams)
	return hit ~= nil and hit.Normal.Y < 0.5
end

local function rotY(v, deg)
	return (CFrame.Angles(0, math.rad(deg), 0) * CFrame.new(v)).Position
end

-- Route frame: RouteOrigin + RunAxis. Lateral offset is what the corridor clamp bounds.
local function routeFrame(car)
	local axis = car:GetAttribute("RunAxis")
	axis = typeof(axis) == "Vector3" and flat(axis) or Vector3.new(1, 0, 0)
	local stages = workspace:FindFirstChild("Game") and workspace.Game:FindFirstChild("Stages")
	local origin = stages and stages:GetAttribute("RouteOrigin")
	if typeof(origin) ~= "Vector3" then
		origin = car:GetAttribute("RunOrigin")
	end
	if typeof(origin) ~= "Vector3" then
		origin = car:GetPivot().Position
	end
	return axis, Vector3.new(-axis.Z, 0, axis.X), origin
end

local function inWindow(z, pos, axis, lat, origin)
	local d = z.pos - pos
	local ahead = d:Dot(axis)
	return ahead >= AHEAD_MIN
		and ahead <= AHEAD_MAX
		and math.abs(d:Dot(lat)) <= ahead * CONE + 6
		and math.abs((z.pos - origin):Dot(lat)) <= CORRIDOR
end

local function pickTarget(pos, axis, lat, origin)
	local cands = {}
	for id, z in pairs(zombies) do
		if inWindow(z, pos, axis, lat, origin) then
			table.insert(cands, id)
		end
	end
	local best, bestScore
	for _, id in ipairs(cands) do
		local z = zombies[id]
		local dist = (z.pos - pos).Magnitude
		local score
		if drive.priority == "Furthest ahead" then
			score = (z.pos - pos):Dot(axis)
		elseif drive.priority == "Nearest ahead" then
			score = -dist
		elseif drive.priority == "Richest ahead" then
			score = z.cash / (1 + dist / 100)
		else
			-- ponytail: O(n^2) over the window only (tens of zombies), fine at 10Hz
			score = -dist / 1000
			for _, other in ipairs(cands) do
				if (zombies[other].pos - z.pos).Magnitude <= CLUSTER then
					score += 1
				end
			end
		end
		if not bestScore or score > bestScore then
			best, bestScore = id, score
		end
	end
	return best
end

local function nearest(set, pos)
	local best, bestD
	for _, p in pairs(set) do
		local d = (p - pos).Magnitude
		if not bestD or d < bestD then
			best, bestD = p, d
		end
	end
	return best
end

local function battleAim(car, pos)
	local tank = (car:GetAttribute("Fuel") or 0) / math.max(car:GetAttribute("FuelTime") or 1, 1e-3)
	if tank < FUEL_LOW then
		local can = nearest(fuels, pos)
		if can then
			return can
		end
	end
	local boss = nearest(bosses, pos)
	if boss then
		return boss
	end
	local zs = {}
	for _, z in pairs(zombies) do
		table.insert(zs, z.pos) -- minions
	end
	return nearest(zs, pos)
end

-- The game pushes nitro from the HUD button's InputBegan; calling its handler with a fake
-- MouseButton1 is exactly a held click, and InputEnded is the release.
local function pushNitro(down)
	if not getconnections then
		return false
	end
	local ok, btn = pcall(function()
		return player.PlayerGui.MainGui.HUD.Vehicle.Nitro
	end)
	if not ok or not btn then
		return false
	end
	local input = {
		UserInputType = Enum.UserInputType.MouseButton1,
		UserInputState = down and Enum.UserInputState.Begin or Enum.UserInputState.End,
	}
	for _, c in ipairs(getconnections(down and btn.InputBegan or btn.InputEnded)) do
		pcall(function()
			if c.Function then
				c.Function(input)
			end
		end)
	end
	drive.nitroHeld = down
	return true
end

local function updateNitro(car)
	local fuel = car:GetAttribute("NitroFuel") or 0
	local usable = drive.nitro and (car:GetAttribute("TurboMult") or 1) > 1
	if drive.nitroHeld and (not usable or fuel <= NITRO_OFF) then
		pushNitro(false)
	elseif not drive.nitroHeld and usable and fuel >= NITRO_ON then
		pushNitro(true)
	end
end

-- One planner tick: aim point, obstacle swing, unstick, nitro.
local function plan(dt)
	local car, hum = myCar(), humanoid()
	local chassis = car and car.PrimaryPart
	if not (chassis and seatedIn(car, hum)) then
		drive.aim, drive.target = nil, nil
		if drive.nitroHeld then
			pushNitro(false)
		end
		return
	end
	refreshFilter(car)
	local pos = chassis.Position
	local vel = chassis.AssemblyLinearVelocity
	local speed = Vector3.new(vel.X, 0, vel.Z).Magnitude
	local axis, lat, origin = routeFrame(car)
	local aim

	if player:GetAttribute("InBattle") then
		aim = battleAim(car, pos)
		drive.target = nil
	end
	if not aim then
		local along, off = (pos - origin):Dot(axis), (pos - origin):Dot(lat)
		aim = origin + axis * (along + LOOKAHEAD) + lat * math.clamp(off, -CORRIDOR, CORRIDOR)
		if drive.hunt and not player:GetAttribute("InBattle") then
			local z = drive.target and zombies[drive.target]
			if not (z and inWindow(z, pos, axis, lat, origin)) then
				drive.target = pickTarget(pos, axis, lat, origin)
				z = drive.target and zombies[drive.target]
			end
			if z then
				aim = z.pos
			end
		end
	end

	-- Obstacles: probe toward the aim; on a wall, take the smallest swing that's clear.
	local now = os.clock()
	if now < drive.avoidUntil and drive.avoidDir then
		aim = pos + drive.avoidDir * 40
	else
		local to = flat(aim - pos)
		local len = PROBE_BASE + speed * PROBE_PER_SPEED
		if to and wall(pos, to, len) then
			local found
			for _, deg in ipairs({ 25, -25, 50, -50, 80, -80 }) do
				local d = rotY(to, deg)
				if not wall(pos, d, len) then
					found = d
					break
				end
			end
			if found then
				drive.avoidDir, drive.avoidUntil = found, now + AVOID_HOLD
				aim = pos + found * 40
			else
				drive.reverseUntil, drive.reverseSteer = now + REVERSE_TIME, -(drive.lastS >= 0 and 1 or -1)
			end
		end
	end

	-- Unstick. DriveForce is zeroed by the game whenever it's holding us (countdown, stage
	-- streaming, empty tank), so "slow while it pushes" is the only honest stuck signal.
	-- An empty tank brakes through the same force, so it has to be fuelled as well.
	local okF, push = pcall(function()
		return chassis.DriveForce.Force.Magnitude
	end)
	local pushing = okF and push > 1 and (car:GetAttribute("Fuel") or 0) > 0
	if pushing and speed < STUCK_SPEED and now > drive.reverseUntil then
		drive.stuckFor += dt
		if drive.stuckFor >= STUCK_TIME then
			drive.stuckFor = 0
			drive.reverseUntil, drive.reverseSteer = now + REVERSE_TIME, -(drive.lastS >= 0 and 1 or -1)
		end
	else
		drive.stuckFor = 0
	end

	updateNitro(car)
	drive.aim = aim
end

local function startPlanner()
	drive.gen += 1
	local mine = drive.gen
	task.spawn(function()
		local last = os.clock()
		while running and drive.gen == mine do
			task.wait(PLAN_BEAT)
			local now = os.clock()
			if driving() then
				local ok, err = pcall(plan, now - last)
				if not ok then
					warn("[btkz] plan: " .. tostring(err))
				end
			elseif drive.aim then
				drive.aim = nil
				if drive.nitroHeld then
					pushNitro(false)
				end
			end
			last = now
		end
	end)
end
startPlanner()

-- farm -----------------------------------------------------------------------
-- The character is shared: a run seats it in the car, the shop stands it on a prompt.
-- claim() serialises the two; manual buttons refuse instead of queueing behind a run.
local busy = false
local function claim(fn, ...)
	while busy do
		task.wait()
	end
	busy = true
	local ok, err = pcall(fn, ...)
	busy = false
	if not ok then
		warn("[btkz] " .. tostring(err))
	end
	return ok
end

local shop -- forward: the farm opens a shop window between runs

local function waitFor(cond, timeout)
	local t0 = os.clock()
	while not cond() do
		if os.clock() - t0 > timeout then
			return false
		end
		task.wait(0.1)
	end
	return true
end

local function launch()
	step("launch")
	fire("SpawnCar")
	return waitFor(function()
		local car = myCar()
		return car ~= nil and seatedIn(car, humanoid())
	end, LAUNCH_TIMEOUT)
end

-- Drive until the run is over by the game's own numbers; returns its validated totals.
local function runOnce(alive)
	local car = myCar()
	local lastDist, lastGain, slowFor = 0, os.clock(), 0
	local dist, earned = 0, 0
	while alive() do
		car = myCar()
		if not car then
			break
		end
		dist = car:GetAttribute("ValidatedDistance") or dist
		earned = car:GetAttribute("ValidatedCash") or earned
		if dist > lastDist + 1 then
			lastDist, lastGain = dist, os.clock()
		end
		if player:GetAttribute("InBattle") then
			lastGain = os.clock() -- the battle ends itself; distance doesn't move in an arena
		else
			local chassis = car.PrimaryPart
			local v = chassis and chassis.AssemblyLinearVelocity or Vector3.zero
			local speed = Vector3.new(v.X, 0, v.Z).Magnitude
			slowFor = ((car:GetAttribute("Fuel") or 0) <= 0 and speed < END_SPEED) and slowFor + 0.25 or 0
			if slowFor >= END_HOLD or (car:GetAttribute("CarHealth") or 100) <= 0 then
				break
			end
			if os.clock() - lastGain > GIVE_UP then
				log(("no distance for %ds -- ending the run"):format(GIVE_UP))
				break
			end
		end
		step(("run %d -- %d studs"):format(stats.runs + 1, dist))
		task.wait(0.25)
	end
	return dist, earned
end

local function returnCar()
	step("return")
	if player:GetAttribute("InBattle") then
		return false -- ToggleLaunch refuses in battle too; the battle ends itself
	end
	fire("DespawnCar")
	return waitFor(function()
		return myCar() == nil
	end, RETURN_TIMEOUT)
end

local bestBlueprint, upgradeCar, garage -- forward: build and car sections

local function setFarm(state)
	farm.on = state
	farm.gen += 1
	local mine = farm.gen
	if not state then
		pcall(function()
			local hum = humanoid()
			if hum then
				hum:Move(Vector3.zero, false)
			end
		end)
		return
	end
	farm.strikes = 0
	local function alive()
		return running and farm.on and farm.gen == mine
	end
	task.spawn(function()
		while alive() do
			if not myCar() then
				-- Between runs: let the shop spend what the last run earned, then launch.
				if shop and (shop.roll or shop.buy) then
					step("shop window")
					shop.window += 1
					local w = shop.window
					shop.windowOpen = true
					waitFor(function()
						return not alive() or shop.windowDone >= w or not (shop.roll or shop.buy)
					end, SHOP_WINDOW)
					shop.windowOpen = false
					while busy and alive() do
						task.wait() -- let a roll already in flight land before we launch
					end
				end
				if farm.blueprint and bestBlueprint and bestBlueprint(true) then
					task.wait(1.5) -- let the new build replicate before anything reads it
				end
				if farm.upgrade and upgradeCar then
					claim(upgradeCar, true)
				end
				if not alive() then
					break
				end
				local ok = false
				claim(function()
					ok = launch()
				end)
				if not ok then
					farm.strikes += 1
					if farm.strikes >= LAUNCH_STRIKES then
						say("launch refused " .. LAUNCH_STRIKES .. "x -- does the car have a seat, wheels and an engine?")
						farm.on = false
						break
					end
					say(("launch didn't take (%d/%d), retrying"):format(farm.strikes, LAUNCH_STRIKES))
					task.wait(2)
					continue
				end
				farm.strikes = 0
				local p, c = garage and garage.predicted, myCar()
				if p and c then
					garage.predicted = nil -- the stat model's report card, once per upgrade
					log(("car predicted top %.1f / %.1fs fuel -- server says %.1f / %.1fs"):format(
						p.TopSpeed, p.FuelTime, c:GetAttribute("TopSpeed") or -1, c:GetAttribute("FuelTime") or -1))
				end
			end
			say("driving")
			local dist, earned = runOnce(alive)
			if not alive() then
				break
			end
			stats.runs += 1
			stats.best = math.max(stats.best, dist)
			stats.runCash += earned
			say(("run %d: %d studs, $%d"):format(stats.runs, dist, earned))
			claim(returnCar)
			task.wait(0.5)
		end
	end)
end

-- shop -----------------------------------------------------------------------
shop = {
	roll = false,
	buy = false,
	stopAt = "Legendary",
	buySet = { Rare = true, Epic = true, Legendary = true, Mythical = true, Secret = true },
	forBlueprint = true, -- also buy parts the next blueprint is missing, whatever the rarity
	stations = { RollBlocks = true, RollWeapons = true },
	shown = {}, -- station -> part on display (our plot only)
	spun = {}, -- station -> os.clock() of our last RollSpin
	bought = {}, -- station -> os.clock() of our last RollPurchased
	-- The farm hands the character over explicitly: it bumps `window`, and the shop answers
	-- with `windowDone = window` after a pass that STARTED inside the window found nothing
	-- to do. A plain idle flag can't do this -- it reads "idle" all run long (no lobby, no
	-- work) and the farm relaunched on that stale flag before the shop ever got a turn.
	window = 0,
	windowOpen = false,
	windowDone = 0,
	gen = 0,
	method = {}, -- "roll"/"buy" -> winning press method index; the two prompts differ
	lastRoll = {}, -- station -> os.clock() of our last accepted roll
	revealAt = {}, -- station -> when the spin animation lands (the buy prompt may wait for it)
	gap = nil, -- learned roll gap, seeded from the spin duration on first use
	held = {}, -- station -> part we already said we're holding, so it's said once
}
local STATIONS = { "RollBlocks", "RollWeapons" }

local function mine(plotName)
	local p = myPlot()
	return p ~= nil and p.Name == plotName
end

local function spinDuration()
	local speed = 1
	pcall(function()
		speed = GamepassConfig.RollSpeed(player)
	end)
	return RollConfig.SpinDuration / math.max(tonumber(speed) or 1, 0.1)
end

-- The roll's RESULT rides in RollSpin: the client flashes through the list and lands on
-- its LAST entry (RollController's spin thread). There is no RollDisplay after a roll --
-- that one only re-syncs a pedestal -- so this is the only moment we learn what landed.
on("RollSpin", function(plotName, station, list, uid)
	if mine(plotName) then
		shop.shown[station] = type(list) == "table" and list[#list] or nil
		shop.revealAt[station] = os.clock() + spinDuration()
		if uid == player.UserId then
			shop.spun[station] = os.clock()
		end
	end
end)
on("RollDisplay", function(plotName, station, part)
	if mine(plotName) then
		shop.shown[station] = part
	end
end)
on("RollClear", function(plotName, station)
	if mine(plotName) then
		shop.shown[station] = nil
	end
end)
on("RollPurchased", function(plotName, station, uid)
	if mine(plotName) then
		shop.shown[station] = nil
		if uid == player.UserId then
			shop.bought[station] = os.clock()
		end
	end
end)

-- Blueprint bookkeeping, shared by buy ("is this part one the next blueprint needs?") and
-- build ("which blueprint can I spawn now?"). Owned = inventory + parts on the car, which
-- is exactly what the game's own Blueprints menu counts.
local function owned()
	if not (BuildController and BlueprintConfig) then
		return nil
	end
	local ok, res = pcall(function()
		return BlueprintConfig.Owned(BuildController.GetInventory(), BuildController.GetMirror())
	end)
	return ok and res or nil
end

local function neededNext(part)
	local have = owned()
	if not have then
		return false
	end
	for _, name in ipairs(BlueprintConfig.Order) do
		local missing = BlueprintConfig.Missing(BlueprintConfig.Required(name), have)
		if not BlueprintConfig.IsEmpty(missing) then
			return missing[part] ~= nil -- the cheapest blueprint you can't build yet
		end
	end
	return false
end

-- "buy", "keep" (stop rolling this station and leave it on display), or "skip".
local function decide(part)
	local def = PartCatalog.Parts[part]
	if not def then
		return "keep" -- never roll over something we can't read
	end
	if shop.buy and (shop.buySet[def.Rarity] or (shop.forBlueprint and neededNext(part))) then
		return "buy"
	end
	if (RANK[def.Rarity] or 0) >= (RANK[shop.stopAt] or math.huge) then
		return "keep"
	end
	return "skip"
end

-- The Legendary+ "are you sure you want to skip" dialog: answer it from the same rule.
on("RollConfirmation", function(plotName, station, part, token)
	if not (shop.roll and mine(plotName) and shop.stations[station]) then
		return -- not ours to answer: leave the game's dialog for the player
	end
	local skip = decide(part) == "skip"
	fire("ConfirmRollSkip", token, skip)
	if UIController and UIController.CloseGui then
		task.defer(pcall, UIController.CloseGui, "Confirmation")
	end
end)

local function hop(part)
	local hrp = rootPart()
	local hum = humanoid()
	if not (hrp and part) then
		return false
	end
	if hum and hum.SeatPart then
		return false -- seated means a car; the shop only runs in the lobby
	end
	local target = part.Position + Vector3.new(0, 1.5, 0)
	if (hrp.Position - target).Magnitude < 3 then
		return true -- already here: re-rolling one lever shouldn't pay a settle every time
	end
	hrp.CFrame = CFrame.new(target)
	hrp.AssemblyLinearVelocity = Vector3.zero
	task.wait(SETTLE)
	return true
end

local function openGates(prompt)
	pcall(function()
		prompt.RequiresLineOfSight = false
		prompt.MaxActivationDistance = 30 -- big and finite: math.huge throws
	end)
end

-- Three ways to press, tried in order until one lands; the winner is used alone after.
local METHODS = {
	function(prompt)
		fireproximityprompt(prompt, prompt.HoldDuration)
	end,
	function(prompt)
		prompt:InputHoldBegin()
		task.wait(prompt.HoldDuration + 0.1)
		prompt:InputHoldEnd()
	end,
	function(prompt)
		local vim = game:GetService("VirtualInputManager")
		vim:SendKeyEvent(true, prompt.KeyboardKeyCode, false, game)
		task.wait(prompt.HoldDuration + 0.1)
		vim:SendKeyEvent(false, prompt.KeyboardKeyCode, false, game)
	end,
}

-- Once a method has won for this kind of prompt it's the only one pressed: falling
-- through to the others on a refusal would turn one cooldown miss into three presses.
local function press(kind, prompt, landed, timeout)
	openGates(prompt)
	local order = {}
	if shop.method[kind] then
		order = { shop.method[kind] }
	else
		for i = 1, #METHODS do
			if i ~= 1 or fireproximityprompt then
				table.insert(order, i)
			end
		end
	end
	for _, i in ipairs(order) do
		pcall(METHODS[i], prompt)
		if waitFor(landed, timeout) then
			shop.method[kind] = i
			return true
		end
	end
	return false
end

local function stationFolder(station)
	local plot = myPlot()
	local rolls = plot and plot:FindFirstChild("Rolls")
	return rolls and rolls:FindFirstChild(station)
end

local function rollStation(station)
	local f = stationFolder(station)
	local lever = f and f:FindFirstChild("Roll")
	local prompt = lever and lever:FindFirstChildWhichIsA("ProximityPrompt", true)
	if not prompt then
		return false
	end
	step("roll " .. station)
	if not hop(lever) then
		return false
	end
	local since = os.clock()
	local ok = press("roll", prompt, function()
		return (shop.spun[station] or 0) >= since
	end, ROLL_CONFIRM)
	shop.lastRoll[station] = os.clock()
	if not ok then
		shop.gap = math.min(spinDuration() * 1.5, shop.gap * 1.5 + 0.2)
		return false
	end
	shop.gap = math.max(ROLL_GAP_MIN, shop.gap * 0.9)
	stats.rolls += 1
	return true -- the result is already in shop.shown; no waiting for the animation
end

local function buyStation(station, part)
	local def = PartCatalog.Parts[part]
	-- Short on cash is where the server offers the Robux InstantBuy instead. Never press it.
	if not def or cash() < def.Cost then
		return false
	end
	local f = stationFolder(station)
	local place = f and f:FindFirstChild("ItemPlace")
	local prompt = place and place:FindFirstChild("BuyPrompt", true)
	if not prompt then
		return false
	end
	step("buy " .. part)
	if not hop(place) then
		return false
	end
	-- The server may only switch the prompt on once the spin has landed.
	waitFor(function()
		return prompt.Enabled or shop.shown[station] ~= part
	end, math.max((shop.revealAt[station] or 0) - os.clock(), 0) + 1.5)
	if not prompt.Enabled or shop.shown[station] ~= part then
		return false
	end
	local since, before = os.clock(), cash()
	local ok = press("buy", prompt, function()
		return (shop.bought[station] or 0) >= since or shop.shown[station] ~= part or cash() <= before - def.Cost * 0.5
	end, BUY_CONFIRM)
	if ok then
		stats.bought += 1
		say(("bought %s (%s) for $%d"):format(def.Name, def.Rarity, def.Cost))
	end
	return ok
end

-- One pass over the stations; returns whether it did anything (idle feeds the farm).
-- Returns did, ready. Not ready (car out, still seated, plot not streamed) never closes a
-- farm window: that's the case the old idle flag mistook for "nothing to do".
local function shopPass()
	local plot, hrp, hum = myPlot(), rootPart(), humanoid()
	if myCar() or not plot or not hrp or (hum and hum.SeatPart) then
		return false, false
	end
	if farm.on and not shop.windowOpen then
		return false, false -- mid-launch: the farm owns the character
	end
	-- A return can leave you down the track, where the plot's prompts aren't streamed in.
	local spawn = plot:FindFirstChild("PlayerSpawn")
	if spawn and (hrp.Position - spawn.Position).Magnitude > 150 then
		pcall(function()
			player:RequestStreamAroundAsync(spawn.Position, 5)
		end)
		hrp.CFrame = CFrame.new(spawn.Position + Vector3.new(0, 4, 0))
		task.wait(SETTLE)
		return false, false -- look again next beat, once the stations have streamed
	end
	local did = false
	for _, station in ipairs(STATIONS) do
		if not (shop.stations[station] and (shop.roll or shop.buy)) then
			continue
		end
		local part = shop.shown[station]
		local d = part and decide(part)
		if d == "buy" then
			local def = PartCatalog.Parts[part]
			if cash() >= def.Cost then
				claim(function()
					did = buyStation(station, part) or did
				end)
			elseif shop.held[station] ~= part then
				shop.held[station] = part
				say(("holding %s (%s) -- saving for $%d"):format(def.Name, def.Rarity, def.Cost))
			end
		elseif d == "keep" then
			if shop.held[station] ~= part then
				shop.held[station] = part
				say(("stopped on %s (%s) -- buy it or roll on"):format(PartCatalog.Parts[part] and PartCatalog.Parts[part].Name or part, PartCatalog.Parts[part] and PartCatalog.Parts[part].Rarity or "?"))
			end
		elseif shop.roll then
			shop.gap = shop.gap or spinDuration()
			if os.clock() - (shop.lastRoll[station] or 0) >= shop.gap then
				claim(function()
					did = rollStation(station) or did
				end)
			else
				did = true -- a roll is due in a moment: not "nothing to do", keep the window open
			end
		end
	end
	return did, true
end

local function startShop()
	shop.gen += 1
	local gen = shop.gen
	if not (shop.roll or shop.buy) then
		shop.windowDone = shop.window
		return
	end
	fire("RollSync") -- re-sends RollDisplay for what's already on our stations
	task.spawn(function()
		while running and shop.gen == gen and (shop.roll or shop.buy) do
			local w = shop.window
			local ok, did, ready = pcall(shopPass)
			if not ok then
				warn("[btkz] shop: " .. tostring(did))
				did, ready = false, true -- a throwing pass must not hold the farm for the full window
			end
			if ready and not did then
				shop.windowDone = math.max(shop.windowDone, w)
			end
			task.wait(did and 0.1 or 0.5)
		end
		shop.windowDone = shop.window
	end)
end

local function setRollCategories(set)
	local list = {}
	for cat in pairs(RollConfig.Categories) do
		if set[cat] then
			table.insert(list, cat)
		end
	end
	if #list == 0 then
		return false -- the server needs at least one, same as the game's own menu
	end
	table.sort(list)
	fire("SetRollCategories", table.concat(list, ","))
	return true
end

-- build ----------------------------------------------------------------------
local function buildCost(counts)
	local sum = 0
	for id, n in pairs(counts) do
		local def = PartCatalog.Parts[id]
		sum += (def and def.Cost or 0) * n
	end
	return sum
end

-- Spawn the priciest blueprint you own every part for, if it beats the car you have.
bestBlueprint = function(quiet)
	local have = owned()
	if not have then
		if not quiet then
			say("blueprints unavailable -- BuildController didn't load")
		end
		return false
	end
	local current = {}
	local okM, mirror = pcall(BuildController.GetMirror)
	for _, p in pairs(okM and mirror or {}) do -- a "x,y,z" -> {Id, R, T} map, not a list
		current[p.Id] = (current[p.Id] or 0) + 1
	end
	local now = buildCost(current)
	for i = #BlueprintConfig.Order, 1, -1 do
		local name = BlueprintConfig.Order[i]
		local req = BlueprintConfig.Required(name)
		if BlueprintConfig.IsEmpty(BlueprintConfig.Missing(req, have)) and buildCost(req) > now then
			fire("SpawnBlueprint", name)
			say(("spawned blueprint %s"):format(name))
			return true
		end
	end
	if not quiet then
		say("no ownable blueprint beats your current car")
	end
	return false
end

-- car ------------------------------------------------------------------------
-- Upgrade in place: keep the shape you built (it already drives -- a generated one could
-- pass every rule and still flip), swap each part for the best owned one that fits the
-- same slot, then fill free weapon slots. BuildUtils is the game's shared rulebook:
-- CanPlace and ComputeAggregates are exactly what its build UI checks, so every edit is
-- legal before it's sent and every "better" is the game's own stat math.
local okB, BuildUtils = pcall(function()
	return require(ReplicatedStorage.Shared.Utils.BuildUtils)
end)
if not okB or type(BuildUtils) ~= "table" then
	BuildUtils = nil
end

garage = { reject = nil, rejectAt = 0, predicted = nil }
on("PlaceRejected", function(reason)
	garage.reject, garage.rejectAt = reason, os.clock()
end)

-- Blocks only swap within a shape: a slab where a wedge was changes the car's outline.
local SHAPES = { "Block", "Slab", "Wedge", "Cylinder" }
local DRIVE = { Engine = true, Fuel = true, Wheel = true, Turbo = true }

local function slotOf(id)
	local def = PartCatalog.Parts[id]
	local c = def and def.Category
	if not c or c == "Seat" or c == "PassengerSeat" or c == "Cosmetic" then
		return nil -- one seat per car, and nothing to gain from a cosmetic
	end
	if c == "Block" then
		for _, s in ipairs(SHAPES) do
			if id:sub(-#s) == s then
				return "Block:" .. s
			end
		end
		return "Block:" .. id
	end
	if DRIVE[c] or c == "PushBar" then
		return c
	end
	return BuildUtils.IsSupportPart(def) and "Weapon" or nil
end

local function power(def)
	local s = def.Stats or {}
	return s.DPS or s.Damage or 0
end

local function worth(id) -- non-drive slots: higher is better
	local def = PartCatalog.Parts[id]
	if def.Category == "Block" then
		return def.HP - def.Mass * 0.01 -- HP first, lighter on a tie
	end
	return power(def)
end

-- Studs one tank buys: accelerate at Accel to TopSpeed, cruise until FuelTime runs out.
-- Grip scales it -- a car whose wheels can't carry its mass loses the road.
-- ponytail: the server's DragFactor/BodyLift aren't in the client math; the launch log
-- below prints predicted vs real so a wrong model shows up on the first run.
local function estDistance(agg)
	if (agg.EnginePower or 0) <= 0 or (agg.TopSpeed or 0) <= 0 or (agg.FuelTime or 0) <= 0 then
		return 0
	end
	local v, a, f = agg.TopSpeed, math.max(agg.Accel or 0, 1e-3), agg.FuelTime
	local t0 = v / a
	local d = f > t0 and v * (f - t0 / 2) or a * f * f / 2
	return d * (0.5 + 0.5 * math.clamp(agg.SupportRatio or 0, 0, 1))
end
do
	local base = { EnginePower = 10, TopSpeed = 30, Accel = 10, FuelTime = 20, SupportRatio = 1 }
	local faster, dry, short = table.clone(base), table.clone(base), table.clone(base)
	faster.TopSpeed, dry.EnginePower, short.FuelTime = 40, 0, 1
	assert(estDistance(faster) > estDistance(base), "a faster car goes further")
	assert(estDistance(dry) == 0, "no engine, no distance")
	assert(math.abs(estDistance(short) - 5) < 1e-6, "a tank shorter than the run-up is a*f^2/2")
end

-- Pure: mutates `build`/`inv` copies into the target car and returns the edits to get there.
local function planUpgrade(build, inv, dims, bonus, more, fill)
	local avail = {}
	for id, n in pairs(inv) do
		if n > 0 then
			avail[id] = n
		end
	end
	local function score()
		return estDistance(BuildUtils.ComputeAggregates(build))
	end
	local ops = {}
	local function swap(key, to)
		local from = build[key].Id
		avail[to] -= 1
		avail[from] = (avail[from] or 0) + 1
		build[key].Id = to
		local op = { kind = "swap", key = key, from = from, to = to }
		table.insert(ops, op)
		return op
	end
	local before = score()

	-- 1. Drive parts, greedy on the estimate: a handful of cells, a full stat pass each.
	local base = before
	while true do
		local best
		for key, cell in pairs(build) do
			local slot = slotOf(cell.Id)
			if slot and DRIVE[slot] then
				for id, n in pairs(avail) do
					if n > 0 and id ~= cell.Id and slotOf(id) == slot then
						local old = cell.Id
						cell.Id = id
						local s = score()
						cell.Id = old
						if s > base * 1.001 and (not best or s > best.s) then
							best = { key = key, to = id, s = s }
						end
					end
				end
			end
		end
		if not best then
			break
		end
		swap(best.key, best.to)
		base = best.s
	end

	-- 2. Armour, push bars, weapons by rank -- then give back the swaps that added the most
	-- mass until the estimate is inside UPGRADE_FLOOR of what step 1 reached.
	local ranked = {}
	for key, cell in pairs(build) do
		local slot = slotOf(cell.Id)
		if slot and not DRIVE[slot] then
			local bestId, bestW = nil, worth(cell.Id)
			for id, n in pairs(avail) do
				if n > 0 and slotOf(id) == slot and worth(id) > bestW then
					bestId, bestW = id, worth(id)
				end
			end
			if bestId then
				local massUp = PartCatalog.Parts[bestId].Mass - PartCatalog.Parts[cell.Id].Mass
				table.insert(ranked, { op = swap(key, bestId), massUp = massUp })
			end
		end
	end
	table.sort(ranked, function(a, b)
		return a.massUp > b.massUp
	end)
	for _, r in ipairs(ranked) do
		if r.massUp <= 0 or score() >= base * UPGRADE_FLOOR then
			break
		end
		local op = r.op
		build[op.key].Id = op.from
		avail[op.from] -= 1
		avail[op.to] += 1
		op.kind = "skip"
	end

	-- 3. Free weapon slots: best unused weapon on top of a block, facing the way the car's
	-- weapons already face (or its seat, if it has none). Never over the seat's column.
	if fill then
		local R, T, seatKey
		for key, cell in pairs(build) do
			local def = PartCatalog.Parts[cell.Id]
			if def and def.Category == "Seat" then
				seatKey = key
				R, T = R or cell.R or 0, T or cell.T or 0
			end
		end
		for _, cell in pairs(build) do
			if slotOf(cell.Id) == "Weapon" then
				R, T = cell.R or 0, cell.T or 0
				break
			end
		end
		local sx, _, sz
		if seatKey then
			sx, _, sz = BuildUtils.ParseKey(seatKey)
		end
		local cells = {}
		for key, cell in pairs(build) do
			local slot = slotOf(cell.Id)
			if slot and slot:sub(1, 6) == "Block:" then
				local x, y, z = BuildUtils.ParseKey(key)
				if not (x == sx and z == sz) then
					table.insert(cells, { x, y + 1, z })
				end
			end
		end
		table.sort(cells, function(a, b)
			return a[2] > b[2]
		end)
		local free = math.min(BuildUtils.GetSupportBudget(bonus), BuildUtils.MAX_SUPPORT_PARTS)
			- BuildUtils.CountSupportParts(build)
		while free > 0 do
			local bestId, bestP = nil, 0
			for id, n in pairs(avail) do
				if n > 0 and slotOf(id) == "Weapon" and power(PartCatalog.Parts[id]) > bestP then
					bestId, bestP = id, power(PartCatalog.Parts[id])
				end
			end
			if not bestId then
				break
			end
			local placed = false
			for _, c in ipairs(cells) do
				if BuildUtils.CanPlace(build, bestId, c[1], c[2], c[3], dims, bonus, false, more) then
					local key = BuildUtils.Key(c[1], c[2], c[3])
					build[key] = { Id = bestId, R = R or 0, T = T or 0 }
					avail[bestId] -= 1
					table.insert(ops, { kind = "place", key = key, to = bestId, R = R or 0, T = T or 0 })
					placed = true
					break
				end
			end
			if not placed then
				break
			end
			free -= 1
		end
	end
	return ops, before, score()
end

local function mirrorCell(key)
	local ok, m = pcall(BuildController.GetMirror)
	return ok and m and m[key] or nil
end

local function waitCell(key, id)
	return waitFor(function()
		local c = mirrorCell(key)
		if id == nil then
			return c == nil
		end
		return c ~= nil and c.Id == id
	end, EDIT_CONFIRM)
end

-- The server refuses edits unless you stand on your plot (BuildController's NotOnPlot).
-- PlayerSpawn is where the game itself puts you; the Placement pad is the fallback.
local function standOnPlot(plot, fallback)
	local hrp, hum = rootPart(), humanoid()
	if not hrp or (hum and hum.SeatPart) then
		return false
	end
	local spot = (not fallback and plot:FindFirstChild("PlayerSpawn")) or plot:FindFirstChild("Placement")
	if not (spot and spot:IsA("BasePart")) then
		return false
	end
	hrp.CFrame = CFrame.new(spot.Position + Vector3.new(0, spot.Size.Y / 2 + 3, 0))
	hrp.AssemblyLinearVelocity = Vector3.zero
	task.wait(SETTLE)
	return true
end

local function runOp(op)
	local x, y, z = BuildUtils.ParseKey(op.key)
	if op.kind == "place" then
		fire("PlacePart", op.to, x, y, z, op.R, op.T)
		return waitCell(op.key, op.to)
	end
	local cell = mirrorCell(op.key)
	if not (cell and cell.Id == op.from) then
		return false -- the build changed under us; the next pass replans
	end
	local R, T = cell.R or 0, cell.T or 0
	fire("RemovePart", x, y, z)
	if not waitCell(op.key, nil) then
		return false
	end
	task.wait(EDIT_GAP)
	fire("PlacePart", op.to, x, y, z, R, T)
	if waitCell(op.key, op.to) then
		return true
	end
	fire("PlacePart", op.from, x, y, z, R, T) -- a hole is worse than no upgrade
	waitCell(op.key, op.from)
	return false
end

upgradeCar = function(quiet)
	if not (BuildUtils and BuildController) then
		say("car upgrade unavailable -- BuildUtils/BuildController didn't load")
		return false
	end
	local plot = myPlot()
	if not plot or myCar() or plot:GetAttribute("Deployed") == true then
		if not quiet then
			say("return the car first -- the build is locked while it's out")
		end
		return false
	end
	local okM, mirror = pcall(BuildController.GetMirror)
	local okI, inv = pcall(BuildController.GetInventory)
	if not (okM and okI and mirror and inv) then
		return false
	end
	local build = {}
	for key, cell in pairs(mirror) do
		build[key] = { Id = cell.Id, R = cell.R, T = cell.T }
	end
	if not next(build) then
		if not quiet then
			say("nothing built on your plot yet")
		end
		return false
	end
	local dims = plot:GetAttribute("GridDims")
	local ops, before, after = planUpgrade(
		build,
		inv,
		typeof(dims) == "Vector3" and dims or nil,
		BuildUtils.BonusSlotsOf(player),
		player:GetAttribute("TotalMorePlacement") or 0,
		farm.fillSlots
	)
	local todo = 0
	for _, op in ipairs(ops) do
		if op.kind ~= "skip" then
			todo += 1
		end
	end
	if todo == 0 then
		if not quiet then
			say("already the best car your parts make")
		end
		return false
	end
	if not standOnPlot(plot, false) then
		return false
	end
	local done, moved = 0, false
	for _, op in ipairs(ops) do
		if not running or myCar() then
			break
		end
		if op.kind ~= "skip" then
			step("upgrade " .. op.to .. " @ " .. op.key)
			local ok = runOp(op)
			if not ok and not moved and garage.reject == "NotOnPlot" and os.clock() - garage.rejectAt < EDIT_CONFIRM + 1 then
				moved = true -- PlayerSpawn wasn't "on the plot" by the server's measure
				standOnPlot(plot, true)
				ok = runOp(op)
			end
			if ok then
				done += 1
			elseif garage.reject and os.clock() - garage.rejectAt < EDIT_CONFIRM + 1 then
				log(("edit %s -> %s refused: %s"):format(op.key, op.to, tostring(garage.reject)))
			end
			task.wait(EDIT_GAP)
		end
	end
	garage.predicted = BuildUtils.ComputeAggregates(build)
	say(("car: %d/%d edits -- est. %d -> %d studs a tank"):format(done, todo, before, after))
	return done > 0
end

-- skills ---------------------------------------------------------------------
local skills = { on = false, gen = 0, owned = nil, want = {} }
local BRANCHES = {
	Luck = "Luck",
	RollCooldown = "Golden/rainbow rolls",
	SupportSlots = "Weapon slots",
	PlotExpansion = "Plot size",
	TotalMorePlacement = "More placement",
	TotalDamageExtra = "Damage",
	TotalHealthExtra = "Health",
	Paint = "Paint",
}
local BRANCH_LIST = { "Luck", "Golden/rainbow rolls", "Weapon slots", "Plot size", "More placement", "Damage", "Health", "Paint" }
for _, b in ipairs(BRANCH_LIST) do
	skills.want[b] = true
end

on("SkillsChanged", function(json)
	local ok, list = pcall(HttpService.JSONDecode, HttpService, json)
	if ok and type(list) == "table" then
		local set = {}
		for _, id in ipairs(list) do
			set[id] = true
		end
		skills.owned = set
	end
end)

local function branchOf(def)
	for key in pairs(def.Effects or {}) do
		return BRANCHES[key]
	end
	return nil
end

local function cheapestSkill()
	if not (SkillConfig and SkillConfig.ById and skills.owned) then
		return nil
	end
	local best
	for id, def in pairs(SkillConfig.ById) do
		local b = branchOf(def)
		if b and skills.want[b] and SkillConfig.CanBuy(skills.owned, id) and (not best or def.Cost < best.Cost) then
			best = def
		end
	end
	return best
end

local function setSkills(state)
	skills.on = state
	skills.gen += 1
	local gen = skills.gen
	if not state then
		return
	end
	fire("RequestSkills")
	task.spawn(function()
		while running and skills.on and skills.gen == gen do
			local def = cheapestSkill()
			if def and cash() >= def.Cost then
				local before = skills.owned
				fire("BuySkill", def.Id)
				waitFor(function()
					return skills.owned ~= before
				end, 3)
				if skills.owned and skills.owned[def.Id] then
					say(("skill: %s ($%d)"):format(def.Title or def.Id, def.Cost))
				end
			end
			task.wait(SKILL_POLL)
		end
	end)
end

-- rewards --------------------------------------------------------------------
local rewards = { on = false, gen = 0, quests = nil, claiming = {} }

on("QuestsChanged", function(json)
	local ok, t = pcall(HttpService.JSONDecode, HttpService, json)
	if ok and type(t) == "table" then
		rewards.quests = t
		table.clear(rewards.claiming)
	end
end)

local function claimQuests()
	local q = rewards.quests
	if not (q and QuestConfig) then
		return 0
	end
	local n = 0
	for _, def in ipairs(QuestConfig.Quests) do
		local progress = type(q.Progress) == "table" and q.Progress[def.Id] or 0
		local claimed = type(q.Claimed) == "table" and q.Claimed[def.Id]
		if not claimed and (tonumber(progress) or 0) >= def.Goal and not rewards.claiming[def.Id] then
			rewards.claiming[def.Id] = true
			fire("ClaimQuest", def.Id)
			n += 1
		end
	end
	return n
end

local function claimOnce()
	fire("ClaimOffline") -- the free claim; Triple is a Robux product and never sent
	if player:GetAttribute("GroupReward") ~= true then
		fire("ClaimChestReward") -- refused server-side unless you're in the group
	end
end

local function setRewards(state)
	rewards.on = state
	rewards.gen += 1
	local gen = rewards.gen
	if not state then
		return
	end
	claimOnce()
	task.spawn(function()
		local synced = 0
		while running and rewards.on and rewards.gen == gen do
			if os.clock() - synced > QUEST_POLL then
				synced = os.clock()
				fire("RequestQuests")
			end
			local n = claimQuests()
			if n > 0 then
				say(("claimed %d quest%s"):format(n, n == 1 and "" or "s"))
			end
			task.wait(2)
		end
	end)
end

local function redeemCodes()
	if not CodesConfig then
		return 0
	end
	local seen = getgenv().ZegionKillZombieCodes or {}
	getgenv().ZegionKillZombieCodes = seen
	local now, n = workspace:GetServerTimeNow(), 0
	for code, def in pairs(CodesConfig) do
		if type(def) == "table" and def.Active and (not def.ExpiredTime or def.ExpiredTime > now) and not seen[code] then
			local done, res = callTimed(function()
				return Packets.RedeemCode:Fire(code:upper())
			end, 5)
			seen[code] = true
			n += 1
			log(("code %s -> %s"):format(code, done and tostring(res) or "no answer"))
			task.wait(0.3)
		end
	end
	return n
end

-- boss -----------------------------------------------------------------------
local boss = { on = false, gen = 0 }
local function setBoss(state)
	boss.on = state
	boss.gen += 1
	local gen = boss.gen
	if not state then
		return
	end
	task.spawn(function()
		while running and boss.on and boss.gen == gen do
			local ok, alert = pcall(function()
				return player.PlayerGui.MainGui.HUD.Boss.BossJoinAlert
			end)
			if ok and alert and alert.Visible and not player:GetAttribute("InBattle") then
				fire("JoinBattle")
				say("joined the boss battle")
				task.wait(3)
			end
			task.wait(BOSS_POLL)
		end
	end)
end

-- anti-afk -------------------------------------------------------------------
local afk = { on = false, gen = 0, conns = {} }

local function nudge()
	pcall(function()
		local vu = game:GetService("VirtualUser")
		vu:CaptureController()
		vu:ClickButton2(Vector2.new())
	end)
	pcall(function()
		local vim = game:GetService("VirtualInputManager")
		vim:SendMouseButtonEvent(0, 0, 1, true, game, 0)
		vim:SendMouseButtonEvent(0, 0, 1, false, game, 0)
	end)
end

local function setAfk(state)
	afk.gen += 1
	local gen = afk.gen
	afk.on = state
	for _, c in ipairs(afk.conns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	table.clear(afk.conns)
	if not state then
		return
	end
	table.insert(afk.conns, player.Idled:Connect(nudge))
	task.spawn(function()
		local overlay
		pcall(function()
			overlay = game:GetService("CoreGui"):WaitForChild("RobloxPromptGui", 10):WaitForChild("promptOverlay", 10)
		end)
		if overlay and afk.on and afk.gen == gen then
			table.insert(
				afk.conns,
				overlay.ChildAdded:Connect(function(child)
					if child.Name ~= "ErrorPrompt" or not (afk.on and running) then
						return
					end
					warn("[btkz] disconnected -- rejoining in " .. REJOIN_DELAY .. "s")
					task.wait(REJOIN_DELAY)
					pcall(function()
						game:GetService("TeleportService"):Teleport(game.PlaceId, player)
					end)
				end)
			)
		end
		while afk.on and afk.gen == gen and running do
			task.wait(AFK_BEAT)
			if afk.on and afk.gen == gen and running then
				nudge()
			end
		end
	end)
end

-- A parked farm thread can't report itself; this one can.
task.spawn(function()
	while running do
		task.wait(5)
		if farm.on and os.clock() - markAt > WATCHDOG then
			warn(("[btkz] stuck %ds at: %s"):format(os.clock() - markAt, mark))
			markAt = os.clock()
		end
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()

local Window = panel({
	game = "Build to Kill Zombie", -- fallback until the live name lands
	folder = "BuildToKillZombie", -- never rename: saved configs orphan
	size = UDim2.fromOffset(520, 440),
})
if not Window then
	running = false
	RunService:UnbindFromRenderStep(STEER_BIND)
	return -- panel.lua already said why
end

-- WindUI hands a Multi dropdown's callback a list, a map, or the row tables back depending
-- on the build; normalise into a set we own.
local function ticked(v)
	local set = {}
	if type(v) ~= "table" then
		return set
	end
	for k, val in pairs(v) do
		if type(k) == "number" then
			local name = type(val) == "table" and (val.Title or val.Value) or val
			if type(name) == "string" then
				set[name] = true
			end
		elseif val == true then
			set[k] = true
		end
	end
	return set
end

local function keysOf(set, order)
	local out = {}
	for _, k in ipairs(order) do
		if set[k] then
			table.insert(out, k)
		end
	end
	return out
end

-- Farm tab ----
local FarmTab = Window:Tab({ Title = "刷取", Icon = "solar:bolt-circle-bold" })
local Run = FarmTab:Section({ Title = "运行", Icon = "solar:bolt-circle-bold", Box = true, BoxBorder = true, Opened = true })

Run:Toggle({
	Title = "自动刷取",
	Desc = "Launch, drive, return, repeat -- rolls and buys between runs if those are on",
	Value = false,
	Callback = function(state)
		setFarm(state)
		say(state and "farming" or "stopped")
	end,
})

Run:Toggle({
	Title = "仅自动驾驶",
	Desc = "Steers whenever you're in your car; you launch and return yourself",
	Value = false,
	Callback = function(state)
		drive.manual = state
	end,
})

Run:Toggle({
	Title = "自动氮气",
	Desc = "Holds nitro from " .. math.floor(NITRO_ON * 100) .. "% tank. Needs a Turbo part on the car",
	Value = false,
	Callback = function(state)
		if state and not getconnections then
			say("this executor has no getconnections -- auto nitro can't press the button")
			return
		end
		drive.nitro = state
	end,
})

Run:Toggle({
	Title = "运行间生成最佳蓝图",
	Desc = "Replaces your build when you own every part of a pricier blueprint",
	Value = false,
	Callback = function(state)
		farm.blueprint = state
	end,
})

local Hunt = FarmTab:Section({ Title = "目标", Icon = "solar:target-bold", Box = true, BoxBorder = true, Opened = true })

Hunt:Toggle({
	Title = "猎杀僵尸",
	Desc = "Off = straight line for pure distance. On = swerve for zombies ahead, never back",
	Value = drive.hunt,
	Callback = function(state)
		drive.hunt = state
		drive.target = nil
	end,
})

local PRIORITIES = { "Densest ahead", "Furthest ahead", "Nearest ahead", "Richest ahead" }
Hunt:Dropdown({
	Title = "优先级",
	Desc = "Densest = most kills per swerve. Furthest = least steering. Richest = CashPerKill",
	Values = PRIORITIES,
	Value = drive.priority,
	Callback = function(v)
		if table.find(PRIORITIES, v) then
			drive.priority = v
			drive.target = nil
		end
	end,
})

local statusLine = Run:Paragraph({ Title = "状态", Desc = "idle" })
local statsLine = Hunt:Paragraph({ Title = "会话", Desc = "-" })

-- Shop tab ----
local ShopTab = Window:Tab({ Title = "商店", Icon = "solar:cart-large-2-bold" })
local Roll = ShopTab:Section({ Title = "抽取", Icon = "solar:refresh-bold", Box = true, BoxBorder = true, Opened = true })

Roll:Toggle({
	Title = "自动抽取",
	Desc = "Free: rolling never spends cash. Stops on the first item at or above 'Stop at'",
	Value = false,
	Callback = function(state)
		shop.roll = state
		table.clear(shop.held)
		startShop()
	end,
})

Roll:Dropdown({
	Title = "停止于",
	Desc = "Rolling pauses on this rarity or better and leaves it on display",
	Values = RARITIES,
	Value = shop.stopAt,
	Callback = function(v)
		if RANK[v] then
			shop.stopAt = v
			table.clear(shop.held)
		end
	end,
})

Roll:Dropdown({
	Title = "站点",
	Values = { "Blocks", "Weapons" },
	Multi = true,
	AllowNone = true,
	Value = { "Blocks", "Weapons" },
	Callback = function(v)
		local set = ticked(v)
		shop.stations.RollBlocks = set.Blocks == true
		shop.stations.RollWeapons = set.Weapons == true
	end,
})

local CATS = { "Block", "Engine", "Fuel", "Wheel" }
local catNow = {}
do
	local attr = player:GetAttribute(RollConfig.CategoryAttribute)
	for _, c in ipairs(type(attr) == "string" and string.split(attr, ",") or CATS) do
		catNow[c] = true
	end
end
Roll:Dropdown({
	Title = "阻止站点抽取",
	Desc = "Narrow it to Engine/Wheel to stop wasting rolls on blocks",
	Values = CATS,
	Multi = true,
	AllowNone = true,
	Value = keysOf(catNow, CATS),
	Callback = function(v)
		if not setRollCategories(ticked(v)) then
			say("tick at least one category -- the server needs one")
		end
	end,
})

local Buy = ShopTab:Section({ Title = "购买", Icon = "solar:cart-large-2-bold", Box = true, BoxBorder = true, Opened = true })

Buy:Toggle({
	Title = "自动购买",
	Desc = "Buys the displayed item if its rarity is ticked and your cash covers it -- never short",
	Value = false,
	Callback = function(state)
		shop.buy = state
		table.clear(shop.held)
		startShop()
	end,
})

Buy:Dropdown({
	Title = "购买稀有度",
	Values = RARITIES,
	Multi = true,
	AllowNone = true,
	Value = keysOf(shop.buySet, RARITIES),
	Callback = function(v)
		table.clear(shop.buySet)
		for r in pairs(ticked(v)) do
			shop.buySet[r] = true
		end
		table.clear(shop.held)
	end,
})

Buy:Toggle({
	Title = "也购买蓝图零件",
	Desc = "Any rarity, if the cheapest blueprint you can't build yet is missing it",
	Value = shop.forBlueprint,
	Callback = function(state)
		shop.forBlueprint = state
	end,
})

Buy:Button({
	Title = "立即生成最佳蓝图",
	Callback = function()
		if myCar() then
			say("return the car first -- the build is locked while it's out")
			return
		end
		bestBlueprint(false)
	end,
})

local shopLine = Buy:Paragraph({ Title = "状态", Desc = "idle" })

local Car = ShopTab:Section({ Title = "汽车", Icon = "solar:tuning-2-bold", Box = true, BoxBorder = true, Opened = true })

Car:Toggle({
	Title = "运行间升级汽车",
	Desc = "Keeps your shape, swaps each part for the best you own in the same slot",
	Value = false,
	Callback = function(state)
		farm.upgrade = state
	end,
})

Car:Toggle({
	Title = "填满空闲武器槽位",
	Desc = "Puts your best unused weapons on top of the car, facing like its others",
	Value = farm.fillSlots,
	Callback = function(state)
		farm.fillSlots = state
	end,
})

Car:Button({
	Title = "立即升级汽车",
	Callback = function()
		if myCar() then
			say("return the car first -- the build is locked while it's out")
			return
		end
		if busy then
			say("busy with a roll or a launch -- try again in a second")
			return
		end
		task.spawn(claim, upgradeCar, false)
	end,
})

-- Progress tab ----
local ProgTab = Window:Tab({ Title = "进度", Icon = "solar:star-bold" })
local Skill = ProgTab:Section({ Title = "技能树", Icon = "solar:graph-up-bold", Box = true, BoxBorder = true, Opened = true })

Skill:Toggle({
	Title = "自动购买技能",
	Desc = "Cheapest affordable node in the ticked branches, every " .. SKILL_POLL .. "s",
	Value = false,
	Callback = setSkills,
})

Skill:Dropdown({
	Title = "分支",
	Values = BRANCH_LIST,
	Multi = true,
	AllowNone = true,
	Value = BRANCH_LIST,
	Callback = function(v)
		table.clear(skills.want)
		for b in pairs(ticked(v)) do
			skills.want[b] = true
		end
	end,
})

local Reward = ProgTab:Section({ Title = "奖励", Icon = "solar:gift-bold", Box = true, BoxBorder = true, Opened = true })

Reward:Toggle({
	Title = "自动奖励",
	Desc = "Weekly quests as they complete, plus offline earnings and the group chest once",
	Value = false,
	Callback = setRewards,
})

Reward:Button({
	Title = "兑换所有代码",
	Desc = "Every code in the game's CodesConfig that hasn't expired",
	Callback = function()
		task.spawn(function()
			local n = redeemCodes()
			say(n == 0 and "no new codes" or ("tried %d codes -- results in F9"):format(n))
		end)
	end,
})

local Boss = ProgTab:Section({ Title = "Boss", Icon = "solar:danger-bold", Box = true, BoxBorder = true, Opened = true })

Boss:Toggle({
	Title = "自动加入战斗",
	Desc = "Joins when the alert opens. In battle the drive rams the boss and grabs fuel cans",
	Value = false,
	Callback = setBoss,
})

local MiscSec = ProgTab:Section({ Title = "会话", Icon = "solar:shield-check-bold", Box = true, BoxBorder = true, Opened = true })
MiscSec:Toggle({
	Title = "防挂机 + 重新进入",
	Desc = "Clicks before the idle kick; rejoins on a disconnect prompt",
	Value = true,
	Callback = setAfk,
})
setAfk(true) -- a starting Value doesn't fire the callback, so arm it by hand

-- A resumed loop thread lacks the capability the hidden GUI needs; Heartbeat runs with ours.
local statsAt = 0
local drain = RunService.Heartbeat:Connect(function()
	if pending ~= nil then
		local msg = pending
		pending = nil
		local wrote = false
		for _, row in ipairs({ statusLine, shopLine }) do
			if pcall(function()
				row:SetDesc(msg)
			end) then
				wrote = true
			end
		end
		if not wrote then
			log(msg)
		end
	end
	if os.clock() - statsAt > 1 then
		statsAt = os.clock()
		pcall(function()
			statsLine:SetDesc(
				("%d runs · best %d studs · $%d run cash\n%d kills ($%d) · %d rolls · %d bought"):format(
					stats.runs,
					stats.best,
					stats.runCash,
					stats.kills,
					stats.killCash,
					stats.rolls,
					stats.bought
				)
			)
		end)
	end
end)

if (player:GetAttribute("Tutorial") or 0) < 8 then
	say("finish the tutorial first -- rolls, blueprints and quests are locked until then")
else
	say("ready")
end

-- close ----------------------------------------------------------------------
local function stopAll()
	running = false
	setFarm(false)
	drive.manual = false
	drive.gen += 1
	shop.roll, shop.buy = false, false
	shop.gen += 1
	setSkills(false)
	setRewards(false)
	setBoss(false)
	setAfk(false)
	pcall(function()
		RunService:UnbindFromRenderStep(STEER_BIND)
	end)
	if drive.nitroHeld then
		pushNitro(false) -- a held nitro would keep draining after we're gone
	end
	pcall(function()
		drain:Disconnect()
	end)
	for _, c in ipairs(conns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	table.clear(conns)
end

Window:OnDestroy(function()
	stopAll()
	getgenv().killZombieStop = nil
end)

getgenv().killZombieStop = function()
	stopAll()
	pcall(function()
		Window:Destroy()
	end)
	getgenv().killZombieStop = nil
end
