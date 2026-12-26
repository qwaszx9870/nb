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

--[[ +1 TNT Mining -- blow up the best ore in the mine, train damage with no bomb in hand (101304595834078)

     MINE  : stand in a mine and flip it on. Every round it scores each block the game has
             in its local copy of the mine (MineStateService) by sell value per bomb it
             would take -- its own health over your Damage, plus the shaft down to it when
             it's buried -- and only counts ore it can reach on the TNT in hand, because a
             refill resets the mine and fills the shaft back in. Out of reach, it blasts the
             column above the ore open from the top; in reach, it goes to the nearest empty
             cell inside blast radius and drops only as many TNT as the block needs.
             Out of TNT it refills on the spot (no lobby trip). Drops are claimed by id right
             after each blast, so teleporting away doesn't leave them behind.
     TRAIN : 25 clicks a second, the server's whole allowance (a 25-token bucket refilling at
             25/s in PlayerSession.ApplyClicks), in one call. "Hold a bomb, not in a mine, no
             menu open" is only the client's click handler asking -- the server doesn't.
     SELL  : sells every non-favourited block on a timer, from wherever you are.

     Everything goes through the game's own client session (PlayerSession.GetClient()), so
     the prediction, the ignite-after-placement-ack and the explosion digest are the game's
     code, not a copy of it.

     RightControl rolls it up to a bare Zegion pill, RightAlt hides it outright.
     Stop: getgenv().tntMiningStop() ]]

-- config ---------------------------------------------------------------------
local FUSE_CAP = 4 -- max seconds to wait for a round of bombs to be gone. Fuse is 1s; raise on a laggy server.
local PICKUP = 0.25 -- seconds after the blast before claiming its drops. Raise if "drops claimed" lags what you break.
local LAYERS_PER_BOMB = 3 -- layers one blast clears (probe: fell 12 studs = 3 blocks). Lower if shafts run dry short of the ore.
local DIG_CANDIDATES = 60 -- best blocks per round that get a shaft costed
local CLAIM_TRIES = 3 -- rounds an unclaimed drop id is retried before it's given up on
local CLAIM_BATCH = 64 -- MineConfig.Collectible.PickupBatchSize; the server refuses bigger lists
local COLLECT_GRACE = 0.6 -- before a refill. The server's LeaveMine drops uncollected pickups; raise if blocks go missing.
local BENCH = 8 -- seconds a target sits out after a round that didn't hurt it (unreachable, stale mirror)
local EGG_SHARD_VALUE = 0 -- EggShard has no SellValue; give it one to make the miner chase shards
local STAND = 3 -- HumanoidRootPart height above the bomb (the probe's bomb at root - 3 worked)
local SETTLE = 0.1 -- plus 2x ping, after moving to a target. Raise if rounds keep benching good ore.
local TRAIN_BATCH = 25 -- the server bucket size; more is just refused
local TRAIN_GAP = 1 -- the bucket refills 25/s, so one batch a second is the cap
local SELL_GAP = 10
local REMOTE_TIMEOUT = 5 -- an InvokeServer with no answer would otherwise park a loop forever
local WATCHDOG = 20

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer
-- Stats:GetValue needs capability a loop thread loses after its first yield, so Heartbeat
-- (which runs as us) samples it and the loop reads the number.
local pingMs = 150
local pinger = game:GetService("RunService").Heartbeat:Connect(function()
	pcall(function()
		pingMs = game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue()
	end)
end)

if getgenv and getgenv().tntMiningStop then
	getgenv().tntMiningStop() -- re-running must not stack a second panel/loop
end

-- world ----------------------------------------------------------------------
local ClientAction = RS:WaitForChild("Logic"):WaitForChild("Network"):WaitForChild("Remotes"):WaitForChild("ClientAction")

local function need(path)
	local ok, mod = pcall(function()
		local node = RS
		for part in path:gmatch("[^.]+") do
			node = node:WaitForChild(part, 5)
		end
		return require(node)
	end)
	if not ok then
		warn("[tnt] couldn't require " .. path .. ": " .. tostring(mod))
	end
	return ok and mod or nil
end

local PlayerSession = need("Logic.Classes.PlayerSession")
local MineState = need("ClientLogic.Services.MineStateService")
local MineGenerator = need("Logic.Mines.MineGenerator")
local BlocksConfig = need("Logic.Configs.BlocksConfig") or {}

local function session()
	return PlayerSession and PlayerSession.GetClient()
end

local function root()
	local char = player.Character
	return char and char:FindFirstChild("HumanoidRootPart")
end

-- Raw invoke for ApplyClicks: the game's client method only exists behind its own click
-- handler's gates, and the server answers with the numbers we need anyway.
local function invoke(cmd, args)
	local done, result
	task.spawn(function()
		local ok, res = pcall(ClientAction.InvokeServer, ClientAction, { cmd, args })
		done, result = ok, res
	end)
	local deadline = os.clock() + REMOTE_TIMEOUT
	while done == nil and os.clock() < deadline do
		task.wait()
	end
	if done == nil then
		print("[tnt] " .. cmd .. " never answered -- carrying on")
	end
	return done and result or nil
end

local function pending(s)
	return next(s.ActiveBombs or {}) ~= nil
end

local function valueOf(block)
	if block.BlockType == "EggShard" then
		return EGG_SHARD_VALUE
	end
	local cfg = BlocksConfig[block.BlockType]
	return cfg and cfg.SellValue or 0
end

-- Grid Y counts DOWN from the surface (MineGrid.IsExposed treats GridY < 1 as open sky),
-- so Y = 0 is the air layer above the top and is a legal place to stand a bomb.
local function isAir(grid, x, y, z)
	return x >= 1 and x <= grid.GridSize.X and z >= 1 and z <= grid.GridSize.Z and y >= 0 and y <= grid.GridSize.Y and not grid:GetBlockAt(x, y, z)
end

local function cellPos(grid, x, y, z)
	return MineGenerator.GetBlockCFrame(grid.Area, grid.GridSize, grid.BlockSize, x, y, z, 0, 0, 0).Position
end

-- The best target this round and the air cells around it that can reach it, nearest first.
-- Every bomb lands full Damage on every block in radius (MineDamageEngine.predict), so a
-- block's cost in bombs is just its health over your damage.
local bench = setmetatable({}, { __mode = "k" })

local function pickTarget(s)
	local grid = MineState and MineState.IsLoaded() and MineState.GetGrid()
	if not (grid and MineGenerator) then
		return nil
	end
	local dmg = math.max(s.Damage or 1, 1)
	local now = os.clock()
	local ranked = {}
	for _, b in pairs(grid.Blocks) do
		if b.Alive and (bench[b] or 0) < now then
			ranked[#ranked + 1] = { b = b, score = valueOf(b) / math.ceil(b.Health / dmg) }
		end
	end
	table.sort(ranked, function(a, b)
		return a.score > b.score
	end)

	local bs = grid.BlockSize.X
	local radius = s:GetBombExplosionRadius(s.EquippedBomb, false) * bs
	local reach = math.max(1, math.floor(radius / bs))
	-- the air cells a bomb could sit in and still reach b, nearest first
	local function cellsFor(b)
		local at = cellPos(grid, b.GridX, b.GridY, b.GridZ)
		local cells = {}
		for dx = -reach, reach do
			for dy = -reach, reach do
				for dz = -reach, reach do
					local x, y, z = b.GridX + dx, b.GridY + dy, b.GridZ + dz
					if isAir(grid, x, y, z) then
						local p = cellPos(grid, x, y, z)
						-- the blast is centred on the bomb, which sits half a block below the cell centre
						local d = (p - Vector3.new(0, bs / 2, 0) - at).Magnitude
						if d < radius then
							cells[#cells + 1] = { pos = p, d = d }
						end
					end
				end
			end
		end
		table.sort(cells, function(p, q)
			return p.d < q.d
		end)
		return cells
	end

	-- Go for the best block in the whole mine, buried or not. Out of reach, blast
	-- the topmost block still standing in its column instead -- that one always has open
	-- sky above it -- and the shaft deepens until the goal is in reach. Grid Y counts down,
	-- so "topmost above the goal" is the smallest GridY below the goal's.
	--
	-- A refill resets the mine (every LeaveMine in the dump is followed by a MineResult that
	-- respawns blocks into the holes), so a shaft is only worth starting if it can be
	-- finished on the TNT in hand. Cost = the shaft + the ore itself, in bombs: one bomb
	-- clears about LAYERS_PER_BOMB layers, as deep as the toughest block in them allows, and
	-- the last `reach` layers above the ore don't need clearing at all. Re-planned every
	-- round, so the same goal stays on top as its shaft gets cheaper.
	local left = s.HeldBombs or 0
	local goal
	-- ponytail: only the top DIG_CANDIDATES by per-bomb score get a shaft costed; a column
	-- walk per block for the whole mine is ~80k grid lookups a round
	for i = 1, math.min(#ranked, DIG_CANDIDATES) do
		local b = ranked[i].b
		local cost, chunkMax, inChunk = math.ceil(b.Health / dmg), 0, 0
		for y = 1, b.GridY - reach - 1 do
			local above = grid:GetBlockAt(b.GridX, y, b.GridZ)
			if above and above.Alive then
				chunkMax = math.max(chunkMax, math.ceil(above.Health / dmg))
			end
			inChunk += 1
			if inChunk == LAYERS_PER_BOMB then
				cost, chunkMax, inChunk = cost + chunkMax, 0, 0
			end
		end
		cost += chunkMax
		local score = valueOf(b) / cost
		if cost <= left and (not goal or score > goal.score) then
			goal = { b = b, score = score }
		end
	end
	if goal then
		local b = goal.b
		local cells = cellsFor(b)
		if #cells > 0 then
			return b, cells, grid, goal.score, b
		end
		for y = 1, b.GridY - 1 do
			local above = grid:GetBlockAt(b.GridX, y, b.GridZ)
			if above and above.Alive then
				if (bench[above] or 0) < now then
					cells = cellsFor(above)
					if #cells > 0 then
						return above, cells, grid, goal.score, b
					end
				end
				break -- only the topmost one is open from above
			end
		end
		-- shaft blocked (benched): fall through to whatever is reachable right now
	end

	for _, r in ipairs(ranked) do
		local cells = cellsFor(r.b)
		if #cells > 0 then
			return r.b, cells, grid, r.score, r.b
		end
		-- buried: no air within reach yet, so try the next best (it opens up as we dig)
	end
	return nil
end

-- farm -----------------------------------------------------------------------
local miner = { on = false, gen = 0, mark = "", at = 0 }
local trainer = { on = false, gen = 0 }
local seller = { on = false, gen = 0 }
local status = { mine = "idle", train = "idle", sell = "idle" } -- drained into the panel on Heartbeat

local function step(name)
	miner.mark, miner.at = name, os.clock()
end

-- Ignite while the id is still "P<n>": the game then ignites + confirms on the placement ack
-- by itself. Waiting first is wrong -- the ack renames the bomb to its server id and the
-- "P<n>" lookup finds nothing (probe 1: place true, ignite false, bomb stuck 1/1 placed).
local function placeAt(s, positions, want)
	local placed = 0
	for _, pos in ipairs(positions) do
		if placed >= want or not s:CanPlaceBomb() then
			break
		end
		local r = s:PlaceBomb(CFrame.new(pos), nil, s.EquippedBomb)
		if r and r.Success then
			s:IgniteBomb(r.Id)
			placed += 1
		end
	end
	return placed
end

local function waitBlast(s, stand)
	local t = os.clock() + FUSE_CAP
	while pending(s) and os.clock() < t do
		local hrp = stand and root()
		if hrp then -- hold the spot: an air cell has nothing under it to stop you falling off
			hrp.CFrame = stand
			hrp.AssemblyLinearVelocity = Vector3.zero
		end
		task.wait()
	end
end

-- Drops by id instead of by standing next to them. The server's CollectBlocks has no range
-- check, only its PendingCollectibles list (PlayerSession.lua:1890), and a drop's id is the
-- dead block's CollectibleId ("Forest:6_1_11" in the dump). So every dead block in the
-- mirror gets claimed once we've blown it, while the loop is already off to the next target.
-- An id the server didn't hand back (not registered yet, or the game's own pickup got it
-- first) is retried a couple of times, then dropped.
local claim = { grid = nil, tries = {}, inflight = 0 }
local claimStats = { got = 0 }
local HotbarEngine = need("ClientLogic.Engines.HotbarEngine")

local function claimDrops(s)
	local grid = MineState and MineState.IsLoaded() and MineState.GetGrid()
	if not grid then
		return
	end
	if claim.grid ~= grid then -- a refill/regeneration swaps the grid; old ids are dead
		claim.grid, claim.tries = grid, {}
	end
	local ids = {}
	for _, b in pairs(grid.Blocks) do
		local id = not b.Alive and b.CollectibleId
		if id and claim.tries[id] ~= true and (claim.tries[id] or 0) < CLAIM_TRIES then
			claim.tries[id] = (claim.tries[id] or 0) + 1
			ids[#ids + 1] = id
		end
	end
	local limit = HotbarEngine and select(2, pcall(HotbarEngine.GetBlockSlotLimit)) or 4
	for i = 1, #ids, CLAIM_BATCH do
		local batch = table.move(ids, i, math.min(i + CLAIM_BATCH - 1, #ids), 1, {})
		claim.inflight += 1
		task.spawn(function()
			local ok, r = pcall(s.CollectBlocks, s, batch, false, tonumber(limit) or 4)
			for _, id in ipairs(ok and type(r) == "table" and r.CollectedIds or {}) do
				claim.tries[id] = true
				claimStats.got += 1
			end
			claim.inflight -= 1
		end)
	end
end

local function mineOnce(s, tally)
	local hrp = root()
	if not hrp then
		step("waiting for character")
		task.wait(1)
		return
	end
	if s.HeldBombs <= 0 and not pending(s) then
		step("refill")
		task.wait(COLLECT_GRACE)
		claimDrops(s) -- the server's LeaveMine clears every pickup not yet claimed
		local c = os.clock() + REMOTE_TIMEOUT
		while claim.inflight > 0 and os.clock() < c do
			task.wait()
		end
		s:LeaveMine() -- client method: refills the session too, a raw invoke left it at 0
		local t = os.clock() + REMOTE_TIMEOUT
		while s._LeaveMinePending and os.clock() < t do
			task.wait()
		end
		return
	end
	if pending(s) then
		step("old bomb still out")
		waitBlast(s)
		return
	end

	step("pick target")
	local target, cells, grid, score, goal = pickTarget(s)
	local positions, stand
	if target then
		local half = Vector3.new(0, grid.BlockSize.Y / 2, 0)
		positions = {}
		for _, c in ipairs(cells) do
			positions[#positions + 1] = c.pos - half -- floor of the cell
		end
		stand = CFrame.new(positions[1] + Vector3.new(0, STAND, 0))
		hrp.CFrame = stand
		hrp.AssemblyLinearVelocity = Vector3.zero
		-- the server's CanPlaceBomb checks where IT thinks you are; placing first is a refusal
		task.wait(SETTLE + pingMs * 2 / 1000)
		hrp.CFrame = stand
	elseif s:GetMineAreaName() then
		positions = { hrp.Position - Vector3.new(0, STAND, 0) } -- no mirror loaded: dig at feet
	else
		status.mine = "walk into a mine first"
		task.wait(1)
		return
	end

	step("place" .. (target and (" " .. target.BlockType) or ""))
	local hpBefore = target and target.Health
	-- every bomb in radius lands full Damage on the target, so more than it takes to kill it
	-- is TNT the next target doesn't get (and a refill resets the mine)
	local want = target and math.ceil(target.Health / math.max(s.Damage or 1, 1)) or 1
	if placeAt(s, positions, want) == 0 then
		if target then
			bench[target] = os.clock() + BENCH
		end
		task.wait(0.2) -- refused; don't spin
		return
	end
	step("fuse")
	waitBlast(s, stand)
	task.wait(PICKUP)
	claimDrops(s)

	tally.bombs += 1
	if target then
		if target.Alive and target.Health >= hpBefore then
			bench[target] = os.clock() + BENCH -- the blast never reached it
		elseif not target.Alive then
			tally.ores[target.BlockType] = (tally.ores[target.BlockType] or 0) + 1
		end
	end
	local aim = not target and "feet"
		or goal ~= target and ("shaft to %s (%d deep)"):format(goal.BlockType, goal.GridY)
		or ("%s (%.0f/bomb)"):format(target.BlockType, score or 0)
	status.mine = ("%d rounds | %d drops claimed | %s | %d/%d TNT"):format(tally.bombs, claimStats.got, aim, s.HeldBombs, s.MaxHeldBombs)
end

local function setMining(on)
	miner.on = on
	if not on then
		status.mine = "stopped"
		return
	end
	local s = session()
	if not (s and s:GetMineAreaName()) then
		status.mine = "walk into a mine first, then turn this on"
		miner.on = false
		return
	end
	miner.gen += 1
	local mine = miner.gen
	task.spawn(function()
		local tally = { bombs = 0, ores = {} }
		while miner.on and miner.gen == mine do
			local ok, err = pcall(mineOnce, s, tally)
			if not ok then
				warn("[tnt] mine:", err)
				task.wait(1)
			end
		end
	end)
	-- separate thread: a parked mine loop can't report that it's parked
	task.spawn(function()
		while miner.on and miner.gen == mine do
			task.wait(5)
			local idle = os.clock() - miner.at
			if miner.at > 0 and idle > WATCHDOG then
				warn(("[tnt] stuck %ds at: %s"):format(idle, miner.mark))
			end
		end
	end)
end

local function setTraining(on)
	trainer.on = on
	if not on then
		status.train = "stopped"
		return
	end
	trainer.gen += 1
	local mine = trainer.gen
	task.spawn(function()
		local gained = 0
		while trainer.on and trainer.gen == mine do
			local r = invoke("ApplyClicks", { TRAIN_BATCH })
			if type(r) == "table" and r.Success then
				gained += r.DamageGained or 0
				-- the same {Damage, Level} shape PlayerDataUpdated carries, so the HUD keeps up
				local s = session()
				if s then
					pcall(s.ApplyDataUpdate, s, { Damage = r.Damage, Level = r.Level })
				end
				status.train = ("+%d damage (%d/s)"):format(gained, (r.AcceptedClicks or 0) * (r.DamagePerClick or 0))
			elseif type(r) == "table" then
				status.train = "refused -- standing on a training plot?"
			end
			task.wait(TRAIN_GAP)
		end
	end)
end

local function setSelling(on)
	seller.on = on
	if not on then
		status.sell = "stopped"
		return
	end
	seller.gen += 1
	local mine = seller.gen
	task.spawn(function()
		local earned = 0
		while seller.on and seller.gen == mine do
			local s = session()
			local ok, r = pcall(function()
				return s and s:SellBlocks()
			end)
			if ok and type(r) == "table" and r.Success then
				earned += r.Payout or 0
				status.sell = ("sold for $%d total"):format(earned)
			end
			-- ponytail: selling away from the stand is unprobed; if "sold" never moves while
			-- the bag fills, the server wants you at Map.Lobby.SellStand
			task.wait(SELL_GAP)
		end
	end)
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()

local Window = panel({ game = "+1 TNT Mining", folder = "TNTMining", size = UDim2.fromOffset(440, 360) })
if not Window then
	return -- panel.lua already said why
end

local Tab = Window:Tab({ Title = "主功能", Icon = "solar:home-2-bold" })
local sec = Tab:Section({ Title = "刷取", Icon = "solar:bolt-circle-bold", Box = true, BoxBorder = true, Opened = true })

sec:Toggle({ Title = "自动挖矿", Desc = "Best ore first. Stand in a mine, then turn on", Value = false, Callback = setMining })
sec:Toggle({ Title = "自动训练", Desc = "25 clicks/s, no TNT in hand", Value = false, Callback = setTraining })
sec:Toggle({ Title = "自动出售", Desc = ("Every %ds, favourites kept"):format(SELL_GAP), Value = false, Callback = setSelling })

local line = sec:Paragraph({ Title = "状态", Desc = "idle" })
-- loop threads lose the capability the panel needs after a yield; Heartbeat runs as us
local shown = ""
local drain = game:GetService("RunService").Heartbeat:Connect(function()
	local text = ("mine: %s\ntrain: %s\nsell: %s"):format(status.mine, status.train, status.sell)
	if text ~= shown then
		shown = text
		pcall(line.SetDesc, line, text)
	end
end)

-- close ----------------------------------------------------------------------
local function stopAll()
	miner.on, trainer.on, seller.on = false, false, false
	drain:Disconnect()
	pinger:Disconnect()
end

Window:OnDestroy(function()
	stopAll()
	getgenv().tntMiningStop = nil
end)

getgenv().tntMiningStop = function()
	stopAll()
	pcall(function()
		Window:Destroy()
	end)
	getgenv().tntMiningStop = nil
end
