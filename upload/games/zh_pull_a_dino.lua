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

--[[ Pull a Dino -- perfect throws, training, equip best, upgrades, codes, gifts, eggs (127366577128237)

     THROW   : teleports onto the throw pad and throws with the meter at its exact peak, every time: PERFECT
               (1.25x distance, 1.5x luck; the paid Auto Throw pass releases at 0.86). ThrowStart ->
               ThrowRelease(Start + 0.909) -> ThrowFinish. The server meters on its own receive time, so the
               0.909s is waited out for real. The server sends you home after ThrowFinish; one straight jump
               back 0.5s later holds. Banked lucky throws and the super throw are spent by the server on
               their own. ~2.4s a throw, the server's floor ("Slow down!" under it; the gap adapts). Mutes the game's own throw controller while on (it auto-starts a
               throw on the pad and shoves you 16 studs back when that fails).
     TRAIN   : the bench on your plot. Train("start") and the server does reps (~0.6s each, XP -> levels ->
               ThrowPower); the x2 bubbles are hit as they come. With THROW on as well it alternates:
               N throws, then T seconds of training (both in the panel).
     EQUIP   : the game's Equip Best (DinoAction "EquipBest"), from anywhere, whenever your dino count or
               plot slots change, and every EQUIP_EVERY as a backstop.
     SELL    : every N throws, Equip Best first, then a trip to the SELL stand: SellAll when nothing in the
               backpack is kept, otherwise one Sell per dino. Kept: the rarities you tick and any dino with a
               Serial. Sales pay almost nothing (9 dinos = 1.2M at 1.2B/s income); it clears the backpack.
     UPGRADE : cheapest affordable of the next training station (BuyStation), the next harpoon (bought and
               equipped) and the next plot slot (never past PlotMaxSlots: slot 21 is Robux).
     CODES   : every code in the game's own config (Config.Codes), ~1 a second (the server's limit),
               again every CODES_EVERY for the ones with a cooldown.
     GIFTS   : ClaimGift(n) the moment each gift's mark passes (timed from GiftStart, as the game's panel does).
     EGGS    : the daily-task egg: Egg "Claim" when the task is done, "Place" into a free nest, "Hatch" when
               the nest's ReadyAt passes. Tried from where you stand, then at the nest.

     Movement (zb moves 2026-11-18): hops kept to 40 studs, glide held to 3000 studs/s, straight 150-stud
     teleports pad <-> plot held. The undone hops seen early were the game's throw controller, not the server.

     Probed and dead (do not re-probe):
       ZoneCap past your best zone      cap 40 still landed in the zone your power reaches (it only lowers)
       early release, future timestamp  the server meters at receipt (lead 0.55 -> "Good" 0.62)
       ThrowCancel instead of Finish    keeps the dino, but the next ThrowStart says "Already throwing!"
       a second ThrowStart unfinished   "Already throwing!"
       free wheel spin / supporter dino need the game's Roblox group ("Join the group first")
       SellAll away from the stand      "Go to the SELL stand!"
     Not wired (Robux): Auto Throw / Auto Train passes, lucky throw, twirl, board, crash offers, HackSkip,
     plot slot 21, money/luck packs. Not wired (not asked): secret egg (code + lamp), hack computer.

     RightControl opens / closes the panel (so does the Zegion logo). Stop: getgenv().pullDinoStop() ]]

-- config ---------------------------------------------------------------------
local REPLY_WAIT = 6 -- an InvokeServer that has not answered in this long is given up on
local TP_SETTLE = 0.2 -- after a teleport, wait this long before judging it (x the try number)
local TP_TRIES = 3 -- straight teleports before falling back to a glide
local TP_TOL = 6 -- studs: arrived
local GLIDE_SPEED = 600 -- studs/s for the fallback glide (3000 held in zb moves); lower it if glides get pulled back
local THROW_GAP = 2.4 -- start to start; the server answers "Slow down!" under ~2.4s (measured 2.41-2.58 accepted)
local THROW_GAP_UP, THROW_GAP_DOWN = 0.15, 0.03 -- adaptive: up per "Slow down!", down per accepted throw
local THROW_GAP_MIN, THROW_GAP_MAX = 1.8, 4
local PAD_SETTLE = { 0.35, 1, 2 } -- "Stand on the throw platform!" after a teleport: retry after each of these
local HOME_WAIT = 1.5 -- after ThrowFinish, wait up to this long for the server to send you home
local POST_HOME = 0.5 -- then this long before jumping back to the pad (an instant jump got undone)
local TRAIN_STOP_WAIT = 1.5 -- after Train("stop"), wait this long for the bench to let go
local BUBBLE_DELAY = 0.15 -- hit a training bubble this long after it shows
local EQUIP_GAP = 2 -- at least this long between Equip Best presses
local EQUIP_EVERY = 30 -- press anyway this often
local SELL_GAP = 0.3 -- between single Sell calls
local UPGRADE_EVERY = 1.5
local UPGRADE_BACKOFF = 10 -- a purchase the server refused is not retried for this long
local CODE_GAP = 1.6 -- between RedeemCode calls ("Slow down a little!" at ~1/s)
local CODES_EVERY = 900 -- retry codes that have a cooldown this often
local GIFT_EVERY = 5
local EGG_EVERY = 10
local WATCHDOG = 25 -- a loop that has not moved its breadcrumb in this long is reported

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local player = Players.LocalPlayer

if getgenv and getgenv().pullDinoStop then
	getgenv().pullDinoStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[pulldino]", ...)
end

-- The strip is drained from a Heartbeat: a loop thread that writes to the window throws
-- "lacking capability Plugin" after its first task.wait.
local pending, lastSaid = nil, nil
local function say(msg, quiet)
	pending = msg
	if not quiet and msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

local firsts = {}
local function first(name, ...) -- one console line the first time an unproven branch runs
	if not firsts[name] then
		firsts[name] = true
		log("first " .. name, ...)
	end
end

local marks = {}
local function step(loop, what)
	marks[loop] = { what, os.clock() }
end

-- game -----------------------------------------------------------------------
local Remotes = ReplicatedStorage:WaitForChild("Remotes", 15)
local okMods, C, RemTable = pcall(function()
	return require(ReplicatedStorage.Shared.Config), require(ReplicatedStorage.Shared.Remotes)
end)
if not Remotes or not okMods then
	warn("[pulldino] the game's modules did not load:", C)
	return
end
local R = setmetatable({}, {
	__index = function(t, name)
		local r = Remotes:WaitForChild(name, 10)
		rawset(t, name, r)
		return r
	end,
})

-- InvokeServer has no timeout; a handler that never answers would park the loop forever.
local function invoke(remote, timeout, ...)
	local args = table.pack(...)
	local done, res = false, nil
	task.spawn(function()
		local okCall, r = pcall(remote.InvokeServer, remote, table.unpack(args, 1, args.n))
		res = okCall and r or nil
		done = true
	end)
	local dl = os.clock() + (timeout or REPLY_WAIT)
	while not done and os.clock() < dl do
		task.wait()
	end
	return res
end

-- MeterValue peaks where (t * cycles) % 1 == 0.5
local PEAK = 0.5 / C.Throw.MeterCyclesPerSecond
assert(C.MeterValue(PEAK) > 0.999 and C.MeterValue(PEAK + 0.2) < 0.9, "meter peak")

local function ticked(values)
	local set = {}
	for k, v in pairs(values) do
		if type(v) == "string" then
			set[v] = true
		elseif v then
			set[k] = true
		end
	end
	return set
end
assert(ticked({ "a", "b" }).b and ticked({ a = true }).a and not ticked({ a = false }).a, "ticked reads both shapes")

local SUFFIX = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }
local function fmt(n)
	n = tonumber(n) or 0
	local i = 1
	while math.abs(n) >= 1000 and i < #SUFFIX do
		n /= 1000
		i += 1
	end
	return ("%.3g"):format(n) .. SUFFIX[i]
end
assert(fmt(25000) == "25K" and fmt(1.19e9) == "1.19B" and fmt(100) == "100", "fmt")

local function attr(name)
	return player:GetAttribute(name)
end
local function money()
	return tonumber(attr("Money")) or 0
end
local function root()
	local ch = player.Character
	return ch and ch:FindFirstChild("HumanoidRootPart")
end

local function myPlot()
	local plots = workspace.Map:FindFirstChild("Plots")
	return plots and plots:FindFirstChild("Plot" .. tostring(attr("PlotId")))
end

-- world-fixed spots, read once (the map is not streamed; re-read if a part goes missing)
local spots = {}
local function spot(name)
	if spots[name] then
		return spots[name]
	end
	local p
	if name == "pad" then
		p = workspace.Map.ThrowArea.Platform.ThrowPad.Position + Vector3.new(0, 3, 0)
	elseif name == "stand" then
		p = workspace.Map.Market.SellStand:GetPivot().Position + Vector3.new(0, -4, 8) -- probed: SellAll took here
	else
		local plot = myPlot()
		local part = plot and plot.Training:FindFirstChild(name == "bench" and "TrainSpot" or "UpgradePlate")
		p = part and part.Position + Vector3.new(0, 3, 0)
	end
	spots[name] = p
	return p
end

local RARITIES = {}
for _, r in ipairs(C.Rarities) do
	RARITIES[#RARITIES + 1] = type(r) == "table" and (r.Id or r.Name) or tostring(r)
end

local stats = { throws = 0, perfect = 0, trained = 0, sold = 0, upgrades = 0, codes = 0, gifts = 0, eggs = 0 }
local best = { income = 0, text = "-" }

-- movement -------------------------------------------------------------------
local function glide(pos)
	local r = root()
	if not r then
		return false
	end
	local from = r.Position
	local dist = (pos - from).Magnitude
	local t0 = os.clock()
	local dur = dist / GLIDE_SPEED
	while true do
		local a = math.min((os.clock() - t0) / math.max(dur, 0.01), 1)
		r = root()
		if not r then
			return false
		end
		r.AssemblyLinearVelocity = Vector3.zero
		r.CFrame = CFrame.new(from:Lerp(pos, a))
		if a >= 1 then
			break
		end
		RunService.Heartbeat:Wait()
	end
	task.wait(TP_SETTLE)
	r = root()
	return r ~= nil and (r.Position - pos).Magnitude < TP_TOL
end

local function tp(pos)
	if not pos then
		return false
	end
	for i = 1, TP_TRIES do
		local r = root()
		if not r then
			return false
		end
		if (r.Position - pos).Magnitude < TP_TOL then
			return true
		end
		r.Anchored = false -- the bench anchors you; a teleport out of it must not carry that
		r.AssemblyLinearVelocity = Vector3.zero
		r.CFrame = CFrame.new(pos)
		task.wait(TP_SETTLE * i)
		r = root()
		if r and (r.Position - pos).Magnitude < TP_TOL then
			return true
		end
	end
	first("glide fallback", "a straight teleport was undone 3 times")
	return glide(pos)
end

-- mute -----------------------------------------------------------------------
-- The game's throw controller calls ThrowStart through the shared Remotes table whenever you stand on the
-- pad for 0.2s. A stub there answering the controller's own silent reason keeps it quiet with no hook;
-- our calls go to the real remote. Restored on stop.
local stub = {
	InvokeServer = function()
		return { Ok = false, Reason = "Stand on the throw platform!" }
	end,
}
local function muteThrow(on)
	RemTable.ThrowStart = on and stub or R.ThrowStart
end

-- throw ----------------------------------------------------------------------
local throwGap, lastStart = THROW_GAP, -1e9
local function throwOnce()
	step("farm", "to pad")
	if not tp(spot("pad")) then
		say("pad: the teleport did not hold")
		task.wait(1)
		return false
	end
	step("farm", "start")
	local wait = lastStart + throwGap - os.clock()
	if wait > 0 then
		task.wait(wait)
	end
	lastStart = os.clock()
	local s = invoke(R.ThrowStart)
	-- right after the bench (or any teleport) the server can still place you off the pad: retry standing still
	for _, d in ipairs(PAD_SETTLE) do
		if type(s) ~= "table" or s.Reason ~= "Stand on the throw platform!" then
			break
		end
		task.wait(d)
		tp(spot("pad"))
		lastStart = os.clock()
		s = invoke(R.ThrowStart)
	end
	if type(s) ~= "table" or not s.Ok then
		local why = type(s) == "table" and s.Reason or "no answer"
		if why == "Slow down!" then
			throwGap = math.min(throwGap + THROW_GAP_UP, THROW_GAP_MAX)
			say(("throw gap -> %.2fs"):format(throwGap), true)
			return false
		end
		say("throw refused: " .. tostring(why))
		if why == "Already throwing!" then
			R.ThrowFinish:FireServer() -- a throw left open by a stop mid-way
		end
		task.wait(0.5)
		return false
	end
	local t = s.Start + PEAK
	while workspace:GetServerTimeNow() < t do
		task.wait()
	end
	step("farm", "release")
	local r = invoke(R.ThrowRelease, REPLY_WAIT, t)
	if type(r) ~= "table" or not r.Ok then
		say("release failed: " .. tostring(type(r) == "table" and r.Reason or "no answer"))
		R.ThrowCancel:FireServer()
		task.wait(1)
		return false
	end
	if r.DinoId == nil then
		-- a free twirl (r.Spin) or the lucky board (r.Board): the release reply carries no dino and
		-- ThrowSpinDone's does. Finishing without it throws the dino away (15 lost before this was seen).
		local d = invoke(R.ThrowSpinDone)
		if type(d) == "table" and d.Ok then
			if r.Board and not firsts.board then
				first("board", HttpService:JSONEncode(d))
			end
			r = d
		else
			say("spin done refused: " .. tostring(type(d) == "table" and d.Reason or "no answer"))
		end
	end
	step("farm", "finish")
	local from = root() and root().Position
	R.ThrowFinish:FireServer()
	local w = os.clock()
	while from and root() and (root().Position - from).Magnitude < 20 and os.clock() - w < HOME_WAIT do
		task.wait()
	end
	stats.throws += 1
	throwGap = math.max(throwGap - THROW_GAP_DOWN, THROW_GAP_MIN)
	if r.Grade == "Perfect" then
		stats.perfect += 1
	end
	local line = ("%s %s%s (%s) %s/s, %s %s"):format(
		r.Grade or "?",
		r.Variant and r.Variant ~= "Normal" and (r.Variant .. " ") or "",
		tostring(r.Dino),
		tostring(r.Rarity),
		fmt(r.Income),
		tostring(r.ZoneName),
		fmt(r.Distance)
	)
	if (r.Income or 0) > best.income then
		best.income, best.text = r.Income, ("%s (%s) %s/s"):format(tostring(r.Dino), tostring(r.Rarity), fmt(r.Income))
	end
	say("throw " .. stats.throws .. ": " .. line)
	task.wait(POST_HOME)
	return true
end

-- train ----------------------------------------------------------------------
local training = false
local trainCons = {}
local function trainEvents(on)
	for _, c in ipairs(trainCons) do
		c:Disconnect()
	end
	table.clear(trainCons)
	if not on then
		return
	end
	table.insert(
		trainCons,
		R.TrainBubble.OnClientEvent:Connect(function(id)
			if training then
				task.delay(BUBBLE_DELAY, function()
					R.TrainBubbleHit:FireServer(id)
				end)
			end
		end)
	)
	table.insert(
		trainCons,
		R.TrainResult.OnClientEvent:Connect(function(res)
			if type(res) == "table" and (res.Gain or 0) > 0 then
				stats.trained += 1
			end
		end)
	)
end

local function trainFor(secs, alive)
	step("farm", "to bench")
	if not tp(spot("bench")) then
		say("bench: the teleport did not hold")
		task.wait(1)
		return
	end
	training = true
	R.Train:FireServer("start")
	say(("training %ds (power %s)"):format(secs, fmt(attr("ThrowPower"))))
	local dl = os.clock() + secs
	while alive() and os.clock() < dl do
		step("farm", "training")
		task.wait(0.25)
	end
	R.Train:FireServer("stop")
	training = false
	local w = os.clock()
	local r = root()
	while r and r.Anchored and os.clock() - w < TRAIN_STOP_WAIT do
		task.wait(0.05)
	end
	r = root()
	if r then
		r.Anchored = false
	end
end

-- sell -----------------------------------------------------------------------
local keepOn = { Mythic = true, Primal = true, Secret = true }
local sellEvery = 25

local function sellTrip()
	step("farm", "sell")
	invoke(R.DinoAction, REPLY_WAIT, "EquipBest") -- never sell something better than what is placed
	task.wait(0.5)
	local inv = invoke(R.GetInventory)
	if type(inv) ~= "table" then
		return
	end
	local bag, sellIds = 0, {}
	for _, d in ipairs(inv) do
		if (d.Slot or 0) == 0 then
			bag += 1
			local cfg = C.Dinos[d.Name]
			local rarity = cfg and cfg.Rarity
			if not d.Serial and not (cfg and cfg.NoSell) and rarity and not keepOn[rarity] then
				sellIds[#sellIds + 1] = d.Id
			end
		end
	end
	if #sellIds == 0 then
		return
	end
	if not tp(spot("stand")) then
		say("sell: the teleport did not hold")
		return
	end
	task.wait(0.3)
	local got, n = 0, 0
	if #sellIds == bag then
		local r = invoke(R.DinoAction, REPLY_WAIT, "SellAll")
		if type(r) == "table" and r.Ok then
			got, n = r.Money or 0, r.Count or #sellIds
		else
			say("sell all refused: " .. tostring(type(r) == "table" and r.Reason or "no answer"))
		end
	else
		for _, id in ipairs(sellIds) do
			local r = invoke(R.DinoAction, REPLY_WAIT, "Sell", id)
			first("sell one", type(r) == "table" and HttpService:JSONEncode(r) or tostring(r))
			if type(r) == "table" and r.Ok then
				got += r.Money or 0
				n += 1
			end
			task.wait(SELL_GAP)
		end
	end
	stats.sold += n
	if n > 0 then
		say(("sold %d dinos for %s (kept %d)"):format(n, fmt(got), bag - n))
	end
end

-- upgrade (the station's range is unproven; a refusal while affordable sends the farm to the plate) ----
local wantPlate = false
local backoff = {}

local function nextHarpoon()
	local owned = {}
	for id in tostring(attr("OwnedHarpoons") or ""):gmatch("[^,]+") do
		owned[id] = true
	end
	local top = 0
	for i, h in ipairs(C.Harpoons) do
		if owned[h.Id] then
			top = i
		end
	end
	return C.Harpoons[top + 1]
end

local function candidates(want)
	local out = {}
	if want.Station then
		local nxt = C.Training[(attr("StationTier") or 0) + 1]
		if nxt then
			out[#out + 1] = { kind = "station", price = nxt.Price, name = nxt.Name }
		end
	end
	if want.Harpoon then
		local h = nextHarpoon()
		if h then
			out[#out + 1] = { kind = "harpoon", price = h.Price, name = h.Id }
		end
	end
	if want.Slot then
		local slots = attr("PlotSlots") or 0
		local price = slots < C.PlotMaxSlots and C.PlotSlotPrices[slots + 1]
		if price then
			out[#out + 1] = { kind = "slot", price = price, name = "slot " .. (slots + 1) }
		end
	end
	table.sort(out, function(a, b)
		return a.price < b.price
	end)
	return out
end

local function buy(c)
	local r
	if c.kind == "station" then
		r = invoke(R.BuyStation)
	elseif c.kind == "harpoon" then
		r = invoke(R.ShopAction, REPLY_WAIT, "BuyHarpoon", c.name)
		if type(r) == "table" and r.Ok then
			invoke(R.ShopAction, REPLY_WAIT, "EquipHarpoon", c.name)
		end
	else
		r = invoke(R.ShopAction, REPLY_WAIT, "BuyPlotSlots")
	end
	return type(r) == "table" and r.Ok, type(r) == "table" and r.Reason
end

-- eggs -----------------------------------------------------------------------
local function eggState()
	local okJ, st = pcall(HttpService.JSONDecode, HttpService, attr("EggState") or "")
	return okJ and type(st) == "table" and st or nil
end

local function nests()
	local plot = myPlot()
	local folder = plot and plot:FindFirstChild("EggNests")
	local out = {}
	for _, n in ipairs(folder and folder:GetChildren() or {}) do
		out[#out + 1] = n
	end
	table.sort(out, function(a, b)
		return a.Name < b.Name
	end)
	return out
end

local eggErrand = nil -- a nest action refused from afar: the farm runs it at the nest
local function eggAction(kind, idx, nest)
	local r = invoke(R.Egg, REPLY_WAIT, kind, idx)
	first("egg " .. kind, type(r) == "table" and HttpService:JSONEncode(r) or tostring(r))
	if type(r) == "table" and r.Ok then
		stats.eggs += 1
		say(("egg %s, nest %d"):format(kind:lower(), idx))
		return true
	end
	if nest then
		eggErrand = { kind = kind, idx = idx, pos = nest:GetPivot().Position + Vector3.new(0, 3, 0) }
	end
	return false
end

local function eggPass()
	local st = eggState()
	if not st then
		return
	end
	if st.Done then
		local r = invoke(R.Egg, REPLY_WAIT, "Claim")
		first("egg claim", type(r) == "table" and HttpService:JSONEncode(r) or tostring(r))
		if type(r) == "table" and r.Ok then
			say("egg task done: +1 egg")
		end
		st = eggState() or st
	end
	local now = workspace:GetServerTimeNow()
	for i, n in ipairs(nests()) do
		local idx = n:GetAttribute("NestIndex") or i
		local placed, ready = n:GetAttribute("PlacedAt") or 0, n:GetAttribute("ReadyAt") or 0
		if placed > 0 and ready > 0 and now >= ready then
			eggAction("Hatch", idx, n)
		elseif placed == 0 and (st.Inv or 0) > 0 then
			if eggAction("Place", idx, n) then
				st.Inv -= 1
			end
		end
	end
end

-- loops ----------------------------------------------------------------------
local loops = {}
local function makeLoop(name, every, pass)
	local L = { on = false, gen = 0 }
	function L.set(state)
		L.on = state
		L.gen += 1
		if not state then
			marks[name] = nil
			return
		end
		local mine = L.gen
		local function alive()
			return L.on and L.gen == mine
		end
		task.spawn(function()
			while alive() do
				step(name, "pass")
				local okPass, err = pcall(pass, alive)
				if not okPass then
					warn("[pulldino]", name, "pass threw:", err)
					task.wait(1)
				end
				task.wait(every)
			end
		end)
	end
	loops[name] = L
	return L
end

-- the farm owns the character: throwing, training and every trip (sell, station plate, nest)
local farmWant = { throw = false, train = false, sell = false }
local throwsPerCycle, trainSecs = 10, 30
local cycleThrows, sinceSell = 0, 0
local farm = makeLoop("farm", 0, function(alive)
	if farmWant.sell and sinceSell >= sellEvery then
		sinceSell = 0
		sellTrip()
	end
	if wantPlate then
		wantPlate = false
		step("farm", "plate")
		if tp(spot("plate")) then
			task.wait(0.3)
			local okB, why = buy({ kind = "station" })
			say(okB and "station bought at the plate" or ("station refused at the plate: " .. tostring(why)))
			if okB then
				stats.upgrades += 1
			end
		end
	end
	if eggErrand then
		local e = eggErrand
		eggErrand = nil
		step("farm", "nest")
		if tp(e.pos) then
			task.wait(0.3)
			local r = invoke(R.Egg, REPLY_WAIT, e.kind, e.idx)
			first("egg at nest " .. e.kind, type(r) == "table" and HttpService:JSONEncode(r) or tostring(r))
		end
	end
	if farmWant.throw and (not farmWant.train or cycleThrows < throwsPerCycle) then
		if throwOnce() then
			cycleThrows += 1
			sinceSell += 1
		end
	elseif farmWant.train then
		trainFor(trainSecs, alive)
		cycleThrows = 0
	else
		task.wait(0.5)
	end
end)

local function setFarm()
	local on = farmWant.throw or farmWant.train
	muteThrow(farmWant.throw)
	trainEvents(farmWant.train)
	if not on and training then
		R.Train:FireServer("stop")
		training = false
	end
	if on ~= farm.on then
		farm.set(on)
	end
	if not on then
		say("idle")
	end
end

local equipState = { sig = nil, at = -99 }
local equip = makeLoop("equip", 1, function()
	local sig = ("%s|%s|%s"):format(tostring(attr("DinoCount")), tostring(attr("Backpack")), tostring(attr("PlotSlots")))
	local now = os.clock()
	if (sig ~= equipState.sig and now - equipState.at >= EQUIP_GAP) or now - equipState.at >= EQUIP_EVERY then
		local before = tonumber(attr("MoneyPerSec")) or 0
		equipState.sig, equipState.at = sig, now
		local r = invoke(R.DinoAction, REPLY_WAIT, "EquipBest")
		if type(r) == "table" and r.Ok and not r.Already then
			task.wait(0.8)
			local after = tonumber(attr("MoneyPerSec")) or 0
			say(("equip best: %s/s -> %s/s"):format(fmt(before), fmt(after)))
		end
	end
end)

local upWant = { Station = false, Harpoon = false, Slot = false }
local upgrade = makeLoop("upgrade", UPGRADE_EVERY, function()
	local cash = money()
	for _, c in ipairs(candidates(upWant)) do
		if c.price <= cash and os.clock() >= (backoff[c.kind] or 0) then
			local okB, why = buy(c)
			if okB then
				stats.upgrades += 1
				say(("bought %s %s for %s"):format(c.kind, c.name, fmt(c.price)))
			else
				backoff[c.kind] = os.clock() + UPGRADE_BACKOFF
				first("refused " .. c.kind, tostring(why))
				if c.kind == "station" and farm.on then
					wantPlate = true -- affordable and refused: try standing on the plate
				end
			end
			return -- one purchase a pass; the next pass re-reads cash
		end
	end
end)

local codesDone, codesAt = {}, -1e9
local codes = makeLoop("codes", 5, function(alive)
	if os.clock() - codesAt < CODES_EVERY then
		return
	end
	codesAt = os.clock()
	for code, def in pairs(C.Codes) do
		if not alive() then
			return
		end
		if not codesDone[code] then
			local r = invoke(R.RedeemCode, REPLY_WAIT, code)
			local why = type(r) == "table" and (r.Text or r.Reason) or "no answer"
			if type(r) == "table" and r.Ok then
				stats.codes += 1
				say(("code %s: %s"):format(code, tostring(why)))
			end
			if type(r) == "table" and (r.Ok or tostring(r.Reason):lower():find("already")) and not def.Cooldown then
				codesDone[code] = true -- one-time codes are never tried again this session
			end
			task.wait(CODE_GAP)
		end
	end
end)

local gifts = makeLoop("gifts", GIFT_EVERY, function()
	local claimed = {}
	for n in tostring(attr("GiftsClaimed") or ""):gmatch("%d+") do
		claimed[tonumber(n)] = true
	end
	-- the game's own gift panel times gifts from GiftStart on the server clock; PlayTime lags it (refused at the edge)
	local start = tonumber(attr("GiftStart"))
	local played = start and workspace:GetServerTimeNow() - start - 2 or 0
	for i, g in ipairs(C.Gifts) do
		if not claimed[i] and played >= g.At and os.clock() >= (backoff["gift" .. i] or 0) then
			local r = invoke(R.ClaimGift, REPLY_WAIT, i)
			if type(r) == "table" and r.Ok then
				stats.gifts += 1
				say(("gift %d: %s"):format(i, tostring(r.Text)))
			else
				backoff["gift" .. i] = os.clock() + 30
				first("gift refused", i, type(r) == "table" and r.Reason or "no answer")
			end
		end
	end
end)

local eggs = makeLoop("eggs", EGG_EVERY, eggPass)

-- watchdog -------------------------------------------------------------------
local watching = true
task.spawn(function()
	while watching do
		task.wait(5)
		for name, m in pairs(marks) do
			if loops[name] and loops[name].on and os.clock() - m[2] > WATCHDOG then
				warn(("[pulldino] %s stuck %ds at: %s"):format(name, os.clock() - m[2], m[1]))
				m[2] = os.clock()
			end
		end
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Pull a Dino", statusBar = true })
if not Window then
	watching = false
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "target")
local Farm = Tab:AddLeftGroupbox("Throw and train", "target")
local Dinos = Tab:AddLeftGroupbox("Dinos", "paw-print")
local Up = Tab:AddRightGroupbox("Upgrades", "trending-up")
local Free = Tab:AddRightGroupbox("Free stuff", "gift")

local function guarded(fn)
	return function(state)
		local okCb, err = pcall(fn, state)
		if not okCb then
			warn("[pulldino] toggle failed:", err)
		end
	end
end

Farm:AddToggle("Throw", {
	Text = "自动投掷（完美）",
	Tooltip = "传送到投掷垫并在计量精确峰值释放：每次完美投掷。开启时静音游戏自己的投掷控制器",
	Default = false,
	Callback = guarded(function(state)
		farmWant.throw = state
		setFarm()
	end),
})
Farm:AddToggle("Train", {
	Text = "自动训练",
	Tooltip = "在地块卧推上训练并点 x2 气泡。同时开启自动投掷时轮流：先下方投掷，再下方训练秒数",
	Default = false,
	Callback = guarded(function(state)
		farmWant.train = state
		setFarm()
	end),
})
Farm:AddInput("ThrowsPerCycle", {
	Text = "投掷后训练",
	Default = tostring(throwsPerCycle),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		throwsPerCycle = math.max(1, math.floor(tonumber(text) or throwsPerCycle))
	end,
})
Farm:AddInput("TrainSecs", {
	Text = "训练秒数",
	Default = tostring(trainSecs),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		trainSecs = math.max(5, math.floor(tonumber(text) or trainSecs))
	end,
})

Dinos:AddToggle("Equip", {
	Text = "自动装备最佳",
	Tooltip = "恐龙数量或地块槽位变化时，从任意位置按游戏的装备最佳",
	Default = false,
	Callback = guarded(equip.set),
})
Dinos:AddToggle("Sell", {
	Text = "自动出售背包",
	Tooltip = "每 N 次投掷：装备最佳，然后去出售台。永不卖下方勾选稀有度或带序列号的恐龙。出售报酬很低；这能保持背包清空",
	Default = false,
	Callback = guarded(function(state)
		farmWant.sell = state
	end),
})
Dinos:AddDropdown("Keep", {
	Text = "永不卖",
	Values = RARITIES,
	Default = { "Mythic", "Primal", "Secret" },
	Multi = true,
	Callback = function(picked)
		table.clear(keepOn)
		for name in pairs(ticked(picked)) do
			keepOn[name] = true
		end
	end,
})
Dinos:AddInput("SellEvery", {
	Text = "每 N 次投掷出售",
	Default = tostring(sellEvery),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		sellEvery = math.max(1, math.floor(tonumber(text) or sellEvery))
	end,
})

local function upToggle(idx, key, text, tip)
	Up:AddToggle(idx, {
		Text = text,
		Tooltip = tip,
		Default = false,
		Callback = guarded(function(state)
			upWant[key] = state
			local any = upWant.Station or upWant.Harpoon or upWant.Slot
			if any ~= upgrade.on then
				upgrade.set(any)
			end
		end),
	})
end
upToggle("Station", "Station", "Auto buy training station", "Next bench dino: more power per level, faster reps")
upToggle("Harpoon", "Harpoon", "Auto buy harpoon", "Next harpoon in the shop list (more luck), equipped straight away")
upToggle("Slot", "Slot", "Auto buy plot slot", "Next plot slot, up to the free maximum (slot 21 is Robux and never bought)")

Free:AddToggle("Codes", {
	Text = "自动兑换代码",
	Tooltip = "游戏配置中的每个兑换码，约每秒一个。冷却中的码每 15 分钟重试",
	Default = false,
	Callback = guarded(codes.set),
})
Free:AddToggle("Gifts", {
	Text = "自动领取时长礼物",
	Default = false,
	Callback = guarded(gifts.set),
})
Free:AddToggle("Eggs", {
	Text = "自动每日任务蛋",
	Tooltip = "日常任务完成时领取蛋，放入空巢，并在可孵化时孵化",
	Default = false,
	Callback = guarded(eggs.set),
})

local conns = {}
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
		local lucky = (attr("LuckyThrows") or 0) + (attr("LuckyThrows60") or 0) + (attr("LuckyThrows50") or 0)
		local zone = C.ZoneForDistance(tonumber(attr("BestDistance")) or 0)
		pcall(Window.SetStatus, Window, {
			{ "Cash", fmt(money()) .. " (" .. fmt(attr("MoneyPerSec")) .. "/s)" },
			{ "Power", fmt(attr("ThrowPower")) },
			{ "Zone", zone and zone.Name or "-" },
			{ "Throws", stats.throws .. " (" .. stats.perfect .. " perfect)" },
			{ "Best", best.text },
			{ "Lucky", lucky },
			{ "Bought", stats.upgrades },
			{ "Now", note },
		})
	end)
)

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("PullADino", {})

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
	farmWant.throw, farmWant.train, farmWant.sell = false, false, false
	setFarm() -- hands ThrowStart back to the game's controller, stops the bench
	for _, L in pairs(loops) do
		L.set(false)
	end
	watching = false
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
	local r = root()
	if r then
		r.Anchored = false
	end
end

Library:OnUnload(function()
	stopAll()
	getgenv().pullDinoStop = nil
end)

getgenv().pullDinoStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().pullDinoStop = nil
end
