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

--[[ Lift Rock for Treasure -- lift the stones in order, take the best treasure, bank it (102555956950143)

     FARM  : one run = hop to spawn (banks + resets the run), hop into each stone's LiftZone
             in order and stand there until it lifts, then hop next to the best treasures of
             the stages you cleared, take them, hop back to spawn. No walking, no prompt hold.
             The server sends every slot's item the moment a stone starts, so rarity is known
             before anything is touched; each run re-rolls it, and "Min rarity" skips a run's
             pickups (straight back to spawn) when nothing in it is good enough.
     STAGE : Auto = the deepest stage whose stones lift within "Max lift seconds" at your
             Strength (lift time is Weight / Strength, so it deepens as you grow). Stones lift
             on their own while you stand in the zone; the game's own controller sends the
             training taps that grow Strength.
     TRAIN : Auto Tap fires TrainingTap at the server's ~30/s cap (it pays 300 a tap at 4 rebirths,
             from anywhere, never moves you) so it runs under the farm. Train at station stands you
             in the best non-gamepass station your rebirths allow (Train_4 x10 at 4 rebirths, ~3000
             per 0.55s); it stacks with the taps but needs the character, so it and the farm take
             turns. The x15/x25/x100 stations are gamepasses and are not used; PerformRebirth is
             not wired (a rebirth resets progress, that call is yours).
     BASE  : Auto place best Luck fires PlaceBestLuck when your inventory beats your weakest
             pedestal (probed: reseats all 12 in 0.9s from anywhere, Luck 902 -> 960). Auto
             upgrade base fires UpgradePlot when the next slot is affordable and unlocked (each
             plot level past 10 needs more rebirths; untested). Auto rebirth fires PerformRebirth
             when Level reaches the next Rebirth.Levels entry: irreversible, opt-in, and it
             prints before/after in F9 because what it resets is not in the dump.
     SELL  : SellItems on everything banked below a rarity you choose. Non-Normal variants and
             favourites are never sold. Off by default.
     PACK  : PurchaseUpgrade("Backpack") with cash, at most every 20s. Off by default. The
             Robux route (PrepareUpgradePurchase) and the SkipStage products are not wired.

     Probed: the server enforces stage order (no lift session until the stage before is
     cleared), enforces pickup range ("Move closer to the treasure.") and refuses a pickup
     until the stone is lifted ("Treasure is unavailable."), so stage 15 by skipping is not
     possible. Stage weights 1..15 run 100 .. 7.5e14, and lift time is Weight / Strength, so
     Strength (training) is what moves the Auto stage deeper.

     The Zegion logo (floating button, or top-left of the window) or RightControl opens and closes it.
     Stop: getgenv().liftRockStop() (or the Unload button) ]]

-- config ---------------------------------------------------------------------
local MAX_LIFT = 12 -- seconds a run may spend standing in stones. Raise it to reach deeper stages per run
local ZONE_WAIT = 3 -- how long to wait for Started after hopping into a zone before hopping again
local ENTER_TRIES = 3 -- hops into one zone before the run gives up on that stage
local PICK_TRIES = 6 -- re-hops at one treasure while the server still says "Move closer"
local PICK_GAP = 0.12 -- wait between those. Raise it if range refusals keep repeating
local STALL_TIME = 2.5 -- seconds in a slow stone's zone with no Progress at all before we step out and back in
local STOP_GRACE = 2 -- seconds to let the server restart a Stopped session itself before we step out. Raise it if re-entries still fire early
local REENTER_TRIES = 3 -- step-out/step-in attempts per stone
local REENTER_OUT = 25 -- studs to step back along z; the zone is 15 wide, so this is clear of it
local REENTER_DX = 12 -- studs along x between re-entry spots (the zone is 90 long in x)
local REENTER_SETTLE = 0.5 -- wait outside so the client's zone check registers the exit. Raise it if stalls repeat
local TAP_GAP = 1 / 30 -- seconds between taps. The server pays ~30/s sustained (+30 burst); probed: 422 sent in 3s paid 119, 86 sent paid 86. Faster is wasted
local STATION_SETTLE = 2 -- how long to wait for TrainingStation to take after hopping into a station before benching it
local BANK_WAIT = 2.5 -- how long to wait for the run to reset after hopping to spawn
local FLOOR_WAIT = 3 -- how long a hop waits for the floor to stream in before giving up (falling = death = lost backpack)
local CALL_TIMEOUT = 6 -- InvokeServer has none of its own; a parked pickup would park the farm
local UPGRADE_GAP = 20 -- seconds between backpack upgrade attempts
local RUN_GAP = 0.15 -- pause between runs
local FALL_DROP = 8 -- studs below the stage floor that count as "fell through the map"
-- ponytail: stage geometry measured from the manifest (Stage1 pivot z=-678.7, Stage15 z=684.9);
-- only used until the stage Model itself has streamed in, then its own pivot wins
local STAGE_X, STAGE_Y, STAGE1_Z, STAGE_DZ = 81.8385, 118.986, -678.7, 97.4
local ZONE_DZ = -48.8 -- LiftZone centre relative to the stage pivot (z)
-- ponytail: copy of Treasures' rarity order; a new rarity needs a line here
local RARITIES = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic", "Secret", "Celestial", "Divine" }

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().liftRockStop then
	getgenv().liftRockStop() -- re-running must not stack a second panel/loop
end

local TR = RS:WaitForChild("Shared"):WaitForChild("Packages"):WaitForChild("TypedRemote")
local Feedback = TR:WaitForChild("RockLiftingFeedback", 10)
local Pickup = TR:WaitForChild("PickupStageTreasure", 10)
local Banked = TR:WaitForChild("StageTreasuresBanked", 10)
local SellItems = TR:WaitForChild("SellItems", 10)
local PurchaseUpgrade = TR:WaitForChild("PurchaseUpgrade", 10)
local TrainingTap = TR:WaitForChild("TrainingTap", 10)
local TrainingFeedback = TR:WaitForChild("TrainingFeedback", 10)
if not (Feedback and Pickup and Banked and SellItems and PurchaseUpgrade) then
	warn("[liftrock] remotes missing -- wrong game, or it was updated. Nothing started.")
	return
end
local Cfg = require(RS.Shared:WaitForChild("Config"))
local ITEMS, STONES = Cfg.Treasures.Items, Cfg.Stones
local stages = workspace:WaitForChild("Map"):WaitForChild("Stages")

local RANKOF = {}
for i, r in ipairs(RARITIES) do
	RANKOF[r] = i
end
assert(RANKOF.Divine > RANKOF.Mythic and RANKOF.Common == 1)

-- world ----------------------------------------------------------------------
local maxLift, stagePick, minRank, keepRank = MAX_LIFT, "Auto", 1, RANKOF.Legendary
local sellOn, packOn = false, false
local counts = { runs = 0, picked = 0, banked = 0, sold = 0, skipped = 0 }
local powerEst = 0 -- Rate * Weight of the last Started: the Strength the server really lifts with
local run = { started = {}, done = {}, stopped = {}, progress = {} } -- this run's Started payloads, cleared stages and last Stopped/Progress times, by StageId
local runStart, resetAt, bankedAt = 0, 0, 0
local backpackCap -- learned: successes before the server first refused a live treasure
local lastUpgrade = 0
local status = function() end -- replaced by the panel below

local seen = {}
local function note(msg)
	if not seen[msg] then
		seen[msg] = true
		print("[liftrock] " .. msg)
	end
end

local function strength()
	local ls = player:FindFirstChild("leaderstats")
	local v = ls and ls:FindFirstChild("Strength")
	return v and tonumber(v.Value) or 0
end

local function rankItems(items)
	local rows = {}
	for slot, it in pairs(items or {}) do
		local cfg = ITEMS[it.Key] or {}
		-- Exclusive (Robux-only) items carry no Value/Rarity in the config: they sort last, rank 0
		rows[#rows + 1] = { slot = slot, key = it.Key, rar = cfg.Rarity or "?", rank = RANKOF[cfg.Rarity] or 0, val = cfg.Value or 0, uuid = it.UUID }
	end
	table.sort(rows, function(a, b)
		return a.val > b.val
	end)
	return rows
end
do
	local t = rankItems({ a = { Key = "Rock", UUID = "x" }, b = { Key = "Crown", UUID = "y" } })
	assert(#t == 2 and t[1].key == "Crown" and t[1].rank > t[2].rank)
end

-- One stage's lift session is over once the server says Completed; Reset is the run ending
-- (hop to spawn, or a respawn); Banked is the temporary backpack landing in the inventory.
local conns = {}
table.insert(conns, Feedback.OnClientEvent:Connect(function(kind, p)
	if kind == "Started" and type(p) == "table" and p.StageId then
		run.started[p.StageId] = { p = p, t = os.clock() }
	elseif kind == "Completed" and type(p) == "table" and p.StageId then
		run.done[p.StageId] = true
	elseif kind == "Stopped" and type(p) == "table" and p.StageId then
		run.stopped[p.StageId] = os.clock()
	elseif kind == "Progress" and type(p) == "table" and p.StageId then
		run.progress[p.StageId] = os.clock()
	elseif kind == "Reset" then
		resetAt = os.clock()
	end
end))
table.insert(conns, Banked.OnClientEvent:Connect(function()
	bankedAt = os.clock()
end))

-- What the server actually paid for training: taps carry a screenPosition, station ticks don't.
local train = { sent = 0, paid = 0, station = 0, gained = 0 }
if TrainingFeedback then
	table.insert(conns, TrainingFeedback.OnClientEvent:Connect(function(kind, p)
		if kind == "Gain" and type(p) == "table" then
			train.gained += tonumber(p.gain) or 0
			if p.screenPosition ~= nil then
				train.paid += 1
			else
				train.station += 1
			end
		end
	end))
end

-- Below every stage floor (they all sit at STAGE_Y): we went through the map. Not a state any
-- lift can recover from, so it ends the run and the bank hop puts us back on spawn.
local function fell()
	local r = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if r and r.Position.Y < STAGE_Y - FALL_DROP then
		note(("fell below the map at (%.0f, %.0f, %.0f) -- ending the run, back to spawn"):format(r.Position.X, r.Position.Y, r.Position.Z))
		return true
	end
	return false
end

local function aborted()
	return resetAt > runStart or fell() -- the server ended the run under us (death, respawn), or we fell out of the world
end

-- movement: a hop only counts if there is floor under it -------------------
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true -- a streamed decal or sign is not a floor; only something we can stand on counts
local function hasFloor(pos)
	rayParams.FilterDescendantsInstances = { player.Character }
	return workspace:Raycast(pos + Vector3.new(0, 3, 0), Vector3.new(0, -25, 0), rayParams) ~= nil
end
local function stream(pos)
	local done = false
	task.spawn(function()
		pcall(function()
			player:RequestStreamAroundAsync(pos, 3)
		end)
		done = true
	end)
	local dl = os.clock() + 4 -- the request yields and its own timeout doesn't bound it
	while not done and os.clock() < dl do
		task.wait(0.1)
	end
end
local function tp(pos)
	local c = player.Character
	if not (c and c:FindFirstChild("HumanoidRootPart")) then
		return false
	end
	if not hasFloor(pos) then
		stream(pos)
		local dl = os.clock() + FLOOR_WAIT
		while not hasFloor(pos) and os.clock() < dl do
			task.wait(0.1)
		end
		if not hasFloor(pos) then
			return false
		end
		c = player.Character
		if not c then
			return false
		end
	end
	c:PivotTo(CFrame.new(pos))
	local r = c:FindFirstChild("HumanoidRootPart")
	if r then
		r.AssemblyLinearVelocity = Vector3.zero -- don't carry a fall or a walk into the new spot
	end
	return true
end
local function waitChar(alive)
	local dl = os.clock() + 10
	while alive() and os.clock() < dl and not (player.Character and player.Character:FindFirstChild("HumanoidRootPart")) do
		task.wait(0.2)
	end
end

local function stagePivot(s)
	local st = stages:FindFirstChild("Stage" .. s)
	local pv = st and st:GetPivot().Position
	if not pv or pv.Magnitude < 1 then -- a far Model replicates without parts; its pivot is the origin
		pv = Vector3.new(STAGE_X, STAGE_Y, STAGE1_Z + STAGE_DZ * (s - 1))
	end
	return pv
end
local spots = {}
local function zoneSpot(s)
	if not spots[s] then
		local pv = stagePivot(s)
		spots[s] = Vector3.new(pv.X, pv.Y + 4, pv.Z + ZONE_DZ) -- +4: stand on the floor inside the zone
	end
	return spots[s]
end
local homePos
local function spawnPos()
	local sp = workspace:FindFirstChild("SpawnLocation")
	if sp then
		homePos = sp.Position + Vector3.new(0, 3, 0)
	end
	return homePos
end

local function callTimed(remote, ...)
	local args, n = { ... }, select("#", ...)
	local done, out = false, nil
	task.spawn(function()
		out = table.pack(pcall(remote.InvokeServer, remote, table.unpack(args, 1, n)))
		done = true
	end)
	local dl = os.clock() + CALL_TIMEOUT
	while not done and os.clock() < dl do
		task.wait()
	end
	if not done then
		return false
	end
	return table.unpack(out, 1, out.n)
end

-- farm -----------------------------------------------------------------------
-- The deepest stage whose stones (all of them, cumulatively) lift inside maxLift seconds.
local function targetStage()
	if stagePick ~= "Auto" then
		return tonumber(stagePick) or 1
	end
	local p = math.max(powerEst, strength(), 1)
	local total, k = 0, 0
	while STONES["Stone" .. (k + 1)] do
		total += STONES["Stone" .. (k + 1)].Weight / p
		if total > maxLift and k >= 1 then
			break
		end
		k += 1
	end
	return math.max(k, 1)
end

local function enterStage(s, alive, dx)
	local pos = zoneSpot(s) + Vector3.new(dx or 0, 0, 0)
	for _ = 1, ENTER_TRIES do
		if not alive() or aborted() then
			return nil
		end
		local t0 = os.clock()
		if tp(pos) then
			while alive() and os.clock() < t0 + ZONE_WAIT and not aborted() do
				local rec = run.started[s]
				if rec then
					return rec.p
				end
				task.wait()
			end
		else
			task.wait(0.5)
		end
	end
	return nil
end

-- Nothing moves an anchored root, and that is the point: once a big stone starts to turn, its
-- anchored geometry shoves an unanchored character out of the 15-stud zone (stall logs put us
-- 7-11 studs off in z, toward -z, away from the stone) and the server ends the session. Held
-- only for the length of one lift, released on every exit by liftStage below.
local function pin(on)
	local r = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if r then
		r.Anchored = on
	end
end

local function liftBody(s, st, alive)
	if run.done[s] then
		return true -- instant stones report Completed in the same breath as Started
	end
	local rate = st.Rate or 0
	local eta = rate > 0 and (1 - (st.Progress or 0)) / rate or math.huge
	if eta > maxLift * 1.5 then
		return false, ("stage %d needs %.0fs, over the %ds cap"):format(s, eta, maxLift)
	end
	local pos = zoneSpot(s)
	local spot = pos -- where we are standing now; each re-entry tries a different x along the zone's 90-stud length
	local entered, reentries, resumedFrom = os.clock(), 0, nil
	local dl = entered + eta * 1.5 + 3
	pin(true)
	while alive() and not run.done[s] and os.clock() < dl do
		if aborted() then
			return false, "run reset"
		end
		-- The game's own controller sends Stop when the server's Started lands before ITS zone
		-- check has seen us arrive (RockLiftingController beginLift). The server then only
		-- starts a new session on a fresh entry, so a stalled stone means: step out, step in.
		-- A Stopped is not yet a stall: the server restarts the session by itself while we are still
		-- inside (seen in the logs: three instant re-entries lost ~3s, standing still finished the
		-- stone in its normal lift time). So only Stopped + STOP_GRACE with no Progress after it counts.
		local stoppedAt = run.stopped[s]
		local progressed = run.progress[s]
		if stoppedAt and stoppedAt >= entered and progressed and progressed > stoppedAt and resumedFrom ~= stoppedAt then
			resumedFrom = stoppedAt
			print(("[liftrock] stage %d session restarted by itself %.2fs after Stopped"):format(s, progressed - stoppedAt))
		end
		local stopped = stoppedAt and stoppedAt >= entered and os.clock() - stoppedAt > STOP_GRACE and not (progressed and progressed > stoppedAt)
		local silent = os.clock() - entered > STALL_TIME and not (progressed and progressed >= entered)
		if (stopped or silent) and reentries < REENTER_TRIES then
			reentries += 1
			local r0 = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			note(("stage %d lift stalled (%s) at %s, spot %s; re-entering the zone"):format(
				s, stopped and "stopped" or "no progress", r0 and tostring(r0.Position) or "no root", tostring(spot)))
			run.started[s], run.stopped[s] = nil, nil
			tp(spot + Vector3.new(0, 0, -REENTER_OUT)) -- out of the 15-stud-wide zone
			task.wait(REENTER_SETTLE) -- the client's zone check has to see us leave before it will notice the next entry
			-- a different x each time: if a spot is somehow inside the stone's geometry, the next one isn't
			local dx = ({ REENTER_DX, -REENTER_DX, 2 * REENTER_DX })[reentries] or 0
			spot = pos + Vector3.new(dx, 0, 0)
			if not enterStage(s, alive, dx) then
				break
			end
			pin(true)
			entered = os.clock()
			dl = entered + eta * 1.5 + 3
		else
			local r = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if r and (r.Position - spot).Magnitude > 5 then -- shoved out of the zone: put us back
				tp(spot)
			end
			task.wait(0.1)
		end
	end
	return run.done[s] == true, ("stage %d did not complete in time"):format(s)
end

local function liftStage(s, st, alive)
	local ok, done, why = pcall(liftBody, s, st, alive)
	pin(false) -- every exit, including a thrown error: an anchored character is a stuck one
	if not ok then
		error(done, 0)
	end
	return done, why
end

-- true = taken, false = refused (msg), nil = treasure part not streamed in
local function slotPart(s, slot)
	local st = stages:FindFirstChild("Stage" .. s)
	if not st then
		stream(stagePivot(s))
		st = stages:WaitForChild("Stage" .. s, 2)
	end
	local folder = st and (st:FindFirstChild("ItemSpawns") or st:WaitForChild("ItemSpawns", 2))
	return folder and (folder:FindFirstChild(slot) or folder:WaitForChild(slot, 2))
end

local function pickRow(s, row, alive)
	local sp = slotPart(s, row.slot)
	if not sp then
		return nil
	end
	local msg
	for _ = 1, PICK_TRIES do
		if not alive() then
			return nil
		end
		tp(sp.Position + Vector3.new(0, 3, 0))
		local ok, res, why = callTimed(Pickup, s, row.slot, row.uuid)
		if ok and res then
			return true
		end
		msg = why
		if type(why) == "string" and why:lower():find("closer") then
			task.wait(PICK_GAP) -- our new position hasn't replicated yet: the retry IS the settle
		else
			return false, tostring(why or "no reply")
		end
	end
	return false, tostring(msg)
end

local function collect(doneStages, itemsBy, alive)
	local rows = {}
	for _, s in ipairs(doneStages) do
		for _, r in ipairs(itemsBy[s]) do
			if r.rank >= minRank then
				rows[#rows + 1] = { s = s, r = r }
			end
		end
	end
	table.sort(rows, function(a, b)
		return a.r.val > b.r.val
	end)
	local picked, strikes = {}, 0
	for _, e in ipairs(rows) do
		if not alive() or aborted() or strikes >= 2 then
			break
		end
		if backpackCap and #picked >= backpackCap then
			break
		end
		local ok, why = pickRow(e.s, e.r, alive)
		if ok then
			picked[#picked + 1] = e.r
			strikes = 0
		elseif ok == false then
			strikes += 1
			note("pickup refused: " .. why)
			if strikes == 1 and #picked > 0 and not why:lower():find("closer") then
				backpackCap = #picked -- the first live refusal after N takes is the cap
			end
		end
	end
	return picked, #rows
end

local function bank(alive)
	local sp = spawnPos()
	if not sp then
		return false
	end
	local t0 = os.clock()
	if not tp(sp) then
		return false
	end
	while alive() and os.clock() < t0 + BANK_WAIT and resetAt < t0 do
		task.wait(0.05)
	end
	task.wait(0.15) -- Banked trails Reset by a frame or two
	return resetAt >= t0
end

local DA
do
	local ok, mod = pcall(function()
		return require(game:GetService("StarterPlayer").StarterPlayerScripts.ClientModules.DataAggregation)
	end)
	DA = ok and mod or nil
end
local function sellBelow()
	local rep = DA and DA.GetReplica()
	local inv = rep and rep.Data and rep.Data.Inventory
	if not inv then
		note("no inventory replica -- auto sell can't see your items")
		return
	end
	local list = {}
	for _, it in pairs(inv) do
		local cfg = it.ItemType == "Treasure" and ITEMS[it.Key]
		local r = cfg and RANKOF[cfg.Rarity]
		if r and r < keepRank and it.Variant == "Normal" and not it.IsFavorite then
			list[#list + 1] = it
		end
	end
	if #list > 0 then
		pcall(SellItems.FireServer, SellItems, list)
		counts.sold += #list
	end
end

local function runOnce(alive)
	waitChar(alive)
	runStart = os.clock()
	run = { started = {}, done = {}, stopped = {}, progress = {} }
	local K = targetStage()
	local doneStages, itemsBy = {}, {}
	local t0 = os.clock()
	for s = 1, K do
		if not alive() or aborted() then
			break
		end
		status(("stage %d/%d: lifting"):format(s, K))
		local st = enterStage(s, alive)
		if not st then
			note(("stage %d never started (server order/streaming)"):format(s))
			break
		end
		local w = STONES["Stone" .. s] and STONES["Stone" .. s].Weight
		if w and st.Rate and st.Rate > 0 then
			powerEst = st.Rate * w
		end
		itemsBy[s] = rankItems(st.Items)
		local ok, why = liftStage(s, st, alive)
		if not ok then
			if alive() and why then
				note(why)
			end
			break
		end
		doneStages[#doneStages + 1] = s
	end

	local picked, offered = {}, 0
	if #doneStages > 0 and alive() and not aborted() then
		status("taking treasure")
		picked, offered = collect(doneStages, itemsBy, alive)
		if offered == 0 then
			counts.skipped += 1
		end
	end
	if not alive() then
		return
	end
	status("banking")
	bank(alive)
	if bankedAt >= runStart and #picked > 0 then
		counts.banked += #picked
	end
	counts.runs += 1
	counts.picked += #picked
	local names = {}
	for _, r in ipairs(picked) do
		names[#names + 1] = r.key .. "/" .. r.rar
	end
	print(("[liftrock] run %d: stages 1-%d, took %s, %.1fs"):format(counts.runs, #doneStages, #names > 0 and table.concat(names, ", ") or "nothing", os.clock() - t0))

	if sellOn and bankedAt >= runStart then
		task.wait(0.3) -- let the Inventory replica land
		sellBelow()
	end
	if packOn and os.clock() - lastUpgrade >= UPGRADE_GAP then
		lastUpgrade = os.clock()
		local ok, res = callTimed(PurchaseUpgrade, "Backpack")
		if ok and res then
			backpackCap = nil -- capacity changed: relearn it
			note("backpack upgraded")
		end
	end
	status("idle between runs")
end

local gen, on = 0, false
local farmToggle, stationToggle, stationOn -- the farm and the station both need the character: one at a time
local function setFarm(state)
	on = state
	gen += 1
	if not state then
		return
	end
	if stationOn and stationToggle then
		pcall(stationToggle.SetValue, stationToggle, false) -- re-enters setStation(false), which ends its loop
	end
	local mine = gen
	task.spawn(function()
		local function alive()
			return on and gen == mine
		end
		waitChar(alive)
		local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		homePos = homePos or (hrp and hrp.Position)
		bank(alive) -- fresh run: a half-lifted or already-cleared one would never send Started
		while alive() do
			-- pcall so one bad run (a streamed-out model, a respawn mid-hop) costs a run, not the farm
			local ok, err = pcall(runOnce, alive)
			if not ok then
				warn("[liftrock] run failed: " .. tostring(err))
				task.wait(1)
			end
			task.wait(RUN_GAP)
		end
		if not on then
			status("stopped") -- a restart owns the status line itself
		end
	end)
end

-- train ----------------------------------------------------------------------
-- Two independent sources of Strength, and they stack (probed): TrainingTap pays a flat gain
-- per tap from anywhere at ~30/s, and a station pays a tick every ~0.55s while you stand in
-- its TrainZone. Taps never move you, so they run under the farm; a station needs the
-- character, so it and the farm take turns.
local tapOn, tapGen, tapGap = false, 0, TAP_GAP
local function setTap(state)
	tapOn = state
	tapGen += 1
	if not state or not TrainingTap then
		return
	end
	local mine = tapGen
	task.spawn(function()
		while tapOn and tapGen == mine do
			train.sent += 1
			pcall(TrainingTap.FireServer, TrainingTap, Vector2.new(0.5, 0.5))
			task.wait(tapGap)
		end
	end)
end

-- Stations near spawn, best multiplier first. Gamepass stations (7-9) are deliberately not
-- used: the server refuses them without the pass and the game answers with a purchase prompt.
local stations = {}
do
	local area = workspace:WaitForChild("Map"):WaitForChild("TrainingArea", 5)
	for _, m in ipairs(area and area:GetChildren() or {}) do
		local cfg = m:GetAttribute("Id") and Cfg.Training[m:GetAttribute("Id")]
		local zone = cfg and not cfg.Gamepass and m:FindFirstChild("TrainZone", true)
		if zone then
			stations[#stations + 1] = { id = m:GetAttribute("Id"), mult = cfg.Multiplier, rebirths = cfg.RequiredRebirths or 0, pos = zone.Position + Vector3.new(0, 3, 0) }
		end
	end
	table.sort(stations, function(a, b)
		return a.mult > b.mult
	end)
end

local function rebirths()
	local rep = DA and DA.GetReplica()
	return rep and rep.Data and tonumber(rep.Data.Rebirths)
end

local stBenched = {}
local function bestStation()
	local rb = rebirths() -- unreadable: try them all, best first, and let the server's answer bench the refused
	for _, s in ipairs(stations) do
		if not stBenched[s.id] and (not rb or s.rebirths <= rb) then
			return s
		end
	end
	return nil
end

local stGen = 0
local function setStation(state)
	stationOn = state
	stGen += 1
	if not state then
		return
	end
	if on and farmToggle then
		pcall(farmToggle.SetValue, farmToggle, false) -- re-enters setFarm(false)
	end
	table.clear(stBenched)
	local mine = stGen
	task.spawn(function()
		local function alive()
			return stationOn and stGen == mine
		end
		waitChar(alive)
		status("training: looking for a station")
		while alive() do
			local s = bestStation()
			if not s then
				status("training: no station available to you")
				task.wait(2)
			elseif player:GetAttribute("TrainingStation") == s.id then
				status(("training: station %d (x%s)"):format(s.id, tostring(s.mult)))
				task.wait(0.5)
			else
				tp(s.pos)
				local dl = os.clock() + STATION_SETTLE
				while alive() and player:GetAttribute("TrainingStation") ~= s.id and os.clock() < dl do
					task.wait(0.1)
				end
				if alive() and player:GetAttribute("TrainingStation") ~= s.id then
					stBenched[s.id] = true -- the server said no (rebirths): step down to the next
					note(("station %d refused, trying the next"):format(s.id))
				end
			end
		end
	end)
end

-- base -----------------------------------------------------------------------
-- Three things that need no character: the pedestals, the plot's slot upgrade and the rebirth.
local function replicaData()
	local rep = DA and DA.GetReplica()
	return rep and rep.Data
end
local function loopOn(flag, gap, body)
	-- generation-counted toggle thread: off-then-on inside one gap must not leave two loops
	local mine = flag.gen + 1
	flag.gen = mine
	if not flag.on then
		return
	end
	task.spawn(function()
		while flag.on and flag.gen == mine do
			local ok, err = pcall(body)
			if not ok then
				warn("[liftrock] " .. tostring(err))
			end
			task.wait(gap)
		end
	end)
end

-- PlaceBestLuck: one call re-seats every pedestal with your best Luck items, from anywhere
-- (probed: 10 of 12 slots swapped in 0.9s, Luck 902 -> 960). The client-side gate below only
-- asks when your inventory holds something luckier than your weakest pedestal, plus a slow
-- refresh in case a variant's luck isn't visible from the base config.
local place = { on = false, gen = 0 }
local lastPlace = 0
local function pedestalFloorLuck()
	local d = replicaData()
	local plot = d and d.Plot
	if type(plot) ~= "table" then
		return nil
	end
	local lowest = math.huge
	for _, floor in pairs(plot) do
		if type(floor) == "table" then
			for name, slot in pairs(floor) do
				if type(name) == "string" and name:match("^Slot%d+$") and type(slot) == "table" then
					local it = slot.Item
					lowest = math.min(lowest, it and ((ITEMS[it.Key] or {}).LuckBonus or 0) or -1)
				end
			end
		end
	end
	return lowest ~= math.huge and lowest or nil
end
local function placeBest()
	local d = replicaData()
	local best = 0
	for _, it in pairs(d and d.Inventory or {}) do
		if it.ItemType == "Treasure" then
			best = math.max(best, (ITEMS[it.Key] or {}).LuckBonus or 0)
		end
	end
	local lowest = pedestalFloorLuck()
	if (not lowest or best > lowest + 1e-9 or os.clock() - lastPlace > 60) and os.clock() - lastPlace > 3 then
		lastPlace = os.clock()
		pcall(TR.PlaceBestLuck.FireServer, TR.PlaceBestLuck)
	end
end
local function setPlace(state)
	place.on = state
	loopOn(place, 5, placeBest)
end

-- UpgradePlot: the plot's next slot. Price, level and the rebirth lock are attributes on
-- BaseUpgrade.GUIPart, the same ones the game's own button reads. Fired from wherever we
-- stand; if the level doesn't move the console says so (the server may want us at the pad).
local base = { on = false, gen = 0 }
local function myGui()
	local map = workspace:FindFirstChild("Map")
	local plot = map and map:FindFirstChild("Plot_" .. player.UserId, true) -- by shape: the Plot1/Plot2 container isn't ours to name
	local bu = plot and plot:FindFirstChild("BaseUpgrade")
	return bu and bu:FindFirstChild("GUIPart")
end
local function upgradeBase()
	local gui, d = myGui(), replicaData()
	if not (gui and d) then
		return
	end
	local price, need, cur, max = tonumber(gui:GetAttribute("Price")), tonumber(gui:GetAttribute("RequiredRebirths")) or 0, tonumber(gui:GetAttribute("CurrentLevel")), tonumber(gui:GetAttribute("MaxLevel")) or Cfg.Plot.MaxLevel
	if not (price and cur) or price <= 0 or cur >= max or price > (tonumber(d.Cash) or 0) or need > (tonumber(d.Rebirths) or 0) then
		return
	end
	pcall(TR.UpgradePlot.FireServer, TR.UpgradePlot)
	task.wait(2)
	if tonumber(gui:GetAttribute("CurrentLevel")) == cur then
		note("UpgradePlot from where you stand did nothing (level still " .. cur .. ") -- the server may want you at the pad")
	else
		print(("[liftrock] plot upgraded: slots %d -> %d"):format(cur, tonumber(gui:GetAttribute("CurrentLevel")) or -1))
	end
end
local function setBase(state)
	base.on = state
	loopOn(base, 5, upgradeBase)
end

-- PerformRebirth: allowed when Data.Level reaches Rebirth.Levels[Rebirths+1].LevelRequired
-- (the game's own RebirthFrame test). What it resets isn't in the dump, so this is opt-in and
-- prints every number before and after the first time.
local reb = { on = false, gen = 0 }
local function rebirthNow()
	local d = replicaData()
	local rb, lvl = d and tonumber(d.Rebirths), d and tonumber(d.Level)
	local req = rb and Cfg.Rebirth.Levels[rb + 1]
	if not (req and lvl and lvl >= req.LevelRequired) then
		return
	end
	local before = { power = d.Power, level = lvl, cash = d.Cash, rebirths = rb }
	print(("[liftrock] rebirth #%d: Level %d, Power %s, Cash %s -- firing PerformRebirth"):format(rb + 1, lvl, tostring(d.Power), tostring(d.Cash)))
	pcall(TR.PerformRebirth.FireServer, TR.PerformRebirth)
	local dl = os.clock() + 4
	while os.clock() < dl and (tonumber(replicaData().Rebirths) or 0) <= rb do
		task.wait(0.2)
	end
	local a = replicaData()
	if (tonumber(a.Rebirths) or 0) > rb then
		print(("[liftrock] rebirthed: Rebirths %d -> %d | Power %s -> %s | Level %s -> %s | Cash %s -> %s"):format(
			rb, a.Rebirths, tostring(before.power), tostring(a.Power), tostring(before.level), tostring(a.Level), tostring(before.cash), tostring(a.Cash)))
	else
		note("PerformRebirth did nothing (Rebirths still " .. rb .. ")")
		task.wait(10) -- don't hammer a refusal
	end
end
local function setRebirth(state)
	reb.on = state
	loopOn(reb, 3, rebirthNow)
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Lift Rock for Treasure", size = UDim2.fromOffset(460, 360) })
if not Window then
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "house")
local Farm = Tab:AddLeftGroupbox("Farm", "box")
local Info = Tab:AddRightGroupbox("Status", "activity")
local Extra = Tab:AddRightGroupbox("Sell and upgrades", "coins")

farmToggle = Farm:AddToggle("Farm", {
	Text = "自动刷取",
	Tooltip = "按顺序举石头，拿最好的宝藏，存入。跳跃，从不走路。关闭站点",
	Default = false,
	Callback = setFarm,
})

local stageValues = { "Auto" }
for i = 1, 15 do
	stageValues[#stageValues + 1] = tostring(i)
end
Farm:AddDropdown("Stage", {
	Text = "最深层关卡",
	Tooltip = "自动 = 以你的力量能在最大举重秒数内举起的石头的最深关卡",
	Values = stageValues,
	Default = "Auto",
	Callback = function(v)
		if table.find(stageValues, v) then
			stagePick = v
		end
	end,
})
Farm:AddInput("MaxLift", {
	Text = "最大举重秒数",
	Tooltip = "每次运行累计所有石头。更高会到更深关卡但更慢",
	Default = tostring(MAX_LIFT),
	Numeric = true,
	Finished = true,
	Placeholder = "12",
	Callback = function(v)
		maxLift = math.max(1, tonumber(v) or MAX_LIFT)
	end,
})
Farm:AddDropdown("MinRarity", {
	Text = "最低抓取稀有度",
	Tooltip = "低于此值的会留下；一次运行没有这么好的就立即返回出生点",
	Values = RARITIES,
	Default = "Common",
	Callback = function(v)
		minRank = RANKOF[v] or minRank
	end,
})

if TrainingTap then
	local Train = Tab:AddLeftGroupbox("Train", "dumbbell")
	Train:AddToggle("Tap", {
		Text = "自动点击",
		Tooltip = "TrainingTap 按服务器约 30/秒上限。任意位置生效且从不移动你，所以可在刷取下运行",
		Default = false,
		Callback = setTap,
	})
	stationToggle = Train:AddToggle("Station", {
		Text = "在站点训练",
		Tooltip = "站在重生允许的最佳站点。与自动点击叠加。关闭刷取",
		Default = false,
		Callback = setStation,
	})
	Train:AddInput("TapGap", {
		Text = "点击间隔（秒）",
		Tooltip = "点击间隔秒数。低于 0.033 服务器会丢弃多余点击；在状态框看“paid”",
		Default = string.format("%.3f", TAP_GAP),
		Numeric = true,
		Finished = true,
		Placeholder = "0.033",
		Callback = function(v)
			tapGap = math.max(0.01, tonumber(v) or TAP_GAP)
		end,
	})
end

local Base = Tab:AddLeftGroupbox("Base and rebirth", "castle")
Base:AddToggle("Place", {
	Text = "自动放置最佳幸运",
	Tooltip = "背包有比最弱基座更幸运的东西时 PlaceBestLuck。任意位置生效",
	Default = false,
	Callback = setPlace,
})
Base:AddToggle("Base", {
	Text = "自动升级基地",
	Tooltip = "下一槽可支付且重生允许时升级地块。花现金。未测试：观察 F9",
	Default = false,
	Callback = setBase,
})
Base:AddToggle("Rebirth", {
	Text = "自动重生",
	Tooltip = "等级允许时立刻 PerformRebirth。不可逆且重置内容未知——在 F9 打印前后",
	Default = false,
	Callback = setRebirth,
})

Extra:AddToggle("Sell", {
	Text = "自动出售",
	Tooltip = "出售低于所选稀有度的已存宝藏。保留收藏品和非普通变体",
	Default = false,
	Callback = function(v)
		sellOn = v
	end,
})
Extra:AddDropdown("SellBelow", {
	Text = "低于此值出售",
	Values = { "Uncommon", "Rare", "Epic", "Legendary", "Mythic", "Secret", "Celestial", "Divine" },
	Default = "Legendary",
	Callback = function(v)
		keepRank = RANKOF[v] or keepRank
	end,
})
Extra:AddToggle("Pack", {
	Text = "自动背包升级",
	Tooltip = "每 20 秒用现金购买下一级背包。Robux 渠道未接入",
	Default = false,
	Callback = function(v)
		packOn = v
	end,
})

local line = Info:AddLabel("Status: idle", true)
local statsLine = Info:AddLabel("-", true)
-- The farm thread has been through task.wait, and a resumed thread lacks the capability to
-- write into the hidden GUI: the loop leaves the message in an upvalue and Heartbeat
-- (engine identity) writes it.
local pending
status = function(msg)
	pending = msg
end
local nextStats, lastSent, lastPaid, lastStation, lastGain = 0, 0, 0, 0, 0
Library:GiveSignal(RunService.Heartbeat:Connect(function()
	if pending then
		local msg = pending
		pending = nil
		line:SetText("Status: " .. msg)
	end
	local now = os.clock()
	if now >= nextStats then
		nextStats = now + 1
		-- Once a second: the numbers are mirrors the events keep, so this reads, never asks.
		local sent, paid, ticks, gain = train.sent - lastSent, train.paid - lastPaid, train.station - lastStation, train.gained - lastGain
		lastSent, lastPaid, lastStation, lastGain = train.sent, train.paid, train.station, train.gained
		statsLine:SetText(("Strength %s | stage %s\nruns %d | took %d | banked %d | sold %d | skipped %d%s\ntrain: taps sent %d/s, paid %d/s | station ticks %d/s | +%s/s"):format(
			tostring(math.floor(math.max(powerEst, strength()))),
			tostring(targetStage()),
			counts.runs,
			counts.picked,
			counts.banked,
			counts.sold,
			counts.skipped,
			backpackCap and (" | cap " .. backpackCap) or "",
			sent,
			paid,
			ticks,
			tostring(math.floor(gain))
		))
	end
end))

Info:AddButton({ Text = "卸载", Risky = true, Func = function()
	Library:Unload()
end })

-- Some clients still idle-kick a character that only teleports.
local VirtualUser = game:GetService("VirtualUser")
table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

-- close ----------------------------------------------------------------------
-- Nothing here mutes or edits the game; the one thing we hold is the character's anchor during
-- a lift, and the lift releases it itself. Stopping is: end the loops, free the character, drop
-- the listeners.
local function stopAll()
	setFarm(false)
	pin(false) -- the lift thread may still be asleep in a wait; don't leave the character frozen
	setTap(false)
	setStation(false)
	setPlace(false)
	setBase(false)
	setRebirth(false)
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().liftRockStop = nil
end)

getgenv().liftRockStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().liftRockStop = nil
end
