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

--[[ My Anime Mine -- chest, sell, upgrades, research, zones, index, mutations (79389059854988)

     Everything this game does goes through ONE remote, GamestateEvent:FireServer(name, ...), and the
     crew mines on its own server-side, so there is nothing to walk and nothing to hit. Each toggle
     below is a different event name, probed through the bridge unless it says UNPROVEN.

     CHEST    : MineTakeChest (no key = all) from wherever you stand, then walks to the item buyer and sells
                every ore key you hold (MineSellItems). The sale is range-gated ("Walk up to the item buyer
                to sell."): it snaps beside the SellStand, waits SELL_SETTLE, sells, snaps back. Characters
                are taken into your bag and never sold. Auto Sell is a gamepass; this is the free version.
     EQUIP    : MineEquipBest. Fired when a pickaxe was bought and every EQUIP_EVERY.
     PICKAXES : MineBuyPickaxe(index into MineConfig.Pickaxes) for the best in-stock pickaxe that beats
                your 8th best owned one. Restocks on a timer; the market is checked every MARKET_EVERY.
     TAP      : fireclickdetector on your nodes inside the detector's reach. Proven to land (a tap row in
                MineFX) but a tap is ~1e-5 of a crew hit at Z5. Off by default, kept because it was asked for.
     CHARS    : MineUpgradeCharacter(slot, "Damage" | "Speed" | "MineSpeed"), best gain per cost across all
                miner slots. Costs come from MineConfig and matched the server to the digit.
     ADAPTIVE : Equip Best ranks by what a miner does NOW, so a better character that is still level 1 never
                gets a pad (probed: it swapped a fresh Serious Baldy straight back out for a levelled Azta).
                Levels belong to the character and go into the bag with it, so a swap loses nothing. This
                finds the bagged character whose LEVEL-100 strength beats a pad's by PROMO_GAIN and whose
                catch-up cost is within PROMO_FRAC of cash, swaps it in (snap to the pad, press its
                HolderPrompt to pick up, MineEquipSlot to hold, press again to place, snap back), levels it
                first, and keeps Equip Best off until it has caught up. Needs Chars on.
     RESEARCH : MineBuySkill(zone, family, nodeId), cheapest open node of any unlocked zone first.
     ZONE     : MineSelectZone(next) once the current zone's research is 100% and the cash covers the unlock
                cost. The server refuses earlier ("Finish Voidreach's research first (33/70)."), so this
                only asks when it should work.
     CORE     : MineUpgradeTap, and MineBuyMinerSlot (UNPROVEN, slots were already 8/8).
     INDEX    : MineIndexClaim(category, tierKey, rewardIndex) for every claimable reward. UNPROVEN: nothing
                was claimable when probed. The arguments are exactly what the game's own Index screen sends.
     MUTATE   : MineRollMutation(slot) until the slot reaches the target variant. A roll REPLACES the variant
                outright and can land lower (probed: one slot went Bronze, Platinum, Bronze, Diamond, Bronze
                ... over 15 rolls), so it is a plain gamble: only slots below the target are rolled, and a slot
                stops the moment it reaches it. Expected rolls to reach a target = 1 / P(that variant or
                better): Diamond 2.5, Platinum 6, Rainbow 16, Frozen 40. The price scales with tier and with
                your research (Baldy was 1.5e24, then 4.9e26), so a roll is only taken while it costs at most
                the "Roll % of cash" input, best damage gained per cash first. Each roll is confirmed by the
                game's own MineFX "mutation" row, not by reading the save (which lags the roll).
                Odds per roll: Bronze 60%, Diamond 24%, Platinum 9.6%, Rainbow 3.8%, Frozen 1.5%.
     ALTAR    : MineRollEnchant(1) while you hold Enchanted Dice, MineEquipEnchant(slot, name) for the best
                enchant you hold. UNPROVEN: 0 dice when probed (the Index gives some; the rest is Robux).

     Spending: every purchase must cost at most "Spend %" of your cash (research gets RESEARCH_FRAC), so
     nothing empties the wallet and the zone unlock cost still builds up.

     Probed and dead (do not re-probe):
       MineSellItems from home                    refused, "Walk up to the item buyer to sell."
       Gem shop (MineGemShopBuy)                  closed until Soulforge (Z11), and 0 gems
       MineSelectZone with research unfinished    refused
       Pad prompt from home                       ignored, the server wants you within its 10 studs
       Equip Best right after a swap              reverts it, which is why Equip is paused while a promotion levels
     Not wired (Robux / not asked): Auto Sell pass, dice and scroll products, trade board, alliances,
     summon, crafting, daily spin and quests.

     RightControl opens / closes the panel. Stop: getgenv().animeMineStop() ]]

-- config ---------------------------------------------------------------------
local SELL_EVERY = 20 -- how often the chest is emptied and sold. Raise if the walk to the stand bothers you
local SELL_SETTLE = 0.6 -- after the snap beside the stand, before selling (0.6 probed). Raise if "Sold!" never lands
local SELL_CONFIRM = 3 -- the ores must leave your bag, or cash rise, inside this
local SELL_OFFSET = Vector3.new(6, 3, 0) -- where you stand relative to the SellStand
local EQUIP_EVERY = 30 -- Equip Best at least this often
local EQUIP_GAP = 3 -- ...and never closer together than this
local MARKET_EVERY = 5 -- pickaxe market check
local CONFIRM = 1.5 -- a purchase must show in your save inside this, or it is a refusal
local BACKOFF = 30 -- a purchase the server did not take is not retried for this long
local PER_PASS = 8 -- most purchases one pass makes before it yields to the others
local UPGRADE_EVERY = 1
local RESEARCH_EVERY = 1
local ZONE_EVERY = 5
local CORE_EVERY = 3
local MUTATE_EVERY = 2
local INDEX_EVERY = 30
local CLAIM_GAP = 0.7 -- the game's own Index screen waits 0.6 between claims
local ALTAR_EVERY = 10
local ALTAR_CONFIRM = 4
local TAP_GAP = 0.3 -- the server took ~5 of 10 taps fired 0.15s apart
local TAP_MARGIN = 1 -- stay this far inside the detector's MaxActivationDistance
local NODE_REFRESH = 5 -- how often the list of your nodes is rebuilt
local SPEND_PCT = 20 -- default "Spend %": one purchase costs at most this share of your cash
local RESEARCH_FRAC = 0.5 -- research is what opens the next zone, so it may take more
local MUTATE_FRAC = 0.05 -- a roll may cost at most this share of cash: 12 rolls at 20% took 85% of the wallet in 30s
local PROMO_FRAC = 0.1 -- Adaptive Equip only swaps a character in when levelling it up to the slot's strength costs at most this share of cash
local PROMO_GAIN = 1.25 -- ...and only when its level-100 strength beats the slot's level-100 strength by this factor
local PROMO_EVERY = 10 -- how often Adaptive Equip looks for a swap
local PROMO_TIMEOUT = 240 -- a promoted character that has not caught up by now is given up on (Equip Best then puts the old one back)
local PAD_OFFSET = Vector3.new(0, 4, 5) -- where you stand relative to a miner pad (the prompt reaches 10 studs, the server checks)
local PAD_SETTLE = 0.6 -- after the snap beside the pad, before pressing it
local PAD_CONFIRM = 3 -- each step of a swap must show in your save inside this
local SPEED_WEIGHT = 0.25 -- walking speed is worth this much of a damage or mine-speed point
local STUCK_AFTER = 60 -- the watchdog names a loop that has sat on one step this long

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().animeMineStop then
	getgenv().animeMineStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[mine]", ...)
end
local seen = {}
local function first(name, ...) -- the first time an unproven branch runs, say what it did
	if not seen[name] then
		seen[name] = true
		log("first", name, ...)
	end
end

-- game -----------------------------------------------------------------------
local Remotes = ReplicatedStorage:WaitForChild("Remotes", 15)
local ok, GameState, MC, Items, Inventory, Stock, IndexRewards, Enchants = pcall(function()
	local M = ReplicatedStorage.Modules
	return require(M.GameState),
		require(M.MineConfig),
		require(M.Items),
		require(M.MineInventory),
		require(M.MineStock),
		require(M.MineIndexRewardsConfig),
		require(M.MineEnchantCatalog)
end)
if not Remotes or not ok then
	warn("[mine] the game's modules did not load:", GameState)
	return
end
local Event = Remotes:WaitForChild("GamestateEvent")
local Notice = Remotes:WaitForChild("SendNotification")

local function mine() -- the account and its MineGame table, nil until the save has loaded
	local d = GameState.GetData2()
	return d, d and d.MineGame
end

local function fmt(n)
	n = tonumber(n) or 0
	if n < 1e6 then
		return ("%d"):format(math.floor(n))
	end
	local e = math.floor(math.log10(n))
	return ("%.2fe%d"):format(n / 10 ^ e, e)
end
assert(fmt(999) == "999" and fmt(1.5e9) == "1.50e9" and fmt(7.6e22) == "7.60e22", "fmt")

local function minerSlots(mg) -- [{ key, holder }] for every slot that holds a miner
	local out = {}
	for key, h in pairs(mg.Holders or {}) do
		if type(key) == "string" and key:sub(1, 1) == "M" and type(h) == "table" and h.CharName then
			out[#out + 1] = { key = key, holder = h }
		end
	end
	table.sort(out, function(a, b)
		return a.key < b.key
	end)
	return out
end

-- shared state ---------------------------------------------------------------
local conns = {}
local stats = { sold = 0, taken = 0, picks = 0, ups = 0, skills = 0, zones = 0, muts = 0, claims = 0, rolls = 0, taps = 0, promos = 0 }
local promo, swapping -- the slot being levelled up after a swap { key, name, target, since }; true while a swap is under way
local spendFrac = SPEND_PCT / 100
local mutTarget = "Rainbow" -- a Rainbow Noon Pride (ceiling 7.2e17) already beats a Normal Serious Baldy (3.8e17)
local mutFrac = MUTATE_FRAC -- the "Roll % of cash" input writes this
local wantEquip, lastEquip = false, 0
local back = {} -- key -> os.clock() before which a refused purchase is not retried
local marks = {} -- loop name -> { step, since }
local pending = {} -- the panel strip is drained from a Heartbeat, never from a loop thread (lacking capability Plugin)
local lastSaid = {}
local nowNote = "idle"

local function say(name, msg)
	pending.now = name .. ": " .. msg
	if lastSaid[name] ~= msg then
		lastSaid[name] = msg
		log(name, msg)
	end
end

local function step(name, text)
	marks[name] = { text = text, at = os.clock() }
end

-- The server's own reason, kept for the log line of a refused purchase.
local lastNote = { text = "", at = -100 }
table.insert(conns, Notice.OnClientEvent:Connect(function(text)
	lastNote.text, lastNote.at = tostring(text), os.clock()
end))
local function said()
	return os.clock() - lastNote.at < 4 and ("server: " .. lastNote.text) or "no reply"
end

local warned = {}
local function refuse(key, msg) -- a refusal repeats every BACKOFF; say it once per 5 minutes
	if os.clock() - (warned[key] or -1e9) > 300 then
		warned[key] = os.clock()
		warn(msg)
	end
end

local function send(name, ...)
	local good, err = pcall(Event.FireServer, Event, name, ...)
	if not good then
		warn("[mine] send", name, err)
	end
	return good
end

local function settle(pred, secs, alive) -- poll every frame; true the moment pred is, false on timeout or stop
	local t0 = os.clock()
	while os.clock() - t0 < secs do
		if alive and not alive() then
			return false
		end
		if pred() then
			return true
		end
		task.wait()
	end
	return pred()
end

local function free(key)
	return (back[key] or 0) <= os.clock()
end

-- One toggle = one generation counter in `gens`; the body gets alive() so a long pass bails when switched off.
local gens = {}
local function runner(name, interval, body)
	return function(on)
		gens[name] = (gens[name] or 0) + 1
		marks[name] = nil
		if not on then
			return
		end
		local id = gens[name]
		task.spawn(function()
			local function alive()
				return gens[name] == id
			end
			while alive() do
				step(name, "pass")
				local good, err = pcall(body, alive)
				if not good then
					warn("[mine] " .. name .. " threw: " .. tostring(err))
				end
				step(name, "idle")
				task.wait(interval)
			end
		end)
	end
end

local running = true
task.spawn(function() -- watchdog: a parked loop cannot report, so a separate thread does
	local told = {}
	while running do
		task.wait(5)
		for name, m in pairs(marks) do
			local stuck = os.clock() - m.at
			if m.text ~= "idle" and stuck > STUCK_AFTER and told[name] ~= m.at then
				told[name] = m.at
				warn(("[mine] stuck %ds at: %s / %s"):format(stuck, name, m.text))
			end
		end
	end
end)

-- chest + sell ---------------------------------------------------------------
local function oreKeys()
	local _, mg = mine()
	local keys = {}
	if not mg then
		return keys
	end
	local order = Inventory.KindOrder and Inventory.KindOrder.OreFirst
	for _, e in ipairs(Inventory.Collect(mg, "All", order)) do
		if e.Kind == "Ore" and (e.SellCount or e.Count or 0) > 0 and (e.Worth or 0) > 0 then
			keys[#keys + 1] = e.Key
		end
	end
	return keys
end

local function sellBody(alive)
	local d, mg = mine()
	if not mg then
		return
	end
	if next(mg.Chest or {}) then
		step("Sell", "take chest")
		send("MineTakeChest")
		stats.taken += 1
		task.wait(1)
	end
	local keys = oreKeys()
	if #keys == 0 then
		say("sell", "no ores to sell")
		return
	end
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local stand = workspace:FindFirstChild("SellStand")
	if not hrp or not stand or not alive() then
		say("sell", hrp and "no SellStand" or "no character")
		return
	end
	local home, before = hrp.CFrame, d.Money
	step("Sell", "at the stand")
	pcall(function()
		hrp.CFrame = CFrame.new(stand:GetPivot().Position + SELL_OFFSET)
		task.wait(SELL_SETTLE)
		send("MineSellItems", keys)
		settle(function()
			local now = mine()
			return #oreKeys() == 0 or (now and now.Money > before)
		end, SELL_CONFIRM)
	end)
	pcall(function()
		hrp.CFrame = home -- always back, whatever happened at the stand
	end)
	local after = mine()
	if after and after.Money > before then
		stats.sold += #keys
		say("sell", ("sold %d ore kinds"):format(#keys))
	else
		say("sell", ("not paid for %d kinds (%s)"):format(#keys, said()))
	end
end

-- equip best -----------------------------------------------------------------
local function equipBody()
	if promo or swapping then
		return -- Equip Best ranks by CURRENT strength: it would put the old character straight back (probed)
	end
	if (wantEquip or os.clock() - lastEquip >= EQUIP_EVERY) and os.clock() - lastEquip >= EQUIP_GAP then
		wantEquip, lastEquip = false, os.clock()
		send("MineEquipBest")
		say("equip", "equip best sent")
	end
end

-- pickaxes -------------------------------------------------------------------
local function pickaxeBody(alive)
	for _ = 1, PER_PASS do
		local d, mg = mine()
		if not mg or not alive() then
			return
		end
		local byName = {}
		for _, def in ipairs(MC.Pickaxes) do
			byName[def.Name] = def
		end
		local n = #minerSlots(mg)
		local mults = {}
		for name, count in pairs(mg.Pickaxes or {}) do
			local def = byName[name]
			for _ = 1, math.min(tonumber(count) or 0, n) do
				if def then
					mults[#mults + 1] = def.Multiplier
				end
			end
		end
		table.sort(mults, function(a, b)
			return a > b
		end)
		local floor = mults[n] or 0 -- a pickaxe only helps if it beats the n-th best you already own
		local pick
		for i, def in ipairs(MC.Pickaxes) do
			local rem = Stock.IsStocked(def) and Stock.GetRemaining(d, def.Name) or nil -- the account table, not MineGame: it holds StockPurchases
			if
				rem
				and rem > 0
				and (mg.UnlockedZones or {})[def.ZoneReq]
				and def.Multiplier > floor
				and (tonumber(def.Cost) or math.huge) <= d.Money * spendFrac
				and free("pick" .. i)
				and (not pick or def.Multiplier > pick.def.Multiplier)
			then
				pick = { i = i, def = def }
			end
		end
		if not pick then
			say("pickaxes", ("nothing better to buy (best owned x%s)"):format(fmt(floor)))
			return
		end
		local owned = mg.Pickaxes[pick.def.Name] or 0
		step("Pickaxes", "buy " .. pick.def.Name)
		send("MineBuyPickaxe", pick.i)
		local took = settle(function()
			local _, now = mine()
			return now and (now.Pickaxes[pick.def.Name] or 0) > owned
		end, CONFIRM, alive)
		if took then
			stats.picks += 1
			wantEquip = true
			say("pickaxes", ("bought %s (x%s)"):format(pick.def.Name, fmt(pick.def.Multiplier)))
		else
			back["pick" .. pick.i] = os.clock() + BACKOFF
			refuse("pick" .. pick.i, ("[mine] pickaxe %s not bought (cost %s, cash %s, %s)"):format(pick.def.Name, fmt(pick.def.Cost), fmt(d.Money), said()))
			return
		end
		task.wait(0.2)
	end
end

-- tap ------------------------------------------------------------------------
local nodeList, nodeAt, nodeI = {}, -100, 0
local function myNodes()
	if os.clock() - nodeAt < NODE_REFRESH then
		return nodeList
	end
	nodeAt, nodeList = os.clock(), {}
	for _, m in ipairs(CollectionService:GetTagged("MineNode")) do
		local par = m.Parent
		while par and par ~= workspace and par:GetAttribute("OwnerUserId") == nil do
			par = par.Parent
		end
		if par and par ~= workspace and par:GetAttribute("OwnerUserId") == player.UserId then
			nodeList[#nodeList + 1] = m
		end
	end
	return nodeList
end

local function tapBody()
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then
		return
	end
	local list = myNodes()
	for _ = 1, #list do
		nodeI = nodeI % #list + 1
		local m = list[nodeI]
		local cd = m.Parent and m:FindFirstChild("NodeClick", true)
		if cd and cd:IsA("ClickDetector") and not m:GetAttribute("NodeBroken") then
			if (m:GetPivot().Position - hrp.Position).Magnitude <= cd.MaxActivationDistance - TAP_MARGIN then
				fireclickdetector(cd)
				stats.taps += 1
				say("tap", ("tapping %s"):format(m.Name))
				return
			end
		end
	end
	say("tap", "no node of yours in reach")
end

-- characters -----------------------------------------------------------------
local function ratio(f, level)
	local a = f(level)
	return a > 0 and f(level + 1) / a or 1
end
local UPGRADES = {
	{
		stat = "Damage",
		field = "CharLevel",
		max = MC.CharMaxLevel,
		cost = MC.GetCharacterUpgradeCost,
		gain = function(l)
			return ratio(MC.GetCharacterLevelMultiplier, l)
		end,
		weight = 1,
	},
	{
		stat = "Speed",
		field = "CharSpeedLevel",
		max = MC.CharSpeedMaxLevel,
		cost = MC.GetCharacterSpeedUpgradeCost,
		gain = function(l)
			return ratio(MC.GetCharacterSpeed, l)
		end,
		weight = SPEED_WEIGHT,
	},
	{
		stat = "MineSpeed",
		field = "CharMineSpeedLevel",
		max = MC.CharMineSpeedMaxLevel,
		cost = MC.GetCharacterMineSpeedUpgradeCost,
		gain = function(l)
			return ratio(MC.GetCharacterMineSpeed, l)
		end,
		weight = 1,
	},
}

local function charBody(alive)
	for _ = 1, PER_PASS do
		local d, mg = mine()
		if not mg or not alive() then
			return
		end
		local best
		for _, slot in ipairs(minerSlots(mg)) do
			local item = Items.GetItemData(slot.holder.CharName)
			local scaled = select(2, pcall(MC.GetHolderScaled, slot.holder))
			if item and not scaled and (not promo or promo.key == slot.key) then -- a fresh promotion gets every upgrade first
				for _, u in ipairs(UPGRADES) do
					local level = slot.holder[u.field] or 1
					local key = slot.key .. u.stat
					if level < u.max and free(key) then
						local cost = u.cost(level, item)
						local score = u.weight * math.log(u.gain(level)) / cost
						if cost <= d.Money * spendFrac and (not best or score > best.score) then
							best = { slot = slot, u = u, level = level, cost = cost, score = score, key = key }
						end
					end
				end
			end
		end
		if not best then
			say("chars", "nothing affordable")
			return
		end
		step("Chars", best.slot.key .. " " .. best.u.stat)
		send("MineUpgradeCharacter", best.slot.key, best.u.stat)
		local took = settle(function()
			local _, now = mine()
			local h = now and now.Holders[best.slot.key]
			return h and (h[best.u.field] or 1) > best.level
		end, CONFIRM, alive)
		if took then
			stats.ups += 1
			say("chars", ("%s %s -> %d"):format(best.slot.key, best.u.stat, best.level + 1))
		else
			back[best.key] = os.clock() + BACKOFF
			refuse(best.key, ("[mine] %s %s not upgraded (level %d, cost %s, cash %s, %s)"):format(best.slot.key, best.u.stat, best.level, fmt(best.cost), fmt(d.Money), said()))
		end
		task.wait(0.1)
	end
end

-- adaptive equip -------------------------------------------------------------
-- Equip Best puts the strongest miners on the pads by what they do NOW, so a character that is better
-- once levelled never gets in (a fresh Serious Baldy does 6e15 against a levelled Azta's 1.5e16). Levels
-- belong to the character and travel with it into the bag (stack key "Azta|86|Bronze|17|16"), so a swap
-- loses nothing. This promotes the character with the better CEILING, levels it up at once, and holds
-- Equip Best off meanwhile. The swap itself is the pad prompt, which the server range-checks.
local function strength(item, level, variant, mineLvl, pickMult)
	return MC.GetCharacterDamage(item)
		* MC.GetCharacterLevelMultiplier(level)
		* MC.GetVariantMult(variant)
		* pickMult
		* MC.GetCharacterMineSpeed(mineLvl)
end

local function pickMult(holder)
	local def = MC.GetHolderPickaxe(holder)
	return def and def.Multiplier or 1
end

local function slotStrength(holder, item)
	return strength(item, holder.CharLevel or 1, holder.CharVariant, holder.CharMineSpeedLevel or 1, pickMult(holder))
end

local function slotCeiling(holder, item)
	return strength(item, MC.CharMaxLevel, holder.CharVariant, MC.CharMineSpeedMaxLevel, pickMult(holder))
end

-- Cash to level a character (Damage and Mine Speed, best gain per cost first) until it matches `target`.
local function catchUp(item, level, mineLvl, variant, mult, target)
	local cost = 0
	for _ = 1, 400 do
		if strength(item, level, variant, mineLvl, mult) >= target then
			return cost
		end
		local dc = level < MC.CharMaxLevel and MC.GetCharacterUpgradeCost(level, item) or nil
		local mc = mineLvl < MC.CharMineSpeedMaxLevel and MC.GetCharacterMineSpeedUpgradeCost(mineLvl, item) or nil
		local ds = dc and math.log(ratio(MC.GetCharacterLevelMultiplier, level)) / dc or -1
		local ms = mc and math.log(ratio(MC.GetCharacterMineSpeed, mineLvl)) / mc or -1
		if not dc and not mc then
			return math.huge -- both capped and still short
		elseif ds >= ms then
			cost, level = cost + dc, level + 1
		else
			cost, mineLvl = cost + mc, mineLvl + 1
		end
	end
	return math.huge
end
assert(catchUp({ MineTier = 1 }, 1, 1, nil, 1, 0) == 0, "catchUp: already there costs nothing")

local function myPlot()
	local root = workspace:FindFirstChild("MineWorld")
	local plots = root and root:FindFirstChild("Plots")
	for _, p in ipairs(plots and plots:GetChildren() or {}) do
		if p:GetAttribute("OwnerUserId") == player.UserId then
			return p
		end
	end
	return nil
end

-- Carries one swap out. Returns whether the candidate now works the slot; any failure ends in Equip Best,
-- which re-seats everyone, so a half-finished swap never leaves a pad empty.
local function swap(best, alive)
	local plot = myPlot()
	local holders = plot and plot:FindFirstChild("Holders")
	local pad = holders and holders:FindFirstChild(best.key) and holders[best.key]:FindFirstChild("Pad")
	local prompt = pad and pad:FindFirstChild("HolderPrompt")
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not prompt or not hrp then
		return false
	end
	local function holder()
		local _, mg = mine()
		return mg and mg.Holders[best.key]
	end
	-- the candidate goes on the hotbar first, so the pad is empty for as short a time as possible
	local _, mg = mine()
	local idx = tostring(Inventory.TargetSlot(mg, best.stack))
	if (mg.Hotbar or {})[idx] ~= best.stack then
		send("MineAssignHotbar", idx, best.stack)
		if not settle(function()
			local _, m = mine()
			return (m.Hotbar or {})[idx] == best.stack
		end, PAD_CONFIRM, alive) then
			warn(("[mine] swap: %s did not reach hotbar slot %s (%s)"):format(best.stack, idx, said()))
			return false
		end
	end
	local home = hrp.CFrame
	local done = false
	swapping = true
	step("Adaptive", "at pad " .. best.key)
	pcall(function()
		hrp.CFrame = CFrame.new(pad.Position + PAD_OFFSET)
		task.wait(PAD_SETTLE)
		fireproximityprompt(prompt) -- pick the incumbent up: its levels go into the bag with it
		if not settle(function()
			local h = holder()
			return h and h.CharName == nil
		end, PAD_CONFIRM, alive) then
			return
		end
		send("MineEquipSlot", idx)
		if not settle(function()
			local _, m = mine()
			return tostring(m.Equipped) == idx
		end, PAD_CONFIRM, alive) then
			return
		end
		fireproximityprompt(prompt) -- place the held one
		done = settle(function()
			local h = holder()
			return h and h.CharName == best.name
		end, PAD_CONFIRM, alive)
	end)
	pcall(function()
		hrp.CFrame = home
	end)
	swapping = false
	if not done then
		send("MineEquipBest") -- put everyone back
		warn(("[mine] swap of %s into %s failed (%s), Equip Best asked to restore"):format(best.name, best.key, said()))
	end
	return done
end

local function promoBody(alive)
	local d, mg = mine()
	if not mg then
		return
	end
	if promo then
		local h = mg.Holders[promo.key]
		local item = h and h.CharName and Items.GetItemData(h.CharName)
		if item and h.CharName == promo.name and slotStrength(h, item) >= promo.target then
			stats.promos += 1
			say("adaptive", ("%s caught up on %s"):format(promo.name, promo.key))
			promo = nil
		elseif os.clock() - promo.since > PROMO_TIMEOUT then
			warn(("[mine] %s did not catch up on %s in %ds, giving up (Equip Best will decide)"):format(promo.name, promo.key, PROMO_TIMEOUT))
			promo = nil
		else
			say("adaptive", ("levelling %s on %s"):format(promo.name, promo.key))
		end
		return
	end
	local best
	for _, slot in ipairs(minerSlots(mg)) do
		local h = slot.holder
		local item = Items.GetItemData(h.CharName)
		local scaled = select(2, pcall(MC.GetHolderScaled, h))
		if item and not scaled then
			local target, ceiling, mult = slotStrength(h, item), slotCeiling(h, item), pickMult(h)
			for stack, count in pairs(mg.Characters or {}) do
				local name, level, variant, _, mineLvl = MC.ParseCharStack(stack)
				local cand = name and Items.GetItemData(name)
				if cand and cand.MineRole ~= "Hauler" and name ~= h.CharName and (tonumber(count) or 0) >= 1 and free("promo" .. stack .. slot.key) then
					local cCeil = strength(cand, MC.CharMaxLevel, variant, MC.CharMineSpeedMaxLevel, mult)
					if cCeil > ceiling * PROMO_GAIN then
						local cost = catchUp(cand, level, mineLvl, variant, mult, target)
						local gain = cCeil / ceiling
						if cost <= d.Money * PROMO_FRAC and (not best or gain > best.gain) then
							best = { key = slot.key, stack = stack, name = name, target = target, cost = cost, gain = gain, from = h.CharName }
						end
					end
				end
			end
		end
	end
	if not best then
		say("adaptive", "no better character worth its levelling cost")
		return
	end
	log(("adaptive: %s -> %s for %s (ceiling x%.1f, levelling to match costs %s of %s cash)"):format(best.from, best.name, best.key, best.gain, fmt(best.cost), fmt(d.Money)))
	if swap(best, alive) then
		promo = { key = best.key, name = best.name, target = best.target, since = os.clock() }
	else
		back["promo" .. best.stack .. best.key] = os.clock() + BACKOFF * 4
	end
end

-- research -------------------------------------------------------------------
local function researchBody(alive)
	for _ = 1, PER_PASS do
		local d, mg = mine()
		if not mg or not alive() then
			return
		end
		local best
		for _, zk in ipairs(MC.ZoneKeys) do
			if (mg.UnlockedZones or {})[zk] and MC.ZoneSkillNodes[zk] then
				local sk = (mg.Skills or {})[zk] or {}
				for _, node in ipairs(MC.GetSkillNodes(zk)) do
					local key = "skill" .. zk .. node.Id
					if not MC.IsSkillNodeMaxed(sk, node) and MC.IsSkillNodeOpen(sk, node) and free(key) then
						local cost = MC.GetSkillCost(zk, sk[node.Family] or 0, node.Family)
						if cost <= d.Money * RESEARCH_FRAC and (not best or cost < best.cost) then
							best = { zk = zk, node = node, cost = cost, level = sk[node.Family] or 0, key = key }
						end
					end
				end
			end
		end
		if not best then
			say("research", "nothing affordable")
			return
		end
		step("Research", best.zk .. " " .. best.node.Id)
		send("MineBuySkill", best.zk, best.node.Family, best.node.Id)
		local took = settle(function()
			local _, now = mine()
			return now and (((now.Skills or {})[best.zk] or {})[best.node.Family] or 0) > best.level
		end, CONFIRM, alive)
		if took then
			stats.skills += 1
			say("research", ("%s %s %d"):format(best.zk, best.node.Name or best.node.Id, best.level + 1))
		else
			back[best.key] = os.clock() + BACKOFF
			refuse(best.key, ("[mine] research %s %s not bought (cost %s, cash %s, %s)"):format(best.zk, best.node.Id, fmt(best.cost), fmt(d.Money), said()))
		end
		task.wait(0.1)
	end
end

-- zone -----------------------------------------------------------------------
local function zoneBody(alive)
	local d, mg = mine()
	if not mg then
		return
	end
	local cur = "Z" .. tostring(mg.CurrentZone or 1)
	local idx = table.find(MC.ZoneKeys, cur)
	local nxt = idx and MC.ZoneKeys[idx + 1]
	if not nxt then
		say("zone", "last zone")
		return
	end
	local done, total = MC.GetZoneResearchProgress(mg.Skills, cur)
	if done < total then
		say("zone", ("%s research %d/%d"):format(cur, done, total))
		return
	end
	local unlocked = (mg.UnlockedZones or {})[nxt]
	local cost = unlocked and 0 or (MC.Zones[nxt].UnlockCost or 0)
	if d.Money < cost then
		say("zone", ("research done, saving %s of %s for %s"):format(fmt(d.Money), fmt(cost), nxt))
		return
	end
	if not free("zone" .. nxt) then
		return
	end
	step("Zone", "select " .. nxt)
	send("MineSelectZone", nxt)
	local took = settle(function()
		local _, now = mine()
		return now and now.CurrentZone == idx + 1
	end, 3, alive)
	if took then
		stats.zones += 1
		say("zone", "moved to " .. nxt)
	else
		back["zone" .. nxt] = os.clock() + BACKOFF
		refuse("zone" .. nxt, ("[mine] could not move to %s (cost %s, cash %s, %s)"):format(nxt, fmt(cost), fmt(d.Money), said()))
	end
end

-- core upgrades --------------------------------------------------------------
local function coreBody(alive)
	local d, mg = mine()
	if not mg then
		return
	end
	local tap = mg.TapLevel or 1
	if tap < MC.TapMaxLevel and free("tap") then
		local cost = MC.GetTapUpgradeCost(tap)
		if cost <= d.Money * spendFrac then
			send("MineUpgradeTap")
			if settle(function()
				local _, now = mine()
				return now and (now.TapLevel or 1) > tap
			end, CONFIRM, alive) then
				say("core", "tap level " .. (tap + 1))
			else
				back.tap = os.clock() + BACKOFF
				warn("[mine] tap upgrade not bought:", said())
			end
		end
	end
	local slots = mg.MinerSlots or MC.BaseMinerSlots
	if slots < MC.MaxMinerSlots and free("slots") then
		local cost = MC.MinerSlotCosts[slots + 1]
		if cost and cost <= d.Money * spendFrac then
			first("slot", "MineBuyMinerSlot at", slots) -- UNPROVEN, slots were 8/8 when probed
			send("MineBuyMinerSlot")
			if settle(function()
				local _, now = mine()
				return now and (now.MinerSlots or 0) > slots
			end, CONFIRM, alive) then
				say("core", "miner slots " .. (slots + 1))
			else
				back.slots = os.clock() + BACKOFF
				warn("[mine] miner slot not bought:", said())
			end
		end
	end
end

-- index ----------------------------------------------------------------------
local function indexClaims(mg)
	local out = {}
	local held = IndexRewards.HeldNames(mg)
	for _, cat in ipairs(IndexRewards.Keys()) do
		local c = IndexRewards.Category(cat)
		local open = c and (c.Zone == nil or (mg.UnlockedZones or {})[cat] == true)
		if open and IndexRewards.Total(cat) > 0 then
			for _, tr in ipairs(IndexRewards.State(mg, cat, held).Track) do
				if tr.Reached then
					for i = 1, #(tr.Rewards or {}) do
						if not tr.ClaimedRewards[i] then
							out[#out + 1] = { cat, tr.Key, i }
						end
					end
				end
			end
		end
	end
	return out
end

local function indexBody(alive)
	local _, mg = mine()
	if not mg then
		return
	end
	local list = indexClaims(mg)
	if #list == 0 then
		say("index", "nothing to claim")
		return
	end
	for _, c in ipairs(list) do
		if not alive() then
			return
		end
		first("index claim", c[1], c[2], c[3]) -- UNPROVEN
		step("Index", c[1] .. " " .. tostring(c[2]))
		send("MineIndexClaim", c[1], c[2], c[3])
		stats.claims += 1
		task.wait(CLAIM_GAP)
	end
	local _, now = mine()
	local left = now and #indexClaims(now) or -1
	say("index", ("claimed %d, %d left"):format(#list, left))
	if left >= #list then
		warn(("[mine] index claims did not register (%d sent, %d still open, %s)"):format(#list, left, said()))
	end
end

-- mutation -------------------------------------------------------------------
-- The game's own MineFX "mutation" row is the roll's receipt: it names the slot, the variant before and
-- after. Other plots send the same rows, hence the plot check. (Reading the save instead races its sync.)
local mutSeen = {}
local MineFX = Remotes:WaitForChild("MineFX")
table.insert(conns, MineFX.OnClientEvent:Connect(function(p)
	if type(p) == "table" and p.t == "mutation" and p.key then
		local plot = myPlot()
		if plot and p.plot == tonumber(plot.Name:match("%d+")) then
			mutSeen[p.key] = { before = p.before, variant = p.variant, at = os.clock() }
		end
	end
end))

local function mutateBody(alive)
	for _ = 1, PER_PASS do
		local d, mg = mine()
		if not mg or not alive() then
			return
		end
		local tMult = MC.GetVariantMult(mutTarget)
		local target = MC.GetVariantRank(mutTarget)
		local pick
		for _, slot in ipairs(minerSlots(mg)) do
			local cur = MC.GetHolderVariant(slot.holder)
			local item = Items.GetItemData(slot.holder.CharName)
			local scaled = select(2, pcall(MC.GetHolderScaled, slot.holder))
			if item and not scaled and MC.GetVariantRank(cur) < target and not MC.IsSetterOnlyVariant(cur) and free("mut" .. slot.key) then
				local cost = MC.GetMutationRollCost(item, mg)
				if cost <= d.Money * mutFrac then
					-- damage gained per cash: the same roll price buys more on a character that hits harder
					local score = MC.GetCharacterDamage(item) * (tMult - MC.GetVariantMult(cur)) / cost
					if not pick or score > pick.score then
						pick = { slot = slot, cur = cur, cost = cost, score = score }
					end
				end
			end
		end
		if not pick then
			say("mutate", "nothing to roll (below target and affordable)")
			return
		end
		local key, t0 = pick.slot.key, os.clock()
		step("Mutate", key)
		send("MineRollMutation", key)
		local took = settle(function()
			local m = mutSeen[key]
			return m and m.at >= t0
		end, CONFIRM + 2, alive)
		stats.muts += 1
		if took then
			say("mutate", ("%s %s %s -> %s (cost %s)"):format(key, pick.slot.holder.CharName, mutSeen[key].before, mutSeen[key].variant, fmt(pick.cost)))
		else
			back["mut" .. key] = os.clock() + BACKOFF
			refuse("mut" .. key, ("[mine] mutation roll on %s not taken (cost %s, %s)"):format(key, fmt(pick.cost), said()))
			return
		end
		task.wait(0.2)
	end
end

-- altar ----------------------------------------------------------------------
local function altarBody(alive)
	local _, mg = mine()
	if not mg then
		return
	end
	if not Enchants.Unlocked(mg) then
		say("altar", "altar locked")
		return
	end
	local dice = MC.GetEnchantDiceCount(mg)
	if dice >= 1 then
		first("altar roll", "dice", dice) -- UNPROVEN, 0 dice when probed
		step("Altar", "roll")
		send("MineRollEnchant", 1)
		stats.rolls += 1
		if not settle(function()
			local _, now = mine()
			return now and MC.GetEnchantDiceCount(now) < dice
		end, ALTAR_CONFIRM, alive) then
			warn("[mine] enchant roll took no die:", said())
		end
	end
	for _, slot in ipairs(minerSlots(mg)) do
		if not alive() then
			return
		end
		local _, now = mine()
		local best, bestRank
		for name, count in pairs(now.EnchantItems or {}) do
			if (tonumber(count) or 0) >= 1 then
				local rank = Enchants.Rank(name)
				if not bestRank or rank > bestRank then
					best, bestRank = name, rank
				end
			end
		end
		local cur = MC.GetHolderEnchantName(now, slot.key)
		if best and (not cur or Enchants.Rank(cur) < bestRank) and free("ench" .. slot.key) then
			first("altar equip", slot.key, best) -- UNPROVEN
			send("MineEquipEnchant", slot.key, best)
			if settle(function()
				local _, n2 = mine()
				return n2 and MC.GetHolderEnchantName(n2, slot.key) == best
			end, CONFIRM, alive) then
				say("altar", ("%s wears %s"):format(slot.key, best))
			else
				back["ench" .. slot.key] = os.clock() + BACKOFF
				warn(("[mine] enchant %s not equipped on %s (%s)"):format(best, slot.key, said()))
			end
		end
	end
	say("altar", ("%d dice, %d rolled"):format(dice, stats.rolls))
end

-- setters --------------------------------------------------------------------
local setSell = runner("Sell", SELL_EVERY, sellBody)
local setEquip = runner("Equip", 1, equipBody)
local setPick = runner("Pickaxes", MARKET_EVERY, pickaxeBody)
local setTap = runner("Tap", TAP_GAP, tapBody)
local setChars = runner("Chars", UPGRADE_EVERY, charBody)
local setResearch = runner("Research", RESEARCH_EVERY, researchBody)
local setZone = runner("Zone", ZONE_EVERY, zoneBody)
local setCore = runner("Core", CORE_EVERY, coreBody)
local setIndex = runner("Index", INDEX_EVERY, indexBody)
local setMutate = runner("Mutate", MUTATE_EVERY, mutateBody)
local setAltar = runner("Altar", ALTAR_EVERY, altarBody)
local setAdaptive = runner("Adaptive", PROMO_EVERY, promoBody)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "My Anime Mine", statusBar = true })
if not Window then
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "pickaxe")
local Eco = Tab:AddLeftGroupbox("Economy", "coins")
local Prog = Tab:AddLeftGroupbox("Progress", "trending-up")
local Gamble = Tab:AddRightGroupbox("Rolls and claims", "dices")
local Cfg = Tab:AddRightGroupbox("Spending", "wallet")

local function toggle(group, idx, text, tip, setter)
	group:AddToggle(idx, {
		Text = text,
		Tooltip = tip,
		Default = false,
		Callback = function(state)
			setter(state)
		end,
	})
end

toggle(Eco, "Sell", "Auto Chest + Sell Ores", "Empties the chest into your bag, then snaps beside the item buyer, sells every ore and snaps back. Characters are kept. The sale is range-gated, so it does walk you there for about a second", setSell)
toggle(Eco, "Equip", "Auto Equip Best", "The game's own Equip Best button, after every pickaxe bought and every 30s", setEquip)
toggle(Eco, "Pickaxes", "Auto Buy Pickaxes", "Buys the best in-stock pickaxe that beats your 8th best one, when it costs at most Spend % of your cash. Checks the market every 5s", setPick)
toggle(Eco, "Tap", "Auto Tap Nodes", "Clicks your nodes inside the click range. It lands, but a tap is about 1e-5 of one crew hit at zone 5, so this barely matters", setTap)
toggle(Prog, "Adaptive", "Adaptive Equip", "Swaps in a character from your bag when it will be stronger once levelled, even though it is weaker today (Equip Best never does, it only compares today's strength). Levels the newcomer first and holds Equip Best off meanwhile. Needs Auto Upgrade Characters on, and walks you to the pad for a second", setAdaptive)
toggle(Prog, "Chars", "Auto Upgrade Characters", "Damage, Speed and Mine Speed on every miner slot, best gain per cost first, at most Spend % of cash per purchase", setChars)
toggle(Prog, "Research", "Auto Upgrade Research", "Buys the cheapest open research node of any unlocked zone, up to half your cash per node", setResearch)
toggle(Prog, "Zone", "Auto Move Zone", "When the current zone's research is 100% and your cash covers the next zone's unlock cost, moves to it. The server refuses earlier, so asking is harmless", setZone)
toggle(Prog, "Core", "Auto Core Upgrades", "Tap level, and the miner slot (unproven: slots were already full)", setCore)
toggle(Gamble, "Index", "Auto Claim Index", "Claims every reward the Index lists as claimable. Unproven: nothing was claimable when probed", setIndex)
toggle(Gamble, "Mutate", "Auto Roll Mutations", "Rolls miner slots that are below the target variant, best damage gained per cash first, while one roll costs at most the Roll % below. A roll REPLACES the variant and can land lower; a slot stops once it reaches the target. A Serious Baldy roll is 4.9e26 and a Rainbow takes about 16 rolls on average", setMutate)

local variants = {}
for _, v in ipairs(MC.GetVariantLadder()) do
	if v.VariantName ~= MC.DefaultVariant and (tonumber(v.Chance) or 0) > 0 then
		variants[#variants + 1] = v.VariantName
	end
end
Gamble:AddDropdown("MutTarget", {
	Text = "突变目标",
	Tooltip = "槽位拥有此变体或更好变体时停止重抽",
	Values = variants,
	Default = mutTarget,
	Multi = false,
	Callback = function(value)
		if value then
			mutTarget = value
		end
	end,
})
toggle(Gamble, "Altar", "Auto Enchant Altar", "Rolls Enchanted Dice one at a time and equips the best enchant you hold on each slot. Unproven: you had no dice when this was probed", setAltar)

Cfg:AddInput("SpendPct", {
	Text = "花费现金百分比",
	Tooltip = "一次购买（升级、镐、核心、突变重抽）最多花现金此比例。研究会拿一半。调低以存钱解锁区域",
	Default = tostring(SPEND_PCT),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		local v = tonumber(text)
		if v and v > 0 and v <= 100 then
			spendFrac = v / 100
		end
	end,
})

Cfg:AddInput("RollPct", {
	Text = "抽取现金百分比",
	Tooltip = "一次突变重抽最多花现金此比例。更低 = 重抽更少并为其他留钱，更高 = 更早进行昂贵的 Baldy 重抽。5% 时一次重抽绝不超过持有量的二十分之一",
	Default = tostring(MUTATE_FRAC * 100),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		local v = tonumber(text)
		if v and v > 0 and v <= 100 then
			mutFrac = v / 100
		end
	end,
})

local function zoneStatus()
	local _, mg = mine()
	if not mg then
		return "loading"
	end
	local cur = "Z" .. tostring(mg.CurrentZone or 1)
	local good, done, total = pcall(MC.GetZoneResearchProgress, mg.Skills, cur)
	return good and ("%s research %d/%d"):format(cur, done, total) or cur
end

local nextStrip = 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	if pending.now then
		nowNote, pending.now = pending.now, nil
	end
	local now = os.clock()
	if now < nextStrip then
		return
	end
	nextStrip = now + 0.5
	local d = mine()
	pcall(Window.SetStatus, Window, { -- ponytail: thrown "lacking capability Plugin" when loaded through the bridge; silence, not fix
		{ "Cash", d and fmt(d.Money) or "-" },
		{ "Zone", zoneStatus() },
		{ "Sold", stats.sold },
		{ "Picks", stats.picks },
		{ "Upgrades", stats.ups },
		{ "Research", stats.skills },
		{ "Muts", stats.muts },
		{ "Promos", stats.promos },
		{ "Now", nowNote },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("MyAnimeMine", {})

local VirtualUser = game:GetService("VirtualUser")
table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

-- close ----------------------------------------------------------------------
local function stopAll()
	running = false
	for name in pairs(gens) do
		gens[name] += 1 -- every loop sees its generation change and ends
	end
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().animeMineStop = nil
end)

getgenv().animeMineStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().animeMineStop = nil
end

log("ready -- nothing runs until you switch a toggle on")
