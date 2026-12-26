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

--[[ Ghost Catcher -- catch orbs by zone, place, hatch, train, upgrade training and pen (70577084454790)
     PlaceVersion 2891

     ZONES   : World 1..10 are stretches of one road along +Z (centres in ZONES); CurrentWorld follows your
               position and a zone's orbs only stream in once you are there. A 300s cycle (SpecialSpawnTimer):
               "Hunt", then a ~20s "Reset" that closes the wall at z=202 (BarrierClosed) and sends everyone home.
               OrbsLeft_<World> counts what a zone has left this cycle (World 1: -1, endless). The highest ticked
               zone with orbs left and Power for its Commons goes first.
     CATCH   : glides to the best orb (zone, then rarity, then distance), fires its CatchPrompt in range,
               then plays the catch by remote: CatchSequence.Progress(orb, true, t, "kb") holds, and every yank the
               server announces (Update.y = { s, b, e }) gets a release then a press inside [b, e] ("hit").
               The fill is server-simulated (CatchBalance.FILL_SECONDS: ~5s Common .. ~9.4s Divine, plus yanks):
               that is the floor. Probed: a Progress timestamp forged 4s early is ignored.
     PLACE   : on your plot only (refused silently from 100 studs, accepted on it): equip the orb Tool, the server
               answers EnterPlacementMode, then PlotSystem.ConfirmPlacement(pos) on a free spot of a grid.
     HATCH   : HatchSystem.RequestHatch(orb) once HatchState is READY, then HatchSystem.EquipBest() puts the ghost
               on the plot (probed: income 5 -> 7/s). Position-free: hatched from 121 studs away in a live run.
     HOME    : every errand at home (place, pad, signs) starts with the HUD's Base button,
               QuickTravel.TravelRequest("Base"): ~0.05s to ~25 studs from your plot, then a short glide.
               Ignored every time from World 2 (cause unknown); then the bus brings you home (~6s).
     PLOT    : orbs have their own cap, HatchConfig.GetPlotSlots(BuiltLevel) (6 at level 2, 8 at 4), apart from
               ghosts; EquipBest fills the ghost slots and leaves the weak ghosts in the bag (not sold).
     TRAIN   : stand on your station's "stand area" and the server trains you (+PowerPerSecond of the level;
               probed +28 in 6s at level 2). TrainingRemotes.TrainingState:FireServer() stops it. Training only
               fills the time nothing else needs the character: catching comes first.
     UPGRADES: the sign prompts, within 10 studs: TrainingUpgradePrompt and PlotUpgradePrompt. Probed while broke:
               the server answered "poor" / "NOT ENOUGH CASH", so the route reaches the purchase. The Robux prompt
               beside the training one (TrainingRobuxPrompt) is never fired. Pen goes first when both are affordable.

     Movement: KICK-WEIGHTED. Probed 2026-10-11: single hops of 40 studs held, 80 reverted (the server rewrote
     AC_AllowUntil); a chain at 60 studs/s reverted after ~90 studs; 10-stud steps every 0.3s (33 studs/s) held
     for 100 studs, 40 studs/s reverted after 50. GLIDE_STEP / GLIDE_GAP stay under that; walking (20/s) got
     stuck on fences. Inside the Ghost Bus (GhostBus.Toggle) the check lifts: 83 studs/s clean, ~91 flagged,
     167 reverted, so every long glide rides it (BUS_GAP). No zone-teleport remote exists: PortalTravel is
     leftover kit code, QuickTravel only knows Base / Gear / Sell.
     Live runs 2026-10-11: 40+ catches, 0 lost, 1 training and 1 pen upgrade bought, World 2 hunted at 550+ Power.

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().ghostCatcherStop() ]]

-- config ---------------------------------------------------------------------
local GLIDE_STEP = 10 -- studs per hop; 40 held, 80 reverted
local GLIDE_GAP = 0.33 -- seconds between hops (30 studs/s); raise if "glide reverted" shows up
local REVERT = 5 -- a hop that lands further than this from its aim is a revert
local BUS_MIN = 80 -- a glide longer than this rides the Ghost Bus
local BUS_GAP = 0.12 -- seconds between hops in the bus: 83 studs/s clean, ~91 flagged (AC_AllowUntil), 167 reverted
local HOME_FAR = 40 -- an errand at home further than this takes the Base button instead of a glide
local HOP_MAX = 35 -- an orb this close is one hop (40 held, 80 reverted), when we have stood still HOP_REST
local HOP_REST = 1
local LOOK_AGAIN = 45 -- a ticked zone we went to look at is not visited again for this long unless it streams orbs
local MIN_POWER_RATIO = 1 -- skip orbs whose CatchBalance required power is above Power x this (weak catches crawl)
local CATCH_REACH = 5 -- glide this close to an orb (its prompt reaches 12-15)
local START_WAIT = 1.5 -- after the prompt, how long to wait for the server's Start
local YANK_AT = 0.4 -- press this far into a yank window [b, e]; 0.45 probed as a hit
local CATCH_TIMEOUT = 30 -- a catch with no End by then is let go
local BENCH = 20 -- an orb we failed on is skipped this long
local PLACE_BATCH = 5 -- go home to place once the bag holds this many orbs (a full bag always goes)
local PLACE_STEP = 6 -- grid spacing of placement spots on the plot
local PLACE_MARGIN = 3 -- the client keeps placements this far inside the plot edge
local PLACE_CLEAR = 4.5 -- a spot this close to an orb or ghost of ours is taken
local PLACE_WAIT = 1.5 -- after ConfirmPlacement, how long the orb gets to leave the bag
local PLOT_FULL_WAIT = 20 -- after the plot refuses three spots in a row, no place trip for this long
local HATCH_EVERY = 1
local HATCH_RETRY = 6 -- an orb we asked to hatch is not asked again for this long
local EQUIP_GAP = 6 -- EquipBest at most this often
local UPGRADE_BACKOFF = 15 -- a purchase that did not take is not retried for this long
local TICK = 0.2 -- the director's beat
local WATCHDOG = 40 -- a loop whose step mark stops moving this long is reported

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().ghostCatcherStop then
	getgenv().ghostCatcherStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[ghost]", ...)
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
local ok, CatchBalance, TrainingConfig, HatchConfig = pcall(function()
	return require(ReplicatedStorage:WaitForChild("CatchBalance", 10)),
		require(ReplicatedStorage:WaitForChild("TrainingConfig", 10)),
		require(ReplicatedStorage:WaitForChild("HatchConfig", 10))
end)
if not ok then
	warn("[ghost] the game's modules did not load:", CatchBalance)
	return
end

local CS = ReplicatedStorage:WaitForChild("CatchSequence", 10)
local PlotSystem = ReplicatedStorage:WaitForChild("PlotSystem", 10)
local HatchSystem = ReplicatedStorage:WaitForChild("HatchSystem", 10)
local TrainingRemotes = ReplicatedStorage:WaitForChild("TrainingRemotes", 10)
local PlotUpgrade = ReplicatedStorage:WaitForChild("PlotUpgrade", 10)
if not (CS and PlotSystem and HatchSystem and TrainingRemotes and PlotUpgrade) then
	warn("[ghost] a remote folder is missing: the game changed")
	return
end

local BAG = CatchBalance.ORB_BAG or 20
local RANK = CatchBalance.RARITY_DIFFICULTY or {}

-- Zones are stretches of one road along +Z; CurrentWorld follows your position and a zone's orbs only stream
-- in once you are there. Centres probed 2026-10-11 from the orbs' Float_areaCenter attributes.
local ZONES = {
	World1 = Vector3.new(0, 0, -22),
	World2 = Vector3.new(1, 0, 295),
	World3 = Vector3.new(-1, 0, 472),
	World4 = Vector3.new(2, 0, 650),
	World5 = Vector3.new(3, 0, 834),
	World6 = Vector3.new(3, 0, 1007),
	World7 = Vector3.new(3, 0, 1357),
	World8 = Vector3.new(3, 0, 1184),
	World9 = Vector3.new(3, 0, 1530), -- ponytail: W9/W10 extrapolated (+175 a zone), the zone cache corrects them on sight
	World10 = Vector3.new(3, 0, 1705),
}
local ORDER = { "World1", "World2", "World3", "World4", "World5", "World6", "World7", "World8", "World9", "World10" }
local WORLD_N = {}
for i, w in ipairs(ORDER) do
	WORLD_N[w] = i
end
local okWI, WorldInfo = pcall(function()
	return require(ReplicatedStorage:WaitForChild("WorldInfo", 5))
end)
local function zoneLabel(w)
	local info = okWI and WorldInfo and WorldInfo.WORLDS and WorldInfo.WORLDS[w]
	return ("%d %s"):format(WORLD_N[w], info and info.Name or w)
end
assert(WORLD_N.World10 == 10, "world order")

local function now()
	return workspace:GetServerTimeNow()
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

local function stat(name)
	local ls = player:FindFirstChild("leaderstats")
	local v = ls and ls:FindFirstChild(name)
	return v and tonumber(v.Value) or 0
end

local stats = { caught = 0, missed = 0, placed = 0, hatched = 0, trainUps = 0, pens = 0, reverts = 0 }

-- breadcrumbs: every loop marks its step, a watchdog names the one that stopped moving
local marks = {}
local function step(loop, what)
	marks[loop] = { what, os.clock() }
end

local running = true
local want = { catch = false, place = false, hatch = false, train = false, trainUp = false, pen = false }

local function root()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if hum and hrp and hum.Health > 0 then
		return hrp, hum
	end
	return nil, nil
end

-- world ----------------------------------------------------------------------
local function myPlot()
	local plots = workspace:FindFirstChild("Plots")
	for _, p in ipairs(plots and plots:GetChildren() or {}) do
		if p:GetAttribute("OwnerUserId") == player.UserId then
			return p
		end
	end
	return nil
end

local function mine(folderName)
	local out = {}
	local f = workspace:FindFirstChild(folderName)
	for _, m in ipairs(f and f:GetChildren() or {}) do
		if m:GetAttribute("OwnerUserId") == player.UserId then
			out[#out + 1] = m
		end
	end
	return out
end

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

local function bagOrbs()
	local out = {}
	for _, t in ipairs(tools()) do
		if t:GetAttribute("IsOrb") then
			out[#out + 1] = t
		end
	end
	-- rarest first, so a short plot takes the best ones
	table.sort(out, function(a, b)
		return (RANK[a:GetAttribute("Rarity")] or 0) > (RANK[b:GetAttribute("Rarity")] or 0)
	end)
	return out
end

local function bagGhosts()
	local n = 0
	for _, t in ipairs(tools()) do
		if not t:GetAttribute("IsOrb") and t:GetAttribute("GhostRecordId") then
			n += 1
			first("ghost-tool", t.Name)
		end
	end
	return n
end

local groundParams = RaycastParams.new()
local function groundY(p, fallback)
	groundParams.FilterDescendantsInstances = { player.Character }
	-- from just above the character: a ray from high up lands you on tree crowns and sign boards
	local hit = workspace:Raycast(Vector3.new(p.X, p.Y + 6, p.Z), Vector3.new(0, -60, 0), groundParams)
	return hit and hit.Position.Y or fallback
end

-- The wall between World 1 and World 2 closes for the ~20s "Reset" phase of the 5-minute cycle
-- (SpecialSpawnTimer.BarrierClosed); the server then sends everyone home and pushes back anyone crossing it.
local function wallBetween(a, b)
	local timer = ReplicatedStorage:FindFirstChild("SpecialSpawnTimer")
	local wall = workspace:FindFirstChild("WorldBarrier")
	local col = wall and wall:FindFirstChild("Collider")
	if not (timer and timer:GetAttribute("BarrierClosed") and col) then
		return false
	end
	return (a.Z - col.Position.Z) * (b.Z - col.Position.Z) < 0
end

local lastHop = 0
-- Moves by GLIDE_STEP hops every GLIDE_GAP, standing on whatever ground is under each hop. `target` is a
-- Vector3 or a function returning one (an orb floats). Returns whether we got within `reach`.
-- The Ghost Bus (GhostBus.Toggle, the game's own vehicle, WalkSpeed 44 and up to x2.3 boosted) lifts the
-- server's speed check: our hops ran clean at 83 studs/s inside it against ~33 on foot. It refuses to start in
-- the spawn circle and no-drive zones; then we glide on foot.
local GhostBus = ReplicatedStorage:FindFirstChild("GhostBus")
local busRefusedUntil = 0
local function inBus()
	return player:GetAttribute("InGhostBus") == true
end
local function setBus(on)
	if not GhostBus or inBus() == on then
		return inBus() == on
	end
	if on and os.clock() < busRefusedUntil then
		return false
	end
	GhostBus.Toggle:FireServer()
	local t = os.clock()
	while inBus() ~= on and os.clock() - t < 1.5 do
		task.wait(0.05)
	end
	if on and not inBus() then
		busRefusedUntil = os.clock() + 2 -- no-drive zones are small: the glide asks again once it has moved on
		first("bus-refused", Vector3.new(math.floor(root() and root().Position.X or 0), 0, math.floor(root() and root().Position.Z or 0)))
	elseif on then
		first("bus")
		task.wait(0.3)
	end
	return inBus() == on
end

local glideSteps
local function glide(target, reach)
	local hrp = root()
	local aim = type(target) == "function" and target() or nil
	if type(target) ~= "function" then
		aim = target
	end
	local far = hrp and aim and (Vector3.new(aim.X - hrp.Position.X, 0, aim.Z - hrp.Position.Z)).Magnitude > BUS_MIN
	local t0, from = os.clock(), hrp and hrp.Position
	local okG, usedBus = glideSteps(target, reach, far)
	if inBus() then
		setBus(false) -- catching, placing and the pad all want you on foot
	end
	local now_ = root()
	if far and from and now_ then
		log(("glide %d studs in %.1fs (%s)%s"):format((now_.Position - from).Magnitude, os.clock() - t0, usedBus and "bus" or "on foot", okG and "" or " - did not arrive"))
	end
	return okG
end

-- Boards the bus whenever more than BUS_MIN is left and it is not refusing (an orb area is a no-drive
-- zone: start on foot, board once out of it).
function glideSteps(target, reach, wantBus)
	local busLift, usedBus = nil, false
	for _ = 1, 600 do
		if not running then
			return false, usedBus
		end
		local hrp, hum = root()
		if not hrp then
			return false, usedBus
		end
		local aim = target
		if type(target) == "function" then
			aim = target() -- nil once the orb is gone; `f() or f` would hand back the function
		end
		if not aim or wallBetween(hrp.Position, aim) then
			return false, usedBus
		end
		local flat = Vector3.new(aim.X - hrp.Position.X, 0, aim.Z - hrp.Position.Z)
		if flat.Magnitude <= reach then
			return true, usedBus
		end
		if wantBus and not inBus() and flat.Magnitude > BUS_MIN and os.clock() >= busRefusedUntil and setBus(true) then
			usedBus = true
			hrp, hum = root()
			if not hrp then
				return false, usedBus
			end
			busLift = math.clamp(hrp.Position.Y - groundY(hrp.Position, hrp.Position.Y - 3), 2, 8)
		end
		hum:MoveTo(hrp.Position) -- a leftover walk order drags you back off every hop
		local stepV = flat.Magnitude > GLIDE_STEP and flat.Unit * GLIDE_STEP or flat
		if flat.Magnitude <= HOP_MAX and os.clock() - lastHop >= HOP_REST then
			stepV = flat -- from rest, a near target is one hop; mid-glide it would be a burst over the speed check
		end
		lastHop = os.clock()
		local lift = (busLift and inBus()) and busLift or hum.HipHeight + hrp.Size.Y / 2 + 0.2
		local nxt = hrp.Position + stepV
		nxt = Vector3.new(nxt.X, groundY(nxt, hrp.Position.Y - lift) + lift, nxt.Z)
		hrp.CFrame = CFrame.lookAt(nxt, nxt + stepV)
		hrp.AssemblyLinearVelocity = Vector3.zero
		task.wait((busLift and inBus()) and BUS_GAP or GLIDE_GAP)
		local after = root()
		if after and (after.Position - nxt).Magnitude > REVERT then
			stats.reverts += 1
			say(("glide reverted (%d so far)"):format(stats.reverts))
			task.wait(1)
		end
	end
	return false, usedBus
end

-- The HUD's Base button: QuickTravel.TravelRequest("Base") moves you in ~0.05s to ~25 studs from your plot
-- (probed; the server rewrites AC_AllowUntil itself, so it is the sanctioned teleport). Any errand at home
-- takes it when home is further than a short glide, then glides the rest.
local QuickTravel = ReplicatedStorage:FindFirstChild("QuickTravel")
local function goHome(aim, reach)
	local hrp = root()
	if hrp and QuickTravel and (Vector3.new(aim.X - hrp.Position.X, 0, aim.Z - hrp.Position.Z)).Magnitude > HOME_FAR then
		-- right after a catch the server ignores the request (both slow trips started 0.2s after an End)
		local t = os.clock()
		while player.Character and player.Character:GetAttribute("CatchOrb") and os.clock() - t < 3 do
			task.wait(0.1)
		end
		-- ponytail: from World 2 it was ignored every time (cause unknown), so one try, then the bus home
		local from, moved = hrp.Position, false
		QuickTravel.TravelRequest:FireServer("Base")
		t = os.clock()
		while os.clock() - t < 1.5 and not moved do
			local h = root()
			moved = h ~= nil and (h.Position - from).Magnitude > 10
			task.wait()
		end
		if moved then
			first("base-travel")
			task.wait(0.3) -- let the server see where it put us before the first hop
		else
			first("base-travel-ignored", player:GetAttribute("CurrentWorld"))
		end
	end
	return glide(aim, reach)
end

local function leaveTraining()
	if player:GetAttribute("TrainingLock") then
		TrainingRemotes.TrainingState:FireServer() -- what the game's own jump-to-leave sends
		task.wait(0.4)
	end
end

-- catch ----------------------------------------------------------------------
local cur = { orb = nil, started = nil, last = nil, ended = nil }
local conns = {}
table.insert(
	conns,
	CS.Start.OnClientEvent:Connect(function(orb)
		if orb == cur.orb then
			cur.started = orb
		end
	end)
)
table.insert(
	conns,
	CS.Update.OnClientEvent:Connect(function(u)
		if type(u) == "table" then
			cur.last = u
		end
	end)
)
table.insert(
	conns,
	CS.End.OnClientEvent:Connect(function(okEnd, rarity, weight)
		cur.ended = { ok = okEnd, rarity = rarity, weight = weight }
	end)
)

local benched = setmetatable({}, { __mode = "k" })
local folders, foldersAt = {}, -math.huge
local function spawnFolders()
	if os.clock() - foldersAt > 30 then
		foldersAt = os.clock()
		table.clear(folders)
		for _, d in ipairs(workspace:GetDescendants()) do
			if d.Name == "SpawnedOrbs" then
				folders[#folders + 1] = d
			end
		end
	end
	return folders
end

local zoneOn = { World1 = true }

local function canCatch(world, rarity)
	local okP, need = pcall(CatchBalance.GetRequiredPower, world, rarity)
	return not (okP and type(need) == "number") or stat("Power") >= need * MIN_POWER_RATIO
end

-- the best streamed orb in a ticked zone: highest zone, then rarest, then nearest
local function pickOrb()
	local hrp = root()
	if not hrp then
		return nil
	end
	local best, bestKey
	for _, f in ipairs(spawnFolders()) do
		for _, o in ipairs(f:GetChildren()) do
			local world, rarity = o:GetAttribute("WorldId"), o:GetAttribute("Rarity")
			if zoneOn[world] and (benched[o] or 0) < os.clock() and canCatch(world, rarity) then
				local pr = o:FindFirstChildWhichIsA("ProximityPrompt", true)
				local pos = o:GetPivot().Position
				if pr and pr.Enabled and pos.Magnitude > 1 then
					local key = (WORLD_N[world] or 0) * 1e6 + (RANK[rarity] or 0) * 1e4 - (pos - hrp.Position).Magnitude
					if not best or key > bestKey then
						best, bestKey = o, key
					end
				end
			end
		end
	end
	return best
end

-- A ticked zone above `floor` that may hold orbs we cannot see from here: the server's per-cycle count says
-- some are left, the wall is open, Power covers its Commons, and we have not just looked.
local looked = {}
local function spawnTimer()
	return ReplicatedStorage:FindFirstChild("SpecialSpawnTimer")
end
local function zoneToVisit(floor)
	local timer = spawnTimer()
	local closed = timer and timer:GetAttribute("BarrierClosed")
	for i = #ORDER, floor + 1, -1 do
		local w = ORDER[i]
		local left = timer and timer:GetAttribute("OrbsLeft_" .. w)
		if zoneOn[w] and ZONES[w] and (w == "World1" or not closed) and left ~= 0 and canCatch(w, "Common") and (looked[w] or 0) + LOOK_AGAIN < os.clock() then
			return w
		end
	end
	return nil
end

local function visit(w)
	looked[w] = os.clock()
	step("dir", "zone " .. w)
	say("zone: going to look in " .. zoneLabel(w))
	glide(ZONES[w], 8)
	task.wait(1) -- the zone's orbs stream in
end

local function catch(orb)
	local rarity = tostring(orb:GetAttribute("Rarity"))
	local pr = orb:FindFirstChildWhichIsA("ProximityPrompt", true)
	if not pr then
		return nil
	end
	step("dir", "catch " .. rarity .. " / glide")
	say("catch: going to " .. rarity)
	if not glide(function()
		return orb.Parent and orb:GetPivot().Position or nil
	end, CATCH_REACH) then
		benched[orb] = os.clock() + BENCH
		return nil
	end

	cur.orb, cur.started, cur.last, cur.ended = orb, nil, nil, nil
	step("dir", "catch " .. rarity .. " / start")
	fireproximityprompt(pr)
	local t = os.clock()
	while not cur.started and os.clock() - t < START_WAIT do
		task.wait()
	end
	if not cur.started and orb.Parent then
		first("start-fallback", rarity) -- fireproximityprompt started every probe; the real hold is the spare
		pr:InputHoldBegin()
		task.wait(pr.HoldDuration + 0.15)
		pr:InputHoldEnd()
		t = os.clock()
		while not cur.started and os.clock() - t < START_WAIT do
			task.wait()
		end
	end
	if not cur.started then
		benched[orb] = os.clock() + BENCH
		cur.orb = nil
		first("start-refused", rarity, orb:GetFullName())
		return false
	end

	say("catch: " .. rarity)
	step("dir", "catch " .. rarity .. " / hold")
	CS.Progress:FireServer(orb, true, now(), "kb")
	local answered, t0 = {}, os.clock()
	while not cur.ended and running and os.clock() - t0 < CATCH_TIMEOUT do
		local y = cur.last and cur.last.y
		if type(y) == "table" and y.i and not answered[y.i] and y.b and y.e then
			answered[y.i] = true
			step("dir", "catch " .. rarity .. " / yank " .. y.i)
			CS.Progress:FireServer(orb, false, now(), "kb")
			local at = y.b + (y.e - y.b) * YANK_AT
			while now() < at and running do
				task.wait()
			end
			CS.Progress:FireServer(orb, true, now(), "kb")
		end
		task.wait()
	end
	local ended = cur.ended
	cur.orb = nil
	if not ended then
		CS.Progress:FireServer(orb, false, now(), "kb")
		benched[orb] = os.clock() + BENCH
		stats.missed += 1
		log("catch timed out", rarity, ("%.1fs"):format(os.clock() - t0))
		return false
	end
	if ended.ok then
		stats.caught += 1
		first("catch", rarity, ("%.1fs"):format(os.clock() - t0))
		return true
	end
	benched[orb] = os.clock() + BENCH
	stats.missed += 1
	log("catch lost", rarity, ("%.1fs"):format(os.clock() - t0), "progress", cur.last and cur.last.p)
	return false
end

-- hatch ----------------------------------------------------------------------
local hatchAsked = setmetatable({}, { __mode = "k" })
local lastEquip, lastGhosts = 0, 0
local function hatchPass()
	for _, o in ipairs(mine("PlacedOrbs")) do
		if o:GetAttribute("HatchState") == "READY" and (hatchAsked[o] or 0) + HATCH_RETRY <= os.clock() then
			step("hatch", "hatch " .. tostring(o:GetAttribute("Rarity")))
			hatchAsked[o] = os.clock()
			HatchSystem.RequestHatch:FireServer(o)
			stats.hatched += 1
			local hrp, plot = root(), myPlot()
			first("hatch", o:GetAttribute("Rarity"), "from", hrp and plot and math.floor((hrp.Position - plot.Position).Magnitude) or "?", "studs")
			task.wait(0.15)
		end
	end
	-- the ghost reaches the bag after the reveal (~5s); EquipBest then puts the best ones on the plot
	-- only when a ghost arrived: the weak ones EquipBest leaves in the bag would otherwise re-ask forever
	local ghosts = bagGhosts()
	if ghosts > lastGhosts and os.clock() - lastEquip >= EQUIP_GAP then
		step("hatch", "EquipBest")
		lastEquip = os.clock()
		HatchSystem.EquipBest:FireServer()
		task.wait(1.5)
		lastGhosts = bagGhosts()
	elseif ghosts < lastGhosts then
		lastGhosts = ghosts
	end
end

-- place ----------------------------------------------------------------------
local placeMode = false
local placeMsg = nil
table.insert(
	conns,
	PlotSystem.EnterPlacementMode.OnClientEvent:Connect(function()
		placeMode = true
	end)
)
table.insert(
	conns,
	PlotSystem.PlacementMessage.OnClientEvent:Connect(function(m)
		placeMsg = tostring(m)
	end)
)

local badSpot = {}
local plotFullUntil = 0

-- Orbs have their own cap, the game's HatchConfig.GetPlotSlots(BuiltLevel) (6 at level 2): placing went on
-- with 6 ghosts on the plot and stopped at 6 orbs. Three refusals in a row still close the plot for a while.
local function orbRoom(plot)
	return HatchConfig.GetPlotSlots(plot:GetAttribute("BuiltLevel") or 1) - #mine("PlacedOrbs")
end

local function spotKey(p)
	return math.floor(p.X + 0.5) .. "," .. math.floor(p.Z + 0.5)
end

local function freeSpot(plot, taken)
	local hx, hz = plot.Size.X / 2 - PLACE_MARGIN, plot.Size.Z / 2 - PLACE_MARGIN
	for x = -hx, hx, PLACE_STEP do
		for z = -hz, hz, PLACE_STEP do
			local p = plot.CFrame:PointToWorldSpace(Vector3.new(x, plot.Size.Y / 2, z))
			if (badSpot[spotKey(p)] or 0) < os.clock() then
				local free = true
				for _, q in ipairs(taken) do
					if (Vector3.new(q.X, 0, q.Z) - Vector3.new(p.X, 0, p.Z)).Magnitude < PLACE_CLEAR then
						free = false
						break
					end
				end
				if free then
					return p
				end
			end
		end
	end
	return nil
end

local function placeAll(orbs)
	local plot = myPlot()
	if not plot then
		say("place: no plot of yours found")
		return
	end
	step("dir", "place / glide home")
	say(("place: %d orbs"):format(#orbs))
	if not goHome(plot.Position, 3) then
		return
	end
	local _, hum = root()
	local taken = {}
	for _, folder in ipairs({ "PlacedOrbs", "PlacedGhosts" }) do
		for _, m in ipairs(mine(folder)) do
			taken[#taken + 1] = m:GetPivot().Position
		end
	end
	local refused = 0
	for _, tool in ipairs(orbs) do
		if not running or not want.place or not hum then
			break
		end
		if orbRoom(plot) <= 0 then
			say("place: plot holds its " .. HatchConfig.GetPlotSlots(plot:GetAttribute("BuiltLevel") or 1) .. " orbs")
			break
		end
		local spot = freeSpot(plot, taken)
		if not spot then
			plotFullUntil = os.clock() + PLOT_FULL_WAIT
			say("place: no free spot on the plot")
			break
		end
		step("dir", "place " .. tool.Name .. " / equip")
		placeMode, placeMsg = false, nil
		pcall(hum.EquipTool, hum, tool)
		local t = os.clock()
		while not placeMode and os.clock() - t < 2 do
			task.wait()
		end
		if not placeMode then
			first("place-no-mode", tool.Name)
		end
		step("dir", "place " .. tool.Name .. " / confirm")
		PlotSystem.ConfirmPlacement:FireServer(spot)
		t = os.clock()
		while tool.Parent and (tool.Parent == player.Character or tool.Parent:IsA("Backpack")) and os.clock() - t < PLACE_WAIT do
			task.wait()
		end
		if tool.Parent == nil or not (tool.Parent == player.Character or tool.Parent:IsA("Backpack")) then
			stats.placed += 1
			refused = 0
			taken[#taken + 1] = spot
			first("place", tool.Name)
		else
			badSpot[spotKey(spot)] = os.clock() + 60
			refused += 1
			log("place refused", tool.Name, spotKey(spot), placeMsg or "(no message)")
			if refused >= 3 then
				plotFullUntil = os.clock() + PLOT_FULL_WAIT
				say("place: plot refuses, waiting for hatches")
				break
			end
		end
	end
	pcall(hum.UnequipTools, hum)
	if want.hatch then
		hatchPass() -- we are standing on the plot anyway
	end
end

-- upgrades -------------------------------------------------------------------
local backoff = {}
local function backedOff(key)
	return (backoff[key] or 0) > os.clock()
end

local function penSign(plot)
	for _, m in ipairs(workspace:GetChildren()) do
		if m:IsA("Model") and m:GetAttribute("PlotName") == plot.Name and m:FindFirstChild("PlotUpgradePrompt", true) then
			return m
		end
	end
	return nil
end

local function penPrice(plot)
	local sign = plot and penSign(plot)
	local btn = sign and sign:FindFirstChild("PriceButton", true)
	return btn and btn:GetAttribute("Price"), sign
end

local function station(plot)
	local ts = workspace:FindFirstChild("TrainingStations")
	return ts and plot and ts:FindFirstChild(plot.Name)
end

local function trainPrice()
	local nxt = TrainingConfig.GetNextLevelData(player:GetAttribute("VacuumLevel") or 1)
	return nxt and nxt.Cost
end

local feedback = nil
table.insert(
	conns,
	PlotUpgrade.Feedback.OnClientEvent:Connect(function(m)
		feedback = tostring(m)
	end)
)

-- glide to 5 studs in front of the prompt (our side of it), fire it, wait for `done()`
local function buyAt(key, prompt, done)
	local hrp = root()
	local at = prompt.Parent:IsA("Attachment") and prompt.Parent.WorldPosition or prompt.Parent.Position
	local away = Vector3.new(hrp.Position.X - at.X, 0, hrp.Position.Z - at.Z)
	local aim = at + (away.Magnitude > 0.1 and away.Unit or Vector3.new(0, 0, 1)) * 5
	step("dir", key .. " / glide")
	if not goHome(aim, 2) then
		return false
	end
	step("dir", key .. " / prompt")
	fireproximityprompt(prompt)
	local t = os.clock()
	while os.clock() - t < 3 do
		if done() then
			return true
		end
		task.wait(0.1)
	end
	backoff[key] = os.clock() + UPGRADE_BACKOFF
	return false
end

local function buyPen(plot, sign)
	local before = plot:GetAttribute("BuiltLevel")
	local coins = stat("Coins")
	feedback = nil
	say("pen: upgrading")
	local okBuy = buyAt("pen", sign:FindFirstChild("PlotUpgradePrompt", true), function()
		return (feedback and feedback:find("UPGRADED")) or plot:GetAttribute("BuiltLevel") ~= before or stat("Coins") < coins - 1000
	end)
	if okBuy then
		stats.pens += 1
		first("pen", before, feedback)
	else
		log("pen refused", feedback or "(no reply)", "coins", fmt(coins))
	end
end

local function buyTraining(plot)
	local st = station(plot)
	local prompt = st and st:FindFirstChild("TrainingUpgradePrompt", true)
	if not prompt then
		say("training: upgrade sign not found")
		backoff.trainUp = os.clock() + UPGRADE_BACKOFF
		return
	end
	local before = player:GetAttribute("VacuumLevel")
	say("training: upgrading")
	if buyAt("trainUp", prompt, function()
		return player:GetAttribute("VacuumLevel") ~= before
	end) then
		stats.trainUps += 1
		first("trainUp", before, "->", player:GetAttribute("VacuumLevel"))
	else
		log("training upgrade refused, level", before, "coins", fmt(stat("Coins")))
	end
end

-- train ----------------------------------------------------------------------
local function train(plot)
	if player:GetAttribute("TrainingLock") then
		say("training")
		return
	end
	local st = station(plot)
	local pad = st and st:FindFirstChild("stand area", true)
	if not pad then
		say("train: stand area not found")
		return
	end
	step("dir", "train / glide")
	if not goHome(pad.Position, 1) then
		return
	end
	local hrp = root()
	if hrp then
		hrp.CFrame = CFrame.new(pad.Position.X, hrp.Position.Y, pad.Position.Z) * hrp.CFrame.Rotation
	end
	local t = os.clock()
	while not player:GetAttribute("TrainingLock") and os.clock() - t < 2 do
		task.wait(0.1)
	end
	if player:GetAttribute("TrainingLock") then
		first("train", player:GetAttribute("VacuumPower"))
		say("training")
	else
		first("train-refused", pad:GetFullName())
		say("train: the pad did not start training")
	end
end

-- director -------------------------------------------------------------------
-- One thread owns the character: upgrades, then a place trip, then a catch, then the training pad.
local function tick()
	local hrp = root()
	if not hrp then
		say("waiting for the character")
		task.wait(1)
		return
	end
	local plot = myPlot()
	local coins = stat("Coins")

	if want.pen and plot and not backedOff("pen") then
		local price, sign = penPrice(plot)
		if price and sign and price <= coins then
			leaveTraining()
			buyPen(plot, sign)
			return
		end
	end
	if want.trainUp and plot and not backedOff("trainUp") then
		local price = trainPrice()
		if price and price <= coins then
			leaveTraining()
			buyTraining(plot)
			return
		end
	end

	local orbs = bagOrbs()
	local target = want.catch and #orbs < BAG and pickOrb() or nil
	local better = want.catch and #orbs < BAG and zoneToVisit(target and WORLD_N[target:GetAttribute("WorldId")] or 0)
	local room = plot and orbRoom(plot) or 0
	if want.place and #orbs > 0 and room > 0 and os.clock() >= plotFullUntil and (#orbs >= math.min(PLACE_BATCH, room) or #orbs >= BAG or not (target or better)) then
		leaveTraining()
		placeAll(orbs)
		return
	end
	if better then
		leaveTraining()
		visit(better)
		return
	end
	if target then
		leaveTraining()
		catch(target)
		return
	end
	if want.train and plot then
		train(plot)
		return
	end
	if want.catch and #orbs >= BAG then
		say("catch: bag full (" .. #orbs .. ")")
	elseif want.catch then
		say("catch: no orb your Power can catch in the ticked zones")
	else
		say("idle")
	end
end

task.spawn(function()
	while running do
		step("dir", "tick")
		local okTick, err = pcall(tick)
		if not okTick then
			warn("[ghost] director threw:", err)
			task.wait(1)
		end
		task.wait(TICK)
	end
end)

task.spawn(function()
	while running do
		if want.hatch then
			step("hatch", "pass")
			local okH, err = pcall(hatchPass)
			if not okH then
				warn("[ghost] hatch threw:", err)
			end
		else
			marks.hatch = nil
		end
		task.wait(HATCH_EVERY)
	end
end)

-- watchdog -------------------------------------------------------------------
task.spawn(function()
	while running do
		task.wait(5)
		for name, m in pairs(marks) do
			if os.clock() - m[2] > WATCHDOG then
				warn(("[ghost] %s stuck %ds at: %s"):format(name, os.clock() - m[2], m[1]))
				m[2] = os.clock()
			end
		end
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Ghost Catcher", statusBar = true })
if not Window then
	running = false
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "ghost")
local Catching = Tab:AddLeftGroupbox("Ghosts", "ghost")
local Grow = Tab:AddRightGroupbox("Grow", "trending-up")

local function toggle(box, idx, text, tip, key)
	return box:AddToggle(idx, {
		Text = text,
		Tooltip = tip,
		Default = false,
		Callback = function(state)
			want[key] = state
			if key == "train" and not state then
				pcall(leaveTraining)
			end
		end,
	})
end

toggle(Catching, "Catch", "Auto Catch", "Glides to the rarest orb of your world and catches it by remote: hold, and every yank hit in its window. ~5-9s an orb, the server's own fill time", "catch")
local zoneValues, zoneByLabel = {}, {}
for _, w in ipairs(ORDER) do
	local label = zoneLabel(w)
	zoneValues[#zoneValues + 1] = label
	zoneByLabel[label] = w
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
Catching:AddDropdown("Zones", {
	Text = "区域",
	Tooltip = "自动捕捉的狩猎地点。有剩余球且已勾选的最高区域优先；满速无法捕捉的球会跳过（世界 2 要 500、世界 3 8K、世界 4 40K）",
	Values = zoneValues,
	Default = { zoneValues[1] },
	Multi = true,
	Callback = function(picked)
		table.clear(zoneOn)
		for label in pairs(ticked(picked)) do
			if zoneByLabel[label] then
				zoneOn[zoneByLabel[label]] = true
			end
		end
	end,
})
toggle(Catching, "Place", "Auto Place Orbs", "Takes the orbs home and places them on free spots of your plot (rarest first) once the bag holds a few", "place")
toggle(Catching, "Hatch", "Auto Hatch", "Hatches every orb of yours the moment it is ready, then Equip Best puts the ghosts on the plot", "hatch")

toggle(Grow, "Train", "Auto Train", "Stands you on your training pad whenever catching and placing don't need you", "train")
toggle(Grow, "TrainUp", "Auto Upgrade Training", "Buys the next training level at the sign as soon as the Coins are there (never the Robux one)", "trainUp")
toggle(Grow, "Pen", "Auto Upgrade Pen", "Buys the next plot level at the sign as soon as the Coins are there; goes before training", "pen")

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
	pcall(Window.SetStatus, Window, {
		{ "Coins", fmt(stat("Coins")) },
		{ "Power", fmt(stat("Power")) },
		{ "Bag", #bagOrbs() .. "/" .. BAG },
		{ "Plot", #mine("PlacedOrbs") .. "+" .. #mine("PlacedGhosts") },
		{ "Zone", tostring(player:GetAttribute("CurrentWorld")) },
		{ "Caught", stats.caught },
		{ "Now", note },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("GhostCatcher", {})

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
	if cur.orb then
		pcall(function()
			CS.Progress:FireServer(cur.orb, false, now(), "kb")
		end)
	end
	pcall(leaveTraining)
	if inBus() then
		task.spawn(pcall, setBus, false)
	end
end

Library:OnUnload(function()
	stopAll()
	getgenv().ghostCatcherStop = nil
end)

getgenv().ghostCatcherStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().ghostCatcherStop = nil
end
