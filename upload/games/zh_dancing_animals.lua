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

--[[ Dancing Animals -- roll eggs, collect crates, cash them in

     RARITY : the floor. "Legendary" means Legendary and everything above it.
     ROLL   : spams the egg dispenser, and STOPS while an egg at/above RARITY is
              sitting on the belt -- rolling again would throw it away
     BUY    : buys that egg, which clears the belt and lets ROLL carry on
     GRAB   : walks to the crate stack on your plot and picks up the crate
     SELL   : carries it to the sell area and cashes it in

     PLACE  : an egg only cooks once it is in a slot -- puts them in the nursery
     HATCH  : cracks one the moment the server flags it ready
     EQUIP  : sorts the slots above the nursery, strongest animal in slot 1

     Big Pet tab -- FOOD buys from the shop's stock, FEED walks it to the dance floor.
     Both need the Giant Pet unlocked ($10M prompt on the BigDanceFloor).

     Everything on is the whole chain: roll to your rarity floor, buy, cook, hatch,
     sort by earnings, and sell crates to pay for it. Anti-afk is always on.

     Two things take turns rather than run free: the loops that MOVE you (grab, sell,
     feed) and the ones that talk to PlacementService (equip, place, hatch). Both are
     shared resources -- one body, one server rate limit.

     Executor only (WindUI comes in over HttpGet). Stop: getgenv().dancingAnimalsStop()
     or the red button. ]]

-- config ---------------------------------------------------------------------
local ROLL_MIN = 0.1 -- floor for the roll rate; the game itself clamps to [0.1, 1]
local SETTLE = 0.35 -- seconds after a teleport before a prompt counts. Raise if a
-- grab/sell "silently doesn't take" -- that is the server still
-- seeing you at the old position.
local POLL = 0.1 -- beat while holding a prompt down
local CRATE_WAIT = 1 -- seconds between grab/sell cycles, and the slider's default
local CRATE_WAIT_MAX = 5 -- top of the slider. Past this you are just idling on a full plot.
local GRAB_TIMEOUT = 3 -- give up on a grab after this; the stack was probably empty
local SELL_TIMEOUT = 5 -- selling plays an animation, so it needs longer than a grab
local NEAR = 8 -- already this close? skip the teleport, we are in prompt range
local BIGPET_WAIT = 1 -- between food buys and feeds. Buying spends cash; feeding is free
-- but the server may rate-limit it, so they share one interval.
local EQUIP_WAIT = 1 -- between equip passes. A pass now sorts the whole floor, so this
-- is idle time once sorted, not per-slot cost.
local NURSERY = 2 -- slider default: slots held back at the weak end for eggs to hatch in
local NURSERY_MAX = 5 -- top of that slider
local SELL_BATCH = 20 -- uuids per Sell call; keeps one mistake from dumping everything
local SELL_WAIT = 5 -- between sell passes. Destructive, so it runs lazily.
local GAP_MIN = 0.25 -- placement calls self-tune between these two. The server rate-limits
local GAP_MAX = 3 -- them and says "Interacting too fast"; rather than guess its
-- threshold, back off on that answer and creep back down after.

local Players = game:GetService("Players")
local Stats = game:GetService("Stats")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer
local ping = Stats.Network.ServerStatsItem["Data Ping"]

if getgenv and getgenv().dancingAnimalsStop then
	getgenv().dancingAnimalsStop() -- re-running must not stack a second panel/loop
end

local running = true
local conns = {} -- every live connection; stop() walks this

if not fireproximityprompt then
	warn("[DancingAnimals] no fireproximityprompt -- GRAB and SELL will do nothing")
end

-- anti-afk -------------------------------------------------------------------
-- Roblox kicks after ~20 min without input, which is exactly how an overnight run ends.
-- A right-click through VirtualUser counts as input without touching the game. Two
-- triggers, because relying on Idled alone means one missed event costs the session:
--   * every 60s regardless, so the idle timer never gets near 20 min
--   * on Idled, which is the last warning before the kick
local hasVU, vu = pcall(game.GetService, game, "VirtualUser")
local hasVIM, vim = pcall(game.GetService, game, "VirtualInputManager")

-- Two input paths: a client that ignores one may still honour the other.
local function nudge(why)
	if hasVU then
		-- Down+Up beats ClickButton2: some clients ignore the one-shot version.
		local cf = workspace.CurrentCamera and workspace.CurrentCamera.CFrame or CFrame.new()
		pcall(function()
			vu:CaptureController()
			vu:Button2Down(Vector2.new(0, 0), cf)
			task.wait(0.05)
			vu:Button2Up(Vector2.new(0, 0), cf)
		end)
	end
	if hasVIM then
		pcall(function()
			vim:SendMouseButtonEvent(0, 0, 1, true, game, 0) -- right button, harmless
			vim:SendMouseButtonEvent(0, 0, 1, false, game, 0)
		end)
	end
	print(("[DancingAnimals] anti-afk nudge (%s) at %ds uptime"):format(why, math.floor(os.clock())))
end

table.insert(conns, player.Idled:Connect(function()
	nudge("Idled") -- Roblox's own idle warning: ~20 min without input it accepted
end))

task.spawn(function()
	while running do
		task.wait(60)
		if running then
			nudge("timer")
		end
	end
end)

-- Last line of defence. Whatever the disconnect reason -- idle kick, the game's own AFK
-- check, a network drop -- the error prompt shows up in CoreGui. Rejoin on sight.
-- ponytail: covers every cause at once instead of diagnosing which one fired.
task.spawn(function()
	local ok, overlay = pcall(function()
		local gui = game:GetService("CoreGui"):WaitForChild("RobloxPromptGui", 10)
		return gui and gui:WaitForChild("promptOverlay", 10)
	end)
	if not (ok and overlay) then
		-- Timeout rather than block forever, so a missing prompt GUI is visible, not silent.
		warn("[DancingAnimals] rejoin-on-disconnect NOT armed (no CoreGui.RobloxPromptGui.promptOverlay)")
		return
	end
	print("[DancingAnimals] anti-afk armed | VirtualUser", hasVU and "ok" or "MISSING", "| rejoin ok")
	table.insert(conns, overlay.ChildAdded:Connect(function(child)
		if child.Name:find("ErrorPrompt") then
			warn("[DancingAnimals] disconnected - rejoining")
			pcall(function()
				game:GetService("TeleportService"):Teleport(game.PlaceId, player)
			end)
		end
	end))
end)

-- world ----------------------------------------------------------------------
-- Every part we need lives under LocalPlayer.Plot, an ObjectValue the game keeps
-- pointed at your plot. That beats scanning PlotsContainer for OwnerUserId, and it
-- re-resolves for free after a rebirth or a plot swap.
local function plot()
	local ov = player:FindFirstChild("Plot")
	return ov and ov:IsA("ObjectValue") and ov.Value or nil
end

-- Recursive by name rather than the full path (Plot.Container.Components.SellCrates):
-- the names are what the game's own controllers look up, the nesting is not.
local function part(name)
	local p = plot()
	return p and p:FindFirstChild(name, true) or nil
end

local function tpTo(pos)
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then
		return false
	end
	if (hrp.Position - pos).Magnitude > NEAR then
		hrp.CFrame = CFrame.new(pos + Vector3.new(0, 3, 0))
		-- Round trip, doubled: the server has to receive the move AND have replied
		-- before it will credit a prompt at the new position.
		task.wait(math.max(SETTLE, ping:GetValue() * 4 / 1000))
	end
	while player.GameplayPaused do -- streaming: the plot is not loaded yet
		task.wait(0.1)
	end
	return player.Character ~= nil
end

-- Grab, Sell and Feed each teleport somewhere different and then hold a prompt down. Run
-- loose they yank the character out from under each other mid-hold, and every one of them
-- burns its timeout. There is one body, so they take turns using it.
local moving = false

local function exclusive(fn)
	return function(alive)
		while moving do
			task.wait()
		end
		moving = true
		local ok, err = pcall(fn, alive) -- release on every path, thrown ones included
		moving = false
		if not ok then
			warn("[DancingAnimals]", err)
		end
	end
end

-- The crate is a Tool carrying its cash value in a TotalValue attribute. Matching the
-- attribute rather than the name "Crates" also skips eggs, food and potions, which are
-- Tools too.
local function crate()
	for _, holder in ipairs({ player.Character, player:FindFirstChildOfClass("Backpack") }) do
		if holder then
			for _, t in ipairs(holder:GetChildren()) do
				if t:IsA("Tool") and t:GetAttribute("TotalValue") then
					return t
				end
			end
		end
	end
	return nil
end

-- remotes --------------------------------------------------------------------
-- Knit: ReplicatedStorage.Knit.Services.<Service>.RE|RF.<Name>
local function remote(service, kind, name)
	local node = ReplicatedStorage:FindFirstChild("Knit")
	for _, step in ipairs({ "Services", service, kind, name }) do
		node = node and node:FindFirstChild(step)
	end
	if not node then
		warn(("[DancingAnimals] %s.%s.%s is gone -- re-run spy.lua"):format(service, kind, name))
	end
	return node
end

-- Knit's client wrapper is Ser.Serialize + FireServer, and Ser is the identity for the
-- strings and plain tables these remotes carry -- so talking to the raw RemoteEvent /
-- RemoteFunction is exactly what the game's own controllers do.

-- eggs -----------------------------------------------------------------------

-- The game's own data, rather than a copy of it that goes stale on the next update.
-- Rarities entries carry a Rank (Common 1 .. Exclusive 9), which is what makes
-- "Legendary or better" a comparison instead of a hardcoded list.
-- Indexing inside the closure, not as the pcall argument: `ReplicatedStorage.Data` on a
-- game that moved it throws before pcall ever runs.
local okEggs, Eggs = pcall(function()
	return require(ReplicatedStorage.Data.Eggs)
end)
local okRar, Rarities = pcall(function()
	return require(ReplicatedStorage.Data.Rarities)
end)
if not (okEggs and okRar) then
	warn("[DancingAnimals] ReplicatedStorage.Data.Eggs/Rarities missing -- rarity filter is off")
	Eggs, Rarities = {}, {}
end

-- Dropdown values built from Rarities itself, so a rarity added by an update shows up
-- here without touching this file.
local RARITIES = { "Any" }
do
	local ranked = {}
	for name, r in pairs(Rarities) do
		if type(r) == "table" and tonumber(r.Rank) then
			table.insert(ranked, { name = name, rank = r.Rank })
		end
	end
	table.sort(ranked, function(a, b)
		return a.rank < b.rank
	end)
	for _, r in ipairs(ranked) do
		table.insert(RARITIES, r.name)
	end
end

local function rankOf(name)
	local r = Rarities[name]
	return type(r) == "table" and tonumber(r.Rank) or 0
end

-- What is on the belt right now. Seeded once from the server, then kept current off
-- the same two events the game's own conveyor listens to -- so the check below costs
-- nothing per tick, and reacts before the roll-reveal animation has finished playing.
local currentEgg = nil
do
	local get = remote("EggConveyorService", "RF", "GetCurrentEgg")
	if get then
		local ok, info = pcall(get.InvokeServer, get)
		currentEgg = ok and type(info) == "table" and info or nil
	end
	local spawned, removed = remote("EggConveyorService", "RE", "EggSpawned"), remote("EggConveyorService", "RE", "RemoveEgg")
	if spawned then
		table.insert(
			conns,
			spawned.OnClientEvent:Connect(function(info)
				if type(info) == "table" then
					currentEgg = info
				end
			end)
		)
	end
	if removed then
		table.insert(
			conns,
			removed.OnClientEvent:Connect(function(uuid)
				if currentEgg and currentEgg.UUID == uuid then
					currentEgg = nil -- bought, by us or by whoever
				end
			end)
		)
	end
end

-- Rank of the egg on the belt, 0 when the belt is empty or the id is unknown.
local function currentRank()
	local egg = currentEgg and Eggs[currentEgg.Id]
	local r = egg and egg.Rarity
	return type(r) == "table" and tonumber(r.Rank) or 0
end

-- animals --------------------------------------------------------------------
-- The game's own scoring: (Earnings + Level * IncreasePerLevel) * mutations * cash
-- multiplier. It is named ForTool but it only reads attributes, and a pet Tool in your
-- bag and a PlacedModel on a dance floor carry the SAME four (PetId, Level, UUID,
-- Mutation) -- so one function ranks the bench and the floor on the same scale.
local okEarn, PetEarnings = pcall(function()
	return require(ReplicatedStorage.Shared.Helpers.PetEarnings)
end)
if not okEarn then
	warn("[DancingAnimals] PetEarnings helper missing -- Auto Equip is off")
	PetEarnings = nil
end

-- Pets carries the rarity, which is what keeps Auto Sell off the irreplaceable ones.
local okPets, Pets = pcall(function()
	return require(ReplicatedStorage.Data.Pets)
end)
if not okPets then
	warn("[DancingAnimals] Data.Pets missing -- Auto Sell is off, it cannot check rarity")
	Pets = nil
end

-- Rarity entries are sometimes the table and sometimes just its name; the game's own
-- collectors normalise the same way.
local function petRarity(inst)
	local d = Pets and Pets[inst:GetAttribute("PetId")]
	local r = d and d.Rarity
	if type(r) == "table" then
		return r.Name
	end
	return type(r) == "string" and r or nil
end

-- Equal scores land next to each other by definition, and among them the one already
-- standing in the lowest slot wins -- so a tie stays exactly where it is and costs no
-- interactions. (Benched animals carry slot = huge, so they queue behind anything already
-- down.) Sorting ties by uuid instead, as this used to, reshuffles equal animals for no
-- gain and turns one new best pet into a cascade of pointless swaps down the whole floor.
-- uuid survives only as the last resort between two benched animals, to keep the order
-- deterministic across passes.
local function strongestFirst(a, b)
	if a.score ~= b.score then
		return a.score > b.score
	end
	if a.slot ~= b.slot then
		return a.slot < b.slot
	end
	return tostring(a.uuid) < tostring(b.uuid)
end

-- The slot's own Unlocked attribute is authored false on every floor above the first and
-- stays that way -- the game never reads it. Unlocking is RebirthLevelRequired <= your
-- RebirthLevel, which is what this helper answers.
local okReb, RebirthHelper = pcall(function()
	return require(ReplicatedStorage.Shared.Modules.RebirthHelper)
end)
if not okReb then
	warn("[DancingAnimals] RebirthHelper missing -- falling back to the Unlocked attribute")
	RebirthHelper = nil
end

-- Held items are tagged, which is what the game's own prompts switch on: "Egg" gets you
-- "Place Egg", "Pet" gets "Place Pet"/"Swap". Cheaper and truer than sniffing attributes.
-- A hotbarred item is still a Tool in the Backpack -- the hotbar is a UI over it, and
-- its slots are just UUIDs -- so scanning Backpack + Character already covers the hotbar.
local function bagged(tag)
	local out = {}
	for _, holder in ipairs({ player.Character, player:FindFirstChildOfClass("Backpack") }) do
		if holder then
			for _, t in ipairs(holder:GetChildren()) do
				if t:IsA("Tool") and CollectionService:HasTag(t, tag) then
					table.insert(out, t)
				end
			end
		end
	end
	return out
end

local function benchPets()
	return bagged("Pet")
end

-- The profile is the only place that says whether a slot's egg has finished cooking.
-- Seeded once, then kept live off the same Updated event every controller listens to,
-- so no RemoteFunction round trip per pass.
local profile = nil
do
	local rf = remote("ProfileService", "RF", "GetProfile")
	if rf then
		local ok, p = pcall(rf.InvokeServer, rf)
		profile = ok and type(p) == "table" and p or nil
	end
	local updated = remote("ProfileService", "RE", "Updated")
	if updated then
		table.insert(
			conns,
			updated.OnClientEvent:Connect(function(p)
				if type(p) == "table" then
					profile = p
				end
			end)
		)
	end
end

-- PlacedObjects is keyed by the slot number as a STRING, and each entry is
-- { Type = "Egg" | "Pet", IsReady = bool, Id, Level }.
local function placedIn(n)
	local objs = profile and profile.PlacedObjects
	return type(objs) == "table" and objs[tostring(n)] or nil
end

-- Tagged lookup rather than walking the plot: a plot has thousands of descendants and
-- this runs every pass. BigDanceFloor is not tagged (Slot -1, it is the giant pet), so
-- the tag alone keeps the food pet out of the swap.
local function unlocked(m, n)
	if placedIn(n) then
		return true -- something is standing in it, so it is plainly usable
	end
	if RebirthHelper then
		return RebirthHelper.IsSlotUnlocked(profile and profile.RebirthLevel or 0, m) == true
	end
	return m:GetAttribute("Unlocked") == true -- fallback; floor 1 only
end

local function slots(p)
	local out = {}
	for _, m in ipairs(CollectionService:GetTagged("DANCE_FLOOR")) do
		local n = tonumber(m:GetAttribute("Slot"))
		if n and n >= 0 and m:IsDescendantOf(p) and unlocked(m, n) then
			table.insert(out, m)
		end
	end
	-- Ascending Slot is "first slot first" across every floor: the numbering runs 1-10 on
	-- floor 1, 11-20 on floor 2, 21-30 on floor 3, 31-40 on floor 4. Locked slots are
	-- already filtered out, so unlocking floor 2 just makes the list longer.
	table.sort(out, function(a, b)
		return tonumber(a:GetAttribute("Slot")) < tonumber(b:GetAttribute("Slot"))
	end)
	return out
end

-- big pet --------------------------------------------------------------------
-- Foods is keyed by Id and carries Name/Price/XP/Order -- the same table the in-game
-- food shop builds its list from, so the dropdown matches the shop row for row.
local okFood, Foods = pcall(function()
	return require(ReplicatedStorage.Data.Foods)
end)
if not okFood then
	warn("[DancingAnimals] ReplicatedStorage.Data.Foods missing -- food list is empty")
	Foods = {}
end

-- Ordered by the shop's own Order field, which runs cheapest first. That also happens
-- to be best-XP-per-dollar first: Watermelon is 0.2 XP/$ against Dragon Dinner's
-- 0.0001, so the only reason to buy up the ladder is that stock runs out.
local FOOD_NAMES, FOOD_ID = {}, {}
do
	local list = {}
	for id, f in pairs(Foods) do
		if type(f) == "table" then
			table.insert(list, { id = id, name = f.Name or id, order = tonumber(f.Order) or 0 })
		end
	end
	table.sort(list, function(a, b)
		return a.order < b.order
	end)
	for _, f in ipairs(list) do
		table.insert(FOOD_NAMES, f.name)
		FOOD_ID[f.name] = f.id
	end
end

-- The shop holds a limited quantity per restock. Firing PurchaseItem at an empty shelf
-- is not harmless: the server answers every one with an "Out of Stock!" banner, and at
-- one call a second they stack up and cover the screen. So keep a local count and only
-- spend a call when there is something to buy.
local foodStock = {}

local function refreshStock()
	local rf = remote("StockService", "RF", "GetStock")
	if not rf then
		return
	end
	local ok, stock = pcall(rf.InvokeServer, rf, "Food")
	if not ok or type(stock) ~= "table" then
		return
	end
	local fresh = {}
	for _, item in ipairs(stock.Items or {}) do
		if type(item) == "table" and item.Id then
			fresh[item.Id] = tonumber(item.Quantity) or 0
		end
	end
	foodStock = fresh
end

do
	refreshStock()
	-- StockUpdated is the restock bell -- the same event the game's own food shop
	-- re-reads on. Connected whether or not Auto Buy is on, so when the shelf refills
	-- the next pass already knows.
	local updated = remote("StockService", "RE", "StockUpdated")
	if updated then
		table.insert(conns, updated.OnClientEvent:Connect(refreshStock))
	end
end

-- Food arrives as one Tool per type with an Amount attribute, so a stack is a single
-- Tool you feed from repeatedly. Prefer the selected food, but fall back to anything
-- edible rather than idling on a stack you already own.
local function foodTool(want)
	local any = nil
	for _, holder in ipairs({ player.Character, player:FindFirstChildOfClass("Backpack") }) do
		if holder then
			for _, t in ipairs(holder:GetChildren()) do
				if t:IsA("Tool") and t:GetAttribute("ItemType") == "Food" then
					if t:GetAttribute("Id") == want then
						return t
					end
					any = any or t
				end
			end
		end
	end
	return any
end

-- farm -----------------------------------------------------------------------
-- Both read live off their controls, so a change lands on the next cycle rather than
-- needing the toggle flipped off and on.
local minRank = 0 -- from the dropdown; 0 = Any
local crateWait = CRATE_WAIT -- from the slider, seconds between grab/sell cycles
local foodId = FOOD_NAMES[1] and FOOD_ID[FOOD_NAMES[1]] or "Watermelon" -- cheapest by default
local nursery = NURSERY -- from the slider; slots held back at the weak end for hatching
local sellRarities = {} -- name -> true, from the multi-select. Empty means sell nothing.

local function roll()
	-- The whole point of "roll until": a keeper on the belt is thrown away by the
	-- next roll, so stop and let Auto Buy clear it.
	if minRank > 0 and currentRank() >= minRank then
		return
	end
	local rf = remote("EggConveyorService", "RF", "RequestEgg")
	if not rf then
		return
	end
	-- The server refuses a roll you cannot afford, or one while a reveal is playing.
	-- That is the normal case, not a reason to kill the loop.
	pcall(rf.InvokeServer, rf)
end

local function buy()
	if not (currentEgg and currentEgg.UUID) then
		return
	end
	if currentRank() < minRank then
		return -- below the floor; leave it for the next roll to overwrite
	end
	local re = remote("EggConveyorService", "RE", "PurchaseEgg")
	if re then
		-- No confirmation to wait on: RemoveEgg clears currentEgg when it lands, and
		-- until then a retry each tick is exactly what you want if you were short on cash.
		pcall(re.FireServer, re, currentEgg.UUID)
	end
end

-- Same cooldown the game's own button applies to itself. Firing faster just gets the
-- extra calls dropped, so there is nothing to win by ignoring it.
local function rollWait()
	return math.clamp(tonumber(player:GetAttribute("SkillTreeSkipCooldown")) or 1, ROLL_MIN, 1)
end

local function grab()
	if crate() then
		return -- hands full; SELL owns it from here
	end
	local anchor = part("CratePromptAnchor")
	local prompt = anchor and anchor:FindFirstChildWhichIsA("ProximityPrompt")
	if not (prompt and prompt.Enabled) then
		return
	end
	-- The prompt's ActionText IS the pending value ("$5.32T"). No non-zero digit means
	-- the stack is empty, so skip the teleport and the timeout entirely.
	if not (prompt.ActionText or ""):match("[1-9]") then
		return
	end
	if not tpTo(anchor.Position) then
		return
	end
	local t0 = os.clock()
	repeat -- wait for the Tool to exist, not for a return value
		fireproximityprompt(prompt)
		task.wait(POLL)
	until crate() or os.clock() - t0 > GRAB_TIMEOUT
end

local function sell()
	local tool = crate()
	if not tool then
		return
	end
	local target = part("SellCrates")
	if not target then
		return
	end
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if hum then
		pcall(hum.EquipTool, hum, tool) -- the sell area wants it in your hands, not your bag
	end
	-- SellCrates is a sign mounted in the air; SellCratesSpawn is the floor under it,
	-- ~5 studs away and well inside the prompt's 10 stud range.
	local stand = part("SellCratesSpawn") or target
	if not tpTo(stand.Position) then
		return
	end
	local prompt = target:FindFirstChildWhichIsA("ProximityPrompt")
	local t0 = os.clock()
	repeat -- the Tool being destroyed is the server confirming the sale
		if prompt then
			fireproximityprompt(prompt)
		end
		task.wait(POLL)
	until not tool.Parent or os.clock() - t0 > SELL_TIMEOUT
end

local function buyFood()
	if (foodStock[foodId] or 0) <= 0 then
		return -- empty shelf: no call, so no "Out of Stock!" banner. Waits for StockUpdated.
	end
	local rf = remote("StockService", "RF", "PurchaseItem")
	if not rf then
		return
	end
	pcall(rf.InvokeServer, rf, "Food", foodId)
	-- Re-read rather than decrementing a guess. A purchase that failed for some other
	-- reason (short on cash) leaves the quantity alone, and decrementing would have
	-- stopped us buying until the next restock over a shortfall that lasted one second.
	refreshStock()
end

local function feed()
	local tool = foodTool(foodId)
	if not tool then
		return
	end
	-- The game's own FEED ANIMAL prompt does nothing but read the held Tool's Id and
	-- fire this remote, so the prompt is skippable -- but the Tool really must be held.
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if hum then
		pcall(hum.EquipTool, hum, tool)
	end
	-- ponytail: the remote takes only an Id and the client does no position check, so
	-- this teleport is insurance against a server-side range check I could not confirm
	-- from the dump. If spy.lua shows Feed lands from anywhere, drop these three lines
	-- and Auto Feed stops fighting the crate loops over where you stand.
	local floor = part("BigDanceFloor")
	local spot = floor and floor:FindFirstChild("Alignment")
	if spot and not tpTo(spot.Position) then
		return
	end
	local re = remote("BigPetService", "RE", "Feed")
	if re then
		pcall(re.FireServer, re, tool:GetAttribute("Id"))
	end
end

-- PlacementService rate-limits per player and answers "Interacting too fast", so every
-- pickup and place goes through one gate. Spacing lives here rather than in the pass
-- interval because a single swap can be three interactions -- pacing the passes alone
-- still lets the calls inside one pass run back to back, which is what tripped it.
local lastInteract, lastEquipWarn = -math.huge, -math.huge
local gap = GAP_MIN

local function pause()
	local left = gap - (os.clock() - lastInteract)
	if left > 0 then
		task.wait(left)
	end
end

-- Auto Equip, Auto Place Eggs and Auto Hatch all come through here on their own threads.
-- A timestamp alone does not gate them: all three can clear pause() during the same idle
-- window and fire together, which is "Interacting too fast" all over again. The flag is a
-- real lock -- nothing yields between the check and the set, so the pass is atomic.
local busy = false

local function interact(rf, ...)
	while busy do
		task.wait()
	end
	busy = true
	pause()
	lastInteract = os.clock()
	local ok, done, why = pcall(rf.InvokeServer, rf, ...)
	busy = false
	-- The server names its own limit, so tune to it instead of hardcoding a guess: back
	-- off hard when it complains, ease back down while it keeps saying yes. Settles just
	-- above whatever the real threshold is, which is as quick as it can legally go.
	if ok and done == false and type(why) == "string" and why:find("too fast") then
		gap = math.min(GAP_MAX, gap * 1.5)
		return false
	end
	gap = math.max(GAP_MIN, gap * 0.97)
	if ok and done == false and os.clock() - lastEquipWarn > 5 then
		lastEquipWarn = os.clock()
		warn("[DancingAnimals] placement refused:", why) -- throttled; the reason is the useful part
	end
	return ok and done ~= false
end

local function toolFor(uuid)
	for _, t in ipairs(benchPets()) do
		if t:GetAttribute("UUID") == uuid then
			return t
		end
	end
	return nil
end

-- A hatching egg sits in a slot as a PlacedModel with no PetId -- that is the whole
-- difference from a placed pet, which always carries PetId/Level/UUID/Mutation.
local function isEgg(placed)
	return placed ~= nil and placed:GetAttribute("PetId") == nil
end

-- Which slot currently holds this animal, if any. Looked up fresh at move time rather
-- than remembered: the pass moves pets around, and a reference taken before the first
-- swap is wrong by the third.
local function slotHolding(floor, uuid)
	for _, m in ipairs(floor) do
		local placed = m:FindFirstChild("PlacedModel")
		if placed and placed:GetAttribute("UUID") == uuid then
			return m
		end
	end
	return nil
end

-- Slot 1 gets your strongest animal, slot 2 the next, and so on down. One pass sorts
-- the whole floor -- the interaction gate paces it, so there is nothing to gain by
-- spending a whole pass interval per slot. A pass with nothing to fix is the "already
-- sorted" signal: no plan to keep, nothing to invalidate when a pet hatches mid-sweep.
local function autoEquip(alive)
	local p = plot()
	if not (p and PetEarnings) then
		return
	end
	local best = PetEarnings.GetBest(player) -- needed by pets priced as a % of your best
	local function score(inst)
		return inst and PetEarnings.ForTool(inst, best) or -1
	end

	-- Ascending Slot is "first slot first" across every floor: the numbering runs 1-10
	-- on floor 1, 11-20 on floor 2, 21-30 on floor 3, 31-40 on floor 4. Locked slots are
	-- already filtered out, so unlocking floor 2 just makes the list longer.
	--
	-- Egg slots are dropped outright. The server will neither pick the egg up nor place
	-- into the slot, so an egg slot is not a slot to fill -- leaving it in meant every
	-- pass stalled on it and the sort never reached the slots below.
	local all = slots(p)
	local floor = {}
	for i = 1, math.max(0, #all - nursery) do -- the tail is the nursery; leave it for eggs
		if not isEgg(all[i]:FindFirstChild("PlacedModel")) then
			table.insert(floor, all[i])
		end
	end
	if #floor == 0 then
		return
	end

	-- Every animal you own ranked together -- the ones already down on the floor and the
	-- ones on the bench compete for the same slots, or slot 1 could never be beaten.
	local roster = {}
	for _, m in ipairs(floor) do
		local placed = m:FindFirstChild("PlacedModel")
		if placed then
			table.insert(roster, { uuid = placed:GetAttribute("UUID"), score = score(placed), slot = tonumber(m:GetAttribute("Slot")) })
		end
	end
	for _, t in ipairs(benchPets()) do
		table.insert(roster, { uuid = t:GetAttribute("UUID"), score = score(t), slot = math.huge })
	end
	table.sort(roster, strongestFirst)

	local pick = remote("PlacementService", "RF", "PickupItem")
	local place = remote("PlacementService", "RF", "PlaceItem")
	if not (pick and place) then
		return
	end

	for i, m in ipairs(floor) do
		if alive and not alive() then
			return -- toggled off mid-sort; do not keep placing
		end
		local want = roster[i]
		if not want then
			return -- fewer animals than slots; leave the tail empty
		end
		local placed = m:FindFirstChild("PlacedModel")
		if (placed and placed:GetAttribute("UUID")) ~= want.uuid then
			-- No evict call: placing onto a slot that already holds a PET is a swap --
			-- that is what the game's own prompt reads when you walk up holding one --
			-- and the occupant comes back to your bag by itself. Egg-held slots are the
			-- ones that genuinely refuse, and they were filtered out above.
			local at = slotHolding(floor, want.uuid)
			if at and not interact(pick, at:GetAttribute("Slot")) then
				return -- it was down on another slot and would not come up
			end
			-- Waiting out the gate before placing doubles as time for a just-picked-up
			-- Tool to replicate back into the Backpack so it can be held.
			pause()
			local tool = toolFor(want.uuid)
			local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			if hum and tool then
				pcall(hum.EquipTool, hum, tool) -- the game places what you hold; match it
			end
			if not interact(place, m:GetAttribute("Slot"), want.uuid) then
				return
			end
		end
	end
end

-- An egg only starts cooking once it is in a slot -- nothing hatches in your bag. Fill
-- the nursery from the weak end up, one egg per free slot.
local function placeEggs(alive)
	local p = plot()
	if not (p and nursery > 0) then
		return
	end
	local place = remote("PlacementService", "RF", "PlaceItem")
	if not place then
		return
	end
	local all = slots(p)
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	for i = math.max(1, #all - nursery + 1), #all do
		if alive and not alive() then
			return
		end
		local m = all[i]
		if not m:FindFirstChild("PlacedModel") then -- free crib
			local egg = bagged("Egg")[1]
			if not egg then
				return -- no eggs left to place
			end
			if hum then
				pcall(hum.EquipTool, hum, egg)
			end
			if not interact(place, m:GetAttribute("Slot"), egg:GetAttribute("UUID")) then
				return
			end
		end
	end
end

-- IsReady is the server's own hatch flag; the prompt the game draws switches on exactly
-- this. Anything not ready is still cooking, so leave it alone.
local function autoHatch(alive)
	local p = plot()
	if not p then
		return
	end
	local hatch = remote("PlacementService", "RF", "HatchEgg")
	if not hatch then
		return
	end
	for _, m in ipairs(slots(p)) do
		if alive and not alive() then
			return
		end
		local n = m:GetAttribute("Slot")
		local o = placedIn(n)
		if o and o.Type == "Egg" and o.IsReady then
			interact(hatch, n)
		end
	end
end

-- Sells the animals piling up in your bag, by rarity. Naming a rarity in the dropdown is
-- the whole safety model: an animal is sold because you ticked its rarity, never because
-- a ranking decided it was surplus. Selling cannot be undone, so nothing is implicit.
local lastSellWarn = -math.huge
local function autoSell(alive)
	local sell = remote("SellService", "RE", "Sell")
	if not (sell and Pets and next(sellRarities)) then
		return -- nothing ticked is the safe default, and it means nothing gets sold
	end

	-- benchPets() is the "Pet" tag, so eggs are not reachable from here at all -- they
	-- carry "Egg" and are the nursery's business. Placed animals are in use, so the bag
	-- is the only thing this touches.
	local doomed, probe = {}, nil
	for _, t in ipairs(benchPets()) do
		if sellRarities[petRarity(t) or ""] then
			table.insert(doomed, t:GetAttribute("UUID"))
			probe = probe or t
			if #doomed >= SELL_BATCH then
				break
			end
		end
	end
	if #doomed == 0 then
		return
	end

	-- The booth is one shared part in the world, not something on your plot.
	local booth = workspace:FindFirstChild("Scripted")
	booth = booth and booth:FindFirstChild("SellInteractionPart")
	if booth and not tpTo(booth.Position) then
		return
	end
	if alive and not alive() then
		return
	end
	pcall(sell.FireServer, sell, doomed)

	-- Sell is a RemoteEvent, so there is no answer to read -- watch the bag instead. The
	-- Tool going away is the server agreeing; still there after 3s means it refused, and
	-- standing somewhere other than the booth is the first thing to suspect.
	local t0 = os.clock()
	repeat
		task.wait(0.2)
	until not probe.Parent or os.clock() - t0 > 3
	if probe.Parent and os.clock() - lastSellWarn > 10 then
		lastSellWarn = os.clock()
		warn(("[DancingAnimals] sold %d animals but nothing left the bag -- did the booth move?"):format(#doomed))
	end
end

-- gui ------------------------------------------------------------------------
-- Topbar, icon, bubble, live game name and the shade all live in panel.lua, so a
-- restyle is one file and not sixteen. Fetched here rather than installed by the loader,
-- so this file still pastes and runs on its own.
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()

local Window, WindUI = panel({
	game = "Dancing Animals", -- fallback until the live name lands
	folder = "DancingAnimals", -- unchanged: renaming it orphans configs already saved in-game
	size = UDim2.fromOffset(420, 300),
})
if not Window then
	return -- panel.lua already said why
end

local Tab = Window:Tab({ Title = "主功能", Icon = "solar:home-2-bold" })
local EggSec =
	Tab:Section({ Title = "蛋", Icon = "solar:planet-bold", Box = true, BoxBorder = true, Opened = true })
local Crates =
	Tab:Section({ Title = "箱子", Icon = "solar:box-bold", Box = true, BoxBorder = true, Opened = true })

-- wiring ---------------------------------------------------------------------
-- gen guards against off-then-on inside one interval: without it the sleeping thread
-- wakes up alongside the new one and the loop runs at double rate.
--
-- It is PER TOGGLE, and must stay that way. A single shared counter looks like it
-- works and does not: every toggle's callback bumps it, so switching one loop on
-- orphans every loop already running -- only the most recent survives.
local function loopToggle(section, title, desc, body, wait)
	local gen = 0
	section:Toggle({
		Title = title,
		Desc = desc,
		Value = false,
		Callback = function(state)
			gen = gen + 1
			if not state then
				return
			end
			local mine = gen
			task.spawn(function()
				-- Handed to the body so a long pass can bail the moment the switch flips.
				-- Bodies that finish quickly just ignore the argument.
				local function alive()
					return running and gen == mine
				end
				while alive() do
					pcall(body, alive) -- a model dying mid-sweep throws; restart, do not crash
					task.wait(wait and wait() or POLL)
				end
			end)
		end,
	})
end

-- Above the toggles it gates, so the floor is set before anything starts running.
EggSec:Dropdown({
	Title = "最低稀有度",
	Desc = "The floor for both Auto Roll and Auto Buy. Any = never stop, buy everything.",
	Values = RARITIES,
	Value = "Any",
	Callback = function(name)
		minRank = rankOf(name) -- "Any" is not in Rarities, so it lands on 0
	end,
})

loopToggle(EggSec, "Auto Roll", "Rolls until Min rarity shows up, then holds", roll, rollWait)
loopToggle(EggSec, "Auto Buy Egg", "Buys the egg on the belt once it clears Min rarity", buy)
-- Above its toggles, same reason as Min rarity. Step 0.1 puts WindUI in fractional
-- mode, so the readout is 1.00 rather than a rounded integer.
Crates:Slider({
	Title = "循环延迟",
	Desc = "Seconds between grab/sell passes",
	Step = 0.1,
	Value = { Min = 0.1, Max = CRATE_WAIT_MAX, Default = CRATE_WAIT },
	Callback = function(v)
		crateWait = tonumber(v) or CRATE_WAIT
	end,
})

local function crateDelay()
	return crateWait
end

loopToggle(Crates, "Auto Grab Crates", "Picks up the crate on your plot", exclusive(grab), crateDelay)
loopToggle(Crates, "Auto Sell Crates", "Carries it to the sell area", exclusive(sell), crateDelay)

local Animals =
	Tab:Section({ Title = "动物", Icon = "solar:bone-bold", Box = true, BoxBorder = true, Opened = true })

local function equipDelay()
	return EQUIP_WAIT
end

-- Above the toggles it gates, same as the other two dropdowns.
Animals:Slider({
	Title = "培育槽位",
	Desc = "Slots held back at the weak end for eggs. 0 = none, and eggs never get placed",
	Step = 1,
	Value = { Min = 0, Max = NURSERY_MAX, Default = NURSERY },
	Callback = function(v)
		nursery = tonumber(v) or NURSERY
	end,
})

loopToggle(Animals, "Auto Equip Best", "Sorts the slots above the nursery, strongest first", autoEquip, equipDelay)
loopToggle(Animals, "Auto Place Eggs", "Puts bought eggs into free nursery slots to cook", placeEggs, equipDelay)
loopToggle(Animals, "Auto Hatch", "Cracks a nursery egg the moment the server says it is ready", autoHatch, equipDelay)

-- Ticking a rarity IS the consent, which is why there is no separate safety net: nothing
-- is sold that you did not name, and an empty list sells nothing at all. "Any" is dropped
-- from the list here -- as a sell rule it would mean "everything", which is never a thing
-- you want one misclick away.
local SELLABLE = {}
for i = 2, #RARITIES do
	table.insert(SELLABLE, RARITIES[i])
end

Animals:Dropdown({
	Title = "出售稀有度",
	Desc = "Auto Sell drops every spare animal of these rarities. Cannot be undone.",
	Values = SELLABLE,
	Multi = true,
	AllowNone = true,
	Value = {},
	Callback = function(picked)
		-- Copied into a set rather than held by reference: WindUI mutates that table in
		-- place, and a lookup beats scanning it once per animal in the bag.
		local set = {}
		for _, name in ipairs(picked or {}) do
			set[name] = true
		end
		sellRarities = set
	end,
})

loopToggle(Animals, "Auto Sell Spares", "Sells every bagged animal of the ticked rarities", exclusive(autoSell), function()
	return SELL_WAIT
end)

-- big pet tab ----------------------------------------------------------------
local PetTab = Window:Tab({ Title = "大宠物", Icon = "solar:paw-bold" })
local FoodSec = PetTab:Section({
	Title = "食物",
	Desc = "Needs the Giant Pet unlocked ($10M at the dance floor)",
	Icon = "solar:cart-large-2-bold",
	Box = true,
	BoxBorder = true,
	Opened = true,
})

FoodSec:Dropdown({
	Title = "食物",
	Desc = "What Auto Buy purchases, and what Auto Feed reaches for first",
	Values = FOOD_NAMES,
	Value = FOOD_NAMES[1],
	Callback = function(name)
		foodId = FOOD_ID[name] or foodId
	end,
})

loopToggle(FoodSec, "Auto Buy Food", "Buys one per pass until the shop runs dry", buyFood, function()
	return BIGPET_WAIT
end)
loopToggle(FoodSec, "Auto Feed", "Feeds the Giant Pet from whatever stack you hold", exclusive(feed), function()
	return BIGPET_WAIT
end)

-- close ----------------------------------------------------------------------
local function stop()
	running = false -- every loop checks this alongside its own gen, so one flag stops them all
	for _, c in ipairs(conns) do
		-- Belt trackers, stock, profile, and the anti-afk hooks -- everything `running`
		-- does not cover, including the rejoin watcher. Closing the panel means stop.
		pcall(c.Disconnect, c)
	end
	if getgenv then
		getgenv().dancingAnimalsStop = nil
	end
end

Window:OnDestroy(stop)
if getgenv then
	getgenv().dancingAnimalsStop = function()
		stop()
		pcall(function()
			Window:Destroy()
		end)
	end
end

print(
	"[DancingAnimals] loaded -- plot:",
	plot() and plot():GetFullName() or "NOT FOUND (rejoin?)",
	"| giant pet:",
	player:GetAttribute("GiantPetUnlocked") == true and "unlocked" or "LOCKED (Auto Feed will do nothing)"
)
