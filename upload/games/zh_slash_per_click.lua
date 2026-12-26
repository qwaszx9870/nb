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

--[[ Slash per Click -- sit on the best AFK pad, Auto Win for Wins, buy fists and auras, rebirth (101558013317432)

     FARM     : one director, one thing at a time. PAD = stand on the best AFK pad your rebirths unlock (probed: Train1
                180 Power/s and a Level range in 20s, Train2 216/s, so 20-50x what punching walls pays). WIN = flip the
                game's own server-side Auto Win (walks the wall course, breaks the walls, steps on the win pads: the
                only source of Wins). Mode "Auto" alternates the two on a clock; "Pad" / "Win" stay put.
     PUNCH    : while Auto Win runs, also fires PunchRequest at its target every 0.4s (the server lands about one in
                0.4s; the game's own animation fires every 0.5s). A small gain, only in WIN.
     REBIRTH  : the moment the game's own level check passes, RebirthRequest "Max". Resets Power and Level only (probed:
                Wins, fists, auras and the equipped fist are kept). The next pad row unlocks by itself.
     FISTS    : walks to the best fist pad you can afford (higher than the equipped one) and presses its prompt.
                Wins are the price; a fist is auto-equipped.
     AURAS    : AuraWins for the cheapest unowned aura once it costs no more than the next fist.
     PETS     : EquipBest and AutoMerge on a timer.
     BLADE    : unproven. When the Admin Blade shrine's prompt turns on, or a sword drop lands, walks to it and claims.
                Probed: the shrine event was already over (prompt disabled, Remaining 0).

     Everything moves by walking: the server kicks for a teleport or a speed change ("Exploit activity detected:
     Unauthorized teleport or speed", error 267: a 300-stud hop did it). No teleports, no walk-speed edits.

     Not wired (Robux): SkipRebirth, PowerBundle, AuraRobux, the charm shop's BuyRobux / RefreshRobux, the offline
     reward's Double, the VIP fist. Not built: world teleports (a world unlocks by clearing the one before it) and the
     charm shop (Buy answered nothing from a script: probe it with a hand click first).

     RightControl opens / closes the panel. Stop: getgenv().slashPerClickStop() ]]

-- config ---------------------------------------------------------------------
local PAD_SECS = 120 -- Auto mode: seconds on the pad before a Win phase. Raise for more Power, lower for more Wins
local WIN_SECS = 45 -- Auto mode: seconds of Auto Win per phase. A phase also ends early only if the pad is refused
local PUNCH_GAP = 0.4 -- between extra punches. The server landed 12 of 12 at 0.4s and 8 of 12 at 0.35s; raise if Power stalls
local ARRIVE = 4 -- studs from a pad (horizontal) that count as arrived. The prompts reach 6-7
local WALK_TIMEOUT = 45 -- one walk gives up after this long and the director tries again
local STUCK_STEPS = 3 -- path legs with no progress before a walk gives up
local PRESS_TRIES = 3 -- prompt presses per pad before it is parked
local CONFIRM = 3 -- seconds a pad press has to show in the world (AFKPad / OwnedFists)
local PARK = 60 -- a pad or drop that refused is left alone this long
local SPEND_EVERY = 2 -- aura check beat
local REBIRTH_EVERY = 3
local PETS_EVERY = 90
local STUCK_AFTER = 40 -- the watchdog names the step the director has sat in this long

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local PathfindingService = game:GetService("PathfindingService")
local VirtualUser = game:GetService("VirtualUser")
local player = Players.LocalPlayer

if getgenv and getgenv().slashPerClickStop then
	getgenv().slashPerClickStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[slash]", ...)
end

local seen = {}
local function first(name, ...) -- one console line per unproven branch
	if not seen[name] then
		seen[name] = true
		log(name, ...)
	end
end

-- The panel strip is drained from a Heartbeat, which the engine calls with our own identity.
-- A loop thread that writes to the window directly throws "lacking capability Plugin" after its first task.wait.
local pending, lastSaid = {}, nil
local function say(msg)
	pending.now = msg
	if msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

-- breadcrumb: the watchdog thread (separate, so a parked director can still be reported)
local mark, markAt = "idle", os.clock()
local function step(s)
	mark, markAt = s, os.clock()
end

-- game -----------------------------------------------------------------------
local Remotes = ReplicatedStorage:WaitForChild("PunchEscapeRemotes", 15)
local okc, Config = pcall(function()
	return require(ReplicatedStorage:WaitForChild("PunchEscapeConfig", 15))
end)
if not Remotes or not okc or type(Config) ~= "table" or not Config.Training or not Config.Worlds then
	warn("[slash] the game's modules did not load:", Config)
	return
end
local R = {}
for _, name in ipairs({ "AutoWinRequest", "PunchRequest", "AFKExitRequest", "RebirthRequest", "PurchaseRequest" }) do
	R[name] = Remotes:WaitForChild(name, 10)
end
local PetAction = ReplicatedStorage:FindFirstChild("PetInventoryAction")
local Stats = player:WaitForChild("PlayerStats")
local Numeric = player:WaitForChild("NumericStats")
local OwnedFists = player:WaitForChild("OwnedFists")
local OwnedAuras = player:WaitForChild("OwnedAuras")
local power, wins, rebirths = Numeric:WaitForChild("Power"), Numeric:WaitForChild("Wins"), Numeric:WaitForChild("Rebirths")
local level, afkPad, equippedFist = Stats:WaitForChild("Level"), Stats:WaitForChild("AFKPad"), Stats:WaitForChild("EquippedFist")

local SUFFIX = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }
local function fmt(n)
	local i = 1
	while n >= 1000 and i < #SUFFIX do
		n /= 1000
		i += 1
	end
	return ("%.3g"):format(n) .. SUFFIX[i]
end
assert(fmt(25000) == "25K" and fmt(1500) == "1.5K" and fmt(260e9) == "260B" and fmt(100) == "100", "fmt")

local function currentWorld()
	return player:GetAttribute("CurrentWorld") or 1
end

-- The best AFK pad your rebirths unlock in the world you stand in. Rows with a GamePassId are the paid dummies; skipped.
local function worldOfRow(row)
	for w, wd in ipairs(Config.Worlds) do
		if row >= wd.FirstTraining and row <= wd.LastTraining then
			return w
		end
	end
	return nil
end
local function bestPad(reb, world)
	local row, mult
	for r, t in ipairs(Config.Training) do
		if not t.GamePassId and (t.Rebirths or 0) <= reb and worldOfRow(r) == world and (not mult or t.Multiplier > mult) then
			row, mult = r, t.Multiplier
		end
	end
	return row, mult
end
do -- Train1..Train9 are World 1's rows; the probe showed Training[2] at x1.5 needing 1 rebirth
	assert(worldOfRow(1) == 1 and worldOfRow(10) == 2, "worldOfRow")
	local r, m = bestPad(0, 1)
	assert(r == 1 and m == 1.25, "bestPad 0")
	r, m = bestPad(1, 1)
	assert(r == 2 and m == 1.5, "bestPad 1")
	r, m = bestPad(100, 1)
	assert(r == 7 and m == 15, "bestPad 100 skips the gamepass rows")
end

local function padModel(row, world)
	local w = workspace:FindFirstChild("Worlds")
	w = w and w:FindFirstChild("World " .. world)
	w = w and w:FindFirstChild("Train")
	return w and (w:FindFirstChild("Train" .. row) or w:FindFirstChild("Train" .. ((row - 1) % 9 + 1)))
end

-- walking --------------------------------------------------------------------
local function character()
	local ch = player.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	local root = ch and ch:FindFirstChild("HumanoidRootPart")
	if hum and root and hum.Health > 0 then
		return hum, root
	end
	return nil, nil
end

local function moveTo(hum, p, timeout)
	local done = false
	local c = hum.MoveToFinished:Connect(function()
		done = true
	end)
	hum:MoveTo(p)
	local t = os.clock()
	while not done and os.clock() - t < timeout do
		task.wait(0.05)
	end
	c:Disconnect()
	return done
end

local function near(root, pos)
	local d = root.Position - pos
	return Vector3.new(d.X, 0, d.Z).Magnitude <= ARRIVE and math.abs(d.Y) < 5 -- a prompt reaches 6 in 3D: standing under a terrace is not arrived
end

-- true when arrived. A teleport is a kick here, so every leg is a walk; the path planner routes round scenery
-- (a straight MoveTo stuck against a decoration at x -87 in the probe).
local function walkTo(pos, alive)
	local t0, stuckN, prev = os.clock(), 0, nil
	while alive() and os.clock() - t0 < WALK_TIMEOUT do
		local hum, root = character()
		if not hum then
			return false, "no character"
		end
		if near(root, pos) then
			return true
		end
		prev = root.Position
		local path = PathfindingService:CreatePath({ AgentRadius = 2, AgentHeight = 5, AgentCanJump = true })
		local planned = pcall(path.ComputeAsync, path, root.Position, pos)
		if planned and path.Status == Enum.PathStatus.Success then
			for i, wp in ipairs(path:GetWaypoints()) do
				if i > 1 then
					if not alive() or near(root, pos) then
						break
					end
					if wp.Action == Enum.PathWaypointAction.Jump then
						hum:ChangeState(Enum.HumanoidStateType.Jumping) -- probed: hum.Jump = true did not clear the 3-stud terrace step, this does
					end
					if not moveTo(hum, wp.Position, 2.5) then
						break
					end
				end
			end
		else
			moveTo(hum, pos, 3)
		end
		if (root.Position - prev).Magnitude < 1 then
			stuckN += 1
			if stuckN >= STUCK_STEPS then
				return false, "stuck at " .. tostring(root.Position)
			end
		else
			stuckN = 0
		end
	end
	local _, root = character()
	return root ~= nil and near(root, pos), "walk timeout"
end

-- a spot a few studs from a pad on the side we come from, so we never stand inside it
local function standNear(part, onTop)
	local _, root = character()
	local p = part.Position
	if onTop then -- a fist pad is a 4x4 plate on a terrace: the plate itself is the one spot known to be standable
		return Vector3.new(p.X, p.Y + 3, p.Z)
	end
	if not root then
		return p
	end
	local d = Vector3.new(root.Position.X - p.X, 0, root.Position.Z - p.Z)
	d = d.Magnitude > 0.1 and d.Unit or Vector3.new(0, 0, 1)
	return Vector3.new(p.X, p.Y + 3, p.Z) + d * 3 -- the pad's own height: fists 6-15 sit on raised terraces (y 3.8 and 7.5)
end

-- state ----------------------------------------------------------------------
local dead, gen = false, 0
local farmOn, mode = false, "Auto"
local punchOn, rebirthOn, fistsOn, aurasOn, petsOn, bladeOn = false, false, false, false, false, false
local phase, phaseAt = "pad", os.clock()
local conns = {} -- RBXScriptConnections, disconnected on unload
local tokens = {} -- side-loop generation tokens; clearing the table ends the loops
local parked = {} -- [key] = os.clock() it may be tried again
local stats = { rebirths = 0, fists = 0, auras = 0, padFails = 0 }
local weSetWin = false
local onPad = nil -- the pad row we last confirmed standing on; cleared by a deliberate leave

local function isParked(key)
	return (parked[key] or 0) > os.clock()
end

local function winOn()
	return player:GetAttribute("AutoWin") == true
end
local function setWin(on)
	if on then
		weSetWin = true
	end
	pcall(R.AutoWinRequest.FireServer, R.AutoWinRequest, on)
end
local function waitFor(cond, secs)
	local t = os.clock()
	while not cond() and os.clock() - t < secs do
		task.wait(0.1)
	end
	return cond()
end
local function stopWin()
	if winOn() then
		setWin(false)
		waitFor(function()
			return not winOn()
		end, 3)
	end
end
local function leavePad()
	onPad = nil -- a deliberate exit is not a "pad dropped"
	if afkPad.Value > 0 then
		pcall(R.AFKExitRequest.FireServer, R.AFKExitRequest)
		waitFor(function()
			return afkPad.Value == 0
		end, 3)
	end
end

-- errands: fists and the blade --------------------------------------------------
-- The highest fist above the equipped one that Wins can pay for, and the cheapest one still ahead (the aura budget).
local function fistTargets()
	local w = workspace:FindFirstChild("Worlds")
	w = w and w:FindFirstChild("World " .. currentWorld())
	w = w and w:FindFirstChild("Fists")
	local best, nextCost = nil, math.huge
	if not w then
		return nil, nextCost
	end
	local eq, have = equippedFist.Value, wins.Value
	for _, pad in ipairs(w:GetChildren()) do
		local idx, cost = pad:GetAttribute("FistIndex"), pad:GetAttribute("WinCost")
		local owned = idx and OwnedFists:FindFirstChild("Fist" .. idx)
		if idx and cost and idx > eq and owned and not owned.Value and not pad:GetAttribute("GamePassId") then
			nextCost = math.min(nextCost, cost)
			if cost <= have and not isParked("fist" .. idx) and (not best or idx > best:GetAttribute("FistIndex")) then
				best = pad
			end
		end
	end
	return best, nextCost
end

local function errandFist(pad, alive)
	local idx = pad:GetAttribute("FistIndex")
	local prompt = pad:FindFirstChildWhichIsA("ProximityPrompt", true)
	local owned = OwnedFists:FindFirstChild("Fist" .. idx)
	if not (prompt and owned) then
		parked["fist" .. idx] = os.clock() + PARK
		return
	end
	step("fist " .. idx .. " / leave")
	stopWin()
	leavePad()
	step("fist " .. idx .. " / walk")
	say(("walking to Fist %d (%s Wins)"):format(idx, fmt(pad:GetAttribute("WinCost"))))
	local ok, why = walkTo(standNear(prompt.Parent, true), alive)
	if not ok then
		first("fist walk failed", idx, why)
		parked["fist" .. idx] = os.clock() + PARK
		return
	end
	for _ = 1, PRESS_TRIES do
		step("fist " .. idx .. " / press")
		pcall(fireproximityprompt, prompt)
		if waitFor(function()
			return owned.Value
		end, CONFIRM) then
			stats.fists += 1
			say(("bought Fist %d, Wins left %s"):format(idx, fmt(wins.Value)))
			return
		end
	end
	log("fist", idx, "not bought after", PRESS_TRIES, "presses, wins", wins.Value, "cost", pad:GetAttribute("WinCost"))
	parked["fist" .. idx] = os.clock() + PARK
end

-- Unproven: the shrine prompt (hold 1.5, range 12) and the falling sword drop are the only two ways this reaches us.
local function bladeTarget()
	local shrine = workspace:FindFirstChild("AdminBladeShrine")
	local prompt = shrine and shrine:FindFirstChild("ClaimAdminBlade", true)
	if prompt and prompt:IsA("ProximityPrompt") and prompt.Enabled and not isParked("shrine") then
		return "shrine", prompt, prompt.Parent
	end
	local drop = workspace:FindFirstChild("ActiveSwordDrop")
	local anchor = drop and drop:FindFirstChild("SwordDropAnchor", true)
	if anchor and not isParked("drop") then
		return "drop", nil, anchor
	end
	return nil, nil, nil
end

local function errandBlade(kind, prompt, part, alive)
	step("blade " .. kind .. " / walk")
	stopWin()
	leavePad()
	say("going for the " .. kind)
	local ok, why = walkTo(kind == "drop" and part.Position or standNear(part), alive)
	parked[kind] = os.clock() + PARK -- unproven either way: one try per window
	if not ok then
		first("blade walk failed", kind, why)
		return
	end
	if prompt then
		step("blade shrine / press")
		for _ = 1, PRESS_TRIES do
			pcall(fireproximityprompt, prompt)
			task.wait(1)
		end
	else
		task.wait(3)
	end
	first("blade " .. kind .. " tried", "pos", part.Position)
end

-- phases ---------------------------------------------------------------------
local padRow, padMult = nil, nil
local function ensurePad(alive)
	local row, mult = bestPad(rebirths.Value, currentWorld())
	padRow, padMult = row, mult
	if not row then
		return false, "no pad row for this world"
	end
	if afkPad.Value == row then
		onPad = row
		return true
	end
	-- UNVERIFIED: one run saw AFKPad drop off a pad it had just taken and come back by itself. A moment's recheck is
	-- cheaper than a walk, and the log line names the state if it happens again.
	task.wait(1.5)
	if afkPad.Value == row then
		return true
	end
	if onPad == row then -- the same row we held: not a rebirth unlocking a better one
		first("pad dropped", "row", row, "now", afkPad.Value, "reb", rebirths.Value, "lvl", level.Value, "autowin", winOn())
	end
	onPad = nil
	step("pad / stop win")
	stopWin()
	if afkPad.Value > 0 then -- a better row unlocked (a rebirth), or the wrong one
		leavePad()
	end
	local model = padModel(row, currentWorld())
	local prompt = model and model:FindFirstChildWhichIsA("ProximityPrompt", true)
	if not prompt then
		return false, "no prompt for Train" .. row
	end
	step("pad Train" .. row .. " / walk")
	say(("walking to Train%d (x%s)"):format(row, tostring(mult)))
	local ok, why = walkTo(standNear(prompt.Parent), alive)
	if not ok then
		return false, why
	end
	for _ = 1, PRESS_TRIES do
		step("pad Train" .. row .. " / press")
		pcall(fireproximityprompt, prompt)
		if waitFor(function()
			return afkPad.Value == row
		end, CONFIRM) then
			onPad = row
			say(("on Train%d (x%s)"):format(row, tostring(mult)))
			return true
		end
	end
	return false, "Train" .. row .. " refused " .. PRESS_TRIES .. " presses at " .. rebirths.Value .. " rebirths"
end

local function ensureWin(alive)
	if afkPad.Value > 0 then
		step("win / leave pad")
		leavePad()
	end
	if not winOn() then
		step("win / start")
		setWin(true)
		waitFor(winOn, 3)
		say("Auto Win on")
	end
end

local function director(mine)
	local function alive()
		return farmOn and gen == mine and not dead
	end
	local padFails = 0
	phase, phaseAt = mode == "Win" and "win" or "pad", os.clock()
	while alive() do
		local ok, err = pcall(function()
			if fistsOn then
				local pad = fistTargets()
				if pad then
					errandFist(pad, alive)
				end
			end
			if bladeOn then
				local kind, prompt, part = bladeTarget()
				if kind then
					errandBlade(kind, prompt, part, alive)
				end
			end
			if not alive() then
				return
			end
			local now = os.clock()
			if mode == "Pad" then
				phase = "pad"
			elseif mode == "Win" then
				phase = "win"
			elseif phase == "pad" and now - phaseAt >= PAD_SECS then
				phase, phaseAt = "win", now
				say("Auto: Win phase")
			elseif phase == "win" and now - phaseAt >= WIN_SECS then
				phase, phaseAt = "pad", now
				say("Auto: Pad phase")
			end
			if phase == "pad" then
				local ok2, why = ensurePad(alive)
				if ok2 then
					padFails = 0
				else
					padFails += 1
					stats.padFails += 1
					log("pad failed", padFails, why)
					if padFails >= 3 then
						say("pad refused 3 times, Auto Win for this window: " .. tostring(why))
						padFails = 0
						phase, phaseAt = "win", os.clock()
					end
				end
			else
				ensureWin(alive)
			end
		end)
		if not ok then
			first("director error " .. tostring(err), err)
			task.wait(2)
		end
		step("director / idle")
		task.wait(0.5)
	end
end

local function setFarm(on)
	farmOn = on
	gen += 1
	if on then
		local mine = gen
		task.spawn(director, mine)
	else
		task.spawn(function()
			if weSetWin then
				stopWin()
			end
		end)
	end
end

-- side loops (remote only, never move you) ---------------------------------------
local function loopFlag(name, flagGet, every, body)
	return function(on)
		if on then
			local token = {} -- a re-toggle inside one beat must not leave the old thread running
			tokens[name] = token
			task.spawn(function()
				while flagGet() and not dead and tokens[name] == token do
					local ok, err = pcall(body)
					if not ok then
						first(name .. " error " .. tostring(err), err)
					end
					task.wait(every)
				end
			end)
		else
			tokens[name] = nil
		end
	end
end

local function rebirthBody()
	local n = Config.GetAffordableRebirths(rebirths.Value, level.Value)
	if n > 0 then
		step("rebirth")
		local before = rebirths.Value
		pcall(R.RebirthRequest.FireServer, R.RebirthRequest, "Max")
		if waitFor(function()
			return rebirths.Value > before
		end, 4) then
			stats.rebirths += rebirths.Value - before
			say(("rebirthed to %d"):format(rebirths.Value))
		else
			first("rebirth refused", "level", level.Value, "reb", rebirths.Value, "affordable", n)
		end
	end
end

local function auraBody()
	local _, nextFist = fistTargets()
	for idx, a in ipairs(Config.Auras) do
		local own = OwnedAuras:FindFirstChild("Aura" .. idx)
		if own and not own.Value then
			if a.Cost <= wins.Value and a.Cost <= nextFist and not isParked("aura" .. idx) then
				step("aura " .. idx)
				pcall(R.PurchaseRequest.FireServer, R.PurchaseRequest, "AuraWins", idx) -- never AuraRobux
				if waitFor(function()
					return own.Value
				end, 2) then
					stats.auras += 1
					say(("bought aura %d (%s)"):format(idx, a.Name))
				else
					parked["aura" .. idx] = os.clock() + PARK
					first("aura refused", idx, a.Name, "wins", wins.Value, "cost", a.Cost)
				end
			end
			return -- the cheapest unowned one gates the rest
		end
	end
end

local function petsBody()
	if PetAction then
		step("pets")
		pcall(PetAction.FireServer, PetAction, "EquipBest")
		task.wait(1)
		pcall(PetAction.FireServer, PetAction, "AutoMerge")
	end
end

local setRebirth = loopFlag("rebirth", function()
	return rebirthOn
end, REBIRTH_EVERY, rebirthBody)
local setAuras = loopFlag("auras", function()
	return aurasOn
end, SPEND_EVERY, auraBody)
local setPets = loopFlag("pets", function()
	return petsOn
end, PETS_EVERY, petsBody)
-- extra punches while Auto Win runs, at the target the game's own client aims at
local setPunch = loopFlag("punch", function()
	return punchOn
end, PUNCH_GAP, function()
	local tg = player:GetAttribute("AutoWinTarget")
	if winOn() and typeof(tg) == "Vector3" then
		pcall(R.PunchRequest.FireServer, R.PunchRequest, tg)
		first("extra punch", tg)
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Slash per Click", statusBar = true })
if not Window then
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "swords")
local Farm = Tab:AddLeftGroupbox("Farm", "swords")
local Spend = Tab:AddRightGroupbox("Spend and claim", "coins")

Farm:AddToggle("Farm", {
	Text = "自动刷取",
	Tooltip = "按下方模式站在重生解锁的最佳 AFK 垫和/或运行游戏自动获胜。处处走路：本游戏传送会被踢",
	Default = false,
	Callback = function(state)
		pcall(setFarm, state)
		if not state then
			say("farm off")
		end
	end,
})
Farm:AddDropdown("Mode", {
	Text = "模式",
	Tooltip = "垫：仅 AFK 垫（力量）。胜：仅自动获胜（胜利，用于拳头）。自动：垫 2 分钟，然后自动获胜 45 秒，再循环",
	Values = { "Auto", "Pad", "Win" },
	Default = "Auto",
	Multi = false,
	Callback = function(value)
		if value then
			mode = value
			phaseAt = os.clock()
		end
	end,
})
Farm:AddToggle("Punch", {
	Text = "自动获胜时的额外出拳",
	Tooltip = "在自动获胜运行期间，额外每 0.4 秒对自动获胜目标打一拳（游戏自身为 0.5 秒）。收益很小",
	Default = false,
	Callback = function(state)
		pcall(setPunch, state)
	end,
})
local farmLine = Farm:AddLabel("-", true)

Spend:AddToggle("Rebirth", {
	Text = "自动重生",
	Tooltip = "游戏等级检查通过时立刻重生。只重置力量和等级；胜利、拳头和光环保留，并解锁下一 AFK 垫行。绝不使用 Robux 跳过",
	Default = false,
	Callback = function(state)
		rebirthOn = state
		pcall(setRebirth, state)
	end,
})
Spend:AddToggle("Fists", {
	Text = "自动购买最佳拳头",
	Tooltip = "走到胜利能支付的最佳拳头垫（高于你持有的）并按下。为行程离开垫或自动获胜。绝不 VIP 拳头",
	Default = false,
	Callback = function(state)
		fistsOn = state
	end,
})
Spend:AddToggle("Auras", {
	Text = "自动购买光环",
	Tooltip = "用 AuraWins 购买最便宜的未拥有光环，价格不超过下一个拳头。绝不购买 Robux 光环",
	Default = false,
	Callback = function(state)
		aurasOn = state
		pcall(setAuras, state)
	end,
})
Spend:AddToggle("Pets", {
	Text = "宠物：装备最佳 + 合并",
	Tooltip = "每 90 秒装备最佳并自动合并。合并需要三个相同宠物，所以通常没有东西可合",
	Default = false,
	Callback = function(state)
		petsOn = state
		pcall(setPets, state)
	end,
})
Spend:AddToggle("Blade", {
	Text = "抓取管理员之刃/剑掉落",
	Tooltip = "未验证。神龛提示开启或剑掉落时走向它并领取。探测时神龛活动已结束",
	Default = false,
	Callback = function(state)
		bladeOn = state
	end,
})

local note, nextStrip = "idle", 0
local lastP, lastW, lastAt, rateP, rateW = power.Value, wins.Value, os.clock(), 0, 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	if pending.now then
		note, pending.now = pending.now, nil
	end
	local now = os.clock()
	if now < nextStrip then
		return
	end
	nextStrip = now + 0.5
	if now - lastAt >= 10 then -- measured rate over the last 10s, for the strip and the console
		rateP, rateW = (power.Value - lastP) / (now - lastAt), (wins.Value - lastW) / (now - lastAt)
		lastP, lastW, lastAt = power.Value, wins.Value, now
		if farmOn then
			log(("rate %s: power %s/s, wins %.1f/s (reb %d, lvl %d, fist %d)"):format(
				phase, fmt(rateP), rateW, rebirths.Value, level.Value, equippedFist.Value
			))
		end
	end
	local nextLevel = Config.GetRebirthLevel(rebirths.Value)
	pcall(farmLine.SetText, farmLine, ("%s phase, pad %s, next rebirth at level %d"):format(
		phase, padRow and ("Train" .. padRow .. " x" .. tostring(padMult)) or "-", nextLevel
	))
	pcall(Window.SetStatus, Window, { -- ponytail: thrown "lacking capability Plugin" when loaded through the bridge; silence, not fix
		{ "Power", fmt(power.Value) },
		{ "Wins", fmt(wins.Value) },
		{ "Rebirths", rebirths.Value },
		{ "Level", level.Value },
		{ "Fist", equippedFist.Value },
		{ "Power/s", fmt(rateP) },
		{ "Wins/s", ("%.1f"):format(rateW) },
		{ "Now", note },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("SlashPerClick", {})

table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

-- watchdog: a parked director cannot report itself
task.spawn(function()
	while not dead do
		task.wait(5)
		if farmOn and os.clock() - markAt > STUCK_AFTER and mark ~= "director / idle" then
			warn(("[slash] stuck %ds at: %s"):format(os.clock() - markAt, mark))
			markAt = os.clock()
		end
	end
end)

-- close ----------------------------------------------------------------------
local function stopAll()
	farmOn, rebirthOn, fistsOn, aurasOn, petsOn, bladeOn, punchOn = false, false, false, false, false, false, false
	gen += 1
	table.clear(tokens) -- the loops compare their own token against this table and end
	dead = true
	-- Auto Win is server state: it outlives the panel, so it is switched off here
	pcall(R.AutoWinRequest.FireServer, R.AutoWinRequest, false)
end

Library:OnUnload(function()
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
	stopAll()
	getgenv().slashPerClickStop = nil
end)

getgenv().slashPerClickStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().slashPerClickStop = nil
end
