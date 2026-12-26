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

--[[ RoChess -- shows the best moves as arrows on the board (130878180532794)

     SHOW    : ranks the top moves for the position on the board. The game's own client engine answers
               first (Chess.Bot, depth ~6 in a second) while the server engine the Analysis board uses
               (Chess.VortexAnalyse, depth 17-19, ~3s a call) works out the real order and scores.
               Scores are for the side to move: +1.00 = a pawn up.
               The status strip names the best move and how much the choice matters: ONLY MOVE = the next
               best loses a lot.
     WHY     : off by default. The reasons behind the green arrow (fork, wins a piece, stops a threat,
               castling...) and what is wrong with the runner-up, even when one arrow is shown. Read off the
               board, so a deep plan shows up as "quiet move". With Hint only on it gives a clue without
               naming the move. It is a card on the emptiest part of the board (click-through, hidden while
               you hold a piece).
     IDEA    : pick a piece up and every square it can go to is colored by what the move costs you: green
               fine, amber inaccuracy, orange mistake, red blunder. Client engine first, then the server
               checks the three best squares. With Hint only on, it marks the bad squares and no others.
     ARROWS  : green = best, blue = second, amber = third, grey = the rest.
     HINT    : only marks the square of the piece to move. "Reveal move" shows the rest for this turn.

     Works in : any board with a position. If you have a color, only when it's your move (live or
               while stepping). Analysis with no seat still lists both sides. Variants still get a
               list; the engines only know standard chess, so that list is noise.
               Every online move carries a count of the turns on which an engine search or an arrow was
               seen (App.tripCode), and staff have a "Cheat review" page.

     Needs no remote but VortexAnalyse. Nothing spends, and it never plays a move.

     RightControl opens / closes the panel (so does the Zegion logo). Stop: getgenv().rochessStop() ]]

-- config ---------------------------------------------------------------------
local LOCAL_TIME = 1 -- seconds of client search before the server is asked. Raise if the first list is often wrong
local LOCAL_DEPTH = 12 -- cap for that search, reached only in bare endgames
local SERVER_BEST = 1.6 -- seconds of server search for the best move (the most the game's own Analysis board asks for)
local SERVER_ALT = 0.2 -- and for each other listed move (still depth ~17)
local SERVER_TIMEOUT = 8 -- a server answer later than this is given up on, the client list stays
local POLL = 0.15 -- how often the board is checked for a new position
local SHOW_MAX = 5
local SHOW_DEFAULT = 3
local COLORS = { Color3.fromRGB(70, 200, 90), Color3.fromRGB(70, 140, 240), Color3.fromRGB(240, 170, 50) }
local COLOR_REST = Color3.fromRGB(150, 150, 150)
local COLOR_BLUNDER =Color3.fromRGB(230, 60, 60)
local COLOR_MISTAKE = Color3.fromRGB(235, 120, 40)
local IDEA_TIME = 1 -- seconds of client search over the moves of the piece you picked up
local IDEA_CHECK = 3 -- how many of those moves the server checks, best first, ~3s each
local WHY_MAX = 3 -- reasons given for the best move, strongest first
local CARD_COLS = 4 -- width of the Why card on the board, in squares
local CARD_CHARS, CARD_LINES = 36, 4 -- letters per line and lines per square it is sized for. Lower = bigger card, bigger text
local THREAT_TIME = 0.4 -- seconds of client search for the threat
local THREAT_MIN = 100 -- centipawns passing must cost you before it counts as a threat. Lower = Why mentions more of them
local INACCURACY, MISTAKE, BLUNDER = 5, 10, 15 -- points of win chance (0-100) lost by a move
local PREFETCH = 0.3 -- seconds on a position before the server is asked. Raise if stepping fast through a game lags
local RETRY_WAIT = 0.5 -- pause before asking a busy server again
local MATE = 30000 -- Bot.MATE: a mate scores this minus the plies to it

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

if getgenv and getgenv().rochessStop then
	getgenv().rochessStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[rochess]", ...)
end

local Chess = ReplicatedStorage:WaitForChild("Chess")
local App = require(ReplicatedStorage:WaitForChild("ChessClient"):WaitForChild("App"))
local Bot = require(Chess:WaitForChild("Bot"))
local Engine = require(Chess:WaitForChild("Engine"))

-- scores ---------------------------------------------------------------------
-- every score here is centipawns for the side to move at the root
local function scoreText(v)
	if math.abs(v) >= MATE - 500 then
		return (v > 0 and "mate in " or "mated in ") .. math.ceil((MATE - math.abs(v)) / 2)
	end
	return math.abs(v) < 0.5 and "0.00" or ("%+.2f"):format(v / 100) -- or an even position reads "-0.00"
end
assert(scoreText(35) == "+0.35" and scoreText(MATE - 3) == "mate in 2" and scoreText(4 - MATE) == "mated in 2")

-- 0-100. Moves are graded on this, not on pawns: +12 to +9 is still a won game, +1 to -2 is not
local function winChance(v)
	return 100 / (1 + math.exp(-0.00368208 * v)) -- lichess's curve
end
assert(winChance(0) == 50 and winChance(1200) - winChance(900) < INACCURACY)
assert(winChance(100) - winChance(-200) >= BLUNDER and winChance(MATE) > 99.9)

local function judge(cost)
	if cost >= BLUNDER then
		return "BLUNDER", COLOR_BLUNDER
	elseif cost >= MISTAKE then
		return "mistake", COLOR_MISTAKE
	elseif cost >= INACCURACY then
		return "inaccuracy", COLORS[3]
	end
	return "fine", COLORS[1]
end
assert(judge(BLUNDER) == "BLUNDER" and judge(0) == "fine")

-- how much the choice matters, from a ranked list
local function verdict(rows)
	if not rows[2] then
		return "done"
	end
	local gap = winChance(rows[1].v) - winChance(rows[2].v)
	if gap >= BLUNDER then
		return ("ONLY MOVE: %s, next best loses %d%%"):format(rows[1].san, gap)
	elseif gap >= INACCURACY then
		return "clear best: " .. rows[1].san
	end
	local equal = 0
	for _, row in ipairs(rows) do
		equal += winChance(rows[1].v) - winChance(row.v) < INACCURACY and 1 or 0
	end
	return ("top %d are about equal"):format(equal)
end
assert(verdict({ { v = 0, san = "a" }, { v = -300, san = "b" } }):find("ONLY MOVE", 1, true))
assert(verdict({ { v = 20 }, { v = 10 }, { v = -400 } }) == "top 2 are about equal")

-- an engine reply (White's point of view) as a score for `side`. `after` = the reply is for the position
-- one move later, so a mate we deliver is one move further away than it says.
local function scoreFor(reply, side, after)
	local mate = tonumber(reply.mate)
	if mate and mate ~= 0 then
		local mine = mate * side > 0
		local plies = math.abs(mate) * 2 - (mine and 1 or 0) + (after and mine and 2 or 0)
		return (mine and 1 or -1) * (MATE - plies)
	end
	return (tonumber(reply.score) or 0) * side
end
assert(scoreText(scoreFor({ mate = 2 }, 1)) == "mate in 2" and scoreText(scoreFor({ mate = 2 }, 1, true)) == "mate in 3")
assert(scoreText(scoreFor({ mate = 2 }, -1)) == "mated in 2" and scoreFor({ score = 40 }, -1) == -40)

-- best first; equal scores keep the order they had (table.sort is not stable)
local function sortRows(rows)
	for i, row in ipairs(rows) do
		row.i = i
	end
	table.sort(rows, function(a, b)
		if a.v ~= b.v then
			return a.v > b.v
		end
		return a.i < b.i
	end)
end

-- position -------------------------------------------------------------------
-- no board, or their clock / a position they played from
local function blocked(s)
	if not s or s.kind == "idle" then
		return "open a game or the Analysis board"
	elseif s.myColor then
		local ply = s.viewPly or #s.ucis
		local who = s.movers and s.movers[ply + 1]
		if who then
			if who ~= s.myColor then
				return "their turn"
			end
		elseif not s.over then
			local ok, mine = pcall(function()
				return s:isMyTurn()
			end)
			if ok and not mine then
				return "their turn"
			end
		end
	end
	return nil
end

-- startFen, moves for the position on screen (which can be an earlier one than the last move)
local function position(s)
	local ply = s.viewPly or #s.ucis
	if ply >= #s.ucis then
		return s:searchArgs()
	elseif s.summonPly then
		return nil -- an admin-summoned piece: earlier positions can't be rebuilt from the moves
	end
	return s.startFen, table.move(s.ucis, 1, ply, 1, {})
end

-- engines --------------------------------------------------------------------
-- Top `want` moves by iterative deepening. Bot.analyse only returns one move, so this runs the same search
-- object over the root moves itself; moves that can't reach the top `want` fail low and cost little.
-- `keep(uci)` limits it to some of the root moves.
local function searchLocal(fen, moves, want, seconds, cancelled, publish, keep)
	local e = Bot.buildEngine(fen, moves)
	if e:status() ~= "ongoing" then
		return nil
	end
	local search = Bot.Search.new(e)
	search.cancelled = cancelled
	search.cpuTime = true -- the budget counts search time, not the frames it yields to the game
	search.sliceStart = os.clock()
	search.deadline = search.sliceStart + seconds
	local rows = {}
	for _, m in ipairs(e:legalMoves()) do
		local uci = e:moveToUci(m)
		if not keep or keep(uci) then
			rows[#rows + 1] = { move = m, uci = uci, san = e:moveToSan(m), v = 0, depth = 0 }
		end
	end
	for depth = 1, LOCAL_DEPTH do
		local top, found = {}, {}
		for i, row in ipairs(rows) do
			local alpha = #top >= want and top[want] or -32000
			e:makeMove(row.move)
			local v = -search:negamax(depth - 1, -32000, -alpha, 1, true)
			e:undoMove()
			if search.stop then
				return rows, e.side
			end
			found[i] = v
			top[#top + 1] = v
			table.sort(top, function(a, b)
				return a > b
			end)
		end
		for i, row in ipairs(rows) do
			row.v, row.depth = found[i], depth
		end
		sortRows(rows)
		if publish then
			publish(rows)
		end
	end
	return rows, e.side
end

-- what the other side would play if we passed, when that costs us THREAT_MIN or more
local function findThreat(fen, moves, bestV, cancelled)
	local e = Bot.buildEngine(fen, moves)
	if e:inCheck() then
		return nil -- passing in check isn't a position
	end
	local parts = e:getFen():split(" ")
	parts[2] = parts[2] == "w" and "b" or "w"
	parts[4] = "-" -- an en passant square belongs to the side that really moves
	local rows = searchLocal(table.concat(parts, " "), {}, 1, THREAT_TIME, cancelled)
	if rows and bestV + rows[1].v >= THREAT_MIN then
		return rows[1]
	end
	return nil
end

-- The server answers one question at a time per player and returns nil at once to any other (probed: 3 in
-- parallel, 1 answered), so every call queues here, the ones left over from an old position included.
-- Answers are kept for the session: stepping back, changing an option and grading a move then cost nothing.
local asking = false
local replies = {}
local function askServer(fen, moves, seconds, cancelled)
	local remote = Chess:FindFirstChild("VortexAnalyse")
	if not remote then
		return nil
	end
	local key = table.concat({ tostring(fen), table.concat(moves, " "), seconds }, "|")
	while asking and not replies[key] do
		task.wait(0.05)
	end
	if cancelled() then
		return nil
	elseif replies[key] then
		return replies[key]
	end
	asking = true -- nothing yields between the check above and this
	local done, reply = false, nil
	task.spawn(function()
		local ok, res = pcall(remote.InvokeServer, remote, { startFen = fen, moves = moves, seconds = seconds })
		reply, done = ok and type(res) == "table" and res or nil, true
		if reply and (reply.best or reply.terminal) then
			replies[key] = reply -- here, so an answer past the timeout still counts
		end
	end)
	local untilT = os.clock() + SERVER_TIMEOUT
	while not done and os.clock() < untilT do
		task.wait(0.05)
	end
	asking = false
	return reply
end

-- the server's score for `side` after it plays `uci`, the raw answer, and the move it was asked after
local function scoreAfter(fen, moves, uci, side, cancelled)
	local after = table.clone(moves)
	after[#after + 1] = uci
	local reply = askServer(fen, after, SERVER_ALT, cancelled)
	if cancelled() or not (reply and (reply.best or reply.terminal)) then
		return nil
	elseif reply.terminal then
		return reply.terminal == "checkmate" and MATE - 1 or 0, reply, after
	end
	return scoreFor(reply, side, true), reply, after
end

-- fills in what the other side answers to `row`
local function setReply(row, fen, after, reply)
	if reply.best then
		local e = Bot.buildEngine(fen, after)
		local m = e:moveFromUci(reply.best)
		row.reply, row.replyUci = m and e:moveToSan(m) or nil, m and reply.best or nil
	end
end

-- why ------------------------------------------------------------------------
-- The engines say which move, never why. These are facts read off the board around the move, strongest first;
-- nothing here is guessed, and when no fact stands out it says so.
local PIECES = { "pawn", "knight", "bishop", "rook", "queen", "king" }
local WORTH = { 1, 3, 3, 5, 9, 100 }
local DIAGONAL, STRAIGHT = { -11, -9, 9, 11 }, { -10, -1, 1, 10 } -- steps on Engine's 10-wide board
local STEPS = { -- [piece] = the directions it attacks in; pawns are handled apart
	[2] = { { -21, -19, -12, -8, 8, 12, 19, 21 } },
	[3] = { DIAGONAL },
	[4] = { STRAIGHT },
	[5] = { DIAGONAL, STRAIGHT },
	[6] = { DIAGONAL, STRAIGHT },
}

-- squares of the enemy pieces that the piece on `sq` attacks, as a set
local function attackedFrom(board, sq)
	local piece, side = math.abs(board[sq]), board[sq] > 0 and 1 or -1
	local hits = {}
	local function look(step, far)
		local at = sq + step
		while far and board[at] == 0 do
			at += step
		end
		local v = board[at]
		if v and v * side < 0 and math.abs(v) <= 6 then -- past 6 is the board's edge marker
			hits[at] = true
		end
	end
	if piece == 1 then
		look(9 * side, false)
		look(11 * side, false)
	else
		for _, steps in ipairs(STEPS[piece]) do
			for _, step in ipairs(steps) do
				look(step, piece >= 3 and piece <= 5)
			end
		end
	end
	return hits
end

-- is the piece on `sq` there to be won: attacked with no defender, or attacked by something cheaper
local function inDanger(e, sq)
	local v = e.board[sq]
	local side = v > 0 and 1 or -1
	if not e:isAttacked(sq, -side) then
		return false
	elseif not e:isAttacked(sq, side) then
		return true
	end
	for i = 1, 64 do
		local from = Engine.algToSq(Engine.index64ToAlg(i))
		local by = e.board[from]
		if by * side < 0 and WORTH[math.abs(by)] < WORTH[math.abs(v)] and attackedFrom(e.board, from)[sq] then
			return true
		end
	end
	return false
end

-- pawns on the file of `sq`: mine, theirs. `ahead` also looks at the files beside it, past `sq` only
local function pawnsNear(board, sq: number, side: number, ahead: boolean?)
	local mine, theirs = 0, 0
	local file, rank = (sq - 22) % 10, (sq - 22) // 10
	for f = math.max(0, ahead and file - 1 or file), math.min(7, ahead and file + 1 or file) do
		for r = 0, 7 do
			local v = board[22 + f + r * 10]
			if math.abs(v) == 1 and (not ahead or (r - rank) * side > 0) then
				if v == side then
					mine += 1
				else
					theirs += 1
				end
			end
		end
	end
	return mine, theirs
end

local function points(cp)
	local n = math.floor(cp / 100 + 0.5)
	return n .. (n == 1 and " point" or " points")
end

-- reasons for `row`, as a list of { text, clue }. The clue gives the idea away but not the move (Hint only).
local function reasonsFor(fen, moves, row, danger)
	local e = Bot.buildEngine(fen, moves)
	local move = e:moveFromUci(row.uci)
	if not move then
		return {}
	elseif #e:legalMoves() == 1 then
		return { { "It's your only legal move.", "there is only one legal move" } }
	end
	local side, board = e.side, e.board
	local uci: string = row.uci
	local from, to = Engine.algToSq(uci:sub(1, 2)), Engine.algToSq(uci:sub(3, 4))
	local piece, taken = math.abs(board[from]), math.abs(board[to])
	local fileStep = (to - 22) % 10 - (from - 22) % 10
	if piece == 1 and fileStep ~= 0 and taken == 0 then
		taken = 1 -- en passant
	end
	local name = PIECES[piece]
	local wasInDanger, before = piece ~= 6 and inDanger(e, from), attackedFrom(board, from)
	local homeRank = (from - 22) // 10 == (side == 1 and 0 or 7)
	local opening = (tonumber(e:getFen():split(" ")[6]) or 99) <= 12
	local loss = Bot.materialLoss(fen, moves, row.uci) -- once the captures that follow are played out
	e:makeMove(move)
	if e:status() == "checkmate" then
		return { { "It's checkmate.", "there is a checkmate" } }
	end

	local out = {}
	local function add(text, clue)
		out[#out + 1] = { text, clue }
	end
	if math.abs(row.v) >= MATE - 500 and row.v > 0 then
		add("It forces " .. scoreText(row.v) .. ".", "there is a forced mate")
	end
	if #uci == 5 then
		add("It promotes the pawn.", "a pawn can promote")
	elseif taken > 0 and loss <= -100 then
		add(("It takes the %s and you come out %s ahead."):format(PIECES[taken], points(-loss)), "you can win material")
	elseif loss >= 200 then
		add(("It gives up about %s on purpose. The rest scores worse."):format(points(loss)), "it's a sacrifice")
	elseif taken > 0 then
		add(("It trades your %s for their %s."):format(name, PIECES[taken]), "look at the captures")
	end

	local check = e:inCheck()
	local hits, fresh = {}, false
	for sq in attackedFrom(board, to) do
		local target = math.abs(board[sq])
		if target == 6 or WORTH[target] > WORTH[piece] or not e:isAttacked(sq, -side) then
			hits[#hits + 1] = target
			fresh = fresh or not before[sq]
		end
	end
	table.sort(hits, function(a, b)
		return a > b
	end)
	if fresh and loss < 100 and #hits >= 2 then
		add(("Fork: your %s hits the %s and the %s at once."):format(name, PIECES[hits[1]], PIECES[hits[2]]), "look for a fork")
	elseif check then
		add("It gives check, so they have to answer it.", "look at the checks")
	elseif fresh and loss < 100 and hits[1] then
		add(("It attacks their %s."):format(PIECES[hits[1]]), "you can attack something")
	end

	if danger then
		if not e:moveFromUci(danger.uci) then
			add(("It stops %s, which they were threatening."):format(danger.san), "they are threatening something")
		elseif row.replyUci and row.replyUci ~= danger.uci then
			add(("They wanted %s. After this it's no longer their best move."):format(danger.san), "they are threatening something")
		end
	end
	if wasInDanger and not inDanger(e, to) then
		add(("Your %s was in danger, and here it's safe."):format(name), "one of your pieces is in danger")
	end

	if piece == 6 and math.abs(fileStep) == 2 then
		add("Castling: the king gets safe and the rook joins in.", "think about king safety")
	elseif opening and (piece == 2 or piece == 3) and homeRank then
		add(("It develops your %s, one more piece in play."):format(name), "develop a piece")
	elseif opening and piece == 1 and (Engine.sqToAlg(to):match("^[de][45]$")) then
		add("It takes space in the center.", "fight for the center")
	elseif opening and piece == 1 and Engine.sqToAlg(from):match(side == 1 and "^[de]2$" or "^[de]7$") then
		add("It opens the way for your bishop and queen.", "let your pieces out")
	elseif piece == 1 and #uci == 4 and select(2, pawnsNear(board, to, side, true)) == 0 then
		add("It's a passed pawn: no enemy pawn can stop it from promoting.", "look at your pawns")
	elseif piece == 4 and fileStep ~= 0 and pawnsNear(board, to, side) == 0 then
		add("It puts the rook on a file with none of your pawns in the way.", "find your rook a better file")
	end
	if not out[1] then
		add("No tactic here. It's a quiet move that improves your position a little.", "no tactic, just a quiet move")
	end
	return out
end

-- the best move against the runner-up
local function compare(best, second)
	if not second then
		return nil
	end
	local gap = winChance(best.v) - winChance(second.v)
	if gap < INACCURACY then
		return ("%s is about as good, so play the one you understand."):format(second.san)
	end
	local reply = second.reply and (", because they answer %s"):format(second.reply) or ""
	return ("Why not %s? It's %d%% worse%s."):format(second.san, gap, reply)
end
assert(compare({ v = 300, san = "a" }, { v = -300, san = "b", reply = "c" }):find("they answer c", 1, true))

-- worker ---------------------------------------------------------------------
local on, arrows, want = true, true, SHOW_DEFAULT
local hintOnly = false
local revealed = false -- "Reveal move" was pressed for this position
local threat -- what they would play if you passed, looked up for Why only
local ideaOn, idea, ideaJob = true, nil, 0 -- idea = the rated moves of the piece in your hand
local whyOn, lesson = false, nil -- lesson = { text, clue } for the best move
local quickBest -- uci of the client engine's pick, set once its search is over
local rev = 0 -- an option that changes the search bumps it, so the position is looked at again
local running = true
local job = 0 -- a new position bumps it, which cancels the search in flight
local shown, note, dirty = {}, "starting", true -- what the panel and the board should show

local function publish(rows, text)
	shown = {}
	for i = 1, math.min(want, #rows) do
		shown[i] = table.clone(rows[i])
	end
	note, dirty = text, true
end

local function rootKey(fen, moves)
	return tostring(fen) .. "|" .. table.concat(moves, " ")
end

-- what each move of the piece on `from` costs, before you play it
local function rateIdea(fen, moves, from, best, cancelled)
	local rows = {}
	local function show()
		table.sort(rows, function(a, b)
			return a.cost < b.cost
		end)
		idea, dirty = table.clone(rows), true
	end
	-- every move gets a full window (want = huge), and the best move is searched alongside as the yardstick
	local _, side = searchLocal(fen, moves, math.huge, IDEA_TIME, cancelled, function(found)
		if cancelled() then
			return
		end
		table.clear(rows)
		for _, row in ipairs(found) do
			if row.uci:sub(1, 2) == from then
				row.cost = winChance(found[1].v) - winChance(row.v)
				rows[#rows + 1] = row
			end
		end
		show()
	end, function(uci)
		return uci:sub(1, 2) == from or uci == best
	end)
	if cancelled() or not rows[1] then
		return
	end
	local root = askServer(fen, moves, SERVER_BEST, cancelled)
	if cancelled() or not (root and root.best) then
		return
	end
	local rootV = scoreFor(root, side)
	for i, row in ipairs(table.clone(rows)) do
		if i > IDEA_CHECK then
			break
		end
		local v = row.uci == root.best and rootV or scoreAfter(fen, moves, row.uci, side, cancelled)
		if cancelled() then
			return
		elseif v then
			row.cost = math.max(0, winChance(rootV) - winChance(v))
			show()
		end
	end
	log("idea", from, rows[1] and rows[1].san or "-", rows[1] and ("%.1f"):format(rows[1].cost) or "")
end

local function analyse(fen, moves, count, cancelled, onBest)
	-- the server thinks while the client search runs; the askServer below picks its answer up
	task.delay(PREFETCH, askServer, fen, moves, SERVER_BEST, cancelled)
	local rows, side = searchLocal(fen, moves, count, LOCAL_TIME, cancelled, function(rows)
		publish(rows, "quick look, depth " .. rows[1].depth)
	end)
	if cancelled() then
		return
	elseif not rows then
		publish({}, "game over")
		return
	end
	quickBest = rows[1].uci
	if whyOn then
		local found = findThreat(fen, moves, rows[1].v, cancelled)
		if cancelled() then
			return
		end
		threat = found
	end
	local best = askServer(fen, moves, SERVER_BEST, cancelled)
	if not best and not cancelled() then
		task.wait(RETRY_WAIT)
		best = askServer(fen, moves, SERVER_BEST, cancelled) -- nil = the game's own Analysis board was asking
	end
	if cancelled() then
		return
	elseif not (best and best.best) then
		publish(rows, "server engine silent, depth " .. rows[1].depth)
		return rows[1]
	end
	-- the server's pick leads, then the client's others, each re-scored by the server
	local list = {}
	for _, row in ipairs(rows) do
		if row.uci == best.best then
			row.v, row.depth = scoreFor(best, side), tonumber(best.depth) or 0
			table.insert(list, 1, row)
		elseif #list < count then
			list[#list + 1] = row
		end
	end
	while #list > count do
		table.remove(list)
	end
	onBest(list[1]) -- before the others are scored, or it would wait ~3s for each of them
	publish(list, "checking the others")
	for _, row in ipairs(table.clone(list)) do
		if row.uci ~= best.best and math.abs(row.v) < MATE - 500 then
			local v, reply, after = scoreAfter(fen, moves, row.uci, side, cancelled)
			if cancelled() then
				return
			elseif v then
				row.v, row.depth = v, tonumber(reply.depth) or 0
				setReply(row, fen, after, reply)
			end
		end
	end
	sortRows(list)
	publish(list, verdict(list))
	log(("%s  %s  depth %d"):format(list[1].san, scoreText(list[1].v), list[1].depth))
	return list[1], list[2]
end

local function work(fen, moves, cancelled)
	local function explain(row, second)
		if not whyOn then
			return
		end
		local ok, reasons = pcall(reasonsFor, fen, moves, row, threat)
		if not ok then
			warn("[rochess] why threw: " .. tostring(reasons))
			return
		end
		local texts = {}
		for i = 1, math.min(WHY_MAX, #reasons) do
			texts[i] = "- " .. reasons[i][1]
		end
		texts[#texts + 1] = compare(row, second)
		lesson = { text = ("Why %s:\n%s"):format(row.san, table.concat(texts, "\n")), clue = reasons[1] and reasons[1][2] }
		dirty = true
	end
	-- the runner-up is scored even when one arrow is shown: "best" means little without what it's better than
	local first, second = analyse(fen, moves, math.max(2, want), cancelled, explain)
	if not first or cancelled() then
		return
	end
	explain(first, second)
	-- last, because it costs another ~3s: what the server answers to the best move, which only Why uses
	if whyOn and not first.reply then
		local v, reply, after = scoreAfter(fen, moves, first.uci, Bot.buildEngine(fen, moves).side, cancelled)
		if cancelled() then
			return
		elseif v then
			setReply(first, fen, after, reply)
			explain(first, second)
		end
	end
end

task.spawn(function()
	local lastKey, seen, lastIdea
	while running do
		local s = App.session
		if s ~= seen then
			seen = s
			table.clear(replies)
		end
		local why = not on and "switched off" or blocked(s)
		local fen, moves
		if not why then
			fen, moves = position(s)
			why = not moves and "can't rebuild this position" or nil
		end
		local key = why or table.concat({ tostring(s), rootKey(fen, moves), want, rev }, "|")
		if key ~= lastKey then
			lastKey = key
			job += 1
			threat, revealed, quickBest, lesson = nil, false, nil, nil
			publish({}, why or "thinking")
			if not why then
				local mine = job
				local function cancelled()
					return not running or job ~= mine or App.session ~= s or blocked(s) ~= nil
				end
				task.spawn(function()
					local ok, err = pcall(work, fen, moves, cancelled)
					if not ok and not cancelled() then
						warn("[rochess] search threw: " .. tostring(err))
						publish({}, "search failed, see F9")
					end
				end)
			end
		end
		-- the piece in your hand, once the client engine has a best move to compare with
		local board = App.board
		local held = ideaOn and not why and quickBest and board and not board.selectingPremove and board.selected
		local ideaKey = held and job .. "|" .. held or nil
		if ideaKey ~= lastIdea then
			lastIdea = ideaKey
			ideaJob += 1
			idea, dirty = nil, true
			if held then
				local mine, best = ideaJob, quickBest
				local function dropped()
					return not running or ideaJob ~= mine or App.session ~= s or blocked(s) ~= nil
				end
				task.spawn(function()
					local ok, err = pcall(rateIdea, fen, moves, Engine.index64ToAlg(held), best, dropped)
					if not ok and not dropped() then
						warn("[rochess] idea threw: " .. tostring(err))
					end
				end)
			end
		end
		task.wait(POLL)
	end
end)

-- board arrows ---------------------------------------------------------------
local IDEA_ID = "zegionIdea"
local function drawIdea(board, rows)
	local keep = {}
	for _, row in ipairs(rows) do -- best first, so a promotion square keeps its best piece
		local to = Engine.algToIndex64(row.uci:sub(3, 4))
		local id = IDEA_ID .. to
		if not keep[id] then
			keep[id] = true
			local _, color = judge(row.cost)
			board:setTint(id, to, color, 0.35)
		end
	end
	for id in table.clone(board.tints or {}) do
		if tostring(id):sub(1, #IDEA_ID) == IDEA_ID and not keep[id] then
			board:setTint(id, nil)
		end
	end
end

local function drawArrows(rows, hintRow, ideaRows)
	local board = App.board
	if not board then
		return
	end
	drawIdea(board, ideaRows or {})
	board:setTint("zegion", hintRow and Engine.algToIndex64(hintRow.uci:sub(1, 2)) or nil, COLORS[1], 0.35)
	for i = 1, SHOW_MAX do
		local id = "zegion" .. i
		local row = rows[i]
		if row then
			local from = Engine.algToIndex64(row.uci:sub(1, 2))
			local to = Engine.algToIndex64(row.uci:sub(3, 4))
			board:setArrow(id, from, to, COLORS[i] or COLOR_REST, i == 1 and 0.1 or 0.4)
		elseif board.arrows[id] then
			board:setArrow(id, nil)
		end
	end
end

-- why card -------------------------------------------------------------------
-- The explanation on the board itself. It lives in the board's own top layer, so it follows the board when that
-- moves, resizes or closes, and everything is sized by Scale because the game puts its own UIScale on top.

-- the CARD_COLS x `tall` spot that covers least. cost[row][col], from 0, as seen on screen
local function pickSpot(cost, tall)
	local bestX, bestY, least = 0, 0, math.huge
	for y = 0, 8 - tall do
		for x = 0, 8 - CARD_COLS do
			local sum = 0
			for row = y, y + tall - 1 do
				for col = x, x + CARD_COLS - 1 do
					sum += cost[row][col]
				end
			end
			if sum < least then
				bestX, bestY, least = x, y, sum
			end
		end
	end
	return bestX, bestY
end
do
	local cost = {}
	for row = 0, 7 do
		cost[row] = {}
		for col = 0, 7 do
			cost[row][col] = (row >= 5 and row <= 6 and col >= 3 and col <= 6) and 0 or 1
		end
	end
	local x, y = pickSpot(cost, 2)
	assert(x == 3 and y == 5)
end

local card

local function screenSquare(board, index)
	local pos = board:sqPos(index)
	return math.clamp(math.floor(pos.X.Scale * 8 + 0.5), 0, 7), math.clamp(math.floor(pos.Y.Scale * 8 + 0.5), 0, 7)
end

-- `marked` = the moves drawn as arrows, so the card keeps off them
local function drawCard(text, marked)
	local board = App.board
	if not (board and text) then
		if card then
			card:Destroy()
			card = nil
		end
		return
	end
	if not (card and card.Parent == board.dragLayer) then
		if card then
			card:Destroy()
		end
		card = Instance.new("TextLabel")
		card.Name = "Why"
		card.Active = false -- clicks go through to the piece under it
		card.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
		card.BackgroundTransparency = 0.15
		card.BorderSizePixel = 0
		card.Font = Enum.Font.GothamMedium
		card.TextColor3 = Color3.fromRGB(240, 240, 240)
		card.TextScaled = true
		card.TextWrapped = true
		card.TextXAlignment = Enum.TextXAlignment.Left
		card.ZIndex = 5
		local limit = Instance.new("UITextSizeConstraint")
		limit.MaxTextSize = 18
		limit.Parent = card
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0.06, 0)
		corner.Parent = card
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft, pad.PaddingRight = UDim.new(0.04, 0), UDim.new(0.03, 0)
		pad.PaddingTop, pad.PaddingBottom = UDim.new(0.05, 0), UDim.new(0.05, 0)
		pad.Parent = card
		card.Parent = board.dragLayer
	end

	local cost = {}
	for row = 0, 7 do
		cost[row] = table.create(8, 0)
		cost[row][0] = 0
	end
	for i = 1, 64 do
		if board.position[i] ~= 0 then
			local col, row = screenSquare(board, i)
			cost[row][col] += 3
		end
	end
	for _, row in ipairs(marked) do
		local x1, y1 = screenSquare(board, Engine.algToIndex64(row.uci:sub(1, 2)))
		local x2, y2 = screenSquare(board, Engine.algToIndex64(row.uci:sub(3, 4)))
		local steps = math.max(math.abs(x2 - x1), math.abs(y2 - y1))
		for i = 0, steps do
			local t = i / steps
			cost[math.floor(y1 + (y2 - y1) * t + 0.5)][math.floor(x1 + (x2 - x1) * t + 0.5)] += 10
		end
	end
	local textLines = 0
	for _, part in ipairs(text:split("\n")) do
		textLines += math.ceil(#part / CARD_CHARS)
	end
	local tall = math.clamp(math.ceil(textLines / CARD_LINES), 1, 3)
	local x, y = pickSpot(cost, tall)
	card.Text = text
	card.Size = UDim2.fromScale(CARD_COLS / 8, tall / 8)
	card.Position = UDim2.fromScale(x / 8, y / 8)
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "RoChess", statusBar = true })
if not Window then
	running = false
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "crown")
local Opts = Tab:AddLeftGroupbox("Show", "eye")
local More = Tab:AddRightGroupbox("Practice", "crown")

Opts:AddToggle("Show", {
	Text = "最佳移动",
	Tooltip = "轮到你时寻找最佳移动。关闭也会停止箭头和“为什么”",
	Default = true,
	Callback = function(state)
		on = state
	end,
})
Opts:AddToggle("Arrows", {
	Text = "箭",
	Tooltip = "绿色 = 最佳，蓝色 = 第二，琥珀色 = 第三",
	Default = true,
	Callback = function(state)
		arrows, dirty = state, true
	end,
})
Opts:AddDropdown("Count", {
	Text = "箭的数量",
	Tooltip = "每次额外移动会给服务器引擎增加约 3 秒",
	Values = { "1", "2", "3", "4", "5" },
	Default = tostring(SHOW_DEFAULT),
	Callback = function(picked)
		want = tonumber(picked) or SHOW_DEFAULT
	end,
})

Opts:AddToggle("Why", {
	Text = "为什么",
	Tooltip = "在面板上说明绿色箭头为什么最佳。仅提示开启时，改为给线索",
	Default = false,
	Callback = function(state)
		whyOn = state
		rev += 1
	end,
})
More:AddToggle("Idea", {
	Text = "检查我的想法",
	Tooltip = "拿起棋子：绿色方块没问题，琥珀色和橙色会损失机会，红色是失误",
	Default = true,
	Callback = function(state)
		ideaOn = state
	end,
})
More:AddToggle("Hint", {
	Text = "仅提示",
	Tooltip = "标记要移动的棋子但隐藏位置。显示移动会展示其余",
	Default = false,
	Callback = function(state)
		hintOnly, revealed, dirty = state, false, true
	end,
})
More:AddButton({
	Text = "显示移动",
	Tooltip = "仅提示开启时，显示本回合完整移动",
	Func = function()
		revealed, dirty = true, true
	end,
})

-- Heartbeat, not the worker: a resumed thread may not write to the panel
local drain = RunService.Heartbeat:Connect(function()
	if card then
		card.Visible = not (App.board and App.board.selected)
	end
	if not dirty then
		return
	end
	dirty = false
	local hiding = hintOnly and not revealed and shown[1] ~= nil
	local rows = hiding and {} or shown
	local ideaRows = {}
	for _, row in ipairs(idea or {}) do
		if not hiding or row.cost >= INACCURACY then -- a green square would give the hint away
			ideaRows[#ideaRows + 1] = row
		end
	end
	pcall(drawArrows, arrows and rows or {}, hiding and shown[1] or nil, ideaRows)
	local whyText = lesson and (hiding and "Clue: " .. (lesson.clue or "-") .. "." or lesson.text) or nil
	local ok, err = pcall(drawCard, whyText, arrows and rows or {})
	if not ok then
		log("card failed:", err)
	end
	pcall(function()
		local best = rows[1] and rows[1].san .. " " .. scoreText(rows[1].v) or "-"
		Window:SetStatus({ { "Best", best }, { "Now", hiding and "hint on" or note } }) -- the note can name the move
	end)
end)

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("RoChess", {})

-- close ----------------------------------------------------------------------
local function stopAll()
	running = false
	drain:Disconnect()
	pcall(drawArrows, {})
	pcall(drawCard, nil)
end

Library:OnUnload(function()
	stopAll()
	getgenv().rochessStop = nil
end)

getgenv().rochessStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().rochessStop = nil
end
