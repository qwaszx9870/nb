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

--[[ Roll a Fisherman -- fishes, rolls, hires, places, collects, upgrades and sells (90920025162454)

     AUTO FISH  : casts at full power from your dock, shakes until the bite, then wins the
                  reel with an input list solved from the seed the bite carries -- the same
                  replay the server runs to judge you. Instant if the server takes it,
                  real time (~5s) if it doesn't; the first refusal decides for the session.
                  Also reels in your dock fishermen's hooks (every 2-5 min), in real time
     AUTO ROLL  : walks to your Roll button and rolls. With Auto Buy off it pauses while a
                  stand shows the threshold rarity or better, and rolls again once you've
                  hired it -- the toggle stays on
     AUTO BUY   : hires the rolled fishermen whose rarity you ticked -- cash only, never a
                  stand the game offers for Robux
     EQUIP BEST : the game's own EquipBest (best fishermen onto the dock, empty spots first;
                  best fish onto the stands) plus your best owned rod
     COLLECT    : every dock crate (EquipBest collects them as it goes) and every stand's
                  cash pad, touched from wherever you are
     UPGRADE    : buys each ticked upgrade the moment its next level is affordable
     CLAIMS     : daily reward, achievements and finished quests, each the moment it's ready;
                  Auto Rebirth (off by default -- it resets cash and spends fish) when the
                  game's own requirement check passes. Never the Robux skip products
     SELL       : sells inventory fish below the keep rarity, after EquipBest has moved the
                  good ones onto your stands. Favorites and "% BEST" fish are never sold

     RightControl rolls it up to a bare Zegion pill, RightAlt hides it outright.
     Stop: getgenv().rollFishermanStop() ]]

-- config ---------------------------------------------------------------------
-- The delays are also editable live in the Settings tab; these are the defaults.
local DELAY = {
	equip = 5, -- EquipBest is a "heavy" call: the server refills those at 1.5/s, 4 max
	collect = 3, -- stand cash pads; the dock crates ride on EquipBest
	sell = 10, -- inventory only fills as fast as the dock and your rod catch
	upgrade = 1, -- gated on your cash locally, so a pass that can't afford sends nothing
	roll = 0.8, -- floor between rolls; grows by ROLL_BACKOFF each time the server refuses
	claim = 20, -- daily / achievements / quests / rebirth; all gated locally, so slow is fine
}
local EQUIP_MIN_GAP = 2 -- collect and sell also call EquipBest; never closer than this
local ROLL_BACKOFF, ROLL_GAP_MAX = 0.5, 5
local ROLL_CONFIRM = 1.5 -- Data.Stats.Rolls moves ~0.1s after a good press (probed)
local HIRE_CONFIRM = 2
local HIRE_REACH = 4.5 -- studs in front of a stand's fisherman; the Hire prompt reaches ~6
local ROLL_REACH = 10 -- the Roll prompt reaches 12 (accepted at 8.5, refused at 36)
local WALK_TIMEOUT = 8
local ARRIVE = 2.5
local DOCK_SPOT = CFrame.new(0, 2.5, 33) -- plot-relative; where the probe cast from
local DOCK_RADIUS = 5
local ROD_KEY = "@Rod" -- Casting.Key: the hotbar key SelectSlot takes for your rod
local CHARGE_HOLD = 0.05 -- the server takes the fill we send (0.05s hold claiming 1 -> power 1)
local SHAKE_FIRST = 2.5 -- Casting.ShakeFirst: the game shows Shake this long after landing
local SHAKE_GAP = 0.7 -- Casting.ShakeGap 0.5 + the pop tween; raise if bites stop coming
local LAUNCH_TIMEOUT = 5
local BITE_TIMEOUT = 40 -- no bite by then: cancel and cast again
local RESULT_TIMEOUT = 12
local REEL_PAD = 0.25 -- real-time mode waits the simulated length plus this
local TOUCH_GAP = 0.1
local PAD_MIN = 1 -- a stand owing less than this isn't worth a touch
local PAY_CONFIRM = 0.6 -- how long a pad gets to pay before it counts as a miss
local TOUCH_STRIKES = 2 -- touch passes that paid nothing before the pads get walked instead
local WALK_COLLECT_EVERY = 20 -- walking takes you off the dock, so it waits for cash to pile up
local AFK_EVERY = 60

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local player = Players.LocalPlayer
local Data = player:WaitForChild("Data")

if getgenv and getgenv().rollFishermanStop then
	getgenv().rollFishermanStop() -- re-running must not stack a second panel/loop
end

-- world ----------------------------------------------------------------------
-- The game's Loader gives every module a metatable whose __index is the table of ALL
-- its modules and controllers. From an executor, require() shares the game's cache
-- (probed: "live, 183 modules"), so Reel, Fishermen, Upgrades and the controllers are
-- the game's own live tables, not copies.
local lib = getmetatable(require(RS.Modules.Gameplay.Content.Rarities))
lib = lib and lib.__index
if type(lib) ~= "table" or not lib.Reel then
	warn("[RollFisherman] the game's modules aren't reachable -- this executor's require() returns fresh copies")
	return
end

-- Every action goes through one remote, net_channel, as a scrambled table signed with a
-- per-session key and a sequence number. Net:Event(name):FireServer(...) is the game's own
-- send path and builds all of that for us; a hand-built packet would be one bad hash away
-- from a strike.
local NetFolder = RS.Modules.Util.Net
local Net = require(NetFolder)
local running = true
local warned = {}

local function fire(name, ...)
	-- Net:Event WaitForChild()s with no timeout; a renamed event would park the caller
	if not NetFolder:FindFirstChild(name) then
		if not warned[name] then
			warned[name] = true
			warn("[RollFisherman] no Net event '" .. name .. "' -- the game renamed it")
		end
		return false
	end
	return (pcall(function(...)
		Net:Event(name):FireServer(...)
	end, ...))
end

local pending -- drained into the Status row on Heartbeat (see gui)
local function say(msg)
	pending = msg
	print("[RollFisherman] " .. msg)
end

-- The server words its refusals ("Buy a fisherman first!", "Must be on a dock to fish!")
-- only in this popup, so it's kept for whoever wants to explain a failure.
local popup = { text = "", at = 0 }
local conns = {}
table.insert(
	conns,
	NetFolder:WaitForChild("Popup").OnClientEvent:Connect(function(kind, text)
		if kind == "Error" then
			popup.text, popup.at = tostring(text), os.clock()
		end
	end)
)
local function recentError(since)
	return popup.at >= since and popup.text or nil
end

local function root()
	local c = player.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

local function humanoid()
	local c = player.Character
	return c and c:FindFirstChildOfClass("Humanoid")
end

local function myPlot()
	local plots = workspace:FindFirstChild("Scriptable")
	plots = plots and plots:FindFirstChild("Plots")
	plots = plots and plots:FindFirstChild("Buildings")
	for _, m in ipairs(plots and plots:GetChildren() or {}) do
		if tonumber(m:GetAttribute("Owner")) == player.UserId then
			return m
		end
	end
	return nil
end

local function posOf(x)
	if not x then
		return nil
	elseif x:IsA("ProximityPrompt") then
		return posOf(x.Parent)
	elseif x:IsA("Attachment") then
		return x.WorldPosition
	elseif x:IsA("BasePart") then
		return x.Position
	elseif x:IsA("Model") then
		return x:GetPivot().Position
	end
	return nil
end

local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end

local function distTo(x)
	local r, p = root(), posOf(x)
	return (r and p) and (r.Position - p).Magnitude or math.huge
end

-- The game ships a client anti-cheat (ReplicatedFirst.CRYABOUTIT) that snaps you back
-- and reports any move over 8 studs your velocity doesn't explain, so nothing here
-- teleports: every leg is walked. MoveTo only steers and gives up after ~8s, so it is
-- re-issued each beat.
local function walkTo(pos, alive)
	local deadline = os.clock() + WALK_TIMEOUT
	while os.clock() < deadline and alive() do
		local r, h = root(), humanoid()
		if not (r and h) or h.Health <= 0 then
			return false
		end
		if flat(pos - r.Position).Magnitude < ARRIVE then
			return true
		end
		h:MoveTo(pos)
		task.wait(0.25)
	end
	return false
end

-- Fishing parks you on the dock for a whole cast; rolling walks you to the Roll button.
-- One of them at a time, released on every path. Returns whether fn RAN.
local busy = false
local function claim(fn, alive)
	while busy do
		if not alive() then
			return false
		end
		task.wait(0.1)
	end
	busy = true
	local ok, err = pcall(fn)
	busy = false
	if not ok then
		warn("[RollFisherman] " .. tostring(err))
	end
	return true
end

local function rarityOrder(rarity)
	return lib.Rarities:Order(rarity)
end

local function ticked(values)
	local set = {}
	for k, v in pairs(values) do
		if type(v) == "string" then
			set[v] = true -- list form: 1 -> "Common"
		elseif type(v) == "table" and v.Title then
			set[v.Title] = true -- row form
		elseif v then
			set[k] = true -- map form: "Common" -> true
		end
	end
	return set
end
assert(ticked({ "Common", "Rare" }).Rare, "the list form ticks its names")
assert(ticked({ Common = true }).Common, "the map form ticks its keys")
assert(not ticked({ Common = false }).Common, "an unticked key in the map form stays off")

-- reel -----------------------------------------------------------------------
-- Reel.lua is a seeded simulation, and the server judges a catch by replaying your
-- inputs (Reel:Judge) from the seed the Bite hands you. So the winning input list is
-- found here, offline, and checked with that same Judge before it is sent. PD on the
-- bar's left edge; a few damping values, the shortest win kept. Offline over 400 seeds:
-- every one a judged win in 5.08s of game time (the design floor is 4.0s).
local Reel = lib.Reel
local function solve(seed, shape, width, sure)
	local best
	for _, kd in ipairs({ 0.2, 0.35, 0.5, 0.8 }) do
		local s = Reel:Begin(seed, shape, width, false)
		local lim, won = Reel:Limit(sure), nil
		while s.Steps < lim do
			local err = (Reel:FishAt(s) - s.Width / 2) - s.Left
			Reel:Frame(s, err - s.Velocity * kd > 0)
			won = Reel:Result(s, sure)
			if won ~= nil then
				break
			end
		end
		if won and (not best or s.Steps < best.Steps) then
			best = s
		end
	end
	return best
end

local reelWorks = pcall(function()
	local shape = Reel:Shape(8)
	local s = solve(7919, shape, Reel.Width, false)
	assert(s and Reel:Judge(7919, shape, Reel.Width, { Held = false, Flips = s.Flips, Steps = s.Steps }, false))
end)
if not reelWorks then
	warn("[RollFisherman] the reel solver no longer wins against the game's Reel module -- Auto Fish is off")
end

-- The game's own reel panel would open on a reel we answer and, with nobody holding,
-- submit a LOSS ~2.7s in -- ahead of a real-time answer. It also declines any reel that
-- arrives while another is open. So while Auto Fish runs it stays shut for every seeded
-- reel -- rod bites and dock hooks alike -- and this script answers them all.
local RC = lib.ReelController
local rcOpen0 = RC and rawget(RC, "Open")
local fishing = false
if rcOpen0 then
	RC.Open = function(self, p, ...)
		if fishing and reelWorks and type(p) == "table" and p.Seed then
			return
		end
		return rcOpen0(self, p, ...)
	end
end

-- Shape, width and cap the way ReelController:Open reads a reel payload. The width
-- must match the server's, or the replay drifts: the payload's when it names one,
-- else the panel's measured Capture width, as Open does.
local function reelParams(rl)
	local shape = (rl.Hop and rl.Rest) and { Hop = rl.Hop, Rest = rl.Rest } or Reel:Shape(rarityOrder(rl.Rarity))
	local width = type(rl.Width) == "number" and rl.Width or nil
	if not width then
		local ok, w = pcall(function()
			return RC:Width()
		end)
		width = ok and tonumber(w) or Reel.Width
	end
	return shape, width, rl.Sure == true
end

-- A dock fisherman's hook ("<Fisher> hooked onto a <fish>! ... help reel it in") comes
-- on Net.Reel every 2-5 min and waits minutes for you (Reel.Deadline 240-360s), so
-- there's nothing to win by racing it: always answered in real time, on its own thread
-- -- it needs no character, so it never waits on a cast. Hooks count as reeled catches,
-- so they roll for gold piles and contracts like a rod catch does.
local hooks = 0
table.insert(
	conns,
	NetFolder:WaitForChild("Reel").OnClientEvent:Connect(function(rl)
		if not (fishing and reelWorks and type(rl) == "table" and rl.Seed) then
			return
		end
		task.spawn(function()
			local shape, width, sure = reelParams(rl)
			local s = solve(rl.Seed, shape, width, sure)
			if not s then
				say("no winning reel for " .. tostring(rl.Fisher or "a dock") .. "'s hook")
				return
			end
			task.wait(s.Steps * Reel.Tick + REEL_PAD)
			-- sent even if Auto Fish went off meanwhile: the panel was shut when it came
			local source = type(rl.Source) == "string" and rl.Source or "Reel"
			fire(source, { Held = false, Flips = s.Flips, Steps = s.Steps }) -- Net: Reel({Held, Flips, Steps})
			hooks += 1
			say(
				string.format(
					"answered %s's hook on %s -- %d this session",
					tostring(rl.Fisher or "a fisherman"),
					tostring(rl.Named or rl.Id or "a fish"),
					hooks
				)
			)
		end)
	end)
)

-- fish -----------------------------------------------------------------------
-- Net.RAFCast: Charge -> Launch -> Landed -> Bite{Reel=...} -> Result{Won, Cooldown},
-- or Abort{reason}. Queued so a Launch and Landed arriving between polls both count.
local castQ = {}
table.insert(
	conns,
	NetFolder:WaitForChild("RAFCast").OnClientEvent:Connect(function(kind, id, x)
		if fishing then
			table.insert(castQ, { kind = kind, id = id, x = x })
		end
	end)
)

local function nextCast(timeout, alive)
	local deadline = os.clock() + timeout
	while alive() and os.clock() < deadline do
		local e = table.remove(castQ, 1)
		if e then
			return e
		end
		task.wait()
	end
	return nil
end

local reelAsap, asapWins, caught = true, 0, 0

-- one full cast; returns a reason when it ends without a result
local function castOnce(alive)
	local plot = myPlot()
	if not plot then
		return "you don't own a plot yet"
	end
	local spot = (plot:GetPivot() * DOCK_SPOT).Position
	local r = root()
	if not r or flat(spot - r.Position).Magnitude > DOCK_RADIUS then
		walkTo(spot, alive)
	end
	if Data.Held.Value ~= ROD_KEY then
		fire("SelectSlot", ROD_KEY) -- Net: SelectSlot(key)
		local t = os.clock() + 2
		repeat
			task.wait(0.1)
		until Data.Held.Value == ROD_KEY or os.clock() > t
	end

	table.clear(castQ)
	local t0 = os.clock()
	fire("RAFCastCharge") -- Net: RAFCastCharge()
	task.wait(CHARGE_HOLD)
	fire("RAFCastRelease", 1) -- Net: RAFCastRelease(fill); 1 is PERFECT, x2 catch luck

	repeat
		local e = nextCast(LAUNCH_TIMEOUT, alive)
		if not e then
			return alive() and ("no cast reply" .. (recentError(t0) and (": " .. recentError(t0)) or "")) or nil
		elseif e.kind == "Abort" then
			return "cast aborted: " .. tostring(e.x)
		end
	until e.kind == "Landed"

	-- A bite never came in 11s with nobody shaking, and came right after the 8th shake
	-- by hand: shaking is what earns it. Net: Shake()
	local nextShake, deadline, bite = os.clock() + SHAKE_FIRST, os.clock() + BITE_TIMEOUT, nil
	while alive() and os.clock() < deadline do
		local e = table.remove(castQ, 1)
		if e and e.kind == "Bite" then
			bite = e.x
			break
		elseif e and (e.kind == "Abort" or e.kind == "Result") then
			return "cast ended early: " .. tostring(e.x)
		end
		if os.clock() >= nextShake then
			fire("Shake")
			nextShake = os.clock() + SHAKE_GAP
		end
		task.wait()
	end
	if not bite then
		fire("RAFCastCancel") -- Net: RAFCastCancel()
		return alive() and ("no bite in " .. BITE_TIMEOUT .. "s -- raise SHAKE_GAP") or nil
	end

	local rl = type(bite) == "table" and bite.Reel
	if type(rl) ~= "table" or not rl.Seed then
		return "bite without a reel seed"
	end
	local shape, width, sure = reelParams(rl)
	local biteAt = os.clock()
	local s = solve(rl.Seed, shape, width, sure)
	if not s then
		return "no winning reel for seed " .. tostring(rl.Seed)
	end
	local asap = reelAsap
	if not asap then
		task.wait(math.max(s.Steps * Reel.Tick + REEL_PAD - (os.clock() - biteAt), 0))
	end
	-- Net: CastReel({Held, Flips, Steps}) -- the server replays it from the seed
	fire(rl.Source or "CastReel", { Held = false, Flips = s.Flips, Steps = s.Steps })

	local e
	repeat
		e = nextCast(RESULT_TIMEOUT, alive)
	until not e or e.kind == "Result" or e.kind == "Abort"
	if not (e and e.kind == "Result" and type(e.x) == "table") then
		return "no result for the reel"
	end
	if e.x.Won then
		caught += 1
		asapWins += asap and 1 or 0
		say(string.format("caught %s (%s) -- %d this session", tostring(e.x.Name or e.x.Fish), tostring(e.x.Rarity), caught))
	elseif asap and asapWins == 0 then
		-- never won instantly, so the server times the reel: wait it out from now on
		reelAsap = false
		say(string.format("instant reel refused -- reeling in real time (~%.1fs) from now on", s.Steps * Reel.Tick))
	else
		say("lost a reel (" .. tostring(e.x.Fish) .. ")")
	end
	task.wait(tonumber(e.x.Cooldown) or 1)
	return nil
end

-- roll & hire ----------------------------------------------------------------
local wantedBuy = {} -- rarity -> true
local rollStopAt = "Legendary"
local buyOn = false
local rollGap = DELAY.roll

local function rolled()
	-- Data.Rolled: {"G":guarantee,"R":[{"I":fisherId,"C":stock}, x3]}; "" = hired/empty
	local ok, t = pcall(HttpService.JSONDecode, HttpService, Data.Rolled.Value)
	return ok and type(t) == "table" and type(t.R) == "table" and t.R or {}
end

local function hirePrompt(plot, i)
	local stand = plot:FindFirstChild("RollStands")
	stand = stand and stand:FindFirstChild(tostring(i))
	for _, d in ipairs(stand and stand:GetDescendants() or {}) do
		if d:IsA("ProximityPrompt") and d.Name == "Hire" then
			return d
		end
	end
	return nil
end

-- Spot in front of a stand, on the Roll button's side: within Hire reach of the
-- fisherman and within Roll reach of the button, so a roll-and-hire pass never
-- walks back.
local function hireSpot(prompt, button)
	local p, b = posOf(prompt), button.Position
	local dir = flat(b - p)
	dir = dir.Magnitude > 0.1 and dir.Unit or Vector3.new(0, 0, -1)
	return Vector3.new(p.X, b.Y, p.Z) + dir * HIRE_REACH
end

-- Hire prompts: fireproximityprompt, in range. Two ways it could bill you, both refused:
-- the stand the game sells for Robux ("Buy with Robux"), and a fisherman you can't
-- afford, which the game answers with the same Robux offer.
local function hire(plot, button, i, def, alive)
	local prompt = hirePrompt(plot, i)
	if not prompt or not prompt.Enabled or prompt.ActionText:lower():find("robux") then
		return false
	end
	local price = lib.Fishermen:Price(def, Data)
	if price > Data.Cash.Value then
		say(string.format("can't afford %s (%s$)", def.Name, tostring(price)))
		return false
	end
	walkTo(hireSpot(prompt, button), alive)
	if distTo(prompt) > prompt.MaxActivationDistance then
		say("couldn't get in reach of stand " .. i)
		return false
	end
	local before = Data.Stats.Hired.Value
	pcall(fireproximityprompt, prompt)
	local t = os.clock() + HIRE_CONFIRM
	repeat
		task.wait(0.1)
	until Data.Stats.Hired.Value ~= before or os.clock() > t
	if Data.Stats.Hired.Value ~= before then
		say(string.format("hired %s (%s)", def.Name, def.Rarity))
		return true
	end
	return false
end

-- The stand holding the best rolled fisherman at or above the stop rarity, as a message.
local function worthStopping(list)
	local best, bestI
	for i, entry in ipairs(list) do
		local def = entry.I and entry.I ~= "" and lib.Fishermen:Find(entry.I)
		if def and rarityOrder(def.Rarity) >= rarityOrder(rollStopAt) and (not best or rarityOrder(def.Rarity) > rarityOrder(best.Rarity)) then
			best, bestI = def, i
		end
	end
	return best and string.format("%s (%s) on stand %d", best.Name, best.Rarity, bestI) or nil
end

-- The Rolls counter and the Rolled result are two values, and reading Rolled the moment
-- the counter moved could read the PREVIOUS roll -- which is how a Mythical got rolled
-- over with the stop set at Legendary. rollSeen counts Rolled writes so a press waits
-- for its own result, and the stands are judged from the live value before every press.
local rollSeen = 0
table.insert(
	conns,
	Data.Rolled.Changed:Connect(function()
		rollSeen += 1
	end)
)

-- one roll, then the hires it earned. Returns a reason to stop Auto Roll, or nil.
local lastHold -- the hold message last shown, so a paused roll says it once
local function rollOnce(alive)
	-- With Auto Buy off, a stand at or above the stop rarity pauses rolling rather than
	-- ending it: the next roll would throw that stand away. Hire it by hand and the
	-- stand empties, this clears, and rolling picks up on the next pass.
	local hold = not buyOn and worthStopping(rolled())
	if hold then
		if hold ~= lastHold then
			lastHold = hold
			say(hold .. " -- paused; hire it and rolling resumes")
		end
		return nil
	elseif lastHold then
		lastHold = nil
		say("stand cleared -- rolling again")
	end
	local plot = myPlot()
	local button = plot and plot:FindFirstChild("RollButton")
	local prompt = button and button:FindFirstChild("Roll")
	if not prompt then
		return "no Roll button on your plot"
	end
	if distTo(button) > ROLL_REACH then
		local s1 = hirePrompt(plot, 1)
		walkTo(s1 and hireSpot(s1, button) or button.Position, alive)
	end
	local before, seen, t0 = Data.Stats.Rolls.Value, rollSeen, os.clock()
	pcall(fireproximityprompt, prompt) -- the Roll prompt; no remote behind it
	repeat
		task.wait(0.05)
	until rollSeen ~= seen or os.clock() - t0 > ROLL_CONFIRM
	-- The counter moved but Rolled didn't: identical result string (three commons over
	-- three commons) or a late write. Give the write a moment before deciding on stale data.
	if rollSeen == seen and Data.Stats.Rolls.Value ~= before then
		task.wait(0.3)
	end
	if Data.Stats.Rolls.Value == before and rollSeen == seen then
		local why = recentError(t0)
		if why and why:lower():find("first") then
			return why -- "Buy a fisherman first!": the next roll needs a hire
		end
		rollGap = math.min(ROLL_GAP_MAX, rollGap + ROLL_BACKOFF)
		return nil
	end

	if not buyOn then
		return nil -- the next pass judges this roll before pressing again
	end
	for i, entry in ipairs(rolled()) do
		local def = entry.I and entry.I ~= "" and lib.Fishermen:Find(entry.I)
		if def and wantedBuy[def.Rarity] then
			hire(plot, button, i, def, alive)
		end
	end
	return nil
end

-- base -----------------------------------------------------------------------
-- Net: EquipBest() -- probed from 36 studs off: "Placed 4 fish and 5 fishermen -
-- Collected 7 fish!". It is the game's own best-first placement (dock and stands, empty
-- spots first) AND the only free collect-all for the dock crates. Shared by three
-- toggles, so it's gated here rather than in each loop.
local lastEquip = -math.huge
local function equipBest()
	if os.clock() - lastEquip < EQUIP_MIN_GAP then
		return
	end
	lastEquip = os.clock()
	fire("EquipBest")
end

local function bestRod()
	-- Rods.List runs weakest to strongest (Distance 30 .. 360); Data.Rods holds what you own
	local best
	for _, r in ipairs(lib.Rods.List) do
		local owned = Data.Rods:FindFirstChild(r.Id)
		if owned and owned.Value == true and (not best or (r.Distance or 0) > (best.Distance or 0)) then
			best = r
		end
	end
	return best
end

local function equipPass()
	equipBest()
	local rod = bestRod()
	if rod and Data.EquippedRod.Value ~= rod.Id then
		fire("EquipRod", rod.Id) -- Net: EquipRod(id)
		say("equipped " .. tostring(rod.Name))
	end
end

-- What a stand owes you. Data.Stands.<n>.Banked is NOT it: Banked only moves when the
-- stand is re-seated (EquipBest folds the accrued cash into it and resets Since), and
-- in between the money accrues from Since at the fish's rate -- Stands:Pending. So
-- Banked + Pending is what a pad pays, it survives an EquipBest unchanged, and it only
-- drops when you're paid.
local function owed(stand)
	local banked, since, id = stand:FindFirstChild("Banked"), stand:FindFirstChild("Since"), stand:FindFirstChild("Id")
	local variant = stand:FindFirstChild("Variant")
	local pend = 0
	if since and id and id.Value ~= "" then
		local ok, x = pcall(
			lib.Stands.Pending,
			lib.Stands,
			id.Value,
			since.Value,
			math.floor(workspace:GetServerTimeNow()),
			variant and variant.Value,
			Data
		)
		pend = ok and tonumber(x) or 0
	end
	return (banked and banked.Value or 0) + pend
end

-- Stand money is paid by stepping on that stand's pad (MoneyButtons.TopPart.<n>, a
-- server Touched -- no client script handles it). A touch from afar is tried first; if
-- the server wants you actually on the pad, those pay nothing and the pads get walked.
local padMode, touchStrikes, lastWalk = "touch", 0, -math.huge

local function padsOwing(plot)
	local pads = plot:FindFirstChild("MoneyButtons")
	pads = pads and pads:FindFirstChild("TopPart")
	local list = {}
	for _, stand in ipairs(Data.Stands:GetChildren()) do
		local pad = pads and pads:FindFirstChild(stand.Name)
		local due = owed(stand)
		if pad and due >= PAD_MIN then
			list[#list + 1] = { pad = pad, stand = stand, before = due }
		end
	end
	return list
end

local function paid(p)
	return owed(p.stand) < p.before * 0.5
end

local function touchPads(list)
	local r = root()
	if not r then
		return 0
	end
	for _, p in ipairs(list) do
		firetouchinterest(r, p.pad, 0)
	end
	task.wait(TOUCH_GAP)
	for _, p in ipairs(list) do
		firetouchinterest(r, p.pad, 1)
	end
	task.wait(PAY_CONFIRM)
	local n = 0
	for _, p in ipairs(list) do
		n += paid(p) and 1 or 0
	end
	return n
end

local function walkPads(list, alive)
	local n = 0
	while #list > 0 and alive() do
		-- always the nearest pad left, so a row is walked end to end once
		table.sort(list, function(a, b)
			return distTo(a.pad) < distTo(b.pad)
		end)
		local p = table.remove(list, 1)
		walkTo(p.pad.Position, alive)
		local t = os.clock() + PAY_CONFIRM
		repeat
			task.wait(0.05)
		until paid(p) or os.clock() > t
		n += paid(p) and 1 or 0
	end
	return n
end

local function collectPass(alive)
	equipBest() -- the dock crates
	local plot = myPlot()
	local list = plot and padsOwing(plot) or {}
	if #list == 0 then
		return
	end
	if padMode == "touch" and firetouchinterest then
		if touchPads(list) > 0 then
			touchStrikes = 0
			return
		end
		touchStrikes += 1
		if touchStrikes < TOUCH_STRIKES then
			return
		end
		padMode = "walk"
		say("touching stand pads from afar pays nothing here -- walking over them instead")
	end
	if os.clock() - lastWalk < WALK_COLLECT_EVERY then
		return
	end
	lastWalk = os.clock()
	local n = 0
	claim(function()
		n = walkPads(list, alive)
	end, alive)
	say(
		n > 0 and string.format("collected %d stand%s", n, n == 1 and "" or "s")
			or "walked the stand pads and nothing paid -- tell me what the pads do by hand"
	)
end

local wantedUpgrades = {} -- upgrade key -> true
local function upgradePass(alive)
	for _, u in ipairs(lib.Upgrades:Visible()) do
		if not alive() then
			return
		end
		local cost = wantedUpgrades[u.Key] and lib.Upgrades:Next(Data, u)
		if cost and cost <= Data.Cash.Value then
			local lvl = lib.Upgrades:Level(Data, u.Key)
			fire("BuyUpgrade", u.Key) -- Net: BuyUpgrade(key)
			local t = os.clock() + 1.5
			repeat
				task.wait(0.1)
			until lib.Upgrades:Level(Data, u.Key) ~= lvl or os.clock() > t
			if lib.Upgrades:Level(Data, u.Key) ~= lvl then
				say(string.format("%s -> level %d", u.Name, lib.Upgrades:Level(Data, u.Key)))
			end
		end
	end
end

local keepFrom = "Legendary" -- "None" sells every rarity the game lets you sell
local function sellPass(alive)
	-- move the best fish onto the stands first, so what's left in the bag is the rest
	equipBest()
	task.wait(1)
	local favs = Data:FindFirstChild("Favorites")
	local keep = keepFrom ~= "None" and rarityOrder(keepFrom) or math.huge
	for _, stack in ipairs(Data.Inventory.Fish:GetChildren()) do
		if not alive() then
			return
		end
		local id = lib.Stacks:Split(stack.Name)
		local def = lib.Fish:Find(id)
		local fav = favs and favs:FindFirstChild(stack.Name)
		if
			def
			and not (fav and fav.Value == true)
			and lib.Rarities:Sellable(def.Rarity)
			and not lib.Fish:Percent(def)
			and rarityOrder(def.Rarity) < keep
		then
			fire("SellStack", stack.Name) -- Net: SellStack(key); works from anywhere (probed)
			task.wait(0.15)
		end
	end
end

-- claims ---------------------------------------------------------------------
-- Free progression remotes. Each pass is gated on the game's own modules reading Data, so
-- a pass with nothing to claim sends nothing. Never wired: SkipRebirth / ResetQuests /
-- MutationRerolls -- those are Robux products (Rebirth.SkipProducts, Quests.Product).
local function dailyPass()
	local lc = Data:FindFirstChild("Daily") and Data.Daily:FindFirstChild("LastClaim")
	-- no LastClaim row: can't tell, the server refuses a too-early claim for free
	if lc and lib.Daily and lib.Daily:Remaining(lc.Value) > 0 then
		return
	end
	local before = lc and lc.Value
	fire("ClaimDaily")
	if lc then
		local t = os.clock() + 1.5
		repeat
			task.wait(0.1)
		until lc.Value ~= before or os.clock() > t
		if lc.Value ~= before then
			say("claimed the daily reward")
		end
	end
end

local function achievementPass()
	local ctl = lib.AchievementController
	local ready = true -- ponytail: no controller to ask -> fire on the beat, server ignores an empty claim
	if ctl and ctl.Achievements and ctl.Look then
		ready = false
		for _, a in ipairs(ctl.Achievements.List) do
			if ctl:Look(a) == "Done" then
				ready = true
				break
			end
		end
	end
	if ready then
		fire("AchievementClaimAll")
	end
end

local function questPass(alive)
	local Q = lib.Quests
	if not Q then
		return
	end
	for _, id in ipairs(Q:Ids(Data)) do
		if not alive() then
			return
		end
		local def = Q:Find(id)
		if def and not Q:Claimed(Data, id) and Q:Progress(Data, id) >= def.Target then
			fire(Q.ClaimEvent, id) -- Net: QuestClaim(id)
			say("claimed quest " .. def.Name)
			task.wait(0.5)
		end
	end
end

local function rebirthPass()
	local R = lib.Rebirth
	if not R then
		return
	end
	local lvl = R:Level(Data)
	if R:Maxed(lvl) or not R:Check(Data) then
		return
	end
	fire("Rebirth")
	local t = os.clock() + 3
	repeat
		task.wait(0.2)
	until R:Level(Data) ~= lvl or os.clock() > t
	if R:Level(Data) ~= lvl then
		say("rebirthed -> " .. R:Level(Data))
	end
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window = panel({ game = "Roll a Fisherman", folder = "RollAFisherman", size = UDim2.fromOffset(520, 460) })
if not Window then
	running = false
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	if rcOpen0 then
		RC.Open = rcOpen0
	end
	return
end

local stoppers = {}

-- A looping toggle with its own generation counter: off-then-on inside one delay can't
-- leave the old thread alive, and only the current generation may switch the row off.
local function loopToggle(sec, opts)
	local on, gen, row = false, 0, nil
	local function kill()
		on = false
		gen += 1
		if opts.off then
			opts.off()
		end
	end
	row = sec:Toggle({
		Title = opts.title,
		Desc = opts.desc,
		Value = false,
		Callback = function(state)
			if not state then
				kill()
				return
			end
			local refusal = opts.check and opts.check()
			if refusal then
				say(refusal)
				task.defer(function()
					pcall(row.Set, row, false)
				end)
				return
			end
			on = true
			gen += 1
			local mine = gen
			if opts.on then
				opts.on()
			end
			local function alive()
				return running and on and gen == mine
			end
			task.spawn(function()
				while alive() do
					local ok, why = pcall(opts.body, alive)
					if not ok then
						warn("[RollFisherman] " .. opts.title .. ": " .. tostring(why))
					elseif why and alive() then
						-- the loop asked to stop, with a reason the user should read
						kill()
						pcall(row.Set, row, false)
						say(why)
						return
					end
					task.wait(opts.delay())
				end
			end)
		end,
	})
	table.insert(stoppers, kill)
	return row
end

local rarityKeys, rollRarities = {}, {}
for _, r in ipairs(lib.Rarities.List) do
	if lib.Fish:Exists(r.Key) then
		table.insert(rarityKeys, r.Key)
	end
	if lib.Rolling:Exists(r.Key) then
		table.insert(rollRarities, r.Key)
	end
end

local Farm = Window:Tab({ Title = "刷取", Icon = "solar:home-2-bold" })
local line = Farm:Paragraph({ Title = "状态", Desc = "idle" })

local fishSec = Farm:Section({ Title = "钓鱼", Icon = "solar:bolt-circle-bold", Box = true, BoxBorder = true, Opened = true })
loopToggle(fishSec, {
	title = "Auto Fish",
	desc = "Walks to your dock and casts, shakes and reels on its own, and reels in your dock fishermen's hooks",
	check = function()
		return not reelWorks and "the reel solver is broken for this game version" or nil
	end,
	on = function()
		fishing = true
	end,
	off = function()
		fishing = false
	end,
	body = function(alive)
		local why
		claim(function()
			why = castOnce(alive)
		end, alive)
		if not alive() then
			fire("RAFCastCancel") -- switched off mid-cast: don't leave the line in the water
		elseif why then
			say(why)
			if why:find("plot") then
				return why
			end
			task.wait(1)
		end
		return nil
	end,
	delay = function()
		return 0
	end,
})

local rollSec = Farm:Section({ Title = "抽取", Icon = "solar:refresh-circle-bold", Box = true, BoxBorder = true, Opened = true })
rollSec:Dropdown({
	Title = "自动抽取暂停于",
	Desc = "With Auto Buy off, a stand showing this rarity or better pauses rolling until you hire it",
	Values = rollRarities,
	Value = rollStopAt,
	Callback = function(v)
		if table.find(rollRarities, v) then
			rollStopAt = v
		end
	end,
})
rollSec:Dropdown({
	Title = "自动购买稀有度",
	Desc = "Hired as they roll, cash only",
	Values = rollRarities,
	Value = {},
	Multi = true,
	AllowNone = true,
	Callback = function(picked)
		table.clear(wantedBuy)
		for k in pairs(ticked(picked)) do
			wantedBuy[k] = true
		end
	end,
})
loopToggle(rollSec, {
	title = "Auto Roll",
	desc = "Walks to your Roll button and keeps rolling",
	check = function()
		return not fireproximityprompt and "this executor has no fireproximityprompt -- can't press Roll" or nil
	end,
	on = function()
		rollGap, lastHold = DELAY.roll, nil
	end,
	body = function(alive)
		local why
		claim(function()
			why = rollOnce(alive)
		end, alive)
		return why
	end,
	delay = function()
		return rollGap
	end,
})
rollSec:Toggle({
	Title = "自动购买",
	Desc = "Auto Roll hires the ticked rarities instead of stopping on them",
	Value = false,
	Callback = function(state)
		buyOn = state
		if state and next(wantedBuy) == nil then
			say("Auto Buy is on but no rarity is ticked -- nothing will be hired")
		end
	end,
})

local Base = Window:Tab({ Title = "基地", Icon = "solar:box-bold" })
local baseSec = Base:Section({ Title = "码头与支架", Icon = "solar:box-bold", Box = true, BoxBorder = true, Opened = true })
loopToggle(baseSec, {
	title = "Equip best",
	desc = "Best fishermen onto the dock (empty spots first), best fish onto the stands, best owned rod",
	body = function()
		equipPass()
	end,
	delay = function()
		return DELAY.equip
	end,
})
loopToggle(baseSec, {
	title = "Auto Collect",
	desc = "Dock crates and stand cash; walks over the cash pads if touching them from afar doesn't pay",
	body = collectPass,
	delay = function()
		return DELAY.collect
	end,
})

local upSec = Base:Section({ Title = "升级", Icon = "solar:arrow-up-bold", Box = true, BoxBorder = true, Opened = true })
local upNames = {}
for _, u in ipairs(lib.Upgrades:Visible()) do
	table.insert(upNames, u.Key)
	wantedUpgrades[u.Key] = true
end
upSec:Dropdown({
	Title = "要购买的升级",
	Values = upNames,
	Value = upNames,
	Multi = true,
	AllowNone = true,
	Callback = function(picked)
		table.clear(wantedUpgrades)
		for k in pairs(ticked(picked)) do
			wantedUpgrades[k] = true
		end
	end,
})
loopToggle(upSec, {
	title = "Auto Upgrade",
	desc = "Buys the next level of each ticked upgrade as soon as you can afford it",
	body = upgradePass,
	delay = function()
		return DELAY.upgrade
	end,
})

local sellSec = Base:Section({ Title = "出售中", Icon = "solar:dollar-bold", Box = true, BoxBorder = true, Opened = true })
local keepValues = { "None" }
for _, k in ipairs(rarityKeys) do
	table.insert(keepValues, k)
end
sellSec:Dropdown({
	Title = "保留此稀有度及以上",
	Values = keepValues,
	Value = keepFrom,
	Callback = function(v)
		if table.find(keepValues, v) then
			keepFrom = v
		end
	end,
})
loopToggle(sellSec, {
	title = "Auto Sell",
	desc = "Sells fish below the keep rarity, after the best go onto your stands",
	body = sellPass,
	delay = function()
		return DELAY.sell
	end,
})

local Claims = Window:Tab({ Title = "领取", Icon = "solar:gift-bold" })
local claimSec = Claims:Section({ Title = "免费奖励", Icon = "solar:gift-bold", Box = true, BoxBorder = true, Opened = true })
for _, spec in ipairs({
	{ "Auto Daily", "Claims the daily reward the moment its cooldown ends", dailyPass },
	{ "Auto Achievements", "Claim All whenever one is done", achievementPass },
	{ "Auto Quests", "Claims each of today's quests once its target is met", questPass },
}) do
	loopToggle(claimSec, {
		title = spec[1],
		desc = spec[2],
		body = spec[3],
		delay = function()
			return DELAY.claim
		end,
	})
end
local rebSec = Claims:Section({ Title = "重生", Icon = "solar:refresh-bold", Box = true, BoxBorder = true, Opened = true })
loopToggle(rebSec, {
	title = "Auto Rebirth",
	desc = "Rebirths as soon as the game says you meet the requirements. It resets your cash and spends the required fish -- leave off until you want that. Never buys the Robux skip",
	check = function()
		return not lib.Rebirth and "the game's Rebirth module isn't reachable" or nil
	end,
	body = rebirthPass,
	delay = function()
		return DELAY.claim
	end,
})

local Settings = Window:Tab({ Title = "设置", Icon = "solar:settings-bold" })
local delaySec = Settings:Section({ Title = "延迟（秒）", Icon = "solar:clock-circle-bold", Box = true, BoxBorder = true, Opened = true })
for _, spec in ipairs({
	{ "equip", "Equip best", 2 },
	{ "collect", "Auto Collect", 1 },
	{ "sell", "Auto Sell", 2 },
	{ "upgrade", "Auto Upgrade", 0.5 },
	{ "roll", "Auto Roll floor", 0.3 },
	{ "claim", "Claims (daily, quests, rebirth)", 5 },
}) do
	local key, title, floor = spec[1], spec[2], spec[3]
	delaySec:Input({
		Title = title,
		Desc = "at least " .. floor,
		Value = tostring(DELAY[key]),
		Placeholder = tostring(DELAY[key]),
		Callback = function(v)
			local n = tonumber(v)
			if n then
				DELAY[key] = math.max(n, floor)
				if key == "roll" then
					rollGap = DELAY.roll
				end
			end
		end,
	})
end
delaySec:Input({
	Title = "摇动间隔",
	Desc = "between Shake clicks while waiting for a bite; raise it if bites stop coming",
	Value = tostring(SHAKE_GAP),
	Placeholder = tostring(SHAKE_GAP),
	Callback = function(v)
		SHAKE_GAP = math.max(tonumber(v) or SHAKE_GAP, 0.3)
	end,
})

-- Drains whatever a loop thread last left: a resumed thread loses the capability to
-- write the panel, the Heartbeat doesn't.
table.insert(
	conns,
	RunService.Heartbeat:Connect(function()
		if pending == nil then
			return
		end
		local msg = pending
		pending = nil
		pcall(function()
			line:SetDesc(msg)
		end)
	end)
)

-- anti-afk -------------------------------------------------------------------
-- Idled is the last warning before the 20-minute kick; the 60s nudge keeps the timer
-- far from it in case one Idled is missed. ponytail: always on, no toggle.
local hasVU, vu = pcall(game.GetService, game, "VirtualUser")
local function nudge()
	if not hasVU then
		return
	end
	local cf = workspace.CurrentCamera and workspace.CurrentCamera.CFrame or CFrame.new()
	pcall(function()
		vu:CaptureController()
		vu:Button2Down(Vector2.new(0, 0), cf)
		task.wait(0.05)
		vu:Button2Up(Vector2.new(0, 0), cf)
	end)
end
table.insert(conns, player.Idled:Connect(nudge))
task.spawn(function()
	while running do
		task.wait(AFK_EVERY)
		nudge()
	end
end)

-- close ----------------------------------------------------------------------
local function stopAll()
	running = false
	for _, kill in ipairs(stoppers) do
		kill()
	end
	if rcOpen0 then
		RC.Open = rcOpen0 -- the game's reel panel opens for rod casts again
	end
	for _, c in ipairs(conns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	table.clear(conns)
end

Window:OnDestroy(function()
	stopAll()
	getgenv().rollFishermanStop = nil
end)
getgenv().rollFishermanStop = function()
	stopAll()
	pcall(function()
		Window:Destroy()
	end)
	getgenv().rollFishermanStop = nil
end

say("ready")
