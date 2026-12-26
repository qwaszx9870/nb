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

	--[[ Tornado for Brainrots -- the fan/tornado game (72833051149233)

		FARM     : score every brainrot standing in every rarity zone, TP to the single
					best one on the whole map, grab it, TeleportHome. Then do it again.

					One per trip, though the carry holds four. Filling it costs a teleport
					per extra brainrot anyway, and every one after the first is picked off a
					list that's no longer sorted by what's best -- so a short trip is both
					quicker and greedier.

					"Best" is BaseMoney x mutation, both read out of the game's own
					ReplicatedStorage.BrainrotData. Spawned brainrots are all Level 1, so
					that product IS the number the billboard shows -- no parsing needed.

					The tornado itself is not automated and doesn't need to be: charging the
					fan is only how the game moves you down the +X corridor, and a CFrame
					does that for free. If a zone ever refuses a grab twice it gets
					blacklisted for the session and the loop drops to the next best -- which
					is how the script discovers your real reach without being told.

		COLLECT  : touches the MoneyCollect.Button of every slot on your plot on a timer.
					Runs on its own thread and never moves the character, so it doesn't
					fight the farm.
		HOLD BEST: keeps the highest-earning brainrot you own equipped. The game rebuilds
					every tool you own each time the inventory changes -- which is once per
					grab -- so this re-equips on a timer rather than once.
		UPGRADE  : BuyUpgrade on the ticked stats. None of them make this loop faster --
					it teleports and it banks after every brainrot -- so this is here for
					playing by hand.
		CHESTS   : opens every owned chest whose timer has run out, then buys the dearest
					chest your money covers. Chest #1 is free with no wait.
		SELL ALL : a button, not a toggle. Empties the inventory for cash -- the farm's
					whole output, so it isn't something to leave running by accident.

		Executor only: the panel is WindUI, fetched with HttpGet, which Studio blocks.
		RightControl rolls it up to a bare Zegion pill, RightAlt hides it outright.
		Stop: getgenv().tornadoRotsStop() ]]

	-- config ---------------------------------------------------------------------
	local LIFT = 6 -- studs above a brainrot to land. The prompt reaches 10 and the models
	-- are a few studs tall, so this is "close enough to grab, not inside the mesh".
	local SETTLE = 4 -- ping multiples to wait after a TP. Raise if grabs fire but nothing
	-- lands: the prompt's range check runs against where the SERVER thinks you are.
	local GRAB_TIMEOUT = 2 -- give up on one brainrot. A grab that lands does so in 0.3-0.8s,
	-- so this is generous -- and it wants to stay small, because a refusal is ambiguous
	-- (full carry? lost race? gated zone?) and this is what each ambiguous one costs.
	local CONFIRM_GRACE = 0.6 -- seconds to let the inventory catch up after a brainrot
	-- vanishes. The model disappearing and the inventory entry appearing are two different
	-- round trips; read the count too early and your own grab looks like someone else's.
	local ZONE_STRIKES = 2 -- timeouts in one zone before it's skipped for the session
	local BANK_SETTLE = 0.8 -- seconds after TeleportHome before the next TP. The server
	-- moves you; teleporting straight back out races that and you land at home.
	local IDLE = 1 -- seconds between cycles when every zone came up empty

	local COLLECT_EVERY = 5 -- seconds between money sweeps of your plot
	local HOLD_EVERY = 1 -- seconds between re-equips of the best brainrot. It has to repeat:
	-- the game destroys and rebuilds every tool you own each time the inventory changes,
	-- which is once per grab, and that drops whatever was in your hand.
	local UPGRADE_EVERY = 3 -- seconds between upgrade rounds; this one spends money
	local CHEST_EVERY = 10 -- seconds between chest rounds; also spends money

	local STATS = { "CarrySlots", "BlowPower", "Speed" } -- keys BuyUpgrade accepts
	-- None of the three change how fast this script farms -- it teleports, and it banks
	-- after every single brainrot -- so the default is the cheap one. They're here for
	-- playing the game by hand, not for the loop.
	local DEFAULT_STATS = { "Speed" }
	local CHESTS = 6 -- ChestModule.Chests is 1..6, cheapest first
	local KEY_TOGGLE = Enum.KeyCode.RightControl

	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local player = Players.LocalPlayer
	local ping = game:GetService("Stats").Network.ServerStatsItem["Data Ping"]

	if getgenv and getgenv().tornadoRotsStop then
		getgenv().tornadoRotsStop() -- re-running must not stack a second panel/loop
	end

	local TeleportHome = ReplicatedStorage:WaitForChild("TeleportHome")
	local BuyUpgrade = ReplicatedStorage:WaitForChild("UpgradeEvents"):WaitForChild("BuyUpgrade")
	local BuyChest = ReplicatedStorage:WaitForChild("BuyChest")
	local OpenChest = ReplicatedStorage:WaitForChild("OpenChest")
	local BrainrotSellEvent = ReplicatedStorage:WaitForChild("BrainrotSellEvent")
	local PlayerSaves = ReplicatedStorage:WaitForChild("PlayerSaves")
	local uid = tostring(player.UserId)

	-- The game's own price table. 100+ brainrots and every update adds more, so requiring
	-- it beats copying it; a name that isn't in it scores 0 and sorts last rather than
	-- blocking the sweep.
	local data
	pcall(function()
		data = require(ReplicatedStorage.BrainrotData)
	end)

	-- Verbatim from BrainrotData, and duplicated on purpose: it's seven numbers that decide
	-- the whole ranking, and the require above is the one thing here that can come back nil.
	-- The live table wins when it loads, so an update that adds a mutation still lands.
	local MUT = (data and data.MutationMultipliers)
		or { Normal = 1, Gold = 2, Diamond = 5, Rainbow = 10, Lava = 20, Galaxy = 40, Hacker = 250 }

	local BASE = {}
	for _, b in ipairs(data and data.Brainrots or {}) do
		BASE[b.Name] = b.BaseMoney
	end

	local say = function() end -- replaced by the panel below

	-- world ----------------------------------------------------------------------
	local function hrp()
		local char = player.Character or player.CharacterAdded:Wait()
		return char:WaitForChild("HumanoidRootPart", 10)
	end

	-- Teleport is instant client-side; the server needs a round trip or two before it
	-- agrees you're there, and streaming leaves you paused with nothing loaded around you.
	local function tp(pos)
		local root = hrp()
		if not root then
			return false
		end
		root.CFrame = typeof(pos) == "Vector3" and CFrame.new(pos) or pos
		task.wait((ping:GetValue() * SETTLE) / 1000)
		while player.GameplayPaused do
			task.wait(0.1)
		end
		return true
	end

	-- Found by shape, not by path: every rarity folder is workspace.Spawners.SpawnPlace<X>,
	-- so a new zone in an update joins the rotation with no edit here. Positions aren't
	-- written down anywhere in this file for the same reason -- we TP to the brainrot we
	-- picked, never to a zone centre.
	local function zones()
		local fold = workspace:FindFirstChild("Spawners")
		local out = {}
		if fold then
			for _, z in ipairs(fold:GetChildren()) do
				local rarity = z.Name:match("^SpawnPlace(.+)$")
				if rarity then
					table.insert(out, { name = rarity, fold = z })
				end
			end
		end
		return out
	end

	local function stats()
		local all = PlayerSaves:FindFirstChild("PlayerStats")
		return all and all:FindFirstChild(uid)
	end

	local function money()
		local mine = stats()
		local m = mine and mine:FindFirstChild("Money")
		return m and m.Value or 0
	end

	local function ownPlot()
		local plots = workspace:FindFirstChild("Plots")
		for _, plot in ipairs(plots and plots:GetChildren() or {}) do
			if tonumber(plot:GetAttribute("Owner")) == player.UserId then
				return plot
			end
		end
		return nil
	end

	-- farm -----------------------------------------------------------------------
	-- Mutation is a prefix on the model's own name -- "Gold Trippi Troppi", "Lava Tung
	-- Sahur" -- which is how the placed ones read in a dump and how the spawned ones read
	-- too. There's no Mutation attribute on these models to ask instead.
	--
	-- Spawned brainrots are all Level 1, so BaseMoney x mutation is exactly the number on
	-- their billboard. Nothing here needs the billboard to have streamed in.
	local function strip(name)
		for mutation, mult in pairs(MUT) do
			if mutation ~= "Normal" and name:sub(1, #mutation + 1) == mutation .. " " then
				return name:sub(#mutation + 2), mult
			end
		end
		return name, 1
	end

	do
		local plain, one = strip("Trippi Troppi")
		assert(plain == "Trippi Troppi" and one == 1, "a plain name is left alone")
		local base, mult = strip("Gold Trippi Troppi")
		assert(base == "Trippi Troppi" and mult == MUT.Gold, "a prefix comes off and brings its multiplier")
		assert(strip("Goldfish Gustavo") == "Goldfish Gustavo", "the prefix has to be a whole word")
	end

	local function worth(name)
		local base, mult = strip(name)
		return (BASE[base] or 0) * mult -- unknown name scores 0 and sorts last, never blocks
	end

	-- Every brainrot standing in every zone we're still allowed in, best first. One flat
	-- list on purpose: the point of the farm is "the best thing on the map", and a
	-- per-zone rotation would walk past a Galaxy in Rare to work an empty Ancient.
	local function candidates(skip)
		local out = {}
		for _, zone in ipairs(zones()) do
			if not skip[zone.name] then
				for _, model in ipairs(zone.fold:GetChildren()) do
					if model:IsA("Model") then
						-- home is kept so a stale entry can be told from a live one. "Still
						-- has a parent" is not the same question: a brainrot that's been
						-- picked up is reparented, not destroyed, so it stays truthy while
						-- being unpickable -- and firing at it costs the whole GRAB_TIMEOUT.
						table.insert(out, { model = model, home = zone.fold, zone = zone.name, worth = worth(model.Name) })
					end
				end
			end
		end
		-- Scored once up front, not inside the comparator: a sort calls its comparator far
		-- more often than it has elements.
		table.sort(out, function(a, b)
			return a.worth > b.worth
		end)
		return out
	end

	-- The prompt hangs off whichever part the model calls its own -- Mesh, a union, a plain
	-- Part -- so a recursive search beats naming the path, and it doubles as the streaming
	-- check: no prompt yet means the model hasn't loaded, not that it can't be picked up.
	-- How many brainrots you own. It only ever climbs -- this is the permanent inventory,
	-- not a carry -- which is exactly what makes it a clean confirmation: one more entry
	-- than a moment ago means the server awarded THIS grab to YOU.
	local function owned()
		local all = PlayerSaves:FindFirstChild("BrainrotsInventory")
		local mine = all and all:FindFirstChild(uid)
		return mine and #mine:GetChildren() or 0
	end

	-- Four outcomes. The trip ends on three of them -- only "skip" walks on to another
	-- brainrot -- because anything that could have put something in your hands has to be
	-- followed by a bank, whether or not we managed to prove it did.
	--
	--   "got"      the inventory grew. Ours, definitely.
	--   "gone"     the model left its folder but the count hasn't moved. Either someone
	--              beat us to it, or our own pickup just hasn't replicated yet -- and the
	--              two are indistinguishable, so it's treated as ours for banking purposes
	--              and as nobody's fault for blacklisting purposes.
	--   "refused"  timed out with the model still standing there. Nobody took it and we
	--              didn't get it: the server refused US. The only reading that earns a
	--              zone a strike.
	--   "skip"     no prompt or no part yet -- it hasn't streamed in. Try the next one.
	local function grab(entry, alive)
		local model = entry.model
		local part = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
		local prompt = model:FindFirstChildWhichIsA("ProximityPrompt", true)
		if not (part and prompt) then
			return "skip"
		end

		local home, started, before = entry.home, os.clock(), owned()
		tp(part.Position + Vector3.new(0, LIFT, 0))

		-- fireproximityprompt returns nothing useful, and the model leaving the folder only
		-- says SOMEONE got it. The inventory going up is the one signal that says we did.
		local deadline = os.clock() + GRAB_TIMEOUT
		repeat
			pcall(fireproximityprompt, prompt)
			task.wait()
		until owned() > before or model.Parent ~= home or os.clock() > deadline or not alive()

		-- The model disappears on the tick the server accepts the grab; the inventory child
		-- has to replicate before we can see it. Reading the count in that gap is how a
		-- perfectly good grab gets misread as a race we lost, so give it a moment.
		if model.Parent ~= home then
			local grace = os.clock() + CONFIRM_GRACE
			while owned() <= before and os.clock() < grace do
				task.wait()
			end
		end

		if owned() > before then
			print(("[tornado] %s in %.1fs"):format(model.Name, os.clock() - started))
			return "got"
		end
		return model.Parent == home and "refused" or "gone"
	end

	local function bank()
		TeleportHome:FireServer()
		task.wait(BANK_SETTLE)
	end

	local farming, gen = false, 0

	local function setFarming(on)
		if on == farming then
			return
		end
		farming = on
		if not on then
			say("idle")
			return
		end

		gen += 1
		local mine = gen
		-- Bumping gen retires the previous thread; alive() is how the cycle and the grab
		-- deep inside it find out, instead of running on against a loop we've turned off.
		local function alive()
			return farming and gen == mine
		end

		-- One brainrot per trip. The carry holds more, but filling it means a teleport per
		-- extra brainrot anyway plus a rescan that's no longer looking at the best one on
		-- the map -- so grab the best, go home, look again. Shorter loop, better picks.
		task.spawn(function()
			local strikes, skip, banked = {}, {}, 0

			while alive() do
				local ok, err = pcall(function()
					local list = candidates(skip)
					if #list == 0 then
						say(("nothing to grab - %d banked"):format(banked))
						task.wait(IDLE)
						return
					end

					for _, entry in ipairs(list) do
						if not alive() then
							return
						end
						-- Still where we found it? Other players are working the same zones,
						-- so an entry sorted a moment ago may already be gone. Skipping is
						-- free; not skipping costs a GRAB_TIMEOUT on a prompt nobody wins.
						if entry.model.Parent == entry.home then
							say(("%s - %s - %d banked"):format(entry.zone, entry.model.Name, banked))
							local got = grab(entry, alive)

							if got == "refused" then
								-- Nobody took it and we didn't get it, so it isn't a race --
								-- it's the zone. Two readings before writing a whole rarity
								-- tier off for the session.
								local n = (strikes[entry.zone] or 0) + 1
								strikes[entry.zone] = n
								if n >= ZONE_STRIKES then
									skip[entry.zone] = true
									warn(("[tornado] %s refuses grabs - skipping it"):format(entry.zone))
									say(("%s out of reach - dropping a tier"):format(entry.zone))
								end
								return -- rescan: the map moved on while we sat on a prompt
							elseif got ~= "skip" then
								-- "got" or "gone". Bank on both: "gone" may well BE ours with
								-- the confirmation still in flight, and going home with empty
								-- hands costs one teleport, while carrying on with full ones
								-- costs every grab after it. One brainrot per trip is the
								-- whole point, so the trip ends here either way.
								if got == "got" then
									strikes[entry.zone], banked = nil, banked + 1
								end
								bank()
								return -- rescan: the best on the map has changed by now
							end
							-- "skip": hasn't streamed in, nothing happened, nothing to bank.
							-- Fall through and take the next best instead.
						end
					end
				end)
				if not ok then
					warn("[tornado]", err) -- brainrots vanish mid-cycle; a dead model throws
				end
				task.wait()
			end
		end)
	end

	-- boosts ---------------------------------------------------------------------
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
	local upgrader = { on = false, gen = 0 }
	local chester = { on = false, gen = 0 }
	local holder = { on = false, gen = 0 }
	local pickedStats = DEFAULT_STATS

	-- Your inventory, best first. FinalMoney is the server's own per-second figure for that
	-- exact brainrot -- level and mutation already in it -- so it beats re-deriving from
	-- ModelName, which is only the fallback for an entry the server hasn't filled in yet.
	local function bestOwned()
		local all = PlayerSaves:FindFirstChild("BrainrotsInventory")
		local mine = all and all:FindFirstChild(uid)
		local best, top = nil, -1
		for _, entry in ipairs(mine and mine:GetChildren() or {}) do
			local final = entry:FindFirstChild("FinalMoney")
			local model = entry:FindFirstChild("ModelName")
			local score = (final and final.Value) or (model and worth(model.Value)) or 0
			if score > top then
				best, top = entry, score
			end
		end
		return best, top
	end

	-- Tools are matched by the BrainrotID attribute the game stamps on them, not by name:
	-- two Gold Meowls are two different brainrots with the same tool name, and only the id
	-- says which one is the good one.
	local function holdBest()
		local char = player.Character
		local humanoid = char and char:FindFirstChildOfClass("Humanoid")
		local entry = bestOwned()
		if not (humanoid and entry) then
			return
		end
		for _, where in ipairs({ char, player:FindFirstChild("Backpack") }) do
			for _, tool in ipairs(where and where:GetChildren() or {}) do
				if tool:IsA("Tool") and tool:GetAttribute("BrainrotID") == entry.Name then
					if tool.Parent ~= char then -- already in hand: re-equipping only flickers it
						humanoid:EquipTool(tool)
					end
					return
				end
			end
		end
	end

	-- No remote for this one, so the touch has to be forged. The part that matters is
	-- Plots.<n>.<slot>.MoneyCollect.BUTTON, not MoneyCollect itself -- the dump flags the
	-- child as the one carrying a TouchTransmitter and the parent as carrying nothing, so
	-- touching the parent is a no-op that looks exactly like a broken toggle.
	--
	-- 0 is touch-began and 1 is touch-ended, in that order. firetouchinterest fires the
	-- server's handler directly and doesn't care where the character is, which is what lets
	-- this run while the farm is teleporting around the map.
	local function collect()
		local plot, char = ownPlot(), player.Character
		local head = char and char:FindFirstChild("Head")
		if not (plot and head and firetouchinterest) then
			return
		end
		for _, slot in ipairs(plot:GetChildren()) do
			local pad = tonumber(slot.Name) and slot:FindFirstChild("MoneyCollect")
			local button = pad and pad:FindFirstChild("Button")
			if button then
				pcall(function()
					firetouchinterest(head, button, 0)
					task.wait()
					firetouchinterest(head, button, 1)
				end)
			end
		end
	end

	-- Owned chests carry their own OpenTime, a unix timestamp, and open by instance name.
	-- Buying picks the dearest one the money covers: prices climb per purchase and live on
	-- PlayerStats as Price1..Price6, so this is always the best chest available right now.
	local function chests()
		local owned = PlayerSaves:FindFirstChild("Chests")
		owned = owned and owned:FindFirstChild(uid)
		for _, chest in ipairs(owned and owned:GetChildren() or {}) do
			local ready = chest:FindFirstChild("OpenTime")
			if ready and ready.Value <= os.time() then
				OpenChest:FireServer(chest.Name)
				task.wait(0.2)
			end
		end

		local mine, cash = stats(), money()
		for i = CHESTS, 1, -1 do
			local price = mine and mine:FindFirstChild("Price" .. i)
			if price and price.Value <= cash then
				BuyChest:FireServer(i) -- one arg only; a second one is the Robux path
				return
			end
		end
	end

	-- gui ------------------------------------------------------------------------
	-- Topbar, icon, bubble, live game name and the shade all live in panel.lua, so a
	-- restyle is one file and not seventeen. Fetched here rather than installed by the
	-- loader, so this file still pastes and runs on its own.
	local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
	local panel = loadstring(game:HttpGet(PANEL_URL))()

	local Window = panel({
		game = "Tornado for Brainrots", -- fallback until the live name lands
		folder = "TornadoRots", -- unchanged: renaming it orphans configs already saved in-game
		size = UDim2.fromOffset(440, 380),
		key = KEY_TOGGLE,
	})
	if not Window then
		return -- panel.lua already said why
	end

	local Tab = Window:Tab({ Title = "主功能", Icon = "solar:tornado-bold" })
	local Farm = Tab:Section({ Title = "刷取", Icon = "solar:box-bold", Box = true, BoxBorder = true, Opened = true })
	local Extra = Tab:Section({ Title = "其他", Icon = "solar:double-alt-arrow-up-bold", Box = true, BoxBorder = true, Opened = true })

	Farm:Toggle({
		Title = "自动刷取",
		Desc = "Best brainrot on the map, then TeleportHome once the carry is full",
		Value = false,
		Callback = setFarming, -- :Set() re-fires this, and setFarming is re-entrant
	})

	Farm:Button({ Title = "传送到最佳", Callback = function()
		local best = candidates({})[1]
		if not best then
			say("no brainrots spawned")
			return
		end
		local part = best.model.PrimaryPart or best.model:FindFirstChildWhichIsA("BasePart", true)
		if part then
			say(("%s - %s"):format(best.zone, best.model.Name))
			tp(part.Position + Vector3.new(0, LIFT, 0))
		end
	end })

	Farm:Button({ Title = "传送回家", Callback = bank })

	Extra:Toggle({
		Title = "自动收取",
		Desc = "Touches every MoneyCollect on your plot; doesn't move you",
		Value = false,
		Callback = function(v)
			collector.on = v
			if v then
				every(collector, COLLECT_EVERY, collect)
			end
		end,
	})

	Extra:Toggle({
		Title = "保持最佳",
		Desc = "Keeps the highest FinalMoney brainrot you own equipped, and re-equips it",
		Value = false,
		Callback = function(v)
			holder.on = v
			if v then
				-- Only announced when the best actually changes: this ticks once a second and
				-- would otherwise sit on top of whatever the farm is saying.
				local held
				every(holder, HOLD_EVERY, function()
					local entry, score = bestOwned()
					if entry and entry.Name ~= held then
						local name = entry:FindFirstChild("DisplayName") or entry:FindFirstChild("ModelName")
						held = entry.Name
						say(("holding %s ($%d/s)"):format(name and name.Value or entry.Name, score))
					end
					holdBest()
				end)
			end
		end,
	})

	Extra:Dropdown({
		Title = "统计",
		Desc = "What Auto Upgrade buys. None of them speed the farm up -- it always banks after one.",
		Values = STATS,
		Value = DEFAULT_STATS,
		Multi = true,
		AllowNone = true,
		Callback = function(values)
			pickedStats = values
		end,
	})

	Extra:Toggle({
		Title = "自动升级",
		Desc = "BuyUpgrade on the ticked stats; the server refuses what you can't afford",
		Value = false,
		Callback = function(v)
			upgrader.on = v
			if v then
				every(upgrader, UPGRADE_EVERY, function()
					for _, stat in ipairs(pickedStats) do
						BuyUpgrade:FireServer(stat, 1)
					end
				end)
			end
		end,
	})

	Extra:Toggle({
		Title = "自动开箱",
		Desc = "Opens whatever's ready, then buys the dearest chest your money covers",
		Value = false,
		Callback = function(v)
			chester.on = v
			if v then
				every(chester, CHEST_EVERY, chests)
			end
		end,
	})

	Extra:Button({
		Title = "全部出售",
		Desc = "Empties the inventory for cash",
		Callback = function()
			BrainrotSellEvent:FireServer("SellAll")
			say("sold everything in the inventory")
		end,
	})

	local line = Farm:Paragraph({ Title = "状态", Desc = "idle" })
	say = function(msg)
		line:SetDesc(msg)
	end

	-- close ----------------------------------------------------------------------
	local function stopAll()
		collector.on, upgrader.on, chester.on, holder.on = false, false, false, false
		setFarming(false)
	end

	Window:OnDestroy(function()
		stopAll()
		getgenv().tornadoRotsStop = nil
	end)

	getgenv().tornadoRotsStop = function()
		stopAll()
		pcall(function()
			Window:Destroy()
		end)
		getgenv().tornadoRotsStop = nil
	end
