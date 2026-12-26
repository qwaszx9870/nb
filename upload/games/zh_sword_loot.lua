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

--[[ Sword Loot -- clear stages, loot, forge, sell, buy weapons and upgrades, tap, rebirth, claim (93239606899307)

     FARM   : the sword is the server's: stand inside a stage's LevelArea and the game's own StageController asks the
              server to spawn it, the sword engages anything within 45 studs and pulls you onto it. So the farm only
              hops: lobby -> stage (RunMaxClear + 1) -> wait for RunMaxClear to pass it -> next stage, in legs of
              HOP_LEG studs (110 held in the lobby, the server never moved us back). A cleared stage respawns only on a
              server sweep every ~31s after its 30s timer (30-62s), so a trip never turns back: it goes as deep as it
              clears and banks there. A fight that drops you under FLEE_HP runs home (a death throws the carry away)
              and parks that stage until your Level has grown by PARK_LEVELS or PARK_SECS pass; the next trip waits
              in the lobby until HEAL_TO.
     LOOT   : DropPickup(uid) for every drop in workspace.DropsClient near the stage, after a hop next to it. The
              server range-checks it (14 studs accepted, 20 refused). The carry is TripCarry / TripCap; once full,
              only drops that beat the worst carried piece (the game's own beatsWorst) are picked, and the server
              swaps them in.
     TRAVEL : StageTeleport(n) from the lobby's teleport station sets RunMaxClear = n and puts you past stage n
              (n in 4, 8, 13, 18, ...; "TooFar" away from the station). A stage past RunMaxClear + 1 never spawns,
              even when asked (StageSpawnRequest(5) at RunMaxClear 0: nothing), so this is the only skip.
     SWAP   : off = bank the moment the carry is full; on = keep clearing and swap (above).
     BANK   : the last stage you reach -> StageReturnTown, the game's own free trip home, which banks the carry
              (also mid-fight). Then forge, then sell, in that order.
     FORGE  : ForgeCraft { tab = "Spirit", mats } at the anvil (NotAtForge from 46 studs, so it hops there), the
              materials chosen by the game's own AutoFill plan, repeated while 4 materials are left. Gear over
              GEAR_SELL_AT is sold (never the equipped or locked pieces).
     SELL   : SellMaterial { all = true }, from the lobby (accepted 59 studs from the stand).
     WEAPON : ShopBuy(Weapon, id) for the best shop weapon you can afford that beats the equipped one (the server
              equips it). Position-free.
     UPGRADE: UpgradeBuy(key, true), the game's Max button, cheapest affordable ticked upgrade first. Weapon and
              upgrades share one spend pass, cheapest first.
     REBIRTH: PlayerRebirth once Level >= 25 x (rebirths + 1). Resets Level only; coins, weapons and gear stay.
     TAP    : TrainManualClick at TAP_RATE. The server keeps 14/s and drops a whole burst at 20/s. A tap pays nothing
              while you stand in a training zone.
     ZONE   : TrainZoneUpdate(zone) for the best zone your rebirths unlock. Pays 17 studs off the pad, pays 0 while
              you are out in a stage. With Tap on too, both are sampled for SAMPLE_SECS and the better one runs:
              taps 170k/s vs zone x2 42k/s at rebirth 3; tap 32.9B/s vs zone x6 32.6B/s at rebirth 8.
     CLAIM  : index (IndexClaimGear "all" per tab, IndexClaimLevel, IndexClaimReward per material milestone),
              rewards (PlaytimeClaim "all", ClaimDailyAward, OfflineRewardClaim), InvEquipBest, CompanionTeam "Best".
     SKILLS : SetSkillSlot(slot, id) for your strongest unlocked skills: Skills config SumRate x (1 + Forge
              GradeDamageBonus[your grade of it]). Slot 3 only with the SkillSlot3 gamepass.

     KICK   : the server kicks (267, "Abnormal behaviour detected") for more than 10 different message kinds in 5s
              (Tuning.Net.DistinctMessageBurstThreshold). Hit once, right after a bank; every call now goes through
              gate(), at most DISTINCT_MAX kinds per DISTINCT_WINDOW. Keep it when adding a feature.

     Probed and dead (do not re-probe):
       DropPickup from afar      refused at 20-23 studs, accepted at 8 and 14
       ForgeCraft from afar      "NotAtForge" from 46 studs
       taps above ~15/s          20/s and 30/s bursts were dropped whole; 14/s all paid
       taps inside a zone        0 paid while TrainZoneUpdate(3) was set
     Not probed: StageTeleport fast travel (4, 8, 13, ...), loot swaps when full (LootSwapped), Weapon/Armor forge
     tabs (Weapon needs the last shop weapon and a coin fee).
     Not wired (Robux): SkipRebirth, gamepass training zones (7, 9, 10, 11), Robux weapon rows, the SellAnywhere perk.
     Not wired (dev only): every AdminCommand / SkillLabCommand ("givecoins", "nocd", ...).

     RightControl opens / closes the panel. Stop: getgenv().swordLootStop() ]]

-- config ---------------------------------------------------------------------
local HOP_LEG = 100 -- studs per teleport leg (110 held in a probe; lower it if you get moved back)
local LEG_GAP = 0.12 -- between legs of one hop
local CLEAR_SECS = 25 -- a stage that spawned but is not cleared in this long is too strong for you
local SPAWN_SECS = 70 -- a cleared stage respawns 30-62s later (a server sweep every ~31s); wait this long for it
local FLEE_HP = 0.55 -- below this share of your health, run home mid-fight: a death throws the whole carry away (a boss hit took 40% -> 3% in one go)
local HEAL_TO = 0.8 -- leave the lobby only above this share of your health (regen is ~1%/s); else the next fight flees at once
local FAST_MIN = 2 -- fast travel lands at least this many stages below the deepest one you clear, so the trip has fights
local PARK_LEVELS = 15 -- a parked stage is tried again once your Level has grown by this
local PARK_SECS = 180 -- ...or after this long, whichever comes first
local AREA_WAIT = 4 -- seconds to wait for a stage's LevelArea to stream in after hopping near it
local DROP_LAND = 1.6 -- after a clear, wait this long for the drops to land before picking up
local DROP_REACH = 95 -- drops within this many studs of the stage centre belong to it
local PICK_OFFSET = 2 -- hop this close to a drop (the server accepts 14)
local PICK_CONFIRM = 0.6 -- a pickup must remove the drop inside this
local RETURN_WAIT = 4 -- the trip home must land inside this
local TAP_RATE = 14 -- taps a second; the server dropped every tap of a 20/s burst
local SAMPLE_SECS = 4 -- tap vs zone measurement, each
local RESAMPLE_SECS = 300 -- re-measure tap vs zone this often (and after every rebirth)
local ZONE_REFIRE = 10 -- re-send the zone this often (a respawn or the game's own pad check can reset it)
local ECON_EVERY = 3 -- weapon / upgrade / rebirth check beat
local CLAIM_EVERY = 30 -- index / equip-best / team-best beat
local REWARD_EVERY = 60 -- playtime / daily / offline beat
local FORGE_MAX = 25 -- forges per bank, at most
local GEAR_SELL_AT = 130 -- sell spare gear past this many pieces (the cap is 150)
local STUCK_AFTER = 60 -- the watchdog names the step the farm has sat in this long
-- Tuning.Net.DistinctMessageBurstThreshold = 10 in DistinctMessageWindow = 5s: past that the server kicks (267,
-- "Abnormal behaviour detected", hit right after a bank fired forge + sell + rebirth + upgrade + index + rewards).
-- Our own calls get at most DISTINCT_MAX kinds per DISTINCT_WINDOW, leaving the rest for the game's own client.
local DISTINCT_MAX = 5 -- taps and pickups hold two of these nearly always
local DISTINCT_WINDOW = 6
local UPGRADES = { "Bag", "Power", "Luck", "Magnet" }

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local VirtualUser = game:GetService("VirtualUser")
local player = Players.LocalPlayer

if getgenv and getgenv().swordLootStop then
	getgenv().swordLootStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[sword]", ...)
end

local seen = {}
local function first(name, ...) -- one console line per unproven branch
	if not seen[name] then
		seen[name] = true
		log(name, ...)
	end
end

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
local okm, mods = pcall(function()
	local Shared = ReplicatedStorage:WaitForChild("Shared", 15)
	return {
		Net = require(Shared.Net.Net),
		Msg = require(Shared.Net.Protocol).Msg,
		Tuning = require(Shared.Config.Tuning),
		Weapons = require(Shared.Config.Weapons),
		Upgrades = require(Shared.Config.Upgrades),
		IndexBonus = require(Shared.Config.IndexBonus),
		Inventory = require(Shared.Util.Inventory),
		Materials = require(Shared.Config.Materials),
		Skills = require(Shared.Config.Skills),
		Forge = require(Shared.Config.Forge),
		Perks = require(Shared.Util.Perks),
		ClientData = require(player:WaitForChild("PlayerScripts"):WaitForChild("Client"):WaitForChild("ClientData", 15)),
	}
end)
if not okm then
	warn("[sword] the game's modules did not load:", mods)
	return
end
local Net, Msg, Tuning, Weapons, Upgrades, Inventory, ClientData =
	mods.Net, mods.Msg, mods.Tuning, mods.Weapons, mods.Upgrades, mods.Inventory, mods.ClientData
local WEAPON_KIND = 7 -- Enums.ItemType.Weapon

local SUFFIX = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }
local function fmt(n)
	n = tonumber(n) or 0
	local i = 1
	while math.abs(n) >= 1000 and i < #SUFFIX do
		n /= 1000
		i += 1
	end
	return ("%.3g"):format(n) .. SUFFIX[i]
end
assert(fmt(25000) == "25K" and fmt(1500) == "1.5K" and fmt(100) == "100", "fmt")

local function data()
	return ClientData.Get() or {}
end
local function attr(name)
	return tonumber(player:GetAttribute(name)) or 0
end
local function lifetime()
	local r = data().Records
	return type(r) == "table" and tonumber(r.LifetimePower) or 0
end

-- the distinct-kinds budget: wait until message `id` fits in the window. A kind already sent in the window is free.
local sentAt = {} -- [message id] = last os.clock() we sent it
local function kinds(now)
	local n = 0
	for id, t in pairs(sentAt) do
		if now - t > DISTINCT_WINDOW then
			sentAt[id] = nil
		else
			n += 1
		end
	end
	return n
end
local function gate(id)
	while true do
		local now = os.clock()
		if (sentAt[id] and now - sentAt[id] <= DISTINCT_WINDOW) or kinds(now) < DISTINCT_MAX then
			sentAt[id] = now -- no yield between the check and the set, so two threads cannot both take the last slot
			return
		end
		task.wait(0.1)
	end
end
do
	local saved = sentAt
	sentAt = {}
	for i = 1, DISTINCT_MAX do
		sentAt[i] = os.clock()
	end
	assert(kinds(os.clock()) == DISTINCT_MAX, "kinds counts the window")
	sentAt[1] = os.clock() - DISTINCT_WINDOW - 1
	assert(kinds(os.clock()) == DISTINCT_MAX - 1 and sentAt[1] == nil, "an old kind leaves the window")
	sentAt = saved
end

-- an InvokeServer that cannot park the caller: nil on timeout
local function call(timeout, ...)
	gate((...))
	local args = table.pack(...)
	local done, res = false, nil
	task.spawn(function()
		local ok, r = pcall(Net.InvokeServer, table.unpack(args, 1, args.n))
		done, res = true, ok and r or nil
	end)
	local t = os.clock()
	while not done and os.clock() - t < timeout do
		task.wait(0.05)
	end
	return res
end
local function fire(...)
	gate((...))
	pcall(Net.FireServer, ...)
end
local function errOf(r)
	return type(r) == "table" and (r.ok and "ok" or tostring(r.err)) or "no reply"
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

-- hop in legs of HOP_LEG; true once we stand within `tol` of pos, nil with no character
local function hop(pos, tol, alive)
	local _, root = character()
	if not root then
		return nil
	end
	local from = root.Position
	local d = (pos - from).Magnitude
	local legs = math.max(1, math.ceil(d / HOP_LEG))
	for i = 1, legs do
		if alive and not alive() then
			return false
		end
		_, root = character()
		if not root then
			return nil
		end
		root.AssemblyLinearVelocity = Vector3.zero
		root.CFrame = CFrame.new(from:Lerp(pos, i / legs))
		if i < legs then
			task.wait(LEG_GAP)
		end
	end
	task.wait(0.05)
	_, root = character()
	return root and (root.Position - pos).Magnitude <= (tol or 6) or nil
end

-- world ----------------------------------------------------------------------
local function stagesFolder()
	local map = workspace:FindFirstChild("Map")
	return map and map:FindFirstChild("Stages")
end

local areaCache = {} -- [stage] = { centre, size }: cached once seen, streaming drops the part later
local function stageArea(s)
	local c = areaCache[s]
	if c then
		return c
	end
	local f = stagesFolder()
	local m = f and f:FindFirstChild(tostring(s))
	local a = m and (m:FindFirstChild("LevelArea") or m:FindFirstChild("BattleArea"))
	if a and a:IsA("BasePart") then
		c = { centre = a.Position, size = a.Size }
		areaCache[s] = c
	end
	return c
end

local function winPos(s)
	local f = stagesFolder()
	local m = f and f:FindFirstChild(tostring(s))
	local w = m and m:FindFirstChild("WinArea")
	local p = w and w:GetPivot().Position
	return p and p.Magnitude > 1 and p or nil
end

-- where to stand in a stage: its area's centre at floor height
local function standIn(s, alive)
	local a = stageArea(s)
	if not a then
		local near = winPos(s - 1) or winPos(s)
		if not near then
			return nil
		end
		step(("stage %d / stream"):format(s))
		hop(near + Vector3.new(0, 4, 0), 10, alive)
		pcall(function()
			player:RequestStreamAroundAsync(near, AREA_WAIT)
		end)
		local t = os.clock()
		while not a and os.clock() - t < AREA_WAIT do
			task.wait(0.2)
			a = stageArea(s)
		end
		if not a then
			return nil
		end
	end
	return Vector3.new(a.centre.X, a.centre.Y - a.size.Y / 2 + 4, a.centre.Z)
end

-- cached once seen: right after the trip home the lobby has not streamed in yet ("no forge anvil found")
local anvilAt
local function anvilPos()
	if anvilAt then
		return anvilAt
	end
	local map = workspace:FindFirstChild("Map")
	local lobby = map and map:FindFirstChild("Lobby")
	local forge = lobby and lobby:FindFirstChild("Forge")
	local prompt = forge and forge:FindFirstChildWhichIsA("ProximityPrompt", true)
	local part = prompt and prompt:FindFirstAncestorWhichIsA("BasePart")
	anvilAt = part and part.Position
	return anvilAt
end
anvilPos()

local function inLobby()
	return attr("RunMaxClear") == 0 and attr("InChallenge") == 0
end

-- state ----------------------------------------------------------------------
local dead = false
local on = {
	farm = false,
	loot = false,
	sell = false,
	forge = false,
	weapon = false,
	upgrades = false,
	rebirth = false,
	tap = false,
	zone = false,
	index = false,
	rewards = false,
	equip = false,
	team = false,
	skills = false,
	swap = false,
	travel = false,
}
local gens = { farm = 0, train = 0, econ = 0, loot = 0 }
local conns = {}
local maxStage = 35
local upgradePick = {}
for _, k in ipairs(UPGRADES) do
	upgradePick[k] = true -- the dropdown's Default ticks them all, and Default fires no callback
end
local stats = {
	clears = 0,
	picked = 0,
	banks = 0,
	sold = 0,
	coins = 0,
	forged = 0,
	weapons = 0,
	upgrades = 0,
	rebirths = 0,
	claims = 0,
	startAt = os.clock(),
}
local park = {} -- [stage] = { level, at }
local stageNow = 0
local trainMode = "-" -- what the train loop is running: "tap" / "zone"

local function capStage()
	local cap = maxStage
	local lvl = data().Level or 0
	for s, p in pairs(park) do
		if lvl >= p.level + PARK_LEVELS or os.clock() - p.at > PARK_SECS then
			park[s] = nil
		elseif s <= cap then
			cap = s - 1
		end
	end
	return cap
end
do
	local saved = park
	park = { [5] = { level = 1e9, at = os.clock() } }
	assert(capStage() == 4, "a parked stage caps the farm below it")
	park = saved
end

-- bank: forge, then sell ----------------------------------------------------
-- the game's own AutoFill plan (ForgeWindow.planWithMain): a main material plus fillers, 4 in all
local function forgePlan()
	local entries = Inventory.MaterialEntries(data())
	local MIN, TYPES = 4, 4
	for i = 1, #entries do
		local main = entries[i]
		if not main.locked then
			local c = math.min(main.count, MIN)
			local plan = { [tostring(main.id)] = c }
			local need, kinds = MIN - c, 1
			for j, e in ipairs(entries) do
				if need <= 0 or kinds >= TYPES then
					break
				end
				if j ~= i and not e.locked then
					local k = math.min(need, e.count, c)
					if k > 0 then
						plan[tostring(e.id)] = k
						need -= k
						kinds += 1
					end
				end
			end
			if need <= 0 then
				return plan
			end
		end
	end
	return nil
end

local function sellGear()
	local d = data()
	if Inventory.GearCount(d) < GEAR_SELL_AT then
		return
	end
	local keep = {}
	for _, v in pairs(type(d.Equipment) == "table" and d.Equipment or {}) do
		keep[v] = true
	end
	local uids = {}
	for uid, g in pairs(type(d.Gear) == "table" and d.Gear or {}) do
		if not keep[uid] and not (type(g) == "table" and g.locked) then
			table.insert(uids, uid)
		end
	end
	if #uids > 0 then
		local r = call(6, Msg.InvSellGear, uids)
		say(("sold %d spare gear: %s"):format(#uids, errOf(r)))
	end
end

local function forgeAll(alive)
	if not forgePlan() then
		return
	end
	local pos = anvilPos()
	local t = os.clock()
	while not pos and alive() and os.clock() - t < AREA_WAIT do
		task.wait(0.25)
		pos = anvilPos()
	end
	if not pos then
		first("no forge anvil found")
		return
	end
	step("bank / forge hop")
	if not hop(pos + Vector3.new(0, 3, 3), 8, alive) then
		first("could not reach the anvil")
		return
	end
	task.wait(0.3)
	local n = 0
	while alive() and n < FORGE_MAX do
		local plan = forgePlan()
		if not plan then
			break
		end
		step("bank / forge " .. n)
		local r = call(8, Msg.ForgeCraft, { tab = "Spirit", ember = false, mats = plan })
		if not (type(r) == "table" and r.ok) then
			first("forge refused " .. errOf(r), errOf(r))
			if errOf(r) ~= "Busy" then
				break
			end
			task.wait(1)
		else
			n += 1
			stats.forged += 1
		end
		task.wait(0.55) -- ForgeCraft is limited to 8 per 4s
	end
	if n > 0 then
		say(("forged %d"):format(n))
		if on.equip then
			call(5, Msg.InvEquipBest)
		end
		sellGear()
	end
end

local function sellAll()
	local r = call(6, Msg.SellMaterial, { all = true })
	if type(r) == "table" and r.ok then
		stats.sold += tonumber(r.sold) or 0
		stats.coins += tonumber(r.coins) or 0 -- r.coins is what this sale paid, not the balance
		if (tonumber(r.sold) or 0) > 0 then
			say(("sold %d materials for %s"):format(r.sold, fmt(r.coins)))
		end
	elseif errOf(r) ~= "NothingToSell" then
		first("sell refused " .. errOf(r), errOf(r))
	end
end

local function bank(alive)
	if on.forge then
		forgeAll(alive)
	end
	if on.sell then
		step("bank / sell")
		sellAll()
	end
end

-- farm -----------------------------------------------------------------------
local function goHome(alive)
	step("home")
	fire(Msg.StageReturnTown)
	local t = os.clock()
	while alive() and os.clock() - t < RETURN_WAIT and not inLobby() do
		task.wait(0.1)
	end
	stats.banks += 1
	task.wait(0.3)
end

local function dropsNear(centre)
	local f = workspace:FindFirstChild("DropsClient")
	local out = {}
	for _, p in ipairs(f and f:GetChildren() or {}) do
		if p:IsA("BasePart") and p:FindFirstChild("PickupPrompt") and (p.Position - centre).Magnitude <= DROP_REACH then
			table.insert(out, p)
		end
	end
	return out
end

local function full()
	local cap = attr("TripCap")
	return cap > 0 and attr("TripCarry") >= cap
end

-- uid -> material id, from DropSpawn: the drop part carries neither
local dropMat = {}
local function onMain(id, _, list)
	if id == Msg.DropSpawn and type(list) == "table" then
		for _, row in ipairs(list) do
			if type(row) == "table" and row[1] then
				dropMat[row[1]] = row[2]
			end
		end
	end
end

-- the game's own beatsWorst (DropRenderer): with the carry full, the server swaps your worst piece for a better one
local function wanted(uid)
	if not full() then
		return true
	end
	if not on.swap then
		return false
	end
	local worst = player:GetAttribute("TripWorstRarity")
	local row = dropMat[uid] and mods.Materials.Any(dropMat[uid])
	if type(worst) ~= "number" or not row then
		return false
	end
	if row.Rarity ~= worst then
		return row.Rarity > worst
	end
	return (row.SellValue or 0) > attr("TripWorstValue")
end

-- hop onto every drop near `centre` worth having and pick it up (with the carry full: only the ones that beat the worst)
local function lootStage(centre, alive)
	local last = 0
	for pass = 1, 3 do
		local list = {}
		for _, p in ipairs(dropsNear(centre)) do
			if wanted(p.Name) then
				table.insert(list, p)
			end
		end
		if #list == 0 then
			return
		end
		for _, p in ipairs(list) do
			if not alive() then
				return
			end
			if p.Parent and wanted(p.Name) then
				step("loot " .. p.Name .. " / hop")
				local _, root = character()
				if root and (root.Position - p.Position).Magnitude > 12 then
					hop(p.Position + Vector3.new(0, PICK_OFFSET, 0), 4, alive)
				end
				local wait = 1 / 14 - (os.clock() - last) -- DropPickup is limited to 15 a second
				if wait > 0 then
					task.wait(wait)
				end
				last = os.clock()
				step("loot " .. p.Name .. " / pick")
				fire(Msg.DropPickup, p.Name)
				local t = os.clock()
				while p.Parent and os.clock() - t < PICK_CONFIRM do
					task.wait(0.03)
				end
				if not p.Parent then
					stats.picked += 1
				else
					first("pickup refused", p.Name, "pass", pass)
				end
			end
		end
	end
end

-- one stage: stand in it, wait for the clear, loot it. "cleared" / "parked" / "no area" / "stopped" / "died"
local function runStage(s, alive)
	step(("stage %d / hop"):format(s))
	local pos = standIn(s, alive)
	if not pos then
		return "no area"
	end
	local before = attr("RunMaxClear")
	local ok = hop(pos, 8, alive)
	if ok == nil then
		return "died"
	end
	step(("stage %d / wait spawn"):format(s))
	local t, fightAt = os.clock(), nil
	while alive() and attr("RunMaxClear") < s do
		local hum = character()
		if not hum then
			return "died"
		end
		if hum.Health < hum.MaxHealth * FLEE_HP then
			park[s] = { level = data().Level or 0, at = os.clock() }
			log(("fled stage %d at %d%% health (Level %s), parked"):format(s, math.floor(hum.Health / hum.MaxHealth * 100), tostring(data().Level)))
			return "parked" -- the caller runs home, which banks the carry
		end
		if not fightAt and attr("InChallenge") == s then
			fightAt = os.clock()
			step(("stage %d / fight"):format(s))
		end
		if fightAt and os.clock() - fightAt > CLEAR_SECS then
			park[s] = { level = data().Level or 0, at = os.clock() }
			log(("parked stage %d at Level %s: fought %ds without a clear"):format(s, tostring(data().Level), CLEAR_SECS))
			return "parked"
		end
		if not fightAt and os.clock() - t > SPAWN_SECS then
			first("stage never spawned", s, "RunMaxClear", attr("RunMaxClear"))
			return "no spawn"
		end
		task.wait() -- every frame: a boss hit is big
	end
	if not alive() then
		return "stopped"
	end
	stats.clears += 1
	first("first clear", s, ("%.1fs"):format(os.clock() - t), "was", before)
	if on.loot then
		task.wait(DROP_LAND)
		lootStage(stageArea(s) and stageArea(s).centre or pos, alive)
	end
	return "cleared"
end

-- the game's fast travel: from the lobby station, StageTeleport(n) lands you past stage n with RunMaxClear = n
-- (probed: 4 from the station ok, from 600 studs "TooFar"). Only the Tuning.Stage.FastTravelStages, up to your best.
local function fastTravel(cap, alive)
	local best = 0
	for _, n in ipairs(Tuning.Stage.FastTravelStages or {}) do
		if n <= (data().CareerMaxStage or 0) and n <= cap - FAST_MIN and n > best then
			best = n
		end
	end
	if best <= attr("RunMaxClear") then
		return
	end
	local station = workspace:FindFirstChild("StationPrompt_Teleport")
	local pos = station and station:GetPivot().Position
	if not pos then
		first("no teleport station")
		return
	end
	step("travel / hop " .. best)
	if not hop(pos + Vector3.new(0, 3, 4), 8, alive) then
		return
	end
	task.wait(0.5) -- the server must see us at the station first: called on arrival it answered TooFar
	step("travel / teleport " .. best)
	local r = call(6, Msg.StageTeleport, best)
	if type(r) == "table" and r.ok then
		say(("fast travel to stage %d"):format(best))
		task.wait(1.5) -- the server moves us
	else
		first("fast travel refused " .. errOf(r), best)
	end
end

local function farmLoop(mine)
	local function alive()
		return on.farm and gens.farm == mine and not dead
	end
	while alive() do
		local ok, err = pcall(function()
			if not character() then
				step("farm / respawn")
				task.wait(1)
				return
			end
			local s = attr("RunMaxClear") + 1
			local cap = capStage()
			stageNow = s
			-- with Swap on, a full carry keeps going: deeper stages drop better loot, and the server swaps the worst piece
			if s > cap or (full() and not on.swap) then
				say(s > cap and ("stage %d is the last you clear, banking %d/%d"):format(cap, attr("TripCarry"), attr("TripCap"))
					or ("carry %d/%d full, banking"):format(attr("TripCarry"), attr("TripCap")))
				if not inLobby() then
					goHome(alive)
				end
				bank(alive)
				if s > cap and cap < 1 then
					say("stage 1 is parked: waiting for Level")
					task.wait(5)
				end
				return
			end
			local hum = character()
			if inLobby() and hum.Health < hum.MaxHealth * HEAL_TO then
				step("farm / heal")
				say(("healing in the lobby: %d%%"):format(math.floor(hum.Health / hum.MaxHealth * 100)))
				task.wait(1)
				return
			end
			if on.travel and inLobby() then
				fastTravel(cap, alive)
				s = attr("RunMaxClear") + 1
				stageNow = s
			end
			say(("stage %d (carry %d/%d)"):format(s, attr("TripCarry"), attr("TripCap")))
			local res = runStage(s, alive)
			if res == "died" then
				park[s] = { level = data().Level or 0, at = os.clock() }
				log(("died in stage %d, parked"):format(s))
				task.wait(2)
			elseif res == "parked" or res == "no spawn" then
				goHome(alive)
				bank(alive)
			elseif res == "no area" then
				first("stage " .. s .. " has no area", s)
				park[s] = { level = data().Level or 0, at = os.clock() }
			end
		end)
		if not ok then
			first("farm error " .. tostring(err), err)
			task.wait(2)
		end
		task.wait()
	end
	stageNow = 0
end

local function setFarm(state)
	on.farm = state
	gens.farm += 1
	if state then
		task.spawn(farmLoop, gens.farm)
	end
end

-- with the farm off, Auto Loot picks up whatever lands within reach of where you stand
local function lootLoop(mine)
	while on.loot and gens.loot == mine and not dead do
		if not on.farm and not full() then
			local _, root = character()
			if root then
				for _, p in ipairs(dropsNear(root.Position)) do
					if (p.Position - root.Position).Magnitude <= 13 then
						fire(Msg.DropPickup, p.Name)
						task.wait(1 / 14)
					end
				end
			end
		end
		task.wait(0.25)
	end
end

local function setLoot(state)
	on.loot = state
	gens.loot += 1
	if state then
		task.spawn(lootLoop, gens.loot)
	end
end

-- train ----------------------------------------------------------------------
local zoneMult = 0
local function bestZone()
	local reb = data().Rebirth or 0
	local best, mult = 0, 0
	for i, z in ipairs(Tuning.TrainingGrounds or {}) do
		local open = z.gate == "none" or (z.gate == "rebirth" and reb >= (z.value or math.huge))
		if open and (z.multiplier or 0) >= mult then
			best, mult = i, z.multiplier or 0
		end
	end
	return best, mult
end

local function tapFor(secs, alive)
	local nextAt = os.clock()
	local stopAt = os.clock() + secs
	while alive() and os.clock() < stopAt do
		fire(Msg.TrainManualClick)
		nextAt += 1 / TAP_RATE
		local w = nextAt - os.clock()
		if w > 0 then
			task.wait(w)
		else
			nextAt = os.clock() -- fell behind: never catch up with a burst, the server drops those whole
			task.wait()
		end
	end
end

local function trainLoop(mine)
	local function alive()
		return (on.tap or on.zone) and gens.train == mine and not dead
	end
	local mode, decidedAt, decidedReb, zoneSent = nil, 0, -1, 0
	while alive() do
		local zone, mult = bestZone()
		zoneMult = mult
		local reb = data().Rebirth or 0
		if on.tap and on.zone and zone > 0 and (not mode or reb ~= decidedReb or os.clock() - decidedAt > RESAMPLE_SECS) then
			step("train / sample")
			fire(Msg.TrainZoneUpdate, zone)
			task.wait(0.6)
			local p0 = lifetime()
			task.wait(SAMPLE_SECS)
			local zoneRate = (lifetime() - p0) / SAMPLE_SECS
			fire(Msg.TrainZoneUpdate, 0)
			task.wait(0.6)
			p0 = lifetime()
			tapFor(SAMPLE_SECS, alive)
			local tapRate = (lifetime() - p0) / SAMPLE_SECS
			mode = zoneRate > tapRate and "zone" or "tap"
			decidedAt, decidedReb, zoneSent = os.clock(), reb, 0
			log(("train: zone %d (x%s) %s/s vs tap %s/s -> %s"):format(zone, tostring(mult), fmt(zoneRate), fmt(tapRate), mode))
		elseif not (on.tap and on.zone) then
			mode = on.zone and zone > 0 and "zone" or on.tap and "tap" or nil
		end
		trainMode = mode or "-"
		if mode == "zone" then
			if os.clock() - zoneSent > ZONE_REFIRE then
				fire(Msg.TrainZoneUpdate, zone)
				zoneSent = os.clock()
			end
			task.wait(0.5)
		elseif mode == "tap" then
			if zoneSent > 0 then
				fire(Msg.TrainZoneUpdate, 0) -- a tap pays nothing inside a zone
				zoneSent = 0
			end
			tapFor(1, alive)
		else
			task.wait(1)
		end
	end
	trainMode = "-"
	fire(Msg.TrainZoneUpdate, 0)
end

local function setTrain()
	gens.train += 1
	if on.tap or on.zone then
		task.spawn(trainLoop, gens.train)
	end
end

-- economy --------------------------------------------------------------------
-- one buy per pass, the cheapest of the weapon and the ticked upgrades, so neither starves the other
local function spendOnce()
	local d = data()
	local coins = tonumber(d.Coins) or 0
	local cands = {}
	if on.weapon then
		local eq = type(d.Equipment) == "table" and d.Equipment.Weapon or 0
		local have = Weapons.Get(eq) and Weapons.Get(eq).PowerPct or 0
		local best
		for _, w in ipairs(Weapons.Rows) do
			if w.Enabled and not w.ForgeOnly and not w.Premium and w.PowerPct > have and w.Price <= coins
				and not Inventory.OwnsWeapon(d, w.Id) and (not best or w.PowerPct > best.PowerPct) then
				best = w
			end
		end
		if best then
			table.insert(cands, { price = best.Price, label = "weapon " .. best.Name, args = { Msg.ShopBuy, WEAPON_KIND, best.Id }, kind = "weapons" })
		end
	end
	if on.upgrades then
		local reb = d.Rebirth or 0
		for key in pairs(upgradePick) do
			local lvl = Upgrades.LevelOf(d, key)
			local cost = Upgrades.Cost(key, lvl + 1)
			if lvl < Upgrades.MaxLevel(key, reb) and cost <= coins then
				table.insert(cands, { price = cost, label = ("upgrade %s %d+"):format(key, lvl + 1), args = { Msg.UpgradeBuy, key, true }, kind = "upgrades" })
			end
		end
	end
	local pick
	for _, c in ipairs(cands) do
		if not pick or c.price < pick.price then
			pick = c
		end
	end
	if not pick then
		return false
	end
	local r = call(6, table.unpack(pick.args))
	if type(r) == "table" and r.ok then
		stats[pick.kind] += 1
		say(("bought %s for %s"):format(pick.label, fmt(pick.price)))
		return true
	end
	first("buy refused " .. pick.label .. " " .. errOf(r), errOf(r))
	return false
end

local function rebirthOnce()
	local d = data()
	local reb, lvl = d.Rebirth or 0, d.Level or 0
	local need = Tuning.Formulas.RebirthLevelRequired(reb + 1)
	if reb >= Tuning.Rebirth.MaxTier or lvl < need then
		return
	end
	local r = call(6, Msg.PlayerRebirth)
	if type(r) == "table" and r.ok then
		stats.rebirths += 1
		table.clear(park) -- parks were measured against the old Level
		say(("rebirthed: %d -> %d (Level %d)"):format(reb, reb + 1, lvl))
	else
		first("rebirth refused " .. errOf(r), "level", lvl, "need", need)
	end
end

local materialDone = {} -- [milestone index] = true once the server says AlreadyClaimed
local function claimIndex()
	for _, tab in ipairs(mods.IndexBonus.Tabs or {}) do
		local r = call(5, Msg.IndexClaimGear, tab, "all")
		if type(r) == "table" and r.ok then
			stats.claims += 1
			say(("index: claimed %s gear (+%s xp)"):format(tab, tostring(r.xp)))
		end
	end
	for _ = 1, 10 do
		local r = call(5, Msg.IndexClaimLevel)
		if not (type(r) == "table" and r.ok) then
			break
		end
		stats.claims += 1
		say("index level up")
	end
	local milestones = Tuning.Index and Tuning.Index.MaterialMilestones or {}
	for i = 1, #milestones do
		if not materialDone[i] then
			local r = call(5, Msg.IndexClaimReward, "Material", i)
			if type(r) == "table" and r.ok then
				stats.claims += 1
				materialDone[i] = true
				say(("index: material milestone %d claimed"):format(i))
			elseif errOf(r) == "AlreadyClaimed" then
				materialDone[i] = true
			end
		end
	end
end

local function claimRewards()
	local r = call(5, Msg.PlaytimeClaim, "all")
	if type(r) == "table" and r.ok then
		stats.claims += 1
		say("claimed playtime rewards")
	end
	r = call(5, Msg.ClaimDailyAward)
	if type(r) == "table" and r.ok then
		stats.claims += 1
		say("claimed the daily reward")
	end
	r = call(5, Msg.OfflineRewardClaim)
	if type(r) == "table" and r.ok then
		stats.claims += 1
		say("claimed the offline reward")
	end
end

-- the skill tier list is the config's own: SumRate (total damage, 4.5 for Cinder Arc .. 650 for Ragnarok) scaled by
-- the forge grade you own it at (Forge.GradeDamageBonus, +0 .. +75%)
local function skillScore(id, grades)
	local row = mods.Skills.ById[tonumber(id)]
	local bonus = mods.Forge.GradeDamageBonus[tonumber(grades[tostring(id)]) or 1] or 0
	return row and (row.SumRate or 0) * (1 + bonus) or 0
end

local function equipSkills()
	local d = data()
	local unlocked, grades = d.UnlockedSkills, d.SkillGrades or {}
	if type(unlocked) ~= "table" then
		return
	end
	local slots = mods.Perks.OwnsFromAttributes(player)("SkillSlot3") and 3 or 2 -- slot 3 is a gamepass
	local ranked = {}
	for id, yes in pairs(unlocked) do
		if yes then
			table.insert(ranked, tonumber(id))
		end
	end
	table.sort(ranked, function(a, b)
		return skillScore(a, grades) > skillScore(b, grades)
	end)
	local want = {}
	for i = 1, math.min(slots, #ranked) do
		want[ranked[i]] = true
	end
	local have = {}
	for i = 1, slots do
		have[i] = attr("SkillId_" .. i)
	end
	for i = 1, slots do
		if not want[have[i]] then
			for _, id in ipairs(ranked) do
				if want[id] and not table.find(have, id) then
					local r = call(5, Msg.SetSkillSlot, i, id)
					if type(r) == "table" and r.ok then
						have[i] = id
						say(("skill slot %d: %s"):format(i, mods.Skills.ById[id] and mods.Skills.ById[id].Name or tostring(id)))
					else
						first("skill slot refused " .. errOf(r), i, id)
					end
					break
				end
			end
		end
	end
end

local function econLoop(mine)
	local claimAt, rewardAt = 0, 0
	while gens.econ == mine and not dead do
		local ok, err = pcall(function() -- never calls step(): the watchdog's breadcrumb belongs to the farm
			if on.rebirth then
				rebirthOnce()
			end
			local bought = (on.weapon or on.upgrades) and spendOnce()
			if not on.farm and (on.forge or on.sell) then
				bank(function()
					return not on.farm and not dead
				end) -- with the farm off nothing else moves you, so the bank runs from here
			end
			if os.clock() - claimAt > CLAIM_EVERY then
				claimAt = os.clock()
				if on.index then
					claimIndex()
				end
				if on.equip then
					call(5, Msg.InvEquipBest)
				end
				if on.team then
					call(5, Msg.CompanionTeam, "Best")
				end
				if on.skills then
					equipSkills()
				end
			end
			if on.rewards and os.clock() - rewardAt > REWARD_EVERY then
				rewardAt = os.clock()
				claimRewards()
			end
			if bought then
				task.wait(0.3) -- straight round: there may be more to buy
			else
				task.wait(ECON_EVERY)
			end
		end)
		if not ok then
			first("economy error " .. tostring(err), err)
			task.wait(ECON_EVERY)
		end
	end
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Sword Loot", statusBar = true })
if not Window then
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "sword")
local Farm = Tab:AddLeftGroupbox("Farm", "swords")
local Train = Tab:AddLeftGroupbox("Train", "dumbbell")
local Spend = Tab:AddRightGroupbox("Spend", "coins")
local Claim = Tab:AddRightGroupbox("Claim and equip", "gift")

local function flag(key)
	return function(state)
		on[key] = state
	end
end

Farm:AddToggle("Farm", {
	Text = "自动刷关卡",
	Tooltip = "跳进下一关，让剑清场后继续；携带满或下一关太强时用游戏自带回家存入",
	Default = false,
	Callback = function(state)
		pcall(setFarm, state)
		if not state then
			say("farm off")
		end
	end,
})
Farm:AddToggle("Loot", {
	Text = "自动拾取",
	Tooltip = "刷取会跳到已清关卡的每个掉落并拾取。关闭刷取时，拾取范围内落下的东西",
	Default = false,
	Callback = function(state)
		pcall(setLoot, state)
	end,
})
Farm:AddToggle("Travel", {
	Text = "快速前往最深层关卡",
	Tooltip = "每次行程以游戏自带快速旅行开始（关卡 4、8、13、18……），前往你停止清场至少低 2 关的最深关卡，跳过便宜关卡",
	Default = false,
	Callback = flag("travel"),
})
Farm:AddToggle("Swap", {
	Text = "负重满时继续",
	Tooltip = "开：满携带仍继续向深处清场，并用每个更好掉落替换你最差碎片（更多拾取、更多图鉴发现）。关：携带满时立刻存入",
	Default = false,
	Callback = flag("swap"),
})
Farm:AddToggle("Forge", {
	Text = "自动锻造",
	Tooltip = "每次存入：跳到铁砧并用游戏自带 AutoFill 选择锻造（灵魂标签），同时剩 4 个材料。在自动出售之前运行",
	Default = false,
	Callback = flag("forge"),
})
Farm:AddToggle("Sell", {
	Text = "自动出售材料",
	Tooltip = "每次存入时：全部出售。同时开启自动锻造时，也会出售锻造剩余物",
	Default = false,
	Callback = flag("sell"),
})
Farm:AddInput("MaxStage", {
	Text = "最高关卡",
	Tooltip = "刷取永不越过此关卡。无法及时清掉的关卡会自行跳过，直到你的等级增长",
	Default = "35",
	Numeric = true,
	Finished = true,
	Callback = function(text)
		local n = tonumber(text)
		if n and n >= 1 then
			maxStage = math.floor(n)
			table.clear(park)
		end
	end,
})
local farmLine = Farm:AddLabel("-", true)

Train:AddToggle("Tap", {
	Text = "自动点击",
	Tooltip = "每秒点击 14 次力量（服务器会丢弃更快的连发），可在任意位置与刷取一起",
	Default = false,
	Callback = function(state)
		on.tap = state
		pcall(setTrain)
	end,
})
Train:AddToggle("Zone", {
	Text = "自动训练区域",
	Tooltip = "从任意位置在重生解锁的最佳区域训练。同时开启自动点击时比较两者并运行更好的（点击赢直到约 x15 区域）",
	Default = false,
	Callback = function(state)
		on.zone = state
		pcall(setTrain)
	end,
})
Train:AddToggle("Rebirth", {
	Text = "自动重生",
	Tooltip = "在等级 25 x（重生次数 + 1）时重生。只重置等级；每次重生 +50% 力量、+20% 金币",
	Default = false,
	Callback = flag("rebirth"),
})
local trainLine = Train:AddLabel("-", true)

Spend:AddToggle("Weapon", {
	Text = "自动购买更好的武器",
	Tooltip = "购买你能支付、强于已装备的游戏商店武器。游戏会自动装备。绝不购买 Robux 或仅锻造武器",
	Default = false,
	Callback = flag("weapon"),
})
Spend:AddToggle("Upgrades", {
	Text = "自动升满升级",
	Tooltip = "在已勾选升级上按游戏最大按钮，最便宜优先。与武器购买共享金币，最便宜优先",
	Default = false,
	Callback = flag("upgrades"),
})
Spend:AddDropdown("UpgradeList", {
	Text = "要购买的升级",
	Tooltip = "背包 = 携带槽位。力量 = 每次点击的力量。幸运 = 更稀有的掉落和锻造。磁铁 = 战利品飞向你",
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

Claim:AddToggle("Index", {
	Text = "自动领取图鉴",
	Tooltip = "每 30 秒：按图鉴标签领取全部装备、提升图鉴、领取已达成的每个材料里程碑",
	Default = false,
	Callback = flag("index"),
})
Claim:AddToggle("Rewards", {
	Text = "自动领取时长/每日/离线",
	Tooltip = "每 60 秒：全部领取时长奖励、每日奖励和离线奖励",
	Default = false,
	Callback = flag("rewards"),
})
Claim:AddToggle("EquipBest", {
	Text = "自动装备最佳装备",
	Tooltip = "游戏自带的装备最佳，每 30 秒及每次锻造后",
	Default = false,
	Callback = flag("equip"),
})
Claim:AddToggle("TeamBest", {
	Text = "自动装备最佳召唤",
	Tooltip = "游戏自带的装备最佳队伍，每 30 秒",
	Default = false,
	Callback = flag("team"),
})
Claim:AddToggle("Skills", {
	Text = "自动装备最佳技能",
	Tooltip = "每 30 秒：把最强已解锁技能放入槽位（伤害 x 锻造等级加成，来自游戏自己的技能表）。槽位 3 仅在有通行证时",
	Default = false,
	Callback = flag("skills"),
})

-- the raw event, not Net.OnClientEvent: that one may hold a single handler per message and push the game's out
local MainEvent = ReplicatedStorage:FindFirstChild("MainEvent", true)
if MainEvent and MainEvent:IsA("RemoteEvent") then
	table.insert(conns, MainEvent.OnClientEvent:Connect(onMain))
else
	warn("[sword] no MainEvent: with the carry full, the farm will not swap for better loot")
end

local note, nextStrip = "idle", 0
local lastP, lastAt, rate = lifetime(), os.clock(), 0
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
		local p = lifetime()
		rate = (p - lastP) / (now - lastAt)
		lastP, lastAt = p, now
		if on.farm or on.tap or on.zone then
			log(("rate: Power +%s/s, clears %d, picked %d, banks %d, forged %d, sold %d for %s (%s/min), coins %s, Level %s, kinds %d"):format(
				fmt(rate), stats.clears, stats.picked, stats.banks, stats.forged, stats.sold, fmt(stats.coins),
				fmt(stats.coins / math.max((now - stats.startAt) / 60, 1 / 60)), fmt(data().Coins), tostring(data().Level), kinds(now)
			))
		end
	end
	local d = data()
	local parked = {}
	for s in pairs(park) do
		table.insert(parked, s)
	end
	table.sort(parked)
	pcall(farmLine.SetText, farmLine, ("stage %d, cap %d, parked %s, clears %d, picked %d"):format(
		stageNow, capStage(), #parked > 0 and table.concat(parked, ",") or "-", stats.clears, stats.picked
	))
	pcall(trainLine.SetText, trainLine, ("running %s, best zone x%s, rebirth %s"):format(trainMode, tostring(zoneMult), tostring(d.Rebirth)))
	pcall(Window.SetStatus, Window, {
		{ "Power/s", fmt(rate) },
		{ "Level", tostring(d.Level or "?") },
		{ "Rebirth", tostring(d.Rebirth or "?") },
		{ "Coins", fmt(d.Coins) },
		{ "Carry", ("%d/%d"):format(attr("TripCarry"), attr("TripCap")) },
		{ "Now", note },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("SwordLoot", {})

table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

gens.econ += 1
task.spawn(econLoop, gens.econ)

task.spawn(function() -- watchdog: a parked farm thread cannot report itself
	while not dead do
		task.wait(5)
		if on.farm and os.clock() - markAt > STUCK_AFTER then
			warn(("[sword] stuck %ds at: %s"):format(os.clock() - markAt, mark))
			markAt = os.clock()
		end
	end
end)

-- close ----------------------------------------------------------------------
local function stopAll()
	for k in pairs(on) do
		on[k] = false
	end
	for k in pairs(gens) do
		gens[k] += 1
	end
	dead = true
	task.spawn(fire, Msg.TrainZoneUpdate, 0) -- the gate may make it wait; teardown must not
end

Library:OnUnload(function()
	stopAll()
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
	getgenv().swordLootStop = nil
end)

getgenv().swordLootStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().swordLootStop = nil
end
