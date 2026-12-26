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

--[[ Drop a Fruit -- sell fruit, bank coins, roll + buy, upgrade, rebirth, all by remote (82132121666307)

     FRUIT   : every fruit your trees drop goes straight into the hole: FruitController's SendToHole, the
               same call a click on a fruit makes. Nothing is carried and you never move. Probed: a backlog of
               47 cleared in one pass. The steady rate is whatever your trees drop.
     COINS   : every coin of yours is collected through the game's own Coin:Collect (Replica "Collect").
               Probed +4.5 for 3 coins from where you stand.
     ROLL    : pulls the lever the moment the server's cooldown (5s / rollSpeed) is up. The result lands at
               once, so the 5s animation is never waited on. Extra pulls are dropped silently (probed).
     BUY     : buys the best slot of a roll whose rarity (and mutation, if any ticked) you picked, when you
               can pay and the backpack has room. plot.roll.buy(slot), accepted from 23 studs (probed).
               A tree your next rebirth asks for (a Lemon for rebirth 2) is bought whatever the filters say.
     EQUIP   : entity.equipBest after every buy and every 30s (probed: swapped Garlic for Cabbage).
     SELL    : when the backpack is full, sells the lowest-value unplaced tree of a ticked rarity, never one
               a rebirth still asks for (entity.sell, probed).
     UPGRADE : buys the cheapest affordable upgrade-tree node, same filter as the game's own counter (probed).
     LEVEL   : levels placed trees with the Upgrade tool, cheapest first (entity.upgrade, probed).
     REBIRTH : rebirth.perform when RebirthUtil.canRebirth says yes (coins + required trees). Not probed:
               the first one needs 50K and a Lemon.
     CRYSTALS: rebirth upgrades (Crystals), cheapest first among the ticked ones (rebirth.upgrade, probed with
               rollLuck). Each one has a rebirth requirement; canPurchase checks it.
     REWARDS : daily, playtime (claimed 1-7 live), index milestones, offline, and every code in the game's
               config (UPDATE1 probed: +675 and a luck boost). Two early playtime fires were silent; the live
               run's claims all landed, cause not pinned down.
     STARS   : during Starfall, weather.collectStar(id) for every star nobody has taken. Not probed: the
               client range-checks 5 studs, the server may too.

     Probed and dead: plot.autoRoll (the game's own auto roller) needs the autoRollMachine rebirth upgrade
     and stops at the first match without buying, so the own roller beats it.
     Movement: nothing here moves the character. The dossier rates teleports KICK-WEIGHTED; no hop was tried.

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().dropFruitStop() ]]

-- config ---------------------------------------------------------------------
local FRUIT_EVERY = 0.25 -- sweep for fruit to send; SendToHole throttles itself to 0.5s per fruit
local COIN_EVERY = 0.25 -- sweep for coins to collect
local ROLL_TICK = 0.15 -- the roll loop's beat; the pull itself waits for the server's cooldown
local ROLL_SLACK = 0.15 -- pull this long after the cooldown ends (clock skew); raise if pulls get dropped
local ROLL_RETRY = 1 -- no new result this long after a pull = dropped, pull again
local BUY_CONFIRM = 2 -- a bought tree must show up in the inventory inside this
local EQUIP_EVERY = 30 -- equip best this often even with nothing bought
local UPGRADE_EVERY = 1 -- upgrade tree, tree levels, crystals, rebirth: one look this often
local UPGRADE_BACKOFF = 10 -- a purchase the server did not take is not retried for this long
local SELL_EVERY = 2
local REWARD_EVERY = 30
local STAR_EVERY = 0.5
local WATCHDOG = 30 -- a loop whose step mark stops moving this long is reported

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().dropFruitStop then
	getgenv().dropFruitStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[dropfruit]", ...)
end

local seen = {}
local function first(name, ...)
	if not seen[name] then
		seen[name] = true
		log("first", name, ...)
	end
end

-- The strip is drained from a Heartbeat (our own identity); a loop thread writing to the window
-- throws "lacking capability Plugin" after its first task.wait.
local note, lastSaid = "idle", nil
local function say(msg)
	note = msg
	if msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

-- game -----------------------------------------------------------------------
local Shared = ReplicatedStorage:WaitForChild("Shared", 15)
local ok, R, C, PDC, FC, CC, RC, UU, RU, EU, IU, IRU, Enums =pcall(function()
	local Ctl, Util = Shared.Client.Controllers, Shared.Modules.Game.Util
	return require(Shared.Remotes),
		require(Shared.Config),
		require(Ctl.Player.PlayerDataController),
		require(Ctl.Game.FruitController),
		require(Ctl.Game.CoinController),
		require(Shared.Modules.Replica.ReplicaController),
		require(Util.UpgradeUtil),
		require(Util.RebirthUtil),
		require(Util.EntityUtil),
		require(Util.InventoryUtil),
		require(Util.IndexRewardUtil),
		require(Shared.Enums)
end)
if not ok then
	warn("[dropfruit] the game's modules did not load:", R)
	return
end

local function data()
	local rep = PDC:GetReplica()
	return rep and rep.Data
end

local function now()
	return workspace:GetServerTimeNow()
end

local SUFFIX = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }
local function fmt(n)
	local i = 1
	while n >= 1000 and i < #SUFFIX do
		n /= 1000
		i += 1
	end
	return ("%.3g"):format(n) .. SUFFIX[i]
end
assert(fmt(25000) == "25K" and fmt(1500) == "1.5K" and fmt(100) == "100", "fmt")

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
assert(ticked({ "a" }).a and ticked({ a = true }).a and not ticked({ a = false }).a, "ticked reads both shapes")

local function rarityIndex(name)
	local e = C.Entities[name]
	local r = e and C.Rarities[e.Rarity]
	return r and r.Index or 0
end

local function sortedKeys(t, by)
	local out = {}
	for k in pairs(t) do
		out[#out + 1] = k
	end
	table.sort(out, by or function(a, b)
		return a < b
	end)
	return out
end

local RARITIES = sortedKeys(C.Rarities, function(a, b)
	return C.Rarities[a].Index < C.Rarities[b].Index
end)
local MUTATIONS = {}
for _, name in ipairs(sortedKeys(C.Mutations, function(a, b)
	return (C.Mutations[a].Index or 0) < (C.Mutations[b].Index or 0)
end)) do
	if not C.Mutations[name].Hidden then
		MUTATIONS[#MUTATIONS + 1] = name
	end
end

local stats = { fruit = 0, coins = 0, pulls = 0, bought = 0, sold = 0, upgrades = 0, levels = 0, rebirths = 0, crystals = 0, stars = 0 }

-- breadcrumbs: every loop marks its step, a watchdog names the one that stopped moving
local marks = {}
local function step(loop, what)
	marks[loop] = { what, os.clock() }
end

-- loops ----------------------------------------------------------------------
-- One generation counter per toggle: off-then-on inside one interval must not leave the old thread alive.
local loops = {}
local function makeLoop(name, every, pass)
	local L = { on = false, gen = 0 }
	function L.set(state)
		L.on = state
		L.gen += 1
		if not state then
			marks[name] = nil
			return
		end
		local mine = L.gen
		task.spawn(function()
			while L.on and L.gen == mine do
				step(name, "pass")
				local okPass, err = pcall(pass, function()
					return L.on and L.gen == mine
				end)
				if not okPass then
					warn("[dropfruit]", name, "pass threw:", err)
				end
				task.wait(every)
			end
		end)
	end
	loops[name] = L
	return L
end

-- fruit ----------------------------------------------------------------------
makeLoop("fruit", FRUIT_EVERY, function()
	for _, f in ipairs(FC:GetGrabbable()) do
		f:SendToHole()
		stats.fruit += 1
	end
end)

-- coins ----------------------------------------------------------------------
makeLoop("coins", COIN_EVERY, function()
	for _, c in ipairs(CC:GetCollectable()) do
		c:Collect()
		stats.coins += 1
	end
end)

-- roll + buy -----------------------------------------------------------------
local rarityOn, mutOn = {}, {}
local lastRollTime, lastResultId, lastPull, judged = 0, nil, 0, nil

local function rollCooldown(d)
	local speed = UU.getValue("rollSpeed", d.Upgrades, d.RebirthUpgrades)
	return C.Roll.Animation.Time / ((speed and speed > 0) and speed or 1)
end

local function invCount(d)
	local n = 0
	for _ in pairs(d.Inventory.List) do
		n += 1
	end
	return n
end

-- best slot of a result that passes the filters and that we can pay for; nil, reason otherwise
local function pickSlot(d, res)
	local anyMut = next(mutOn) ~= nil
	local missing = {} -- trees the next rebirth asks for: bought whatever the filters say
	for _, m in ipairs(RU.getMissingEntities(d) or {}) do
		missing[m.Name] = true
	end
	local best, bestKey, why = nil, nil, "no ticked rarity"
	for slot, name in ipairs(res.Entities) do
		local e = C.Entities[name]
		local mut = res.Mutations[slot]
		if e and (missing[name] or rarityOn[e.Rarity] and (not anyMut or mutOn[mut])) then
			local cost = EU.getCost(name, mut)
			if (d.Stats[cost.Type] or 0) < cost.Amount then
				why = ("can't pay %s for %s"):format(fmt(cost.Amount), name)
			else
				local key = rarityIndex(name) * 1e6 + EU.getValue(name, 1, mut)
				if not bestKey or key > bestKey then
					best, bestKey = slot, key
				end
			end
		end
	end
	return best, why
end

local buyLoop, rollLoop -- the roll loop judges the result itself when Buy is on

local function judge(d, res)
	if judged == res.Id then
		return
	end
	if IU.isBackpackFull(d) then
		return "backpack full", true -- not judged: retried once Sell makes room
	end
	judged = res.Id
	local slot, why = pickSlot(d, res)
	if not slot then
		return why
	end
	local name, mut = res.Entities[slot], res.Mutations[slot]
	local before = invCount(d)
	step("roll", "buy " .. name)
	R.plot.roll.buy:fire(slot)
	local t0 = os.clock()
	while invCount(d) <= before and os.clock() - t0 < BUY_CONFIRM do
		task.wait()
	end
	if invCount(d) > before then
		stats.bought += 1
		first("buy", name, mut)
		say(("bought %s %s (%s)"):format(mut, name, C.Entities[name].Rarity))
		if loops.equip.on then
			R.entity.equipBest:fire()
		end
	else
		warn("[dropfruit] buy not confirmed:", name, mut, "slot", slot, "coin", d.Stats.Coin)
	end
	return nil
end

local function rollPass()
	local d = data()
	if not d then
		return
	end
	local res = d.Roll and d.Roll.Result
	if res and res.Id and res.Id ~= lastResultId then
		lastResultId, lastRollTime = res.Id, res.Time
	end
	if buyLoop.on and res and res.Id then
		local why, hold = judge(d, res)
		if why then
			say("roll: " .. why)
		end
		if hold then
			return -- a full bag would throw good rolls away; wait for Sell or for you
		end
	end
	if not rollLoop.on then
		return
	end
	local ready = now() >= lastRollTime + rollCooldown(d) + ROLL_SLACK
	-- a pull that produced nothing is retried after ROLL_RETRY, so a skewed clock can't park the loop
	if (ready or os.clock() - lastPull > rollCooldown(d) + ROLL_RETRY) and os.clock() - lastPull > ROLL_RETRY then
		step("roll", "pull")
		lastPull = os.clock()
		R.plot.roll.pull:fire()
		stats.pulls += 1
	end
end
rollLoop = makeLoop("roll", ROLL_TICK, rollPass)
buyLoop = makeLoop("buy", ROLL_TICK, function()
	if not rollLoop.on then
		rollPass() -- Buy alone judges the rolls you pull by hand
	end
end)

-- equip ----------------------------------------------------------------------
makeLoop("equip", EQUIP_EVERY, function()
	R.entity.equipBest:fire()
end)

-- sell junk ------------------------------------------------------------------
local sellOn = {}
makeLoop("sell", SELL_EVERY, function()
	local d = data()
	if not (d and IU.isBackpackFull(d)) then
		return
	end
	local need = RU.getRequiredEntityCounts(d.Stats.Rebirth) or {}
	local worst, worstVal
	for id, e in pairs(d.Inventory.List) do
		local cfg = C.Entities[e.Name]
		if not e.Placed and cfg and sellOn[cfg.Rarity] and not need[e.Name] then
			local v = EU.getValue(e.Name, e.Level, e.Mutation)
			if not worstVal or v < worstVal then
				worst, worstVal = id, v
			end
		end
	end
	if not worst then
		say("bag full, nothing of a ticked rarity to sell")
		return
	end
	local e = d.Inventory.List[worst]
	step("sell", "sell " .. e.Name)
	R.entity.sell:fire({ worst })
	task.wait(1)
	if not d.Inventory.List[worst] then
		stats.sold += 1
		say(("sold %s %s (bag was full)"):format(e.Mutation, e.Name))
	end
end)

-- upgrades -------------------------------------------------------------------
local refused = {} -- id -> os.clock() before which it is not retried
local function tryBuy(key, fire, done)
	if (refused[key] or 0) > os.clock() then
		return false
	end
	fire()
	local t0 = os.clock()
	while not done() and os.clock() - t0 < 1.5 do
		task.wait()
	end
	if done() then
		return true
	end
	refused[key] = os.clock() + UPGRADE_BACKOFF
	first("refused " .. key, "backing off", UPGRADE_BACKOFF)
	return false
end

-- the game's own affordable-node filter (UpgradeUtil.getAffordableUpgradeCount)
local function treeCandidates(d)
	local out = {}
	for _, n in pairs(C.Upgrade.Tree) do
		if not n.IsAnchor and not n.IsOpener and not d.Upgrades[n.Id] and n.Cost then
			local open = (n.Dependency == nil and n.Side == Enums.Upgrade.Side.Origin)
				or UU.getDistanceFromOwned(n.Id, d.Upgrades) <= 1
			if open and (d.Stats[n.Cost.Type] or 0) >= n.Cost.Amount then
				out[#out + 1] = n
			end
		end
	end
	table.sort(out, function(a, b)
		return a.Cost.Amount < b.Cost.Amount
	end)
	return out
end

makeLoop("upgrade", UPGRADE_EVERY, function(alive)
	local d = data()
	for _, n in ipairs(treeCandidates(d)) do
		if not alive() then
			return
		end
		step("upgrade", "tree " .. n.Id)
		if
			tryBuy("tree " .. n.Id, function()
				R.upgrade:fire(n.Id)
			end, function()
				return d.Upgrades[n.Id] ~= nil
			end)
		then
			stats.upgrades += 1
			say(("upgrade %s (%s)"):format(n.Id, fmt(n.Cost.Amount)))
			return -- re-read prices next pass
		end
	end
end)

makeLoop("level", UPGRADE_EVERY, function()
	local d = data()
	if not d.Upgrades.upgradeTool then
		say("level: needs the Upgrade tool (upgrade tree, 250)")
		return
	end
	local max = EU.getMaxLevel(d.Upgrades, d.RebirthUpgrades)
	local free = EU.hasFreeUpgrade(d)
	local best, bestCost
	for id, e in pairs(d.Inventory.List) do
		if e.Placed and e.Level < max then
			local cost = EU.getUpgradeCost(e.Name, e.Level, e.Mutation)
			if (free or (d.Stats[cost.Type] or 0) >= cost.Amount) and (not bestCost or cost.Amount < bestCost) then
				best, bestCost = id, cost.Amount
			end
		end
	end
	if not best then
		return
	end
	local e = d.Inventory.List[best]
	local lvl = e.Level
	step("level", "level " .. e.Name)
	if
		tryBuy("level " .. best, function()
			R.entity.upgrade:fire(best)
		end, function()
			return d.Inventory.List[best] == nil or d.Inventory.List[best].Level > lvl
		end)
	then
		stats.levels += 1
		say(("levelled %s to %d (%s)"):format(e.Name, lvl + 1, free and "free" or fmt(bestCost)))
	end
end)

local crystalOn = {}
makeLoop("crystals", UPGRADE_EVERY, function()
	local d = data()
	local best, bestCost
	for id in pairs(crystalOn) do
		if RU.Upgrade.canPurchase(d, id) then
			local nxt = RU.Upgrade.getNextLevel(id, d.RebirthUpgrades)
			if nxt and (not bestCost or nxt.Cost.Amount < bestCost) then
				best, bestCost = id, nxt.Cost.Amount
			end
		end
	end
	if not best then
		return
	end
	local lvl = d.RebirthUpgrades[best] or 0
	step("crystals", "crystal " .. best)
	if
		tryBuy("crystal " .. best, function()
			R.rebirth.upgrade:fire(best)
		end, function()
			return (d.RebirthUpgrades[best] or 0) > lvl
		end)
	then
		stats.crystals += 1
		say(("rebirth upgrade %s -> %d (%d crystals)"):format(best, lvl + 1, bestCost))
	end
end)

makeLoop("rebirth", UPGRADE_EVERY, function()
	local d = data()
	if not RU.canRebirth(d) then
		return
	end
	local before = d.Stats.Rebirth
	step("rebirth", "perform")
	if
		tryBuy("rebirth", function()
			R.rebirth.perform:fire()
		end, function()
			local nd = data()
			return nd and nd.Stats.Rebirth > before
		end)
	then
		stats.rebirths += 1
		say(("rebirth %d -> %d"):format(before, data().Stats.Rebirth))
	end
end)

-- rewards --------------------------------------------------------------------
local triedCodes = {} -- one try per code per run; an expired code is refused for good
makeLoop("rewards", REWARD_EVERY, function()
	local d = data()
	local rw = d.Rewards
	if rw.Daily and now() - (rw.Daily.LastClaim or 0) >= C.Rewards.Daily.Time.Reset then
		R.reward.daily:fire()
		first("daily")
	end
	if d.Tutorial.Completed and rw.Playtime and rw.Playtime.Start > 0 then
		local played = now() - rw.Playtime.Start
		for i, p in ipairs(C.Rewards.Playtime) do
			if p.Time <= played and not rw.Playtime.Claimed[tostring(i)] then
				R.reward.playtime:fire(i)
				first("playtime", i)
				break
			end
		end
	end
	for mut, cfg in pairs(C.Mutations) do
		if not cfg.Hidden then
			for _, goal in ipairs(IRU.getGoals(mut)) do
				if IRU.isReady(d, goal) then
					R.reward.index:fire(goal.Key)
					first("index", goal.Key)
				end
			end
		end
	end
	for code in pairs(C.Codes.List) do
		if not d.RedeemedCodes[code] and not triedCodes[code] then
			triedCodes[code] = true
			task.spawn(function()
				local okReq, good, msg = pcall(function()
					return R.code.redeem:request(code):expect()
				end)
				log("code", code, okReq and good, msg)
			end)
			task.wait(C.Codes.Cooldown + 0.2)
		end
	end
	R.offline.claim:fire()
end)

-- stars ----------------------------------------------------------------------
makeLoop("stars", STAR_EVERY, function()
	for _, rep in pairs(RC._replicas) do
		if rep.Class == "Weather" and type(rep.Data.Stars) == "table" then
			for id, star in pairs(rep.Data.Stars) do
				if type(star) == "table" and not star.Collector then
					R.weather.collectStar:fire(id)
					stats.stars += 1
					first("star", id)
				end
			end
		end
	end
end)

-- watchdog -------------------------------------------------------------------
local watching = true
task.spawn(function()
	while watching do
		task.wait(5)
		for name, m in pairs(marks) do
			if loops[name] and loops[name].on and os.clock() - m[2] > WATCHDOG then
				warn(("[dropfruit] %s stuck %ds at: %s"):format(name, os.clock() - m[2], m[1]))
				m[2] = os.clock()
			end
		end
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Drop a Fruit", statusBar = true })
if not Window then
	watching = false
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "apple")
local Farm = Tab:AddLeftGroupbox("Farm", "apple")
local Roll = Tab:AddLeftGroupbox("Roll", "dices")
local Up = Tab:AddRightGroupbox("Upgrades", "trending-up")
local Misc = Tab:AddRightGroupbox("Extras", "gift")

local function toggle(box, idx, text, tip, loopName)
	return box:AddToggle(idx, {
		Text = text,
		Tooltip = tip,
		Default = false,
		Callback = function(state)
			loops[loopName].set(state)
		end,
	})
end

toggle(Farm, "Fruit", "Auto Sell Fruit", "Sends every fruit your trees drop into the hole, from wherever you stand", "fruit")
toggle(Farm, "Coins", "Auto Collect Coins", "Collects every coin of yours, from wherever you stand", "coins")
toggle(Farm, "Equip", "Auto Equip Best", "Equip Best after every buy and every 30s", "equip")
toggle(Farm, "Sell", "Auto Sell Junk (bag full)", "When the backpack is full, sells the lowest-value unplaced tree of a rarity ticked below. Never one a rebirth still needs", "sell")
Farm:AddDropdown("SellRarity", {
	Text = "要出售的稀有度",
	Values = RARITIES,
	Default = { "Common", "Uncommon" },
	Multi = true,
	Callback = function(picked)
		table.clear(sellOn)
		for k in pairs(ticked(picked)) do
			sellOn[k] = true
		end
	end,
})
sellOn.Common, sellOn.Uncommon = true, true -- Default does not fire the callback

toggle(Roll, "Roll", "Auto Roll", "Pulls the lever the moment the cooldown is up; skips the animation", "roll")
toggle(Roll, "Buy", "Auto Buy", "Buys the best slot whose rarity (and mutation, if any ticked) is picked below, when you can pay and the bag has room", "buy")
local rarityDefault = {}
for _, r in ipairs(RARITIES) do
	if C.Rarities[r].Index >= 3 then
		rarityDefault[#rarityDefault + 1] = r
		rarityOn[r] = true -- Default does not fire the callback
	end
end
Roll:AddDropdown("BuyRarity", {
	Text = "要购买的稀有度",
	Values = RARITIES,
	Default = rarityDefault,
	Multi = true,
	Callback = function(picked)
		table.clear(rarityOn)
		for k in pairs(ticked(picked)) do
			rarityOn[k] = true
		end
		judged = nil -- re-judge the current roll against the new filter
	end,
})
Roll:AddDropdown("BuyMutation", {
	Text = "要购买的突变（无=任意）",
	Values = MUTATIONS,
	Default = {},
	Multi = true,
	Callback = function(picked)
		table.clear(mutOn)
		for k in pairs(ticked(picked)) do
			mutOn[k] = true
		end
		judged = nil
	end,
})

toggle(Up, "Upgrade", "Auto Upgrade Tree", "Buys the cheapest affordable upgrade-tree node", "upgrade")
toggle(Up, "Level", "Auto Level Trees", "Levels placed trees with the Upgrade tool, cheapest first", "level")
toggle(Up, "Rebirth", "Auto Rebirth", "Rebirths as soon as you have the coins and the trees it asks for. Resets coins", "rebirth")
toggle(Up, "Crystals", "Auto Rebirth Upgrades", "Spends Crystals on the ticked rebirth upgrades, cheapest first", "crystals")
local crystalIds = sortedKeys(C.Rebirth.Upgrade.List)
local crystalDefault = {}
for _, id in ipairs(crystalIds) do
	if id ~= "autoRollMachine" then -- the own roller does its job and also buys
		crystalDefault[#crystalDefault + 1] = id
		crystalOn[id] = true
	end
end
Up:AddDropdown("CrystalIds", {
	Text = "要购买的重生升级",
	Values = crystalIds,
	Default = crystalDefault,
	Multi = true,
	Callback = function(picked)
		table.clear(crystalOn)
		for k in pairs(ticked(picked)) do
			crystalOn[k] = true
		end
	end,
})

toggle(Misc, "Rewards", "Auto Claim Rewards", "Daily, playtime, index milestones, offline earnings and every code in the game's config", "rewards")
toggle(Misc, "Stars", "Auto Collect Stars", "During Starfall, claims every star nobody has taken (unproven: the server may want you near it)", "stars")

local conns = {}
local VirtualUser = game:GetService("VirtualUser")
table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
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
	pcall(Window.SetStatus, Window, {
		{ "Coins", fmt(d.Stats.Coin or 0) },
		{ "Crystals", tostring(d.Stats.Crystal or 0) },
		{ "Fruit", stats.fruit },
		{ "Pulls", stats.pulls },
		{ "Bought", stats.bought },
		{ "Upg", stats.upgrades + stats.levels + stats.crystals },
		{ "Now", note },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("DropAFruit", {})

-- close ----------------------------------------------------------------------
local function stopAll()
	for _, L in pairs(loops) do
		L.set(false)
	end
	watching = false
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().dropFruitStop = nil
end)

getgenv().dropFruitStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().dropFruitStop = nil
end
