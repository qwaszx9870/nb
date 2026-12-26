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

--[[ Violence District -- ESP, auto skill check (93978595733734)

     ESP       : every other player gets a through-walls outline and a name tag, coloured
                 by their team. The round is Killer vs Survivors, so the colour IS the
                 information -- red is the thing hunting you, green is everyone else,
                 orange is a survivor who's been knocked.
     GENS      : an outline to find each generator, plus a label with its live repair
                 percentage -- the number is the point, the glow just gets you there.
     PALLETS   : an outline on every pallet still standing. A dropped-and-broken one
                 leaves the folder, so the tag going away IS the "already used" signal.
     WINDOWS   : an outline on every vault window.
     END GATES : an outline on both exit gates.

                 All four are found by CollectionService tag (Generator / pallet /
                 window / Exit), not by path, so a new map doesn't need a new script.
                 Roblox draws at most 31 Highlights at once and says nothing about the
                 rest, so players are adorned first and objects nearest-first. Live with
                 every row on: 4 players + 2 gates + 7 gens + 18 pallets = 31 exactly,
                 so the 12 windows only draw once you're close enough to beat a pallet.

     SKILLCHK  : presses your skill-check bind (Space unless you rebound it) inside the
                 success band of the repair minigame, late rather than never. The band
                 is 102 to 116 degrees PAST Goal.Rotation -- the game's own numbers, read
                 out of Workspace.<you>.Skillcheck-gen, not guessed. Aiming at
                 Goal.Rotation itself, as this used to, misses by about a hundred degrees.

                 Deliberately a keypress and NOT a rewrite of the outgoing
                 SkillCheckResultEvent. That remote is only half of a decision the client
                 makes locally: the same branch that fires it also hides the UI, clears
                 isRepairing and untags the generator point. Rewrite the remote alone and
                 the server thinks you succeeded while your own client has torn the repair
                 down -- which locks you to the generator with no skill-check UI.

                 A missed press is just a missed check, handled by the game as normal.
                 Covers healing too; it is the same GUI.

     Client-side only: the ESP fires no remotes, so it can't be rejected and
     it can't desync you. It draws what the client already replicates.

     Executor only: the panel is Obsidian (panel_obsidian.lua), fetched with HttpGet,
     which Studio blocks. RightControl opens / closes it (so does the Zegion logo).
     Stop: getgenv().violenceEspStop() ]]

-- config ---------------------------------------------------------------------
local REFRESH = 0.1 -- seconds between sync passes. The billboard follows its adornee on
-- its own, so this beat only refreshes text and colour -- 10/s reads as live and costs
-- nothing. Raise it if you're chasing frames on a weak device.
local TAG_SIZE = UDim2.fromOffset(200, 44) -- name tag box; two lines of text
local TAG_OFFSET = Vector3.new(0, 2.6, 0) -- studs above the Head, clear of hats
local TEXT_SIZE = 14
local FILL_ALPHA = 0.7 -- Highlight body fill. Lower it for a solid silhouette; 1 is
-- outline-only, which is quieter but harder to catch out of the corner of your eye.

-- Teams are Spectator / Killer / Survivors (confirmed from the place dump). Anything
-- else -- a team the game adds later, or a player between rounds with none -- falls
-- through to DEFAULT rather than going invisible.
local TEAM_COLORS = {
	Killer = Color3.fromRGB(255, 60, 60),
	Survivors = Color3.fromRGB(80, 220, 110),
	Spectator = Color3.fromRGB(150, 150, 150),
}
local DEFAULT_COLOR = Color3.fromRGB(255, 255, 255)
local KNOCKED_COLOR = Color3.fromRGB(255, 145, 40) -- a downed survivor, from the
-- character's own Knocked attribute. Deliberately not red: at a glance the only thing
-- that should read as red is the killer.

-- World objects, all found by CollectionService tag. Adding one is a row: the tag, how
-- it's drawn, its colour, and optionally a text() for anything live worth reading.
--   mode "tag"       a floating label -- for something whose STATE you need (a %)
--   mode "highlight" an outline -- for something whose POSITION is the whole answer
local OBJECTS = {
	{
		key = "gens",
		tag = "Generator", -- Workspace.Map.Generators.* models carry it
		title = "Generators",
		desc = "Outline + repair percentage on every generator",
		mode = "both", -- outline to find it, label for the number
		color = Color3.fromRGB(255, 205, 70),
		text = function(inst)
			return ("%d%%"):format(inst:GetAttribute("RepairProgress") or 0)
		end,
	},
	{
		key = "pallets",
		tag = "pallet", -- Workspace.Map.Pallets.* models; a broken one loses the tag
		title = "Pallets",
		desc = "Every pallet still standing",
		mode = "highlight",
		color = Color3.fromRGB(215, 155, 90),
	},
	{
		key = "windows",
		tag = "window", -- the Bottom part of each Workspace.Map.Vaults.Window
		title = "Windows",
		desc = "Every vault window",
		mode = "highlight",
		color = Color3.fromRGB(110, 185, 255),
	},
	{
		key = "gates",
		tag = "Exit",
		title = "End gates",
		desc = "Both exit gates",
		mode = "highlight",
		color = Color3.fromRGB(120, 255, 190),
		resolve = function(inst)
			-- The tag sits on ExitLever.Main, a lever-sized mesh. Two models up is
			-- Workspace.Map.Gate -- the doors themselves, which is what you can pick out
			-- from across the map. Falls back to the lever if the shape ever differs.
			local gate = inst.Parent and inst.Parent.Parent
			return (gate and gate:IsA("Model")) and gate or inst
		end,
	},
}

local MAX_HIGHLIGHTS = 31 -- Roblox renders no more than this many Highlights and gives
-- no error for the rest -- they just don't draw. Players are adorned first and objects
-- nearest-first, so what you lose is the pallet on the far side of the map.

local Players = game:GetService("Players")
local player = Players.LocalPlayer

if getgenv and getgenv().violenceEspStop then
	getgenv().violenceEspStop() -- re-running must not stack a second panel/loop
end

-- world ----------------------------------------------------------------------
-- Everything lives in one ScreenGui under the executor's hidden parent so the game's
-- own code never sees it and a round reset never reparents it away.
local holder = Instance.new("ScreenGui")
holder.Name = "ZegionESP"
holder.ResetOnSpawn = false
holder.Parent = (gethui and gethui()) or (get_hidden_gui and get_hidden_gui()) or game:GetService("CoreGui")

local function colorFor(plr, char)
	-- Knocked outranks team: a downed survivor is a different thing to you than a
	-- running one, whether you're going to pick them up or step over them.
	if char and (char:GetAttribute("Knocked") or char:HasTag("Knocked")) then
		return KNOCKED_COLOR
	end
	local team = plr.Team
	return (team and TEAM_COLORS[team.Name]) or DEFAULT_COLOR
end

local function rootOf(char)
	return char and (char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("Head"))
end

-- esp ------------------------------------------------------------------------
local CollectionService = game:GetService("CollectionService")

local esp = { players = false } -- one flag per OBJECTS row is added below
local marks = {} -- player or tagged instance -> { hl?, bb, label }

-- A mark builds only the pieces its mode asks for. Players get both -- the outline finds
-- them, the label says who and how far -- while a pallet is only ever a position, so a
-- label on it would be four words repeating what the glow already said.
local function markFor(key, mode)
	local m = marks[key]
	if m then
		return m
	end
	m = {}

	if mode ~= "highlight" then
		m.bb = Instance.new("BillboardGui")
		m.bb.Size = TAG_SIZE
		m.bb.StudsOffset = TAG_OFFSET
		m.bb.AlwaysOnTop = true
		m.bb.MaxDistance = math.huge
		m.bb.Parent = holder

		m.label = Instance.new("TextLabel")
		m.label.Size = UDim2.fromScale(1, 1)
		m.label.BackgroundTransparency = 1
		m.label.Font = Enum.Font.GothamBold
		m.label.TextSize = TEXT_SIZE
		m.label.TextStrokeTransparency = 0.4 -- readable on a bright wall or in a dark corner
		m.label.RichText = false
		m.label.Parent = m.bb
	end

	if mode ~= "tag" then
		m.hl = Instance.new("Highlight")
		m.hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop -- the whole point: through walls
		m.hl.FillTransparency = FILL_ALPHA
		m.hl.OutlineTransparency = 0
		m.hl.Parent = holder
	end

	marks[key] = m
	return m
end

local function clear(key)
	local m = marks[key]
	if not m then
		return
	end
	if m.hl then
		m.hl:Destroy()
	end
	if m.bb then
		m.bb:Destroy()
	end
	marks[key] = nil
end

local function clearAll(pred)
	for key in pairs(marks) do
		if not pred or pred(key) then
			clear(key)
		end
	end
end

-- A tagged Model hangs its billboard off its own PrimaryPart; a tagged Part is already
-- the anchor. Anything with neither isn't loaded yet and is skipped, not errored on.
local function anchorOf(inst)
	if inst:IsA("BasePart") then
		return inst
	end
	return inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart")
end

local function syncPlayers(me)
	local used = 0
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= player then
			local char = plr.Character
			local root = rootOf(char)
			-- No root means dead, unloaded or streamed out. Drop the mark rather than
			-- leaving it stuck on a corpse -- it comes back free next pass.
			if not root then
				clear(plr)
				continue
			end

			local m = markFor(plr, "both")
			local color = colorFor(plr, char)
			used += 1

			m.hl.Adornee = char
			m.hl.FillColor = color
			m.hl.OutlineColor = color

			m.bb.Adornee = char:FindFirstChild("Head") or root
			local text = plr.DisplayName ~= plr.Name and (plr.DisplayName .. " (" .. plr.Name .. ")") or plr.Name
			if me then
				text = text .. ("\n%d studs"):format((root.Position - me.Position).Magnitude)
			end
			local hum = char:FindFirstChildOfClass("Humanoid")
			if hum and hum.MaxHealth > 0 then
				text = text .. ("  %d%%"):format(hum.Health / hum.MaxHealth * 100)
			end
			m.label.Text = text
			m.label.TextColor3 = color
		end
	end

	-- Players who left keep a mark until something reaps it; PlayerRemoving would do it
	-- too, but this pass already walks the table and needs no connection to unhook.
	clearAll(function(key)
		return typeof(key) == "Instance" and key:IsA("Player") and key.Parent ~= Players
	end)
	return used
end

local function isPlayerKey(key)
	return typeof(key) == "Instance" and key:IsA("Player")
end

local function syncObjects(me, budget)
	-- Everything is collected before anything is drawn, because the Highlight budget is
	-- global: whether a given pallet gets an outline depends on where every OTHER object
	-- is, not just that pallet.
	local wanted = {}
	for _, row in ipairs(OBJECTS) do
		if esp[row.key] then
			for _, tagged in ipairs(CollectionService:GetTagged(row.tag)) do
				local inst = row.resolve and row.resolve(tagged) or tagged
				local anchor = anchorOf(inst)
				if anchor then
					table.insert(wanted, {
						inst = inst,
						anchor = anchor,
						row = row,
						dist = me and (anchor.Position - me.Position).Magnitude or 0,
					})
				end
			end
		end
	end
	table.sort(wanted, function(a, b)
		return a.dist < b.dist
	end)

	local seen = {}
	for _, w in ipairs(wanted) do
		-- resolve() can fold two tags onto one model (both levers of one gate); a second
		-- visit would spend a second Highlight slot on the same outline.
		if seen[w.inst] then
			continue
		end
		seen[w.inst] = true
		local m = markFor(w.inst, w.row.mode)
		if m.hl then
			if budget > 0 then
				budget -= 1
				m.hl.Adornee = w.inst
				m.hl.FillColor = w.row.color
				m.hl.OutlineColor = w.row.color
			else
				m.hl.Adornee = nil -- over budget it wouldn't draw anyway; leaving the
				-- Adornee set would just spend the slot on the far side of the map
			end
		end
		if m.bb then
			m.bb.Adornee = w.anchor
			local text = w.row.text and w.row.text(w.inst) or w.row.title
			if me then
				text = text .. ("\n%d studs"):format(w.dist)
			end
			m.label.Text = text
			m.label.TextColor3 = w.row.color
		end
	end

	-- A broken pallet, a finished map and a toggled-off row all look the same from here:
	-- the mark wasn't touched this pass. One `seen` set reaps all three.
	clearAll(function(key)
		return not isPlayerKey(key) and not seen[key]
	end)
end

local function anyOn()
	if esp.players then
		return true
	end
	for _, row in ipairs(OBJECTS) do
		if esp[row.key] then
			return true
		end
	end
	return false
end

local gen = 0
local function restart()
	gen += 1
	local mine = gen -- off-then-on inside one REFRESH must not leave two loops running
	if not anyOn() then
		clearAll()
		return
	end
	task.spawn(function()
		while gen == mine and anyOn() do
			local ok, err = pcall(function()
				local me = rootOf(player.Character)
				local used = 0
				if esp.players then
					used = syncPlayers(me) -- players claim their outlines first
				else
					clearAll(isPlayerKey)
				end
				syncObjects(me, MAX_HIGHLIGHTS - used)
			end)
			if not ok then
				warn("[violence] esp", err)
			end
			task.wait(REFRESH)
		end
	end)
end

-- skill check ----------------------------------------------------------------
-- Read straight out of the game's own Workspace.<you>.Skillcheck-gen. Pressing Space
-- calls handleSkillCheck("success"), which does NOT mean success -- it re-grades from
-- the needle itself:
--
--     local Rotation = Line.Rotation
--     if 102 + Goal.Rotation <= Rotation and Rotation <= 116 + Goal.Rotation then
--         SkillCheckResultEvent:FireServer("success", 1, gen, point); Great:Play()
--     elseif Rotation <= 159 + Goal.Rotation then  -> "neutral", 0
--     else -> "fail", -10, Frame.Visible = false, isRepairing = false
--
-- So the band is 102..116 degrees PAST Goal.Rotation, not at it -- which is why every
-- earlier attempt to aim at Goal.Rotation missed by about a hundred degrees.
--
-- And it is why the previous version locked you to the generator: rewriting the
-- outgoing remote told the server "success" while this function had already taken its
-- fail branch locally -- hiding the UI, clearing isRepairing and untagging the point.
-- The server kept you repairing, the client had torn its own UI down. Never rewrite one
-- half of a client-authoritative decision; make the client decide the way you want.
local PRESS_AT = 102 -- degrees past Goal.Rotation where "success" starts (game's number)
local PRESS_END = 116 -- ...and ends. Past this to +159 is "neutral", beyond that "fail".
local NEUTRAL_END = 159
-- Press on entry, not in the middle: the needle only ever arrives from below, and the
-- frame or two the keypress spends reaching the game's handler carries it further in.
-- Landing at the far edge would demote a success to a neutral.
--
-- The needle is a linear tween to 360 over 1.3 * Character.skillcheckspeed seconds
-- (floor 0.4s): ~277 deg/s at speed 1, so the band is about 3 frames at 60 FPS. A faster
-- check, or a slow client, can step clean over it -- and NOT pressing is the worst
-- outcome, because the tween finishing is itself a "fail". So a needle we first see past
-- the band, still short of +159, gets a late press: a neutral instead of a fail.
--
-- King Scourge (killer perk) keeps the frame up and jumps Goal to Line + 4.5..94.5 after
-- every hit while the needle keeps spinning past 360 -- which is why a Goal jump re-arms.
-- Live, 2026-11-23: 13 chained hits, needle 262 -> 1862, every press inside the band, and a
-- fail would have ended the chain. Normal checks pressed 0-3 degrees past band entry.
-- Healing (Skillcheck-player) grades on the same 102/116/159.

-- The key is the player's own bind (Settings > Keybinds), stored as the kb_skillcheck
-- attribute -- KeybindsConfig.getRaw reads the same thing, defaulting to Space. A hard-coded
-- Space does nothing for someone who rebound it.
local MOUSE_BIND = { MouseButton1 = 0, MouseButton2 = 1 }

local VIM = game:GetService("VirtualInputManager")
local skill = { on = false, log = false }

local function boundKey()
	return player:GetAttribute("kb_skillcheck") or "Space"
end

local function sendBind(raw, down)
	local button = MOUSE_BIND[raw]
	if button then
		-- shortcut: clicks the screen centre, which the game reads as gameProcessed if a
		-- GUI there sinks input. Untested; a mouse-bound skill check is the rare case.
		local c = workspace.CurrentCamera.ViewportSize / 2
		VIM:SendMouseButtonEvent(c.X, c.Y, button, down, game, 0)
		return
	end
	local ok, key = pcall(function()
		return Enum.KeyCode[raw]
	end)
	VIM:SendKeyEvent(down, ok and key or Enum.KeyCode.Space, false, game)
end

local function checkParts()
	local gui = player:FindFirstChildOfClass("PlayerGui")
	local screen = gui and gui:FindFirstChild("SkillCheckPromptGui")
	local frame = screen and screen:FindFirstChild("Check")
	if frame and frame.Visible then
		return frame:FindFirstChild("Line"), frame:FindFirstChild("Goal")
	end
	return nil, nil
end

local skillGen = 0
local function setSkill(state)
	skill.on = state
	skillGen += 1
	local mine = skillGen
	if not state then
		return
	end
	task.spawn(function()
		local armed, lastGoal, lastRot = true, nil, nil
		local held = boundKey()
		while skill.on and skillGen == mine do
			local line, goal = checkParts()
			if not line or not goal then
				if armed and lastRot and skill.log then
					-- Closed without a press. Short of the band is the game ending it (King
					-- Scourge's timer, walking off); past it means we never saw a frame to press on.
					local early = lastRot < lastGoal + PRESS_AT
					print(("[violence] %s: last needle %.1f, band %.0f-%.0f"):format(
						early and "closed before the band" or "MISSED",
						lastRot, lastGoal + PRESS_AT, lastGoal + PRESS_END))
				end
				armed, lastGoal, lastRot = true, nil, nil -- the next prompt is a new check
			else
				local rot, g = line.Rotation, goal.Rotation
				-- A new Goal with the frame still up is a new check too; re-arming only when
				-- the prompt hides would sit out every check the game chains back to back.
				-- A jump, frame to frame, not drift: a goal that animates must not re-arm a
				-- second press inside one band.
				if not lastGoal or math.abs(g - lastGoal) > 1 then
					armed = true
				end
				lastGoal, lastRot = g, rot
				local inBand = rot >= g + PRESS_AT and rot <= g + PRESS_END
				local late = rot > g + PRESS_END and rot <= g + NEUTRAL_END
				if armed and (inBand or late) then
					armed = false
					held = boundKey()
					if skill.log then
						print(("[violence] %s press (%s) at %.1f, band %.0f-%.0f"):format(
							inBand and "band" or "LATE", held, rot, g + PRESS_AT, g + PRESS_END))
					end
					sendBind(held, true)
					task.wait()
					sendBind(held, false)
				end
			end
			task.wait() -- the needle crosses a 14 degree band in a handful of frames
		end
		-- Never leave the key logically held if the loop is killed mid-press.
		pcall(sendBind, held, false)
	end)
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Violence District" })
if not Window then
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "eye")
local Esp = Tab:AddLeftGroupbox("ESP", "scan-eye")
local Repair = Tab:AddRightGroupbox("Repairing", "wrench")

-- Idx is the key a saved config stores the row under: never rename one.
Esp:AddToggle("PlayerESP", {
	Text = "玩家透视",
	Tooltip = "所有人显示轮廓和名牌，按队伍着色",
	Default = false,
	Callback = function(v)
		esp.players = v
		restart()
	end,
})

for _, row in ipairs(OBJECTS) do
	esp[row.key] = false
	Esp:AddToggle("ESP_" .. row.key, {
		Text = row.title,
		Tooltip = row.desc,
		Default = false,
		Callback = function(v)
			esp[row.key] = v
			restart()
		end,
	})
end

Esp:AddLabel("Red = Killer, green = Survivors, orange = knocked, grey = Spectator, white = no team yet", true)

Repair:AddToggle("AutoSkill", {
	Text = "自动技能检定",
	Tooltip = "在真实成功区间按技能检定键。治疗也适用",
	Default = false,
	Callback = setSkill,
})

Repair:AddToggle("LogSkill", {
	Text = "记录技能检定",
	Tooltip = "把每次按键和未按就关闭的检查打印到 F9",
	Default = false,
	Callback = function(v)
		skill.log = v
	end,
})

Window:AddSettingsTab("ViolenceDistrict", {}) -- last: the config manager restores only what exists

-- close ----------------------------------------------------------------------
local function stopAll()
	esp.players = false
	for _, row in ipairs(OBJECTS) do
		esp[row.key] = false
	end
	restart() -- anyOn() is false now, so this clears every mark instead of relooping
	setSkill(false)
	pcall(function()
		holder:Destroy()
	end)
end

Library:OnUnload(function()
	stopAll()
	getgenv().violenceEspStop = nil
end)

getgenv().violenceEspStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().violenceEspStop = nil
end
