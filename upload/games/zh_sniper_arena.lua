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

--[[ Sniper Arena -- ESP and aim for the sniper FPS (119259569670784)

     ESP    : a box, a name and a health bar over every live enemy in your world. Screen
              space, so it doesn't care what the game does to their transparency, and it
              reads health straight off the replicated attribute rather than guessing.
     AIM    : three ways to put the crosshair on a head, armed here and live only while
              you HOLD the aim key. Assist hands the job to the game's own aim assist,
              Snap steers the camera itself, Silent moves nothing and rewrites the shot.

     The aim key defaults to right mouse -- which is this game's ADS -- so aim engages
     exactly when you scope and never while you're running around.

     This is a PvP game with real people in it, which none of the other scripts in here
     are. There is no client-side anti-cheat (the whole tree has no hookmetamethod /
     getgenv / checkcaller string in it), but the server logs Noscope/Quickscope/KillStreak
     on every kill, so what gets you banned is a person watching, not code. Assist is the
     default for that reason and Silent ships off.

     RightShift frees the cursor so you can click the panel, and locks it back so you can
     play -- this game re-locks the mouse every second, so the panel needs it.
     RightControl rolls it up to a bare Zegion pill, RightAlt hides it outright.
     End panics: every feature off, in one keypress, without finding the panel.
     Stop: getgenv().sniperArenaStop() ]]

-- config ---------------------------------------------------------------------
local ESP_MAX_DIST = 1500 -- studs past which a target isn't drawn. The game's own bullet
-- cap is 700 (Config.Combat.BulletMaxDistance), so anything past that is information
-- rather than a target -- lower this if the screen gets busy.
local ESP_MAX_DRAWN = 24 -- box pool ceiling. Sorted by distance, so the ones you drop are
-- always the furthest. Servers here run ~16 entities, so this is slack, not a limit.
local ESP_REFRESH = 0.25 -- seconds between rebuilds of the target list. The DRAWING is
-- every frame regardless; this only paces the enumeration, which is the expensive half.
local ESP_TEXT = 13 -- name label size in px
local BOX_RATIO = 0.62 -- box width as a fraction of its height. Derived from a stood-up
-- R15 rig; raise it if crouched targets look pinched.

local AIM_FOV = 12 -- degrees off the crosshair a target must be within to be picked. This
-- is the single number that decides how obvious the aim looks: 5 is a nudge, 30 is a
-- spinbot. The game's own assist works out to roughly 35 at point blank, tightening with
-- distance, so anything under 15 is inside what an ordinary player already gets on mobile.
local AIM_SMOOTH = 12 -- Snap mode lerp rate, per second. Multiplied by delta time, so it's
-- framerate-independent: 4 is a lazy drag, 12 is firm, 40 is indistinguishable from a
-- teleport. The game's own assist peaks at about 10.
local AIM_WALLCHECK = true -- refuse a target you have no line of sight to. Off makes the
-- aim track through walls, which is instantly readable to anyone spectating you.
local AIM_HEAD = true -- aim at the head rather than the torso. The head is also what makes
-- a hit register as a headshot: the server decides that from the part NAME the client's
-- own crosshair raycast landed on, so aiming here is what earns the multiplier.
local AIM_TEAMCHECK = true -- honour the game's own friendly test. Off only makes sense in
-- FFA, where the game already reports everyone as an enemy.

local AIM_KEY = Enum.UserInputType.MouseButton2 -- hold to engage. Accepts a KeyCode too.
local AIM_HOLD = true -- true = live while held, false = press once to latch on/off
local PANIC_KEY = Enum.KeyCode.End -- everything off, no panel needed
local MOUSE_KEY = Enum.KeyCode.RightShift -- free the cursor to use the panel, and lock it
-- back. It needs its own key: this game re-locks the mouse to centre on a one-second loop,
-- so the panel is unclickable without it -- and freeing the cursor stops the camera
-- following the mouse, so leaving it free means you cannot aim. Locked by default.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer
local Camera = workspace.CurrentCamera

if getgenv and getgenv().sniperArenaStop then
	getgenv().sniperArenaStop() -- re-running must not stack a second panel or a second hook
end

-- game modules ---------------------------------------------------------------
-- Everything this script does routes through the game's own modules rather than through
-- Instance paths, because this game keeps almost nothing where you'd look for it: an
-- entity's model is parented under the Player for humans and under a Highlight holder for
-- bots, and it gets REPARENTED as the game highlights it. The registry is the only stable
-- handle. A `require` here returns the same table the game's own code is holding.
local M = {}
do
	local ok, err = pcall(function()
		M.EntityService = require(ReplicatedStorage.Remote.EntityService)
		M.Entity = require(ReplicatedStorage.Remote.EntityService.Entity)
		M.WorldManager = require(ReplicatedStorage.Remote.EntityService.WorldManager)
		M.EntityController = require(ReplicatedStorage.Client.EntityController)
		M.GameService = require(ReplicatedStorage.Remote.GameService)
		M.GameController = require(ReplicatedStorage.Client.GameController)
		M.Settings = require(ReplicatedStorage.Client.Settings)
		M.InputHelper = require(ReplicatedStorage.Client.InputHelper)
		M.Components = require(ReplicatedStorage.Common.CombatService.Components)
	end)
	if not ok then
		warn("[sniper] the game's module tree moved, nothing here will work: " .. tostring(err))
		return
	end
end
local LocalEntity = M.EntityService.LocalEntity

-- world ----------------------------------------------------------------------
-- One target list, rebuilt on a beat, read by both ESP and aim. Rebuilding is the only
-- expensive part; reading a cached record costs nothing, so the drawing can stay on
-- RenderStepped while the enumeration ticks at ESP_REFRESH.
local targets = {}
local lastBuild = 0

-- The registry is a TableUtils.NewDict proxy. It implements __iter and __len but NOT
-- __pairs, so `pairs(dict)` walks the proxy's own bookkeeping (_count/_items/OnAdded/
-- OnRemoved) and hands you four rows that look exactly like four enemies. Generalized-for
-- is the only correct read, here and on Room.Clients / ClientsByTeam / World.Entities.
local function eachEntity(fn)
	local dict = M.WorldManager.GetFocusedEntities()
	if not dict then
		return
	end
	for _, e in dict do
		fn(e)
	end
end

-- The head is two different things depending on who you're looking at, and the difference
-- is silent: GetHeadPart() is only implemented on PlayerEntity, so it returns nil for
-- every bot -- and this game's servers are mostly bots. The rig's own Head is the general
-- answer; GetHeadAt() (root + 1.5) is the fallback when the rig hasn't streamed, and it
-- lands within 0.05 studs of the real Collider.Head.
local function headOf(e, rig)
	local part = e:GetHeadPart() or (rig and rig:FindFirstChild("Head"))
	if part then
		return part.Position
	end
	local cf = e:GetHeadAt()
	return cf and cf.Position
end

local function isEnemy(e)
	if e == LocalEntity or not e:IsAlive() then
		return false
	end
	-- IsFriendly is the only test that survives every mode. GetEnemyTeams() returns an
	-- empty list while you're spectating another room, and in FFA it returns a bucket that
	-- contains YOU -- both of which read as "no enemies" rather than as a bug.
	if AIM_TEAMCHECK and LocalEntity:IsFriendly(e) then
		return false
	end
	return true
end

local function build()
	local out = {}
	local camPos = Camera.CFrame.Position
	eachEntity(function(e)
		if not isEnemy(e) then
			return
		end
		local ctrl = M.EntityController.GetController(e)
		local rig = ctrl and ctrl:GetCurrentModel()
		local pivot = e:GetPivot(true) -- raw root CFrame; GetPivot() would give the feet
		local feet = e:GetPivot()
		if not pivot then
			return
		end
		local head = headOf(e, rig)
		if not head then
			return
		end
		local pos = pivot.Position
		local dist = (pos - camPos).Magnitude
		if dist > ESP_MAX_DIST then
			return
		end
		table.insert(out, {
			entity = e,
			instance = e.Instance,
			rig = rig,
			bot = e.Instance:HasTag("Bot"),
			name = e:GetDisplayName() or "?",
			head = head,
			pos = pos,
			feet = feet and feet.Position or (pos - Vector3.new(0, 3, 0)),
			health = e.Health or 0,
			maxHealth = e.MaxHealth or 100,
			dist = dist,
		})
	end)
	table.sort(out, function(a, b)
		return a.dist < b.dist
	end)
	targets = out
end

-- esp ------------------------------------------------------------------------
local esp = { box = true, name = true, health = true, bots = true, on = false }

local screen = Instance.new("ScreenGui")
screen.Name = "ZegionSniperESP"
screen.ResetOnSpawn = false
screen.IgnoreGuiInset = true
screen.DisplayOrder = 9
screen.Enabled = false
-- gethui() keeps it out of PlayerGui, where the game's own HUD code walks children.
pcall(function()
	screen.Parent = (gethui and gethui()) or (get_hidden_gui and get_hidden_gui()) or player:WaitForChild("PlayerGui")
end)
if not screen.Parent then
	screen.Parent = player:WaitForChild("PlayerGui")
end

-- A fixed pool, built once. Creating and destroying Frames per target per frame is the
-- usual way an ESP turns into a stutter; here nothing is ever created after startup and
-- an unused slot is just Visible = false.
local pool = {}
local function newSlot()
	local holder = Instance.new("Frame")
	holder.BackgroundTransparency = 1
	holder.Visible = false
	holder.Parent = screen

	local box = Instance.new("Frame")
	box.BackgroundTransparency = 1
	box.BorderSizePixel = 0
	box.Size = UDim2.fromScale(1, 1)
	box.Parent = holder
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 1
	stroke.Color = Color3.fromRGB(255, 70, 60)
	stroke.Parent = box

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamMedium
	label.TextSize = ESP_TEXT
	label.TextColor3 = Color3.fromRGB(255, 255, 255)
	label.TextStrokeTransparency = 0.4
	label.Size = UDim2.new(1, 80, 0, ESP_TEXT + 2)
	label.Position = UDim2.new(0, -40, 0, -ESP_TEXT - 4)
	label.Parent = holder

	local barBg = Instance.new("Frame")
	barBg.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	barBg.BackgroundTransparency = 0.35
	barBg.BorderSizePixel = 0
	barBg.Size = UDim2.new(0, 3, 1, 0)
	barBg.Position = UDim2.new(0, -6, 0, 0)
	barBg.Parent = holder

	local bar = Instance.new("Frame")
	bar.BorderSizePixel = 0
	bar.AnchorPoint = Vector2.new(0, 1)
	bar.Position = UDim2.fromScale(0, 1)
	bar.Parent = barBg

	return { holder = holder, box = box, stroke = stroke, label = label, barBg = barBg, bar = bar }
end
for _ = 1, ESP_MAX_DRAWN do
	table.insert(pool, newSlot())
end

local function drawESP()
	local used = 0
	if esp.on then
		local camPos = Camera.CFrame.Position
		for _, t in ipairs(targets) do
			if used >= ESP_MAX_DRAWN then
				break
			end
			if esp.bots or not t.bot then
				-- Two projections, not eight corners: the box is derived from the head and
				-- feet points, which is both cheaper and steadier than a bounding box that
				-- swells every time an arm swings.
				local top, onScreen = Camera:WorldToViewportPoint(t.head + Vector3.new(0, 0.6, 0))
				local bottom = Camera:WorldToViewportPoint(t.feet)
				if onScreen then
					local h = math.abs(bottom.Y - top.Y)
					local w = h * BOX_RATIO
					if h > 4 then
						used += 1
						local s = pool[used]
						s.holder.Position = UDim2.fromOffset(top.X - w / 2, top.Y)
						s.holder.Size = UDim2.fromOffset(w, h)
						s.holder.Visible = true
						s.box.Visible = esp.box

						s.label.Visible = esp.name
						if esp.name then
							s.label.Text = ("%s%s  [%d]"):format(t.name, t.bot and " (bot)" or "", math.floor(t.dist))
						end

						s.barBg.Visible = esp.health
						if esp.health then
							local frac = math.clamp(t.health / math.max(t.maxHealth, 1), 0, 1)
							s.bar.Size = UDim2.fromScale(1, frac)
							-- red at zero through green at full; one lerp, no colour table
							s.bar.BackgroundColor3 = Color3.fromRGB(255, 60, 50):Lerp(Color3.fromRGB(90, 230, 110), frac)
						end
					end
				end
			end
		end
	end
	for i = used + 1, ESP_MAX_DRAWN do
		pool[i].holder.Visible = false
	end
end

-- aim ------------------------------------------------------------------------
local aim = { assist = false, snap = false, silent = false, engaged = false, latched = false }

-- Same raycast shape the game's own assist uses (CameraController's params): the
-- CanCollide group with RespectCanCollide off, so it sees map geometry and not players.
local losParams = RaycastParams.new()
losParams.CollisionGroup = "CanCollide"
losParams.RespectCanCollide = false
losParams.FilterType = Enum.RaycastFilterType.Exclude

local function aimPointOf(t)
	return AIM_HEAD and t.head or t.pos
end

-- Nearest to the crosshair by ANGLE, not by screen pixels: an angle is the same number at
-- every FOV, so changing your scope doesn't quietly widen the cone.
local function pick()
	local cf = Camera.CFrame
	local origin, look = cf.Position, cf.LookVector
	local best, bestAngle
	for _, t in ipairs(targets) do
		local p = aimPointOf(t)
		local to = p - origin
		local mag = to.Magnitude
		if mag > 1 then
			local dot = math.clamp(look:Dot(to / mag), -1, 1)
			local angle = math.deg(math.acos(dot))
			if angle <= AIM_FOV and (not bestAngle or angle < bestAngle) then
				if AIM_WALLCHECK then
					-- Built by insert, not as a literal: a streamed-out rig makes t.rig nil,
					-- and a nil in the middle of an array literal truncates it -- the filter
					-- would silently shrink to one entry and every target would read as
					-- blocked by its own body.
					local ignore = {}
					if t.rig then
						table.insert(ignore, t.rig)
					end
					if t.instance then
						table.insert(ignore, t.instance)
					end
					if player.Character then
						table.insert(ignore, player.Character)
					end
					losParams.FilterDescendantsInstances = ignore
					if workspace:Raycast(origin, to, losParams) then
						continue -- something solid in the way; try the next one
					end
				end
				best, bestAngle = t, angle
			end
		end
	end
	return best
end

local current -- the target the aim modules are all working on this frame

-- Mode A: the game's own aim assist, which is already written, already framerate-correct,
-- and already carries the smoke/flash/line-of-sight gates. It is switched off on PC by a
-- single branch in AutoAim.lua -- `if InputHelper.IsKeyboard() ... then return end` -- and
-- the BoolValue that would override it is only created in Studio, so this one function is
-- the whole gate. InputHelper is an unprotected table, so it's a plain assignment.
local realIsKeyboard = M.InputHelper.IsKeyboard
local savedSettings = {}
local assistHooked = false

-- Every write to a setting fires UpdateData:FireServer and the server PERSISTS it, so a
-- naive `Settings.AutoAim.Value = true` follows you to your next session. PauseSync is the
-- game's own suppression list and is re-exported on the Settings facade.
local function setSetting(name, value)
	local obj = M.Settings[name]
	if not obj then
		return
	end
	if savedSettings[name] == nil then
		savedSettings[name] = obj.Value
		pcall(function()
			M.Settings.PauseSync(obj)
		end)
	end
	pcall(function()
		obj.Value = value
	end)
end

local function restoreSettings()
	for name, value in pairs(savedSettings) do
		local obj = M.Settings[name]
		if obj then
			pcall(function()
				obj.Value = value
			end)
		end
	end
	table.clear(savedSettings)
end

-- Arming and firing are separate on purpose. Installing the hook is the expensive, stateful
-- half -- it rewrites a shared function and snapshots four settings -- and doing that on
-- every trigger release would churn a server-persisted setting dozens of times a round.
-- So the toggle installs, and the aim key only flips the one boolean the assist reads.
local function armAssist(on)
	if on and not assistHooked then
		assistHooked = true
		M.InputHelper.IsKeyboard = function()
			return false
		end
		-- Without this the IsKeyboard flip sends the game to CameraMode_NonKeyboard, which
		-- defaults to third person -- you'd turn on aim assist and lose first person.
		setSetting("CameraMode_NonKeyboard", 1)
		setSetting("AutoAimStrength", 100)
		setSetting("HipfireAim", true)
		setSetting("AutoAim", false) -- armed, not live: the key decides
	elseif not on and assistHooked then
		assistHooked = false
		M.InputHelper.IsKeyboard = realIsKeyboard
		restoreSettings()
	end
end

local function liveAssist(on)
	if assistHooked then
		pcall(function()
			M.Settings.AutoAim.Value = on -- already inside PauseSync, so this doesn't replicate
		end)
	end
end

-- Mode C: no camera movement at all. The client picks who it hit and asserts the headshot
-- (ClientShootableComponent sets Target / TargetPos / TargetHeadshot from its own crosshair
-- raycast, and the headshot is decided by the hit part being NAMED "Head"), so rewriting
-- those three fields is the whole feature.
--
-- ponytail: only those three. args.Start / Direction / Spread are client-supplied too, but
-- each one is a separate unverified guess about what the server will accept, and this one
-- has at least been probed.
local Shootable = M.Components.Shootable
local realLocalShoot = Shootable and Shootable.LocalShoot
local silentHooked = false

local function setSilent(on)
	if not Shootable or not realLocalShoot then
		return
	end
	if on and not silentHooked then
		silentHooked = true
		Shootable.LocalShoot = function(self, args)
			local t = aim.engaged and current
			if t and t.entity:IsAlive() then
				args = args or {}
				args.Target = t.instance
				-- Object space, not world: this is the lag-compensation representation the
				-- server rewinds the victim against.
				local pivot = t.entity:GetPivot(true)
				if pivot then
					args.TargetPos = pivot:PointToObjectSpace(aimPointOf(t))
					args.TargetHeadshot = AIM_HEAD
				end
			end
			return realLocalShoot(self, args)
		end
	elseif not on and silentHooked then
		silentHooked = false
		Shootable.LocalShoot = realLocalShoot
	end
end

-- Mode B: steer the camera ourselves.
--
-- NOT via CameraController.ConnectPrivateEvent -- both of its slots are capped at one
-- connection and both are already taken (AutoAim holds CameraModHandle, Combat/Camera holds
-- CameraPostHandle), so a third connect throws "illegal private event access" outside
-- Studio. RenderPriority.Camera + 9 lands just before the game snapshots the CFrame it
-- treats as authoritative at +10, so a write here persists instead of being reverted a
-- frame later the way a write at +11 would be.
local STEP = "ZegionSniperAim"
local stepBound = false

local function onRender(dt)
	local now = os.clock()
	if now - lastBuild >= ESP_REFRESH then
		lastBuild = now
		-- A dead character or a mid-respawn registry throws rather than returning empty,
		-- and an ESP that dies on your own death is an ESP that is off for most of a round.
		pcall(build)
	end

	current = (aim.snap or aim.silent) and aim.engaged and pick() or nil

	if aim.snap and current then
		local cf = Camera.CFrame
		local goal = CFrame.lookAt(cf.Position, aimPointOf(current))
		Camera.CFrame = cf:Lerp(goal, math.clamp(AIM_SMOOTH * dt, 0, 1))
	end

	drawESP()
end

local function bindStep(on)
	if on and not stepBound then
		stepBound = true
		RunService:BindToRenderStep(STEP, Enum.RenderPriority.Camera.Value + 9, onRender)
	elseif not on and stepBound then
		stepBound = false
		pcall(function()
			RunService:UnbindFromRenderStep(STEP)
		end)
	end
end

local function anythingOn()
	return esp.on or aim.assist or aim.snap or aim.silent
end

local function sync()
	screen.Enabled = esp.on
	bindStep(anythingOn())
	if not anythingOn() then
		targets = {}
		drawESP()
	end
end

-- keys -----------------------------------------------------------------------
-- Aim is ARMED in the panel and LIVE only while the key is down. An always-on aimbot is
-- both worse to play with and the thing a spectator notices; a panel toggle you have to
-- free the mouse to reach is useless mid-fight.
local function keyHeld()
	if typeof(AIM_KEY) == "EnumItem" and AIM_KEY.EnumType == Enum.UserInputType then
		return UserInputService:IsMouseButtonPressed(AIM_KEY)
	end
	return UserInputService:IsKeyDown(AIM_KEY)
end

local function keyMatches(input)
	return input.UserInputType == AIM_KEY or input.KeyCode == AIM_KEY
end

-- The game re-locks the cursor to centre on a one-second loop whenever you're alive and in
-- a round (Camera.lua's updateMouseBehavior), so the panel is unclickable mid-match without
-- this. PauseMouse is keyed, so it composes with the game's own callers instead of fighting
-- them, and it frees the cursor WITHOUT pausing combat -- toggles keep working, loops keep
-- running. It stays OFF at launch: a free cursor is exactly what stops the camera following
-- the mouse, so grabbing it on open would leave you unable to turn.
local mousePaused = false
local function pauseMouse(on)
	if on == mousePaused then
		return
	end
	mousePaused = on
	pcall(function()
		if on then
			M.GameController.PauseMouse("Zegion")
		else
			M.GameController.ResumeMouse("Zegion")
		end
	end)
end

local stopAll -- forward declaration; the panic key and the teardown share one path

-- Held state is POLLED, not latched off InputBegan/InputEnded. A latch desyncs the moment
-- the window loses focus mid-hold -- Roblox never sends the InputEnded -- and leaves aim
-- stuck on with no obvious way to notice.
local heartbeat = RunService.Heartbeat:Connect(function()
	if AIM_HOLD then
		local held = keyHeld()
		if held ~= aim.engaged then
			aim.engaged = held
			if aim.assist then
				liveAssist(held) -- Assist is a setting, so it toggles with the key like the rest
			end
		end
	else
		aim.engaged = aim.latched
	end
end)

-- gameProcessedEvent is NOT filtered here on purpose: right mouse is this game's ADS, so
-- the engine reports every press of the default aim key as already-processed and the usual
-- `if gameProcessed then return end` guard would drop all of them.
local inputConn = UserInputService.InputBegan:Connect(function(input)
	if input.KeyCode == PANIC_KEY then
		stopAll()
		return
	end
	if input.KeyCode == MOUSE_KEY then
		pauseMouse(not mousePaused)
		return
	end
	if not AIM_HOLD and keyMatches(input) then
		aim.latched = not aim.latched
		if aim.assist then
			liveAssist(aim.latched)
		end
	end
end)

-- gui ------------------------------------------------------------------------
-- Topbar, icon, bubble, live game name and the shade all live in panel.lua, so a restyle
-- is one file and not eighteen. Fetched here rather than installed by the loader, so this
-- file still pastes and runs on its own.
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()

local Window = panel({
	game = "Sniper Arena", -- fallback until the live name lands
	folder = "SniperArena", -- unchanged: renaming it orphans configs already saved in-game
	size = UDim2.fromOffset(460, 420),
})
if not Window then
	return -- panel.lua already said why
end

local Tab = Window:Tab({ Title = "主功能", Icon = "solar:scope-bold" })
local EspSec = Tab:Section({ Title = "透视", Icon = "solar:eye-bold", Box = true, BoxBorder = true, Opened = true })
local AimSec = Tab:Section({ Title = "瞄准", Icon = "solar:target-bold", Box = true, BoxBorder = true, Opened = true })
local KeySec = Tab:Section({ Title = "按键", Icon = "solar:keyboard-bold", Box = true, BoxBorder = true, Opened = true })

EspSec:Toggle({
	Title = "透视",
	Desc = "Box, name and health bar over every live enemy",
	Value = false,
	Callback = function(v)
		esp.on = v
		sync()
	end,
})
EspSec:Toggle({ Title = "箱子", Value = true, Callback = function(v)
	esp.box = v
end })
EspSec:Toggle({ Title = "名称 + 距离", Value = true, Callback = function(v)
	esp.name = v
end })
EspSec:Toggle({ Title = "血条", Value = true, Callback = function(v)
	esp.health = v
end })
EspSec:Toggle({
	Title = "显示机器人",
	Desc = "Most of a server here is bots -- off leaves only real players drawn",
	Value = true,
	Callback = function(v)
		esp.bots = v
	end,
})

-- The three aim modes all drive the same camera, so they push each other off rather than
-- stacking. Set(v, false) suppresses the callback -- without the second argument the two
-- toggles would bounce each other back on.
local tAssist, tSnap, tSilent

local function exclusive(keep)
	if keep ~= "assist" and aim.assist then
		aim.assist = false
		armAssist(false)
		pcall(function()
			tAssist:Set(false, false)
		end)
	end
	if keep ~= "snap" and aim.snap then
		aim.snap = false
		pcall(function()
			tSnap:Set(false, false)
		end)
	end
end

tAssist = AimSec:Toggle({
	Title = "瞄准：辅助",
	Desc = "The game's own aim assist, unlocked on PC and turned up. Smoothest, quietest.",
	Value = false,
	Callback = function(v)
		aim.assist = v
		if v then
			exclusive("assist")
		end
		armAssist(v)
		liveAssist(v and aim.engaged)
		sync()
	end,
})

tSnap = AimSec:Toggle({
	Title = "瞄准：吸附",
	Desc = "Steers the camera to the head while the key is held. Obvious to spectators.",
	Value = false,
	Callback = function(v)
		aim.snap = v
		if v then
			exclusive("snap")
		end
		sync()
	end,
})

tSilent = AimSec:Toggle({
	Title = "瞄准：静默（未验证）",
	Desc = "Rewrites the shot instead of moving the camera. Run the probe before trusting it.",
	Value = false,
	Callback = function(v)
		aim.silent = v
		setSilent(v)
		sync()
	end,
})

AimSec:Toggle({
	Title = "头部",
	Desc = "Aim at the head -- also what makes the server score it as a headshot",
	Value = AIM_HEAD,
	Callback = function(v)
		AIM_HEAD = v
	end,
})
AimSec:Toggle({
	Title = "墙体检查",
	Desc = "Refuse targets you have no line of sight to",
	Value = AIM_WALLCHECK,
	Callback = function(v)
		AIM_WALLCHECK = v
	end,
})
AimSec:Input({
	Title = "视野（度）",
	Value = tostring(AIM_FOV),
	Placeholder = "12",
	Callback = function(v)
		AIM_FOV = math.clamp(tonumber(v) or AIM_FOV, 1, 180)
	end,
})
AimSec:Input({
	Title = "平滑",
	Desc = "Snap mode only. 4 is a drag, 12 firm, 40 a teleport.",
	Value = tostring(AIM_SMOOTH),
	Placeholder = "12",
	Callback = function(v)
		AIM_SMOOTH = math.clamp(tonumber(v) or AIM_SMOOTH, 1, 100)
	end,
})

local KEYS = {
	["Right Mouse (ADS)"] = Enum.UserInputType.MouseButton2,
	["Left Mouse"] = Enum.UserInputType.MouseButton1,
	["Middle Mouse"] = Enum.UserInputType.MouseButton3,
	["C"] = Enum.KeyCode.C,
	["V"] = Enum.KeyCode.V,
	["Left Alt"] = Enum.KeyCode.LeftAlt,
}
local keyNames = {}
for name in pairs(KEYS) do
	table.insert(keyNames, name)
end
table.sort(keyNames)

KeySec:Dropdown({
	Title = "瞄准键",
	Values = keyNames,
	Value = "Right Mouse (ADS)",
	Callback = function(v)
		-- Refresh re-fires this with whatever the row still holds, "" included, so an
		-- unknown value is ignored rather than assigned.
		if KEYS[v] then
			AIM_KEY = KEYS[v]
			aim.latched = false
		end
	end,
})
KeySec:Toggle({
	Title = "按住瞄准",
	Desc = "Off = press once to latch on, press again for off",
	Value = AIM_HOLD,
	Callback = function(v)
		AIM_HOLD = v
		aim.latched = false
		aim.engaged = false
		liveAssist(false)
	end,
})
KeySec:Button({
	Title = "释放/锁定鼠标（RightShift）",
	Desc = "The game re-locks the mouse every second; this is how you reach the panel",
	Callback = function()
		pauseMouse(not mousePaused)
	end,
})
KeySec:Button({
	Title = "紧急（End）",
	Desc = "Every feature off at once, same path as the teardown",
	Callback = function()
		stopAll()
	end,
})

-- close ----------------------------------------------------------------------
-- Restoring matters more here than in a farm script: three of these hooks outlive the
-- panel. A stale IsKeyboard leaves the game's aim assist on forever, a stale LocalShoot
-- rewrites every shot you fire by hand, and a settings write that never gets reverted
-- follows you into your next session.
stopAll = function()
	esp.on, aim.assist, aim.snap, aim.silent = false, false, false, false
	aim.engaged, aim.latched = false, false
	armAssist(false)
	setSilent(false)
	M.InputHelper.IsKeyboard = realIsKeyboard
	restoreSettings()
	bindStep(false)
	pauseMouse(false)
	screen.Enabled = false
	drawESP()
	-- Named one at a time rather than looped over a literal: any of these is nil if WindUI
	-- handed back nothing, and ipairs over a hole stops early -- which would leave the rows
	-- after the gap lit while their features are off.
	local function unlit(row)
		if row then
			pcall(function()
				row:Set(false, false) -- second arg suppresses the callback, so this can't re-arm
			end)
		end
	end
	unlit(tAssist)
	unlit(tSnap)
	unlit(tSilent)
	print("[sniper] everything off")
end

local function teardown()
	stopAll()
	pcall(function()
		heartbeat:Disconnect()
	end)
	pcall(function()
		inputConn:Disconnect()
	end)
	pcall(function()
		screen:Destroy()
	end)
end

Window:OnDestroy(function()
	teardown()
	getgenv().sniperArenaStop = nil
end)

getgenv().sniperArenaStop = function()
	teardown()
	pcall(function()
		Window:Destroy()
	end)
	getgenv().sniperArenaStop = nil
end
