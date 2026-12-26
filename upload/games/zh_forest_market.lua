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

--[[ Forest Market -- farm, stock the stall by day and night, forage, cook (108679402300081)

     FARM    : plants the seeds you tick on your field, all on ONE spot (the server lets plants stack, so
               one stand waters and harvests every one of them), waters them with the can and harvests each
               the moment it is Ready. Growth runs on the plant's own timer once watered (Kentang 15s);
               more water does not speed it up, so there is no instant harvest. 10 plants per field at
               plot level 1 (probed: the 11th is refused).
     SEEDS   : buys packs of the ticked seeds from anywhere on the map (ShopBuy is position-free,
               probed at 275 studs) whenever you hold fewer than "Keep seeds".
     RACK    : day buyers (villagers) take crops; night buyers (ghosts) take forage and cooked food and
               nothing else. Each phase the rack takes back what nobody will buy and fills every slot with
               the best-paying thing you hold that this phase sells. Works from anywhere (probed at 149).
     DUPA    : buys one Dupa Pemikat each night (50 coins, more ghosts at your stall until morning;
               buying it is using it).
     FORAGE  : once a minute, hops to the nearest ready spawn of the items you tick, takes the ready
               spawns around it for up to 25s, then hops home (30s respawn per spawn).
     PROCESS : Meja Pengolahan, for the recipes you tick (Crow -> Crow Meat). Output lands in the bag.
     KITCHEN : keeps the stove's 3-slot queue full with the menus you tick, best-paying first.
     UPGRADE : Upgrade Toko when you can pay (answers the game's confirm itself), Upgrade Plot likewise.
     QUESTS  : claims finished daily quests.

     MOVEMENT: hops (300 per jump, 0.5s apart), and only when out of reach of the target. Forage is the
     throttled part: one trip a minute. Single hops up to 320 studs held in the ladder (2026-10-07),
     but foraging nonstop got the account kicked three times (267 "Unusual activity or a data error")
     after 6-10 minutes each: the server counts something over time, not per hop. Do not raise the
     trip rate to test the limit; each test is a kick.

     Probed and dead (do not re-probe):
       Tanam from 51 studs              nothing planted; works from ~27 with the seed held
       Panen from 26 studs              refused; the client gate is 18
       more Siram after the bed is Wet  growth rate unchanged (Prog +1/growTime per second)
       fireproximityprompt on a forage  nothing; InputHoldBegin/End takes it
       OlahMulai / CookStove from range "Dekati ... dulu"; fine from 3 studs of pPemotongan / pKompor
     Not wired (Robux): instant cook (product 3610302404), coin/shard boosts, server boost.
     Not wired (not owned yet): chicken coop, cow barn, pigs -- probe them once bought.

     RightControl opens / closes the panel. Stop: getgenv().forestMarketStop() ]]

-- config ---------------------------------------------------------------------
local HOP_MAX = 300 -- longest single jump; the ladder held 320, so chains are made of these
local HOP_SETTLE = 0.25 -- after a hop, before acting where you landed
local HOP_GAP = 0.5 -- at least this long between any two hops, chained legs included
-- One forage trip a minute: three 267 kicks ("Unusual activity") came after 6-10 minutes of nonstop
-- foraging, while each single hop up to 320 had held in the ladder.
local FORAGE_CYCLE = 60 -- one trip (hop out, walk the cluster, hop home) per this many seconds
local CLUSTER_WALK = 80 -- on a trip, walk on to the next ready spawn only if it is this close
local CYCLE_TIME = 25 -- ...and stop walking the cluster after this long
local PLANT_GAP = 1.1 -- the server takes a plant about once a second; faster fires alternate refused
local PLANT_CONFIRM = 1.5 -- the bed must appear inside this
local SPRAY_TICKS = 6 -- Siram fires (0.2s apart) per watering; one landed tick fills the bed
local HARVEST_CONFIRM = 1.5
local FARM_IDLE = 1 -- between farm passes when nothing is ready
local RACK_EVERY = 3 -- rack sweep; no movement, so it runs alongside everything
local RACK_GAP = 0.6 -- between RakAksi calls; 0.25 was answered "cepat" (too fast)
local SEED_EVERY = 5
local SEED_KEEP_DEFAULT = 15 -- seeds held per ticked kind before Auto Buy stops
local COIN_RESERVE = 50 -- nothing that spends (seeds, dupa, upgrades) takes coins below this
local FORAGE_KEEP_DEFAULT = 40 -- stop taking a forage item once you hold this many
local FORAGE_BENCH = 35 -- a spawn that gave nothing is skipped for this long (respawn is 30)
local STATION_EVERY = 3
local UPGRADE_EVERY = 10
local QUEST_EVERY = 30
local INVOKE_TIMEOUT = 8 -- InvokeServer has no timeout of its own; give up on a reply after this
local STUCK_AFTER = 60 -- watchdog: a breadcrumb that has not moved for this long is printed

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().forestMarketStop then
	getgenv().forestMarketStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[forest]", ...)
end
local seen = {}
local function first(key, ...)
	if not seen[key] then
		seen[key] = true
		log("first:", key, ...)
	end
end

-- The breadcrumb doubles as the strip's "Now": a Heartbeat drains it, because a loop thread
-- writing to the window throws "lacking capability Plugin" after its first task.wait.
local pending = {}
local mark, markAt = "start", os.clock()
local function step(s)
	mark, markAt = s, os.clock()
	pending.now = s
end

-- game -----------------------------------------------------------------------
local ok, GameConfig, ShopConfig, PlantCatalog = pcall(function()
	return require(ReplicatedStorage.GameConfig), require(ReplicatedStorage.ShopConfig), require(ReplicatedStorage.PlantCatalog)
end)
if not ok then
	warn("[forest] the game's config modules did not load:", GameConfig)
	return
end
local Items = GameConfig.Items
local Stove = GameConfig.Cooking.Stove

-- Remotes are renamed to GUIDs at server start; each keeps its logical name in the LID attribute.
local remoteCache = {}
local function R(lid)
	local r = remoteCache[lid]
	if r and r.Parent then
		return r
	end
	for _, d in ipairs(ReplicatedStorage:GetDescendants()) do
		if (d:IsA("RemoteEvent") or d:IsA("RemoteFunction")) and d:GetAttribute("LID") == lid then
			remoteCache[lid] = d
			return d
		end
	end
	return nil
end

-- InvokeServer never times out by itself; a parked farm thread looks exactly like a dead one.
local function invoke(lid, ...)
	local r = R(lid)
	if not r then
		return nil
	end
	local args, box = table.pack(...), nil
	task.spawn(function()
		local okc, res = pcall(function()
			return r:InvokeServer(table.unpack(args, 1, args.n))
		end)
		box = { okc and res or nil }
	end)
	local dl = os.clock() + INVOKE_TIMEOUT
	while not box and os.clock() < dl do
		task.wait()
	end
	return box and box[1]
end

local function coins()
	local ls = player:FindFirstChild("leaderstats")
	local k = ls and ls:FindFirstChild("Koin")
	return k and k.Value or 0
end
local function level()
	local ls = player:FindFirstChild("leaderstats")
	local v = ls and ls:FindFirstChild("Lv")
	return v and v.Value or 1
end
local function phase()
	return workspace:GetAttribute("Phase") or "Siang"
end

local SUFFIX = { "", "K", "M", "B" }
local function fmt(n)
	local i = 1
	while n >= 1000 and i < #SUFFIX do
		n /= 1000
		i += 1
	end
	return ("%.3g"):format(n) .. SUFFIX[i]
end
assert(fmt(758) == "758" and fmt(2500) == "2.5K", "fmt")

local function ticked(values)
	local set = {}
	for k, v in pairs(values) do
		if type(v) == "string" then
			set[v] = true
		elseif v then
			set[k] = true
		end
	end
	return set
end
assert(ticked({ "a" }).a and ticked({ b = true }).b and not ticked({ c = false }).c, "ticked")

-- bag ------------------------------------------------------------------------
local function tools()
	local out = {}
	for _, holder in ipairs({ player:FindFirstChildOfClass("Backpack"), player.Character }) do
		for _, t in ipairs(holder and holder:GetChildren() or {}) do
			if t:IsA("Tool") then
				out[#out + 1] = t
			end
		end
	end
	return out
end
local function held(itemId)
	local n = 0
	for _, t in ipairs(tools()) do
		if t:GetAttribute("ItemId") == itemId then
			n += t:GetAttribute("Count") or 1
		end
	end
	return n
end
local function seedTool(plantKey)
	for _, t in ipairs(tools()) do
		if t:GetAttribute("IsSeed") and t:GetAttribute("PlantType") == plantKey and (t:GetAttribute("Count") or 1) > 0 then
			return t
		end
	end
	return nil
end
local function seedsHeld(plantKey)
	local t = seedTool(plantKey)
	return t and (t:GetAttribute("Count") or 1) or 0
end

-- world ----------------------------------------------------------------------
local function myKiosk()
	local f = workspace:FindFirstChild(GameConfig.Plot.KiosFolderName or "KiosAktif")
	for _, k in ipairs(f and f:GetChildren() or {}) do
		if k:GetAttribute("OwnerUserId") == player.UserId then
			return k
		end
	end
	return nil
end

-- Your fields: Plot.<n>.Lahan<k> parts carrying Owner = your UserId, each with a Tanaman folder of beds.
local function myFields()
	local out = {}
	local root = workspace:FindFirstChild("Plot")
	for _, plot in ipairs(root and root:GetChildren() or {}) do
		for _, c in ipairs(plot:GetChildren()) do
			if c:IsA("BasePart") and c.Name:match("^Lahan%d+$") and c:GetAttribute("Owner") == player.UserId and c:FindFirstChild("Tanaman") then
				out[#out + 1] = c
			end
		end
	end
	return out
end
local function beds(field)
	local out = {}
	for _, b in ipairs(field.Tanaman:GetChildren()) do
		if b:IsA("BasePart") and b:GetAttribute("OwnerId") == player.UserId then
			out[#out + 1] = b
		end
	end
	return out
end

local function root()
	local c = player.Character
	return c and c:FindFirstChild("HumanoidRootPart"), c and c:FindFirstChildOfClass("Humanoid")
end

-- Returns true (there), false (the server put us back), nil (no character). Chains jumps over HOP_MAX.
-- Cleared by stopAll. A stopped copy must never move you again: a re-paste once left the old copy's
-- forage hop in flight while the new copy hopped to the field, and the server kicked (267) seconds later.
local running = true
local lastHop = 0

local function tp(pos)
	local hrp = root()
	if not hrp or not running then
		return nil
	end
	-- ponytail: fixed floor between hops; raise HOP_GAP if the server's 267 speed kick comes back
	local wait = lastHop + HOP_GAP - os.clock()
	if wait > 0 then
		task.wait(wait)
	end
	lastHop = os.clock()
	local guard = 0
	while (hrp.Position - pos).Magnitude > HOP_MAX and guard < 10 do
		guard += 1
		local dir = (pos - hrp.Position).Unit
		hrp.CFrame = CFrame.new(hrp.Position + dir * HOP_MAX)
		task.wait(HOP_GAP)
		hrp = root()
		if not hrp or not running then
			return nil
		end
	end
	hrp.CFrame = CFrame.new(pos)
	hrp.AssemblyLinearVelocity = Vector3.zero
	task.wait(HOP_SETTLE)
	hrp = root()
	if not hrp then
		return nil
	end
	return (hrp.Position - pos).Magnitude < 8
end

-- Hop to a spot only when you are not already within reach of it: the farm, stall and stove passes run
-- every few seconds, and re-hopping onto the spot you stand on would be a teleport for nothing.
-- Returns tp's answer (true there / false put back / nil no character or stopped).
local function go(pos, within)
	local hrp = root()
	if not hrp or not running then
		return nil
	end
	if (Vector3.new(hrp.Position.X, 0, hrp.Position.Z) - Vector3.new(pos.X, 0, pos.Z)).Magnitude <= (within or 3) then
		return true
	end
	return tp(pos + Vector3.new(0, 3, 0))
end

local busy = false
-- Everything that moves the character goes through here; returns whether it RAN.
local function claim(fn)
	if busy then
		return false
	end
	busy = true
	local okc, err = pcall(fn)
	busy = false
	local _, hum = root()
	if hum then
		pcall(hum.UnequipTools, hum)
	end
	if not okc then
		warn("[forest]", err)
	end
	return true
end
-- Forage grabs the claim again the frame it lets go, so everything else waits its turn here instead of
-- giving up; forage leaves a gap between picks for these to land in.
local function claimWait(fn)
	local dl = os.clock() + 30
	while busy and os.clock() < dl do
		task.wait()
	end
	return claim(fn)
end

local function hold(prompt)
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = math.max(prompt.MaxActivationDistance, 15)
	prompt:InputHoldBegin()
	task.wait(prompt.HoldDuration + 0.15)
	prompt:InputHoldEnd()
end

-- state read by the loops -----------------------------------------------------
local stats = { planted = 0, harvested = 0, bought = 0, foraged = 0, cooked = 0, processed = 0, racked = 0, quests = 0, upgrades = 0 }
local seedOn, forageOn, recipeOn, menuOn = {}, {}, {}, {}
local seedKeep, forageKeep = SEED_KEEP_DEFAULT, FORAGE_KEEP_DEFAULT
local cookOn, processOn = false, false -- the rack keeps their ingredients back while these run
local fieldNote = "-"

-- seeds, ranked by coins per second of growth (harvest value / grow time)
local SEEDS = {}
for key, p in pairs(PlantCatalog.Plants) do
	local shop = ShopConfig.Items["Bibit" .. key]
	local it = Items[key]
	if shop and it then
		SEEDS[#SEEDS + 1] = {
			key = key,
			shopId = "Bibit" .. key,
			price = shop.Price or 0,
			lvl = shop.LevelRequirement or p.minLevel or 1,
			rate = (it.harga or 0) * (p.harvestAmount or 1) / math.max(1, p.growTime or 1),
			grow = p.growTime or 0,
			bigOnly = p.potType ~= "PotKecil",
		}
	end
end
table.sort(SEEDS, function(a, b)
	return a.rate > b.rate
end)

-- farm -----------------------------------------------------------------------
local benchSeed = {} -- plantKey -> true once the field refuses it at zero beds (needs a bigger plot)
local fieldCap = {} -- field -> beds it took before refusing

-- A bed off the stack (planted by hand, or before a respawn) is out of the can's and Panen's reach from
-- the spot, so step over to it first.
local function reach(b, within)
	local hrp = root()
	if hrp and (hrp.Position - b.Position).Magnitude > within then
		go(b.Position, math.min(within, 3))
	end
end

-- Siram and Tanam are tool remotes: the server expects them only while that tool is in hand. Two 267
-- kicks each followed a stretch of them fired with the tool gone (you equipping a Keris mid-spray; a
-- stopped copy unequipping during a re-paste): "beds stay dry" was logged 10s before the second.
-- So: never fire unless the tool is in the character's hand, and stop the pass the moment it is not.
local function inHand(tool)
	return tool ~= nil and player.Character ~= nil and tool.Parent == player.Character
end
local function wield(tool)
	local _, hum = root()
	if not hum or not tool then
		return false
	end
	if not inHand(tool) then
		pcall(hum.EquipTool, hum, tool)
		local dl = os.clock() + 0.6
		while not inHand(tool) and os.clock() < dl do
			task.wait()
		end
	end
	if not inHand(tool) then
		local other = player.Character and player.Character:FindFirstChildWhichIsA("Tool")
		step("farm waits: you are holding " .. (other and other.Name or "something else"))
		first("farm waits for your hands", other and other.Name)
		return false
	end
	return true
end

local function water(field)
	local dry
	for _, b in ipairs(beds(field)) do
		if b:GetAttribute("Wet") ~= true then
			dry = b
		end
	end
	if not dry then
		return
	end
	local can
	for _, t in ipairs(tools()) do
		if t.Name == "PenyiramTanaman" then
			can = t
		end
	end
	local _, hum = root()
	if not can or not hum then
		first("no watering can", "PenyiramTanaman not in the bag")
		return
	end
	step("farm / water")
	local siram = R("Siram")
	-- one spray covers a few studs (6 wet, 28 not): one stand per cluster of dry beds
	for _ = 1, 3 do
		reach(dry, 4)
		for _ = 1, SPRAY_TICKS do
			if not wield(can) then
				return
			end
			siram:FireServer()
			task.wait(0.2)
		end
		dry = nil
		for _, b in ipairs(beds(field)) do
			if b:GetAttribute("Wet") ~= true then
				dry = b
			end
		end
		if not dry then
			return
		end
	end
	first("beds stay dry", field:GetFullName())
end

local function harvest(field)
	local panen = R("Panen")
	for _, b in ipairs(beds(field)) do
		if b:GetAttribute("Ready") and not b:GetAttribute("Harvested") then
			step("farm / harvest " .. tostring(b:GetAttribute("PlantKey")))
			reach(b, 12) -- Panen's gate is 18
			panen:FireServer(b)
			local dl = os.clock() + HARVEST_CONFIRM
			while b.Parent and os.clock() < dl do
				task.wait(0.05)
			end
			if not b.Parent then
				stats.harvested += 1
			else
				first("harvest refused", b:GetAttribute("PlantKey"))
			end
		end
	end
end

local function plant(field, spot)
	local tanam = R("Tanam")
	for _, s in ipairs(SEEDS) do
		if seedOn[s.key] and not benchSeed[s.key] and s.lvl <= level() then
			while seedsHeld(s.key) > 0 do
				local n0 = #beds(field)
				if fieldCap[field] and n0 >= fieldCap[field] then
					return
				end
				local tool = seedTool(s.key)
				if not wield(tool) then
					return
				end
				step("farm / plant " .. s.key)
				tanam:FireServer(spot)
				local dl = os.clock() + PLANT_CONFIRM
				while #beds(field) == n0 and os.clock() < dl do
					task.wait(0.05)
				end
				if #beds(field) > n0 then
					stats.planted += 1
					task.wait(PLANT_GAP - 0.3)
				else
					-- one refusal can be the server's own pacing; a second in a row is the field full
					task.wait(PLANT_GAP)
					if not wield(tool) then
						return
					end
					tanam:FireServer(spot)
					task.wait(PLANT_CONFIRM)
					if #beds(field) > n0 then
						stats.planted += 1
					else
						if n0 == 0 then
							benchSeed[s.key] = true
							log(("%s refused on an empty field: benched (a bigger plot / Lahan Besar?)"):format(s.key))
						else
							fieldCap[field] = n0
							first("field cap", field:GetFullName(), n0)
						end
						return
					end
				end
			end
		end
	end
end

local function farmPass()
	for _, field in ipairs(myFields()) do
		local spot = field.Position + Vector3.new(0, field.Size.Y / 2, 0)
		local list = beds(field)
		local ready, dry = 0, 0
		for _, b in ipairs(list) do
			if b:GetAttribute("Ready") then
				ready += 1
			end
			if b:GetAttribute("Wet") ~= true then
				dry += 1
			end
		end
		local canPlant = false
		if not fieldCap[field] or #list < fieldCap[field] then
			for _, s in ipairs(SEEDS) do
				if seedOn[s.key] and not benchSeed[s.key] and s.lvl <= level() and seedsHeld(s.key) > 0 then
					canPlant = true
				end
			end
		end
		fieldNote = ("%d planted, %d ready"):format(#list, ready)
		if ready > 0 or dry > 0 or canPlant then
			claimWait(function()
				step("farm / hop")
				if not go(spot, 4) then
					return
				end
				harvest(field)
				go(spot, 4)
				plant(field, spot)
				water(field)
			end)
		end
	end
end

local genFarm = 0
local function setFarm(on)
	genFarm += 1
	local mine = genFarm
	if not on then
		return
	end
	task.spawn(function()
		while genFarm == mine do
			local okp, err = pcall(farmPass)
			if not okp then
				warn("[forest] farm:", err)
			end
			task.wait(FARM_IDLE)
		end
	end)
end

-- seeds ------------------------------------------------------------------------
local genSeeds = 0
local function setSeeds(on)
	genSeeds += 1
	local mine = genSeeds
	if not on then
		return
	end
	task.spawn(function()
		while genSeeds == mine do
			step("seeds / pass")
			local stock = {}
			local poll = invoke("ShopPoll")
			if type(poll) == "table" and type(poll.stock) == "table" then
				stock = poll.stock
			end
			for _, s in ipairs(SEEDS) do
				if genSeeds ~= mine then
					break
				end
				local have = seedsHeld(s.key)
				if seedOn[s.key] and not benchSeed[s.key] and s.lvl <= level() and have < seedKeep then
					local packs = math.ceil((seedKeep - have) / 5)
					packs = math.min(packs, math.floor((coins() - COIN_RESERVE) / math.max(1, s.price)))
					if stock[s.shopId] then
						packs = math.min(packs, stock[s.shopId])
					end
					if packs > 0 then
						step("seeds / buy " .. s.shopId)
						local res = invoke("ShopBuy", s.shopId, packs)
						first("ShopBuy qty " .. packs, type(res) == "table" and res.ok, type(res) == "table" and res.reason)
						if type(res) == "table" and res.ok then
							stats.bought += packs
							log(("bought %d x %s (held %d)"):format(packs, s.shopId, have))
						elseif packs > 1 then
							res = invoke("ShopBuy", s.shopId, 1) -- a bulk the server would not take: one pack
							if type(res) == "table" and res.ok then
								stats.bought += 1
							end
						end
						task.wait(0.8) -- ShopConfig BuyCooldown 0.75
					end
				end
			end
			task.wait(SEED_EVERY)
		end
	end)
end

-- dupa -------------------------------------------------------------------------
local genDupa = 0
local dupaNight = nil
local function setDupa(on)
	genDupa += 1
	local mine = genDupa
	if not on then
		return
	end
	task.spawn(function()
		while genDupa == mine do
			local night = workspace:GetAttribute("PhaseEndsAt")
			if phase() == "Malam" and dupaNight ~= night and coins() >= (ShopConfig.Items.Pengelaris.Price or 50) + COIN_RESERVE then
				step("dupa / buy")
				local res = invoke("ShopBuy", "Pengelaris", 1)
				if type(res) == "table" and res.ok then
					dupaNight = night
					log("Dupa Pemikat burning until morning")
				else
					first("dupa refused", type(res) == "table" and res.reason)
					dupaNight = night -- once per night, refused or not
				end
			end
			task.wait(10)
		end
	end)
end

-- rack -------------------------------------------------------------------------
-- Who buys what, from the game's own Ghost config: villagers (day) only take Warga.only; ghosts (night)
-- take everything sellable except the crops that are villager-only. DuaFase items sell in both.
local wargaOnly, duaFase = {}, {}
for _, id in ipairs(GameConfig.Ghost.Types.Warga.only or {}) do
	wargaOnly[id] = true
end
for _, id in ipairs(GameConfig.Ghost.DuaFase or {}) do
	duaFase[id] = true
end
local function sellsNow(id)
	local it = Items[id]
	if not it or not it.jual then
		return false
	end
	if phase() == "Malam" then
		return not wargaOnly[id] or duaFase[id] == true
	end
	return wargaOnly[id] == true
end
assert(Items.Kentang and wargaOnly.Kentang and not duaFase.Kentang, "Kentang is a villager crop")

-- How many of an item the rack may sell: what you hold minus what the kitchen can actually cook with
-- it (40 Dupa against 15 crabs keeps 5 back, not 40) and everything a ticked recipe processes.
local function spare(id)
	local have = held(id)
	if processOn then
		for _, r in ipairs(GameConfig.Pengolahan.Resep) do
			if recipeOn[r.id] and r.input == id then
				return 0
			end
		end
	end
	if cookOn then
		for _, m in ipairs(Stove.Menus) do
			local uses = 0
			for _, ing in ipairs(m.ingredients) do
				if ing.item == id then
					uses = ing.qty or 1
				end
			end
			if menuOn[m.id] and uses > 0 then
				local times = math.huge
				for _, ing in ipairs(m.ingredients) do
					times = math.min(times, math.floor(held(ing.item) / (ing.qty or 1)))
				end
				have -= times * uses
			end
		end
	end
	return math.max(0, have)
end

local function slotsOf(k)
	local out = {}
	for _, a in ipairs(k:GetChildren()) do
		if a:IsA("Attachment") and a.Name:match("^slot%d+$") then
			out[#out + 1] = a
		end
	end
	table.sort(out, function(a, b)
		return tonumber(a.Name:match("%d+")) < tonumber(b.Name:match("%d+"))
	end)
	return out
end
local function stockOf(slot)
	local f = slot:FindFirstChild("Stok")
	local v = f and f:FindFirstChildWhichIsA("IntValue")
	return v and v.Value or 0
end

local rackCap, capAt = { rak = nil, nampan = nil }, 0
local function rackPass()
	local k = myKiosk()
	if not k then
		first("no kiosk", "Workspace.KiosAktif has none with your OwnerUserId")
		return
	end
	-- the caps grow with level and stall upgrades; until "info" answers, no top-ups at all
	if os.clock() - capAt > 30 then
		local info = invoke("RakAksi", "info")
		if type(info) == "table" and info.ok then
			rackCap.rak, rackCap.nampan, capAt = info.capRak, info.capNampan, os.clock()
		end
	end
	local onRack = {}
	local slots = slotsOf(k)
	for _, s in ipairs(slots) do
		local id = s:GetAttribute("Item")
		if id and stockOf(s) > 0 then
			onRack[id] = (onRack[id] or 0) + 1
		end
	end
	for _, s in ipairs(slots) do
		local id = s:GetAttribute("Item")
		local n = stockOf(s)
		if id and n > 0 and not sellsNow(id) then
			step("rack / take back " .. id)
			local res = invoke("RakAksi", "ambil", s.Name)
			if type(res) == "table" and res.ok then
				log(("took %d %s back (%s buyers do not want it)"):format(res.n or 0, id, phase()))
				onRack[id] = (onRack[id] or 1) - 1
				id, n = nil, 0
			end
			task.wait(RACK_GAP)
		end
		-- a top-up of a full slot is answered with a "rack is full" toast: only below the cap
		local cap = id and Items[id] and (Items[id].jenis == "rak" and rackCap.rak or rackCap.nampan)
		if id and n > 0 and cap and n < cap and spare(id) > 0 then
			local res = invoke("RakAksi", "isi", s.Name)
			if type(res) == "table" and res.ok and (res.n or 0) > 0 then
				stats.racked += res.n
			end
			task.wait(RACK_GAP)
		elseif not id or n <= 0 then
			-- best-paying sellable thing in the bag, preferring one not already on another slot
			local best, bestScore
			for _, t in ipairs(tools()) do
				local tid = t:GetAttribute("ItemId")
				if tid and sellsNow(tid) and spare(tid) > 0 then
					local score = (Items[tid].harga or 0) - (onRack[tid] or 0) * 1000
					if not bestScore or score > bestScore then
						best, bestScore = tid, score
					end
				end
			end
			if best then
				step("rack / place " .. best)
				local res = invoke("RakAksi", "taruh", s.Name, best)
				if type(res) == "table" and res.ok then
					stats.racked += res.n or 0
					onRack[best] = (onRack[best] or 0) + 1
				else
					first("taruh refused " .. best, type(res) == "table" and res.reason)
				end
				task.wait(RACK_GAP)
			end
		end
	end
end

-- Slots only refill when they empty, so a full rack of 5-coin Melati would keep a 45-coin Sate Kepiting
-- in the bag all phase. One swap per pass: the best spare item not on the rack replaces the cheapest
-- slot when it pays at least double.
local function rackSwap()
	local k = myKiosk()
	if not k then
		return
	end
	local onRack, cheap, cheapPrice = {}, nil, math.huge
	for _, s in ipairs(slotsOf(k)) do
		local id = s:GetAttribute("Item")
		if id and stockOf(s) > 0 then
			onRack[id] = true
			local price = Items[id] and Items[id].harga or 0
			if price < cheapPrice then
				cheap, cheapPrice = s, price
			end
		end
	end
	local best, bestPrice = nil, 0
	for _, t in ipairs(tools()) do
		local tid = t:GetAttribute("ItemId")
		local price = tid and Items[tid] and Items[tid].harga or 0
		if tid and not onRack[tid] and price > bestPrice and sellsNow(tid) and spare(tid) > 0 then
			best, bestPrice = tid, price
		end
	end
	if cheap and best and bestPrice >= cheapPrice * 2 then
		local old = tostring(cheap:GetAttribute("Item"))
		step("rack / swap " .. old .. " -> " .. best)
		local res = invoke("RakAksi", "ambil", cheap.Name)
		task.wait(RACK_GAP)
		if type(res) == "table" and res.ok then
			res = invoke("RakAksi", "taruh", cheap.Name, best)
			if type(res) == "table" and res.ok then
				log(("swapped %s (%d) for %s (%d) on %s"):format(old, cheapPrice, best, bestPrice, cheap.Name))
			end
			task.wait(RACK_GAP)
		end
	end
end

local genRack = 0
local function setRack(on)
	genRack += 1
	local mine = genRack
	if not on then
		return
	end
	task.spawn(function()
		while genRack == mine do
			local okp, err = pcall(rackPass)
			if okp then
				okp, err = pcall(rackSwap)
			end
			if not okp then
				warn("[forest] rack:", err)
			end
			task.wait(RACK_EVERY)
		end
	end)
end

-- forage -----------------------------------------------------------------------
local FORAGE = {}
for id, it in pairs(Items) do
	if type(it) == "table" and it.forage then
		FORAGE[#FORAGE + 1] = id
	end
end
table.sort(FORAGE)
local forageBench = setmetatable({}, { __mode = "k" })

local function nearestSpawn()
	local hrp = root()
	local folder = workspace:FindFirstChild(GameConfig.Forage.SpawnFolder or "SpawnBahan")
	if not hrp or not folder then
		return nil
	end
	local best, bd
	for _, s in ipairs(folder:GetChildren()) do
		local id = s:GetAttribute("ItemId")
		local pr = s:FindFirstChildWhichIsA("ProximityPrompt", true)
		if id and forageOn[id] and held(id) < forageKeep and (Items[id].minLevel or 1) <= level() and pr and pr.Enabled and (forageBench[s] or 0) < os.clock() then
			local d = (s:GetPivot().Position - hrp.Position).Magnitude
			if not bd or d < bd then
				best, bd = s, d
			end
		end
	end
	return best
end

local genForage = 0
local function setForage(on)
	genForage += 1
	local mine = genForage
	if not on then
		return
	end
	-- take one spawn you are standing at; true when the item landed in the bag
	local function take(s)
		local id = s:GetAttribute("ItemId")
		local pr = s:FindFirstChildWhichIsA("ProximityPrompt", true)
		if not pr or not pr.Enabled then
			return false
		end
		local n0 = held(id)
		step("forage / take " .. id)
		hold(pr)
		local dl = os.clock() + 1.5
		while held(id) == n0 and os.clock() < dl do
			task.wait(0.05)
		end
		if held(id) > n0 then
			stats.foraged += 1
			return true
		end
		forageBench[s] = os.clock() + FORAGE_BENCH
		first("forage gave nothing", id, "daily cap " .. tostring(GameConfig.Forage.BatasHarian) .. "?")
		return false
	end
	local function spawnPos(s)
		local pr = s:FindFirstChildWhichIsA("ProximityPrompt", true)
		local part = pr and pr:FindFirstAncestorWhichIsA("BasePart")
		return part and part.Position
	end

	task.spawn(function()
		local nextTrip = 0
		while genForage == mine do
			local s = os.clock() >= nextTrip and nearestSpawn()
			if not s then
				task.wait(2)
			else
				nextTrip = os.clock() + FORAGE_CYCLE
				claimWait(function()
					local hrp = root()
					local fields = myFields()
					-- home is the field spot, so the farm needs no walk back from wherever the trip began
					local home = fields[1] and fields[1].Position + Vector3.new(0, fields[1].Size.Y / 2 + 3, 0) or (hrp and hrp.Position)
					local pos = spawnPos(s)
					if not home or not pos then
						return
					end
					step("forage / hop out to " .. tostring(s:GetAttribute("ItemId")))
					if not tp(pos + Vector3.new(0, 3, 0)) then
						forageBench[s] = os.clock() + FORAGE_BENCH
					else
						local got = take(s) and 1 or 0
						-- spawns come in clusters: short hops on to ready neighbours, inside this one trip
						local stopAt = os.clock() + CYCLE_TIME
						while running and os.clock() < stopAt do
							local n = nearestSpawn()
							local np = n and spawnPos(n)
							hrp = root()
							if not np or not hrp or (np - hrp.Position).Magnitude > CLUSTER_WALK then
								break
							end
							if go(np, 3) and take(n) then
								got += 1
							elseif n then
								forageBench[n] = os.clock() + FORAGE_BENCH
							end
						end
						log(("forage trip: %d items, next trip in %ds"):format(got, math.max(0, math.floor(nextTrip - os.clock()))))
					end
					step("forage / hop home")
					tp(home)
				end)
			end
		end
	end)
end

-- stations -----------------------------------------------------------------------
local menuBench = {}
local function canCook(m)
	for _, ing in ipairs(m.ingredients) do
		if held(ing.item) < (ing.qty or 1) then
			return false
		end
	end
	return true
end

local function stationPass()
	local k = myKiosk()
	if not k then
		return
	end
	if processOn then
		local poll = invoke("OlahPoll")
		if type(poll) == "table" and poll.ok and not poll.proses then
			for _, r in ipairs(GameConfig.Pengolahan.Resep) do
				local have = held(r.input)
				if recipeOn[r.id] and have > 0 and k:FindFirstChild("pPemotongan") then
					claimWait(function()
						step("process / hop")
						go(k.pPemotongan.WorldPosition, 4)
						local qty = math.min(have, poll.maksBatch or 100)
						local res = invoke("OlahMulai", r.id, qty)
						if type(res) == "table" and res.ok then
							stats.processed += qty
							log(("processing %d %s -> %s (%ds)"):format(qty, r.input, r.output, res.totalDetik or 0))
						else
							first("OlahMulai refused " .. r.id, type(res) == "table" and res.reason)
						end
					end)
					break
				end
			end
		end
	end
	if cookOn and k:FindFirstChild("pKompor") then
		local poll = invoke("CookQueuePoll")
		if type(poll) == "table" and poll.ok then
			local queued = #(poll.slots or {})
			local menus = {}
			for _, m in ipairs(Stove.Menus) do
				if menuOn[m.id] and (menuBench[m.id] or 0) < os.clock() then
					menus[#menus + 1] = m
				end
			end
			table.sort(menus, function(a, b)
				return (Items[a.output] and Items[a.output].harga or 0) > (Items[b.output] and Items[b.output].harga or 0)
			end)
			local room = (poll.maxQueue or Stove.MaxQueue or 3) - queued
			local any = false
			for _, m in ipairs(menus) do
				if canCook(m) then
					any = true
				end
			end
			if room > 0 and any then
				claimWait(function()
					step("kitchen / hop")
					go(k.pKompor.WorldPosition, 4)
					for _, m in ipairs(menus) do
						while room > 0 and canCook(m) do
							step("kitchen / cook " .. m.id)
							local res = invoke("CookStove", m.id)
							if type(res) == "table" and res.ok then
								room -= 1
								stats.cooked += 1
								-- the ingredients leave the bag a beat after the reply
								local dl = os.clock() + 1
								while canCook(m) and os.clock() < dl do
									task.wait(0.05)
								end
							else
								-- "Antrian penuh" (queue full) and "Sabar dulu" (pacing) are not the menu's fault
								menuBench[m.id] = os.clock() + 10
								first("CookStove refused " .. m.id, type(res) == "table" and res.reason)
								room = 0
								break
							end
							task.wait(0.35)
						end
					end
				end)
			end
		end
	end
end

local genStation = 0
local function setStations()
	genStation += 1
	local mine = genStation
	if not (cookOn or processOn) then
		return
	end
	task.spawn(function()
		while genStation == mine do
			local okp, err = pcall(stationPass)
			if not okp then
				warn("[forest] stations:", err)
			end
			task.wait(STATION_EVERY)
		end
	end)
end

-- upgrades -----------------------------------------------------------------------
local upShop, upPlot = false, false
local mutedConfirm = nil
local confirmCon = nil

-- The server asks "upgrade for X?" through MarketUpgradeConfirm and waits for {confirm = bool}. The game's
-- own dialog is muted while we answer, and handed back on stop.
local function armShopConfirm()
	local r = R("MarketUpgradeConfirm")
	if not r or confirmCon then
		return confirmCon ~= nil
	end
	if not getconnections then
		first("no getconnections", "Upgrade Toko needs it to answer the confirm")
		return false
	end
	mutedConfirm = {}
	for _, c in ipairs(getconnections(r.OnClientEvent)) do
		if pcall(function()
			c:Disable()
		end) then
			mutedConfirm[#mutedConfirm + 1] = c
		end
	end
	confirmCon = r.OnClientEvent:Connect(function(payload)
		local yes = type(payload) == "table" and type(payload.cost) == "number" and payload.cost + COIN_RESERVE <= coins()
		if type(payload) == "table" then
			for _, part in ipairs(payload.costParts or {}) do
				if part.nama ~= "Koin" then
					yes = false -- shards / Coin Pasar Setan: leave that one to you
				end
			end
		end
		log("Upgrade Toko offered:", type(payload) == "table" and payload.costText, "->", yes and "yes" or "no")
		r:FireServer({ confirm = yes })
	end)
	return true
end
local function disarmShopConfirm()
	if confirmCon then
		confirmCon:Disconnect()
		confirmCon = nil
	end
	for _, c in ipairs(mutedConfirm or {}) do
		pcall(function()
			c:Enable()
		end)
	end
	mutedConfirm = nil
end

local function upgradePass()
	local k = myKiosk()
	if upShop and k and armShopConfirm() then
		local lv = k:GetAttribute("MarketLevel") or 1
		local cost = GameConfig.MarketUpgrade.Cost[lv]
		local up = k:FindFirstChild("pShopUpgrade")
		local pr = up and up:FindFirstChildWhichIsA("ProximityPrompt")
		if type(cost) == "number" and cost + COIN_RESERVE <= coins() and pr and pr.Enabled then
			claimWait(function()
				step("upgrade / shop")
				go(up.WorldPosition, 4)
				hold(pr)
				local dl = os.clock() + 4
				while (k:GetAttribute("MarketLevel") or 1) == lv and os.clock() < dl do
					task.wait(0.1)
				end
				if (k:GetAttribute("MarketLevel") or 1) > lv then
					stats.upgrades += 1
					log("shop upgraded to level", k:GetAttribute("MarketLevel"))
				end
			end)
		end
	end
	if upPlot then
		for _, field in ipairs(myFields()) do
			local pr = field:FindFirstChild("Label") and field.Label:FindFirstChildWhichIsA("ProximityPrompt")
			local price = pr and tonumber((pr.ActionText or ""):match("(%d+)"))
			if pr and pr.Enabled and price and price + COIN_RESERVE <= coins() then
				claimWait(function()
					local lv = field:GetAttribute("Level")
					step("upgrade / plot")
					go(field.Label.Position, 6)
					hold(pr)
					task.wait(2)
					if field:GetAttribute("Level") ~= lv then
						stats.upgrades += 1
						fieldCap[field] = nil -- a bigger field takes more beds: find the cap again
						log("plot upgraded to level", field:GetAttribute("Level"))
					else
						first("plot upgrade did not take", pr.ActionText)
					end
				end)
			end
		end
	end
end

local genUpgrade = 0
local function setUpgrades()
	genUpgrade += 1
	local mine = genUpgrade
	if not upShop then
		disarmShopConfirm()
	end
	if not (upShop or upPlot) then
		return
	end
	task.spawn(function()
		while genUpgrade == mine do
			local okp, err = pcall(upgradePass)
			if not okp then
				warn("[forest] upgrade:", err)
			end
			task.wait(UPGRADE_EVERY)
		end
	end)
end

-- quests -------------------------------------------------------------------------
local genQuest = 0
local function setQuests(on)
	genQuest += 1
	local mine = genQuest
	if not on then
		return
	end
	task.spawn(function()
		while genQuest == mine do
			local q = invoke("QuestFetch")
			for _, quest in ipairs(type(q) == "table" and q.quests or {}) do
				if not quest.claimed and (quest.progress or 0) >= (quest.target or 1) then
					local res = invoke("QuestClaim", quest.id)
					if type(res) == "table" and res.ok then
						stats.quests += 1
						log("quest claimed:", quest.text)
					else
						first("QuestClaim refused " .. tostring(quest.id), type(res) == "table" and res.reason)
					end
				end
			end
			task.wait(QUEST_EVERY)
		end
	end)
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Forest Market", statusBar = true })
if not Window then
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "sprout")
local Farm = Tab:AddLeftGroupbox("Farm", "sprout")
local Stall = Tab:AddLeftGroupbox("Stall", "store")
local Forage = Tab:AddRightGroupbox("Forage", "leaf")
local Kitchen = Tab:AddRightGroupbox("Kitchen", "cooking-pot")
local More = Tab:AddRightGroupbox("Upgrades & quests", "trending-up")

local seedValues, seedByLabel, seedDefault = {}, {}, {}
for _, s in ipairs(SEEDS) do
	local label = ("%s (%d, Lv%d)"):format(s.key, s.price, s.lvl)
	seedValues[#seedValues + 1] = label
	seedByLabel[label] = s.key
	if s.key == "Kentang" then
		seedDefault[#seedDefault + 1] = label
		seedOn[s.key] = true -- Default does not fire the callback
	end
end

Farm:AddToggle("Farm", {
	Text = "自动种植 + 浇水 + 收获",
	Tooltip = "把持有的已勾选种子全部种在田地同一处，浇水并在每个成熟时立刻收获",
	Default = false,
	Callback = setFarm,
})
Farm:AddDropdown("Seeds", {
	Text = "种子",
	Tooltip = "种什么和买什么。括号内为每 5 包价格和等级；按每金币每秒最佳从高到低列出",
	Values = seedValues,
	Default = seedDefault,
	Multi = true,
	Callback = function(picked)
		table.clear(seedOn)
		for label in pairs(ticked(picked)) do
			if seedByLabel[label] then
				seedOn[seedByLabel[label]] = true
			end
		end
	end,
})
Farm:AddToggle("BuySeeds", {
	Text = "自动购买种子",
	Tooltip = "持有种子少于下方数量时，随时购买已勾选种子包",
	Default = false,
	Callback = setSeeds,
})
Farm:AddInput("SeedKeep", {
	Text = "保留种子",
	Default = tostring(SEED_KEEP_DEFAULT),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		seedKeep = tonumber(text) or SEED_KEEP_DEFAULT
	end,
})

Stall:AddToggle("Rack", {
	Text = "自动货架（白天/夜晚）",
	Tooltip = "用持有且本阶段买家想要的最佳报酬物填满每个货架槽位，补满槽位，并收回没人买的东西（夜间作物）。厨房/加工运行时保留其食材",
	Default = false,
	Callback = setRack,
})
Stall:AddToggle("Dupa", {
	Text = "自动 Dupa Pemikat（夜晚）",
	Tooltip = "每晚购买一个 Dupa Pemikat：50 金币，直到早晨摊位有更多鬼魂",
	Default = false,
	Callback = setDupa,
})

Forage:AddToggle("Forage", {
	Text = "自动觅食",
	Tooltip = "跳到已勾选物品最近的可用刷新点并拾取。刷新点 30 秒后回来",
	Default = false,
	Callback = setForage,
})
local forageDefault = {}
for _, id in ipairs(FORAGE) do
	forageDefault[#forageDefault + 1] = id
	forageOn[id] = true
end
Forage:AddDropdown("ForageItems", {
	Text = "物品",
	Tooltip = "Melati、Kemenyan 和 Dupa 在夜晚出售；Gagak 和 Jamur Kuburan 喂养厨房",
	Values = FORAGE,
	Default = forageDefault,
	Multi = true,
	Callback = function(picked)
		table.clear(forageOn)
		for id in pairs(ticked(picked)) do
			forageOn[id] = true
		end
	end,
})
Forage:AddInput("ForageKeep", {
	Text = "每个停在",
	Default = tostring(FORAGE_KEEP_DEFAULT),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		forageKeep = tonumber(text) or FORAGE_KEEP_DEFAULT
	end,
})

local recipeValues, recipeDefault = {}, {}
for _, r in ipairs(GameConfig.Pengolahan.Resep) do
	recipeValues[#recipeValues + 1] = r.id
	if not r.input:match("^Ayam") then -- live chickens lay eggs: chopping them is your call
		recipeDefault[#recipeDefault + 1] = r.id
		recipeOn[r.id] = true
	end
end
Kitchen:AddToggle("Process", {
	Text = "自动处理台",
	Tooltip = "对持有的所有可用材料运行已勾选配方，一次一批（乌鸦 -> 乌鸦肉）",
	Default = false,
	Callback = function(state)
		processOn = state
		setStations()
	end,
})
Kitchen:AddDropdown("Recipes", {
	Text = "配方",
	Tooltip = "鸡配方默认不勾选：活鸡会下蛋",
	Values = recipeValues,
	Default = recipeDefault,
	Multi = true,
	Callback = function(picked)
		table.clear(recipeOn)
		for id in pairs(ticked(picked)) do
			recipeOn[id] = true
		end
	end,
})
local menuValues, menuByLabel, menuDefault = {}, {}, {}
for _, m in ipairs(Stove.Menus) do
	local label = ("%s (%s)"):format(m.label, tostring(Items[m.output] and Items[m.output].harga or "?"))
	menuValues[#menuValues + 1] = label
	menuByLabel[label] = m.id
	menuDefault[#menuDefault + 1] = label
	menuOn[m.id] = true
end
Kitchen:AddToggle("Cook", {
	Text = "自动厨房",
	Tooltip = "用有食材的已勾选菜单填满炉灶队列，报酬最高优先。菜肴进背包",
	Default = false,
	Callback = function(state)
		cookOn = state
		setStations()
	end,
})
Kitchen:AddDropdown("Menus", {
	Text = "菜单",
	Tooltip = "括号内为售价",
	Values = menuValues,
	Default = menuDefault,
	Multi = true,
	Callback = function(picked)
		table.clear(menuOn)
		for label in pairs(ticked(picked)) do
			if menuByLabel[label] then
				menuOn[menuByLabel[label]] = true
			end
		end
	end,
})

More:AddToggle("UpShop", {
	Text = "自动升级商店",
	Tooltip = "能用金币支付时升级摊位（更多货架）。6 级花碎片和物品：留给你",
	Default = false,
	Callback = function(state)
		upShop = state
		setUpgrades()
	end,
})
More:AddToggle("UpPlot", {
	Text = "自动升级地块",
	Tooltip = "能付金币价格时按升级地块",
	Default = false,
	Callback = function(state)
		upPlot = state
		setUpgrades()
	end,
})
More:AddToggle("Quests", {
	Text = "自动领取任务",
	Tooltip = "领取已完成日常任务",
	Default = false,
	Callback = setQuests,
})

local conns = {}
local note = "idle"
local nextStrip = 0
local c0 = coins()
table.insert(conns, RunService.Heartbeat:Connect(function()
	if pending.now then
		note, pending.now = pending.now, nil
	end
	local now = os.clock()
	if now < nextStrip then
		return
	end
	nextStrip = now + 0.5
	pcall(Window.SetStatus, Window, {
		{ "Coins", fmt(coins()) .. (" (%+d)"):format(coins() - c0) },
		{ "Phase", phase() == "Malam" and "night" or "day" },
		{ "Field", fieldNote },
		{ "Harvested", stats.harvested },
		{ "Racked", stats.racked },
		{ "Foraged", stats.foraged },
		{ "Cooked", stats.cooked },
		{ "Now", note },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("ForestMarket", {})

task.spawn(function()
	local lastMark, said = mark, false
	while running do
		task.wait(5)
		if mark ~= lastMark then
			lastMark, said = mark, false
		elseif not said and os.clock() - markAt > STUCK_AFTER and busy then
			said = true
			warn(("[forest] stuck %ds at: %s"):format(os.clock() - markAt, mark))
		end
	end
end)

local VirtualUser = game:GetService("VirtualUser")
table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

-- close ----------------------------------------------------------------------
local function stopAll()
	running = false
	setFarm(false)
	setSeeds(false)
	setDupa(false)
	setRack(false)
	setForage(false)
	cookOn, processOn = false, false
	setStations()
	upShop, upPlot = false, false
	setUpgrades() -- hands the game's upgrade dialog back
	setQuests(false)
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().forestMarketStop = nil
end)

getgenv().forestMarketStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().forestMarketStop = nil
end

log("loaded; " .. #SEEDS .. " seeds, " .. #FORAGE .. " forage items, phase " .. phase())
