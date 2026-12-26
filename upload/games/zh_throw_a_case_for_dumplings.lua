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

--[[ Throw a Case for Dumplings -- perfect throws, training with the x2 tap, place best, sell weak, bars, cases, plot, claims, Santa gifts (107503891174296)

     THROW  : Throw(meter, cap, lucky) is the whole protocol, and the server takes the client's meter as
              told: meter 1 is a PERFECT throw (2x power), anything above is clamped to 1. cap is the game's
              "lands in" slider: it never raises power but does lower it, so
              Squishy.powerForDistance(zone middle) lands in any zone you can already reach (aimed at
              zones 5 / 8 / 11 / 13, 4 of 4 landed there, 2026-12-18); -1 = full power. One throw per ~2.6s (Throw.Cooldown
              2.5 + latency); sooner answers "Too fast!", so the loop asks again every THROW_RETRY.
              The server wants you on the throw line ("Stand on the throw line!" from the plot). 8 studs
              behind the line's centre is still accepted and the game's own aim mode does not start there
              (on the line it locks the camera), so that is where the script stands. No cutscene, no
              meter: each catch shows as the game's own toast.
     LUCKY  : "Use lucky throws" passes lucky = true while you own LuckyThrows (x100 luck, from Santa
              gifts and rewards). Never buys any.
     TRAIN  : standing on your bar pad IS training: the game's TrainController starts it on touch and the
              server pays ~2 reps/s by itself (Iron Bar 3/rep: +30 Power in 5s idle). Rep(true), the x2
              bubble's rep, sent every TAP_GAP adds ~20% (+37 vs +30 in 5s); Rep spam faster adds nothing.
              The bubble's badge (x1 / x1.2 / x1.5 / x2 / x3, weights 50/25/14/8/3) is the server's own
              BonusMult attribute, re-rolled every ~4s; the server pays ONE bonus per roll, PerRep x
              BonusMult (+19K at x1, +22.8K at x1.2, +28.5K at x1.5, probed 2026-12-18). Waiting for a high
              roll only forfeits the low ones, so tapping every beat is already the maximum. The bubble
              on screen is popped too, through the game's own TrainController.TapBonus, and the tap runs
              whenever you are training, Auto train on or not.
              Training holds you at the bar with an AlignPosition, so the script calls the game's own
              TrainController.Stop() before every move away (a teleport without it is pulled back).
     BOTH   : Throw + Train on together take turns: "Throws per turn" throws, then "Train seconds".
     PLACE  : PlaceBest, from anywhere, whenever an unplaced squishy beats the weakest placed one or a
              slot is free. SELL: Sell(uid), from anywhere (proven 76 studs from the sell pad), sells
              unplaced squishies that earn less than your weakest placed one, never a kept rarity or a
              kept mutation (Ruby x10 and Rainbow x20 by default). Keeping every mutation filled the
              60-slot bag (60/60 mutated, 2026-12-18) and a full bag refuses every throw ("Backpack
              full!"). SellAll is never used: it ignores those protections.
     BUY    : BuyBar, BuyCrate(next), ExpandPlot, all from anywhere and strictly in order (BuyCrate(5) while
              owning 3 answered false, no charge). Cheapest affordable first, one per pass.
     CLAIM  : ClaimIndexAll, ClaimFree, OfflineClaim, ClaimDaily (when DailyNext passes), ClaimQuest(i) for
              each finished quest in the Quests attribute (proven: +20 stars, +$170K), ClaimTiers for the
              free season track (refused below 50 stars; UNPROVEN past it).
     SANTA  : the SantaFly event (or SantaState) gives a drop's id, t0, seed, count; SantaDrop.plan() lays
              out every gift. The script teleports to each landed gift and sends SantaClaim(id, i).
              SantaState returns a LIST of live drops. 4 gifts claimed live (2026-12-18). Arrival is
              judged flat: aiming 3 studs over the first raycast hit and requiring 3 studs in 3D made
              the trip re-jump in place forever after the last gift, and throwing waited behind it.

     ICE    : the Winter event (the code still calls it Cupid / hearts). A Blizzard runs 5 min of every 30
              (CupidEvent.now(), same clock on every server) and freezes 6 zones, always including 18. A
              throw landing in a frozen zone comes out frozen 25% of the time (reply.cupid), and only a FROZEN
              catch rolls for that zone's ONE Ice Block (25% in zones 1-7, 12% 8-12, 6% 13-17, 2.5% in 18,
              certain on the 4th / 8th / 16th / 40th). Live 17:00 Blizzard: zones 4, 5, 7, 8 in 61 throws,
              zone 8 alone took 46 (its 8th frozen catch). So during a Blizzard the script aims every
              throw at the lowest frozen zone still missing a block, then PlaceHearts from the line.
              Progress is State.Cupid: Hand, Placed, Pity by zone. 18 placed = Ice King.

     INDEX  : Squishy.slotChances(zone, case, how far into the zone) is the game's own odds table: each third
              of a zone opens two more slots and the best case lands on the top two (18% / 82%). The script
              scans every reachable spot and aims at the best total odds of a missing dumpling. With a high
              case the first one or two slots of older zones are ~0% (Case 26: 0.18% / 0.00009%) and no
              remote picks an older case, so those are skipped (INDEX_MIN_ODDS).

     Movement (measured 2026-12-18): a direct teleport of ~85 studs held (plot -> throw line); the hop
     ladder held to 40 and ran out of floor, not into a revert. Trips here are all under ~150 studs and go
     in JUMP-sized teleports.

     Probed and dead (do not re-probe):
       Throw from the plot / 15 studs behind the line   "Stand on the throw line!"
       Throw meter > 1, cap 1e12                        clamped: same power as meter 1
       Rep from 63 studs off the bar                    no Power
       BuyCrate skipping a tier                         false, no charge
     Not wired: StealDNA (Robux products only), Dice / lucky packs / bar skips / starter pack (Robux),
       group reward (needs the group joined), Gift, AdminRun, ClaimTier (one tier; ClaimTiers takes them all), Place / Hold (hand
       placing; PlaceBest does it).

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().caseDumplingsStop() ]]

-- config ---------------------------------------------------------------------
local THROW_GAP = 2.45 -- after an accepted throw, before asking again; the server's floor is ~2.55
local THROW_RETRY = 0.12 -- between asks while the server answers "Too fast!"
local LINE_BACK = -8 -- studs behind the line's centre: accepted there, and the aim mode stays off (-15 refused)
local LIFT = 4 -- root height over a pad / the line
local JUMP = 80 -- longest single teleport; ~85 held. Lower it if you get pulled back
local JUMP_SETTLE = 0.35
local TAP_GAP = 0.5 -- Rep(true) beat while training; faster measured no better
local PLACE_EVERY = 3
local SELL_GAP = 0.25 -- between single sells
local BUY_EVERY = 1
local CLAIM_EVERY = 30
local SANTA_POLL = 5
local INDEX_MIN_ODDS = 5 -- % per throw; a missing dumpling below this is skipped as out of reach
local PLACE_RETRY = 10-- after the Winter Incubator refuses your Ice Blocks, before asking again
local STUCK_AFTER = 30

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local player = Players.LocalPlayer

if getgenv and getgenv().caseDumplingsStop then
	getgenv().caseDumplingsStop() -- re-running must not stack a second panel/loop
end

local Shared = ReplicatedStorage:WaitForChild("Shared", 10)
if not (Shared and Shared:FindFirstChild("Lib") and Shared.Lib:FindFirstChild("Squishy")) then
	warn("[cases] this is not Throw a Case for Dumplings (no Shared.Lib.Squishy)")
	return
end
local Net = require(Shared.Lib.Net)
local peek = require(Shared.Lib.Fusion).peek
local State = require(Shared.Client.State)
local Squishy = require(Shared.Lib.Squishy)
local GameConfig = require(Shared.Configs.GameConfig)
local SantaDrop = require(Shared.Configs.SantaDrop)
local CupidEvent = require(Shared.Lib.CupidEvent) -- the live event's clock, Winter included
local Registry = require(Shared.Lib.ClientRegistry)

local okNotify, Notify = pcall(require, Shared.Client.Notify)
if not okNotify then
	Notify = nil
end

local running = true
local conns = {}
local throwOn, trainOn, tapOn, luckyOn, toastOn = false, false, true, false, true
local placeOn, sellOn, iceOn, indexOn = false, false, false, false
local barOn, caseOn, plotOn, claimOn, santaOn = false, false, false, false, false
local keepRarity, keepMutation = {}, {} -- keepMutation is keyed by the item's m (1 = none)
local THROWS_PER_TURN, TRAIN_SECONDS = 15, 45
local stats = { throws = 0, since = os.clock(), last = "-", best = 0, bestName = "-", sold = 0, soldCash = 0, gifts = 0 }

-- notes ----------------------------------------------------------------------
local pending = {} -- loop threads leave notes here, the Heartbeat drains them
local mark, markAt = "idle", os.clock()
local function step(s)
	mark, markAt = s, os.clock()
end
local function note(s)
	pending.now = s
end
local function short(n)
	n = tonumber(n) or 0
	local units = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }
	local i = 1
	while math.abs(n) >= 1000 and i < #units do
		n, i = n / 1000, i + 1
	end
	return (i == 1 and "%.0f%s" or "%.2f%s"):format(n, units[i])
end
assert(short(950) == "950" and short(1500) == "1.50K" and short(2e14) == "200.00T")

local function ask(name, ...)
	local ok, r = pcall(Net.InvokeServer, Net, name, ...)
	if ok then
		return r
	end
	warn("[cases] " .. name .. " threw: " .. tostring(r))
	return nil
end

local function get(key)
	local ok, v = pcall(peek, State[key])
	return ok and v or nil
end

-- world ----------------------------------------------------------------------
local function rootPart()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum and hum.Health > 0 then
		return char:FindFirstChild("HumanoidRootPart"), hum
	end
	return nil
end

local function game_()
	return workspace:FindFirstChild("SquishyGame")
end

local function lineSpot()
	local g = game_()
	local zone = g and g:FindFirstChild("ThrowZone") and g.ThrowZone:FindFirstChild("Zone")
	return zone and zone.Position + Vector3.new(0, LIFT, LINE_BACK)
end

local function barSpot()
	local g = game_()
	local plots = g and g:FindFirstChild("Plots")
	local plot = plots and plots:FindFirstChild("Plot" .. tostring(player:GetAttribute("Plot")))
	local pad = plot and plot:FindFirstChild("PullBar") and plot.PullBar:FindFirstChild("BarPad")
	return pad and pad.Position + Vector3.new(0, LIFT - 1, 0), pad
end

local function controller(name)
	local ok, c = pcall(Registry.TryGet, name)
	return ok and c or nil
end

-- Training anchors you to the bar; the game's own Stop releases it (and sends TrainStop).
local function leaveBar()
	if player:GetAttribute("Training") or get("Training") then
		local tr = controller("TrainController")
		if tr then
			pcall(tr.Stop)
		end
		task.wait(0.2)
		if player:GetAttribute("Training") then
			pcall(Net.FireServer, Net, "TrainStop") -- Stop says nothing when only the server was training
		end
	end
end

local function put(pos)
	local root = rootPart()
	if root then
		root.CFrame = CFrame.new(pos) * root.CFrame.Rotation
		root.AssemblyLinearVelocity = Vector3.zero
	end
end

local function flat(v)
	return Vector3.new(v.X, 0, v.Z).Magnitude
end

-- JUMP-sized teleports, each checked; two undone jumps in a row give up. Arrival is judged flat: a
-- landing a few studs below the aim point (physics settling onto the floor) is there, not a reason
-- to jump again, and the jump count is bounded so a target that can never be reached ends the trip.
local function travel(goal, alive)
	local undone = 0
	local root0 = rootPart()
	local jumps = root0 and math.ceil(flat(goal - root0.Position) / JUMP) + 3 or 0
	while alive() and undone < 2 and jumps > 0 do
		jumps -= 1
		local root = rootPart()
		if not root then
			return false
		end
		local d = goal - root.Position
		if flat(d) < 3 and math.abs(d.Y) < 10 then
			return true
		end
		local to = d.Magnitude <= JUMP and goal or root.Position + d.Unit * JUMP
		put(to)
		task.wait(JUMP_SETTLE)
		root = rootPart()
		if not root then
			return false
		end
		if flat(root.Position - to) > 8 then
			undone += 1
		else
			undone = 0
		end
	end
	local root = rootPart()
	return root ~= nil and flat(goal - root.Position) < 3
end

-- squishies ------------------------------------------------------------------
local function incomeOf(item)
	local ok, v = pcall(Squishy.income, item)
	return ok and tonumber(v) or 0
end

local function rarityOf(item)
	local def = GameConfig.Squishies[item.k]
	return def and def.Rarity or "?"
end

-- weakest placed income, placed count, slot count, and the unplaced list
local function plot()
	local inv, placed = get("Inv") or {}, get("Placed") or {}
	local isPlaced, low, n = {}, math.huge, 0
	for _, uid in pairs(placed) do
		isPlaced[uid] = true
		if inv[uid] then
			n += 1
			low = math.min(low, incomeOf(inv[uid]))
		end
	end
	local loose = {}
	for uid, item in pairs(inv) do
		if not isPlaced[uid] then
			table.insert(loose, { uid = uid, item = item, income = incomeOf(item) })
		end
	end
	return (n > 0 and low or 0), n, get("Slots") or 10, loose
end

local function sellable(e, low, full)
	if not full or e.income >= low then
		return false
	end
	if keepRarity[rarityOf(e.item)] then
		return false
	end
	return not keepMutation[e.item.m or 1]
end
do
	keepMutation[6] = true
	assert(sellable({ income = 1, item = { k = "?", m = 1 } }, 5, true))
	assert(not sellable({ income = 1, item = { k = "?", m = 1 } }, 5, false))
	assert(not sellable({ income = 9, item = { k = "?", m = 1 } }, 5, true))
	assert(sellable({ income = 1, item = { k = "?", m = 2 } }, 5, true))
	assert(not sellable({ income = 1, item = { k = "?", m = 6 } }, 5, true))
	keepMutation[6] = nil
end

local function showCatch(r)
	local item = { k = r.k, m = r.m, s = r.s }
	local okName, name = pcall(Squishy.fullName, item)
	name = okName and name or tostring(r.k)
	local inc = tonumber(r.income) or incomeOf(item)
	stats.last = ("%s $%s/s"):format(name, short(inc))
	if inc > stats.best then
		stats.best, stats.bestName = inc, name
	end
	if toastOn and Notify then
		pcall(Notify.push, "ok", ("%s%s  $%s/s  zone %s"):format(r.lucky and "LUCKY " or "", name, short(inc), tostring(r.zone)))
	end
end

-- farm -----------------------------------------------------------------------
local lastThrow = 0

-- cap limits the throw's power so it lands in a nearer zone; nil throws at full power
local function throwOnce(alive, cap)
	leaveBar()
	local spot = lineSpot()
	if not spot then
		step("no throw line")
		note("cannot find the throw line")
		task.wait(1)
		return
	end
	local root = rootPart()
	if not root then
		task.wait(0.5)
		return
	end
	if flat(root.Position - spot) > 3 then
		step("to the line")
		if not travel(spot, alive) then
			note("could not reach the throw line")
			task.wait(1)
			return
		end
	end
	local left = lastThrow + THROW_GAP - os.clock()
	if left > 0 then
		task.wait(left)
	end
	step("throw")
	while alive() do
		local lucky = luckyOn and (tonumber(player:GetAttribute("LuckyThrows")) or 0) > 0
		local r = ask("Throw", 1, cap or -1, lucky and not cap)
		if type(r) == "table" and r.ok then
			lastThrow = os.clock()
			stats.throws += 1
			showCatch(r)
			note(("threw %s (power %s)"):format(r.dist and math.floor(r.dist) .. " studs" or "?", short(r.power)))
			return r
		end
		local err = type(r) == "table" and tostring(r.err) or "no reply"
		if err ~= "Too fast!" then
			note("throw refused: " .. err)
			if not err:find("Backpack") then
				warn("[cases] throw refused: " .. err)
			end
			task.wait(err:find("Backpack") and 3 or 1)
			return nil
		end
		task.wait(THROW_RETRY)
	end
	return nil
end

local function trainFor(seconds, alive)
	local spot, pad = barSpot()
	if not spot then
		step("no bar")
		note("cannot find your bar")
		task.wait(1)
		return
	end
	local root = rootPart()
	if root and flat(root.Position - spot) > 4 and not get("Training") then
		step("to the bar")
		travel(spot, alive)
	end
	step("train")
	local p0, t0 = tonumber(player:GetAttribute("Power")) or 0, os.clock()
	while alive() and os.clock() - t0 < seconds do
		-- Begin is what a step onto the pad calls. A bare TrainStart trains on the server only: the
		-- client never enters training, so it spawns no bubbles and sends no reps of its own.
		local tr = not get("Training") and controller("TrainController")
		if tr then
			pcall(tr.Begin, pad)
		end
		local gained = (tonumber(player:GetAttribute("Power")) or 0) - p0
		note(("training +%s Power (%.1f/s)"):format(short(gained), gained / math.max(os.clock() - t0, 0.1)))
		task.wait(TAP_GAP)
	end
end

-- body thread: the only thing that moves the character ------------------------
local santaJob -- { id, t0, seed, count, got }

local function santaGifts(job)
	local out = {}
	local okPlan, plan = pcall(SantaDrop.plan, job.seed, job.count)
	if not okPlan then
		return out
	end
	local got = {}
	for _, i in ipairs(job.got or {}) do
		got[i] = true
	end
	local now = workspace:GetServerTimeNow()
	for i, g in pairs(plan) do
		local land = job.t0 + g.t + SantaDrop.Toss
		if not got[i] and now >= land and now < land + SantaDrop.Life then
			table.insert(out, { i = i, x = g.x, z = g.z })
		end
	end
	return out
end

local function groundY(x, z)
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { player.Character }
	params.RespectCanCollide = true -- the gifts and their effects are not floor
	local hit = workspace:Raycast(Vector3.new(x, 400, z), Vector3.new(0, -600, 0), params)
	return hit and hit.Position.Y or 154
end

local function santaRun(running_)
	local function alive()
		return running_() and santaOn -- switching Santa off ends the trip, not only the next gift
	end
	local job = santaJob
	local gifts = santaGifts(job)
	if #gifts == 0 then
		local stillComing = workspace:GetServerTimeNow() < job.t0 + SantaDrop.length() + SantaDrop.Toss
		if not stillComing then
			santaJob = nil
		end
		return false
	end
	leaveBar()
	for _, g in ipairs(gifts) do
		if not (alive() and santaOn) then
			break
		end
		step("santa gift " .. g.i)
		travel(Vector3.new(g.x, groundY(g.x, g.z) + 3, g.z), alive)
		local r = ask("SantaClaim", job.id, g.i)
		job.got = job.got or {}
		table.insert(job.got, g.i)
		if type(r) == "table" and r.ok then
			stats.gifts += 1
			print(("[cases] santa gift %d: %s"):format(g.i, tostring(r.text)))
		else
			print(("[cases] santa gift %d refused: %s"):format(g.i, type(r) == "table" and tostring(r.err) or tostring(r)))
		end
	end
	return true
end

-- ice blocks: one per zone, caught only while that zone is frozen
local function ice()
	local c = get("Cupid")
	c = type(c) == "table" and c or {}
	local hand, placed = c.Hand or {}, c.Placed or {}
	return hand, placed, function(z)
		return hand[z] or hand[tostring(z)] or placed[z] or placed[tostring(z)]
	end
end

-- lowest zone that is wanted and within reach; the low ones have the best odds
local function pickZone(zones, owned, reach)
	local best
	for _, z in pairs(zones) do
		if z <= reach and not owned(z) and (not best or z < best) then
			best = z
		end
	end
	return best
end
do
	local has = function(z)
		return z == 4
	end
	assert(pickZone({ 4, 8, 5, 18 }, has, 13) == 5)
	assert(pickZone({ 4, 18 }, has, 13) == nil)
end

local function iceZone()
	local now = iceOn and CupidEvent.now()
	if not (now and now.active) then
		return nil
	end
	local _, _, owned = ice()
	local _, reach = Squishy.throwDistance(tonumber(player:GetAttribute("Power")) or 0, 1)
	return pickZone(now.zones, owned, reach), now
end

local placeAfter = 0
local function placeIce(alive)
	step("place ice blocks")
	local r = ask("PlaceHearts")
	if not (type(r) == "table" and r.ok) then
		-- never refused for distance so far; the pad is the fallback if it is
		local pad = game_() and game_():FindFirstChild("WinterStand") and game_().WinterStand:FindFirstChild("WinterPad")
		if pad then
			leaveBar()
			travel(pad.Position + Vector3.new(0, LIFT - 1, 0), alive)
			r = ask("PlaceHearts")
		end
	end
	if type(r) == "table" and r.ok then
		print(("[cases] placed %s ice block(s)"):format(tostring(r.moved)))
		for _, text in pairs(r.rewards or {}) do
			print("[cases] ice reward: " .. tostring(text))
		end
	else
		placeAfter = os.clock() + PLACE_RETRY
		warn("[cases] ice blocks refused: " .. (type(r) == "table" and tostring(r.err) or tostring(r)))
	end
end

-- true when it used the turn
local function iceRun()
	local function alive()
		return running and iceOn
	end
	if next((ice())) ~= nil and os.clock() >= placeAfter then
		placeIce(alive)
		return true
	end
	local z = iceZone()
	if not z then
		return false
	end
	local zone = GameConfig.Zones[z]
	local r = throwOnce(alive, math.ceil(Squishy.powerForDistance(zone.Start + zone.Length * 0.5)))
	if r then
		if r.cupid then
			task.wait(0.3) -- the block reaches State.Cupid with the next state push
		end
		-- r.cupid is only "this one is frozen"; the block itself shows up in Hand
		local got = r.cupid and next((ice())) ~= nil
		local what = got and "ICE BLOCK" or r.cupid and "frozen, no block" or "not frozen"
		print(("[cases] ice throw at zone %d landed in %s: %s"):format(z, tostring(r.zone), what))
		note(("ice: zone %d, %s"):format(z, what))
	end
	return true
end

-- index: the landing spot with the best total odds of something not in the index yet
local indexNote = "-"
local function indexTarget()
	local index, crate = get("Index") or {}, get("Crate")
	local farthest = Squishy.throwDistance(tonumber(player:GetAttribute("Power")) or 0, 1)
	local bestOdds, bestDist, bestZone, easy, hard = 0, nil, nil, 0, 0
	for z, list in ipairs(GameConfig.ZoneSquishies) do
		local zone, top = GameConfig.Zones[z], {}
		for f = 0.02, 0.98, 0.04 do
			local dist = zone.Start + zone.Length * f
			if dist > farthest then
				break
			end
			local sum = 0
			for i, chance in ipairs(Squishy.slotChances(z, crate, f)) do
				if not index[list[i]] then
					top[i] = math.max(top[i] or 0, chance)
					if chance >= INDEX_MIN_ODDS then
						sum += chance
					end
				end
			end
			if sum > bestOdds then
				bestOdds, bestDist, bestZone = sum, dist, z
			end
		end
		for i, k in ipairs(list) do
			if not index[k] then
				if (top[i] or 0) >= INDEX_MIN_ODDS then
					easy += 1
				else
					hard += 1
				end
			end
		end
	end
	indexNote = ("%d to catch, %d out of reach"):format(easy, hard)
	return bestDist, bestZone, bestOdds
end

-- true when it used the turn
local function indexRun()
	local dist, z, odds = indexTarget()
	if not dist then
		return false
	end
	-- a perfect throw adds MeterStuds on top of what the power gives
	local cap = math.ceil(Squishy.powerForDistance(dist - GameConfig.Throw.MeterStuds))
	local r = throwOnce(function()
		return running and indexOn
	end, cap)
	if r then
		note(("index: zone %d, %.0f%% odds, %s"):format(z, odds, r.isNew and "NEW!" or "not new"))
		if r.isNew then
			print(("[cases] index: new %s (zone %s, aimed %d at %.0f%%)"):format(tostring(r.k), tostring(r.zone), z, odds))
			ask("ClaimIndexAll")
		end
	end
	return true
end

local phase, phaseAt, phaseThrows = "throw", os.clock(), 0

task.spawn(function()
	while running do
		local function alive()
			return running
		end
		local ok, err = pcall(function()
			if santaOn and santaJob and santaRun(alive) then
				return
			end
			if iceOn and iceRun() then
				return
			end
			if indexOn and indexRun() then
				return
			end
			local mode = (throwOn and trainOn) and "both" or throwOn and "throw" or trainOn and "train" or nil
			if mode == "throw" then
				throwOnce(function()
					return running and throwOn
				end)
			elseif mode == "train" then
				trainFor(1, function()
					return running and trainOn and not throwOn
				end)
			elseif mode == "both" then
				local both = function()
					return running and throwOn and trainOn
				end
				if phase == "throw" then
					throwOnce(both)
					phaseThrows += 1
					if phaseThrows >= THROWS_PER_TURN then
						phase, phaseAt = "train", os.clock()
					end
				else
					trainFor(math.max(TRAIN_SECONDS - (os.clock() - phaseAt), 0), function()
						return both() and not iceZone() -- a Blizzard does not wait for the turn to end
					end)
					if os.clock() - phaseAt >= TRAIN_SECONDS then
						phase, phaseThrows = "throw", 0
					end
				end
			else
				step("idle")
				task.wait(0.2)
			end
		end)
		if not ok then
			warn("[cases] body loop threw:", err)
			task.wait(1)
		end
		task.wait()
	end
end)

-- loops that never move you ---------------------------------------------------
local function every(seconds, isOn, name, fn)
	task.spawn(function()
		while running do
			if isOn() then
				local ok, err = pcall(fn)
				if not ok then
					warn("[cases] " .. name .. " threw:", err)
				end
			end
			task.wait(seconds)
		end
	end)
end

-- the power-up bubble: popped the way a click does, plus the bare rep for rolls with no bubble up
every(TAP_GAP, function()
	return tapOn and player:GetAttribute("Training") == true
end, "tap", function()
	local bubble, tr = get("TrainBonus"), controller("TrainController")
	if bubble and not bubble.Popped and tr then
		tr.TapBonus(bubble.Id)
	else
		Net:FireServer("Rep", true)
	end
end)

local lastPlace = 0
every(PLACE_EVERY, function()
	return placeOn
end, "place best", function()
	local low, n, slots, loose = plot()
	for _, e in ipairs(loose) do
		if n < slots or e.income > low then
			local before = tonumber(player:GetAttribute("Income")) or 0
			lastPlace = os.clock()
			ask("PlaceBest")
			task.wait(1)
			local now = tonumber(player:GetAttribute("Income")) or 0
			if now ~= before then
				print(("[cases] place best: $%s/s -> $%s/s"):format(short(before), short(now)))
			end
			return
		end
	end
end)

every(1, function()
	return sellOn and os.clock() - lastPlace > 1.5
end, "sell", function()
	local low, n, slots, loose = plot()
	table.sort(loose, function(a, b)
		return a.income < b.income
	end)
	for _, e in ipairs(loose) do
		if not (running and sellOn) or os.clock() - lastPlace < 1.5 then
			return
		end
		-- placing first: a loose squishy that beats the weakest placed one is PlaceBest's, not ours
		if sellable(e, low, n >= slots) then
			local okP, price = pcall(Squishy.sellPrice, e.item)
			local r = ask("Sell", e.uid)
			if r then
				stats.sold += 1
				stats.soldCash += okP and tonumber(price) or 0
				print(("[cases] sold %s %s ($%s/s, weakest placed $%s/s)"):format(rarityOf(e.item), tostring(e.item.k), short(e.income), short(low)))
			else
				warn("[cases] sell refused: " .. tostring(e.uid))
				task.wait(5)
				return
			end
			task.wait(SELL_GAP)
		end
	end
end)

local function nextBuys()
	local rows = {}
	local bar, crate, slots = get("Bar") or 1, get("Crate") or 1, get("Slots") or 10
	if barOn and GameConfig.Bars[bar + 1] then
		local b = GameConfig.Bars[bar + 1]
		table.insert(rows, { name = b.Name, cost = b.Price, call = { "BuyBar" } })
	end
	if caseOn and GameConfig.Crates[crate + 1] then
		local c = GameConfig.Crates[crate + 1]
		table.insert(rows, { name = c.Name, cost = c.Price, call = { "BuyCrate", crate + 1 } })
	end
	if plotOn then
		for _, u in ipairs(GameConfig.SlotUpgrades or {}) do
			if u.Slots > slots then
				table.insert(rows, { name = u.Slots .. " slots", cost = u.Price, call = { "ExpandPlot" } })
				break
			end
		end
	end
	table.sort(rows, function(a, b)
		return a.cost < b.cost
	end)
	return rows
end

local parkedBuy = {}
every(BUY_EVERY, function()
	return barOn or caseOn or plotOn
end, "buy", function()
	local cash = tonumber(player:GetAttribute("Money")) or 0
	local rows = nextBuys()
	pending.next = rows[1] and ("%s $%s"):format(rows[1].name, short(rows[1].cost)) or "all bought"
	for _, row in ipairs(rows) do
		if cash >= row.cost and os.clock() > (parkedBuy[row.name] or 0) then
			local r = ask(table.unpack(row.call))
			if r == true or (type(r) == "table" and r.ok) then
				print(("[cases] bought %s for $%s"):format(row.name, short(row.cost)))
				note("bought " .. row.name)
			else
				parkedBuy[row.name] = os.clock() + 30
				warn(("[cases] buy refused: %s ($%s, cash $%s)"):format(row.name, short(row.cost), short(cash)))
			end
			return
		end
	end
end)

local function claimAll()
	local function report(what, r)
		if r == true or (type(r) == "table" and r.ok) then
			print("[cases] claimed " .. what)
		end
	end
	report("index", ask("ClaimIndexAll"))
	if player:GetAttribute("FreeClaimed") == false then
		report("free gift", ask("ClaimFree"))
	end
	if (tonumber(player:GetAttribute("OfflineCash")) or 0) > 0 then
		report("offline cash", ask("OfflineClaim"))
	end
	local nextDaily = tonumber(player:GetAttribute("DailyNext"))
	if nextDaily and nextDaily <= os.time() then
		report("daily reward", ask("ClaimDaily"))
	end
	local okQ, quests = pcall(HttpService.JSONDecode, HttpService, player:GetAttribute("Quests") or "[]")
	if okQ and type(quests) == "table" then
		for i, q in ipairs(quests) do
			if not q.c and (q.p or 0) >= (q.n or math.huge) then
				report("quest " .. i .. " (" .. tostring(q.k) .. ")", ask("ClaimQuest", i))
			end
		end
	end
	report("season tiers", ask("ClaimTiers"))
end
every(CLAIM_EVERY, function()
	return claimOn
end, "claim", claimAll)

-- Santa: the event hands over the drop; a poll catches one that started before we listened
local santaRemote = ReplicatedStorage:FindFirstChild("_Net") and ReplicatedStorage._Net:FindFirstChild("SantaFly")
if santaRemote then
	table.insert(conns, santaRemote.OnClientEvent:Connect(function(d)
		if type(d) == "table" and type(d.id) == "number" and type(d.t0) == "number" then
			santaJob = d
			print("[cases] santa drop " .. d.id .. " (" .. tostring(d.count) .. " gifts)")
		end
	end))
end
every(SANTA_POLL, function()
	return santaOn and not santaJob
end, "santa", function()
	-- a list of live drops (the game's own controller loops over it)
	local list = ask("SantaState")
	for _, d in pairs(type(list) == "table" and list or {}) do
		if type(d) == "table" and type(d.id) == "number" and type(d.t0) == "number" then
			santaJob = d
			break
		end
	end
end)

-- watchdog: a parked body thread cannot report itself
task.spawn(function()
	local warned = 0
	while running do
		task.wait(5)
		if mark ~= "idle" and mark ~= "train" and os.clock() - markAt > STUCK_AFTER and os.clock() - warned > STUCK_AFTER then
			warned = os.clock()
			warn(("[cases] stuck %ds at: %s"):format(math.floor(os.clock() - markAt), mark))
		end
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Throw a Case for Dumplings", statusBar = true })
if not Window then
	running = false
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	return -- panel_obsidian.lua already said why
end

-- A Multi dropdown hands over a map; a config restore can hand over a list.
local function ticked(picked)
	local out = {}
	for k, v in pairs(picked or {}) do
		if type(k) == "number" then
			out[v] = true
		elseif v then
			out[k] = true
		end
	end
	return out
end
assert(ticked({ "a" }).a and ticked({ a = true }).a and not ticked({ a = false }).a)

local Tab = Window:AddTab("Main", "package")
local Farm = Tab:AddLeftGroupbox("Farm", "target")
Farm:AddToggle("Throw", {
	Text = "自动投掷",
	Tooltip = "在投掷线后一点点每约 2.6 秒完美投掷（服务器上限）。同时开启自动训练时轮流。",
	Default = false,
	Callback = function(state)
		throwOn = state
		print("[cases] auto throw " .. (state and "on" or "off") .. (state and "" or ("\n" .. debug.traceback("", 2))))
		phase, phaseThrows = "throw", 0
		stats.since, stats.throws = os.clock(), 0
		if not state then
			note("stopped")
		end
	end,
})
Farm:AddToggle("Train", {
	Text = "自动训练",
	Tooltip = "站在单杠上（训练会自动获得收益）。同时开启自动投掷时，二者轮流。",
	Default = false,
	Callback = function(state)
		trainOn = state
		if not state then
			task.spawn(leaveBar)
		end
	end,
})
Farm:AddToggle("Tap", {
	Text = "按力量提升气泡",
	Tooltip = "训练时即使关闭自动训练也会点 x1 - x3 气泡。",
	Default = true,
	Callback = function(state)
		tapOn = state
	end,
})
Farm:AddInput("ThrowsPerTurn", {
	Text = "每回合投掷",
	Default = tostring(THROWS_PER_TURN),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		THROWS_PER_TURN = math.max(1, math.floor(tonumber(text) or THROWS_PER_TURN))
	end,
})
Farm:AddInput("TrainSeconds", {
	Text = "每回合训练秒数",
	Default = tostring(TRAIN_SECONDS),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		TRAIN_SECONDS = math.max(1, tonumber(text) or TRAIN_SECONDS)
	end,
})
Farm:AddToggle("Lucky", {
	Text = "使用幸运投掷",
	Tooltip = "使用你已有的幸运投掷（x100 幸运）。从不购买。",
	Default = false,
	Callback = function(state)
		luckyOn = state
	end,
})
Farm:AddToggle("Toasts", {
	Text = "显示每次捕获",
	Tooltip = "游戏自带的提示，因为已跳过投掷动画。",
	Default = true,
	Callback = function(state)
		toastOn = state
	end,
})

local Pets = Tab:AddRightGroupbox("Squishies", "paw-print")
Pets:AddToggle("Place", {
	Text = "自动放置最佳",
	Tooltip = "背包软泥强于最弱已放置或有空槽时按游戏放置最佳。",
	Default = false,
	Callback = function(state)
		placeOn = state
	end,
})
Pets:AddToggle("Sell", {
	Text = "出售弱软泥",
	Tooltip = "仅当地块满时出售收益低于最弱已放置的未放置软泥。永久。",
	Default = false,
	Callback = function(state)
		sellOn = state
	end,
})
local rarities = {}
for name in pairs(GameConfig.Rarities) do
	table.insert(rarities, name)
end
table.sort(rarities, function(a, b)
	return GameConfig.Rarities[a].Order < GameConfig.Rarities[b].Order
end)
local keepDefault = {}
for _, name in ipairs(rarities) do
	if GameConfig.Rarities[name].Order >= 6 then -- Mythic and up start protected
		keepRarity[name] = true
		table.insert(keepDefault, name)
	end
end
Pets:AddDropdown("KeepRarities", {
	Text = "永不卖这些稀有度",
	Values = rarities,
	Default = keepDefault,
	Multi = true,
	Callback = function(picked)
		table.clear(keepRarity)
		for k in pairs(ticked(picked)) do
			keepRarity[k] = true
		end
	end,
})

-- Only the rare mutations start protected: Gold (13%) and the Frosty event mutation (every winter catch)
-- filled the 60-slot bag within minutes when every mutation was kept, and a full bag stops all throws.
local mutationNames, mutationIndex, keepMutDefault = {}, {}, {}
for i, m in ipairs(GameConfig.Mutations) do
	if m.Name and m.Name ~= "" then
		local label = ("%s x%s"):format(m.Name, tostring(m.Mult))
		mutationIndex[label] = i
		table.insert(mutationNames, label)
		if (m.Mult or 1) >= 10 then
			keepMutation[i] = true
			table.insert(keepMutDefault, label)
		end
	end
end
Pets:AddDropdown("KeepMutations", {
	Text = "永不卖这些突变",
	Values = mutationNames,
	Default = keepMutDefault,
	Multi = true,
	Callback = function(picked)
		table.clear(keepMutation)
		for label in pairs(ticked(picked)) do
			if mutationIndex[label] then
				keepMutation[mutationIndex[label]] = true
			end
		end
	end,
})

local Up = Tab:AddLeftGroupbox("Buy", "trending-up")
Up:AddToggle("Bars", {
	Text = "自动购买金条",
	Tooltip = "下一个单杠：每次更多力量。可在任意位置",
	Default = false,
	Callback = function(state)
		barOn = state
	end,
})
Up:AddToggle("Cases", {
	Text = "自动购买箱子",
	Tooltip = "下一个箱子：每次投掷更多幸运。可在任意位置",
	Default = false,
	Callback = function(state)
		caseOn = state
	end,
})
Up:AddToggle("Plot", {
	Text = "自动扩建地块",
	Tooltip = "已放置软泥的更多槽位。可在任意位置",
	Default = false,
	Callback = function(state)
		plotOn = state
	end,
})

local Free = Tab:AddRightGroupbox("Free stuff", "gift")
Free:AddToggle("Claim", {
	Text = "自动领取奖励",
	Tooltip = "图鉴、免费礼物、离线现金、每日奖励、已完成任务和赛季等级，每 30 秒。任意位置。",
	Default = false,
	Callback = function(state)
		claimOn = state
	end,
})
Free:AddToggle("Santa", {
	Text = "抓取圣诞礼物",
	Tooltip = "圣诞老人飞过时，传送到每个落地礼物并领取（现金、力量、有时幸运投掷）。",
	Default = false,
	Callback = function(state)
		santaOn = state
	end,
})

Free:AddToggle("Ice", {
	Text = "收集冰块",
	Tooltip = "暴风雪期间（每 30 分钟 5 分钟），把投掷瞄准你仍需要的冰冻区域并放置方块。在投掷和训练之前运行。保持自动出售开启，否则背包会满",
	Default = false,
	Callback = function(state)
		iceOn = state
	end,
})

Free:AddToggle("Index", {
	Text = "完成图鉴",
	Tooltip = "瞄准最可能钓到从未拥有饺子的位置，并领取每个新饺子。在投掷和训练之前运行直到范围内没有新的。保持自动出售开启，否则背包会满",
	Default = false,
	Callback = function(state)
		indexOn = state
	end,
})

local function iceNote()
	local hand, placed = ice()
	local e = CupidEvent.now()
	local have = CupidEvent.count(hand) + CupidEvent.count(placed)
	local when = "over"
	if e.active then
		when = ("BLIZZARD %d:%02d"):format(e.left // 60, e.left % 60)
	elseif e.nextIn < math.huge then
		when = ("next %d:%02d"):format(e.nextIn // 60, e.nextIn % 60)
	end
	return ("%d/%d, %s"):format(have, CupidEvent.Total, when)
end

-- Worked out here, not in the Heartbeat below: calling the game's own module there made every later
-- SetStatus fail silently, and the strip froze on its first text.
local iceText = "-"
every(0.5, function()
	return iceOn
end, "ice status", function()
	iceText = iceNote()
end)

local nowNote, nextNote, nextStrip = "idle", "-", 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	if pending.now then
		nowNote, pending.now = pending.now, nil
	end
	if pending.next then
		nextNote, pending.next = pending.next, nil
	end
	local t = os.clock()
	if t < nextStrip then
		return
	end
	nextStrip = t + 0.5
	local mins = math.max((t - stats.since) / 60, 1 / 60)
	pcall(Window.SetStatus, Window, {
		{ "Cash", "$" .. short(player:GetAttribute("Money")) },
		{ "Income", "$" .. short(player:GetAttribute("Income")) .. "/s" },
		{ "Power", short(player:GetAttribute("Power")) },
		{ "Throws", throwOn and ("%d (%.1f/min)"):format(stats.throws, stats.throws / mins) or "-" },
		{ "Last", stats.last },
		{ "Best", stats.best > 0 and ("%s $%s/s"):format(stats.bestName, short(stats.best)) or "-" },
		{ "Sold", stats.sold > 0 and ("%d, $%s"):format(stats.sold, short(stats.soldCash)) or "-" },
		{ "Gifts", stats.gifts > 0 and tostring(stats.gifts) or "-" },
		{ "Ice", iceOn and iceText or "-" },
		{ "Index", indexOn and indexNote or "-" },
		{ "Next buy", (barOn or caseOn or plotOn) and nextNote or "-" },
		{ "Now", nowNote },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

local VirtualUser = game:GetService("VirtualUser")
table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

-- last, so the autoload finds every control
Window:AddSettingsTab("CaseDumplings", {})

-- close ----------------------------------------------------------------------
local function stopAll()
	if not running then
		return
	end
	running = false
	iceOn, indexOn = false, false
	throwOn, trainOn, placeOn, sellOn, barOn, caseOn, plotOn, claimOn, santaOn = false, false, false, false, false, false, false, false, false
	task.spawn(leaveBar)
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().caseDumplingsStop = nil
end)

getgenv().caseDumplingsStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().caseDumplingsStop = nil
end
