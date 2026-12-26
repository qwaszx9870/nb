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

--[[ Tap Buttons -- press the zone's button flat out, claim its drops, spend the coins (77404766588393)

     CLICK  : drives the game's own button:click(), so every combo / clickSeed / zone rule is
              the game's. The gap is learned: the server refuses a click that lands too soon
              after the last (comboCorrected, delta < 0, server seq BEHIND ours), so the gap
              grows 25% on such a refusal and creeps down 1% on every accepted click, settling
              just above the real floor. Probed: 0.13s and up is clean, 0.12s refuses most.
              Yellow is buried about a quarter of the time: click() says no, we retry next frame.
              A luck-clover target (0.5% per click, a chain worth up to 1024x luck) is clicked
              with its chainId/step, the same way the game's own input does it.
              Refusals are healed, not just counted (all seen live):
                - the game only resets its click sequence when the corrected seq equals its
                  CURRENT one; on a ping above the gap it never does, and every click after is
                  refused. We resync to the server's seq ourselves and pause 0.2s.
                - orange swaps its live target every N clicks and the client counts every click
                  it SENDS. A refused click is undone in that counter, and two target refusals in
                  a row (server seq caught up, clicks still refused) switch the target.
     LOOT   : spawnLoot ids are claimed with requestClaimLoot, one call per item type, every
              0.35s, so the drops land without walking to them. Probed: refused at age 0.05s
              (not landed yet), paid from 5s, and only for the button you stand at (paid at
              <=26 studs from its root, refused at 88+). So the claim retries until it pays,
              and ZONE keeps you next to the button. Status "banked" is what the server credited.
     ZONE   : hops to the highest button your level opens (or the one you pick). Probed: the
              server keeps the position, and setActiveButton is range-checked (from 113 studs
              it is refused), so the hop IS the zone change. The floor is waited for with the
              character anchored, or a hop onto unstreamed ground is a fall.
              Pink (quadrant) only accepts clicks while you stand in its active wedge; the
              script re-seats you in it. UNTESTED -- pink is level 8, watch F9.
     TREE   : cheapest affordable upgrade first, across every button you can open. Collector
              upgrades are skipped: a cart captures loot before the claim gets it and its
              contents need a walk-up prompt. Probed: requestUpgradePurchase -> {xpAwarded}.
     ITEMS  : InventoryService.upgradeAll (probed: {upgradesPurchased, coinsSpent, xpAwarded}),
              then equip-best when the set changes. Coins buy XP, XP is your level, level opens
              the next zone, so spending is what moves ZONE. "Tree first" holds item upgrades
              while a tree upgrade is being saved for. Note both spend the coins (and merge
              duplicate items into levels) as fast as they arrive: turn them off to watch coins pile up.
     INDEX  : requestClaimReward once the game says one is claimable.
     BONUS  : presses a world bonus button the moment it lands (hops next to it and back when out
              of range). UNPROVEN -- nothing spawned during the dump; watch F9 for the first one.
     CUTS   : sets Rare item cutscenes to Off (a cutscene freezes clicking); restored on stop.

     Not wired: the Teleporter purchase (unprobed), cart collection, bonus-consumable arming,
     Robux products, boosts.

     The Zegion logo (floating button, or top-left of the window) or RightControl opens and closes it.
     Stop: getgenv().tapButtonsStop() (or the Unload button) ]]

-- config ---------------------------------------------------------------------
local GAP_START = 0.15 -- first click gap. The floor measured near 0.125s
local GAP_MIN = 0.11 -- never below this; the game's own client gate is 0.1s
local GAP_MAX = 0.25 -- ceiling after a run of refusals (0.4 once left orange at 3 clicks/s)
local GAP_UP = 1.25 -- gap multiplier on a rate refusal. Raise it if refusals cluster
local GAP_DOWN = 0.99 -- gap multiplier per accepted click. Lower it to reach the floor faster
local REFUSAL_PAUSE = 0.2 -- after a refusal, no click for this long so the ones in flight drain. Raise it on a high ping
local WRONG_TARGET_STREAK = 2 -- target refusals in a row (inside 1s) before orange's target is switched
local CLAIM_EVERY = 0.35 -- seconds between loot claims
local CLAIM_MIN_AGE = 0.5 -- a drop younger than this is refused (not landed); we don't ask yet
local CLAIM_TTL = 20 -- stop retrying a drop after this long
local CLAIM_BATCH = 60 -- ids per claim call
local TREE_GAP = 1.5 -- seconds between tree passes
local TREE_PER_PASS = 5 -- purchases per pass before re-reading coins
local PARK = 30 -- a refused tree upgrade sits out this long
local ITEM_GAP = 2 -- seconds between upgradeAll tries
local EQUIP_GAP = 6 -- seconds between equip-best checks
local INDEX_GAP = 10 -- seconds between index-reward checks
local ZONE_GAP = 2 -- seconds between zone checks
local ZONE_NEAR = 60 -- studs from the button's root that count as "at the zone"
local STREAM_TIMEOUT = 4 -- RequestStreamAroundAsync hint before a hop
local FLOOR_WAIT = 4 -- how long a hop waits for ground under it before going back
local HOLD_CHECK = 1.5 -- after a hop, how long before judging whether the position held
local HOP_FAILS = 3 -- reverted hops in a row before Auto zone turns itself off
local CALL_TIMEOUT = 6 -- InvokeServer has none of its own
local STAND_Z = 8 -- studs past the button's radius that a hop stands at
local BONUS_GAP = 0.25 -- seconds between bonus-button checks
local BONUS_RANGE = 36 -- press from where we stand inside this; the game's own client cap (the server's is 44)
local BONUS_SETTLE = 0.3 -- after hopping next to one, how long the server gets to see us before the press
local BONUS_HOLD = 0.8 -- after the press, how long before hopping back

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().tapButtonsStop then
	getgenv().tapButtonsStop() -- re-running must not stack a second panel/loop
end

-- world ----------------------------------------------------------------------
local function req(path)
	local ok, m = pcall(require, path)
	return ok and m or nil
end
local Src = RS:WaitForChild("Source", 10)
if not Src then
	warn("[tapbuttons] ReplicatedStorage.Source missing -- wrong game, or it was updated. Nothing started.")
	return
end
local F = Src:WaitForChild("Features")
local SBC = req(F.Buttons.ButtonServiceClient)
local dataMod = req(Src.Game.Data)
local client = dataMod and dataMod.client
local ButtonInfo = req(Src.Game.Items.ButtonInfo)
local UT = req(F.Upgrades.Modules.UpgradeTrees)
local IU = req(F.Inventory.InventoryServiceUtils)
local IC = req(F.Inventory.InventoryServiceClient)
local IRU = req(F.Index.IndexRewardUtils)
local QU = req(F.Buttons.Mechanics.QuadrantButtonMechanicUtils)
local BBC = req(F.BonusButtons.BonusButtonServiceClient)
local BBU = req(F.BonusButtons.BonusButtonUtils)
if not (SBC and client and ButtonInfo and UT and IU and IRU) then
	warn("[tapbuttons] a game module would not load -- the game was updated. Nothing started.")
	return
end

local remotes
for _, c in ipairs(RS.Packages._Index:GetChildren()) do
	if c.Name:lower():find("networker") then
		local n = c:FindFirstChild("networker")
		remotes = n and n:FindFirstChild("_remotes")
		if remotes then
			break
		end
	end
end
if not remotes then
	warn("[tapbuttons] networker remotes not found. Nothing started.")
	return
end
local function RE(svc)
	local s = remotes:FindFirstChild(svc)
	return s and s:FindFirstChild("RemoteEvent")
end
local function RF(svc)
	local s = remotes:FindFirstChild(svc)
	return s and s:FindFirstChild("RemoteFunction")
end
local BUTTON_RE, LOOT_RE, LOOT_RF = RE("ButtonService"), RE("LootService"), RF("LootService")
local UPGRADE_RF, INVENTORY_RF, INDEX_RF = RF("UpgradeService"), RF("InventoryService"), RF("IndexService")
if not (BUTTON_RE and LOOT_RE and LOOT_RF and UPGRADE_RF and INVENTORY_RF and INDEX_RF) then
	warn("[tapbuttons] a remote is missing -- the game was updated. Nothing started.")
	return
end

local conns = {}
local seen = {}
local function note(msg)
	if not seen[msg] then
		seen[msg] = true
		print("[tapbuttons] " .. msg)
	end
end

-- InvokeServer has no timeout: fire it on its own thread and give up on a clock
local function callTimed(remote, ...)
	local args, n = { ... }, select("#", ...)
	local done, out = false, nil
	task.spawn(function()
		out = table.pack(pcall(remote.InvokeServer, remote, table.unpack(args, 1, n)))
		done = true
	end)
	local dl = os.clock() + CALL_TIMEOUT
	while not done and os.clock() < dl do
		task.wait()
	end
	if not done or not out[1] then
		return nil
	end
	return out[2], out[3]
end

local function hrp()
	local c = player.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end
local function coinsNow()
	return tonumber(client.coins()) or 0
end
local function levelNow()
	return tonumber(client.level()) or 1
end

-- AIMD for the click gap: pure, so it can assert its own direction
local function nextGap(gap, refused)
	if refused then
		return math.min(GAP_MAX, gap * GAP_UP)
	end
	return math.max(GAP_MIN, gap * GAP_DOWN)
end
assert(nextGap(0.15, true) > 0.15 and nextGap(0.15, false) < 0.15 and nextGap(GAP_MIN, false) == GAP_MIN)

-- zone -----------------------------------------------------------------------
local zonePick, zoneOn = "Auto", false
local function accessible(id)
	return ButtonInfo[id] ~= nil and ButtonInfo[id].levelReq <= levelNow()
end
local function bestZone()
	local best, top
	for id, info in pairs(ButtonInfo) do
		if info.levelReq <= levelNow() and (not top or info.levelReq > top) then
			best, top = id, info.levelReq
		end
	end
	return best
end
local function targetZone()
	if zonePick ~= "Auto" and accessible(zonePick) then
		return zonePick
	end
	return bestZone()
end
local function atZone(id)
	local o, h = SBC.buttonOrigins[id], hrp()
	return o ~= nil and h ~= nil and (h.Position - o.Position).Magnitude <= ZONE_NEAR
end
-- which button the click and loot loops work on: the zone we were told to be at, else wherever the game has us
local function workZone()
	return zoneOn and targetZone() or client.activeButton()
end

local hopFails = 0
local stats = { clicks = 0, refused = 0, claimed = 0, claimCoins = 0, claimItems = 0, tree = 0, items = 0, equip = 0, index = 0, hops = 0, bonus = 0 }
local zoneToggle

local function hop(id)
	local o, root = SBC.buttonOrigins[id], hrp()
	if not (o and root) then
		return false
	end
	local home = root.CFrame
	local dest = o.Position + Vector3.new(0, 5, ButtonInfo[id].radius + STAND_Z)
	task.spawn(function()
		pcall(player.RequestStreamAroundAsync, player, dest, STREAM_TIMEOUT)
	end)
	task.wait(0.3)
	root = hrp()
	if not root then
		return false
	end
	player.Character:PivotTo(CFrame.new(dest))
	root.Anchored = true -- hold still until there is ground, or a hop onto unstreamed map is a fall
	local dl, floor = os.clock() + FLOOR_WAIT, nil
	while not floor and os.clock() < dl do
		floor = workspace:Raycast(dest, Vector3.new(0, -40, 0))
		if not floor then
			task.wait(0.1)
		end
	end
	root = hrp() or root
	root.Anchored = false
	if not floor then
		pcall(function()
			player.Character:PivotTo(home)
		end)
		note("hop to " .. id .. ": no ground streamed in " .. FLOOR_WAIT .. "s, went back")
		return false
	end
	task.wait(HOLD_CHECK)
	root = hrp()
	local held = root ~= nil and (root.Position - dest).Magnitude < 25
	if held then
		hopFails = 0
		stats.hops += 1
	else
		hopFails += 1
		note(("hop to %s: position did not hold (%d/%d)"):format(id, hopFails, HOP_FAILS))
	end
	return held
end

-- click ----------------------------------------------------------------------
local rejected = 0 -- rate refusals only: comboCorrected with delta < 0 and the server's seq behind ours
local refusalLogs = 0
local gap = GAP_START -- the live click gap, adapted in clickStep below
local nextClick, lastRejected = 0, 0
local wrongStreak, wrongAt = 0, 0

-- Orange swaps its live target every N clicks, and the game's client counts every click we
-- SEND, refused or not, so one refusal leaves it a click ahead of the server. Undo the refused click.
local function undoAlternation(m)
	if m.clicksSinceAlternation > 0 then
		m.clicksSinceAlternation -= 1
	else
		m.clicksSinceAlternation = math.max(0, m.config.clicksPerAlternation - 1)
		m.activeTargetIndex = (m.activeTargetIndex - 2) % #m.targetIds + 1
		pcall(m.updateVisuals, m)
	end
end

table.insert(conns, BUTTON_RE.OnClientEvent:Connect(function(name, buttonId, cseq, sseq, combo, dur, delta)
	if name == "comboCorrected" and type(delta) == "number" and delta < 0 then
		-- server seq BEHIND ours = too soon / out of order (a rate refusal, the gap reacts);
		-- server seq caught up but the clicks still refused = the click aimed at the wrong target
		local wrong = type(cseq) == "number" and type(sseq) == "number" and sseq >= cseq
		if not wrong then
			rejected += 1
		end
		stats.refused += 1
		local btn = SBC.buttons[buttonId]
		-- The game only resets its sequence when the corrected seq equals its CURRENT one; on a
		-- ping above the click gap it has already sent the next seq, the reset never applies, and
		-- every click after is refused (seen: server stuck at 932, client sending 933..938).
		-- Resync to the server's numbers ourselves, then let what is in flight drain.
		if btn then
			pcall(btn.correctCombo, btn, btn.clickSequence, sseq, combo, dur)
		end
		nextClick = math.max(nextClick, os.clock() + REFUSAL_PAUSE)
		local m = btn and btn.mechanicController and btn.mechanicController.mechanic
		local alt = m ~= nil and m.clicksSinceAlternation ~= nil and m.targetIds ~= nil
		if alt then
			pcall(undoAlternation, m)
			if wrong then
				-- The client's swap counter and the server's disagree, so we aim at the dead target and
				-- every click is refused (undoing each one keeps the count from ever reaching the swap).
				-- Switch target with count 0: if the server had swapped first this is exactly in step; if
				-- we had swapped early we land back on its live target, the server swaps a few clicks
				-- later, the same rule fires again and the second pass is exact.
				local now = os.clock()
				wrongStreak = (now - wrongAt < 1) and wrongStreak + 1 or 1
				wrongAt = now
				if wrongStreak >= WRONG_TARGET_STREAK then
					wrongStreak = 0
					m.activeTargetIndex = m.activeTargetIndex % #m.targetIds + 1
					m.clicksSinceAlternation = 0
					pcall(m.updateVisuals, m)
					print("[tapbuttons] " .. tostring(buttonId) .. ": target out of step with the server, switched")
				end
			end
		end
		if refusalLogs < 6 then
			refusalLogs += 1
			print(("[tapbuttons] refused %s seq %s->%s combo %s delta %s gap %.3f%s"):format(
				tostring(buttonId), tostring(cseq), tostring(sseq), tostring(combo), tostring(delta), gap,
				alt and (" | alternating: target #%s, %s clicks into it"):format(tostring(m.activeTargetIndex), tostring(m.clicksSinceAlternation)) or ""
			))
		end
	end
end))

-- pink only clicks while we stand in the active wedge; the button object holds the mechanic
local function seatInQuadrant(btn)
	local m = btn.mechanicController and btn.mechanicController.mechanic
	local root = hrp()
	if not (QU and m and m.basePivot and m.config and m.config.holdDuration and root) then
		return
	end
	local now = workspace:GetServerTimeNow() + 0.15
	local st = QU.getState(m.config, now)
	if st.canInteract and not QU.isPositionInActiveQuadrant(m.basePivot, m.config, now, root.Position) then
		local p = (m.basePivot * CFrame.Angles(0, st.angle, 0)):PointToWorldSpace(Vector3.new(-6, 5, 6))
		player.Character:PivotTo(CFrame.new(p))
	end
end

local function clickStep()
	local now = os.clock()
	if now < nextClick then
		return
	end
	local id = workZone()
	local btn = id and SBC.buttons[id]
	if not (btn and client.activeButton() == id and atZone(id)) then
		nextClick = now + 0.2 -- mid-hop, or the game has not switched its active button yet
		return
	end
	if ButtonInfo[id].mechanic and ButtonInfo[id].mechanic.id == "quadrant" then
		seatInQuadrant(btn)
	end
	local lc = SBC.luckClover
	local tg = lc and lc.target
	local ok
	if tg and tg.buttonId == id then
		ok = btn:click(btn:getActiveTargetId(), tg.chainId, tg.step)
		if ok then
			pcall(lc.hit, lc)
		end
	else
		ok = btn:click(btn:getActiveTargetId())
	end
	if not ok then
		return -- buried / cutscene / wrong target: try again next frame, no gap spent
	end
	stats.clicks += 1
	gap = nextGap(gap, rejected ~= lastRejected)
	lastRejected = rejected
	nextClick = os.clock() + gap
end

-- loot -----------------------------------------------------------------------
local pending = {} -- uniqueId -> { at = spawn time, key = "<item id>:<variant>" }
table.insert(conns, LOOT_RE.OnClientEvent:Connect(function(name, data)
	if name == "spawnLoot" and type(data) == "table" and data.uniqueId and data.buttonId == client.activeButton() then
		pending[data.uniqueId] = { at = os.clock(), key = tostring(data.id) .. ":" .. tostring(data.variantId) }
	elseif name == "despawnLoot" and type(data) == "table" then
		for _, uid in pairs(data) do
			pending[uid] = nil
		end
	end
end))

local function claimStep()
	local id = workZone()
	if not (id and atZone(id)) then
		return
	end
	-- one call per item type: the game's own claim only ever sends one stack's ids, and a
	-- mixed batch is untested (the reply carries a single id/amt)
	local now, groups = os.clock(), {}
	for uid, p in pairs(pending) do
		local age = now - p.at
		if age > CLAIM_TTL then
			pending[uid] = nil
		elseif age >= CLAIM_MIN_AGE then
			local g = groups[p.key]
			if not g then
				g = {}
				groups[p.key] = g
			end
			if #g < CLAIM_BATCH then
				g[#g + 1] = uid
			end
		end
	end
	for key, ids in pairs(groups) do
		local reply = callTimed(LOOT_RF, "requestClaimLoot", ids)
		if type(reply) == "table" and type(reply.claimedUniqueIds) == "table" then
			for _, uid in pairs(reply.claimedUniqueIds) do
				pending[uid] = nil
				stats.claimed += 1
			end
			if type(reply.amt) == "number" then
				if reply.id == "coin" then
					stats.claimCoins += reply.amt
				else
					stats.claimItems += reply.amt
				end
			end
			if #reply.claimedUniqueIds ~= #ids then
				note(("claim %s: sent %d, server took %d (the rest retry until %ds)"):format(key, #ids, #reply.claimedUniqueIds, CLAIM_TTL))
			end
		end
	end
end

-- spend ----------------------------------------------------------------------
local treeNext -- cost of the cheapest pending tree upgrade, what "Tree first" saves for
local parked = {}
local function owned(b, u)
	return client.buttons[b].upgrades[u]() == true
end
local function byCost(a, c)
	if a.cost == c.cost then
		return a.b .. a.u < c.b .. c.u
	end
	return a.cost < c.cost
end
do
	local t = { { cost = 5, b = "x", u = "b" }, { cost = 5, b = "x", u = "a" }, { cost = 2, b = "y", u = "z" } }
	table.sort(t, byCost)
	assert(t[1].cost == 2 and t[2].u == "a")
end
local function candidates()
	local list = {}
	for id, info in pairs(ButtonInfo) do
		if info.levelReq <= levelNow() then
			for uid, up in pairs(UT.lookup[id] or {}) do
				local collectorOnly = up.effects ~= nil and #up.effects > 0
				for _, e in ipairs(up.effects or {}) do
					if not tostring(e.type):find("^collector") then
						collectorOnly = false
					end
				end
				local gd = up.globalDependency
				if
					up.cost
					and up.cost.currency == "coins"
					and not collectorOnly
					and not owned(id, uid)
					and (up.dependency == UT.enums.rootUpgrade or owned(id, up.dependency))
					and (gd == nil or owned(gd.buttonId, gd.upgradeId))
				then
					list[#list + 1] = { b = id, u = uid, cost = up.cost.amount }
				end
			end
		end
	end
	table.sort(list, byCost)
	return list
end

local function treeStep()
	local list, coins, bought = candidates(), coinsNow(), 0
	treeNext = list[1] and list[1].cost or nil
	for _, c in ipairs(list) do
		local key = c.b .. ":" .. c.u
		if c.cost > coins or bought >= TREE_PER_PASS then
			break
		end
		if not (parked[key] and os.clock() < parked[key]) then
			local reply = callTimed(UPGRADE_RF, "requestUpgradePurchase", c.b, c.u)
			if type(reply) == "table" and type(reply.xpAwarded) == "number" then
				stats.tree += 1
				bought += 1
				coins -= c.cost
				parked[key] = os.clock() + 3 -- the mirror lags one beat; do not buy it twice
			else
				parked[key] = os.clock() + PARK
			end
		end
	end
end

local treeFirst, treeActive = true, false
local function itemStep()
	local coins = coinsNow()
	if treeFirst and treeActive and treeNext and coins < treeNext then
		return -- saving for a tree upgrade
	end
	local preview = IU.getUpgradeAllPreview(client.inventory(), coins)
	if preview.upgradeCount > 0 then
		local reply = callTimed(INVENTORY_RF, "upgradeAll")
		if type(reply) == "table" and type(reply.upgradesPurchased) == "number" then
			stats.items += reply.upgradesPurchased
		end
	end
end

local function sameSet(a, b)
	if #a ~= #b then
		return false
	end
	local s = {}
	for _, v in ipairs(a) do
		s[v] = true
	end
	for _, v in ipairs(b) do
		if not s[v] then
			return false
		end
	end
	return true
end
assert(sameSet({ "a", "b" }, { "b", "a" }) and not sameSet({ "a" }, { "b" }))

local function equipStep()
	local slots = IU.getUnlockedSlotCount(client.level(), client.monetization.gamepasses())
	local best = IU.getBestEquippedItemIds(client.inventory(), slots)
	if #best > 0 and not sameSet(best, client.equipped()) then
		if IC and IC.equipBest then
			IC:equipBest()
		else
			client.equipped(best)
			local re = RE("InventoryService")
			if re then
				re:FireServer("setEquippedItems", best)
			end
		end
		stats.equip += 1
	end
end

local function indexStep()
	for _ = 1, 10 do
		if not IRU.isClaimable(client.index()) then
			return
		end
		local ok = callTimed(INDEX_RF, "requestClaimReward")
		if not ok then
			return
		end
		stats.index += 1
	end
end

-- bonus button ---------------------------------------------------------------
-- A world bonus button (0.0001 per click) pays a stack of items and chains into a bigger one.
-- Pressed through the game's own activate() (requestPress + the press animation). Out of
-- range we snap next to it and straight back: the server only range-checks the press.
-- ponytail: UNPROVEN, the dump never caught a spawn. Every spawn and its outcome prints to F9;
-- requestArm (spending a held bonus consumable) is not wired until its reply has been seen.
local bonusSeen = {}
local function bonusStep()
	local root = hrp()
	if not (BBC and root) then
		return
	end
	for id, b in pairs(BBC.buttons) do
		if b:canPress() then
			local dist = (root.Position - b.position).Magnitude
			if not bonusSeen[id] then
				bonusSeen[id] = true
				print(("[tapbuttons] bonus button %s stage %s at %.0f studs"):format(tostring(id), tostring(b.depth), dist))
				task.delay(BONUS_SETTLE + BONUS_HOLD + 1, function()
					if BBC.buttons[id] then
						print("[tapbuttons] bonus button " .. tostring(id) .. " is still there: the press was refused (or it expired)")
					else
						stats.bonus += 1
						print("[tapbuttons] bonus button " .. tostring(id) .. " consumed")
					end
				end)
			end
			local home
			if dist > BONUS_RANGE then
				home = root.CFrame
				player.Character:PivotTo(CFrame.new(b.position + Vector3.new(4, 3, 0)))
				task.wait(BONUS_SETTLE)
			end
			BBC:activate(b)
			if home then
				task.wait(BONUS_HOLD)
				pcall(function()
					player.Character:PivotTo(home)
				end)
			end
			return -- one per pass; the next pass re-reads the world
		end
	end
end

-- cutscenes ------------------------------------------------------------------
local cutPrev
local function setCuts(state)
	if state then
		if cutPrev == nil then
			cutPrev = client.settings.rareItemCutscenes()
		end
		client.settings.rareItemCutscenes("off")
	elseif cutPrev ~= nil then
		client.settings.rareItemCutscenes(cutPrev)
		cutPrev = nil
	end
end

-- loops ----------------------------------------------------------------------
-- one generation counter per toggle: off-then-on inside one wait must not leave a second thread alive
local function loop(label, gapOf, step)
	local gen, running = 0, false
	return function(state)
		running = state
		gen += 1
		local mine = gen
		if not state then
			return
		end
		task.spawn(function()
			while running and gen == mine do
				local ok, err = pcall(step)
				if not ok then
					note(label .. ": " .. tostring(err))
					task.wait(1)
				end
				task.wait(gapOf)
			end
		end)
	end
end

local setClick = loop("click", 0, clickStep)
local setLoot = loop("loot", CLAIM_EVERY, claimStep)
local setTree = loop("tree", TREE_GAP, treeStep)
local setItems = loop("items", ITEM_GAP, itemStep)
local setEquip = loop("equip", EQUIP_GAP, equipStep)
local setIndex = loop("index", INDEX_GAP, indexStep)
local setBonus = loop("bonus", BONUS_GAP, bonusStep)
local setZoneLoop = loop("zone", ZONE_GAP, function()
	local id = targetZone()
	if id and not atZone(id) then
		hop(id)
		if hopFails >= HOP_FAILS then
			hopFails = 0
			note("Auto zone: the server keeps reverting the hop; switched off. Walk to the button yourself")
			if zoneToggle then
				pcall(zoneToggle.SetValue, zoneToggle, false) -- re-enters setZone(false)
			end
		end
	end
end)
local function setZone(state)
	zoneOn = state
	setZoneLoop(state)
end
local function setTreeToggle(state)
	treeActive = state
	if not state then
		treeNext = nil
	end
	setTree(state)
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Tap Buttons", size = UDim2.fromOffset(560, 430), statusBar = true })
if not Window then
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "house")
local Farm = Tab:AddLeftGroupbox("Farm", "mouse-pointer-click")
local Spend = Tab:AddRightGroupbox("Spend", "coins")
local Info = Tab:AddRightGroupbox("Stats", "activity") -- the live headline is the strip under the title bar; this holds the rest

local toggles = {}
local function tog(box, idx, text, tip, cb)
	local t = box:AddToggle(idx, { Text = text, Tooltip = tip, Default = false, Callback = cb })
	toggles[#toggles + 1] = t
	return t
end

tog(Farm, "Click", "Auto Click", "Presses the zone's button through the game's own click(). The gap is learned from the server's refusals", setClick)
tog(Farm, "Loot", "Auto Collect", "Claims every drop and coin of the zone you stand at, no walking to it", setLoot)
zoneToggle = tog(Farm, "Zone", "Auto Zone", "Hops next to the best button your level opens. Turns itself off if the server reverts the hop", setZone)
local zoneValues = { "Auto" }
do
	local rows = {}
	for id, info in pairs(ButtonInfo) do
		rows[#rows + 1] = { id = id, req = info.levelReq }
	end
	table.sort(rows, function(a, b)
		return a.req < b.req
	end)
	for _, r in ipairs(rows) do
		zoneValues[#zoneValues + 1] = r.id
	end
end
Farm:AddDropdown("ZonePick", {
	Text = "区域",
	Tooltip = "自动 = 你的等级解锁的最高按钮。锁定选择会回退到自动",
	Values = zoneValues,
	Default = "Auto",
	Callback = function(v)
		if table.find(zoneValues, v) then
			zonePick = v
		end
	end,
})
if BBC and BBU then
	tog(Farm, "Bonus", "Auto Bonus Button", "Presses any bonus button that drops, hopping next to it and back if it is out of range. Unproven: every spawn prints to F9", setBonus)
end
tog(Farm, "Cuts", "Skip rare cutscenes", "Sets Rare item cutscenes to Off in the game's settings (a cutscene blocks clicking). Restored when you stop", setCuts)

tog(Spend, "Tree", "Auto Tree upgrade", "Cheapest affordable skill-tree upgrade first, on every button you can open. Skips collector carts", setTreeToggle)
tog(Spend, "Items", "Auto Item upgrade", "upgradeAll: upgrades every item you hold enough copies of", setItems)
Spend:AddDropdown("Priority", {
	Text = "金币用于",
	Tooltip = "树优先：存树升级时物品升级等待。两者：物品能花就花",
	Values = { "Tree first", "Both" },
	Default = "Tree first",
	Callback = function(v)
		treeFirst = v == "Tree first"
	end,
})
tog(Spend, "Equip", "Auto Equip best", "Re-equips the strongest items whenever the best set changes", setEquip)
tog(Spend, "Index", "Auto Index reward", "Claims index rewards as soon as the game says one is ready", setIndex)

Farm:AddToggle("All", {
	Text = "全部",
	Tooltip = "同时切换上方所有开关",
	Default = false,
	Callback = function(v)
		for _, t in ipairs(toggles) do
			pcall(t.SetValue, t, v)
		end
	end,
})

local statsLine = Info:AddLabel("-", true)
Info:SetCollapsed(true)
-- a resumed thread lacks the capability to write the hidden GUI; Heartbeat (engine identity) does it
local last, nextStats = { clicks = 0, claimCoins = 0 }, 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	local now = os.clock()
	if now < nextStats then
		return
	end
	nextStats = now + 1
	local cps, cc = stats.clicks - last.clicks, stats.claimCoins - last.claimCoins
	last.clicks, last.claimCoins = stats.clicks, stats.claimCoins
	local waiting = 0
	for _ in pairs(pending) do
		waiting += 1
	end
	Window:SetStatus({
		{ "Zone", tostring(client.activeButton()) },
		{ "Level", levelNow() },
		{ "Coins", math.floor(coinsNow()) },
		{ "Clicks/s", cps },
		{ "Refused", stats.refused },
	})
	statsLine:SetText(
		("clicks %d/s | gap %.3fs | refused %d\nloot claimed %d | +%d coins/s | pending %d\nbanked: %d coins, %d items\ntree %d | items %d | equip %d | index %d | hops %d | bonus %d"):format(
			cps, gap, stats.refused, stats.claimed, math.floor(cc), waiting, stats.claimCoins, stats.claimItems,
			stats.tree, stats.items, stats.equip, stats.index, stats.hops, stats.bonus
		)
	)
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control: "All" is the master switch, and restoring it
-- would flip every other saved toggle a second time
Window:AddSettingsTab("TapButtons", { "All" })

local VirtualUser = game:GetService("VirtualUser")
table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

-- close ----------------------------------------------------------------------
local function stopAll()
	setClick(false)
	setLoot(false)
	setZone(false)
	setTreeToggle(false)
	setItems(false)
	setEquip(false)
	setIndex(false)
	setBonus(false)
	setCuts(false) -- puts the game's cutscene setting back
	local r = hrp()
	if r then
		r.Anchored = false
	end
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().tapButtonsStop = nil
end)

getgenv().tapButtonsStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().tapButtonsStop = nil
end
