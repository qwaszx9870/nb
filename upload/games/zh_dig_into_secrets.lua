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

--[[ Dig Into Secrets -- 119409763193569

     ZONE   : one stage out of workspace.GeneratedStages, or ALL STAGES, which works
              the whole mine richest first -- the stage holding the most valuable
              spawn, then the next, and so on down. Deeper is usually richer but not
              reliably (a dump run had Stage 91 at $2.5T and Stage 92 at $1.8T), which
              is why the route sorts by value and not by depth.

              With three backpack slots the aim is to fill them from the best stage on
              the map rather than the nearest, so every lap restarts at the top of that
              route: only when the richest stage is picked clean does it drop to the
              next one down.
     LIST   : the mine STREAMS. A stage you haven't been near isn't replicated to you
              at all, so the list starts as whatever is around you -- twenty-odd
              stages, not the whole mine -- and there is no trick that loads the rest.
              RequestStreamingAround is a HINT the server may ignore, and past some
              distance it does; flying down the shaft to read every stage works but
              costs a minute up front, every session. Both were tried and dropped.

              So the list is EARNED instead. Standing in a stage streams its neighbours
              in for free, and the farm is standing in stages all day: every time it
              arrives somewhere it records what's now resident. Take the richest known
              stage, work it, notice what turned up while you were there, re-sort. The
              route walks itself deeper, the list grows as you mine, and nothing is
              paid for up front. A stage that later streams back out is still on the
              list -- its pivot is remembered, and teleporting there brings it back.
     COLLECT: the Ores folder is not only ores. Every spawn in it carries a SpawnType
              attribute -- Ore, Egg, LuckyBox, MysteryEntrance -- and tick-boxes decide
              which ones the sweep takes. Eggs and lucky boxes are the "rare loot
              timers" board out on the surface: they're on a countdown, one at a time,
              and everyone on the server is racing you, so they're taken FIRST and
              ores are worked afterwards by value.
     FARM   : sweep the stage BEST FIRST -- teleport onto a spawn, hold its Collect
              prompt until the server takes it, move to the next. Highest value goes
              in the backpack first, which matters because the backpack holds three.
     FULL   : the backpack is three slots by default (MineConfig.DefaultBackpackCapacity)
              and MineBackpackCapacity once you've upgraded it. When it fills, the
              script fires Mine_Return -- the game's own Surface button -- rather than
              walking, then sweeps again once the ores are gone. Eggs are exempt: they
              pay out a pet, not an ore, so a full backpack doesn't block one.
     SELL   : optional, and the loop needs it: back at the surface with a full
              backpack there is nothing left to collect.

              Two inventories, and this is the one thing to get right. The backpack is
              MineInventory (3 slots, what you carry underground). Surfacing empties it
              into VoidChestInventory, the surface chest, and Mine_Sell sells THAT --
              SellPop's own list is built from VoidChestInventory and nothing else. So
              the sell is done when the CHEST stops shrinking, not when the backpack
              reads empty; the backpack is already empty before the first fire.
              Favourited ores are skipped by the server, so the chest need never hit
              zero and "it stopped going down" is the only honest stop condition.

     Everything the client sends goes through ONE remote: ReplicatedStorage.Remotes.
     MessageBus, with the message name as the first argument (Shared/Net/MessageNames
     is the whole list). So there is no remote to find here -- the names are the API.

     Names and value ranking come from the game's own MineConfig.getSpawnDisplayInfo,
     which covers all four spawn types, so anything an update adds is named and priced
     correctly the moment the module updates.

     MysteryEntrance is deliberately NOT collectable here: taking it teleports you into
     a separate timed mine with its own stages, which is a different farm, not a step
     in this one.

     Executor only: the panel is WindUI, fetched with HttpGet, which Studio blocks.
     RightControl rolls it up to a bare Zegion pill, RightAlt hides it outright.
     Stop: getgenv().digSecretsStop() ]]

-- config ---------------------------------------------------------------------
-- The server decides where you are, and it finds out a round trip after you do. Every
-- wait below is that gap. Raise SETTLE first if prompts fire but nothing is collected:
-- the prompt's 10-stud range check runs against where the SERVER thinks you stand.
local SETTLE = 4 -- ping multiples to wait after a teleport
local GRAB_TIMEOUT = 4 -- seconds on one ore before giving up. A prompt someone else won
-- looks exactly like a prompt that isn't loaded, and both cost the same to skip.
local DWELL = 1.5 -- seconds between sweeps of the same stage. Ores live 90-120s and
-- respawn on their own, so an empty stage is a wait, not a reason to leave.
local SELL_RETRY = 0.4 -- seconds between Mine_Sell fires while the inventory drains
local SELL_TIMEOUT = 6 -- give up selling. Not standing on the pad looks like this.
local DEPOSIT_WAIT = 3 -- seconds to let surfacing move the backpack into the chest
-- before reading the chest. Snapshotting mid-deposit makes every test in sell() wrong.
local ARRIVE = 3 -- seconds to wait for a stage to replicate after teleporting into it.
-- Raise it if the route reports stages it can't reach; this place streams, and a stage
-- that has been away for a while takes longer to come back than one nearby.
local RELIST = 4 -- seconds between redraws of the zone list while the farm is running.
-- The list grows as you mine and it's worth seeing, but rebuilding it every time a
-- stage streams in would have the dropdown flickering under your cursor.
local RETURN_SETTLE = 1 -- seconds after Mine_Return before touching anything: the
-- server moves you, so the character is somewhere else for a moment.

-- MineConfig.DefaultBackpackCapacity. Only used when PlayerData hasn't landed yet --
-- underestimating just means an early trip to the surface, which is harmless.
local DEFAULT_CAP = 3

local KEY_TOGGLE = Enum.KeyCode.RightControl

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local player = Players.LocalPlayer
local ping = game:GetService("Stats").Network.ServerStatsItem["Data Ping"]

if getgenv and getgenv().digSecretsStop then
	getgenv().digSecretsStop() -- re-running must not stack a second panel/loop
end

-- Kills the "Gameplay Paused" banner, which this farm otherwise flashes on screen every
-- few seconds: every teleport into a stage that hasn't replicated pauses the client.
--
-- The NOTIFICATION is all it turns off. Player.GameplayPaused still goes true, the
-- character is still frozen while the region loads, and tp() must still wait it out --
-- see the loop there. Hiding the banner and skipping that wait would just move the
-- symptom from "annoying overlay" to "grabs fire while the world is still empty".
--
-- pcall'd: it's a newer GuiService method and an older client errors on the index.
pcall(function()
	game:GetService("GuiService"):SetGameplayPausedNotificationEnabled(false)
end)

-- net ------------------------------------------------------------------------
-- One RemoteEvent for the entire game. ClientNet.send is `MessageBus:FireServer(name,
-- payload)` and nothing else, so this is the whole client protocol reimplemented.
local MessageBus = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("MessageBus")

local function send(name, payload)
	local ok, err = pcall(MessageBus.FireServer, MessageBus, name, payload)
	if not ok then
		warn("[DigSecrets] send " .. name, err)
	end
end

-- The game's own ore table -- name, value and rarity for every id. Requiring beats
-- copying: it's 25+ entries and every update adds a tier on the bottom.
local MineConfig
pcall(function()
	MineConfig = require(ReplicatedStorage.Shared.Config.MineConfig)
end)
if not MineConfig then
	warn("[DigSecrets] no MineConfig -- ranking ores by OreId instead of value")
end

local say = function() end -- replaced by the panel below

local function money(n)
	for _, unit in ipairs({ { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }) do
		if n >= unit[1] then
			return ("$%.1f%s"):format(n / unit[1], unit[2])
		end
	end
	return "$" .. math.floor(n)
end

-- carry ----------------------------------------------------------------------
-- _G.PlayerData is the game's own client-side mirror of your save, kept up to date by
-- PlayerData_ChangeValue. MineInventory is the literal list of carried ores and
-- MineBackpackCapacity the limit, which is what the HUD's own "2/3" reads.
--
-- getrenv, not getgenv: a LocalScript's _G is the GAME's global table, and the
-- executor hands you a different one. Reading the executor's finds nothing at all.
local function playerData()
	local ok, data = pcall(function()
		local env = getrenv and getrenv()._G or _G
		return env.PlayerData
	end)
	return ok and data or nil
end

-- Returns the count AND whether it could actually be read. The second value matters:
-- failing open to 0 reads as "backpack empty", which would override the server's own
-- full verdict and leave the farm surfacing and descending forever. Callers that only
-- want the number can ignore it -- Lua truncates the extra return in every position
-- except the tail of an argument list, and no caller here passes it somewhere that
-- would misread a stray boolean.
local function carrying()
	local ok, n = pcall(function()
		local inv = playerData().MineInventory
		return type(inv) == "table" and #inv or 0
	end)
	return ok and n or 0, ok
end

-- The OTHER inventory. Surfacing moves the backpack into this one, and Mine_Sell is
-- the only thing that empties it -- see the note over sell(). Unbounded, so there is
-- no capacity twin for it.
local function chest()
	local ok, n = pcall(function()
		local inv = playerData().VoidChestInventory
		return type(inv) == "table" and #inv or 0
	end)
	return ok and n or 0
end

local function capacity()
	local ok, n = pcall(function()
		return tonumber(playerData().MineBackpackCapacity) or 0
	end)
	return (ok and n and n > 0) and n or DEFAULT_CAP
end

-- The server's own answer to "did that land", straight off the same message the game's
-- MineController listens to. ok=false with reason "full" is what makes the client pop
-- the buy-a-bigger-backpack dialog, so it IS the full signal -- no capacity arithmetic
-- to get wrong, and it covers the temp backpack bonus we can't see from here.
local full, collected = false, 0
local receipt = MessageBus.OnClientEvent:Connect(function(name, payload)
	if name ~= "Mine_CollectResult" or type(payload) ~= "table" then
		return
	end
	if payload.ok then
		collected = collected + 1
	elseif payload.reason == "full" then
		full = true
	end
end)

-- world ----------------------------------------------------------------------
local function hrp()
	local char = player.Character or player.CharacterAdded:Wait()
	return char:WaitForChild("HumanoidRootPart", 10)
end

-- Teleport is instant client-side; the server needs a round trip or two before it
-- agrees, and streaming leaves you paused with nothing loaded around you. A stage you
-- have just dropped into is the worst case for both.
local function tp(cf)
	local root = hrp()
	if not root then
		return false
	end
	root.CFrame = typeof(cf) == "Vector3" and CFrame.new(cf) or cf
	task.wait((ping:GetValue() * SETTLE) / 1000)
	while player.GameplayPaused do
		task.wait(0.1)
	end
	return true
end

-- Attributes sit on the ore Model, and on its handle part as well. Read the model,
-- fall back to a descendant, so a shape change on either side still resolves.
local function attr(inst, key)
	local v = inst:GetAttribute(key)
	if v ~= nil then
		return v
	end
	for _, d in ipairs(inst:GetDescendants()) do
		v = d:GetAttribute(key)
		if v ~= nil then
			return v
		end
	end
	return nil
end

-- One call names and prices every spawn type -- ore, egg, lucky box, mystery entrance.
-- Eggs and boxes come back with no value, which is honest: what they're worth is
-- whatever they roll. Falls back to the raw id so a missing module still reads sanely.
local function spawnInfo(spawnType, id)
	local info = MineConfig
		and MineConfig.getSpawnDisplayInfo
		and MineConfig.getSpawnDisplayInfo(spawnType, id)
	return info or { name = tostring(id), rarity = 1, value = nil }
end

-- Stage_23 is depth 23 -- the number in the name is the StageDepth attribute its ores
-- carry. Sorted numerically because a string sort puts Stage_10 in front of Stage_2.
local function stages()
	local fold = workspace:FindFirstChild("GeneratedStages")
	if not fold then
		return {}
	end
	local out = {}
	for _, stage in ipairs(fold:GetChildren()) do
		local depth = tonumber(stage.Name:match("^Stage_(%d+)$"))
		if depth then
			table.insert(out, { name = stage.Name, depth = depth, model = stage })
		end
	end
	table.sort(out, function(a, b)
		return a.depth < b.depth
	end)
	return out
end

-- known ----------------------------------------------------------------------
-- This place streams: a stage you haven't been near is not replicated to your client
-- at all, which is why the list starts at whatever is around you -- twenty-odd stages,
-- not the whole mine.
--
-- There is no trick that loads the rest. Asking the server for them with
-- RequestStreamingAround is a HINT it may ignore, and past some distance it does.
-- Flying down the shaft to read each one works but costs a minute up front, every
-- session. So neither: the farm just REMEMBERS what it has seen, and mining a stage
-- streams its neighbours in for free. Take the richest known stage, work it, notice
-- the stages that arrived while you were standing there, and the route walks itself
-- deeper on its own -- no scan, and the list is worth more every lap.
--
-- depth -> { name, pos, loot, seen }. `pos` is the remembered pivot, so a stage that
-- has since streamed out can still be travelled to; `loot` is what it held when last
-- read, used only for ordering. The sweep re-reads the real stage on arrival.
local known = {}

-- Assigned by the panel: "the list grew, redraw it". A no-op until then, so the farm
-- never has to know whether a panel exists.
local stagesChanged = function() end

-- The dropdown row that means "the whole mine", not one stage. A sentinel rather than
-- a nil `picked`, so "nothing chosen yet" stays distinguishable from "chose all".
local ALL = "*all*"

-- The Ores folder holds more than ores: Egg_*, LuckyBox_* and the mystery entrance all
-- live in it with their own Collect-shaped prompts, told apart by SpawnType. `wanted`
-- is the live tick set from the panel, so anything an update adds is left alone rather
-- than farmed by accident.
--
-- Order IS the farm, because the backpack holds three. Two levels:
--   1. eggs and lucky boxes first -- they're the surface board's "rare loot timers",
--      one at a time on a countdown, and the whole server is racing you for them.
--      Ores are still there in a minute; the egg is not.
--   2. then ores by value. Within the timed loot, by rarity.
local wanted = { Ore = true, Egg = true, LuckyBox = true }

local function lootIn(stage)
	local fold = stage:FindFirstChild("Ores")
	if not fold then
		return nil
	end
	local out = {}
	for _, model in ipairs(fold:GetChildren()) do
		local kind = attr(model, "SpawnType")
		if kind and wanted[kind] then
			local id = tonumber(attr(model, "OreId")) or 0
			local info = spawnInfo(kind, id)
			table.insert(out, {
				model = model,
				home = fold,
				id = id,
				kind = kind,
				name = info.name,
				value = info.value,
				-- Ores missing from OreDefs score their own id, which sorts right:
				-- ids climb with tier, so it lands above every cheaper ore.
				rank = kind == "Ore" and (info.value or id) or info.rarity,
				timed = kind ~= "Ore",
				-- An egg pays out a pet, so a full backpack is no reason to skip one.
				-- A lucky box rolls an ore and does need a free slot.
				usesBackpack = kind ~= "Egg",
			})
		end
	end
	table.sort(out, function(a, b)
		if a.timed ~= b.timed then
			return a.timed
		end
		return a.rank > b.rank
	end)
	return out, fold
end

-- Everything resident right now, written into `known`. Cheap -- a folder scan and an
-- attribute read per spawn -- so the farm calls it every time it arrives somewhere,
-- which is what makes the route grow as you mine. Returns true when a stage we'd never
-- seen turned up, which is the panel's cue to redraw the list.
local function observe()
	local fresh = false
	for _, stage in ipairs(stages()) do
		-- nil, not empty: the Model replicates a beat before its Ores folder, so a stage
		-- read in that window has no loot yet. Recording it would cache it as empty --
		-- which scores 0, which sorts it last, which means the route never goes back to
		-- it, which means it is never re-read. Skip and catch it on a later lap.
		local loot = lootIn(stage.model)
		if loot then
			if not known[stage.depth] then
				fresh = true
			end
			known[stage.depth] = {
				depth = stage.depth,
				name = stage.name,
				-- Somewhere standable, not the Model pivot: that is the middle of the
				-- room and solid slate until it's been mined. An ore sits on the floor.
				pos = (loot[1] and loot[1].model or stage.model):GetPivot().Position,
				loot = loot,
				seen = true,
			}
		end
	end
	return fresh
end

-- farm -----------------------------------------------------------------------
-- fireproximityprompt returns nothing useful and the ore is destroyed server-side, so
-- the model leaving its folder is the receipt. `full` breaks out too: once the server
-- has refused one ore for space, every other prompt in the stage refuses the same way.
local function grab(entry, alive)
	local prompt = entry.model:FindFirstChildWhichIsA("ProximityPrompt", true)
	if not prompt or not prompt.Enabled then
		return false -- not loaded yet, or already being taken by someone else
	end
	tp(entry.model:GetPivot())

	local deadline = os.clock() + GRAB_TIMEOUT
	repeat
		pcall(fireproximityprompt, prompt)
		task.wait()
	until entry.model.Parent ~= entry.home or full or os.clock() > deadline or not alive()

	return entry.model.Parent ~= entry.home
end

-- Mine_Return is the Surface button in the HUD: the server moves you, which is why
-- there's no coordinate here and why the character is elsewhere for a moment after.
local function surface()
	send("Mine_Return")
	task.wait(RETURN_SETTLE)
end

-- Going the other way. Mine_EnterOreLayer is what the client sends the moment you fall
-- through a stage floor -- it's the only thing that tells the server which layer you're
-- on, and the client decides it, so sending it for a stage we teleported into is the
-- same claim made a different way. Without it the server's phase stays "slate" and the
-- HUD sits a stage behind; whether the collect handler cares, only the server knows.
local function descend(stage)
	local depth = tonumber(stage.Name:match("(%d+)$"))
	if depth then
		send("Mine_EnterOreLayer", { depth = depth, tierId = depth })
	end
	-- Land on an ore, not on the stage pivot: a stage Model's pivot is the middle of
	-- the whole room, which is solid slate until you've mined it. The ore floor is the
	-- one spot in there guaranteed to be standable.
	local loot = lootIn(stage)
	local at = loot and loot[1] and loot[1].model:GetPivot() or stage:GetPivot()
	tp(at)
end

-- The sell counter is a CollectionService tag, not a path, so it's found the same way
-- the game's own SceneTriggerController finds it. Standing on it is what opens SellPop
-- and, as far as we can tell from the client, what the server checks.
--
-- Watch the CHEST, not the backpack. Mine_Sell is SellPop's Sell All button, and
-- SellPop's list is getSellableVoidOreList() -- VoidChestInventory, minus favourites.
-- The backpack is already empty by the time we get here (surfacing deposits it), so
-- the old "wait for MineInventory to hit 0" test passed instantly and sold nothing.
--
-- Favourites are skipped server-side, so the chest can stop above zero and still be
-- fully sold. A pass that moves nothing is the stop condition, not an empty chest.
local function sell()
	local pad = CollectionService:GetTagged("Sell")[1]
	if pad then
		tp(pad:GetPivot())
	else
		warn("[DigSecrets] nothing tagged Sell -- firing Mine_Sell where we stand")
	end

	-- Wait for the deposit before snapshotting. Surfacing moves the backpack into the
	-- chest as a server round trip, and RETURN_SETTLE is a fixed guess at it. Snapshot
	-- too early and `before` is the PRE-deposit count: the chest then grows instead of
	-- shrinking, the drain test never fires, and -- because the failure branch is gated
	-- on before > 0 -- a sell that genuinely didn't take reports success.
	local drop = os.clock() + DEPOSIT_WAIT
	while carrying() > 0 and os.clock() < drop do
		task.wait(0.1)
	end

	local before = chest()
	local deadline = os.clock() + SELL_TIMEOUT
	local last = before
	repeat
		send("Mine_Sell")
		task.wait(SELL_RETRY)
		local now = chest()
		if now == last and now > 0 and now < before then
			break -- drained as far as it goes; the rest is favourited
		end
		last = now
	until last == 0 or os.clock() > deadline

	-- The backpack emptying is what lets the farm collect again, so that's what clears
	-- the full flag -- selling the chest is the separate half. Only when the backpack
	-- could actually be READ, though: carrying() fails open to 0, and treating that as
	-- "empty" would overrule the server's own full verdict and leave the farm surfacing
	-- and descending forever, collecting nothing and never saying why.
	local held, readable = carrying()
	if readable then
		full = held > 0
	end
	if last >= before and before > 0 then
		say(("sell didn't take -- %d still in the chest, is the counter on this surface?"):format(last))
		return false
	end
	return not full
end

-- One generation counter, the way every loop in this repo does it: toggling off and on
-- inside a single DWELL otherwise leaves the sleeping thread alive next to the new one
-- and the character gets yanked between two sweeps at once.
local farmOn, gen, autoSell = false, 0, true
local picked = nil -- stage name; the loop re-resolves it every sweep, see below
local laps = 0

-- The loop can decide to stop itself, and when it does the panel has to agree -- a
-- toggle still reading ON over a dead loop is indistinguishable from a working farm.
-- Replaced by the real one once the toggle exists.
local offSwitch = function() end

-- The richest thing a stage is holding, as a number, for ordering stages against each
-- other. Zero for one we've never seen -- unknown sorts last, which is right: a stage
-- we've never reached is a worse bet than one we've counted ore in.
--
-- The WHOLE list, not loot[1]. loot[1] is whatever lootIn ranked first, and that is
-- deliberately the timed loot -- and every EggDefs and LuckyBoxDefs entry in MineConfig
-- carries value = 0. Reading only the head therefore scored any stage holding an egg or
-- a lucky box at zero, which sorted the richest stage in the mine below a stage of $5
-- coal and meant the route never went there. The panel showed it plainly: "Stage 90 --
-- 8 spawns, best Lucky Box $0" sitting under a stage worth $2.5T.
local function stageValue(entry)
	local best = 0
	for _, item in ipairs(entry and entry.loot or {}) do
		best = math.max(best, item.value or 0)
	end
	return best
end

-- Where the farm goes next, best first. One zone means a list of one. ALL means every
-- stage we've seen so far, ordered by the value of the best thing in it -- which is the
-- point: with three backpack slots you want them filled from the richest stage on the
-- map, not the nearest. Deeper is usually richer but not reliably so (a dump run had
-- Stage 91 at $2.5T and Stage 92 at $1.8T), which is exactly why this sorts by value
-- and not by depth.
--
-- Rebuilt every lap, because every lap knows about more stages than the last. What's
-- remembered is a plan; the sweep re-reads the real stage on arrival, so one that has
-- emptied since we saw it just comes back with nothing.
local function plan()
	local out = {}
	for _, entry in pairs(known) do
		if picked == ALL or entry.name == picked then
			-- Scored once up front, not inside the comparator: stageValue walks the
			-- whole loot list and a sort calls its comparator far more often than it
			-- has elements.
			table.insert(out, { entry = entry, value = stageValue(entry) })
		end
	end
	-- Depth breaks ties, or the route would be a different order every lap: `known` is
	-- iterated with pairs (arbitrary order) and table.sort is not stable, so equal-value
	-- stages -- of which there are plenty, a whole tier shares one ore -- would shuffle.
	-- Deeper wins the tie because deeper trends richer even when this lap can't tell.
	table.sort(out, function(a, b)
		if a.value ~= b.value then
			return a.value > b.value
		end
		return a.entry.depth > b.entry.depth
	end)

	local route = {}
	for _, scored in ipairs(out) do
		table.insert(route, scored.entry)
	end
	return route
end

-- One stage, top to bottom. Returns how many it actually took, which is what tells the
-- caller whether to move on or wait for a respawn.
local function sweep(stage, alive)
	local loot, fold = lootIn(stage)
	if not fold then
		return 0, false -- not replicated yet; the caller decides whether to go stand in it
	end

	local got = 0
	for _, entry in ipairs(loot) do
		if not alive() then
			break
		end
		-- The list was ranked before the first grab and a grab takes seconds. Skipping
		-- one that's already gone is free; not skipping costs the whole GRAB_TIMEOUT
		-- firing at a prompt nobody can win.
		if entry.model.Parent ~= entry.home then
			continue
		end
		-- A full backpack blocks anything that lands IN it. An egg doesn't -- it pays
		-- out a pet -- and eggs are the one thing worth taking on a countdown, so
		-- they're still fair game with three ores on your back.
		if entry.usesBackpack and (full or carrying() >= capacity()) then
			if entry.timed then
				continue -- a lucky box; try the next thing, don't end the sweep
			end
			break -- ores from here down, and there's no room for any of them
		end
		say(("%s  %s  (%d/%d)"):format(
			entry.name,
			entry.value and money(entry.value) or entry.kind,
			carrying(),
			capacity()
		))
		if grab(entry, alive) then
			got = got + 1
		end
	end
	return got, true
end

local function setFarm(on)
	farmOn = on
	gen = gen + 1
	local mine = gen
	if not on then
		say(("idle -- %d taken, %d laps"):format(collected, laps))
		return
	end

	task.spawn(function()
		local function alive()
			return farmOn and gen == mine
		end

		while alive() do
			-- Surface FIRST, before looking at any stage: with a full backpack there
			-- is nothing to collect anywhere, so which stage is richest doesn't matter.
			-- Bound to a local rather than called inline: carrying() returns two values
			-- now, and at the tail of an argument list Lua expands both.
			local held = carrying()
			if full or held >= capacity() then
				say(("full (%d) -- surfacing"):format(held))
				surface()
				if autoSell then
					-- A sell that doesn't take leaves the backpack full, and the next
					-- pass would surface again with nothing changed. Stop instead of
					-- teleporting up and down forever; sell() has already said why.
					if not sell() then
						offSwitch() -- says "idle", so the reason goes after it
						say("stopped -- the backpack is full and the sell didn't take")
						return
					end
				else
					-- Nothing to collect with a full backpack, and no permission to
					-- empty it. Stop rather than teleport back and forth for nothing.
					offSwitch()
					say("full and Auto Sell is off -- stopped at the surface")
					return
				end
				laps = laps + 1
				continue
			end

			-- Read the world before deciding where to go. Standing anywhere in the mine
			-- streams its neighbours in, so this is where the route grows: stages that
			-- arrived while we were working the last one get recorded here and are on
			-- the list by the time it's sorted, a few lines down.
			if observe() then
				stagesChanged()
			end

			local route = plan()
			if #route == 0 then
				say(picked == ALL and "no stages loaded yet" or "pick a zone first")
				task.wait(DWELL)
				continue
			end

			local got = 0
			for _, entry in ipairs(route) do
				if not alive() or full or carrying() >= capacity() then
					break -- full: back to the top of the loop, which surfaces
				end
				-- Re-resolved every lap, never cached: streaming takes stages away
				-- entirely, so a stale Model reference is a sweep that finds nothing
				-- and never says why. `pos` is how we get back to one that's gone --
				-- teleporting there is what makes the server replicate it again.
				local fold = workspace:FindFirstChild("GeneratedStages")
				local stage = fold and fold:FindFirstChild(entry.name)
				if not stage then
					tp(entry.pos)
					stage = fold and (fold:FindFirstChild(entry.name) or fold:WaitForChild(entry.name, ARRIVE))
				end
				if stage then
					descend(stage) -- go there, and tell the server which layer that is
					local took, loaded = sweep(stage, alive)
					got = got + took
					if not loaded then
						task.wait(DWELL) -- arrived before the Ores folder did
					end
				end
			end

			-- Nothing anywhere on the route. Ores respawn on their own timer, so this
			-- is a wait, not a reason to stop.
			if got == 0 and not full then
				say(("nothing up -- %d taken, %d laps"):format(collected, laps))
				task.wait(DWELL)
			end
		end
	end)
end

-- gui ------------------------------------------------------------------------
-- Topbar, icon, bubble, live game name and the shade all live in panel.lua, so a
-- restyle is one file and not sixteen. Fetched here rather than installed by the loader,
-- so this file still pastes and runs on its own.
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()

local Window = panel({
	game = "Dig Into Secrets", -- fallback until the live name lands
	folder = "DigSecrets",
	size = UDim2.fromOffset(440, 400),
	key = KEY_TOGGLE,
})
if not Window then
	return -- panel.lua already said why
end

local Tab = Window:Tab({ Title = "主功能", Icon = "solar:home-2-bold" })
local Farm = Tab:Section({ Title = "刷取", Icon = "solar:box-bold", Box = true, BoxBorder = true, Opened = true })

local byLabel, stageDrop = {}, nil

-- What a stage is holding, off what we remember rather than off the workspace: by the
-- time you open the dropdown most of those stages have been streamed back out, and
-- reading them live would report the whole mine as empty.
local function describe(entry)
	local loot = entry.loot
	if not loot or #loot == 0 then
		return entry.seen and "empty" or "not seen yet"
	end
	-- Richest by value, not loot[1]. loot[1] is the sweep's first TARGET, which is the
	-- timed loot, and eggs and lucky boxes are all priced 0 -- so this row used to read
	-- "best Lucky Box $0" for a stage full of trillion-dollar ore. It's the number the
	-- route sorts on, so the panel should show the same one.
	local best = loot[1]
	for _, item in ipairs(loot) do
		if (item.value or 0) > (best.value or 0) then
			best = item
		end
	end
	return ("%d spawn%s, best %s%s"):format(
		#loot,
		#loot == 1 and "" or "s",
		best.name,
		best.value and best.value > 0 and (" " .. money(best.value)) or ""
	)
end

-- Rebuilding clears what the dropdown shows as selected -- the rows it pointed at are
-- new objects. The FARM doesn't care: `picked` is a stage name, re-resolved every lap,
-- so a refresh mid-run doesn't interrupt anything.
local function refresh()
	byLabel = {}
	observe() -- everything resident, read fresh; the rest is what we remember

	local depths = {}
	for depth in pairs(known) do
		table.insert(depths, depth)
	end
	table.sort(depths)

	-- "All stages" first, because it is the row you want in almost every case,
	-- and a dropdown of ninety stages is a scroll otherwise.
	local values = { {
		Title = "所有关卡",
		Desc = ("%d known, worked richest first"):format(#depths),
	} }
	byLabel["All stages"] = ALL
	for _, depth in ipairs(depths) do
		local entry = known[depth]
		local label = ("Stage %d"):format(entry.depth)
		byLabel[label] = entry.name
		table.insert(values, { Title = label, Desc = describe(entry) })
	end

	if stageDrop then
		stageDrop:Refresh(values)
		-- Refresh rebuilds the rows but does NOT select one -- it re-fires the Callback
		-- with whatever Value the dropdown still held, which is "" until something is
		-- picked. The row it draws is a placeholder, so without this the panel shows a
		-- zone while `picked` is nil and Auto Mine refuses against a panel that looks
		-- ready. Select() is what actually sets the value, and it re-fires the callback.
		if values[1] and not picked then
			stageDrop:Select(values[1].Title)
		end
	end
	say((#values - 1) .. " stages known")
	return values
end

-- The farm redraws the list as it discovers stages, but not on every discovery -- a
-- dropdown that rebuilds under your cursor is unusable. Throttled to RELIST, and only
-- ever fired when observe() actually found something new.
local lastList = 0
stagesChanged = function()
	if os.clock() - lastList < RELIST then
		return
	end
	lastList = os.clock()
	refresh()
end

stageDrop = Farm:Dropdown({
	Title = "区域",
	Desc = "All stages works every stage found so far, richest first. Grows as you mine.",
	Values = {}, -- filled by refresh() below, once the panel exists to hold them
	Value = "",
	-- Two shapes arrive here and neither is the label you'd expect: clicking a row hands
	-- back the whole {Title=, Desc=} entry, and Refresh() re-fires with the dropdown's
	-- stored Value, which is "" before anything is picked. Unknown values are IGNORED
	-- rather than assigned -- the callback runs on its own thread, so a Refresh landing
	-- after a Select would otherwise wipe a good pick a frame later.
	Callback = function(choice)
		local name = byLabel[typeof(choice) == "table" and choice.Title or choice]
		if not name then
			return
		end
		picked = name
		say("zone: " .. picked)
	end,
})

-- The SpawnType filter, as tick-boxes. Titles are the readable half; the SpawnType
-- attribute they map to is the other. MysteryEntrance isn't offered -- see the header.
local KINDS = { { "Ores", "Ore" }, { "Eggs", "Egg" }, { "Lucky Boxes", "LuckyBox" } }

Farm:Dropdown({
	Title = "收集",
	Desc = "Eggs and lucky boxes are taken first -- they're the timed loot on the board",
	Values = (function()
		local names = {}
		for _, k in ipairs(KINDS) do
			table.insert(names, k[1])
		end
		return names
	end)(),
	Value = { "Ores", "Eggs", "Lucky Boxes" },
	Multi = true,
	AllowNone = true,
	Callback = function(values)
		-- Rebuilt rather than patched: the callback hands over the whole selection, and
		-- the sweep reads `wanted` live, so a re-tick lands on the next pass on its own.
		local ticked = {}
		for _, name in ipairs(values) do
			ticked[typeof(name) == "table" and name.Title or name] = true
		end
		wanted = {}
		for _, k in ipairs(KINDS) do
			wanted[k[2]] = ticked[k[1]] or false
		end
	end,
})

-- Declared first so the callback can flip its own switch back: refusing to start while
-- leaving the toggle reading ON is the one failure that looks like a working farm.
local mineToggle
mineToggle = Farm:Toggle({
	Title = "自动挖矿",
	Desc = "Work the route richest first, surface when the backpack fills",
	Value = false,
	Callback = function(v) -- :Set() re-fires this, so both branches have to be re-entrant
		if v and not picked then
			mineToggle:Set(false) -- re-fires this with false, which says "idle"...
			say("pick a zone first") -- ...so the real reason has to go after it
			return
		end
		setFarm(v)
	end,
})

-- :Set(false) re-fires the callback, which lands in setFarm(false) -- one stop path,
-- whether it came from a click, a key or the loop giving up.
offSwitch = function()
	mineToggle:Set(false)
end

Farm:Toggle({
	Title = "自动出售",
	Desc = "At the surface, teleport to the Sell counter and sell everything",
	Value = true,
	Callback = function(v)
		autoSell = v
	end,
})

Farm:Button({ Title = "刷新区域", Callback = refresh })

-- Both buttons below move the character, and so does the farm loop. Two threads writing
-- HumanoidRootPart.CFrame every frame means neither wins: a grab times out against a
-- prompt whose range the server keeps re-checking against a position that won't hold
-- still. A refusal is the whole fix -- a lock would just make the button hang for as
-- long as a sweep takes, which reads as broken.
local function handsOff()
	if farmOn then
		say("turn Auto Mine off first")
		return true
	end
	return false
end

Farm:Button({ Title = "传送到区域", Callback = function()
	task.spawn(function()
		if handsOff() then
			return
		end
		if not picked or picked == ALL then
			say("pick a single zone for this one")
			return
		end
		local fold = workspace:FindFirstChild("GeneratedStages")
		local stage = fold and fold:FindFirstChild(picked)
		if not stage then
			-- Streamed out since we last saw it. Teleporting to where it was is what
			-- makes the server replicate it again -- the same trick the farm uses.
			local entry
			for _, e in pairs(known) do
				if e.name == picked then
					entry = e
				end
			end
			if entry then
				tp(entry.pos)
				stage = fold and fold:WaitForChild(picked, ARRIVE)
			end
		end
		if not stage then
			say(picked .. " wouldn't load")
			return
		end
		descend(stage)
		say("at " .. picked)
	end)
end })

Farm:Button({ Title = "浮出 + 出售", Callback = function()
	task.spawn(function()
		if handsOff() then
			return
		end
		surface()
		say(sell() and "sold" or ("still carrying " .. carrying()))
	end)
end })

local line = Farm:Paragraph({ Title = "状态", Desc = "idle" })
say = function(msg)
	pcall(function()
		line:SetDesc(msg)
	end)
end

refresh()

-- close ----------------------------------------------------------------------
local function stopAll()
	farmOn = false
	gen = gen + 1 -- orphans whatever sweep is mid-flight, same as a toggle off
	receipt:Disconnect()
end

Window:OnDestroy(function()
	stopAll()
	getgenv().digSecretsStop = nil
end)

getgenv().digSecretsStop = function()
	stopAll()
	pcall(function()
		Window:Destroy()
	end)
	getgenv().digSecretsStop = nil
end
