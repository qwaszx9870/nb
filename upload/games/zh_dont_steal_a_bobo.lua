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

--[[ Don't Steal a Bobo -- steal NPCs out of the field, bank them, run the plot (120135584963579)

     FARM     : scores every NPC standing in Workspace.Map.Zones.Field.NPC with the game's
                own SharedUtils.CalculateIncome, TPs to the single best one, holds its
                Pickup prompt, then TPs straight back to your plot -- which is inside the
                Safe zone, and arriving there is what makes the server hand the NPC over.

                One at a time, because the carry is one at a time: the server tracks it as
                a boolean (CarryNPCState), and the NPC model itself gets Carrier=<UserId>
                while you have it. That attribute is the grab confirm -- the model is
                reparented to Workspace.CarriedNPCModels the moment it's yours, so "it left
                the folder" alone would also be true of a despawn or someone else's steal.

     COLLECT  : fires Plot.CollectCash for every occupied slot on your plot. The game's own
                button is a client-side Touched handler that ends in exactly this remote, so
                firing it skips both the walk and the handler's 0.3s per-button debounce.
                Never moves the character, so it runs alongside the farm.

     EQUIP    : Plot.EquipBestNPCs on a timer -- the server's own "put my best on the base"
                button, so the ranking is the game's, not a guess of mine.

     SORT     : ranks what's placed by income and moves each one to the floor it belongs on,
                best on floor 1 and up from there. Floor granularity, not slot: MoveNPCSlot
                takes a target FLOOR and drops into whatever slot is free there, and that is
                the only reordering remote the client has.

     Executor only: the panel is WindUI, fetched with HttpGet, which Studio blocks.
     RightControl rolls it up to a bare Zegion pill, RightAlt hides it outright.
     Stop: getgenv().boboStop() ]]

-- config ---------------------------------------------------------------------
local STAND_OFF = 3.5 -- studs to the SIDE of an NPC to stand, at its own height. Not above
-- it: a vertical offset means you are falling for the whole grab, and re-pinning a falling
-- character every pass is what made the old version bounce on the spot. The prompt reaches
-- 10, so anything under that and clear of the mesh works.
local DRIFT = 5 -- studs of drift before the pin is re-asserted. Rewriting the CFrame every
-- tick fights gravity visibly; only correcting a real slide does not.
local SETTLE = 4 -- ping multiples to wait after a TP. Raise if presses fire and nothing
-- happens: the prompt's range check runs against where the SERVER thinks you are.
local GRAB_TIMEOUT = 4 -- seconds on one NPC, across all press methods, before calling it a
-- refusal. Has to cover a full 0.5s hold per method plus the server's answer.
local HOLD_GRACE = 0.9 -- seconds past HoldDuration that one hold is given to be answered
-- before moving on to the next press method
local ARRIVE = 3 -- seconds to wait for a streamed-out model's PrimaryPart after hopping to it
local EXPIRY_MARGIN = 6 -- skip an NPC with fewer than this many seconds left on ExpiresAt.
-- Field NPCs despawn on a 120s clock; paying a teleport for one that dies on arrival is
-- pure loss, and an expiry looks exactly like a lost race from here.
local DEPOSIT_TIMEOUT = 8 -- seconds at the plot waiting for the server to take the NPC off
-- you. It happens the tick your Zone attribute flips to "Safe".
local BANK_SETTLE = 0.4 -- seconds after a successful deposit before hopping out again
local REFUSE_PARK = 25 -- seconds an NPC is skipped after refusing a full press window
local MISS_STRIKES = 3 -- consecutive "never streamed in" misses before an NPC is parked too.
-- Without this the best-first sort re-picks an unreachable target forever, silently.
local REVERT_STRIKES = 3 -- teleports that snap back before the farm gives up and says so
local IDLE = 1 -- seconds between sweeps when the field came up empty

local COLLECT_EVERY = 6 -- seconds between cash sweeps of your plot
local COLLECT_GAP = 0.05 -- seconds between slots inside one sweep. The client's own handler
-- debounces at 0.3s per button; this is per-slot, so it does not need to match.
local EQUIP_EVERY = 15 -- seconds between EquipBestNPCs. It is a bulk remote with a server
-- cooldown behind it -- firing it faster just gets refused.
local SORT_EVERY = 30 -- seconds between plot sorts
local SORT_PASSES = 6 -- MoveNPCSlot passes per sort. Each move needs a free slot on the
-- target floor, so a sort resolves over several passes as holes open up.
local MOVE_GAP = 0.25 -- seconds between MoveNPCSlot calls

local STUCK_AFTER = 20 -- seconds on one breadcrumb before the watchdog says so
local KEY_TOGGLE = Enum.KeyCode.RightControl

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local VIM = game:GetService("VirtualInputManager")
local player = Players.LocalPlayer
local ping = game:GetService("Stats").Network.ServerStatsItem["Data Ping"]

if getgenv and getgenv().boboStop then
	getgenv().boboStop() -- re-running must not stack a second panel/loop
end

local running = true

-- remotes --------------------------------------------------------------------
-- Plain folders, no Knit, no dispatcher. RequestTeleportHome is deliberately NOT in here:
-- PickupUI reads TeleportHomeCredits and falls back to a Robux dev product, so firing it
-- with no credits opens a purchase prompt. We hop home ourselves; it costs nothing.
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local PlotR = Remotes:WaitForChild("Plot")
local CollectCash = PlotR:WaitForChild("CollectCash")
local EquipBestNPCs = PlotR:WaitForChild("EquipBestNPCs")
local MoveNPCSlot = PlotR:WaitForChild("MoveNPCSlot")
local GetPlot = PlotR:WaitForChild("GetPlot")
local Alert = Remotes:WaitForChild("Alert")

-- The game's own numbers. CalculateIncome is what the base HUD reads, so requiring it
-- beats reimplementing the level curve, the mutation table and the trait bonuses.
-- ponytail: toNumber saturates past 1e308 -- if a maxed plot ever sorts as one flat tie,
-- compare GammaNum values with GammaNum.gt instead of collapsing them to doubles here.
local Shared = ReplicatedStorage:WaitForChild("Shared")
local SharedUtils, GammaHelper
pcall(function()
	SharedUtils = require(Shared.SharedUtils)
end)
pcall(function()
	GammaHelper = require(Shared.GammaNumHelper)
end)

-- The client's mirror of your save. Data.Slots / Data.NPCs is what the plot loops read:
-- an Instance scan of the plot goes blank the moment the farm streams it out, the replica
-- does not. Optional -- the loops that need it say so rather than silently doing nothing.
local Aggregation
pcall(function()
	Aggregation = require(player:WaitForChild("PlayerScripts"):WaitForChild("ClientLoader").Modules.DataAggregation)
end)

local function replica()
	if not Aggregation then
		return nil
	end
	local ok, rep = pcall(Aggregation.GetReplica)
	if ok and rep and rep.Data then
		return rep
	end
	return nil
end

-- status ---------------------------------------------------------------------
-- Loop threads never write to the panel directly: a resumed thread comes back with
-- reduced capability and every write after a task.wait throws. A Heartbeat connection
-- drains this instead -- the engine calls that with our own identity.
local pending, pendingQuiet = nil, false

local function post(msg)
	pending, pendingQuiet = msg, false
end

local function status(msg)
	pending, pendingQuiet = msg, true
end

local mark, markAt = "idle", os.clock()
local function step(where)
	mark, markAt = where, os.clock()
end

-- The server's refusal reasons are worded nowhere else -- "Your base is full!" exists in
-- no client script. Keep the last one with its clock so a grab only trusts one that
-- arrived inside its own window.
local lastAlert, lastAlertAt = nil, 0
local alertConn = Alert.OnClientEvent:Connect(function(...)
	local best
	for _, v in ipairs({ ... }) do
		if type(v) == "string" and v:find(" ") and (not best or #v > #best) then
			best = v
		end
	end
	if best then
		lastAlert, lastAlertAt = best, os.clock()
	end
end)

local function alertSince(t)
	if lastAlert and lastAlertAt >= t then
		return lastAlert
	end
	return nil
end

-- world ----------------------------------------------------------------------
local function hrp()
	local char = player.Character
	if not char then
		return nil
	end
	return char:FindFirstChild("HumanoidRootPart")
end

-- Three answers, not two: "arrived", "the server put me back" and "I have no character".
-- Counting a respawn as a snap-back would retire the fast path over nothing.
local function tp(pos)
	local root = hrp()
	if not root then
		return nil
	end
	local cf = typeof(pos) == "Vector3" and CFrame.new(pos) or pos
	root.CFrame = cf
	task.wait((ping:GetValue() * SETTLE) / 1000)
	while running and player.GameplayPaused do
		task.wait(0.1)
	end
	root = hrp()
	if not root then
		return nil
	end
	return (root.Position - cf.Position).Magnitude < 25
end

-- GetPlot is the server telling you which one is yours, which beats matching OwnerName
-- against a display name. The scan is the fallback for a session where the invoke never
-- answers; both are checked for ownership, so neither can hand back someone else's plot.
local plotCache
local function myPlot()
	if plotCache and plotCache.Parent then
		return plotCache
	end
	plotCache = nil
	local ok, got = pcall(function()
		return GetPlot:InvokeServer()
	end)
	if ok and typeof(got) == "Instance" and got:IsA("Model") then
		plotCache = got
		return plotCache
	end
	local plots = workspace:FindFirstChild("Map")
	plots = plots and plots:FindFirstChild("Plots")
	for _, p in ipairs(plots and plots:GetChildren() or {}) do
		if p:GetAttribute("OwnerName") == player.Name then
			plotCache = p
			return plotCache
		end
	end
	return nil
end

local function homeCFrame()
	local plot = myPlot()
	if not plot then
		return nil
	end
	local base = plot.PrimaryPart or plot:FindFirstChild("Base")
	if base then
		return CFrame.new(base.Position + Vector3.new(0, 6, 0))
	end
	local ok, pivot = pcall(function()
		return plot:GetPivot()
	end)
	return ok and (pivot + Vector3.new(0, 6, 0)) or nil
end

-- How many slots are actually UNLOCKED. 10 + UpgradePlot.Value is what the client's own
-- floor maths uses, so it is the authority; the plot's Slots folder is only the fallback,
-- and it overcounts -- slot 11 is built and standing there on a plot that owns ten.
local function slotCount()
	local up = player:FindFirstChild("UpgradePlot")
	if up then
		return 10 + up.Value
	end
	local plot = myPlot()
	local folder = plot and plot:FindFirstChild("Slots")
	local n = 0
	for _, s in ipairs(folder and folder:GetChildren() or {}) do
		local i = tonumber(s.Name)
		if i and i > n then
			n = i
		end
	end
	return math.max(n, 10)
end

local function fieldFolder()
	local map = workspace:FindFirstChild("Map")
	local zones = map and map:FindFirstChild("Zones")
	local field = zones and zones:FindFirstChild("Field")
	return field and field:FindFirstChild("NPC")
end

-- scoring --------------------------------------------------------------------
local function traitsOf(raw)
	if type(raw) == "table" then
		return raw
	end
	if type(raw) ~= "string" or raw == "" then
		return {}
	end
	local ok, decoded = pcall(HttpService.JSONDecode, HttpService, raw)
	return (ok and type(decoded) == "table") and decoded or {}
end

-- The game's own suffix formatter, so a number in the panel reads the way the same number
-- reads on the base HUD (1.4Qd, not 1400000000000000).
local function money(n)
	if GammaHelper then
		local ok, s = pcall(GammaHelper.toSuffix, n)
		if ok and s then
			return tostring(s)
		end
	end
	return ("%.0f"):format(n)
end

local function income(id, mutation, level, traits, variation, fly, ride)
	if not (SharedUtils and GammaHelper and id) then
		return 0
	end
	local ok, gamma = pcall(SharedUtils.CalculateIncome, id, mutation, level or 1, traits, variation, fly, ride)
	if not ok then
		return 0
	end
	local ok2, n = pcall(GammaHelper.toNumber, gamma)
	return (ok2 and tonumber(n)) or 0
end

-- Field spawns are always level 1, so the level term drops out and this is the whole
-- ranking: base income x (mutation + traits) x variation x fly x ride.
local function scoreField(model)
	return income(
		model:GetAttribute("NPCId"),
		model:GetAttribute("Mutation"),
		1,
		traitsOf(model:GetAttribute("NPCTraits")),
		model:GetAttribute("Variation"),
		model:GetAttribute("Fly") == true,
		model:GetAttribute("Ride") == true
	)
end

local function scoreOwned(entry)
	if type(entry) ~= "table" then
		return 0
	end
	return income(entry.Type, entry.Mutation, entry.Level, entry.Traits, entry.Variation, entry.Fly, entry.Ride)
end

-- farm -----------------------------------------------------------------------
local farm = { on = false, gen = 0, got = 0, missed = 0, reverts = 0, last = "-", walk = false }

-- Weak keys so a despawned model drops out of the park list on its own.
local parked = setmetatable({}, { __mode = "k" })
local misses = setmetatable({}, { __mode = "k" })

local function alive(mine)
	return running and farm.on and farm.gen == mine
end

local function carrier(model)
	return model:GetAttribute("Carrier")
end

-- The model, if we can find it; true when the server says we're carrying but the model
-- has streamed out from under us (still a reason to go home before grabbing again);
-- false when our hands are empty.
local function carrying()
	local folder = workspace:FindFirstChild("CarriedNPCModels")
	for _, m in ipairs(folder and folder:GetChildren() or {}) do
		if carrier(m) == player.UserId then
			return m
		end
	end
	if Aggregation then
		local ok, sess = pcall(Aggregation.GetSessionReplica)
		if ok and sess and sess.Data and sess.Data.CarryNPCState == true then
			return true
		end
	end
	return false
end

-- Candidates, best first. A model that is already being carried is someone else's race,
-- not a refusal; one whose timer is nearly out is a teleport we would pay for nothing.
local function candidates()
	local folder = fieldFolder()
	if not folder then
		return {}
	end
	local now = workspace:GetServerTimeNow()
	local out = {}
	for _, m in ipairs(folder:GetChildren()) do
		if m:IsA("Model") and not m:GetAttribute("BeingCarried") and (parked[m] or 0) < os.clock() then
			local expires = m:GetAttribute("ExpiresAt")
			-- A Model with no parts in it yet reports the origin as its pivot, so that is
			-- the "not replicated" sentinel -- hopping to it would drop us at (0,0,0).
			local ok, pivot = pcall(function()
				return m:GetPivot().Position
			end)
			if ok and pivot.Magnitude > 1 and (not expires or expires - now > EXPIRY_MARGIN) then
				local score = scoreField(m)
				if score > 0 then
					table.insert(out, { model = m, score = score })
				end
			end
		end
	end
	table.sort(out, function(a, b)
		return a.score > b.score
	end)
	return out
end

-- Three ways to press E and they are not equivalent, so try each until one takes.
-- fireproximityprompt triggers server-side and skips the client entirely; InputHoldBegin
-- goes down the real input path so the client's own Triggered fires too; SendKeyEvent is
-- an actual key press. Which one wins is not stable between games, so all three stay.
--
-- This prompt is a HOLD (HoldDuration 0.5), and a hold is not a tap: begin, poll, end --
-- once. Re-pressing on a beat sends HoldEnded every 0.1s, which is exactly what the engine
-- reads as "they let go", so the hold never completes and the grab never lands however
-- long you spin. A leaked begin sticks the prompt held and poisons every later grab, so
-- release() runs on every exit including the failures.
local function holdOnce(prompt, method, model, mine, pin)
	local began = false
	local function release()
		if not began then
			return
		end
		began = false
		if method == 2 then
			pcall(function()
				prompt:InputHoldEnd()
			end)
		elseif method == 3 then
			pcall(function()
				VIM:SendKeyEvent(false, prompt.KeyboardKeyCode, false, game)
			end)
		end
	end

	if method == 1 then
		if not fireproximityprompt then
			return false
		end
		pcall(fireproximityprompt, prompt, math.max(prompt.HoldDuration, 0))
	elseif method == 2 then
		if not pcall(function()
			prompt:InputHoldBegin()
		end) then
			return false
		end
		began = true
	else
		if not pcall(function()
			VIM:SendKeyEvent(true, prompt.KeyboardKeyCode, false, game)
		end) then
			return false
		end
		began = true
	end

	local deadline = os.clock() + math.max(prompt.HoldDuration, 0.05) + HOLD_GRACE
	while os.clock() < deadline do
		if carrier(model) == player.UserId then
			release()
			return true
		end
		if not alive(mine) or model.Parent == nil then
			release()
			return false
		end
		-- Correct a real slide, don't rewrite the CFrame every tick: a character standing
		-- on the ground barely moves, and re-pinning one that IS moving is the bounce.
		local root = hrp()
		if root and (root.Position - pin.Position).Magnitude > DRIFT then
			root.CFrame = pin
		end
		task.wait(0.05)
	end
	release()
	return false
end

local winner = nil -- the press method that last actually took an NPC

-- true = it is ours, false = it refused for the whole window, nil = nothing to press at
-- (not streamed in). Conflating the last two makes a streaming hiccup read as a refusal.
local function grab(model, mine)
	step("grab " .. tostring(model:GetAttribute("NPCId")) .. " / reach")
	local prompt = model:FindFirstChild("Prompts") and model.Prompts:FindFirstChild("Pickup")
	if not prompt then
		prompt = model:WaitForChild("Prompts", ARRIVE)
		prompt = prompt and prompt:FindFirstChild("Pickup")
	end
	if not prompt then
		prompt = model:FindFirstChildWhichIsA("ProximityPrompt", true)
	end
	if not prompt then
		return nil
	end

	-- All three of these gates are enforced by the client, which is us. Out of range there
	-- is no press at all, which reads as a refusal rather than a miss. math.huge is
	-- rejected by the engine and throws, so: big and finite.
	local hadLOS, hadDist = prompt.RequiresLineOfSight, prompt.MaxActivationDistance
	pcall(function()
		prompt.RequiresLineOfSight = false
		prompt.MaxActivationDistance = 500
		prompt.Enabled = true
	end)

	-- Stand beside it at its own height, decided once. Facing it as well, so the E badge
	-- lands where a player's would and nothing about the pose is odd.
	local anchor = prompt:FindFirstAncestorWhichIsA("BasePart")
	local aim = anchor and anchor.Position or model:GetPivot().Position
	local pin = CFrame.new(aim + Vector3.new(STAND_OFF, 0, 0), aim)
	tp(pin)

	step("grab " .. tostring(model:GetAttribute("NPCId")) .. " / press")
	local since = os.clock()
	local deadline = since + GRAB_TIMEOUT
	-- Once one method has actually taken an NPC, use it alone. Cycling all three after that
	-- spends two thirds of every grab window on holds we know don't work here.
	local order = winner and { winner } or { 1, 2, 3 }
	local i = 0
	while alive(mine) and os.clock() < deadline do
		i = i + 1
		local method = order[((i - 1) % #order) + 1]
		if holdOnce(prompt, method, model, mine, pin) then
			winner = method
			pcall(function()
				prompt.RequiresLineOfSight = hadLOS
				prompt.MaxActivationDistance = hadDist
			end)
			return true
		end
		if model.Parent == nil or (model:GetAttribute("BeingCarried") and carrier(model) ~= player.UserId) then
			break -- expired, or someone else got there first
		end
	end

	pcall(function()
		prompt.RequiresLineOfSight = hadLOS
		prompt.MaxActivationDistance = hadDist
	end)
	if carrier(model) == player.UserId then
		return true
	end
	local why = alertSince(since)
	if why then
		post(why) -- the server answered; that alone proves the press reached it
	end
	return false
end

-- Arriving in the Safe zone IS the deposit -- the server flips your Zone attribute and
-- takes the NPC in the same tick. There is no deposit remote to fire.
local function bank(mine)
	local home = homeCFrame()
	if not home then
		post("no plot found -- claim one and the farm can bank")
		return false
	end
	step("bank / travel")
	tp(home)
	step("bank / wait")
	local deadline = os.clock() + DEPOSIT_TIMEOUT
	while alive(mine) and os.clock() < deadline do
		-- Empty hands is the confirm, and it is read the same way whether we still have a
		-- model reference or the thing streamed out on the way home.
		if carrying() == false then
			return true
		end
		local root = hrp()
		if root then
			root.CFrame = home -- hold the spot; a drift out of Safe cancels the handover
		end
		task.wait(0.1)
	end
	return false
end

local function sweep(mine)
	-- Finish a carry we started before doing anything else -- one at a time is the
	-- server's rule, and a held NPC blocks every later grab.
	if carrying() ~= false then
		if bank(mine) then
			farm.got = farm.got + 1
		end
		task.wait(BANK_SETTLE)
		return true
	end

	step("scan")
	local list = candidates()
	if #list == 0 then
		status("field empty -- waiting for spawns")
		return false
	end

	local pick = list[1]
	local model = pick.model
	local name = tostring(model:GetAttribute("NPCId"))
	status(("going for %s (%s) -- %s/s"):format(name, tostring(model:GetAttribute("Mutation")), money(pick.score)))

	-- Aim twice: this first hop can only target the bare model, which on a streamed-out one
	-- is wherever the pivot sits. grab() re-aims off the prompt's own part once it exists.
	local hop = tp(model:GetPivot().Position + Vector3.new(STAND_OFF, 0, 0))
	if hop == false then
		farm.reverts = farm.reverts + 1
		if farm.reverts >= REVERT_STRIKES then
			post("the server keeps putting me back where I started -- teleports are being refused")
			farm.reverts = 0
		end
		return true
	elseif hop == nil then
		task.wait(0.5) -- respawning; not a revert
		return true
	end
	farm.reverts = 0

	-- A far model replicates as a Model and nothing else, so the parts are the grab's job,
	-- not the filter's.
	if not model.PrimaryPart then
		model:WaitForChild("HumanoidRootPart", ARRIVE)
	end

	local got = grab(model, mine)
	if got == true then
		farm.last = name
		if bank(mine) then
			farm.got = farm.got + 1
			post(("banked %s -- %d this run"):format(name, farm.got))
		else
			post(("carried %s but the handover never landed -- am I on my own plot?"):format(name))
		end
		task.wait(BANK_SETTLE)
	elseif got == false then
		parked[model] = os.clock() + REFUSE_PARK
		misses[model] = nil
		farm.missed = farm.missed + 1
	else
		-- Never streamed in. Free the first couple of times, then parked anyway: under a
		-- best-first sort an unreachable target sits at the head of the queue forever.
		local n = (misses[model] or 0) + 1
		misses[model] = n
		if n >= MISS_STRIKES then
			parked[model] = os.clock() + REFUSE_PARK
			post(("%s never streams in -- parking it"):format(name))
		end
	end
	return true
end

local function setFarm(state)
	farm.on = state
	farm.gen = farm.gen + 1
	if not state then
		status("farm off")
		return
	end
	if not (SharedUtils and GammaHelper) then
		post("SharedUtils/GammaNumHelper would not load -- nothing to rank NPCs by")
		return
	end
	local mine = farm.gen
	task.spawn(function()
		post("farm on")
		while alive(mine) do
			local did
			local ok, err = pcall(function()
				did = sweep(mine)
			end)
			if not ok then
				post("sweep error: " .. tostring(err))
			end
			task.wait(did and 0 or IDLE)
		end
		step("idle")
	end)
end

-- plot -----------------------------------------------------------------------
local collector = { on = false, gen = 0 }
local equipper = { on = false, gen = 0 }
local sorter = { on = false, gen = 0 }

-- Built by the panel below; a loop that switches itself off has to push the row with it,
-- and Set(v, false) suppresses the callback so the off branch doesn't re-enter.
local collectToggle, sortToggle

-- Occupied slots come off the replica, not off the plot Models: the farm parks you a few
-- hundred studs away and the plot streams out, which would read as "no slots" everywhere
-- except standing at home.
local function occupiedSlots()
	local rep = replica()
	if not rep or type(rep.Data.Slots) ~= "table" then
		return nil
	end
	local out = {}
	for k, s in pairs(rep.Data.Slots) do
		local i = tonumber(k)
		if i and type(s) == "table" and s.Occupied == true then
			table.insert(out, { slot = i, guid = s.NPCGuid })
		end
	end
	table.sort(out, function(a, b)
		return a.slot < b.slot
	end)
	return out
end

local function collectOnce()
	if not myPlot() then
		return nil
	end
	local slots = occupiedSlots()
	if not slots then
		return nil
	end
	for _, s in ipairs(slots) do
		pcall(function()
			CollectCash:FireServer(s.slot)
		end)
		task.wait(COLLECT_GAP)
	end
	return #slots
end

local function setCollect(state)
	collector.on = state
	collector.gen = collector.gen + 1
	if not state then
		return
	end
	local mine = collector.gen
	task.spawn(function()
		while running and collector.on and collector.gen == mine do
			local n = collectOnce()
			if n == nil then
				post("collect needs your plot and the client's save mirror -- one of them isn't there")
				if collector.gen == mine then
					collector.on = false
					pcall(function()
						collectToggle:Set(false, false)
					end)
				end
				return
			end
			status(("collected %d slots"):format(n))
			task.wait(COLLECT_EVERY)
		end
	end)
end

local function setEquip(state)
	equipper.on = state
	equipper.gen = equipper.gen + 1
	if not state then
		return
	end
	local mine = equipper.gen
	task.spawn(function()
		while running and equipper.on and equipper.gen == mine do
			pcall(function()
				EquipBestNPCs:FireServer()
			end)
			task.wait(EQUIP_EVERY)
		end
	end)
end

-- Rank everything placed, hand each one the floor it belongs on -- best on floor 1, then
-- up. MoveNPCSlot only takes a floor and only lands in a free slot there, so this resolves
-- over several passes as holes open. A completely full plot cannot be reordered at all.
-- ponytail: floor granularity. Exact per-slot order would mean PickupSlotNPC to open a
-- hole and PlaceNPC(guid, slot) to place into it -- add that if within-floor order matters.
local function sortOnce()
	local rep = replica()
	if not rep or type(rep.Data.NPCs) ~= "table" then
		return nil, "no save mirror"
	end
	local slots = occupiedSlots()
	if not slots or #slots == 0 then
		return 0, "nothing placed"
	end

	local ranked = {}
	for _, s in ipairs(slots) do
		local entry = s.guid and rep.Data.NPCs[s.guid]
		table.insert(ranked, { guid = s.guid, score = scoreOwned(entry) })
	end
	table.sort(ranked, function(a, b)
		return a.score > b.score
	end)

	local want = {}
	for rank, e in ipairs(ranked) do
		want[e.guid] = math.ceil(rank / 10)
	end

	local max = slotCount()
	local moves = 0
	for _ = 1, SORT_PASSES do
		local live = occupiedSlots()
		if not live then
			break
		end
		local filled = {}
		for _, s in ipairs(live) do
			local f = math.ceil(s.slot / 10)
			filled[f] = (filled[f] or 0) + 1
		end
		local moved = false
		for _, s in ipairs(live) do
			local target = want[s.guid]
			local here = math.ceil(s.slot / 10)
			if target and target ~= here then
				local capacity = math.min(target * 10, max) - ((target - 1) * 10 + 1) + 1
				if capacity > (filled[target] or 0) then
					pcall(function()
						MoveNPCSlot:FireServer(s.slot, target)
					end)
					filled[target] = (filled[target] or 0) + 1
					filled[here] = (filled[here] or 1) - 1
					moves, moved = moves + 1, true
					task.wait(MOVE_GAP)
				end
			end
		end
		if not moved then
			break
		end
	end
	return moves, moves == 0 and "already in order, or no free slot to move into" or nil
end

local function setSort(state)
	sorter.on = state
	sorter.gen = sorter.gen + 1
	if not state then
		return
	end
	local mine = sorter.gen
	task.spawn(function()
		while running and sorter.on and sorter.gen == mine do
			local moves, why = sortOnce()
			if moves == nil then
				post("sort needs the client's save mirror -- " .. tostring(why))
				if sorter.gen == mine then
					sorter.on = false
					pcall(function()
						sortToggle:Set(false, false)
					end)
				end
				return
			end
			status(moves > 0 and ("sorted -- %d moved"):format(moves) or ("sort: " .. tostring(why)))
			task.wait(SORT_EVERY)
		end
	end)
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()

local Window = panel({
	game = "Don't Steal a Bobo", -- fallback until the live name lands
	folder = "DontStealABobo", -- unchanged: renaming it orphans configs already saved in-game
	size = UDim2.fromOffset(500, 400),
	key = KEY_TOGGLE,
})
if not Window then
	return -- panel.lua already said why
end

local Tab = Window:Tab({ Title = "主功能", Icon = "solar:home-2-bold" })
local line = Tab:Paragraph({ Title = "状态", Desc = "idle" })

local Field = Tab:Section({ Title = "田地", Icon = "solar:leaf-bold", Box = true, BoxBorder = true, Opened = true })

Field:Toggle({
	Title = "自动刷取最佳",
	Desc = "TP to the highest-income NPC in the field, hold its prompt, TP back to your plot. One at a time -- the carry is one at a time.",
	Value = false,
	Callback = setFarm,
})

Field:Button({
	Title = "外面有什么？",
	Desc = "Prints the top of the field to the console without touching anything.",
	Callback = function()
		local list = candidates()
		if #list == 0 then
			post("field is empty")
			return
		end
		for i = 1, math.min(5, #list) do
			print(
				("[bobo] #%d %s (%s, %s) -- %s/s"):format(
					i,
					tostring(list[i].model:GetAttribute("NPCId")),
					tostring(list[i].model:GetAttribute("Mutation")),
					tostring(list[i].model:GetAttribute("Variation")),
					money(list[i].score)
				)
			)
		end
		post(("%d NPCs in the field, best is %s"):format(#list, tostring(list[1].model:GetAttribute("NPCId"))))
	end,
})

local Plot = Tab:Section({ Title = "地块", Icon = "solar:wallet-money-bold", Box = true, BoxBorder = true, Opened = true })

collectToggle = Plot:Toggle({
	Title = "自动收钱",
	Desc = "Fires the collect remote for every occupied slot on your plot. Never moves you, so it runs alongside the farm.",
	Value = false,
	Callback = setCollect,
})

Plot:Toggle({
	Title = "自动装备最佳",
	Desc = "The game's own Equip Best button, on a timer. The server picks; nothing here second-guesses it.",
	Value = false,
	Callback = setEquip,
})

sortToggle = Plot:Toggle({
	Title = "自动整理地块",
	Desc = "Best earners on floor 1, worst on top. Floor-level, not slot-level -- and a completely full plot can't be reordered.",
	Value = false,
	Callback = setSort,
})

Plot:Button({
	Title = "立即收取",
	Callback = function()
		local n = collectOnce()
		post(n and ("collected %d slots"):format(n) or "no plot, or no save mirror to read slots from")
	end,
})

Plot:Button({
	Title = "立即整理",
	Callback = function()
		local moves, why = sortOnce()
		post(moves and (moves > 0 and ("moved %d"):format(moves) or tostring(why)) or ("sort: " .. tostring(why)))
	end,
})

-- Drains whatever the loops last left. pcall'd anyway: if even this cannot write the panel
-- the run carries on with the status going nowhere, rather than taking a loop down with it.
local drain, lastPrinted
drain = RunService.Heartbeat:Connect(function()
	if pending == nil then
		return
	end
	local msg, quiet = pending, pendingQuiet
	pending = nil
	pcall(function()
		line:SetDesc(msg)
	end)
	if not quiet and msg ~= lastPrinted then
		lastPrinted = msg
		print("[bobo]", msg)
	end
end)

-- A farm thread parked in a yield cannot report anything, so the watchdog is its own
-- thread. The halves of a step are named separately: "grab X / reach" and "grab X / press"
-- stop for completely different reasons.
task.spawn(function()
	local told
	while running do
		task.wait(5)
		if farm.on and os.clock() - markAt > STUCK_AFTER and told ~= mark then
			told = mark
			warn(("[bobo] stuck %ds at: %s"):format(math.floor(os.clock() - markAt), mark))
		end
	end
end)

post(myPlot() and ("ready -- plot %s"):format(tostring(myPlot():GetAttribute("PlotIndex"))) or "ready -- no plot claimed yet")

-- close ------------------------------------------------------------------------
local function stopAll()
	running = false
	farm.on = false
	farm.gen = farm.gen + 1
	collector.on = false
	collector.gen = collector.gen + 1
	equipper.on = false
	equipper.gen = equipper.gen + 1
	sorter.on = false
	sorter.gen = sorter.gen + 1
	pcall(function()
		alertConn:Disconnect()
	end)
	pcall(function()
		drain:Disconnect()
	end)
end

Window:OnDestroy(function()
	stopAll()
	getgenv().boboStop = nil
end)

getgenv().boboStop = function()
	stopAll()
	pcall(function()
		Window:Destroy()
	end)
	getgenv().boboStop = nil
end
