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

--[[ Roll for Pets to Fight -- roll, buy, sell, upgrade, advance, claim, dungeon, all through the game's one Action remote (137395343406581)

     ROLL    : pulls the lever the moment the server's cooldown is up (2.0s, less with Swift Rolls). Probed: a
               second pull inside the cooldown is refused with the exact readyAt, so that is what paces it.
     BUY     : buys a revealed offer when it beats your weakest fielded pet (the game's own StatCalculator
               power), fills a free pen slot, is a species you never owned, is a ticked rarity or variant, or
               is the pet your next rebirth asks for. BuyPet took from 21 studs (probed).
     EQUIP   : the game's own Equip Best after every buy, fuse and feed (probed).
     SELL    : chest -> bag -> merchant, two calls. Selling is range-checked by the server (16 studs from the
               merchant, probed: refused at 37, paid at 11), so this walks you to the merchant once and
               back there whenever you drift. Collect and roll both work from that spot (probed).
     UPGRADE : tree nodes and pens from the server's own quotes, best payback first among what you can pay.
     ADVANCE : farms the unlocked stage that pays the most gold per second (EnemyConfig hp and gold against
               your team DPS), buys the next stage once the last one is the best place to farm, kills the
               boss when the team can, unlocks the next biome. One past the unlocked stage or biome is
               refused (probed).
     REBIRTH : when the game says canRebirth (ran live: rebirth 1). It resets cash and loot only.
     CLAIM   : daily, playtime tiers, the free wheel spin, quests, timed and season quests, collection
               milestones, offline cash. Each fires only when the state says it is due (probed: playtime 1-2,
               wheel; an early tier is refused).
     FUSE    : the game's own Fuse All when a stack of five exists. SALVAGE deletes the weakest idle pets of
               the ticked rarities when storage runs out: off unless you switch it on, never a locked pet,
               a variant, a fielded pet or one on a trip.
     TRIPS   : Send All / Claim All expeditions from the plot (probed: sent 5 idle pets on two trips).
     FEED    : every food you hold into your strongest fielded pet (probed: 9 biscuits = +16 levels).
     POTIONS : uses a potion you hold whenever its boost is not running (probed: Luck Potion I, 10 min).
     DUNGEON : the game's HUB teleport, a walk to the portal, Enter, Ready, and home again when the run ends
               (probed: 36 crystals a stage, 14 stages). CLIMB is the game's idle Auto-Climb, started and claimed.
     RAID    : joins the raid boss when it opens (5 minutes every half hour) through the client's own
               EnterWorldBoss { teleport = true }, from the plot. Ran live: 7 bosses, rank 1, +2.2K crystals.

     Probed and dead: rolling inside the cooldown, buying before the reveal, StageSelect one past the
     unlocked stage, a locked biome, an early playtime tier, a 60s bag auto-sale (it never came).
     Not wired: the Auto-Roll unlock (3.5K, 2.3s a pull: slower than this), the paid Auto-Buy / Auto-Collect
     passes (this is both), ShopPurchase, GiftPurchase, the Admin action.
     Movement: no teleport of ours. The game's own HOME / HUB buttons and a plain walk at normal WalkSpeed.

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().rollPetsStop() ]]

-- config ---------------------------------------------------------------------
local CALL_GAP = 0.12 -- least time between any two Action calls (the server allows 20/s overall, 2-6/s per action)
local ROLL_TICK = 0.15 -- beat of the roll and buy loops; the pull itself waits for the server's readyAt
local ROLL_SLACK = 0.05 -- pull this long after readyAt; raise if pulls come back "Cooldown"
local BUY_SLACK = 0.05 -- judge an offer this long after its reveal; raise if buys come back "Cooldown"
local HOLD_RARE = 120 -- keep a wanted offer you cannot pay for this long before rolling it away
local EQUIP_EVERY = 60 -- equip best this often even with nothing bought
local LOOT_EVERY = 10 -- collect + sell beat
local MERCHANT_STAND = 10 -- stand this far from the merchant (the server sells inside 16)
local SELL_REACH = 14 -- further than this from the merchant = walk back
local HOME_IF_OVER = 60 -- further than this from the merchant = the game's HOME button first, then walk
local TELEPORT_SETTLE = 1.5 -- after a HOME / HUB teleport, before the next step
local WALK_TIMEOUT = 15 -- a walk that takes longer gave up (blocked); the next pass goes HOME first
local UPGRADE_EVERY = 0.5 -- one purchase per look
local UPGRADE_BACKOFF = 10 -- a purchase the server refused is not retried for this long
local ADVANCE_EVERY = 3
local BOSS_TRY = 60 -- fight a boss only when the team kills it inside this many seconds
local RESPAWN = 1.5 -- StageConfig.RESPAWN_DELAY, the dead time after every kill
local CLAIM_EVERY = 20
local WHEEL_FREE = 86400 -- WheelConfig.FREE_INTERVAL: one free spin a day
local PETS_EVERY = 30 -- fuse and salvage beat
local SALVAGE_BATCH = 20 -- pets per salvage call (the server takes up to 100)
local TRIPS_EVERY = 60
local FEED_EVERY = 15
local DUNGEON_TICK = 5
local DUNGEON_MAX = 1800 -- a run still going after this is left
local WATCHDOG = 60 -- a loop whose step mark stops moving this long is reported

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().rollPetsStop then
	getgenv().rollPetsStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[rollpets]", ...)
end

local seen = {}
local function first(name, ...)
	if not seen[name] then
		seen[name] = true
		log("first", name, ...)
	end
end

-- The strip is drained from a Heartbeat (our own identity); a loop thread writing to the window
-- throws "lacking capability Plugin" after its first task.wait.
-- Several loops talk at once, so a line is printed again only after SAY_AGAIN seconds: comparing with
-- the last line alone let two loops alternate and print both every pass.
local SAY_AGAIN = 30
local note, saidAt, saidCount = "idle", {}, 0
local function say(msg)
	note = msg
	local t = os.clock()
	if (saidAt[msg] or -SAY_AGAIN) + SAY_AGAIN <= t then
		if not saidAt[msg] then
			saidCount += 1
			if saidCount > 200 then
				table.clear(saidAt)
				saidCount = 1
			end
		end
		saidAt[msg] = t
		log(msg)
	end
end

-- game -----------------------------------------------------------------------
local okMods, Net, SS, SC, EC, QC, PTC, PC, POC, WBR = pcall(function()
	local Ctl = player:WaitForChild("PlayerScripts"):WaitForChild("Client", 15).Controllers
	local Shared = ReplicatedStorage:WaitForChild("Shared", 15)
	return require(Ctl.Net),
		require(Ctl.StateStore),
		require(Shared.Utilities.StatCalculator),
		require(Shared.Config.EnemyConfig),
		require(Shared.Config.QuestConfig),
		require(Shared.Config.PlaytimeConfig),
		require(Shared.Config.PetConfig),
		require(Shared.Config.PotionConfig),
		require(Shared.Utilities.WorldBossRules)
end)
if not okMods then
	warn("[rollpets] the game's modules did not load:", Net)
	return
end

local function state()
	if not SS.isReady() then
		return nil
	end
	return SS.get()
end

local function now()
	return Net.serverNow()
end

local SUFFIX = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }
local function fmt(n)
	if n >= 1e36 then
		return ("%.2e"):format(n)
	end
	local i = 1
	while n >= 1000 and i < #SUFFIX do
		n /= 1000
		i += 1
	end
	return ("%.3g"):format(n) .. SUFFIX[i]
end
assert(fmt(25000) == "25K" and fmt(1500) == "1.5K" and fmt(100) == "100", "fmt")

local function ticked(values)
	local set = {}
	for k, v in pairs(values) do
		if type(v) == "string" then
			set[v] = true -- list form
		elseif v then
			set[k] = true -- map form
		end
	end
	return set
end
assert(ticked({ "a" }).a and ticked({ a = true }).a and not ticked({ a = false }).a, "ticked reads both shapes")

local stats = { rolls = 0, bought = 0, sold = 0, upgrades = 0, claims = 0, fused = 0, salvaged = 0, runs = 0 }

-- breadcrumbs: every loop marks its step, a watchdog names the one that stopped moving
local marks = {}
local function step(loop, what)
	marks[loop] = { what, os.clock() }
end

-- One Action remote, rate-limited per player: the gate is around the call, with a real busy flag
-- (nothing yields between the check and the set), so three loops cannot fire in the same idle window.
-- Net.request gives up by itself after 15s, so a call cannot park a loop.
local busy, lastCall, seq = false, 0, 0
local function call(action, payload)
	while busy do
		task.wait()
	end
	busy = true
	local gap = CALL_GAP - (os.clock() - lastCall)
	if gap > 0 then
		task.wait(gap)
	end
	seq += 1
	local ok, r = pcall(Net.request, action, payload, { key = "zegion" .. seq, silent = true })
	lastCall = os.clock()
	busy = false
	if not ok or type(r) ~= "table" then
		return { ok = false, code = "Threw", message = tostring(r) }
	end
	return r
end

local function refused(action, r)
	first(action .. " refused " .. tostring(r.code), r.message)
end

-- loops ----------------------------------------------------------------------
-- One generation counter per toggle: off-then-on inside one interval must not leave the old thread alive.
local loops = {}
local function makeLoop(name, every, pass)
	local L = { on = false, gen = 0 }
	function L.set(on)
		L.on = on
		L.gen += 1
		if not on then
			marks[name] = nil
			return
		end
		local mine = L.gen
		task.spawn(function()
			while L.on and L.gen == mine do
				step(name, "pass")
				local okPass, err = pcall(pass, function()
					return L.on and L.gen == mine
				end)
				if not okPass then
					warn("[rollpets]", name, "pass threw:", err)
				end
				task.wait(every)
			end
		end)
	end
	loops[name] = L
	return L
end

-- world ----------------------------------------------------------------------
local function root()
	local ch = player.Character
	return ch and ch:FindFirstChild("HumanoidRootPart")
end

local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end

local function promptPos(prompt)
	local p = prompt.Parent
	if p:IsA("Attachment") then
		return p.WorldPosition
	elseif p:IsA("BasePart") then
		return p.Position
	end
	return nil
end

-- Both spots are world-fixed for the session and stream out when you are in the dungeon arena,
-- so the position is cached the first time the prompt is seen.
local merchantAt, portalAt
local function merchant()
	if merchantAt then
		return merchantAt
	end
	local plots = workspace:FindFirstChild("PlayerPlots")
	local plot = plots and plots:FindFirstChild("Plot_" .. tostring(SS.myPlotId()))
	if plot then
		for _, d in ipairs(plot:GetDescendants()) do
			if d:IsA("ProximityPrompt") and d.ActionText == "Sell" then
				merchantAt = promptPos(d)
				break
			end
		end
	end
	return merchantAt
end

local function portal()
	if portalAt then
		return portalAt
	end
	local map = workspace:FindFirstChild("Map")
	local prompt = map and map:FindFirstChild("DungeonEnterPrompt", true)
	if prompt then
		portalAt = promptPos(prompt)
	end
	return portalAt
end

-- Two loops drive the character (the merchant walk and the dungeon trip): one claim, refused rather
-- than queued, released on every path.
local moving = false
local function claim(fn)
	if moving then
		return false
	end
	moving = true
	local ok, err = pcall(fn)
	moving = false
	if not ok then
		warn("[rollpets] a trip threw:", err)
	end
	return true
end

local function walkTo(goal, within, timeout, alive)
	local t0, issued = os.clock(), 0
	while os.clock() - t0 < timeout and alive() do
		local r = root()
		local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if not r or not hum then
			return false
		end
		if flat(r.Position - goal).Magnitude <= within then
			return true
		end
		if os.clock() - issued > 1 then -- MoveTo only steers and gives up by itself
			issued = os.clock()
			hum:MoveTo(goal)
		end
		task.wait(0.15)
	end
	return false
end

local function inRun(s)
	local d, w = s.derived.dungeon, s.derived.worldBoss
	return (d and d.run ~= nil) or (w and w.inFight == true) or false
end

local function nearMerchant()
	local r, m = root(), merchant()
	if not r or not m then
		return false
	end
	return flat(r.Position - m).Magnitude <= SELL_REACH
end

local walkFails = 0
local function goMerchant(loop, alive)
	if nearMerchant() then
		return true
	end
	local ran = claim(function()
		local r, m = root(), merchant()
		if not r then
			return
		end
		if not m or walkFails >= 2 or (r.Position - m).Magnitude > HOME_IF_OVER then
			step(loop, "the game's HOME teleport")
			call("Teleport", { to = "Plot" })
			task.wait(TELEPORT_SETTLE)
			r, m = root(), merchant()
			if not r or not m then
				return
			end
		end
		step(loop, "walk to the merchant")
		local away = flat(r.Position - m)
		local dir = away.Magnitude > 1 and away.Unit or Vector3.new(1, 0, 0)
		local goal = m + dir * MERCHANT_STAND
		if walkTo(Vector3.new(goal.X, r.Position.Y, goal.Z), 2.5, WALK_TIMEOUT, alive) then
			walkFails = 0
		else
			walkFails += 1
			first("walk to the merchant gave up", "the next try goes HOME first")
		end
	end)
	return ran and nearMerchant()
end

-- pets -----------------------------------------------------------------------
local RARITIES = table.clone(PC.RARITY_ORDER)
local VARIANTS = {}
for _, v in ipairs(PC.VARIANT_ORDER) do
	if v ~= "Normal" then
		VARIANTS[#VARIANTS + 1] = v
	end
end

local function rarityOf(species)
	local okGet, def = pcall(PC.get, species)
	return okGet and type(def) == "table" and def.rarity or "?"
end

local function power(pet)
	local okPower, p = pcall(SC.instancePower, pet)
	return okPower and tonumber(p) or 0
end

local function idle(pet)
	return not SC.isPlaced(pet) and not SC.isAway(pet)
end

-- instancePower leaves the level out and the server's dps has it in, so an offer is put on the dps
-- scale through the lowest dps-per-power among the pets you own (a level 1 pet's).
local function fielded(s)
	local weakest, perPower
	for id, pet in pairs(s.pets) do
		local st = s.derived.petStats[id]
		local p = power(pet)
		if st and p > 0 then
			local k = st.dps / p
			if not perPower or k < perPower then
				perPower = k
			end
			if SC.isPlaced(pet) and (not weakest or st.dps < weakest) then
				weakest = st.dps
			end
		end
	end
	return weakest, perPower
end

local buyOn = { stronger = true, new = true }
local rarityOn, variantOn = {}, {}
local reserve = 0

local function want(o, s)
	if o.species == s.rebirth.nextRequiredPet and not s.rebirth.requiredPetUnlocked then
		return "rebirth"
	end
	if rarityOn[o.rarity] then
		return "rarity"
	end
	if o.variant ~= "Normal" and variantOn[o.variant] then
		return "variant"
	end
	if buyOn.new then
		local d = s.collection.discovered[o.species]
		if not d or not d[o.variant] then
			return "new"
		end
	end
	if buyOn.stronger then
		if s.derived.deployedCount < s.derived.deployLimit then
			return "stronger"
		end
		local weakest, perPower = fielded(s)
		local p = power({ species = o.species, variant = o.variant, level = 1, stars = 0 })
		if weakest and perPower and p * perPower > weakest then
			return "stronger"
		end
	end
	return nil
end

local judged = {} -- pedestal -> the offer id the buy pass has dealt with
local held = {} -- offer id -> when we started saving for it
local saving, savingUntil = 0, 0 -- cash the upgrade and advance loops leave alone while an offer is held
local needEquip = false
local rollReadyAt, confirmRoll = 0, false

makeLoop("buy", ROLL_TICK, function()
	local s = state()
	if not s then
		return
	end
	local t = now()
	for pid, o in pairs(s.offers) do
		if judged[pid] ~= o.id and t >= (o.revealAt or 0) + BUY_SLACK then
			step("buy", "judge " .. pid)
			local why = want(o, s)
			local gold = s.currencies.Gold - reserve
			if not why then
				judged[pid] = o.id
			elseif o.price <= gold then
				local r = call("BuyPet", { pedestalId = pid, offerId = o.id })
				judged[pid] = o.id
				held[o.id] = nil
				if r.ok then
					stats.bought += 1
					needEquip = true
					local name = (o.variant ~= "Normal" and o.variant .. " " or "") .. o.species
					say(("bought %s %s (%s) for %s"):format(o.rarity, name, why, fmt(o.price)))
				elseif r.code == "Cooldown" then
					judged[pid] = nil -- still rolling: look again
				else
					refused("BuyPet", r)
				end
			elseif why == "stronger" or why == "new" then
				judged[pid] = o.id
			else
				held[o.id] = held[o.id] or os.clock()
				if os.clock() - held[o.id] > HOLD_RARE then
					judged[pid] = o.id
					held[o.id] = nil
				else
					saving, savingUntil = o.price, os.clock() + 2 -- renewed every pass while the hold lasts
					say(("saving %s for %s %s"):format(fmt(o.price), o.rarity, o.species))
				end
			end
		end
	end
end)

makeLoop("roll", ROLL_TICK, function()
	local s = state()
	if not s or now() < rollReadyAt then
		return
	end
	if loops.buy.on then
		for pid, o in pairs(s.offers) do
			if judged[pid] ~= o.id then
				return -- the buy pass has not dealt with this roll yet
			end
		end
	end
	step("roll", "RollPets")
	local r = call("RollPets", confirmRoll and { confirm = true } or {})
	confirmRoll = false
	if r.ok then
		stats.rolls += 1
		rollReadyAt = now() + (r.data and tonumber(r.data.duration) or 2) + ROLL_SLACK
	elseif r.code == "Cooldown" and r.data and r.data.readyAt then
		rollReadyAt = r.data.readyAt + ROLL_SLACK
	elseif r.code == "ConfirmRequired" then
		if loops.buy.on then
			confirmRoll = true -- the buy pass passed on it, or gave up saving for it
			first("roll confirm", "rolling a kept offer away after the buy pass passed on it")
		else
			say("a rare offer is on a pedestal: buy it, or pull once by hand")
			rollReadyAt = now() + 5
		end
	else
		refused("RollPets", r)
		rollReadyAt = now() + 1
	end
end)

-- what the spending loops may use: cash minus the reserve, minus what a held offer is waiting for
local function spendable(s)
	return s.currencies.Gold - reserve - (os.clock() < savingUntil and saving or 0)
end

local lastEquip = 0
makeLoop("equip", 1, function()
	if not needEquip and os.clock() - lastEquip < EQUIP_EVERY then
		return
	end
	local s = state()
	if not s or inRun(s) then
		return
	end
	step("equip", "EquipBest")
	needEquip = false
	lastEquip = os.clock()
	local r = call("EquipBest", nil)
	if not r.ok and r.code ~= "NothingToDo" then
		refused("EquipBest", r)
	end
end)

-- loot -----------------------------------------------------------------------
makeLoop("loot", LOOT_EVERY, function(alive)
	local s = state()
	if not s or inRun(s) then
		return
	end
	local chest, bag = s.loot.chest, s.loot.bag
	if (chest.count or 0) <= 0 and (bag.count or 0) <= 0 then
		return
	end
	if not goMerchant("loot", alive) then
		return
	end
	if (chest.count or 0) > 0 then
		step("loot", "CollectChest")
		local r = call("CollectChest", {})
		if not r.ok and r.code ~= "NothingToDo" then
			refused("CollectChest", r)
		end
	end
	step("loot", "SellAllLoot")
	local r = call("SellAllLoot", {})
	if r.ok then
		local gold = r.data and tonumber(r.data.Gold) or 0
		stats.sold += gold
		say("sold loot for " .. fmt(gold))
	elseif r.code == "TooFar" then
		walkFails += 1 -- the spot we walked to is not in reach: HOME first next time
		refused("SellAllLoot", r)
	elseif r.code ~= "NothingToDo" then
		refused("SellAllLoot", r)
	end
end)

-- upgrades -------------------------------------------------------------------
-- The payback numerator: roughly what one more level adds to gold per second, as a share.
-- ponytail: damage, cash and attack speed are the game's own additive steps; the rest are judgement
-- (luck and pedestals pay through future pets). Read the price formulas if the order looks wrong late.
local GAIN = {
	Damage = function(l)
		return 0.1 / (1 + 0.1 * l)
	end,
	GoldGain = function(l)
		return 0.1 / (1 + 0.1 * l)
	end,
	AttackSpeed = function(l)
		return 0.03 / (1 + 0.03 * l)
	end,
	Luck = function(l)
		return l < 35 and 0.2 or l < 60 and 0.05 or 0.015
	end,
	Pedestal = function()
		return 0.08
	end,
	SwiftRolls = function()
		return 0.04
	end,
	BargainHunter = function()
		return 0.02
	end,
	BossBounty = function()
		return 0.02
	end,
}
assert(GAIN.Damage(0) > GAIN.Damage(10) and GAIN.Luck(0) > GAIN.Luck(70), "gains shrink with level")

local parked = {} -- purchase key -> os.clock() until which it is left alone

makeLoop("upgrade", UPGRADE_EVERY, function()
	local s = state()
	if not s then
		return
	end
	local gold = spendable(s)
	local best, bestScore
	local function offer(key, cost, gain, buy, label)
		if cost and cost > 0 and cost <= gold and (parked[key] or 0) < os.clock() then
			local score = gain / cost
			if not bestScore or score > bestScore then
				best, bestScore = { key = key, buy = buy, label = label, cost = cost }, score
			end
		end
	end
	for id, q in pairs(s.derived.treeQuotes) do
		-- a part-levelled node reads "InProgress", not "Available": the first filter here skipped every one
		if q.state ~= "Locked" and q.state ~= "Maxed" and not q.rebirthLocked and q.currency == "Gold" and id ~= "AutoRoll" then
			local gain
			if q.track == "PetStorage" then
				gain = (s.derived.freePetSlots or 99) < 15 and 1 or 0.001
			else
				local f = GAIN[q.track]
				gain = f and f(q.trackLevel or 0) or 0.01
			end
			offer("node:" .. id, q.nextCost, gain, function()
				return call("BuyUpgradeNode", { nodeId = id, mode = "One" })
			end, id)
		end
	end
	for id, q in pairs(s.derived.penQuotes) do
		if not q.atMax and q.currency == "Gold" then
			offer("pen:" .. id, q.cost, 1 / math.max(1, s.derived.deployLimit), function()
				return call("BuyPen", { penId = id, action = q.action })
			end, id .. " pen " .. tostring(q.action))
		end
	end
	if not best then
		return
	end
	step("upgrade", best.label)
	local r = best.buy()
	if r.ok then
		stats.upgrades += 1
		needEquip = true -- a new pen slot wants a pet
		say(("upgrade %s for %s"):format(best.label, fmt(best.cost)))
	else
		parked[best.key] = os.clock() + UPGRADE_BACKOFF
		refused("upgrade " .. best.label, r)
	end
end)

-- advance --------------------------------------------------------------------
local STAGES = 5 -- StageConfig.STAGE_COUNT

local function enemy(biome, stage)
	local okE, e = pcall(EC.forStage, biome, stage)
	if okE and type(e) == "table" and tonumber(e.hp) and tonumber(e.gold) then
		return e
	end
	return nil
end

-- gold per second of a stage: its gold over the kill time plus the respawn gap
local function rate(e, dps)
	return e.gold / (e.hp / math.max(dps, 1) + RESPAWN)
end
assert(rate({ gold = 2212, hp = 1000 }, 399) > rate({ gold = 4305, hp = 3500 }, 399), "stage 4 beat the boss at 399 dps")

local function bestStage(s)
	local dps = s.derived.teamDps or 0
	local biome, stage, top
	for _, gate in ipairs(s.derived.stage.biomeGates) do
		if gate.unlocked then
			for i = 1, math.min(STAGES, s.biomes.stageUnlocked[gate.id] or 1) do
				local e = enemy(gate.id, i)
				local v = e and rate(e, dps)
				if v and (not top or v > top) then
					biome, stage, top = gate.id, i, v
				end
			end
		end
	end
	return biome, stage
end

local function frontier(s)
	local biome
	for _, gate in ipairs(s.derived.stage.biomeGates) do
		if gate.unlocked then
			biome = gate.id
		end
	end
	return biome, biome and math.min(STAGES, s.biomes.stageUnlocked[biome] or 1) or nil
end

-- The next stage is bought only once the last unlocked one is the best place to farm: a stage the team
-- cannot farm is cash thrown away (the first live run spent 313K on Cavern 2 and 3 at 875 dps). A biome
-- is bought as soon as its boss is dead and the cash is there. Only the last stage quotes the next one.
makeLoop("advance", ADVANCE_EVERY, function()
	local s = state()
	if not s then
		return
	end
	local st = s.derived.stage
	local fBiome, fStage = frontier(s)
	if not fBiome then
		return
	end
	local gold = spendable(s)
	local at = st.biome == fBiome and st.stage == fStage
	local toBiome, toStage = bestStage(s)
	local buy = toBiome == fBiome and toStage == fStage and fStage < STAGES
	if fStage == STAGES then
		if not s.biomes.bossDefeated[fBiome] then
			local e = enemy(fBiome, fStage)
			if e and e.hp / math.max(s.derived.teamDps or 0, 1) <= BOSS_TRY then
				toBiome, toStage = fBiome, fStage -- the next biome wants this boss dead
				if at then
					step("advance", "boss of " .. fBiome)
					say("fighting the boss of " .. fBiome)
				end
			end
		else
			for _, gate in ipairs(s.derived.stage.biomeGates) do
				if gate.requiresBossOf == fBiome and not gate.unlocked and (gate.goldCost or 0) <= gold then
					toBiome, toStage, buy = fBiome, fStage, true
				end
			end
		end
	end
	local nxt = st.next
	if buy and at and nxt and not nxt.locked and (nxt.cost or 0) <= gold then
		step("advance", "StageNext")
		local r = call("StageNext", nil)
		if r.ok then
			say(("unlocked %s %s for %s"):format(tostring(nxt.biome), tostring(nxt.stage), fmt(nxt.cost or 0)))
		else
			refused("StageNext", r)
		end
		return
	end
	if toBiome and (toBiome ~= st.biome or toStage ~= st.stage) then
		step("advance", "StageSelect " .. toBiome .. " " .. toStage)
		local r = call("StageSelect", { biomeId = toBiome, stage = toStage })
		if not r.ok then
			refused("StageSelect", r)
		end
	end
end)

makeLoop("rebirth", ADVANCE_EVERY, function()
	local s = state()
	if not s or not s.rebirth.canRebirth then
		return
	end
	step("rebirth", "Rebirth")
	local r = call("Rebirth", { expectedCount = s.rebirth.count })
	if r.ok then
		say("rebirth " .. tostring((s.rebirth.count or 0) + 1))
		first("rebirth took", tostring(r.message))
	else
		refused("Rebirth", r)
	end
end)

-- claims ---------------------------------------------------------------------
local function claimed(action, payload, what)
	step("claim", what)
	local r = call(action, payload)
	if r.ok then
		stats.claims += 1
		say("claimed " .. what)
	else
		refused(action, r)
	end
	return r.ok
end

makeLoop("claim", CLAIM_EVERY, function()
	local s = state()
	if not s then
		return
	end
	local t = now()
	if s.daily.canClaim then
		claimed("ClaimDaily", {}, "daily")
	end
	for _, tier in ipairs(PTC.TIERS) do
		if s.playtime.claimed[tier.tier] == false and t >= s.playtime.sessionStart + tier.minutes * 60 then
			claimed("ClaimPlaytime", { tier = tier.tier }, "playtime " .. tier.minutes .. "m")
		end
	end
	-- wheel.freeAt is when the last free spin was TAKEN (0 = never); the next one is a day later
	local spun = s.wheel.freeAt or 0
	if spun == 0 or spun + WHEEL_FREE <= t then
		claimed("SpinWheel", {}, "free wheel spin")
	end
	local quest = s.derived.activeQuest
	if quest and s.quests.completed[quest] and not s.quests.claimed[quest] then
		claimed("ClaimQuest", { questId = quest }, "quest " .. quest)
	end
	for _, kind in ipairs({ "daily", "weekly" }) do
		local timed = s.timedQuests[kind]
		for slot, q in ipairs(timed and timed.quests or {}) do
			if q.done and not q.claimed then
				claimed("ClaimTimedQuest", { kind = kind, slot = slot }, kind .. " quest " .. tostring(q.id))
			end
		end
		local season = s.season.quests and s.season.quests[kind]
		for slot, q in ipairs(season and season.quests or {}) do
			if q.done and not q.claimed then
				if claimed("ClaimSeasonQuest", { kind = kind, slot = slot }, "season " .. kind .. " quest " .. tostring(q.id)) then
					call("ClaimAllSeason", {}) -- the xp may have opened a reward; "nothing to claim" is fine
				end
			end
		end
	end
	for _, m in ipairs(QC.COLLECTION_MILESTONES) do
		if not m.auto and (s.derived.collectionCount or 0) >= m.count and not s.collection.milestonesClaimed[m.key] then
			claimed("ClaimCollectionMilestone", { milestone = m.count }, "collection " .. m.count)
		end
	end
	if (s.offline.gold or 0) > 0 then
		claimed("ClaimOffline", {}, "offline cash")
	end
end)

-- fuse and salvage -----------------------------------------------------------
local salvageOn = { on = false }
local salvageRarity = {}
local keepFree = 5

local function salvageList(s)
	local list = {}
	for id, pet in pairs(s.pets) do
		if idle(pet)
			and not pet.locked
			and pet.variant == "Normal"
			and (pet.stars or 0) == 0
			and salvageRarity[rarityOf(pet.species)]
			and pet.species ~= s.rebirth.nextRequiredPet
		then
			local st = s.derived.petStats[id]
			list[#list + 1] = { id = id, dps = st and st.dps or 0 }
		end
	end
	table.sort(list, function(a, b)
		return a.dps < b.dps
	end)
	local ids = {}
	for i = 1, math.min(#list, SALVAGE_BATCH) do
		ids[i] = list[i].id
	end
	return ids
end

makeLoop("pets", PETS_EVERY, function()
	local s = state()
	if not s or inRun(s) then
		return
	end
	local stacks, stack = {}, nil
	for _, pet in pairs(s.pets) do
		if not SC.isAway(pet) and not pet.locked then
			local key = pet.species .. "|" .. pet.variant .. "|" .. tostring(pet.stars or 0)
			stacks[key] = (stacks[key] or 0) + 1
			if stacks[key] == 5 then
				stack = pet.species
			end
		end
	end
	if stack then
		step("pets", "FuseAllPets")
		local r = call("FuseAllPets", {})
		if r.ok then
			stats.fused += 1
			needEquip = true
			say("fused a stack of " .. stack)
			return -- the state moved: salvage looks again next pass
		elseif r.code ~= "NothingToDo" then
			refused("FuseAllPets", r)
		end
		-- "nothing to do" = a five the server will not fuse (fielded pets): fall through, or a stack
		-- like that starves the salvage below for good (it did, in the first state-table run)
	end
	if salvageOn.on and (s.derived.freePetSlots or 99) <= keepFree then
		local ids = salvageList(s)
		if #ids > 0 then
			step("pets", "SalvagePets " .. #ids)
			local r = call("SalvagePets", { petIds = ids })
			if r.ok then
				stats.salvaged += #ids
				say(("salvaged %d idle pets"):format(#ids))
			else
				refused("SalvagePets", r)
			end
		else
			first("storage full, nothing to salvage", "tick more rarities, or fuse / lock by hand")
		end
	end
end)

-- trips, food ----------------------------------------------------------------
makeLoop("trips", TRIPS_EVERY, function()
	local s = state()
	if not s or needEquip then
		return
	end
	local t, out, back = now(), 0, false
	for _, trip in pairs(s.expeditions.trips) do
		out += 1
		if (trip.endsAt or math.huge) <= t then
			back = true
		end
	end
	if back then
		step("trips", "ClaimAllExpeditions")
		local r = call("ClaimAllExpeditions", {})
		if r.ok then
			stats.claims += 1
			say("claimed the expeditions that came back")
			out = 0 -- send again below
		else
			refused("ClaimAllExpeditions", r)
		end
	end
	if out < 3 then -- ExpeditionConfig.SLOTS
		for _, pet in pairs(s.pets) do
			if idle(pet) then
				step("trips", "SendAllExpeditions")
				local r = call("SendAllExpeditions", {})
				if r.ok then
					say("sent idle pets on expeditions")
				elseif r.code ~= "NothingToDo" and r.code ~= "NotFound" then
					refused("SendAllExpeditions", r)
				end
				break
			end
		end
	end
end)

makeLoop("feed", FEED_EVERY, function()
	local s = state()
	if not s then
		return
	end
	local bestId, bestDps
	for id, pet in pairs(s.pets) do
		local st = s.derived.petStats[id]
		if SC.isPlaced(pet) and st and (not bestDps or st.dps > bestDps) then
			bestId, bestDps = id, st.dps
		end
	end
	if not bestId then
		return
	end
	for foodId, count in pairs(s.inventory.foods) do
		if count > 0 then
			step("feed", foodId)
			local r = call("FeedPet", { petId = bestId, foodId = foodId, all = true })
			if r.ok then
				local d = r.data or {}
				say(("fed %s x%s: level %s"):format(foodId, tostring(d.used), tostring(d.toLevel)))
			else
				refused("FeedPet", r)
			end
		end
	end
end)

-- One potion at a time per boost: a second one only queues behind the first.
makeLoop("potion", FEED_EVERY, function()
	local s = state()
	if not s then
		return
	end
	local t = now()
	for potionId, count in pairs(s.inventory.potions) do
		local item = POC.ITEMS[potionId]
		local boost = item and s.boosts[item.boostId]
		if count > 0 and item and not (boost and (boost.endsAt or 0) > t) then
			step("potion", potionId)
			local r = call("UsePotion", { potionId = potionId, count = 1 })
			if r.ok then
				say("used " .. potionId)
			else
				refused("UsePotion", r)
			end
		end
	end
end)

-- dungeon --------------------------------------------------------------------
local dungeonGap = 15 -- minutes between runs
local nextRun = 0

local function goHome(loop, alive)
	step(loop, "the game's HOME teleport")
	call("Teleport", { to = "Plot" })
	task.wait(TELEPORT_SETTLE)
	local r, m = root(), merchant()
	if r and m then
		step(loop, "walk to the merchant")
		local away = flat(r.Position - m)
		local goal = m + (away.Magnitude > 1 and away.Unit or Vector3.new(1, 0, 0)) * MERCHANT_STAND
		walkTo(Vector3.new(goal.X, r.Position.Y, goal.Z), 2.5, WALK_TIMEOUT, alive)
	end
end

makeLoop("dungeon", DUNGEON_TICK, function(alive)
	local s = state()
	if not s or os.clock() < nextRun or inRun(s) then
		return
	end
	local ran = claim(function()
		step("dungeon", "the game's HUB teleport")
		call("Teleport", { to = "Hub" })
		task.wait(TELEPORT_SETTLE)
		local at = portal()
		if not at then
			first("dungeon portal not found", "no DungeonEnterPrompt under workspace.Map")
			goHome("dungeon", alive)
			return
		end
		step("dungeon", "walk to the portal")
		walkTo(at, 9, 30, alive)
		step("dungeon", "EnterDungeon")
		local r = call("EnterDungeon", {})
		if not r.ok then
			refused("EnterDungeon", r)
			goHome("dungeon", alive)
			return
		end
		call("DungeonReady", { ready = true }) -- skips the 20s team pick
		stats.runs += 1
		local t0 = os.clock()
		task.wait(2)
		while alive() and os.clock() - t0 < DUNGEON_MAX do
			local now2 = state()
			local run = now2 and now2.derived.dungeon.run
			if not run then
				break
			end
			step("dungeon", "run, stage " .. tostring(run.stage))
			say("dungeon stage " .. tostring(run.stage))
			task.wait(2)
		end
		local after = state()
		if after and after.derived.dungeon.run then
			step("dungeon", "LeaveDungeon")
			call("LeaveDungeon", {})
			task.wait(TELEPORT_SETTLE)
		end
		say("dungeon run over, best stage " .. tostring(after and after.derived.dungeon.bestStage))
		goHome("dungeon", alive)
	end)
	if ran then
		nextRun = os.clock() + dungeonGap * 60
	end
end)

makeLoop("climb", 30, function()
	local s = state()
	local ac = s and s.derived.autoClimb
	if not ac or inRun(s) then
		return
	end
	if ac.done then
		step("climb", "ClaimAutoClimb")
		local r = call("ClaimAutoClimb", {})
		if r.ok then
			stats.claims += 1
			say("claimed the auto-climb")
		else
			refused("ClaimAutoClimb", r)
		end
	elseif not ac.active and not ac.blocked then
		step("climb", "StartAutoClimb")
		local r = call("StartAutoClimb", {})
		if r.ok then
			say("auto-climb started")
		else
			refused("StartAutoClimb", r)
		end
	end
end)

-- The raid boss opens for 5 minutes every 30 (WorldBossRules.phaseAt). The client's own "Teleport"
-- button sends EnterWorldBoss { teleport = true }, so no walk to the portal is needed.
local bossSlot -- the slot we already entered, or gave up on
makeLoop("boss", DUNGEON_TICK, function(alive)
	local s = state()
	if not s or inRun(s) then
		return
	end
	local t = now()
	local phase, _, win = WBR.phaseAt(t)
	if phase ~= "Open" or win.slot == bossSlot or t >= win.cutoffAt then
		return
	end
	claim(function()
		step("boss", "EnterWorldBoss")
		local r = call("EnterWorldBoss", { teleport = true })
		bossSlot = win.slot
		if not r.ok then
			refused("EnterWorldBoss", r)
			return
		end
		first("EnterWorldBoss took", tostring(win.bossId))
		call("WorldBossReady", { ready = true }) -- skips the 12s team pick
		stats.runs += 1
		task.wait(3)
		while alive() and now() < win.closesAt + 120 do
			local cur = state()
			if not cur or not cur.derived.worldBoss.inFight then
				break
			end
			step("boss", "raid boss fight")
			say("raid boss fight")
			task.wait(2)
		end
		say("raid boss over")
		goHome("boss", alive)
	end)
end)

-- watchdog -------------------------------------------------------------------
local watching = true
task.spawn(function()
	while watching do
		task.wait(5)
		for name, m in pairs(marks) do
			if loops[name] and loops[name].on and os.clock() - m[2] > WATCHDOG and m[1] ~= "pass" then
				warn(("[rollpets] %s stuck %ds at: %s"):format(name, os.clock() - m[2], m[1]))
				m[2] = os.clock()
			end
		end
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Roll for Pets to Fight", statusBar = true })
if not Window then
	watching = false
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "dices")
local Farm = Tab:AddLeftGroupbox("Roll and Buy", "dices")
local Cash = Tab:AddLeftGroupbox("Loot", "coins")
local Up = Tab:AddRightGroupbox("Progress", "trending-up")
local More = Window:AddTab("Extras", "gift")
local Rewards = More:AddLeftGroupbox("Rewards", "gift")
local Pets = More:AddLeftGroupbox("Pets", "paw-print")
local Dungeon = More:AddRightGroupbox("Dungeon", "swords")

local function toggle(box, idx, text, tip, loopName)
	return box:AddToggle(idx, {
		Text = text,
		Tooltip = tip,
		Default = false,
		Callback = function(on)
			loops[loopName].set(on)
		end,
	})
end

local function setFrom(set)
	return function(picked)
		table.clear(set)
		for k in pairs(ticked(picked)) do
			set[k] = true
		end
		table.clear(judged) -- re-judge the offers on the pedestals against the new filter
	end
end

toggle(Farm, "Roll", "Auto Roll", "Pulls the lever the moment the server's cooldown is up", "roll")
toggle(Farm, "Buy", "Auto Buy", "Buys a revealed offer that passes any filter below, when you can pay. The pet your next rebirth asks for is always bought", "buy")
toggle(Farm, "Equip", "Auto Equip Best", "The game's own Equip Best after every buy, fuse and new pen slot", "equip")
Farm:AddToggle("BuyStronger", {
	Text = "购买：强于我最弱的",
	Tooltip = "伤害高于你最弱出战宠物的报价，或者有空围栏槽位时的任何报价",
	Default = true,
	Callback = function(on)
		buyOn.stronger = on
		table.clear(judged)
	end,
})
Farm:AddToggle("BuyNew", {
	Text = "购买：我从未拥有的种类",
	Tooltip = "填满收集（里程碑奖励和发现幸运）",
	Default = true,
	Callback = function(on)
		buyOn.new = on
		table.clear(judged)
	end,
})
Farm:AddDropdown("BuyRarity", {
	Text = "购买：总是这些稀有度",
	Values = RARITIES,
	Default = {},
	Multi = true,
	Callback = setFrom(rarityOn),
})
Farm:AddDropdown("BuyVariant", {
	Text = "购买：总是这些变体",
	Values = VARIANTS,
	Default = {},
	Multi = true,
	Callback = setFrom(variantOn),
})

toggle(Cash, "Loot", "Auto Collect + Sell", "Chest to bag to merchant every 10s. Walks you to the merchant (the server sells only inside 16 studs) and back whenever you drift", "loot")
Cash:AddInput("Reserve", {
	Text = "保留这么多现金",
	Default = "0",
	Numeric = true,
	Finished = true,
	Callback = function(text)
		reserve = math.max(0, tonumber(text) or 0)
	end,
})

toggle(Up, "Upgrade", "Auto Upgrade", "Tree nodes and pens from the game's own quotes, best payback first among what you can pay", "upgrade")
toggle(Up, "Advance", "Auto Advance", "Farms the unlocked stage that pays most, buys the next stage, kills the boss when the team can, unlocks the next biome", "advance")
toggle(Up, "Rebirth", "Auto Rebirth", "Rebirths when the game says you can. Resets cash and loot, keeps everything else", "rebirth")

toggle(Rewards, "Claim", "Auto Claim", "Daily, playtime, free wheel spin, quests, timed and season quests, collection milestones, offline cash", "claim")
toggle(Rewards, "Trips", "Auto Expeditions", "Sends idle pets on expeditions and claims the ones that are back", "trips")
toggle(Rewards, "Feed", "Auto Feed", "Every food you hold goes into your strongest fielded pet", "feed")
toggle(Rewards, "Potion", "Auto Potions", "Uses a potion you hold whenever its boost is not running", "potion")

toggle(Pets, "Fuse", "Auto Fuse", "The game's own Fuse All when a stack of five exists. Also runs Salvage below when that is on", "pets")
Pets:AddToggle("Salvage", {
	Text = "存储满时回收",
	Tooltip = "删除下方稀有度中最弱的闲置宠物换取水晶。绝不删除锁定宠物、变体、星标宠物、出战宠物或正在行程的宠物。需要开启自动融合",
	Default = false,
	Risky = true,
	Callback = function(on)
		salvageOn.on = on
	end,
})
Pets:AddDropdown("SalvageRarity", {
	Text = "要回收的稀有度",
	Values = RARITIES,
	Default = { "Common", "Uncommon" },
	Multi = true,
	Callback = function(picked)
		table.clear(salvageRarity)
		for k in pairs(ticked(picked)) do
			salvageRarity[k] = true
		end
	end,
})
salvageRarity.Common, salvageRarity.Uncommon = true, true -- Default does not fire the callback
Pets:AddInput("KeepFree", {
	Text = "空槽位达到此数量时回收",
	Default = "5",
	Numeric = true,
	Finished = true,
	Callback = function(text)
		keepFree = math.max(0, tonumber(text) or 5)
	end,
})

toggle(Dungeon, "Dungeon", "Auto Dungeon", "HUB teleport, walk to the portal, run until the team falls, then home to the merchant. Selling pauses while you are inside", "dungeon")
Dungeon:AddInput("DungeonGap", {
	Text = "两次运行间分钟数",
	Default = "15",
	Numeric = true,
	Finished = true,
	Callback = function(text)
		dungeonGap = math.max(0, tonumber(text) or 15)
		nextRun = 0
	end,
})
toggle(Dungeon, "Climb", "Auto-Climb (idle)", "Starts the game's idle Auto-Climb and claims it when it is done", "climb")
toggle(Dungeon, "Boss", "Auto Raid Boss", "Joins the raid boss when it opens (5 minutes every half hour), then home to the merchant. Skipped while a dungeon run is on", "boss")

local conns = {}
local VirtualUser = game:GetService("VirtualUser")
table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

local nextStrip = 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	local t = os.clock()
	if t < nextStrip then
		return
	end
	nextStrip = t + 0.5
	local s = state()
	if not s then
		return
	end
	pcall(Window.SetStatus, Window, {
		{ "Cash", fmt(s.currencies.Gold or 0) },
		{ "Crystals", fmt(s.currencies.Crystals or 0) },
		{ "Stage", tostring(s.derived.stage.biome) .. " " .. tostring(s.derived.stage.stage) },
		{ "Rolls", stats.rolls },
		{ "Bought", stats.bought },
		{ "Sold", fmt(stats.sold) },
		{ "Upg", stats.upgrades },
		{ "Now", note },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("RollForPetsToFight", {})

-- close ----------------------------------------------------------------------
local function stopAll()
	for _, L in pairs(loops) do
		L.set(false)
	end
	watching = false
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().rollPetsStop = nil
end)

getgenv().rollPetsStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().rollPetsStop = nil
end
