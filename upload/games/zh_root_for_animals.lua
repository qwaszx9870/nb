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

--[[ Root for Animals -- pull roots at perfect grip, plant, sell, train, buy, replant, claim (108126178486037)

     PULL    : the whole pull without the minigames. Hops beside the nearest free root (the game's own
               Teleport("field") first when the field is far), then Grab -> Grip(1) -> PullDone. The server
               reads the client's grip: 1 is the deepest roll (0.6 gave 54 m where 1 gave 90 m; above 1 it
               clamps). It paces the pulls itself, holding the next Grab until the last find's floor (2.7s
               Common .. 5.5s Epic), so the loop just retries on its TooFast wait. Every pull also pays Pull
               XP (about +100 Power a pull early on). A ring course in the reply is answered with a perfect
               RingsDone 7s later (the server refuses it sooner): first one paid $236M and a +5% Power tier.
     LUCKY   : UseSuperLucky (x25 luck on the next pull) while you have Super Lucky pulls and the server
               shows SuperLuckyReady. It answered Busy every time on the probe day, so it waits for that flag.
     TRAIN   : stands on your plot's TrainerPad, TrainSet(true) (retried while the server still says NotOnPad),
               pops the x2 bubble (TrainBoost) when it shows. With Pull on too they take turns. Early it
               matches pulling (25 vs 27 Power/s); at 800 m pulling was ahead (~1.9K vs ~900 Power/s, plus
               finds), so it is worth it only while you are away from the field anyway.
     PLANT   : the game's EQUIP BEST, from anywhere: the best finds (bag + hotbar) go into your beds.
     SELL    : SellMany on the bag finds of the ticked rarities, from anywhere, after an Equip Best. A sale
               pays 60s of the find's income. Golden and mutated finds are kept unless you untick that.
               A full bag (30) never blocks a pull: the server sells the new find, or the bag's worst to
               keep a better one, by itself. This only chooses what goes first.
     UPGRADE : the cheapest of: trainer tier and Expand (from anywhere), the next bed (Teleport("bed")) and
               the next fertilizer (Teleport("shop")). Prices are the server's own (profile.unlocks).
     MERCHANT: BuyMerchant(slot), from anywhere, for a cash row whose price is under its duration's income.
     REPLANT : the game's rebirth when the server says ready (Old Ruins depth + $300M on the first one).
               Resets cash, Power and training for x1.43 cash and +10% luck forever.
     CLAIMS  : ClaimAllQuests (quests and bounties in one call), playtime gifts as they ripen, the daily
               login (day, 28), the free find, and every code in the game's config once.

     Probed and dead: Grip above 1 (clamped), push clicks (Config.Push.enabled = false), Grab from 111 studs
     (TooFar; the server's grabRange is 12), a 200-stud single CFrame jump plot -> field (TooFar after, so
     far trips use Teleport("field")), TrainSet off the pad (NotOnPad), BuyFertilizer / Buy("bed") away from
     the shop (NotAtShop), Expand before 8 beds (NeedBeds). Not wired: RigBuy (it opens a 9-Robux prompt),
     FastPull / beds4 / autoTrain / cash2x passes, GiantSkip, DailySkip, the TestMenu dev remote, World 2
     (Descent is disabled in config). Equip best buddies: only clay_mole owned on the probe day, the rest
     are Robux or a 1-in-180 egg, so nothing to equip. Movement: Z.moves 2026-11-29 held 150-stud hops and
     3000 studs/s glides; the speed check in config only logs (Config.Speed.check.act = "log").

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().rootAnimalsStop() ]]

-- config ---------------------------------------------------------------------
local HOP_STEP = 100 -- studs per jump; 150 held, a 200-stud jump did not
local HOP_SETTLE = 0.15 -- after each jump. Raise if Grab says TooFar right after a hop
local FIELD_FAR = 140 -- nearest root further than this: the game's Teleport("field") instead of hops
local TP_COOLDOWN = 3.1 -- Config.Teleport.cooldown is 3
local BESIDE = 4 -- studs from the root's pivot; Grab range is 12
local GRIP = 1 -- Config.Pull.gripMax: the deepest roll the server allows
local REQ_TIMEOUT = 15 -- a Request that has not answered by then is given up on
local TOOFAST_TRIES = 12 -- Grab retries on the server's TooFast wait
local RING_SLACK = 0.25 -- after the course's duration; sooner is TooSoon
local PULLS_PER_ROUND = 40 -- with Train on too: pulls per round...
local TRAIN_SECONDS = 60 -- ...and seconds on the pad per round
local TRAIN_RECHECK = 2 -- Training attribute off this long and it hops back on the pad
local PAD_RETRY = { 0.35, 0.6, 1, 2 } -- TrainSet right after landing says NotOnPad: retry on this ladder
local PLANT_EVERY = 10
local SELL_AT = 20 -- bag finds that trigger a sale (the bag holds 30)
local BUY_EVERY = 6 -- between pulls; a bed or fertilizer buy costs two teleports
local MERCHANT_EVERY = 20
local CLAIM_EVERY = 30
local FREE_EVERY = 92 -- the free find refreshes every FreeDelay (90s)
local CODE_GAP = 2 -- RedeemCode answers TooFast faster than this
local STUCK_AFTER = 40

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().rootAnimalsStop then
	getgenv().rootAnimalsStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[rootanimals]", ...)
end

local said = {}
local function first(name, ...)
	if not said[name] then
		said[name] = true
		log("first", name, ...)
	end
end

-- The strip is drained from a Heartbeat: a loop thread writing to the window throws
-- "lacking capability Plugin" after its first task.wait.
local pending, lastSaid = {}, nil
local function say(msg, slot)
	pending[slot or "now"] = msg
	if msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

local mark, markAt = "idle", os.clock()
local function step(m)
	mark, markAt = m, os.clock()
end

-- game -----------------------------------------------------------------------
local okMods, Net, State, Config = pcall(function()
	local ui = player:WaitForChild("PlayerScripts", 15):WaitForChild("Client", 15):WaitForChild("UI", 15)
	return require(ReplicatedStorage.Shared.Net), require(ui.State), require(ReplicatedStorage.Shared.Config)
end)
if not okMods or type(Net) ~= "table" or type(Net.Request) ~= "function" then
	warn("[rootanimals] the game's modules did not load:", Net)
	return
end

local RARITIES = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic", "Relic", "Secret" }
local CODES = {}
for code in (Config.Codes and Config.Codes.list) or {} do
	table.insert(CODES, code)
end
table.sort(CODES)

-- Net.Request has no timeout: a handler that never answers would park the loop with the toggle lit.
local function req(name, ...)
	local args = table.pack(...)
	local done, okR, res = false, false, nil
	task.spawn(function()
		okR, res = pcall(Net.Request, name, table.unpack(args, 1, args.n))
		done = true
	end)
	local t0 = os.clock()
	while not done and os.clock() - t0 < REQ_TIMEOUT do
		task.wait()
	end
	if not done then
		first("timeout " .. name, REQ_TIMEOUT)
		return { ok = false, code = "Timeout" }
	end
	if not okR then
		warn("[rootanimals]", name, "threw:", res)
		return { ok = false, code = "Threw" }
	end
	return type(res) == "table" and res or { ok = false, code = tostring(res) }
end

local function send(name, ...)
	pcall(Net.Send, name, ...)
end

local function prof()
	local p = State.profile
	return type(p) == "table" and p or nil
end

local function attr(k, default)
	local v = player:GetAttribute(k)
	if v == nil then
		return default
	end
	return v
end

local SUFFIX = { "K", "M", "B", "T", "Qd", "Qn", "Sx", "Sp", "Oc", "No", "Dc" }
local function fmt(n)
	n = tonumber(n) or 0
	local i = 0
	while math.abs(n) >= 1000 and i < #SUFFIX do
		n, i = n / 1000, i + 1
	end
	return i == 0 and tostring(math.floor(n)) or ("%.2f%s"):format(n, SUFFIX[i])
end
assert(fmt(1622546) == "1.62M" and fmt(950) == "950", "fmt")

-- world ----------------------------------------------------------------------
local function root()
	local c = player.Character
	local h = c and c:FindFirstChildOfClass("Humanoid")
	local r = c and c:FindFirstChild("HumanoidRootPart")
	if h and h.Health > 0 and r then
		return r
	end
	return nil
end

-- The game's own server-side move (base, field, trainer, bed, shop, merchant). Waits out its cooldown.
local lastTp = 0
local function tpServer(where)
	local wait = lastTp + TP_COOLDOWN - os.clock()
	if wait > 0 then
		task.wait(wait)
	end
	local r = req("Teleport", where)
	lastTp = os.clock()
	if not r.ok then
		first("teleport " .. where .. " refused", r.code)
	end
	task.wait(0.4)
	return r.ok
end

-- Jumps no longer than the measured ceiling, judged on arrival.
local function hopTo(pos)
	local hrp = root()
	if not hrp then
		return false
	end
	local from = hrp.Position
	local n = math.max(1, math.ceil((pos - from).Magnitude / HOP_STEP))
	for i = 1, n do
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.CFrame = CFrame.new(from:Lerp(pos, i / n))
		task.wait(HOP_SETTLE)
	end
	return (hrp.Position - pos).Magnitude < 6
end

local function freeRoot(hrp)
	local roots = workspace:FindFirstChild("Roots")
	local best, bd
	for _, r in (roots and roots:GetChildren() or {}) do
		local by = r:GetAttribute("ReservedBy")
		if (by == nil or by == 0 or by == player.UserId) and r:FindFirstChild("Base") and r:GetAttribute("SpotId") then
			local d = (r:GetPivot().Position - hrp.Position).Magnitude
			if not bd or d < bd then
				best, bd = r, d
			end
		end
	end
	return best, bd
end

local function plot()
	local plots = workspace:FindFirstChild("Map") and workspace.Map:FindFirstChild("Plots")
	return plots and plots:FindFirstChild("Plot" .. tostring(attr("PlotIndex", 0)))
end

-- stats ----------------------------------------------------------------------
local stats = { pulls = 0, rings = 0, ringCash = 0, sold = 0, soldCash = 0, bought = 0, claims = 0, replants = 0, lucky = 0, tooFar = 0 }
local best -- this session's best find: { text, cash }
local power0 = attr("Power", 0)

-- pull -----------------------------------------------------------------------
local pullOn, trainOn, luckyOn = false, false, false

local function answerRings(rings)
	local course = type(rings) == "table" and rings.course
	if type(course) ~= "table" or not rings.token then
		return
	end
	local hits = {}
	for i = 1, #course do
		hits[i] = i
	end
	task.delay((tonumber(rings.duration) or 7) + RING_SLACK, function()
		local r = req("RingsDone", rings.token, hits, 0)
		if r.ok then
			stats.rings += 1
			local paid = type(r.paid) == "table" and tonumber(r.paid.cash) or 0
			stats.ringCash += paid
			say(("rings perfect: +%s, %s rings"):format(fmt(paid), tostring(r.total)))
		else
			first("rings refused", r.code)
		end
	end)
end

local function armLucky()
	if luckyOn and attr("SuperLucky", 0) > 0 and attr("SuperLuckyReady", false) == true and not attr("SuperLuckyArmed", false) then
		local r = req("UseSuperLucky")
		if r.ok then
			stats.lucky += 1
			say("super lucky armed (x25 luck)")
		else
			first("super lucky refused", r.code)
		end
	end
end

local bagFull = false
local function pullOnce()
	local hrp = root()
	if not hrp then
		step("pull / no character")
		task.wait(1)
		return
	end
	step("pull / pick")
	local target, d = freeRoot(hrp)
	if not target or d > FIELD_FAR then
		step("pull / teleport field")
		tpServer("field")
		hrp = root()
		target = hrp and freeRoot(hrp)
		if not target then
			say("no free root in the field")
			task.wait(1)
			return
		end
	end
	local spot = target:GetAttribute("SpotId")
	local p = target:GetPivot().Position
	step("pull / hop " .. target.Name)
	hopTo(p + Vector3.new(BESIDE, 3, 0))
	armLucky()
	step("pull / grab " .. target.Name)
	local g = req("Grab", spot)
	local tries = 0
	while not g.ok and tries < TOOFAST_TRIES and (g.code == "TooFast" or g.code == "TooFar") do
		tries += 1
		if g.code == "TooFar" then
			stats.tooFar += 1
			first("grab TooFar after hop", target.Name, root() and root().Position)
			hopTo(p + Vector3.new(BESIDE, 3, 0))
		else
			task.wait(math.clamp(tonumber(g.wait) or 0.5, 0.05, 15))
		end
		if not target.Parent then
			return -- someone else pulled it
		end
		g = req("Grab", spot)
	end
	if not g.ok then
		first("grab refused", g.code)
		say(("grab refused: %s"):format(tostring(g.code)))
		task.wait(0.5)
		return
	end
	step("pull / grip")
	local gr = req("Grip", GRIP, nil)
	if gr.ok and type(gr.item) == "table" then
		stats.pulls += 1
		local it = gr.item
		local text = ("%s%s %s %s"):format(it.golden and "Golden " or "", tostring(it.size or ""), tostring(it.rarity), tostring(it.name or it.id))
		local cash = tonumber(it.cash) or 0
		if not best or cash > best.cash then
			best = { text = text, cash = cash }
		end
		say(("%s, %s m (%s), %s/s"):format(text, fmt(gr.depth), tostring(gr.layerName), fmt(cash)))
		answerRings(gr.rings)
		bagFull = false
	else
		first("grip reply", gr.code)
		say(("grip refused: %s"):format(tostring(gr.code)))
		if tostring(gr.code):find("Full") then
			bagFull = true
		end
	end
	step("pull / done")
	send("PullDone", tonumber(gr.floor) or 0)
end

-- train ----------------------------------------------------------------------
local function padCF()
	local pl = plot()
	local pad = pl and pl:FindFirstChild("TrainerPad", true)
	return pad and pad:IsA("BasePart") and pad.CFrame * CFrame.new(0, pad.Size.Y / 2 + 3, 0) or nil
end

local function toPad()
	local cf = padCF()
	if not cf then
		tpServer("base")
		cf = padCF()
	end
	local hrp = root()
	if not (cf and hrp) then
		return false
	end
	if (hrp.Position - cf.Position).Magnitude > FIELD_FAR then
		tpServer("trainer")
	end
	hopTo(cf.Position)
	local r
	for _, gap in PAD_RETRY do -- the server has to see you on the pad first (the probe waited 0.6s)
		task.wait(gap)
		r = req("TrainSet", true)
		if r.ok or r.code ~= "NotOnPad" then
			break
		end
		hopTo(cf.Position)
	end
	if not r.ok then
		first("TrainSet refused", r.code, root() and root().Position, cf.Position)
	end
	return r.ok
end

local function trainRound()
	local start, offSince = os.clock(), nil
	step("train / to pad")
	toPad()
	while trainOn and not (pullOn and os.clock() - start >= TRAIN_SECONDS) do
		local onPad = player.Character and player.Character:GetAttribute("Training") == true
		if onPad then
			offSince = nil
			local bubble = attr("TrainBubble", 0)
			if bubble > 0 then
				step("train / bubble")
				local b = req("TrainBoost", bubble)
				if not b.ok then
					first("TrainBoost refused", b.code)
				end
			end
			say(("training: Power %s (+%s)"):format(fmt(attr("Power", 0)), fmt(attr("Power", 0) - power0)), "phase")
		else
			offSince = offSince or os.clock()
			if os.clock() - offSince > TRAIN_RECHECK then
				step("train / re-pad")
				toPad()
				offSince = nil
			end
		end
		step("train / wait")
		task.wait(0.5)
	end
	send("TrainSet", false)
end

-- spend ----------------------------------------------------------------------
local upgradeOn, replantOn, sellOn, plantOn, merchantOn, claimOn = false, false, false, false, false, false
local reserve = 0
local sellSet = { Common = true, Uncommon = true, Rare = true }
local keepSpecial = true

-- The cheapest upgrade the cash covers: { kind, price, where } (where = a Teleport name, or nil for anywhere).
local function nextUpgrade(p, cash)
	local u, prices = p.unlocks or {}, p.prices or {}
	local rows = {}
	if u.trainer and u.trainer.price then
		table.insert(rows, { kind = "trainer", price = u.trainer.price })
	end
	if u.bed and u.bed.price then
		table.insert(rows, { kind = "bed", price = u.bed.price, where = "bed" })
	end
	if u.fertilizer and u.fertilizer.price and u.fertilizer.id then
		table.insert(rows, { kind = "fertilizer", price = u.fertilizer.price, where = "shop", id = u.fertilizer.id })
	end
	local st = p.plotStage
	if type(st) == "table" and st.price and st.beds and st.cap and st.beds >= st.cap and (st.stage or 0) < (#(Config.Expand and Config.Expand.stages or {})) then
		table.insert(rows, { kind = "expand", price = st.price })
	elseif prices.expand and not st then
		table.insert(rows, { kind = "expand", price = prices.expand })
	end
	table.sort(rows, function(a, b)
		return a.price < b.price
	end)
	for _, row in rows do
		if row.price <= cash then
			return row
		end
	end
	return nil
end
do
	local pick = nextUpgrade({ unlocks = { trainer = { price = 5 }, bed = { price = 3 } }, plotStage = { beds = 6, cap = 8, price = 1, stage = 0 } }, 4)
	assert(pick and pick.kind == "bed", "nextUpgrade: cheapest affordable, Expand only at the bed cap")
end

local function buyOnce()
	local p = prof()
	if not p then
		return false
	end
	local row = nextUpgrade(p, (tonumber(p.cash) or attr("Cash", 0)) - reserve)
	if not row then
		return false
	end
	step("buy / " .. row.kind)
	if row.where then
		tpServer(row.where)
	end
	local r
	if row.kind == "expand" then
		r = req("Expand")
	elseif row.kind == "fertilizer" then
		r = req("BuyFertilizer", row.id)
	else
		r = req("Buy", row.kind)
	end
	if r.ok then
		stats.bought += 1
		say(("bought %s for %s"):format(row.kind, fmt(row.price)))
		if row.kind == "bed" or row.kind == "expand" then
			req("EquipBest")
		end
		return true
	end
	first("buy refused " .. row.kind, r.code)
	say(("%s refused: %s"):format(row.kind, tostring(r.code)))
	return false
end

local nextBuy = 0
local function replantIfReady()
	local p = prof()
	local nx = p and p.replant and p.replant.next
	if not (type(nx) == "table" and nx.ready == true) then
		return
	end
	step("replant")
	local r = req("Replant")
	if r.ok then
		stats.replants += 1
		task.delay(1.5, function() -- the reset Power lands after the reply
			power0 = attr("Power", 0)
		end)
		nextBuy = os.clock() + 4 -- the profile's prices are the pre-replant ones until the next push
		say(("REPLANTED (#%s): cash x%s, luck x%s"):format(tostring(nx.n), tostring(nx.cashMult), tostring(nx.luck)))
	else
		first("replant refused", r.code)
		say(("replant refused: %s"):format(tostring(r.code)))
	end
end

-- body -----------------------------------------------------------------------
-- One thread owns the character: pulling, training and the buys that teleport take turns on it.
local bodyRunning = false
local function bodyLoop()
	bodyRunning = true
	while pullOn or trainOn do
		if pullOn then
			local n = 0
			while pullOn and not (trainOn and n >= PULLS_PER_ROUND) do
				pending.phase = ("pulling %d/%s"):format(n + 1, trainOn and tostring(PULLS_PER_ROUND) or "-")
				if replantOn then
					replantIfReady()
				end
				if upgradeOn and os.clock() >= nextBuy then
					nextBuy = os.clock() + BUY_EVERY
					buyOnce()
				end
				pullOnce()
				n += 1
			end
		end
		if trainOn then
			trainRound()
		end
	end
	step("idle")
	pending.phase = "idle"
	bodyRunning = false
end

local function kickBody()
	if not bodyRunning and (pullOn or trainOn) then
		task.spawn(function()
			local okB, err = pcall(bodyLoop)
			if not okB then
				bodyRunning = false
				warn("[rootanimals] body loop died:", err)
			end
		end)
	end
end

-- side loops (no body) -------------------------------------------------------
local running = true

local function plantPass()
	local p = prof()
	if p and (#(p.bag or {}) > 0 or #(p.carried or {}) > 0) then
		local r = req("EquipBest")
		if r.ok and (tonumber(r.planted) or 0) > 0 then
			first("planted", r.planted)
		end
	end
end

local function sellPass()
	local p = prof()
	if not p then
		return
	end
	local bag = p.bag or {}
	if #bag < SELL_AT and not bagFull then
		return
	end
	req("EquipBest") -- anything better than the beds goes in before the sale
	task.wait(0.4)
	p = prof() or p
	local uids, cash = {}, 0
	for _, it in (p.bag or {}) do
		if type(it) == "table" and it.uid and sellSet[it.rarity] and not it.locked and not (keepSpecial and (it.golden or it.mutation)) then
			table.insert(uids, it.uid)
			cash += tonumber(it.cash) or 0
		end
	end
	if #uids == 0 then
		first("bag full of kept finds", #(p.bag or {}))
		return
	end
	local r = req("SellMany", uids)
	if not r.ok and r.code == "Confirm" then
		r = req("SellMany", uids, true) -- the server's are-you-sure for an above-average Epic+; it was ticked
	end
	if r.ok then
		stats.sold += tonumber(r.sold) or #uids
		stats.soldCash += tonumber(r.cash) or 0
		say(("sold %d finds for %s"):format(tonumber(r.sold) or #uids, fmt(r.cash)))
		bagFull = false
	else
		first("sell refused", r.code)
	end
end

local function merchantPass()
	local p = prof()
	local m = p and p.merchant
	if type(m) ~= "table" or type(m.rows) ~= "table" then
		return
	end
	local cash = (tonumber(p.cash) or 0) - reserve
	local cps = tonumber(p.cashPerSec) or 0
	for _, row in m.rows do
		-- worth it when it costs less than the income of its own duration; rbx rows are paid, never touched
		local price = tonumber(row.price) or math.huge
		if not row.rbx and not row.robux and not row.soldOut and (row.stock or 0) > 0 and row.slot and price <= cash and price <= cps * (tonumber(row.minutes) or 0) * 60 then
			local r = req("BuyMerchant", row.slot)
			if r.ok then
				stats.bought += 1
				cash -= price
				say(("merchant: %s for %s"):format(tostring(row.label), fmt(price)))
			else
				first("merchant refused " .. tostring(row.key), r.code)
			end
		end
	end
end

local codesDone = false
local nextFree = 0
local function claimPass()
	local p = prof()
	if not p then
		return
	end
	local function took(what)
		stats.claims += 1
		say("claimed " .. what)
	end
	local q = req("ClaimAllQuests")
	if q.ok and ((q.quests or 0) + (q.bounties or 0)) > 0 then
		took(("%d quests + %d bounties (%s)"):format(q.quests or 0, q.bounties or 0, fmt(q.cash)))
	end
	for _, g in (p.gifts and p.gifts.list or {}) do
		if type(g) == "table" and g.ready and not g.claimed then
			local r = req("ClaimGift", g.id)
			if r.ok then
				took("gift " .. tostring(g.label))
			else
				first("gift refused", g.id, r.code)
			end
		end
	end
	local d = p.daily
	if type(d) == "table" and d.claimed == false and (tonumber(d.nextAt) or 0) <= workspace:GetServerTimeNow() then
		local r = req("ClaimDaily", d.day, 28)
		if r.ok then
			took("daily day " .. tostring(d.day))
		else
			first("daily refused", r.code)
		end
	end
	if os.clock() >= nextFree then
		local r = req("ClaimFree")
		nextFree = os.clock() + FREE_EVERY
		if r.ok and type(r.item) == "table" then
			took(("free find %s %s"):format(tostring(r.item.rarity), tostring(r.item.name)))
		end
	end
	if not codesDone then
		codesDone = true
		for _, code in CODES do
			local r = req("RedeemCode", code)
			if r.ok then
				took("code " .. code)
			end
			task.wait(CODE_GAP)
		end
	end
end

local function every(gap, isOn, fn, name)
	task.spawn(function()
		while running do
			if isOn() then
				local okP, err = pcall(fn)
				if not okP then
					warn("[rootanimals]", name, "failed:", err)
				end
			end
			task.wait(gap)
		end
	end)
end
every(PLANT_EVERY, function()
	return plantOn
end, plantPass, "plant")
every(5, function()
	return sellOn
end, sellPass, "sell")
every(MERCHANT_EVERY, function()
	return merchantOn
end, merchantPass, "merchant")
every(CLAIM_EVERY, function()
	return claimOn
end, claimPass, "claims")

task.spawn(function() -- watchdog: a thread parked in a yield can't report itself
	local warned = nil
	while running do
		task.wait(5)
		if bodyRunning and os.clock() - markAt > STUCK_AFTER and warned ~= markAt then
			warned = markAt
			warn(("[rootanimals] stuck %ds at: %s"):format(math.floor(os.clock() - markAt), mark))
		end
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Root for Animals", statusBar = true })
if not Window then
	running = false
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "sprout")
local Farm = Tab:AddLeftGroupbox("Farm", "shovel")
local Bag = Tab:AddLeftGroupbox("Plant + Sell", "package")
local Spend = Tab:AddRightGroupbox("Spend", "coins")
local Extra = Tab:AddRightGroupbox("Claims", "gift")

Farm:AddToggle("Pull", {
	Text = "自动拉（完美握法）",
	Tooltip = "跳到最近的根旁边并最大握力拉，按服务器节奏（约 3-5 秒一次）。圆环课程会得到完美报告",
	Default = false,
	Callback = function(state)
		pullOn = state
		kickBody()
		if not state then
			say("pulling off")
		end
	end,
})
Farm:AddToggle("Lucky", {
	Text = "使用超级幸运拉取",
	Tooltip = "拥有时且游戏显示超级幸运按钮，在下一次拉取给予 x25 幸运",
	Default = false,
	Callback = function(state)
		luckyOn = state
	end,
})
Farm:AddToggle("Train", {
	Text = "自动训练",
	Tooltip = "站在地块训练垫上并点 x2 气泡。同时开启拉取时轮流",
	Default = false,
	Callback = function(state)
		trainOn = state
		kickBody()
		if not state then
			say("training off")
		end
	end,
})
Farm:AddInput("PullsPerRound", {
	Text = "每轮拉取（带训练）",
	Default = tostring(PULLS_PER_ROUND),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		PULLS_PER_ROUND = math.max(1, math.floor(tonumber(text) or PULLS_PER_ROUND))
	end,
})
Farm:AddInput("TrainSeconds", {
	Text = "每轮训练秒数",
	Default = tostring(TRAIN_SECONDS),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		TRAIN_SECONDS = math.max(5, tonumber(text) or TRAIN_SECONDS)
	end,
})

Bag:AddToggle("Plant", {
	Text = "自动种植（装备最佳）",
	Tooltip = "每 10 秒从任意位置按游戏的装备最佳：最好的发现进入你的床位",
	Default = false,
	Callback = function(state)
		plantOn = state
	end,
})
Bag:AddToggle("Sell", {
	Text = "自动出售背包",
	Tooltip = "达到下方背包大小时：装备最佳，然后出售已勾选稀有度的背包发现物（每个 60 秒收益）",
	Default = false,
	Callback = function(state)
		sellOn = state
	end,
})
local defaults = {}
for r in sellSet do
	table.insert(defaults, r)
end
Bag:AddDropdown("SellRarities", {
	Text = "要出售的稀有度",
	Values = RARITIES,
	Default = defaults,
	Multi = true,
	Callback = function(picked)
		table.clear(sellSet)
		for k, v in picked do
			if v == true then
				sellSet[k] = true
			elseif type(v) == "string" then
				sellSet[v] = true
			end
		end
	end,
})
Bag:AddToggle("KeepSpecial", {
	Text = "保留金色 + 突变",
	Default = true,
	Callback = function(state)
		keepSpecial = state
	end,
})
Bag:AddInput("SellAt", {
	Text = "背包达到此值时出售",
	Default = tostring(SELL_AT),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		SELL_AT = math.clamp(math.floor(tonumber(text) or SELL_AT), 1, 30)
	end,
})

Spend:AddToggle("Upgrade", {
	Text = "自动升级",
	Tooltip = "最便宜优先：训练器、床、肥料、地块扩展。床和肥料会传送到商店再回来",
	Default = false,
	Callback = function(state)
		upgradeOn = state
	end,
})
Spend:AddToggle("Merchant", {
	Text = "自动商人增益",
	Tooltip = "以低于自身持续时间收入的价格购买商人现金行（幸运 x2、现金 x2……）",
	Default = false,
	Callback = function(state)
		merchantOn = state
	end,
})
Spend:AddToggle("Replant", {
	Text = "自动补种（重生）",
	Tooltip = "游戏说就绪时立刻重新种植。重置现金、力量和训练，永久获得 x1.43 现金和 +10% 幸运",
	Risky = true,
	Default = false,
	Callback = function(state)
		replantOn = state
	end,
})
Spend:AddInput("Reserve", {
	Text = "现金储备（永不花）",
	Default = "0",
	Numeric = true,
	Finished = true,
	Callback = function(text)
		reserve = math.max(0, tonumber(text) or 0)
	end,
})

Extra:AddToggle("Claims", {
	Text = "全部自动领取",
	Tooltip = "任务+悬赏、时长礼物、每日登录、每 90 秒免费发现和每个兑换码一次",
	Default = false,
	Callback = function(state)
		claimOn = state
	end,
})

local conns = {}
local note, phase = "idle", "idle"
local nextStrip = 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	if pending.now then
		note, pending.now = pending.now, nil
	end
	if pending.phase then
		phase, pending.phase = pending.phase, nil
	end
	local now = os.clock()
	if now < nextStrip then
		return
	end
	nextStrip = now + 0.5
	local p = prof()
	local st = p and p.stats or {}
	pcall(Window.SetStatus, Window, {
		{ "Cash", fmt(attr("Cash", 0)) },
		{ "Cash/s", fmt(p and p.cashPerSec or 0) },
		{ "Power", ("%s (+%s)"):format(fmt(attr("Power", 0)), fmt(attr("Power", 0) - power0)) },
		{ "Depth", ("%s m (best %s)"):format(fmt(st.lastDepthM or attr("LastDepth", 0)), fmt(st.deepestM or attr("BestDepth", 0))) },
		{ "Pulls", stats.pulls },
		{ "Best", best and ("%s %s/s"):format(best.text, fmt(best.cash)) or "-" },
		{ "Rings", ("%d (+%s)"):format(stats.rings, fmt(stats.ringCash)) },
		{ "Sold", ("%d (+%s)"):format(stats.sold, fmt(stats.soldCash)) },
		{ "Bought", stats.bought },
		{ "Claims", stats.claims },
		{ "Phase", phase },
		{ "Now", note },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("RootForAnimals", {})

-- The game's own Idled handler rejoins after Economy.afkRejoinSeconds (1110s), which ends a long farm: mute
-- it while loaded, and answer Idled ourselves.
local muted = {}
if getconnections then
	for _, c in getconnections(player.Idled) do
		pcall(function()
			c:Disable()
			table.insert(muted, c)
		end)
	end
else
	first("no getconnections: the game's AFK rejoin stays armed")
end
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
	if trainOn then
		send("TrainSet", false)
	end
	pullOn, trainOn, luckyOn = false, false, false
	upgradeOn, replantOn, sellOn, plantOn, merchantOn, claimOn = false, false, false, false, false, false
	for _, c in muted do
		pcall(function()
			c:Enable()
		end)
	end
	table.clear(muted)
	for _, c in conns do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().rootAnimalsStop = nil
end)

getgenv().rootAnimalsStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().rootAnimalsStop = nil
end
