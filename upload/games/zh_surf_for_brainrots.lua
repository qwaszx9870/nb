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

--[[ Surf for Brainrots -- Surf for Brainrots (98916904742148)

     RARITY     : tick which lucky blocks are worth a trip. This is the only "where"
                  control the game needs -- each of the ten islands spawns ONE rarity
                  (workspace.Map.SpawnParts is literally Common..Transcendent, one
                  folder each), so ticking a rarity IS ticking its zone. The farm
                  teleports to the block, never to the island, so there is nothing a
                  separate zone list could say that this doesn't.
                  Exclusives are the one exception -- a world mutation can drop one on
                  any island -- which is why they get their own tick.
     AUTO FARM  : steal matching blocks BEST FIRST, teleporting back to your plot after
                  each one before going out for the next. Nothing is placed and nothing
                  is opened.

                  There is NO trip back to base here, because there is nothing at base
                  to make the trip for. This game has no bank: no deposit pad, no stow
                  prompt -- the only prompts on a plot are each stand's Place, Sell and
                  Pick Up. A stolen block is in Inventory.Friends the instant the steal
                  lands (it's where the gift and sell screens look up what you're
                  holding), and it floats over your head until you Place it on a stand
                  or Drop it. Held and banked are the same state. The tutorial's "Run
                  back to base!" step is just walking home so you can Place.

                  So the farm fills the carry and parks at your plot -- capacity is
                  CarryLevel + 1, hard max 9. AUTO UPGRADE CARRY is the only lever that
                  raises it; the only way to empty it is to place or open some yourself.
                  It re-tests every 10s and picks straight up when you free a slot.

                  AUTO FARM and SNIPE OG+ are meant to run together. They share one
                  claim on the character, so whichever gets there first drives and the
                  other waits its turn -- they can't teleport each other mid-grab.
     SNIPE OG+  : listens on Live.Friends.ChildAdded and goes the moment an OG, Divine,
                  Transcendent or Exclusive appears. Those tiers spawn on a timer rather
                  than continuously (the island signs read "OG in 08:11"), so the farm's
                  own sweep can miss the window -- this doesn't. Works with AUTO FARM
                  off; it ignores the rarity ticks and the carry only.
     COLLECT    : touches every EARNING cash pad on your plot on a 5s beat, through
                  firetouchinterest, so it reaches every floor you own without moving
                  you. This is the Auto Collect gamepass, done by hand. Pads on floors
                  you haven't bought are skipped -- touching one asks to buy the floor
                  rather than paying out.
     SPEED      : Upgrade Speed 5 then Upgrade Speed -- bulk first, single mops up the
                  remainder. Speed is also the rebirth gate, so this feeds REBIRTH.
     BOOST/CARRY: Upgrade Boost (100 levels), Upgrade Carry Limit (8 levels, +1 block
                  per trip each). Both spend cash, so they run on a slow beat.
     REBIRTH    : fires only when Speed + PermSpeedBonus clears the next tier's
                  SpeedRequirement, read live off the game's own Rebirths table. Blind
                  spam would just be refused forty times a minute.

     Every rarity, mutation, price and requirement is REQUIRED off the game's own
     modules, never copied -- SharedModules.Shared and SharedModules.Database. An
     update that adds a tier or a mutation is picked up with no edit here.

     Executor only: the panel is WindUI, fetched with HttpGet, which Studio blocks.
     RightControl rolls it up to a bare Zegion pill and back; RightAlt hides it outright.
     Stop: getgenv().surfRotsStop() ]]

-- config ---------------------------------------------------------------------
local SETTLE = 4 -- ping multiples to wait after a TP before trusting the new position;
-- raise it if grabs time out on an island you've only just arrived at
local POLL = 0.2 -- beat between re-reads while waiting on the world
local DWELL = 1 -- seconds between sweeps
local GRAB_TIMEOUT = 3 -- seconds of firing one Steal prompt before calling it refused
local FIRE_EVERY = 0.2 -- beat between prompt fires inside one grab. NOT every frame:
-- the server answers a refused steal with an on-screen notification, so a frame-rate
-- loop buries the screen in "Reached maximum Carry Limit" at 60 a second. The prompt's
-- HoldDuration is 0.1, so this is still far faster than it needs to be
local GRAB_FAILS = 2 -- refusals in a row that mean the carry is full rather than that we
-- lost a race. The backstop for the notification below, in case its wording changes
local FULL_WAIT = 10 -- seconds before re-testing a full carry; each test costs two
-- refused grabs at GRAB_TIMEOUT apiece, so there's no point doing it on the DWELL beat
local DOOMED = 2 -- skip a block with fewer than this many seconds left on its despawn
-- timer -- the trip costs more than that and the grab would time out on an empty island
local SNIPE_WAIT = 6 -- seconds a sniped block is re-attempted while the farm holds the
-- character; blocks live ~100s, so there is room to queue behind one sweep

local COLLECT_EVERY = 5 -- seconds between cash pad sweeps
local SPEED_EVERY = 1 -- seconds between speed rounds; the server refuses when broke
local BOOST_EVERY = 3 -- seconds between boost attempts; this one spends money
local CARRY_EVERY = 5 -- seconds between carry attempts; so does this one, in millions
local REBIRTH_EVERY = 5 -- seconds between rebirth checks
local DATA_STALE = 3 -- seconds a Data: Get result is reused for. Every loop wants
-- CarryLevel or Cash and it's a RemoteFunction round trip, so it's read once and shared
local KEY_TOGGLE = Enum.KeyCode.RightControl

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")
local player = Players.LocalPlayer
local ping = game:GetService("Stats").Network.ServerStatsItem["Data Ping"]

if getgenv and getgenv().surfRotsStop then
	getgenv().surfRotsStop() -- re-running must not stack a second panel/loop
end

local SharedModules = ReplicatedStorage:WaitForChild("SharedModules")
local Remotes = SharedModules:WaitForChild("Network"):WaitForChild("Remotes")
local Live = workspace:WaitForChild("Live")
local Friends = Live:WaitForChild("Friends")

local UpgradeSpeed = Remotes:WaitForChild("Upgrade Speed")
local UpgradeSpeed5 = Remotes:WaitForChild("Upgrade Speed 5")
local UpgradeBoost = Remotes:WaitForChild("Upgrade Boost")
local UpgradeCarry = Remotes:WaitForChild("Upgrade Carry Limit")
local Rebirth = Remotes:WaitForChild("Rebirth")
local DataGet = Remotes:WaitForChild("Data: Get")
local Notify = Remotes:WaitForChild("Send Notification")

-- The game's own tables. Requiring beats copying: RarityOrders decides what "OG or
-- higher" means, Friends is 200+ entries and grows every update, and Rebirths is the
-- forty-tier speed ladder. None of it is worth keeping a second copy of in sync.
local Shared, Database
pcall(function()
	Shared = require(SharedModules.Shared)
	Database = require(SharedModules.Database)
end)
if not (Shared and Database) then
	return warn("[surfrots] SharedModules didn't load -- wrong game?")
end

local FriendsDB = Database.Friends
local Rebirths = Database.Rebirths

local say = function() end -- replaced by the panel below

-- world ----------------------------------------------------------------------
-- Rarity ladder, ascending, straight off the game's ordering table. Doubles as the
-- dropdown's list and as the sort key, so a tier added by an update shows up in both.
local RARITIES = {}
for rarity in pairs(Shared.RarityOrders) do
	table.insert(RARITIES, rarity)
end
table.sort(RARITIES, function(a, b)
	return Shared.RarityOrders[a] < Shared.RarityOrders[b]
end)

-- "OG or higher" as the game itself orders it: OG 9, Divine 10, Transcendent and
-- Exclusive 11. Named rather than written as 9 so it tracks a re-ordering.
local SNIPE_FLOOR = Shared.RarityOrders.OG

-- A spawned block carries an ID attribute keyed into Database.Friends. The name index
-- is the fallback for one that hasn't had its attributes replicated yet -- the model is
-- named for its display name, which is unique across the table.
local byName = {}
for _, entry in pairs(FriendsDB) do
	if entry.Name then
		byName[entry.Name] = entry
	end
end

local function friendData(model)
	local id = model:GetAttribute("ID")
	return (id and FriendsDB[tostring(id)]) or byName[model.Name]
end

local function hrp()
	local char = player.Character or player.CharacterAdded:Wait()
	return char:WaitForChild("HumanoidRootPart", 10)
end

-- Teleport is instant client-side; the server needs a round trip or two before it
-- agrees you're there, and streaming leaves you paused with nothing loaded around you.
-- The game teleports you the same way on spawn (StarterCharacterScripts.Spawn To Plot
-- writes HumanoidRootPart.CFrame outright), so there is nothing here it doesn't do.
local function tp(pos)
	local root = hrp()
	if not root then
		return false
	end
	root.CFrame = typeof(pos) == "Vector3" and CFrame.new(pos) or pos
	task.wait((ping:GetValue() * SETTLE) / 1000)
	while player.GameplayPaused do
		task.wait(POLL)
	end
	return true
end

local function myPlot()
	for _, plot in ipairs(workspace:WaitForChild("Plots"):GetChildren()) do
		local owner = plot:FindFirstChild("owner")
		if owner and owner.Value == player.Name then
			return plot
		end
	end
end

-- One shared read of the server's copy of you. Cash, CarryLevel, Speed and Rebirth are
-- wanted by four different loops on four different beats; without the cache they'd be
-- four RemoteFunction round trips a second between them.
local dataCache, dataAt = nil, 0

local function stats()
	if dataCache and os.clock() - dataAt < DATA_STALE then
		return dataCache
	end
	local ok, result = pcall(function()
		return DataGet:InvokeServer(player)
	end)
	if ok and typeof(result) == "table" then
		dataCache, dataAt = result, os.clock()
	end
	return dataCache
end

-- value ----------------------------------------------------------------------
-- Every lucky block is MoneyPerSecond 0 -- the payout is whatever it opens into -- so
-- rarity is the whole score, with the mutation multiplier as a tiebreak inside a tier.
-- getMutationMulti is the game's own: it stacks the base mutation with the event ones.
local function worth(model, entry)
	entry = entry or friendData(model)
	if not entry then
		return 0
	end
	local events = {}
	pcall(function()
		events = HttpService:JSONDecode(model:GetAttribute("event_mutations") or "[]")
	end)
	local mult = Shared.getMutationMulti(model:GetAttribute("mutation"), events) or 1
	return (Shared.RarityOrders[entry.Rarity] or 0) + (mult - 1) / 100
end

-- Seconds left before the server despawns it. Every spawned block carries `timer` as an
-- absolute server time, which is what the game's own Friends Timer script counts down.
local function lifeLeft(model)
	local timer = model:GetAttribute("timer")
	return timer and timer - workspace:GetServerTimeNow() or math.huge
end

-- Stealing does NOT reparent the block -- it stays in Live.Friends and gains CarryOwner,
-- which is how the game's own CarryFloat finds what to float over your head. So this one
-- attribute is both "is it still up for grabs" and "did my grab land".
local function heldCount()
	local n = 0
	for _, model in ipairs(Friends:GetChildren()) do
		if model:GetAttribute("CarryOwner") == player.UserId then
			n += 1
		end
	end
	return n
end

-- The carry limit announces itself. A steal the server turns down comes back as a
-- Send Notification reading "Reached maximum Carry Limit", which beats every way of
-- inferring it: no Data: Get round trip to go stale, no counting refused grabs, and it
-- lands on the FIRST rejection instead of after two full timeouts.
-- Cleared by the farm on a timer rather than by watching the held count, so freeing a
-- slot needs no bookkeeping here -- one refused grab every FULL_WAIT is the re-test.
local carryFull = false

local notifyConn = Notify.OnClientEvent:Connect(function(msg)
	if typeof(msg) == "string" and msg:find("Carry Limit") then
		carryFull = true
	end
end)

-- Home. There is no bank here, but a block on your head is stealable in the open and
-- your plot is where you'd place or open it, so the farm comes back between grabs.
local function goHome()
	local plot = myPlot()
	local base = plot and plot:FindFirstChild("Base")
	local pad = base and base:FindFirstChild("Teleport")
	if not pad then
		return false
	end
	return tp(pad.WorldCFrame)
end

-- The farm and the sniper both drive the character; let them run at once unclaimed and
-- they teleport each other mid-prompt and both time out. Returns whether it RAN, not
-- whether it succeeded -- a throw mid-sweep is the normal case (blocks despawn and
-- indexing a dead model errors) and the caller should carry on.
local busy = false

local function claim(fn)
	if busy then
		return false
	end
	busy = true
	local ok, err = pcall(fn)
	busy = false
	if not ok then
		warn("[surfrots]", err)
	end
	return true
end

-- farm -----------------------------------------------------------------------
local wanted = {} -- rarity -> true, live-read by the sweep

-- Returns true when the server gave it to us, false when it fired for the full timeout
-- and the block is still unclaimed, nil when there was nothing to fire at. The loop
-- also exits on SOMEONE ELSE's CarryOwner landing -- losing a race is not a refusal.
local function grab(model, alive)
	local prompt = model:FindFirstChild("RootPart")
	prompt = prompt and prompt:FindFirstChildWhichIsA("ProximityPrompt")
	if not prompt or not prompt.Enabled then
		return nil
	end

	tp(model:GetPivot())

	local deadline = os.clock() + GRAB_TIMEOUT
	repeat
		pcall(fireproximityprompt, prompt)
		task.wait(FIRE_EVERY)
	until model:GetAttribute("CarryOwner")
		or model.Parent ~= Friends
		or carryFull -- the server said no; firing again just repeats the notification
		or os.clock() > deadline
		or not alive()

	return model:GetAttribute("CarryOwner") == player.UserId
end

-- Unclaimed matching blocks, best first. Scored once up front rather than inside the
-- comparator: worth() decodes a JSON attribute and a sort calls its comparator far more
-- often than it has elements.
local function candidates(match)
	local out = {}
	for _, model in ipairs(Friends:GetChildren()) do
		local entry = model:IsA("Model") and not model:GetAttribute("CarryOwner") and friendData(model)
		if entry and match(entry) and lifeLeft(model) > DOOMED then
			table.insert(out, { model = model, entry = entry, worth = worth(model, entry) })
		end
	end
	table.sort(out, function(a, b)
		return a.worth > b.worth
	end)
	return out
end

local function ticked(entry)
	return wanted[entry.Rarity] == true
end

local function snipeworthy(entry)
	return (Shared.RarityOrders[entry.Rarity] or 0) >= SNIPE_FLOOR
end

-- One pass: take matching blocks best first until the server stops handing them over.
--
-- The cap is NOT read off your save. CarryLevel + 1 is the real number, but reading it
-- means a Data: Get round trip, and a lookup that fails or hasn't landed reads as 1 --
-- which parks a nine-slot carry after a single block and looks exactly like the script
-- is stuck holding one. Two refused grabs in a row IS the cap, and that's the server's
-- own answer instead of a guess at it.
local function sweep(alive)
	local got, misses = 0, 0

	for _, found in ipairs(candidates(ticked)) do
		if not alive() or carryFull then
			break
		end
		-- The list was sorted before the first grab and each grab costs a teleport --
		-- plenty of time for someone else to take one. Skipping is free; not skipping
		-- costs the whole GRAB_TIMEOUT firing at a prompt nobody can win.
		if not found.model:GetAttribute("CarryOwner") then
			say(("%s (%s)"):format(found.entry.Name, found.entry.Rarity))
			local took = grab(found.model, alive)
			if took == true then
				got, misses = got + 1, 0
				-- Straight home with it before going back out. Costs a teleport per
				-- block; what it buys is that the block is never sat on your head in an
				-- open zone while the next grab runs.
				say(("got %s - heading home"):format(found.entry.Name))
				goHome()
			elseif took == false then
				-- nil is "no prompt to fire at", i.e. it hasn't streamed in -- not the
				-- same signal as the server turning a grab down, so it isn't counted.
				misses += 1
				if misses >= GRAB_FAILS then
					return got, true
				end
			end
		end
	end
	return got, carryFull
end

local gen, running = 0, false

local function setRunning(on)
	if on == running then
		return
	end
	running = on
	if not on then
		say("idle")
		return
	end

	gen += 1
	local mine = gen
	-- Bumping gen retires the previous thread; alive() is how the sweep and the grab
	-- deep inside it find out, instead of running on through a zone we've left.
	local function alive()
		return running and gen == mine
	end

	task.spawn(function()
		local total = 0
		while alive() do
			local got, full = 0, false
			local ran = claim(function()
				got, full = sweep(alive)
			end)
			total += got
			if full then
				-- Not an error and not something this script can fix. There is no bank
				-- to run back to in this game -- held IS in the inventory -- so the only
				-- ways to free a slot are placing on a stand or Drop Friend, and the
				-- farm deliberately does neither. Clear room and it picks straight up.
				say(("carry full - holding %d, place or open some"):format(heldCount()))
				claim(goHome) -- park at the plot, not stood in a zone with a full stack
				task.wait(FULL_WAIT)
				-- Dropping the flag IS the re-test: the next sweep tries one grab, and
				-- either it lands because you freed a slot or the server says no again.
				-- One refused grab every FULL_WAIT, instead of a screen full of them.
				carryFull = false
			else
				if ran then
					say(("%d banked - holding %d"):format(total, heldCount()))
				end
				task.wait(DWELL)
			end
		end
		if gen == mine then
			say(("idle - %d banked"):format(total))
		end
	end)
end

-- snipe ----------------------------------------------------------------------
-- The high tiers spawn on a schedule rather than continuously, so waiting for the next
-- sweep can miss the whole window. ChildAdded is the game telling us the moment one
-- lands. The attributes arrive a frame or two behind the model, hence the short wait
-- for an ID before deciding.
local sniping = false

local function onSpawned(model)
	if not (sniping and model:IsA("Model")) then
		return
	end

	local deadline = os.clock() + 1
	while not model:GetAttribute("ID") and model.Parent == Friends and os.clock() < deadline do
		task.wait()
	end

	local entry = friendData(model)
	if not (entry and snipeworthy(entry)) then
		return
	end

	if carryFull then
		return say(("SNIPE missed %s - carry full"):format(entry.Name))
	end

	say(("SNIPE %s (%s)"):format(entry.Name, entry.Rarity))
	-- Queue behind a sweep rather than giving up on it: claim() refuses while the farm
	-- holds the character, and one of these is worth waiting a few seconds for.
	local deadline2 = os.clock() + SNIPE_WAIT
	repeat
		if model:GetAttribute("CarryOwner") or model.Parent ~= Friends then
			return
		end
		-- Waits whether or not it got the character: without the wait on the ran branch
		-- a refused grab returns instantly and this spins, re-firing the prompt as fast
		-- as the loop turns -- the notification flood, moved from grab() to here.
		claim(function()
			grab(model, function()
				return sniping
			end)
		end)
		task.wait(POLL)
	until model:GetAttribute("CarryOwner") or carryFull or os.clock() > deadline2 or not sniping

	if model:GetAttribute("CarryOwner") == player.UserId then
		say(("SNIPED %s (%s)"):format(entry.Name, entry.Rarity))
		claim(goHome)
	end
end

-- Held in an upvalue and dropped on close: re-running the script would otherwise leave
-- the old copy's handler connected alongside the new one for the life of the session.
local spawnConn = Friends.ChildAdded:Connect(function(model)
	task.spawn(onSpawned, model)
end)

-- cash -----------------------------------------------------------------------
-- The pad's own Touched handler is what fires Collect Earnings, with the server's own
-- guards already on it, so firing the TouchInterest IS the vanilla path -- no guessing
-- whether the remote validates distance. It also reaches every floor from wherever
-- you're stood, which is why this doesn't take claim() and can run next to the farm.
-- ponytail: if a future update moves the handler off Touched, fire the remote directly
-- instead -- Remotes["Collect Earnings"]:FireServer(pad.Name) -- and teleport per pad.
local hasFTI = typeof(firetouchinterest) == "function"

local function collectPass()
	local char = player.Character
	local head = char and char:FindFirstChild("Head")
	local plot = myPlot()
	local pads = plot and plot:FindFirstChild("CollectPads")
	if not (hasFTI and head and pads) then
		return
	end
	for _, pad in ipairs(pads:GetChildren()) do
		local top = pad:FindFirstChild("Top")
		local gui = top and top:FindFirstChild("PadGui")
		-- PadGui is the whole filter, and it's the game's own: the Touched handler won't
		-- fire Collect Earnings without it either. Three things it rules out --
		--   locked floor  : keeps PurchaseInfo and never gets a PadGui at all. Touching
		--                   one fires the "Purchase Floor" signal instead of collecting,
		--                   which is the $2M confirmation dialog popping up mid-sweep.
		--   empty stand   : PadGui, Enabled false. Nothing to collect.
		--   unopened block: PadGui, Enabled false -- a lucky block earns nothing until
		--                   it's opened, so every block this farm banks has a dead pad.
		-- Going by shape also means no BaseLevel lookup: which floors you own is already
		-- written into the pads by the time we read them.
		if gui and gui.Enabled then
			-- 0 begins the touch, 1 ends it; the handler runs on the begin.
			pcall(firetouchinterest, head, top, 0)
			task.wait()
			pcall(firetouchinterest, head, top, 1)
		end
	end
end

-- upgrade --------------------------------------------------------------------
-- Bulk first, then the single: five levels at once when the cash is there, and the
-- single mops up whatever's left over. Both are refused server-side when broke, which
-- is the whole affordability check -- there is nothing to test client-side.
local function speedPass()
	UpgradeSpeed5:FireServer()
	UpgradeSpeed:FireServer()
end

-- Blind rebirth spam would be refused all day and would fire the moment the server
-- accepted, mid-carry. Gated on the game's own ladder instead: forty tiers of
-- SpeedRequirement, and every BoostRequirement in the table is 0.
local function rebirthPass()
	local data = stats()
	if not data then
		return
	end
	local tier = Rebirths[(data.Rebirth or 0) + 1]
	if not tier then
		return
	end
	local speed = (data.Speed or 0) + (data.PermSpeedBonus or 0)
	if speed >= tier.SpeedRequirement and (data.Boost or 0) >= (tier.BoostRequirement or 0) then
		Rebirth:FireServer()
		dataAt = 0 -- the rebirth resets Speed; don't gate the next check on a stale copy
	end
end

-- One generation counter per loop, same reason as the farm: toggling off and on inside
-- a single interval otherwise leaves the sleeping thread alive next to the new one.
local function every(state, interval, body)
	state.gen += 1
	local mine = state.gen
	task.spawn(function()
		while state.on and state.gen == mine do
			pcall(body)
			task.wait(interval)
		end
	end)
end

local collector = { on = false, gen = 0 }
local speeder = { on = false, gen = 0 }
local booster = { on = false, gen = 0 }
local carrier = { on = false, gen = 0 }
local rebirther = { on = false, gen = 0 }

-- gui ------------------------------------------------------------------------
-- Topbar, icon, bubble, live game name and the shade all live in panel.lua, so a
-- restyle is one file and not sixteen. Fetched here rather than installed by the loader,
-- so this file still pastes and runs on its own.
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()

local Window, WindUI = panel({
	game = "Surf for Brainrots", -- fallback until the live name lands
	folder = "SurfRots", -- unchanged: renaming it orphans configs already saved in-game
	size = UDim2.fromOffset(440, 460),
	key = KEY_TOGGLE,
})
if not Window then
	return -- panel.lua already said why
end

local Tab = Window:Tab({ Title = "主功能", Icon = "solar:home-2-bold" })
local Farm = Tab:Section({ Title = "刷取", Icon = "solar:box-bold", Box = true, BoxBorder = true, Opened = true })
local Plot = Tab:Section({ Title = "地块", Icon = "solar:buildings-2-bold", Box = true, BoxBorder = true, Opened = true })
local Boost =
	Tab:Section({ Title = "增益", Icon = "solar:double-alt-arrow-up-bold", Box = true, BoxBorder = true, Opened = true })

-- table.clear, never `= {}`: the farm thread holds `wanted` as an upvalue, so replacing
-- it leaves the loop reading the copy nobody ticks any more.
local function retick(values)
	table.clear(wanted)
	for _, rarity in ipairs(values) do
		wanted[rarity] = true
	end
end

retick(RARITIES)

local rarityDrop = Farm:Dropdown({
	Title = "稀有度",
	Desc = "Also the zone picker -- one island per rarity. Untick one and it's invisible.",
	Values = RARITIES,
	Value = RARITIES,
	Multi = true,
	AllowNone = true,
	Callback = retick,
})

-- One button rather than two: empty means "tick everything", anything else means
-- "clear it", so the next press always does the opposite of the last one. :Select()
-- writes the selection and redraws the menu but deliberately does NOT fire the
-- Callback, which is why retick has to be called by hand alongside it.
Farm:Button({ Title = "稀有度：全选 / 全不选", Callback = function()
	local picked = next(wanted) == nil and RARITIES or {}
	rarityDrop:Select(picked)
	retick(picked)
end })

Farm:Toggle({
	Title = "自动刷取",
	Desc = "Steal best first and leave it in the inventory. Nothing is placed or opened.",
	Value = false,
	Callback = setRunning,
})

Farm:Toggle({
	Title = "狙击 OG+",
	Desc = "Jump on OG / Divine / Transcendent / Exclusive the frame it spawns",
	Value = false,
	Callback = function(v)
		sniping = v
	end,
})

Farm:Button({ Title = "传送到最佳方块", Callback = function()
	claim(function()
		local best = candidates(ticked)[1]
		if best then
			tp(best.model:GetPivot())
			say(("at %s (%s)"):format(best.entry.Name, best.entry.Rarity))
		else
			say("nothing matching has spawned")
		end
	end)
end })

Plot:Toggle({
	Title = "收取所有现金",
	Desc = "Every earning pad on your plot, every 5s. Never touches an unbought floor.",
	Value = false,
	Callback = function(v)
		collector.on = v
		if v then
			every(collector, COLLECT_EVERY, collectPass)
		end
	end,
})

Plot:Button({ Title = "传送到地块", Callback = function()
	claim(function()
		if not goHome() then
			say("no plot found")
		end
	end)
end })

Boost:Toggle({
	Title = "自动升级速度",
	Desc = "Bulk five then single. Speed is the rebirth gate, so this feeds Auto Rebirth.",
	Value = false,
	Callback = function(v)
		speeder.on = v
		if v then
			every(speeder, SPEED_EVERY, speedPass)
		end
	end,
})

Boost:Toggle({
	Title = "自动升级增益",
	Desc = "Upgrade Boost on a timer -- 100 levels, +22.5% launch power each",
	Value = false,
	Callback = function(v)
		booster.on = v
		if v then
			every(booster, BOOST_EVERY, function()
				UpgradeBoost:FireServer()
			end)
		end
	end,
})

Boost:Toggle({
	Title = "自动升级负重",
	Desc = "8 levels, +1 block held each -- how much the farm banks before it parks",
	Value = false,
	Callback = function(v)
		carrier.on = v
		if v then
			every(carrier, CARRY_EVERY, function()
				UpgradeCarry:FireServer()
			end)
		end
	end,
})

Boost:Toggle({
	Title = "自动重生",
	Desc = "Only when Speed clears the next tier. Resets your speed -- watch it fire.",
	Value = false,
	Callback = function(v)
		rebirther.on = v
		if v then
			every(rebirther, REBIRTH_EVERY, rebirthPass)
		end
	end,
})

local line = Farm:Paragraph({ Title = "状态", Desc = "idle" })
say = function(msg)
	line:SetDesc(msg)
end

-- close ----------------------------------------------------------------------
local function stopAll()
	sniping = false
	collector.on, speeder.on, booster.on, carrier.on, rebirther.on = false, false, false, false, false
	setRunning(false)
	if spawnConn then
		spawnConn:Disconnect()
		spawnConn = nil
	end
	if notifyConn then
		notifyConn:Disconnect()
		notifyConn = nil
	end
end

Window:OnDestroy(function()
	stopAll()
	getgenv().surfRotsStop = nil
end)

getgenv().surfRotsStop = function()
	stopAll()
	pcall(function()
		Window:Destroy()
	end)
	getgenv().surfRotsStop = nil
end
