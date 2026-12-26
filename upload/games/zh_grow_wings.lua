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

--[[ Grow Wings -- catch the best bird your stamina reaches, pen the best, molt, upgrade, claim (135213262003668)

     CATCH   : birds fly in 13 altitude bands (Config.World.Bands; Meadow Air 22-72 ... The Cosmos 6830-7640), each
               a Configuration in ReplicatedStorage.GrowWings.Runtime.Pets with State = "Wild". Remotes.Catch(petId)
               is range-checked (refused from 262 studs, taken at 3); Util.PetPosition(attrs, serverNow) is the
               server's own position, so no rendered model is needed. Carry cap 1; landing inside the home disc
               (HomeZone DiscRadius 83, nest = Feathers.NestPosition()) banks it: Stats.Banked +1, new pet in
               Snapshot.Pets, and the game's PrizeRoll reveal opens ("Click to continue"), closed with its own
               PrizeRoll._abort. Flying into any bird picks it up (Rules.CarryingBlocksAutoPickup): a stray.
     STAMINA : the altitude gate. Server-billed per stud: climbing ~1.67 x ThinAir(y), level flight ~0.28 x
               ThinAir(y) x the wings' CostMult (measured ~11 per stud at Y 590 with Bluebird wings), descending
               ~free (120 studs down cost 5). ThinAir is x1 at the ground, x25 at 571, x10M at 7700. At 0 the
               server sets FlightState "Exhausted" and Rules.ExhaustedCannotCatch refuses every Catch (91 tries
               next to a SkyWhale). Rest islands (Islands.*, SurfaceType=Rest, tiers at Y ~78 / 162 / 315 / 580)
               refill to full in ~3s. So a strike is: climb island to island (each leg refilled), step off the
               rim, drop to the bird's height (free), cross level, Catch, drop to the ground, fly home low.
               2026-12-06: band-3 Toucan (1000/s) from T4 in 20s, 580 of 1947 stamina. A bird above the highest
               island is out of reach (Cosmos glide: Exhausted at 7200 with 1239 stamina).
     ISLANDS : all 13 tiers exist (Config.World.Tiers Y 80 ... 7700) but stream in only near them; the ladder uses
               tiers known in a row from T1 (T5 -> T11 in one leg ran dry 3 times), every island ever seen is kept
               by name, and an idle farm climbs to the next tier's height and hovers until it streams in (found
               T6 + T7 at Y 1497). Above the top known island a bird costs the priced climb (Eagle 223 up, fine).
     LIVE    : 2026-12-06 all toggles: 17 catches in 170s at bands 4-5, income $963/s -> $3.09M/s, molt stage
               4 (9.9K -> 30.8K stamina); later bands 6-7 (Eagle 857K/s, Falcon 546K/s), $4.8M/s, 0 errors.
     FLIGHT  : our own per-Heartbeat CFrame glide with the game's GWFlightVelocity (LinearVelocity, MaxForce 1e9)
               switched off each frame: with it on, every air glide was "pulled back". 250-450 studs/s held.
     PENS    : only PenSlots pets earn. PetAction("PenBest") + Upgrade("Pens") (100 cash): $71/s -> $964/s.
     MOLT    : Remotes.Molt() at the nest spends Config.Stage(n+1).Cost feathers and ADDS 60% of your stamina
               (Molt.StaminaPct; 6135 -> 9816), then a ~8s cutscene (Molt.Busy()). Feathers come from banking.
     WINGS   : PetAction("Equip", id) while grounded; the equipped species' CostMult scales flight cost
               (Sparrow 1, Bluebird 0.86, Toucan 0.68 ... GalaxyDragon 0.21). Equips the lowest owned.
     TRAINING: Upgrade("Training"): stamina growth multiplier (x6 -> x15 for 20K). Trampoline skipped: it only
               raises the launch, and the script never launches.
     CLAIMS  : ClaimGift(i) once GiftPlaytime >= PlaytimeGifts[i].Minutes (a burst answers "Slow down!"),
               ClaimDaily() when Daily.Claimable(), IndexClaim(species) for every Snapshot.IndexRewards entry
               (Toucan: +4000 Growth).

     Movement: Z.moves 2026-12-06: ground hops kept to 150, glide held to 3000 studs/s (UNBOUNDED); air glides
     use AIR_SPEED below. No kick in ~30 trips.

     Probed and dead (do not re-probe):
       Catch from 262 studs                          state stays Wild
       glide straight to The Cosmos (Y 7200)         Exhausted, BestY unchanged, no model in reach
       blink 116 up from T4 for a ThunderBat         stamina 0 in one 0.25s trip
       Config.FreeClimbCap as a free climb           a 57-up strike inside the "cap" still drained 1424
     Not wired: Potion / RerollBuy / SaveBuy / BuyPass / RoostWheel / MoltSkip (Robux), Admin / DevSFX (dev
       tools, kick risk), Bat (PvP knock), Ascend (AscUnlocked false), Roost "Call Feathers", FreePet, currents.
     Checklist remotes: ClaimGift, IndexClaim, Upgrade are all wired (CLAIMS, PENS, TRAINING).

     RightControl opens / closes the panel (so does the Zegion logo). Stop: getgenv().growWingsStop() ]]

-- config ---------------------------------------------------------------------
local CLIMB_SPEED = 300 -- studs/s island to island; 400 drew one pull-back in ~20 legs
local AIR_SPEED = 300 -- studs/s level and chase legs; level cost is per stud, so speed only saves time
local DROP_SPEED = 600 -- studs/s straight down (descending is ~free)
local LOW_Y = 8 -- height of the trip home; ThinAir is x1 down here
local REST_FILL = 0.95 -- share of MaxStamina to refill on an island before the next leg
local REST_MAX = 8 -- seconds to wait on an island before going on anyway
local BUDGET = 0.6 -- share of MaxStamina a strike's level leg may cost; raise if strikes never run dry
local COST_PER_STUD = 0.28 * 1.7 -- x ThinAir(y) x CostMult; 1.7 = measured over the config's 0.28
local WANDER = 40 -- studs added to the island-to-bird distance (it moves while you fly)
local ABOVE = 6 -- the launch island's top must be at least this far above the bird
local RIM = 25 -- step this far off the island edge before dropping
local CATCH_FIRE = 18 -- studs from the bird at which Catch fires every frame
local STRIKE_MAX = 6 -- seconds of chasing before giving up on a bird
local BANK_WAIT = 6 -- seconds at the nest for the server to bank the carried bird
local BENCH = 60 -- seconds a bird that got away is skipped
local NEW_WEIGHT = 5 -- a species not in your index scores this many times its income ("New species first")
local ECON_EVERY = 2
local CLAIM_EVERY = 15
local GIFT_GAP = 2.5 -- seconds between gift claims; a burst gets "Slow down!"
local BUY_BACKOFF = 20 -- a refused upgrade is not retried for this long
local WATCHDOG = 60

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().growWingsStop then
	getgenv().growWingsStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[wings]", ...)
end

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

-- world ----------------------------------------------------------------------
local GW = ReplicatedStorage:WaitForChild("GrowWings", 15)
local Remotes = GW and GW:WaitForChild("Remotes", 15)
local PetsFolder = GW and GW:WaitForChild("Runtime", 15) and GW.Runtime:WaitForChild("Pets", 15)
local World = workspace:WaitForChild("GrowWingsWorld", 15)
local Islands = World and World:WaitForChild("Islands", 15)
if not (Remotes and PetsFolder and Islands and Remotes:FindFirstChild("Catch")) then
	warn("[wings] GrowWings.Remotes.Catch not found: not Grow Wings, or the game changed")
	return
end
local Config = require(GW.Shared.Config)
local Util = require(GW.Shared.Util)
local G
for _ = 1, 30 do
	G = getrenv and getrenv()._G.GrowWingsClient
	if G and G.Store and G.Store.Snapshot then
		break
	end
	task.wait(0.5)
end
if not (G and G.Store) then
	warn("[wings] _G.GrowWingsClient not ready: the game's client has not loaded")
	return
end

local conns = {}
local stats = { caught = 0, strays = 0, dry = 0, missed = 0, molts = 0, buys = 0, best = "-" }

local function attr(n)
	return player:GetAttribute(n)
end
local function money()
	return attr("Money") or 0
end
local function fmt(n)
	n = tonumber(n) or 0
	local units = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc" }
	local i = 1
	while math.abs(n) >= 1000 and i < #units do
		n /= 1000
		i += 1
	end
	return (i == 1 and "%d%s" or "%.2f%s"):format(n, units[i])
end
assert(fmt(999) == "999" and fmt(1500) == "1.50K" and fmt(2.5e9) == "2.50B", "fmt")

local function snap()
	return G.Store.Snapshot or {}
end
local function carrying()
	return attr("CarryingPetId") or ""
end
local function exhausted()
	return attr("FlightState") == "Exhausted"
end
local function root()
	local c = player.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end
local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end

local function birdPos(p)
	local ok, pos = pcall(Util.PetPosition, p:GetAttributes(), workspace:GetServerTimeNow())
	if ok and typeof(pos) == "Vector3" then
		return pos
	end
	return nil
end

local function costMult(species)
	local s = Config.Species[species or ""]
	return s and s.CostMult or 1
end

local function income(a)
	local ok, v = pcall(Config.PetIncome, a.Species, a.Size, a.Mutation or "None")
	if ok and type(v) == "number" then
		return v
	end
	local s = Config.Species[a.Species or ""]
	return s and s.Income or 0
end

-- islands: rest surfaces, tops found by a ray down onto each. Rebuilt when one is added: only tiers 1-5 of the
-- 13 in Config.World.Tiers stood in the world on 2026-12-06 (T5 streamed in only after the first climbs)
-- islands never move, so one seen once is kept by name: T6 streamed out again ~30s after it first appeared
local tiers, maxTier, islandsDirty = {}, 0, true
local seenIsland = {} -- name -> { tier, top }
local function rebuildIslands()
	islandsDirty = false
	for _, m in ipairs(Islands:GetChildren()) do
		local t = m:GetAttribute("Tier")
		if t and not seenIsland[m.Name] and m:GetAttribute("SurfaceType") == "Rest" and m:IsA("Model") then
			local p = m:GetPivot().Position
			local rp = RaycastParams.new()
			rp.FilterType = Enum.RaycastFilterType.Include
			rp.FilterDescendantsInstances = { m }
			local hit = workspace:Raycast(p + Vector3.new(0, 80, 0), Vector3.new(0, -200, 0), rp)
			if hit or p.Magnitude > 1 then -- a model with no parts streamed in reports the origin
				seenIsland[m.Name] = { tier = t, top = (hit and hit.Position or p + Vector3.new(0, 4, 0)) + Vector3.new(0, 3, 0) }
			end
		end
	end
	local t2 = {}
	for name, s in pairs(seenIsland) do
		t2[s.tier] = t2[s.tier] or {}
		table.insert(t2[s.tier], { name = name, tier = s.tier, top = s.top })
	end
	-- the ladder needs every tier from 1 up: with 6-10 unseen it jumped T5 -> T11 (4900 studs) and ran dry 3 times
	local top = 0
	while t2[top + 1] do
		top += 1
	end
	if top ~= maxTier then
		log(("rest islands: tiers 1-%d in a row"):format(top))
	end
	tiers, maxTier = t2, top
end
rebuildIslands()
if maxTier == 0 then
	warn("[wings] no rest islands found (Islands.*, Tier + SurfaceType=Rest)")
	return
end
table.insert(
	conns,
	Islands.ChildAdded:Connect(function()
		islandsDirty = true
	end)
)


local function nearestOf(tier, pos)
	local best, bd
	for _, isl in ipairs(tiers[tier] or {}) do
		local d = (flat(isl.top) - flat(pos)).Magnitude
		if not bd or d < bd then
			best, bd = isl, d
		end
	end
	return best, bd
end

-- flight ---------------------------------------------------------------------
-- one frame of our own flight: the game's flight actuator off, position written, velocity zeroed
local function place(pos)
	local r = root()
	if not r then
		return false
	end
	local lv = r:FindFirstChild("GWFlightVelocity")
	if lv then
		lv.Enabled = false
	end
	r.CFrame = CFrame.new(pos) * r.CFrame.Rotation
	r.AssemblyLinearVelocity = Vector3.zero
	return true
end

-- glide to goal (a Vector3, or a function giving one each frame); onFrame(distance) returning true stops it
local function fly(goal, speed, alive, onFrame, maxTime)
	local r = root()
	if not r then
		return false
	end
	local pos = r.Position
	local deadline = os.clock() + (maxTime or 60)
	local off = 0
	while alive() and os.clock() < deadline do
		local dt = RunService.Heartbeat:Wait()
		r = root()
		if not r then
			return false
		end
		if (r.Position - pos).Magnitude > 8 then
			off += 1
			if off >= 3 then -- pulled back: carry on from where the server put us
				first("pull-back", ("at %d studs/s near %s"):format(speed, tostring(r.Position)))
				pos, off = r.Position, 0
			end
		else
			off = 0
		end
		local g = type(goal) == "function" and goal() or goal
		if not g then
			return false
		end
		local d = g - pos
		if d.Magnitude > 0.01 then
			pos += d.Unit * math.min(d.Magnitude, speed * dt)
		end
		place(pos)
		local left = (g - pos).Magnitude
		if onFrame then
			if onFrame(left) then
				return true
			end
		elseif left <= 0.5 then
			return true
		end
	end
	return false
end

local function rest(alive)
	local t0 = os.clock()
	while alive() and os.clock() - t0 < REST_MAX do
		if not exhausted() and (attr("Stamina") or 0) >= (attr("MaxStamina") or 1) * REST_FILL then
			return true
		end
		task.wait(0.1)
	end
	return false
end

local function nest()
	local ok, p = pcall(G.Feathers.NestPosition)
	if ok and typeof(p) == "Vector3" then
		return p
	end
	return Vector3.new(-82.7, 0.55, -21.9) -- measured 2026-12-06, only if the game's getter fails
end

-- the reveal the game plays for every banked bird waits for a click; its own finish closes it
local function closeReveal()
	local PR = G.PrizeRoll
	if not (PR and PR.Busy) then
		return
	end
	for _ = 1, 10 do
		local okB, busy = pcall(PR.Busy)
		if not (okB and busy) then
			return
		end
		if PR._abort then
			pcall(PR._abort)
		end
		task.wait(0.4)
	end
end

local function goHome(alive)
	local r = root()
	if not r then
		return false
	end
	step("farm", "home")
	if r.Position.Y > LOW_Y + 4 then
		fly(Vector3.new(r.Position.X, LOW_Y, r.Position.Z), DROP_SPEED, alive)
	end
	local n = nest()
	fly(Vector3.new(n.X, LOW_Y, n.Z + 8), AIR_SPEED, alive)
	fly(n + Vector3.new(0, 5, 8), AIR_SPEED, alive)
	local id = carrying()
	local t0 = os.clock()
	while id ~= "" and carrying() == id and os.clock() - t0 < BANK_WAIT and alive() do
		task.wait(0.1)
	end
	local banked = id ~= "" and carrying() ~= id
	if banked then
		task.wait(0.5)
		closeReveal()
	end
	return banked
end

-- hunt -----------------------------------------------------------------------
local opt = { newFirst = false, bankStrays = true }
local bench = setmetatable({}, { __mode = "k" })
local costScale = 1 -- learned: x1.25 when a strike runs dry, x0.97 back down on a clean catch

-- stamina to climb from y0 to y1: ClimbCostPerStud x ThinAir, summed in 10-stud slices
local function climbCost(y0, y1)
	local c = 0
	for y = y0, y1, 10 do
		c += 10 * Config.Stamina.ClimbCostPerStud * Config.ThinAirAt(y)
	end
	return c
end
assert(climbCost(0, 0) > 0 and climbCost(500, 600) > climbCost(100, 200), "climbCost")

-- a catch is worth the trip only if it beats the weakest pet earning in a full pen
local function penFloor()
	local s = snap()
	local slots = attr("PenSlots") or 0
	local byId, n, low = {}, 0, math.huge
	for _, pet in ipairs(s.Pets or {}) do
		byId[pet.Id] = pet
	end
	for _, id in pairs(s.Pen or {}) do
		local pet = byId[id]
		if pet then
			n += 1
			local ok, v = pcall(Config.PetIncome, pet.S, pet.Z, pet.M or "None")
			low = math.min(low, ok and type(v) == "number" and v or 0)
		end
	end
	return n >= slots and low < math.huge and low or 0
end

local function pickTarget()
	if islandsDirty then
		rebuildIslands()
	end
	local stam = attr("MaxStamina") or 0
	local cm = costMult(attr("Species"))
	local found = snap().Discovered or {}
	local floor = penFloor()
	local now = os.clock()
	local best, bestScore, bestIsl, bestCost
	for _, p in ipairs(PetsFolder:GetChildren()) do
		local a = p:GetAttributes()
		if
			a.State == "Wild"
			and not a.Roost
			and (a.OwnerUserId or 0) == 0
			and (a.TutorialOwner or 0) == 0
			and ((a.ReservedFor or 0) == 0 or a.ReservedFor == player.UserId)
			and (bench[p] or 0) < now
		then
			local pos = birdPos(p)
			local isNew = not found[a.Species]
			local inc = income(a)
			if pos and (inc > floor or (opt.newFirst and isNew)) then
				-- the lowest tier whose top is above the bird, else the top tier and a climb; its island nearest the bird
				local isl, h, climb
				for t = 1, maxTier do
					isl, h = nearestOf(t, pos)
					if isl and isl.top.Y >= pos.Y + ABOVE then
						break
					end
					isl = nil
				end
				if not isl then
					isl, h = nearestOf(maxTier, pos)
					climb = isl and climbCost(isl.top.Y, pos.Y + ABOVE) * cm * costScale
				end
				if isl then
					local cost = (h + WANDER) * COST_PER_STUD * cm * Config.ThinAirAt(pos.Y) * costScale + (climb or 0)
					if cost <= stam * BUDGET then
						local score = inc
						if opt.newFirst and isNew then
							score *= NEW_WEIGHT
						end
						if not bestScore or score > bestScore or (score == bestScore and cost < bestCost) then
							best, bestScore, bestIsl, bestCost = p, score, isl, cost
						end
					end
				end
			end
		end
	end
	return best, bestIsl, bestCost
end

-- a bird in the hand that is not the target: bank it, or drop it
local function stray(alive)
	stats.strays += 1
	if opt.bankStrays then
		say("banking a stray pickup")
		goHome(alive)
	else
		pcall(Remotes.Drop.FireServer, Remotes.Drop)
		task.wait(0.3)
	end
end

local function strike(p, isl, alive)
	local a = p:GetAttributes()
	local tag = ("%s (%s/s, band %s)"):format(tostring(a.Species), fmt(income(a)), tostring(a.Band))
	local tier = isl.tier
	-- ladder: each tier's island nearest the launch island, refilled on each
	for t = 1, tier do
		local leg = t == tier and isl or nearestOf(t, isl.top)
		local r = root()
		if not (r and alive()) then
			return "stopped"
		end
		if leg and leg.top.Y > r.Position.Y + 5 then
			step("farm", "climb T" .. t)
			say(("climbing T%d for %s"):format(t, tag))
			fly(leg.top + Vector3.new(0, 1, 0), CLIMB_SPEED, alive)
			rest(alive)
			if carrying() ~= "" then
				return "stray"
			end
		end
	end
	local id = p.Name
	if p.Parent ~= PetsFolder or p:GetAttribute("State") ~= "Wild" then
		return "gone"
	end
	local b = birdPos(p)
	local r = root()
	if not (b and r) then
		return "gone"
	end
	-- off the rim, to the bird's height (down is free, up past the top island is the priced climb), then level
	step("farm", "to height of " .. tag)
	local dir = flat(b - isl.top)
	dir = dir.Magnitude > 1 and dir.Unit or Vector3.new(1, 0, 0)
	local rim = isl.top + dir * RIM
	fly(rim, AIR_SPEED, alive)
	if b.Y > rim.Y then
		first("climb past the top island", tag, ("%d studs up"):format(b.Y - rim.Y))
	end
	fly(Vector3.new(rim.X, b.Y + 2, rim.Z), b.Y > rim.Y and CLIMB_SPEED or DROP_SPEED, alive)
	step("farm", "chase " .. tag)
	local fired = 0
	fly(function()
		local q = birdPos(p)
		return q and q + Vector3.new(0, 1, 0)
	end, AIR_SPEED, alive, function(left)
		if left < CATCH_FIRE then
			Remotes.Catch:FireServer(id)
			fired += 1
		end
		return carrying() ~= "" or exhausted() or p:GetAttribute("State") ~= "Wild"
	end, STRIKE_MAX)
	local held = carrying()
	if held == id then
		costScale = math.max(1, costScale * 0.97)
		stats.caught += 1
		stats.best = tag
		say("caught " .. tag)
		goHome(alive)
		return "caught"
	elseif held ~= "" then
		return "stray"
	end
	bench[p] = os.clock() + BENCH
	if exhausted() then
		stats.dry += 1
		costScale = math.min(4, costScale * 1.25)
		say(("ran dry chasing %s (fired %d): cost x%.2f"):format(tag, fired, costScale))
	else
		stats.missed += 1
		say(("missed %s (fired %d, state %s)"):format(tag, fired, tostring(p:GetAttribute("State"))))
	end
	goHome(alive)
	return "missed"
end

-- higher islands only stream in near them, and the ladder only uses tiers known in a row. While idle, climb from
-- the top known island to the next tier's height and hover (free) until it streams in. RequestStreamAroundAsync
-- at those heights is not enough: one try brought in T7 and T8 but not T6.
local nextExplore = 0
local function exploreIslands(alive)
	local ys = Config.World.Tiers or {}
	if os.clock() < nextExplore or maxTier >= #ys or not ys[maxTier + 1] then
		return
	end
	nextExplore = os.clock() + 60
	local isl = nearestOf(maxTier, Vector3.zero)
	local h = ys[maxTier + 1].Y + 5
	local cost = isl and climbCost(isl.top.Y, h) * costMult(attr("Species")) * costScale
	if not (isl and cost <= (attr("MaxStamina") or 0) * BUDGET) then
		first("explore too dear", ("T%d at %d costs ~%s"):format(maxTier + 1, h, fmt(cost)))
		return
	end
	say(("looking for T%d islands at Y %d"):format(maxTier + 1, h))
	for t = 1, maxTier do
		local leg = nearestOf(t, isl.top)
		local r = root()
		if leg and r and leg.top.Y > r.Position.Y + 5 then
			step("farm", "explore climb T" .. t)
			fly(leg.top + Vector3.new(0, 1, 0), CLIMB_SPEED, alive)
			rest(alive)
		end
	end
	step("farm", "explore hover")
	fly(Vector3.new(isl.top.X, h, isl.top.Z), CLIMB_SPEED, alive)
	local was = maxTier
	local t0 = os.clock()
	while alive() and os.clock() - t0 < 4 and not islandsDirty do
		place(Vector3.new(isl.top.X, h, isl.top.Z))
		RunService.Heartbeat:Wait()
	end
	rebuildIslands()
	say(maxTier > was and ("found T%d islands"):format(maxTier) or ("no T%d islands near Y %d"):format(was + 1, h))
	goHome(alive)
end

-- at home -------------------------------------------------------------------
local homeOpt = { molt = false, wings = false }

local function tryMolt(alive)
	local stage = attr("Stage") or 1
	if not homeOpt.molt or stage >= #Config.Stages or carrying() ~= "" then
		return
	end
	local cost = Config.Stage(stage + 1).Cost or math.huge
	if (attr("Feathers") or 0) < cost then
		return
	end
	step("farm", "molt")
	local max0 = attr("MaxStamina") or 0
	Remotes.Molt:FireServer()
	local t0 = os.clock()
	while (attr("Stage") or 1) == stage and os.clock() - t0 < 3 do
		task.wait(0.1)
	end
	if (attr("Stage") or 1) == stage then
		first("molt refused", "stage", stage, "feathers", attr("Feathers"), "cost", cost)
		return
	end
	stats.molts += 1
	say(("molted to stage %d: stamina %s -> %s"):format(attr("Stage"), fmt(max0), fmt(attr("MaxStamina"))))
	-- the cutscene pivots the character; moving during it fights the camera
	t0 = os.clock()
	while alive() and os.clock() - t0 < 12 do
		local okB, busy = pcall(G.Molt.Busy)
		if not (okB and busy) then
			break
		end
		task.wait(0.25)
	end
end

local function bestWings()
	local best, bm
	for _, pet in ipairs(snap().Pets or {}) do
		local m = costMult(pet.S)
		if not bm or m < bm then
			best, bm = pet, m
		end
	end
	return best, bm
end

local function tryWings()
	if not homeOpt.wings or attr("FlightState") ~= "Grounded" then
		return
	end
	local best, bm = bestWings()
	if best and snap().Equipped ~= best.Id and bm < costMult(attr("Species")) then
		local ok, res, msg = pcall(Remotes.PetAction.InvokeServer, Remotes.PetAction, "Equip", best.Id)
		say(("wings -> %s (cost x%.2f): %s %s"):format(tostring(best.S), bm, tostring(ok and res), tostring(msg or "")))
	end
end

local function homeErrands(alive)
	if not alive() then
		return
	end
	-- the character lands on its own from the nest hover; equip and molt want the ground
	local t0 = os.clock()
	while alive() and attr("FlightState") ~= "Grounded" and os.clock() - t0 < 3 do
		task.wait(0.1)
	end
	tryMolt(alive)
	tryWings()
end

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
				local okPass, err = pcall(pass, alive)
				if not okPass then
					warn("[wings]", name, "pass threw:", err)
					task.wait(1)
				end
				step(name, "idle")
				task.wait(every)
			end
		end)
	end
	loops[name] = L
	return L
end

local farm = makeLoop("farm", 0.1, function(alive)
	if not root() then
		step("farm", "idle")
		task.wait(1)
		return
	end
	closeReveal()
	if exhausted() then
		step("farm", "exhausted")
		say("exhausted: going home to land")
		goHome(alive)
		task.wait(1)
		return
	end
	if carrying() ~= "" then
		stray(alive)
		return
	end
	homeErrands(alive)
	local p, isl, cost = pickTarget()
	if not p then
		say(("no bird in reach beats your pen's weakest ($%s/s; stamina %s)"):format(fmt(penFloor()), fmt(attr("MaxStamina"))))
		exploreIslands(alive)
		step("farm", "idle")
		task.wait(3)
		return
	end
	first("strike", p:GetAttribute("Species"), "band", p:GetAttribute("Band"), "from", isl.name, "est cost", math.floor(cost or 0))
	local res = strike(p, isl, alive)
	if res == "stray" then
		stray(alive)
	end
end)

-- economy: no body, so it runs beside the farm
local econOpt = { pens = false, training = false, claims = false }
local backoff = {}
local lastPetCount, lastPenBest = -1, 0
local nextClaim, giftHold, claimedIdx = 0, 0, {}

local function invoke(name, ...)
	local r = Remotes:FindFirstChild(name)
	if not r then
		return false, "no remote"
	end
	local ok, a, b = pcall(r.InvokeServer, r, ...)
	if not ok then
		return false, a
	end
	return a, b
end

local LEVEL_ATTR = { Pens = "PenLevel", Training = "TrainingLevel" }
local function tryBuy()
	local want = {}
	if econOpt.pens and #(snap().Pets or {}) > (attr("PenSlots") or 0) then
		table.insert(want, "Pens")
	end
	if econOpt.training then
		table.insert(want, "Training")
	end
	local pick, pc
	for _, name in ipairs(want) do
		local ok, cost = pcall(Util.UpgradeCost, name, attr(LEVEL_ATTR[name]) or 0)
		if ok and type(cost) == "number" and cost <= money() and (backoff[name] or 0) < os.clock() then
			if not pc or cost < pc then
				pick, pc = name, cost
			end
		end
	end
	if not pick then
		return
	end
	local okU, msg = invoke("Upgrade", pick)
	if okU then
		stats.buys += 1
		say(("bought %s for $%s"):format(pick, fmt(pc)))
		lastPenBest = 0
	else
		backoff[pick] = os.clock() + BUY_BACKOFF
		first("upgrade refused " .. pick, tostring(msg))
	end
end

local function tryClaims()
	if os.clock() < nextClaim then
		return
	end
	nextClaim = os.clock() + CLAIM_EVERY
	local s = snap()
	local played = attr("GiftPlaytime") or 0
	local claimed = s.Gifts and s.Gifts.Claimed or {}
	if os.clock() >= giftHold then
		for i, g in ipairs(Config.PlaytimeGifts or {}) do
			if not claimed[tostring(i)] and played >= (g.Minutes or math.huge) * 60 then
				local ok, msg = invoke("ClaimGift", i)
				if ok then
					say(("gift %d: %s"):format(i, tostring(msg)))
				elseif tostring(msg):find("Slow") then
					giftHold = os.clock() + 10
					break
				end
				task.wait(GIFT_GAP)
			end
		end
	end
	local okD, can = pcall(G.Daily.Claimable)
	if okD and can then
		local ok, msg = invoke("ClaimDaily")
		say("daily: " .. tostring(ok) .. " " .. tostring(msg))
	end
	for species, on in pairs(s.IndexRewards or {}) do
		if on and not claimedIdx[species] then
			claimedIdx[species] = true
			local ok, res = invoke("IndexClaim", species)
			say(("index %s: %s"):format(species, type(ok) == "table" and ("+" .. tostring(ok.Growth or "?") .. " growth") or tostring(res or ok)))
		end
	end
	for species in pairs(claimedIdx) do
		if not (s.IndexRewards or {})[species] then
			claimedIdx[species] = nil
		end
	end
end

local econ = makeLoop("econ", ECON_EVERY, function()
	if econOpt.pens then
		local n = #(snap().Pets or {})
		if n ~= lastPetCount or os.clock() - lastPenBest > 30 then
			lastPetCount, lastPenBest = n, os.clock()
			local before = attr("IncomePerSec") or 0
			local ok = invoke("PetAction", "PenBest")
			task.wait(0.5)
			local after = attr("IncomePerSec") or 0
			if ok and after > before + 0.5 then
				say(("pen best: $%s/s -> $%s/s"):format(fmt(before), fmt(after)))
			end
		end
	end
	if econOpt.pens or econOpt.training then
		tryBuy()
	end
	if econOpt.claims then
		tryClaims()
	end
	if not farm.on then
		tryWings()
	end
end)
local function setEcon()
	local on = econOpt.pens or econOpt.training or econOpt.claims or homeOpt.wings
	if on ~= econ.on then
		econ.set(on)
	end
end

-- watchdog -------------------------------------------------------------------
local watching = true
task.spawn(function()
	while watching do
		task.wait(5)
		for name, m in pairs(marks) do
			if loops[name] and loops[name].on and m[1] ~= "idle" and os.clock() - m[2] > WATCHDOG then
				warn(("[wings] %s stuck %ds at: %s"):format(name, os.clock() - m[2], m[1]))
				m[2] = os.clock()
			end
		end
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Grow Wings", statusBar = true })
if not Window then
	watching = false
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "feather")
local CatchBox = Tab:AddLeftGroupbox("Catch", "bird")
local HomeBox = Tab:AddLeftGroupbox("Wings", "feather")
local EconBox = Tab:AddRightGroupbox("Pens and upgrades", "coins")
local ClaimBox = Tab:AddRightGroupbox("Claims", "gift")

local function guarded(fn)
	return function(state)
		local okCb, err = pcall(fn, state)
		if not okCb then
			warn("[wings] toggle failed:", err)
		end
	end
end

CatchBox:AddToggle("Catch", {
	Text = "自动捕捉范围内最佳的",
	Tooltip = "攀爬剩余岛屿，落到耐力可达的最高报酬鸟上，抓住它并在巢穴存入",
	Default = false,
	Callback = guarded(function(state)
		farm.set(state)
		if not state then
			say("idle")
		end
	end),
})
CatchBox:AddToggle("NewFirst", {
	Text = "新种类优先",
	Tooltip = ("A species missing from your index counts x%d its income (each first catch pays an index reward)"):format(NEW_WEIGHT),
	Default = false,
	Callback = function(state)
		opt.newFirst = state
	end,
})
CatchBox:AddToggle("BankStrays", {
	Text = "存入散落拾取物",
	Tooltip = "飞进鸟会拿起它。开：带回家存入。关：丢下继续",
	Default = true,
	Callback = function(state)
		opt.bankStrays = state
	end,
})

HomeBox:AddToggle("Molt", {
	Text = "自动换羽",
	Tooltip = "有羽毛时在巢穴长翅膀：每次换羽增加 60% 耐力（约 8 秒过场）",
	Default = false,
	Callback = function(state)
		homeOpt.molt = state
	end,
})
HomeBox:AddToggle("Wings", {
	Text = "自动装备最佳翅膀",
	Tooltip = "穿戴飞行成本最低的宠物种类（巨嘴鸟 0.68、纸鹤 0.40……），让每次打击到达更远",
	Default = false,
	Callback = guarded(function(state)
		homeOpt.wings = state
		setEcon()
	end),
})

EconBox:AddToggle("Pens", {
	Text = "自动围栏最佳 + 购买槽位",
	Tooltip = "每次存入宠物时按游戏围栏最佳，当你宠物数多于槽位时购买下一个围栏槽位",
	Default = false,
	Callback = guarded(function(state)
		econOpt.pens = state
		lastPetCount = -1
		setEcon()
	end),
})
EconBox:AddToggle("Training", {
	Text = "自动购买翅膀训练",
	Tooltip = "可支付时购买下一级翅膀训练：更大的耐力倍率",
	Default = false,
	Callback = guarded(function(state)
		econOpt.training = state
		setEcon()
	end),
})
EconBox:AddLabel("One buy per pass, the cheapest first. Cash only, never Robux.", true)

ClaimBox:AddToggle("Claims", {
	Text = "自动领取礼物、每日、图鉴",
	Tooltip = "时长礼物解锁即领、每日奖励和每个图鉴奖励",
	Default = false,
	Callback = guarded(function(state)
		econOpt.claims = state
		nextClaim = 0
		setEcon()
	end),
})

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
			{ "Cash", ("$%s ($%s/s)"):format(fmt(money()), fmt(attr("IncomePerSec"))) },
			{ "Stamina", ("%s / %s"):format(fmt(attr("Stamina")), fmt(attr("MaxStamina"))) },
			{ "Wings", ("stage %s, %s feathers, %s"):format(tostring(attr("Stage")), fmt(attr("Feathers")), tostring(attr("Species"))) },
			{ "Caught", ("%d (%d strays, %d dry, %d missed)"):format(stats.caught, stats.strays, stats.dry, stats.missed) },
			{ "Best", stats.best },
			{ "Now", note },
		})
	end)
)

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("GrowWings", {})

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
	econOpt.pens, econOpt.training, econOpt.claims = false, false, false
	homeOpt.molt, homeOpt.wings = false, false
	for _, L in pairs(loops) do
		L.set(false)
	end
	watching = false
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
	local r = root()
	local lv = r and r:FindFirstChild("GWFlightVelocity")
	if lv and r.Position.Y > 30 then
		-- left mid-air: put the character on the ground at home rather than hanging there
		place(nest() + Vector3.new(0, 5, 8))
	end
end

Library:OnUnload(function()
	stopAll()
	getgenv().growWingsStop = nil
end)

getgenv().growWingsStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().growWingsStop = nil
end
