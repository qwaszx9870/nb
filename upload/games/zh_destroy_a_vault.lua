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

--[[ Destroy a Vault -- roll, buy, place, collect, upgrade, rewards, meteor cores (91034536684382)

     ROLL    : presses your Roll machine the moment the server is ready for the next roll
               (RollPrompt enabled and RollRevealReadyAt passed: 12 of 12 landed, ~3.2s a roll, ~10s
               after a rare one). Uses the free Lucky Roll instead when the daily reward has one pending.
     BUY     : after each reveal, buys best DPS first, within the price box: any robot you picked by
               name, plus offers whose rarity you ticked that (by default) beat your weakest placed
               robot or fill an empty holder. Stops at the owned-robot cap. Waits for
               RollRevealReadyAt: earlier is refused (probed).
     EQUIP   : fills every empty holder with your best inventory robot, then swaps the weakest placed
               robot for a stronger one from inventory. Uses the game's own EquipFirstRobotById so the
               hotbar keeps working; falls back to the probed InventorySelect path.
     COLLECT : picks up the gold pile and deposits it at the smelter from wherever you stand (both
               committed from 35 studs, probed); if the server does not answer, stands on the floor
               halfway between them (~30 studs from each) and does both from there.
     UPGRADE : cheapest affordable of what you tick: robot damage, robot battery, roll luck, roll spots,
               vault tier, next robot holder, per-robot damage up to the level-cap box (the game has
               no per-robot max; each level costs 1.3x the last). All remote, no walking (probed).
     REWARDS : daily, playtime milestones, the free wheel spin (needs a hop to the wheel: it is
               range-checked) and the free offline claim.
     CORES   : during a meteor event, hops to each of your landed core meteors and claims it.
     BOSS    : during the hourly boss fight, hops to each energy core that lands for you, picks it up
               and loads it into your strongest ground robot from where you stand (server reach 400).

     Probed and dead (do not re-probe):
       claim an offer before RollRevealReadyAt     no sequence change, no robot (3 of 3)
       roll from 35 studs                          no answer: stand within 11.5
       equip prompt from 35 studs                  no answer: stand within 16, Tool held
       upgrade with a stale level arg              "StateChanged", nothing spent: the arg is a guard, no skipping
       InventorySelect RequestGeneration=1         "StaleRequest": the generation must exceed the server's last
     UNPROVEN (log their first outcome to F9): core claim, boss core pickup + load, playtime claim, Lucky Roll press,
       EquipFirstRobotById, gold pickup/deposit from 45-60 studs.
     Not wired (Robux): auto-collect / fast-spin passes, offline "FiveTimes", paid wheel spins,
       StealOfferPrompt, skip offers, Lucky Roll credits purchase, island unlock (RobotHolderPurchaseRequest
       with a trailing true: unknown whether paid). Smelter speed is not wired either: deposits are instant
       (EconomyConfig.InstantSmelterCashEnabled), so it buys nothing.

     RightControl opens / closes the panel. Stop: getgenv().vaultStop() ]]

-- config ---------------------------------------------------------------------
local NEAR = 4 -- studs from a prompt when we stand at it (roll 11.5, claim 7.2, holder 16 are the limits)
local SETTLE = 0.25 -- after a hop, before the press: the server must see the new position
local PRESS_CONFIRM = 2.5 -- a press must move the prompt's feedback sequence inside this
local READY_PAD = 0.1 -- past RollRevealReadyAt before rolling / buying (0.1 bought 3 of 3)
local ROLL_WAIT_MAX = 15 -- longest wait for the machine to be ready (a rare roll holds it ~10s)
local EQUIP_EVERY = 3
local TOOL_WAIT = 4 -- after a select, the robot Tool must show up inside this
local COLLECT_EVERY = 3
local FAR_PROVEN = 35 -- pickup and deposit both committed from 35 studs (probed); from ~45 the deposit went unanswered
local COLLECT_REACH = 33 -- one floor spot serves both when pile and smelter are under 2x this apart
local GROUND_CAST = 40 -- how far below a standing spot to look for the floor
local UPGRADE_EVERY = 1
local UPGRADE_BACKOFF = 10 -- an upgrade the server did not take is not retried for this long
local REWARD_EVERY = 60
local CORE_SCAN = 1
local CORE_BENCH = 10 -- a core claim that did not land is retried after this
local MAX_PRICE_PCT = 50 -- an offer may cost at most this % of your cash (the box in the panel changes it)
local ROBOT_LEVEL_CAP = 25 -- per-robot upgrades stop at this level (the box in the panel changes it; the game has no max)
local REPLY_WAIT = 8 -- an InvokeServer that has not answered by now is given up on
local CLAIM_ENABLE_WAIT = 1.5 -- after the reveal, wait up to this long for an offer's claim prompt to switch on

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local player = Players.LocalPlayer

if getgenv and getgenv().vaultStop then
	getgenv().vaultStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[vault]", ...)
end

-- The panel strip is drained from a Heartbeat (our own identity); loop threads only write here.
local pending, lastSaid = {}, nil
local function say(msg, quiet)
	pending.now = msg
	if not quiet and msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

-- game -----------------------------------------------------------------------
local VR = ReplicatedStorage:WaitForChild("VaultRemotes", 15)
local Shared = ReplicatedStorage:WaitForChild("Shared", 15)
local ok, RobotDefinitions, RarityOddsConfig, EconomyConfig, RobotUpgradePolicy, RollLuckUpgradePolicy, RollPedestalUpgradePolicy, RobotHolderPricePolicy, InventoryPresentationPolicy, LimitedRobotPolicy, MeteorEventConfig, BossVaultConfig =
	pcall(function()
		return require(Shared.config.RobotDefinitions),
			require(Shared.config.RarityOddsConfig),
			require(Shared.config.EconomyConfig),
			require(Shared.economy.RobotUpgradePolicy),
			require(Shared.economy.RollLuckUpgradePolicy),
			require(Shared.economy.RollPedestalUpgradePolicy),
			require(Shared.economy.RobotHolderPricePolicy),
			require(Shared.presentation.InventoryPresentationPolicy),
			require(Shared.data.LimitedRobotPolicy),
			require(Shared.weather.MeteorEventConfig),
			require(Shared.boss.BossVaultConfig)
	end)
if not (VR and ok) then
	warn("[vault] the game's modules did not load:", RobotDefinitions)
	return
end
local function R(name)
	return VR:FindFirstChild(name)
end

-- The live session-data mirror is the PlayerScripts copy (probed: the StarterPlayer copy is never started).
local client = player:WaitForChild("PlayerScripts"):WaitForChild("Client", 15)
local SDC, Inventory
do
	local m = client and client:FindFirstChild("SessionDataClient")
	local good, mod = pcall(require, m)
	if good and type(mod) == "table" and pcall(mod.GetCash) then
		SDC = mod
	end
	local im = client and client:FindFirstChild("InventoryClient")
	local good2, mod2 = pcall(require, im)
	Inventory = good2 and type(mod2) == "table" and mod2 or nil
end
if not SDC then
	warn("[vault] the game's session data is not readable (PlayerScripts.Client.SessionDataClient)")
	return
end
local function sd(name, ...)
	local f = SDC[name]
	if type(f) ~= "function" then
		return nil
	end
	local good, v = pcall(f, ...)
	return good and v or nil
end
local function cash()
	return tonumber(tostring(sd("GetCash"))) or 0 -- the mirror hands cash over as a string
end

local SUFFIX = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }
local function fmt(n)
	n = tonumber(n) or 0
	local i = 1
	while n >= 1000 and i < #SUFFIX do
		n /= 1000
		i += 1
	end
	return ("%.3g"):format(n) .. SUFFIX[i]
end
assert(fmt(25000) == "25K" and fmt("1500") == "1.5K" and fmt(100) == "100", "fmt")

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

-- InvokeServer has no timeout; a handler that never answers would park the loop forever.
local function invoke(remote, ...)
	if not remote then
		return nil
	end
	local args, done, out = table.pack(...), false, nil
	task.spawn(function()
		out = table.pack(pcall(remote.InvokeServer, remote, table.unpack(args, 1, args.n)))
		done = true
	end)
	local dl = os.clock() + REPLY_WAIT
	while not done and os.clock() < dl do
		task.wait()
	end
	if not (out and out[1]) then
		return nil
	end
	return out[2], out[3], out[4]
end

-- A robot's DPS by the game's own formula (InventoryClient.formatRobotDps). The global upgrade
-- multiplier is the same for every robot, so ranking passes level 1 for it.
-- ponytail: mutations are not counted; a mutated robot ranks as its plain self
local function dps(robotId, level)
	local d = RobotDefinitions.Get(robotId)
	if not d then
		return 0
	end
	local good, v = pcall(function()
		local base = LimitedRobotPolicy.BaseDamage(d, d.Rarity == "Limited" and sd("GetRobotInventory") or nil)
		return InventoryPresentationPolicy.ResolveDps(base, d.AttackInterval, 1, level or 1)
	end)
	return good and tonumber(v) or (d.Damage or 0)
end
assert(dps("r65", 1) > dps("r20", 1) and dps("r02", 1) > dps("common_tank", 1), "dps ranks stronger robots higher")

local RARITIES = {}
for _, b in ipairs(RarityOddsConfig.Bands) do
	RARITIES[#RARITIES + 1] = b.Rarity
end

-- world -----------------------------------------------------------------------
local function myPlot()
	local playable = workspace:FindFirstChild("playable")
	for _, m in ipairs(playable and playable:GetChildren() or {}) do
		if m:GetAttribute("OwnerUserId") == player.UserId then
			return m
		end
	end
	return nil
end

local function findPrompt(name, under)
	if not under then
		return nil
	end
	for _, d in ipairs(under:GetDescendants()) do
		if d.Name == name and d:IsA("ProximityPrompt") then
			return d
		end
	end
	return nil
end

local function machinery()
	local plot = myPlot()
	return plot and plot:FindFirstChild("Machinery")
end

local function ppos(p)
	local a = p and p.Parent
	if not a then
		return nil
	end
	if a:IsA("Attachment") then
		return a.WorldPosition
	end
	if a:IsA("BasePart") then
		return a.Position
	end
	local bp = p:FindFirstAncestorWhichIsA("BasePart")
	return bp and bp.Position
end

local function root()
	local c = player.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

local function distTo(p)
	local r, q = root(), ppos(p)
	return (r and q) and (r.Position - q).Magnitude or math.huge
end

-- The server confirms every interaction by bumping a sequence attribute on the prompt itself.
local SEQ = {
	RollPrompt = { "RollFeedbackSequence", "RollResult" },
	LuckyRollPrompt = { "RollFeedbackSequence", "RollResult" },
	ClaimRobotPrompt = { "RobotClaimPurchaseFeedbackSequence", "PurchaseResult" },
	TreasurePickupPrompt = { "InteractionFeedbackSequence", "InteractionResult" },
	SmelterDepositPrompt = { "InteractionFeedbackSequence", "InteractionResult" },
	EquipRobotPrompt = { "EquipFeedbackSequence", "PlacementResult" },
}
local function seq(p)
	local s = SEQ[p.Name]
	if not s then
		return 0, nil
	end
	return p:GetAttribute(s[1]) or 0, p:GetAttribute(s[2])
end

-- Press and wait for the server's answer: returns true (sequence moved), the result code.
-- Prompts without a sequence (cores, wheel) return nil: the caller confirms on its own signal.
local function press(p)
	if not fireproximityprompt then
		return false, "no fireproximityprompt"
	end
	local a = seq(p)
	local good, err = pcall(fireproximityprompt, p)
	if not good then
		return false, tostring(err)
	end
	if not SEQ[p.Name] then
		return nil, nil
	end
	local dl = os.clock() + PRESS_CONFIRM
	while os.clock() < dl and seq(p) == a do
		task.wait()
	end
	local b, res = seq(p)
	return b ~= a, res
end

-- character: one claim, one pin ------------------------------------------------
-- Roll/buy, equip, the wheel and cores all need the character next to something. One busy flag;
-- whoever holds it may pin the root. Returns whether fn RAN (not whether it worked).
local busy, pinCF = false, nil
local function claim(fn)
	if busy then
		return false
	end
	busy = true
	local good, err = pcall(fn)
	pinCF = nil
	busy = false
	if not good then
		warn("[vault]", err)
	end
	return true
end

-- The roll loop re-claims a frame after it lets go, so everyone else queues: the roll loop
-- only claims while nobody is waiting.
local waiting = 0
local function claimWait(fn, timeout)
	waiting += 1
	local dl = os.clock() + (timeout or 20)
	while busy and os.clock() < dl do
		task.wait()
	end
	waiting -= 1
	return claim(fn)
end

-- Feet on the floor under pos: cast down past the prompt's own height (pile and smelter prompts hang
-- in the air), ignoring our character and anything you can walk through.
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true
local function ground(pos)
	local c = player.Character
	rayParams.FilterDescendantsInstances = c and { c } or {}
	local hit = workspace:Raycast(pos + Vector3.new(0, 2, 0), Vector3.new(0, -GROUND_CAST, 0), rayParams)
	if not hit then
		return pos
	end
	local hum = c and c:FindFirstChildOfClass("Humanoid")
	local r = root()
	return Vector3.new(pos.X, hit.Position.Y + (hum and hum.HipHeight or 2) + (r and r.Size.Y / 2 or 1), pos.Z)
end

local function stand(pos)
	local p = ground(pos)
	local r = root()
	-- keep the way we face; only the position moves
	pinCF = r and (CFrame.new(p) * (r.CFrame - r.CFrame.Position)) or CFrame.new(p)
	task.wait(SETTLE)
end

-- a standing spot NEAR studs from the prompt, toward the plot's middle, a little above it
local function spot(p, d)
	local q = ppos(p)
	local plot = myPlot()
	local c = plot and plot:GetPivot().Position or q
	local dir = Vector3.new(c.X - q.X, 0, c.Z - q.Z)
	dir = dir.Magnitude > 0.5 and dir.Unit or Vector3.xAxis
	return q + dir * (d or NEAR) + Vector3.new(0, 3, 0)
end

-- robots ----------------------------------------------------------------------
local function holders()
	local out = {}
	local plot = myPlot()
	local islands = plot and plot:FindFirstChild("Islands")
	for _, d in ipairs(islands and islands:GetDescendants() or {}) do
		local n = d:IsA("Model") and tonumber(d.Name:match("^RobotHolder_(%d+)$"))
		if n then
			local state = d:GetAttribute("RobotHolderVisualState")
			if not state then
				for _, x in ipairs(d:GetDescendants()) do
					state = x:GetAttribute("RobotHolderVisualState")
					if state then
						break
					end
				end
			end
			out[#out + 1] = { n = n, id = "robot_holder_" .. n, prompt = findPrompt("EquipRobotPrompt", d), state = state }
		end
	end
	table.sort(out, function(a, b)
		return a.n < b.n
	end)
	return out
end

local function placed()
	local out = {}
	local plot = myPlot()
	local rr = plot and plot:FindFirstChild("RuntimeRobots")
	for _, m in ipairs(rr and rr:GetChildren() or {}) do
		local rt = m:FindFirstChild("RobotRuntimeRoot") or m
		local function a(k)
			local v = rt:GetAttribute(k)
			if v == nil then
				v = m:GetAttribute(k)
			end
			return v
		end
		local iid, rid, holder = a("RobotInstanceId"), a("RobotId"), a("RobotHolderId")
		if iid and rid and holder then
			local lvl = a("RobotDamageLevel") or 1
			out[#out + 1] = { iid = iid, rid = rid, holder = holder, lvl = lvl, score = dps(rid, lvl) }
		end
	end
	return out
end

local function inventory()
	local out = {}
	for _, r in ipairs(sd("GetRobotInventory") or {}) do
		out[#out + 1] = { iid = r.InstanceId, rid = r.RobotId, lvl = r.DamageLevel or 1, score = dps(r.RobotId, r.DamageLevel or 1) }
	end
	table.sort(out, function(a, b)
		return a.score > b.score
	end)
	return out
end

local function weakestPlaced(list)
	local w
	for _, r in ipairs(list or placed()) do
		if not w or r.score < w.score then
			w = r
		end
	end
	return w
end

local function emptyHolders()
	local out = {}
	for _, h in ipairs(holders()) do
		if h.state == "UnlockedEmpty" and h.prompt then
			out[#out + 1] = h
		end
	end
	return out
end

-- Owned cap: 200, or 1000 with the paid extension (EconomyConfig). The server's own "full" notice wins.
local fullUntil = 0
local function ownedCap(owned)
	return owned > EconomyConfig.MaximumOwnedRobots and EconomyConfig.MaximumPaidOwnedRobots or EconomyConfig.MaximumOwnedRobots
end

local stats = { rolls = 0, lucky = 0, bought = 0, placedN = 0, swaps = 0, banked = 0, upgrades = 0, cores = 0, bossCores = 0, rewards = 0 }
local firstSeen = {} -- UNPROVEN branches print their first outcome once
local function first(key, ...)
	if not firstSeen[key] then
		firstSeen[key] = true
		log("first " .. key .. ":", ...)
	end
end

-- roll + buy ---------------------------------------------------------------------
local rollOn, buyOn = false, false
local rarityOn = {}
local nameOn = {} -- robot ids picked by name in the panel
local robotCap = ROBOT_LEVEL_CAP
local onlyBetter = true
local maxPct = MAX_PRICE_PCT
local luckyPending = false -- refreshed by the reward pass (daily projection)

local function roler()
	local m = machinery()
	local p = findPrompt("RollPrompt", m)
	return p, p and (p.Parent:IsA("BasePart") and p.Parent or p:FindFirstAncestorWhichIsA("BasePart"))
end

local function readyIn(part)
	local ry = part and part:GetAttribute("RollRevealReadyAt")
	return ry and (ry - workspace:GetServerTimeNow()) or 0
end

local function offers()
	local out = {}
	local m = machinery()
	for _, ped in ipairs(m and m:GetChildren() or {}) do
		if ped.Name:match("^RollPedestal%d+$") then
			local id, carrier = ped:GetAttribute("RollRobotId"), ped
			if not id then
				for _, d in ipairs(ped:GetDescendants()) do
					id = d:GetAttribute("RollRobotId")
					if id then
						carrier = d
						break
					end
				end
			end
			local d = id and RobotDefinitions.Get(id)
			local p = findPrompt("ClaimRobotPrompt", ped)
			if d and p and d.PurchasePrice then
				out[#out + 1] = {
					id = id,
					def = d,
					prompt = p,
					carrier = carrier,
					offerId = carrier:GetAttribute("RollOfferId"),
					price = d.PurchasePrice,
					score = dps(id, 1),
				}
			end
		end
	end
	table.sort(out, function(a, b)
		return a.score > b.score
	end)
	return out
end

local function buyPass(alive)
	if os.clock() < fullUntil then
		return
	end
	local inv, pl = inventory(), placed()
	local owned = #inv + #pl
	local free = #emptyHolders()
	local weak = weakestPlaced(pl)
	for _, o in ipairs(offers()) do
		if not alive() then
			return
		end
		if owned >= ownedCap(owned) then
			say(("owned cap %d reached: not buying"):format(owned))
			return
		end
		local c = cash()
		-- a robot you named is bought whatever its rarity and whatever you have placed; the rest go
		-- through the rarity ticks and the "beats my weakest" rule
		local named = nameOn[o.id] == true
		local worth = o.price <= c * maxPct / 100
			and (named or (rarityOn[o.def.Rarity] and (not onlyBetter or free > 0 or not weak or o.score > weak.score)))
		if worth then
			stand(spot(o.prompt))
			local n0 = #(sd("GetRobotInventory") or {})
			-- The claim prompt can still be disabled on our client a moment after the reveal (all three
			-- early misses in probe 2 had it off): wait for it, and if the same offer is still there after
			-- an unanswered press, open it client-side and press once more.
			local dl = os.clock() + CLAIM_ENABLE_WAIT
			while not o.prompt.Enabled and os.clock() < dl do
				task.wait()
			end
			local en = o.prompt.Enabled
			local acked, res = press(o.prompt)
			if not acked and o.carrier.Parent and o.carrier:GetAttribute("RollOfferId") == o.offerId then
				o.prompt.Enabled = true
				acked, res = press(o.prompt)
				first("claim retry with prompt opened", acked, res)
			end
			task.wait(0.2)
			local n1 = #(sd("GetRobotInventory") or {})
			if acked and (n1 > n0 or res == "Purchased") then
				stats.bought += 1
				owned += 1
				if free > 0 then
					free -= 1
				end
				say(("bought %s (%s) for %s"):format(o.def.DisplayName or o.id, o.def.Rarity, fmt(o.price)))
			else
				-- no ack = the server never answered (the result shown would be the previous press's)
				local what = acked and ("refused: " .. tostring(res)) or "no answer"
				warn(("[vault] buy %s: %s %s price %s cash %s enabled %s offer still up %s dist %.1f readyIn %.2f"):format(
					what, o.id, o.def.Rarity, fmt(o.price), fmt(c), tostring(en),
					tostring(o.carrier.Parent ~= nil and o.carrier:GetAttribute("RollOfferId") == o.offerId), distTo(o.prompt), readyIn(select(2, roler()))))
			end
		end
	end
end

local genRoll = 0
local function rollLoop(mine)
	local function alive()
		return (rollOn or buyOn) and genRoll == mine
	end
	local lastBuyCheck = 0
	while alive() do
		local rp, part = roler()
		if not rp then
			say("Roll machine not found (is your plot loaded?)")
			task.wait(2)
		elseif waiting > 0 then
			task.wait() -- someone queued for the character: let them have it
		elseif rollOn then
			-- Every wait happens OUTSIDE the claim: a rare reveal holds the machine ~10s and a boss core
			-- lives 15s, so the character must stay free while we only wait.
			local dl = os.clock() + ROLL_WAIT_MAX
			while alive() and os.clock() < dl and not (rp.Enabled and readyIn(part) <= -READY_PAD) do
				task.wait()
			end
			local acked
			if alive() and waiting == 0 then
				claim(function()
					stand(spot(rp))
					local lucky = findPrompt("LuckyRollPrompt", machinery())
					local useLucky = luckyPending and lucky and lucky.Enabled
					local res
					acked, res = press(useLucky and lucky or rp)
					if useLucky then
						first("lucky roll", acked, res)
						if acked then
							stats.lucky += 1
							luckyPending = false
						end
					end
					if acked then
						stats.rolls += 1
					elseif distTo(rp) > rp.MaxActivationDistance then
						say(("roll not answered: %.0f studs from the machine"):format(distTo(rp)))
					end
				end)
			end
			if buyOn and acked then
				local dl2 = os.clock() + ROLL_WAIT_MAX
				while alive() and os.clock() < dl2 and readyIn(part) > -READY_PAD do
					task.wait()
				end
				if alive() then
					claimWait(function()
						buyPass(alive)
					end, 5)
				end
			end
			task.wait()
		else -- Buy alone: take what the machine shows, once its reveal is over
			if os.clock() - lastBuyCheck > 1 and readyIn(part) <= -READY_PAD then
				lastBuyCheck = os.clock()
				claim(function()
					buyPass(alive)
				end)
			end
			task.wait(0.2)
		end
	end
end

local function setRollBuy()
	genRoll += 1
	local mine = genRoll
	if rollOn or buyOn then
		task.spawn(function()
			local good, err = pcall(rollLoop, mine)
			if not good then
				warn("[vault] roll loop died:", err)
			end
		end)
	end
end

-- equip -----------------------------------------------------------------------
local equipOn, genEquip = false, 0
local selGen, selReply = 0, nil
local selCon = R("InventorySelect") and R("InventorySelect").OnClientEvent:Connect(function(t)
	selReply = t
	if type(t) == "table" and type(t.RequestGeneration) == "number" and t.Accepted then
		selGen = math.max(selGen, t.RequestGeneration)
	end
end)

local function robotTool(iid, rid)
	for _, c in ipairs({ player.Character, player:FindFirstChildOfClass("Backpack") }) do
		for _, t in ipairs(c and c:GetChildren() or {}) do
			if t:IsA("Tool") and t:GetAttribute("VaultGameRobotTool") == true
				and (t:GetAttribute("RobotInstanceId") == iid or (iid == nil and t:GetAttribute("RobotId") == rid)) then
				return t
			end
		end
	end
	return nil
end

-- Get the robot's Tool into your hands. The game's own EquipFirstRobotById keeps its select counter
-- in step with the server's; our raw InventorySelect has to jump past it (StaleRequest otherwise),
-- which leaves the hotbar's own selects stale until it catches up.
local function holdRobot(r)
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if not hum then
		return nil
	end
	pcall(hum.UnequipTools, hum)
	if Inventory and type(Inventory.EquipFirstRobotById) == "function" then
		local done, res = false, nil
		local good = pcall(Inventory.EquipFirstRobotById, r.rid, function(s, e)
			done, res = true, { s, e }
		end)
		local dl = os.clock() + TOOL_WAIT
		while good and not done and os.clock() < dl do
			task.wait()
		end
		local tool = robotTool(nil, r.rid)
		first("EquipFirstRobotById", good, res and res[1], res and res[2], tool and tool.Parent and tool.Parent.Name)
		if tool and tool.Parent == player.Character then
			return tool
		end
	end
	for _ = 1, 4 do
		selGen += 1
		selReply = nil
		pcall(function()
			R("InventorySelect"):FireServer({ RequestGeneration = selGen, RobotInstanceId = r.iid })
		end)
		local dl = os.clock() + 3
		while not selReply and os.clock() < dl do
			task.wait()
		end
		if not (selReply and selReply.Code == "StaleRequest") then
			break
		end
		selGen += 25
	end
	local tool
	local dl = os.clock() + TOOL_WAIT
	repeat
		tool = robotTool(r.iid)
		task.wait()
	until tool or os.clock() > dl
	if tool then
		pcall(hum.EquipTool, hum, tool)
		task.wait(0.2)
	end
	return tool and tool.Parent == player.Character and tool or nil
end

local function holderOf(iid)
	for _, x in ipairs(placed()) do
		if x.iid == iid then
			return x.holder
		end
	end
	return nil
end

local function placeInto(r, h)
	if not holdRobot(r) then
		warn(("[vault] could not get %s into your hands (select reply %s)"):format(r.rid, selReply and tostring(selReply.Code) or "none"))
		return false
	end
	stand(spot(h.prompt, NEAR + 1))
	-- Same as the claim prompt: a holder just emptied or never used can still be disabled on our
	-- client (seen: no answer at 6 studs, placed on the next pass). Wait for it, then open it once.
	local dl = os.clock() + CLAIM_ENABLE_WAIT
	while not h.prompt.Enabled and os.clock() < dl do
		task.wait()
	end
	local en = h.prompt.Enabled
	local acked, res = press(h.prompt)
	if not acked then
		h.prompt.Enabled = true
		acked, res = press(h.prompt)
		first("place retry with prompt opened", acked, res)
	end
	task.wait(0.3)
	local at = holderOf(r.iid)
	if at == h.id or (acked and res == "Placed") then
		return true
	end
	local what = acked and ("refused: " .. tostring(res)) or "no answer"
	local tool = robotTool(r.iid, r.rid)
	warn(("[vault] place %s: %s -> %s enabled %s held %s dist %.1f"):format(
		what, r.rid, h.id, tostring(en), tostring(tool ~= nil and tool.Parent == player.Character), distTo(h.prompt)))
	return false
end

local function equipPass(alive)
	local inv = inventory()
	if #inv == 0 then
		return
	end
	local byId = {}
	for _, h in ipairs(holders()) do
		byId[h.id] = h
	end
	local i = 1
	for _, h in ipairs(emptyHolders()) do
		if not alive() or not inv[i] then
			break
		end
		if placeInto(inv[i], h) then
			stats.placedN += 1
			say(("placed %s on %s"):format(inv[i].rid, h.id))
		end
		i += 1
	end
	while alive() and inv[i] do
		local weak = weakestPlaced()
		if not (weak and inv[i].score > weak.score) then
			break
		end
		local h = byId[weak.holder]
		if not (h and h.prompt) then
			break
		end
		local s, code = invoke(R("RobotHolderAction"), "Remove", weak.holder)
		if s ~= true then
			warn("[vault] remove refused:", weak.holder, weak.rid, tostring(code))
			break
		end
		task.wait(0.4)
		if placeInto(inv[i], h) then
			stats.swaps += 1
			say(("swapped %s -> %s on %s"):format(weak.rid, inv[i].rid, h.id))
		end
		i += 1
	end
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if hum then
		pcall(hum.UnequipTools, hum)
	end
end

local function setEquip(on)
	genEquip += 1
	local mine = genEquip
	equipOn = on
	if not on then
		return
	end
	task.spawn(function()
		local function alive()
			return equipOn and genEquip == mine
		end
		while alive() do
			if #inventory() > 0 then -- nothing to place: don't queue for the character
				claimWait(function()
					equipPass(alive)
				end)
			end
			task.wait(EQUIP_EVERY)
		end
	end)
end

-- collect ---------------------------------------------------------------------
-- Pickup and deposit both committed from 35 studs (probed). First try from wherever we stand; if the
-- server does not answer, hop once to the floor spot halfway between pile and smelter (30 studs from
-- each on the probed plot) and do both from there, feet on the ground.
local collectOn, genCollect = false, 0

local function treasureNum(k)
	local t = sd("GetTreasureState")
	return t and tonumber(tostring(t[k])) or 0
end

local function collectSpot(pile, smelt)
	local a, b = ppos(pile), ppos(smelt)
	if a and b and (a - b).Magnitude / 2 <= COLLECT_REACH then
		return (a + b) / 2
	end
	return nil -- too far apart on this plot: stand next to each in turn
end

-- Press only what is within the proven reach (35 studs); a press from further was seen to go
-- unanswered, and that costs PRESS_CONFIRM for nothing. Returns true when nothing is left to do.
local function collectStep(pile, smelt, final)
	if treasureNum("PileGold") > 0 and treasureNum("CarriedGold") == 0 and distTo(pile) <= FAR_PROVEN then
		local acked = press(pile)
		if acked then -- the mirror's CarriedGold lands a moment after the prompt's sequence
			local dl = os.clock() + 1
			while treasureNum("CarriedGold") == 0 and os.clock() < dl do
				task.wait()
			end
		elseif final then
			warn(("[vault] gold pickup got no answer from %.1f studs"):format(distTo(pile)))
		end
	end
	if treasureNum("CarriedGold") > 0 and distTo(smelt) <= FAR_PROVEN then
		local c0 = cash()
		local acked = press(smelt)
		if acked then
			stats.banked += math.max(0, cash() - c0)
		elseif final then
			warn(("[vault] deposit got no answer from %.1f studs"):format(distTo(smelt)))
		end
	end
	local leftPile = treasureNum("PileGold") > 0 and treasureNum("CarriedGold") == 0
	return not leftPile and treasureNum("CarriedGold") == 0
end

local function collectPass()
	local m = machinery()
	local pile, smelt = findPrompt("TreasurePickupPrompt", m), findPrompt("SmelterDepositPrompt", m)
	if not (pile and smelt) then
		return
	end
	local wantPile = treasureNum("PileGold") > 0 and treasureNum("CarriedGold") == 0
	local wantSmelt = treasureNum("CarriedGold") > 0
	if not (wantPile or wantSmelt) then
		return
	end
	if collectStep(pile, smelt, false) then
		return -- everything was in reach from where we stand: no hop at all
	end
	claimWait(function()
		local mid = collectSpot(pile, smelt)
		if mid then
			stand(mid)
			collectStep(pile, smelt, true)
		else
			stand(spot(pile))
			collectStep(pile, smelt, false)
			stand(spot(smelt))
			collectStep(pile, smelt, true)
		end
	end)
end

local function setCollect(on)
	genCollect += 1
	local mine = genCollect
	collectOn = on
	if not on then
		return
	end
	task.spawn(function()
		while collectOn and genCollect == mine do
			local good, err = pcall(collectPass)
			if not good then
				warn("[vault] collect pass:", err)
			end
			task.wait(COLLECT_EVERY)
		end
	end)
end

-- upgrade ---------------------------------------------------------------------
local upgradeOn, genUpgrade = false, 0
local upOn = { Damage = true, Battery = true, Luck = true, Spots = true, Vault = true, Holders = true, Robots = true }
local backoff = {}

local function board(group, name)
	local T = ReplicatedStorage:FindFirstChild("SharedUpgradeBoardTemplates")
	local m = T and T:FindFirstChild(group)
	m = m and m:FindFirstChild(group)
	m = name and m and m:FindFirstChild(name) or m
	return m and m:FindFirstChild("BoardPart")
end

local function quotePrice(q)
	if type(q) ~= "table" or q.IsMaximum or type(q.Price) ~= "number" then
		return nil
	end
	return q.Price
end

-- every affordable-or-not upgrade you ticked, as { key, label, price, fire }
local function upgradeCandidates()
	local out = {}
	local function add(kind, key, label, price, fire)
		if upOn[kind] and price and (backoff[key] or 0) < os.clock() then
			out[#out + 1] = { key = key, label = label, price = price, fire = fire }
		end
	end
	-- ponytail: arm 1 only (one island in the probe); a second island's boards are unmapped
	local arm = sd("GetRobotUpgradesForArm", 1)
	if type(arm) == "table" then
		for _, k in ipairs({ { "Damage", "PurchaseRobotDamage", "RobotDamage", "DamageLevel" }, { "Battery", "PurchaseRobotBattery", "RobotBattery", "BatteryLevel" } }) do
			local lvl = arm[k[4]]
			if lvl then
				local good, q = pcall(RobotUpgradePolicy.GetGlobalUpgradeQuote, k[1], lvl, 1)
				add(k[1], k[2], "robot " .. k[1]:lower() .. " " .. (lvl + 1), good and quotePrice(q), function()
					return invoke(R("UpgradeBoardAction"), k[2], board("RobotUpgrades", k[3]), lvl)
				end)
			end
		end
	end
	local luck = sd("GetRollLuckLevel")
	if luck then
		local good, q = pcall(RollLuckUpgradePolicy.GetQuote, luck)
		add("Luck", "luck", "roll luck " .. (luck + 1), good and quotePrice(q), function()
			return invoke(R("UpgradeBoardAction"), "PurchaseRollLuck", board("RollUpgrades", "RobotLuck"), luck)
		end)
	end
	local peds = sd("GetRollPedestalCount")
	if peds then
		local good, q = pcall(RollPedestalUpgradePolicy.GetQuote, peds)
		add("Spots", "spots", "roll spot " .. (peds + 1), good and quotePrice(q), function()
			return invoke(R("UpgradeBoardAction"), "PurchaseRollSpots", board("RollUpgrades", "RobotRolls"), peds)
		end)
	end
	local tier = sd("GetVaultTierId")
	for i, t in ipairs(EconomyConfig.VaultTiers) do
		if t.Id == tier and EconomyConfig.VaultTiers[i + 1] then
			local nxt = EconomyConfig.VaultTiers[i + 1]
			add("Vault", "vault", "vault " .. nxt.Id, nxt.PurchasePrice, function()
				return invoke(R("UpgradeBoardAction"), "PurchaseVaultTier", board("UpgradeVault"), tier)
			end)
		end
	end
	local hs = holders()
	local unlocked = 0
	local nextLocked
	for _, h in ipairs(hs) do
		if h.state == "Locked" then
			nextLocked = nextLocked or h
		elseif h.state then
			unlocked += 1
		end
	end
	if nextLocked then
		local good, price = pcall(RobotHolderPricePolicy.GetNextPrice, unlocked)
		add("Holders", "holder", "holder " .. nextLocked.n, good and tonumber(price), function()
			return invoke(R("RobotHolderPurchaseRequest"), nextLocked.id)
		end)
	end
	-- The game has no per-robot maximum (GetIndividualUpgradeQuote always says IsMaximum = false; each
	-- level costs 1.3x the last), so the cap is yours: the "Robot level cap" box.
	for _, r in ipairs(placed()) do
		local good, q = false, nil
		if r.lvl < robotCap then
			good, q = pcall(RobotUpgradePolicy.GetIndividualUpgradeQuote, r.lvl, r.rid)
		end
		add("Robots", "robot " .. r.iid, ("%s lvl %d"):format(r.rid, r.lvl + 1), good and quotePrice(q), function()
			return invoke(R("RobotHolderAction"), "Upgrade", r.holder, r.lvl)
		end)
	end
	table.sort(out, function(a, b)
		return a.price < b.price
	end)
	return out
end

-- A reply of InsufficientCashPrompt makes the GAME's client open a Robux prompt; called from here
-- nothing opens, but the cash gate keeps those calls from happening at all.
local function upgradePass()
	local c = cash()
	local u = upgradeCandidates()[1]
	if not u or u.price > c then
		return false
	end
	local s, code = u.fire()
	if s == true then
		stats.upgrades += 1
		say(("bought %s for %s"):format(u.label, fmt(u.price)), stats.upgrades % 10 ~= 1)
		return true
	end
	backoff[u.key] = os.clock() + UPGRADE_BACKOFF
	warn(("[vault] upgrade refused: %s price %s cash %s -> %s"):format(u.label, fmt(u.price), fmt(c), tostring(code)))
	return false
end

local function setUpgrade(on)
	genUpgrade += 1
	local mine = genUpgrade
	upgradeOn = on
	if not on then
		return
	end
	task.spawn(function()
		while upgradeOn and genUpgrade == mine do
			local good, did = pcall(upgradePass)
			if not good then
				warn("[vault] upgrade pass:", did)
			end
			task.wait(did == true and 0.2 or UPGRADE_EVERY) -- a pass that bought something goes again soon
		end
	end)
end

-- rewards ---------------------------------------------------------------------
local rewardOn, genReward = false, 0

local function wheelPrompt()
	for _, d in ipairs(workspace:GetDescendants()) do
		if d:IsA("ProximityPrompt") and d.Name == "SpinWheelPrompt" then
			return d
		end
	end
	return nil
end

local function wheelReady()
	local w = sd("GetSpinWheelState")
	if type(w) ~= "table" then
		first("wheel mirror unreadable", typeof(w)) -- then the wheel is never hopped to
		return false
	end
	local accrued = math.floor(math.max(0, workspace:GetServerTimeNow() - (w.AccrualUnix or 0)) / 86400) -- SpinWheelPolicy.Interval
	return (w.Free or 0) + accrued >= 1
end

local function rewardPass(alive)
	local s, rep = invoke(R("DailyRewardsAction"), "Get")
	local proj = type(s) == "table" and s.Projection or (type(rep) == "table" and rep.Projection)
	if type(proj) == "table" then
		luckyPending = proj.LuckyRollPending == true
		if proj.Claimable then
			local r = invoke(R("DailyRewardsAction"), "Claim")
			first("daily claim", type(r) == "table" and r.Code or r)
			stats.rewards += 1
		end
	end
	local pt = invoke(R("PlaytimeRewardsAction"), "Get")
	local rewards = type(pt) == "table" and type(pt.Projection) == "table" and pt.Projection.Rewards
	for i, r in pairs(type(rewards) == "table" and rewards or {}) do
		if alive() and type(r) == "table" and r.Status == "Claimable" then
			local c = invoke(R("PlaytimeRewardsAction"), "Claim", i)
			first("playtime claim", i, type(c) == "table" and c.Code or c)
			stats.rewards += 1
		end
	end
	if alive() and wheelReady() then
		local wp = wheelPrompt()
		if wp then
			claimWait(function()
				stand(spot(wp))
				local st = invoke(R("SpinWheelAction"), "State")
				local state = type(st) == "table" and st.State
				if type(state) == "table" and (state.Free or 0) >= 1 then
					local sp = invoke(R("SpinWheelAction"), "Spin", state.Sequence)
					say("wheel: " .. tostring(type(sp) == "table" and sp.Code or sp))
					stats.rewards += 1
				end
			end)
		end
	end
end

local function setRewards(on)
	genReward += 1
	local mine = genReward
	rewardOn = on
	if not on then
		return
	end
	task.spawn(function()
		local function alive()
			return rewardOn and genReward == mine
		end
		local r = invoke(R("OfflineEarningsAction"), "Claim", "Free") -- "FiveTimes" is the paid one
		if type(r) == "table" and r.Claimed then
			log("offline earnings claimed:", tostring(r.CashGranted))
		end
		while alive() do
			local good, err = pcall(rewardPass, alive)
			if not good then
				warn("[vault] reward pass:", err)
			end
			task.wait(REWARD_EVERY)
		end
	end)
end

-- cores -----------------------------------------------------------------------
-- MeteorEventState.<id> carries the meteor (CoreId, PersonalUserId, LaunchServerTime, FlightSeconds,
-- Outcome); Workspace.MeteorClaimAnchors.<id> carries its claim prompt. Server reach: ClaimReachStuds.
local coresOn, genCores = false, 0
local coreBench = setmetatable({}, { __mode = "k" })

local function coreClaimable(anchor)
	local stateRoot = ReplicatedStorage:FindFirstChild(MeteorEventConfig.StateName)
	local st = stateRoot and stateRoot:FindFirstChild(anchor.Name)
	if not st or st:GetAttribute("Outcome") ~= nil then
		return nil
	end
	local who = st:GetAttribute("PersonalUserId")
	if who ~= nil and who ~= player.UserId then
		return nil
	end
	local launch, flight = st:GetAttribute("LaunchServerTime"), st:GetAttribute("FlightSeconds")
	if type(launch) == "number" and workspace:GetServerTimeNow() < launch + (flight or 0) then
		return nil
	end
	return st
end

local function corePass(alive)
	local anchors = workspace:FindFirstChild("MeteorClaimAnchors")
	for _, a in ipairs(anchors and anchors:GetChildren() or {}) do
		if not alive() then
			return
		end
		local st = coreClaimable(a)
		local p = a:FindFirstChildWhichIsA("ProximityPrompt", true)
		if st and p and (coreBench[a] or 0) < os.clock() then
			claimWait(function()
				local pos = a:IsA("BasePart") and a.Position or ppos(p) or st:GetAttribute("Landing")
				if typeof(pos) ~= "Vector3" then
					return
				end
				stand(pos + Vector3.new(0, 3, 0))
				press(p)
				local dl = os.clock() + PRESS_CONFIRM
				while os.clock() < dl and st:GetAttribute("Outcome") == nil do
					task.wait()
				end
				local outcome, by = st:GetAttribute("Outcome"), st:GetAttribute("ClaimedByUserId")
				first("core claim", st:GetAttribute("CoreId"), tostring(outcome), tostring(by), ("dist %.1f reach %s"):format(distTo(p), tostring(MeteorEventConfig.ClaimReachStuds)))
				if outcome == "Claimed" and by == player.UserId then
					stats.cores += 1
					say("claimed a " .. tostring(st:GetAttribute("CoreId")))
				else
					coreBench[a] = os.clock() + CORE_BENCH
				end
			end)
		end
	end
end

local function setCores(on)
	genCores += 1
	local mine = genCores
	coresOn = on
	if not on then
		return
	end
	task.spawn(function()
		local function alive()
			return coresOn and genCores == mine
		end
		while alive() do
			local good, err = pcall(corePass, alive)
			if not good then
				warn("[vault] core pass:", err)
			end
			task.wait(CORE_SCAN)
		end
	end)
end

-- boss ------------------------------------------------------------------------
-- Hourly boss fight (BossVaultConfig: 240s). Every 10s a core of yours lands in
-- Workspace.BossVaultEnergyCores (OwnerUserId = you, lives 15s); BossPickupCorePrompt picks it up
-- (server reach CorePickupStuds = 12) as a Tool flagged BossEnergyCoreTool. BossLoadCorePrompt on one
-- of your robots loads it: a 0.75s hold, server reach LoadPromptServerReach = 400, so no walk back.
-- The game's client picks the target (top-3 damage ground robots, not stunned, nearest attacking:
-- BossVaultClient.lua:380-443); the server's rule is unknown, so we take the strongest that qualifies.
-- 7 cores kill the boss, 5 qualify you for the reward. No remotes: prompts only.
local bossOn, genBoss = false, 0

local function bossCoreTool()
	for _, c in ipairs({ player.Character, player:FindFirstChildOfClass("Backpack") }) do
		for _, t in ipairs(c and c:GetChildren() or {}) do
			if t:IsA("Tool") and t:GetAttribute(BossVaultConfig.EnergyToolAttribute) == true then
				return t
			end
		end
	end
	return nil
end

local function myBossCore()
	local folder = workspace:FindFirstChild("BossVaultEnergyCores")
	local now = workspace:GetServerTimeNow()
	for _, m in ipairs(folder and folder:GetChildren() or {}) do
		local strike = m:GetAttribute("StrikeAt")
		if m:IsA("Model") and m:GetAttribute("OwnerUserId") == player.UserId and (type(strike) ~= "number" or strike + 0.3 <= now) then
			return m
		end
	end
	return nil
end

local function loadTarget()
	local best, bestScore
	for _, p in ipairs(CollectionService:GetTagged(BossVaultConfig.PromptTag)) do
		if p:IsA("ProximityPrompt") and p.Name == BossVaultConfig.LoadPromptName and p:GetAttribute("OwnerUserId") == player.UserId then
			local model = p:FindFirstAncestorOfClass("Model")
			local rid = model and model:GetAttribute("RobotId")
			if model and rid and model:GetAttribute("RobotMovementType") ~= "Aerial" and not CollectionService:HasTag(model, BossVaultConfig.StunTag) then
				local s = dps(rid, model:GetAttribute("RobotDamageLevel") or 1) * (model:GetAttribute("RobotState") == "Attacking" and 1 or 0.5)
				if not bestScore or s > bestScore then
					best, bestScore = p, s
				end
			end
		end
	end
	return best
end

-- The game's client keeps these prompts disabled except the one it wants pressed; Enabled is a
-- client-side property here, so open it before pressing (the server's copy decides).
local function holdPress(p, reach)
	p.Enabled = true
	p.MaxActivationDistance = math.max(p.MaxActivationDistance, reach)
	local good = pcall(function()
		p:InputHoldBegin()
		task.wait(p.HoldDuration + 0.1)
		p:InputHoldEnd()
	end)
	if not good then
		pcall(function()
			p:InputHoldEnd() -- a leaked begin leaves the prompt held
		end)
	end
end

local function bossPass(alive)
	if not bossCoreTool() then
		local core = myBossCore()
		local p = core and core:FindFirstChildWhichIsA("ProximityPrompt", true)
		if not (p and p.Name == BossVaultConfig.PickupPromptName) then
			p = core and core:FindFirstChild(BossVaultConfig.PickupPromptName, true)
		end
		if not (core and p) then
			return
		end
		claimWait(function()
			local part = core:FindFirstChild("Core") or core:FindFirstChildWhichIsA("BasePart", true)
			if not part then
				return
			end
			stand(part.Position + Vector3.new(0, 3, 0))
			p.Enabled = true
			pcall(fireproximityprompt, p)
			local dl = os.clock() + PRESS_CONFIRM
			while os.clock() < dl and not bossCoreTool() do
				task.wait()
			end
			if not bossCoreTool() then -- the real input path, in case fpp does not reach this prompt
				holdPress(p, BossVaultConfig.CorePickupStuds)
				dl = os.clock() + PRESS_CONFIRM
				while os.clock() < dl and not bossCoreTool() do
					task.wait()
				end
			end
			first("boss core pickup", bossCoreTool() ~= nil, ("dist %.1f"):format((root() and (root().Position - part.Position).Magnitude) or -1))
		end, 8)
	end
	local tool = bossCoreTool()
	if not (tool and alive()) then
		return
	end
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if hum and tool.Parent ~= player.Character then
		pcall(hum.EquipTool, hum, tool)
		task.wait(0.1)
	end
	local target = loadTarget()
	if not target then
		say("boss: holding a core, no robot to load it into")
		return
	end
	holdPress(target, BossVaultConfig.LoadPromptServerReach - 10)
	local dl = os.clock() + PRESS_CONFIRM
	while os.clock() < dl and bossCoreTool() do
		task.wait()
	end
	local loaded = bossCoreTool() == nil
	first("boss core load", loaded, target:GetFullName(), ("dist %.1f"):format(distTo(target)))
	if loaded then
		stats.bossCores += 1
		say(("boss: loaded core %d"):format(stats.bossCores))
	elseif fireproximityprompt then
		pcall(fireproximityprompt, target) -- second method before the next pass
	end
end

local function setBoss(on)
	genBoss += 1
	local mine = genBoss
	bossOn = on
	if not on then
		return
	end
	task.spawn(function()
		local function alive()
			return bossOn and genBoss == mine
		end
		while alive() do
			local good, err = pcall(bossPass, alive)
			if not good then
				warn("[vault] boss pass:", err)
			end
			task.wait(0.25)
		end
	end)
end

-- pin: the claim holder's spot, rewritten every frame so nothing drifts or falls ---------
local conns = {}
table.insert(conns, RunService.Heartbeat:Connect(function()
	local r = root()
	if pinCF and r then
		r.CFrame = pinCF
		r.AssemblyLinearVelocity = Vector3.zero
	end
end))
if R("InventoryFullNotification") then
	table.insert(conns, R("InventoryFullNotification").OnClientEvent:Connect(function()
		fullUntil = os.clock() + 30
		say("inventory full: buying paused 30s")
	end))
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Destroy a Vault", statusBar = true })
if not Window then
	if selCon then
		selCon:Disconnect()
	end
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "bot")
local Rolls = Tab:AddLeftGroupbox("Roll & Buy", "dices")
local Robots = Tab:AddLeftGroupbox("Robots & Gold", "bot")
local Up = Tab:AddRightGroupbox("Upgrades", "trending-up")
local Free = Tab:AddRightGroupbox("Rewards & Cores", "gift")

Rolls:AddToggle("Roll", {
	Text = "自动抽取",
	Tooltip = "下一次抽取就绪时立刻按抽取机（约 3 秒，稀有后约 10 秒）。每日奖励有免费幸运抽取时使用。抽取免费",
	Default = false,
	Callback = function(state)
		rollOn = state
		setRollBuy()
	end,
})
Rolls:AddToggle("Buy", {
	Text = "自动购买机器人",
	Tooltip = "每次揭示后购买你想要的报价，最高 DPS 优先。关闭自动抽取时购买机器显示的任何东西",
	Default = false,
	Callback = function(state)
		buyOn = state
		setRollBuy()
	end,
})
for _, r in ipairs(RARITIES) do
	rarityOn[r] = true -- Default does not fire the callback, so arm by hand
end
Rolls:AddDropdown("BuyRarity", {
	Text = "要购买的稀有度",
	Values = RARITIES,
	Default = RARITIES,
	Multi = true,
	Callback = function(picked)
		table.clear(rarityOn)
		for name in pairs(ticked(picked)) do
			rarityOn[name] = true
		end
	end,
})
-- Every robot the machine can roll, weakest first, "Name (Rarity)". From RobotDefinitions, so a new
-- robot in a game update shows up here on its own.
local rarityRank = {}
for i, r in ipairs(RARITIES) do
	rarityRank[r] = i
end
local rollable = RobotDefinitions.GetRollable()
table.sort(rollable, function(a, b)
	local ra, rb = rarityRank[a.Rarity] or 99, rarityRank[b.Rarity] or 99
	if ra ~= rb then
		return ra < rb
	end
	return (a.Damage or 0) < (b.Damage or 0)
end)
local nameValues, idByLabel = {}, {}
for _, d in ipairs(rollable) do
	local label = ("%s (%s)"):format(d.DisplayName or d.Id, d.Rarity or "?")
	if idByLabel[label] then
		label = label .. " " .. d.Id -- two robots sharing a display name
	end
	idByLabel[label] = d.Id
	nameValues[#nameValues + 1] = label
end
Rolls:AddDropdown("BuyNames", {
	Text = "总是购买的机器人",
	Tooltip = "每次出现报价且价格合适时购买，不论稀有度和已放置内容。要只买这些，也在要购买的稀有度里按全部移除",
	Values = nameValues,
	Default = {},
	Multi = true,
	Searchable = true,
	Callback = function(picked)
		table.clear(nameOn)
		for label in pairs(ticked(picked)) do
			if idByLabel[label] then
				nameOn[idByLabel[label]] = true
			end
		end
	end,
})
Rolls:AddToggle("OnlyBetter", {
	Text = "只有强于我最弱的机器人",
	Tooltip = "除非支架为空或它伤害高于最弱已放置机器人，否则跳过报价。关则购买你能支付的每个已勾选稀有度（填满背包）",
	Default = true,
	Callback = function(state)
		onlyBetter = state
	end,
})
Rolls:AddInput("MaxPct", {
	Text = "机器人最高价格（现金百分比）",
	Tooltip = "超过现金此比例的报价会跳过，留钱升级",
	Default = tostring(MAX_PRICE_PCT),
	Numeric = true,
	Finished = true,
	Placeholder = tostring(MAX_PRICE_PCT),
	Callback = function(v)
		local n = tonumber(v)
		maxPct = (n and n > 0) and math.min(n, 100) or MAX_PRICE_PCT
	end,
})

Robots:AddToggle("Equip", {
	Text = "自动装备最佳机器人",
	Tooltip = "用最强背包机器人填满空支架，然后用更强机器人替换最弱已放置机器人",
	Default = false,
	Callback = setEquip,
})
Robots:AddToggle("Collect", {
	Text = "自动收集金币",
	Tooltip = "服务器允许时，从任意位置拾取金堆并熔炼成现金",
	Default = false,
	Callback = setCollect,
})

Up:AddToggle("Upgrade", {
	Text = "自动升级",
	Tooltip = "购买下方已勾选升级中最便宜的。绝不使用 Robux 渠道",
	Default = false,
	Callback = setUpgrade,
})
local UP_LABELS = {
	{ "Damage", "Robot damage" },
	{ "Battery", "Robot battery" },
	{ "Luck", "Roll luck" },
	{ "Spots", "Roll spots" },
	{ "Vault", "Vault tier" },
	{ "Holders", "Robot holders" },
	{ "Robots", "Per-robot damage" },
}
local upValues, upByLabel = {}, {}
for _, u in ipairs(UP_LABELS) do
	upValues[#upValues + 1] = u[2]
	upByLabel[u[2]] = u[1]
end
Up:AddDropdown("UpgradeKinds", {
	Text = "要购买的升级",
	Values = upValues,
	Default = upValues,
	Multi = true,
	Callback = function(picked)
		table.clear(upOn)
		for label in pairs(ticked(picked)) do
			if upByLabel[label] then
				upOn[upByLabel[label]] = true
			end
		end
	end,
})
Up:AddInput("RobotCap", {
	Text = "机器人等级上限",
	Tooltip = "每个机器人的伤害升级停在此等级。游戏没有最大值：每级花费是上级的 1.3x，10 级前每级 +12% 伤害，之后 +8%",
	Default = tostring(ROBOT_LEVEL_CAP),
	Numeric = true,
	Finished = true,
	Placeholder = tostring(ROBOT_LEVEL_CAP),
	Callback = function(v)
		local n = tonumber(v)
		robotCap = (n and n >= 1) and math.floor(n) or ROBOT_LEVEL_CAP
	end,
})

Free:AddToggle("Rewards", {
	Text = "自动领取奖励",
	Tooltip = "每日奖励、时长里程碑、免费转盘（跳到转盘）和免费离线收益",
	Default = false,
	Callback = setRewards,
})
Free:AddToggle("Cores", {
	Text = "自动拾取核心",
	Tooltip = "流星事件期间，跳到并领取每个已落地的核心流星",
	Default = false,
	Callback = setCores,
})
Free:AddToggle("Boss", {
	Text = "自动 Boss 核心",
	Tooltip = "每小时 Boss 战期间，拾取每个为你落下的能量核心并装入你最强的地面机器人（5 个让你有资格领奖，7 个杀死 Boss）",
	Default = false,
	Callback = setBoss,
})

-- Status text is computed on a plain thread (it calls game modules); the Heartbeat only copies it.
local strip = { cash = "-", placed = "-" }
local stripAlive = true
task.spawn(function()
	while stripAlive do
		pcall(function()
			strip.cash = fmt(cash())
			strip.placed = ("%d/%d"):format(#placed(), sd("GetUnlockedRobotHolderCount") or 0)
		end)
		task.wait(0.5)
	end
end)
local note, nextStrip = "idle", 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	if pending.now then
		note, pending.now = pending.now, nil
	end
	local now = os.clock()
	if now < nextStrip then
		return
	end
	nextStrip = now + 0.5
	Window:SetStatus({
		{ "Cash", strip.cash },
		{ "Rolls", stats.rolls },
		{ "Bought", stats.bought },
		{ "Placed", strip.placed },
		{ "Banked", fmt(stats.banked) },
		{ "Upgrades", stats.upgrades },
		{ "Cores", stats.cores },
		{ "Boss", stats.bossCores },
		{ "Now", note },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("DestroyAVault", {})

local VirtualUser = game:GetService("VirtualUser")
table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

-- close ----------------------------------------------------------------------
local function stopAll()
	rollOn, buyOn = false, false
	setRollBuy()
	setEquip(false)
	setCollect(false)
	setUpgrade(false)
	setRewards(false)
	setCores(false)
	setBoss(false)
	stripAlive = false
	pinCF = nil
	if selCon then
		selCon:Disconnect()
		selCon = nil
	end
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().vaultStop = nil
end)

getgenv().vaultStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().vaultStop = nil
end
