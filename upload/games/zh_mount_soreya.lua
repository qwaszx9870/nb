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

--[[ Mount Soreya -- instant fishing from where you stand (118517641508250)

     FISH   : casts, wins the reel the moment the server will take it, recasts. Stand at the
              water with a rod; nothing moves you. The game's own catch popup shows each fish.
     CORE   : every hour at :00 for 10 min, goes to the Withering Core spot, fishes there,
              comes back. Buttons go there / back by hand.

     Withering Core event (probed 2026-12-10, Withering Rod):
       - workspace.SpotCore: a 200x6x200 zone, attribute CoreAktif; workspace.EventCore's board shows the
         countdown, casts in the spot and fishers in it. Windows open on the server hour, 600s each
         (CoreConfig Siklus 3600 / Aktif 600; seen 14:00:00 -> 14:10:00). Away from it SpotCore streams
         out, so the script computes the window from GetServerTimeNow().
       - Rules on the board: Withering Rod only, 2+ players in the spot. Fishing the window from
         CORE_STAND (bait lands inside) caught a Festive Withering Core [SECRET] in the first window
         tried; ~15 more were announced across servers in those 10 minutes. A catch comes as
         Remote.Admin.PesanChat with the display name (no second arg = this server; "Global" = others),
         plus Remote.Index.IndexBerubah / Remote.Core.CoreBerubah to you.
       - Travel: TeleportSpot pads are server Touched teleports to the pad their Tujuan names, and
         firetouchinterest works from 3800 studs. Hub KeSpotCore -> DariSpotCore, ~300 studs off the
         spot, then a 600 studs/s glide; hub -> standing in the spot took ~1s and held.

     How it works (probed through zbridge, 2026-12-03, Ghostfinn Rod, speed 80):
       rod.Mechanics.Remotes.CastEvent:FireServer(true)               start the charge
       rod.Mechanics.Remotes.CastEvent:FireServer(false, power, dir)  release (no charge wait needed)
       server -> MiniGame "Start" {name, rarity, speed, ...}, NotifyClient "Bite"
       rod.Mechanics.Remotes.MiniGame:FireServer(true)                win; server -> NotifyClient "GotFish"
     - The win is refused (fish lost, MiniGame "Stop") when fired too soon after Start. The floor
       follows rod Speed, i.e. the minigame's click count (MiniGameHandler applyDifficulty: 340 -> 5
       clicks, 260 -> 7, 190 -> 9, 130 -> 11, 80 -> 13): Ghostfinn (80) 1.0 refused / 1.1 paid,
       Bamboo (130) 0.75 refused / 0.80 paid, Withering (340, 2026-12-10) 0.40 refused once, 0.45
       paid 7/7, 0.50 paid 4/4, 0.35 paid once and 0.30 refused (jittery near the floor).
       WIN_DELAY holds the measured rods; an unlisted rod walks down from 1.15 and settles
       one step above its first refusal (live: Bamboo 1.15 -> 0.80 paid, 0.75 refused, settled 0.85).
     - Cast -> Start is the server's bite timer, 1.6-4.3s on both rods: rod Speed does NOT move it,
       and no cast arg does (power 100 vs 1000, charge 0 vs 0.3s). Power under the floor:
       CastFailed "Power terlalu rendah". A short throw is worse: power 20 averaged 3.61s with 3 of
       8 casts never biting, vs 2.70s at 100 (Withering, 2026-12-10). The client's own bite timer
       (BaitHandler: flight + 0.35 + rand*2.6, then FishEvent) is a BindableEvent the server never
       hears, and the cast animation (RodAnimClient) is cosmetic: nothing here waits on either.
     - Recast: CastFailed "Cooldown" until ~0.3s after the win, "Sedang memancing" while a cast
       is pending. The next cast goes at win + 0.33s, without waiting on GotFish (+0.13s).
     - CastEvent("tool unequipped") is the game's own cancel on unequip; the loop re-equips instead.
     PROBED AND DEAD: win at 0s / 0.5s / 1.0s (refused, fish lost); game teleport panel
       (TeleportSpot.Pindah) "Butuh 5 kali summit" under 5 summits.
     NOT WIRED: sell from bag (SellAnywhere gamepass). Sell at the NPC (InfoJual "semua" quote,
       JualSemua) skipped for now; the NPC is ~250 studs from the pier, hops revert past 10
       studs, glide held to 3000 studs/s.
     Not in the menu: EquipTitle2 / TukarSpin / UpgradeDaftar (titles, spin wheel, pet upgrades).

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().soreyaStop() ]]

-- config ---------------------------------------------------------------------
-- Seconds after Start before the win, per rod. Measured floors: Ghostfinn 1.0 refused / 1.1 paid,
-- Bamboo 0.75 refused / 0.80 paid, Withering 0.40 refused / 0.45 paid. A listed rod starts settled; any
-- other starts at NEW_ROD and walks down DESCEND per catch until the first refusal (one lost fish), then
-- settles WIN_STEP above it.
local WIN_DELAY = { ["Ghostfinn Rod"] = 1.15, ["Bamboo Rod"] = 0.85, ["Withering Rod"] = 0.5 }
local NEW_ROD = 1.15 -- start for an unmeasured rod: paid on Ghostfinn, so safe for anything faster
local DESCEND = 0.05 -- per catch, while an unmeasured rod is still finding its floor
local WIN_MIN = 0.3 -- never go under this while descending
local WIN_STEP = 0.1 -- added after a refused win (costs that one fish)
local WIN_MAX = 3 -- never wait longer than this; the game's own bar auto-fills in ~6s
local POWER = 100 -- cast power; the server refuses too-low power, higher buys nothing
local START_TIMEOUT = 10 -- no Start this long after a cast: recast (bite wait seen 2.4-4.3s)
local CONFIRM_TIMEOUT = 3 -- no GotFish this long after the win: count it refused
local RECAST_AFTER = 0.33 -- next cast this long after the win: "Cooldown" refused casts sent before ~0.3s
local RETRY = 0.05 -- recast beat after CastFailed "Cooldown"
local REST = 1.5 -- pause after any other failure, so a broken state is not spammed

-- Core event: where to stand (you stood here 2026-12-10, casts landed inside SpotCore, a core was caught),
-- facing the water so the cast goes into the spot.
local CORE_STAND = CFrame.lookAt(Vector3.new(-9008.7, 1254.1, -6647.6), Vector3.new(-9033.4, 1254.1, -6644.0))
local PAD_OVER = 1200 -- a trip longer than this takes the game's TeleportSpot pad first, then glides the rest
local GLIDE = 600 -- studs/s for the glide leg (held to 3000 on 2026-12-03); lower it if you get pulled back
-- The four pads are world-fixed; a pad sends you to the pad its "Tujuan" attribute names, so these are destinations.
local PADS = {
	KeSpotCore = Vector3.new(-6830.5, 1315.7, -9815.9), -- hub
	KeSpotMancing = Vector3.new(-6830.5, 1315.7, -9873.9), -- hub
	DariSpotCore = Vector3.new(-8796.1, 1233.1, -6447.7), -- ~300 studs from the core spot
	DariSpotMancing = Vector3.new(-8210.5, 1284.8, -6454.0), -- by SpotMancing
}

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().soreyaStop then
	getgenv().soreyaStop() -- re-running must not stack a second panel/loop
end

-- world ----------------------------------------------------------------------
local function remotesOf(tool)
	local m = tool and tool:FindFirstChild("Mechanics")
	local r = m and m:FindFirstChild("Remotes")
	return r and r:FindFirstChild("CastEvent") and r:FindFirstChild("MiniGame") and r:FindFirstChild("NotifyClient") and r or nil
end

-- The server casts and reels with the rod you HOLD: take the held one, else equip one from the bag.
local function heldRod()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then
		return nil
	end
	for _, t in ipairs(char:GetChildren()) do
		if t:IsA("Tool") and remotesOf(t) then
			return t
		end
	end
	for _, t in ipairs(player.Backpack:GetChildren()) do
		if t:IsA("Tool") and remotesOf(t) then
			pcall(hum.EquipTool, hum, t)
			task.wait(0.3)
			return t.Parent == char and t or nil
		end
	end
	return nil
end

local function lookDir()
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	local v = root and root.CFrame.LookVector or Vector3.new(0, 0, -1)
	local flat = Vector3.new(v.X, 0, v.Z)
	return flat.Magnitude > 0.1 and flat.Unit or Vector3.new(0, 0, -1)
end

-- The window's timing, from the game's own config (Siklus 3600 / Aktif 600 when we looked).
local coreCfg = {}
pcall(function()
	coreCfg = require(game:GetService("ReplicatedStorage").Modules.Fishing.CoreConfig)
end)
local CYCLE, OPEN = tonumber(coreCfg.Siklus) or 3600, tonumber(coreCfg.Aktif) or 600

-- Seconds into the current cycle. SpotCore streams out away from it, so its CoreAktif flag is only
-- readable nearby; the schedule is the server hour (seen open 14:00:00 -> 14:10:00), so compute it.
local function corePhase()
	return workspace:GetServerTimeNow() % CYCLE
end
local function coreLive()
	local spot = workspace:FindFirstChild("SpotCore")
	local flag = spot and spot:GetAttribute("CoreAktif")
	if flag ~= nil then
		return flag == true
	end
	return corePhase() < OPEN
end

local function inCoreSpot(pos)
	local spot = workspace:FindFirstChild("SpotCore")
	if not spot then
		return (pos - CORE_STAND.Position).Magnitude < 100 -- streamed out means you are far from it anyway
	end
	local r = spot.CFrame:PointToObjectSpace(pos)
	return math.abs(r.X) <= spot.Size.X / 2 and math.abs(r.Z) <= spot.Size.Z / 2
end

local function rootPart()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	return hum and hum.Health > 0 and char:FindFirstChild("HumanoidRootPart") or nil
end

-- The pad (streamed in near you) whose destination lands closest to `goal`, if that saves real distance.
local function bestPad(from, goal)
	local folder = workspace:FindFirstChild("TeleportSpot")
	local best, bestD = nil, (goal - from).Magnitude - 200
	for _, pad in ipairs(folder and folder:GetChildren() or {}) do
		local dest = PADS[pad:GetAttribute("Tujuan") or ""]
		if dest and pad:IsA("BasePart") and (dest - goal).Magnitude < bestD then
			best, bestD = pad, (dest - goal).Magnitude
		end
	end
	return best
end

-- Per-Heartbeat lerp: a CFrame write the server keeps (hops past 10 studs revert, glides held).
local function glide(goal)
	local speed = GLIDE
	local last
	local root0 = rootPart()
	local deadline = os.clock() + 10 + (root0 and (goal.Position - root0.Position).Magnitude / 60 or 0)
	while true do
		local root = rootPart()
		if not root or os.clock() > deadline then
			return false
		end
		if last and (root.Position - last).Magnitude > 10 then
			speed = math.max(60, speed * 0.7) -- pulled back: slow down and carry on from where we are
		end
		local d = goal.Position - root.Position
		if d.Magnitude < 3 then
			root.CFrame = goal
			root.AssemblyLinearVelocity = Vector3.zero
			return true
		end
		local dt = RunService.Heartbeat:Wait()
		local stepTo = root.Position + d.Unit * math.min(d.Magnitude, speed * dt)
		root.CFrame = CFrame.new(stepTo) * goal.Rotation
		root.AssemblyLinearVelocity = Vector3.zero
		last = stepTo
	end
end

-- Pad first when far (server-side teleport, never reverted, works from anywhere), then glide the rest.
local function travelTo(goal)
	local root = rootPart()
	if not root then
		return false
	end
	if (goal.Position - root.Position).Magnitude > PAD_OVER then
		local pad = bestPad(root.Position, goal.Position)
		if pad then
			local before = root.Position
			pcall(firetouchinterest, root, pad, 0)
			task.wait(0.1)
			pcall(firetouchinterest, root, pad, 1)
			local t0 = os.clock()
			while rootPart() and (rootPart().Position - before).Magnitude < 50 and os.clock() - t0 < 4 do
				task.wait(0.05)
			end
			task.wait(0.5) -- let the destination stream in before gliding over it
		end
	end
	return glide(goal)
end

-- farm -----------------------------------------------------------------------
local stats = { caught = 0, refused = 0, casts = 0, biteSum = 0, biteN = 0, last = "-", started = 0 }
local pending = {} -- loop threads leave notes here, the Heartbeat drains them
local mark, markAt = "idle", os.clock()
local function step(s)
	mark, markAt = s, os.clock()
end
local function note(s)
	pending.now = s
end

local fishing, gen = false, 0
local fishToggle
local traveling, inCast = false, false -- the core trips park the cast loop between casts
local settled = {} -- rod name -> true once its delay is known (listed, or a refusal found the floor)
for name in pairs(WIN_DELAY) do
	settled[name] = true
end
local rodName = "-" -- the rod in use, for the status strip

-- One cast, start to finish. Returns "caught" | "refused" | "cooldown" | "nobite" | reason string.
local function castOnce(rod, alive)
	local R = remotesOf(rod)
	if not R then
		return "rod has no remotes"
	end
	local ev = {} -- what the server said during this cast
	local conns = {
		R.MiniGame.OnClientEvent:Connect(function(a, b)
			if a == "Start" and not ev.start then
				ev.start, ev.info = os.clock(), b
			elseif a == "Stop" then
				ev.stop = true
			end
		end),
		R.NotifyClient.OnClientEvent:Connect(function(a, b)
			if a == "GotFish" then
				ev.got = b or true
			elseif a == "CastFailed" then
				ev.fail = type(b) == "table" and tostring(b.reason) or "?"
			elseif a == "NoFishingZone" then
				ev.fail = "no fishing zone here: stand at the water"
			elseif a == "FishingCanceled" then
				ev.fail = "canceled by the server"
			end
		end),
	}
	local function done(result)
		for _, c in ipairs(conns) do
			c:Disconnect()
		end
		return result
	end

	step("cast")
	local t0 = os.clock()
	stats.casts += 1
	pcall(R.CastEvent.FireServer, R.CastEvent, true)
	pcall(R.CastEvent.FireServer, R.CastEvent, false, POWER, lookDir())

	step("wait for bite")
	while alive() and not ev.start and not ev.fail and os.clock() - t0 < START_TIMEOUT do
		task.wait(0.03)
	end
	if ev.fail then
		return done(ev.fail == "Cooldown" and "cooldown" or ev.fail)
	end
	if not ev.start then
		return done(alive() and "nobite" or "stopped")
	end
	stats.biteSum += ev.start - t0
	stats.biteN += 1
	local info = type(ev.info) == "table" and ev.info or {}
	note(("reeling %s (%s)"):format(tostring(info.name or "?"), tostring(info.rarity or "?")))

	-- No alive() check here: once the fish is on, finishing costs the delay and saves it.
	step("reel")
	local name = rod.Name
	local delay = WIN_DELAY[name] or NEW_ROD
	WIN_DELAY[name] = delay
	task.wait(math.max(0, delay - (os.clock() - ev.start)))
	pcall(R.MiniGame.FireServer, R.MiniGame, true)

	step("confirm")
	local tw = os.clock()
	while not ev.got and os.clock() - tw < CONFIRM_TIMEOUT do
		task.wait(0.03)
	end
	-- GotFish lands ~0.13s after the win; the server takes the next cast from ~0.3s, so wait out the rest.
	task.wait(math.max(0, RECAST_AFTER - (os.clock() - tw)))
	if ev.got then
		stats.caught += 1
		stats.last = ("%s (%s)"):format(tostring(info.name or "?"), tostring(info.rarity or "?"))
		print(("[soreya] caught %s  bite %.2fs  reel %.2fs  cycle %.2fs  #%d"):format(stats.last, ev.start - t0, delay, os.clock() - t0, stats.caught))
		if not settled[name] then
			WIN_DELAY[name] = math.max(WIN_MIN, delay - DESCEND)
		end
		return done("caught")
	end
	stats.refused += 1
	settled[name] = true
	WIN_DELAY[name] = math.min(WIN_MAX, delay + WIN_STEP)
	warn(("[soreya] %s win refused at %.2fs (stop=%s): settled at %.2f"):format(name, delay, tostring(ev.stop), WIN_DELAY[name]))
	return done("refused")
end

local function setFishing(on)
	fishing = on
	if not on then
		note("stopped")
		return
	end
	gen += 1
	local mine = gen
	local function alive()
		return fishing and gen == mine
	end
	stats.started = os.clock()
	task.spawn(function()
		while alive() do
			if traveling then
				step("idle") -- not stuck: a core trip is moving you
				task.wait(0.2)
				continue
			end
			step("find rod")
			local rod = heldRod()
			if not rod then
				note("no rod: put a fishing rod in your hotbar")
				task.wait(REST)
				continue
			end
			rodName = rod.Name
			inCast = true
			local ok, res = pcall(castOnce, rod, alive)
			inCast = false
			if not ok then
				warn("[soreya] cast threw:", res)
				task.wait(REST)
			elseif res == "caught" then
				note("caught " .. stats.last)
			elseif res == "cooldown" then
				task.wait(RETRY)
			elseif res == "Sedang memancing" or res == "Sudah memancing" then
				task.wait(0.5) -- a cast already in flight (a previous run's, or a manual click) finishes first
			elseif res == "nobite" or res == "refused" or res == "stopped" then
				-- straight back round: the next cast is the retry
				if res == "nobite" then
					note("no bite in " .. START_TIMEOUT .. "s: recasting (are you at the water?)")
					print("[soreya] no bite in " .. START_TIMEOUT .. "s, recasting")
				end
			else
				note("cast refused: " .. res)
				warn("[soreya] cast refused:", res)
				if res:find("no fishing zone") then
					fishing = false -- standing in the wrong place will not fix itself
					pcall(function()
						fishToggle:SetValue(false)
					end)
					note("cast refused: " .. res) -- after SetValue, or the off branch's "stopped" wins
					break
				end
				task.wait(REST)
			end
		end
		step("idle")
	end)
end

-- watchdog: a parked cast thread cannot report itself
local running = true
task.spawn(function()
	local warned = 0
	while running do
		task.wait(5)
		if fishing and mark ~= "idle" and os.clock() - markAt > 20 and os.clock() - warned > 20 then
			warned = os.clock()
			warn(("[soreya] stuck %ds at: %s"):format(math.floor(os.clock() - markAt), mark))
		end
	end
end)

-- core event -----------------------------------------------------------------
-- Casts landing in SpotCore during the window roll for a Withering Core (Withering Rod only, 2+ fishers).
local coreOn = false
local coreHome -- where a window moved you from; set only by a trip, cleared once you are back
local coreCaught = 0

local function trip(goal, why)
	if traveling then
		return false
	end
	traveling = true
	note(why)
	local t0 = os.clock()
	while inCast and os.clock() - t0 < 10 do
		task.wait(0.05) -- land the fish on the line first
	end
	local ok, arrived = pcall(travelTo, goal)
	traveling = false
	arrived = ok and arrived
	print(("[soreya] %s: %s"):format(why, arrived and "arrived" or "did not arrive"))
	note(why .. (arrived and ": there" or ": did not arrive"))
	return arrived
end

local function goCore()
	local root = rootPart()
	if not root then
		return
	end
	if inCoreSpot(root.Position) then
		note("already in the core spot")
		return
	end
	coreHome = root.CFrame
	if trip(CORE_STAND, "to the core spot") and not fishing then
		-- a dry start spot turned fishing off ("no fishing zone"); the window is only worth anything with casts
		pcall(function()
			fishToggle:SetValue(true)
		end)
	end
end

local function goBack()
	if not coreHome then
		note("nothing to go back to: the core trip did not move you")
		return
	end
	if trip(coreHome, "back from the core spot") then
		coreHome = nil
	end
end

local autoMoved = false -- only a trip the window made is undone when it closes; a button trip stays put
task.spawn(function()
	while running do
		if coreOn then
			local root = rootPart()
			local live = coreLive()
			if live and root and not autoMoved and not inCoreSpot(root.Position) then
				goCore()
				autoMoved = coreHome ~= nil
			elseif not live and autoMoved then
				goBack()
				autoMoved = coreHome ~= nil -- a failed trip back retries next beat
			end
		end
		task.wait(1)
	end
end)

local function mmss(s)
	s = math.max(0, math.floor(s))
	return ("%d:%02d"):format(s // 60, s % 60)
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Mount Soreya", statusBar = true })
if not Window then
	running = false
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "fish")
local Box = Tab:AddLeftGroupbox("Fishing", "fish")

fishToggle = Box:AddToggle("InstantFish", {
	Text = "瞬间钓鱼",
	Tooltip = "抛竿，在服务器允许时立即收线（按鱼竿 0.5-1.1 秒），再抛竿。拿鱼竿站在水边。",
	Default = false,
	Callback = function(state)
		local ok, err = pcall(setFishing, state)
		if not ok then
			warn("[soreya] start failed:", err)
		end
	end,
})
Box:AddLabel("Stand at the water. Nothing moves you; the bite wait (2-4s) is the server's.", true)

local CoreBox = Tab:AddRightGroupbox("Withering Core", "flame")
CoreBox:AddToggle("CoreEvent", {
	Text = "钓核心窗口",
	Tooltip = "每小时 :00 起 10 分钟：前往核心点（先垫后滑）、在那里钓鱼（开启即时钓鱼）、返回。仅枯萎之杖",
	Default = false,
	Callback = function(state)
		coreOn = state
	end,
})
CoreBox:AddButton("GoCore", {
	Text = "前往核心点",
	Func = function()
		task.spawn(goCore)
	end,
})
CoreBox:AddButton("GoBack", {
	Text = "返回",
	Func = function()
		task.spawn(goBack)
	end,
})
CoreBox:AddLabel("Your cast has to land in the spot, 2+ players must be fishing there, and you need at least one catch.", true)

local conns = {}
-- A catch announces itself in chat; our own server's copy has no "Global" second argument.
local remoteFolder = game:GetService("ReplicatedStorage"):FindFirstChild("Remote")
local adminFolder = remoteFolder and remoteFolder:FindFirstChild("Admin")
local pesan = adminFolder and adminFolder:FindFirstChild("PesanChat")
if pesan then
	table.insert(conns, pesan.OnClientEvent:Connect(function(msg, scope)
		if scope == nil and type(msg) == "string" and msg:find("Withering Core", 1, true) and msg:find(player.DisplayName .. "</b>", 1, true) then
			coreCaught += 1
			print("[soreya] Withering Core: " .. (msg:gsub("<[^>]+>", "")))
		end
	end))
end
local nowNote, nextStrip = "idle", 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	if pending.now then
		nowNote, pending.now = pending.now, nil
	end
	local t = os.clock()
	if t < nextStrip then
		return
	end
	nextStrip = t + 0.5
	local mins = math.max((t - stats.started) / 60, 1 / 60)
	pcall(Window.SetStatus, Window, {
		{ "Caught", stats.caught .. (stats.refused > 0 and (" (" .. stats.refused .. " lost)") or "") },
		{ "Per min", fishing and ("%.1f"):format(stats.caught / mins) or "-" },
		{ "Bite wait", stats.biteN > 0 and ("%.2fs"):format(stats.biteSum / stats.biteN) or "-" },
		{ "Reel at", ("%s %.2fs%s"):format(rodName, WIN_DELAY[rodName] or NEW_ROD, settled[rodName] and "" or " (finding floor)") },
		{
			"Core",
			(coreLive() and ("LIVE %s left"):format(mmss(OPEN - corePhase())) or ("in %s"):format(mmss(CYCLE - corePhase())))
				.. (coreCaught > 0 and (", " .. coreCaught .. " caught") or ""),
		},
		{ "Now", nowNote },
	})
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
Window:AddSettingsTab("MountSoreya", {})

-- close ----------------------------------------------------------------------
local function stopAll()
	running, fishing, coreOn = false, false, false
	gen += 1
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().soreyaStop = nil
end)

getgenv().soreyaStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().soreyaStop = nil
end
