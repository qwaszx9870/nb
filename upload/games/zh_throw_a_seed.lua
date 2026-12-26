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

--[[ Throw a Seed -- perfect throws, training, place best, sell, bars, garden, free stuff (129081220403721)

     THROW   : glides onto the launch strip and throws at the meter's exact peak, every time: PERFECT.
               Aim -> 0.75s -> Here -> Throw:InvokeServer(1). The server times the meter from its own Aim
               (0.5 - cos(t / 1.5 * 2pi) / 2, peak at 0.75s), ignores a second Aim while one is open, and
               clamps the meter at 1, so distance (and the zone, and the seed) only grows with Strength.
               One throw per server-timed gap: nil to anything sooner, no signal when it ends. At 8.02K
               studs (2026-11-24) the gap has two modes and nothing between: ready at ~6.4-7.2s on one
               throw in 6-7 (a counter, not the plant), 9.19-9.56s on the rest. An Aim sent before the
               server is ready is DROPPED; the first one after is kept. So: Aim at +7.25, Throw 0.75s
               later; on nil Aim again at +9.35, then every ~0.8s. Measured 9.82s a throw over 44, all
               perfect, against 10.16s for the old one-Aim-on-1.5s-peaks loop (7 in 29 slipped to 11.5s).
               Aims every 0.2s with their own Throws ran 9.53s but never perfect (a later pair's Throw lands
               off-peak on an earlier kept Aim). No paid skip exists. A Throw works without a Collect
               first; one Collect banks every open seed (proven 68 -> 70 plants).
               Collect(true) banks the seed and re-arms; Collect() banks it and sends you home.
               Between throws it parks just off the strip, because the game's own throw controller
               starts a throw (anchors you, shows the meter) whenever you stand on it; its abort() is
               called around every throw so the meter never sticks on screen.
     TRAIN   : the pull-up bar on your plot (its TrainPrompt; the server listens to the prompt, no remote).
               Pays in batches, ~+193 every 7s on the Iron Bar, and the first batch takes longer than a
               throw cooldown, so with THROW on as well it alternates blocks: N throws, then T seconds.
               A throw is refused while training, a prompt is refused mid-throw: StopTrain / Collect()
               first, always.
               The x2 bubble: the server sends Notify("XPOffer", { id, ttl = 3 }) about every 4s while you
               train; Request("XPBoost", { id }) claims it (the game's own button refuses under 0.15s).
               Measured over 35s each: +1.10B Strength unclaimed, +1.86B claimed (~1.7x).
     PLANTS  : Place Best and Sell Stored are the game's own buttons, from anywhere. Sell Stored never
               sells a placed plant, and the server itself keeps rare, mutated and pack plants.
     SHOP    : BuyBar (more Strength per rep) first; BuyCapacity only out of what the next bar leaves.
     FREE    : ClaimDaily when DailyReady, every playtime gift as it comes due, CollectOffline on start.

     Movement (zb moves 2026-11-23): hops kept to 40 studs (80 undone), glide held to 3000 studs/s.
     The strip is ~55 studs from the plot: one teleport, glide as the fallback.

     Probed and dead (do not re-probe):
       Throw from off the strip            nil (the server checks you stand on Map.Canyon.LaunchStrip)
       meter 3 instead of 1                clamped to 1 (distance unchanged)
       Throw sooner than the flight        nil at 2-6s, accepted at 7s (290 studs); 7s nil, 8s ok (1.7K)
       Aim again without Collect           nil at 3s and 5s
       Collect() (go home) early, then Aim nil at 4s -> 6s, accepted at 7.6s: the same floor
       a softer throw for a shorter flight zone 15 needs meter >= 0.94 (~6% shorter), and loses distance luck;
                                           client flight is log10(1 + d/60) * 2.2 + 1.5, so half the distance
                                           saves only ~0.7s
       a landing signal                    none: 12s of attributes and Notify after a throw, only ThrowT0/Throws
       Throw while training                nil
       a short train window per cooldown   pays nothing: the first rep batch lands after ~7s+
       SetSkipCine                         client-only cinematic, no effect on the server's gap
       Cutscenes SHORT in settings         = SetSkipCine true; 2026-11-24, 6 throws at 8.02K studs with a
                                           Throw on every peak from 2.5s: nil up to 7s, accepted at 8.5-11.5s
       an off-peak Throw to skip the wait  PerfectBand 0.08 = +-0.14s around a peak; perfect is x2 size, x1.1
       Throw spam at 10Hz from +6.5s       one Aim, dropped (sent before ready): nothing until the 25s retry,
                                           a flat 26.6s gap; not a penalty
       a burst after a minute idle         none: the 1-short-in-6/7 pattern holds from the first throw
       synthetic tap / InputBegan call     the game's input never sees it; executor hooks do not see the
                                           game's own remote calls either (irrelevant once replayed)
     Not wired: fuse (removed on request; Request("Fuse", { ids = {a, b, c} }), never run live),
     rebirth (only RebirthCost is in the client, no call; unlocks at zone 10), codes (none in the
     client), Robux passes and products (LuckyThrow, TrainingBoost, packs), Harvest / Big Tom events.

     RightControl opens / closes the panel (so does the Zegion logo). Stop: getgenv().throwSeedStop() ]]

-- config ---------------------------------------------------------------------
local REPLY_WAIT = 6 -- an InvokeServer that has not answered in this long is given up on
local TP_SETTLE = 0.15 -- after a teleport, wait this long before judging it (x the try number)
local TP_TRIES = 3 -- straight teleports before falling back to a glide
local TP_TOL = 6 -- studs: arrived
local GLIDE_SPEED = 600 -- studs/s for the fallback glide (3000 held in zb moves); lower it if glides get pulled back
local PEAK = 0.75 -- seconds from Aim to the meter's peak (period 1.5s): a Throw this long after its Aim is PERFECT
local METER_PERIOD = 1.5
-- The server drops an Aim that arrives before it is ready for the next throw, and keeps the first one after; a Throw
-- PEAK after that Aim is accepted and perfect. So: Aim, PEAK, Throw, and on nil a fresh Aim (2026-11-24, 8.02K studs,
-- 50+ throws all perfect). Ready points, from the last accepted Throw: ~6.4-7.2s on about one throw in 6-7, 9.19-9.56s
-- on the rest; nothing in between, so the second Aim jumps straight to AIM_LONG.
local AIM_SHORT = 7.25 -- first Aim; lower it toward 6.5 if short throws keep landing on the first try
local AIM_LONG = 9.35 -- second Aim; raise it toward 9.6 if long throws need a third try, lower it if they never do
local RETRY_AIM = 0.05 -- after a refused Throw, the next Aim goes this long after the reply
local MAX_TRIES = 12 -- no throw accepted after this many Aims: Collect() and start over
local TRAIN_STOP_WAIT = 1.5 -- after StopTrain, wait this long for Training to clear
local PROMPT_TRIES = 6 -- TrainPrompt presses before giving up on this block
local XP_CLAIM_DELAY = 0.3 -- after an x2 offer shows, claim it this much later (ttl is 3s; under 0.15 the game refuses its own tap)
local PLANTS_EVERY = 2 -- seconds between plant passes (place / sell)
local SHOP_EVERY = 1.5
local SHOP_BACKOFF = 10 -- a purchase the server refused is not retried for this long
local BAR_RESERVE = 0.5 -- garden slots only from money above this share of the next bar's price
local CLAIM_EVERY = 10
local WATCHDOG = 30 -- a loop that has not moved its breadcrumb in this long is reported

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().throwSeedStop then
	getgenv().throwSeedStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[throwseed]", ...)
end

-- The strip is drained from a Heartbeat: a loop thread that writes to the window throws
-- "lacking capability Plugin" after its first task.wait.
local pending, lastSaid = nil, nil
local function say(msg, quiet)
	pending = msg
	if not quiet and msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

local firsts = {}
local function first(name, ...) -- one console line the first time an unproven branch runs
	if not firsts[name] then
		firsts[name] = true
		log("first " .. name, ...)
	end
end

local marks = {}
local function step(loop, what)
	marks[loop] = { what, os.clock() }
end

-- game -----------------------------------------------------------------------
local Remotes = ReplicatedStorage:WaitForChild("Remotes", 15)
local okMods, B, S = pcall(function()
	return require(ReplicatedStorage.Balance), require(player:WaitForChild("PlayerScripts"):WaitForChild("ClientState", 15))
end)
if not Remotes or not okMods or type(S) ~= "table" or type(S.Request) ~= "function" then
	warn("[throwseed] the game's modules did not load:", B)
	return
end
local R = setmetatable({}, {
	__index = function(t, name)
		local r = Remotes:WaitForChild(name, 10)
		rawset(t, name, r)
		return r
	end,
})

-- InvokeServer has no timeout; a handler that never answers would park the loop forever.
local function invoke(remote, timeout, ...)
	local args = table.pack(...)
	local done, res = false, nil
	task.spawn(function()
		local okCall, r = pcall(remote.InvokeServer, remote, table.unpack(args, 1, args.n))
		res = okCall and r or nil
		done = true
	end)
	local dl = os.clock() + (timeout or REPLY_WAIT)
	while not done and os.clock() < dl do
		task.wait()
	end
	return res
end

-- The game's own Request (Remotes.Request "Cmd", args) with the same timeout; returns ok, message.
local function request(cmd, args)
	local done, ok, msg = false, false, nil
	task.spawn(function()
		local okCall, a, b = pcall(S.Request, cmd, args)
		ok, msg = okCall and a or false, okCall and b or a
		done = true
	end)
	local dl = os.clock() + REPLY_WAIT
	while not done and os.clock() < dl do
		task.wait()
	end
	return ok, done and msg or "no answer"
end

local function meter(t)
	return 0.5 - math.cos(t / METER_PERIOD * math.pi * 2) * 0.5
end
assert(meter(PEAK) > 0.999 and meter(PEAK + METER_PERIOD * 2) > 0.999 and meter(PEAK - 0.3) < 0.7, "meter peaks")

-- The game's throw controller, found once: abort() is client-only (hides the meter, unanchors, resets the
-- camera, idles the controller with a 1.5s grace before it would start another throw on the strip).
local gameAbort
pcall(function()
	for _, f in ipairs(getgc(false)) do
		if type(f) == "function" and islclosure(f) then
			local okI, src, name = pcall(debug.info, f, "sn")
			if okI and name == "abort" and type(src) == "string" and src:find("ThrowClient") then
				gameAbort = f
				break
			end
		end
	end
end)
if not gameAbort then
	warn("[throwseed] the game's throw abort() was not found: the meter may stay on screen (a respawn clears it)")
end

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
assert(fmt(25000) == "25K" and fmt(1.19e9) == "1.19B" and fmt(100) == "100", "fmt")

local function attr(name)
	return player:GetAttribute(name)
end
local function money()
	return tonumber(attr("Money")) or 0
end
local function root()
	local ch = player.Character
	return ch and ch:FindFirstChild("HumanoidRootPart")
end
local function training()
	local ch = player.Character
	return ch ~= nil and ch:GetAttribute("Training") == true
end

local function freeClient()
	if gameAbort then
		pcall(gameAbort)
	end
	local r = root()
	if r then
		r.Anchored = false
	end
end

-- world-fixed spots, read once (re-read when a part goes missing)
local spots = {}
local function spot(name)
	if spots[name] then
		return spots[name]
	end
	local p
	if name == "strip" or name == "park" then
		local s = workspace.Map.Canyon.LaunchStrip
		-- park: just past the strip's home-side edge, where the game's controller does not start a throw
		p = s.Position + Vector3.new(0, 3, name == "park" and (s.Size.Z / 2 + 6) or 0)
	else
		local plot = workspace.Map.Plots:FindFirstChild(tostring(attr("Plot")))
		local ts = plot and plot:FindFirstChild("BarStation") and plot.BarStation:FindFirstChild("TrainSpot", true)
		p = ts and ((ts:IsA("Attachment") and ts.WorldPosition or ts.Position) + Vector3.new(0, 1, 0))
	end
	spots[name] = p
	return p
end
local function trainPrompt()
	local plot = workspace.Map.Plots:FindFirstChild(tostring(attr("Plot")))
	return plot and plot:FindFirstChild("TrainPrompt", true)
end

local stats = { throws = 0, refused = 0, gapSum = 0, gapN = 0, sold = 0, soldFor = 0, placed = 0, bought = 0, gifts = 0, boosts = 0 }
local best = { income = 0, text = "-" }

-- movement -------------------------------------------------------------------
local function glide(pos)
	local r = root()
	if not r then
		return false
	end
	local from = r.Position
	local dur = (pos - from).Magnitude / GLIDE_SPEED
	local t0 = os.clock()
	while true do
		local a = math.min((os.clock() - t0) / math.max(dur, 0.01), 1)
		r = root()
		if not r then
			return false
		end
		r.AssemblyLinearVelocity = Vector3.zero
		r.CFrame = CFrame.new(from:Lerp(pos, a))
		if a >= 1 then
			break
		end
		RunService.Heartbeat:Wait()
	end
	task.wait(TP_SETTLE)
	r = root()
	return r ~= nil and (r.Position - pos).Magnitude < TP_TOL
end

local function tp(pos)
	if not pos then
		return false
	end
	for i = 1, TP_TRIES do
		local r = root()
		if not r then
			return false
		end
		if (r.Position - pos).Magnitude < TP_TOL then
			return true
		end
		r.Anchored = false
		r.AssemblyLinearVelocity = Vector3.zero
		r.CFrame = CFrame.new(pos)
		task.wait(TP_SETTLE * i)
		r = root()
		if r and (r.Position - pos).Magnitude < TP_TOL then
			return true
		end
	end
	first("glide fallback", "a straight teleport was undone 3 times")
	return glide(pos)
end

-- throw ----------------------------------------------------------------------
local lastThrow = -1e9

local function stopTraining()
	if not training() then
		return
	end
	request("StopTrain")
	local w = os.clock()
	while training() and os.clock() - w < TRAIN_STOP_WAIT do
		task.wait(0.05)
	end
end

local function throwOnce(alive)
	stopTraining()
	-- the Aim goes on the schedule, not after the teleport: the strip hop lands 0.4s ahead so it can't drift it
	local aimAt = math.max(os.clock() + 0.4, lastThrow + AIM_SHORT)
	local wait = aimAt - 0.4 - os.clock()
	if wait > 0 then
		step("farm", "cooldown")
		if not tp(spot("park")) then
			say("park: the teleport did not hold")
		end
		local dl = os.clock() + wait
		while alive() and os.clock() < dl do
			task.wait(0.1)
		end
		if not alive() then
			return false
		end
	end
	step("farm", "to strip")
	freeClient() -- 1.5s grace: the game's controller does not start its own throw under ours
	if not tp(spot("strip")) then
		say("strip: the teleport did not hold")
		task.wait(1)
		return false
	end
	-- Aims before the server is ready are dropped, so each try is a fresh Aim with its own Throw PEAK later
	step("farm", "throw")
	local r, wonAt, tries = nil, nil, 0
	local function untilT(t)
		while os.clock() < t do
			task.wait()
		end
	end
	while alive() and not r and tries < MAX_TRIES do
		untilT(aimAt)
		freeClient() -- 1.5s grace: the game's controller does not start its own throw under ours
		local aimed = os.clock()
		R.Aim:FireServer()
		tries += 1
		untilT(aimed + PEAK)
		R.Here:FireServer()
		local sent = os.clock()
		local res = invoke(R.Throw, REPLY_WAIT, 1)
		if type(res) == "table" then
			r, wonAt = res, sent
		else
			aimAt = math.max(os.clock() + RETRY_AIM, tries == 1 and lastThrow + AIM_LONG or 0)
		end
	end
	freeClient()
	if not r then
		if alive() then
			stats.refused += 1
			say(("no throw accepted on %d Aims: Collect() and start over"):format(MAX_TRIES))
		end
		R.Collect:FireServer()
		task.wait(1.5)
		return false
	end
	if not r.perfect then
		first("not perfect", ("meter %s on try %d"):format(tostring(r.meter), tries))
	end
	R.Collect:FireServer(true) -- banks it now (Place Best and Sell see it), stays armed; proven harmless mid-flight
	local gap = wonAt - lastThrow
	if lastThrow > 0 and gap < AIM_LONG + 5 then -- back-to-back only, not across training
		stats.gapSum += gap
		stats.gapN += 1
	end
	lastThrow = wonAt
	stats.throws += 1
	if (r.income or 0) > best.income then
		best.income, best.text = r.income, ("%s %s/s"):format(tostring(r.plant), fmt(r.income))
	end
	say(
		("throw %d (%s, try %d): %s%s%s %s/s, zone %s, %s studs"):format(
			stats.throws,
			gap < 60 and ("%.2fs"):format(gap) or "first",
			tries,
			r.perfect and "" or "(not perfect) ",
			(r.mutation or 1) ~= 1 and ("mut " .. tostring(r.mutation) .. " ") or "",
			tostring(r.plant),
			fmt(r.income),
			tostring(r.zone),
			fmt(r.distance)
		)
	)
	tp(spot("park"))
	return true
end

-- train ----------------------------------------------------------------------
local function startTraining()
	local prompt = trainPrompt()
	if not prompt then
		say("train: no TrainPrompt on your plot")
		return false
	end
	for _ = 1, PROMPT_TRIES do
		fireproximityprompt(prompt)
		local w = os.clock()
		while not training() and os.clock() - w < 0.6 do
			task.wait(0.05)
		end
		if training() then
			return true
		end
	end
	return false
end

-- secs = nil: train until the farm stops or wants to throw again
local function trainFor(secs, alive)
	if training() then
		step("farm", "training")
	else
		if lastThrow > 0 then
			-- Collect() leaves throw mode (the prompt is refused in it) and sends you home; let that land first
			R.Collect:FireServer()
			task.wait(0.4)
		end
		freeClient()
		step("farm", "to bar")
		if not tp(spot("bar")) then
			say("bar: the teleport did not hold")
			task.wait(1)
			return
		end
		step("farm", "prompt")
		if not startTraining() then
			say("train: the prompt did not start a session")
			task.wait(2)
			return
		end
	end
	local s0 = tonumber(attr("Strength")) or 0
	say(("training%s (Strength %s)"):format(secs and (" " .. secs .. "s") or "", fmt(s0)))
	local dl = secs and os.clock() + secs
	while alive() and (not dl or os.clock() < dl) do
		step("farm", "training")
		if not training() then
			freeClient()
			tp(spot("bar"))
			startTraining()
		end
		task.wait(0.5)
	end
	if secs then
		stopTraining()
		say(("trained %ds: +%s Strength"):format(secs, fmt((tonumber(attr("Strength")) or 0) - s0)))
	end
end

-- plants ---------------------------------------------------------------------
local function incomeOf(p)
	local okI, v = pcall(B.Income, tonumber(p.rarity) or 1, p.size, p.mutation, 1, p.plant)
	return okI and tonumber(v) or tonumber(p.income) or 0
end

local function isFodder(p) -- what Sell Stored would sell anyway
	if p.placed or (tonumber(p.rarity) or 99) > (B.AutoSellMaxTier or 9) or (p.mutation or 1) ~= 1 then
		return false
	end
	if type(B.PackPlant) == "table" and B.PackPlant[p.plant] then
		return false
	end
	return not (type(B.HarvestKeep) == "function" and B.HarvestKeep(p))
end

local function garden()
	local placed, free, weakest = 0, {}, math.huge
	for _, p in ipairs(S.plants or {}) do
		if p.placed then
			placed += 1
			weakest = math.min(weakest, incomeOf(p))
		else
			free[#free + 1] = p
		end
	end
	return placed, free, weakest
end

local plantWant = { place = false, sell = false }
local placeNoop = nil -- plant-list signature at which Place Best last changed nothing

local function placePass()
	local placed, free, weakest = garden()
	if #free == 0 then
		return
	end
	local cap = tonumber(attr("Capacity")) or 0
	local top = 0
	for _, p in ipairs(free) do
		top = math.max(top, incomeOf(p))
	end
	if placed >= cap and top <= weakest then
		return
	end
	-- the game ranks plants its own way: a press that changed nothing is not repeated until the plants change
	local sig = #(S.plants or {}) .. "|" .. placed .. "|" .. cap
	if sig == placeNoop then
		return
	end
	local before = tonumber(attr("Income")) or 0
	local ok, msg = request("PlaceBest")
	if ok then
		stats.placed += 1
		task.wait(0.5)
		local after = tonumber(attr("Income")) or 0
		local changed = math.abs(after - before) > math.max(before, 1) * 0.001 -- Income drifts on its own
		placeNoop = not changed and sig or nil
		if changed then
			say(("place best: %s/s -> %s/s (%s)"):format(fmt(before), fmt(after), tostring(msg)))
		end
	end
end

local function sellPass()
	local _, free = garden()
	local any = false
	for _, p in ipairs(free) do
		if isFodder(p) then
			any = true
			break
		end
	end
	if not any then
		return
	end
	local m0 = money()
	local ok, msg = request("SellStored")
	if ok then
		stats.sold += 1
		stats.soldFor += math.max(0, money() - m0)
		say(tostring(msg))
	end
end

-- loops ----------------------------------------------------------------------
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
		local function alive()
			return L.on and L.gen == mine
		end
		task.spawn(function()
			while alive() do
				step(name, "pass")
				local okPass, err = pcall(pass, alive)
				if not okPass then
					warn("[throwseed]", name, "pass threw:", err)
					task.wait(1)
				end
				task.wait(every)
			end
		end)
	end
	loops[name] = L
	return L
end

-- the farm owns the character: throwing and training
local farmWant = { throw = false, train = false }
local throwsPerCycle, trainSecs = 6, 45
local cycleThrows = 0
local farm = makeLoop("farm", 0, function(alive)
	if farmWant.throw and (not farmWant.train or cycleThrows < throwsPerCycle) then
		if throwOnce(alive) then
			cycleThrows += 1
		end
	elseif farmWant.train then
		trainFor(farmWant.throw and trainSecs or nil, alive)
		cycleThrows = 0
	else
		task.wait(0.5)
	end
end)

local function setFarm()
	local on = farmWant.throw or farmWant.train
	if on ~= farm.on then
		farm.set(on)
	end
	if not on then
		task.spawn(function()
			stopTraining()
			freeClient()
		end)
		say("idle")
	end
end

local plants = makeLoop("plants", PLANTS_EVERY, function()
	-- order matters: place the best, then sell what is left
	if plantWant.place then
		placePass()
	end
	if plantWant.sell then
		sellPass()
	end
end)
local function setPlants()
	local any = plantWant.place or plantWant.sell
	if any ~= plants.on then
		plants.set(any)
	end
end

local shopWant = { bar = false, cap = false }
local backoff = {}
local function nextBar()
	local bar = tonumber(attr("Bar")) or 1
	local maxBar = type(B.BarMax) == "function" and B.BarMax() or #B.Bars
	return bar < maxBar and B.Bars[bar + 1] or nil
end
local shop = makeLoop("shop", SHOP_EVERY, function()
	local cash = money()
	local nb = nextBar()
	if shopWant.bar and nb and nb.price <= cash and os.clock() >= (backoff.bar or 0) then
		local ok, msg = request("BuyBar")
		if ok then
			stats.bought += 1
			say(("bought %s for %s (%s/rep)"):format(nb.name, fmt(nb.price), fmt(nb.power)))
		else
			backoff.bar = os.clock() + SHOP_BACKOFF
			first("bar refused", tostring(msg))
		end
		return -- one purchase a pass; the next pass re-reads cash
	end
	local capNow = tonumber(attr("Capacity")) or 0
	if shopWant.cap and capNow < (B.CapacityMax or 30) and os.clock() >= (backoff.cap or 0) then
		local cost = B.CapacityCost(capNow)
		local reserve = (shopWant.bar and nb) and nb.price * BAR_RESERVE or 0
		if cost and cash - cost >= reserve then
			local ok, msg = request("BuyCapacity")
			if ok then
				stats.bought += 1
				say(("garden slot %d for %s"):format(capNow + 1, fmt(cost)))
			else
				backoff.cap = os.clock() + SHOP_BACKOFF
				first("capacity refused", tostring(msg))
			end
		end
	end
end)
local function setShop()
	local any = shopWant.bar or shopWant.cap
	if any ~= shop.on then
		shop.set(any)
	end
end

local offlineDone = false
local claims = makeLoop("claims", CLAIM_EVERY, function()
	if not offlineDone then
		offlineDone = true
		local ok = request("CollectOffline")
		if ok then
			say("offline earnings collected")
		end
	end
	if attr("DailyReady") == true and os.clock() >= (backoff.daily or 0) then
		local m0 = money()
		local ok, msg = request("ClaimDaily")
		if ok then
			say(("daily reward claimed (+%s)"):format(fmt(money() - m0)))
		else
			backoff.daily = os.clock() + 60
			first("daily refused", tostring(msg))
		end
	end
	local claimed = {}
	for d in tostring(attr("GiftsClaimed") or ""):gmatch("%d+") do
		claimed[tonumber(d)] = true
	end
	local start = tonumber(attr("SessionStart"))
	local played = start and workspace:GetServerTimeNow() - start or 0
	for i, g in ipairs(B.Gifts or {}) do
		if not claimed[i] and played >= g.at + 1 and os.clock() >= (backoff["gift" .. i] or 0) then
			local ok, msg = request("ClaimGift", { i = i })
			if ok then
				stats.gifts += 1
				say(("playtime gift %d claimed"):format(i))
			else
				backoff["gift" .. i] = os.clock() + 30
				first("gift refused", i, tostring(msg))
			end
		end
	end
end)

-- watchdog -------------------------------------------------------------------
local watching = true
task.spawn(function()
	while watching do
		task.wait(5)
		for name, m in pairs(marks) do
			if loops[name] and loops[name].on and m[1] ~= "training" and os.clock() - m[2] > WATCHDOG then
				warn(("[throwseed] %s stuck %ds at: %s"):format(name, os.clock() - m[2], m[1]))
				m[2] = os.clock()
			end
		end
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Throw a Seed", statusBar = true })
if not Window then
	watching = false
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "sprout")
local Farm = Tab:AddLeftGroupbox("Throw and train", "target")
local Plants = Tab:AddLeftGroupbox("Plants", "sprout")
local Shop = Tab:AddRightGroupbox("Shop", "shopping-cart")
local Free = Tab:AddRightGroupbox("Free stuff", "gift")

local function guarded(fn)
	return function(state)
		local okCb, err = pcall(fn, state)
		if not okCb then
			warn("[throwseed] toggle failed:", err)
		end
	end
end

Farm:AddToggle("Throw", {
	Text = "自动投掷（完美）",
	Tooltip = "滑到发射台并在计量精确峰值投掷：每次完美，8K stud 下约每 9.8 秒一次（服务器上限）",
	Default = false,
	Callback = guarded(function(state)
		farmWant.throw = state
		setFarm()
	end),
})
Farm:AddToggle("Train", {
	Text = "自动训练",
	Tooltip = "在地块杠上做引体向上。同时开启自动投掷时轮流：先下方投掷，再下方训练秒数",
	Default = false,
	Callback = guarded(function(state)
		farmWant.train = state
		setFarm()
	end),
})
Farm:AddInput("ThrowsPerCycle", {
	Text = "投掷后训练",
	Default = tostring(throwsPerCycle),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		throwsPerCycle = math.max(1, math.floor(tonumber(text) or throwsPerCycle))
	end,
})
Farm:AddInput("TrainSecs", {
	Text = "训练秒数",
	Default = tostring(trainSecs),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		trainSecs = math.max(10, math.floor(tonumber(text) or trainSecs))
	end,
})

local function plantToggle(idx, key, text, tip)
	Plants:AddToggle(idx, {
		Text = text,
		Tooltip = tip,
		Default = false,
		Callback = guarded(function(state)
			plantWant[key] = state
			setPlants()
		end),
	})
end
plantToggle("Place", "place", "Auto Place Best", "The game's Place Best, from anywhere, whenever a stored plant beats your weakest placed one or a slot is free")
plantToggle("Sell", "sell", "Auto Sell Stored", "The game's Sell Stored, from anywhere. Never sells placed plants; the game keeps rare, mutated and pack plants itself")

Shop:AddToggle("Bars", {
	Text = "自动购买金条",
	Tooltip = "可支付时立刻购买下一级单杠：每次更多力量",
	Default = false,
	Callback = guarded(function(state)
		shopWant.bar = state
		setShop()
	end),
})
Shop:AddToggle("Capacity", {
	Text = "自动购买花园槽位",
	Tooltip = "只购买容量，且仅使用下一根杠铃价格一半之后剩余的钱（最多 30 槽）",
	Default = false,
	Callback = guarded(function(state)
		shopWant.cap = state
		setShop()
	end),
})

Free:AddToggle("Claims", {
	Text = "自动领取每日/礼物/离线",
	Tooltip = "每日奖励就绪时、每个时长礼物到期时、离线收益一次",
	Default = false,
	Callback = guarded(claims.set),
})

local conns = {}
-- the x2 bubble during training: claim every offer the server sends while Auto Train has you on the bar
table.insert(
	conns,
	R.Notify.OnClientEvent:Connect(function(kind, data)
		if kind ~= "XPOffer" or type(data) ~= "table" or not farmWant.train or not training() then
			return
		end
		task.delay(XP_CLAIM_DELAY, function()
			local ok, msg = request("XPBoost", { id = data.id })
			if ok then
				stats.boosts += 1
			else
				first("x2 refused", tostring(msg))
			end
		end)
	end)
)
local note, nextStrip = "idle", 0
table.insert(
	conns,
	RunService.Heartbeat:Connect(function()
		if pending then
			note, pending = pending, nil
		end
		local now = os.clock()
		if now < nextStrip then
			return
		end
		nextStrip = now + 0.5
		local str = tonumber(attr("Strength")) or 0
		local okZ, reach = pcall(B.ZoneReach, str)
		local nextZ = okZ and B.ZoneStrength and B.ZoneStrength[(reach or 0) + 1]
		pcall(Window.SetStatus, Window, {
			{ "Cash", fmt(money()) .. " (" .. fmt(attr("Income")) .. "/s)" },
			{ "Strength", fmt(str) .. (nextZ and (" / " .. fmt(nextZ)) or "") },
			{ "Zone", okZ and tostring(reach) or "-" },
			{ "Bar", tostring(attr("Bar")) },
			{ "x2", tostring(stats.boosts) },
			{ "Throws", stats.throws .. (stats.gapN > 0 and (" (%.1fs each)"):format(stats.gapSum / stats.gapN) or "") },
			{ "Best", best.text },
			{ "Sold", fmt(stats.soldFor) },
			{ "Now", note },
		})
	end)
)

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("ThrowASeed", {})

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
	farmWant.throw, farmWant.train = false, false
	plantWant.place, plantWant.sell = false, false
	shopWant.bar, shopWant.cap = false, false
	for _, L in pairs(loops) do
		L.set(false)
	end
	pcall(stopTraining)
	pcall(freeClient)
	watching = false
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().throwSeedStop = nil
end)

getgenv().throwSeedStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().throwSeedStop = nil
end
