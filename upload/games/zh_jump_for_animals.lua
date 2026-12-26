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

--[[ Jump for Animals -- jumps, trains, upgrades and claims on its own (72019867952763)

     JUMP     : a perfect jump with no cutscene, one catch about every 7.5s
     TRAIN    : works the leg press while the next jump recharges, and takes the x2
     WORKSHOP : aims a jump at the biome where a Santa part you need just dropped, builds the toy
     BUY      : leg press first, then the best shoes you can pay, pen slots. Cash only.
     ANIMALS  : equip best, fuse spares, sell the weakest above a bag size you set
     CLAIMS   : playtime, first week, advent, starter missions, bounties, season pass

     Teleports between your leg press and the jump ledge (~50 studs), and to a stand when it has
     business there. Trips over 96 studs are cut into hops; 100 held, longer was not tried.
     Every stop keeps clear of the stands' own pads: stepping on one opens its window.

     How it works (probed through zbridge, 2026-12-19, v1156). Remotes are named "Walk.Start" etc:
       Walk.Start   near the ledge only ("far" otherwise). The server allows 6 studs of slack, the client
                    none, so z -59 starts a jump without the game's own cutscene starting too
       Walk.Begin -> Walk.End(20) -> Walk.Result   the animal is yours at the Result, 1.3s after Begin at
                    the earliest; End works from anywhere
       UseLucky     arms a Lucky Jump you own, only between Begin and End
       Walk.Done    frees you; the next Start is refused "cooldown", <seconds left>, ~6s after the Result
       distance     55.5 x power^0.14, capped by the dial: Settings.Power(n) (0 = all your power)
       Beams.Mount  at your press; refused while a jump is open and while you hold an animal (each catch
                    lands in your hand: Backpack.Hold(0) first). Beams.Tap during a tip = x2
       WorkshopWave (ReplicatedStorage attribute, JSON): what dropped where. Waves come every 300s and last 60s
       from anywhere: EquipBest, Pens.Upgrade("Panel"), playtime, missions, pass, first week, build
       at the stand : Beams.Upgrade, Poles.Buy(tier) (skipping tiers is allowed), Sell, Fuse, Bounty, Advent
     PROBED AND DEAD: a score over 20 (clamped) and a second End (one result), training during a jump,
       mounting from the ledge, shoes / press / sell / bounty from afar.
     NOT WIRED: anything for Robux (Lucky Jump packs, Call Santa, double build, passes, ads), the sleigh
       minigame, codes.

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().jumpAnimalsStop() ]]

-- config ---------------------------------------------------------------------
local COOLDOWN = 6.05 -- first guess, Result -> next Start; every refusal corrects it
local LAUNCH = 0.25 -- seconds from Begin to End; the server answers at 1.3s whatever this is
local HOP = 96 -- longest single teleport; a longer trip is cut into hops of this
local HOP_SETTLE = 0.22 -- after a hop, for the server to see it; raise if the log shows many "far"
local PART_SETS = 3 -- stop jumping for a Santa part once you hold this many of it (the recipe changes daily)
local PIG_ROOM = 23 -- keep this far from the walking starter pack pig: 13 opens the shop, it walks 7 a second
local STAND_WAIT = 0.35 -- extra wait at a stand before using it; raise if one says "far"
local TAP_DELAY = 0.5 -- seconds into a tip before the x2 tap (the window is 1.5)
local SHOE_SHARE = 0.5 -- shoes may cost this share of your cash ...
local PAYBACK = 60 -- ... and shoes or pen slots anything you earn back in this many seconds
local FUSE_EVERY = 120 -- seconds between trips to the fusion machine
local FUSE_CHANCE = 0.6 -- fuse only at this chance or better; the spares are used up either way
local FUSE_MAX = 6 -- fusions per trip
local BAG_KEEP = 40 -- sell the weakest above this many animals in the bag; the panel changes it
local SELL_BATCH = 15 -- but only make the trip for at least this many
local REFUSED_WAIT = 45 -- leave a refused purchase or claim alone for this long
local PASS_EVERY = 2 -- seconds between animals / claims passes
local CALL_TIMEOUT = 5 -- a remote that has not answered by now counts as refused
local AFK_EVERY = 240 -- seconds between fake key presses

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local RS = game:GetService("ReplicatedStorage")
local VirtualInput = game:GetService("VirtualInputManager")
local player = Players.LocalPlayer

if getgenv and getgenv().jumpAnimalsStop then
	getgenv().jumpAnimalsStop() -- re-running must not stack a second panel/loop
end

-- world ----------------------------------------------------------------------
local R = RS:WaitForChild("Remotes", 10)
local F = RS:WaitForChild("Foundation", 10)
if not R or not F or not R:FindFirstChild("Walk.Start") then
	warn("[jump] this is not Jump for Animals, or it has not loaded: no Walk.Start remote")
	return
end
local Config = require(RS.Config)
local Catalog = require(F.Catalog)
local ClientData = require(F.ClientData)
local Events = require(F.Events)
local Format = require(F.Format)
local Fusion = require(RS.Fusion)
local Workshop = require(RS.Workshop)
local Advent = require(RS.Advent)
local Scripts = player:WaitForChild("PlayerScripts")
local Playtime = require(Scripts.Playtime.State)
local Week = require(Scripts.FirstWeek.Week)
local Missions = require(Scripts.Missions.State)
local Pass = require(Scripts.SeasonPass.State)

local running = true
local on = {} -- every toggle's state, by its Idx
local pending = {} -- loop threads leave notes here, the Heartbeat drains them
local stats = { caught = 0, best = 0, bestName = "-", parts = 0 }
local mark, markAt = "idle", os.clock()
local function step(s)
	mark, markAt = s, os.clock()
end
local function note(s)
	pending.now = s
end
local function attr(name)
	return player:GetAttribute(name)
end
local function jitter(s, f)
	return s * (1 + (math.random() * 2 - 1) * (f or 0.25))
end
local function save()
	return ClientData.get()
end
local function income()
	return attr("CashPerSecond") or 0
end
local function money(n)
	return Format.money(n)
end

local function waitFor(test, seconds)
	local t0 = os.clock()
	while not test() do
		if os.clock() - t0 > seconds then
			return false
		end
		task.wait()
	end
	return true
end

-- InvokeServer with a deadline: a call the server never answers must not park a loop.
local function call(name, ...)
	local args, reply = table.pack(...), nil
	task.spawn(function()
		reply = table.pack(pcall(R[name].InvokeServer, R[name], table.unpack(args, 1, args.n)))
	end)
	waitFor(function()
		return reply
	end, CALL_TIMEOUT)
	if reply and reply[1] then
		return reply[2], reply[3]
	end
	return nil, reply and reply[2] or "no answer"
end

local retryAt = {} -- key -> when to try it again
local function due(key, wait)
	if os.clock() < (retryAt[key] or 0) then
		return false
	end
	retryAt[key] = os.clock() + wait
	return true
end
local function ready(key)
	return os.clock() >= (retryAt[key] or 0)
end

local function rootPart()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	return hum and hum.Health > 0 and char:FindFirstChild("HumanoidRootPart") or nil
end

local function hopTo(pos)
	for _ = 1, 10 do
		local root = rootPart()
		if not root then
			return false
		end
		local d = pos - root.Position
		if d.Magnitude < 3 then
			return true
		end
		local last = d.Magnitude <= HOP
		root.Anchored = false -- the press seat holds you in place
		player.Character:PivotTo(CFrame.new(last and pos or root.Position + d.Unit * HOP) * root.CFrame.Rotation)
		root.AssemblyLinearVelocity = Vector3.zero
		task.wait(jitter(HOP_SETTLE, 0.15))
	end
	return false
end

-- The stands check where you are, and the server sees a hop late: "far" without the second wait.
local function visit(pos)
	hopTo(pos)
	task.wait(jitter(STAND_WAIT, 0.15))
end

-- The hub stands never move, so a position is kept once seen: streaming can drop the part later.
-- Every spot is inside the server's reach and outside the pad's own ring, which would open its window.
local seen = {}
local function partAt(key, find, fallback)
	if not seen[key] then
		local ok, part = pcall(find)
		seen[key] = ok and part and part.Position or nil
	end
	return seen[key] or fallback
end
local function pressSpot() -- the middle of the press
	local plot = attr("Plot")
	local p = plot and partAt("press" .. plot, function()
		return workspace.Beams.Stations[plot].Ring
	end)
	return p and Vector3.new(p.X, 3.5, p.Z) or nil
end
-- Sits you on the press the way the game does (its own maths: the model's Hip point, facing its right
-- side, held in place), or the training pose plays in mid air beside it. Its window opens when you step
-- into the ring, but not when you arrive from over 12 studs away in one move, so always arrive like that.
local function sit()
	local spot, root = pressSpot(), rootPart()
	if not spot or not root then
		return false
	end
	local hum = root.Parent:FindFirstChildOfClass("Humanoid")
	local at = CFrame.lookAt(spot, spot + Vector3.xAxis)
	local station = workspace.Beams.Stations:FindFirstChild(attr("Plot"))
	local beam = station and station:FindFirstChild("Beam")
	local hip, pad = beam and beam:GetAttribute("Hip"), beam and beam.PrimaryPart
	if typeof(hip) == "Vector3" and pad then
		local pivot = beam:GetPivot()
		local p = pivot * Vector3.new(hip.X, 0, hip.Z)
		local legs = hum.RigType == Enum.HumanoidRigType.R15 and hum.HipHeight + root.Size.Y / 2 or 3
		p = Vector3.new(p.X, pad.Position.Y + pad.Size.Y / 2 + legs, p.Z)
		at = CFrame.lookAt(p, p + pivot.RightVector)
	end
	local away = (root.Position - at.Position).Magnitude
	if root.Anchored and away < 1 then
		return true
	end
	if away < 16 or away > HOP then
		if not hopTo(spot + Vector3.new(0, 0, 20)) then
			return false
		end
	end
	root.Anchored = false
	player.Character:PivotTo(at)
	root.AssemblyLinearVelocity = Vector3.zero
	task.wait(jitter(HOP_SETTLE, 0.15))
	-- held only after the wait: an anchored body stops reporting where it is, and the press then refuses you
	player.Character:PivotTo(at)
	root.Anchored = true
	return true
end
-- Off the machine and out of its ring, for when the farm goes idle.
local function getUp()
	local spot, root = pressSpot(), rootPart()
	if root and root.Anchored then
		root.Anchored = false
		if spot and (root.Position - spot).Magnitude < 6 then
			player.Character:PivotTo(CFrame.new(spot + Vector3.new(0, 0, 9)))
		end
	end
end
-- The starter pack pig patrols x -36..36 beside the ledge and opens the Robux shop within 13 studs of it.
local function pigNear(x)
	local pig = workspace.Map.Hub:FindFirstChild("StarterPig")
	local pad = pig and pig:FindFirstChild("Pad")
	return pad ~= nil and math.abs(pad.Position.X - x) < PIG_ROOM
end
-- The nearest of three places on the ledge that the pig is not at; the last is outside its patrol.
local LEDGE_X = { 40, -20, -56 }
local function ledgeSpot()
	local p, map = pressSpot(), Config.Map
	local from, best = p and p.X or 0, -56
	for _, x in LEDGE_X do
		if not pigNear(x) and math.abs(x - from) < math.abs(best - from) then
			best = x
		end
	end
	return Vector3.new(best, 3.5, map.EdgeLineZ + map.EdgeDepth + 5)
end
local function shoeSpot()
	local plot = attr("Plot")
	local p = plot
		and partAt("shoes" .. plot, function()
			return workspace.PoleShop[plot].Pad
		end)
	return p and Vector3.new(p.X, 3.5, p.Z - 8) or nil
end
local function sellSpot()
	local p = partAt("sell", function()
		return workspace.Sell.Stand.Pad
	end, Vector3.new(73, 2, -54.5))
	return Vector3.new(p.X - 11, 3.5, p.Z + 8.5)
end
local function fuseSpot()
	local p = partAt("fuse", function()
		return workspace.Fusion.Machine.Pad
	end, Vector3.new(-130.4, 0, -57.5))
	return Vector3.new(p.X + 8.4, 3.5, p.Z + 7.5)
end
local function adventSpot()
	local p = partAt("advent", function()
		return workspace.AdventCalendar.Pad
	end, Vector3.new(102, 0, -49.5))
	return Vector3.new(p.X - 2, 3.5, p.Z + 9)
end
local BOUNTY_SPOT = Config.Bounty.At + Vector3.new(10, 3.5, 4.5) -- straight in front is the Robux shop's pad

-- the jump -------------------------------------------------------------------
local answer = {} -- latest payload per Walk event
local conns = {}
for _, name in { "Begin", "Refused", "Result" } do
	table.insert(
		conns,
		R["Walk." .. name].OnClientEvent:Connect(function(a, b)
			answer[name] = { a, b }
		end)
	)
end

local cooldown, nextAt = COOLDOWN, 0
local resultAt = 0

-- The game's own jump (you walked onto the ledge) holds your body and the camera. Tap it through.
local function clearGameJump()
	local gui = player:FindFirstChild("PlayerGui")
	local function busy()
		return gui and gui:FindFirstChild("Walk") ~= nil
	end
	if busy() then
		step("finishing the game's own jump")
		note("finishing the jump you started")
		print("[jump] a jump of the game's own is open, tapping it through")
		for _ = 1, 4 do
			VirtualInput:SendKeyEvent(true, Enum.KeyCode.Space, false, game)
			task.wait(0.1)
			VirtualInput:SendKeyEvent(false, Enum.KeyCode.Space, false, game)
			if
				waitFor(function()
					return not busy()
				end, 9)
			then
				hopTo(ledgeSpot()) -- it lands you back on the strip, which starts the next one
				break
			end
		end
	end
	if attr("Walking") and not busy() then
		R["Walk.End"]:FireServer(20)
		task.wait(1.5)
		R["Walk.Done"]:FireServer()
		waitFor(function()
			return not attr("Walking")
		end, 3)
	end
	return not busy()
end

local function offPress()
	if attr("OnBeam") then
		R["Beams.Dismount"]:FireServer()
	end
end

local function dial(want)
	local s = save().settings
	if s.power == want then
		return true
	end
	R["Settings.Power"]:FireServer(want)
	return waitFor(function()
		return save().settings.power == want
	end, 2)
end

-- Opens, launches and closes one jump. Past Begin it always runs to the end, even when stopped: a jump
-- left open would refuse the next start.
local function jump(label)
	step("jump / to the ledge")
	offPress()
	if not hopTo(ledgeSpot()) then
		return nil
	end
	local far, silent = 0, 0
	repeat
		if not running then
			return nil
		end
		step("jump / start")
		table.clear(answer)
		R["Walk.Start"]:FireServer()
		waitFor(function()
			return answer.Begin or answer.Refused
		end, 1.5)
		local no = answer.Refused
		if answer.Begin then
			break
		elseif no and no[1] == "cooldown" then
			local left = tonumber(no[2]) or 0.5
			if resultAt > 0 and left < 12 then
				cooldown = os.clock() + left - resultAt
			end
			task.wait(left + 0.03 + math.random() * 0.2)
		elseif no and no[1] == "far" then
			far += 1
			task.wait(jitter(0.15))
			if far % 4 == 0 then
				hopTo(ledgeSpot())
			end
		else
			silent += 1
			print("[jump] start not taken:", no and no[1] or "no answer")
			if silent >= 3 then
				clearGameJump()
			end
			task.wait(jitter(1))
		end
		if far + silent > 12 then
			warn(("[jump] the server refuses to start a jump (%d far, %d silent)"):format(far, silent))
			nextAt = os.clock() + 5
			return nil
		end
	until answer.Begin
	if on.Lucky and not label and (save().luckyWalks or 0) > 0 then
		-- only taken while a jump is open. Spends one you own; buying is a Robux prompt, never wired
		label = call("Robux.UseLucky", true) and "lucky jump" or nil
		if not label then
			print("[jump] lucky jump refused")
		end
	end
	task.wait(jitter(LAUNCH, 0.4))
	R["Walk.End"]:FireServer(20)
	if on.Train then
		sit()
	end
	step("jump / result")
	waitFor(function()
		return answer.Result
	end, 5)
	local r = answer.Result and answer.Result[2]
	resultAt = os.clock()
	R["Walk.Done"]:FireServer()
	cooldown = math.max(1, cooldown - 0.04) -- a refusal puts it back; without this it could only grow
	nextAt = resultAt + cooldown + math.random() * 0.3
	waitFor(function()
		return not attr("Walking")
	end, 2)
	if type(r) ~= "table" then
		warn("[jump] no result for a jump")
		return nil
	end
	local record = { id = r.animal, mutation = r.mutation, size = r.size, grow = r.grow }
	local okWorth, worth = pcall(Catalog.incomeOf, record)
	local okName, name = pcall(Catalog.titleOf, record)
	worth, name = okWorth and worth or 0, okName and name or tostring(r.animal)
	stats.caught += 1
	if worth > stats.best then
		stats.best, stats.bestName = worth, name
	end
	if on.Toast then
		pending.toast = ("Caught <b>%s</b>! %s/s"):format(name, money(worth))
	end
	print(("[jump] caught %s in %s%s, %s/s (recharge %.1fs, far %d)"):format(name, tostring(r.biome), label and " (" .. label .. ")" or "", money(worth), cooldown, far))
	return r
end

-- Santa's Workshop -----------------------------------------------------------
-- WorkshopWave: {"recipe":"Day6","w":5992298,"parts":[{"id":"BouncySpring","n":1,"b":"Ocean"}]}
local function readWave()
	local raw = RS:GetAttribute("WorkshopWave")
	if type(raw) ~= "string" then
		return nil
	end
	local ok, wave = pcall(HttpService.JSONDecode, HttpService, raw)
	return ok and type(wave) == "table" and wave or nil
end

-- The biome's dial setting: its middle, or as far into it as your power goes. nil = out of reach.
local function aimAt(biomeId)
	local power = save().balance or 0
	local reach = Catalog.maxDistance(power)
	for i, b in Config.Biomes do
		if b.id == biomeId then
			if b.start * 1.001 >= reach then
				return nil
			end
			local after = Config.Biomes[i + 1]
			local middle = after and (b.start + after.start) / 2 or b.start * 1.5
			return middle >= reach and 0 or math.max(1, math.ceil(Catalog.powerFor(middle)))
		end
	end
	return nil
end

-- Of the parts lying around, the one you own fewest of. tried: part key -> jumps spent on it this wave.
local function pickPart(parts, placed, tried, inReach)
	local best, have
	for _, p in parts do
		local n = placed[p.id] or 0
		if (p.n or 0) > 0 and n < PART_SETS and (tried[p.id] or 0) < 2 and (not have or n < have) and inReach(p.b) then
			best, have = p, n
		end
	end
	return best
end
do
	local parts = { { id = "a", n = 1, b = "x" }, { id = "b", n = 1, b = "x" }, { id = "c", n = 0, b = "x" }, { id = "d", n = 1, b = "far" } }
	local function near(b)
		return b == "x"
	end
	assert(pickPart(parts, { a = 1 }, {}, near).id == "b")
	assert(pickPart(parts, { a = 1 }, { b = 2 }, near).id == "a")
	assert(pickPart(parts, {}, { a = 2, b = 2 }, near) == nil)
	assert(pickPart(parts, { a = PART_SETS, b = PART_SETS }, {}, near) == nil)
end

local triedWave, tried = nil, {}
local function placedNow()
	local _, state = Workshop.current(save().workshop.days, workspace:GetServerTimeNow())
	return state and state.placed or {}
end
local function partWanted()
	local wave = on.Workshop and readWave()
	if not wave or type(wave.parts) ~= "table" then
		return nil
	end
	if wave.w ~= Workshop.at(workspace:GetServerTimeNow()) then
		return nil -- last wave's leftovers
	end
	if wave.w ~= triedWave then
		triedWave = wave.w
		table.clear(tried)
	end
	return pickPart(wave.parts, placedNow(), tried, aimAt)
end
local function getPart(part)
	local mine = save().settings.power or 0 -- your own dial, put back after
	local want = aimAt(part.b)
	tried[part.id] = (tried[part.id] or 0) + 1
	if not want or not dial(want) then
		warn("[jump] could not set the power dial for " .. tostring(part.b))
		return
	end
	note(("jumping to %s for a part"):format(part.b))
	local had = placedNow()[part.id] or 0
	local ok, r = pcall(jump, "for " .. part.id)
	if not dial(mine) then
		warn("[jump] the power dial did not go back to " .. tostring(mine))
	end
	if not ok then
		error(r, 0)
	end
	local got = waitFor(function()
		return (placedNow()[part.id] or 0) > had
	end, 1.5)
	stats.parts += got and 1 or 0
	print(("[jump] part %s in %s: %s"):format(part.id, part.b, got and "GOT IT" or "someone else was first"))
end
-- A jump started just before a wave would still be recharging when it lands: keep this one ready.
local function holdForWave()
	if not on.Workshop then
		return false
	end
	local cycle, left = Workshop.at(workspace:GetServerTimeNow())
	if not cycle then
		return false
	end
	if left < cooldown + 1 then
		return true
	end
	local wave = readWave()
	return left > Config.Workshop.CycleSeconds - 2 and not (wave and wave.w == cycle)
end

-- animals --------------------------------------------------------------------
local function isRoyal(a)
	local kind = Catalog.animal(a.id)
	return not kind or kind.royal ~= nil
end

-- Bag animals weakest first, and the weakest one in the pen (0 while a pen slot is empty).
local function split(list, capacity, worth)
	local bag, placed, floor = {}, 0, math.huge
	for _, a in list do
		local i = worth(a)
		if a.bag then
			table.insert(bag, { uid = a.uid, income = i, record = a })
		else
			placed += 1
			floor = math.min(floor, i)
		end
	end
	table.sort(bag, function(a, b)
		return a.income < b.income
	end)
	return bag, placed < capacity and 0 or floor
end
-- The uids to sell: weakest first, never one that beats the pen, never below `keep`, never a protected one.
local function sellable(bag, floor, keep, protected, cap)
	local out = {}
	for i = 1, #bag - keep do
		if bag[i].income >= floor or #out >= cap then
			break
		end
		if not protected(bag[i].record) then
			table.insert(out, bag[i].uid)
		end
	end
	return out
end
do
	local list = { { uid = 1, i = 5 }, { uid = 2, i = 1, bag = true }, { uid = 3, i = 9, bag = true }, { uid = 4, i = 2, bag = true, keep = true } }
	local function inc(x)
		return x.i
	end
	local function kept(x)
		return x.keep
	end
	local bag, floor = split(list, 1, inc)
	assert(floor == 5 and bag[1].uid == 2 and bag[3].uid == 3)
	assert(#sellable(bag, floor, 0, kept, 9) == 1 and #sellable(bag, floor, 3, kept, 9) == 0)
	assert(#sellable(bag, select(2, split(list, 2, inc)), 0, kept, 9) == 0) -- a pen slot is free: sell nothing
end
local function herd()
	return split(save().animals, Catalog.capacityFor(save().penLevel or 0, player:GetAttributes()), Catalog.incomeOf)
end
local function toSell()
	local bag, floor = herd()
	return sellable(bag, floor, BAG_KEEP, function(a)
		return isRoyal(a) or Catalog.starsOf(a) > 0
	end, Config.Sell.MaxPerSale)
end

local equipAt, equippedFor = 0, nil
local function equipPass()
	local bag, floor = herd()
	local top = bag[#bag]
	if not on.EquipBest or not top or top.income <= floor or os.clock() < equipAt then
		return
	end
	-- the same animal still waiting after an equip means the game will not place it: slow down
	equipAt = os.clock() + (equippedFor == top.uid and 60 or 5)
	equippedFor = top.uid
	local before = income()
	local ok, why = call("Backpack.EquipBest")
	task.wait(0.6)
	if ok then
		print(("[jump] equipped best: %s/s -> %s/s"):format(money(before), money(income())))
	else
		print("[jump] equip best refused:", tostring(why))
	end
end

local function fusePick()
	for _, s in Fusion.species(save().animals) do
		if s.ready then
			local fodder = Fusion.autoFill(s.best, {}, Fusion.sparesFor(s.copies, s.best), false)
			if #fodder > 0 then
				local odds = Fusion.odds(s.best, fodder)
				if odds.chance >= FUSE_CHANCE then
					return s.best, fodder, odds.chance
				end
			end
		end
	end
	return nil
end

-- buying ---------------------------------------------------------------------
local function buyPress() -- called at the press
	local up = Catalog.nextUpgrade("beam", save())
	if not on.BuyPress or not up or up.price > save().cash or not ready(up.key) then
		return
	end
	offPress() -- refused or not while training, this way it never matters
	R["Beams.Upgrade"]:FireServer()
	local got = waitFor(function()
		return save().beamTier >= up.tier
	end, 1.5)
	if got then
		note("bought leg press " .. up.tier)
		print(("[jump] bought leg press %d for %s"):format(up.tier, money(up.price)))
	else
		due(up.key, REFUSED_WAIT)
		warn(("[jump] leg press %d was refused"):format(up.tier))
	end
	task.wait(jitter(0.6)) -- the server takes 2 a second
end

local function spendable(price, share)
	local cash = save().cash
	return price <= cash and (price <= cash * share or price <= income() * PAYBACK)
end
local function shoeToBuy() -- the best pair you can pay: skipping the ones between is allowed
	local owned = 1
	for _, tier in save().poles do
		owned = math.max(owned, tier)
	end
	for tier = #Config.Poles.Tiers, owned + 1, -1 do
		if spendable(Config.Poles.Tiers[tier].price, SHOE_SHARE) then
			return tier
		end
	end
	return nil
end
local function penPass()
	local level = save().penLevel or 0
	local price = Config.Pens.UpgradePrices[level + 1]
	if not on.BuyPen or not price or not spendable(price, SHOE_SHARE) or not ready("pen" .. level) then
		return
	end
	R["Pens.Upgrade"]:FireServer("Panel")
	if waitFor(function()
		return (save().penLevel or 0) > level
	end, 2) then
		note("bought pen slots")
		print(("[jump] bought pen level %d for %s"):format(level + 1, money(price)))
	else
		due("pen" .. level, REFUSED_WAIT)
		warn(("[jump] pen level %d was refused"):format(level + 1))
	end
end

-- errands: everything that needs you at a stand, one per jump cooldown ---------
local function today()
	return (Advent.at(workspace:GetServerTimeNow()))
end
local function bountyReady()
	local b = save().bounties
	for i, poster in b and b.list or {} do
		if poster.state == 1 and ready("bounty" .. i) then
			return i
		end
	end
	return nil
end
local ERRANDS = {
	{
		name = "bounty",
		want = function()
			return on.Bounties and not pigNear(BOUNTY_SPOT.X) and bountyReady()
		end,
		run = function(i)
			visit(BOUNTY_SPOT)
			due("bounty" .. i, 60)
			local ok, pay = call("Bounty.Claim", i)
			print(("[jump] bounty %d: %s"):format(i, ok and "claimed " .. money(type(pay) == "table" and pay.cash or 0) or tostring(pay)))
		end,
	},
	{
		name = "advent door",
		want = function()
			local day = today()
			return on.Gifts and Advent.door(day) and not Advent.opened(save(), day) and ready("advent") and day
		end,
		run = function(day)
			visit(adventSpot())
			due("advent", 600)
			local ok, why = call("Advent.Claim", day)
			print(("[jump] advent door %d: %s"):format(day, ok and "opened" or tostring(why)))
		end,
	},
	{
		name = "shoes",
		want = function()
			return on.BuyShoes and shoeSpot() and ready("shoes") and shoeToBuy()
		end,
		run = function(tier)
			visit(shoeSpot())
			local ok, why = call("Poles.Buy", tier)
			due("shoes", ok and 5 or REFUSED_WAIT)
			if ok then
				note("bought " .. Config.Poles.Tiers[tier].name)
				print(("[jump] bought shoes %d (%s) for %s"):format(tier, Config.Poles.Tiers[tier].name, money(Config.Poles.Tiers[tier].price)))
			else
				warn(("[jump] shoes %d refused: %s"):format(tier, tostring(why)))
			end
		end,
	},
	{
		name = "fuse",
		want = function()
			return on.Fuse and ready("fuse") and fusePick()
		end,
		run = function()
			due("fuse", FUSE_EVERY)
			visit(fuseSpot())
			for _ = 1, FUSE_MAX do
				local best, fodder, chance = fusePick()
				if not best or not running then
					break
				end
				local uids = {}
				for i, a in fodder do
					uids[i] = a.uid
				end
				local ok, got = call("Fusion.Fuse", best.uid, uids)
				if not ok then
					print("[jump] fuse refused:", tostring(got))
					break
				end
				local won = type(got) == "table" and got.ok
				print(("[jump] fused %s with %d spares at %d%%: %s"):format(best.id, #uids, chance * 100, won and "+" .. tostring(got.gain) .. " star" or "no star"))
				task.wait(jitter(0.5))
			end
		end,
	},
	{
		name = "sell",
		want = function()
			if not on.SellWeak or not ready("sell") then
				return nil
			end
			local uids = toSell()
			return #uids >= SELL_BATCH and uids or nil
		end,
		run = function(uids)
			due("sell", 10)
			visit(sellSpot())
			local ok, why = call("Sell.Sell", uids)
			print(("[jump] sell %d: %s"):format(#uids, ok and tostring(why) or "refused, " .. tostring(why)))
			note(ok and ("sold %d weak animals"):format(#uids) or "the sell stand refused")
		end,
	},
}
local function errand()
	for _, e in ERRANDS do
		local ok, what = pcall(e.want)
		if not ok then
			if due("warn " .. e.name, 60) then
				warn(("[jump] %s check threw: %s"):format(e.name, tostring(what)))
			end
		elseif what then
			step("errand " .. e.name)
			note(e.name)
			offPress()
			e.run(what)
			return true
		end
	end
	return false
end

-- claims: from anywhere, refused only while a jump is open -----------------------
local function claim(label, key, name, ...)
	if attr("Walking") or not due(key, 30) then
		return false
	end
	local ok, what = call(name, ...)
	print(("[jump] %s: %s"):format(label, ok and "claimed" or "refused " .. tostring(what)))
	if ok then
		note("claimed " .. label)
	end
	task.wait(jitter(0.8))
	return ok
end
local function claimPass()
	if on.Gifts then
		for i in Config.PlaytimeRewards.Rewards do
			if Playtime.look(i) == "ready" then
				claim("playtime gift " .. i, "gift" .. i, "Playtime.Claim", i)
			end
		end
		if Week.ready() then
			claim("first week day", "week", "FirstWeek.Claim")
		end
		if Missions.phase() == "ready" then
			claim("starter missions", "missions", "Missions.Claim")
		end
		if (attr("AwayPay") or 0) > 0 and due("away", 30) then
			R["Pens.Collect"]:FireServer()
			print("[jump] collected the away cash")
		end
	end
	if on.Pass then
		for _, kind in { "Hourly", "Daily" } do
			for _, q in Pass.quests(kind) do
				if q.done and not q.claimed then
					claim(kind .. " quest " .. q.stat, kind .. q.index, "SeasonPass.ClaimQuest", kind, q.index)
				end
			end
		end
		if Pass.tierClaim() then
			claim("pass rewards", "pass", "SeasonPass.ClaimAll")
		end
	end
	if on.Workshop then
		local recipe, state = Workshop.current(save().workshop.days, workspace:GetServerTimeNow())
		if recipe and state and Workshop.sets(recipe, state) >= 1 then
			claim("the " .. recipe.name, "build", "Workshop.Build")
		end
	end
end

-- farm -----------------------------------------------------------------------
local mountFails, tipSeen = 0, nil
local function train(untilAt)
	if Catalog.atMax(save().balance) then
		note("MAX power, nothing left to train")
		task.wait(0.5)
		return
	end
	if not sit() then
		note("waiting for your plot")
		task.wait(0.5)
		return
	end
	buyPress()
	step("training")
	if not attr("OnBeam") then
		if (attr("Holding") or 0) > 0 then
			call("Backpack.Hold", 0)
		end
		if call("Beams.Mount") then
			mountFails = 0
			waitFor(function()
				return attr("OnBeam")
			end, 1)
		else
			mountFails += 1
			if mountFails == 12 then
				warn("[jump] the leg press does not take us, holding:", tostring(attr("Holding")))
			end
			task.wait(jitter(0.6)) -- the server takes 2 a second
			return
		end
	end
	local delay = jitter(TAP_DELAY, 0.3)
	repeat
		local tip = attr("BalanceTip")
		if tip and tip ~= tipSeen and workspace:GetServerTimeNow() - tip >= delay then
			tipSeen = tip
			delay = jitter(TAP_DELAY, 0.3)
			R["Beams.Tap"]:FireServer()
		end
		task.wait(0.05)
	until os.clock() >= untilAt or not running or not on.Train or not attr("OnBeam")
end

local BODY = { "Jump", "Train", "Workshop", "BuyPress", "BuyShoes", "Fuse", "SellWeak", "Bounties", "Gifts" }
local function bodyWanted()
	for _, k in BODY do
		if on[k] then
			return true
		end
	end
	return false
end
local function farmStep()
	if not bodyWanted() then
		if mark ~= "idle" then
			offPress()
			getUp()
			note("idle")
		end
		step("idle")
		task.wait(0.3)
		return
	end
	if not rootPart() then
		step("no character")
		note("waiting for your character")
		task.wait(0.5)
		return
	end
	local gui = player:FindFirstChild("PlayerGui")
	if attr("Walking") or gui and gui:FindFirstChild("Walk") then
		if not clearGameJump() then
			task.wait(1)
			return
		end
	end
	if os.clock() >= nextAt - 0.25 then
		local part = partWanted()
		if part then
			getPart(part)
			return
		elseif on.Jump and not holdForWave() then
			note("jumping")
			jump()
			return
		end
	end
	local left = nextAt - os.clock()
	if (left > 2 or not on.Jump) and errand() then
		return
	end
	if on.Train then
		if not on.Jump or left > 0.6 then
			note(on.Jump and "training until the next jump" or "training")
		end
		train(left > 0.6 and nextAt - 0.3 or os.clock() + 0.7)
	elseif on.BuyPress and not on.Train and Catalog.nextUpgrade("beam", save()) then
		local up = Catalog.nextUpgrade("beam", save())
		if up.price <= save().cash and ready(up.key) and (left > 1.5 or not on.Jump) and sit() then
			buyPress()
			getUp()
		end
		task.wait(0.2)
	else
		step("waiting")
		task.wait(0.1)
	end
end

task.spawn(function()
	while running do
		local ok, err = pcall(farmStep)
		if not ok then
			warn("[jump] farm step threw:", err)
			task.wait(2)
		end
	end
end)

-- equip, pen and claims: none of these move the character
task.spawn(function()
	while running do
		for _, row in { { "equip", equipPass }, { "pen", penPass }, { "claims", claimPass } } do
			if running then
				local ok, err = pcall(row[2])
				if not ok and due("warn " .. row[1], 60) then
					warn(("[jump] %s pass threw:"):format(row[1]), err)
				end
			end
		end
		task.wait(jitter(PASS_EVERY))
	end
end)

-- anti-AFK: press a key nothing is bound to
task.spawn(function()
	while running do
		pcall(function()
			VirtualInput:SendKeyEvent(true, Enum.KeyCode.F13, false, game)
			task.wait(0.1)
			VirtualInput:SendKeyEvent(false, Enum.KeyCode.F13, false, game)
		end)
		local t0 = os.clock()
		while running and os.clock() - t0 < AFK_EVERY do
			task.wait(1)
		end
	end
end)

-- watchdog: a parked farm thread cannot report itself
task.spawn(function()
	while running do
		task.wait(5)
		if mark ~= "idle" and os.clock() - markAt > 40 then
			warn(("[jump] stuck %ds at: %s"):format(math.floor(os.clock() - markAt), mark))
			task.wait(15)
		end
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Jump for Animals", statusBar = true })
if not Window then
	running = false
	for _, c in conns do
		c:Disconnect()
	end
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

local Tab = Window:AddTab("Main", "rabbit")
local Farm = Tab:AddLeftGroupbox("Farm", "rabbit")
toggle(Farm, "Jump", "Auto jump", "A perfect jump with no cutscene, one catch about every 7.5s.")
toggle(Farm, "Train", "Auto train", "Trains on your leg press and takes the x2. With Auto jump on it trains between the jumps.")
toggle(Farm, "Workshop", "Santa's Workshop parts", "Every 5 minutes: jumps to the biome where a part dropped, if your power reaches it, and builds the toy when you have all five.")
toggle(Farm, "Lucky", "Use Lucky Jumps", "Uses the Lucky Jumps you already own, one per jump. Never buys any.")
on.Toast = true -- Default = true does not fire the callback
Farm:AddToggle("Toast", {
	Text = "显示已捕获项",
	Tooltip = "每次捕获显示一条消息：动物和收益。",
	Default = true,
	Callback = function(state)
		on.Toast = state
	end,
})

local Buy = Tab:AddRightGroupbox("Buy", "shopping-cart")
toggle(Buy, "BuyPress", "Leg press", "The next one as soon as you can pay: power decides how far you jump. Cash only.")
toggle(Buy, "BuyShoes", "Shoes", "The best pair for up to half your cash; skips the pairs between. Better odds of rare animals.")
toggle(Buy, "BuyPen", "Pen slots", "Two more animals earning per level, for up to half your cash.")

local Pets = Tab:AddRightGroupbox("Animals", "paw-print")
toggle(Pets, "EquipBest", "Equip best", "Puts your best earners in the pen whenever the bag holds a better one.")
toggle(Pets, "Fuse", "Fuse spares", "Feeds bag duplicates to the best one of the same animal, at 60% chance or better. A star doubles its income. The spares are used up either way.")
toggle(Pets, "SellWeak", "Sell the weakest", "Sells bag animals that earn less than the weakest in your full pen. Never ones with stars or event pets. Cannot be undone.")
Pets:AddInput("BagKeep", {
	Text = "保留在背包",
	Tooltip = "仅当动物数高于此值时出售。",
	Default = tostring(BAG_KEEP),
	Numeric = true,
	Finished = true,
	Callback = function(value)
		BAG_KEEP = math.floor(math.clamp(tonumber(value) or 40, 0, 1000))
	end,
})

local Claims = Tab:AddLeftGroupbox("Claims", "gift")
toggle(Claims, "Gifts", "Gifts and dailies", "Playtime gifts, first week, today's advent door, starter missions, away cash.")
toggle(Claims, "Bounties", "Bounties", "Collects from the Bounty Hunter once you caught the animal.")
toggle(Claims, "Pass", "Season pass", "Claims finished quests and the rewards they unlock.")

local nowNote, nextStrip = "idle", 0
table.insert(
	conns,
	RunService.Heartbeat:Connect(function()
		if pending.now then
			nowNote, pending.now = pending.now, nil
		end
		if pending.toast then
			local text = pending.toast
			pending.toast = nil
			pcall(function()
				Events.Toast:Fire(text, "Reward")
			end)
		end
		local t = os.clock()
		if t < nextStrip then
			return
		end
		nextStrip = t + 0.5
		local d = save()
		pcall(Window.SetStatus, Window, {
			{ "Power", Format.number(d and d.balance or 0) },
			{ "Income", money(income()) .. "/s" },
			{ "Caught", ("%d (best %s, %s/s)"):format(stats.caught, stats.bestName, money(stats.best)) },
			{ "Parts", tostring(stats.parts) },
			{ "Now", nowNote },
		})
	end)
)

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("JumpForAnimals", {})

-- close ----------------------------------------------------------------------
local function stopAll()
	if not running then
		return
	end
	running = false
	table.clear(on)
	-- a jump past its start still closes itself, and needs these for up to 5s
	task.delay(7, function()
		for _, c in conns do
			c:Disconnect()
		end
	end)
	offPress()
	getUp()
end

Library:OnUnload(function()
	stopAll()
	getgenv().jumpAnimalsStop = nil
end)

getgenv().jumpAnimalsStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().jumpAnimalsStop = nil
end
