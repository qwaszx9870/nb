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

--[[ Cast for Fish -- remote casts from the dock, best fish on the plot, gear and capacity buys, freebies (131424283721618)

     CAST     : glides you onto the dock once, then Cast(20) every 2.05s straight through the remote. The server
                rolls the fish on the call itself, so there is no meter, no reel, no cutscene; each cast also pays
                training XP (10 reps x your dumbbell's XP), about 3x what standing in the training circle pays.
                The game's aim screen opens by itself on the dock and is closed after every cast.
     TRAIN    : glides into your plot's training circle, Train(true), and presses the 2x bonus the moment the
                server offers it (only offered while training: 3.5s to press, 5s of double reps). The server ends
                training the moment you leave the circle, so with CAST on too the two alternate: "Cast for" seconds
                on the dock, "Train for" seconds in the circle. Measured 2026-11-22 (Magma dumbbell, zone 9):
                training 594 XP/s, casting 946 XP/s plus a fish per cast.
     LUCKY    : casts with useLucky while you have Lucky Casts (100x luck each). Off = they stay saved.
     SELL     : Equip Best (fills the plot slots with your best fish, works from anywhere), then Sell All on
                what is left in the backpack, every few casts. Sold fish still count in the index. Rebirth fish
                (Fish.endgame: Tidefather .. Khaos) are never sold: Rebirth needs one in the backpack or on the
                plot, so with one in the backpack the rest go one by one through SellFish instead.
     CAPACITY : UpgradeCapacity (no button calls it; the prompt on the sign does) the moment cash covers it.
     GEAR     : the best rod and bait you can afford (tiers can be skipped, buying equips), and the next dumbbell
                (one tier at a time). Dumbbells raise cast XP too.
     CLAIMS   : index rewards, playtime gifts, daily login, the free fish.
     REBIRTH  : Rebirth() the moment the fish the next rebirth needs (Progression.Rebirths[n].need) is in your
                backpack or on your plot, the game's own ownsFish check. Wipes cash, fish and gear; x2 cash,
                luck and strength each. Off by default. Order: Tidefather, Seraphion, Charybdis, Kronos, Khaos.

     Movement (measured 2026-11-22): a CFrame jump over 5 studs is reverted, a glide held to 3000 studs/s, so
     the one trip (plot -> dock) is a glide. Everything except Cast and Train works from anywhere.

     Probed and dead (do not re-probe):
       Cast meter above 20                 clamped server-side to 20 (METER_MAX)
       Cast faster than 2.0s               "Too fast" (1.9s refused, 2.05s taken; rod speed does not change it)
       Cast off the dock                   "Stand on the dock to cast" (|X| <= 58, Z -7..9.5, Y < 9)
       Train(true) from the dock           TrainState false: only inside your plot's TrainingSpot circle
       Train in the circle, glide to dock  the server ends training on leaving the circle (0 reps on the dock)
       TrainBonus fired unoffered          no effect, same 8 reps / 4s
     Not wired: AutoCast setting (OwnsAutoCast gamepass), lucky-cast packs, crates, gifts, potions (Robux);
       codes (the server wants group 944491240 joined first);
       Cosmic event drops (admin-started only); SetCastLimit
       (a power cap for parking in a lower zone); aquarium, eggs, trade.

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().castFishStop() ]]

-- config ---------------------------------------------------------------------
local CAST_GAP = 2.05 -- seconds between casts (server cooldown 2.0); raise if "Too fast" shows up
local TOO_FAST_WAIT = 0.4 -- after a "Too fast" refusal, before the next try
local METER = 20 -- the server clamps the meter to 20 (perfect)
local DOCK_POS = Vector3.new(0, 3, 2) -- middle of the dock; the cast check is |X| <= 58, Z -7..9.5
local GLIDE_SPEED = 600 -- studs/s (3000 held when measured); lower if the glide gets pulled back
local DOCK_SETTLE = 0.4 -- after arriving, before the first cast
local CAST_FOR = 30 -- default seconds of casting per cycle when Train is on too (panel box)
local TRAIN_FOR = 30 -- default seconds of training per cycle when Cast is on too (panel box)
local TRAIN_RETRY = 1 -- seconds between Train(true) calls while the server has not said TrainState true
local BONUS_DELAY = 0.2 -- after the 2x offer shows, before pressing it
local MANAGE_EVERY = 5 -- casts between Equip Best + Sell All
local BAG_HIGH = 80 -- manage at once when the backpack reaches this (limit 100)
local SPEND_EVERY = 3 -- seconds between buy passes
local SPEND_BACKOFF = 60 -- a buy the server refused is not retried for this long
local CLAIM_EVERY = 60
local REBIRTH_EVERY = 5 -- seconds between "do I hold the next rebirth fish" checks
local REBIRTH_BACKOFF = 60 -- after a refused rebirth
local DAILY_EVERY = 600
local INVOKE_TIMEOUT = 8 -- an InvokeServer that has not answered by now is abandoned
local STUCK_AFTER = 90 -- the watchdog prints a loop whose breadcrumb has not moved for this long

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().castFishStop then
	getgenv().castFishStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[castfish]", ...)
end

-- The strip is drained from a Heartbeat: a loop thread writing to the window throws after a task.wait.
local pending, lastSaid = {}, nil
local function say(msg)
	pending.now = msg
	if msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

local firsts = {}
local function first(name, ...) -- one console line the first time an unproven branch runs
	if not firsts[name] then
		firsts[name] = true
		log("first " .. name, ...)
	end
end

local crumbs = {}
local function step(loop, mark)
	crumbs[loop] = { mark = mark, at = os.clock() }
end

-- game -----------------------------------------------------------------------
local Remotes = ReplicatedStorage:WaitForChild("Remotes", 15)
local okM, M = pcall(function()
	local mods = player:WaitForChild("PlayerScripts"):WaitForChild("Client"):WaitForChild("Modules")
	local data = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Data")
	return {
		DC = require(mods:WaitForChild("DataClient")),
		CC = require(mods:WaitForChild("CastController")),
		Game = require(ReplicatedStorage.Shared:WaitForChild("GameConfig")),
		Rods = require(data:WaitForChild("Rods")),
		Baits = require(data:WaitForChild("Baits")),
		Dumbbells = require(data:WaitForChild("Dumbbells")),
		Progression = require(data:WaitForChild("Progression")),
		Fish = require(data:WaitForChild("Fish")),
	}
end)
if not Remotes or not okM then
	warn("[castfish] the game's modules did not load:", M)
	return
end
local R = {}
for _, n in ipairs({ "Cast", "Train", "TrainState", "TrainRep", "TrainBonus", "EquipBest", "SellAll", "SellFish", "UpgradeCapacity", "BuyRod", "EquipRod", "BuyBait", "EquipBait", "BuyDumbbell", "ClaimIndexReward", "ClaimGift", "ClaimDaily", "ClaimFreeFish", "Rebirth" }) do
	R[n] = Remotes:WaitForChild(n, 15)
	if not R[n] then
		warn("[castfish] remote missing (game update?):", n)
		return
	end
end

-- Cash passes 1e57 within an hour of farming, so the list runs well past Dc.
local SUFFIX = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc", "Ud", "Dd", "Td", "Qad", "Qid", "Sxd", "Spd", "Ocd", "Nod", "Vg" }
local function fmt(n)
	n = tonumber(n) or 0
	local i = 1
	while math.abs(n) >= 1000 and i < #SUFFIX do
		n /= 1000
		i += 1
	end
	return ("%.3g"):format(n) .. SUFFIX[i]
end
assert(fmt(25000) == "25K" and fmt(1500) == "1.5K" and fmt(100) == "100", "fmt")
assert(fmt(4.56e57) == "4.56Ocd", "fmt high")

-- InvokeServer has no timeout; a handler that never answers would park the loop forever.
-- Returns the reply as-is (this game answers true / false / a table), or nil plus why.
local function invoke(r, ...)
	local args, done, ok, res = table.pack(...), false, false, nil
	task.spawn(function()
		ok, res = pcall(function()
			return r:InvokeServer(table.unpack(args, 1, args.n))
		end)
		done = true
	end)
	local dl = os.clock() + INVOKE_TIMEOUT
	while not done and os.clock() < dl do
		task.wait()
	end
	if not done then
		return nil, "no answer"
	end
	if not ok then
		return nil, tostring(res)
	end
	return res
end
-- A reply counts as success when it is true or a table with ok = true.
local function succeeded(res)
	return res == true or (type(res) == "table" and res.ok == true)
end
local function why(res, err)
	if type(res) == "table" then
		return tostring(res.reason or res.message or "refused")
	end
	return tostring(err or res)
end

local function get(key)
	local ok, v = pcall(M.DC.Get, key)
	return ok and v or nil
end
local function cash()
	return tonumber(get("Cash")) or 0
end
local function bagCount()
	local b = get("Backpack")
	return type(b) == "table" and #b or 0
end

local stats = { casts = 0, lucky = 0, refused = 0, sold = 0, bought = 0, last = "-", zone = "-", reps = 0, bonuses = 0 }

-- world ----------------------------------------------------------------------
local function root()
	local c = player.Character
	local h = c and c:FindFirstChildOfClass("Humanoid")
	local r = c and c:FindFirstChild("HumanoidRootPart")
	if r and h and h.Health > 0 then
		return r
	end
	return nil
end

-- The client's own dock test (CastController), which is also the server's.
local function onDock(p)
	return math.abs(p.X) <= M.Game.LANE_HALF_WIDTH - 2 and p.Z <= 9.5 and p.Z >= M.Game.DOCK_Z - 1 and p.Y < 9 and p.Y > -1
end

-- A CFrame jump over 5 studs is reverted; a glide is not. Velocity zeroed so gravity can't drag the line.
local function glideTo(pos)
	local r = root()
	if not r then
		return false
	end
	local from = r.Position
	local total = (pos - from).Magnitude
	local done = 0
	while done < total do
		local dt = RunService.Heartbeat:Wait()
		r = root()
		if not r then
			return false
		end
		done = math.min(total, done + GLIDE_SPEED * dt)
		r.CFrame = CFrame.new(from:Lerp(pos, total > 0 and done / total or 1))
		r.AssemblyLinearVelocity = Vector3.zero
	end
	task.wait(DOCK_SETTLE)
	r = root()
	return r ~= nil and (r.Position - pos).Magnitude < 6
end

local function closeAim()
	pcall(M.CC.Exit) -- the dock opens the game's aim screen (WalkSpeed 0) and our remote cast never closes it
end

-- The training circle on your own plot; the client's start check is within 4.3 studs flat, 12 up/down.
local function circlePos()
	local plots = workspace:FindFirstChild("World") and workspace.World:FindFirstChild("Plots")
	local plot = plots and plots:FindFirstChild("Plot" .. tostring(player:GetAttribute("PlotId")))
	local spot = plot and plot:FindFirstChild("TrainingSpot")
	if not spot then
		return nil
	end
	local c = spot:FindFirstChild("Center")
	local p = c and c.Position or spot:GetPivot().Position
	return Vector3.new(p.X, p.Y + 3, p.Z)
end
local function inCircle(p, c)
	return Vector2.new(p.X - c.X, p.Z - c.Z).Magnitude <= 4 and math.abs(p.Y - c.Y) < 10
end

-- fish -----------------------------------------------------------------------
local on = {}
local conns = {}
local running = true

-- Backpack -> uids to sell, names to keep. A fish whose config has `endgame` is rebirth material.
local function splitBag(bag, byId)
	local sell, keep = {}, {}
	for _, f in ipairs(type(bag) == "table" and bag or {}) do
		local def = byId[f.id]
		if def and (tonumber(def.endgame) or 0) > 0 then
			table.insert(keep, tostring(def.name or f.id))
		else
			table.insert(sell, f.uid)
		end
	end
	return sell, keep
end
do
	local byId = { tidefather = { name = "The Tidefather", endgame = 1 }, cod = { name = "Cod" } }
	local s, k = splitBag({ { uid = 1, id = "cod" }, { uid = 2, id = "tidefather" }, { uid = 3, id = "nope" } }, byId)
	assert(#s == 2 and s[1] == 1 and s[2] == 3 and #k == 1 and k[1] == "The Tidefather", "splitBag")
end

local function manage()
	step("fish", "equip best")
	local eb, ebErr = invoke(R.EquipBest)
	if not succeeded(eb) then
		first("equip best refused", why(eb, ebErr))
	end
	if bagCount() == 0 then
		return
	end
	local before = cash()
	local sell, keep = splitBag(get("Backpack"), M.Fish.ById)
	if #keep == 0 then
		step("fish", "sell all")
		local n = bagCount()
		local s, sErr = invoke(R.SellAll)
		if succeeded(s) then
			stats.sold += n
			say(("sold %d fish (+%s)"):format(n, fmt(cash() - before)))
		else
			say("sell all refused: " .. why(s, sErr))
		end
		return
	end
	first("rebirth fish kept", table.concat(keep, ", "))
	local n = 0
	for _, uid in ipairs(sell) do
		step("fish", "sell " .. tostring(uid))
		local s, sErr = invoke(R.SellFish, uid)
		if succeeded(s) then
			n += 1
		else
			say(("sell fish %s refused: %s"):format(tostring(uid), why(s, sErr)))
		end
	end
	stats.sold += n
	say(("sold %d fish (+%s), kept %s for rebirth"):format(n, fmt(cash() - before), table.concat(keep, ", ")))
end

local sinceManage = 0
local function castOnce()
	local r = root()
	if not r then
		step("fish", "no character")
		task.wait(1)
		return
	end
	if not onDock(r.Position) then
		step("fish", "glide to dock")
		say("gliding to the dock")
		if not glideTo(DOCK_POS) then
			local p = root() and root().Position
			say("glide did not land on the dock (at " .. tostring(p) .. ")")
			task.wait(2)
			return
		end
	end
	local useLucky = on.lucky and (tonumber(get("LuckyCasts")) or 0) > 0
	step("fish", "cast")
	local res, err = invoke(R.Cast, METER, useLucky)
	closeAim()
	if type(res) == "table" and res.ok then
		stats.casts += 1
		if res.lucky then
			stats.lucky += 1
		end
		stats.zone = tostring(res.zoneIndex or "-")
		stats.last = ("%s %s"):format(tostring(res.rarity or "?"), tostring(res.name or res.fishId or "?"))
		say(("%s%s, zone %s, power %s"):format(res.lucky and "LUCKY " or "", stats.last, stats.zone, fmt(res.power)))
		sinceManage += 1
		if on.sell and (sinceManage >= MANAGE_EVERY or bagCount() >= BAG_HIGH) then
			sinceManage = 0
			manage()
		end
		step("fish", "cooldown")
		task.wait(CAST_GAP)
	else
		stats.refused += 1
		local reason = why(res, err)
		if reason == "Too fast" then
			task.wait(TOO_FAST_WAIT)
		else
			say("cast refused: " .. reason)
			if bagCount() >= M.Game.BACKPACK_LIMIT and on.sell then
				manage()
			end
			task.wait(1)
		end
	end
end

-- train ----------------------------------------------------------------------
local training = false -- the server's last TrainState
local trainAsked = 0
local function trainTick()
	local c = circlePos()
	local r = root()
	if not c or not r then
		step("fish", "no circle / character")
		task.wait(1)
		return
	end
	if not inCircle(r.Position, c) then
		step("fish", "glide to circle")
		say("gliding to the training circle")
		if not glideTo(c) then
			say("glide did not land in the circle (at " .. tostring(root() and root().Position) .. ")")
			task.wait(2)
			return
		end
	end
	if not training and os.clock() - trainAsked > TRAIN_RETRY then
		trainAsked = os.clock()
		step("fish", "train start")
		R.Train:FireServer(true)
	end
	step("fish", "training")
	task.wait(0.25)
end

local function stopTraining()
	if training or trainAsked > 0 then
		trainAsked = 0
		pcall(R.Train.FireServer, R.Train, false)
	end
end

table.insert(
	conns,
	R.TrainState.OnClientEvent:Connect(function(state)
		training = state == true
	end)
)
table.insert(
	conns,
	R.TrainRep.OnClientEvent:Connect(function()
		stats.reps += 1
	end)
)
-- The 2x offer only comes while training; the button just fires TrainBonus, so press it for you.
table.insert(
	conns,
	R.TrainBonus.OnClientEvent:Connect(function(kind)
		if kind == "offer" and on.train and training then
			task.delay(BONUS_DELAY, function()
				pcall(R.TrainBonus.FireServer, R.TrainBonus)
			end)
		elseif kind == "active" then
			stats.bonuses += 1
			say("2x training bonus active")
		end
	end)
)

-- worker ---------------------------------------------------------------------
-- One thread owns the character. Both on: castFor seconds on the dock, then trainFor in the circle.
local castFor, trainFor = CAST_FOR, TRAIN_FOR
local phase, phaseEnds = "train", 0 -- flips to "cast" on the first pass
local mode = "off"

local function pickMode(now)
	if on.cast and on.train then
		if now >= phaseEnds then
			phase = phase == "cast" and "train" or "cast"
			phaseEnds = now + (phase == "cast" and castFor or trainFor)
		end
		return phase
	end
	return on.cast and "cast" or on.train and "train" or "off"
end

task.spawn(function()
	while running do
		local m = pickMode(os.clock())
		if m ~= mode then
			if mode == "train" then
				stopTraining()
			end
			mode = m
			if m ~= "off" then
				say("now " .. (m == "cast" and "casting" or "training"))
			end
		end
		if m == "cast" then
			castOnce()
		elseif m == "train" then
			trainTick()
		else
			step("fish", "off")
			task.wait(0.3)
		end
	end
	stopTraining()
end)

-- spend ----------------------------------------------------------------------
local parked = {} -- kind -> os.clock() before which a refused buy is not retried

local function buy(kind, remote, label, ...)
	if (parked[kind] or 0) > os.clock() then
		return false
	end
	local res, err = invoke(remote, ...)
	if succeeded(res) then
		stats.bought += 1
		say("bought " .. label)
		return true
	end
	parked[kind] = os.clock() + SPEND_BACKOFF
	say(("%s refused (%s): waiting %ds"):format(label, why(res, err), SPEND_BACKOFF))
	return false
end

-- The highest-order entry in `list` that is affordable and above the equipped one. Owned but not equipped
-- (bought earlier, or a better one from a gift) comes back too: it only needs an equip.
local function bestTier(list, equippedId, owned, money)
	local eqOrder = 0
	for _, d in ipairs(list) do
		if d.id == equippedId then
			eqOrder = d.order or 0
		end
	end
	local best
	for _, d in ipairs(list) do
		local mine = (owned and owned[d.id]) or (tonumber(d.price) or 0) <= 0
		if (d.order or 0) > eqOrder and (mine or (tonumber(d.price) or math.huge) <= money) then
			if not best or (d.order or 0) > (best.order or 0) then
				best = d
			end
		end
	end
	return best, best and ((owned and owned[best.id]) or (tonumber(best.price) or 0) <= 0)
end
do
	local L = { { id = "a", order = 1, price = 0 }, { id = "b", order = 2, price = 10 }, { id = "c", order = 3, price = 100 } }
	assert(bestTier(L, "a", {}, 50).id == "b", "bestTier affordable")
	assert(bestTier(L, "b", {}, 50) == nil, "bestTier none above")
	local b, owned = bestTier(L, "a", { c = true }, 0)
	assert(b.id == "c" and owned, "bestTier owned")
end

local function spendPass()
	if on.capacity then
		local lvl = tonumber(get("CapacityLevel")) or 1
		local price = M.Game.CAPACITY_PRICES[lvl]
		if price and cash() >= price then
			step("light", "capacity " .. lvl)
			buy("capacity", R.UpgradeCapacity, ("capacity level %d (%s)"):format(lvl + 1, fmt(price)))
		end
	end
	if on.gear then
		local rod, rodOwned = bestTier(M.Rods.List, get("EquippedRod"), get("RodsOwned"), cash())
		if rod then
			step("light", "rod " .. rod.id)
			if rodOwned then
				buy("rod", R.EquipRod, "equip " .. tostring(rod.name), rod.id)
			else
				buy("rod", R.BuyRod, ("%s (%s)"):format(tostring(rod.name), fmt(rod.price)), rod.id)
			end
		end
		local bait, baitOwned = bestTier(M.Baits.List, get("EquippedBait"), get("BaitsOwned"), cash())
		if bait then
			step("light", "bait " .. bait.id)
			if baitOwned then
				first("bait equip", bait.id)
				buy("bait", R.EquipBait, "equip " .. tostring(bait.name), bait.id)
			else
				buy("bait", R.BuyBait, ("%s (%s)"):format(tostring(bait.name), fmt(bait.price)), bait.id)
			end
		end
		local nextDb = M.Dumbbells.List[(tonumber(get("DumbbellTier")) or 0) + 1]
		if nextDb and cash() >= (tonumber(nextDb.price) or math.huge) then
			step("light", "dumbbell " .. nextDb.id)
			buy("dumbbell", R.BuyDumbbell, ("%s (%s)"):format(tostring(nextDb.name), fmt(nextDb.price)))
		end
	end
end

-- claims ---------------------------------------------------------------------
local claimed = { index = {}, gift = {} }
local freeFishTried = false
local nextDaily = 0

local function indexCount()
	local idx = get("Index")
	local n = 0
	if type(idx) == "table" then
		for k in pairs(idx) do
			if k ~= "_" then
				n += 1
			end
		end
	end
	return n
end

local function claimPass()
	local have = indexCount()
	for i, row in ipairs(M.Progression.IndexRewards or {}) do
		if not claimed.index[i] and (tonumber(row.at) or math.huge) <= have then
			step("light", "index reward " .. i)
			local res, err = invoke(R.ClaimIndexReward, i)
			local w = why(res, err)
			if succeeded(res) then
				claimed.index[i] = true
				say("index reward " .. i .. ": " .. tostring(type(res) == "table" and res.text or "claimed"))
			elseif w:lower():find("already") or w:lower():find("claimed") then
				claimed.index[i] = true
			else
				first("index reward refused", i, w)
			end
			task.wait(0.3)
		end
	end
	-- gifts unlock in order of playtime: walk forward past the opened ones, stop at the first not ready
	for i = 1, #(M.Progression.Gifts or {}) do
		if not claimed.gift[i] then
			step("light", "gift " .. i)
			local res, err = invoke(R.ClaimGift, i)
			local w = why(res, err)
			if succeeded(res) then
				claimed.gift[i] = true
				say("playtime gift " .. i .. " opened")
			elseif w:lower():find("already") then
				claimed.gift[i] = true
			else
				first("gift not ready", i, w)
				break
			end
			task.wait(0.3)
		end
	end
	if os.clock() >= nextDaily then
		nextDaily = os.clock() + DAILY_EVERY
		step("light", "daily")
		local res = invoke(R.ClaimDaily)
		if succeeded(res) then
			say("daily login claimed")
		end
	end
	if not freeFishTried and get("FreeFishClaimed") == false then
		freeFishTried = true
		step("light", "free fish")
		local res, err = invoke(R.ClaimFreeFish)
		say("free fish: " .. (succeeded(res) and "claimed" or why(res, err)))
	end
end

-- rebirth --------------------------------------------------------------------
-- The game's own test (ProgressionUI ownsFish): the needed fish in the backpack or on the plot.
local function ownsFish(id)
	for _, key in ipairs({ "Backpack", "Placed" }) do
		local list = get(key)
		for _, f in ipairs(type(list) == "table" and list or {}) do
			if f.id == id then
				return true
			end
		end
	end
	return false
end
local function nextRebirth()
	return M.Progression.Rebirths[(tonumber(get("Rebirths")) or 0) + 1]
end
local function rebirthName()
	local nxt = nextRebirth()
	local def = nxt and M.Fish.ById[nxt.need]
	return nxt and tostring(def and def.name or nxt.need) or "max"
end

local rebirthAt = 0
local function rebirthPass()
	local nxt = nextRebirth()
	if not nxt or os.clock() < rebirthAt or not ownsFish(nxt.need) then
		return
	end
	local n = (tonumber(get("Rebirths")) or 0) + 1
	step("light", "rebirth " .. n)
	first("rebirth", n, nxt.need)
	local res, err = invoke(R.Rebirth)
	if succeeded(res) then
		table.clear(parked) -- prices start over with the cash
		say(("REBIRTH %d done with %s: x%s cash / luck / strength"):format(n, tostring(nxt.need), tostring(nxt.cash)))
	else
		rebirthAt = os.clock() + REBIRTH_BACKOFF
		say(("rebirth %d refused (%s): waiting %ds"):format(n, why(res, err), REBIRTH_BACKOFF))
	end
end

-- light ----------------------------------------------------------------------
-- Things the server takes from anywhere: no character, so they run beside the cast loop.
task.spawn(function()
	local nextSpend, nextClaim, nextReb = 0, 0, 0
	while running do
		local now = os.clock()
		step("light", "tick")
		if on.rebirth and now >= nextReb then
			nextReb = now + REBIRTH_EVERY
			rebirthPass()
		end
		if (on.capacity or on.gear) and now >= nextSpend then
			nextSpend = now + SPEND_EVERY
			spendPass()
		end
		if on.claims and now >= nextClaim then
			nextClaim = now + CLAIM_EVERY
			claimPass()
		end
		task.wait(0.5)
	end
end)

-- watchdog -------------------------------------------------------------------
task.spawn(function()
	local told = {}
	while running do
		for loop, c in pairs(crumbs) do
			local age = os.clock() - c.at
			if age > STUCK_AFTER and told[loop] ~= c.at and c.mark ~= "off" then
				told[loop] = c.at
				warn(("[castfish] %s stuck %ds at: %s"):format(loop, math.floor(age), c.mark))
			end
		end
		task.wait(5)
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Cast for Fish", statusBar = true })
if not Window then
	running = false
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "fish")
local Core = Tab:AddLeftGroupbox("Fishing", "anchor")
local Spend = Tab:AddRightGroupbox("Spending", "trending-up")
local Extra = Tab:AddRightGroupbox("Extras", "gift")

local function flag(key)
	return function(state)
		on[key] = state == true
	end
end

Core:AddToggle("Cast", {
	Text = "自动抛竿",
	Tooltip = "滑到码头，然后每 2.05 秒通过远程完美抛竿（无计量、无过场）",
	Default = false,
	Callback = flag("cast"),
})
Core:AddToggle("Train", {
	Text = "自动训练",
	Tooltip = "在地块圆圈训练并点 x2 加成。同时开启自动抛竿时二者轮流",
	Default = false,
	Callback = flag("train"),
})
local function seconds(apply)
	return function(text)
		local v = tonumber(text)
		if v and v >= 5 then
			apply(v)
		end
	end
end
Core:AddInput("CastFor", {
	Text = "抛竿（秒，两者开启时）",
	Default = tostring(CAST_FOR),
	Numeric = true,
	Finished = true,
	Callback = seconds(function(v)
		castFor = v
	end),
})
Core:AddInput("TrainFor", {
	Text = "训练（秒，两者开启时）",
	Default = tostring(TRAIN_FOR),
	Numeric = true,
	Finished = true,
	Callback = seconds(function(v)
		trainFor = v
	end),
})
Core:AddToggle("Sell", {
	Text = "装备最佳 + 出售其余",
	Tooltip = "每 5 次抛竿：装备最佳用最佳鱼填满地块，然后全部出售卖背包",
	Default = false,
	Callback = flag("sell"),
})
Core:AddToggle("Lucky", {
	Text = "使用幸运抛竿",
	Tooltip = "有幸运抛竿时使用（100x 幸运）。关闭则保留",
	Default = false,
	Callback = flag("lucky"),
})
Spend:AddToggle("Capacity", {
	Text = "自动升级容量",
	Tooltip = "每级 +2 地块槽位，现金足够立即购买（任意位置生效）",
	Default = false,
	Callback = flag("capacity"),
})
Spend:AddToggle("Gear", {
	Text = "自动购买鱼竿 / 鱼饵 / 哑铃",
	Tooltip = "购买能支付的最佳鱼竿和鱼饵（跳过等级并装备）以及下一哑铃。哑铃提高抛竿经验",
	Default = false,
	Callback = flag("gear"),
})
Spend:AddToggle("Rebirth", {
	Text = "自动重生",
	Tooltip = "持有它需要的鱼（背包或地块）时立刻重生。清空现金、鱼和装备；x2 现金、幸运、力量",
	Default = false,
	Callback = flag("rebirth"),
})
Extra:AddToggle("Claims", {
	Text = "自动领取免费奖励",
	Tooltip = "图鉴奖励、时长礼物、每日登录、免费鱼",
	Default = false,
	Callback = flag("claims"),
})

local note = "idle"
local nextStrip = 0
table.insert(
	conns,
	RunService.Heartbeat:Connect(function()
		if pending.now then
			note, pending.now = pending.now, nil
		end
		local now = os.clock()
		if now < nextStrip then
			return
		end
		nextStrip = now + 0.5
		pcall(Window.SetStatus, Window, {
			{ "Cash", fmt(cash()) },
			{ "Income", fmt(player:GetAttribute("IncomePerSecond")) .. "/s" },
			{ "Power", fmt(get("CastPower")) },
			{ "Zone", stats.zone },
			{ "Mode", mode == "off" and "off" or mode .. (on.cast and on.train and (" %ds"):format(math.max(0, phaseEnds - now)) or "") },
			{ "Casts", ("%d (%d lucky)"):format(stats.casts, stats.lucky) },
			{ "Reps", ("%d (%d x2)"):format(stats.reps, stats.bonuses) },
			{ "Lucky left", tostring(get("LuckyCasts") or 0) },
			{ "Rebirth", ("%d, next needs %s"):format(tonumber(get("Rebirths")) or 0, rebirthName()) },
			{ "Bag", ("%d/%d"):format(bagCount(), M.Game.BACKPACK_LIMIT) },
			{ "Now", note },
		})
	end)
)

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

Window:AddSettingsTab("CastForFish", {})

-- The game's AntiAfk asks the server to rejoin you after 18 idle minutes; a click on Idled resets the clock.
local VirtualUser = game:GetService("VirtualUser")
table.insert(
	conns,
	player.Idled:Connect(function()
		pcall(function()
			VirtualUser:CaptureController()
			VirtualUser:ClickButton2(Vector2.new())
		end)
	end)
)

-- close ----------------------------------------------------------------------
local function stopAll()
	for k in pairs(on) do
		on[k] = false
	end
	running = false
	stopTraining()
	closeAim()
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().castFishStop = nil
end)

getgenv().castFishStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().castFishStop = nil
end
