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

--[[ Fish for Secret Animals -- instant perfect casts, training, upgrades, best beasts penned (107192230357786)

     FISH   : rides your pet out to the farthest spot your Power reaches and casts from it, back to back:
              ~35 casts a minute in your best biome, none of the throw / flight / reel / reveal sequence.
              No ride pet: casts from the ledge instead (~10 a minute since v331). Pair it with the game's
              own Settings > Auto Sell: those catches sell on the spot, no stall trips
     TRAIN  : stand on your plot's pull-up bar and train, pressing every 2x rep (the only XP / Power
              source: catches give none). Both on: fish FISH_FOR, train TRAIN_FOR, repeat
     PEN    : the Beasts panel's "Equip Best" every few seconds, so your best catch earns at once
     SELL   : storage holds 100; at SELL_AT the cheapest stored beasts are sold at the SELL stall
     BUY    : next rod / next pull-up bar as soon as cash covers it; keeps the best cash bait stocked
     EXTRAS : daily + index rewards, nest eggs once ready, every code in the game's Config, best pet
     LEGENDS: everything above also runs in the Sea of Legends (World 2, Prestige 1 or 2e13 Power):
              its ledge, its gym, its stall, Legend Power for the reach. There the bar toggle buys
              Legend bars, plus Legend pen tiers and Mastery points, all with Legend Coins.
              Buttons take you there and back

     How it works (probed live, v300): a cast is CastBegin() -> Cast(bar, power) -> ClaimCatch(id),
     all RemoteFunctions through PlayerScripts.Client.Net. Cast's first argument is the client's own
     power-bar point (1 = top = PERFECT; BarPoints clamps it to PowerBarMax 25), the second is clamped
     server-side (100 landed at a normal distance). The ~30s between Cast and ClaimCatch is all
     client animation: ClaimCatch 0.2s after Cast lands the catch. CastBegin refuses (bare false)
     outside the ledge box (Config.CastLineX..LedgeX, CastZ0..CastZ1) and for ~0.2s after a hop; the
     server sends you back to the hub after every claim, so each cast hops back (~110 studs).
     Distance (= luck and biome) comes from the Power stat, i.e. training. CastBegin's table return is
     a SECRET CAST's pre-roll; CastEnd + CastBegin keeps the same roll (no free reroll), and a begin
     spends no bait. Training: StartTraining is ignored away from Map.Gym.PullUpBar_<PlotIndex>; reps
     tick server-side, DoubleRep is a window the attribute of that name opens. FillPen, BuyTier("Bar"),
     Buy("Rod", id), Buy("Bait", id), RedeemCode, Claim, NestHatch all answer from anywhere.
     SellBeast(id) says "Walk up to the SELL stall to sell." away from Map.Stands.Sell (took at 7
     studs); it pays V x Config.SellSeconds. Sell() with no id sells only the beast you carry.
     v331 (2026-12-07): the server now refuses a ledge Cast (bare nil) until ~FlightTime(Distance) after
     the last one landed: 5.1s at 6290 studs, so ~6.3s a catch. Riding is the way round it: at the
     ledge, Ride("sea", petId) mounts a NestRides pet and puts you on the lane; the client may then
     PivotTo the rider anywhere up to Config.CastDistanceFor(Power) - FishAhead past LedgeX (the
     game's own AfkRejoin does the same), and CastBegin("ride") -> Cast(nil, nil) -> ClaimCatch lands
     every ~1.7s in the biome under the pet (Anomaly at 6128, Distance 6264), position untouched.
     Ride("shore") then Ride("off") brings you back. Settings.AutoSell (SetSetting "AutoSell", a
     rarity Id or "") makes ClaimCatch answer "sold", cash; never an only copy, shiny, Kaiju, legend.
     PROBED AND DEAD: cast power > 1 (clamped), rerolling a secret cast, Sell() as a bulk sell,
     ride-casting past your reach ("Too far out! Train to fish this far."), Ride("sea") away from
     the ledge ("Ride up to the water first!"), SellBeast away from the stall (still stall-only).
     SellAll sells every unlocked, unpenned beast, Secrets included: not wired.
     Sea of Legends (probed 2026-12-07): Remotes.Legends "Go" / "Back" travel from anywhere (World
     attribute 1 <-> 2); Config.Legend holds LedgeX / CastLineX (+20000), LaneLength 2604 and the bar,
     pen and Mastery prices. Map.Legends.Hub has its own Gym.PullUpBar_<PlotIndex> and Stands.Sell.
     CastBegin / Cast / ClaimCatch, Ride("sea") at its ledge, StartTraining at its bar all work as in
     World 1 (Legend Strength 0 -> 3 in 12s). BuyTier("Bar") answers false there; the Legend bar is
     Legends("Bar") -> true, name. Legends("Pen") -> true. Legends("Mastery", node, 1) -> true, 1.
     Not wired (Robux): NestInsta, AutoThrow pass, premium baits / rods' Robux route, Admin remote.
     Movement: hop, kept to 80 studs per jump, glide held to 3000 studs/s (Z.moves 2026-11-21, user's
     standing yes to teleports).

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().fishSecretStop() ]]

-- config ---------------------------------------------------------------------
local HOP_MAX = 80 -- studs per jump; the measured keep. Lower if hops start snapping back.
local HOP_SETTLE = 0.25 -- seconds after a hop before CastBegin; at 0 the server hasn't seen the move yet
local CAST_GAP = 1.5 -- Config.CastCooldown; seconds between CastBegins. Raise if begins get refused in a row.
local RIDE_GAP = 1.7 -- seconds between landed casts from a pet (measured 1.67-1.87); lower = more nil casts
local REACH_MARGIN = 60 -- studs short of your cast reach where the pet parks; past the reach is "Too far out!"
local RIDE_SETTLE = 2 -- after Ride("sea") / Ride("shore"), for the server's trip to finish
local RIDE_RETRY = 15 -- after a refused ride-out, ledge casting for this long before trying the pet again
local CALL_TIMEOUT = 8 -- seconds before a hung InvokeServer is abandoned
local RETRY = 2 -- seconds after a refused step
local FISH_FOR = 300 -- seconds of fishing per cycle when training is on too (panel input)
local TRAIN_FOR = 60 -- seconds of training per cycle when fishing is on too (panel input)
local SELL_AT = 90 -- beasts owned (Config.MaxBeasts is 100) that sends the fisher to the stall
local SELL_TO = 60 -- sell the cheapest stored ones down to this many
local PEN_EVERY = 5 -- seconds between Equip Best calls
local BUY_EVERY = 2 -- seconds between upgrade checks
local BAIT_MIN = 50 -- keep at least this many of the best cash bait (packs of 10)
local CLAIM_EVERY = 300 -- seconds between daily / index / nest / pet passes

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().fishSecretStop then
	getgenv().fishSecretStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[fishsecret]", ...)
end

local note, lastSaid, lastBeat = "idle", nil, os.clock()
local function say(msg)
	note = msg
	lastBeat = os.clock() -- the watchdog's breadcrumb: every step says something
	if msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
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

-- world ----------------------------------------------------------------------
local okMods, Net, Config = pcall(function()
	return require(player:WaitForChild("PlayerScripts"):WaitForChild("Client"):WaitForChild("Net", 15)),
		require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config", 15))
end)
if not (okMods and type(Net) == "table" and type(Net.invoke) == "function") then
	warn("[fishsecret] the game's Net / Config modules did not load: wrong game?", Net)
	return
end

-- The game starts its own "CLICK TO CAST!" (WalkSpeed 0, you're stuck in it) whenever you stand idle
-- in the ledge box; Cast.hold is the hook its Eggs / Ride controllers chain to stop that, so we
-- chain it too while the farm runs.
local okCast, Cast = pcall(function()
	return require(player.PlayerScripts.Client:WaitForChild("Cast", 10))
end)
local castHoldPrev, castMuted = nil, false

-- The remotes skip the game's reveal, so nothing on screen says a catch landed: put each one in the
-- game's own toast. Its 4th argument is a key: a new toast replaces the last one instead of stacking.
local okUI, GameUI = pcall(function()
	return require(player.PlayerScripts.Client:WaitForChild("UI", 10))
end)
local function toast(msg, kind)
	if okUI and type(GameUI) == "table" and type(GameUI.toast) == "function" then
		pcall(GameUI.toast, msg, kind, 2.5, "zegionCatch")
	end
end
local function muteAutoCast(on)
	if not (okCast and type(Cast) == "table") or castMuted == on then
		return
	end
	castMuted = on
	if on then
		castHoldPrev = Cast.hold
		Cast.hold = function(...)
			return true
		end
	else
		Cast.hold = castHoldPrev
	end
end

-- Net.invoke pcalls but has no timeout, and a parked InvokeServer is a farm that silently stops.
local function call(name, ...)
	local args = table.pack(...)
	local res, done = nil, false
	task.spawn(function()
		res = table.pack(Net.invoke(name, table.unpack(args, 1, args.n)))
		done = true
	end)
	local untilT = os.clock() + CALL_TIMEOUT
	while not done and os.clock() < untilT do
		task.wait()
	end
	if not done then
		log("timed out:", name)
		return nil, "timeout"
	end
	return table.unpack(res, 1, res.n)
end

local function fire(name, ...)
	pcall(Net.fire, name, ...)
end

-- The game's own save mirror (the State event), so nothing here depends on what is streamed in.
local function state()
	return type(Net.State) == "table" and Net.State or {}
end

-- The Sea of Legends (World 2) runs the same mechanics on its own map 20000 studs east: its own ledge,
-- gym, sell stall, Legend Coins, Legend Power and the Legends remote for bars / pen / mastery.
-- Everything world-shaped is read per call, so a portal mid-run just switches the farm over.
local L2 = Config.Legend
local function two()
	return L2 ~= nil and player:GetAttribute("World") == 2
end
local function hub() -- the folder holding this world's Gym and Stands
	local map = workspace:FindFirstChild("Map")
	if two() then
		local legends = map and map:FindFirstChild("Legends")
		return legends and legends:FindFirstChild("Hub")
	end
	return map
end
local function ledgeX()
	return two() and L2.LedgeX or Config.LedgeX or -117.2
end
local function castLineX()
	return two() and L2.CastLineX or Config.CastLineX or -129.2
end
local function coins()
	return tonumber(player:GetAttribute(two() and "LegendCoins" or "Cash")) or 0
end

-- The beasts the game shows in this world (BeastInWorld), so a sell in one world never thins the other.
local function beasts()
	local all, stored = 0, {}
	local inWorld = Config.BeastInWorld
	for _, b in pairs(state().Beasts or {}) do
		if not inWorld or inWorld(b, two()) then
			all += 1
			if b.S == "store" and not b.L then
				stored[#stored + 1] = b
			end
		end
	end
	return all, stored
end

local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end

local function root()
	local char = player.Character
	return char and char:FindFirstChild("HumanoidRootPart")
end

-- The cast box from the game's own numbers: between the cast line and the ledge, mid-lane.
local LEDGE_Z = ((Config.CastZ0 or -6.8) + (Config.CastZ1 or 85.5)) / 2
local function ledge()
	return Vector3.new((castLineX() + ledgeX()) / 2, 87.2, LEDGE_Z)
end

local function barSpot()
	local h = hub()
	local gym = h and h:FindFirstChild("Gym")
	local bar = gym and gym:FindFirstChild("PullUpBar_" .. tostring(player:GetAttribute("PlotIndex")))
	return bar and bar:GetPivot().Position + Vector3.new(0, 3, 0)
end

local function stallSpot()
	local h = hub()
	local stands = h and h:FindFirstChild("Stands")
	local sell = stands and stands:FindFirstChild("Sell")
	local p = sell and sell:GetPivot().Position
	return p and Vector3.new(p.X - 7, 87.2, p.Z) -- 7 studs in front of the stall, hub side (took live)
end

local stopTraining -- below; a hop off the bar needs it

local function atSea()
	local char = player.Character
	return char ~= nil and char:GetAttribute("RideSea") == true
end

-- Back to shore and off the pet: every other step (bar, stall, ledge) is on foot.
local function offSea()
	local char = player.Character
	if not (char and char:GetAttribute("Riding")) then
		return
	end
	if atSea() then
		call("Ride", "shore")
		task.wait(RIDE_SETTLE)
	end
	if char:GetAttribute("Riding") then -- shore after a sea ride usually dismounts by itself
		call("Ride", "off")
	end
	task.wait(1) -- a hop straight after the dismount was pulled back once
end

-- Teleport first, in jumps of at most HOP_MAX. A hop off the bar can be undone, and landing back in
-- the bar's circle makes the game's own controller start training again (seen live: the farm then sat
-- pinned for 15 min), so a revert stops training again and retries with a longer settle.
local function hopTo(spot)
	local r = root()
	if not (r and spot) then
		return false
	end
	offSea()
	r = root() or r
	for try = 1, 3 do
		stopTraining()
		local from = r.Position
		local dist = (flat(spot) - flat(from)).Magnitude
		if dist < 6 then
			return true
		end
		local legs = math.ceil(dist / HOP_MAX)
		for i = 1, legs do
			local p = from:Lerp(spot, i / legs)
			r.AssemblyLinearVelocity = Vector3.zero
			r.CFrame = CFrame.new(Vector3.new(p.X, spot.Y, p.Z))
			task.wait(i < legs and 0.05 or HOP_SETTLE * try)
		end
		if (flat(r.Position) - flat(spot)).Magnitude < 6 then
			return true
		end
		say(("hop reverted (try %d)"):format(try))
		task.wait(0.5 * try)
	end
	-- shortcut: walk is the only fallback, add a glide rung if hops ever keep reverting
	say("hops reverted, walking")
	stopTraining()
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	local untilT = os.clock() + 10 -- MoveToFinished never fires while the server pins you: bound it
	while hum and os.clock() < untilT and (flat(r.Position) - flat(spot)).Magnitude >= 6 do
		hum:MoveTo(spot)
		task.wait(0.5)
	end
	return (flat(r.Position) - flat(spot)).Magnitude < 6
end

-- fish / sell / train -------------------------------------------------------
local stats = { caught = 0, refused = 0, sold = 0, soldFor = 0, rods = 0, bars = 0, baits = 0, last = "-" }
local want = { fish = false, train = false, sell = false, pen = false }
local lastCast = 0

-- A hop fired while the server still has you on the bar is undone (seen live), so wait it out,
-- re-sending the stop each second in case one was dropped.
function stopTraining()
	local char = player.Character
	if not (char and char:GetAttribute("Training")) then
		return
	end
	local untilT = os.clock() + 4
	while char:GetAttribute("Training") and os.clock() < untilT do
		fire("StopTraining")
		local beat = os.clock() + 1
		while char:GetAttribute("Training") and os.clock() < beat do
			task.wait(0.05)
		end
	end
	task.wait(0.3)
end

local function sellDown(alive)
	local all, stored = beasts()
	if all < SELL_AT then
		return
	end
	if want.pen then
		fire("FillPen") -- the best go into the pen before anything is sold
		task.wait(0.5)
		all, stored = beasts()
	end
	table.sort(stored, function(a, b)
		return (a.V or 0) < (b.V or 0)
	end)
	if not hopTo(stallSpot()) then
		say("sell stall not reachable")
		task.wait(RETRY)
		return
	end
	local n = 0
	for _, b in ipairs(stored) do
		if all <= SELL_TO or not alive() then
			break
		end
		local def = Config.BeastById and Config.BeastById[b.K] or {}
		if not def.Exclusive and def.Rarity ~= "Secret" then
			local ok, got = call("SellBeast", b.Id)
			if ok then
				all -= 1
				n += 1
				stats.sold += 1
				stats.soldFor += tonumber(got) or 0
			else
				say("sell refused: " .. tostring(got))
				break
			end
		end
	end
	say(("sold %d, %d beasts left"):format(n, all))
end

local function claim(c)
	local got, where, money = call("ClaimCatch", c.Id)
	if not got then
		stats.refused += 1
		fire("CastEnd")
		say("claim refused: " .. tostring(where))
		return
	end
	stats.caught += 1
	local what = ("%s %s%s"):format(tostring(c.Rarity), c.Mutation and c.Mutation ~= "" and (c.Mutation .. " ") or "", tostring(c.Name))
	stats.last = what .. " " .. fmt(c.Value) .. "/s"
	if where == "sold" then -- the game's own Auto Sell setting took it
		stats.sold += 1
		stats.soldFor += tonumber(money) or 0
	end
	say(("caught %s in %s (%s)"):format(what, tostring(c.Biome), tostring(where or "storage")))
	toast(
		("Caught %s! %s/s%s"):format(what, fmt(c.Value), where == "sold" and (" (sold " .. fmt(money) .. ")") or ""),
		c.Secret and "gold" or "info"
	)
end

-- A pet to ride: an equipped one you can ride first, else any ride you own.
local function ridePet()
	local rides = state().NestRides or {}
	for _, id in ipairs(state().PetsOn or {}) do
		if rides[id] then
			return id
		end
	end
	return next(rides)
end

-- Cast from the pet at the far end of your reach. False = no pet (or it was refused): use the ledge.
local rideOffUntil = 0
local function rideCast()
	local pet = os.clock() >= rideOffUntil and ridePet()
	local char = player.Character
	if not (pet and char) then
		return false
	end
	if not atSea() then
		if not hopTo(Vector3.new(ledgeX() - 2, 87.2, LEDGE_Z)) then
			task.wait(RETRY)
			return true
		end
		local ok, msg = call("Ride", "sea", pet)
		local untilT = os.clock() + RIDE_SETTLE + 3
		while ok and not atSea() and os.clock() < untilT do
			task.wait(0.1)
		end
		if not (ok and atSea()) then
			-- "Finish what you're doing first!" = a cast or training the server still holds open
			rideOffUntil = os.clock() + RIDE_RETRY
			say(("ride out refused (%s %s), casting from the ledge"):format(tostring(ok), tostring(msg)))
			return false
		end
		task.wait(RIDE_SETTLE) -- the ride-out trip parks the pet at the lane start; moving it sooner gets undone
	end
	local power = tonumber(player:GetAttribute(two() and "LegendPower" or "Power")) or 1
	local reach = Config.CastDistanceFor(power, 1, Config.PowerBarMax)
	local lane = (two() and L2.LaneLength or Config.LaneLength) or math.huge
	local x = math.clamp(
		reach - ((Config.Ride or {}).FishAhead or 18) - REACH_MARGIN,
		20, -- the sea starts 14 past the ledge (Ride.lua's lane box)
		lane - 40
	) + ledgeX()
	local piv = char:GetPivot()
	if math.abs(piv.X - x) > 30 then
		char:PivotTo(CFrame.new(x, piv.Y, piv.Z) * piv.Rotation)
		task.wait(1.5) -- the first cast after the move landed at 1.5s
		if math.abs(char:GetPivot().X - x) > 30 then
			return true -- undone (a Pond catch, seen live): move again on the next pass, never cast short
		end
	end
	local w = RIDE_GAP - (os.clock() - lastCast)
	if w > 0 then
		task.wait(w)
	end
	local ok, why = call("CastBegin", "ride")
	if ok ~= true then
		stats.refused += 1
		say("ride cast refused: " .. tostring(why))
		task.wait(RETRY)
		return true
	end
	local c = call("Cast", nil, nil)
	if type(c) ~= "table" or not c.Id then
		fire("CastEnd")
		task.wait(0.3) -- too soon after the last catch: the server answers nil
		return true
	end
	lastCast = os.clock()
	claim(c)
	return true
end

local casting = false -- a cast in flight: leaveLedge waits for it, or it lands you back on the ledge
local function castOnceInner(alive)
	stopTraining()
	if want.sell then
		sellDown(alive)
	end
	if rideCast() then
		return
	end
	local r = root()
	if not r then
		task.wait(RETRY)
		return
	end
	local spot = ledge()
	if (flat(r.Position) - flat(spot)).Magnitude > 6 and not hopTo(spot) then
		task.wait(RETRY)
		return
	end
	local w = CAST_GAP - (os.clock() - lastCast)
	if w > 0 then
		task.wait(w)
	end
	-- the server takes a moment to see the hop: retry a refused begin on a short ladder
	local ok
	for _, gap in ipairs({ 0, 0.35, 1, 2 }) do
		task.wait(gap)
		ok = call("CastBegin")
		if ok or not alive() then
			break
		end
	end
	if not ok then
		stats.refused += 1
		say("cast refused at " .. tostring(flat(r.Position)))
		task.wait(RETRY)
		return
	end
	lastCast = os.clock()
	local c = call("Cast", 1, player:GetAttribute("CastPower") or 1) -- 1 = top of the bar: PERFECT
	if type(c) ~= "table" or not c.Id then
		stats.refused += 1
		fire("CastEnd")
		say("cast returned " .. tostring(c))
		task.wait(0.3)
		return
	end
	claim(c)
end

local function castOnce(alive)
	casting = true
	local ok, err = pcall(castOnceInner, alive)
	casting = false
	if not ok then
		error(err, 0)
	end
end

-- Keeps training going for `seconds`, pressing every double-rep window.
local function trainFor(seconds, alive)
	local untilT = os.clock() + seconds
	while os.clock() < untilT and alive() do
		local char = player.Character
		if not (char and char:GetAttribute("Training")) then
			if not hopTo(barSpot()) then
				say("pull-up bar not found")
				task.wait(RETRY)
				continue
			end
			fire("StartTraining")
			task.wait(0.5)
			if not (player.Character and player.Character:GetAttribute("Training")) then
				say("training did not start")
				task.wait(RETRY)
				continue
			end
		end
		if player:GetAttribute("DoubleRep") == true then
			fire("DoubleRep")
			task.wait(0.3)
		end
		say(("training (level %s)"):format(tostring(player:GetAttribute(two() and "LegendStrength" or "Level") or "?")))
		task.wait(0.1)
	end
end

-- One generation counter per toggle: off-then-on inside one wait must not leave the old thread alive.
local function makeLoop(pass)
	local L = { on = false, gen = 0 }
	function L.set(onNow)
		L.on = onNow
		L.gen += 1
		if not onNow then
			return
		end
		local mine = L.gen
		local function alive()
			return L.on and L.gen == mine
		end
		task.spawn(function()
			while alive() do
				local ok, err = pcall(pass, alive)
				if not ok then
					warn("[fishsecret] pass threw:", err)
					task.wait(RETRY)
				end
			end
		end)
	end
	return L
end

-- Fishing, selling and training share the character (the server refuses a cast while training), so
-- one loop owns all three and alternates when fishing and training are both on.
local body = makeLoop(function(alive)
	if want.fish and want.train then
		local untilT = os.clock() + FISH_FOR
		while os.clock() < untilT and alive() and want.fish do
			castOnce(alive)
		end
		if alive() and want.train then
			trainFor(TRAIN_FOR, function()
				return alive() and want.train
			end)
		end
	elseif want.fish then
		castOnce(alive)
	elseif want.train then
		trainFor(5, function()
			return alive() and want.train and not want.fish
		end)
	elseif want.sell then
		sellDown(alive)
		task.wait(RETRY)
	end
end)

local leaveLedge -- below: it needs the body loop's state
local function setBody(kind, on)
	want[kind] = on
	if kind == "train" and not on then
		task.spawn(stopTraining)
	end
	if want.fish or want.train or want.sell then
		muteAutoCast(true)
		if not body.on then
			body.set(true)
		end
	else
		body.set(false)
		say("stopped")
		task.spawn(leaveLedge)
	end
end

-- Step off the ledge before giving the game its auto-cast back, or it starts one on you at once.
function leaveLedge()
	local untilT = os.clock() + 8
	while casting and os.clock() < untilT do
		task.wait(0.1)
	end
	offSea()
	local r = root()
	local p = r and r.Position
	if p and p.X >= castLineX() - 1 and p.X <= ledgeX() + 1 and math.abs(p.Z - LEDGE_Z) < 60 then
		r.CFrame = CFrame.new(Vector3.new(castLineX() - 6, p.Y, p.Z))
	end
	task.wait(0.3)
	muteAutoCast(false)
end

-- upgrades, pen and extras (remote from anywhere: none of these take the body) ---
local function sleep(seconds, alive)
	local untilT = os.clock() + seconds
	while os.clock() < untilT and alive() do
		task.wait(0.25)
	end
end

local penner = makeLoop(function(alive)
	fire("FillPen")
	sleep(PEN_EVERY, alive)
end)

local function nextRod()
	local cur = player:GetAttribute("Rod")
	local excl = {}
	for _, id in ipairs(Config.ExclusiveRods or {}) do
		excl[id] = true
	end
	for i, rod in ipairs(Config.Rods or {}) do
		if rod.Id == cur then
			local n = Config.Rods[i + 1]
			return n and not excl[n.Id] and (n.Price or 0) > 0 and n or nil
		end
	end
	return nil
end

-- The best bait cash can buy: the luckiest one with a cash price and no Robux route.
local BEST_BAIT
for _, b in ipairs(Config.Baits or {}) do
	if (b.Price or 0) > 0 and (b.Robux or 0) == 0 and (not BEST_BAIT or (b.Luck or 0) > (BEST_BAIT.Luck or 0)) then
		BEST_BAIT = b
	end
end

-- Sea of Legends spends Legend Coins through the Legends remote: "Bar" (next Legend bar), "Pen" (next
-- Legend pen tier), "Mastery", node, 1 (one point; the first point is free). Prices from LegendConfig.
local function attr(name)
	return tonumber(player:GetAttribute(name)) or 0
end
local function cheapestMastery()
	local mine = { Mastery = {} }
	for _, n in ipairs(L2.Mastery.Nodes) do
		mine.Mastery[n.Id] = attr("Mastery" .. n.Id)
	end
	local best, bestPrice
	for _, n in ipairs(L2.Mastery.Nodes) do
		local p = Config.MasteryPrice(mine, n.Id)
		if p and (not bestPrice or p < bestPrice) then
			best, bestPrice = n.Id, p
		end
	end
	return best, bestPrice
end

local buy = { rod = false, bar = false, bait = false, pen = false, mastery = false }
local function legendBuys()
	local lc = attr("LegendCoins")
	local bar = buy.bar and Config.LegendBarPrice and Config.LegendBarPrice({ LegendBarTier = attr("LegendBarTier") })
	if bar and bar <= lc then
		local ok, name = call("Legends", "Bar")
		if ok then
			stats.bars += 1
			log("bought legend bar", tostring(name), fmt(bar))
			lc -= bar
		end
	end
	local pen = buy.pen and Config.LegendPenPrice and Config.LegendPenPrice({ LegendPenTier = attr("LegendPenTier") })
	if pen and pen <= lc and call("Legends", "Pen") then
		log("bought legend pen tier", attr("LegendPenTier"), fmt(pen))
		lc -= pen
	end
	local node, price = nil, nil
	if buy.mastery and Config.MasteryPrice then
		node, price = cheapestMastery()
	end
	if node and price <= lc and call("Legends", "Mastery", node, 1) then
		log("mastery", node, attr("Mastery" .. node), fmt(price))
	end
end

local buyer = makeLoop(function(alive)
	if two() then
		legendBuys()
		sleep(BUY_EVERY, alive)
		return
	end
	local cash = tonumber(player:GetAttribute("Cash")) or 0
	local rod = buy.rod and nextRod()
	if rod and rod.Price <= cash then
		if call("Buy", "Rod", rod.Id) then
			stats.rods += 1
			log("bought rod", rod.Id, fmt(rod.Price))
			cash -= rod.Price
		end
	end
	local tier = (player:GetAttribute("BarTier") or 0) + 1
	local bar = buy.bar and Config.BarTiers and Config.BarTiers[tier]
	if bar and bar.Price <= cash then
		if call("BuyTier", "Bar") then
			stats.bars += 1
			log("bought bar", bar.Name, fmt(bar.Price))
			cash -= bar.Price
		end
	end
	if buy.bait and BEST_BAIT then
		local have = (state().Baits or {})[BEST_BAIT.Id] or 0
		if have < BAIT_MIN and BEST_BAIT.Price <= cash and call("Buy", "Bait", BEST_BAIT.Id) then
			stats.baits += BEST_BAIT.Pack or 10
		end
		-- only re-equip off the free fallback: a premium bait you picked by hand stays on
		local on = player:GetAttribute("Bait")
		if (on == nil or on == "Worm") and ((state().Baits or {})[BEST_BAIT.Id] or 0) > 0 then
			call("Equip", "Bait", BEST_BAIT.Id)
		end
	end
	sleep(BUY_EVERY, alive)
end)

local extras = { claims = false, nest = false, pet = false }
local claimer = makeLoop(function(alive)
	if extras.claims then
		call("Claim", "Daily")
		local done = state().IndexClaimed or {}
		local biomes = table.clone(Config.Biomes or {})
		for _, b in ipairs(L2 and L2.Biomes or {}) do
			table.insert(biomes, b)
		end
		for _, b in ipairs(biomes) do
			if not alive() then
				break
			end
			if not done[b.Id] then
				local ok, msg = call("Claim", "Index", b.Id)
				if ok then
					log("index reward:", b.Id, tostring(msg))
				end
				task.wait(0.6)
			end
		end
	end
	if extras.nest then
		local now = workspace:GetServerTimeNow()
		for _, egg in ipairs(state().NestEggs or {}) do
			if (tonumber(egg.R) or math.huge) <= now then
				local res = call("NestHatch", egg.Id)
				log("nest hatch", egg.T, type(res) == "table" and "ok" or tostring(res))
			end
		end
	end
	if extras.pet then
		call("PetEquip", "Best")
	end
	sleep(extras.nest and 30 or CLAIM_EVERY, alive)
end)

local function redeemAll()
	for code, def in pairs(Config.Codes or {}) do
		if not def.Users then -- a code with a Users list is staff-only
			local ok, msg = call("RedeemCode", code)
			log("code", code, tostring(ok), tostring(msg))
			task.wait(2.5) -- the server says "Slow down a little!" under ~2s
		end
	end
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Fish for Secret Animals", statusBar = true })
if not Window then
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "fish")
local Farm = Tab:AddLeftGroupbox("Farm", "anchor")

Farm:AddToggle("AutoFish", {
	Text = "自动完美抛竿",
	Tooltip = "骑着宠物到力量可达的最远处并从其上抛竿：每分钟约 35 次，无动画。无骑乘宠物：从平台（每分钟约 10 次）",
	Default = false,
	Callback = function(on)
		pcall(setBody, "fish", on)
	end,
})

Farm:AddToggle("AutoTrain", {
	Text = "自动训练",
	Tooltip = "在单杠训练，每次 x2 都按。同时开启自动抛竿时轮流",
	Default = false,
	Callback = function(on)
		pcall(setBody, "train", on)
	end,
})

Farm:AddInput("FishFor", {
	Text = "每轮钓鱼秒数",
	Tooltip = "两者都开时：钓这么久，然后训练",
	Default = tostring(FISH_FOR),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		FISH_FOR = math.max(10, tonumber(text) or FISH_FOR)
	end,
})

Farm:AddInput("TrainFor", {
	Text = "每轮训练秒数",
	Tooltip = "两者都开时：每个训练块持续多久",
	Default = tostring(TRAIN_FOR),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		TRAIN_FOR = math.max(5, tonumber(text) or TRAIN_FOR)
	end,
})

Farm:AddToggle("AutoPen", {
	Text = "自动装备最佳",
	Tooltip = "野兽面板的装备最佳每 " .. PEN_EVERY .. "s: your best catches go in the pen",
	Default = false,
	Callback = function(on)
		want.pen = on
		pcall(penner.set, on)
	end,
})

Farm:AddToggle("AutoSell", {
	Text = "自动出售存储",
	Tooltip = "于 " .. SELL_AT .. " beasts (cap 100): sell the cheapest stored ones down to " .. SELL_TO .. " at the SELL stall. Never pen, locked, carried, exclusive or Secret",
	Default = false,
	Callback = function(on)
		pcall(setBody, "sell", on)
	end,
})

local Ups = Tab:AddRightGroupbox("Upgrades", "arrow-up")

local function buyRow(idx, key, text, tip)
	Ups:AddToggle(idx, {
		Text = text,
		Tooltip = tip,
		Default = false,
		Callback = function(on)
			buy[key] = on
			local any = buy.rod or buy.bar or buy.bait or buy.pen or buy.mastery
			if any ~= buyer.on then -- set() on every row would start one buyer per row
				pcall(buyer.set, any)
			end
		end,
	})
end
buyRow("AutoRod", "rod", "Auto buy next rod", "Buys the next rod (cash) as soon as you can afford it")
buyRow("AutoBar", "bar", "Auto buy next pull-up bar", "Buys the next bar as soon as you can afford it: XP per rep doubles each tier. In the Sea of Legends, the next Legend bar (Legend Coins)")
buyRow("AutoBait", "bait", "Auto buy bait", "Keeps " .. BAIT_MIN .. "+ " .. (BEST_BAIT and BEST_BAIT.Name or "bait") .. " stocked. Premium baits are left alone")
buyRow("AutoLegendPen", "pen", "Auto buy Legend pen", "Sea of Legends: the next Legend pen tier (+2 slots) with Legend Coins")
buyRow("AutoMastery", "mastery", "Auto buy Mastery", "Sea of Legends: the cheapest Mastery point (Luck / Mutation / Size) with Legend Coins")

local Sea = Tab:AddLeftGroupbox("Sea of Legends", "crown")
Sea:AddButton({
	Text = "前往传说之海",
	Func = function()
		task.spawn(function()
			offSea()
			local ok, msg = call("Legends", "Go")
			say(ok and "in the Sea of Legends" or ("Sea of Legends: " .. tostring(msg)))
		end)
	end,
})
Sea:AddButton({
	Text = "返回大厅",
	Func = function()
		task.spawn(function()
			offSea()
			local ok, msg = call("Legends", "Back")
			say(ok and "back in the hub" or ("back: " .. tostring(msg)))
		end)
	end,
})

local Ext = Tab:AddRightGroupbox("Extras", "gift")
local function extraRow(idx, key, text, tip)
	Ext:AddToggle(idx, {
		Text = text,
		Tooltip = tip,
		Default = false,
		Callback = function(on)
			extras[key] = on
			local any = extras.claims or extras.nest or extras.pet
			if any ~= claimer.on then
				pcall(claimer.set, any)
			end
		end,
	})
end
extraRow("AutoClaims", "claims", "Claim daily + index", "Daily reward and each finished biome's index reward")
extraRow("AutoNest", "nest", "Auto hatch nest eggs", "Hatches each nest egg once its timer is up (never the paid Insta Hatch)")
extraRow("AutoPet", "pet", "Equip best pet", "PetEquip Best every few minutes")
Ext:AddButton({
	Text = "兑换所有代码",
	Func = function()
		task.spawn(redeemAll)
	end,
})

local conns = {}
local nextStrip = 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	local now = os.clock()
	if now < nextStrip then
		return
	end
	nextStrip = now + 0.5
	local all = beasts()
	pcall(Window.SetStatus, Window, {
		{ two() and "Coins" or "Cash", fmt(coins()) },
		{ "Income", fmt(player:GetAttribute(two() and "LegendIncome" or "Income")) .. "/s" },
		{ "Level", tostring(player:GetAttribute(two() and "LegendStrength" or "Level") or "-") },
		{ "Caught", stats.caught .. (stats.refused > 0 and (" (" .. stats.refused .. " refused)") or "") },
		{ "Beasts", all .. "/" .. tostring(Config.MaxBeasts or 100) },
		{ "Sold", stats.sold .. " for " .. fmt(stats.soldFor) },
		{ "Bought", stats.rods .. " rods, " .. stats.bars .. " bars" },
		{ "Last", stats.last },
		{ "Now", note },
	})
end))

-- watchdog: a farm parked in a yield can't report, so a separate beat names where it stopped
table.insert(conns, RunService.Heartbeat:Connect(function()
	if body.on and os.clock() - lastBeat > 60 then
		lastBeat = os.clock()
		warn("[fishsecret] stuck 60s at: " .. tostring(note))
	end
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("FishForSecretAnimals", {})

local VirtualUser = game:GetService("VirtualUser")
table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

-- close ----------------------------------------------------------------------
local function stopAll()
	want.fish, want.train, want.sell, want.pen = false, false, false, false
	body.set(false)
	penner.set(false)
	buyer.set(false)
	claimer.set(false)
	task.spawn(function()
		stopTraining()
		leaveLedge()
	end)
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().fishSecretStop = nil
end)

getgenv().fishSecretStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().fishSecretStop = nil
end
