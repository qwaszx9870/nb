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

--[[ Fish an Anime -- auto fishing, with the click half spammed instead of paced

     AUTO FISH : cast -> wait for the hook -> spam clicks -> recast, forever. It drives
                 the same three remotes the game's own Auto Fish drives, so none of this
                 needs the 500-gem unlock:

                     FishingRequestStart(pondPart, targetPos)
                        -> FishingState "Started"    the server rolled a catch time
                        -> FishingState "Hooked"     from here, clicks count
                     FishingClick()  x requiredClicks
                        -> FishingState "Completed"  rewards land -- recast

                 Half a cast is server-timed and no client shortens it: the wait for the
                 hook is PondCatchTime, rolled per cast (5-10s on the starter rod, 1-7s
                 on the good ones, capped at 12). The click half IS ours. The game paces
                 its own auto-clicker at 0.274s a click, so the starter rod's 11 clicks
                 is ~3s of standing there; per frame it's ~0.2s.

                 Measured on a Ruby Rod, though, the server sends requiredClicks=1 and
                 Hooked -> Completed takes 0.07s -- so on a rod past the first few, the
                 click half has already collapsed and what's left over the game's own
                 Auto Fish is its 0.2s restart delay and not paying 500 gems for it.
                 The wait is the cycle; see SPEED.

                 There is no instant catch to find -- Quick Fish, the button that
                 actually shortens the wait, is a 30k-gem flag the SERVER owns, and
                 casting twice to run two waits at once is answered with Denied/BUSY:
                 one fishing session per player, confirmed by fish_probe.lua.

     SPEED     : the hook wait is PondCatchTime divided by your catch-speed multiplier,
                 and that multiplier is the only lever on it. Nothing client-side moves
                 it -- the attributes it's built from are server-set and don't replicate
                 upward -- but it's farmable: the Faster Catch upgrade (UpgFasterCatch,
                 store slot T3O3) is +200% for cash, and each sacrifice is a permanent
                 +1.5x. Both beat the Quick Fish purchase, which is +1.0x.

     POND      : ponds are the PONDAREA* parts in workspace.Scripted.PondAreas, and
                 PONDAREA1 is five of them, one per island. "Nearest" picks by distance
                 to the pond SURFACE, which is the same measure the server's TOO_FAR
                 check uses. PONDAREA2 wants a rod of Strength 2000 and answers TOO_WEAK
                 below that, so it's a pick and not the default.

                 You have to be within 50 studs of the pond to cast, and moving 20 studs
                 mid-cast makes the game's own client cancel it -- so this stands still
                 and fishes from wherever you are. GO TO POND is a button rather than
                 something the loop does behind you: the pond parts are volumes, TPing
                 into one drops you wherever the water's floor happens to be, and on the
                 island ponds that floor is 200 studs up.

     SELL      : a full backpack answers every cast with MAX_BACKPACK, which is the one
                 thing that ends a long run. JUNK RARITIES is the list that fixes it, and
                 it drives whichever of the game's two sell paths you actually have:

                     BackpackSellRarityRequest(rarity)   free. Sells what you're holding
                                                         of that rarity, right now.
                     RarityAutoSellSet(rarity, true)     needs the SELL ALL GAMEPASS
                                                         (GP_SellAll). Standing order --
                                                         the server keeps selling with
                                                         the game closed.

                 Without the pass the second one is refused on every row, so the ticks
                 run the first: a sweep between casts every 30s, and again the moment the
                 server says MAX_BACKPACK -- which turns the one fatal refusal into a
                 pause. With the pass, both. SELLING says which is carrying it, and names
                 anything the server turned down.

                 The offered list is read off the game's own picker (Common..Ancient) and
                 God, Omniscient and Transcendent are never in it -- SellGuiClient
                 answers those with "Cannot be auto sold!" and fires nothing.

                 Ticking sells nothing by itself: the sweep runs while the farm does, or
                 when you press SELL TICKED NOW. SELL ALL NOW is the game's own sell-all
                 and ignores the ticks entirely.

     Executor only: the UI is WindUI, pulled in with HttpGet, which Studio blocks.
     The minus button rolls the panel up to a bare Zegion pill -- click it to come back.
     RightControl does the same from the keyboard, and RightAlt hides the window
     outright. Fishing keeps running under either.
     Stop for good: getgenv().fishAnimeStop() ]]

-- config ---------------------------------------------------------------------
-- Seconds between FishingClick calls once hooked. 0 is task.wait(), a click a frame,
-- which is what makes the catch instant -- the server counts clicks and nothing here
-- was rate-limited in testing. Raise it if a future update starts dropping them; the
-- Click delay slider is the same number, live.
local CLICK_STEP = 0
-- Between a cast finishing and the next one going out. 0.5 is the game's own floor
-- (tryStartFishingAt refuses a start inside 0.5s of the last), kept because a start the
-- server refuses costs a whole round trip anyway. Drop it if yours accepts faster.
local CAST_GAP = 0.5
local DENY_WAIT = 1 -- after a refused cast, before trying again
-- No state change for this long means the cast is lost -- the server dropped it, or a
-- Completed never arrived. Cancel and recast rather than sit there forever. Well clear
-- of the worst real case: a 12s wait plus a God catch's reveal.
local STUCK = 35
-- Its own, much shorter timeout: a start the server answers at all answers immediately,
-- so 35s of silence between firing and "Started" would just read as a dead panel.
local CAST_TIMEOUT = 3
-- Switching off with a fish already hooked keeps clicking for up to this long. The
-- server rolled that catch; cancelling it to save a second is the wrong trade.
local FINISH = 3
local MAX_RANGE = 50 -- Constants.Fishing.Distances.MaxStartDistance; read live when it's there
local STREAM_TIMEOUT = 3 -- max wait for a region to stream in before TPing anyway
-- Between sweeps of the ticked rarities while fishing. One remote per ticked rarity, so
-- this is not a thing to run every second; the MAX_BACKPACK handler is what catches the
-- backpack filling up between two sweeps anyway.
local SELL_EVERY = 30
local KEY_TOGGLE = Enum.KeyCode.RightControl

-- What SellGUI's rarity pickers offer today, worst first -- which is also the order you'd
-- tick them off in. Deliberately NOT Constants.RarityOrder: that runs on through
-- Transcendent and Exclusive, which no picker in the game has a row for.
--
-- Only the fallback. sellableRarities() reads the picker itself, so a rarity the game
-- adds a button for shows up here without editing this.
local RARITY_FALLBACK = {
	"Common",
	"Uncommon",
	"Rare",
	"Epic",
	"Legendary",
	"Mythical",
	"Cosmic",
	"Secret",
	"Rainbow",
	"Ascended",
	"Divine",
	"Supreme",
	"Celestial",
	"Ancient",
	-- Stops here, like SellRarityPick does. God and Omniscient have rows in the PAID
	-- picker but are in NEVER_SELL, so they'd be refused on either path.
}

-- Every reason FishingState answers a cast with that there's no point retrying on.
local FATAL = {
	NO_ROD = "no fishing rod -- buy one at the shop, then flip this back on",
	TOO_WEAK = "rod too weak for this pond -- PONDAREA2 needs Strength 2000",
	TUTORIAL_LOCK = "finish the tutorial first",
	-- MAX_BACKPACK is deliberately NOT here: it's the one refusal with a way out, and the
	-- sweep is it. Only if that sells nothing does the farm stop.
}

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer

if getgenv and getgenv().fishAnimeStop then
	getgenv().fishAnimeStop() -- re-running must not stack a second window/loop
end

-- The game's own config module, for the two lists that grow with updates: the rarities
-- the sell dropdown offers and the cast range. Fetched rather than copied so a new
-- rarity shows up without editing this file; the fallbacks above cover it not loading.
local Constants
do
	local ok, mod = pcall(function()
		return require(ReplicatedStorage:WaitForChild("Constants", 10))
	end)
	Constants = ok and type(mod) == "table" and mod or nil
	if not Constants then
		warn("[FishAnime] Constants wouldn't load -- using the built-in rarity list")
	end
end

do
	local dist = Constants and Constants.Fishing and Constants.Fishing.Distances
	MAX_RANGE = dist and tonumber(dist.MaxStartDistance) or MAX_RANGE
end

-- world ----------------------------------------------------------------------
local function hrp()
	local char = player.Character
	return char and char:FindFirstChild("HumanoidRootPart")
end

-- Point-to-box, the same math the game's distanceFromPointToPondSurface runs: the range
-- check is against the pond's SURFACE, and these parts are big enough that measuring to
-- the centre instead would call a pond you're standing in "too far".
local function boxClamp(pond, pos)
	local o = pond.CFrame:PointToObjectSpace(pos)
	local h = pond.Size * 0.5
	local c = Vector3.new(math.clamp(o.X, -h.X, h.X), math.clamp(o.Y, -h.Y, h.Y), math.clamp(o.Z, -h.Z, h.Z))
	return c, o, h
end

local function pondDist(pos, pond)
	local c, o = boxClamp(pond, pos)
	return (o - c).Magnitude
end

-- Where the bobber goes: the point on the pond's TOP face nearest you, which is what
-- the game passes after raying your mouse at the water. Anywhere inside the part works
-- -- the server takes the pond from the part, not from this -- but casting at the far
-- end of a 300-stud pond looks wrong and reads wrong in the F9 log.
local function pondTarget(pond, from)
	local c, _, h = boxClamp(pond, from)
	return pond.CFrame:PointToWorldSpace(Vector3.new(c.X, h.Y, c.Z))
end

-- A 10-cube at the origin: 5 studs off one face is 5 from the surface, and any point
-- inside the box is 0. Both are what the range check hinges on.
do
	local probe = Instance.new("Part")
	probe.Size = Vector3.new(10, 10, 10)
	probe.CFrame = CFrame.new()
	assert(math.abs(pondDist(Vector3.new(10, 0, 0), probe) - 5) < 1e-3, "pondDist: outside the box")
	assert(pondDist(Vector3.new(1, 1, 1), probe) == 0, "pondDist: inside is zero")
	assert((pondTarget(probe, Vector3.new(0, 99, 0)) - Vector3.new(0, 5, 0)).Magnitude < 1e-3, "pondTarget: top face")
	probe:Destroy()
end

-- Ponds are BaseParts named for a key of Constants.Fishing.Ponds. Matching the PONDAREA
-- prefix rather than that table on purpose: it holds PONDAREA7..12 (the guaranteed-God,
-- -Rainbow, -Secret ponds) which are config with no part in the map, and a name-shaped
-- match picks up a pond a future update adds without needing this list. Anchored so the
-- TPPONDAREA* travel pads next door don't come back as ponds.
local function ponds()
	local out = {}
	local scripted = workspace:FindFirstChild("Scripted")
	local folder = scripted and scripted:FindFirstChild("PondAreas")
	-- ponytail: the fallback walks all of workspace, which is slow and only runs if the
	-- folder was renamed. Cache it if that ever becomes the normal path.
	for _, p in ipairs(folder and folder:GetChildren() or workspace:GetDescendants()) do
		if p:IsA("BasePart") and p.Name:match("^PONDAREA") then
			table.insert(out, p)
		end
	end
	return out
end

-- A Tool with the IsFishingRod attribute, equipped or not -- the same two passes
-- getHeldRod makes, name-matched against the rod table second so an update that stops
-- setting the attribute still finds one. Equips it if it's sitting in the backpack,
-- because the server answers a cast without one with NO_ROD.
local function rod()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not (char and hum) then
		return nil
	end
	local rods = Constants and Constants.Fishing and Constants.Fishing.Rods or {}
	for _, where in ipairs({ char, player:FindFirstChildOfClass("Backpack") }) do
		for _, tool in ipairs(where and where:GetChildren() or {}) do
			if tool:IsA("Tool") and (tool:GetAttribute("IsFishingRod") == true or rods[tool.Name]) then
				if tool.Parent ~= char then
					pcall(function()
						hum:EquipTool(tool)
					end)
				end
				return tool
			end
		end
	end
	return nil
end

local function tp(pos)
	pcall(function()
		player:RequestStreamAroundAsync(pos, STREAM_TIMEOUT)
	end)
	local char = player.Character
	if not (char and hrp()) then
		return false
	end
	char:PivotTo(CFrame.new(pos))
	return true
end

-- fishing --------------------------------------------------------------------
local Remotes = ReplicatedStorage:WaitForChild("Remotes", 15)

local function remote(name)
	-- Timed, never bare: a name the game renames would otherwise hang the paste on an
	-- infinite yield with nothing on screen to say why.
	local r = Remotes and Remotes:WaitForChild(name, 5)
	if not r then
		warn("[FishAnime] no Remotes." .. name)
	end
	return r
end

local RequestStart = remote("FishingRequestStart")
local Click = remote("FishingClick")
local Cancel = remote("FishingCancel")
local State = remote("FishingState")
local AutoSellSet = remote("RarityAutoSellSet")
local AutoSellGet = remote("RarityAutoSellGetState")
local SellAll = remote("BackpackSellAllRequest")
local SellRarity = remote("BackpackSellRarityRequest")

-- The panel is built below, so the rows the loop writes to are declared here and filled
-- in there. say() no-ops until then, which is what makes the order legal.
local statusRow, catchRow, sellRow, fishToggle
-- The sell section is below this one as well: the loop calls into it whenever the
-- backpack fills, and it needs the remotes opened just above. Forward declared rather
-- than moved up, so each section still reads in one piece.
local sweep, showSell
local running = true

local function say(msg)
	if statusRow then
		statusRow:SetDesc(msg)
	end
end

-- phase is the whole state machine: idle (nothing cast) -> casting (fired, no answer
-- yet) -> waiting (server rolling its catch time) -> hooked (clicks count now) -> idle.
-- Every transition after the cast comes from the server on FishingState, so the loop
-- below only ever reads this; the one exception is the STUCK watchdog.
local phase, phaseAt = "idle", os.clock()
local denied, catches, lastCatch = nil, 0, "nothing yet"
local clickStep, pondChoice = CLICK_STEP, "Nearest"
-- Starts a full interval in the past, so switching the farm on sweeps once up front
-- rather than fishing for 30 seconds into a backpack that was already nearly full.
local lastSweep = os.clock() - SELL_EVERY

local function setPhase(p)
	phase, phaseAt = p, os.clock()
end

local stateConn
if State then
	stateConn = State.OnClientEvent:Connect(function(msg)
		if type(msg) ~= "table" then
			return
		end
		local kind = tostring(msg.kind or "")
		if kind == "Started" then
			setPhase("waiting")
		elseif kind == "Hooked" then
			setPhase("hooked")
		elseif kind == "Denied" then
			-- Held rather than handled here: this runs on the remote's own thread, and
			-- the reasons that need a sell or a stop belong in the loop's pass.
			denied = tostring(msg.reason or "?")
			setPhase("idle")
		elseif kind == "Completed" then
			-- One cast can land several characters -- that's the rod's MultiPullChances
			-- and every extra hook you've unlocked -- so the count is per reward, not
			-- per cast, and the row names all of them.
			local got = {}
			for _, r in ipairs(msg.rewards or {}) do
				if type(r) == "table" then
					table.insert(got, string.format("%s (%s)", tostring(r.name or "?"), tostring(r.rarity or "?")))
				end
			end
			catches += math.max(1, #got)
			lastCatch = #got > 0 and table.concat(got, ", ") or "something the server didn't name"
			if catchRow then
				catchRow:SetDesc(string.format("%d caught -- last: %s", catches, lastCatch))
			end
			setPhase("idle")
		elseif kind == "Stopped" then
			-- COMPLETED arrives here too, a beat after the Completed above; idle is
			-- already idle, so both landing is fine.
			setPhase("idle")
		end
	end)
end

-- Nearest pond, or the one picked in the dropdown -- and PONDAREA1 is five parts, so
-- "PONDAREA1" still means the nearest of those five.
local function pickPond()
	local root = hrp()
	local from = root and root.Position or Vector3.new()
	local best, bestDist
	for _, p in ipairs(ponds()) do
		if pondChoice == "Nearest" or p.Name == pondChoice then
			local d = pondDist(from, p)
			if not bestDist or d < bestDist then
				best, bestDist = p, d
			end
		end
	end
	return best, bestDist
end

-- One turn of the loop. Returns how long to wait before the next one, or nil to ask the
-- caller to switch off -- it must not write the toggle itself, or a pass that outlived
-- its own generation would stop a farm that has since restarted.
local function pass()
	if denied then
		local why = denied
		denied = nil
		if FATAL[why] then
			say(FATAL[why])
			return nil
		end
		if why == "TOO_FAR" then
			-- Not TPd behind your back: see the POND note up top. The next pass
			-- re-measures, so walking over is enough to get going again.
			say("too far from the pond -- walk over, or press Go to pond")
			return DENY_WAIT
		end
		if why == "MAX_BACKPACK" then
			-- The one refusal with a way out. Sweeping nothing means either nothing is
			-- ticked or everything ticked is already gone, and both mean the next cast
			-- is refused for the same reason -- so stop rather than spin.
			local sold = sweep()
			lastSweep = os.clock()
			showSell(nil, sold)
			if sold > 0 then
				say(string.format("backpack was full -- sold %d, carrying on", sold))
				return DENY_WAIT
			end
			say("backpack full and nothing ticked to sell -- pick rarities under Sell")
			return nil
		end
		say("cast refused: " .. why)
		return DENY_WAIT
	end

	if phase == "hooked" then
		Click:FireServer()
		return clickStep
	end

	if phase ~= "idle" then
		-- The server's own timer is running. Nothing to do but watch it: a cast that
		-- never answers is the one case worth acting on.
		if os.clock() - phaseAt > (phase == "casting" and CAST_TIMEOUT or STUCK) then
			pcall(function()
				Cancel:FireServer()
			end)
			setPhase("idle")
			say("cast went nowhere -- cancelled, recasting")
		end
		return 0.1
	end

	if not hrp() then
		say("no character -- waiting for respawn")
		return 0.5
	end
	if not rod() then
		say(FATAL.NO_ROD)
		return nil
	end
	local pond, dist = pickPond()
	if not pond then
		-- Retried rather than fatal: with streaming on, a pond you're walking towards
		-- hasn't replicated yet, and that's indistinguishable from there being none.
		say("no pond in range yet -- walk towards one")
		return DENY_WAIT
	end
	if dist > MAX_RANGE then
		say(string.format("%.0f studs from %s -- the server only casts inside %d", dist, pond.Name, MAX_RANGE))
		return DENY_WAIT
	end

	-- Between casts, never mid-cast: a sell is a round trip per ticked rarity, and doing
	-- it while a fish is on the hook is how you drop clicks. With the gamepass the server
	-- is already selling these as they land, so this only ever finds a leftover.
	if os.clock() - lastSweep > SELL_EVERY then
		lastSweep = os.clock()
		local sold = sweep()
		if sold > 0 then
			showSell(nil, sold)
		end
	end

	setPhase("casting")
	RequestStart:FireServer(pond, pondTarget(pond, hrp().Position))
	say(string.format("fishing %s -- %d caught", pond.Name, catches))
	return CAST_GAP
end

local fishing, fishGen = false, 0

local function startFishing()
	fishing = true
	fishGen += 1
	local mine = fishGen -- off-then-on shouldn't leave two loops firing at one session
	task.spawn(function()
		while fishing and running and fishGen == mine do
			local ok, hold = pcall(pass)
			if not ok then
				warn("[FishAnime]", hold)
				say("crashed -- see console (F9)")
				break
			end
			if hold == nil then
				break -- the pass asked to stop; the tail below owns the switch
			end
			task.wait(hold)
		end
		-- Only the current generation owns the switch: an old thread finishing must not
		-- flip off a farm that has already been restarted.
		if fishGen ~= mine then
			return
		end
		fishing = false
		-- A fish already on the hook is worth the extra second: the server rolled that
		-- catch, and cancelling it to switch off a beat sooner throws it away. The
		-- generation is re-checked because this window is long enough to switch back on
		-- inside, and the restarted loop owns the switch from that moment.
		if phase == "hooked" and Click then
			local deadline = os.clock() + FINISH
			repeat
				Click:FireServer()
				task.wait(clickStep)
			until phase ~= "hooked" or os.clock() > deadline or fishGen ~= mine
		end
		if fishGen ~= mine then
			return
		end
		-- A cast left mid-flight would otherwise hold the rod out until the server times
		-- it out on its own.
		if phase ~= "idle" and Cancel then
			pcall(function()
				Cancel:FireServer()
			end)
			setPhase("idle")
		end
		if fishToggle then
			fishToggle:Set(false)
		end
	end)
end

-- sell -----------------------------------------------------------------------
-- WindUI hands a multi-select callback its ticks in EITHER form depending on the row --
-- {1 = "Common"} or {Common = true} -- so reading it with ipairs alone gets you an empty
-- loop and a dropdown that visibly ticks while nothing is sent. Same helper the other
-- scripts in here use, asserts and all.
local function ticked(values)
	local set = {}
	for k, v in pairs(values) do
		if type(v) == "string" then
			set[v] = true -- list form: 1 -> "Common"
		elseif v then
			set[k] = true -- map form: "Common" -> true
		end
	end
	return set
end
assert(ticked({ "Common", "Rare" }).Rare, "the list form ticks its names")
assert(ticked({ Common = true }).Common, "the map form ticks its keys")
assert(not ticked({ Common = false }).Common, "an unticked key in the map form stays off")

-- The rarities either sell path will take, read off the game's own pickers so one added
-- later needs no edit here. RarityOrder is the wrong list to offer -- see RARITY_FALLBACK
-- -- and NEVER_SELL is the game's own refusal list on top of that: SellGuiClient answers
-- a click on one of these with "<rarity> Cannot be auto sold!" and never fires anything.
local NEVER_SELL = { God = true, Omniscient = true, Transcendent = true }

local function sellableRarities()
	local gui = player:FindFirstChildOfClass("PlayerGui")
	local main = gui and gui:FindFirstChild("MainGui")
	local sell = main and main:FindFirstChild("SellGUI")
	-- SellRarityPick is the free path's own picker and already stops at Ancient;
	-- RarityAutoSell is the paid one and goes two rows further, into NEVER_SELL.
	local picker = sell and (sell:FindFirstChild("SellRarityPick") or sell:FindFirstChild("RarityAutoSell"))
	if not picker then
		return RARITY_FALLBACK
	end
	local have = {}
	for _, row in ipairs(picker:GetChildren()) do
		if row:IsA("GuiButton") and not NEVER_SELL[row.Name] then
			have[row.Name] = true
		end
	end
	-- Walked in RarityOrder rather than in GetChildren order: the picker is a scrolling
	-- frame and its children come back in whatever order it was built, which is not
	-- worst-first and is not the order you want to read down a dropdown.
	local out = {}
	for _, r in ipairs(Constants and Constants.RarityOrder or RARITY_FALLBACK) do
		if have[r] then
			table.insert(out, r)
		end
	end
	return #out > 0 and out or RARITY_FALLBACK
end

local RARITIES = sellableRarities()

-- The standing order (RarityAutoSellSet) is GAMEPASS GATED -- SellGuiClient won't even
-- fire it without GP_SellAll, and the server refuses it the same way, which is what
-- "server refused: Common, Uncommon, ..." on every row was. So the pass decides which of
-- the two paths the ticks drive, and the sweep below is the one that works for everyone.
local SELL_PASS = ((Constants and Constants.Gamepasses or {}).Effects or {}).SellAll
SELL_PASS = type(SELL_PASS) == "table" and SELL_PASS.ServerAttribute or "GP_SellAll"

local function hasSellPass()
	return player:GetAttribute(SELL_PASS) == true
end

-- What the server already has switched on, so the dropdown opens showing the truth
-- rather than empty. One yielding call at paste; failure just means it opens empty.
local autoSell = {}
do
	local ok, res = pcall(function()
		return AutoSellGet and AutoSellGet:InvokeServer()
	end)
	if ok and type(res) == "table" and type(res.rarities) == "table" then
		for name, on in pairs(res.rarities) do
			if on == true then
				autoSell[tostring(name)] = true
			end
		end
	end
end

-- The ticks, in list order. One set drives both paths: what you'd have the server sell
-- standing is exactly what you'd have the sweep sell, so there's no second list to keep
-- in step. Seeded from the server's own standing order when there is one.
local junk = {}
for r in pairs(autoSell) do
	junk[r] = true
end

local function junkList()
	local out = {}
	for _, r in ipairs(RARITIES) do
		if junk[r] then
			table.insert(out, r)
		end
	end
	return out
end

-- The free path: BackpackSellRarityRequest sells everything of one rarity you're
-- holding, with no gamepass anywhere near it -- it's the "Sell Rarity" button, minus its
-- three-second are-you-sure. Called on a beat while fishing and the moment the server
-- says MAX_BACKPACK, which is what keeps a long run from ending on a full backpack.
function sweep()
	if not SellRarity then
		return 0
	end
	local sold = 0
	for _, r in ipairs(junkList()) do
		local ok, res = pcall(function()
			return SellRarity:InvokeServer(r)
		end)
		if ok and type(res) == "table" and res.ok == true then
			sold += tonumber(res.sold) or 0
		end
	end
	return sold
end

-- The paid path, when the pass is there: same ticks, but the server keeps selling them
-- with the panel shut and the game closed. Diffed against what it already has, not
-- pushed wholesale -- unticking has to send its own false, and re-sending the ones
-- already on is a remote per row per click.
local function pushStandingOrder()
	if not (AutoSellSet and hasSellPass()) then
		return {}
	end
	local refused = {}
	for _, r in ipairs(RARITIES) do
		if (junk[r] or false) ~= (autoSell[r] or false) then
			local ok, res = pcall(function()
				return AutoSellSet:InvokeServer(r, junk[r] == true)
			end)
			if ok and type(res) == "table" and res.ok == true then
				autoSell[r] = junk[r] or nil
			else
				-- autoSell keeps the OLD value, so the next tick re-sends this one
				-- rather than deciding it's already in a state it never reached.
				table.insert(refused, r)
			end
		end
	end
	return refused
end

-- Neither path shows anything in this panel on its own, so a tick that didn't land looks
-- exactly like one that did. This row is how you tell, and it names which of the two is
-- actually carrying the ticks.
function showSell(refused, sold)
	if not sellRow then
		return
	end
	local on = junkList()
	if #on == 0 then
		sellRow:SetDesc("nothing ticked -- a full backpack is what ends a long run")
		return
	end
	local msg = table.concat(on, ", ")
		.. (hasSellPass() and "   |   standing order set (sells with the panel shut)" or string.format(
			"   |   swept every %ds while fishing -- the standing order needs the Sell All gamepass",
			SELL_EVERY
		))
	if refused and #refused > 0 then
		msg = msg .. "   |   server refused: " .. table.concat(refused, ", ")
	end
	if sold and sold > 0 then
		msg = msg .. string.format("   |   sold %d just now", sold)
	end
	sellRow:SetDesc(msg)
end

-- shell ----------------------------------------------------------------------
-- ponytail: no hand-rolled widget kit. WindUI already ships the multi-select dropdown,
-- toggles, sliders, cards, drag and the topbar, which is everything this panel is.
-- Topbar, icon, bubble, live game name and the shade live in panel.lua, so a restyle is
-- one file and not seventeen. Fetched here rather than installed by the loader, so this
-- file still pastes and runs on its own.
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()

local Window, WindUI = panel({
	game = "Fish an Anime", -- fallback until the live name lands
	folder = "FishAnime", -- renaming it later orphans configs already saved in-game
	size = UDim2.fromOffset(480, 400),
	key = KEY_TOGGLE,
})
if not Window then
	return -- panel.lua already said why
end

local Tab = Window:Tab({ Title = "主功能", Icon = "solar:home-2-bold" })

-- Box + BoxBorder are what turn a bare header into a card: WindUI paints the surface
-- and hairline from its own theme tokens, so this tracks the active theme.
local function card(title, desc, icon)
	return Tab:Section({ Title = title, Desc = desc, Icon = icon, Box = true, BoxBorder = true, Opened = true })
end

local fishCard = card("Fish", "Cast, hook, spam, recast", "solar:water-bold")
local pondCard = card("Pond", "Where to cast, and how to get there", "solar:map-point-wave-bold")
local sellCard = card("Sell", "The game's own auto-sell, so the backpack never fills", "solar:tag-price-bold")
local tuneCard = card("Tuning", "The two waits that decide the cycle", "solar:tuning-2-bold")

fishToggle = fishCard:Toggle({
	Title = "自动钓鱼",
	Desc = "Stands where you are and fishes the nearest pond",
	Value = false,
	Callback = function(state)
		-- Set() below fires this callback again, so the off branch has to be re-entrant.
		if not state then
			if fishing then
				say("stopped -- " .. catches .. " caught")
			end
			fishing = false -- the loop exits on its own flag and cancels the live cast
			return
		end
		if not (RequestStart and Click and State) then
			fishToggle:Set(false)
			WindUI:Notify({ Title = "钓动漫鱼", Content = "Fishing remotes missing -- see F9.", Image = "x" })
			return
		end
		startFishing()
	end,
})

statusRow = fishCard:Paragraph({ Title = "状态", Desc = "idle" })
catchRow = fishCard:Paragraph({ Title = "已捕获", Desc = "nothing yet" })

-- Built from what's actually in the map, deduped: PONDAREA1 is five parts and one row.
local pondValues = { "Nearest" }
do
	local seen = {}
	for _, p in ipairs(ponds()) do
		if not seen[p.Name] then
			seen[p.Name] = true
			table.insert(pondValues, p.Name)
		end
	end
end

pondCard:Dropdown({
	Title = "池塘",
	Desc = "PONDAREA2 needs a Strength 2000 rod -- under that it answers TOO_WEAK",
	Values = pondValues,
	Value = "Nearest",
	Callback = function(picked)
		pondChoice = picked
	end,
})

pondCard:Button({
	Title = "前往池塘",
	Desc = "TPs onto the picked pond. These parts are volumes -- you may land in the water",
	Callback = function()
		local root = hrp()
		local pond = pickPond()
		if not (root and pond) then
			say("no character, or no pond to go to")
			return
		end
		say(tp(pondTarget(pond, root.Position)) and ("at " .. pond.Name) or "no character")
	end,
})

sellCard:Dropdown({
	Title = "垃圾稀有度",
	Desc = "Swept while fishing, and the moment the backpack fills. Ticking sells nothing on its own",
	Values = RARITIES,
	Value = junkList(),
	Multi = true,
	AllowNone = true,
	Callback = function(picked)
		junk = ticked(picked)
		-- With the gamepass this also becomes a standing order the server keeps after
		-- you close the game; without it, the ticks still drive the sweep.
		showSell(pushStandingOrder())
	end,
})

sellCard:Button({
	Title = "立即出售已勾选",
	Desc = "One pass of the ticked rarities, without waiting for the sweep",
	Callback = function()
		lastSweep = os.clock()
		local sold = sweep()
		showSell(nil, sold)
		say(sold > 0 and ("sold " .. sold) or "nothing ticked was in the backpack")
	end,
})

sellCard:Button({
	Title = "立即全部出售",
	Desc = "Everything in the backpack that isn't favorited, ticked or not. There is no undo",
	Callback = function()
		if not SellAll then
			say("no sell remote")
			return
		end
		local ok, res = pcall(function()
			return SellAll:InvokeServer()
		end)
		say(ok and type(res) == "table" and res.ok == true and "backpack sold" or "the server refused the sell")
	end,
})

sellRow = sellCard:Paragraph({ Title = "出售中", Desc = "..." })
showSell() -- seeded from the server's own standing order, not from the dropdown

tuneCard:Slider({
	Title = "点击延迟",
	Desc = "Seconds between clicks once hooked. 0 is one a frame -- the game's own is 0.27",
	Value = { Min = 0, Max = 0.3, Default = CLICK_STEP },
	Step = 0.01,
	Callback = function(v)
		clickStep = tonumber(v) or CLICK_STEP
	end,
})

tuneCard:Slider({
	Title = "重新抛竿间隔",
	Desc = "Seconds after a catch before the next cast. The game's own floor is 0.5",
	Value = { Min = 0, Max = 2, Default = CAST_GAP },
	Step = 0.05,
	Callback = function(v)
		CAST_GAP = tonumber(v) or CAST_GAP
	end,
})

-- close ----------------------------------------------------------------------
-- The red topbar button destroys the window after WindUI's own confirm dialog, so
-- teardown hangs off OnDestroy and both exits share it. ponytail: rerun to come back.
local function shutdown()
	running, fishing = false, false
	if stateConn then
		stateConn:Disconnect() -- or every panel opened this session still tracks phase
		stateConn = nil
	end
	if phase ~= "idle" and Cancel then
		pcall(function()
			Cancel:FireServer() -- don't leave the rod out with nobody clicking
		end)
	end
end

Window:OnDestroy(function()
	shutdown()
	if getgenv then
		getgenv().fishAnimeStop = nil -- both exits clear the slot, or the next paste calls
	end -- a stop closure whose Window is already destroyed
end)

if getgenv then
	getgenv().fishAnimeStop = function()
		shutdown()
		pcall(function()
			Window:Destroy()
		end)
		getgenv().fishAnimeStop = nil
	end
end
