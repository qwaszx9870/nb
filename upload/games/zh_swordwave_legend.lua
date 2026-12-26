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

--[[ Swordwave Legend -- hop-run the stage road for Wins, click for Power, equip, rebirth, spend, raid (113220849219354)

     WINS    : a LAP. RequestReturnHub, equip the best weapon, hop out to the road and hop to each stage's entry
               in steps of 120 studs or less. The game's own pet / sword clears the stage within ~1.5s of you being
               in it and the client reports it (ReportCombat Cleared), so the whole lap is hops and a wait for Wins
               to change. Stage pay grows about 4x per stage (stage 1 = 2, stage 14 = 335K at 25K per click), and a
               stage pays once per trip from the hub (revisiting inside a trip paid 0, six of six), so a lap is
               hub -> stage 1 .. N -> hub. A lap to stage 14 earned ~760K Wins in 28s.
     WAVEDASH: the shop row Wavestep, 17.5K rebirth balance for level 1 (a second 149-Robux button sits beside it; this
               script only ever spends balance). Owned and armed (SetWavestepArmed), leaving the hub does it all on
               its own, nothing to fire: after the game's ~2.3s spawn hold the server clears every stage you can
               one-shot at once, up to its coverage cap (stage 50 at level 1), pays them together, moves CurrentStage
               past them and teleports you to the first stage it did not cover; the pet clears that one normally.
               Probed: stage 1 -> 27, +2B Wins at 2.5s, teleport at 3.3s, stage 27 paid +11B at 7s. A lap went from
               ~45s to 3-16s. The lap therefore always works from UI.currentStage(), never from 1. The "Use WaveDash"
               toggle only arms it if the player has not, and disarms again only what it armed.
     DEPTH   : the lap goes as deep as it still gets paid. The first stage that pays nothing (or the first time health
               drops under HP_FLOOR) is remembered with your Power at that moment, and is tried again only once Power
               is CAP_RETRY times higher. Stage 15 cost 290 of 1000 health at 5e5 Power; stage 14 is where it stopped
               paying at weapon 3.
     POWER   : TrainClick at ~9/s from its own thread. The server credits at most ~8.4 clicks/s (sent 5/10/20/25 per
               second: 5.4 / 7.8 / 8.4 / 8.4 credited), so 9 saturates it. Needs no stand, no walking.
     WEAPON  : weapons unlock by Wins on their own; you EQUIP one by touching its pad (Workspace.MainHub.WeaponTerrace
               .WeaponSlot_NN.Pad), so the script hops onto the highest unlocked pad in the hub. Weapon 8 was x1400 on
               click power. Auto Equip Best is a Robux-priced shop row, not wired.
     REBIRTH : RequestRebirth when pending >= 1 and the power multiplier it buys, (1 + 0.1*(balance+pending)) /
               (1 + 0.1*balance), is at least REBIRTH_GAIN. Measured: 8 -> 326 balance made click power x33.6, and
               three laps (95s) later it stood at 1.8M per click, depth 19, weapon 10, 87M Wins. The game's own preview
               says "Low value" because it does not count the weapons coming back. Resets Power, Wins, weapons, stage.
     UPGRADE : Dojo (RequestDojoUpgrade) whenever the snapshot says it can; shop rows (BuyRebirthUpgrade(id)) only when
               the cost is under 1/SHOP_HEADROOM of your balance, because the balance IS the rebirth multiplier.
     PETS    : EquipBestPets on a timer (blocked while a raid runs).
     RAID    : the Rift schedule (a boss every 20 min, join window opens 60s before the fight): RiftNetwork.Request
               "RiftJoin" {intervalId}, reply eligibility "Joined". The server teleports you to the arena (-2400, 32,
               -782), the pet fights by itself (RiftPetAppliedDamage) and the 3-player boss fell in ~2 min with no
               input; player attribute RiftActive is true throughout and the game puts you back at (4, 140) after.
               Rewards are trait tickets / seals / fusion tokens on boss-% milestones, which this script does not
               spend. A join stops the director first (hops from the arena would be hundreds of studs); a raid costs
               ~2-5 of every 20 minutes of laps, so it is off unless ticked.

     Hop ceilings (probed, rule 10): hub 80 studs (160 was reverted), road 160 held. The script uses 70 / 120.
     Walk-only fallback: three reverts in a row and a leg is walked with Humanoid:MoveTo.
     Not wired (Robux): Wavestep (WaveDash), Auto Equip Best, the pet-slot / evolve / echo-pack purchases, RiftSummon.
     Not wired (needs you): Auto Win needs the game's Roblox group.

     RightControl opens / closes the panel. Stop: getgenv().swordwaveLegendStop() ]]

-- config ---------------------------------------------------------------------
local TRAIN_GAP = 0.115 -- between TrainClicks. The server credits ~8.4/s at most, so 9/s saturates it. Raise if the remote flood limit (30/s) gets close
local HOP_HUB = 70 -- studs per hop inside the hub. 80 held, 160 was reverted
local HOP_ROAD = 120 -- studs per hop on the road. 160 held; a stage is ~113 studs long
local HOP_SETTLE = 0.15 -- after each hop, before the position is checked. Raise if hops read as reverted
local ARRIVE = 8 -- studs (flat) from a target that count as arrived
local REVERT_MAX = 3 -- reverted hops in a row before a leg is walked
local ROAD_X, ROAD_Y = 4, 3.5 -- the road runs along Z at x=4
local ROAD_START_Z = 140 -- first road point, ~60 studs past the hub exit at z=80
local STAGE_INSET = 6 -- studs past a stage's entry that count as inside its arena
local FIRST_PAY_WAIT = 8 -- stage 1 waits out the game's spawn hold (~2.3s) after a hub return
local PAY_WAIT = 8 -- a stage that has not paid by now is the depth limit (stage 14 took 4.1s, stage 27 took 4.5s)
local HP_FLOOR = 0.4 -- leave the road under this fraction of max health
local CAP_RETRY = 4 -- a failed stage is tried again once Power is this many times higher
local MAX_STAGE = 200 -- deepest stage a lap aims for. Zone 11 (201+) opens after Reincarnation
local HUB_WAIT = 8 -- seconds a RequestReturnHub has to land
local LAP_GAP = 0.3 -- between laps
local REBIRTH_GAIN = 3 -- rebirth when it multiplies click power by at least this. Raise to rebirth less often
local REBIRTH_WAIT = 8 -- the rebirth has to show (Wins reset) inside this
local SHOP_HEADROOM = 20 -- buy a shop row only when its cost x this <= your balance (it is the rebirth multiplier)
local SPEND_EVERY = 2 -- Dojo / shop check beat
local BUY_GAP = 1.2 -- between BuyRebirthUpgrade calls (limit: 1/s, burst 4)
local PETS_EVERY = 60 -- EquipBestPets beat
local RAID_POLL = 20 -- Rift schedule poll beat; 3s inside a join window
local STUCK_AFTER = 40 -- the watchdog names the step the director has sat in this long

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local VirtualUser = game:GetService("VirtualUser")
local player = Players.LocalPlayer

if getgenv and getgenv().swordwaveLegendStop then
	getgenv().swordwaveLegendStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[swordwave]", ...)
end

local seen = {}
local function first(name, ...) -- one console line per unproven branch
	if not seen[name] then
		seen[name] = true
		log(name, ...)
	end
end

-- The panel strip is drained from a Heartbeat, which the engine calls with our own identity.
-- A loop thread that writes to the window directly throws "lacking capability Plugin" after its first task.wait.
local pending, lastSaid = {}, nil
local function say(msg)
	pending.now = msg
	if msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

-- breadcrumb: the watchdog thread (separate, so a parked director can still be reported)
local mark, markAt = "idle", os.clock()
local function step(s)
	mark, markAt = s, os.clock()
end

-- game -----------------------------------------------------------------------
local okm, UI, Stages, RebirthCfg = pcall(function()
	return require(player:WaitForChild("PlayerScripts"):WaitForChild("UI"):WaitForChild("UIState")),
		require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("StagesConfig")),
		require(ReplicatedStorage.Shared.Config.RebirthConfig)
end)
if not okm or type(UI) ~= "table" or type(UI.Snapshot) ~= "table" then
	warn("[swordwave] the game's modules did not load:", UI)
	return
end
local Remotes = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Remotes")
local GP = Remotes:WaitForChild("GameplayRemoteEvents", 15)
if not GP then
	warn("[swordwave] GameplayRemoteEvents not found")
	return
end
local R = {}
for _, name in ipairs({ "TrainClick", "RequestReturnHub", "RequestRebirth", "BuyRebirthUpgrade", "RequestDojoUpgrade", "EquipBestPets" }) do
	R[name] = GP:WaitForChild(name, 10)
	if not R[name] then
		warn("[swordwave] remote missing:", name)
		return
	end
end
R.SetWavestepArmed = GP:FindFirstChild("SetWavestepArmed") -- optional: only the WaveDash toggle needs it
local RiftReq = Remotes:FindFirstChild("RiftNetwork") and Remotes.RiftNetwork:FindFirstChild("Request")
local COEFF = tonumber(RebirthCfg.PowerGainPerRebirth) or 0.1 -- 8 balance -> x1.8, 326 -> x33.6 (probed)

local function S() -- always the live table: UIState replaces it, a cached copy goes stale (probed at the rebirth)
	return UI.Snapshot
end

-- "1|3.18|6" = 3.18e6 (sign|mantissa|exponent); a plain number or "0" also read
local function big(v)
	if type(v) == "number" then
		return v
	end
	if type(v) ~= "string" then
		return 0
	end
	local sign, m, e = v:match("^(%-?%d+)|([%d%.eE%+%-]+)|(%-?%d+)$")
	if sign then
		return (tonumber(sign) or 0) * (tonumber(m) or 0) * 10 ^ (tonumber(e) or 0)
	end
	return tonumber((v:gsub(",", ""))) or 0
end
assert(math.abs(big("1|3.18|6") - 3.18e6) < 1 and big("1|8|0") == 8 and big(0) == 0 and big("0") == 0, "big")

local SUFFIX = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }
local function fmt(n)
	local i = 1
	while n >= 1000 and i < #SUFFIX do
		n /= 1000
		i += 1
	end
	return ("%.3g"):format(n) .. SUFFIX[i]
end
assert(fmt(25000) == "25K" and fmt(1500) == "1.5K" and fmt(260e9) == "260B" and fmt(100) == "100", "fmt")

local function gain(balance, pend) -- the click-power multiplier a rebirth buys
	return (1 + COEFF * (balance + pend)) / (1 + COEFF * balance)
end
assert(math.abs(gain(8, 318) - 33.6 / 1.8) < 1e-6, "gain")

-- A Rift join teleports us to the arena (probed: (-2400, 32, -782), the pet fights by itself), so while one is on, no
-- hop, click or lap may run. The schedule poll sets raidBusy; the game's own RiftActive attribute backs it up.
local raidBusy = false
local function inRaid()
	return raidBusy or player:GetAttribute("RiftActive") == true
end

local function root()
	local c = player.Character
	local hrp = c and c:FindFirstChild("HumanoidRootPart")
	local hum = c and c:FindFirstChildOfClass("Humanoid")
	return hrp, hum
end

local function callTimed(rf, secs, ...) -- an InvokeServer with no timeout parks the thread forever
	local args, done, res = table.pack(...), false, nil
	task.spawn(function()
		local ok, r = pcall(function()
			return rf:InvokeServer(table.unpack(args, 1, args.n))
		end)
		res = ok and r or nil
		done = true
	end)
	local t = os.clock()
	while not done and os.clock() - t < secs do
		task.wait(0.05)
	end
	return res
end

-- world ----------------------------------------------------------------------
local function waitChar(secs)
	local t = os.clock()
	while os.clock() - t < secs do
		local hrp, hum = root()
		if hrp and hum and hum.Health > 0 then
			return true
		end
		task.wait(0.2)
	end
	return false
end

-- One hop of at most `maxStep` studs along the line to `pos`, checked after HOP_SETTLE. Three reverts in a row and
-- the leg is walked instead. Returns whether we arrived.
local function walkTo(pos, secs)
	local hrp, hum = root()
	if not (hrp and hum) then
		return false
	end
	hum:MoveTo(pos)
	local t = os.clock()
	while os.clock() - t < secs do
		hrp = root()
		if not hrp then
			return false
		end
		if (Vector3.new(hrp.Position.X, 0, hrp.Position.Z) - Vector3.new(pos.X, 0, pos.Z)).Magnitude <= ARRIVE then
			return true
		end
		task.wait(0.1)
	end
	return false
end

local function hopTo(pos)
	local reverts = 0
	for _ = 1, 40 do
		local hrp = root()
		if not hrp or inRaid() then
			return false
		end
		local flat = Vector3.new(pos.X - hrp.Position.X, 0, pos.Z - hrp.Position.Z)
		if flat.Magnitude <= ARRIVE then
			return true
		end
		local maxStep = S().InHub and HOP_HUB or HOP_ROAD
		local stepv = flat.Magnitude > maxStep and flat.Unit * maxStep or flat
		local target = Vector3.new(hrp.Position.X + stepv.X, pos.Y, hrp.Position.Z + stepv.Z)
		player.Character:PivotTo(CFrame.new(target, target + Vector3.new(0, 0, 1)))
		task.wait(HOP_SETTLE)
		local now = root()
		if not now then
			return false
		end
		if (now.Position - target).Magnitude > 12 then
			reverts += 1
			first("hop reverted", ("%.0f studs, from z=%.0f"):format(stepv.Magnitude, hrp.Position.Z))
			if reverts >= REVERT_MAX then
				first("walking a leg", "after", reverts, "reverts")
				return walkTo(pos, 12)
			end
		else
			reverts = 0
		end
	end
	return false
end

local function toHub()
	for _ = 1, 3 do
		if S().InHub then
			return true
		end
		if inRaid() then
			return false -- the game drops it in a raid, and the raid ends by itself
		end
		R.RequestReturnHub:FireServer()
		local t = os.clock()
		while not S().InHub and os.clock() - t < HUB_WAIT do
			task.wait(0.1)
		end
		task.wait(0.4)
		if S().InHub then
			return true
		end
		task.wait(1.2) -- RequestReturnHub: 1/s refill
	end
	return false
end

local function topWeapon()
	local top = 0
	for _, i in ipairs(S().UnlockedWeapons or {}) do
		if i > top then
			top = i
		end
	end
	return top
end

local function equipBest()
	local top = topWeapon()
	if top == 0 or S().EquippedWeapon == top then
		return true
	end
	local hub = workspace:FindFirstChild("MainHub")
	local terrace = hub and hub:FindFirstChild("WeaponTerrace")
	local slot = terrace and terrace:FindFirstChild(("WeaponSlot_%02d"):format(top), true)
	local pad = slot and slot:FindFirstChild("Pad")
	if not pad then
		first("no weapon pad", top)
		return false
	end
	for _ = 1, 2 do
		hopTo(Vector3.new(pad.Position.X, pad.Position.Y + 3, pad.Position.Z))
		local t = os.clock()
		while S().EquippedWeapon ~= top and os.clock() - t < 2 do
			task.wait(0.1)
		end
		if S().EquippedWeapon == top then
			first("weapon equipped by pad", top)
			return true
		end
		hopTo(Vector3.new(ROAD_X, pad.Position.Y + 3, 80)) -- step off and back on: the pad needs a fresh touch
	end
	return false
end

-- farm -----------------------------------------------------------------------
local stats = { laps = 0, wins = 0, rebirths = 0, deepest = 0, last = 0 }
local blocked, blockedPower = nil, 0 -- the first stage that did not pay, and our Power then
local maxStage = MAX_STAGE

local function onRoad() -- a failure only counts as a depth limit if we were still standing on the road
	local hrp = root()
	return hrp ~= nil and math.abs(hrp.Position.X - ROAD_X) < 40 and hrp.Position.Z > 100 and not S().InHub
end

local function goal()
	if not blocked then
		return maxStage
	end
	if big(S().Power) >= blockedPower * CAP_RETRY then
		return math.min(blocked, maxStage) -- try the failed stage again
	end
	return math.max(1, math.min(blocked - 1, maxStage))
end

-- Hop to each stage's entry and wait for Wins to change. Returns the deepest stage that paid and why it stopped.
local function road(alive)
	local want = goal()
	local reached, why = 0, "done"
	step("road / out")
	if not hopTo(Vector3.new(ROAD_X, ROAD_Y, ROAD_START_Z)) then
		return 0, "could not hop out"
	end
	local k = math.max(1, UI.currentStage())
	while k <= want do
		if not alive() or inRaid() then
			why = "stopped"
			break
		end
		local e = Stages.EntryPosition(k)
		local wins0 = S().Wins
		step("road / stage " .. k .. " hop")
		if not hopTo(Vector3.new(ROAD_X, ROAD_Y, e.Z + STAGE_INSET)) then
			why = "hop failed at " .. k
			break
		end
		step("road / stage " .. k .. " clear")
		local t, paid = os.clock(), false
		local limit = k == 1 and FIRST_PAY_WAIT or PAY_WAIT
		while os.clock() - t < limit do
			if S().Wins ~= wins0 then
				paid = true
				break
			end
			local _, hum = root()
			if not hum or hum.Health <= 0 then
				why = "died at " .. k
				break
			end
			if hum.Health < hum.MaxHealth * HP_FLOOR then
				why = ("health %d at %d"):format(hum.Health, k)
				break
			end
			task.wait(0.05)
		end
		if not paid then
			if inRaid() or not onRoad() then
				why = "left the road at " .. k -- teleported (raid) or sent home: says nothing about the stage
				break
			end
			if why == "done" then
				why = "no pay at " .. k
			end
			if k >= 2 then
				blocked, blockedPower = k, big(S().Power)
			end
			break
		end
		reached = k
		if blocked and k >= blocked then
			blocked = nil -- the stage that stopped us paid this time
		end
		-- WaveDash (armed + owned): the server cleared every stage we can one-shot in one go and moved CurrentStage
		-- past them, then teleports us to the first one it did not cover (probed: 1 -> 27, +2B Wins at 2.5s, teleport
		-- at 3.3s). Wait until we stop moving, and carry on from the stage the game says is next.
		local nextStage = math.max(k + 1, UI.currentStage())
		if nextStage > k + 1 then
			first("wavestep", ("stage %d -> %d"):format(k, nextStage))
			step("road / wavestep settle")
			local still, z0 = os.clock(), nil
			local t1 = os.clock()
			while os.clock() - still < 1.2 and os.clock() - t1 < 6 do
				local hrp = root()
				local z = hrp and hrp.Position.Z
				if z ~= z0 then
					z0, still = z, os.clock()
				end
				task.wait(0.1)
			end
			reached = nextStage - 1
			if blocked and reached >= blocked then
				blocked = nil
			end
		end
		k = nextStage
	end
	return reached, why
end

local function rebirthDue()
	local s = S()
	local pend = big(s.PendingRebirths)
	if pend < 1 then
		return false, 1
	end
	local g = gain(big(s.RebirthBalance), pend)
	return g >= REBIRTH_GAIN, g
end

local rebirthOn, equipOn, farmOn = false, false, false
local lastRebirth = 0

local function rebirth()
	local due, g = rebirthDue()
	if not due then
		return false
	end
	local s = S()
	log(("rebirth: pending %s, balance %s, click power x%.1f; Wins %s Power %s"):format(fmt(big(s.PendingRebirths)), fmt(big(s.RebirthBalance)), g, fmt(big(s.Wins)), fmt(big(s.Power))))
	local life0 = S().LifetimeRebirths
	R.RequestRebirth:FireServer()
	local t = os.clock()
	while os.clock() - t < REBIRTH_WAIT and S().LifetimeRebirths == life0 do
		task.wait(0.1)
	end
	if S().LifetimeRebirths == life0 then
		first("rebirth refused", "LifetimeRebirths did not move in", REBIRTH_WAIT, "s")
		return false
	end
	stats.rebirths += 1
	blocked = nil -- Power is back to 1, so the old limit says nothing
	lastRebirth = os.clock()
	log(("rebirth done: balance %s, click power %s"):format(fmt(big(S().RebirthBalance)), fmt(big(S().PowerPerClick))))
	task.wait(1)
	return true
end

local function director(alive)
	while alive() do
		local ok, err = pcall(function()
			if inRaid() then
				step("director / raid")
				say("in the raid")
				task.wait(1)
				return
			end
			if not waitChar(10) then
				say("no character")
				return
			end
			step("director / hub")
			if not toHub() then
				say("could not reach the hub")
				task.wait(2)
				return
			end
			if equipOn then
				step("director / weapon")
				equipBest()
			end
			if rebirthOn and os.clock() - lastRebirth > 3 and rebirth() then
				return
			end
			local w0, t0 = big(S().Wins), os.clock()
			local reached, why = road(alive)
			toHub()
			local gained = big(S().Wins) - w0
			stats.laps += 1
			stats.wins += gained
			stats.last = reached
			if reached > stats.deepest then
				stats.deepest = reached
			end
			say(("lap %d: stage %d (%s), +%s Wins in %.0fs"):format(stats.laps, reached, why, fmt(math.max(0, gained)), os.clock() - t0))
		end)
		if not ok then
			warn("[swordwave] director:", err)
			task.wait(1)
		end
		task.wait(LAP_GAP)
	end
end

-- power: its own thread, no movement
local function trainer(alive)
	while alive() do
		if not inRaid() then
			pcall(function()
				R.TrainClick:FireServer()
			end)
		end
		task.wait(TRAIN_GAP)
	end
end

-- spend: remotes only, so it runs beside the director
local SHOP_SKIP = { Wavestep = true, AutoEquipBest = true, WalkSpeed = true } -- Robux rows / useless when you hop
local function spender(alive)
	local lastBuy = 0
	while alive() do
		pcall(function()
			local s = S()
			if s.DojoCanUpgrade and s.DojoNextLevel ~= nil then
				local lvl = s.DojoLevel
				R.RequestDojoUpgrade:FireServer()
				first("dojo upgrade fired", "level", lvl, "gate", s.DojoNextGate)
				task.wait(1.2)
				if S().DojoLevel ~= lvl then
					log("dojo level", lvl, "->", S().DojoLevel)
				end
			end
			local bal = big(s.RebirthBalance)
			local rows = {}
			for _, row in ipairs(s.RebirthShop or {}) do
				if not SHOP_SKIP[row.Id] and row.Level < row.MaxLevel and row.StageRequirementMet ~= false then
					local okp, state = pcall(UI.shopPriceState, row)
					if okp and state == "Afford" and big(row.NextCost) * SHOP_HEADROOM <= bal then
						rows[#rows + 1] = row
					end
				end
			end
			table.sort(rows, function(a, b)
				return big(a.NextCost) < big(b.NextCost)
			end)
			local row = rows[1]
			if row and os.clock() - lastBuy > BUY_GAP then
				lastBuy = os.clock()
				local lvl = row.Level
				R.BuyRebirthUpgrade:FireServer(row.Id)
				task.wait(1)
				local after
				for _, r2 in ipairs(S().RebirthShop or {}) do
					if r2.Id == row.Id then
						after = r2.Level
					end
				end
				log(("shop %s: level %s -> %s (cost %s, balance %s -> %s)"):format(row.Id, tostring(lvl), tostring(after), fmt(big(row.NextCost)), fmt(bal), fmt(big(S().RebirthBalance))))
			end
		end)
		task.wait(SPEND_EVERY)
	end
end

local function petter(alive)
	while alive() do
		pcall(function()
			if not inRaid() then
				local before = table.concat(S().ActivePets or {}, ",")
				R.EquipBestPets:FireServer()
				task.wait(2)
				first("pets equip best", before, "->", table.concat(S().ActivePets or {}, ","))
			end
		end)
		task.wait(PETS_EVERY)
	end
end

-- raid: join the Rift inside its window. What a join does to the character is logged, not assumed.
local joinedInterval = nil
local function raider(alive)
	while alive() do
		local nap = RAID_POLL
		pcall(function()
			if not RiftReq then
				first("no RiftNetwork.Request")
				return
			end
			local res = callTimed(RiftReq, 5, "Snapshot", {})
			local sch = res and res.data and res.data.Schedule
			local cur = sch and sch.current
			local raid = res and res.data and res.data.Raid
			if raid and raid.active == true then
				raidBusy = true
			elseif raidBusy and raid and raid.active == false then
				raidBusy = false
				log("raid over")
			end
			if not (sch and sch.enabled and cur) then
				return
			end
			local now = workspace:GetServerTimeNow()
			if now < cur.joinOpensAt - 5 then
				nap = math.min(RAID_POLL, math.max(3, cur.joinOpensAt - now - 4))
				return
			end
			if now >= cur.joinOpensAt and now < cur.joinClosesAt then
				nap = 3
				if joinedInterval ~= cur.intervalId and sch.eligibility ~= "Locked" then
					joinedInterval = cur.intervalId
					step("raid / join " .. tostring(cur.bossName))
					raidBusy = true -- before the call: the director must stop hopping the moment the server moves us
					local rep = callTimed(RiftReq, 8, "RiftJoin", { intervalId = cur.intervalId })
					if not (type(rep) == "table" and rep.ok == true) then
						raidBusy = false
					end
					local okj, enc = pcall(function()
						return game:GetService("HttpService"):JSONEncode(rep)
					end)
					log("RiftJoin", cur.bossName, "eligibility", tostring(sch.eligibility), "reply", okj and enc or tostring(rep))
				end
			end
		end)
		task.wait(nap)
	end
end

-- toggles --------------------------------------------------------------------
local function switch(body)
	local on, gen = false, 0
	return function(state)
		on = state
		gen += 1
		local mine = gen
		if state then
			task.spawn(function()
				local ok, err = pcall(body, function()
					return on and gen == mine
				end)
				if not ok then
					warn("[swordwave] loop ended:", err)
				end
			end)
		end
	end
end

local setFarm, setTrain, setSpend, setPets, setRaid
setFarm = switch(function(alive)
	farmOn = true
	director(alive)
	farmOn = false
end)
setTrain = switch(trainer)
setSpend = switch(spender)
setPets = switch(petter)
setRaid = switch(raider)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Swordwave Legend", statusBar = true })
if not Window then
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "swords")
local Farm = Tab:AddLeftGroupbox("Farm", "swords")
local Grow = Tab:AddRightGroupbox("Grow", "trending-up")
local Extra = Tab:AddRightGroupbox("Extras", "paw-print")

Farm:AddToggle("Farm", {
	Text = "自动刷取（胜利圈）",
	Tooltip = "跳出大厅沿关卡路线一关一关尽量往深处跳，然后回大厅。关卡报酬每关约增长 4 倍",
	Default = false,
	Callback = function(state)
		setFarm(state)
		if not state then
			say("farm off")
		end
	end,
})
local waveToggle
local weArmed = false -- we flipped it on, so we flip it back; an arm the player made stays
waveToggle = Farm:AddToggle("Wavedash", {
	Text = "使用 WaveDash",
	Tooltip = "需要 WaveDash 升级（17.5K 重生余额，在重生商店购买）。启用后离开大厅会清掉你能一击的每个关卡（约 3 秒）并支付全部；循环随后用跳跃从下一关继续。关 = 普通",
	Default = false,
	Callback = function(state)
		if not R.SetWavestepArmed then
			return
		end
		if state then
			if not (S().Entitlements and S().Entitlements.Wavestep) then
				say("WaveDash is not owned: buy it in the Rebirth shop first")
				pcall(function()
					waveToggle:SetValue(false)
				end)
				return
			end
			if not S().WavestepArmed then
				R.SetWavestepArmed:FireServer(true)
				weArmed = true
				first("wavestep armed by us")
			end
		elseif weArmed then
			weArmed = false
			R.SetWavestepArmed:FireServer(false)
		end
	end,
})
Farm:AddToggle("Train", {
	Text = "自动训练（力量点击）",
	Tooltip = "TrainClick 约每秒 9 次，这是服务器最多计入。任意位置生效，无需站立",
	Default = false,
	Callback = function(state)
		setTrain(state)
	end,
})
Farm:AddToggle("Weapon", {
	Text = "自动装备最佳武器",
	Tooltip = "每次循环开始时跳到已解锁最高武器的踏板（武器会随胜利自动解锁）",
	Default = false,
	Callback = function(state)
		equipOn = state
	end,
})
Farm:AddInput("MaxStage", {
	Text = "目标最深层关卡",
	Tooltip = "循环永不越过此关。脚本也会在第一个无报酬或扣血过多的关卡自行停止",
	Default = tostring(MAX_STAGE),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		maxStage = math.clamp(math.floor(tonumber(text) or MAX_STAGE), 1, 220)
	end,
})
Farm:AddButton({
	Text = "返回大厅",
	Func = function()
		task.spawn(function()
			pcall(toHub)
		end)
	end,
})

Grow:AddToggle("Rebirth", {
	Text = "自动重生",
	Tooltip = "它购买的点击力量倍率至少达到下方数值时重生。重置力量、胜利、武器和关卡进度；保留重生余额。一两圈就补回武器",
	Default = false,
	Callback = function(state)
		rebirthOn = state
	end,
})
Grow:AddInput("RebirthGain", {
	Text = "倍数达到时重生",
	Tooltip = "1 + 0.1 x（余额 + 待结算），对比 1 + 0.1 x 余额。3 = 达到点击力量三倍时重生。调高则更少重生",
	Default = tostring(REBIRTH_GAIN),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		REBIRTH_GAIN = math.max(1.05, tonumber(text) or REBIRTH_GAIN)
	end,
})
Grow:AddToggle("Upgrade", {
	Text = "自动升级（道场 + 商店）",
	Tooltip = "道场可用时就去。商店行只在费用占重生余额很小比例时购买，因为余额也是重生倍率。绝不购买 Robux 行",
	Default = false,
	Callback = function(state)
		setSpend(state)
	end,
})
local line = Grow:AddLabel("-", true)

Extra:AddToggle("Pets", {
	Text = "自动装备最佳宠物",
	Tooltip = "每分钟装备最佳宠物（突袭期间游戏会阻止）",
	Default = false,
	Callback = function(state)
		setPets(state)
	end,
})
Extra:AddToggle("Raid", {
	Text = "自动加入裂隙突袭",
	Tooltip = "在加入窗口加入裂隙 Boss（每 20 分钟一个，窗口在战斗前 60 秒打开）。突袭期间暂停循环",
	Default = false,
	Callback = function(state)
		setRaid(state)
		if not state then
			raidBusy = false
		end
	end,
})

local conns = {}
local note = "idle"
local nextStrip = 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	if pending.now then
		note, pending.now = pending.now, nil
	end
	local now = os.clock()
	if now < nextStrip then
		return
	end
	nextStrip = now + 0.5
	local s = S()
	pcall(Window.SetStatus, Window, {
		{ "Wins", fmt(big(s.Wins)) },
		{ "Power", fmt(big(s.Power)) },
		{ "Click", fmt(big(s.PowerPerClick)) },
		{ "Rebirths", fmt(big(s.RebirthBalance)) .. (big(s.PendingRebirths) >= 1 and (" +" .. fmt(big(s.PendingRebirths))) or "") },
		{ "Depth", stats.last .. "/" .. stats.deepest .. (blocked and (" (stuck at " .. blocked .. ")") or "") },
		{ "Laps", stats.laps },
		{ "Now", note },
	})
	pcall(function()
		local _, g = rebirthDue()
		line:SetText(("Pending %s, rebirth now would be x%.1f. Weapon %s of %s unlocked."):format(fmt(big(s.PendingRebirths)), g, tostring(s.EquippedWeapon), tostring(topWeapon())))
	end)
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("SwordwaveLegend", {})

table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

-- watchdog: a parked director cannot report itself
local closed = false
task.spawn(function()
	while not closed do
		task.wait(5)
		if farmOn and os.clock() - markAt > STUCK_AFTER and mark ~= "director / raid" then
			warn(("[swordwave] stuck %.0fs at: %s"):format(os.clock() - markAt, mark))
			markAt = os.clock()
		end
	end
end)

-- close ----------------------------------------------------------------------
local function stopAll()
	if weArmed and R.SetWavestepArmed then
		weArmed = false
		pcall(function()
			R.SetWavestepArmed:FireServer(false) -- server state outlives the panel
		end)
	end
	setFarm(false)
	setTrain(false)
	setSpend(false)
	setPets(false)
	setRaid(false)
	farmOn, rebirthOn, equipOn, raidBusy = false, false, false, false
	closed = true
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().swordwaveLegendStop = nil
end)

getgenv().swordwaveLegendStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().swordwaveLegendStop = nil
end
