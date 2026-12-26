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

--[[ Sword to Loot -- farm Power or dungeon loot, forge the best sword, sell, armor, rebirth, claims (106053668011557)

     FARM    : two modes, one toggle. "Training dummy" stands beside the best dummy your rebirths unlock and
               lets the game's own auto-attack hit it (the game swings by itself when a dummy is in reach):
               measured ~600 Power/s at tier 2. "Dungeon" walks the corridor stage by stage (Workspace.StageCheck),
               waits for the stage to clear, picks up the drops (Pickup is range-checked by the server: "Too far
               away" at 19 studs) and, when the carry is full, the stage cap is hit or health drops, teleports to
               the spawn and calls StageService.Return, the game's own Return button. Drops of a stage are lost
               when the next one clears, so they are picked before moving on. Death wipes the carry.
     FORGE   : ForgeService.BeginForge(materials) -> Hammer(sessionId) per swing -> FinishForge(1, nil, sessionId).
               The cut and the mesh profile are client visuals; the server took a forge with no profile (probed:
               W32, mult 5.3). A sword's mult is the AVERAGE of its materials' Multiple (MaterialHelper
               .blendMultiplier; probed: (4.6+6.5+4.8)/3 = 5.3 = the server's answer), so the best sword is the
               top-Multiple materials, as few as the minimum 3. Each forge takes the best remaining ones.
     EQUIP   : WeaponInvService.Equip(uid) for the highest-mult sword (probed, the held Tool swaps).
     SELL    : swords other than the equipped best and the locked ones (SellBatch), and optionally materials
               beyond the best N (Sell). Position-free, probed from 100 studs away.
     ARMOR   : ArmorService.Buy(id) for the most expensive armor you can afford above your best (probed A3).
     REBIRTH : ProgressService.Rebirth() when LevelHelper.getLevel(power) reaches the next RequireLevel (probed:
               #3 at level 83, resets Power, +2500 coins). Online rewards are claimed first (they scale with Power).
     CLAIMS  : OnlineRewardService.Claim("OLn") for every reached tier (probed OL1: +10532 Power) and
               IndexService.Claim("IRn") for every reached tier (probed IR2: +1 bag slot).

     Movement: on foot (Humanoid:MoveTo + pathfinding) plus the game's own Return teleport. Probed hops: 5..80
     studs stuck, 130 reverted a second later, so "Hop between stages" (off by default) chains 70-stud hops.
     Training dummies 7-9 are Robux tiers: never stood next to.
     Not wired: DailyRewardService.Claim (works the same way, ask), Robux upgrades (UpgradeService.PromptRobux).

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().swordToLootStop() ]]

-- config ---------------------------------------------------------------------
local CALL_GAP = 0.12 -- least gap between any two remote calls; a burst of kinds is the kick shape in sister games
local CALL_TIMEOUT = 10 -- an invoke that never returns is given up on after this
local HAMMER_GAP = 0.65 -- between Hammer calls; the server wants at least 0.5 (hammerUnlockAt), raise if swings are refused
local FORGE_EVERY = 2
local SELL_EVERY = 4
local ARMOR_EVERY = 3
local REBIRTH_EVERY = 5
local REWARD_EVERY = 10
local EQUIP_EVERY = 5
local INDEX_EVERY = 10
local FARM_BEAT = 0.5 -- the farm director's idle beat
local WALK_LEG = 4 -- one pathfinding waypoint may take this long before it is skipped
local DUMMY_STAND = 5 -- studs from the dummy to stand, on the side away from the Robux dummies
local HOP_STEP = 70 -- longest single hop of the optional teleport mode; 80 held in the probe, 130 reverted
local HOP_SETTLE = 0.35 -- wait after a hop, then check it held; raise if hops read as reverted
local HOP_MIN = 25 -- legs shorter than this are walked
local PICKUP_REACH = 8 -- walk to within this of a drop before Pickup (server refuses at ~19)
local DROP_WAIT = 1.5 -- after a clear, wait this long for the drops to appear before calling the stage empty
local CLEAR_WAIT = 20 -- a stage that is not cleared inside this is too hard: go home
local HURT = 0.5 -- go home from the dungeon below this health fraction
local HEAL_WAIT = 12 -- after a hurt trip wait up to this for health to come back
local WATCHDOG = 30 -- a loop whose step mark stops moving this long is reported

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local PathfindingService = game:GetService("PathfindingService")
local player = Players.LocalPlayer

if getgenv and getgenv().swordToLootStop then
	getgenv().swordToLootStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[swordtoloot]", ...)
end

local seen = {}
local function first(name, ...)
	if not seen[name] then
		seen[name] = true
		log("first", name, ...)
	end
end

-- The strip is drained from a Heartbeat (our own identity); a loop thread writing to the window
-- throws "lacking capability Plugin" after its first task.wait.
local note, lastSaid = "idle", nil
local function say(msg)
	note = msg
	if msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

-- game -----------------------------------------------------------------------
local okLoad, Knit, MaterialHelper, ArmorConfig, IndexRewardHelper, LevelHelper, RebirthHelper, TrainHelper =
	pcall(function()
		local H = ReplicatedStorage:WaitForChild("Helpers", 15)
		return require(ReplicatedStorage.Packages.Knit),
			require(H.MaterialHelper),
			require(H.ArmorHelper.ArmorConfig),
			require(H.IndexRewardHelper),
			require(H.LevelHelper),
			require(H.RebirthHelper),
			require(H.TrainHelper)
	end)
if not okLoad then
	warn("[swordtoloot] the game's modules did not load:", Knit)
	return
end
local DC = Knit.GetController("DataController")
local TZC = Knit.GetController("TrainZoneController")

local services = {}
-- Every remote call goes through here: one call per CALL_GAP slot (slots are reserved before yielding so two
-- loops cannot fire together), and a clock on the invoke so a parked handler cannot park the loop.
-- Returns what :await() returns: true, then whatever the server answered.
local nextCall = 0
local function rpc(service, method, ...)
	local now = os.clock()
	local at = math.max(now, nextCall)
	nextCall = at + CALL_GAP
	if at > now then
		task.wait(at - now)
	end
	local args, n = table.pack(...), select("#", ...)
	local result
	task.spawn(function()
		local okc, res = pcall(function()
			services[service] = services[service] or Knit.GetService(service)
			return table.pack(services[service][method](services[service], table.unpack(args, 1, n)):await())
		end)
		result = okc and res or table.pack(false, tostring(res))
	end)
	local t0 = os.clock()
	while not result and os.clock() - t0 < CALL_TIMEOUT do
		task.wait()
	end
	if not result then
		return false, "timeout"
	end
	return table.unpack(result, 1, result.n)
end

local function data()
	local ok, d = pcall(DC.GetAll, DC)
	return ok and type(d) == "table" and d or nil
end

local SUFFIX = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx" }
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

local stats = { forged = 0, sold = 0, armor = 0, rebirths = 0, claims = 0, trips = 0, drops = 0, equips = 0 }

-- breadcrumbs: every loop marks its step, a watchdog names the one that stopped moving
local marks = {}
local function step(loop, what)
	marks[loop] = { what, os.clock() }
end

-- loops ----------------------------------------------------------------------
-- One generation counter per toggle: off-then-on inside one interval must not leave the old thread alive.
local loops = {}
local function makeLoop(name, every, pass)
	local L = { on = false, gen = 0 }
	function L.set(state)
		L.on = state
		L.gen += 1
		if not state then
			marks[name] = nil
			return
		end
		local mine = L.gen
		task.spawn(function()
			while L.on and L.gen == mine do
				step(name, "pass")
				local okPass, err = pcall(pass, function()
					return L.on and L.gen == mine
				end)
				if not okPass then
					warn("[swordtoloot]", name, "pass threw:", err)
				end
				task.wait(every)
			end
		end)
	end
	loops[name] = L
	return L
end

-- character ------------------------------------------------------------------
local function root()
	local c = player.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end
local function humanoid()
	local c = player.Character
	return c and c:FindFirstChildOfClass("Humanoid")
end
local function flat(a, b)
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

-- On foot: the dossier rates teleports kick-weighted. Pathfinds in waypoints, falls back to a straight
-- MoveTo when no path exists. Returns whether it ended within tol studs (horizontal) of dest.
local function walkTo(dest, alive, tol)
	tol = tol or 4
	local r, h = root(), humanoid()
	if not (r and h) or h.Health <= 0 then
		return false
	end
	local path = PathfindingService:CreatePath({ AgentRadius = 2, AgentHeight = 5, AgentCanJump = true })
	local okPath = pcall(function()
		path:ComputeAsync(r.Position, dest)
	end)
	local pts = { { Position = dest, Action = Enum.PathWaypointAction.Walk } }
	if okPath and path.Status == Enum.PathStatus.Success then
		pts = path:GetWaypoints()
	else
		first("nopath", tostring(dest))
	end
	for _, w in ipairs(pts) do
		if not alive() then
			return false
		end
		if w.Action == Enum.PathWaypointAction.Jump then
			h.Jump = true
		end
		h:MoveTo(w.Position)
		local t0, reissue = os.clock(), os.clock()
		r = root()
		while r and flat(r.Position, w.Position) > 3.5 and os.clock() - t0 < WALK_LEG do
			if not alive() or h.Health <= 0 then
				return false
			end
			task.wait(0.1)
			if os.clock() - reissue > 1.5 then
				reissue = os.clock()
				h:MoveTo(w.Position)
			end
			r = root()
		end
	end
	r = root()
	return r ~= nil and flat(r.Position, dest) <= tol
end

-- Optional: cover a long leg in hops of at most HOP_STEP studs (probed: 5..80 held, 130 reverted a second
-- later). A hop that does not hold turns hopping off for the session and the leg is walked.
local hopOn, hopBroken = false, false
local function travel(dest, alive, tol)
	if hopOn and not hopBroken then
		local c = player.Character
		local r = root()
		while c and r and alive() and flat(r.Position, dest) > HOP_MIN do
			local d = Vector3.new(dest.X - r.Position.X, 0, dest.Z - r.Position.Z)
			local stepLen = math.min(HOP_STEP, d.Magnitude)
			local spot = r.Position + d.Unit * stepLen
			c:PivotTo(CFrame.new(spot.X, dest.Y + 3, spot.Z))
			task.wait(HOP_SETTLE)
			r = root()
			if not r or flat(r.Position, spot) > 8 then
				hopBroken = true
				warn("[swordtoloot] a hop did not hold, walking from now on")
				break
			end
			first("hop", math.floor(stepLen))
		end
	end
	return walkTo(dest, alive, tol)
end

-- forge ----------------------------------------------------------------------
-- Pure: the n units with the highest score (ties by id), as {id=count}, their average score and the unit count.
local function pickUnits(bag, n, score)
	local ids = {}
	for id, c in pairs(bag) do
		if c > 0 then
			ids[#ids + 1] = id
		end
	end
	table.sort(ids, function(a, b)
		local sa, sb = score(a), score(b)
		if sa ~= sb then
			return sa > sb
		end
		return a < b
	end)
	local pick, left, sum = {}, n, 0
	for _, id in ipairs(ids) do
		if left <= 0 then
			break
		end
		local take = math.min(bag[id], left)
		pick[id] = take
		left -= take
		sum += score(id) * take
	end
	local units = n - left
	return pick, units > 0 and sum / units or 0, units
end
do
	local sc = { A = 4.6, B = 6.5, C = 4.8, D = 1 }
	local pick, avg, units = pickUnits({ A = 1, B = 1, C = 1, D = 5 }, 3, function(id)
		return sc[id]
	end)
	assert(pick.A == 1 and pick.B == 1 and pick.C == 1 and not pick.D and units == 3, "pickUnits takes the best")
	assert(math.abs(avg - 5.3) < 1e-9, "pickUnits averages (the probed forge: 5.3)")
	local _, _, short = pickUnits({ A = 1 }, 3, function()
		return 1
	end)
	assert(short == 1, "pickUnits reports a short bag")
end

local function materialScore(id)
	local info = MaterialHelper.getInfo(id)
	local mult = tonumber(info and info.Multiple) or 0
	local fx = 0
	for _ in ipairs(MaterialHelper.getEffects(id) or {}) do
		fx += 1
	end
	return mult + fx * 1e-3 -- the effect count only breaks ties: the sword's mult is the plain average
end

-- {id = count} of the materials in the bag a forge may use (not locked, usable in a normal forge)
local function forgeBag(d)
	local locks = (d.itemLocks and d.itemLocks.Material) or {}
	local bag = {}
	for _, b in ipairs(d.backpack or {}) do
		local id = b.id
		if type(id) == "string" and id:match("^M%d+$") and MaterialHelper.exists(id) and not locks[id]
			and MaterialHelper.canForgeWith(id, "Normal") then
			bag[id] = (bag[id] or 0) + (tonumber(b.count) or 0)
		end
	end
	return bag
end

local forgeUnits, forgeMinMult = 3, 0

local function forgeOnce()
	local d = data()
	if not d then
		return false
	end
	local minMats = (tonumber(forgeUnits) or 3)
	local pick, avg, units = pickUnits(forgeBag(d), minMats, materialScore)
	if units < minMats then
		say(("forge: %d/%d materials"):format(units, minMats))
		return false
	end
	if avg < forgeMinMult then
		say(("forge: best sword would be x%.2f, under your minimum"):format(avg))
		return false
	end
	step("forge", "begin")
	local ok, ctx, err = rpc("ForgeService", "BeginForge", pick)
	if not ok or type(ctx) ~= "table" or not ctx.sessionId then
		say("forge refused: " .. tostring(err or ctx))
		return false
	end
	first("beginforge", ctx.kind, ctx.rarity, ctx.mult, ctx.hammers)
	-- no alive() check from here: a session left open has to be finished (the whole run is ~4-6s)
	for i = 1, tonumber(ctx.hammers) or 6 do
		step("forge", "hammer " .. i)
		task.wait(HAMMER_GAP)
		local okH, rep = rpc("ForgeService", "Hammer", ctx.sessionId)
		if not okH or type(rep) ~= "table" then
			warn("[swordtoloot] hammer", i, "refused:", tostring(rep))
		end
	end
	step("forge", "finish")
	task.wait(HAMMER_GAP)
	local okF, entry = rpc("ForgeService", "FinishForge", 1, nil, ctx.sessionId)
	if okF and type(entry) == "table" then
		stats.forged += 1
		first("finishforge", entry.id, entry.mult)
		say(("forged %s x%.2f from %s"):format(tostring(entry.id), tonumber(entry.mult) or 0, fmt(units) .. " mats"))
		return true
	end
	warn("[swordtoloot] FinishForge refused:", tostring(entry))
	return false
end

makeLoop("forge", FORGE_EVERY, function(alive)
	while alive() and forgeOnce() do
		task.wait(0.2)
	end
end)

-- sell / equip ---------------------------------------------------------------
local function bestWeapon(d)
	local best, bm
	for uid, w in pairs(d.weapons or {}) do
		local m = tonumber(w.mult) or 0
		if not bm or m > bm then
			best, bm = uid, m
		end
	end
	return best, bm
end

local function equipBest()
	local d = data()
	if not d then
		return
	end
	local best = bestWeapon(d)
	if best and best ~= d.equippedWeapon then
		step("equip", "equip")
		local ok, res = rpc("WeaponInvService", "Equip", best)
		if ok and res == true then
			stats.equips += 1
			first("equip", d.weapons[best].id, d.weapons[best].mult)
		end
	end
end
makeLoop("equip", EQUIP_EVERY, equipBest)

makeLoop("sellW", SELL_EVERY, function()
	equipBest() -- never sell something better than what is held
	local d = data()
	if not d then
		return
	end
	local best = bestWeapon(d)
	local uids = {}
	for uid, w in pairs(d.weapons or {}) do
		if uid ~= d.equippedWeapon and uid ~= best and not w.locked then
			uids[#uids + 1] = uid
		end
	end
	if #uids == 0 then
		return
	end
	step("sellW", "sell " .. #uids)
	local ok, success, coins = rpc("WeaponInvService", "SellBatch", uids)
	first("sellbatch", ok, success, coins)
	if ok and success == true then
		stats.sold += #uids
		say(("sold %d swords for %s"):format(#uids, fmt(coins)))
	else
		warn("[swordtoloot] SellBatch refused:", tostring(success), tostring(coins))
	end
end)

makeLoop("sellM", SELL_EVERY, function()
	local d = data()
	if not d then
		return
	end
	local bag = forgeBag(d)
	local keep = pickUnits(bag, tonumber(forgeUnits) or 3, materialScore) -- what the next forge would use
	for id, c in pairs(bag) do
		local extra = c - (keep[id] or 0)
		if extra > 0 then
			step("sellM", "sell " .. id)
			local ok, success, coins = rpc("MaterialService", "Sell", id, extra)
			first("sellmat", id, extra, ok, success, coins)
			if ok and success == true then
				stats.sold += extra
			end
		end
	end
end)

-- armor ----------------------------------------------------------------------
makeLoop("armor", ARMOR_EVERY, function()
	local d = data()
	if not d then
		return
	end
	local owned = (d.armors and d.armors.owned) or {}
	local bestPrice = 0
	for id, has in pairs(owned) do
		local a = has and ArmorConfig[id]
		if a and a.Price > bestPrice then
			bestPrice = a.Price
		end
	end
	local pickId, pickPrice
	for id, a in pairs(ArmorConfig) do
		local p = a.Price
		if type(p) == "number" and not owned[id] and p > bestPrice and p <= (d.coins or 0)
			and (not pickPrice or p > pickPrice) then
			pickId, pickPrice = id, p
		end
	end
	if not pickId then
		return
	end
	step("armor", "buy " .. pickId)
	local ok, success, res = rpc("ArmorService", "Buy", pickId)
	if ok and success == true then
		stats.armor += 1
		say(("bought armor %s for %s"):format(pickId, fmt(pickPrice)))
		first("armor", pickId, pickPrice)
	else
		warn("[swordtoloot] armor refused:", pickId, tostring(success), tostring(res))
	end
end)

-- claims ---------------------------------------------------------------------
local function claimOnline()
	local ok, state = rpc("OnlineRewardService", "GetState")
	if not (ok and type(state) == "table" and type(state.tiers) == "table") then
		return
	end
	for _, t in ipairs(state.tiers) do
		if t.canClaim and not t.claimed then
			step("rewards", "claim " .. t.id)
			local okC, success, res = rpc("OnlineRewardService", "Claim", t.id)
			if okC and success == true then
				stats.claims += 1
				first("online", t.id)
				say("claimed online reward " .. t.id)
			else
				warn("[swordtoloot] online claim refused:", t.id, tostring(success), tostring(res))
			end
		end
	end
end
makeLoop("rewards", REWARD_EVERY, claimOnline)

makeLoop("index", INDEX_EVERY, function()
	local d = data()
	if not d then
		return
	end
	local idx = d.index or {}
	local claimed = idx.claimed or {}
	local collected = {}
	for _, ty in ipairs(IndexRewardHelper.getTypes()) do
		local n = 0
		for _, c in pairs(idx[ty:lower()] or {}) do
			if (tonumber(c) or 0) > 0 then
				n += 1
			end
		end
		collected[ty] = n
	end
	for _, id in ipairs(IndexRewardHelper.getList()) do
		local ty = IndexRewardHelper.getType(id)
		if not claimed[id] and collected[ty] and IndexRewardHelper.getCount(id) <= collected[ty] then
			step("index", "claim " .. id)
			local ok, success, res = rpc("IndexService", "Claim", id)
			if ok and success == true then
				stats.claims += 1
				first("index", id)
				say("claimed index " .. id)
			else
				warn("[swordtoloot] index claim refused:", id, tostring(success), tostring(res))
			end
		end
	end
end)

-- rebirth --------------------------------------------------------------------
makeLoop("rebirth", REBIRTH_EVERY, function()
	local d = data()
	if not d then
		return
	end
	local level = LevelHelper.getLevel(tonumber(d.power) or 0)
	if not RebirthHelper.canRebirth(level, tonumber(d.rebirths) or 0) then
		return
	end
	claimOnline() -- the SwordPower rewards scale with the Power a rebirth resets
	step("rebirth", "rebirth")
	local ok, success, res = rpc("ProgressService", "Rebirth")
	if ok and success == true then
		stats.rebirths += 1
		say(("rebirth #%s"):format(tostring(type(res) == "table" and res.rebirths or "?")))
		first("rebirth", type(res) == "table" and res.rebirths)
	else
		warn("[swordtoloot] rebirth refused:", tostring(success), tostring(res))
	end
end)

-- farm -----------------------------------------------------------------------
local farmMode, maxStage, pickFrom = "Dungeon", 3, 1

local function liveDummies()
	local live = workspace:FindFirstChild("Live")
	local mobs = live and live:FindFirstChild("Mob")
	local out = {}
	for _, m in ipairs(mobs and mobs:GetChildren() or {}) do
		if m:IsA("BasePart") and m:GetAttribute("Id") == "Dummy" then
			out[#out + 1] = m
		end
	end
	return out
end

-- Stand beside the best dummy the game says is yours, on the side away from the dummies that are not
-- (a locked one nearest to you pops the Robux purchase prompt).
local function dummySpot()
	local all, best, bb = liveDummies(), nil, -1
	local locked = {}
	for _, m in ipairs(all) do
		if TZC:IsUnlocked(m) then
			local b = TrainHelper.getBonus(tonumber(m:GetAttribute("TrainTier")) or 0) or 0
			if b > bb then
				best, bb = m, b
			end
		else
			locked[#locked + 1] = m.Position
		end
	end
	if not best then
		return nil
	end
	local away = Vector3.new(1, 0, 0)
	if #locked > 0 then
		local c = Vector3.zero
		for _, p in ipairs(locked) do
			c += p
		end
		c /= #locked
		local v = Vector3.new(best.Position.X - c.X, 0, best.Position.Z - c.Z)
		if v.Magnitude > 1 then
			away = v.Unit
		end
	end
	return best.Position + away * DUMMY_STAND, best
end

local function stageAttr()
	return tonumber(player:GetAttribute("DungeonStage")) or 1
end

local function stageMid(n)
	local sc = workspace:FindFirstChild("StageCheck")
	local a = sc and sc:FindFirstChild("Level" .. n)
	local b = sc and sc:FindFirstChild("Level" .. (n + 1))
	if not (a and b) then
		return nil
	end
	return Vector3.new((a.Position.X + b.Position.X) / 2, 45, (a.Position.Z + b.Position.Z) / 2)
end

local function healthy()
	local h = humanoid()
	return h ~= nil and h.Health > 0 and h.Health / math.max(h.MaxHealth, 1) >= HURT
end

-- the game's own Return button: teleport to the spawn, then StageService.Return banks the carry
local function goHome(why)
	local c, sp = player.Character, workspace:FindFirstChildWhichIsA("SpawnLocation", true)
	if c and sp and humanoid() and humanoid().Health > 0 then
		c:PivotTo(sp.CFrame + Vector3.new(0, 3, 0))
	end
	local ok, success, banked = rpc("StageService", "Return")
	stats.trips += 1
	first("return", ok, success, banked)
	say(("home (%s), banked %s"):format(why, tostring(banked)))
end

local function collectDrops(alive)
	-- the stage counter ticks on the clear; the drops land a moment later (hopping got there first)
	local ok, list
	local t0 = os.clock()
	repeat
		ok, list = rpc("DropService", "GetMine")
		if ok and type(list) == "table" and #list > 0 then
			break
		end
		task.wait(0.2)
	until not alive() or os.clock() - t0 > DROP_WAIT
	if not ok or type(list) ~= "table" then
		return
	end
	log("stage", stageAttr() - 1, "drops on the ground:", #list, "carry", player:GetAttribute("PickupUsed"))
	table.sort(list, function(a, b)
		return (MaterialHelper.getPrice(a.matId) or 0) > (MaterialHelper.getPrice(b.matId) or 0)
	end)
	local limit = tonumber(player:GetAttribute("PickupLimit")) or 6
	for _, dr in ipairs(list) do
		if not alive() or not healthy() then
			return
		end
		if (tonumber(player:GetAttribute("PickupUsed")) or 0) >= limit then
			return
		end
		step("farm", "drop " .. tostring(dr.matId))
		local r = root()
		if r and flat(r.Position, dr.pos) > PICKUP_REACH then
			walkTo(dr.pos, alive, PICKUP_REACH - 1)
		end
		local okP, success, res = rpc("DropService", "Pickup", dr.id)
		if okP and success == true then
			stats.drops += 1
			first("pickup", dr.matId, res)
		else
			first("pickup-refused", tostring(res))
		end
	end
end

local function dungeonTrip(alive)
	local limit = tonumber(player:GetAttribute("PickupLimit")) or 6
	local j = stageAttr()
	while alive() do
		local target = stageMid(j)
		if not target then
			break -- past the last stage
		end
		step("farm", "walk to stage " .. j)
		say("dungeon: stage " .. j)
		travel(target, alive, 12)
		local t0 = os.clock()
		while alive() and healthy() and stageAttr() <= j and os.clock() - t0 < CLEAR_WAIT do
			task.wait(0.2)
		end
		if not alive() then
			return true -- stopped, not failed
		end
		if not healthy() then
			goHome("hurt")
			return true
		end
		if stageAttr() <= j then
			goHome("stage " .. j .. " not cleared")
			return true
		end
		if j >= pickFrom then
			collectDrops(alive)
		end
		if (tonumber(player:GetAttribute("PickupUsed")) or 0) >= limit then
			break
		end
		if j >= maxStage then
			break
		end
		j += 1
	end
	if player:GetAttribute("InDungeon") then
		goHome("trip done")
	end
	return true
end

makeLoop("farm", FARM_BEAT, function(alive)
	local h = humanoid()
	if not h or h.Health <= 0 or not root() then
		say("waiting for character")
		return
	end
	if farmMode == "Training dummy" then
		if player:GetAttribute("InDungeon") then
			goHome("to train")
			return
		end
		local spot = dummySpot()
		if not spot then
			say("no unlocked dummy in reach")
			return
		end
		if flat(root().Position, spot) > 3 then
			step("farm", "walk to dummy")
			say("walking to the dummy")
			walkTo(spot, alive, 3)
		else
			say("training")
		end
		return
	end
	if not player:GetAttribute("InDungeon") then
		if not healthy() then
			local t0 = os.clock()
			while alive() and not healthy() and os.clock() - t0 < HEAL_WAIT do
				task.wait(0.5)
			end
		end
		local first1 = stageMid(1)
		if not first1 then
			say("no StageCheck in the world")
			return
		end
		say("walking to the dungeon")
		travel(first1, alive, 12)
	end
	dungeonTrip(alive)
end)

-- watchdog -------------------------------------------------------------------
local watching = true
task.spawn(function()
	while watching do
		task.wait(5)
		for name, m in pairs(marks) do
			if loops[name] and loops[name].on and os.clock() - m[2] > WATCHDOG then
				warn(("[swordtoloot] %s stuck %ds at: %s"):format(name, os.clock() - m[2], m[1]))
				m[2] = os.clock()
			end
		end
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Sword to Loot", statusBar = true })
if not Window then
	watching = false
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "swords")
local Farm = Tab:AddLeftGroupbox("Farm", "swords")
local Craft = Tab:AddRightGroupbox("Forge and sell", "hammer")
local Prog = Tab:AddLeftGroupbox("Progress", "trending-up")

local function toggle(box, idx, text, tip, loopName)
	return box:AddToggle(idx, {
		Text = text,
		Tooltip = tip,
		Default = false,
		Callback = function(state)
			loops[loopName].set(state)
		end,
	})
end

toggle(Farm, "Farm", "Auto Farm", "Runs the mode picked below", "farm")
Farm:AddDropdown("Mode", {
	Text = "刷取模式",
	Tooltip = "训练假人：站在已解锁最佳假人旁，让游戏自动攻击练力量（约 600/秒）。地下城：走关卡、拾取掉落、用游戏返程存入",
	Values = { "Dungeon", "Training dummy" },
	Default = "Dungeon",
	Multi = false,
	Callback = function(picked)
		farmMode = picked
	end,
})
Farm:AddInput("MaxStage", {
	Text = "地下城：最深层关卡",
	Tooltip = "行程在此关卡后折返，或携带满或血量低时。更深关卡掉更好材料但打得更痛；死亡会清空携带",
	Default = "3",
	Numeric = true,
	Finished = true,
	Callback = function(text)
		local n = math.floor(tonumber(text) or 0)
		if n >= 1 and n <= 21 then
			maxStage = n
		end
	end,
})

Farm:AddToggle("Hop", {
	Text = "关卡间跳跃",
	Tooltip = "用 70 stud 的传送代替走路穿越关卡。探测中可保持最多 80 stud 的跳跃，130 会回退；服务器规则偏向踢人，所以默认关闭。如果跳跃不能保持，它会自动关闭并走路",
	Default = false,
	Callback = function(state)
		hopOn = state
		if state then
			hopBroken = false
		end
	end,
})

Farm:AddInput("PickFrom", {
	Text = "地下城：从关卡拾取",
	Tooltip = "携带只装约 10 个掉落且满则结束行程，所以浅关卡会用便宜材料填满。设为你值得拾取的第一关；更早的关卡会清但不拾取",
	Default = "1",
	Numeric = true,
	Finished = true,
	Callback = function(text)
		local n = math.floor(tonumber(text) or 0)
		if n >= 1 and n <= 21 then
			pickFrom = n
		end
	end,
})

toggle(Craft, "Forge", "Auto Forge", "Forges the best sword your materials allow, again and again while 3+ usable ones are left. Skips locked materials", "forge")
Craft:AddInput("Units", {
	Text = "每把剑材料",
	Tooltip = "剑的倍率是其材料的平均值，所以用你最好的材料取最小值（3）能造出最强剑。更多单位会稀释",
	Default = "3",
	Numeric = true,
	Finished = true,
	Callback = function(text)
		local n = math.floor(tonumber(text) or 0)
		if n >= 3 and n <= 12 then
			forgeUnits = n
		end
	end,
})
Craft:AddInput("MinMult", {
	Text = "仅高于倍率时锻造",
	Tooltip = "如果锻造的剑弱于此值就等待（0 = 用最佳材料锻造任意结果）",
	Default = "0",
	Numeric = true,
	Finished = true,
	Callback = function(text)
		forgeMinMult = math.max(tonumber(text) or 0, 0)
	end,
})
toggle(Craft, "Equip", "Auto Equip Best Sword", "Equips the sword with the highest mult", "equip")
toggle(Craft, "SellW", "Auto Sell Swords", "Sells every sword except the best one, the equipped one and locked ones", "sellW")
toggle(Craft, "SellM", "Auto Sell Materials", "Sells the materials beyond your best N (N = Materials per sword). Off while you want to forge them", "sellM")

toggle(Prog, "Armor", "Auto Buy Armor", "Buys the most expensive armor you can afford that beats your best", "armor")
toggle(Prog, "Rebirth", "Auto Rebirth", "Rebirths as soon as your level allows. Resets Power (the rebirth bonus stays)", "rebirth")
toggle(Prog, "Online", "Auto Claim Online Rewards", "Claims every online-reward tier as it is reached", "rewards")
toggle(Prog, "Index", "Auto Claim Index", "Claims every index reward tier you have collected enough for", "index")

local conns = {}
local VirtualUser = game:GetService("VirtualUser")
table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

local nextStrip = 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	local t = os.clock()
	if t < nextStrip then
		return
	end
	nextStrip = t + 0.5
	local d = data()
	if not d then
		return
	end
	local ok, level = pcall(LevelHelper.getLevel, tonumber(d.power) or 0)
	pcall(Window.SetStatus, Window, {
		{ "Coins", fmt(d.coins) },
		{ "Power", fmt(d.power) },
		{ "Lv", ok and tostring(level) or "?" },
		{ "Rebirths", tostring(d.rebirths or 0) },
		{ "Forged", stats.forged },
		{ "Sold", stats.sold },
		{ "Now", note },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("SwordToLoot", {})

-- close ----------------------------------------------------------------------
local function stopAll()
	for _, L in pairs(loops) do
		L.set(false)
	end
	watching = false
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().swordToLootStop = nil
end)

getgenv().swordToLootStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().swordToLootStop = nil
end
