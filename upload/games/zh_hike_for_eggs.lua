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

--[[ Hike for Eggs -- treadmill, click, poles, eggs, pets, rebirth, quests, rangers (110432290690507)
     PlaceVersion 557

     Live-tested 2026-10-17 through the bridge, 5 min soak with every toggle on: stage 6-10 Legendary/Mythic eggs
     stolen (walk out 9-15s, 21-32s per trip), placed, hatched; poles, upgrades, quests, rebirth (Level 100), camps,
     Strength30 boost all fired and took. Pen full: only an egg rarer than your weakest placed pet is worth a trip.

     TRAIN    : stands you on your pen's treadmill belt (the server pays Strength only while ActiveTreadmill = 1,
                which is "be on the belt"; ~60k/s at Jade poles, millions at Storm). Every errand ends back there.
     CLICK    : the Click remote at ~8/s. The server credits ~8.4/s whatever you send (probed 7/14/25 per s: +15.7k,
                +18.8k, +18.8k Strength/s at gain 2250), so this sends at the cap and never faster. Position-free.
     SHOP     : walks to the Flipper stand and buys the best pole your Cash covers (a skip-ahead buy is accepted:
                Jade -> Storm in one go; a pole's Strength is the treadmill multiplier, ~2x per step early),
                then to an Upgrade stand for Agility / Pen capacity / Value. Both are range-gated (refused at 42
                studs, taken at 11 and at 4). A treadmill TIER is the worst buy (+12.5% for 70M at tier 5) so it
                is bought only with a wide cash margin and never ahead of a pole.
     EGGS     : the nests are a pure function of NestConfig.layout (rarity per slot, position), so every stage is
                known without it being streamed. Walks to the best ticked rarity of an unlocked stage, EggGrab,
                walks home (the egg banks as a Tool the moment you cross the pen line). A direct EggGrab starts no
                guardian chase: the chase belongs to the game's own prompt handler, which never ran, so nothing
                ever sends Caught. Probed at stage 4 (walk 7s there, 6.5s back, Secured).
     RENDER   : optional. The game's client builds an egg model only within 600 studs of you; this builds and shows
                all 136 (34 stages x 4) through the game's own buildEgg, so the upper stages exist from the base.
     PLACE    : Place "Egg" at a free spot of your pen floor, from the belt (probed: HatchingEggs 0 -> 1).
     HATCH    : OpenEgg(id) the moment the egg's timer is up, from wherever you are (the "Growing eggs" panel's Open
                button; probed at z = -503 mid-steal-trip). Bare "Hatch" fired from the belt was ignored.
     EQUIP    : EquipBestPets whenever a pet sits unplaced.
     QUESTS   : Quest(id) for every finished quest, then 2x Strength boosts with the Tokens (Strength30 first).
     CLAIMS   : Daily, ClaimOffline (never the 4x, that is Robux).
     REBIRTH  : when Level covers Progression.requiredLevel. Resets Strength and Level; keeps poles, cash, pets.
     RANGERS  : builds camps with Dust, collects finished queues.

     Probed and dead (do not re-probe):
       EggGrab from home, 560 studs away          false: the grab is range-gated
       Flipper / Upgrade from the pen or 40 studs refused: they are range-gated to their stands
       Click above ~8.4/s                         credited the same as 8.4/s
       Hatch fired from the belt                  ignored
     Not wired (Robux): InstantHatch, GrowAll, SkipRebirth, Offline4x, Robux twins of upgrades, PortableTreadmill.
     Not wired (not asked): trails, group claim, codes, the Magnet upgrade (pickup reach, no use here).
     Movement: walks by default (Humanoid:MoveTo at the game's own speed, ~75 studs/s). The optional "Teleport to eggs"
                toggle hops out (830 studs held, no egg in hand) and glides the carried egg home at 140 studs/s: a hop
                of 207+ studs with the egg in hand is answered with EggEvent Dropped, 92 held. Dossier rates teleports
                KICK-WEIGHTED; user said yes to the test 2026-10-18, nothing above 830 studs was tried.
     Egg stages above 24 sit on a second trail (x 250 -> 2300) the walk does not know the route to: EGG_STAGE_CEIL.
                Teleport lifts it (a hop needs no route). PlaceVersion 580 (2026-10-28): 57 stages, rarities up to
                Exalted; after a hop EggGrab says false for a few seconds (0.35s, 2.4s) and true at ~6s, so a teleport
                trip retries for GRAB_TP_WAIT. Live: 8 of 8 Empyrean/Primordial eggs banked from stages 38-47, 11-31s a trip.

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().hikeEggsStop() ]]

-- config ---------------------------------------------------------------------
local CLICK_GAP = 0.12 -- seconds between Click sends; the server credits ~8.4/s, so 0.12 sits just above the cap
local HOME_BEAT = 0.5 -- the train loop's beat
local BELT_TOL = 1.2 -- studs from the belt centre that counts as standing on it
local BELT_WAIT = 2.5 -- after arriving, ActiveTreadmill must be 1 inside this or the belt is re-walked
local SHOP_EVERY = 6 -- the shop loop's beat; a trip only happens when something is affordable
local SHOP_BACKOFF = 45 -- an item the server did not take is not retried for this long
local STAND_TOL = 4 -- studs from a stand before firing at it (flipper bought at 11, upgrades at 4)
local TIER_MARGIN = 3 -- a treadmill tier is bought only with this many times its price in Cash
local EGG_STAGE_CEIL = 24 -- stages 25+ are on the second trail; the walk does not know that route
local EGG_BACKLOG = 2 -- no new trip while this many egg Tools wait unplaced in the bag
local WALK_CAP = 60 -- one walk leg gives up after this long
local STUCK_AFTER = 4 -- no progress for this long on a walk leg = stuck, the leg ends
local GRAB_DWELL = 0.35 -- after SwimStage matches, before EggGrab. The server reads where it thinks we are; raise if grabs say false
local GRAB_TRIES = 3
local GRAB_GAP = 0.4
local GRAB_TP_WAIT = 8 -- after a hop the server refuses EggGrab for a few seconds (false at 0.35s and 2.4s, true at ~6s; v580)
local BANK_WAIT = 4 -- after reaching the belt, CarryRarity must clear inside this
local EGG_BENCH = 25 -- an egg the server refused sits out this long
local PLACE_EVERY = 0.7
local PLACE_CONFIRM = 1.6 -- the held egg must leave the hand inside this
local PLACE_BACKOFF = 10
local PLACE_RANGE = 90 -- Place only while this close to the pen centre (probed fine from the belt, ~35 studs)
local SPOT_STEP = 9 -- studs between candidate egg spots on the pen floor
local SPOT_CLEAR = 8 -- no other placed thing within this of a new egg
local SPOT_INSET = 8
local HATCH_EVERY = 1
local HATCH_CONFIRM = 3 -- the egg must leave Hatching inside this after OpenEgg, else it sits out HATCH_BACKOFF
local HATCH_BACKOFF = 4 -- the first OpenEgg after the client's clock said Ready was refused once; the retry takes
local EQUIP_EVERY = 6 -- a server equip cooldown is longer than the toast says in other games; one gate for all
local QUEST_EVERY = 20
local DAILY_EVERY = 300
local REBIRTH_EVERY = 5
local REBIRTH_BACKOFF = 30
local RANGER_EVERY = 90
local RANGER_NEAR = 5
local WATCHDOG = 40

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().hikeEggsStop then
	getgenv().hikeEggsStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[hike]", ...)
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
assert(fmt(25000) == "25K" and fmt(1500) == "1.5K" and fmt(260e9) == "260B" and fmt(100) == "100", "fmt")

-- game -----------------------------------------------------------------------
local SA = ReplicatedStorage:WaitForChild("SwimAdventure", 15)
if not SA then
	warn("[hike] ReplicatedStorage.SwimAdventure not found: wrong game?")
	return
end
local okMods, Config, NestConfig, StateStream, StageLadder, QuestConfig, Progression, RangerConfig, TreadmillConfig = pcall(function()
	return require(SA.Config),
		require(SA.NestConfig),
		require(SA.StateStream),
		require(SA.StageLadder),
		require(SA.QuestConfig),
		require(SA.Progression),
		require(SA.RangerConfig),
		require(SA.TreadmillConfig)
end)
if not okMods then
	warn("[hike] the game's modules did not load:", Config)
	return
end
local Remotes = SA:WaitForChild("Remotes")
local Action, ClickRemote, EggGrab = Remotes.Action, Remotes.Click, Remotes.EggGrab
local NestEggs = SA:FindFirstChild("NestEggs")

local function state()
	return StateStream.Current()
end

local function now()
	return workspace:GetServerTimeNow()
end

local RANK = {}
for i, name in ipairs(Config.RarityNames) do
	RANK[name] = i
end

local conns = {} -- every connection the script holds; disconnected in stopAll
local stats = { clicks = 0, stolen = 0, lost = 0, placed = 0, hatched = 0, poles = 0, ups = 0, quests = 0, boosts = 0, rebirths = 0, camps = 0 }

-- breadcrumbs: every loop marks its step, a watchdog names the one that stopped moving
local marks = {}
local function step(loop, what)
	marks[loop] = { what, os.clock() }
end

-- loops ----------------------------------------------------------------------
-- One generation counter per toggle: off-then-on inside one interval must not leave the old thread alive.
local loops = {}
local waiting = {} -- see errand(): loops that have work and no body yet
local function makeLoop(name, every, pass)
	local L = { on = false, gen = 0 }
	function L.set(onNow)
		L.on = onNow
		L.gen += 1
		if not onNow then
			marks[name] = nil
			waiting[name] = nil -- a switched-off loop must not hold the steal loop back
			return
		end
		local mine = L.gen
		task.spawn(function()
			while L.on and L.gen == mine do
				step(name, "pass")
				local okPass, err = pcall(pass, function()
					return L.on and L.gen == mine
				end)
				if not okPass then
					warn("[hike]", name, "pass threw:", err)
				end
				marks[name] = nil -- idle between passes: the watchdog only names a pass that is still running
				task.wait(every)
			end
		end)
	end
	loops[name] = L
	return L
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
		warn("[hike] claimed body threw:", err)
	end
	return true
end

-- An errand that has work but finds the body taken registers here, and the steal loop starts no new trip while
-- anyone waits: otherwise a loop that retries every 0.4s re-claims the body before a 6s or 90s beat ever sees it free.
local function errand(name, fn)
	if claim(function()
		waiting[name] = nil
		fn()
	end) then
		return true
	end
	waiting[name] = true
	return false
end

local function hum()
	local char = player.Character
	return char and char:FindFirstChildOfClass("Humanoid")
end

local function root()
	local char = player.Character
	return char and char:FindFirstChild("HumanoidRootPart")
end

local function alive()
	local h, r = hum(), root()
	return h ~= nil and r ~= nil and h.Health > 0
end

local function flat(a, b)
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

-- Walk to a point (horizontal tolerance). Re-issues MoveTo on a beat because MoveTo gives up after ~8s,
-- ends when stopped(), after maxS, or when the horizontal distance stops shrinking for STUCK_AFTER.
local function walkTo(pos, tol, maxS, stopped)
	local t0, bestAt, best = os.clock(), os.clock(), math.huge
	while os.clock() - t0 < (maxS or WALK_CAP) do
		if stopped and stopped() then
			return false, "stopped"
		end
		local r, h = root(), hum()
		if not (r and h and h.Health > 0) then
			return false, "dead"
		end
		local d = flat(r.Position, pos)
		if d <= tol then
			return true, d
		end
		if d < best - 1 then
			best, bestAt = d, os.clock()
		elseif os.clock() - bestAt > STUCK_AFTER then
			return false, "stuck"
		end
		h:MoveTo(pos)
		task.wait(0.1)
	end
	return false, "timeout"
end

-- Hub legs go through PathfindingService (the stands and fences block a straight line: a walk from the Upgrade
-- stand at (83, 549) to the trail stuck there); the trail itself is open, so the long legs stay straight.
local PathfindingService = game:GetService("PathfindingService")
local function pathTo(pos, tol, maxS, stopped)
	local r = root()
	if not r then
		return false, "dead"
	end
	local path = PathfindingService:CreatePath({ AgentRadius = 2.5, AgentHeight = 5, AgentCanJump = true })
	local okC = pcall(function()
		path:ComputeAsync(r.Position, pos)
	end)
	if not okC or path.Status ~= Enum.PathStatus.Success then
		first("path-fallback", tostring(okC), tostring(path.Status))
		return walkTo(pos, tol, maxS, stopped)
	end
	local t0 = os.clock()
	for _, wp in ipairs(path:GetWaypoints()) do
		if os.clock() - t0 > (maxS or WALK_CAP) then
			return false, "timeout"
		end
		local h = hum()
		if h and wp.Action == Enum.PathWaypointAction.Jump then
			h.Jump = true
		end
		local okW, why = walkTo(wp.Position, 3, 6, stopped)
		if not okW and why ~= "timeout" then
			return false, why
		end
	end
	return walkTo(pos, tol, 6, stopped)
end

local HUB_EDGE_Z = 515 -- the hub (pen, stands, belt) is south of this; the trail runs north from its gate at x ~ 0
local HUB_GATE = Vector3.new(0, 19, 525)
local function navTo(pos, tol, maxS, stopped)
	local r = root()
	if not r then
		return false, "dead"
	end
	local fromHub, toHub = r.Position.Z > HUB_EDGE_Z, pos.Z > HUB_EDGE_Z
	if fromHub and toHub then
		return pathTo(pos, tol, maxS, stopped)
	elseif fromHub then
		local okG, why = pathTo(HUB_GATE, 4, 25, stopped)
		if not okG then
			return false, why
		end
	elseif toHub then
		local okG, why = walkTo(HUB_GATE, 6, maxS, stopped)
		if not okG then
			return false, why
		end
		return pathTo(pos, tol, 25, stopped)
	end
	return walkTo(pos, tol, maxS, stopped)
end

-- InvokeServer has no timeout; give up on a clock instead of parking the pass.
local function callTimed(fn, secs)
	local done, a, b = false, nil, nil
	task.spawn(function()
		local okCall, x, y = pcall(fn)
		if okCall then
			a, b = x, y
		end
		done = true
	end)
	local t0 = os.clock()
	while not done and os.clock() - t0 < secs do
		task.wait(0.05)
	end
	return done, a, b
end

-- world ----------------------------------------------------------------------
local function penModel()
	local pens = workspace:FindFirstChild("SwimWorld") and workspace.SwimWorld:FindFirstChild("Pens")
	local name = player:GetAttribute("Pen")
	return pens and name and pens:FindFirstChild(name)
end

local beltCache
local function beltPos()
	if beltCache and beltCache.Parent then
		return beltCache.Position + Vector3.new(0, 1.5, 0)
	end
	local pen = penModel()
	local tm = pen and pen:FindFirstChild("Treadmill")
	local belt = tm and tm:FindFirstChild("MovingBelt")
	beltCache = belt
	return belt and belt.Position + Vector3.new(0, 1.5, 0)
end

local function penCenter()
	local pen = penModel()
	return pen and pen:GetAttribute("Center"), pen and pen:GetAttribute("Size")
end

local function shopPos()
	local sw = workspace:FindFirstChild("SwimWorld")
	local part = sw and sw:FindFirstChild("FlipperShop")
	return part and part.Position
end

local function nearestStand(prefix)
	local r = root()
	if not r then
		return nil
	end
	local best, bd
	for _, m in ipairs(workspace:GetChildren()) do
		if m:IsA("Model") and m.Name:sub(1, #prefix) == prefix then
			local d = flat(m:GetPivot().Position, r.Position)
			if not bd or d < bd then
				best, bd = m, d
			end
		end
	end
	return best and best:GetPivot().Position
end

local function goHome(stopped)
	local b = beltPos()
	if not b then
		return false
	end
	return navTo(b, BELT_TOL, WALK_CAP, stopped)
end

-- train + click ----------------------------------------------------------------
makeLoop("train", HOME_BEAT, function(on)
	if busy or not alive() then
		return
	end
	local b = beltPos()
	if not b then
		first("no-belt", player:GetAttribute("Pen"))
		return
	end
	local r = root()
	if (player:GetAttribute("ActiveTreadmill") or 0) > 0 and flat(r.Position, b) < 4 then
		say("on the belt")
		return
	end
	claim(function()
		step("train", "to belt")
		say("walking to the belt")
		goHome(function()
			return not on()
		end)
		local t0 = os.clock()
		while on() and os.clock() - t0 < BELT_WAIT and (player:GetAttribute("ActiveTreadmill") or 0) == 0 do
			task.wait(0.1)
		end
		if (player:GetAttribute("ActiveTreadmill") or 0) > 0 then
			first("belt-active", flat(r.Position, b))
		else
			first("belt-not-active", root() and root().Position)
		end
	end)
end)

makeLoop("click", CLICK_GAP, function()
	if alive() then
		ClickRemote:FireServer()
		stats.clicks += 1
	end
end)

-- shop -----------------------------------------------------------------------
local bench = {} -- key -> clock until which it is not retried
local function benched(key)
	return (bench[key] or 0) > os.clock()
end

local function poleStrength(id)
	for _, f in ipairs(Config.Flippers) do
		if f.Id == id then
			return f.Strength
		end
	end
	return 0
end

local function bestPole(st)
	local have = poleStrength(st.Flipper)
	local best
	for _, f in ipairs(Config.Flippers) do
		-- Acquisition rows (Daily / Store / Limited) are not for sale for Cash
		if not f.Acquisition and f.Price <= st.Cash and f.Strength > have and not benched("pole" .. f.Id) then
			if not best or f.Strength > best.Strength then
				best = f
			end
		end
	end
	return best
end

local UPGRADE_IDS = { "Agility", "PenCapacity", "Value" } -- Magnet (pickup reach) is not wired
local function upgradePlan(st)
	local out = {}
	for _, id in ipairs(UPGRADE_IDS) do
		local lvl = (st.Upgrades or {})[id] or 0
		local okMax, max = pcall(Config.upgradeMax, id)
		local okCost, cost = pcall(Config.upgradeCost, id, lvl)
		if okMax and okCost and lvl < max and cost <= st.Cash and not benched("up" .. id) then
			out[#out + 1] = id
		end
	end
	return out
end

local function tierPlan(st)
	local tier = player:GetAttribute("TreadmillTier") or 1
	local okP, price = pcall(TreadmillConfig.nextPrice, { TreadmillTier = tier })
	if okP and price and price * TIER_MARGIN <= st.Cash and not benched("tier") then
		return price
	end
	return nil
end

local function atStand(pos, on)
	local ok = navTo(pos, STAND_TOL, WALK_CAP, function()
		return not on()
	end)
	task.wait(0.15)
	return ok
end

makeLoop("shop", SHOP_EVERY, function(on)
	local st = state()
	if not st or not alive() then
		return
	end
	local pole = bestPole(st)
	local ups = upgradePlan(st)
	local tier = tierPlan(st)
	if not (pole or #ups > 0 or tier) then
		waiting.shop = nil
		return
	end
	errand("shop", function()
		if pole then
			local sp = shopPos()
			if sp then
				step("shop", "to flippers " .. pole.Id)
				say("buying " .. pole.Name)
				if atStand(sp, on) then
					local before = state().Flipper
					Action:FireServer("Flipper", pole.Id)
					task.wait(0.8)
					if state().Flipper ~= before then
						stats.poles += 1
						first("pole", before, "->", state().Flipper, "cash", fmt(state().Cash))
					else
						bench["pole" .. pole.Id] = os.clock() + SHOP_BACKOFF
						first("pole-refused", pole.Id, pole.Price, st.Cash, pole.MinStage)
					end
				end
			end
		end
		if #ups > 0 and on() then
			local up = nearestStand("Upgrades")
			if up then
				step("shop", "to upgrades")
				if atStand(up, on) then
					for _, id in ipairs(ups) do
						if not on() then
							break
						end
						local before = (state().Upgrades or {})[id] or 0
						Action:FireServer("Upgrade", id)
						task.wait(0.7)
						local after = (state().Upgrades or {})[id] or 0
						if after > before then
							stats.ups += 1
							first("upgrade-" .. id, before, "->", after)
						else
							bench["up" .. id] = os.clock() + SHOP_BACKOFF
							first("upgrade-refused-" .. id, before, state().Cash)
						end
					end
				end
			end
		end
		if tier and on() then
			-- the sign is a few studs from the belt: bought from the belt (probed)
			goHome(function()
				return not on()
			end)
			local before = player:GetAttribute("TreadmillTier") or 1
			Action:FireServer("UpgradeTreadmill")
			task.wait(0.8)
			if (player:GetAttribute("TreadmillTier") or 1) > before then
				first("tier", before, "->", player:GetAttribute("TreadmillTier"), "price", fmt(tier))
			else
				bench["tier"] = os.clock() + SHOP_BACKOFF
				first("tier-refused", before, tier)
			end
		end
	end)
end)

-- eggs: plan -----------------------------------------------------------------
local specs = {}
do
	local okN, n = pcall(StageLadder.count)
	for s = 1, okN and n or 34 do
		local okS, sp = pcall(NestConfig.spec, s)
		specs[s] = okS and sp and sp.center and sp or false
	end
end

local layoutCache = { cycle = nil, eggs = {} }
local function nestEggs()
	local t = NestConfig.now()
	local cycle = NestConfig.cycleAt(t)
	if layoutCache.cycle ~= cycle then
		local eggs = {}
		for stage, sp in ipairs(specs) do
			if sp then
				local okL, lay = pcall(NestConfig.layout, Config.RarityNames, stage, cycle, sp)
				if okL then
					for _, e in ipairs(lay) do
						eggs[#eggs + 1] = e
					end
				end
			end
		end
		layoutCache.cycle, layoutCache.eggs = cycle, eggs
	end
	return layoutCache.eggs, cycle, NestConfig.live(t)
end

local function unlockedStage(level)
	local s = 0
	for i, lv in ipairs(Config.StageLevels) do
		if level >= lv then
			s = i
		end
	end
	return s
end
assert(unlockedStage(1) == 1 and unlockedStage(0) == 0 and unlockedStage(9) == 2, "unlockedStage")

local wantRarity = {} -- ticked rarity names (own copy; the dropdown's table is mutated in place)
local maxStageBox = 0 -- 0 = auto (every unlocked stage up to the ceiling)
local tpEggs = false -- the Teleport toggle; a hop needs no route, so it lifts EGG_STAGE_CEIL

local function weakestPlacedRank(st)
	local w
	for _, p in ipairs(st.Pets or {}) do
		if p.Placed and p.Rarity then
			local r = RANK[p.Rarity] or 0
			w = w and math.min(w, r) or r
		end
	end
	return w
end

local function penFull(st)
	local n = 0
	for _, p in ipairs(st.Pets or {}) do
		if p.Placed then
			n += 1
		end
	end
	return n >= (st.PenCapacity or 10)
end

local function eggTools()
	local out = {}
	local function scan(c)
		for _, t in ipairs(c and c:GetChildren() or {}) do
			if t:IsA("Tool") and t:GetAttribute("Kind") == "Egg" then
				out[#out + 1] = t
			end
		end
	end
	scan(player.Character)
	scan(player:FindFirstChildOfClass("Backpack"))
	table.sort(out, function(a, b)
		return (RANK[a:GetAttribute("Rarity")] or 0) > (RANK[b:GetAttribute("Rarity")] or 0)
	end)
	return out
end

local STAGE_RETRY_LEVELS = 15 -- a refused stage is tried again after this many Levels, or after a rebirth
local stageParked -- { stage, rb, level } of the lowest stage the server refused
local function stageIsParked(stage, st)
	local p = stageParked
	if not p then
		return false
	end
	if (st.Rebirths or 0) ~= p.rb or (st.Level or 0) >= p.level + STAGE_RETRY_LEVELS then
		stageParked = nil
		return false
	end
	return stage >= p.stage
end

-- Best egg: the highest ticked rarity of an unlocked, live, untaken egg, nearest stage on a tie.
local function pickEgg(st)
	local eggs, cycle, live = nestEggs()
	if not live then
		return nil, "nests reset"
	end
	local ceil = maxStageBox > 0 and maxStageBox or math.huge
	local maxStage = math.min(unlockedStage(st.Level or 1), tpEggs and math.huge or EGG_STAGE_CEIL, ceil)
	local floorRank = penFull(st) and (weakestPlacedRank(st) or 0) or 0
	local best
	for _, e in ipairs(eggs) do
		-- a storm egg carries a _Bonus rarity above the layout's; _Taken is the boolean true (probed, not the cycle)
		local bonus = NestEggs and NestEggs:GetAttribute(e.id .. "_Bonus")
		local rarity = bonus and (RANK[bonus] or 0) > (RANK[e.rarity] or 0) and bonus or e.rarity
		local rk = RANK[rarity] or 0
		local taken = NestEggs and NestEggs:GetAttribute(e.id .. "_Taken") == true
		if e.stage <= maxStage and not stageIsParked(e.stage, st) and wantRarity[rarity] and rk > floorRank and not taken and not benched("egg" .. e.id .. "@" .. cycle) then
			if not best or rk > best.rk or (rk == best.rk and e.stage < best.e.stage) then
				best = { e = e, rk = rk, rarity = rarity }
			end
		end
	end
	return best and best.e, maxStage, best and best.rarity
end

-- eggs: teleport legs ----------------------------------------------------------
-- Probed 2026-10-18 on request: with no egg in hand a CFrame hop of 830 studs is kept (stage 7, 5 of 5 trips clean at
-- 92 / 207 / 314 / 430 / 700 / 830). A hop of 207+ studs WITH an egg in hand is answered with EggEvent "Dropped" (the egg
-- goes back to the nest), 92 held. A smooth glide of the carried egg at 100 and 140 studs/s banks (Config.HikeMaxSpeed
-- is 153), 6 of 6. So: one hop out, a 140 studs/s glide home. Stage 7 takes ~9s instead of ~22s on foot.
local TP_HOP_MAX = 800 -- studs per hop out (830 held); longer legs are cut into hops this long
local TP_HOP_GAP = 0.35 -- after a hop, the position must still be there (a pull-back shows inside this)
local TP_REVERT = 15 -- studs off the written spot after the gap = the hop was undone
local TP_CARRY_SPEED = 140 -- studs/s of the carried-egg glide; backs off x0.85 on every Dropped, floor is walking speed
local TP_CARRY_MIN = 80
local tpHopMax, tpCarry = TP_HOP_MAX, TP_CARRY_SPEED
local lastEggEvent = { nil, 0 } -- kind, clock of the last EggEvent the server sent
table.insert(conns, Remotes.EggEvent.OnClientEvent:Connect(function(kind)
	lastEggEvent = { kind, os.clock() }
end))

local function hopTo(pos, stopped)
	local r = root()
	if not r then
		return false, "dead"
	end
	local start = r.Position
	local n = math.max(1, math.ceil(flat(start, pos) / tpHopMax))
	for i = 1, n do
		if stopped and stopped() then
			return false, "stopped"
		end
		local r2 = root()
		if not r2 then
			return false, "dead"
		end
		-- a middle hop lands 40 studs up (the ground under a straight line from the hub to a high stage is not
		-- the line), the last one exactly on the egg; the revert check is horizontal because the body falls after a hop
		local p = start:Lerp(pos, i / n) + Vector3.new(0, i < n and 40 or 3, 0)
		r2.CFrame = CFrame.new(p) * (r2.CFrame - r2.CFrame.Position)
		r2.AssemblyLinearVelocity = Vector3.zero
		task.wait(TP_HOP_GAP)
		r2 = root()
		if not r2 or flat(r2.Position, p) > TP_REVERT then
			tpHopMax = math.max(60, tpHopMax * 0.6)
			first("hop-reverted", i, "of", n, "hop max now", tpHopMax)
			return false, "reverted"
		end
	end
	return true
end

-- back to the belt without an egg: hops, then a settle on the belt (the train loop would walk it, 40s from stage 16)
local function tpHome()
	local b = beltPos()
	if tpEggs and b then
		hopTo(b)
	end
end

-- Keeps the character jumping while an egg is carried home (asked for by the user). Visual with a glide, which writes
-- the position itself; on a walk it is the real jump input.
local jumpHome = true
local function jumpWhile(active)
	task.spawn(function()
		while active() do
			local h = hum()
			if h then
				h:ChangeState(Enum.HumanoidStateType.Jumping)
			end
			task.wait(0.35)
		end
	end)
end

-- a smooth per-Heartbeat glide: the server sees a continuous speed under its cap instead of one big jump
local function glideTo(pos, speed, maxS)
	local t0, last, pulled = os.clock(), nil, 0
	while os.clock() - t0 < maxS do
		local dt = RunService.Heartbeat:Wait()
		local r = root()
		if not r then
			return false, "dead"
		end
		local cur = r.Position
		if last then
			pulled = (cur - last).Magnitude > 10 and pulled + 1 or 0
			if pulled >= 3 then
				return false, "pulled"
			end
		end
		local d = pos - cur
		if d.Magnitude < 4 then
			return true
		end
		local nxt = cur + d.Unit * math.min(d.Magnitude, speed * dt)
		r.CFrame = CFrame.new(nxt) * (r.CFrame - r.CFrame.Position)
		r.AssemblyLinearVelocity = Vector3.zero
		last = nxt
	end
	return false, "timeout"
end

-- eggs: steal ------------------------------------------------------------------
local carrying = function()
	return player:GetAttribute("CarryRarity") ~= nil
end

makeLoop("steal", 0.4, function(on)
	local st = state()
	if busy or next(waiting) ~= nil or not st or not alive() then
		return
	end
	-- the backlog only waits for Auto place to drain it; with place off the bag is where the eggs are meant to go
	if loops.place.on and #eggTools() >= EGG_BACKLOG then
		say("waiting for " .. #eggTools() .. " eggs to be placed")
		return
	end
	local e, info, rarity = pickEgg(st)
	if not e then
		if type(info) == "number" and not busy then
			say("no ticked egg at stages <= " .. info)
		end
		return -- the 10s blackout between nest cycles also lands here: nothing to say
	end
	claim(function()
		local cycle = layoutCache.cycle
		local key = "egg" .. e.id .. "@" .. cycle
		step("steal", "walk " .. e.id)
		say(("egg %s %s (stage %d)"):format(e.id, rarity, e.stage))
		local t0 = os.clock()
		local okW, why
		if tpEggs then
			-- a revert shrinks tpHopMax, so the next try from where we were left uses shorter hops
			for _ = 1, 3 do
				okW, why = hopTo(e.pos, function()
					return not on()
				end)
				if why ~= "reverted" then
					break
				end
			end
			if not okW and why == "reverted" then
				okW, why = navTo(e.pos, 4, WALK_CAP, function()
					return not on()
				end) -- the walk takes over from wherever the hop left us
			end
		else
			okW, why = navTo(e.pos, 4, WALK_CAP, function()
				return not on()
			end)
		end
		if not okW then
			if why ~= "stopped" then
				bench[key] = os.clock() + EGG_BENCH
				first("walk-failed", e.id, why, root() and root().Position)
			end
			return
		end
		local tWalk = os.clock() - t0
		local d0 = os.clock()
		while on() and os.clock() - d0 < 1.5 and player:GetAttribute("SwimStage") ~= e.stage do
			task.wait(0.05)
		end
		first("stage-dwell", e.id, "SwimStage", player:GetAttribute("SwimStage"), "wanted", e.stage, os.clock() - d0)
		task.wait(GRAB_DWELL)
		step("steal", "grab " .. e.id)
		local got = false
		local g0, try = os.clock(), 0
		while try < GRAB_TRIES or (tpEggs and os.clock() - g0 < GRAB_TP_WAIT) do
			try += 1
			if not on() then
				return
			end
			local done, reply = callTimed(function()
				return EggGrab:InvokeServer(e.id)
			end, 3)
			if carrying() then
				got = true
				first("grab", e.id, rarity, "try", try, "reply", reply, "walk", ("%.1fs"):format(tWalk))
				break
			end
			first("grab-no", e.id, "try", try, "done", done, "reply", reply, "stage", player:GetAttribute("SwimStage"))
			task.wait(GRAB_GAP)
		end
		if not got then
			bench[key] = os.clock() + EGG_BENCH
			stats.lost += 1
			-- the server refuses a stage you are not allowed into (stage 18 at Level 216, stage 16 taken): park it
			-- and everything above it until the Level has grown or a rebirth happened
			if not (NestEggs and NestEggs:GetAttribute(e.id .. "_Taken") == true) then -- not just beaten to it
				stageParked = { stage = e.stage, rb = st.Rebirths or 0, level = st.Level or 0 }
				log(("stage %d refused (level %d): parked until level %d or a rebirth"):format(e.stage, st.Level or 0, (st.Level or 0) + STAGE_RETRY_LEVELS))
			end
			tpHome()
			return
		end
		step("steal", "home " .. e.id)
		if jumpHome then
			jumpWhile(carrying)
		end
		local b = beltPos()
		if tpEggs and b then
			local okG, whyG = glideTo(b, tpCarry, WALK_CAP)
			if not okG then
				first("glide-failed", e.id, whyG, "speed", tpCarry)
				goHome(function()
					return false
				end)
			end
		else
			goHome(function()
				return false -- an egg in hand is carried home even if the toggle goes off
			end)
		end
		local b0 = os.clock()
		while carrying() and os.clock() - b0 < BANK_WAIT do
			task.wait(0.1)
		end
		if carrying() then
			stats.lost += 1
			first("bank-failed", e.id, root() and root().Position)
		elseif lastEggEvent[1] == "Dropped" and os.clock() - lastEggEvent[2] < BANK_WAIT + 3 then
			stats.lost += 1
			if tpEggs then
				tpCarry = math.max(TP_CARRY_MIN, tpCarry * 0.85)
			end
			log(("dropped %s on the way home (carry glide now %d studs/s)"):format(e.id, tpCarry))
		else
			stats.stolen += 1
			log(("banked %s %s stage %d: %.1fs out, %.1fs total%s"):format(e.id, rarity, e.stage, tWalk, os.clock() - t0, tpEggs and " (teleport)" or ""))
		end
	end)
end)

-- eggs: render all -------------------------------------------------------------
-- The game's own client builds and shows an egg model only within 600 studs of you (SwimNestsClient, a local cull,
-- not Roblox streaming), so from the base nothing above stage ~2 exists as an Instance. Its records are tables of
-- ours to reach through getgc: build the far ones with the game's own buildEgg and park them in LocalNests.Eggs.
-- Each record's `shown` is set to false: the game re-parents a model only when its idea of "shown" changes, so a
-- shown = true record is culled again within 0.1s (probed: 25 left of 136), a false one holds (134).
local RENDER_BUILDS = 6 -- buildEgg calls per pass; the game itself allows 2 per tick
local nestRecs, nestBuild
local function nestRecords()
	if nestRecs then
		return nestRecs, nestBuild
	end
	if not getgc then
		return nil
	end
	-- the records first: a getgc(false) call earlier in the same chunk made the getgc(true) scan come back empty (probed)
	local recs = {}
	for _, t in ipairs(getgc(true)) do
		if type(t) == "table" and type(rawget(t, "id")) == "string" and rawget(t, "id"):match("^Egg_%d+_%d+$") then
			recs[#recs + 1] = t
		end
	end
	local build
	for _, f in ipairs(getgc()) do
		if type(f) == "function" and islclosure and islclosure(f) then
			local okI, info = pcall(debug.getinfo, f)
			if okI and info.name == "buildEgg" and tostring(info.source):find("SwimNestsClient") then
				build = f
				break
			end
		end
	end
	if #recs > 0 and build then
		nestRecs, nestBuild = recs, build
	end
	return nestRecs, nestBuild
end

makeLoop("render", 0.5, function()
	local recs, build = nestRecords()
	if not recs then
		first("render-unavailable", getgc ~= nil)
		return
	end
	local nests = workspace:FindFirstChild("LocalNests")
	local folder = nests and nests:FindFirstChild("Eggs")
	if not folder or not NestEggs or not NestConfig.live(NestConfig.now()) then
		return -- the 10s blackout between cycles: the game hides every egg itself
	end
	local builds = 0
	for _, r in ipairs(recs) do
		local taken = NestEggs:GetAttribute(r.takenKey) == true
		if not r.kind then
			r.kind = NestEggs:GetAttribute(r.speciesKey) or r.rarity
		end
		if r.kind and r.built ~= r.kind and builds < RENDER_BUILDS and not taken then
			builds += 1
			local okB, err = pcall(build, r)
			if not okB then
				first("render-build-failed", r.id, err)
			end
		end
		local model = r.model
		if model then
			local want = not taken and folder or nil
			if model.Parent ~= want then
				model.Parent = want
			end
			r.shown = false
		end
	end
	first("render", #recs, "eggs, now", #folder:GetChildren(), "in LocalNests.Eggs")
end)

-- eggs: place ------------------------------------------------------------------
local function spotFor(st)
	local c, size = penCenter()
	if not c or not size then
		return nil
	end
	local halfX, halfZ = size.X / 2 - SPOT_INSET, size.Z / 2 - SPOT_INSET
	local taken = {}
	for _, p in ipairs(st.Pets or {}) do
		if p.Placed and p.Pos then
			taken[#taken + 1] = Vector2.new(p.Pos.X, p.Pos.Z)
		end
	end
	local fallback
	local x = -halfX
	while x <= halfX do
		local z = -halfZ
		while z <= halfZ do
			local v = Vector2.new(x, z)
			fallback = fallback or v
			local free = true
			for _, t in ipairs(taken) do
				if (t - v).Magnitude < SPOT_CLEAR then
					free = false
					break
				end
			end
			if free then
				return Vector3.new(c.X + x, c.Y, c.Z + z)
			end
			z += SPOT_STEP
		end
		x += SPOT_STEP
	end
	return fallback and Vector3.new(c.X + fallback.X, c.Y, c.Z + fallback.Y)
end

makeLoop("place", PLACE_EVERY, function(on)
	local st = state()
	local tools = eggTools()
	if not st or #tools == 0 or not alive() or benched("place") then
		return
	end
	local c = penCenter()
	local r = root()
	if not c or not r or flat(r.Position, c) > PLACE_RANGE then
		return -- mid-trip: the egg waits in the bag until we are home
	end
	local tool = tools[1]
	local spot = spotFor(st)
	if not spot then
		return
	end
	step("place", "equip " .. tool.Name)
	local h = hum()
	if tool.Parent ~= player.Character then
		pcall(function()
			h:EquipTool(tool)
		end)
		task.wait(0.4)
	end
	step("place", "fire")
	Action:FireServer("Place", "Egg", spot)
	local t0 = os.clock()
	while os.clock() - t0 < PLACE_CONFIRM and tool.Parent ~= nil and (tool.Parent == player.Character or tool.Parent == player:FindFirstChildOfClass("Backpack")) do
		task.wait(0.1)
	end
	if tool.Parent == nil or (tool.Parent ~= player.Character and tool.Parent ~= player:FindFirstChildOfClass("Backpack")) then
		stats.placed += 1
		first("placed", tool.Name, "spot", spot)
	else
		bench["place"] = os.clock() + PLACE_BACKOFF
		first("place-refused", tool.Name, "spot", spot, "pets placed", (function()
			local n = 0
			for _, p in ipairs(st.Pets or {}) do
				if p.Placed then
					n += 1
				end
			end
			return n
		end)(), "cap", st.PenCapacity)
		say("place refused (pen full?)")
	end
end)

-- eggs: hatch ------------------------------------------------------------------
-- The Growing eggs panel's Open button sends OpenEgg(id): position-free (probed at z = -503 mid-trip, the egg
-- hatched). No walking, no body claim. The game spaces its own sends 0.2s apart, so does this.
makeLoop("hatch", HATCH_EVERY, function(on)
	local st = state()
	if not st then
		return
	end
	for _, p in ipairs(st.Pets or {}) do
		if not on() then
			return
		end
		if p.Hatching and not p.Opening and (p.Ready or (p.HatchAt and p.HatchAt <= now())) and not benched("hatch" .. p.Id) then
			step("hatch", "OpenEgg " .. p.Id)
			Action:FireServer("OpenEgg", p.Id)
			local t0 = os.clock()
			local gone = false
			while os.clock() - t0 < HATCH_CONFIRM and not gone do
				task.wait(0.2)
				gone = true
				for _, q in ipairs(state().Pets or {}) do
					if q.Id == p.Id and q.Hatching then
						gone = false
					end
				end
			end
			if gone then
				stats.hatched += 1
				first("hatched", p.Id, p.Species or p.EggSpecies)
			else
				bench["hatch" .. p.Id] = os.clock() + HATCH_BACKOFF
				first("hatch-refused", p.Id, p.EggSpecies, "ready", p.Ready)
			end
		end
	end
end)

-- pets: equip best -------------------------------------------------------------
local lastEquip = 0
makeLoop("equip", 2, function()
	local st = state()
	if not st or os.clock() - lastEquip < EQUIP_EVERY then
		return
	end
	local unplaced = 0
	for _, p in ipairs(st.Pets or {}) do
		if not p.Placed and not p.Hatching and p.Species then
			unplaced += 1
		end
	end
	if unplaced == 0 then
		return
	end
	lastEquip = os.clock()
	step("equip", "EquipBestPets")
	Action:FireServer("EquipBestPets")
	first("equip", "unplaced", unplaced)
end)

-- quests, boosts, claims -------------------------------------------------------
local lastDaily = 0
makeLoop("quests", QUEST_EVERY, function()
	local st = state()
	if not st then
		return
	end
	local qs = st.QuestState or {}
	for _, q in ipairs(QuestConfig.Quests) do
		local bucket = qs[q.Period]
		if bucket and (bucket.Counts or {})[q.Kind] and bucket.Counts[q.Kind] >= q.Goal and not (bucket.Claimed or {})[q.Id] and not benched("q" .. q.Id) then
			step("quests", "claim " .. q.Id)
			Action:FireServer("Quest", q.Id)
			task.wait(0.6)
			local nb = (state().QuestState or {})[q.Period]
			if nb and (nb.Claimed or {})[q.Id] then
				stats.quests += 1
				first("quest", q.Id, "tokens", state().Tokens)
			else
				bench["q" .. q.Id] = os.clock() + SHOP_BACKOFF
				first("quest-refused", q.Id, bucket.Counts[q.Kind], q.Goal)
			end
		end
	end
	st = state()
	local boost = (st.Boosts or {}).Strength
	local active = boost and boost.Until and boost.Until - now() > 20
	local tokens = st.Tokens or 0
	if not active and not benched("reward") then
		local pick = tokens >= QuestConfig.Rewards.Strength30.Cost and "Strength30" or (tokens >= QuestConfig.Rewards.Strength10.Cost and "Strength10")
		if pick then
			step("quests", "reward " .. pick)
			Action:FireServer("Reward", pick)
			task.wait(0.8)
			local after = (state().Boosts or {}).Strength
			if after and after.Until and after.Until - now() > 20 then
				stats.boosts += 1
				first("reward", pick, "tokens", tokens, "->", state().Tokens)
			else
				bench["reward"] = os.clock() + SHOP_BACKOFF
				first("reward-refused", pick, tokens)
			end
		end
	end
	st = state()
	if (st.OfflineStrength or 0) > 0 and not benched("offline") then
		Action:FireServer("ClaimOffline") -- never Offline4x: Robux
		bench["offline"] = os.clock() + 60
		first("offline", st.OfflineStrength)
	end
	if os.clock() - lastDaily > DAILY_EVERY then
		lastDaily = os.clock()
		local before = st.DailyClaims
		Action:FireServer("Daily")
		task.wait(0.8)
		first("daily", before, "->", state().DailyClaims)
	end
end)

-- rebirth ----------------------------------------------------------------------
makeLoop("rebirth", REBIRTH_EVERY, function()
	local st = state()
	if not st or benched("rebirth") then
		return
	end
	local okR, req = pcall(Progression.requiredLevel, st.Rebirths or 0)
	if not okR or (st.Level or 0) < req then
		return
	end
	step("rebirth", "Rebirth")
	local before = st.Rebirths or 0
	Action:FireServer("Rebirth") -- never SkipRebirth: Robux
	task.wait(1.5)
	if (state().Rebirths or 0) > before then
		stats.rebirths += 1
		first("rebirth", before, "->", state().Rebirths, "level", st.Level, "req", req)
	else
		bench["rebirth"] = os.clock() + REBIRTH_BACKOFF
		first("rebirth-refused", before, st.Level, req)
	end
end)

-- rangers ----------------------------------------------------------------------
makeLoop("rangers", RANGER_EVERY, function(on)
	local st = state()
	if not st or not st.Rangers or not st.Rangers.Unlocked or not alive() then
		return
	end
	local camps = workspace:FindFirstChild("MyRangerCamps")
	if not camps then
		return
	end
	local todo = {}
	local dust = st.RangerDust or st.Rangers.Dust or 0
	for i, slot in ipairs(st.Rangers.Slots or {}) do
		local cost = RangerConfig.BuildCosts[i] or math.huge
		if slot.Level == 0 and dust >= cost and not benched("camp" .. i) then
			todo[#todo + 1] = { i = i, verb = "RangerBuild" }
			dust -= cost
		elseif slot.Level > 0 and next(slot.Queue or {}) ~= nil and not benched("collect" .. i) then
			todo[#todo + 1] = { i = i, verb = "RangerCollect" }
		end
	end
	if #todo == 0 then
		waiting.rangers = nil
		return
	end
	errand("rangers", function()
		for _, job in ipairs(todo) do
			if not on() then
				return
			end
			local camp = camps:FindFirstChild("Camp" .. job.i)
			if camp then
				step("rangers", job.verb .. " " .. job.i)
				say(job.verb .. " " .. job.i)
				if navTo(camp:GetPivot().Position, RANGER_NEAR, WALK_CAP, function()
					return not on()
				end) then
					task.wait(0.2)
					local beforeDust = state().RangerDust
					local beforeLevel = (state().Rangers.Slots[job.i] or {}).Level
					Action:FireServer(job.verb, job.i)
					task.wait(0.8)
					local slotNow = state().Rangers.Slots[job.i] or {}
					if job.verb == "RangerBuild" and slotNow.Level ~= beforeLevel then
						stats.camps += 1
						first("camp-built", job.i, "dust", beforeDust, "->", state().RangerDust)
					elseif job.verb == "RangerCollect" and next(slotNow.Queue or {}) == nil then
						first("camp-collected", job.i)
					else
						bench[(job.verb == "RangerBuild" and "camp" or "collect") .. job.i] = os.clock() + 120
						first("camp-refused-" .. job.verb, job.i, "dust", beforeDust)
					end
				end
			end
		end
	end)
end)

-- watchdog -------------------------------------------------------------------
local watching = true
task.spawn(function()
	local lastStats = os.clock()
	while watching do
		task.wait(5)
		if os.clock() - lastStats > 60 then
			lastStats = os.clock()
			local parts = {}
			for k, v in pairs(stats) do
				parts[#parts + 1] = k .. "=" .. v
			end
			table.sort(parts)
			log("stats", table.concat(parts, " "))
		end
		for name, m in pairs(marks) do
			if loops[name] and loops[name].on and os.clock() - m[2] > WATCHDOG then
				warn(("[hike] %s stuck %ds at: %s"):format(name, os.clock() - m[2], m[1]))
				m[2] = os.clock()
			end
		end
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Hike for Eggs", statusBar = true })
if not Window then
	watching = false
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "mountain")
local Train = Tab:AddLeftGroupbox("Train", "dumbbell")
local Eggs = Tab:AddRightGroupbox("Eggs", "egg")
local Extra = Tab:AddLeftGroupbox("Claims", "gift")

local masters = {} -- every row the All toggle fans out to
local function toggle(box, idx, text, tip, loopName)
	local t = box:AddToggle(idx, {
		Text = text,
		Tooltip = tip,
		Default = false,
		Callback = function(state)
			loops[loopName].set(state)
		end,
	})
	masters[#masters + 1] = t
	return t
end

toggle(Train, "Train", "Stand on the treadmill", "Walks you onto your pen's belt and back after every errand. The server pays Strength only while you are on it", "train")
toggle(Train, "Click", "Auto click (~8/s)", "The Click remote at the rate the server credits. Adds about a third on top of the belt", "click")
toggle(Train, "Shop", "Auto buy poles + upgrades", "Walks to the Flipper stand and buys the best pole your Cash covers, then Agility / Pen capacity / Value at an Upgrade stand. A treadmill tier only with a wide Cash margin", "shop")
toggle(Train, "Rebirth", "Auto rebirth", "Rebirths as soon as your Level covers it. Resets Strength and Level, keeps poles, cash and pets. Level also gates which egg stages you can steal from", "rebirth")

toggle(Eggs, "Steal", "Auto steal eggs", "Walks to the best ticked rarity in an unlocked stage and carries it home. Long trips: the higher the stage, the further the walk", "steal")
Eggs:AddDropdown("Rarities", {
	Text = "偷取稀有度",
	Values = Config.RarityNames,
	Default = Config.RarityNames,
	Multi = true,
	Callback = function(picked)
		table.clear(wantRarity)
		for name in pairs(ticked(picked)) do
			wantRarity[name] = true
		end
	end,
})
for _, name in ipairs(Config.RarityNames) do
	wantRarity[name] = true -- Default does not fire the callback
end
Eggs:AddInput("MaxStage", {
	Text = "最高关卡（0=自动）",
	Default = "0",
	Numeric = true,
	Finished = true,
	Tooltip = "限制偷取沿轨迹走多远。0 = 从等级解锁的每个关卡偷（最多 24）",
	Callback = function(text)
		maxStageBox = math.max(0, math.floor(tonumber(text) or 0))
	end,
})
toggle(Eggs, "Render", "Render every nest egg", "The game only builds an egg within 600 studs of you, so from the base the upper stages are empty. This builds and shows all 34 stages (visual only: you still have to be close to take one). Not part of Everything", "render")
table.remove(masters)
Eggs:AddToggle("Teleport", {
	Text = "传送到蛋",
	Tooltip = "跳到蛋（每次最多 800 stud）并以约 140 stud/s 滑回家：关卡 7 约 9 秒而非步行约 22 秒。带着蛋大跳会让服务器掉落，所以滑行。踢人权重游戏：默认关闭",
	Default = false,
	Callback = function(state)
		tpEggs = state
	end,
})
Eggs:AddToggle("JumpHome", {
	Text = "回家时跳跃",
	Tooltip = "把偷来的蛋带回围栏时持续跳跃",
	Default = true,
	Callback = function(state)
		jumpHome = state
	end,
})
toggle(Eggs, "Place", "Auto place eggs", "Puts the egg in your hand on a free spot of your pen floor", "place")
toggle(Eggs, "Hatch", "Auto hatch", "Walks to a finished egg and presses its prompt", "hatch")
toggle(Eggs, "Equip", "Auto equip best pets", "EquipBestPets whenever a pet sits unplaced", "equip")
toggle(Eggs, "Rangers", "Auto rangers", "Builds camps with Dust and collects finished queues", "rangers")

toggle(Extra, "Quests", "Quests, boosts, daily, offline", "Claims finished quests, spends Tokens on 2x Strength boosts, claims Daily and Offline (never the 4x, that is Robux)", "quests")

local allGuard = false
Extra:AddToggle("All", {
	Text = "全部",
	Tooltip = "同时打开或关闭上方所有开关",
	Default = false,
	Callback = function(state)
		if allGuard then
			return
		end
		allGuard = true
		for _, t in ipairs(masters) do
			pcall(function()
				t:SetValue(state)
			end)
		end
		allGuard = false
	end,
})

local VirtualUser = game:GetService("VirtualUser")
table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

local nextStrip = 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	local t = os.clock()
	if t < nextStrip then
		return
	end
	nextStrip = t + 0.5
	local st = state()
	if not st then
		return
	end
	local placed = 0
	for _, p in ipairs(st.Pets or {}) do
		if p.Placed then
			placed += 1
		end
	end
	pcall(Window.SetStatus, Window, {
		{ "Cash", fmt(st.Cash) },
		{ "Str", fmt(st.Strength) },
		{ "Lvl", st.Level },
		{ "RB", st.Rebirths or 0 },
		{ "Pole", st.Flipper },
		{ "Pets", placed .. "/" .. (st.PenCapacity or 0) },
		{ "Eggs", stats.stolen .. "/" .. stats.placed .. "/" .. stats.hatched },
		{ "Now", note },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control; the master row would flip everything a second time on restore
Window:AddSettingsTab("HikeForEggs", { "All" })

-- close ----------------------------------------------------------------------
local function stopAll()
	for _, L in pairs(loops) do
		L.set(false)
	end
	for _, r in ipairs(nestRecs or {}) do
		r.shown = nil -- the game re-derives every egg's parent on its next tick
	end
	watching = false
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().hikeEggsStop = nil
end)

getgenv().hikeEggsStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().hikeEggsStop = nil
end
