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

--[[ Steal a Chicken Egg -- nest farm across all ten play zones (76503495566299)

     FARM   : scores every nest on the map at once -- getNestContents answers for
              every zone from anywhere, and the map key IS the nest position, so
              there is no zone to walk to and nothing to wait for streaming. Picks
              the best by your chosen priority, hops there, steals, carries home.
              Arriving at your base deposits the chicken by itself.
     CLAIM  : claims pen eggs the moment they ripen, read off the game's own store
              rather than polled off the world. Runs on its own thread.
     SELL   : teleports to the sell zone and empties the egg inventory once you
              are holding SELL_AT of them.

     Executor only: the panel is WindUI, fetched with HttpGet, which Studio blocks.
     RightControl rolls it up to a bare Zegion pill, RightAlt hides it outright.
     Stop: getgenv().stealChickenEggStop() ]]

-- config ---------------------------------------------------------------------
local CHUNK = 120 -- studs per teleport step. A single long hop can land you inside
-- terrain and get you ejected; 60 was measured covering 1759 studs in 39 hops with
-- nothing reverted. Raise for speed, lower if hops start coming up short.
local CHUNK_GAP = 0.1 -- seconds between hops. Not a rate limit -- three hops 0.1s
-- apart all stuck -- just time for the server to see each one.
local SETTLE = 0.35 -- seconds after arriving before firing. The server range-checks
-- against where it thinks you are, not where you are.
local SCAN_EVERY = 20 -- seconds between full zone rescans. Nests reroll on their own;
-- an inbound refreshNests also forces one, so this is only the backstop.
local PARK = 30 -- seconds a refused nest is skipped for
local MISS_STRIKES = 3 -- consecutive "could not get in range" before parking a target.
-- Separate from a refusal on purpose: an unreachable nest never refuses, so without
-- this it sits at the head of a best-first queue forever.
local GRAB_TIMEOUT = 8 -- seconds for one whole grab, watchdog only
local CLAIM_POLL = 5 -- seconds between ripe-egg checks
local CLAIM_GAP = 0.4 -- seconds between individual claims. Paces claimEgg against the
-- server's rate limit; raise if claims start coming back refused.
local SELL_POLL = 5 -- seconds between backpack checks before a sell trip. Same default
-- as CLAIM_POLL but its own constant: one paces ripe-egg checks, the other paces
-- sell-threshold checks, and retuning one must never silently retune the other.
local SELL_AT = 10 -- eggs held before a sell trip. An Input, tunable live.
local INSANE_RANGE = 19 -- approach distance for an insane chicken. Its prompt reaches
-- 31-48, but that is a CLIENT gate and says nothing about the server's, so this stays
-- at the nest distance until someone measures it.
local ARRIVE_TOLERANCE = 12 -- studs from target position to confirm arrival. hop() and
-- goTo() both use this; they must agree, or one reports arrival while the other keeps
-- trying. Raise if you get stuck on terrain spikes; lower if you pass through targets.
local LAND_OFFSET = Vector3.new(0, 3, 0) -- vertical offset when landing. Prevents
-- landing inside terrain on a Top surface. Used in hop() and goTo().
local FALLBACK_HOPS = 200 -- max REAL hops in goTo's chunked fallback. Bounded to
-- prevent spinning forever on an unreachable spot. Raise if distance is regularly
-- longer than this many CHUNK-sized steps; lower to abort faster on bad spots.
-- Waiting out a respawn does NOT spend one of these: a death used to eat the whole
-- travel budget at 0.2s a turn and then report the target as unreachable.
local DIRECT_MAX = 600 -- studs. Above this, skip the direct hop and chunk from the
-- start. 600 is the longest single hop that was ever actually measured landing; a
-- full-map PivotTo lands inside terrain, physics ejects you, and the fallback then
-- starts from wherever the ejection threw you instead of from where you set off.
local STALL_HOPS = 6 -- consecutive fallback hops that fail to close any distance
-- before goTo gives up. Without it a reverted or ejected hop re-fires from the same
-- spot for the whole FALLBACK_HOPS budget -- 50 seconds of teleporting on the spot.
local STALL_EPSILON = 2 -- studs. Progress smaller than this is not progress; a hop
-- that only moves you by the gravity drop during CHUNK_GAP must not reset the count.
local RESPAWN_WAIT = 15 -- seconds goTo will wait out a missing character before
-- giving up. Roblox respawns in about 5; this is the ceiling on that, and it exists
-- because the respawn branch spends no hops, so without a clock it never terminates.
local BANK_TRIES = 3 -- deposit attempts for one carried chicken before giving up on
-- it. Every steal after a failed bank is refused for space and parks its nest, so a
-- silent bank failure used to park the whole map one nest at a time.
local BANK_CONFIRM = 3 -- seconds to wait for the carry to clear after arriving home.
-- Arriving deposits by itself, but it is a round trip -- poll, never assume.
local TIMEOUT_STRIKES = 6 -- consecutive server timeouts on one nest before parking it.
-- Deliberately looser than MISS_STRIKES: a timeout is proof the press REACHED the
-- server, so it is not the nest's fault -- but a nest that never answers still has to
-- step aside rather than sit at the head of a best-first queue retrying forever.
local IDLE_RESCAN = 5 -- seconds with no eligible target before forcing a rescan. An
-- all-parked candidate list is not an empty one, so #cands never triggers it.

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local CS = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().stealChickenEggStop then
	getgenv().stealChickenEggStop() -- re-running must not stack a second panel
end

local function say(fmt, ...)
	print("[chickenegg] " .. string.format(fmt, ...))
end

local function warnf(fmt, ...)
	warn("[chickenegg] " .. string.format(fmt, ...))
end

-- pcall must wrap the INDEXING too, not just the require -- RS.shared.remotes throws
-- outside the pcall if `shared` itself moved, and then the friendly "game updated?"
-- message never prints. All five modules route through this so a renamed one always
-- says which.
local function safeRequire(name, fn)
	local ok, mod = pcall(fn)
	if not ok then
		warnf("cannot require %s (%s) -- game updated?", name, tostring(mod))
	end
	return ok, mod
end

local okRemotes, remotes = safeRequire("shared.remotes", function()
	return require(RS.shared.remotes)
end)
if not okRemotes then
	return
end
local okNests, nestsIF = safeRequire("shared.gameData.nests.nestsIF", function()
	return require(RS.shared.gameData.nests.nestsIF)
end)
if not okNests then
	return
end
local okInsane, insaneIF = safeRequire("shared.gameData.nests.insaneEggsIF", function()
	return require(RS.shared.gameData.nests.insaneEggsIF)
end)
if not okInsane then
	return
end
local okChicken, chickenUT = safeRequire("shared.utils.chickenUT", function()
	return require(RS.shared.utils.chickenUT)
end)
if not okChicken then
	return
end
local okPen, penUT = safeRequire("shared.utils.penUT", function()
	return require(RS.shared.utils.penUT)
end)
if not okPen then
	return
end

local STEAL_RANGE = nestsIF.maxStealDistance -- 19 at time of writing; read, never typed

-- world ----------------------------------------------------------------------
-- getNestContents answers for EVERY zone from anywhere on the map, and its map key
-- is nestUT.nestKey(zone, origin) -- literally "zone:x:y:z" of the rounded nest
-- origin. So the nest's position is IN the key: no walking a zone to see it, no
-- waiting for a model to stream, and a steal lands on a nest that never streamed in.
local function zones()
	local t = {}
	for z in pairs(nestsIF.zoneAreas) do
		table.insert(t, z)
	end
	table.sort(t)
	return t
end

local function parseKey(key)
	local zone, x, y, z = key:match("^(.-):(-?%d+):(-?%d+):(-?%d+)$")
	if not zone then
		return nil, nil
	end
	return zone, Vector3.new(tonumber(x), tonumber(y), tonumber(z))
end

do -- self-check: the key format is the one thing everything else is built on
	local z, p = parseKey("forest:25:32:-299")
	assert(z == "forest", "parseKey zone")
	assert(p == Vector3.new(25, 32, -299), "parseKey position")
	assert(select(1, parseKey("crystal:3511:30:-334")) == "crystal", "parseKey negative Z")
	assert(parseKey("not a key") == nil, "parseKey rejects junk")
	assert(parseKey("") == nil, "parseKey rejects empty")
end

-- getNestContents gives {name, variant, size} and nothing else. Value and rarity
-- come from the game's own struct, so a balance patch lands for free.
-- getSellValue takes a WEIGHT, not a size -- chickenUT.getWeight(size) converts one
-- to the other (size^2 * 0.105, floored at 0.5) -- which is why Value and Weight are
-- different orderings rather than independent axes: value scales with the SQUARE of
-- size, so an ordering built on raw size can invert against the true value ordering.
local function describe(name, variant, size, kind)
	local def = chickenUT.getChicken(name, variant) -- NOT chickensIF[name]
	if not def then
		return nil
	end
	local weight = chickenUT.getWeight(size)
	local okV, value = pcall(def.getSellValue, def, weight)
	local rar = def:getRarity()
	-- eggValueMultiplier is the game's multiplier on EGG value; used here as a proxy
	-- for the chicken's own worth, since the farm ultimately sells eggs, not chickens --
	-- so this ranking number is not a figure the game itself displays.
	local mult = (kind == "insane") and (insaneIF.eggValueMultiplier or 1) or 1
	return {
		label = def:getName() .. (kind == "insane" and " (INSANE)" or ""),
		value = (okV and value or 0) * mult,
		weight = weight,
		rarity = rar and rar:getOrder() or 0,
	}
end

local PRIORITIES = {
	{ label = "Highest Value", score = function(d)
		return d.value
	end },
	{ label = "Highest Weight", score = function(d)
		return d.weight
	end },
	-- rarity ties are common (a whole zone shares one), so value breaks them
	{ label = "Highest Rarity", score = function(d)
		return d.rarity * 1e12 + d.value
	end },
}

local function priorityByLabel(label)
	for _, p in ipairs(PRIORITIES) do
		if p.label == label then
			return p
		end
	end
	return PRIORITIES[1]
end

do -- self-check: rarity must dominate value, and value must still break ties
	local rare = { value = 1, weight = 1, rarity = 9 }
	local rich = { value = 5e11, weight = 1, rarity = 8 }
	local s = priorityByLabel("Highest Rarity").score
	assert(s(rare) > s(rich), "rarity outranks value")
	local a = { value = 2, weight = 1, rarity = 8 }
	local b = { value = 1, weight = 1, rarity = 8 }
	assert(s(a) > s(b), "value breaks a rarity tie")
end

local wanted = {} -- {[zone] = true}; the gui writes it, the loop reads it live.
-- Held as an upvalue, so the gui must table.clear + refill, never reassign.
local parked = {} -- {[key] = retryAfter}. Plain table: the keys are strings, so weak
-- keys would do nothing. Rebuilt against the live candidate list on each scan, which
-- is what drops nests that rerolled out of existence.
local misses = {} -- {[key] = consecutive nils}. Pruned alongside parked in scan(),
-- under the same "zone answered" guard -- a key that rerolls away must not sit here
-- forever waiting for a nest that no longer exists.
local stalls = {} -- {[key] = consecutive timeouts}. Its own table rather than a share
-- of `misses`: the two have different causes and different limits, and folding them
-- together is the exact conflation grab()'s four answers exist to avoid.

local function req(promise, timeout)
	local done, ok, val = false, false, nil
	promise:andThen(function(v)
		ok, val, done = true, v, true
	end):catch(function(e)
		ok, val, done = false, e, true
	end)
	local t0 = os.clock()
	while not done and os.clock() - t0 < (timeout or 6) do
		task.wait()
	end
	if not done then
		return nil, "timeout" -- pcall does not bound a yield; a clock does
	end
	return ok, val
end

local function scan(alive)
	local out, any = {}, false
	local seen = {}
	local answeredZones = {} -- track which zones actually answered, to distinguish
	-- a request failure (must not prune parked nests) from a nest reroll (may prune)
	for _, z in ipairs(zones()) do
		if alive and not alive() then
			break -- farm toggled off mid-scan; bail early with what we have
		end
		local ok, map = req(remotes.game.nests.getNestContents:request(z))
		if ok and type(map) == "table" then
			any = true
			answeredZones[z] = true
			for key, v in pairs(map) do
				local zone, pos = parseKey(key)
				if pos and v.name then
					seen[key] = true
					table.insert(out, {
						kind = "nest",
						zone = zone or z,
						key = key,
						pos = pos,
						name = v.name,
						variant = v.variant,
						size = v.size,
					})
				end
			end
		end
		task.wait(0.3) -- bucket is 20 per 5s across ten zones
	end
	for key in pairs(parked) do
		if not seen[key] then
			local zone, _ = parseKey(key)
			-- prune only if this zone answered and the key was absent from its reply.
			-- if the zone did not answer, a request failure is not evidence the nest is gone.
			if answeredZones[zone] then
				parked[key] = nil -- rerolled away; stop remembering it
			end
		end
	end
	for key in pairs(misses) do
		if not seen[key] then
			local zone, _ = parseKey(key)
			if answeredZones[zone] then
				misses[key] = nil -- rerolled away; stop counting misses against it
			end
		end
	end
	for key in pairs(stalls) do
		if not seen[key] then
			local zone, _ = parseKey(key)
			if answeredZones[zone] then
				stalls[key] = nil -- rerolled away; stop counting timeouts against it
			end
		end
	end
	return out, any
end

local preferInsane = false -- batch 2 wires the toggle to this; declared here because best reads it

-- One InsaneEgg per zone, a direct child of the zone folder rather than of Nests,
-- so getNestContents never sees it. Everything needed is on the model as attributes.
-- Strictly better than any ordinary nest in the same zone: eggValueMultiplier 2,
-- species drawn from the rarest three of the zone roster, weight pinned to the top
-- of the band instead of rolled within it.
local function scanInsane()
	local out = {}
	for _, m in ipairs(CS:GetTagged("InsaneEgg")) do
		local zone = m:GetAttribute("insaneZone")
		local name = m:GetAttribute("chickenName")
		local size = m:GetAttribute("chickenSize")
		-- only "idle" -- once a guard picks it up its position is a lerp along a
		-- trip, so a cached pivot sends you where it WAS
		if m:IsDescendantOf(workspace) and zone and name and size and m:GetAttribute("insaneState") == "idle" then
			table.insert(out, {
				kind = "insane",
				zone = zone,
				key = "insane:" .. zone,
				model = m,
				name = name,
				variant = m:GetAttribute("chickenVariant") or "normal",
				size = size,
			})
		end
	end
	return out
end

local function best(cands, label)
	local score = priorityByLabel(label).score
	local now = os.clock()
	if preferInsane then
		local top, topScore = nil, -math.huge
		for _, c in ipairs(scanInsane()) do
			if wanted[c.zone] and (parked[c.key] or 0) <= now then
				local d = describe(c.name, c.variant, c.size, c.kind)
				if d and score(d) > topScore then
					top, topScore, c.desc = c, score(d), d
				end
			end
		end
		if top then
			return top
		end
	end
	local top, topScore = nil, -math.huge
	for _, c in ipairs(cands) do
		if wanted[c.zone] and (parked[c.key] or 0) <= now then
			local d = describe(c.name, c.variant, c.size, c.kind)
			if d then
				local s = score(d)
				if s > topScore then
					top, topScore, c.desc = c, s, d
				end
			end
		end
	end
	return top
end

-- travel ---------------------------------------------------------------------
-- There is no teleport cap and no post-steal lock: hops of 40/80/150/600 studs all
-- stuck, and three 60-stud hops 0.1s apart all stuck. What DOES fail is a long hop
-- that lands inside terrain, which physics then ejects you from. So: try the direct
-- hop, and fall back to chunks, which covered 1759 studs in 39 hops with none lost.
local function root()
	local c = player.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

local function hop(pos)
	local c = player.Character
	local r = root()
	if not (c and r) then
		return false
	end
	pcall(function()
		c:PivotTo(CFrame.new(pos + LAND_OFFSET))
	end)
	task.wait(CHUNK_GAP)
	local now = root()
	return now ~= nil and (now.Position - pos).Magnitude < ARRIVE_TOLERANCE
end

local function goTo(pos, alive)
	-- Only take the direct hop over a distance one has been measured landing. Beyond
	-- that it is a coin flip that costs a teleport AND leaves you somewhere unplanned
	-- when it loses, because physics ejects you from wherever it put you inside the map.
	local r0 = root()
	if r0 and (pos - r0.Position).Magnitude <= DIRECT_MAX and hop(pos) then
		return true
	end
	local hops, stalled, prev, waited = 0, 0, math.huge, 0
	while hops < FALLBACK_HOPS do -- bounded: never spin forever on a spot we cannot reach
		if alive and not alive() then
			return false
		end
		local r = root()
		if not r then
			-- respawning costs time but must not cost a hop, or a death eats the whole
			-- travel budget at 0.2s a turn and the target gets blamed for it. Bounded on
			-- its own clock, though: with no budget at all this loop never terminates.
			waited += 0.2
			if waited > RESPAWN_WAIT then
				return false
			end
			task.wait(0.2)
		else
			local left = (pos - r.Position).Magnitude
			if left < ARRIVE_TOLERANCE then
				return true
			end
			-- The distance has to actually be closing. A hop the server reverts, or one
			-- terrain ejects you back out of, leaves `left` where it was -- and re-aiming
			-- from the same spot does the same thing again, forever.
			if prev - left < STALL_EPSILON then
				stalled += 1
				if stalled >= STALL_HOPS then
					return false
				end
			else
				stalled = 0
			end
			prev = left
			local step = (pos - r.Position).Unit * math.min(CHUNK, left)
			pcall(function()
				player.Character:PivotTo(CFrame.new(r.Position + step + LAND_OFFSET))
			end)
			hops += 1
			task.wait(CHUNK_GAP)
		end
	end
	return false
end

-- The BaseBillb title reads "YOUR BASE" on every UNCLAIMED slot too, so it cannot
-- identify yours. The store knows; the pens confirm it.
local function producer()
	local ok, p = pcall(function()
		return require(player.PlayerScripts.modules.state.producer)
	end)
	return ok and p or nil
end

local function myBase()
	local bases = {}
	for _, b in ipairs(CS:GetTagged("Base")) do
		if b:IsDescendantOf(workspace) then
			table.insert(bases, b)
		end
	end

	local idx
	local p = producer()
	if p then
		local okS, sel = pcall(require, RS.shared.state.selectors.sessionSelectors.baseSelectors)
		if okS then
			local okG, v = pcall(function()
				return p:getState(sel.selectPlayerBase(player.Name))
			end)
			idx = okG and v or nil
		end
	end

	if not idx then -- fallback: my pens sit inside my base
		local pens = workspace:FindFirstChild("PenEggs")
		local bestN = 0
		for _, b in ipairs(bases) do
			local n = 0
			for _, pen in ipairs(pens and pens:GetChildren() or {}) do
				if penUT.isInside(b, pen:GetPivot().Position) then
					n += 1
				end
			end
			-- read the attribute BEFORE committing bestN: a base with no index that
			-- wins on pen count used to raise the bar for every later candidate while
			-- leaving idx nil, so the search below could never match anything again
			local i = b:GetAttribute("index")
			if i and n > bestN then
				idx, bestN = i, n
			end
		end
	end

	for _, b in ipairs(bases) do
		if idx and b:GetAttribute("index") == idx then
			local cf = penUT.getBounds(b)
			return b, cf and cf.Position or b:GetPivot().Position
		end
	end
	return nil, nil
end

-- Two things drive the character: the farm and the sell trip. One lock, taken per
-- sweep. Returns whether fn RAN, not whether it succeeded, and releases on a throw.
local busy = false
local function claim(fn)
	if busy then
		return false
	end
	busy = true
	local ok, err = pcall(fn)
	busy = false
	if not ok then
		warnf("claimed body errored: %s", tostring(err))
	end
	return true
end

-- farm -----------------------------------------------------------------------
-- "You need ..." strings exist in NO client script -- the notification remote is the
-- only place the server's real reason is ever worded. A refusal is also proof the
-- press reached the server, which rules out a whole class of bug in one line.
local lastNote, noteAt = nil, 0
local noteConn = remotes.game.notifications.showNotification:connect(function(a, b)
	lastNote, noteAt = string.format("%s %s", tostring(a), tostring(b)), os.clock()
end)

-- The server-pushed reroll signal. SCAN_EVERY is only the backstop -- without this
-- the farm chases keys the server already rerolled away for up to 20s, each a wasted
-- travel plus a stealEgg that comes back false against a nest that no longer exists.
local rescanNow = false
local rescanConn = remotes.game.nests.refreshNests:connect(function()
	rescanNow = true
end)

local function freshNote()
	if lastNote and os.clock() - noteAt < 3 then
		return lastNote
	end
	return nil
end

-- An insane has no key to parse -- its position is read live from the model each
-- pass, since a guard may be walking it along a trip between our scan and our grab.
local function targetPos(c)
	if c.kind == "insane" then
		if not (c.model and c.model.Parent) then
			return nil
		end
		local p = c.model:GetPivot().Position
		return p.Magnitude > 1 and p or nil -- a partless model reports the origin
	end
	return c.pos
end

-- Four answers, not two. Conflating "refused" with "could not reach" makes a
-- streaming hiccup look like a server refusal, and an unreachable target then sits
-- at the head of a best-first queue blocking everything under it, silently. And a
-- timeout is neither: the press REACHED the server and we simply did not hear back,
-- so counting it as a miss parks a nest we were standing on top of for being slow.
--   true        the world changed, we have it
--   false       the server refused -- park the nest
--   "timeout"   no answer inside req's window -- retry, hold nothing against it
--   nil         never got in range -- a miss strike
local function grab(c, alive)
	local pos = targetPos(c)
	if not pos then
		return nil
	end
	if not goTo(pos, alive) then
		return nil
	end
	task.wait(SETTLE)
	local r = root()
	local live = targetPos(c) or pos -- an insane may have moved while we travelled
	local d = r and (r.Position - live).Magnitude or math.huge
	local range = (c.kind == "insane") and INSANE_RANGE or STEAL_RANGE
	if d > range then
		return nil -- firing from out of range returns false and reads as a refusal
	end
	lastNote = nil
	local ok, res
	if c.kind == "insane" then
		ok, res = req(remotes.game.nests.takeInsaneEgg:request(c.zone))
	else
		ok, res = req(remotes.game.nests.stealEgg:request(c.zone, c.pos))
	end
	if ok and res == true then
		return true
	end
	if ok == nil then
		return "timeout" -- the nest still exists and we were in range; just try again
	end
	return false
end

-- A carried chicken is welded into the character, which is how the probe read it
-- (probe T4's "still carrying"). Positive detection only: if we cannot see a carry we
-- report false, because a detector that guesses "yes" would deadlock the farm on a
-- bank that can never complete.
local function carrying()
	local c = player.Character
	if not c then
		return false
	end
	if c:FindFirstChild("Chicken") then
		return true
	end
	for _, d in ipairs(c:GetChildren()) do
		if d:GetAttribute("chickenName") then
			return true -- the model name varies by species; the attribute does not
		end
	end
	return false
end

-- Arriving at the base deposits by itself -- no dropChicken, no placeChicken.
-- equipBestChickens then places anything sitting in the backpack, which is the
-- game's own auto-place button and knows your slot count better than we would.
--
-- It is still a round trip, so the fire is not the confirm: poll for the carry to
-- clear. A deposit that silently did not take leaves you holding the chicken, and
-- then EVERY later steal is refused for space and parks its nest -- which is how one
-- bad bank used to park the whole map, one nest at a time, without a word.
local function deposit(alive)
	local _, pos = myBase()
	if not pos then
		warnf("no base found, cannot deposit")
		return false
	end
	if not goTo(pos, alive) then
		return false
	end
	task.wait(SETTLE)
	pcall(function()
		remotes.data.base.equipBestChickens:fire()
	end)
	local t0 = os.clock()
	while os.clock() - t0 < BANK_CONFIRM do
		if not carrying() then
			return true
		end
		if alive and not alive() then
			return false
		end
		task.wait(0.1)
	end
	-- we arrived and it did not clear. Never seeing a carry at all reads the same way,
	-- so treat that as success rather than looping on a chicken we cannot detect.
	return not carrying()
end

local status = { target = "-", value = "-", weight = "-", rarity = "-", zone = "-", nest = "-", note = "-" }
local farm = { on = false, gen = 0 }
-- Set whenever a deposit comes back false, and the reason the sweep banks before it
-- targets. Not the same as carrying(): carrying() is a live look at the character and
-- reports false when it cannot see the carry at all, so this remembers what the last
-- deposit told us in the case where detection is the thing that is failing.
local mustBank = false
local priority = PRIORITIES[1].label
-- preferInsane is declared in the world section, above best(), since best() reads it

local mark, markAt = "idle", os.clock()
local function step(s)
	mark, markAt = s, os.clock()
end

local function setFarming(state)
	farm.on = state
	if not state then
		step("idle")
		-- a stopped farm must not keep showing its last target -- otherwise "stopped"
		-- and "still working the same nest" look identical on the panel
		status.target, status.value, status.weight = "-", "-", "-"
		status.rarity, status.zone, status.nest, status.note = "-", "-", "-", "-"
		return
	end
	farm.gen += 1
	local mine = farm.gen
	mustBank = false -- a fresh run re-reads the world; do not inherit the last run's
	-- verdict, which may have been about a base that has since been claimed

	-- Its own thread, and that is the entire point: a farm thread parked in a yield
	-- cannot report anything, and everything goes quiet at once. Gated the same as the
	-- farm loop -- gen-checked -- so it dies with this generation instead of stacking
	-- one immortal ticker per paste (it used to be spawned once at file scope, forever).
	task.spawn(function()
		while farm.on and farm.gen == mine do
			task.wait(5)
			if farm.on and farm.gen == mine and os.clock() - markAt > GRAB_TIMEOUT * 4 then
				warnf("stuck %.0fs at: %s", os.clock() - markAt, mark)
			end
		end
	end)

	task.spawn(function()
		local cands, lastScan, lastScanWarn = {}, 0, 0
		local function alive()
			return farm.on and farm.gen == mine
		end
		while alive() do
			if os.clock() - lastScan > SCAN_EVERY or #cands == 0 or rescanNow then
				step("scan")
				local out, any = scan(alive)
				cands = out
				lastScan = os.clock()
				rescanNow = false
				if not any and os.clock() - lastScanWarn > 30 then
					warnf("no zone answered getNestContents -- server not responding, or remotes changed shape?")
					lastScanWarn = os.clock()
				end
			end
			-- Bank before targeting anything. A chicken still on us means every steal
			-- from here is refused for space, and a refusal parks its nest -- so going
			-- for another nest while carrying used to park the whole map, one nest at a
			-- time, and read from outside as "it just teleports around doing nothing".
			if mustBank or carrying() then
				local banked = false
				local ran = claim(function()
					step("bank / home")
					for i = 1, BANK_TRIES do
						if not alive() then
							return
						end
						if deposit(alive) then
							banked = true
							return
						end
						status.note = string.format("bank failed -- try %d of %d", i, BANK_TRIES)
						task.wait(1)
					end
				end)
				if banked then
					mustBank = false
					status.note = "banked"
				elseif not ran then
					task.wait(0.2) -- the seller holds the lock; try again next pass
				elseif alive() then
					mustBank = true
					warnf("still carrying after %d bank attempts -- backing off %ds", BANK_TRIES, PARK)
					status.note = "cannot bank -- is the base claimed, and does it have a free slot?"
					task.wait(PARK) -- OUTSIDE the lock: a stuck bank must not also stall the seller
				end
				continue
			end

			local c = best(cands, priority)
			if not c then
				step("no target")
				-- an all-parked candidate list is not an empty one, so #cands never
				-- forces the rescan and the loop would idle out the rest of SCAN_EVERY
				task.wait(IDLE_RESCAN)
				rescanNow = true
			else
				status.target, status.zone, status.nest = c.desc.label, c.zone, c.key
				status.value = string.format("%d", c.desc.value)
				status.weight = string.format("%.1f", c.desc.weight)
				status.rarity = string.format("%d", c.desc.rarity)
				local ran = claim(function()
					step("grab " .. c.key .. " / press")
					local got = grab(c, alive)
					if got == true then
						misses[c.key], stalls[c.key] = nil, nil
						status.note = "stole " .. c.desc.label
						step("grab " .. c.key .. " / home")
						-- the return is the whole point: a silent bank failure leaves the
						-- chicken on us, and the top of the loop has to know that before it
						-- picks another nest
						if not deposit(alive) and alive() then
							mustBank = true
							status.note = "stole " .. c.desc.label .. ", but the bank did not take"
						end
					elseif got == false then
						misses[c.key], stalls[c.key] = nil, nil
						parked[c.key] = os.clock() + PARK
						status.note = freshNote() or "refused"
					elseif got == "timeout" then
						-- the press reached the server; we just did not hear back. Not the
						-- nest's fault, so no miss strike -- but it cannot retry forever.
						misses[c.key] = nil
						stalls[c.key] = (stalls[c.key] or 0) + 1
						status.note = string.format(
							"no answer for %s -- timeout %d of %d",
							c.desc.label,
							stalls[c.key],
							TIMEOUT_STRIKES
						)
						if stalls[c.key] >= TIMEOUT_STRIKES then
							parked[c.key] = os.clock() + PARK
							stalls[c.key] = nil
							say("parking %s -- %d timeouts in a row", c.key, TIMEOUT_STRIKES)
						end
					elseif alive() then
						-- alive() guards this whole branch: goTo returns false (grab maps it
						-- to nil) when the farm is toggled off mid-travel, and a cancelled
						-- sweep is not a miss against the target -- it never got a real shot.
						misses[c.key] = (misses[c.key] or 0) + 1
						status.note = string.format(
							"could not reach %s -- strike %d of %d",
							c.desc.label,
							misses[c.key],
							MISS_STRIKES
						)
						if misses[c.key] >= MISS_STRIKES then
							parked[c.key] = os.clock() + PARK
							misses[c.key] = nil
							say("parking %s -- could not reach it %d times", c.key, MISS_STRIKES)
						end
					end
				end)
				if not ran then
					task.wait(0.2)
				end
			end
		end
		if farm.gen == mine then -- only the current generation may switch it off
			farm.on = false
		end
	end)
end

-- base -----------------------------------------------------------------------
-- The store is the game's own mirror of your save, so streaming cannot touch it and
-- it is what the game's HUD reads. ripeAt is an ABSOLUTE SERVER TIME.
-- Report whether we could READ, not just the number: failing open to 0 reads as
-- "no eggs", which silently inverts every gate built on it.
local function penEggs()
	local p = producer()
	if not p then
		return {}, false
	end
	local okS, sel = pcall(require, RS.shared.state.selectors.sessionSelectors.penEggSelectors)
	if not okS then
		return {}, false
	end
	local okG, eggs = pcall(function()
		return p:getState(sel.selectPenEggs(player.Name))
	end)
	if not okG or type(eggs) ~= "table" then
		return {}, false
	end
	return eggs, true
end

-- This loop never moves the character, so it must NOT take the claim() lock --
-- there is nothing here for it to fight the farm over.
local claimer = { on = false, gen = 0 }

local function setClaiming(state)
	claimer.on = state
	if not state then
		return
	end
	claimer.gen += 1
	local mine = claimer.gen
	task.spawn(function()
		while claimer.on and claimer.gen == mine do
			local eggs, ok = penEggs()
			if ok then
				local now = workspace:GetServerTimeNow()
				for id, e in pairs(eggs) do
					if not (claimer.on and claimer.gen == mine) then
						break
					end
					if type(e) == "table" and type(e.ripeAt) == "number" and now >= e.ripeAt then
						local okC, res = req(remotes.data.base.claimEgg:request(id))
						say("claim %s -> %s %s", tostring(id):sub(1, 8), tostring(okC), tostring(res))
						task.wait(CLAIM_GAP)
					end
				end
			else
				-- ponytail: store unreadable, fall back to the blunt instrument.
				-- claimAllEggs takes no argument and the server sorts out which are ripe.
				pcall(function()
					remotes.data.base.claimAllEggs:fire()
				end)
			end
			task.wait(CLAIM_POLL)
		end
		if claimer.gen == mine then -- only the current generation may switch itself off
			claimer.on = false
		end
	end)
end

-- Backpack items are the game's own struct too, read the same way as penEggs:
-- report whether we could READ, not just the count.
local function eggCount()
	local p = producer()
	if not p then
		return 0, false
	end
	local okS, sel = pcall(require, RS.shared.state.selectors.storeSelectors.backpackSelectors)
	if not okS then
		return 0, false
	end
	local okG, items = pcall(function()
		return p:getState(sel.selectBackpackItems(player.Name))
	end)
	if not okG or type(items) ~= "table" then
		return 0, false
	end
	local n = 0
	for _, it in pairs(items) do
		if type(it) == "table" and it.egg then
			n += 1
		end
	end
	return n, true
end

-- This loop teleports, so unlike the claim loop it DOES take the claim() lock --
-- it must not run mid-grab and steal the character out from under a farm sweep.
local seller = { on = false, gen = 0 }
local sellAt = SELL_AT -- live-tunable via the Input below

local function setSelling(state)
	seller.on = state
	if not state then
		return
	end
	seller.gen += 1
	local mine = seller.gen
	task.spawn(function()
		while seller.on and seller.gen == mine do
			local n, ok = eggCount()
			if ok and n >= sellAt then
				-- takes the lock: this teleports, so it must not run mid-grab
				local ran = claim(function()
					pcall(function()
						remotes.game.teleport.teleportTo:fire("sell")
					end)
					task.wait(2) -- a SERVER teleport; firing the sell before it lands loses it
					pcall(function()
						remotes.data.backpack.sellAllItems:fire("egg")
					end)
					task.wait(1)
					local after, okAfter = eggCount()
					if okAfter then
						say("sold: %d -> %d eggs", n, after)
					else
						say("sold: %d eggs, but could not re-read the backpack after", n)
					end
					-- Walk it back while we still hold the lock. Left at the sell zone,
					-- the farm's next trip starts from the far side of the map -- the
					-- longest travel in the run, and the one most likely to fail.
					local _, home = myBase()
					if home then
						goTo(home, function()
							return seller.on and seller.gen == mine
						end)
					end
				end)
				if not ran then
					task.wait(1) -- lock held by the farm right now; retry next poll, don't drop it
				end
			end
			task.wait(SELL_POLL)
		end
		if seller.gen == mine then -- only the current generation may switch itself off
			seller.on = false
		end
	end)
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, WindUI = panel({
	game = "Steal a Chicken Egg",
	folder = "StealAChickenEgg", -- never rename: WindUI saves configs under this
	size = UDim2.fromOffset(520, 460),
})
if not Window then
	-- panel.lua already said why -- but noteConn/rescanConn are live connections
	-- installed before this fetch, and nothing else can ever reach them past this
	-- return; leaving them would leak one more of each per re-paste.
	pcall(function()
		noteConn()
	end)
	pcall(function()
		rescanConn()
	end)
	return
end

local Tab = Window:Tab({ Title = "主功能", Icon = "solar:egg-bold" })

local secFarm = Tab:Section({ Title = "刷蛋", Icon = "solar:egg-bold", Box = true, Opened = true })

secFarm:Toggle({ Title = "自动刷蛋", Value = false, Callback = function(state)
	setFarming(state)
end })

secFarm:Toggle({ Title = "自动领取已完成的蛋", Value = false, Callback = function(state)
	setClaiming(state)
end })

-- takeInsaneEgg has never actually been fired -- it is dump-derived -- so it stays
-- off until proven. INSANE_RANGE is still unmeasured (see config comment at top);
-- this cannot be verified without a live session, so it ships at the nest distance
-- until someone with a running game raises it and records the working value.
secFarm:Toggle({
	Title = "优先疯狂鸡",
	Desc = "Untested remote -- watch F9 the first time",
	Value = false,
	Callback = function(state)
		preferInsane = state
	end,
})

local prioLabels = {}
for _, p in ipairs(PRIORITIES) do
	table.insert(prioLabels, p.label)
end
secFarm:Dropdown({
	Title = "蛋优先级",
	Values = prioLabels,
	Value = PRIORITIES[1].label,
	Callback = function(v)
		if priorityByLabel(v).label == v then
			priority = v -- ignore unknowns: Refresh re-fires this with "" on its own thread
		end
	end,
})

-- WindUI hands a Multi callback a list, a map, or the row tables back, depending on
-- the build panel.lua fetched. Reading a map as a list leaves the set empty, and an
-- empty set filters EVERYTHING out -- which is exactly what "the zone filter does
-- nothing" looks like.
local function ticked(v)
	local out = {}
	if type(v) ~= "table" then
		return out
	end
	for k, val in pairs(v) do
		if type(k) == "string" and val == true then
			out[k] = true -- map shape
		elseif type(val) == "string" then
			out[val] = true -- list shape
		elseif type(val) == "table" and type(val.Title) == "string" then
			out[val.Title] = true -- row shape
		end
	end
	return out
end

do -- self-check: all three shapes must produce the same set
	assert(ticked({ "forest", "abyss" }).forest, "list shape")
	assert(ticked({ forest = true }).forest, "map shape")
	assert(ticked({ { Title = "森林" } }).forest, "row shape")
	assert(next(ticked(nil)) == nil, "nil is empty, not everything")
end

local allZones = zones()
for _, z in ipairs(allZones) do
	wanted[z] = true -- default: the whole map
end
secFarm:Dropdown({
	Title = "区域",
	Values = allZones,
	Value = allZones,
	Multi = true,
	Callback = function(v)
		local set = ticked(v)
		if next(set) == nil then
			return -- a cleared dropdown means "no targets ever"; keep the old set
		end
		table.clear(wanted) -- the loop holds `wanted` as an upvalue; never reassign
		for z in pairs(set) do
			wanted[z] = true
		end
	end,
})

secFarm:Toggle({ Title = "自动出售蛋", Value = false, Callback = function(state)
	setSelling(state)
end })

secFarm:Input({
	Title = "出售于",
	Value = tostring(SELL_AT),
	Placeholder = "eggs held",
	Callback = function(v)
		local n = tonumber(v)
		if n and n >= 1 then
			sellAt = math.floor(n)
			say("sell threshold now %d", sellAt)
		end
	end,
})

local secStatus = Tab:Section({ Title = "状态", Icon = "solar:info-circle-bold", Box = true, Opened = true })
local statusRow = secStatus:Paragraph({ Title = "空闲", Desc = "-" })

-- A resumed thread loses the capability to touch the hidden GUI: the farm gets away
-- with its first write and throws "lacking capability Plugin" on every one after a
-- task.wait, which kills the loop with the toggle stuck ON. Heartbeat is called by
-- the engine with our own identity, so the drain runs there and the loops only ever
-- write to a plain table.
local lastDrawn = ""
local drain = RunService.Heartbeat:Connect(function()
	local line = string.format(
		"%s  |  value %s  weight %s  rarity %s\nzone %s  |  nest %s\n%s",
		status.target, status.value, status.weight, status.rarity, status.zone, status.nest, status.note
	)
	if line ~= lastDrawn then
		lastDrawn = line
		pcall(function()
			statusRow:SetTitle(status.target)
			statusRow:SetDesc(line)
		end)
	end
end)

-- close ----------------------------------------------------------------------
local function stopAll()
	setFarming(false)
	setClaiming(false)
	setSelling(false)
	pcall(function()
		noteConn()
	end)
	pcall(function()
		rescanConn()
	end)
	pcall(function()
		drain:Disconnect()
	end)
end

Window:OnDestroy(function()
	stopAll()
	getgenv().stealChickenEggStop = nil
end)

getgenv().stealChickenEggStop = function()
	stopAll()
	pcall(function()
		Window:Destroy()
	end)
	getgenv().stealChickenEggStop = nil
end

say("ready -- steal range %d, %d zones", STEAL_RANGE, (function()
	local n = 0
	for _ in pairs(nestsIF.zoneAreas) do
		n += 1
	end
	return n
end)())
