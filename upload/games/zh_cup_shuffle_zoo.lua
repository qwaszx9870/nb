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

--[[ Cup Shuffle Zoo -- roll, buy, place, hatch, upgrade, feed the Chomper (79226825467411)

     BUY     : the dealer's cup game with no cup game. Rolls the dealer's egg (Select, free, ~0.3s each)
               until it is one you ticked and you can pay for it (no budget cap: it buys until the cash is
               gone), then Play -> StartShuffle -> PickCup on the right cup and the egg lands in your hands.
               About 0.3s per egg and nothing walks. The right cup is worked out from the shuffle the
               server sends (the six shuffles are fixed swaps, probed 8 of 8). Eggs of tier 1 and 2 win on
               any cup. The dealer's pick stays put between rounds, so once it rolls what you want it just
               keeps buying it. While Place is on it steps out of the dealer now and then (the server
               refuses PlaceEgg inside the cup game) so free slots get filled.
               Needs getconnections: it mutes the game's own cup controller, which would otherwise
               play the animation and restart the game itself after every reveal.
     INFESTED: "Infested eggs only" makes BUY wait for the dealer's offer to carry the Infested flag (player
               attr OfferInfested, 4% of rolls, probed 10 of 250). Those eggs are food for the Chomper and are
               never placed. Buying pauses at INFESTED_KEEP held, since the dealer repeats the same offer.
     FEED    : the Chomper event. FeedChomper takes no arguments, needs an Infested egg HELD, and is accepted
               from across the map (probed at 221 studs); the server paces it at ~2.4s. 10 feeds fill the bar
               and pay out a tree egg (7 in 163s). Mutes the feed / payout cutscene.
     CLAIM   : own all three trees (cut / ruined / haunted, from hatching tree eggs, 6 min) and the Chomper
               animal (Spirit) can be claimed. Fires ClaimChomperEvent when the event status says Have >= Need.
     PLACE   : puts held eggs on free ground of your plot, best tier first.
     HATCH   : OpenEgg the moment an egg's timer is up (earlier is refused). Mutes the hatch cutscene.
     EQUIP   : the game's own Equip Best button (EquipBestAnimals). Fired when your animal count or slot
               count changes, and every EQUIP_EVERY as a backstop. The log says how much income it gained.
     SELL    : stored animals of the rarities you tick (SellAnimal, one per call), only while the plot is
               full and never one rarer than your weakest placed animal. Nothing is ticked to start with.
     UPGRADE : cheapest affordable of: next Tourist (zoo) level, a better cup, a better dealer. A bought
               cup or dealer is equipped straight away.

     Probed and dead (do not re-probe):
       OpenEgg before HatchAt         refused silently at 5s, 3s and 1s left
       Select back to back            dropped; 0.2s apart all answered
       cup tracking via LOCATIONS     the cups never move on the client; the animation is cosmetic
       FeedChomper without the egg held   refused ("Hold an Infested egg, then press E to feed it")
     Not wired (Robux): SkipEgg (ShopConfig.SkipProducts), Claim All, offline x10, pass-only cups/dealers.
     Not wired (not asked): Base upgrade (+1 animal slot), the free claims (daily, playtime, quests, index).

     RightControl opens / closes the panel. Stop: getgenv().cupZooStop() ]]

-- config ---------------------------------------------------------------------
local ROLL_GAP = 0.3 -- between Selects. 0.2 was answered, back to back is dropped. Raise if rolls time out
local REPLY_WAIT = 1.5 -- a Select / StartShuffle / PickCup reply must land inside this
local PLAY_WAIT = 1.5 -- Play must flip Game.CanSkip inside this
local YIELD_EVERY = 4 -- buying has no cap, so step out of the dealer this often and let Place fill free slots (the server refuses PlaceEgg while you are in the cup game)
local YIELD_MAX = 3 -- ...and stay out at most this long
local EGG_ARRIVE = 1 -- after a win, wait up to this long for the egg Tool to show up in your hands
local INFESTED_KEEP = 25 -- Infested-only buying pauses at this many held: the dealer keeps the same offer, so it would otherwise buy ~3 a second while the Chomper eats one per EatTime
local STALE_ROLLS = 60 -- this many rejects in a row and the strip says why nothing is being bought
local PLACE_GAP = 0.3 -- between PlaceEgg calls
local PLACE_CONFIRM = 1.5 -- the egg must show up in Plot.Eggs inside this
local SPOT_STEP = 6 -- studs between candidate egg spots
local SPOT_CLEAR = 6.5 -- the server wants 5 between eggs; a little extra
local SPOT_INSET = 7 -- keep spots this far from the plot floor's edge
local HATCH_GAP = 0.15 -- between OpenEgg calls
local HATCH_RETRY = 1.5 -- an egg that was opened but is still there is tried again after this
local SELL_GAP = 0.3 -- between SellAnimal calls
local SELL_CONFIRM = 1.5 -- the sold animal must leave your inventory inside this
local SELL_EVERY = 2 -- how often to look for something to sell
local EQUIP_GAP = 2 -- at least this long between Equip Best presses
local EQUIP_EVERY = 30 -- press anyway this often, in case a change was missed
local UPGRADE_EVERY = 1.5
local UPGRADE_BACKOFF = 10 -- a purchase the server did not take is not retried for this long
local MIN_TIER_DEFAULT = 3 -- eggs of this tier and up start ticked

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().cupZooStop then
	getgenv().cupZooStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[cupzoo]", ...)
end

-- The panel strip is drained from a Heartbeat, which the engine calls with our own identity.
-- A loop thread that writes to the window directly throws "lacking capability Plugin" after
-- its first task.wait.
-- Two strip slots, so the buy loop's reason is not overwritten by Place's chatter: "buy" and "now".
local pending, lastSaid = {}, nil
local function say(msg, quiet, slot)
	pending[slot or "now"] = msg
	if not quiet and msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

-- game -----------------------------------------------------------------------
local Remotes = ReplicatedStorage:WaitForChild("Remotes", 15)
local ok, EggsConfig, UpgradesConfig, DealersConfig, CupsConfig, Mutations, AnimalsConfig, InfestedBug = pcall(function()
	return require(ReplicatedStorage.Configs.EggsConfig),
		require(ReplicatedStorage.Configs.UpgradesConfig),
		require(ReplicatedStorage.Configs.DealersConfig),
		require(ReplicatedStorage.Assets.CupSkins.Cups),
		require(ReplicatedStorage.Shared.WeightSystem.Mutations),
		require(ReplicatedStorage.Configs.AnimalsConfig),
		require(ReplicatedStorage.Shared.Util.InfestedBug) -- the game's own "is this Tool Infested" test
end)
if not Remotes or not ok then
	warn("[cupzoo] the game's modules did not load:", EggsConfig)
	return
end
local GHS = Remotes:WaitForChild("GameHandShake")
local PlaceEgg, OpenEgg = Remotes:WaitForChild("PlaceEgg"), Remotes:WaitForChild("OpenEgg")
local Game = player:WaitForChild("Game")
local money = player:WaitForChild("leaderstats"):WaitForChild("Money")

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

-- The six shuffles are fixed swaps of the three cups; p[position] = where the egg goes. Probed:
-- solved from 24 rounds (one consistent assignment out of 6^6) and then 8 of 8 predicted wins.
-- The egg starts under cup 2.
local SHUFFLE = {
	Shuffle1 = { 1, 3, 2 },
	Shuffle2 = { 1, 3, 2 },
	Shuffle3 = { 2, 1, 3 },
	Shuffle4 = { 2, 1, 3 },
	Shuffle5 = { 3, 2, 1 },
	Shuffle6 = { 3, 2, 1 },
}
local function correctCup(seq)
	local pos = 2
	for _, name in ipairs(seq) do
		local p = SHUFFLE[name]
		if not p then
			return nil -- a shuffle added by an update: caller guesses
		end
		pos = p[pos]
	end
	return pos
end
assert(correctCup({ "Shuffle3", "Shuffle4", "Shuffle2", "Shuffle5" }) == 1, "probe round: predicted 1, won")
assert(correctCup({ "Shuffle6", "Shuffle5", "Shuffle6", "Shuffle6", "Shuffle5" }) == 2, "probe round: predicted 2, won")
assert(correctCup({ "Shuffle9" }) == nil, "unknown shuffle")

local function myBase()
	local root = workspace:FindFirstChild("Base")
	for _, b in ipairs(root and root:GetChildren() or {}) do
		if b:GetAttribute("Owner") == player.Name then
			return b
		end
	end
	return nil
end

-- Every egg Tool in the Backpack or in hand; the Tool's name is the egg id. An Infested egg is food for
-- the Chomper, not for the plot, so Place and its rank never see it (infestedTools has them).
local function eggTools(infested)
	local out = {}
	for _, holder in ipairs({ player.Backpack, player.Character }) do
		for _, t in ipairs(holder and holder:GetChildren() or {}) do
			if t:IsA("Tool") and EggsConfig.Get(t.Name) and (InfestedBug.OnTool(t) == true) == (infested == true) then
				out[#out + 1] = t
			end
		end
	end
	return out
end
local function infestedTools()
	return eggTools(true)
end

local mutIndex = {}
for i, name in ipairs(Mutations.ORDER) do
	mutIndex[name] = i
end

-- mute ------------------------------------------------------------------------
-- A game controller listening on a remote can be switched off with the executor's getconnections.
-- Mute BEFORE connecting our own handler, or getconnections hands back ours too. Restore on stop.
local muted = {}
local function mute(remote)
	if muted[remote] then
		return true
	end
	if not getconnections then
		return false
	end
	local list = {}
	for _, c in ipairs(getconnections(remote.OnClientEvent)) do
		if pcall(function()
			c:Disable()
		end) then
			list[#list + 1] = c
		end
	end
	muted[remote] = list
	return true
end
local function unmute(remote)
	for _, c in ipairs(muted[remote] or {}) do
		pcall(function()
			c:Enable()
		end)
	end
	muted[remote] = nil
end

-- state read by the loops -----------------------------------------------------
local eggOn, mutOn = {}, {}
local infestedOnly = false -- Auto Buy rolls until the dealer's offer is Infested (the Chomper's food)
local stats = { rolls = 0, bought = 0, lost = 0, hatched = 0, upgrades = 0, sold = 0, fed = 0, trees = 0 }

local function heldCount()
	return #eggTools() + #infestedTools()
end

-- buy -------------------------------------------------------------------------
local buyCon
local genBuy = 0
local inGame = false
local placeOn = false -- the place loop is running (set by setPlace)
local buyOn = false -- the buy loop is running (set by setBuy; Place waits for it to leave the dealer)
local sel = { n = 0, animal = nil, price = 0, mut = "Normal" }
local shuf = { n = 0, seq = nil }
local rev = { n = 0, won = false }

local function waitN(box, n0, timeout)
	local dl = os.clock() + timeout
	while box.n == n0 and os.clock() < dl do
		task.wait()
	end
	return box.n > n0
end

local function seedSelection()
	sel.animal = Game.Selected.Value ~= "" and Game.Selected.Value or nil
	sel.price = Game.Price.Value
	sel.mut = Game.Mutation.Value ~= "" and Game.Mutation.Value or "Normal"
end

local function offerInfested()
	return player:GetAttribute("OfferInfested") == true
end

-- No budget guard: buy every ticked egg until the cash is gone. Only an egg we cannot pay for is skipped,
-- because StartShuffle on it is refused and costs a round trip.
local function wanted()
	local cfg = sel.animal and EggsConfig.Get(sel.animal)
	if not cfg or not eggOn[cfg.id] or not mutOn[Mutations.Name(sel.mut)] then
		return false
	end
	if infestedOnly and not offerInfested() then
		return false
	end
	return cfg.price <= money.Value
end

local function ensurePlay()
	if Game.CanSkip.Value then
		return true
	end
	GHS:FireServer("Play")
	local dl = os.clock() + PLAY_WAIT
	while not Game.CanSkip.Value and os.clock() < dl do
		task.wait()
	end
	inGame = Game.CanSkip.Value
	return inGame
end

local function leaveDealer()
	if Game.CanSkip.Value then
		pcall(function()
			GHS:FireServer("ExitGame")
		end)
	end
	inGame = false
end

-- a free egg slot on the plot that Place could fill right now
local function plotHasRoom()
	local base = myBase()
	local eggs = base and base:FindFirstChild("Eggs")
	return eggs ~= nil and #eggs:GetChildren() < (base:GetAttribute("EggCapacity") or 10)
end

local function buyLoop(mine)
	local rejects = 0
	local lastYield = os.clock()
	while genBuy == mine do
		local held = heldCount()
		-- PlaceEgg is refused while we sit in the dealer, and buying has no cap, so free slots would stay
		-- empty for as long as the cash lasts. Step out now and then and let Place fill them.
		if placeOn and #eggTools() > 0 and os.clock() - lastYield > YIELD_EVERY and plotHasRoom() then
			leaveDealer()
			local dl = os.clock() + YIELD_MAX
			while genBuy == mine and plotHasRoom() and #eggTools() > 0 and os.clock() < dl do
				task.wait(0.2)
			end
			lastYield = os.clock()
		end
		if infestedOnly and #infestedTools() >= INFESTED_KEEP then
			leaveDealer() -- lets PlaceEgg through while the Chomper eats its way down
			say(("%d Infested eggs held, buying resumes when Feed has eaten some"):format(#infestedTools()), true, "buy")
			task.wait(0.5)
		elseif not ensurePlay() then
			say("Play did not open the dealer", false, "buy")
			task.wait(1)
		elseif not wanted() then
			-- reroll: free, one Select per ROLL_GAP
			if infestedOnly and offerInfested() then
				warn("[cupzoo] infested offer skipped:", sel.animal, "mut", sel.mut, "price", sel.price, "ticked egg", eggOn[sel.animal] == true, "ticked mut", mutOn[Mutations.Name(sel.mut)] == true, "cash", money.Value)
			end
			local n0 = sel.n
			GHS:FireServer("Select", { SpeedMultiplier = 2, StartTime = tick() })
			stats.rolls += 1
			rejects += 1
			waitN(sel, n0, REPLY_WAIT)
			if rejects >= STALE_ROLLS then
				say(("%d rolls, none ticked%s and affordable (cash %s) -- tick more eggs"):format(rejects, infestedOnly and " + Infested" or "", fmt(money.Value)), false, "buy")
				rejects = 0
			else
				say(("rolling: %s %s"):format(tostring(sel.animal), sel.price and fmt(sel.price) or "?"), true, "buy") -- 3 a second: strip only
			end
			task.wait(ROLL_GAP)
		else
			rejects = 0
			local s0, r0, h0 = shuf.n, rev.n, held
			GHS:FireServer("StartShuffle")
			if not waitN(shuf, s0, REPLY_WAIT) then
				-- the server did not start it (cash short, state out of step): roll again
				sel.animal = nil
				say("StartShuffle was not answered, rolling again", false, "buy")
				task.wait(ROLL_GAP)
			else
				GHS:FireServer("PickCup", correctCup(shuf.seq) or math.random(3))
				if waitN(rev, r0, REPLY_WAIT) then
					if rev.won then
						-- the Tool lands a beat after the reveal; count it before the next buy or the hold cap overshoots
						local dl = os.clock() + EGG_ARRIVE
						while heldCount() <= h0 and os.clock() < dl do
							task.wait()
						end
						stats.bought += 1
						say(("bought %s for %s (%d total)"):format(tostring(sel.animal), fmt(sel.price), stats.bought), stats.bought % 10 ~= 1, "buy")
					else
						stats.lost += 1
						warn("[cupzoo] lost a round -- the shuffle table is out of date?", sel.animal, shuf.seq)
					end
				end
			end
		end
	end
end

local function setBuy(on)
	genBuy += 1
	local mine = genBuy
	buyOn = on
	if buyCon then
		buyCon:Disconnect()
		buyCon = nil
	end
	if on then
		if not mute(GHS) then
			say("Auto Buy needs getconnections (this executor has none)", false, "buy")
			return
		end
		buyCon = GHS.OnClientEvent:Connect(function(kind, d)
			if type(d) ~= "table" then
				return
			end
			if kind == "SelectResult" then
				sel.animal, sel.price, sel.mut = d.Animal, d.Price, d.Mutation or "Normal"
				sel.n += 1
			elseif kind == "ShuffleSequence" then
				shuf.seq = d.Sequence
				shuf.n += 1
			elseif kind == "RevealResult" then
				rev.won = d.Won == true
				rev.n += 1
			end
		end)
		seedSelection()
		local ticks = 0
		for _ in pairs(eggOn) do
			ticks += 1
		end
		log(("buy on: %d eggs held, dealer shows %s at %s, cash %s, infested only %s, %d egg types ticked"):format(
			heldCount(), tostring(sel.animal), fmt(sel.price or 0), fmt(money.Value), tostring(infestedOnly), ticks))
		task.spawn(function()
			local good, err = pcall(buyLoop, mine)
			if not good then
				warn("[cupzoo] buy loop died:", err)
			end
		end)
	else
		leaveDealer()
		unmute(GHS)
	end
end

-- place -----------------------------------------------------------------------
local genPlace = 0
local badSpots = {} -- "x,z" rounded: a spot the server did not take this session

local function spotKey(v)
	return ("%d,%d"):format(math.floor(v.X + 0.5), math.floor(v.Z + 0.5))
end

local function freeSpot(base)
	local floor = base:FindFirstChild("Plot") and base.Plot:FindFirstChild("Floor")
	local eggs = base:FindFirstChild("Eggs")
	if not floor or not eggs then
		return nil
	end
	local y = floor.Position.Y + floor.Size.Y / 2
	local hx, hz = floor.Size.X / 2 - SPOT_INSET, floor.Size.Z / 2 - SPOT_INSET
	local placed = {}
	for _, e in ipairs(eggs:GetChildren()) do
		placed[#placed + 1] = e.Position
	end
	local cands = {}
	for lx = -hx, hx, SPOT_STEP do
		for lz = -hz, hz, SPOT_STEP do
			cands[#cands + 1] = Vector3.new(lx, 0, lz)
		end
	end
	table.sort(cands, function(a, b)
		return a.Magnitude < b.Magnitude
	end)
	for _, c in ipairs(cands) do
		local w = floor.CFrame:PointToWorldSpace(c)
		w = Vector3.new(w.X, y, w.Z)
		local clear = not badSpots[spotKey(w)]
		for _, p in ipairs(placed) do
			if clear and Vector3.new(p.X - w.X, 0, p.Z - w.Z).Magnitude < SPOT_CLEAR then
				clear = false
			end
		end
		if clear then
			return w
		end
	end
	return nil
end

-- best first: higher tier, then the better mutation (a Gold egg hatches a Gold animal)
local function eggRank(tool)
	local cfg = EggsConfig.Get(tool.Name)
	local m = tool:FindFirstChild("Mutation")
	return cfg.tier * 10 + (m and mutIndex[Mutations.Name(m.Value)] or 1)
end

-- The server's own reason for a refusal is only ever worded on the Notification remote.
local lastNote, lastNoteAt = nil, -99
local noteCon = Remotes:WaitForChild("Notification").OnClientEvent:Connect(function(msg)
	lastNote, lastNoteAt = tostring(msg), os.clock()
end)
local function placeOne(eggs, tool, spot)
	local before = {}
	for _, e in ipairs(eggs:GetChildren()) do
		before[e] = true
	end
	local uid = tool:FindFirstChild("UID")
	PlaceEgg:FireServer(tool.Name, spot, uid and uid.Value or nil)
	local dl = os.clock() + PLACE_CONFIRM
	while os.clock() < dl do
		for _, e in ipairs(eggs:GetChildren()) do
			if not before[e] then
				return true
			end
		end
		task.wait()
	end
	return false
end

local failedTool = setmetatable({}, { __mode = "k" }) -- Tool -> refusals

-- one pass: returns whether an egg went down
local function placePass()
	local base = myBase()
	local eggs = base and base:FindFirstChild("Eggs")
	if not eggs then
		return false
	end
	local tools = eggTools()
	if #tools == 0 then
		return false
	end
	local cap = base:GetAttribute("EggCapacity") or 10
	if #eggs:GetChildren() >= cap then
		say(("plot full (%d/%d), %d held"):format(#eggs:GetChildren(), cap, #tools), true)
		return false
	end
	-- the server refuses PlaceEgg while you are in the dealer's game (CanSkip on)
	if Game.CanSkip.Value then
		if buyOn then
			say("waiting for the dealer to be left", true)
			return false
		end
		leaveDealer()
		task.wait(0.3)
	end
	table.sort(tools, function(a, b)
		return eggRank(a) > eggRank(b)
	end)
	local spot = freeSpot(base)
	if not spot then
		say("no free ground on the plot", true)
		return false
	end
	local failed = 0
	for _, tool in ipairs(tools) do
		if (failedTool[tool] or 0) < 2 then
			if placeOne(eggs, tool, spot) then
				say(("placed %s (%d/%d)"):format(tool.Name, #eggs:GetChildren(), cap), true)
				task.wait(PLACE_GAP)
				return true
			end
			failedTool[tool] = (failedTool[tool] or 0) + 1
			failed += 1
			warn("[cupzoo] PlaceEgg not taken:", tool.Name, spot, "inGame", Game.CanSkip.Value, "last notice:", lastNote, os.clock() - lastNoteAt < 3 and "(fresh)" or "(old)")
			if failed >= 2 then
				break
			end
		end
	end
	if failed > 0 then
		badSpots[spotKey(spot)] = true -- two different eggs both bounced off it
	end
	return false
end

local function placeLoop(mine)
	while genPlace == mine do
		local good, did = pcall(placePass)
		if not good then
			warn("[cupzoo] place pass failed:", did)
			task.wait(1)
		elseif not did then
			task.wait(0.4)
		end
	end
end

local function setPlace(on)
	genPlace += 1
	placeOn = on
	if on then
		task.spawn(placeLoop, genPlace)
	end
end

-- hatch -----------------------------------------------------------------------
local genHatch = 0
local opened = setmetatable({}, { __mode = "k" }) -- marker -> when we last asked

local function hatchPass(mine)
	local base = myBase()
	local eggs = base and base:FindFirstChild("Eggs")
	local did = false
	for _, marker in ipairs(eggs and eggs:GetChildren() or {}) do
		if genHatch ~= mine then
			break
		end
		local at = marker:GetAttribute("HatchAt")
		if at and os.time() >= at and os.clock() - (opened[marker] or -9) > HATCH_RETRY then
			opened[marker] = os.clock()
			OpenEgg:FireServer(marker.Name)
			stats.hatched += 1
			did = true
			task.wait(HATCH_GAP)
		end
	end
	if not did then
		task.wait(0.25)
	end
end

local function hatchLoop(mine)
	while genHatch == mine do
		local good, err = pcall(hatchPass, mine)
		if not good then
			warn("[cupzoo] hatch pass failed:", err)
			task.wait(1)
		end
	end
end

local function setHatch(on)
	genHatch += 1
	if on then
		-- the hatch cutscene is client-only; the server removes the egg and adds the animal on its own
		mute(Remotes:WaitForChild("EggHatched"))
		task.spawn(hatchLoop, genHatch)
	else
		unmute(Remotes:WaitForChild("EggHatched"))
	end
end

-- equip -----------------------------------------------------------------------
local genEquip = 0
local EquipBest = Remotes:WaitForChild("EquipBestAnimals")

-- stored animals, placed animals and slot count: any change means Equip Best may have work to do
local function animalSig()
	local inv = player:FindFirstChild("AnimalInventory")
	local base = myBase()
	local animals = base and base:FindFirstChild("Animals")
	return ("%d|%d|%s"):format(inv and #inv:GetChildren() or 0, animals and #animals:GetChildren() or 0, tostring(base and base:GetAttribute("Capacity")))
end

local function placedRate()
	local base = myBase()
	local animals = base and base:FindFirstChild("Animals")
	local sum = 0
	for _, a in ipairs(animals and animals:GetChildren() or {}) do
		sum += (a:GetAttribute("CashPerSec") or 0) * (a:GetAttribute("Mult") or 1)
	end
	return sum
end

local function equipPass(state)
	local sig, now = animalSig(), os.clock()
	if (sig ~= state.sig and now - state.at >= EQUIP_GAP) or now - state.at >= EQUIP_EVERY then
		local before = placedRate()
		state.sig, state.at = sig, now
		EquipBest:FireServer()
		task.wait(0.8)
		local after = placedRate()
		if after > before + 1e-6 then
			say(("equip best: %s/s -> %s/s"):format(fmt(before), fmt(after)))
		end
	end
	task.wait(0.5)
end

local function equipLoop(mine)
	local state = { sig = nil, at = -99 }
	while genEquip == mine do
		local good, err = pcall(equipPass, state)
		if not good then
			warn("[cupzoo] equip pass failed:", err)
			task.wait(1)
		end
	end
end

local function setEquip(on)
	genEquip += 1
	if on then
		task.spawn(equipLoop, genEquip)
	end
end

-- sell ------------------------------------------------------------------------
local genSell = 0
local SellAnimal = Remotes:WaitForChild("SellAnimal")
local RARITIES = DealersConfig.RarityOrder -- Common .. Exclusive, the game's own order
local rarityIdx = {}
for i, r in ipairs(RARITIES) do
	rarityIdx[r] = i
end
local sellOn = {}
local failedSell = setmetatable({}, { __mode = "k" }) -- stored animal -> refused once

local function rarityIndexOf(inst)
	local cfg = AnimalsConfig.Get(inst:GetAttribute("Animal"))
	return cfg and rarityIdx[cfg.rarity]
end

-- Sells one stored animal of a ticked rarity per call. ponytail: guards by rarity only, not by income.
-- It sells only while the plot is full (a free slot means Equip Best will place it) and never an animal of
-- a higher rarity than the weakest placed one (it could take that slot). A rarer-but-weaker animal of the same
-- rarity can still go; add a rate comparison if that ever costs you.
local function sellPass()
	local inv = player:FindFirstChild("AnimalInventory")
	local base = myBase()
	local animals = base and base:FindFirstChild("Animals")
	if not inv or not animals then
		return false
	end
	if #animals:GetChildren() < (base:GetAttribute("Capacity") or 0) then
		return false
	end
	local worst = math.huge
	for _, a in ipairs(animals:GetChildren()) do
		worst = math.min(worst, rarityIndexOf(a) or math.huge)
	end
	for _, s in ipairs(inv:GetChildren()) do
		local r = rarityIndexOf(s)
		if r and sellOn[RARITIES[r]] and r <= worst and not failedSell[s] then
			local cfg = AnimalsConfig.Get(s:GetAttribute("Animal"))
			local value = EggsConfig.SellValue(s:GetAttribute("Animal"), s:GetAttribute("Weight") or 1, s:GetAttribute("Mutation"))
			SellAnimal:FireServer("SellAnimal", s.Name)
			local dl = os.clock() + SELL_CONFIRM
			while s.Parent and os.clock() < dl do
				task.wait()
			end
			if s.Parent then
				failedSell[s] = true
				warn("[cupzoo] SellAnimal not taken:", cfg.name, "last notice:", lastNote)
			else
				stats.sold += 1
				say(("sold %s %s for %s"):format(cfg.rarity, cfg.name, fmt(value)))
			end
			task.wait(SELL_GAP)
			return true
		end
	end
	return false
end

local function sellLoop(mine)
	while genSell == mine do
		local good, did = pcall(sellPass)
		if not good then
			warn("[cupzoo] sell pass failed:", did)
			task.wait(1)
		elseif not did then
			task.wait(SELL_EVERY)
		end
	end
end

local function setSell(on)
	genSell += 1
	if on then
		task.spawn(sellLoop, genSell)
	end
end

-- upgrade ---------------------------------------------------------------------
local genUpgrade = 0
local cool = {} -- kind -> os.clock() before which it is not retried

local function bestSkin(cfg, owned, equipped)
	local floor = cfg.Skins[equipped] and cfg.Skins[equipped].Luck or 0
	local pick
	for name, s in pairs(cfg.Skins) do
		local o = owned:FindFirstChild(name)
		if not (o and o.Value) and not s.PassRequired and (s.Price or 0) > 0 and s.Luck > floor then
			if s.Price <= money.Value and (not pick or s.Luck > cfg.Skins[pick].Luck) then
				pick = name
			end
		end
	end
	return pick
end

local function buySkin(kind, cfg, owned, buyRemote, equipRemote, equippedValue)
	local name = bestSkin(cfg, owned, equippedValue.Value)
	if not name then
		return false
	end
	local price = cfg.Skins[name].Price
	buyRemote:FireServer(name)
	local dl = os.clock() + 2
	local got = false
	while os.clock() < dl and not got do
		local o = owned:FindFirstChild(name)
		got = o and o.Value
		task.wait()
	end
	if not got then
		cool[kind] = os.clock() + UPGRADE_BACKOFF
		return false
	end
	equipRemote:FireServer(name)
	stats.upgrades += 1
	say(("bought %s %s for %s"):format(kind, name, fmt(price)))
	return true
end

local function upgradePass()
	local up = player:FindFirstChild("Upgrades")
	-- candidates: {kind, cost, buy}; cheapest affordable goes first
	local cands = {}
	if up and up:FindFirstChild("Tourist") and (cool.Tourist or 0) < os.clock() then
		local lvl = up.Tourist.Value
		local cost = UpgradesConfig.Tourist[lvl + 1]
		if cost and cost <= money.Value then
			cands[#cands + 1] = { cost = cost, buy = function()
				Remotes.Upgrade:FireServer("Tourist")
				local dl = os.clock() + 2
				while os.clock() < dl and up.Tourist.Value == lvl do
					task.wait()
				end
				if up.Tourist.Value == lvl then
					cool.Tourist = os.clock() + UPGRADE_BACKOFF
					return false
				end
				stats.upgrades += 1
				say(("Tourist level %d for %s"):format(up.Tourist.Value, fmt(cost)))
				return true
			end }
		end
	end
	if (cool.Cup or 0) < os.clock() then
		local name = bestSkin(CupsConfig, player.Cups, player.EquippedCup.Value)
		if name then
			cands[#cands + 1] = { cost = CupsConfig.Skins[name].Price, buy = function()
				return buySkin("Cup", CupsConfig, player.Cups, Remotes.BuyCup, Remotes.EquipCup, player.EquippedCup)
			end }
		end
	end
	if (cool.Dealer or 0) < os.clock() then
		local name = bestSkin(DealersConfig, player.OwnedDealers, player.EquippedDealer.Value)
		if name then
			cands[#cands + 1] = { cost = DealersConfig.Skins[name].Price, buy = function()
				return buySkin("Dealer", DealersConfig, player.OwnedDealers, Remotes.BuyDealer, Remotes.EquipDealer, player.EquippedDealer)
			end }
		end
	end
	table.sort(cands, function(a, b)
		return a.cost < b.cost
	end)
	if cands[1] then
		return cands[1].buy()
	end
	return false
end

local function upgradeLoop(mine)
	while genUpgrade == mine do
		local good, did = pcall(upgradePass)
		if not good then
			warn("[cupzoo] upgrade pass failed:", did)
		end
		task.wait(did and 0.2 or UPGRADE_EVERY)
	end
end

local function setUpgrade(on)
	genUpgrade += 1
	if on then
		task.spawn(upgradeLoop, genUpgrade)
	end
end

-- chomper ---------------------------------------------------------------------
-- Feed the Chomper Infested eggs: 10 feeds fill its bar and the server pays out a tree egg. Own all three
-- trees (cut / ruined / haunted, from tree eggs) and ClaimChomperEvent gives the Chomper animal.
-- The prompt's 16 studs are a client gate: the remote takes no arguments and was accepted from 221 studs
-- away (probed). The server wants the egg HELD ("Hold an Infested egg, then press E to feed it") and paces
-- feeds at ChomperConfig.EatTime, so the loop waits that long after each one.
local FEED_CONFIRM = 2 -- a feed must take an Infested egg off you inside this
local EQUIP_WAIT = 0.15 -- after EquipTool, before the feed
local CLAIM_EVERY = 5 -- how often the event status is read
local FeedChomper = Remotes:WaitForChild("FeedChomper")
local ChomperPayout = Remotes:WaitForChild("ChomperPayout")
local ClaimChomper = Remotes:WaitForChild("ClaimChomperEvent")
local GetChomperStatus = Remotes:WaitForChild("GetChomperEventStatus")
local okCfg, ChomperCfg = pcall(require, ReplicatedStorage.Configs.ChomperConfig)
local feedGap = (okCfg and ChomperCfg.EatTime or 2.05) + 0.1
local genFeed, genClaim = 0, 0
local payoutCon

local function feedLoop(mine)
	local misses = 0
	while genFeed == mine do
		local tool = infestedTools()[1]
		if not tool then
			say("no Infested egg held", true, "chomp")
			task.wait(0.5)
		else
			local char = player.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if hum and tool.Parent ~= char then
				pcall(hum.EquipTool, hum, tool)
				task.wait(EQUIP_WAIT)
			end
			local left, before = #infestedTools(), player:GetAttribute("ChomperFill") or 0
			FeedChomper:FireServer()
			local dl = os.clock() + FEED_CONFIRM
			while genFeed == mine and os.clock() < dl and #infestedTools() >= left do
				task.wait()
			end
			if #infestedTools() < left then
				misses = 0
				stats.fed += 1
				say(("fed %d (bar %d%%), %d Infested left"):format(stats.fed, math.floor((player:GetAttribute("ChomperFill") or 0) * 100 + 0.5), #infestedTools()), true, "chomp")
				task.wait(feedGap)
			else
				misses += 1
				warn("[cupzoo] feed not taken:", tool.Name, "fill", before, "last notice:", lastNote, os.clock() - lastNoteAt < 3 and "(fresh)" or "(old)")
				task.wait(math.min(5, feedGap * (1 + misses)))
			end
		end
	end
end

local function setFeed(on)
	genFeed += 1
	if payoutCon then
		payoutCon:Disconnect()
		payoutCon = nil
	end
	if on then
		-- the game's own listeners play the throw / spit cutscene and a reveal card on every feed and payout.
		-- Mute BEFORE connecting ours; they only draw, nothing is sent back to the server.
		mute(FeedChomper)
		mute(ChomperPayout)
		payoutCon = ChomperPayout.OnClientEvent:Connect(function(id)
			stats.trees += 1
			log("Chomper paid out", tostring(id), "(" .. stats.trees .. " this run)")
		end)
		log("feed on:", #infestedTools(), "Infested eggs held, bar", player:GetAttribute("ChomperFill"))
		local mine = genFeed
		task.spawn(function()
			local good, err = pcall(feedLoop, mine)
			if not good then
				warn("[cupzoo] feed loop died:", err)
			end
		end)
	else
		unmute(FeedChomper)
		unmute(ChomperPayout)
	end
end

-- {Need, Have, Claimed}; the reply may or may not carry a leading true, so take the first table
local function chomperStatus()
	local box
	task.spawn(function()
		local good, a, b = pcall(GetChomperStatus.InvokeServer, GetChomperStatus)
		box = good and (type(a) == "table" and a or type(b) == "table" and b) or false
	end)
	local dl = os.clock() + REPLY_WAIT * 2
	while box == nil and os.clock() < dl do
		task.wait()
	end
	return box or nil
end

local function claimLoop(mine)
	local tries = 0
	while genClaim == mine do
		local st = chomperStatus()
		if st then
			say(("trees %s/%s%s"):format(tostring(st.Have), tostring(st.Need), st.Claimed and ", claimed" or ""), true, "chomp")
			if not st.Claimed and (st.Have or 0) >= (st.Need or 1) then
				tries += 1
				-- ponytail: no client script calls this, so the argument shape is a guess (none). Log what comes back.
				ClaimChomper:FireServer()
				task.wait(2)
				local after = chomperStatus()
				log("ClaimChomperEvent fired, status after:", after and after.Claimed, "last notice:", lastNote)
				if tries >= 3 and not (after and after.Claimed) then
					warn("[cupzoo] claim not taken after 3 tries -- needs a look at the arguments")
					return
				end
			end
		end
		task.wait(CLAIM_EVERY)
	end
end

local function setClaim(on)
	genClaim += 1
	if on then
		task.spawn(claimLoop, genClaim)
	end
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Cup Shuffle Zoo", size = UDim2.fromOffset(560, 430), statusBar = true })
if not Window then
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "egg")
local Buy = Tab:AddLeftGroupbox("Eggs", "egg")
local Zoo = Tab:AddLeftGroupbox("Animals", "paw-print")
local Hands = Tab:AddRightGroupbox("Plot", "layout-grid")
local Up = Tab:AddRightGroupbox("Upgrades", "trending-up")
local Chomp = Tab:AddRightGroupbox("Chomper event", "bug")

local obtainable = EggsConfig.Obtainable()
local eggValues, eggByLabel, eggDefault = {}, {}, {}
for _, cfg in ipairs(obtainable) do
	local label = ("%s (%s)"):format(cfg.name, fmt(cfg.price))
	eggValues[#eggValues + 1] = label
	eggByLabel[label] = cfg.id
	if cfg.tier >= MIN_TIER_DEFAULT then
		eggDefault[#eggDefault + 1] = label
		eggOn[cfg.id] = true -- Value / Default does not fire the callback, so arm by hand
	end
end
for _, m in ipairs(Mutations.ORDER) do
	mutOn[m] = true
end

local buyToggle
buyToggle = Buy:AddToggle("Buy", {
	Text = "自动抽取并购买蛋",
	Tooltip = "重抽经销商的蛋直到是你勾选且在价格框内的蛋，然后立刻用正确杯子购买。开启时静音游戏的杯子控制器",
	Default = false,
	Callback = function(state)
		setBuy(state)
		if state and not muted[GHS] then
			buyToggle:Set(false)
		end
	end,
})
Buy:AddDropdown("Eggs", {
	Text = "要购买的蛋",
	Tooltip = "重抽直到经销商显示这些之一。括号内为价格。只勾选你能支付的最高项会买到更少但更好的蛋",
	Values = eggValues,
	Default = eggDefault,
	Multi = true,
	Callback = function(picked)
		table.clear(eggOn)
		for label in pairs(ticked(picked)) do
			local id = eggByLabel[label]
			if id then
				eggOn[id] = true
			end
		end
	end,
})
Buy:AddDropdown("Mutations", {
	Text = "要购买的突变",
	Tooltip = "突变蛋孵化突变动物（金色 1.25x 收益，最高彩虹 2x）。取消 Normal 可抽到突变蛋出现",
	Values = Mutations.ORDER,
	Default = Mutations.ORDER,
	Multi = true,
	Callback = function(picked)
		table.clear(mutOn)
		for name in pairs(ticked(picked)) do
			mutOn[name] = true
		end
	end,
})
Buy:AddToggle("InfestedOnly", {
	Text = "仅感染蛋（食人花食物）",
	Tooltip = "重抽直到经销商报价在已勾选蛋上带感染标志（约 4% 抽到），然后购买。感染蛋留给 Chomper，永不放置。只勾选便宜蛋：昂贵的感染蛋一样是好食物",
	Default = false,
	Callback = function(state)
		infestedOnly = state
	end,
})
Hands:AddToggle("Place", {
	Text = "自动放置蛋",
	Tooltip = "把持有蛋放到地块空地，最佳等级优先，直到地块蛋上限。无需持有",
	Default = false,
	Callback = setPlace,
})
Hands:AddToggle("Hatch", {
	Text = "自动孵化蛋",
	Tooltip = "计时结束就打开每个蛋（提前会被拒绝）并跳过孵化动画",
	Default = false,
	Callback = setHatch,
})
Zoo:AddToggle("Sell", {
	Text = "自动出售动物",
	Tooltip = "一次一个出售下方勾选稀有度的已存动物。仅当地块满时（有空槽意味着装备最佳会放置它们），且绝不卖比最弱已放置更稀有的动物。不看突变：取消勾选你不要卖的稀有度",
	Default = false,
	Callback = setSell,
})
Zoo:AddDropdown("SellRarity", {
	Text = "要出售的稀有度",
	Tooltip = "开始未勾选任何项。出售会支付动物的售价",
	Values = RARITIES,
	Default = {},
	Multi = true,
	Callback = function(picked)
		table.clear(sellOn)
		for name in pairs(ticked(picked)) do
			sellOn[name] = true
		end
	end,
})
Hands:AddToggle("Equip", {
	Text = "自动装备最佳动物",
	Tooltip = "动物或槽位数量变化时按游戏装备最佳，让强于已放置的孵化动物占据其槽位",
	Default = false,
	Callback = setEquip,
})
Up:AddToggle("Upgrade", {
	Text = "自动升级",
	Tooltip = "购买你能支付的最便宜项：下一个游客（动物园）等级、更好的杯子、更好的经销商。购买后自动装备杯子和经销商。绝不购买仅通行证皮肤和 Robux 渠道",
	Default = false,
	Callback = setUpgrade,
})

Chomp:AddToggle("Feed", {
	Text = "自动喂食人花",
	Tooltip = "从任意位置把持有的感染蛋喂给 Chomper：10 次喂食 = 1 个树蛋。开启上方仅感染蛋以购买它们。开启时静音喂食/结算过场",
	Default = false,
	Callback = setFeed,
})
Chomp:AddToggle("Claim", {
	Text = "自动领取食人花",
	Tooltip = "拥有全部三棵树（砍伐、废弃、闹鬼）时立刻领取 Chomper 动物。树蛋来自喂食，自动放置 + 自动孵化会把它们变成树",
	Default = false,
	Callback = setClaim,
})

local function eggStatus()
	local base = myBase()
	local eggs = base and base:FindFirstChild("Eggs")
	return ("%d held, %d/%d placed"):format(heldCount(), eggs and #eggs:GetChildren() or 0, base and base:GetAttribute("EggCapacity") or 0)
end

local conns = {}
local note, buyNote, chompNote = "idle", "off", "off"
local nextStrip = 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	if pending.now then
		note, pending.now = pending.now, nil
	end
	if pending.buy then
		buyNote, pending.buy = pending.buy, nil
	end
	if pending.chomp then
		chompNote, pending.chomp = pending.chomp, nil
	end
	local now = os.clock()
	if now < nextStrip then
		return
	end
	nextStrip = now + 0.5
	pcall(Window.SetStatus, Window, { -- ponytail: thrown "lacking capability Plugin" when loaded through the bridge; silence, not fix
		{ "Cash", fmt(money.Value) },
		{ "Eggs", eggStatus() },
		{ "Bought", stats.bought .. (stats.lost > 0 and (" (" .. stats.lost .. " lost)") or "") },
		{ "Rolls", stats.rolls },
		{ "Opened", stats.hatched },
		{ "Sold", stats.sold },
		{ "Fed", stats.fed .. " (" .. stats.trees .. " tree eggs)" },
		{ "Buy", buyNote },
		{ "Chomper", chompNote },
		{ "Now", note },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("CupShuffleZoo", {})

local VirtualUser = game:GetService("VirtualUser")
table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

-- close ----------------------------------------------------------------------
local function stopAll()
	setBuy(false) -- ExitGame + hands the game's cup controller back
	setPlace(false)
	setHatch(false) -- hands the hatch cutscene back
	setEquip(false)
	setSell(false)
	setUpgrade(false)
	setFeed(false) -- hands the feed / payout cutscene back
	setClaim(false)
	noteCon:Disconnect()
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().cupZooStop = nil
end)

getgenv().cupZooStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().cupZooStop = nil
end
