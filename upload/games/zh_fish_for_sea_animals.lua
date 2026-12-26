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

--[[ Fish for Sea Animals -- instant catches on the dock, lifting for strength, best animals on the pen, buys, freebies (90296841634441)

     FISH     : walks onto the dock (the game's own controller enters fishing mode and parks you on the spot), then
                Cast(1) + Land(true) straight through the remotes: a perfect cast and a won reel with no meter, no
                cutscene and no clicking. The server's line cooldown is ~3.1s per catch. "Too strong" fish (fight
                ratio over 2 against your rod) land the same, so the rod tier does not matter. The game's aim meter
                is hidden once the dock starts (our casts never stop it), and each catch pops the game's own toast
                ("Caught Rare Megalodon (1 in 25K)") since the reveal cutscene never plays.
     LIFT     : walks into your plot's LiftZone; the game starts lifting by itself (~1 rep/s, x2 kept on: the
                Boost remote behind the "2x" bubble is taken unoffered and lasts 3s, so it is re-fired as it ends;
                4 -> 7 reps per 4s when probed). Each rep is XP ->
                levels -> Strength). Strength is the cast distance, the distance is the biome, and every biome is
                ~3.5x the odds. Measured 2026-11-23: +60 Strength in 20s at Strength 75, barbell tier 3. With FISH on
                too the two take turns: "Fish for" seconds on the dock, "Lift for" seconds on the bar (walk ~3s).
     PEN      : EquipBest (the pen keeps your top earners; took income $32 -> $37K/s on the first call) plus
                ClaimIndex("all") (new species pay cash + XP: 11 cards paid $11.8M) after every few catches.
     UPGRADES : the next barbell, the next pen level (then tank boosts), the best bait you can afford (buying
                equips it). All three work from anywhere. Rods are not bought: the tier does not change a catch.
     PLAYTIME : each playtime reward as it unlocks, and the free gift when its timer is up.
     POTIONS  : drinks stored potions (cash, strength) whose effect is not already running.
     REBIRTH  : Rebirth() once cash and Strength cover Config.rebirthCost ($500M x 45^n) / rebirthStrength.
                Probed 2026-11-23: resets cash (22T -> 340B), Level (-> 1) and Strength (4065 -> 840); KEEPS every
                animal (pen and inventory), barbell tier, pen level and bait; StrengthRate x1.5, +0.5x cash.

     Movement (measured 2026-11-23): hops over 20 studs are reverted and a 30 studs/s glide is pulled back, so
     every trip WALKS (Humanoid:MoveTo). Fishing and lifting both lock the character (WalkSpeed 0): the script
     leaves the dock with the controller's own leaveDock() and the bar with Controls.unlock("Lift").

     Probed and dead (do not re-probe):
       Cast off the dock          "Walk onto the dock to fish!" / "Go to the Fishing Spot to cast!"
       Cast faster than ~3s       "Your line is still out!" (CastDone does not reset it)
       Lift(true) from the dock   0 reps: only inside your plot's LiftZone
       ClaimFreeGift early        silently refused, the server keeps FreeGiftReady
       World2Trip("Unlock")       silently refused below 2.5e19 cash
       MiniGameScore              leaderboard only, no reward
       SellAll off the sell pad   no effect; on World1.SellStand.SellPad it works, but 80 leftovers sold for $36B
                                  = 0.3s of income ($113B/s) for a ~10s walk. Not wired (inventory has no cap:
                                  Config.MaxInventory = inf)
     Not wired: Auto Clicker / Auto Train / Rebirth Skip / Robux pens (gamepasses), ShopTest and Admin (dev
       remotes), Diamond and Rainbow baits (Robux), bosses and the World 2 trip (events / 2.5e19), trading;
       BuyRod / EquipRod (rod tier proven irrelevant to a catch); PlaceAnimal / SellAnimal / SellPlaced
       (EquipBest places, SellAll sells: the per-uid versions add nothing).

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().seaAnimalsStop() ]]

-- config ---------------------------------------------------------------------
local CAST_QUALITY = 1 -- 1 - |meter|; 1 is a perfect cast, and the server takes it as sent
local CAST_GAP = 2.8 -- after a catch, before the next try (server line cooldown measured 3.07-3.16s)
local LINE_RETRY = 0.25 -- after "Your line is still out!", before the next try
local FISH_FOR = 30 -- default seconds on the dock per cycle when Lift is on too (panel box)
local LIFT_FOR = 30 -- default seconds on the bar per cycle when Fish is on too (panel box)
local MANAGE_EVERY = 8 -- catches between EquipBest + ClaimIndex (+ SellAll)
local WALK_TIMEOUT = 20 -- a walk that has not arrived by now is given up and retried
local WALK_BEAT = 0.4 -- MoveTo only steers for a few seconds: re-issue it this often
local BOOST_RETRY = 0.5 -- x2 lasts 3s; after firing Boost, how long before trying again if BoostUntil did not move
local ENTER_WAIT = 4 -- after reaching the dock / bar, how long the game's controller gets to start
local DOCK_SETTLE = 0.3 -- after fishing mode starts, before the first cast
local LEAVE_WAIT = 3 -- leaveDock() fades out; wait this long for Idle
local SPEND_EVERY = 3 -- seconds between buy passes
local SPEND_BACKOFF = 60 -- a buy that did not take is not retried for this long
local CLAIM_EVERY = 30
local REBIRTH_BACKOFF = 60
local INVOKE_TIMEOUT = 8 -- an InvokeServer that has not answered by now is abandoned
local STUCK_AFTER = 60 -- the watchdog prints a loop whose breadcrumb has not moved for this long

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local player = Players.LocalPlayer

if getgenv and getgenv().seaAnimalsStop then
	getgenv().seaAnimalsStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[seafish]", ...)
end

-- The strip is drained from a Heartbeat: a loop thread writing to the window throws after a task.wait.
local pending, lastSaid = {}, nil
local function say(msg)
	pending.now = msg
	if msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

local firsts = {}
local function first(name, ...) -- one console line the first time an unproven branch runs
	if not firsts[name] then
		firsts[name] = true
		log("first " .. name, ...)
	end
end

local crumbs = {}
local function step(loop, mark)
	crumbs[loop] = { mark = mark, at = os.clock() }
end

-- game -----------------------------------------------------------------------
local Remotes = ReplicatedStorage:WaitForChild("Remotes", 15)
local okM, M = pcall(function()
	local client = player:WaitForChild("PlayerScripts"):WaitForChild("Client")
	local shared = ReplicatedStorage:WaitForChild("Shared")
	return {
		Config = require(shared:WaitForChild("Config")),
		Economy = require(shared:WaitForChild("Economy")),
		Animals = require(shared:WaitForChild("Animals")),
		PowerMeter = require(client:WaitForChild("Fishing"):WaitForChild("PowerMeter")),
		UIUtil = require(client:WaitForChild("UI"):WaitForChild("UIUtil")),
		Playtime = require(shared:WaitForChild("Playtime")),
		Ctl = require(client:WaitForChild("Fishing"):WaitForChild("Controller")),
		Lift = require(client:WaitForChild("World"):WaitForChild("Lift")),
		Controls = require(client:WaitForChild("Character"):WaitForChild("Controls")),
	}
end)
if not Remotes or not okM then
	warn("[seafish] the game's modules did not load:", M)
	return
end
local R = {}
for _, n in ipairs({ "Cast", "Land", "CastDone", "Rep", "Boost", "Notify", "EquipBest", "ClaimIndex", "ClaimPlaytime", "ClaimFreeGift", "UpgradeBarbell", "UpgradePen", "BuyBait", "EquipBait", "UsePotion", "Rebirth", "Lift" }) do
	R[n] = Remotes:WaitForChild(n, 15)
	if not R[n] then
		warn("[seafish] remote missing (game update?):", n)
		return
	end
end

local SUFFIX = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc", "Ud", "Dd", "Td", "Qad", "Qid", "Sxd", "Spd", "Ocd", "Nod", "Vg" }
local function fmt(n)
	n = tonumber(n) or 0
	local i = 1
	while math.abs(n) >= 1000 and i < #SUFFIX do
		n /= 1000
		i += 1
	end
	return ("%.3g"):format(n) .. SUFFIX[i]
end
assert(fmt(25000) == "25K" and fmt(1500) == "1.5K" and fmt(100) == "100", "fmt")

-- InvokeServer has no timeout; a handler that never answers would park the loop forever.
local function invoke(r, ...)
	local args, done, ok, res = table.pack(...), false, false, nil
	task.spawn(function()
		ok, res = pcall(function()
			return r:InvokeServer(table.unpack(args, 1, args.n))
		end)
		done = true
	end)
	local dl = os.clock() + INVOKE_TIMEOUT
	while not done and os.clock() < dl do
		task.wait()
	end
	if not done then
		return nil, "no answer"
	end
	if not ok then
		return nil, tostring(res)
	end
	return res
end
local function why(res, err)
	if type(res) == "table" then
		return tostring(res.msg or res.message or "refused")
	end
	return tostring(err or res)
end

local function attr(key)
	return player:GetAttribute(key)
end
local function money()
	return tonumber(attr("Money")) or 0
end
local legacy = function()
	return attr("LegacyPrices") == true
end

-- Waits up to `secs` for pred(); the server's answer to a FireServer is an attribute change.
local function waitFor(secs, pred)
	local dl = os.clock() + secs
	while os.clock() < dl do
		if pred() then
			return true
		end
		task.wait(0.1)
	end
	return pred()
end

local stats = { caught = 0, refused = 0, reps = 0, boosts = 0, bought = 0, biome = "-", last = "-" }

-- world ----------------------------------------------------------------------
local function root()
	local c = player.Character
	local h = c and c:FindFirstChildOfClass("Humanoid")
	local r = c and c:FindFirstChild("HumanoidRootPart")
	if r and h and h.Health > 0 then
		return r, h
	end
	return nil, nil
end

local function world()
	local ok, w = pcall(M.Config.playerWorld, player)
	return ok and w or 1
end
local function castZone()
	local map = workspace:FindFirstChild("Map")
	local w = map and (map:FindFirstChild("World" .. tostring(world())) or map:FindFirstChild("World1"))
	local dock = w and w:FindFirstChild("FishingDock")
	return dock and dock:FindFirstChild("CastZone")
end
local function liftCenter()
	local ok, plot = pcall(M.Config.plotOf, player.UserId, world())
	local zone = ok and plot and plot:FindFirstChild("LiftZone")
	local c = zone and zone:FindFirstChild("Center")
	return c and c.Position
end

local function state()
	local ok, s = pcall(M.Ctl.stateName)
	return ok and s or "?"
end
local function lifting()
	local ok, a = pcall(M.Lift.isActive)
	return ok and a == true
end
local function atDock()
	local c = player.Character
	return state() == "Aiming" and c ~= nil and c:GetAttribute("Fishing") == true
end

-- The zone test is the controller's own (object space, flat): inside the box = it enters.
local function inZone(zone, p)
	local o = zone.CFrame:PointToObjectSpace(p)
	return math.abs(o.X) <= zone.Size.X / 2 and math.abs(o.Z) <= zone.Size.Z / 2
end
-- The point of the zone nearest to p, pulled 3 studs inside.
local function zonePoint(zone, p)
	local o = zone.CFrame:PointToObjectSpace(p)
	local hx, hz = zone.Size.X / 2, zone.Size.Z / 2
	local x = math.clamp(o.X, -hx + 3, hx - 3)
	local z = math.clamp(o.Z, -hz + 3, hz - 3)
	return zone.CFrame:PointToWorldSpace(Vector3.new(x, 0, z))
end
do
	local z = { CFrame = CFrame.new(0, 5, 6), Size = Vector3.new(92, 10, 12) }
	local p = zonePoint(z, Vector3.new(-71, 3, 41))
	assert(math.abs(p.X + 43) < 0.01 and math.abs(p.Z - 9) < 0.01 and inZone(z, p), "zonePoint inside")
end

-- Hops over 20 studs revert and glides are pulled back: walking is the only move that holds.
local function walkTo(pos, done)
	local dl = os.clock() + WALK_TIMEOUT
	while os.clock() < dl do
		if done() then
			return true
		end
		local r, h = root()
		if not r then
			return false
		end
		h:MoveTo(pos)
		task.wait(WALK_BEAT)
	end
	return done()
end

local function leaveDock()
	if state() == "Aiming" then
		pcall(M.Ctl.leaveDock)
		waitFor(LEAVE_WAIT, function()
			return state() == "Idle"
		end)
	end
end
local function leaveLift()
	if lifting() then
		-- The bar holds WalkSpeed at 0; unlocked, walking off the bar makes the Lift module stop() itself.
		pcall(M.Controls.unlock, "Lift")
	end
end

-- fish -----------------------------------------------------------------------
local on = {}
local conns = {}
local running = true

local function manage()
	step("fish", "manage")
	pcall(R.EquipBest.FireServer, R.EquipBest)
	pcall(R.ClaimIndex.FireServer, R.ClaimIndex, "all")
end

local sinceManage = 0
local function goDock()
	local zone = castZone()
	local r = root()
	if not zone or not r then
		step("fish", "no dock / character")
		task.wait(1)
		return false
	end
	leaveLift()
	-- The controller only enters on the way IN: standing in the zone while Idle needs a step out first,
	-- toward your plot (the other side of the dock is the water).
	local home = liftCenter()
	if home and inZone(zone, r.Position) and state() == "Idle" then
		step("fish", "step off the dock")
		walkTo(home, function()
			local rr = root()
			return rr ~= nil and not inZone(zone, rr.Position)
		end)
	end
	step("fish", "walk to dock")
	say("walking to the dock")
	r = root()
	if not r or not walkTo(zonePoint(zone, r.Position), function()
		local rr = root()
		return atDock() or (rr ~= nil and inZone(zone, rr.Position))
	end) then
		say("walk did not reach the dock (at " .. tostring(root() and root().Position) .. ")")
		task.wait(1)
		return false
	end
	step("fish", "enter dock")
	if not waitFor(ENTER_WAIT, atDock) then
		say("on the dock but fishing did not start (state " .. state() .. ")")
		task.wait(1)
		return false
	end
	task.wait(DOCK_SETTLE)
	pcall(M.PowerMeter.cancel) -- the aim meter is the game's, our casts never stop it: hide it, the dock view stays
	return true
end

-- The game's own toast (HUD, still drawn on the dock): the reveal cutscene is skipped, so this is the catch.
local function showCatch(res)
	local def = M.Animals.get(res.Id)
	local rarity = def and def.Rarity and (tostring(def.Rarity) .. " ") or ""
	local name = M.Animals.displayName and M.Animals.displayName(res) or tostring(res.Id)
	M.UIUtil.toast(("Caught %s%s  (1 in %s)"):format(rarity, tostring(name), fmt(res.Odds)), "success")
end

local function fishOnce()
	if not atDock() then
		if state() == "Casting" or state() == "Entering" or state() == "Leaving" then
			step("fish", "game busy: " .. state())
			task.wait(0.5) -- the player clicked, or the controller is mid-fade: let it finish
			return
		end
		if not goDock() then
			return
		end
	end
	step("fish", "cast")
	local res, err = invoke(R.Cast, CAST_QUALITY)
	if type(res) == "table" and res.ok then
		step("fish", "land")
		local land, lerr = invoke(R.Land, true)
		pcall(R.CastDone.FireServer, R.CastDone)
		local biome = M.Config.Biomes[tonumber(res.Biome) or 0]
		stats.biome = biome and tostring(biome.Name) or tostring(res.Biome or "-")
		if type(land) == "table" and land.Uid then
			stats.caught += 1
			stats.last = ("%s (1 in %s)"):format(tostring(res.Id), fmt(res.Odds))
			say(("caught %s, %s, %d studs"):format(stats.last, stats.biome, math.floor(tonumber(res.Distance) or 0)))
			local tok, terr = pcall(showCatch, res)
			if not tok then
				first("catch toast failed", terr)
			end
			if res.Fight and (tonumber(res.Fight.Ratio) or 0) >= M.Config.TooStrongRatio then
				first("too strong landed", res.Id, res.Fight.Ratio)
			end
			sinceManage += 1
			if on.manage and sinceManage >= MANAGE_EVERY then
				sinceManage = 0
				manage()
			end
		else
			stats.refused += 1
			say(("land refused on %s: %s"):format(tostring(res.Id), why(land, lerr)))
		end
		step("fish", "line cooldown")
		task.wait(CAST_GAP)
		return
	end
	local reason = why(res, err)
	if reason:lower():find("line is still out") then
		task.wait(LINE_RETRY)
		return
	end
	stats.refused += 1
	say("cast refused: " .. reason)
	if not atDock() then
		return -- the next pass walks back
	end
	task.wait(1)
end

-- lift -----------------------------------------------------------------------
-- The x2 bubble is the client's own (random, every 3-5s); pressing it only fires Boost, which the server takes
-- unoffered. So it is re-fired the moment the last one runs out: x2 reps for the whole leg.
local function boostLeft()
	local c = player.Character
	local u = c and tonumber(c:GetAttribute("BoostUntil"))
	return u and u - workspace:GetServerTimeNow() or 0
end
local boostAsked = 0
local function liftTick()
	if lifting() then
		step("fish", "lifting")
		if boostLeft() <= 0 and os.clock() - boostAsked > BOOST_RETRY then
			boostAsked = os.clock()
			pcall(R.Boost.FireServer, R.Boost)
			stats.boosts += 1
		end
		task.wait(0.1)
		return
	end
	local c = liftCenter()
	local r = root()
	if not c or not r then
		step("fish", "no lift zone / character")
		task.wait(1)
		return
	end
	leaveDock()
	step("fish", "walk to bar")
	say("walking to the bar")
	if not walkTo(Vector3.new(c.X, r.Position.Y, c.Z), function()
		local rr = root()
		return lifting() or (rr ~= nil and Vector2.new(rr.Position.X - c.X, rr.Position.Z - c.Z).Magnitude < 2)
	end) then
		say("walk did not reach the bar (at " .. tostring(root() and root().Position) .. ")")
		task.wait(1)
		return
	end
	step("fish", "start lift")
	if not waitFor(ENTER_WAIT, lifting) then
		first("lift did not start by itself, firing Lift(true)")
		pcall(R.Lift.FireServer, R.Lift, true)
		task.wait(1)
	end
end

table.insert(
	conns,
	R.Rep.OnClientEvent:Connect(function()
		stats.reps += 1
	end)
)
table.insert(
	conns,
	R.Notify.OnClientEvent:Connect(function(...)
		local parts = {}
		for _, v in ipairs({ ... }) do
			table.insert(parts, tostring(v))
		end
		log("notify: " .. table.concat(parts, " | "))
	end)
)

-- worker ---------------------------------------------------------------------
-- One thread owns the character. Both on: fishFor seconds on the dock, then liftFor on the bar.
local fishFor, liftFor = FISH_FOR, LIFT_FOR
local phase, phaseEnds = "lift", 0 -- flips to "fish" on the first pass
local mode = "off"

local function pickMode(now)
	if on.fish and on.lift then
		if now >= phaseEnds then
			phase = phase == "fish" and "lift" or "fish"
			phaseEnds = now + (phase == "fish" and fishFor or liftFor)
		end
		return phase
	end
	return on.fish and "fish" or on.lift and "lift" or "off"
end

task.spawn(function()
	while running do
		local m = pickMode(os.clock())
		if m ~= mode then
			if mode == "fish" and on.manage then
				manage() -- the pen takes this leg's catches before the walk
			end
			mode = m
			if m ~= "off" then
				say("now " .. (m == "fish" and "fishing" or "lifting"))
			end
		end
		local ok, e = pcall(function()
			if m == "fish" then
				fishOnce()
			elseif m == "lift" then
				liftTick()
			else
				step("fish", "off")
				task.wait(0.3)
			end
		end)
		if not ok then
			warn("[seafish] worker error:", e)
			task.wait(1)
		end
	end
end)

-- spend ----------------------------------------------------------------------
local parked = {} -- kind -> os.clock() before which a buy that did not take is not retried

-- Fires `remote`, then waits for `moved()` (the server's attribute change) as the confirm.
local function buy(kind, label, moved, remote, ...)
	if (parked[kind] or 0) > os.clock() then
		return false
	end
	step("light", "buy " .. label)
	pcall(remote.FireServer, remote, ...)
	if waitFor(2, moved) then
		stats.bought += 1
		say("bought " .. label)
		return true
	end
	parked[kind] = os.clock() + SPEND_BACKOFF
	say(("%s did not take: waiting %ds"):format(label, SPEND_BACKOFF))
	return false
end

-- The highest-luck bait above `curLuck` that is owned or affordable; Robux baits have no Price and are skipped.
local function bestBait(baits, curLuck, owned, cash)
	local best
	for _, b in ipairs(baits) do
		local price = tonumber(b.Price)
		local mine = owned[b.Key] == true
		if price and (tonumber(b.Luck) or 0) > curLuck and (mine or price <= cash) then
			if not best or b.Luck > best.Luck then
				best = b
			end
		end
	end
	return best, best and owned[best.Key] == true
end
do
	local L = { { Key = "a", Luck = 1.2, Price = 10 }, { Key = "b", Luck = 1.5, Price = 100 }, { Key = "r", Luck = 4 } }
	assert(bestBait(L, 1, {}, 50).Key == "a", "bestBait affordable")
	assert(bestBait(L, 1.2, {}, 50) == nil, "bestBait none above")
	local b, owned = bestBait(L, 1, { b = true }, 0)
	assert(b.Key == "b" and owned, "bestBait owned")
	assert(bestBait(L, 1, { r = true }, 1e30).Key == "b", "bestBait skips robux")
end

local function ownedSet(csv)
	local s = {}
	for k in tostring(csv or ""):gmatch("[^,]+") do
		s[k] = true
	end
	return s
end

-- ponytail: no payback ranking; each kind buys the moment cash covers it (barbell, then pen, then bait).
-- Income doubled every few minutes when measured, so order barely moved anything. Rank by cost/gain if it starts to.
local function spendPass()
	local tier = tonumber(attr("BarbellTier")) or 1
	if M.Config.Barbells[tier + 1] then
		local price = M.Config.barbellPrice(tier + 1, legacy())
		if price and money() >= price then
			buy("barbell", ("barbell tier %d (%s)"):format(tier + 1, fmt(price)), function()
				return (tonumber(attr("BarbellTier")) or 0) > tier
			end, R.UpgradeBarbell)
		end
	end
	local lvl, boost = tonumber(attr("PenLevel")) or 1, tonumber(attr("TankBoost")) or 0
	local penPrice = M.Config.penNextPrice(lvl, boost, legacy())
	if penPrice and money() >= penPrice then
		buy("pen", ("pen level %d (%s)"):format(lvl + 1, fmt(penPrice)), function()
			return (tonumber(attr("PenLevel")) or 0) > lvl or (tonumber(attr("TankBoost")) or 0) > boost
		end, R.UpgradePen)
	end
	local cur = tostring(attr("Bait") or "")
	local bait, owned = bestBait(M.Economy.Baits, M.Config.baitLuck(cur ~= "" and cur or nil), ownedSet(attr("BaitsOwned")), money())
	if bait then
		local moved = function()
			return attr("Bait") == bait.Key
		end
		if owned then
			buy("bait", "equip " .. bait.Key, moved, R.EquipBait, bait.Key)
		else
			buy("bait", ("%s bait (%s)"):format(bait.Key, fmt(bait.Price)), moved, R.BuyBait, bait.Key)
		end
	end
end

-- claims ---------------------------------------------------------------------
local function claimPass()
	local claimed = ownedSet(attr("PlayClaimed"))
	local played = tonumber(attr("PlaySeconds")) or 0
	for i, rw in ipairs(M.Playtime.Rewards) do
		if not claimed[tostring(i)] and played >= (tonumber(rw.At) or math.huge) * 60 then
			step("light", "playtime " .. i)
			pcall(R.ClaimPlaytime.FireServer, R.ClaimPlaytime, i)
			if waitFor(2, function()
				return ownedSet(attr("PlayClaimed"))[tostring(i)] == true
			end) then
				say(("playtime reward %d (%d min, %s) claimed"):format(i, rw.At, tostring(rw.Kind)))
			else
				first("playtime claim did not take", i)
			end
		end
	end
	local ready = tonumber(attr("FreeGiftReady"))
	if ready and workspace:GetServerTimeNow() >= ready then
		step("light", "free gift")
		pcall(R.ClaimFreeGift.FireServer, R.ClaimFreeGift)
		if waitFor(2, function()
			return (tonumber(attr("FreeGiftReady")) or 0) > ready
		end) then
			say("free gift claimed")
		else
			first("free gift did not take", ready)
		end
	end
end

-- PotionStock is JSON: {"Cash:120": 1} (stat:seconds -> count), or "[]" when empty.
local function potionKeys(raw)
	local ok, t = pcall(HttpService.JSONDecode, HttpService, tostring(raw or "[]"))
	local keys = {}
	if ok and type(t) == "table" then
		for k, n in pairs(t) do
			if type(k) == "string" and (tonumber(n) or 0) > 0 then
				table.insert(keys, k)
			end
		end
	end
	table.sort(keys)
	return keys
end
assert(#potionKeys("[]") == 0 and potionKeys('{"Cash:120":1,"Strength:180":0}')[1] == "Cash:120", "potionKeys")

local function potionPass()
	for _, key in ipairs(potionKeys(attr("PotionStock"))) do
		local stat = key:match("^(%a+)")
		if stat and (tonumber(attr("Potion_" .. stat)) or 0) <= 0 then
			step("light", "potion " .. key)
			pcall(R.UsePotion.FireServer, R.UsePotion, key)
			if waitFor(2, function()
				return (tonumber(attr("Potion_" .. stat)) or 0) > 0
			end) then
				say("drank " .. key)
			else
				first("potion did not take", key)
			end
		end
	end
end

-- rebirth --------------------------------------------------------------------
local rebirthAt = 0
local function rebirthNeeds()
	local n = tonumber(attr("Rebirths")) or 0
	return n, M.Config.rebirthCost(n), M.Config.rebirthStrength(n)
end
local function rebirthPass()
	local n, cost, need = rebirthNeeds()
	if os.clock() < rebirthAt or money() < cost or (tonumber(attr("Strength")) or 0) < need then
		return
	end
	step("light", "rebirth " .. (n + 1))
	first("rebirth", n + 1, "money", money(), "strength", attr("Strength"), "barbell", attr("BarbellTier"), "pen", attr("PenLevel"))
	pcall(R.Rebirth.FireServer, R.Rebirth)
	if waitFor(3, function()
		return (tonumber(attr("Rebirths")) or 0) > n
	end) then
		table.clear(parked)
		say(("REBIRTH %d: now x%s cash"):format(n + 1, tostring(M.Config.rebirthMultiplier(n + 1))))
		log("after rebirth: money", money(), "strength", attr("Strength"), "barbell", attr("BarbellTier"), "pen", attr("PenLevel"))
	else
		rebirthAt = os.clock() + REBIRTH_BACKOFF
		say(("rebirth %d did not take: waiting %ds"):format(n + 1, REBIRTH_BACKOFF))
	end
end

-- light ----------------------------------------------------------------------
-- Everything the server takes from anywhere: no character, so it runs beside the fish/lift loop.
task.spawn(function()
	local nextSpend, nextClaim = 0, 0
	while running do
		local now = os.clock()
		step("light", "tick")
		local ok, e = pcall(function()
			if on.rebirth then
				rebirthPass()
			end
			if on.upgrades and now >= nextSpend then
				nextSpend = now + SPEND_EVERY
				spendPass()
			end
			if now >= nextClaim then
				nextClaim = now + CLAIM_EVERY
				if on.playtime then
					claimPass()
				end
				if on.potions then
					potionPass()
				end
			end
		end)
		if not ok then
			warn("[seafish] light error:", e)
		end
		task.wait(0.5)
	end
end)

-- watchdog -------------------------------------------------------------------
task.spawn(function()
	local told = {}
	while running do
		for loop, c in pairs(crumbs) do
			local age = os.clock() - c.at
			if age > STUCK_AFTER and told[loop] ~= c.at and c.mark ~= "off" and c.mark ~= "lifting" then
				told[loop] = c.at
				warn(("[seafish] %s stuck %ds at: %s"):format(loop, math.floor(age), c.mark))
			end
		end
		task.wait(5)
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Fish for Sea Animals", statusBar = true })
if not Window then
	running = false
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "fish")
local Core = Tab:AddLeftGroupbox("Fishing", "anchor")
local Spend = Tab:AddRightGroupbox("Spending", "trending-up")
local Extra = Tab:AddRightGroupbox("Extras", "gift")

local function flag(key)
	return function(state)
		on[key] = state == true
	end
end
local function seconds(apply)
	return function(text)
		local v = tonumber(text)
		if v and v >= 5 then
			apply(v)
		end
	end
end

Core:AddToggle("Fish", {
	Text = "自动钓鱼",
	Tooltip = "走到码头上，然后每约 3.1 秒完美抛竿 + 即时捕获（无计量、无收线、无过场）",
	Default = false,
	Callback = flag("fish"),
})
Core:AddToggle("Lift", {
	Text = "自动举重",
	Tooltip = "在地块杠上举重练力量（= 抛竿距离 = 生态）。同时开启自动钓鱼时轮流",
	Default = false,
	Callback = flag("lift"),
})
Core:AddInput("FishFor", {
	Text = "钓鱼（秒，两者开启时）",
	Default = tostring(FISH_FOR),
	Numeric = true,
	Finished = true,
	Callback = seconds(function(v)
		fishFor = v
	end),
})
Core:AddInput("LiftFor", {
	Text = "举重（秒，两者开启时）",
	Default = tostring(LIFT_FOR),
	Numeric = true,
	Finished = true,
	Callback = seconds(function(v)
		liftFor = v
	end),
})
Core:AddToggle("Manage", {
	Text = "装备最佳 + 领取图鉴",
	Tooltip = "每 8 次捕获以及每段钓鱼后：装备最佳用最高收益物填满围栏，领取图鉴的新种类奖励",
	Default = false,
	Callback = flag("manage"),
})
Spend:AddToggle("Upgrades", {
	Text = "自动升级",
	Tooltip = "下一杠铃、下一围栏等级（然后坦克增益）、能支付的最佳鱼饵；现金足够时立即购买。任意位置生效",
	Default = false,
	Callback = flag("upgrades"),
})
Spend:AddToggle("Rebirth", {
	Text = "自动重生",
	Tooltip = "现金和力量足够时重生：现金 +0.5x，力量速率 x1.5。重置现金、等级、力量；保留动物、杠铃、围栏、鱼饵",
	Default = false,
	Callback = flag("rebirth"),
})
Extra:AddToggle("Playtime", {
	Text = "领取时长+礼物",
	Tooltip = "每个时长奖励解锁时领取，免费礼物计时结束时领取",
	Default = false,
	Callback = flag("playtime"),
})
Extra:AddToggle("Potions", {
	Text = "使用药水",
	Tooltip = "使用已存放且效果尚未生效的药水（现金、力量）",
	Default = false,
	Callback = flag("potions"),
})

local note = "idle"
local nextStrip = 0
table.insert(
	conns,
	RunService.Heartbeat:Connect(function()
		if pending.now then
			note, pending.now = pending.now, nil
		end
		local now = os.clock()
		if now < nextStrip then
			return
		end
		nextStrip = now + 0.5
		local n, cost, need = rebirthNeeds()
		pcall(Window.SetStatus, Window, {
			{ "Cash", fmt(money()) },
			{ "Income", fmt(attr("Income")) .. "/s" },
			{ "Strength", fmt(attr("Strength")) },
			{ "Biome", stats.biome },
			{ "Mode", mode == "off" and "off" or mode .. (on.fish and on.lift and (" %ds"):format(math.max(0, phaseEnds - now)) or "") },
			{ "Catches", ("%d (%d refused)"):format(stats.caught, stats.refused) },
			{ "Reps", ("%d (%d x2)"):format(stats.reps, stats.boosts) },
			{ "Pen", tostring(attr("PenCapacity") or "-") },
			{ "Rebirth", ("%d, next %s + %s str"):format(n, fmt(cost), fmt(need)) },
			{ "Last", stats.last },
			{ "Now", note },
		})
	end)
)

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

Window:AddSettingsTab("FishForSeaAnimals", {})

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
	for k in pairs(on) do
		on[k] = false
	end
	running = false
	leaveDock() -- hand the character back: the dock and the bar both hold WalkSpeed at 0
	leaveLift()
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().seaAnimalsStop = nil
end)

getgenv().seaAnimalsStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().seaAnimalsStop = nil
end
