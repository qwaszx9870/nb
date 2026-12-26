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

--[[ Steal a Seed -- value-first stealing from the eight zones (122216176958450)

     FARM   : reads the client's own list of every seed on the map, picks the RICHEST one
              rather than the nearest, teleports to it, fires the steal, then carries it
              back over the zone's red line to bank it. One seed at a time -- the game
              only lets you hold one -- so a lap is grab, bank, repeat.
     ZONE   : lowest zone worth stealing from, by name -- Garden, Forest, Desert, up to
              Hell. A seed's rarity is its zone, so this is the value floor too. Read
              live, so raising it mid-run takes effect on the next lap.

     The seeds only exist while a round is running (the timer above the zone). Between
     rounds this idles and says so; it does not need restarting.

     Executor only: the panel is WindUI, fetched with HttpGet, which Studio blocks.
     RightControl rolls it up to a bare Zegion pill, RightAlt hides it outright.
     Stop: getgenv().stealSeedStop() ]]

-- config ---------------------------------------------------------------------
-- The E prompt you press by hand is a client shim (BusinessModules/拾取奖励0D): every
-- 0.1s it re-targets the nearest seed within 12 studs XZ and, on Triggered, calls
-- StealEnemyEgg(gid). So the prompt is not the mechanism -- the remote is -- and there
-- is nothing to fire a prompt at. What we cannot skip is the 12: the shim's copy of that
-- check is client-side, but the server keeps its own. So there is no reach constant here
-- -- the answer isn't to open a gate, it's to stand on the seed, which is what the press
-- loop's per-pass CFrame rewrite does.
local LIFT = 4 -- studs above the seed we park at. It sits on the ground; landing exactly
-- on its CFrame puts our feet through it and the character bounces.

-- ServerCD.Source.Universal is 250ms and StealEnemyEgg is a Universal command, so this
-- sits just above the server's own gate: a refusal at this spacing is a real refusal and
-- not the cooldown answering for it.
local STEAL_GAP = 0.3
local GRAB_WINDOW = 3 -- seconds of re-firing before one seed counts as refused

-- There is deliberately no fixed settle before the first fire. The confirm
-- (TempEnemyEggGid) is an attribute the server writes onto US, so the retry loop below IS
-- the settle: it costs nothing when the server was already ready, and it cannot be tuned
-- wrong the way a constant can.
local PAUSE_WAIT = 2 -- cap on waiting out a GameplayPaused after a hop
local ARRIVE_RADIUS = 25 -- studs; further than this from where we aimed means the server
-- reverted the hop rather than that we drifted

local BANK_WAIT = 2 -- seconds at the red line for the carry to clear
local PLOT_WAIT = 4 -- same, back at the plot. Longer because the trip is the point.
local LINE_MARGIN = 15 -- studs past the divider's Z, on the home side

local TP_STRIKES = 3 -- hops the server reverted before we stop teleporting and walk
local WALK_TIMEOUT = 20 -- seconds a walked leg gets before we give up on it
local SEED_STRIKES = 3 -- refusals on one seed before it's parked
local RETRY_AFTER = 20 -- seconds a parked seed is skipped for. Not zero: the farm takes
-- the highest-value seed first, so un-parking instantly means re-picking the same
-- unreachable one forever.

local IDLE = 1 -- beat when nothing is stealable. A lap that DID something goes straight
-- round again -- an idle beat between seeds is dead time on every single one.
local WATCHDOG = 25 -- seconds without the breadcrumb moving before we say where we are

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().stealSeedStop then
	getgenv().stealSeedStop() -- re-running must not stack a second panel or a second loop
end

local function log(msg)
	print("[seed] " .. msg)
end

local pending -- last thing a loop thread wanted on the status row; drained on Heartbeat
local function say(msg)
	pending = msg
end

-- A breadcrumb, because "it stopped and there was nothing in the console" cannot be
-- debugged after the fact. Every slow step names itself here and the watchdog -- a
-- separate thread, because a farm thread parked in a yield can't report anything -- is
-- the one thing still running that knows where we were.
local mark, markAt = "idle", os.clock()
local function step(what)
	mark, markAt = what, os.clock()
end

-- world ----------------------------------------------------------------------
-- Everything below comes out of the game's own modules rather than a workspace scan. The
-- seed models under Workspace.创建 are the CLIENT's pooled models, pivoted from the table
-- we're about to read -- scanning them would be reading our own mirror the long way round.
local function grab(path, root)
	local node = root
	for _, name in ipairs(path) do
		node = node and node:FindFirstChild(name)
	end
	return node
end

-- There are TWO copies of every client module: the StarterPlayerScripts original and the
-- clone Roblox drops into PlayerScripts at spawn. Only one of them is ever initialised,
-- and it is not the one you'd guess -- all 240 of this game's own call sites require
-- `game.StarterPlayer.StarterPlayerScripts.Business.C_Data`, so THAT is the instance
-- holding the live data. The PlayerScripts clone is a module nobody ever linked, and its
-- GetData() asserts on a nil upvalue. Both are tried below and whichever actually hands
-- back data wins, because being wrong about this looks exactly like joining too early.
local starterBiz = grab({ "StarterPlayerScripts", "Business" }, game:GetService("StarterPlayer"))
local playerBiz = grab({ "Business" }, player:WaitForChild("PlayerScripts", 10))
local GameEvent = grab({ "Business", "OnClientGameEvent" }, ReplicatedStorage)
local ConfigMod = grab({ "Data", "PlayConfig" }, ReplicatedStorage)
local InstanceMod = grab({ "Data", "X1100", "ServerInstanceData" }, ReplicatedStorage)
local ServerRemote = grab({ "RemoteEvent", "ServerRemoteEvent" }, ReplicatedStorage)
-- workspace.系统.ServerInfo -- the round clock. 系统 quoted, not decoded: it's the game's
-- name for the folder and typing it any other way is a rename waiting to happen.
local ServerInfo = grab({ "\231\179\187\231\187\159", "ServerInfo" }, workspace)

if not ((starterBiz or playerBiz) and GameEvent and ConfigMod and InstanceMod and ServerInfo) then
	warn("[seed] this game's modules aren't where they should be -- wrong game, or it updated")
	return
end

local okE, Events = pcall(require, GameEvent)
local okP, Config = pcall(require, ConfigMod)
local okI, Instances = pcall(require, InstanceMod)
if not (okE and okP and okI) then
	warn("[seed] a game module wouldn't load -- nothing to farm without it")
	return
end

-- Ask both copies, and keep asking for a few seconds: the framework links C_Data from its
-- own bootstrap, so a paste during the join can beat it there. Retrying is the difference
-- between "paste it again in five seconds" and a script that just works on a fresh join.
local function readData()
	for _, biz in ipairs({ starterBiz, playerBiz }) do
		local mod = biz and biz:FindFirstChild("C_Data")
		local ok, C_Data = pcall(require, mod)
		if ok and type(C_Data) == "table" and type(C_Data.GetData) == "function" then
			local got, d = pcall(C_Data.GetData)
			if got and type(d) == "table" and type(d.onlyData) == "table" then
				return d
			end
		end
	end
	return nil
end

local data
local deadline = os.clock() + 15
repeat
	data = readData()
	if not data then
		task.wait(0.5)
	end
until data or os.clock() > deadline

if not data then
	warn("[seed] the client's data never turned up -- rejoin, or wait for the game to finish loading")
	return
end

local seeds = data.onlyData.enemyEggItemByGid -- gid -> live seed; the game keeps it current
local chunkZ = Instances.enemyChunk_Z -- zone -> the Z of that zone's red line
local sourceCF = Instances.enemySource_CFrame -- zone -> a known-good spot inside it
local GpState = ServerInfo:FindFirstChild("Gp_State")
local GpTime = ServerInfo:FindFirstChild("Gp_Time")

local function hrp()
	local char = player.Character
	return char and char:FindFirstChild("HumanoidRootPart")
end

local function carrying()
	local gid = player:GetAttribute("TempEnemyEggGid")
	return type(gid) == "number" and gid or 0
end

-- The trap other players throw at you. While it's live the server refuses the steal, and
-- the game's own shim refuses to even show the prompt -- so a lap spent inside one is a
-- lap of refusals that look like the seed's fault.
local function trapped()
	local until_ = player:GetAttribute("UseItemTrapEndTime")
	return type(until_) == "number" and workspace:GetServerTimeNow() < until_
end

local function roundOn()
	return not GpState or GpState.Value == 1
end

-- Which zone a Z sits in. Straight out of the game's own CheckEnemyChunkIndex: the lines
-- run from zone 1 nearest home out to zone 8, Z decreasing, so the deepest line you are
-- past is the zone you're standing in. 0 means home side of all of them.
local function zoneOfZ(z)
	for n = #chunkZ, 1, -1 do
		if z < chunkZ[n] then
			return n
		end
	end
	return 0
end

local function seedName(item)
	local cfg = Config.allRollEgg[item.data and item.data.cfgId]
	return cfg and cfg.name or ("seed " .. tostring(item.data and item.data.gid))
end

-- Rarity first, size as the tiebreak, both read from the game's own config -- so a
-- balance patch is picked up for free rather than from a list copied out of a dump.
-- Which zone a seed came from. The live seed carries it as enemyId, which is the only
-- honest source: `rarity` LOOKS like the zone for the first seven and then stops -- every
-- zone-8 (Inferno) seed is rarity 7, same as Void, so the ladder tops out one short and
-- rarity can neither separate the two nor express "Inferno only". A dropped seed belongs
-- to no enemy, so it's placed by where it lies.
local function zoneOf(item)
	local id = item.enemyId
	if type(id) == "number" and id > 0 then
		return id
	end
	return zoneOfZ(item.cf.Position.Z)
end

-- Zone first, size as the tiebreak. Both read off the game's own state, so a balance patch
-- is picked up for free rather than from a list copied out of a dump.
local function score(item)
	if not (item.data and Config.allRollEgg[item.data.cfgId]) then
		return nil -- a seed the config doesn't know; nothing sane to rank it by
	end
	local zone = zoneOf(item)
	local size = Config.allEggSizeProbability[item.data.sizeLevel]
	return zone * 1000 + (size and size.size or 0), zone
end

-- travel ---------------------------------------------------------------------
local tpStrikes = 0

-- true arrived / false the server reverted us / nil there was no character to move. The
-- third answer matters on its own: a respawn counted as a revert would eventually
-- convince travel() this game snap-backs and retire the fast path over nothing.
local function hop(cf)
	local root = hrp()
	if not root then
		return nil
	end
	root.CFrame = cf
	local deadline = os.clock() + PAUSE_WAIT
	while player.GameplayPaused and os.clock() < deadline do
		task.wait() -- the streaming pause: you landed somewhere the client hasn't got yet
	end
	root = hrp() -- may have respawned while paused
	if not root then
		return nil
	end
	return (root.Position - cf.Position).Magnitude <= ARRIVE_RADIUS
end

-- The fallback when the server won't take our writes. MoveTo only steers and gives up
-- after 6-8s, so it gets re-issued on a beat until we're there or the budget is gone.
local function walkTo(cf)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum then
		return nil
	end
	local deadline = os.clock() + WALK_TIMEOUT
	repeat
		hum:MoveTo(cf.Position)
		hum.MoveToFinished:Wait()
		local root = hrp()
		if not root then
			return nil
		end
		if (root.Position - cf.Position).Magnitude <= ARRIVE_RADIUS then
			return true
		end
	until os.clock() > deadline
	return false
end

-- Hop first, walk only once the server has proved it reverts us. The order matters: a hop
-- is one frame and a walk across a zone is twenty seconds, so paying for the walk before
-- there is evidence would cost every lap of the run.
local function travel(cf)
	if tpStrikes < TP_STRIKES then
		local landed = hop(cf)
		if landed ~= false then
			return landed -- true, or nil for no character
		end
		tpStrikes += 1
		if tpStrikes == TP_STRIKES then
			log(("the server reverted %d hops -- walking from here on, which is much slower"):format(TP_STRIKES))
		end
		return false
	end
	return walkTo(cf)
end

-- farm -----------------------------------------------------------------------
local farming, farmGen = false, 0
local parked = {} -- gid -> os.clock() it may be tried again
local strikes = {} -- gid -> refusals so far
local minZone = 1
local lineBanks = nil -- nil not tried yet / true the red line banks / false it doesn't

local function eligible(item, now)
	if not item or item.isDropping then
		return nil -- still in the air after someone dropped it; nothing to take yet
	end
	local gid = item.data and item.data.gid
	if not gid or (parked[gid] or 0) > now then
		return nil
	end
	local total, zone = score(item)
	if not total or zone < minZone then
		return nil
	end
	return total
end

local function best()
	local now, root = os.clock(), hrp()
	local here = root and root.Position or Vector3.new()
	local pick, pickScore, pickDist
	for _, item in pairs(seeds) do
		local total = eligible(item, now)
		if total then
			local dist = (item.cf.Position - here).Magnitude
			-- Distance only breaks a tie. Two seeds of the same rarity and size are worth
			-- the same, and then the near one is strictly better.
			if not pick or total > pickScore or (total == pickScore and dist < pickDist) then
				pick, pickScore, pickDist = item, total, dist
			end
		end
	end
	return pick
end

-- Fire the steal. The module is the send path -- ClientEvent.InitOnEvent has already
-- rewritten every method on it into a FireServer -- so calling it is exactly what the
-- game's own shim does. The raw remote is the fallback, and it is only a fallback because
-- a hand-written command string is the thing most likely to be wrong.
local function fireSteal(gid)
	if pcall(function()
		Events:StealEnemyEgg(gid)
	end) then
		return true
	end
	if not ServerRemote then
		return false
	end
	return (pcall(function()
		ServerRemote:FireServer("StealEnemyEgg", gid)
	end))
end

-- true got it / false fired for the whole window and it's still there (a refusal, worth a
-- strike) / nil the seed left the table while we were on it -- someone else took it, or
-- the round ended. The third is not our failure and must not be counted as one.
local function takeSeed(gid, cf)
	local deadline = os.clock() + GRAB_WINDOW
	repeat
		if seeds[gid] == nil then
			return nil
		end
		local root = hrp()
		if not root then
			return nil
		end
		-- Rewritten every pass: a single MoveTo drifts, and drifting out of the 12 studs
		-- mid-window turns a good grab into a timeout with nothing in the console.
		root.CFrame = cf
		fireSteal(gid)
		if carrying() == gid then
			return true
		end
		task.wait(STEAL_GAP)
	until os.clock() > deadline
	return carrying() == gid
end

-- "The carry cleared" is not the same as "we banked it". A trap clears it too -- the
-- timeline has TempEnemyEggGid going to 0 and UseItemTrapEndTime going to a future time on
-- the same tick -- and a lost seed read as a success would teach lineBanks the wrong
-- lesson and keep it. So the trap flag is the discriminator, and it is the only one there
-- is: nothing else on the player says which of the two happened.
local function waitClear(seconds)
	local deadline = os.clock() + seconds
	repeat
		if carrying() == 0 then
			return not trapped()
		end
		task.wait()
	until os.clock() > deadline
	return false
end

-- Home, in the game's own words: while you're carrying, the tutorial arrow re-points at
-- "plant the seed", which is your plot.
local function homeCF()
	local zone = data.onlyData.zone
	local part = zone and zone.tpPart
	if part then
		return part.CFrame
	end
	local slots = data.onlyData.incubationChunk_CFrame
	return slots and slots[1]
end

-- Just past the red line of the zone we stole from, on the home side.
local function lineCF(zone)
	if not (zone and chunkZ[zone]) then
		return nil
	end
	local root = hrp()
	local src = sourceCF[zone]
	local x = root and root.Position.X or (src and src.Position.X) or 0
	local y = (src and src.Position.Y or 0) + LIFT
	return CFrame.new(x, y, chunkZ[zone] + LINE_MARGIN)
end

-- The one thing the client never does itself is bank, so it is server-side and
-- positional, and which position is the unknown this loop measures. The line is tried
-- first because it's next door; the plot is the answer that always works but costs the
-- length of the map. Once one of them has paid out we stop asking.
local function bank(zone, name)
	if lineBanks ~= false then
		local cf = lineCF(zone)
		if cf then
			step("bank " .. name .. " / line")
			say("banking " .. name .. " at the red line")
			travel(cf)
			if waitClear(BANK_WAIT) then
				if lineBanks == nil then
					lineBanks = true
					log("the red line banks -- staying with it")
				end
				return true
			end
		end
	end

	local home = homeCF()
	if not home then
		return false
	end
	step("bank " .. name .. " / plot")
	say("banking " .. name .. " at the plot")
	travel(home)
	if not waitClear(PLOT_WAIT) then
		return false
	end
	-- Only the first answer is allowed to set this. Once the line has paid out, a single
	-- miss is a trap or a race, not evidence that the line stopped working -- retiring it
	-- on one bad lap would cost the length of the map on every lap after.
	if lineBanks == nil then
		lineBanks = false
		log("the red line does not bank -- going all the way home from here on")
	end
	return true
end

local function lap()
	if not roundOn() then
		local left = GpTime and GpTime.Value or 0
		say(("waiting for the round -- %ds"):format(math.max(left, 0)))
		return false
	end
	if trapped() then
		say("trapped -- waiting it out")
		return false
	end

	-- A carry left over from a lap that lost the race, or from a manual grab. Bank it
	-- before looking for anything else; the game only lets you hold one.
	if carrying() > 0 then
		local root = hrp()
		bank(root and zoneOfZ(root.Position.Z) or 1, "the seed you're holding")
		return true
	end

	step("pick")
	local item = best()
	if not item then
		say("nothing worth taking -- wait for the round or lower Min zone")
		return false
	end

	local gid, cf, zone = item.data.gid, item.cf, zoneOf(item)
	local name = seedName(item)

	step("grab " .. name .. " / travel")
	say("going for " .. name)
	if travel(cf * CFrame.new(0, LIFT, 0)) == nil then
		return false -- no character; not the seed's fault, so no strike
	end

	step("grab " .. name .. " / press")
	local got = takeSeed(gid, cf * CFrame.new(0, LIFT, 0))
	if got == nil then
		return true -- gone from under us; go straight round rather than waiting a beat
	end
	if not got then
		strikes[gid] = (strikes[gid] or 0) + 1
		if strikes[gid] >= SEED_STRIKES then
			parked[gid] = os.clock() + RETRY_AFTER
			strikes[gid] = nil
			log(("%s refused %d times -- parked for %ds"):format(name, SEED_STRIKES, RETRY_AFTER))
		end
		say("refused: " .. name)
		return true
	end

	strikes[gid] = nil
	log("got " .. name)
	if not bank(zone, name) then
		say("lost " .. name .. " on the way back")
	end
	return true
end

local function setFarming(on)
	farming = on
	if not on then
		step("idle")
		say("stopped")
		return
	end

	farmGen += 1
	local mine = farmGen
	table.clear(parked)
	table.clear(strikes)

	task.spawn(function()
		while farming and farmGen == mine do
			if os.clock() - markAt > WATCHDOG then
				log(("stuck %.0fs at: %s"):format(os.clock() - markAt, mark))
				markAt = os.clock()
			end
			task.wait(5)
		end
	end)

	task.spawn(function()
		while farming and farmGen == mine do
			local did
			local ok, err = pcall(function()
				did = lap()
			end)
			if not ok then
				log("lap failed: " .. tostring(err))
			end
			if not did then
				task.wait(IDLE)
			else
				task.wait() -- a lap that did something goes straight round
			end
		end
		step("idle")
	end)
end

-- gui ------------------------------------------------------------------------
-- Topbar, icon, bubble, live game name and the shade all live in panel.lua, so a restyle
-- is one file and not seventeen. Fetched here rather than installed by the loader, so
-- this file still pastes and runs on its own.
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()

local Window = panel({
	game = "Steal a Seed", -- fallback until the live name lands
	folder = "StealSeed", -- unchanged: renaming it orphans configs already saved in-game
	size = UDim2.fromOffset(440, 320),
})
if not Window then
	return -- panel.lua already said why
end

local Tab = Window:Tab({ Title = "主功能", Icon = "solar:leaf-bold" })
local Farm = Tab:Section({ Title = "刷取", Icon = "solar:box-bold", Box = true, BoxBorder = true, Opened = true })

Farm:Toggle({
	Title = "自动刷取",
	Desc = "Richest seed on the map, steal it, carry it back over the red line",
	Value = false,
	Callback = setFarming, -- :Set() re-fires this, and setFarming is re-entrant
})

-- The zone names come out of PlayConfig.allEnemy rather than a list typed in here, so a
-- rename or a ninth zone is picked up without an edit. The dropdown's value is the zone
-- ID, NOT the seed's rarity: allEnemy[8] (Inferno) is rarity 7, the same as Void, so the
-- rarity ladder tops out one short and a rarity filter can neither reach Inferno nor keep
-- Void out of it. zoneOf() is the axis; this row just picks a floor on it.
local ZONES, ZONE_ID = {}, {}
for id = 1, #Config.allEnemy do
	local cfg = Config.allEnemy[id]
	local label = (cfg and cfg.name) or ("Zone " .. id)
	ZONES[id] = label
	ZONE_ID[label] = id
end

Farm:Dropdown({
	Title = "最低区域",
	Desc = "Seeds from zones below this are skipped. Read live -- raising it takes effect next lap.",
	Values = ZONES,
	Value = ZONES[1],
	Callback = function(pick)
		-- Ignore anything we don't recognise rather than assigning it: this runs on its own
		-- thread and a rebuild re-fires it with whatever the row is holding, "" included.
		local id = ZONE_ID[pick]
		if id then
			minZone = id
			say("min zone " .. pick)
		end
	end,
})

Farm:Button({
	Title = "传送回基地",
	Desc = "Drops you on your own plot -- the same spot the farm banks at",
	Callback = function()
		-- Refuses rather than blocking. The farm drives the character too, so a hop taken
		-- mid-lap is yanked back within the second and reads as a button that does nothing.
		if farming then
			say("turn Auto Farm off first -- it would teleport you straight back")
			return
		end
		local home = homeCF()
		if not home then
			say("can't find your plot -- are you assigned one yet?")
			return
		end
		say(travel(home) and "at your base" or "the server wouldn't let us move")
	end,
})

local line = Farm:Paragraph({ Title = "状态", Desc = "idle" })

-- Drains whatever a loop thread last left. A resumed thread has lost the capability the
-- hidden GUI needs, so a loop writing the row directly gets away with its first write and
-- throws on every one after a wait -- which kills the farm with the toggle still lit. The
-- engine calls Heartbeat with our own identity, so this write is the one that's allowed.
local drain
drain = RunService.Heartbeat:Connect(function()
	if pending == nil then
		return
	end
	local msg = pending
	pending = nil
	if not pcall(function()
		line:SetDesc(msg)
	end) then
		log(msg)
	end
end)

say("ready -- flip Auto Farm on during a round")

-- close ----------------------------------------------------------------------
local function stopAll()
	setFarming(false)
end

local function disconnectAll()
	pcall(function()
		drain:Disconnect()
	end)
end

Window:OnDestroy(function()
	stopAll()
	disconnectAll()
	getgenv().stealSeedStop = nil
end)

getgenv().stealSeedStop = function()
	stopAll() -- the loop exits on its own flag, so this really does stop it
	disconnectAll()
	pcall(function()
		Window:Destroy()
	end)
	getgenv().stealSeedStop = nil -- or the next paste calls a stop for a destroyed window
end
