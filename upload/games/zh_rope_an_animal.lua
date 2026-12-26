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

--[[ Rope an Animal -- lasso, ride home, equip, sell, upgrade, train (140067658687251)

     CATCH   : teleports next to the best wild animal you allow, throws the lasso (the game's
               MonsterCatch/Lasso remote; the server mounts you at once), then holds a real W key
               with the camera aimed down the road until you cross the start line and the animal is
               yours. About 2s an animal. Probed: Lasso needs the Lasso Tool held; a teleport while
               mounted is undone by the server, so the ride itself cannot be skipped.
               Pick by rarity and/or by name. A zone whose guardian is too fast for your Speed is
               skipped (the config's GuardianRequiredSpeedByZone), and a zone that knocks you off
               twice is parked for a while.
     EQUIP   : the game's own Equip Best (PenAction). After a catch, and every EQUIP_EVERY.
     SELL    : spare animals of the rarities you tick, only once every pad is full and never one
               better than your weakest pad.
     UPGRADE : cheapest affordable of the next pen level or the next treadmill (cash route only).
     TRAIN   : holds your treadmill on its mat so Speed grows. Pauses while Catch is on (the lasso
               needs your hand).
     CLAIM   : daily reward, playtime rewards, Index rewards, free daily egg.

     Probed and dead (do not re-probe):
       Humanoid:Move while mounted     overwritten every frame by the control script; use a W key press
       PivotTo across the line mounted the server snaps you back to the animal
       Pad coins                       accrue on their own (~no claim needed)
     Not wired: Robux (MoreSpeed, BuyTreadmillRobux, paid random), Dragon event (needs a trace of the boss).

     RightControl opens / closes the panel. Stop: getgenv().ropeAnimalStop() ]]

-- config ---------------------------------------------------------------------
local SETTLE = 0.5 -- after a teleport, before the throw. Lower and the server may not see you in range yet
local TP_TRIES = 3 -- a teleport that did not land is repeated this many times before the animal is given up on
local TP_SIDE = 20 -- land this far on the base side of the animal; the ride then runs straight at the line
local MOUNT_WAIT = 2 -- the lasso must mount you inside this
local RIDE_MAX = 20 -- a ride still running after this is released
local PICK_GAP = 0.25 -- idle beat when nothing is worth catching
local PARK_REFUSED = 20 -- an animal that refused the lasso is left alone this long
local PARK_USED = 120 -- an animal already ridden is not picked again for this long
local RESULT_WAIT = 0.8 -- after the ride, how long to wait for the server's Captured before calling it lost
local ZONE_STRIKES = 2 -- guardian knock-offs in one zone before it is parked
local ZONE_PARK = 90 -- ...for this long
local EQUIP_GAP = 2 -- at least this long between Equip Best presses
local EQUIP_EVERY = 30 -- press anyway this often
local SELL_EVERY = 3
local UPGRADE_EVERY = 2
local UPGRADE_BACKOFF = 15 -- a purchase the server did not take is not retried for this long
local CLAIM_EVERY = 30
local INDEX_EVERY = 90
local DATA_AGE = 1.5 -- cached profile reads are reused this long
local CALL_WAIT = 4 -- an InvokeServer is given up on after this
local STUCK_AFTER = 40 -- the watchdog names the step the script has been in this long

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local VirtualUser = game:GetService("VirtualUser")
local player = Players.LocalPlayer

if getgenv and getgenv().ropeAnimalStop then
	getgenv().ropeAnimalStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[rope]", ...)
end

local seen = {}
local function first(name, ...) -- one line per unproven branch, the first time it is reached
	if not seen[name] then
		seen[name] = true
		log("first:", name, ...)
	end
end

-- The panel strip is drained from a Heartbeat (a resumed thread loses capability and throws on
-- its second write to the window).
local pending = {}
local function say(msg, slot)
	pending[slot or "now"] = msg
end

-- breadcrumb + watchdog: a parked yield leaves no error, only a step name that stops moving
local mark, markAt = "start", os.clock()
local function step(name)
	mark, markAt = name, os.clock()
end

-- game -----------------------------------------------------------------------
local Link = ReplicatedStorage:WaitForChild("ConsPackages", 15) and ReplicatedStorage.ConsPackages:WaitForChild("Link", 15)
local ok, MonsterCatchConfig, AnimalData, IslandConfig, PadIncome, BaseUpgradeConfig, TreadmillData, Rewards = pcall(function()
	return require(ReplicatedStorage.Configs.MonsterCatchConfig),
		require(ReplicatedStorage.Data.AnimalData),
		require(ReplicatedStorage.Configs.IslandConfig),
		require(ReplicatedStorage.Modules.PadIncome),
		require(ReplicatedStorage.Configs.BaseUpgradeConfig),
		require(ReplicatedStorage.Data.TreadmillData),
		require(ReplicatedStorage.Balance.Rewards)
end)
if not Link or not ok then
	warn("[rope] the game's modules did not load:", MonsterCatchConfig)
	return
end
local RE, RF = Link:WaitForChild("RemoteEvents"), Link:WaitForChild("RemoteFunctions")
local Lasso, Release, PenAction = RE["MonsterCatch/Lasso"], RE["MonsterCatch/Release"], RE.PenAction
local Sell, UpgradeBase = RE.SellAnimals, RE.UpgradeBase
local BuyTreadmill, EquipTreadmill = RE.BuyTreadmillCash, RE.EquipTreadmill
local ProfileData = ReplicatedStorage:WaitForChild("__SincyRemotes__"):WaitForChild(player.Name):WaitForChild("GetData")
local CHECKPOINT = workspace:WaitForChild("RoadMap"):WaitForChild(MonsterCatchConfig.CheckpointName)

local RARITIES = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic", "Secret", "Cosmic", "Divine", "Alien", "Exclusive" }

-- an InvokeServer has no timeout and a parked thread looks exactly like a dead farm, so give up on a clock
local function callTimed(fn, ...)
	local args, n = { ... }, select("#", ...)
	local done, res = false, nil
	task.spawn(function()
		local good, r = pcall(function()
			return fn(table.unpack(args, 1, n))
		end)
		res = good and r or nil
		done = true
	end)
	local t0 = os.clock()
	while not done and os.clock() - t0 < CALL_WAIT do
		task.wait(0.05)
	end
	return done and res or nil
end

local profile, profileAt = nil, 0
local function getData(maxAge)
	if profile and os.clock() - profileAt < (maxAge or DATA_AGE) then
		return profile
	end
	local d = callTimed(function()
		return ProfileData:InvokeServer()
	end)
	if type(d) == "table" then
		profile, profileAt = d, os.clock()
	end
	return profile
end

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
assert(ticked({ "a", "b" }).b and ticked({ a = true }).a and not ticked({ a = false }).a, "ticked reads both shapes")

local SUFFIX = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }
local function fmt(n)
	local i = 1
	while n >= 1000 and i < #SUFFIX do
		n /= 1000
		i += 1
	end
	return ("%.3g"):format(n) .. SUFFIX[i]
end
assert(fmt(25000) == "25K" and fmt(1500) == "1.5K" and fmt(100) == "100", "fmt")

-- the species the zones spawn, for the name picker
local SPECIES = {}
for _, island in ipairs(IslandConfig.Order) do
	for _, name in ipairs(IslandConfig.Rosters[island] or {}) do
		SPECIES[#SPECIES + 1] = name
	end
end

local function character()
	local c = player.Character
	local hum = c and c:FindFirstChildOfClass("Humanoid")
	local hrp = c and c:FindFirstChild("HumanoidRootPart")
	if hum and hrp and hum.Health > 0 then
		return c, hum, hrp
	end
	return nil
end

local function toolOfKind(kind)
	for _, holder in ipairs({ player.Character, player:FindFirstChildOfClass("Backpack") }) do
		if holder then
			for _, t in ipairs(holder:GetChildren()) do
				if t:IsA("Tool") and t:GetAttribute("Kind") == kind then
					return t
				end
			end
		end
	end
	return nil
end

local function equip(kind)
	local t = toolOfKind(kind)
	local _, hum = character()
	if not t or not hum then
		return false
	end
	if t.Parent ~= player.Character then
		pcall(hum.EquipTool, hum, t)
		task.wait(0.3)
	end
	return t.Parent == player.Character
end

-- Two loops move your character (Catch, and the Claim loop's trip to the daily egg), so one claims
-- it at a time. A real flag with nothing yielding between the check and the set.
local moving = false
local function withCharacter(fn, ...)
	while moving do
		task.wait()
	end
	moving = true
	local good, err = pcall(fn, ...)
	moving = false
	if not good then
		warn("[rope] character task failed:", err)
	end
end

-- catch ----------------------------------------------------------------------
local stats = { caught = 0, lost = 0, refused = 0 }
local genCatch, catchOn = 0, false
local rarityOn, nameOn, respectSpeed = {}, {}, true
local parked, zoneStrikes, zonePark = {}, {}, {}
local lastResult, resultSeq = nil, 0
local caughtSeq = 0 -- bumped on every Captured, so Equip knows to run

local resultCon = RE["MonsterCatch/Result"].OnClientEvent:Connect(function(kind, arg)
	resultSeq += 1
	lastResult = { kind = kind, arg = arg, seq = resultSeq }
	if kind == "Captured" then
		caughtSeq += 1
	end
end)

local function busy()
	return player:GetAttribute("MonsterCatchBusy") == true
end

local function targetInfo(m)
	local name = m.Name
	local island = IslandConfig.GetSpeciesIslandIndex(name) or 1
	local rarity = AnimalData:GetRarity(name) or "Common"
	local weight = m:GetAttribute("WeightKg")
	local income = PadIncome.GetTotal(name, 1, nil, 1, weight)
	return name, island, rarity, income
end

local function pickTarget(hrpPos, speed)
	local best, bestScore = nil, -1
	local line = CHECKPOINT.Position.X
	local now = os.clock()
	local anyName = next(nameOn) ~= nil
	for _, m in ipairs(workspace:GetChildren()) do
		local key = m:IsA("Model") and m:GetAttribute("MonsterCatchKey")
		if key and not m:GetAttribute("MonsterGuardian") and not m.Name:find("Egg", 1, true) and (parked[key] or 0) < now then
			local pos = m:GetPivot().Position
			if pos.X < line - 4 and pos.Magnitude > 1 then
				local name, island, rarity, income = targetInfo(m)
				local need = MonsterCatchConfig.GuardianRequiredSpeedByZone[island] or 0
				local allowed = rarityOn[rarity] and (not anyName or nameOn[name]) and (zonePark[island] or 0) < now and (not respectSpeed or not speed or speed >= need)
				if allowed then
					local score = income - (hrpPos - pos).Magnitude * 1e-6 -- income first, nearer on a tie
					if score > bestScore then
						best, bestScore = m, score
					end
				end
			end
		end
	end
	return best
end

local aimBound = false
local function aim(on, hrp)
	if on and not aimBound then
		aimBound = true
		RunService:BindToRenderStep("ropeAnimalAim", Enum.RenderPriority.Camera.Value + 1, function()
			local _, _, r = character()
			if r then
				workspace.CurrentCamera.CFrame = CFrame.lookAt(r.Position + Vector3.new(-12, 8, 0), r.Position + Vector3.new(10, 0, 0))
			end
		end)
	elseif not on and aimBound then
		aimBound = false
		pcall(RunService.UnbindFromRenderStep, RunService, "ropeAnimalAim")
	end
end

local function ride(mine)
	local t0 = os.clock()
	step("ride")
	aim(true)
	VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.W, false, game)
	while genCatch == mine and busy() and os.clock() - t0 < RIDE_MAX do
		task.wait()
	end
	VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.W, false, game)
	aim(false)
	if busy() then
		first("ride timeout", os.clock() - t0)
		Release:FireServer()
		task.wait(0.5)
	end
end

local function catchOne(mine)
	local c, _, hrp = character()
	if not c or busy() then
		task.wait(0.3)
		return
	end
	local d = getData()
	local m = pickTarget(hrp.Position, d and d.Speed)
	if not m then
		say("nothing to catch")
		task.wait(PICK_GAP)
		return
	end
	local key = m:GetAttribute("MonsterCatchKey")
	local name, island, rarity, income = targetInfo(m)
	step("equip lasso")
	if not equip("Lasso") then
		say("no lasso tool")
		task.wait(1)
		return
	end
	step("tp " .. name)
	-- the first hop into ground that has not streamed in yet sometimes does not land: try again
	local now
	for try = 1, TP_TRIES do
		local pos = m:GetPivot().Position
		c:PivotTo(CFrame.new(pos + Vector3.new(TP_SIDE, 3, 0)))
		task.wait(SETTLE)
		if genCatch ~= mine or not m.Parent then
			return
		end
		_, _, now = character()
		if now and (now.Position - m:GetPivot().Position).Magnitude <= MonsterCatchConfig.LassoRange - 5 then
			if try > 1 then
				first("tp needed retries", try)
			end
			break
		end
	end
	if not now or (now.Position - m:GetPivot().Position).Magnitude > MonsterCatchConfig.LassoRange - 5 then
		local pos = m:GetPivot().Position
		stats.refused += 1
		parked[key] = os.clock() + PARK_REFUSED
		first("tp did not land", name, now and now.Position, pos)
		return
	end
	step("lasso " .. name)
	say(("%s (%s, $%s/s)"):format(name, rarity, fmt(income)))
	local seq = resultSeq
	Lasso:FireServer(key)
	local t0 = os.clock()
	while not busy() and os.clock() - t0 < MOUNT_WAIT do
		task.wait(0.05)
	end
	if not busy() then
		local why = lastResult and lastResult.seq > seq and lastResult.kind or "no reply"
		stats.refused += 1
		parked[key] = os.clock() + PARK_REFUSED
		first("lasso refused", name, why, "dist", (now.Position - m:GetPivot().Position).Magnitude)
		return
	end
	local before = caughtSeq
	ride(mine)
	-- Captured lands a beat after the busy flag drops, so give it a moment before calling it lost
	local wait0 = os.clock()
	while caughtSeq == before and os.clock() - wait0 < RESULT_WAIT do
		task.wait(0.05)
	end
	parked[key] = os.clock() + PARK_USED -- the animal lingers a moment after the catch; a second lasso on it is Invalid
	local res = lastResult
	if caughtSeq > before then
		stats.caught += 1
	else
		stats.lost += 1
		local kind = res and res.kind or "?"
		first("lost", name, island, kind)
		if kind == "GuardianHit" then
			zoneStrikes[island] = (zoneStrikes[island] or 0) + 1
			if zoneStrikes[island] >= ZONE_STRIKES then
				zoneStrikes[island] = 0
				zonePark[island] = os.clock() + ZONE_PARK
				log("zone", island, "parked", ZONE_PARK, "s: the guardian keeps catching you")
			end
		end
	end
	-- parked keys of animals that are gone
	for k, t in pairs(parked) do
		if t < os.clock() then
			parked[k] = nil
		end
	end
end

local function catchLoop(mine)
	while genCatch == mine do
		withCharacter(catchOne, mine)
		task.wait()
	end
	aim(false)
	pcall(function()
		VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.W, false, game)
	end)
end

local catchToggle, trainToggle
local function setCatch(on)
	genCatch += 1
	catchOn = on
	if on then
		if trainToggle and trainToggle.Value then
			pcall(function()
				trainToggle:SetValue(false) -- both want your hand
			end)
		end
		task.spawn(catchLoop, genCatch)
	else
		say("catch off")
	end
end

-- equip + sell ---------------------------------------------------------------
local genEquip, genSell = 0, 0
local sellOn = {}
local stat = { sold = 0 }

local function equipLoop(mine)
	local lastSeq, lastPress = -1, 0
	while genEquip == mine do
		local now = os.clock()
		if (caughtSeq ~= lastSeq and now - lastPress >= EQUIP_GAP) or now - lastPress >= EQUIP_EVERY then
			lastSeq, lastPress = caughtSeq, now
			step("equip best")
			local before = getData(0)
			PenAction:FireServer("EquipBest")
			first("equip best sent")
			task.wait(1)
			profileAt = 0
			local after = getData(0)
			if before and after then
				local function income(d)
					local sum = 0
					for _, p in pairs(d.Pads or {}) do
						sum += PadIncome.GetTotal(p.AnimalName, p.Level, p.Mutation, 1, p.WeightKg)
					end
					return sum
				end
				local a, b = income(before), income(after)
				if b > a then
					log(("equip best: pad income %s -> %s /s"):format(fmt(a), fmt(b)))
				end
			end
		end
		task.wait(0.5)
	end
end

local function setEquip(on)
	genEquip += 1
	if on then
		task.spawn(equipLoop, genEquip)
	end
end

local function sellPass()
	local d = getData(0)
	if not d or type(d.Animals) ~= "table" or not next(d.Animals) then
		return
	end
	local pads, weakest = 0, math.huge
	for _, p in pairs(d.Pads or {}) do
		pads += 1
		weakest = math.min(weakest, PadIncome.GetTotal(p.AnimalName, p.Level, p.Mutation, 1, p.WeightKg))
	end
	if pads < BaseUpgradeConfig.CapacityForLevel(d.BaseLevel or 0) then
		return -- a free pad: Equip Best places them
	end
	local uids = {}
	for uid, a in pairs(d.Animals) do
		local rarity = AnimalData:GetRarity(a.Name) or "Common"
		local income = PadIncome.GetTotal(a.Name, a.Level, a.Mutation, 1, a.WeightKg)
		if sellOn[rarity] and income <= weakest then
			uids[#uids + 1] = uid
		end
	end
	if #uids == 0 then
		return
	end
	step("sell " .. #uids)
	local coins = d.Coins
	Sell:FireServer(uids)
	first("sell sent", #uids)
	task.wait(1)
	profileAt = 0
	local after = getData(0)
	if after and type(after.Animals) == "table" then
		local gone = 0
		for _, uid in ipairs(uids) do
			if not after.Animals[uid] then
				gone += 1
			end
		end
		stat.sold += gone
		log(("sold %d of %d, coins %s -> %s"):format(gone, #uids, fmt(coins or 0), fmt(after.Coins or 0)))
	end
end

local function sellLoop(mine)
	while genSell == mine do
		local good, err = pcall(sellPass)
		if not good then
			warn("[rope] sell pass failed:", err)
		end
		task.wait(SELL_EVERY)
	end
end

local function setSell(on)
	genSell += 1
	if on then
		task.spawn(sellLoop, genSell)
	end
end

-- upgrade --------------------------------------------------------------------
local genUpgrade = 0
local cool = {}

local function nextTreadmill(d)
	local best
	for name, t in pairs(TreadmillData.Treadmills) do
		if not (d.OwnedTreadmills or {})[name] and (not best or t.Order < best.t.Order) then
			best = { name = name, t = t }
		end
	end
	return best
end

local function upgradePass()
	local d = getData(0.5)
	if not d then
		return false
	end
	local coins = d.Coins or 0
	local cands = {}
	local level = d.BaseLevel or 0
	if level < BaseUpgradeConfig.MaxLevel and (cool.base or 0) < os.clock() then
		local cost = BaseUpgradeConfig.CostFor(level)
		if cost > 0 and coins >= cost then
			cands[#cands + 1] = { cost = cost, label = "pen level " .. (level + 1), key = "base", do_ = function()
				UpgradeBase:FireServer()
				task.wait(1)
				profileAt = 0
				local after = getData(0)
				return after and (after.BaseLevel or 0) > level
			end }
		end
	end
	local tm = nextTreadmill(d)
	if tm and (cool[tm.name] or 0) < os.clock() and tm.t.Price <= coins then
		cands[#cands + 1] = { cost = tm.t.Price, label = tm.t.DisplayName, key = tm.name, do_ = function()
			BuyTreadmill:FireServer(tm.name) -- cash route; BuyTreadmillRobux is never touched
			task.wait(1)
			profileAt = 0
			local after = getData(0)
			local got = after and (after.OwnedTreadmills or {})[tm.name]
			if got then
				EquipTreadmill:FireServer(tm.name)
			end
			return got
		end }
	end
	table.sort(cands, function(a, b)
		return a.cost < b.cost
	end)
	local c = cands[1]
	if not c then
		return false
	end
	step("buy " .. c.label)
	local bought = c.do_()
	log(bought and ("bought %s for %s"):format(c.label, fmt(c.cost)) or ("%s was not taken"):format(c.label))
	if not bought then
		cool[c.key] = os.clock() + UPGRADE_BACKOFF
	end
	return bought
end

local function upgradeLoop(mine)
	while genUpgrade == mine do
		local good, did = pcall(upgradePass)
		if not good then
			warn("[rope] upgrade pass failed:", did)
		end
		task.wait(did and 0.3 or UPGRADE_EVERY)
	end
end

local function setUpgrade(on)
	genUpgrade += 1
	if on then
		task.spawn(upgradeLoop, genUpgrade)
	end
end

-- train ----------------------------------------------------------------------
local genTrain = 0

local function myMat()
	local folder = workspace:FindFirstChild("LocalBaseTreadmills")
	local m = folder and folder:FindFirstChild("BaseTreadmill_" .. player.UserId)
	return m and m:FindFirstChild("WalkZone")
end

local function trainLoop(mine)
	while genTrain == mine do
		if catchOn then
			say("train paused: catching")
			task.wait(1)
		else
			local c, _, hrp = character()
			local mat = myMat()
			if c and mat then
				step("train")
				if equip("Treadmill") and (hrp.Position - mat.Position).Magnitude > 4 then
					c:PivotTo(mat.CFrame + Vector3.new(0, 3, 0))
				end
				say(player:GetAttribute("SpeedTrainingActive") and "training" or "treadmill not active")
				first("train state", "active", player:GetAttribute("SpeedTrainingActive"), "mult", player:GetAttribute("SpeedTrainingMultiplier"))
			end
			task.wait(1)
		end
	end
end

local function setTrain(on)
	genTrain += 1
	if on then
		if catchOn and catchToggle then
			pcall(function()
				catchToggle:SetValue(false)
			end)
		end
		task.spawn(trainLoop, genTrain)
	end
end

-- claim ----------------------------------------------------------------------
local genClaim = 0
local eggBlocked = false

local function claimPass(lastIndex)
	local st = callTimed(function()
		return RF.GetRewardsState:InvokeServer()
	end)
	if type(st) == "table" and st.ok then
		if st.daily and not st.daily.alreadyClaimedToday then
			local r = callTimed(function()
				return RF.ClaimDailyReward:InvokeServer()
			end)
			first("daily reward", r and r.ok, r and r.reason)
			log("daily reward:", r and (r.ok and "claimed" or r.reason))
		end
		for i, r in ipairs(Rewards.Playtime) do
			if not (st.playtime.claimed or {})[i] and st.now - st.playtime.sessionStartedAt >= r.Time then
				local res = callTimed(function()
					return RF.ClaimPlaytimeReward:InvokeServer(i)
				end)
				first("playtime reward", i, res and res.ok, res and res.reason)
				log("playtime reward", i, res and (res.ok and "claimed" or res.reason))
			end
		end
	end
	local egg = callTimed(function()
		return RF["DailyEgg/GetState"]:InvokeServer()
	end)
	if not eggBlocked and type(egg) == "table" and egg.ok and (egg.unlockAt or 0) <= workspace:GetServerTimeNow() then
		-- the server answers ok even when you are too far, so success is claimCount going up
		local spot = workspace:FindFirstChild("Important") and workspace.Important:FindFirstChild("FreeDailyEgg")
		if spot then
			withCharacter(function()
				local c, _, hrp = character()
				if not c then
					return
				end
				step("daily egg")
				local home = hrp.CFrame
				c:PivotTo(CFrame.new(spot:GetPivot().Position + Vector3.new(0, 6, 8)))
				task.wait(SETTLE)
				local r = callTimed(function()
					return RF["DailyEgg/Claim"]:InvokeServer()
				end)
				if r and r.joinGroup then
					eggBlocked = true -- the game wants a group joined; that is yours to do
					log("daily egg needs a group join, skipped")
				elseif r and r.claimCount and r.claimCount > (egg.claimCount or 0) then
					log("daily egg claimed")
				else
					first("daily egg refused", r and r.ok, r and r.reason, r and r.claimCount)
				end
				local _, _, now = character()
				if now then
					c:PivotTo(home)
				end
			end)
		end
	end
	if os.clock() - lastIndex >= INDEX_EVERY then
		local r = callTimed(function()
			return RF.ClaimAllIndexRewards:InvokeServer()
		end)
		first("index rewards", r)
		return os.clock()
	end
	return lastIndex
end

local function claimLoop(mine)
	local lastIndex = -INDEX_EVERY
	while genClaim == mine do
		local good, res = pcall(claimPass, lastIndex)
		if good then
			lastIndex = res
		else
			warn("[rope] claim pass failed:", res)
		end
		task.wait(CLAIM_EVERY)
	end
end

local function setClaim(on)
	genClaim += 1
	if on then
		task.spawn(claimLoop, genClaim)
	end
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Rope an Animal", statusBar = true })
if not Window then
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "lasso")
local Catch = Tab:AddLeftGroupbox("Catch", "target")
local Pen = Tab:AddRightGroupbox("Pen", "layout-grid")
local Grow = Tab:AddRightGroupbox("Grow", "trending-up")

for _, r in ipairs(RARITIES) do
	rarityOn[r] = true -- Default does not fire the callback, so arm by hand
end
local sellDefault = { "Common" }
for _, r in ipairs(sellDefault) do
	sellOn[r] = true
end

catchToggle = Catch:AddToggle("Catch", {
	Text = "自动捕捉",
	Tooltip = "传送到允许的最佳动物旁，套住它并骑过起跑线。握住套索，所以训练会暂停",
	Default = false,
	Callback = setCatch,
})
Catch:AddDropdown("Rarities", {
	Text = "要捕捉的稀有度",
	Tooltip = "只选这些稀有度的动物。其中收益最高的优先",
	Values = RARITIES,
	Default = RARITIES,
	Multi = true,
	Callback = function(picked)
		table.clear(rarityOn)
		for name in pairs(ticked(picked)) do
			rarityOn[name] = true
		end
	end,
})
Catch:AddDropdown("Names", {
	Text = "只这些动物",
	Tooltip = "留空=任意。勾选某些则限制捕获到这些种类（以及上方稀有度）",
	Values = SPECIES,
	Default = {},
	Multi = true,
	Callback = function(picked)
		table.clear(nameOn)
		for name in pairs(ticked(picked)) do
			nameOn[name] = true
		end
	end,
})
Catch:AddToggle("RespectSpeed", {
	Text = "跳过对我太快的区域",
	Tooltip = "守卫所需速度高于你当前速度的区域会跳过。关：仍然尝试（守卫会把你打下来并失去动物）",
	Default = true,
	Callback = function(state)
		respectSpeed = state
	end,
})
Pen:AddToggle("Equip", {
	Text = "自动装备最佳",
	Tooltip = "游戏自带的装备最佳，每次捕获后及每 30 秒",
	Default = false,
	Callback = setEquip,
})
Pen:AddToggle("Sell", {
	Text = "自动出售多余品",
	Tooltip = "仅在每个垫满时出售下方稀有度的备用动物，绝不卖强于最弱垫的",
	Default = false,
	Callback = setSell,
})
Pen:AddDropdown("SellRarity", {
	Text = "要出售的稀有度",
	Tooltip = "这些稀有度的备用品出售换金币",
	Values = RARITIES,
	Default = sellDefault,
	Multi = true,
	Callback = function(picked)
		table.clear(sellOn)
		for name in pairs(ticked(picked)) do
			sellOn[name] = true
		end
	end,
})
Grow:AddToggle("Upgrade", {
	Text = "自动升级",
	Tooltip = "只用金币购买你能支付的下一个围栏等级或下一个跑步机中最便宜的。绝不触碰 Robux 渠道",
	Default = false,
	Callback = setUpgrade,
})
trainToggle = Grow:AddToggle("Train", {
	Text = "自动训练速度",
	Tooltip = "站在跑步机保持速度增长。自动捕捉开启时暂停，因为套索需要你的手",
	Default = false,
	Callback = setTrain,
})
Grow:AddToggle("Claim", {
	Text = "自动领取免费奖励",
	Tooltip = "每日奖励、时长奖励、免费每日蛋和图鉴奖励。不使用 Robux 选项",
	Default = false,
	Callback = setClaim,
})

local conns = {}
local note, nextStrip = "idle", 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	if pending.now then
		note, pending.now = pending.now, nil
	end
	local now = os.clock()
	if now < nextStrip then
		return
	end
	nextStrip = now + 0.5
	local d = profile or {}
	Window:SetStatus({
		{ "Coins", fmt(d.Coins or 0) },
		{ "Speed", fmt(d.Speed or 0) },
		{ "Caught", stats.caught .. (stats.lost > 0 and (" (" .. stats.lost .. " lost)") or "") },
		{ "Sold", stat.sold },
		{ "Now", note },
	})
	if catchOn or genEquip > 0 or genUpgrade > 0 then
		task.spawn(getData) -- keep the strip's numbers fresh
	end
end))

-- watchdog: a separate thread, because a farm thread parked in a yield cannot report itself
task.spawn(function()
	local warned = 0
	while Window do
		task.wait(5)
		if catchOn and os.clock() - markAt > STUCK_AFTER and markAt ~= warned then
			warned = markAt
			warn(("[rope] stuck %ds at: %s"):format(os.clock() - markAt, mark))
		end
	end
end)

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("RopeAnAnimal", {})

table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

-- close ----------------------------------------------------------------------
local function stopAll()
	setCatch(false)
	setEquip(false)
	setSell(false)
	setUpgrade(false)
	setTrain(false)
	setClaim(false)
	aim(false)
	pcall(function()
		VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.W, false, game)
	end)
	resultCon:Disconnect()
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
	Window = nil
end

Library:OnUnload(function()
	stopAll()
	getgenv().ropeAnimalStop = nil
end)

getgenv().ropeAnimalStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().ropeAnimalStop = nil
end
