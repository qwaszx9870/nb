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

--[[ Fake a Brainrot -- buy the best REAL brainrot in the field, ignore the fakes

     The field is full of brainrots and some of them are other players wearing one. The
     tell is structural, not visual: a real one is a Model under workspace.ActiveItems
     with IsBrainrot set, and a faker is workspace.<username>.FakeBrainrot hanging off a
     character. Nothing that isn't a child of ActiveItems is ever touched here, which is
     the same test the game's own OnboardingClient uses to point new players at one.

     BUY      : toggle. Ranks everything in ActiveItems by what it's worth, drops
                anything you can't pay for, walks to the best one left and holds its
                PickupPrompt until it's in your hands.
     WORTH    : ReplicatedStorage.Shared.BrainrotConfig, required rather than
                reimplemented -- it's the table the game itself prices off:

                    value = Items[name].IncomePerSecond * Mutations[mut].Multiplier
                    cost  = BrainrotConfig.GetPickupCost(name, mut)

                Cost is that same income times the rarity's own PickupCost multiplier
                (0 for Common, 150000 for OG), so a Gold Secret is worth twice a plain
                one and costs twice as much. Affordable means <= leaderstats.Cash.
     RARITY   : floor, so a rich account stops walking across the map for Commons.
     REBIRTH  : the "Needs for Rebirth" board over your plot, read off the same two
                sources the game's own RebirthHUD reads:

                    RebirthConfig.Levels[RebirthLevel + 1].RequiredBrainrots
                    Events.GetRebirthOwnership:InvokeServer()   -- ID -> how many you have

                On by default, and it only ever REORDERS -- it never makes the loop wait:

                    a missing one is out and you can pay for it   -> buy that
                    it's out but you're short                     -> best $/s you can
                    none of them is out                           -> best $/s you can

                Missing ones also ignore the rarity floor, because level 1 wants a
                Noobini Pizzanini -- a Common -- and a floor set for income would skip
                the one thing you're actually blocked on.

                Worth knowing it does NOT ring-fence cash: the fallback will happily
                spend on a Legendary while you're short of the level's RequiredCash,
                which pushes the rebirth further away, not closer. Untick it, or set a
                rarity floor, if you're saving.
     PLACE    : OFF by default -- it decides where your brainrots go, and that's yours to
                make. CarryCapacity is 1 though, so it is the only thing that lets the
                loop run unattended: with it off, one buy fills your hands and the loop
                parks until you place by hand.

                Ticked on, it takes the lowest free slot on your plot and holds its
                SlotPrompt until the Tool leaves your Character. Both "is this slot
                usable" tests are TycoonInteractions.refreshSlot's own: Transparency
                > 0.9 is a slot your rebirth level hasn't unlocked, and a PlacedBrainrot
                child is an occupied one. Which slot doesn't matter -- they all pay the
                same, PositionMultipliers scales a brainrot by its place in its RARITY
                ROSTER, not by where it stands.

                Placing is also what ticks a rebirth requirement. Buying doesn't.

                There is no stash-it-and-carry-on alternative: the place prompt only
                turns on while the Tool is in your Character (refreshSlot tests
                FindFirstChildWhichIsA("Tool")), so parking it in the Backpack would
                make it unplaceable -- and the game keeps the Backpack CoreGui switched
                off anyway.
     PLOT     : with auto place off, a buy drops you on your plot's SpawnLocation
                instead, so the thing in your hands is one prompt from a slot.
     CASH     : every occupied slot has its own SlotN_Collector pad, and walking one pays
                that slot out. firetouchinterest reaches the server's Touched handler
                without moving you, so a sweep is all thirty pads at once from wherever
                you're standing -- it stacks with the buy loop rather than interrupting
                it. CollectAllZone is swept too; that one is the COLLECT_ALL gamepass
                version and does nothing without the pass, which costs nothing to try.
                The row shows the cash delta per sweep, which is the only honest check
                that the server accepted a touch you weren't standing on.
     CONFIRM  : a Tool named after the brainrot appearing in your Character. NOT the
                model leaving ActiveItems -- everything out there carries a TimeLeft and
                despawns on its own, so "it's gone" and "you bought it" look identical
                from the folder's side.

     No stealing and no faking: this buys, places and collects on your own plot only.

     Executor only: the UI is WindUI, pulled in with HttpGet, which Studio blocks.
     RightControl minimises and expands -- the body rolls up to a bare Zegion pill, and
     the minus button does the same by mouse. RightAlt hides the window outright, for a
     screenshot. Everything keeps running under either.
     Stop for good: getgenv().fakeRotStop() ]]

-- config ---------------------------------------------------------------------
local POLL = 0.5 -- beat for the field row when the buy loop isn't running
-- Seconds between rebirth-ownership checks. This one is a server round trip, unlike
-- everything else here, and the answer only moves when you place a brainrot -- so it
-- runs on its own slow beat rather than inside the field row.
local NEED_POLL = 10
local CYCLE = 0.2 -- breathing room between buys; the whole cycle is one server round trip
local IDLE = 2 -- parked when nothing in the field is affordable, rather than re-scanning flat out
-- Seconds between cash sweeps. The pads pay out what a slot has banked since the last
-- touch, so hurrying this just sends more touches for smaller amounts.
local COLLECT_POLL = 5
local GRAB_OFFSET = Vector3.new(0, 4, 0) -- above the brainrot; must land inside prompt range (10)
-- How far you may drift before buy() hops you back. These wander -- WFrom to WTo over
-- WDur, which works out around 5 studs/s -- so unlike a brainrot standing on a stand
-- this genuinely does need re-aiming. Keep it under the prompt's MaxActivationDistance
-- and above the fall from GRAB_OFFSET, or you re-teleport every frame on the way down.
local GRAB_REACH = 8
local GRAB_TIME = 4 -- seconds holding one prompt before writing it off and re-ranking
local PLACE_TIME = 4 -- same, for the slot prompt on the way back
local FIRE_STEP = 0.05 -- between prompt fires
local STREAM_TIMEOUT = 3 -- ceiling on the GameplayPaused wait after a hop, not a delay paid up front
local KEY_TOGGLE = Enum.KeyCode.RightControl

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer

if getgenv and getgenv().fakeRotStop then
	getgenv().fakeRotStop() -- re-running must not stack a second panel and a second loop
end

-- world ----------------------------------------------------------------------
-- The game's own pricing table and its own number formatter. Requiring beats
-- reimplementing: the rarity ladder, the mutation multipliers and GetPickupCost are all
-- in here already, and a balance patch moves them without touching this file.
--
-- ponytail: no fallback if it's missing. The billboard over each brainrot does show
-- "$N/s" and a price, so ranking off text is possible -- but it's a parser and a whole
-- second code path for a module that ships in ReplicatedStorage of every server. If the
-- require fails the toggle refuses to arm and says so, which is the honest outcome.
local Cfg, Fmt, Reb, Ownership
do
	local shared = ReplicatedStorage:WaitForChild("Shared", 10)
	local function grab(name)
		local ok, res = pcall(require, shared and shared:FindFirstChild(name))
		return ok and res or nil, res
	end
	local why
	Cfg, why = grab("BrainrotConfig")
	if not Cfg then
		warn("[fakerot] ReplicatedStorage.Shared.BrainrotConfig didn't load:", why)
	end
	Fmt = grab("FormatNumber")
	-- Optional: without it the rebirth toggle greys out and the rest still works.
	Reb = grab("RebirthConfig")
	local events = ReplicatedStorage:FindFirstChild("Events")
	Ownership = events and events:FindFirstChild("GetRebirthOwnership")
end

local function money(n)
	if Fmt then
		return "$" .. Fmt.Abbreviate(n)
	end
	return ("$%.3g"):format(n) -- only reached if FormatNumber moved; readable enough
end

local function hrp()
	local char = player.Character
	return char and char:FindFirstChild("HumanoidRootPart")
end

-- Position only, never the brainrot's own CFrame: these are rotated by their
-- WImportedRot attribute and pivoting onto one tips the character over with it.
local function tp(pos, settle)
	local char = player.Character
	if not pos or not char or not hrp() then
		return false
	end
	char:PivotTo(CFrame.new(pos + GRAB_OFFSET))
	if settle then
		local deadline = os.clock() + STREAM_TIMEOUT
		while player.GameplayPaused and os.clock() < deadline do
			task.wait()
		end
	end
	return true
end

local function cash()
	local stats = player:FindFirstChild("leaderstats")
	local c = stats and stats:FindFirstChild("Cash")
	return c and c.Value or 0
end

-- What you're already carrying. The bought brainrot arrives as a Tool parented straight
-- to the Character (RequiresHandle=false, so your hands look empty) -- that Tool is the
-- only thing that says the server took your money.
local function held()
	local char = player.Character
	if not char then
		return 0, nil
	end
	local n, first = 0, nil
	for _, inst in ipairs(char:GetChildren()) do
		if inst:IsA("Tool") and inst:GetAttribute("IsBrainrot") then
			n += 1
			first = first or inst
		end
	end
	return n, first
end

local function carryCap()
	return player:GetAttribute("CarryCapacity") or 1
end

-- Found by attribute, not by index: which PlotN you get is whatever was free when you
-- joined, and the game's own getMyPlot does exactly this.
local function myPlot()
	local plots = workspace:FindFirstChild("Plots")
	for _, plot in ipairs(plots and plots:GetChildren() or {}) do
		if plot:GetAttribute("OwnerUserId") == player.UserId then
			return plot
		end
	end
	return nil
end

-- Where to land. SpawnLocation is the plot's own front door -- it's where the game
-- respawns you -- and CollectAllZone is the backup because every plot has one. A Plot is
-- a Folder, so there is no pivot to fall back to past that: nil means "say so".
local function plotSpot()
	local plot = myPlot()
	local part = plot and (plot:FindFirstChild("SpawnLocation") or plot:FindFirstChild("CollectAllZone"))
	return part and part:IsA("BasePart") and part.Position or nil
end

-- Rarity floor list, built off the config's own ladder rather than a hardcoded order --
-- a new tier between Celestial and OG shows up here with nothing to edit.
local RARITIES, RANK = { "Any" }, {}
if Cfg then
	local sorted = table.clone(Cfg.Rarities)
	table.sort(sorted, function(a, b)
		return a.Rank < b.Rank
	end)
	for _, r in ipairs(sorted) do
		table.insert(RARITIES, r.Name)
		RANK[r.Name] = r.Rank
	end
end

-- rebirth --------------------------------------------------------------------
-- What the NEXT rebirth still wants, as name -> how many short. Refreshed on its own
-- slow beat below; the loop and the panel both just read `needs`.
-- `needs` is the lookup the sort uses; `needList` is the same set in the config's own
-- order, because the row is rebuilt twice a second and pairs() order would make it
-- shuffle its own words in front of you.
local needs, needList, needsLine = {}, {}, "..."

local function refreshNeeds()
	local level = player:GetAttribute("RebirthLevel") or 0
	local lvl = Reb and Reb.Levels[level + 1]
	if not lvl then
		needs, needList = {}, {}
		needsLine = Reb and "nothing left to rebirth into" or "RebirthConfig didn't load"
		return
	end

	-- The server's own tally, not a guess off what's on the plot: it's the number the
	-- rebirth button itself gates on, so it's the only one worth believing.
	local owned = {}
	if Ownership then
		local ok, res = pcall(function()
			return Ownership:InvokeServer()
		end)
		if ok and type(res) == "table" then
			owned = res
		end
	end

	local out, missing = {}, {}
	for _, req in ipairs(lvl.RequiredBrainrots or {}) do
		local short = (req.Count or 1) - (owned[req.ID] or 0)
		if short > 0 then
			out[req.ID] = short
			table.insert(missing, req.ID)
		end
	end
	needs, needList = out, missing

	local gap = (lvl.RequiredCash or 0) - cash()
	local cashPart = gap > 0 and (money(gap) .. " short") or "cash is there"
	needsLine = ("%d -> %d: %s -- %s"):format(
		level,
		level + 1,
		#missing == 0 and "every brainrot placed" or ("still wants " .. table.concat(missing, ", ")),
		cashPart
	)
end

-- rank -----------------------------------------------------------------------
-- One pass over the field. Everything the panel wants to show and everything the loop
-- wants to decide on comes out of here, so there's one place that knows the shape.
-- On by default: the rebirth blockers are the only buys that unlock anything, so
-- "clear those, otherwise take the best $/s I can pay for" is the sane standing order.
-- Costs nothing when RebirthConfig didn't load -- `needs` stays empty and no entry is
-- ever flagged, which is the same list as off.
local rebirthFirst = true -- written by the rebirth toggle

local function scan()
	local out, unknown = {}, 0
	local folder = workspace:FindFirstChild("ActiveItems")
	if not (folder and Cfg) then
		return out, unknown
	end
	for _, model in ipairs(folder:GetChildren()) do
		if model:IsA("Model") and model:GetAttribute("IsBrainrot") and model.PrimaryPart then
			local mut = model:GetAttribute("Mutation") or "Normal"
			local info = Cfg.Items[model.Name]
			if info then
				local mult = Cfg.GetMutationInfo(mut).Multiplier or 1
				table.insert(out, {
					model = model,
					name = model.Name,
					mut = mut,
					rarity = info.Rarity,
					rank = RANK[info.Rarity] or 0,
					value = info.IncomePerSecond * mult,
					cost = Cfg.GetPickupCost(model.Name, mut),
					left = model:GetAttribute("TimeLeft"),
					need = needs[model.Name] ~= nil,
				})
			else
				unknown += 1 -- a brainrot the shipped config doesn't price; never picked
			end
		end
	end
	table.sort(out, function(a, b)
		-- Rebirth blockers first when asked for, best-value inside each group. A needed
		-- one is worth a walk that its $/s alone would never justify -- level 1 wants a
		-- Common -- and this is the whole of that preference.
		if rebirthFirst and a.need ~= b.need then
			return a.need
		end
		return a.value > b.value
	end)
	return out, unknown
end

-- Which of the missing rebirth brainrots are standing in the field RIGHT NOW, and
-- whether you could pay for them -- built off the same scan the field row uses rather
-- than a second pass, and appended to the line refreshNeeds already wrote.
local function fieldNeeds(field, wallet)
	if #needList == 0 then
		return ""
	end
	local out = {}
	for _, e in ipairs(field) do
		if e.need then
			out[e.name] = e
		end
	end
	local here = {}
	for _, name in ipairs(needList) do
		local e = out[name]
		if e then
			table.insert(here, e.cost <= wallet and name or ("%s (%s, can't pay)"):format(name, money(e.cost)))
		end
	end
	if #here == 0 then
		return " -- none of them out right now"
	end
	return " -- OUT NOW: " .. table.concat(here, ", ")
end

local function label(e)
	local tag = e.mut ~= "Normal" and (e.mut .. " ") or ""
	local flag = (rebirthFirst and e.need) and "[rebirth] " or ""
	return ("%s%s%s (%s, %s/s)"):format(flag, tag, e.name, e.rarity, money(e.value))
end

-- farm -----------------------------------------------------------------------
-- The shell is built below, so the rows the loop writes to are declared here and filled
-- in there. say() no-ops until then, which is what makes the order legal.
local statusRow, fieldRow, lastRow, needsRow, buyToggle
local running = true
local buying, bought, placed = false, 0, 0
-- Generation counter. `buying` alone isn't enough: toggling off then on inside one CYCLE
-- wait leaves the sleeping thread alive, and it wakes to find buying == true again and
-- carries on beside the new one -- two loops driving one character.
local buyGen = 0
-- Off by default. It works, but it decides where your brainrots go, and that's a call
-- worth leaving with the person whose plot it is -- turn it on for an unattended run.
local autoPlace = false
local minRank = 0 -- 0 is "Any"; written by the dropdown
local grabTime = GRAB_TIME
local goHome = true -- ride back to the plot after each buy; written by its toggle

local function say(msg)
	if statusRow then
		statusRow:SetDesc(msg)
	end
end

local function fire(prompt)
	prompt.RequiresLineOfSight = false -- client-side only, but the client is what gates it
	if fireproximityprompt then
		fireproximityprompt(prompt, 1)
	else
		-- ponytail: no executor globals -- the honest hold, which needs you in range.
		prompt:InputHoldBegin()
		task.wait(prompt.HoldDuration + 0.1)
		prompt:InputHoldEnd()
	end
end

-- The prompt is reparented every frame onto _ClientUIAnchor, a bare part the wander
-- client keeps at the brainrot's untilted position -- so that anchor, when it exists, is
-- both where the prompt is and the cleanest thing to aim at.
local function aimAt(model)
	local anchor = model:FindFirstChild("_ClientUIAnchor")
	if anchor and anchor:IsA("BasePart") then
		return anchor.Position
	end
	return model:GetPivot().Position
end

-- A slot you can actually put something in. Both tests are the game's own, lifted from
-- TycoonInteractions.refreshSlot: Transparency > 0.9 is how it recognises a slot your
-- rebirth level hasn't unlocked (it disables the prompt on exactly that), and a
-- PlacedBrainrot child is how it recognises an occupied one.
--
-- Lowest free number wins, and that's not a preference -- every slot pays the same.
-- PositionMultipliers scales a brainrot by its place in its RARITY ROSTER, which is
-- baked into Items[name].IncomePerSecond long before a slot is involved.
local function freeSlot()
	local plot = myPlot()
	local slots = plot and plot:FindFirstChild("Slots")
	if not slots then
		return nil
	end
	local best, bestN
	for _, slot in ipairs(slots:GetChildren()) do
		local n = tonumber(tostring(slot.Name):match("^Slot(%d+)$"))
		if
			n
			and slot:IsA("BasePart")
			and slot.Transparency <= 0.9
			and not slot:FindFirstChild("PlacedBrainrot")
			and slot:FindFirstChild("SlotPrompt")
			and (not bestN or n < bestN)
		then
			best, bestN = slot, n
		end
	end
	return best, bestN
end

-- Confirmed by the Tool leaving your Character, which is the mirror of the buy: the
-- server moving it is the only thing that means it took.
local function place(tool)
	local slot, n = freeSlot()
	if not slot then
		return false, "every unlocked slot is full"
	end
	local prompt = slot:FindFirstChild("SlotPrompt")
	-- refreshSlot turns this on when it notices you're carrying, off a ChildAdded it may
	-- not have seen yet. Enabled is a client-side gate on a client-side fire, so setting
	-- it ourselves costs nothing and removes the race.
	prompt.Enabled = true
	local char = player.Character
	local deadline = os.clock() + PLACE_TIME
	local arriving = true
	repeat
		local root = hrp()
		if arriving or not root or (root.Position - slot.Position).Magnitude > GRAB_REACH then
			tp(slot.Position, arriving)
			arriving = false
		end
		fire(prompt)
		task.wait(FIRE_STEP)
	until tool.Parent ~= char or os.clock() > deadline
	return tool.Parent ~= char, "slot " .. tostring(n) .. " wouldn't take it"
end

-- Returns true only when a Tool actually landed. The model leaving ActiveItems is NOT
-- the confirm: TimeLeft runs these out from under you and an expiry looks exactly like a
-- purchase from the folder's side.
local function buy(entry)
	local model = entry.model
	local before = held()
	local deadline = os.clock() + grabTime
	local arriving = true
	repeat
		if not model.Parent then
			return false -- despawned mid-approach; the caller re-ranks
		end
		local root = hrp()
		local aim = aimAt(model)
		if arriving or not root or (root.Position - aim).Magnitude > GRAB_REACH then
			tp(aim, arriving)
			arriving = false
		end
		local prompt = model:FindFirstChildWhichIsA("ProximityPrompt", true)
		if prompt then
			fire(prompt)
		end
		task.wait(FIRE_STEP)
	until held() > before or os.clock() > deadline
	return held() > before
end

local function cycle()
	if not hrp() then
		say("no character -- waiting for respawn")
		repeat
			task.wait(0.2)
		until hrp() or not (buying and running)
		return
	end

	local carried, tool = held()
	if carried >= carryCap() then
		-- Emptying your hands IS the loop -- CarryCapacity is 1, so every buy after the
		-- first is blocked until this lands. Handled here rather than tacked onto the buy
		-- path so it also recovers a brainrot you were already holding when you armed it.
		if autoPlace and tool then
			local name = tool.Name -- read it before the server takes the Tool away
			local ok, why = place(tool)
			if ok then
				placed += 1
				say(("placed %s -- %d placed"):format(name, placed))
				refreshNeeds() -- placing is what ticks a rebirth requirement, not buying
			else
				say("can't place " .. name .. " -- " .. why)
				task.wait(IDLE)
			end
			return
		end
		say(("hands full -- carrying %s. Place it, then this picks up again"):format(tool and tool.Name or "one"))
		task.wait(IDLE)
		return
	end

	local field = scan()
	local wallet = cash()
	local best, blocked
	for _, e in ipairs(field) do
		-- A rebirth blocker is exempt from the floor: the thing you're stuck on is
		-- routinely far below the rarity you'd otherwise bother with.
		if e.rank >= minRank or (rebirthFirst and e.need) then
			if e.cost <= wallet then
				best = e
				break
			end
			blocked = blocked or e -- the best thing you're short for, worth naming
		end
	end

	if not best then
		if blocked then
			say(("nothing affordable -- best is %s at %s, you have %s"):format(label(blocked), money(blocked.cost), money(wallet)))
		elseif #field == 0 then
			say("field is empty -- waiting for a spawn")
		else
			say(("%d out, none at %s or above"):format(#field, RARITIES[minRank + 1] or "that rarity"))
		end
		task.wait(IDLE)
		return
	end

	say("going for " .. label(best))
	if buy(best) then
		bought += 1
		if lastRow then
			lastRow:SetDesc(("%s for %s -- %d bought, %d placed"):format(label(best), money(best.cost), bought, placed))
		end
		if autoPlace then
			-- No trip to the plot spawn: the next cycle's hands-full branch teleports
			-- straight to the slot, and stopping halfway is a hop for nothing.
			say("got it -- placing")
		elseif goHome then
			local spot = plotSpot()
			if spot then
				tp(spot, true)
				say("got it -- at your plot, hold a free slot's prompt to place it")
			else
				say("got it -- no plot found under your UserId, place it yourself")
			end
		else
			say("got it -- place it on your plot")
		end
	else
		say("missed " .. best.name .. " -- it expired, or the server refused the buy")
	end
	task.wait(CYCLE)
end

local function startBuying()
	if buying then
		return
	end
	buying = true
	bought = 0
	buyGen += 1
	local mine = buyGen
	task.spawn(function()
		while buying and running and buyGen == mine do
			local ok, err = pcall(cycle)
			if not ok then
				-- A model can die between the scan and the reach for it, and indexing the
				-- corpse throws. Restart the sweep rather than killing the loop.
				warn("[fakerot]", err)
				task.wait(CYCLE)
			end
		end
	end)
end

-- collect --------------------------------------------------------------------
-- Every occupied slot has its own SlotN_Collector pad beside it, and walking over one
-- pays that slot out. firetouchinterest reaches the server's Touched handler without
-- moving you, so a sweep is every pad at once from wherever you happen to be standing --
-- no lap of the plot, and it stacks with the buy loop driving your character elsewhere.
--
-- CollectAllZone is swept too. It's the gamepass version of the same thing (COLLECT_ALL,
-- player attribute OwnsCollectAllPass) and costs nothing to touch without the pass.
--
-- ponytail: begin every pad, ONE gap, then end every pad -- the server sees the same
-- begin/end pairs it would from a walk, and thirty slots stop costing thirty gaps.
local firetouch = firetouchinterest
local collecting, collectRow, collected = false, nil, 0
local TOUCH_GAP = 0.05
local SETTLE_CREDIT = 0.3 -- let the payout land before reading Cash back

local function collectPads()
	local plot = myPlot()
	if not plot then
		return {}
	end
	local pads = {}
	local slots = plot:FindFirstChild("Slots")
	for _, p in ipairs(slots and slots:GetChildren() or {}) do
		if p:IsA("BasePart") and p.Name:match("_Collector$") then
			table.insert(pads, p)
		end
	end
	local zone = plot:FindFirstChild("CollectAllZone")
	if zone and zone:IsA("BasePart") then
		table.insert(pads, zone)
	end
	return pads
end

-- Returns cash gained and pads touched, or nil when there was nothing to touch WITH --
-- a missing character isn't the plot's fault and shouldn't read as a plot error.
local function collect()
	local root = hrp()
	if not (root and firetouch) then
		return nil
	end
	local pads = collectPads()
	if #pads == 0 then
		return nil
	end
	local before = cash()
	for _, pad in ipairs(pads) do
		pcall(firetouch, root, pad, 0)
	end
	task.wait(TOUCH_GAP)
	for _, pad in ipairs(pads) do
		pcall(firetouch, root, pad, 1)
	end
	-- The credit is a server round trip, so the delta is only readable after it lands.
	-- It's also the ONLY honest check that any of this worked: if the server distance-
	-- checks these pads, every sweep reads 0 and the row says so instead of lying.
	task.wait(SETTLE_CREDIT)
	-- Clamped, because the buy loop can spend inside this window and a purchase would
	-- otherwise read as a negative take. A sweep that genuinely collected nothing and
	-- one that was outspent both land on 0, which is the right amount of precision for
	-- a status row -- Cash itself is the real number.
	return math.max(0, cash() - before), #pads
end

-- The field row runs whether or not the loop does -- it's the "what's out there right
-- now" readout, and it's how you tell an empty field from a broken scan.
task.spawn(function()
	while running do
		local field, unknown = scan()
		local wallet = cash()

		-- needsLine is the slow half (a server round trip, written below and by cycle()
		-- after a buy); fieldNeeds is the fast half off the scan we just did. Joining
		-- them here means the row answers "is the thing I'm stuck on actually out there"
		-- twice a second without a second round trip.
		if needsRow then
			needsRow:SetDesc(needsLine .. fieldNeeds(field, wallet))
		end

		if fieldRow then
			if #field == 0 then
				fieldRow:SetDesc(Cfg and "field is empty" or "BrainrotConfig didn't load -- see F9")
			else
				local top = field[1]
				local afford = 0
				for _, e in ipairs(field) do
					if e.cost <= wallet then
						afford += 1
					end
				end
				fieldRow:SetDesc(
					("%d out, %d affordable%s -- best is %s at %s, you have %s"):format(
						#field,
						afford,
						unknown > 0 and (", " .. unknown .. " unpriced") or "",
						label(top),
						money(top.cost),
						money(wallet)
					)
				)
			end
		end
		task.wait(POLL)
	end
end)

-- The one server round trip in this script, on its own slow beat. Runs whether or not
-- the rebirth toggle is on: knowing what you're blocked on is worth showing either way.
task.spawn(function()
	while running do
		pcall(refreshNeeds)
		task.wait(NEED_POLL)
	end
end)

-- Its own thread, so collecting never waits on a buy and a buy never waits on a sweep.
task.spawn(function()
	while running do
		if collecting then
			local ok, gained, pads = pcall(collect)
			if not ok then
				warn("[fakerot] collect", gained)
			elseif collectRow then
				if gained == nil then
					collectRow:SetDesc(
						firetouch and "nothing to sweep -- no character, or no plot under your UserId"
							or "your executor has no firetouchinterest, so this can't work"
					)
				else
					collected += gained
					collectRow:SetDesc(
						gained > 0
								and ("+%s off %d pads -- %s collected"):format(money(gained), pads, money(collected))
							or ("nothing owed off %d pads -- %s collected so far"):format(pads, money(collected))
					)
				end
			end
		end
		task.wait(COLLECT_POLL)
	end
end)

-- shell ----------------------------------------------------------------------
-- ponytail: no hand-rolled widget kit. Topbar, icon, bubble, live game name and the
-- shade live in panel.lua, so a restyle is one file and not seventeen. Fetched here
-- rather than installed by the loader, so this file still pastes and runs on its own.
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()

local Window, WindUI = panel({
	game = "Fake a Brainrot", -- fallback until the live name lands
	folder = "FakeRot", -- renaming it later orphans configs already saved in-game
	size = UDim2.fromOffset(480, 380),
	key = KEY_TOGGLE,
})
if not Window then
	return -- panel.lua already said why
end

local Tab = Window:Tab({ Title = "主功能", Icon = "solar:home-2-bold" })

local function card(title, desc, icon)
	return Tab:Section({ Title = title, Desc = desc, Icon = icon, Box = true, BoxBorder = true, Opened = true })
end

local buyCard = card("Buy", "Best real brainrot you can afford, one at a time", "solar:cart-large-4-bold")
local rebirthCard = card("Rebirth", "The board over your plot, as a shopping list", "solar:restart-bold")
local cashCard = card("Cash", "Your plot's slot pads, touched from wherever you are", "solar:dollar-minimalistic-bold")
local tuneCard = card("Tuning", "Where you land, and how long to hold one prompt", "solar:tuning-2-bold")

-- Above the toggle on purpose: it's the setting you pick BEFORE arming the loop, and
-- reading the panel top-to-bottom should read as the order you use it in.
buyCard:Dropdown({
	Title = "最低稀有度",
	Desc = "Skips anything below this, so a rich account stops crossing the map for Commons",
	Values = RARITIES,
	Value = "Any",
	Callback = function(picked)
		minRank = RANK[picked] or 0
	end,
})

buyToggle = buyCard:Toggle({
	Title = "自动购买",
	Desc = "Ranks workspace.ActiveItems by $/s and buys the best one your cash covers",
	Value = false,
	Callback = function(state)
		-- Set() below fires this callback again, so the off branch has to be re-entrant.
		if not state then
			if buying then
				say("stopped -- " .. bought .. " bought")
			end
			buying = false
			return
		end
		if not Cfg then
			buyToggle:Set(false)
			WindUI:Notify({ Title = "伪装成大脑轮盘", Content = "BrainrotConfig didn't load -- see F9.", Image = "x" })
			return
		end
		startBuying()
	end,
})

buyCard:Toggle({
	Title = "自动放置",
	Desc = "Off, the loop stops with it in your hands. On, it takes the lowest free slot and keeps going",
	Value = false,
	Callback = function(state)
		autoPlace = state
	end,
})

statusRow = buyCard:Paragraph({ Title = "状态", Desc = "idle" })
fieldRow = buyCard:Paragraph({ Title = "田地", Desc = "..." })
lastRow = buyCard:Paragraph({ Title = "最后购买", Desc = "nothing yet" })

buyCard:Button({
	Title = "立即购买最佳",
	Desc = "One pass, without arming the loop",
	Callback = function()
		if buying then
			say("the loop already has it")
			return
		end
		task.spawn(function()
			local ok, err = pcall(cycle)
			if not ok then
				warn("[fakerot]", err)
				say("that pass errored -- see F9")
			end
		end)
	end,
})

rebirthCard:Toggle({
	Title = "先重生",
	Desc = "Wants it, can pay for it -> buy that. Otherwise the best $/s you can afford",
	Value = true,
	Callback = function(state)
		rebirthFirst = state and Reb ~= nil
		if state and not Reb then
			WindUI:Notify({ Title = "伪装成大脑轮盘", Content = "RebirthConfig didn't load -- see F9.", Image = "x" })
		end
	end,
})

needsRow = rebirthCard:Paragraph({ Title = "需要", Desc = "..." })

cashCard:Toggle({
	Title = "自动收取",
	Desc = "Sweeps every slot pad on your plot every " .. COLLECT_POLL .. "s. Runs alongside the buy loop",
	Value = false,
	Callback = function(state)
		collecting = state
		if state and not firetouch then
			WindUI:Notify({
				Title = "伪装成大脑轮盘",
				Content = "No firetouchinterest -- your executor can't do this.",
				Image = "x",
			})
		end
	end,
})

cashCard:Button({
	Title = "立即收取",
	Desc = "One sweep, without arming the loop",
	Callback = function()
		task.spawn(function()
			local ok, gained, pads = pcall(collect)
			if not ok or gained == nil then
				say("nothing to sweep -- no character, no plot, or no firetouchinterest")
				return
			end
			collected += gained
			say(("swept %d pads for %s"):format(pads, money(gained)))
		end)
	end,
})

collectRow = cashCard:Paragraph({ Title = "已收集", Desc = "nothing yet" })

tuneCard:Toggle({
	Title = "购买后前往地块",
	Desc = "Drops you on your plot's spawn with it in hand, so placing is one prompt away",
	Value = true,
	Callback = function(state)
		goHome = state
	end,
})

tuneCard:Button({
	Title = "前往我的地块",
	Desc = "Same hop, on demand",
	Callback = function()
		local spot = plotSpot()
		if not spot then
			say("no plot in workspace.Plots carries your UserId")
			return
		end
		say(tp(spot, true) and "at your plot" or "no character")
	end,
})

tuneCard:Slider({
	Title = "按住时间",
	Desc = "Seconds on one prompt before giving up and re-ranking. Raise it if buys keep missing",
	Value = { Min = 1, Max = 10, Default = GRAB_TIME },
	Step = 0.5,
	Callback = function(v)
		grabTime = tonumber(v) or GRAB_TIME
	end,
})

-- close ----------------------------------------------------------------------
-- The red topbar button destroys the window after WindUI's own confirm dialog, so
-- teardown hangs off OnDestroy and both exits share it. ponytail: rerun to come back.
local function shutdown()
	running, buying = false, false
end

Window:OnDestroy(shutdown)

if getgenv then
	getgenv().fakeRotStop = function()
		shutdown()
		Window:Destroy()
	end
end
