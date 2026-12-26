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

--[[ Chicken Farm -- eggs, cash, chickens, tiers, rebirth, claims (137233438285284)

     EGGS    : every egg is collected by id the moment it drops (Collect Egg; accepted from across the plot,
               probed at 58 studs). Separate toggles deposit them (Deposit Eggs) and empty the cash collector
               (Collect Cash). All remotes from where you stand: nothing walks. ~0.45 DDe/s steady at R19.
     DEPOSIT : a deposit pays eggs x your Deposit upgrade x the world Egg Multiplier
               (ReplicatedStorage.Values.EggMultiplier, 0.5x..1.5x, re-rolled on a countdown; a weekend
               "MaximizeEggMultiplier" event pins it at 1.5x). "Deposit at" holds eggs until the multiplier
               reaches the slider. Held eggs are kept by the server, never lost.
     BUY     : Buy Chickens with the largest amount you can pay for (1000 / 100 / 25 / 5 / 1). The server
               merges every 3 of a tier into 1 of the next by itself, so Merge Chickens is never needed.
               Buying pauses while a Buy Tier upgrade is waiting on cash, and once the rebirth price is
               within "Save for rebirth" minutes of income (Networth per second), so the cash can pile up.
               A cash target alone never trips: buying spends every coin the moment it lands.
     TIER    : Upgrade Buy Tier Level once you have the chickens and the cash (capped by rebirth: 38 at R19).
     PROCESS : Upgrade Process Level x10 whenever ten levels cost under PROCESS_SHARE of your cash.
     REBIRTH : Rebirth the moment cash covers Chickens.GetRebirthReq (x4 cash boost at R19 -> R20).
     OBBY    : Claim Obby with no obby run: x2 eggs for 5 min, every 15 min (Chickens.OBBY_COOLDOWN).
     CLAIMS  : one toggle each: playtime rewards as they come due, the next index reward, offline earnings.
     LUCKY   : lucky blocks dropped on your plot (or given by playtime): Collect Lucky Block, Open Lucky
               Block (cash), Claim Opened Chicken. A tier-t chicken counts 3^(t-1) toward TotalChickens, so a
               block is opened when its expected count per cash beats buying 1000 chickens, and chicken
               buying waits for it. Playtime block 19 (Ancient, tiers 42-45, 7.94 DDe) was ~3x buying.
     GEMS    : the cheapest ticked gem upgrade you can afford (Purchase Upgrade). Gems from diamond eggs
               stop at GemsCollected 500.

     Every number comes from Paper.Stats.GetValue (the game's own stat mirror), every price from the
     game's Chickens module, so a balance patch is picked up for free.

     Probed and dead (do not re-probe):
       Collect Egg on an id already collected, or a made-up id   ignored, no eggs
       Rebirth below the price           refused "You need $X more to afford this!"
       Admin Panel Access                false. Studio Test (EggBoost, MaxUpgrades, OldBuyTiers,
                                         RebirthCash, ResetUpgrades) is Studio only
     Not wired (Robux / ads): Prepare Skip Rebirth, Request Product Skip Upgrade, lucky block reroll,
       cash multipliers, Watch Ad / Claim Cash Rewards / Claimed Instant Process.
     Not wired (no use): Merge Chickens (Buy merges), Claim Group Reward (needs the Roblox group),
       Claim Quest / Claim Quest Bonus / Claim Streak (Tables.Quests.Enabled = false), Redeem Code (no code
       list in the client), Equip Tag (cosmetic), Claimed Offline Reward is the ad double of offline.

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().chickenFarmStop() ]]

-- config ---------------------------------------------------------------------
local DEPOSIT_EVERY = 2 -- seconds between deposits while eggs are held; the game's own pad allows one per 2s
local CASH_EVERY = 2 -- seconds between cash collects
local SWEEP_EVERY = 1 -- re-scan workspace.Eggs for eggs the ChildAdded hook missed (dropped before start)
local SPEND_GAP = 0.25 -- between spend calls; the game's own buy pad repeats at 0.15s
local SPEND_IDLE = 0.5 -- nothing to buy: look again after this
local PROCESS_SHARE = 0.01 -- buy Process x10 while it costs under this share of cash. Raise to process faster
local SAVE_DEFAULT = 10 -- chicken buying stops once the rebirth is this many minutes of income away; 0 never stops
local INCOME_WINDOW = 60 -- seconds of Networth growth the income rate is measured over (spending does not lower Networth). 10 read 30 DDe/s off one backlog deposit and flipped buying to saving
local DEPOSIT_AT_DEFAULT = 1.5 -- the world multiplier tops out at 1.5x
local CLAIM_EVERY = 10 -- seconds between claim passes (obby, index, offline)
local PLAYTIME_EVERY = 30 -- the playtime list is a server call: ask this often
local INDEX_BACKOFF = 120 -- an index reward the server refused ("Discover 1 more") is asked again after this
local LUCKY_EVERY = 1
local GEM_EVERY = 2
local BUY_AMOUNTS = { 1000, 100, 25, 5, 1 } -- the pads' amounts; 1000 is the 100 pad's big mode
local GEM_DEFAULT = { -- ticked to start: the ones that raise egg income
	DepositMultiUpgrade = true,
	EggValueUpgrade = true,
	GoldenChanceUpgrade = true,
	DiamondChanceUpgrade = true,
	VoidChanceUpgrade = true,
}

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().chickenFarmStop then
	getgenv().chickenFarmStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[chickenfarm]", ...)
end

-- The strip is drained from a Heartbeat: a loop thread that writes to the window throws
-- "lacking capability Plugin" after its first task.wait.
local pending, lastSaid = {}, nil
local function say(msg, quiet)
	pending.now = msg
	if not quiet and msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

-- game -----------------------------------------------------------------------
local ok, Paper, Chickens, PlaytimeRewards, IndexRewards = pcall(function()
	return require(ReplicatedStorage.Paper),
		require(ReplicatedStorage.Modules.Shared.Chickens),
		require(ReplicatedStorage.Tables.PlaytimeRewards),
		require(ReplicatedStorage.Tables.IndexRewards)
end)
if not ok then
	warn("[chickenfarm] the game's modules did not load:", Paper)
	return
end
local Values = ReplicatedStorage:WaitForChild("Values", 15)
local EggMult = Values and Values:FindFirstChild("EggMultiplier")
local EggsFolder = workspace:WaitForChild("Eggs", 15)
if not EggsFolder then
	warn("[chickenfarm] workspace.Eggs never showed up")
	return
end

local function stat(key)
	local good, v = pcall(Paper.Stats.GetValue, key)
	return good and v or nil
end
local function num(key)
	return tonumber(stat(key)) or 0
end
-- (ok, message) as the game's dispatcher returns them; a throw reads as a refusal with its text
local function invoke(cmd, ...)
	local good, a, b = pcall(Paper.Network.InvokeServer, cmd, ...)
	if not good then
		return false, tostring(a)
	end
	return a, b
end
local function fire(cmd, ...)
	pcall(Paper.Network.FireServer, cmd, ...)
end
local function fmt(n)
	local good, s = pcall(Paper.Number.format, n)
	return good and s or tostring(n)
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

-- largest pad amount whose price fits the cash, or nil
local function bestAmount(cash, priceOf)
	for _, n in ipairs(BUY_AMOUNTS) do
		if priceOf(n) <= cash then
			return n
		end
	end
	return nil
end
assert(bestAmount(250, function(n)
	return n * 2
end) == 100, "bestAmount picks the largest that fits")
assert(bestAmount(1, function(n)
	return n * 2
end) == nil, "bestAmount nil when nothing fits")

local stats = { eggs = 0, deposits = 0, bought = 0, tiers = 0, process = 0, rebirths = 0, claims = 0, blocks = 0, gems = 0 }

-- loops ----------------------------------------------------------------------
-- One generation counter per loop: switching off bumps it, so a sleeping lap ends on its own and a quick
-- off/on never runs two copies.
local setters = {}
local function loop(name, every, body)
	local gen = 0
	local function set(on)
		gen += 1
		local mine = gen
		if not on then
			return
		end
		task.spawn(function()
			while gen == mine do
				local good, waitFor = pcall(body)
				if not good then
					warn("[chickenfarm]", name, waitFor)
				end
				task.wait(good and tonumber(waitFor) or every)
			end
		end)
	end
	setters[#setters + 1] = set
	return set
end

-- farm -----------------------------------------------------------------------
local depositAt = DEPOSIT_AT_DEFAULT

local function grabEgg(e)
	if e:GetAttribute("Tier") and not e:GetAttribute("LuckyBlock") then
		fire("Collect Egg", e.Name)
		stats.eggs += 1
		e:Destroy() -- what the game's own CollectEgg does; a leftover would be fired again by the sweep
	end
end

local sweep = loop("sweep", SWEEP_EVERY, function()
	for _, e in ipairs(EggsFolder:GetChildren()) do
		grabEgg(e)
	end
end)

local deposit = loop("deposit", DEPOSIT_EVERY, function()
	if num("Eggs") <= 0 then
		return
	end
	local m = EggMult and EggMult.Value or 1
	if m < depositAt - 0.001 then
		say(("holding %s eggs: multiplier %.2fx < %.2fx"):format(fmt(num("Eggs")), m, depositAt), true)
		return
	end
	local good, msg = invoke("Deposit Eggs")
	if good then
		stats.deposits += 1
		say(tostring(msg or "deposited"), stats.deposits % 20 ~= 1)
	else
		say("deposit refused: " .. tostring(msg))
	end
end)

local cash = loop("cash", CASH_EVERY, function()
	if num("CashCollect") > 0 then
		invoke("Collect Cash")
	end
end)

local eggCon
local function setEggs(on)
	if eggCon then
		eggCon:Disconnect()
		eggCon = nil
	end
	if on then
		eggCon = EggsFolder.ChildAdded:Connect(grabEgg) -- the game names and tags the egg before parenting it
	end
	sweep(on)
	say(on and "collecting eggs" or "egg collect off")
end

-- spend ----------------------------------------------------------------------
-- One loop for every cash spend, so the order holds: rebirth, then the buy tier, then process, then
-- chickens with whatever is left. Two loops would race for the same cash.
local buyOn, tierOn, processOn, rebirthOn, luckyOn = false, false, false, false, false
local Luckyblocks = require(ReplicatedStorage.Tables.Luckyblocks)

-- A tier-t chicken counts 3^(t-1) toward TotalChickens (probed: 1000 tier 36 = +1000 * 3^35, one lucky
-- tier 36 = +3^35), and TotalChickens is what the next buy tier asks for. So value = that count per cash.
local function chickenWorth(tier)
	return 3 ^ (tier - 1)
end
local function blockValue(block, cost)
	local b = Luckyblocks.Blocks[block]
	if not b or not cost or cost <= 0 then
		return 0
	end
	local worth = 0
	for tier, pct in pairs(b.Chances) do
		worth += chickenWorth(tier) * pct / 100
	end
	return worth / cost
end
assert(blockValue(-1, 5) == 0, "unknown block is worth nothing")
local saveMinutes = SAVE_DEFAULT
local saving = false -- last save decision, so the switch is logged once

-- income = Networth growth per second. Buying does not lower Networth, collecting raises it.
local rate, lastNw, lastNwAt = nil, nil, 0
local function sampleIncome()
	local now, nw = os.clock(), num("Networth")
	if now - lastNwAt < INCOME_WINDOW then
		return
	end
	if lastNw and nw >= lastNw then -- a rebirth can drop it: keep the old rate
		rate = (nw - lastNw) / (now - lastNwAt)
	end
	lastNw, lastNwAt = nw, now
end

-- save when the rebirth is within `minutes` of income, counting the cash already held
local function shouldSave(req, cashNow, income, minutes)
	if not req or minutes <= 0 or not income or income <= 0 then
		return false
	end
	return (req - cashNow) / income <= minutes * 60
end
assert(shouldSave(1000, 0, 2, 10) and not shouldSave(1000, 0, 1, 10), "within 10 min at 2/s, not at 1/s")
assert(not shouldSave(nil, 0, 2, 10) and not shouldSave(1000, 0, nil, 10) and not shouldSave(1000, 0, 2, 0), "no req/rate/off")

local function spendOnce()
	local cashNow, reb = num("Cash"), num("Rebirth")
	local req = Chickens.GetRebirthReq(reb + 1)
	if rebirthOn and req and cashNow >= req then
		local good, msg = invoke("Rebirth")
		if good then
			stats.rebirths += 1
			say(("rebirth %d -> %d"):format(reb, reb + 1))
		else
			say("rebirth refused: " .. tostring(msg))
		end
		return true
	end

	local tierWait = false
	if tierOn then
		local bt = num("BuyTierLevel")
		local cost = Chickens.GetUpgTierCost(bt)
		if cost and bt < Chickens.GetBuyTierCap(reb) and num("TotalChickens") >= Chickens.GetUpgTierReq(bt) then
			if cashNow >= cost then
				local good, msg = invoke("Upgrade Buy Tier Level")
				if good then
					stats.tiers += 1
					say(("buy tier %d -> %d for %s"):format(bt, bt + 1, fmt(cost)))
				else
					say("buy tier refused: " .. tostring(msg))
				end
				return true
			end
			tierWait = true -- the chickens are there, the cash is not: buying chickens would eat it
		end
	end

	-- an equipped lucky block that beats buying per cash is opened first, saved for if short;
	-- one that doesn't is left alone (opening it would only cost chickens)
	local blockWait = false
	local eq = luckyOn and num("EquippedLuckyBlock") or 0
	if eq ~= 0 and num("AwardedChicken") == 0 then
		local cost = Chickens.GetLuckyBlockCost(num("TotalChickens"), eq)
		local bt = num("BuyTierLevel")
		local buyValue = 1000 * chickenWorth(bt) / Chickens.GetBulkBuyCost(num("TotalChickens"), bt, 1000)
		if stat("IsCurrentLuckyBlockFree") or blockValue(eq, cost) >= buyValue then
			if stat("IsCurrentLuckyBlockFree") or cashNow >= cost then
				local good, msg = invoke("Open Lucky Block")
				if good then
					say(("opened lucky block %d for %s"):format(eq, fmt(cost)))
				else
					say("lucky block refused: " .. tostring(msg))
				end
				return true
			end
			blockWait = true
		end
	end

	if processOn then
		local pl = num("ProcessingLevel")
		if reb >= Chickens.ProcessBulkRebirth and Chickens.GetProcessBulkCost(pl, Chickens.ProcessBulkLevels) <= cashNow * PROCESS_SHARE then
			if invoke("Upgrade Process Level x10") then
				stats.process += Chickens.ProcessBulkLevels
				return true
			end
		elseif Chickens.GetProcessCost(pl) <= cashNow * PROCESS_SHARE then
			if invoke("Upgrade Process Level") then
				stats.process += 1
				return true
			end
		end
	end

	if buyOn and blockWait then
		say("saving for the lucky block", true)
	elseif buyOn and not tierWait then
		local save = rebirthOn and shouldSave(req, cashNow, rate, saveMinutes)
		if save ~= saving then
			saving = save
			log(save and ("saving for rebirth %s at %s/s"):format(fmt(req), fmt(rate or 0)) or "buying chickens")
		end
		if save then
			say(("saving for rebirth: %s / %s"):format(fmt(cashNow), fmt(req)), true)
			return false
		end
		local tc, bt = num("TotalChickens"), num("BuyTierLevel")
		local n = bestAmount(cashNow, function(k)
			return Chickens.GetBulkBuyCost(tc, bt, k)
		end)
		if n then
			local good, msg = invoke("Buy Chickens", n)
			if good then
				stats.bought += n
				return true
			end
			say("buy refused: " .. tostring(msg))
		end
	elseif buyOn and tierWait then
		say("saving for the next buy tier", true)
	end
	return false
end

local spend = loop("spend", SPEND_IDLE, function()
	return spendOnce() and SPEND_GAP or SPEND_IDLE
end)
local function refreshSpend()
	spend(buyOn or tierOn or processOn or rebirthOn or luckyOn)
end

-- gems -----------------------------------------------------------------------
local gemOn = {}
local gems = loop("gems", GEM_EVERY, function()
	local have = num("Gems")
	local best, bestCost
	for name in pairs(gemOn) do
		local cost = Chickens.GetUpgradeCost(name, num(name))
		if cost and cost <= have and (not bestCost or cost < bestCost) then
			best, bestCost = name, cost
		end
	end
	if best then
		local lv = num(best)
		local good, msg = invoke("Purchase Upgrade", best)
		if good then
			stats.gems += 1
			say(("gem upgrade %s -> %d"):format(best, lv + 1)) -- the stat replicates a beat after the reply
			return 0.3
		end
		say(("gem upgrade %s refused: %s"):format(best, tostring(msg)))
	end
	return GEM_EVERY
end)

-- lucky blocks ---------------------------------------------------------------
-- Collect and claim here; opening spends cash, so it lives in spendOnce.
local lucky = loop("lucky", LUCKY_EVERY, function()
	if num("AwardedChicken") ~= 0 then
		local tier = num("AwardedChicken")
		fire("Claim Opened Chicken")
		stats.blocks += 1
		say(("lucky block: claimed a tier %d chicken"):format(tier))
		return 1
	end
	if num("EquippedLuckyBlock") ~= 0 then
		return LUCKY_EVERY -- ponytail: unprobed whether a second Collect replaces the held block; wait for the open
	end
	for _, e in ipairs(EggsFolder:GetChildren()) do
		if e:GetAttribute("LuckyBlock") then
			if invoke("Collect Lucky Block", e.Name) then
				e:Destroy()
			end
			break
		end
	end
	return LUCKY_EVERY
end)

-- claims ---------------------------------------------------------------------
local obbyOn, playtimeOn, indexOn, offlineOn = false, false, false, false
local nextPlaytime, nextIndex = 0, 0

local function claimPlaytime()
	local good, v = invoke("Get Playtime Rewards")
	if not good or type(v) ~= "table" or type(v.Claimed) ~= "table" then
		return
	end
	local done = {}
	for _, i in ipairs(v.Claimed) do
		done[i] = true
	end
	for i, r in ipairs(PlaytimeRewards.Rewards) do
		if not done[i] and r.Time <= (v.Elapsed or 0) then
			local got, msg = invoke("Claim Playtime Reward", i)
			if got then
				stats.claims += 1
				say(("playtime %d: %s"):format(i, tostring(msg)))
			end
		end
	end
end

local claims = loop("claims", CLAIM_EVERY, function()
	if obbyOn and Paper.Misc.GetUnixTime() - num("LastObbyClaim") >= (Chickens.OBBY_COOLDOWN or 900) then
		local good, msg = invoke("Claim Obby")
		if good then
			stats.claims += 1
			say("obby: " .. tostring(msg))
		end
	end
	local now = os.clock()
	if playtimeOn and now >= nextPlaytime then
		nextPlaytime = now + PLAYTIME_EVERY
		claimPlaytime()
	end
	local nextReward = indexOn and IndexRewards.GetNext(stat("IndexRewardsClaimed") or {})
	if nextReward and now >= nextIndex then
		local good, msg = invoke("Claim Index Reward", nextReward)
		if good then
			stats.claims += 1
			say("index: " .. tostring(msg))
		else
			nextIndex = now + INDEX_BACKOFF -- "Discover N more chickens first!"
		end
	end
	if offlineOn and num("OfflineEarnings") > 0 then
		local good, amount = invoke("Claim Offline Earnings")
		if good then
			stats.claims += 1
			say("offline eggs: " .. fmt(tonumber(amount) or 0))
		end
	end
end)
local function refreshClaims()
	claims(obbyOn or playtimeOn or indexOn or offlineOn)
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Chicken Farm", statusBar = true })
if not Window then
	return
end

local Main = Window:AddTab("Farm", "egg")
local Farm = Main:AddLeftGroupbox("Eggs", "egg")
local Spend = Main:AddRightGroupbox("Spend", "coins")
local Extra = Window:AddTab("Extras", "gift")
local Claims = Extra:AddLeftGroupbox("Claims", "gift")
local Side = Extra:AddRightGroupbox("Lucky blocks and gems", "gem")

Farm:AddToggle("Eggs", {
	Text = "自动收集蛋",
	Tooltip = "通过远程在蛋掉落的瞬间收集每个蛋：你可以站在地块任意位置",
	Default = false,
	Callback = setEggs,
})
Farm:AddToggle("Deposit", {
	Text = "自动存入蛋",
	Tooltip = "世界倍率达到下方滑块后，每隔几秒存入持有的蛋",
	Default = false,
	Callback = deposit,
})
Farm:AddToggle("Cash", {
	Text = "自动收钱",
	Tooltip = "每隔几秒清空现金收集器",
	Default = false,
	Callback = cash,
})
Farm:AddSlider("DepositAt", {
	Text = "倍率处存入",
	Tooltip = "持有蛋直到世界蛋倍率（存入处标志，0.5x 到 1.5x）至少达到此值。持有的蛋保留。0.5 则每次都存",
	Default = DEPOSIT_AT_DEFAULT,
	Min = 0.5,
	Max = 1.5,
	Rounding = 2,
	Suffix = "x",
	Callback = function(v)
		depositAt = tonumber(v) or DEPOSIT_AT_DEFAULT
	end,
})

Spend:AddToggle("Buy", {
	Text = "自动购买鸡",
	Tooltip = "购买你能支付的最大数量（1000/100/25/5/1）；服务器会合并。购买等级升级缺现金时暂停，并且（开启自动重生时）重生距离存钱所需收入分钟数足够时暂停",
	Default = false,
	Callback = function(state)
		buyOn = state
		refreshSpend()
	end,
})
Spend:AddInput("SaveMinutes", {
	Text = "为重生存钱（收入分钟数）",
	Tooltip = "开启自动重生时，一旦收入能在此分钟数内支付下一次重生就停止买鸡，让现金堆积。更高 = 更早重生、先少养鸡。0 则一直买",
	Default = tostring(SAVE_DEFAULT),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		saveMinutes = math.max(tonumber(text) or SAVE_DEFAULT, 0)
	end,
})
Spend:AddToggle("Tier", {
	Text = "自动购买等级",
	Tooltip = "有鸡和现金后升级购买等级（受重生上限）。升级缺现金时买鸡等待",
	Default = false,
	Callback = function(state)
		tierOn = state
		refreshSpend()
	end,
})
Spend:AddToggle("Process", {
	Text = "自动处理升级",
	Tooltip = "处理等级解锁后 x10，且价格低于现金 1% 时购买",
	Default = false,
	Callback = function(state)
		processOn = state
		refreshSpend()
	end,
})
Spend:AddToggle("Rebirth", {
	Text = "自动重生",
	Tooltip = "现金足够支付价格的瞬间重生，与重生按钮同样的调用",
	Default = false,
	Callback = function(state)
		rebirthOn = state
		refreshSpend()
	end,
})

Claims:AddToggle("Obby", {
	Text = "自动跑障碍 x2 蛋",
	Tooltip = "无需跑障碍即可领取奖励：每 15 分钟获得 5 分钟 x2 蛋",
	Default = false,
	Callback = function(state)
		obbyOn = state
		refreshClaims()
	end,
})
Claims:AddToggle("Playtime", {
	Text = "自动领取时长奖励",
	Tooltip = "领取到期的每个时长奖励（蛋、现金、鸡、幸运方块）",
	Default = false,
	Callback = function(state)
		playtimeOn = state
		refreshClaims()
	end,
})
Claims:AddToggle("Index", {
	Text = "自动领取图鉴奖励",
	Tooltip = "发现足够鸡后领取下一个图鉴奖励",
	Default = false,
	Callback = function(state)
		indexOn = state
		refreshClaims()
	end,
})
Claims:AddToggle("Offline", {
	Text = "自动离线收益",
	Tooltip = "游戏有离线收益时领取",
	Default = false,
	Callback = function(state)
		offlineOn = state
		refreshClaims()
	end,
})

Side:AddToggle("Lucky", {
	Text = "自动幸运方块",
	Tooltip = "收集掉在地块上的幸运方块，打开它们并领取鸡。一个每现金给鸡比购买更多的方块会优先打开（买鸡等它）；更差的保持关闭",
	Default = false,
	Callback = function(state)
		luckyOn = state
		lucky(state)
		refreshSpend()
	end,
})
Side:AddToggle("Gems", {
	Text = "自动宝石升级",
	Tooltip = "用宝石能支付的最便宜已勾选升级，一次一个",
	Default = false,
	Callback = gems,
})
local gemValues, gemDefault = {}, {}
for _, name in ipairs(Chickens.GetUpgradeNames()) do
	gemValues[#gemValues + 1] = name
	if GEM_DEFAULT[name] then
		gemDefault[#gemDefault + 1] = name
		gemOn[name] = true -- Default does not fire the callback, so arm by hand
	end
end
table.sort(gemValues)
Side:AddDropdown("GemUpgrades", {
	Text = "要购买的宝石升级",
	Tooltip = "最便宜的已勾选优先。默认是提高蛋收益的那些",
	Values = gemValues,
	Default = gemDefault,
	Multi = true,
	Callback = function(picked)
		table.clear(gemOn)
		for name in pairs(ticked(picked)) do
			gemOn[name] = true
		end
	end,
})

-- status strip ---------------------------------------------------------------
local conns = {}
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
		sampleIncome()
		local reb = num("Rebirth")
		local req = Chickens.GetRebirthReq(reb + 1)
		pcall(Window.SetStatus, Window, {
			{ "Cash", fmt(num("Cash")) },
			{ "Income", rate and (fmt(rate) .. "/s") or "-" },
			{ "Eggs", ("%s @ %.2fx"):format(fmt(num("Eggs")), EggMult and EggMult.Value or 1) },
			{ "Rebirth", req and ("%d, %d%%"):format(reb, math.floor(math.min(num("Cash") / req, 1) * 100)) or (reb .. " max") },
			{ "Tier", ("%d/%d"):format(num("BuyTierLevel"), Chickens.GetBuyTierCap(reb)) },
			{ "Eggs got", stats.eggs },
			{ "Bought", fmt(stats.bought) },
			{ "Now", note },
		})
	end)
)

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("ChickenFarm", {})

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
	if eggCon then
		eggCon:Disconnect()
		eggCon = nil
	end
	buyOn, tierOn, processOn, rebirthOn, luckyOn = false, false, false, false, false
	obbyOn, playtimeOn, indexOn, offlineOn = false, false, false, false
	for _, set in ipairs(setters) do
		set(false)
	end
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().chickenFarmStop = nil
end)

getgenv().chickenFarmStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().chickenFarmStop = nil
end
