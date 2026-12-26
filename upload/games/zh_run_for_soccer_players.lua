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

--[[ Soccer Run -- tick the Lucky Block tiers you want, it goes and fetches them

     TIER      : multi-select dropdown over the Lucky Block rarities. Ticking only
                 ticks; AUTO FARM is what acts on it, and it re-reads the ticks every
                 pass, so retick mid-farm lands without a restart.
     AUTO FARM : toggle. Rescans every pass, works the ticked tiers BEST FIRST, and for
                 each block:

                     TP onto the block -> hold StealPrompt -> TP to BASE -> Drop

                 It stops there: the blocks sit on the ground at your base and PLACING
                 them on stands is yours to do. Dropping is the game's own free red Drop
                 button, not the gamepass one -- and it's what makes this a loop at all,
                 since carry limit starts at 1 and a full load turns every further hold
                 into another "Carry limit reached" toast.

                 A carried block is NOT removed from workspace.Live.Slimes and does NOT
                 become a Tool on your character. The model stays in the folder and gains
                 heldBy = the holder's UserId; that attribute is the grab succeeding, the
                 way to count what you're carrying, and the reason blocks already in
                 someone's hands are skipped when scanning.

                 Dropped blocks keep their despawn timer (spawnTime + 120s, the number on
                 the billboard), so a pile left too long goes back where it came from.

                 The in-game "Teleport to Base" button is a DEVELOPER PRODUCT, charged
                 every press. Nothing here touches it; the trip home is a PivotTo.

     BASE      : where a grabbed block gets carried. Found per trip: your plot in
                 workspace.Plots (owner == your name) and its Base.Teleport attachment,
                 so this needs no setup and works for whoever runs it. BASE_POS
                 (198 3 273) is the fallback if no plot is yours yet. SET BASE overrides
                 both with wherever you're standing; GO TO BASE is a plain TP for
                 getting out of trouble by hand.
     CASH      : collects every stand on YOUR plot that has a slime on it, every
                 CASH_POLL seconds, from wherever you happen to be standing. Touching a
                 CollectPad runs a CLIENT handler that ends in Collect Earnings(padName),
                 so this fires that remote directly -- no walking the pads, and no
                 0.6s-per-pad cooldown. Two gates: the plot must be yours (owner value)
                 and the stand must actually hold a slime, or it's ~90 refused remotes a
                 sweep. Runs whether or not AUTO FARM is on. Nothing here touches
                 AutoCollectPad -- that singular pad is the gamepass upsell.
     LIVE      : a card that recounts what's in workspace.Live.Slimes every COUNT_EVERY
                 seconds, so you can see a tier spawn before you tick it.

     Blocks FALL in -- every one carries fallHeight / fallSpeed / Levitate / groundY
     attributes -- so the grab loop re-TPs onto the block's LIVE pivot every FIRE_STEP
     instead of aiming once at where it was. Following it down is also what makes a
     levitating block grabbable without timing anything.

     Tier comes off the model NAME first ("Player God Lucky Block" -> Player God), and
     off the SlimeId attribute only when the name is a variant that doesn't say its tier
     (Rainbow, Poison, Cosmic, "67" ...). Name first because that's the pair this game
     shows you in the Explorer, and it survives the registry gaining ids. A block that
     matches neither still gets farmed -- it lands in the "?" row, ranked above Champions,
     because a tier this script has never heard of is one the game shipped after it.

     Executor only: the UI is WindUI, pulled in with HttpGet, which Studio blocks.
     The minus button rolls the panel up to a bare Zegion pill -- click it to come back.
     RightControl does the same from the keyboard, and RightAlt hides the window
     outright. Farming keeps running under either.
     Stop for good: getgenv().soccerRunStop() ]]

-- config ---------------------------------------------------------------------
local GRAB_OFFSET = Vector3.new(0, 4, 0) -- above the block's pivot; must land in prompt range
local GRAB_TIME = 0.5 -- seconds to keep hammering one block before giving up on it
local FIRE_STEP = 0.05 -- between prompt fires; also how tightly we track a falling block
local BASE_WAIT = 0.6 -- at base after a grab, so the server sees the drop before we leave
-- Fallback drop point, only used when your plot can't be found in workspace.Plots (you
-- own none, or owner hasn't replicated yet). Normally the plot's own Base.Teleport wins,
-- which is what makes this work for anyone; SET BASE overrides both.
local BASE_POS = Vector3.new(198, 3, 273)
local DROP_STEP = 0.15 -- between Drop Slime presses while emptying your hands at base
local DROP_TIMEOUT = 2 -- give up on the drop after this and let FULL_MISSES catch it
-- Refused grabs in a row, while still carrying, before calling it a full load and
-- stopping. Reached only when dropping isn't working -- normally you leave base empty.
local FULL_MISSES = 2
local CASH_POLL = 5 -- seconds between cash sweeps of your own plot's collect pads
local IDLE = 3 -- parked after a pass that found nothing, rather than rescanning flat out
local COUNT_EVERY = 2 -- seconds between LIVE recounts
local STREAM_TIMEOUT = 3 -- max wait for a region to stream before jumping in anyway
local KEY_TOGGLE = Enum.KeyCode.RightControl

-- Best first. This is display order, farm order and rank all at once -- one array, so
-- there is no second ordering to keep in sync with this one.
--
-- Ordered by SharedModules.SoccerPlayerRegistry.RARITY_MPS in this place: Champions
-- (5M-15M) > OG (1.1M-3.6M) > LIMITED = Exclusive (330k-1.05M, identical ranges, so
-- their relative order is a coin flip) > Slime God (95k-312k) > Secret (29k-92k) > ...
-- Divine is in RARITY_MPS but no Lucky Block rolls it, so it isn't here.
--
-- The registry calls tier 1010 "Slime God" but gives it displayName "Player God", and
-- the displayName is what the model in workspace is named -- so "Player God" is the
-- label here. Its Rainbow variant (1011) is the same tier under a skin name.
--
-- Shorter than the jump game's list on purpose: Spain, Icons and Japan don't exist in
-- this registry. A tier added later lands in "?" and farms first, so a missing row
-- costs nothing; a dead row would just never count.
local TIER_ORDER = {
	"?",
	"Champions",
	"OG",
	"LIMITED",
	"Exclusive",
	"Player God",
	"Secret",
	"Mythic",
	"Legendary",
	"Epic",
	"Rare",
	"Common",
}

-- SlimeId -> tier, verbatim from SoccerPlayerRegistry.LUCKY_BLOCKS. Comment is the
-- model name, so a block you see in the Explorer maps straight to a row. Only the
-- skin-named ones (Water, Ghost, 67, Rainbow ...) actually need this -- the rest say
-- their tier in the name -- but the whole registry is cheap and checkable at a glance.
--
-- ponytail: a flat table beats requiring the game's module for this -- it's a constant,
-- and the "?" fallback already covers ids added later. Swap to
-- `require(ReplicatedStorage.SharedModules.SoccerPlayerRegistry).LUCKY_BLOCKS` if the
-- game ever starts shipping tiers faster than this list can be edited.
local ID_TIER = {
	["1001"] = "Common", -- Common Lucky Block
	["1015"] = "Common", -- Water Lucky Block
	["1002"] = "Rare", -- Rare Lucky Block
	["1016"] = "Rare", -- Volcanic Lucky Block
	["1003"] = "Epic", -- Epic Lucky Block
	["1004"] = "Epic", -- Ghost Lucky Block
	["1005"] = "Legendary", -- Legendary Lucky Block
	["1019"] = "Legendary", -- 67 Lucky Block
	["1007"] = "Mythic", -- Mythic Lucky Block
	["1202"] = "Mythic", -- Poison Lucky Block (event)
	["1009"] = "Secret", -- Secret Lucky Block
	["1203"] = "Secret", -- Cosmic Lucky Block
	["1010"] = "Player God", -- Player God Lucky Block (registry name: Slime God)
	["1011"] = "Player God", -- Rainbow Lucky Block
	["1101"] = "Exclusive", -- Exclusive Lucky Block
	["1102"] = "LIMITED", -- Limited Lucky Block
	["1023"] = "OG", -- OG Lucky Block
	["1103"] = "Champions", -- Champions Lucky Block
}

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer

if getgenv and getgenv().soccerRunStop then
	getgenv().soccerRunStop() -- re-running must not stack a second window/loop
end

local TIER_RANK = {}
for i, tier in ipairs(TIER_ORDER) do
	TIER_RANK[tier] = #TIER_ORDER - i
end
assert(TIER_RANK["Champions"] > TIER_RANK["Common"], "TIER_ORDER must run best first")
assert(TIER_RANK["?"] > TIER_RANK["Champions"], "unknown ids outrank every known tier")

-- world ----------------------------------------------------------------------
local function hrp()
	local char = player.Character
	return char and char:FindFirstChild("HumanoidRootPart")
end

-- Re-found every scan rather than cached: the folder is emptied and refilled as blocks
-- spawn and get taken, and a stale reference to a destroyed one throws mid-farm.
local function slimeFolder()
	local live = workspace:FindFirstChild("Live")
	return live and live:FindFirstChild("Slimes")
end

local function tierOf(model)
	local name = model.Name
	-- The folder holds soccer players as well as blocks, and they carry a SlimeId too --
	-- theirs just isn't a Lucky Block id. The name is what separates the two.
	if not name:find("Lucky Block") then
		return nil
	end
	-- Most blocks say their own tier ("Player God Lucky Block"). Variants don't --
	-- Rainbow, Poison, Cosmic, "67" are named for the skin -- so those fall through to
	-- the registry ids, and a block in neither lands in "?" and gets farmed first.
	local named = name:match("^(.*) Lucky Block$")
	if named and TIER_RANK[named] then
		return named
	end
	return ID_TIER[tostring(model:GetAttribute("SlimeId"))] or "?"
end

-- want = set of tier -> true, or nil for "everything" (that's the LIVE counter's call).
-- Carrying is an attribute on the BLOCK, not a Tool on you: the model stays in
-- workspace.Live.Slimes and gets heldBy = the holder's UserId (SlimesTimer reads exactly
-- this to fly the stack behind whoever grabbed it). Nothing appears in your character --
-- that's the slime-off-a-stand mechanic, a different one, and why counting Tools found
-- nothing while the server was answering every hold with "Carry limit reached".
local function heldBy(model)
	local id = model:GetAttribute("heldBy")
	return typeof(id) == "number" and id or nil
end

local function scanBlocks(want)
	local out = {}
	local folder = slimeFolder()
	if not folder then
		return out
	end
	local root = hrp()
	local from = root and root.Position or Vector3.new()
	for _, model in ipairs(folder:GetChildren()) do
		-- Skip anything already in someone's hands, yours included: it's not grabbable,
		-- and your own carried block flies with you, so it would otherwise be the
		-- nearest target on every single pass.
		if model:IsA("Model") and model.PrimaryPart and not heldBy(model) then
			local tier = tierOf(model)
			if tier and (not want or want[tier]) then
				table.insert(out, {
					model = model,
					tier = tier,
					rank = TIER_RANK[tier] or 0,
					dist = (model:GetPivot().Position - from).Magnitude,
				})
			end
		end
	end
	-- Tier first, then whatever is closest inside that tier. Distance is only a
	-- tiebreak: a Champions block across the map still beats a Common one at your feet.
	table.sort(out, function(a, b)
		if a.rank ~= b.rank then
			return a.rank > b.rank
		end
		return a.dist < b.dist
	end)
	return out
end

-- No offset means "use this CFrame exactly". With an offset we take position only,
-- because a block's own rotation would tilt the character with it.
--
-- "Gameplay Paused" is the streaming pause: you landed somewhere the client hasn't
-- received yet. Requesting the region first leaves nothing to pause for.
local function tp(cf, offset)
	if not cf then
		return false
	end
	local target = offset and CFrame.new(cf.Position + offset) or cf
	pcall(function()
		player:RequestStreamAroundAsync(target.Position, STREAM_TIMEOUT)
	end)
	local char = player.Character
	if not char or not hrp() then
		return false
	end
	char:PivotTo(target)
	return true
end

local function fire(prompt)
	prompt.RequiresLineOfSight = false -- client-side only, but the client is what gates it
	if fireproximityprompt then
		fireproximityprompt(prompt, 1)
	else
		-- ponytail: no executor globals -- the honest hold, which needs you in range.
		prompt:InputHoldBegin()
		task.wait(prompt.HoldDuration + 0.1)
		prompt:InputHoldEnd()
	end
end

-- Every wild block ships a RootPart.StealPrompt, so touch() is only the fallback for one
-- that somehow doesn't. Left in because it costs two lines and a missing prompt would
-- otherwise stall the pass silently.
local function touch(part)
	local char = player.Character
	local head = char and char:FindFirstChild("Head")
	if not (firetouchinterest and head and part) then
		return
	end
	pcall(function()
		firetouchinterest(head, part, true)
		task.wait()
		firetouchinterest(head, part, false)
	end)
end

-- plot -----------------------------------------------------------------------
local function heldCount()
	local folder = slimeFolder()
	if not folder then
		return 0
	end
	local n = 0
	for _, model in ipairs(folder:GetChildren()) do
		if heldBy(model) == player.UserId then
			n += 1
		end
	end
	return n
end

-- The free red Drop button, which is what makes a loop possible at carry limit 1: it
-- leaves the block on the ground where you're standing, so a run piles them up at your
-- base for you to place by hand. Fired until your hands are actually empty, since one
-- press may only drop one of a stack.
--
-- Blocks keep their despawn timer while they sit there (spawnTime + 120s, the countdown
-- on the billboard), so a pile left too long goes back to where it was found.
local dropSlime, collectEarnings
do
	local shared = ReplicatedStorage:WaitForChild("SharedModules", 10)
	local network = shared and shared:WaitForChild("Network", 10)
	local remotes = network and network:WaitForChild("Remotes", 10)
	dropSlime = remotes and remotes:FindFirstChild("Drop Slime")
	collectEarnings = remotes and remotes:FindFirstChild("Collect Earnings")
	if not dropSlime then
		warn("[SoccerRun] no Drop Slime remote -- blocks will pile up in your hands")
	end
	if not collectEarnings then
		warn("[SoccerRun] no Collect Earnings remote -- cash sweep will do nothing")
	end
end

local function drop()
	if not dropSlime or heldCount() == 0 then
		return heldCount() == 0
	end
	local deadline = os.clock() + DROP_TIMEOUT
	repeat
		dropSlime:FireServer()
		task.wait(DROP_STEP)
	until heldCount() == 0 or os.clock() > deadline
	return heldCount() == 0
end

-- Your plot is the one in workspace.Plots whose owner StringValue is your name -- the
-- same scan the game's own GetMyPlot does. Re-found rather than cached: owner is written
-- after you join, and plots get reassigned as players leave.
local function myPlot()
	local plots = workspace:FindFirstChild("Plots")
	if not plots then
		return nil
	end
	for _, plot in ipairs(plots:GetChildren()) do
		local owner = plot:FindFirstChild("owner")
		if owner and owner:IsA("StringValue") and owner.Value == player.Name then
			return plot
		end
	end
	return nil
end

-- cash -----------------------------------------------------------------------
-- Each CollectPads child is named for the stand it serves, and touching its Top runs a
-- CLIENT handler that ends in Collect Earnings:Fire(padName) -- so we fire that directly
-- and skip both the touch and the handler's 0.6s per-pad cooldown. (MyPlot.AutoCollectPad,
-- singular, is the gamepass upsell pad and is a different thing entirely; untouched.)
--
-- Two gates, both required. Your plot only, found by owner value -- firing at someone
-- else's pads is at best refused. And only pads with a slime standing on them, which is
-- Live.PlayerSlimes[you][padName]: an empty stand has no earnings to pay out, so the
-- rest of a 90-pad plot is 90 refused remotes every sweep.
local function collectCash()
	local plot = myPlot()
	local pads = plot and plot:FindFirstChild("CollectPads")
	if not (pads and collectEarnings) then
		return 0
	end
	local live = workspace:FindFirstChild("Live")
	local slimes = live and live:FindFirstChild("PlayerSlimes")
	local mine = slimes and slimes:FindFirstChild(player.Name)
	if not mine then
		return 0
	end
	local n = 0
	for _, pad in ipairs(pads:GetChildren()) do
		if mine:FindFirstChild(pad.Name) then
			collectEarnings:FireServer(pad.Name)
			n += 1
		end
	end
	return n
end

-- farm -----------------------------------------------------------------------
-- The shell is built below this, so the two rows the loop writes to are declared here
-- and filled in there. say() no-ops until then, which is what makes the order legal.
local statusRow, farmToggle
local running = true

local function say(msg)
	if statusRow then
		statusRow:SetDesc(msg)
	end
end

local chosen = {} -- set: tier -> true, written by the dropdown callback
local farming, taken, misses = false, 0, 0
local cashing, cashGen = false, 0 -- the cash sweep runs on its own thread, farm or no farm
local baseOverride -- set by SET BASE; nil means "use the plot"

-- Resolved per trip, not once at paste: the plot's owner value is written after you
-- join, so a BASE captured too early is the fallback constant forever.
local function base()
	if baseOverride then
		return baseOverride
	end
	local plot = myPlot()
	local part = plot and plot:FindFirstChild("Base")
	local point = part and part:FindFirstChild("Teleport")
	-- Position only. Every plot's Base part is rotated 90 degrees about X, and the
	-- attachment inherits it, so pivoting to the raw WorldCFrame lays you on your side
	-- and the humanoid slides while righting itself -- same reason tp() drops rotation
	-- when it's given an offset.
	return point and CFrame.new(point.WorldPosition) or CFrame.new(BASE_POS)
end

-- Ticked tiers, best first. WindUI hands the callback its selections in CLICK order,
-- which is not farm order, so rank is re-applied here rather than trusted from there.
local function orderedTiers()
	local out = {}
	for _, tier in ipairs(TIER_ORDER) do
		if chosen[tier] then
			table.insert(out, tier)
		end
	end
	return out
end

-- The exit is heldBy on THIS block turning into your UserId -- the server writing that
-- attribute is the grab. Not the folder shrinking: a carried block stays in
-- workspace.Live.Slimes, so the folder never tells you anything here. GRAB_TIME is the
-- other exit: a block that won't come (someone beat you to it, carry limit reached)
-- shouldn't stall the whole pass, and every extra hold on a full load is one more
-- "Carry limit reached" toast on your screen.
local function grab(model)
	local folder = model.Parent
	local deadline = os.clock() + GRAB_TIME
	repeat
		tp(model:GetPivot(), GRAB_OFFSET) -- re-aimed every step: these things fall in
		local prompt = model:FindFirstChildWhichIsA("ProximityPrompt", true)
		if prompt then
			fire(prompt)
		else
			touch(model.PrimaryPart)
		end
		task.wait(FIRE_STEP)
	until heldBy(model) or model.Parent ~= folder or os.clock() > deadline
	return heldBy(model) == player.UserId
end

-- Returns true to ask the caller to stop. It must not write `farming` itself: a pass
-- that outlives its own generation would switch off a farm that has since restarted.
local function runPass(want)
	-- Dead, or between characters. tp() would quietly no-op and every hold below would
	-- be refused on range, so a death would otherwise burn passes until the respawn.
	if not hrp() then
		say("no character -- waiting for respawn")
		repeat
			task.wait(0.2)
		until hrp() or not (farming and running)
		if not hrp() then
			return
		end
	end
	-- Still holding something from a hand-grab or an interrupted run: nothing else is
	-- grabbable until it's down, and every attempt would just be another refusal toast.
	if heldCount() > 0 then
		say("hands full -- dropping at base first")
		tp(base())
		task.wait(BASE_WAIT)
		drop()
	end
	-- ONE block per pass, best-ranked first, and the caller loops us. Working a whole
	-- sorted snapshot would be fewer scans, but the rare tiers are exactly the ones you
	-- can't make wait: OG and Champions spawn seldom and despawn 120s after spawnTime,
	-- so an OG that appears while you're four Commons deep into a snapshot is gone
	-- before that list runs out. Rescanning per block costs one folder walk.
	local targets = scanBlocks(want)
	if #targets == 0 then
		say("nothing ticked is spawned -- idling (" .. taken .. " taken)")
		task.wait(IDLE)
		return
	end

	local t = targets[1]
	say(string.format("%s [%s] -- %d ticked out there", t.model.Name, t.tier, #targets))
	if grab(t.model) then
		misses = 0
		taken += 1
		tp(base())
		task.wait(BASE_WAIT) -- so the server sees you home before you let go
		drop()
		say(string.format("dropped %s at base (%d taken)", t.model.Name, taken))
	elseif heldCount() > 0 then
		-- Hands still full after a trip home means the drop isn't landing, and every
		-- further hold just earns another "Carry limit reached" toast. Say it and stop
		-- rather than touring a map that will refuse everything.
		misses += 1
		if misses >= FULL_MISSES then
			say(string.format("still carrying %d -- drop them by hand, then flip this back on", heldCount()))
			return true
		end
	end
end

local farmGen = 0

local function startFarm()
	farming, misses = true, 0 -- a fresh switch-on is you saying your hands are free
	farmGen += 1
	local mine = farmGen -- off-then-on shouldn't leave two loops driving one character
	task.spawn(function()
		while farming and running and farmGen == mine do
			-- Re-read the ticks every pass, so untick and retick land without a restart.
			local want, any = {}, false
			for _, tier in ipairs(orderedTiers()) do
				want[tier], any = true, true
			end
			if not any then
				say("tick at least one tier")
				break
			end
			-- A crash in here would kill the thread silently, leaving the toggle stuck ON
			-- with nothing happening. Name it and switch off cleanly instead.
			local ok, res = pcall(runPass, want)
			if not ok then
				warn("[SoccerRun]", res)
				say("crashed -- see console (F9)")
				break
			end
			if res then
				break -- the pass asked to stop; the tail below owns the switch
			end
		end
		-- Only the current generation owns the switch; an old thread finishing must not
		-- flip off a farm that has already been restarted.
		if farmGen == mine then
			farming = false
			if farmToggle then
				farmToggle:Set(false)
			end
		end
	end)
end

-- shell ----------------------------------------------------------------------
-- ponytail: no hand-rolled widget kit. WindUI already ships the multi-select dropdown,
-- toggles, cards, drag, resize and the topbar, which is everything this panel is.
-- Fetched at runtime; nothing to vendor.
-- Topbar, icon, bubble, live game name and the shade all live in panel.lua, so a
-- restyle is one file and not sixteen. Fetched here rather than installed by the loader,
-- so this file still pastes and runs on its own.
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()

local Window, WindUI = panel({
	game = "Soccer Run", -- fallback until the live name lands
	folder = "SoccerRun", -- renaming it later orphans configs already saved in-game
	size = UDim2.fromOffset(480, 400),
	key = KEY_TOGGLE,
})
if not Window then
	return -- panel.lua already said why
end

local Tab = Window:Tab({ Title = "主功能", Icon = "solar:home-2-bold" })

-- Box + BoxBorder are what turn a bare header into a card: WindUI paints the surface
-- and hairline from its own theme tokens, so this tracks the active theme.
local function card(title, desc, icon)
	return Tab:Section({ Title = title, Desc = desc, Icon = icon, Box = true, BoxBorder = true, Opened = true })
end

local farmCard = card("Farm", "Pick tiers, then flip the switch", "solar:box-bold")
local cashCard = card("Cash", "Sweeps your own plot, wherever you are", "solar:wallet-money-bold")
local baseCard = card("Base", "Where grabbed blocks get carried", "solar:safe-2-bold")
local liveCard = card("Live", "What's in workspace.Live.Slimes right now", "solar:eye-bold")

farmCard:Dropdown({
	Title = "等级",
	Desc = '"?" is any Lucky Block this script predates -- it farms first',
	Values = TIER_ORDER,
	Value = {},
	Multi = true,
	AllowNone = true,
	Callback = function(picked)
		chosen = {}
		for _, tier in ipairs(picked) do
			chosen[tier] = true
		end
	end,
})

farmToggle = farmCard:Toggle({
	Title = "自动刷取",
	Desc = "Best tier first, then nearest",
	Value = false,
	Callback = function(state)
		-- Set() below fires this callback again, so the off branch has to be re-entrant.
		-- Guarding the message on `farming` is what keeps a rejected switch-on from
		-- reporting a stop that never happened.
		if not state then
			if farming then
				say("stopped -- " .. taken .. " taken")
			end
			farming = false -- the loop exits on its own flag; nothing else to tear down
			return
		end
		if #orderedTiers() == 0 then
			farmToggle:Set(false)
			WindUI:Notify({ Title = "足球跑", Content = "Tick at least one tier first.", Image = "list" })
			return
		end
		startFarm()
	end,
})

statusRow = farmCard:Paragraph({ Title = "状态", Desc = "idle" })

local cashRow = cashCard:Paragraph({ Title = "已收集", Desc = "off" })
local cashToggle

-- Deliberately independent of AUTO FARM: income accrues whether or not you're out
-- fetching blocks, and the farm parks you at base anyway.
cashToggle = cashCard:Toggle({
	Title = "自动收钱",
	Desc = string.format("Every %ds, every occupied stand on your plot", CASH_POLL),
	Value = false,
	Callback = function(state)
		if not state then
			if cashing then
				cashRow:SetDesc("off") -- guarded so a crash message survives Set(false)
			end
			cashing = false
			return
		end
		cashing = true
		cashGen += 1
		local mine = cashGen -- off-then-on inside one CASH_POLL must not leave two sweepers
		task.spawn(function()
			while cashing and running and cashGen == mine do
				local ok, n = pcall(collectCash)
				if not ok then
					warn("[SoccerRun] cash", n)
					cashing = false
					cashRow:SetDesc("crashed -- see console (F9)")
					cashToggle:Set(false)
					return
				end
				cashRow:SetDesc(n > 0 and (n .. " pads swept") or "no slimes placed yet")
				task.wait(CASH_POLL)
			end
		end)
	end,
})

baseCard:Button({
	Title = "设置基地",
	Desc = "Only if the plot lookup lands somewhere wrong -- stand there, press this",
	Callback = function()
		local root = hrp()
		if not root then
			say("no character")
			return
		end
		baseOverride = root.CFrame
		say(string.format("base set: %d, %d, %d", root.Position.X, root.Position.Y, root.Position.Z))
	end,
})

baseCard:Button({
	Title = "回基地",
	Desc = "Plain TP, for getting out of trouble by hand",
	Callback = function()
		say(tp(base()) and "at base" or "no character")
	end,
})

local liveRow = liveCard:Paragraph({ Title = "积木", Desc = "counting..." })

-- Its own row and its own thread rather than sharing the status line: the farm writes
-- to that one continuously, and a count that only appears between grabs is no count.
task.spawn(function()
	while running do
		if not slimeFolder() then
			liveRow:SetDesc("workspace.Live.Slimes not found")
		else
			local counts = {}
			for _, t in ipairs(scanBlocks(nil)) do
				counts[t.tier] = (counts[t.tier] or 0) + 1
			end
			local parts = {}
			for _, tier in ipairs(TIER_ORDER) do -- best first, same as everywhere else
				if counts[tier] then
					table.insert(parts, tier .. " " .. counts[tier])
				end
			end
			liveRow:SetDesc(#parts > 0 and table.concat(parts, "   ") or "none spawned")
		end
		task.wait(COUNT_EVERY)
	end
end)

-- close ----------------------------------------------------------------------
-- The red topbar button destroys the window after WindUI's own confirm dialog, so
-- teardown hangs off OnDestroy and both exits share it. ponytail: rerun to come back.
local function shutdown()
	running, farming, cashing = false, false, false
end

Window:OnDestroy(function()
	shutdown()
	if getgenv then
		getgenv().soccerRunStop = nil -- both exits clear the slot, or the next paste calls
	end -- a stop closure whose Window is already destroyed
end)

if getgenv then
	getgenv().soccerRunStop = function()
		shutdown()
		pcall(function()
			Window:Destroy()
		end)
		getgenv().soccerRunStop = nil
	end
end
