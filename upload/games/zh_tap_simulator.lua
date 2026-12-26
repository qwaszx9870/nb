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

--[[ Tap Simulator -- tap, rebirth, skill tree, upgrades, hatch, equip best (72858262610964)

     TAP     : TapService.TapRequested at 10/s, which is the server's cap: faster taps are dropped
               silently (probed 5/10/20/50/100 per second: 15/28/29/29/29 answered in 3s). If you own the
               Auto Clicker skill it is switched on too: alone it pays the same as 10 manual taps/s, and the
               two together paid 4% more (421 vs 437 coins/s), so they share one cap.
     REBIRTH : RebirthService.RebirthRequested { Index } at your top unlocked tier (x1/5/25/125/600/...),
               once you can pay for it. A tier is charged at today's unit price and every single rebirth
               raises it by 175, so the big tier is a bulk discount (600 singles ~57M, one x600 ~26M at 240
               rebirths). Pays gems; resets coins to 0.
     CRAFT   : MachineService.MachineCraftRequested { Machine = "Golden", Action = "Craft", PetIds } with 6
               copies of a Normal pet (100%). The server wants you near the machine (~20 studs), so it walks
               to workspace.GoldenMachine and takes turns with Hatch. Craft All needs Goldens Mastery Lv. 4.
               Not wired: Diamond (its machine is on Heaven), Shiny (a timed queue).
     SKILLS  : SkillTreeService.Unlock { Name } on the cheapest node your gems cover, priced by the game's
               own SkillTreeFormula. A node the server refuses (not adjacent yet) is parked for a while.
     UPGRADE : UpgradeService.Purchase { Name } in the game's order, paid in gems (so it shares them with
               SKILLS). Most need a zone you have not reached ("ZoneLocked", RequiredZone = Winter) or a skill
               node ("SkillTreeNode"): those are parked and retried. Back-to-back calls get "RateLimited".
     HATCH   : EggService.EggHatchRequested { Egg, Count } with Count 3 when you can pay for 3, else 1 (the
               game's own pick; triple is free, x8 is a gamepass and not wired). One request per ~4.1s, paced
               by the server. It refuses past ~20 studs ("TooFar", OK at 18, refused at 25), so it walks next
               to the egg first.
     EQUIP   : PetService.PetActionRequested { Action = "EquipBest", Mode = "Clicks" }, the inventory's
               own Best button, whenever your pet count changes and every EQUIP_EVERY.
     INDEX   : PetIndexService.ClaimAllRequested on a slow beat (no visible change on a fresh account).
     CODES   : type a code, press Redeem (CodeService.RF.Redeem). No code list ships with the game.

     Movement: this server polices position. A 30-stud hop held; 60 and 150 studs, and a 40 studs/s
     glide, each made the server ignore every call for 20-40s afterwards (taps unanswered). So the only
     travel here is walking (Humanoid:MoveTo), which only Hatch needs.

     Probed and dead / not needed (do not re-probe):
       taps above 10/s                  dropped by the server, they only add flood risk
       quest claim                      the server auto-claims finished quests (QuestAutoClaimed)
       offline claim                    granted on join ("NothingPending"); pays 4 taps/s while away
       tap chests                       on locked islands, and range-checked ("Get closer to the chest!")
       hops over 30 studs, any glide    the server goes silent for 20-40s
     Not wired (Robux): x8 hatch, godly hatch, gamepass perks, token purchases.
     Anti-cheat: Comm kicks for a remote flood above 500 calls/s sustained (1500 in one second).

     RightControl opens / closes the panel. Stop: getgenv().tapSimStop() ]]

-- config ---------------------------------------------------------------------
local TAP_GAP = 0.1 -- 10/s is the server's cap; lower only adds dropped calls toward the flood limit
local REBIRTH_EVERY = 0.5 -- how often to check whether the top rebirth tier is affordable
local SKILL_EVERY = 2
local SKILL_PARK = 60 -- a node the server refused is not tried again for this long
local UPGRADE_EVERY = 3
local UPGRADE_PARK = 60 -- a refused upgrade (zone locked, too poor) waits this long
local UPGRADE_GAP = 0.5 -- between Purchase calls: three back to back got "RateLimited"
local HATCH_GAP = 0.3 -- after a hatch reply, before the next request; raise if the server answers "busy"
local HATCH_REPLY = 6 -- an EggHatchResult must land inside this
local HATCH_STAND = 8 -- studs from the egg to stand at (the server refuses past ~20)
local WALK_TIMEOUT = 10 -- give up a walk to the egg after this long
local EQUIP_GAP = 2
local EQUIP_EVERY = 30
local INDEX_EVERY = 60
local CALL_TIMEOUT = 5 -- an InvokeServer that has not answered by then is abandoned

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().tapSimStop then
	getgenv().tapSimStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[tapsim]", ...)
end

-- The panel strip is drained from a Heartbeat (a loop thread loses the capability after its first wait).
local pending, lastSaid = nil, nil
local function say(msg)
	pending = msg
	if msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

-- first(name, ...) prints a branch the first time it runs, so a live log shows which paths were taken
local seen = {}
local function first(name, ...)
	if not seen[name] then
		seen[name] = true
		log("first:", name, ...)
	end
end

-- game -----------------------------------------------------------------------
local Services = ReplicatedStorage:WaitForChild("RemoteServices", 15)
local ok, DataController, RebirthConfig, SkillTreeFormula, UpgradeConfig, EggConfig, EggPricing = pcall(function()
	return require(ReplicatedStorage:FindFirstChild("DataController", true)),
		require(ReplicatedStorage.Shared:FindFirstChild("RebirthConfig", true)),
		require(ReplicatedStorage.Shared.Progression.SkillTreeFormula),
		require(ReplicatedStorage.Shared.Progression.UpgradeConfig),
		require(ReplicatedStorage.Shared.Pets.LaunchEggConfig),
		require(ReplicatedStorage.Shared.Pets.EggPricing)
end)
if not Services or not ok then
	warn("[tapsim] the game's modules did not load:", DataController)
	return
end

local function remote(service, kind, name)
	return Services:WaitForChild(service):WaitForChild(kind):WaitForChild(name)
end
local TapRequested = remote("TapService", "RE", "TapRequested")
local AutoClickRequested = remote("AutoClickService", "RE", "AutoClickRequested")
local RebirthRequested = remote("RebirthService", "RE", "RebirthRequested")
local SkillUnlock = remote("SkillTreeService", "RF", "Unlock")
local UpgradePurchase = remote("UpgradeService", "RF", "Purchase")
local HatchRequested = remote("EggService", "RE", "EggHatchRequested")
local HatchResult = remote("EggService", "RE", "EggHatchResult")
local PetAction = remote("PetService", "RE", "PetActionRequested")
local IndexClaimAll = remote("PetIndexService", "RE", "ClaimAllRequested")
local CodeRedeem = remote("CodeService", "RF", "Redeem")

-- the client's live save mirror; the server writes into it, so reads are always current
local function data()
	return DataController:GetReplica().Data
end

local SUFFIX = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }
local function fmt(n)
	local i = 1
	while n >= 1000 and i < #SUFFIX do
		n /= 1000
		i += 1
	end
	return ("%.3g"):format(n) .. SUFFIX[i]
end
assert(fmt(25000) == "25K" and fmt(1500) == "1.5K" and fmt(100) == "100", "fmt")

-- InvokeServer has no timeout; a handler that never answers would park the loop forever
local function invoke(rf, ...)
	local args, result, done = table.pack(...), nil, false
	task.spawn(function()
		result = table.pack(pcall(function()
			return rf:InvokeServer(table.unpack(args, 1, args.n))
		end))
		done = true
	end)
	local t = os.clock()
	while not done and os.clock() - t < CALL_TIMEOUT do
		task.wait()
	end
	if not done then
		return nil, "timeout"
	end
	if not result[1] then
		return nil, tostring(result[2])
	end
	return result[2]
end

local stats = { taps = 0, rebirths = 0, skills = 0, upgrades = 0, hatched = 0, equips = 0, crafted = 0 }

-- one generation counter per toggle: off-then-on inside one wait must not leave two loops running
local function looper(name, pass)
	local gen = 0
	return function(on)
		gen += 1
		local mine = gen
		if not on then
			return
		end
		task.spawn(function()
			while gen == mine do
				local good, err = pcall(pass, function()
					return gen == mine
				end)
				if not good then
					warn("[tapsim] " .. name .. " pass failed:", err)
					task.wait(1)
				end
			end
		end)
	end
end

-- tap ------------------------------------------------------------------------
local seq = 2000000 -- our own ClientSequence range, clear of the game's counter
local autoClickWas = nil -- the player's own Auto Clicker setting, handed back on stop

local function hasAutoClicker()
	local good, has = pcall(SkillTreeFormula.HasAutoClicker, data())
	return good and has
end

local setTap = looper("tap", function(alive)
	if hasAutoClicker() and data().Settings.AutoClickerEnabled ~= true then
		if autoClickWas == nil then
			autoClickWas = false
		end
		first("autoclicker on")
		AutoClickRequested:FireServer({ Enabled = true })
	end
	local t0 = os.clock()
	while alive() and os.clock() - t0 < 5 do
		seq += 1
		TapRequested:FireServer({ Auto = false, ClientSequence = seq, Source = "button" })
		stats.taps += 1
		task.wait(TAP_GAP)
	end
end)

local function restoreAutoClicker()
	if autoClickWas == false then
		AutoClickRequested:FireServer({ Enabled = false })
	end
	autoClickWas = nil
end

-- rebirth --------------------------------------------------------------------
-- Tiers 1..RebirthButtons+1 are unlocked (a fresh account has 1; the first rebirth unlocked 2 and 3).
-- RebirthConfig.GetPrice = 800 * amount * (1 + 0.21875 * (rebirths - 1)): a whole tier is charged at
-- today's unit price, while every single rebirth raises it by 175. So the top tier is a bulk discount
-- (600 singles at 240 rebirths ~57M coins, one x600 ~26M) and waiting for it beats rebirthing small.
local rebirthPick = 0 -- tier index chosen in the panel; 0 = top unlocked

local function pickTier(d)
	local top = 1 + (d.Upgrades.RebirthButtons or 0)
	local tier = (rebirthPick > 0 and rebirthPick < top) and rebirthPick or top -- a locked pick waits for its button
	local amount = RebirthConfig.GetAmountFromIndex(tier)
	return tier, amount, RebirthConfig.GetPrice(amount, d.Statistics.Rebirths)
end
assert(RebirthConfig.GetPrice(600, 30) == 600 * RebirthConfig.GetPrice(1, 30), "a tier is priced at one unit price")

local setRebirth = looper("rebirth", function()
	local d = data()
	local tier, amount, price = pickTier(d)
	if d.Currencies.Coins >= price then
		local before = d.Statistics.Rebirths
		RebirthRequested:FireServer({ Index = tier })
		local t = os.clock()
		while data().Statistics.Rebirths == before and os.clock() - t < 3 do
			task.wait(0.1)
		end
		if data().Statistics.Rebirths > before then
			stats.rebirths += data().Statistics.Rebirths - before
			say(("rebirth x%s for %s coins (now %s)"):format(fmt(amount), fmt(price), fmt(data().Statistics.Rebirths)))
		else
			say(("rebirth tier %d refused at %s coins"):format(tier, fmt(d.Currencies.Coins)))
			task.wait(3)
		end
	end
	task.wait(REBIRTH_EVERY)
end)

-- skills ---------------------------------------------------------------------
local skillParked = {}

local function cheapestSkill(d)
	local best, bestPrice
	for name in pairs(SkillTreeFormula.Nodes) do
		if not d.SkillTree.Unlocked[name] and os.clock() >= (skillParked[name] or 0) then
			local good, price = pcall(SkillTreeFormula.GetPrice, d, name)
			local withheld = select(2, pcall(SkillTreeFormula.IsWithheld, d, name)) == true
			if good and type(price) == "number" and price > 0 and not withheld and (not bestPrice or price < bestPrice) then
				best, bestPrice = name, price
			end
		end
	end
	return best, bestPrice
end

local setSkills = looper("skills", function()
	local d = data()
	local name, price = cheapestSkill(d)
	if name and d.Currencies.Gems >= price then
		local reply, err = invoke(SkillUnlock, { Name = name })
		if type(reply) == "table" and reply.Success then
			stats.skills += 1
			say(("skill: %s for %s gems"):format(name, fmt(price)))
			return -- straight round: there may be another affordable node
		end
		skillParked[name] = os.clock() + SKILL_PARK
		first("skill refused " .. tostring(type(reply) == "table" and reply.Reason or err), name)
	end
	task.wait(SKILL_EVERY)
end)

-- upgrades -------------------------------------------------------------------
local upgradeParked = {}

local setUpgrades = looper("upgrades", function(alive)
	for _, name in ipairs(UpgradeConfig.Order) do
		if not alive() then
			return
		end
		local def = UpgradeConfig.Definitions[name]
		local level = data().Upgrades[name] or 0
		if def and level < def.Total and os.clock() >= (upgradeParked[name] or 0) then
			local reply, err = invoke(UpgradePurchase, { Name = name })
			if type(reply) == "table" and reply.Success then
				stats.upgrades += 1
				say(("upgrade: %s -> %d"):format(def.Title or name, level + 1))
			else
				local limited = type(reply) == "table" and reply.Reason == "RateLimited"
				upgradeParked[name] = os.clock() + (limited and 2 or UPGRADE_PARK)
				local why = type(reply) == "table" and (reply.Reason or "?") .. (reply.RequiredZone and (" " .. reply.RequiredZone) or "") or err
				first("upgrade refused " .. tostring(why), name)
			end
			task.wait(UPGRADE_GAP)
		end
	end
	task.wait(UPGRADE_EVERY)
end)

-- hatch ----------------------------------------------------------------------
local hatchEgg = "Basic"
local hatchSeq = 3000000
local lastResult = nil
local resultCon = HatchResult.OnClientEvent:Connect(function(r)
	if type(r) == "table" and type(r.Seq) == "number" and r.Seq > 3000000 then
		lastResult = r
	end
end)

local function eggModel(name)
	local eggs = workspace:FindFirstChild("Eggs")
	return eggs and eggs:FindFirstChild(name)
end

-- Hatch and Craft both walk you somewhere (egg / machine, ~20 studs each). One claim, so they take
-- turns per pass instead of steering the character against each other. Returns whether fn ran.
local busy = false
local function claim(fn, ...)
	if busy then
		return false
	end
	busy = true
	local good, err = pcall(fn, ...)
	busy = false
	if not good then
		error(err, 0)
	end
	return true
end

-- walking is the only travel that does not make this server stop answering (see the header)
local function walkNear(pos, alive)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not (hum and root) then
		return false
	end
	local flat = Vector3.new(root.Position.X - pos.X, 0, root.Position.Z - pos.Z)
	if flat.Magnitude <= HATCH_STAND + 4 then
		return true
	end
	local dir = flat.Magnitude > 0.1 and flat.Unit or Vector3.new(1, 0, 0)
	local goal = Vector3.new(pos.X, root.Position.Y, pos.Z) + dir * HATCH_STAND
	local t = os.clock()
	while alive() and os.clock() - t < WALK_TIMEOUT do
		hum:MoveTo(goal) -- re-issued: MoveTo gives up on its own after ~8s
		task.wait(0.5)
		local f = Vector3.new(root.Position.X - pos.X, 0, root.Position.Z - pos.Z)
		if f.Magnitude <= HATCH_STAND + 4 then
			return true
		end
	end
	return false
end

local function hatchPass(alive)
	local cfg = EggConfig[hatchEgg]
	local model = eggModel(hatchEgg)
	if not (cfg and model) then
		say("hatch: egg " .. tostring(hatchEgg) .. " not found")
		task.wait(2)
		return
	end
	-- the game's own pick (EggController.pickAutoHatchCount): 3 if you can pay for 3, else 1. 8 needs the
	-- x8Egg gamepass and is not wired
	local d = data()
	local count = (EggPricing.GetTotal(d, hatchEgg, cfg.Price, 3) <= d.Currencies.Coins and 3)
		or (EggPricing.GetUnitPrice(d, hatchEgg, cfg.Price) <= d.Currencies.Coins and 1)
	if not count then
		task.wait(0.5)
		return
	end
	if not walkNear(model:GetPivot().Position, alive) then
		say("hatch: could not walk to " .. hatchEgg)
		task.wait(2)
		return
	end
	hatchSeq += 1
	local mine = hatchSeq
	lastResult = nil
	HatchRequested:FireServer({ Egg = hatchEgg, Count = count, Auto = false, Seq = mine })
	local t = os.clock()
	while alive() and not (lastResult and lastResult.Seq == mine) and os.clock() - t < HATCH_REPLY do
		task.wait()
	end
	local r = lastResult
	if r and r.Seq == mine and r.Success then
		stats.hatched += type(r.Pets) == "table" and #r.Pets or count
		first("hatch ok x" .. count, hatchEgg, ("%.1fs"):format(os.clock() - t))
	elseif r and r.Seq == mine then
		say(("hatch refused: %s (%s)"):format(tostring(r.Error), hatchEgg))
		task.wait(2)
	else
		say("hatch: no reply in " .. HATCH_REPLY .. "s")
	end
end

local setHatch = looper("hatch", function(alive)
	if not claim(hatchPass, alive) then
		task.wait(0.5)
		return
	end
	task.wait(HATCH_GAP)
end)

-- equip ----------------------------------------------------------------------
local function petCount(d)
	local n = 0
	for _ in pairs(d.Pets.Owned) do
		n += 1
	end
	return n
end

local equipState = { count = -1, at = -99 }
local setEquip = looper("equip", function()
	local d, now = data(), os.clock()
	local n = petCount(d)
	if (n ~= equipState.count and now - equipState.at >= EQUIP_GAP) or now - equipState.at >= EQUIP_EVERY then
		local before = d.Pets.PowerMultiplier
		equipState.count, equipState.at = n, now
		PetAction:FireServer({ Action = "EquipBest", Mode = "Clicks" })
		stats.equips += 1
		task.wait(1)
		if data().Pets.PowerMultiplier ~= before then
			say(("equip best: power x%s -> x%s"):format(fmt(before), fmt(data().Pets.PowerMultiplier)))
		end
	end
	task.wait(0.5)
end)

-- craft ----------------------------------------------------------------------
-- MachineConfig.Chances[n] is the success % for n copies of one species; the last entry is 100%, so a
-- craft always uses exactly that many (Golden 6 Normal). The server wants you near the machine ("You must
-- be near the Golden Machine.": OK at ~17 studs, refused at ~23). Craft All is the game's bulk version,
-- but it needs Goldens Mastery Lv. 4, so this does one craft at a time.
-- ponytail: Golden only. The Diamond machine is on Heaven (an island you reach later); add "Diamond" to
-- CRAFTS with its model name once someone stands next to one.
local CRAFTS = { Golden = "GoldenMachine" } -- machine key -> model name in workspace
local MachineConfig = require(ReplicatedStorage.Shared.Pets.MachineConfig)
local CraftRequested = remote("MachineService", "RE", "MachineCraftRequested")
local CraftResult = remote("MachineService", "RE", "MachineCraftResult")
local craftReply = nil
local craftCon = CraftResult.OnClientEvent:Connect(function(r)
	craftReply = r
end)

-- copies of one species, of the machine's source tier, that nothing else wants
local function craftBatch(d, machine)
	local cfg = MachineConfig[machine]
	local need = cfg and cfg.Chances and #cfg.Chances
	if not need then
		return nil
	end
	local equipped = {}
	for _, id in ipairs(d.Pets.Equipped) do
		equipped[id] = true
	end
	local by = {}
	for id, p in pairs(d.Pets.Owned) do
		if p.Tier == cfg.SourceTier and not p.Locked and not equipped[id] and not p.Mutation and not p.Enchants and p.Rarity ~= "Secret" then
			local list = by[p.Name] or {}
			by[p.Name] = list
			list[#list + 1] = id
			if #list == need then
				return p.Name, list
			end
		end
	end
	return nil
end

-- the nearest copy of the machine (Sky Island has a second GoldenMachine far above spawn)
local function nearestModel(name)
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	local best, bestD
	for _, m in ipairs(workspace:GetChildren()) do
		if m.Name == name and root then
			local dist = (m:GetPivot().Position - root.Position).Magnitude
			if not bestD or dist < bestD then
				best, bestD = m, dist
			end
		end
	end
	return best
end

local function craftPass(alive)
	local did = false
	for machine, modelName in pairs(CRAFTS) do
		local name, ids = craftBatch(data(), machine)
		local model = name and nearestModel(modelName)
		if model and alive() and not walkNear(model:GetPivot().Position, alive) then
			say("craft: could not walk to the " .. machine .. " machine")
			model = nil
		end
		while model and name and alive() do
			craftReply = nil
			CraftRequested:FireServer({ Machine = machine, Action = "Craft", PetIds = ids })
			local t = os.clock()
			while not craftReply and os.clock() - t < CALL_TIMEOUT do
				task.wait()
			end
			if craftReply and craftReply.Crafted then
				stats.crafted += 1
				say(("craft: %d %s -> %s %s"):format(#ids, name, machine, name))
				did = true
				task.wait(0.3)
				name, ids = craftBatch(data(), machine) -- every batch while we stand here
			else
				say(("craft %s refused: %s"):format(machine, tostring(craftReply and craftReply.Reason or "no reply")))
				task.wait(5)
				break
			end
		end
	end
	return did
end

local setCraft = looper("craft", function(alive)
	-- only take the character when there is a batch to craft, so Hatch keeps it the rest of the time
	local ready = false
	for machine in pairs(CRAFTS) do
		ready = ready or craftBatch(data(), machine) ~= nil
	end
	if ready then
		claim(craftPass, alive)
	end
	task.wait(ready and 0.5 or 3)
end)

-- index ----------------------------------------------------------------------
local setIndex = looper("index", function(alive)
	IndexClaimAll:FireServer()
	local t = os.clock()
	while alive() and os.clock() - t < INDEX_EVERY do
		task.wait(1)
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Tap Simulator", statusBar = true })
if not Window then
	resultCon:Disconnect()
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "mouse-pointer-click")
local Farm = Tab:AddLeftGroupbox("Farm", "mouse-pointer-click")
local Spend = Tab:AddLeftGroupbox("Spend", "trending-up")
local Pets = Tab:AddRightGroupbox("Eggs and pets", "egg")
local Extra = Tab:AddRightGroupbox("Extras", "gift")

Farm:AddToggle("Tap", {
	Text = "自动点击",
	Tooltip = "每秒 10 次点击，服务器上限（更快的会被丢弃）。若你拥有还会开启自动点击技能",
	Default = false,
	Callback = setTap,
})
Farm:AddToggle("Rebirth", {
	Text = "自动重生",
	Tooltip = "能支付时在已解锁最高等级重生。金币重置为 0 并支付宝石",
	Default = false,
	Callback = setRebirth,
})
local TOP = "Top unlocked"
local rebirthValues, rebirthByLabel = { TOP }, { [TOP] = 0 }
for i = 1, 12 do
	local label = "x" .. fmt(RebirthConfig.GetAmountFromIndex(i))
	rebirthValues[#rebirthValues + 1] = label
	rebirthByLabel[label] = i
end
Farm:AddDropdown("RebirthAmount", {
	Text = "每循环重生次数",
	Tooltip = "最高已解锁是按重生计最便宜：等级按今日价格收费，而每次重生都会让下一级更贵。未解锁等级在开放前使用你最高级",
	Values = rebirthValues,
	Default = TOP,
	Callback = function(label)
		rebirthPick = rebirthByLabel[label] or 0
	end,
})
Spend:AddToggle("Skills", {
	Text = "自动技能树",
	Tooltip = "反复用宝石购买你能解锁的最便宜技能节点",
	Default = false,
	Callback = setSkills,
})
Spend:AddToggle("Upgrades", {
	Text = "自动升级",
	Tooltip = "按游戏顺序购买升级。大多需要尚未到达的区域；这些每分钟重试。用宝石支付，同自动技能树消耗的宝石",
	Default = false,
	Callback = setUpgrades,
})

local eggValues, eggByLabel, eggDefault = {}, {}, nil
do
	local list = {}
	for _, m in ipairs(workspace:FindFirstChild("Eggs") and workspace.Eggs:GetChildren() or {}) do
		local cfg = EggConfig[m.Name]
		if type(cfg) == "table" and type(cfg.Price) == "number" then
			list[#list + 1] = { name = m.Name, price = cfg.Price }
		end
	end
	table.sort(list, function(a, b)
		return a.price < b.price
	end)
	for _, e in ipairs(list) do
		local label = ("%s (%s)"):format(e.name, fmt(e.price))
		eggValues[#eggValues + 1] = label
		eggByLabel[label] = e.name
		if e.name == "Basic" then
			eggDefault = label
		end
	end
end
Pets:AddToggle("Hatch", {
	Text = "自动孵化",
	Tooltip = "可行时走到下方蛋旁边（服务器拒绝超过约 20 stud）并在能支付时逐个孵化",
	Default = false,
	Callback = setHatch,
})
Pets:AddDropdown("Egg", {
	Text = "蛋",
	Tooltip = "括号内为价格。未解锁岛屿上的蛋会被拒绝",
	Values = eggValues,
	Default = eggDefault,
	Callback = function(label)
		hatchEgg = eggByLabel[label] or hatchEgg
	end,
})
Pets:AddToggle("Equip", {
	Text = "自动装备最佳",
	Tooltip = "宠物数量变化时按背包按点击力量的最佳按钮",
	Default = false,
	Callback = setEquip,
})
Pets:AddToggle("Craft", {
	Text = "自动合成金色物品",
	Tooltip = "走到金机器，把每 6 个普通宠物变成金色（100%）。与自动孵化轮流。绝不触碰已装备、锁定、突变、附魔或秘密宠物",
	Default = false,
	Callback = setCraft,
})
Extra:AddToggle("Index", {
	Text = "自动领取图鉴",
	Tooltip = "每分钟领取每个宠物图鉴奖励。任务和离线奖励由服务器自己领取",
	Default = false,
	Callback = setIndex,
})
local codeText = ""
Extra:AddInput("Code", {
	Text = "代码",
	Default = "",
	Finished = false,
	Callback = function(text)
		codeText = text
	end,
})
local codeLine = Extra:AddLabel("-", true)
Extra:AddButton({
	Text = "兑换",
	Func = function()
		local code = codeText:gsub("^%s+", ""):gsub("%s+$", "")
		if code == "" then
			return
		end
		task.spawn(function()
			local reply, err = invoke(CodeRedeem, code)
			local msg = type(reply) == "table" and (reply.Success and "redeemed " .. code or tostring(reply.Reason or reply.Error or "refused")) or tostring(reply or err)
			say("code: " .. msg)
		end)
		codeLine:SetText("sent " .. code)
	end,
})

local conns = { resultCon, craftCon }
local note, nextStrip, tapMark, tapRate = "idle", 0, { t = os.clock(), n = 0 }, 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	if pending then
		note, pending = pending, nil
	end
	local now = os.clock()
	if now < nextStrip then
		return
	end
	nextStrip = now + 0.5
	if now - tapMark.t >= 5 then
		tapRate = (stats.taps - tapMark.n) / (now - tapMark.t)
		tapMark.t, tapMark.n = now, stats.taps
	end
	local d = data()
	pcall(Window.SetStatus, Window, { -- ponytail: thrown "lacking capability Plugin" when loaded through the bridge; silence, not fix
		{ "Coins", fmt(d.Currencies.Coins) },
		{ "Gems", fmt(d.Currencies.Gems) },
		{ "Rebirths", fmt(d.Statistics.Rebirths) },
		{ "Taps", ("%.1f/s"):format(tapRate) },
		{ "Hatched", stats.hatched },
		{ "Crafted", stats.crafted },
		{ "Skills", stats.skills },
		{ "Now", note },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("TapSimulator", {})

local VirtualUser = game:GetService("VirtualUser")
table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

-- close ----------------------------------------------------------------------
local function stopAll()
	setTap(false)
	setRebirth(false)
	setSkills(false)
	setUpgrades(false)
	setHatch(false)
	setEquip(false)
	setCraft(false)
	setIndex(false)
	restoreAutoClicker()
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().tapSimStop = nil
end)

getgenv().tapSimStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().tapSimStop = nil
end
