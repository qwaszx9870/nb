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

--[[ Golf for Animals -- perfect shots, practice, upgrades and claims on their own (83797409483112)

     SMART    : each cycle does whichever grows your income faster, shooting or practising
     SHOOT    : perfect shot, skips the reveal at landing, puts the animal on your plot (~8s a shot)
     PRACTISE : swings at your own net at the server's top rate
     BOSS     : shoots while a boss is up, whatever else is on
     INDEX    : aims some shots at lower zones that still miss animals; never interrupts PRACTISE on its own
     BUY      : clubs and nets (cheapest first), plot slots, food. Cash only.
     PLOT     : equip best, missions and daily, sell weak animals

     Teleports between your net and the runway (56-122 studs by plot). Everything else is a
     remote that works from anywhere.

     How it works (probed through zbridge, 2026-12-12, v1496):
       Address:InvokeServer(false)   on the runway (Z 0..8, |X| <= 40): a table = ok, else "runway" / "holding" / nil
       Hit:FireServer(secs, false)   the server clocks the meter itself: ~1.0s after Address is perfect
       Shot (event)                  samples (12 bytes each, 1/30s), at, zone, animal ...
       Skip:FireServer()             only counts at landing; the reveal ends in 0.05s instead of ~12s
       PlaceHeld:FireServer(x, z)    places the held animal from anywhere
       Practice:FireServer()         at your net only, server cap ~2.2/s. XP is 2 x club x net a swing, 14 x a shot
       Stalls.practice() (client)    the game's practice mode: the club animation, and it fires Practice itself
       Buy* / EquipBest / Sell / Claim* / SetDial   from anywhere
     PROBED AND DEAD: Hit early with a claimed perfect time (the server clock wins), Practice away from
       the net, Practice while the ball flies (character is anchored), Skip before landing.
     SetDial accepts any zone, but a zone past your reach is only a full power shot.
     NOT WIRED: Robux clubs, foods and passes; group reward; promo codes.

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().golfAnimalsStop() ]]

-- config ---------------------------------------------------------------------
local METER_WAIT = 1.0 -- seconds from Address to Hit; perfect 10/10 at this. Below ~0.98 it is not perfect
local SHOT_SECONDS = 8.5 -- one full shot cycle, measured in zone 6 (the ball's flight is 6.5-7 of it); only used to compare shooting with practising
local SWING_GAP = 0.45 -- seconds between practice swings; the server counts ~2.2/s however fast you fire
local SWINGS_PER_S = 2.2 -- that cap
local PRACTICE_CHUNK = 20 -- seconds of practice before the next decision
local INDEX_EVERY = 3 -- one cycle in this many goes to the index; raise it to lose less farm time
local HOP = 85 -- longest single teleport (what held live); a longer trip is cut into hops of this
local HOP_SETTLE = 0.15 -- after a hop, for the server to see the new position; raise if Address says "runway"
local SLOT_PAYBACK = 1800 -- buy a slot when an average animal earns its price back in this many seconds
local FOOD_SHARE = 0.15 -- buy food (and any slot) at under this share of the next club or net
local REFUSED_WAIT = 60 -- leave a refused purchase alone for this long
local CALL_TIMEOUT = 5 -- a remote that has not answered by now counts as refused

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local RS = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer

if getgenv and getgenv().golfAnimalsStop then
	getgenv().golfAnimalsStop() -- re-running must not stack a second panel/loop
end

-- world ----------------------------------------------------------------------
local R = RS:WaitForChild("Remotes", 10)
local Shared = RS:WaitForChild("Shared", 10)
if not R or not Shared then
	warn("[golf] this is not Golf for Animals, or it has not loaded: no Remotes / Shared")
	return
end
local Config = Shared.Config
local Economy = require(Config.Economy)
local Animals = require(Config.Animals)
local Foods = require(Config.Foods)
local Zones = require(Config.Zones)
local Odds = require(Config.Odds)
local Variants = require(Config.Variants)
local Rewards = require(Config.Rewards)
local ShotSim = require(Shared.Shot)
local Layout = require(Shared.World.Layout)
local Client = player:WaitForChild("PlayerScripts"):WaitForChild("Client")
local Store = require(Client.Store)
local Nets = require(Client.Nets)
local Swing = require(Client.Swing)
local Stalls = require(Client.Stalls)

local running = true
local pending = {} -- loop threads leave notes here, the Heartbeat drains them
local mark, markAt = "idle", os.clock()
local function step(s)
	mark, markAt = s, os.clock()
end
local function note(s)
	pending.now = s
end

local function fmt(n)
	local units = { "", "K", "M", "B", "T", "Qd", "Qn", "Sx", "Sp" }
	local i = 1
	while n >= 1000 and i < #units do
		n, i = n / 1000, i + 1
	end
	return (i == 1 and "%.0f%s" or "%.2f%s"):format(n, units[i])
end
assert(fmt(999) == "999" and fmt(2600000) == "2.60M")

-- InvokeServer with a deadline: a call the server never answers must not park a loop.
local function call(name, ...)
	local args, reply = table.pack(...), nil
	task.spawn(function()
		reply = table.pack(pcall(R[name].InvokeServer, R[name], table.unpack(args, 1, args.n)))
	end)
	local t0 = os.clock()
	while not reply and os.clock() - t0 < CALL_TIMEOUT do
		task.wait()
	end
	if reply and reply[1] then
		return reply[2]
	end
	return nil
end

local function rootPart()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	return hum and hum.Health > 0 and char:FindFirstChild("HumanoidRootPart") or nil
end

local function hopTo(cf)
	for _ = 1, 10 do
		local root = rootPart()
		if not root then
			return false
		end
		local d = cf.Position - root.Position
		local last = d.Magnitude <= HOP
		player.Character:PivotTo(last and cf or CFrame.new(root.Position + d.Unit * HOP) * cf.Rotation)
		root.AssemblyLinearVelocity = Vector3.zero
		task.wait(HOP_SETTLE)
		if last then
			return true
		end
	end
	return false
end

-- Where the game's own button stands you to practise.
local function netStance()
	local base = workspace:FindFirstChild("World") and workspace.World:FindFirstChild("Base")
	local plot = base and base:FindFirstChild("Plot" .. tostring(player:GetAttribute("Plot")))
	local net = plot and plot:FindFirstChild("PracticeNet")
	if not net then
		return nil
	end
	local line = Nets.line(net)
	local p = Nets.ground(net) + line:VectorToWorldSpace(Layout.STANCE)
	return CFrame.lookAt(p, p + line.RightVector)
end

-- The runway spot closest to your net.
local function teeSpot()
	local net = netStance()
	return CFrame.new(math.clamp(net and net.X or 0, -36, 36), 3.8, 5)
end

local function placeHeld()
	if player:GetAttribute("Holding") then
		local roam = Layout.roam(player:GetAttribute("Plot"))
		R.PlaceHeld:FireServer(roam.X, roam.Z)
		task.wait(0.1)
	end
end

local function bossUp()
	return workspace:GetAttribute("BossState") == "up"
end

local function sealed(zone)
	return workspace:GetAttribute("SealedZone") == zone
end

-- Income of the weakest placed animal; 0 while a slot is empty, since anything improves that.
local function plotFloor(d)
	if #d.placed < Economy.capacity(d) then
		return 0
	end
	local low = math.huge
	for _, uid in d.placed do
		local a = d.animals[uid]
		low = math.min(low, a and Animals.incomeOf(a) or 0)
	end
	return low
end

-- odds -----------------------------------------------------------------------
-- The game's own ball physics and odds tables, so the numbers follow its updates.
local SAMPLES = 60 -- simulated shots per level (~3ms each); 24 put 12.5% of balls a zone further, the true rate was 9%
local MID = SAMPLES // 2
local reachCache = {}
local function reaches(level) -- landing distances of a perfect shot at this level, sorted; [MID] is the typical one
	if not reachCache[level] then
		local ball = ShotSim.ball(player:GetAttribute("Tee") or Vector3.new(-31.6, 0, 4))
		local speed = ShotSim.speed(Economy.power(level), 1)
		local t = {}
		for i = 1, SAMPLES do
			t[i] = ShotSim.past(ShotSim.simulate(ball.X, ball.Y, ball.Z, speed, i * 7919 + level * 31).z)
			if i % 4 == 0 then
				task.wait() -- keep the frame rate
			end
		end
		table.sort(t)
		reachCache[level] = t
	end
	return reachCache[level]
end

local zoneLevel = {}
local function levelForZone(zone, from) -- first level whose typical perfect shot lands in `zone`
	if not zoneLevel[zone] then
		local lo, hi = from, from + 80
		while hi - lo > 1 do
			local mid = (lo + hi) // 2
			if reaches(mid)[MID] >= Zones.starts[zone] + 20 then
				hi = mid
			else
				lo = mid
			end
		end
		zoneLevel[zone] = hi
	end
	return zoneLevel[zone]
end

-- Expected income a shot adds over `floor` (floor 0 = the plain average catch). With `income`, the
-- expected log growth of that income instead: a one-in-a-thousand jackpot then counts for what it does
-- to you, not for its full size, and the unit matches the practice side.
local function shotGain(d, dists, floor, lucky, income)
	local sum = 0
	for _, dist in dists do
		local odds = Odds.of({
			distance = dist,
			food = (Foods.byId[d.food] or Foods.list[1]).tier,
			data = d,
			lucky = lucky,
			server = workspace:GetAttribute("ServerLuck"),
			mutations = workspace:GetAttribute("ServerMutations"),
			sizes = workspace:GetAttribute("ServerSizes"),
		})
		local rolls = {}
		for _, m in odds.mutations do
			for _, s in odds.sizes do
				table.insert(rolls, { p = m.chance * s.chance, mult = Variants.multiplier(m.id, s.step) })
			end
		end
		local function add(id, chance)
			local base = Animals.byId[id].income
			for _, roll in rolls do
				local gain = math.max(0, base * roll.mult - floor)
				sum += chance * roll.p * (income and math.log(1 + gain / income) or gain)
			end
		end
		local secret = odds.secret and Odds.SECRET or 0
		for _, a in odds.animals do
			add(a.id, a.chance * (1 - secret))
		end
		if odds.secret then
			add(odds.secret, secret)
		end
	end
	return sum / #dists
end

-- Both rates are "income growth per second", as a fraction of current income. A shot also earns
-- XP (7 swings' worth), so shooting gets that share of the practice rate too.
local SHOT_XP_SHARE = Economy.SHOT_XP / Economy.SWING_XP / SHOT_SECONDS / SWINGS_PER_S
local function pickBy(shootRate, practiceRate)
	return practiceRate * (1 - SHOT_XP_SHARE) > shootRate and "practise" or "shoot"
end
assert(pickBy(0.002, 0.001) == "shoot" and pickBy(0.0001, 0.001) == "practise")

local planText = "-"
local function smartPick(d)
	local dists = reaches(d.level)
	local income = math.max(1, Animals.plotIncome(d.animals, d.placed))
	local shootRate = shotGain(d, dists, plotFloor(d), d.lucky > 0 and d.settings.luckyShots ~= false, income) / SHOT_SECONDS
	local zone = Zones.at(dists[MID])
	local nextZone = zone + 1
	if not Zones.list[nextZone] or sealed(nextZone) then
		planText = "Shooting: no further zone is open yet"
		return "shoot"
	end
	local target = levelForZone(nextZone, d.level)
	local need = -d.xp
	for l = d.level, target - 1 do
		need += Economy.xpToNext(l)
	end
	local seconds = math.max(1, need) / (Economy.swingXp(d) * SWINGS_PER_S * (player:GetAttribute("XpMultiplier") or 1))
	-- typical landing spot then against now: the average of all samples hangs on the odd long roll
	local jump = shotGain(d, { Zones.starts[nextZone] + 20 }, 0) / math.max(1, shotGain(d, { dists[MID] }, 0))
	local practiceRate = math.log(math.max(1, jump)) / seconds
	local pick = pickBy(shootRate, practiceRate)
	local before = planText
	planText = ("%s now. Shooting grows income %.1f%%/min, practising %.1f%%/min. %s at level %d, about %s of practice."):format(
		pick == "shoot" and "Shooting" or "Practising",
		(shootRate + practiceRate * SHOT_XP_SHARE) * 6000,
		practiceRate * 6000,
		Zones.list[nextZone].name,
		target,
		seconds < 5400 and ("%d min"):format(math.ceil(seconds / 60)) or ("%.1f h"):format(seconds / 3600)
	)
	if before:sub(1, 5) ~= planText:sub(1, 5) then
		print("[golf] plan: " .. planText) -- only when the choice flips
	end
	return pick
end

-- The first reached zone whose index row can still step up: 7 found pays cash, the 8th (secret) luck.
local function indexTarget(d)
	local top = Zones.at(d.stats.best or 0)
	for _, goal in { 7, 8 } do
		for z = 1, top - 1 do
			local found, total = Rewards.found(d, z)
			if found < math.min(goal, total) then
				return z
			end
		end
	end
	return nil
end

-- farm -----------------------------------------------------------------------
local on = {} -- every toggle's state, by its Idx
local stats = { shots = 0, perfect = 0 }
local shot -- the latest Shot event that is ours
local muted, shotConn = {}, nil
local dialBefore -- what the dial was before we touched it

-- The game's own Shot handlers take the camera for the flight and the reveal, and walk you home after.
-- They are disabled while the farm runs and put back when it stops.
local function quietShots(state)
	if state and not shotConn then
		pcall(function()
			for _, c in getconnections(R.Shot.OnClientEvent) do
				c:Disable()
				table.insert(muted, c)
			end
		end)
		shotConn = R.Shot.OnClientEvent:Connect(function(s)
			if type(s) == "table" and s.owner == player.UserId then
				shot = s
			end
		end)
	elseif not state and shotConn then
		shotConn:Disconnect()
		shotConn = nil
		pcall(Swing.stopPractice)
		for _, c in muted do
			pcall(c.Enable, c)
		end
		table.clear(muted)
	end
end

local function setDial(zone)
	local d = Store.data
	if d.dial ~= zone then
		dialBefore = dialBefore or d.dial
		call("SetDial", zone)
	end
end

local function shoot(zone) -- zone 0 = full power
	step("dial")
	pcall(Swing.stopPractice)
	setDial(zone)
	step("address")
	local reply
	for _ = 1, 20 do
		placeHeld()
		local root = rootPart()
		if root and not Layout.onRunway(root.Position, 0) then
			hopTo(teeSpot())
		end
		reply = call("Address", false)
		if type(reply) == "table" or not running then
			break
		end
		task.wait(0.3)
	end
	if type(reply) ~= "table" then
		note("the tee refused: " .. tostring(reply))
		return false
	end

	local t0 = os.clock()
	shot = nil
	task.wait(METER_WAIT)
	R.Hit:FireServer(os.clock() - t0, false)
	step("ball in the air")
	while not shot and os.clock() - t0 < 5 do
		task.wait()
	end
	local s = shot
	if not s then
		R.Cancel:FireServer()
		note("no shot came back, retrying")
		return false
	end
	local flight = (buffer.len(s.samples) // 12 - 1) / 30
	note(("ball in the air, %.0fs"):format(flight))
	markAt = os.clock() + flight -- a long flight is not a stuck loop
	task.wait(math.max(0, s.at - workspace:GetServerTimeNow()) + flight)

	step("reveal")
	local landed = os.clock()
	R.Skip:FireServer()
	local a = Animals.byId[s.animal or ""] -- nil when the boss ate the ball: no animal to wait for
	while a and not player:GetAttribute("Holding") and os.clock() - landed < 3 do
		task.wait()
		if os.clock() - landed > 0.6 and os.clock() - landed < 0.65 then
			R.Skip:FireServer() -- the first one beat the server's own landing
		end
	end
	placeHeld()

	stats.shots += 1
	stats.perfect += s.perfect and 1 or 0
	local got = "fed the boss"
	if a then
		local row = { s = s.animal, m = s.mutation or "", z = s.size or 0 }
		got = ("caught %s ($%s/s)"):format(Animals.title(row), fmt(Animals.incomeOf(row)))
	end
	note(got)
	print(("[golf] shot %d zone %s aim %d perfect=%s flight %.1fs %s"):format(stats.shots, tostring(s.zone), zone, tostring(s.perfect), flight, got))
	return true
end

local function practise(seconds, keepGoing)
	step("to the net")
	placeHeld()
	local stance = netStance()
	if not stance then
		note("no practice net found on your plot")
		task.wait(2)
		return
	end
	local before, t0 = Store.data.stats.swings or 0, os.clock()
	while running and keepGoing() and os.clock() - t0 < seconds do
		step("practise")
		local root = rootPart()
		if root and (root.Position - stance.Position).Magnitude > 6 then
			hopTo(stance)
		end
		-- The game's own practice mode swings the club and sends each swing itself (~2/s). Ours is the
		-- backup for when it will not start: same XP, no animation.
		if not Swing.practising() then
			pcall(Stalls.practice)
		end
		if not Swing.practising() then
			R.Practice:FireServer()
		end
		task.wait(SWING_GAP)
	end
	local took, counted = os.clock() - t0, (Store.data.stats.swings or 0) - before
	note(("practised: %d swings"):format(counted))
	print(("[golf] practised %.0fs, %d swings counted (%.2f/s), level %d"):format(took, counted, counted / took, Store.data.level))
	if took > 5 and counted == 0 then
		warn("[golf] practice swings are not counting: not at the net?")
	end
end

-- What to do next: "shoot", "practise" or nil, plus the zone to aim at.
local sinceIndex = 0
local function nextMove()
	local d = Store.data
	if on.Boss and bossUp() then
		return "shoot", 0
	end
	local shooting = on.Smart or on.Shoot
	local practiceOnly = on.Practise and not shooting -- the index never pulls you off the net then
	if on.Index and not practiceOnly and (sinceIndex >= INDEX_EVERY - 1 or not shooting) then
		local zone = indexTarget(d)
		if zone then
			sinceIndex = 0
			-- A stored Lucky Shot goes off on the next shot whatever the aim: spend it at full power.
			return "shoot", d.lucky > 0 and d.settings.luckyShots ~= false and 0 or zone
		end
	end
	sinceIndex += 1
	if on.Smart or (on.Shoot and on.Practise) then
		return smartPick(d), 0
	end
	return on.Shoot and "shoot" or on.Practise and "practise" or nil, 0
end

task.spawn(function()
	while running do
		local ok, err = pcall(function()
			local move, zone = nextMove()
			if not move then
				step("idle")
				quietShots(false)
				task.wait(0.5)
				return
			end
			quietShots(true)
			if not rootPart() then
				step("idle")
				note("waiting for your character")
				task.wait(1)
			elseif move == "shoot" then
				if not shoot(zone) then
					task.wait(1)
				end
			else
				practise(PRACTICE_CHUNK, function()
					return (on.Smart or on.Practise) and not (on.Boss and bossUp())
				end)
			end
		end)
		if not ok then
			warn("[golf] farm cycle threw:", err)
			task.wait(2)
		end
	end
	quietShots(false)
end)

-- shop -----------------------------------------------------------------------
local refused = {} -- "BuyNet 6" -> when to try it again
local function buy(remote, what, price, label)
	local key = remote .. " " .. tostring(what)
	if os.clock() < (refused[key] or 0) then
		return false
	end
	local got = call(remote, what)
	if got == true then
		note("bought " .. label)
		print(("[golf] bought %s for $%s"):format(label, fmt(price)))
		return true
	end
	refused[key] = os.clock() + REFUSED_WAIT
	note(label .. " was refused")
	warn(("[golf] %s refused: %s"):format(key, tostring(got)))
	return false
end

local function shopPass(d)
	local kit = {}
	for _, row in { { "BuyClub", Economy.clubs, d.club }, { "BuyNet", Economy.nets, d.net } } do
		local tier = row[3] + 1
		local item = row[2][tier]
		if item and not sealed(tier) then
			table.insert(kit, { remote = row[1], tier = tier, price = item.price, name = item.name })
		end
	end
	table.sort(kit, function(a, b)
		return a.price < b.price
	end)
	local kitPrice = kit[1] and kit[1].price or math.huge

	if on.BuyKit and kit[1] and d.money >= kitPrice then
		if buy(kit[1].remote, kit[1].tier, kitPrice, kit[1].name) then
			return
		end
	end
	if on.BuySlots then
		local price, zone = Economy.nextSlot(d.slots)
		local perSlot = Animals.plotIncome(d.animals, d.placed) / math.max(1, #d.placed)
		if price and not sealed(zone) and d.money >= price and (price <= perSlot * SLOT_PAYBACK or price <= kitPrice * FOOD_SHARE) then
			if buy("BuySlot", d.slots + 1, price, "plot slot " .. d.slots + 1) then
				return
			end
		end
	end
	if on.BuyFood then
		local food = Foods.list[Foods.best(d.foods).tier + 1]
		if food and not sealed(food.tier) and d.money >= food.price and food.price <= kitPrice * FOOD_SHARE then
			buy("BuyFood", food.id, food.price, food.name)
		end
	end
end

-- plot -----------------------------------------------------------------------
local function plotPass(d)
	local placed, held = {}, player:GetAttribute("Holding")
	for _, uid in d.placed do
		placed[uid] = true
	end
	local floor, full = plotFloor(d), #d.placed >= Economy.capacity(d)
	local better, weak = false, {}
	for uid, a in d.animals do
		if not placed[uid] and uid ~= held then
			local income = Animals.incomeOf(a)
			if income > floor then
				better = true
			elseif full and not Economy.protected(a) then
				table.insert(weak, uid)
			end
		end
	end
	if on.EquipBest and better then
		call("EquipBest")
		return -- what counts as weak has just changed
	end
	if on.SellWeak then
		local sold = 0
		for i = 1, math.min(10, #weak) do
			if not (running and on.SellWeak) then
				break
			end
			sold += call("Sell", weak[i]) and 1 or 0
			task.wait(0.25)
		end
		if sold > 0 then
			note(("sold %d weak animals"):format(sold))
			print(("[golf] sold %d weak animals, %d left"):format(sold, #weak - sold))
		end
	end
end

local function claimPass(d)
	local today = Rewards.day(workspace:GetServerTimeNow())
	if Rewards.dailyReady(d, today) and os.clock() > (refused.daily or 0) then
		local got = call("ClaimDaily")
		refused.daily = os.clock() + REFUSED_WAIT
		print("[golf] daily reward:", tostring(got))
	end
	if d.missions.day == today then
		for i in d.missions.list do
			if Rewards.missionDone(d, i) then
				local got = call("ClaimMission", i)
				print(("[golf] mission %d: %s"):format(i, tostring(got)))
				task.wait(0.6)
			end
		end
	end
end

task.spawn(function()
	local beat = 0
	while running do
		local ok, err = pcall(function()
			local d = Store.data
			if d then
				shopPass(d)
				if beat % 2 == 0 then
					plotPass(d)
				end
				if on.Claims and beat % 5 == 0 then
					claimPass(d)
				end
			end
		end)
		if not ok then
			warn("[golf] shop / plot pass threw:", err)
		end
		beat += 1
		task.wait(2)
	end
end)

-- watchdog: a parked farm thread cannot report itself
task.spawn(function()
	while running do
		task.wait(5)
		if mark ~= "idle" and os.clock() - markAt > 25 then
			warn(("[golf] stuck %ds at: %s"):format(math.floor(os.clock() - markAt), mark))
			task.wait(15)
		end
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Golf for Animals", statusBar = true })
if not Window then
	running = false
	return -- panel_obsidian.lua already said why
end

local function toggle(box, idx, text, tip)
	box:AddToggle(idx, {
		Text = text,
		Tooltip = tip,
		Default = false,
		Callback = function(state)
			on[idx] = state
		end,
	})
end

local Tab = Window:AddTab("Main", "goal")
local Farm = Tab:AddLeftGroupbox("Farm", "goal")
toggle(Farm, "Smart", "Smart balance", "Shoots or practises, whichever grows your income faster right now. Overrides the two below.")
toggle(Farm, "Shoot", "Auto shoot", "Only perfect shots, about 8s each. The animal goes straight to your plot.")
toggle(Farm, "Practise", "Auto practise", "Only practice swings at your net: about 2.5x the XP of shooting, no animals.")
toggle(Farm, "Boss", "Feed the boss", "While a boss is up, shoots at it whatever else is on. One comes every 15 to 20 minutes.")
toggle(Farm, "Index", "Fill the index", "Aims 1 cycle in " .. INDEX_EVERY .. " at a lower zone that still misses animals: +5% cash and +5% luck per zone. Waits while only Auto practise is on.")
local planLine = Farm:AddLabel("-", true)

local Buy = Tab:AddRightGroupbox("Buy", "shopping-cart")
toggle(Buy, "BuyKit", "Clubs and nets", "The cheaper of the two next tiers as soon as you can pay. 4x XP each.")
toggle(Buy, "BuySlots", "Plot slots", "Buys when an average animal of yours earns the price back within 30 minutes.")
toggle(Buy, "BuyFood", "Food", "Only when it costs under 15% of the next club or net.")

local Plot = Tab:AddRightGroupbox("Plot", "paw-print")
toggle(Plot, "EquipBest", "Equip best", "Puts your best earners on the plot whenever a better one is in the backpack.")
toggle(Plot, "Claims", "Missions and daily", "Claims finished missions and the daily reward.")
toggle(
	Plot,
	"SellWeak",
	"Sell weak animals",
	"Sells backpack animals that earn less than your weakest placed one. Keeps epic and up, secrets, and ruby or better. Cannot be undone."
)

local conns = {}
local function mmss(s)
	s = math.max(0, math.floor(s))
	return ("%d:%02d"):format(s // 60, s % 60)
end
local function bossText()
	local state, now = workspace:GetAttribute("BossState"), workspace:GetServerTimeNow()
	if state == "up" then
		return "UP " .. mmss((workspace:GetAttribute("BossEnds") or now) - now)
	elseif state == "coming" then
		return "in " .. mmss((workspace:GetAttribute("BossAt") or now) - now)
	end
	return "-"
end

local nowNote, nextStrip, shownPlan = "idle", 0, "-"
table.insert(conns, RunService.Heartbeat:Connect(function()
	if pending.now then
		nowNote, pending.now = pending.now, nil
	end
	local t = os.clock()
	if t < nextStrip then
		return
	end
	nextStrip = t + 0.5
	local d = Store.data
	if not d then
		return
	end
	pcall(Window.SetStatus, Window, {
		{ "Level", tostring(d.level) },
		{ "Plot", "$" .. fmt(Animals.plotIncome(d.animals, d.placed)) .. "/s" },
		{ "Shots", ("%d (%d perfect)"):format(stats.shots, stats.perfect) },
		{ "Boss", bossText() },
		{ "Now", nowNote },
	})
	local plan = on.Smart and planText or "-"
	if plan ~= shownPlan then
		shownPlan = plan
		pcall(planLine.SetText, planLine, plan)
	end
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
Window:AddSettingsTab("GolfForAnimals", {})

-- close ----------------------------------------------------------------------
local function stopAll()
	running = false
	table.clear(on)
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
	quietShots(false)
	if dialBefore then
		local zone = dialBefore
		dialBefore = nil
		task.spawn(call, "SetDial", zone)
	end
end

Library:OnUnload(function()
	stopAll()
	getgenv().golfAnimalsStop = nil
end)

getgenv().golfAnimalsStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().golfAnimalsStop = nil
end
