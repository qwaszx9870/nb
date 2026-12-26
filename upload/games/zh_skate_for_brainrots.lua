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

--[[ Skate for Brainrots -- Skate for a Brainrot (115852335239914)

     RARITY     : tick which rarities are worth picking up, and that's the whole farm.
                  All 11 zones are scanned, richest find first, and it only teleports
                  where one already is -- never on the chance something spawns. With
                  nothing matching anywhere it waits on your plot instead of in a zone,
                  which is what you want with only Exclusive/Celestial ticked.
     CAMP ZONES : optional, and the narrower mode. Tick zones and it stops hunting: it
                  works those HIGHEST FIRST, re-sweeping a zone that just paid out
                  before dropping to the next one down, and stands in the zone between
                  spawns rather than arriving after one. Worth it for volume on low
                  tiers where being present wins the race; wrong for anything rare,
                  which can spawn in any of the 11. Rarity still gates what it picks up.
     FARM ZONE  : TP into the zone, grab brainrots BEST FIRST until the carry won't take
                  another, then cross workspace.Line, which is what turns the stack on
                  your head into Tools in your Backpack. That's the bank.
     PLACE BEST : drains the Backpack into your plot. Best brainrot into the best empty
                  slot; once the unlocked slots are full it swaps out the worst one
                  placed, but only when the thing it's holding actually beats it.
     COLLECT    : touches the CollectTouch cash pad of every OCCUPIED slot on a 5s beat.
                  Fired through firetouchinterest, so it reaches all 7 floors without
                  moving you -- it costs nothing to leave on next to the farm.
     UPGRADE    : RequestSlotUpgrade over your occupied slots, best earner first, so the
                  server spends your cash where it compounds instead of on Floor1/Slot1.
     FLOORS     : RequestBaseUpgrade -- unlocks the next 10 slots. PLACE BEST is capped
                  by unlocked slots, so without this the placer runs out of room.
     CARRY      : PurchaseCarry -- +1 brainrot per round trip. The farm's multiplier.
     REBIRTH    : off by default, and leave it off while you're farming -- it wipes the
                  plot the moment the server accepts it.

     "Best" is income per second, worked out the way the game does it:

         ItemConfigurations.Items[name].Income * MUTATION_MULT[mut] * GROWTH^(Level-1)

     The mutation multipliers are read straight off the Earnings billboards in a dump
     against ItemConfigurations.Income -- Golden x2 (18 items agree), Diamond x3, Ruby
     x4. MutationConfigurations holds only colours, so there is no table to copy.
     Every brainrot in that dump was Level 1, so GROWTH is the one number nothing here
     pins down -- see the comment on it.

     Executor only: the panel is WindUI, fetched with HttpGet, which Studio blocks.
     RightControl rolls it up to a bare Zegion pill and back; RightAlt hides it outright.
     Stop: getgenv().skateRotsStop() ]]

-- config ---------------------------------------------------------------------
-- workspace.ItemSpawns.<n>, straight off a dump. Written down rather than read off the
-- parts so the panel has a fixed target even for a zone that hasn't replicated yet, and
-- so the list exists before the first scan does.
-- The tier note is what that zone was actually spawning in one dump: indicative, not a
-- rule the game enforces, so don't trust it further than picking a zone to tick.
local ZONES = {
	{ "1", Vector3.new(0, -0.17, 105.91), "Common" },
	{ "2", Vector3.new(0, 10.83, 245.91), "Common / Uncommon" },
	{ "3", Vector3.new(0, 40.44, 390.91), "Uncommon / Rare" },
	{ "4", Vector3.new(0, 84.44, 551.91), "Rare / Epic" },
	{ "5", Vector3.new(0, 163.70, 724.91), "Epic / Legendary" },
	{ "6", Vector3.new(0, 255.49, 930.90), "Legendary / Mythical" },
	{ "7", Vector3.new(0, 400.61, 1146.79), "Mythical / Secret" },
	{ "8", Vector3.new(0, 670.71, 1386.79), "Mythical / Godly" },
	{ "9", Vector3.new(0, 930.87, 1635.79), "Mythical / Secret" },
	{ "10", Vector3.new(0, 1675.76, 1911.79), "Secret / Godly" },
	{ "11", Vector3.new(0, 3293.18, 2289.66), "Secret / Godly" },
}
-- Empty on purpose: rarity alone already sweeps all 11, richest first. Ticking a zone
-- is the narrower mode -- camp there and re-sweep it -- so it shouldn't be the default.
local DEFAULT_ZONES = {}
local LIFT = 5 -- the anchor part sits under the floor; brainrots spawn about this high

-- Order 1-10 of ReplicatedStorage.Modules.RarityConfigurations, which is also ascending
-- income, so this doubles as the tier order.
local RARITIES =
	{ "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythical", "Secret", "Godly", "Exclusive", "Celestial" }

-- Derived from the Earnings billboards against ItemConfigurations.Income, all at Level 1.
-- Neon never appears in the dump: 5 continues the descending run of the other three in
-- the order MutationConfigurations lists them. If a Neon sorts wrong, fix it here.
local MUTATION_MULT = { Normal = 1, Golden = 2, Diamond = 3, Ruby = 4, Neon = 5 }

-- Income per level. Nothing in the client computes it and every brainrot in the dump was
-- Level 1, so there is nothing to derive it from -- this is the value that held in
-- wings_for_brainrots.lua. One upgraded brainrot's Earnings billboard pins it exactly:
-- divide what it reads by (Income * mutation) and take the (Level-1)th root.
local INCOME_GROWTH = 1.125

local SETTLE = 4 -- ping multiples to wait after a TP before trusting the new position;
-- raise it if grabs time out on a zone you've only just arrived at
local POLL = 0.2 -- beat between re-reads while waiting on the world
local DWELL = 1 -- seconds between sweeps of the same zone
local GRAB_TIMEOUT = 3 -- seconds of firing one Pick Up prompt before calling it refused
local GRAB_FAILS = 2 -- refusals in a row that mean the carry is full, not that we're
-- unlucky. There's no readable carry capacity anywhere, so a refused grab IS the check

-- workspace.Line sits at z = 45.87. Crossing it is what converts the stack on your head
-- into Backpack Tools, so the bank is two teleports: one either side of it.
-- ponytail: assumes the server decides by where you are, not by a Touched on the part.
-- If the stack never converts, walk the last leg instead -- Humanoid:MoveTo(LINE_CROSS)
-- from LINE_APPROACH and wait on MoveToFinished.
local LINE_APPROACH = Vector3.new(0, 6, 60)
local LINE_CROSS = Vector3.new(0, 6, 32)
local BANK_TIMEOUT = 8 -- seconds of re-crossing before giving up and saying so

local PLACE_TIMEOUT = 4 -- seconds firing a slot prompt before calling the placement dead
local PLACE_EVERY = 2 -- seconds between placement passes
local COLLECT_EVERY = 5 -- seconds between cash pad sweeps
local UPGRADE_EVERY = 1 -- seconds between upgrade rounds; the server refuses when broke
local FLOOR_EVERY = 5 -- seconds between floor unlock attempts; this one spends money
local CARRY_EVERY = 5 -- seconds between carry upgrade attempts; so does this one
local REBIRTH_EVERY = 5 -- seconds between rebirth attempts
local KEY_TOGGLE = Enum.KeyCode.RightControl

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer
local ping = game:GetService("Stats").Network.ServerStatsItem["Data Ping"]

if getgenv and getgenv().skateRotsStop then
	getgenv().skateRotsStop() -- re-running must not stack a second panel/loop
end

local Events = ReplicatedStorage:WaitForChild("Events")
local RequestSlotUpgrade = Events:WaitForChild("RequestSlotUpgrade")
local RequestBaseUpgrade = Events:WaitForChild("RequestBaseUpgrade")
local PurchaseCarry = Events:WaitForChild("PurchaseCarry")
local RequestRebirth = Events:WaitForChild("RequestRebirth")

-- The game's own income table and number formatter. Requiring beats copying: the item
-- list is 100+ entries and every update adds to it.
local itemConfigs, numbers
pcall(function()
	itemConfigs = require(ReplicatedStorage.Modules.ItemConfigurations)
	numbers = require(ReplicatedStorage.Modules.NumberFormatter)
end)

local say = function() end -- replaced by the panel below

local function money(n)
	return numbers and numbers.Format(n) or tostring(math.floor(n))
end

-- world ----------------------------------------------------------------------
local anchor, tierOf = {}, {}
for _, z in ipairs(ZONES) do
	anchor[z[1]] = z[2] + Vector3.new(0, LIFT, 0)
	tierOf[z[1]] = z[3]
end

local function hrp()
	local char = player.Character or player.CharacterAdded:Wait()
	return char:WaitForChild("HumanoidRootPart", 10)
end

-- Teleport is instant client-side; the server needs a round trip or two before it
-- agrees you're there, and streaming leaves you paused with nothing loaded around you.
local function tp(pos)
	local root = hrp()
	if not root then
		return false
	end
	root.CFrame = typeof(pos) == "Vector3" and CFrame.new(pos) or pos
	task.wait((ping:GetValue() * SETTLE) / 1000)
	while player.GameplayPaused do
		task.wait(POLL)
	end
	return true
end

local function zoneFolder(zone)
	local spawns = workspace:FindFirstChild("ItemSpawns")
	return spawns and spawns:FindFirstChild(zone)
end

-- The one client-side fact about the carry. There is no readable capacity anywhere --
-- the +1 Carry upgrade writes it server-side -- so this is deliberately a boolean:
-- "have I got anything to bank", never "how many more will fit". The game's own
-- DropController asks exactly this question the same way.
local function holding()
	local char = player.Character
	return char ~= nil and char:FindFirstChild("HeadStackItem") ~= nil
end

local function plot()
	return workspace:FindFirstChild("Plot_" .. player.Name)
end

-- Where the "TP to plot" button lands you, and where the hunt idles when nothing it
-- wants is out anywhere. False means the plot hasn't replicated yet -- the caller
-- retries rather than parking somewhere it didn't choose.
local function tpPlot()
	local mine = plot()
	if not mine then
		say("no plot found")
		return false
	end
	return tp(mine:GetPivot().Position + Vector3.new(0, 3, 0))
end

-- value ----------------------------------------------------------------------
-- Income per second, as the game computes it. Reads only attributes the server has
-- already written onto the model, and a world brainrot, a Backpack Tool and a placed
-- VisualItem carry the identical set -- so this one function scores all three.
-- Anything missing from ItemConfigurations scores 0 and sorts last rather than blocking
-- the sweep: a brainrot added by an update is still worth grabbing, just last.
local function worth(item)
	local data = itemConfigs and itemConfigs.GetItemData(item:GetAttribute("OriginalName") or item.Name)
	if not data or not data.Income then
		return 0
	end
	local level = item:GetAttribute("Level") or 1
	local mult = MUTATION_MULT[item:GetAttribute("Mutation") or "Normal"] or 1
	return data.Income * INCOME_GROWTH ^ (level - 1) * mult
end

-- Every slot on your plot, whether it's unlocked, and what's sat in it. Occupancy is
-- read as "is there a VisualItem" rather than off the prompt's IsOccupied attribute --
-- same answer, and it hands back the model the value comes from in the same pass.
local function slots()
	local mine = plot()
	if not mine then
		return {}
	end
	local out = {}
	for _, floor in ipairs(mine:GetChildren()) do
		if floor.Name:match("^Floor%d+$") then
			local list = floor:FindFirstChild("Slots")
			for _, slot in ipairs(list and list:GetChildren() or {}) do
				local spawn = slot:FindFirstChild("Spawn")
				local prompt = spawn and spawn:FindFirstChildWhichIsA("ProximityPrompt")
				if prompt then
					local item = spawn:FindFirstChild("VisualItem")
					table.insert(out, {
						floor = floor.Name,
						slot = slot.Name,
						prompt = prompt,
						at = spawn.Position,
						-- The cash pad. Every slot carries two of these: CollectTouch,
						-- the lit one with the running total on its CollectGUI and a
						-- TouchInterest under it, and CollectDark, the unlit backdrop
						-- with neither. Naming CollectTouch is the whole filter.
						pad = slot:FindFirstChild("CollectTouch"),
						unlocked = slot:GetAttribute("IsUnlocked") == true,
						item = item,
						worth = item and worth(item) or 0,
						-- GetChildren hands these back in creation order, which for a
						-- plot cloned from the template is Floor7,6,5,4,1,2,3 and
						-- Slot5,4,3,2,1,6... -- i.e. no order at all. Anything that
						-- wants "Floor1 Slot1 first" has to sort on this.
						order = (tonumber(floor.Name:match("%d+")) or 0) * 100
							+ (tonumber(slot.Name:match("%d+")) or 0),
					})
				end
			end
		end
	end
	return out
end

-- Banked brainrots. Crossing the line turns each one into a Tool with an OriginalName
-- attribute -- the plain Tools (RainbowCarpet and friends) have no such attribute, which
-- is the same test the game's own onboarding uses. The Character is checked too because
-- the one currently equipped lives there, not in the Backpack.
local function banked()
	local out = {}
	for _, src in ipairs({ player:FindFirstChild("Backpack"), player.Character }) do
		for _, tool in ipairs(src and src:GetChildren() or {}) do
			if tool:IsA("Tool") and tool:GetAttribute("OriginalName") then
				table.insert(out, { tool = tool, worth = worth(tool) })
			end
		end
	end
	return out
end

-- FARM and PLACE BEST both drive the character; let them run at once unclaimed and they
-- teleport each other mid-prompt and both time out. Taken per zone sweep and per place
-- pass, so the placer lands in the gap between two zones rather than being starved.
-- Returns whether it RAN, not whether it succeeded: a throw mid-sweep is the normal case
-- (brainrots vanish and indexing a dead model errors) and the caller should carry on,
-- while a refused claim means try the same thing again in a moment.
local busy = false

local function claim(fn)
	if busy then
		return false
	end
	busy = true
	local ok, err = pcall(fn)
	busy = false
	if not ok then
		warn("[skaterots]", err)
	end
	return true
end

-- farm -----------------------------------------------------------------------
local wanted = {} -- rarity -> true, live-read by the sweep

-- Best first. What the carry holds is small and unknowable, so the order here is the
-- whole farm: the difference between coming home with a Godly and coming home with
-- three Commons that happened to be nearer.
local function spawnedIn(fold)
	local out = {}
	for _, item in ipairs(fold:GetChildren()) do
		if item:GetAttribute("IsSpawnedItem") and wanted[item:GetAttribute("Rarity") or ""] then
			table.insert(out, { item = item, worth = worth(item) })
		end
	end
	-- Scored once up front, not inside the comparator: worth() reads three attributes and
	-- a sort calls its comparator far more often than it has elements.
	table.sort(out, function(a, b)
		return a.worth > b.worth
	end)
	return out
end

-- Returns true when the server took it, false when it fired for the full timeout and
-- the brainrot is still sat there, and nil when there was nothing to fire at. The
-- caller counts only the false: a missing prompt means the model hasn't streamed in,
-- which is not the same signal as a full carry.
local function grab(item, alive)
	local prompt = item:FindFirstChildWhichIsA("ProximityPrompt", true)
	if not prompt or not prompt.Enabled then
		return nil
	end

	local home = item.Parent
	tp(item:GetPivot())

	-- fireproximityprompt returns nothing useful. The brainrot leaving the zone folder
	-- is the server telling you it accepted the grab.
	local deadline = os.clock() + GRAB_TIMEOUT
	repeat
		pcall(fireproximityprompt, prompt)
		task.wait()
	until item.Parent ~= home or os.clock() > deadline or not alive()

	return item.Parent ~= home
end

-- The bank. Crossing workspace.Line is the whole mechanic -- the stack on your head
-- becomes Tools in your Backpack, safe from being stolen and ready for PLACE BEST.
local function bank()
	if not holding() then
		return
	end
	say("banking")
	local deadline = os.clock() + BANK_TIMEOUT
	repeat
		tp(LINE_APPROACH)
		tp(LINE_CROSS)
	until not holding() or os.clock() > deadline
	if holding() then
		say("still holding - the line didn't take")
	end
end

local function sweep(zone, alive)
	local fold = zoneFolder(zone)
	if not fold then
		tp(anchor[zone]) -- the zone hasn't streamed in, or we drifted out of it
		return 0
	end

	local got, misses = 0, 0
	for _, entry in ipairs(spawnedIn(fold)) do
		if not alive() then
			break
		end
		-- The list was sorted before the first grab and a bank costs two teleports --
		-- plenty of time for someone else to take one. Skipping is free; not skipping
		-- costs the whole GRAB_TIMEOUT firing at a prompt nobody can win.
		if entry.item.Parent == fold then
			say(("zone %s - %s ($%s/s)"):format(zone, entry.item:GetAttribute("OriginalName") or "?", money(entry.worth)))
			local took = grab(entry.item, alive)
			if took == true then
				got, misses = got + 1, 0
			elseif took == false then
				misses += 1
				if misses >= GRAB_FAILS then
					break -- carry is full: nothing else in this zone will fit either
				end
			end
		end
	end

	bank()
	return got
end

-- Which zones to work this cycle, best first. ZONES is written in ascending tier, so
-- walking it backwards is "highest first" without a second ordering to keep in sync.
--
-- Tick nothing and the list stops being a choice and becomes a search: every zone that
-- right now holds a brainrot of a rarity you ticked, richest find first, and nowhere
-- else. That's the "rarity only" mode -- it never teleports you somewhere on the chance
-- something spawns, only where one already is.
--
-- The search reads all 11 folders from wherever you're stood. StreamingEnabled is on
-- for this place, but a dump taken from (-8, 365, 327) still held every brainrot in
-- zone 11 at (0, 3293, 2290) -- 3.5k studs out -- so the whole map is replicated in
-- practice. A zone that somehow hasn't replicated reads as empty and is skipped, which
-- costs a wasted cycle rather than breaking the hunt.
local ticked = {}

local function order()
	local list = {}
	for i = #ZONES, 1, -1 do
		local name = ZONES[i][1]
		if ticked[name] then
			table.insert(list, name)
		end
	end
	if #list > 0 then
		return list
	end

	-- spawnedIn is already rarity-filtered and sorted, so its first entry is this
	-- zone's best matching brainrot -- and nil is "nothing here I'd stop for".
	local found = {}
	for _, z in ipairs(ZONES) do
		local fold = zoneFolder(z[1])
		local best = fold and spawnedIn(fold)[1]
		if best then
			table.insert(found, { zone = z[1], worth = best.worth })
		end
	end
	table.sort(found, function(a, b)
		return a.worth > b.worth
	end)
	for _, entry in ipairs(found) do
		table.insert(list, entry.zone)
	end
	return list
end

local gen, running = 0, false

local function setRunning(on)
	if on == running then
		return
	end
	running = on
	if not on then
		say("idle")
		return
	end

	gen += 1
	local mine = gen
	-- Bumping gen retires the previous thread; alive() is how the sweep and the grab
	-- deep inside it find out, instead of running on to the end of a zone we've left.
	local function alive()
		return running and gen == mine
	end

	task.spawn(function()
		local total, parked = 0, false
		while alive() do
			local list = order()
			if #list == 0 then
				-- Either every rarity is unticked, or nothing you want has spawned
				-- anywhere yet. Both are "wait and look again", not an error.
				-- A ticked zone always gives a list, so this is hunt mode: idle on the
				-- plot -- same spot as the TP to plot button -- rather than in whatever
				-- zone we just emptied. With only Exclusive/Celestial ticked that wait
				-- is most of the session, and standing in a zone is where you get
				-- stolen from. Once, not per beat.
				if not parked then
					parked = tpPlot()
				end
				say("nothing matching - waiting at base")
				task.wait(DWELL)
			else
				parked = false
			end
			for _, zone in ipairs(list) do
				if not alive() then
					break
				end
				-- Work a paying zone again before dropping to the next one down. A zone
				-- that came up empty gets one look and we move on. A refused claim is
				-- the placer holding the character: wait it out on this zone rather
				-- than burning through the whole list doing nothing.
				repeat
					local got = 0
					local ran = claim(function()
						tp(anchor[zone])
						got = sweep(zone, alive)
					end)
					if ran then
						total += got
						say(("zone %s - %d banked"):format(zone, total))
					end
					task.wait(DWELL)
					if ran and got == 0 then
						break
					end
				until not alive()
			end
		end
		if gen == mine then
			say(("idle - %d banked"):format(total))
		end
	end)
end

-- place ----------------------------------------------------------------------
local function put(entry, target)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum then
		return false
	end
	hum:EquipTool(entry.tool) -- the slot prompt takes what you're holding
	tp(target.at + Vector3.new(0, 3, 0))

	-- The tool losing its parent altogether is the server consuming it. Equipping only
	-- moves it from the Backpack to the Character, so this can't fire early.
	local deadline = os.clock() + PLACE_TIMEOUT
	repeat
		pcall(fireproximityprompt, target.prompt)
		task.wait()
	until not entry.tool.Parent or os.clock() > deadline
	return not entry.tool.Parent
end

-- One pass: best brainrot into the best home available to it. Empty unlocked slots get
-- filled first; after that it swaps against the worst thing placed, and only while it's
-- actually holding something better. Each list is walked once, so a swapped-out brainrot
-- -- which lands back in the Backpack -- can't be re-placed into the slot it just left.
local function placePass()
	local held = banked()
	if #held == 0 then
		return
	end

	local empty, filled = {}, {}
	for _, s in ipairs(slots()) do
		if s.item then
			table.insert(filled, s)
		elseif s.unlocked then
			table.insert(empty, s)
		end
	end
	table.sort(held, function(a, b)
		return a.worth > b.worth
	end)
	table.sort(empty, function(a, b)
		return a.order < b.order -- Floor1 Slot1 up; see the note on `order` in slots()
	end)
	table.sort(filled, function(a, b)
		return a.worth < b.worth -- worst first: that's the one worth displacing
	end)

	local e, f, done = 1, 1, 0
	for _, entry in ipairs(held) do
		local target
		if empty[e] then
			target = empty[e]
			e += 1
		elseif filled[f] and entry.worth > filled[f].worth then
			target = filled[f]
			f += 1
		end
		if not target then
			break -- nothing left it can improve on; the rest are worse still
		end
		say(("placing %s ($%s/s)"):format(entry.tool:GetAttribute("OriginalName") or "?", money(entry.worth)))
		if put(entry, target) then
			done += 1
		end
	end
	if done > 0 then
		say(("placed %d"):format(done))
	end
end

-- Empty-handed, your own occupied slot's prompt is "Pick Up" rather than "Swap", so
-- unequipping first is what turns the same prompt into a retrieval. The VisualItem
-- leaving the slot is the server confirming it.
local function take(s)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local item = s.item
	if not (hum and item) then
		return false
	end
	hum:UnequipTools()
	tp(s.at + Vector3.new(0, 3, 0))

	local deadline = os.clock() + PLACE_TIMEOUT
	repeat
		pcall(fireproximityprompt, s.prompt)
		task.wait()
	until not item.Parent or os.clock() > deadline
	return not item.Parent
end

-- Rearrange the plot so the richest brainrot sits at Floor1/Slot1 and it descends from
-- there. Worth saying plainly: this pays NOTHING. A brainrot earns the same on
-- Floor7/Slot10 as on Floor1/Slot1 -- checked against the Earnings billboards, where
-- the same item and mutation reads the same +/s on every floor it appears on. This is
-- for reading your own plot at a glance.
--
-- Clear the whole plot into the Backpack, then let placePass lay it back out: with
-- every unlocked slot empty its existing "best first, lowest slot first" rule IS the
-- sort, so there's no second ordering to write or keep in step. Costs a teleport per
-- brainrot each way; a cycle sort would save a third of the moves and cost far more
-- code than the saving is worth.
-- ponytail: the plot earns nothing between the clear and the re-place, and if the run
-- dies in the gap the brainrots sit safely in your Backpack for Place Best to restore.
local function sortPlot()
	for _, s in ipairs(slots()) do
		if s.item then
			say(("clearing %s %s"):format(s.floor, s.slot))
			take(s)
		end
	end
	placePass()
end

-- cash -----------------------------------------------------------------------
-- firetouchinterest fires the pad's TouchInterest directly, so this reaches all 70
-- pads on all 7 floors from wherever you're stood. No teleporting, which is why it
-- doesn't take claim() and can run flat out next to the farm.
local hasFTI = typeof(firetouchinterest) == "function"

local function collectPass()
	local char = player.Character
	local head = char and char:FindFirstChild("Head")
	if not (hasFTI and head) then
		return
	end
	for _, s in ipairs(slots()) do
		-- Occupied only. An empty slot earns nothing, so its pad has nothing to give,
		-- and occupied implies unlocked -- one test covers both. On a full plot that's
		-- 70 touches a pass; on a fresh one it's however many brainrots you've placed.
		if s.pad and s.item then
			-- 0 begins the touch, 1 ends it; the server's handler runs on the begin.
			pcall(firetouchinterest, head, s.pad, 0)
			task.wait()
			pcall(firetouchinterest, head, s.pad, 1)
		end
	end
end

-- upgrade --------------------------------------------------------------------
-- Best earner first. The server spends whatever cash you have on the calls it gets to
-- first, so the order IS the policy -- fired blind, Floor1/Slot1's Commons soak up the
-- upgrades your Godly should have had. No character movement, so no claim() needed.
local function upgradePass()
	local occupied = {}
	for _, s in ipairs(slots()) do
		if s.item then
			table.insert(occupied, s)
		end
	end
	table.sort(occupied, function(a, b)
		return a.worth > b.worth
	end)
	for _, s in ipairs(occupied) do
		RequestSlotUpgrade:FireServer(s.floor, s.slot)
	end
end

-- One generation counter per loop, same reason as the farm: toggling off and on inside
-- a single interval otherwise leaves the sleeping thread alive next to the new one.
local function every(state, interval, body)
	state.gen += 1
	local mine = state.gen
	task.spawn(function()
		while state.on and state.gen == mine do
			pcall(body)
			task.wait(interval)
		end
	end)
end

local placer = { on = false, gen = 0 }
local collector = { on = false, gen = 0 }
local upgrader = { on = false, gen = 0 }
local floorer = { on = false, gen = 0 }
local carrier = { on = false, gen = 0 }
local rebirther = { on = false, gen = 0 }

-- gui ------------------------------------------------------------------------
-- Topbar, icon, bubble, live game name and the shade all live in panel.lua, so a
-- restyle is one file and not sixteen. Fetched here rather than installed by the loader,
-- so this file still pastes and runs on its own.
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()

local Window, WindUI = panel({
	game = "Skate for Brainrots", -- fallback until the live name lands
	folder = "SkateRots", -- unchanged: renaming it orphans configs already saved in-game
	size = UDim2.fromOffset(440, 460),
	key = KEY_TOGGLE,
})
if not Window then
	return -- panel.lua already said why
end

local Tab = Window:Tab({ Title = "主功能", Icon = "solar:home-2-bold" })
local Farm = Tab:Section({ Title = "刷取", Icon = "solar:box-bold", Box = true, BoxBorder = true, Opened = true })
local Plot = Tab:Section({ Title = "地块", Icon = "solar:buildings-2-bold", Box = true, BoxBorder = true, Opened = true })
local Boost =
	Tab:Section({ Title = "增益", Icon = "solar:double-alt-arrow-up-bold", Box = true, BoxBorder = true, Opened = true })

-- The dropdown hands back whatever strings it was given, so the label carries the tier
-- hint and this maps it back to the folder name under workspace.ItemSpawns.
local zoneLabels, zoneOf, labelOf = {}, {}, {}
for _, z in ipairs(ZONES) do
	local label = ("Zone %s - %s"):format(z[1], z[3])
	table.insert(zoneLabels, label)
	zoneOf[label] = z[1]
	labelOf[z[1]] = label
end

local defaultLabels = {}
for _, name in ipairs(DEFAULT_ZONES) do
	ticked[name] = true
	table.insert(defaultLabels, labelOf[name])
end
for _, rarity in ipairs(RARITIES) do
	wanted[rarity] = true
end

-- table.clear, never `= {}`: the farm thread holds these tables as upvalues, so
-- replacing one leaves the loop reading the copy nobody ticks any more.
local function retick(into, values, keyOf)
	table.clear(into)
	for _, v in ipairs(values) do
		into[keyOf(v)] = true
	end
end

local function itself(v)
	return v
end

-- One button per list rather than two: empty means "tick everything", anything else
-- means "clear it", so the next press always does the opposite of the last one.
-- :Select() writes the selection and redraws the menu but deliberately does NOT fire
-- the Callback, which is why retick has to be called by hand alongside it.
local function allOrNone(drop, values, into, keyOf)
	local picked = next(into) == nil and values or {}
	drop:Select(picked)
	retick(into, picked, keyOf)
end

local zoneDrop = Farm:Dropdown({
	Title = "营地地区（可选）",
	Desc = "Leave empty: rarity hunts all 11, richest first. Ticked: camp those instead.",
	Values = zoneLabels,
	Value = defaultLabels,
	Multi = true,
	AllowNone = true,
	Callback = function(values)
		-- The callback hands over the whole selection, and the loop reads `ticked`
		-- live, so a re-tick lands at the next zone without restarting anything.
		retick(ticked, values, function(label)
			return zoneOf[label]
		end)
	end,
})

Farm:Button({ Title = "营地地区：全选/全不选", Callback = function()
	allOrNone(zoneDrop, zoneLabels, ticked, function(label)
		return zoneOf[label]
	end)
end })

local rarityDrop = Farm:Dropdown({
	Title = "稀有度",
	Desc = "A hard gate. An unticked rarity is skipped even in an otherwise empty zone.",
	Values = RARITIES,
	Value = RARITIES,
	Multi = true,
	AllowNone = true,
	Callback = function(values)
		retick(wanted, values, itself)
	end,
})

Farm:Button({ Title = "稀有度：全选 / 全不选", Callback = function()
	allOrNone(rarityDrop, RARITIES, wanted, itself)
end })

Farm:Toggle({
	Title = "自动刷取区域",
	Desc = "Grab best first until the carry is full, then cross the line to bank it",
	Value = false,
	Callback = function(v)
		setRunning(v)
	end,
})

Farm:Button({ Title = "传送到区域", Callback = function()
	local list = order()
	tp(anchor[list[1] or DEFAULT_ZONES[1]]) -- the one the farm would work first
end })
Farm:Button({ Title = "立即存取", Callback = function()
	claim(bank)
end })

Plot:Toggle({
	Title = "放置最佳",
	Desc = "Backpack into your plot, best first; swaps out the worst placed when full",
	Value = false,
	Callback = function(v)
		placer.on = v
		if v then
			every(placer, PLACE_EVERY, function()
				claim(placePass)
			end)
		end
	end,
})

Plot:Toggle({
	Title = "收取所有现金",
	Desc = "Touches the cash pad of every occupied slot, from wherever you are, every 5s",
	Value = false,
	Callback = function(v)
		collector.on = v
		if v then
			every(collector, COLLECT_EVERY, collectPass)
		end
	end,
})

Plot:Toggle({
	Title = "自动升级",
	Desc = "RequestSlotUpgrade over your occupied slots, best earner first",
	Value = false,
	Callback = function(v)
		upgrader.on = v
		if v then
			every(upgrader, UPGRADE_EVERY, upgradePass)
		end
	end,
})

-- A button, not a toggle: once sorted it stays sorted until Place Best drops something
-- new in, and re-running it on a timer would thrash the plot and hold the character
-- away from the farm for a tidiness that pays no cash. Press it when you want it neat.
Plot:Button({ Title = "整理地块（最佳优先）", Callback = function()
	claim(function()
		sortPlot()
		say("sorted")
	end)
end })

Plot:Button({ Title = "传送到地块", Callback = tpPlot })

Boost:Toggle({
	Title = "自动解锁楼层",
	Desc = "RequestBaseUpgrade on a timer -- 10 more slots for Place Best to fill",
	Value = false,
	Callback = function(v)
		floorer.on = v
		if v then
			every(floorer, FLOOR_EVERY, function()
				RequestBaseUpgrade:FireServer()
			end)
		end
	end,
})

Boost:Toggle({
	Title = "自动升级容量",
	Desc = "PurchaseCarry on a timer -- one more brainrot per trip to the line",
	Value = false,
	Callback = function(v)
		carrier.on = v
		if v then
			every(carrier, CARRY_EVERY, function()
				PurchaseCarry:FireServer()
			end)
		end
	end,
})

Boost:Toggle({
	Title = "自动重生",
	Desc = "WIPES YOUR PLOT when the server accepts. Leave off while farming.",
	Value = false,
	Callback = function(v)
		rebirther.on = v
		if v then
			every(rebirther, REBIRTH_EVERY, function()
				RequestRebirth:FireServer()
			end)
		end
	end,
})

local line = Farm:Paragraph({ Title = "状态", Desc = "idle" })
say = function(msg)
	line:SetDesc(msg)
end

-- close ----------------------------------------------------------------------
local function stopAll()
	placer.on, collector.on, upgrader.on = false, false, false
	floorer.on, carrier.on, rebirther.on = false, false, false
	setRunning(false)
end

Window:OnDestroy(function()
	stopAll()
	getgenv().skateRotsStop = nil
end)

getgenv().skateRotsStop = function()
	stopAll()
	pcall(function()
		Window:Destroy()
	end)
	getgenv().skateRotsStop = nil
end
