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

--[[ Jump for SCP -- tick the Lucky Block rarities you want, it fetches and banks them

     RARITY    : multi-select over the twelve rarities that have a spawn zone in the
                 tower, named the way the GAME names them -- Ultimate, Oblivion. The
                 `rarity` attribute on the model says something else on nearly every row
                 (the Explorer's Mythic is the billboard's Legendary); the RARITY table
                 in config is where that mapping lives, and it's the only place it does.
                 Ticking only ticks; AUTO FARM is what acts on it, and it re-reads the
                 ticks every pass, so retick mid-farm lands without a restart.
     AUTO FARM : toggle. Rescans every pass, works the ticked rarities BEST FIRST:

                     TP onto the block -> hold StealPrompt -> TP to your plot -> banked

                 Nothing ticked is out? It parks you at base and waits, rather than
                 hovering wherever the last trip ended.

                 Banking is not a remote. Carrying a block onto your own plot is what
                 makes the server move it into Data.Inventory -- the same Inventory the
                 stands' Place prompts light up for. This script stops there: PLACING
                 and OPENING are yours to do.

                 A carried block is NOT removed from workspace.Live.Slimes and does NOT
                 become a Tool on your character. The model stays in the folder and
                 gains heldBy = the holder's UserId; that attribute is the grab
                 succeeding, the way to count what you're carrying, and the reason
                 blocks already in someone's hands get skipped when scanning.

                 Carry limit starts at 1, so every trip is exactly one block.

                 The in-game "Teleport to Base" button is a DEVELOPER PRODUCT, charged
                 every press. Nothing here touches it; the trip home is a PivotTo.

     SNIPE     : the tower's top five rarities spawn on a clock, and the board in the
                 map counts it down ("OBLIVION in 03:32"). That countdown is two
                 attributes on workspace -- NextSpecialLabel and NextSpecialLeft -- and
                 this reads them straight.

                 With HOLD FOR SPECIALS on, once a TICKED special is inside SNIPE_LEAD s
                 the farm stops taking anything ranked below it and idles at base with
                 empty hands. That's the whole snipe: at carry limit 1, being mid-trip
                 with a Common in your arms is the only way to actually miss the spawn.
                 The moment it lands, the normal best-first pass has it -- an Oblivion
                 outranks everything else on the map by construction.

     TIMERS    : every clock the server publishes, rebuilt once a second:

                     Next special   Ultimate   in 2:08   holds at 20s
                     On the map     Nightmare 0:47   Ultimate 1:52
                     Events         Cursed 4:31   Gold 11:07

                 NEXT SPECIAL is the board in the map. There is only one of these to
                 show: workspace carries NextSpecialLabel and NextSpecialLeft, singular,
                 and the game publishes no per-rarity schedule -- a row per special
                 would be five copies of one number. The last field is the half worth
                 reading ("not ticked" / "snipe off" / "holds at 20s" / "holding"),
                 since a countdown you aren't set up to act on looks exactly like one
                 you are.

                 ON THE MAP is each spawned special's DESPAWN clock: every block carries
                 a `timer` attribute, an absolute deadline ~120s after it spawned, and
                 that's the number on its own billboard. Time left to go get it.

                 EVENTS is the mutation and spawn events -- Cursed, Gold, Rainbow,
                 Volcanic, Taco, Alien, US -- each of which publishes its end time as a
                 workspace attribute named event_<Name>. Found by prefix, not from a
                 list, so one the game adds later shows up with no edit.

                 All three are read-only. Nothing here buys a "Spawn Now" -- those are
                 developer products, charged per press.

     CASH      : collects every paying stand on YOUR plot, every CASH_POLL seconds, from
                 wherever you happen to be standing -- the top of the tower included.
                 Touching a CollectPad runs a CLIENT handler that ends in
                 Collect Earnings(padName), so this fires that remote directly: no
                 walking the pads, and no 0.6s-per-pad cooldown. Runs whether or not
                 AUTO FARM is on.

                 Which stands to fire at comes from Data.PlotSlimes -- your own save
                 copy, the same table the game reads to decide which pads light up. It
                 has to be data and not instances: the farm parks you thousands of studs
                 up the tower, your plot streams out, and any gate built on the stand
                 Models in Live.PlayerSlimes then finds nothing and sweeps nothing
                 everywhere except standing at base. Live.PlayerSlimes is still the
                 fallback for an executor without getrenv.

                 A LUCKY BLOCK parked on a stand is skipped: it earns nothing until it's
                 opened, and SlimeRegistry gives every Lucky Block MoneyPerSecond = 0,
                 which is the same test the game makes before leaving those pads dark.
                 Without a gate a 90-pad plot is ~90 refused remotes a sweep.

                 Pads go out SWEEP_STEP apart, never as a burst. The server debounces
                 this remote PER PLAYER at the same 0.6s its own pad handler uses, so a
                 plot fired in one frame pays exactly one pad. That was measured, not
                 guessed: one frame paid 1 stand, 0.25s spacing paid 2 -- every other
                 fire, which is what a ~0.5s window does to a 0.25s cadence.

                 So a full 100-stand plot is a ~65s sweep, and the row counts up as it
                 goes. That's the server's rate, not ours, and nothing is lost to it --
                 earnings keep accruing while you work down the list.

                 AutoCollectPad, singular, is the gamepass upsell pad. Untouched.
     BASE      : where a grabbed block gets carried, found per trip: your plot in
                 workspace.Plots (owner == your name) and its Base.Teleport attachment,
                 so this needs no setup and works for whoever runs it. BASE_POS is the
                 fallback if no plot is yours yet. SET BASE overrides both with wherever
                 you're standing; GO TO BASE is a plain TP for getting out of trouble.
     LIVE      : recounts workspace.Live.Slimes every COUNT_EVERY seconds, by the raw
                 rarity attribute -- so a rarity this script has never heard of still
                 shows up here, which is the tell that RARITY below needs a row.

     STREAMING is the thing to know about this game. The tower is 4800 studs tall and
     streaming is on, so from your plot Spain is ~2900 studs away, Icons ~4000 and Japan
     ~4900 -- all outside the radius. Up there a block replicates as a MODEL only: name,
     rarity, timer and WorldPivot all arrive, its RootPart and StealPrompt do not. So
     the scan matches on the model and its pivot and never on PrimaryPart, and the grab
     hops there FIRST and then waits STREAM_TIMEOUT for the parts to show up. Gate the
     scan on PrimaryPart and every special is invisible until you have walked into its
     zone by hand -- which is the one case where you don't need this script.

     The same thing is visible in a dump taken from the ground: Map.SpawnParts.Japan,
     .Icons and .Spain are there with their attributes and no Part children at all,
     while Champions and everything below it has its two parts each.

     Blocks FALL in -- every one carries fallHeight / fallSpeed / Levitate / groundY --
     so the grab makes ONE real teleport onto the block and then re-aims off its LIVE
     pivot whenever it has drifted more than REAIM studs. Following it down is what
     makes a falling or levitating block grabbable without timing anything; only
     re-aiming when it has actually got away is what keeps that from reading as a
     stutter, since a PivotTo every FIRE_STEP is twenty of them a second.

     Executor only: the UI is WindUI, pulled in with HttpGet, which Studio blocks.
     The minus button rolls the panel up to a bare Zegion pill -- click it to come back.
     RightControl does the same from the keyboard, and RightAlt hides the window
     outright. Farming keeps running under either.
     Stop for good: getgenv().jumpSCPStop() ]]

-- config ---------------------------------------------------------------------
local GRAB_OFFSET = Vector3.new(0, 4, 0) -- above the block's pivot; must land inside the prompt's 10 studs
local GRAB_TIME = 0.9 -- seconds hammering one block before giving up. StealPrompt holds for 0.5
local FIRE_STEP = 0.05 -- between prompt fires
-- How far a block may drift before the grab re-aims at it. StealPrompt reaches 10 studs,
-- so 6 leaves room for a couple more fall steps before the hold would be refused.
-- Dropping this towards 0 re-teleports you every step, which is visible as a stutter;
-- raising it past 10 loses blocks on the way down.
local REAIM = 6
-- Close enough to base to count as "at base". Idling re-parks you every IDLE seconds,
-- and pivoting to a spot you're already standing on is the hop-on-the-spot; this is
-- what makes idle actually idle. Wider than the plot only if your bank stops landing.
local AT_BASE = 15
local BASE_WAIT = 0.6 -- at base before checking, so the server sees you arrive
local BANK_STEP = 0.2 -- between re-TPs while waiting for the bank to register
local BANK_TIMEOUT = 4 -- give up on a bank after this; FULL_MISSES then stops the farm
-- Failed banks in a row before stopping. Reached when the block can't go anywhere:
-- backpack at 50/50, or SET BASE points somewhere off your plot.
local FULL_MISSES = 2
-- Only used when your plot can't be found in workspace.Plots (you own none, or owner
-- hasn't replicated yet). Normally the plot's own Base.Teleport wins, which is what
-- makes this work for anyone; SET BASE overrides both.
local BASE_POS = Vector3.new(198, 3, 339)
local CASH_POLL = 5 -- seconds between cash sweeps of your own plot's collect pads
-- Gap between the individual pads in one sweep, and the whole reason the sweep is a
-- loop with a wait in it rather than one burst.
--
-- The server debounces Collect Earnings PER PLAYER, at the same 0.6s the game's own pad
-- handler uses. Measured, not guessed: firing every occupied stand in one frame paid
-- out exactly ONE pad, and spacing them 0.25s apart paid out exactly TWO -- every
-- other fire, which is what a ~0.5s window does to a 0.25s cadence. So this has to sit
-- just above the game's own number, not below it.
--
-- The price is real and unavoidable: a full 100-stand plot takes ~65s to sweep. That's
-- the server's rate, not ours. Nothing is lost by it -- earnings keep accruing while
-- you work down the list.
local SWEEP_STEP = 0.65
local IDLE = 3 -- parked at base after a pass that found nothing, rather than rescanning flat out
local COUNT_EVERY = 2 -- seconds between LIVE recounts
-- Max wait for a region to replicate: once before the jump, once after it while the
-- block's own parts arrive. The tower is 4800 studs tall and streaming is on, so a hop
-- from your plot to the Oblivion floor is a real load, not a nudge. Raise it if far
-- specials get abandoned the instant you land next to them.
local STREAM_TIMEOUT = 5
-- How early to stop taking lesser blocks and wait for a ticked special. One round trip
-- is ~3s; the rest is slack for a grab that misses and has to be retried.
local SNIPE_LEAD = 20
-- Settings.InventoryLimits.LuckyBlocks. Only used for the "banked n/50" readout -- the
-- farm stops on banks that don't land, not on this number, so a game that raises the
-- cap costs you a wrong label and nothing else.
local BAG_LIMIT = 50
local KEY_TOGGLE = Enum.KeyCode.RightControl

-- Best first, and this one array is display order, farm order and rank all at once, so
-- there is no second ordering to keep in sync.
--
-- First field is what the game shows you and the only thing the panel ever prints;
-- second is the `rarity` attribute on the model (also the folder name in
-- workspace.Map.SpawnParts), which is what everything here matches on. They disagree on
-- nearly every row -- Shared.RARITY_DISPLAY shifts the whole middle of the ladder down
-- one, so the Explorer's "Mythic" is the billboard's "Legendary". This table is the
-- only place that mapping lives; if a row ever looks wrong in the panel, it's wrong
-- here.
--
-- Ordered by SlimeRegistry.RARITY_MPS, not by Shared.RarityOrders: that table puts
-- LIMITED at 15, above Japan, while its money band is Exclusive's. Money is the honest
-- rank here.
--
-- Twelve rows because that's how many zones workspace.Map.SpawnParts has. Exclusive,
-- LIMITED and Divine exist in the registry but no zone spawns them -- they come out of
-- the shop straight into your bag -- so a row for them would never count. If one ever
-- turns up on the map the LIVE card is where you'll see it.
local RARITY = {
	{ "Oblivion", "Japan" }, -- 209M - 660M / sec
	{ "Meltdown", "Icons" }, -- 82.5M - 270M
	{ "Apocalypse", "Spain" }, -- 18.4M - 57.5M
	{ "Nightmare", "Champions" }, -- 5.25M - 15.75M
	{ "Ultimate", "OG" }, -- 1.1M - 3.6M   <- lowest of the five clocked specials
	{ "Godly", "Slime God" }, -- 95k - 312k
	{ "Secret", "Secret" }, -- 29k - 92k
	{ "Legendary", "Mythic" }, -- 8.5k - 27k
	{ "Epic", "Legendary" }, -- 2.5k - 8k
	{ "Rare", "Epic" }, -- 750 - 2.3k
	{ "Uncommon", "Rare" }, -- 220 - 700
	{ "Common", "Common" }, -- 5 - 200
}

-- Everything from this row up is a "special": the five the game puts on a clock, which
-- is exactly the five with a "Spawn Now" developer product in Settings. The countdown
-- board in the map is always announcing one of these, and they're the rows the SNIPE
-- card watches.
local SPECIAL_FLOOR = "OG"

local Players = game:GetService("Players")
local player = Players.LocalPlayer

if getgenv and getgenv().jumpSCPStop then
	getgenv().jumpSCPStop() -- re-running must not stack a second window/loop
end

-- Three views of the one table above: the dropdown's rows, row -> attribute, and the
-- rank the farm sorts on. Built rather than written out, so RARITY stays the only place
-- an order or a name lives.
local ROWS, ATTR, RANK, SHOWN = {}, {}, {}, {}
for i, pair in ipairs(RARITY) do
	ROWS[i] = pair[1]
	ATTR[pair[1]] = pair[2]
	RANK[pair[2]] = #RARITY - i
	SHOWN[pair[2]] = pair[1]
end
assert(RANK["Japan"] > RANK["Common"], "RARITY must run best first")

local SPECIAL_RANK = assert(RANK[SPECIAL_FLOOR], "SPECIAL_FLOOR must be one of RARITY's attributes")

-- world ----------------------------------------------------------------------
local function hrp()
	local char = player.Character
	return char and char:FindFirstChild("HumanoidRootPart")
end

-- Re-found every scan rather than cached: the folder is emptied and refilled as blocks
-- spawn and get taken, and a stale reference to a destroyed one throws mid-farm.
local function slimeFolder()
	local live = workspace:FindFirstChild("Live")
	return live and live:FindFirstChild("Slimes")
end

-- Carrying is an attribute on the BLOCK, not a Tool on you: the model stays in
-- workspace.Live.Slimes and gets heldBy = the holder's UserId (the game's own
-- SlimesTimer reads exactly this to fly the stack behind whoever grabbed it). Nothing
-- appears in your character -- that's the slime-off-a-stand mechanic, a different one.
local function heldBy(model)
	local id = model:GetAttribute("heldBy")
	return typeof(id) == "number" and id or nil
end

-- Every wild block ships a `timer` attribute: an absolute deadline, ~120s after its
-- spawnTime, and the exact number its own billboard counts down. Read against
-- GetServerTimeNow, not os.time -- the game's SlimesTimer uses the former, and the two
-- are different clocks. A block that reaches it goes back where it came from.
local function despawnIn(model)
	local deadline = tonumber(model:GetAttribute("timer"))
	return deadline and math.max(0, deadline - workspace:GetServerTimeNow()) or nil
end

local function heldCount()
	local folder = slimeFolder()
	if not folder then
		return 0
	end
	local n = 0
	for _, model in ipairs(folder:GetChildren()) do
		if heldBy(model) == player.UserId then
			n += 1
		end
	end
	return n
end

-- want = set of attribute -> true, or nil for "everything" (that's the LIVE card's
-- call, which wants the unlisted rarities too).
local function scanBlocks(want)
	local out = {}
	local folder = slimeFolder()
	if not folder then
		return out
	end
	local root = hrp()
	local from = root and root.Position or Vector3.new()
	for _, model in ipairs(folder:GetChildren()) do
		-- rarity is the filter AND the identity: every wild block carries it, and it's
		-- what the grab sorts on. Anything already in someone's hands is skipped, yours
		-- included -- it isn't grabbable, and your own carried block flies with you, so
		-- it would otherwise be the nearest target on every single pass.
		--
		-- Deliberately NOT gated on PrimaryPart. This place has streaming on, and the
		-- tower is 4800 studs tall: from your plot, Spain is ~2900 studs away and Japan
		-- ~4900, well outside the radius. A block up there replicates as a MODEL --
		-- name, rarity, timer, WorldPivot, all of it -- while its RootPart does not, so
		-- PrimaryPart is nil. Requiring it made every special invisible until you had
		-- walked into its zone by hand, which is the one case where you don't need this
		-- script. Streaming the parts in is the grab's job, not the scan's.
		local rarity = model:IsA("Model") and model:GetAttribute("rarity")
		if rarity and not heldBy(model) then
			local pos = model:GetPivot().Position
			-- A Model with no parts AND no pivot ever written reports the origin. No
			-- zone is anywhere near it (x is ~198 across the whole tower), so this is a
			-- safe "position not replicated yet" sentinel -- and teleporting to 0,0,0 is
			-- worse than waiting a pass for the real one.
			if (not want or want[rarity]) and pos.Magnitude > 1 then
				table.insert(out, {
					model = model,
					rarity = rarity,
					rank = RANK[rarity] or 0,
					dist = (pos - from).Magnitude,
					streamed = model.PrimaryPart ~= nil,
				})
			end
		end
	end
	-- Rarity first, then whatever is closest inside it. Distance is only a tiebreak: an
	-- Oblivion block at the top of the tower still beats a Common at your feet.
	table.sort(out, function(a, b)
		if a.rank ~= b.rank then
			return a.rank > b.rank
		end
		return a.dist < b.dist
	end)
	return out
end

-- No offset means "use this CFrame exactly". With an offset we take position only,
-- because a block's own rotation would tilt the character with it.
local function targetOf(cf, offset)
	return offset and CFrame.new(cf.Position + offset) or cf
end

-- The bare jump, and nothing else. Both of the things tp() does around this one line
-- YIELD -- RequestStreamAroundAsync is a web-shaped call and the pause wait is a loop --
-- so doing them on every step of a grab is what turns following a falling block into a
-- stutter. Use this to re-aim inside a region you have already arrived in.
local function reaim(cf, offset)
	local char = player.Character
	if not (cf and char and hrp()) then
		return false
	end
	char:PivotTo(targetOf(cf, offset))
	return true
end

-- The real arrival: request the region, jump, then wait out the streaming pause.
-- GameplayPaused means you landed somewhere the client hasn't received yet, and every
-- prompt hold during a pause is refused on range.
local function tp(cf, offset)
	if not cf then
		return false
	end
	pcall(function()
		player:RequestStreamAroundAsync(targetOf(cf, offset).Position, STREAM_TIMEOUT)
	end)
	if not reaim(cf, offset) then
		return false
	end
	local deadline = os.clock() + STREAM_TIMEOUT
	while player.GameplayPaused and os.clock() < deadline do
		task.wait(0.05)
	end
	return true
end

local function fire(prompt)
	prompt.RequiresLineOfSight = false -- client-side only, but the client is what gates it
	if fireproximityprompt then
		fireproximityprompt(prompt, 1)
	else
		-- ponytail: no executor globals -- the honest hold, which needs you in range.
		prompt:InputHoldBegin()
		task.wait(prompt.HoldDuration + 0.1)
		prompt:InputHoldEnd()
	end
end

-- Every wild block ships a RootPart.StealPrompt, so touch() is only the fallback for
-- one that somehow doesn't. Left in because it costs two lines and a missing prompt
-- would otherwise stall the pass silently.
local function touch(part)
	local char = player.Character
	local head = char and char:FindFirstChild("Head")
	if not (firetouchinterest and head and part) then
		return
	end
	pcall(function()
		firetouchinterest(head, part, true)
		task.wait()
		firetouchinterest(head, part, false)
	end)
end

-- plot -----------------------------------------------------------------------
-- Your plot is the one in workspace.Plots whose owner StringValue is your name -- the
-- same scan the game's own GetMyPlot does. Re-found rather than cached: owner is
-- written after you join, and plots get reassigned as players leave.
local function myPlot()
	local plots = workspace:FindFirstChild("Plots")
	if not plots then
		return nil
	end
	for _, plot in ipairs(plots:GetChildren()) do
		local owner = plot:FindFirstChild("owner")
		if owner and owner:IsA("StringValue") and owner.Value == player.Name then
			return plot
		end
	end
	return nil
end

-- What's already banked, read off the client's own copy of your save. Only for the
-- readout -- the farm decides on banks that land, not on this -- so every step is
-- optional and a nil just prints nothing.
--
-- getrenv() because _Lib lives on the GAME's _G, which is a different table from the
-- executor's. Inventory holds slimes and blocks together, hence the Type filter.
local function banked()
	local ok, n = pcall(function()
		local lib = getrenv and getrenv()._G and getrenv()._G._Lib
		local data = lib and lib.Data and lib.Data:Get()
		local inv = data and data.Inventory
		local db = lib and lib.Database and lib.Database.Slimes
		if type(inv) ~= "table" or type(db) ~= "table" then
			return nil
		end
		local c = 0
		for _, entry in ipairs(inv) do
			local def = db[tostring(entry and entry.id)]
			if def and def.Type == "Lucky Block" then
				c += 1
			end
		end
		return c
	end)
	return ok and n or nil
end

-- cash -----------------------------------------------------------------------
-- Each CollectPads child is named for the stand it serves, and touching its Top runs a
-- CLIENT handler that ends in Collect Earnings:Fire(padName) -- so fire that directly
-- and skip both the walk and the handler's 0.6s per-pad cooldown.
--
-- MyPlot.AutoCollectPad, singular, is the gamepass upsell pad and a different thing
-- entirely. Untouched, like every other product in this game.
local collectEarnings
do
	local shared = game:GetService("ReplicatedStorage"):WaitForChild("SharedModules", 10)
	local network = shared and shared:WaitForChild("Network", 10)
	local remotes = network and network:WaitForChild("Remotes", 10)
	collectEarnings = remotes and remotes:FindFirstChild("Collect Earnings")
	if not collectEarnings then
		warn("[JumpSCP] no Collect Earnings remote -- the cash sweep will do nothing")
	end
end

-- Which stands are worth firing at. A 90-pad plot fired blind is ~90 refused remotes
-- every sweep, so there has to be a gate -- but it must not be one that streaming can
-- take away, and the obvious one is.
--
-- FIRST the client's own save copy: Data.PlotSlimes, keyed by stand name, the exact
-- table the game's own refreshCollectPadGuis reads to decide which pads light up. It is
-- DATA, not instances, so streaming cannot touch it. That is the whole point. This
-- started out gated on Live.PlayerSlimes[you][standName] and its MoneyPerSecond
-- attribute, which is correct and completely useless: those are Models, the farm parks
-- you thousands of studs up the tower, your plot streams out, and the gate then finds
-- nothing and sweeps nothing anywhere except standing at base.
--
-- An entry whose id is a LUCKY BLOCK is skipped: a block parked on a stand earns
-- nothing until it's opened, and SlimeRegistry gives every Lucky Block MoneyPerSecond
-- = 0. That's the same test the game makes before leaving those pads dark.
--
-- THEN the world, for an executor without getrenv -- same idea off Live.PlayerSlimes,
-- and right whenever your plot is loaded.
local function payingStands()
	local ok, names = pcall(function()
		local lib = getrenv and getrenv()._G and getrenv()._G._Lib
		local data = lib and lib.Data and lib.Data:Get()
		local placed = data and data.PlotSlimes
		local db = lib and lib.Database and lib.Database.Slimes
		if type(placed) ~= "table" then
			return nil
		end
		local out = {}
		for stand, entry in pairs(placed) do
			local def = db and entry and db[tostring(entry.id)]
			if not (def and def.Type == "Lucky Block") then
				table.insert(out, tostring(stand))
			end
		end
		return out
	end)
	if ok and names then
		return names
	end

	local out = {}
	local live = workspace:FindFirstChild("Live")
	local slimes = live and live:FindFirstChild("PlayerSlimes")
	local mine = slimes and slimes:FindFirstChild(player.Name)
	if not mine then
		return out
	end
	for _, stand in ipairs(mine:GetChildren()) do
		local mps = tonumber(stand:GetAttribute("MoneyPerSecond"))
		if mps and mps > 0 then
			table.insert(out, stand.Name)
		end
	end
	return out
end

-- No plot-ownership check: every name above came out of YOUR save or YOUR folder, so
-- there is nothing here that could point at someone else's pads.
--
-- `alive` is checked between pads because the sweep now yields: at SWEEP_STEP per stand
-- a full plot takes half a minute, and without this an off-click would keep firing to
-- the end of the list.
local function collectCash(alive, report)
	if not collectEarnings then
		return 0
	end
	local stands = payingStands()
	local n = 0
	for i, stand in ipairs(stands) do
		if alive and not alive() then
			break
		end
		collectEarnings:FireServer(stand)
		n = i
		if report then
			report(i, #stands)
		end
		task.wait(SWEEP_STEP)
	end
	return n
end

-- snipe ----------------------------------------------------------------------
-- The board in the map ("OBLIVION in 03:32") is these two attributes on workspace.
-- NextSpecialLeft is a one-shot number of seconds, not a ticking one, so the read is
-- stamped and counted down locally -- correct whether or not the server rewrites it.
local specialLabel, specialLeft, specialAt = nil, nil, 0

local function readSpecial()
	specialLabel = workspace:GetAttribute("NextSpecialLabel")
	specialLeft = tonumber(workspace:GetAttribute("NextSpecialLeft"))
	specialAt = os.clock()
end

local function specialIn()
	if not specialLeft then
		return nil
	end
	return math.max(0, specialLeft - (os.clock() - specialAt))
end

-- The label is the shown name, shouted ("ULTIMATE"), so match on the shown half of
-- RARITY rather than the attribute -- Ultimate is OG, Oblivion is Japan.
local function specialAttr()
	if type(specialLabel) ~= "string" then
		return nil
	end
	local want = specialLabel:upper()
	for _, pair in ipairs(RARITY) do
		if pair[1]:upper() == want then
			return pair[2]
		end
	end
	return nil
end

readSpecial()
local watchers = {} -- every load-time connection, dropped by shutdown
-- Held for teardown. They only write locals, so a leak costs nothing at runtime -- but
-- they outlive the window, and every re-paste arms another pair.
table.insert(watchers, workspace:GetAttributeChangedSignal("NextSpecialLabel"):Connect(readSpecial))
table.insert(watchers, workspace:GetAttributeChangedSignal("NextSpecialLeft"):Connect(readSpecial))

-- The server's mutation and spawn events -- Cursed, Gold, Rainbow, Volcanic, Taco,
-- Alien, US -- each publish their own end time as a workspace attribute called
-- event_<Name>. The game's own Hud.Events rows read exactly these.
--
-- Found by PREFIX rather than from a list of the eight in this dump: an event added
-- later then shows up here with no edit, and one that ends just stops matching. Unlike
-- NextSpecialLeft these are absolute deadlines, so they're compared against
-- GetServerTimeNow the same way a block's despawn timer is -- no local countdown needed.
local function events()
	local out = {}
	local now = workspace:GetServerTimeNow()
	for key, value in pairs(workspace:GetAttributes()) do
		local name = key:match("^event_(.+)$")
		local deadline = name and tonumber(value)
		if deadline and deadline - now > 0 then
			table.insert(out, { name = name, left = deadline - now })
		end
	end
	-- Soonest first: the one about to end is the one worth knowing about.
	table.sort(out, function(a, b)
		return a.left < b.left
	end)
	return out
end

-- NextSpecialLeft is a float; %d truncates it, which is what a countdown wants anyway.
local function clock(secs)
	return string.format("%d:%02d", secs // 60, secs % 60)
end

-- farm -----------------------------------------------------------------------
-- The shell is built below this, so the rows the loop writes to are declared here and
-- filled in there. say() no-ops until then, which is what makes the order legal.
local statusRow, farmToggle
local running = true

local function say(msg)
	if statusRow then
		statusRow:SetDesc(msg)
	end
end

local chosen = {} -- set: attribute -> true, written by the dropdown callback
local farming, taken, misses = false, 0, 0
local sniping = false
local cashing, cashGen = false, 0 -- the cash sweep runs on its own thread, farm or no farm
local baseOverride -- set by SET BASE; nil means "use the plot"

-- Resolved per trip, not once at paste: the plot's owner value is written after you
-- join, so a BASE captured too early is the fallback constant forever.
local function base()
	if baseOverride then
		return baseOverride
	end
	local plot = myPlot()
	local part = plot and plot:FindFirstChild("Base")
	local point = part and part:FindFirstChild("Teleport")
	-- Position only. The plot's Base part is laid on its side (its up axis points along
	-- world +X) and the attachment inherits that, so pivoting to the raw WorldCFrame
	-- drops you sideways and the humanoid slides while righting itself.
	return point and CFrame.new(point.WorldPosition) or CFrame.new(BASE_POS)
end

-- Go home, unless we're already there. The unconditional version pivoted you onto the
-- spot you were already standing on every IDLE seconds, which reads as hopping in place.
local function goBase()
	local root, cf = hrp(), base()
	if root and (root.Position - cf.Position).Magnitude <= AT_BASE then
		return true
	end
	return tp(cf)
end

-- Standing on your own plot is what banks a carried block -- there is no deposit
-- remote, the server watches where you are. So the exit is your hands emptying, and
-- the retry is just going home again: one PivotTo can land you a stud outside whatever
-- volume it watches, and that retry is worth the hop.
local function bank()
	if heldCount() == 0 then
		return true
	end
	goBase()
	task.wait(BASE_WAIT)
	local deadline = os.clock() + BANK_TIMEOUT
	while heldCount() > 0 and os.clock() < deadline do
		tp(base())
		task.wait(BANK_STEP)
	end
	return heldCount() == 0
end

-- Ticked rarities, best first. WindUI hands the callback its selections in CLICK order,
-- which is not farm order, so rank is re-applied here rather than trusted from there.
local function orderedWanted()
	local out = {}
	for _, pair in ipairs(RARITY) do
		if chosen[pair[2]] then
			table.insert(out, pair[2])
		end
	end
	return out
end

-- The exit is heldBy on THIS block turning into your UserId -- the server writing that
-- attribute is the grab. Not the folder shrinking: a carried block stays in
-- workspace.Live.Slimes, so the folder never tells you anything here. GRAB_TIME is the
-- other exit: a block that won't come (someone beat you to it, carry limit reached)
-- shouldn't stall the whole pass.
local function grab(model)
	local folder = model.Parent
	-- The one real hop, and also what pulls the region in: everything the scan saw of a
	-- far block was its Model, so its RootPart and StealPrompt only exist once you're
	-- standing there.
	tp(model:GetPivot(), GRAB_OFFSET)
	-- Budgeted separately from GRAB_TIME on purpose. A cross-map hop can take a second
	-- or two to replicate, and spending the whole grab window firing at a prompt that
	-- hasn't arrived yet is how a special gets abandoned right after you reach it.
	local ready = os.clock() + STREAM_TIMEOUT
	while not model.PrimaryPart and model.Parent == folder and os.clock() < ready do
		task.wait(0.05)
	end
	if not model.PrimaryPart then
		return false -- streamed out, or taken while we were in the air
	end
	-- Started only now. Set before the hop it would have been half spent on the
	-- teleport and all of it on a cross-map load, and the loop below would get one pass.
	local deadline = os.clock() + GRAB_TIME
	repeat
		-- Only when the block has actually got away from us. It re-aimed every single
		-- step before, which is a PivotTo twenty times a second on a character the
		-- humanoid is still trying to settle -- the stutter you could see. Blocks fall
		-- in at fallSpeed 25, so following one down is now a nudge every few steps.
		local root, pivot = hrp(), model:GetPivot()
		-- Measured against where the jump WOULD put you, not against the block itself:
		-- GRAB_OFFSET is 4 studs up, so measuring to the pivot would start every grab
		-- already 4 studs "off" and re-aim almost as often as before.
		if not root or (root.Position - targetOf(pivot, GRAB_OFFSET).Position).Magnitude > REAIM then
			reaim(pivot, GRAB_OFFSET)
		end
		local prompt = model:FindFirstChildWhichIsA("ProximityPrompt", true)
		if prompt then
			fire(prompt)
		else
			touch(model.PrimaryPart)
		end
		task.wait(FIRE_STEP)
	until heldBy(model) or model.Parent ~= folder or os.clock() > deadline
	return heldBy(model) == player.UserId
end

-- A bank that doesn't land is one of two things and the bag count tells them apart: a
-- full backpack, or a BASE that isn't actually on your plot. One miss is noise (you
-- died on the way, the plot hadn't replicated); FULL_MISSES in a row is the real thing,
-- and touring a map that will refuse every grab is worse than stopping. Returns true
-- when the caller should give up.
local function bankFailed()
	misses += 1
	if misses < FULL_MISSES then
		return false
	end
	local n = banked()
	say(
		n and n >= BAG_LIMIT and string.format("bag full (%d/%d) -- open or place some first", n, BAG_LIMIT)
			or "can't bank -- is BASE actually on your plot?"
	)
	return true
end

-- Returns true to ask the caller to stop. It must not write `farming` itself: a pass
-- that outlives its own generation would switch off a farm that has since restarted.
local function runPass(want)
	-- Dead, or between characters. tp() would quietly no-op and every hold below would
	-- be refused on range, so a death would otherwise burn passes until the respawn.
	if not hrp() then
		say("no character -- waiting for respawn")
		repeat
			task.wait(0.2)
		until hrp() or not (farming and running)
		if not hrp() then
			return
		end
	end

	-- A ticked special about to land trims the wanted set to itself and anything above
	-- it. At carry limit 1 the failure mode is arriving with full hands, so the point
	-- of the hold is empty ones -- which is what the bank below leaves you with.
	local hold, holdIn
	if sniping then
		local attr, left = specialAttr(), specialIn()
		if attr and want[attr] and left and left <= SNIPE_LEAD then
			hold, holdIn = attr, left
			local floor = RANK[attr]
			for rarity in pairs(want) do
				if (RANK[rarity] or 0) < floor then
					want[rarity] = nil
				end
			end
		end
	end

	-- Still holding something from a hand-grab or an interrupted run: nothing else is
	-- grabbable until it's banked, and every attempt would just be another refusal.
	if heldCount() > 0 then
		say("hands full -- banking first")
		if not bank() then
			return bankFailed() -- false reads as "keep going" to the caller
		end
		misses = 0
	end

	local targets = scanBlocks(want)
	if #targets == 0 then
		-- Park at base rather than wherever the last trip ended: it's where the next
		-- bank goes anyway, and it's the one spot that's yours. goBase, not tp -- once
		-- you're there this does nothing at all, which is the point of idling.
		goBase()
		if hold then
			say(string.format("holding for %s -- %s (%d banked)", SHOWN[hold], clock(holdIn), taken))
		else
			say(string.format("nothing ticked is out -- idling at base (%d banked)", taken))
		end
		task.wait(IDLE)
		return
	end

	local t = targets[1]
	say(
		string.format(
			"%s [%s]%s -- %d ticked out there",
			t.model.Name,
			SHOWN[t.rarity] or t.rarity,
			t.streamed and "" or ", streaming in",
			#targets
		)
	)
	if grab(t.model) then
		if bank() then
			misses = 0
			taken += 1
			local n = banked()
			say(
				string.format(
					"banked %s (%d this run%s)",
					SHOWN[t.rarity] or t.rarity,
					taken,
					n and string.format(", bag %d/%d", n, BAG_LIMIT) or ""
				)
			)
		elseif bankFailed() then
			return true
		end
	end
end

local farmGen = 0

local function startFarm()
	farming, misses = true, 0 -- a fresh switch-on is you saying your hands are free
	farmGen += 1
	local mine = farmGen -- off-then-on shouldn't leave two loops driving one character
	task.spawn(function()
		while farming and running and farmGen == mine do
			-- Re-read the ticks every pass, so untick and retick land without a restart.
			local want, any = {}, false
			for _, rarity in ipairs(orderedWanted()) do
				want[rarity], any = true, true
			end
			if not any then
				say("tick at least one rarity")
				break
			end
			-- A crash in here would kill the thread silently, leaving the toggle stuck
			-- ON with nothing happening. Name it and switch off cleanly instead.
			local ok, res = pcall(runPass, want)
			if not ok then
				warn("[JumpSCP]", res)
				say("crashed -- see console (F9)")
				break
			end
			if res then
				break -- the pass asked to stop; the tail below owns the switch
			end
		end
		-- Only the current generation owns the switch; an old thread finishing must not
		-- flip off a farm that has already been restarted.
		if farmGen == mine then
			farming = false
			if farmToggle then
				farmToggle:Set(false)
			end
		end
	end)
end

-- shell ----------------------------------------------------------------------
-- ponytail: no hand-rolled widget kit. Topbar, icon, bubble, live game name and the
-- shade live in panel.lua, so a restyle is one file and not eighteen. Fetched here
-- rather than installed by the loader, so this file still pastes and runs on its own.
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()

local Window, WindUI = panel({
	game = "Jump for SCP", -- fallback until the live name lands
	folder = "JumpSCP", -- renaming it later orphans configs already saved in-game
	size = UDim2.fromOffset(500, 490),
	key = KEY_TOGGLE,
})
if not Window then
	return -- panel.lua already said why
end

local Tab = Window:Tab({ Title = "主功能", Icon = "solar:home-2-bold" })

-- Box + BoxBorder are what turn a bare header into a card: WindUI paints the surface
-- and hairline from its own theme tokens, so this tracks the active theme.
local function card(title, desc, icon)
	return Tab:Section({ Title = title, Desc = desc, Icon = icon, Box = true, BoxBorder = true, Opened = true })
end

local farmCard = card("Farm", "Pick rarities, then flip the switch", "solar:box-bold")
local snipeCard = card("Timers", "Everything on a clock, and the hold that acts on it", "solar:alarm-bold")
local cashCard = card("Cash", "Sweeps your own plot, wherever you are", "solar:wallet-money-bold")
local baseCard = card("Base", "Where grabbed blocks get banked", "solar:safe-2-bold")
local liveCard = card("Live", "What's in workspace.Live.Slimes right now", "solar:eye-bold")

farmCard:Dropdown({
	Title = "稀有度",
	Desc = "Named the way the game names them, best first",
	Values = ROWS,
	Value = {},
	Multi = true,
	AllowNone = true,
	Callback = function(picked)
		chosen = {}
		for _, row in ipairs(picked) do
			chosen[ATTR[row]] = true
		end
	end,
})

farmToggle = farmCard:Toggle({
	Title = "自动刷取",
	Desc = "Best rarity first, then nearest. Banks, never places",
	Value = false,
	Callback = function(state)
		-- Set() below fires this callback again, so the off branch has to be
		-- re-entrant. Guarding the message on `farming` is what keeps a rejected
		-- switch-on from reporting a stop that never happened.
		if not state then
			if farming then
				say("stopped -- " .. taken .. " banked")
			end
			farming = false -- the loop exits on its own flag; nothing else to tear down
			return
		end
		if #orderedWanted() == 0 then
			farmToggle:Set(false)
			WindUI:Notify({ Title = "跳跃 SCP", Content = "Tick at least one rarity first.", Image = "list" })
			return
		end
		startFarm()
	end,
})

statusRow = farmCard:Paragraph({ Title = "状态", Desc = "idle" })

snipeCard:Toggle({
	Title = "按住特殊",
	Desc = string.format("Inside %ds, stop taking anything ranked lower and wait empty-handed", SNIPE_LEAD),
	Value = false,
	Callback = function(state)
		sniping = state
	end,
})

-- Every clock the server actually publishes, in one place.
--
-- There is only ONE next-special countdown to show: workspace carries NextSpecialLabel
-- and NextSpecialLeft, singular, and that pair is the whole board in the map. The game
-- does not publish a per-rarity schedule, so a row per special would be five copies of
-- one number. What it does publish is the other two families below.
local nextRow = snipeCard:Paragraph({ Title = "下一个特殊", Desc = "reading..." })
local outRow = snipeCard:Paragraph({ Title = "在地图上", Desc = "counting..." })
local eventRow = snipeCard:Paragraph({ Title = "事件", Desc = "reading..." })

local cashRow = cashCard:Paragraph({ Title = "已收集", Desc = "off" })
local cashToggle

-- Deliberately independent of AUTO FARM: income accrues whether or not you're out
-- fetching blocks, and the sweep fires remotes rather than walking pads, so it works
-- from the top of the tower just as well as from your plot.
cashToggle = cashCard:Toggle({
	Title = "自动收钱",
	Desc = string.format("Every paying stand on your plot, %.2fs apart, then again in %ds", SWEEP_STEP, CASH_POLL),
	Value = false,
	Callback = function(state)
		if not state then
			if cashing then
				cashRow:SetDesc("off") -- guarded so a crash message survives Set(false)
			end
			cashing = false
			return
		end
		cashing = true
		cashGen += 1
		local mine = cashGen -- off-then-on inside one CASH_POLL must not leave two sweepers
		task.spawn(function()
			local alive = function()
				return cashing and running and cashGen == mine
			end
			-- A full plot is ~65s of sweeping at the server's rate, so the row counts up
			-- as it goes. Without it the panel looks frozen for a minute at a time.
			local report = function(done, total)
				cashRow:SetDesc(string.format("sweeping %d/%d", done, total))
			end
			while alive() do
				local ok, n = pcall(collectCash, alive, report)
				if not ok then
					warn("[JumpSCP] cash", n)
					cashing = false
					cashRow:SetDesc("crashed -- see console (F9)")
					cashToggle:Set(false)
					return
				end
				cashRow:SetDesc(n > 0 and (n .. " stands swept") or "no occupied stands -- place some slimes")
				task.wait(CASH_POLL)
			end
		end)
	end,
})

baseCard:Button({
	Title = "设置基地",
	Desc = "Only if the plot lookup lands somewhere wrong -- stand there, press this",
	Callback = function()
		local root = hrp()
		if not root then
			say("no character")
			return
		end
		baseOverride = root.CFrame
		say(string.format("base set: %d, %d, %d", root.Position.X, root.Position.Y, root.Position.Z))
	end,
})

baseCard:Button({
	Title = "回基地",
	Desc = "Plain TP, for getting out of trouble by hand",
	Callback = function()
		say(tp(base()) and "at base" or "no character")
	end,
})

local liveRow = liveCard:Paragraph({ Title = "积木", Desc = "counting..." })

-- Its own thread rather than sharing the status line: the farm writes to that one
-- continuously, and a count that only appears between grabs is no count.
task.spawn(function()
	while running do
		if not slimeFolder() then
			liveRow:SetDesc("workspace.Live.Slimes not found")
		else
			local counts, extra = {}, {}
			for _, t in ipairs(scanBlocks(nil)) do
				counts[t.rarity] = (counts[t.rarity] or 0) + 1
				if not RANK[t.rarity] then
					extra[t.rarity] = true
				end
			end
			local parts = {}
			for _, pair in ipairs(RARITY) do -- best first, same as everywhere else
				if counts[pair[2]] then
					table.insert(parts, pair[1] .. " " .. counts[pair[2]])
				end
			end
			-- Anything the RARITY table above doesn't list, named by its raw attribute.
			-- This is the only place a rarity the game added later becomes visible.
			for rarity in pairs(extra) do
				table.insert(parts, rarity .. "? " .. counts[rarity])
			end
			liveRow:SetDesc(#parts > 0 and table.concat(parts, "   ") or "none spawned")
		end
		task.wait(COUNT_EVERY)
	end
end)

-- Ticks once a second on its own: NextSpecialLeft is written in one lump, so a row
-- driven off AttributeChanged alone would sit on a stale number for minutes. All three
-- rows move on that same beat, so one thread writes all three.
task.spawn(function()
	while running do
		local attr, left = specialAttr(), specialIn()
		if not left then
			nextRow:SetDesc("workspace has no NextSpecialLeft -- nothing scheduled")
		elseif not attr then
			-- The label is a rarity RARITY doesn't list. Print it raw rather than
			-- swallowing it: that's the game having shipped a new tier.
			nextRow:SetDesc(string.format("%s   in %s   no row for it", tostring(specialLabel), clock(left)))
		else
			-- What it is, when, and what this panel is going to do about it -- the last
			-- part is the one worth reading, since a countdown you're not set up to act
			-- on looks identical to one you are.
			local parts = { SHOWN[attr] }
			table.insert(parts, left > 0 and ("in " .. clock(left)) or "due now")
			if not chosen[attr] then
				table.insert(parts, "not ticked")
			elseif not sniping then
				table.insert(parts, "snipe off")
			elseif left <= SNIPE_LEAD then
				table.insert(parts, "holding")
			else
				table.insert(parts, string.format("holds at %ds", SNIPE_LEAD))
			end
			nextRow:SetDesc(table.concat(parts, "   "))
		end

		-- Specials already spawned, with the time left before they despawn. Best first,
		-- because scanBlocks sorts. Blocks in someone's hands aren't here -- scanBlocks
		-- skips them, and one you can't reach isn't a countdown you can act on.
		--
		-- A trailing * means the block's parts haven't streamed to you yet, which is
		-- normal for anything more than a zone or two up. It's still a real target;
		-- the grab hops there and waits for it to arrive.
		local out = {}
		for _, t in ipairs(scanBlocks(nil)) do
			if (RANK[t.rarity] or -1) >= SPECIAL_RANK then
				local gone = despawnIn(t.model)
				table.insert(
					out,
					(SHOWN[t.rarity] or t.rarity) .. (gone and " " .. clock(gone) or "") .. (t.streamed and "" or "*")
				)
			end
		end
		outRow:SetDesc(#out > 0 and table.concat(out, "   ") or "no specials out")

		local live = {}
		for _, e in ipairs(events()) do
			table.insert(live, e.name .. " " .. clock(e.left))
		end
		eventRow:SetDesc(#live > 0 and table.concat(live, "   ") or "none running")

		task.wait(1)
	end
end)

-- close ----------------------------------------------------------------------
-- The red topbar button destroys the window after WindUI's own confirm dialog, so
-- teardown hangs off OnDestroy and both exits share it. ponytail: rerun to come back.
local function shutdown()
	running, farming, cashing = false, false, false
	for _, c in ipairs(watchers) do
		pcall(function()
			c:Disconnect()
		end)
	end
	table.clear(watchers)
end

Window:OnDestroy(function()
	shutdown()
	if getgenv then
		getgenv().jumpSCPStop = nil -- both exits clear the slot, or the next paste calls
	end -- a stop closure whose Window is already destroyed
end)

if getgenv then
	getgenv().jumpSCPStop = function()
		shutdown()
		pcall(function()
			Window:Destroy()
		end)
		getgenv().jumpSCPStop = nil
	end
end
