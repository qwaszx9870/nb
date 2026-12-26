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

--[[ Jump for Cases -- kicks for cases, carries them home past the wave, opens them, lifts between (93545804988403)

     FARM      : one kick per lap, all of it the game's own controller driven by us:
                     server jump-zone TP -> KickAuto.press() -> KickAuto.lock() at the
                     bar's peak (Perfect) -> 50 BoostKick clicks in the air -> the case
                     drops -> skip its cutscene -> glide home holding it -> safeClaim.
                 The case pool is the server's: it computes the landing from your
                 KickPower and the boosts, and a spoofed `landed` position is ignored. So
                 distance (= rarer cases) is Strength, which is LIFT and better weights.
                 The wave that chases you home is CLIENT-reported (`waveHit`), and the
                 client skips the report while you stand in workspace.Zones.CollectZone,
                 so that part is pinned onto you, locally, for the whole carry. The claim
                 itself is the server's: it checks your real position (refused from the
                 landing, accepted around Z 360 on the way back).
                 The carry home is a glide at CARRY_FACTOR x your WalkSpeed. Holding a case
                 the server speed-checks you and kills you when you outrun it: 75 studs/s
                 at WalkSpeed 51 held, 150 and 105 were pulled back and died. A pull-back
                 lowers the factor for the rest of the session.
                 The check scales with WalkSpeed: after speed upgrades 172 studs/s held.
     LIFT      : holds the barbell (hotbar 1) for LIFT seconds between kicks, or in 30s
                 chunks when FARM is off. Strength ticks server-side while it is held.
                 RequestSelectHotbar TOGGLES (re-sending 1 puts the barbell away), and the
                 server refuses it during a kick session and while a spin UI is open
                 (_SpinUIOpen, a case reveal or the wheel).
     TRAIN     : answers the rhythm circles the server spawns while you lift (OsuTrain
                 spawn -> hit at the ring's close). The combo speeds the lift ticks up:
                 149 Strength/s at combo 30 against 71 plain. Faked ids do nothing.
     OPEN      : opens the ticked case kinds between kicks, RequestOpenCase -> CaseOpened ->
                 RequestRevealComplete after REVEAL_AFTER (the spin is 8s; the early
                 complete is accepted).
     COLLECT   : the game's own server-side Auto Collect (you own it). Put back at unload.
     REBIRTH   : RequestRebirth between kicks once KickPower meets the rebirth panel's
                 "x/y Jump Power". The game's own Auto Rebirth setting is kept off while
                 this runs: it fires mid-flight, teleports you to base and wastes the lap.
     WEIGHTS   : buys the most expensive cash barbell you can afford above the one you hold;
                 the shop is not sequential (Copper bought straight from Basic).
     SPEED     : RequestSpeedUpgrade +26 units when it costs under SPEED_SHARE of your cash.
                 More WalkSpeed is a faster carry home.
     LEVEL     : RequestSlotLevel on the placed pet whose next level is cheapest, one level
                 at a time, priced from its Slots["Slot N"] sign ("$263B | Lvl 21 > Lvl 22").
                 The game's MAX button (RequestSlotLevelMax) took slot 1 from 21 to 27 and
                 doubled income, but spends everything on one pet. The $100M base sign
                 (RequestBaseUpgrade, a cash multiplier) showed nothing in one probe: unwired.
     PLACE BEST / FREEBIES : the game's Place Best button; daily, free wheel, offline,
                 index gems, perm quest, on a slow beat.

     Probed and dead: collect spam (pays only what accrued), landing spoof, the server
     jump-zone TP while holding a case (ignored), faked OsuTrain ids, glide >= 105 studs/s
     while carrying. Paid, never wired: respawn-keep-case (ad / Robux), Robux barbells,
     the 600x / skip-rebirth products.

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().jumpCasesStop() ]]

-- config ---------------------------------------------------------------------
local CARRY_FACTOR = 1.45 -- carry glide = this x WalkSpeed. 1.47 held, 2.9 was pulled back and killed. Lower if carries die
local CARRY_FLOOR = 1.0 -- pull-backs never take the factor below this
local CARRY_BACKOFF = 0.85 -- factor x this per pull-back
local TRAVEL_SPEED = 300 -- empty-handed glide back to the hub; 3000 held in the movement ladder, no carry check without a case
local SLACK = 6 -- studs off the last written position, 3 frames running, = pulled back
local HOME = Vector3.new(207.25, 26, 100) -- the jump zone pad, behind the client's safezone (Z 122.75)
local BOOSTS = 50 -- the server's boostMaxClicks
local BOOST_GAP = 0.1 -- the server's boostMinInterval is 0.09
local PEAK_WINDOW = 0.03 -- seconds either side of the bar's peak; Perfect is the top 8%
local ZONE_WAIT = 5 -- the jump-zone TP must put you in the kick zone inside this
local TAKEOFF_WAIT = 14 -- press -> flight; the windup animation is ~4-6s
local LAND_WAIT = 120 -- flight -> case `begin`, cap. A strong kick laps the track: 40s was too short at 182M Strength
local HANDOFF_WAIT = 15 -- `begin` -> the case in your hands (0.05s once the cutscene is skipped)
local CLAIM_WAIT = 8 -- home -> the case counted
local LIFT_SECS = 20 -- default lift between kicks
local REVEAL_AFTER = 1.0 -- open -> RequestRevealComplete
local OPEN_WAIT = 3 -- the CaseOpened reply must land inside this
local ECON_EVERY = 5 -- weights / speed / place best beat
local LEVEL_BURST = 20 -- pet levels bought per beat at most, cheapest slot each time
local LEVEL_GAP = 0.25 -- between RequestSlotLevel calls; the slot sign reprices inside this
local FREEBIE_EVERY = 120
local PLACE_EVERY = 30
local SPEED_SHARE = 0.1 -- a speed upgrade may cost at most this share of your cash, so the next barbell is not starved
local SPEED_TILE = 7 -- SpeedUpgradesConfig.Tiles[7] = Run26, the cash tile (+26 units)
local STUCK_AFTER = 90 -- the watchdog says so when the worker sits on one step this long

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().jumpCasesStop then
	getgenv().jumpCasesStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[jumpcases]", ...)
end
local said = {}
local function first(key, ...) -- one line per unproven branch the first time it runs
	if not said[key] then
		said[key] = true
		log(key, ...)
	end
end

-- The strip is drained from a Heartbeat: a loop thread writing to the window throws
-- "lacking capability Plugin" after its first task.wait.
local pending, lastSaid = nil, nil
local function say(msg)
	pending = msg
	if msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

local SUFFIX = { "K", "M", "B", "T", "Qd", "Qn", "Sx", "Sp", "Oc", "No", "De" }
local function fmt(n)
	n = tonumber(n) or 0
	if math.abs(n) < 1000 then
		return tostring(math.floor(n))
	end
	local i = math.min(math.floor(math.log10(math.abs(n)) / 3), #SUFFIX)
	return ("%.1f%s"):format(n / 10 ^ (i * 3), SUFFIX[i])
end
assert(fmt(999) == "999" and fmt(1500) == "1.5K" and fmt(2.5e9) == "2.5B")

local MONEY_SUFFIX = { K = 1e3, M = 1e6, B = 1e9, T = 1e12, Qd = 1e15, Qn = 1e18, Sx = 1e21, Sp = 1e24, Oc = 1e27, No = 1e30, De = 1e33 }
local function money(text) -- "$263B" / "5K" -> number, anything else -> nil
	local num, suf = tostring(text):gsub("[%$,%s]", ""):match("^(%d*%.?%d+)(%a*)$")
	if not num then
		return nil
	end
	if suf == "" then
		return tonumber(num)
	end
	return MONEY_SUFFIX[suf] and tonumber(num) * MONEY_SUFFIX[suf] or nil
end
assert(money("$263B") == 263e9 and money("$2.9T") == 2.9e12 and money("5K") == 5000 and money("Lvl 2") == nil)

-- world ----------------------------------------------------------------------
local Remotes = ReplicatedStorage:WaitForChild("Remotes", 15)
local R = {}
for _, n in ipairs({
	"RequestTopHubTeleport", "BoostKick", "FallRewardEvent", "RespawnPrompt", "RequestSelectHotbar",
	"OsuTrain", "RequestOpenCase", "CaseOpened", "RequestRevealComplete", "RequestSetSetting",
	"RequestBuyWeight", "RequestEquipWeight", "RequestSpeedUpgrade", "RequestSlotLevel", "RequestRebirth", "BasePetsRequest", "RequestDailyClaim", "RequestSpinWheel",
	"RequestClaimOffline", "RequestClaimAllIndexGems", "RequestClaimPermQuest", "SpinUIState",
}) do
	R[n] = Remotes:FindFirstChild(n)
	if not R[n] then
		log("WARN remote missing:", n)
	end
end
local OsuCfg = require(ReplicatedStorage:WaitForChild("OsuTrainConfig"))
local WeightsConfig = require(ReplicatedStorage:WaitForChild("WeightsConfig"))
local SpeedCfg = require(ReplicatedStorage:WaitForChild("SpeedUpgradesConfig"))

local function A(k)
	return player:GetAttribute(k)
end
local function fire(name, ...)
	local r = R[name]
	if r then
		return pcall(r.FireServer, r, ...)
	end
	return false
end
-- InvokeServer has no timeout: fire it on its own thread and give up on a clock
local function invokeTimed(name, secs, ...)
	local r, done, res = R[name], false, nil
	if not r then
		return nil
	end
	local args = table.pack(...)
	task.spawn(function()
		local ok, v = pcall(r.InvokeServer, r, table.unpack(args, 1, args.n))
		res, done = ok and v or nil, true
	end)
	local t = os.clock()
	while not done and os.clock() - t < secs do
		task.wait(0.1)
	end
	return res
end

local function kickAuto()
	local env = getrenv and getrenv()
	return env and env._G and env._G.KickAuto -- the game's own auto-kick handle (a LocalScript's _G)
end
local function root()
	local c = player.Character
	return c and c:FindFirstChild("HumanoidRootPart"), c and c:FindFirstChildOfClass("Humanoid")
end
local function holding()
	return (A("_HoldingCase") or "") ~= ""
end

-- Every Cases_<Kind> attribute is a case count. A mutated drop gets its own key, made at runtime
-- (Cases_BlackHole_MUT_Lava) and opened by that key, so counts are read live, never from a list.
local function baseKind(key)
	return key:match("^(.-)_MUT_") or key
end
assert(baseKind("BlackHole_MUT_Lava") == "BlackHole" and baseKind("Void") == "Void")
local CASE_KEYS = {} -- base kinds, for the dropdown
for k in pairs(player:GetAttributes()) do
	if k:sub(1, 6) == "Cases_" and not k:find("_MUT_") then
		CASE_KEYS[#CASE_KEYS + 1] = k:sub(7)
	end
end
table.sort(CASE_KEYS)
local function heldCases() -- key -> count, every case kind you hold right now
	local out = {}
	for k, v in pairs(player:GetAttributes()) do
		if k:sub(1, 6) == "Cases_" and (tonumber(v) or 0) > 0 then
			out[k:sub(7)] = tonumber(v)
		end
	end
	return out
end
local function caseTotal()
	local n = 0
	for _, v in pairs(heldCases()) do
		n += v
	end
	return n
end

-- state ----------------------------------------------------------------------
local on = { farm = false, lift = false, train = false, open = false, rebirth = false, weights = false, speed = false, level = false, place = false, free = false }
local liftSecs = LIFT_SECS
local caseOn = {} -- kind -> true
local stats = { cases = 0, lost = 0, kicks = 0, opened = 0, bought = 0, speed = 0, levels = 0, last = "-" }
local carryFactor = CARRY_FACTOR
local crumb, crumbAt = "idle", os.clock()
local function step(s)
	crumb, crumbAt = s, os.clock()
end

local function declineOffer()
	if A("_RespawnOffer") then
		fire("RespawnPrompt", { kind = "decline" }) -- the free answer; keeping the case is an ad / Robux
		local t = os.clock()
		while A("_RespawnOffer") and os.clock() - t < 3 do
			task.wait(0.1)
		end
	end
end

-- glide ----------------------------------------------------------------------
-- Per-Heartbeat lerp with velocity zeroed. 3 frames more than SLACK studs off the position we
-- wrote last = the server pulled us back: slow down and keep going from where it put us.
local function glideTo(target, speed, alive, onPull)
	local hrp = root()
	if not hrp then
		return false, "no character"
	end
	local pos, bad = hrp.Position, 0
	local deadline = os.clock() + (target - pos).Magnitude / math.max(speed, 1) * 3 + 10
	while alive() and os.clock() < deadline do
		local dt = RunService.Heartbeat:Wait()
		if not hrp.Parent then
			return false, "no character"
		end
		local cur = hrp.Position
		bad = ((cur - pos).Magnitude > SLACK) and bad + 1 or 0
		if bad >= 3 then
			speed, pos, bad = onPull(speed), cur, 0
		end
		local d = target - pos
		if d.Magnitude < 4 then
			return true
		end
		pos += d.Unit * math.min(d.Magnitude, speed * dt)
		hrp.CFrame = CFrame.new(pos) * hrp.CFrame.Rotation
		hrp.AssemblyLinearVelocity = Vector3.zero
	end
	return false, alive() and "glide timed out" or "stopped"
end

-- farm -----------------------------------------------------------------------
local began -- the server's FallRewardEvent `begin` for us: the case drop
local farmConns = {}
table.insert(farmConns, R.FallRewardEvent.OnClientEvent:Connect(function(m)
	if type(m) == "table" and m.player == player and m.kind == "begin" then
		began = m
		if on.farm then
			fire("FallRewardEvent", { kind = "waveCutsceneDone" }) -- skips the 8s case spin
		end
	end
end))

local function withZonePinned(fn)
	-- the client reports the wave unless you are inside CollectZone: keep the (local) part on you
	local zones = workspace:FindFirstChild("Zones")
	local cz = zones and zones:FindFirstChild("CollectZone")
	if not (cz and cz:IsA("BasePart")) then
		first("WARN no workspace.Zones.CollectZone: the wave will get you on the way home")
		return fn()
	end
	local cf, size = cz.CFrame, cz.Size
	local pin = RunService.Heartbeat:Connect(function()
		local hrp = root()
		if hrp then
			cz.CFrame = hrp.CFrame
			cz.Size = Vector3.new(40, 40, 40)
		end
	end)
	local ok, a, b = pcall(fn)
	pin:Disconnect()
	cz.CFrame, cz.Size = cf, size
	if not ok then
		error(a, 0)
	end
	return a, b
end

local function carryHome(alive)
	local hrp, hum = root()
	if not hrp then
		return false, "no character"
	end
	local t = os.clock()
	while (hrp.Anchored or hum.WalkSpeed == 0) and os.clock() - t < 5 do
		task.wait() -- the landing anchors you until the hand-off releases you
	end
	local speed = math.max(hum.WalkSpeed, 16) * carryFactor
	step(("carrying %s home at %d studs/s"):format(A("_HoldingCase") or "?", speed))
	local ok, why = glideTo(HOME, speed, alive, function(s)
		carryFactor = math.max(CARRY_FLOOR, carryFactor * CARRY_BACKOFF)
		log(("pulled back at %d studs/s carrying; factor now %.2f"):format(s, carryFactor))
		return s * CARRY_BACKOFF
	end)
	return ok, why
end

local function kickOnce(alive)
	declineOffer()
	local KA = kickAuto()
	if not KA then
		say("WARN the game's KickAuto handle is missing (getrenv()._G.KickAuto)")
		task.wait(3)
		return
	end
	local hrp = root()
	if not hrp then
		task.wait(1)
		return
	end
	local before = caseTotal()
	if holding() then
		stats.last = tostring(A("_HoldingCase"))
		first("resuming a carry already in hand")
	else
		step("to the jump zone")
		fire("RequestSelectHotbar", 0)
		if not KA.state().inZone then
			fire("RequestTopHubTeleport", { kind = "jumpzone" })
			local t = os.clock()
			while not KA.state().inZone and os.clock() - t < ZONE_WAIT and alive() do
				task.wait(0.1)
			end
		end
		if not KA.state().inZone then
			say("not in the kick zone after the TP (respawn offer, a cutscene?); retrying")
			task.wait(2)
			return
		end
		step("kick bar")
		began = nil
		KA.press()
		local t = os.clock()
		while not KA.state().minigameActive and os.clock() - t < 3 do
			task.wait()
		end
		local s = KA.state()
		if not s.minigameActive then
			say("the kick bar did not open; retrying")
			task.wait(1)
			return
		end
		local f = tonumber(s.oscFreq) or 1.1
		-- triangle wave, period 2f, full at t mod 2f == f (KickController's bar)
		t = os.clock()
		while math.abs((os.clock() - s.startTime) % (2 * f) - f) >= PEAK_WINDOW and os.clock() - t < 5 do
			task.wait()
		end
		pcall(KA.lock)
		stats.kicks += 1
		step("takeoff")
		hrp = root()
		t = os.clock()
		while hrp and hrp.Parent and hrp.Position.Z < 140 and os.clock() - t < TAKEOFF_WAIT and alive() do
			task.wait()
		end
		step("flying, boosting")
		local boosts, grounded = 0, nil
		while not began and os.clock() - t < LAND_WAIT and alive() do
			if A("_IsKicking") then
				grounded = nil
				if boosts < BOOSTS then
					fire("BoostKick")
					boosts += 1
				end
			else
				grounded = grounded or os.clock()
				if os.clock() - grounded > 8 then
					break -- down for 8s with no case: this kick paid nothing
				end
			end
			task.wait(BOOST_GAP)
		end
		if not began then
			say("no case dropped after the kick (landed nowhere?)")
			return
		end
		stats.last = tostring(began.winningKey or began.rarity)
	end
	local ok, why = withZonePinned(function()
		step("waiting for the hand-off")
		local t = os.clock()
		while not holding() and os.clock() - t < HANDOFF_WAIT and alive() do
			task.wait()
		end
		if not holding() then
			return false, "the case never reached your hands"
		end
		local done, w = carryHome(alive)
		if not done then
			return false, w
		end
		step("claiming")
		t = os.clock()
		while holding() and os.clock() - t < CLAIM_WAIT do
			task.wait(0.1)
		end
		return not holding(), holding() and "home, but the claim was not taken" or nil
	end)
	local got = caseTotal() - before
	if got > 0 then
		stats.cases += got
		local h = root()
		say(("banked %s x%d (%d this session, %d lost) at Z %d"):format(stats.last, got, stats.cases, stats.lost, h and h.Position.Z or -1))
	elseif alive() then
		stats.lost += 1
		say(("lost the %s case: %s (KickPower %s, carry factor %.2f)"):format(
			stats.last, tostring(why or (ok and "no count change" or "?")), fmt(A("KickPower")), carryFactor))
		declineOffer()
	end
end

-- lift -----------------------------------------------------------------------
local function lifting()
	return A("_AuraLifting") == true
end
local function holdBarbell()
	local t0 = os.clock()
	while A("_InKickSession") and os.clock() - t0 < 6 do
		task.wait(0.2) -- the hotbar is refused until the server closes the kick session
	end
	-- ...and while a spin UI (case reveal, wheel) is open: the client reports it with SpinUIState
	t0 = os.clock()
	while A("_SpinUIOpen") and os.clock() - t0 < 4 do
		task.wait(0.2)
	end
	if A("_SpinUIOpen") then
		first("closing a lingering spin UI so the barbell can come out")
		fire("SpinUIState", "background", false)
		fire("SpinUIState", false)
		task.wait(0.5)
	end
	for _ = 1, 3 do
		if lifting() then
			return true
		end
		-- the select TOGGLES: re-sending 1 while slot 1 is active puts the barbell away
		if A("ActiveHotbar") == 1 then
			fire("RequestSelectHotbar", 0)
			task.wait(0.5)
		end
		fire("RequestSelectHotbar", 1) -- slot 1 is the barbell
		local t = os.clock()
		while not lifting() and os.clock() - t < 3 do
			task.wait(0.1)
		end
	end
	local h = root()
	first(("WARN hotbar 1 did not start lifting (hotbar %s, kick session %s, holding %s, Z %d)"):format(
		tostring(A("ActiveHotbar")), tostring(A("_InKickSession")), tostring(A("_HoldingCase")), h and h.Position.Z or -1))
	return lifting()
end
local function liftFor(secs, alive)
	local hrp = root()
	if hrp and hrp.Position.Z > HOME.Z + 40 and not holding() then
		step("back to the hub to lift")
		glideTo(HOME, TRAVEL_SPEED, alive, function(s)
			return s * 0.7
		end)
	end
	if not holdBarbell() then
		task.wait(1)
		return
	end
	local s0, t = tonumber(A("Strength")) or 0, os.clock()
	while alive() and os.clock() - t < secs do
		step(("lifting (%s Strength, %s/s)"):format(fmt(A("Strength")), fmt(((tonumber(A("Strength")) or 0) - s0) / math.max(1, os.clock() - t))))
		task.wait(1)
		if not lifting() then
			holdBarbell()
		end
	end
end

local trainConn
local function setTrain(state)
	on.train = state
	if trainConn then
		trainConn:Disconnect()
		trainConn = nil
	end
	if state and R.OsuTrain then
		trainConn = R.OsuTrain.OnClientEvent:Connect(function(m)
			if type(m) == "table" and m.kind == "spawn" and m.id ~= nil then
				local life = math.max(0.2, tonumber(m.life) or OsuCfg.LIFE_BASE)
				task.delay(life * OsuCfg.APPROACH_AT + 0.03, function() -- the ring closes here
					if on.train then
						fire("OsuTrain", { kind = "hit", id = m.id })
					end
				end)
			end
		end)
	end
end

-- open -----------------------------------------------------------------------
local lastReveal
local openConn = R.CaseOpened and R.CaseOpened.OnClientEvent:Connect(function(m)
	if type(m) == "table" and m.RevealId then
		lastReveal = m
	end
end)
local function openSome(alive, cap)
	local n = 0
	for kind in pairs(heldCases()) do
		while caseOn[baseKind(kind)] and (tonumber(A("Cases_" .. kind)) or 0) > 0 and n < cap and alive() and not holding() do
			step("opening " .. kind)
			lastReveal = nil
			local have = tonumber(A("Cases_" .. kind)) or 0
			fire("RequestOpenCase", kind)
			local t = os.clock()
			while not lastReveal and os.clock() - t < OPEN_WAIT do
				task.wait()
			end
			if not lastReveal then
				say(("opening %s got no reply; skipping it this lap"):format(kind))
				return n
			end
			task.wait(REVEAL_AFTER)
			fire("RequestRevealComplete", { id = lastReveal.RevealId })
			n += 1
			stats.opened += 1
			say(("opened %s -> %s (%s)"):format(kind, tostring(lastReveal.Brainrot), tostring(lastReveal.Mutation)))
			t = os.clock()
			while ((tonumber(A("Cases_" .. kind)) or 0) >= have or A("_OpeningCase")) and os.clock() - t < 2 do
				task.wait(0.1)
			end
		end
	end
	return n
end

-- rebirth ----------------------------------------------------------------------
-- The requirement is the rebirth panel's "37.2K/5K Jump Power"; RequestRebirth also teleports you
-- to base (RebirthTeleport), which is why it only runs here, between kicks.
local function rebirthNeed()
	local ok, label = pcall(function()
		return player.PlayerGui.Game.Frames.Rebirth.Content.BarFrame.Bar.Amount.Text
	end)
	local need = ok and tostring(label):match("/%s*([^%s]+)%s+Jump")
	return need and money(need)
end
local function rebirthIfReady()
	local need = rebirthNeed()
	local kp = tonumber(A("KickPower")) or 0
	if not need then
		first("WARN rebirth requirement label not found; auto rebirth idle")
		return
	end
	if kp < need then
		return
	end
	step("rebirthing")
	local r0 = tonumber(A("Rebirths")) or 0
	fire("RequestRebirth", { mode = "rebirth" })
	local t = os.clock()
	while (tonumber(A("Rebirths")) or 0) == r0 and os.clock() - t < 4 do
		task.wait(0.1)
	end
	if (tonumber(A("Rebirths")) or 0) > r0 then
		say(("rebirth %d (Jump Power %s, needed %s)"):format(A("Rebirths"), fmt(kp), fmt(need)))
		task.wait(1.5) -- let the RebirthTeleport land before the next jump-zone TP
	else
		say("rebirth refused at Jump Power " .. fmt(kp) .. " / " .. fmt(need))
	end
end

-- worker: the one thread that uses the character --------------------------------
local workerGen = 0
local function worker()
	workerGen += 1
	local mine = workerGen
	local function alive()
		return workerGen == mine and (on.farm or on.lift or on.open or on.rebirth)
	end
	local function farming()
		return alive() and on.farm
	end
	local function liftingOn()
		return alive() and on.lift
	end
	task.spawn(function()
		while alive() do
			local ok, err = pcall(function()
				if on.open then
					openSome(alive, 50)
				end
				if on.farm then
					kickOnce(farming)
				end
				if on.rebirth and not holding() then
					rebirthIfReady()
				end
				if on.lift and alive() then
					-- farm off: 30s chunks, so opening still gets a turn between them
					liftFor(on.farm and liftSecs or 30, liftingOn)
				elseif not on.farm then
					step("waiting for cases to open")
					task.wait(2)
				end
			end)
			if not ok then
				say("WARN worker: " .. tostring(err))
				task.wait(2)
			end
		end
		if workerGen == mine then
			step("idle")
		end
	end)
end
local function restartWorker()
	if on.farm or on.lift or on.open or on.rebirth then
		worker()
	else
		workerGen += 1
		step("idle")
	end
end

-- econ: position-free spends and claims --------------------------------------------
local orig = { collect = A("_AutoCollectEnabled") == true, rebirth = A("AutoRebirthOn") == true }
local function setSetting(key, value)
	fire("RequestSetSetting", { key = key, value = value })
end

local function weightIndex(name)
	for i, k in ipairs(WeightsConfig.Order) do
		if k == name then
			return i
		end
	end
	return 0
end
local weightBackoff = 0
local function buyWeight()
	if os.clock() < weightBackoff or A("_InKickSession") then
		return -- the equip is refused during a kick session (Radioactive bought mid-carry stayed unequipped)
	end
	local cash = tonumber(A("Cash")) or 0
	local cur = weightIndex(A("EquippedWeight"))
	local best
	for i = #WeightsConfig.Order, cur + 1, -1 do
		local w = WeightsConfig.Get(WeightsConfig.Order[i])
		if w and tonumber(w.Price) and w.Price > 0 and w.Price <= cash then
			best = WeightsConfig.Order[i]
			break
		end
	end
	if best then
		fire("RequestBuyWeight", { key = best })
		local t = os.clock()
		while A("EquippedWeight") ~= best and os.clock() - t < 2 do
			task.wait(0.1)
		end
		if A("EquippedWeight") ~= best then
			-- a buy does not always equip (Copper did, Sand did not); an owned one equips by key
			fire("RequestEquipWeight", { key = best })
			t = os.clock()
			while A("EquippedWeight") ~= best and os.clock() - t < 2 do
				task.wait(0.1)
			end
		end
		if A("EquippedWeight") == best then
			stats.bought += 1
			say("bought and equipped " .. best)
		else
			say("the shop did not take " .. best .. "; retrying in a minute")
			weightBackoff = os.clock() + 60
		end
	end
end
local speedBackoff = 0
local function buySpeed()
	if os.clock() < speedBackoff then
		return
	end
	local n = tonumber(A("SpeedUpgrades")) or 0
	local ok, cost = pcall(SpeedCfg.TotalCost, n, 26)
	cost = ok and tonumber(cost) or nil
	if not cost or cost > (tonumber(A("Cash")) or 0) * SPEED_SHARE then
		return
	end
	fire("RequestSpeedUpgrade", { index = SPEED_TILE, introFree = false })
	local t = os.clock()
	while (tonumber(A("SpeedUpgrades")) or 0) == n and os.clock() - t < 3 do
		task.wait(0.1)
	end
	if (tonumber(A("SpeedUpgrades")) or 0) > n then
		stats.speed += 1
		first("speed upgrades buying: +26 for " .. fmt(cost))
	else
		speedBackoff = os.clock() + 60 -- capped, or the server's price differs from the config
		first("a speed upgrade was refused; backing off a minute at a time")
	end
end
-- Each Floors.*.Slots["Slot N"] sign reads "$263B | Lvl 21 > Lvl 22": its next level's price.
local function slotPrices()
	local plot = workspace:FindFirstChild("Plots") and workspace.Plots:FindFirstChild("Plot" .. tostring(A("BasePlot")))
	local out = {}
	if not plot then
		return out
	end
	for _, d in ipairs(plot:GetDescendants()) do
		local g = d:GetAttribute("_GlobalSlot")
		if g and d.Name:match("^Slot %d+$") then
			local price, lvl
			for _, t in ipairs(d:GetDescendants()) do
				if t:IsA("TextLabel") then
					price = price or money(t.Text)
					lvl = lvl or t.Text:match("^Lvl %d+")
				end
			end
			if price and lvl then -- no "Lvl a > Lvl b" = empty slot, maxed, or a paid pet
				out[#out + 1] = { slot = g, price = price }
			end
		end
	end
	table.sort(out, function(a, b)
		return a.price < b.price
	end)
	return out
end

local function levelPets()
	for _ = 1, LEVEL_BURST do
		local cheapest = slotPrices()[1]
		if not cheapest or cheapest.price > (tonumber(A("Cash")) or 0) then
			return
		end
		fire("RequestSlotLevel", { slot = cheapest.slot })
		stats.levels += 1
		first("levelling pets", ("(first: slot %d for %s)"):format(cheapest.slot, fmt(cheapest.price)))
		task.wait(LEVEL_GAP)
	end
end

local lastPlace, lastFree = 0, 0
local function freebies()
	if A("Daily_Claimable") then
		fire("RequestDailyClaim")
	end
	fire("RequestSpinWheel", { mode = "free" })
	fire("RequestClaimOffline")
	fire("RequestClaimAllIndexGems")
	task.spawn(invokeTimed, "RequestClaimPermQuest", 5, {})
end

local econGen = 0
local function econ()
	econGen += 1
	local mine = econGen
	task.spawn(function()
		while econGen == mine and (on.weights or on.speed or on.level or on.place or on.free) do
			pcall(function()
				if on.weights then
					buyWeight()
				end
				if on.speed then
					buySpeed()
				end
				if on.level then
					levelPets()
				end
				if on.place and os.clock() - lastPlace > PLACE_EVERY then
					lastPlace = os.clock()
					fire("BasePetsRequest", "PlaceBest")
				end
				if on.free and os.clock() - lastFree > FREEBIE_EVERY then
					lastFree = os.clock()
					freebies()
				end
			end)
			task.wait(ECON_EVERY)
		end
	end)
end

-- watchdog --------------------------------------------------------------------
local watchGen = 0
task.spawn(function()
	watchGen += 1
	local mine = watchGen
	while watchGen == mine do
		task.wait(10)
		if crumb ~= "idle" and os.clock() - crumbAt > STUCK_AFTER and (on.farm or on.open) then
			log(("stuck at '%s' for %ds"):format(crumb, os.clock() - crumbAt))
			crumbAt = os.clock()
		end
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Jump for Cases", statusBar = true })
if not Window then
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "dices")
local Farm = Tab:AddLeftGroupbox("Kick", "rocket")
local Lift = Tab:AddLeftGroupbox("Strength", "dumbbell")
local Cases = Tab:AddRightGroupbox("Cases", "package-open")
local Econ = Tab:AddRightGroupbox("Spend and claim", "coins")

Farm:AddToggle("Farm", {
	Text = "自动踢刷取",
	Tooltip = "在完美时踢，增益，带着箱子越过波次回家，存入",
	Default = false,
	Callback = function(state)
		on.farm = state
		restartWorker()
	end,
})
Farm:AddLabel("Carries glide at 1.45x WalkSpeed; a pull-back lowers it. Speed upgrades make the trip shorter.", true)

Lift:AddToggle("Lift", {
	Text = "踢之间举起",
	Tooltip = "握住杠铃（快捷栏 1）。关闭刷取时会不停举重",
	Default = false,
	Callback = function(state)
		on.lift = state
		restartWorker()
	end,
})
Lift:AddInput("LiftSecs", {
	Text = "踢之间举重秒数",
	Default = tostring(LIFT_SECS),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		liftSecs = math.clamp(tonumber(text) or LIFT_SECS, 0, 3600)
	end,
})
Lift:AddToggle("Train", {
	Text = "自动训练（击打圆圈）",
	Tooltip = "举重时回答节奏圆圈 1-5；连击会让力量约 x2",
	Default = false,
	Callback = function(state)
		setTrain(state)
	end,
})

local caseDefault = {}
for _, k in ipairs(CASE_KEYS) do
	caseDefault[#caseDefault + 1] = k
	caseOn[k] = true -- Default does not fire the callback, so arm by hand
end
local function ticked(v) -- a Multi dropdown hands a map; accept a list too
	local out = {}
	for k, x in pairs(v or {}) do
		if type(k) == "number" then
			out[x] = true
		elseif x then
			out[k] = true
		end
	end
	return out
end
assert(ticked({ "A" }).A and ticked({ B = true }).B and not ticked({ C = false }).C)
Cases:AddDropdown("CaseKinds", {
	Text = "要开的箱子类型",
	Values = CASE_KEYS,
	Default = caseDefault,
	Multi = true,
	Callback = function(picked)
		table.clear(caseOn)
		for k in pairs(ticked(picked)) do
			caseOn[k] = true
		end
	end,
})
Cases:AddToggle("Open", {
	Text = "自动开箱",
	Tooltip = "在踢之间打开已勾选类型，跳过 8 秒转盘",
	Default = false,
	Callback = function(state)
		on.open = state
		restartWorker()
	end,
})

Econ:AddToggle("Collect", {
	Text = "自动收集（游戏自带）",
	Tooltip = "你自己的自动收集设置；卸载时恢复",
	Default = false,
	Callback = function(state)
		setSetting("AutoCollect", state or orig.collect)
	end,
})
Econ:AddToggle("Rebirth", {
	Text = "自动重生（踢之间）",
	Tooltip = "跳跃力达到要求时重生，绝不在踢的过程中：只重置跳跃力，+1x 金钱",
	Default = false,
	Callback = function(state)
		on.rebirth = state
		-- the game's own Auto Rebirth fires mid-flight and wastes the lap: keep it off while we drive
		setSetting("AutoRebirth", (not state) and orig.rebirth)
		restartWorker()
	end,
})
local function econToggle(idx, key, text, tip)
	Econ:AddToggle(idx, {
		Text = text,
		Tooltip = tip,
		Default = false,
		Callback = function(state)
			on[key] = state
			econ()
		end,
	})
end
econToggle("Weights", "weights", "Auto buy best barbell", "The priciest cash barbell you can afford above the one you hold")
econToggle("Speed", "speed", "Auto speed upgrades", "+26 speed units when it costs under 10% of your cash")
econToggle("Level", "level", "Auto level placed pets", "One level at a time on the slot whose next level is cheapest")
econToggle("PlaceBest", "place", "Place best brainrots", "The game's Place Best button every 30s")
econToggle("Free", "free", "Auto claim freebies", "Daily, free wheel, offline, index gems, perm quest")

local conns = {}
local note = "idle"
local nextStrip = 0
local s0, sAt = tonumber(A("Strength")) or 0, os.clock()
local strRate = 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	if pending then
		note, pending = pending, nil
	end
	local now = os.clock()
	if now < nextStrip then
		return
	end
	nextStrip = now + 0.5
	if now - sAt >= 10 then
		local s = tonumber(A("Strength")) or 0
		strRate, s0, sAt = math.max(0, (s - s0) / (now - sAt)), s, now
	end
	pcall(Window.SetStatus, Window, {
		{ "Cash", fmt(A("Cash")) },
		{ "Cases", ("%d banked, %d lost, last %s"):format(stats.cases, stats.lost, stats.last) },
		{ "Opened", stats.opened .. " cases, " .. stats.levels .. " pet levels" },
		{ "Strength", fmt(A("Strength")) .. " (+" .. fmt(strRate) .. "/s)" },
		{ "Carry", ("%.2fx"):format(carryFactor) },
		{ "Now", crumb .. (note ~= crumb and (" | " .. note) or "") },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("JumpForCases", {})

local VirtualUser = game:GetService("VirtualUser")
table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

-- close ----------------------------------------------------------------------
local function stopAll()
	on.farm, on.lift, on.open, on.rebirth = false, false, false, false
	on.weights, on.speed, on.level, on.place, on.free = false, false, false, false, false
	workerGen += 1
	econGen += 1
	watchGen += 1
	setTrain(false)
	setSetting("AutoCollect", orig.collect)
	setSetting("AutoRebirth", orig.rebirth)
	for _, c in ipairs(farmConns) do
		c:Disconnect()
	end
	if openConn then
		openConn:Disconnect()
	end
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().jumpCasesStop = nil
end)

getgenv().jumpCasesStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().jumpCasesStop = nil
end
