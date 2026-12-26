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

--[[ Fake an Egg -- grab real eggs, bank, hatch, place, feed (97289366402005)
     PlaceVersion 528

     GRAB   : glides to the best real egg you can pay for (ticked rarities, highest price first), buys it
              (EggEvent "Buy", through the egg's own BuyPrompt handler so the game supplies the id), and glides
              into the base's Collect volume. The server sets Carrying = <egg> on the buy and drops the egg into
              a free nest once you stand in Collect, so "place egg" needs nothing sent. The Spawn pad is just
              outside Collect: landing there clears Carrying too but the egg goes back to the floor, so a bank
              is confirmed by a nest's Egg appearing, never by Carrying. One egg at a time; no trip while every
              nest is full.
     FAKES  : a disguised player has Disguised = true and FakeLanded = true, and their body sits ~3 studs from
              the egg model they are faking. Any egg with a disguised player within FAKE_RADIUS is skipped.
     HATCH  : player.Nests.<n> holds Egg / HatchAt. When HatchAt has passed, glides beside the base's nest <n>
              and fires OpenBlockEvent(n): Hatches +1, the nest frees, the animal lands in the bag. Range-gated:
              the same call from ~100 studs did nothing.
     PLACE  : the game's own Equip Best (EquipBestEvent) whenever an animal sits in the bag.
     FEED   : buys the ticked foods while the shop has stock (FoodEvent "Buy" works from anywhere, probed at 62
              studs), then glides to your feeder and Fills (refused at 97 studs, taken at 5). A Fill raised
              FeederLevel 2 -> 3 and income +9%.

     Probed and dead (do not re-probe):
       OpenBlockEvent(nest) from ~100 studs    nothing happened
       FoodEvent "Fill" from 97 studs          nothing happened
       Buy while already Carrying              ignored
     Not wired (Robux): SkipBoxEvent (Skip Timer), FoodEvent "BuyRobux", ScannerEvent "BuyRobux".
     Movement: a per-Heartbeat glide at GLIDE_SPEED. A 10-stud CFrame jump was reverted; glides held to 3000
                studs/s on short legs, but 3000 was pulled back once on a 150-stud leg. 250 studs/s ran 7 egg
                trips clean, then a pulled-back trip home retried 3x at once and was KICKED ("unusual movements",
                2026-11-01). 120 studs/s and a 35 studs/s average with 400-stud bursts were kicked the same way,
                each at ~27s: the server averages movement over about half a minute. So trips glide at the
                game's own WalkSpeed (30), and a pull-back is never retried at once (PULL_REST).

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().fakeEggStop() ]]

-- config ---------------------------------------------------------------------
-- studs/s, the game's own WalkSpeed. "Unusual movements" kicked at ~27s three times: 250 and 120 studs/s
-- glides, and a 35 studs/s average with 400-stud bursts (~1400 studs in 28s). Raise only with a soak to prove it.
local GLIDE_SPEED = 30
local GLIDE_MIN = 20
local GLIDE_CAP = 20 -- one glide leg gives up after this long (the farthest egg is ~250 studs, ~8s)
local PULL_REST = 4 -- after a pull-back nothing moves the body for this long; retrying at once is what got kicked
local FAKE_RADIUS = 7 -- studs between an egg and a disguised player that marks it fake (seen at 3.3)
local EXPIRE_MARGIN = 3 -- skip an egg with fewer seconds than this left on its CountdownEnd
local BUY_CONFIRM = 1.2 -- Carrying must show up inside this after the buy, re-firing every BUY_GAP
local BUY_GAP = 0.25
local BANK_CONFIRM = 4 -- Carrying must clear inside this once home
local EGG_BENCH = 20 -- an egg the server refused sits out this long
local GRAB_BEAT = 0.3
local HATCH_BEAT = 1
local HATCH_CONFIRM = 2 -- the nest's Egg must clear inside this after OpenBlockEvent
local HATCH_BACKOFF = 5
local EQUIP_GAP = 3 -- between Equip Best presses
local FEED_BEAT = 5
local FEED_BACKOFF = 60 -- a Fill that ate nothing is not retried for this long (feeder full)
local FILL_GAP = 0.9 -- between Fills; a Fill right after the last was ignored, 0.85s apart was taken (hand play)
local FOOD_KEEP = 3 -- buy food only while fewer than this sit in the bag (a stuck feeder stacked 18 otherwise)
local NEST_SIDE = Vector3.new(4, 3, 0) -- stand here relative to a nest (OpenBlock prompt range is 10)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().fakeEggStop then
	getgenv().fakeEggStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[fakeegg]", ...)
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
	n = tonumber(n) or 0
	local i = 1
	while n >= 1000 and i < #SUFFIX do
		n /= 1000
		i += 1
	end
	return ("%.3g"):format(n) .. SUFFIX[i]
end
assert(fmt(25000) == "25K" and fmt(1500) == "1.5K" and fmt(100) == "100", "fmt")

-- game -----------------------------------------------------------------------
local ok, Eggs, Food = pcall(function()
	return require(ReplicatedStorage:WaitForChild("Eggs", 15)), require(ReplicatedStorage:WaitForChild("Food", 15))
end)
if not ok then
	warn("[fakeegg] the game's modules did not load:", Eggs)
	return
end
local RE = ReplicatedStorage:WaitForChild("RemoteEvents")
local OpenBlockEvent, EquipBestEvent, FoodEvent =
	RE:WaitForChild("OpenBlockEvent"), RE:WaitForChild("EquipBestEvent"), RE:WaitForChild("FoodEvent")
local cash = player:WaitForChild("leaderstats"):WaitForChild("Cash")
local nestData = player:WaitForChild("Nests")

local function root()
	local c = player.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

local function myBase()
	local bases = workspace:FindFirstChild("Bases")
	local b = bases and bases:FindFirstChild(tostring(player:GetAttribute("Base")))
	return b
end

-- travel ----------------------------------------------------------------------
-- A per-Heartbeat lerp with the velocity zeroed: the server sees a steady speed instead of a jump (a 10-stud
-- CFrame jump was reverted). A pull-back (the body 10+ studs off the line we wrote, 3 frames running) lowers
-- the speed for the rest of the session.
local glideSpeed = GLIDE_SPEED
local function glideTo(pos, stopped)
	local t0, last, pulled = os.clock(), nil, 0
	while os.clock() - t0 < GLIDE_CAP do
		if stopped and stopped() then
			return false, "stopped"
		end
		local dt = RunService.Heartbeat:Wait()
		local r = root()
		if not r then
			return false, "dead"
		end
		local cur = r.Position
		if last then
			pulled = (cur - last).Magnitude > 10 and pulled + 1 or 0
			if pulled >= 3 then
				glideSpeed = math.max(GLIDE_MIN, glideSpeed * 0.7)
				log("glide pulled back, speed now", math.floor(glideSpeed))
				return false, "pulled"
			end
		end
		local d = pos - cur
		if d.Magnitude < 3 then
			r.AssemblyLinearVelocity = Vector3.zero
			return true
		end
		local nxt = cur + d.Unit * math.min(d.Magnitude, glideSpeed * dt)
		r.CFrame = CFrame.new(nxt) * (r.CFrame - r.CFrame.Position)
		r.AssemblyLinearVelocity = Vector3.zero
		last = nxt
	end
	return false, "timeout"
end

-- One leg, no retries: a pull-back means the server is already correcting us, so the body rests PULL_REST
-- (inside the caller's claim, so no other errand moves it either) and the errand comes round on its next beat.
local function goTo(pos, stopped)
	local arrived, why = glideTo(pos, stopped)
	if why == "pulled" or why == "timeout" then
		task.wait(PULL_REST)
	end
	return arrived, why
end

-- The character belongs to one errand at a time. Returns whether fn ran, not whether it worked;
-- released on every path including a throw.
local busy = false
local function claim(fn)
	if busy then
		return false
	end
	busy = true
	local okRun, err = pcall(fn)
	busy = false
	if not okRun then
		warn("[fakeegg] errand threw:", err)
	end
	return true
end

-- loops -----------------------------------------------------------------------
-- One row per toggle; the generation counter lives in the row, so off-then-on inside a beat never leaves two threads.
local loops = {}
local function makeLoop(name, beat, body)
	local row = { on = false, gen = 0 }
	loops[name] = row
	row.set = function(on)
		row.gen += 1
		local mine = row.gen
		row.on = on
		if not on then
			return
		end
		local function alive()
			return row.on and row.gen == mine
		end
		task.spawn(function()
			while alive() do
				local good, err = pcall(body, alive)
				if not good then
					warn("[fakeegg] " .. name .. " pass threw:", err)
				end
				task.wait(beat)
			end
		end)
	end
	return row
end

local stats = { grabbed = 0, refused = 0, hatched = 0, fed = 0, bought = 0 }

-- grab ------------------------------------------------------------------------
local rarityOn = {}
local RARITY_ORDER = {}
do
	local seenR = {}
	for _, cfg in pairs(Eggs.ByName) do
		if cfg.rarityType and not seenR[cfg.rarityType] then
			seenR[cfg.rarityType] = true
			RARITY_ORDER[#RARITY_ORDER + 1] = cfg.rarityType
		end
	end
	-- cheapest rarity first, by the cheapest egg of each
	local low = {}
	for _, cfg in pairs(Eggs.ByName) do
		low[cfg.rarityType] = math.min(low[cfg.rarityType] or math.huge, cfg.price or math.huge)
	end
	table.sort(RARITY_ORDER, function(a, b)
		return low[a] < low[b]
	end)
end

local maxPct = 100 -- an egg may cost at most this % of your cash
local skipFakes = true
local bench = {} -- egg model -> os.clock() it may be tried again

local function disguisedSpots()
	local spots = {}
	for _, pl in ipairs(Players:GetPlayers()) do
		local c = pl ~= player and pl:GetAttribute("Disguised") and pl.Character
		local r = c and c:FindFirstChild("HumanoidRootPart")
		if r then
			spots[#spots + 1] = r.Position
		end
	end
	return spots
end

local function isFake(pos, spots)
	for _, s in ipairs(spots) do
		if Vector3.new(pos.X - s.X, 0, pos.Z - s.Z).Magnitude < FAKE_RADIUS then
			return true
		end
	end
	return false
end
assert(isFake(Vector3.new(0, 10, 0), { Vector3.new(3, 13, 1) }) and not isFake(Vector3.new(0, 10, 0), { Vector3.new(20, 13, 0) }), "isFake")

-- live Price (the server re-sends it when an admin halves prices) over the config price
local function eggPrice(m)
	local cfg = Eggs.ByName[m:GetAttribute("BaseName") or m.Name]
	return m:GetAttribute("Price") or (cfg and cfg.price), cfg
end

local function pickEgg()
	local folder = workspace:FindFirstChild("ClientEggs")
	if not folder then
		return nil, "no ClientEggs"
	end
	local now, clock = workspace:GetServerTimeNow(), os.clock()
	local spots = skipFakes and disguisedSpots() or {}
	local budget = cash.Value * maxPct / 100
	local best, bestPrice, fakes, poor = nil, -1, 0, 0
	for _, m in ipairs(folder:GetChildren()) do
		if m:GetAttribute("IsEgg") and (bench[m] or 0) < clock then
			local price, cfg = eggPrice(m)
			local landed = (m:GetAttribute("LandT") or math.huge) <= now
			local fresh = (m:GetAttribute("CountdownEnd") or 0) > now + EXPIRE_MARGIN
			if price and cfg and landed and fresh and rarityOn[cfg.rarityType] then
				if isFake(m:GetPivot().Position, spots) then
					fakes += 1
				elseif price > budget then
					poor += 1
				elseif price > bestPrice then
					best, bestPrice = m, price
				end
			end
		end
	end
	if not best then
		return nil, ("no egg (%d fake, %d too dear)"):format(fakes, poor)
	end
	return best, bestPrice
end

-- Fire the egg's own BuyPrompt handler: it builds the Buy call with the egg's id, which lives only in the
-- Eggs controller's local table. It scans instead of buying while a scanner is held, so nothing is held.
local function pressBuy(m)
	local prompt = m:FindFirstChild("BuyPrompt", true)
	if not prompt then
		return false
	end
	local fired = false
	for _, c in ipairs(getconnections(prompt.Triggered)) do
		if c.Function then
			pcall(c.Function)
			fired = true
		end
	end
	return fired
end

local function carrying()
	return player:GetAttribute("Carrying")
end

-- The middle of the base's Collect volume, at standing height. The Spawn pad sits just OUTSIDE it: landing there
-- cleared Carrying too, but the egg went back to the floor instead of into a nest (4 trips, 0 nests filled).
local function homeSpot()
	local b = myBase()
	local c = b and b:FindFirstChild("Collect")
	local s = b and b:FindFirstChild("Spawn")
	return c and s and Vector3.new(c.Position.X, s.Position.Y + 3, c.Position.Z)
end

local function eggsInNests()
	local n = 0
	for _, nest in ipairs(nestData:GetChildren()) do
		if nest:GetAttribute("Egg") then
			n += 1
		end
	end
	return n
end

-- true only when a nest took the egg; Carrying clearing alone also happens when the egg is dropped
local function bankHome(alive)
	local home = homeSpot()
	if not home then
		return false
	end
	local before = eggsInNests()
	goTo(home, function()
		return not alive()
	end)
	local t0 = os.clock()
	while (carrying() or eggsInNests() <= before) and os.clock() - t0 < BANK_CONFIRM do
		task.wait(0.1)
	end
	return eggsInNests() > before
end

local grab = makeLoop("grab", GRAB_BEAT, function(alive)
	if busy then
		return
	end
	if carrying() then
		claim(function()
			say("carrying " .. tostring(carrying()) .. ", going home")
			bankHome(alive)
		end)
		return
	end
	if (player:GetAttribute("FreeNests") or 0) <= 0 then
		say("every nest is full")
		return
	end
	local m, price = pickEgg()
	if not m then
		say(price)
		return
	end
	claim(function()
		local name = m:GetAttribute("BaseName") or m.Name
		local variant = m:GetAttribute("Variant")
		say(("grab %s%s for %s"):format(variant and (variant .. " ") or "", name, fmt(price)))
		local stopped = function()
			return not alive() or not m.Parent
		end
		if not goTo(m:GetPivot().Position + Vector3.new(0, 3, 0), stopped) then
			bench[m] = os.clock() + EGG_BENCH
			return
		end
		local t0 = os.clock()
		while not carrying() and m.Parent and os.clock() - t0 < BUY_CONFIRM do
			local r = root()
			if r then -- eggs hop around; stay on top of it
				r.CFrame = CFrame.new(m:GetPivot().Position + Vector3.new(0, 3, 0)) * (r.CFrame - r.CFrame.Position)
			end
			if not pressBuy(m) then
				first("no-prompt", name)
				break
			end
			task.wait(BUY_GAP)
		end
		if not carrying() then
			stats.refused += 1
			bench[m] = os.clock() + EGG_BENCH
			log(("refused %s for %s (cash %s, egg %s)"):format(name, fmt(price), fmt(cash.Value), m.Parent and "still there" or "gone"))
			return
		end
		stats.bought += 1
		if bankHome(alive) then
			stats.grabbed += 1
			log(("banked %s%s (%s), %d grabbed"):format(variant and (variant .. " ") or "", name, fmt(price), stats.grabbed))
		else
			log(("WARN %s not banked (carrying %s, nests %d)"):format(name, tostring(carrying()), eggsInNests()))
		end
	end)
end)

-- hatch -----------------------------------------------------------------------
local nestBench = {}
local hatch = makeLoop("hatch", HATCH_BEAT, function(alive)
	local now = workspace:GetServerTimeNow()
	local ready = {}
	for _, n in ipairs(nestData:GetChildren()) do
		if n:GetAttribute("Egg") and (n:GetAttribute("HatchAt") or math.huge) <= now and (nestBench[n.Name] or 0) < os.clock() then
			ready[#ready + 1] = n
		end
	end
	if #ready == 0 then
		return
	end
	local b = myBase()
	local models = b and b:FindFirstChild("Nests")
	if not models then
		return
	end
	claim(function()
		for _, n in ipairs(ready) do
			local model = models:FindFirstChild(n.Name)
			if not alive() or not model then
				break
			end
			local egg = n:GetAttribute("Egg")
			if goTo(model:GetPivot().Position + NEST_SIDE, function()
				return not alive()
			end) then
				OpenBlockEvent:FireServer(n.Name)
				local t0 = os.clock()
				while n:GetAttribute("Egg") and os.clock() - t0 < HATCH_CONFIRM do
					task.wait(0.1)
				end
				if n:GetAttribute("Egg") then
					nestBench[n.Name] = os.clock() + HATCH_BACKOFF
					log("hatch refused: nest " .. n.Name .. " " .. tostring(egg))
				else
					stats.hatched += 1
					say("hatched " .. tostring(egg))
				end
			end
		end
	end)
end)

-- place -----------------------------------------------------------------------
local function animalsInBag()
	local n = 0
	for _, t in ipairs(player.Backpack:GetChildren()) do
		if t:GetAttribute("IsAnimal") then
			n += 1
		end
	end
	return n
end

local lastBagSig
local place = makeLoop("place", EQUIP_GAP, function()
	-- only when the bag changed: Equip Best on a bag it already sorted is a no-op round trip
	local sig = animalsInBag() .. ":" .. stats.hatched
	if animalsInBag() > 0 and sig ~= lastBagSig then
		lastBagSig = sig
		EquipBestEvent:FireServer()
		first("equip-best", sig)
	end
end)

-- feed ------------------------------------------------------------------------
local foodOn = {}
local FOOD_NAMES = {}
for _, f in ipairs(Food.List) do
	FOOD_NAMES[#FOOD_NAMES + 1] = f.name
end

-- food Tools stack: one Tool per kind with a Count attribute
local function foodTools()
	local out, n = {}, 0
	for _, holder in ipairs({ player.Character, player.Backpack }) do
		for _, t in ipairs(holder and holder:GetChildren() or {}) do
			if t:IsA("Tool") and t:GetAttribute("IsFood") then
				out[#out + 1] = t
				n += t:GetAttribute("Count") or 1
			end
		end
	end
	return out, n
end

local function foodInBag()
	local _, n = foodTools()
	return n
end

local feedBackoff = 0
local feed = makeLoop("feed", FEED_BEAT, function(alive)
	for _, f in ipairs(Food.List) do
		if
			foodOn[f.name]
			and foodInBag() < FOOD_KEEP
			and Food.unlocked(player, f)
			and Food.stock(player, f.name) > 0
			and cash.Value >= f.price
		then
			FoodEvent:FireServer("Buy", f.name)
			log("bought food " .. f.name .. " for " .. fmt(f.price))
			task.wait(0.4)
		end
	end
	if foodInBag() == 0 or os.clock() < feedBackoff then
		return
	end
	local anchor = workspace:FindFirstChild("FeederClient")
	anchor = anchor and anchor:FindFirstChild("FeederAnchor")
	if not anchor then
		first("no-feeder")
		return
	end
	claim(function()
		say("filling the feeder")
		if not goTo(anchor.Position + Vector3.new(0, 3, 5), function()
			return not alive()
		end) then
			return
		end
		-- The server fills with what is in hand (an animal held = nothing taken), and an accepted Fill rewrites
		-- FeederUpdated: that is the confirm, not the bag, whose stacks hide a single eaten item.
		local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		while alive() and hum do
			local tools = foodTools()
			if #tools == 0 then
				break
			end
			pcall(hum.EquipTool, hum, tools[1])
			task.wait(0.2)
			local before = player:GetAttribute("FeederUpdated")
			FoodEvent:FireServer("Fill")
			local t0 = os.clock()
			while player:GetAttribute("FeederUpdated") == before and os.clock() - t0 < 1.5 do
				task.wait(0.1)
			end
			if player:GetAttribute("FeederUpdated") == before then
				feedBackoff = os.clock() + FEED_BACKOFF
				log("feeder took nothing, calories " .. math.floor(Food.calories(player)))
				break
			end
			stats.fed += 1
			say("fed " .. tools[1].Name .. ", calories " .. math.floor(Food.calories(player)))
			task.wait(FILL_GAP)
		end
		pcall(hum.UnequipTools, hum)
	end)
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Fake an Egg", statusBar = true })
if not Window then
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "egg")
local EggBox = Tab:AddLeftGroupbox("Eggs", "egg")
local HomeBox = Tab:AddRightGroupbox("Base", "house")
local FeedBox = Tab:AddRightGroupbox("Feeder", "carrot")

EggBox:AddToggle("Grab", {
	Text = "自动抓蛋",
	Tooltip = "滑到你能支付的最佳真实蛋，购买后滑回家；服务器把它放进空巢",
	Default = false,
	Callback = grab.set,
})
EggBox:AddToggle("SkipFakes", {
	Text = "跳过伪装玩家",
	Tooltip = "里面有伪装玩家的蛋是假的：永不购买",
	Default = true,
	Callback = function(v)
		skipFakes = v
	end,
})
EggBox:AddDropdown("Rarities", {
	Text = "要抓取的稀有度",
	Tooltip = "这些蛋中，优先抓取你能支付的最贵蛋",
	Values = RARITY_ORDER,
	Default = RARITY_ORDER,
	Multi = true,
	Callback = function(picked)
		table.clear(rarityOn)
		for r in pairs(ticked(picked)) do
			rarityOn[r] = true
		end
	end,
})
for _, r in ipairs(RARITY_ORDER) do
	rarityOn[r] = true -- Default does not fire the callback, so arm by hand
end
EggBox:AddInput("MaxPct", {
	Text = "每个蛋最多现金百分比",
	Default = tostring(maxPct),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		maxPct = math.clamp(tonumber(text) or maxPct, 1, 100)
	end,
})

HomeBox:AddToggle("Hatch", {
	Text = "自动孵化",
	Tooltip = "计时结束就打开每个巢（滑到旁边：服务器需要你靠近）",
	Default = false,
	Callback = hatch.set,
})
HomeBox:AddToggle("Place", {
	Text = "自动放置动物",
	Tooltip = "背包里有孵化的动物时按游戏的装备最佳",
	Default = false,
	Callback = place.set,
})

FeedBox:AddToggle("Feed", {
	Text = "自动购买饲料并填充",
	Tooltip = "商店有库存且你能支付时购买已勾选食物，然后填满喂食器",
	Default = false,
	Callback = feed.set,
})
FeedBox:AddDropdown("Foods", {
	Text = "要购买的食物",
	Tooltip = "锁定食物（重生）在解锁前跳过",
	Values = FOOD_NAMES,
	Default = FOOD_NAMES,
	Multi = true,
	Callback = function(picked)
		table.clear(foodOn)
		for f in pairs(ticked(picked)) do
			foodOn[f] = true
		end
	end,
})
for _, f in ipairs(FOOD_NAMES) do
	foodOn[f] = true
end

local conns = {}
local nextStrip = 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	local now = os.clock()
	if now < nextStrip then
		return
	end
	nextStrip = now + 0.5
	local used = 0
	for _, n in ipairs(nestData:GetChildren()) do
		if n:GetAttribute("Egg") then
			used += 1
		end
	end
	pcall(Window.SetStatus, Window, {
		{ "Cash", fmt(cash.Value) },
		{ "Nests", used .. " busy, " .. tostring(player:GetAttribute("FreeNests")) .. " free" },
		{ "Grabbed", stats.grabbed .. (stats.refused > 0 and (" (" .. stats.refused .. " refused)") or "") },
		{ "Hatched", stats.hatched },
		{ "Fed", stats.fed },
		{ "Now", note },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

local VirtualUser = game:GetService("VirtualUser")
table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

-- last, so the autoload finds every control
Window:AddSettingsTab("FakeAnEgg", {})

-- close ----------------------------------------------------------------------
local function stopAll()
	for _, row in pairs(loops) do
		row.set(false)
	end
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().fakeEggStop = nil
end)

getgenv().fakeEggStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().fakeEggStop = nil
end
