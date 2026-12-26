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

--[[ Snipe for Fish -- charter boat, best fish in range, rapid training, cubes, equip, sell, buy, claim (96465089454093)

     BOAT    : every 600s. CharterBoard() works from anywhere in the last 45s before departure; the server puts you
               aboard. CharterPlan.jumps(trip, userId, zone, opens, tier) is the whole frenzy, known in advance:
               CharterShot(jumpId, serverTime, position on its arc) every 0.27s, then CharterShot(0, t, pos) is the
               kraken (24 HP alone). CharterPick({ids}) keeps 3, CharterDone() sells the rest at half.
               2026-12-17: 108 of 108 shots, kraken dead in 6.5s, income 77K/s -> 20.2M/s, +$947M.
     SNIPE   : Snipe(fishId, lucky, serverTime) from the snipe line. Every fish is on a fixed schedule
               (Animal.schedFish), so the best one in range is computed, not scanned. One use per fish, 1.2s apart.
               The server caches your range at ScopeOpen (itself refused off the line): without a new one, shots past the OLD range answer
               "Past max range!" however much power you gained (140 misses in a row).
     TRAIN   : Rep(false) on your own dummy's pad, spammed (the server caps it at ~2.5/s), plus Rep(true) every 0.5s,
               which keeps "rapid" on for good: ~4.6 reps/s. With Snipe on, each shot is a 0.24s teleport to the line
               and back; the reps carry on. 60s of both: power 1985 -> 5838, 29 fish.
     CUBES   : Deep Freeze event (until Jan 4): the first fish from each frozen zone drops a Cryo Cube;
               DeepFreezeInsert() within 26 studs of the Cryo Chamber. Frozen zones change every 30 min.
     LUCKY   : Snipe(id, true, t) spends one lucky throw you own (15K/s fish against ~600/s). Never buys any.
     SELL    : PlaceBest() then SellMany({uid, ...}), from anywhere. A loose fish better than your worst placed one,
               or of a ticked rarity, is never sold. Price = income x 20. Bag is 60.
     BUY     : BuyBar(), BuyRing(next), ExpandPlot(), from anywhere. Tiers cannot be skipped (BuyRing(12) from 6: no reply).
               Buying also keeps the game's "Sniper Upgrade!" box away: it shows while you can afford the next one.
     CLAIMS  : ClaimIndexAll, QuestClaim, SeasonQuestClaim, SeasonClaimAll, ForeverClaim (free steps), ClaimFree,
               DailyClaim, OfflineClaim, from anywhere.

     SCOPE   : touching the line or the dummy opens the game's scope / training view through ThrowController.Enter /
               TrainController.Begin. Both are no-ops while the farm runs and are put back on stop.
     Movement: teleport, in steps of HOP studs (340 held once). Z.moves 2026-12-17: hop 150, glide 3000, no pull-back.

     Probed and dead (do not re-probe):
       Snipe off the line / past the range / a fish not departed   refused by the server
       ScopeOpen(1e9)                    range follows your real Power, the argument is ignored
       line dwell under 0.24s            "Stand on the snipe line!"
       DeepFreezeInsert from far         "Go to the Cryo Chamber!"
       SetWorld(2)                       "Coming soon!"
       minigames                         max 1 rep/s, worse than training, and they post to a public leaderboard
     Not wired: every Robux product, FreeGiftClaim (no reply), PlaceEgg / OpenEgg (none owned, untested),
       RedeemCode (no codes known), FrozenTide presents (admin event).

     RightControl opens / closes the panel (so does the Zegion logo). Stop: getgenv().snipeFishStop() ]]

-- config ---------------------------------------------------------------------
local SHOT_GAP = 1.22 -- seconds between snipes; 1.1 drew "Too fast!" on half the shots
local LINE_DWELL = 0.24 -- on the line before the shot; 0.2 was refused once in three
local REP_GAP = 0.06 -- rep spam; the server caps the rate itself, a slower beat loses reps to jitter
local BONUS_GAP = 0.5 -- the bonus rep that keeps "rapid" on
local SCOPE_EVERY = 20 -- refresh the server's copy of your range this often (and on any "Past max range!")
local RANGE_MARGIN = 2 -- studs inside the server's range a target must be
local FROZEN_WEIGHT = 4.5 -- a frozen zone's fish: 25% chance of the x15 DEEP FROZEN mutation
local BOARD_LEAD = 15 -- board this many seconds before departure; raise it if the boat fills up (5 seats)
local BOAT_GAP = 0.27 -- between boat shots; the server's own gap is 0.26
local HOP = 140 -- studs per teleport step
local ARRIVE = 4 -- studs from a spot that count as being there
local FISH_EVERY = 3 -- equip / sell pass
local BUY_EVERY = 1
local BUY_BACKOFF = 10 -- a buy the server did not reflect is not retried for this long
local CLAIM_EVERY = 60
local AFK_EVERY = 60
local WATCHDOG = 45

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local player = Players.LocalPlayer

if getgenv and getgenv().snipeFishStop then
	getgenv().snipeFishStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[snipefish]", ...)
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
local function first(name, ...) -- one console line the first time a branch runs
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
local Shared = ReplicatedStorage:WaitForChild("Shared", 15)
if not (Shared and Shared:FindFirstChild("Client") and Shared.Client:FindFirstChild("CharterState")) then
	warn("[snipefish] Shared.Client.CharterState not found: not Snipe for Fish, or the game changed")
	return
end
local peek = require(ReplicatedStorage:WaitForChild("Fusion")).peek
local State = require(Shared.Client.State)
local FishSchool = require(Shared.Client.FishSchool)
local CharterState = require(Shared.Client.CharterState)
local CharterBoat = require(Shared.Client.CharterBoat)
local FreezeState = require(Shared.Client.DeepFreezeState)
local Animal = require(Shared.Lib.Animal)
local Net = require(Shared.Lib.Net)
local ClientRegistry = require(Shared.Lib.ClientRegistry)
local CharterPlan = require(Shared.Lib.CharterPlan)
local GameConfig = require(Shared.Configs.GameConfig)
local Charter = require(Shared.Configs.Charter)

local stats = { caught = 0, missed = 0, sold = 0, bought = 0, lucky = 0, cubes = 0, trips = 0, best = "-" }

local function now()
	return workspace:GetServerTimeNow()
end

local function fmt(n)
	n = tonumber(n) or 0
	local units = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }
	local i = 1
	while math.abs(n) >= 1000 and i < #units do
		n /= 1000
		i += 1
	end
	return (i == 1 and "%d%s" or "%.2f%s"):format(n, units[i])
end
assert(fmt(999) == "999" and fmt(1500) == "1.50K" and fmt(2.5e9) == "2.50B", "fmt")

-- an InvokeServer has no timeout and some of these never reply: give up on a clock, the parked thread is harmless
local function invoke(name, ...)
	local args = table.pack(...)
	local done, ok, reply = false, false, nil
	task.spawn(function()
		ok, reply = pcall(function()
			return Net:InvokeServer(name, table.unpack(args, 1, args.n))
		end)
		done = true
	end)
	local t0 = os.clock()
	while not done and os.clock() - t0 < 5 do
		task.wait()
	end
	if ok then
		return reply
	end
	return nil
end
local function accepted(reply)
	return reply == true or (type(reply) == "table" and reply.ok == true)
end
local function reason(reply)
	return type(reply) == "table" and tostring(reply.err) or "no reply"
end

local function root()
	local ch = player.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	if hum and hrp and hum.Health > 0 then
		return hrp
	end
	return nil
end

-- returns whether we are there; teleports in steps so no single jump is longer than HOP
local function tp(pos)
	for _ = 1, 30 do
		local hrp = root()
		if not hrp then
			return false
		end
		local d = pos - hrp.Position
		local last = d.Magnitude <= HOP
		hrp.CFrame = CFrame.new(last and pos or hrp.Position + d.Unit * HOP)
		hrp.AssemblyLinearVelocity = Vector3.zero
		if last then
			return true
		end
		task.wait(0.05)
	end
	first("teleport never arrived", tostring(pos))
	return false
end
local function at(pos)
	local hrp = root()
	return hrp ~= nil and (hrp.Position - pos).Magnitude < ARRIVE
end

-- the spots are read from the game's tagged pads once, then kept: streaming can drop the parts later
local spots = {}
local function findSpots()
	if spots.pad and spots.line and spots.plot == player:GetAttribute("Plot") then
		return true
	end
	local zone
	for _, p in CollectionService:GetTagged("Pad") do
		if p:IsA("BasePart") and p:IsDescendantOf(workspace) then
			local kind = p:GetAttribute("PadType")
			if kind == "Bar" and p:GetAttribute("PlotIndex") == player:GetAttribute("Plot") then
				spots.pad = p.Position + Vector3.new(0, 3.5, 0)
				spots.plot = player:GetAttribute("Plot")
			elseif kind == "Throw" then
				zone = p
			end
		end
	end
	if spots.pad and zone then
		local half = zone.Size.X / 2 - 6
		local x0, z = zone.Position.X, zone.Position.Z - 4
		spots.line = Vector3.new(math.clamp(spots.pad.X, x0 - half, x0 + half), spots.pad.Y, z)
		-- the end of the line nearest the chamber is inside its 26 studs: insert without leaving the line
		spots.chamberLine = function(chamber)
			return Vector3.new(math.clamp(chamber.X, x0 - half, x0 + half), spots.pad.Y, z)
		end
	end
	return spots.pad ~= nil and spots.line ~= nil
end

-- one owner of the character at a time. The farm re-takes the body the moment it frees it, so it stands aside
-- while an errand (the boat) waits
local bodyBusy, errandsWaiting = false, 0
local function withBody(fn, low)
	if not low then
		errandsWaiting += 1
	end
	while bodyBusy or (low and errandsWaiting > 0) do
		task.wait(0.05)
	end
	if not low then
		errandsWaiting -= 1
	end
	bodyBusy = true
	local ok, a = pcall(fn)
	bodyBusy = false
	if not ok then
		warn("[snipefish] errand threw:", a)
		return nil
	end
	return a
end

-- loops ----------------------------------------------------------------------
local loops = {}
local function makeLoop(name, every, pass)
	local L = { on = false, gen = 0 }
	function L.set(state)
		if state == L.on then
			return
		end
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
					warn("[snipefish]", name, "pass threw:", err)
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

-- snipe ----------------------------------------------------------------------
local want = { hunt = false, train = false, cubes = false }
local useLucky = false
local used = {} -- fish ids already shot: each is good once
local range, rangeAt = 0, -math.huge
local nextShot = 0
local bagFullUntil = 0
local insertAt = 0

local function refreshRange()
	local r = invoke("ScopeOpen", player:GetAttribute("Power"))
	if type(r) == "table" and r.ok and tonumber(r.range) then
		if r.range > range + 1 then
			say(("range %d studs (zone %s)"):format(r.range, tostring(GameConfig.Tunnels[r.tunnel] and GameConfig.Tunnels[r.tunnel].Zone)))
		end
		range = r.range
		rangeAt = os.clock()
	end
end

local function frozenZones()
	local set = {}
	if ReplicatedStorage:GetAttribute("DeepFreezeOn") and (ReplicatedStorage:GetAttribute("DeepFreezeEnds") or 0) > now() then
		for z in tostring(ReplicatedStorage:GetAttribute("DeepFreezeZones") or ""):gmatch("%d+") do
			set[tonumber(z)] = true
		end
	end
	return set
end
local function cubeNeeded(zone)
	local got = peek(FreezeState.Got) or {}
	return got[tostring(zone)] == nil and got[zone] == nil
end

-- the best live fish in range; a frozen zone that still owes a cube beats everything. Second return: it is for a cube
local function bestFish()
	local t = now()
	local ring, wall = peek(State.Ring), Animal.scopeRange(player:GetAttribute("Power"))
	local econ = GameConfig.econOf(player)
	local frozen = frozenZones()
	local best, bestScore, bestCube = nil, 0, false
	for ti, T in GameConfig.Tunnels do
		if T.D <= range - RANGE_MARGIN then
			local cube = want.cubes and frozen[T.Zone] and cubeNeeded(T.Zone) or false
			if want.hunt or cube then
				local a, b = Animal.schedRange(ti, t - 32, t)
				for i = a, b do
					local id = Animal.schedId(ti, i)
					local age = t - Animal.schedDepart(ti, i)
					if not used[id] and age > 0.6 then
						local _, sp = Animal.schedFish(ti, i, ring, wall, FishSchool.halfWidth)
						if sp and Animal.crossPlan(sp).total - age > 1.2 then
							local score = Animal.income({ k = sp.k, s = 1, m = 1 }, econ) * (frozen[T.Zone] and FROZEN_WEIGHT or 1)
							if (cube and not bestCube) or (cube == bestCube and score > bestScore) then
								best, bestScore, bestCube = id, score, cube
							end
						end
					end
				end
			end
		end
	end
	return best, bestCube
end

local function toLine()
	step("farm", "to line")
	if at(spots.line) then
		return true
	end
	if not tp(spots.line) then
		return false
	end
	task.wait(math.max(LINE_DWELL, nextShot - os.clock()))
	return true
end

local function shoot(id, cube)
	if not toLine() then
		return
	end
	if os.clock() - rangeAt > SCOPE_EVERY then
		refreshRange()
	end
	local lucky = useLucky and not cube and (peek(State.LuckyThrows) or 0) > 0
	local r
	for _ = 1, 5 do
		step("farm", "snipe")
		r = invoke("Snipe", id, lucky, now())
		if reason(r) ~= "Stand on the snipe line!" then
			break
		end
		task.wait(0.06)
	end
	if accepted(r) then
		used[id] = true
		nextShot = os.clock() + SHOT_GAP
		stats.caught += 1
		if lucky then
			stats.lucky += 1
		end
		local def = GameConfig.Animals[r.k]
		stats.best = ("%s $%s/s"):format(def and def.Name or tostring(r.k), fmt(r.income))
		if cube then
			stats.cubes += 1
			log("cube shot: zone", r.zone)
		end
		say((lucky and "lucky: " or "caught ") .. stats.best)
		return
	end
	local why = reason(r)
	stats.missed += 1
	first("refused: " .. why, id)
	nextShot = os.clock() + 0.3
	if why:find("range") then
		rangeAt = -math.huge
	elseif why:find("Backpack") then
		bagFullUntil = os.clock() + 5
		say("bag full: turn on Sell weak fish")
	elseif why ~= "Too fast!" then
		used[id] = true
	end
end

local function insertCubes()
	local held = peek(FreezeState.Held) or 0
	if held <= 0 or os.clock() < insertAt then
		return
	end
	local lobby = workspace:FindFirstChild("LobbyAssets")
	local chamber = lobby and lobby:FindFirstChild("CryoChamber")
	if not chamber then
		return
	end
	step("farm", "insert cubes")
	insertAt = os.clock() + 10
	if tp(spots.chamberLine(chamber:GetPivot().Position)) then
		task.wait(0.4)
		local r = invoke("DeepFreezeInsert")
		if accepted(r) then
			say(("inserted %d cryo cube(s)"):format(held))
		else
			first("insert refused", reason(r))
		end
	end
end

-- controllers the game opens when you touch the line / the dummy: muted while the farm runs, restored on stop
local muted = {}
local function mute(on)
	for name, method in { ThrowController = "Enter", TrainController = "Begin" } do
		local c = ClientRegistry.TryGet(name)
		if c and on and not muted[name] then
			muted[name] = c[method]
			c[method] = function() end
		elseif c and not on and muted[name] then
			c[method] = muted[name]
			muted[name] = nil
		end
	end
end

local reps = makeLoop("reps", REP_GAP, function(alive)
	local bonusAt = 0
	while alive() do
		step("reps", "idle")
		if not bodyBusy or loops.farm.holding then
			Net:FireServer("Rep", false)
			if os.clock() >= bonusAt then
				bonusAt = os.clock() + BONUS_GAP
				Net:FireServer("Rep", true)
			end
		end
		task.wait(REP_GAP)
	end
end)

local farm
farm = makeLoop("farm", 0.03, function()
	if not findSpots() then
		say("can't find your training pad or the snipe line yet")
		task.wait(1)
		return
	end
	local waited = false
	step("farm", "idle") -- the boat can hold the body for two minutes: that wait is not a stall
	withBody(function()
		farm.holding = true
		local ok, err = pcall(function()
			-- the dwell on the line overlaps the cooldown: leave the pad that much early
			local lead = at(spots.line) and 0 or LINE_DWELL
			if os.clock() >= nextShot - lead and os.clock() >= bagFullUntil and (want.hunt or want.cubes) then
				if range == 0 and toLine() then
					refreshRange()
					if range == 0 then
						nextShot = os.clock() + 1 -- asking faster than that only draws "Too fast!"
						say("waiting for the server to give a range")
					end
				end
				local id, cube = bestFish()
				if id then
					shoot(id, cube)
				else
					nextShot = os.clock() + 0.5
				end
			end
			if want.cubes then
				insertCubes()
			end
			local home = want.train and spots.pad or spots.line
			if not at(home) then
				step("farm", "home")
				tp(home)
			elseif want.train and not want.hunt then
				say("training")
			end
		end)
		farm.holding = false
		if not ok then
			error(err, 0)
		end
		waited = true
	end, true)
	if not waited then
		task.wait(0.5)
	end
end)
local function setFarm()
	local on = want.hunt or want.train or want.cubes
	mute(on)
	farm.set(on)
	reps.set(want.train)
	if not on then
		say("idle")
	end
end

-- boat -----------------------------------------------------------------------
local function departure()
	local dep = ReplicatedStorage:GetAttribute("CharterDep")
	if type(dep) == "number" and now() < dep + Charter.T.End then
		return dep -- a skipped wait moves this one earlier than the schedule
	end
	return Charter.scheduledDep(now())
end
local function aboard()
	local trip = player:GetAttribute("CharterTrip")
	return type(trip) == "number" and trip == ReplicatedStorage:GetAttribute("CharterId")
end

local function finishHaul()
	local haul = peek(CharterState.Haul)
	if type(haul) ~= "table" or type(haul.list) ~= "table" then
		return false
	end
	local list = table.clone(haul.list)
	table.sort(list, function(a, b)
		return (a.value or 0) > (b.value or 0)
	end)
	local ids = {}
	for i = 1, math.min(#list, (haul.picks or Charter.Keep) - (haul.used or 0)) do
		ids[i] = list[i].id
	end
	step("boat", "pick")
	local r = #ids > 0 and invoke("CharterPick", ids) or nil
	if #ids > 0 and not accepted(r) then
		warn("[snipefish] CharterPick refused:", reason(r))
		return false -- never sell the haul before the picks are safe
	end
	local sold = invoke("CharterDone")
	CharterState.Haul:set(false) -- the game's own pick screen stays up otherwise
	stats.trips += 1
	say(("boat: kept %d of %d (best $%s/s), sold the rest for $%s"):format(
		#ids,
		#list,
		fmt(list[1] and list[1].value),
		fmt(type(sold) == "table" and sold.cash or 0)
	))
	return true
end

local function ride(dep, alive)
	local opens, zone, tier = player:GetAttribute("CharterOpens"), player:GetAttribute("CharterZone"), player:GetAttribute("CharterTier")
	if not (opens and zone and tier) then
		first("aboard without a plan")
		return
	end
	local origin, sea = CharterBoat.seaSpot(1), CharterBoat.sea()
	local start = dep + Charter.T.Frenzy
	local plan = CharterPlan.jumps(ReplicatedStorage:GetAttribute("CharterId"), player.UserId, zone, opens, tier)
	say(("boat: zone %d, %d jumps"):format(zone, #plan))
	local econ = GameConfig.econOf(player)

	-- the same arc the game draws (CharterFish place())
	local function position(j, t)
		local look = (origin * CFrame.Angles(0, -j.ang, 0)).LookVector
		local out = Vector3.new(look.X, 0, look.Z).Unit
		local mid = Vector3.new(origin.X, sea.Position.Y, origin.Z) + out * j.dist
		local half = (Vector3.new(-look.Z, 0, look.X) * math.cos(j.dir) + out * math.sin(j.dir) * 0.4).Unit * (j.travel / 2)
		local a = math.clamp((t - start - j.t) / j.air, 0, 1)
		return (mid - half):Lerp(mid + half, a) + Vector3.new(0, 4 * j.peak * a * (1 - a), 0)
	end

	local shot, hits, misses, lastShot = {}, 0, 0, 0
	while alive() and aboard() and now() < dep + Charter.T.BigOne do
		step("boat", "frenzy")
		if os.clock() - lastShot >= BOAT_GAP then
			local best, bestScore = nil, 0
			local t = now()
			for _, j in plan do
				local age = t - start - j.t
				if j.ring <= opens and not shot[j.id] and age > 0.05 and age < j.air - 0.1 then
					-- golden first, then whatever is about to dive, then value
					local score = (j.gold and 1e60 or 0)
						+ (j.air - age < 0.4 and 1e50 or 0)
						+ Animal.income({ k = j.k, s = 1, m = 1 }, econ)
					if score > bestScore then
						best, bestScore = j, score
					end
				end
			end
			if best then
				shot[best.id] = true
				lastShot = os.clock()
				local pos = position(best, t)
				task.spawn(function()
					local r = invoke("CharterShot", best.id, t, pos)
					if accepted(r) then
						hits += 1
					else
						misses += 1
						first("boat shot refused: " .. reason(r))
					end
				end)
			end
		end
		task.wait()
	end
	local kraken = (sea * CFrame.new(Charter.Boss.Dist, 6, 0)).Position
	while alive() and aboard() and now() < dep + Charter.T.Haul and peek(CharterState.BossDead) ~= true and peek(CharterState.Haul) == false do
		step("boat", "kraken")
		invoke("CharterShot", 0, now(), kraken)
		task.wait(BOAT_GAP)
	end
	log(("boat: %d hits, %d misses, kraken %s"):format(hits, misses, tostring(peek(CharterState.BossDead))))
	while alive() and type(peek(CharterState.Haul)) ~= "table" and now() < dep + Charter.T.End + 5 do
		step("boat", "wait for the haul")
		task.wait(0.1)
	end
	for _ = 1, 5 do
		if finishHaul() then
			return
		end
		task.wait(1)
	end
	first("no haul after the trip")
end

local riddenDep -- CharterTrip outlives the haul by a moment: without this the same trip is ridden twice
local boat = makeLoop("boat", 0.5, function(alive)
	if type(peek(CharterState.Haul)) == "table" then
		finishHaul() -- left over from a trip that ended before the script started
	end
	local dep = departure()
	local left = dep - now()
	if dep == riddenDep or (not aboard() and (left > BOARD_LEAD or left < 0.5)) then
		return
	end
	withBody(function()
		while alive() and not aboard() and now() < dep + 3 do
			step("boat", "board")
			if now() < dep and not peek(CharterState.Aboard) then
				local r = invoke("CharterBoard")
				if accepted(r) then
					say("boat: aboard, waiting to leave")
				else
					say("boat: " .. reason(r))
				end
			end
			task.wait(1)
		end
		if alive() and aboard() then
			ride(dep, alive)
			if alive() then
				riddenDep = dep -- switched off mid-trip stays unset, so switching back on resumes it
			end
		elseif alive() then
			say("boat: missed this trip")
		end
	end)
end)

-- fish -----------------------------------------------------------------------
local fishWant = { equip = false, sell = false }
local keepRarity = { Exclusive = true }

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

-- uids safe to sell: loose, not a kept rarity, and no better than the worst placed fish on a FULL plot
local function sellable(inv, placed, slots, income, kept)
	local on, floor = {}, math.huge
	for _, uid in placed do
		on[uid] = true
		if inv[uid] then
			floor = math.min(floor, income(inv[uid]))
		end
	end
	local out = {}
	if #placed < slots then
		return out
	end
	for uid, f in inv do
		if not on[uid] and not kept(f) and income(f) <= floor then
			table.insert(out, uid)
		end
	end
	return out
end
do
	local inv = { a = { v = 5 }, b = { v = 9 }, c = { v = 1 }, d = { v = 2, keep = true } }
	local inc = function(f)
		return f.v
	end
	local keep = function(f)
		return f.keep
	end
	local out = sellable(inv, { "a" }, 1, inc, keep)
	assert(#out == 1 and out[1] == "c" and #sellable(inv, { "a" }, 2, inc, keep) == 0, "sellable")
end

local lastBag = ""
local function bagSig()
	local ids = {}
	for uid in peek(State.Inv) do
		table.insert(ids, uid)
	end
	table.sort(ids)
	return table.concat(ids, ",") .. "/" .. tostring(peek(State.Slots))
end
local fish = makeLoop("fish", FISH_EVERY, function()
	local sig = bagSig()
	if sig == lastBag then
		return
	end
	if fishWant.equip then
		step("fish", "equip best")
		invoke("PlaceBest")
		task.wait(0.4)
	end
	if fishWant.sell then
		local econ = GameConfig.econOf(player)
		local list = sellable(peek(State.Inv), peek(State.Placed), peek(State.Slots), function(f)
			return Animal.income(f, econ)
		end, function(f)
			local def = GameConfig.Animals[f.k]
			return def == nil or keepRarity[def.Rarity] == true
		end)
		if #list > 0 then
			step("fish", "sell")
			invoke("SellMany", list)
			task.wait(0.4)
			local inv, gone = peek(State.Inv), 0
			for _, uid in list do
				if not inv[uid] then
					gone += 1
				end
			end
			stats.sold += gone
			if gone > 0 then
				bagFullUntil = 0
			end
			log(("sold %d of %d loose fish"):format(gone, #list))
		end
	end
	lastBag = bagSig()
end)
local function setFish()
	lastBag = ""
	fish.set(fishWant.equip or fishWant.sell)
end

-- shop -----------------------------------------------------------------------
local shopWant = { bar = false, ring = false, slots = false }
local backoff = {}
local SHOP = {
	{
		key = "bar",
		label = "training dummy",
		level = function()
			return peek(State.Bar)
		end,
		price = function(econ, level)
			return econ.Bars[level + 1]
		end,
		buy = function()
			return invoke("BuyBar")
		end,
	},
	{
		key = "ring",
		label = "harpoon",
		level = function()
			return peek(State.Ring)
		end,
		price = function(econ, level)
			return econ.Rings[level + 1]
		end,
		buy = function(level)
			return invoke("BuyRing", level + 1)
		end,
	},
	{
		key = "slots",
		label = "plot slots",
		level = function()
			return peek(State.Slots)
		end,
		price = function(econ, level)
			return econ.Slots[(level - (GameConfig.StartSlots or 10)) / 2 + 1] -- two slots per upgrade
		end,
		buy = function()
			return invoke("ExpandPlot")
		end,
	},
}
local shop = makeLoop("shop", BUY_EVERY, function(alive)
	for _, row in SHOP do
		if alive() and shopWant[row.key] and os.clock() >= (backoff[row.key] or 0) then
			local level = row.level()
			local price = row.price(GameConfig.Econ[GameConfig.econOf(player)], level)
			if type(price) == "number" and price <= (peek(State.Money) or 0) then
				step("shop", "buy " .. row.label)
				local r = row.buy(level)
				local t0 = os.clock()
				while row.level() <= level and os.clock() - t0 < 1.5 do
					task.wait(0.05)
				end
				if row.level() > level then
					stats.bought += 1
					say(("bought %s %d for $%s"):format(row.label, row.level(), fmt(price)))
				else
					backoff[row.key] = os.clock() + BUY_BACKOFF
					first("buy not reflected: " .. row.label, reason(r))
				end
			end
		end
	end
end)
local function setShop()
	shop.set(shopWant.bar or shopWant.ring or shopWant.slots)
end

-- claims ---------------------------------------------------------------------
-- cash-only remotes; a refusal is a plain { ok = false } with nothing on screen, so none needs a gate
local CLAIMS = {
	{ "ClaimIndexAll" },
	{ "QuestClaim", 1 },
	{ "QuestClaim", 2 },
	{ "QuestClaim", 3 },
	{ "SeasonQuestClaim", 1 },
	{ "SeasonQuestClaim", 2 },
	{ "SeasonQuestClaim", 3 },
	{ "SeasonQuestClaim", 4 },
	{ "SeasonQuestClaim", 5 },
	{ "SeasonClaimAll" },
	{ "ForeverClaim" },
	{ "ClaimFree" },
	{ "DailyClaim" },
	{ "OfflineClaim" },
}
local claims = makeLoop("claims", CLAIM_EVERY, function(alive)
	for _, c in CLAIMS do
		if not alive() then
			return
		end
		step("claims", c[1])
		local r = invoke(c[1], c[2])
		if accepted(r) and (type(r) ~= "table" or r.n ~= 0) then
			log("claimed", c[1], c[2] or "")
		end
		task.wait(0.2)
	end
end)

-- background -----------------------------------------------------------------
local running = true
-- the game rejoins you after 15 min without input and ignores the right-click VirtualUser sends: press an unbound key
task.spawn(function()
	local VirtualInput = game:GetService("VirtualInputManager")
	while running do
		local ok, err = pcall(function()
			VirtualInput:SendKeyEvent(true, Enum.KeyCode.F13, false, game)
			task.wait(0.1)
			VirtualInput:SendKeyEvent(false, Enum.KeyCode.F13, false, game)
		end)
		if not ok then
			first("anti-AFK key failed", err)
		end
		local t0 = os.clock()
		while running and os.clock() - t0 < AFK_EVERY do
			task.wait(1)
		end
	end
end)
task.spawn(function()
	while running do
		task.wait(5)
		for name, m in pairs(marks) do
			if loops[name] and loops[name].on and m[1] ~= "idle" and os.clock() - m[2] > WATCHDOG then
				warn(("[snipefish] %s stuck %ds at: %s"):format(name, os.clock() - m[2], m[1]))
				m[2] = os.clock()
			end
		end
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Snipe for Fish", statusBar = true })
if not Window then
	running = false
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "crosshair")
local BoatBox = Tab:AddLeftGroupbox("Charter boat", "ship")
local FarmBox = Tab:AddLeftGroupbox("Snipe and train", "crosshair")
local FishBox = Tab:AddRightGroupbox("Fish", "fish")
local ShopBox = Tab:AddRightGroupbox("Auto buy", "shopping-cart")
local ClaimBox = Tab:AddRightGroupbox("Claims", "gift")

local function guarded(fn)
	return function(state)
		local okCb, err = pcall(fn, state)
		if not okCb then
			warn("[snipefish] toggle failed:", err)
		end
	end
end
local function flag(box, idx, set, key, apply, text, tip)
	box:AddToggle(idx, {
		Text = text,
		Tooltip = tip,
		Default = false,
		Callback = guarded(function(state)
			set[key] = state
			apply()
		end),
	})
end

BoatBox:AddToggle("Boat", {
	Text = "自动船",
	Tooltip = "每 10 分钟：从任意位置开板，射击每条鱼和克拉肯，保留最佳捕获并出售其余。约 2 分钟并暂停刷取",
	Default = false,
	Callback = guarded(boat.set),
})
BoatBox:AddLabel("The best income in the game. More power = a better boat zone, so train between trips.", true)

flag(FarmBox, "Hunt", want, "hunt", setFarm, "Auto Snipe (best in range)", "Shoots the best-paying fish your range reaches every 1.2s, with no scope and no cutscene")
flag(FarmBox, "Train", want, "train", setFarm, "Auto Train (rapid)", "Rapid reps on your own dummy. With Auto Snipe on it only leaves for a quarter second per shot")
flag(FarmBox, "Cubes", want, "cubes", setFarm, "Deep Freeze cubes", "One fish from each frozen zone in range, then inserts the cubes at the Cryo Chamber. Event ends January 4")
FarmBox:AddToggle("Lucky", {
	Text = "使用幸运投掷",
	Tooltip = "把已有的幸运投掷用于范围内最佳鱼（需要自动狙击）。从不购买",
	Default = false,
	Callback = function(state)
		useLucky = state
	end,
})

flag(FishBox, "Equip", fishWant, "equip", setFish, "Auto Equip Best", "Places your best fish whenever your bag changes, from anywhere")
flag(FishBox, "Sell", fishWant, "sell", setFish, "Sell weak fish", "Sells loose fish that are no better than your worst placed one, once the plot is full. Keeps the 60-fish bag from filling")
local rarities = {}
for name in GameConfig.Rarities do
	table.insert(rarities, name)
end
table.sort(rarities, function(a, b)
	return GameConfig.Rarities[a].Order < GameConfig.Rarities[b].Order
end)
FishBox:AddDropdown("Keep", {
	Text = "永不卖",
	Tooltip = "这些稀有度的鱼永不卖。它们占背包空间",
	Values = rarities,
	Default = { "Exclusive" },
	Multi = true,
	Callback = function(picked)
		table.clear(keepRarity)
		for name in ticked(picked) do
			keepRarity[name] = true
		end
		lastBag = ""
	end,
})

flag(ShopBox, "BuyBar", shopWant, "bar", setShop, "Training dummy", "The next dummy as soon as you can afford it: more power per rep")
flag(ShopBox, "BuyRing", shopWant, "ring", setShop, "Harpoon", "The next harpoon as soon as you can afford it: more luck. Also keeps the Sniper Upgrade popup away")
flag(ShopBox, "BuySlots", shopWant, "slots", setShop, "Plot slots", "Two more fish on your plot as soon as you can afford it")
ShopBox:AddLabel("Cash only, never Robux.", true)

ClaimBox:AddToggle("Claims", {
	Text = "自动领取所有免费物品",
	Tooltip = "图鉴、任务、赛季任务和等级、永久免费步骤、每日、离线现金和免费鱼，每分钟一次",
	Default = false,
	Callback = guarded(claims.set),
})
ClaimBox:AddLabel("Anti-AFK is always on while this runs.", true)

local note, nextStrip = "idle", 0
local strip = RunService.Heartbeat:Connect(function()
	if pending then
		note, pending = pending, nil
	end
	if os.clock() < nextStrip then
		return
	end
	nextStrip = os.clock() + 0.5
	local left = departure() - now()
	pcall(Window.SetStatus, Window, {
		{ "Cash", ("$%s (+%s/s)"):format(fmt(peek(State.Money)), fmt(peek(State.Income))) },
		{ "Power", fmt(player:GetAttribute("Power")) },
		{ "Boat", left > 0 and ("%d:%02d"):format(left // 60, left % 60) or "at sea" },
		{ "Trips", tostring(stats.trips) },
		{ "Caught", ("%d (%d missed)"):format(stats.caught, stats.missed) },
		{ "Sold", tostring(stats.sold) },
		{ "Now", note },
	})
end)

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("SnipeForFish", {})

-- close ----------------------------------------------------------------------
local function stopAll()
	running = false
	for _, set in { want, fishWant, shopWant } do
		for k in set do
			set[k] = false
		end
	end
	for _, L in pairs(loops) do
		L.set(false)
	end
	mute(false)
	strip:Disconnect()
end

Library:OnUnload(function()
	stopAll()
	getgenv().snipeFishStop = nil
end)

getgenv().snipeFishStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().snipeFishStop = nil
end
