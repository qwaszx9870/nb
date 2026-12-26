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

--[[ Strength to Grow Arms -- brainrot autofarm (86259628805375)

     FARM     : punch the walls open remotely, hop onto a spawned brainrot, grab it by uid,
                hop back to where you started, bank it at SafetyBase, repeat. Start it from
                your base. PickUpBrainrot is range-checked server-side now (20 studs from the
                brainrot), so the hop is unavoidable; the server also sweeps every second and
                returns anyone standing past an un-broken wall (dropping their carry). HitWall
                has no position check and carries its damage forward wall to wall, so one
                punch on the map's first wall from base clears the whole path -- the hop only
                ever lands behind broken walls. Carry holds ONE at a time (MaxCarryNum=1), so
                it's strictly grab -> bank -> grab.

     TARGET   : "Best available" ranks every live brainrot by the game's own
                getBrainrotGoldPerSecond (base value x mutation) and takes the richest;
                or pick a single AreaN to farm just that zone. "Min $/s" skips anything
                cheaper in Best mode. Areas 1-12 are map 1, 13-21 map 2, 22-30 map 3; only
                the map you're on can be picked up (the server refuses the others). An area
                that needs more than "Max punches" to open is benched for a minute -- the
                count comes from the damage your last punch actually did.

     CRYSTALS : "Collect crystals" makes every punch release the shards it earned and picks
                up everything in your drop folder from wherever you are. Each bank resets the
                walls, so the farm's re-punching pays crystals every cycle.

     COLLECT  : "Auto collect cash" banks the income from every brainrot on your plot on a
                timer. No gamepass -- it fires the game's own collect-all remote, which has
                no gamepass check (the pass only sells the convenience pad).
     TRAIN    : "Auto train" runs your best owned treadmill from wherever you are, hands
                empty. SetTreadmill/SetRunState have no position or tool check and the
                server pays strength every 0.5s off the two attributes alone (probed: +3.9e25
                per 4s on Treadmill_1, vs +4.5e25 holding a dumbbell), so it runs alongside
                the farm -- which unequips tools on every grab and would break a dumbbell.
     PLACE    : "Auto place best" hands the game its own PlaceMaxBrainrot, which sorts your
                inventory by $/s and fills empty slots + replaces weaker placed ones with
                your best. Only fires when the inventory changed, so it doesn't churn.

     HEADS UP : every bank resets all walls to full HP, so every cycle re-punches the path
                (0.5s server cooldown per punch). Deep areas need the strength to break
                their walls; the farm tells you when it can't.

     Executor only: the panel is WindUI, fetched with HttpGet, which Studio blocks.
     RightControl rolls it up to a bare Zegion pill, RightAlt hides it outright.
     Stop: getgenv().growArmsStop() ]]

-- config ---------------------------------------------------------------------
local CYCLE_WAIT = 0.2 -- beat between grab cycles when there's nothing to do
local GRAB_TIMEOUT = 3 -- give up on a pickup whose uid never lands in CarryFolder
-- (expired mid-flight, another player took it, or the server never saw you arrive)
local PRESS_GAP = 0.25 -- between pickup re-fires while parked on the brainrot. The first
-- fire waits this long too, so the server has your new position before it range-checks
local HOP_UP = 3 -- studs above the brainrot's spot to land the root
local PUNCH_MAX = 12 -- default for the "Max punches" box: punches (~0.5s apart) to open an
-- area's walls before benching it. Raise it to farm a deep area at ~0.5s a punch per cycle
local PUNCH_SPAM = 0.05 -- HitWall re-fire gap while waiting out the server's 0.5s punch
-- cooldown. Lower = lands closer to the 0.5s mark, at more wasted (harmless) calls
local BENCH = 60 -- seconds an area you couldn't punch open is skipped
local SHARD_BLOCKS = 500 -- mini-blocks reported per DropShard. The server pays one drop per
-- 20 and never more than the damage earned, so this just means "release all of it"
local SHARD_EVERY = 0.5 -- seconds between crystal pickup sweeps
local BANK_TIMEOUT = 2 -- give up on a deposit whose carry never clears / inventory never grows
local MIN_LIFE = 3 -- skip brainrots with fewer than this many seconds of life left, so the
-- one you pick survives the round trip to the server (it destroys expired data every 1s)
local SETTLE = 0.1 -- wait between the firetouchinterest begin/end pair
local CLEAR_CD = 0.6 -- server HitWallCD (0.5) plus margin: how long punch() keeps re-firing
-- before it starts counting CLEAR_TIMEOUT against a punch that never lands
local CLEAR_TIMEOUT = 1 -- how long to wait for a punch's HitWallTime / a bank's guard to replicate
local CLEAR_RETRIES = 3 -- clear attempts before pausing in a terminal clear_failed state
local MAP_FIRST = { 1, 13, 22 } -- first wall id per map; the game's Config derives the maps
-- from these exact ranges (1-12, 13-21, 22-30)

local COLLECT_EVERY = 3 -- seconds between cash sweeps. Collecting resets each brainrot's
-- accrual, so a short interval just banks income smoothly and keeps you under any storage cap
local PLACE_EVERY = 2 -- seconds between auto-place passes. Spends nothing; only does work
-- when the farm has added a new brainrot to your inventory
local TRAIN_CHECK = 3 -- seconds between re-asserting the treadmill run (stepping on/off a real
-- treadmill clears it) and re-picking your best owned treadmill

local KEY_TOGGLE = Enum.KeyCode.RightControl

-- The two game modules that own the remotes, by their real (Chinese) names:
--   获取脑红 : PickUpBrainrot / HitWall (fires BridgeNet on ReplicatedStorage.RemoteEvent)
--   脑红     : GetBrainrotConfigInfo / getBrainrotGoldPerSecond (pure config, client-safe)
local GRAB_MOD = "Manager_\232\142\183\229\143\150\232\132\145\231\186\162"
local VALUE_MOD = "Manager_\232\132\145\231\186\162"
--   跑步机   : SetTreadmill / SetRunState / GetTreadmillInfo / CheckTreadmill (treadmill)
local TREAD_MOD = "Manager_\232\183\145\230\173\165\230\156\186"

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")
local CollectionService = game:GetService("CollectionService")
local player = Players.LocalPlayer

if getgenv and getgenv().growArmsStop then
	getgenv().growArmsStop() -- re-running must not stack a second panel/loop
end

-- world ----------------------------------------------------------------------
-- A game LocalScript's _G is not the executor's; the game's synced clock lives on its own.
local gEnv = (getrenv and getrenv()._G) or _G
local function clientTime()
	if gEnv and gEnv.GetClientTime then
		local ok, t = pcall(gEnv.GetClientTime)
		if ok and t then
			return t
		end
	end
	return time() -- fallback; MIN_LIFE / CLEAR_CD margins absorb the skew
end

local firetouch = firetouchinterest

-- require the module and hand back its returned table; nil (not error) if unavailable so
-- the raw fallback can take over.
local function tryRequire(name)
	local inst = ReplicatedStorage:WaitForChild("ModuleScripts", 10)
	inst = inst and inst:FindFirstChild(name)
	if not inst then
		return nil
	end
	local ok, mod = pcall(require, inst)
	return ok and mod or nil
end

local grabMgr = tryRequire(GRAB_MOD)
local valueMgr = tryRequire(VALUE_MOD)
local treadMgr = tryRequire(TREAD_MOD)
local rawEvent = ReplicatedStorage:FindFirstChild("RemoteEvent") -- BridgeNet's one socket
-- \14 == \x0E: the captured BridgeNet compressed id for the 获取脑红 bridge (was \x18 in the
-- first dump). DUMP-VERSION ONLY -- it shifts on game updates, so it's a last resort behind the require,
-- and a FireServer here is never trusted as success: a raw grab only "counts" once the uid
-- actually lands in CarryFolder (see cycle()).
local rawActive = false
local function usingRaw()
	return not (grabMgr and grabMgr.PickUpBrainrot)
end

local function pickup(uid)
	if grabMgr and grabMgr.PickUpBrainrot then
		grabMgr:PickUpBrainrot(player, { uid = uid })
	elseif rawEvent then
		rawEvent:FireServer({ { "\14", { "PickUpBrainrot", { uid = uid } } } })
	end
end

local function hitWall(wall)
	if grabMgr and grabMgr.HitWall then
		grabMgr:HitWall(player, wall)
	elseif rawEvent then
		rawEvent:FireServer({ { "\14", { "HitWall", wall } } })
	end
end

-- Static, safe to cache: these don't get rebuilt on respawn.
local dataFolder = (function()
	local bf = workspace:WaitForChild("BrainrotFolder", 10)
	return bf and bf:WaitForChild("data", 10)
end)()
local safety = (function()
	local map = workspace:WaitForChild("Map", 10)
	return map and map:WaitForChild("SafetyBase", 10)
end)()

local pdata = player:WaitForChild("PlayerData", 10)
local ownBrainrot = pdata and pdata:WaitForChild("OwnBrainrot", 10)
local mapStat = pdata and pdata:WaitForChild("MapStat", 10)

-- CarryFolder is rebuilt on respawn, so it's reacquired every cycle rather than cached.
local function carryData()
	local tf = workspace:FindFirstChild("TerritoryFolder")
	local mine = tf and tf:FindFirstChild(player.Name)
	local cf = mine and mine:FindFirstChild("CarryFolder")
	return cf and cf:FindFirstChild("data")
end

-- farm -----------------------------------------------------------------------
-- Value = the game's own math. Spawned brainrots carry only name + mutates (no
-- goldPerSecond, no level), so the base has to come from the config; passing {name,mutates}
-- alone scores every one 0.
local function brainrotValue(name, mutates)
	if not (valueMgr and name) then
		return nil
	end
	local ok, info = pcall(function()
		return valueMgr:GetBrainrotConfigInfo(name)
	end)
	if not ok or not info or not info.goldPerSecond then
		return nil
	end
	local ok2, v = pcall(function()
		return valueMgr:getBrainrotGoldPerSecond({ goldPerSecond = info.goldPerSecond, mutates = mutates })
	end)
	return ok2 and v or nil
end

local function decodeMutates(raw)
	if not raw then
		return nil
	end
	local ok, v = pcall(HttpService.JSONDecode, HttpService, raw)
	return ok and v or nil
end

local function mapNow()
	return mapStat and mapStat.Value or 1
end

local function mapOf(areaIdx)
	return areaIdx <= 12 and 1 or areaIdx <= 21 and 2 or 3
end

-- A spawn's pos attribute is relative to its AreaBox (tagged, named AreaN) -- the same sum the
-- game's own client uses to place the model you'd walk up to.
-- Remembered per map, never re-read as an Instance: a far AreaBox streams out while you stand
-- at base, and requiring the live part made every brainrot in it vanish from the list after
-- the first few grabs. Keyed by map because the client parks the maps it isn't showing.
local boxPos = {} -- "map:AreaN" -> Vector3
local function areaPos(areaName)
	local m = mapNow()
	for _, box in ipairs(CollectionService:GetTagged("AreaBox")) do
		if box:IsA("BasePart") then
			boxPos[m .. ":" .. box.Name] = box.Position
		end
	end
	return boxPos[m .. ":" .. areaName]
end

-- Every live brainrot on the current map (the server refuses a pickup from any other), plus
-- a tally of why the rest were dropped -- the idle line prints it.
local function listBrainrots(target, minPerSec, benched)
	local out, skip = {}, { map = 0, pos = 0, bench = 0, dying = 0, cheap = 0 }
	if not dataFolder then
		return out, skip
	end
	local now = clientTime()
	local mapVal = mapNow()
	for _, areaFolder in ipairs(dataFolder:GetChildren()) do
		local areaName = areaFolder.Name
		local areaIdx = tonumber(areaName:match("Area(%d+)")) or 0
		local n = #areaFolder:GetChildren()
		local base = mapOf(areaIdx) == mapVal and areaPos(areaName)
		if mapOf(areaIdx) ~= mapVal then
			skip.map = skip.map + n
		elseif not base then
			skip.pos = skip.pos + n
		elseif (benched[areaName] or 0) > os.clock() then
			skip.bench = skip.bench + n
		else
			for _, sv in ipairs(areaFolder:GetChildren()) do
				local exp = sv:IsA("StringValue") and sv:GetAttribute("ExpTime")
				local rel = sv:GetAttribute("pos")
				if not (exp and (exp - now) >= MIN_LIFE and typeof(rel) == "Vector3") then
					skip.dying = skip.dying + 1
				else
					local name = sv:GetAttribute("brainrot")
					local mutates = decodeMutates(sv:GetAttribute("mutates"))
					local value = brainrotValue(name, mutates) or areaIdx -- fallback: rank by zone
					if target ~= "Best available" or value >= minPerSec then
						out[#out + 1] = {
							uid = sv.Name,
							area = areaName,
							areaIdx = areaIdx,
							pos = base + rel,
							name = name,
							mutates = mutates,
							value = value,
						}
					else
						skip.cheap = skip.cheap + 1
					end
				end
			end
		end
	end
	return out, skip
end

local function pickTarget(list, target)
	if target == "Best available" then
		local best
		for _, b in ipairs(list) do
			if not best or b.value > best.value or (b.value == best.value and b.areaIdx > best.areaIdx) then
				best = b
			end
		end
		return best
	end
	for _, b in ipairs(list) do
		if b.area == target then
			return b
		end
	end
	return nil
end

-- Your per-player wall state, replicated under Player.WallInfo as JSON. A wall that isn't
-- listed is another map's, which the server's sweep skips too.
local function wallHp(id)
	local wi = player:FindFirstChild("WallInfo")
	local sv = wi and wi:FindFirstChild("BlockWall" .. id)
	if not sv then
		return 0
	end
	local ok, w = pcall(HttpService.JSONDecode, HttpService, sv.Value)
	return ok and type(w) == "table" and tonumber(w.hp) or 0
end

-- One HitWall on the current map's first wall. The server clears the ResetWallInfo deposit
-- guard, then spends your strength on the first standing wall and carries what's left into
-- the next, with no position check. Gated on the replicated HitWallTime (server CD 0.5) so it
-- isn't dropped; true once the server stamped a new HitWallTime.
local function mapWalls()
	local m = mapNow()
	return MAP_FIRST[m] or 1, (MAP_FIRST[m + 1] or 31) - 1
end

-- Crystals. The server only spawns a wall's shards when the CLIENT reports broken mini-blocks
-- (DropShard: wall, count, pos), and caps the payout by the wall's real damage in 20% steps --
-- so over-reporting the count just releases everything your punches already earned, and a
-- remote punch that the client never animated still pays. Each bank resets the walls, so
-- every cycle's punches pay again. PickUpShard(uid) has no position check.
local crystals = false -- set by the Crystals toggle
local lastDmg -- damage one punch did, measured; nil until a punch left a wall standing

local function dropShards(wall)
	local char = player.Character
	local pos = char and char:GetPivot().Position or Vector3.zero -- only where the shards draw
	if grabMgr and grabMgr.DropShard then
		grabMgr:DropShard(player, wall, SHARD_BLOCKS, pos)
	elseif rawEvent then
		rawEvent:FireServer({ { "\14", { "DropShard", wall, SHARD_BLOCKS, pos } } })
	end
end

local function pickShard(uid)
	if grabMgr and grabMgr.PickUpShard then
		grabMgr:PickUpShard(player, uid)
	elseif rawEvent then
		rawEvent:FireServer({ { "\14", { "PickUpShard", uid } } })
	end
end

-- Fired every PUNCH_SPAM until the server stamps a new HitWallTime, rather than timed off the
-- last stamp: the server drops an early HitWall with a bare return (no toast, no penalty), so
-- spamming lands each punch on the first server frame past the 0.5s cooldown -- where waiting
-- out CLEAR_CD then a round trip ran ~0.7s a punch.
local function punch()
	local first, last = mapWalls()
	local hpBefore = {}
	for id = first, last do
		hpBefore[id] = wallHp(id)
	end
	local before = player:GetAttribute("HitWallTime")
	local t0, fired = os.clock(), -math.huge
	repeat
		if os.clock() - fired >= PUNCH_SPAM then
			fired = os.clock()
			hitWall("BlockWall" .. first)
		end
		task.wait()
	until player:GetAttribute("HitWallTime") ~= before or (os.clock() - t0) > CLEAR_CD + CLEAR_TIMEOUT
	if player:GetAttribute("HitWallTime") == before then
		return false
	end
	task.wait() -- the WallInfo values land with (or just behind) the attribute
	local dmg, standing = 0, false
	for id = first, last do
		local now = wallHp(id)
		if now < hpBefore[id] then
			dmg = dmg + (hpBefore[id] - now)
			if crystals then
				dropShards("BlockWall" .. id)
			end
		end
		standing = standing or now > 0
	end
	if standing and dmg > 0 then
		lastDmg = dmg -- a punch that broke everything left under-reports, so only trust these
	end
	return true
end

local function clearGuard()
	for _ = 1, CLEAR_RETRIES do
		if player:GetAttribute("ResetWallInfo") == nil then
			return true
		end
		punch()
	end
	return player:GetAttribute("ResetWallInfo") == nil
end

-- AreaN sits just past BlockWallN, so reaching it needs every wall from the map's first to N
-- down -- otherwise the server's 1s sweep returns you to base and drops the carry.
local function pathOpen(areaIdx)
	for id = MAP_FIRST[mapNow()] or 1, areaIdx do
		if wallHp(id) > 0 then
			return false
		end
	end
	return true
end

-- Punches still needed, from the measured damage; nil until a punch has been measured.
local function punchesNeeded(areaIdx)
	if not lastDmg then
		return nil
	end
	local hp = 0
	for id = MAP_FIRST[mapNow()] or 1, areaIdx do
		hp = hp + wallHp(id)
	end
	return math.ceil(hp / lastDmg)
end

-- Returns (open, punchesNeeded). Refuses up front, without spending the punches, when the
-- measured damage says it can't make it inside maxPunches.
local function openPath(areaIdx, maxPunches)
	for _ = 1, maxPunches do
		if pathOpen(areaIdx) then
			return true
		end
		local need = punchesNeeded(areaIdx)
		if need and need > maxPunches then
			return false, need
		end
		punch()
	end
	return pathOpen(areaIdx), punchesNeeded(areaIdx)
end

-- SafetyBase.Touched returns early while ResetWallInfo is set, so a leftover guard (a prior
-- clear_failed, or ordinary play) must be dropped before a deposit will register at all.
local function ensureCleared()
	if player:GetAttribute("ResetWallInfo") == nil then
		return true
	end
	return clearGuard()
end

-- Deposit the one carried brainrot. Returns (banked, why). Confirms by the world: carry
-- empties AND the inventory string changes. hopFallback is the R2 escape if firetouchinterest can't
-- reach SafetyBase.Touched -- SafetyBase (z ~= -898) is behind every wall, so a hop there
-- crosses nothing and can't trip the teleport-back; the pre-hop pivot is restored after.
local function bank(cd, hopFallback)
	if not (cd and safety and ownBrainrot) then
		return false, "no_handles"
	end
	-- A pre-existing guard would swallow the touch silently; clear it first (finding: rerun
	-- after clear_failed couldn't recover a carry).
	if not ensureCleared() then
		return false, "clear_failed"
	end

	-- Reacquire per action: a respawn mid-cycle invalidates head. Returns (ok, reason) so a
	-- respawn reads as the transient no_head, not a terminal bank_failed.
	local function touchAndConfirm(doTouch)
		local char = player.Character
		local head = char and char:FindFirstChild("Head")
		if not head then
			return false, "no_head"
		end
		local before = ownBrainrot.Value
		local ok = pcall(doTouch, char, head) -- PivotTo/firetouch on a dying character can throw
		if not ok then
			return false, "no_head" -- the character went away under us; retry on the fresh one
		end
		local t0 = os.clock()
		repeat
			task.wait()
		until (#cd:GetChildren() == 0 and ownBrainrot.Value ~= before) or (os.clock() - t0) > BANK_TIMEOUT
		if #cd:GetChildren() == 0 and ownBrainrot.Value ~= before then
			return true, "ok"
		end
		return false, "bank_failed"
	end

	local banked, why = false, "bank_failed"
	if firetouch then
		banked, why = touchAndConfirm(function(_, head)
			firetouch(head, safety, 0)
			task.wait(SETTLE)
			firetouch(head, safety, 1)
		end)
	end
	if not banked and why ~= "no_head" and hopFallback then
		banked, why = touchAndConfirm(function(char)
			local orig = char:GetPivot()
			char:PivotTo(CFrame.new(safety.Position + Vector3.new(0, 5, 0)))
			task.delay(SETTLE + 0.1, function()
				-- Restore only the SAME character we hopped; a respawn during the confirm wait
				-- would otherwise fling the fresh character to the old one's spot.
				if player.Character == char then
					pcall(function()
						char:PivotTo(orig)
					end)
				end
			end)
		end)
	end
	-- no_head -> transient retry; bank_failed -> handled by caller. The guard the bank just set
	-- is cleared by the next cycle's openPath punch, which it needs anyway (walls reset too).
	return banked, why
end

-- gui ------------------------------------------------------------------------
-- ponytail: no hand-rolled widget kit. Topbar, icon, bubble, live game name and the shade
-- live in panel.lua, so a restyle is one file. Fetched here rather than installed by the
-- loader, so this file still pastes and runs on its own.
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()

local Window, WindUI = panel({
	game = "Strength to Grow Arms", -- fallback until the live name lands
	folder = "GrowArms", -- renaming it later orphans configs already saved in-game
	size = UDim2.fromOffset(460, 400),
	key = KEY_TOGGLE,
})
if not Window then
	return -- panel.lua already said why
end

local Tab = Window:Tab({ Title = "主功能", Icon = "solar:home-2-bold" })
local farmCard =
	Tab:Section({ Title = "刷取", Desc = "Grab by uid, bank at base", Icon = "solar:magnet-bold", Box = true, BoxBorder = true, Opened = true })

-- state written by the controls
local target = "Best available"
local minPerSec = 0
local hopFallback = false
local maxPunches = PUNCH_MAX
local farming = false
local gen = 0
local count = 0

local statusRow, lastRow, countRow

local function say(msg)
	if statusRow then
		statusRow:SetDesc(msg)
	end
end

-- F9 is where "it does nothing" gets answered, so mirror the panel status there -- throttled,
-- because it's called every cycle.
local lastLog = 0
local function logf(reason)
	if os.clock() - lastLog >= 5 then
		lastLog = os.clock()
		print(("[growarms] %s | banked=%d target=%s"):format(reason, count, tostring(target)))
	end
end

-- no_head / no_handles are a respawn in progress, not a real refusal -- retry, don't stop.
local function isTransient(why)
	return why == "no_head" or why == "no_handles"
end

-- Target = Best available, or a single zone. Areas 1-12 map 1, 13-21 map 2, 22-30 map 3.
local zoneValues = { "Best available" }
for i = 1, 30 do
	zoneValues[#zoneValues + 1] = "Area" .. i
end

farmCard:Dropdown({
	Title = "目标",
	Desc = "Best $/s anywhere, or one specific zone",
	Values = zoneValues,
	Value = "Best available",
	Callback = function(picked)
		target = picked
	end,
})

farmCard:Input({
	Title = "最低 $/秒",
	Desc = "Best mode only: skip brainrots worth less than this",
	Value = "0",
	Placeholder = "0",
	Callback = function(v)
		minPerSec = tonumber((v or ""):gsub("[%$,%s]", "")) or 0
	end,
})

farmCard:Input({
	Title = "最大出拳数",
	Desc = "Per grab, ~0.5s each. An area needing more is skipped; raise it to farm deeper",
	Value = tostring(PUNCH_MAX),
	Placeholder = tostring(PUNCH_MAX),
	Callback = function(v)
		maxPunches = math.max(1, math.floor(tonumber(v) or PUNCH_MAX))
	end,
})

-- Sweeps DropFolder/<you> on a beat, and makes every punch (the farm's included) release the
-- shards it earned. Punches of your own by hand drop them too; this just picks them up.
local shardGen = 0
farmCard:Toggle({
	Title = "收集水晶",
	Desc = "Grab the shards walls drop when punched -- from anywhere",
	Value = false,
	Callback = function(state)
		shardGen = shardGen + 1
		crystals = state
		if not state then
			return
		end
		local mine = shardGen
		task.spawn(function()
			while crystals and shardGen == mine do
				pcall(function()
					local df = workspace:FindFirstChild("DropFolder")
					local mineF = df and df:FindFirstChild(player.Name)
					for _, v in ipairs(mineF and mineF:GetChildren() or {}) do
						pickShard(v.Name)
					end
				end)
				task.wait(SHARD_EVERY)
			end
		end)
	end,
})

farmCard:Toggle({
	Title = "存入传送回退",
	Desc = "If firetouch can't bank, briefly drop onto SafetyBase instead (behind all walls, safe)",
	Value = false,
	Callback = function(state)
		hopFallback = state
	end,
})

-- The one moving part. Generation counter so off-then-on inside one interval can't leave
-- the old thread running alongside the new one.
local farmToggle
farmToggle = farmCard:Toggle({
	Title = "刷取大脑轮盘",
	Desc = "punch path, hop, grab, hop home, bank. Start at your base",
	Value = false,
	Callback = function(state)
		farming = state
		if not state then
			return -- off-click: the running loop sees farming=false and exits
		end
		if not ((grabMgr and grabMgr.PickUpBrainrot) or rawEvent) or not dataFolder or not safety then
			farmToggle:Set(false)
			WindUI:Notify({ Title = "力量长手臂", Content = "Couldn't resolve the game's remotes/folders -- see F9.", Image = "x" })
			warn("[growarms] missing: grabMgr/rawEvent/BrainrotFolder/SafetyBase -- cannot farm")
			return
		end

		local char = player.Character
		if not char then
			farmToggle:Set(false)
			say("no character yet -- try again after you spawn")
			return
		end

		gen = gen + 1
		local mine = gen
		-- ponytail: home is wherever you stood when you switched it on; add a "set home" button
		-- if people start it from past a wall
		local home = char:GetPivot()
		local benched = {} -- area -> os.clock() it may be tried again
		rawActive = usingRaw()
		local validated = false -- first confirmed bank proves the deposit path works live
		local rawProven = false -- first confirmed GRAB proves the raw \x0E id is still right
		say(rawActive and "started (raw \\x0E fallback -- unverified until first grab)" or "started")

		task.spawn(function()
			local rawFails = 0
			local function bumpCount()
				count = count + 1
				if countRow then
					countRow:SetDesc(tostring(count))
				end
			end

			while farming and gen == mine do
				local stop, wait = false, CYCLE_WAIT
				-- One pcall around the whole cycle: a respawn can invalidate a handle mid-wait
				-- and indexing it throws; that must pause-and-retry, not kill the worker with
				-- the toggle stuck on.
				local ok, err = pcall(function()
					local cd = carryData()
					if not cd then
						say("paused: no CarryFolder yet (respawning?)")
						wait = 0.5
						return
					end

					-- preflight: a leftover carry makes every pickup fail at MaxCarryNum=1
					if #cd:GetChildren() > 0 then
						local banked, why = bank(cd, hopFallback)
						if banked then
							bumpCount()
						elseif isTransient(why) then
							wait = 0.5
							return
						else
							say(("stopped: couldn't bank a leftover carry (%s) -- %d banked"):format(why, count))
							logf("preflight " .. why)
							stop = true
							return
						end
					end

					local list, skip = listBrainrots(target, minPerSec, benched)
					local tgt = pickTarget(list, target)
					if not tgt then
						local why = ("%d ok (none in %s), %d other map, %d area unseen, %d benched, %d expiring, %d under min $/s"):format(
							#list, tostring(target), skip.map, skip.pos, skip.bench, skip.dying, skip.cheap)
						say(("idle -- %s (%d banked)"):format(why, count))
						logf("idle: " .. why)
						return
					end

					local open, need = openPath(tgt.areaIdx, maxPunches)
					if not open then
						benched[tgt.area] = os.clock() + BENCH
						local why = need and ("needs ~%d punches, max is %d"):format(need, maxPunches) or "punches aren't landing"
						say(("%s: %s -- skipping it %ds"):format(tgt.area, why, BENCH))
						logf("walls closed to " .. tgt.area .. " (" .. why .. ")")
						return
					end

					-- Park on it and re-fire on a beat: the server range-checks against where it
					-- last saw you, so the first press waits PRESS_GAP for the hop to replicate.
					local spot = CFrame.new(tgt.pos + Vector3.new(0, HOP_UP, 0))
					local t0, pressed = os.clock(), os.clock()
					local got
					repeat
						local char = player.Character
						if char then
							char:PivotTo(spot)
						end
						if os.clock() - pressed >= PRESS_GAP then
							pressed = os.clock()
							pickup(tgt.uid)
						end
						task.wait()
						local c = carryData()
						got = c and c:FindFirstChild(tgt.uid)
					until got or (os.clock() - t0) > GRAB_TIMEOUT
					-- Home before banking, hit or miss: the bank resets every wall, and the 1s sweep
					-- returns anyone left standing past one.
					if player.Character then
						player.Character:PivotTo(home)
					end

					local nowCd = carryData()
					if not (nowCd and nowCd:FindFirstChild(tgt.uid)) then
						-- a raw fallback that can't even grab = the \x0E id has almost certainly
						-- moved; the grab (not the bank) is what proves it, so gate on rawProven.
						if rawActive and not rawProven then
							rawFails = rawFails + 1
							if rawFails >= 3 then
								say("stopped: raw \\x0E fallback isn't landing grabs -- the game's remote id likely changed.")
								WindUI:Notify({ Title = "力量长手臂", Content = "Raw fallback failed -- needs a fresh spy of the RemoteEvent id.", Image = "x" })
								logf("raw grab_failed x" .. rawFails)
								stop = true
								return
							end
						end
						say(("grab_failed on %s -- retrying (%d banked)"):format(tostring(tgt.name), count))
						logf("grab_failed " .. tostring(tgt.name))
						return
					end
					rawProven, rawFails = true, 0 -- the grab landed: the dispatch path is good

					local banked, why = bank(nowCd, hopFallback)
					if banked then
						validated = true
						bumpCount()
						if lastRow then
							local mut = tgt.mutates and (" [" .. table.concat(tgt.mutates, ",") .. "]") or ""
							lastRow:SetDesc(("%s%s @ %s = $%s"):format(tostring(tgt.name), mut, tgt.area, tostring(tgt.value)))
						end
						say(("banked %s (%d total)"):format(tostring(tgt.name), count))
						logf("banked " .. tostring(tgt.name))
					elseif isTransient(why) then
						wait = 0.5
					elseif why == "bank_failed" and not validated then
						-- the live self-test failed on the very first deposit
						say("stopped: bank not confirmed. Try enabling 'Bank hop fallback'.")
						WindUI:Notify({ Title = "力量长手臂", Content = "SafetyBase touch didn't bank -- enable the hop fallback and retry.", Image = "x" })
						logf("bank_failed (first)")
						stop = true
					elseif why == "clear_failed" then
						say(("stopped: deposit guard wouldn't clear (clear_failed) -- %d banked"):format(count))
						logf("clear_failed")
						stop = true
					else
						say(("%s on %s -- retrying (%d banked)"):format(why, tostring(tgt.name), count))
						logf(why .. " " .. tostring(tgt.name))
					end
				end)

				if not ok then
					say("cycle error (respawn?) -- see F9")
					warn("[growarms] cycle error:", err)
					wait = 0.5
				end
				if stop then
					farmToggle:Set(false)
					break
				end
				task.wait(wait)
			end

			if gen == mine then
				say(("stopped -- %d banked"):format(count))
			end
		end)
	end,
})

statusRow = farmCard:Paragraph({ Title = "状态", Desc = "idle" })
lastRow = farmCard:Paragraph({ Title = "最后抓取", Desc = "nothing yet" })
countRow = farmCard:Paragraph({ Title = "已存入", Desc = "0" })

if not firetouch then
	WindUI:Notify({ Title = "力量长手臂", Content = "No firetouchinterest -- banking needs the hop fallback toggle.", Image = "x" })
end

-- plot -----------------------------------------------------------------------
-- Two independent remote-spam loops on valueMgr (脑红). Both are gamepass-free: the server's
-- OneClickGetAllBrainrotIncomeGold and PlaceMaxBrainrot handlers have no gamepass check and
-- no cooldown -- the gamepass only sells the convenience pad in the UI. Own generation
-- counters so off-then-on inside one interval can't leave a second thread running.
local plotCard =
	Tab:Section({ Title = "地块", Desc = "Collect income + place your best", Icon = "solar:home-smile-bold", Box = true, BoxBorder = true, Opened = true })

local collecting, collectGen = false, 0
local placing, placeGen = false, 0
local MAX_FAILS = 5 -- consecutive pcall failures before a loop gives up and untoggles itself

-- Both methods must exist on the module, not just the module -- a game update could rename
-- or drop one, and an unguarded call would then fail silently forever inside the pcall.
local function needValueMgr(toggle, method)
	if valueMgr and type(valueMgr[method]) == "function" then
		return true
	end
	toggle:Set(false)
	WindUI:Notify({ Title = "力量长手臂", Content = "The game's plot module changed -- " .. method .. " unavailable (see F9).", Image = "x" })
	warn("[growarms] valueMgr." .. method .. " missing -- feature unavailable")
	return false
end

-- Shared loop body: fire on a beat, auto-disable after MAX_FAILS consecutive errors so a
-- broken remote surfaces instead of retrying in silence. `fire` returns true if it did work.
local function spamLoop(isOn, myGen, genOf, interval, toggle, label, fire)
	task.spawn(function()
		local fails = 0
		while isOn() and genOf() == myGen do
			local ok = pcall(fire)
			if ok then
				fails = 0
			else
				fails = fails + 1
				if fails >= MAX_FAILS then
					warn("[growarms] " .. label .. " disabled after " .. fails .. " errors")
					toggle:Set(false)
					break
				end
			end
			task.wait(interval)
		end
	end)
end

local collectToggle
collectToggle = plotCard:Toggle({
	Title = "自动收钱",
	Desc = "Banks all placed-brainrot income every " .. COLLECT_EVERY .. "s (no gamepass needed)",
	Value = false,
	Callback = function(state)
		collectGen = collectGen + 1 -- bump on every call so a stale sleeping loop dies on off too
		collecting = state
		if not state or not needValueMgr(collectToggle, "OneClickGetAllBrainrotIncomeGold") then
			return
		end
		local mine = collectGen
		spamLoop(function()
			return collecting
		end, mine, function()
			return collectGen
		end, COLLECT_EVERY, collectToggle, "auto collect", function()
			valueMgr:OneClickGetAllBrainrotIncomeGold(player)
		end)
	end,
})

local placeToggle
placeToggle = plotCard:Toggle({
	Title = "自动放置最佳",
	Desc = "Fills empty slots and replaces weaker ones with your highest $/s brainrots",
	Value = false,
	Callback = function(state)
		placeGen = placeGen + 1
		placing = state
		if not state or not needValueMgr(placeToggle, "PlaceMaxBrainrot") then
			return
		end
		local mine = placeGen
		-- PlaceMaxBrainrot re-settles every slot on each call, so only fire when the inventory
		-- actually changed (a new brainrot was banked) -- otherwise it churns server state and
		-- spams the tutorial warning every interval for nothing.
		local lastInv
		spamLoop(function()
			return placing
		end, mine, function()
			return placeGen
		end, PLACE_EVERY, placeToggle, "auto place", function()
			local inv = ownBrainrot and ownBrainrot.Value
			if inv and inv ~= lastInv then
				lastInv = inv
				valueMgr:PlaceMaxBrainrot(player)
			end
		end)
	end,
})

-- train ----------------------------------------------------------------------
-- Server state, not a loop of calls: the two attributes ARE the training, so teardown has to
-- clear them or a closed panel keeps you "running" (harmless, but not what off means).
local trainCard =
	Tab:Section({ Title = "训练", Desc = "Treadmill strength, from anywhere", Icon = "solar:dumbbell-large-bold", Box = true, BoxBorder = true, Opened = true })

local training, trainGen = false, 0
local trainRow

-- Highest-Add treadmill CheckTreadmill says you may use (owned, or VIP for Treadmill_Vip).
-- An unowned one would still "run" but at x1, so ownership is the filter, not the name.
local function bestTreadmill()
	local best, bestAdd
	local ok, all = pcall(treadMgr.GetTreadmillInfo, treadMgr)
	for name, info in pairs(ok and type(all) == "table" and all or {}) do
		local okOwn, own = pcall(treadMgr.CheckTreadmill, treadMgr, player, name)
		local add = type(info) == "table" and tonumber(info.Add) or 0
		if okOwn and own and (not bestAdd or add > bestAdd) then
			best, bestAdd = name, add
		end
	end
	return best or "Treadmill_1", bestAdd or 1
end

local function stopTraining()
	if treadMgr and player:GetAttribute("RunState") then
		pcall(treadMgr.SetTreadmill, treadMgr, player, nil)
		pcall(treadMgr.SetRunState, treadMgr, player, nil)
	end
end

local trainToggle
trainToggle = trainCard:Toggle({
	Title = "自动训练",
	Desc = "Runs your best treadmill without standing on it or holding anything",
	Value = false,
	Callback = function(state)
		trainGen = trainGen + 1
		training = state
		if not state then
			stopTraining()
			return
		end
		if not (treadMgr and type(treadMgr.SetRunState) == "function") then
			trainToggle:Set(false)
			WindUI:Notify({ Title = "力量长手臂", Content = "The game's treadmill module changed -- see F9.", Image = "x" })
			warn("[growarms] treadMgr.SetRunState missing -- auto train unavailable")
			return
		end
		local mine = trainGen
		task.spawn(function()
			while training and trainGen == mine do
				pcall(function()
					local name, add = bestTreadmill()
					if player:GetAttribute("Treadmill") ~= name or not player:GetAttribute("RunState") then
						treadMgr:SetTreadmill(player, name)
						treadMgr:SetRunState(player, true)
						print(("[growarms] training on %s (x%s)"):format(name, tostring(add)))
					end
					if trainRow then
						trainRow:SetDesc(("%s (x%s)"):format(name, tostring(add)))
					end
				end)
				task.wait(TRAIN_CHECK)
			end
		end)
	end,
})
trainRow = trainCard:Paragraph({ Title = "跑步机", Desc = "off" })

-- close ----------------------------------------------------------------------
-- The red topbar button destroys the window after WindUI's own confirm; teardown hangs off
-- OnDestroy, and the stop hook shares it. ponytail: rerun to come back.
local function shutdown()
	if training then
		stopTraining()
	end
	farming, collecting, placing, crystals, training = false, false, false, false, false
	gen, collectGen, placeGen, shardGen, trainGen = gen + 1, collectGen + 1, placeGen + 1, shardGen + 1, trainGen + 1 -- orphan any running loop
end

Window:OnDestroy(function()
	shutdown()
	if getgenv then
		getgenv().growArmsStop = nil
	end
end)

if getgenv then
	getgenv().growArmsStop = function()
		shutdown()
		pcall(function()
			Window:Destroy()
		end)
		getgenv().growArmsStop = nil
	end
end
