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

--[[ Steal an Animal (123822115505881) -- grab base animals and run them home

     STEAL     : sweep workspace.EntitiesFolder, take the richest animal whose
                 BaseNumber you own, carry it to your plot, repeat. The grab is a
                 plain ProximityPrompt -- no client script binds it, so the server
                 owns Triggered and fireproximityprompt IS the whole action.
     NO GUARDS : the base defenders are CLIENT-side clones -- FollowerHandler.lua
                 does `defender.Parent = workspace` locally, and it is the CLIENT
                 that fires DropEntity when one catches you. Delete them and a
                 carry can never be taken off you. Turn this on before STEAL.
     BUY BASES : "You don't own this base" is a SERVER check against the entity's
                 BaseNumber attribute. There is no client bypass -- the only fix is
                 owning it, so this walks 1..N through TryPurchaseBase.
     RANCH     : the other steal, off other players' ranches. Separate mechanic.
     CASH      : touches each animal on your plot. Nothing here calls a remote that
                 the server answers with a Robux prompt -- see the note by collectCash.

     Executor only (the UI is WindUI over HttpGet). Stop: getgenv().stealAnimalStop()

     Untested against a live server -- everything here was read out of the
     123822115505881 dump, not off a spy log. If a toggle does nothing, check F9. ]]

-- config ---------------------------------------------------------------------
local SETTLE = 0.25 -- floor on the post-teleport wait; the real wait is ping-derived below
local GRAB_TIMEOUT = 3.0 -- give up on a prompt that never sets Carrying (someone beat you to it)
local CARRY_TIMEOUT = 8.0 -- sitting on your own plot this long without a PlacedEntity = stuck, re-teleport
local STEAL_WAIT = 0.3 -- between carries. The round trip already paces this; this is just breathing room
local RANCH_WAIT = 0.6 -- between ranch steals. Server rate-limits StealStand; raise if it returns false
local PLACE_WAIT = 0.4 -- between placements
local PLACE_TIMEOUT = 4.0 -- how long to wait for the server to take a placed animal
local CASH_WAIT = 1.0 -- between collect sweeps. One sweep touches every animal on your plot
local GUARD_WAIT = 0.5 -- how often to sweep workspace for respawned defenders
local BASE_WAIT = 3.0 -- spends cash, so slow. One pass = one attempt at every base
local MIN_MPS = 0 -- ignore animals earning less than this per second. 0 = take everything

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local Stats = game:GetService("Stats")
local player = Players.LocalPlayer

if getgenv and getgenv().stealAnimalStop then
	getgenv().stealAnimalStop() -- re-running must not stack a second panel or a second set of loops
end

-- The game keeps every remote in one table, so there is no path-guessing to do here.
local RemoteBank = require(ReplicatedStorage:WaitForChild("RemoteBank"))
local Entities = require(ReplicatedStorage.DataModules.Entities)
local Bases = require(ReplicatedStorage.DataModules.Bases)
-- Which bases you own, live. FollowerHandler reads the same key to decide whether
-- to draw a PurchaseZone, so it is the client's own copy of the server's answer.
local DataService = require(ReplicatedStorage.Utilities.DataService)
-- GetValueFromId does the whole valuation: species x mutation x upgradeLevel x
-- rebirth x index bonus. Reimplementing that would be four modules of arithmetic
-- that goes stale on the next balance patch.
local SharedFunctions = require(ReplicatedStorage.DataModules.SharedFunctions)
local GlobalConfiguration = require(ReplicatedStorage.DataModules.GlobalConfiguration)

local running = true -- flipped by Close; every loop watches it

local function send(remote, method, ...)
	-- The server rejecting a steal (too far, no product, cooldown) is the normal
	-- case in a farm loop, not a reason to kill the thread.
	local ok, res = pcall(remote[method], remote, ...)
	if not ok then
		warn("[StealAnimal]", res)
		return false
	end
	return res ~= false
end

-- world ----------------------------------------------------------------------
-- Ranch animals are found by tag, never by path: RanchPickupPrompts.lua watches
-- CollectionService "RanchEntity" and the three attributes below are the entire
-- contract it uses. Survives any workspace reshuffle.
local function rank(entityName)
	local e = Entities[entityName]
	return e and e.MoneyPerSecond or 0
end
assert(rank("Chicken") == 50, "Entities.Chicken.MoneyPerSecond moved")
assert(rank("not a real animal") == 0, "unknown names must sort last, not error")

local ping = Stats.Network.ServerStatsItem["Data Ping"]

-- After a teleport the server has not seen you move yet, and a steal fired in that
-- window is judged from your OLD position. Wait a round trip, then wait out any
-- streaming pause. This is why a steal "silently doesn't take".
local function tpTo(cf)
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then
		return false
	end
	hrp.CFrame = cf
	task.wait(math.max(SETTLE, (ping:GetValue() * 4) / 1000))
	while running and player.GameplayPaused do
		task.wait(0.1)
	end
	return true
end

-- Base animals live flat in workspace.EntitiesFolder, one Model per animal named
-- after its species ("Giraffe"), with the prompt buried on whatever the rig calls
-- its root MeshPart (A_20, A_35, ...). Never name that part -- it differs per
-- species. BaseNumber is the only attribute that matters: it is what the server
-- checks before it lets you have the animal.
local entitiesFolder = workspace:WaitForChild("EntitiesFolder")

local function ownedBases()
	local ok, list = pcall(function()
		return DataService.client:get("bases")
	end)
	return ok and list or {}
end

local function baseTargets()
	local owned = ownedBases()
	local out = {}
	for _, m in ipairs(entitiesFolder:GetChildren()) do
		local n = m:GetAttribute("BaseNumber")
		-- Skipping unowned bases client-side is not a bypass, it is politeness:
		-- firing those prompts just earns you "You don't own this base" 88 times
		-- a sweep and buries anything useful in the console.
		if typeof(n) == "number" and table.find(owned, n) then
			local mps = rank(m.Name)
			local prompt = m:FindFirstChildWhichIsA("ProximityPrompt", true)
			if prompt and mps >= MIN_MPS then
				table.insert(out, { model = m, prompt = prompt, mps = mps })
			end
		end
	end
	table.sort(out, function(a, b)
		return a.mps > b.mps -- richest first; the cheap ones respawn either way
	end)
	return out
end

-- Grab, then run it home. Both halves confirm against the world rather than a
-- return value: Carrying goes to the base number on a successful grab and back to
-- nil when the server accepts the animal onto your plot (the same moment it fires
-- PlacedEntity). Watching the attribute means one check covers both events.
local function carryHome(plot)
	local deadline = os.clock() + CARRY_TIMEOUT
	while running and player:GetAttribute("Carrying") do
		if os.clock() > deadline then
			return false -- re-teleport rather than stand there; usually a streaming stall
		end
		tpTo(plot:GetPivot())
		task.wait(0.2)
	end
	return true
end

local function grabOne(t, plot)
	local part = t.prompt.Parent
	if not part or not part:IsA("BasePart") or not part.Parent then
		return false -- streamed out between the scan and now
	end
	if not tpTo(part.CFrame) then
		return false
	end
	local deadline = os.clock() + GRAB_TIMEOUT
	repeat
		pcall(fireproximityprompt, t.prompt)
		task.wait()
	until not running
		or player:GetAttribute("Carrying")
		or t.model.Parent ~= entitiesFolder
		or os.clock() > deadline
	if not player:GetAttribute("Carrying") then
		return false
	end
	return carryHome(plot)
end

local function baseLoop(alive)
	local plot = RemoteBank.GetPlot:InvokeServer()
	if not plot then
		warn("[StealAnimal] GetPlot returned nothing - no plot to carry to")
		return
	end
	-- A carry left over from a previous run blocks the first grab.
	if player:GetAttribute("Carrying") then
		carryHome(plot)
	end
	while alive() and running do
		local list = baseTargets()
		if #list == 0 then
			task.wait(1) -- everything taken, or you own no bases yet
		end
		for _, t in ipairs(list) do
			if not (alive() and running) then
				break
			end
			grabOne(t, plot)
			task.wait(STEAL_WAIT)
		end
		task.wait(0.1)
	end
end

local function ranchTargets()
	local out = {}
	for _, m in ipairs(CollectionService:GetTagged("RanchEntity")) do
		local owner = m:GetAttribute("RanchOwnerUserId")
		local slot = m:GetAttribute("RanchSlotNumber")
		-- typeof checks mirror the game's own -- these attributes are nil for a
		-- beat while an animal is being placed.
		if typeof(owner) == "number" and typeof(slot) == "number" and owner ~= player.UserId then
			local victim = Players:GetPlayerByUserId(owner)
			local mps = rank(m:GetAttribute("EntityName") or m.Name)
			if victim and mps >= MIN_MPS then
				table.insert(out, { model = m, victim = victim, slot = slot, mps = mps })
			end
		end
	end
	table.sort(out, function(a, b)
		return a.mps > b.mps -- richest first, so a rate-limit costs you the cheap ones
	end)
	return out
end

-- farm -----------------------------------------------------------------------
local function ranchSteal(t)
	local part = t.model.PrimaryPart or t.model:FindFirstChildWhichIsA("BasePart", true)
	if not part or not part.Parent then
		return false -- streamed out between the scan and now
	end
	if not tpTo(part.CFrame) then
		return false
	end
	-- StealStand is a RemoteFunction returning a boolean. The client's own
	-- ProximityPrompt is gated on a paid dev product (DevProducts.GetStealProductId),
	-- but that gate only decides whether the PROMPT is drawn -- calling the remote
	-- skips it. Whether the server re-checks the product is the open question; a
	-- steady stream of `false` here is the answer being no.
	return send(RemoteBank.StealStand, "InvokeServer", t.victim, t.slot)
end

local function ranchLoop(alive)
	while alive() and running do
		local list = ranchTargets()
		if #list == 0 then
			task.wait(1) -- nothing in the server right now; don't spin
		end
		for _, t in ipairs(list) do
			if not (alive() and running) then
				break
			end
			ranchSteal(t)
			task.wait(RANCH_WAIT)
		end
		task.wait(0.1)
	end
end

-- place ----------------------------------------------------------------------
-- Placing an animal fires NO remote -- a spy hook over FireServer/InvokeServer logs
-- nothing during a manual place. It is native Tool.Activated replication, which the
-- engine drives from real input. Tool:Activate() from a script fires Activated on
-- the CLIENT only and never reaches the server, so a click has to be synthesised.
-- ponytail: also used by the anti-afk nudge below, which is why it lives up here.
local hasVU, vu = pcall(game.GetService, game, "VirtualUser")

local function clickOnce()
	if not hasVU then
		return false
	end
	local cf = workspace.CurrentCamera and workspace.CurrentCamera.CFrame or CFrame.new()
	-- ponytail: (0,0) is top-left. If the WindUI panel ever sits there it will eat
	-- the click -- move the coordinate rather than hiding the window.
	return pcall(function()
		vu:CaptureController()
		vu:Button1Down(Vector2.new(0, 0), cf)
		task.wait(0.05)
		vu:Button1Up(Vector2.new(0, 0), cf)
	end)
end

-- Inventory animals are Tools tagged "Entity" carrying an Id attribute; the hotbar
-- is just the Tool sitting in Character instead of Backpack, so both are scanned.
-- Tool.Name is display text ("Diamond Hampster") -- never key off it. The Id is what
-- the game's own inventory table is keyed by.
local function inventoryTools()
	local out = {}
	for _, src in ipairs({ player.Backpack, player.Character }) do
		if src then
			for _, tool in ipairs(src:GetChildren()) do
				if tool:IsA("Tool") and tool:HasTag("Entity") then
					local id = tool:GetAttribute("Id")
					if id then
						local ok, value = pcall(SharedFunctions.GetValueFromId, id)
						table.insert(out, { tool = tool, value = (ok and value) or 0 })
					end
				end
			end
		end
	end
	table.sort(out, function(a, b)
		return a.value > b.value
	end)
	return out
end

local function ranchFull(plot)
	local folder = plot:FindFirstChild("RanchEntities")
	if not folder then
		return false -- can't see the folder, so don't refuse to place
	end
	local limits = GlobalConfiguration.RanchAnimalLimits
	local level = math.clamp(DataService.client:get("ranchLevel") or GlobalConfiguration.StarterRanchLevel or 1, 1, #limits)
	return #folder:GetChildren() >= (limits[level] or limits[#limits])
end

-- Equip, click, wait for the tool to leave your inventory -- that last part is the
-- server confirming, the same way every other confirm in this file works.
-- Tool:Activate() is kept only as the degraded path for a client with no
-- VirtualUser; on its own it does not replicate.
local function placeOne(entry, plot)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum or not entry.tool.Parent then
		return false
	end
	tpTo(plot:GetPivot()) -- placing anywhere but your own plot is not a thing
	hum:EquipTool(entry.tool)
	task.wait(0.2) -- the server has to see the equip before the click means anything
	if not clickOnce() then
		pcall(function()
			entry.tool:Activate()
		end)
	end
	local deadline = os.clock() + PLACE_TIMEOUT
	repeat
		task.wait(0.1)
	until not entry.tool.Parent or os.clock() > deadline
	return entry.tool.Parent == nil
end

local function placeLoop(alive)
	local plot = RemoteBank.GetPlot:InvokeServer()
	if not plot then
		warn("[StealAnimal] GetPlot returned nothing - nowhere to place")
		return
	end
	while alive() and running do
		if ranchFull(plot) then
			task.wait(2) -- nothing to do until you sell or a steal takes one off you
		else
			local list = inventoryTools()
			if #list == 0 then
				task.wait(1)
			end
			for _, entry in ipairs(list) do
				if not (alive() and running) or ranchFull(plot) then
					break
				end
				if not placeOne(entry, plot) then
					-- One failure is a streaming hiccup; every animal failing means
					-- Activate is the wrong channel. Say so once per sweep, not once
					-- per animal.
					warn("[StealAnimal] place did not take:", entry.tool.Name)
					break
				end
				task.wait(PLACE_WAIT)
			end
		end
		task.wait(0.2)
	end
end

-- CollectAllCash is NOT free: it is the "Collect All Button (PERMANENT)" dev product
-- (4 Robux). GuiController.lua binds the button straight to the remote with no
-- ownership check of its own, so the server answers an un-owned invoke by opening a
-- purchase prompt -- and on a loop it reopens it forever. Don't call it.
--
-- Every ranch animal carries its own TouchTransmitter instead, so touching them one
-- at a time is the same cash for nothing. CashBillboard is the marker to scan for:
-- the folder name (RanchEntities) is a detail of the plot template, the billboard is
-- the thing that means "this animal is holding money".
local function collectCash(plot)
	local char = player.Character
	local head = char and char:FindFirstChild("Head")
	if not head then
		return
	end
	for _, d in ipairs(plot:GetDescendants()) do
		if d:IsA("BasePart") and d:FindFirstChild("CashBillboard") then
			-- 0 = touch begin, 1 = touch end. Both halves, or the server never sees
			-- a completed touch.
			pcall(firetouchinterest, head, d, 0)
			task.wait()
			pcall(firetouchinterest, head, d, 1)
		end
	end
end

-- The chase is a lie: FollowerHandler clones BaseDefender locally and FollowerClass
-- fires DropEntity from the CLIENT when the guard closes on you. Destroying the
-- model ends that thread (`while model.Parent and Humanoid.Parent do`) so nothing
-- is ever left to report you as caught.
local function guardLoop(alive)
	while alive() and running do
		for _, m in ipairs(workspace:GetChildren()) do
			if m:GetAttribute("IsBaseDefender") then
				pcall(game.Destroy, m)
			end
		end
		task.wait(GUARD_WAIT)
	end
end

-- gui ------------------------------------------------------------------------
-- Topbar, icon, bubble, live game name and the shade all live in panel.lua, so a
-- restyle is one file and not sixteen. Fetched here rather than installed by the loader,
-- so this file still pastes and runs on its own.
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()

local Window, WindUI = panel({
	game = "Steal an Animal", -- fallback until the live name lands
	folder = "StealAnimal", -- unchanged: renaming it orphans configs already saved in-game
	size = UDim2.fromOffset(520, 400),
})
if not Window then
	return -- panel.lua already said why
end

local Tab = Window:Tab({ Title = "主功能", Icon = "solar:home-2-bold" })

local Steal = Tab:Section({
	Title = "偷取",
	Desc = "Takes animals off other players' ranches",
	Icon = "solar:hand-money-bold",
	Box = true,
	BoxBorder = true,
	Opened = true,
})
local Money = Tab:Section({
	Title = "金钱",
	Icon = "solar:wallet-bold",
	Box = true,
	BoxBorder = true,
	Opened = true,
})
local Advanced = Tab:Section({
	Title = "高级",
	Desc = "Spends cash or wipes progress",
	Icon = "solar:settings-bold",
	Box = true,
	BoxBorder = true,
	Opened = false,
})

-- Every toggle owns one generation counter. Off-then-on inside a single task.wait
-- would otherwise leave the sleeping thread alive next to the new one, farming at
-- double rate; `alive()` closes over the generation this thread was born with.
local function loopToggle(section, opts, body)
	local gen, on = 0, false
	section:Toggle({
		Title = opts.title,
		Desc = opts.desc,
		Value = false,
		Callback = function(state)
			gen += 1
			on = state
			if not state then
				return -- the old thread's alive() is already false
			end
			local mine = gen
			task.spawn(body, function()
				return on and gen == mine
			end)
		end,
	})
end

-- Guards first in the list because turning it on second means the carries you have
-- already started were the ones a defender could still take off you.
loopToggle(Steal, { title = "Kill Base Guards", desc = "Client-side NPCs; you can never be caught" }, guardLoop)
loopToggle(Steal, { title = "Steal from Bases", desc = "EntitiesFolder -> your plot, richest first" }, baseLoop)
loopToggle(Steal, { title = "Steal from Ranches", desc = "Other players' animals. Different mechanic" }, ranchLoop)

loopToggle(
	Steal,
	{ title = "Place Best Animals", desc = "Backpack + hotbar -> ranch, highest value first" },
	placeLoop
)

Steal:Input({
	Title = "最低 $/秒",
	Desc = "Skip animals earning less than this",
	Value = tostring(MIN_MPS),
	Placeholder = "0",
	Callback = function(v)
		MIN_MPS = tonumber(v) or 0
	end,
})

loopToggle(Money, { title = "Collect Cash", desc = "Touches each animal. Free; the Collect All button is 4 Robux" }, function(alive)
	local plot = RemoteBank.GetPlot:InvokeServer()
	if not plot then
		warn("[StealAnimal] GetPlot returned nothing - nothing to collect from")
		return
	end
	while alive() and running do
		-- ponytail: no teleport home first. It would fight the steal loop, which is
		-- teleporting constantly; the deposit trip already puts you on the plot
		-- often enough. If the server distance-checks the touch, that trip is when
		-- this lands.
		collectCash(plot)
		task.wait(CASH_WAIT)
	end
end)

loopToggle(Money, { title = "Upgrade Ranch", desc = "Buys a stand slot whenever you can afford one" }, function(alive)
	while alive() and running do
		send(RemoteBank.PurchaseUpgrade, "FireServer", "StandUpgrade")
		task.wait(BASE_WAIT)
	end
end)

-- One-shot, never looped: ClaimOfflineCash takes a "doubled" flag that maps to a
-- Robux product, so it is passed false. PurchaseOfflineDouble and CollectAllCash are
-- deliberately absent -- both open a purchase prompt when you don't own them.
Money:Button({
	Title = "领取离线+每日",
	Callback = function()
		send(RemoteBank.ClaimOfflineCash, "InvokeServer", false)
		send(RemoteBank.ClaimDailyReward, "InvokeServer")
	end,
})

-- This is the "You don't own this base" fix. The check lives on the server, so the
-- only way past it is to actually buy the base. Firing every id on a loop means the
-- next one is bought the moment you can afford it -- no walking into PurchaseZone.
loopToggle(Advanced, { title = "Buy All Bases", desc = "Fires TryPurchaseBase 1.." .. #Bases .. " on a loop" }, function(alive)
	while alive() and running do
		for n = 1, #Bases do
			if not (alive() and running) then
				break
			end
			send(RemoteBank.TryPurchaseBase, "InvokeServer", n)
		end
		task.wait(BASE_WAIT)
	end
end)

Advanced:Button({
	Title = "重生",
	Callback = function()
		Window:Dialog({
			Title = "重生",
			Content = "Wipes your cash and animals. This cannot be undone.",
			Buttons = {
				{ Title = "取消", Variant = "Secondary" },
				{
					Title = "重生",
					Variant = "Primary",
					Callback = function()
						send(RemoteBank.Rebirth, "InvokeServer")
					end,
				},
			},
		})
	end,
})

-- anti-afk -------------------------------------------------------------------
-- Two triggers, because relying on Idled alone means one missed event costs the
-- session: a 60s nudge keeps the timer far from 20 min, and Idled is the last
-- warning before the kick. ponytail: always on, no toggle.
-- hasVU / vu come from the place section; right-click, so it can never be mistaken
-- for the left-click that activates a tool.
local function nudge()
	if not hasVU then
		return
	end
	local cf = workspace.CurrentCamera and workspace.CurrentCamera.CFrame or CFrame.new()
	pcall(function()
		vu:CaptureController()
		vu:Button2Down(Vector2.new(0, 0), cf)
		task.wait(0.05)
		vu:Button2Up(Vector2.new(0, 0), cf)
	end)
end
local afk = player.Idled:Connect(nudge)
task.spawn(function()
	while running do
		task.wait(60)
		nudge()
	end
end)

-- Whatever the disconnect reason, the error prompt lands in CoreGui. Rejoin on sight.
task.spawn(function()
	local ok, overlay = pcall(function()
		local gui = game:GetService("CoreGui"):WaitForChild("RobloxPromptGui", 10)
		return gui and gui:WaitForChild("promptOverlay", 10)
	end)
	if not ok or not overlay then
		warn("[StealAnimal] rejoin-on-disconnect NOT armed")
		return
	end
	overlay.ChildAdded:Connect(function(child)
		if child.Name:find("ErrorPrompt") and running then
			warn("[StealAnimal] disconnected - rejoining")
			pcall(function()
				game:GetService("TeleportService"):Teleport(game.PlaceId, player)
			end)
		end
	end)
end)

-- close ----------------------------------------------------------------------
-- One flag ends every loop; each toggle's own alive() is already false once its
-- generation moves. ponytail: rerun the script to come back.
local function stop()
	running = false
	afk:Disconnect()
	getgenv().stealAnimalStop = nil
	pcall(function()
		Window:Destroy()
	end)
end

Window:OnDestroy(stop)
getgenv().stealAnimalStop = stop
