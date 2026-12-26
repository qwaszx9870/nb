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

--[[ Chop a Tree -- trees, treasure, sell (110730550789828)

     FARM : sends the game's own "tree killed" remote on your swing beat, loots every
            treasure the server drops back, and deposits the moment the carry is full.
            You don't move and no tree on the map changes.

            Chopping is simulated on your client: HP, swings and reach all live in
            TreeChopSystem, and the server only ever hears ChopTreeHit({zone, ...}, seq),
            one zone index per tree that died. Probed: a spaced fake kill pays wood and
            rolls a drop, ten in one frame pay once. LootTreasure takes a dropId and no
            position ("ok" from 200 studs, "full" at the cap), and EndChopRun alone moves
            the carry into your stock -- so "go home" is one remote, not a walk.

            Zone "Auto" scores every Treezone of the world you're in (TreeZonesData's
            bounds: 1-13, 14-26, 27-39) by wood per swing, and waits ceil(HP / Strength)
            swings before reporting each kill -- a real player's pace, so a zone you can't
            one-shot is still farmable. "All unlocked worlds" widens that to world 2/3 by
            the zone2Unlocked/zone3Unlocked flags, untested against the server. A zone that pays no wood for a while gets a run re-entry first (hop
            past the StartLine), then gets benched for the session and Auto steps down.
     TRAIN: SwingReward:FireServer() on a beat -- the same call a click sends. The game's
            own click handler caps you at 0.06s, so that's the default; the console reports
            how many the server acknowledges (AxeStrengthSync) per second, which is the only
            honest measure of whether going faster buys anything. The Auto Clicker gamepass
            remote (SetAutoClicker) is deliberately not wired: without the pass it's a popup.
     AURA : SpinAura:InvokeServer(nil) until the roll is at least the picked rarity, then
            equips it and switches itself off. Calling the remote directly skips the whole
            cinematic -- the animation is AurasMenu's, run after the reply, not the server's.
            A roll the server holds as pendingSwap is answered with ChooseRolledAura:
            "equip" on a hit, "keep" otherwise. Spends Wins (AurasData.spinCost: 100K, more
            once Zone2/3 is unlocked); stops on "broke". The "lucky" spin is not wired --
            its rerolls are a paid currency.
     SELL : SellTreasure(nil) -- the Sell All button, which works from anywhere. "Sell x2"
            is Robux and deliberately not wired.

     RightControl rolls it up to a bare Zegion pill, RightAlt hides it outright.
     Stop: getgenv().chopTreeStop() ]]

-- config ---------------------------------------------------------------------
local MIN_GAP = 0.15 -- floor under the swing beat. Raise it if kills stop paying wood at high SwingSpeedMult
local SEQ_BASE = 1e6 -- our ChopTreeHit seq starts here, far above the game's own counter, so the two never collide
local STALL_TIME = 10 -- seconds with no wood (and at least 3 kills sent) before we act. Raise if AxeDataSync lags
local MAX_HITS = 100 -- zones needing more swings per kill than this are ignored: they pay too slowly and stall slowly
local LOOT_TIMEOUT = 5 -- InvokeServer has no timeout of its own; a parked loot would park the farm
local DEPOSIT_WAIT = 3 -- how long to wait for carried to hit 0 after EndChopRun
local QUEUE_CAP = 60 -- drops kept waiting while a deposit is in flight; oldest go first
local TRAIN_GAP = 0.06 -- the game's own click debounce. Lower it only if the acks/s in the console climb with it
local SPIN_GAP = 0.35 -- the game's own retry after a "busy"; raise if busy replies keep coming
local SELL_GAP = 3 -- Sell All beat. It's one call for everything, no reason to spam it
local RUN_IN = 12 -- studs past the StartLine to land when (re-)entering a run
local LIFT = 4

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().chopTreeStop then
	getgenv().chopTreeStop() -- re-running must not stack a second panel/loop
end

local ChopTreeHit = RS:WaitForChild("ChopTreeHit", 10)
local LootTreasure = RS:WaitForChild("LootTreasure", 10)
local EndChopRun = RS:WaitForChild("EndChopRun", 10)
local SellTreasure = RS:WaitForChild("SellTreasure", 10)
local SwingReward = RS:WaitForChild("SwingReward", 10)
local SpinAura = RS:WaitForChild("SpinAura", 10)
local ChooseRolledAura = RS:WaitForChild("ChooseRolledAura", 10)
local AurasData = require(RS.Shared:WaitForChild("AurasData"))
-- ponytail: copy of AurasData's private rank table (not exported); a new rarity needs a line here
local RARITIES = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic", "Secret" }
local ZonesData = require(RS:WaitForChild("Shared"):WaitForChild("TreeZonesData"))

-- world ----------------------------------------------------------------------
local mirror = { wood = 0, carried = 0, max = 0, stock = 0, world2 = false, world3 = false }
local drops = {} -- dropIds the server rolled for us, oldest first
local conns = {}

table.insert(conns, RS:WaitForChild("AxeDataSync").OnClientEvent:Connect(function(d)
	if type(d) ~= "table" then
		return
	end
	if type(d.wood) == "number" then
		mirror.wood = d.wood
	end
	-- same flags AurasMenu reads for spin cost; nil means "not in this sync", not "locked"
	if d.zone2Unlocked ~= nil then
		mirror.world2 = d.zone2Unlocked == true
	end
	if d.zone3Unlocked ~= nil then
		mirror.world3 = d.zone3Unlocked == true
	end
	if type(d.treasureCarried) == "table" then
		mirror.carried = #d.treasureCarried
	end
	if type(d.treasureMax) == "number" and d.treasureMax > 0 then
		mirror.max = d.treasureMax
	end
	if type(d.treasureStock) == "table" then
		local n = 0
		for _, c in d.treasureStock do
			n += tonumber(c) or 0
		end
		mirror.stock = n
	end
end))

-- Every drop, including the ones the game's own swings earn: looting those too is free.
table.insert(conns, RS:WaitForChild("TreasureDrop").OnClientEvent:Connect(function(_, list)
	if type(list) ~= "table" then
		return
	end
	for _, v in list do
		if type(v) == "table" and v.dropId then
			table.insert(drops, v.dropId)
		end
	end
	while #drops > QUEUE_CAP do
		table.remove(drops, 1)
	end
end))

local trainAcks = 0 -- one per swing the server actually paid Strength for
table.insert(conns, RS:WaitForChild("AxeStrengthSync").OnClientEvent:Connect(function()
	trainAcks += 1
end))

-- The game's own list (TrainingSystem.lua), so the panel reads the same as the HUD.
local SUFFIX = { "", "K", "M", "B", "T", "Qa", "Qn", "Sx", "Sp", "Oc", "No", "Dc", "Ud", "Dd", "Td", "Qad", "Qid", "Sxd", "Spd" }
local function short(n)
	n = tonumber(n) or 0
	local i = 1
	while math.abs(n) >= 1000 and i < #SUFFIX do
		n /= 1000
		i += 1
	end
	return i == 1 and tostring(math.floor(n)) or ("%.2f%s"):format(n, SUFFIX[i])
end
assert(short(999) == "999" and short(1500) == "1.50K" and short(4.5e25) == "45.00Sp")

local function strength()
	local ls = player:FindFirstChild("leaderstats")
	local s = ls and ls:FindFirstChild("Strength")
	return s and tonumber(s.Value) or 0
end

-- Treezone indices this map actually has. Folders/parts named TreezoneN sit directly under
-- each ZoneN, and a container replicates even when its trees haven't streamed in.
local function presentZones()
	local set, list = {}, {}
	for _, zone in workspace:GetChildren() do
		if zone.Name:match("^Zone%d+$") then
			for _, c in zone:GetChildren() do
				local i = ZonesData.zoneIndexFromName(c.Name)
				if i and not set[i] then
					set[i] = true
					table.insert(list, i)
				end
			end
		end
	end
	table.sort(list)
	return list
end

local benched = {} -- zone index -> true once it stalled through a re-entry

local function nearestStartLine()
	local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if not hrp then
		return nil, nil
	end
	local best, bestD
	for _, zone in workspace:GetChildren() do
		local line = zone.Name:match("^Zone%d+$") and zone:FindFirstChild("StartLine")
		if line and line:IsA("BasePart") then
			local d = (line.Position - hrp.Position).Magnitude
			if not bestD or d < bestD then
				best, bestD = line, d
			end
		end
	end
	return best, hrp
end

-- Treezones of the world you're standing in, from TreeZonesData's own bounds. Not from the
-- TreezoneN marker parts: those are BaseParts and stream out, which hid every zone past
-- the ones near you (Auto sat on 8 with Strength for 11). The part scan is the fallback.
local WORLDS = {
	{ 1, ZonesData.ZONE_COUNT },
	{ ZonesData.ZONE_COUNT + 1, ZonesData.ZONE2_LAST },
	{ ZonesData.ZONE2_LAST + 1, ZonesData.MAX_ZONE },
}

local function worldZones(scope)
	local worlds = {}
	if scope == "All unlocked worlds" then
		worlds = { WORLDS[1] }
		if mirror.world2 then
			table.insert(worlds, WORLDS[2])
		end
		if mirror.world3 then
			table.insert(worlds, WORLDS[3])
		end
	else
		local line = nearestStartLine()
		local here = line and WORLDS[tonumber(line.Parent.Name:match("^Zone(%d+)$")) or 0]
		if not here then
			return presentZones()
		end
		worlds = { here }
	end
	local list = {}
	for _, b in worlds do
		for i = b[1], b[2] do
			table.insert(list, i)
		end
	end
	return list
end

local function swingGap()
	local mult = tonumber(player:GetAttribute("SwingSpeedMult")) or 1
	-- ponytail: the game's own swing cadence, fixed; walk it down if the server allows faster
	return math.max(MIN_GAP, ZonesData.TREE_SWING / (mult > 0 and mult or 1))
end

-- Swings a real player needs to fell one tree here: what we wait before reporting the kill.
local function hitsFor(z)
	local s = strength()
	return s > 0 and math.max(1, math.ceil(ZonesData.hpForZone(z) / s)) or math.huge
end
assert(math.ceil(1.7e11 / 14.19e9) == 12)

-- Best wood per second: woodForZone / swings (the swing gap is the same for every zone, so
-- it drops out). HP climbs ~5.5x a zone and wood far less, so in practice this lands on the
-- deepest one-swing zone -- but where nothing is one-swing (new world, low Strength) it
-- still finds the best multi-swing zone instead of giving up. Ties go deeper for the luck.
-- ponytail: ignores luckForZone (drop odds); weigh it in if treasure matters more than wood
local function autoZone(scope)
	local zones = worldZones(scope)
	local best, bestScore, blocked = nil, -1, {}
	for _, z in zones do
		local hits = hitsFor(z)
		if hits <= MAX_HITS then
			if benched[z] then
				table.insert(blocked, z)
			else
				local score = ZonesData.woodForZone(z) / hits
				if score >= bestScore then
					best, bestScore = z, score
				end
			end
		end
	end
	return best or zones[1] or 1, blocked
end

-- The game counts you "in a run" once you're >2 studs past the StartLine along its Z, and
-- fires EndChopRun when you walk back behind it. So a hop behind then in is a fresh run.
local function enterRun(fresh)
	local line, hrp = nearestStartLine()
	if not line then
		return
	end
	local z = line.CFrame:PointToObjectSpace(hrp.Position).Z
	if z > 2 and not fresh then
		return
	end
	if fresh then
		hrp.CFrame = line.CFrame * CFrame.new(0, LIFT, -8)
		task.wait(0.5)
	end
	hrp.CFrame = line.CFrame * CFrame.new(0, LIFT, RUN_IN)
	task.wait(0.5)
end

-- farm -----------------------------------------------------------------------
local pending -- status text; a resumed loop thread can't touch the panel, Heartbeat drains it
local function say(msg)
	pending = msg
	print("[chop] " .. msg)
end
local pendingZone -- same drain, own row: train chatter overwrites Status every 5s
local pendingAura
local function sayAura(msg)
	pendingAura = msg
	print("[chop] aura: " .. msg)
end

local picked = "Auto"
local scope = "This world"
local perHit = 1
local counts = { kills = 0, loots = 0, deposits = 0 }

local function deposit()
	EndChopRun:FireServer()
	local t0 = os.clock()
	repeat
		task.wait(0.1)
	until mirror.carried == 0 or os.clock() - t0 > DEPOSIT_WAIT
	counts.deposits += 1
end

local function invoke(remote, ...)
	local args = table.pack(...)
	local done, res
	task.spawn(function()
		local ok, r = pcall(function()
			return remote:InvokeServer(table.unpack(args, 1, args.n))
		end)
		done, res = true, ok and r or nil
	end)
	local t0 = os.clock()
	while not done and os.clock() - t0 < LOOT_TIMEOUT do
		task.wait()
	end
	return res
end

local function loot(id)
	return invoke(LootTreasure, id)
end

local function chopper(alive)
	local seq = SEQ_BASE
	local zone, shownKey, lastWood, reentered = nil, nil, mirror.wood, false
	local paidAt, sentSince = os.clock(), 0
	enterRun(false)
	while alive() do
		local want, blocked = tonumber(picked) or 1, {}
		if picked == "Auto" then
			want, blocked = autoZone(scope)
		end
		local hits = hitsFor(want)
		if want ~= zone then
			zone, reentered, paidAt, sentSince = want, false, os.clock(), 0
		end
		local key = ("%d:%s:%s"):format(zone, tostring(hits), table.concat(blocked, ","))
		if key ~= shownKey then -- re-announce when Strength drops the swing count, too
			shownKey = key
			pendingZone = ("Treezone%d%s -- HP %s  ·  %s swings/kill%s"):format(
				zone,
				picked == "Auto" and " (Auto)" or "",
				short(ZonesData.hpForZone(zone)),
				hits == math.huge and "?" or tostring(hits),
				#blocked > 0 and ("  ·  no pay (locked?): " .. table.concat(blocked, ", ")) or ""
			)
			say("chopping " .. pendingZone)
		end

		-- Wait out the swings a real player would need, THEN report the kill.
		-- In slices, so a toggle-off or a dropdown pick doesn't sit out a 100-swing wait.
		local wait = swingGap() * math.min(hits, MAX_HITS)
		local t0, was = os.clock(), picked
		while alive() and picked == was and os.clock() - t0 < wait do
			task.wait(math.min(0.25, wait - (os.clock() - t0)))
		end
		if not alive() then
			break
		elseif picked ~= was then
			continue
		end
		local hit = table.create(perHit, zone)
		seq += 1
		pcall(ChopTreeHit.FireServer, ChopTreeHit, hit, seq)
		counts.kills += perHit
		sentSince += 1

		if mirror.wood ~= lastWood then
			lastWood, reentered, paidAt, sentSince = mirror.wood, false, os.clock(), 0
		else
			-- By time, not by count: at 12 swings a kill, 12 dry kills was two minutes of nothing.
			if sentSince >= 3 and os.clock() - paidAt >= math.max(STALL_TIME, wait * 3) then
				paidAt, sentSince = os.clock(), 0
				if not reentered then
					reentered = true
					say(("no wood from Treezone%d, re-entering the run"):format(zone))
					enterRun(true)
				elseif picked == "Auto" then
					benched[zone] = true
					say(("Treezone%d still pays nothing, benched"):format(zone))
				else
					say(("Treezone%d pays nothing -- locked, or not your world"):format(zone))
				end
			end
		end
	end
	pendingZone = "not farming"
end

local function looter(alive)
	while alive() do
		local id = drops[1]
		if not id then
			task.wait(0.1)
			continue
		end
		if mirror.max > 0 and mirror.carried >= mirror.max then
			deposit() -- the mirror already says full: skip the refused call
		end
		local res = loot(id)
		if res == "full" then
			deposit()
			res = loot(id)
		end
		table.remove(drops, table.find(drops, id) or 1)
		if res == "ok" then
			counts.loots += 1
			if counts.loots % 10 == 0 then
				say(("looted %d, deposited %d times, stock %d"):format(counts.loots, counts.deposits, mirror.stock))
			end
		end
	end
end

-- One toggle row = one gen counter in its closure, so off-then-on can't double the loop.
local function loopToggle(bodies)
	local gen, on = 0, false
	return function(state)
		on = state
		gen += 1
		if not state then
			return
		end
		local mine = gen
		local alive = function()
			return on and gen == mine
		end
		for _, body in bodies do
			task.spawn(function()
				local ok, err = pcall(body, alive)
				if not ok then
					warn("[chop] " .. tostring(err))
				end
			end)
		end
	end
end

local setFarm = loopToggle({ chopper, looter })
local trainGap = TRAIN_GAP
local setTrain = loopToggle({
	function(alive)
		local sent, acks0, t0 = 0, trainAcks, os.clock()
		while alive() do
			pcall(SwingReward.FireServer, SwingReward)
			sent += 1
			if os.clock() - t0 >= 5 then
				local dt = os.clock() - t0
				-- console only: the dashboard's Train row already shows the paid rate
				print(("[chop] train: sent %.1f/s, server paid %.1f/s"):format(sent / dt, (trainAcks - acks0) / dt))
				sent, acks0, t0 = 0, trainAcks, os.clock()
			end
			task.wait(trainGap)
		end
	end,
})

local function rank(auraId)
	local a = AurasData.get(auraId)
	return a and table.find(RARITIES, a.rarity) or 0, a
end

local targetRarity = "Mythic"
local rollOff -- set by the roll loop; Heartbeat flips the toggle (a loop thread can't touch the panel)
local setRoll = loopToggle({
	function(alive)
		local stopSelf = function()
			if alive() then -- an old gen finishing must not switch off a restarted roll
				rollOff = true
			end
		end
		local want = table.find(RARITIES, targetRarity) or #RARITIES
		local have = rank(player:GetAttribute("EquippedAura"))
		if have >= want then
			sayAura(("already wearing %s or better"):format(targetRarity))
			stopSelf()
			return
		end
		local rolls = 0
		while alive() do
			local r = invoke(SpinAura, nil)
			if type(r) ~= "table" then
				task.wait(SPIN_GAP) -- timed out or threw: try again, the server owns the cadence
			elseif r.err == "broke" then
				sayAura(("out of Wins after %d rolls"):format(rolls))
				stopSelf()
				return
			elseif r.ok ~= true then
				task.wait(SPIN_GAP) -- "busy" and anything else we haven't seen
			else
				rolls += 1
				local got, aura = rank(r.auraId)
				local hit = got >= want
				if r.pendingSwap == true then
					pcall(ChooseRolledAura.FireServer, ChooseRolledAura, hit and "equip" or "keep", r.auraId)
				end
				if hit then
					sayAura(("%s (%s) after %d rolls"):format(aura.name, aura.rarity, rolls))
					stopSelf()
					return
				end
				local msg = ("%d rolls, last %s"):format(rolls, aura and ("%s (%s)"):format(aura.name, aura.rarity) or tostring(r.auraId))
				if rolls % 20 == 0 then
					sayAura(msg)
				else
					pendingAura = msg -- the row redraws once a frame anyway; F9 only every 20
				end
			end
		end
	end,
})

local setSell = loopToggle({
	function(alive)
		while alive() do
			if mirror.stock > 0 then
				pcall(SellTreasure.FireServer, SellTreasure, nil)
			end
			task.wait(SELL_GAP)
		end
	end,
})

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window = panel({ game = "Chop a Tree", folder = "ChopATree", size = UDim2.fromOffset(440, 380) })
if not Window then
	return -- panel.lua already said why
end

local Tab = Window:Tab({ Title = "主功能", Icon = "solar:home-2-bold" })

-- Section order is card order, so the dashboard is built first; everything that writes to
-- it goes through the Heartbeat drain at the bottom.
local Dash = Tab:Section({ Title = "仪表盘", Icon = "solar:chart-2-bold", Box = true, BoxBorder = true, Opened = true })
-- One card, one line per item: six Paragraphs was a screen of padding for six short lines.
local DASH_ORDER = { "stats", "treasure", "zone", "train", "aura", "status" }
local DASH_LABEL = { stats = "", treasure = "Treasure: ", zone = "Zone: ", train = "Train: ", aura = "Aura: ", status = "Status: " }
local dashText = { stats = "-", treasure = "-", zone = "not farming", train = "-", aura = "-", status = "idle" }
local dashCard = Dash:Paragraph({ Title = "实时", Desc = "loading..." })

local Farm = Tab:Section({ Title = "刷取", Icon = "solar:box-bold", Box = true, BoxBorder = true, Opened = true })

Farm:Toggle({
	Title = "自动刷取",
	Desc = "Chop by remote, loot every drop, deposit when full. Doesn't move you",
	Value = false,
	Callback = setFarm,
})

-- Every zone, not just this world's: picking a world-2 zone while standing in world 1 is
-- how you find out whether the server checks where you are.
local zoneValues = { "Auto" }
for i = 1, ZonesData.MAX_ZONE do
	table.insert(zoneValues, tostring(i))
end
Farm:Dropdown({
	Title = "树区",
	Desc = "Auto = most wood per second, paced to the swings each kill really takes",
	Values = zoneValues,
	Value = "Auto",
	Callback = function(v)
		if table.find(zoneValues, v) then
			picked = v
			table.clear(benched) -- a new pick deserves a fresh look at every zone
		end
	end,
})

local SCOPES = { "This world", "All unlocked worlds" }
Farm:Dropdown({
	Title = "自动看向",
	Desc = "All unlocked worlds is a test: works only if the server ignores which world you stand in",
	Values = SCOPES,
	Value = scope,
	Callback = function(v)
		if table.find(SCOPES, v) then
			scope = v
			table.clear(benched)
		end
	end,
})

Farm:Slider({
	Title = "每挥树木",
	Desc = "Kills reported per hit. A real swing reports every tree in reach; 1 is the probed value",
	Step = 1,
	Value = { Min = 1, Max = 6, Default = 1 },
	Callback = function(v)
		perHit = math.max(1, math.floor(tonumber(v) or 1))
	end,
})

local Train = Tab:Section({ Title = "训练", Icon = "solar:dumbbell-large-bold", Box = true, BoxBorder = true, Opened = true })

Train:Toggle({
	Title = "自动训练",
	Desc = "Clicks for Strength at the game's max click rate. Runs alongside the farm",
	Value = false,
	Callback = setTrain,
})

Train:Slider({
	Title = "每 X 训练",
	Desc = "Seconds between clicks. 0.06 is the game's own cap; watch 'server paid' in F9",
	Step = 0.01,
	Value = { Min = 0.01, Max = 0.3, Default = TRAIN_GAP },
	Callback = function(v)
		trainGap = tonumber(v) or TRAIN_GAP
	end,
})

local Aura = Tab:Section({ Title = "光环", Icon = "solar:stars-bold", Box = true, BoxBorder = true, Opened = true })

Aura:Dropdown({
	Title = "停止于",
	Desc = "Rolls until an aura of this rarity or better, equips it, stops",
	Values = { "Rare", "Epic", "Legendary", "Mythic", "Secret" },
	Value = targetRarity,
	Callback = function(v)
		if table.find(RARITIES, v) then
			targetRarity = v
		end
	end,
})

local rollToggle = Aura:Toggle({
	Title = "自动抽取光环",
	Desc = "No animation. Spends Wins every roll; stops when broke",
	Value = false,
	Callback = setRoll,
})

Farm:Toggle({
	Title = "自动出售",
	Desc = "Sell All every few seconds while you have stock",
	Value = false,
	Callback = setSell,
})

Farm:Button({ Title = "立即存入", Callback = function()
	task.spawn(deposit)
end })

local shown -- last text written: SetDesc only on change, a redraw per frame is wasted work
local function show(row, text)
	dashText[row] = text
	local lines = {}
	for _, key in DASH_ORDER do
		table.insert(lines, DASH_LABEL[key] .. dashText[key])
	end
	local all = table.concat(lines, "\n")
	if all ~= shown then
		shown = all
		pcall(function()
			dashCard:SetDesc(all)
		end)
	end
end

local lastAura = "not rolling"
local nextTick, acksAt, paidRate = 0, trainAcks, 0
local drain = RunService.Heartbeat:Connect(function()
	if rollOff then
		rollOff = nil
		pcall(rollToggle.Set, rollToggle, false) -- re-enters setRoll(false), which ends the gen
	end
	if pendingAura ~= nil then
		lastAura, pendingAura = pendingAura, nil
	end
	if pendingZone ~= nil then
		show("zone", pendingZone)
		pendingZone = nil
	end
	if pending ~= nil then
		show("status", pending)
		pending = nil
	end

	local now = os.clock()
	if now < nextTick then
		return
	end
	-- Once a second: the numbers come from mirrors the events keep, so this reads, never asks.
	paidRate, acksAt, nextTick = trainAcks - acksAt, trainAcks, now + 1
	show("stats", ("%s Strength  ·  %s Wood"):format(short(strength()), short(mirror.wood)))
	show("treasure", ("carry %d/%d  ·  stock %d  ·  looted %d  ·  deposits %d"):format(
		mirror.carried, mirror.max, mirror.stock, counts.loots, counts.deposits))
	show("train", ("server paid %d/s  ·  every %.2fs"):format(paidRate, trainGap))
	local _, worn = rank(player:GetAttribute("EquippedAura"))
	show("aura", ("wearing %s  ·  %s"):format(worn and ("%s (%s)"):format(worn.name, worn.rarity) or "none", lastAura))
end)

-- close ----------------------------------------------------------------------
local function stopAll()
	setFarm(false)
	setSell(false)
	setTrain(false)
	setRoll(false)
	drain:Disconnect()
	for _, c in conns do
		c:Disconnect()
	end
end

Window:OnDestroy(function()
	stopAll()
	getgenv().chopTreeStop = nil
end)

getgenv().chopTreeStop = function()
	stopAll()
	pcall(function()
		Window:Destroy()
	end)
	getgenv().chopTreeStop = nil
end
