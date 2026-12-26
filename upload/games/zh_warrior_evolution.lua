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

--[[ Warrior Evolution -- stage laps for Wins, train on the best zone, rebirth, guns, skins, pets (96124247562170)

     PlaceVersion 2665

     FARM    : a lap = cross each stage's Entrance wall in order and stand just past it; the SERVER kills the stage's
               mobs by itself (about 1.5-3s a stage, no SetGunTarget / PunchRequest needed), then touch the last stage's
               win pad. The pad pays W<stage> Wins (AutoplayCourse "W" attributes: 650 at stage 8, 100K at 15) and the
               server sends you back to the lobby. Depth is the whole game: W grows ~2x a stage, a stage costs ~2.5s. The
               script climbs one stage per good lap and parks a stage where you died or the fight timed out, until
               DamageMult has grown 25% or you rebirthed.
     TRAIN   : occupancy. Standing inside a Targets zone's bounding box sets OnTarget and the server pays Exp (~420K/s on
               zone 5 at 7 rebirths, nothing on the wire). The best zone is the highest ExpMult your Rebirths unlock; the
               gamepass zones (TargetX10 / X50 / X250) are skipped unless you own them.
     REBIRTH : RebirthRequest() once Level >= RebirthConfig.RequiredLevel(Rebirths). Resets Level; Wins, guns, pets stay.
     GUNS    : GunShopConfig ladder in order. No remote: the pad's GunPrompt is the buy. Hop to it, press, confirm on
               OwnedGuns, EquipGun the best.
     SKINS   : GunSkinAction(id) for Wins skins, cheapest first. PETS: HatchEgg for the best Wins egg, EquipBestPets /
               EquipBestItems. ABILITIES: FireAbility on cooldown during a fight or while training.
     CLAIMS  : wheel spin, daily, playtime tiers, missions (all free, server decides). POTIONS: UsePotion for the Wins /
               Power / Coin ones when none is running.

     Movement: hops of <=85 studs every 0.3s (probed: single hops held to 100, 150 reverted; 8 hops at 300 studs/s held).
     The anti-cheat verdict was KICK-WEIGHTED; the user said yes to hop tests in chat on 2026-10-13. Stand just inside the
     Entrance, never on the enemy spawn: stage 8 killed the character at the spawn centre in 2s (1019 HP).

     PROBED (2026-10-13, live): stage fights are server-side, ~2s a stage up to 12; the Entrance must be LANDED IN and the
     server must have set Stage = n (0.6s dwell worked, 0.15s did not) or the pad pays nothing; the pad pays on a plain
     firetouchinterest from up to 75 studs away. Mobs are client rigs (workspace.EnemyRigs_Client), workspace.Enemies stays
     empty. The equipped gun's RANGE decides who you can hit: the auto-bought SPAS-12 / Benelli reach 45 (SCAR-L 90), so a
     Sniper holding 50 studs off is only killed after an approach hop. Stage 13 was a power wall at 1.4B DamageMult with
     the Benelli (parked, retried after DamageMult +25%). AFK pads in this game are the Targets zones; their Exp scales
     with the equipped gun (224M/s on zone 7 after M82).
     PROBED AND DEAD: hopping to World 2 / 3 zones (the straight line crosses void, fell to y = -357 by the 4th hop); a
     hop of 150 studs (reverted, 100 held); standing on the enemy spawn at stage 8 (dead in 2s); the 3-stud arrival
     tolerance at y = 6 over a ground of y = 3 (never arrives: compare horizontally).
     UNPROBED: WorldTravel (answers "far" past PORTAL_REACH 30, needs stage 15 / 30 cleared), the Alien / Ninja stage
     lanes, UseNuke (a free nuke is granted on a death at a new frontier stage), the daily / playtime / mission claim
     replies (sent, answers not read), HatchEgg x3.

     Not wired (Robux): every ProductRequest / GamepassRequest (guns, skins, eggs, AutoRebirth, Autoplay, x3 hatch,
     nukes), the Robux and Token eggs, the x2 Wins pad. Not built: world travel (World 2 and 3 stages 16-45; WorldTravel
     answers "far" past PORTAL_REACH 30).

     RightControl opens / closes the panel. Stop: getgenv().warriorEvoStop() ]]

-- config ---------------------------------------------------------------------
local HOP_STEP = 85 -- studs per hop. A single hop of 100 held, 150 reverted; keep well under
local HOP_GAP = 0.3 -- seconds between hops. 90 studs / 0.3s (300 studs/s) held for 8 hops; raise if a lap reverts
local STAND_PAST = 6 -- studs past an Entrance to wait out the fight. The enemy spawn itself killed us at stage 8
local CROSS_WAIT = 1.5 -- seconds an Entrance has to set Stage = n after we land in it (0.6 worked, 0.15 did not)
local ENGAGE_WAIT = 2.5 -- after crossing, seconds to wait for the fight to show before calling the stage already cleared
local FIGHT_TIMEOUT = 60 -- one stage's fight gives up after this long (then that depth is parked)
local FIGHT_STALL = 12 -- ...or when no mob has died for this long (a stage-10 mob took ~6s to die with the same gun)
local KITE_DIST = 30 -- a mob this close makes the character hop away. Melee mobs hit at 3.4 and sprint 24 studs/s
local KITE_GAIN = 12 -- a hop must put at least this many more studs between us and the nearest mob
local KITE_GAP = 0.4 -- seconds between kite hops (<= 85 studs each, inside the 300 studs/s that held)
local STALL_APPROACH = 4 -- no mob died for this long: hop toward the nearest one (it is out of the gun's range)
local PAD_WAIT = 3 -- seconds the pad has to pay (Wins change) after the touch
local PARK_DAMAGE = 1.25 -- a parked stage opens again once DamageMult is this much higher than when it failed
local SAFE_FRACTION = 0.5 -- a stage that was cleared at some DamageMult is only tried again above this share of it
local TRAIN_SECS = 90 -- Auto mode: seconds on the target before a farm phase. Raise for more Exp, lower for more Wins
local FARM_SECS = 60 -- Auto mode: seconds of laps per phase
local TRAIN_SLICE = 4 -- one director pass on the target
local ERRAND_EVERY = 4 -- seconds between spending checks
local SPEND_FRACTION = 0.5 -- skins and eggs cost at most this share of Wins (the next gun is never held back)
local PRESS_TRIES = 4 -- prompt presses per gun before it is parked
local CONFIRM = 3 -- seconds a purchase has to show in the world
local PARK = 60 -- a pad or purchase that refused is left alone this long
local REBIRTH_EVERY = 3
local CLAIM_EVERY = 90
local ANTIAFK_EVERY = 45 -- the game sends AntiAFK_Heartbeat on real input every 60s
local PETS_EVERY = 120
local STUCK_AFTER = 40 -- the watchdog names the step the director has sat in this long

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local VirtualUser = game:GetService("VirtualUser")
local player = Players.LocalPlayer

if getgenv and getgenv().warriorEvoStop then
	getgenv().warriorEvoStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[warrior]", ...)
end

local seen = {}
local function first(name, ...) -- one console line per unproven branch
	if not seen[name] then
		seen[name] = true
		log(name, ...)
	end
end

-- the panel strip is drained from a Heartbeat (a resumed thread throws "lacking capability Plugin" on its second write)
local pending, lastSaid = {}, nil
local function say(msg)
	pending.now = msg
	if msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

local mark, markAt = "idle", os.clock() -- breadcrumb for the watchdog thread
local function step(s)
	mark, markAt = s, os.clock()
end

local SUFFIX = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }
local function fmt(n)
	n = tonumber(n) or 0
	local i = 1
	while n >= 1000 and i < #SUFFIX do
		n /= 1000
		i += 1
	end
	return ("%.3g"):format(n) .. SUFFIX[i]
end
assert(fmt(25000) == "25K" and fmt(1500) == "1.5K" and fmt(260e9) == "260B" and fmt(100) == "100", "fmt")

local function csv(s) -- "A,B,C" -> { A = true, B = true, C = true }
	local t = {}
	for part in tostring(s or ""):gmatch("[^,]+") do
		t[part] = true
	end
	return t
end
assert(csv("Colt 1911,Deagle").Deagle and not csv("").x and csv("a,b").b, "csv")

-- game -----------------------------------------------------------------------
local Packets = require(ReplicatedStorage:WaitForChild("Packets", 15))
local SD = ReplicatedStorage:WaitForChild("SharedData", 15)
local okw, WorldConfig = pcall(require, SD:WaitForChild("WorldConfig", 10))
local okg, GunShop = pcall(require, SD:WaitForChild("GunShopConfig", 10))
local oks, SkinCfg = pcall(require, SD:WaitForChild("GunSkinConfig", 10))
local okp, PetCfg = pcall(require, SD:WaitForChild("PetConfig", 10))
local oka, AbilityCfg = pcall(require, SD:WaitForChild("AbilityConfig", 10))
local okr, RebirthCfg = pcall(function()
	return require(ReplicatedStorage:WaitForChild("RebirthSystem", 10):WaitForChild("RebirthConfig", 10))
end)
local Course = ReplicatedStorage:WaitForChild("AutoplayCourse", 15)
if not (okw and okg and okr and Course and Packets) then
	warn("[warrior] the game's modules did not load:", WorldConfig, GunShop, RebirthCfg)
	return
end
local function A(name)
	return player:GetAttribute(name)
end
local function N(name)
	return tonumber(player:GetAttribute(name)) or 0
end

-- one Packets call that cannot park the caller: a Response packet yields until the server answers
local function send(name, ...)
	local p = Packets[name]
	if not p then
		first("no packet " .. name)
		return false
	end
	local args, done, res = table.pack(...), false, nil
	task.spawn(function()
		local ok, r = pcall(function()
			return p:Fire(table.unpack(args, 1, args.n))
		end)
		res = ok and r or nil
		done = true
	end)
	local t = os.clock()
	while not done and os.clock() - t < 4 do
		task.wait(0.05)
	end
	return done, res
end

-- movement -------------------------------------------------------------------
local function character()
	local ch = player.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	local root = ch and ch:FindFirstChild("HumanoidRootPart")
	if hum and root and hum.Health > 0 then
		return hum, root
	end
	return nil, nil
end

-- Hops of <= HOP_STEP; true when there. A hop that the server undid three times in a row ends the trip.
local function hopTo(pos, alive)
	local bad = 0
	for _ = 1, 80 do
		if alive and not alive() then
			return false, "stopped"
		end
		local hum, root = character()
		if not hum then
			return false, "no character"
		end
		local d = pos - root.Position
		if Vector3.new(d.X, 0, d.Z).Magnitude < 2.5 and math.abs(d.Y) < 8 then
			return true
		end
		local stepv = d.Magnitude > HOP_STEP and d.Unit * HOP_STEP or d
		local target = root.Position + stepv
		root.CFrame = CFrame.new(target)
		task.wait(HOP_GAP)
		local _, r2 = character()
		if not r2 then
			return false, "no character"
		end
		if (r2.Position - target).Magnitude > 8 then
			bad += 1
			if bad >= 3 then
				return false, "reverted"
			end
		else
			bad = 0
		end
	end
	return false, "hop timeout"
end

-- state ----------------------------------------------------------------------
local dead, gen = false, 0
local farmOn, trainOn = false, false
local rebirthOn, gunsOn, skinsOn, petsOn, abilitiesOn, claimsOn, potionsOn = false, false, false, false, false, false, false
local maxStageCap = 0 -- 0 = learn it
local trainSecs, farmSecs = TRAIN_SECS, FARM_SECS
local phase, phaseAt = "farm", os.clock()
local conns = {} -- RBXScriptConnections, disconnected on unload
local tokens = {} -- side-loop generation tokens; clearing the table ends the loops
local parked = {} -- [key] = os.clock() it may be tried again
local stageParked = {} -- [stage] = { dmg = DamageMult } where a lap died or timed out
local okAt = {} -- [stage] = lowest DamageMult a lap has finished that stage at
local maxSeen = 0 -- highest stage this session finished a lap at
local stats = { laps = 0, fails = 0, wins = 0, rebirths = 0, guns = 0, skins = 0, eggs = 0 }
local lapDepth = 0

local function isParked(key)
	return (parked[key] or 0) > os.clock()
end

local function alive()
	return not dead and (farmOn or trainOn)
end

-- farm -----------------------------------------------------------------------
local function worldRow()
	local ok, w = pcall(WorldConfig.Of, player)
	if ok and type(w) == "table" and w.FirstStage then
		return w
	end
	return { FirstStage = 1, LastStage = 15, Id = "Army" }
end

local function coursePoint(prefix, stage)
	local v = Course:GetAttribute(prefix .. stage)
	return typeof(v) == "Vector3" and v or nil
end

-- the world row names where its stages live ("GameMechanics.Stages", "World 2.GameMechanics.Stages")
local function stageFolder(stage)
	local ok, w = pcall(WorldConfig.ForStage, stage)
	local node = ok and type(w) == "table" and w.Stages and workspace
	for part in tostring(ok and type(w) == "table" and w.Stages or ""):gmatch("[^%.]+") do
		node = node and node:FindFirstChild(part)
	end
	return node and node:FindFirstChild("Stage" .. stage) or nil
end

-- the stage to try this lap: climb one past the best finished lap, stop under the first parked stage
local function chooseDepth()
	local w = worldRow()
	local last = w.LastStage
	if maxStageCap > 0 then
		last = math.min(last, maxStageCap)
	end
	local dmg = N("DamageMult")
	local open = w.FirstStage
	for s = w.FirstStage, last do
		local p = stageParked[s]
		if p and dmg < p.dmg * PARK_DAMAGE then
			break
		end
		stageParked[s] = nil
		-- a rebirth drops DamageMult to a fraction of what cleared this stage (8.3M -> 148K): do not expect the same
		if okAt[s] and dmg < okAt[s] * SAFE_FRACTION then
			break
		end
		open = s
	end
	local frontier = math.max(maxSeen, N("StageCleared"), w.FirstStage - 1) + 1
	return math.max(w.FirstStage, math.min(open, frontier, last)), w
end

-- The mobs are CLIENT rigs: workspace.Enemies stays empty mid-fight (probed), the models are "Guard 10_74847" and the
-- like under workspace.EnemyRigs_Client (there are several folders of that name). Positions inside the stage's lane only,
-- since the rigs of the stage before linger for a second after they die.
local function mobPositions(E, X)
	local out = {}
	local lo, hi = E.X - 10, (X and X.X or E.X + 70) + 10
	for _, f in ipairs(workspace:GetChildren()) do
		if f.Name == "EnemyRigs_Client" then
			for _, m in ipairs(f:GetChildren()) do
				if m:IsA("Model") and m.Name:find("_%d+$") then
					local ok, cf = pcall(m.GetPivot, m)
					local p = ok and cf.Position
					if p and p.X >= lo and p.X <= hi and math.abs(p.Z - E.Z) <= 30 then
						table.insert(out, p)
					end
				end
			end
		end
	end
	return out
end

-- Keep distance. Melee mobs sprint at ~24 studs/s (probed: Guards and Chargers crossed 90 studs in 3.5s) and the gun
-- reaches 45-90, so when one closes inside KITE_DIST the character hops to whichever spot of the lane is farthest from
-- every mob, if that gains KITE_GAIN studs: one hop of <=85 buys about three seconds. A Sniper holds 40-55 studs off
-- whatever you do, so it never triggers a hop on its own.
local kiteOn, lastKite, kites = true, 0, 0
local _, GunCfg = pcall(require, SD:WaitForChild("GunConfig", 10))
local function gunRange()
	local ok, r = pcall(GunCfg.RangeOf, A("EquippedGun"))
	return ok and tonumber(r) or 60
end
local function kite(n, E, stalled)
	local hum, root = character()
	local X = coursePoint("X", n)
	if not hum or os.clock() - lastKite < KITE_GAP then
		return
	end
	local mobs = mobPositions(E, X)
	if #mobs == 0 then
		return
	end
	local function clearance(p) -- distance to the nearest mob
		local best = math.huge
		for _, m in ipairs(mobs) do
			best = math.min(best, (Vector3.new(m.X, 0, m.Z) - Vector3.new(p.X, 0, p.Z)).Magnitude)
		end
		return best
	end
	local here = clearance(root.Position)
	local range = gunRange()
	local lo, hi = E.X + 2, (X and X.X or E.X + 70) - 3
	if here >= math.min(KITE_DIST, range * 0.5) then
		-- nobody is close, yet nothing has died for a while: a mob (a Sniper holds 40-55 studs off) is out of the gun's
		-- reach. Close in on the nearest one until it is inside 60% of the range, then the kite rule takes over again.
		if stalled and here > range * 0.8 then
			local nearest
			for _, m in ipairs(mobs) do
				if not nearest or (m - root.Position).Magnitude < (nearest - root.Position).Magnitude then
					nearest = m
				end
			end
			local dir = Vector3.new(root.Position.X - nearest.X, 0, root.Position.Z - nearest.Z)
			dir = dir.Magnitude > 0.5 and dir.Unit or Vector3.new(-1, 0, 0)
			local want = nearest + dir * (range * 0.6)
			lastKite = os.clock()
			root.CFrame = CFrame.new(math.clamp(want.X, lo, hi), 4, math.clamp(want.Z, E.Z - 12, E.Z + 12))
			first("approach hop", ("stage %d: nearest mob %.0f studs, gun range %.0f"):format(n, here, range))
		end
		return
	end
	local best, bestC = nil, here + KITE_GAIN
	for fx = 0, 1, 1 / 3 do -- (lo and hi were set above)
		for _, dz in ipairs({ -8, 0, 8 }) do
			local p = Vector3.new(lo + (hi - lo) * fx, 4, E.Z + dz)
			local c = clearance(p)
			if c > bestC then
				best, bestC = p, c
			end
		end
	end
	if not best then
		return -- the mobs are all round the lane: standing still is as good as any hop
	end
	lastKite = os.clock()
	kites += 1
	root.CFrame = CFrame.new(best)
	first("kite hop", ("stage %d: nearest mob %.0f studs, hopped to a spot %.0f from it"):format(n, here, bestC))
end

-- wait for stage n's fight: the encounter shows (EncounterRemaining > 0) then empties. A stage the run counter already
-- covers (StageClearedRun >= n when we crossed) has no fight at all. A fight ends on the clock only when it makes no
-- progress (the mob count has not dropped for FIGHT_STALL) or runs past FIGHT_TIMEOUT: kiting makes slow kills survivable.
local function fight(n, E, runAtCross)
	if runAtCross >= n then
		first("stage " .. n .. " has no fight (run counter was ahead)")
		task.wait(0.3)
		return true
	end
	local t, sawEnc, lastEnc, lastDrop = os.clock(), false, -1, os.clock()
	while os.clock() - t < FIGHT_TIMEOUT do
		if not alive() then
			return false, "stopped"
		end
		if not character() then
			return false, "died"
		end
		if kiteOn and E then
			pcall(kite, n, E, sawEnc and os.clock() - lastDrop > STALL_APPROACH)
		end
		local enc = N("EncounterRemaining")
		if enc > 0 then
			sawEnc = true
		end
		if enc ~= lastEnc then
			lastEnc, lastDrop = enc, os.clock()
		end
		if sawEnc and enc == 0 then
			return true
		end
		if not sawEnc and os.clock() - t > ENGAGE_WAIT and enc == 0 then
			first("stage " .. n .. " showed no fight within " .. ENGAGE_WAIT .. "s")
			return true
		end
		if sawEnc and os.clock() - lastDrop > FIGHT_STALL then
			return false, ("no kill for %ds (%d mobs left)"):format(FIGHT_STALL, enc)
		end
		task.wait(0.1)
	end
	return false, "fight timeout"
end

local function padTouch(depth)
	local f = stageFolder(depth)
	local pads = f and f:WaitForChild("WinPads", 3)
	local pad = pads and pads:FindFirstChild(A("x2Wins") == true and "Gamepass" or "Normal")
	local part = pad and pad:WaitForChild("Touch", 3)
	local _, root = character()
	if not (part and root) then
		return false, "pad not streamed"
	end
	local before, lapsBefore = N("Wins"), N("WinPadLaps")
	local function paid()
		return N("Wins") > before or N("WinPadLaps") > lapsBefore -- Wins alone can fall under a purchase made in the same second
	end
	local function waitPaid()
		local t = os.clock()
		while os.clock() - t < PAD_WAIT and not paid() do
			task.wait(0.1)
		end
		return paid()
	end
	firetouchinterest(root, part, 0)
	task.wait(0.2)
	firetouchinterest(root, part, 1)
	if not waitPaid() then -- the touch event can be dropped: stand on the pad itself and try once more
		first("pad touch dropped, standing on it")
		root.CFrame = CFrame.new(part.Position + Vector3.new(0, 3, 0))
		task.wait(0.4)
		firetouchinterest(root, part, 0)
		task.wait(0.2)
		firetouchinterest(root, part, 1)
		waitPaid()
	end
	if not paid() then
		log(("pad %d unpaid: Stage %s Run %s Arena %s Laps %s"):format(depth, tostring(A("Stage")), tostring(A("StageClearedRun")), tostring(A("StageArena")), tostring(A("WinPadLaps"))))
	end
	return paid(), N("Wins") - before
end

local function waitAlive(secs)
	local t = os.clock()
	while os.clock() - t < secs and alive() do
		if character() then
			return true
		end
		task.wait(0.2)
	end
	return character() ~= nil
end

-- one lap to `depth`; returns true when the pad paid
local function lap()
	local depth, w = chooseDepth()
	lapDepth = depth
	local e1 = coursePoint("E", w.FirstStage)
	if not e1 then
		say("farm: no course points yet")
		task.wait(2)
		return false
	end
	local t0, wins0 = os.clock(), N("Wins")
	step("lap " .. depth .. " / lobby")
	if not waitAlive(12) then
		return false
	end
	local ok, why = hopTo(Vector3.new(e1.X - 35, 4, e1.Z), alive)
	if not ok then
		say("lap: " .. tostring(why) .. " going to the lobby")
		task.wait(1)
		return false
	end
	for n = w.FirstStage, depth do
		local E = coursePoint("E", n)
		if not E then
			return false
		end
		step(("lap %d / stage %d cross"):format(depth, n))
		local okc, whyc = hopTo(Vector3.new(E.X - 3, 4, E.Z), alive)
		local _, root = character()
		if not (okc and root) then
			say(("lap %d: %s before stage %d"):format(depth, tostring(whyc), n))
			return false
		end
		local runAtCross = N("StageClearedRun")
		-- The Entrance is a 0.6-stud wall: land in it (hopping past never touches it) and stay until the server has
		-- recorded Stage = n. The pad pays by that attribute, so a 0.15s dwell that skipped it paid nothing.
		local crossed = false
		for attempt = 1, 2 do
			local _, r = character()
			if not r then
				return false
			end
			r.CFrame = CFrame.new(E.X + 0.2, 4, E.Z)
			local tc = os.clock()
			while os.clock() - tc < CROSS_WAIT and N("Stage") ~= n do
				task.wait(0.05)
			end
			if N("Stage") == n then
				crossed = true
				break
			end
			r.CFrame = CFrame.new(E.X - 3, 4, E.Z) -- step back out and cross again
			task.wait(0.3)
		end
		if not crossed then
			say(("lap %d: entrance %d did not register"):format(depth, n))
			log(("lap %d: entrance %d did not register (Stage %s)"):format(depth, n, tostring(A("Stage"))))
			return false
		end
		local _, r3 = character()
		if not r3 then
			return false
		end
		r3.CFrame = CFrame.new(E.X + STAND_PAST, 4, E.Z)
		step(("lap %d / stage %d fight"):format(depth, n))
		say(("lap to stage %d: fighting %d"):format(depth, n))
		local okf, whyf = fight(n, E, runAtCross)
		if not okf then
			if whyf ~= "stopped" then
				stageParked[n] = { dmg = N("DamageMult") }
				maxSeen = math.min(maxSeen, n - 1)
				stats.fails += 1
				log(("lap %d failed at stage %d: %s (hp %s, DamageMult %s, parked)"):format(depth, n, whyf, character() and "ok" or "dead", fmt(N("DamageMult"))))
				waitAlive(15)
			end
			return false
		end
	end
	step("lap " .. depth .. " / pad")
	local X, Ez = coursePoint("X", depth), coursePoint("E", depth)
	if X and Ez then -- the pad sits past the Exit, outside streaming range from where the fight was: go and let it load
		hopTo(Vector3.new(X.X - 4, 4, Ez.Z), alive)
	end
	local paid, got = padTouch(depth)
	if paid then
		stats.laps += 1
		stats.wins += got
		maxSeen = math.max(maxSeen, depth)
		for s = w.FirstStage, depth do
			okAt[s] = math.min(okAt[s] or math.huge, N("DamageMult"))
		end
		local dt = os.clock() - t0
		log(("lap %d ok: +%s Wins in %.1fs (%s/s), Wins %s"):format(depth, fmt(got), dt, fmt(got / dt), fmt(N("Wins"))))
		task.wait(0.4) -- the server moves us to the lobby right after the pay
		return true
	end
	first("pad did not pay", got)
	log(("lap %d: pad did not pay (%s); Wins %s -> %s"):format(depth, tostring(got), fmt(wins0), fmt(N("Wins"))))
	return false
end

-- train ----------------------------------------------------------------------
-- Only the world you stand in. World 2 and 3 have zones worth 10x more (AlienTarget1 x200 for 0 rebirths) but they sit
-- 1800 / 3600 studs away over void: a straight hop falls to y = -357 (probed), WorldTravel is the only way there.
local function targetModels()
	local out = {}
	local stages = tostring(worldRow().Stages or "")
	local rootName = stages:match("^([^%.]+)%.") -- "World 2.GameMechanics.Stages" -> "World 2"; World 1 has none
	local root = rootName and rootName ~= "GameMechanics" and workspace:FindFirstChild(rootName) or workspace
	local gm = root:FindFirstChild("GameMechanics")
	local folder = gm and gm:FindFirstChild("Targets")
	for _, m in ipairs(folder and folder:GetChildren() or {}) do
		if m:IsA("Model") and m:GetAttribute("ExpMult") then
			table.insert(out, m)
		end
	end
	return out
end

-- highest ExpMult the rebirths unlock; the gamepass zones count only when the matching attribute is on
local function bestTarget()
	local best
	for _, m in ipairs(targetModels()) do
		local gp = m:GetAttribute("GamepassKey")
		local ok = N("Rebirths") >= (m:GetAttribute("RebirthsRequired") or 0) and (not gp or A(gp) == true)
		if ok and (not best or m:GetAttribute("ExpMult") > best:GetAttribute("ExpMult")) then
			best = m
		end
	end
	return best
end

local lastTarget
local function trainSlice(secs)
	local m = bestTarget()
	if not m then
		say("train: no zone unlocked")
		task.wait(2)
		return
	end
	if m ~= lastTarget then
		lastTarget = m
		log(("training zone %s (x%s Exp)"):format(m.Name, tostring(m:GetAttribute("ExpMult"))))
	end
	local cf = m:GetBoundingBox()
	local t = os.clock()
	local offAt
	while alive() and os.clock() - t < secs do
		local hum, root = character()
		if not hum then
			waitAlive(12)
		elseif A("OnTarget") ~= true then
			offAt = offAt or os.clock()
			if os.clock() - offAt > 0.8 or (root.Position - cf.Position).Magnitude > 30 then
				step("train / hop onto " .. m.Name)
				hopTo(cf.Position, alive)
				offAt = nil
				task.wait(0.6) -- OnTarget is the server's answer: give it a tick
			end
		else
			offAt = nil
		end
		step("train / on " .. m.Name)
		say(("training zone %s, Exp %s/s"):format(m.Name, fmt(0)))
		task.wait(0.4)
	end
end

-- errands: guns, skins, eggs (the director walks; the rest are timers) ---------
local function ownedGuns()
	return csv(A("OwnedGuns"))
end

local function pressPrompt(prompt, confirm)
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 30
	for i = 1, PRESS_TRIES do
		pcall(fireproximityprompt, prompt)
		local t = os.clock()
		while os.clock() - t < CONFIRM / PRESS_TRIES + 0.4 do
			if confirm() then
				return true, i
			end
			task.wait(0.1)
		end
	end
	return confirm(), PRESS_TRIES
end

local function gunErrand()
	local owned = ownedGuns()
	local idx = GunShop.NextPurchasable(owned)
	local row = idx and GunShop.LADDER[idx]
	if not row or isParked("gun" .. idx) or N("Wins") < row.Cost then
		return false, row and row.Cost or math.huge
	end
	local btn = GunShop.FindButton(idx)
	local prompt = btn and btn:FindFirstChildWhichIsA("ProximityPrompt", true)
	local part = prompt and prompt:FindFirstAncestorWhichIsA("BasePart")
	if not part then
		parked["gun" .. idx] = os.clock() + PARK
		first("gun " .. row.Name .. " has no pad streamed in")
		return false, row.Cost
	end
	step("gun " .. row.Name .. " / hop")
	say(("buying %s (%s Wins)"):format(row.Name, fmt(row.Cost)))
	local ok, why = hopTo(part.Position + Vector3.new(0, 3, 0), alive)
	if not ok then
		parked["gun" .. idx] = os.clock() + PARK
		log("gun hop failed:", why)
		return false, row.Cost
	end
	task.wait(0.4)
	step("gun " .. row.Name .. " / press")
	local got, tries = pressPrompt(prompt, function()
		return ownedGuns()[row.Name] == true
	end)
	if got then
		stats.guns += 1
		log(("bought %s (press %d), Wins %s"):format(row.Name, tries, fmt(N("Wins"))))
		if A("EquippedGun") ~= row.Name then
			send("EquipGun", row.Name)
		end
		return true, row.Cost
	end
	parked["gun" .. idx] = os.clock() + PARK
	log(("gun %s: %d presses, not owned (Wins %s, cost %s)"):format(row.Name, tries, fmt(N("Wins")), fmt(row.Cost)))
	return false, row.Cost
end

-- What skins and eggs may spend: the Wins above the next gun's price (a gun of another world does not count: it is not
-- buyable from here), times SPEND_FRACTION. Without the reserve the cheap egg loop ate every Win the guns were waiting for.
local function budget()
	local idx = GunShop.NextPurchasable(ownedGuns())
	local row = idx and GunShop.LADDER[idx]
	local reserve = (row and (not row.World or row.World == worldRow().Id)) and row.Cost or 0
	return math.max(0, N("Wins") - reserve) * SPEND_FRACTION
end
assert(SPEND_FRACTION > 0 and SPEND_FRACTION <= 1, "SPEND_FRACTION")

local function skinTick() -- no body needed: GunSkinAction is one packet
	if not oks then
		return
	end
	local owned, have = csv(A("OwnedGunSkins")), budget()
	local pick, cost
	for id, s in pairs(SkinCfg.Skins) do
		if s.Source == "Wins" and s.Cost and not owned[id] and not isParked("skin" .. id) and s.Cost <= have then
			if not cost or s.Cost < cost then
				pick, cost = id, s.Cost
			end
		end
	end
	if not pick then
		return
	end
	send("GunSkinAction", pick)
	local t = os.clock()
	while os.clock() - t < CONFIRM and not csv(A("OwnedGunSkins"))[pick] do
		task.wait(0.1)
	end
	if csv(A("OwnedGunSkins"))[pick] then
		stats.skins += 1
		log(("bought skin %s (%s Wins)"):format(pick, fmt(cost)))
	else
		parked["skin" .. pick] = os.clock() + PARK
		log("skin " .. pick .. " refused (Wins " .. fmt(have) .. ")")
	end
end

local function eggTick()
	if not okp or N("PetCount") >= N("PetStorage") - 1 or A("EggHatching") == true then
		return
	end
	local have, pick, pickOrder = budget(), nil, -1
	for name, e in pairs(PetCfg.Eggs) do
		local wins = tostring(e.CostType or "Wins"):lower():find("win") ~= nil
		if wins and (not e.World or e.World == (worldRow().Id)) and e.Cost <= have and not isParked("egg" .. name) and (e.Order or 0) > pickOrder then
			pick, pickOrder = name, e.Order or 0
		end
	end
	if not pick then
		return
	end
	local before = N("PetCount")
	step("egg " .. pick)
	send("HatchEgg", pick, false)
	local t = os.clock()
	while os.clock() - t < 8 and N("PetCount") == before do
		task.wait(0.2)
	end
	if N("PetCount") > before then
		stats.eggs += 1
		log("hatched " .. pick .. ", pets " .. N("PetCount"))
		send("EquipBestPets")
	else
		parked["egg" .. pick] = os.clock() + PARK
		log("egg " .. pick .. " gave no pet (Wins " .. fmt(have) .. ")")
	end
end

-- director -------------------------------------------------------------------
local directorGen = 0
local function director(mine)
	local nextErrand = 0
	while alive() and directorGen == mine do
		local now = os.clock()
		if now >= nextErrand then
			nextErrand = now + ERRAND_EVERY
			if gunsOn then
				pcall(gunErrand)
			end
			if petsOn then
				pcall(eggTick)
			end
		end
		if farmOn and trainOn then
			local span = phase == "train" and trainSecs or farmSecs
			if os.clock() - phaseAt > span then
				phase = phase == "train" and "farm" or "train"
				phaseAt = os.clock()
				log("phase " .. phase)
			end
		else
			phase = farmOn and "farm" or "train"
		end
		if phase == "farm" then
			local ok, err = pcall(lap)
			if not ok then
				warn("[warrior] lap threw:", err)
				task.wait(1)
			end
		else
			local ok, err = pcall(trainSlice, TRAIN_SLICE)
			if not ok then
				warn("[warrior] train threw:", err)
				task.wait(1)
			end
		end
		task.wait()
	end
	if directorGen == mine then
		step("idle")
		say("idle")
	end
end

local function ensureDirector()
	if (farmOn or trainOn) and not (dead or tokens.director) then
		tokens.director = true
		directorGen += 1
		local mine = directorGen
		task.spawn(function()
			step("director")
			local ok, err = pcall(director, mine)
			if not ok then
				warn("[warrior] director died:", err)
			end
			if directorGen == mine then
				tokens.director = nil
			end
		end)
	end
end

-- side loops (no body needed) --------------------------------------------------
local function loopFlag(key, flag, every, body)
	return function(state)
		if state and not tokens[key] then
			gen += 1
			local mine = gen
			tokens[key] = mine
			task.spawn(function()
				while not dead and flag() and tokens[key] == mine do
					local ok, err = pcall(body)
					if not ok then
						warn("[warrior] " .. key .. ":", err)
					end
					task.wait(every)
				end
				if tokens[key] == mine then
					tokens[key] = nil
				end
			end)
		end
	end
end

local rebirthAt = 0
local function rebirthBody()
	local need = RebirthCfg.RequiredLevel(N("Rebirths"))
	if N("Level") >= need and os.clock() - rebirthAt > 6 then
		rebirthAt = os.clock()
		local before = N("Rebirths")
		step("rebirth")
		send("RebirthRequest")
		local t = os.clock()
		while os.clock() - t < 4 and N("Rebirths") == before do
			task.wait(0.2)
		end
		if N("Rebirths") > before then
			stats.rebirths += 1
			log(("rebirth %d (was level %d, needed %d)"):format(N("Rebirths"), need, need))
			if farmOn and trainOn then -- Level and DamageMult start over: climb back on the zone before the next lap
				phase, phaseAt = "train", os.clock()
			end
		else
			first("rebirth refused at level", N("Level"), "need", need)
		end
	end
end

local function skinBody()
	skinTick()
end

local abilityReady = {}
local function abilityBody()
	if not oka or not (N("EncounterRemaining") > 0 or A("OnTarget") == true) then
		return
	end
	local scale = tonumber(A("AbilityCooldownScale")) or 1
	for id in pairs(csv(A("EquippedAbilities"))) do
		if (abilityReady[id] or 0) <= os.clock() then
			local ok, def = pcall(AbilityCfg.Get, id)
			local cd = ok and type(def) == "table" and tonumber(def.Cooldown) or 10
			abilityReady[id] = os.clock() + cd * scale + 0.4
			send("FireAbility", id)
			first("ability fired " .. id)
		end
	end
end

local petsAt = 0
local function equipBody()
	if os.clock() - petsAt >= PETS_EVERY then
		petsAt = os.clock()
		send("EquipBestPets")
		send("EquipBestItems")
	end
end

local function claimsBody()
	if N("Spins") > 0 then
		send("WheelSpin")
		task.wait(4) -- the client reports the landing after its animation; the prize is credited around then
		send("WheelLanded")
		first("wheel spun")
	end
	send("DailyReward", "claim")
	local progress = N("PlaytimeProgress")
	local okc, cfg = pcall(function()
		return require(SD:WaitForChild("PlaytimeRewardsConfig", 5))
	end)
	if okc and type(cfg.TIERS) == "table" then
		for i, tier in ipairs(cfg.TIERS) do
			if type(tier) == "table" and (tonumber(tier.At) or math.huge) <= progress then
				send("ClaimFreeReward", "claim", tier.Index or i)
			end
		end
	end
	for i = 1, 3 do
		send("Missions", "claim", i)
	end
	send("Missions", "claim", "bonus")
end

local function potionsBody()
	if not (farmOn or trainOn) then
		return
	end
	for _, kind in ipairs({ "Win4Long", "Win4", "Win", "WinShort", "Exp4Long", "Exp4", "Exp", "ExpShort", "Coin" }) do
		local running = N(kind .. "BoostUntil") > workspace:GetServerTimeNow()
		if N("Potion" .. kind) > 0 and not running then
			send("UsePotion", kind)
			first("potion used " .. kind)
			task.wait(1)
		end
	end
end

local setRebirth = loopFlag("rebirth", function()
	return rebirthOn
end, REBIRTH_EVERY, rebirthBody)
local setSkins = loopFlag("skins", function()
	return skinsOn
end, ERRAND_EVERY * 2, skinBody)
local setAbilities = loopFlag("abilities", function()
	return abilitiesOn
end, 0.5, abilityBody)
local setPets = loopFlag("pets", function()
	return petsOn
end, 10, equipBody)
local setClaims = loopFlag("claims", function()
	return claimsOn
end, CLAIM_EVERY, claimsBody)
local setPotions = loopFlag("potions", function()
	return potionsOn
end, 20, potionsBody)
local antiAfk = loopFlag("afk", function()
	return farmOn or trainOn
end, ANTIAFK_EVERY, function()
	send("AntiAFK_Heartbeat")
end)

local function setFarm(state)
	farmOn = state
	if state then
		phase, phaseAt = "farm", os.clock()
		antiAfk(true)
		ensureDirector()
	end
end
local function setTrain(state)
	trainOn = state
	if state then
		phase = farmOn and phase or "train"
		phaseAt = os.clock()
		antiAfk(true)
		ensureDirector()
	end
end

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Warrior Evolution", statusBar = true })
if not Window then
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "swords")
local Farm = Tab:AddLeftGroupbox("Farm", "swords")
local Spend = Tab:AddRightGroupbox("Spend and claim", "coins")

Farm:AddToggle("Farm", {
	Text = "自动刷关卡",
	Tooltip = "沿关卡车道跳跃，服务器杀怪，然后触碰胜利踏板。每个成功圈爬一关，死亡处停放",
	Default = false,
	Callback = function(state)
		pcall(setFarm, state)
		if not state then
			say("farm off")
		end
	end,
})
Farm:AddToggle("Train", {
	Text = "自动训练",
	Tooltip = "站在重生解锁的最佳目标区域（线上无物时为经验）。同时开启刷取时两者按钟轮流",
	Default = false,
	Callback = function(state)
		pcall(setTrain, state)
		if not state then
			say("train off")
		end
	end,
})
Farm:AddInput("TrainSecs", {
	Text = "训练秒数（自动）",
	Default = tostring(TRAIN_SECS),
	Numeric = true,
	Finished = true,
	Tooltip = "只有刷取和训练都开时：刷取阶段前在区域的秒数",
	Callback = function(text)
		trainSecs = math.max(10, tonumber(text) or TRAIN_SECS)
	end,
})
Farm:AddInput("FarmSecs", {
	Text = "刷取秒数（自动）",
	Default = tostring(FARM_SECS),
	Numeric = true,
	Finished = true,
	Tooltip = "只有刷取和训练都开时：在区域前跑圈的秒数",
	Callback = function(text)
		farmSecs = math.max(10, tonumber(text) or FARM_SECS)
	end,
})
Farm:AddInput("MaxStage", {
	Text = "最高关卡（0=学习）",
	Default = "0",
	Numeric = true,
	Finished = true,
	Tooltip = "从不刷到比此关卡更深。0 让脚本一直爬到一次失败",
	Callback = function(text)
		maxStageCap = math.max(0, math.floor(tonumber(text) or 0))
	end,
})
Farm:AddToggle("Kite", {
	Text = "与怪物保持距离",
	Tooltip = "关卡战斗期间，每当怪物进入 30 stud 内就跳到离所有怪物最远的车道位置，避免慢杀变成近战死亡。没有它关卡 10 会在 4 秒内杀死角色",
	Default = true,
	Callback = function(state)
		kiteOn = state
	end,
})
local farmLine = Farm:AddLabel("-", true)

Spend:AddToggle("Rebirth", {
	Text = "自动重生",
	Tooltip = "等级达到游戏要求时立刻 RebirthRequest。只重置等级；胜利、枪和宠物保留。绝不使用 Robux 跳过",
	Default = false,
	Callback = function(state)
		rebirthOn = state
		pcall(setRebirth, state)
	end,
})
Spend:AddToggle("Guns", {
	Text = "自动购买最佳枪械",
	Tooltip = "胜利足够时跳到下一个梯子踏板，按购买提示并装备。绝不购买 Robux 枪产品",
	Default = false,
	Callback = function(state)
		gunsOn = state
	end,
})
Spend:AddToggle("Skins", {
	Text = "自动购买皮肤",
	Tooltip = "用 GunSkinAction 购买最便宜的未拥有胜利皮肤，最多花超过下一把枪价格一半的胜利。跳过 Robux 皮肤和转盘皮肤",
	Default = false,
	Callback = function(state)
		skinsOn = state
		pcall(setSkins, state)
	end,
})
Spend:AddToggle("Pets", {
	Text = "蛋与宠物",
	Tooltip = "孵化最便宜的、最多花超过下一把枪价格一半胜利的最优胜利蛋（宠物提高经验倍率），然后每 2 分钟装备最佳宠物和物品。跳过 Robux 和代币蛋",
	Default = false,
	Callback = function(state)
		petsOn = state
		pcall(setPets, state)
	end,
})
Spend:AddToggle("Abilities", {
	Text = "自动能力",
	Tooltip = "战斗或训练区域运行时，在冷却时对每个已装备能力使用 FireAbility",
	Default = false,
	Callback = function(state)
		abilitiesOn = state
		pcall(setAbilities, state)
	end,
})
Spend:AddToggle("Claims", {
	Text = "免费领取",
	Tooltip = "每 90 秒转盘、每日奖励、时长等级和任务。服务器决定可领取项；这里不花 Robux",
	Default = false,
	Callback = function(state)
		claimsOn = state
		pcall(setClaims, state)
	end,
})
Spend:AddToggle("Potions", {
	Text = "使用药水",
	Tooltip = "农场或训练开启且该类型未生效时，饮用你拥有的胜利 / 力量 / 金币药水",
	Default = false,
	Callback = function(state)
		potionsOn = state
		pcall(setPotions, state)
	end,
})

local note, nextStrip = "idle", 0
local lastW, lastE, lastAt, rateW, rateE = N("Wins"), N("ExpEarned"), os.clock(), 0, 0
table.insert(conns, RunService.Heartbeat:Connect(function()
	if pending.now then
		note, pending.now = pending.now, nil
	end
	local now = os.clock()
	if now < nextStrip then
		return
	end
	nextStrip = now + 0.5
	if now - lastAt >= 10 then
		rateW, rateE = (N("Wins") - lastW) / (now - lastAt), (N("ExpEarned") - lastE) / (now - lastAt)
		lastW, lastE, lastAt = N("Wins"), N("ExpEarned"), now
		if farmOn or trainOn then
			log(("rate: Wins %s/s, Exp %s/s (phase %s, stage %d, level %d, rebirths %d)"):format(fmt(rateW), fmt(rateE), phase, lapDepth, N("Level"), N("Rebirths")))
		end
	end
	local need = okr and RebirthCfg.RequiredLevel(N("Rebirths")) or 0
	pcall(farmLine.SetText, farmLine, ("%s phase, stage %d (best %d), next rebirth at level %d"):format(phase, lapDepth, maxSeen, need))
	pcall(Window.SetStatus, Window, {
		{ "Wins", fmt(N("Wins")) },
		{ "Power", fmt(N("TotalPower")) },
		{ "Level", N("Level") },
		{ "Rebirths", N("Rebirths") },
		{ "Gun", tostring(A("EquippedGun") or "-") },
		{ "Wins/s", fmt(rateW) },
		{ "Exp/s", fmt(rateE) },
		{ "Now", note },
	})
end))

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("WarriorEvolution", {})

table.insert(conns, player.Idled:Connect(function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end))

-- watchdog: a parked director cannot report itself
task.spawn(function()
	while not dead do
		task.wait(5)
		if (farmOn or trainOn) and os.clock() - markAt > STUCK_AFTER and mark ~= "idle" then
			warn(("[warrior] stuck %ds at: %s"):format(os.clock() - markAt, mark))
			markAt = os.clock()
		end
	end
end)

-- close ----------------------------------------------------------------------
local function stopAll()
	farmOn, trainOn = false, false
	rebirthOn, gunsOn, skinsOn, petsOn, abilitiesOn, claimsOn, potionsOn = false, false, false, false, false, false, false
	gen += 1
	directorGen += 1
	table.clear(tokens) -- the loops compare their own token against this table and end
	dead = true
end

Library:OnUnload(function()
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
	stopAll()
	getgenv().warriorEvoStop = nil
end)

getgenv().warriorEvoStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().warriorEvoStop = nil
end
