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

--[[ Drill for Eggs -- teleport-grab eggs by zone and rarity, place, hatch, train, upgrade drills, rebirth (120656419209274)
     PlaceVersion 482

     WORLD   : twelve pits down one road (ZONE_ORDER: Common .. Elemental), each behind a wall in workspace.Floors with a
               RequiredPower. Wild eggs wander the pit floors in workspace.Live.Friends (attribute SpawnZone, a StealPrompt
               on RootPart, a `timer` that despawns them). Which rarity an egg is comes from the Friends database by NAME
               (Database.Friends[id].Rarity, AnimalEgg = true); a Common pit holds Epic-rarity eggs too.
     FARM    : TP in <=100-stud legs to 3 studs from the egg, fireproximityprompt (server accepts it 0.06-0.17s after the
               landing; the first press after a TP sometimes needs a second one), then TP home at once: the carry
               (Character CarryingEggs, Player holdingFriend) wakes the zone's guardian (GuardianAggro), and arriving at
               your plot banks the egg into Data.Inventory.Friends as a Tool. ~0.8s a trip, ~1.5s with the place.
               Grabs are refused in a zone whose wall is unbroken (probed: Rare egg, 4 studs away, nothing happens).
               TeleportToBase while carrying is a Robux product: never wired.
     WALLS   : `Wall Broken(zone, false)` is accepted when Strength >= the floor's RequiredPower / 15 (the floors carry
               HPx15 = true: the client's HP bar is 15x the server's number) AND we stand near the floor. Probed:
               Common ok at 1560, Rare refused at 1560, Legendary refused from home at 2.2x its attribute and taken ~1s
               after a TP onto its floor, Mythic (attribute 22.5B) taken at 1.62B, Secret (9.4T) refused at 44M. It sets
               Player attribute BrokenWalls ("Common,Rare,Epic"). The wall and PitBarriers collisions are local only,
               which a TP does not care about. They stay broken through a rebirth.
     PLACE   : `Place Friend(uid, x, z)` with x, z in Base-local space (Base = your plot's Base part), no Tool in hand
               needed. Hatch: `Open Lucky Block(uid)` once finishTime has passed (3s Common .. 45s Epic), position-free.
               With the pen full (animals >= getPlotSlots(BaseLevel)) a hatched animal goes to the inventory ("Plot full");
               `Equip Best()` then puts the strongest animals of plot + inventory on the plot (probed: Pickup Friend(uid)
               took one off, Equip Best put it back) and `Sell Friend From Inventory(uid)` sells the leftovers (probed
               +340 for a Pig). Animals earn cash with no collecting. Eggs occupy a grid spot while they incubate
               (Common 3s, Epic 60s, Legendary 90s, Mythic 300s, Secret 720s), so a full plot pauses the farm.
     TRAIN   : `Activate Dumbell("auto")`: ~9 clicks/s are credited (20/s sends are dropped), +Dumbell strength each.
               The AutoTrainer tier multiplier (x1.1 a tier) applies only while InTrainingZone, i.e. standing in your
               plot's LevelUpTouchZone (probed 1024 Strength/s there with our clicks at tier 2 against 818 outside).
     UPGRADES: all gated by the drill cap = the highest Dumbell_N you own. Buy Dumbell(id) takes cash and equips it
               (probed). Upgrade AutoTrainer and Upgrade WalkSpeed are free up to the cap. Purchase Floor(level + 1)
               (a RemoteFunction, returns ok, message) is free and wants drill getPlotDrillRequirement(level + 1) (3, 6, 9..).
     REBIRTH : `Rebirth()` needs Strength >= Rebirths[n + 1].StrengthRequirement; probed 2026-10-12: Strength goes to 0
               and Level to 1, cash, drills, tiers, pen, animals and broken walls all stay, money x CashMulti.
     Unwired on purpose (Robux): Skip Incubation, TeleportToBase, Skip (rebirth), Drill Boost, Buy Dumbell by RobuxID,
     the AutoCollect pad (animals pay without it).

     Movement: KICK-WEIGHTED by the dossier, probed 2026-10-12: legs of 5, 10, 20, 40, 80, 120 studs held at 0.2s, 1s,
     3s; 40+ grab-and-home cycles of ~300 studs a leg (~220 studs/s) with no revert or kick. After REVERT_LIMIT
     reverts in a row the legs shrink to SLOW_LEG every SLOW_GAP for SLOW_FOR seconds.

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().drillForEggsStop() ]]

-- config ---------------------------------------------------------------------
local LEG = 100 -- studs per teleport leg; 120 held in the ladder
local LEG_GAP = 0.06 -- seconds between legs; the server needs a beat to see the move
local SLOW_LEG = 40 -- the glide used after a run of reverts
local SLOW_GAP = 0.3
local SLOW_FOR = 60 -- seconds the glide stays on
local REVERT = 12 -- a teleport that lands further than this from its aim did not stick
local REVERT_LIMIT = 3 -- reverts in a row that switch to the glide
local EGG_OFFSET = Vector3.new(0, 1, 3) -- where to stand against an egg (its prompt reaches 12)
local GRAB_TRIES = 4 -- presses per egg; the first after a landing is sometimes ignored
local GRAB_GAP = 0.12 -- between presses
local GRAB_WAIT = 0.5 -- how long a press waits for CarryingEggs to show
local BANK_WAIT = 5 -- after the TP home, how long the egg may take to reach the inventory (2.5 cut off Rare trips)
local MIN_TIMER = 3 -- an egg with fewer seconds on its despawn timer is not worth a trip
local BENCH = 12 -- an egg we failed on is skipped this long
local MAX_MISSES = 3 -- consecutive failed eggs before we go home to look again
local TRIP_REST = 0.25 -- seconds between trips: a human-ish cadence, raise it if the server ever kicks
local TICK = 0.1
local HATCH_EVERY = 0.5
local HATCH_GAP = 0.12 -- between two Open Lucky Block fires
local UPGRADE_EVERY = 1
local UPGRADE_GAP = 0.3 -- between repeated Upgrade AutoTrainer / WalkSpeed fires
local HP_DIV = 15 -- walls flagged HPx15 break for RequiredPower / 15 of Strength; lower it if "did not break" shows up
local WALL_SETTLE = 0.4 -- after the TP onto a wall, how long the server needs to see us there
local WALL_TRIES = 4 -- Wall Broken fires per visit
local WALL_WAIT = 0.8 -- how long one fire may take to show in BrokenWalls
local WALL_RETRY = 20 -- a wall that would not break is left alone this long
local EQUIP_EVERY = 1 -- Auto Equip Best looks at the inventory this often (equipBest itself is throttled by EQUIP_GAP)
local SELL_EVERY = 1
local SELL_GAP = 0.2
local REBIRTH_EVERY = 3
local REBIRTH_MIN_GAIN = 1.02 -- skip a rebirth whose CashMulti gain is below this ratio
local WALL_FACTOR = 100 -- wait out a rebirth while the next wall's power is within this multiple of Strength
local STATS_EVERY = 30 -- seconds between the progress line in the console
local CLICK_GAP = 0.115 -- ~8.7 clicks/s: the server credits ~9/s and drops the rest
local PLACE_STEP = 11 -- grid spacing of egg spots on the plot
local PLACE_MARGIN = 5 -- keep this far inside the plot edge
local PLACE_RANGE = 60 -- place only while we stand this close to the plot
local PLACE_WAIT = 0.8 -- how long a Place Friend may take to show in the save
local PLACE_BACKLOG = 3 -- trips pause while this many eggs wait in the inventory for a spot
local EQUIP_GAP = 3 -- seconds between two Equip Best fires (the game's own equip cooldown is a few seconds)
local BADSPOT = 60 -- an inventory item the server would not place is left alone this long
local WATCHDOG = 30

-- game -----------------------------------------------------------------------
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().drillForEggsStop then
	getgenv().drillForEggsStop() -- re-running must not stack a second panel/loop
end

local env = getrenv and getrenv()._G
local t0 = os.clock()
while not (env and env._loaded and env._Lib) and os.clock() - t0 < 40 do
	task.wait(0.5)
end
local Lib = env and env._Lib
if not Lib then
	warn("[drill] the game's _Lib never loaded")
	return
end
local Shared, DB = Lib.Shared, Lib.Database
local Remotes = (function()
	local sm = ReplicatedStorage:WaitForChild("SharedModules", 10)
	local nw = sm and sm:WaitForChild("Network", 10)
	return nw and nw:WaitForChild("Remotes", 10)
end)()
if not Remotes then
	warn("[drill] the Network.Remotes folder is missing: the game changed")
	return
end

local ZONE_ORDER = Shared.ZONE_ORDER or { "Common", "Rare", "Epic", "Legendary", "Mythic", "Secret", "Brainrot god", "OG", "Divine", "Transcendent", "Ancient", "Elemental" }
local RANK = {}
for i, z in ipairs(ZONE_ORDER) do
	RANK[z] = i
end

-- egg model name -> rarity, from the game's own database
local EGG_RARITY = {}
for _, v in pairs(DB.Friends) do
	if type(v) == "table" and v.AnimalEgg and v.Name and v.Rarity then
		EGG_RARITY[v.Name] = v.Rarity
	end
end
local function isEgg(id)
	local v = DB.Friends[id]
	return v ~= nil and (v.AnimalEgg == true or v.Type == "Lucky Block")
end

local function data()
	local ok, d = pcall(function()
		return Lib.Data:Get()
	end)
	return ok and d or nil
end

local function fire(name, ...)
	local r = Remotes:FindFirstChild(name)
	if not r then
		return false
	end
	local args = table.pack(...)
	return (pcall(function()
		r:FireServer(table.unpack(args, 1, args.n))
	end))
end

-- InvokeServer has no timeout and pcall does not bound a yield: give up on a clock instead
local function invoke(name, timeout, ...)
	local r = Remotes:FindFirstChild(name)
	if not r then
		return nil
	end
	local args, done, res = table.pack(...), false, nil
	task.spawn(function()
		res = table.pack(pcall(function()
			return r:InvokeServer(table.unpack(args, 1, args.n))
		end))
		done = true
	end)
	local start = os.clock()
	while not done and os.clock() - start < timeout do
		task.wait(0.05)
	end
	return done and res or nil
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
assert(fmt(25000) == "25K" and fmt(1500) == "1.5K" and fmt(100) == "100", "fmt")

-- BrokenWalls is a string naming the zones whose wall is down; read it by containment
local function parseBroken(s)
	local out = {}
	if type(s) == "string" then
		for _, z in ipairs(ZONE_ORDER) do
			if s:find(z, 1, true) then
				out[z] = true
			end
		end
	end
	return out
end
assert(parseBroken("Common,Rare").Rare and parseBroken("Common").Common and not parseBroken("Common").Rare and next(parseBroken(nil)) == nil, "parseBroken")

local function broken()
	return parseBroken(player:GetAttribute("BrokenWalls"))
end

local stats = { trips = 0, banked = 0, missed = 0, placed = 0, hatched = 0, sold = 0, walls = 0, rebirths = 0, reverts = 0, pens = 0, drills = 0, bankSum = 0, bankMax = 0 }
local note = "idle"
local function say(text)
	note = text
end
local seen = {}
local function first(tag, ...) -- the first time an unproven branch runs, say so with its numbers
	if not seen[tag] then
		seen[tag] = true
		print("[drill] first " .. tag, ...)
	end
end

-- breadcrumbs: every loop marks its step, a watchdog names the one that stopped moving
local marks = {}
local function step(loop, what)
	marks[loop] = { what, os.clock() }
end

local running = true
local conns = {}
local want = {
	farm = false, place = false, hatch = false, sell = false, gate = false, equip = false,
	train = false, drill = false, trainUp = false, pen = false, walls = false, rebirth = false,
}
local zoneOn, rarityOn = {}, {}

local function root()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if hum and hrp and hum.Health > 0 then
		return hrp, hum
	end
	return nil, nil
end

local function carrying()
	local char = player.Character
	return char and tonumber(char:GetAttribute("CarryingEggs")) or 0
end

-- world ----------------------------------------------------------------------
local function myPlot()
	local plots = workspace:FindFirstChild("Plots")
	if not plots then
		return nil
	end
	for _, p in ipairs(plots:GetChildren()) do
		local o = p:FindFirstChild("owner")
		if o and o.Value == player.Name then
			return p, p:FindFirstChild("Base")
		end
	end
	return nil
end

local function homePos()
	local _, base = myPlot()
	return base and base.Position + Vector3.new(0, 4, 0) or nil
end

local function trainPos()
	local plot = myPlot()
	local zone = plot and plot:FindFirstChild("LevelUpTouchZone")
	zone = zone and zone:FindFirstChild("Corners")
	zone = zone and zone:FindFirstChild("Zone")
	return zone and Vector3.new(zone.Position.X, 4, zone.Position.Z) or nil
end

local function slots(d)
	return Shared.getPlotSlots(d.BaseLevel or 0)
end

local function counts(d)
	local animals, eggs = 0, 0
	for _, f in pairs(d.PlotFriends) do
		if f.incubating then
			eggs += 1
		else
			animals += 1
		end
	end
	return animals, eggs
end

-- teleport -------------------------------------------------------------------
local slowUntil, revertRun = 0, 0
-- True when we are where we aimed. The legs are short because a long hop is a kick elsewhere in this family of games.
local function tpTo(pos)
	local slow = os.clock() < slowUntil
	local leg, gap = slow and SLOW_LEG or LEG, slow and SLOW_GAP or LEG_GAP
	for _ = 1, 60 do
		local hrp = root()
		if not hrp then
			return false
		end
		local d = pos - hrp.Position
		if d.Magnitude <= 2 then
			break
		end
		local nxt = d.Magnitude > leg and hrp.Position + d.Unit * leg or pos
		hrp.CFrame = CFrame.new(nxt)
		hrp.AssemblyLinearVelocity = Vector3.zero
		task.wait(gap)
	end
	local hrp = root()
	if hrp and (hrp.Position - pos).Magnitude <= REVERT then
		revertRun = 0
		return true
	end
	revertRun += 1
	stats.reverts += 1
	if revertRun >= REVERT_LIMIT then
		revertRun = 0
		slowUntil = os.clock() + SLOW_FOR
		warn(("[drill] %d teleports in a row did not stick: gliding in %d-stud legs for %ds"):format(REVERT_LIMIT, SLOW_LEG, SLOW_FOR))
	end
	return false
end

-- farm -----------------------------------------------------------------------
local benched = setmetatable({}, { __mode = "k" })

local function eggPos(m)
	local rp = m:FindFirstChild("RootPart")
	if rp then
		return rp.Position
	end
	local p = m:GetPivot().Position
	return p.Magnitude > 1 and p or nil
end

local function rarityOf(m)
	local r = EGG_RARITY[m.Name]
	if r then
		return r
	end
	local bb = m:FindFirstChild("FriendBillboard")
	local lbl = bb and bb:FindFirstChild("Rarity", true)
	return lbl and lbl.Text or nil
end

-- Best rarity first, then the closest to where we stand. Returns the egg, or nil and why not.
local function pickEgg()
	local folder = workspace:FindFirstChild("Live") and workspace.Live:FindFirstChild("Friends")
	local hrp = root()
	if not (folder and hrp) then
		return nil, "no eggs folder"
	end
	local open = broken()
	local nowT, best, bestRank, bestDist = workspace:GetServerTimeNow(), nil, -1, 0
	local locked, total = {}, 0
	for _, m in ipairs(folder:GetChildren()) do
		local zone = m:GetAttribute("SpawnZone")
		local rarity = rarityOf(m)
		if zone and zoneOn[zone] and (rarity == nil or rarityOn[rarity]) then
			total += 1
			if not open[zone] then
				locked[zone] = true
			elseif (benched[m] or 0) <= os.clock() and ((m:GetAttribute("timer") or math.huge) - nowT) > MIN_TIMER then
				local p = eggPos(m)
				if p then
					local rank, dist = RANK[rarity or ""] or 0, (p - hrp.Position).Magnitude
					if rank > bestRank or (rank == bestRank and dist < bestDist) then
						best, bestRank, bestDist = m, rank, dist
					end
				end
			end
		end
	end
	if best then
		return best
	end
	local names = {}
	for z in pairs(locked) do
		names[#names + 1] = z
	end
	table.sort(names, function(a, b)
		return RANK[a] < RANK[b]
	end)
	if #names > 0 and total > 0 then
		return nil, "locked: " .. table.concat(names, ", ") .. " (break the wall)"
	end
	return nil, "no egg in the ticked zones and rarities"
end

local function goHome()
	local home = homePos()
	if not home then
		return false
	end
	for _ = 1, 3 do
		if tpTo(home) then
			return true
		end
	end
	return false
end

local function freeSlots(d)
	local animals, eggs = counts(d)
	return slots(d) - animals - eggs
end

-- One trip: land at the egg, press, and come straight home. Returns true when an egg is banked, false when the
-- press never took (the egg is benched), nil when the trip did not start.
local function trip(egg)
	step("dir", "trip " .. egg.Name)
	local pos = eggPos(egg)
	if not pos then
		benched[egg] = os.clock() + BENCH
		return nil
	end
	stats.trips += 1
	say("to " .. egg.Name .. " (" .. tostring(egg:GetAttribute("SpawnZone")) .. ")")
	-- the confirm is a NEW egg uid in the inventory: a count would be moved by the sell and hatch loops mid-trip
	local before = {}
	local d0 = data()
	for _, f in ipairs(d0 and d0.Inventory.Friends or {}) do
		before[f.uid] = true
	end
	if not tpTo(pos + EGG_OFFSET) then
		benched[egg] = os.clock() + BENCH
		return nil
	end
	step("dir", "press " .. egg.Name)
	local got = false
	for _ = 1, GRAB_TRIES do
		if not egg.Parent then
			break
		end
		local hrp = root()
		local rp = egg:FindFirstChild("RootPart")
		if hrp and rp and (rp.Position - hrp.Position).Magnitude > 8 then
			tpTo(rp.Position + EGG_OFFSET) -- it wandered off
		end
		local pr = egg:FindFirstChildWhichIsA("ProximityPrompt", true)
		if pr then
			pcall(function()
				pr.RequiresLineOfSight = false
				fireproximityprompt(pr)
			end)
		end
		local start = os.clock()
		while os.clock() - start < GRAB_WAIT and carrying() == 0 do
			task.wait(0.03)
		end
		if carrying() > 0 then
			got = true
			break
		end
		task.wait(GRAB_GAP)
	end
	if not got then
		benched[egg] = os.clock() + BENCH
		stats.missed += 1
		first("miss", egg.Name, egg:GetAttribute("SpawnZone"), "parent", tostring(egg.Parent))
		return false
	end
	step("dir", "home")
	goHome()
	local start = os.clock()
	while os.clock() - start < BANK_WAIT do
		local d = data()
		local fresh = false
		for _, f in ipairs(d and d.Inventory.Friends or {}) do
			if not before[f.uid] and isEgg(f.id) then
				fresh = true
				break
			end
		end
		if fresh then
			local lat = os.clock() - start
			stats.banked += 1
			stats.bankSum += lat
			stats.bankMax = math.max(stats.bankMax, lat)
			first("bank", egg.Name, ("%.2fs"):format(lat))
			return true
		end
		task.wait(0.05)
	end
	warn("[drill] went home with " .. egg.Name .. " but nothing reached the inventory (carry " .. carrying() .. ")")
	return false
end

-- place ----------------------------------------------------------------------
local badUntil = {}
local placing = false

local function freeSpot(base, d)
	local used = {}
	for _, f in pairs(d.PlotFriends) do
		if f.pos then
			used[#used + 1] = f.pos
		end
	end
	local hx = base.Size.X / 2 - PLACE_MARGIN
	local hz = base.Size.Z / 2 - PLACE_MARGIN
	local z = -hz
	while z <= hz do
		local x = -hx
		while x <= hx do
			local ok = true
			for _, u in ipairs(used) do
				if (u.x - x) ^ 2 + (u.z - z) ^ 2 < (PLACE_STEP * 0.9) ^ 2 then
					ok = false
					break
				end
			end
			if ok then
				return x, z
			end
			x += PLACE_STEP
		end
		z += PLACE_STEP
	end
	return nil
end

local function inventoryEggs(d)
	local out = {}
	for _, f in ipairs(d.Inventory.Friends) do
		if isEgg(f.id) then
			out[#out + 1] = f
		end
	end
	-- the rarest first, as the farm takes them
	table.sort(out, function(a, b)
		return (RANK[(DB.Friends[a.id] or {}).Rarity or ""] or 0) > (RANK[(DB.Friends[b.id] or {}).Rarity or ""] or 0)
	end)
	return out
end

local function inventoryAnimals(d)
	local n = 0
	for _, f in ipairs(d.Inventory.Friends) do
		if not isEgg(f.id) then
			n += 1
		end
	end
	return n
end

-- Equip Best puts the strongest animals of plot + inventory on the plot and leaves the weaker ones in the inventory
-- (probed: Pickup Friend took an animal off, Equip Best put it back). Throttled: the game has an equip cooldown.
local lastEquip = 0
local function equipBest()
	if os.clock() - lastEquip < EQUIP_GAP then
		return false
	end
	lastEquip = os.clock()
	first("equip best")
	fire("Equip Best")
	task.wait(0.8)
	return true
end

-- Puts every egg of the inventory on a free spot of the plot, the rarest first.
local function placeAll()
	if placing then
		return
	end
	local _, base = myPlot()
	local hrp = root()
	local d = data()
	if not (base and hrp and d) or (hrp.Position - base.Position).Magnitude > PLACE_RANGE then
		return
	end
	placing = true
	step("place", "pass")
	local ok, err = pcall(function()
		for _, f in ipairs(inventoryEggs(d)) do
			if (badUntil[f.uid] or 0) <= os.clock() then
				local x, z = freeSpot(base, data() or d)
				if not x then
					say("plot: no free spot")
					break
				end
				fire("Place Friend", f.uid, x, z)
				local start = os.clock()
				local landed = false
				while os.clock() - start < PLACE_WAIT do
					local cur = data()
					if cur and cur.PlotFriends[f.uid] then
						landed = true
						break
					end
					task.wait(0.05)
				end
				if landed then
					stats.placed += 1
					first("place", f.id, ("%.1f,%.1f"):format(x, z))
				else
					badUntil[f.uid] = os.clock() + BADSPOT
					warn("[drill] Place Friend was not taken for egg " .. tostring(f.id))
				end
			end
		end
	end)
	placing = false
	marks.place = nil
	if not ok then
		warn("[drill] place threw:", err)
	end
end

-- hatch ----------------------------------------------------------------------
local function hatchPass()
	local d = data()
	if not d then
		return
	end
	local now = os.time()
	for uid, f in pairs(d.PlotFriends) do
		if f.incubating and f.finishTime and now >= f.finishTime then
			local hrp, base = root(), select(2, myPlot())
			first("hatch", f.id, "from", base and hrp and ("%.0f studs"):format((hrp.Position - base.Position).Magnitude) or "?")
			fire("Open Lucky Block", uid) -- never Skip Incubation: that one is a Robux product
			stats.hatched += 1
			task.wait(HATCH_GAP)
		end
	end
	-- a hatch with the pen full lands the animal in the inventory: let the game put the best ones on the plot
	local cur = data()
	if cur and inventoryAnimals(cur) > 0 then
		equipBest()
	end
end

-- sell -----------------------------------------------------------------------
local function sellPass()
	local d = data()
	if not d or inventoryAnimals(d) == 0 then
		return
	end
	-- what Equip Best leaves in the inventory is weaker than what stands on the plot: that is the overflow
	equipBest()
	d = data()
	if not d or freeSlots(d) > 0 then
		return
	end
	for _, f in ipairs(d.Inventory.Friends) do
		if not isEgg(f.id) then
			first("sell", f.id, DB.Friends[f.id] and DB.Friends[f.id].Name)
			fire("Sell Friend From Inventory", f.uid)
			stats.sold += 1
			task.wait(SELL_GAP)
		end
	end
end

-- upgrades -------------------------------------------------------------------
local function upgradePass()
	local d = data()
	if not d then
		return
	end
	local cap = Shared.getDrillUpgradeCap(d)
	if want.drill then
		-- the highest drill we can pay for: the cap is the highest id owned, so skipping the cheaper ones costs nothing
		local best, price
		for i = cap + 1, 40 do
			local e = DB.Dumbells["Dumbell_" .. i]
			if e and e.Price and e.Price > 0 then
				if e.Price <= d.Cash then
					best, price = i, e.Price
				else
					break
				end
			end
		end
		if best then
			first("drill", "Dumbell_" .. best, fmt(price))
			fire("Buy Dumbell", "Dumbell_" .. best) -- cash only: the RobuxID route is never fired
			stats.drills += 1
			task.wait(0.5)
			d = data() or d
			cap = Shared.getDrillUpgradeCap(d)
		end
	end
	if want.trainUp then
		-- free, capped by the drill cap
		for _ = 1, 12 do
			local cur = data()
			if not cur or (cur.AutoTrainTier or 0) >= cap or not DB.AutoTrainTiers[(cur.AutoTrainTier or 0) + 1] then
				break
			end
			local lvl = cur.AutoTrainTier or 0
			fire("Upgrade AutoTrainer")
			task.wait(UPGRADE_GAP)
			if ((data() or cur).AutoTrainTier or 0) == lvl then
				break
			end
		end
		for _ = 1, 12 do
			local cur = data()
			if not cur or (cur.WalkSpeedLevel or 0) >= cap or not DB.WalkSpeedTiers[(cur.WalkSpeedLevel or 0) + 1] then
				break
			end
			local lvl = cur.WalkSpeedLevel or 0
			fire("Upgrade WalkSpeed")
			task.wait(UPGRADE_GAP)
			if ((data() or cur).WalkSpeedLevel or 0) == lvl then
				break
			end
		end
	end
	if want.pen then
		local cur = data() or d
		local level = cur.BaseLevel or 0
		local nextLevel = level + 1
		local maxLevel = Shared.MAX_PLOT_LEVEL or 14
		local price = DB.BaseLevelPrices[nextLevel] or 0
		if nextLevel <= maxLevel and cap >= Shared.getPlotDrillRequirement(nextLevel) and cur.Cash >= price then
			local res = invoke("Purchase Floor", 5, nextLevel)
			first("pen", nextLevel, res and tostring(res[2]) or "no answer", res and tostring(res[3]) or "")
			if ((data() or cur).BaseLevel or 0) > level then
				stats.pens += 1
			end
		end
	end
end

-- walls ----------------------------------------------------------------------
local wallBench = {}

-- The first closed zone, its floor, and whether Strength reaches it. Zones open in order and cost more each, so only
-- the first closed one can be affordable.
local function nextWall()
	local d = data()
	local floors = workspace:FindFirstChild("Floors")
	if not (d and floors) then
		return nil
	end
	local open = broken()
	for _, z in ipairs(ZONE_ORDER) do
		if not open[z] then
			local f = floors:FindFirstChild(z)
			local need = f and f:GetAttribute("RequiredPower")
			if need and f:GetAttribute("HPx15") then
				need /= HP_DIV -- the client's HP bar is 15x what the server asks for (probed on five walls)
			end
			return z, f, need, need ~= nil and (d.Strength or 0) >= need
		end
	end
	return nil
end

-- The server wants us at the wall: probed, Legendary was refused from home at 2.2x its power and taken within ~1s of
-- standing on its floor. So TP onto the floor, let the position land, fire until BrokenWalls names the zone, go home.
local function wallTrip(z, f, need)
	step("dir", "wall " .. z)
	say("breaking the " .. z .. " wall")
	local top = f.Position + Vector3.new(0, f.Size.Y / 2 + 3, 0)
	if not tpTo(top) then
		wallBench[z] = os.clock() + BENCH
		return
	end
	task.wait(WALL_SETTLE)
	local ok = false
	for _ = 1, WALL_TRIES do
		fire("Wall Broken", z, false)
		local start = os.clock()
		while os.clock() - start < WALL_WAIT and not broken()[z] do
			task.wait(0.05)
		end
		if broken()[z] then
			ok = true
			break
		end
	end
	if ok then
		stats.walls += 1
		first("wall", z, fmt(need), "at", fmt((data() or {}).Strength or 0))
	else
		wallBench[z] = os.clock() + WALL_RETRY
		warn(("[drill] the %s wall did not break at Strength %s (needs %s)"):format(z, fmt((data() or {}).Strength or 0), fmt(need)))
	end
	goHome()
end

-- rebirth --------------------------------------------------------------------
local function rebirthPass()
	local d = data()
	if not d then
		return
	end
	local cur = d.Rebirth or 0
	local nxt = DB.Rebirths[cur + 1]
	if not nxt or (d.Strength or 0) < nxt.StrengthRequirement then
		return
	end
	local mult = cur > 0 and DB.Rebirths[cur] and DB.Rebirths[cur].CashMulti or 1
	if nxt.CashMulti / mult < REBIRTH_MIN_GAIN then
		return
	end
	-- Strength resets to 0 and walls need it: a wall that is nearly affordable goes first
	if want.walls then
		local z, _, need = nextWall()
		if z and need and need <= d.Strength * WALL_FACTOR then
			say("rebirth waits for the " .. z .. " wall")
			return
		end
	end
	first("rebirth", cur + 1, "Strength", fmt(d.Strength))
	fire("Rebirth")
	stats.rebirths += 1
	task.wait(1)
end

-- train ----------------------------------------------------------------------
local function parkTraining()
	local pos = trainPos()
	if not pos then
		say("train: no training zone on the plot")
		return
	end
	if not player:GetAttribute("InTrainingZone") then
		step("dir", "park")
		tpTo(pos)
	end
	say("training")
end

-- director -------------------------------------------------------------------
-- One thread owns the character: an egg trip, else the training zone. Everything that does not move us
-- (hatch, upgrades, walls, rebirth, sell, clicks) runs on its own thread.
local misses = 0
local function tick()
	local hrp = root()
	if not hrp then
		say("waiting for the character")
		task.wait(1)
		return
	end
	if carrying() > 0 then
		step("dir", "carrying: home")
		goHome()
		task.wait(0.3)
		return
	end
	local d = data()
	if want.walls then
		local z, f, need, can = nextWall()
		if z and can and (wallBench[z] or 0) <= os.clock() then
			wallTrip(z, f, need)
			return
		end
	end
	if want.farm and d then
		if want.gate and freeSlots(d) <= 0 then
			say("farm paused: pen full")
		elseif want.place and #inventoryEggs(d) >= PLACE_BACKLOG then
			-- eggs we cannot place are trips for nothing; spots free up as eggs hatch
			say("farm paused: " .. #inventoryEggs(d) .. " eggs wait for a spot")
		else
			local egg, why = pickEgg()
			if egg then
				local ok = trip(egg)
				if ok then
					misses = 0
					if want.place then
						placeAll()
					end
				elseif ok == false then
					misses += 1
					if misses >= MAX_MISSES then
						misses = 0
						goHome()
					end
				end
				task.wait(TRIP_REST)
				return
			end
			say(why)
		end
	end
	if want.place then
		placeAll() -- eggs left in the inventory while Auto Farm is off
	end
	if want.train then
		parkTraining()
	elseif not want.farm then
		say("idle")
	end
end

local function loop(name, every, want_, fn)
	task.spawn(function()
		while running do
			if want_() then
				step(name, "pass")
				local ok, err = pcall(fn)
				if not ok then
					warn(("[drill] %s threw: %s"):format(name, tostring(err)))
				end
			else
				marks[name] = nil
			end
			task.wait(every)
		end
	end)
end

task.spawn(function()
	while running do
		step("dir", "tick")
		local ok, err = pcall(tick)
		if not ok then
			warn("[drill] director threw:", err)
			task.wait(1)
		end
		task.wait(TICK)
	end
end)
loop("hatch", HATCH_EVERY, function()
	return want.hatch
end, hatchPass)
loop("equip", EQUIP_EVERY, function()
	return want.equip
end, function()
	local d = data()
	if d and inventoryAnimals(d) > 0 then
		equipBest()
	end
end)
loop("sell", SELL_EVERY, function()
	return want.sell
end, sellPass)
loop("upgrade", UPGRADE_EVERY, function()
	return want.drill or want.trainUp or want.pen
end, upgradePass)
loop("rebirth", REBIRTH_EVERY, function()
	return want.rebirth
end, rebirthPass)

-- clicks: outside the zone they pay the drill's strength, inside it x the AutoTrainer tier
task.spawn(function()
	while running do
		if want.train and not player:GetAttribute("holdingFriend") then
			fire("Activate Dumbell", "auto")
			task.wait(CLICK_GAP)
		else
			task.wait(0.25)
		end
	end
end)

-- watchdog -------------------------------------------------------------------
task.spawn(function()
	local nextStats = os.clock() + STATS_EVERY
	while running do
		task.wait(5)
		if os.clock() >= nextStats then
			nextStats = os.clock() + STATS_EVERY
			print(("[drill] trips %d banked %d (bank avg %.2fs max %.2fs) missed %d placed %d hatched %d sold %d walls %d pens %d drills %d rebirths %d reverts %d | %s"):format(
				stats.trips, stats.banked, stats.banked > 0 and stats.bankSum / stats.banked or 0, stats.bankMax, stats.missed, stats.placed,
				stats.hatched, stats.sold, stats.walls, stats.pens, stats.drills, stats.rebirths, stats.reverts, note))
		end
		for name, m in pairs(marks) do
			if os.clock() - m[2] > WATCHDOG then
				warn(("[drill] %s stuck %ds at: %s"):format(name, os.clock() - m[2], m[1]))
				m[2] = os.clock()
			end
		end
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Drill for Eggs", statusBar = true })
if not Window then
	running = false
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "egg")
local Eggs = Tab:AddLeftGroupbox("Eggs", "egg")
local Grow = Tab:AddRightGroupbox("Grow", "trending-up")

local function toggle(box, idx, text, tip, key)
	return box:AddToggle(idx, {
		Text = text,
		Tooltip = tip,
		Default = false,
		Callback = function(state)
			want[key] = state
		end,
	})
end

-- a Multi dropdown hands over a map ({ label = true }); some builds a list. Read both.
local function ticked(v)
	local out = {}
	for k, val in pairs(v or {}) do
		if type(k) == "number" then
			out[val] = true
		elseif val then
			out[k] = true
		end
	end
	return out
end
assert(ticked({ "a" }).a and ticked({ a = true }).a and not ticked({ a = false }).a, "ticked")

local function fill(set, picked)
	table.clear(set)
	for label in pairs(ticked(picked)) do
		set[label] = true
	end
end

toggle(Eggs, "Farm", "Auto Farm Eggs", "Teleports to the best egg of the ticked zones and rarities, grabs it and teleports home to bank it: ~0.8s a trip. Zones whose wall is still up are skipped", "farm")
for _, z in ipairs(ZONE_ORDER) do
	zoneOn[z], rarityOn[z] = true, true -- Default does not fire the callback, so arm the sets by hand
end
Eggs:AddDropdown("Zones", {
	Text = "区域",
	Tooltip = "自动刷取访问哪些坑。墙被打破时坑会打开（自动破墙，或你自己钻）",
	Values = ZONE_ORDER,
	Default = ZONE_ORDER,
	Multi = true,
	Callback = function(picked)
		fill(zoneOn, picked)
	end,
})
Eggs:AddDropdown("Rarities", {
	Text = "蛋稀有度",
	Tooltip = "自动刷取拿哪些蛋，无论在哪个坑。最稀有优先，然后最近",
	Values = ZONE_ORDER,
	Default = ZONE_ORDER,
	Multi = true,
	Callback = function(picked)
		fill(rarityOn, picked)
	end,
})
toggle(Eggs, "Place", "Auto Place Eggs", "Puts every banked egg on a free spot of your plot, right after each trip", "place")
toggle(Eggs, "Hatch", "Auto Hatch Eggs", "Opens every egg of yours the moment its timer is up (never the Robux Skip)", "hatch")
toggle(Eggs, "Sell", "Sell Overflow Animals", "With the pen full a hatched animal lands in your inventory: Equip Best puts the strongest on the plot, then the weaker ones are sold", "sell")
toggle(Eggs, "Gate", "Pause Trips When Pen Full", "Skips egg trips while animals plus growing eggs fill every slot, so no trip ends in overflow", "gate")

toggle(Grow, "Equip", "Auto Equip Best", "Whenever an animal sits in your inventory, the game's Equip Best puts the strongest animals on the plot. Works on its own, with or without Auto Hatch and Sell", "equip")
toggle(Grow, "Train", "Auto Train", "Fires clicks at ~9/s and parks you in your plot's training zone when no egg trip needs you (x the AutoTrainer tier there)", "train")
toggle(Grow, "Drill", "Auto Upgrade Drill", "Buys the best drill you can pay for in cash: stronger clicks, and it raises the cap of every other upgrade", "drill")
toggle(Grow, "TrainUp", "Auto Upgrade Train", "Free AutoTrainer ore tiers and WalkSpeed levels, up to the drill cap", "trainUp")
toggle(Grow, "Pen", "Auto Upgrade Pen", "Expands the farm (more animal slots) whenever your drill allows the next level. Free", "pen")
toggle(Grow, "Walls", "Auto Break Walls", "Breaks the next pit's wall as soon as Strength reaches its power", "walls")
toggle(Grow, "Rebirth", "Auto Rebirth", "Rebirths when Strength reaches the requirement (cash multiplier). Resets Strength only; waits while the next wall is within reach", "rebirth")

table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		local vu = game:GetService("VirtualUser")
		vu:CaptureController()
		vu:ClickButton2(Vector2.new())
	end)
end))

local nextStrip = 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	local t = os.clock()
	if t < nextStrip then
		return
	end
	nextStrip = t + 0.5
	local d = data()
	if not d then
		return
	end
	local animals, eggs = counts(d)
	local open = 0
	for _ in pairs(broken()) do
		open += 1
	end
	pcall(Window.SetStatus, Window, {
		{ "Cash", fmt(d.Cash) },
		{ "Power", fmt(d.Strength) },
		{ "Drill", Shared.getDrillUpgradeCap(d) .. "/40" },
		{ "Walls", open .. "/" .. #ZONE_ORDER },
		{ "Pen", animals .. "/" .. slots(d) .. " +" .. eggs },
		{ "Banked", stats.banked },
		{ "Rebirth", d.Rebirth or 0 },
		{ "Now", note },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("DrillForEggs", {})

-- close ----------------------------------------------------------------------
local function stopAll()
	running = false
	for k in pairs(want) do
		want[k] = false
	end
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().drillForEggsStop = nil
end)

getgenv().drillForEggsStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().drillForEggsStop = nil
end
