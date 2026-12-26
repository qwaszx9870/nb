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

--[[ +1 Strength for Eggs -- steal, place, hatch, sell, train, upgrade, crystals (98610101874791)

     FARM     : eggs of the rarities and zones you tick, best first. The server snaps you back to the last
                spot you legally stood on ~0.4s after any teleport, so a trip is: pin yourself to the wall
                (a Heartbeat re-teleport every 0.12s keeps the server believing it), hit it until its
                GateAccess_<zone> shows up, pin to the egg, press its prompt, teleport home. The held egg
                banks the moment you are home and access to every wall resets, so each trip breaks its
                own wall. A zone whose wall would take longer than "Max wall seconds" is left alone
                (Forest/Beach/Desert fall in a few hits at ~50K strength; Arctic is ~9M HP).
     PLACE    : eggs from your inventory onto free ground of your plot, best rarity first.
     HATCH    : Open the moment the egg's timer is up (earlier is refused). The hatch finishes on Open;
                the 8-12s reveal animation is cosmetic, so it is muted and acked at once.
     EQUIP    : the game's Equip Best, whenever your friend count changes.
     SELL     : hatched friends of the rarities you tick, from the inventory. Nothing is ticked to start with.
     TRAIN    : Activate Dumbell every 0.62s (the server's floor is 0.6s). Pauses while a trip has the
                character (a Tool in hand blocks wall hits) and while you carry an egg.
     UPGRADE  : cheapest affordable of the farm (plot level), Carry and Speed upgrades you tick.
     DUMBELLS : buys the best affordable dumbell (price order is not required) and equips the strongest owned.
     CRYSTAL  : the limited Anubis quest. When a crystal spawns (Rare Spawn Chat), pins to it and takes it,
                then claims the Ancient Dumbell when all nine are found.

     Probed and dead (do not re-probe):
       Damage Gate from home / far, no pin     0 popups: the server checks range
       Steal prompt pressed from home          silently ignored: needs you within ~5 studs
       Open Lucky Block 3s before the timer    refused
       Collect Earnings                        pays nothing
       Wall hit with the dumbell in hand       0 popups (Tool must be unequipped)
       Hit gap below ~0.65s                    dropped, not refused (adaptive gap below)
       Press 0.05s after the teleport          too early; 0.12s flaky; 0.3s used
     Pin cadence probed (6s at the Arctic wall): every 0.12s -> 2 client-side pull-backs, 0.06 -> 7, 0.03 -> 7, every
     frame -> 0, so the pin runs every Heartbeat. The camera is frozen during trips on top of that.
     Not wired (Robux): Skip Incubation, Skip Upgrade, Teleport-to-base while carrying, Prompt Revive,
                the Robux twins of upgrades and dumbells, Upgrade Carry Limit.
     Not wired (not asked): Index / daily / offline claims, Fuse machine, rebirth, basement.
     UNPROVEN until it prints once: more than one egg per trip (Carry level), crystal press, the muted hatch ack.

     RightControl opens / closes the panel. Stop: getgenv().strengthEggsStop() ]]

-- config ---------------------------------------------------------------------
local PIN_EVERY = 0 -- seconds between re-teleports while pinned: 0 = every Heartbeat. The server snaps you back ~0.4s after a teleport; probed over 6s at the wall: 0.12 -> 2 pull-backs, 0.06 -> 7, 0.03 -> 7, every frame -> 0 (and 100% of samples at the wall)
local MISS_TRIES = 2 -- a press with no reply is re-tried this many times (wait x2, x4 STEAL_WAIT) before the egg is benched
local STEAL_WAIT = 0.3 -- after pinning to an egg, before the first press. 0.05 missed, 0.12 was flaky; raise if "none" shows up
local REACT_WAIT = 0.35 -- a press must change the carry flag, the inventory or draw a server note inside this
local HIT_GAP0 = 0.7 -- wall-hit gap to start from; it adapts: x1.2 on a missed popup, x0.97 on a landed one
local HIT_MIN, HIT_MAX = 0.62, 1.3
local DMG_PER_STR = 0.6 -- a wall hit does 0.6 x Strength (probed: 93000 at 155K)
local MAX_WALL_SEC = 20 -- skip a zone whose wall would take longer than this (the box in the panel changes it)
local BANK_WAIT = 1.2 -- after teleporting home the carry flag must clear inside this, else walk home
local WALK_MAX = 20 -- walking home to bank, at most this long, then the egg is dropped
local TRIP_GAP = 0.15 -- between trips
local NO_EGG_WAIT = 1.5 -- when nothing ticked is in reach
local BENCH_START = 5 -- an egg that refused is left alone this long, doubling per refusal up to BENCH_MAX
local BENCH_MAX = 60
local TRAIN_GAP = 0.62 -- Activate Dumbell: the server answers one per 0.6s and drops the rest
local PLACE_GAP = 0.3
local PLACE_CONFIRM = 1.5
local SPOT_STEP = 9 -- studs between candidate egg spots on the plot floor
local SPOT_CLEAR = 8 -- no other placed thing within this of a new egg
local SPOT_INSET = 7
local HATCH_RETRY = 2 -- an egg opened but still incubating is tried again after this
local SELL_GAP = 0.25
local SELL_CONFIRM = 1.5
local EQUIP_GAP = 2
local EQUIP_EVERY = 30
local UPGRADE_EVERY = 1.5
local UPGRADE_BACKOFF = 10
local DUMBELL_EVERY = 2
local CALL_TIMEOUT = 8 -- an InvokeServer that has not answered by then is abandoned
local MIN_RARITY_DEFAULT = 3 -- eggs of this rarity order and up start ticked (3 = Rare)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local player = Players.LocalPlayer

if getgenv and getgenv().strengthEggsStop then
	getgenv().strengthEggsStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[strengtheggs]", ...)
end

-- The panel strip is drained from a Heartbeat, which the engine calls with our own identity.
-- A loop thread that writes to the window directly throws "lacking capability Plugin" after its first wait.
local pending, lastSaid = {}, nil
local function say(msg, quiet, slot)
	pending[slot or "now"] = msg
	if not quiet and msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

-- game -----------------------------------------------------------------------
local function waitFor(cond, secs)
	local dl = os.clock() + secs
	while os.clock() < dl do
		if cond() then
			return true
		end
		task.wait(0.03)
	end
	return cond() and true or false
end

local Lib
do
	local g = getrenv and getrenv()._G or _G -- the game's _G is not the executor's
	local ok = waitFor(function()
		return g._loaded == true and g._Lib and g._Lib.Data and g._Lib.Database and g._Lib.Shared
	end, 90)
	if not ok then
		warn("[strengtheggs] the game's _Lib never loaded (wrong place or still joining?)")
		return
	end
	Lib = g._Lib
end
local RemotesFolder = ReplicatedStorage:WaitForChild("SharedModules"):WaitForChild("Network"):WaitForChild("Remotes")
local remoteCache = {}
local function R(name)
	local r = remoteCache[name]
	if r and r.Parent then
		return r
	end
	r = RemotesFolder:WaitForChild(name, 10)
	remoteCache[name] = r
	return r
end

local function data()
	local ok, d = pcall(function()
		return Lib.Data:Get()
	end)
	return ok and d or {}
end

-- InvokeServer has no timeout: answer on a clock. Replies here carry the Remote itself as their first value, so
-- the table comes back as out[3]; callers confirm on state anyway.
local function callTimed(rf, ...)
	local args, out, done = table.pack(...), nil, false
	task.spawn(function()
		out = table.pack(pcall(rf.InvokeServer, rf, table.unpack(args, 1, args.n)))
		done = true
	end)
	local dl = os.clock() + CALL_TIMEOUT
	while not done and os.clock() < dl do
		task.wait()
	end
	return done and out or nil
end

local function ticked(values)
	local set = {}
	for k, v in pairs(values) do
		if type(v) == "string" then
			set[v] = true -- list form
		elseif v then
			set[k] = true -- map form
		end
	end
	return set
end
assert(ticked({ "a", "b" }).b and ticked({ a = true }).a and not ticked({ a = false }).a, "ticked reads both shapes")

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
assert(fmt(25000) == "25K" and fmt(1500) == "1.5K" and fmt(260e9) == "260B" and fmt(100) == "100", "fmt")

local function count(t)
	local n = 0
	for _ in pairs(t or {}) do
		n += 1
	end
	return n
end

-- seconds a wall takes at this strength and hit gap
local function secsFor(hp, strength, gap)
	local dmg = math.max(DMG_PER_STR * (tonumber(strength) or 0), 1)
	return math.ceil(hp / dmg) * gap
end
assert(secsFor(10000, 155000, 0.7) == 0.7 and secsFor(375000, 155000, 0.5) == 2.5, "secsFor")

-- the rarity and zone vocabulary, off the game's own tables
local RARITY_ORDER = Lib.Shared.RarityOrders
local ZONE_ORDER = Lib.Shared.ZONE_ORDERS
local function rarityRank(name)
	return RARITY_ORDER[name] or 99
end
local ZONES = {}
for z in pairs(ZONE_ORDER) do
	ZONES[#ZONES + 1] = z
end
table.sort(ZONES, function(a, b)
	return ZONE_ORDER[a] < ZONE_ORDER[b]
end)

-- egg model names equal Friends[id].Name; the entry carries Zone, Rarity, HatchTime. Duplicate ids exist, so key by name.
local eggByName, eggRarities, friendRarities = {}, {}, {}
do
	local seenE, seenF = {}, {}
	for _, e in pairs(Lib.Database.Friends) do
		if type(e) == "table" and e.Name then
			if e.Type == "Lucky Block" then
				eggByName[e.Name] = e
				if e.Rarity and not seenE[e.Rarity] then
					seenE[e.Rarity] = true
					eggRarities[#eggRarities + 1] = e.Rarity
				end
			elseif e.Rarity and not seenF[e.Rarity] then
				seenF[e.Rarity] = true
				friendRarities[#friendRarities + 1] = e.Rarity
			end
		end
	end
	local byRank = function(a, b)
		return rarityRank(a) < rarityRank(b) or (rarityRank(a) == rarityRank(b) and a < b)
	end
	table.sort(eggRarities, byRank)
	table.sort(friendRarities, byRank)
end

-- world ----------------------------------------------------------------------
local function root()
	local c = player.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end
local function humanoid()
	local c = player.Character
	return c and c:FindFirstChildOfClass("Humanoid")
end
local function dist(pos)
	local r = root()
	return r and (r.Position - pos).Magnitude or math.huge
end
local function tp(cf)
	local r, c = root(), player.Character
	if not (r and c) then
		return false
	end
	c:PivotTo(cf)
	r.AssemblyLinearVelocity = Vector3.zero
	return true
end

local plot
do
	local plots = workspace:WaitForChild("Plots")
	waitFor(function()
		for _, p in ipairs(plots:GetChildren()) do
			local o = p:FindFirstChild("owner")
			if o and o.Value == player.Name then
				plot = p
				return true
			end
		end
	end, 60)
end
local base = plot and plot:FindFirstChild("Base")
if not (plot and base) then
	warn("[strengtheggs] your plot was not found")
	return
end
local home = base.CFrame * CFrame.new(0, base.Size.Y / 2 + 3, 0)
local homePos = home.Position

-- the server remembers the last place you LEGALLY stood and snaps you back to it after any teleport, so trips
-- must start from home: if you are somewhere else (respawn, wandered off), walk back
local function walkHome()
	local h = humanoid()
	if not h then
		return false
	end
	local t0 = os.clock()
	while dist(homePos) > 8 and os.clock() - t0 < WALK_MAX do
		h:MoveTo(homePos)
		task.wait(0.25)
	end
	return dist(homePos) <= 12
end

-- pin: re-teleport every PIN_EVERY so the server keeps believing we stand there ------------------------------
local pinCF, pinAt = nil, 0
local pinCon = RunService.Heartbeat:Connect(function()
	if pinCF and os.clock() - pinAt >= PIN_EVERY then
		pinAt = os.clock()
		tp(pinCF)
	end
end)
local function pinTo(cf)
	pinCF, pinAt = cf, os.clock()
	tp(cf)
end
local function unpin()
	pinCF = nil
end

-- The server rewinds you home a few times a second while you are pinned elsewhere, and a camera that follows the
-- character shows every jump. While a trip has the character the camera is frozen on the plot instead, and let
-- go again a second after the last trip.
local freezeCam = true
local camSaved, camBusyEnd = nil, 0
local function lockCamera()
	local cam = workspace.CurrentCamera
	if not freezeCam or camSaved or not cam then
		return
	end
	camSaved = { type = cam.CameraType, subject = cam.CameraSubject }
	cam.CameraType = Enum.CameraType.Scriptable -- keeps the CFrame it had
end
local function unlockCamera()
	local cam = workspace.CurrentCamera
	local s = camSaved
	camSaved = nil
	if s and cam then
		cam.CameraType = s.type == Enum.CameraType.Scriptable and Enum.CameraType.Custom or s.type
		local h = humanoid()
		cam.CameraSubject = (s.subject and s.subject.Parent) and s.subject or h
	end
end

-- events we read (never polled) --------------------------------------------------------------------------------
local conns = {}
local noteN, lastNote = 0, ""
local popN = 0
local heldFlips = 0
local totalHP = {} -- zone -> MaxHealth x TotalLayers, from Gate States
local layerOf = {} -- zone -> the wall layer now being hit, from Gate Visual
local finishedOf = {} -- zone -> every layer broken? GateAccess_<zone> turns true BEFORE that (3 hits = 107M of Volcano's 192M), and the server refuses the 2nd egg until it does
-- notes our own helpers cause (Equip Best, the bank) are not a reply to a press
local NOISE = { "best animals", "Successfully" }
table.insert(
	conns,
	R("Send Notification").OnClientEvent:Connect(function(msg)
		msg = tostring(msg)
		for _, s in ipairs(NOISE) do
			if msg:find(s, 1, true) then
				return
			end
		end
		noteN += 1
		lastNote = msg
	end)
)
table.insert(
	conns,
	R("Gate Visual").OnClientEvent:Connect(function(kind, a, b, c, d)
		if kind == "DamagePopup" then
			popN += 1
		elseif kind == "State" then
			layerOf[a] = c -- ("State", zone, hp, layer, finished, opened)
			finishedOf[a] = d
		elseif kind == "ImpactLayer" then
			layerOf[a] = b -- ("ImpactLayer", zone, layer, hp)
		elseif kind == "OpenLayer" then
			layerOf[a] = (b or 0) + 1 -- ("OpenLayer", zone, layer): the next one is active
		end
	end)
)
table.insert(
	conns,
	player:GetAttributeChangedSignal("holdingFriend"):Connect(function()
		heldFlips += 1
	end)
)
local function holding()
	return player:GetAttribute("holdingFriend") == true
end
local function hasAccess(zone)
	return player:GetAttribute("GateAccess_" .. zone) == true
end
local function isNight()
	return workspace:FindFirstChild("NightPart") ~= nil or workspace:GetAttribute("NightActive") == true
end
local function invFriends()
	return (data().Inventory or {}).Friends or {}
end
local function invN()
	return #invFriends()
end

local function loadGates()
	local out = callTimed(R("Gate States"))
	local tbl = out and out[1] and out[3]
	if type(tbl) == "table" then
		for zone, g in pairs(tbl) do
			if type(g) == "table" and g.MaxHealth and g.TotalLayers then
				totalHP[zone] = g.MaxHealth * g.TotalLayers
			end
		end
	end
	for zone, cfg in pairs(Lib.Database.Gates or {}) do
		if not totalHP[zone] and cfg.Health then
			totalHP[zone] = cfg.Health * (cfg.Layers or 1) -- the config's layer counts are off from the server's: fallback only
		end
	end
end
task.spawn(loadGates)

-- state read by the loops ----------------------------------------------------------------------------------
local stats = { stolen = 0, trips = 0, hatched = 0, placed = 0, sold = 0, upgrades = 0, dumbells = 0, trained = 0, crystals = 0 }
local rarOn, zoneOn, sellOn, upgOn = {}, {}, {}, {}
local maxWall = MAX_WALL_SEC
local preferMut = true
local hitGap = HIT_GAP0
local placeOn, placePass = false, nil -- Auto Place: the farm calls placePass between trips (set in "place" below)
local busy = false -- a trip (or a crystal grab) has the character: Place, Train and Hatch stay out
local crystalQ = {}
local crystalWatch = false
local zoneBench = {} -- zone -> when it may be tried again (walls that did not give)
local eggBench = setmetatable({}, { __mode = "k" }) -- egg model -> { til, n }

local function strength()
	return tonumber(data().Strength) or 0
end
-- still to break: no access yet, or access granted early while layers remain
local function walled(zone)
	return not hasAccess(zone) or finishedOf[zone] == false
end
local function wallSecs(zone)
	if not walled(zone) then
		return 0
	end
	local hp = totalHP[zone]
	return hp and secsFor(hp, strength(), math.max(hitGap, HIT_GAP0)) or 0
end

local function withBusy(fn)
	local dl = os.clock() + 20
	while busy and os.clock() < dl do
		task.wait(0.05)
	end
	if busy then
		return false
	end
	busy = true
	lockCamera()
	local ok, err = pcall(fn)
	busy = false
	camBusyEnd = os.clock()
	if not ok then
		warn("[strengtheggs] trip failed:", err)
	end
	return true
end

local function unequipTools()
	local h = humanoid()
	if h then
		pcall(h.UnequipTools, h)
	end
end

-- press ------------------------------------------------------------------------------------------------------
local function pressFire(pr)
	fireproximityprompt(pr)
end
local function pressHold(pr)
	pr:InputHoldBegin()
	task.wait(math.max(pr.HoldDuration, 0.05) + 0.05)
	pr:InputHoldEnd()
end
local function pressKey(pr)
	local k = pr.KeyboardKeyCode ~= Enum.KeyCode.Unknown and pr.KeyboardKeyCode or Enum.KeyCode.E
	VirtualInputManager:SendKeyEvent(true, k, false, game)
	task.wait(math.max(pr.HoldDuration, 0.05) + 0.1)
	VirtualInputManager:SendKeyEvent(false, k, false, game)
end
local METHODS = { { "fire", pressFire }, { "hold", pressHold }, { "key", pressKey } }
local pressWon = 1 -- the method that last worked goes first (fire won Forest, key won Beach/Desert in the probe)

-- fire / hold / key in turn until reacted() says the server heard. Returns whether it did.
local function pressUntil(pr, reacted)
	pr.RequiresLineOfSight = false
	pr.MaxActivationDistance = 25
	pr.Enabled = true
	local w = pressWon
	for _, m in ipairs({ w, w, (w % 3) + 1, ((w + 1) % 3) + 1 }) do
		if not pr.Parent then
			return false
		end
		pcall(METHODS[m][2], pr)
		if waitFor(reacted, REACT_WAIT) then
			pressWon = m
			return true
		end
	end
	return false
end

-- walls ------------------------------------------------------------------------------------------------------------
-- A wall is a stack of layers running away from your base (Layer_1 nearest) and a hit only lands within ~16 studs of
-- the ACTIVE layer. The Info part marks the middle of the stack, which for the deep walls (Volcano 7 layers, Void 10)
-- is inside layer 3-4 and ~50 studs from layer 1: standing there landed 0 of 12 hits. So stand 6 studs in front of the
-- active layer's near face and follow it as layers open (also why a fixed spot dropped hits on Beach/Desert).
local function wallCF(zone)
	local g = workspace.Map.Gates:FindFirstChild(zone)
	local gen = g and g:FindFirstChild("Blocks") and g.Blocks:FindFirstChild("Generated")
	local l = gen and (gen:FindFirstChild("Layer_" .. (layerOf[zone] or 1)) or gen:FindFirstChild("Layer_1"))
	if l and l:IsA("BasePart") then
		return CFrame.new(l.Position.X, 5, l.Position.Z + l.Size.Z / 2 + 6)
	end
	local info = g and g:FindFirstChild("Info")
	return info and CFrame.new(info.Position.X, 5, info.Position.Z + 10)
end

-- pinned at the wall, hit until GateAccess_<zone>. The gap learns the server's floor from the popups it sends back.
local breakLogs = 0
local wallDoneAt = -99 -- when the last wall break ended, for the "no reply" context line
local function ensureAccess(zone, alive)
	if not walled(zone) then
		return true
	end
	if not hasAccess(zone) then
		layerOf[zone], finishedOf[zone] = nil, nil -- a bank resets every wall to layer 1
	end
	local cf = wallCF(zone)
	if not cf then
		return false
	end
	unequipTools()
	pinTo(cf)
	task.wait(0.25)
	local deadline = os.clock() + math.max(10, wallSecs(zone) * 2 + 6)
	local hits, popped = 0, 0
	while walled(zone) and alive() and os.clock() < deadline do
		local want = wallCF(zone)
		if want and want ~= cf then
			cf = want
			pinTo(cf) -- the active layer moved back: follow it
		end
		local p0 = popN
		pcall(function()
			R("Damage Gate"):FireServer(zone)
		end)
		hits += 1
		local landed = waitFor(function()
			return popN > p0 or not walled(zone)
		end, 0.4)
		if landed then
			popped += 1
			hitGap = math.max(HIT_MIN, hitGap * 0.97)
		else
			hitGap = math.min(HIT_MAX, hitGap * 1.2)
		end
		if not walled(zone) then
			break
		end
		task.wait(hitGap)
		if hits == 12 and popped == 0 then
			break -- nothing lands: wrong place or a Tool in hand; leave it to the bench
		end
	end
	wallDoneAt = os.clock()
	if hasAccess(zone) and breakLogs < 8 then
		breakLogs += 1
		log(
			("wall %s open: %d hits, %d landed, gap %.2f, strength %s, finished=%s"):format(
				zone,
				hits,
				popped,
				hitGap,
				fmt(strength()),
				tostring(finishedOf[zone])
			)
		)
	end
	if hasAccess(zone) and walled(zone) then
		-- access came but no "finished" ever did: go and try the egg anyway rather than bench a zone that may be fine
		log(("wall %s: access but not finished after %d hits (layer %s); trying the egg anyway"):format(zone, hits, tostring(layerOf[zone])))
		return true
	end
	if not hasAccess(zone) then
		unpin()
		if alive() then -- not just pre-empted by a crystal
			zoneBench[zone] = os.clock() + 30
			say(("wall %s did not give (%d hits, %d landed, gap %.2f, layer %s)"):format(zone, hits, popped, hitGap, tostring(layerOf[zone])), false, "now")
		end
		return false
	end
	return true
end

-- steal ---------------------------------------------------------------------------------------------------------------
local function liveEggs()
	local out = {}
	local folder = workspace:FindFirstChild("Live") and workspace.Live:FindFirstChild("Friends")
	for _, m in ipairs(folder and folder:GetChildren() or {}) do
		local rp = m:FindFirstChild("RootPart")
		local pr = m:FindFirstChildWhichIsA("ProximityPrompt", true)
		local e = eggByName[m.Name]
		if m:IsA("Model") and rp and pr and pr.Name == "StealPrompt" and e then
			local lbl = m:FindFirstChild("MutationEgg", true)
			lbl = lbl and lbl:FindFirstChildWhichIsA("TextLabel", true)
			out[#out + 1] = {
				model = m,
				rp = rp,
				prompt = pr,
				zone = e.Zone,
				rarity = e.Rarity,
				name = m.Name,
				mut = lbl and lbl.Text ~= "" and lbl.Text or nil,
			}
		end
	end
	return out
end

local function benchEgg(egg)
	local b = eggBench[egg.model] or { n = 0 }
	b.n += 1
	b.til = os.clock() + math.min(BENCH_MAX, BENCH_START * 2 ^ (b.n - 1))
	eggBench[egg.model] = b
end

-- best ticked egg in an affordable zone: rarity, then mutated, then the cheaper zone
local function pickEgg(zone, from)
	local best, bs, why = nil, -math.huge, "nothing ticked is up"
	local now = os.clock()
	for _, e in ipairs(liveEggs()) do
		local b = eggBench[e.model]
		local zb = zoneBench[e.zone]
		if not e.zone or (zone and e.zone ~= zone) then
			-- not this zone
		elseif not (rarOn[e.rarity] and zoneOn[e.zone]) then
			-- not ticked
		elseif b and b.til > now then
			why = "ticked eggs are benched after refusals"
		elseif zb and zb > now then
			why = ("wall of %s did not give, retrying soon"):format(e.zone)
		elseif wallSecs(e.zone) > maxWall then
			why = ("wall of %s takes ~%.0fs (> %.0fs)"):format(e.zone, wallSecs(e.zone), maxWall)
		else
			local s = rarityRank(e.rarity) * 1000 + (preferMut and e.mut and 500 or 0) - (ZONE_ORDER[e.zone] or 99) * 10
			if from then
				s -= (e.rp.Position - from).Magnitude / 100
			end
			if s > bs then
				best, bs = e, s
			end
		end
	end
	return best, why
end

-- Leave the carry at home: teleport, and if the server put us back somewhere else, walk.
local function bankHome(inv0)
	unpin()
	tp(home)
	if not waitFor(function()
		return not holding()
	end, BANK_WAIT) then
		say("banking on foot", true)
		local h = humanoid()
		local t0 = os.clock()
		while holding() and os.clock() - t0 < WALK_MAX do
			if h then
				h:MoveTo(homePos)
			end
			task.wait(0.25)
		end
		if holding() then
			pcall(function()
				R("Drop Friend"):FireServer()
			end)
			log("could not bank, dropped the egg")
		end
	end
	return waitFor(function()
		return invN() > inv0
	end, 2)
end

local firstMulti = true
local function trip(egg, alive)
	local zone = egg.zone
	say(("%s %s (%s) wall ~%.0fs"):format(zone, egg.name, egg.rarity, wallSecs(zone)))
	stats.trips += 1
	unequipTools()
	if dist(homePos) > 20 then
		walkHome()
	end
	if not ensureAccess(zone, alive) then
		return
	end
	local inv0 = invN()
	local cap = 1 + (tonumber(data().CarryLevel) or 0)
	local got, cur = 0, egg
	while cur and got < cap and alive() do
		local n0, h0, i0 = noteN, heldFlips, invN()
		local ok, tries = false, 0
		-- A press the server ignores without a word (no note, no carry flag) is the "sometimes it works, sometimes it
		-- doesn't": it follows a wall break or a long hop, so the server probably has not accepted the new position yet.
		-- Re-pin and wait longer once before benching the egg.
		for attempt = 1, MISS_TRIES do
			tries = attempt
			pinTo(CFrame.new(cur.rp.Position + Vector3.new(0, 3, 4)))
			task.wait(STEAL_WAIT * attempt * attempt)
			ok = pressUntil(cur.prompt, function()
				return heldFlips > h0 or invN() > i0 or noteN > n0
			end)
			if ok or not alive() then
				break
			end
		end
		if tries > 1 and ok and (heldFlips > h0 or invN() > i0) then
			log(("press on %s needed try %d (wait %.2fs)"):format(cur.name, tries, STEAL_WAIT * tries * tries))
		elseif not ok and cur.prompt.Parent then
			log(
				("no reply from %s after %d tries: %.0f studs from it, prompt Enabled=%s, hold=%.2f, wall done %.1fs ago"):format(
					cur.name,
					tries,
					dist(cur.rp.Position),
					tostring(cur.prompt.Enabled),
					cur.prompt.HoldDuration,
					os.clock() - wallDoneAt
				)
			)
		end
		if ok and (heldFlips > h0 or invN() > i0) then
			got += 1
			eggBench[cur.model] = { n = 1, til = os.clock() + BENCH_MAX } -- it is gone from the world in a moment: never pick it again
			if got == 2 and firstMulti then
				firstMulti = false
				log("second egg of one trip taken (carry cap", cap, ")")
			end
		else
			benchEgg(cur)
			if got >= 1 and got < cap then
				log(
					("egg #%d refused: %s (%s z=%.0f, access=%s finished=%s layer=%s)"):format(
						got + 1,
						noteN > n0 and lastNote or "no reply",
						cur.name,
						cur.rp.Position.Z,
						tostring(hasAccess(zone)),
						tostring(finishedOf[zone]),
						tostring(layerOf[zone])
					)
				)
			elseif got == 0 then
				say(("press on %s: %s"):format(cur.name, noteN > n0 and lastNote or "no reply"))
			end
			break
		end
		if got >= cap then
			break
		end
		cur = pickEgg(zone, cur.rp.Position) -- same zone only: its wall is open
	end
	if got == 0 then
		unpin()
		tp(home)
		return
	end
	local banked = bankHome(inv0)
	local took = invN() - inv0
	if took > 0 then
		stats.stolen += took
	elseif got > 0 and not banked then
		log("steal reacted but the inventory did not grow")
	end
end

-- farm -------------------------------------------------------------------------------------------------------------------
local genFarm = 0
local function farmLoop(mine)
	local function alive()
		return genFarm == mine and not (crystalWatch and #crystalQ > 0)
	end
	while genFarm == mine do
		local good, err = pcall(function()
			if isNight() then
				say("night: the islands are closed while eggs reset")
				task.wait(1)
				return
			end
			if not root() then
				task.wait(0.5)
				return
			end
			local egg, why = pickEgg()
			if not egg then
				say("no egg: " .. why, true)
				task.wait(NO_EGG_WAIT)
				return
			end
			if not withBusy(function()
				trip(egg, alive)
			end) then
				task.wait(0.2)
			end
			if placeOn and placePass then
				for _ = 1, 4 do -- at home after the bank: set down whatever is waiting before the next trip
					if not placePass(true) then
						break
					end
				end
			end
			task.wait(TRIP_GAP)
		end)
		if not good then
			warn("[strengtheggs] farm pass failed:", err)
			unpin()
			task.wait(1)
		end
	end
	unpin()
end
local function setFarm(on)
	genFarm += 1
	if on then
		task.spawn(farmLoop, genFarm)
	else
		unpin()
	end
end

-- crystals ---------------------------------------------------------------------------------------------------------------
local quest = workspace:FindFirstChild("Map") and workspace.Map:FindFirstChild("LimitedAnubisQuest")
local CRYSTAL_TOTAL = count(Lib.Shared.ANUBIS_CRYSTAL_CHANCES)
local function crystalsFound()
	return data().AnubisCrystals or {}
end
local function crystalHas(zone)
	return table.find(crystalsFound(), zone) ~= nil
end
local function promptPos(pr)
	local a = pr.Parent
	return a:IsA("Attachment") and a.WorldPosition or a.Position
end
local function pushCrystal(pr)
	if pr:IsA("ProximityPrompt") and pr.Name == "CrystalPrompt" and pr.Parent and pr.Parent.Parent then
		crystalQ[#crystalQ + 1] = { prompt = pr, zone = pr.Parent.Parent.Name }
	end
end
local function claimAnubis()
	local unlocked = data().UnlockedDumbells or {}
	local id = Lib.Shared.ANUBIS_QUEST_DUMBELL or "E_Dumbell_1"
	if #crystalsFound() >= CRYSTAL_TOTAL and not table.find(unlocked, id) then
		pcall(function()
			R("Claim Anubis Dumbell"):FireServer()
		end)
		log("all", CRYSTAL_TOTAL, "crystals found: claimed the Ancient Dumbell")
	end
end

local firstCrystal = true
local genCrystal = 0
local function snipe(item, mine)
	local pr, zone = item.prompt, item.zone
	if not pr.Parent or crystalHas(zone) then
		return
	end
	withBusy(function()
		unequipTools()
		if dist(homePos) > 20 then
			walkHome()
		end
		local c0 = #crystalsFound()
		local function grab()
			local n0 = noteN
			pinTo(CFrame.new(promptPos(pr) + Vector3.new(0, 3, 3)))
			task.wait(STEAL_WAIT)
			pressUntil(pr, function()
				return #crystalsFound() > c0 or not pr.Parent or noteN > n0
			end)
			waitFor(function()
				return #crystalsFound() > c0 or not pr.Parent
			end, 0.6)
			return n0
		end
		local n0 = grab()
		if #crystalsFound() <= c0 and pr.Parent and noteN > n0 and lastNote:lower():find("wall") then
			-- the wall rule applies here too: break the zone's wall, then take it
			if ensureAccess(zone, function()
				return genCrystal == mine
			end) then
				grab()
			end
		end
		unpin()
		tp(home)
		waitFor(function()
			return not holding()
		end, 1)
		if #crystalsFound() > c0 then
			stats.crystals += 1
			log(("took the %s crystal (%d/%d)"):format(zone, #crystalsFound(), CRYSTAL_TOTAL))
			claimAnubis()
		elseif firstCrystal then
			firstCrystal = false
			log("crystal press at", zone, "did not take; last server note:", lastNote)
		end
	end)
end

local function setCrystal(on)
	genCrystal += 1
	crystalWatch = on
	table.clear(crystalQ)
	if not on then
		return true
	end
	if not quest then
		say("crystal event is not in this server")
		return false
	end
	local mine = genCrystal
	for _, d in ipairs(quest:GetDescendants()) do
		pushCrystal(d)
	end
	claimAnubis()
	task.spawn(function()
		while genCrystal == mine do
			local item = table.remove(crystalQ, 1)
			if item then
				local good, err = pcall(snipe, item, mine)
				if not good then
					warn("[strengtheggs] crystal grab failed:", err)
					unpin()
				end
			else
				task.wait(0.1)
			end
		end
	end)
	return true
end
if quest then
	table.insert(
		conns,
		quest.DescendantAdded:Connect(function(d)
			if crystalWatch then
				pushCrystal(d)
			end
		end)
	)
end

-- place ------------------------------------------------------------------------------------------------------------------
local genPlace = 0
local eggBadUntil, badSpot = {}, {}

local function placedPos()
	local out = {}
	for _, pf in pairs(data().PlotFriends or {}) do
		if type(pf) == "table" and type(pf.pos) == "table" then
			out[#out + 1] = Vector2.new(pf.pos.x or 0, pf.pos.z or 0)
		end
	end
	return out
end
-- grid over the plot floor in the floor's own x,z (the coordinates Place Friend takes), centre first
local function freeSpot()
	local taken = placedPos()
	local sx, sz = base.Size.X / 2 - SPOT_INSET, base.Size.Z / 2 - SPOT_INSET
	local cands = {}
	for x = -sx, sx, SPOT_STEP do
		for z = -sz, sz, SPOT_STEP do
			cands[#cands + 1] = Vector2.new(x, z)
		end
	end
	table.sort(cands, function(a, b)
		return a.Magnitude < b.Magnitude
	end)
	for _, c in ipairs(cands) do
		local key = ("%d,%d"):format(c.X, c.Y)
		local free = not (badSpot[key] and os.clock() - badSpot[key] < 60)
		for _, t in ipairs(taken) do
			if (t - c).Magnitude < SPOT_CLEAR then
				free = false
				break
			end
		end
		if free then
			return c, key
		end
	end
end
assert(SPOT_STEP >= SPOT_CLEAR, "grid spots must not clash with each other")

local function bestEggInInventory()
	local best, bs
	for _, f in ipairs(invFriends()) do
		local e = Lib.Database.Friends[f.id]
		if e and e.Type == "Lucky Block" and not (eggBadUntil[f.uid] and eggBadUntil[f.uid] > os.clock()) then
			local s = rarityRank(e.Rarity) * 100000 - (e.HatchTime or 0)
			if not bs or s > bs then
				best, bs = f, s
			end
		end
	end
	return best
end

-- One egg onto the plot. Called by the farm between trips (the character is home then, and the trip loop leaves a
-- gap of 0.15s that a 0.3s poll never caught: Auto Place did nothing while the farm ran) and by placeLoop when no
-- trip has the character. Returns whether an egg was placed.
local placing, whyAt = false, {}
local placeFails, placePause = 0, 0
local function placeWhy(msg)
	say(msg, true)
	if os.clock() - (whyAt[msg] or -99) > 20 then
		whyAt[msg] = os.clock()
		log("place idle: " .. msg)
	end
end
placePass = function(fromFarm)
	if placing or (busy and not fromFarm) or holding() or not root() then
		return false
	end
	if os.clock() < placePause then
		return false
	end
	local f = bestEggInInventory()
	if not f then
		return false
	end
	-- No slot gate: the plot held 31 of "27" slots, so getPlotSlots is not the server's limit. Try, and let a refusal say so.
	if dist(homePos) > 60 then
		placeWhy(("not at the plot (%.0f studs): the server wants you there to place"):format(dist(homePos)))
		return false
	end
	local spot, key = freeSpot()
	if not spot then -- every grid spot is taken: stack on top of something (UNPROVEN that the server allows overlap)
		spot = Vector2.new(math.random(-20, 20), math.random(-20, 20))
		key = "stack"
	end
	placing = true
	local ok, placed = pcall(function()
		pcall(function()
			R("Place Friend"):FireServer(f.uid, spot.X, spot.Y)
		end)
		return waitFor(function()
			return (data().PlotFriends or {})[f.uid] ~= nil
		end, PLACE_CONFIRM)
	end)
	placing = false
	if ok and placed then
		stats.placed += 1
		placeFails = 0
		return true
	end
	badSpot[key] = os.clock()
	eggBadUntil[f.uid] = os.clock() + 5
	placeFails += 1
	log(("place refused at %s with %d on the plot (slots %d), last note: %s"):format(key, count(data().PlotFriends), Lib.Shared.getPlotSlots(data().BaseLevel), lastNote))
	if placeFails >= 3 then -- the plot really is full (or the spot rule bites): stop hammering, try again in a while
		placeFails, placePause = 0, os.clock() + 15
	end
	return false
end

local function placeLoop(mine)
	while genPlace == mine do
		local good, err = pcall(function()
			task.wait(placePass(false) and PLACE_GAP or 0.3)
		end)
		if not good then
			warn("[strengtheggs] place pass failed:", err)
			task.wait(1)
		end
	end
end
local function setPlace(on)
	genPlace += 1
	placeOn = on
	if on then
		task.spawn(placeLoop, genPlace)
	end
end

-- hatch ------------------------------------------------------------------------------------------------------------------
-- The server finishes the hatch on Open; the reveal is only the client's animation, which ends by acking
-- Play Lucky Block Anim(uid). Mute the game's listener (before ours) and ack at once.
local genHatch = 0
local hatchMuted, hatchAck = nil, nil
local opened = {}

local function muteHatch()
	if hatchMuted or not getconnections then
		return
	end
	hatchMuted = {}
	local anim = R("Play Lucky Block Anim")
	for _, c in ipairs(getconnections(anim.OnClientEvent)) do
		if pcall(function()
			c:Disable()
		end) then
			hatchMuted[#hatchMuted + 1] = c
		end
	end
	hatchAck = anim.OnClientEvent:Connect(function(_, uid)
		if type(uid) == "string" then
			anim:FireServer(uid)
		end
	end)
end
local function unmuteHatch()
	if hatchAck then
		hatchAck:Disconnect()
		hatchAck = nil
	end
	for _, c in ipairs(hatchMuted or {}) do
		pcall(function()
			c:Enable()
		end)
	end
	hatchMuted = nil
end

local function hatchLoop(mine)
	while genHatch == mine do
		local good, err = pcall(function()
			local did = false
			for uid, pf in pairs(data().PlotFriends or {}) do
				if genHatch ~= mine then
					break
				end
				if
					type(pf) == "table"
					and pf.incubating
					and (pf.finishTime or math.huge) <= os.time()
					and os.clock() - (opened[uid] or -9) > HATCH_RETRY
				then
					opened[uid] = os.clock()
					pcall(function()
						R("Open Lucky Block"):FireServer(uid)
					end)
					if
						waitFor(function()
							local x = (data().PlotFriends or {})[uid]
							return not (x and x.incubating)
						end, 1.5)
					then
						stats.hatched += 1
					end
					did = true
				end
			end
			if not did then
				task.wait(0.25)
			end
		end)
		if not good then
			warn("[strengtheggs] hatch pass failed:", err)
			task.wait(1)
		end
	end
end
local function setHatch(on)
	genHatch += 1
	if on then
		muteHatch()
		task.spawn(hatchLoop, genHatch)
	else
		unmuteHatch()
	end
end

-- equip ------------------------------------------------------------------------------------------------------------------
local genEquip = 0
local function equipLoop(mine)
	local sig, lastFire = nil, -EQUIP_EVERY
	while genEquip == mine do
		local d = data()
		local now = os.clock()
		local s = ("%d:%d"):format(#((d.Inventory or {}).Friends or {}), count(d.PlotFriends))
		if (s ~= sig and now - lastFire >= EQUIP_GAP) or now - lastFire >= EQUIP_EVERY then
			sig, lastFire = s, now
			pcall(function()
				R("Equip Best"):FireServer()
			end)
		end
		task.wait(1)
	end
end
local function setEquip(on)
	genEquip += 1
	if on then
		task.spawn(equipLoop, genEquip)
	end
end

-- sell -------------------------------------------------------------------------------------------------------------------
local genSell = 0
local sellTried = {}
local function sellLoop(mine)
	while genSell == mine do
		local good, err = pcall(function()
			local did = false
			local list = table.clone(invFriends())
			for _, f in ipairs(list) do
				if genSell ~= mine then
					break
				end
				local e = Lib.Database.Friends[f.id]
				if e and e.Type ~= "Lucky Block" and sellOn[e.Rarity] and os.clock() - (sellTried[f.uid] or -99) > 10 then
					sellTried[f.uid] = os.clock()
					pcall(function()
						R("Sell Friend From Inventory"):FireServer(f.uid)
					end)
					local gone = waitFor(function()
						for _, g in ipairs(invFriends()) do
							if g.uid == f.uid then
								return false
							end
						end
						return true
					end, SELL_CONFIRM)
					if gone then
						stats.sold += 1
					end
					did = true
					task.wait(SELL_GAP)
				end
			end
			if not did then
				task.wait(1)
			end
		end)
		if not good then
			warn("[strengtheggs] sell pass failed:", err)
			task.wait(1)
		end
	end
end
local function setSell(on)
	genSell += 1
	if on then
		task.spawn(sellLoop, genSell)
	end
end

-- train ------------------------------------------------------------------------------------------------------------------
local genTrain = 0
local function dumbellTool()
	local c = player.Character
	for _, t in ipairs(c and c:GetChildren() or {}) do
		if t:IsA("Tool") and t:GetAttribute("Type") == "Dumbell" then
			return t, true
		end
	end
	for _, t in ipairs(player.Backpack:GetChildren()) do
		if t:IsA("Tool") and t:GetAttribute("Type") == "Dumbell" then
			return t, false
		end
	end
end
local function trainLoop(mine)
	while genTrain == mine do
		if busy or holding() or not root() then
			task.wait(0.2)
		else
			local tool, inHand = dumbellTool()
			if not tool then
				say("train: no dumbell in your backpack", true)
				task.wait(1)
			else
				if not inHand then
					local h = humanoid()
					if h then
						pcall(h.EquipTool, h, tool)
					end
					task.wait(0.15)
				end
				pcall(function()
					R("Activate Dumbell"):FireServer()
				end)
				stats.trained += 1
				task.wait(TRAIN_GAP)
			end
		end
	end
end
local function setTrain(on)
	genTrain += 1
	if on then
		task.spawn(trainLoop, genTrain)
	end
end

-- upgrade ----------------------------------------------------------------------------------------------------------------
local genUpgrade = 0
local backoff = {}
local function upgradeLoop(mine)
	while genUpgrade == mine do
		local good, err = pcall(function()
			local d = data()
			local cash = tonumber(d.Cash) or 0
			local cands = {}
			for _, id in ipairs({ "Speed", "Carry" }) do
				local tr = Lib.Database.UpgradeTracks[id]
				local price = upgOn[id] and tr and Lib.Shared.getNextUpgradePrice(tr, d)
				if price and cash >= price and (backoff[id] or 0) < os.clock() then
					cands[#cands + 1] = { id = id, price = price, stat = tr.Stat, level = d[tr.Stat] }
				end
			end
			local lvl = tonumber(d.BaseLevel) or 0
			local fp = upgOn.Farm and lvl < Lib.Shared.MAX_PLOT_LEVEL and Lib.Database.BaseLevelPrices[lvl + 1]
			if fp and cash >= fp and (backoff.Farm or 0) < os.clock() then
				cands[#cands + 1] = { id = "Farm", price = fp, stat = "BaseLevel", level = d.BaseLevel }
			end
			table.sort(cands, function(a, b)
				return a.price < b.price
			end)
			local c = cands[1]
			if c then
				if c.id == "Farm" then
					callTimed(R("Purchase Floor"), lvl + 1)
				else
					pcall(function()
						R("Buy Upgrade"):FireServer(c.id)
					end)
				end
				if
					waitFor(function()
						return (tonumber(data()[c.stat]) or 0) > (tonumber(c.level) or 0)
					end, 1.5)
				then
					stats.upgrades += 1
					say(("%s upgrade bought for %s"):format(c.id, fmt(c.price)), true, "up")
				else
					backoff[c.id] = os.clock() + UPGRADE_BACKOFF
					log(c.id, "upgrade was not taken; last note:", lastNote)
				end
			end
		end)
		if not good then
			warn("[strengtheggs] upgrade pass failed:", err)
		end
		task.wait(UPGRADE_EVERY)
	end
end
local function setUpgrade(on)
	genUpgrade += 1
	if on then
		task.spawn(upgradeLoop, genUpgrade)
	end
end

-- dumbells ---------------------------------------------------------------------------------------------------------------
local genDumbell = 0
local dumbBackoff = {}
local function dumbellLoop(mine)
	while genDumbell == mine do
		local good, err = pcall(function()
			local d = data()
			local cash = tonumber(d.Cash) or 0
			local have = {}
			for _, id in ipairs(d.UnlockedDumbells or {}) do
				have[id] = true
			end
			-- the best affordable, not the next in order: the server took Dumbell_3 while Dumbell_5 and _7 were owned
			local pick, ps
			for id, e in pairs(Lib.Database.Dumbells) do
				if
					not have[id]
					and not e.Exclusive
					and not e.RobuxOnly
					and e.Price
					and e.Price > 0
					and cash >= e.Price
					and (dumbBackoff[id] or 0) < os.clock()
					and (not ps or (e.Strength or 0) > ps)
				then
					pick, ps = id, e.Strength or 0
				end
			end
			if pick then
				pcall(function()
					R("Buy Dumbell"):FireServer(pick)
				end)
				if
					waitFor(function()
						return table.find(data().UnlockedDumbells or {}, pick) ~= nil
					end, 2)
				then
					stats.dumbells += 1
					say(("bought %s"):format(Lib.Database.Dumbells[pick].Name), false, "dumb")
				else
					dumbBackoff[pick] = os.clock() + UPGRADE_BACKOFF
				end
			end
			-- equip the strongest owned (the Ancient Dumbell counts through its multiplier)
			d = data()
			local best, bs
			for _, id in ipairs(d.UnlockedDumbells or {}) do
				if Lib.Database.Dumbells[id] and not Lib.Database.Dumbells[id].RobuxOnly then
					local s = Lib.Shared.getDumbellStrength(d, id)
					if not bs or s > bs then
						best, bs = id, s
					end
				end
			end
			if best and d.EquippedDumbell ~= best then
				pcall(function()
					R("Equip Dumbell"):FireServer(best)
				end)
			end
		end)
		if not good then
			warn("[strengtheggs] dumbell pass failed:", err)
		end
		task.wait(DUMBELL_EVERY)
	end
end
local function setDumbell(on)
	genDumbell += 1
	if on then
		task.spawn(dumbellLoop, genDumbell)
	end
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "+1 Strength for Eggs", size = UDim2.fromOffset(560, 470), statusBar = true })
if not Window then
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "egg")
local Farm = Tab:AddLeftGroupbox("Eggs", "egg")
local Crys = Tab:AddLeftGroupbox("Crystals", "gem")
local Base = Tab:AddRightGroupbox("Base", "layout-grid")
local Grow = Tab:AddRightGroupbox("Strength", "dumbbell")

local rarDefault = {}
for _, r in ipairs(eggRarities) do
	if rarityRank(r) >= MIN_RARITY_DEFAULT then
		rarDefault[#rarDefault + 1] = r
		rarOn[r] = true -- Default does not fire the callback, so arm by hand
	end
end
for _, z in ipairs(ZONES) do
	zoneOn[z] = true
end
for _, id in ipairs({ "Farm", "Carry", "Speed" }) do
	upgOn[id] = true
end

local function safeToggle(toggle, ok)
	if not ok then
		pcall(function()
			toggle:SetValue(false)
		end)
	end
end

Farm:AddToggle("Farm", {
	Text = "自动刷蛋",
	Tooltip = "贴墙、破墙、贴蛋、按下、回家存入。在墙足够快的已勾选区域中最佳稀有度优先",
	Default = false,
	Callback = setFarm,
})
Farm:AddDropdown("Rarities", {
	Text = "要偷的稀有度",
	Tooltip = "值得一趟的蛋稀有度。稀有及以上默认勾选",
	Values = eggRarities,
	Default = rarDefault,
	Multi = true,
	Callback = function(picked)
		table.clear(rarOn)
		for name in pairs(ticked(picked)) do
			rarOn[name] = true
		end
	end,
})
Farm:AddDropdown("Zones", {
	Text = "区域",
	Tooltip = "区域的蛋只在其墙对你开放时才算：已勾选但墙巨大的区域会保持不动，直到你的力量跟上（见最大墙秒数）",
	Values = ZONES,
	Default = ZONES,
	Multi = true,
	Callback = function(picked)
		table.clear(zoneOn)
		for name in pairs(ticked(picked)) do
			zoneOn[name] = true
		end
	end,
})
Farm:AddInput("MaxWall", {
	Text = "最大墙壁时间",
	Tooltip = "墙需要超过此时间才能以你的力量打破的区域会跳过。每次行程会重新破墙，因为存入会重置进入权限",
	Default = tostring(MAX_WALL_SEC),
	Numeric = true,
	Finished = true,
	Placeholder = "20",
	Callback = function(v)
		local n = tonumber(v)
		maxWall = (n and n > 0) and n or MAX_WALL_SEC
	end,
})
Farm:AddToggle("FreezeCam", {
	Text = "移动时冻结镜头",
	Tooltip = "行程把你钉在别处时服务器每秒会把你拉回几次。这会让视野留在地块而不是显示每次跳跃",
	Default = true,
	Callback = function(state)
		freezeCam = state
		if not state then
			unlockCamera()
		end
	end,
})
Farm:AddToggle("PreferMut", {
	Text = "优先突变蛋",
	Tooltip = "同稀有度蛋中，突变蛋（金色、钻石、活动突变）优先",
	Default = true,
	Callback = function(state)
		preferMut = state
	end,
})
local crystalToggle
crystalToggle = Crys:AddToggle("Crystal", {
	Text = "自动狙击水晶",
	Tooltip = "水晶在任何地方生成时，直接去那里拿并回来。九个时领取远古哑铃。优先于蛋刷取",
	Default = false,
	Callback = function(state)
		safeToggle(crystalToggle, setCrystal(state))
	end,
})
Base:AddToggle("Place", {
	Text = "自动放置蛋",
	Tooltip = "在空闲槽位存在时，把背包蛋放到地块空地，最佳稀有度优先",
	Default = false,
	Callback = setPlace,
})
Base:AddToggle("Hatch", {
	Text = "自动孵化蛋",
	Tooltip = "计时结束立刻打开每个蛋（提前被拒绝）。揭示动画被静音并立即确认",
	Default = false,
	Callback = setHatch,
})
Base:AddToggle("Equip", {
	Text = "自动装备最佳",
	Tooltip = "好友数量变化时按游戏的装备最佳",
	Default = false,
	Callback = setEquip,
})
Base:AddToggle("Sell", {
	Text = "自动出售好友",
	Tooltip = "从背包装备出售下方勾选稀有度的已孵化好友，一次一个。已放置好友永不触碰",
	Default = false,
	Callback = setSell,
})
Base:AddDropdown("SellRarity", {
	Text = "要出售的稀有度",
	Tooltip = "开始时未勾选任何项",
	Values = friendRarities,
	Default = {},
	Multi = true,
	Callback = function(picked)
		table.clear(sellOn)
		for name in pairs(ticked(picked)) do
			sellOn[name] = true
		end
	end,
})
Grow:AddToggle("Train", {
	Text = "自动训练",
	Tooltip = "每 0.62 秒激活一次哑铃。行程控制角色或你携带蛋时自动暂停",
	Default = false,
	Callback = setTrain,
})
Grow:AddToggle("Dumbells", {
	Text = "自动购买哑铃",
	Tooltip = "购买你能支付的最佳哑铃，并装备你拥有的最强哑铃",
	Default = false,
	Callback = setDumbell,
})
Grow:AddToggle("Upgrade", {
	Text = "自动升级",
	Tooltip = "已勾选升级中最便宜的。绝不使用 Robux 渠道",
	Default = false,
	Callback = setUpgrade,
})
Grow:AddDropdown("Upgrades", {
	Text = "要购买的升级",
	Tooltip = "刷取 = 地块等级（+2 槽），携带 = 每趟蛋数，速度 = 行走速度",
	Values = { "Farm", "Carry", "Speed" },
	Default = { "Farm", "Carry", "Speed" },
	Multi = true,
	Callback = function(picked)
		table.clear(upgOn)
		for name in pairs(ticked(picked)) do
			upgOn[name] = true
		end
	end,
})

-- the strip text is built on a plain thread (it reads game modules); a Heartbeat only copies it across
local strip, note, upNote = nil, "idle", ""
local stripAlive = true
task.spawn(function()
	while stripAlive do
		local d = data()
		local slots = Lib.Shared.getPlotSlots(d.BaseLevel)
		local lines = {
			{ "Cash", fmt(d.Cash) },
			{ "Strength", fmt(d.Strength) },
			{ "Stolen", stats.stolen },
			{ "Plot", ("%d/%d"):format(count(d.PlotFriends), slots) },
			{ "Hatched", stats.hatched },
			{ "Sold", stats.sold },
		}
		if crystalWatch then
			lines[#lines + 1] = { "Crystals", ("%d/%d"):format(#crystalsFound(), CRYSTAL_TOTAL) }
		end
		if upNote ~= "" then
			lines[#lines + 1] = { "Bought", upNote }
		end
		lines[#lines + 1] = { "Now", note }
		strip = lines
		task.wait(0.5)
	end
end)
local nextStrip = 0
table.insert(
	conns,
	RunService.Heartbeat:Connect(function()
		if pending.now then
			note, pending.now = pending.now, nil
		end
		if pending.up then
			upNote, pending.up = pending.up, nil
		end
		if pending.dumb then
			upNote, pending.dumb = pending.dumb, nil
		end
		local now = os.clock()
		if camSaved and not busy and now - camBusyEnd > 1 then
			unlockCamera()
		end
		if now < nextStrip or not strip then
			return
		end
		nextStrip = now + 0.5
		Window:SetStatus(strip)
	end)
)

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("StrengthForEggs", {})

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
	setFarm(false)
	setCrystal(false)
	setPlace(false)
	setHatch(false) -- hands the hatch animation back
	setEquip(false)
	setSell(false)
	setTrain(false)
	setUpgrade(false)
	setDumbell(false)
	stripAlive = false
	unpin()
	unlockCamera()
	pinCon:Disconnect()
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
	pcall(function()
		if holding() then
			bankHome(invN())
		end
	end)
end

Library:OnUnload(function()
	stopAll()
	getgenv().strengthEggsStop = nil
end)

getgenv().strengthEggsStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().strengthEggsStop = nil
end

log("ready: tick what you want, the status strip names what each loop is doing")
