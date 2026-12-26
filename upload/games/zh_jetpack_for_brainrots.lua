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

--[[ Island Farm -- tick some zones, loop them against the finish line

     ZONE      : multi-select over Workspace > Map > Islands (1-8, Frenzy), listed by
                 number with Frenzy last. Ticking only ticks -- TELEPORT goes to the
                 first one ticked, AUTO FARM visits them all.
     AUTO FARM : toggle. Cycles the ticked zones. At each one it TPs in, waits for
                 Brainrots to stream, and works the list BEST FIRST, carrying up to
                 the carry limit before it banks:

                     brainrot -> StealPrompt -> ... -> full -> bank -> next brainrot

                 PRIORITY_ZONE (Frenzy) goes first every cycle and REPEATS while it
                 keeps yielding, so an active event gets worked to empty before the
                 other zones get a turn. A whole rotation that finds nothing parks for
                 IDLE rather than bouncing between empty zones.

     Targets are whatever is in workspace.Brainrots with a StealPrompt inside and
     within RADIUS of the island pivot. That prompt check is also the zone filter for
     free: the base plots (0,0,0 and -2,0,0) hold brainrots with no StealPrompt, so
     they never make the list.

     A zone can only be read by STANDING IN IT, and there is no way around that. Two
     things hide it, and only one of them is beatable:

       - the client culls its own world. BrainrotsWorkspaceCuller moves brainrots more
         than ~15 zones (1500 studs) away OUT of workspace.Brainrots and into
         ReplicatedStorage.BrainrotsHidden, same folder names and pivots. Beatable:
         both roots get scanned, and the culler re-parents within half a second of
         arriving (PlayerZoneTracker polls position at 0.5s).
       - Roblox streaming withholds the Models themselves. The "<x>,<y>,<z>" folders
         always replicate -- no BaseParts in them -- so a zone you have never visited
         is an EMPTY folder, not a missing one, and reads exactly like a zone you
         picked clean. NOT beatable from here: it's the server's copy that's missing.

     That second one is why "score the zone before flying there" cannot work, however
     much it looks like it should.

     Ordering, both read off the billboard because that is the ONLY place this game puts
     either -- no attributes, no value objects. Income comes from the "$2.98B/s" label,
     rarity from its own label matched against the BrainrotsInfo ladder:

         PRIORITY_ZONE : rarity, then income, then distance
         everywhere else : income, then rarity, then distance

     Anything whose billboard hasn't streamed scores 0 on both and goes last.

     BANK      : land ON Workspace.Map.Walls.TouchStart. Banking is one client-side
                 Touched connection (Source.GameModules.TouchEvents) that clears
                 isInGame and calls GameHandler.ClaimRewards -> Knit Game.RF
                 ClaimRewards, so a touch is the entire mechanism. A PivotTo THROUGH
                 a part never touches it, but a PivotTo ONTO one overlaps it, which
                 is a real touch; firetouchinterest is the backstop for the frame
                 physics misses. There is no walk and no lava: the strip this used to
                 land on was at y=55, and TouchStart is at y=90.8 -- 35 studs up,
                 which is why crossing never banked. Banking fills your BACKPACK;
                 putting brainrots into base slots is a separate job from the
                 inventory, and not what this loop is for.
     BASE      : plain TP, kept for getting out of trouble by hand. Not in the loop.

     Executor only: the panel is WindUI, fetched with HttpGet, which Studio blocks.
     RightControl rolls it up to a bare Zegion pill and back; RightAlt hides it outright.
     Stop: getgenv().islandTpStop() ]]

-- config ---------------------------------------------------------------------
local BASE = CFrame.new(26.7890625, 58.0223694, 74.3964844, -1, 0, 0, 0, 1, 0, 0, 0, -1)

-- ponytail: the waits are latency and streaming, which no amount of code can work out
-- from here. Everything else below is read off the game, not guessed.
local TP_OFFSET = Vector3.new(0, 10, 0) -- above an island pivot (model center, not surface)
local GRAB_OFFSET = Vector3.new(0, 3, 0) -- above a brainrot pivot; StealPrompt reaches 10 studs
local RADIUS = 500 -- how far from the island pivot still counts as "this zone"
local PICK_RADIUS = 25 -- re-finding the brainrot after landing on its old spot
local STREAM_POLL = 0.25 -- how often to re-scan a zone that hasn't shown anything yet
local ZONE_DWELL = 4 -- seconds of polling before an island counts as genuinely empty
local APPROACH_WAIT = 0.35 -- after landing on a brainrot, before the prompt is live
local GRAB_WAIT = 1 -- how long to wait for the carry model to appear before calling it a miss
local BANK_TRIES = 3 -- touches of TouchStart before giving up on this carry
local BANK_WAIT = 0.35 -- after a touch, before isCarryingRewards clears (handler debounces at 0.1)
local STREAM_TIMEOUT = 3 -- max seconds to wait for a region to stream before jumping in anyway
local IDLE = 5 -- seconds parked after a full cycle that found nothing in any zone
local PRIORITY_ZONE = "Frenzy" -- worked first and repeated while it pays; "" for a flat rotation
local KEY_TOGGLE = Enum.KeyCode.RightControl

-- Verbatim from ReplicatedStorage.Source.Info.BrainrotsInfo.byRarity, in its DECLARED
-- order -- ascending tier, which an alphabetical sort would scramble. Note this game
-- puts divine above celestial, the opposite of the ladder in fall_for_brainrots.
--
-- Only the order is needed, never the name lists: each brainrot's billboard prints its
-- own rarity as a label, so a hundred-name lookup table would be a second copy of a
-- fact already on screen.
local RARITY_ORDER = {
	"common",
	"uncommon",
	"rare",
	"epic",
	"legendary",
	"mythical",
	"cosmic",
	"secret",
	"celestial",
	"divine",
}

-- Cash suffixes, as the billboards spell them. Keys are lowercased at lookup, so Qa and
-- Qi can't collide with a plain Q -- the match is exact, not first-letter.
local SUFFIX = {
	k = 1e3,
	m = 1e6,
	b = 1e9,
	t = 1e12,
	qa = 1e15,
	qi = 1e18,
	sx = 1e21,
	sp = 1e24,
	oc = 1e27,
	no = 1e30,
	dc = 1e33,
}

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage") -- BrainrotsHidden lives here
local RunService = game:GetService("RunService") -- only the status drain uses this
local player = Players.LocalPlayer

if getgenv and getgenv().islandTpStop then
	getgenv().islandTpStop()
end

-- world ----------------------------------------------------------------------
-- The numbered folders each hold a Model that carries the pivot, but a folder being
-- the model itself is one line to cover, so cover it.
local function pivotOf(inst)
	if inst:IsA("Model") or inst:IsA("BasePart") then
		return inst:GetPivot()
	end
	local child = inst:FindFirstChildWhichIsA("Model") or inst:FindFirstChildWhichIsA("BasePart")
	return child and child:GetPivot()
end

local function scanIslands()
	local out = {}
	local map = workspace:FindFirstChild("Map")
	local islands = map and map:FindFirstChild("Islands")
	if not islands then
		return out
	end
	for i, child in ipairs(islands:GetChildren()) do
		local cf = pivotOf(child)
		if cf then
			table.insert(out, { name = child.Name, cf = cf, order = i })
		end
	end
	-- Islands 7 and 8 each appear twice, so the name alone can't identify a row --
	-- sort numerically, keep explorer order as the tiebreak. Frenzy sorts last, being
	-- unnumbered, which is also where it sits on the map.
	table.sort(out, function(a, b)
		local na, nb = tonumber(a.name), tonumber(b.name)
		if na and nb and na ~= nb then
			return na < nb
		end
		if a.name ~= b.name then
			return a.name < b.name
		end
		return a.order < b.order
	end)
	-- Labelled for the LIST, not for the folder. The folder names are bare numbers that
	-- repeat, so "8. 7" was the row index and the folder name disagreeing in public --
	-- and a repeated name can't key a tick either. Numbered by position instead, which
	-- is the order you'd work them in anyway; unnumbered folders keep their own name.
	-- The seen check is cheap insurance: two rows sharing a label would share a tick.
	local seen, n = {}, 0
	for _, entry in ipairs(out) do
		if tonumber(entry.name) then
			n += 1
			entry.label = "Island " .. n
		else
			entry.label = entry.name
		end
		local base, k = entry.label, 1
		while seen[entry.label] do
			k += 1
			entry.label = ("%s (%d)"):format(base, k)
		end
		seen[entry.label] = true
	end
	return out
end

-- The income is only ever billboard TEXT -- these models carry no attributes and no
-- value objects at all. It reads "$2.98B/s", or "$8/s" with no suffix, and is usually
-- wrapped in rich-text font tags, so we match the number and its suffix wherever they
-- sit in the string. Anchoring on "/s" keeps it off the level and price labels.
local function parseCash(text)
	local num, suffix = text:match("%$([%d%.,]+)(%a*)/s")
	if not num then
		return nil
	end
	local n = tonumber((num:gsub(",", "")))
	return n and n * (SUFFIX[suffix:lower()] or 1) or nil
end

assert(parseCash("$2.98B/s") == 2.98e9)
assert(parseCash("$8/s") == 8)
assert(parseCash("Lv.22") == nil)

local RARITY_RANK = {}
for i, name in ipairs(RARITY_ORDER) do
	RARITY_RANK[name] = i
end

-- One walk for both facts, since they come off the same set of labels. Rich-text tags
-- are stripped first: the income label is wrapped in them, and the rarity label has to
-- match the ladder exactly -- exactly is what keeps "Secret Lucky Block" from counting
-- as Secret, while the plain "Secret" label on the same billboard still does.
--
-- Zeroes mean the billboard hasn't streamed yet, which sorts last rather than wrong.
local function infoOf(model)
	local value, rarity = 0, 0
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("TextLabel") then
			local clean = d.Text:gsub("<[^>]*>", ""):match("^%s*(.-)%s*$")
			if value == 0 then
				value = parseCash(clean) or 0
			end
			if rarity == 0 then
				rarity = RARITY_RANK[clean:lower()] or 0
			end
		end
	end
	return value, rarity
end

-- Brainrots is a chunk grid: folders named "<x>,<y>,<z>" on a 100-stud step, only a
-- few of which hold anything. Rather than decode the names we just measure distance
-- from the island pivot, which is the same answer without a grid constant to get wrong.
--
-- BOTH roots, because the client culls its own world: BrainrotsWorkspaceCuller keeps
-- the far chunks in ReplicatedStorage.BrainrotsHidden with pivots and billboards
-- intact. Scanning those is how a zone gets scored without going there. The prompt on
-- a hidden model can't be fired, which is fine -- runZone re-scans after it lands, and
-- by then the culler has moved the chunk back into workspace.
local function scanBrainrots(pos, radius, rarityFirst)
	local out = {}
	-- Two ifs, not a two-element literal: a nil in the middle of a table constructor
	-- makes ipairs stop early and silently drops the other root.
	local roots = {}
	local live = workspace:FindFirstChild("Brainrots")
	local hidden = ReplicatedStorage:FindFirstChild("BrainrotsHidden")
	if live then
		table.insert(roots, live)
	end
	if hidden then
		table.insert(roots, hidden)
	end
	for _, root in ipairs(roots) do
		for _, folder in ipairs(root:GetChildren()) do
			for _, model in ipairs(folder:GetChildren()) do
				local prompt = model:FindFirstChildWhichIsA("ProximityPrompt", true)
				local ok, cf = pcall(model.GetPivot, model)
				if prompt and ok then
					local dist = (cf.Position - pos).Magnitude
					if dist <= radius then
						local value, rarity = infoOf(model)
						table.insert(out, {
							model = model,
							prompt = prompt,
							cf = cf,
							dist = dist,
							value = value,
							rarity = rarity,
						})
					end
				end
			end
		end
	end
	-- Best first, nearest to break ties. rarityFirst swaps the top two keys: rarity and
	-- income mostly agree, but level and mutations move income within a tier, so a
	-- levelled Cosmic can out-earn a fresh Divine. Both keys stay in play either way.
	table.sort(out, function(a, b)
		if rarityFirst and a.rarity ~= b.rarity then
			return a.rarity > b.rarity
		end
		if a.value ~= b.value then
			return a.value > b.value
		end
		if a.rarity ~= b.rarity then
			return a.rarity > b.rarity
		end
		return a.dist < b.dist
	end)
	return out
end

local function hrp()
	local char = player.Character
	return char and char:FindFirstChild("HumanoidRootPart")
end

-- No offset means "use this CFrame exactly". With an offset we take position only,
-- because an island's own rotation would tilt the character with it.
--
-- "Gameplay Paused" is the streaming pause: you landed somewhere the client hasn't
-- received yet. StreamingEnabled belongs to the server and can't be switched off from
-- here, but requesting the region first leaves nothing to pause for. It yields, so the
-- character is re-read afterwards -- you may have respawned during the wait.
local function tp(cf, offset)
	local target = offset and CFrame.new(cf.Position + offset) or cf
	pcall(function()
		player:RequestStreamAroundAsync(target.Position, STREAM_TIMEOUT)
	end)
	local char = player.Character
	if not char or not hrp() then
		return false
	end
	char:PivotTo(target)
	-- Then wait out the streaming pause. The islands are up to 10,000 studs apart, so
	-- RequestStreamAroundAsync timing out is normal on the long jumps, and landing
	-- inside an unreceived region freezes the character mid-air with GameplayPaused
	-- set -- a farm that fires prompts through that pause does nothing at all. Capped,
	-- because a pause that never lifts should cost one zone, not the whole run.
	local t0 = os.clock()
	while player.GameplayPaused and os.clock() - t0 < STREAM_TIMEOUT do
		task.wait(0.1)
	end
	return true
end

local function fire(prompt)
	prompt.RequiresLineOfSight = false -- client-side only, but the client is what gates the prompt
	if fireproximityprompt then
		fireproximityprompt(prompt, 1)
	else
		-- ponytail: no executor globals -- the honest hold, which needs you in range.
		prompt:InputHoldBegin()
		task.wait(prompt.HoldDuration + 0.1)
		prompt:InputHoldEnd()
	end
end

-- A picked-up brainrot is parented into your CHARACTER as a Model -- that's what
-- PlayerManagers.PlayerCarriedRewardsAnimator watches Character.ChildAdded for.
--
-- The DELTA is the confirm, never the total: the equipped jetpack is a Model under the
-- character too ("Jetpack8"), so the baseline isn't zero, and comparing before/after
-- means never having to know which of the character's Models are its own.
local function models()
	local char, n = player.Character, 0
	for _, m in ipairs(char and char:GetChildren() or {}) do
		if m:IsA("Model") then
			n += 1
		end
	end
	return n
end

-- Returns whether the server actually handed one over. A fire that changes nothing
-- while you're already carrying means the carry is full (GameConfigs.CARRY_LIMIT caps
-- at 6, less until you've bought the upgrades) -- there is no "you're full" signal
-- anywhere else, so the miss IS the signal.
local function grab(prompt)
	local before = models()
	fire(prompt)
	local t0 = os.clock()
	repeat
		task.wait(0.05)
		if models() > before then
			return true
		end
	until os.clock() - t0 > GRAB_WAIT
	return false
end

-- The whole banking mechanism is one client-side Touched on Workspace.Map.Walls
-- TouchStart (Source.GameModules.TouchEvents): it clears isInGame and calls
-- GameHandler.ClaimRewards. So all that has to happen is a touch of that part.
--
-- Landing ON it is a genuine one -- a PivotTo THROUGH a part never overlaps it, but a
-- PivotTo onto it does, and overlap is what Touched is. firetouchinterest is the
-- backstop for the frame physics doesn't notice, and costs nothing when it isn't there.
-- Confirmed by isCarryingRewards, the server attribute the HUD's own Drop button reads,
-- rather than by a wait: "the deposit silently didn't take" is the failure this hides.
local function bank()
	if not player:GetAttribute("isCarryingRewards") then
		return true -- nothing to bank
	end
	local map = workspace:FindFirstChild("Map")
	local walls = map and map:FindFirstChild("Walls")
	local part = walls and walls:WaitForChild("TouchStart", 3) -- always a timeout
	if not part then
		return false -- unstreamed; the caller keeps the carry and comes back
	end
	for _ = 1, BANK_TRIES do
		if not tp(part.CFrame) then
			return false
		end
		local char = player.Character
		local head = char and char:FindFirstChild("Head")
		if firetouchinterest and head then
			pcall(function()
				firetouchinterest(head, part, true)
				task.wait()
				firetouchinterest(head, part, false)
			end)
		end
		task.wait(BANK_WAIT)
		if not player:GetAttribute("isCarryingRewards") then
			return true
		end
	end
	return false
end

-- zones ----------------------------------------------------------------------
-- Keyed by entry.label, not by the entry itself: WindUI hands the callback back the
-- {Title=, Desc=} row it was given, which is a fresh table on every redraw, so the
-- label assigned in scanIslands is the one thing both sides can agree on.
local zoneItems, chosen = {}, {}

-- Ticked zones in list order. Read fresh per cycle, so a zone that stops existing drops
-- out on its own instead of erroring mid-farm.
local function orderedZones()
	local out = {}
	for _, entry in ipairs(zoneItems) do
		if chosen[entry.label] then
			table.insert(out, entry)
		end
	end
	return out
end

-- farm -----------------------------------------------------------------------
local farming, stolen = false, 0

-- The farm loop never writes to the panel, it leaves a line here. Executors hand a
-- RESUMED thread back with reduced capability, so the first status write in a loop
-- lands and every one after a task.wait throws "cannot access 'Instance' (lacking
-- capability Plugin)" -- the panel lives in the hidden GUI, which is the part that
-- needs the capability. Uncaught, that kills the farm thread on its second lap.
-- The panel drains this from a Heartbeat, which the engine calls with our own identity.
local pending = nil
local function say(msg)
	pending = msg
end

-- Returns how many it took, so the cycle can tell an empty rotation from a working one.
local function runZone(island, rarityFirst)
	-- Go, THEN look. Scoring a zone from base doesn't work and can't be made to:
	-- BrainrotsHidden is not a map of the world, it is a cache of what this client has
	-- already been sent. Roblox replicates the "<x>,<y>,<z>" folders (no BaseParts, so
	-- streaming never withholds them) but withholds the Models inside until you are in
	-- range, so a zone you haven't visited reads as an EMPTY zone rather than an
	-- unknown one, and the two are indistinguishable from here. Reading it as empty is
	-- what made every far island answer "nothing in any zone" without moving.
	say(island.name .. ": arriving")
	tp(island.cf, TP_OFFSET)
	-- Polled, not scanned once. A zone up to 10,000 studs from the last one takes a
	-- moment to arrive, and a single scan on landing calls a busy island empty and
	-- leaves. Bails the instant something shows up, so a loaded zone costs one beat.
	local targets, t0 = {}, os.clock()
	repeat
		task.wait(STREAM_POLL)
		targets = scanBrainrots(island.cf.Position, RADIUS, rarityFirst)
	until #targets > 0 or os.clock() - t0 > ZONE_DWELL
	if #targets == 0 then
		-- Also the whole of the Frenzy handling: the event only fills the zone while
		-- it's up, and an empty zone is an empty zone. Standing there IS the check,
		-- and an inactive one costs one teleport.
		say(island.name .. ": empty -- next zone")
		return 0
	end

	-- Positions are a snapshot: the models move in and out of workspace while we're
	-- away banking, so each trip returns to the remembered spot and re-finds whatever
	-- is standing there now. Anything already taken is simply gone, and gets skipped.
	--
	-- Indexed by hand rather than ipairs because a full carry has to retry the SAME
	-- target after banking, and a miss with nothing in hand has to move past it.
	local got, i = 0, 1
	while farming and i <= #targets do
		local t = targets[i]
		say(
			string.format(
				"%s: %d/%d %s [%s $%.3g/s]",
				island.name,
				i,
				#targets,
				t.model.Name,
				RARITY_ORDER[t.rarity] or "?",
				t.value
			)
		)
		tp(t.cf, GRAB_OFFSET)
		task.wait(APPROACH_WAIT)
		local here = scanBrainrots(t.cf.Position, PICK_RADIUS)[1]
		if not here then
			i += 1 -- taken, or never streamed in
		elseif grab(here.prompt) then
			got, stolen, i = got + 1, stolen + 1, i + 1
		elseif player:GetAttribute("isCarryingRewards") then
			-- Full: bank and come straight back to this one. If banking itself fails
			-- there is nowhere to put the next brainrot either, so stop rather than
			-- spin -- and say so, because it's the one failure worth looking at.
			say(island.name .. ": full -- banking")
			if not bank() then
				say("couldn't bank -- carry stuck, see console (F9)")
				warn("[IslandFarm] bank failed; still carrying")
				break
			end
		else
			i += 1 -- prompt fired, server said no, and we aren't carrying: not a full carry
		end
	end

	-- The trip back is per ZONE now, not per brainrot: the carry holds up to
	-- CARRY_LIMIT, so banking after every single grab was five wasted round trips
	-- out of six.
	if farming then
		bank()
	end
	return got
end

local function runCycle(zones)
	local any = false

	-- Whether Frenzy is active can't be seen from anywhere else -- see runZone: the
	-- client is only sent the brainrots it's near, so the only way to know is to stand
	-- there. So we don't detect the event at all -- we go there FIRST and stay while it
	-- keeps paying. An inactive Frenzy costs one wasted TP; an active one gets worked
	-- to empty before any other zone gets a turn, and the cycle comes straight back.
	local priority, rest = nil, {}
	for _, island in ipairs(zones) do
		if not priority and PRIORITY_ZONE ~= "" and island.name:lower() == PRIORITY_ZONE:lower() then
			priority = island
		else
			table.insert(rest, island)
		end
	end

	while farming and priority do
		local got = runZone(priority, true) -- rarity first while the event is up
		any = got > 0 or any
		if got == 0 then
			break -- not active (or picked clean); let the other zones have their turn
		end
	end

	for _, island in ipairs(rest) do
		if not farming then
			break
		end
		any = runZone(island) > 0 or any
	end
	-- A whole rotation with nothing to show for it: park rather than keep bouncing
	-- between empty zones. Raise IDLE for fewer round trips while waiting on Frenzy.
	if farming and not any then
		say("nothing in any zone -- idling (" .. stolen .. " taken)")
		task.wait(IDLE)
	end
end

local farmGen = 0
local farmToggle -- assigned by the panel; the off path has to move the switch too
local setFarming -- forward: the thread's own exit calls back into it

local function startFarm()
	farmGen += 1
	local mine = farmGen -- off-then-on shouldn't leave two loops driving one character
	task.spawn(function()
		while farming and farmGen == mine do
			-- Re-read the ticks every cycle, so untick and retick land without a restart.
			local zones = orderedZones()
			if #zones == 0 then
				say("tick at least one zone")
				break
			end
			-- A crash in here used to kill the thread silently, leaving FARM stuck ON
			-- with nothing happening. Name it and switch off cleanly instead.
			local ok, err = pcall(runCycle, zones)
			if not ok then
				warn("[IslandFarm]", err)
				say("crashed -- see console (F9)")
				break
			end
		end
		if farmGen == mine then
			setFarming(false)
		end
	end)
end

setFarming = function(state)
	if farming == state then
		return
	end
	farming = state
	if farmToggle then
		-- Same capability trap as the status line: this runs on the farm thread when the
		-- loop exits on its own. The flag above is what actually stops it, so a switch
		-- that won't move is cosmetic, not fatal.
		pcall(function()
			farmToggle:Set(state) -- re-enters here, which the equality guard absorbs
		end)
	end
	if state then
		startFarm()
	else
		say("stopped -- " .. stolen .. " taken")
	end
end

-- gui ------------------------------------------------------------------------
-- ponytail: the hand-rolled widget kit is gone. WindUI already ships rows, toggles,
-- multi-select dropdowns, drag, resize and the topbar buttons, so there is nothing here
-- worth owning. Fetched at runtime; nothing to vendor.
-- Topbar, icon, bubble, live game name and the shade all live in panel.lua, so a
-- restyle is one file and not sixteen. Fetched here rather than installed by the loader,
-- so this file still pastes and runs on its own.
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()

local Window, WindUI = panel({
	game = "Island Farm", -- fallback until the live name lands
	folder = "IslandFarm", -- unchanged: renaming it orphans configs already saved in-game
	size = UDim2.fromOffset(440, 360),
	key = KEY_TOGGLE,
})
if not Window then
	return -- panel.lua already said why
end

local Tab = Window:Tab({ Title = "主功能", Icon = "solar:home-2-bold" })
local Farm = Tab:Section({ Title = "刷取", Icon = "solar:magic-stick-3-bold", Box = true, BoxBorder = true, Opened = true })

farmToggle = Farm:Toggle({
	Title = "自动刷取",
	Desc = "Cycle the ticked zones, best first, banking each time the carry fills up",
	Value = false,
	Callback = setFarming, -- :Set() re-fires this, so setFarming has to be re-entrant
})

local zoneDrop = Farm:Dropdown({
	Title = "区域",
	Desc = "Ticking only ticks -- TELEPORT goes to the first, AUTO FARM visits them all",
	Values = {},
	Value = {},
	Multi = true,
	AllowNone = true,
	-- WindUI hands back the whole {Title=, Desc=} row it was given, not the label
	-- string -- ticking a zone used to write nothing into `chosen`, which is why the
	-- list looked ticked and AUTO FARM answered "tick at least one zone". Both shapes
	-- are handled because a plain-string Values list is one edit away.
	Callback = function(picked)
		chosen = {}
		for _, v in ipairs(picked) do
			chosen[typeof(v) == "table" and v.Title or v] = true
		end
		say(#orderedZones() .. " zones ticked")
	end,
})

local line = Farm:Paragraph({ Title = "状态", Desc = "idle" })

-- Drains whatever the farm thread last left. pcall'd anyway: if even this can't write
-- the panel, the run carries on with the status going to the console instead of taking
-- the loop down with it.
-- Held in an upvalue and disconnected by stop(): it outlives Window:Destroy otherwise,
-- re-pcalling into a destroyed row every frame, and every re-paste adds another.
local drain
drain = RunService.Heartbeat:Connect(function()
	if pending == nil then
		return
	end
	local msg = pending
	pending = nil
	if not pcall(function()
		line:SetDesc(msg)
	end) then
		print("[IslandFarm]", msg)
	end
end)

-- wiring ---------------------------------------------------------------------
-- Rebuilding drops the ticks, because the entries they point at are new objects. That's
-- the honest outcome: the list you re-read is not the list you ticked.
local function refresh()
	zoneItems, chosen = scanIslands(), {}
	local values = {}
	for _, entry in ipairs(zoneItems) do
		-- Distance out, because the map is a corridor along -Z and how far out an
		-- island is IS what you're choosing between. The folder name comes along so a
		-- renumbered row is still traceable back to Islands.<name> in the explorer.
		table.insert(values, {
			Title = entry.label,
			Desc = ("%.0f studs out -- Islands.%s"):format(math.abs(entry.cf.Z), entry.name),
		})
	end
	zoneDrop:Refresh(values)
	say(#zoneItems .. " islands found -- tick the ones to farm")
end

local Manual = Tab:Section({ Title = "手动", Icon = "solar:cursor-bold", Box = true, BoxBorder = true, Opened = true })

Manual:Button({
	Title = "传送到第一个勾选区域",
	Callback = function()
		local first = orderedZones()[1] -- first ticked; FARM is what visits the rest
		if not first then
			say("tick a zone first")
			return
		end
		task.spawn(function()
			say(tp(first.cf, TP_OFFSET) and ("at " .. first.name) or "no character")
		end)
	end,
})

Manual:Button({
	Title = "存入负重",
	Desc = "Touch the finish line to hand whatever you're carrying to your backpack",
	Callback = function()
		task.spawn(function()
			say(bank() and "banked" or "couldn't bank -- line not loaded?")
		end)
	end,
})

Manual:Button({
	Title = "传送回基地",
	Callback = function()
		task.spawn(function()
			say(tp(BASE) and "at base" or "no character")
		end)
	end,
})

Manual:Button({
	Title = "重新扫描岛屿",
	Desc = "Rebuilds the zone list. Clears your ticks.",
	Callback = refresh,
})

refresh()

-- close ----------------------------------------------------------------------
-- The loop exits on its own flag, so this really does stop it.
-- ponytail: rerun the script to come back.
local function stop()
	farming = false
	if drain then
		drain:Disconnect()
		drain = nil
	end
	getgenv().islandTpStop = nil
	pcall(function()
		Window:Destroy()
	end)
end

Window:OnDestroy(stop)
getgenv().islandTpStop = stop
