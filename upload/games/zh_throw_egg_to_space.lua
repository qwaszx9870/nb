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

--[[ Throw Egg to Space -- perfect throws, curl training, equip best, index, auto buy, sell (128516664027669)

     THROW   : Act("start", CFrame) then Act("throw", { t, lucky = false, frame }) exactly Config.meterHalf()
               (1.086s) later: PERFECT (rating 1) every time. The server times the meter itself from the two
               arrivals: a throw 0.05s after start, with t = meterHalf, came back rating 4 / BAD at a quarter of
               the height. The pet is in the save (data.Bag, already hatched) 0.3s after the throw; the server then
               keeps Tossing set for the flight and reveal (~12-14s, ~20s on a new mutated species) and refuses
               ("Fx end") a start before it clears. Works from wherever you stand (on the ground), no movement.
               No game camera, meter or reveal runs: the game's own Toss controller never sees our run.
     TRAIN   : Act("bench", true) from anywhere: the server moves you onto your curl bar and reps by itself
               (2.0 kg/s at Steel Bar, 2026-11-30). The x2 bubble is the player attribute CurlBubble (an id);
               curlBoost(id) claims it, 1.5s of x2 every 4-6s, +15% measured. Strength (kg) sets the perfect
               height, and height picks the egg (Config.eggIndexForHeight): the tier steps at each zone.
               A throw and the bench share the body: bench is refused while Tossing, a start while Benching,
               so with both on it alternates blocks (N throws, then T seconds).
     SMART   : with Throw and Train on, trains until Config.tossHeight(data, 1) (the game's perfect height)
               reaches the next egg tier, throws N there, trains again. The ~15s run can't be skipped
               (probed and dead below) and Strength grew x1.5 per 5s on the bar (Strength 4e14, 2026-11-30), so a
               throw inside a tier you already threw at is mostly lost training. tossHeight is the level's
               start, so it reads low (predicted 1Dc, thrown 2.59Dc): a tier is thrown a little late, never early.
               2026-11-30 run: 2 throws at Void, ~40s training, 2 at Glitch (both new species), all perfect.
     PETS    : equipBest (the game's button, from anywhere) whenever the bag changed. SELL sells what equipBest
               left in the bag (sellMany { ids }), only once every pen slot is full and never a favourite.
               indexClaim "all" whenever a species is in Index but not in IndexPaid: Strength and cash per
               species (+32 kg, 2.4M for two). The game itself already collects pen cash every 1s (collectAll).
     BUY     : one cash buy per pass, the cheapest affordable among those on: the next curl bar
               (upgrade "Bench", x3-x10 Strength per rep each), the best trail you can afford above your
               current one (trail { id }, a Strength multiplier, equips itself), +1 pen slot (unlock, priced
               Config.slotCost(Slots + 1); up to Config.SLOTS).
     FREE    : daily, offline "claim", advent, and the group gift (gift true, once) every CLAIM_EVERY.

     Movement: none. Every action is a remote from where you stand; the server moves you to the bar itself.

     Probed and dead (do not re-probe):
       throw sooner than meterHalf after start   rating 4 (BAD), the server's clock decides the meter
       a second start while Tossing             Fx "end"; cancel after the toss does not end the run either
       reset the character mid-run               the run survives the respawn (Tossing stays set)
       bench during a run                        Benching never set (refused)
       a start while on the bar                  Fx "end refused"
       a lower throw power for a shorter flight  flight is 5-9s of the ~15s; capping saves ~1s and risks the tier
       upgrade Size / Boost / Luck / Grip       silently ignored: the game hides its own Upgrades button
                                                 (upgradesButton.Visible = false); only upgrade "Bench" works
       rebirth                                   Config.REBIRTHS = false
     Not wired (Robux): Triple Toss (the DoubleLuck pass), Lucky / Super Toss, Strength tiers (StrengthBoost),
       BenchRobux, trail { robux = true }, Grow All, hatch Skip, offline x10, Mecha / Frost eggs.
     Not wired (not needed): hatch (thrown pets come hatched; no egg item seen), collectAll (the game does it),
       power (the "lands in" slider only lowers a throw), codes (none known), fuse, gifting, trading.
     Checklist remotes: wired Act("curlBoost"), Act("equipBest"), Act("indexClaim"), Act("sellMany"),
       Act("unlock"), Act("upgrade") (Bench only, see above). Act("equip") / Act("unequip") / Act("sell") are the
       one-pet forms equipBest and sellMany cover. Act("hatch") / Act("hatched"): no egg items. Act("rebirth"):
       disabled. Act("fuse"): not asked. Act("giftBuy"), Act("mechaHatch"), Act("adBoost"): Robux or an ad.
       Act("Level ") / Act("Upgraded to "): toast text the recon read as commands, not remotes.

     RightControl opens / closes the panel (so does the Zegion logo). Stop: getgenv().throwEggStop() ]]

-- config ---------------------------------------------------------------------
local FRAME = 1 / 60 -- the frame time the throw reports; the server's "frame perfect" window is frame * 0.6, at least 0.01s
local TOSS_WAIT = 4 -- no Fx "toss" this long after the throw: count it as lost
local RUN_WAIT = 30 -- the longest a run (Tossing) is waited on before the farm goes on anyway
local BENCH_WAIT = 3 -- after bench true / false, wait this long for Benching to change
local AFTER_BENCH = 0.4 -- after leaving the bar, before the next start (the server stands you back up)
local BUBBLE_DELAY = 0.2 -- claim an x2 bubble this long after it appears
local PETS_EVERY = 2
local EQUIP_GAP = 5 -- the game's own Equip Best button waits 5s between presses
local SETTLE = 1.5 -- after equipBest, before the bag is judged (the save is re-sent, not edited)
local INDEX_EVERY = 15
local SHOP_EVERY = 2
local SHOP_BACKOFF = 15 -- a buy the save did not reflect is not retried for this long
local CLAIM_EVERY = 300
local WATCHDOG = 45 -- a loop whose breadcrumb has not moved in this long is reported

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().throwEggStop then
	getgenv().throwEggStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[throwegg]", ...)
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
local Shared = ReplicatedStorage:WaitForChild("Shared", 15)
local TossClient = player:WaitForChild("PlayerScripts"):WaitForChild("TossClient", 15)
if not (Remotes and Shared and TossClient) then
	warn("[throwegg] Remotes / Shared / TossClient not found: not Throw Egg to Space, or the game changed")
	return
end
local Act, Fx = Remotes:WaitForChild("Act", 10), Remotes:WaitForChild("Fx", 10)
local C = require(Shared.Config)
local Trails = require(Shared.Trails)
local State = require(TossClient:WaitForChild("State"))
local Fmt = require(Shared.Fmt)
local okHud, Hud = pcall(require, TossClient:WaitForChild("Hud", 5))

local HALF = C.meterHalf()
local MAX_SLOTS = tonumber(C.SLOTS) or 26

local function fmt(n)
	local ok, s = pcall(Fmt.cash, n or 0)
	return ok and tostring(s) or tostring(math.floor(n or 0))
end
local function short(n)
	local ok, s = pcall(Fmt.n, n or 0)
	return ok and tostring(s) or tostring(math.floor(n or 0))
end

-- State.data is replaced on every Data push, never edited: read it fresh, never keep a copy
local function data()
	return State.data
end
local function tossing()
	return player:GetAttribute("Tossing") == true
end
local function benching()
	return player:GetAttribute("Benching") == true
end
local function root()
	local ch = player.Character
	return ch and ch:FindFirstChild("HumanoidRootPart")
end
local function waitUntil(pred, secs)
	local t0 = os.clock()
	while not pred() and os.clock() - t0 < secs do
		task.wait(0.1)
	end
	return pred()
end

local function petName(egg, kind)
	local e = C.Eggs[egg]
	local p = e and e.pets and e.pets[kind]
	return p and (p.petName or p.pet) or ("pet " .. tostring(kind))
end
local function eggName(egg)
	local e = C.Eggs[egg]
	return e and e.name or ("egg " .. tostring(egg))
end
local function nextEggHeight(h)
	local cur = C.eggIndexForHeight(h or 0)
	for i = cur + 1, #C.Eggs do
		local e = C.Eggs[i]
		if not e.paid then
			return e.height, e.name
		end
	end
	return nil
end

local function toast(msg, color)
	if okHud and type(Hud) == "table" and Hud.toast then
		pcall(Hud.toast, msg, color)
	end
end

local stats = { throws = 0, perfect = 0, lost = 0, gapSum = 0, gapN = 0, lastToss = nil, bubbles = 0, sold = 0, bought = 0, indexed = 0 }
local best = { h = 0, text = "-" }

-- throw ----------------------------------------------------------------------
-- One run at a time; the Fx listener fills `cur` for our own UserId only.
local cur = nil
local conns = {}
table.insert(
	conns,
	Fx.OnClientEvent:Connect(function(kind, uid, payload)
		if uid ~= player.UserId or not cur then
			return
		end
		if kind == "start" then
			cur.started = true
		elseif kind == "toss" then
			cur.toss = type(payload) == "table" and payload or {}
		elseif kind == "end" and not cur.toss then
			cur.refused = tostring(payload)
		end
	end)
)

local function stopBench()
	if benching() then
		Act:FireServer("bench", false)
		waitUntil(function()
			return not benching()
		end, BENCH_WAIT)
		task.wait(AFTER_BENCH)
	end
end

local function bagFull()
	local d = data()
	local ok, full = pcall(C.bagFull, d)
	return ok and full
end

local function throwOnce(alive)
	step("farm", "waiting for the last run")
	if tossing() and not waitUntil(function()
		return not tossing() or not alive()
	end, RUN_WAIT) then
		first("run outlived RUN_WAIT")
	end
	if not alive() then
		return false
	end
	stopBench()
	if bagFull() then
		say("bag full: turn on Sell, or sell by hand")
		task.wait(3)
		return false
	end
	local hrp = root()
	if not hrp then
		task.wait(1)
		return false
	end
	local look = hrp.CFrame.LookVector
	look = Vector3.new(look.X, 0, look.Z)
	if look.Magnitude < 0.1 then
		look = Vector3.new(0, 0, -1)
	end
	cur = {}
	local mine = cur
	step("farm", "start")
	local t0 = os.clock()
	Act:FireServer("start", CFrame.lookAt(hrp.Position, hrp.Position + look.Unit))
	-- the server's meter runs from the start's arrival: the throw must follow by exactly HALF
	while os.clock() - t0 < HALF do
		RunService.Heartbeat:Wait()
	end
	if mine.refused then
		cur = nil
		first("start refused", mine.refused)
		say("start refused (" .. mine.refused .. ")")
		task.wait(1)
		return false
	end
	Act:FireServer("throw", { t = HALF, lucky = false, frame = FRAME })
	step("farm", "waiting for the toss")
	waitUntil(function()
		return mine.toss ~= nil or mine.refused ~= nil
	end, TOSS_WAIT)
	cur = nil
	local p = mine.toss
	if not p then
		stats.lost += 1
		say(("throw lost (%s)"):format(mine.refused or (mine.started and "no toss" or "no start")))
		return false
	end
	stats.throws += 1
	local now = os.clock()
	if stats.lastToss then
		stats.gapSum += now - stats.lastToss
		stats.gapN += 1
	end
	stats.lastToss = now
	if p.rating == 1 then
		stats.perfect += 1
	else
		first("throw not perfect", tostring(p.rating))
	end
	local h = tonumber(p.h) or 0
	if h > best.h then
		best.h = h
		best.text = short(h)
	end
	local okMut, mut = pcall(C.mutationMoment, p.mut)
	local mutName = okMut and type(mut) == "table" and mut.name or nil
	local msg = ("%s %s: %s%s from %s%s"):format(
		p.rating == 1 and "PERFECT" or ("rating " .. tostring(p.rating)),
		short(h),
		mutName and (mutName .. " ") or "",
		petName(p.egg, p.kind),
		eggName(p.egg),
		p.isNew and " (NEW)" or ""
	)
	say(msg)
	toast(msg, p.isNew and Color3.fromRGB(255, 216, 58) or nil)
	return true, p
end

-- the game's own perfect-throw height for your Strength (Config.tossHeight with the meter at 1)
local function perfectReach()
	local ok, h = pcall(C.tossHeight, data(), 1)
	return ok and tonumber(h) or 0
end

-- train ----------------------------------------------------------------------
local function trainFor(secs, alive, untilFn)
	step("farm", "waiting for the last run")
	waitUntil(function()
		return not tossing() or not alive()
	end, RUN_WAIT)
	if not alive() then
		return
	end
	if not benching() then
		Act:FireServer("bench", true)
		waitUntil(benching, BENCH_WAIT)
	end
	if not benching() then
		say("the bar refused you (bench)")
		task.wait(2)
		return
	end
	local t0, k0 = os.clock(), (data().Strength or 0)
	if not untilFn then -- Smart already said what it trains toward
		say(secs and ("training %ds"):format(secs) or "training")
	end
	while alive() and benching() and (not secs or os.clock() - t0 < secs) and not (untilFn and untilFn()) do
		step("farm", "training")
		task.wait(0.5)
	end
	local dt = os.clock() - t0
	if dt > 5 then
		say(("trained %ds: +%.1f kg (%.2f kg/s)"):format(dt, (data().Strength or 0) - k0, ((data().Strength or 0) - k0) / dt), true)
	end
	if secs or untilFn or not alive() then
		stopBench()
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
					warn("[throwegg]", name, "pass threw:", err)
					task.wait(1)
				end
				step(name, "idle")
				task.wait(every)
			end
		end)
	end
	loops[name] = L
	return L
end

-- the farm owns the character: throwing and training
local farmWant = { throw = false, train = false, smart = false }
local throwsPerBlock, trainSecs = 4, 60
local blockThrows = 0
-- SMART: a throw is worth its ~15s off the bar only at a new egg tier, so train until a perfect throw
-- reaches the next tier, throw `throwsPerBlock` there (new species pay index Strength), train again
local tierThrown, tierThrows = 0, 0
local function newTierInReach()
	return C.eggIndexForHeight(perfectReach()) > tierThrown
end
local function smartPass(alive)
	if newTierInReach() or tierThrows < throwsPerBlock then
		local predicted = perfectReach()
		local ok, p = throwOnce(alive)
		if ok then
			first("reach check", ("predicted %s, thrown %s"):format(short(predicted), short(p.h)))
			local egg = tonumber(p.egg) or 0
			if egg > tierThrown then
				tierThrown, tierThrows = egg, 1
			else
				tierThrows += 1
			end
		end
	else
		local nh, nname = nextEggHeight(perfectReach())
		say(nh and ("training until %s (%s)"):format(tostring(nname), short(nh)) or "top egg tier: training")
		trainFor(nil, alive, newTierInReach)
	end
end
local farm = makeLoop("farm", 0, function(alive)
	if farmWant.smart and farmWant.throw and farmWant.train then
		smartPass(alive)
	elseif farmWant.throw and (not farmWant.train or blockThrows < throwsPerBlock) then
		if throwOnce(alive) then
			blockThrows += 1
		end
	elseif farmWant.train then
		trainFor(farmWant.throw and trainSecs or nil, alive)
		blockThrows = 0
	else
		task.wait(0.5)
	end
end)
local function setFarm()
	local on = farmWant.throw or farmWant.train
	if on ~= farm.on then
		farm.set(on)
	end
	if not farmWant.train then
		task.spawn(stopBench)
	end
	if not on then
		say("idle")
	end
end

-- pets -----------------------------------------------------------------------
local petWant = { equip = false, sell = false }
local lastEquip, equippedSig = 0, nil

local function bagPets(d)
	local list = {}
	for _, it in ipairs(d.Bag or {}) do
		if it.t == "pet" then
			list[#list + 1] = it
		end
	end
	return list
end
local function bagSig(list)
	local ids = {}
	for _, it in ipairs(list) do
		ids[#ids + 1] = tostring(it.id)
	end
	table.sort(ids)
	return table.concat(ids, ",")
end
assert(bagSig({ { id = 3 }, { id = 1 } }) == "1,3")
local function emptySlots(d)
	local n = 0
	for i = 1, tonumber(d.Slots) or 0 do
		if (d.Eggs[i] or 0) == 0 then
			n += 1
		end
	end
	return n
end

local pets = makeLoop("pets", PETS_EVERY, function()
	local d = data()
	if not d then
		return
	end
	local list = bagPets(d)
	if #list == 0 then
		return
	end
	local sig = bagSig(list)
	if petWant.equip and sig ~= equippedSig and os.clock() - lastEquip >= EQUIP_GAP then
		step("pets", "equipBest")
		lastEquip = os.clock()
		Act:FireServer("equipBest")
		task.wait(SETTLE)
		d = data()
		list = bagPets(d)
		equippedSig = bagSig(list)
	end
	-- sell only what equipBest has already judged: a bag it has not seen may hold a better pet
	if petWant.sell and emptySlots(d) == 0 and (not petWant.equip or bagSig(list) == equippedSig) then
		local ids = {}
		for _, it in ipairs(list) do
			if it.f ~= 1 then
				ids[#ids + 1] = it.id
			end
		end
		if #ids > 0 then
			step("pets", "sellMany")
			local c0 = d.Cash or 0
			Act:FireServer("sellMany", { ids = ids })
			task.wait(SETTLE)
			stats.sold += #ids
			say(("sold %d bag pets (cash %s -> %s)"):format(#ids, fmt(c0), fmt(data().Cash)), true)
		end
	end
end)
local function setPets()
	local any = petWant.equip or petWant.sell
	if any ~= pets.on then
		pets.set(any)
	end
end

local function unclaimedIndex(d)
	local n = 0
	for name in pairs(d.Index or {}) do
		if not (d.IndexPaid or {})[name] then
			n += 1
		end
	end
	return n
end
local index = makeLoop("index", INDEX_EVERY, function()
	local d = data()
	local n = d and unclaimedIndex(d) or 0
	if n > 0 then
		local k0 = d.Strength or 0
		Act:FireServer("indexClaim", "all")
		task.wait(SETTLE)
		stats.indexed += n
		say(("index: %d new species, +%.1f kg"):format(n, (data().Strength or 0) - k0))
	end
end)

-- shop -----------------------------------------------------------------------
local shopWant = { bench = false, trail = false, slot = false }
local backoff = {}

local function candidates(d)
	local list = {}
	if shopWant.bench then
		local nb = C.Benches[(d.Bench or 0) + 2]
		if nb then
			list[#list + 1] = { key = "bench", cost = nb.cost, what = nb.name, fire = function()
				Act:FireServer("upgrade", "Bench")
			end, done = function(after)
				return (after.Bench or 0) > (d.Bench or 0)
			end }
		end
	end
	if shopWant.trail then
		local curMult = 0
		for _, t in ipairs(Trails.List) do
			if t.id == d.Trail then
				curMult = t.mult or 0
			end
		end
		local pick
		for _, t in ipairs(Trails.List) do
			local owned = d.Trails and d.Trails[t.id]
			if not owned and (t.mult or 0) > curMult and type(t.cost) == "number" and t.cost <= (d.Cash or 0) then
				if not pick or t.mult > pick.mult then
					pick = t
				end
			end
		end
		if pick then
			list[#list + 1] = { key = "trail", cost = pick.cost, what = tostring(pick.id) .. " trail (x" .. tostring(pick.mult) .. ")", fire = function()
				Act:FireServer("trail", { id = pick.id })
			end, done = function(after)
				return after.Trails and after.Trails[pick.id] == true
			end }
		end
	end
	if shopWant.slot and (d.Slots or 0) < MAX_SLOTS then
		local okC, cost = pcall(C.slotCost, (d.Slots or 0) + 1)
		if okC and type(cost) == "number" then
			list[#list + 1] = { key = "slot", cost = cost, what = "pen slot " .. ((d.Slots or 0) + 1), fire = function()
				Act:FireServer("unlock")
			end, done = function(after)
				return (after.Slots or 0) > (d.Slots or 0)
			end }
		end
	end
	table.sort(list, function(a, b)
		return a.cost < b.cost
	end)
	return list
end

local shop = makeLoop("shop", SHOP_EVERY, function()
	local d = data()
	if not d then
		return
	end
	for _, c in ipairs(candidates(d)) do
		if c.cost <= (d.Cash or 0) and os.clock() >= (backoff[c.key] or 0) then
			step("shop", "buy " .. c.key)
			c.fire()
			task.wait(SETTLE)
			if c.done(data()) then
				stats.bought += 1
				say(("bought %s for %s"):format(c.what, fmt(c.cost)))
			else
				backoff[c.key] = os.clock() + SHOP_BACKOFF
				first("buy refused " .. c.key, c.what, fmt(c.cost))
			end
			return -- one buy a pass; the next pass re-reads cash
		end
	end
end)
local function setShop()
	local any = shopWant.bench or shopWant.trail or shopWant.slot
	if any ~= shop.on then
		shop.set(any)
	end
end

-- free -----------------------------------------------------------------------
local claims = makeLoop("claims", CLAIM_EVERY, function()
	local d = data()
	if not d then
		return
	end
	local c0, at0 = d.Cash or 0, d.Daily and d.Daily.At
	Act:FireServer("daily")
	Act:FireServer("offline", "claim")
	Act:FireServer("advent")
	if d.GroupGift == false then
		Act:FireServer("gift", true)
	end
	task.wait(SETTLE)
	local after = data()
	if after.Daily and after.Daily.At ~= at0 then
		say(("daily reward claimed (cash %s -> %s)"):format(fmt(c0), fmt(after.Cash)))
	end
end)

-- watchdog -------------------------------------------------------------------
local watching = true
task.spawn(function()
	while watching do
		task.wait(5)
		for name, m in pairs(marks) do
			if loops[name] and loops[name].on and m[1] ~= "training" and m[1] ~= "idle" and os.clock() - m[2] > WATCHDOG then
				warn(("[throwegg] %s stuck %ds at: %s"):format(name, os.clock() - m[2], m[1]))
				m[2] = os.clock()
			end
		end
	end
end)

-- x2 bubble while training: the server puts an id in CurlBubble, curlBoost(id) claims it
table.insert(
	conns,
	player:GetAttributeChangedSignal("CurlBubble"):Connect(function()
		local id = player:GetAttribute("CurlBubble") or 0
		if id == 0 or not farmWant.train or not benching() then
			return
		end
		task.delay(BUBBLE_DELAY, function()
			if benching() then
				Act:FireServer("curlBoost", id)
				stats.bubbles += 1
			end
		end)
	end)
)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Throw Egg to Space", statusBar = true })
if not Window then
	watching = false
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "egg")
local Farm = Tab:AddLeftGroupbox("Throw and train", "rocket")
local Pets = Tab:AddLeftGroupbox("Pets", "paw-print")
local Shop = Tab:AddRightGroupbox("Auto buy", "shopping-cart")
local Free = Tab:AddRightGroupbox("Free stuff", "gift")

local function guarded(fn)
	return function(state)
		local okCb, err = pcall(fn, state)
		if not okCb then
			warn("[throwegg] toggle failed:", err)
		end
	end
end

Farm:AddToggle("Throw", {
	Text = "自动投掷（完美）",
	Tooltip = "从你站处按计量精确峰值投掷：每次完美，约每 13 秒一次（服务器飞行 + 揭示）",
	Default = false,
	Callback = guarded(function(state)
		farmWant.throw = state
		setFarm()
	end),
})
Farm:AddToggle("Train", {
	Text = "自动训练（弯举）",
	Tooltip = "服务器把你放到弯举杠上；领取每个 x2 气泡。同时开启自动投掷时轮流：先下方投掷，再下方秒数",
	Default = false,
	Callback = guarded(function(state)
		farmWant.train = state
		setFarm()
	end),
})
Farm:AddToggle("Smart", {
	Text = "智能：只在新蛋等级投掷",
	Tooltip = "需要自动投掷和自动训练开启。训练到完美投掷能到达下一个蛋，在那里投下方次数，然后再训练。忽略秒数框",
	Default = false,
	Callback = guarded(function(state)
		farmWant.smart = state
		tierThrows = throwsPerBlock -- a fresh switch-on waits for the next tier unless this one has not been thrown at all
	end),
})
Farm:AddInput("ThrowsPerBlock", {
	Text = "投掷后训练（智能：按等级）",
	Default = tostring(throwsPerBlock),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		throwsPerBlock = math.max(1, math.floor(tonumber(text) or throwsPerBlock))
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

Pets:AddToggle("Equip", {
	Text = "自动装备最佳",
	Tooltip = "背包变化时从任意位置按游戏的装备最佳",
	Default = false,
	Callback = guarded(function(state)
		petWant.equip = state
		setPets()
	end),
})
Pets:AddToggle("Sell", {
	Text = "自动出售多余品",
	Tooltip = "每个围栏槽位满时，出售装备最佳漏掉的背包宠物。绝不卖收藏，绝不卖围栏宠物",
	Default = false,
	Callback = guarded(function(state)
		petWant.sell = state
		setPets()
	end),
})
Pets:AddToggle("Index", {
	Text = "自动领取图鉴",
	Tooltip = "新种类有待领取时全部领取：每个种类给力量和现金",
	Default = false,
	Callback = guarded(index.set),
})

local function shopToggle(idx, key, text, tip)
	Shop:AddToggle(idx, {
		Text = text,
		Tooltip = tip,
		Default = false,
		Callback = guarded(function(state)
			shopWant[key] = state
			setShop()
		end),
	})
end
shopToggle("BuyBench", "bench", "Curl bars", "The next curl bar as soon as you can afford it: x3-x10 Strength per rep")
shopToggle("BuyTrail", "trail", "Trails", "The best cash trail you can afford above yours (a Strength multiplier); it equips itself")
shopToggle("BuySlot", "slot", "Pen slots", "+1 EQUIP: one more pet on your pen")
Shop:AddLabel("One buy per pass, the cheapest affordable first. Cash only, never Robux.", true)

Free:AddToggle("Claims", {
	Text = "自动领取每日 / 离线 / 冒险 / 礼物",
	Tooltip = "每 5 分钟；服务器会忽略未就绪的",
	Default = false,
	Callback = guarded(claims.set),
})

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
		local d = data()
		if not d then
			return
		end
		local ls = player:FindFirstChild("leaderstats")
		local mps = ls and ls:FindFirstChild("Money/s")
		local h = best.h > 0 and best.h or (d.Best or 0)
		local nh, nname = nextEggHeight(h)
		local bench = C.Benches[(d.Bench or 0) + 1]
		pcall(Window.SetStatus, Window, {
			{ "Cash", fmt(d.Cash) .. (mps and (" (" .. tostring(mps.Value) .. ")") or "") },
			{ "Strength", ("%.1f kg"):format(d.Strength or 0) },
			{ "Height", short(h) .. (nh and (" / " .. short(nh) .. " " .. tostring(nname)) or "") },
			{ "Bar", bench and bench.name or "-" },
			{ "Pen", ("%d/%d"):format((d.Slots or 0) - emptySlots(d), d.Slots or 0) },
			{ "Throws", ("%d (%d perfect)"):format(stats.throws, stats.perfect) .. (stats.gapN > 0 and (" %.1fs each"):format(stats.gapSum / stats.gapN) or "") },
			{ "x2", tostring(stats.bubbles) },
			{ "Now", note },
		})
	end)
)

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("ThrowEggToSpace", {})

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
	farmWant.throw, farmWant.train, farmWant.smart = false, false, false
	petWant.equip, petWant.sell = false, false
	shopWant.bench, shopWant.trail, shopWant.slot = false, false, false
	for _, L in pairs(loops) do
		L.set(false)
	end
	task.spawn(stopBench)
	watching = false
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().throwEggStop = nil
end)

getgenv().throwEggStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().throwEggStop = nil
end
