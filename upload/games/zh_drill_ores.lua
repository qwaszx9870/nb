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

--[[ Drill Ores -- the ore roller / crate hauler (122572082932179)

     CRATES  : your CrateMaker fills with crates on its own. When enough are waiting
               this hops to the spawn point, picks them all up, hops to the seller
               table and sells them. Two prompts, ~38 studs apart, about two seconds
               a round trip.

               "Send to Furnace" puts two more stops in the middle: Place ORES at the
               furnace, wait out the smelt, pick the metal crates back up, then sell
               those instead. Metal is worth several times the raw load. Both are
               ordinary prompts, and metal rides in the same CarryingCrates state as
               ore -- which is exactly why only crates THIS run picked up go to the
               furnace: a run that starts already carrying cannot tell the two apart,
               and would try to smelt metal.
     ROLL    : pulls the Roller's lever. What the two ticked lists MEAN depends on
               whether Auto Buy is on: with it on they are a shopping list and rolling
               continues; with it off they are a stop condition -- the first match ends
               the rolling and is left sat on its pedestal for you. Tick nothing and it
               just rolls forever. It does not guess an interval --
               the server announces the roller locking and unlocking on
               RollerRollEvent, so the next pull goes out the moment the last
               animation finishes and never a beat before.
     AUTO BUY: one lever pull rolls EVERY pedestal at once and the server hands you
               the whole list -- {pedestalName, oreName} per pedestal -- on the same
               event. So buying is not a scan and not a prompt: it is
               RollerPurchaseEvent:FireServer(pedestal, ore), fired from wherever you
               happen to be standing, for the rolled ores you ticked -- by rarity, by
               name, or both. The two lists OR together: a rarity is your broad net and
               a name is an exception you always want, and neither can ever narrow the
               other. It never fires a purchase it cannot pay for, because the server
               answers those with a Robux prompt rather than an error. Everything you
               don't buy is overwritten by the next pull, so an unticked ore costs
               nothing but the roll it came on.

     TUNNELS : BaseBuildTunnelAction:InvokeServer(base, 1, "Tunnel1", "EquipBest") and
               the same shape with "ApplyBestGrowthGems". Both are the game's own
               commands, so the SERVER picks the best ore and the best gem placement --
               there is no ranking to get wrong on this side.

               The floor and tunnel arguments are vestigial. The game's own button
               hardcodes 1 / "Tunnel1" and the server does the WHOLE BASE, replying
               with result.equipped -- a list of every tunnel it touched. So this is
               one call each, not one per tunnel; an earlier pass of this script swept
               all 105 and was doing the same base-wide job 105 times over.

               Equip first, gems second: gems boost whatever is currently in the
               tunnel, so gemming before the swap boosts the ore about to be replaced.
               Both re-run on a timer and immediately after a purchase, which is the
               only thing that moves "best".

     Read off a dump and then off two probes rather than guessed at:

       * The prompts' MaxActivationDistance (7.5 on the lever, 10 on pickup and sell)
         is enforced by the SERVER against its own copy. Writing that property on the
         client does not replicate, so opening the gate wide changes nothing at all --
         the only way in is to actually be there. Hence PARK.
       * Ground-level CFrame writes stick here: no anti-cheat, no snap-back. A hop
         straight UP does not, but that is gravity, not the server -- you simply fall
         back down. So every hop lands on the floor beside its prompt.
       * fireproximityprompt wins on all three prompts, first try, at 4-6 studs.
         HoldDuration is 0 everywhere: these are taps, not holds.
       * The game ships an AutoRollerPanel with a rarity sidebar and a PremiumAutoBuy
         Robux product, but no controller script and no remote behind it -- it is
         unreleased. There is no server-side auto-roller to switch on, so this rolls
         the lever by hand, and the buying half is free.

     Executor only: the panel is WindUI, fetched with HttpGet, which Studio blocks.
     RightControl rolls it up to a bare Zegion pill, RightAlt hides it outright.
     Stop: getgenv().drillOresStop() ]]

-- config ---------------------------------------------------------------------
local PARK = 4 -- studs to stand off a prompt's own part. Every gate here is 7.5-10
-- and the server checks its own copy, so this is "comfortably inside" rather than
-- "as close as possible". Raise it and the lever (7.5) starts refusing first.
local ROLL_PARK = 5.5 -- the lever swings ~70 degrees when it is pulled and would sweep
-- through anyone stood at PARK, so the roller gets its own, further standoff. It cannot
-- go much further: with LIFT the real distance is sqrt(5.5^2 + 3^2) = 6.3 studs against
-- the lever's 7.5 gate, and the server measures the one it computes, not the one here.
local LIFT = 3 -- studs up, so the hop lands on the floor instead of inside it
local SETTLE = 0.6 -- seconds after a hop before the first press. The range check runs
-- against where the SERVER thinks you are, and it has not seen the move yet.
local PRESS_GAP = 0.15 -- seconds between re-fires while waiting for the world to change
local CONFIRM = 4 -- seconds of pressing before calling it a refusal rather than a miss
local EQUIP_EVERY = 30 -- seconds between full tunnel sweeps. A sweep also runs early
-- whenever a purchase lands, which is the only moment "best" can actually change --
-- the timer is just the backstop for ores arriving some other way.
local EQUIP_TIMEOUT = 3 -- seconds to wait on one InvokeServer before abandoning it
local FURNACE_WAIT = 25 -- seconds to keep pressing the metal pickup while the furnace
-- smelts. The smelt time is not in the dump and scales with the furnace's level, so
-- this is a ceiling rather than a measurement: the press loop lands the instant the
-- prompt arms, and the constant only decides when to give up and sell raw.
local ROLL_WAIT = 20 -- seconds to wait for the roller to announce itself ready again.
-- Generous on purpose: it is a cutscene, not a cooldown, and a long reveal on a rare
-- ore is exactly when you least want the loop to give up and re-pull.
local BUY_GAP = 0.12 -- seconds between purchases -- one pull rolls several pedestals,
-- and firing the whole batch in one frame is how a per-player debounce eats all but one
local BUY_STRIKES = 3 -- refused purchases in a row before auto buy pauses itself
local BUY_BACKOFF = 20 -- seconds to sit out after that. The usual reason is "broke",
-- which fixes itself as the crate loop sells, so this waits rather than switching off.
local ROLL_STRIKES = 3 -- lever pulls the server ignored before auto roll gives up
local IDLE = 1 -- seconds between passes when there was nothing to do
local STUCK_AFTER = 30 -- seconds on one step before the watchdog says where it parked

local KEY_TOGGLE = Enum.KeyCode.RightControl

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().drillOresStop then
	getgenv().drillOresStop() -- re-running must not stack a second panel/loop
end

local Bases = workspace:WaitForChild("Bases", 10)
local Remotes = ReplicatedStorage:WaitForChild("Remotes", 10)
if not (Bases and Remotes) then
	return warn("[drill] no workspace.Bases / ReplicatedStorage.Remotes -- wrong game?")
end

local BaseCrateAction = Remotes:WaitForChild("BaseCrateAction", 10)
local BaseCrateStateChanged = Remotes:WaitForChild("BaseCrateStateChanged", 10)
local BaseBuildTunnelAction = Remotes:WaitForChild("BaseBuildTunnelAction", 10)
local RollerRollEvent = ReplicatedStorage:WaitForChild("RollerRollEvent", 10)
local RollerPurchaseEvent = ReplicatedStorage:WaitForChild("RollerPurchaseEvent", 10)

-- The game's own rarity table: 13 rungs, and GetOre() is what turns a rolled ore's
-- name into one of them. Requiring it beats copying the list -- an update that adds a
-- rarity lands here for free -- but it is also the one thing that can come back nil,
-- so the rarity filter degrades to "buy nothing" rather than to "buy everything".
local meta
pcall(function()
	meta = require(ReplicatedStorage:WaitForChild("OreMetadata", 5))
end)
local RARITIES = (meta and meta.Rarities) or {}
if #RARITIES == 0 then
	warn("[drill] OreMetadata would not load -- auto buy cannot rank rarities and will stay off")
end

-- world ----------------------------------------------------------------------
local function hrp()
	local char = player.Character
	return char and char:FindFirstChild("HumanoidRootPart")
end

-- Shape, not path: this is the same pair of attributes the game's own RollerClient
-- resolves your base with, and it re-resolves every call because BaseAssignmentChanged
-- is a thing that happens.
local function myBase()
	local n = player:GetAttribute("AssignedBaseName") or player:GetAttribute("BaseName")
	if type(n) == "string" and Bases:FindFirstChild(n) then
		return Bases:FindFirstChild(n)
	end
	for _, b in ipairs(Bases:GetChildren()) do
		if b:GetAttribute("OwnerUserId") == player.UserId or b:GetAttribute("OwnerName") == player.Name then
			return b
		end
	end
end

-- Reached by name from the base root rather than by full path: the seller prompt hangs
-- off a MeshPart called `Meshes/SellerTable_TableBoard (1)`, which is not a name worth
-- writing down twice.
local function leverPrompt()
	local base = myBase()
	local lever = base and base:FindFirstChild("Roller")
	lever = lever and lever:FindFirstChild("Lever")
	return lever and lever:FindFirstChildWhichIsA("ProximityPrompt")
end

local function pickupPrompt()
	local base = myBase()
	return base and base:FindFirstChild("PickUpOresPrompt", true)
end

local function sellPrompt()
	local base = myBase()
	return base and base:FindFirstChild("SellOresPrompt", true)
end

-- Scoped to the Furnace rather than searched from the base root: "PickUpCratesPrompt"
-- (metal, at the furnace) and "PickUpOresPrompt" (raw, at the crate maker) are one word
-- apart, and picking the wrong one sends the loop to the wrong end of the base.
local function furnacePrompt(name)
	local base = myBase()
	local f = base and base:FindFirstChild("Furnace")
	return f and f:FindFirstChild(name, true)
end

-- The furnace is a purchase. The attribute sits on both the Player and the Furnace
-- model, and either saying false is enough -- but neither being readable is NOT a
-- reason to refuse, or a renamed attribute silently disables the whole route.
local function furnaceOwned()
	local base = myBase()
	local f = base and base:FindFirstChild("Furnace")
	if not f then
		return false
	end
	if f:GetAttribute("FurnacePurchased") == false or player:GetAttribute("FurnacePurchased") == false then
		return false
	end
	return true
end

-- These all ship Enabled=false and only the game's own controller turns them on, near
-- you, when it feels like it. Opening the gate is a client-side decision the server
-- never sees, so it is free -- but it has to be undone at teardown or the player is
-- left with prompts the game thinks it is hiding.
local opened = {}
local function openGate(p)
	if opened[p] then
		return
	end
	opened[p] = { p.Enabled, p.RequiresLineOfSight }
	p.Enabled, p.RequiresLineOfSight = true, false
end

local function restoreGates()
	for p, was in pairs(opened) do
		pcall(function()
			p.Enabled, p.RequiresLineOfSight = was[1], was[2]
		end)
	end
	table.clear(opened)
end

-- The prompt's range check measures from the part the prompt hangs off, which on a
-- rig-shaped model is nowhere near the pivot -- so aim at the ancestor BasePart, never
-- at the model.
local function anchorOf(p)
	return p:FindFirstAncestorWhichIsA("BasePart") or (p.Parent and p.Parent:IsA("BasePart") and p.Parent or nil)
end

-- Ground-level writes stick here (probed), so this is a plain CFrame write and a
-- settle. It reports whether we actually arrived, because a hop that silently did not
-- makes every press after it look like a refusal.
-- ponytail: fixed +Z offset. Landed clean on all three stations; if a base skin ever
-- parks you inside a wall, sample a couple of compass directions instead.
local function hop(pos, faceAt)
	local root = hrp()
	if not root then
		return false
	end
	-- Level the aim with our own Y or the character leans back to look up at a prompt
	-- that sits above head height.
	root.CFrame = faceAt and CFrame.lookAt(pos, Vector3.new(faceAt.X, pos.Y, faceAt.Z)) or CFrame.new(pos)
	task.wait(SETTLE)
	local t0 = os.clock()
	while player.GameplayPaused and os.clock() - t0 < 3 do
		task.wait(0.1)
	end
	root = hrp() -- may have respawned out from under us
	return root ~= nil and (root.Position - pos).Magnitude < 15
end

-- Stand where a player would stand: out along the part's OWN front face, looking back
-- at it. A fixed compass offset puts you behind the lever as often as in front of it,
-- which reads as the script standing inside the mechanism -- and the range check does
-- not care which side you approach from, so facing it costs nothing.
local function goTo(prompt, park)
	local a = prompt and anchorOf(prompt)
	if not a then
		return false
	end

	-- Already close enough? Then don't move. Teleporting a player who is stood at the
	-- lever anyway is pure cost: a hop, a SETTLE, and their camera yanked round every
	-- pull. The prompt's own MaxActivationDistance is the honest threshold -- the
	-- client's copy is the value the server started with -- less a stud, because what
	-- the server range-checks is where it thinks you are, not where you are.
	local root = hrp()
	if root and (root.Position - a.Position).Magnitude <= math.max(prompt.MaxActivationDistance - 1, 1) then
		return true
	end

	local dir = a.CFrame.LookVector
	dir = Vector3.new(dir.X, 0, dir.Z) -- a part lying flat fronts at the sky; flatten it
	dir = dir.Magnitude > 0.01 and dir.Unit or Vector3.new(0, 0, 1)
	return hop(a.Position + dir * (park or PARK) + Vector3.new(0, LIFT, 0), a.Position)
end

local function firePress(p)
	if fireproximityprompt then
		fireproximityprompt(p, p.HoldDuration)
	else
		-- Same key, down the real input path. Slower, and it wants you genuinely in
		-- range -- which the hop just saw to.
		p:InputHoldBegin()
		task.wait(p.HoldDuration + 0.1)
		p:InputHoldEnd()
	end
end

-- Three answers, not two. true: the world changed. false: fired for the whole window
-- and it did not, which is a refusal worth counting. nil: there was nothing to fire at,
-- which is a streaming hiccup and must NOT be counted as one.
local function press(prompt, done, timeout)
	if not prompt then
		return nil
	end
	openGate(prompt)
	local t0 = os.clock()
	repeat
		pcall(firePress, prompt)
		task.wait(PRESS_GAP)
		if done() then
			return true
		end
	until os.clock() - t0 > (timeout or CONFIRM)
	return false
end

-- one character, two loops that move it ---------------------------------------
local busy = false
local function claim(fn)
	if busy then
		return false
	end
	busy = true
	local ok, err = pcall(fn)
	busy = false
	if not ok then
		warn("[drill]", err)
	end
	return true
end

-- breadcrumb + watchdog: a farm thread parked in a yield cannot report anything, so
-- the reporting lives on a thread of its own.
local mark, markAt = "idle", os.clock()
local function step(name)
	mark, markAt = name, os.clock()
end

local running = true -- cleared by stopAll, so a re-paste does not stack watchdogs

task.spawn(function()
	local told
	while running do
		task.wait(5)
		if os.clock() - markAt > STUCK_AFTER and told ~= mark then
			told = mark
			warn(("[drill] stuck %ds at: %s"):format(math.floor(os.clock() - markAt), mark))
		end
	end
end)

-- the server's answer ---------------------------------------------------------
-- CarriedCrateCount is a dead field -- it is 0 in every payload the dump caught.
-- CarryingCrates and CrateCount are the two that actually move.
local state = {}
local conns = {}

table.insert(
	conns,
	BaseCrateStateChanged.OnClientEvent:Connect(function(s)
		if type(s) == "table" then
			state = s
		end
	end)
)

-- The push only arrives when something changes, so a script that has just started
-- knows nothing. The game's own CrateClient seeds itself exactly this way.
local function refreshState()
	local base = myBase()
	if not base then
		return false
	end
	local ok, res = pcall(function()
		return BaseCrateAction:InvokeServer(base.Name, "GetState")
	end)
	if ok and type(res) == "table" and res.success and type(res.result) == "table" then
		state = res.result
		return true
	end
	return false
end

-- Your spendable balance. MoneyCents is the exact one -- Money is it rounded, and
-- leaderstats.Money is a StringValue ("$13"), which is for reading, not arithmetic.
-- Returns nil for "could not read it", never 0: failing open to 0 would read as
-- "broke" and silently switch auto buy off forever.
local function money(): number?
	local cents = tonumber(player:GetAttribute("MoneyCents"))
	if cents then
		return cents / 100
	end
	return tonumber(player:GetAttribute("Money"))
end

local function crateCount()
	return tonumber(state.CrateCount) or 0
end

local function carrying()
	return state.CarryingCrates == true
end

-- What is in your arms right now, in dollars. Cents arrive as a STRING (the values run
-- past what a float holds cleanly), and this is the number worth reporting after a
-- sale -- StoredMoney is the crate maker's store, which is zero the moment you sell.
local function carriedValue()
	return (tonumber(state.CarriedValueCents) or 0) / 100
end

-- rarity filter ---------------------------------------------------------------
local wanted = {} -- rarity -> true, read live by the buy handler
local wantedOres = {} -- ore name -> true. ORs with the rarities above, never narrows
-- them: a ticked thing must never be able to reduce what gets bought, or the panel is
-- lying about what it is doing.

-- Every ore the game knows, rarest first and alphabetical within a rarity, so the end
-- of the list you actually care about is together at the top.
local ORE_NAMES = {}
do
	local rank = (meta and meta.RarityRank) or {}
	local entries = {}
	for _, o in ipairs((meta and meta.Ores) or {}) do
		if type(o) == "table" and type(o.name) == "string" and o.name ~= "" then
			table.insert(entries, o)
		end
	end
	table.sort(entries, function(a, b)
		local ra, rb = rank[a.rarity] or 0, rank[b.rarity] or 0
		if ra ~= rb then
			return ra > rb
		end
		return a.name < b.name
	end)
	for _, o in ipairs(entries) do
		table.insert(ORE_NAMES, o.name)
	end
end

-- The multi dropdown hands its callback a list on some WindUI builds and a map on
-- others, and which one depends on the build panel.lua fetched, not on this file.
local function ticked(values)
	local set = {}
	for k, v in pairs(values) do
		if type(v) == "string" then
			set[v] = true -- list form: 1 -> "Legendary"
		elseif v then
			set[k] = true -- map form: "Legendary" -> true
		end
	end
	return set
end
assert(ticked({ "Divine", "Exotic" }).Exotic, "the list form ticks its names")
assert(ticked({ Divine = true }).Divine, "the map form ticks its keys")
assert(not ticked({ Divine = false }).Divine, "an unticked key in the map form stays off")

-- A Mega roll comes back as "Mega Nebula Ore" -- a name that is in no dropdown, because
-- the list is built from t.Ores and the Mega variants are a prefix rather than entries.
-- Ticking "Nebula Ore" has to catch its Mega, which is the one you actually wanted.
local function baseNameOf(oreName): string?
	if not (meta and meta.GetBaseOreName) then
		return nil
	end
	local ok, n = pcall(meta.GetBaseOreName, oreName)
	if ok and type(n) == "string" and n ~= "" and n ~= oreName then
		return n
	end
	return nil
end

local function rarityOf(oreName): string?
	if not (meta and meta.GetOre) then
		return nil
	end
	local ok, entry = pcall(meta.GetOre, oreName)
	if ok and type(entry) == "table" and type(entry.rarity) == "string" then
		return entry.rarity
	end
	return nil
end

-- farm ------------------------------------------------------------------------
-- Loop threads never write to the panel. An executor hands a RESUMED thread back with
-- reduced capability, so the first status write lands and every one after a task.wait
-- throws "lacking capability Plugin" -- the window lives in the hidden GUI, which is
-- the part that needs it. The panel drains this from a Heartbeat instead, which the
-- engine calls with our own identity.
local pending, pendingQuiet = nil, false

-- Something worth a console line: an event, a refusal, a decision.
local function post(msg)
	pending, pendingQuiet = msg, false
end

-- Panel only, never printed. For anything a loop says on every pass -- a countdown, a
-- "still waiting" -- where the panel wants it live but F9 does not want it once a
-- second forever. Console spam is not free: the log grows without bound and the client
-- hitches on it, which reads as the script lagging the game.
local function status(msg)
	pending, pendingQuiet = msg, true
end

-- crates ----------------------------------------------------------------------
local crates = { on = false, gen = 0, min = 1, sold = 0, smelt = false }

-- Pick up, then sell. Split so a run that arrives already carrying (a respawn, a
-- previous run cut off half way) finishes the job instead of standing on a full crate
-- maker pressing at nothing.
local function sellRun()
	-- `fresh` is the whole reason the furnace leg is safe. Ore crates and metal crates
	-- ride in the SAME CarryingCrates/CarriedValueCents state, so a run that starts
	-- already carrying cannot tell which it is holding -- and walking metal back into
	-- the furnace is not something to find out by trying. Only crates this run picked
	-- up go to the furnace; anything inherited goes straight to the seller.
	local fresh = false

	if not carrying() then
		step("crates / pickup")
		local p = pickupPrompt()
		if not goTo(p) then
			return post("could not reach the crate maker")
		end
		local got = press(p, carrying)
		if got == nil then
			return post("crate maker prompt not streamed in yet")
		elseif got == false then
			return post("pickup refused -- crates may have been taken already")
		end
		fresh = true
	end

	if fresh and crates.smelt then
		if not furnaceOwned() then
			post("no furnace on this base -- selling raw")
		else
			step("crates / furnace")
			local place = furnacePrompt("PlaceCratesPrompt")
			if goTo(place) and press(place, function()
				return not carrying()
			end) then
				-- The press loop IS the wait for the smelt: firing at a prompt the
				-- furnace has not armed yet costs nothing, and the moment it arms, the
				-- next fire lands. A fixed sleep would either be too short or waste the
				-- difference on every single load.
				step("crates / metal")
				local pick = furnacePrompt("PickUpCratesPrompt")
				if goTo(pick) and press(pick, carrying, FURNACE_WAIT) then
					post(("smelted -- carrying $%d of metal"):format(carriedValue()))
				else
					post("the furnace took the crates but the metal never came")
					return -- nothing in hand; next pass starts clean rather than
					-- pressing at a seller with empty arms
				end
			else
				post("the furnace would not take the crates -- selling raw")
			end
		end
	end

	step("crates / sell")
	local s = sellPrompt()
	if not goTo(s) then
		return post("could not reach the seller table")
	end
	-- Read the worth BEFORE the press: selling zeroes CarriedValueCents, so asking
	-- afterwards always reports $0 -- which is what the first run of this printed.
	local worth = carriedValue()
	local sold = press(s, function()
		return not carrying()
	end)
	if sold then
		crates.sold += 1
		post(("sold a load for $%d (%d so far)"):format(worth, crates.sold))
	else
		post("the seller table did not take it")
	end
end

local function setCrates(on)
	crates.on = on
	crates.gen += 1
	local mine = crates.gen
	if not on then
		return post("crate hauling off")
	end
	task.spawn(function()
		refreshState()
		while crates.on and crates.gen == mine do
			if carrying() or crateCount() >= crates.min then
				claim(sellRun)
				refreshState()
			else
				step("crates / waiting")
				status(("waiting for crates (%d of %d)"):format(crateCount(), crates.min))
			end
			task.wait(IDLE)
		end
	end)
end

-- auto buy --------------------------------------------------------------------
-- No movement and no claim: this is one FireServer, so it runs flat out alongside
-- whatever the character happens to be doing.
local buyer = { on = false, bought = 0, strikes = 0, until_ = 0, blind = 0 }
-- Declared up here rather than in the tunnels section below, because the purchase
-- handler sets its `dirty` flag and is built before it.
local equipper = { on = false, gems = false, gen = 0, dirty = false }

-- price: the server hands `seedCost` back on the roll event, right beside the ore it
-- rolled. The startup sweep has only the prompt's attributes, so it falls back to the
-- metadata table for the same number.
local function priceOf(oreName, given)
	local n = tonumber(given)
	if n then
		return n
	end
	if meta and meta.GetSeedCost then
		local ok, cost = pcall(meta.GetSeedCost, oreName)
		if ok then
			return tonumber(cost)
		end
	end
	return nil
end

-- The one place the two lists are read. Auto Buy and Auto Roll's stop condition both
-- go through it, so "what counts as a match" cannot drift between the thing that buys
-- an ore and the thing that stops for one.
-- Returns whether it matched, plus the rarity for the message -- rarity is allowed to
-- be nil: a named ore the metadata cannot rank is still an ore you ticked by name.
local function matches(oreName): (boolean, string?)
	if type(oreName) ~= "string" or oreName == "" then
		return false, nil
	end
	local rarity = rarityOf(oreName)
	local base = baseNameOf(oreName)
	local byRarity = rarity ~= nil and wanted[rarity] == true
	local byName = wantedOres[oreName] == true or (base ~= nil and wantedOres[base] == true)
	return byRarity or byName, rarity
end

local function anythingTicked()
	return next(wanted) ~= nil or next(wantedOres) ~= nil
end

local function buy(pedestalName, oreName, seedCost)
	if not buyer.on or os.clock() < buyer.until_ then
		return
	end
	if type(pedestalName) ~= "string" or type(oreName) ~= "string" then
		return
	end
	if oreName == "" then
		return -- an empty pedestal: rolled, nothing on it yet
	end
	local hit, rarity = matches(oreName)
	if not hit then
		return
	end

	-- Do NOT fire a purchase you cannot pay for. The server does not answer that with
	-- an error, it answers it with a Robux prompt -- and on a loop that reopens the
	-- prompt forever. Both halves have to be readable to skip safely: an unknown price
	-- or an unreadable balance means we do not know, and not knowing is a reason to
	-- hold off rather than to gamble a purchase dialog.
	local have, cost = money(), priceOf(oreName, seedCost)
	if not have or not cost then
		buyer.blind += 1
		if buyer.blind <= 1 then
			post("cannot read your balance or the ore's price -- holding off, no purchases")
		end
		return
	end
	buyer.blind = 0
	if have < cost then
		post(("skipping " .. oreName .. " -- $%d, you have $%d"):format(cost, have))
		return
	end

	pcall(function()
		RollerPurchaseEvent:FireServer(pedestalName, oreName)
	end)
	post("buying " .. oreName .. " (" .. (rarity or "unranked") .. ")")
end

table.insert(
	conns,
	RollerPurchaseEvent.OnClientEvent:Connect(function(reply)
		if type(reply) ~= "table" then
			return
		end
		if reply.success == true then
			buyer.bought += 1
			buyer.strikes = 0
			equipper.dirty = true -- a new ore is the only thing that moves "best"
			post(("bought %s (%d total)"):format(tostring(reply.oreName), buyer.bought))
		else
			-- No reason field on the wire, and the usual one is "broke" -- which the
			-- crate loop fixes on its own -- so this waits rather than switching off.
			buyer.strikes += 1
			if buyer.strikes >= BUY_STRIKES then
				buyer.until_ = os.clock() + BUY_BACKOFF
				buyer.strikes = 0
				post(("purchases refused %dx -- pausing auto buy %ds (out of money?)"):format(BUY_STRIKES, BUY_BACKOFF))
			end
		end
	end)
)

-- Whatever is already sat on the pedestals when you switch the toggle on. After that
-- the roll event feeds the buyer directly and nothing here scans anything.
local function sweepPedestals()
	local base = myBase()
	local peds = base and base:FindFirstChild("OrePedestals")
	if not peds then
		return
	end
	for _, ped in ipairs(peds:GetChildren()) do
		local disp = ped:FindFirstChild("LocalRollingOreDisplay")
		local p = disp and disp:FindFirstChildWhichIsA("ProximityPrompt", true)
		if p and disp:GetAttribute("PurchasePromptReady") == true then
			buy(p:GetAttribute("PedestalName"), p:GetAttribute("OreName"))
			task.wait(BUY_GAP)
		end
	end
end

-- What is already sat on the pedestals, looked at but not touched. "Roll until"
-- refuses to start when the thing you are waiting for is already there: the first pull
-- would overwrite it, silently, which is the one outcome the feature exists to prevent.
local function matchAlreadyOnPedestals(): string?
	local base = myBase()
	local peds = base and base:FindFirstChild("OrePedestals")
	if not peds then
		return nil
	end
	for _, ped in ipairs(peds:GetChildren()) do
		local disp = ped:FindFirstChild("LocalRollingOreDisplay")
		local p = disp and disp:FindFirstChildWhichIsA("ProximityPrompt", true)
		if p and disp:GetAttribute("PurchasePromptReady") == true then
			local ore = p:GetAttribute("OreName")
			local hit, rarity = matches(ore)
			if hit then
				return ("%s (%s) on %s"):format(
					tostring(ore),
					rarity or "unranked",
					tostring(p:GetAttribute("PedestalName"))
				)
			end
		end
	end
	return nil
end

-- roll ------------------------------------------------------------------------
-- rollReady is the server's own word for it. The roll event arrives twice per pull:
-- once with rollUnlocked ~= true carrying the results (the roller is busy playing the
-- reveal) and once with rollUnlocked == true when it is free again. Waiting on that
-- beats any interval this script could pick, and it absorbs a cooldown for free.
local roller = { on = false, gen = 0, pulls = 0, strikes = 0 }
local rollReady = true
-- "Roll until": with Auto Buy OFF, the same two lists stop the roller instead of
-- buying from it. Set by the roll event, read and cleared by the loop -- the handler
-- must not switch the toggle off itself, because it runs on the remote's thread and
-- the panel lives in the hidden GUI.
local stopOn = nil
local rollToggle -- assigned by the panel; the loop switches it off when it gives up

table.insert(
	conns,
	RollerRollEvent.OnClientEvent:Connect(function(payload)
		if type(payload) ~= "table" then
			return
		end
		local base = myBase()
		if base and payload.baseName ~= base.Name then
			return -- someone else's roller
		end
		if payload.rollUnlocked == true then
			rollReady = true
			return
		end
		rollReady = false
		-- One pull rolls every pedestal, and the server names each one it filled.
		task.spawn(function()
			for _, r in ipairs(payload.results or {}) do
				if buyer.on then
					buy(r.pedestalName, r.oreName, r.seedCost)
					task.wait(BUY_GAP)
				elseif roller.on and anythingTicked() and not stopOn then
					-- Auto Buy is off, so a match is not something to purchase, it is
					-- something to stop for -- and it sits on its pedestal until the
					-- next pull, which is the pull this prevents.
					local hit, rarity = matches(r.oreName)
					if hit then
						stopOn = ("%s (%s) on %s"):format(
							tostring(r.oreName),
							rarity or "unranked",
							tostring(r.pedestalName)
						)
					end
				end
			end
		end)
	end)
)

local function pullLever()
	step("roll / travel")
	local p = leverPrompt()
	if not goTo(p, ROLL_PARK) then
		return post("could not reach the lever")
	end

	step("roll / press")
	-- The confirm is the roller going BUSY, not the roll finishing: that is the first
	-- thing the server says back, and waiting for the reveal instead would hold the
	-- character hostage through the whole cutscene.
	local pulled = press(p, function()
		return not rollReady
	end)
	if pulled == nil then
		return post("lever prompt not streamed in yet")
	elseif pulled == false then
		roller.strikes += 1
		post(("lever ignored (%d/%d)"):format(roller.strikes, ROLL_STRIKES))
		return
	end
	roller.strikes = 0
	roller.pulls += 1
	post(("pulled the lever (%d)"):format(roller.pulls))
end

local function setRoll(on)
	roller.on = on
	roller.gen += 1
	local mine = roller.gen
	if not on then
		return post("auto roll off")
	end
	roller.strikes = 0
	stopOn = nil

	-- Auto Buy off with something ticked means "roll until one of these shows up". If
	-- one already has, starting would destroy it on the first pull.
	if not buyer.on and anythingTicked() then
		local already = matchAlreadyOnPedestals()
		if already then
			roller.on = false
			pcall(function()
				rollToggle:Set(false, false)
			end)
			return post("not rolling -- " .. already .. " is already sat there")
		end
	end

	task.spawn(function()
		while roller.on and roller.gen == mine do
			-- Checked before the pull, never after: the ore we stopped for is sat on a
			-- pedestal and the next pull is what would overwrite it.
			if stopOn then
				local what = stopOn
				stopOn = nil
				if roller.gen == mine then
					roller.on = false
					pcall(function()
						rollToggle:Set(false, false)
					end)
				end
				post("stopped rolling: " .. what)
				break
			end

			if roller.strikes >= ROLL_STRIKES then
				post("the lever is not answering -- auto roll stopped")
				if roller.gen == mine then -- only this generation may flip the switch
					roller.on = false
					-- and the switch has to LOOK off too: a lit toggle over a dead
					-- loop is the bug report that never gets filed. pcall'd because
					-- this is a resumed thread writing to the hidden GUI.
					pcall(function()
						rollToggle:Set(false, false)
					end)
				end
				break
			end
			if rollReady then
				claim(pullLever)
			else
				-- The reveal is playing. The character is free -- the claim was
				-- released the moment the roller went busy -- so the crate loop can
				-- have it while we wait.
				step("roll / waiting for the reveal")
				local t0 = os.clock()
				while not rollReady and roller.on and roller.gen == mine and os.clock() - t0 < ROLL_WAIT do
					task.wait(0.2)
				end
				if not rollReady then
					rollReady = true -- the unlock never came; try a pull anyway
				end
			end
			task.wait(0.2)
		end
	end)
end

-- tunnels ---------------------------------------------------------------------
-- "EquipBest" is the game's own command: the server picks the best ore you own for
-- that tunnel, so there is nothing to rank here and nothing to get wrong. No movement
-- and no prompts, which means no claim -- this runs flat out beside everything else.

-- pcall does NOT bound a yield. InvokeServer has no timeout, so one handler that
-- errors or never returns parks this thread forever -- and a parked sweep looks
-- exactly like a finished one: no error, no log line, toggle still lit. There is
-- nothing to catch, so stop waiting instead. The abandoned thread is harmless.
local function callTimed(fn, timeout)
	local done, ok = false, false
	task.spawn(function()
		ok = pcall(fn)
		done = true
	end)
	local t0 = os.clock()
	while not done and os.clock() - t0 < timeout do
		task.wait(0.05)
	end
	return done and ok
end

-- Both commands take (base, 1, "Tunnel1", cmd) and the literals are VESTIGIAL: the
-- game's own button hardcodes floor 1 / Tunnel1 and the server does the whole base,
-- handing back result.equipped -- a list of every tunnel it touched. So this is one
-- call, not one per tunnel.
local function tunnelCall(cmd)
	local base = myBase()
	if not base then
		return nil
	end
	local reply
	local ok = callTimed(function()
		reply = BaseBuildTunnelAction:InvokeServer(base.Name, 1, "Tunnel1", cmd)
	end, EQUIP_TIMEOUT)
	if not ok or type(reply) ~= "table" then
		return nil
	end
	return reply
end

local function equipBest()
	-- The game's own client refuses before the tutorial is done, and the server will
	-- too; checking here turns a silent refusal into a line you can read.
	if player:GetAttribute("TutorialComplete") ~= true then
		return post("equip best: the game wants the tutorial finished first")
	end
	local reply = tunnelCall("EquipBest")
	if not reply then
		return post("equip best: no answer from the server")
	end
	if reply.success ~= true then
		return post("equip best refused: " .. tostring(reply.result))
	end
	local list = type(reply.result) == "table" and reply.result.equipped or nil
	post(("equipped best ore in %d tunnels"):format(type(list) == "table" and #list or 0))
end

-- Gems are spent, so this reads the count first -- exactly as the game's own button
-- does, which hides itself at zero rather than firing. The reply carries what is left,
-- so the loop can stop asking once the bag is empty instead of calling forever.
local function applyGems()
	local have = tonumber(player:GetAttribute("GrowthGemInventoryCount")) or 0
	if have <= 0 then
		return false -- nothing to spend; not an error, just nothing to do
	end
	local reply = tunnelCall("ApplyBestGrowthGems")
	if not reply then
		post("apply gems: no answer from the server")
		return false
	end
	if reply.success ~= true then
		post("apply gems refused: " .. tostring(reply.result))
		return false
	end
	local left = type(reply.result) == "table" and tonumber(reply.result.remainingGemCount) or nil
	post(("applied growth gems (%s left)"):format(left and tostring(left) or "?"))
	return true
end

-- One loop for both, because they are two calls against the same base and the order
-- between them matters: equip the ore FIRST, then gem it. Gems boost whatever is
-- currently in the tunnel, so applying them before the swap boosts the ore that is
-- about to be replaced.
local function runTunnels()
	equipper.gen += 1
	local mine = equipper.gen
	if not (equipper.on or equipper.gems) then
		return
	end
	task.spawn(function()
		local function alive()
			return (equipper.on or equipper.gems) and equipper.gen == mine
		end
		while alive() do
			equipper.dirty = false
			if equipper.on then
				step("tunnels / equip best")
				equipBest()
			end
			if equipper.gems and alive() then
				step("tunnels / gems")
				applyGems()
			end
			-- Wake early on a purchase rather than sitting out the rest of the timer:
			-- the ore you just bought is the only thing that moves "best".
			step("tunnels / waiting")
			local t0 = os.clock()
			while alive() and not equipper.dirty and os.clock() - t0 < EQUIP_EVERY do
				task.wait(0.5)
			end
		end
	end)
end

-- gui ------------------------------------------------------------------------
-- Topbar, icon, bubble, live game name and the shade all live in panel.lua, so a
-- restyle is one file and not thirty. Fetched here rather than installed by the loader,
-- so this file still pastes and runs on its own.
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()

local Window, WindUI = panel({
	game = "Drill Ores", -- fallback until the live name lands
	folder = "DrillOres", -- unchanged: renaming it orphans configs already saved in-game
	size = UDim2.fromOffset(460, 440),
	key = KEY_TOGGLE,
})
if not Window then
	return -- panel.lua already said why
end

local Tab = Window:Tab({ Title = "主功能", Icon = "solar:home-2-bold" })

-- Rolling and buying share a card because they are one feature with two halves: the
-- lever fills the pedestals, the filter decides what comes off them. Splitting them
-- put the rarity list a card away from the toggle it governs.
local Roll =
	Tab:Section({ Title = "抽取器", Icon = "solar:dice-bold", Box = true, BoxBorder = true, Opened = true })
local Crate = Tab:Section({ Title = "箱子", Icon = "solar:box-bold", Box = true, BoxBorder = true, Opened = true })
local Tunnel =
	Tab:Section({ Title = "隧道", Icon = "solar:pickaxe-bold", Box = true, BoxBorder = true, Opened = true })

rollToggle = Roll:Toggle({
	Title = "自动抽取",
	Desc = "Pulls the lever on repeat. With Auto Buy off, stops on the first ticked match.",
	Value = false,
	Callback = setRoll,
})

local buyToggle
buyToggle = Roll:Toggle({
	Title = "自动购买",
	Desc = "Buys the rolled ores whose rarity you ticked, if you can afford them",
	Value = false,
	Callback = function(v)
		if v and not anythingTicked() then
			-- An empty set filters everything out, which reads on-screen exactly like
			-- a broken toggle. Refuse, and say so AFTER the Set -- the off branch runs
			-- a frame later and would otherwise overwrite the reason.
			pcall(function()
				buyToggle:Set(false, false)
			end)
			buyer.on = false
			return post("tick a rarity or a named ore first")
		end
		buyer.on = v
		if v then
			buyer.strikes, buyer.until_, buyer.blind = 0, 0, 0
			post("auto buy on")
			task.spawn(sweepPedestals) -- whatever is already sat on the pedestals
		else
			post("auto buy off")
		end
	end,
})

-- table.clear, never `= {}`: the buy handler holds both sets as upvalues, so replacing
-- one leaves it reading the copy nobody ticks any more.
local function retick(into, values)
	local set = ticked(values)
	table.clear(into)
	for k in pairs(set) do
		into[k] = true
	end
end

local rarityDrop = Roll:Dropdown({
	Title = "要购买的稀有度",
	Desc = "Anything unticked is left on its pedestal and overwritten by the next pull",
	Values = RARITIES,
	Value = {},
	Multi = true,
	AllowNone = true,
	Callback = function(values)
		retick(wanted, values)
	end,
})

local oreDrop = Roll:Dropdown({
	Title = "要购买的矿石",
	Desc = "Named ores, bought whatever their rarity. Adds to the rarities above.",
	Values = ORE_NAMES,
	Value = {},
	Multi = true,
	AllowNone = true,
	-- WindUI defaults this off, and 160-odd names without one is a scroll, not a picker
	SearchBarEnabled = true,
	Callback = function(values)
		retick(wantedOres, values)
	end,
})

-- One button rather than two: empty means "tick everything", anything else means
-- "clear it", so the next press always undoes the last. :Select() writes the ticks and
-- redraws but fires nothing, which is why the set is updated by hand alongside it.
Roll:Button({
	Title = "全选 / 全不选稀有度",
	Desc = "Tick every rarity, or clear them",
	Callback = function()
		local picked = next(wanted) == nil and RARITIES or {}
		pcall(function()
			rarityDrop:Select(picked)
		end)
		retick(wanted, picked)
		post(next(wanted) == nil and "no rarities ticked" or ("buying %d rarities"):format(#RARITIES))
	end,
})

-- No "all ores" counterpart: ticking all 160-odd is what the rarity list already does,
-- and unpicking them one at a time is the thing worth a button.
Roll:Button({
	Title = "清除矿石",
	Desc = "Unticks the named ores, leaving the rarities alone",
	Callback = function()
		pcall(function()
			oreDrop:Select({})
		end)
		table.clear(wantedOres)
		post("named ores cleared")
	end,
})

Crate:Toggle({
	Title = "自动出售箱子",
	Desc = "Hops to the crate maker, picks up everything waiting, hops to the seller",
	Value = false,
	Callback = setCrates,
})

Crate:Toggle({
	Title = "送入熔炉",
	Desc = "Smelt each load into metal crates before selling. Falls back to raw if it can't.",
	Value = false,
	Callback = function(v)
		crates.smelt = v
		if v and not furnaceOwned() then
			post("furnace route on -- but this base has no furnace yet, so loads sell raw")
		else
			post(v and "furnace route on" or "selling raw")
		end
	end,
})

Crate:Input({
	Title = "出售于",
	Desc = "Crates waiting before a round trip is worth making",
	Value = tostring(crates.min),
	Placeholder = "1",
	Callback = function(text)
		local n = tonumber((text or ""):match("%d+"))
		if n and n > 0 then
			crates.min = n
			post(("selling once %d crates are waiting"):format(n))
		end
	end,
})

Tunnel:Toggle({
	Title = "自动装备最佳矿石",
	Desc = "The game's own EquipBest, base-wide. Re-runs on a timer and on each buy.",
	Value = false,
	Callback = function(v)
		equipper.on = v
		runTunnels()
		post(v and "auto equip on" or "auto equip off")
	end,
})

Tunnel:Toggle({
	Title = "自动使用成长宝石",
	Desc = "Spends growth gems on the equipped ore. Skips itself when you have none left.",
	Value = false,
	Callback = function(v)
		equipper.gems = v
		runTunnels()
		if v then
			local have = tonumber(player:GetAttribute("GrowthGemInventoryCount")) or 0
			post(have > 0 and ("auto gems on (%d in the bag)"):format(have) or "auto gems on -- but you have none")
		else
			post("auto gems off")
		end
	end,
})

local line = Tab:Paragraph({ Title = "状态", Desc = "idle" })

-- Drains whatever a loop thread last left. pcall'd anyway: if even this cannot write
-- the panel, the run carries on with the status going nowhere rather than taking the
-- loop down with it. Held in an upvalue and disconnected by stopAll -- it outlives
-- Window:Destroy otherwise, re-pcalling into a destroyed row every frame.
local drain
local lastPrinted
drain = RunService.Heartbeat:Connect(function()
	if pending == nil then
		return
	end
	local msg, quiet = pending, pendingQuiet
	pending = nil
	pcall(function()
		line:SetDesc(msg)
	end)
	-- Belt and braces on top of status(): even a post() that repeats itself only
	-- reaches the console once.
	if not quiet and msg ~= lastPrinted then
		lastPrinted = msg
		print("[drill]", msg)
	end
end)

refreshState()
post(("ready -- %d crates waiting, $%s banked"):format(crateCount(), tostring(state.StoredMoney or "?")))

-- close ----------------------------------------------------------------------
local function stopAll()
	running = false
	crates.on, roller.on, buyer.on = false, false, false
	equipper.on, equipper.gems = false, false
	crates.gen += 1
	roller.gen += 1
	equipper.gen += 1
	-- The prompts are the game's to hide; leaving them forced on strands the player
	-- with a crate maker that offers to be picked up from across the room.
	restoreGates()
	for _, c in ipairs(conns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	table.clear(conns)
	pcall(function()
		drain:Disconnect()
	end)
end

Window:OnDestroy(function()
	stopAll()
	getgenv().drillOresStop = nil
end)

getgenv().drillOresStop = function()
	stopAll()
	pcall(function()
		Window:Destroy()
	end)
	getgenv().drillOresStop = nil
end
