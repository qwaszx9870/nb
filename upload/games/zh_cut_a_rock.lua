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

--[[ Cut a Rock -- glide to the deepest room, fill the pocket with its best rocks, Home, sell, upgrade (113742027864370)

     FARM    : glides to the room picked in the dropdown (default Room 39, Supreme rocks) at ~2500 studs/s,
               grabs the best veins first and, if the pocket still has room, carries on one room up at a time.
               Then Home the way the game's Q button does it (its own TeleportTargets.TryLocal + BaseaIsinlanEvent),
               which empties the pocket into the backpack. A trip is a few seconds.
               The server does not gate a room by depth: MaximumRoom 4 grabbed in Room 10 and Room 39 (probed).
               Veins come back on their own (all enabled again a few minutes later), so the deepest room stays best.
     SELL    : SellEvent("SellAll") whenever the backpack holds something. Position-free (paid from 137 studs, probed).
               Every sale is x2 on this account (the reply's carpan). Rocks sitting in a machine are not in the backpack.
     UPGRADE : cheapest affordable first, across: Pocket (more rocks per trip), each owned machine's level
               (cut time / 5 per level), Eyesight. All remotes, nothing walks.
     PICKAXE : buys the best money pickaxe you can afford that beats the best one you own (buying equips it),
               then equips the best owned. Limited / Robux pickaxes are never touched.

     Movement (Z.moves 2026-11-01): a CFrame jump is undone (5 studs reverted), a glide held at 220 studs/s and later
     at 600 / 1500 / 3000 studs/s over 1500-2400 studs. The landing is the room floor (centre - 16) so you don't fall.
     Grab range: the server took a vein 25 studs away and refused 36, so most of a room is reached from its centre.
     fireproximityprompt skips the 0.75s hold. The core inside a rock is rolled at pickup (MalzemeAdi).
     Measured 2026-11-01, pocket 18-19: a trip is ~7s (Room 39 then 38, ~0.25s a grab, Home 0.3s), ~745Qi a minute
     with Sell on. Hand play from Room 2 had this account at 2.4K. Survives a death mid-trip and a full backpack.

     Probed and dead: InstantCutEvent "buy" / InstantBreakEvent "buy" are Robux (dev products). A cut has no free skip,
     only machine levels. PickaxeRobuxEvent, LimitedSatinAl, StarterPackSatinAl, DoublePowerSatinAl: Robux, unwired.
     Machine collect is range-gated (18 studs ok, 27 refused); auto cut was left out: +~5% on top of raw selling.
     Batch pickup: 4 veins fired together, 1 taken, so grabs stay one at a time.

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().cutRockStop() ]]

-- config ---------------------------------------------------------------------
local GLIDE_SPEED = 2500 -- studs/s. 3000 held over 2400 studs; lower it if trips start landing short
local GLIDE_SLOW = 400 -- a leg that did not arrive is flown again at this speed
local ARRIVE = 25 -- a glide that ends this close counts as arrived (it is also the grab range)
local FLOOR_DROP = 16 -- a room's CenterPosition is this far above where you stand on its floor
local GRAB_RANGE = 22 -- veins further than this get a short glide first. The server took 25 and refused 36
local GRAB_OFFSET = 6 -- that glide stops this far from the vein, towards the room centre, so you don't land in the mesh
local GRAB_WAIT = 1.5 -- a pickup must show up in the pocket inside this
local PRESS_GAP = 0.05 -- between prompt fires while waiting for one pickup (a pickup lands in ~0.15s)
local STREAM_WAIT = 4 -- a room you just arrived at streams its veins in; wait at most this long
local MAX_ROOMS = 6 -- a trip tries at most this many rooms (the picked one, then upward) to fill the pocket
local HOME_WAIT = 4 -- after Home, the pocket must empty into the backpack inside this
local BAG_ROOM = 200 -- the backpack's cap (CantaAyarlari.KAPASITE); read live when it can be
local SELL_EVERY = 1 -- how often Auto Sell looks at the backpack
local UPGRADE_EVERY = 1 -- between upgrade passes
local STUCK_AFTER = 30 -- the watchdog says "stuck" when one step lasts longer than this

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().cutRockStop then
	getgenv().cutRockStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[cutrock]", ...)
end

-- Drained from a Heartbeat: a loop thread that writes to the window throws "lacking capability Plugin".
local pending, lastSaid = nil, nil
local function say(msg)
	pending = msg
	if msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

-- game -----------------------------------------------------------------------
local RockList = require(ReplicatedStorage:WaitForChild("ARockList"))
local UpgradePrice = require(ReplicatedStorage:WaitForChild("UpgradePrice"))
local MachineData = require(ReplicatedStorage:WaitForChild("MachineLevelData"))
local PickaxeList = require(ReplicatedStorage:WaitForChild("PickaxeList"))
local TeleportTargets = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("TeleportTargets"))
local okFmt, FormatNumber = pcall(require, ReplicatedStorage:FindFirstChild("FormatNumber"))

local SellEvent = ReplicatedStorage:WaitForChild("SellEvent")
local HomeEvent = ReplicatedStorage:WaitForChild("BaseaIsinlanEvent")
local UpgradeEvent = ReplicatedStorage:WaitForChild("UpgradeEvent")
local LevelUpMachineEvent = ReplicatedStorage:WaitForChild("LevelUpMachineEvent")
local PickaxeBuyEvent = ReplicatedStorage:WaitForChild("PickaxeBuyEvent")
local PickaxeEquipEvent = ReplicatedStorage:WaitForChild("PickaxeEquipEvent")

local Cep = player:WaitForChild("Cep") -- the pocket: what a trip carries
local Envanter = player:WaitForChild("Envanter") -- the backpack: where Home puts it, what Sell sells
local money = player:WaitForChild("Statlar"):WaitForChild("Money")
local owned = player:WaitForChild("KazmaSahipligi") -- pickaxe levels owned, one child per level
local Rooms = workspace:WaitForChild("Rooms")

local function fmt(n)
	if okFmt and FormatNumber then
		local ok, s = pcall(FormatNumber.format_number, n)
		if ok then
			return s
		end
	end
	return tostring(math.floor(n))
end

-- rarity -> rank by raw price (ARockList order is cheapest first). Limited rocks share a rarity name's slot by price.
local rankOf = {}
for _, r in ipairs(RockList.All) do
	rankOf[r.Name] = r.Price
end
assert((rankOf.Supreme or 0) > (rankOf.Mythic or 0) and (rankOf.Mythic or 0) > (rankOf.Common or 0), "rarity rank order")

local function pocketCap()
	return (player:GetAttribute("PocketLevel") or 1) + (player:GetAttribute("is_bought_bag_bonus") == true and 1 or 0)
end
local function bagCap()
	return Envanter:GetAttribute("Kapasite") or BAG_ROOM
end
-- items the game counts: one being deleted carries _SilinmeBekliyor
local function count(folder)
	local n = 0
	for _, c in ipairs(folder:GetChildren()) do
		if c:GetAttribute("_SilinmeBekliyor") ~= true then
			n += c:GetAttribute("Agirlik") or 1
		end
	end
	return n
end

local function myBase()
	local bases = workspace:FindFirstChild("Models") and workspace.Models:FindFirstChild("Bases")
	for _, b in ipairs(bases and bases:GetChildren() or {}) do
		if b:GetAttribute("OwnerUserId") == player.UserId then
			return b
		end
	end
	return nil
end

local function root()
	local ch = player.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if not (hum and hum.Health > 0) then
		return nil
	end
	return ch:FindFirstChild("HumanoidRootPart")
end

-- breadcrumb + watchdog ------------------------------------------------------
local crumb, crumbAt = "idle", os.clock()
local function step(name)
	crumb, crumbAt = name, os.clock()
end

-- travel ---------------------------------------------------------------------
-- A jump is undone by the server, a glide is not: lerp the root along the line every Heartbeat with the velocity
-- zeroed, so gravity can't pull it off. Judged on where you end up, never on the loop finishing.
local function glide(pos, speed, alive)
	local r = root()
	if not r then
		return false
	end
	local from = r.Position
	local total = (pos - from).Magnitude
	local done = 0
	while done < total and alive() do
		local dt = RunService.Heartbeat:Wait()
		r = root()
		if not r then
			return false
		end
		done = math.min(total, done + speed * dt)
		r.CFrame = CFrame.new(from:Lerp(pos, total > 0 and done / total or 1))
		r.AssemblyLinearVelocity = Vector3.zero
	end
	r = root()
	return r ~= nil and (r.Position - pos).Magnitude < ARRIVE
end

local function travel(pos, alive)
	if glide(pos, GLIDE_SPEED, alive) then
		return true
	end
	return alive() and glide(pos, GLIDE_SLOW, alive)
end

-- The game's own Home (Q): it pivots you itself and tells the server, which keeps the move.
local function goHome()
	local ch, base = player.Character, myBase()
	if not (ch and base) then
		return false
	end
	local ok = TeleportTargets.TryLocal(ch, TeleportTargets.BaseEntryCFrame(base, ch))
	HomeEvent:FireServer(ok)
	local dl = os.clock() + HOME_WAIT
	while count(Cep) > 0 and os.clock() < dl do
		task.wait(0.1)
	end
	return count(Cep) == 0
end

-- farm -----------------------------------------------------------------------
local farm = { on = false, gen = 0, room = 39 }
local stats = { trips = 0, rocks = 0, sold = 0, earned = 0, ups = 0, picks = 0, startMoney = 0, startAt = os.clock() }

local function veinsIn(room)
	local out = {}
	local rocks = room:FindFirstChild("Rocks")
	for _, v in ipairs(rocks and rocks:GetChildren() or {}) do
		local pr = v:FindFirstChildWhichIsA("ProximityPrompt", true)
		if pr and pr.Enabled and pr.Parent:IsA("BasePart") then
			out[#out + 1] = { model = v, prompt = pr, part = pr.Parent, value = rankOf[v:GetAttribute("Rarity")] or 0 }
		end
	end
	table.sort(out, function(a, b)
		return a.value > b.value
	end)
	return out, rocks and #rocks:GetChildren() or 0
end

local function grab(v, floorY, centre, alive)
	local r = root()
	if not r then
		return false
	end
	if (v.part.Position - r.Position).Magnitude > GRAB_RANGE then
		local flat = Vector3.new(centre.X - v.part.Position.X, 0, centre.Z - v.part.Position.Z)
		local spot = Vector3.new(v.part.Position.X, floorY, v.part.Position.Z)
			+ (flat.Magnitude > 0 and flat.Unit * GRAB_OFFSET or Vector3.zero)
		if not travel(spot, alive) then
			return false
		end
	end
	local n0 = Cep:GetChildren()
	local dl = os.clock() + GRAB_WAIT
	repeat
		pcall(fireproximityprompt, v.prompt)
		task.wait(PRESS_GAP)
	until #Cep:GetChildren() > #n0 or os.clock() > dl or not alive()
	return #Cep:GetChildren() > #n0
end

local function trip(alive)
	local t0 = os.clock()
	local cap = pocketCap()
	local roomNo = farm.room
	for _ = 1, MAX_ROOMS do
		if count(Cep) >= cap or roomNo < 0 or not alive() then
			break
		end
		local room = Rooms:FindFirstChild("Room_" .. roomNo)
		local centre = room and room:GetAttribute("CenterPosition")
		if centre then
			local floorY = centre.Y - FLOOR_DROP
			step("glide to Room " .. roomNo)
			if travel(Vector3.new(centre.X, floorY, centre.Z), alive) then
				step("stream Room " .. roomNo)
				local veins, total = veinsIn(room)
				local dl = os.clock() + STREAM_WAIT
				while #veins < total and os.clock() < dl and alive() do
					task.wait(0.2)
					veins, total = veinsIn(room)
				end
				-- one at a time: fired at 4 veins together, the server took 1 (probed)
				for _, v in ipairs(veins) do
					if count(Cep) >= cap or not alive() then
						break
					end
					step("grab " .. tostring(v.model:GetAttribute("Rarity")) .. " in Room " .. roomNo)
					if grab(v, floorY, centre, alive) then
						stats.rocks += 1
					end
				end
			else
				say(("glide to Room %d did not arrive"):format(roomNo))
			end
		end
		roomNo -= 1
	end
	if count(Cep) == 0 then
		return false
	end
	step("home")
	local got, tHome = count(Cep), os.clock()
	if not goHome() then
		say("Home did not empty the pocket (backpack full?)")
		return false
	end
	stats.trips += 1
	say(("trip %d: %d rocks home in %.1fs (home %.1fs), bag %d/%d"):format(
		stats.trips,
		got,
		os.clock() - t0,
		os.clock() - tHome,
		count(Envanter),
		bagCap()
	))
	return true
end

local function setFarm(state)
	farm.on = state
	farm.gen += 1
	local mine = farm.gen
	if not state then
		step("idle")
		say("farm off")
		return
	end
	local function alive()
		return farm.on and farm.gen == mine
	end
	task.spawn(function()
		while alive() do
			if count(Envanter) + pocketCap() > bagCap() then
				step("bag full")
				say("backpack full: turn on Auto Sell or sell by hand")
				task.wait(1)
			elseif root() == nil then
				step("respawn")
				task.wait(1)
			else
				local ok, err = pcall(trip, alive)
				if not ok then
					say("trip error: " .. tostring(err))
					task.wait(1)
				elseif not err then
					task.wait(0.5)
				end
			end
			task.wait()
		end
	end)
end

-- sell -----------------------------------------------------------------------
local sell = { on = false, gen = 0 }
local sellCon = SellEvent.OnClientEvent:Connect(function(kind, info)
	if kind == "Satildi" and type(info) == "table" then
		stats.sold += info.adet or 0
		stats.earned += info.kazanc or 0
	end
end)

local function setSell(state)
	sell.on = state
	sell.gen += 1
	local mine = sell.gen
	if not state then
		return
	end
	task.spawn(function()
		while sell.on and sell.gen == mine do
			if count(Envanter) > 0 then
				pcall(SellEvent.FireServer, SellEvent, "SellAll")
			end
			task.wait(SELL_EVERY)
		end
	end)
end

-- upgrade --------------------------------------------------------------------
local up = { on = false, gen = 0, seq = 0 }

-- owned machines: their CutMachinePrompt is enabled (locked / unbought slots keep it off)
local function machines()
	local out, base = {}, myBase()
	for _, d in ipairs(base and base:GetDescendants() or {}) do
		if d:IsA("ProximityPrompt") and d.Name == "CutMachinePrompt" and d.Enabled then
			local node = d:FindFirstChild("MakineNode")
			if node and node.Value then
				out[#out + 1] = node.Value
			end
		end
	end
	return out
end

-- every upgrade on offer: { name, cost, buy }; the pass buys the cheapest affordable one
local function offers()
	local list = {}
	local pocket = player:GetAttribute("PocketLevel") or 1
	local pc = UpgradePrice.pocket_price[pocket + 1]
	if pc then
		list[#list + 1] = { "Pocket " .. (pocket + 1), pc, function(seq)
			UpgradeEvent:FireServer("Pocket", seq)
		end }
	end
	local sight = player:GetAttribute("Sight") or 1
	local sc = UpgradePrice.sight_price[sight + 1]
	if sc then
		list[#list + 1] = { "Eyesight " .. (sight + 1), sc, function(seq)
			UpgradeEvent:FireServer("Eyesight", seq)
		end }
	end
	for _, m in ipairs(machines()) do
		local lvl = m:GetAttribute("Seviye") or 1
		local cost = m:GetAttribute("SonrakiSeviyeFiyati") or MachineData.Fiyatlar[lvl + 1]
		if cost and lvl < (MachineData.MaksSeviye or 20) then
			list[#list + 1] = { ("Machine %s L%d"):format(tostring(m:GetAttribute("YuvaNo")), lvl + 1), cost, function(seq)
				LevelUpMachineEvent:FireServer(m, seq)
			end }
		end
	end
	table.sort(list, function(a, b)
		return a[2] < b[2]
	end)
	return list
end

local function setUpgrade(state)
	up.on = state
	up.gen += 1
	local mine = up.gen
	if not state then
		return
	end
	task.spawn(function()
		while up.on and up.gen == mine do
			local o = offers()[1]
			if o and o[2] <= money.Value then
				up.seq += 1
				local ok = pcall(o[3], up.seq)
				if ok then
					stats.ups += 1
					say(("bought %s for %s"):format(o[1], fmt(o[2])))
				end
				task.wait(0.3) -- let the attribute land before pricing the next level
			else
				task.wait(UPGRADE_EVERY)
			end
		end
	end)
end

-- pickaxe --------------------------------------------------------------------
local pick = { on = false, gen = 0, seq = 0 }

local function bestOwned()
	local best = 0
	for _, c in ipairs(owned:GetChildren()) do
		best = math.max(best, tonumber(c.Name) or 0)
	end
	return best
end

local function setPick(state)
	pick.on = state
	pick.gen += 1
	local mine = pick.gen
	if not state then
		return
	end
	task.spawn(function()
		while pick.on and pick.gen == mine do
			local best = bestOwned()
			local target
			for _, p in ipairs(PickaxeList.Normal) do
				if p.Seviye > best and (p.Price or 0) > 0 and p.Price <= money.Value then
					if not target or p.Seviye > target.Seviye then
						target = p
					end
				end
			end
			if target then
				pcall(PickaxeBuyEvent.FireServer, PickaxeBuyEvent, target.Seviye)
				local dl = os.clock() + 2
				while not owned:FindFirstChild(tostring(target.Seviye)) and os.clock() < dl do
					task.wait(0.1)
				end
				if owned:FindFirstChild(tostring(target.Seviye)) then
					stats.picks += 1
					say(("bought pickaxe %s for %s"):format(target.Name, fmt(target.Price)))
				end
			end
			-- buying equips what was bought; make sure the best owned is the one in hand
			best = bestOwned()
			if player:GetAttribute("KusanilanKazma") ~= best and best > 0 then
				pick.seq += 1
				pcall(PickaxeEquipEvent.FireServer, PickaxeEquipEvent, best, pick.seq)
			end
			task.wait(UPGRADE_EVERY)
		end
	end)
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Cut a Rock", statusBar = true })
if not Window then
	sellCon:Disconnect()
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "pickaxe")
local Farm = Tab:AddLeftGroupbox("Rooms", "gem")
local Shop = Tab:AddRightGroupbox("Sell & upgrade", "trending-up")

-- one label per room, deepest first, with the rarities seen there when the panel was built
local roomValues, roomByLabel = {}, {}
local deepest = 0
for _, r in ipairs(Rooms:GetChildren()) do
	local n = tonumber(r.Name:match("^Room_(%d+)$"))
	if n then
		deepest = math.max(deepest, n)
	end
end
for n = deepest, 0, -1 do
	local room = Rooms:FindFirstChild("Room_" .. n)
	local best, bv = nil, -1
	for _, v in ipairs(room and room:FindFirstChild("Rocks") and room.Rocks:GetChildren() or {}) do
		local rar = v:GetAttribute("Rarity")
		if rar and (rankOf[rar] or 0) > bv then
			best, bv = rar, rankOf[rar] or 0
		end
	end
	local label = ("Room %d%s"):format(n, best and (" (" .. best .. ")") or "")
	roomValues[#roomValues + 1] = label
	roomByLabel[label] = n
end
farm.room = deepest

Farm:AddDropdown("Room", {
	Text = "房间",
	Tooltip = "行程起点。最深 = 最佳岩石。之后口袋不满则向上多走一个房间",
	Values = roomValues,
	Default = roomValues[1],
	Callback = function(label)
		farm.room = roomByLabel[label] or farm.room
	end,
})
Farm:AddToggle("Farm", {
	Text = "自动刷房间",
	Tooltip = "滑到房间，抓最好的石头直到口袋满，然后回家（Q）。重复",
	Default = false,
	Callback = function(state)
		local ok, err = pcall(setFarm, state)
		if not ok then
			say("farm failed to start: " .. tostring(err))
		end
	end,
})
Farm:AddButton({
	Text = "立即回家",
	Func = function()
		task.spawn(goHome)
	end,
})
Shop:AddToggle("Sell", {
	Text = "自动出售",
	Tooltip = "背包有东西时立刻出售整个背包（游戏全部出售）。任意位置生效。锁定的岩石和机器中的岩石保留",
	Default = false,
	Callback = setSell,
})
Shop:AddToggle("Upgrade", {
	Text = "自动升级",
	Tooltip = "购买你能支付的最便宜项：下一个口袋等级、每台已有机器的下一级、下一个视力",
	Default = false,
	Callback = setUpgrade,
})
Shop:AddToggle("Pickaxe", {
	Text = "自动购买镐",
	Tooltip = "购买你能支付、强于你现有且最好的赚钱镐，并保持最佳装备。绝不购买 Robux 和限定镐",
	Default = false,
	Callback = setPick,
})

local conns = { sellCon }
local note, nextStrip = "idle", 0
stats.startMoney = money.Value
table.insert(conns, RunService.Heartbeat:Connect(function()
	if pending then
		note, pending = pending, nil
	end
	local now = os.clock()
	if now < nextStrip then
		return
	end
	nextStrip = now + 0.5
	if farm.on and now - crumbAt > STUCK_AFTER then
		crumbAt = now
		log("WARN stuck at: " .. crumb)
	end
	local mins = math.max((now - stats.startAt) / 60, 1 / 60)
	pcall(Window.SetStatus, Window, {
		{ "Cash", fmt(money.Value) },
		{ "/min", fmt(stats.earned / mins) },
		{ "Pocket", ("%d/%d"):format(count(Cep), pocketCap()) },
		{ "Bag", ("%d/%d"):format(count(Envanter), bagCap()) },
		{ "Trips", stats.trips },
		{ "Sold", stats.sold },
		{ "Now", farm.on and crumb or note },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("CutARock", {})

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
	setSell(false)
	setUpgrade(false)
	setPick(false)
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().cutRockStop = nil
end)

getgenv().cutRockStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().cutRockStop = nil
end
