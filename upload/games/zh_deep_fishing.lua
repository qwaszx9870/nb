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

--[[ Deep Fishing -- protocol-replay fishing: perfect cast, best fish first, no cinematic (132239307080610)

     FARM   : every cast is a perfect cast (the server scores it off one number, so there is
              no timing to play), and the client cinematic never runs -- no camera takeover,
              no charge bar, no reveal. What it does NOT skip is the flight: the Sept-2026
              update made FishCaught wait for the server's own "Landed", so the arc, the dive
              and the return are the floor and nothing on the client can shorten them. The
              one accelerator left is ReelBait, which ends the pull-up early, and it is what
              the real client sends when you press the button.
     CATCH  : the server claims in the order WE list the indices and stops at your hook
              capacity, so the list goes out sorted by sell value. A floor dropdown drops
              the rarities you don't want taking a slot.

     Read the protocol notes above cast() before changing the order of anything in it: the
     update attached a ThrowSuspect report to every step done out of sequence.
     SELL   : one Sell per fish you chose to sell, by inventory id -- the server can only
              take the id you name, so a keeper cannot be sold by accident. Batched so a
              whole backpack costs a couple of round trips, not one per fish. OFF by default;
              with it off a full backpack stops the farm and says so.
     LOOT   : the non-fish half of a cast. Chests, cages and Like Gifts open with one packet
              each -- no walking, nothing to equip. Auto-open is OFF by default. Enchant
              Stones roll the shrine until an enchant you ticked lands; Mutation Scrolls
              respin the fish you're holding until its mutation is one you ticked.
     BAIT   : the luck multiplier that actually moves. Auto-use spends the best bait in the
              bag when the active charges hit zero; auto-buy restocks it, walking down from
              the highest luck until the cash and the shelf agree. Price and Luck come from
              the content module the shop UI itself reads; stock from the shop's own remote.
     EXTRAS : auto-upgrade, codes, world hop.

     This is archetype C, all of it: the game ships its own server code in
     ReplicatedStorage.Shared.Events.ThrowRod, so every number below is read off the
     enforcement rather than guessed.

     Executor only: the panel is WindUI, fetched with HttpGet, which Studio blocks.
     RightControl rolls it up to a bare Zegion pill, RightAlt hides it outright.
     Stop: getgenv().deepFishingStop() ]]

-- config ---------------------------------------------------------------------
-- ThrowRod.lua:906 scores the cast off the power byte alone:
--   p >= 0.4 and p < 0.55 -> quality 2 ("Perfect"), 0.1..0.9 -> 1.5, else 1.
-- Quality is the whole of distance, depth and therefore rarity, so there is exactly one
-- right number to send and no timing to simulate. Dead centre of the perfect band.
local POWER = 0.475

local CAST_TIMEOUT = 4 -- seconds waiting for the server's "Started" before we give up on a cast

-- Cast pacing. The live server refuses a re-cast while the line is still returning and says
-- so with an on-screen toast ("Your line is still coming back") -- so a refusal is not free
-- the way a silent one would be, and the gap is walked DOWN from somewhere safe rather than
-- up from zero: from below, finding a 3s floor costs a dozen stacked toasts, from above it
-- costs one. Every success creeps it down, every refusal backs it off and it settles just
-- above the real floor. A "Landed" reply beats the clock outright -- that IS the line being
-- back, so the wait is cut short the moment one arrives.
local GAP_START = 1 -- first gap of a run; the flight is the real pacing now, this is slack
local GAP_MIN = 0.05
local GAP_MAX = 12 -- give up creeping past this
local GAP_DOWN = 0.9 -- multiplier after a cast the server accepted
local GAP_UP = 1.6 -- multiplier after a refusal

-- Margin on top of the server's own published durations before we call a phase missed.
-- Generous on purpose: overrunning costs one idle second, giving up early costs the cast.
local FLIGHT_SLACK = 6 -- on arc + bounces + dive, waiting for the catch window
local LAND_SLACK = 8 -- on pull-up + return, waiting for "Landed"
-- FishHooked("won") is rejected unless os.clock() - fight.started >= required / MaxClickRate
-- (ThrowRod.lua:1750, CatchFight.MaxClickRate = 12). That wait is the floor for a Secret or
-- Exotic and nothing else in the script can shorten it.
local FIGHT_PAD = 0.2 -- margin over required/12 to cover the round trip in both directions
local REEL_MARGIN = 0.5 -- skip ReelBait when less pull-up than this is left: a late reel is Report 6

local SELL_BATCH = 40 -- Sell invokes fired together; Warp packs one identifier's requests into one packet
local SELL_GAP = 0.25 -- between batches, well inside Warp's 200-per-2s per-identifier limit
local SELL_AT = 0.85 -- sell when the backpack is this full, regardless of the every-N-casts setting

local SNAP = 0.35 -- seconds parked at the seller for the position to replicate before selling
local ARRIVE = 5 -- cap on waiting out a GameplayPaused after a hop

local IDLE = 0.5 -- beat when the farm can't run (no rod, out of area)
local WATCHDOG = 20 -- seconds without the breadcrumb moving before we say where we are

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().deepFishingStop then
	getgenv().deepFishingStop() -- re-running must not stack a second panel or a second loop
end

local function log(msg)
	print("[deep] " .. msg)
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
-- The game's whole framework is one require away and the module cache is shared, so this
-- is the same table its own controllers hold: Events (Warp channels), Content (the fish
-- table with live prices), Config, Modules, Services, and PlayerData.Client.Data, which
-- is the client's mirror of the save the HUD reads. Nothing here is a reimplementation.
local ok, Shared = pcall(function()
	return require(ReplicatedStorage:WaitForChild("Shared", 10))
end)
if not ok or type(Shared) ~= "table" or not Shared.Events then
	warn("[deep] ReplicatedStorage.Shared didn't load -- wrong game, or the client hasn't booted yet")
	return
end

local Events, Content, Config, Modules, Services, Utils =
	Shared.Events, Shared.Content, Shared.Config, Shared.Modules, Shared.Services, Shared.Utils
local RarityConfig = Config.RarityConfig
local CatchFight = Modules.CatchFight
local ThrowArea = Modules.ThrowArea

local function data()
	return Shared.PlayerData.Client.Data
end

-- Events.Client() spins forever on a name it hasn't registered (Events.lua:31 has a bare
-- repeat/wait), which would park a loop thread with nothing in the console. Every name is
-- an Instance under ReplicatedStorage.Events, so check there first and refuse instead.
local eventRoot = ReplicatedStorage:WaitForChild("Events", 10)
local eventFolders = {}
for _, name in ipairs({ "RemoteEvents", "RemoteFunctions" }) do
	local folder = eventRoot and eventRoot:FindFirstChild(name)
	if folder then
		table.insert(eventFolders, folder)
	end
end
local evCache = {}
local function ev(name)
	if evCache[name] ~= nil then
		return evCache[name] or nil
	end
	local exists = false
	for _, folder in ipairs(eventFolders) do
		if folder and folder:FindFirstChild(name) then
			exists = true
			break
		end
	end
	if not exists then
		warn("[deep] no event named " .. name .. " -- the game renamed it")
		evCache[name] = false
		return nil
	end
	local got, chan = pcall(Events.Client, name)
	evCache[name] = got and chan or false
	return evCache[name] or nil
end

-- Rarities, low to high, straight off RarityConfig. Exclusive is OffLadder with Order 9,
-- which lands it at the top -- exactly where a "sell up to" ladder wants it.
local LADDER = {}
do
	local rows = {}
	for name, info in pairs(RarityConfig.Items) do
		table.insert(rows, { name = name, order = info.Order or 0 })
	end
	table.sort(rows, function(a, b)
		return a.order < b.order
	end)
	for _, row in ipairs(rows) do
		table.insert(LADDER, row.name)
	end
end
local function rarityOrder(name)
	return RarityConfig.GetOrder(name) or 0
end
assert(#LADDER >= 8 and rarityOrder(LADDER[1]) < rarityOrder(LADDER[#LADDER]), "rarity ladder is out of order")

local fishCache = {}
local function fishInfo(name)
	if fishCache[name] == nil then
		local got, info = pcall(function()
			return Content.Item.Fish:Get(name, true)
		end)
		fishCache[name] = (got and info) or false
	end
	return fishCache[name] or nil
end

-- The game's own price function: size cubed, mutation multiplier, gamepasses, index boost,
-- enchants, live cash boost. Worth the pcall to get the boosts right rather than guessing.
local function sellValue(name, size, mutation)
	local got, value = pcall(function()
		return Services.Item:GetSellValue(player, {
			Type = "Fish",
			Name = name,
			Data = { Size = size, Mutation = mutation },
		})
	end)
	if got and type(value) == "number" then
		return value
	end
	local info = fishInfo(name)
	return info and (info.SellPrice or 0) * (size or 1) ^ 3 or 0
end

-- How many of a school the server will actually claim: FishCaught breaks at the hook
-- capacity, and separately at whatever room the backpack has left.
local function claimCap()
	local d = data()
	local hooks = 3
	-- Upgrades are per world now: World 1 levels live in Data.Upgrades, every other world in
	-- Data.WorldUpgrades[key], each with its own Base. Same three calls FishCaught makes.
	pcall(function()
		local up = Config.UpgradesConfig
		local world = Config.WorldsConfig.ForPlayerData(d)
		local key = up.KeyForData(d)
		hooks = up.CapacityValue(up.LevelOf(d, "Capacity", key), world.UpgradeEffect or 1, key)
			+ (Modules.Enchant.Add(d, "HookSlots", d.RodEquipped) or 0)
	end)
	local free = hooks
	pcall(function()
		local cap = Services.Backpack:GetCap()
		free = math.max(cap.Cap - cap.Count, 0)
	end)
	return math.max(math.min(hooks, free), 0), free
end

-- Backpack fullness, 0..1. Reports whether it could read: failing open to 0 would read as
-- "empty" and silently switch auto-sell off for the length of the run.
local function fullness()
	local got, cap = pcall(function()
		return Services.Backpack:GetCap()
	end)
	if not got or type(cap) ~= "table" or not cap.Cap then
		return nil
	end
	return cap.Count / cap.Cap
end

local function char()
	local c = player.Character
	local hrp = c and c:FindFirstChild("HumanoidRootPart")
	return (hrp and c or nil), hrp
end

local function settle()
	local until_ = os.clock() + ARRIVE
	while player.GameplayPaused and os.clock() < until_ do
		task.wait(0.05)
	end
end

local function hop(cf)
	local _, hrp = char()
	if not hrp then
		return false
	end
	hrp.CFrame = cf
	settle()
	return true
end

-- Throw area ------------------------------------------------------------------
-- The cast is refused "left_area_on_release" unless the server's own IsInside passes, and
-- that is a bounding-box test on the HumanoidRootPart against the parts under
-- Interactable.Throw -- a volume, not a surface, so no lift. Rather than guess an offset,
-- try candidates against the game's own predicate and keep the first that passes.
local function throwFolder()
	local got, folder = pcall(function()
		return Utils.WorldFolder.Interactable("Throw")
	end)
	return got and folder or nil
end

local function anchorCF()
	local folder = throwFolder()
	if not folder then
		return nil
	end
	for _, part in ipairs(folder:GetChildren()) do
		if part:IsA("BasePart") then
			for _, lift in ipairs({ 0, part.Size.Y * 0.5, 3 }) do
				local pos = part.Position + Vector3.new(0, lift, 0)
				if ThrowArea.IsInside(folder, pos) then
					return CFrame.new(pos)
				end
			end
		end
	end
	return nil
end

local function inArea()
	local _, hrp = char()
	local folder = throwFolder()
	if not hrp or not folder then
		return false
	end
	return ThrowArea.IsInside(folder, hrp.Position, ThrowArea.RELEASE_MARGIN)
end

-- The server checks the Tool in your Character is named exactly RodEquipped, so equipping
-- is a Humanoid:EquipTool on the Backpack copy -- the EquipTool event exists but routes
-- through a server controller we can't read, and this one we can confirm locally.
local function rodOut()
	local c = char()
	local want = data() and data().RodEquipped or "Wooden Rod"
	if not c then
		return false, "no character"
	end
	local held = c:FindFirstChildOfClass("Tool")
	if held and held.Name == want then
		return true
	end
	local hum = c:FindFirstChildOfClass("Humanoid")
	local tool = player:FindFirstChild("Backpack") and player.Backpack:FindFirstChild(want)
	if not hum or not tool then
		return false, "no " .. want .. " in the backpack"
	end
	pcall(function()
		hum:EquipTool(tool)
	end)
	task.wait(0.1)
	local now = c:FindFirstChildOfClass("Tool")
	return (now and now.Name == want), "equip didn't take"
end

-- farm ------------------------------------------------------------------------
local farmToggle -- built in the gui section; the loop switches itself off through it
local farm = { on = false, gen = 0 }
local catchFloor = "Everything" -- rarity below this doesn't get a hook slot
local sellUpTo = "Uncommon" -- sell this rarity and everything below it
local keepMutated = true
local sellEvery = 20 -- casts between sell sweeps; 0 = only when the backpack is nearly full
local sellSnap = true
-- Both off by default: they're the two that spend something you can't get back -- one opens
-- a chest you might have wanted to hold, the other empties the bag against a rarity rule you
-- haven't looked at yet. Opt in once you've set the rules.
local autoSell = false
local autoOpen = false

local stats = { casts = 0, caught = 0, sold = 0, earned = 0, refused = 0 }

-- The only honest confirm. FishCaught returns nothing and the server fires
-- FishesReceivedNotification only when it actually processed at least one fish, so a run of
-- casts with no receipt means nothing is reaching the claim -- a different bug from the
-- server refusing the cast, and the two get fixed in opposite ways.
local dry = 0
local receipts = 0
local receiptConn
do
	local chan = ev("FishesReceivedNotification")
	if chan then
		receiptConn = chan:Connect(function(list)
			receipts = receipts + (type(list) == "table" and #list or 1)
			dry = 0
		end)
	end
end

-- One cast, whole protocol. Returns "ok", or a short reason.
-- One listener for the whole run, not one per cast: "Landed" arrives long after cast()
-- has returned, and it is the only thing the server sends that means "the line is back".
-- A per-cast connection would be gone by then and we'd be pacing on a guess.
local wire = { started = nil, refused = nil, openAt = 0, closeAt = 0, landedAt = 0 }
local wireConn
do
	local chan = ev("ThrowRod")
	if chan then
		wireConn = chan:Connect(function(kind, payload)
			if kind == "Started" and type(payload) == "table" then
				wire.started = payload
			elseif kind == "Refused" then
				wire.refused = tostring(payload)
			elseif kind == "Catch" then
				-- "Catch" true opens the hook window (windowOpen), false shuts it. Every
				-- FishHooked and every ReelBait has to land between the two.
				if payload then
					wire.openAt = os.clock()
				else
					wire.closeAt = os.clock()
				end
			elseif kind == "Landed" then
				wire.landedAt = os.clock()
			end
		end)
	end
end

-- The protocol, as the Sept-2026 update enforces it. Every one of these is a gate with a
-- ThrowSuspect.Report attached to the failing side, so the order is not negotiable:
--
--   ThrowRod(power)           -> "Started" {throwId, school, sizes, mutations, specials, …}
--   ... arc + bounces + dive ...
--                             -> "Catch", true      windowOpen = true
--     FishHooked(i)             every index you mean to claim, inside the window
--     FishHooked(i,"fight")     ONLY for CatchFight.Required fish   (else Report 5)
--     FishHooked(i,"won",n)     >= n/12 seconds after the "fight"   (else ignored)
--     ReelBait()                ONLY while the window is open       (else Report 6)
--   ... pull-up + surface + showcase + return ...
--                             -> "Catch", false ... -> "Landed"     landedAt = now
--   FishCaught(throwId, hooked)
--     rejected + Report 3 if this cast was already claimed
--     rejected + Report 2 if landedAt is unset  (claiming before the line is home)
--     rejected + Report 1 if elapsed < minDuration - 0.5
--     Report 4 for any index in the list the server never saw hooked
--
-- The old shortcut here -- claim on "Started", CancelThrow, re-cast -- now trips reports 2,
-- 1 and 4 on every single cast. Don't reintroduce it.
--
-- CancelThrow is no longer free either: the server saves the cancelled roll (school, sizes,
-- mutations, specials, and the old minDuration) and the next cast in the same world
-- replays it instead of rolling -- it isn't even counted as a cast. Cancel-and-recast can't
-- reroll a school any more; it only delays the same one. So it is for walking away from a
-- cast you mean to finish later (a full bag), never for skipping a bad one.
local function abandon(cancel)
	if cancel then
		cancel:Fire(true)
	end
end

local function cast()
	local throwRod, fishCaught, fishHooked, cancel, reel =
		ev("ThrowRod"), ev("FishCaught"), ev("FishHooked"), ev("CancelThrow"), ev("ReelBait")
	if not (throwRod and fishCaught and fishHooked) then
		return "missing an event"
	end

	step("cast/await")
	local firedAt = os.clock()
	wire.started, wire.refused = nil, nil
	wire.openAt, wire.closeAt, wire.landedAt = 0, 0, 0
	throwRod:Fire(true, POWER)

	local deadline = os.clock() + CAST_TIMEOUT
	while not wire.started and not wire.refused and os.clock() < deadline do
		task.wait()
	end
	local started, refused = wire.started, wire.refused

	if refused then
		-- Nothing to clear: a refusal means no cast was started, so a CancelThrow here would
		-- do nothing but risk a lock. "recast_locked" is the server saying wait, and the
		-- pacing loop's backoff is the whole answer to it.
		return "refused: " .. refused
	end
	if not started then
		abandon(cancel)
		return "server never answered"
	end

	local school = started.school or {}
	local sizes = started.sizes or {}
	local mutations = started.mutations or {}
	local specials = started.specials or {}
	local throwId = started.throwId

	-- Rank what the server already rolled. FishCaught walks the index list in OUR order and
	-- breaks at capacity, so sorting here is the whole of "prioritise by value".
	step("cast/rank")
	local floor = catchFloor ~= "Everything" and rarityOrder(catchFloor) or 0
	local picks = {}
	for i, name in ipairs(school) do
		local info = fishInfo(name)
		local rarity = info and info.Rarity or "Common"
		if rarityOrder(rarity) >= floor then
			local mutation = mutations[i] or nil
			table.insert(picks, {
				index = i,
				name = name,
				rarity = rarity,
				fight = CatchFight.Required(info),
				score = sellValue(name, sizes[i] or 1, mutation),
			})
		end
	end
	table.sort(picks, function(a, b)
		if a.score == b.score then
			return a.index < b.index
		end
		return a.score > b.score
	end)

	local cap = claimCap()
	if cap <= 0 then
		abandon(cancel)
		return "no room -- sell first"
	end
	while #picks > cap do
		table.remove(picks)
	end
	-- A school with nothing worth keeping is still flown out, not cancelled: CancelThrow
	-- saves the roll and the next cast replays the exact same school, so cancelling a bad
	-- one is a loop that never ends. Reeling the empty line home is the only way to reroll.

	-- Wait out the flight. There is no way around this any more: FishCaught is rejected
	-- outright unless the server has already set landedAt, and hooking is rejected unless
	-- the catch window is open -- both with a ThrowSuspect report attached. So the budget
	-- is the server's own numbers out of the Started payload, not a guess.
	step("cast/flight")
	local bounceTime = 0
	for _, hop2 in ipairs(started.bounces or {}) do
		bounceTime = bounceTime + (tonumber(hop2.Duration) or 0)
	end
	local flight = (tonumber(started.arcDuration) or 3)
		+ bounceTime
		+ (tonumber(started.diveDuration) or 1)
		+ (tonumber(started.holdDuration) or 0)
	local openBy = firedAt + flight + FLIGHT_SLACK
	while wire.openAt <= firedAt and os.clock() < openBy do
		task.wait()
	end
	if wire.openAt <= firedAt then
		abandon(cancel)
		return "the catch window never opened"
	end

	-- Hook, inside the window. FishCaught only claims indices the server saw hooked, so this
	-- is no longer optional -- and a "fight" sent for a fish that doesn't need one is its own
	-- report, so the two kinds are kept strictly apart. Plain hooks go first: they're instant,
	-- and the fights below hold the window open for as long as they run.
	step("cast/hook")
	local hooked, fights = {}, {}
	for _, pick in ipairs(picks) do
		if pick.fight then
			table.insert(fights, pick)
		else
			fishHooked:Fire(true, pick.index)
			table.insert(hooked, pick.index)
		end
	end
	-- Specials (scrolls, chests, junk) sit past the end of the school and cost no hook slot,
	-- but they still have to be hooked inside the window like everything else.
	for i in ipairs(specials) do
		local idx = #school + i
		fishHooked:Fire(true, idx)
		table.insert(hooked, idx)
	end

	-- One fight at a time. The server now refuses a "fight" while another is still open
	-- (not won, not lost, under 65s) and flags it FightParallel -- the refused fish is never
	-- won, so claiming it is Report 4 on top. "won" is rejected unless required/MaxClickRate
	-- seconds passed since that fish's "fight". Both go down one reliable channel, so the
	-- next "fight" lands after the previous "won" and the server has already closed it.
	local fightSpent = 0
	for _, pick in ipairs(fights) do
		step("cast/fight " .. pick.name)
		local t0 = os.clock()
		fishHooked:Fire(true, pick.index, "fight", nil, true)
		task.wait(pick.fight / CatchFight.MaxClickRate + FIGHT_PAD)
		fishHooked:Fire(true, pick.index, "won", pick.fight)
		table.insert(hooked, pick.index)
		fightSpent = fightSpent + (os.clock() - t0)
	end

	-- The one accelerator left, and only because it's what the real client sends when you
	-- press the button: it breaks the server's pull-up wait early. Legal only while the
	-- window is open (else Report 6). A fight pauses the pull-up clock, so what's left of it
	-- is pullUp minus the time spent outside fights; skip the reel when that's inside one
	-- round trip rather than race the server's close.
	local pullUp = tonumber(started.pullUpDuration) or 2
	local pulled = os.clock() - wire.openAt - fightSpent
	if reel and wire.closeAt <= firedAt and pulled < pullUp - REEL_MARGIN then
		reel:Fire(true)
	end

	-- landedAt is set in the same breath as this reply, and FishCaught reads landedAt.
	step("cast/return")
	local landBy = os.clock() + (tonumber(started.pullUpDuration) or 2) + (tonumber(started.returnDuration) or 3) + LAND_SLACK
	while wire.landedAt <= firedAt and os.clock() < landBy do
		task.wait()
	end
	if wire.landedAt <= firedAt then
		return "the line never came back" -- no abandon: cancelling now would only add a lock
	end

	stats.casts = stats.casts + 1
	if #hooked == 0 then
		return "ok", picks -- an empty line home: nothing to claim, no receipt to expect
	end

	step("cast/claim")
	fishCaught:Fire(true, throwId, hooked, false)

	stats.caught = stats.caught + #picks
	dry = dry + 1
	if dry == 5 then
		warn("[deep] 5 casts with no FishesReceivedNotification -- the claims aren't landing. "
			.. "Check the backpack isn't full, and that the school indices still start at 1.")
	end
	return "ok", picks
end

-- sell -------------------------------------------------------------------------
-- Per item, by inventory id. The server can only take the id we name, so a keeper is
-- unreachable by construction -- which is worth more here than the one call SellAll would be.
local function sellPlan()
	local limit = sellUpTo ~= "Nothing" and rarityOrder(sellUpTo) or -1
	local plan = {}
	if limit < 0 then
		return plan
	end
	local inv = data() and data().Inventory
	if type(inv) ~= "table" then
		return plan
	end
	for guid, item in pairs(inv) do
		if type(item) == "table" and item.Type == "Fish" and not Modules.Lock.IsLocked(item) then
			local info = fishInfo(item.Name)
			local mutation = item.Data and item.Data.Mutation
			if info and info.SellPrice and rarityOrder(info.Rarity) <= limit then
				if not (keepMutated and mutation) then
					table.insert(plan, guid)
				end
			end
		end
	end
	return plan
end

local function sellNow()
	local sell = ev("Sell")
	if not sell then
		return 0, 0
	end
	local plan = sellPlan()
	if #plan == 0 then
		return 0, 0
	end

	local home
	if sellSnap then
		local _, hrp = char()
		local got, npc = pcall(function()
			return Utils.WorldFolder.Interactable("NPC_Sell")
		end)
		local target = got and npc and npc:FindFirstChildWhichIsA("BasePart", true)
		if hrp and target then
			home = hrp.CFrame
			hop(target.CFrame + Vector3.new(0, 4, 0))
			task.wait(SNAP)
		end
	end

	local count, total = 0, 0
	for base = 1, #plan, SELL_BATCH do
		local batch, done = {}, 0
		for i = base, math.min(base + SELL_BATCH - 1, #plan) do
			table.insert(batch, plan[i])
		end
		for _, guid in ipairs(batch) do
			task.spawn(function()
				local got, value = pcall(function()
					return sell:Invoke(5, guid)
				end)
				if got and type(value) == "number" and value > 0 then
					count = count + 1
					total = total + value
				end
				done = done + 1
			end)
		end
		local deadline = os.clock() + 8
		while done < #batch and os.clock() < deadline do
			task.wait()
		end
		task.wait(SELL_GAP)
	end

	if home then
		hop(home)
	end
	stats.sold = stats.sold + count
	stats.earned = stats.earned + total
	return count, total
end

-- bait -------------------------------------------------------------------------
-- takeBestBait spends one charge of the highest-Luck active bait per cast, and one Consume
-- is five casts. Keeping it topped up is the single biggest multiplier on what the school
-- rolls, and it costs one packet every five casts.
local function bestBaitGuid()
	local inv = data() and data().Inventory
	if type(inv) ~= "table" then
		return nil
	end
	local bestGuid, bestLuck
	for guid, item in pairs(inv) do
		if type(item) == "table" and item.Type == "Bait" then
			local got, info = pcall(function()
				return Content.Item.Bait:Get(item.Name, true)
			end)
			local luck = got and info and info.Luck or 0
			if not bestLuck or luck > bestLuck then
				bestGuid, bestLuck = guid, luck
			end
		end
	end
	return bestGuid, bestLuck
end

local function baitCharges()
	local active = data() and data().ActiveBaits
	if type(active) ~= "table" then
		return 0
	end
	local total = 0
	for _, n in pairs(active) do
		if type(n) == "number" then
			total = total + n
		end
	end
	return total
end

-- How many of a named bait are sitting in the bag. Bait is amount-stacked, so it's one
-- inventory row with an Amount, not N rows -- and the Amount is the buy's only receipt.
local function baitCount(name)
	local inv = data() and data().Inventory
	if type(inv) ~= "table" then
		return 0
	end
	for _, item in pairs(inv) do
		if type(item) == "table" and item.Type == "Bait" and item.Name == name then
			return math.max(tonumber(item.Data and item.Data.Amount) or 1, 0)
		end
	end
	return 0
end

-- The shop needs no plumbing of its own: Price, Luck and Rarity are all in the content
-- module the shop UI itself reads (UI/Interfaces/Baits.lua fills Infos straight from
-- Bait:GetCollection()). Only the stock is a remote, and only because it's server state.
local BAITS = {}
do
	local got, all = pcall(function()
		return Content.Item.Bait:GetCollection()
	end)
	for name, info in pairs(got and all or {}) do
		if type(info.Price) == "number" and info.Price > 0 then -- Robux-only baits have none
			table.insert(BAITS, { name = name, price = info.Price, luck = info.Luck or 0 })
		end
	end
	-- Best luck first: that's the order the picker walks down when cash or stock runs out.
	table.sort(BAITS, function(a, b)
		if a.luck == b.luck then
			return a.price < b.price
		end
		return a.luck > b.luck
	end)
end
assert(#BAITS == 0 or BAITS[1].luck >= BAITS[#BAITS].luck, "bait ladder is out of order")

-- Stock lives under ReplicatedStorage.Events.Game -- plain RemoteFunction/RemoteEvent, not
-- Warp. Ask once per bait, then let UpdateStockEvent keep the number current: the game's own
-- shop labels are driven off exactly this pair, so a count here is what the shelf says.
local gameRemotes = eventRoot and eventRoot:FindFirstChild("Game")
local stock, stockAsked = {}, {}
local stockConn
if gameRemotes and gameRemotes:FindFirstChild("UpdateStockEvent") then
	stockConn = gameRemotes.UpdateStockEvent.OnClientEvent:Connect(function(name, n)
		if type(name) == "string" and type(n) == "number" then
			stock[name], stockAsked[name] = n, true
		end
	end)
end

-- nil means "no answer" -- unknown, or a bait the stock system doesn't manage. Treat that as
-- available: failing closed here would silently refuse to buy anything the server never
-- reported on.
local function stockOf(name)
	if stockAsked[name] then
		return stock[name]
	end
	stockAsked[name] = true
	local fn = gameRemotes and gameRemotes:FindFirstChild("GetStockFunction")
	if fn then
		local got, n = pcall(function()
			return fn:InvokeServer(name)
		end)
		if got and type(n) == "number" then
			stock[name] = n
		end
	end
	return stock[name]
end

local BUY_QTY = 5 -- baits per top-up; each one is five casts, so this is ~25 casts of luck
local BUY_GAP = 0.3 -- between Buy fires -- the server answers each one on its own
local BUY_CONFIRM = 2.5 -- seconds waiting for the stack to grow before calling it refused

local baitTarget = "Best affordable"
local autoBuyBait = false
local autoUseBait = true
local baitSnap = false -- the buy is a UI-driven remote with no distance code; see the toggle

local function baitShopCF()
	local got, npc = pcall(function()
		return Utils.WorldFolder.Path({ "Map", "NPC_Baits" })
	end)
	local part = got and npc and (npc:IsA("BasePart") and npc or npc:FindFirstChildWhichIsA("BasePart", true))
	return part and (part.CFrame + Vector3.new(0, 4, 0)) or nil
end

-- Best luck we can afford a whole top-up of, skipping anything the shelf says is empty.
-- Requiring the full BUY_QTY on purpose: spending the last of your cash on one premium bait
-- buys five casts, where the tier below buys twenty-five.
local function pickBait()
	if baitTarget ~= "Best affordable" then
		for _, row in ipairs(BAITS) do
			if row.name == baitTarget then
				local left = stockOf(row.name)
				return (left == nil or left > 0) and row or nil, left == 0 and "out of stock" or nil
			end
		end
		return nil, "unknown bait"
	end
	local cash = data() and data().Cash or 0
	for _, row in ipairs(BAITS) do
		local left = stockOf(row.name)
		if row.price * BUY_QTY <= cash and (left == nil or left > 0) then
			return row
		end
	end
	return nil, "nothing affordable in stock"
end

local function buyBait(row, qty)
	local shop = ev("BaitShop")
	if not shop then
		return 0, "no BaitShop channel"
	end
	local home
	if baitSnap then
		local cf, hrp = baitShopCF(), select(2, char())
		if cf and hrp then
			home = hrp.CFrame
			hop(cf)
			task.wait(SNAP)
		end
	end

	local bought, why = 0, nil
	for _ = 1, qty do
		local before = baitCount(row.name)
		shop:Fire(true, "Buy", row.name)
		local deadline = os.clock() + BUY_CONFIRM
		while baitCount(row.name) <= before and os.clock() < deadline do
			task.wait(0.05)
		end
		if baitCount(row.name) <= before then
			-- Cash, stock or distance -- from here they all look the same, so write the shelf
			-- off and let the picker step down a tier rather than re-ask every top-up.
			stock[row.name], stockAsked[row.name] = 0, true
			why = "server refused " .. row.name
			break
		end
		bought = bought + 1
		task.wait(BUY_GAP)
	end

	if home then
		hop(home)
	end
	return bought, why or ("bought %dx %s"):format(bought, row.name)
end

-- One pass: buy if the bag is empty and auto-buy is on, then spend one on the active pool.
-- This runs every cast, so a failed buy parks for BUY_RETRY rather than saying the same
-- thing sixty times a minute -- the shelf restocks on a 300s clock anyway.
local BUY_RETRY = 45
local buyRetryAt = 0

local function topUpBait()
	if not autoUseBait or baitCharges() > 0 then
		return false
	end
	local guid = bestBaitGuid()
	if not guid and autoBuyBait and os.clock() >= buyRetryAt then
		local row, why = pickBait()
		if not row then
			buyRetryAt = os.clock() + BUY_RETRY
			say("auto-buy bait: " .. (why or "nothing to buy"))
			return false
		end
		local n, reason = buyBait(row, BUY_QTY)
		if n == 0 then
			buyRetryAt = os.clock() + BUY_RETRY
			say("auto-buy bait: " .. reason)
			return false
		end
		guid = bestBaitGuid()
	end
	local consume = guid and ev("ConsumeBait")
	if not consume then
		return false
	end
	consume:Fire(true, guid)
	return true
end

-- loot ---------------------------------------------------------------------------
-- Chests, cages and Like Gifts are the whole non-fish half of a cast. All three open with
-- one packet and nothing else: the guid IS the payload, there is no proximity check and
-- nothing has to be equipped (Backpack/ToolActivation/{Chest,Cage,Exclusive}.lua just read
-- the slot's guid and fire). All three are amount-stacked, so one guid can be twelve chests.
local OPENERS = { Chest = "FishingObject", Cage = "FishingObject", Exclusive = "LikeGift" }

-- Nothing comes back on either channel, so the confirm is the stack shrinking in the save
-- mirror -- which is also what tells us to stop when the server quietly refuses.
local function stackAmount(guid)
	local inv = data() and data().Inventory
	local item = type(inv) == "table" and inv[guid]
	if type(item) ~= "table" then
		return 0
	end
	return math.max(tonumber(item.Data and item.Data.Amount) or 1, 0)
end

local function openLoot(kinds)
	local inv = data() and data().Inventory
	if type(inv) ~= "table" then
		return 0
	end
	local queue = {}
	for guid, item in pairs(inv) do
		if type(item) == "table" and OPENERS[item.Type] and (not kinds or kinds[item.Type]) then
			table.insert(queue, { guid = guid, channel = OPENERS[item.Type], name = item.Name })
		end
	end

	local opened = 0
	for _, row in ipairs(queue) do
		local chan = ev(row.channel)
		local strikes = 0
		while chan and stackAmount(row.guid) > 0 and strikes < 3 do
			local before = stackAmount(row.guid)
			chan:Fire(true, "Open", row.guid)
			-- One round trip, then look. A stack that didn't move is the server refusing.
			local deadline = os.clock() + 2
			while stackAmount(row.guid) >= before and os.clock() < deadline do
				task.wait(0.05)
			end
			if stackAmount(row.guid) >= before then
				strikes = strikes + 1
			else
				strikes = 0
				opened = opened + 1
			end
		end
		if strikes >= 3 then
			warn("[deep] " .. tostring(row.name) .. " wouldn't open -- the server is refusing it")
		end
	end
	return opened
end

-- enchant ------------------------------------------------------------------------
-- "Hold an Enchant Stone to enchant your rod" is a denial code the SERVER sends (Enchant
-- Stone -> slot 1, Ultra -> slot 2), so this is the equip-then-fire idiom: the remote
-- ignores its arguments and acts on the Tool in your hand. Inventory items are Tools in
-- the Backpack named by their guid -- rods are the exception, being hotbar tools.
local STONES = { [1] = "Enchant Stone", [2] = "Ultra Enchant Stone" }

local function scrollGuid(name)
	local inv = data() and data().Inventory
	if type(inv) ~= "table" then
		return nil, 0
	end
	for guid, item in pairs(inv) do
		if type(item) == "table" and item.Type == "Scroll" and item.Name == name then
			return guid, math.max(tonumber(item.Data and item.Data.Amount) or 1, 0)
		end
	end
	return nil, 0
end

local function equipGuid(guid)
	local c = char()
	local hum = c and c:FindFirstChildOfClass("Humanoid")
	local tool = player:FindFirstChild("Backpack") and player.Backpack:FindFirstChild(guid)
	if not hum or not tool then
		return false
	end
	pcall(function()
		hum:EquipTool(tool) -- takes out whatever is held first, so a swap is one call
	end)
	task.wait(0.1)
	local held = c:FindFirstChildOfClass("Tool")
	return held ~= nil and held.Name == guid
end

-- The shrine's own prompt is 12 studs and the server has no "too far" denial code, so the
-- range check is probably client-side only -- but a snap costs one teleport and settles it.
local function shrineCF()
	local got, node = pcall(function()
		return Utils.WorldFolder.Path({ "Map", "Enchant", "ProxmityAttachment" }) -- the game's own typo
	end)
	if not got or not node then
		return nil
	end
	if node:IsA("Attachment") then
		return CFrame.new(node.WorldPosition + Vector3.new(0, 3, 0))
	end
	local part = node:IsA("BasePart") and node or node:FindFirstChildWhichIsA("BasePart", true)
	return part and (part.CFrame + Vector3.new(0, 3, 0)) or nil
end

-- Rolls until one of `wanted` lands, or the stones run out. `wanted` empty = roll once.
local function enchantRoll(slot, wanted, snap)
	local chan = ev("Enchant")
	if not chan then
		return 0, "no Enchant channel"
	end
	local stone = STONES[slot]
	local _, have = scrollGuid(stone)
	if have <= 0 then
		return 0, "no " .. stone
	end

	local home
	if snap then
		local cf, hrp = shrineCF(), select(2, char())
		if cf and hrp then
			home = hrp.CFrame
			hop(cf)
			task.wait(SNAP)
		end
	end

	local landed, rolls, reason = nil, 0, nil
	local result, denied
	local key = chan:Connect(function(kind, payload)
		if kind == "Result" then
			result = payload
		elseif kind == "Denied" then
			denied = tostring(payload)
		end
	end)

	while true do
		local guid, left = scrollGuid(stone)
		if not guid or left <= 0 then
			reason = reason or ("out of " .. stone)
			break
		end
		if not equipGuid(guid) then
			reason = "couldn't hold the " .. stone
			break
		end
		result, denied = nil, nil
		chan:Fire(true, "Roll")
		local deadline = os.clock() + 8
		while not result and not denied and os.clock() < deadline do
			task.wait(0.05)
		end
		if denied then
			-- Busy is the shrine's cooldown, not a refusal; everything else is terminal.
			if denied == "Busy" then
				task.wait(1)
			else
				reason = "server said " .. denied
				break
			end
		elseif result and type(result) == "table" then
			rolls = rolls + 1
			landed = result.Name
			if not next(wanted) or wanted[landed] then
				reason = "rolled " .. tostring(landed)
				break
			end
		else
			reason = "the shrine never answered"
			break
		end
		task.wait(0.2)
	end

	pcall(function()
		chan:Disconnect(key)
	end)
	if home then
		hop(home)
	end
	rodOut() -- the stone displaced the rod; the farm needs it back in hand
	return rolls, reason or ("rolled " .. tostring(landed))
end

-- reroll -------------------------------------------------------------------------
-- MutationReroll acts on the fish you hold and spends a Mutation Scroll (or Ultra). The
-- confirm is the fish's own Data.Mutation in the save mirror, not the reply -- the reply
-- is a reveal animation we skip.
local function heldFish()
	local c = char()
	local held = c and c:FindFirstChildOfClass("Tool")
	local inv = data() and data().Inventory
	local item = held and type(inv) == "table" and inv[held.Name]
	if type(item) == "table" and item.Type == "Fish" then
		return held.Name, item
	end
	return nil
end

local function dealerCF()
	local got, node = pcall(function()
		return Utils.WorldFolder.Interactable("MutationDealer")
	end)
	local part = got and node and node:FindFirstChildWhichIsA("BasePart", true)
	return part and (part.CFrame + Vector3.new(0, 3, 0)) or nil
end

local function currentMutation(guid)
	local inv = data() and data().Inventory
	local item = type(inv) == "table" and inv[guid]
	return type(item) == "table" and item.Data and item.Data.Mutation or nil
end

local function rerollHeld(ultra, wanted, snap)
	local chan = ev("MutationReroll")
	if not chan then
		return 0, "no MutationReroll channel"
	end
	local guid = heldFish()
	if not guid then
		return 0, "hold the fish you want rerolled"
	end
	local scroll = ultra and Config.MutationRerollConfig.UltraScrollItem or Config.MutationRerollConfig.ScrollItem

	local home
	if snap then
		local cf, hrp = dealerCF(), select(2, char())
		if cf and hrp then
			home = hrp.CFrame
			hop(cf)
			task.wait(SNAP)
		end
	end

	local spins, reason = 0, nil
	local denied
	local key = chan:Connect(function(kind, payload)
		if kind == "Denied" then
			denied = tostring(payload)
		end
	end)

	-- The reveal is ~5.7s of animation the server drives; Skip cuts it, and "Busy" is the
	-- server telling us we asked again before it finished. Back off on that, nothing else.
	local gap = 0.6
	while true do
		local _, left = scrollGuid(scroll)
		if left <= 0 then
			reason = reason or ("out of " .. scroll)
			break
		end
		if wanted[currentMutation(guid) or "None"] then
			reason = "kept " .. tostring(currentMutation(guid) or "None")
			break
		end
		local before = currentMutation(guid)
		denied = nil
		chan:Fire(true, "Spin", ultra and true or false)
		task.wait()
		chan:Fire(true, "Skip") -- the reveal is client-side theatre; the roll already happened

		local deadline = os.clock() + 10
		while currentMutation(guid) == before and not denied and os.clock() < deadline do
			task.wait(0.05)
		end
		if denied then
			if denied == "Busy" then
				gap = math.min(gap * 1.5, 6)
				task.wait(gap)
			else
				reason = "server said " .. denied
				break
			end
		elseif currentMutation(guid) ~= before then
			spins = spins + 1
			gap = math.max(gap * 0.97, 0.3)
			task.wait(gap)
		else
			-- No change and no refusal: the roll landed on the same mutation. Counts as a spin.
			spins = spins + 1
			task.wait(gap)
		end
		if spins > 500 then
			reason = "stopped at 500 spins"
			break
		end
	end

	pcall(function()
		chan:Disconnect(key)
	end)
	if home then
		hop(home)
	end
	return spins, reason or ("now " .. tostring(currentMutation(guid) or "None"))
end

-- upgrades -----------------------------------------------------------------------
-- Cheapest affordable first, which is also the fastest route to Capacity -- every level is
-- one more fish per cast, and the cast is the expensive part.
local function buyUpgrades()
	local buy = ev("Upgrades")
	if not buy then
		return 0
	end
	local d = data()
	local bought = 0
	for _ = 1, 8 do
		local pick, price
		for _, key in ipairs(Config.UpgradesConfig.Order) do
			local level = d.Upgrades and d.Upgrades[key] or 0
			local row = Config.UpgradesConfig[key]
			if row and level < (row.MaxLevel or 0) then
				local cost = Config.UpgradesConfig.GetPrice(key, level)
				if cost <= (d.Cash or 0) and (not price or cost < price) then
					pick, price = key, cost
				end
			end
		end
		if not pick then
			break
		end
		buy:Fire(true, "Buy", pick)
		bought = bought + 1
		task.wait(0.35) -- the reply is a Replicate; give Cash and Upgrades time to land
	end
	return bought
end

-- loop -------------------------------------------------------------------------
-- The game's own "double speed" (really 1.5x, DoubleSpeedConfig.Multiplier) on the arc and
-- bounces. Server state, honoured only when Data.IsInGroup -- and it credits the saved time
-- against FishCaught's minDuration, so it's the one speed-up the claim check knows about.
-- Turned back off with the farm: the game's own cinematic keeps its own copy of the flag.
local function doubleSpeed(on)
	local chan = ev("DoubleSpeed")
	if chan then
		chan:Fire(true, on)
	end
end

local function setFarm(on)
	farm.on = on
	farm.gen = farm.gen + 1
	local mine = farm.gen
	doubleSpeed(on)
	if not on then
		step("idle")
		return
	end
	if not (data() and data().IsInGroup) then
		log("not in the game's group -- joining it makes every flight 1.5x faster")
	end
	task.spawn(function()
		local sinceSell = 0
		local gap = GAP_START -- walked down by the loop; see the pacing note in config
		local nextAt = 0
		while farm.on and farm.gen == mine do
			if not char() then
				step("wait/character")
				say("waiting for a character")
				task.wait(IDLE)
			elseif workspace:GetAttribute("ThrowDisabled") == true then
				step("wait/disabled")
				say("the server has throwing disabled here")
				task.wait(IDLE)
			else
				local equipped, why = rodOut()
				if not equipped then
					step("wait/rod")
					say(why or "no rod")
					task.wait(IDLE)
				else
					if not inArea() then
						step("travel")
						local cf = anchorCF()
						if not cf then
							say("can't find the throw area in this world")
							task.wait(IDLE)
						else
							hop(cf)
						end
					end

					if inArea() then
						topUpBait()

						-- Hold off until the gap has run OR the server says the line is home.
						-- A "Landed" that arrives after the reset beats the clock outright --
						-- casting on the event is free, casting early costs a toast.
						step("pace")
						local firedAt = os.clock()
						while farm.on and farm.gen == mine and os.clock() < nextAt and wire.landedAt < firedAt do
							task.wait(0.05)
						end
						if not (farm.on and farm.gen == mine) then
							return
						end

						local result, picks = cast()
						local forceSell = false
						if result == "ok" then
							sinceSell = sinceSell + 1
							gap = math.max(gap * GAP_DOWN, GAP_MIN)
							nextAt = os.clock() + gap
							local best = picks and picks[1]
							-- receipts, not picks: the server's own count of what it took.
							say(
								("cast %d | %d fish%s | $%s | gap %.2fs")
									:format(
										stats.casts,
										receipts,
										best and (" | " .. best.rarity .. " " .. best.name) or "",
										tostring(math.floor(stats.earned)),
										gap
									)
							)
						else
							stats.refused = stats.refused + 1
							say(result)
							if result:find("no room") then
								forceSell = true -- sweep rather than spin on a full bag
							else
								-- Every refusal is a toast on screen, so back off hard and let the
								-- creep find the floor again from the safe side.
								gap = math.min(gap * GAP_UP, GAP_MAX)
								nextAt = os.clock() + gap
								task.wait(IDLE)
							end
						end

						-- Opening is one packet and a look, and a chest sat in the bag is a chest
						-- whose bait and scrolls aren't working for the next cast.
						if autoOpen and farm.on and farm.gen == mine then
							step("open")
							openLoot()
						end

						-- A full bag refuses every cast, so it always ends the run -- the only
						-- question is whether selling is allowed to clear it first.
						local stopWhy
						local full = fullness()
						if autoSell then
							local due = forceSell or (sellEvery > 0 and sinceSell >= sellEvery) or (full and full >= SELL_AT)
							if due and farm.on and farm.gen == mine then
								step("sell")
								local count, total = sellNow()
								sinceSell = 0
								if count > 0 then
									say(("sold %d fish for $%s"):format(count, tostring(math.floor(total))))
								elseif forceSell then
									stopWhy = "backpack full and nothing matches 'Sell up to' -- widen it or clear some fish"
								end
							end
						elseif forceSell then
							stopWhy = "backpack full -- turn Auto sell on, or sell some fish yourself"
						end

						if stopWhy then
							-- Flip the flag ourselves first: a loop thread's Set can fail on
							-- capability, and then the toggle stays lit over a dead loop.
							farm.on = false
							-- Set re-enters the callback, which writes "stopped" -- so say it after.
							pcall(function()
								farmToggle:Set(false)
							end)
							say(stopWhy)
							return
						end
					end
				end
			end
			task.wait() -- the real pacing is the adaptive gap above; this is just a yield
		end
		if farm.gen == mine then
			step("idle")
		end
	end)
end

-- Separate thread on purpose: a farm thread parked in a yield can't report that it is.
local dogGen = 0
local function startDog()
	dogGen = dogGen + 1
	local mine = dogGen
	task.spawn(function()
		while dogGen == mine do
			if farm.on and os.clock() - markAt > WATCHDOG then
				warn(("[deep] stuck %ds at: %s"):format(math.floor(os.clock() - markAt), mark))
				markAt = os.clock()
			end
			task.wait(5)
		end
	end)
end

-- gui --------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()

local Window = panel({
	game = "Deep Fishing", -- fallback until the live name lands
	folder = "DeepFishing", -- never rename: saved configs orphan
	size = UDim2.fromOffset(520, 440),
})
if not Window then
	return -- panel.lua already said why
end

local Tab = Window:Tab({ Title = "鱼", Icon = "solar:waterdrops-bold" })
local Farm = Tab:Section({ Title = "刷取", Icon = "solar:bolt-circle-bold", Box = true, BoxBorder = true, Opened = true })

farmToggle = Farm:Toggle({
	Title = "自动钓鱼",
	Desc = "Perfect cast, best fish first, no cinematic",
	Value = false,
	Callback = function(on)
		setFarm(on)
		if on then
			say("starting")
		else
			say("stopped")
		end
	end,
})

local catchValues = { "Everything" }
for _, name in ipairs(LADDER) do
	table.insert(catchValues, name)
end
Farm:Dropdown({
	Title = "捕捉自",
	Desc = "Anything below this doesn't take a hook slot. Slots are the scarce thing, not casts",
	Values = catchValues,
	Value = catchFloor,
	Callback = function(v)
		if table.find(catchValues, v) then
			catchFloor = v
		end
	end,
})

local Sell = Tab:Section({ Title = "出售", Icon = "solar:dollar-minimalistic-bold", Box = true, BoxBorder = true, Opened = true })

Sell:Toggle({
	Title = "自动出售",
	Desc = "Off until you've set the rule below. With it off, a full backpack stops the farm",
	Value = autoSell,
	Callback = function(on)
		autoSell = on
	end,
})

local sellValues = { "Nothing" }
for _, name in ipairs(LADDER) do
	table.insert(sellValues, name)
end
Sell:Dropdown({
	Title = "最多出售至",
	Desc = "This rarity and everything below it. Uncommon = sell Common/Uncommon, keep Rare+",
	Values = sellValues,
	Value = sellUpTo,
	Callback = function(v)
		if table.find(sellValues, v) then
			sellUpTo = v
		end
	end,
})

Sell:Toggle({
	Title = "永不卖突变",
	Desc = "A mutated Common outsells a plain Legendary; this keeps it whatever the rarity rule says",
	Value = keepMutated,
	Callback = function(on)
		keepMutated = on
	end,
})

Sell:Input({
	Title = "每 N 次抛竿出售",
	Desc = "0 = only when the backpack is nearly full",
	Value = tostring(sellEvery),
	Placeholder = "20",
	Callback = function(v)
		sellEvery = math.max(tonumber(v) or sellEvery, 0)
	end,
})

Sell:Toggle({
	Title = "走到卖家",
	Desc = "Parks you at NPC_Sell for the call and puts you back. Off if you know the server doesn't check",
	Value = sellSnap,
	Callback = function(on)
		sellSnap = on
	end,
})

Sell:Button({
	Title = "立即出售",
	Callback = function()
		if farm.on then
			say("turn Auto fish off first -- it would teleport you mid-sweep")
			return
		end
		task.spawn(function()
			local count, total = sellNow()
			say(count == 0 and "nothing matched the rule" or ("sold %d fish for $%s"):format(count, tostring(math.floor(total))))
		end)
	end,
})

local Bait = Tab:Section({ Title = "鱼饵", Icon = "solar:magnet-bold", Box = true, BoxBorder = true, Opened = true })

Bait:Toggle({
	Title = "自动使用",
	Desc = "Consumes the highest-luck bait in the bag whenever the active charges hit zero",
	Value = autoUseBait,
	Callback = function(on)
		autoUseBait = on
	end,
})

Bait:Toggle({
	Title = "自动购买",
	Desc = "Buys " .. BUY_QTY .. " when the bag runs out. Only fires when auto use has nothing left to spend",
	Value = autoBuyBait,
	Callback = function(on)
		autoBuyBait = on
	end,
})

local baitValues = { "Best affordable" }
for _, row in ipairs(BAITS) do
	table.insert(baitValues, row.name)
end
Bait:Dropdown({
	Title = "购买",
	Desc = "Best affordable walks down from the highest luck until the cash and the shelf agree",
	Values = baitValues,
	Value = baitTarget,
	Callback = function(v)
		if table.find(baitValues, v) then
			baitTarget = v
			table.clear(stockAsked) -- a new pick deserves a fresh look at the shelf
			table.clear(stock)
		end
	end,
})

Bait:Toggle({
	Title = "走到鱼饵店",
	Desc = "Off by default: the buy is a UI remote with no distance code. Turn it on if buys get refused",
	Value = baitSnap,
	Callback = function(on)
		baitSnap = on
	end,
})

Bait:Button({
	Title = "立即使用",
	Desc = "Spends one of the highest-luck bait in the bag, whatever the active charges are",
	Callback = function()
		local guid, luck = bestBaitGuid()
		local consume = guid and ev("ConsumeBait")
		if not consume then
			say("no bait in the backpack")
			return
		end
		consume:Fire(true, guid)
		say(("used the best bait (luck %s) -- 5 casts"):format(tostring(luck)))
	end,
})

Bait:Button({
	Title = "立即购买",
	Callback = function()
		task.spawn(function()
			local row, why = pickBait()
			if not row then
				say(why or "nothing to buy")
				return
			end
			local n, reason = buyBait(row, BUY_QTY)
			say(reason .. (n > 0 and ("  (%d in the bag)"):format(baitCount(row.name)) or ""))
		end)
	end,
})

local Extra = Tab:Section({ Title = "其他", Icon = "solar:star-bold", Box = true, BoxBorder = true, Opened = true })

Extra:Button({
	Title = "购买升级",
	Desc = "Cheapest affordable first -- Capacity is more fish per cast",
	Callback = function()
		task.spawn(function()
			local n = buyUpgrades()
			say(n == 0 and "nothing affordable" or ("bought %d upgrades"):format(n))
		end)
	end,
})

Extra:Button({
	Title = "兑换代码",
	Desc = "The list comes from the game's own CodesConfig, so it's never stale",
	Callback = function()
		local codes = ev("Codes")
		if not codes then
			return
		end
		task.spawn(function()
			local n = 0
			for _, row in ipairs(Config.CodesConfig.Codes or {}) do
				if type(row) == "table" and type(row.Code) == "string" then
					codes:Fire(true, row.Code)
					n = n + 1
					task.wait(0.35)
				end
			end
			say(("sent %d codes -- the game says which landed"):format(n))
		end)
	end,
})

local worldValues = {}
for key in pairs(Config.WorldsConfig.Worlds) do
	if not Config.WorldsConfig.Worlds[key].NoFishing then
		table.insert(worldValues, key)
	end
end
table.sort(worldValues)
Extra:Dropdown({
	Title = "前往世界",
	Desc = "Costs the unlock price the first time. The farm re-finds the throw area by itself",
	Values = worldValues,
	Value = worldValues[1],
	Callback = function(v)
		if not table.find(worldValues, v) then
			return
		end
		local tp = ev("Teleport")
		if tp then
			tp:Fire(true, v)
			say("asked for " .. v)
		end
	end,
})

-- Loot tab ----------------------------------------------------------------------
-- WindUI hands a Multi dropdown's callback one of three shapes depending on the build
-- panel.lua fetched: a list, a map, or the row tables back. Normalise into a set we own --
-- reading a map as a list leaves the set empty, and an empty set matches nothing.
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

local Loot = Window:Tab({ Title = "战利品", Icon = "solar:box-bold" })
local Open = Loot:Section({ Title = "箱子与笼子", Icon = "solar:box-minimalistic-bold", Box = true, BoxBorder = true, Opened = true })

Open:Toggle({
	Title = "随到随开",
	Desc = "Chests, cages and Like Gifts. One packet each, no walking, nothing to equip",
	Value = autoOpen,
	Callback = function(on)
		autoOpen = on
	end,
})

Open:Button({
	Title = "立即全部打开",
	Callback = function()
		task.spawn(function()
			local n = openLoot()
			say(n == 0 and "nothing to open" or ("opened %d"):format(n))
		end)
	end,
})

local Ench = Loot:Section({ Title = "附魔", Icon = "solar:magic-stick-3-bold", Box = true, BoxBorder = true, Opened = true })

-- Label each enchant with what it actually does, and keep a label -> name map: the ticked
-- set is keyed on the label the dropdown hands back, not on the enchant's own name.
local enchantValues = { [1] = {}, [2] = {} }
local enchantOf = {}
do
	for name, info in pairs(Config.EnchantConfig.Items) do
		-- Pool() skips Locked entries, so the shrine can never roll one: listing it would
		-- be a "stop at" that spins until the stones run out and never says why.
		if not info.Locked then
			local bits = {}
			for effect, amount in pairs(info.Effects or {}) do
				table.insert(bits, effect .. " " .. tostring(amount))
			end
			table.sort(bits)
			local label = name .. (#bits > 0 and (" (" .. table.concat(bits, ", ") .. ")") or "")
			enchantOf[label] = name
			table.insert(enchantValues[info.Slot == 2 and 2 or 1], label)
		end
	end
	table.sort(enchantValues[1])
	table.sort(enchantValues[2])
end

local enchantSlot = 1
local enchantWanted = {}
local enchantDrop

Ench:Dropdown({
	Title = "槽位",
	Desc = "Normal spends an Enchant Stone (slot 1); Ultra spends an Ultra Stone (slot 2)",
	Values = { "Normal", "Ultra" },
	Value = "Normal",
	Callback = function(v)
		enchantSlot = v == "Ultra" and 2 or 1
		table.clear(enchantWanted) -- the old picks belong to the other slot's list
		if enchantDrop then
			pcall(function()
				enchantDrop:Refresh(enchantValues[enchantSlot])
			end)
		end
	end,
})

enchantDrop = Ench:Dropdown({
	Title = "停止于",
	Desc = "Rolls until one of these lands or the stones run out. Nothing ticked = roll once",
	Values = enchantValues[1],
	Multi = true,
	AllowNone = true,
	Value = {},
	Callback = function(v)
		table.clear(enchantWanted) -- held live by a running roll; replacing it would orphan the read
		for label in pairs(ticked(v)) do
			local name = enchantOf[label]
			if name then
				enchantWanted[name] = true
			end
		end
	end,
})

Ench:Button({
	Title = "抽取神龛",
	Callback = function()
		if farm.on then
			say("turn Auto fish off first -- enchanting swaps the rod out of your hand")
			return
		end
		task.spawn(function()
			local rolls, why = enchantRoll(enchantSlot, enchantWanted, sellSnap)
			say(("%d rolls -- %s"):format(rolls, why))
		end)
	end,
})

local Roll = Loot:Section({ Title = "突变重抽", Icon = "solar:refresh-bold", Box = true, BoxBorder = true, Opened = true })

local mutationValues = { "None" }
for _, name in ipairs(Config.MutationRerollConfig.RollOrder()) do
	table.insert(mutationValues, name)
end
local mutationWanted = {}
local rerollUltra = false

Roll:Toggle({
	Title = "超级卷轴",
	Desc = "Spends Ultra Mutation Scrolls: better odds, and size only ever goes up",
	Value = rerollUltra,
	Callback = function(on)
		rerollUltra = on
	end,
})

Roll:Dropdown({
	Title = "停止于",
	Desc = "Spins the held fish until its mutation is one of these, or the scrolls run out",
	Values = mutationValues,
	Multi = true,
	AllowNone = true,
	Value = {},
	Callback = function(v)
		table.clear(mutationWanted)
		for name in pairs(ticked(v)) do
			mutationWanted[name] = true
		end
	end,
})

Roll:Button({
	Title = "重抽持有鱼",
	Desc = "Equip the fish first -- the remote acts on what you hold",
	Callback = function()
		if farm.on then
			say("turn Auto fish off first -- rerolling needs the fish in your hand, not the rod")
			return
		end
		if not next(mutationWanted) then
			say("tick at least one mutation, or it would spin forever")
			return
		end
		task.spawn(function()
			local spins, why = rerollHeld(rerollUltra, mutationWanted, sellSnap)
			say(("%d spins -- %s"):format(spins, why))
		end)
	end,
})

-- Two rows, one message: half the buttons live on the Loot tab and a status you have to
-- switch tabs to read is a status nobody reads.
local lines = {
	Extra:Paragraph({ Title = "状态", Desc = "idle" }),
	Roll:Paragraph({ Title = "状态", Desc = "idle" }),
}

-- A resumed loop thread lacks the capability the hidden GUI needs; Heartbeat runs with ours.
local drain = RunService.Heartbeat:Connect(function()
	if pending == nil then
		return
	end
	local msg = pending
	pending = nil
	local wrote = false
	for _, row in ipairs(lines) do
		if pcall(function()
			row:SetDesc(msg)
		end) then
			wrote = true
		end
	end
	if not wrote then
		log(msg)
	end
end)

startDog()

do
	local cap, free = claimCap()
	say(("ready -- %d hook slots, %d backpack slots free"):format(cap, free))
end

-- close ------------------------------------------------------------------------
local function stopAll()
	setFarm(false)
	dogGen = dogGen + 1
	-- The server's cast guard outlives the panel; leaving it set refuses your next manual cast.
	pcall(function()
		local cancel = ev("CancelThrow")
		if cancel then
			cancel:Fire(true)
		end
	end)
	pcall(function()
		drain:Disconnect()
	end)
	pcall(function()
		if stockConn then
			stockConn:Disconnect()
		end
	end)
	pcall(function()
		local chan = ev("ThrowRod")
		if chan and wireConn then
			chan:Disconnect(wireConn)
		end
	end)
	pcall(function()
		local chan = ev("FishesReceivedNotification")
		if chan and receiptConn then
			chan:Disconnect(receiptConn)
		end
	end)
end

Window:OnDestroy(function()
	stopAll()
	getgenv().deepFishingStop = nil
end)

getgenv().deepFishingStop = function()
	stopAll()
	pcall(function()
		Window:Destroy()
	end)
	getgenv().deepFishingStop = nil
end
