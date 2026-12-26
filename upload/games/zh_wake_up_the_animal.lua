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

--[[ Wake up the Animal -- throw, echo, train Breath, claim, sell, buy (122281262593872)

     THROW  : the whole throw without the minigame. Hops onto the start line (two 35-stud jumps; you
              land 1 stud short of the band the game's own controller auto-starts on, so it never opens
              its meter), StartPlay, SubmitNote at the meter's peak (0.75s, Perfect on every throw), and
              when the server rolls an echo (about half the throws) ResolveEcho(0) 1s later: a hit pushes
              the throw +168 studs, which at the end of a biome lands in the NEXT one (8 of 8 echo hits from
              biome 6 woke Volcanic Lands animals). Then FinishPlay(skip), which wakes the animal, places it
              in your pen if it beats one there (the server does that itself) and sends you home.
              About 1.9s a throw, 2.9s with an echo. Everything is remote; the only movement is the hop.
     TRAIN  : stands on your base's trainer pad (the server sets Training and pays Breath xp every 1.1s)
              and fires TrainGust every 5.5s (the server's own cooldown: faster calls return nil).
              Breath sets how far a throw goes: 800 reaches biome 7, 1200 biome 8 ... 5000 biome 12.
     SPLIT  : throwing needs the start line and training needs the pad, so with both on they alternate:
              TRAIN_SECONDS on the pad, then THROWS_PER_ROUND throws. With one on, it runs non-stop.
     GIFTS  : GiftGet, then GiftClaim for every "ready" playtime / quest / streak / bonus gift.
     EQUIP  : the game's EQUIP BEST (Animals placeBest) the moment it is switched on, then every 10s. A wake that beats the pen is placed by the
              server already; this catches animals from before the script and new slots.
     SELL   : once the bag holds SELL_AT animals: Animals placeBest, then sellAll (the game's own SELL ALL:
              it keeps placed, carried and locked animals). Works from anywhere, no sell pad.
     BUY    : trainer levels first (UpgradeTrainer, in order), then the best instrument you can pay for
              (Shop buyInstrument, which also equips it). Costs are the game's config. A reserve box keeps
              cash back from both. Both remotes work from anywhere.

     Probed and dead: breathUse above 1 (the server clamps it); an early SubmitNote (the server times the
     note on its own clock: sent at 0 or 0.3s it scores Weak); TrainGust faster than 5.5s; StartPlay off the
     start line (refused 48 studs away). Not wired: ClaimFreePet (group join, a Golden Bear), ClaimOffline
     (shown once on join; the 5x claim is Robux), RedeemCode (no codes in the client), lucky throws and rift
     keys (Robux), the Debug* remotes. Movement: 40-stud hops held (Z.moves 2026-11-28), glide not measured.

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().wakeAnimalStop() ]]

-- config ---------------------------------------------------------------------
local HOP_STEP = 35 -- studs per jump; 40 held, 80 was never tried (no floor that far)
local HOP_SETTLE = 0.15 -- between jumps. Raise if the hop lands you back where you started
local ARRIVE_TOL = 4 -- studs: closer than this counts as arrived
local NOTE_LEAD = 0.03 -- send the note this much before the 0.75s peak to cover the trip to the server
local ECHO_WAIT = 1 -- after the note; 1 to 4.5s all hit, 0.3s missed
local START_RETRY = { 0.35, 1, 2 } -- StartPlay refused right after a hop: retry on this ladder
local THROW_GAP = 0.2 -- after FinishPlay, before the next hop
local GUST_EVERY = 5.6 -- the server's gust cooldown is 5.5s
local TRAIN_RECHECK = 2 -- off the pad (Training not set) this long and it hops back on
local THROWS_PER_ROUND = 20 -- with both on: throws per round...
local TRAIN_SECONDS = 60 -- ...and seconds on the pad per round
local GIFT_EVERY = 30
local SELL_AT = 100 -- bag size that triggers a sell (the bag holds 1500)
local SELL_EVERY = 5
local EQUIP_EVERY = 10 -- the server places a better wake by itself; this catches the rest (new slots, old bag)
local BUY_EVERY = 5
local STUCK_AFTER = 30 -- the watchdog prints when the breadcrumb has not moved for this long

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().wakeAnimalStop then
	getgenv().wakeAnimalStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[wakeanimal]", ...)
end

local said = {}
local function first(name, ...)
	if not said[name] then
		said[name] = true
		log("first", name, ...)
	end
end

-- The strip is drained from a Heartbeat: a loop thread writing to the window throws
-- "lacking capability Plugin" after its first task.wait.
local pending, lastSaid = {}, nil
local function say(msg, slot)
	pending[slot or "now"] = msg
	if msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

local mark, markAt = "idle", os.clock()
local function step(m)
	mark, markAt = m, os.clock()
end

-- game -----------------------------------------------------------------------
local Remotes = ReplicatedStorage:WaitForChild("Remotes", 15)
local ok, Rules, Layout, Economy, Trainer, Instruments = pcall(function()
	local Shared = ReplicatedStorage.Shared
	return require(Shared.Rules),
		require(Shared.Layout),
		require(Shared.Config.Economy),
		require(Shared.Config.Trainer),
		require(Shared.Config.Instruments)
end)
if not Remotes or not ok then
	warn("[wakeanimal] the game's modules did not load:", Rules)
	return
end
local R = {}
for _, name in { "StartPlay", "SubmitNote", "ResolveEcho", "FinishPlay", "TrainGust", "UpgradeTrainer", "Shop", "Animals", "GiftGet", "GiftClaim" } do
	R[name] = Remotes:WaitForChild(name, 10)
	if not R[name] then
		warn("[wakeanimal] remote missing:", name)
		return
	end
end

local PEAK = Economy.note.periodSeconds / 2 -- Rules.pointerAt is 1 at half a period
assert(Rules.powerAt(PEAK) == Economy.note.maxPower, "the meter peaks at half a period")
local START_POS = Vector3.new(0, 3, Layout.CORRIDOR_START_Z - 1) -- server band, not the client's
assert(not Layout.nearStartLine(START_POS, 0) and Layout.nearStartLine(START_POS, 2), "start spot sits between the bands")

local function fmt(n)
	local s = pcall(Rules.formatNumber, n) and Rules.formatNumber(n)
	return s or tostring(n)
end

local function attr(k, default)
	local v = player:GetAttribute(k)
	if v == nil then
		return default
	end
	return v
end

local function call(remote, ...)
	local res = table.pack(pcall(remote.InvokeServer, remote, ...))
	if not res[1] then
		warn("[wakeanimal]", remote.Name, "threw:", res[2])
		return nil
	end
	return table.unpack(res, 2, res.n)
end

-- The game's own toast, for a throw that improved the pen. Optional: a fresh require may not be the live copy.
local toast
do
	local controllers = player:FindFirstChild("PlayerScripts")
	controllers = controllers and controllers:FindFirstChild("Client")
	controllers = controllers and controllers:FindFirstChild("Controllers")
	local hud = controllers and controllers:FindFirstChild("HudController")
	local okHud, Hud = pcall(require, hud)
	if okHud and type(Hud) == "table" and type(Hud.toast) == "function" then
		toast = function(text)
			pcall(Hud.toast, text, Color3.fromRGB(255, 220, 120))
		end
	end
end

-- world ----------------------------------------------------------------------
local function root()
	local c = player.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

-- Teleport in jumps no longer than the measured ceiling, judged on arrival, one retry from where it left you.
local function hopTo(pos)
	for _ = 1, 2 do
		local hrp = root()
		if not hrp then
			return false
		end
		local from = hrp.Position
		local n = math.max(1, math.ceil((pos - from).Magnitude / HOP_STEP))
		for i = 1, n do
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.CFrame = CFrame.new(from:Lerp(pos, i / n))
			task.wait(HOP_SETTLE)
		end
		if (hrp.Position - pos).Magnitude < ARRIVE_TOL then
			return true
		end
		first("hop retry", from, "->", pos, "landed", hrp.Position)
	end
	return false
end

local function padPos()
	return Layout.trainerPad(attr("BaseIndex", 1)).Position + Vector3.new(0, 3, 0)
end

-- throw ----------------------------------------------------------------------
local throwOn, trainOn = false, false
local stats = { throws = 0, perfect = 0, echoes = 0, hits = 0, improved = 0, refused = 0, gifts = 0, sold = 0, bought = 0, gusts = 0 }
local best -- this session's best wake: { name, income }
local breath0 = attr("Breath", 0)

local function noteResult(res)
	local rec = type(res) == "table" and res.record
	if not rec then
		return
	end
	local income = tonumber(res.income) or 0
	local name = ("%s %s %s"):format(rec.mut or "", rec.size or "", rec.id or "?")
	if not best or income > best.income then
		best = { name = name, income = income }
	end
	if res.improved or res.newBest then
		stats.improved += 1
		log(("pen improved: %s at %s/s (biome %s)"):format(name, fmt(income), tostring(res.biomeIndex)))
		if toast then
			toast(("%s +%s/s"):format(name, fmt(income)))
		end
	end
end

local function throwOnce()
	step("throw / hop")
	if not hopTo(START_POS) then
		say("hop to the start line did not land")
		task.wait(1)
		return
	end
	step("throw / start")
	local started = call(R.StartPlay)
	for _, gap in START_RETRY do
		if started then
			break
		end
		task.wait(gap)
		started = call(R.StartPlay)
	end
	if not started then
		stats.refused += 1
		local hrp = root()
		say(("StartPlay refused at %s"):format(hrp and tostring(hrp.Position) or "?"))
		task.wait(1)
		return
	end
	local t0 = os.clock()
	task.wait(math.max(0, PEAK - NOTE_LEAD - (os.clock() - t0)))
	step("throw / note")
	local note = call(R.SubmitNote, PEAK)
	local res = note
	if type(note) == "table" then
		stats.throws += 1
		if note.grade == "Perfect" then
			stats.perfect += 1
		else
			first("not perfect", note.grade, note.power)
		end
		if note.echo then
			stats.echoes += 1
			task.wait(ECHO_WAIT)
			step("throw / echo")
			local e = call(R.ResolveEcho, 0)
			if type(e) == "table" then
				res = e
				if e.echoHit then
					stats.hits += 1
				else
					first("echo missed", ECHO_WAIT)
				end
			end
		end
	else
		first("note reply", tostring(note))
	end
	step("throw / finish")
	call(R.FinishPlay, true)
	noteResult(res)
	if type(res) == "table" then
		say(("%s %s m, biome %s%s"):format(tostring(res.grade), fmt(math.floor((res.distance or 0) * Rules.METERS_PER_STUD)), tostring(res.biomeIndex), res.echoHit and ", echo" or ""))
	end
	task.wait(THROW_GAP)
end

-- train ----------------------------------------------------------------------
-- Stays until training is switched off, or (with throwing on) TRAIN_SECONDS are up.
local function trainRound()
	local start = os.clock()
	local nextGust, offSince = 0, nil
	step("train / hop")
	hopTo(padPos())
	while trainOn and not (throwOn and os.clock() - start >= TRAIN_SECONDS) do
		if attr("Training", false) then
			offSince = nil
			if os.clock() >= nextGust then
				step("train / gust")
				local g = call(R.TrainGust)
				if g then
					stats.gusts += 1
				end
				nextGust = os.clock() + (g and GUST_EVERY or 1)
			end
			say(("training: Breath %s (+%d), %d gusts"):format(fmt(attr("Breath", 0)), attr("Breath", 0) - breath0, stats.gusts), "phase")
		else
			offSince = offSince or os.clock()
			if os.clock() - offSince > TRAIN_RECHECK then
				first("off the pad", root() and root().Position)
				step("train / re-hop")
				hopTo(padPos())
				offSince = nil
			end
		end
		step("train / wait")
		task.wait(0.25)
	end
end

-- body -----------------------------------------------------------------------
-- One thread owns the character: throwing and training take turns on it.
local bodyRunning = false
local function bodyLoop()
	bodyRunning = true
	while throwOn or trainOn do
		if throwOn then
			local n = 0
			while throwOn and not (trainOn and n >= THROWS_PER_ROUND) do
				pending.phase = ("throwing %d/%s"):format(n + 1, trainOn and tostring(THROWS_PER_ROUND) or "-")
				throwOnce()
				n += 1
			end
		end
		if trainOn then
			trainRound()
		end
	end
	step("idle")
	pending.phase = "idle"
	bodyRunning = false
end

local function kickBody()
	if not bodyRunning and (throwOn or trainOn) then
		task.spawn(function()
			local okB, err = pcall(bodyLoop)
			if not okB then
				bodyRunning = false
				warn("[wakeanimal] body loop died:", err)
			end
		end)
	end
end

-- side loops (no body) -------------------------------------------------------
local giftOn, sellOn, equipOn, trainerBuyOn, instrumentBuyOn = false, false, false, false, false
local reserve = 0
local running = true

local function claimGifts()
	local g = call(R.GiftGet)
	if type(g) ~= "table" then
		return
	end
	local function take(kind, i)
		if call(R.GiftClaim, kind, i) == true then
			stats.gifts += 1
			say(("claimed %s gift %s"):format(kind, tostring(i or "")))
		else
			first("gift refused", kind, i)
		end
	end
	for _, kind in { "play", "quest" } do
		for i, row in (g[kind] or {}) do
			if type(row) == "table" and row.state == "ready" then
				take(kind, i)
			end
		end
	end
	for _, row in (g.streak or {}) do
		if type(row) == "table" and row.state == "ready" then
			take("streak", nil)
			break
		end
	end
	if type(g.bonus) == "table" and g.bonus.state == "ready" then
		take("bonus", nil)
	end
end

local function sellBag()
	local bag = attr("BagCount", 0)
	if bag < SELL_AT then
		return
	end
	call(R.Animals, "placeBest") -- anything better than the pen goes in before the sale
	task.wait(0.4)
	local okS, why = call(R.Animals, "sellAll")
	if okS then
		stats.sold += bag
		say(("sold %d animals (cash %s)"):format(bag, fmt(attr("Money", 0))))
	else
		log("sellAll refused at bag", bag, why) -- seen once 20s after a sale (Economy.sellSeconds = 20?); the next pass took
	end
end

local function owned()
	local set = {}
	for id in string.gmatch(attr("Owned", ""), "[^,]+") do
		set[id] = true
	end
	return set
end

-- The best instrument by luck that is owned or affordable; nil when the equipped one already is it.
local function nextInstrument(money, have)
	local equipped = attr("Equipped", "WoodenFlute")
	local cur = Rules.instrumentById[equipped]
	local bestRow = cur
	for _, row in Instruments do
		if row.luck > (bestRow and bestRow.luck or 0) and (have[row.id] or row.cost <= money) then
			bestRow = row
		end
	end
	if bestRow and bestRow.id ~= equipped then
		return bestRow
	end
	return nil
end
do -- self-check against the live list: never picks something it can't pay for and doesn't own
	local pick = nextInstrument(0, { WoodenFlute = true })
	assert(pick == nil or pick.cost == 0, "nextInstrument respects money")
end

local function buyPass()
	local money = attr("Money", 0) - reserve
	if trainerBuyOn then
		local nxt = Trainer.levels[attr("TrainerLevel", 1) + 1]
		if nxt and nxt.cost <= money then
			local lv = attr("TrainerLevel", 1)
			local okU, why = call(R.UpgradeTrainer)
			if okU then
				stats.bought += 1
				say(("trainer %d -> %d (%s, %s xp a cycle)"):format(lv, lv + 1, nxt.name, fmt(nxt.perCycle)))
				return -- one buy per pass: the next pass re-reads the cash
			end
			first("trainer refused", why)
		end
	end
	if instrumentBuyOn then
		local have = owned()
		local row = nextInstrument(money, have)
		if row then
			local okB, why = call(R.Shop, have[row.id] and "equip" or "buyInstrument", row.id)
			if okB then
				stats.bought += 1
				say(("instrument: %s (luck x%s)"):format(row.name, fmt(row.luck)))
			else
				first("instrument refused", row.id, why)
			end
		end
	end
end

local function every(gap, isOn, fn, name)
	task.spawn(function()
		while running do
			if isOn() then
				local okP, err = pcall(fn)
				if not okP then
					warn("[wakeanimal]", name, "failed:", err)
				end
			end
			task.wait(gap)
		end
	end)
end
every(GIFT_EVERY, function()
	return giftOn
end, claimGifts, "gifts")
every(SELL_EVERY, function()
	return sellOn
end, sellBag, "sell")
local equipAt = 0 -- the toggle's switch-on sets 0, so the first press lands at once
every(0.25, function()
	return equipOn and os.clock() >= equipAt
end, function()
	local onSwitch = equipAt == 0
	equipAt = os.clock() + EQUIP_EVERY
	call(R.Animals, "placeBest")
	if onSwitch then
		log("equip best: pressed on switch-on, next every", EQUIP_EVERY, "s")
	end
end, "equip")
every(BUY_EVERY, function()
	return trainerBuyOn or instrumentBuyOn
end, buyPass, "buy")

task.spawn(function() -- watchdog: a thread parked in a yield can't report itself
	local warned = nil
	while running do
		task.wait(5)
		if bodyRunning and os.clock() - markAt > STUCK_AFTER and warned ~= markAt then
			warned = markAt
			warn(("[wakeanimal] stuck %ds at: %s"):format(math.floor(os.clock() - markAt), mark))
		end
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Wake up the Animal", statusBar = true })
if not Window then
	running = false
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "paw-print")
local Farm = Tab:AddLeftGroupbox("Farm", "wind")
local Extra = Tab:AddRightGroupbox("Extras", "gift")

Farm:AddToggle("Throw", {
	Text = "自动投掷 + 回声",
	Tooltip = "跳到起跑线投掷：每次完美，服务器掷出时 1 秒后回声命中（能到下一个生态）。每次约 2 秒",
	Default = false,
	Callback = function(state)
		throwOn = state
		kickBody()
		if not state then
			say("throwing off")
		end
	end,
})
Farm:AddToggle("Train", {
	Text = "自动训练呼吸",
	Tooltip = "站在训练垫上每 5.5 秒吹气一次。呼吸决定投掷距离。同时开启投掷时轮流",
	Default = false,
	Callback = function(state)
		trainOn = state
		kickBody()
		if not state then
			say("training off")
		end
	end,
})
Farm:AddInput("ThrowsPerRound", {
	Text = "每轮投掷",
	Default = tostring(THROWS_PER_ROUND),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		THROWS_PER_ROUND = math.max(1, math.floor(tonumber(text) or THROWS_PER_ROUND))
	end,
})
Farm:AddInput("TrainSeconds", {
	Text = "每轮训练秒数",
	Default = tostring(TRAIN_SECONDS),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		TRAIN_SECONDS = math.max(5, tonumber(text) or TRAIN_SECONDS)
	end,
})

Extra:AddToggle("Gifts", {
	Text = "自动领取礼物",
	Tooltip = "时长、任务、连续登录和奖励礼物，每 30 秒",
	Default = false,
	Callback = function(state)
		giftOn = state
	end,
})
Extra:AddToggle("EquipBest", {
	Text = "自动装备最佳",
	Tooltip = "一开启就按游戏装备最佳，然后每 10 秒：你拥有的最佳动物进入围栏",
	Default = false,
	Callback = function(state)
		equipOn = state
		if state then
			equipAt = 0
		end
	end,
})
Extra:AddToggle("Sell", {
	Text = "自动出售背包",
	Tooltip = "达到下方背包大小时：装备最佳，然后全部出售。保留已放置、携带和锁定的动物。在游戏背包中锁定一个即可保留",
	Default = false,
	Callback = function(state)
		sellOn = state
	end,
})
Extra:AddInput("SellAt", {
	Text = "背包达到此值时出售",
	Default = tostring(SELL_AT),
	Numeric = true,
	Finished = true,
	Callback = function(text)
		SELL_AT = math.max(1, math.floor(tonumber(text) or SELL_AT))
	end,
})
Extra:AddToggle("BuyTrainer", {
	Text = "自动升级训练器",
	Tooltip = "现金（扣除储备）足够时购买下一个训练器等级。在工具之前运行",
	Default = false,
	Callback = function(state)
		trainerBuyOn = state
	end,
})
Extra:AddToggle("BuyInstrument", {
	Text = "自动购买最佳工具",
	Tooltip = "用现金（扣除储备）购买并装备最高幸运工具；装备你已有更好的",
	Default = false,
	Callback = function(state)
		instrumentBuyOn = state
	end,
})
Extra:AddInput("Reserve", {
	Text = "现金储备（永不花）",
	Default = "0",
	Numeric = true,
	Finished = true,
	Callback = function(text)
		reserve = math.max(0, tonumber(text) or 0)
	end,
})

local conns = {}
local note, phase = "idle", "idle"
local nextStrip = 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	if pending.now then
		note, pending.now = pending.now, nil
	end
	if pending.phase then
		phase, pending.phase = pending.phase, nil
	end
	local now = os.clock()
	if now < nextStrip then
		return
	end
	nextStrip = now + 0.5
	local b = attr("Breath", 0)
	pcall(Window.SetStatus, Window, {
		{ "Cash", fmt(attr("Money", 0)) },
		{ "Breath", ("%s (+%d), biome %s"):format(fmt(b), b - breath0, tostring(Rules.biomeForBreath(b))) },
		{ "Throws", ("%d (%d perfect, echo %d/%d)"):format(stats.throws, stats.perfect, stats.hits, stats.echoes) },
		{ "Best", best and ("%s %s/s"):format(best.name, fmt(best.income)) or "-" },
		{ "Pen +", stats.improved },
		{ "Sold", stats.sold },
		{ "Bought", stats.bought },
		{ "Gifts", stats.gifts },
		{ "Phase", phase },
		{ "Now", note },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("WakeUpTheAnimal", {})

-- The game's own Idled handler calls AfkRejoin after 1110s idle, which ends a long farm: mute it while
-- loaded, and answer Idled ourselves.
local muted = {}
if getconnections then
	for _, c in getconnections(player.Idled) do
		pcall(function()
			c:Disable()
			table.insert(muted, c)
		end)
	end
else
	first("no getconnections: the game's AFK rejoin stays armed")
end
local VirtualUser = game:GetService("VirtualUser")
table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

-- close ----------------------------------------------------------------------
local function stopAll()
	running = false
	throwOn, trainOn = false, false
	giftOn, sellOn, equipOn, trainerBuyOn, instrumentBuyOn = false, false, false, false, false
	for _, c in muted do
		pcall(function()
			c:Enable()
		end)
	end
	table.clear(muted)
	for _, c in conns do
		c:Disconnect()
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().wakeAnimalStop = nil
end)

getgenv().wakeAnimalStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().wakeAnimalStop = nil
end
