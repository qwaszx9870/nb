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

--[[ Sell Lemons: World 2 -- oxygen tycoon: buy, upgrade, wake, research, evolve, invert (75881787709393)

     BUY      : every button is its own `Purchase` RemoteFunction, fired in the order the game's
                own Buy Next walks -- Balance.PurchaseOrder, which World 2 ships with its own
                oxygen names. A refusal you could still afford hops onto the button and retries;
                three hop-cured buys in a row switch to hopping first, and every 10th buy tries
                remote again to switch back. ("cannot afford" in F9 is the game's own
                touch-to-buy firing when a hop lands you on a button -- harmless.)
     FOREVER  : World 2's "Forever Purchase" card hands out free buy-it-permanently slots -- no
                Robux, just `Purchase(false, true)`. Each slot goes to your strongest earner not
                already permanent (Balance.EarnerIncomes), so after an inversion the Oxygen Forge
                is already standing.
     UPGRADE  : each pass plans a batch of stacks and fires every earner's share at once.
                "Best income per Φ" (default) gives each stack to the earner it adds the most
                income/s per Φ to, scored at its planned level, so the leader gets the most
                and the rest get their turn as it gets pricier; a new earner jumps the queue.
                "Cheapest first" / "Strongest earner first" plan the same way. Only cash above
                the next purchase's price, while Purchases first is on.
     WAKE     : an earner without its Manager pays once and sleeps. The moment the game's own
                check would draw CLICK on it, WakeIncomeStream does what clicking does --
                every ready earner at once.
     POWERS   : cost RESEARCHERS. A level is bought only while it costs at most half of them.
     RESETS   : Invert > Evolve > Rebirth, one pass. Invert is World 2's ascension: once every
                purchase is bought, PrepareInversion deals five cards and ConfirmInversion keeps
                two. Cards are scored off InversionCardCatalog -- cash x speed / price, weather
                cards by how often their weather actually blows -- and the best two are kept. No
                black hole, no flip, no dialog. Near the finish rebirth/evolve wait for it.
     CRYSTALS : the ice chunks are World 2's click-fruit. The server range-checks and debounces
                a click, so it's one chunk at a time, pinned over it, confirmed by its
                ClickFruitPart vanishing. Your plot first, then every other plot's (on by
                default, own toggle). Off by default: it moves you.
     EXTRAS   : accept phone offers (optional raises), claim discovered companions, clear the
                offline-cash popup, anti-AFK (on by default).

     Not here because World 2 hasn't got it: orchard, cash drops, cash vine, both minigames,
     alien events, special purchases, the reactor. World 1 is sell_lemons.lua.

     Executor only: the panel is WindUI, fetched with HttpGet, which Studio blocks.
     RightControl rolls it up to a bare Zegion pill, RightAlt hides it outright.
     Stop: getgenv().sellLemonsW2Stop() ]]

-- config ---------------------------------------------------------------------
local BOOT_WAIT = 30 -- seconds to wait for the game's own LocalTycoon to exist
local CALL_TIMEOUT = 8 -- an InvokeServer that hasn't returned by now is abandoned

local BUY_GAP = 0.05 -- between purchases; the server refuses extras for free
local BUY_IDLE = 0.5 -- ...and between passes while saving up
local BUY_TIMEOUT = 1.5 -- waiting for Purchased / a level to move before calling it a miss
local HOP_SETTLE = 0.2 -- after a hop onto a button, for the position to reach the server
local BUY_GRACE = 0.5 -- after the server answers a buy, for Purchased to replicate; raise on lag
local HOP_CURES = 3 -- refusals IN A ROW a hop cured before every buy hops first...
local HOP_PROBE = 10 -- ...and while hopping, every Nth buy tries remote again
local PARK_AFTER = 3 -- consecutive refusals before an item is stepped over...
local PARK_FOR = 60 -- ...for this many seconds, so one dud can't block the whole order

local UP_GAP = 0.1 -- between upgrade passes (each pass fires every earner's plan at once)
local UP_MAX_CHUNKS = 30 -- stacks planned per pass; raise to spend a big bank in fewer passes
local UP_CHUNK = 25 -- at the infinite stack, the planning grain: smaller spreads finer, costs more CPU
local WAKE_GAP = 0.1 -- between wake sweeps; a sweep only calls streams that read CLICK
local WAKE_SETTLE = 0.3 -- after a paid wake, for the stream's new timer to replicate
local WAKE_HOLD = 1 -- after a refused wake, before asking that stream again

local POWER_GAP = 1 -- between power-level purchases
local POWER_SPEND = 0.5 -- a level may cost at most this share of your researchers; 1 = all

local RESET_GAP = 3 -- between reset checks
local RESET_TIMEOUT = 12 -- waiting for the rebirth/evolve/inversion counter to move
local RB_RATIO = 1 -- rebirth when potential researchers >= this * what you have
-- rebirth/evolve both wipe the purchases an inversion needs, so past this share bought they
-- wait -- but only while purchases keep landing: INVERT_STALL seconds without one lets them go
local INVERT_HOLD = 0.9
local INVERT_STALL = 300

-- Inversion cards, scored in log10: x10 cash is +1, x0.5 price is +0.3. Price counts the same
-- as cash because both only matter for buying; researcher power is worth less because it only
-- feeds rebirths. Raise a weight to steer the picks.
local CARD_W = { CashMultiplier = 1, SpeedMultiplier = 1, CashPriceMultiplier = -1, InvestorBoostMultiplier = 0.5 }
local CARD_FOREVER = 1 -- one permanent-earner slot, survives every reset (~x10)
local CARD_EVOLUTION = 1.5 -- +1 evolution base: World 2's EvolutionMultiplier is ~x32
local CARD_COMPANION = 0.3 -- a companion card (Singularity) -- a collectible, not income

local CLICK_LIFT = 4 -- studs above a chunk to park at
local CLICK_NEAR = 12 -- studs that count as in range; the detectors say 16
local CLICK_SETTLE = 0.3 -- pinned before the first click after a hop
local CLICK_RATE = 0.3 -- between clicks; the server debounces per player, raise if picks miss
local CLICK_GAP = 1 -- between sweeps while chunks are ready
local CLICK_IDLE = 15 -- between sweeps once every chunk is picked
local CLICK_MISSES = 3 -- unconfirmed clicks in a row on another plot before it's parked...
local CLICK_PLOT_PARK = 120 -- ...for this long

local EXTRA_GAP = 10 -- companions / offline popup
local AFK_BEAT = 60 -- synthetic click this often; the idle kick is at 20 min
local REJOIN_DELAY = 3 -- after an ErrorPrompt, before rejoining
local WATCHDOG = 25 -- seconds without the breadcrumb moving before we say where we are
local DASH_GAP = 1

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local player = Players.LocalPlayer

if getgenv and getgenv().sellLemonsW2Stop then
	getgenv().sellLemonsW2Stop() -- re-running must not stack a second panel or loop
end

local function log(msg)
	print("[oxygen] " .. msg)
end

local pending -- last line a loop wants on the status row; drained on Heartbeat
local function say(msg)
	pending = msg
end

local mark, markAt = "idle", os.clock()
local function step(what)
	mark, markAt = what, os.clock()
end

-- pcall doesn't bound a yield: an InvokeServer that never returns parks the thread for good,
-- which looks exactly like a dead loop. Fire on another thread and give up on a clock.
-- Returns the packed results, or nil on timeout.
local function callTimed(remote, timeout, ...)
	if not remote then
		return nil
	end
	local args = table.pack(...)
	local done, res
	task.spawn(function()
		local ok, a, b, c = pcall(function()
			return remote:InvokeServer(table.unpack(args, 1, args.n))
		end)
		res = ok and { a, b, c } or false
		done = true
	end)
	local deadline = os.clock() + (timeout or CALL_TIMEOUT)
	repeat
		task.wait()
	until done or os.clock() > deadline
	return done and res or nil
end

-- Waits for fn() to go truthy; the confirm for every remote here is the world moving.
local function waitFor(fn, timeout)
	local deadline = os.clock() + timeout
	repeat
		local ok, yes = pcall(fn)
		if ok and yes then
			return true
		end
		task.wait()
	until os.clock() > deadline
	return false
end

-- world ----------------------------------------------------------------------
-- The game's own shared modules, required rather than copied: prices, order, the card
-- catalogue and the Huge maths all move with a balance patch.
local function shared(...)
	local ok, mod = pcall(function(...)
		local at = ReplicatedStorage
		for _, name in ipairs({ ... }) do
			at = at:WaitForChild(name, 10)
		end
		return require(at)
	end, ...)
	return ok and type(mod) == "table" and mod or nil
end

local Balance = shared("Balance")
local Config = shared("Config")
local Huge = shared("Modules", "Huge")
local LocalTycoon = shared("Modules", "Tycoon", "LocalTycoon")
local Catalog = shared("Config", "InversionCardCatalog")
local Weather = shared("Config", "Weather")
local PremiumPurchasesCls = shared("Modules", "Player", "PremiumPurchases")

local C = {}
for name, path in pairs({
	Analyzer = "TycoonAnalyzer",
	Balances = "TycoonBalances",
	Powers = "TycoonPowers",
	Purchases = "TycoonPurchases",
	Rebirth = "TycoonRebirth",
	Evolution = "TycoonEvolution",
	Ascension = "TycoonAscension",
	Inversion = "TycoonInversion",
	Offline = "TycoonOfflineIncome",
	Income = "TycoonIncome",
}) do
	C[name] = shared("Modules", "Tycoon", "Component", path)
end

if not (Balance and Config and Huge and LocalTycoon and Catalog and C.Inversion) then
	warn("[oxygen] this isn't Sell Lemons, or the client hasn't booted")
	return
end
-- IsEnabled is the game's own world check; World 1 has the same modules and no inversions
if not C.Inversion.IsEnabled() then
	warn("[oxygen] this is World 1 -- run sell_lemons.lua there")
	return
end

local tycoon
do
	local deadline = os.clock() + BOOT_WAIT
	repeat
		tycoon = LocalTycoon.get()
		if not tycoon then
			task.wait(0.2)
		end
	until tycoon or os.clock() > deadline
	if not tycoon then
		warn("[oxygen] no local Tycoon after " .. BOOT_WAIT .. "s -- rejoin, or you don't own a plot yet")
		return
	end
	pcall(function()
		tycoon:WaitForLoaded()
	end)
end

-- GetComponent maps a shared base class to the concrete client one, which is what the
-- game's own UI does.
local function comp(name)
	local ok, got = pcall(function()
		return tycoon:GetComponent(C[name])
	end)
	return ok and got or nil
end

local analyzer = comp("Analyzer")
if not analyzer then
	warn("[oxygen] no TycoonAnalyzer -- the tycoon never finished mounting")
	return
end
pcall(function()
	analyzer:WaitForLoaded()
end)
local balances = comp("Balances")
local powers = comp("Powers")
local purchased = comp("Purchases")
local rebirth = comp("Rebirth")
local evolution = comp("Evolution")
local ascension = comp("Ascension") -- still the "all purchases bought" gauge in World 2
local inversion = comp("Inversion")
local offline = comp("Offline")
local income = comp("Income")

local tyRemotes = tycoon.Remotes
local warned = {}
local function tyRF(name)
	local inst = tyRemotes and tyRemotes:FindFirstChild(name)
	if not inst and not warned[name] then
		warned[name] = true
		warn("[oxygen] no remote named " .. name .. " -- the game renamed it")
	end
	return inst
end

-- Huge is log10 all the way down: multiply is +, and plain <= compares. Every balance stays
-- in that space; converting out of it overflows.
local HZERO = Huge.zero
local function money(v)
	return v == nil and "-" or table.concat({ Huge.formatShort(v, "Φ", 2) }, " ")
end
local function plain(v)
	return v == nil and "-" or table.concat({ Huge.formatShort(v, "", 2) }, " ")
end
local function cash()
	return balances and balances:GetCash() or HZERO
end
local function researchers()
	return balances and balances:GetInvestors() or HZERO
end
local function get(obj, method, fallback)
	if not obj then
		return fallback
	end
	local ok, v = pcall(obj[method], obj)
	if ok and v ~= nil then
		return v
	end
	return fallback
end

local function char()
	local c = player.Character
	local hrp = c and c:FindFirstChild("HumanoidRootPart")
	return (hrp and c or nil), hrp
end

-- The buy fallback and the crystal sweep both move you; one claim so they can't teleport
-- each other mid-action. Returns whether it RAN; nothing yields between check and set.
local busy = false
local function claim(fn)
	if busy then
		return false
	end
	busy = true
	local ok, err = pcall(fn)
	busy = false
	if not ok then
		warn("[oxygen] claimed work failed: " .. tostring(err))
	end
	return true
end

local function hopToPos(pos)
	local c = char()
	if not (c and pos and pos.Magnitude > 1) then
		return false
	end
	return (pcall(function()
		c:PivotTo(CFrame.new(pos))
	end))
end

-- One ledger for every "the server keeps saying no" -- buys, upgrades, powers -- under a
-- prefix, so a dud steps aside for PARK_FOR instead of blocking everything behind it.
local misses, parked = {}, {}
local function isParked(key)
	local until_ = parked[key]
	if until_ and os.clock() > until_ then
		parked[key], misses[key] = nil, nil
		return false
	end
	return until_ ~= nil
end
local function strike(key)
	misses[key] = (misses[key] or 0) + 1
	if misses[key] >= PARK_AFTER then
		parked[key] = os.clock() + PARK_FOR
		log(("%s refused %d times -- stepping over it for %ds"):format(key, PARK_AFTER, PARK_FOR))
	end
end

local wakeHold = {}
-- A reset (ours or by hand) makes everything learned about the old tycoon wrong.
local function forgetTycoon()
	table.clear(wakeHold)
	table.clear(misses)
	table.clear(parked)
end

-- purchases ------------------------------------------------------------------
local ORDER = Balance.PurchaseOrder or {}
local TOTAL = #ORDER

-- Earner names strongest first; EarnerIncomes is each one's base income.
local EARNERS = {}
for name in pairs(Balance.EarnerIncomes or {}) do
	table.insert(EARNERS, name)
end
table.sort(EARNERS, function(a, b)
	return Balance.EarnerIncomes[a] > Balance.EarnerIncomes[b]
end)

local buy = { ahead = false, forever = true, cures = 0, hopFirst = false, count = 0, idle = false, n = 0 }

local function allPurchases()
	return get(analyzer, "GetPurchases", {})
end

local function isBought(p)
	return p.Instance:GetAttribute("Purchased") == true
end

local function purchaseCount()
	return get(purchased, "GetPurchasedCount", 0)
end

local function isPermanent(name)
	local ok, bought, perm = pcall(purchased.IsPurchased, purchased, name)
	return ok and bought and perm or false
end

-- Free permanent slots: what the game's own perma-buy toggle counts (Forever Purchase
-- products + the Forever card's capacity, minus what's already permanent).
local function foreverSlots()
	local ok, n = pcall(function()
		return ascension:GetAscensionPermanentPurchasesRemaining() + inversion:GetForeverCapacity()
	end)
	return ok and n or 0
end

-- The earners the free slots are for: the strongest ones not yet permanent, one per slot. An
-- earner reached in the order while it's in this set is bought permanently.
local function foreverTargets()
	local set, slots = {}, buy.forever and foreverSlots() or 0
	for _, name in ipairs(EARNERS) do
		if slots <= 0 then
			break
		end
		if not isPermanent(name) then
			set[name], slots = true, slots - 1
		end
	end
	return set
end

-- The confirm is the button's Purchased attribute, never the return value. remoteBuy stays
-- false (true spends a Buy Next use); perm is the forever slot.
-- true = bought; false = the server ANSWERED and BUY_GRACE later it still isn't; nil = no
-- answer yet (lag). Reading a slow reply as a refusal is what used to flip hop mode on.
local function fire(p, perm)
	local rem = p.Instance:FindFirstChild("Purchase")
	if not rem then
		return nil
	end
	local answeredAt
	task.spawn(function()
		pcall(rem.InvokeServer, rem, false, perm)
		answeredAt = os.clock()
	end)
	local deadline = os.clock() + CALL_TIMEOUT
	repeat
		if isBought(p) then
			return true
		end
		if answeredAt and os.clock() - answeredAt > BUY_GRACE then
			return false
		end
		task.wait()
	until os.clock() > deadline
	return isBought(p) or nil
end

local function hopOnto(p)
	local btn = p.Instance:FindFirstChild("Button", true) or p.Instance.PrimaryPart
	if not (btn and btn:IsA("BasePart") and hopToPos(btn.Position + Vector3.new(0, 4, 0))) then
		return false
	end
	task.wait(HOP_SETTLE)
	return true
end

-- true bought, false refused (count it), nil not a verdict (lag, a cash race, or the other
-- mover held the claim) -- nil is never struck and never counts toward hop mode.
local function buyOne(p, perm, price)
	step("buy " .. p.Name)
	buy.n = buy.n + 1
	-- Hop mode isn't a life sentence: every HOP_PROBE-th buy tries from here first.
	if not buy.hopFirst or buy.n % HOP_PROBE == 0 then
		local got = fire(p, perm)
		if got then
			if buy.hopFirst then
				log("remote buys land again -- back to buying from where you stand")
			end
			buy.hopFirst, buy.cures = false, 0
			return true
		end
		-- Refused while we can no longer afford it: the upgrade loop or a payout race took
		-- the cash between our check and the server's. Not distance -- the next pass retries.
		if got == nil or not (price <= cash()) then
			return nil
		end
	end
	local got, cured
	if not claim(function()
		if isBought(p) then
			got = true -- the first call landed late; nothing to cure
			return
		end
		if hopOnto(p) then
			got = fire(p, perm)
			cured = got == true
		end
	end) then
		return nil
	end
	-- Only a refusal the hop CURED says the server range-checks, and only HOP_CURES of them
	-- in a row -- one remote success resets the count.
	if cured and not buy.hopFirst then
		buy.cures = buy.cures + 1
		if buy.cures >= HOP_CURES then
			buy.hopFirst = true
			log(("%d buys in a row only landed up close -- hopping to buttons, re-trying remote every %d"):format(HOP_CURES, HOP_PROBE))
		end
	end
	return got
end

-- The next thing to buy and its price; nil item when saving (third return = what for) or
-- when the tycoon is complete (all nil) -- which is exactly the inversion condition.
local function nextBuy()
	local map = allPurchases()
	local blocked, blockedPrice
	for _, name in ipairs(ORDER) do
		local p = map[name]
		if p and p:IsEnabled() and not isBought(p) and not isParked(name) then
			local ok, price = pcall(p.GetPrice, p)
			price = ok and price or nil
			if price and price <= cash() then
				return p, price
			end
			if not blocked then
				blocked, blockedPrice = p, price
			end
			if not buy.ahead then
				break -- in order only: save for this one
			end
		end
	end
	return nil, blockedPrice, blocked
end

-- upgrades -------------------------------------------------------------------
-- A planner, not a picker. Each pass splits the spendable cash into chunks (one stack each)
-- and hands every chunk to whichever earner the mode scores highest AT ITS PLANNED LEVEL,
-- then fires every earner's plan at once: each earner has its own Upgrade remote, and the
-- game's own hold-to-upgrade button already keeps several in flight. One earner's chunks go
-- in order (the server prices a level off the current one); different earners run in parallel.
--
-- "Best income per Φ" scores a chunk by the income/s it adds over its price. Income is
-- value x TycoonIncome.getCountMultiplier(count) / interval, so k more levels add
-- income * (M(c+k) - M(c)) / M(c). Scoring at the planned level is what spreads the cash:
-- the leader's next chunk costs more and adds relatively less, so the others get their turn
-- exactly when they become the better buy -- no quota -- and a fresh earner (level 0, tiny
-- price, big income) jumps the queue by itself.
-- ponytail: assumes a stream's Count is level + 1 (checked against three earners' shown
-- incomes); a manual stream only counts as earning while Auto wake is on.
local UP_MODES = { "Best income per Φ", "Cheapest first", "Strongest earner first" }
local upMode = UP_MODES[1]
local wakeLoop -- the wake looper, assigned below; a manual stream only earns while it runs

-- Balance.EarnerIncomes order: 1 = the strongest earner
local EARNER_RANK = {}
for i, name in ipairs(EARNERS) do
	EARNER_RANK[name] = i
end

local STACK = (Config.Powers.UpgradeStack or {}).Bonuses or {}

local function stackSize()
	local ok, lvl = pcall(powers.GetSelectedLevel, powers, "UpgradeStack")
	return ok and STACK[lvl] or 1
end

-- Higher is better; nil = don't spend on this chunk. Each mode is compared only with itself.
local function chunkScore(mode, r, price, count)
	if mode == UP_MODES[2] then
		return Huge.divide(Huge.one, price)
	elseif mode == UP_MODES[3] then
		return -(EARNER_RANK[r.name] or 99)
	end
	if r.idle or not (HZERO < r.inc) then
		return nil -- earns nothing right now, so an upgrade adds nothing
	end
	local ok, s = pcall(function()
		local M, c = C.Income.getCountMultiplier, r.c + r.planned
		local added = Huge.divide(Huge.subtract(M(c + count, r.name), M(c, r.name)), M(r.c, r.name))
		return Huge.divide(Huge.multiply(r.inc, added), price)
	end)
	return ok and s or nil
end

-- Returns one row per earner with its planned calls; reserve = cash to leave alone.
local function planUpgrades(reserve, mode)
	local budget = cash()
	if reserve then
		if not (reserve < budget) then
			return {}
		end
		budget = Huge.subtract(budget, reserve)
	end
	local stack = stackSize()
	local chunk = stack == math.huge and UP_CHUNK or stack
	local rows = {}
	for name, e in pairs(get(analyzer, "GetEarners", {})) do
		if e:IsEnabled() and not isParked("up:" .. name) then
			local ok, r = pcall(function()
				return {
					e = e,
					name = name,
					level = e:GetUpgradeLevel(),
					c = income:GetStreamCount(name),
					inc = income:GetAverageStreamIncome(name),
					idle = not income:IsStreamAutomatic(name) and not (wakeLoop and wakeLoop.on),
					planned = 0,
					calls = {},
				}
			end)
			if ok then
				table.insert(rows, r)
			end
		end
	end
	for _ = 1, UP_MAX_CHUNKS do
		local best, bestPrice, bestCount, bestScore
		for _, r in ipairs(rows) do
			-- The game's own solver, from the planned level, capped by what's left. Below MAX
			-- only a FULL stack counts -- the game's button never sends a partial one, so the
			-- server may not take it; at MAX it sends "whatever cash buys", so any size goes.
			local ok, price, count = pcall(r.e.GetUpgradePrice, r.e, r.level + r.planned, chunk, budget)
			local whole = stack == math.huge and (count or 0) > 0 or count == chunk
			if ok and price and whole and price <= budget then
				local s = chunkScore(mode, r, price, count)
				if s ~= nil and (bestScore == nil or bestScore < s) then
					best, bestPrice, bestCount, bestScore = r, price, count, s
				end
			end
		end
		if not best then
			break
		end
		budget = Huge.subtract(budget, bestPrice)
		best.planned = best.planned + bestCount
		table.insert(best.calls, bestCount)
	end
	-- the infinite stack takes an earner's whole plan in one call
	if stack == math.huge then
		for _, r in ipairs(rows) do
			if r.planned > 0 then
				r.calls = { r.planned }
			end
		end
	end
	return rows
end

-- Fires every earner's plan in parallel; the confirm is each level moving. Returns
-- { name = levels gained } for the ones that moved.
local function runPlan(rows, alive)
	local pending, gained, longest = 0, {}, 0
	for _, r in ipairs(rows) do
		if #r.calls > 0 then
			pending, longest = pending + 1, math.max(longest, #r.calls)
			task.spawn(function()
				for _, n in ipairs(r.calls) do
					if not alive() then
						break
					end
					local before = r.e:GetUpgradeLevel()
					local ok = pcall(r.e.UpgradeAsync, r.e, n)
					if not (ok and waitFor(function()
						return r.e:GetUpgradeLevel() > before
					end, BUY_TIMEOUT)) then
						strike("up:" .. r.name)
						break
					end
					misses["up:" .. r.name] = nil
					gained[r.name] = (gained[r.name] or 0) + (r.e:GetUpgradeLevel() - before)
				end
				pending = pending - 1
			end)
		end
	end
	-- a thread parked in a call that never returns is abandoned, not waited on forever
	local deadline = os.clock() + CALL_TIMEOUT + longest * BUY_TIMEOUT
	while pending > 0 and os.clock() < deadline do
		task.wait()
	end
	return gained
end

-- wake -----------------------------------------------------------------------
-- "Ready" is the game's own test, the one its Manage tile draws CLICK on: a manual stream
-- whose GetStreamEstimatedNextEarnTime is nil (never woken, or its interval has run out).
-- Read locally every sweep, so nothing we remember can go stale -- the old version trusted
-- the server's "seconds left" reply and could sit on a stream that read CLICK. Every ready
-- stream is woken at once, each on its own thread.
local wakeRemote = tyRF("WakeIncomeStream")
local wakeInflight = {}

local function streamReady(name)
	local ok, auto, left = pcall(function()
		return income:IsStreamAutomatic(name), (income:GetStreamEstimatedNextEarnTime(name))
	end)
	if not ok then
		-- can't tell manual from automatic: never click blind, an automatic stream needs none
		if not warned.stream then
			warned.stream = true
			warn("[oxygen] can't read income streams -- auto wake is doing nothing: " .. tostring(auto))
		end
		return false
	end
	return auto == false and left == nil -- automatic (Manager bought): never clicked
end

-- Returns how many wakes it sent.
local function wakeSweep()
	if not wakeRemote then
		return 0
	end
	local sent, now = 0, os.clock()
	for name, e in pairs(get(analyzer, "GetEarners", {})) do
		if e:IsEnabled() and (wakeHold[name] or 0) <= now and not wakeInflight[name] and streamReady(name) then
			wakeInflight[name], sent = true, sent + 1
			task.spawn(function()
				local r = callTimed(wakeRemote, 4, name)
				wakeInflight[name] = nil
				-- a paid wake needs a moment for the stream's new SyncTime to replicate; a
				-- refused one means our clock and the server's disagree -- back off either way
				wakeHold[name] = os.clock() + (r and r[1] and WAKE_SETTLE or WAKE_HOLD)
			end)
		end
	end
	return sent
end

-- powers ---------------------------------------------------------------------
-- Config.Powers[name].Prices is a researcher ladder (not cash, not Robux). Jetpack exists
-- only here and the orchard's AutoFruit only in World 1; isAvailableInCurrentWorld knows.
local POWER_NAMES = {}
for name in pairs(Config.Powers or {}) do
	local ok, here = pcall(C.Powers.isAvailableInCurrentWorld, name)
	if not ok or here then
		table.insert(POWER_NAMES, name)
	end
end
table.sort(POWER_NAMES, function(a, b)
	return ((Config.Powers[a].Display or {}).Order or 99) < ((Config.Powers[b].Display or {}).Order or 99)
end)
local wantPowers = { Manage = true, UpgradeStack = true, BuyNext = true }

local function powerLevel(name)
	local ok, lvl = pcall(powers.GetLevel, powers, name)
	return ok and lvl or 0
end

local function powerBuyOnce()
	if not powers then
		return false
	end
	local budget = Huge.multiply(researchers(), Huge.toHuge(POWER_SPEND))
	for _, name in ipairs(POWER_NAMES) do
		if wantPowers[name] and not isParked("pw:" .. name) then
			local lvl = powerLevel(name)
			local okM, max = pcall(powers.GetMaxLevel, powers, name)
			local okP, price = pcall(powers.GetUpgradePrice, powers, name)
			if okM and max and lvl < max and okP and price and price <= budget then
				step("power " .. name)
				task.spawn(function()
					pcall(powers.UpgradeAsync, powers, name)
				end)
				if waitFor(function()
					return powerLevel(name) > lvl
				end, BUY_TIMEOUT) then
					-- a fresh level does nothing until it's selected; nil = "use the max"
					pcall(powers.SelectLevel, powers, name, nil)
					misses["pw:" .. name] = nil
					return true, name, lvl + 1
				end
				strike("pw:" .. name)
				return false
			end
		end
	end
	return false
end

-- inversion cards ------------------------------------------------------------
-- How often each weather effect is up: its presets' share of the schedule's weights.
local weatherUp = {}
do
	local total = 0
	for _, p in pairs(Weather and Weather.Presets or {}) do
		total = total + p.Weight
	end
	for _, p in pairs(Weather and Weather.Presets or {}) do
		for _, fx in ipairs(p.Effects) do
			weatherUp[fx] = (weatherUp[fx] or 0) + p.Weight / total
		end
	end
end

-- log10 worth of one card. A weather card's multiplier only applies while its weather is up,
-- so it's worth its average: 1 + uptime * (m - 1). ponytail: cards scored one at a time --
-- two weather cards on the same effect multiply, which this undercounts a little.
local function cardScore(card, up)
	if type(card) ~= "table" then
		return -math.huge
	end
	local fx, s = card.Effects or {}, 0
	for key, w in pairs(CARD_W) do
		if fx[key] then
			s = s + w * math.log10(fx[key])
		end
	end
	if fx.WeatherEffect and fx.WeatherSpeedMultiplier then
		s = s + math.log10(1 + (up[fx.WeatherEffect] or 0) * (fx.WeatherSpeedMultiplier - 1))
	end
	s = s + (fx.ForeverCapacity or 0) * CARD_FOREVER + (fx.BonusEvolution or 0) * CARD_EVOLUTION
	if card.CompanionReward then
		s = s + CARD_COMPANION
	end
	return s
end

-- Indices (1-based, into ids) of the best n cards -- the shape ConfirmInversion takes.
local function pickCards(ids, n, cards, up)
	local order = {}
	for i in ipairs(ids) do
		table.insert(order, i)
	end
	table.sort(order, function(a, b)
		return cardScore(cards[ids[a]], up) > cardScore(cards[ids[b]], up)
	end)
	return { table.unpack(order, 1, math.min(n, #order)) }
end

do -- self-check: pure cash beats a wash, a rare weather card is worth its uptime, not its peak
	local cards = {
		Wash = { Effects = { CashPriceMultiplier = 0.5, CashMultiplier = 0.5 } },
		Home = { Effects = { CashMultiplier = 33.3 } },
		Storm = { Effects = { WeatherEffect = "Rain", WeatherSpeedMultiplier = 200 } },
	}
	assert(math.abs(cardScore(cards.Wash, {})) < 1e-9)
	assert(math.abs(cardScore(cards.Storm, { Rain = 0.07 }) - math.log10(1 + 0.07 * 199)) < 1e-9)
	local got = pickCards({ "Wash", "Home", "Storm" }, 2, cards, { Rain = 0.07 })
	assert(got[1] == 2 and got[2] == 3 and #got == 2)
end

local function cardName(id)
	local card = Catalog and Catalog.Cards[id]
	return card and card.DisplayName or tostring(id)
end

-- resets ---------------------------------------------------------------------
local resets = {
	rebirth = false, evolve = false, invert = false, ratio = RB_RATIO,
	done = { rebirth = 0, evolve = 0, invert = 0 },
	lastOffer = "none yet",
	busy = false, handled = {},
}

local function inversions()
	return get(inversion, "GetInversion", 0)
end
local function invertProgress()
	return get(ascension, "GetAscensionProgress", 0)
end

local function rebirthWorth()
	local pot = get(rebirth, "GetPotentialInvestors", HZERO)
	if pot < Huge.toHuge(1) then
		return false, pot
	end
	local have = researchers()
	-- log10 space: "pot >= have * ratio"
	return have <= HZERO or Huge.multiply(have, Huge.toHuge(math.max(resets.ratio, 0.0001))) <= pot, pot
end

-- Every reset has a cash-only default and a Robux route behind an optional trailing arg
-- (FreeRebirth / FreeEvolve products). We never pass it.
local function doReset(remoteName, counter)
	local rem = tyRF(remoteName)
	if not rem then
		return false
	end
	step(remoteName)
	local before = counter()
	task.spawn(function()
		pcall(rem.InvokeServer, rem)
	end)
	if waitFor(function()
		return counter() > before
	end, RESET_TIMEOUT) then
		forgetTycoon()
		return true
	end
	return false
end

local function thirdPick()
	local ok, n = pcall(function()
		return tycoon.Owner:GetComponent(PremiumPurchasesCls):GetAvailable("InversionThirdPick")
	end)
	return ok and n and n > 0
end

-- The offer is { Id, CardIds }; confirm takes the Id and the indices kept. The confirm is
-- the Inversion counter moving. `handled` stops the pushed offer (ShowInversionOffer) and our
-- own prepare from confirming the same deal twice.
local function confirmOffer(offer)
	if type(offer) ~= "table" or type(offer.CardIds) ~= "table" or offer.Id == nil or resets.handled[offer.Id] then
		return false, "no offer"
	end
	resets.handled[offer.Id] = true
	local picks = pickCards(offer.CardIds, thirdPick() and 3 or 2, Catalog.Cards, weatherUp)
	local names, kept = {}, {}
	for _, i in ipairs(picks) do
		kept[i] = true
	end
	for i, id in ipairs(offer.CardIds) do
		table.insert(names, (kept[i] and "[%s %.2f]" or "%s %.2f"):format(cardName(id), cardScore(Catalog.Cards[id], weatherUp)))
	end
	resets.lastOffer = table.concat(names, ", ")
	log("inversion offer: " .. resets.lastOffer)
	local before = inversions()
	step("confirm inversion")
	local r = callTimed(tyRF("ConfirmInversion"), CALL_TIMEOUT, offer.Id, picks)
	if waitFor(function()
		return inversions() > before
	end, RESET_TIMEOUT) then
		forgetTycoon()
		return true
	end
	return false, r and r[2] and tostring(r[2]) or "no answer"
end

local function invert()
	if resets.busy then
		return false, "already inverting"
	end
	resets.busy = true
	local ok, got, why = pcall(function()
		step("prepare inversion")
		local r = callTimed(tyRF("PrepareInversion"), CALL_TIMEOUT)
		if not (r and type(r[1]) == "table") then
			return false, r and r[2] and tostring(r[2]) or "no offer"
		end
		return confirmOffer(r[1])
	end)
	resets.busy = false
	if not ok then
		return false, tostring(got)
	end
	return got, why
end

-- While auto invert is on, the game's own card screen is muted (archetype D): our prepare
-- may make the server push the offer, and that screen locks your controls over a deal we
-- already answered. A pushed offer we didn't ask for (one left pending from a past session)
-- gets answered here. Muted BEFORE connecting ours, restored from stopAll.
local offerMute = { conns = {}, own = nil }
function offerMute.set(on)
	for _, c in ipairs(offerMute.conns) do
		pcall(c.Enable, c)
	end
	table.clear(offerMute.conns)
	if offerMute.own then
		offerMute.own:Disconnect()
		offerMute.own = nil
	end
	local rem = tyRemotes and tyRemotes:FindFirstChild("ShowInversionOffer")
	if not (on and rem) then
		return
	end
	if type(getconnections) == "function" then
		for _, c in ipairs(getconnections(rem.OnClientEvent)) do
			if pcall(c.Disable, c) then
				table.insert(offerMute.conns, c)
			end
		end
	end
	offerMute.own = rem.OnClientEvent:Connect(function(offer)
		if resets.busy then
			return
		end
		task.spawn(function()
			resets.busy = true
			local ok, got = pcall(confirmOffer, offer)
			resets.busy = false
			if ok and got then
				resets.done.invert = resets.done.invert + 1
				say("inverted (answered a pending offer)")
			end
		end)
	end)
end

-- crystals -------------------------------------------------------------------
-- The ice chunks on your plot carry the ClickFruit tag. A picked chunk keeps the tag and loses
-- its ClickFruitPart until it regrows -- the game's own picker tests exactly that -- so it's
-- both the "worth a hop" filter and the "did my click land" confirm.
--
-- Every plot has its own mounds, owned or empty, and anyone's chunks can be clicked -- so once
-- yours are picked the sweep tours the rest. A plot that doesn't pay (misses in a row) is
-- parked, so a server that only pays owners costs one visit per plot, not a loop of them.
local clickOk = type(fireclickdetector) == "function"
local crystal = { home = nil, idle = false, picked = 0, others = true }
local plotMiss = setmetatable({}, { __mode = "k" }) -- plot -> misses in a row
local plotPark = setmetatable({}, { __mode = "k" }) -- plot -> skip until (os.clock)

local function detector(chunk)
	local part = chunk:FindFirstChild("ClickFruitPart")
	return part and part:FindFirstChildWhichIsA("ClickDetector"), part
end

-- The plot a chunk sits on: the Tycoon-tagged ancestor (a shape, not a TycoonN path).
local function plotOf(chunk)
	local at = chunk.Parent
	while at and at ~= workspace do
		if at:HasTag("Tycoon") then
			return at
		end
		at = at.Parent
	end
	return workspace
end

-- Ready chunks as two lists: yours, and everyone else's (occupied and empty plots alike).
-- Only what's streamed in shows up; a far plot joins the tour once it replicates.
local function readyChunks()
	local own, others, mine = {}, {}, tycoon.Instance
	for _, chunk in ipairs(CollectionService:GetTagged("ClickFruit")) do
		local cd, part = detector(chunk)
		if cd and part.Position.Magnitude > 1 then
			local plot = plotOf(chunk)
			if plot == mine then
				table.insert(own, chunk)
			elseif crystal.others and (plotPark[plot] or 0) <= os.clock() then
				table.insert(others, chunk)
			end
		end
	end
	return own, others
end

-- Pin, don't hop-and-sleep: a single PivotTo drifts and the range check is live the whole
-- time. nil = no character, false = the server put us back.
local function pin(target)
	local c, hrp = char()
	if not c then
		return nil
	end
	pcall(c.PivotTo, c, CFrame.new(target))
	return (hrp.Position - target).Magnitude <= CLICK_NEAR
end

local function holdAt(target, secs)
	local deadline = os.clock() + secs
	repeat
		if pin(target) == nil then
			return nil
		end
		task.wait()
	until os.clock() > deadline
	return pin(target)
end

local function crystalSweep(alive)
	local _, hrp = char()
	if not (clickOk and hrp) then
		return
	end
	crystal.home = crystal.home or hrp.Position
	local own, others = readyChunks()
	crystal.idle = #own + #others == 0
	if crystal.idle then
		say("no crystals ready" .. (crystal.others and " on any plot" or " on your plot") .. " -- waiting for them to regrow")
		return
	end
	local at, n, mine = hrp.Position, 0, 0
	-- yours first, then the rest; nearest-first within each, so a mound goes in one hop
	for _, left in ipairs({ own, others }) do
		while #left > 0 and alive() do
			local bi, bd = 1, math.huge
			for i, chunk in ipairs(left) do
				local _, part = detector(chunk)
				local d = part and (part.Position - at).Magnitude or math.huge
				if d < bd then
					bi, bd = i, d
				end
			end
			local chunk = table.remove(left, bi)
			local plot = plotOf(chunk)
			local cd, part = detector(chunk)
			if cd and (plotPark[plot] or 0) <= os.clock() then
				claim(function()
					step("crystal " .. chunk:GetFullName())
					local target = part.Position + Vector3.new(0, CLICK_LIFT, 0)
					if (target - at).Magnitude > CLICK_NEAR / 2 then
						if not holdAt(target, CLICK_SETTLE) then
							return -- put back or no character: don't remember a spot we never reached
						end
						at = target
					end
					pcall(fireclickdetector, cd, 0)
					holdAt(at, CLICK_RATE)
					if not detector(chunk) then
						n, plotMiss[plot] = n + 1, 0
						mine = mine + (left == own and 1 or 0)
					else
						plotMiss[plot] = (plotMiss[plot] or 0) + 1
						if plotMiss[plot] >= CLICK_MISSES and plot ~= tycoon.Instance then
							plotPark[plot], plotMiss[plot] = os.clock() + CLICK_PLOT_PARK, 0
							log(("%s isn't paying out -- skipping it for %ds"):format(plot.Name, CLICK_PLOT_PARK))
						end
					end
				end)
			end
		end
	end
	crystal.picked = crystal.picked + n
	say(("picked %d crystals (%d yours, %d on other plots)"):format(n, mine, n - mine))
end

-- extras ---------------------------------------------------------------------
-- Phone offer: a RemoteEvent both ways -- the server sends a number, we answer "Accept" /
-- "Raise". A raise can make the caller walk away, so raises are opt-in and per offer.
local phone = { conn = nil, raises = 0, seen = 0, taken = 0 }
function phone.set(on)
	if phone.conn then
		phone.conn:Disconnect()
		phone.conn = nil
	end
	local rem = tyRemotes and tyRemotes:FindFirstChild("PhoneOffer")
	if not (on and rem) then
		return
	end
	local raised = 0
	phone.conn = rem.OnClientEvent:Connect(function(v)
		if type(v) ~= "number" then
			raised = 0 -- offer ended
			return
		end
		phone.seen = phone.seen + 1
		if raised < phone.raises then
			raised = raised + 1
			rem:FireServer("Raise")
		else
			raised = 0
			phone.taken = phone.taken + 1
			rem:FireServer("Accept")
			say("phone offer accepted at " .. money(v))
		end
	end)
end

local function claimCompanions()
	local cfg, rem = player:FindFirstChild("Companions"), player:FindFirstChild("ClaimCompanion")
	local n = 0
	for _, entry in ipairs(cfg and rem and cfg:GetChildren() or {}) do
		local id = tonumber(entry.Name)
		if id and entry:GetAttribute("Discovered") and not entry:GetAttribute("Unlocked") then
			local r = callTimed(rem, 6, id)
			if r and r[1] then
				n = n + 1
			end
		end
	end
	return n
end

-- The offline cash is already paid server-side; this clears the popup that sits on the
-- window and holds the phone back. DoubleOfflineCash is a Robux product -- never called.
local function claimOffline()
	if get(offline, "GetUnclaimedOfflineTime", 0) > 0 then
		callTimed(tyRF("PlayerClaimed"), 6)
		return true
	end
	return false
end

-- Consumables already in the inventory only. Each has a Robux path; this never touches it --
-- GetAvailable is owned minus used.
local BOOST_REMOTE = { TimeCash = "UseTimeCash", TimedRateBoost = "UseTimedRateBoost", EarnerBoost = "UseEarnerBoost" }
local function useOwnedBoosts()
	local ok, pp = pcall(function()
		return tycoon.Owner:GetComponent(PremiumPurchasesCls)
	end)
	if not (ok and pp) then
		return 0
	end
	local used = 0
	for name, cfg in pairs(Config.Products or {}) do
		local remote = cfg.Consumed and BOOST_REMOTE[name:match("^(%a+)%d*$") or ""]
		local okA, have = pcall(pp.GetAvailable, pp, name)
		if remote and okA and (have or 0) > 0 then
			local r = callTimed(tyRF(remote), 6, name)
			used = used + (r and r[1] and 1 or 0)
		end
	end
	return used
end

-- loops ----------------------------------------------------------------------
-- A generation counter per loop, in the loop's own table (a shared one keeps only the newest
-- thread alive). Only the current generation may end itself; onExit runs when the switch drops.
local loops = {}
local function looper(name, body, gapFn, onExit)
	local L = { name = name, on = false, gen = 0, inBody = false }
	function L.set(on)
		L.on = on
		L.gen = L.gen + 1
		if not on then
			if onExit then
				task.spawn(onExit)
			end
			return
		end
		local mine = L.gen
		task.spawn(function()
			local function alive()
				return L.on and L.gen == mine
			end
			while alive() do
				L.inBody = true
				local ok, err = pcall(body, alive)
				L.inBody = false
				if not ok then
					warn(("[oxygen] %s loop: %s"):format(name, tostring(err)))
				end
				if alive() then
					task.wait(gapFn())
				end
			end
		end)
	end
	table.insert(loops, L)
	return L
end

local stats = { bought = 0, forever = 0, upgraded = 0, woke = 0, powered = 0 }
local upFirst = true -- upgrades leave the next purchase's price alone

local buyLoop = looper("buy", function()
	local have = purchaseCount()
	if have < buy.count then
		forgetTycoon() -- the count dropping is a reset, whoever did it
	end
	buy.count = have
	local p, price, blocked = nextBuy()
	buy.idle = not p
	if p then
		local perm = foreverTargets()[p.Name] == true
		local got = buyOne(p, perm, price)
		if got then
			misses[p.Name] = nil
			stats.bought = stats.bought + 1
			stats.forever = stats.forever + (perm and 1 or 0)
			say(("bought %s%s for %s"):format(p.DisplayName or p.Name, perm and " FOREVER" or "", money(price)))
		elseif got == false then
			strike(p.Name)
		end
	elseif blocked then
		-- The cash has to come from somewhere: right after a reset that's the first earner,
		-- which is manual until its Manager lands. Server-paced, so free when all run.
		stats.woke = stats.woke + wakeSweep()
		say(("saving for %s -- %s"):format(blocked.DisplayName or blocked.Name, money(price)))
	else
		say("tycoon complete -- ready to invert")
	end
end, function()
	return buy.idle and BUY_IDLE or BUY_GAP
end)

local upLoop = looper("upgrade", function(alive)
	local reserve
	if upFirst and buyLoop.on then -- only while someone is spending the reserve
		local _, price = nextBuy()
		reserve = price
	end
	step("upgrade plan")
	local gained = runPlan(planUpgrades(reserve, upMode), alive)
	local parts = {}
	for name, n in pairs(gained) do
		stats.upgraded = stats.upgraded + n
		table.insert(parts, ("%s +%d"):format(name, n))
	end
	if #parts > 0 then
		table.sort(parts)
		say("upgraded " .. table.concat(parts, ", "))
	end
end, function()
	return UP_GAP
end)

wakeLoop = looper("wake", function()
	stats.woke = stats.woke + wakeSweep()
end, function()
	return WAKE_GAP
end)

local powerLoop = looper("power", function()
	local ok, name, lvl = powerBuyOnce()
	if ok then
		stats.powered = stats.powered + 1
		say(("power %s -> level %d"):format(name, lvl))
	end
end, function()
	return POWER_GAP
end)

local resetLoop = looper("reset", function()
	local prog = invertProgress()
	if resets.invert and prog >= 1 then
		local ok, why = invert()
		resets.done.invert = resets.done.invert + (ok and 1 or 0)
		say(ok and ("inverted -- kept " .. resets.lastOffer) or ("invert refused: " .. tostring(why)))
		return
	end
	-- Near the finish, hold rebirth/evolve for the inversion -- but the clock restarts on each
	-- new purchase, so a climb that has stalled lets them go.
	if resets.invert then
		if prog < INVERT_HOLD then
			resets.holdProg = nil
		elseif prog > (resets.holdProg or -1) then
			resets.holdProg, resets.holdAt = prog, os.clock()
		end
		local stalled = math.floor(os.clock() - (resets.holdAt or 0))
		if resets.holdProg and stalled < INVERT_STALL then
			say(("holding rebirth/evolve for inversion -- %.0f%% bought, %ds idle of %d"):format(prog * 100, stalled, INVERT_STALL))
			return
		end
	end
	if resets.evolve and get(evolution, "GetEvolutionProgress", 0) >= 1 then
		local ok = doReset("Evolve", function()
			return get(evolution, "GetTotalEvolves", 0)
		end)
		resets.done.evolve = resets.done.evolve + (ok and 1 or 0)
		say(ok and "evolved" or "evolve refused")
		return
	end
	if resets.rebirth then
		local worth, pot = rebirthWorth()
		if worth then
			local ok = doReset("Rebirth", function()
				return get(rebirth, "GetTotalRebirths", 0)
			end)
			resets.done.rebirth = resets.done.rebirth + (ok and 1 or 0)
			say(ok and ("rebirthed for " .. plain(pot) .. " researchers") or "rebirth refused")
		end
	end
end, function()
	return RESET_GAP
end)

local crystalLoop = looper("crystals", crystalSweep, function()
	return crystal.idle and CLICK_IDLE or CLICK_GAP
end, function()
	-- wait out a click in flight, then take you back to where you were standing
	while busy do
		task.wait()
	end
	if crystal.home then
		hopToPos(crystal.home)
		crystal.home = nil
	end
end)

local extraLoop = looper("extras", function()
	pcall(claimOffline)
	local ok, n = pcall(claimCompanions)
	if ok and n > 0 then
		say(("claimed %d companion%s"):format(n, n == 1 and "" or "s"))
	end
end, function()
	return EXTRA_GAP
end)

-- anti-afk -------------------------------------------------------------------
-- The nudge stops the idle kick (VirtualUser, plus VirtualInputManager for clients that
-- ignore it); the rejoin covers what a nudge can't -- every disconnect ends in an
-- ErrorPrompt. CoreGui connections teardown can't reach, so every handler checks afk.on.
--
-- But not every ErrorPrompt is a disconnect: a failed teleport draws one too, and rejoining
-- on THAT fails the same way and draws another -- a loop. So a rejoin needs the connection to
-- actually be gone (no ClientReplicator) and no teleport failure in the last few seconds.
--
-- And World 2 refuses any teleport the client starts ("Cannot teleport without a valid
-- teleport token") -- only the game's server may send you there. So a rejoin goes to World 1,
-- the root place anyone may join, and queue_on_teleport has the game's own PlaceService.Teleport
-- send you on to World 2 once your profile has loaded. It's a public World 2 server; nothing
-- on the client can pick which one.
local PlaceSvc = shared("Modules", "Shared", "PlaceService")
local ROOT_PLACE = PlaceSvc and PlaceSvc.Destinations and PlaceSvc.Destinations.Main and PlaceSvc.Destinations.Main.PlaceId
	or 79268393072444 -- World 1, from the dump's PlaceService
local HOP_BACK = [[
if not game:IsLoaded() then game.Loaded:Wait() end
local core = game:GetService("ReplicatedStorage"):WaitForChild("Core", 60)
local rr = core and core:WaitForChild("RemoteRequest", 60)
rr = rr and rr:WaitForChild("PlaceService.Teleport", 60)
task.wait(15) -- the server says no until the profile has loaded
for _ = 1, 5 do
	local ok, yes = pcall(rr.InvokeServer, rr, "World2")
	if ok and yes then break end
	task.wait(10)
end
]]
local afk = { on = false, gen = 0, conns = {}, tpFail = -math.huge, rejoining = false }

function afk.offline()
	local ok, gone = pcall(function()
		local nc = game:FindService("NetworkClient")
		return not (nc and nc:FindFirstChildWhichIsA("ClientReplicator"))
	end)
	return not ok or gone -- can't tell: the teleport-failure window still guards the loop
end

function afk.rejoin()
	if afk.rejoining then
		return
	end
	afk.rejoining = true
	warn("[oxygen] disconnected -- rejoining via World 1 in " .. REJOIN_DELAY .. "s")
	task.wait(REJOIN_DELAY)
	if game.PlaceId ~= ROOT_PLACE and type(queue_on_teleport) == "function" then
		pcall(queue_on_teleport, HOP_BACK)
	end
	pcall(function()
		game:GetService("TeleportService"):Teleport(ROOT_PLACE, player)
	end)
	task.delay(30, function()
		afk.rejoining = false -- a teleport that went nowhere may try again
	end)
end
function afk.nudge()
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
function afk.set(on)
	afk.gen = afk.gen + 1
	afk.on = on
	for _, c in ipairs(afk.conns) do
		pcall(c.Disconnect, c)
	end
	table.clear(afk.conns)
	if not on then
		return
	end
	local mine = afk.gen
	local function alive()
		return afk.on and afk.gen == mine
	end
	table.insert(afk.conns, player.Idled:Connect(afk.nudge))
	table.insert(afk.conns, game:GetService("TeleportService").TeleportInitFailed:Connect(function(who)
		if who == player then
			afk.tpFail = os.clock()
		end
	end))
	task.spawn(function()
		local overlay
		pcall(function()
			overlay = game:GetService("CoreGui"):WaitForChild("RobloxPromptGui", 10):WaitForChild("promptOverlay", 10)
		end)
		if overlay and alive() then
			table.insert(afk.conns, overlay.ChildAdded:Connect(function(child)
				if child.Name ~= "ErrorPrompt" or not alive() then
					return
				end
				task.wait(0.5) -- let a TeleportInitFailed land first
				if alive() and os.clock() - afk.tpFail > 5 and afk.offline() then
					afk.rejoin()
				end
			end))
		end
		while alive() do
			task.wait(AFK_BEAT)
			if alive() then
				afk.nudge()
			end
		end
	end)
end

-- A separate thread: a loop parked in a yield can't report that it is.
local dogGen = 0
local function startDog()
	dogGen = dogGen + 1
	local mine = dogGen
	task.spawn(function()
		while dogGen == mine do
			local working = false
			for _, l in ipairs(loops) do
				working = working or (l.on and l.inBody)
			end
			if working and os.clock() - markAt > WATCHDOG then
				warn(("[oxygen] stuck %ds at: %s"):format(math.floor(os.clock() - markAt), mark))
				markAt = os.clock()
			end
			task.wait(5)
		end
	end)
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window = panel({
	game = "Sell Lemons: World 2", -- fallback until the live name lands
	folder = "SellLemonsW2", -- never rename: saved configs orphan
	size = UDim2.fromOffset(540, 440),
})
if not Window then
	return -- panel.lua already said why
end

-- WindUI hands a Multi dropdown a list, a map or the row tables depending on the build;
-- normalise into a set we own.
local function ticked(v)
	local set = {}
	for k, val in pairs(type(v) == "table" and v or {}) do
		if type(k) == "number" then
			local name = type(val) == "table" and (val.Title or val.Value) or val
			if type(name) == "string" then
				set[name] = true
			end
		elseif val == true then
			set[k] = true
		end
	end
	return set
end

do
	local Main = Window:Tab({ Title = "大亨", Icon = "solar:home-2-bold" })

	local Build = Main:Section({ Title = "建造", Icon = "solar:hammer-bold", Box = true, BoxBorder = true, Opened = true })
	Build:Toggle({
		Title = "自动购买",
		Desc = "Each button's own Purchase remote, in the game's Buy Next order -- no walking",
		Value = false,
		Callback = function(on)
			buyLoop.set(on)
		end,
	})
	Build:Toggle({
		Title = "永远花在最高收益槽位",
		Desc = "Free slots from the Forever Purchase card; the strongest earner not yet permanent gets each one",
		Value = buy.forever,
		Callback = function(on)
			buy.forever = on
		end,
	})
	Build:Toggle({
		Title = "受阻时乱序购买",
		Desc = "Off: save for the next item in the game's own order, which puts income first",
		Value = buy.ahead,
		Callback = function(on)
			buy.ahead = on
		end,
	})
	Build:Toggle({
		Title = "自动升级收益单位",
		Desc = "Plans a batch each pass and upgrades every earner in it at once; stack size from Stack Upgrade",
		Value = false,
		Callback = function(on)
			upLoop.set(on)
		end,
	})
	Build:Dropdown({
		Title = "升级顺序",
		Values = UP_MODES,
		Value = upMode,
		Callback = function(v)
			if table.find(UP_MODES, v) then
				upMode = v
			end
		end,
	})
	Build:Toggle({
		Title = "优先购买",
		Desc = "Upgrades only spend cash above the next purchase's price",
		Value = upFirst,
		Callback = function(on)
			upFirst = on
		end,
	})
	Build:Toggle({
		Title = "自动唤醒收益",
		Desc = "Wakes every earner without a Manager, paced by the server's own timer",
		Value = false,
		Callback = function(on)
			wakeLoop.set(on)
		end,
	})

	local Power = Main:Section({ Title = "能力", Icon = "solar:bolt-circle-bold", Box = true, BoxBorder = true, Opened = false })
	Power:Toggle({
		Title = "自动购买能力",
		Desc = "Paid in researchers; a level is bought only while it costs at most half of them",
		Value = false,
		Callback = function(on)
			powerLoop.set(on)
		end,
	})
	local start = {}
	for _, name in ipairs(POWER_NAMES) do
		if wantPowers[name] then
			table.insert(start, name)
		end
	end
	Power:Dropdown({
		Title = "哪些能力",
		Values = POWER_NAMES,
		Multi = true,
		AllowNone = true,
		Value = start,
		Callback = function(v)
			table.clear(wantPowers)
			for name in pairs(ticked(v)) do
				wantPowers[name] = true
			end
		end,
	})

	local Reset = Main:Section({ Title = "重置", Icon = "solar:refresh-circle-bold", Box = true, BoxBorder = true, Opened = false })
	Reset:Toggle({
		Title = "自动反转",
		Desc = "Once every purchase is bought: deal the cards, keep the best two by the card score (see header)",
		Value = false,
		Callback = function(on)
			resets.invert = on
			offerMute.set(on)
			resetLoop.set(resets.invert or resets.evolve or resets.rebirth)
		end,
	})
	Reset:Toggle({
		Title = "自动进化",
		Value = false,
		Callback = function(on)
			resets.evolve = on
			resetLoop.set(resets.invert or resets.evolve or resets.rebirth)
		end,
	})
	Reset:Toggle({
		Title = "自动重生",
		Value = false,
		Callback = function(on)
			resets.rebirth = on
			resetLoop.set(resets.invert or resets.evolve or resets.rebirth)
		end,
	})
	Reset:Input({
		Title = "按 x 研究员重生",
		Desc = "Rebirth once it would pay this many times what you have (1 = double them)",
		Value = tostring(RB_RATIO),
		Placeholder = "1",
		Callback = function(v)
			local n = tonumber(v)
			if n and n > 0 then
				resets.ratio = n
			end
		end,
	})

	local Extra = Main:Section({ Title = "其他", Icon = "solar:star-bold", Box = true, BoxBorder = true, Opened = false })
	Extra:Toggle({
		Title = "自动拾取水晶",
		Desc = clickOk and "Hops over each ice chunk, one click at a time -- yours first; puts you back after"
			or "needs fireclickdetector -- your executor hasn't got it",
		Value = false,
		Callback = function(on)
			crystalLoop.set(on and clickOk)
		end,
	})
	Extra:Toggle({
		Title = "其他地块的水晶也要",
		Desc = "Every other plot's mounds, occupied or empty, after yours; a plot that doesn't pay is skipped for 2 min",
		Value = crystal.others,
		Callback = function(on)
			crystal.others = on
		end,
	})
	Extra:Toggle({
		Title = "接受电话邀请",
		Value = false,
		Callback = function(on)
			phone.set(on)
		end,
	})
	Extra:Input({
		Title = "每次报价提升",
		Desc = "Ask for more this many times first -- the caller can walk away instead",
		Value = "0",
		Placeholder = "0",
		Callback = function(v)
			phone.raises = math.max(0, math.floor(tonumber(v) or 0))
		end,
	})
	Extra:Toggle({
		Title = "领取伙伴+离线弹窗",
		Value = false,
		Callback = function(on)
			extraLoop.set(on)
		end,
	})
	Extra:Button({
		Title = "使用已有增益",
		Desc = "Time cash / speed boosts already in your inventory -- never buys one",
		Callback = function()
			task.spawn(function()
				say(("used %d owned boost(s)"):format(useOwnedBoosts()))
			end)
		end,
	})
	Extra:Toggle({
		Title = "防挂机 + 重新进入",
		Value = true,
		Callback = function(on)
			afk.set(on)
		end,
	})
end

-- Loop threads lose the capability to write to the panel after their first yield, so they
-- leave text in upvalues and Heartbeat (our own identity) writes it.
local Stats = Window:Tab({ Title = "统计", Icon = "solar:chart-bold" })
local statsSec = Stats:Section({ Title = "仪表盘", Icon = "solar:chart-2-bold", Box = true, BoxBorder = true, Opened = true })
local status = statsSec:Paragraph({ Title = "状态", Desc = "idle" })
local ROWS = { "Tycoon", "Resets", "Cards", "Session" }
local dashRow, dashText = {}, {}
for _, title in ipairs(ROWS) do
	dashRow[title] = statsSec:Paragraph({ Title = title, Desc = "reading..." })
end

local drain = RunService.Heartbeat:Connect(function()
	for title, text in pairs(dashText) do
		dashText[title] = nil
		pcall(dashRow[title].SetDesc, dashRow[title], text)
	end
	if pending then
		local msg = pending
		pending = nil
		pcall(status.SetDesc, status, msg)
	end
end)

local builders = {
	Tycoon = function()
		local p, price, blocked = nextBuy()
		local nxt = p and (p.DisplayName or p.Name) or blocked and (blocked.DisplayName or blocked.Name)
		return table.concat({
			("cash %s   researchers %s"):format(money(cash()), plain(researchers())),
			("purchases %d/%d   next %s %s"):format(purchaseCount(), TOTAL, nxt or "-", nxt and money(price) or ""),
			("forever slots free %d%s"):format(foreverSlots(), buy.hopFirst and "   buys hop to buttons" or ""),
		}, "\n")
	end,
	Resets = function()
		local evo = get(evolution, "GetEvolutionProgress", 0)
		return table.concat({
			("rebirths %d   potential %s researchers"):format(get(rebirth, "GetTotalRebirths", 0), plain(get(rebirth, "GetPotentialInvestors", HZERO))),
			("evolution %d (%.0f%% to next)"):format(get(evolution, "GetEvolution", 0), evo * 100),
			("inversions %d (%.0f%% bought)"):format(inversions(), invertProgress() * 100),
		}, "\n")
	end,
	Cards = function()
		local owned = {}
		for id, n in pairs(get(inversion, "GetCardCounts", {})) do
			if n > 0 then
				table.insert(owned, ("%s x%d"):format(cardName(id), n))
			end
		end
		table.sort(owned)
		return ("owned: %s\nlast offer: %s"):format(#owned > 0 and table.concat(owned, ", ") or "none", resets.lastOffer)
	end,
	Session = function()
		local on = {}
		for _, l in ipairs(loops) do
			if l.on then
				table.insert(on, l.name)
			end
		end
		return table.concat({
			("bought %d (%d forever)   upgrades %d   wakes %d   powers %d"):format(stats.bought, stats.forever, stats.upgraded, stats.woke, stats.powered),
			("rebirths %d   evolves %d   inversions %d   crystals %d   phone %d/%d"):format(
				resets.done.rebirth, resets.done.evolve, resets.done.invert, crystal.picked, phone.taken, phone.seen),
			("running: %s   at: %s"):format(#on > 0 and table.concat(on, ", ") or "nothing", mark),
		}, "\n")
	end,
}

local dashGen = 0
local function startDash()
	dashGen = dashGen + 1
	local mine = dashGen
	task.spawn(function()
		while dashGen == mine do
			for title, build in pairs(builders) do
				local ok, text = pcall(build)
				dashText[title] = ok and text or ("unreadable: " .. tostring(text))
			end
			task.wait(DASH_GAP)
		end
	end)
end

-- A starting Value = true doesn't fire the callback; arm it by hand.
afk.set(true)
startDog()
startDash()
say(("ready -- %d/%d purchases, cash %s"):format(purchaseCount(), TOTAL, money(cash())))

-- close ----------------------------------------------------------------------
local function stopAll()
	for _, l in ipairs(loops) do
		l.set(false)
	end
	dogGen = dogGen + 1
	dashGen = dashGen + 1
	phone.set(false)
	offerMute.set(false) -- give the game its card screen back
	afk.set(false) -- a stopped script must not rejoin you
	pcall(drain.Disconnect, drain)
end

Window:OnDestroy(function()
	stopAll()
	getgenv().sellLemonsW2Stop = nil
end)

getgenv().sellLemonsW2Stop = function()
	stopAll()
	pcall(function()
		Window:Destroy()
	end)
	getgenv().sellLemonsW2Stop = nil
end
