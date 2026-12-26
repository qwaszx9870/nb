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

--[[ Cast a Net for Sea Animals -- casts, trains, buys, sells and claims by itself (114009598009632)

     CAST    : perfect throws at your full distance from the dock, one catch every ~8s, no cutscene.
               Each catch shows as the game's own toast.
     TRAIN   : lifts on your own mat and pops the 2x bubbles. Levels are Power, Power is distance.
     BALANCE : with both on, does whichever grows income faster right now (the game's own odds against
               the time training needs to reach the next zone). Off = a minute of each.
     LUCKY   : spends lucky throws (100x luck) as they come. Off keeps them for richer zones.
     FISH    : equip best, aquarium slots, sell what is not in the tank.
     BUY     : next training bar (hops to the pad), best net the next bar can spare the cash for.
     REBIRTH : when both goals are met and the lost levels come back within the minutes you set.
     CLAIMS  : playtime gifts, daily quests and their chests, December calendar, free wheel spins, free animal.

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().castNetStop()

     MECHANICS (probed live 2026-12-16, v1045)
     - SeaRemotes: MeterStart() -> t0; Throw(t0 + 1, false) sent on the peak -> PERFECT; ReelStart(reelId) is nil
       until the net lands (FlightTime); ReelDone(reelId) blocks until the server's own auto reel wins (~4.3s).
       The next MeterStart opens ~1.05s after that. Nothing of it can overlap. A throw that is never reeled in
       blocks MeterStart and BuyBar for ~85s.
     - MeterStart needs the body on the dock: refused at z = 20, accepted at z = 14. The game's own aim screen
       only opens at z 0.5-8, so z = 14 casts with no meter, camera or cutscene.
     - TrainRequest "Start" needs the body on your mat (refused 25 studs off) and the server pins you there until
       "Stop". One rep per ~0.63s = the bar's Xp. A catch pays 6 reps (9 when spaced out) x CatchMult(level).
       Standing on the mat makes the game's controller start again, so Stop and stepping off go together.
     - BuyBar needs the body on the pad (refused 12 studs off). NetRequest, BagRequest (Best, BuySlot, Sell),
       DailyHubRequest, WheelRequest, ItemRequest, SeaSettings work from anywhere. BagRequest says "Slow" to a burst.
     - A sale that lowers income answers with a token to confirm. The script never confirms one.
     - Movement: 80-stud hops kept, glide held to 3000 studs/s (Z.moves).

     PROBED AND DEAD
     - Throw with a peak from before the meter opened (counts as now: OK band), Throw(now, true) at once (refused),
       a second meter during a reel, training and casting together, World2Shortcut below the Power for it,
       ThrowLimit above your Power, IndexRequest "Claim" (answers "Nothing").

     NOT USED
     - Robux: CommerceRequest, PremiumRequest, GamePassRequest, GiftRequest, ExclusiveRequest, the LimitedStand prompt.
     - FuseRequest: five of one species for one size step (+20%), worth less than selling the spares.
     - RewardsRequest "Redeem" (codes), EggRequest (eggs stay in the bag), TradeRequest, AdminRequest.
     UNVERIFIED: EnterWorld2 (needs ~7200 Power). ]]

-- config ---------------------------------------------------------------------
local DOCK_Z = 14 -- where casts are accepted and the game's aim screen stays shut (it opens at 8 and under)
local FLOOR_Y = 3.91 -- root height on the lobby floor
local JUMP = 75 -- studs per hop; 80 was kept, lower it if trips start snapping back
local HOP_SETTLE = 0.15 -- seconds before a hop is judged; raise on a bad ping
local FAR = 1500 -- never travel further than this: World 2 is 16384 studs away and only the server takes you there
local METER_GAP = 0.9 -- seconds after a catch before asking for the next meter (the server opens it at ~1.05)
local METER_TRY = 12 -- give up on a meter after this long; a re-paste waits here for the old copy's last reel (~8s)
local CYCLE = 7.9 -- seconds per catch, measured; only the balance reads it
local REPS = 1.6 -- training reps per second, measured; only the balance reads it
local CATCH_REPS = 6 -- reps' worth of XP per catch before the zone multiplier
local MIN_CASTS, MIN_TRAIN = 3, 25 -- stay this many casts / seconds on one before switching, a trip costs ~1.5s
local TAKE_TURNS = 60 -- seconds of each with Smart balance off
local SAVE_FOR_BAR = 60 -- other buys may delay the next bar by at most this many seconds of income
local SPARE = 0.1 -- ... unless they cost less than this share of your cash
local BUY_EVERY, CLAIM_EVERY = 3, 20 -- seconds between passes
local REFUSED_WAIT = 60 -- leave a refused purchase or claim alone for this long
local BAG_GAP = 0.6 -- seconds between BagRequest calls; raise if "Slow" shows up in F9
local AFK_EVERY = 90 -- the game marks you AFK after 120s without input and rejoins you at 1080
local BIG_TIER = { Huge = true, Colossal = true, Gigantic = true, Titanic = true, Monstrous = true, Cosmic = true, Infinite = true }
local RARE_TIER = { Secret = true, Divine = true, Celestial = true, Cosmic = true, Primordial = true, Godly = true, Eternal = true }

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local RS = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer

if getgenv and getgenv().castNetStop then
	getgenv().castNetStop() -- re-running must not stack a second panel/loop
end

-- world ----------------------------------------------------------------------
local Sea = RS:WaitForChild("SeaRemotes", 10)
local Train = RS:WaitForChild("TrainRemotes", 10)
if not (Sea and Train and Sea:FindFirstChild("MeterStart")) then
	warn("[castnet] this is not Cast a Net for Sea Animals, or it has not loaded: no SeaRemotes.MeterStart")
	return
end
local TrainRequest, TrainEvent = Train:WaitForChild("TrainRequest"), Train:WaitForChild("TrainEvent")
local SeaConfig = require(RS.SeaConfig)
local TrainConfig = require(RS.TrainConfig)
local NetConfig = require(RS.NetConfig)
local HubConfig = require(RS.DailyHubConfig)
local Benefits = require(RS.CommerceBenefits)
local RebirthConfig = require(RS.RebirthConfig)

local running = true
local on = {} -- every toggle's state, by its Idx
local keep = {} -- what Sell never touches, by the label in the dropdown
local rebirthMinutes = 10
local conns = {}
local pending = {} -- loop threads leave notes here, the Heartbeat drains them
local stats = { caught = 0, sold = 0 }
local mark, markAt = "idle", os.clock()
local function step(s)
	mark, markAt = s, os.clock()
end
local function note(s)
	pending.now = s
end
local function fmt(n)
	return SeaConfig.Short(n)
end
local function num(name)
	return tonumber(player:GetAttribute(name)) or 0
end
local function decoded(name)
	local ok, t = pcall(HttpService.JSONDecode, HttpService, player:GetAttribute(name) or "")
	return ok and type(t) == "table" and t or {}
end

local refused = {} -- key -> when to try it again
local function ready(key)
	return os.clock() >= (refused[key] or 0)
end
local function rest(key, seconds)
	refused[key] = os.clock() + (seconds or REFUSED_WAIT)
end

-- InvokeServer has no timeout, and a parked farm thread looks exactly like a dead one
local function call(remote, seconds, ...)
	local args, done, out = table.pack(...), false, nil
	task.spawn(function()
		out = table.pack(pcall(remote.InvokeServer, remote, table.unpack(args, 1, args.n)))
		done = true
	end)
	local t0 = os.clock()
	while not done and os.clock() - t0 < seconds do
		task.wait()
	end
	if not (done and out[1]) then
		return nil, done and tostring(out[2]) or "no answer"
	end
	return out[2], out[3], out[4]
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

local function toast(text)
	pcall(function()
		player.PlayerGui.HUD.ToastEvent:Fire(text)
	end)
end

local function body()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	return hum and hum.Health > 0 and char:FindFirstChild("HumanoidRootPart") or nil
end

-- JUMP-sized teleports, each judged. An undone one is tried again, then the trip is given up.
local function hopTo(goal)
	local misses = 0
	while running do
		local root = body()
		if not root then
			return false
		end
		local gap = goal - root.Position
		if gap.Magnitude < 4 then
			return true
		elseif gap.Magnitude > FAR then
			warn(("[castnet] not travelling %d studs"):format(gap.Magnitude))
			return false
		end
		local to = gap.Magnitude <= JUMP and goal or root.Position + gap.Unit * JUMP
		root.AssemblyLinearVelocity = Vector3.zero
		root.CFrame = CFrame.new(to) * root.CFrame.Rotation
		task.wait(HOP_SETTLE)
		if (root.Position - to).Magnitude > 8 then
			misses += 1
			if misses >= 4 then
				warn(("[castnet] hop undone %d times at %s"):format(misses, tostring(root.Position)))
				return false
			end
		end
	end
	return false
end

local function dock()
	return Vector3.new(SeaConfig.LaneX(), FLOOR_Y, DOCK_Z)
end

local plotCache = {} -- world -> plot; the mat and pad never move
local function plot()
	local world = player:GetAttribute("InWorld2") and "World2" or "Map"
	local name = player:GetAttribute("Plot")
	if plotCache[world] and plotCache[world].Parent then
		return plotCache[world]
	end
	local root = workspace:FindFirstChild(world)
	local plots = root and root:FindFirstChild("Plots", true)
	plotCache[world] = plots and name and plots:FindFirstChild(name) or nil
	return plotCache[world]
end

-- bag ------------------------------------------------------------------------
local bag -- the server's last answer: fish, slots, rate
local bagBusy, bagAt = false, 0
local function bagCall(...)
	while bagBusy or os.clock() - bagAt < BAG_GAP do
		task.wait()
	end
	bagBusy = true
	local ok, info = call(RS.BagRequest, 6, ...)
	bagAt, bagBusy = os.clock(), false
	if ok and type(info) == "table" and info.fish then
		bag = info
	elseif info == "Slow" then
		bagAt = os.clock() + 1
	end
	return ok, info
end

local MUTATED, BIG, RARE = "Mutated", "Huge and bigger", "Secret and rarer"
local function kept(f, set)
	local info = SeaConfig.Fish[f.n]
	return (set[MUTATED] and (f.m ~= nil or f.shiny == true))
		or (set[BIG] and BIG_TIER[f.size] == true)
		or (set[RARE] and (info == nil or RARE_TIER[info.Rarity] == true)) -- not in the list = an exclusive
		or false
end

-- The weakest earner in the tank (0 while a slot is free), whether a loose fish beats it, and what can go.
local function sortBag(b, set)
	local floor, tanked, better, weak = math.huge, 0, false, {}
	for _, f in b.fish do
		if f.t then
			tanked += 1
			floor = math.min(floor, f.income or 0)
		end
	end
	if tanked < b.slots then
		floor = 0
	end
	for _, f in b.fish do
		if not f.t then
			if (f.income or 0) > floor then
				better = true
			elseif not (f.l or f.supports or kept(f, set)) then
				table.insert(weak, f)
			end
		end
	end
	return floor, better, weak
end
do
	local a = { id = 1, income = 10, t = true, n = "x" }
	local b = { id = 2, income = 5, n = "x", size = "Normal" }
	local c = { id = 3, income = 5, n = "x", size = "Normal", m = "Frozen" }
	local floor, better, weak = sortBag({ slots = 1, fish = { a, b, c } }, { [MUTATED] = true })
	assert(floor == 10 and not better and #weak == 1 and weak[1] == b)
	floor, better, weak = sortBag({ slots = 2, fish = { a, b, c } }, {})
	assert(floor == 0 and better and #weak == 0) -- a free slot: nothing is weak yet
end

local function bagPass()
	if not (on.Equip or on.Sell) then
		return
	end
	if not bag then
		bagCall("Get")
	end
	if not bag then
		return
	end
	local _, better, weak = sortBag(bag, keep)
	if better and on.Equip then
		local before = bag.rate or 0
		local ok, why = bagCall("Best")
		if ok then
			if (bag.rate or 0) > before then
				print(("[castnet] equip best: $%s/s -> $%s/s"):format(fmt(before), fmt(bag.rate)))
			end
			_, better, weak = sortBag(bag, keep)
		elseif why ~= "Slow" then
			warn("[castnet] equip best was refused: " .. tostring(why))
		end
	end
	if not on.Sell then
		return
	end
	for _, f in weak do
		if not (running and on.Sell) then
			return
		end
		if ready("sell" .. f.id) then
			local ok, why = bagCall("Sell", f.id)
			if ok then
				stats.sold += 1
				print(("[castnet] sold %s %s for $%s"):format(f.size or "special", f.n, fmt(f.price or 0)))
			elseif why ~= "Slow" then
				rest("sell" .. f.id, 600) -- a table here is the income warning: leave that fish alone
				warn(("[castnet] selling %s was refused: %s"):format(f.n, type(why) == "table" and "it would lower your income" or tostring(why)))
			end
		end
	end
end

-- train ----------------------------------------------------------------------
local function isTraining()
	return player:GetAttribute("Training") == true
end
local weTrain = false -- a session you started by hand is yours to end

local function matSpot()
	local p = plot()
	local spot = p and p:FindFirstChild("BarSpot")
	return spot and spot.Position or nil
end

local function leaveMat()
	weTrain = false
	local mat = matSpot()
	if not isTraining() then
		return true
	end
	for _ = 1, 8 do
		call(TrainRequest, 3, "Stop")
		local root = body()
		if root and mat then
			-- off the mat in the same breath, or the game's controller starts the next session
			local out = (dock() - mat) * Vector3.new(1, 0, 1)
			root.CFrame = CFrame.new(Vector3.new(mat.X, FLOOR_Y, mat.Z) + out.Unit * 25)
		end
		task.wait(0.25)
		if not isTraining() then
			return true
		end
	end
	warn("[castnet] could not leave the mat")
	return false
end

table.insert(conns, TrainEvent.OnClientEvent:Connect(function(what)
	if what == "Bubble" and on.Train and weTrain then
		task.spawn(call, TrainRequest, 4, "Tap")
	end
end))

local function startTraining()
	local mat = matSpot()
	if not mat then
		note("your plot has not loaded")
		return false
	end
	step("starting training")
	if not hopTo(Vector3.new(mat.X, FLOOR_Y, mat.Z)) then
		return false
	end
	weTrain = true
	-- the game's own controller starts (and animates) it; ask ourselves only when it does not
	if waitFor(0.7, isTraining) then
		return true
	end
	for _ = 1, 5 do
		if type(call(TrainRequest, 3, "Start")) == "table" or waitFor(0.3, isTraining) then
			return true
		end
	end
	weTrain = false
	warn("[castnet] the mat refused to start training")
	return false
end

-- cast -----------------------------------------------------------------------
local luckyWas = player:GetAttribute("LuckyOn") == true
local reelWas = player:GetAttribute("AutoReelOn")
local doneAt = 0 -- when the last reel ended

local function prepareThrow()
	if player:GetAttribute("AutoReelOn") ~= true then
		call(RS.SeaSettings, 4, "AutoReel", true)
	end
	local want = on.Lucky == true and num("LuckyThrows") > 0
	if num("LuckyThrows") > 0 and (player:GetAttribute("LuckyOn") == true) ~= want then
		call(RS.SeaSettings, 4, "LuckyOn", want)
	end
end

local function openMeter()
	local wait = METER_GAP - (os.clock() - doneAt)
	if wait > 0 then
		task.wait(wait)
	end
	local t0 = os.clock()
	while running and os.clock() - t0 < METER_TRY do
		local m = call(Sea.MeterStart, 4)
		if type(m) == "number" then
			return m
		end
		task.wait(0.05)
	end
	return nil
end

local function castOnce()
	step("going to the dock")
	if not leaveMat() or not hopTo(dock()) then
		rest("cast", 3)
		return false
	end
	step("setting up the throw")
	prepareThrow()
	step("opening the meter")
	local m = openMeter()
	if not m then
		rest("cast", 3)
		note("the dock is not taking throws")
		warn("[castnet] no meter at " .. tostring(body() and body().Position))
		return false
	end
	step("aiming")
	while workspace:GetServerTimeNow() < m + 1 do
		task.wait()
	end
	local r, why = call(Sea.Throw, 6, m + 1, false)
	if type(r) ~= "table" or not r.reelId then
		doneAt = os.clock()
		rest("cast", 1)
		warn("[castnet] the throw was refused: " .. tostring(why))
		return false
	end
	if r.gate and on.World2 and not player:GetAttribute("InWorld2") then
		step("entering World 2")
		task.wait(SeaConfig.FlightTime(r.laneD or r.dist or 0))
		local entered, reason = call(Sea.EnterWorld2, 10, r.reelId)
		print(("[castnet] World 2 gate: %s %s"):format(tostring(entered), tostring(reason)))
		if entered and waitFor(15, function()
			return player:GetAttribute("InWorld2") == true
		end) then
			note("in World 2")
			task.wait(3) -- the server moves the body, let it land
			doneAt = os.clock()
			return true
		end
	end
	step("waiting for the net to land")
	task.wait(math.max(0, SeaConfig.FlightTime(r.laneD or r.dist or 0) - 0.4)) -- laneD: studs from this world's own dock
	-- From here on a stop is ignored until the fish is in: a net left out blocks every throw, training and
	-- bar purchase for ~85s, for you and for the next copy of this script.
	local at, auto, _
	local t0 = os.clock()
	repeat
		at, _, auto = call(Sea.ReelStart, 4, r.reelId)
		task.wait(at and 0 or 0.05)
	until at or os.clock() - t0 > 9
	if not at then
		doneAt = os.clock()
		warn("[castnet] the reel never opened")
		return false
	end
	if not auto then
		warn("[castnet] auto reel is off, this one may be lost")
	end
	step("reeling")
	local d, lost = call(Sea.ReelDone, 45, r.reelId)
	doneAt = os.clock()
	if type(d) ~= "table" then
		warn("[castnet] the catch was lost: " .. tostring(lost))
		return false
	end
	if not running then
		return true
	end
	stats.caught += 1
	local size = d.size and d.size ~= "Normal" and d.size .. " " or ""
	local line = ("%s%s%s: $%s/s"):format(d.new and "NEW " or "", size, tostring(d.name), fmt(d.worth or 0))
	note(line)
	toast(line)
	print(("[castnet] %s (%s, zone %s, %s studs, %s, %s XP%s)"):format(
		line,
		tostring(d.rarity),
		tostring(r.zone),
		tostring(r.dist),
		tostring(r.band),
		tostring(d.xp),
		r.lucky and ", LUCKY" or ""
	))
	step("sorting the catch")
	-- Best answers with the new bag too: one call less, so the sale still fits before the next meter opens
	if on.Equip and bag and (d.worth or 0) > sortBag(bag, keep) then
		local before = bag.rate or 0
		if bagCall("Best") then
			print(("[castnet] equip best: $%s/s -> $%s/s"):format(fmt(before), fmt(bag.rate or 0)))
		end
	else
		bagCall("Get")
	end
	bagPass()
	return true
end

-- balance --------------------------------------------------------------------
-- Income growth per second from one cast: the chance of each species times what it adds over the weakest
-- tank slot, as a log so one jackpot does not outweigh steady growth.
local function castGrowth(chances, values, floor, rate, seconds)
	local sum = 0
	for name, p in chances do
		sum += p * math.log(1 + math.max(0, (values[name] or 0) - floor) / math.max(rate, 1))
	end
	return sum / seconds
end
-- Sizes and mutations are left out, so casting is slightly underrated.
local function xpPerRep()
	local bar = TrainConfig.ById[player:GetAttribute("BarId") or ""]
	return (bar and bar.Xp or 1) * Benefits.XPMult(player)
end
local function xpBetween(from, to)
	local sum = 0
	for level = from, to - 1 do
		sum += TrainConfig.Need(level)
	end
	return sum
end
do
	local v = { a = 10, b = 100 }
	local early = castGrowth({ a = 0.5, b = 0.5 }, v, 0, 10, 8)
	local late = castGrowth({ a = 0.5, b = 0.5 }, v, 90, 1000, 8)
	assert(early > late and late > 0)
	assert(castGrowth({ a = 1 }, v, 10, 100, 8) == 0)
	assert(xpBetween(5, 5) == 0 and xpBetween(5, 7) == TrainConfig.Need(5) + TrainConfig.Need(6))
end

local function myZone()
	local zone = SeaConfig.ZoneFor(num("Power"))
	return player:GetAttribute("InWorld2") and zone or math.min(zone, SeaConfig.World1Zones)
end

local function rebirthGoals()
	local cash = num("RebirthNeedCash") > 0 and num("RebirthEarn") >= num("RebirthNeedCash")
	return cash, num("RebirthNeedCatch") > 0 and num("RebirthCatch") >= num("RebirthNeedCatch")
end
local function relevelMinutes()
	local rebirths = num("Rebirths")
	local faster = RebirthConfig.XPMult(rebirths + 1) / RebirthConfig.XPMult(rebirths)
	return xpBetween(1, num("Level")) / (xpPerRep() * faster * REPS) / 60
end

local function castingWins()
	local cash, catches = rebirthGoals()
	if on.Rebirth and cash and not catches and relevelMinutes() <= rebirthMinutes then
		return true, "catches for the rebirth"
	end
	local zone = myZone()
	local nextPower = SeaConfig.PowerFor(zone + 1)
	local top = player:GetAttribute("InWorld2") and SeaConfig.OpenZones() or SeaConfig.World1Zones
	if not nextPower or (zone >= top and not on.World2) then
		return true, "last zone"
	end
	if not bag then
		bagCall("Get")
	end
	if not bag then
		return true, "no bag yet"
	end
	local level = num("Level")
	local levels = math.max(1, math.ceil((nextPower - num("Power")) / TrainConfig.PowerFor(level)))
	local toNext = math.max(1, xpBetween(level, level + levels) - num("Xp"))
	local trainTime = toNext / (xpPerRep() * REPS)
	local Zones = SeaConfig.Zones
	local jump = Zones[zone + 1] and math.log(Zones[zone + 1].Fish[1].Value / Zones[zone].Fish[1].Value) or 2
	local train = jump / trainTime
	local share = CATCH_REPS * TrainConfig.CatchMult(level) / CYCLE / REPS -- of training's XP a cast also pays

	local net = NetConfig.Get(player:GetAttribute("EquippedNet") or NetConfig.Default)
	local power = num("Power")
	local dist = SeaConfig.CastPower(power, num("ThrowLimit"), 1, num("BestCastDistance"), SeaConfig.InWorld2())
	local luck = SeaConfig.LuckAt(dist) * (1 + (net and net.Luck or 0))
	local values = {}
	for _, f in Zones[zone].Fish do
		values[f.Name] = f.Value
	end
	local floor = sortBag(bag, keep)
	local cast = castGrowth(SeaConfig.SpeciesChances(zone, luck), values, floor, bag.rate or 0, CYCLE) + train * share
	return cast > train, ("casting grows income %.2fx as fast as training, next zone in %.1f min"):format(cast / train, trainTime / 60)
end

-- errands --------------------------------------------------------------------   things that need the body somewhere
local function nextBar()
	local bar = TrainConfig.Next(player:GetAttribute("BarId") or "")
	return bar and bar.Price and bar or nil
end

local function barErrand()
	local bar = nextBar()
	if not (on.BuyBar and bar and num("Cash") >= bar.Price and ready("bar")) then
		return
	end
	local p = plot()
	local decor = p and p:FindFirstChild("Decor")
	local pad = decor and decor:FindFirstChild("UpgradePad")
	if not pad then
		rest("bar", 10)
		return
	end
	step("buying a bar")
	local root = body()
	local from = root and root.Position
	if not leaveMat() or not hopTo(Vector3.new(pad.Position.X, FLOOR_Y, pad.Position.Z)) then
		rest("bar", 10)
		return
	end
	local tries = 0
	while running and bar and num("Cash") >= bar.Price and tries < 5 do
		local had = player:GetAttribute("BarId")
		call(TrainRequest, 4, "BuyBar", had or "")
		if waitFor(0.6, function()
			return player:GetAttribute("BarId") ~= had
		end) then
			print(("[castnet] bought %s for $%s"):format(bar.Name, fmt(bar.Price)))
			note("bought " .. bar.Name)
			bar, tries = nextBar(), 0
		else
			tries += 1
		end
	end
	if tries >= 5 then
		rest("bar")
		warn("[castnet] the next bar was refused")
	end
	if from and not (on.Cast or on.Train) then
		hopTo(from)
	end
end

local function rebirthErrand()
	local cash, catches = rebirthGoals()
	if not (on.Rebirth and cash and catches and ready("rebirth")) then
		return
	end
	local minutes = relevelMinutes()
	if minutes > rebirthMinutes then
		return
	end
	step("rebirthing")
	leaveMat()
	rest("rebirth", 30)
	local level, before = num("Level"), num("Rebirths")
	local ok, why = call(RS.RebirthRequest, 8, "Rebirth")
	if waitFor(3, function()
		return num("Rebirths") > before
	end) then
		note("rebirth " .. num("Rebirths"))
		print(("[castnet] rebirth %d at level %d, ~%.1f min to win back"):format(num("Rebirths"), level, minutes))
	else
		warn(("[castnet] rebirth was refused: %s %s"):format(tostring(ok), tostring(why)))
	end
end

-- farm -----------------------------------------------------------------------   one thread owns the body
local mode, modeAt, modeCasts = nil, 0, 0
local function pickMode()
	if not (on.Cast and on.Train) then
		return on.Cast and "cast" or on.Train and "train" or nil
	end
	local spent = os.clock() - modeAt
	if mode == "cast" and modeCasts < MIN_CASTS or mode == "train" and spent < MIN_TRAIN then
		return mode
	end
	if not on.Smart then
		return spent < TAKE_TURNS and mode or (mode == "cast" and "train" or "cast")
	end
	local wins, why = castingWins()
	local pick = wins and "cast" or "train"
	if pick ~= mode then
		print(("[castnet] %s at power %d, zone %d: %s"):format(pick == "cast" and "casting" or "training", num("Power"), myZone(), why))
	end
	return pick
end

local function farmCycle()
	if not body() then
		step("waiting for the character")
		task.wait(0.5)
		return
	end
	barErrand()
	rebirthErrand()
	local pick = pickMode()
	if pick ~= mode then
		mode, modeAt, modeCasts = pick, os.clock(), 0
	end
	if mode == "cast" then
		if ready("cast") then
			castOnce()
			modeCasts += 1
			return
		end
	elseif mode == "train" then
		if not isTraining() and ready("train") and not startTraining() then
			rest("train", 3)
		end
		note(("training, level %d"):format(num("Level")))
	elseif weTrain then
		leaveMat()
		note("idle")
	end
	step("idle")
	task.wait(0.2)
end

-- buy ------------------------------------------------------------------------
-- May this be bought without pushing the next bar back too far?
local function spare(price, cash, income, barPrice)
	if price > cash then
		return false
	end
	return not barPrice or price <= cash * SPARE or price / math.max(income, 1) <= SAVE_FOR_BAR
end
assert(spare(10, 100, 1, nil) and not spare(101, 100, 1, nil))
assert(not spare(70, 100, 1, 200) and spare(50, 100, 1, 1e9) and spare(5, 100, 0, 1e9))

local function moneyPass()
	local bar = on.BuyBar and nextBar()
	local barPrice = bar and bar.Price or nil
	if on.Slots and num("SlotPrice") > 0 and ready("slot") and spare(num("SlotPrice"), num("Cash"), num("Income"), barPrice) then
		local price, before = num("SlotPrice"), num("SpotsBought")
		bagCall("BuySlot")
		if waitFor(1.5, function()
			return num("SpotsBought") > before
		end) then
			print(("[castnet] bought tank slot %d for $%s"):format(num("SpotsBought"), fmt(price)))
			bagPass()
		else
			rest("slot")
		end
	end
	if on.BuyNet and ready("net") then
		local current = NetConfig.Get(player:GetAttribute("EquippedNet") or NetConfig.Default)
		local best
		for _, n in NetConfig.List do
			if not n.Pass and n.Price and NetConfig.IsOpen(n) and n.Luck > (best or current).Luck and spare(n.Price, num("Cash"), num("Income"), barPrice) then
				best = n
			end
		end
		if best then
			local ok, why = call(RS.NetRequest, 5, "Buy", best.Id)
			if ok then
				print(("[castnet] bought %s for $%s"):format(best.Name, fmt(best.Price)))
				waitFor(1.5, function()
					return player:GetAttribute("EquippedNet") == best.Id
				end)
			else
				rest("net")
				warn(("[castnet] %s was refused: %s"):format(best.Name, tostring(why)))
			end
		end
	end
end

-- claims ---------------------------------------------------------------------
local function claim(key, label, remote, ...)
	if not ready(key) then
		return
	end
	rest(key)
	local ok, why = call(remote, 8, ...)
	print(("[castnet] %s: %s"):format(label, ok and "claimed" or "refused, " .. tostring(why)))
	if ok then
		note("claimed " .. label)
	end
	task.wait(1.2) -- two claims in half a second and the second answers "Wait a moment!"
end

local function claimPass()
	if not on.Claims then
		return
	end
	local hub = decoded("DailyHub")
	if hub.day == HubConfig.Day() then
		local played = (tonumber(hub.played) or 0) + math.clamp(os.time() - (tonumber(hub.at) or 0), 0, 120)
		for i, gift in HubConfig.Gifts do
			if hub.taken and hub.taken[i] ~= true and played >= gift.At * 60 + 20 then -- the server counts a little behind
				claim("gift" .. i, "playtime gift " .. i, RS.DailyHubRequest, "Gift", i)
			end
		end
		for i, quest in hub.quests or {} do
			if not quest.R and (tonumber(quest.P) or 0) >= (tonumber(quest.N) or math.huge) then
				claim("quest" .. i, "daily quest " .. i, RS.DailyHubRequest, "Quest", i)
			end
		end
		if (tonumber(hub.chests) or 0) > 0 then
			claim("chest", "quest chest", RS.DailyHubRequest, "Open")
		end
	end
	local december = decoded("DecGifts")
	local day = HubConfig.DecemberDay(december.n, december.date)
	if day then
		claim("december", "December day " .. day, RS.DailyHubRequest, "Dec", day)
	end
	if num("WheelSpins") > 0 or num("WheelFreeAt") <= workspace:GetServerTimeNow() then
		claim("wheel", "wheel spin", RS.WheelRequest, "Spin")
	end
	if player:GetAttribute("FreeAnimalClaimed") == false and num("FreeAnimalIn") <= 0 then
		claim("animal", "free animal", RS.RewardsRequest, "FreeAnimal")
	end
end

local POTIONS = { XPPotion = "XPBoostSeconds", CashPotion = "CashBoostSeconds", LuckPotion = "LuckBoostSeconds" }
local function potionPass()
	if not on.Potions then
		return
	end
	local items = decoded("Items")
	for id, boost in POTIONS do
		if (tonumber(items[id]) or 0) > 0 and num(boost) <= 0 and ready(id) then
			rest(id, 10)
			local ok, why = call(RS.ItemRequest, 6, "Use", id)
			print(("[castnet] %s: %s"):format(id, ok and "used" or "refused, " .. tostring(why)))
			task.wait(0.5)
		end
	end
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Cast a Net for Sea Animals", statusBar = true })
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
		end,
	})
end

local Tab = Window:AddTab("Main", "fish")
local Farm = Tab:AddLeftGroupbox("Farm", "fish")
toggle(Farm, "Cast", "Auto cast", "Perfect throws at your full distance from the dock, about one catch every 8 seconds.")
toggle(Farm, "Train", "Auto train", "Lifts on your own mat and pops the 2x bubbles. More Power reaches richer zones.")
toggle(Farm, "Smart", "Smart balance", "With both on, does whichever grows your income faster right now. Off: a minute of each.", true)
toggle(Farm, "Lucky", "Use lucky throws", "Spends 100x luck throws as they come. They pay far more in later zones.")
toggle(Farm, "World2", "Enter World 2", "Goes through the gate when a throw reaches the end of zone 20. Not tested yet.")

local Claims = Tab:AddLeftGroupbox("Extras", "gift")
toggle(Claims, "Claims", "Claim free rewards", "Playtime gifts, daily quests and chests, December calendar, free wheel spins, free animal.")
toggle(Claims, "Potions", "Use potions", "Drinks a stored XP, cash or luck potion when that boost is not running.")

local Fish = Tab:AddRightGroupbox("Fish", "waves")
toggle(Fish, "Equip", "Equip best", "Keeps your top earners in the tank.")
toggle(Fish, "Slots", "Buy tank slots", "The next slot, unless it would hold up the next bar.")
toggle(Fish, "Sell", "Sell weak fish", "Sells fish that earn less than everything in a full tank. Locked ones stay. Cannot be undone.")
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
local KINDS = { MUTATED, BIG, RARE }
keep[RARE] = true
Fish:AddDropdown("Keep", {
	Text = "永不卖",
	Values = KINDS,
	Default = { RARE },
	Multi = true,
	Callback = function(picked)
		local set = ticked(picked)
		table.clear(keep)
		for kind in set do
			keep[kind] = true
		end
	end,
})

local Buy = Tab:AddRightGroupbox("Buy", "shopping-cart")
toggle(Buy, "BuyBar", "Training bars", "The next bar as soon as you can pay. More XP from training and catches. Teleports to your pad.")
toggle(Buy, "BuyNet", "Nets", "The best net that does not hold up the next bar. More luck.")
toggle(Buy, "Rebirth", "Auto rebirth", "Resets Level and Power for +25% XP each. Waits until both goals are met and the levels come back in time.")
Buy:AddInput("RebirthMinutes", {
	Text = "若在分钟内恢复则重生",
	Default = tostring(rebirthMinutes),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		rebirthMinutes = tonumber(text) or rebirthMinutes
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
		{ "Power", fmt(num("Power")) },
		{ "Zone", tostring(myZone()) },
		{ "Income", "$" .. fmt(num("Income")) .. "/s" },
		{ "Caught", tostring(stats.caught) },
		{ "Sold", tostring(stats.sold) },
		{ "Now", nowNote },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("CastANet", {})

-- loops ----------------------------------------------------------------------
task.spawn(function()
	while running do
		local ok, err = pcall(farmCycle)
		if not ok then
			warn("[castnet] farm cycle threw:", err)
			task.wait(2)
		end
	end
end)

task.spawn(function()
	local nextClaims = 0
	while running do
		local passes = { money = moneyPass, potion = potionPass }
		if mode ~= "cast" then
			passes.bag = bagPass -- while casting, every catch sorts itself
		end
		if os.clock() >= nextClaims then
			nextClaims = os.clock() + CLAIM_EVERY
			passes.claim = claimPass
		end
		for name, pass in passes do
			local ok, err = pcall(pass)
			if not ok then
				warn("[castnet] " .. name .. " pass threw:", err)
			end
		end
		task.wait(BUY_EVERY)
	end
end)

-- anti-AFK: the game listens for real input events, so press a key nothing is bound to
task.spawn(function()
	local VirtualInput = game:GetService("VirtualInputManager")
	while running do
		local ok, err = pcall(function()
			VirtualInput:SendKeyEvent(true, Enum.KeyCode.F13, false, game)
			task.wait(0.1)
			VirtualInput:SendKeyEvent(false, Enum.KeyCode.F13, false, game)
		end)
		if not ok then
			warn("[castnet] anti-AFK key failed:", err)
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
		if mark ~= "idle" and os.clock() - markAt > 50 then
			warn(("[castnet] stuck %ds at: %s"):format(math.floor(os.clock() - markAt), mark))
			task.wait(15)
		end
	end
end)

-- close ----------------------------------------------------------------------
local function stopAll()
	if not running then
		return
	end
	running = false
	table.clear(on)
	for _, c in conns do
		c:Disconnect()
	end
	table.clear(conns)
	if weTrain and isTraining() then
		task.spawn(leaveMat)
	end
	-- both are saved on the server, so put your own settings back
	if (player:GetAttribute("LuckyOn") == true) ~= luckyWas then
		task.spawn(call, RS.SeaSettings, 4, "LuckyOn", luckyWas)
	end
	if reelWas == false and player:GetAttribute("AutoReelOn") == true then
		task.spawn(call, RS.SeaSettings, 4, "AutoReel", false)
	end
end

Library:OnUnload(function()
	stopAll()
	getgenv().castNetStop = nil
end)

getgenv().castNetStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().castNetStop = nil
end
