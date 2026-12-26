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

--[[ Steal a Fish Egg -- fish eggs off the ocean beds (99183404085821)

     FARM   : scores every egg on the map, teleports to the best one, holds its prompt,
              and banks it by firing TheLinePart's touch -- from wherever it is standing.

              There is no return trip. The steal completes on a server-side Touched on
              workspace.TheLine.TheLinePart, and firetouchinterest reaches that handler
              without moving you, so a Mythic in Atlantis costs one teleport, not two.

              "Best" is the fish's PerSec out of the game's own FishSystem.FishConfig,
              times the egg's Scale multiplier (Scale, not Kg -- feeding raw Kg into
              PerSecScaleExponent saturates the clamp at 118kg and eggs run to 1.3M).
              NOT rarity: rarity is fixed per fish type and runs
              backwards against value -- an Epic ChickenFish (6,500/s) is worth 3.7x a
              Legendary Dolphin (1,770/s), and an Epic MohawkTang (14/s) is worth less
              than a Basic Stingray (22/s). Rarity is printed, never sorted on.

     MIN $/S: eggs scoring under this are skipped. You carry one egg at a time and each
              one costs a Backpack slot you place by hand, so hauling a 5/s Goldfish is
              worse than waiting. With nothing over the floor it parks at your base and
              idles on SpawnedEggs.ChildAdded rather than spinning -- out of the chasers'
              water, and where you place what it banked.

     TP BASE: a button, to your own base's SpawnPoint -- where you place what you banked.
              Refuses while Auto Farm is on rather than teleporting you mid-grab.

     RightControl rolls it up to a bare Zegion pill, RightAlt hides it outright.
     Stop: getgenv().stealFishEggStop() ]]

-- config ---------------------------------------------------------------------
local LIFT = 6 -- studs above an egg's PrimaryPart to land. The prompt reaches ~15 and the
-- models are a few studs tall, so this is "close enough to grab, not inside the mesh".
local OPEN_DIST = 200 -- what we force MaxActivationDistance to before pressing. All three
-- prompt gates are client-enforced, so all three can be opened -- but math.huge is
-- rejected by the engine and THROWS, inside the pcall, with nothing in the console.
local SETTLE = 0.35 -- after a hop, before the first press. The prompt's range check runs
-- against where the SERVER thinks we are. Raise if grabs fire but nothing lands.
local PRESS_GAP = 0.05 -- between re-fires of the prompt. The grab landed in 0.05s when
-- probed, so this is a retry cadence, not a hold timer.
local GRAB_TIMEOUT = 4 -- give up on one egg. A grab that lands does so well under 1s;
-- this wants to stay small, because a refusal is what teaches us to park a target.
local BANK_TIMEOUT = 3 -- wait for the in-place touch to bank before falling back to the
-- line. Two round trips, so it needs headroom over ping.
local LINE_BANK_TIMEOUT = 5 -- wait after actually hopping to the line
local ARRIVE = 3 -- WaitForChild budget for an egg's PrimaryPart after a hop
local SNAP_CHECK = 0.6 -- how long after a hop to re-check position. A server revert only
-- shows up after a round trip; checking immediately would always read "arrived".
local SNAP_TOLERANCE = 60 -- studs. Past this we were put back, not merely drifting.
local REVERT_STRIKES = 3 -- consecutive reverts before the hop is retired for the session
local REFUSE_STRIKES = 3 -- refusals before a target is parked
local PARK_SECONDS = 90 -- how long a parked target stays skipped
local MISS_STRIKES = 3 -- consecutive "no prompt to fire at" before parking too. Something
-- we can never reach still has to step aside, even though it never refused us.
local IDLE_BEAT = 5 -- re-check cadence while idling under the floor, as a backstop to the
-- ChildAdded wakeup in case a spawn ever lands without firing it
local BASE_RADIUS = 25 -- how close to the base spawn counts as "already parked". Wide
-- enough that ordinary drift doesn't re-teleport you every idle beat.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local player = Players.LocalPlayer

if getgenv and getgenv().stealFishEggStop then
	getgenv().stealFishEggStop() -- re-running must not stack a second panel or loop
end

-- The panel drains this from a Heartbeat, which the engine calls with our own identity.
-- A loop thread that writes to the window directly gets away with its first write and
-- throws "lacking capability Plugin" on every one after a task.wait.
local pending = nil
local function say(msg)
	pending = msg
end

local function log(...)
	print("[stealegg]", ...)
end

-- world ----------------------------------------------------------------------
local function char()
	local c = player.Character
	if not c then
		return nil, nil
	end
	local hrp = c:FindFirstChild("HumanoidRootPart")
	return (hrp and c or nil), hrp
end

local function carrying()
	return player:GetAttribute("CarryingEgg") == true
end

-- Banking and LOSING the egg both clear CarryingEgg, so the only honest confirm is a Tool
-- that wasn't there before. It lands in the Backpack and is auto-equipped into the
-- Character about a tenth of a second later -- ChaseCarryUI unequips everything while you
-- carry, so it re-equips the moment the carry ends -- which is why both are scanned.
local function toolNames()
	local seen = {}
	local c = player.Character
	for _, where in ipairs({ player:FindFirstChildOfClass("Backpack"), c }) do
		if where then
			for _, t in ipairs(where:GetChildren()) do
				if t:IsA("Tool") then
					seen[t] = true
				end
			end
		end
	end
	return seen
end

local function gainedTool(before)
	local c = player.Character
	for _, where in ipairs({ player:FindFirstChildOfClass("Backpack"), c }) do
		if where then
			for _, t in ipairs(where:GetChildren()) do
				if t:IsA("Tool") and not before[t] then
					return t.Name
				end
			end
		end
	end
	return nil
end

-- scoring --------------------------------------------------------------------
-- The whole value model is one require. PerSec spans 5 to 196,000,000 across the 37 fish
-- while Kg only moves the payout inside a 0.7..2 band, so PerSec dominates by seven orders
-- of magnitude and a Kg sort is not a near-miss -- it is a different farm.
local byModel, kgMin, kgMax, kgExp = nil, 0.7, 2, 0.22

local function loadConfig()
	local ok, cfg = pcall(function()
		local sys = ReplicatedStorage:WaitForChild("FishSystem", 10)
		return require(sys:WaitForChild("FishConfig", 10))
	end)
	if not ok or type(cfg) ~= "table" or type(cfg.Fish) ~= "table" then
		warn("[stealegg] FishConfig failed to load -- falling back to a Kg sort, which ranks")
		warn("[stealegg] eggs WRONG. Check whether the module moved:", cfg)
		return false
	end
	byModel = {}
	local n = 0
	for _, fish in pairs(cfg.Fish) do
		if type(fish) == "table" and fish.EggModelName then
			byModel[fish.EggModelName] = fish
			n = n + 1
		end
	end
	local s = cfg.Settings
	if type(s) == "table" then
		kgMin = tonumber(s.MinPerSecMultiplier) or kgMin
		kgMax = tonumber(s.MaxPerSecMultiplier) or kgMax
		kgExp = tonumber(s.PerSecScaleExponent) or kgExp
	end
	log(("FishConfig loaded -- %d egg types, Kg multiplier %.2f..%.2f"):format(n, kgMin, kgMax))
	return true
end

-- The server computes the real FishPerSec and never sends us the formula, so this is a
-- monotonic approximation from the same constants. It only has to ORDER eggs correctly,
-- and against a 7-order-of-magnitude PerSec spread this band cannot flip the ranking
-- except between two eggs of the same type -- where it is exactly the right tiebreak.
--
-- It takes SCALE, not Kg. The constant is PerSec*Scale*Exponent and it pairs with
-- Min/MaxPerSecMultiplier the same way PerSecGuiScaleExponent pairs with
-- PerSec{Min,Max}GuiScale. Feeding it raw Kg saturates the clamp at 118kg -- every egg
-- above that would score identically, and eggs run to 1,300,000kg.
local function sizeMult(model)
	local scale = tonumber(model:GetAttribute("Scale"))
	if not scale or scale <= 0 then
		-- No Scale attribute: fall back to Kg so ordering degrades rather than collapsing.
		-- EggConfig.KgScalePoints is the real Kg->Scale curve; this is its rough shape.
		local kg = tonumber(model:GetAttribute("Kg")) or 0
		scale = kg > 0 and math.clamp(0.75 * (kg ^ 0.13), 0.75, 6.5) or 0.75
	end
	return math.clamp(scale ^ kgExp, kgMin, kgMax)
end

local function scoreOf(model)
	if not byModel then
		return tonumber(model:GetAttribute("Kg")) or 0 -- degraded, but not nothing
	end
	local fish = byModel[model:GetAttribute("EggType")]
	if not fish then
		return 0
	end
	return (tonumber(fish.PerSec) or 0) * sizeMult(model)
end

-- Self-checks: the ordering is the whole feature, so it fails loudly at load rather than
-- quietly ranking eggs wrong for a whole session.
do
	local function fake(attrs)
		return { GetAttribute = function(_, k)
			return attrs[k]
		end }
	end
	assert(sizeMult(fake({ Scale = 6.5 })) > sizeMult(fake({ Scale = 0.75 })), "sizeMult rises with Scale")
	assert(sizeMult(fake({ Scale = 6.5 })) < kgMax, "sizeMult must NOT saturate across the real Scale range")
	assert(sizeMult(fake({ Kg = 75000 })) > sizeMult(fake({ Kg = 10 })), "Kg fallback stays monotonic")
	assert(sizeMult(fake({})) >= kgMin, "no attributes at all still floors cleanly")
end

local function labelOf(model)
	return ("%s / %s / %s kg"):format(
		tostring(model:GetAttribute("DisplayName") or model.Name),
		tostring(model:GetAttribute("Rarity")),
		tostring(math.floor(tonumber(model:GetAttribute("Kg")) or 0))
	)
end

local function money(n)
	for _, unit in ipairs({ { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }) do
		if n >= unit[1] then
			return ("%.1f%s"):format(n / unit[1], unit[2])
		end
	end
	return ("%.0f"):format(n)
end

-- Weak keys, so a despawned egg drops out of the park list on its own.
local parked = setmetatable({}, { __mode = "k" })
local refusals = setmetatable({}, { __mode = "k" })
local misses = setmetatable({}, { __mode = "k" })

local floor = 0 -- live, written by the Min $/s input

local function best()
	local folder = workspace:FindFirstChild("SpawnedEggs")
	if not folder then
		return nil
	end
	local now = os.clock()
	local pick, pickScore
	for _, m in ipairs(folder:GetChildren()) do
		if m:IsA("Model") and m:GetAttribute("PromptBusy") ~= true then
			local until_ = parked[m]
			if not until_ or now >= until_ then
				local s = scoreOf(m)
				if s >= floor and (not pickScore or s > pickScore) then
					pick, pickScore = m, s
				end
			end
		end
	end
	return pick, pickScore
end

-- travel ---------------------------------------------------------------------
local hopRetired = false
local reverts = 0

-- Three answers, not two. Counting a respawn as a revert would retire the fast path over
-- nothing, and conflating "reverted" with "arrived" hides the one thing worth knowing.
local function hop(pos)
	local c, hrp = char()
	if not c then
		return "nochar"
	end
	hrp.CFrame = CFrame.new(pos)
	task.wait(SNAP_CHECK)
	local c2, hrp2 = char()
	if not c2 then
		return "nochar"
	end
	if (hrp2.Position - pos).Magnitude > SNAP_TOLERANCE then
		return "reverted"
	end
	return "ok"
end

-- MoveTo only steers and gives up after ~6-8s, so it has to be re-issued on a beat.
local function swimTo(pos, budget)
	local c = select(1, char())
	if not c then
		return false
	end
	local hum = c:FindFirstChildOfClass("Humanoid")
	if not hum then
		return false
	end
	local deadline = os.clock() + (budget or 20)
	while os.clock() < deadline do
		local c2, hrp2 = char()
		if not c2 then
			return false
		end
		if (hrp2.Position - pos).Magnitude < 12 then
			return true
		end
		hum:MoveTo(pos)
		task.wait(0.5)
	end
	return false
end

local function travel(pos)
	if not hopRetired then
		local verdict = hop(pos)
		if verdict == "ok" then
			reverts = 0
			return true
		elseif verdict == "nochar" then
			return false -- a respawn, not a refusal: leave the strike count alone
		end
		reverts = reverts + 1
		warn(("[stealegg] teleport was undone (%d/%d)"):format(reverts, REVERT_STRIKES))
		if reverts >= REVERT_STRIKES then
			hopRetired = true
			warn("[stealegg] the server is refusing teleports -- swimming from here on.")
			say("teleport refused, swimming")
		end
	end
	return swimTo(pos)
end

-- grab -----------------------------------------------------------------------
-- All three gates are enforced by the client, which is us, so all three can be opened.
-- Out of range there is no press at all, which reads as a refusal rather than a miss.
local function openGates(prompt)
	pcall(function()
		prompt.Enabled = true
		prompt.RequiresLineOfSight = false
		prompt.MaxActivationDistance = OPEN_DIST
	end)
end

-- fireproximityprompt won every probe in 0.05s, so it leads. The other two are kept
-- because which one wins is not stable between games or runs, and a fallback that is
-- never reached costs nothing.
local function press(prompt)
	if fireproximityprompt then
		pcall(function()
			fireproximityprompt(prompt, 1)
		end)
		return
	end
	local ok = pcall(function()
		prompt:InputHoldBegin()
	end)
	if ok then
		-- InputHoldEnd on EVERY exit: a leaked begin sticks the prompt held and poisons
		-- every later grab.
		task.delay(prompt.HoldDuration + 0.35, function()
			pcall(function()
				prompt:InputHoldEnd()
			end)
		end)
		return
	end
	local key = prompt.KeyboardKeyCode
	if key and key ~= Enum.KeyCode.Unknown then
		VirtualInputManager:SendKeyEvent(true, key, false, game)
		task.delay(prompt.HoldDuration + 0.35, function()
			VirtualInputManager:SendKeyEvent(false, key, false, game)
		end)
	end
end

-- "ok" | "refused" | "nostream". A streaming hiccup and a refusal are different bugs and
-- get fixed in opposite ways, so they must not share an answer.
local function grab(model, alive)
	local part = model.PrimaryPart or model:WaitForChild("PrimaryPart", ARRIVE)
	if not part then
		return "nostream"
	end
	local prompt = model:FindFirstChildWhichIsA("ProximityPrompt", true)
	if not prompt then
		return "nostream"
	end
	openGates(prompt)

	-- Pin to a spot read ONCE, before the loop: the grab puts the egg above your
	-- shoulders, so re-reading its live pivot each pass turns you into a rocket.
	local pin = part.Position + Vector3.new(0, LIFT, 0)
	task.wait(SETTLE)

	local deadline = os.clock() + GRAB_TIMEOUT
	while os.clock() < deadline do
		if not alive() then
			return "refused"
		end
		if carrying() then
			return "ok"
		end
		press(prompt)
		local _c, hrp = char()
		if hrp then
			hrp.CFrame = CFrame.new(pin) -- hold through knockback; a chaser would otherwise
			-- drag us out of range and a working press would read as a refusal
		end
		task.wait(PRESS_GAP)
	end
	return carrying() and "ok" or "refused"
end

-- base -----------------------------------------------------------------------
-- Known path first, scan as the fallback: the player's own BaseName attribute names it
-- directly, but that attribute is only useful if it still agrees with OwnerUserId -- a
-- base gets reassigned when someone leaves.
local function myBase()
	local bases = workspace:FindFirstChild("Bases")
	if not bases then
		return nil
	end
	local named = player:GetAttribute("BaseName")
	if named then
		local b = bases:FindFirstChild(tostring(named))
		if b and b:GetAttribute("OwnerUserId") == player.UserId then
			return b
		end
	end
	for _, b in ipairs(bases:GetChildren()) do
		if b:GetAttribute("OwnerUserId") == player.UserId then
			return b
		end
	end
	return nil
end

-- Returns the spot to stand on, or nil. The base MODEL's pivot is ~13 studs up in the air
-- above the tank, so landing on that drops you; SpawnPoint is the one on the ground.
local function baseSpot()
	local b = myBase()
	if not b then
		return nil
	end
	local spawn = b:FindFirstChild("SpawnPoint")
	if spawn and spawn:IsA("BasePart") then
		return spawn.Position + Vector3.new(0, 3, 0), b.Name
	end
	return b:GetPivot().Position, b.Name
end

-- Distance rather than a "we already parked" flag: a respawn, a chaser knockback or a
-- manual swim all move us off the pad, and a flag would keep insisting we are still there.
local function nearBase(spot)
	local _c, hrp = char()
	return hrp ~= nil and (hrp.Position - spot).Magnitude < BASE_RADIUS
end

-- bank -----------------------------------------------------------------------
local function theLine()
	local folder = workspace:FindFirstChild("TheLine")
	return folder and folder:FindFirstChild("TheLinePart")
end

local function fireLine(line)
	local _c, hrp = char()
	if not hrp or not firetouchinterest then
		return false
	end
	pcall(function()
		firetouchinterest(hrp, line, 0) -- begin
	end)
	task.wait(0.15)
	pcall(function()
		firetouchinterest(hrp, line, 1) -- end
	end)
	return true
end

local function waitBanked(before, window)
	local deadline = os.clock() + window
	while os.clock() < deadline do
		if not carrying() then
			task.wait(0.4) -- the Tool is a second round trip after the attribute clears
			return gainedTool(before)
		end
		task.wait(0.05)
	end
	return nil
end

-- Fires in place first. That was probe-confirmed on a CoralReef egg, near the line -- what
-- is NOT proven is whether it still registers from the far end of the map, so the hop to
-- the line stays as a fallback and the console says which path actually paid.
local function bank(before)
	local line = theLine()
	if not line then
		warn("[stealegg] workspace.TheLine.TheLinePart is gone -- the map changed")
		return nil
	end

	if fireLine(line) then
		local tool = waitBanked(before, BANK_TIMEOUT)
		if tool then
			return tool, "in place"
		end
	end

	-- Into the part's own plane at a Y inside its extents, not past it: a jump that lands
	-- beyond a Touched volume never intersects it and fires nothing.
	local y = math.max(line.Position.Y - line.Size.Y / 2 + 3, 118)
	travel(Vector3.new(line.Position.X, y, line.Position.Z))
	fireLine(line)
	local tool = waitBanked(before, LINE_BANK_TIMEOUT)
	if tool then
		return tool, "at the line"
	end
	return nil
end

-- farm -----------------------------------------------------------------------
local farming, gen = false, 0
local spawnWatch, notify, drain = nil, nil, nil
local setFarming -- forward, so the toggle can switch itself off

local function cycle(alive)
	local model, score = best()
	if not model then
		return "idle"
	end

	local label = labelOf(model)
	say(("-> %s ($%s/s)"):format(label, money(score)))

	local part = model.PrimaryPart
	local pos = part and part.Position or model:GetPivot().Position
	if not travel(pos + Vector3.new(0, LIFT, 0)) then
		return "moved" -- no character, or swimming timed out; just go round again
	end
	if not alive() then
		return "stopped"
	end

	local before = toolNames()
	local result = grab(model, alive)

	if result == "nostream" then
		local n = (misses[model] or 0) + 1
		misses[model] = n
		if n >= MISS_STRIKES then
			parked[model] = os.clock() + PARK_SECONDS
			misses[model] = nil
			log(("parked %s -- unreachable %dx"):format(label, n))
		end
		return "moved"
	elseif result == "refused" then
		misses[model] = nil
		local n = (refusals[model] or 0) + 1
		refusals[model] = n
		if n >= REFUSE_STRIKES then
			parked[model] = os.clock() + PARK_SECONDS
			refusals[model] = nil
			log(("parked %s -- refused %dx"):format(label, n))
		end
		return "moved"
	end

	misses[model], refusals[model] = nil, nil
	local tool, how = bank(before)
	if tool then
		log(("banked %s ($%s/s) %s -- %s"):format(label, money(score), how, tool))
		say(("banked %s ($%s/s)"):format(label, money(score)))
		return "banked"
	end

	warn(("[stealegg] grabbed %s but could not bank it. Check F9 for the game's own"):format(label))
	warn("[stealegg] notification -- that is where the server words its reason.")
	say("grabbed but could not bank")
	return "moved"
end

setFarming = function(on)
	farming = on
	gen = gen + 1
	local mine = gen
	local function alive()
		return farming and gen == mine
	end

	if not on then
		if spawnWatch then
			spawnWatch:Disconnect()
			spawnWatch = nil
		end
		say("stopped")
		return
	end

	local folder = workspace:FindFirstChild("SpawnedEggs")
	if not folder then
		warn("[stealegg] no workspace.SpawnedEggs -- wrong game, or it hasn't replicated yet")
		say("no SpawnedEggs folder")
		farming = false
		return
	end

	-- Event-driven idle: the same signal the game's own TutorialClient watches. A spawn
	-- wakes the loop instead of it polling an empty map.
	local wake = false
	spawnWatch = folder.ChildAdded:Connect(function()
		wake = true
	end)

	task.spawn(function()
		say("scanning")
		while alive() do
			local ok, result = pcall(cycle, alive)
			if not ok then
				warn("[stealegg] cycle threw:", result)
				task.wait(1)
			elseif result == "idle" then
				-- Wait at base, not wherever the last bank left us. Banking in place is what
				-- makes the farm fast, but it also leaves you floating in open water with the
				-- chasers -- and base is where the eggs get placed anyway.
				local spot, name = baseSpot()
				if spot and not nearBase(spot) then
					say("nothing to take -- heading to " .. tostring(name))
					travel(spot)
				end
				say(("nothing over $%s/s -- waiting at %s"):format(money(floor), tostring(name or "base")))
				local waited = 0
				while alive() and not wake and waited < IDLE_BEAT do
					task.wait(0.25)
					waited = waited + 0.25
				end
				wake = false
			elseif result == "banked" then
				task.wait(0.1) -- a pass that did something goes straight round
			else
				task.wait(0.3)
			end
		end
		-- Only the current generation may flip the switch off, or an old thread finishing
		-- kills a farm that has since been restarted.
		if gen == mine then
			say("stopped")
		end
	end)
end

-- gui ------------------------------------------------------------------------
-- Topbar, icon, bubble, live game name and the shade all live in panel.lua, so a restyle
-- is one file and not seventeen. Fetched here rather than installed by the loader, so this
-- file still pastes and runs on its own.
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()

local Window = panel({
	game = "Steal a Fish Egg", -- fallback until the live name lands
	folder = "StealFishEgg", -- unchanged: renaming it orphans configs already saved in-game
	size = UDim2.fromOffset(460, 360),
})
if not Window then
	return -- panel.lua already said why
end

loadConfig()

local Tab = Window:Tab({ Title = "主功能", Icon = "solar:egg-bold" })
local Farm = Tab:Section({ Title = "刷取", Icon = "solar:box-bold", Box = true, BoxBorder = true, Opened = true })

Farm:Toggle({
	Title = "自动刷取",
	Desc = "Best egg on the map, grab it, bank it. No return trip.",
	Value = false,
	Callback = setFarming, -- :Set() re-fires this, and setFarming is re-entrant
})

Farm:Input({
	Title = "最低 $/秒",
	Desc = "Skip anything worth less. Blank or 0 takes everything.",
	Value = "0",
	Placeholder = "0",
	Callback = function(text)
		floor = tonumber((tostring(text):gsub("[%$,%s]", ""))) or 0
		log(("floor set to $%s/s"):format(money(floor)))
	end,
})

Farm:Button({
	Title = "传送回基地",
	Desc = "Your own base's spawn point, for placing the eggs you've banked",
	Callback = function()
		-- Refuse rather than block: a button that silently waits out a farm sweep and
		-- then teleports you mid-grab reads as broken twice over.
		if farming then
			say("turn Auto Farm off first")
			return
		end
		local spot, name = baseSpot()
		if not spot then
			say("couldn't find your base -- do you own one?")
			warn("[stealegg] no Bases child with OwnerUserId == you, and BaseName didn't resolve")
			return
		end
		say("-> " .. tostring(name))
		if travel(spot) then
			say("at " .. tostring(name))
		else
			say("couldn't reach " .. tostring(name))
		end
	end,
})

local line = Farm:Paragraph({ Title = "状态", Desc = "idle" })

drain = RunService.Heartbeat:Connect(function()
	if pending == nil then
		return
	end
	local msg = pending
	pending = nil
	if not pcall(function()
		line:SetDesc(msg)
	end) then
		print("[stealegg]", msg)
	end
end)

-- The server's real reason for a refusal is worded nowhere else -- not in any client
-- script, not on the model. Listening costs one connection.
local notifyRemote = ReplicatedStorage:FindFirstChild("NotificationRemotes")
notifyRemote = notifyRemote and notifyRemote:FindFirstChild("Notify")
if notifyRemote then
	notify = notifyRemote.OnClientEvent:Connect(function(a, b)
		log("game says:", tostring(a), tostring(b))
	end)
end

-- close ----------------------------------------------------------------------
local function stopAll()
	setFarming(false)
	if notify then
		notify:Disconnect()
		notify = nil
	end
	if drain then
		drain:Disconnect()
		drain = nil
	end
end

Window:OnDestroy(function()
	stopAll()
	getgenv().stealFishEggStop = nil
end)

getgenv().stealFishEggStop = function()
	stopAll()
	pcall(function()
		Window:Destroy()
	end)
	getgenv().stealFishEggStop = nil
end
