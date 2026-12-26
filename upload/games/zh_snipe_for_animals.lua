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

--[[ Snipe for Animals -- hunt the best animal in range, train range between shots, equip best, sell, auto buy (134649509355224)

     HUNT    : Remotes.HerdShoot(herdId, false), standing on the shooting line. Game version 1085 added the
               second argument (LuckySnipeSwitch.isOn(): true spends a Robux Lucky Snipe charge); the old
               one-argument shot gets no reply at all, not even a refusal (2026-12-05). The line is
               the ScopeZone part at Spawn, Z=24.
               Off the line the server answers HerdRefused(id, "Line"). Past your scope edge it answers "Far":
               the edge is ScopeReach.edge(ScopeZoom), and ScopeZoom grows with ScopePoints. Targets come from
               HerdList(stage) (every herd of a stage, rendered or not) and Herd.pose; lanes sit at a fixed Z,
               so "in range" is entry Z < edge. The pick is the best Eggs.petCash in range, x UNSEEN_WEIGHT for a
               species not in UnlockedAnimals yet (index trails pay a % per finished stage). Cash per pet is
               the whole value curve: Horse 6/s (stage 1), Giraffe 410 (stage 3), Cobra 6800 (stage 5).
               RARITY  : only the tiers ticked (Eggs.TierOrder, Eggs.tierOf) are shot; "Pick by Rarest" takes
               the highest Eggs.TierRank in range first, cash breaking ties. Nothing ticked in range: it trains.
               2026-12-05, Epic + Legendary, Rarest: 8 catches in 66s, all Legendary unless none was in range.
               After a catch the server refuses every shot ("Wait") for Herd.killLockFor(...) = 4-12s (12s
               after a size-10 Silver Sheep, measured 2026-12-05). A fired HerdShoot skips the game's cutscene
               and the trip home: the client only plays them for shots its own fire() made.
     TRAIN   : stand on your AfkStation (workspace.AfkStations[UserId].Origin): the server sets AfkTraining
               itself after ~1.2s and pays Gain ScopePoints every 0.5s from ~3s in. Leaving ends it. With both
               on, the hunt trains through each kill lock (a lock shorter than TRAIN_MIN waits on the line).
               Points needed per stage (start of its lane band): 3: 607, 4: 2.6K, 5: 12.6K, 6: 43K, 7: 170K.
               x2: the server puts the next tap bubble's time in PlayerGui.Private.AfkTapAt (every 4-5.5s);
               AfkBoost() at or after it sets AfkBoostUntil and points tick every 0.25s for ~1.3s (4 of 4),
               before it nothing (about +30% points). Taken every training tick: 7 boosts in 45s live.
     LUCKY   : off by default. HerdShoot(id, true) spends one Lucky Snipe you own (a Robux product: Gold /
               Ruby / Rainbow, size 5-30) when the game's own switch is on (LuckySnipeOff unset). Sent only
               with charges > 0; true with 0 charges caught a normal Silver BoneDragon. A real spend is
               UNTESTED (0 charges owned on 2026-12-05): the first one prints "first Lucky Snipe charge".
     PETS    : EggAction("EquipBest") from anywhere ($31/s -> $78/s on the first try). SELL: EggAction("SellAll")
               sells every pet not equipped and not NoSell, only once the pen (MaxEquipped) is full.
     BUY     : one buy per pass, the cheapest affordable of those on. Training target: AfkUpgrade() from
               anywhere (Wood -> Straw, $1.5K, 2x points). Guns: GunShopBuy(id) only standing on
               GunShopPad ("Walk up to the shop!" otherwise); a bought gun equips itself; guns are luck dice.
               Farm: FarmUpgrade() (more pen slots, Eggs.penHolds).
     INDEX   : ClaimTrail(stageName) for every AnimalIndex.claimable stage (a finished stage's % boost).

     SCOPE   : landing on the line makes the game's ScopeZone turn its scope on ~1-2s later, and only its own
               catch / travel flow turns it off: leaving by teleport kept the scope camera up at the station
               (Scriptable, WalkSpeed 0, "SHOOT AN ANIMAL!" aimed at the gun shop). Scope.exit() every training
               tick and on stop: 40 of 107 station samples scoped before, 0 of 128 after (2026-12-05).
               Hunt alone keeps you on the line, so the scope stays up and looks frozen (no reveal plays for a
               fired shot): every catch shows in the game's own Toast instead. The server never checks the
               scope, only the line, so "Hide the scope view" (on by default) closes it on Scope.Changed:
               hunt only 30s, scope 0/117 samples, 3 catches; hunt + train 40s, 0/158, 4 catches.

     Movement: teleport (PivotTo, like the game's own Travel.stand) between the line, the station and the
     gun pad, glide fallback. Z.moves 2026-12-05: glide held to 3000 studs/s, hop kept to 40.

     Probed and dead (do not re-probe):
       HerdShoot off the line            "Line"
       HerdShoot past the edge           "Far" (server-side, not just the client's tooFar)
       a second shot inside the lock     "Wait", every 0.35s for 12s
       AfkBoost before AfkTapAt          no attribute change (the bubble is not due yet; see TRAIN x2)
       GunShopBuy off the pad            "Walk up to the shop!"
     Not wired: buying Lucky Snipes (Robux) or LuckySnipeSwitch (the game's own switch), FreeChestClaim (asks to join a
       group), OfflineEarnings (the game claims it itself), Bounty (ReachStage 5+, untested), RedeemCode (no
       codes known), EquipTrail (the boost sums every claimed trail; equipping is cosmetic), every Dev* remote.
     Checklist remotes: ClaimTrail2 / EquipTrail2 / GunShopBuy2 / GunShopEquip2 are decompiler aliases of
       ClaimTrail / EquipTrail / GunShopBuy / GunShopEquip (a buy equips itself). ScopeUse("EquipBest" /
       "Sell" / "SellAll") are the recon misreading Inventory.send, which is EggAction. Bounty("Reroll"),
       OfflineEarnings("claim"), Dev*: see Not wired.

     RightControl opens / closes the panel (so does the Zegion logo). Stop: getgenv().snipeAnimalsStop() ]]

-- config ---------------------------------------------------------------------
local EDGE_MARGIN = 4 -- studs inside the edge a target must be; 2 drew one "Far" at 3 inside (pose vs server Z)
local UNSEEN_WEIGHT = 4 -- a new species counts this many times its cash when picking a target
local SHOT_REPLY = 3 -- seconds to wait for HerdKill / HerdRefused after a shot
local LOCK_PAD = 0.3 -- added to the computed kill lock before the next shot; grows by itself on a "Wait"
local LOCK_PAD_MAX = 4
local TRAIN_MIN = 4 -- a lock shorter than this is waited on the line (a station visit costs ~3s of intro)
local IDLE_TRAIN = 6 -- no target in range: train this long before looking again
local ARRIVE = 6 -- studs from a target position that count as arrived
local GLIDE_SPEED = 1500 -- studs/s for the glide fallback (3000 held in the measurement)
local PETS_EVERY = 2
local SHOP_EVERY = 2
local SHOP_BACKOFF = 10 -- a buy the server did not reflect is not retried for this long
local INDEX_EVERY = 20
local WATCHDOG = 45

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local player = Players.LocalPlayer

if getgenv and getgenv().snipeAnimalsStop then
	getgenv().snipeAnimalsStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[snipe]", ...)
end

-- the strip is drained from a Heartbeat: a loop thread that writes to the window throws after its first wait
local pending, lastSaid = nil, nil
local function say(msg)
	pending = msg
	if msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

local firsts = {}
local function first(name, ...) -- one console line the first time an unproven branch runs
	if not firsts[name] then
		firsts[name] = true
		log("first " .. name, ...)
	end
end

local marks = {}
local function step(loop, what)
	marks[loop] = { what, os.clock() }
end

-- world ----------------------------------------------------------------------
local Remotes = ReplicatedStorage:WaitForChild("Remotes", 15)
local Shared = ReplicatedStorage:WaitForChild("Shared", 15)
local Client = player:WaitForChild("PlayerScripts"):WaitForChild("Client", 15)
if not (Remotes and Shared and Client and Remotes:FindFirstChild("HerdShoot")) then
	warn("[snipe] Remotes.HerdShoot not found: not Snipe for Animals, or the game changed")
	return
end
local R = {
	shoot = Remotes.HerdShoot,
	list = Remotes:WaitForChild("HerdList"),
	kill = Remotes:WaitForChild("HerdKill"),
	refused = Remotes:WaitForChild("HerdRefused"),
	egg = Remotes:WaitForChild("EggAction"),
	afkUp = Remotes:WaitForChild("AfkUpgrade"),
	afkBoost = Remotes:WaitForChild("AfkBoost"),
	gunBuy = Remotes:WaitForChild("GunShopBuy"),
	farmUp = Remotes:WaitForChild("FarmUpgrade"),
	scopeUse = Remotes:WaitForChild("ScopeUse"),
	claimTrail = Remotes:WaitForChild("ClaimTrail"),
}
local ScopeReach = require(Shared.ScopeReach)
local Herd = require(Shared.Herd)
local Eggs = require(Shared.Eggs)
local Clock = require(Shared.Clock)
local AfkStation = require(Shared.AfkStation)
local GunShop = require(Shared.GunShop)
local Farm = require(Shared.Farm)
local AnimalIndex = require(Shared.AnimalIndex)
local LuckySnipe = require(Shared.LuckySnipe)
local useLucky = false -- the panel's "Use Lucky Snipe charges"; charges are Robux-bought, never bought here
local Inventory = require(Client:WaitForChild("Inventory"))
local Scope = require(Client:WaitForChild("Scope"))
-- a fired HerdShoot skips the game's catch reveal, so the screen never changes: show each catch in its own toast
local okToast, Toast = pcall(require, Client:WaitForChild("Toast", 5))
local function toast(msg)
	if okToast and type(Toast) == "table" and Toast.show then
		pcall(Toast.show, msg, Toast.Good)
	end
end

-- the game turns its scope on when you land on the line and only turns it off in its own catch / travel
-- flow; a teleport away leaves the scope camera up (Scriptable, WalkSpeed 0) aimed from wherever you are
local function leaveScope()
	if Scope.isActive() then
		pcall(Scope.exit)
	end
end

local function money()
	return player:GetAttribute("Money") or 0
end
local function fmt(n)
	n = tonumber(n) or 0
	local units = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc" }
	local i = 1
	while math.abs(n) >= 1000 and i < #units do
		n /= 1000
		i += 1
	end
	return (i == 1 and "%d%s" or "%.2f%s"):format(n, units[i])
end
assert(fmt(999) == "999" and fmt(1500) == "1.50K" and fmt(2.5e9) == "2.50B", "fmt")

local function root()
	local ch = player.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	if hum and hrp and hum.Health > 0 then
		return hrp, hum, ch
	end
	return nil, nil, nil
end

-- the game's own Travel.stand lifts the pivot by HipHeight + half the root
local function standOn(pos)
	local hrp, hum = root()
	if not hrp then
		return nil
	end
	return pos + Vector3.new(0, hum.HipHeight + hrp.Size.Y / 2, 0)
end

local function glide(target)
	local hrp = root()
	if not hrp then
		return false
	end
	local t0 = os.clock()
	while os.clock() - t0 < 5 do
		hrp = root()
		if not hrp then
			return false
		end
		local d = target - hrp.Position
		if d.Magnitude < 1 then
			break
		end
		local dt = RunService.Heartbeat:Wait()
		local stepLen = math.min(d.Magnitude, GLIDE_SPEED * dt)
		hrp.CFrame = CFrame.new(hrp.Position + d.Unit * stepLen) * hrp.CFrame.Rotation
		hrp.AssemblyLinearVelocity = Vector3.zero
	end
	return true
end

-- teleport first (the game PivotTo's you onto the line itself), glide when the server pulls it back
local function moveTo(groundPos)
	local target = standOn(groundPos)
	if not target then
		return false
	end
	local hrp, _, ch = root()
	if (hrp.Position - target).Magnitude < ARRIVE then
		return true
	end
	ch:PivotTo(CFrame.new(target) * hrp.CFrame.Rotation)
	hrp.AssemblyLinearVelocity = Vector3.zero
	task.wait(0.3)
	hrp = root()
	if hrp and (hrp.Position - target).Magnitude < ARRIVE then
		return true
	end
	first("teleport pulled back: gliding", hrp and tostring(hrp.Position))
	glide(target)
	task.wait(0.2)
	hrp = root()
	return hrp ~= nil and (hrp.Position - target).Magnitude < ARRIVE
end

-- one owner of the character at a time: the farm, or a shop errand. The farm re-takes the body the moment it
-- frees it, so it also stands aside while an errand waits (`low`), or the errand never gets a turn
local bodyBusy, errandsWaiting = false, 0
local function withBody(fn, low)
	if not low then
		errandsWaiting += 1
	end
	while bodyBusy or (low and errandsWaiting > 0) do
		task.wait(0.1)
	end
	if not low then
		errandsWaiting -= 1
	end
	bodyBusy = true
	local ok, a, b = pcall(fn)
	bodyBusy = false
	if not ok then
		warn("[snipe] errand threw:", a)
		return nil
	end
	return a, b
end

local function linePart()
	return ScopeReach.lines()[1]
end
local function onLine()
	local part, hrp = linePart(), root()
	if not (part and hrp) then
		return false
	end
	local p = part.CFrame:PointToObjectSpace(hrp.Position)
	return math.abs(p.X) <= part.Size.X / 2 - 1 and math.abs(p.Z) <= part.Size.Z / 2 - 1
end
local function toLine()
	if onLine() then
		return true
	end
	local part = linePart()
	if not part then
		return false
	end
	return moveTo((ScopeReach.lineOf(part)))
end

local function myStation()
	local folder = workspace:FindFirstChild("AfkStations")
	return folder and folder:FindFirstChild(tostring(player.UserId))
end
local stats = { shots = 0, caught = 0, refused = 0, sold = 0, bought = 0, trails = 0, boosts = 0, lucky = 0, best = "-" }

local function training()
	return player:GetAttribute("AfkTraining") == true
end

-- the x2 bubble: the server writes the next bubble's time into PlayerGui.Private.AfkTapAt; AfkBoost at or after it
-- sets AfkBoostUntil (+~1.3s of points every 0.25s), before it does nothing. One per AfkTapAt value
local lastTapAt = nil
local function tapBoost()
	local priv = player.PlayerGui:FindFirstChild("Private")
	local at = priv and priv:GetAttribute("AfkTapAt")
	if type(at) == "number" and at ~= lastTapAt and Clock.now() >= at + 0.1 then
		lastTapAt = at
		R.afkBoost:FireServer()
		stats.boosts += 1
	end
end

-- the server only checks that you stand on the line, never the scope (2 catches with it closed, 2026-12-05)
local hideScope = true
local function toStation()
	leaveScope()
	local st = myStation()
	local origin = st and st:GetAttribute("Origin")
	if typeof(origin) ~= "CFrame" then
		first("no AfkStation origin")
		return false
	end
	return moveTo(origin.Position)
end

local function reach()
	return ScopeReach.edge(ScopeReach.zoomOf(player)) or 0
end
local function stageCount()
	local n = 0
	local stages = workspace:FindFirstChild("Stages")
	for _, s in stages and stages:GetChildren() or {} do
		local i = tonumber(s.Name:match("^Stage(%d+)$"))
		if i and i > n then
			n = i
		end
	end
	return n
end

local function unlocked()
	local set = {}
	for name in string.gmatch(tostring(player:GetAttribute("UnlockedAnimals") or ""), "[^,]+") do
		set[name] = true
	end
	return set
end

-- hunt -----------------------------------------------------------------------
local dead = {} -- herd ids the server refused for good (Far / Gone / Yours)
local lockUntil = 0
-- killLockFor's second argument is not on the wire: the computed lock ran ~1.5s short on a size-1 catch,
-- so the pad learns from each early "Wait"
local lockPad, lastLockAt = LOCK_PAD, 0
local replies = {} -- herdId -> { kind, ... } from the server events
local conns = {}

table.insert(
	conns,
	R.kill.OnClientEvent:Connect(function(id, uid, animal, size, mutation, mystery, _pet, _faces, _snipe, seen)
		if uid ~= player.UserId then
			return
		end
		replies[id] = { "kill", animal, tonumber(size) or 1, mutation, mystery == true, seen == true }
	end)
)
table.insert(
	conns,
	R.refused.OnClientEvent:Connect(function(id, why)
		replies[id] = { "refused", tostring(why) }
	end)
)

-- the Rarities dropdown's picks, copied (never aliased: the dropdown mutates its own table in place)
local rarityOn = {}
for _, t in Eggs.TierOrder do
	rarityOn[t] = true
end
local pickRarest = false

-- a dropdown value is a list on Default and a map in the Callback: read both
local function ticked(v)
	local out = {}
	for k, x in pairs(v or {}) do
		if type(k) == "number" then
			out[x] = true
		elseif x then
			out[k] = true
		end
	end
	return out
end
assert(ticked({ "Rare" }).Rare and ticked({ Epic = true, Rare = false }).Epic and not ticked({ Rare = false }).Rare, "ticked")

local function bestTarget()
	local edge = reach() - EDGE_MARGIN
	local seen = unlocked()
	local now = Clock.now()
	local best, bestRank, bestScore, bestZ = nil, -1, -1, 0
	for i = 1, stageCount() do
		local st = workspace.Stages:FindFirstChild("Stage" .. i)
		local startZ = st and st:GetAttribute("StartZ")
		if typeof(startZ) == "number" and startZ < edge then
			local ok, list = pcall(R.list.InvokeServer, R.list, i)
			if ok and type(list) == "table" then
				for _, e in list do
					if type(e) == "table" and e.Id and not dead[e.Id] and Eggs.isAnimal(e.Name) then
						local okPose, cf = pcall(Herd.pose, e, now)
						local z = (okPose and typeof(cf) == "CFrame") and cf.Position.Z or e.Z
						local tier = Eggs.tierOf(e.Name)
						if typeof(z) == "number" and z < edge and rarityOn[tier] then
							-- Rarest: tier first, cash breaks ties; Cash: tier ignored
							local rank = pickRarest and (Eggs.TierRank[tier] or 0) or 0
							local score = (Eggs.petCash(e.Name) or 0) * (seen[e.Name] and 1 or UNSEEN_WEIGHT)
							if rank > bestRank or (rank == bestRank and score > bestScore) then
								best, bestRank, bestScore, bestZ = e, rank, score, z
							end
						end
					end
				end
			end
		end
	end
	return best, bestZ
end

-- one shot from the line; returns "kill" / "wait" / "none" / "retry"
local function shootOnce(alive)
	step("farm", "to line")
	if not toLine() then
		say("can't reach the shooting line")
		task.wait(1)
		return "retry"
	end
	step("farm", "pick")
	local target, z = bestTarget()
	if not target then
		return "none"
	end
	if not alive() then
		return "retry"
	end
	replies[target.Id] = nil
	stats.shots += 1
	step("farm", "shoot")
	-- second arg is the Lucky Snipe switch (game 1085+): true spends a charge you own (true with 0 charges is a
	-- normal shot, 2026-12-05); without the argument the server stays silent
	local charges = LuckySnipe.owned(player)
	local lucky = useLucky and charges > 0 and LuckySnipe.isOn(player)
	R.shoot:FireServer(target.Id, lucky)
	local t0 = os.clock()
	while not replies[target.Id] and os.clock() - t0 < SHOT_REPLY do
		task.wait(0.05)
	end
	local r = replies[target.Id]
	replies[target.Id] = nil
	if not r then
		first("no reply to a shot", target.Name, target.Id)
		return "retry"
	end
	if r[1] == "kill" then
		stats.caught += 1
		if lucky then
			task.wait(0.3)
			if LuckySnipe.owned(player) < charges then
				stats.lucky += 1
				first("Lucky Snipe charge spent", charges, "->", LuckySnipe.owned(player))
			else
				first("Lucky shot sent but no charge left the count", charges)
			end
		end
		local animal, size, mutation, mystery, seenBefore = r[2], r[3], r[4], r[5], r[6]
		local okLock, lock = pcall(Herd.killLockFor, false, 0, mystery, size, mutation, seenBefore)
		lock = (okLock and tonumber(lock)) or Herd.KillLock or 6
		lockUntil = os.clock() + lock + lockPad
		lastLockAt = os.clock()
		stats.best = ("%s%s x%s"):format(mutation and (tostring(mutation) .. " ") or "", tostring(animal), tostring(size))
		say(("caught %s [%s] ($%s/s) at Z %d, lock %.1fs"):format(stats.best, Eggs.tierOf(animal), fmt(Eggs.petCash(animal)), z, lock))
		toast(("Caught %s [%s] $%s/s"):format(stats.best, Eggs.tierOf(animal), fmt(Eggs.petCash(animal))))
		return "kill"
	end
	local why = r[2]
	stats.refused += 1
	if why == "Far" or why == "Gone" or why == "Yours" or why == "Tutorial" then
		dead[target.Id] = true
		first("refused " .. why, target.Name, ("z %.0f edge %.0f"):format(z, reach()))
		return "retry"
	elseif why == "Wait" then
		if os.clock() - lastLockAt < 15 then
			lockPad = math.min(LOCK_PAD_MAX, lockPad + 0.5)
			first("lock ran short: pad now", lockPad)
		end
		lockUntil = os.clock() + 1
		return "wait"
	elseif why == "Line" then
		first("refused Line while on the line", tostring((root() or {}).Position))
		task.wait(0.5)
		return "retry"
	elseif why == "Event" then
		say("world event: no catches, waiting")
		lockUntil = os.clock() + 5
		return "wait"
	end
	first("refused " .. why, target.Name)
	task.wait(1)
	return "retry"
end

local function trainUntil(t, alive)
	step("farm", "to station")
	if not training() and not toStation() then
		say("can't reach the training station")
		task.wait(1)
		return
	end
	step("farm", "training")
	while alive() and os.clock() < t and errandsWaiting == 0 do
		leaveScope() -- the line's scope intro lands ~1-2s after we touched it, often once we are here
		if training() then
			tapBoost()
		end
		task.wait(0.2)
	end
end

-- loops ----------------------------------------------------------------------
local loops = {}
local function makeLoop(name, every, pass)
	local L = { on = false, gen = 0 }
	function L.set(state)
		L.on = state
		L.gen += 1
		if not state then
			marks[name] = nil
			return
		end
		local mine = L.gen
		local function alive()
			return L.on and L.gen == mine
		end
		task.spawn(function()
			while alive() do
				step(name, "pass")
				local okPass, err = pcall(pass, alive)
				if not okPass then
					warn("[snipe]", name, "pass threw:", err)
					task.wait(1)
				end
				step(name, "idle")
				task.wait(every)
			end
		end)
	end
	loops[name] = L
	return L
end

local farmWant = { hunt = false, train = false }
local farm = makeLoop("farm", 0, function(alive)
	if farmWant.hunt and os.clock() >= lockUntil then
		local res = withBody(function()
			return shootOnce(alive)
		end, true)
		if res == "none" then
			if farmWant.train then
				say(("no ticked rarity in range (edge Z %.0f): training"):format(reach()))
				withBody(function()
					trainUntil(os.clock() + IDLE_TRAIN, alive)
				end, true)
			else
				say(("no ticked rarity in range (edge Z %.0f)"):format(reach()))
				task.wait(1)
			end
		end
	elseif farmWant.hunt and farmWant.train and lockUntil - os.clock() >= TRAIN_MIN then
		withBody(function()
			trainUntil(lockUntil, alive)
		end, true)
	elseif farmWant.hunt then
		step("farm", "lock")
		task.wait(math.max(0.05, math.min(1, lockUntil - os.clock())))
	elseif farmWant.train then
		say(("training: %s points, edge Z %.0f"):format(fmt(player:GetAttribute("ScopePoints")), reach()))
		withBody(function()
			trainUntil(os.clock() + 5, alive)
		end, true)
	else
		task.wait(0.5)
	end
end)
local function setFarm()
	local on = farmWant.hunt or farmWant.train
	if on ~= farm.on then
		farm.set(on)
	end
	if not on then
		say("idle")
	end
end

-- the line's ScopeZone opens the scope ~1-2s after each landing; with the farm on, close it as it opens
table.insert(
	conns,
	Scope.Changed:Connect(function(active)
		if active and hideScope and farm.on then
			task.defer(leaveScope)
		end
	end)
)

-- pets -----------------------------------------------------------------------
local petWant = { equip = false, sell = false }
local lastBag = ""
local function bagSig(s)
	local ids = {}
	for _, p in s.Pets or {} do
		table.insert(ids, tostring(p.Id) .. (p.Equipped and "e" or ""))
	end
	table.sort(ids)
	return table.concat(ids, ",")
end
local pets = makeLoop("pets", PETS_EVERY, function()
	local s = Inventory.state
	if not s then
		return
	end
	local sig = bagSig(s)
	if petWant.equip and sig ~= lastBag then
		R.egg:FireServer("EquipBest")
		task.wait(1)
		s = Inventory.state
		sig = bagSig(s)
	end
	lastBag = sig
	if petWant.sell then
		local equipped, spare = 0, 0
		for _, p in s.Pets or {} do
			if p.Equipped then
				equipped += 1
			elseif not p.NoSell then
				spare += 1
			end
		end
		if spare > 0 and equipped >= (s.MaxEquipped or math.huge) then
			R.egg:FireServer("SellAll")
			task.wait(1)
			local left = 0
			for _, p in Inventory.state.Pets or {} do
				if not p.Equipped and not p.NoSell then
					left += 1
				end
			end
			if left < spare then
				stats.sold += spare - left
				first("SellAll from where you stand", spare - left)
			else
				first("SellAll refused (needs the sell pad?)")
			end
		end
	end
end)
local function setPets()
	local on = petWant.equip or petWant.sell
	if on ~= pets.on then
		pets.set(on)
	end
end

-- shop -----------------------------------------------------------------------
local shopWant = { train = false, gun = false, farm = false }
local backoff = {}

local function nextTraining()
	local after = AfkStation.after(AfkStation.level(player))
	return after and after.Price, after and after.Name
end
local function nextGun()
	local owned = GunShop.owned(player)
	local best = GunShop.best(player)
	local pick
	for _, g in GunShop.Guns do
		local gun = GunShop.ById[g[1]] or g
		local id = gun.Id or g[1]
		local order = gun.Order or id
		if not owned[id] and order > (best and best.Order or 0) and (not pick or order < pick.order) then
			pick = { id = id, order = order, price = GunShop.price(player, gun), name = gun.Name or g[2] }
		end
	end
	return pick
end
local function farmPlot()
	return Farm.plotOf(player.UserId)
end
local function nextFarm()
	local level = player:GetAttribute("FarmLevel") or 1
	return Farm.Prices[level + 1], level
end

local function buyTraining(price, name)
	local before = AfkStation.level(player)
	R.afkUp:FireServer()
	task.wait(1)
	if AfkStation.level(player) > before then
		stats.bought += 1
		say(("bought training %s for $%s"):format(tostring(name), fmt(price)))
		return true
	end
	return false
end
local function buyGun(g)
	local pad
	for _, p in CollectionService:GetTagged(GunShop.PadTag) do
		if p:IsA("BasePart") and p:IsDescendantOf(workspace) then
			pad = p
		end
	end
	if not pad then
		first("no gun pad")
		return false
	end
	return withBody(function()
		-- the errand may have queued behind the farm for a while: a stop since then cancels it
		if not shopWant.gun then
			return false
		end
		leaveScope()
		if not moveTo(pad.Position) then
			return false
		end
		task.wait(0.2)
		R.gunBuy:FireServer(g.id)
		task.wait(1)
		if GunShop.owned(player)[g.id] then
			stats.bought += 1
			say(("bought gun %s for $%s"):format(tostring(g.name), fmt(g.price)))
			return true
		end
		return false
	end)
end
local function buyFarm(price)
	local level = player:GetAttribute("FarmLevel") or 1
	R.farmUp:FireServer()
	task.wait(1)
	if (player:GetAttribute("FarmLevel") or 1) > level then
		first("FarmUpgrade from where you stand")
		stats.bought += 1
		say(("upgraded the farm for $%s"):format(fmt(price)))
		return true
	end
	-- the game's button sits on a board in your plot: stand at it and try once more
	local plot = farmPlot()
	local board = plot and plot:FindFirstChild("Upgrade", true)
	local screen = board and board:FindFirstChild("Screen")
	if not (screen and screen:IsA("BasePart")) then
		first("FarmUpgrade refused and no board found")
		return false
	end
	return withBody(function()
		if not shopWant.farm then
			return false
		end
		leaveScope()
		moveTo(screen.Position - screen.CFrame.LookVector * 4 - Vector3.new(0, screen.Size.Y / 2, 0))
		task.wait(0.3)
		R.farmUp:FireServer()
		task.wait(1)
		if (player:GetAttribute("FarmLevel") or 1) > level then
			first("FarmUpgrade at the board")
			stats.bought += 1
			say(("upgraded the farm for $%s"):format(fmt(price)))
			return true
		end
		first("FarmUpgrade refused at the board too")
		return false
	end)
end

local shop = makeLoop("shop", SHOP_EVERY, function()
	local cash = money()
	local options = {}
	local now = os.clock()
	if shopWant.train and now >= (backoff.train or 0) then
		local price, name = nextTraining()
		if price and price <= cash then
			table.insert(options, { price, "train", name })
		end
	end
	if shopWant.gun and now >= (backoff.gun or 0) then
		local g = nextGun()
		if g and g.price <= cash then
			table.insert(options, { g.price, "gun", g })
		end
	end
	if shopWant.farm and now >= (backoff.farm or 0) then
		local price = nextFarm()
		if price and price <= cash then
			table.insert(options, { price, "farm" })
		end
	end
	table.sort(options, function(a, b)
		return a[1] < b[1]
	end)
	local o = options[1]
	if not o then
		return
	end
	step("shop", "buy " .. o[2])
	local ok
	if o[2] == "train" then
		ok = buyTraining(o[1], o[3])
	elseif o[2] == "gun" then
		ok = buyGun(o[3])
	else
		ok = buyFarm(o[1])
	end
	if not ok then
		backoff[o[2]] = os.clock() + SHOP_BACKOFF
		first("buy not reflected: " .. o[2])
	end
end)
local function setShop()
	local on = shopWant.train or shopWant.gun or shopWant.farm
	if on ~= shop.on then
		shop.set(on)
	end
end

-- index ----------------------------------------------------------------------
local index = makeLoop("index", INDEX_EVERY, function()
	local okC, claimable = pcall(AnimalIndex.claimable, player)
	if not (okC and type(claimable) == "table") then
		return
	end
	for name in claimable do
		R.claimTrail:FireServer(name)
		task.wait(1)
		if AnimalIndex.claimed(player)[name] then
			stats.trails += 1
			say("claimed the " .. tostring(name) .. " index trail")
		else
			first("ClaimTrail not reflected", name)
		end
	end
end)

-- watchdog -------------------------------------------------------------------
local watching = true
task.spawn(function()
	while watching do
		task.wait(5)
		for name, m in pairs(marks) do
			if loops[name] and loops[name].on and m[1] ~= "training" and m[1] ~= "idle" and os.clock() - m[2] > WATCHDOG then
				warn(("[snipe] %s stuck %ds at: %s"):format(name, os.clock() - m[2], m[1]))
				m[2] = os.clock()
			end
		end
	end
end)

-- the scope slider is how much of your points go into zoom: all of them
if (player:GetAttribute("ScopeUse") or 1) < 1 then
	R.scopeUse:FireServer(1)
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Snipe for Animals", statusBar = true })
if not Window then
	watching = false
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "crosshair")
local FarmBox = Tab:AddLeftGroupbox("Hunt and train", "crosshair")
local PetBox = Tab:AddLeftGroupbox("Pets", "paw-print")
local ShopBox = Tab:AddRightGroupbox("Auto buy", "shopping-cart")
local IndexBox = Tab:AddRightGroupbox("Index", "book-open")

local function guarded(fn)
	return function(state)
		local okCb, err = pcall(fn, state)
		if not okCb then
			warn("[snipe] toggle failed:", err)
		end
	end
end

FarmBox:AddToggle("Hunt", {
	Text = "自动狩猎（范围内最佳）",
	Tooltip = "站在射击线射击瞄准镜可达的最高报酬动物，每次击杀锁定一次（4-12 秒）。新种类算 x4",
	Default = false,
	Callback = guarded(function(state)
		farmWant.hunt = state
		setFarm()
	end),
})
FarmBox:AddDropdown("Rarities", {
	Text = "要狩猎的稀有度",
	Tooltip = "只射这些等级。开启自动训练时，范围内无可勾选项的时间用于训练",
	Values = Eggs.TierOrder,
	Default = Eggs.TierOrder,
	Multi = true,
	Callback = function(picked)
		table.clear(rarityOn)
		for t in ticked(picked) do
			rarityOn[t] = true
		end
	end,
})
FarmBox:AddDropdown("PickBy", {
	Text = "选择依据",
	Tooltip = "现金：范围内收益最高的已勾选动物。最稀有：范围内最高等级，平局按现金。",
	Values = { "Cash", "Rarest" },
	Default = "Cash",
	Multi = false,
	Callback = function(v)
		pickRarest = v == "Rarest"
	end,
})
FarmBox:AddToggle("HideScope", {
	Text = "隐藏瞄准视野",
	Tooltip = "刷取运行时每当狙击镜打开就关闭它：正常镜头，捕获不变",
	Default = true,
	Callback = function(state)
		hideScope = state
		if state and farm.on then
			leaveScope()
		end
	end,
})
FarmBox:AddToggle("Lucky", {
	Text = "使用幸运狙击充能",
	Tooltip = "每次射击消耗一个你拥有的幸运狙击（保证金 / 红宝石 / 彩虹，大小 5x-30x）用于上方选择的目标。需要游戏自带幸运开关开启。绝不购买充能",
	Default = false,
	Callback = function(state)
		useLucky = state
	end,
})
FarmBox:AddToggle("Train", {
	Text = "自动训练（瞄准范围）",
	Tooltip = "站在训练目标上练瞄准点（距离）并接受每个 x2 气泡。开启自动狩猎时在每个击杀锁中训练",
	Default = false,
	Callback = guarded(function(state)
		farmWant.train = state
		setFarm()
	end),
})

PetBox:AddToggle("Equip", {
	Text = "自动装备最佳",
	Tooltip = "背包变化时从任意位置按游戏的装备最佳",
	Default = false,
	Callback = guarded(function(state)
		petWant.equip = state
		setPets()
	end),
})
PetBox:AddToggle("Sell", {
	Text = "自动出售备用品",
	Tooltip = "围栏满时全部出售：出售所有未装备且未锁定的宠物",
	Default = false,
	Callback = guarded(function(state)
		petWant.sell = state
		setPets()
	end),
})

local function shopToggle(idx, key, text, tip)
	ShopBox:AddToggle(idx, {
		Text = text,
		Tooltip = tip,
		Default = false,
		Callback = guarded(function(state)
			shopWant[key] = state
			setShop()
		end),
	})
end
shopToggle("BuyTrain", "train", "Training target", "The next training target as soon as you can afford it: more scope points per shot")
shopToggle("BuyGun", "gun", "Guns", "The next gun in the shop (better luck dice); hops to the shop pad to buy, it equips itself")
shopToggle("BuyFarm", "farm", "Farm upgrade", "The next farm level: more pets on your pen")
ShopBox:AddLabel("One buy per pass, the cheapest affordable first. Cash only, never Robux.", true)

IndexBox:AddToggle("Trails", {
	Text = "自动领取图鉴轨迹",
	Tooltip = "领取已完成关卡的图鉴轨迹（现金或瞄准加成百分比）",
	Default = false,
	Callback = guarded(index.set),
})

local note, nextStrip = "idle", 0
table.insert(
	conns,
	RunService.Heartbeat:Connect(function()
		if pending then
			note, pending = pending, nil
		end
		local now = os.clock()
		if now < nextStrip then
			return
		end
		nextStrip = now + 0.5
		local ls = player:FindFirstChild("leaderstats")
		local earning = ls and ls:FindFirstChild("Earning")
		local edge = reach()
		local _, stageN = ScopeReach.stageAt(edge - 0.01)
		local tp, tname = nextTraining()
		pcall(Window.SetStatus, Window, {
			{ "Cash", "$" .. fmt(money()) .. (earning and (" (" .. tostring(earning.Value) .. ")") or "") },
			{ "Points", fmt(player:GetAttribute("ScopePoints")) },
			{ "Range", ("Z %d (stage %s)"):format(edge, tostring(stageN or "-")) },
			{ "Target", tname and ("next %s $%s"):format(tname, fmt(tp)) or "max" },
			{ "Caught", ("%d (%d shots)"):format(stats.caught, stats.shots) },
			{ "Lucky", ("%d left, %d used"):format(LuckySnipe.owned(player), stats.lucky) },
			{ "x2", tostring(stats.boosts) },
			{ "Best", stats.best },
			{ "Now", note },
		})
	end)
)

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("SnipeForAnimals", {})

local VirtualUser = game:GetService("VirtualUser")
table.insert(
	conns,
	player.Idled:Connect(function()
		pcall(function()
			VirtualUser:CaptureController()
			VirtualUser:ClickButton2(Vector2.new())
		end)
	end)
)

-- close ----------------------------------------------------------------------
local function stopAll()
	farmWant.hunt, farmWant.train = false, false
	petWant.equip, petWant.sell = false, false
	shopWant.train, shopWant.gun, shopWant.farm = false, false, false
	for _, L in pairs(loops) do
		L.set(false)
	end
	watching = false
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
	if not onLine() then
		leaveScope()
	end
end

Library:OnUnload(function()
	stopAll()
	getgenv().snipeAnimalsStop = nil
end)

getgenv().snipeAnimalsStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().snipeAnimalsStop = nil
end
