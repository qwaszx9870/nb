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

--[[ Juragan Kosan -- best-price rent deals, rent, furnishing, repairs, staff, stage upgrades, free claims (100047252348429)

     DEALS   : Request("Negotiate", prospect, room, rent). The server rolls the same odds the client shows
               (TenantRules.Chance; its reply carried the same 0.55), so every try is priced for the best expected
               rent given the tries left. Above the prospect's top budget the odds fall slowly until 1.25x, so a
               first try goes there. Seen: 1.73M signed on a 1.385M top budget.
     RENT    : Request("CollectRent") takes every room at once. Rent is due every 90s.
     ROOMS   : Request("RenovateRoom", id), then furniture through Request("PlaceDraft", id, list), which buys and
               places in one call. Spots are checked with the game's own Placement.Validate first.
               A stat is the sum of its items' points, best first, each next one worth x0.6 (fits all seven stats
               of a 22 item room). Quality = stats / 70. Furniture can come by truck (1 item 10s, 15 items over a
               minute). Rent is fixed until a lease ends, so rented rooms are topped up only in the last 2 months.
     SPEND   : empty rooms to your target quality first, then staff, then the next stage, then the backyard.
     REPAIR  : Request("StartRepair", room) -> token, Request("FinishRepair", token) 1.8s later. Sooner answers
               "Terlalu cepat" and burns the token. The minigame itself is never checked.
     DRAMA   : picks the choice whose effect text is best for happiness, rent and reputation.
     TRASH   : bins are prompts only, so this teleports: bin -> front bin -> back where you stood (~1.5s).
               A full bin makes the room dirty and the tenant unhappy. The truck is a remote.
     THIEF   : Request("ThiefAction", "capture") is refused from afar ("Terlalu jauh", tried at 286 studs), so this
               teleports: thief -> blue ring -> Request("ThiefAction", "call_police") -> back. About 2s in all.
     CAT     : the Sultan Cat, every 25 min, 10 gems to the first player who pets it. Teleports.
     FREE    : daily, free spin (5h), missions and their bonus, offline income.

     Everything except TRASH, THIEF and CAT is a remote that works from anywhere.
     Movement: jumps of 5..150 studs all held, glides to 3000 studs/s too (2026-12-20); jumps over 150 not tried.

     Probed and dead (do not re-probe):
       furniture / staff of a later stage        "Terbuka di Stage 2" / "Butuh bangunan Stage 2"
       FinishRepair sooner than ~1.7s            refused, and the token dies with it
       a second spin before the timer            "Tiket spin kurang"
       GetState more than twice in a row         rate_limited; the Sync event carries the same table
     Not wired, break-even: CharmProspect (+10% top budget when it works, one try lost when not; 1 of 3 worked).
     Not wired (Robux): BuyFacilityPack, SpinBuy, SpinAd, PromptVillaLicense, GiftSend, passes.
     Not wired (admin / dev only): every Admin* command, OwnerBroadcast, AptDev.
     Not wired (other systems): PetRoll / PetRollGems / PetBuy / PetEquip / PetSell / PetBuySlot (cat gacha),
       Pasar* / Beach* / BaksoBuy (food stalls), BuyMotor, Apt* (the Stage 6+ city), BuyVillaLicense / Travel,
       UpgradeTrashBag / UpgradeTrashBin (a trip is 1.5s as it is), QuestReroll, BuyItem / PlaceItem (PlaceDraft does
       both), SellItem / SellItems (half price back), TravelState, SpinState is only read,
       BuyPassWithGems, CopyRoom, GroupClaim (closed in this game), EvictTenant, RedeemCode.

     RightControl opens / closes the panel (so does the Zegion logo). Stop: getgenv().juraganKosanStop() ]]

-- config ---------------------------------------------------------------------
local CALL_GAP = 0.3 -- between any two server calls; raise if "rate_limited" shows up in F9
local CALL_TIMEOUT = 8 -- a call that never answers is given up on
local RATE_WAIT = 0.8 -- after a rate_limited answer
local STATE_STALE = 20 -- no Sync for this long: ask for the state
local PROSPECT_POLL = 4 -- while a room is empty
local DEAL_FLOOR = 0.85 -- sign only at this share of the room's market rent or better ...
local VACANT_MAX = 150 -- ... until the room has been empty this many seconds
local OVER_BUDGET = 1.25 -- the odds drop to a fifth above this multiple of the top budget
local REPAIR_WAIT = 1.8 -- the server refuses under ~1.7
local DECAY = 0.6 -- each next item on one stat counts this much of the one before
local SLOT_COST = 120000 -- added to every price when ranking furniture: raise for fewer, bigger items
local UPKEEP_WEIGHT = 1.25 -- items that can break are ranked as if they cost this much more
local MIN_CHUNK = 500000 -- do not buy furniture for less than this unless it finishes the room
local STAFF_SHARE = 0.03 -- train staff only when it costs under this share of the next stage (0.1 stalled stage 1)
local KEEP_CASH = 150000 -- never spend below this (repair parts)
local DRAFT_MAX = 100 -- items per PlaceDraft; the game's own client sends up to 150
local BIN_FULL = 3 -- pieces in a bin worth a trip: at 3 the game counts it as full
local TRUCK_AT = 5 -- the truck comes from this many pieces in the front bin
local HOP = 150 -- longest jump tested, and it held
local HOP_SETTLE = 0.2 -- after each jump, before it is judged
local PRESS_TIME = 3 -- how long one prompt is tried
local THIEF_TIME = 12 -- how long one chase, and one walk to the ring, may take
local CLAIM_POLL = 45
local WATCHDOG = 45

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().juraganKosanStop then
	getgenv().juraganKosanStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[kosan]", ...)
end

-- The strip is drained from a Heartbeat: a loop thread that writes to the window throws
-- "lacking capability Plugin" after its first task.wait.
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

local function jitter(s, f)
	return s * (1 + (math.random() * 2 - 1) * (f or 0.15))
end

-- game -----------------------------------------------------------------------
local Remotes = ReplicatedStorage:WaitForChild("Remotes", 15)
local Shared = ReplicatedStorage:WaitForChild("Shared", 15)
local Request = Remotes and Remotes:WaitForChild("Request", 10)
local Sync = Remotes and Remotes:WaitForChild("Sync", 10)
if not (Shared and Request and Sync) then
	warn("[kosan] Remotes / Shared not found: not Juragan Kosan, or the game changed")
	return
end
local Placement = require(Shared:WaitForChild("Placement"))
local Catalog = require(Shared:WaitForChild("FurnitureCatalog"))
local Rules = require(Shared:WaitForChild("TenantRules"))
local SultanConfig = require(Shared:WaitForChild("SultanConfig"))
local UITheme = require(Shared:WaitForChild("UITheme"))

local running = true
local conns = {}

local function fmt(n)
	n = n or 0
	for _, s in { { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } } do
		if math.abs(n) >= s[1] then
			return (("%.2f"):format(n / s[1]):gsub("%.?0+$", "")) .. s[2]
		end
	end
	return tostring(math.floor(n))
end
assert(fmt(1730000) == "1.73M" and fmt(24000000) == "24M" and fmt(950) == "950")

local function toast(msg)
	pcall(UITheme.Toast, msg, UITheme.C.green)
end

-- One call at a time with a gap: the server answers rate_limited to bursts, and InvokeServer has no timeout.
local inFlight = false
local function call(...)
	local args = table.pack(...)
	for _ = 1, 4 do
		while inFlight do
			task.wait()
		end
		inFlight = true
		local done, ok, res = false, nil, nil
		task.spawn(function()
			ok, res = pcall(Request.InvokeServer, Request, table.unpack(args, 1, args.n))
			done = true
		end)
		local t0 = os.clock()
		while not done and os.clock() - t0 < CALL_TIMEOUT do
			task.wait()
		end
		task.wait(jitter(CALL_GAP))
		inFlight = false
		if not done then
			return { ok = false, err = "no answer" }
		elseif not ok then
			return { ok = false, err = tostring(res) }
		elseif type(res) ~= "table" then
			return { ok = false, err = "odd answer " .. tostring(res) }
		elseif res.err ~= "rate_limited" then
			return res
		end
		first("rate limit on " .. tostring(args[1]))
		task.wait(jitter(RATE_WAIT))
	end
	return { ok = false, err = "rate_limited" }
end

local S, syncs, syncAt = nil, 0, 0
local function setState(t)
	if type(t) == "table" and t.property then
		S, syncAt = t, os.clock()
		syncs += 1
	end
end
table.insert(conns, Sync.OnClientEvent:Connect(setState))
for _ = 1, 5 do
	setState(call("GetState").state)
	if S then
		break
	end
	task.wait(1)
end
if not S then
	warn("[kosan] the server did not send the save: rejoin and paste again")
	return
end
local function cash()
	return player:GetAttribute("Cash") or S.cash or 0
end
-- After a call that changes the save, decide nothing on the old copy.
local function settle(before)
	local t0 = os.clock()
	while syncs == before and os.clock() - t0 < 1.5 do
		task.wait()
	end
	if syncs == before then
		setState(call("GetState").state)
	end
end
local function change(...)
	local before = syncs
	local r = call(...)
	if r.ok then
		settle(before)
	end
	return r
end

-- A room of the save, in a stable order
local function rooms()
	local list = {}
	for id, r in S.property.rooms do
		table.insert(list, { id = id, r = r })
	end
	table.sort(list, function(a, b)
		return a.id < b.id
	end)
	return list
end

-- loops ----------------------------------------------------------------------
local loops = {}
local function makeLoop(name, every, pass)
	local L = { on = false, gen = 0 }
	function L.set(state)
		L.gen += 1
		L.on = state
		if not state then
			step(name, "idle")
			return
		end
		local mine = L.gen
		local function alive()
			return running and L.on and L.gen == mine
		end
		task.spawn(function()
			while alive() do
				step(name, "pass")
				local ok, err = pcall(pass, alive)
				if not ok then
					warn("[kosan] " .. name .. " threw: " .. tostring(err))
					task.wait(2)
				end
				step(name, "idle")
				task.wait(jitter(every))
			end
		end)
	end
	loops[name] = L
	return L
end

local backoff = {}
local function benched(key)
	return os.clock() < (backoff[key] or 0)
end
local function bench(key, secs)
	backoff[key] = os.clock() + secs
end

local stats = { started = os.clock(), deals = 0, offers = 0, rent = 0, repairs = 0, dramas = 0, trash = 0, items = 0, thieves = 0 }

-- deals ----------------------------------------------------------------------
local targetQuality = 55
local want = { furnish = false, upgrade = false, staff = false, yard = false }

-- Best offer with `tries` left: each refusal leaves the value of the remaining tries.
local function bestOffer(p, room, tries, rep)
	local lo = math.max(50000, math.ceil(p.budget[1] / Rules.Step) * Rules.Step)
	local hi = math.min(30000000, math.floor(p.budget[2] * OVER_BUDGET / Rules.Step) * Rules.Step)
	local stepBy = math.max(1, math.floor((hi - lo) / Rules.Step / 120)) * Rules.Step
	local cost = Rules.Style(p).insult -- a temperamental prospect can lose 2 tries on one refusal
	local odds = {}
	for rent = lo, hi, stepBy do
		table.insert(odds, { rent, Rules.Chance(p, room, rent, rep) })
	end
	local value, pick = { [0] = 0 }, nil
	for k = 1, math.max(1, tries) do
		local v, best = -1, nil
		for _, o in odds do
			local ev = o[2] * o[1] + (1 - o[2]) * value[math.max(0, k - cost)]
			if ev > v then
				v, best = ev, o
			end
		end
		value[k], pick = v, best
	end
	if not pick then
		return nil
	end
	return pick[1], pick[2], value[math.max(1, tries)]
end
do -- more tries are never worth less, and the offer stays inside its bounds
	local p = { budget = { 800000, 1400000 }, prefs = { "comfort" }, minQ = 18, traits = {}, ruleFit = 1 }
	local room = { quality = 48, attrs = { comfort = 5 } }
	local r1, _, v1 = bestOffer(p, room, 1, 50)
	local r3, _, v3 = bestOffer(p, room, 3, 50)
	assert(v3 >= v1 and r1 >= 800000 and r3 <= 1400000 * OVER_BUDGET)
end

local vacantSince = {}
local function vacant()
	local list = {}
	for _, x in rooms() do
		local r = x.r
		if r.unlocked and r.renovated and not r.occupied and not r.rentalBlock then
			vacantSince[x.id] = vacantSince[x.id] or os.clock()
			-- while furnishing runs, a half-empty room is not given away on a long lease
			local ready = not want.furnish or r.quality >= math.min(targetQuality, 45) or os.clock() - vacantSince[x.id] > VACANT_MAX * 2
			if ready then
				table.insert(list, x)
			end
		else
			vacantSince[x.id] = nil
		end
	end
	return list
end

local waiting = 0 -- prospects worth a deal at the last look, for the advert
local deals = makeLoop("deals", PROSPECT_POLL, function(alive)
	local free = vacant()
	if #free == 0 then
		return
	end
	local got = call("GetProspects")
	if not got.ok then
		return
	end
	local stage, rep = S.property.stage, S.reputation
	local best
	waiting = 0
	for _, p in got.list or {} do
		if not benched("p" .. p.id) and (p.patience or 0) > 0 then
			for _, x in free do
				local rent, chance, ev = bestOffer(p, x.r, p.patience, rep)
				local market = Rules.MarketRent(x.r.quality, stage)
				if rent and (ev >= DEAL_FLOOR * market or os.clock() - vacantSince[x.id] > VACANT_MAX) then
					waiting += 1
					if not best or ev > best.ev then
						best = { p = p, x = x, rent = rent, chance = chance, ev = ev }
					end
				end
			end
		end
	end
	if not best then
		say(("%d empty, %d prospects, none worth signing yet"):format(#free, #(got.list or {})))
		return
	end
	local p, x, tries = best.p, best.x, best.p.patience
	while alive() and tries > 0 do
		local rent, chance = bestOffer(p, x.r, tries, rep)
		step("deals", "offer " .. x.id)
		stats.offers += 1
		local before = syncs
		local r = call("Negotiate", p.id, x.id, rent)
		if r.retry then
			task.wait(jitter(0.6))
			r = call("Negotiate", p.id, x.id, rent)
		end
		if not r.ok then
			log(("offer refused: %s %s room %s: %s"):format(p.occId, p.id, x.id, tostring(r.err)))
			bench("p" .. p.id, 30)
			return
		end
		if r.accepted then
			stats.deals += 1
			local msg = ("Room %s: %s signed at %s (top budget %s)"):format(x.id, p.occupation or p.occId, fmt(r.rent or rent), fmt(p.budget[2]))
			say(("%s, odds %.0f%%"):format(msg, chance * 100))
			toast(msg)
			settle(before)
			return
		end
		log(("offer %s at %.0f%% turned down by %s, tries %d -> %d"):format(fmt(rent), chance * 100, p.occId, tries, r.patience or 0))
		tries = r.patience or 0
		task.wait(jitter(0.9))
	end
	bench("p" .. p.id, 300)
end)

-- rent -----------------------------------------------------------------------
makeLoop("rent", 1.5, function()
	local ready = 0
	for _, x in rooms() do
		ready += x.r.rentReady or 0
	end
	if ready <= 0 or benched("rent") then
		return
	end
	local r = change("CollectRent")
	if r.ok then
		stats.rent += r.amount or 0
		say("rent +" .. fmt(r.amount))
	else
		log("rent refused:", r.err)
		bench("rent", 5)
	end
end)

-- rooms ----------------------------------------------------------------------
local function statValue(points) -- points sorted high to low
	local sum, w = 0, 1
	for _, v in points do
		sum += v * w
		w *= DECAY
	end
	return sum
end
assert(math.abs(statValue({ 3, 2 }) - 4.2) < 1e-6)

local function withPoint(points, v)
	local copy, done = {}, false
	for _, x in points do
		if not done and v > x then
			table.insert(copy, v)
			done = true
		end
		table.insert(copy, x)
	end
	if not done then
		table.insert(copy, v)
	end
	return copy
end
assert(table.concat(withPoint({ 3, 1 }, 2), ",") == "3,2,1")

local capSum = 0
for _, c in Catalog.AttributeCaps do
	capSum += c
end

-- Where an item fits: on a table for small things, else with its back to a wall, else anywhere
local function findSpot(stage, roomId, room, placed, it)
	local info = Placement.ItemInfo(it.id)
	if not info or not Placement.ZoneAllows(it, roomId) then
		return nil
	end
	local function try(x, y, z, yaw)
		local rec = { id = it.id, x = x, y = y, z = z, yaw = yaw }
		return Placement.Validate(stage, roomId, rec, placed) and rec or nil
	end
	local w, d = info.size.X, info.size.Z
	if it.place == "ceiling" then
		for x = room.x0 + 4, room.x1 - 4, 4 do
			for z = room.z0 + 4, room.z1 - 4, 4 do
				local rec = try(x, room.height, z, 0)
				if rec then
					return rec
				end
			end
		end
		return nil
	end
	if it.place == "surface" then
		for _, f in placed do
			local y = Placement.SurfaceHeightAt(placed, f.x, f.z)
			for _, off in y > 0.01 and { 0, 0.8, -0.8 } or {} do
				local rec = try(f.x, y, f.z + off, f.yaw)
				if rec then
					return rec
				end
			end
		end
	end
	local onWall = it.place == "wall" or it.wallMount
	local bathItem = it.category == "Bathroom"
	for pass = 1, 2 do -- bathroom things in the bathroom first, everything else outside it first
		for _, wall in room.walls or {} do
			if ((wall.bath == "in") == bathItem) == (pass == 1) then
				for a = math.ceil((wall.s0 + w / 2 + 0.1) * 2) / 2, wall.s1 - w / 2 - 0.1, 0.5 do
					for _, y in onWall and { 5, 6, 4, 7, 3, 8, 2 } or { 0 } do
						for _, side in onWall and { 0 } or { -1, 1 } do
							local at = onWall and wall.at or Placement.Snap(wall.at + side * (d / 2 + 0.1), true)
							local rec
							if wall.axis == "x" then
								rec = try(at, y, a, wall.yaw)
							else
								rec = try(a, y, at, wall.yaw)
							end
							if rec then
								return rec
							end
						end
					end
				end
			end
		end
	end
	if onWall then
		return nil
	end
	for x = room.x0 + 1, room.x1 - 1 do
		for z = room.z0 + 1, room.z1 - 1 do
			local rec = try(x, 0, z, 0)
			if rec then
				return rec
			end
		end
	end
	return nil
end

-- Picks by points gained per rupiah. Every stat up to what tenants ask for counts triple, so any kind of tenant
-- fits; the rest only raises quality.
local function planRoom(roomId, r, budget, alive)
	local stage = S.property.stage
	local room = Placement.Room(stage, roomId)
	if not room then
		return nil
	end
	local placed, owned, points, dead = {}, {}, {}, {}
	local hasBed, hasStore = false, false
	for k in Catalog.AttributeCaps do
		points[k] = {}
	end
	local function add(rec)
		local it = Catalog.ById[rec.id]
		-- Validate skips whatever has the same uid as the piece being tried, and a nil uid matches a nil uid
		table.insert(placed, { id = rec.id, uid = rec.uid or "plan" .. #placed, x = rec.x, y = rec.y, z = rec.z, yaw = rec.yaw })
		owned[rec.id] = true
		if it then
			hasBed = hasBed or it.category == "Beds"
			hasStore = hasStore or it.category == "Storage"
			for k, v in it.attrs or {} do
				if v > 0 and points[k] then
					points[k] = withPoint(points[k], v)
				end
			end
		end
	end
	for _, f in r.furniture or {} do
		add(f)
	end
	for _, o in S.orders or {} do -- still on the truck: paid for, but not in the room yet
		if tostring(o.roomId) == tostring(roomId) then
			for _, f in o.items or {} do
				add(f)
			end
		end
	end
	local function score()
		local q, met = 0, true
		for k, cap in Catalog.AttributeCaps do
			local v = math.min(cap, statValue(points[k]))
			q += v
			met = met and v >= (Rules.PrefTarget[k] or 0) * 0.95
		end
		return q / capSum * 100, met
	end
	local function gain(it)
		local g = 0
		for k, v in it.attrs or {} do
			if v > 0 and points[k] then
				local cap, goal = Catalog.AttributeCaps[k], Rules.PrefTarget[k] or 0
				local a, b = statValue(points[k]), statValue(withPoint(points[k], v))
				g += math.min(cap, b) - math.min(cap, a) + 2 * (math.min(goal, b) - math.min(goal, a))
			end
		end
		local breaks = it.maint and it.maint.type ~= "none"
		return g / (it.price * (breaks and UPKEEP_WEIGHT or 1) + SLOT_COST)
	end
	local pool = {}
	for _, it in Catalog.Items do
		local sold = it.price and it.price > 0 and not it.pass and it.category ~= "Premium" and it.category ~= "Finishes"
		if sold and not owned[it.id] and (it.unlock and it.unlock.stage or 1) <= stage then
			table.insert(pool, it)
		end
	end
	local recs, spent = {}, 0
	while alive() do
		local q, met = score()
		local need = not hasBed and "Beds" or not hasStore and "Storage" or nil
		if not need and q >= targetQuality and met then
			break
		end
		local best, bg = nil, 0
		for _, it in pool do
			if not dead[it.id] and spent + it.price <= budget and (not need or it.category == need) then
				local g = gain(it)
				if g > bg then
					best, bg = it, g
				end
			end
		end
		if not best then
			break
		end
		dead[best.id] = true
		local rec = findSpot(stage, roomId, room, placed, best)
		if rec then
			table.insert(recs, rec)
			add(rec)
			spent += best.price
		end
		task.wait()
	end
	local q, met = score()
	return { recs = recs, cost = spent, quality = q, done = q >= targetQuality and met, rentable = hasBed and hasStore }
end

-- true while there is still something to save for here
local function roomsPass(alive)
	local list = {}
	for _, x in rooms() do
		local r = x.r
		local ending = r.tenant and (r.tenant.cyclesLeft or 9) <= 2
		if r.unlocked and r.renovated and (not r.occupied or ending) and not benched("f" .. x.id) then
			table.insert(list, x)
		end
	end
	table.sort(list, function(a, b)
		if (a.r.occupied == true) ~= (b.r.occupied == true) then
			return not a.r.occupied
		end
		return a.r.quality > b.r.quality -- finish one room before starting the next
	end)
	for _, x in list do
		step("spend", "plan " .. x.id)
		local plan = planRoom(x.id, x.r, cash() - KEEP_CASH, alive)
		if plan and #plan.recs == 0 and not plan.done and plan.rentable then
			first("room " .. x.id .. " at its best for now", ("quality %.0f"):format(plan.quality))
		end
		if plan and #plan.recs > 0 then
			if not plan.done and plan.cost < MIN_CHUNK then
				say(("saving for furniture in %s (quality %d)"):format(x.id, x.r.quality))
				return true
			end
			for i = 1, #plan.recs, DRAFT_MAX do
				local part = table.move(plan.recs, i, math.min(#plan.recs, i + DRAFT_MAX - 1), 1, {})
				local r = change("PlaceDraft", x.id, part)
				if not r.ok then
					log("furniture refused in " .. x.id .. ":", r.err)
					bench("f" .. x.id, 30)
					return true
				end
				stats.items += #part
			end
			local now = S.property.rooms[x.id]
			say(("room %s: %d items for %s, quality %d (planned %.0f)"):format(x.id, #plan.recs, fmt(plan.cost), now and now.quality or 0, plan.quality))
			return true
		elseif plan and plan.done then
			bench("f" .. x.id, 20)
		end
	end
	-- last: a renovated room earns nothing until it is furnished, so finish those before opening another
	for _, x in rooms() do
		if x.r.unlocked and not x.r.renovated and not benched("new" .. x.id) then
			if cash() - KEEP_CASH < x.r.renovateCost then
				say(("saving for the renovation of %s (%s)"):format(x.id, fmt(x.r.renovateCost)))
				return true
			end
			local r = change("RenovateRoom", x.id)
			if not r.ok then
				bench("new" .. x.id, 30)
			end
			say(r.ok and ("renovated room " .. x.id) or ("renovation refused: " .. tostring(r.err)))
			return true
		end
	end
	return false
end

-- staff ----------------------------------------------------------------------
-- hire prices live in a local table of the game's ClientMain (Rp = x3000), not in a module
local STAFF = {
	{ id = "receptionist", name = "Receptionist", hire = 390000 },
	{ id = "ops2", name = "Cleaner 1", hire = 660000, train = true },
	{ id = "ops1", name = "Technician 1", hire = 360000, train = true },
	{ id = "clean2", name = "Cleaner 2", hire = 450000, train = true },
	{ id = "tech2", name = "Technician 2", hire = 540000, train = true },
	{ id = "clean3", name = "Cleaner 3", hire = 450000, train = true },
	{ id = "tech3", name = "Technician 3", hire = 780000, train = true, stage = 4 },
	{ id = "tech4", name = "Technician 4", hire = 1020000, train = true, stage = 5 },
	{ id = "cs", name = "Customer Service", hire = 480000, stage = 2 },
	{ id = "mediator", name = "Drama Manager", hire = 900000 },
	{ id = "caretaker", name = "Rent Collector", hire = 270000 },
	{ id = "security", name = "Guard (50 gems)", gems = 50 },
	{ id = "bodyguard", name = "Bodyguard (250 gems)", gems = 250, stage = 3 },
}
local TRAIN = { 750000, 1950000, 4500000, 10500000 } -- to level 2, 3, 4, 5
-- Only the receptionist adds something the toggles do not (one more try per prospect, easier renewals). A cleaner
-- and a technician cost 240K every 90s, and Auto Repair and Auto Trash do their work for nothing.
local hireSet = { ["Receptionist"] = true }

local function staffPass()
	local have = {}
	for _, s in S.staff or {} do
		have[s.role] = s
	end
	local limit = STAFF_SHARE * (S.upgrade and S.upgrade.cost or cash())
	for _, s in STAFF do
		if hireSet[s.name] and (s.stage or 1) <= S.property.stage and not benched("s" .. s.id) then
			local mine = have[s.id]
			local level = mine and mine.level or 1
			local verb, cost
			if not mine then
				local owned = s.gems and S[s.id .. "Owned"]
				if s.gems and not owned and (S.gems or 0) < s.gems then
					continue
				end
				verb, cost = "HireStaff", s.hire or 0
			elseif s.train and TRAIN[level] and TRAIN[level] <= limit then
				verb, cost = "TrainStaff", TRAIN[level]
			end
			if verb and cost <= cash() - KEEP_CASH then
				local r = change(verb, s.id)
				bench("s" .. s.id, r.ok and 3 or 60)
				say(("%s %s: %s"):format(verb == "HireStaff" and "hire" or "train", s.name, r.ok and "done" or tostring(r.err)))
				return true
			end
		end
	end
	return false
end

-- spend ----------------------------------------------------------------------
-- One loop owns the cash, so a saving rule is never undercut by another buyer.
local spend = makeLoop("spend", 2, function(alive)
	if want.furnish and roomsPass(alive) then
		return
	end
	if want.staff and staffPass() then
		return
	end
	local up = S.upgrade
	local blockedByRep = up and (up.repHave or 0) < (up.repNeeded or 0)
	if want.yard and S.extras and not S.extras.expansion and S.property.stage >= (S.extras.expansionStage or 2) and not benched("yard") then
		-- +8 reputation: worth it now only when reputation is what holds the next stage back, or nothing else is left
		if (blockedByRep or not up or not want.upgrade) and cash() - KEEP_CASH >= S.extras.expansionCost then
			local r = change("BuyExpansion")
			say("backyard expansion: " .. (r.ok and "bought" or tostring(r.err)))
			bench("yard", 60)
			return
		end
	end
	if want.upgrade and up and not benched("up") then
		if blockedByRep or (up.tenantsHave or 0) < (up.tenantsNeeded or 0) then
			say(("stage %d needs %d/%d tenants, %d/%d reputation"):format(up.stage, up.tenantsHave or 0, up.tenantsNeeded or 0, up.repHave or 0, up.repNeeded or 0))
		elseif cash() >= up.cost then
			local r = change("Upgrade")
			say(r.ok and ("upgraded to stage " .. up.stage) or ("upgrade refused: " .. tostring(r.err)))
			if r.ok then
				toast("Stage " .. up.stage .. " built")
			end
			bench("up", 10)
		else
			say(("saving for stage %d: %s of %s"):format(up.stage, fmt(cash()), fmt(up.cost)))
		end
	end
end)
local function setWant(key)
	return function(state)
		want[key] = state
		local any = want.furnish or want.upgrade or want.staff or want.yard
		if any ~= spend.on then
			spend.set(any)
		end
	end
end

-- upkeep ---------------------------------------------------------------------
makeLoop("repair", 2, function(alive)
	for _, x in rooms() do
		if x.r.issues and next(x.r.issues) and not benched("r" .. x.id) and alive() then
			step("repair", "room " .. x.id)
			local r = call("StartRepair", x.id)
			if r.ok and r.token then
				task.wait(REPAIR_WAIT + math.random() * 0.4)
				r = change("FinishRepair", r.token)
			end
			if r.ok then
				stats.repairs += 1
				say(("repaired room %s: %s"):format(x.id, tostring(r.name)))
			else
				log("repair refused in " .. x.id .. ":", r.err)
				bench("r" .. x.id, 10)
			end
		end
	end
end)

-- The effect line of a choice, as points. The server writes it in Indonesian whatever language you play in.
local HAPPY, ANGRY, PAYS, EARNS, LEAVES = "\u{1F60A}", "\u{1F620}", "\u{1F4B8}", "\u{1F4B0}", "\u{1F6AA}"
local function effectScore(text, happy)
	text = (text or ""):gsub("\u{2212}", "-")
	local n = 0
	for need in text:gmatch("\u{2265}%s*(%d+)") do -- "needs happiness >= 65": a refused raise can cost the tenant
		if (happy or 0) < tonumber(need) then
			n -= 30
		end
	end
	for v in text:gmatch(HAPPY .. "%s*([%+%-]%d+)") do
		n += tonumber(v)
	end
	for v in text:gmatch(ANGRY .. "%s*([%+%-]%d+)") do
		n += tonumber(v)
	end
	for v in text:gmatch("Reputasi%s*([%+%-]%d+)") do
		n += tonumber(v) * 4
	end
	for v in text:gmatch("Sewa%s*%-(%d+)%%") do
		n -= tonumber(v) * 2
	end
	if text:find("peluang +", 1, true) then
		n += 6
	end
	if text:find(EARNS, 1, true) then
		n += 6
	end
	if text:find(PAYS, 1, true) then -- 90K for a dirty kitchen, and that one comes back every month
		n -= 5
	end
	if text:find("tertunda", 1, true) or text:find("kebiasaan", 1, true) then
		n -= 3
	end
	if text:find(LEAVES, 1, true) then
		n -= 50
	end
	return n
end
assert(effectScore(PAYS .. " \u{B7} Reputasi +2") == 3 and effectScore("Sewa \u{2212}10% permanen \u{B7} " .. HAPPY .. " +10") == -10)
assert(effectScore(EARNS .. " +10% \u{B7} butuh " .. HAPPY .. " \u{2265} 65", 88) == 6 and effectScore("\u{2265} 65", 60) == -30)
assert(effectScore(LEAVES .. " Penyewa keluar") < effectScore(ANGRY .. " \u{2212}6"))

makeLoop("drama", 3, function(alive)
	for _, e in S.drama and S.drama.events or {} do
		if alive() and not benched("d" .. e.id) then
			local best, bs = nil, -math.huge
			local seen = {}
			for _, c in e.choices or {} do
				local v = effectScore(c.effect, e.sat)
				table.insert(seen, ("%s=%d"):format(tostring(c.id), v))
				if v > bs then
					best, bs = c, v
				end
			end
			if best then
				first("drama " .. tostring(e.kind), tostring(best.effect))
				local r = change("DramaChoose", e.id, best.id)
				bench("d" .. e.id, 30)
				stats.dramas += r.ok and 1 or 0
				say(("drama %s in %s: %s (%s)%s"):format(tostring(e.kind), tostring(e.roomId), tostring(best.id), table.concat(seen, " "), r.ok and "" or " refused: " .. tostring(r.err)))
			end
		end
	end
end)

-- body -----------------------------------------------------------------------
local function root()
	local ch = player.Character
	return ch and ch:FindFirstChild("HumanoidRootPart")
end
local busy = false
local function withBody(fn) -- true when it ran, not when it succeeded
	if busy or not root() then
		return false
	end
	busy = true
	local home = root().CFrame
	local ok, err = pcall(fn, home)
	busy = false
	if not ok then
		warn("[kosan] errand threw: " .. tostring(err))
	end
	return true
end

local function hopTo(pos)
	for _ = 1, 12 do
		local hrp = root()
		if not hrp then
			return false
		end
		local gap = pos - hrp.Position
		if gap.Magnitude < 4 then
			return true
		end
		local to = gap.Magnitude <= HOP and pos or hrp.Position + gap.Unit * (HOP - 5)
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.CFrame = CFrame.new(to) * hrp.CFrame.Rotation
		task.wait(HOP_SETTLE)
		hrp = root()
		if hrp and (hrp.Position - to).Magnitude > 15 then
			log(("jump undone %d studs from the target"):format((hrp.Position - pos).Magnitude))
		end
	end
	local hrp = root()
	return hrp ~= nil and (hrp.Position - pos).Magnitude < 8
end

-- Press where you stand until `done` says the server took it
local function press(prompt, spot, done)
	local t0, nextFire = os.clock(), 0
	while os.clock() - t0 < PRESS_TIME and not done() do
		local hrp = root()
		if not hrp or not prompt.Parent then
			break
		end
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.CFrame = CFrame.new(spot) * hrp.CFrame.Rotation
		if os.clock() >= nextFire then
			nextFire = os.clock() + jitter(0.4)
			pcall(fireproximityprompt, prompt)
		end
		task.wait()
	end
	return done()
end

local function bag()
	return player:GetAttribute("TrashBag") or 0
end
local function myTrash()
	local world = workspace:FindFirstChild("TrashWorld")
	return world and world:FindFirstChild("Plot" .. tostring(player:GetAttribute("PlotId")))
end
local function promptOf(model, name)
	local p = model:FindFirstChild(name, true)
	return p and p:IsA("ProximityPrompt") and p.Parent and p.Parent:IsA("BasePart") and p or nil
end

makeLoop("trash", 3, function(alive)
	local t = S.trash
	if t and (t.big or 0) >= math.max(TRUCK_AT, (t.bigCap or 20) * 0.5) and not t.truck and not benched("truck") then
		local r = change("TrashCallTruck")
		bench("truck", 60)
		say("garbage truck: " .. (r.ok and "called" or tostring(r.err)))
	end
	local plot = myTrash()
	if not plot then
		first("trash", "your bins are not loaded here")
		return
	end
	local full, big = {}, nil
	for _, m in plot:GetChildren() do
		if m:GetAttribute("BigCap") then
			big = m
		elseif (m:GetAttribute("Fill") or 0) >= BIN_FULL and not benched(m) and promptOf(m, "Take") then
			table.insert(full, m)
		end
	end
	local dump = big and promptOf(big, "Dump")
	if not dump or (#full == 0 and bag() == 0) or benched("dump") then
		return
	end
	withBody(function(home)
		local function empty()
			if bag() == 0 then
				return true
			end
			local spot = dump.Parent.Position + Vector3.new(0, 2, 4)
			local ok = hopTo(spot) and press(dump, spot, function()
				return bag() == 0
			end)
			if not ok then
				log("could not empty the bag, front bin at", big:GetAttribute("Fill"))
				bench("dump", 30)
			end
			return ok
		end
		for _, m in full do
			if not alive() then
				break
			end
			step("trash", m.Name)
			if bag() >= (player:GetAttribute("TrashBagCap") or 5) and not empty() then
				break
			end
			local take = promptOf(m, "Take")
			local spot = take and take.Parent.Position + Vector3.new(0, 2, 3)
			local had = bag()
			if take and hopTo(spot) and press(take, spot, function()
				return bag() > had
			end) then
				stats.trash += bag() - had
			else
				log("bin not taken:", m.Name)
				bench(m, 20)
			end
		end
		empty()
		hopTo(home.Position)
		say(("trash out, %d pieces so far"):format(stats.trash))
	end)
end)

-- The game runs the thief as a state on its model: Intruding / Escaping -> Captured / Escorting (walk it to the
-- blue ring) -> WaitingForPolice -> PoliceArriving -> PolicePickup -> Completed.
makeLoop("thief", 0.6, function(alive)
	local events = workspace:FindFirstChild("ThiefEvents")
	local t = events and events:FindFirstChild("Thief_" .. player.UserId)
	if not t or benched(t) then
		return
	end
	local function state()
		return t.Parent and t:GetAttribute("State") or "gone"
	end
	local function loose()
		local s = state()
		return s == "Intruding" or s == "Escaping"
	end
	local function held()
		local s = state()
		return s == "Captured" or s == "Escorting"
	end
	if loose() or held() then
		withBody(function(home)
			local t0, err = os.clock(), nil
			while alive() and loose() and os.clock() - t0 < THIEF_TIME do
				local body = t:FindFirstChild("HumanoidRootPart")
				if not body then
					err = "not loaded"
					break
				end
				step("thief", "catching")
				hopTo(body.Position + Vector3.new(0, 1, 2))
				err = call("ThiefAction", "capture").err
			end
			if not held() then
				log("thief not caught:", state(), tostring(err))
				bench(t, 5)
			else
				stats.thieves += 1
				first("thief caught", state())
			end
			local ring = Vector3.new(t:GetAttribute("HoldingX") or 0, (t:GetAttribute("HoldingY") or 0.5) + 3, t:GetAttribute("HoldingZ") or 0)
			t0 = os.clock()
			while alive() and held() and os.clock() - t0 < THIEF_TIME do
				step("thief", "to the ring")
				hopTo(ring)
				for _, d in events:GetDescendants() do
					if d.Name == "PlacePrompt" and d:IsA("ProximityPrompt") and d.Parent:IsA("BasePart") and (d.Parent.Position - ring).Magnitude < 15 then
						press(d, ring, function()
							return not held()
						end)
					end
				end
				task.wait(0.3)
			end
			if held() then
				log("thief not handed over:", state())
				bench(t, 5)
			end
			hopTo(home.Position)
		end)
	end
	if state() == "WaitingForPolice" then
		local r = call("ThiefAction", "call_police")
		bench(t, 5)
		say("thief caught, police: " .. (r.ok and "called" or tostring(r.err)))
	end
end)

makeLoop("cat", 2, function()
	local untilAt = workspace:GetAttribute("JKS_SultanUntil")
	if not untilAt or untilAt <= workspace:GetServerTimeNow() or benched("cat") then
		return
	end
	withBody(function(home)
		local area = workspace:GetAttribute("JKS_SultanArea")
		local cat = workspace:FindFirstChild("KucingSultan")
		if not cat then -- streamed out: look at each spot of the area the game names
			for _, s in SultanConfig.Spots do
				if s[3] == area and not cat then
					hopTo(Vector3.new(s[1], home.Position.Y, s[2]))
					task.wait(0.7)
					cat = workspace:FindFirstChild("KucingSultan")
				end
			end
		end
		local prompt = cat and cat:FindFirstChildWhichIsA("ProximityPrompt", true)
		if prompt then
			local gems = player:GetAttribute("Gems") or 0
			local spot = cat.Position + Vector3.new(0, 2, 3)
			local ok = hopTo(spot) and press(prompt, spot, function()
				return (player:GetAttribute("Gems") or 0) > gems
			end)
			say("Sultan Cat: " .. (ok and "+10 gems" or "someone else got it"))
			bench("cat", ok and 300 or 10)
		else
			log("Sultan Cat not found near", tostring(area))
			bench("cat", 15)
		end
		hopTo(home.Position)
	end)
end)

-- free -----------------------------------------------------------------------
makeLoop("claims", CLAIM_POLL, function()
	if not benched("offline") then
		bench("offline", 1e9)
		if call("OfflineState").pending then
			local r = call("ClaimOffline")
			say("offline income: " .. (r.ok and "+" .. fmt(r.amount) or tostring(r.err)))
		end
	end
	if not benched("daily") then
		local d = call("DailyState")
		bench("daily", 600)
		if d.ok and d.canClaim then
			local r = call("DailyClaim")
			say("daily reward: " .. tostring(r.ok and r.text or r.err))
		end
	end
	if player:GetAttribute("SpinReady") and not benched("spin") then
		local s = call("SpinState")
		bench("spin", 120)
		if s.ok and (s.freeIn or 1) <= 0 then -- only the free one; tickets stay yours
			local r = call("SpinRun", 1)
			say("free spin: " .. (r.ok and ("+%s cash, +%d gems"):format(fmt(r.cash), r.gems or 0) or tostring(r.err)))
		end
	end
	local q = call("QuestState")
	if q.ok then
		for _, m in q.list or {} do
			if m.done and not m.claimed then
				local r = call("QuestClaim", m.i)
				say("mission: " .. (r.ok and ("+%s, +%d gems"):format(fmt(r.cash), r.gems or 0) or tostring(r.err)))
			end
		end
		if q.bonus and q.bonus.ready and not q.bonus.claimed then
			local r = call("QuestClaim", "bonus")
			say("mission bonus: " .. (r.ok and ("+%d gems"):format(r.gems or 0) or tostring(r.err)))
		end
	end
end)

local keepGems = 0
makeLoop("advert", 10, function()
	local price = S.extras and S.extras.advertGems
	local live = (player:GetAttribute("AdUntil") or 0) > workspace:GetServerTimeNow()
	if not price or live or benched("ad") or player:GetAttribute("KosanClosed") or (S.gems or 0) - price < keepGems then
		return
	end
	if #vacant() > 0 and waiting == 0 then
		local r = change("Advertise")
		bench("ad", r.ok and 300 or 60)
		say("advert: " .. (r.ok and "running for 5 minutes" or tostring(r.err)))
	end
end)

-- watchdog -------------------------------------------------------------------
task.spawn(function()
	while running do
		task.wait(5)
		if running and os.clock() - syncAt > STATE_STALE then
			setState(call("GetState").state)
		end
		for name, m in marks do
			if loops[name] and loops[name].on and m[1] ~= "idle" and os.clock() - m[2] > WATCHDOG then
				warn(("[kosan] %s stuck %ds at: %s"):format(name, os.clock() - m[2], m[1]))
				m[2] = os.clock()
			end
		end
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Juragan Kosan", statusBar = true })
if not Window then
	running = false
	for _, c in conns do
		c:Disconnect()
	end
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "house")
local Money = Tab:AddLeftGroupbox("Rent", "banknote")
local Care = Tab:AddLeftGroupbox("Upkeep", "wrench")
local Grow = Tab:AddRightGroupbox("Grow", "trending-up")
local Free = Tab:AddRightGroupbox("Extras", "gift")

local function row(box, idx, text, tip, fn)
	box:AddToggle(idx, {
		Text = text,
		Tooltip = tip,
		Default = false,
		Callback = function(state)
			local ok, err = pcall(fn, state)
			if not ok then
				warn("[kosan] toggle failed:", err)
			end
		end,
	})
end

row(Money, "Deals", "Auto Deal", "Signs the best tenant waiting at the price with the best expected rent. Waits up to 2.5 minutes for a better one", deals.set)
row(Money, "Rent", "Auto Collect Rent", "Every room, the moment it is due, from anywhere", loops.rent.set)
row(Money, "Advert", "Auto Advertise (3 gems)", "Only while a room is empty and nobody worth signing is waiting", loops.advert.set)
Money:AddInput("KeepGems", {
	Text = "广告至少保留（宝石）",
	Default = "0",
	Numeric = true,
	Finished = true,
	Callback = function(text)
		keepGems = math.max(0, tonumber(text) or 0)
	end,
})

row(Grow, "Furnish", "Auto Renovate + Furnish", "Empty rooms first, up to the quality below. Cash only", setWant("furnish"))
Grow:AddSlider("Quality", {
	Text = "要达到的房间品质",
	Tooltip = "苏丹租客想要 55",
	Default = targetQuality,
	Min = 20,
	Max = 100,
	Rounding = 0,
	Callback = function(v)
		targetQuality = v
		for _, x in rooms() do
			backoff["f" .. x.id] = nil
		end
	end,
})
row(Grow, "Upgrade", "Auto Upgrade Building", "Buys the next stage once tenants, reputation and cash are there. With furnishing on, empty rooms come first", setWant("upgrade"))
row(Grow, "Yard", "Auto Backyard Expansion", "18M from Stage 2, +8 reputation. Bought when reputation is what blocks the next stage", setWant("yard"))

row(Care, "Repair", "Auto Repair", "About 2 seconds each, no minigame. Cleans rooms after a tenant leaves too", loops.repair.set)
row(Care, "Drama", "Auto Drama", "Picks the choice that is best for happiness, rent and reputation", loops.drama.set)
row(Care, "Trash", "Auto Trash (teleports)", "Jumps to a full bin, empties it out front and puts you back", loops.trash.set)
row(Care, "Thief", "Auto Catch Thief (teleports)", "Jumps to the thief, takes it to the blue ring out front, calls the police and puts you back", loops.thief.set)
row(Care, "Staff", "Auto Hire + Train", "Hires the staff ticked below and trains them when it is cheap next to the next stage. They are paid every month", setWant("staff"))
local staffNames, staffDefault = {}, {}
for _, s in STAFF do
	table.insert(staffNames, s.name)
	if hireSet[s.name] then
		table.insert(staffDefault, s.name)
	end
end
Care:AddDropdown("StaffPick", {
	Text = "要雇的员工",
	Tooltip = "清洁工和技术员收费做的正是自动修理和自动垃圾免费做的：若关闭那些功能就勾选他们。取消勾选不会解雇任何人",
	Values = staffNames,
	Default = staffDefault,
	Multi = true,
	Callback = function(picked)
		table.clear(hireSet)
		for k, v in picked do
			if v == true then
				hireSet[k] = true
			elseif type(v) == "string" then
				hireSet[v] = true
			end
		end
	end,
})

row(Free, "Claims", "Auto Claim Rewards", "Daily, free spin, missions, offline income", loops.claims.set)
row(Free, "Cat", "Auto Sultan Cat (teleports)", "Every 25 minutes, 10 gems for the first player to pet it. Puts you back after", loops.cat.set)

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
		local rented, total, income = 0, 0, 0
		for _, r in S.property.rooms do
			total += r.unlocked and 1 or 0
			if r.occupied then
				rented += 1
				income += r.rent or (r.tenant and r.tenant.rent) or 0
			end
		end
		pcall(Window.SetStatus, Window, {
			{ "Cash", fmt(cash()) },
			{ "Gems", tostring(S.gems or 0) },
			{ "Stage", tostring(S.property.stage) },
			{ "Rooms", ("%d/%d"):format(rented, total) },
			{ "Rent", fmt(income) .. " / 90s" },
			{ "Rep", tostring(S.reputation or 0) },
			{ "Now", note },
		})
	end)
)

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("JuraganKosan", {})

-- one line a minute, so a long run can be read back
task.spawn(function()
	while running do
		task.wait(60)
		if running then
			log(("summary %ds: cash %s stage %d rep %d | deals %d of %d offers, rent %s | repairs %d dramas %d trash %d thieves %d | items %d"):format(
				os.clock() - stats.started, fmt(cash()), S.property.stage, S.reputation or 0, stats.deals, stats.offers, fmt(stats.rent),
				stats.repairs, stats.dramas, stats.trash, stats.thieves, stats.items
			))
		end
	end
end)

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
	for k in want do
		want[k] = false
	end
	for _, L in loops do
		L.set(false)
	end
	running = false
	for _, c in conns do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().juraganKosanStop = nil
end)

getgenv().juraganKosanStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().juraganKosanStop = nil
end
