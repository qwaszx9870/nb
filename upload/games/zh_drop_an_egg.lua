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

--[[ Drop An Egg To The Core -- perfect drops, lifting, smart buying, rebirth, pets, free claims (126736795799098)

     DROP    : Drop:InvokeServer(1, hole). The first argument is the meter score and the server takes it as sent:
               1 = PERFECT (quality 1) every time, 0.2 landed at 0.6x the depth. The pet is in the save with the
               reply; no meter, fall or hatch is waited on. The server accepts one drop per ~3.5s
               (3.47-3.67 over 13). Works from anywhere, on the mat too, while lifting.
               depth = power x 2 x (0.55 + 0.45 x score) x (0.92..1.08 at random) x the egg's depth bonus.
               Lucky drops are spent by the server on the next drop, no call for it. With "Use Lucky Drops"
               off, dropping pauses while you have any: that is the only way to keep them.
     LIFT    : Lift:FireServer(). The server pays at most ~2.9 a second (the game's own loop does 1.55) and only
               within ~12 studs of your mat (paid at 12, nothing at 16). liftBubble is the x2 bubble: 12s of x2,
               accepted again every 20.2s, no bubble on screen needed. Together 4.2 lifts/s.
     BUY     : the next bar, trail, egg or pen slot, ranked by growth per dollar from the game's config. It saves
               up to SAVE_MAX seconds for a better one instead of spending on a worse one.
     REBIRTH : one more candidate in the same ranking. Resets cash, power and bar; keeps pets, eggs, trail, pen
               slots and index (seen live), so it only runs when the bars and power come back inside the seconds
               you set. Live: from power 316 and bar 1 back past the old depth in 20s.
     PETS    : equipBest when a better pet is waiting; craftOne on 5 identical spare pets (x3 gold, or the bigger
               size when that multiplies more). SELL takes spares of the rarities you tick, never one of the
               "keep" kinds (gold, big, ...), never a pen pet, never one that earns more than your worst pen pet.
               With Craft on it also leaves spares whose Gold version would beat that pet. Gold and big spares
               pile up at ~12 a minute (2026-12-20), so an overnight run needs some of them unticked under Keep.
     MYSTERY : Action "mystery" the moment its timer is up (5, 10, 20, 30, 120 min ladder).
     FREE    : daily, advent door, the free reward track (stops at a Robux step), finished index zones, codes.
               A finished index zone gave 5 Super Lucky (zone 15, 2026-12-20).
               The rewards give lucky drops (x10 luck), and the server spends one on every drop it can, so they
               are claimed only inside the x2 luck event (3 min in every 20) and at full depth.

     Movement: only to the mat, in hops of 28 studs (held on every try, no longer hop was tested), then a walk.

     Probed and dead (do not re-probe):
       drop sooner than ~3.5s                    nil reply; polling does not extend the wait
       lift from 16 studs or more                0 power
       lift faster than ~0.35s                   dropped, no extra power (tried 0.2 and 0.05)
       liftBubble inside 20s                     false
       Quests                                    the config has them, no client code shows or claims one
     Not probed on purpose: a meter score above 1 (a depth the game cannot produce could damage the save).
     Not wired (Robux): AutoDrop, AutoLift, TripleDrop, Lucky, BigPen, DoubleCash, luck and power packs, Frost and
       Core eggs, MysteryNow, GoldenAdvent / adventGold, the paid reward-track steps.
     Not wired: groupChest (asks you to join their group: do it by hand for a free Frost Egg).
     Checklist remotes: wired Action("buyBar"), Action("buySlot"), Action("claimIndex"), Action("equipBest"),
       Action("rebirth"), Action("sellMany"), Action2("craftOne") (the same Action remote).
       Action("buy"): Robux. Action("buyBarMax"): one bar at a time keeps the ranking. Action("craftAll") and
       Action("sellUnequipped"): would take pets the rules keep. Action("equip") / Action("sell"): one-pet forms.
       Action("craft"): a tutorial tip name, not a call. Action("feedback"): no use. Show("place"): only a visual.

     RightControl opens / closes the panel (so does the Zegion logo). Stop: getgenv().dropEggStop() ]]

-- config ---------------------------------------------------------------------
local DROP_GAP = 3.5 -- the server's floor between drops; raise if "drop refused" climbs
local DROP_RETRY = 0.2 -- a drop sent too early is retried this soon
local LIFT_GAP = 0.36 -- one lift this often; the server pays ~2.9/s at most
local LIFTS_PER_SEC = 4.2 -- measured with the x2 bubble; only used to estimate rebirth recovery
local BUBBLE_GAP = 20.4 -- the x2 bubble's cooldown is 20.2s
local MAT_REACH = 11 -- further than this from the mat, go back (paid at 12, not at 16)
local HOP = 28 -- longest hop tested, and it held
local HOP_SETTLE = 0.15 -- after each hop, before it is judged
local BUY_EVERY = 0.6
local BUY_BACKOFF = 5 -- a refused buy is not retried for this long
local SAVE_MAX = 60 -- seconds worth waiting for a better purchase before buying a worse one
local CHEAP_SECS = 3 -- while saving, still buy anything that costs under this many seconds of income
local GROWTH_POW = 1.5 -- income grows about depth^1.5 (the game's own INCOME_POW)
local LUCK_POW = 0.3 -- how much a luck multiplier is worth next to a depth one; a guess, raise to favour eggs
local PETS_EVERY = 3
local SELL_EVERY = 30
local GOLD_MULT = 3 -- with Craft on, a spare is kept when this times its income beats your worst pen pet
local CLAIM_POLL = 10 -- how often the claim loop looks for the x2 luck event (it lasts 180s)
local CLAIM_AFTER = 2700 -- claim anyway after this long without an event at full depth
local WATCHDOG = 45

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().dropEggStop then
	getgenv().dropEggStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[dropegg]", ...)
end

-- The strip is drained from a Heartbeat: a loop thread that writes to the window throws
-- "lacking capability Plugin" after its first task.wait.
local pending, lastSaid = nil, nil
local function say(msg)
	pending = msg
	if msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

local firsts = {}
local function first(name, ...)
	if not firsts[name] then
		firsts[name] = true
		log("first " .. name, ...)
	end
end

local marks = {}
local function step(loop, what)
	marks[loop] = { what, os.clock() }
end

local function jitter(s, f)
	return s * (1 + (math.random() * 2 - 1) * (f or 0.15))
end

-- game -----------------------------------------------------------------------
local Remotes = ReplicatedStorage:WaitForChild("Remotes", 15)
local Shared = ReplicatedStorage:WaitForChild("Shared", 15)
local Client = player:WaitForChild("PlayerScripts"):WaitForChild("Client", 15)
if not (Remotes and Shared and Client) then
	warn("[dropegg] Remotes / Shared / Client not found: not Drop An Egg To The Core, or the game changed")
	return
end
local Drop, Action = Remotes:WaitForChild("Drop", 10), Remotes:WaitForChild("Action", 10)
local Lift, Show = Remotes:WaitForChild("Lift", 10), Remotes:WaitForChild("Show", 10)
local C = require(Shared:WaitForChild("Config"))
local Panels = require(Client:WaitForChild("Panels"))

-- The save is a local table in ClientMain, handed to Panels.init and edited in place: hold that table.
local function isSave(v)
	return type(v) == "table" and rawget(v, "pets") and rawget(v, "power") and rawget(v, "index") and rawget(v, "bar")
end
local S
pcall(function()
	for _, v in pairs(debug.getupvalues(Panels.init)) do
		if isSave(v) then
			S = v
		end
	end
end)
if not S and getgc then
	for _, v in pairs(getgc(true)) do
		if isSave(v) then
			S = v
			break
		end
	end
end
if not S then
	warn("[dropegg] could not find the save table: the game changed")
	return
end

local function fmt(n)
	local ok, s = pcall(C.short, n or 0)
	return ok and tostring(s) or tostring(math.floor(n or 0))
end
local function root()
	local ch = player.Character
	return ch and ch:FindFirstChild("HumanoidRootPart")
end
local function toast(msg, color)
	pcall(Panels.toast, msg, color or Color3.fromRGB(120, 255, 130))
end
-- InvokeServer has no timeout: a call that never returns must not park the loop
local function call(remote, ...)
	local args, done, res = table.pack(...), false, nil
	task.spawn(function()
		res = table.pack(pcall(remote.InvokeServer, remote, table.unpack(args, 1, args.n)))
		done = true
	end)
	local t0 = os.clock()
	while not done and os.clock() - t0 < 8 do
		task.wait()
	end
	if not done then
		return nil, "no answer"
	elseif not res[1] then
		return nil, tostring(res[2])
	end
	return res[2], res[3]
end

local function perfectDepth(power)
	local egg = C.Eggs[S.egg or 1]
	return C.depthFor(power or S.power or 0, 1, 0.5) * (egg and egg.depth or 1)
end
-- "Full depth" = the best roll reaches your record zone again. The record was itself a lucky roll, so judging by
-- the average roll could stay one zone short long after the power is back.
local function atFullDepth()
	local egg = C.Eggs[S.egg or 1]
	local best = C.depthFor(S.power or 0, 1, 1) * (egg and egg.depth or 1)
	return C.zoneForDepth(best) >= C.zoneForDepth(S.bestDepth or 0)
end
local function zoneName(z)
	return C.Zones[z] and C.Zones[z].name or ("zone " .. tostring(z))
end

local stats = { drops = 0, perfect = 0, refused = 0, bought = 0, rebirths = 0, crafted = 0, sold = 0, started = os.clock() }

-- loops ----------------------------------------------------------------------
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
		local function alive()
			return L.on and L.gen == mine
		end
		task.spawn(function()
			while alive() do
				step(name, "pass")
				local ok, err = pcall(pass, alive)
				if not ok then
					warn("[dropegg]", name, "pass threw:", err)
					task.wait(1)
				end
				if alive() then
					step(name, "idle")
				end
				task.wait(jitter(every))
			end
		end)
	end
	loops[name] = L
	return L
end

-- drop -----------------------------------------------------------------------
local function charges()
	return (S.luckyDrops or 0) + (S.superLucky or 0) + (S.miniLucky or 0) + (S.megaLucky or 0)
end
-- The server spends a lucky drop on the next drop whatever we do, so the only way to keep one is not to drop.
local useLucky = true
makeLoop("drop", 0, function(alive)
	local hrp = root()
	if not hrp then
		task.wait(1)
		return
	end
	if not useLucky and charges() > 0 then
		step("drop", "idle")
		say("Auto Drop paused: keeping your lucky drops (Use Lucky Drops is off)")
		task.wait(0.3)
		return
	end
	local look = hrp.CFrame.LookVector * Vector3.new(1, 0, 1)
	look = look.Magnitude > 0.1 and look.Unit or Vector3.new(0, 0, -1)
	local p = hrp.Position + look * 7
	step("drop", "drop")
	local r, err = call(Drop, 1, Vector3.new(p.X, hrp.Position.Y - 3, p.Z))
	if type(r) ~= "table" then
		stats.refused += 1
		if err then
			first("drop error", err)
		end
		task.wait(jitter(DROP_RETRY))
		return
	end
	stats.drops += 1
	if r.quality == 1 then
		stats.perfect += 1
	else
		first("drop not perfect", tostring(r.quality))
	end
	local ids = {}
	for _, pet in ipairs(r.pets or {}) do
		if pet.equipped and pet.id then
			ids[#ids + 1] = pet.id
		end
		local ok, label = pcall(Panels.petLabel, pet)
		label = ok and tostring(label) or tostring(pet.species)
		local new = r.newSpecies and r.newSpecies[pet.species]
		say(("%s in %s: %s (1 in %s, luck x%s)%s"):format(r.quality == 1 and "PERFECT" or ("score " .. tostring(r.quality)), zoneName(r.zone), label, fmt(pet.oneIn), fmt(r.luck), new and " NEW" or ""))
		if r.newZone or new or (pet.oneIn or 0) >= 1000 then
			toast((r.newZone and ("NEW ZONE " .. zoneName(r.zone) .. "! ") or "") .. label .. " (1 in " .. fmt(pet.oneIn) .. ")")
		end
	end
	Show:FireServer("done", ids) -- what the game sends when its own cutscene ends
	local t0, gap = os.clock(), DROP_GAP + math.random() * 0.5
	step("drop", "idle")
	while alive() and os.clock() - t0 < gap do
		task.wait(0.05)
	end
end)

-- lift -----------------------------------------------------------------------
local function myMat()
	local plots = workspace:FindFirstChild("Plots")
	local plot = plots and plots:FindFirstChild(tostring(player:GetAttribute("Plot")))
	local bar = plot and plot:FindFirstChild("BarStation")
	return bar and bar:FindFirstChild("Mat")
end
local function flat(a, b)
	return ((a - b) * Vector3.new(1, 0, 1)).Magnitude
end
local function goToMat(mat, alive)
	local hrp = root()
	if not hrp then
		return false
	end
	local target = Vector3.new(mat.Position.X, mat.Position.Y + 3.2, mat.Position.Z)
	for _ = 1, 40 do
		hrp = root()
		if not (hrp and alive()) then
			return false
		end
		local d = target - hrp.Position
		if d.Magnitude <= 4 then
			return true
		end
		local before = hrp.Position
		local to = d.Magnitude <= HOP and target or before + d.Unit * HOP
		hrp.CFrame = CFrame.new(to) * hrp.CFrame.Rotation
		hrp.AssemblyLinearVelocity = Vector3.zero
		task.wait(HOP_SETTLE)
		if (hrp.Position - to).Magnitude > 8 then
			first("hop undone", "walking instead")
			local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			local t0 = os.clock()
			while hum and alive() and os.clock() - t0 < 20 and flat(hrp.Position, target) > 4 do
				hum:MoveTo(target)
				task.wait(0.5)
			end
			return flat(hrp.Position, target) <= MAT_REACH
		end
	end
	return false
end

local nextBubble = 0
makeLoop("lift", LIFT_GAP, function(alive)
	local mat, hrp = myMat(), root()
	if not (mat and hrp) then
		task.wait(1)
		return
	end
	if flat(hrp.Position, mat.Position) > MAT_REACH then
		step("lift", "going to the mat")
		if not goToMat(mat, alive) then
			say("could not reach the lifting mat")
			task.wait(2)
			return
		end
	end
	Lift:FireServer()
	if os.clock() >= nextBubble then
		nextBubble = os.clock() + 2 -- until the reply says otherwise
		task.spawn(function()
			nextBubble = os.clock() + (call(Action, "liftBubble") == true and BUBBLE_GAP + math.random() * 1.5 or 2)
		end)
	end
end)

-- buy ------------------------------------------------------------------------
-- Score = long-run income growth (log scale) per dollar.
local function worth(depthRatio, luckRatio)
	return GROWTH_POW * math.log(depthRatio) + LUCK_POW * math.log(luckRatio or 1)
end

-- Best score first. Something better but out of reach is saved for, unless the wait is too long.
local function pick(list, cash, income)
	table.sort(list, function(a, b)
		return a.value / a.price > b.value / b.price
	end)
	local saving
	for _, c in ipairs(list) do
		if c.cost <= cash then
			if not saving or c.cost <= income * CHEAP_SECS then
				return c
			end
		elseif not saving and (c.cost - cash) / math.max(income, 1e-9) <= SAVE_MAX then
			saving = c
		end
	end
	return nil, saving
end
do
	local a = { key = "a", cost = 100, price = 100, value = 10 }
	local b = { key = "b", cost = 50, price = 50, value = 1 }
	assert(pick({ b, a }, 100, 1) == a) -- the better one first
	local none, saving = pick({ b, a }, 60, 1)
	assert(none == nil and saving == a) -- 40s away: save, do not spend on b
	assert(pick({ b, a }, 60, 0.1) == b) -- 400s away: buy b meanwhile
	assert(pick({ b, a }, 60, 20) == b) -- b is pocket money: buy it anyway
end

local want = { buy = false, rebirth = false }
local maxRecover = 180

local function rebirthRecovery()
	local bars = 0
	for i = 2, S.bar or 1 do
		bars += C.Bars[i].cost
	end
	local gain = C.liftGain(S.bar, S.power2x, (S.rebirths or 0) + 1, S.trail)
	return bars / math.max(S.income or 0, 1) + (S.power or 0) / (gain * LIFTS_PER_SEC)
end

local function candidates()
	local list = {}
	local function add(key, what, cost, value, price)
		list[#list + 1] = { key = key, what = what, cost = cost, value = value, price = price or cost }
	end
	local bar, nextBar = C.Bars[S.bar or 1], C.Bars[(S.bar or 1) + 1]
	if nextBar then
		add("buyBar", nextBar.name, nextBar.cost, worth(nextBar.power / bar.power))
	end
	local trail, nextTrail = C.Trails[S.trail or 0], C.Trails[(S.trail or 0) + 1]
	if nextTrail then
		add("buyTrail", nextTrail.name, nextTrail.cost, worth(nextTrail.mult / (trail and trail.mult or 1)))
	end
	local egg, nextEgg = C.Eggs[S.egg or 1], C.Eggs[(S.egg or 1) + 1]
	if nextEgg then
		add("buyEgg", nextEgg.name, nextEgg.cost, worth(nextEgg.depth / egg.depth, nextEgg.luck / egg.luck))
	end
	local slots = S.baseSlots or C.START_PEN_SLOTS
	if slots < C.MAX_PEN_SLOTS then
		add("buySlot", "pen slot " .. (slots + 1), C.slotCost(slots + 1), math.log((slots + 1) / slots))
	end
	if want.rebirth then
		local r = S.rebirths or 0
		local recover = rebirthRecovery()
		if recover <= maxRecover then
			local cost = C.rebirthCost(r)
			-- it wipes the whole wallet, so the real price is all your cash plus the income lost while recovering
			add(
				"rebirth",
				"rebirth " .. (r + 1),
				cost,
				worth(C.rebirthPower(r + 1) / C.rebirthPower(r), C.rebirthLuck(r + 1) / C.rebirthLuck(r)),
				math.max(cost, S.cash or 0) + recover * (S.income or 0)
			)
		end
	end
	return list
end

local backoff = {}
makeLoop("buy", BUY_EVERY, function()
	local list = {}
	for _, c in ipairs(candidates()) do
		if os.clock() >= (backoff[c.key] or 0) then
			list[#list + 1] = c
		end
	end
	local c, saving = pick(list, S.cash or 0, S.income or 0)
	if not c then
		if saving then
			step("buy", "idle")
			first("saving for " .. saving.what, fmt(saving.cost))
		end
		return
	end
	step("buy", c.key)
	local p0, recover = S.power, c.key == "rebirth" and rebirthRecovery() or nil
	local ok, why = call(Action, c.key)
	if ok then
		stats.bought += 1
		if c.key == "rebirth" then
			stats.rebirths += 1
			say(("REBIRTH %d: power %s reset, expected back in %ds"):format(S.rebirths or 0, fmt(p0), recover))
			toast("REBIRTH! +power and luck forever")
		else
			say(("bought %s for $%s"):format(c.what, fmt(c.cost)))
		end
		task.wait(0.4) -- the save must show it before the next ranking
	else
		backoff[c.key] = os.clock() + BUY_BACKOFF
		first("buy refused " .. c.key, c.what, fmt(c.cost), tostring(why))
	end
end)

-- pets -----------------------------------------------------------------------
local petWant = { equip = false, craft = false, sell = false }
local lastSig, nextSell = nil, 0

-- ponytail: ranks by petIncome; the per-species PEN_BOOST (up to +25%) is left to the server's equipBest
local function penCheck()
	local spare, worst, equipped = 0, math.huge, 0
	for _, p in ipairs(S.pets) do
		local inc = C.petIncome(p)
		if p.equipped then
			equipped += 1
			worst = math.min(worst, inc)
		else
			spare = math.max(spare, inc)
		end
	end
	return spare, worst, equipped
end

local function craftMode(p)
	local v, s = C.Variants[p.variant or 1], C.Sizes[p.size or 1]
	local nv, ns = C.Variants[(p.variant or 1) + 1], C.Sizes[(p.size or 1) + 1]
	local byVariant = nv and nv.mult / v.mult or 0
	local bySize = ns and ns.mult / s.mult or 0
	if byVariant == 0 and bySize == 0 then
		return nil
	end
	return byVariant >= bySize and "variant" or "size"
end
assert(craftMode({ variant = 1, size = 1 }) == "variant") -- gold x3 beats big x2

local function craftPass()
	local groups = {}
	for _, p in ipairs(S.pets) do
		if not p.equipped and not p.limited then
			local key = p.species .. "|" .. (p.size or 1) .. "|" .. (p.variant or 1)
			groups[key] = groups[key] or { n = 0, p = p }
			groups[key].n += 1
		end
	end
	for key, g in pairs(groups) do
		local mode = g.n >= C.CRAFT_COUNT and craftMode(g.p)
		if mode then
			step("pets", "craft " .. key)
			local ok, msg = call(Action, "craftOne", { key = key, mode = mode })
			if ok then
				stats.crafted += 1
				say("crafted " .. tostring(msg))
			else
				first("craft refused " .. key, tostring(msg))
			end
			return -- one a pass: the save has to catch up
		end
	end
end

-- what the two Sell dropdowns hold, by name
local sellRarity, keepKind = {}, {}
local kinds = {} -- "Gold", "Diamond", ... "Big", "Huge", ...: everything that is not plain
for _, list in ipairs({ C.Variants, C.Sizes }) do
	for i, k in ipairs(list) do
		if i > 1 then
			kinds[#kinds + 1] = k.name
			keepKind[k.name] = true -- Default does not fire the Callback, so arm it here
		end
	end
end

-- a Multi dropdown hands over its own map (or a list): copy it, the loops hold our table
local function ticked(set, picked)
	table.clear(set)
	for k, v in pairs(picked or {}) do
		if type(k) == "number" then
			set[v] = true
		elseif v then
			set[k] = true
		end
	end
	return set
end
assert(ticked({}, { Gold = true, Big = false }).Big == nil and ticked({}, { "Gold" }).Gold)

local function sellable(p, worst)
	local sp = C.SpeciesByName[p.species]
	local v, s = C.Variants[p.variant or 1], C.Sizes[p.size or 1]
	if p.equipped or p.limited or not (sp and v and s and C.Rarities[sp.rarity]) then
		return false
	end
	if not sellRarity[C.Rarities[sp.rarity].name] or keepKind[v.name] or keepKind[s.name] then
		return false
	end
	return C.petIncome(p) * (petWant.craft and GOLD_MULT or 1) < worst
end
do
	local mole = C.Rarities[C.SpeciesByName.Mole.rarity].name
	assert(not sellable({ species = "Mole" }, math.huge)) -- nothing ticked sells nothing
	sellRarity[mole] = true
	assert(sellable({ species = "Mole" }, math.huge))
	assert(not sellable({ species = "Mole", variant = 2 }, math.huge)) -- gold is kept by default
	assert(not sellable({ species = "Mole", size = 2 }, math.huge)) -- so is big
	assert(not sellable({ species = "Mole", equipped = true }, math.huge))
	assert(not sellable({ species = "Mole" }, 0)) -- better than the worst pen pet
	sellRarity[mole] = nil
end

local pets = makeLoop("pets", PETS_EVERY, function()
	if petWant.craft then
		craftPass()
	end
	local spare, worst, equipped = penCheck()
	if petWant.equip then
		local sig = #S.pets .. "|" .. spare .. "|" .. worst .. "|" .. (S.penSlots or 0)
		if sig ~= lastSig and spare > 0 and (spare > worst or equipped < (S.penSlots or 0)) then
			step("pets", "equipBest")
			local i0 = S.income or 0
			local ok, why = call(Action, "equipBest")
			lastSig = sig
			task.wait(0.4)
			if ok then
				if (S.income or 0) ~= i0 then
					say(("equip best: $%s/s -> $%s/s"):format(fmt(i0), fmt(S.income)))
				end
			else
				first("equipBest refused", tostring(why))
			end
			_, worst, equipped = penCheck()
		end
	end
	if petWant.sell and os.clock() >= nextSell and equipped >= (S.penSlots or math.huge) then
		nextSell = os.clock() + SELL_EVERY
		local ids = {}
		for _, p in ipairs(S.pets) do
			if sellable(p, worst) then
				ids[#ids + 1] = p.id
			end
		end
		if #ids > 0 then
			step("pets", "sellMany")
			local ok, why = call(Action, "sellMany", ids)
			if ok then
				stats.sold += #ids
				say(("sold %d pets"):format(#ids))
			else
				first("sell refused", tostring(why))
			end
		end
	end
	if #S.pets >= C.MAX_INVENTORY - 50 then
		say("pet bag nearly full (" .. #S.pets .. "): turn on Sell or Craft")
	end
end)
local function setPets()
	local any = petWant.equip or petWant.craft or petWant.sell
	if any ~= pets.on then
		pets.set(any)
	end
end

local mystery = makeLoop("mystery", 2, function()
	local m = S.mystery
	if type(m) ~= "table" or not m.at or workspace:GetServerTimeNow() < m.at + 0.5 then
		step("mystery", "idle")
		return
	end
	local ok, r = call(Action, "mystery")
	if ok and type(r) == "table" and r.pet then
		local okL, label = pcall(Panels.petLabel, r.pet)
		local msg = ("MYSTERY EGG: %s ($%s/s)"):format(okL and tostring(label) or r.pet.species, fmt(C.petIncome(r.pet)))
		say(msg)
		toast(msg)
	else
		first("mystery refused", tostring(r))
		task.wait(8)
	end
end)

-- free -----------------------------------------------------------------------
local claimedWindow, waitingSince = nil, nil
local claims = makeLoop("claims", CLAIM_POLL, function()
	local now = workspace:GetServerTimeNow()
	local window = math.floor(now / C.LUCK_EVENT.every)
	waitingSince = waitingSince or os.clock()
	local lucky = C.luckEvent(now) > 1 and atFullDepth()
	if window == claimedWindow or not (lucky or os.clock() - waitingSince > CLAIM_AFTER) then
		step("claims", "idle")
		return
	end
	claimedWindow, waitingSince = window, os.clock()
	log(lucky and "x2 luck is on: checking the free rewards" or "no luck event at full depth for a while: checking the free rewards")
	local _, info = call(Action, "dailyInfo")
	if type(info) == "table" and info.can then
		local ok, msg = call(Action, "daily")
		say("daily: " .. tostring(ok and msg or ("refused " .. tostring(msg))))
	end
	local _, adv = call(Action, "adventInfo")
	if type(adv) == "table" and (adv.day or 0) > 0 and not table.find(adv.opened or {}, adv.day) then
		local ok, msg = call(Action, "advent", adv.day)
		say("advent door " .. adv.day .. ": " .. tostring(ok and (msg or "opened") or ("refused " .. tostring(msg))))
	end
	for _ = 1, #C.FOREVER do
		local n = (S.forever or 0) + 1
		local item = C.FOREVER[n]
		if not item or item.paid then -- a paid step opens a Robux prompt: never call it
			break
		end
		local ok, msg = call(Action, "forever")
		task.wait(0.5)
		if not ok or (S.forever or 0) < n then
			break
		end
		say("reward track " .. n .. ": " .. tostring(msg))
	end
end)

local function zoneDone(z)
	for _, sp in ipairs(C.SpeciesByZone[z] or {}) do
		if not S.index[sp.name] then
			return false
		end
	end
	return C.SpeciesByZone[z] ~= nil
end
local zoneSeen = {} -- when a finished zone was first seen unclaimed
local index = makeLoop("index", CLAIM_POLL, function()
	local claimed = S.indexClaimed or {}
	local lucky = C.luckEvent(workspace:GetServerTimeNow()) > 1 and atFullDepth()
	for z in ipairs(C.SpeciesByZone) do
		if zoneDone(z) and not claimed[z] and not claimed[tostring(z)] and os.clock() >= (backoff["index" .. z] or 0) then
			zoneSeen[z] = zoneSeen[z] or os.clock()
			if not lucky and os.clock() - zoneSeen[z] < CLAIM_AFTER then
				first("finished zone " .. zoneName(z), "its gift waits for the x2 luck event")
				continue
			end
			local ok, msg = call(Action, "claimIndex", z)
			backoff["index" .. z] = os.clock() + 60
			say(("index %s: %s"):format(zoneName(z), tostring(ok and (msg or "claimed") or ("refused " .. tostring(msg)))))
		end
	end
end)

-- watchdog -------------------------------------------------------------------
local watching = true
task.spawn(function()
	while watching do
		task.wait(5)
		for name, m in pairs(marks) do
			if loops[name] and loops[name].on and m[1] ~= "idle" and os.clock() - m[2] > WATCHDOG then
				warn(("[dropegg] %s stuck %ds at: %s"):format(name, os.clock() - m[2], m[1]))
				m[2] = os.clock()
			end
		end
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Drop An Egg To The Core", statusBar = true })
if not Window then
	watching = false
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "egg")
local Farm = Tab:AddLeftGroupbox("Farm", "pickaxe")
local Pets = Tab:AddLeftGroupbox("Pets", "paw-print")
local Shop = Tab:AddRightGroupbox("Spend", "shopping-cart")
local Free = Tab:AddRightGroupbox("Free stuff", "gift")

local function row(box, idx, text, tip, fn)
	box:AddToggle(idx, {
		Text = text,
		Tooltip = tip,
		Default = false,
		Callback = function(state)
			local ok, err = pcall(fn, state)
			if not ok then
				warn("[dropegg] toggle failed:", err)
			end
		end,
	})
end

row(Farm, "Drop", "Auto Drop (perfect)", "PERFECT every time, one drop every ~3.5s, from anywhere", loops.drop.set)
Farm:AddToggle("UseLucky", {
	Text = "使用幸运掉落",
	Tooltip = "开：自动掉落会消耗它们，每次掉落一个。关：保留它们，且自动掉落在你有时暂停，因为游戏每次掉落都会消耗一个",
	Default = true, -- useLucky starts true to match: Default does not fire the Callback
	Callback = function(state)
		useLucky = state
	end,
})
row(Farm, "Lift", "Auto Lift + x2", "Takes you to your mat and lifts as fast as the server pays, with every x2 bubble. Runs together with Auto Drop", loops.lift.set)
row(Farm, "Mystery", "Auto Mystery Egg", "Opens it the moment its timer is up", mystery.set)

row(Pets, "Equip", "Auto Equip Best", "The game's own Equip Best, when a better pet is waiting", function(state)
	petWant.equip = state
	lastSig = nil
	setPets()
end)
row(Pets, "Craft", "Auto Craft (5 identical)", "5 identical spare pets become 1 better one. Never uses pets on your pen", function(state)
	petWant.craft = state
	setPets()
end)
row(Pets, "Sell", "Auto Sell", "Sells spare pets of the rarities ticked below. Never a pet on your pen or one that earns more than your worst pen pet", function(state)
	petWant.sell = state
	nextSell = 0 -- switching it on sells now; a new tick waits for the next pass, so a misclick can be undone
	setPets()
end)

local rarityNames = {}
for i, rar in ipairs(C.Rarities) do
	rarityNames[i] = rar.name
end
Pets:AddDropdown("SellRarity", {
	Text = "要出售的稀有度",
	Tooltip = "未勾选=不卖",
	Values = rarityNames,
	Default = {},
	Multi = true,
	Callback = function(picked)
		ticked(sellRarity, picked)
	end,
})
Pets:AddDropdown("SellKeep", {
	Text = "永不卖这些种类",
	Tooltip = "取消勾选 Gold 或 Big 以便也出售它们。长跑时会快速堆积",
	Values = kinds,
	Default = kinds,
	Multi = true,
	Callback = function(picked)
		ticked(keepKind, picked)
	end,
})

row(Shop, "Buy", "Smart Buy", "Next bar, trail, egg or pen slot, whichever grows you most per dollar. Cash only, never Robux", function(state)
	want.buy = state
	loops.buy.set(state)
end)
row(Shop, "Rebirth", "Auto Rebirth (needs Smart Buy)", "Resets cash, power and bar; keeps pets, eggs and index. Only when bars and power come back within the seconds below", function(state)
	want.rebirth = state
	if state and not want.buy then
		say("Auto Rebirth waits for Smart Buy: without it your bars would not come back")
	end
end)
Shop:AddInput("Recover", {
	Text = "若在秒数内回来则重生",
	Default = tostring(maxRecover),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		maxRecover = math.max(10, tonumber(text) or maxRecover)
	end,
})

row(Free, "Claims", "Auto daily / advent / free track", "Waits for the x2 luck event (every 20 min) and full depth, so the lucky drops land then. Stops at any step that costs Robux", claims.set)
row(Free, "Index", "Auto claim index zones", "Claims a zone's gift once you have every pet in it, during the x2 luck event (it gives Super Lucky drops)", index.set)
Free:AddButton({
	Text = "兑换代码",
	Tooltip = "兑换码可能给幸运掉落：最好在 x2 幸运活动期间按",
	Func = function()
		task.spawn(function()
			for code in pairs(C.Codes) do
				local ok, msg = call(Action, "code", code)
				log("code", code, ok, tostring(msg))
				task.wait(jitter(0.6))
			end
			say("codes tried, see F9 for each reply")
		end)
	end,
})

local conns = {}
local note, nextStrip = "idle", 0
table.insert(
	conns,
	RunService.Heartbeat:Connect(function()
		if pending then
			note, pending = pending, nil
		end
		local now = os.clock()
		if now < nextStrip then
			return
		end
		nextStrip = now + 0.5
		pcall(Window.SetStatus, Window, {
			{ "Cash", "$" .. fmt(S.cash) .. " (+" .. fmt(S.income) .. "/s)" },
			{ "Power", fmt(S.power) },
			{ "Reach", fmt(perfectDepth()) .. "m " .. zoneName((C.zoneForDepth(perfectDepth()))) },
			{ "Drops", ("%d (%d perfect)"):format(stats.drops, stats.perfect) },
			{ "Lucky", tostring(charges()) },
			{ "Rebirths", tostring(S.rebirths or 0) },
			{ "Now", note },
		})
	end)
)

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("DropAnEgg", {})

-- one line a minute, so a long run can be read back
task.spawn(function()
	local p0, t0 = S.power or 0, os.clock()
	while watching do
		task.wait(30)
		if watching then
			local dt = os.clock() - t0
			log(("summary %ds: drops %d perfect %d early %d | power %s (%s/s) bar %d trail %d egg %d | income $%s/s | bought %d rebirths %d crafted %d sold %d pets %d"):format(
				os.clock() - stats.started, stats.drops, stats.perfect, stats.refused, fmt(S.power), fmt(((S.power or 0) - p0) / dt),
				S.bar or 1, S.trail or 0, S.egg or 1, fmt(S.income), stats.bought, stats.rebirths, stats.crafted, stats.sold, #S.pets
			))
			p0, t0 = S.power or 0, os.clock()
		end
	end
end)

local VirtualUser = game:GetService("VirtualUser")
table.insert(
	conns,
	player.Idled:Connect(function()
		pcall(function()
			VirtualUser:CaptureController()
			VirtualUser:ClickButton2(Vector2.new())
		end)
	end)
)

-- close ----------------------------------------------------------------------
local function stopAll()
	petWant.equip, petWant.craft, petWant.sell = false, false, false
	want.buy, want.rebirth = false, false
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
	getgenv().dropEggStop = nil
end)

getgenv().dropEggStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().dropEggStop = nil
end
