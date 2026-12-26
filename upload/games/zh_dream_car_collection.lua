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

--[[ Dream Car Collection -- crates, cars, cash, upgrades, rebirth, cleaning, rewards (76841016201110)

     CRATES  : the game's own server-side Auto Spawn / Auto Open (LuckyBlock.SetAutomation), free, no gamepass.
               The server buys the conveyor crates of the tiers you tick (about one a second), places them
               and opens them when they hatch. Quick Open skips the reveal. Your own settings are put back
               when the panel closes. The real ceiling is your placed-crate limit (15 + Max Items upgrade):
               a Legendary holds a slot for 120s, so tick the tiers whose hatch time suits you.
     CARS    : the game's own Place Best, asked every few seconds: one server call that fills the empty card
               slots, swaps in better backpack cars and sorts the book (~0.4s for a few swaps, nothing in your
               hands, answers "" when there is nothing to do). Group-only: the switch stays off until you have
               joined the game's group. It works from 150 studs of the button; farther, the script hops to it.
     CASH   : ClaimAll from anywhere (position-free, probed at 300 studs), every few seconds.
     UPGRADE : buys the ticked upgrades in priority order with the game's own cost maths. Max Items first.
     REBIRTH : fires Rebirth.Request once the next rebirth is affordable. UNPROVEN: never fired, so what it
               resets is unknown. It prints a before/after line to F9. Off by default.
     CLEAN   : cleans every placed car whose shine ran out (12h, 1.25x cash on that car, +10 gems), one at a
               time, about 40s each. Progress is only sent for the current stage; the server paces it.
     REWARDS : index claim-all, finished daily/achievement quests, playtime milestones, the daily reward.
     SELL    : the game's server-side Auto Sell by the rarities you tick. Nothing is ticked to start with.

     Probed and dead (do not re-probe):
       BuyLuckyBlock / OpenRequest   no effect (the automation does both)
       PlaceCar with only a carId    ignored, the car must be held (12 of 12 refused)
       PlaceBest for non-members     "group_only". Members: one call, reason "sorted", "too_far" past ~150-200 studs
       hand placing and sorting      removed: PlaceCar needs the car held (MoveCarRequest + EquipTool), ~0.5s a move
       pickups in a 0.05s burst      18 of 27 dropped: PickupCar goes one at a time (~0.15s each)
       Instant clean                 Progress 100 at once is capped to ~5%/s by the server
       Cleaning mode "Auto"          never started a session
     Not wired (Robux): OpenNow / OpenAllNow / RecoverCrate, car packs, Rebirth skip, Upgrades.RobuxRequest,
       gem-shop Robux, offline double, Instant Hatch / Fast Hatch / Auto Skip passes. Never press a crate
       before its ReadyAt: the prompt turns into an OPEN NOW (Robux) offer.
     Not wired (not asked): free spin, gem shop, codes, trading, car shows.

     RightControl opens / closes the panel. Stop: getgenv().dreamCarsStop() ]]

-- config ---------------------------------------------------------------------
local CLAIM_EVERY = 3 -- seconds between ClaimAll. The cards hold ~300k/s on a mid account; raise it to claim less
local PLACE_EVERY = 3 -- seconds between Place Best requests; an idle one answers in ~0.05s, raise it to ask less
local PLACEBEST_REPLY = 2 -- Place Best answers inside this (probed 0.04-0.4s)
local PLACEBEST_SNAP = 0.4 -- after hopping to the Place Best button, wait this long for the server to see you
local UPGRADE_EVERY = 3
local UPGRADE_BACKOFF = 30 -- an upgrade the server did not take is not retried for this long
local BUY_REPLY = 2 -- an upgrade purchase answers inside this
local REBIRTH_EVERY = 5
local REBIRTH_REPLY = 6 -- how long to wait for the server to take a rebirth
local REBIRTH_BACKOFF = 60 -- after a rebirth the server did not take
local REWARDS_EVERY = 20
local SYNC_EVERY = 30 -- quest list refresh
local INDEX_EVERY = 90 -- index claim-all even when the car count did not change
local CLEAN_EVERY = 15 -- how often to look for a car whose shine ran out
local CLEAN_GAP = 0.25 -- between Progress sends (the game's own client throttles at 0.22)
local CLEAN_START = 5 -- a session must report Started inside this
local CLEAN_MAX = 120 -- a session still running after this is stopped (probed 39s)
local CLEAN_RETRY = 120 -- a car whose session failed is skipped for this long
local AUTO_ACK = 2 -- an automation setting is answered inside this
local STRIP_EVERY = 0.5
local UPGRADE_ORDER = { "MaxItems", "RollLuck", "MutationLuck", "FoamSpray", "PowerWash", "OfflineEarning", "PlayerSpeed" }
local UPGRADE_DEFAULT = { MaxItems = true, RollLuck = true, MutationLuck = true, FoamSpray = true, PowerWash = true }
local TIER_DEFAULT = { Rare = true, Epic = true, Legendary = true }

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local VirtualUser = game:GetService("VirtualUser")
local player = Players.LocalPlayer

if getgenv and getgenv().dreamCarsStop then
	getgenv().dreamCarsStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[dreamcars]", ...)
end

-- The panel strip is drained from a Heartbeat (our own identity); a loop thread that writes to
-- the window directly throws "lacking capability Plugin" after its first task.wait.
local note, lastSaid = "idle", nil
local function say(msg)
	note = msg
	if msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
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

-- game -----------------------------------------------------------------------
local Networking = require(ReplicatedStorage.Networking)
local PlayerDataShared = require(ReplicatedStorage.Shared.Managers.PlayerDataShared)
local CashMath = require(ReplicatedStorage.Shared.Utility.CashMath)
local UpgradeUtil = require(ReplicatedStorage.Shared.Utility.UpgradeUtil)
local BoostCalculator = require(ReplicatedStorage.Shared.Utility.BoostCalculator)
local CarShineUtil = require(ReplicatedStorage.Shared.Utility.CarShineUtil)
local Upgrades = require(ReplicatedStorage.GAMEPLAY.Economy.Upgrades)
local Rebirths = require(ReplicatedStorage.GAMEPLAY.Economy.Rebirths)
local LuckyBlocks = require(ReplicatedStorage.GAMEPLAY.Economy.LuckyBlocks)
local PlaytimeCfg = require(ReplicatedStorage.GAMEPLAY.Economy.PlaytimeRewardsConfig)
local CarsCfg = require(ReplicatedStorage.GAMEPLAY.Cars)
local RarityOrder = require(ReplicatedStorage.GAMEPLAY.Rarity).Order

local okData, data = PlayerDataShared.PlayerDataContainers:WaitForObject(player):await()
assert(okData and data, "player data container not found (is the game loaded?)")
local Action = ReplicatedStorage:WaitForChild("BaseInventoryRemotes"):WaitForChild("Action")

local function get(key)
	return data:GetValue(key)
end

local function myPlot()
	local bases = workspace:FindFirstChild("rbx-build") and workspace["rbx-build"]:FindFirstChild("Bases")
	for _, m in ipairs(bases and bases:GetChildren() or {}) do
		if m:GetAttribute("OwnerUserId") == player.UserId then
			return m
		end
	end
	return nil
end

local function plotId()
	local m = myPlot()
	return m and m:GetAttribute("PlotId")
end

local function cashNumber()
	local ok, n = pcall(CashMath.ToNumber, get("Cash"))
	return ok and n or 0
end

local stats = { opened = 0, cleaned = 0, upgrades = 0, claimed = 0, rebirths = 0 }
local unsubs = {} -- listen() hands back an unsubscribe function

-- state read by the loops -----------------------------------------------------
local tierOn, rarityOn, upOn = {}, {}, {}
for t in pairs(TIER_DEFAULT) do
	tierOn[t] = true -- Default does not fire the callback, so arm by hand
end
for id in pairs(UPGRADE_DEFAULT) do
	upOn[id] = true
end
local reserveRebirth = true
local flags = { buy = false, open = false, sell = false, rebirth = false }

-- crate automation (server-side) ----------------------------------------------
-- SetAutomation{key, tier, enabled, sequence}; the server answers each with accepted. A value that
-- already holds is answered accepted=false, which is fine. The setting is saved server-side and
-- outlives this script, so everything we touch is put back by stopAll.
local seq = math.max(getgenv().dreamCarsSeq or 0, os.time())
local acks, queue, draining = {}, {}, false
table.insert(unsubs, Networking.LuckyBlock.AutomationSettingsResult.listen(function(v)
	acks[v.sequence] = v
end))

local function autoSet(key, tier, enabled)
	table.insert(queue, { key, tier or "", enabled })
	if draining then
		return
	end
	draining = true
	task.spawn(function()
		while #queue > 0 do
			local q = table.remove(queue, 1)
			seq += 1
			getgenv().dreamCarsSeq = seq
			local mine = seq
			Networking.LuckyBlock.SetAutomation.send({ key = q[1], tier = q[2], enabled = q[3], sequence = mine })
			local dl = os.clock() + AUTO_ACK
			while not acks[mine] and os.clock() < dl do
				task.wait(0.05)
			end
			acks[mine] = nil
		end
		draining = false
	end)
end

local function serverValue(key, tier)
	local cfg = get("CrateAutomation") or {}
	if key == "BuyTier" then
		return (cfg.BuyTiers or {})[tier] == true
	elseif key == "SellRarity" then
		return (cfg.SellRarities or {})[tier] == true
	elseif key == "AutoPlace" or key == "ClaimAllToBuy" or key == "AutoSellIncludePacks" then
		return cfg[key] ~= false
	end
	return cfg[key] == true
end

local touched = {} -- "key:tier" -> the value the server had before we touched it
local function setAuto(key, tier, enabled)
	local id = key .. ":" .. (tier or "")
	if touched[id] == nil then
		touched[id] = { key, tier, serverValue(key, tier) }
	end
	autoSet(key, tier, enabled)
end

local function restoreAuto()
	for _, t in pairs(touched) do
		autoSet(t[1], t[2], t[3])
	end
	table.clear(touched)
end

local function syncTiers()
	for _, t in ipairs(LuckyBlocks.Order) do
		local want = tierOn[t] == true
		if serverValue("BuyTier", t) ~= want then
			setAuto("BuyTier", t, want)
		end
	end
end

local function syncRarities()
	for _, r in ipairs(RarityOrder) do
		local want = rarityOn[r] == true
		if serverValue("SellRarity", r) ~= want then
			setAuto("SellRarity", r, want)
		end
	end
end

local function setBuy(on)
	flags.buy = on
	if on then
		setAuto("AutoPlace", nil, true)
		setAuto("ClaimAllToBuy", nil, true) -- lets the server spend the cards' cash on crates
		syncTiers()
		setAuto("AutoSpawn", nil, true)
		say(next(tierOn) and "buying crates" or "tick a crate tier to buy")
	else
		setAuto("AutoSpawn", nil, false)
	end
end

local function setOpen(on)
	flags.open = on
	setAuto("AutoOpen", nil, on)
	setAuto("QuickOpen", nil, on)
	setAuto("MuteQuickRoll", nil, on)
end

local function setSell(on)
	flags.sell = on
	if on then
		syncRarities()
	end
	setAuto("AutoSell", nil, on)
end

local openSeen = {}
table.insert(unsubs, Networking.LuckyBlock.OpenResult.listen(function(v)
	if v.carId and not openSeen[v.carId] then -- the server repeats a result while it is presented
		openSeen[v.carId] = true
		stats.opened += 1
	end
end))

-- cash ------------------------------------------------------------------------
local genClaim, claimOn = 0, false
local function claimLoop(mine)
	while claimOn and genClaim == mine do
		local id = plotId()
		if id then
			pcall(function()
				Action:FireServer("ClaimAll", id)
			end)
			stats.claimed += 1
		end
		task.wait(CLAIM_EVERY)
	end
end

local function setClaim(on)
	genClaim += 1
	claimOn = on
	if on then
		task.spawn(claimLoop, genClaim)
	end
end

-- one claim on the character: a cleaning session and the Place Best hop take turns
local busy = false
local function claim(fn, alive)
	while busy do
		if not alive() then
			return false
		end
		task.wait(0.1)
	end
	busy = true -- nothing yields between the check and the set
	local ok, err = pcall(fn)
	busy = false
	if not ok then
		warn("[dreamcars] claimed step failed:", err)
	end
	return true
end

-- cars ------------------------------------------------------------------------
local function slotCount()
	return Rebirths.GetCollectionCardSlotCount(tonumber(get("Rebirths")) or 0)
end

-- a slot the server emptied keeps its key with "" as the value
local function slotOf(n)
	local v = (get("CarSlots") or {})["CollectionCard" .. n]
	if v ~= nil and v ~= "" then
		return v
	end
	return nil
end

local function carScore(car)
	return BoostCalculator.GetPermanentCarCashPerSecond(CarsCfg[car.Template], car, data)
end

local function survey()
	local cars = get("Cars") or {}
	local placedAt, free = {}, {}
	for n = 1, slotCount() do
		local id = slotOf(n)
		if id then
			placedAt[id] = n
		else
			table.insert(free, n)
		end
	end
	local back, placed = {}, {}
	for id, car in pairs(cars) do
		if type(car) == "table" and CarsCfg[car.Template] then
			local e = { id = id, tpl = car.Template, mut = car.Mutation or "", s = carScore(car), slot = placedAt[id] }
			table.insert(e.slot and placed or back, e)
		end
	end
	table.sort(back, function(a, b)
		return a.s > b.s
	end)
	table.sort(placed, function(a, b)
		return a.s < b.s
	end)
	return free, back, placed
end

-- The game's own Place Best: one server call that places and sorts the whole book (probed 0.4s for 3
-- swaps, reason "sorted"; "" = nothing to do). Group-only: a non-member gets "group_only".
local placeBestResult
table.insert(unsubs, Networking.Backpack.PlaceBestResult.listen(function(v)
	placeBestResult = v
end))

local function askPlaceBest()
	placeBestResult = nil
	Networking.Backpack.PlaceBestRequest.send()
	local dl = os.clock() + PLACEBEST_REPLY
	while not placeBestResult and os.clock() < dl do
		task.wait(0.05)
	end
	return placeBestResult
end

-- ponytail: the hop is UNPROVEN. The server answers "too_far" when you are away from the base's PlaceBest
-- button (probed: fine at 150 studs, too_far at 200); then we hop to the button, ask, and hop back.
local function tryPlaceBest(alive)
	local r = askPlaceBest()
	if r and r.reason == "too_far" then
		claim(function()
			local plot = myPlot()
			local button = plot and plot:FindFirstChild("scripted") and plot.scripted:FindFirstChild("PlaceBest")
			local part = button and button:FindFirstChild("Primary")
			local char = player.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if part and hrp then
				local home = hrp.CFrame
				hrp.CFrame = CFrame.new(part.Position + Vector3.new(0, 3, 0))
				task.wait(PLACEBEST_SNAP)
				r = askPlaceBest()
				hrp.CFrame = home
				log("Place Best from the button:", r)
			end
		end, alive)
	end
	return r and r.reason or nil
end

local genPlace, placeOn = 0, false
local placeToggle -- the panel switch, set once it exists: a non-member's switch flips itself back off

local function placeLoop(mine)
	local alive = function()
		return placeOn and genPlace == mine
	end
	while alive() do
		local ok, reason = pcall(tryPlaceBest, alive)
		if not ok then
			warn("[dreamcars] place best failed:", reason)
		elseif reason == "group_only" then
			say("Place Best needs the game's group: join it, then switch this on again")
			pcall(function()
				placeToggle:SetValue(false) -- re-enters setPlace(false)
			end)
			return
		end
		task.wait(PLACE_EVERY)
	end
end

local function setPlace(on)
	genPlace += 1
	placeOn = on
	if on then
		task.spawn(placeLoop, genPlace)
	end
end

-- cleaning --------------------------------------------------------------------
local session = { stage = "Foam", ev = nil }
table.insert(unsubs, Networking.Cleaning.SessionState.listen(function(v)
	if v.stage then
		session.stage = v.stage
	end
	session.ev = v.event
end))

local genClean, cleanOn = 0, false
local cleanRetry = {}

local function nextDirty()
	local cars = get("Cars") or {}
	local best
	for n = 1, slotCount() do
		local id = slotOf(n)
		local car = id and cars[id]
		if car and CarsCfg[car.Template] and CarShineUtil.HasWashablePanels(car) and (tonumber(car.ShinyUntil) or 0) <= os.time() and (cleanRetry[id] or 0) <= os.clock() then
			local s = carScore(car)
			if not best or s > best.s then
				best = { id = id, s = s, tpl = car.Template }
			end
		end
	end
	return best
end

local function cleanOne(car, alive)
	session.ev = nil
	Networking.Cleaning.RequestStart.send({ mode = "Manual", carId = car.id })
	local dl = os.clock() + CLEAN_START
	while session.ev ~= "Started" and os.clock() < dl and alive() do
		task.wait(0.1)
	end
	if session.ev ~= "Started" then
		cleanRetry[car.id] = os.clock() + CLEAN_RETRY
		return false
	end
	local t0 = os.clock()
	while alive() and os.clock() - t0 < CLEAN_MAX do
		local ev = session.ev
		if ev ~= "Started" and ev ~= "Progress" and ev ~= "Stage" then
			break
		end
		Networking.Cleaning.Progress.send({ phase = session.stage, progress = 100 })
		task.wait(CLEAN_GAP)
	end
	if session.ev == "Completed" then
		stats.cleaned += 1
		return true
	end
	Networking.Cleaning.RequestStop.send({})
	cleanRetry[car.id] = os.clock() + CLEAN_RETRY
	return false
end

local function cleanLoop(mine)
	local alive = function()
		return cleanOn and genClean == mine
	end
	while alive() do
		local car = nextDirty()
		if car then
			say("cleaning " .. car.tpl)
			claim(function()
				cleanOne(car, alive)
			end, alive)
			say("idle")
			task.wait(1)
		else
			task.wait(CLEAN_EVERY)
		end
	end
end

local function setClean(on)
	genClean += 1
	cleanOn = on
	if on then
		task.spawn(cleanLoop, genClean)
	end
end

-- upgrades --------------------------------------------------------------------
local buyResult
table.insert(unsubs, Networking.Upgrades.BuyResult.listen(function(v)
	buyResult = v
end))

local genUp, upgradeOn = 0, false
local upBackoff = {}
local function upgradePass(mine)
	local rb = tonumber(get("Rebirths")) or 0
	if flags.rebirth and reserveRebirth then
		local nl = Rebirths.GetNextLevel(rb)
		if nl and not CashMath.CanAfford(get("Cash"), nl.Cost) then
			say("saving for rebirth")
			return
		end
	end
	for _, id in ipairs(UPGRADE_ORDER) do
		if not (upgradeOn and genUp == mine) then
			return
		end
		local ty = Upgrades.Types[id]
		if upOn[id] and ty and not ty.Disabled and (upBackoff[id] or 0) <= os.clock() then
			local lvl = UpgradeUtil.GetLevel(get("Upgrades"), id)
			if UpgradeUtil.MeetsRebirthGate(id, rb) and not UpgradeUtil.IsMaxed(id, lvl, rb) and UpgradeUtil.GetAffordableLevels(id, lvl, get("Cash"), rb) >= 1 then
				buyResult = nil
				Networking.Upgrades.BuyRequest.send({ id = id, buyAll = true })
				local dl = os.clock() + BUY_REPLY
				while not (buyResult and buyResult.id == id) and os.clock() < dl do
					task.wait(0.05)
				end
				if buyResult and buyResult.id == id and buyResult.reason == "" and (buyResult.levelsBought or 0) > 0 then
					stats.upgrades += buyResult.levelsBought
					say(("%s -> %d"):format(id, buyResult.newLevel))
				else
					upBackoff[id] = os.clock() + UPGRADE_BACKOFF
				end
			end
		end
	end
end

local function upgradeLoop(mine)
	while upgradeOn and genUp == mine do
		local ok, err = pcall(upgradePass, mine)
		if not ok then
			warn("[dreamcars] upgrade pass failed:", err)
		end
		task.wait(UPGRADE_EVERY)
	end
end

local function setUpgrade(on)
	genUp += 1
	upgradeOn = on
	if on then
		task.spawn(upgradeLoop, genUp)
	end
end

-- rebirth ---------------------------------------------------------------------
-- ponytail: UNPROVEN. Rebirth.Request{version=1} was never fired; what it resets is unknown.
local rebirthResult
table.insert(unsubs, Networking.Rebirth.Result.listen(function(v)
	rebirthResult = v
end))

local genRb, rebirthOn = 0, false
local function rebirthPass()
	local rb = tonumber(get("Rebirths")) or 0
	local nl = Rebirths.GetNextLevel(rb)
	if not (nl and CashMath.CanAfford(get("Cash"), nl.Cost)) then
		return 0
	end
	local cars = 0
	for _ in pairs(get("Cars") or {}) do
		cars += 1
	end
	log("REBIRTH firing at", rb, "cash", get("Cash"), "cars", cars, "upgrades", get("Upgrades"))
	rebirthResult = nil
	Networking.Rebirth.Request.send({ version = 1 })
	local dl = os.clock() + REBIRTH_REPLY
	while not rebirthResult and os.clock() < dl do
		task.wait(0.1)
	end
	task.wait(1)
	local after = 0
	for _ in pairs(get("Cars") or {}) do
		after += 1
	end
	log("REBIRTH reply", rebirthResult, "rebirths now", get("Rebirths"), "cash", get("Cash"), "cars", after, "upgrades", get("Upgrades"))
	if (tonumber(get("Rebirths")) or 0) > rb then
		stats.rebirths += 1
		return 5
	end
	return REBIRTH_BACKOFF
end

local function rebirthLoop(mine)
	while rebirthOn and genRb == mine do
		local ok, extra = pcall(rebirthPass)
		if not ok then
			warn("[dreamcars] rebirth pass failed:", extra)
			extra = REBIRTH_BACKOFF
		end
		task.wait(REBIRTH_EVERY + (extra or 0))
	end
end

local function setRebirth(on)
	genRb += 1
	rebirthOn = on
	flags.rebirth = on
	if on then
		task.spawn(rebirthLoop, genRb)
	end
end

-- rewards ---------------------------------------------------------------------
local questSync
table.insert(unsubs, Networking.Quests.Sync.listen(function(v)
	questSync = v
end))

local genRw, rewardsOn = 0, false
local lastSync, lastIndex, lastCars = -SYNC_EVERY, -INDEX_EVERY, -1
local sent = {} -- "kind:key" -> when, so a reward is not re-asked every pass
local function once(key, retryAfter)
	if (sent[key] or -1e9) + retryAfter > os.clock() then
		return false
	end
	sent[key] = os.clock()
	return true
end

local function rewardsPass(mine)
	local alive = function()
		return rewardsOn and genRw == mine
	end
	local now = os.clock()
	-- index: when the car count moved, or on a slow beat
	local n = 0
	for _ in pairs(get("Cars") or {}) do
		n += 1
	end
	if n ~= lastCars or now - lastIndex >= INDEX_EVERY then
		lastCars, lastIndex = n, now
		Networking.Index.ClaimAllRequest.send(nil)
	end
	-- quests
	if now - lastSync >= SYNC_EVERY then
		lastSync = now
		Networking.Quests.RequestSync.send({})
	end
	if type(questSync) == "table" then
		for period, pv in pairs(questSync) do
			if type(pv) == "table" and type(pv.quests) == "table" then
				for _, q in pairs(pv.quests) do
					if alive() and type(q) == "table" and q.id and q.completed and not q.claimed and once("q:" .. period .. q.id, 60) then
						local name = q.period or (period:sub(1, 1):upper() .. period:sub(2))
						Networking.Quests.ClaimRequest.send({ period = name, questId = q.id })
						task.wait(0.6)
					end
				end
			end
		end
	end
	-- playtime milestones: the data does not say which are claimed, so ask once per day and slot
	local pt = get("PlaytimeRewards")
	if type(pt) == "table" and (tonumber(pt.dayKey) or -1) >= 0 then
		for slot, secs in ipairs(PlaytimeCfg.Milestones) do
			if alive() and (tonumber(pt.seconds) or 0) >= secs and once("p:" .. pt.dayKey .. ":" .. slot, 1e9) then
				Networking.PlayerData.ClaimPlaytimeReward.send({ dayKey = pt.dayKey, slot = slot })
				task.wait(0.6)
			end
		end
	end
	-- daily reward
	local dr = get("DailyRewards")
	if type(dr) == "table" and os.time() >= (tonumber(dr.nextClaimAt) or math.huge) and once("d:" .. tostring(dr.nextDay), 60) then
		Networking.PlayerData.ClaimDailyReward.send({ day = dr.nextDay })
	end
end

local function rewardsLoop(mine)
	while rewardsOn and genRw == mine do
		local ok, err = pcall(rewardsPass, mine)
		if not ok then
			warn("[dreamcars] rewards pass failed:", err)
		end
		task.wait(REWARDS_EVERY)
	end
end

local function setRewards(on)
	genRw += 1
	rewardsOn = on
	if on then
		task.spawn(rewardsLoop, genRw)
	end
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Dream Car Collection", statusBar = true })
if not Window then
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "car")
local Crates = Tab:AddLeftGroupbox("Crates", "package")
local Cars = Tab:AddLeftGroupbox("Cars", "car")
local Money = Tab:AddRightGroupbox("Money", "coins")
local Extra = Tab:AddRightGroupbox("Rewards and sell", "gift")

-- every control's callback is wrapped: a throw is reported, not propagated, and the switch has flipped
local function safe(fn)
	return function(...)
		local ok, err = pcall(fn, ...)
		if not ok then
			warn("[dreamcars] callback failed:", err)
		end
	end
end

local tierValues, tierByLabel, tierDefault = {}, {}, {}
for _, t in ipairs(LuckyBlocks.Order) do
	local cfg = LuckyBlocks.Tiers[t]
	local label = ("%s (%s, %ds)"):format(t, fmt(cfg.cashCost), cfg.hatchSeconds)
	table.insert(tierValues, label)
	tierByLabel[label] = t
	if TIER_DEFAULT[t] then
		table.insert(tierDefault, label)
	end
end

Crates:AddToggle("Buy", {
	Text = "自动购买并放置箱子",
	Tooltip = "游戏自己的服务器端自动生成：购买下方等级传送带箱子（约每秒一个）并放置。面板关闭时恢复你自己的设置",
	Default = false,
	Callback = safe(setBuy),
})
Crates:AddDropdown("Tiers", {
	Text = "要购买的箱子等级",
	Tooltip = "括号内为价格和孵化时间。已放置箱子有上限（15 + 最大物品升级），长孵化占槽，所以传说（120 秒）每槽比稀有（10 秒）慢，但汽车更好",
	Values = tierValues,
	Default = tierDefault,
	Multi = true,
	Callback = safe(function(picked)
		table.clear(tierOn)
		for label in pairs(ticked(picked)) do
			local t = tierByLabel[label]
			if t then
				tierOn[t] = true
			end
		end
		if flags.buy then
			syncTiers()
		end
	end),
})
Crates:AddToggle("Open", {
	Text = "自动开箱（快速）",
	Tooltip = "游戏服务器端自动开启配合快速开启：每个箱子孵化时打开并跳过揭示。同时静音快速抽取音效",
	Default = false,
	Callback = safe(setOpen),
})
-- Place Best is group-only: a non-member's switch is greyed out. IsInGroup is the client's cached answer, so
-- the server's own "group_only" reply (placeLoop) is the backstop if it is stale.
local inGroup = false
pcall(function()
	inGroup = player:IsInGroup(require(ReplicatedStorage.Shared.Configuration.Globals).Group)
end)
placeToggle = Cars:AddToggle("Place", {
	Text = "自动放置最佳（组）",
	Tooltip = "每几秒调用游戏自己的放置最佳：用最佳背包汽车填满空卡槽，换入更好的并按收益整理书籍，一次服务器调用。手中不持有任何东西",
	Disabled = not inGroup,
	DisabledTooltip = "Join the game's group (free), then rejoin the server to unlock Place Best",
	Default = false,
	Callback = safe(setPlace),
})
Cars:AddToggle("Clean", {
	Text = "自动洗车",
	Tooltip = "清洁每辆已放置且光泽耗尽的汽车：每辆 12 小时 1.25x 现金和 +10 宝石，每辆约 40 秒。游戏自己的清洁视图运行时占用你的镜头",
	Default = false,
	Callback = safe(setClean),
})
Money:AddToggle("Claim", {
	Text = "自动收钱",
	Tooltip = "每隔几秒从任意位置全部领取",
	Default = false,
	Callback = safe(setClaim),
})
Money:AddToggle("Upgrade", {
	Text = "自动升级",
	Tooltip = "按优先级顺序（最大物品优先）用游戏自己的费用算法购买已勾选升级。绝不触碰 Robux 渠道",
	Default = false,
	Callback = safe(setUpgrade),
})
Money:AddDropdown("UpgradeIds", {
	Text = "要购买的升级",
	Tooltip = "按此优先级。最大物品数提高已放置箱子上限，也就是吞吐上限",
	Values = UPGRADE_ORDER,
	Default = (function()
		local d = {}
		for _, id in ipairs(UPGRADE_ORDER) do
			if UPGRADE_DEFAULT[id] then
				table.insert(d, id)
			end
		end
		return d
	end)(),
	Multi = true,
	Callback = safe(function(picked)
		table.clear(upOn)
		for id in pairs(ticked(picked)) do
			upOn[id] = true
		end
	end),
})
Money:AddToggle("Rebirth", {
	Text = "自动重生（未测试）",
	Tooltip = "下一次能支付时立刻触发重生。未验证：从未触发过，重置内容未知。向 F9 打印前后行。默认关闭",
	Default = false,
	Callback = safe(setRebirth),
})
Money:AddToggle("Reserve", {
	Text = "为重生存钱",
	Tooltip = "自动重生开启时，升级会等到重生可支付（粗略：它暂停升级，而不只是保留价格）",
	Default = true,
	Callback = safe(function(on)
		reserveRebirth = on
	end),
})
Extra:AddToggle("Rewards", {
	Text = "自动领取奖励",
	Tooltip = "图鉴全部领取、已完成每日和成就任务、时长里程碑和每日奖励。仅免费项",
	Default = false,
	Callback = safe(setRewards),
})
Extra:AddToggle("Sell", {
	Text = "自动出售汽车",
	Tooltip = "游戏服务器端自动出售下方稀有度。背包有 300 辆车，所以长跑需要它。开始未勾选：检查你要卖什么",
	Default = false,
	Callback = safe(setSell),
})
Extra:AddDropdown("SellRarity", {
	Text = "要出售的稀有度",
	Tooltip = "未放置的这些稀有度汽车会出售换现金",
	Values = RarityOrder,
	Default = {},
	Multi = true,
	Callback = safe(function(picked)
		table.clear(rarityOn)
		for r in pairs(ticked(picked)) do
			rarityOn[r] = true
		end
		if flags.sell then
			syncRarities()
		end
	end),
})

local function carStatus()
	local free, back = survey()
	return ("%d/%d placed, %d spare"):format(slotCount() - #free, slotCount(), #back)
end

local function crateStatus()
	local placed, carried = 0, 0
	for _ in pairs(get("PlacedLuckyBlocks") or {}) do
		placed += 1
	end
	for _ in pairs(get("LuckyBlocks") or {}) do
		carried += 1
	end
	return ("%d/%d placed, %d held"):format(placed, LuckyBlocks.GetPlacedLimit(get("Upgrades")), carried)
end

local conns = {}
local nextStrip = 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	local now = os.clock()
	if now < nextStrip then
		return
	end
	nextStrip = now + STRIP_EVERY
	pcall(function()
		Window:SetStatus({
			{ "Cash", fmt(cashNumber()) },
			{ "Gems", tostring(get("Gems") or 0) },
			{ "Rebirths", tostring(get("Rebirths") or 0) },
			{ "Cars", carStatus() },
			{ "Crates", crateStatus() },
			{ "Opened", stats.opened },
			{ "Cleaned", stats.cleaned },
			{ "Upgrades", stats.upgrades },
			{ "Now", note },
		})
	end)
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("DreamCarCollection", {})

table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

-- close ----------------------------------------------------------------------
local function stopAll()
	setClaim(false)
	setPlace(false)
	setClean(false)
	setUpgrade(false)
	setRebirth(false)
	setRewards(false)
	flags.buy, flags.open, flags.sell = false, false, false
	restoreAuto() -- server-side settings outlive the script: hand back what they were
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
	-- the setting writes above drain on their own thread, and need the ack listener until they are done
	task.spawn(function()
		local dl = os.clock() + 15
		while (draining or #queue > 0) and os.clock() < dl do
			task.wait(0.1)
		end
		for _, un in ipairs(unsubs) do
			pcall(un)
		end
		table.clear(unsubs)
	end)
end

Library:OnUnload(function()
	stopAll()
	getgenv().dreamCarsStop = nil
end)

getgenv().dreamCarsStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().dreamCarsStop = nil
end
