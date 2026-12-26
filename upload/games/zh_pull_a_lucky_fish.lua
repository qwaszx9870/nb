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

--[[ Pull a Lucky Fish -- auto fish with none of the cast sequence (112781315318195)

     FISH   : casts, waits out the server's timer, collects. No charge bar, no flight,
              no camera takeover, no chase, no clicking. Your character stands still and
              stays yours -- unanchored, walkable, camera untouched.
              "Minimum rarity" rerolls the cast until the fish is one you want. Rolling is
              cheap -- the fish is decided when ThrowData answers, and each call replaces
              the pending one -- so a filter spends a few round trips up front to put the
              12s wait on the fish you asked for instead of the first thing the server
              picked. "Max rerolls" is that budget.
              "Fast casts" rerolls the slow ones instead: every bonus row on a roll is
              ~3.8s more the server makes you wait, and a reroll costs one round trip.
     TRAIN  : fires Train on the server's own cooldown. The server acts on the dumbbell
              you HOLD, so the script equips it for you -- and clears the anchor that
              equipping normally puts on you, which is the part that made holding it
              cost anything. You keep walking and keep fishing; teardown puts it away.
     X2     : claims the x2 / x4 click bonus the moment it pops, by firing the game's
              own button. Works whether you train by hand or with TRAIN on.
     PLOT   : collect cash off every stand you own (the game's own Owner check, not a
              hardcoded path), fire Equip Best whenever the game's own plan differs from
              what's placed, level placed fish by fastest payback, and sell everything
              under a rarity floor -- through the game's server-side auto-sell if you
              own the unlock, by hand if you don't.

     The whole fishing loop is client-authoritative: ThrowData rolls the fish server-side
     and hands you the result up front, the sequence you normally sit through is your own
     client animating that result, and GetFishToRecive is what actually banks it. So the
     script is three calls and a sleep.

     The sleep is not optional. Probed: collecting immediately never pays, and re-asking
     for 21s does not help either -- the server times the cast and a "done" broadcast that
     arrives early voids it, so this script sends no stage broadcasts at all. Waiting ~12s
     and collecting once pays every time. That is roughly double doing it by hand, and it
     shrinks as you buy Throw/Roll speed: the wait is computed per cast from the game's own
     getExpectedFishTime, then tuned against what the server actually accepts.

     AFK    : on by default -- nudges the idle kick away, rejoins on a disconnect.

     RightControl rolls it up to a bare Zegion pill, RightAlt hides it outright.
     Stop: getgenv().luckyFishStop() ]]

-- config ---------------------------------------------------------------------
-- Throw accuracy, 0..1. ThrowAccuracy.rate() calls >= 0.93 PERFECT, and the rating is
-- read off this number alone -- there is no bar to hit, so there is no reason to send
-- anything else. Exposed in the panel only because a game update could start checking
-- the distribution and a run of 1.00s would be the tell.
local POWER = 0.97
-- Added to whatever getExpectedFishTime says. The server's clock started before ours did
-- (it rolled the fish during the round trip), so a wait measured from our side is always
-- a little short. Raise it if casts start needing a second collect.
local MARGIN = 0.75
-- Never wait less than this however low the estimate goes. A rod fast enough to make the
-- estimate silly is a rod the server still times.
local WAIT_MIN = 3
-- Used when getExpectedFishTime can't be reached (a game update moved it). Measured
-- floor on a starter rod was ~12s.
local WAIT_FALLBACK = 13
-- Not ripe yet: keep asking on this beat for up to RIPEN_CAP seconds before writing the
-- cast off. A nil from GetFishToRecive is "too early", not a refusal -- the probe took a
-- fish at t+14.2 after the same call returned nil at t+12. An undershoot costs up to one
-- POLL of dead time, so keep it short; 1.5 was wasting ~0.75s on every miss.
local POLL = 0.5
local RIPEN_CAP = 12
-- A boss gets a countdown and a fight on the client that getExpectedFishTime doesn't
-- count, so if the server times that too the normal cap gives up on it. A boss is worth
-- the extra wait; a boss that doesn't pay by then says so in the console.
local BOSS_RIPEN_CAP = 40
-- The tuner. Paid on the first ask -> the wait was long enough, try 3% less next time.
-- Needed extra polls -> we undershot, give the estimate back what it cost us. Descending
-- from above costs one slow cast to find the floor; climbing from below costs a voided
-- cast per step.
local SHRINK, FACTOR_MIN = 0.97, 0.6
-- Red's :Await() has no timeout. A handler that never returns parks the thread forever,
-- and a parked farm thread looks exactly like a dead one.
local CALL_TIMEOUT = 10
local STUCK_AFTER = 45 -- watchdog: no progress for this long prints where it stopped

-- Re-rolling. ThrowData hands back the fish and its mutation up front, costs ~0.06s, and
-- replaces whatever was pending -- nothing is spent until you wait and collect. So a
-- filter is free: roll until the fish is one you want, and only then pay the 12s. The cap
-- exists because a filter nobody can satisfy would otherwise never cast at all; hitting
-- it takes whatever is pending, since an earlier roll cannot be got back.
-- Every roll costs its round trip (~0.06s) and they all happen before the wait, so the
-- cap is what a filter can spend: 25 is ~1.5s against a ~12s wait. The panel's
-- "Max rerolls" writes it live.
local REROLL_CAP = 25
-- Extra pause between rolls on top of the round trip. 0 = back to back, which halves a
-- filter's cost against the old 0.1. Raise it if rerolls start ending in "stopped
-- answering mid-reroll" -- that is the server throttling, and it is the only tell.
local REROLL_GAP = 0

-- Fast casts. The server's timer (getExpectedFishTime) adds SpinDurationMin / rollSpeed^2
-- (~3.8s on no upgrades) per slot row and 1.9s per mutation row, and every roll arrives
-- with its rows attached -- so the wait is known before you pay it. With no rarity filter,
-- reroll anything slower than the one-row floor by more than FAST_SLACK, free inside the
-- wait and up to FAST_CAP past it. Unproven half: the probe only saw two rolls with the
-- same wait, so whether the server times the PENDING roll or the first one is open -- if
-- it's the first, this buys nothing and the collect's poll absorbs the difference.
-- The rows are bonus drops (luck, gem packs), so this trades those for fish/min; a
-- mutated, beast, boss or golden roll is always kept.
local FAST_CAP = 8
local FAST_SLACK = 0.5

-- Auto upgrade. A level pays for itself in ~5 * 1.2^L / (mutation x cash multiplier)
-- seconds whatever the fish (the base earnings cancel out), so this is the one knob: stop
-- when payback passes it, and cash goes to rods/rebirth instead. Seconds; the panel
-- takes minutes.
local UPGRADE_PAYBACK = 30 * 60
-- Never level a fish past this. The panel's slider writes it live (1-75). 20 is where
-- payback is still ~3 min before multipliers; past it each level costs 1.5x the last.
local UPGRADE_MAX_LEVEL = 20
local UPGRADE_GAP = 0.2 -- between fires; the profile needs a beat to show the new level
local UPGRADE_POLL = 1 -- nothing affordable: look again after this

-- Anti-AFK: a synthetic click this often. Roblox's idle kick is at 20 min and Idled fires
-- at ~2, so anything under a few minutes is plenty; the beat only covers clients where
-- Idled doesn't fire.
local AFK_BEAT = 60
-- After an ErrorPrompt (kick, disconnect, server shutdown), wait this long before rejoining
-- so the prompt's own teardown doesn't race the teleport.
local REJOIN_DELAY = 3

-- Equip best: how often to compare the game's own plan against the plot. Cheap -- it's
-- local data -- and it is what places a new catch within seconds instead of on a 10s beat.
local EQUIP_CHECK = 2

-- Plot. Collecting is one remote per stand with cash on it; three seconds is far below
-- any stand's fill time and keeps the sweep cheap. The gap between fires is there because
-- a server that debounces per player pays once for a whole plot fired in one frame.
local COLLECT_POLL = 3
local COLLECT_GAP = 0.05
-- Selling by hand (no auto-sell unlock): one remote per inventory entry, paced so a long
-- inventory doesn't arrive as one burst.
local SELL_POLL = 5
local SELL_GAP = 0.1

-- Training. The server sets the cadence through LastTrained, and once the dumbbell is in
-- hand the game's own Equipped loop fires Train every frame anyway -- so this poll can't
-- make reps faster; it only keeps the tool held and the anchor off. Don't lower it: at 0
-- the fires during one round trip count as "ignored" and trip TRAIN_DEAF.
local TRAIN_POLL = 0.1
-- Gym events. TrainingHandler multiplies a rep by the buff while you stand within 40
-- studs of a GymEventTrainingZone (x1.5 up to x5), or x1.5 within 25 of a Mini Gym
-- (one rises every ~15 min for 5 min). Aim well inside both.
local GYM_REACH = 15
-- Fires against a LastTrained that never moves this many times before saying so. The
-- server ignoring us is the one failure that looks exactly like working.
local TRAIN_DEAF = 30

-- setup ----------------------------------------------------------------------
if getgenv and getgenv().luckyFishStop then
	getgenv().luckyFishStop() -- a re-paste must not stack a second panel and loop
end

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

-- Every game module behind a pcall: an update that moves one should say so in the panel
-- rather than throw a stack trace with none of our code in it.
local function grab(path)
	local ok, mod = pcall(function()
		return require(path)
	end)
	return ok and mod or nil
end

local Remotes = grab(RS.shared.Remotes)
local CPD = grab(RS.client.ClientPlayerData)
local InvCfg = grab(RS.shared.config.InventoryConfig)
local expectedFishTime = grab(RS.shared.util.getExpectedFishTime)
local FishConfig = grab(RS.shared.config.FishConfig)
local rarityConfig = grab(RS.shared.config.rarityConfig)
local TrainToolConfig = grab(RS.shared.config.TrainToolConfig)
local EquipBestConfig = grab(RS.shared.config.EquipBestConfig)
local ConvertValue = grab(RS.shared.util.ConvertValue)
local FishEarnings = grab(RS.shared.util.FishEarnings)
local getBossPool = grab(RS.shared.util.getBossPool)
local getPlayerPoolLuck = grab(RS.shared.util.getPlayerPoolLuck)
local getRodEnchantBonus = grab(RS.shared.util.getRodEnchantBonus)
-- The client's mirror of the gym event (buff + Mini Gym). Start() is guarded by the module
-- itself, so calling it when the game already has is a no-op, not a second listener.
local GymEventState = grab(RS.client.GymEventState)
if GymEventState and GymEventState.Start then
	pcall(GymEventState.Start)
end
local EquipBestPlan = grab(RS.shared.util.EquipBestPlan)
-- InitSystems writes the live UECS instance onto every system module, so requiring one is
-- how you get at the component registry without a getgc scan. Any system would do; this
-- is the one whose components we want.
local CollectCashDetector = grab(RS.shared.UECS.Systems.Client.CollectCashDetector)
local ecs = CollectCashDetector and CollectCashDetector.UECS or nil

if not Remotes or not Remotes.ThrowData or not Remotes.GetFishToRecive then
	warn("[fish] Remotes.ThrowData / GetFishToRecive missing -- the game moved its net layer")
	return
end

local running = true -- cleared by stopAll, so a re-paste does not stack watchdogs

-- world ----------------------------------------------------------------------
-- Red's :Call():Await() returns (ok, value) and yields unbounded. Run it on its own
-- thread and give up on a clock: the abandoned thread is harmless, it writes to locals
-- nobody reads.
local function callTimed(fn, timeout)
	local done, a, b = false, nil, nil
	task.spawn(function()
		local ok, r1, r2 = pcall(fn)
		if ok then
			a, b = r1, r2
		end
		done = true
	end)
	local dead = os.clock() + (timeout or CALL_TIMEOUT)
	while not done and os.clock() < dead do
		task.wait()
	end
	if not done then
		return nil, nil
	end
	return a, b
end

local function throwData(power)
	return callTimed(function()
		return Remotes.ThrowData:Call(power, nil):Await()
	end)
end

local function collect()
	return callTimed(function()
		return Remotes.GetFishToRecive:Call():Await()
	end)
end

-- Reports whether it could READ, not just the number. Failing open to 0 would read as
-- "inventory empty" and quietly invert the full-inventory gate.
local function fishCount()
	if not CPD or not CPD.isPlayerDataLoaded or not CPD.serverProfile or not InvCfg then
		return nil
	end
	local ok, n = pcall(function()
		return InvCfg.countFish(CPD.serverProfile:getState())
	end)
	return ok and n or nil
end

local function profile()
	if not CPD or not CPD.serverProfile then
		return nil
	end
	local ok, state = pcall(function()
		return CPD.serverProfile:getState()
	end)
	return ok and state or nil
end

-- The server almost certainly gates on this same function -- it lives in shared and
-- nothing on the client requires it. Fed with the roll the server just handed us, so it
-- picks up rod, floats, potions and speed upgrades without knowing any of them exist.
-- bare = the same throw with no slot rows: the one-row floor a fast roll is judged against.
local function expectedFor(data, bare)
	if not expectedFishTime or type(data) ~= "table" then
		return WAIT_FALLBACK
	end
	local info = type(data.ThrowInfo) == "table" and data.ThrowInfo or data
	local state = profile()
	local ok, secs = pcall(function()
		return expectedFishTime({
			player = player,
			throwSpeed = state and state.throwSpeed or nil,
			throwDistance = info.ThrowDistance,
			biomeId = type(info.DestinationBiom) == "table" and info.DestinationBiom.id or nil,
			fishName = data.FishDropName,
			-- firstDiscovery is the server's to know; leaving it nil picks the slower
			-- roll tier, which errs towards waiting long enough.
			slots = not bare and (data.SlotDrops or info.SlotDrops) or nil,
			bonusSlots = not bare and (data.BonusSlotDrops or info.BonusSlotDrops) or nil,
		})
	end)
	if ok and type(secs) == "number" and secs > 0 then
		return secs
	end
	return WAIT_FALLBACK
end

-- filter ------------------------------------------------------------------------
-- Built from the game's own configs, so a balance patch that adds a rarity or renames a
-- fish is picked up without an edit here.
local RARITIES = {}
if rarityConfig then
	for id, r in pairs(rarityConfig) do
		if type(r) == "table" and r.id then
			table.insert(RARITIES, { id = r.id, power = tonumber(r.power) or 0 })
		end
	end
	table.sort(RARITIES, function(a, b)
		return a.power < b.power
	end)
end

local ANY = "Any" -- first row of the dropdown, and the off switch

local function rarityNames()
	local out = { ANY }
	for _, r in ipairs(RARITIES) do
		table.insert(out, r.id)
	end
	return out
end

-- The floor, as a power number rather than a name: rarity ids are a set, but power is an
-- order, and "this tier and anything rarer" is the only ranking anyone actually wants.
-- 0 means no floor -- take the first roll.
local minPower = 0
local keepMutated = false

local function powerOf(rarityId)
	for _, r in ipairs(RARITIES) do
		if r.id == rarityId then
			return r.power
		end
	end
	return nil
end

local function rarityOf(fishName)
	if not FishConfig or type(fishName) ~= "string" then
		return nil
	end
	local entry = FishConfig[fishName]
	local r = entry and entry.Rarity
	return type(r) == "table" and r.id or nil
end

local function mutationOf(data)
	local info = type(data.ThrowInfo) == "table" and data.ThrowInfo or data
	local m = info.Mutation or data.Mutation
	return type(m) == "string" and m ~= "" and m or nil
end

-- No floor and mutations not wanted -> everything matches and the reroll loop never runs.
-- That is the off switch: "Any" means no filtering, not "filter everything out".
local function filtering()
	return keepMutated or minPower > 0
end

local function matches(data)
	if type(data) ~= "table" then
		return true
	end
	-- Bosses and beasts are always a match. They roll 1 in ~1M / (luck x 0.75) and a boss
	-- also spends the server's shared stock (RollClass.rollBoss -> BossFishStockModule),
	-- so rerolling one away -- which "keep mutated" alone used to do to every unmutated
	-- boss -- throws out the rarest thing in the game.
	if data.IsBoss == true or data.IsBeast == true then
		return true
	end
	if keepMutated and mutationOf(data) then
		return true -- a mutated fish is taken whatever tier it is
	end
	if minPower <= 0 then
		return not keepMutated -- mutations-only: a plain fish is not a match
	end
	local power = powerOf(rarityOf(data.FishDropName))
	-- A fish the config doesn't know is taken rather than rerolled forever: an unknown
	-- name is far more likely to be a game update than a fish you didn't want.
	return power == nil or power >= minPower
end

local fastCasts = false

-- Worth keeping whatever it costs in wait: the extra rows ARE the prize.
local function precious(data)
	return mutationOf(data) ~= nil or data.IsBeast == true or data.IsBoss == true or data.IsGolden == true
end

-- Should the reroll loop stop on this roll? A filter decides alone when one is set --
-- speed never throws away a match. Otherwise Fast casts keeps anything near the floor.
local function keep(data)
	if type(data) ~= "table" then
		return true
	end
	if filtering() then
		return matches(data)
	end
	if not fastCasts or precious(data) then
		return true
	end
	return expectedFor(data) <= expectedFor(data, true) + FAST_SLACK
end

-- Your odds per roll and what's left in stock, the same way the game's Inspect panel
-- works them out: getBossPool with your pool luck + BossHunter enchant, stock from the
-- fishStocks JSON the server keeps on ReplicatedStorage. Stock 0 = no boss for anyone
-- until it restocks (BossFishConfig: 10 every 15h), however much you roll.
local function bossOdds()
	if not (getBossPool and getPlayerPoolLuck) then
		return nil
	end
	local ok, pool = pcall(function()
		local hunter = getRodEnchantBonus and getRodEnchantBonus(player, "BossHunter") or 0
		return getBossPool(getPlayerPoolLuck(player), hunter)
	end)
	if not ok or type(pool) ~= "table" then
		return nil
	end
	local stocks = {}
	pcall(function()
		stocks = game:GetService("HttpService"):JSONDecode(RS:GetAttribute("fishStocks"))
	end)
	local parts = {}
	for _, b in ipairs(pool) do
		local stock = type(stocks) == "table" and tonumber(stocks[b.Name]) or nil
		table.insert(
			parts,
			("%s 1 in %s, stock %s"):format(tostring(b.DisplayName or b.Name), tostring(b.OneIn), tostring(stock or "?"))
		)
	end
	return #parts > 0 and table.concat(parts, " | ") or "no bosses in the pool"
end

-- farm ------------------------------------------------------------------------
-- Loop threads never write to the panel. A resumed thread comes back with reduced
-- capability, so the first write lands and every one after a task.wait throws "lacking
-- capability Plugin" -- the window lives in the hidden GUI, which is the part that needs
-- it. A Heartbeat connection drains this instead; the engine calls that with our own
-- identity.
local pending, pendingQuiet = nil, false

local function post(msg) -- worth a console line
	pending, pendingQuiet = msg, false
end

local function status(msg) -- panel only; anything a loop says every pass
	pending, pendingQuiet = msg, true
end

local mark, markAt = "idle", os.clock()
local function step(where)
	mark, markAt = where, os.clock()
end

local farm =
	{ on = false, gen = 0, power = POWER, cap = REROLL_CAP, factor = 1, casts = 0, caught = 0, rolls = 0, last = "-" }

-- Forward-declared: the loop switches the toggle off when it gives up, and a row built
-- further down cannot be an upvalue of a function written above it otherwise.
local fishToggle

local function inventoryFull()
	local n, limit = fishCount(), InvCfg and InvCfg.FishLimit or nil
	if not n or not limit then
		return false -- can't read: fail open, the server refuses for us
	end
	return n >= limit
end

local function sleepAlive(secs, alive)
	local dead = os.clock() + secs
	while os.clock() < dead do
		if not alive() then
			return false
		end
		local left = dead - os.clock()
		status(("waiting %.1fs -- %s"):format(left, farm.last))
		task.wait(math.min(0.25, left))
	end
	return true
end

-- One cast, start to bank. Returns false when the loop should stop.
local function oneCast(alive)
	if inventoryFull() then
		farm.stopReason =
			("inventory full (%d/%d) -- sell or deposit, then start again"):format(fishCount() or 0, InvCfg.FishLimit)
		return false
	end

	-- Client-authoritative, both of them: this is the same pair the game's own controller
	-- fires when you walk onto the pier and start a cast.
	pcall(function()
		Remotes.SetThrowZoneState:Fire(true)
	end)
	pcall(function()
		Remotes.SetFishState:Fire(true)
	end)

	step("cast / ThrowData")
	local ok, data = throwData(farm.power)
	if not ok or type(data) ~= "table" then
		pcall(function()
			Remotes.SetFishState:Fire(false)
		end)
		post("ThrowData refused or timed out -- are you in a fishing zone?")
		task.wait(3)
		return true
	end

	-- Rerolls, all of them before the wait starts. Each ThrowData replaces the pending
	-- fish, so this has to stop ON a match: there is no going back to a roll you passed
	-- over. (A reroll doesn't restart the server's timer -- probed -- so rolling through
	-- the wait would be free; that was tried and rolled back, so the cap is the budget.)
	local rolls = 1
	local cap = filtering() and farm.cap or FAST_CAP
	while alive() and rolls < cap and not keep(data) do
		status(("rerolling %d/%d -- last %s (%.1fs)"):format(rolls, cap, tostring(data.FishDropName), expectedFor(data)))
		if REROLL_GAP > 0 then
			task.wait(REROLL_GAP)
		end
		local ok2, next_ = throwData(farm.power)
		if not ok2 or type(next_) ~= "table" then
			-- Refused or timed out. Whatever the last accepted roll was is still the
			-- pending one, so keep it rather than rolling into a rate limit.
			post("ThrowData stopped answering mid-reroll -- taking what's pending")
			break
		end
		data = next_
		rolls += 1
	end
	if filtering() and not matches(data) then
		post(("no match in %d rolls -- taking %s"):format(rolls, tostring(data.FishDropName)))
	end
	farm.rolls += rolls

	farm.casts += 1
	local rolled = tostring(data.FishDropName or "?")
	local info = type(data.ThrowInfo) == "table" and data.ThrowInfo or data
	local mutation = info.Mutation or data.Mutation
	farm.last = mutation and (mutation .. " " .. rolled) or rolled
	local isBoss = data.IsBoss == true
	if isBoss or data.IsBeast == true then
		-- Rare enough that every one deserves a console line, paid or not.
		post(("%s rolled: %s -- waiting it out"):format(isBoss and "BOSS" or "BEAST", farm.last))
	end

	local base = expectedFor(data)
	local wait = math.max(WAIT_MIN, base * farm.factor + MARGIN)
	step("cast / waiting " .. rolled)
	if not sleepAlive(wait, alive) then
		-- Toggled off mid-wait. The roll stays pending server-side and the next cast's
		-- collect picks it up, so there is nothing to rescue here -- just don't leave the
		-- server thinking we are still mid-cast.
		pcall(function()
			Remotes.SetFishState:Fire(false)
		end)
		return false
	end

	step("cast / collect " .. rolled)
	local before = fishCount()
	local extra, tries = 0, 0
	while alive() do
		tries += 1
		local ok2, got = collect()
		local paid = type(got) == "table" and got.Fish ~= nil
		if not paid and before then
			local now = fishCount()
			paid = now ~= nil and now > before -- belt and braces: the count is the truth
		end
		if paid then
			farm.caught += 1
			if tries == 1 then
				farm.factor = math.max(FACTOR_MIN, farm.factor * SHRINK)
			end
			post(
				("caught %s  (%d/%d casts, %d rolls, wait %.1fs)"):format(
					farm.last,
					farm.caught,
					farm.casts,
					farm.rolls,
					wait + extra
				)
			)
			break
		end
		if not ok2 and got == nil and tries > 1 then
			-- the call itself is failing, not the timing
			farm.stopReason = "GetFishToRecive stopped answering -- stopped"
			pcall(function()
				Remotes.SetFishState:Fire(false)
			end)
			return false
		end
		if isBoss and extra >= BOSS_RIPEN_CAP then
			-- Not the estimate's fault, so the tuner is left alone.
			warn(("[fish] BOSS %s never paid after %.0fs -- the server wants more than a wait"):format(rolled, wait + extra))
			break
		elseif not isBoss and extra >= RIPEN_CAP then
			-- Never ripened. Either the roll was voided or the estimate is badly short;
			-- give the wait back what this cast cost and move on rather than spinning.
			farm.factor = math.min(2.5, farm.factor + RIPEN_CAP / math.max(base, 1))
			post(("cast did not pay after %.0fs -- lengthening the wait"):format(wait + extra))
			break
		end
		status(("ripening %.0fs over -- %s"):format(extra, farm.last))
		task.wait(POLL)
		extra += POLL
	end

	pcall(function()
		Remotes.SetFishState:Fire(false)
	end)
	return true
end

local function setFarm(state)
	farm.gen += 1
	local mine = farm.gen
	farm.on = state
	if not state then
		post(("stopped -- %d caught in %d casts"):format(farm.caught, farm.casts))
		return
	end
	if not CPD or not CPD.isPlayerDataLoaded then
		farm.on = false
		post("player data hasn't loaded yet -- wait a few seconds and try again")
		return
	end
	post("fishing")
	task.spawn(function()
		local function alive()
			return farm.on and farm.gen == mine and running
		end
		while alive() do
			if not oneCast(alive) then
				break
			end
		end
		-- Only the current generation may flip the switch off: an old thread finishing
		-- must not kill a run that has since been restarted.
		if farm.gen == mine then
			farm.on = false
			step("idle")
			local reason = farm.stopReason
			farm.stopReason = nil
			-- Set() re-enters the callback, whose off branch posts "stopped" -- so the
			-- reason has to be written after it, or it gets overwritten a frame later.
			pcall(function()
				fishToggle:Set(false)
			end)
			if reason then
				post(reason)
			end
		end
	end)
end

-- training ---------------------------------------------------------------------
-- Equipping a dumbbell does two things: it anchors your HumanoidRootPart, and it starts a
-- client loop that fires Train whenever the server's LastTrained cooldown has expired.
--
-- Firing Train with the tool in the backpack was the plan and the server ignores it --
-- it acts on what you HOLD, like every other place remote in these games. So the tool
-- goes into your hand, and the half that actually costs you (the anchor) is undone: the
-- Equipped handler writes Anchored once and nothing re-asserts it, so clearing it sticks.
-- You keep walking, keep fishing, and never touch the hotbar.
local trainer = { on = false, gen = 0, fired = 0, gym = false, home = nil }

local function strengthOf(name)
	local cfg = TrainToolConfig and TrainToolConfig[name]
	return type(cfg) == "table" and tonumber(cfg.AddStrength) or nil
end

-- By name against the game's own config, so a dumbbell added in a patch is found without
-- an edit here. The strongest one wins -- a rep is worth its AddStrength, so holding the
-- first one found could be training at a fraction of what you own.
local function trainTool()
	local char = player.Character
	local bp = player:FindFirstChildOfClass("Backpack")
	local best, bestStr
	for _, where in ipairs({ char, bp }) do
		if where then
			for _, tool in ipairs(where:GetChildren()) do
				if tool:IsA("Tool") then
					local str = strengthOf(tool.Name)
					-- No config (a game update moved it): fall back on the naming, which
					-- every one of the seventeen follows.
					if not TrainToolConfig and (tool.Name:match("Dumbbell") or tool.Name:match("TrainTool")) then
						str = 0
					end
					if str and (not bestStr or str > bestStr) then
						best, bestStr = tool, str
					end
				end
			end
		end
	end
	return best
end

-- Only the ACTIVE dumbbell (profile.trainingTool) exists as a Tool; the rest wait in the
-- inventory as Category "TrainingTool" rows, which is why the one in your backpack can be
-- the weak one. EquipTrainingTool swaps (secureChangeTrainingTool) -- free, no cost.
-- Returns the name it asked for, or nil when you already hold the best.
local function equipBestDumbbell()
	local state = profile()
	if not state or not Remotes.EquipTrainingTool then
		return nil
	end
	local best, bestStr = state.trainingTool, strengthOf(state.trainingTool) or -1
	for key, entry in pairs(state.inventory or {}) do
		if type(entry) == "table" and entry.Category == "TrainingTool" then
			local name = entry.ConfigName or key
			local str = strengthOf(name)
			if str and str > bestStr then
				best, bestStr = name, str
			end
		end
	end
	if best == state.trainingTool or type(best) ~= "string" or best == "" then
		return nil
	end
	pcall(function()
		Remotes.EquipTrainingTool:Fire(best)
	end)
	return best
end

-- Where a rep is worth the most right now: the gym-event zone while its buff is up, the
-- Mini Gym while one has risen, whichever multiplies more. Read the way TrainingHandler's
-- estimateGymMultiplier reads it, so it's the same answer the game gives.
local function gymSpot()
	local state = GymEventState and GymEventState.Get and GymEventState.Get()
	if type(state) ~= "table" then
		return nil
	end
	local pos, mult = nil, 1
	local buff = state.buff
	if type(buff) == "table" and (tonumber(buff.multiplier) or 1) > mult then
		-- Nearest zone part: a far one may not be streamed in, a near one always is.
		local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		local bestD
		for _, p in ipairs(game:GetService("CollectionService"):GetTagged("GymEventTrainingZone")) do
			if p:IsA("BasePart") then
				local d = hrp and (hrp.Position - p.Position).Magnitude or 0
				if not bestD or d < bestD then
					pos, bestD, mult = p.Position, d, tonumber(buff.multiplier)
				end
			end
		end
	end
	local mini = state.miniGym
	if type(mini) == "table" and (tonumber(mini.multiplier) or 1) > mult then
		local p = mini.pivot
		local at = typeof(p) == "CFrame" and p.Position
			or typeof(p) == "Vector3" and p
			or typeof(p) == "Instance" and p:IsA("BasePart") and p.Position
			or nil
		if at then
			pos, mult = at, tonumber(mini.multiplier)
		end
	end
	return pos, mult
end

-- Back to where you were before the gym pulled you away. Called when the buff ends and
-- on every way out, so training never strands you at a gym.
local function goHome()
	local char = player.Character
	if trainer.home and char then
		pcall(function()
			char:PivotTo(trainer.home)
		end)
	end
	trainer.home = nil
end

-- Puts the dumbbell in hand and takes the anchor back off. Returns the tool, or nil if
-- there is nothing to hold -- which is a real answer: you may not own one yet.
local function holdTool()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local tool = trainTool()
	if not (char and hum and tool) then
		return nil
	end
	if tool.Parent ~= char then
		pcall(function()
			hum:EquipTool(tool)
		end)
	end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if hrp and hrp.Anchored then
		hrp.Anchored = false
	end
	return tool
end

-- Put it away again on stop. The game's Unequipped handler tears down its own loop but
-- does not clear the anchor it set, so leaving without this can strand you standing still.
local function dropTool()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		pcall(function()
			hum:UnequipTools()
		end)
	end
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if hrp and hrp.Anchored then
		hrp.Anchored = false
	end
end

local function setTrain(state)
	trainer.gen += 1
	local mine = trainer.gen
	trainer.on = state
	if not state then
		dropTool()
		goHome()
		post(("training off -- %d reps"):format(trainer.fired))
		return
	end
	if not Remotes.Train then
		trainer.on = false
		post("this build has no Train remote -- the game moved it")
		return
	end
	local swapped = equipBestDumbbell()
	if not trainTool() and not swapped then
		trainer.on = false
		post("no dumbbell in your backpack -- buy one first")
		return
	end
	post(swapped and ("training -- switched to %s, your strongest"):format(swapped) or "training")
	task.spawn(function()
		local seen, deaf = nil, 0
		local told = false
		local nextBest = os.clock() + 10
		while trainer.on and trainer.gen == mine and running do
			-- A dumbbell bought mid-session lands in the inventory, not in your hand.
			if os.clock() >= nextBest then
				nextBest = os.clock() + 10
				local name = equipBestDumbbell()
				if name then
					post("switched to " .. name .. ", your strongest dumbbell")
				end
			end
			if trainer.gym then
				local pos, mult = gymSpot()
				local char = player.Character
				local hrp = char and char:FindFirstChild("HumanoidRootPart")
				if pos and hrp then
					-- Paced: if the server snaps the hop back, this is one retry every 2s,
					-- not a teleport every frame.
					if (hrp.Position - pos).Magnitude > GYM_REACH and os.clock() >= (trainer.nextHop or 0) then
						trainer.nextHop = os.clock() + 2
						trainer.home = trainer.home or hrp.CFrame
						pcall(function()
							char:PivotTo(CFrame.new(pos + Vector3.new(0, 3, 0)))
						end)
						post(("gym x%s is up -- training there"):format(tostring(mult)))
					end
				elseif trainer.home then
					goHome()
					post("gym buff over -- back where you were")
				end
			end
			-- Re-checked every tick rather than once: a respawn hands you a fresh
			-- character with the tool back in the backpack and the anchor gone with it.
			local tool = holdTool()
			local char = player.Character
			local at = char and char:GetAttribute("LastTrained")
			if char and tool and (not at or at <= workspace:GetServerTimeNow()) then
				pcall(function()
					Remotes.Train:Fire()
				end)
				trainer.fired += 1
				-- LastTrained is the server's answer: it only moves when a rep counted.
				-- Firing into a server that wants the tool in hand looks identical to
				-- working from here, so watch the attribute rather than the counter.
				if at == seen then
					deaf += 1
					if deaf >= TRAIN_DEAF and not told then
						told = true
						post(("Train ignored %d times while holding %s -- the server wants something else"):format(deaf, tool.Name))
					end
				else
					seen, deaf, told = at, 0, false
					status(("training -- %d reps"):format(trainer.fired))
				end
			end
			task.wait(TRAIN_POLL)
		end
	end)
end

-- The x2 button's id lives in the closure that built it, not on the instance, so there
-- is nothing to read and re-send. Firing the button's own Activated connection claims
-- with the right id and leaves the game's streak, VFX and counters consistent -- the
-- same idiom as calling a Touched handler instead of faking the touch.
local bonus = { on = false, conn = nil, claimed = 0 }

local function pressBonus(gui)
	if not gui or not gui.Parent then
		return false
	end
	local btn = gui:IsA("GuiButton") and gui or gui:FindFirstChildWhichIsA("GuiButton", true)
	if not btn then
		return false
	end
	local fired = false
	for _, c in ipairs(getconnections(btn.Activated)) do
		-- Executors disagree on the shape: some hand back a :Fire(), all have .Function.
		if typeof(c.Fire) == "function" then
			pcall(function()
				c:Fire()
			end)
			fired = true
		elseif typeof(c.Function) == "function" then
			pcall(c.Function)
			fired = true
		end
	end
	return fired
end

local function isBonus(child)
	return child:IsA("GuiObject") and child.Name:match("^ClickBonus")
end

local function setBonus(state)
	bonus.on = state
	if bonus.conn then
		pcall(function()
			bonus.conn:Disconnect()
		end)
		bonus.conn = nil
	end
	if not state then
		post(("x2 off -- %d claimed"):format(bonus.claimed))
		return
	end
	if type(getconnections) ~= "function" then
		bonus.on = false
		post("this executor has no getconnections -- can't claim the bonus for you")
		return
	end
	local gui = player:FindFirstChild("PlayerGui")
	local main = gui and gui:FindFirstChild("MainUI")
	if not main then
		bonus.on = false
		post("MainUI isn't there yet -- try again once the HUD has loaded")
		return
	end

	local function claim(child)
		if not bonus.on or not isBonus(child) then
			return
		end
		-- The clone is parented before its tween finishes; a couple of frames of grace
		-- costs nothing against a button that lives for seconds.
		task.wait(0.1)
		if pressBonus(child) then
			bonus.claimed += 1
			post(("claimed a %s bonus (%d)"):format(child.Name == "ClickBonusExtra" and "x4" or "x2", bonus.claimed))
		end
	end

	bonus.conn = main.ChildAdded:Connect(function(child)
		task.spawn(claim, child)
	end)
	-- One already on screen when the toggle went on.
	for _, child in ipairs(main:GetChildren()) do
		if isBonus(child) then
			task.spawn(claim, child)
		end
	end
	post("x2 on")
end

-- plot ---------------------------------------------------------------------------
-- Both unlocks live on the profile, and the client's own UI gates on exactly these two
-- flags. Reading them beats inferring ownership from a refusal, and lets a toggle say
-- "you don't own this" instead of firing a remote the server drops on the floor.
local function owns(flag)
	local state = profile()
	return state ~= nil and state[flag] == true
end

-- equip best ---------------------------------------------------------------------
-- The three modes, read out of the game's own EquipBestPlan (shared, so the server runs
-- the same code). Each sorts every scanned fish you own by one score and fills your slots
-- top-down:
--   BestNow      perFish at its current level and mutation -- income right now
--   BestPossible perFish at Lv 75 -- every fish gets the same 1.25^74 (~15M x), so this is
--                really "base earnings x mutation", blind to the levels you already bought
--   BestFlat     perFish at Lv 1, no mutation -- base earnings only
-- BestPossible is a trap without leveling: it swaps a Lv 30 fish for a Lv 1 rarer one that
-- earns a fraction of it today. With Auto upgrade on it's the right long-run pick,
-- because a level pays back in the same time on any fish -- so the rarer base wins once
-- the cheap levels are bought, and those are bought in minutes.
local equipper = { on = false, gen = 0, mode = "BestNow", done = 0 }

local function fishKey(name, level, mutation)
	return ("%s|%s|%s"):format(tostring(name), tostring(level or 1), tostring(mutation or ""))
end

-- True when the plot already holds exactly the plan the server would apply. Firing then
-- is a no-op that still burns the cooldown. Can't compute -> false, i.e. fire anyway.
local function planPlaced(mode)
	local state = profile()
	if not EquipBestPlan or not state then
		return false
	end
	local ok, plan = pcall(EquipBestPlan.compute, player, state, mode)
	if not ok or type(plan) ~= "table" or type(plan.Desired) ~= "table" then
		return false
	end
	local want = {}
	for _, c in ipairs(plan.Desired) do
		local k = fishKey(c.ConfigName, c.Level, c.Mutation)
		want[k] = (want[k] or 0) + 1
	end
	for _, s in pairs(state.baseSlots or {}) do
		if FishConfig and FishConfig[s.FishPlaced] then
			local k = fishKey(s.FishPlaced, s.Level, s.Mutation)
			if not want[k] then
				return false
			end
			want[k] -= 1
			if want[k] == 0 then
				want[k] = nil
			end
		end
	end
	return next(want) == nil
end

local function setEquip(state)
	equipper.gen += 1
	local mine = equipper.gen
	equipper.on = state
	if not state then
		post(("equip best off -- %d passes"):format(equipper.done))
		return
	end
	if not Remotes.RequestEquipBest then
		equipper.on = false
		post("this build has no RequestEquipBest")
		return
	end
	if not owns("hasEquipBest") then
		equipper.on = false
		post("Equip Best isn't unlocked -- $500k, use the button below")
		return
	end
	-- The game's own cooldown, read from its config rather than guessed: firing faster
	-- earns a "resting" notification and nothing else.
	local gap = (EquipBestConfig and tonumber(EquipBestConfig.Cooldown) or 10) + 0.5
	post(("equipping best (%s) whenever the plot falls behind"):format(equipper.mode))
	task.spawn(function()
		local last = -math.huge
		while equipper.on and equipper.gen == mine and running do
			-- Mode is read live, so a dropdown change applies on the next check.
			if os.clock() - last >= gap and not planPlaced(equipper.mode) then
				pcall(function()
					Remotes.RequestEquipBest:Fire(equipper.mode)
				end)
				last = os.clock()
				equipper.done += 1
				status(("equip best (%s) -- %d swaps"):format(equipper.mode, equipper.done))
			end
			task.wait(EQUIP_CHECK)
		end
	end)
end

-- auto upgrade -------------------------------------------------------------------
-- RequestUpgradeFish(slot) is cash only: the server's secureUpgradeFish reducer checks
-- money and does nothing when short (the "open Store" is the client's UI, not a charge).
-- Cost Earnings * 1.5^L, gain a quarter of the fish's income at 1.25^(L-1) -- so payback
-- ~ 5 * 1.2^L / (mutation x multiplier) seconds, and the best buy is always the lowest,
-- most-mutated level on the plot. Under a minute to ~Lv 10; hours past Lv 40.
local upgrader = { on = false, gen = 0, done = 0, maxPayback = UPGRADE_PAYBACK, maxLevel = UPGRADE_MAX_LEVEL }

-- Best affordable upgrade under the payback cap: slot, payback seconds. Computed with the
-- game's own FishEarnings, so rebirth, friend boost and mutations are all in the number.
local function bestUpgrade(state)
	local money = tonumber(state.money) or 0
	local slot, best
	for name, s in pairs(state.baseSlots or {}) do
		local cfg = FishConfig and FishConfig[s.FishPlaced]
		local lvl = s.Level or 1
		-- EarningsPercent fish have no Earnings to price a level from -- the server's
		-- reducer can't either, so skip rather than fire something it drops.
		local cap = math.min(upgrader.maxLevel, FishEarnings.FISH_MAX_LEVEL)
		if cfg and type(cfg.Earnings) == "number" and lvl < cap then
			local cost = FishEarnings.upgradeCost(s.FishPlaced, lvl)
			local gain = FishEarnings.perFish(player, s.FishPlaced, false, lvl + 1, s.Mutation)
				- FishEarnings.perFish(player, s.FishPlaced, false, lvl, s.Mutation)
			if gain > 0 and cost <= money then
				local payback = cost / gain
				if payback <= upgrader.maxPayback and (not best or payback < best) then
					slot, best = name, payback
				end
			end
		end
	end
	return slot, best
end

local function setUpgrade(state)
	upgrader.gen += 1
	local mine = upgrader.gen
	upgrader.on = state
	if not state then
		post(("auto upgrade off -- %d levels"):format(upgrader.done))
		return
	end
	if not Remotes.RequestUpgradeFish or not FishEarnings or not FishConfig then
		upgrader.on = false
		post("can't reach RequestUpgradeFish / FishEarnings -- the game moved them")
		return
	end
	post(("upgrading anything that pays back inside %.0f min"):format(upgrader.maxPayback / 60))
	task.spawn(function()
		while upgrader.on and upgrader.gen == mine and running do
			local st = profile()
			local ok, slot, payback = pcall(bestUpgrade, st or {})
			if ok and slot then
				pcall(function()
					Remotes.RequestUpgradeFish:Fire(slot)
				end)
				upgrader.done += 1
				status(("levelled slot %s (pays back in %.0fs) -- %d levels"):format(slot, payback, upgrader.done))
				task.wait(UPGRADE_GAP)
			else
				task.wait(UPGRADE_POLL)
			end
		end
	end)
end

-- auto sell ----------------------------------------------------------------------
-- Two ways to do this and they are not equivalent. With the unlock, the game's own
-- auto-sell runs server-side forever -- so it is a SETTING, not a loop, it costs nothing
-- per tick, and it keeps running after this panel is gone. Without it, we sell by hand.
local seller = { on = false, gen = 0, floor = 0, sold = 0, server = false }

local function applyServerAutoSell(enable)
	local n = 0
	for _, r in ipairs(RARITIES) do
		local want = enable and r.power < seller.floor
		pcall(function()
			Remotes.ToggleAutoSellRarity:Fire({ rarityId = r.id, enabled = want })
		end)
		if want then
			n += 1
		end
		task.wait(0.05)
	end
	return n
end

-- One pass of the manual seller. Keys are collected before firing: the inventory table is
-- the live profile state and it changes under you as the sells land.
local function sellPass()
	local state = profile()
	if not state or type(state.inventory) ~= "table" then
		return nil
	end
	local favourites = type(state.favorites) == "table" and state.favorites or {}
	local doomed = {}
	for key, entry in pairs(state.inventory) do
		if type(entry) == "table" and entry.Category == "Fish" and not favourites[key] then
			local power = powerOf(rarityOf(entry.ConfigName))
			if power and power < seller.floor then
				table.insert(doomed, key)
			end
		end
	end
	for _, key in ipairs(doomed) do
		if not seller.on then
			break
		end
		pcall(function()
			Remotes.SellFish:Fire(key)
		end)
		seller.sold += 1
		task.wait(SELL_GAP)
	end
	return #doomed
end

local function setSell(state)
	seller.gen += 1
	local mine = seller.gen
	seller.on = state
	if not state then
		if seller.server then
			-- Server state outlives the panel, so switching off has to actually turn it
			-- off -- otherwise a closed window keeps selling your fish.
			task.spawn(applyServerAutoSell, false)
			seller.server = false
		end
		post(("auto sell off -- %d sold"):format(seller.sold))
		return
	end
	if seller.floor <= 0 then
		seller.on = false
		post("pick a rarity to sell below first")
		return
	end
	if owns("hasAutoSell") and Remotes.ToggleAutoSellRarity then
		seller.server = true
		task.spawn(function()
			local n = applyServerAutoSell(true)
			post(("server auto-sell on for %d tiers -- it keeps running after this panel closes"):format(n))
		end)
		return
	end
	post("no auto-sell unlock -- selling by hand instead")
	task.spawn(function()
		while seller.on and seller.gen == mine and running do
			local n = sellPass()
			if n == nil then
				post("can't read your inventory -- stopping the seller")
				seller.on = false
				break
			end
			status(("auto sell -- %d sold"):format(seller.sold))
			task.wait(SELL_POLL)
		end
	end)
end

-- collect cash --------------------------------------------------------------------
local collector = { on = false, gen = 0, fired = 0 }

local function myStands()
	local out = {}
	if not ecs then
		return out
	end
	local ok, list = pcall(function()
		return ecs:GetComponents("TycoonStand")
	end)
	if not ok or type(list) ~= "table" then
		return out
	end
	for _, stand in pairs(list) do
		local mine = false
		pcall(function()
			mine = stand.Owner:Get() == player
		end)
		if mine then
			table.insert(out, stand)
		end
	end
	return out
end

-- DisplayedCash arrives as a number or as the label's own "$1.4K", which is why the
-- game's detector parses it the same way.
local function cashOn(stand)
	local ok, v = pcall(function()
		return stand.DisplayedCash:Get()
	end)
	if not ok then
		return 0
	end
	if type(v) == "number" then
		return v
	end
	if type(v) == "string" and ConvertValue then
		local ok2, n = pcall(function()
			return ConvertValue.parseSuffix((v:gsub("^%$", "")))
		end)
		return ok2 and tonumber(n) or 0
	end
	return 0
end

local function setCollect(state)
	collector.gen += 1
	local mine = collector.gen
	collector.on = state
	if not state then
		post(("collect off -- %d collected"):format(collector.fired))
		return
	end
	if not ecs or not Remotes.RequestCollectCash then
		collector.on = false
		post("can't reach the tycoon components -- collect unavailable")
		return
	end
	post("collecting cash")
	task.spawn(function()
		local warned = false
		while collector.on and collector.gen == mine and running do
			local stands, hits = myStands(), 0
			if #stands == 0 and not warned then
				warned = true
				post("no stands owned by you are loaded -- stand on your plot once")
			end
			for _, stand in ipairs(stands) do
				if not collector.on then
					break
				end
				if cashOn(stand) > 0 then
					local slot
					pcall(function()
						slot = stand.BaseSlotIndexName:Get()
					end)
					if type(slot) == "string" then
						pcall(function()
							Remotes.RequestCollectCash:Fire(slot)
						end)
						collector.fired += 1
						hits += 1
						task.wait(COLLECT_GAP)
					end
				end
			end
			if hits > 0 then
				status(("collected %d stands (%d total)"):format(hits, collector.fired))
			end
			task.wait(COLLECT_POLL)
		end
	end)
end

-- gui -------------------------------------------------------------------------
-- anti-afk -------------------------------------------------------------------------
-- Two layers. The nudge stops the idle kick: VirtualUser on Idled and on a beat, plus
-- VirtualInputManager because some clients ignore VirtualUser. The rejoin covers the
-- disconnects a nudge can't (server restart, network drop) -- an ErrorPrompt is the one
-- thing all of those share. Both are CoreGui/Player connections teardown can't reach
-- through the panel, so they live in afk.conns and every handler checks afk.on too.
local afk = { on = false, gen = 0, conns = {} }

local function nudge()
	pcall(function()
		local vu = game:GetService("VirtualUser")
		vu:CaptureController()
		vu:ClickButton2(Vector2.new())
	end)
	pcall(function()
		local vim = game:GetService("VirtualInputManager")
		vim:SendMouseButtonEvent(0, 0, 1, true, game, 0)
		vim:SendMouseButtonEvent(0, 0, 1, false, game, 0)
	end)
end

local function dropAfkConns()
	for _, c in ipairs(afk.conns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	table.clear(afk.conns)
end

local function setAfk(state)
	afk.gen += 1
	local mine = afk.gen
	afk.on = state
	dropAfkConns()
	if not state then
		post("anti-afk off")
		return
	end
	table.insert(afk.conns, player.Idled:Connect(nudge))
	task.spawn(function()
		-- WaitForChild yields, so it runs here rather than on the toggle's callback.
		local overlay
		pcall(function()
			overlay = game:GetService("CoreGui")
				:WaitForChild("RobloxPromptGui", 10)
				:WaitForChild("promptOverlay", 10)
		end)
		if overlay and afk.on and afk.gen == mine then
			table.insert(
				afk.conns,
				overlay.ChildAdded:Connect(function(child)
					if child.Name ~= "ErrorPrompt" or not (afk.on and running) then
						return
					end
					warn("[fish] disconnected -- rejoining in " .. REJOIN_DELAY .. "s")
					task.wait(REJOIN_DELAY)
					pcall(function()
						game:GetService("TeleportService"):Teleport(game.PlaceId, player)
					end)
				end)
			)
		elseif not overlay then
			warn("[fish] no promptOverlay -- anti-afk will nudge but can't rejoin")
		end
		while afk.on and afk.gen == mine and running do
			task.wait(AFK_BEAT)
			if afk.on and afk.gen == mine and running then
				nudge()
			end
		end
	end)
	post("anti-afk on")
end

local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()

local Window = panel({
	game = "Pull a Lucky Fish", -- fallback until the live name lands
	folder = "PullALuckyFish", -- unchanged: renaming it orphans configs already saved in-game
	size = UDim2.fromOffset(460, 380),
})
if not Window then
	return -- panel.lua already said why
end

local Tab = Window:Tab({ Title = "主功能", Icon = "solar:home-2-bold" })

-- Status sits at the top: it is the row you read while everything below it is running,
-- and at the bottom of a scrolling tab it was the first thing to go off screen.
local line = Tab:Paragraph({ Title = "状态", Desc = "idle" })

local Sec = Tab:Section({ Title = "钓鱼", Icon = "solar:water-bold", Box = true, BoxBorder = true, Opened = true })

fishToggle = Sec:Toggle({
	Title = "自动钓鱼",
	Desc = "Cast, wait out the server's timer, collect. No animation. Don't cast by hand while this is on.",
	Value = false,
	Callback = setFarm,
})

Sec:Input({
	Title = "抛竿力量",
	Desc = "0 to 1. 0.93 and up is PERFECT.",
	Value = tostring(POWER),
	Placeholder = "0.97",
	Callback = function(text)
		local n = tonumber(text)
		if not n or n < 0 or n > 1 then
			post("cast power has to be a number between 0 and 1")
			return
		end
		farm.power = n
		post(("cast power %.2f"):format(n))
	end,
})

Sec:Dropdown({
	Title = "最低稀有度",
	Desc = "Rerolls the cast until it hits this tier or rarer, then pays the wait. Any = keep the first roll.",
	Values = rarityNames(),
	Value = ANY,
	Callback = function(picked)
		local id = type(picked) == "table" and picked.Title or picked
		if id == ANY or id == nil or id == "" then
			minPower = 0
			post("filter off -- keeping the first roll")
			return
		end
		local power = powerOf(id)
		if not power then
			return -- a Refresh re-firing with something we don't know; leave the pick alone
		end
		minPower = power
		post(("keeping %s and above"):format(id))
	end,
})

Sec:Input({
	Title = "最大重抽次数",
	Desc = "Worst case this many round trips (~0.06s each) per cast before it takes what's pending.",
	Value = tostring(REROLL_CAP),
	Placeholder = "25",
	Callback = function(text)
		local n = tonumber(text)
		if not n or n < 1 then
			post("max rerolls has to be a number of at least 1")
			return
		end
		farm.cap = math.floor(n)
		post(("max rerolls %d -- up to %.1fs per cast"):format(farm.cap, farm.cap * REROLL_GAP))
	end,
})

Sec:Toggle({
	Title = "总是保留突变",
	Desc = "A mutated fish is taken whatever its rarity. On its own, this rerolls until something is mutated.",
	Value = false,
	Callback = function(state)
		keepMutated = state
		post(state and "keeping mutated fish" or "ignoring mutations")
	end,
})

Sec:Toggle({
	Title = "快速抛竿",
	Desc = "With no rarity filter: rerolls casts with extra slot rows (~3.8s each) for a one-row one. Trades luck/gem-pack rows for fish per minute; mutated, beast, boss and golden rolls are always kept.",
	Value = false,
	Callback = function(state)
		fastCasts = state
		post(state and ("fast casts on -- up to %d rerolls for a one-row cast"):format(FAST_CAP) or "fast casts off")
	end,
})

Sec:Button({
	Title = "Boss 概率",
	Desc = "Your chance per roll and the server's boss stock. Stock 0 = nobody catches one until it restocks.",
	Callback = function()
		post(bossOdds() or "can't read the boss pool -- the game moved getBossPool")
	end,
})

local Gym =
	Tab:Section({ Title = "训练", Icon = "solar:dumbbell-large-bold", Box = true, BoxBorder = true, Opened = true })

Gym:Toggle({
	Title = "自动训练",
	Desc = "Equips your dumbbell, clears the anchor it puts on you, and trains on the server's cooldown. Walk and fish as normal; it's put away when you switch this off.",
	Value = false,
	Callback = setTrain,
})

Gym:Toggle({
	Title = "在健身房活动训练",
	Desc = "While Auto train is on: moves you into the gym-event zone (x1.5 to x5) or onto a Mini Gym (x1.5) while one is up, and back when it ends. Fishing may refuse while you're away from the pier.",
	Value = false,
	Callback = function(state)
		trainer.gym = state
		if not state then
			goHome()
		end
		post(state and "chasing gym buffs while training" or "gym chase off")
	end,
})

Gym:Toggle({
	Title = "自动 x2",
	Desc = "Claims the x2 / x4 click bonus the instant it appears, by pressing the game's own button.",
	Value = false,
	Callback = setBonus,
})

local Session =
	Tab:Section({ Title = "会话", Icon = "solar:shield-check-bold", Box = true, BoxBorder = true, Opened = true })

Session:Toggle({
	Title = "防挂机",
	Desc = "Clicks for you so the idle kick never lands, and rejoins this game if you get disconnected anyway.",
	Value = true,
	Callback = setAfk,
})
-- A starting Value doesn't fire the callback, so on-by-default has to be armed by hand.
setAfk(true)

-- Its own tab rather than a third card on Main: nothing here shares state with the
-- fishing or training loops, and Main was long enough to scroll.
local PlotTab = Window:Tab({ Title = "地块", Icon = "solar:wallet-money-bold" })
local Plot =
	PlotTab:Section({ Title = "地块", Icon = "solar:wallet-money-bold", Box = true, BoxBorder = true, Opened = true })

Plot:Toggle({
	Title = "自动收钱",
	Desc = "Sweeps every stand whose Owner is you and fires the collect remote. No walking over buttons.",
	Value = false,
	Callback = setCollect,
})

Plot:Toggle({
	Title = "自动装备最佳",
	Desc = "Fires the game's Equip Best whenever its plan differs from your plot (10s cooldown). Needs the $500k unlock.",
	Value = false,
	Callback = setEquip,
})

Plot:Dropdown({
	Title = "装备最佳模式",
	Desc = "Now: most cash/s today. Possible: best at Lv 75, i.e. rarity x mutation, ignoring levels -- only pair it with Auto upgrade. Flat: base earnings only.",
	Values = { "BestNow", "BestPossible", "BestFlat" },
	Value = "BestNow",
	Callback = function(picked)
		local id = type(picked) == "table" and picked.Title or picked
		if type(id) == "string" and id ~= "" then
			equipper.mode = id
			post("equip best mode: " .. id)
		end
	end,
})

Plot:Toggle({
	Title = "自动升级",
	Desc = "Levels placed fish, fastest payback first, with your cash. Stops at the level and payback caps below.",
	Value = false,
	Callback = setUpgrade,
})

Plot:Slider({
	Title = "升级到等级",
	Desc = "No placed fish is levelled past this.",
	Step = 1,
	Value = { Min = 1, Max = 75, Default = UPGRADE_MAX_LEVEL },
	Callback = function(v)
		upgrader.maxLevel = math.clamp(math.floor(tonumber(v) or UPGRADE_MAX_LEVEL), 1, 75)
	end,
})

Plot:Input({
	Title = "最大回本（分钟）",
	Desc = "Only buy a level that earns its cost back within this many minutes. Lower it to save cash for rods/rebirth.",
	Value = tostring(UPGRADE_PAYBACK / 60),
	Placeholder = "30",
	Callback = function(text)
		local n = tonumber(text)
		if not n or n <= 0 then
			post("max payback has to be a number of minutes above 0")
			return
		end
		upgrader.maxPayback = n * 60
		post(("upgrading anything that pays back inside %.0f min"):format(n))
	end,
})

Plot:Button({
	Title = "购买装备最佳（$500k）",
	Desc = "One-off unlock, paid in cash. Never fired automatically.",
	Callback = function()
		if owns("hasEquipBest") then
			post("you already own Equip Best")
			return
		end
		Window:Dialog({
			Title = "购买装备最佳",
			Content = "Spend $500,000 to unlock Equip Best? This is your in-game cash.",
			Buttons = {
				{ Title = "取消", Variant = "Secondary" },
				{
					Title = "购买",
					Variant = "Primary",
					Callback = function()
						pcall(function()
							Remotes.RequestBuyEquipBest:Fire()
						end)
						post("asked the server to unlock Equip Best")
					end,
				},
			},
		})
	end,
})

Plot:Dropdown({
	Title = "低于此值出售",
	Desc = "Everything under this tier gets sold. Uses the game's own auto-sell if you own it, otherwise sells by hand.",
	Values = rarityNames(),
	Value = ANY,
	Callback = function(picked)
		local id = type(picked) == "table" and picked.Title or picked
		if id == ANY or id == nil or id == "" then
			seller.floor = 0
			post("auto sell floor cleared")
			return
		end
		local power = powerOf(id)
		if not power then
			return
		end
		seller.floor = power
		post(("selling everything below %s"):format(id))
		-- The manual loop reads the floor live, but the server-side one was configured
		-- once when the toggle went on -- so a floor change has to be pushed again.
		if seller.on and seller.server then
			task.spawn(applyServerAutoSell, true)
		end
	end,
})

Plot:Toggle({
	Title = "自动出售",
	Desc = "Set the floor above first.",
	Value = false,
	Callback = setSell,
})

-- Drains whatever the loop last left. pcall'd anyway: if even this cannot write the
-- panel the run carries on with the status going nowhere, rather than taking the loop
-- down with it. Held in an upvalue and disconnected by stopAll -- it outlives
-- Window:Destroy otherwise, re-pcalling into a destroyed row every frame.
local drain, lastPrinted
drain = RunService.Heartbeat:Connect(function()
	if pending == nil then
		return
	end
	local msg, quiet = pending, pendingQuiet
	pending = nil
	pcall(function()
		line:SetDesc(msg)
	end)
	if not quiet and msg ~= lastPrinted then
		lastPrinted = msg
		print("[fish]", msg)
	end
end)

-- A farm thread parked in a yield cannot report anything, so the watchdog is its own
-- thread. Names the half of the step, not just the step: "collect" and "waiting" stop
-- for completely different reasons.
task.spawn(function()
	local told
	while running do
		task.wait(5)
		if farm.on and os.clock() - markAt > STUCK_AFTER and told ~= mark then
			told = mark
			warn(("[fish] stuck %ds at: %s"):format(math.floor(os.clock() - markAt), mark))
		end
	end
end)

local n = fishCount()
post(n and ("ready -- %d/%d fish in inventory"):format(n, InvCfg and InvCfg.FishLimit or 0) or "ready")

-- close ------------------------------------------------------------------------
local function stopAll()
	running = false
	farm.on = false
	farm.gen += 1
	trainer.on = false
	trainer.gen += 1
	dropTool() -- never leave the player holding a dumbbell we equipped, or anchored
	goHome() -- or parked at a gym
	equipper.on = false
	equipper.gen += 1
	upgrader.on = false
	upgrader.gen += 1
	afk.on = false
	afk.gen += 1
	dropAfkConns() -- a stopped script must not rejoin you
	collector.on = false
	collector.gen += 1
	seller.on = false
	seller.gen += 1
	-- The one piece of state that outlives us: the game's own auto-sell is server-side,
	-- so leaving it on would keep selling fish with no panel to switch it off from.
	if seller.server then
		seller.server = false
		task.spawn(applyServerAutoSell, false)
	end
	bonus.on = false
	if bonus.conn then
		pcall(function()
			bonus.conn:Disconnect()
		end)
		bonus.conn = nil
	end
	-- Leaving this true strands the server thinking you are mid-cast, which is what
	-- makes the next manual cast do nothing.
	pcall(function()
		Remotes.SetFishState:Fire(false)
	end)
	pcall(function()
		drain:Disconnect()
	end)
end

Window:OnDestroy(function()
	stopAll()
	getgenv().luckyFishStop = nil
end)

getgenv().luckyFishStop = function()
	stopAll()
	pcall(function()
		Window:Destroy()
	end)
	getgenv().luckyFishStop = nil
end
