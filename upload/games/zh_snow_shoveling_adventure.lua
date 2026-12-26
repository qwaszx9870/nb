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

--[[ Snow Shoveling Adventure -- grab the best loot your Strength can dig, sell, buy shovels and auras, train (101893542756730)

     FARM   : loot is public and on timers (~2 min), spread over all 13 zones, and the server knows where every piece
              is (SnowNetwork Snapshot + the Loot Reveal / Remove events). A piece can be picked up once the ONE snow
              cell over it is dug in your own snow (else "LootBuried"), so the farm never clears a section: it walks
              straight at the best piece in the highest zone your Strength can dig, the server digs the cells in
              front of you as you push (one swing per tool interval), and the moment the game turns the piece's
              prompt on it holds it (0.75s). Probed: zone01 3s, zone02 2-3s a piece. The wall between sections is
              a client-side part (PersonalTraversalAssist); the farm turns its collision off while it walks.
              Zone reach = the zone's RecommendedStrength x "Zone push"; a zone where you stop making headway is
              parked until your Strength has grown by PARK_GROW.
     SELL   : bag full -> SnowNetwork "Base" (the game's own free return-home teleport) -> walk to the Sell Loot
              stand -> hold its prompt (opens a sell session) -> SellAll -> Close. Probed: 3 items, 885 cash.
     SHOVEL : ToolNetwork Buy for the strongest shovel (StrengthPerDig) you can afford, better than the one you
              hold. No range check (bought from the sell stand); the server equips it.
     AURA   : AuraNetwork Buy for the strongest aura you can afford, better than the equipped one. The call's
              shape is accepted (answered NotEnoughCash); not yet bought live.
     TRAIN  : TrainingNetwork Train, the tap. +StrengthPerDig a tap; the server keeps about 10 a second (a burst
              of 10, then OnCooldown), so the loop fires back to back and ignores OnCooldown. The seq must rise:
              after this has run, the game's own tap counter is behind it and your hand taps are refused until
              you rejoin.

     UPGRADE: UpgradeNetwork Purchase for the ticked rows (Capacity = bag slot, Mobility = walk speed 18 -> 48,
              Agility, Range, Magnet). SHOVEL, AURA and UPGRADE share one spend loop that buys the cheapest
              affordable candidate each pass.
     REBIRTH: RebirthNetwork Rebirth when the server's own `ready` is true (level 25 + 25 per rebirth). Resets
              Strength; +50% Strength and +20% cash per rebirth.

     Everything moves by walking. The only teleport is the game's own "Base".
     Probed and dead (do not re-probe):
       grab from afar / dig from afar   no dig remote exists (the server digs by your position, reach 3.2); the
                                        pickup is refused until the cell over the loot is dug, and range-checked
       teleport as a speed lever        single hops of 5/10/20 studs stick, 40 is reverted (no kick); chained hops
                                        at 20-32 studs/s were reverted 3 of 4 times. Walk; Mobility is the speed lever
     Not wired (Robux): the AutoClicker pass, Sell x2 credits, bag tiers, aura/shovel Robux rows, the Strength / Bag
     upgrade rows (closed), the rebirth skip.
     Not wired (not asked): quests, crafting, spin wheel, daily rewards.

     RightControl opens / closes the panel. Stop: getgenv().snowShovelStop() ]]

-- config ---------------------------------------------------------------------
local ARRIVE = 2.5 -- studs (flat) from a loot that count as standing on it
local PICK_RANGE = 8 -- hold the prompt from this close (the prompt reaches 9)
local STALL_SECS = 8 -- no headway toward a loot for this long = the snow in front is too hard: park the zone
local STALL_GAIN = 2 -- studs of headway that reset the stall clock
local PARK_GROW = 1.5 -- a parked zone opens again once Strength is this many times what it was
local TARGET_SECS = 60 -- give up on one loot after this long
local TTL_SLACK = 4 -- skip a loot that will expire before we can walk there plus this
local ZONE_SECS = 3 -- seconds a zone step costs in the target score, on top of the walk
local HOLD_SLACK = 0.2 -- held past the prompt's HoldDuration
local SELL_GAP = 1.1 -- the sell remote answers OnCooldown to calls closer than ~1s
local SPEND_EVERY = 3 -- shovel / aura / upgrade check beat when nothing was bought
local REBIRTH_EVERY = 3 -- rebirth readiness check beat
local UPGRADES = { "Capacity", "Mobility", "Agility", "Range", "Magnet" } -- the cash rows; Strength and Bag are Robux-only
local RESEED_EVERY = 30 -- re-read the whole loot list this often, in case an event was missed
local STUCK_AFTER = 40 -- the watchdog names the step the farm has sat in this long

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local VirtualUser = game:GetService("VirtualUser")
local player = Players.LocalPlayer

if getgenv and getgenv().snowShovelStop then
	getgenv().snowShovelStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[snow]", ...)
end

local seen = {}
local function first(name, ...) -- one console line per unproven branch
	if not seen[name] then
		seen[name] = true
		log(name, ...)
	end
end

-- The panel strip is drained from a Heartbeat; a loop thread writing to the window throws after its first wait.
local pending, lastSaid = {}, nil
local function say(msg)
	pending.now = msg
	if msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

local mark, markAt = "idle", os.clock()
local function step(s)
	mark, markAt = s, os.clock()
end

-- game -----------------------------------------------------------------------
local function net(name)
	local f = ReplicatedStorage:WaitForChild(name .. "Network", 15)
	return f and f:WaitForChild("Request", 10), f and f:FindFirstChild("Changed") -- FindFirstChild: .Changed is the Instance signal
end
local SnowR, SnowChanged = net("Snow")
local SellR = net("Sell")
local ToolR = net("Tool")
local AuraR = net("Aura")
local TrainR = net("Training")
local UpgradeR = net("Upgrade")
local RebirthR = net("Rebirth")
local okz, Zones = pcall(function()
	return require(ReplicatedStorage.Shared.Config.ZoneProgressionConfig)
end)
if not (SnowR and SellR and ToolR and AuraR and TrainR and UpgradeR and RebirthR and SnowChanged) or not okz then
	warn("[snow] the game's remotes or zone config did not load:", Zones)
	return
end

local SUFFIX = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }
local function fmt(n)
	n = tonumber(n) or 0
	local i = 1
	while n >= 1000 and i < #SUFFIX do
		n /= 1000
		i += 1
	end
	return ("%.3g"):format(n) .. SUFFIX[i]
end
assert(fmt(25000) == "25K" and fmt(1500) == "1.5K" and fmt(100) == "100", "fmt")

local function strength()
	return tonumber(player:GetAttribute("PublicStrength")) or 0 -- the numeric twin of the formatted leaderstat
end

-- an InvokeServer that cannot park the caller: nil on timeout
local function call(remote, args, timeout)
	local done, res = false, nil
	task.spawn(function()
		local ok, r = pcall(remote.InvokeServer, remote, args)
		done, res = true, ok and r or nil
	end)
	local t = os.clock()
	while not done and os.clock() - t < (timeout or 6) do
		task.wait(0.05)
	end
	return res
end

local function codeOf(r)
	return type(r) == "table" and (type(r.result) == "table" and r.result.code or r.code) or "no reply"
end

local function character()
	local ch = player.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	local root = ch and ch:FindFirstChild("HumanoidRootPart")
	if hum and root and hum.Health > 0 then
		return hum, root
	end
	return nil, nil
end

local function flat(a, b)
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

-- loot mirror ----------------------------------------------------------------
-- Seeded from Snapshot, kept current off the same Loot events the game's own controller listens to.
local loot = {} -- [id] = item { id, name, value, zoneId, position, expiresAt, ... }
local world = "world01"
local lobbyPos = nil
local claimed = {} -- [id] = winner userId, from the Remove event
local seq = getgenv().snowSeq or { train = 0, base = 0 } -- kept across re-runs: the server wants these to rise
getgenv().snowSeq = seq

local function seed()
	local r = call(SnowR, { action = "Snapshot" })
	if type(r) ~= "table" or type(r.loot) ~= "table" then
		return false
	end
	table.clear(loot)
	for _, it in ipairs(r.loot.items or {}) do
		loot[it.id] = it
	end
	world = r.world or world
	if type(r.lobby) == "table" and typeof(r.lobby.CFrame) == "CFrame" then
		lobbyPos = r.lobby.CFrame.Position
	end
	return true
end

local function onSnow(p)
	if type(p) ~= "table" or p.kind ~= "Loot" or type(p.event) ~= "table" then
		return
	end
	local e = p.event
	if e.kind == "Reveal" and type(e.item) == "table" then
		loot[e.item.id] = e.item
	elseif e.kind == "Remove" then
		loot[e.id] = nil
		if e.reason == "Claimed" then
			claimed[e.id] = e.winner
		end
	elseif e.kind == "Timer" and loot[e.id] and e.expiresAt then
		loot[e.id].expiresAt = e.expiresAt
	end
end

-- zones ----------------------------------------------------------------------
local zoneRank, zoneRec = {}, {}
local function readZones()
	table.clear(zoneRank)
	local route = Zones.Routes and Zones.Routes[world] or Zones.Order
	for i, z in ipairs(route or {}) do
		zoneRank[z] = i
		zoneRec[z] = Zones.Zones[z] and Zones.Zones[z].RecommendedStrength or math.huge
	end
end

local push = 1
local parkedZone = {} -- [zoneId] = Strength it was parked at
-- the highest zone rank your Strength reaches, under any parked zone
local function reach(str)
	local best = 1
	for z, i in pairs(zoneRank) do
		local p = parkedZone[z]
		if p and str >= p * PARK_GROW then
			parkedZone[z] = nil
			p = nil
		end
		if zoneRec[z] <= str * push and not p and i > best then
			best = i
		end
	end
	for z, i in pairs(zoneRank) do -- a parked zone caps everything above it too
		if parkedZone[z] and i <= best then
			best = i - 1
		end
	end
	return math.max(best, 1)
end
do
	local saved = { zr = zoneRank, rec = zoneRec }
	zoneRank, zoneRec = { a = 1, b = 2, c = 3 }, { a = 10, b = 100, c = 1000 }
	assert(reach(150) == 2 and reach(5000) == 3 and reach(1) == 1, "reach")
	parkedZone.b = 150
	assert(reach(200) == 1, "a parked zone caps the ones above")
	assert(reach(300) == 2 and parkedZone.b == nil, "a parked zone reopens at PARK_GROW")
	zoneRank, zoneRec = saved.zr, saved.rec
end

local skip = setmetatable({}, { __mode = "k" }) -- item table -> retry-after, for one we gave up on

-- the best piece to go for: value per estimated second, inside reach, not expiring before we get there
local function pickTarget(root, cap, ws)
	local now = workspace:GetServerTimeNow()
	local best, bestScore
	for _, it in pairs(loot) do
		local rank = zoneRank[it.zoneId]
		if rank and rank <= cap and typeof(it.position) == "Vector3" and (skip[it] or 0) < os.clock() then
			local secs = flat(root.Position, it.position) / ws + rank * ZONE_SECS
			local ttl = (it.expiresAt or math.huge) - now
			if ttl > secs + TTL_SLACK then
				local score = (tonumber(it.value) or 0) / secs
				if not bestScore or score > bestScore then
					best, bestScore = it, score
				end
			end
		end
	end
	return best
end

-- the game's own prompt state: it turns a piece's prompt on once the cell over it is dug in our snow
local function promptOf(id)
	local f = workspace:FindFirstChild("PublicLoot")
	local m = f and f:FindFirstChild(id)
	return m and m:FindFirstChild("ClaimLoot")
end

local function hold(prompt)
	local ok = pcall(function()
		prompt:InputHoldBegin()
		task.wait(prompt.HoldDuration + HOLD_SLACK)
	end)
	pcall(function()
		prompt:InputHoldEnd() -- every exit: a leaked begin keeps the prompt held
	end)
	return ok
end

-- state ----------------------------------------------------------------------
local dead = false
local farmOn, sellOn, shovelOn, auraOn, trainOn = false, false, false, false, false
local gens = { farm = 0, train = 0, spend = 0, rebirth = 0 }
local conns = {}
local stats = {
	picked = 0,
	sold = 0,
	cash = 0,
	shovels = 0,
	auras = 0,
	upgrades = 0,
	rebirths = 0,
	taps = 0,
	parks = 0,
	startAt = os.clock(),
}
local bag, cap = 0, 3
local target = nil

local function readBag()
	local r = call(SellR, { action = "Snapshot" })
	local s = type(r) == "table" and r.state
	if type(s) == "table" then
		bag, cap = tonumber(s.bag) or bag, tonumber(s.capacity) or cap
		return s
	end
	return nil
end

-- the wall between sections is the client's own part; off while the farm walks
local wallOff = false
table.insert(conns, RunService.Heartbeat:Connect(function()
	if wallOff then
		local f = workspace:FindFirstChild("PersonalSnowPresentation")
		local w = f and f:FindFirstChild("PersonalTraversalAssist")
		if w and w.CanCollide then
			w.CanCollide = false
		end
	end
end))

-- sell -----------------------------------------------------------------------
local standPos, standPrompt = nil, nil
local function findStand()
	if standPrompt and standPrompt:IsDescendantOf(workspace) then
		return standPrompt
	end
	for _, d in ipairs(workspace:GetDescendants()) do
		if d:IsA("ProximityPrompt") and d.Name == "SellLootInteraction" then
			standPrompt = d
			local part = d:FindFirstAncestorWhichIsA("BasePart")
			standPos = d.Parent:IsA("Attachment") and d.Parent.WorldPosition or (part and part.Position)
			return d
		end
	end
	return nil
end

local function walkNear(pos, within, alive, timeout)
	local t0 = os.clock()
	while alive() and os.clock() - t0 < timeout do
		local hum, root = character()
		if not hum then
			return false
		end
		if flat(root.Position, pos) <= within then
			return true
		end
		hum:MoveTo(pos)
		task.wait(0.25)
	end
	return false
end

local function goHome()
	seq.base += 1
	local r = call(SnowR, { action = "Base", seq = seq.base + 1000 })
	if codeOf(r) == "Success" then
		task.wait(1.5) -- the server moves us; the probe landed in ~1.5s
		return true
	end
	first("Base refused, walking home", codeOf(r))
	return false
end

local function sellNow(alive)
	step("sell / home")
	say(("bag %d/%d, selling"):format(bag, cap))
	wallOff = true
	if not goHome() and lobbyPos then
		walkNear(lobbyPos, 6, alive, 90)
	end
	step("sell / walk to stand")
	local prompt = findStand()
	if not prompt or not standPos then
		say("no Sell Loot stand found")
		return false
	end
	if not walkNear(standPos, prompt.MaxActivationDistance - 3, alive, 30) then
		say("could not reach the sell stand")
		return false
	end
	step("sell / open")
	hold(prompt)
	task.wait(0.6)
	local s = readBag()
	if not (s and s.session) then
		first("sell stand opened no session", s and s.status)
		return false
	end
	task.wait(SELL_GAP)
	step("sell / SellAll")
	local r = call(SellR, { action = "SellAll", token = s.session, seq = (s.sequence or 0) + 1, revision = s.revision })
	local res = type(r) == "table" and r.result
	if codeOf(r) == "Success" and type(res) == "table" then
		stats.sold += tonumber(res.sold) or 0
		stats.cash += tonumber(res.cash) or 0
		say(("sold %d for %s"):format(res.sold or 0, fmt(res.cash)))
	else
		log("SellAll refused", codeOf(r))
	end
	task.wait(SELL_GAP)
	local s2 = readBag()
	if s2 then
		call(SellR, { action = "Close", token = s.session, seq = (s2.sequence or 0) + 1, revision = s2.revision })
	end
	return codeOf(r) == "Success"
end

-- farm -----------------------------------------------------------------------
-- one piece: walk at it until its prompt opens, hold it, confirm on the Remove event naming us
local function fetch(it, alive)
	local t0, bestD, bestAt = os.clock(), math.huge, os.clock()
	step("loot " .. tostring(it.name) .. " / walk")
	while alive() and os.clock() - t0 < TARGET_SECS do
		if not loot[it.id] then
			return claimed[it.id] == player.UserId and "got" or "gone"
		end
		local hum, root = character()
		if not hum then
			return "no character"
		end
		local d = flat(root.Position, it.position)
		local prompt = promptOf(it.id)
		if prompt and prompt.Enabled and (root.Position - it.position).Magnitude <= PICK_RANGE then
			step("loot " .. tostring(it.name) .. " / hold")
			hold(prompt)
			local t1 = os.clock()
			while loot[it.id] and os.clock() - t1 < 1.5 do
				task.wait(0.05)
			end
			if claimed[it.id] == player.UserId then
				return "got"
			end
			if not loot[it.id] then
				return "gone"
			end
		end
		if d < bestD - STALL_GAIN then
			bestD, bestAt = d, os.clock()
		elseif d > ARRIVE and os.clock() - bestAt > STALL_SECS then
			return "stalled"
		end
		hum:MoveTo(it.position)
		task.wait(0.15)
	end
	return alive() and "timeout" or "stopped"
end

local function farmLoop(mine)
	local function alive()
		return farmOn and gens.farm == mine and not dead
	end
	local lastSeed = 0
	while alive() do
		local ok, err = pcall(function()
			if os.clock() - lastSeed > RESEED_EVERY then
				step("farm / seed")
				if seed() then
					lastSeed = os.clock()
					readZones()
				end
			end
			step("farm / bag")
			readBag()
			if bag >= cap then
				if sellOn then
					sellNow(alive)
				else
					say(("bag full (%d/%d): turn on Auto Sell"):format(bag, cap))
					task.wait(3)
				end
				return
			end
			local hum, root = character()
			if not hum then
				task.wait(1)
				return
			end
			local str = strength()
			local capRank = reach(str)
			local it = pickTarget(root, capRank, math.max(hum.WalkSpeed, 8))
			target = it
			if not it then
				step("farm / idle")
				say("no loot in reach yet, waiting")
				task.wait(1)
				return
			end
			wallOff = true
			say(("going for %s (%s, %s) in %s"):format(it.name, it.rarity or "?", fmt(it.value), it.zoneId))
			local res = fetch(it, alive)
			if res == "got" then
				stats.picked += 1
				bag += 1
				say(("picked %s (%s)"):format(it.name, fmt(it.value)))
			elseif res == "stalled" then
				parkedZone[it.zoneId] = str
				stats.parks += 1
				log(("parked %s at Strength %s: no headway for %ds at %s"):format(
					it.zoneId, fmt(str), STALL_SECS, tostring(character() and select(2, character()).Position)
				))
				skip[it] = os.clock() + 30
			elseif res ~= "stopped" then
				skip[it] = os.clock() + 15
				first("loot " .. res, it.name, it.zoneId)
			end
		end)
		if not ok then
			first("farm error " .. tostring(err), err)
			task.wait(2)
		end
		task.wait()
	end
	wallOff = false
	target = nil
end

local function setFarm(on)
	farmOn = on
	gens.farm += 1
	if on then
		task.spawn(farmLoop, gens.farm)
	else
		wallOff = false
		local hum, root = character()
		if hum then
			hum:MoveTo(root.Position) -- stop the last walk where it stands
		end
	end
end

-- train ----------------------------------------------------------------------
local function trainLoop(mine)
	local bumps = 0
	while trainOn and gens.train == mine and not dead do
		seq.train += 1
		local r = call(TrainR, { action = "Train", seq = seq.train }, 3)
		local c = codeOf(r)
		if c == "Success" then
			stats.taps += 1
			bumps = 0
			local s = r.result.seq
			if type(s) == "number" and s > seq.train then
				seq.train = s
			end
		elseif c == "ReplayRejected" or c == "InvalidRequest" then
			-- ReplayRejected: our seq is at or below the server's last (the game's own taps, an earlier run). InvalidRequest:
			-- too far ahead (probed: +100000 refused, +800 accepted). Walk toward the window from whichever side.
			bumps += 1
			seq.train += c == "ReplayRejected" and 100 or -50
			if bumps > 200 then
				say("Train keeps answering " .. c .. ", stopped")
				return
			end
		elseif c ~= "OnCooldown" then
			first("train " .. c, c)
			task.wait(0.5)
		end
		task.wait() -- the server's ~10/s cap paces it; OnCooldown is the cheap answer
	end
end

local function setTrain(on)
	trainOn = on
	gens.train += 1
	if on then
		task.spawn(trainLoop, gens.train)
	end
end

-- spend ----------------------------------------------------------------------
-- Every buy is the same call on its own network: { action, id, seq = state.sequence + 1, revision = state.revision }.
local upgradesOn = false
local upgradePick = {} -- [upgrade id] = true, from the dropdown
for _, id in ipairs(UPGRADES) do
	upgradePick[id] = true -- the dropdown's Default ticks them all, and Default fires no callback
end

local function snapshot(remote)
	local r = call(remote, { action = "Snapshot" })
	local s = type(r) == "table" and r.state
	return type(s) == "table" and s or nil
end

-- the strongest affordable shovel / aura that beats the equipped one, as a candidate
local function bestRow(remote, s, listKey, statKey, label)
	local have, best = 0, nil
	for _, row in ipairs(s[listKey] or {}) do
		if row.Equipped then
			have = math.max(have, tonumber(row[statKey]) or 0)
		end
	end
	for _, row in ipairs(s[listKey] or {}) do
		local v = tonumber(row[statKey]) or 0
		local buyable = row.Affordable and not row.Owned and not row.Locked and not row.LockReason
			and not row.LimitedQuest and tonumber(row.Price) and row.Price > 0
		if buyable and v > have and (not best or v > (tonumber(best[statKey]) or 0)) then
			best = row
		end
	end
	return best and {
		label = label,
		name = best.DisplayName,
		price = best.Price,
		remote = remote,
		state = s,
		args = { action = "Buy", id = best.Id },
	}
end

-- One buy per pass, the cheapest of everything ticked: upgrade prices climb by band, so the next shovel gets its turn
-- once the cheap levels are bought, instead of being starved by them forever.
local function spendOnce()
	local cands = {}
	if shovelOn then
		local s = snapshot(ToolR)
		table.insert(cands, s and bestRow(ToolR, s, "tools", "StrengthPerDig", "shovel"))
	end
	if auraOn then
		local s = snapshot(AuraR)
		table.insert(cands, s and bestRow(AuraR, s, "auras", "StrengthPercent", "aura"))
	end
	if upgradesOn and next(upgradePick) then
		local s = snapshot(UpgradeR)
		for _, row in ipairs(s and s.rows or {}) do
			-- closed = the Robux-only rows (Strength, Bag); premium likewise. Never those.
			if upgradePick[row.id] and row.affordable and not row.closed and not row.premium and not row.locked and tonumber(row.cost) then
				table.insert(cands, {
					label = "upgrade",
					name = ("%s %d"):format(row.id, (row.level or 0) + 1),
					price = row.cost,
					remote = UpgradeR,
					state = s,
					args = { action = "Purchase", id = row.id },
				})
			end
		end
	end
	local pick
	for _, c in pairs(cands) do
		if c and (not pick or c.price < pick.price) then
			pick = c
		end
	end
	if not pick then
		return false
	end
	step("buy " .. pick.label .. " " .. pick.name)
	pick.args.seq = (pick.state.sequence or 0) + 1
	pick.args.revision = pick.state.revision
	task.wait(0.6) -- the snapshot just now counts against the same 2-a-second budget
	local res = call(pick.remote, pick.args)
	if codeOf(res) == "Success" then
		stats[pick.label .. "s"] += 1
		say(("bought %s %s for %s"):format(pick.label, pick.name, fmt(pick.price)))
		return true
	end
	first(pick.label .. " buy refused " .. codeOf(res), pick.name, codeOf(res))
	return false
end

local function spendLoop(mine)
	while (shovelOn or auraOn or upgradesOn) and gens.spend == mine and not dead do
		local ok, bought = pcall(spendOnce)
		if not ok then
			first("spend error " .. tostring(bought), bought)
		end
		task.wait(ok and bought and 0.5 or SPEND_EVERY) -- straight round after a buy: there may be more to buy
	end
end

local function setSpend()
	gens.spend += 1
	task.spawn(spendLoop, gens.spend)
end

-- rebirth: the moment the server's own `ready` says so (level 25 + 25 per rebirth; resets Strength, +50% Strength gain)
local rebirthOn = false
local function rebirthLoop(mine)
	while rebirthOn and gens.rebirth == mine and not dead do
		local ok, err = pcall(function()
			local s = snapshot(RebirthR)
			if s and s.ready then
				task.wait(1.1) -- RequestsPerSecond 1
				step("rebirth")
				local before = s.rebirths or 0
				local res = call(RebirthR, { action = "Rebirth", seq = (s.sequence or 0) + 1, revision = s.revision })
				if codeOf(res) == "Success" then
					stats.rebirths += 1
					table.clear(parkedZone) -- parks were measured against the old Strength
					say(("rebirthed: %d -> %d"):format(before, before + 1))
				else
					first("rebirth refused " .. codeOf(res), "level", s.level, "need", s.requiredLevel)
				end
			end
		end)
		if not ok then
			first("rebirth error " .. tostring(err), err)
		end
		task.wait(REBIRTH_EVERY)
	end
end

local function setRebirth(on)
	rebirthOn = on
	gens.rebirth += 1
	if on then
		task.spawn(rebirthLoop, gens.rebirth)
	end
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Snow Shoveling Adventure", statusBar = true })
if not Window then
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "snowflake")
local Farm = Tab:AddLeftGroupbox("Farm", "shovel")
local Spend = Tab:AddRightGroupbox("Spend and train", "coins")

Farm:AddToggle("Farm", {
	Text = "自动刷战利品",
	Tooltip = "直接走向你力量能挖的最高区域最佳战利品，只挖其上格并拾取。只走路",
	Default = false,
	Callback = function(state)
		pcall(setFarm, state)
		if not state then
			say("farm off")
		end
	end,
})
Farm:AddToggle("Sell", {
	Text = "背包满时自动出售",
	Tooltip = "游戏自带的基地传送回家、走到出售战利品台、全部出售。仅自动刷取运行时",
	Default = false,
	Callback = function(state)
		sellOn = state
	end,
})
Farm:AddInput("Push", {
	Text = "区域推进（x 力量）",
	Tooltip = "选择推荐力量不超过你当前此倍数的区域。调高可尝试更深区域；卡住不进展的区域会自行停放",
	Default = "1",
	Numeric = true,
	Finished = true,
	Callback = function(text)
		local n = tonumber(text)
		if n and n > 0 then
			push = n
			table.clear(parkedZone)
		end
	end,
})
local farmLine = Farm:AddLabel("-", true)

Spend:AddToggle("Shovel", {
	Text = "自动购买更好的铲子",
	Tooltip = "购买你能支付、强于你手持的最强铲子（每次挖掘力量）。由游戏装备",
	Default = false,
	Callback = function(state)
		shovelOn = state
		pcall(setSpend)
	end,
})
Spend:AddToggle("Aura", {
	Text = "自动购买更好的光环",
	Tooltip = "购买你能支付、强于已装备的最强光环（力量 %）。绝不购买 Robux 光环",
	Default = false,
	Callback = function(state)
		auraOn = state
		pcall(setSpend)
	end,
})
Spend:AddToggle("Upgrades", {
	Text = "自动购买升级",
	Tooltip = "用现金购买下方已勾选升级。每轮在铲子、光环和升级中买最便宜的可支付项，避免互相饿死。绝不购买 Robux 行",
	Default = false,
	Callback = function(state)
		upgradesOn = state
		pcall(setSpend)
	end,
})
Spend:AddDropdown("UpgradeList", {
	Text = "要购买的升级",
	Tooltip = "容量 = +1 背包槽。机动 = 行走速度（18 -> 48）。敏捷 = 更快挥击。范围 = 挖掘距离。磁铁 = 拾取范围（花费数十亿）",
	Values = UPGRADES,
	Default = UPGRADES,
	Multi = true,
	Callback = function(picked)
		table.clear(upgradePick)
		for k, v in pairs(picked) do
			if v == true then
				upgradePick[k] = true
			elseif type(k) == "number" then
				upgradePick[v] = true
			end
		end
	end,
})
Spend:AddToggle("Rebirth", {
	Text = "自动重生",
	Tooltip = "游戏说就绪时立刻重生（25 级，每次重生 +25）。重置力量；每次重生 +50% 力量和 +20% 现金",
	Default = false,
	Callback = function(state)
		pcall(setRebirth, state)
	end,
})
Spend:AddToggle("Train", {
	Text = "自动训练（点击）",
	Tooltip = "从任意位置以服务器上限（约每秒 10 次）点击练力量，与刷取并行。你自己的手点击直到重进前都会被拒绝",
	Default = false,
	Callback = function(state)
		pcall(setTrain, state)
	end,
})

table.insert(conns, SnowChanged.OnClientEvent:Connect(onSnow))

local note, nextStrip = "idle", 0
local lastStr, lastAt, rate = strength(), os.clock(), 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	if pending.now then
		note, pending.now = pending.now, nil
	end
	local now = os.clock()
	if now < nextStrip then
		return
	end
	nextStrip = now + 0.5
	if now - lastAt >= 10 then
		rate = (strength() - lastStr) / (now - lastAt)
		lastStr, lastAt = strength(), now
		if farmOn or trainOn then
			log(("rate: Strength +%s/s, picked %d, sold %d for %s, taps %d, reach %d"):format(
				fmt(rate), stats.picked, stats.sold, fmt(stats.cash), stats.taps, reach(strength())
			))
		end
	end
	local mins = math.max((now - stats.startAt) / 60, 1 / 60)
	pcall(farmLine.SetText, farmLine, ("reach zone %d, target %s, %d parked"):format(
		reach(strength()), target and (target.name .. " " .. fmt(target.value)) or "-", stats.parks
	))
	pcall(Window.SetStatus, Window, {
		{ "Strength", fmt(strength()) },
		{ "Str/s", fmt(rate) },
		{ "Bag", ("%d/%d"):format(bag, cap) },
		{ "Sold", fmt(stats.cash) },
		{ "Cash/min", fmt(stats.cash / mins) },
		{ "Rebirths", stats.rebirths },
		{ "Now", note },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("SnowShoveling", {})

table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

task.spawn(function() -- watchdog: a parked farm thread cannot report itself
	while not dead do
		task.wait(5)
		if farmOn and os.clock() - markAt > STUCK_AFTER then
			warn(("[snow] stuck %ds at: %s"):format(os.clock() - markAt, mark))
			markAt = os.clock()
		end
	end
end)

-- close ----------------------------------------------------------------------
local function stopAll()
	farmOn, sellOn, shovelOn, auraOn, trainOn, upgradesOn, rebirthOn = false, false, false, false, false, false, false
	for k in pairs(gens) do
		gens[k] += 1
	end
	wallOff = false
	dead = true
end

Library:OnUnload(function()
	stopAll()
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
	getgenv().snowShovelStop = nil
end)

getgenv().snowShovelStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().snowShovelStop = nil
end
