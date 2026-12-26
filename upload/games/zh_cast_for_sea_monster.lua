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

--[[ Cast for Sea Monster -- remote casts from the ledge, bar training, best fish on display, upgrades (92217196997060)

     CAST     : glides you to 6 studs behind the lobby ledge (where the game's LEAVE button drops you), then
                Throw(20) + CatchFish(true) 1.05s later, every 2.55s, straight through the remotes. The server
                rolls the fish on Throw; CatchFish banks it. No meter, no reel minigame, no flight. Standing ON
                the ledge opens the game's throw meter (camera locked, and a granted Secret Cast pops its slot
                machine and throws by itself, racing ours); behind it, the server still takes the throw and
                the client opens nothing. A catch under ~1.0s after the throw LOSES the fish (the server
                answers "time 0" and drops the pending one), so the delay is a floor, not a tuning knob.
                Casting pays no Power: only the fish (income on display, cash on sale).
     SECRET   : when the server grants a Secret Cast (SecretCastReady), SecretCastRoll() first: the server
                rolls rarity / size / mutation (the slots are only the reveal) and the next Throw lands it
                (2026-11-29: roll {3, 5, 5, "Mythic"} -> Gigantic Rainbow Mythic Lionfish, Secret = true).
                A free grant is always rolled. "Use Secret Casts" also spends your 777 baits
                (SecretCastBaits): ArmSecret(true) -> SecretCastReady, the bait goes on the throw
                (3 -> 2; {4, 3, 2, "Secret"} -> Huge Emerald Secret, 1 in 5128).
     LUCKY    : "Use Lucky Casts" spends your rainbow carrots (LuckBoostThrows): ArmLuck(true), then
                Throw(20, true); the reply says Boosted, and the server disarms after one throw
                (2026-11-29: 1 in 2857 Large Ruby, control throw 1 in 1). Both toggles off = kept, and an
                arm the script made is given back (ArmLuck / ArmSecret false) when they switch off.
     TRAIN    : glides to your base's pull-up bar. Standing there is the whole protocol (the server starts
                Training by itself), plus TrainTap for the x2 rep the server allows about every 2s.
                Measured 2026-11-29 at bar 3: 18 Power/s. Training anchors you to the bar, so with CAST on
                too the two take turns: "Train for" seconds at the bar, "Cast for" seconds on the ledge.
     ZONE     : Power alone picks the zone (FishConfig.ZoneRequirement, x rod Mult). Zone 3 opened before any
                zone-2 species was caught, so the 5-species unlock is not enforced. Remotes.ThrowPower(n) is
                the game's "Lands in" slider: it caps the Power a throw uses (nil = all), so any zone from 1
                up to your reach can be aimed at (2026-11-29: cap 2.0e9 of 2.0e21 -> zone 13.8). The throw
                bar barely moves it (22.30 at bar 0, 22.65 at bar 20); a lower owned rod does (Rod N <=
                RodMax is a free equip) but only down to ~18.8. The client's ZoneFloat reads ~1.07 high.
     TITAN    : Titan Event (every 40 min for 10, FishRainConfig): titans spawn in workspace TitanZone_<Id>,
                RainEvtNowCap_<Id> of them, RainEvtNow_<Id> already caught server-wide. A titan is a roll on
                a normal throw that lands in its zone (OneIn 2500..40000 x TitanRamp, which is 0 for the
                first 15% of the event). The toggle aims at the highest titan zone you reach with titans
                left, calibrating the cap from the server's ZoneFloat replies, and puts the cap back after.
                No 777 is armed on a titan throw (its roll would replace the titan's); a free Secret Cast
                grant is still taken, and lands at full power whatever the cap.
                2026-11-29 run: first capped throw 21.77, then 21.50 every throw (target Spineshell, zone 21).
     SELL     : EquipBest fills the aquarium with your best fish, then SellAll sells the rest of the bag
                (limit 200). Both work from anywhere. Displayed fish are never sold.
     BUY      : four toggles, one buy per pass, the cheapest affordable among those on: next bar level
                (ShopUpgradeBar, more Power per rep), the best rod you can afford (Rod N, tiers can be
                skipped, x Power), the best food (BuyFood, tiers can be skipped; food decides which fish
                rank a zone can give you), +1 aquarium slot (UpgradeBase, the aquarium's NextCost).
                All from anywhere.
     INDEX    : ClaimIndexAll every minute, and the one-time free fish.

     Movement (measured 2026-11-29): hops kept to 40 studs (80 reverted), glide held to 3000 studs/s, so
     the one trip (bar <-> cast spot, ~70 studs) is a glide at 600. At higher bar levels the server moves
     you into the bar's stance as training starts (10 studs off TrainBarPos), so arrival is judged by the
     Training attribute, not distance.

     Probed and dead (do not re-probe):
       Throw from the bar / the plot  "far" (the cast spot 6 studs behind the ledge is accepted)
       Throw bar above 20             clamped server-side, the reply says Bar = 20
       Throw 1.1s after a catch       "wait" (cooldown 2.5s from the throw, FishConfig.Throw.COOLDOWN)
       CatchFish before ~1.0s         "time 0", and the fish is gone ("no pending" after)
       Throw while training           "far": training holds you at the bar, a glide is pulled back
       TrainTap spam                  one x2 per ~2s however fast it is sent (12 vs 10 XP/s)
       SecretCastRoll called again    same roll every time (3 calls, one armed cast): no free re-roll
     Not wired: buying carrots / 777s and the slot re-roll upgrades (Robux), eggs (Robux / events),
       AutoCatch (gamepass), group reward (needs group 826958107 joined), codes (none in the
       client), Admin / FishSide / EventAdmin remotes (server checks IsAdmin), treadmill and barn shop cards
       (a reskinned kit's leftovers, no live state), hotbar / hold / gift.

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().castSeaStop() ]]

-- config ---------------------------------------------------------------------
local BAR = 20 -- the server clamps the throw bar to 20 (perfect)
local CATCH_DELAY = 1.05 -- throw -> CatchFish; under ~1.0 loses the fish, so keep the margin
local THROW_GAP = 2.55 -- throw to throw (server cooldown 2.5); raise if "wait" refusals show up
local WAIT_RETRY = 0.3 -- after a "wait" refusal, before the next try
local LEDGE_X = 0 -- X of the cast spot (the ledge's centre line)
local LEDGE_UP = 3 -- root height above the ledge top at the cast spot (standing on the floor behind it)
local LEDGE_BACK = 6 -- studs behind the throw zone, where LEAVE drops you; the server took throws there
local BAR_OFFSET = Vector3.new(0, -4, 1) -- root offset from TrainBarPos that started training
local GLIDE_SPEED = 600 -- studs/s (3000 held when measured); lower if the glide gets pulled back
local SETTLE = 0.4 -- after a glide, before the first call
local CAST_FOR = 30 -- default seconds of casting per cycle when Train is on too (panel box)
local TRAIN_FOR = 45 -- default seconds of training per cycle when Cast is on too (panel box)
local TAP_EVERY = 0.5 -- TrainTap while training; the server pays one x2 per ~2s
local TRAIN_START = 4 -- seconds at the bar without Training = true before gliding there again
local STOP_WAIT = 2 -- after StopTrain, how long to wait for the anchor to let go
local ARM_WAIT = 1.5 -- after ArmLuck / ArmSecret, how long to wait for the server's attribute
local MANAGE_EVERY = 5 -- casts between Equip Best + Sell All
local BAG_HIGH = 150 -- manage at once when the bag reaches this (limit 200)
local SPEND_EVERY = 2 -- seconds between buy passes (one buy per pass)
local SPEND_BACKOFF = 30 -- a buy that did not land is not retried for this long
local CLAIM_EVERY = 60
local INVOKE_TIMEOUT = 8 -- an InvokeServer that has not answered by now is abandoned
local STUCK_AFTER = 90 -- the watchdog prints a loop whose breadcrumb has not moved for this long

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().castSeaStop then
	getgenv().castSeaStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[castsea]", ...)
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
local okC, Cfg = pcall(function()
	return require(ReplicatedStorage:WaitForChild("FishConfig", 15))
end)
if not Remotes or not okC or type(Cfg) ~= "table" then
	warn("[castsea] the game's config did not load:", Cfg)
	return
end
local R = {}
for _, n in ipairs({ "Throw", "CatchFish", "Action", "TrainFx", "ShopUpgradeBar", "UpgradeBase", "ClaimIndexAll", "FreeItemRF", "SecretCastRoll", "ArmLuck", "ArmSecret", "ThrowPower" }) do
	R[n] = Remotes:WaitForChild(n, 15)
	if not R[n] then
		warn("[castsea] remote missing (game update?):", n)
		return
	end
end

local okRain, Rain = pcall(function()
	return require(ReplicatedStorage:WaitForChild("FishRainConfig", 15))
end)
if not okRain or type(Rain) ~= "table" then
	warn("[castsea] FishRainConfig did not load, titans off:", Rain)
	Rain = nil
end

local fishById = {}
for _, z in ipairs(Cfg.Zones or {}) do
	for _, f in ipairs(z.fish or {}) do
		fishById[f.Id] = f
	end
end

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

-- InvokeServer has no timeout; a handler that never answers would park the loop forever.
local function invoke(r, ...)
	local args, done, ok, a, b = table.pack(...), false, false, nil, nil
	task.spawn(function()
		ok, a, b = pcall(function()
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
		return nil, tostring(a)
	end
	return a, b
end

local function attr(k)
	return player:GetAttribute(k)
end
local function num(k)
	return tonumber(attr(k)) or 0
end
local function waitAttr(k, v, secs)
	local dl = os.clock() + secs
	while attr(k) ~= v and os.clock() < dl do
		task.wait(0.05)
	end
	return attr(k) == v
end

-- Off: give back an arm the script made but no throw used (ArmLuck / ArmSecret are server-kept toggles).
local function disarm()
	if attr("LuckArmed") == true then
		pcall(R.ArmLuck.FireServer, R.ArmLuck, false)
	end
	if attr("SecretCastArmed") == true then
		pcall(R.ArmSecret.FireServer, R.ArmSecret, false)
	end
end

local stats = { casts = 0, lost = 0, refused = 0, sold = 0, bought = 0, reps = 0, x2 = 0, last = "-", zone = "-", titans = 0, titan = "-" }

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

local function ledge()
	local lobby = workspace:FindFirstChild("FishMap") and workspace.FishMap:FindFirstChild("Lobby")
	return lobby and lobby:FindFirstChild("ThrowLedge")
end
-- Where the game's own LEAVE puts you: LEDGE_BACK studs behind the throw zone, off the ledge. The server
-- takes throws from here, and the client never opens its meter (or the Secret Cast slots) off the ledge.
local function castSpot()
	local L = ledge()
	local lobby = L and L.Parent
	local zone = lobby and lobby:FindFirstChild("ThrowZone") or L
	if not L or not zone then
		return nil
	end
	return Vector3.new(L.Position.X + LEDGE_X, L.Position.Y + L.Size.Y / 2 + LEDGE_UP, zone.Position.Z - zone.Size.Z / 2 - LEDGE_BACK)
end
local function barPos()
	local b = attr("TrainBarPos")
	return typeof(b) == "Vector3" and b + BAR_OFFSET or nil
end

-- A CFrame jump over 40 studs is reverted; a glide is not. Velocity zeroed so gravity can't drag the line.
local function glideTo(pos)
	local r = root()
	if not r then
		return false
	end
	r.Anchored = false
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
	task.wait(SETTLE)
	r = root()
	return r ~= nil and (r.Position - pos).Magnitude < 6
end

-- Standing on the ledge opens the game's own throw meter (camera locked, WalkSpeed 0), and our remote
-- throws never close it. While it is up, a granted Secret Cast also opens its slot machine and makes the
-- client throw by itself, racing ours. The LEAVE button's own handler is the client-only way out.
local function closeMeter()
	local gui = player:FindFirstChild("PlayerGui")
	local ft = gui and gui:FindFirstChild("FishThrow")
	local btn = ft and ft:FindFirstChild("LeaveBtn")
	local bar = ft and ft:FindFirstChild("Bar")
	if btn and ((btn:IsA("GuiObject") and btn.Visible) or (bar and bar:IsA("GuiObject") and bar.Visible)) then
		local ok = pcall(firesignal, btn.Activated)
		first("meter closed", ok)
		return true
	end
	return false
end

-- Training anchors you to the bar; nothing else can move you until the server lets go.
local function stopTraining()
	if attr("Training") ~= true then
		return
	end
	pcall(R.Action.FireServer, R.Action, "StopTrain")
	local dl = os.clock() + STOP_WAIT
	while attr("Training") == true and os.clock() < dl do
		task.wait(0.1)
	end
	if attr("Training") == true then
		first("training did not stop", STOP_WAIT)
	end
end

-- fish -----------------------------------------------------------------------
local on = {}
local conns = {}
local running = true

local function manage()
	step("fish", "equip best")
	R.Action:FireServer("EquipBest")
	task.wait(0.6)
	local n, before = num("FishCount"), num("Cash")
	step("fish", "sell all")
	R.Action:FireServer("SellAll")
	task.wait(0.6)
	local left = num("FishCount")
	if left < n then
		stats.sold += n - left
		say(("sold %d fish (+%s), %d on display"):format(n - left, fmt(num("Cash") - before), left))
	else
		first("sell all sold nothing", n, left)
	end
end

-- titan ----------------------------------------------------------------------
-- Remotes.ThrowPower(n) caps the Power a throw uses (nil = all of it), the game's own "Lands in" slider;
-- the zone follows the cap. The client's ZoneFloat reads ~1.07 zones high, so the aim is calibrated from
-- the server's ZoneFloat replies: points {log cap, zone}, interpolated, cleared when the rod changes.
local pts, ptsRod = {}, nil
local full = nil -- {ls, zf} of the last uncapped throw; floor(zf) is the farthest zone you reach
local aimed = false -- we set ThrowPowerSel, so we owe the reset to nil

local function samePts()
	if ptsRod ~= num("RodMult") then
		table.clear(pts)
		ptsRod, full = num("RodMult"), nil
	end
end

local function remember(sel, zf)
	samePts()
	if sel == nil then
		full = { ls = math.log(math.max(num("Power"), 2)), zf = zf }
		return
	end
	table.insert(pts, { ls = math.log(sel), zf = zf, sel = sel })
	if #pts > 40 then
		table.remove(pts, 1)
	end
end

-- The cap that should land in the middle of `zone`: the two known points either side, linear in log cap.
local function capFor(zone)
	samePts()
	local want = zone + 0.5
	-- a cap that already landed near the middle is reused as is: the replies repeat to 0.01, and
	-- interpolating between two hits either side of want would be a zero-width bracket
	local hit = nil
	for _, p in ipairs(pts) do
		if math.abs(p.zf - want) < 0.3 and (not hit or math.abs(p.zf - want) < math.abs(hit.zf - want)) then
			hit = p
		end
	end
	if hit then
		return hit.sel
	end
	local lo, hi = { ls = 0, zf = 1 }, full
	for _, p in ipairs(pts) do
		if p.zf <= want and p.zf > lo.zf then
			lo = p
		elseif p.zf > want and (not hi or p.zf < hi.zf) then
			hi = p
		end
	end
	if not hi or hi.zf <= want or hi.zf - lo.zf < 1e-6 then
		return nil
	end
	local ls = lo.ls + (want - lo.zf) * (hi.ls - lo.ls) / (hi.zf - lo.zf)
	return math.clamp(math.floor(math.exp(ls)), 1, math.max(math.floor(num("Power")), 1))
end

local function setCap(sel)
	if sel == nil and not aimed then
		return -- the user's own slider setting stays put
	end
	aimed = sel ~= nil
	if attr("ThrowPowerSel") ~= sel then
		R.ThrowPower:FireServer(sel)
		waitAttr("ThrowPowerSel", sel, ARM_WAIT)
	end
end

local function eventLive()
	return workspace:GetAttribute("EventActive") == true and workspace:GetServerTimeNow() < (tonumber(workspace:GetAttribute("EventEnd")) or 0)
end

local function clock(secs)
	secs = math.max(0, math.floor(secs))
	return ("%d:%02d"):format(secs // 60, secs % 60)
end

-- The highest zone you reach that still has a titan left this event; zone = nil while your reach is unknown
-- (one uncapped throw measures it). nil outside the event and in its quiet start (TitanRamp = 0: no rolls).
local function titanTarget()
	if not Rain then
		return nil
	end
	local now = workspace:GetServerTimeNow()
	if not eventLive() then
		stats.titan = "next in " .. clock((tonumber(workspace:GetAttribute("EventNextStart")) or now) - now)
		return nil
	end
	local okRamp, ramp = pcall(Rain.TitanRamp)
	if okRamp and ramp == 0 then
		stats.titan = "quiet start (no titans roll yet)"
		return nil
	end
	samePts()
	if not full then
		stats.titan = "measuring your reach"
		return { name = "reach" }
	end
	local reach, best = math.floor(full.zf), nil
	for _, f in ipairs(Rain.EventFish or {}) do
		local z = tonumber(workspace:GetAttribute("TitanZone_" .. f.Id))
		local left = (tonumber(workspace:GetAttribute("RainEvtNowCap_" .. f.Id)) or 0) - (tonumber(workspace:GetAttribute("RainEvtNow_" .. f.Id)) or 0)
		if z and left > 0 and z <= reach and (not best or z > best.zone) then
			best = { zone = z, name = f.Name, left = left }
		end
	end
	stats.titan = best and ("%s, zone %d (%d left)"):format(best.name, best.zone, best.left) or ("none left in zones 1-%d"):format(reach)
	return best
end

local sinceManage = 0
local function castOnce(aim)
	local r = root()
	if not r then
		step("fish", "no character")
		task.wait(1)
		return
	end
	local spot = castSpot()
	if not spot then
		step("fish", "no ledge")
		say("the throw ledge is not loaded")
		task.wait(2)
		return
	end
	if (r.Position - spot).Magnitude > 6 then
		stopTraining() -- training holds you at the bar (a script restart, or the user trained by hand)
		step("fish", "glide to cast spot")
		say("gliding to the cast spot")
		if not glideTo(spot) then
			say("glide did not land at the cast spot (at " .. tostring(root() and root().Position) .. ")")
			task.wait(2)
			return
		end
	end
	closeMeter() -- only if you walked onto the ledge yourself; LEAVE drops you on the cast spot
	-- 777 baits: ArmSecret(true) makes the server grant SecretCastReady; the bait goes on the throw
	-- not on a titan throw: the roll fixes the fish, so the 777 would spend the titan chance too
	if on.secret and not aim and attr("SecretCastReady") ~= true and num("SecretCastBaits") > 0 then
		step("fish", "arm secret")
		R.ArmSecret:FireServer(true)
		waitAttr("SecretCastReady", true, ARM_WAIT)
	end
	-- rainbow carrots: ArmLuck(true), then Throw(bar, true); the server disarms itself after one throw.
	-- Never on a secret throw: the roll already fixed that fish, so the carrot would likely be wasted.
	local secretThrow = attr("SecretCastReady") == true
	if on.lucky and not secretThrow and num("LuckBoostThrows") > 0 and attr("LuckArmed") ~= true then
		step("fish", "arm luck")
		R.ArmLuck:FireServer(true)
		waitAttr("LuckArmed", true, ARM_WAIT)
	end
	local useLucky = on.lucky and not secretThrow and attr("LuckArmed") == true
	if attr("SecretCastReady") == true then
		-- the game's slot machine calls this, then throws; the roll is server-side, the slots are a reveal
		step("fish", "secret roll")
		local roll, rErr = invoke(R.SecretCastRoll)
		say("SECRET CAST rolled: " .. (type(roll) == "table" and tostring(roll.Rarity or roll.rarity or roll[1] or "?") or tostring(rErr or roll)))
		first("secret roll reply", roll, rErr)
	end
	local cap = aim and capFor(aim) or nil
	step("fish", "set throw power")
	setCap(cap)
	local t0 = os.clock()
	step("fish", "throw")
	local res, err = invoke(R.Throw, BAR, useLucky)
	-- a secret throw lands at full power whatever the cap (2026-11-29: capped for 21.50, landed 22.52)
	if type(res) == "table" and tonumber(res.ZoneFloat) and not res.Secret then
		remember(cap, tonumber(res.ZoneFloat))
	end
	local titan = type(res) == "table" and Rain and Rain.EventById and Rain.EventById[res.Fish]
	if titan then
		say("TITAN on the line: " .. tostring(titan.Name))
	end
	if type(res) == "table" and res.Secret then
		first("secret throw reply", res.Fish, res.Zone, res.Size, res.Mutation)
	end
	local tag = type(res) == "table" and ((res.Secret and "SECRET " or "") .. (res.Boosted and "LUCKY " or "")) or ""
	if type(res) ~= "table" then
		stats.refused += 1
		local w = tostring(err or res)
		if w == "wait" then
			task.wait(WAIT_RETRY)
		elseif w == "far" then
			say("throw refused: too far from the ledge (at " .. tostring(r.Position) .. ")")
			task.wait(1)
		else
			say("throw refused: " .. w)
			if num("FishCount") >= (Cfg.INV_MAX or 200) and on.sell then
				manage()
			end
			task.wait(1)
		end
		return
	end
	stats.zone = ("%s (%.2f)"):format(tostring(res.Zone or "?"), tonumber(res.ZoneFloat) or 0)
	local def = fishById[res.Fish]
	local name = ("%s%s%s"):format(
		res.Size and (tostring(res.Size) .. " ") or "",
		type(res.Mutation) == "string" and res.Mutation ~= "" and (res.Mutation .. " ") or "",
		def and def.Name or tostring(res.Fish)
	)
	step("fish", "flight")
	task.wait(math.max(0, CATCH_DELAY - (os.clock() - t0)))
	step("fish", "catch")
	local c, cErr = invoke(R.CatchFish, true)
	if type(c) == "table" and c.Uid then
		stats.casts += 1
		if titan then
			stats.titans += 1
			name = "TITAN " .. tostring(titan.Name)
		end
		stats.last = ("%s %s"):format(def and def.Rarity or "?", name)
		say(("%s%s%s, zone %s"):format(tag, c.New and "NEW " or "", stats.last, stats.zone))
		sinceManage += 1
		if on.sell and (sinceManage >= MANAGE_EVERY or num("FishCount") >= BAG_HIGH) then
			sinceManage = 0
			manage()
		end
	else
		stats.lost += 1
		say(("catch refused (%s): lost %s"):format(tostring(type(c) == "table" and c.Err or cErr or c), name))
	end
	step("fish", "cooldown")
	task.wait(math.max(0, THROW_GAP - (os.clock() - t0)))
end

-- train ----------------------------------------------------------------------
local atBarSince = 0
local lastTap = 0
local function trainTick()
	local b = barPos()
	local r = root()
	if not b or not r then
		step("fish", "no bar / character")
		task.wait(1)
		return
	end
	if attr("Training") == true then
		atBarSince = 0
		if os.clock() - lastTap >= TAP_EVERY then
			lastTap = os.clock()
			R.Action:FireServer("TrainTap")
		end
		step("fish", "training")
		task.wait(0.1)
		return
	end
	if (r.Position - b).Magnitude > 4 or (atBarSince > 0 and os.clock() - atBarSince > TRAIN_START) then
		step("fish", "glide to bar")
		say("gliding to the pull-up bar")
		-- judged by Training, not distance: the server moves you into the bar's stance as it starts
		glideTo(b)
		if attr("Training") ~= true and atBarSince > 0 then
			say("no training after " .. TRAIN_START .. "s at the bar (at " .. tostring(root() and root().Position) .. "), retrying")
		end
		atBarSince = os.clock()
	elseif atBarSince == 0 then
		atBarSince = os.clock()
	end
	step("fish", "waiting for training")
	task.wait(0.2)
end

table.insert(
	conns,
	R.TrainFx.OnClientEvent:Connect(function(kind, _, doubled)
		if kind == "Rep" then
			stats.reps += 1
			if doubled then
				stats.x2 += 1
			end
		end
	end)
)

-- worker ---------------------------------------------------------------------
-- One thread owns the character. Both on: trainFor seconds at the bar, then castFor on the ledge.
local castFor, trainFor = CAST_FOR, TRAIN_FOR
local phase, phaseEnds = "cast", 0 -- flips to "train" on the first pass
local mode = "off"
local target = nil

local function pickMode(now)
	target = on.titan and titanTarget() or nil
	if target then
		return "titan" -- overrides the cast / train turns until the titans you reach are gone
	end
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
				step("fish", "stop training")
				stopTraining()
			end
			if mode == "titan" then
				step("fish", "throw power back to max")
				setCap(nil)
			end
			if m == "cast" and on.sell and sinceManage > 0 then
				sinceManage = 0
				manage()
			end
			mode = m
			if m ~= "off" then
				say("now " .. (m == "cast" and "casting" or m == "titan" and "hunting titans" or "training"))
			end
		end
		if m == "titan" then
			castOnce(target.zone)
		elseif m == "cast" then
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
local parked = {} -- kind -> os.clock() before which a buy that did not land is not retried

local function myAquarium()
	local bases = workspace:FindFirstChild("FishMap") and workspace.FishMap:FindFirstChild("Bases")
	local a = bases and bases:FindFirstChild("Aquarium" .. tostring(attr("BaseIndex")))
	if a and a:GetAttribute("Owner") == player.UserId then
		return a
	end
	for _, x in ipairs(bases and bases:GetChildren() or {}) do
		if x:GetAttribute("Owner") == player.UserId then
			return x
		end
	end
	return nil
end

local function barCost()
	local props = workspace:FindFirstChild("FishMap") and workspace.FishMap:FindFirstChild("BaseProps")
	local base = props and props:FindFirstChild("Base" .. tostring(attr("BaseIndex")))
	local pad = base and base:FindFirstChild("PullUpBar") and base.PullUpBar:FindFirstChild("UpgradePad")
	local c = pad and tonumber(pad:GetAttribute("Cost"))
	if c then
		return c
	end
	first("bar cost from config")
	return Cfg.BAR_PRICE and tonumber(Cfg.BAR_PRICE[num("BarLevel") + 1])
end

-- The best tier above `current` in `list` that is affordable or already owned (index <= owned).
local function bestTier(list, current, owned, money, priceOf)
	local best
	for i, d in ipairs(list) do
		if i > current and (i <= owned or (priceOf(d) or math.huge) <= money) then
			best = i
		end
	end
	return best
end
do
	local L = { { p = 10 }, { p = 100 }, { p = 1000 }, { p = 5 } }
	local p = function(d)
		return d.p
	end
	assert(bestTier(L, 1, 1, 150, p) == 4, "bestTier skips to the last affordable")
	assert(bestTier(L, 1, 3, 0, p) == 3, "bestTier owned")
	assert(bestTier(L, 4, 1, 1e9, p) == nil, "bestTier none above")
end

local function foodIndex(id)
	for i, f in ipairs(Cfg.Foods or {}) do
		if f.Id == id then
			return i
		end
	end
	return 0
end

-- Candidates this pass: {kind, label, price, fire, landed}
local function candidates(money)
	local list = {}
	local lvl = num("BarLevel")
	local bc = barCost()
	if bc and lvl < (Cfg.BAR_COUNT or math.huge) then
		table.insert(list, {
			kind = "bar",
			label = ("bar level %d"):format(lvl + 1),
			price = bc,
			fire = function()
				R.ShopUpgradeBar:FireServer()
			end,
			landed = function()
				return num("BarLevel") > lvl
			end,
		})
	end
	local rodTier = num("RodTier")
	local rod = bestTier(Cfg.Rods or {}, rodTier, num("RodMax"), money, function(d)
		return tonumber(d.Price)
	end)
	if rod then
		local d = Cfg.Rods[rod]
		table.insert(list, {
			kind = "rod",
			label = tostring(d.Name),
			price = rod <= num("RodMax") and 0 or tonumber(d.Price),
			fire = function()
				R.Action:FireServer("Rod", rod)
			end,
			landed = function()
				return num("RodTier") == rod
			end,
		})
	end
	local foodTier = foodIndex(attr("Food"))
	local food = bestTier(Cfg.Foods or {}, foodTier, 0, money, function(d)
		return tonumber(d.Price)
	end)
	if food then
		local d = Cfg.Foods[food]
		table.insert(list, {
			kind = "food",
			label = tostring(d.Name),
			price = tonumber(d.Price),
			fire = function()
				R.Action:FireServer("BuyFood", d.Id)
			end,
			landed = function()
				return attr("Food") == d.Id
			end,
		})
	end
	local aq = myAquarium()
	local nc = aq and tonumber(aq:GetAttribute("NextCost"))
	if nc and nc >= 0 then
		local slots = num("EquipSlots")
		table.insert(list, {
			kind = "slot",
			label = ("aquarium slot %d"):format(slots + 1),
			price = nc,
			fire = function()
				R.UpgradeBase:FireServer(attr("BaseIndex"))
			end,
			landed = function()
				return num("EquipSlots") > slots
			end,
		})
	end
	return list
end

local function spendPass()
	local money = num("Cash")
	local pick
	for _, c in ipairs(candidates(money)) do
		local wanted = on["buy_" .. c.kind] and (parked[c.kind] or 0) <= os.clock()
		if wanted and c.price and c.price <= money and (not pick or c.price < pick.price) then
			pick = c
		end
	end
	if not pick then
		return
	end
	step("light", "buy " .. pick.kind)
	pick.fire()
	local dl = os.clock() + 2
	while not pick.landed() and os.clock() < dl do
		task.wait(0.1)
	end
	if pick.landed() then
		stats.bought += 1
		say(("bought %s (%s)"):format(pick.label, fmt(pick.price)))
		if pick.kind == "slot" then
			R.Action:FireServer("EquipBest")
		end
	else
		parked[pick.kind] = os.clock() + SPEND_BACKOFF
		say(("%s (%s) did not land: waiting %ds"):format(pick.label, fmt(pick.price), SPEND_BACKOFF))
	end
end

-- claims ---------------------------------------------------------------------
local function claimPass()
	step("light", "index")
	local res, err = invoke(R.ClaimIndexAll)
	if res == nil then
		first("index claim failed", err)
	end
	if attr("FreeItemClaimed") == false then
		step("light", "free fish")
		local f = invoke(R.FreeItemRF, "claim")
		say("free fish: " .. (type(f) == "table" and f.claimed and tostring(f.name) or "not given"))
	end
end

-- light ----------------------------------------------------------------------
-- Things the server takes from anywhere: no character, so they run beside the cast loop.
task.spawn(function()
	local nextSpend, nextClaim = 0, 0
	while running do
		local now = os.clock()
		step("light", "tick")
		if (on.buy_bar or on.buy_rod or on.buy_food or on.buy_slot) and now >= nextSpend then
			nextSpend = now + SPEND_EVERY
			local ok, e = pcall(spendPass)
			if not ok then
				warn("[castsea] buy pass:", e)
			end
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
				warn(("[castsea] %s stuck %ds at: %s"):format(loop, math.floor(age), c.mark))
			end
		end
		task.wait(5)
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Cast for Sea Monster", statusBar = true })
if not Window then
	running = false
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "fish")
local Core = Tab:AddLeftGroupbox("Fishing", "anchor")
local Spend = Tab:AddRightGroupbox("Spending", "trending-up")

local function flag(key)
	return function(state)
		on[key] = state == true
	end
end

Core:AddToggle("Cast", {
	Text = "自动抛竿",
	Tooltip = "滑到平台，然后每 2.55 秒通过远程完美投掷+捕获（无小游戏）",
	Default = false,
	Callback = flag("cast"),
})
Core:AddToggle("Train", {
	Text = "自动训练",
	Tooltip = "在单杠训练并向 x2 次数点击。同时开启自动抛竿时二者轮流",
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
Core:AddToggle("Titans", {
	Text = "自动泰坦事件",
	Tooltip = "泰坦事件期间：降低投掷力量以落到你够得着且有泰坦的最远泰坦区，然后下一个。之后恢复到最大力量",
	Default = false,
	Callback = flag("titan"),
})
Core:AddToggle("Sell", {
	Text = "装备最佳 + 出售其余",
	Tooltip = "每 5 次抛竿：装备最佳用最佳鱼填满水族箱，然后全部出售卖掉背包其余",
	Default = false,
	Callback = flag("sell"),
})
local function useToggle(key)
	return function(state)
		on[key] = state == true
		if not on[key] then
			task.spawn(disarm) -- a carrot / 777 armed for a throw that will not come
		end
	end
end
Core:AddToggle("Lucky", {
	Text = "使用幸运抛竿（彩虹胡萝卜）",
	Tooltip = "有胡萝卜时每次投掷装一个（100x 幸运）。关闭则保留",
	Default = false,
	Callback = useToggle("lucky"),
})
Core:AddToggle("Secret", {
	Text = "使用秘密抛竿（777）",
	Tooltip = "每次投掷装一个 777：服务器掷稀有度、大小和突变，投掷落点。关闭则保留",
	Default = false,
	Callback = useToggle("secret"),
})
-- One buy per pass, the cheapest affordable among the switched-on kinds.
Spend:AddToggle("BuyBar", {
	Text = "自动升级杠铃",
	Tooltip = "现金足够时立刻购买下一级单杠：每次训练更多力量",
	Default = false,
	Callback = flag("buy_bar"),
})
Spend:AddToggle("BuyRod", {
	Text = "自动购买鱼竿",
	Tooltip = "你能支付的最佳鱼竿（跳过等级并装备）：乘以力量",
	Default = false,
	Callback = flag("buy_rod"),
})
Spend:AddToggle("BuyFood", {
	Text = "自动购买食物（鱼饵）",
	Tooltip = "你能支付的最佳食物（跳过等级）：决定每区域给鱼的排名",
	Default = false,
	Callback = flag("buy_food"),
})
Spend:AddToggle("BuySlot", {
	Text = "自动升级水族箱",
	Tooltip = "现金足够时立刻 +1 水族箱槽位（基础升级），然后装备最佳填满",
	Default = false,
	Callback = flag("buy_slot"),
})
Spend:AddToggle("Claims", {
	Text = "自动领取图鉴",
	Tooltip = "每分钟领取每个图鉴奖励，并领取一次免费鱼",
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
		local rod = Cfg.Rods and Cfg.Rods[num("RodTier")]
		local food = Cfg.Foods and Cfg.Foods[foodIndex(attr("Food"))]
		pcall(Window.SetStatus, Window, {
			{ "Cash", fmt(num("Cash")) },
			{ "Income", fmt(num("IncomePerSecond")) .. "/s" },
			{ "Power", fmt(num("Power")) },
			{ "Zone", stats.zone },
			{ "Mode", mode == "off" and "off" or mode .. (on.cast and on.train and (" %ds"):format(math.max(0, phaseEnds - now)) or "") },
			{ "Casts", ("%d (%d lost)"):format(stats.casts, stats.lost) },
			{ "Titans", ("%d caught, %s"):format(stats.titans, on.titan and stats.titan or "off") },
			{ "Reps", ("%d (%d x2)"):format(stats.reps, stats.x2) },
			{ "Bar", tostring(num("BarLevel")) },
			{ "Rod", rod and tostring(rod.Name) or "-" },
			{ "Food", food and tostring(food.Name) or "-" },
			{ "Slots", tostring(num("EquipSlots")) },
			{ "Bag", ("%d/%d"):format(num("FishCount"), Cfg.INV_MAX or 200) },
			{ "Carrots", tostring(num("LuckBoostThrows")) },
			{ "777", tostring(num("SecretCastBaits")) },
			{ "Now", note },
		})
	end)
)

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

Window:AddSettingsTab("CastForSeaMonster", {})

-- The game asks the server to rejoin you when idle (AfkRejoin); a click on Idled resets the clock.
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
	local armed = on.lucky or on.secret
	for k in pairs(on) do
		on[k] = false
	end
	if armed then
		task.spawn(disarm)
	end
	running = false
	if aimed then
		pcall(R.ThrowPower.FireServer, R.ThrowPower, nil) -- leave the throw at full power
	end
	task.spawn(stopTraining)
	pcall(closeMeter)
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().castSeaStop = nil
end)

getgenv().castSeaStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().castSeaStop = nil
end
