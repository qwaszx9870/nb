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

--[[ Turret Defense -- roll, buy, place and upgrade turrets, run the waves, all off the wire (100641654440407)

     ROLL    : fires the lever's own RandomizerRoll remote and buys whatever the reply lists that
               is worth a slot. Rolling costs nothing (probed), only the buy does, so this never
               walks to the lever. "Worth a slot" = there is room for it on your plot, or (Replace
               on) it out-damages your weakest placed turret by SWAP_MARGIN. "Buy these rarities"
               narrows that to the rarities you tick (all ticked by default).
     PLACE   : puts every unplaced turret on a spot the game's own PlacementValidator accepts --
               the same module the server checks with, so a spot it approves is one the server
               approves. No camera, no cursor, no character movement.
     REPLACE : removes the weakest placed turret for a better one. Off by default: RemoveItemEvent
               was never probed. The first swap checks the turret came back to your inventory and
               switches itself off if it did not.
     WAVES   : Auto Wave starts the run when it is stopped and turns on the game's own server-side
               auto-wave (turned back off when you stop). Speed 1x/2x; 3x is a product, not wired.
     UPGRADE : Rolls, Luck and Plot use the game's own cost tables. Turrets buys levels 5 at a time
               (the server takes exactly 1 or 5) at the game's exact price, best damage-per-cash first.
     SWORD   : equips your best sword and fires SwordHitEvent at a rate you set while a run is on.
               The server doesn't hold it to the client's ~0.7s swing (probed at 11/s).
     CRATES  : opens each crate when its timer ends (the server rechecks the timer) and refills free
               slots with the best ticked type you can pay for. Swords feed Auto Sword and the Index.
     CLAIM   : Index milestones (permanent Damage / Cash / XP / Luck), the daily reward, the free offline
               reward. Buy-for-Index also buys a turret you have never owned, since the turret
               milestones count discoveries.

     Probed and dead: OpenCrate before the timer, UpgradeTurret with any amount but 1 or 5,
     PurchaseTurret (no answer), repeat daily / offline / tutorial claims (deduped or pay nothing).
     Not wired on purpose: PromptSkipTimer (crate skip), the teaser turret (slot 7, dev product
     3709853791), SetWaveSpeed(3) (Owns3xSpeed), AdminActionEvent, TravelToWorld (swaps your save slot).

     RightControl rolls it up to a bare Zegion pill, RightAlt hides it outright.
     Stop: getgenv().turretDefenseStop() ]]

-- config ---------------------------------------------------------------------
-- The roll gap walks DOWN from a safe value: a call inside the server's cooldown is
-- dropped with no reply, which reads as "no reply" below and backs the gap off by 1.5x;
-- every reply nudges it 3% lower. It settles just above the real limit.
local ROLL_GAP_START = 1.0
local ROLL_GAP_MIN = 0.25
local ROLL_GAP_MAX = 6
local ROLL_REPLY = 3 -- how long to wait for the roll's reply before calling it dropped

local INVOKE_TIMEOUT = 8 -- InvokeServer has no timeout; give up on it after this long
local CONFIRM = 2.5 -- how long to wait for the world to show a placement / level / removal
local GRID = 4 -- PlacementValidator.GRID_SIZE; the game snaps placements to it
local SLOT_REFRESH = 20 -- re-scan the plot for build slots this often (a plot upgrade may add some)
local INV_REFRESH = 30 -- backstop re-read of the inventory, in case an update was missed
local ARRANGE_EVERY = 10 -- retry placing leftover turrets this often (each try scans the plot's slots)

-- A fresh turret has to beat the weakest placed one by this much before it swaps in.
-- Levels are ignored in the comparison (a level-40 basic vs a new one), so keep it loose.
local SWAP_MARGIN = 1.5
local UPGRADE_GAP = 1 -- seconds between upgrade passes
local UPGRADE_BATCH = 5 -- levels per UpgradeTurret call. The server honours exactly 1 or 5:
-- probed 25 and 100, both silently ignored, no refusal toast either.
local INDEX_EVERY = 30 -- seconds between Index milestone sweeps
local CLAIM_DAILY_EVERY = 600 -- the server answers "Already claimed today" (probed), so this is cheap
local DISCOVER_SPEND = 0.25 -- Buy-for-Index only takes a new turret costing at most this share of your cash
local CRATE_MARGIN = 1.5 -- seconds past a crate's timer before OpenCrate. The server rechecks the
-- timer ("Crate is not ready yet!", probed), so there is nothing to gain by going early.
local CRATE_RETRY = 30 -- seconds before retrying a crate type the server didn't sell
local WAVE_GRACE = 6 -- seconds the run must sit stopped before Auto Wave restarts it. The
-- server's own auto-wave may restart it first, and ToggleWaveState is a toggle -- firing
-- on top of that would stop it again.
local WAVE_SPEED = 2 -- 1 or 2; 3 is a paid product
local SWORD_RATE = 10 -- swings per second. Probed clean at 11/s; higher is untested, and the
-- server sees every one, so raise it only as far as the hits keep counting.
local AFK_EVERY = 60
local BOARD_REFRESH = 1

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().turretDefenseStop then
	getgenv().turretDefenseStop() -- re-running must not stack a second panel or a second loop
end

-- world ----------------------------------------------------------------------
local Events = ReplicatedStorage:WaitForChild("Events", 10)
local Functions = ReplicatedStorage:WaitForChild("Functions", 10)
local Modules = ReplicatedStorage:WaitForChild("Modules", 10)
if not (Events and Functions and Modules) then
	warn("[TurretDefense] no ReplicatedStorage.Events/Functions/Modules -- wrong game, or it hasn't replicated yet")
	return
end

-- These modules are shared with the server, so the prices, cooldowns and the placement
-- rules are the real ones and a balance patch costs nothing.
local function req(name)
	local m = Modules:WaitForChild(name, 5) -- always a timeout; an infinite yield is a hang
	local ok, mod = false, nil
	if m then
		ok, mod = pcall(require, m)
	end
	return ok and mod or nil
end
local Items = req("ItemConfigurations")
local Swords = req("SwordConfigurations") -- optional: without it Auto Sword can't rank swords
local Upg = req("UpgradeConfigurations")
local Valid = req("PlacementValidator")
local Finder = req("TurretModelFinder")
if not (Items and Upg and Valid and Finder) then
	warn("[TurretDefense] a game module didn't load (ItemConfigurations / UpgradeConfigurations / PlacementValidator / TurretModelFinder)")
	return
end

local running = true
local conns, stoppers = {}, {}
local pendingMsg, pendingStats -- drained into the panel on Heartbeat (see gui)
local function say(msg)
	pendingMsg = msg
	print("[TurretDefense] " .. msg)
end

local warned = {}
local function fire(name, ...)
	local r = Events:FindFirstChild(name)
	if not r then
		if not warned[name] then
			warned[name] = true
			warn("[TurretDefense] no remote '" .. name .. "' -- the game renamed it")
		end
		return false
	end
	return (pcall(r.FireServer, r, ...))
end

-- pcall does not bound a yield, so an invoke that never returns would park the caller
-- forever. Fire it on its own thread and stop waiting on a clock. Returns ok and the
-- packed reply (reply[1] is pcall's ok, the server's returns follow).
local function invoke(remote, ...)
	if not remote then
		return false
	end
	local args, done, out = table.pack(...), false, nil
	task.spawn(function()
		out = table.pack(pcall(remote.InvokeServer, remote, table.unpack(args, 1, args.n)))
		done = true
	end)
	local deadline = os.clock() + INVOKE_TIMEOUT
	while not done and os.clock() < deadline do
		task.wait()
	end
	if not done then
		say(remote.Name .. " never answered in " .. INVOKE_TIMEOUT .. "s -- carrying on without it")
		return false
	end
	return out[1], out
end

local SUFFIX = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }
local function fmt(n)
	local i = 1
	while math.abs(n) >= 1000 and i < #SUFFIX do
		n /= 1000
		i += 1
	end
	if i == 1 then
		return tostring(math.floor(n))
	end
	return ("%.2f%s"):format(n, SUFFIX[i])
end
assert(fmt(999) == "999", "under a thousand prints whole")
assert(fmt(1500) == "1.50K", "thousands take the K suffix")

local function cash()
	local ls = player:FindFirstChild("leaderstats")
	local v = ls and (ls:FindFirstChild("Cash") or ls:FindFirstChild("Money"))
	return v and v.Value or 0
end

local function myPlot()
	local plots = workspace:FindFirstChild("Plots")
	if plots then
		for _, p in ipairs(plots:GetChildren()) do
			if p:GetAttribute("OwnerId") == player.UserId then
				return p
			end
		end
	end
	return nil
end

-- Damage per second at level 1. Dynamic-damage turrets (Damage = 0, a multiplier on the
-- rest of your defence) can't be scored from the config, so they rank by price.
-- ponytail: levels and modifiers are ignored, add them if the swap ever misjudges.
local function score(id)
	local c = Items[id]
	if not c then
		return 0
	end
	if (c.Damage or 0) > 0 then
		return c.Damage / math.max(c.FireRate or 1, 0.05)
	end
	return c.Price or 0
end
assert(score("Basic Turret") < score("Tesla"), "a stronger turret scores higher")

-- inventory ------------------------------------------------------------------
-- InventoryUpdated carries the whole map (the game's own PlacementHandler replaces its copy
-- with it), so the mirror is a straight assignment and never needs a per-item patch.
local inv, invAt = {}, 0
local function refreshInv()
	local ok, out = invoke(Functions:FindFirstChild("GetInventory"))
	if ok and type(out[2]) == "table" then
		inv = out[2]
	end
	invAt = os.clock()
end
table.insert(
	conns,
	Events:WaitForChild("InventoryUpdated").OnClientEvent:Connect(function(map)
		if type(map) == "table" then
			inv = map
			invAt = os.clock()
		end
	end)
)

-- placement ------------------------------------------------------------------
local slotCache = { plot = nil, at = 0, list = {} }
local function slotsOf(plot)
	if slotCache.plot ~= plot or os.clock() - slotCache.at > SLOT_REFRESH or #slotCache.list == 0 then
		local list = {}
		for _, d in ipairs(plot:GetDescendants()) do
			if d:IsA("BasePart") and d.Name == "Slot" then
				table.insert(list, d)
			end
		end
		slotCache = { plot = plot, at = os.clock(), list = list }
	end
	return slotCache.list
end

-- The game's ghost math, done over every grid cell of every build slot instead of under a
-- cursor. Validate takes the PlacementBox's CFrame; the server is sent the PRIMARY part's,
-- which is the same thing only when the box is the primary part -- so carry the offset.
local function findSpot(plot, id)
	local model = Finder.find(id)
	local box = model and model:FindFirstChild("PlacementBox")
	if not (box and box:IsA("BasePart")) then
		return nil
	end
	local size = box.Size
	local rel = model.PrimaryPart and box.CFrame:ToObjectSpace(model.PrimaryPart.CFrame) or CFrame.new()
	local slots = slotsOf(plot)
	for _, s in ipairs(slots) do
		local ss = s.Size
		for gx = 0, math.max(0, ss.X - size.X), GRID do
			for gz = 0, math.max(0, ss.Z - size.Z), GRID do
				local cf = s.CFrame * CFrame.new(gx + size.X / 2 - ss.X / 2, ss.Y / 2 + size.Y / 2, gz + size.Z / 2 - ss.Z / 2)
				if Valid.validate(plot, cf, size, slots) then
					return cf * rel
				end
			end
		end
	end
	return nil
end

local function placedList(plot)
	local out = {}
	for _, m in ipairs(plot:GetChildren()) do
		if m:IsA("Model") and m:GetAttribute("IsPlacedItem") then
			local ok, id = pcall(Finder.getItemId, m)
			id = ok and id or m.Name
			table.insert(out, { model = m, id = id, score = score(id) })
		end
	end
	return out
end

local function worstPlaced(plot)
	local worst
	for _, t in ipairs(placedList(plot)) do
		if not worst or t.score < worst.score then
			worst = t
		end
	end
	return worst
end

local function bestUnplaced()
	local best, bestScore = nil, -1
	for id, n in pairs(inv) do
		if type(n) == "number" and n > 0 and Items[id] and score(id) > bestScore then
			best, bestScore = id, score(id)
		end
	end
	return best
end

local placedTotal = 0
local function placeAt(plot, id, cf)
	local before = #placedList(plot)
	fire("PlaceItemEvent", id, cf, plot)
	local deadline = os.clock() + CONFIRM
	while os.clock() < deadline do
		if #placedList(plot) > before then
			inv[id] = math.max(0, (inv[id] or 1) - 1)
			placedTotal += 1
			return true
		end
		task.wait()
	end
	return false
end

local function placePass(plot, alive)
	local ids = {}
	for id, n in pairs(inv) do
		if type(n) == "number" and n > 0 and Items[id] then
			table.insert(ids, id)
		end
	end
	table.sort(ids, function(a, b)
		return score(a) > score(b)
	end)
	for _, id in ipairs(ids) do
		for _ = 1, inv[id] or 0 do
			if not alive() then
				return
			end
			local cf = findSpot(plot, id)
			if not cf then
				break -- no room for this footprint; a smaller turret may still fit
			end
			if not placeAt(plot, id, cf) then
				say("the server refused a placement of " .. id)
				break
			end
		end
	end
end

local replaceOn, replaceBroken = false, false
local function swapOut(worst)
	local before = inv[worst.id] or 0
	fire("RemoveItemEvent", worst.model)
	local deadline = os.clock() + CONFIRM
	while os.clock() < deadline and (worst.model.Parent ~= nil or (inv[worst.id] or 0) <= before) do
		task.wait()
	end
	if worst.model.Parent ~= nil then
		say("the server refused to remove " .. worst.id)
		return false
	end
	if (inv[worst.id] or 0) <= before then
		replaceBroken = true
		say("removing a turret did not return it to your inventory -- Replace is switched off for this session")
		return false
	end
	return true
end

-- Place what fits; then, with Replace on, trade the weakest placed turret for the best
-- unplaced one while the margin holds. Capped so one pass can't churn the whole plot.
local arrangedAt = 0
local function arrange(plot, alive)
	arrangedAt = os.clock()
	placePass(plot, alive)
	if not replaceOn or replaceBroken then
		return
	end
	for _ = 1, 8 do
		if not alive() then
			return
		end
		local best, worst = bestUnplaced(), worstPlaced(plot)
		if not (best and worst and score(best) >= score(worst.id) * SWAP_MARGIN) then
			return
		end
		if not swapOut(worst) then
			return
		end
		placePass(plot, alive)
	end
end

-- roll -----------------------------------------------------------------------
local rollReply
table.insert(
	conns,
	Events:WaitForChild("RandomizerRoll").OnClientEvent:Connect(function(results)
		rollReply = results or false -- a nil reply is the server saying no
	end)
)

local rollGap = ROLL_GAP_START
local rolls, buys, spent = 0, 0, 0
local function rollOnce(alive)
	rollReply = nil
	fire("RandomizerRoll")
	local deadline = os.clock() + ROLL_REPLY
	while rollReply == nil and os.clock() < deadline and alive() do
		task.wait()
	end
	if not rollReply then
		rollGap = math.min(ROLL_GAP_MAX, rollGap * 1.5)
		return nil
	end
	rollGap = math.max(ROLL_GAP_MIN, rollGap * 0.97)
	rolls += 1
	return rollReply
end

local function candidates(res, plot)
	local out = {}
	for i = 1, math.min(plot:GetAttribute("Rolls") or 1, 6) do
		local id = res[i]
		if type(id) == "string" and id ~= "" and id ~= "Bonus" and Items[id] then
			table.insert(out, { slot = i, id = id, score = score(id) })
		end
	end
	table.sort(out, function(a, b)
		return a.score > b.score
	end)
	return out
end

-- index ----------------------------------------------------------------------
-- The Index pays permanent Damage / Cash / XP / Luck boosts for milestones ("discover 15
-- turrets"). Discovered is the set of turrets you have owned, so the cheap way to the
-- turret milestones is to buy each new kind once.
local IC = req("IndexConfig") -- optional: without it Auto Claim skips the Index
local indexData, indexAt = nil, 0
local function refreshIndex()
	local ok, out = invoke(Functions:FindFirstChild("GetIndexData"))
	if ok and type(out[2]) == "table" then
		indexData = out[2]
	end
	indexAt = os.clock()
end
local function undiscovered(id)
	if not indexData or type(indexData.Discovered) ~= "table" then
		return false
	end
	return not indexData.Discovered[Finder.getBaseName(id)]
end
local function discoveredCount()
	local n = 0
	for _ in pairs(indexData and indexData.Discovered or {}) do
		n += 1
	end
	return n
end

-- The roll's own rarity table: which rarity each turret rolls as, and how likely it is. A variant
-- ("Flame Tesla") rolls as its base turret's rarity. ponytail: a turret in no rarity (the shop-only
-- ones) passes the filter, since it can't come out of a roll anyway.
local RC = req("RandomizerConfigurations") -- optional: without it the rarity filter is off
local rarityOf, rarityNames, rarityWanted = {}, {}, {}
for _, r in ipairs(RC and RC.Rarities or {}) do
	table.insert(rarityNames, r.Name)
	rarityWanted[r.Name] = true -- every rarity ticked = buy whatever fits, as before
	for _, t in ipairs(r.Turrets) do
		rarityOf[t] = r.Name
	end
end
local function rarityAllowed(id)
	local r = rarityOf[Finder.getBaseName(id)]
	return r == nil or rarityWanted[r] == true
end

local discoverOn = true -- Buy new turrets for the Index (armed by hand: Value = true doesn't fire the callback)
local function wantIt(plot, id)
	-- Index discoveries are bought whatever their rarity (they are capped at DISCOVER_SPEND of your cash)
	if discoverOn and undiscovered(id) and (Items[id].Price or 0) <= cash() * DISCOVER_SPEND then
		return true
	end
	if not rarityAllowed(id) then
		return false
	end
	if findSpot(plot, id) then
		return true
	end
	if not replaceOn or replaceBroken then
		return false
	end
	local worst = worstPlaced(plot)
	return worst ~= nil and score(id) >= worst.score * SWAP_MARGIN
end

local function buy(c)
	local price = (Items[c.id].Price or 0) * (player:GetAttribute("IsVIP") and 0.85 or 1)
	if cash() < price then
		return false
	end
	local held = inv[c.id] or 0
	local ok, out = invoke(Events:FindFirstChild("RandomizerPickup"), c.slot)
	if ok and out[2] == true then
		buys += 1
		spent += price
		say("bought " .. c.id .. " for " .. fmt(price))
		-- Placement reads the inventory mirror, and InventoryUpdated can land after the reply.
		-- Wait for the mirror to show the turret; re-read it if the event never comes.
		local deadline = os.clock() + CONFIRM
		while (inv[c.id] or 0) <= held and os.clock() < deadline do
			task.wait()
		end
		if (inv[c.id] or 0) <= held then
			refreshInv()
		end
		return true
	end
	if ok and out[3] then
		say("buy refused: " .. tostring(out[3]))
	end
	return false
end

local function rollPass(alive)
	local plot = myPlot()
	if not plot then
		return "couldn't find your plot"
	end
	if os.clock() - invAt > INV_REFRESH then
		refreshInv()
	end
	if IC and discoverOn and os.clock() - indexAt > INDEX_EVERY then
		refreshIndex()
	end
	local res = rollOnce(alive)
	if not res then
		return nil
	end
	for _, c in ipairs(candidates(res, plot)) do
		if not alive() then
			return nil
		end
		local wasNew = undiscovered(c.id)
		if wantIt(plot, c.id) and buy(c) then
			if wasNew then
				-- self-check: does owning it register as discovered, or only placing it?
				local before = discoveredCount()
				task.wait(0.5)
				refreshIndex()
				say(("new turret %s -- Index discovered %d -> %d"):format(c.id, before, discoveredCount()))
			end
			arrange(plot, alive)
		end
	end
	-- Anything still unplaced (bought with no room, or room freed since) gets another try on a
	-- slow beat, so a turret never waits for the next buy to be placed.
	if os.clock() - arrangedAt > ARRANGE_EVERY and bestUnplaced() then
		arrange(plot, alive)
	end
	return nil
end

-- waves ----------------------------------------------------------------------
-- Same tracking as the game's own HUD: WaveStateChanged's first argument is "a run is on".
-- It doesn't fire on join, so seed from the button's label the HUD sets.
local waveOn, stoppedAt = false, os.clock()
pcall(function()
	local btn = player.PlayerGui.GUI.HUD.Top.Buttons.WaveButton
	local label = btn:FindFirstChild("Name")
	waveOn = label ~= nil and label.Text == "Stop"
end)
table.insert(
	conns,
	Events:WaitForChild("WaveStateChanged").OnClientEvent:Connect(function(state)
		waveOn = state == true
		if not waveOn then
			stoppedAt = os.clock()
		end
	end)
)

local autoSet = false
local function wavePass(alive)
	if not waveOn and os.clock() - stoppedAt > WAVE_GRACE then
		fire("ToggleWaveState")
		local deadline = os.clock() + CONFIRM
		while not waveOn and os.clock() < deadline and alive() do
			task.wait()
		end
		stoppedAt = os.clock() -- refused or not, don't fire again for another grace period
	end
	return nil
end

-- sword ----------------------------------------------------------------------
-- SwordHitEvent carries only the tool: the server picks what gets hit. The client fires it
-- once per ~0.7s swing animation, but the server doesn't hold it to that (probed: 30 fires
-- at 11/s all counted, 36 enemy hits from 30 swings), so the swing rate is ours to set.
local weapons, equippedName = {}, nil
local function setWeapons(map, equipped)
	if type(map) == "table" then
		weapons = map
	end
	if type(equipped) == "string" then
		equippedName = equipped
	end
end
table.insert(
	conns,
	Events:WaitForChild("WeaponsInventoryUpdated").OnClientEvent:Connect(setWeapons)
)
task.spawn(function()
	local ok, out = invoke(Functions:FindFirstChild("GetWeaponsInventory"))
	if ok then
		setWeapons(out[2], out[3])
	end
end)

local function bestSword()
	local best, bestDmg = nil, -1
	for name, n in pairs(weapons) do
		local c = Swords and Swords[name]
		if type(n) == "number" and n > 0 and c and c.Damage > bestDmg then
			best, bestDmg = name, c.Damage
		end
	end
	return best
end

local function swordTool()
	local char = player.Character
	local pack = player:FindFirstChildOfClass("Backpack")
	local found
	for _, holder in ipairs({ char, pack }) do
		for _, t in ipairs(holder and holder:GetChildren() or {}) do
			if t:IsA("Tool") and t:HasTag("Sword") and (not found or t.Name == equippedName) then
				found = t
			end
		end
	end
	return found
end

local swings = 0
local function swordPass(alive)
	if not waveOn then
		task.wait(0.5) -- nothing to hit between runs
		return nil
	end
	local best = bestSword()
	if best and best ~= equippedName then
		fire("EquipWeapon", best)
		equippedName = best
		task.wait(0.5) -- the server swaps the Tool in; give it a beat
	end
	local tool = swordTool()
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if not (tool and hum) then
		return nil
	end
	if tool.Parent ~= player.Character then
		pcall(hum.EquipTool, hum, tool)
	end
	if fire("SwordHitEvent", tool) then
		swings += 1
	end
	return nil
end

-- upgrades -------------------------------------------------------------------
local reserve = 0 -- cash the upgrade loops leave alone (for turret buys)

local function stepPlotUpgrade(remote, attr, costs, max)
	local plot = myPlot()
	if not plot then
		return nil
	end
	local lv = plot:GetAttribute(attr) or 1
	if lv >= max then
		return attr .. " is maxed"
	end
	local cost = costs[lv]
	if not cost or cash() - reserve < cost then
		return nil
	end
	fire(remote)
	local deadline = os.clock() + CONFIRM
	while plot:GetAttribute(attr) == lv and os.clock() < deadline do
		task.wait()
	end
	return nil
end

-- Cost of n levels starting at level lv, the game's own formula (TurretInfoHandler.canAfford).
-- Probed: 1 level of a 600-price turret cost 300, 5 levels from level 2 cost 2014 -- exact.
local function levelCost(id, lv, n)
	local price = (Items[id] and Items[id].Price) or 100
	local total = 0
	for i = 0, n - 1 do
		total += math.floor(price / 2 * math.pow(1.1, lv + i - 1))
	end
	return total
end
assert(levelCost("Improved Turret", 1, 1) == 300, "level 1 -> 2 costs half the price")
assert(levelCost("Improved Turret", 2, 5) == 2014, "matches the probed cost of five levels")

-- Best damage bought per cash first: score / cost of the next level. ponytail: assumes a level adds a
-- fixed share of base damage; swap in the real curve if the game ever exposes it.
local function turretPass(alive)
	local plot = myPlot()
	if not plot then
		return nil
	end
	local list = placedList(plot)
	for _, t in ipairs(list) do
		t.lv = t.model:GetAttribute("Level") or 1
		t.value = t.score / math.max(levelCost(t.id, t.lv, 1), 1)
	end
	table.sort(list, function(a, b)
		return a.value > b.value
	end)
	for _, t in ipairs(list) do
		if not alive() then
			return nil
		end
		local left = Upg.MaxTurretLevel - t.lv
		local n = left >= UPGRADE_BATCH and UPGRADE_BATCH or 1 -- the server takes exactly 1 or 5
		if left > 0 and cash() - reserve >= levelCost(t.id, t.lv, n) then
			fire("UpgradeTurret", t.model, n)
			local deadline = os.clock() + CONFIRM
			while (t.model:GetAttribute("Level") or 1) == t.lv and os.clock() < deadline do
				task.wait()
			end
		end
	end
	return nil
end

-- crates ---------------------------------------------------------------------
-- Every crate is a sword, and new swords count toward the Index. The timer is the server's
-- (OpenCrate early is refused), so the loop just opens what is ready and refills free slots.
local Crates = req("CrateConfigurations")
local crateWanted = { Basic = true, Volcano = true, Aquamarine = true } -- short timers by default

-- Multi dropdowns hand the callback a list, a map or row tables depending on the WindUI build.
local function ticked(values)
	local set = {}
	for k, v in pairs(values) do
		if type(v) == "string" then
			set[v] = true
		elseif type(v) == "table" and v.Title then
			set[v.Title] = true
		elseif v then
			set[k] = true
		end
	end
	return set
end
assert(ticked({ "Basic" }).Basic and ticked({ Basic = true }).Basic, "list and map forms both tick")
local crateStock, crateTried = {}, {}
if Crates then
	table.insert(
		conns,
		Events:WaitForChild("UpdateCrateStocks").OnClientEvent:Connect(function(map)
			if type(map) == "table" then
				crateStock = map
			end
		end)
	)
end

local function crateSlots(plot)
	local out = {}
	local extras = plot:FindFirstChild("PlotExtras")
	local folder = extras and extras:FindFirstChild("ChestSlots")
	for _, s in ipairs(folder and folder:GetChildren() or {}) do
		local n = tonumber(s.Name:match("^Slot(%d+)$"))
		if n then
			local chest
			for _, m in ipairs(s:GetChildren()) do
				if m:IsA("Model") then
					chest = m
				end
			end
			table.insert(out, { n = n, chest = chest })
		end
	end
	return out
end

local function cratePass(alive)
	local plot = myPlot()
	if not (Crates and plot) then
		return nil
	end
	local free = 0
	for _, s in ipairs(crateSlots(plot)) do
		local c = s.chest
		if c and c.Parent then
			local at, dur = c:GetAttribute("PlacedAt"), c:GetAttribute("TimerDuration")
			if at and dur and os.time() >= at + dur + CRATE_MARGIN then
				fire("OpenCrate", s.n)
				local deadline = os.clock() + CONFIRM
				while c.Parent ~= nil and os.clock() < deadline and alive() do
					task.wait()
				end
			end
		else
			free += 1
		end
	end
	if free == 0 then
		return nil
	end
	local kinds = {}
	for name, cfg in pairs(Crates) do
		if crateWanted[name] then
			table.insert(kinds, { name = name, price = cfg.Price or 0 })
		end
	end
	table.sort(kinds, function(a, b)
		return a.price > b.price -- the best crate you can pay for
	end)
	for _, k in ipairs(kinds) do
		local stock = crateStock[k.name]
		local retryOk = os.clock() - (crateTried[k.name] or -1e9) > CRATE_RETRY
		if (stock == nil and retryOk or (stock or 0) > 0) and cash() - reserve >= k.price then
			fire("PurchaseCrate", k.name)
			crateTried[k.name] = os.clock()
			local deadline = os.clock() + CONFIRM
			local sold = false
			while not sold and os.clock() < deadline and alive() do
				local now = 0
				for _, s in ipairs(crateSlots(plot)) do
					if not (s.chest and s.chest.Parent) then
						now += 1
					end
				end
				sold = now < free
				task.wait()
			end
			if sold then
				say("bought a " .. k.name .. " crate")
			end
			return nil
		end
	end
	return nil
end

-- claims ---------------------------------------------------------------------
-- Milestones are checked with the game's own IsComplete, so a new milestone in a patch is
-- picked up for free. The daily reward and the offline reward are one-shot on the server
-- (probed: a second claim is refused / pays nothing), so a slow beat is plenty.
local claimOn, dailyAt = false, -1e9
table.insert(
	conns,
	Events:WaitForChild("ShowOfflineReward").OnClientEvent:Connect(function()
		if claimOn then
			fire("ClaimOfflineReward") -- the free claim; the 5x version is a product and isn't touched
		end
	end)
)

local function claimPass(alive)
	if IC then
		refreshIndex()
		for _, m in ipairs(IC.Milestones) do
			if not alive() or not indexData then
				return nil
			end
			local claimed = type(indexData.Claimed) == "table" and indexData.Claimed[m.Id]
			local ok, done = pcall(IC.IsComplete, m, indexData)
			if ok and done and not claimed then
				local sent, out = invoke(Functions:FindFirstChild("ClaimIndexReward"), m.Id)
				if sent and out[2] then
					say(("Index %s claimed: +%s%% %s"):format(m.Id, tostring(m.Reward.Percent), m.Reward.Kind))
				end
				task.wait(0.5)
			end
		end
	end
	if os.clock() - dailyAt > CLAIM_DAILY_EVERY then
		dailyAt = os.clock()
		local sent, out = invoke(Events:FindFirstChild("ClaimDailyReward"))
		if sent and out[2] == true then
			say("daily reward claimed")
		end
	end
	return nil
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window = panel({ game = "Turret Defense", folder = "TurretDefense", size = UDim2.fromOffset(520, 440) })
if not Window then
	running = false
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	return
end

-- A looping toggle with its own generation counter: off-then-on inside one delay can't
-- leave the old thread alive, and only the current generation may switch the row off.
local function loopToggle(sec, opts)
	local on, gen, row = false, 0, nil
	local function kill()
		on = false
		gen += 1
		if opts.off then
			opts.off()
		end
	end
	row = sec:Toggle({
		Title = opts.title,
		Desc = opts.desc,
		Value = false,
		Callback = function(state)
			if not state then
				kill()
				return
			end
			on = true
			gen += 1
			local mine = gen
			if opts.on then
				opts.on()
			end
			local function alive()
				return running and on and gen == mine
			end
			task.spawn(function()
				while alive() do
					local ok, why = pcall(opts.body, alive)
					if not ok then
						warn("[TurretDefense] " .. opts.title .. ": " .. tostring(why))
					elseif why and alive() then
						-- the loop asked to stop, with a reason the user should read
						kill()
						pcall(row.Set, row, false)
						say(why)
						return
					end
					task.wait(opts.delay())
				end
			end)
		end,
	})
	table.insert(stoppers, kill)
	return row
end

local Farm = Window:Tab({ Title = "刷取", Icon = "solar:home-2-bold" })
local line = Farm:Paragraph({ Title = "状态", Desc = "idle" })
local board = Farm:Paragraph({ Title = "面板", Desc = "-" })

local rollSec = Farm:Section({ Title = "炮塔", Icon = "solar:refresh-circle-bold", Box = true, BoxBorder = true, Opened = true })
loopToggle(rollSec, {
	title = "Auto Roll & Buy",
	desc = "Rolls from anywhere, buys turrets that fit or beat your weakest, places them",
	on = function()
		rollGap = ROLL_GAP_START
		if next(inv) == nil then
			task.spawn(refreshInv)
		end
	end,
	body = rollPass,
	delay = function()
		return rollGap
	end,
})
rollSec:Toggle({
	Title = "替换较弱炮塔",
	Desc = "Removes your weakest placed turret for a better roll. Untested remove: checks the first swap and turns itself off if the turret was lost",
	Value = false,
	Callback = function(state)
		replaceOn = state
		if state then
			replaceBroken = false
		end
	end,
})

if RC and #rarityNames > 0 then
	local odds = {}
	for _, r in ipairs(RC.Rarities) do
		table.insert(odds, ("%s %.4g%%"):format(r.Name, r.Weight / RC.TotalWeight * 100))
	end
	rollSec:Dropdown({
		Title = "购买这些稀有度",
		Desc = "Rolls keep coming, but only turrets of a ticked rarity are bought. Base odds at Luck 1: " .. table.concat(odds, ", "),
		Values = rarityNames,
		Value = rarityNames,
		Multi = true,
		AllowNone = true,
		Callback = function(picked)
			table.clear(rarityWanted)
			for k in pairs(ticked(picked)) do
				rarityWanted[k] = true
			end
		end,
	})
end
rollSec:Toggle({
	Title = "为图鉴购买新炮塔",
	Desc = "Buys a turret you've never owned when it costs up to a quarter of your cash, even with no room for it and whatever its rarity. The Index pays permanent boosts",
	Value = true,
	Callback = function(state)
		discoverOn = state
	end,
})

local waveSec = Farm:Section({ Title = "波次", Icon = "solar:bolt-circle-bold", Box = true, BoxBorder = true, Opened = true })
waveSec:Dropdown({
	Title = "波速",
	Desc = "3x is a paid product and isn't offered",
	Values = { "1x", "2x" },
	Value = WAVE_SPEED .. "x",
	Callback = function(v)
		local n = ({ ["1x"] = 1, ["2x"] = 2 })[v]
		if n then
			WAVE_SPEED = n
			if autoSet then
				fire("SetWaveSpeed", n)
			end
		end
	end,
})
loopToggle(waveSec, {
	title = "Auto Wave",
	desc = "Starts the run when it is stopped and turns on the game's own auto-wave (off again when you stop)",
	on = function()
		autoSet = true
		fire("SetAutoWave", true)
		fire("SetWaveSpeed", WAVE_SPEED)
	end,
	off = function()
		if autoSet then
			autoSet = false
			fire("SetAutoWave", false) -- server state: it outlives this panel unless told
		end
	end,
	body = wavePass,
	delay = function()
		return 1
	end,
})

local swordSec = Farm:Section({ Title = "剑", Icon = "solar:bolt-circle-bold", Box = true, BoxBorder = true, Opened = true })
swordSec:Input({
	Title = "每秒挥击",
	Desc = "The server counts every swing, faster than you can by hand. 1-30",
	Value = tostring(SWORD_RATE),
	Placeholder = tostring(SWORD_RATE),
	Callback = function(v)
		SWORD_RATE = math.clamp(tonumber(v) or SWORD_RATE, 1, 30)
	end,
})
loopToggle(swordSec, {
	title = "Auto Sword",
	desc = "Equips your best sword and swings it while a run is on. Stand near the enemy path -- range is the server's call",
	body = swordPass,
	delay = function()
		return 1 / SWORD_RATE
	end,
})

local Up = Window:Tab({ Title = "升级", Icon = "solar:arrow-up-bold" })
local upSec = Up:Section({ Title = "花费", Icon = "solar:dollar-bold", Box = true, BoxBorder = true, Opened = true })
upSec:Input({
	Title = "保留这么多现金",
	Desc = "Upgrades never dip below it, so turret buys keep their money. Numbers only",
	Value = "0",
	Placeholder = "0",
	Callback = function(v)
		reserve = math.max(tonumber(v) or 0, 0)
	end,
})
local function upgradeToggle(title, desc, body)
	loopToggle(upSec, {
		title = title,
		desc = desc,
		body = body,
		delay = function()
			return UPGRADE_GAP
		end,
	})
end
upgradeToggle("Upgrade Rolls", "More turrets per roll, at the game's own price for each step", function()
	return stepPlotUpgrade("UpgradeRolls", "Rolls", Upg.RollUpgradeCosts, Upg.MaxRolls)
end)
upgradeToggle("Upgrade Luck", "Better odds per roll, up to the game's max luck level", function()
	return stepPlotUpgrade("UpgradeLuck", "Luck", Upg.LuckUpgradeCosts, Upg.MaxLuck)
end)
upgradeToggle("Upgrade Plot", "Plot health, so waves take longer to break you", function()
	return stepPlotUpgrade("UpgradePlotEvent", "BaseLevel", Upg.PlotUpgradeCosts, Upg.MaxPlotLevel)
end)
upgradeToggle("Upgrade Turrets", "Buys levels 5 at a time where damage per cash is best, at the game's exact price", turretPass)

local Misc = Window:Tab({ Title = "杂项", Icon = "solar:box-bold" })
local crateSec = Misc:Section({ Title = "箱子", Icon = "solar:box-bold", Box = true, BoxBorder = true, Opened = true })
if Crates then
	local kinds = {}
	for name, cfg in pairs(Crates) do
		table.insert(kinds, { name = name, price = cfg.Price or 0 })
	end
	table.sort(kinds, function(a, b)
		return a.price < b.price
	end)
	local names = {}
	for _, k in ipairs(kinds) do
		table.insert(names, k.name)
	end
	crateSec:Dropdown({
		Title = "要购买的箱子类型",
		Desc = "Buys the best ticked type you can afford whenever a slot is free. Long timers hold a slot (Demon 8h, Hacker 24h)",
		Values = names,
		Value = { "Basic", "Volcano", "Aquamarine" },
		Multi = true,
		AllowNone = true,
		Callback = function(picked)
			table.clear(crateWanted)
			for k in pairs(ticked(picked)) do
				crateWanted[k] = true
			end
		end,
	})
	loopToggle(crateSec, {
		title = "Auto Crates",
		desc = "Opens crates the moment their timer ends and refills free slots. Swords feed Auto Sword and the Index",
		body = cratePass,
		delay = function()
			return 1
		end,
	})
end

local claimSec = Misc:Section({ Title = "奖励", Icon = "solar:box-bold", Box = true, BoxBorder = true, Opened = true })
loopToggle(claimSec, {
	title = "Auto Claim",
	desc = "Index milestones (permanent Damage / Cash / XP / Luck boosts), the daily reward, and the free offline reward",
	on = function()
		claimOn = true
		dailyAt = -1e9
	end,
	off = function()
		claimOn = false
	end,
	body = claimPass,
	delay = function()
		return INDEX_EVERY
	end,
})

-- The board is built on a plain thread (reads only) and handed to Heartbeat, which is the
-- one place a panel write is still allowed after a task.wait.
task.spawn(function()
	while running do
		local plot = myPlot()
		local placed = plot and #placedList(plot) or 0
		pendingStats = ("cash %s | wave %s (best %s) | placed %d | rolls %d, bought %d for %s | gap %.2fs | %s")
			:format(
				fmt(cash()),
				tostring(player:GetAttribute("CurrentWave") or "?"),
				tostring(player:GetAttribute("HighestWave") or "?"),
				placed,
				rolls,
				buys,
				fmt(spent),
				rollGap,
				waveOn and "run on" or "run stopped"
			)
		task.wait(BOARD_REFRESH)
	end
end)
table.insert(
	conns,
	RunService.Heartbeat:Connect(function()
		if pendingMsg then
			local msg = pendingMsg
			pendingMsg = nil
			pcall(function()
				line:SetDesc(msg)
			end)
		end
		if pendingStats then
			local s = pendingStats
			pendingStats = nil
			pcall(function()
				board:SetDesc(s)
			end)
		end
	end)
)

-- anti-afk -------------------------------------------------------------------
-- Idled is the last warning before the 20-minute kick; the 60s nudge keeps the timer
-- far from it in case one Idled is missed. ponytail: always on, no toggle.
local hasVU, vu = pcall(game.GetService, game, "VirtualUser")
local function nudge()
	if not hasVU then
		return
	end
	local cf = workspace.CurrentCamera and workspace.CurrentCamera.CFrame or CFrame.new()
	pcall(function()
		vu:CaptureController()
		vu:Button2Down(Vector2.new(0, 0), cf)
		task.wait(0.05)
		vu:Button2Up(Vector2.new(0, 0), cf)
	end)
end
table.insert(conns, player.Idled:Connect(nudge))
task.spawn(function()
	while running do
		task.wait(AFK_EVERY)
		nudge()
	end
end)

-- close ----------------------------------------------------------------------
local function stopAll()
	running = false
	for _, kill in ipairs(stoppers) do
		kill() -- Auto Wave's off() turns the server-side auto-wave back off
	end
	for _, c in ipairs(conns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	table.clear(conns)
end

Window:OnDestroy(function()
	stopAll()
	getgenv().turretDefenseStop = nil
end)
getgenv().turretDefenseStop = function()
	stopAll()
	pcall(function()
		Window:Destroy()
	end)
	getgenv().turretDefenseStop = nil
end

task.spawn(refreshInv)
say("ready")
