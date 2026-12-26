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

--[[ Knife for Animals -- throws, trains, upgrades and claims on its own (103535523451445)

     CATCH    : throws at the best animal in reach, about one catch every 3s, with no throw animation at all
     TRAIN    : stands on your training dummy and takes every x2 bubble
     both on  : timed blocks, train X seconds, catch Y seconds, repeat
     LUCKY    : uses the Lucky Throws you already own
     BUY      : dummy, knives, pen slots; cheapest affordable first, cash only
     ANIMALS  : equip best, sell the weakest above a bag size you set
     CLAIMS   : playtime gifts, daily reward, index rewards, daily missions, like codes

     Teleports between your dummy and the throwing deck (~65 studs, two hops). Everything else is
     a remote that works from anywhere.

     How it works (probed through zbridge, 2026-12-19, v613):
       ThrowStage("enter" / "leave")   on the deck; the server sets the ThrowSlot attribute
       KnifeThrow("throw", {id, from, to})   the server answers in ~0.1s on CatchResult; the animal is in
                                       the bag then. The flight, the film and the reveal are only client
       a refused throw                 "TooSoon": the wait after a catch is that knife's flight time (longer for
                                       a further animal) plus ~1.3s. A try within ~0.65s of the last one gets no answer at all
       TreadmillTap(offer)             the x2 bubble: offer = the TreadmillTapOffer attribute, new every ~6s
       UpgradeTreadmill                from anywhere, but refused while you stand on the dummy
       Upgrade (pen) / BaitAction / EquipBest / Sell / ClaimAll / Claim / RedeemCode / LuckyCast   from anywhere
     KnifeStage (client) pins you on the deck, draws the knife and scopes the camera: it looks like the
       server undoing a teleport. It is switched off while the farm runs and back on when it stops.
     PROBED AND DEAD: throws past your reach, throws while on the dummy, throws with the knife put away
       (no answer, 0 of 12), cooldown reset by leave + enter.
     NOT BUILT: merging. FusePets answers "Move closer to the Merge Machine!" and this map has no machine.
     NOT WIRED: anything for Robux (auto throw, triple throw, instant hatch, lucky packs).

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().knifeAnimalsStop() ]]

-- config ---------------------------------------------------------------------
local TRAIN_FOR = 60 -- seconds per training block; the panel changes it
local CATCH_FOR = 60 -- seconds per catching block; the panel changes it
local THROW_PAUSE = 1.4 -- seconds after the knife's own flight time before the next throw; raise if many show as refused
local RETRY_GAP = 0.85 -- seconds between tries after that; under ~0.65 a try is ignored and restarts the wait
local BUBBLE_DELAY = 0.6 -- seconds before taking a bubble (it lasts 4)
local HOP = 40 -- longest single teleport, held live; a longer trip is cut into hops of this
local HOP_SETTLE = 0.12 -- after a hop, for the server to see the new position
local BAG_KEEP = 50 -- sell the weakest above this many animals in the bag; the panel changes it
local SHOP_EVERY = 2 -- seconds between shop / animals passes
local REFUSED_WAIT = 45 -- leave a refused purchase alone for this long
local CODES_EVERY = 900 -- seconds before a code that is not open yet is tried again
local CALL_TIMEOUT = 5 -- a remote that has not answered by now counts as refused
local AFK_EVERY = 240 -- seconds between fake key presses; the game rejoins you after ~15 min without input

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local RS = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer

if getgenv and getgenv().knifeAnimalsStop then
	getgenv().knifeAnimalsStop() -- re-running must not stack a second panel/loop
end

-- world ----------------------------------------------------------------------
local R = RS:WaitForChild("Remotes", 10)
local G = RS:WaitForChild("Shared", 10) and RS.Shared:WaitForChild("Game", 10)
if not R or not G then
	warn("[knife] this is not Knife for Animals, or it has not loaded: no Remotes / Shared.Game")
	return
end
local data = require(G.Data).client -- data() is the whole save
local Config = require(G.ContentConfig)
local Scale = require(G.AnimalScale)
local Bait = require(G.Bait)
local PenSlots = require(G.PenSlots)
local Stage = require(G.ThrowStage)
local Missions = require(G.DailyMissions)
local Playtime = require(G.PlaytimeGifts)
local Daily = require(G.DailyRewards)
local LikeCodes = require(G.LikeCodes)
local ThrowXp = require(G.ThrowXp)
local FishingCast = require(G.FishingCast) -- the knife's flight time by distance
local Controllers = player:WaitForChild("PlayerScripts"):WaitForChild("Client"):WaitForChild("Controllers")
local Field = require(Controllers.FieldController)
local KnifeStage = require(Controllers.KnifeStage)
local CatchToast = require(Controllers.CatchToast)

local running = true
local on = {} -- every toggle's state, by its Idx
local pending = {} -- loop threads leave notes here, the Heartbeat drains them
local stats = { caught = 0, best = 0, bubbles = 0 }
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

local function fmt(n)
	local units = { "", "K", "M", "B", "T", "Qd", "Qn", "Sx", "Sp", "Oc", "No", "Dc" }
	local i = 1
	while n >= 1000 and i < #units do
		n, i = n / 1000, i + 1
	end
	return (i == 1 and "%.0f%s" or "%.2f%s"):format(n, units[i])
end
assert(fmt(999) == "999" and fmt(2600000) == "2.60M")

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
		return reply[2]
	end
	return nil
end

local function rootPart()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	return hum and hum.Health > 0 and char:FindFirstChild("HumanoidRootPart") or nil
end

local function hopTo(pos)
	for _ = 1, 20 do
		local root = rootPart()
		if not root then
			return false
		end
		local d = pos - root.Position
		local last = d.Magnitude <= HOP
		player.Character:PivotTo(CFrame.new(last and pos or root.Position + d.Unit * HOP) * root.CFrame.Rotation)
		root.AssemblyLinearVelocity = Vector3.zero
		task.wait(jitter(HOP_SETTLE))
		if last then
			return true
		end
	end
	return false
end

local function padSpot()
	local map = workspace:FindFirstChild("Map")
	local bases = map and map:FindFirstChild("Bases")
	local base = bases and bases:FindFirstChild(tostring(attr("BaseName")))
	local mill = base and base:FindFirstChild("_Treadmill")
	local box = mill and mill:FindFirstChild("BoundingBoxPart")
	return box and box.Position + Vector3.new(0, 1, 0) or nil
end

local function offPad()
	if attr("OnTreadmill") then
		R.ExitTreadmill:FireServer()
		return waitFor(function()
			return not attr("OnTreadmill")
		end, 2)
	end
	return true
end

-- no animation ---------------------------------------------------------------
-- KnifeStage draws the knife, scopes the camera and pins you; the CatchResult handlers play the flight
-- films and reveals. All of it is client only, so the catch is the same without it.
local muted = false
local quieted, catchConn = {}, nil
local result -- the latest CatchResult
local hidden = {} -- knife part -> its own transparency
local function showKnife()
	for p, t in hidden do
		p.Transparency = t
	end
	table.clear(hidden)
end
local function setMuted(state)
	if state == muted then
		return
	end
	muted = state
	local ok, err = pcall(KnifeStage.setEnabled, not state)
	if not ok then
		warn("[knife] KnifeStage.setEnabled threw:", err)
	end
	if state then
		pcall(function()
			for _, c in getconnections(R.CatchResult.OnClientEvent) do
				c:Disable()
				table.insert(quieted, c)
			end
		end)
		catchConn = R.CatchResult.OnClientEvent:Connect(function(r)
			result = r
		end)
		if attr("ThrowSlot") then
			task.wait(1) -- it was mid-stage: it fades out and lets go of you
		end
	else
		showKnife()
		catchConn:Disconnect()
		for _, c in quieted do
			pcall(c.Enable, c)
		end
		table.clear(quieted)
	end
end

-- The server ignores every throw made without the knife in hand, so it stays equipped and is only made
-- invisible on this screen, with the arm-out pose stopped. The tool itself is empty: what you see is a
-- model in workspace.KnifeViews welded to your hand, one per player.
local function hideKnife()
	local char = player.Character
	local views = workspace:FindFirstChild("KnifeViews")
	if not char then
		return
	end
	for _, view in views and views:GetChildren() or {} do
		local grip = view.Name == "Hand" and view:FindFirstChild("KnifeViewGrip", true)
		if grip and (grip.Part0 and grip.Part0:IsDescendantOf(char) or grip.Part1 and grip.Part1:IsDescendantOf(char)) then
			for _, p in view:GetDescendants() do
				if p:IsA("BasePart") and p.Transparency < 1 then
					hidden[p] = p.Transparency
					p.Transparency = 1
				end
			end
		end
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local animator = hum and hum:FindFirstChildOfClass("Animator")
	local pose = char:FindFirstChild("toolnone", true)
	local anim = pose and pose:FindFirstChildOfClass("Animation")
	if animator and anim then
		for _, track in animator:GetPlayingAnimationTracks() do
			if track.Animation and track.Animation.AnimationId == anim.AnimationId then
				track:Stop(0)
			end
		end
	end
end

-- animals --------------------------------------------------------------------
local function incomeOf(c)
	local a = Config.Animals[c.assetId]
	return a and Scale.itemIncome(a, c) or 0
end

-- What the bag holds against the pen: the bag weakest first, the pen's weakest (0 while a pen slot is
-- empty, since anything improves that).
local function split(list, capacity, income)
	local bag, placed, floor = {}, 0, math.huge
	for id, c in list do
		if c.kind == "Pet" then
			local i = income(c)
			if c.state == "Placed" then
				placed += 1
				floor = math.min(floor, i)
			elseif c.state == "Inventory" then
				table.insert(bag, { id = id, income = i })
			end
		end
	end
	table.sort(bag, function(a, b)
		return a.income < b.income
	end)
	return bag, placed < capacity and 0 or floor
end

-- How many of the weakest to sell: never one that beats the pen, never below `keep`.
local function sellable(bag, floor, keep)
	local n = 0
	for i = 1, #bag - keep do
		if bag[i].income >= floor then
			break
		end
		n = i
	end
	return n
end
do
	local function c(state, i)
		return { kind = "Pet", state = state, i = i }
	end
	local list = { a = c("Placed", 5), b = c("Inventory", 1), d = c("Inventory", 9), e = c("Inventory", 2) }
	local function inc(x)
		return x.i
	end
	local bag, floor = split(list, 1, inc)
	assert(floor == 5 and bag[1].income == 1 and bag[3].income == 9)
	assert(sellable(bag, floor, 0) == 2 and sellable(bag, floor, 2) == 1 and sellable(bag, floor, 9) == 0)
	assert(sellable(bag, select(2, split(list, 2, inc)), 0) == 0) -- a pen slot is free: sell nothing
end

local equipAt, equippedFor = 0, nil
local function animalPass(d)
	local bag, floor = split(data.collectibles(), PenSlots.capacity(d), incomeOf)
	local top = bag[#bag]
	if on.EquipBest and top and top.income > floor then
		if os.clock() >= equipAt then
			-- the same animal still waiting after an equip means the game will not place it: slow down
			equipAt = os.clock() + (equippedFor == top.id and 60 or 6)
			equippedFor = top.id
			local before = attr("IncomeRate") or 0
			R.PetEquipmentAction:FireServer("EquipBest")
			task.wait(1.2)
			print(("[knife] equipped best: $%s/s -> $%s/s"):format(fmt(before), fmt(attr("IncomeRate") or 0)))
		end
		return -- what counts as weak is about to change
	end
	if on.SellWeak then
		local n = sellable(bag, floor, attr("BackpackFull") and math.min(BAG_KEEP, #bag - 10) or BAG_KEEP)
		local sold = 0
		for i = 1, math.min(10, n) do
			if not (running and on.SellWeak) then
				break
			end
			R.PetEquipmentAction:FireServer("Sell", bag[i].id)
			sold += 1
			task.wait(jitter(0.35))
		end
		if sold > 0 then
			note(("sold %d weak animals"):format(sold))
			print(("[knife] sold %d weak animals (under $%s/s), %d were in the bag"):format(sold, fmt(floor), #bag))
		end
	end
end

-- shop -----------------------------------------------------------------------
local refused = {} -- label -> when to try it again
local shopping = false
-- Buys the cheapest next upgrade you can pay. Returns true when it needs you off the dummy first.
local function shopPass(d)
	local rows = {}
	local dummy, base = data.treadmillLevel(), data.baseLevel()
	local function add(flag, label, price, buy, grounded)
		if on[flag] and price and price <= d.coins and os.clock() >= (refused[label] or 0) then
			table.insert(rows, { label = label, price = price, buy = buy, grounded = grounded })
		end
	end
	local mill, slot = Config.Progression.TreadmillLevels[dummy + 1], Config.Progression.BaseLevels[base + 1]
	add("BuyDummy", "training dummy " .. dummy + 1, mill and mill.CashCost, function()
		R.ProgressionAction:FireServer("UpgradeTreadmill")
		return waitFor(function()
			return data.treadmillLevel() > dummy
		end, 2)
	end, true)
	add("BuySlots", "pen level " .. base + 1, slot and slot.CashCost, function()
		R.PetEquipmentAction:FireServer("Upgrade")
		return waitFor(function()
			return data.baseLevel() > base
		end, 2)
	end)
	local knife = Bait.bestToBuy(d) -- the best affordable one: skipping tiers is allowed and cheaper
	add("BuyKnives", tostring(knife), knife and Bait.price(knife), function()
		local got = call("BaitAction", "Buy", knife)
		return type(got) == "table" and got.ok
	end)
	table.sort(rows, function(a, b)
		return a.price < b.price
	end)
	local row = rows[1]
	if not row then
		return false
	end
	if row.grounded and attr("OnTreadmill") then
		return true
	end
	if shopping then
		return false
	end
	shopping = true
	local ok, got = pcall(row.buy)
	shopping = false
	if ok and got then
		note("bought " .. row.label)
		print(("[knife] bought %s for $%s"):format(row.label, fmt(row.price)))
	else
		refused[row.label] = os.clock() + REFUSED_WAIT
		note(row.label .. " was refused")
		warn(("[knife] %s refused: %s"):format(row.label, tostring(got)))
	end
	return false
end

-- claims ---------------------------------------------------------------------
local claimAt = {} -- claim -> when to try it again
local function due(key, wait)
	if os.clock() < (claimAt[key] or 0) then
		return false
	end
	claimAt[key] = os.clock() + wait
	return true
end

local codeDone = {}
local function codePass()
	local names = { Config.Likes.FirstCode }
	for _, goal in Config.Likes.Goals do
		table.insert(names, LikeCodes.name(goal))
	end
	for _, name in names do
		if not running or not on.Codes then
			return
		end
		if not codeDone[name] then
			local got = call("RedeemCode", name)
			local kind = type(got) == "table" and got.kind or tostring(got)
			if kind == "CodeBusy" then
				task.wait(jitter(2))
				got = call("RedeemCode", name)
				kind = type(got) == "table" and got.kind or tostring(got)
			end
			codeDone[name] = kind == "CodeRedeemed" or kind == "CodeUsed" or kind == "CodeExpired"
			if kind == "CodeRedeemed" then
				note("redeemed " .. name)
			end
			print(("[knife] code %s: %s"):format(name, kind))
			task.wait(jitter(1.5))
			if kind == "CodeNotYet" then
				return -- codes open in order of likes: the rest are not open either
			end
		end
	end
end

local function claimPass(d)
	local now = workspace:GetServerTimeNow()
	if on.Gifts then
		for i, gift in Playtime.state(d, now).gifts do
			if gift.ready and not gift.claimed and due("gift" .. i, 60) then
				local got = call("PlaytimeAction", "Claim", i)
				note("playtime gift " .. i)
				print(("[knife] playtime gift %d: %s"):format(i, type(got) == "table" and tostring(got.ok or got.reason) or tostring(got)))
				task.wait(jitter(0.8))
			end
		end
		if Daily.state(d.dailyRewards, now).ready and due("daily", 60) then
			local got = call("DailyRewardAction", "Claim")
			print("[knife] daily reward:", type(got) == "table" and tostring(got.ok or got.reason) or tostring(got))
		end
	end
	if on.IndexRewards then
		local claimed, new = data.claimedIndexRewards(), 0
		for species in data.discoveredSpecies() do
			new += claimed[species] and 0 or 1
		end
		if new > 0 and due("index", 30) then
			R.IndexAction:FireServer("ClaimAll")
			print(("[knife] index: claimed %d new animals"):format(new))
		end
	end
	if on.Missions and Missions.unlocked(d) then
		local s = Missions.sanitize(d.dailyMissions)
		if s.period == Missions.period(now) then
			for i = 1, Missions.SLOTS do
				if Missions.claimable(s, i) and due("mission" .. i, 60) then
					local got = call("DailyMissionAction", "Claim", i)
					note("daily mission " .. i)
					print(("[knife] mission %d: %s"):format(i, type(got) == "table" and tostring(got.ok or got.reason) or tostring(got)))
					task.wait(jitter(0.8))
				end
			end
		end
	end
end

-- farm -----------------------------------------------------------------------
local function totalXp() -- the ThrowXp attribute alone starts over at each level
	return ThrowXp.total(attr("ThrowLevel") or 1, attr("ThrowXp") or 0)
end

local function train(seconds, keepGoing)
	step("to the dummy")
	if attr("ThrowSlot") then
		R.ThrowStage:FireServer("leave")
	end
	local t0, xp0, b0 = os.clock(), totalXp(), stats.bubbles
	local seen, misses = nil, 0
	note("training")
	while running and keepGoing() and os.clock() - t0 < seconds do
		step("training")
		local spot, root = padSpot(), rootPart()
		if not spot or not root then
			note(spot and "waiting for your character" or "your base has no training dummy yet")
			task.wait(1)
		elseif not attr("OnTreadmill") then
			hopTo(spot)
			local onIt = waitFor(function()
				return attr("OnTreadmill")
			end, 1.5)
			misses = onIt and 0 or misses + 1
			if misses == 4 then
				warn("[knife] the dummy does not take us: OnTreadmill stays off")
			end
		else
			local offer = attr("TreadmillTapOffer")
			if offer and offer ~= seen then
				seen = offer
				task.wait(jitter(BUBBLE_DELAY, 0.5))
				R.TreadmillTap:FireServer(offer)
				stats.bubbles += 1
			end
			-- dummies and pen slots are refused while standing here: step off, buy, the loop steps back on
			local d = data()
			if d and shopPass(d) and offPad() then
				step("buying off the dummy")
				shopPass(data())
			end
			task.wait(0.2)
		end
	end
	step("off the dummy")
	offPad()
	print(("[knife] trained %.0fs: +%s XP, %d bubbles, range level %s"):format(
		os.clock() - t0,
		fmt(totalXp() - xp0),
		stats.bubbles - b0,
		tostring(attr("ThrowLevel"))
	))
end

local function enterDeck()
	local lane = Stage.lane()
	if not lane then
		return false
	end
	for slot = 1, Stage.slotCount(lane.halfWidth) do
		hopTo(Stage.spot(lane, slot).Position + Vector3.new(0, 3, 0))
		R.ThrowStage:FireServer("enter")
		if waitFor(function()
			return attr("ThrowSlot")
		end, 1) then
			return true
		end
	end
	return false
end

local skip = {} -- animal id -> when it may be aimed at again (caught, or the server said miss)
local function bestTarget()
	local best, income = nil, -1
	for _, x in Field.list() do
		if x.reachable and x.root and os.clock() >= (skip[x.id] or 0) then
			local a = Config.Animals[x.speciesId]
			if a and a.IncomePerSecond > income then
				best, income = x, a.IncomePerSecond
			end
		end
	end
	return best
end

-- What CatchToast.show takes. Its own handler is muted with the reveal, so it is fed by hand.
local function toastFor(r)
	local a = Config.Animals[r.speciesId] or {}
	local color = Config.Rarities[a.Rarity] and Config.Rarities[a.Rarity].Text
	if typeof(color) == "ColorSequence" then
		color = color.Keypoints[#color.Keypoints].Value
	end
	local name = a.DisplayName or tostring(r.speciesId)
	if type(r.mutationName) == "string" and r.mutationName ~= "" then
		name = r.mutationName .. " " .. name
	end
	return {
		name = name:upper(),
		nameColor = typeof(color) == "Color3" and color or nil,
		mutation = type(r.mutation) == "string" and r.mutation or nil,
		odds = (tonumber(r.oneIn) or 0) >= 2 and "1 in " .. fmt(r.oneIn) or nil,
		tag = "$" .. fmt(r.income or 0) .. "/s",
	}
end

local readyAt, luckyAt = 0, 0
local function catch(seconds, keepGoing)
	step("to the deck")
	note("to the deck")
	local t0, c0 = os.clock(), stats.caught
	if not offPad() then
		warn("[knife] could not step off the dummy")
	end
	local silent, refusals, ignored = 0, 0, 0
	while running and keepGoing() and os.clock() - t0 < seconds do
		step("catching")
		local root = rootPart()
		if attr("BackpackFull") then
			note("the bag is full: turn on Sell the weakest, or sell some")
			break
		elseif not root then
			note("waiting for your character")
			task.wait(1)
		elseif not attr("ThrowSlot") then
			if not enterDeck() then
				note("no free spot on the deck")
				task.wait(2)
			end
		else
			hideKnife()
			if on.Lucky and (attr("LuckyCasts") or 0) > 0 and not attr("LuckyArmed") and os.clock() >= luckyAt then
				luckyAt = os.clock() + 5
				R.LuckyCast:FireServer("Use")
				print(("[knife] lucky throw armed, %d left"):format(attr("LuckyCasts") - 1))
			end
			task.wait(math.max(0, readyAt + math.random() * 0.5 - os.clock()))
			local target = bestTarget()
			if not target then
				note("no animal in reach")
				task.wait(0.5)
			else
				result = nil
				local distance = (target.root.Position - root.Position).Magnitude
				R.KnifeThrow:FireServer("throw", {
					id = target.id,
					from = root.Position + Vector3.new(0, 1.5, 0),
					to = target.root.Position,
				})
				local gap = jitter(RETRY_GAP, 0.12)
				local sent = os.clock()
				waitFor(function()
					return result
				end, gap)
				local r = result
				if r and r.caught then
					readyAt, silent = sent + FishingCast.flight(distance) + THROW_PAUSE, 0
					skip[target.id] = os.clock() + 30
					stats.caught += 1
					stats.best = math.max(stats.best, r.income or 0)
					note(("caught %s ($%s/s)"):format(tostring(r.speciesId), fmt(r.income or 0)))
					if on.Toast then
						pending.toast = toastFor(r)
					end
					print(("[knife] caught %s %s $%s/s"):format(tostring(r.rarity), tostring(r.speciesId), fmt(r.income or 0)))
				else
					if r then
						refusals += 1
					else
						silent, ignored = silent + 1, ignored + 1
						print(("[knife] no answer: %s zone %s at %s"):format(target.speciesId, tostring(target.order), tostring(target.root.Position)))
						if silent % 4 == 0 then
							skip[target.id] = os.clock() + 10 -- gone, or just out of reach: try another
						end
						if silent == 16 then
							warn("[knife] 16 throws with no answer, taking the spot again")
							silent = 0
							R.ThrowStage:FireServer("leave")
							task.wait(0.5)
						end
					end
					task.wait(math.max(0, gap - (os.clock() - sent)))
				end
			end
		end
	end
	if next(skip) then
		for id, t in skip do
			if os.clock() >= t then
				skip[id] = nil
			end
		end
	end
	print(("[knife] caught %d in %.0fs, %d refused, %d ignored"):format(stats.caught - c0, os.clock() - t0, refusals, ignored))
end

task.spawn(function()
	local turn = "train"
	while running do
		local ok, err = pcall(function()
			if not (on.Train or on.Catch) then
				step("idle")
				if muted then
					offPad()
					if attr("ThrowSlot") then
						R.ThrowStage:FireServer("leave")
					end
					setMuted(false)
					note("idle")
				end
				task.wait(0.3)
				return
			end
			setMuted(true)
			local both = on.Train and on.Catch
			if both and turn == "train" or not on.Catch then
				train(both and TRAIN_FOR or math.huge, function()
					return on.Train and (both and on.Catch or not both and not on.Catch)
				end)
				turn = "catch"
			else
				catch(both and CATCH_FOR or math.huge, function()
					return on.Catch and (both and on.Train or not both and not on.Train)
				end)
				turn = "train"
				if not both and attr("BackpackFull") then
					task.wait(2)
				end
			end
		end)
		if not ok then
			warn("[knife] farm cycle threw:", err)
			task.wait(2)
		end
	end
end)

-- upgrades, animals and claims: none of these move the character
task.spawn(function()
	while running do
		for _, row in { { "shop", shopPass }, { "animals", animalPass }, { "claims", claimPass } } do
			local d = data()
			if running and d then
				local ok, err = pcall(row[2], d)
				if not ok then
					warn(("[knife] %s pass threw:"):format(row[1]), err)
				end
			end
		end
		task.wait(jitter(SHOP_EVERY))
	end
end)

task.spawn(function()
	while running do
		if on.Codes and due("codes", CODES_EVERY) then
			local ok, err = pcall(codePass)
			if not ok then
				warn("[knife] code pass threw:", err)
			end
		end
		task.wait(1)
	end
end)

-- anti-AFK: the game's own timer only hears real input events, so press a key nothing is bound to
task.spawn(function()
	local VirtualInput = game:GetService("VirtualInputManager")
	while running do
		local ok, err = pcall(function()
			VirtualInput:SendKeyEvent(true, Enum.KeyCode.F13, false, game)
			task.wait(0.1)
			VirtualInput:SendKeyEvent(false, Enum.KeyCode.F13, false, game)
		end)
		if not ok then
			warn("[knife] anti-AFK key failed:", err)
		end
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
		if mark ~= "idle" and os.clock() - markAt > 25 then
			warn(("[knife] stuck %ds at: %s"):format(math.floor(os.clock() - markAt), mark))
			task.wait(15)
		end
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Knife for Animals", statusBar = true })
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
local function number(box, idx, text, tip, default, low, high, set)
	box:AddInput(idx, {
		Text = text,
		Tooltip = tip,
		Default = tostring(default),
		Numeric = true,
		Finished = true,
		Callback = function(value)
			set(math.clamp(tonumber(value) or default, low, high))
		end,
	})
end

local Tab = Window:AddTab("Main", "target")
local Farm = Tab:AddLeftGroupbox("Farm", "target")
toggle(Farm, "Catch", "Auto catch", "Throws at the best animal in reach, about one every 3s. No knife, no scope, no flight, no reveal.")
toggle(Farm, "Train", "Auto train", "Stands on your training dummy and takes every x2 bubble.")
Farm:AddLabel("With both on it trains, then catches, then repeats:", true)
number(Farm, "TrainFor", "Train for (seconds)", "Length of one training block.", TRAIN_FOR, 5, 3600, function(n)
	TRAIN_FOR = n
end)
number(Farm, "CatchFor", "Catch for (seconds)", "Length of one catching block.", CATCH_FOR, 5, 3600, function(n)
	CATCH_FOR = n
end)
toggle(Farm, "Lucky", "Use Lucky Throws", "Arms the Lucky Throws you already own, one per catch. Never buys any.")
on.Toast = true -- Default = true does not fire the callback
Farm:AddToggle("Toast", {
	Text = "显示已捕获项",
	Tooltip = "游戏自带的捕获提示：动物、概率、收益。",
	Default = true,
	Callback = function(state)
		on.Toast = state
	end,
})

local Buy = Tab:AddRightGroupbox("Buy", "shopping-cart")
Buy:AddLabel("Cheapest affordable first. Cash only.", true)
toggle(Buy, "BuyDummy", "Training dummy", "The next dummy as soon as you can pay. Steps off the dummy for a second to buy.")
toggle(Buy, "BuyKnives", "Knives", "The best knife you can pay; skips the tiers below it.")
toggle(Buy, "BuySlots", "Pen slots", "One more animal earning per level.")

local Pets = Tab:AddRightGroupbox("Animals", "paw-print")
toggle(Pets, "EquipBest", "Equip best", "Puts your best earners in the pen whenever the bag holds a better one.")
toggle(Pets, "SellWeak", "Sell the weakest", "Sells bag animals that earn less than the weakest in your full pen, weakest first. Cannot be undone.")
number(Pets, "BagKeep", "Keep in the bag", "Sells only above this many animals.", BAG_KEEP, 0, 240, function(n)
	BAG_KEEP = math.floor(n)
end)

local Claims = Tab:AddLeftGroupbox("Claims", "gift")
toggle(Claims, "Gifts", "Playtime and daily gifts", "Claims each gift when it is ready.")
toggle(Claims, "IndexRewards", "Index rewards", "Claims the reward of every newly found animal.")
toggle(Claims, "Missions", "Daily missions", "Claims finished missions. The game unlocks them at 52.9M total XP.")
toggle(Claims, "Codes", "Redeem codes", "Tries the like codes, and again every 15 minutes for new ones.")

local conns = {}
local nowNote, nextStrip = "idle", 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	if pending.now then
		nowNote, pending.now = pending.now, nil
	end
	if pending.toast then
		local toast = pending.toast
		pending.toast = nil
		local ok, err = pcall(CatchToast.show, toast)
		if not ok then
			warn("[knife] the game's toast threw:", err)
		end
	end
	local t = os.clock()
	if t < nextStrip then
		return
	end
	nextStrip = t + 0.5
	pcall(Window.SetStatus, Window, {
		{ "Level", tostring(attr("ThrowLevel")) },
		{ "Income", "$" .. fmt(attr("IncomeRate") or 0) .. "/s" },
		{ "Caught", ("%d (best $%s/s)"):format(stats.caught, fmt(stats.best)) },
		{ "Bubbles", tostring(stats.bubbles) },
		{ "Now", nowNote },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("KnifeForAnimals", {})

-- close ----------------------------------------------------------------------
local function stopAll()
	if not running then
		return
	end
	running = false
	table.clear(on)
	for _, c in conns do
		c:Disconnect()
	end
	table.clear(conns)
	if attr("OnTreadmill") then
		R.ExitTreadmill:FireServer()
	end
	if attr("ThrowSlot") then
		R.ThrowStage:FireServer("leave")
	end
	setMuted(false)
end

Library:OnUnload(function()
	stopAll()
	getgenv().knifeAnimalsStop = nil
end)

getgenv().knifeAnimalsStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().knifeAnimalsStop = nil
end
