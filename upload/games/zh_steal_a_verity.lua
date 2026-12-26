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

--[[ Steal A Verity! -- walked box stealing, place, open, pets, treadmill, upgrades (107164765081465)

     STEAL     : walks to the biggest loose box you can reach (ticked box types, in areas your Speed has
                 unlocked; size first, then the pet's income, then distance), holds Steal the real 1.6s
                 and walks back out of the stealing area, where the server banks it as a box Tool. It
                 does not go home per box: it goes home after HOME_AFTER boxes, or when nothing is left
                 to steal. Never teleports: the server kicks for hops (AutoKickConfig, 6 points / 300s).
     PLACE     : at home, banked boxes go into your pen (PlaceBox), best first, up to the box cap.
     OPEN      : opens every planted box the moment its UnboxAt passes (ManageBoxes OPEN). No movement.
     PETS      : at home, pets in your hands/backpack are placed in the pen (PlacePet), best first.
     SELL      : at home, held pets of the ticked rarities that did not fit are sold at the Sell Shop.
     TREADMILL : stands on your treadmill (~200 Speed/s at tier 3) whenever nothing else needs you.
     UPGRADE   : walks to your treadmill / pet-slot sign and buys the next level once you can afford it.
     CLAIMS    : index rewards every CLAIM_EVERY, offline cash once.

     One thread drives the character for every walking feature, so they never fight over it.

     Probed with this script's own input (zbridge, 2026-10-04):
       steal  : stop, wait InStealingArea, open the prompt's client gate, InputHoldBegin 1.75s -> CarryChanged
       bank   : leaving the stealing area turns the carry into a box Tool (BoxUid attr), CarryChanged nil
       place  : PlaceBox(groundPos) with the box Tool held, inside PetBounds -> BoxPlaced. Outside: PLACE_INSIDE_PEN
       open   : ManageBoxes("OPEN", uid) on a ready box -> UnboxPlayed, the pet lands in your hand
       pets   : PlacePet(groundPos) with the pet Tool held, inside the pen -> Tool consumed
       index  : ClaimAllIndexRewards -> IndexAllClaimed
       tread  : on in ~1.3s by walking onto the belt; walking or jumping does NOT release you, a velocity shove does
       farm   : 2 min run, noclip on: 4 banked, 1 lost, 1 refused, no anti-cheat message, no kick.
                Every box spawns 12-33 studs from its area's monster, which wakes ~0.8s after the carry and chases
                across areas until you reach the spawn (x ~130). The lane (z ~ -65) runs straight away from it.
                Losses: a far-area monster outrunning you (area4 bursts to ~133 vs walk ~92), ocean waves
                (KnockLaunch mid-hold -> ACTION_FAILED). Pets at the slot cap answer PEN_FULL.
                Lava pads (area5) launch you on the lane edge: walks steer round every tagged Lava /
                EruptionVent. A launch with noclip on fell through the floor (death): noclip pauses 3.5s.
                Every later knock pushed west = the chasing monster from behind (area3 bursts ~112,
                area5 ~154 vs walk ~100, slower carrying a big box). Lost boxes are benched; 3 in a row
                writes the area off for 5 min.
       sell   : SellPets({uid...}) after walking to the Sell Shop pad -> PETS_SOLD {Count, Amount}
       upgrade: standing by the sign, UpgradeTreadmill / UpgradeBase -> TREADMILL_UPGRADED / BASE_UPGRADED
                (from across the map: MOVE_CLOSER)
     UNPROVEN (first outcome printed to F9): offline claim, the night sweep, noclip against the server's
       Barrier check over a long run.
     Not wired: free gift (needs the group: JOIN_GROUP), FINISH_ALL and every Robux upgrade prompt, boss
       (the fight is another place; investigate it there), teleports of any kind.

     RightControl opens / closes the panel. Stop: getgenv().stealVerityStop() ]]

-- config ---------------------------------------------------------------------
local WALK_TICK = 0.1 -- MoveTo is re-issued this often; it only steers
local ARRIVE = 5 -- studs from the box before stopping to press (prompt range is 16)
local LEG_CAP = 45 -- give up a walk after this long (stuck on geometry, a fence, the treadmill)
local AREA_WAIT = 3 -- after stopping, wait this long for the server to set InStealingArea
local HOLD_PAD = 0.15 -- held past HoldDuration; the server wants at least half of it
local CARRY_WAIT = 3 -- CarryChanged must arrive inside this after the hold
local BANK_CAP = 45 -- walking back out of the area: give up after this long
local HOME_AFTER = 6 -- go home and place after this many banked boxes (the box in the panel changes it)
local BENCH = 20 -- a box we failed on is skipped this long, doubled per repeat
local NIGHT_MARGIN = 8 -- seconds: do not start a trip this close to the night sweep
local GATE_OUT = 35 -- studs past the pen edge to walk before heading for a box
local TREADMILL_AVOID = 13 -- legs are routed around your treadmill (it captures at 7, releases at 10)
local PLACE_GAP = 0.35 -- between Place calls
local PLACE_CONFIRM = 1.5
local PLACE_NEAR = 15 -- walk this close to a spot before placing on it (the server's limit is 60)
local SPOT_STEP = 7 -- studs between candidate spots in the pen
local OPEN_EVERY = 1
local OPEN_RETRY = 4 -- a box we asked to open that is still planted is asked again after this
local CLAIM_EVERY = 120
local UPGRADE_BACKOFF = 30 -- an upgrade the server did not take is not retried for this long
local TREAD_SLICE = 2 -- on the treadmill, look up for other work this often
local STATUS_EVERY = 0.5
local STALL = 3 -- a walk that has not closed STALL_STUDS in this long is stuck (a wall, water, a fence)
local STALL_STUDS = 3
local STUCK_AFTER = 30 -- the watchdog prints the step the farm is parked on after this long
local HAZARD_PAD = 5 -- extra studs kept from a lava pad's corner / a vent's hit radius
local PLAYER_AVOID = 14 -- studs kept from other players on a walk (bats and slaps knock the box off you)
local CONTEST_R = 15 -- a box with another player this close is left to them
local BANK_X = 135 -- probed: a carry turns into a banked Tool at x 120-142, entering the spawn
local OUTRUN_MARGIN = 1.2 -- the monster must need this many times your escape time to catch you. Raise to play safer
local AREA_DROPS = 3 -- this many boxes lost in a row in one area writes it off for AREA_BENCH
local AREA_BENCH = 300
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local player = Players.LocalPlayer

if getgenv and getgenv().stealVerityStop then
	getgenv().stealVerityStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[verity]", ...)
end

-- The status strip is drained from a Heartbeat; a loop thread that writes to the window throws
-- "lacking capability Plugin" after its first task.wait.
local pending, lastSaid = nil, nil
local function say(msg, quiet)
	pending = msg
	if not quiet and msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

-- breadcrumb: every slow step names itself; a separate watchdog thread reports a mark that stops moving
local mark, markAt = "start", os.clock()
local function step(m)
	mark, markAt = m, os.clock()
end

local firsts = {}
local function first(name, ...)
	if not firsts[name] then
		firsts[name] = true
		log("first " .. name .. ":", ...)
	end
end

-- game -----------------------------------------------------------------------
local Shared = ReplicatedStorage:WaitForChild("Shared", 15)
local Remotes = ReplicatedStorage:WaitForChild("Remotes", 15)
local Client = player:WaitForChild("PlayerScripts"):WaitForChild("Client", 15)
local ok, AreaConfig, BoxConfig, VerityConfig, IncomeConfig, RarityConfig, SellConfig, PetConfig, NightConfig, ProfileView =
	pcall(function()
		return require(Shared.AreaConfig),
			require(Shared.BoxConfig),
			require(Shared.VerityConfig),
			require(Shared.IncomeConfig),
			require(Shared.RarityConfig),
			require(Shared.SellConfig),
			require(Shared.PetConfig),
			require(Shared.NightConfig),
			require(Client.ProfileView)
	end)
if not (Remotes and ok) then
	warn("[verity] the game's modules did not load:", AreaConfig)
	return
end
-- only the outrun filter needs these; without them it lets everything through
local okMon, MonsterConfig, MutationConfig, Progression = pcall(function()
	return require(Shared.MonsterConfig), require(Shared.MutationConfig), require(Shared.Progression)
end)
if not okMon then
	warn("[verity] MonsterConfig did not load, the outrun filter is off:", MonsterConfig)
end
local R = {}
for _, n in
	{
		"CarryChanged",
		"ErrorMessage",
		"BoxPlaced",
		"PlaceBox",
		"PlacePet",
		"ManageBoxes",
		"UnboxPlayed",
		"SellPets",
		"UpgradeTreadmill",
		"UpgradeBase",
		"ClaimAllIndexRewards",
		"ClaimOfflineReward",
		"HitReceived",
	}
do
	R[n] = Remotes:WaitForChild(n, 10)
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

local function ticked(values)
	local set = {}
	for k, v in pairs(values) do
		if type(v) == "string" then
			set[v] = true
		elseif v then
			set[k] = true
		end
	end
	return set
end
assert(ticked({ "a" }).a and ticked({ a = true }).a and not ticked({ a = false }).a, "ticked reads both shapes")

local function prof()
	return ProfileView.Get() or {}
end

local function body()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if hum and hrp and hum.Health > 0 then
		return hum, hrp, char
	end
	return nil
end

local FLAT = Vector3.new(1, 0, 1)
local function flat(v)
	return (v * FLAT).Magnitude
end

-- distance from p to segment a-b, on the ground plane
local function segDist(p, a, b)
	p, a, b = p * FLAT, a * FLAT, b * FLAT
	local ab = b - a
	local len2 = ab:Dot(ab)
	local t = len2 > 0 and math.clamp((p - a):Dot(ab) / len2, 0, 1) or 0
	return (p - (a + ab * t)).Magnitude
end
assert(
	math.abs(segDist(Vector3.new(0, 0, 5), Vector3.new(-10, 0, 0), Vector3.new(10, 0, 0)) - 5) < 1e-6,
	"segDist mid"
)
assert(
	math.abs(segDist(Vector3.new(20, 0, 0), Vector3.new(-10, 0, 0), Vector3.new(10, 0, 0)) - 10) < 1e-6,
	"segDist end"
)

-- world ----------------------------------------------------------------------
local function myBaseName()
	local rt = workspace:FindFirstChild("BaseRuntime")
	for _, s in ipairs(rt and rt:GetChildren() or {}) do
		if s:GetAttribute("OwnerUserId") == player.UserId then
			return (s.Name:gsub("^BaseUpgradeSign_", ""))
		end
	end
	return nil
end

local function pen()
	local name = myBaseName()
	local base = name and workspace:FindFirstChild("Bases") and workspace.Bases:FindFirstChild(name)
	return base and base:FindFirstChild("PetBounds"), name
end

local function inPen(pos)
	local pb = pen()
	if not pb then
		return false
	end
	local o = pb.CFrame:PointToObjectSpace(pos)
	return math.abs(o.X) < pb.Size.X / 2 - 2 and math.abs(o.Z) < pb.Size.Z / 2 - 2
end

-- The pens open on the side that faces the areas (+X, where every area sits). ponytail: probed on
-- Base5 only; if a walk out of another base stalls, the gate needs reading from the Fence instead.
local function gates()
	local pb = pen()
	if not pb then
		return nil
	end
	local g = pb.Position + Vector3.new(pb.Size.X / 2 + 2, 0, 0)
	return g, g + Vector3.new(GATE_OUT, 0, 0)
end

local function myTreadmill()
	local _, name = pen()
	local rt = workspace:FindFirstChild("TreadmillRuntime")
	return name and rt and rt:FindFirstChild("Treadmill_" .. name)
end

local function treadmillPos()
	local tm = myTreadmill()
	local belt = tm and tm:FindFirstChild("Conveyor", true)
	return belt and belt.Position or (tm and tm:GetPivot().Position)
end

local floors
local function areaOf(pos)
	if not floors then
		floors = {}
		for _, a in ipairs(workspace.Areas:GetChildren()) do
			local id = a:GetAttribute("AreaId")
			local def = id and AreaConfig.Get(id)
			local floor = def and a:FindFirstChild(def.FloorPart, true)
			if floor and floor:IsA("BasePart") then
				floors[#floors + 1] = { id = id, req = def.RequiredSpeed or 0, f = floor }
			end
		end
	end
	for _, a in ipairs(floors) do
		local o = a.f.CFrame:PointToObjectSpace(pos)
		if math.abs(o.X) <= a.f.Size.X / 2 and math.abs(o.Z) <= a.f.Size.Z / 2 then
			return a
		end
	end
	return nil
end

-- the box's face image is the only thing on a loose box that names its type
local boxByFace = {}
for _, d in ipairs(BoxConfig.Definitions) do
	boxByFace[d.Face] = boxByFace[d.Face] or d.Id -- secret and up share one face; they rank top either way
end

local function boxIdOf(box)
	local face = box:FindFirstChild("Face", true)
	local img = face and (face:IsA("ImageLabel") and face.Image or face:IsA("Decal") and face.Texture)
	return img and boxByFace[img]
end

-- A size mutation scales the whole box: Core.Size.Y is 1.875 at 1x and N times that for "sizeN"
-- (probed: 7.5 -> size4 ... 28.1 -> size15). It is the only thing on a loose box that names its mutation.
local CORE_Y = 1.875
local function sizeOf(coreY)
	return math.max(1, math.floor(coreY / CORE_Y + 0.5))
end
assert(sizeOf(1.875) == 1 and sizeOf(7.5) == 4 and sizeOf(24.375) == 13 and sizeOf(28.125) == 15, "sizeOf")

local function rateOf(boxId, areaId, mutation)
	local ok2, r = pcall(function()
		return IncomeConfig.RateFor(VerityConfig.ForBox(boxId), areaId, mutation or "")
	end)
	return ok2 and tonumber(r) or 0
end

local function rarityOrder(rarityId)
	local r = rarityId and RarityConfig.Get(rarityId)
	return r and r.Order or 0
end

-- Hazards that launch you and drop the box (probed: every area5 carry died on one lava pad's edge).
-- Lava pads are squares (LavaConfig: knock 40 studs, reaches 6 past the edge); vents hit a 9.5 radius.
-- Both are tagged, which is what the game's own controllers read. Kept as circles.
local hazards
local function hazardList()
	if hazards then
		return hazards
	end
	hazards = {}
	for _, p in ipairs(CollectionService:GetTagged("Lava")) do
		if p:IsA("BasePart") then
			local r = math.max(p.Size.X, p.Size.Z) / 2 * math.sqrt(2) + 6 + HAZARD_PAD
			hazards[#hazards + 1] = { c = p.Position * FLAT, r = r }
		end
	end
	for _, v in ipairs(CollectionService:GetTagged("EruptionVent")) do
		local pos = v:IsA("Model") and v:GetPivot().Position or (v:IsA("BasePart") and v.Position)
		if pos then
			hazards[#hazards + 1] = { c = pos * FLAT, r = 9.5 + HAZARD_PAD }
		end
	end
	log(("%d hazards to walk around"):format(#hazards))
	return hazards
end

-- Other players are the moving half: their landmines (LandmineConfig.BLAST_RADIUS 13, knock 30) and their
-- bats/slaps (SlapConfig.DropsCarriedBox). Both are read fresh on every steer.
local function obstacles()
	local out = table.clone(hazardList())
	local lr = workspace:FindFirstChild("LandmineRuntime")
	for _, m in ipairs(lr and lr:GetChildren() or {}) do
		local p = m:IsA("Model") and m:GetPivot().Position or (m:IsA("BasePart") and m.Position)
		if p and m:GetAttribute("LandmineOwner") ~= player.UserId then
			out[#out + 1] = { c = p * FLAT, r = 13 + HAZARD_PAD }
		end
	end
	for _, pl in ipairs(Players:GetPlayers()) do
		local root = pl ~= player and pl.Character and pl.Character:FindFirstChild("HumanoidRootPart")
		if root then
			out[#out + 1] = { c = root.Position * FLAT, r = PLAYER_AVOID }
		end
	end
	return out
end

-- someone standing on a box is about to take it, or waiting to bat whoever does
local function contested(pos)
	for _, pl in ipairs(Players:GetPlayers()) do
		local root = pl ~= player and pl.Character and pl.Character:FindFirstChild("HumanoidRootPart")
		if root and flat(root.Position - pos) < CONTEST_R then
			return true
		end
	end
	return false
end

-- where to aim from `from` toward `to`: beside the first obstacle in the way, else `to` itself.
-- A target inside an obstacle's circle (a box by the lava) is let through.
local function steer(from, to, list)
	local f, t = from * FLAT, to * FLAT
	local dir = t - f
	local len = dir.Magnitude
	if len < 1 then
		return to
	end
	dir = dir / len
	local hit, along
	for _, h in ipairs(list or obstacles()) do
		local a = (h.c - f):Dot(dir)
		if a > 0 and a < len and segDist(h.c, f, t) < h.r and (t - h.c).Magnitude > h.r then
			if not along or a < along then
				hit, along = h, a
			end
		end
	end
	if not hit then
		return to
	end
	local side = (f + dir * along) - hit.c
	side = side.Magnitude > 0.1 and side.Unit or Vector3.new(-dir.Z, 0, dir.X)
	local p = hit.c + side * (hit.r + 3)
	return Vector3.new(p.X, to.Y, p.Z)
end
do
	local one = { { c = Vector3.new(0, 0, 0), r = 10 } }
	local s = steer(Vector3.new(-50, 0, 2), Vector3.new(50, 0, 2), one)
	assert(math.abs(s.X) < 1e-6 and s.Z > 10, "steer goes round on the near side")
	assert(steer(Vector3.new(-50, 0, 40), Vector3.new(50, 0, 40), one).X == 50, "steer leaves a clear line alone")
	assert(steer(Vector3.new(-50, 0, 0), Vector3.new(3, 0, 0), one).X == 3, "a target inside is let through")
end

-- the areas' middle line: the monsters sit near its edges (z ~ -5 and -118 against -65)
local function laneZ()
	local spawn = workspace.Areas:FindFirstChild("Spawn")
	return spawn and spawn:GetPivot().Position.Z or -65
end

local function nightSoon()
	local now = workspace:GetServerTimeNow()
	for k = 0, NIGHT_MARGIN do
		local okP, phase = pcall(NightConfig.PhaseAt, now + k)
		if okP and phase ~= nil and phase ~= "DAY" then
			return true
		end
	end
	return false
end

local function tools(attr)
	local out = {}
	for _, holder in ipairs({ player.Backpack, player.Character }) do
		for _, t in ipairs(holder and holder:GetChildren() or {}) do
			if t:IsA("Tool") and t:GetAttribute(attr) ~= nil then
				out[#out + 1] = t
			end
		end
	end
	return out
end

local function plantedList()
	local out = {}
	for _, x in pairs(prof().Planted or {}) do
		out[#out + 1] = x
	end
	return out
end

local function myPetCount()
	local n = 0
	for _, p in ipairs(workspace.PetRuntime:GetChildren()) do
		if p:GetAttribute("OwnerUserId") == player.UserId then
			n += 1
		end
	end
	return n
end

-- state read by the loops -----------------------------------------------------
local flags = { steal = false, place = false, pets = false, sell = false, tread = false, upgrade = false }
local boxOn, sellRarity = {}, {}
local homeAfter = HOME_AFTER
local stats = { stolen = 0, failed = 0, dropped = 0, placed = 0, opened = 0, pets = 0, sold = 0, upgrades = 0 }
local bench = setmetatable({}, { __mode = "k" }) -- box model -> { until, wait }
local areaDrops, areaBenchUntil = {}, {} -- area id -> boxes lost in a row / skipped until
local carry = nil -- the CarryChanged table while the server says we carry something
local lastErr, lastErrAt = nil, 0
local conns = {}

table.insert(
	conns,
	R.CarryChanged.OnClientEvent:Connect(function(p)
		carry = typeof(p) == "table" and p or nil
	end)
)
table.insert(
	conns,
	R.ErrorMessage.OnClientEvent:Connect(function(code)
		lastErr, lastErrAt = tostring(code), os.clock()
	end)
)
table.insert(
	conns,
	R.HitReceived.OnClientEvent:Connect(function()
		first("hit", "HitReceived while", carry and "carrying" or "empty-handed")
	end)
)

-- noclip: parts stop colliding while the farm walks (not on the treadmill, which holds you anyway).
-- Speed stays at walk speed, so the teleport/carry checks see nothing new. UNPROVEN against the
-- server's Barrier check (AutoKickConfig weight 2); the farm never targets a locked area or walks at night.
local noclip = false
local collided = {} -- part -> its CanCollide before we touched it
local carriedBox = nil -- the box we carry stays its own model in BoxRuntime, welded to us, and collides
-- probed: a knock launch with collisions off drops you through the floor into the void. Off while launched.
local noclipPausedUntil = 0
local KNOCK_PAUSE = 3.5 -- RagdollSeconds is 2-2.5 across monsters, lava and slaps
local anyWalker
local function restoreCollision()
	for part, was in pairs(collided) do
		if part.Parent then
			part.CanCollide = was
		end
	end
	table.clear(collided)
end
table.insert(
	conns,
	RunService.Stepped:Connect(function()
		if
			not (noclip and anyWalker and anyWalker())
			or player:GetAttribute("OnTreadmill")
			or os.clock() < noclipPausedUntil
		then
			if next(collided) then
				restoreCollision()
			end
			return
		end
		for _, model in ipairs({ player.Character, carriedBox and carriedBox.Parent and carriedBox or nil }) do
			for _, part in ipairs(model:GetDescendants()) do
				if part:IsA("BasePart") and part.CanCollide then
					if collided[part] == nil then
						collided[part] = true
					end
					part.CanCollide = false
				end
			end
		end
	end)
)

table.insert(
	conns,
	Remotes:WaitForChild("KnockLaunch").OnClientEvent:Connect(function()
		noclipPausedUntil = os.clock() + KNOCK_PAUSE
	end)
)

-- the server words what it did on SuccessMessage (TREADMILL_UPGRADED, PETS_SOLD, BOX_STOLEN ...)
local lastOk, lastOkAt = nil, 0
table.insert(
	conns,
	Remotes:WaitForChild("SuccessMessage").OnClientEvent:Connect(function(code)
		lastOk, lastOkAt = tostring(code), os.clock()
	end)
)

local function errSince(t)
	return lastErrAt >= t and lastErr or nil
end

local function benchBox(box)
	local b = bench[box]
	local wait = b and b.wait * 2 or BENCH
	bench[box] = { untilT = os.clock() + wait, wait = wait }
end

-- walking ----------------------------------------------------------------------
-- Walking or jumping does not get you off a treadmill; a shove does (probed: free in 0.3s).
local function leaveTreadmill()
	local t = os.clock()
	while player:GetAttribute("OnTreadmill") and os.clock() - t < 3 do
		local hum, hrp = body()
		local pb = pen()
		if not (hum and pb) then
			return
		end
		local away = flat(pb.Position - hrp.Position) > 1 and ((pb.Position - hrp.Position) * FLAT).Unit
			or Vector3.new(-1, 0, 0)
		hum.Sit = false
		hum:ChangeState(Enum.HumanoidStateType.Jumping)
		hrp.AssemblyLinearVelocity = away * 60 + Vector3.new(0, 40, 0)
		task.wait(0.3)
	end
end

-- remembers the closest we got; a walk that stops closing in is stuck, not slow
local function stallWatch()
	local best, bestAt = math.huge, os.clock()
	return function(d)
		if d < best - STALL_STUDS then
			best, bestAt = d, os.clock()
		end
		return os.clock() - bestAt > STALL
	end
end

local function walkTo(pos, within, cap, alive)
	local t = os.clock()
	local stuck, hopped = stallWatch(), false
	while os.clock() - t < cap do
		if not alive() then
			return false
		end
		local hum, hrp = body()
		if not hum then
			return false
		end
		local d = flat(hrp.Position - pos)
		if d < within then
			return true
		end
		if stuck(d) and not player:GetAttribute("OnTreadmill") then
			if hopped then
				return false
			end
			hopped, stuck = true, stallWatch()
			hum.Jump = true -- a lip or a fence post: one hop, then the next stall gives up
		end
		if player:GetAttribute("OnTreadmill") then
			leaveTreadmill()
		end
		hum:MoveTo(steer(hrp.Position, pos))
		task.wait(WALK_TICK)
	end
	return false
end

-- a leg that passes the treadmill goes round it
local function walkLeg(pos, within, cap, alive)
	local _, hrp = body()
	local tm = treadmillPos()
	if hrp and tm and segDist(tm, hrp.Position, pos) < TREADMILL_AVOID then
		local side = ((hrp.Position - tm) * FLAT)
		side = side.Magnitude > 0.1 and side.Unit or Vector3.new(0, 0, 1)
		walkTo(tm + side * TREADMILL_AVOID * 1.4, 4, 10, alive)
	end
	return walkTo(pos, within, cap, alive)
end

local function leavePen(alive)
	local _, hrp = body()
	local g1, g2 = gates()
	if hrp and g1 and (inPen(hrp.Position) or flat(hrp.Position - g1) < GATE_OUT) then
		walkLeg(g1, 4, 10, alive)
		walkLeg(g2, 4, 10, alive)
	end
end

local function goHome(alive)
	local g1, g2 = gates()
	local pb = pen()
	if not g1 then
		return false
	end
	local _, hrp = body()
	if hrp and inPen(hrp.Position) then
		return true
	end
	walkLeg(g2, 4, LEG_CAP, alive)
	walkLeg(g1, 4, 10, alive)
	return walkLeg((pb.CFrame * CFrame.new(-pb.Size.X / 4, 0, 0)).Position, 4, 10, alive)
end

-- steal ------------------------------------------------------------------------
-- The monster of the area you steal from chases you to the spawn. Model, fitted to the knocks logged
-- in the probe runs: its top speed is ChaseSpeed * 3.5 (burst) * EnragedMultiplier, and its head start is
-- its distance to the box plus AggroDelay seconds of you running. Area1 (84) never caught a ~100 walker,
-- area2 (109) rarely, area3 (134) inside 3s.
local outrunOn = true
local function catchTime(gap, burst, carrySpeed)
	if burst <= carrySpeed then
		return math.huge
	end
	return gap / (burst - carrySpeed)
end
assert(catchTime(90, 84, 100) == math.huge, "a slower monster never catches")
assert(math.abs(catchTime(90, 134, 100) - 90 / 34) < 1e-9, "catchTime")

local monsterCache = {}
local function monsterStats(areaId)
	if not okMon then
		return nil
	end
	if monsterCache[areaId] == nil then
		local def = AreaConfig.Get(areaId)
		local m = def and def.MonsterId and MonsterConfig.Get(def.MonsterId)
		monsterCache[areaId] = m
				and {
					burst = MonsterConfig.BurstSpeedFor(m.ChaseSpeed) * (m.EnragedMultiplier or 1),
					aggro = m.AggroDelay or 0,
				}
			or false
	end
	return monsterCache[areaId] or nil
end

-- can this box reach the spawn before its monster reaches us?
local function outruns(c, walkSpeed)
	local m = monsterStats(c.area)
	if not (outrunOn and m) then
		return true
	end
	local carrySpeed = walkSpeed * MutationConfig.CarryFactor(c.size >= 4 and ("size" .. c.size) or "")
	local mon = workspace.MonsterRuntime:FindFirstChild("WildMonster_" .. c.area)
	local gap = (mon and flat(mon:GetPivot().Position - c.core.Position) or 15) + carrySpeed * m.aggro
	local escape = math.abs(c.core.Position.X - BANK_X) + math.abs(c.core.Position.Z - laneZ())
	return catchTime(gap, m.burst, carrySpeed) > OUTRUN_MARGIN * escape / carrySpeed
end

local skippedLast = 0 -- boxes the outrun filter turned down on the last pick, for the status line

local function pickBox()
	local hum, hrp = body()
	if not hum then
		return nil
	end
	local speed = tonumber(prof().Speed) or 0
	-- the server's walk speed for your Speed stat: Humanoid.WalkSpeed reads 0 while a menu or the treadmill holds you
	local walkSpeed = okMon and Progression.WalkSpeedFor(speed) or math.max(hum.WalkSpeed, 16)
	-- biggest box first (asked for), then the richer pet, then the nearer one
	local best
	local skipped = 0
	for _, b in ipairs(workspace.BoxRuntime:GetChildren()) do
		local core = b:FindFirstChild("Core")
		local prompt = core and core:FindFirstChild("Steal")
		local bb = bench[b]
		if prompt and not core:GetAttribute("PromptOwnerUserId") and not (bb and os.clock() < bb.untilT) then
			local a = areaOf(core.Position)
			local id = boxIdOf(b)
			-- no monster filter: every box spawns 12-33 studs from its area's monster (probed), it guards them
			if a and a.req <= speed and id and boxOn[id] and os.clock() >= (areaBenchUntil[a.id] or 0) then
				local size = sizeOf(core.Size.Y)
				local c = {
					box = b,
					core = core,
					prompt = prompt,
					id = id,
					area = a.id,
					size = size,
					rate = rateOf(id, a.id, size >= 4 and ("size" .. size) or ""),
					dist = flat(core.Position - hrp.Position),
				}
				if not outruns(c, walkSpeed) then
					skipped += 1
				elseif outrunOn and contested(core.Position) then
					skipped += 1
				elseif
					not best
					or c.size > best.size
					or (c.size == best.size and (c.rate > best.rate or (c.rate == best.rate and c.dist < best.dist)))
				then
					best = c
				end
			end
		end
	end
	skippedLast = skipped
	return best
end

-- one trip: returns "banked", "none", "night" or a failure word
local function stealOne(alive)
	if nightSoon() then
		return "night"
	end
	local tgt = pickBox()
	if not tgt then
		return "none"
	end
	local hum = body()
	if not hum then
		return "dead"
	end
	step("steal: leave base")
	hum:UnequipTools() -- the Steal prompt needs free hands
	if player:GetAttribute("OnTreadmill") then
		leaveTreadmill()
	end
	leavePen(alive)
	say(("stealing %s x%d in %s"):format(tgt.id, tgt.size, tgt.area), true)

	-- in along the lane, then straight across to the box: never past a monster
	step("steal: lane to " .. tgt.area)
	local lz = laneZ()
	local _, hrp0 = body()
	if hrp0 and math.abs(hrp0.Position.Z - lz) > 10 then
		walkTo(Vector3.new(hrp0.Position.X, hrp0.Position.Y, lz), 6, 15, alive)
	end
	walkTo(Vector3.new(tgt.core.Position.X, tgt.core.Position.Y, lz), 6, LEG_CAP, alive)

	-- walk to it; the box can be taken under us, then pick again
	local arrived = false
	for _ = 1, 3 do
		step("steal: walk to " .. tgt.id .. " in " .. tgt.area)
		local t = os.clock()
		local stuck, hopped = stallWatch(), false
		while alive() and os.clock() - t < LEG_CAP and tgt.box.Parent and tgt.core:FindFirstChild("Steal") do
			local h, hrp = body()
			if not h then
				return "dead"
			end
			local d = flat(hrp.Position - tgt.core.Position)
			if d < ARRIVE then
				arrived = true
				break
			end
			if stuck(d) then
				if hopped then
					break
				end
				hopped, stuck = true, stallWatch()
				h.Jump = true
			end
			h:MoveTo(steer(hrp.Position, tgt.core.Position))
			task.wait(WALK_TICK)
		end
		if arrived or not alive() then
			break
		end
		if tgt.box.Parent and tgt.core:FindFirstChild("Steal") then
			benchBox(tgt.box) -- still there and we never reached it: geometry
			log(("walk gave up on %s in %s after %.0fs"):format(tgt.id, tgt.area, os.clock() - t))
		end
		tgt = pickBox()
		if not tgt then
			return "none"
		end
	end
	if not arrived then
		return alive() and "lost" or "stopped"
	end

	local h, hrp = body()
	if not h then
		return "dead"
	end
	h:MoveTo(hrp.Position) -- stand still: the server times the hold
	step("steal: wait InStealingArea at " .. tgt.id)
	local t = os.clock()
	while os.clock() - t < AREA_WAIT and player:GetAttribute("InStealingArea") ~= true do
		task.wait()
	end
	if player:GetAttribute("InStealingArea") ~= true then
		benchBox(tgt.box)
		first("not in stealing area", tgt.id, tgt.area, hrp.Position)
		return "area"
	end
	task.wait(0.15)
	local prompt = tgt.prompt
	if prompt.MaxActivationDistance <= 0 then
		prompt.MaxActivationDistance = prompt:GetAttribute("PromptSuppressedRange") or 16
	end
	local t0 = os.clock()
	step("steal: hold " .. tgt.id)
	local held = pcall(function()
		prompt:InputHoldBegin()
		task.wait(prompt.HoldDuration + HOLD_PAD)
	end)
	step("steal: release " .. tgt.id)
	pcall(function()
		prompt:InputHoldEnd() -- every exit: a leaked begin sticks the prompt held
	end)
	step("steal: wait carry " .. tgt.id)
	t = os.clock()
	while held and not carry and os.clock() - t < CARRY_WAIT do
		task.wait()
	end
	if not carry then
		benchBox(tgt.box)
		stats.failed += 1
		log(
			("steal refused: %s in %s, dist %.1f, gone=%s, err=%s, carry steals so far %d"):format(
				tgt.id,
				tgt.area,
				flat(hrp.Position - tgt.core.Position),
				tostring(tgt.box.Parent == nil),
				tostring(errSince(t0)),
				stats.stolen
			)
		)
		return "refused"
	end
	first("carry", carry.BoxId, carry.AreaId)
	carriedBox = tgt.box -- noclip it too; the director clears it when the trip ends

	-- walk back out of the stealing area; the server banks the box as a Tool there
	local before = #tools("BoxUid")
	local g1, g2 = gates()
	local out = g2 or g1
	local onLane = false
	step("steal: bank walk " .. tgt.id)
	t = os.clock()
	-- a lost box is benched, and an area that keeps taking them is written off for a while
	local function lost(why, where)
		stats.dropped += 1
		benchBox(tgt.box)
		areaDrops[tgt.area] = (areaDrops[tgt.area] or 0) + 1
		log(("box lost (%s): %s x%d in %s at %s, %d in a row here"):format(why, tgt.id, tgt.size, tgt.area, where, areaDrops[tgt.area]))
		if areaDrops[tgt.area] >= AREA_DROPS then
			areaBenchUntil[tgt.area] = os.clock() + AREA_BENCH
			areaDrops[tgt.area] = 0
			log(("skipping %s for %ds"):format(tgt.area, AREA_BENCH))
		end
		return why
	end
	while os.clock() - t < BANK_CAP and alive() do
		if not carry and #tools("BoxUid") > before then
			stats.stolen += 1
			areaDrops[tgt.area] = 0
			return "banked"
		end
		local hh, hp = body()
		if not hh then
			return lost("died", "?")
		end
		local here = ("(%.0f, %.0f)"):format(hp.Position.X, hp.Position.Z)
		if not carry and player:GetAttribute("InStealingArea") then
			return lost("knocked", here)
		end
		-- back to the lane first, then down it toward home
		onLane = onLane or math.abs(hp.Position.Z - lz) < 8
		local aim = onLane and Vector3.new(out.X, hp.Position.Y, lz) or Vector3.new(hp.Position.X, hp.Position.Y, lz)
		hh:MoveTo(steer(hp.Position, aim))
		task.wait(WALK_TICK)
	end
	if not carry and #tools("BoxUid") > before then
		stats.stolen += 1
		areaDrops[tgt.area] = 0
		return "banked"
	end
	return alive() and lost("bank timeout", "?") or "stopped"
end

-- home: place boxes, place pets, sell ---------------------------------------------
local function penSpots()
	local pb = pen()
	local out = {}
	if not pb then
		return out
	end
	local hx, hz = pb.Size.X / 2 - 5, pb.Size.Z / 2 - 5
	for x = -hx, hx, SPOT_STEP do
		for z = -hz, hz, SPOT_STEP do
			out[#out + 1] = (pb.CFrame * CFrame.new(x, 0, z)).Position
		end
	end
	return out
end

local function occupied(pos)
	for _, x in ipairs(plantedList()) do
		-- Planted X/Z are relative to the base's Origin part
		local name = myBaseName()
		local origin = name and workspace.Bases[name]:FindFirstChild("Origin")
		if origin and flat((origin.CFrame * CFrame.new(x.X, 0, x.Z)).Position - pos) < SPOT_STEP - 1 then
			return true
		end
	end
	for _, p in ipairs(workspace.PetRuntime:GetChildren()) do
		if p:GetAttribute("OwnerUserId") == player.UserId and flat(p:GetPivot().Position - pos) < SPOT_STEP - 1 then
			return true
		end
	end
	return false
end

local spotIdx = 0
local function nextSpot()
	local spots = penSpots()
	for _ = 1, #spots do
		spotIdx = spotIdx % #spots + 1
		local p = spots[spotIdx]
		if not occupied(p) then
			local _, _, char = body()
			local rp = RaycastParams.new()
			rp.FilterType = Enum.RaycastFilterType.Exclude
			rp.FilterDescendantsInstances = { char, workspace.BoxRuntime, workspace.PetRuntime }
			local hit = workspace:Raycast(p + Vector3.new(0, 10, 0), Vector3.new(0, -30, 0), rp)
			return hit and hit.Position or p
		end
	end
	return nil
end

-- equip, fire at a free spot, confirm on the Tool leaving us. Returns true, or false + the server's word
local function placeTool(tool, remote, alive)
	for _ = 1, 3 do
		if not alive() then
			return false
		end
		local spot = nextSpot()
		if not spot then
			return false, "no spot"
		end
		-- BoxConfig.MAX_PLACE_RANGE is 60 and the pen is 92 wide: probed MOVE_CLOSER from its far edge
		walkTo(spot, PLACE_NEAR, 8, alive)
		local hum = body()
		if not hum then
			return false, "dead"
		end
		pcall(hum.EquipTool, hum, tool)
		task.wait(0.2)
		local t0 = os.clock()
		remote:FireServer(spot)
		while tool.Parent and os.clock() - t0 < PLACE_CONFIRM and not errSince(t0) do
			task.wait()
		end
		task.wait(PLACE_GAP)
		if not tool.Parent then
			return true
		end
		local e = errSince(t0)
		first(remote.Name .. " refused", e, spot)
		if e ~= "PLACE_INSIDE_PEN" and e ~= nil and not e:find("SPACE") and not e:find("CLOSE") then
			return false, e -- a cap, not a bad spot: stop trying
		end
	end
	return false, "spots"
end

local function boxValue(t)
	return rateOf(t:GetAttribute("BoxId"), t:GetAttribute("AreaId") or "area1")
end

local function petValue(t)
	local ok2, v = pcall(SellConfig.ValueOfIds, t:GetAttribute("VerityId"), t:GetAttribute("AreaId"), t:GetAttribute("MutationId"))
	return ok2 and tonumber(v) or 0
end

local function sellPad()
	local shop = workspace:FindFirstChild(SellConfig.STALL_NAME)
	local pad = shop and shop:FindFirstChild(SellConfig.PAD_NAME, true)
	return pad and pad:IsA("BasePart") and pad or nil
end

-- PEN_FULL (probed: pets at the slot cap) is remembered so the farm stops walking home to hear it again
local fullUntil = { box = 0, pet = 0 }
local FULL_RECHECK = 30

local function sellable(t)
	if t:GetAttribute("Favorited") == true then
		return false
	end
	local okR, rar = pcall(VerityConfig.RarityOf, VerityConfig.Get(t:GetAttribute("VerityId")))
	rar = okR and (type(rar) == "table" and rar.Id or rar) or nil
	return rar ~= nil and sellRarity[rar] == true
end

-- returns whether anything was placed or sold
local function homePass(alive)
	local now = os.clock()
	local boxes = (flags.place and now >= fullUntil.box) and tools("BoxUid") or {}
	local pets = (flags.pets and now >= fullUntil.pet) and tools("PetUid") or {}
	local toSell = 0
	if flags.sell then
		for _, t in ipairs(tools("PetUid")) do
			toSell += sellable(t) and 1 or 0
		end
	end
	-- with free slots a sellable pet is placed first; it is only sold once the pen says full
	if #boxes == 0 and #pets == 0 and (toSell == 0 or (flags.pets and now >= fullUntil.pet)) then
		return false
	end
	say("home: placing", true)
	step("home: walk")
	if not goHome(alive) then
		first("home walk failed", "check the pen gate for your base")
		return false
	end
	local hum, hrp = body()
	if hum then
		hum:MoveTo(hrp.Position)
	end
	local did = false

	table.sort(boxes, function(a, b)
		return boxValue(a) > boxValue(b)
	end)
	local cap = BoxConfig.MAX_PLANTED or 40
	for _, t in ipairs(boxes) do
		if #plantedList() >= cap or not alive() then
			break
		end
		step("home: place box " .. tostring(t:GetAttribute("BoxId")))
		local okP, why = placeTool(t, R.PlaceBox, alive)
		if okP then
			stats.placed += 1
			did = true
		elseif why then
			if why == "PEN_FULL" then
				fullUntil.box = os.clock() + FULL_RECHECK
			end
			say("box not placed: " .. tostring(why))
			break
		end
	end

	table.sort(pets, function(a, b)
		return petValue(a) > petValue(b)
	end)
	for _, t in ipairs(pets) do
		if not alive() then
			break
		end
		step("home: place pet " .. tostring(t:GetAttribute("VerityId")))
		local okP, why = placeTool(t, R.PlacePet, alive)
		if okP then
			stats.pets += 1
			did = true
		else
			if why == "PEN_FULL" then
				fullUntil.pet = os.clock() + FULL_RECHECK
			end
			say("pet not placed: " .. tostring(why))
			break
		end
	end

	if flags.sell and alive() and not (flags.pets and os.clock() >= fullUntil.pet) then
		local uids, gain = {}, 0
		for _, t in ipairs(tools("PetUid")) do
			if sellable(t) then
				uids[#uids + 1] = t:GetAttribute("PetUid")
				gain += petValue(t)
			end
		end
		if #uids > 0 then
			local pad = sellPad()
			if pad then
				walkLeg(pad.Position, 3, LEG_CAP, alive)
			end
			local cash0, t0 = tonumber(prof().Cash) or 0, os.clock()
			step("home: sell " .. #uids)
			R.SellPets:FireServer(uids)
			task.wait(1.5)
			local got = (tonumber(prof().Cash) or 0) - cash0
			first("sell", #uids, "pets, expected ~" .. fmt(gain), "cash moved", fmt(got), "err", tostring(errSince(t0)))
			if got > 0 then
				stats.sold += #uids
				did = true
			end
		end
	end
	return did
end

-- upgrades -----------------------------------------------------------------------
local upgradeAfter = { tread = 0, base = 0 }

local function signButton(kind)
	local _, name = pen()
	if not name then
		return nil
	end
	local tag = kind == "tread" and "TreadmillUpgradeButton" or "BaseUpgradeButton"
	local owner = kind == "tread" and myTreadmill() or workspace.BaseRuntime:FindFirstChild("BaseUpgradeSign_" .. name)
	for _, b in ipairs(CollectionService:GetTagged(tag)) do
		if owner and b:IsDescendantOf(owner) then
			return b
		end
	end
	return nil
end

local function upgradePass(alive)
	local cash = tonumber(prof().Cash) or 0
	for _, kind in ipairs({ "tread", "base" }) do
		local b = signButton(kind)
		local price = b and b:GetAttribute("UpgradePrice")
		if b and type(price) == "number" and cash >= price and os.clock() >= upgradeAfter[kind] and alive() then
			local part = b:FindFirstAncestorWhichIsA("BasePart")
			local tm = treadmillPos()
			if part then
				-- stand by the sign on the side away from the treadmill, or it captures you
				local away = tm and ((part.Position - tm) * FLAT) or Vector3.new(0, 0, 1)
				away = away.Magnitude > 0.1 and away.Unit or Vector3.new(0, 0, 1)
				walkLeg(part.Position + away * 5, 3, LEG_CAP, alive)
			end
			local t0 = os.clock()
			local remote = kind == "tread" and R.UpgradeTreadmill or R.UpgradeBase
			step("upgrade " .. kind)
			remote:FireServer()
			local tt = os.clock()
			-- probed: the server answers TREADMILL_UPGRADED / BASE_UPGRADED; the treadmill sign is rebuilt
			-- with the model, so the old button's price never changes and is no confirm
			local want = kind == "tread" and "TREADMILL_UPGRADED" or "BASE_UPGRADED"
			while not (lastOkAt >= t0 and lastOk == want) and not errSince(t0) and os.clock() - tt < 2 do
				task.wait(0.1)
			end
			local took = lastOkAt >= t0 and lastOk == want
			first("upgrade " .. kind, took and "bought" or "refused", fmt(price), "err", tostring(errSince(t0)))
			if took then
				stats.upgrades += 1
				say(("upgraded %s for %s"):format(kind == "tread" and "treadmill" or "pet slots", fmt(price)))
			else
				upgradeAfter[kind] = os.clock() + UPGRADE_BACKOFF
			end
			return true
		end
	end
	return false
end

-- treadmill ----------------------------------------------------------------------
local function treadPass(alive, wanted)
	local spot = treadmillPos()
	if not spot then
		first("no treadmill", "TreadmillRuntime has no Treadmill_<base>")
		return false
	end
	if not player:GetAttribute("OnTreadmill") then
		say("walking to the treadmill", true)
		step("treadmill: walk on")
		local t = os.clock()
		while alive() and os.clock() - t < 10 and not player:GetAttribute("OnTreadmill") do
			local hum = body()
			if not hum then
				return false
			end
			hum:MoveTo(spot)
			task.wait(WALK_TICK)
		end
	end
	local s0, t0 = tonumber(prof().Speed) or 0, os.clock()
	while alive() and player:GetAttribute("OnTreadmill") and not wanted() do
		step("treadmill: running") -- a legit long stay, not a stall
		say(("treadmill: +%s Speed/s"):format(fmt(((tonumber(prof().Speed) or 0) - s0) / math.max(os.clock() - t0, 1))), true)
		task.wait(TREAD_SLICE)
	end
	return true
end

-- director: the one thread that drives the character ----------------------------------
local genDir = 0

function anyWalker() -- forward-declared above for the noclip step
	return flags.steal or flags.place or flags.pets or flags.sell or flags.tread or flags.upgrade
end

local function director(mine)
	local alive = function()
		return genDir == mine and anyWalker()
	end
	local banked, lastNone = 0, 0
	-- something other than the treadmill could use the character now
	local function wanted()
		if flags.steal and #tools("BoxUid") < homeAfter and os.clock() - lastNone > 5 and not nightSoon() and pickBox() then
			return true
		end
		if flags.upgrade then
			local cash = tonumber(prof().Cash) or 0
			for _, kind in ipairs({ "tread", "base" }) do
				local b = signButton(kind)
				local price = b and b:GetAttribute("UpgradePrice")
				if type(price) == "number" and cash >= price and os.clock() >= upgradeAfter[kind] then
					return true
				end
			end
		end
		return false
	end
	while alive() do
		local good, err = pcall(function()
			step("director: pass")
			local did = false
			banked = #tools("BoxUid")
			if flags.steal and banked < homeAfter then
				local r = stealOne(function()
					return alive() and flags.steal
				end)
				carriedBox = nil
				if r == "banked" then
					say(("banked %d (%d stolen)"):format(#tools("BoxUid"), stats.stolen), true)
					did = true
				elseif r == "none" or r == "night" then
					lastNone = os.clock()
					say(
						r == "night" and "waiting out the night sweep"
							or ("no box worth stealing in reach (%d you can't outrun or contested)"):format(skippedLast),
						true
					)
				else
					did = true
				end
			end
			if not did or #tools("BoxUid") >= homeAfter or not flags.steal then
				if homePass(alive) then
					did = true
				end
			end
			if flags.upgrade and upgradePass(alive) then
				did = true
			end
			if not did and flags.tread then
				did = treadPass(alive, wanted)
			end
			if not did then
				if player:GetAttribute("OnTreadmill") and not flags.tread then
					leaveTreadmill()
				end
				task.wait(1)
			end
		end)
		if not good then
			warn("[verity] pass failed:", err)
			task.wait(1)
		end
	end
	if genDir == mine then
		local hum, hrp = body()
		if hum then
			hum:MoveTo(hrp.Position)
		end
	end
end

-- separate thread: a farm thread parked in a yield cannot report itself
local genDog = 0
local function watchdog(mine)
	local told = nil
	while genDog == mine do
		task.wait(5)
		if anyWalker() and os.clock() - markAt > STUCK_AFTER and told ~= markAt then
			told = markAt
			warn(("[verity] stuck %ds at: %s"):format(os.clock() - markAt, mark))
		end
	end
end
genDog += 1
task.spawn(watchdog, genDog)

local function setFlag(name, on)
	local was = anyWalker()
	flags[name] = on
	if anyWalker() and not was then
		genDir += 1
		task.spawn(director, genDir)
	elseif not anyWalker() then
		genDir += 1
	end
end

-- open (no movement) -----------------------------------------------------------------
local genOpen = 0
local asked = {}
table.insert(
	conns,
	R.UnboxPlayed.OnClientEvent:Connect(function(_, verityId, areaId, who)
		if who == player then
			stats.opened += 1
			first("unbox", verityId, areaId)
		end
	end)
)

local function openLoop(mine)
	while genOpen == mine do
		pcall(function()
			local now = workspace:GetServerTimeNow()
			for _, x in ipairs(plantedList()) do
				if type(x.UnboxAt) == "number" and x.UnboxAt <= now and os.clock() - (asked[x.Uid] or -99) > OPEN_RETRY then
					asked[x.Uid] = os.clock()
					R.ManageBoxes:FireServer("OPEN", x.Uid)
					task.wait(0.2)
				end
			end
		end)
		task.wait(OPEN_EVERY)
	end
end

local function setOpen(on)
	genOpen += 1
	if on then
		task.spawn(openLoop, genOpen)
	end
end

-- claims ---------------------------------------------------------------------------
local genClaim = 0
local function claimLoop(mine)
	local cash0 = tonumber(prof().Cash) or 0
	pcall(function()
		R.ClaimOfflineReward:FireServer()
	end)
	task.delay(2, function()
		first("offline claim", "cash moved", fmt((tonumber(prof().Cash) or 0) - cash0), "(income counts too)")
	end)
	while genClaim == mine do
		pcall(function()
			R.ClaimAllIndexRewards:FireServer()
		end)
		task.wait(CLAIM_EVERY)
	end
end

local function setClaims(on)
	genClaim += 1
	if on then
		task.spawn(claimLoop, genClaim)
	end
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Steal A Verity!", statusBar = true })
if not Window then
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "package")
local Steal = Tab:AddLeftGroupbox("Steal", "package")
local Home = Tab:AddRightGroupbox("Base", "house")
local Grow = Tab:AddRightGroupbox("Grow", "trending-up")

local boxValues, boxByLabel, boxDefault = {}, {}, {}
local defs = table.clone(BoxConfig.Definitions)
table.sort(defs, function(a, b)
	return rarityOrder(a.RarityId) < rarityOrder(b.RarityId)
end)
for _, d in ipairs(defs) do
	local label = ("%s (%s)"):format(d.DisplayName or d.Id, d.RarityId or "?")
	boxValues[#boxValues + 1] = label
	boxByLabel[label] = d.Id
	boxDefault[#boxDefault + 1] = label
	boxOn[d.Id] = true -- Default does not fire the callback, so arm by hand
end

local rarityValues = {}
for _, r in ipairs(RarityConfig.Definitions) do
	rarityValues[#rarityValues + 1] = r.Id
end

Steal:AddToggle("Steal", {
	Text = "自动偷取（步行）",
	Tooltip = "走到能到达的最佳箱子，按住偷取，走回区域外存入。下方次数后回家放置。从不传送",
	Default = false,
	Callback = function(s)
		setFlag("steal", s)
	end,
})
Steal:AddToggle("Outrun", {
	Text = "只拿我能跑过的箱子",
	Tooltip = "跳过区域怪物会在你出生前抓到你的箱子（以其爆发速度对比你带箱速度），以及其他玩家守着的箱子。与最大优先冲突时优先本项",
	Default = true, -- outrunOn starts true: Default does not fire the callback
	Callback = function(s)
		outrunOn = s
	end,
})
Steal:AddToggle("Noclip", {
	Text = "行走时穿墙",
	Tooltip = "墙和道具不再阻挡刷取行走。速度保持正常，所以反传送检查看不出；服务器屏障检查未测试",
	Default = false,
	Callback = function(s)
		noclip = s
	end,
})
Steal:AddDropdown("Boxes", {
	Text = "要偷的箱子",
	Tooltip = "只走向这些类型。从盒子表面辨认；秘密及以上共享一个面，都算最高选择",
	Values = boxValues,
	Default = boxDefault,
	Multi = true,
	Callback = function(picked)
		table.clear(boxOn)
		for label in pairs(ticked(picked)) do
			local id = boxByLabel[label]
			if id then
				boxOn[id] = true
			end
		end
	end,
})
Steal:AddInput("HomeAfter", {
	Text = "N 个箱子后回家",
	Tooltip = "已存箱子会留在背包（最多 200）。越高 = 回家次数越少，但放置越晚",
	Default = tostring(HOME_AFTER),
	Numeric = true,
	Finished = true,
	Callback = function(v)
		local n = tonumber(v)
		homeAfter = (n and n >= 1) and math.floor(n) or HOME_AFTER
	end,
})

Home:AddToggle("Place", {
	Text = "自动放置箱子",
	Tooltip = "回家后，已存箱子会放入围栏，最佳优先",
	Default = false,
	Callback = function(s)
		setFlag("place", s)
	end,
})
Home:AddToggle("Open", {
	Text = "自动开箱",
	Tooltip = "计时结束就打开每个已种植箱子。不会移动你",
	Default = false,
	Callback = setOpen,
})
Home:AddToggle("Pets", {
	Text = "自动放置宠物",
	Tooltip = "回家后，背包宠物会放入围栏，最佳优先，直到槽位满",
	Default = false,
	Callback = function(s)
		setFlag("pets", s)
	end,
})
Home:AddToggle("Sell", {
	Text = "自动出售宠物",
	Tooltip = "回家后，已勾选稀有度的持有宠物中放不进围栏的会在出售店出售。收藏宠物永不卖",
	Default = false,
	Callback = function(s)
		setFlag("sell", s)
	end,
})
Home:AddDropdown("SellRarity", {
	Text = "要出售的稀有度",
	Tooltip = "开始时未勾选",
	Values = rarityValues,
	Default = {},
	Multi = true,
	Callback = function(picked)
		table.clear(sellRarity)
		for id in pairs(ticked(picked)) do
			sellRarity[id] = true
		end
	end,
})

Grow:AddToggle("Treadmill", {
	Text = "自动跑步机",
	Tooltip = "没有其他任务时站在跑步机上。速度解锁更远区域",
	Default = false,
	Callback = function(s)
		setFlag("tread", s)
	end,
})
Grow:AddToggle("Upgrade", {
	Text = "自动升级",
	Tooltip = "能支付时走到你的跑步机/宠物槽标志并购买下一级。绝不触碰 Robux 按钮",
	Default = false,
	Callback = function(s)
		setFlag("upgrade", s)
	end,
})
Grow:AddToggle("Claims", {
	Text = "自动领取",
	Tooltip = "每 2 分钟领取图鉴奖励，离线现金一次。免费礼物需要群组，保持不动",
	Default = false,
	Callback = setClaims,
})

local note = "idle"
local nextStrip = 0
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
		nextStrip = now + STATUS_EVERY
		local p = prof()
		Window:SetStatus({
			{ "Cash", fmt(p.Cash) },
			{ "Speed", fmt(p.Speed) },
			{ "Stolen", stats.stolen .. (stats.failed + stats.dropped > 0 and (" (" .. stats.failed .. " refused, " .. stats.dropped .. " lost)") or "") },
			{ "Bank", #tools("BoxUid") },
			{ "Planted", #plantedList() },
			{ "Pets", myPetCount() .. "/" .. tostring(select(2, pcall(PetConfig.SlotsFor, p.ExtraPetSlots))) },
			{ "Now", note },
		})
	end)
)

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("StealAVerity", {})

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
	for k in pairs(flags) do
		flags[k] = false
	end
	genDir += 1
	genDog += 1
	noclip = false
	carriedBox = nil
	setOpen(false)
	setClaims(false)
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
	restoreCollision()
end

Library:OnUnload(function()
	stopAll()
	getgenv().stealVerityStop = nil
end)

getgenv().stealVerityStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().stealVerityStop = nil
end
