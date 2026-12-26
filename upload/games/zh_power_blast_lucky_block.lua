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

--[[ Power Blast Lucky Block -- auto blast, no cutscene

     BLAST        : start -> release -> grant the reward -> return, on a loop.
                    Everything between the release and the payout is a client-side
                    cutscene -- windup, flight, landing, grab animation, ~20s of it --
                    so we cut BlastController off BlastSequence and answer the event
                    ourselves. That skip IS the speed; the server's own cooldown is
                    the floor underneath it.
     FULL CHARGE  : actually sit through the charge before releasing, instead of
                    claiming the full 2.67s the instant we start. Off by default --
                    the first two blasts probe which one the server accepts.
     AUTO X2      : answers the aura multiplier prompt the moment the server offers it,
                    instead of hunting the circle it drops on screen. Independent of
                    the blast loop, and worth leaving on -- Power is what gates which
                    zone your blast reaches, so this is upstream of your rarity.
     PLOT CASH    : collects every slot on your lot from wherever you happen to be.
                    The game only collects the slot you are standing on, and the blast
                    pad is not your plot, so a farm left alone earns nothing from the
                    brainrots you already own.
     SEAT BEST    : hands the brainrots the blast wins you to the server to place. One
                    remote, no arguments, no walking -- and the only thing that turns a
                    reward into income, since an unplaced brainrot earns nothing.
     KEEP AURA    : takes the aura back off whatever the server put in your hands -- it
                    equips each blast reward for you, and a brainrot in hand is an aura
                    that is not, which is power you are not making. Power accrues
                    passively for as long as it is held -- no click to spam, no place to
                    stand -- so with the unequip suppressed (see below) it farms straight
                    through the blast loop rather than between blasts.
     FIX HOTBAR   : respawns you. Only needed now if you blasted by hand before pasting
                    this: that strands the controller's tool-unequip handler and every
                    equip afterwards is undone. A fresh character clears it for good.

     Rarity is a function of flight distance, and distance is gated by your Power
     (BlastConfig.Zones: Common at MinPower 0 ... Godly at 12e12), not by charge.
     Charge only decides how much of your reach you actually get, so we always claim
     the maximum and there is no charge knob worth putting on the panel.

     Executor only: WindUI for the panel, getconnections for the cutscene skip.
     Stop: getgenv().powerBlastStop() ]]

-- config ---------------------------------------------------------------------
-- The real client sends whatever os.clock() handed it, which overshoots -- the spy log
-- reads 2.7922602083418 against a CHARGE_FULL_SECONDS of 2.67. We add this to the game's
-- own number rather than hardcoding the sum, so a balance patch moves us with it. Never
-- subtract: undershooting costs flight distance and distance is the rarity roll.
local CHARGE_OVER = 0.12
-- Added instead in full-charge mode, where we actually sit through the charge: just
-- enough that the server's own timer has certainly elapsed. Raise it if full-charge
-- blasts still come back short.
local CHARGE_EXTRA = 0.05
-- Only if Modules.BlastConfig has gone; it read 2.67 at the time of writing.
local CHARGE_FULL_FALLBACK = 2.67
-- The pause between one blast and the next start. Self-tuning: it starts at GAP_MAX and
-- shortens by GAP_STEP after every blast that works, and the first refusal steps it back
-- up and freezes there.
-- Walking down rather than up because the cost is measured in refusals: from 0.05
-- upwards a 2.5s cooldown takes ~17 refused starts and 17 "Blast is cooling down"
-- toasts to find. Downwards it costs exactly one, and every blast before it counted.
-- GAP_MAX has to start ABOVE the real floor or the descent has nowhere to settle and the
-- farm stops itself. BlastConfig.COOLDOWN says 2.5, but a measured back-to-back run only
-- held at 2.9 -- so 2.5 was below the floor, every start was refused, and the run ended
-- on "refused even at the full cooldown". 3.2 walks down through 3.05 to 2.9 and sticks.
-- ponytail: freezes on the first refusal instead of hunting around the boundary.
-- Toggling off and on starts the descent again.
local GAP_MIN = 0.05
local GAP_STEP = 0.15
local GAP_MAX = 3.2
-- Split, because they fail for different reasons. A refused start is the normal way we
-- find the cooldown floor and has to be cheap; a missing fire after the server already
-- accepted the start is a real fault and worth waiting on.
local BEGIN_TIMEOUT = 1.5
local FIRE_TIMEOUT = 5
-- Nothing that hangs may park the loop it runs in: this game ships at least one
-- RemoteFunction that never returns at all (GetPlayerData), and InvokeServer has no
-- timeout of its own.
local INVOKE_TIMEOUT = 8
-- After teleporting back onto the pad, how long the server needs to see us there.
local SETTLE = 0.35
-- Calibration: how much further a full-charge blast must fly before we call the
-- instant one clamped. Distance has natural spread, so this is not zero.
local CALIB_TOL = 0.15
-- Consecutive bad blasts -- no reward, no reply, no zone -- before we stop and say so.
-- The server quietly paying nothing looks exactly like the server paying, without this.
local MAX_MISSES = 3
-- Plot cash: how often to sweep the slots. The game's own per-slot cooldown is 0.6s, so
-- anything above that is only a question of how much cash you are happy to leave sitting
-- there. Income is per-second and uncapped, so sweeping rarely costs nothing.
local CASH_POLL = 3
-- How long to give the server to zero SlotCash before reading it back. Below a round
-- trip this reports collections as failures.
local CASH_SETTLE = 0.6
-- How often to hand the server the brainrots waiting in the backpack. Slower than the
-- cash sweep on purpose: it only has anything to do once a blast has paid out.
local SEAT_POLL = 10
-- How long you may be left holding a blast reward before the aura goes back in your hand.
-- Straight off your power rate, so it is a fraction of a blast, not of a second: at 1s
-- against a ~3s cycle you spent a third of the farm holding a brainrot.
local AURA_POLL = 0.25

-- setup ----------------------------------------------------------------------
if getgenv and getgenv().powerBlastStop then
	getgenv().powerBlastStop() -- re-running must not stack a second panel/loop
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer

local Remotes = ReplicatedStorage:WaitForChild("Remotes", 10)
if not Remotes then
	warn("[PowerBlast] no ReplicatedStorage.Remotes -- wrong game?")
	return
end

local function remote(name)
	local r = Remotes:WaitForChild(name, 5)
	if not r then
		warn("[PowerBlast] missing remote " .. name)
	end
	return r
end

local RequestBlastStart = remote("RequestBlastStart")
local RequestBlastRelease = remote("RequestBlastRelease")
local RequestBlastRewardGrant = remote("RequestBlastRewardGrant")
local RequestBlastReturn = remote("RequestBlastReturn")
local BlastSequence = remote("BlastSequence")
local BlastProgressSync = Remotes:FindFirstChild("BlastProgressSync")

if not (RequestBlastStart and RequestBlastRelease and RequestBlastReturn and BlastSequence) then
	warn("[PowerBlast] the blast remotes are not all here -- nothing started")
	return
end

-- The game's own numbers, so a balance patch moves us with it instead of leaving us
-- sending a stale charge. Its GetZoneForPower is worth having for its own sake: the top
-- zones are behind release feature flags, and a plain scan of BlastConfig.Zones would
-- name a zone the server has switched off.
local BlastConfig
pcall(function()
	BlastConfig = require(ReplicatedStorage:WaitForChild("Modules", 5):WaitForChild("BlastConfig", 5))
end)

local CHARGE_FULL = BlastConfig and tonumber(BlastConfig.CHARGE_FULL_SECONDS) or CHARGE_FULL_FALLBACK
local CHARGE_SEND = CHARGE_FULL + CHARGE_OVER
local CHARGE_HOLD = CHARGE_FULL + CHARGE_EXTRA

-- InvokeServer has no timeout, so every one of ours is run on a thread we can walk away
-- from. Returns nil on a hang, which every caller already treats as "the server said no".
local function invoke(rf, ...)
	local args = table.pack(...)
	local done, reply
	task.spawn(function()
		local ok, r = pcall(function()
			return rf:InvokeServer(table.unpack(args, 1, args.n))
		end)
		done, reply = true, ok and r or nil
	end)
	local deadline = os.clock() + INVOKE_TIMEOUT
	while not done and os.clock() < deadline do
		task.wait(0.1)
	end
	return reply
end

-- Cash and Power both run to 1e15 and past it, and a raw number that long is unreadable
-- in a one-line status.
local UNITS = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx" }
local function short(n)
	n = tonumber(n) or 0
	local i = 1
	while n >= 1000 and i < #UNITS do
		n, i = n / 1000, i + 1
	end
	return ("%.2f%s"):format(n, UNITS[i])
end

do
	assert(short(0) == "0.00")
	assert(short(1500) == "1.50K")
	assert(short(2.5e12) == "2.50T")
	assert(short(1e21) == "1.00Sx")
	assert(short(1e24) == "1000.00Sx", "past the table it stops scaling rather than indexing nil")
end

-- world ----------------------------------------------------------------------
-- BlastController's own isInsidePart, same slack: +2 studs on X/Z, +24 on Y, because
-- the pad sits well below where you stand. Pure, so it gets its check inline.
local function insideBox(cf, size, pos)
	local o = cf:PointToObjectSpace(pos)
	return math.abs(o.X) <= size.X * 0.5 + 2
		and math.abs(o.Y) <= size.Y * 0.5 + 24
		and math.abs(o.Z) <= size.Z * 0.5 + 2
end

do
	local cf, size = CFrame.new(0, 0, 0), Vector3.new(10, 1, 10)
	assert(insideBox(cf, size, Vector3.new(0, 0, 0)))
	assert(insideBox(cf, size, Vector3.new(6.9, 0, 0)), "the +2 slack on X")
	assert(not insideBox(cf, size, Vector3.new(7.1, 0, 0)))
	assert(insideBox(cf, size, Vector3.new(0, 24, 0)), "the +24 slack on Y")
	assert(not insideBox(cf, size, Vector3.new(0, 25, 0)))
end

-- Two things in this place are named BlastCourse: the live pad at workspace level and
-- the map geometry under workspace.Season1Map. FindFirstChild on workspace only sees
-- the first, which is the one the game's own canStartBlastFromCurrentPosition uses.
local function blastZone()
	local course = workspace:FindFirstChild("BlastCourse")
	local zone = course and course:FindFirstChild("BlastZone")
	return (zone and zone:IsA("BasePart")) and zone or nil
end

local function waitFor(fn, timeout)
	local deadline = os.clock() + timeout
	repeat
		local v = fn()
		if v ~= nil then
			return v
		end
		task.wait()
	until os.clock() > deadline
	return nil
end

-- cutscene -------------------------------------------------------------------
-- BlastSequence has exactly one listener in the whole game: BlastController, which
-- turns "begin"/"fire" into camera takeover, movement lock, the flight and the grab
-- animation. Cutting it off the event is the entire "no animation" feature.
-- Two rules, both learned in flash_for_brainrots and roll_cases: mute BEFORE
-- connecting our own handler, or getconnections hands us our own listener and we
-- switch ourselves off along with the controller; and restore on stop, or a manual
-- blast afterwards strands you in a cutscene the controller can no longer clean up.
-- ponytail: needs getconnections. Without it we say so and farm with the animation
-- rather than refusing to start.
local muted = {}

local function mute(remote)
	if not (getconnections and remote) or muted[remote] then
		return false
	end
	local list = {}
	for _, c in ipairs(getconnections(remote.OnClientEvent)) do
		pcall(function()
			c:Disable()
		end)
		table.insert(list, c)
	end
	muted[remote] = list
	return true
end

local function unmute(remote)
	local list = remote and muted[remote]
	if not list then
		return
	end
	for _, c in ipairs(list) do
		pcall(function()
			c:Enable()
		end)
	end
	muted[remote] = nil
end

-- Never mute mid-cutscene. cleanupCutscene is the only thing that disconnects the
-- controller's tool-unequip handler -- BlastController.lua:781 installs a
-- Character.ChildAdded that unequips every Tool as it appears, :869 tears it down --
-- so cutting the controller off the event between those two strands it, and every
-- equip you make for the rest of the session is silently undone. The game's own
-- BlastCutsceneActive attribute says when it is safe; on a normal start it is already
-- clear and this costs one frame.
-- If it is already stranded, reset your character: the handler lives on the old one.
waitFor(function()
	return player:GetAttribute("BlastCutsceneActive") ~= true or nil
end, 10)

local quiet = mute(BlastSequence)

-- unequip --------------------------------------------------------------------
-- Muting the event is not enough on its own. BlastController also hangs a bare Heartbeat
-- (:6010) that runs lockCharacterMovement + lockCutsceneEquipment every frame that either
-- of two attributes is true:
--     if v_u_30 or v_u_31 or BlastCutsceneActive == true or BlastBusy == true then
-- and lockCutsceneEquipment (:762) is Humanoid:UnequipTools(). BlastBusy is the SERVER's,
-- set for the whole blast, so that loop fires whether or not we cut the controller off the
-- sequence -- and Power only accrues while the aura is in your hand. That, not the
-- cutscene, is why a blast farm and an aura farm looked mutually exclusive.
-- Attributes written on the client stay on the client, and the server only replicates a
-- CHANGE, so writing false back the instant one lands holds that branch shut. The cost is
-- that BlastBusy stops being a readiness signal for us as well, which is why the loop
-- leans on the self-tuning gap instead.
-- Arming it BEFORE the first blast is the part that matters: that same branch installs the
-- Character.ChildAdded handler that unequips every tool as it arrives, and the only thing
-- that removes it is cleanupCutscene -- reachable solely through the event we just muted.
-- Never let it run and it is never stranded, which is Fix hotbar's whole job.
local function hush(name)
	if player:GetAttribute(name) == true then
		player:SetAttribute(name, false)
	end
end

local hushConns = {}
for _, name in ipairs({ "BlastBusy", "BlastCutsceneActive" }) do
	hush(name)
	hushConns[#hushConns + 1] = player:GetAttributeChangedSignal(name):Connect(function()
		hush(name)
	end)
end

-- The server refuses an early start with a notification rather than silence, so we can
-- react in a round trip instead of sitting out BEGIN_TIMEOUT. Matching server-authored
-- text is fragile, so this only ever makes the backoff faster -- the timeout still
-- catches a refusal whose wording changed.
local cooldownNotice = false
local Events = ReplicatedStorage:FindFirstChild("Events")
local ShowNotification = Events and Events:FindFirstChild("ShowNotification")
local noticeConn = ShowNotification
	and ShowNotification.OnClientEvent:Connect(function(msg)
		if type(msg) == "string" and string.find(string.lower(msg), "cooling down", 1, true) then
			cooldownNotice = true
		end
	end)

local beginPayload, firePayload
local seqConn = BlastSequence.OnClientEvent:Connect(function(p)
	if type(p) ~= "table" then
		return
	end
	if p.state == "begin" then
		beginPayload = p
	elseif p.state == "fire" then
		firePayload = p
	end
end)

-- The token the server is waiting on to un-busy us, whichever half of the sequence
-- carried it. Kept outside the blast so the stop path can settle a blast we abandoned.
local function liveReturnToken()
	local p = firePayload or beginPayload
	return p and p.blastReturnToken or nil
end

-- blast ----------------------------------------------------------------------
-- One full cycle. Returns a result table, or nil plus the reason it went nowhere.
-- Every wait here is on a world observation -- the server's own reply, its BlastBusy
-- attribute -- because the remotes return nothing worth trusting.
local function oneBlast(hold)
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then
		return nil, "no character"
	end

	local zone = blastZone()
	if not zone then
		return nil, "no BlastZone -- event over?"
	end
	-- The flight is camera-only, so your body never leaves the pad and this is almost
	-- always a no-op. It earns its keep on respawn, which would otherwise leave the
	-- loop spinning on starts the server keeps refusing.
	if not insideBox(zone.CFrame, zone.Size, hrp.Position) then
		char:PivotTo(zone.CFrame * CFrame.new(0, zone.Size.Y * 0.5 + 4, 0))
		task.wait(SETTLE)
	end

	beginPayload, firePayload = nil, nil
	cooldownNotice = false
	RequestBlastStart:FireServer()
	-- No begin means the server would not start one: almost always we came back too
	-- soon. The third return says so, and the loop widens the gap instead of counting
	-- it against MAX_MISSES -- this is how the floor gets found, not a failure.
	local began = waitFor(function()
		if beginPayload then
			return "began"
		end
		return cooldownNotice and "cooling" or nil
	end, BEGIN_TIMEOUT)
	if began ~= "began" then
		return nil, began == "cooling" and "cooling down" or "no reply to the start", true
	end

	if hold > 0 then
		task.wait(hold)
	end
	RequestBlastRelease:FireServer(CHARGE_SEND)

	local fired = waitFor(function()
		return firePayload
	end, FIRE_TIMEOUT)
	if not fired then
		return nil, "server never fired"
	end

	local reward = fired.reward
	local token = reward and reward.rewardToken
	if token then
		RequestBlastRewardGrant:FireServer({ rewardToken = token })
	end
	-- The return is what clears BlastBusy. Fire it even when nothing paid out, or the
	-- next start is refused and the loop stalls with no reason given.
	if fired.blastReturnToken then
		RequestBlastReturn:FireServer({ token = fired.blastReturnToken, reason = "normal_return" })
	end

	return {
		distance = tonumber(fired.distance) or 0,
		rarity = reward and (reward.rarity or reward.Rarity) or "?",
		paid = token ~= nil,
	}
end

-- BlastBusy used to be the "you may blast again" signal here. We hold it false on purpose
-- now (see the unequip block), so the gap is all there is -- which is fine, because the
-- gap is the thing that was tuned against the server's refusals in the first place, and
-- BlastBusy only ever told us what the gap already had to discover.
local function waitReady(gap)
	task.wait(gap)
end

-- ui -------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()

local Window = panel({
	game = "Power Blast Lucky Block", -- fallback until the live name lands
	folder = "PowerBlast",
	size = UDim2.fromOffset(460, 340),
})
if not Window then
	unmute(BlastSequence)
	seqConn:Disconnect()
	if noticeConn then
		noticeConn:Disconnect()
	end
	return -- panel.lua already said why
end

local Tab = Window:Tab({ Title = "主功能", Icon = "solar:bolt-bold" })
local Card = Tab:Section({
	Title = "爆破",
	Desc = "Fires the whole sequence and skips the cutscene",
	Icon = "solar:bolt-bold",
	Box = true,
	BoxBorder = true,
	Opened = true,
})

local farmToggle -- forward: stopFarm flips it back when the loop quits on its own
local status = Card:Paragraph({ Title = "状态", Desc = "idle" })

local function say(msg)
	status:SetDesc(msg)
end

-- farm -----------------------------------------------------------------------
local on, fullCharge = false, false
local gen = 0 -- toggling off then on inside one interval must not leave two loops
local count, misses = 0, 0
local gap = GAP_MAX -- shortens toward whatever the server allows; see the config
local gapFrozen = false -- set by the first refusal: we found the floor, stop descending

-- Calibration is two probes and a comparison, not a distance threshold: the distance
-- you should reach moves with your Power, so any hardcoded number goes stale. Probe 1
-- claims the full charge instantly, probe 2 actually waits it out. Same distance means
-- the server took our word for it; a materially longer probe 2 means it runs its own
-- timer and instant blasts are being clamped to nothing.
local mode = nil -- nil = still probing, "instant" = server trusts the sent value
local probe = {}

-- Flip the switch first, say why second: Set fires the toggle's own callback, which
-- writes "stopped after N" over the status. Ours has to land last or the reason we
-- stopped -- the whole point of stopping instead of carrying on -- scrolls away unseen.
local function stopFarm(msg)
	on = false
	gen = gen + 1
	if farmToggle then
		farmToggle:Set(false)
	end
	say(msg)
	warn("[PowerBlast] " .. msg)
end

local function holdFor()
	if fullCharge then
		return CHARGE_HOLD
	end
	if mode == "instant" then
		return 0
	end
	return #probe == 0 and 0 or CHARGE_HOLD -- probe 1 instant, probe 2 full
end

-- Returns false when the run should stop. Calibration only runs while Full charge is
-- off; flipping it on is you overriding the probe, so we skip straight to farming.
local function calibrate(distance)
	if fullCharge or mode ~= nil then
		return true
	end
	probe[#probe + 1] = distance
	if #probe == 1 then
		say(("probe 1 (instant): %d studs"):format(distance))
		return true
	end
	local d1, d2 = probe[1], probe[2]
	if d2 > d1 * (1 + CALIB_TOL) then
		stopFarm(
			("server times the charge: %d studs instant vs %d full. Flip Full charge and start again."):format(d1, d2)
		)
		return false
	end
	mode = "instant"
	say(("calibrated: instant (%d vs %d studs)"):format(d1, d2))
	return true
end

local function loop(mine)
	while on and gen == mine do
		local t0 = os.clock()
		local ok, r, why, refused = pcall(oneBlast, holdFor())
		if not ok then
			r, why = nil, tostring(r) -- pcall put the error where the result goes
		end

		if r and r.paid then
			misses = 0
			count = count + 1
			-- Cycle seconds is the number to watch: it is what "quicker" means, and it
			-- is the only way to tell a gap that found the floor from one still walking.
			say(("#%d  %d studs  %s  %.2fs  gap %.2f%s"):format(
				count,
				r.distance,
				r.rarity,
				os.clock() - t0,
				gap,
				gapFrozen and "" or " v"
			))
			-- Shorten only after a blast that actually worked, so the descent is paid
			-- for by results rather than by refusals.
			if not gapFrozen then
				gap = math.max(GAP_MIN, gap - GAP_STEP)
			end
			if not calibrate(r.distance) then
				return
			end
		elseif refused then
			-- We went one step too far. Step back and stay -- that step was the floor.
			gap = math.min(GAP_MAX, gap + GAP_STEP)
			gapFrozen = true
			say(("%s -- settled at gap %.2f"):format(why, gap))
			if gap >= GAP_MAX then
				misses = misses + 1 -- at the ceiling it stops being a tuning problem
				if misses >= MAX_MISSES then
					stopFarm("starts refused even at the full cooldown -- stopped")
					return
				end
			end
		else
			misses = misses + 1
			local reason = why or "blast paid nothing"
			if misses >= MAX_MISSES then
				stopFarm(("gave up after %d: %s"):format(misses, reason))
				return
			end
			say(("%s (x%d)"):format(reason, misses))
			task.wait(1)
		end

		if on and gen == mine then
			waitReady(gap)
		end
	end
end

-- wiring ---------------------------------------------------------------------
farmToggle = Card:Toggle({
	Title = "自动爆破",
	Desc = "start -> release -> grant -> return, on a loop",
	Value = false,
	Callback = function(state)
		on = state
		gen = gen + 1
		if not state then
			say(("stopped after %d"):format(count))
			return
		end
		-- Start the descent over. Without this a run that froze early would keep the
		-- slow gap for the rest of the session even after the cause passed.
		gap, gapFrozen, misses = GAP_MAX, false, 0
		local mine = gen
		task.spawn(loop, mine)
	end,
})

Card:Toggle({
	Title = "满蓄力",
	Desc = "Hold the real " .. CHARGE_HOLD .. "s before releasing, and skip the probe",
	Value = false,
	Callback = function(state)
		fullCharge = state
		-- The probe measured the other mode; it says nothing about this one.
		mode, probe = nil, {}
	end,
})

-- x2 power -------------------------------------------------------------------
-- Archetype C, and about as pure as it gets: the server offers a token, and the only
-- thing standing between it and the multiplier is clicking a circle. AuraHudController
-- drops that circle at a random spot on screen with an expiresIn on it and answers with
-- AuraMultiplierClicked(token); there is nothing else in the round trip to reproduce.
-- Muting the HUD's listener means the circle is never drawn -- answer it without muting
-- and it still appears, then sits there until it times out and reports itself missed.
-- Worth having on while farming: Power is what gates the blast zones, so this feeds the
-- thing that decides your rarity rather than just running alongside it.
-- Its own card: both of these feed Power, which is upstream of the blast rather than
-- part of it, and both keep a status line that would otherwise fight the blast's.
local Power = Tab:Section({
	Title = "力量",
	Desc = "Feeds the stat that decides which zone your blast reaches",
	Icon = "solar:bolt-circle-bold",
	Box = true,
	BoxBorder = true,
	Opened = true,
})

local AuraMultiplierPrompt = Remotes:FindFirstChild("AuraMultiplierPrompt")
local AuraMultiplierClicked = Remotes:FindFirstChild("AuraMultiplierClicked")
local x2Conn, x2Count = nil, 0
local x2Row = Power:Paragraph({ Title = "x2 力量", Desc = "off" })

Power:Toggle({
	Title = "自动 x2 力量",
	Desc = "Answers the multiplier prompt the instant it lands",
	Value = false,
	Callback = function(state)
		if not (AuraMultiplierPrompt and AuraMultiplierClicked) then
			x2Row:SetDesc("no multiplier prompt in this game")
			return
		end
		if not state then
			if x2Conn then
				x2Conn:Disconnect()
				x2Conn = nil
			end
			unmute(AuraMultiplierPrompt)
			x2Row:SetDesc(("off after %d"):format(x2Count))
			return
		end
		mute(AuraMultiplierPrompt) -- before connecting ours, same rule as the cutscene
		x2Conn = AuraMultiplierPrompt.OnClientEvent:Connect(function(p)
			if type(p) == "table" and p.token then
				AuraMultiplierClicked:FireServer(p.token)
				x2Count = x2Count + 1
				x2Row:SetDesc(("%d taken"):format(x2Count))
			end
		end)
		x2Row:SetDesc(x2Count > 0 and ("armed, %d taken"):format(x2Count) or "armed")
	end,
})

-- aura ----------------------------------------------------------------------
-- There is nothing to spam here. AuraPulse and AuraPowerGain are both OnClientEvent,
-- the only outbound aura remotes buy things, and AuraEquipped -- like BlastBusy -- is
-- only ever read on the client, so the server owns it. Power accrues on its own for as
-- long as the tool is equipped, and AuraStageController's "Stage" is just the glowing
-- platform it draws under you, so there is no place you have to stand either.
-- Which makes the whole feature: keep the tool equipped. It composes with the blast
-- loop for free, because neither one wants anything from the other.
-- Found by shape, per the usual rule -- the tool carries AuraTool=true and an AuraId,
-- so this survives it being renamed or moved between backpack and character.
local function auraTool()
	for _, where in ipairs({ player:FindFirstChildOfClass("Backpack"), player.Character }) do
		for _, v in ipairs(where and where:GetChildren() or {}) do
			if v:IsA("Tool") and v:GetAttribute("AuraTool") == true then
				return v
			end
		end
	end
	return nil
end

local auraRow = Power:Paragraph({ Title = "光环", Desc = "off" })
local auraOn, auraGen = false, 0

-- What the next blast will actually roll from, and what it takes to move up a tier. Both
-- go through the game's own functions: the top zones sit behind release feature flags, so
-- a raw scan of BlastConfig.Zones would name one the server has switched off.
-- This is also the readout that answers "is the aura farming while I blast" -- with the
-- unequip suppressed the number climbs during a blast, not only between blasts.
local function powerLine()
	local p = tonumber(player:GetAttribute("Power") or player:GetAttribute("Strength")) or 0
	if not (BlastConfig and BlastConfig.GetZoneForPower) then
		return ("power %s"):format(short(p))
	end
	local okZone, zone = pcall(BlastConfig.GetZoneForPower, p)
	local okAll, zones = pcall(BlastConfig.GetActiveZones)

	local nextName, nextAt
	for _, z in ipairs(okAll and zones or {}) do
		local m = tonumber(z.MinPower) or 0
		if m > p and (not nextAt or m < nextAt) then
			nextName, nextAt = z.Name, m
		end
	end

	return ("power %s  |  %s%s"):format(
		short(p),
		okZone and zone and tostring(zone.Name) or "?",
		nextAt and (" -> %s at %s"):format(nextName, short(nextAt)) or " (top zone)"
	)
end

-- Something else wants your hands: every blast reward arrives as a Tool and ends up
-- equipped without anyone asking. The one client path that does that -- BlastRewardEquip,
-- through BlastController:4808 -- sits inside the finale we mute, so this is the server,
-- which means it cannot be switched off, only answered. It used to be invisible because
-- the controller's own ChildAdded handler stripped every tool as it arrived; suppressing
-- that is what let the brainrot stay in your hand.
-- Answered against the world rather than the attribute: the tool's Parent is the truth on
-- this client already, where AuraEquipped is the server's opinion arriving a ping later
-- and reads "equipped" through the whole window we are trying to close. EquipTool takes
-- whatever is held out first, so the swap is the one call.
local function holdAura()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local tool = auraTool()
	if not (hum and tool) then
		return tool
	end
	if tool.Parent ~= char then
		pcall(function()
			hum:EquipTool(tool)
		end)
	end
	return tool
end

-- ponytail: a poll rather than a Character.ChildAdded hook that answers the tool the frame
-- it lands. The poll survives respawns for free where the hook needs re-arming on every
-- character, and 0.25s of a brainrot costs ~8% of the rate. Swap if that 8% ever matters.
Power:Toggle({
	Title = "保持光环装备",
	Desc = "Takes the aura back off the blast rewards the server equips for you",
	Value = false,
	Callback = function(state)
		auraOn = state
		auraGen = auraGen + 1
		if not state then
			auraRow:SetDesc("off")
			return
		end
		local mine = auraGen
		task.spawn(function()
			while auraOn and auraGen == mine do
				local tool = holdAura()
				if not tool then
					auraRow:SetDesc("no aura tool in the backpack")
				else
					-- The attribute, not the parent, for the readout: this line is about
					-- whether the SERVER is paying you, and that is the thing it says.
					auraRow:SetDesc(
						("%s %s  |  %s"):format(
							tostring(tool:GetAttribute("AuraId") or "aura"),
							player:GetAttribute("AuraEquipped") == true and "on" or "off",
							powerLine()
						)
					)
				end
				task.wait(AURA_POLL)
			end
		end)
	end,
})

-- plot cash ------------------------------------------------------------------
-- CollectButtonController collects on a Heartbeat, but only the slot whose
-- CollectBtn.TouchPart you are within 4.5 studs of (:924) -- and the blast pad is not
-- your plot, so cash sits there for the whole farm. We fire the same remote it fires,
-- for every slot, without the walk. CollectAllSlots is the one-call version but the
-- client gates it on IsVIP (:549), so it goes out only as a free extra.
-- SlotCash is the server's own pending figure on the slot part, which makes it both the
-- thing we are collecting and the only honest proof it landed -- CollectSlot is an event
-- and tells us nothing. If the server range-checks us as well, that shows up as cash
-- that never drops, and the status says so instead of counting money we never got.
local CollectSlot = Remotes:FindFirstChild("CollectSlot")
local CollectAllSlots = Remotes:FindFirstChild("CollectAllSlots")

local function money(n)
	return "$" .. short(n)
end

-- By owner attribute, not by lot name: which Lot_N you get is per-server.
local function myLot()
	local lots = workspace:FindFirstChild("Lots")
	for _, lot in ipairs(lots and lots:GetChildren() or {}) do
		if lot:GetAttribute("OwnerId") == player.UserId then
			return lot
		end
	end
	return nil
end

-- The same shape test the game uses: a BasePart named Slot_<n> inside a PlacementGrid.
-- Descendants rather than children because each unlocked floor brings its own grid
-- (Lot.Floor2.PlacementGrid...), and SlotIndex is offset per floor -- Floor2's Slot_10 is
-- 210 -- so the index on its own is all the server needs.
local function slotsOf(lot)
	local out = {}
	for _, v in ipairs(lot:GetDescendants()) do
		if v:IsA("BasePart") and v.Name:match("^Slot_%d+$") and v.Parent and v.Parent.Name == "PlacementGrid" then
			out[#out + 1] = v
		end
	end
	return out
end

local function pendingCash(list)
	local sum = 0
	for _, s in ipairs(list) do
		sum = sum + (tonumber(s:GetAttribute("SlotCash")) or 0)
	end
	return sum
end

local Plot = Tab:Section({
	Title = "地块",
	Desc = "The cash your placed brainrots make while you are on the pad",
	Icon = "solar:wallet-money-bold",
	Box = true,
	BoxBorder = true,
	Opened = true,
})
local cashRow = Plot:Paragraph({ Title = "地块现金", Desc = "off" })
local cashOn, cashGen, cashTotal, cashDead = false, 0, 0, 0

Plot:Toggle({
	Title = "自动收集地块现金",
	Desc = "Collects every slot on your lot, from wherever you are standing",
	Value = false,
	Callback = function(state)
		cashOn = state
		cashGen = cashGen + 1
		if not state then
			cashRow:SetDesc(("off after %s"):format(money(cashTotal)))
			return
		end
		if not CollectSlot then
			cashRow:SetDesc("no CollectSlot remote in this game")
			return
		end
		local mine = cashGen
		task.spawn(function()
			while cashOn and cashGen == mine do
				local lot = myLot()
				if not lot then
					cashRow:SetDesc("no lot here with your OwnerId")
				else
					local list = slotsOf(lot)
					local before = pendingCash(list)
					if before <= 0 then
						cashRow:SetDesc(("idle, %s collected"):format(money(cashTotal)))
					else
						for _, s in ipairs(list) do
							if (tonumber(s:GetAttribute("SlotCash")) or 0) > 0 then
								CollectSlot:FireServer(s:GetAttribute("SlotIndex"))
							end
						end
						if CollectAllSlots and player:GetAttribute("IsVIP") == true then
							CollectAllSlots:FireServer()
						end
						task.wait(CASH_SETTLE)
						local got = before - pendingCash(list)
						if got > 0 then
							cashTotal, cashDead = cashTotal + got, 0
							cashRow:SetDesc(("+%s  (%s total)"):format(money(got), money(cashTotal)))
						else
							cashDead = cashDead + 1
							cashRow:SetDesc(
								cashDead >= MAX_MISSES
										and ("%s pending and none of it lands -- the server wants you on your plot"):format(
											money(before)
										)
									or ("%s pending, waiting on the server"):format(money(before))
							)
						end
					end
				end
				task.wait(CASH_POLL)
			end
		end)
	end,
})

-- A blast reward arrives as a Tool in the backpack, and a brainrot in the backpack earns
-- nothing -- so without this the collector above sweeps a plot that never grows.
-- RequestEquipBestBrainrots is a RemoteFunction taking no arguments at all: the server
-- picks the slots itself, and it is not position gated, so the whole feature is one call.
-- Its own switch rather than riding along with the collector, because it also pulls WORSE
-- brainrots off slots they are already on -- a plot you arranged by hand is yours to keep.
local RequestEquipBestBrainrots = Remotes:FindFirstChild("RequestEquipBestBrainrots")

-- Gated on the backpack, since that is the only thing the call can act on: with nothing
-- waiting it is a round trip for a no-op.
local function waitingBrainrots()
	local pack = player:FindFirstChildOfClass("Backpack")
	local n = 0
	for _, v in ipairs(pack and pack:GetChildren() or {}) do
		if v:GetAttribute("BrainrotId") then
			n = n + 1
		end
	end
	return n
end

local seatRow = Plot:Paragraph({ Title = "安排大脑轮盘", Desc = "off" })
local seatOn, seatGen, seatTotal = false, 0, 0

Plot:Toggle({
	Title = "自动安排最佳大脑轮盘",
	Desc = "Hands the blast's winnings to the server to place. Replaces weaker ones",
	Value = false,
	Callback = function(state)
		seatOn = state
		seatGen = seatGen + 1
		if not state then
			seatRow:SetDesc(("off after %d seated"):format(seatTotal))
			return
		end
		if not RequestEquipBestBrainrots then
			seatRow:SetDesc("no RequestEquipBestBrainrots remote in this game")
			return
		end
		local mine = seatGen
		task.spawn(function()
			while seatOn and seatGen == mine do
				local waiting = waitingBrainrots()
				if waiting > 0 then
					local reply = invoke(RequestEquipBestBrainrots)
					local changed = type(reply) == "table" and (tonumber(reply.changed) or 0) or nil
					if changed == nil then
						seatRow:SetDesc(("%d waiting, no reply from the server"):format(waiting))
					elseif changed > 0 then
						seatTotal = seatTotal + changed
						seatRow:SetDesc(("seated %d  (%d this session)"):format(changed, seatTotal))
					else
						-- Every slot already holds something better, so the backpack is
						-- just where the losing rolls live. Not a fault.
						seatRow:SetDesc(("%d waiting, none of them beat what is placed"):format(waiting))
					end
				else
					seatRow:SetDesc(("idle, %d seated"):format(seatTotal))
				end
				task.wait(SEAT_POLL)
			end
		end)
	end,
})

-- BlastController.lua:781 hangs a Character.ChildAdded on you that unequips every Tool
-- as it arrives, and only cleanupCutscene (:869) takes it off. Mute the controller
-- between those two and it is stranded: tools bounce straight back to the backpack for
-- the rest of the session. The guard above catches the post-release window, but
-- lockCutsceneEquipment runs a whole charge phase before BlastCutsceneActive is set, so
-- enabling this mid-charge still strands one and there is no attribute that says so.
-- The connection belongs to the character, so a fresh character is the whole cure.
-- ponytail: respawn rather than hunting the connection. getconnections gives 15 on
-- ChildAdded with no way to tell which is the controller's; picking it out means
-- reading debug.info off each one, which not every executor allows. Swap to that if
-- respawning ever costs something here.
Card:Button({
	Title = "修复快捷栏",
	Desc = "Respawns you. Use if equipped tools jump back to the backpack",
	Callback = function()
		if farmToggle then
			farmToggle:Set(false) -- the loop would fight the respawn for the pad
		end
		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if not hum then
			say("no character to respawn")
			return
		end
		say("respawning -- the stranded unequip handler dies with the old character")
		hum.Health = 0
	end,
})

-- close ----------------------------------------------------------------------
local function stopAll()
	on = false
	gen = gen + 1
	-- Stopping mid-blast leaves the server thinking we are still in one. The return is
	-- what clears that; without it the next blast, ours or a manual one, is refused.
	local token = liveReturnToken()
	if token then
		pcall(function()
			RequestBlastReturn:FireServer({ token = token, reason = "normal_return" })
		end)
	end
	-- Only ever clears a progress bar stranded by a manual blast -- we suppress the
	-- controller before it shows one of its own.
	if BlastProgressSync then
		pcall(function()
			BlastProgressSync:FireServer({ action = "hide" })
		end)
	end
	unmute(BlastSequence)
	seqConn:Disconnect()
	if noticeConn then
		noticeConn:Disconnect()
	end
	if x2Conn then
		x2Conn:Disconnect()
		x2Conn = nil
	end
	unmute(AuraMultiplierPrompt)
	auraOn = false
	auraGen = auraGen + 1
	cashOn = false
	cashGen = cashGen + 1
	seatOn = false
	seatGen = seatGen + 1
	-- Hand BlastBusy back to the server. Leaving these connected would keep the game's own
	-- blast, after we are gone, from ever locking the camera or the hotbar.
	for _, c in ipairs(hushConns) do
		c:Disconnect()
	end
end

Window:OnDestroy(function()
	stopAll()
	getgenv().powerBlastStop = nil
end)

getgenv().powerBlastStop = function()
	stopAll()
	pcall(function()
		Window:Destroy()
	end)
	getgenv().powerBlastStop = nil
end

print("[PowerBlast] loaded -- cutscene skip:", quiet and "on" or "NO getconnections, animation stays")
if not quiet then
	say("no getconnections -- the cutscene stays, but the loop still runs")
end
