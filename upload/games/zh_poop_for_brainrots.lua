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

--[[ Poop for Brainrots -- Poop for a Brainrot (87810710637189)

     POOP     : the charge bar and the flight are client visuals. The server only ever
                sees BeginKick, SubmitKickAlpha(alpha), ClaimKickReward(id) and
                ReturnFromKick, so this fires those and skips the animation.
                Two things the server does still check, and both cost a move:
                  * the claim is distance-checked against where the poop landed, so
                    the cycle teleports to the node's landingPosition first. That
                    teleport is fine -- the game's own landing handler does it too.
                  * OUTSIDE a kick session it speed-checks you, so the leg from the
                    base spawn back to the throw zone is walked, not teleported.
                    That walk is the slow part of a cycle, about five seconds.
     POWER    : the alpha the charge bar would have been at. It is a plain 0-1 number
                the client picks, the server just clamps it, and higher is always
                farther, so 1 is the perfect kick every time. Left as a box because
                it is the one number worth arguing with.
     BEST     : you cannot pick WHICH brainrots get rolled -- the server rolls 15-20 of
                them from a luck band set by the landing distance before the client
                hears about any of it. What you can do is take the best one out of that
                roll, which is what this does: rarity first, income second. Distance is
                the only lever on the roll itself, and it is fat x alpha, so the fat
                loops below are the real "get better brainrots" switch.
     CLAIMS   : one per kick, three with the VIP pass. The panel claims that many, best
                first, then Returns without waiting for the poop to land.
     FRENZY   : the x2 circle spawns client-side and reports back how much of its 2s
                window was left. Claiming at 1 is a perfect hit, and ten of them opens
                a x2 fat frenzy. Needs food equipped -- that is what FOOD is for.
     FOOD     : buys every food it can afford, worst to best (the server refuses the
                ones you cannot), then holds the best you own, which is what eating is.
                Note EquipFood(key) does NOT do that on its own -- it writes the
                `foodEquipped` player-data key, which is only which food is SELECTED in
                the shop. Eating means the food Tool being on your character, since
                Tool.lua:93 is the one place equippedItemType is set and it reads it off
                that Tool. So food is held through the same AddToolToBackpack +
                EquipTool path the placer uses for brainrots.
                Anything that puts something else in your hands therefore stops the
                eating -- a claimed kick reward does, and so does placing one -- so both
                of those re-hold the food before they finish.
                The chewing animation is stopped as it replays: it is a local visual
                that reports nothing back, so losing it costs no fat.
     COINS    : claimed at the crater BEFORE the brainrot -- taking the last claim ends
                the session and sends you home, which leaves nothing for a coin claim
                to land in.
     PLACE    : what the paid Equip Best pad does, without paying for it. That pad is
                the `equipBest` dev product, but the free path is the one the game hands
                you anyway: hold a brainrot, stand on a slot, press E. Both PlacePrompt
                and SwapPrompt are server-handled, so fireproximityprompt is the whole
                trick. Best spare into the first empty slot, and it stops there: it will
                not displace anything already placed. Deciding a swap needs the income/s
                of the brainrot on the slot, and the client is never told it -- the only
                number a slot wears is unclaimed cash, not a rate. Anything you have
                LOCKED is left alone either way.
     SELL     : the backlog valve, since a kick farm fills the plot in about a minute
                and then PLACE just sits at "plot full". Sells spare brainrots earning
                less than the "Sell under" box, worst first, through the stand's
                per-item prompt. Blank or 0 sells nothing -- the safe default for
                something destructive is off, so it does nothing until you type a number.
                Locked items are never touched, and neither is anything on the plot.
                Note the stand also carries a ProximityPromptSellInventory that would
                empty the backlog in one press. Nothing in the client touches it, so
                there is no evidence either way about whether it respects locks, and
                that is the wrong thing to guess about. One at a time is auditable.
     PLOT     : ClaimEarnings and UpgradeBrainrot over all ten slots by name, plus the
                base and speed upgrades, all as remotes -- nothing here needs you to be
                standing anywhere.

     No row in this panel can open a Robux prompt, and that took some care: PickupAllCash
     and EquipBest are a gamepass and a dev product that the SERVER turns into a purchase
     prompt when you don't own them, and UpgradeSpeed, Rebirth and ClaimOfflineEarnings
     each take an optional second argument that is the paid route. If you add a call
     here, check Info/Store/GamepassesInfo and MiscellaneousDevProductsInfo first.
     REWARDS  : quests, dailies and playtime claims, brute-forced over their index
                ranges. The server refuses the ones that are not ready.

     Executor only: the panel is WindUI, fetched with HttpGet, which Studio blocks.
     RightControl rolls it up to a bare Zegion pill and back; RightAlt hides it outright.
     Stop: getgenv().poopRotsStop() ]]

-- config ---------------------------------------------------------------------
local POWER = 1 -- SubmitKickAlpha. 0-1, >0.9 is a "perfect", 1 is the longest kick
local POLL = 0.05 -- seconds between node re-reads while waiting on the server
local STEP_TIMEOUT = 4 -- seconds waiting for a kick to change state before giving up
local SETTLE = 4 -- ping multiplier after a teleport; raise if the claim keeps missing
local WALK_TIMEOUT = 12 -- seconds walking back to the throw zone before giving up and
-- teleporting anyway. The walk is there because the server speed-checks you outside a
-- kick session -- "You're going too fast" is that check, not a rate limit
local ARRIVE = 8 -- studs from the throw zone that count as arrived
local KICK_EVERY = 0.1 -- pause between kick cycles; the cycle is already round-trip bound
local FRENZY_EVERY = 0.25 -- seconds between x2 circle claims. The real game respawns a
-- circle the instant you hit one, so the ceiling here is reaction time, not a cooldown
local FOOD_EVERY = 10 -- seconds between food buy/equip passes; each pass spends cash
local EAT_EVERY = 0.5 -- seconds between eating-animation stops; the game replays the
-- track on every equip and on any fat change big enough to reweight it
local PLACE_EVERY = 2 -- seconds between placements. One brainrot per pass, so ten empty
-- slots take about twenty seconds plus the walking
local SELL_EVERY = 3 -- seconds between sell batches. The stand does not move, so one
-- walk covers the whole batch and this is really just the gap between batches
local COLLECT_EVERY = 5 -- seconds between plot earnings sweeps
local UPGRADE_EVERY = 1 -- seconds between brainrot upgrade rounds; server refuses when broke
local SPEND_EVERY = 5 -- seconds between base/speed upgrade attempts; these drain cash
local REWARDS_EVERY = 30 -- seconds between reward claim sweeps; nothing here is urgent
local REBIRTH_EVERY = 10 -- seconds between rebirth attempts
local HOTBAR_SLOTS = 9 -- Configs/HotbarConfigs.HOTBAR_SLOTS, copied because it is one number
local KEY_TOGGLE = Enum.KeyCode.RightControl

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer
local ping = game:GetService("Stats").Network.ServerStatsItem["Data Ping"]
local uid = tostring(player.UserId)

if getgenv and getgenv().poopRotsStop then
	getgenv().poopRotsStop() -- re-running must not stack a second panel/loop
end

-- Knit, vendored under _Index. Quoted rather than indexed because of the @ in the name.
local Services = ReplicatedStorage
	:WaitForChild("Packages")
	:WaitForChild("_Index")
	:WaitForChild("sleitnick_knit@1.7.0")
	:WaitForChild("knit")
	:WaitForChild("Services")
local GameRF = Services:WaitForChild("Game"):WaitForChild("RF")
local RewardRF = Services:WaitForChild("Reward"):WaitForChild("RF")

-- The game's own tables. Requiring beats copying: the brainrot list is hundreds of
-- entries, the rarity order is the thing every ranking here leans on, and BigNum is
-- the only way to compare two incomes that are both past 2^53.
-- ponytail: one pcall around the lot. If any of it moves the ranking degrades to
-- "first reward the roll happened to hand back", which is still a working farm.
local Nodes, PlayerData, BigNum, Rarities, Brainrots, LuckyBlocks, Foods, Poops, BrainrotConfigs
pcall(function()
	local Source = ReplicatedStorage:WaitForChild("Source")
	local Engine = Source.PlaywooEngine
	Nodes = require(Engine.BaseHandlers.ReplicatedNodeHandler)
	PlayerData = require(Engine.BaseHandlers.PlayerDataHandler)
	BigNum = require(Engine.Utils.BigNum)
	Rarities = require(Source.Info.RaritiesInfo)
	Brainrots = require(Source.Info.BrainrotsInfo)
	LuckyBlocks = require(Source.Info.LuckyBlocksInfo)
	Foods = require(Source.Info.FoodsInfo)
	Poops = require(Source.Info.PoopsInfo)
	BrainrotConfigs = require(Source.Configs.BrainrotConfigs)
end)
if not Nodes then
	warn("[PoopRots] could not require ReplicatedStorage.Source -- reward ranking is off")
end

local say = function() end -- replaced by the panel below

-- The server rejecting you (broke, not ready, wrong state) is the normal case in every
-- loop here, so a failed call is data, not a reason to stop. Only a thrown error is
-- worth the console.
local function invoke(rf, ...)
	if not rf then
		return nil
	end
	local ok, res = pcall(rf.InvokeServer, rf, ...)
	if not ok then
		warn("[PoopRots]", rf.Name, res)
		return nil
	end
	return res
end

local function pathValue(...)
	if not PlayerData then
		return nil
	end
	local ok, v = pcall(PlayerData.GetPathValue, { ... })
	return ok and v or nil
end

-- world ----------------------------------------------------------------------
local function hrp()
	local char = player.Character or player.CharacterAdded:Wait()
	return char:WaitForChild("HumanoidRootPart", 10)
end

local function humanoid()
	local char = player.Character
	return char and char:FindFirstChildOfClass("Humanoid")
end

-- Teleport is instant client-side; the server needs a round trip or two before it
-- agrees you moved, and both the kick's throw-zone check and its claim distance check
-- read that position. Streaming leaves you paused with nothing loaded, so wait it out.
local function tp(pos)
	local root = hrp()
	if not root then
		return false
	end
	root.CFrame = typeof(pos) == "Vector3" and CFrame.new(pos) or pos
	task.wait((ping:GetValue() * SETTLE) / 1000)
	while player.GameplayPaused do
		task.wait(POLL)
	end
	return true
end

-- Outside a kick session the server runs a movement speed check, so the leg from the
-- base spawn back to the throw zone has to be walked -- roughly 110 studs, five
-- seconds. Inside a session it does not: the game's own landing handler pivots your
-- character straight to the crater, which is why the claim teleport below is a
-- teleport. ponytail: falls back to a teleport on timeout rather than stalling the
-- farm, so a walk blocked by geometry shows up as the speed warning and not silence.
local function walkTo(pos)
	local hum, root = humanoid(), hrp()
	if not (hum and root) then
		return false
	end
	local t0 = os.clock()
	while os.clock() - t0 < WALK_TIMEOUT do
		if (root.Position - pos).Magnitude < ARRIVE then
			return true
		end
		hum:MoveTo(pos)
		hum.MoveToFinished:Wait() -- times out on its own after 8s of no progress
	end
	if (root.Position - pos).Magnitude < ARRIVE then
		return true
	end
	say("walk back timed out -- teleporting, expect a speed warning")
	return tp(pos)
end

-- Equipping is the Tool/Backpack system, not a remote of its own: AddToolToBackpack
-- makes the Tool, Humanoid:EquipTool puts it in your hands. Straight out of
-- GameModules/Tool.lua's own Equip, minus requiring that stateful singleton.
--
-- With one addition it does not have. Tool:Equip has exactly one caller in the whole
-- game (Hotbar.lua's slot select) and it is only ever handed a HOTBAR entry, so the
-- server has never been asked to build a Tool for a loose backpack item and may well
-- refuse to. If no Tool appears, stage the item into a free hotbar slot with
-- SwapStorage and ask again. Returns (ok, reason) so the caller can say which step lost.
-- Poll a predicate until it returns something truthy. Declared here rather than down
-- with the other helpers because equipItem below is its first caller: a `local function`
-- used above its own declaration resolves as a global, which is nil at runtime, and the
-- pcall in withCharacter turns that into a warn instead of a stack.
local function waitFor(pred, timeout)
	local t0 = os.clock()
	repeat
		local v = pred()
		if v then
			return v
		end
		task.wait(POLL)
	until os.clock() - t0 > timeout
	return nil
end

local function equipItem(id)
	local hum = humanoid()
	if not hum then
		return false, "no humanoid"
	end
	if player:GetAttribute("equippedItemId") == id then
		return true
	end
	hum:UnequipTools()
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not backpack then
		return false, "no Backpack"
	end

	local function toolFor()
		return backpack:FindFirstChild(id)
	end

	local tool = toolFor()
	if not tool then
		invoke(GameRF.AddToolToBackpack, { id = id })
		tool = waitFor(toolFor, STEP_TIMEOUT)
	end

	if not tool then
		local hotbar = pathValue("hotbar") or {}
		local free
		for i = 1, HOTBAR_SLOTS do
			if not hotbar["hotbar" .. i] then
				free = "hotbar" .. i
				break
			end
		end
		if not free then
			return false, "no Tool and no free hotbar slot to stage it in"
		end
		-- SwapStorage fills in the destination's current occupant itself, so naming the
		-- key is enough; a free slot means nothing comes back the other way.
		invoke(GameRF.SwapStorage, { location = "backpack", itemId = id }, { location = "hotbar", key = free })
		invoke(GameRF.AddToolToBackpack, { id = id })
		tool = waitFor(toolFor, STEP_TIMEOUT)
	end
	if not tool then
		return false, "AddToolToBackpack never produced a Tool"
	end

	hum:EquipTool(tool)
	if waitFor(function()
		return player:GetAttribute("equippedItemId") == id
	end, STEP_TIMEOUT) then
		return true
	end
	return false, "EquipTool didn't stick"
end

-- Everything on your plot hangs off the base number the server teleported you to, so
-- nothing below hardcodes a coordinate: the same code works on all eight bases.
local function playArea()
	local n = player:GetAttribute("baseNumberTeleportedTo") or player:GetAttribute("baseNumber")
	if not n then
		return nil
	end
	local map = workspace:FindFirstChild("Map")
	local bases = map and map:FindFirstChild("PlayerBases")
	local base = bases and bases:FindFirstChild(tostring(n))
	return base and base:FindFirstChild("PlayArea")
end

local function throwZone()
	local area = playArea()
	local triggers = area and area:FindFirstChild("AreaTriggers")
	return triggers and triggers:FindFirstChild("ThrowZone")
end

-- Slot models. Their own names ("1".."10") are exactly what ClaimEarnings and
-- UpgradeBrainrot want, and the models carry the hasBrainrot attribute and the place /
-- swap prompts the placer needs, so one scan serves all three.
-- ponytail: Base.BrainrotSlots only, which is what the game's own PlayerBase binds
-- (_SetBase watches Base for a child named BrainrotSlots and nothing else). The
-- Base.Floors.FloorN.BrainrotSlots folders sit empty on a live base; if a floor unlock
-- ever starts filling them, scan those too -- but note the names repeat per floor, so
-- the slot id stops being unique at that point.
local function slotModels()
	local area = playArea()
	local base = area and area:FindFirstChild("Base")
	local folder = base and base:FindFirstChild("BrainrotSlots")
	return folder and folder:GetChildren() or {}
end

-- ranking --------------------------------------------------------------------
-- Rarity first: it is the axis the kick's luck roll actually moves, and a Divine at
-- level 1 beats a maxed Legendary. Income breaks the tie, and it already folds in
-- tier and level so nothing else needs comparing.
local function betterThan(a, b)
	if a.rarity ~= b.rarity then
		return a.rarity > b.rarity
	end
	return a.rps > b.rps
end
assert(betterThan({ rarity = 9, rps = 0 }, { rarity = 8, rps = 1e9 }), "rarity outranks income")
assert(betterThan({ rarity = 5, rps = 2 }, { rarity = 5, rps = 1 }), "income breaks a rarity tie")
assert(not betterThan({ rarity = 5, rps = 1 }, { rarity = 5, rps = 1 }), "a tie is not better")

-- A rolled reward is {type, key, tier, level, revenuePerSecond}. Lucky blocks have no
-- income, so they rank on rarity alone and lose every tie to a brainrot of the same
-- rarity -- which is the right call, since the block still has to be opened.
local function grade(reward)
	local info
	if reward.type == "brainrot" then
		info = Brainrots and Brainrots.byKey[reward.key]
	else
		info = LuckyBlocks and LuckyBlocks.byKey[reward.key]
	end
	local rarity = 0
	if info and Rarities then
		rarity = Rarities.rarityIndexByKey[info.rarity] or 0
	end
	local rps = 0
	if BigNum and reward.revenuePerSecond then
		local ok, n = pcall(BigNum.ToNumber, reward.revenuePerSecond)
		rps = ok and n or 0
	end
	return { rarity = rarity, rps = rps }
end

local function label(reward)
	local info = reward.type == "brainrot" and Brainrots and Brainrots.byKey[reward.key]
		or LuckyBlocks and LuckyBlocks.byKey[reward.key]
	local name = info and info.name or reward.key or "?"
	if reward.type == "brainrot" and reward.level then
		return ("%s Lv.%d"):format(name, reward.level)
	end
	return name
end

-- kick -----------------------------------------------------------------------
-- The whole session lives in one replicated node keyed by user id. status walks
-- aiming -> claiming -> ended, and the rewards land on it the moment the server has
-- rolled them, which is well before the client finishes animating the flight.
local function kickEntry()
	local all = Nodes and Nodes.Get("footballKicks")
	return type(all) == "table" and all[uid] or nil
end

local power = POWER
local grabCoins = false
local keepFood = false
local selling = false
local sellFloor = 0 -- income/s under which a spare gets sold. 0 = sell nothing, and it
-- stays 0 until you type a number, because the safe default for "destroy things" is off
local sellFloorText = "0"
local refood = function() end -- filled in by the fat section below; kickOnce is first

-- Mutation coins scatter around the crater on their own node, one entry per coin id,
-- so they only claim while you're standing there -- hence a flag the kick cycle reads
-- rather than a loop of its own.
--
-- Where the coins physically ARE is client-side randomness (GameModules/MutationCoins
-- rolls the scatter with its own Random on the landing signal), so the server has no
-- per-coin position to distance-check you against -- standing on the landing point is
-- as close as it can ask for. Returns how many ids the node HELD, not how many the
-- server accepted -- ClaimMutationCoin answers with nothing, so there is no confirming
-- it. That still separates "no coins rolled this kick" from "coins rolled and none of
-- them landed", which are the two things worth telling apart in the status line.
local function coinsOnce()
	local coins = Nodes and Nodes.Get("mutationCoins[" .. uid .. "]")
	if type(coins) ~= "table" then
		return 0
	end
	local seen = 0
	for id in pairs(coins) do
		invoke(GameRF.ClaimMutationCoin, id)
		seen += 1
	end
	return seen
end

local function kickOnce()
	local zone = throwZone()
	if not zone then
		say("no throw zone -- are you at your own base?")
		return false
	end

	-- isInThrowZone is the client's own AreaTrigger flag: the world telling us we're
	-- standing in the right place, rather than a distance guess against a trigger
	-- volume. It also means a cycle that never left skips the walk entirely.
	if not player:GetAttribute("isInThrowZone") then
		if not walkTo(zone.Position) then
			say("couldn't reach the throw zone")
			return false
		end
	end

	invoke(GameRF.BeginKick)
	-- Waiting for "aiming" rather than sleeping a fixed amount: an alpha submitted
	-- against a session the server has not opened yet is silently dropped, and that
	-- reads as "the farm does nothing" with no error anywhere.
	if
		not waitFor(function()
			local e = kickEntry()
			return e and e.status == "aiming"
		end, STEP_TIMEOUT)
	then
		invoke(GameRF.CancelKick)
		say("kick never started -- not in the throw zone?")
		return false
	end

	invoke(GameRF.SubmitKickAlpha, math.clamp(tonumber(power) or POWER, 0, 1))

	local entry = waitFor(function()
		local e = kickEntry()
		if e and e.status == "claiming" and type(e.rewards) == "table" and next(e.rewards) then
			return e
		end
		return nil
	end, STEP_TIMEOUT)
	if not entry then
		invoke(GameRF.ReturnFromKick)
		say("no rewards rolled")
		return false
	end

	-- The claim is distance-checked against where the poop landed -- "You are too far
	-- from the claim area" is that check, and it's the one thing skipping the flight
	-- costs you. The node carries the authoritative landing position, so go stand on
	-- it. Same +3 Y the game's own landing handler uses, so you don't land inside the
	-- floor. Mutation coins scatter around the same point, which is why they get
	-- collected here rather than on a loop of their own.
	local landing = entry.landingPosition
	if typeof(landing) == "Vector3" then
		tp(landing + Vector3.new(0, 3, 0))
	end

	-- Coins BEFORE the brainrot, on purpose. Taking the last claim (claimsLeft hits 0)
	-- appears to end the session server-side and send you home, and a coin claim after
	-- that has nothing to land in. Costs nothing to do it in this order either way.
	local coins = grabCoins and coinsOnce() or 0

	local picks = {}
	for id, reward in pairs(entry.rewards) do
		local g = grade(reward)
		g.id, g.reward = id, reward
		table.insert(picks, g)
	end
	table.sort(picks, betterThan)

	-- claimsLeft is 1 without the VIP pass and 3 with it, and it does not roll over.
	local left = tonumber(entry.claimsLeft) or 1
	local taken = {}
	for i = 1, math.min(left, #picks) do
		if invoke(GameRF.ClaimKickReward, picks[i].id) then
			table.insert(taken, label(picks[i].reward))
		end
	end

	-- ReturnFromKick is what teleports you home, and it is a server teleport, so it
	-- never trips the speed check the way walking yourself back out would.
	invoke(GameRF.ReturnFromKick)

	-- Do this every cycle rather than leaving it to the 10s food pass: the brainrot is
	-- in your hands the whole time in between, and that is time not spent eating.
	if keepFood then
		refood()
	end

	local coinNote = coins > 0 and (" +%d coins"):format(coins) or ""
	if #taken > 0 then
		say(("took %s -- best of %d%s"):format(table.concat(taken, ", "), #picks, coinNote))
		return true
	end
	say(("claimed nothing out of %d rolled%s"):format(#picks, coinNote))
	return false
end

-- fat ------------------------------------------------------------------------
-- Alpha 1 is a circle hit with its whole 2s window still on the clock, which is the
-- most progress a claim can be worth. Ten of them opens the x2 frenzy.
local function frenzyOnce()
	invoke(GameRF.ClaimX2FatCircle, 1)
end

-- Buy worst-to-best so a pass that can only afford the cheap upgrade still takes it,
-- then equip the best owned. PurchaseFood on something you cannot afford is a no-op
-- server-side, which is cheaper than reading the cash balance and comparing BigNums.
local function bestFood()
	if not Foods then
		return nil
	end
	local owned = pathValue("ownedFoods") or {}
	local best
	for _, key in ipairs(Foods.keys) do
		if owned[key] or (Foods.byKey[key] and Foods.byKey[key].isDefault) then
			best = key -- keys are listed worst-first, so the last match is the best
		end
	end
	return best
end

-- Food is an ordinary inventory item with an id, exactly like a brainrot, so it has to
-- be found by (type, key) before it can be held.
local function foodItemId(key)
	for id, item in pairs(pathValue("inventory") or {}) do
		if type(item) == "table" and item.type == "food" and item.key == key then
			return id
		end
	end
	return nil
end

-- EquipFood and "holding the food" are two different things, and getting that wrong is
-- what left this eating nothing. EquipFood(key) writes the `foodEquipped` player-data
-- key -- which food is SELECTED, the tick in the food shop. What the game means by
-- eating is the food Tool being on your character: Tool.lua:93 is the only place
-- equippedItemType is ever set, and it sets it from that Tool appearing. So select it,
-- then actually equip it, same Tool path the placer uses for brainrots.
--
-- Assignment, not `local function`: kickOnce is defined above this and holds the
-- forward-declared upvalue.
refood = function()
	local key = bestFood()
	if not key then
		return false
	end
	invoke(GameRF.EquipFood, key) -- selects it, and is what creates the item if you just bought it
	local id = foodItemId(key)
	if not id then
		say("no food item to hold -- buy one first")
		return false
	end
	if equipItem(id) then
		return true
	end
	say("couldn't get the food back into your hands")
	return false
end

local function foodOnce()
	if not Foods then
		return
	end
	for _, key in ipairs(Foods.keys) do
		invoke(GameRF.PurchaseFood, key)
	end
	refood()
end

-- Equipped food ticks fat server-side on a timer; the chewing loop is pure client
-- visual (GameModules/Tool/Food.lua plays two blended tracks and reports nothing back),
-- so stopping the tracks costs the wobble and nothing else. Ids copied out of
-- Configs/FoodConfigs -- if an update changes them the animation just comes back.
-- Has to be a loop: the game replays both tracks on every equip and whenever your fat
-- moves far enough to reweight the fat/skinny blend.
local EAT_ANIMS = {
	["rbxassetid://74122692525028"] = true, -- EATING_ANIMATION
	["rbxassetid://100092424073993"] = true, -- EATING_ANIMATION_SKINNY
}

local function stopEatAnimation()
	local hum = humanoid()
	local animator = hum and hum:FindFirstChildOfClass("Animator")
	if not animator then
		return
	end
	for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
		if EAT_ANIMS[track.Animation.AnimationId] then
			track:Stop(0)
		end
	end
end

-- Poops are a flat luck bonus on the roll (+30/60/90%), gamepass-gated, so this is
-- an equip and never a purchase.
local function equipBestPoop()
	if not Poops then
		say("poop list unavailable")
		return
	end
	local owned = pathValue("ownedPoops") or {}
	local passes = pathValue("gamepasses") or {}
	local best, bestBoost
	for _, key in ipairs(Poops.keys) do
		if owned[key] or passes[key] or Poops.byKey[key].isDefault then
			local boost = Poops.byKey[key].luckBoostPercent or 0
			if not bestBoost or boost > bestBoost then
				best, bestBoost = key, boost
			end
		end
	end
	if best then
		invoke(GameRF.EquipPoop, best)
		say(("equipped %s (+%d%% luck)"):format(Poops.byKey[best].name, bestBoost))
	end
end

-- place ----------------------------------------------------------------------
-- What the paid EquipBest pad does, done with the prompts instead. The pad is the
-- `equipBest` dev product; the free path is the one the game gives you by hand --
-- hold a brainrot, stand on a slot, press E -- and both PlacePrompt and SwapPrompt are
-- server-handled, so fireproximityprompt is the whole mechanism.

-- The revenue label the slot wears, e.g. "$11.3k" or "$42.93 M/s", sometimes wrapped in
-- the <font> tags CashConfigs.GetText adds. Split only -- the suffix maths is BigNum's.
local function splitCash(text)
	if type(text) ~= "string" then
		return nil
	end
	local body = text:gsub("<[^>]->", ""):gsub(",", "")
	local num, suffix = body:match("(%d+%.?%d*)%s*(%a*)")
	if not num then
		return nil
	end
	-- BigNum's table is "K" "M" "B" "T" "Qa" "Qi" ... "Nod" -- first letter up, rest
	-- down, which is exactly what the two different formatters in this game disagree on.
	return num, suffix:sub(1, 1):upper() .. suffix:sub(2):lower()
end
assert(select(2, splitCash("$11.3k")) == "K", "lowercase suffix is normalised")
assert(splitCash("$11.3k") == "11.3", "the $ is not part of the number")
assert(select(2, splitCash("$42.93 M/s")) == "M", "a space before the suffix is allowed")
assert(select(2, splitCash("<font color='rgb(1,2,3)'>$1.2Qa</font>")) == "Qa", "tags stripped")
assert(splitCash("$1,250") == "1250", "thousands separators dropped")
assert(select(2, splitCash("$500")) == "", "a bare number has no suffix")
assert(splitCash("no digits here") == nil, "unparseable text is nil, not zero")

-- NOT a rate. TextLabelRevenue is the unclaimed cash sitting on the slot waiting to be
-- collected -- no "/s" on it, unlike the base's RebirthInfoSign TextLabelIncome which
-- reads "$42.81K/s". Diagnostics only; see the note on swapping in placeOnce.
-- Any suffixed cash string to a plain number, through the game's own suffix table
-- rather than a copy of it. Serves both the slot labels and whatever you type in the
-- sell box, so "500M" and "$500 M" and "500000000" all land in the same place.
local function toNumber(text)
	local num, suffix = splitCash(text)
	if not num then
		return nil
	end
	if not BigNum then
		return tonumber(num)
	end
	local ok, n = pcall(function()
		return BigNum.ToNumber(BigNum.fromString(num .. suffix))
	end)
	return ok and n or nil
end

local function slotPending(slot)
	local gui = slot:FindFirstChild("SurfaceGuiCollectEarnings")
	local label = gui and gui:FindFirstChild("TextLabelRevenue")
	return label and toNumber(label.Text) or nil
end

local function income(item)
	if not (BrainrotConfigs and BigNum) then
		return 0
	end
	local ok, n = pcall(function()
		return BigNum.ToNumber(BrainrotConfigs.GetRevenuePerSecond(item))
	end)
	return ok and n or 0
end

-- A brainrot sitting in your backpack or hotbar is by definition not placed -- those
-- two are the only containers that hold loose items. That sidesteps having to work out
-- which inventory entries are already on the plot, which the client is never told.
-- Locked items are left alone: locking one is you saying don't touch it.
local function spares()
	local inv = pathValue("inventory") or {}
	local ids = {}
	for _, entry in pairs(pathValue("backpack") or {}) do
		if type(entry) == "table" and entry.id then
			ids[entry.id] = true
		end
	end
	for _, entry in pairs(pathValue("hotbar") or {}) do
		if type(entry) == "table" and entry.id then
			ids[entry.id] = true
		end
	end
	local out = {}
	for id in pairs(ids) do
		local item = inv[id]
		if type(item) == "table" and item.type == "brainrot" and not item.locked then
			table.insert(out, { id = id, item = item, rps = income(item) })
		end
	end
	table.sort(out, function(a, b)
		return a.rps > b.rps
	end)
	return out
end

-- Every exit from here says WHY, to the panel and once to the console. Nine different
-- things can stop a placement -- no spares, no slots, plot full, tool wouldn't equip,
-- couldn't walk there, prompt missing, prompt disabled, server refused -- and "it
-- doesn't work" is unanswerable without knowing which. ponytail: printing only on a
-- CHANGE of message, since this runs every couple of seconds.
local lastWhy = ""
local function why(msg)
	say(msg)
	if msg ~= lastWhy then
		lastWhy = msg
		print("[PoopRots] place:", msg)
	end
	return false
end

-- One placement per pass, re-reading the world each time. A swap hands you the brainrot
-- it displaced, which invalidates both the candidate list and the slot table, so doing
-- a batch would mean rebuilding them mid-loop anyway. This converges on its own: it
-- only ever swaps for a strict improvement.
local function placeOnce()
	if not fireproximityprompt then
		return why("placing needs an executor (no fireproximityprompt)")
	end
	local cands = spares()
	local slots = slotModels()
	if #slots == 0 then
		return why("no BrainrotSlots found under your base")
	end
	if #cands == 0 then
		return why("nothing spare to place -- no unlocked brainrots in backpack or hotbar")
	end
	local best = cands[1]

	local target, promptName
	for _, slot in ipairs(slots) do
		if slot:GetAttribute("hasBrainrot") ~= true then
			target, promptName = slot, "PlacePrompt"
			break
		end
	end

	-- ponytail: empty slots only, no swapping out. Deciding a swap needs the income/s of
	-- the brainrot ALREADY on the slot, and the client is never told it -- the slot's
	-- only number is TextLabelRevenue, which is unclaimed cash, not a rate. Comparing a
	-- spare's income/s against that is a unit mismatch that would happily displace a
	-- 155B/s brainrot because its pending pile had just been collected. To do swaps
	-- properly you would need the placed brainrot's key and level, which means reading
	-- them off the slot's BrainrotPart model rather than any label.
	if not target then
		return why(("plot full -- all %d slots occupied, %d spare waiting"):format(#slots, #cands))
	end

	local held, reason = equipItem(best.id)
	if not held then
		return why(("couldn't hold %s -- %s"):format(label(best.item), reason or "?"))
	end
	if not walkTo(target:GetPivot().Position) then
		return why(("couldn't reach slot %s"):format(target.Name))
	end

	local attachment = target:FindFirstChild("AttachmentProximityPrompt")
	local prompt = attachment and attachment:FindFirstChild(promptName)
	if not prompt then
		return why(("slot %s has no %s"):format(target.Name, promptName))
	end

	-- Enabled is driven by hasBrainrotEquipped, which the client's own Tool module sets a
	-- frame or two after the tool lands, so wait for it rather than firing into a prompt
	-- that is still off.
	if not waitFor(function()
		return prompt.Enabled
	end, STEP_TIMEOUT) then
		return why(("slot %s's %s stayed disabled"):format(target.Name, promptName))
	end

	-- Both of these prompts are HoldDuration 0.5, unlike the UpgradePrompt next to them.
	-- Zeroing it locally turns the hold into a tap: the hold is evaluated on the client
	-- and only the finished Triggered reaches the server, so nothing downstream can tell.
	local hold = prompt.HoldDuration
	prompt.HoldDuration = 0

	-- Wait for the world, never the return value: hasBrainrot flipping (or the held id
	-- changing, for a swap) is the server confirming it took.
	local before = player:GetAttribute("equippedItemId")
	local done = waitFor(function()
		fireproximityprompt(prompt)
		if promptName == "PlacePrompt" then
			return target:GetAttribute("hasBrainrot") == true
		end
		return player:GetAttribute("equippedItemId") ~= before
	end, STEP_TIMEOUT)

	pcall(function()
		prompt.HoldDuration = hold
	end)

	-- Placing needed the brainrot in hand, so the food came out to make room. Put it
	-- back before this pass ends, or the gap until the next kick is time not eating.
	if keepFood then
		refood()
	end

	if not done then
		return why(("slot %s wouldn't take it -- server refused the %s"):format(target.Name, promptName))
	end
	lastWhy = ""
	say(
		("%s slot %s (%s) -- %d spare left"):format(
			promptName == "SwapPrompt" and "swapped into" or "placed in",
			target.Name,
			label(best.item),
			#cands - 1
		)
	)
	return true
end

-- sell -----------------------------------------------------------------------
-- Same shape as the placer -- hold it, stand there, fire the prompt -- but the stand
-- does not move, so one walk covers a whole batch instead of one item.
--
-- ponytail: the per-item ProximityPromptSellEquippedItem, deliberately, even though
-- ProximityPromptSellInventory is sitting right next to it and would clear the backlog
-- in one press. Nothing in the client touches that second prompt, so there is no
-- readable evidence of whether it spares locked items, and "sells your entire
-- inventory" is the wrong thing to be wrong about. One at a time is auditable.
local function sellStand()
	local area = playArea()
	local stands = area and area:FindFirstChild("Stands")
	local stand = stands and stands:FindFirstChild("SellStand")
	if not stand then
		return nil, nil
	end
	local att = stand:FindFirstChild("Attachment")
	return att and att:FindFirstChild("ProximityPromptSellEquippedItem"), stand
end

local lastSellWhy = ""
local function whySell(msg)
	say(msg)
	if msg ~= lastSellWhy then
		lastSellWhy = msg
		print("[PoopRots] sell:", msg)
	end
	return false
end

local function sellOnce()
	if not fireproximityprompt then
		return whySell("selling needs an executor (no fireproximityprompt)")
	end
	if sellFloor <= 0 then
		return whySell("sell threshold is 0 -- nothing qualifies. Set it to e.g. 100M")
	end
	local prompt, stand = sellStand()
	if not prompt then
		return whySell("no SellStand under your base's Stands folder")
	end

	-- spares() already drops anything locked, which is the safety net that matters here.
	local junk = {}
	for _, c in ipairs(spares()) do
		if c.rps < sellFloor then
			table.insert(junk, c)
		end
	end
	if #junk == 0 then
		return whySell(("nothing under %s/s to sell"):format(sellFloorText))
	end
	table.sort(junk, function(a, b)
		return a.rps < b.rps -- worst first, so a stopped batch has sold the right ones
	end)

	if not walkTo(stand:GetPivot().Position) then
		return whySell("couldn't reach the sell stand")
	end

	local hold = prompt.HoldDuration
	prompt.HoldDuration = 0

	local sold, failed = 0, nil
	for _, c in ipairs(junk) do
		if not selling then
			break -- toggled off mid-batch; stop between items, never mid-sale
		end
		local ok, reason = equipItem(c.id)
		if not ok then
			failed = reason
			break
		end
		-- The item vanishing from the inventory is the server confirming the sale.
		local gone = waitFor(function()
			fireproximityprompt(prompt)
			return pathValue("inventory", c.id) == nil
		end, STEP_TIMEOUT)
		if not gone then
			failed = "the stand refused it"
			break
		end
		sold += 1
	end

	pcall(function()
		prompt.HoldDuration = hold
	end)
	if keepFood then
		refood()
	end

	if sold == 0 then
		return whySell(("sold nothing -- %s"):format(failed or "batch stopped"))
	end
	lastSellWhy = ""
	say(("sold %d of %d under %s/s"):format(sold, #junk, sellFloorText))
	return true
end

-- plot -----------------------------------------------------------------------
-- ClaimEarnings per slot is the free path and does the same job. PickupAllCash is the
-- 29 R$ pickupAllCash gamepass: fire it without owning it and the server answers with
-- a Robux purchase prompt, once every pass. So it only goes out when you already own
-- it, where it's a single call instead of ten.
local function collectOnce()
	local passes = pathValue("gamepasses") or {}
	if passes.pickupAllCash then
		invoke(GameRF.PickupAllCash)
		return
	end
	for _, slot in ipairs(slotModels()) do
		invoke(GameRF.ClaimEarnings, slot.Name)
	end
end

local function upgradeSlotsOnce()
	for _, slot in ipairs(slotModels()) do
		invoke(GameRF.UpgradeBrainrot, slot.Name)
	end
end

-- The omitted second argument is the point: UpgradeSpeed(n, true) is the Robux route
-- the game's own UI falls back to when you can't afford the cash one, and the same
-- trick hides in Rebirth(true) (skipRebirth) and ClaimOfflineEarnings(true) (the x10).
-- Every call in this file passes cash-only args on purpose.
local function spendOnce()
	invoke(GameRF.UpgradeBase)
	invoke(GameRF.UpgradeSpeed, 1)
end

-- Open every lucky block sitting in the inventory. Ids are the inventory keys.
local function openBlocksOnce()
	local inv = pathValue("inventory")
	if type(inv) ~= "table" then
		return
	end
	for id, item in pairs(inv) do
		if type(item) == "table" and item.type == "luckyBlock" and not item.locked then
			invoke(GameRF.OpenLuckyBlock, id)
		end
	end
end

-- Quest slots, daily days and playtime tiers are all small dense integer ranges and
-- the server refuses anything not ready, so brute-forcing the range beats reading
-- three different progress tables to work out which one is claimable.
local function rewardsOnce()
	invoke(RewardRF.ClaimFreeReward)
	invoke(RewardRF.ClaimGroupReward)
	invoke(RewardRF.CheckPlayTimeExpired)
	invoke(GameRF.ClaimOfflineEarnings)
	for i = 1, 8 do
		invoke(RewardRF.ClaimQuest, i)
	end
	for i = 1, 7 do
		invoke(RewardRF.ClaimDailyReward, i)
	end
	for i = 1, 12 do
		invoke(RewardRF.ClaimPlayTimeReward, i)
	end
end

-- loops ----------------------------------------------------------------------
-- Two loops walk the character around -- the kick cycle and the placer -- and one
-- dragging you off mid-walk would break the other. So they take turns: whoever is
-- already moving keeps the body, the other skips this pass and tries again next tick.
-- ponytail: a plain boolean, not a queue. Skipping a 2s tick costs nothing.
local moving = false
local function withCharacter(body)
	return function()
		if moving then
			return
		end
		moving = true
		local ok, err = pcall(body)
		moving = false
		if not ok then
			warn("[PoopRots]", err)
		end
	end
end

-- One generation counter per loop: toggling off and on inside a single interval
-- otherwise leaves the sleeping thread alive next to the new one, firing at double rate.
local function every(state, interval, body)
	state.gen += 1
	local mine = state.gen
	task.spawn(function()
		while state.on and state.gen == mine do
			pcall(body)
			task.wait(interval)
		end
	end)
end

local kicker = { on = false, gen = 0 }
local placer = { on = false, gen = 0 }
local seller = { on = false, gen = 0 }
local frenzy = { on = false, gen = 0 }
local feeder = { on = false, gen = 0 }
local chewer = { on = false, gen = 0 }
local collector = { on = false, gen = 0 }
local upgrader = { on = false, gen = 0 }
local spender = { on = false, gen = 0 }
local opener = { on = false, gen = 0 }
local rewarder = { on = false, gen = 0 }
local rebirther = { on = false, gen = 0 }

local ALL =
	{ kicker, placer, seller, frenzy, feeder, chewer, collector, upgrader, spender, opener, rewarder, rebirther }

-- anti-afk -------------------------------------------------------------------
-- Roblox kicks after ~20 min without input, which a remote-only farm never produces.
-- A right-click through VirtualUser counts as input and does nothing in the game.
local running = true
local hasVU, vu = pcall(game.GetService, game, "VirtualUser")
local afk = player.Idled:Connect(function()
	if hasVU then
		pcall(function()
			vu:CaptureController()
			vu:ClickButton2(Vector2.new())
		end)
	end
end)
task.spawn(function()
	while running do
		task.wait(60)
		if hasVU then
			pcall(function()
				vu:CaptureController()
				vu:ClickButton2(Vector2.new())
			end)
		end
	end
end)

-- gui ------------------------------------------------------------------------
-- Topbar, icon, bubble, live game name and the shade all live in panel.lua, so a
-- restyle is one file and not sixteen. Fetched here rather than installed by the loader,
-- so this file still pastes and runs on its own.
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()

local Window, WindUI = panel({
	game = "Poop for Brainrots", -- fallback until the live name lands
	folder = "PoopRots", -- unchanged: renaming it orphans configs already saved in-game
	size = UDim2.fromOffset(460, 480),
	key = KEY_TOGGLE,
})
if not Window then
	return -- panel.lua already said why
end

local Tab = Window:Tab({ Title = "主功能", Icon = "solar:home-2-bold" })
local Farm = Tab:Section({ Title = "刷取", Icon = "solar:magic-stick-3-bold", Box = true, BoxBorder = true, Opened = true })
local Fat = Tab:Section({
	Title = "脂肪",
	Desc = "Fat x alpha is the kick distance, and distance is the reward luck",
	Icon = "solar:double-alt-arrow-up-bold",
	Box = true,
	BoxBorder = true,
	Opened = true,
})
local Plot = Tab:Section({ Title = "地块", Icon = "solar:buildings-2-bold", Box = true, BoxBorder = true, Opened = true })
local Extra = Tab:Section({
	Title = "其他",
	Desc = "Spends cash or wipes progress",
	Icon = "solar:settings-bold",
	Box = true,
	BoxBorder = true,
	Opened = false,
})

Farm:Toggle({
	Title = "自动便便",
	Desc = "BeginKick, submit the alpha, claim the best of the roll, Return",
	Value = false,
	Callback = function(state)
		kicker.on = state
		if state then
			every(kicker, KICK_EVERY, withCharacter(kickOnce))
		end
	end,
})

Farm:Input({
	Title = "力量",
	Desc = "Charge bar alpha, 0-1. Above 0.9 is a perfect; 1 is the longest kick.",
	Value = tostring(POWER),
	Placeholder = "1",
	Callback = function(v)
		power = tonumber(v) or POWER
	end,
})

Farm:Toggle({
	Title = "抓取突变币",
	Desc = "Claims the coins around the crater while the kick is already standing there",
	Value = false,
	Callback = function(state)
		grabCoins = state
	end,
})

Fat:Toggle({
	Title = "自动 x2 圆圈",
	Desc = "Perfect-hits the frenzy circle. Needs food equipped to count.",
	Value = false,
	Callback = function(state)
		frenzy.on = state
		if state then
			every(frenzy, FRENZY_EVERY, frenzyOnce)
		end
	end,
})

-- One toggle, two loops: the buy/equip pass is slow and spends cash, the animation
-- stopper is fast and free. Splitting them into two switches would only ever be flipped
-- together.
Fat:Toggle({
	Title = "自动购买并吃食物",
	Desc = "Buys what it can afford, equips the best you own, and hides the chewing animation",
	Value = false,
	Callback = function(state)
		feeder.on, chewer.on, keepFood = state, state, state
		if state then
			every(feeder, FOOD_EVERY, foodOnce)
			every(chewer, EAT_EVERY, stopEatAnimation)
		end
	end,
})

Fat:Button({
	Title = "装备最佳便便",
	Desc = "Flat luck bonus on the reward roll, if you own one",
	Callback = equipBestPoop,
})

Plot:Toggle({
	Title = "自动放置最佳",
	Desc = "The paid Equip Best pad, done free: best brainrot into the best free slot, then swaps out the weakest one it beats",
	Value = false,
	Callback = function(state)
		placer.on = state
		if state then
			every(placer, PLACE_EVERY, withCharacter(placeOnce))
		end
	end,
})

Plot:Input({
	Title = "低于此值出售",
	Desc = "Income per second. Anything spare below this gets sold; blank or 0 sells nothing.",
	Value = "0",
	Placeholder = "100M",
	Callback = function(v)
		sellFloor = toNumber(v) or 0
		sellFloorText = sellFloor > 0 and v or "0"
	end,
})

Plot:Toggle({
	Title = "自动出售多余品",
	Desc = "Walks to the SellStand and sells backpack brainrots under the threshold, worst first. Locked items are never touched.",
	Value = false,
	Callback = function(state)
		seller.on, selling = state, state
		if state then
			every(seller, SELL_EVERY, withCharacter(sellOnce))
		end
	end,
})

-- One press dumps every input the placer reads. Each line answers one of the exits in
-- placeOnce, so "it does nothing" turns into a specific line instead of another guess.
Plot:Button({
	Title = "诊断放置",
	Desc = "Prints what Auto Place Best can see to the console (F9)",
	Callback = function()
		local cands, slots = spares(), slotModels()
		print("[PoopRots] --- place diagnosis ---")
		print(("  executor : fireproximityprompt=%s  data=%s"):format(tostring(fireproximityprompt ~= nil), tostring(PlayerData ~= nil)))
		print(
			("  holding  : id=%s type=%s hasBrainrotEquipped=%s"):format(
				tostring(player:GetAttribute("equippedItemId")),
				tostring(player:GetAttribute("equippedItemType")),
				tostring(player:GetAttribute("hasBrainrotEquipped"))
			)
		)
		local inv, bp, hb = pathValue("inventory") or {}, pathValue("backpack") or {}, pathValue("hotbar") or {}
		local function count(t)
			local n = 0
			for _ in pairs(t) do
				n += 1
			end
			return n
		end
		print(("  data     : inventory=%d backpack=%d hotbar=%d"):format(count(inv), count(bp), count(hb)))
		print(("  spares   : %d placeable brainrot(s)"):format(#cands))
		for i = 1, math.min(#cands, 5) do
			print(("    %d. %s  %.0f/s  id=%s"):format(i, label(cands[i].item), cands[i].rps, cands[i].id))
		end
		print(("  slots    : %d under Base.BrainrotSlots"):format(#slots))
		for _, slot in ipairs(slots) do
			local gui = slot:FindFirstChild("SurfaceGuiCollectEarnings")
			local labelText = gui and gui:FindFirstChild("TextLabelRevenue")
			local att = slot:FindFirstChild("AttachmentProximityPrompt")
			print(
				("    slot %-3s hasBrainrot=%-5s pending=%-12s parsed=%-12s prompts=%s"):format(
					slot.Name,
					tostring(slot:GetAttribute("hasBrainrot")),
					labelText and labelText.Text or "<none>",
					tostring(slotPending(slot)),
					att and #att:GetChildren() or 0
				)
			)
		end
		say("place diagnosis printed to the console (F9)")
	end,
})

Plot:Toggle({
	Title = "自动收取",
	Desc = "ClaimEarnings on every slot, on a " .. COLLECT_EVERY .. "s beat. Never buys anything.",
	Value = false,
	Callback = function(state)
		collector.on = state
		if state then
			every(collector, COLLECT_EVERY, collectOnce)
		end
	end,
})

Plot:Toggle({
	Title = "自动升级大脑轮盘",
	Desc = "UpgradeBrainrot over every slot; the server refuses when you are broke",
	Value = false,
	Callback = function(state)
		upgrader.on = state
		if state then
			every(upgrader, UPGRADE_EVERY, upgradeSlotsOnce)
		end
	end,
})

-- ponytail: no Equip Best row. The pad looks free but EquipBest is the `equipBest` dev
-- product, so the server bills Robux on every press -- a button that charges money is
-- not worth the convenience. Walk over the pad yourself if you want it.

Extra:Toggle({
	Title = "自动升级基地 + 速度",
	Desc = "Unlocks slots and walk speed. Drains cash.",
	Value = false,
	Callback = function(state)
		spender.on = state
		if state then
			every(spender, SPEND_EVERY, spendOnce)
		end
	end,
})

Extra:Toggle({
	Title = "自动开启幸运方块",
	Desc = "Opens every unlocked lucky block in your inventory",
	Value = false,
	Callback = function(state)
		opener.on = state
		if state then
			every(opener, SPEND_EVERY, openBlocksOnce)
		end
	end,
})

Extra:Toggle({
	Title = "自动领取奖励",
	Desc = "Quests, dailies, playtime, free, group and offline earnings",
	Value = false,
	Callback = function(state)
		rewarder.on = state
		if state then
			every(rewarder, REWARDS_EVERY, rewardsOnce)
		end
	end,
})

Extra:Toggle({
	Title = "自动重生",
	Desc = "Wipes the plot the moment the fat requirement is met. Leave off while farming.",
	Value = false,
	Callback = function(state)
		rebirther.on = state
		if state then
			every(rebirther, REBIRTH_EVERY, function()
				invoke(GameRF.Rebirth)
			end)
		end
	end,
})

local line = Farm:Paragraph({ Title = "状态", Desc = "idle" })
say = function(msg)
	line:SetDesc(msg)
end

-- close ----------------------------------------------------------------------
local function stopAll()
	running, selling = false, false
	for _, state in ipairs(ALL) do
		state.on = false
	end
	afk:Disconnect()
end

Window:OnDestroy(function()
	stopAll()
	getgenv().poopRotsStop = nil
end)

getgenv().poopRotsStop = function()
	stopAll()
	pcall(function()
		Window:Destroy()
	end)
	getgenv().poopRotsStop = nil
end
