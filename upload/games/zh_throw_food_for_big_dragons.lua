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

--[[ Throw Food for Big Dragons -- throw, train, place, upgrade, sell, claim (98530552628966)

     THROW   : stands on the dock and throws the moment the server allows it (~5.2s a throw, always a
               "perfect" one). No meter, no flight, no reveal: the catch is in your bag 0.13s after the throw.
     LUCKY   : spends lucky throws you already own (x100 luck) on the next throw. Never buys any.
     STARLIGHT: spends starlight baits you already own, after the lucky throws (one boost a throw). The catch
               earns 55-450% of your best dragon, ~89% on average, whatever your reach or luck.
     TRAIN   : stands on your own weights and takes every x2 tap bonus. Throw and Train share your body, so
               switching one on switches the other off.
     PLACE   : the game's own Equip Best, pressed when an unplaced pet beats your weakest placed one.
     SELL    : unplaced pets that earn less than your weakest placed pet, only while the pen is full, never a
               rarity or mutation you ticked to keep. Permanent.
     UPGRADE : cheapest affordable of: next weights level, next bait, next pen. Cash only. Weights and pen
               need a short trip to their sign; bait is bought from where you stand.
     CLAIM   : index cash, daily missions, star quests, playtime gifts, daily reward, offline cash.

     How it works (probed through zbridge 2026-12-14, v278, throw level 128-144):
       ThrowStage:FireServer("enter") -> ThrowStage "spot" CFrame, attr ThrowSlot, a Food tool in hand
       FishingCast:FireServer("cast", {from, direction, distance, windup, bonus}) -> CatchResult {caught, ...}
     - Reach, bonus and origin are the server's: distance 12000, reach of area 19 and bonus 5000 all landed
       where a plain perfect throw does. So those arguments only have to be well formed.
     - Throw gap 5.15-5.34s (flight 3.9 + NextCatchGap 1 + ~0.3). Earlier is CatchResult reason "TooSoon",
       answered at most every 0.5s and free. windup 0 and leave + enter do not shorten it.
     - It only counts from the dock: from the base or the weights the same cast lands on "Ground".
     - Equip Best, single Sell, bait Buy and every claim here work from anywhere. Weights upgrade: refused at
       16 and 28 studs from the sign and while standing ON the weights, taken at 11. Pen: same at its sign.
     - Both are ignored without an answer until ~3s after a catch (2.4 and 2.9s silent, 3.4s taken).
     - The weights session outlives a teleport: only ExitTreadmill ends it.
     - A Sell fired ~0.16s after Equip Best was refused 3 times of 4: none refused with a 2s hold.
     - Weights: one StepReward per 0.5s; a tap doubles one step, an offer every ~5s (~5% more).
     - Movement: 40-55 stud teleports held, an 80 stud one was undone, a 30 studs/s glide was pulled back.
       So travel = jumps of at most JUMP studs, then walking if a jump does not hold.
     - The game's own throw screen opens by itself on the dock and takes the camera: muted through its own
       ThrowViewController.setEnabled(false) while Throw is on, restored once you are off the dock.
     PROBED AND DEAD: throws past your reach, a bigger bonus, a shorter gap, throwing while on the weights,
       SellInventoryItems away from the Sell stand, FreeGiftAction from afar (TooFar, needs the group too).
     MERGE (asked, not built): FusePets answers "Move closer to the Merge Machine!" and this version of the
       map has no Map.Shops.FuseMachine anywhere. Revisit if a machine shows up.
     PROBED, NOT ASKED FOR: throwing, then training through the gap (5 of 5 catches + 67% of full training).
     NOT WIRED (Robux): InstantHatch, LuckyCast buys, PackAction, playtime skip, star boosts.
     Not in the menu: PlaceInventoryItem (Equip Best covers it), autoSell settings (our Sell keeps what you
       tick), StarShop (spends event stars), IndexAction ClaimAnimal (ClaimAll covers it), walkSpeed.

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().bigDragonsStop() ]]

-- config ---------------------------------------------------------------------
local THROW_GAP = 5.1 -- seconds after a catch before the next try; the server took none before ~5.15
local THROW_RETRY = 0.15 -- beat between tries once the gap is up
local STAGE_WAIT = 1.5 -- "enter" must answer with a spot inside this
local DOCK_LIFT = 2.91 -- root height over the spot the server hands out
local OFF_SPOT = 5 -- further than this from the spot: step back onto it
local JUMP = 50 -- longest single teleport; 55 held, 80 was undone. Lower it if you get pulled back
local JUMP_SETTLE = 0.35 -- how long after a jump to check it was kept
local WALK_MAX = 25 -- seconds of walking before a trip is given up
local SIGN_OFF = Vector3.new(0, 3, 10) -- where to stand for a sign: in range, and clear of the weights
local BUY_RETRY = 0.5 -- the server ignores sign purchases until ~3s after a catch, so keep asking
local BUY_CONFIRM = 8 -- the level must move inside this
local BUY_PARK = 60 -- a refused purchase is left alone this long
local BUY_EVERY = 2
local EQUIP_GAP = 7.5 -- the game's own Equip Best cooldown; 6.5 once got its "Wait 1s" toast
local EQUIP_SETTLE = 2 -- no selling this long after an Equip Best; raise if "sell refused" shows up
local SELL_GAP = 0.4 -- between single sells
local SELL_CONFIRM = 1.5
local CLAIM_EVERY = 30
local PLAYTIME_SLOTS = 12

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().bigDragonsStop then
	getgenv().bigDragonsStop() -- re-running must not stack a second panel/loop
end

local Remotes = ReplicatedStorage:WaitForChild("Remotes", 10)
local Shared = ReplicatedStorage:WaitForChild("Shared", 10)
local Game = Shared and Shared:WaitForChild("Game", 10)
if not (Remotes and Game) then
	warn("[dragons] this is not Throw Food for Big Dragons (no Remotes / Shared.Game)")
	return
end
local Config = require(Game.ContentConfig)
local Data = require(Game.Data)
local Missions = require(Game.DailyMissions)
local Daily = require(Game.DailyRewards)

local running = true
local conns = {}

-- The game's own UI modules; optional, so a rename costs a toast or the mute, not the farm.
local function controller(name)
	local ok, mod = pcall(function()
		return require(player.PlayerScripts.Client.Controllers[name])
	end)
	if ok and type(mod) == "table" then
		return mod
	end
	warn("[dragons] controller not found: " .. name)
	return nil
end
local ThrowView = controller("ThrowViewController")
local CatchToast = controller("CatchToast")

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

-- world ----------------------------------------------------------------------
local function save()
	local ok, d = pcall(function()
		return Data.client()
	end)
	return ok and type(d) == "table" and d or nil
end

local function rootPart()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum and hum.Health > 0 then
		return char:FindFirstChild("HumanoidRootPart"), hum
	end
	return nil
end

local function base()
	local map = workspace:FindFirstChild("Map")
	local bases = map and map:FindFirstChild("Bases")
	return bases and bases:FindFirstChild(tostring(player:GetAttribute("BaseName")))
end

-- The weights model is swapped on every upgrade, so look it up each time.
local function weightsSpot()
	local b = base()
	local model = b and b:FindFirstChild("_Treadmill")
	local box = model and model:FindFirstChild("BoundingBoxPart")
	return box and box.Position + Vector3.new(0, 0.9, 0)
end

local function signSpot(name)
	local b = base()
	local sign = b and b:FindFirstChild(name)
	local button = sign and sign:FindFirstChild("UpgradeButton")
	local top = button and button:FindFirstChild("ButtonTop")
	return top and top.Position + SIGN_OFF
end

local function put(pos)
	local root = rootPart()
	if root then
		root.CFrame = CFrame.new(pos) * root.CFrame.Rotation
		root.AssemblyLinearVelocity = Vector3.zero
	end
end

-- Jumps of at most JUMP studs, each checked; a jump that is undone twice hands the rest to walking.
local function travel(goal, alive)
	local undone = 0
	while alive() and undone < 2 do
		local root = rootPart()
		if not root then
			return false
		end
		local from = root.Position
		local d = goal - from
		if d.Magnitude < 4 then
			return true
		end
		local to = d.Magnitude <= JUMP and goal or from + d.Unit * JUMP
		put(to)
		task.wait(JUMP_SETTLE)
		root = rootPart()
		if not root then
			return false
		end
		if (root.Position - to).Magnitude > 8 then
			undone += 1
		end
	end
	local t0, sent = os.clock(), 0
	while alive() and os.clock() - t0 < WALK_MAX do
		local root, hum = rootPart()
		if not root then
			return false
		end
		local flat = goal - root.Position
		if Vector3.new(flat.X, 0, flat.Z).Magnitude < 4 then
			return true
		end
		if os.clock() - sent > 1 then
			sent = os.clock()
			hum:MoveTo(goal)
		end
		task.wait(0.1)
	end
	return false
end

-- pets -----------------------------------------------------------------------
local function incomeOf(pet)
	return tonumber(pet:GetAttribute("IncomePerSecond")) or 0
end

-- PetInventory holds the UNPLACED pets only, EquippedPets the placed ones.
local function unplaced()
	local f = player:FindFirstChild("PetInventory")
	return f and f:GetChildren() or {}
end

-- Lowest placed income, how many are placed, how many fit.
local function pen()
	local f = player:FindFirstChild("EquippedPets")
	local low, n = math.huge, 0
	for _, p in ipairs(f and f:GetChildren() or {}) do
		n += 1
		low = math.min(low, incomeOf(p))
	end
	return low, n, tonumber(player:GetAttribute("PetCapacity")) or math.huge
end

local keepRarity, keepMutation = {}, {}

-- Pure, so the rule that deletes pets can be checked right here.
local function sellable(income, rarity, mutations, lowest, penFull, keepR, keepM)
	if not penFull or income <= 0 or income >= lowest or rarity == nil or keepR[rarity] then
		return false
	end
	for id in pairs(keepM) do
		if string.find(mutations or "", id, 1, true) then
			return false
		end
	end
	return true
end
assert(sellable(5, "Common", "", 10, true, {}, {}))
assert(not sellable(5, "Common", "", 10, false, {}, {})) -- pen has room
assert(not sellable(10, "Common", "", 10, true, {}, {})) -- as good as a placed one
assert(not sellable(5, "Secret", "", 10, true, { Secret = true }, {}))
assert(not sellable(5, "Common", "Ruby", 10, true, {}, { Ruby = true }))
assert(not sellable(0, "Common", "", 10, true, {}, {})) -- income not replicated yet

-- farm -----------------------------------------------------------------------
local stats = { throws = 0, best = 0, bestName = "-", last = "-", since = os.clock(), sold = 0, soldCash = 0 }
local mode -- "throw" | "train" | nil: what the body is for
local luckyOn, starOn, toastOn, buyOn = false, false, false, false
local muted = false
local atDock = false
local spot -- the dock spot the server gave us
local result -- last CatchResult
local errand -- { sign, action, key }: a purchase that needs the body

table.insert(conns, Remotes.ThrowStage.OnClientEvent:Connect(function(kind, _, cf)
	if kind == "spot" and typeof(cf) == "CFrame" then
		spot = cf.Position + Vector3.new(0, DOCK_LIFT, 0)
	end
end))
local notice -- why a sign purchase was refused; too far or mid-throw is silence
table.insert(conns, Remotes.PlayerNotification.OnClientEvent:Connect(function(kind)
	if kind == "NotEnoughMoney" then -- sells and claims talk on this remote too
		notice = kind
	end
end))
table.insert(conns, Remotes.CatchResult.OnClientEvent:Connect(function(r)
	if type(r) == "table" then
		result = r
	end
end))

local function mute(on)
	if ThrowView and muted ~= on and type(ThrowView.setEnabled) == "function" then
		muted = on
		pcall(ThrowView.setEnabled, not on)
	end
end

-- Walking or jumping away does not end training: the server keeps you "on the weights" until told.
local function leaveWeights()
	if player:GetAttribute("OnTreadmill") then
		Remotes.ExitTreadmill:FireServer()
		task.wait(0.2)
	end
end

-- Off the dock first, then unmute: the game opens its throw screen for anyone standing there.
local function leaveDock()
	if not atDock then
		return
	end
	atDock = false
	Remotes.ThrowStage:FireServer("leave")
	local root = rootPart()
	if root and spot and (root.Position - spot).Magnitude < 15 then
		put(spot - Vector3.new(0, 0, 25)) -- the game's own "leave" spot
		task.wait(JUMP_SETTLE)
	end
	mute(false)
end

local function toDock(alive)
	step("enter the dock")
	mute(true)
	leaveWeights()
	spot, result = nil, nil
	atDock = true
	Remotes.ThrowStage:FireServer("enter")
	local t0 = os.clock()
	while not spot and os.clock() - t0 < STAGE_WAIT do
		task.wait()
	end
	if not spot then
		return false
	end
	return travel(spot, alive)
end

local function showCatch(r)
	local animal = Config.Animals[r.speciesId]
	local name = animal and animal.DisplayName or tostring(r.speciesId)
	local full = table.concat({ r.size or "", r.mutationName or "", name }, " "):gsub("^%s+", ""):gsub("%s+", " ")
	local income = tonumber(r.income) or 0
	stats.throws += 1
	stats.last = ("%s $%s/s"):format(full, short(income))
	if income > stats.best then
		stats.best, stats.bestName = income, full
	end
	print(("[dragons] caught %s (%s) $%s/s in %s%s  #%d"):format(full, tostring(r.rarity), short(income), tostring(r.areaId), r.lucky and " LUCKY" or r.starlight and " STARLIGHT" or "", stats.throws))
	if toastOn and CatchToast and type(CatchToast.show) == "function" then
		pcall(CatchToast.show, { name = string.upper(full), mutation = r.mutation, tag = r.lucky and "LUCKY!" or r.starlight and "STARLIGHT!" or "CAUGHT!" })
	end
end

local function owned(attr)
	return tonumber(player:GetAttribute(attr)) or 0
end

local function arm(name, remote, verb, flag)
	step("arm a " .. name)
	remote:FireServer(verb)
	local t0 = os.clock()
	while not player:GetAttribute(flag) and os.clock() - t0 < 1 do
		task.wait()
	end
end

local lastCatch = 0
local warnedReason = {}
local function throwOnce(alive)
	if player:GetAttribute("BackpackFull") then
		step("idle")
		note("bag full: turn on Sell weak pets, or sell some")
		task.wait(1)
		return
	end
	local root = rootPart()
	if not root then
		atDock = false
		task.wait(0.5)
		return
	end
	if not atDock or not spot or not player:GetAttribute("ThrowSlot") then
		if not toDock(alive) then
			note("could not get onto the dock, retrying")
			warn("[dragons] dock not reached, at", tostring(root.Position))
			task.wait(1)
			return
		end
	elseif (root.Position - spot).Magnitude > OFF_SPOT then
		step("back onto the spot")
		travel(spot, alive)
	end
	local left = THROW_GAP - (os.clock() - lastCatch)
	if left > 0 then
		step("wait for the next throw")
		task.wait(math.min(left, 0.25)) -- short naps, so an errand or a stop gets in
		return
	end
	-- One boost a throw. Lucky first: a starlight dragon earns a share of your best one, and lucky throws raise it.
	if not player:GetAttribute("LuckyArmed") and not player:GetAttribute("StarlightArmed") then
		if luckyOn and owned("LuckyCasts") > 0 then
			arm("lucky throw", Remotes.LuckyCast, "Use", "LuckyArmed")
		elseif starOn and owned("StarlightBaits") > 0 then
			arm("starlight bait", Remotes.StarlightBait, "Arm", "StarlightArmed")
		end
	end
	step("throw")
	root = rootPart()
	if not root then
		return
	end
	Remotes.FishingCast:FireServer("cast", {
		from = root.Position,
		direction = Vector3.new(0, 0, 1),
		distance = math.clamp(spot.Z * -1 + (tonumber(player:GetAttribute("ThrowPower")) or 18), 40, 12000),
		windup = 0,
		bonus = 20, -- the meter's top, i.e. "PERFECT"
	})
	local t0 = os.clock()
	while not result and os.clock() - t0 < THROW_RETRY do
		task.wait()
	end
	local r = result
	if not r then
		return -- answered at most every 0.5s, or late: the next beat picks it up
	end
	result = nil -- only once read, or a late catch goes unreported
	if r.caught then
		lastCatch = os.clock()
		note("caught " .. tostring(r.speciesId))
		showCatch(r)
	elseif r.reason ~= "TooSoon" then
		local why = tostring(r.reason)
		note("throw refused: " .. why)
		if not warnedReason[why] then
			warnedReason[why] = true
			warn("[dragons] throw refused:", why, "at", tostring(root.Position))
		end
		atDock = why ~= "Ground" and atDock -- "Ground" = the server does not see us on the dock
		lastCatch = os.clock()
	end
end

local lastOffer
local trained = false -- Auto train put us on the weights
local function trainOnce(alive)
	leaveDock()
	trained = true
	if not player:GetAttribute("OnTreadmill") then
		step("to the weights")
		local pos = weightsSpot()
		if not pos or not travel(pos, alive) then
			note("cannot reach your weights, retrying")
			task.wait(1)
			return
		end
		local t0 = os.clock()
		while alive() and not player:GetAttribute("OnTreadmill") and os.clock() - t0 < 2 do
			task.wait(0.05)
		end
		if not player:GetAttribute("OnTreadmill") then
			-- already inside the box, so nothing touches it: step out and back in
			put(pos + Vector3.new(0, 0, 12))
			task.wait(JUMP_SETTLE)
			return
		end
	end
	step("idle") -- standing here is the job, not a stall
	note("training")
	local offer = player:GetAttribute("TreadmillTapOffer")
	if offer and offer ~= lastOffer then
		lastOffer = offer
		Remotes.TreadmillTap:FireServer(offer)
	end
	task.wait(0.1)
end

-- upgrades -------------------------------------------------------------------
local parked = {} -- key -> clock until which a refused purchase is left alone
local priceOfBait
do
	local ok, Bait = pcall(require, Game.Bait)
	if ok and type(Bait) == "table" and type(Bait.price) == "function" then
		priceOfBait = Bait.price -- nil = "coming soon"
	end
end

-- The cheapest of the three next steps. Price order is the game's own progression order, and nothing can starve.
local function nextBuy(d)
	local list = {}
	local P = Config.Progression
	local w = P.TreadmillLevels[(d.treadmillLevel or 1) + 1]
	if w and w.CashCost then
		table.insert(list, { key = "weights", cost = w.CashCost, sign = "TreadmillSign", action = "UpgradeTreadmill", field = "treadmillLevel", name = "weights " .. (d.treadmillLevel + 1) })
	end
	local b = P.BaseLevels[(d.baseLevel or 1) + 1]
	if b and b.CashCost then
		table.insert(list, { key = "pen", cost = b.CashCost, sign = "BaseSign", action = "UpgradeBase", field = "baseLevel", name = "pen " .. (d.baseLevel + 1) })
	end
	local top = 0
	for i, bait in ipairs(Config.Baits) do
		if d.foodsOwned and d.foodsOwned[bait.Id] then
			top = i
		end
	end
	local nb = Config.Baits[top + 1]
	local cost = nb and nb.Price
	if nb and priceOfBait then
		local ok, v = pcall(priceOfBait, nb.Id)
		if ok then
			cost = v
		end
	end
	if nb and cost and cost > 0 then
		table.insert(list, { key = "bait", cost = cost, id = nb.Id, name = nb.DisplayName })
	end
	local best
	for _, row in ipairs(list) do
		if (parked[row.key] or 0) < os.clock() and (not best or row.cost < best.cost) then
			best = row
		end
	end
	return best
end

-- InvokeServer has no timeout: run it aside and give up on a clock.
local function ask(remote, ...)
	local args, out, done = { ... }, nil, false
	task.spawn(function()
		local ok, r = pcall(function()
			return remote:InvokeServer(unpack(args))
		end)
		out, done = ok and r or nil, true
	end)
	local t0 = os.clock()
	while not done and os.clock() - t0 < 5 do
		task.wait(0.05)
	end
	return type(out) == "table" and out or {}
end

local function bought(row, ok, why)
	if ok then
		print(("[dragons] bought %s for $%s"):format(row.name, short(row.cost)))
		note("bought " .. row.name)
	else
		parked[row.key] = os.clock() + BUY_PARK
		warn(("[dragons] %s refused (%s): trying again in %ds"):format(row.name, tostring(why or "no change"), BUY_PARK))
	end
end

-- Runs on the body thread, so a trip to a sign never fights the farm for the character.
local function runErrand(row, alive)
	step("buy " .. row.name)
	note("going to buy " .. row.name)
	local root = rootPart()
	local home = not mode and root and root.Position -- nothing else will put you back
	leaveDock()
	leaveWeights()
	local pos = signSpot(row.sign)
	if not pos or not travel(pos, alive) then
		bought(row, false, "sign not reached")
		return
	end
	local d = save()
	local before = d and d[row.field]
	local t0, ok, asked = os.clock(), false, 0
	notice = nil
	while running and before and not ok and not notice and os.clock() - t0 < BUY_CONFIRM do
		if os.clock() - asked > BUY_RETRY then -- silence = the last throw is still in flight: ask again
			asked = os.clock()
			Remotes.ProgressionAction:FireServer(row.action)
		end
		task.wait(0.05)
		d = save()
		ok = d ~= nil and d[row.field] > before
	end
	root = rootPart()
	local why = notice or ("no answer, %d studs off"):format(root and (root.Position - pos).Magnitude or -1)
	bought(row, ok, why)
	if home then
		travel(home, alive)
	end
end

-- body thread: the only thing that moves the character ------------------------
local trip -- a manual Go button
local function tripAlive()
	return running and not mode
end

task.spawn(function()
	while running do
		local m = mode
		local function alive()
			return running and mode == m
		end
		local ok, err = pcall(function()
			if trip then
				local t = trip
				trip = nil
				step("trip")
				leaveDock()
				leaveWeights()
				note(travel(t.pos, tripAlive) and "at " .. t.name or "could not reach " .. t.name)
			elseif errand then
				local row = errand
				runErrand(row, alive)
				errand = nil
			elseif m == "throw" then
				throwOnce(alive)
			elseif m == "train" then
				trainOnce(alive)
			else
				leaveDock()
				if trained then -- only our own session: training by hand is left alone
					trained = false
					leaveWeights()
				end
				step("idle")
				task.wait(0.1)
			end
		end)
		if not ok then
			errand = nil
			warn("[dragons] body loop threw:", err)
			task.wait(1)
		end
		task.wait()
	end
end)

-- loops that never move you ---------------------------------------------------
local equipOn, sellOn, claimOn = false, false, false

local function every(seconds, isOn, name, fn)
	task.spawn(function()
		while running do
			if isOn() then
				local ok, err = pcall(fn)
				if not ok then
					warn("[dragons] " .. name .. " threw:", err)
				end
			end
			task.wait(seconds)
		end
	end)
end

every(BUY_EVERY, function()
	return buyOn and not errand
end, "upgrade", function()
	local d = save()
	local row = d and nextBuy(d)
	if not row or (d.coins or 0) < row.cost then
		pending.next = row and ("%s $%s"):format(row.name, short(row.cost)) or "-"
		return
	end
	if row.key == "bait" then
		local r = ask(Remotes.BaitAction, "Buy", row.id)
		bought(row, r.ok == true, r.reason)
	else
		errand = row
	end
end)

local lastEquip = 0
local function betterWaiting()
	local low, n, cap = pen()
	for _, p in ipairs(unplaced()) do
		local inc = incomeOf(p)
		if inc > 0 and (n < cap or inc > low) then
			return true
		end
	end
	return false
end

every(1, function()
	return equipOn and os.clock() - lastEquip > EQUIP_GAP
end, "equip best", function()
	if not betterWaiting() then
		return
	end
	lastEquip = os.clock()
	local before = tonumber(player:GetAttribute("IncomeRate")) or 0
	Remotes.PetEquipmentAction:FireServer("EquipBest")
	task.wait(1.5)
	local now = tonumber(player:GetAttribute("IncomeRate")) or 0
	if now ~= before then
		print(("[dragons] equip best: $%s/s -> $%s/s"):format(short(before), short(now)))
	end
end)

every(1, function()
	return sellOn
end, "sell", function()
	for _, pet in ipairs(unplaced()) do
		if not (running and sellOn) then
			return
		end
		-- sells were refused ~0.16s into an Equip Best: let the swap finish before judging anything
		while running and sellOn and os.clock() - lastEquip < EQUIP_SETTLE do
			task.wait(0.1)
		end
		if not sellOn then
			return
		end
		-- read again for every pet: an Equip Best mid-sweep moves the bar
		local low, n, cap = pen()
		local inc = incomeOf(pet)
		if pet.Parent and sellable(inc, pet:GetAttribute("Rarity"), pet:GetAttribute("MutationIds"), low, n >= cap, keepRarity, keepMutation) then
			local value = tonumber(pet:GetAttribute("SellValue")) or 0
			local label = tostring(pet:GetAttribute("DisplayName") or pet.Value)
			Remotes.PetEquipmentAction:FireServer("Sell", pet.Name)
			local t0 = os.clock()
			while pet.Parent and os.clock() - t0 < SELL_CONFIRM do
				task.wait(0.05)
			end
			if pet.Parent then
				warn(("[dragons] sell refused: %s (now in %s)"):format(label, pet.Parent.Name))
				task.wait(5)
				return
			end
			stats.sold += 1
			stats.soldCash += value
			print(("[dragons] sold %s ($%s/s, weakest placed $%s/s) for $%s"):format(label, short(inc), short(low), short(value)))
			task.wait(SELL_GAP)
		end
	end
end)

local function claimAll()
	local d = save()
	if not d then
		return
	end
	local now = workspace:GetServerTimeNow()
	local function report(what, r)
		if r.ok == true then
			print("[dragons] claimed " .. what)
		end
	end
	for id in pairs(d.discoveredSpecies or {}) do
		if not (d.claimedIndexRewards and d.claimedIndexRewards[id]) then
			Remotes.IndexAction:FireServer("ClaimAll")
			break
		end
	end
	local ok, m = pcall(Missions.sanitize, d.dailyMissions)
	if ok and m and m.period == Missions.period(now) then
		for i = 1, Missions.SLOTS do
			if Missions.claimable(m, i) then
				report("daily mission " .. i, ask(Remotes.DailyMissionAction, "Claim", i))
			end
		end
	end
	for i, done in ipairs(d.starQuests and d.starQuests.track or {}) do
		if not done then
			report("star quest " .. i, ask(Remotes.StarQuestAction, "Claim", i)) -- "NotDone" is free
		end
	end
	local claimed = d.playtime and d.playtime.claimed or {}
	for i = 1, PLAYTIME_SLOTS do
		if not (claimed[i] or claimed[tostring(i)]) then
			report("playtime gift " .. i, ask(Remotes.PlaytimeAction, "Claim", i))
			break -- they unlock in order: the first unclaimed one decides
		end
	end
	local daily = d.dailyRewards
	if daily and (daily.claimedAt or 0) + Daily.COOLDOWN_SECONDS <= now then
		report("daily reward", ask(Remotes.DailyRewardAction, "Claim"))
	end
	if (d.offlineCash or 0) > 0 then
		Remotes.OfflineCashAction:FireServer("Claim")
	end
end
every(CLAIM_EVERY, function()
	return claimOn
end, "claim", claimAll)

-- watchdog: a parked body thread cannot report itself
task.spawn(function()
	local warned = 0
	while running do
		task.wait(5)
		if mark ~= "idle" and os.clock() - markAt > 30 and os.clock() - warned > 30 then
			warned = os.clock()
			warn(("[dragons] stuck %ds at: %s"):format(math.floor(os.clock() - markAt), mark))
		end
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Throw Food for Big Dragons", statusBar = true })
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

local Tab = Window:AddTab("Main", "egg")
local Farm = Tab:AddLeftGroupbox("Farm", "target")
local throwToggle, trainToggle

-- Throw and Train share the body: switching one on switches the other off. The SetValue re-enters the other
-- callback with false, which only clears `mode` if it still belongs to that row.
local function setMode(name, state, other)
	if state then
		mode = name
		stats.since, stats.throws = os.clock(), 0
		if other and other.Value then
			other:SetValue(false)
		end
	elseif mode == name then
		mode = nil
		note("stopped")
	end
end

throwToggle = Farm:AddToggle("Throw", {
	Text = "自动投掷",
	Tooltip = "站在码头上每约 5.2 秒投掷一次（服务器上限），总是完美投掷，无过场。",
	Default = false,
	Callback = function(state)
		setMode("throw", state, trainToggle)
	end,
})
Farm:AddToggle("Lucky", {
	Text = "使用幸运投掷",
	Tooltip = "开启自动投掷时使用你已有的幸运投掷（x100 幸运）。从不购买。",
	Default = false,
	Callback = function(state)
		luckyOn = state
	end,
})
Farm:AddToggle("Starlight", {
	Text = "使用我的星光鱼饵",
	Tooltip = "自动投掷开启时，在任何幸运投掷后使用已拥有的星光鱼饵。每次捕获获得你最佳龙的 55-450%",
	Default = false,
	Callback = function(state)
		starOn = state
		if not state and player:GetAttribute("StarlightArmed") then
			Remotes.StarlightBait:FireServer("Disarm") -- hands the armed bait back
		end
	end,
})
trainToggle = Farm:AddToggle("Train", {
	Text = "自动训练",
	Tooltip = "站在自己的哑铃上并接受每个 x2 点击。更高投掷力量能到更深区域。会关闭自动投掷。",
	Default = false,
	Callback = function(state)
		setMode("train", state, throwToggle)
	end,
})
Farm:AddToggle("Toasts", {
	Text = "显示每次捕获",
	Tooltip = "游戏自带的捕获横幅，因为已跳过揭示。",
	Default = true,
	Callback = function(state)
		toastOn = state
	end,
})
toastOn = true -- Default = true does not fire the callback

local Up = Tab:AddLeftGroupbox("Upgrades and rewards", "trending-up")
Up:AddToggle("Upgrade", {
	Text = "自动购买升级",
	Tooltip = "购买最便宜项：下一个哑铃、下一个鱼饵、下一个围栏。仅现金。哑铃和围栏会短暂前往其标志处",
	Default = false,
	Callback = function(state)
		buyOn = state
	end,
})
Up:AddToggle("Claim", {
	Text = "自动领取奖励",
	Tooltip = "图鉴现金、每日任务、星任务、时长礼物、每日奖励和离线现金。任意位置生效。",
	Default = false,
	Callback = function(state)
		claimOn = state
	end,
})

local Pets = Tab:AddRightGroupbox("Pets", "paw-print")
Pets:AddToggle("Equip", {
	Text = "自动装备最佳",
	Tooltip = "背包有东西强于围栏时，放置你收益最高的单位。",
	Default = false,
	Callback = function(state)
		equipOn = state
	end,
})
Pets:AddToggle("Sell", {
	Text = "出售弱宠物",
	Tooltip = "仅在围栏满时出售收益低于最弱已放置的未放置宠物。永久。",
	Default = false,
	Callback = function(state)
		sellOn = state
	end,
})

local rarities = {}
for name in pairs(Config.Rarities) do
	table.insert(rarities, name)
end
table.sort(rarities, function(a, b)
	return Config.Rarities[a].Order < Config.Rarities[b].Order
end)
local keepDefault = {}
for _, name in ipairs(rarities) do
	if Config.Rarities[name].Order >= 6 then -- Mythic and up start protected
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
		local set = ticked(picked)
		table.clear(keepRarity)
		for k in pairs(set) do
			keepRarity[k] = true
		end
	end,
})

local mutationNames, mutationId = {}, {}
for id, m in pairs(Config.Mutations) do
	local label = ("%s x%s"):format(m.DisplayName or id, tostring(m.IncomeMultiplier))
	mutationId[label] = id
	table.insert(mutationNames, label)
end
table.sort(mutationNames)
Pets:AddDropdown("KeepMutations", {
	Text = "永不卖这些突变",
	Values = mutationNames,
	Default = {},
	Multi = true,
	Callback = function(picked)
		local set = ticked(picked)
		table.clear(keepMutation)
		for label in pairs(set) do
			if mutationId[label] then
				keepMutation[mutationId[label]] = true
			end
		end
	end,
})

local Go = Tab:AddRightGroupbox("Go to", "map-pin")
local backPos
local function goTo(name, find)
	if mode then
		note("turn Auto throw / train off first")
		return
	end
	local root = rootPart()
	local pos = find()
	if not (root and pos) then
		note(name == "back" and "nowhere to go back to yet" or "cannot find " .. name)
		return
	end
	backPos = root.Position
	trip = { name = name, pos = pos }
end
Go:AddButton({
	Text = "码头",
	Func = function()
		goTo("the dock", function()
			-- just behind the line: on it, the game opens its own throw screen
			local ok, lane = pcall(function()
				return require(Game.ThrowStage).lane()
			end)
			return ok and lane and Vector3.new(lane.x, lane.floor + DOCK_LIFT, lane.start - 46) or nil
		end)
	end,
})
Go:AddButton({
	Text = "我的权重",
	Func = function()
		goTo("your weights", weightsSpot)
	end,
})
Go:AddButton({
	Text = "我的基地",
	Func = function()
		goTo("your base", function()
			local b = base()
			local s = b and b:FindFirstChild("Spawn")
			return s and s:IsA("BasePart") and s.Position + Vector3.new(0, 3.5, 0) or nil
		end)
	end,
})
Go:AddButton({
	Text = "返回",
	Func = function()
		goTo("back", function()
			return backPos
		end)
	end,
})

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
	local d = save()
	local mins = math.max((t - stats.since) / 60, 1 / 60)
	pcall(Window.SetStatus, Window, {
		{ "Cash", "$" .. short(d and d.coins) },
		{ "Income", "$" .. short(player:GetAttribute("IncomeRate")) .. "/s" },
		{ "Power", tostring(player:GetAttribute("ThrowPower") or "-") },
		{ "Throws", mode == "throw" and ("%d (%.1f/min)"):format(stats.throws, stats.throws / mins) or "-" },
		{ "Last", stats.last },
		{ "Best", stats.best > 0 and ("%s $%s/s"):format(stats.bestName, short(stats.best)) or "-" },
		{ "Sold", stats.sold > 0 and ("%d, $%s"):format(stats.sold, short(stats.soldCash)) or "-" },
		{ "Next buy", buyOn and nextNote or "-" },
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
Window:AddSettingsTab("BigDragons", {})

-- close ----------------------------------------------------------------------
local function stopAll()
	if not running then
		return
	end
	running, mode = false, nil
	pcall(leaveDock) -- also gives the game its throw screen back
	mute(false)
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().bigDragonsStop = nil
end)

getgenv().bigDragonsStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().bigDragonsStop = nil
end
