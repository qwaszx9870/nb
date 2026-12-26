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

--[[ Wish for Anime -- wishes, places, collects, merges, sells, upgrades, rebirths and fights gates (106516810880035)

     WISH     : wishes the moment the server's cooldown lets it, skipping the card reveal. Measured: 6
                wishes / 20s against the game's own auto-wish's 5 (the server gap was 1.3s early in the
                session and ~3.3s later, cause unknown). Uses whatever wish you have equipped. Pauses
                the game's own auto-wish while on and hands it back after.
     PLACE    : fills empty podiums with your best cards, then swaps the weakest placed card out for a
                better one. "Best" is the server's own income number for every card (the Gates roster),
                so mutations, colossal, giant, stars and levels all count. Works from anywhere.
     COLLECT  : teleports to as few spots on your plot as cover every podium (2 for 10), collects, and
                puts you back where you were. The server only pays within ~17 studs of a podium.
     MERGE    : 5 plain copies -> 1 colossal card (3x income), from anywhere, no cutscene.
     SELL     : sells plain copies of the rarities you tick. Never mutated, colossal, giant or starred
                cards, never one that out-earns your weakest placed card, and (with Merge on) keeps 4 of
                a name for the next merge.
     UPGRADES : the three global upgrades (Money Mult, Wish Luck, Mutation Luck) and the cards on your
                podiums, cheapest payback first. Anything that pays itself back inside PAYBACK seconds is
                bought; with Rebirth on, nothing else is, so the rebirth comes first.
     REBIRTH  : rebirths as soon as you can pay, then equips the best wish you have unlocked.
     GATES    : teleports to the Battle Gates NPC, starts the deepest stage your team survives with Auto
                Replay on, and goes back. Steps down after a quick defeat, up after a long run.
     REWARDS  : every live code, daily, playtime and index tickets; quest claims on their own toggle.

     Mechanics (probed through the bridge, 2026-11-25):
       Roll("Auto"|"Manual", dice) -> ({ {name=...} }, code). code 2 = too fast, 4 = inventory full
         (500), 6 = jackpot (wants "Manual"). The dice argument is ignored: the server rolls the
         equipped one. EquipDice above your rebirth is refused (code 5).
       Place(podium) places the held Tool; Remove(podium) gives it back. UpgradeFish(podium, "single").
       Collect(podium) pays at 9/10/17 studs, refused at 18/29/39. Merge(name, giant) -> colossal.
       Sell(name, mutation, all, colossal, giant, stars) works 174 studs from the sell NPC.
       Upgrade("U_Money"); price 100 * 1.65^level (luck ones 150 * 1.65^level), +0.1 per level.
       Rebirth: price ProgressionConfig.GetRebirthPrice(rebirth); resets money only (upgrades, cards
         and card levels stay).
       TowerBattle "Start" {Stage, Team} is refused away from the Gates NPC ("Move closer"); once
         running it goes on from anywhere, and the game's own battle controller sends the per-floor
         Ready. "SetAutoReplay" true makes the server restart it after each defeat.
     Not wired: the AutoCollect / x2 speed gamepass pads, rebirth skip, every Robux product, Jackpot /
       Hacker dice buys, traits / grades / auras / stat rerolls (they spend Tickets), the quest shop,
       Gate unlocks (stage 7 costs 1000 Quest Coins, 8+ cost 1e18+ cash), Research (rebirth 30), guilds,
       trading, the pumpkin event, group reward (needs the group).

     RightControl opens / closes the panel (so does the Zegion logo).
     Stop: getgenv().wishAnimeStop() ]]

-- config ---------------------------------------------------------------------
local ROLL_GAP = 1.25 -- GeneralConfig.ROLL_COOLDOWN; a reply of code 2 retries after RETRY_FAST
local RETRY_FAST = 0.25 -- the server's real gap moves (1.3s early in a session, ~3.3s later): poll for it
local FULL_WAIT = 5 -- inventory full: look again this often (Merge / Sell make room)
local REMOTE_TIMEOUT = 6 -- an InvokeServer that has not answered by now is given up on
local ROSTER_AGE = 4 -- the server's card list is re-requested once it is older than this
local PLACE_EVERY = 3
local SWAP_MARGIN = 1.15 -- swap a placed card out only for one that earns this much more
local PODIUM_BACKOFF = 60 -- a podium that refused a Place is left alone this long (locked ones)
local COLLECT_EVERY = 15 -- raise to teleport less often; the podiums keep counting meanwhile
local COLLECT_REACH = 15 -- studs from a stop to a podium's pad (paid at 17, refused at 18)
local SETTLE = 0.45 -- after a teleport, before the server is asked anything
local MERGE_EVERY = 4
local MERGE_NEED = 5 -- GeneralConfig.MERGE_REQUIRED
local SELL_EVERY = 3
local SELL_KEEP = 4 -- copies of a name kept for the next merge while Merge is on
local SELL_PER_PASS = 25
local UPGRADE_EVERY = 2
local PAYBACK = 120 -- seconds; an upgrade that pays back faster is bought even before a rebirth
local LUCK_SHARE = 0.1 -- a luck upgrade is bought when it costs at most this share of your cash
local REBIRTH_EVERY = 3
local GATE_EVERY = 8
local GATE_QUICK = 2 -- a defeat at or below this floor counts as "too hard": one stage down
local GATE_STEP_UP = 40 -- a run that reaches this floor leaves and tries one stage deeper
local GATE_RETRY = 900 -- a stage that was too hard is not tried again for this long
local REWARD_EVERY = 30
local WATCHDOG = 60 -- a loop that has not finished a pass in this long is reported in F9

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

if getgenv and getgenv().wishAnimeStop then
	getgenv().wishAnimeStop() -- re-running must not stack a second panel or loop
end

local function log(...)
	print("[wishanime]", ...)
end
local said = {}
local function first(key, ...)
	if not said[key] then
		said[key] = true
		log("first", key, ...)
	end
end

-- The strip is drained from a Heartbeat (our own identity); a loop thread writing to the window
-- throws "lacking capability Plugin" after its first task.wait.
local pending, lastSaid = nil, nil
local function say(msg)
	pending = msg
	if msg ~= lastSaid then
		lastSaid = msg
		log(msg)
	end
end

-- game -----------------------------------------------------------------------
local PS = player:WaitForChild("PlayerScripts")
local ok, Network, Remotes, CDM, TowerConfig, DiceConfig, DiceEquipment, Progression, UpgradesConfig, ItemsConfig, CodesConfig, QuestConfig, RarityOrder =
	pcall(function()
		local Shared = ReplicatedStorage.Shared
		return require(Shared.Utils.Network),
			require(Shared.Constants.Remotes),
			require(game:GetService("StarterPlayer").StarterPlayerScripts.Manager.ClientDataManager), -- the live copy (PlayerScripts' is empty)
			require(Shared.Config.TowerConfig),
			require(Shared.Config.DiceConfig),
			require(Shared.Config.DiceEquipment),
			require(Shared.Config.ProgressionConfig),
			require(Shared.Config.UpgradesConfig),
			require(Shared.Config.ItemsConfig),
			require(Shared.Config.CodesConfig),
			require(Shared.Config.QuestConfig),
			require(Shared.Constants.RarityOrder)
	end)
if not ok then
	warn("[wishanime] the game's modules did not load:", Network)
	return
end
-- The game's own controllers, for pausing its auto-wish and reading whether a gate run is live.
local RollController = select(2, pcall(require, PS.Controller.RollController))
local BattleController = select(2, pcall(require, PS.Controller.TowerBattleController))

local function data()
	return CDM:GetData()
end

local function ticked(values)
	local set = {}
	for k, v in pairs(values) do
		if type(v) == "string" then
			set[v] = true
		elseif v then
			set[k] = true
		end
	end
	return set
end
assert(ticked({ "a", "b" }).b and ticked({ a = true }).a and not ticked({ a = false }).a, "ticked reads both shapes")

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
assert(fmt(25000) == "25K" and fmt(88e6) == "88M" and fmt(100) == "100", "fmt")

-- InvokeServer has no timeout; a server that never answers would park the loop forever.
local function invoke(name, ...)
	local res
	local args = table.pack(...)
	task.spawn(function()
		res = table.pack(pcall(Network.InvokeServer, Network, name, table.unpack(args, 1, args.n)))
	end)
	local t0 = os.clock()
	while not res and os.clock() - t0 < REMOTE_TIMEOUT do
		task.wait()
	end
	if not res then
		first("timeout " .. tostring(name), "no answer in", REMOTE_TIMEOUT, "s")
		return nil
	end
	if not res[1] then
		first("error " .. tostring(name), res[2])
		return nil
	end
	return table.unpack(res, 2, res.n)
end
local function fire(name, ...)
	pcall(Network.FireServer, Network, name, ...)
end

local function myPlot()
	local plots = workspace:FindFirstChild("Plots")
	return plots and plots:FindFirstChild(player.Name .. "'s plot")
end
local function root()
	local c = player.Character
	return c and c:FindFirstChild("HumanoidRootPart"), c and c:FindFirstChildOfClass("Humanoid")
end
local function cash()
	local d = data()
	return d and tonumber(d.Money) or 0
end
local function cps()
	return tonumber(player:GetAttribute("CardIncomePerSecond")) or 0
end

-- One character, several loops that teleport it: Collect and Gates take turns.
local busy = false
local function claim(fn)
	while busy do
		task.wait(0.1)
	end
	busy = true
	local okc, err = pcall(fn)
	busy = false
	if not okc then
		warn("[wishanime] move failed:", err)
	end
end

local function tp(pos)
	local hrp = root()
	if not hrp then
		return false
	end
	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.CFrame = CFrame.new(pos)
	task.wait(SETTLE)
	hrp = root()
	return hrp ~= nil and (hrp.Position - pos).Magnitude < 8
end

-- roster ---------------------------------------------------------------------
-- The server's card list: every card (Inventory:{GUID} / PlacedItems:<podium>) with its real income.
local roster, rosterAt = nil, 0
local conns = {}
table.insert(
	conns,
	Network:ConnectEvent(TowerConfig.Remote, function(kind, payload)
		if kind == "Roster" and type(payload) == "table" and type(payload.Entries) == "table" then
			roster, rosterAt = payload.Entries, os.clock()
		end
	end)
)
local function getRoster()
	if os.clock() - rosterAt > ROSTER_AGE then
		local asked = os.clock()
		fire(TowerConfig.Remote, "Roster")
		while rosterAt < asked and os.clock() - asked < 4 do
			task.wait(0.05)
		end
	end
	return roster or {}
end

local function toolByGuid(guid)
	for _, t in ipairs(player.Backpack:GetChildren()) do
		if t:IsA("Tool") and t:GetAttribute("GUID") == guid then
			return t
		end
	end
	local c = player.Character
	local held = c and c:FindFirstChildWhichIsA("Tool")
	if held and held:GetAttribute("GUID") == guid then
		return held
	end
	return nil
end

local function plain(t)
	return not (t:GetAttribute("m") or t:GetAttribute("colossal") or t:GetAttribute("giant") or (tonumber(t:GetAttribute("stars")) or 0) > 0)
end

-- the loop factory -----------------------------------------------------------
-- One generation counter per row: off-then-on inside an interval must not leave two threads.
local stats = { wishes = 0, placed = 0, swapped = 0, collected = 0, merged = 0, sold = 0, upgrades = 0, rebirths = 0, gates = 0 }
local beats = {}
local loops = {}
local function makeLoop(name, every, body, onSet)
	local st = { on = false, gen = 0 }
	function st.set(on)
		st.on = on
		st.gen += 1
		local mine = st.gen
		if onSet then
			pcall(onSet, on)
		end
		if not on then
			beats[name] = nil
			return
		end
		task.spawn(function()
			local function alive()
				return st.on and st.gen == mine
			end
			while alive() do
				beats[name] = os.clock()
				local okb, err = pcall(body, alive)
				if not okb then
					warn("[wishanime] " .. name .. ":", err)
				end
				task.wait(type(every) == "function" and every() or every)
			end
		end)
	end
	loops[name] = st
	return st
end

-- wish -----------------------------------------------------------------------
local gameAutoWas = nil
local wishLoop = makeLoop("wish", 0.03, function(alive)
	local d = data()
	if not d then
		task.wait(1)
		return
	end
	local dice = DiceEquipment.GetRollDice(d)
	local mode = DiceEquipment.RequiresManualRoll(d) and "Manual" or "Auto"
	local t0 = os.clock()
	local got, code = invoke(Remotes.ROLL, mode, dice)
	if type(got) == "table" then
		stats.wishes += #got
		local wait = ROLL_GAP - (os.clock() - t0)
		if wait > 0 and alive() then
			task.wait(wait)
		end
	elseif code == 2 then
		task.wait(RETRY_FAST)
	elseif code == 4 then
		say("inventory full (500): Merge / Sell make room")
		task.wait(FULL_WAIT)
	elseif code == 6 then
		first("jackpot", "a jackpot wish wants Manual; next call sends it")
		invoke(Remotes.ROLL, "Manual", dice)
	else
		first("roll code " .. tostring(code), "dice", dice)
		task.wait(1)
	end
end, function(on)
	-- The game's auto-wish fires the same remote and would eat our cooldown.
	if type(RollController) ~= "table" then
		return
	end
	if on then
		if gameAutoWas == nil then
			gameAutoWas = RollController.autoRoll == true
		end
		RollController.autoRoll = false
	elseif gameAutoWas ~= nil then
		RollController.autoRoll = gameAutoWas
		if gameAutoWas then
			pcall(RollController.LaunchRoll, RollController)
		end
		gameAutoWas = nil
	end
end)

-- place ----------------------------------------------------------------------
local podiumBad = {}
local function podiumNames()
	local plot = myPlot()
	local out = {}
	for _, p in ipairs(plot and plot.Podiums:GetChildren() or {}) do
		out[#out + 1] = p.Name
	end
	table.sort(out, function(a, b)
		return (tonumber(a) or 0) < (tonumber(b) or 0)
	end)
	return out
end

local function placeOn(podium, entry)
	local tool = toolByGuid(entry.Id:sub(#"Inventory:" + 1))
	local _, hum = root()
	if not tool or not hum then
		return false
	end
	pcall(hum.EquipTool, hum, tool)
	task.wait(0.15)
	local placed = invoke(Remotes.PLACE, podium)
	pcall(hum.UnequipTools, hum)
	if placed then
		rosterAt = 0 -- the list changed
		return true
	end
	podiumBad[podium] = os.clock()
	first("place refused " .. podium, entry.Name)
	return false
end

local placeLoop = makeLoop("place", PLACE_EVERY, function(alive)
	local entries = getRoster()
	local placed, inv = {}, {}
	for _, e in ipairs(entries) do
		local pod = type(e.Id) == "string" and e.Id:match("^PlacedItems:(.+)$")
		if pod then
			placed[pod] = e
		elseif type(e.Id) == "string" and e.Id:find("^Inventory:") then
			inv[#inv + 1] = e
		end
	end
	table.sort(inv, function(a, b)
		return (a.Income or 0) > (b.Income or 0)
	end)
	local nextBest = 1
	for _, pod in ipairs(podiumNames()) do
		if not alive() or not inv[nextBest] then
			break
		end
		if not placed[pod] and os.clock() - (podiumBad[pod] or -1e9) > PODIUM_BACKOFF then
			if placeOn(pod, inv[nextBest]) then
				stats.placed += 1
				say(("placed %s on podium %s (%s/s)"):format(inv[nextBest].Name, pod, fmt(inv[nextBest].Income)))
				nextBest += 1
			end
		end
	end
	-- one swap per pass: the weakest placed card that is not fighting a gate
	local weakest
	for pod, e in pairs(placed) do
		if not e.InBattle and (not weakest or (e.Income or 0) < (weakest.e.Income or 0)) then
			weakest = { pod = pod, e = e }
		end
	end
	local best = inv[nextBest]
	if alive() and weakest and best and (best.Income or 0) > (weakest.e.Income or 0) * SWAP_MARGIN then
		if invoke(Remotes.REMOVE, weakest.pod) then
			task.wait(0.3)
			if placeOn(weakest.pod, best) then
				stats.swapped += 1
				say(("swapped %s (%s/s) for %s (%s/s) on podium %s"):format(weakest.e.Name, fmt(weakest.e.Income), best.Name, fmt(best.Income), weakest.pod))
			end
		end
	end
end)

-- collect --------------------------------------------------------------------
-- Fewest stops that put every filled podium's pad within reach (greedy over pads and pad midpoints).
local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end
local function planStops(pads, reach)
	local cands = {}
	for i, a in ipairs(pads) do
		cands[#cands + 1] = a.pos
		for j = i + 1, #pads do
			cands[#cands + 1] = (a.pos + pads[j].pos) / 2
		end
	end
	local left, stops = {}, {}
	for i in ipairs(pads) do
		left[i] = true
	end
	while next(left) do
		local bestC, bestSet = nil, nil
		for _, c in ipairs(cands) do
			local set = {}
			for i in pairs(left) do
				if (flat(pads[i].pos) - flat(c)).Magnitude <= reach then
					set[#set + 1] = i
				end
			end
			if not bestSet or #set > #bestSet then
				bestC, bestSet = c, set
			end
		end
		if not bestSet or #bestSet == 0 then
			break
		end
		local names = {}
		for _, i in ipairs(bestSet) do
			left[i] = nil
			names[#names + 1] = pads[i].name
		end
		stops[#stops + 1] = { pos = bestC, names = names }
	end
	return stops
end
do -- the plot as probed: two rows of five, 18 apart, pads 12 apart -> 2 stops
	local pads = {}
	for i = 0, 4 do
		pads[#pads + 1] = { name = "a" .. i, pos = Vector3.new(130, 0, -75 - 12 * i) }
		pads[#pads + 1] = { name = "b" .. i, pos = Vector3.new(148, 0, -75 - 12 * i) }
	end
	local s = planStops(pads, COLLECT_REACH)
	local n = 0
	for _, st in ipairs(s) do
		n += #st.names
	end
	assert(n == 10 and #s <= 4, "planStops covers every pad")
end

local collectLoop = makeLoop("collect", COLLECT_EVERY, function(alive)
	local plot = myPlot()
	if not plot then
		return
	end
	local pads = {}
	for _, p in ipairs(plot.Podiums:GetChildren()) do
		local pad = p:FindFirstChild("Collect")
		if pad and plot.Items:FindFirstChild(p.Name) then
			pads[#pads + 1] = { name = p.Name, pos = pad.Position }
		end
	end
	if #pads == 0 then
		return
	end
	local stops = planStops(pads, COLLECT_REACH)
	claim(function()
		local hrp = root()
		if not hrp or not alive() then
			return
		end
		local back = hrp.CFrame
		local m0 = cash()
		for _, st in ipairs(stops) do
			if not alive() then
				break
			end
			if tp(st.pos + Vector3.new(0, 3, 0)) then
				for _, name in ipairs(st.names) do
					fire(Remotes.COLLECT, name)
				end
				task.wait(0.35)
			else
				first("collect tp", "did not arrive at", st.pos)
			end
		end
		local h = root()
		if h then
			h.CFrame = back
		end
		task.wait(0.5)
		local got = cash() - m0
		if got > 0 then
			stats.collected += got
			say(("collected %s from %d podiums in %d stops"):format(fmt(got), #pads, #stops))
		end
	end)
end)

-- merge ----------------------------------------------------------------------
local mergeLoop = makeLoop("merge", MERGE_EVERY, function(alive)
	local count = {}
	for _, t in ipairs(player.Backpack:GetChildren()) do
		local n = t:IsA("Tool") and t:GetAttribute("n")
		if n and not t:GetAttribute("m") and not t:GetAttribute("colossal") and (tonumber(t:GetAttribute("stars")) or 0) == 0 then
			local key = n .. (t:GetAttribute("giant") and "|g" or "")
			count[key] = (count[key] or 0) + 1
		end
	end
	for key, n in pairs(count) do
		if not alive() then
			break
		end
		if n >= MERGE_NEED then
			local name, g = key:match("^(.-)(|?g?)$")
			local r = invoke(Remotes.MERGE, name, g == "|g")
			if type(r) == "table" and r.success then
				stats.merged += 1
				say(("merged 5 %s -> colossal%s"):format(name, g == "|g" and " giant" or ""))
				rosterAt = 0
			else
				first("merge " .. key, type(r) == "table" and r.error or r)
			end
			task.wait(0.5)
		end
	end
end)

-- sell -----------------------------------------------------------------------
local sellRarity = {}
local sellLoop = makeLoop("sell", SELL_EVERY, function(alive)
	if not next(sellRarity) then
		return
	end
	local floorIncome = math.huge -- the weakest placed card: nothing at or above it is junk
	local incomeByGuid = {}
	for _, e in ipairs(getRoster()) do
		if type(e.Id) == "string" then
			if e.Id:find("^PlacedItems:") then
				floorIncome = math.min(floorIncome, e.Income or 0)
			else
				incomeByGuid[e.Id:sub(#"Inventory:" + 1)] = e.Income or 0
			end
		end
	end
	if floorIncome == math.huge then
		return -- nothing placed yet: Place gets first pick, sell nothing
	end
	local copies, plainCount = {}, {}
	for _, t in ipairs(player.Backpack:GetChildren()) do
		local n = t:IsA("Tool") and t:GetAttribute("n")
		local item = n and ItemsConfig.Items[n]
		if item and plain(t) then
			plainCount[n] = (plainCount[n] or 0) + 1
			if sellRarity[item.Rarity] and (incomeByGuid[t:GetAttribute("GUID")] or math.huge) < floorIncome then
				copies[n] = (copies[n] or 0) + 1
			end
		end
	end
	local merging = loops.merge.on
	local keep = merging and SELL_KEEP or 0
	local done = 0
	for n, c in pairs(copies) do
		if merging and plainCount[n] >= MERGE_NEED then
			continue -- Merge takes these first; selling now would race it for the same copies
		end
		for _ = 1, c - keep do
			if not alive() or done >= SELL_PER_PASS then
				return
			end
			fire(Remotes.SELL, n, nil, false, false, false, nil)
			done += 1
			stats.sold += 1
			task.wait(0.2)
		end
	end
	if done > 0 then
		say(("sold %d junk cards"):format(done))
	end
end)

-- upgrades -------------------------------------------------------------------
local GLOBAL = { "U_Money", "U_RollLuck", "U_MutationLuck" }
local globalOn = {}
local podiumUpOn = false
local function reserve()
	local d = data()
	if loops.rebirth and loops.rebirth.on and d then
		return Progression.GetRebirthPrice(tonumber(d.Rebirth) or 0) or 0
	end
	return 0
end
-- Buy when it pays back inside PAYBACK seconds, or when the cash above the rebirth reserve covers it.
local function affordable(price, payback)
	local m = cash()
	if price > m then
		return false
	end
	return (payback and payback <= PAYBACK) or m - price >= reserve()
end

local upgradeLoop = makeLoop("upgrade", UPGRADE_EVERY, function(alive)
	for _ = 1, 15 do -- up to 15 purchases a pass, re-ranked after each
		if not alive() then
			return
		end
		local d = data()
		if not d then
			return
		end
		local best -- { kind, id, price, score }: lowest payback first; luck has none and scores PAYBACK
		for _, id in ipairs(GLOBAL) do
			local cfg = UpgradesConfig[id]
			local lvl = tonumber(d.Upgrades and d.Upgrades[id]) or 0
			if globalOn[id] and cfg and lvl < (cfg.Max or 90) then
				local price = cfg.GetPrice(lvl)
				local payback, okBuy
				if id == "U_Money" then
					local gain = cps() * 0.1 / (1 + 0.1 * lvl) -- +0.1 on a multiplier that is 1 + 0.1 * level
					payback = gain > 0 and price / gain or math.huge
					okBuy = affordable(price, payback)
				else
					payback = math.huge
					okBuy = price <= cash() * LUCK_SHARE and affordable(price, nil)
				end
				local score = payback < math.huge and payback or PAYBACK
				if okBuy and (not best or score < best.score) then
					best = { kind = "global", id = id, price = price, score = score }
				end
			end
		end
		if podiumUpOn then
			local plot = myPlot()
			local income = {}
			for _, e in ipairs(getRoster()) do
				local pod = type(e.Id) == "string" and e.Id:match("^PlacedItems:(.+)$")
				if pod then
					income[pod] = e.Income or 0
				end
			end
			for _, p in ipairs(plot and plot.Podiums:GetChildren() or {}) do
				local bm = p:FindFirstChild("Buy/Max")
				local price = bm and tonumber(bm:GetAttribute("Cost"))
				local lvl = bm and tonumber(bm:GetAttribute("Level")) or 1
				if price and price > 0 and income[p.Name] and lvl < 100 then
					local gain = income[p.Name] * 0.04 / (1 + 0.04 * (lvl - 1))
					local payback = gain > 0 and price / gain or math.huge
					if affordable(price, payback) and (not best or payback < best.score) then
						best = { kind = "podium", id = p.Name, price = price, score = payback }
					end
				end
			end
		end
		if not best then
			return
		end
		local okUp
		if best.kind == "global" then
			okUp = invoke(Remotes.UPGRADE, best.id)
		else
			okUp = invoke(Remotes.UPGRADE_FISH, best.id, "single")
		end
		if not okUp then
			first("upgrade refused " .. best.id, fmt(best.price))
			return
		end
		stats.upgrades += 1
		say(("upgraded %s for %s"):format(best.kind == "global" and best.id or ("podium " .. best.id), fmt(best.price)))
		task.wait(0.25)
	end
end)

-- rebirth --------------------------------------------------------------------
local function bestDice(d)
	local best, order = nil, -1
	for name, cfg in pairs(DiceConfig.Dice) do
		if not cfg.LegacyOnly and DiceEquipment.IsPermanent(d, name) and (cfg.Order or 0) > order then
			best, order = name, cfg.Order or 0
		end
	end
	return best
end
local rebirthLoop = makeLoop("rebirth", REBIRTH_EVERY, function()
	local d = data()
	if not d then
		return
	end
	local want = bestDice(d)
	if want and DiceEquipment.GetActive(d) ~= want and DiceEquipment.GetQueuedDice(d) == nil then
		if invoke(Remotes.EQUIP_DICE, want) then
			say("equipped " .. want)
		end
	end
	local r = tonumber(d.Rebirth) or 0
	local price = Progression.GetRebirthPrice(r)
	if price and cash() >= price then
		local okR, code = invoke(Remotes.REBIRTH)
		if okR then
			stats.rebirths += 1
			say(("rebirth %d -> %d for %s"):format(r, r + 1, fmt(price)))
		elseif code == 3 then
			say("rebirth limit reached")
		else
			first("rebirth code " .. tostring(code), fmt(price))
		end
	end
end)

-- gates ----------------------------------------------------------------------
local gate = { run = nil, floor = 0, stage = nil, tooHard = {}, startedAt = 0, note = "off" }
table.insert(
	conns,
	Network:ConnectEvent(TowerConfig.Remote, function(kind, p)
		if type(p) ~= "table" then
			return
		end
		if kind == "Started" then
			gate.run, gate.floor, gate.stage = p.Run, 0, p.Stage
		elseif kind == "FloorCleared" and p.Run == gate.run then
			gate.floor = tonumber(p.Floor) or gate.floor
		elseif kind == "Finished" and p.Run == gate.run then
			if p.Reason == "Defeated" and (tonumber(p.Floor) or 0) <= GATE_QUICK and p.Stage then
				gate.tooHard[p.Stage] = os.clock()
			end
			if not p.Replaying then
				gate.run = nil
			end
		elseif kind == "Rejected" then
			gate.note = tostring(p.Message)
		end
	end)
)
local function gateNpc()
	local ev = workspace:FindFirstChild("FishFightEvent")
	local part = ev and ev:FindFirstChild("Gates", true)
	return part and part:IsA("BasePart") and part.Position or nil
end
local function stagePick()
	local d = data()
	local pick
	for _, s in ipairs(TowerConfig.Stages) do
		if TowerConfig.IsStageOpen(s) and TowerConfig.IsUnlocked(s, d) and os.clock() - (gate.tooHard[s.Id] or -1e9) > GATE_RETRY then
			pick = s.Id -- the deepest one that is open, unlocked and not recently too hard
		end
	end
	return pick
end
local function gateActive()
	return type(BattleController) == "table" and BattleController.Active == true
end
local function leaveGate()
	fire(TowerConfig.Remote, "SetAutoReplay", false)
	local run = gate.run or (type(BattleController) == "table" and BattleController.run)
	if run then
		fire(TowerConfig.Remote, "Leave", { Run = run })
	end
end

local gateLoop = makeLoop("gates", GATE_EVERY, function(alive)
	if gateActive() then
		-- the current stage keeps losing on floor 0 under Auto Replay: leave so the pick goes one down
		if gate.stage and os.clock() - (gate.tooHard[gate.stage] or -1e9) < GATE_RETRY then
			leaveGate()
			gate.note = gate.stage .. " too hard, stepping down"
		elseif gate.floor >= GATE_STEP_UP and gate.stage then
			local pick = stagePick()
			local deeper
			for i, s in ipairs(TowerConfig.Stages) do
				if s.Id == gate.stage and TowerConfig.Stages[i + 1] and TowerConfig.IsUnlocked(TowerConfig.Stages[i + 1], data()) then
					deeper = TowerConfig.Stages[i + 1].Id
				end
			end
			if deeper and deeper == pick then
				leaveGate()
				gate.note = ("floor %d on %s, trying %s"):format(gate.floor, gate.stage, deeper)
			end
		else
			gate.note = ("%s floor %d"):format(tostring(gate.stage), gate.floor)
		end
		return
	end
	local stage, npc = stagePick(), gateNpc()
	if not stage or not npc then
		gate.note = not npc and "Gates NPC not loaded" or "no stage open"
		return
	end
	local team = {}
	local entries = table.clone(getRoster())
	table.sort(entries, function(a, b)
		return (a.Power or 0) > (b.Power or 0)
	end)
	for i = 1, math.min(TowerConfig.TeamSize or 3, #entries) do
		team[i] = entries[i].Id
	end
	if #team == 0 then
		return
	end
	claim(function()
		local hrp = root()
		if not hrp or not alive() then
			return
		end
		local back = hrp.CFrame
		if tp(npc + Vector3.new(-1.5, 3, -1)) then
			gate.run = nil
			fire(TowerConfig.Remote, "Start", { Stage = stage, Team = team })
			local t0 = os.clock()
			while not gate.run and os.clock() - t0 < 6 do
				task.wait(0.1)
			end
		end
		local h = root()
		if h then
			h.CFrame = back
		end
	end)
	if gate.run then
		fire(TowerConfig.Remote, "SetAutoReplay", true)
		fire(TowerConfig.Remote, "SetHidden", { Run = gate.run, Hidden = true })
		stats.gates += 1
		gate.note = "started " .. stage
		say("gate started: " .. stage)
	else
		first("gate start", stage, gate.note)
	end
end, function(on)
	if not on then
		leaveGate()
		gate.note = "off"
	end
end)

-- rewards --------------------------------------------------------------------
local codesTried = {}
local lastIndex = 0
local rewardLoop = makeLoop("rewards", REWARD_EVERY, function()
	local d = data() or {}
	local redeemed = d.RedeemedCodes or {}
	for code, cfg in pairs(CodesConfig) do
		if type(cfg) == "table" and not cfg.Expired and not codesTried[code] and not redeemed[code] and not table.find(redeemed, code) then
			codesTried[code] = true
			local okC, msg = invoke(Remotes.REDEEM_CODE, code)
			log("code", code, okC, msg)
		end
	end
	local function findTable(...)
		for i = 1, select("#", ...) do
			local v = select(i, ...)
			if type(v) == "table" then
				return v
			end
		end
		return nil
	end
	local daily = findTable(invoke(Remotes.DAILY_REWARD, "Status"))
	if daily and daily.CanClaim then
		log("daily", invoke(Remotes.DAILY_REWARD, "Claim"))
	end
	local p = table.pack(invoke(Remotes.PLAYTIME_REWARD, "Status")) -- (true, nil, secondsLeft, rewardName, claimed)
	local left = tonumber(p[3])
	if left and left <= 0 and p[5] ~= true then
		log("playtime", invoke(Remotes.PLAYTIME_REWARD, "Claim"))
	end
	if os.clock() - lastIndex > 300 then
		lastIndex = os.clock()
		invoke(Remotes.CLAIM_INDEX_TICKETS)
	end
end)

local questLoop = makeLoop("quests", REWARD_EVERY, function(alive)
	local snap = invoke(QuestConfig.Remote, "Snapshot")
	if type(snap) ~= "table" or type(snap.Periods) ~= "table" then
		return
	end
	for period, pd in pairs(snap.Periods) do
		for id, q in pairs(pd.Quests or {}) do
			if alive() and q.Complete and not q.Claimed then
				local r = invoke(QuestConfig.Remote, "Claim", period, id, pd.Cycle)
				say(("quest %s %s: %s"):format(period, id, type(r) == "table" and tostring(r.Message) or tostring(r)))
			end
		end
	end
end)

-- watchdog: a loop that has not started a pass in WATCHDOG seconds is parked in a yield
task.spawn(function()
	while true do
		task.wait(10)
		for name, t in pairs(beats) do
			if os.clock() - t > WATCHDOG then
				warn("[wishanime] stuck:", name, "no pass for", math.floor(os.clock() - t), "s")
				beats[name] = os.clock()
			end
		end
		if not next(loops) then
			break
		end
	end
end)

-- gui ------------------------------------------------------------------------
local PANEL_URL = "https://raw.githubusercontent.com/odessan/Zegion/main/panel_obsidian.lua"
local panel = loadstring(game:HttpGet(PANEL_URL))()
local Window, Library = panel({ game = "Wish for Anime", statusBar = true })
if not Window then
	return -- panel_obsidian.lua already said why
end

local Tab = Window:AddTab("Main", "sparkles")
local Farm = Tab:AddLeftGroupbox("Wish & plot", "sparkles")
local Cards = Tab:AddLeftGroupbox("Cards", "layers")
local Spend = Tab:AddRightGroupbox("Spend", "trending-up")
local Extra = Tab:AddRightGroupbox("Gates & rewards", "swords")

local function toggle(box, idx, text, tip, loop)
	box:AddToggle(idx, {
		Text = text,
		Tooltip = tip,
		Default = false,
		Callback = function(state)
			pcall(loop.set, state)
		end,
	})
end

toggle(Farm, "Wish", "Auto Wish", "Wishes on the server's 1.25s cooldown with your equipped wish. Pauses the game's own auto-wish while on", wishLoop)
toggle(Farm, "Place", "Auto Place best", "Fills empty podiums with your best cards and swaps the weakest placed card for a better one (server's own income numbers). From anywhere", placeLoop)
toggle(Farm, "Collect", "Auto Collect", "Teleports to as few spots on your plot as reach every podium, collects, and puts you back. Every " .. COLLECT_EVERY .. "s", collectLoop)

toggle(Cards, "Merge", "Auto Merge", "5 plain copies of a card -> 1 colossal (3x income). From anywhere", mergeLoop)
toggle(Cards, "Sell", "Auto Sell junk", "Sells plain copies of the ticked rarities. Never mutated, colossal, giant or starred cards, never one that beats your weakest placed card; keeps 4 for the next merge while Merge is on", sellLoop)
local rarities = {}
for name, v in pairs(RarityOrder) do
	if type(v) == "number" then
		rarities[#rarities + 1] = name
	end
end
table.sort(rarities, function(a, b)
	return RarityOrder[a] < RarityOrder[b]
end)
local SELL_DEFAULT = { "Common", "Uncommon" }
for _, r in ipairs(SELL_DEFAULT) do
	sellRarity[r] = true -- Default does not fire the callback
end
Cards:AddDropdown("SellRarity", {
	Text = "出售稀有度",
	Values = rarities,
	Default = SELL_DEFAULT,
	Multi = true,
	Callback = function(picked)
		table.clear(sellRarity)
		for r in pairs(ticked(picked)) do
			sellRarity[r] = true
		end
	end,
})

toggle(Spend, "Upgrade", "Auto Upgrade", "Buys the ticked upgrades below, cheapest first. Anything paying back inside " .. PAYBACK .. "s is bought; with Rebirth on, nothing else", upgradeLoop)
local upValues = { "Money Mult", "Wish Luck", "Mutation Luck", "Podium cards" }
local upIds = { ["Money Mult"] = "U_Money", ["Wish Luck"] = "U_RollLuck", ["Mutation Luck"] = "U_MutationLuck" }
local UP_DEFAULT = { "Money Mult", "Podium cards" }
globalOn.U_Money, podiumUpOn = true, true
Spend:AddDropdown("UpgradeKinds", {
	Text = "升级",
	Values = upValues,
	Default = UP_DEFAULT,
	Multi = true,
	Callback = function(picked)
		local set = ticked(picked)
		table.clear(globalOn)
		for label, id in pairs(upIds) do
			globalOn[id] = set[label] == true
		end
		podiumUpOn = set["Podium cards"] == true
	end,
})
toggle(Spend, "Rebirth", "Auto Rebirth + best wish", "Rebirths the moment you can pay (money resets; upgrades and cards stay), then equips the best wish you have unlocked", rebirthLoop)

toggle(Extra, "Gates", "Auto Gates", "Teleports to the Battle Gates NPC, starts the deepest stage your team survives with Auto Replay, and goes back. Leaves the run when turned off", gateLoop)
toggle(Extra, "Rewards", "Auto Rewards", "Live codes, daily, playtime and index tickets", rewardLoop)
toggle(Extra, "Quests", "Auto Quest claims", "Claims hourly, daily and weekly quests the moment they complete", questLoop)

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
		local d = data() or {}
		local plot = myPlot()
		pcall(Window.SetStatus, Window, {
			{ "Cash", fmt(d.Money) },
			{ "Income", fmt(cps()) .. "/s" },
			{ "Rebirth", tostring(d.Rebirth or "?") },
			{ "Wishes", stats.wishes },
			{ "Placed", ("%d/%d"):format(plot and #plot.Items:GetChildren() or 0, plot and #plot.Podiums:GetChildren() or 0) },
			{ "Bag", #player.Backpack:GetChildren() },
			{ "Merged", stats.merged },
			{ "Sold", stats.sold },
			{ "Gate", gate.note },
			{ "Now", note },
		})
	end)
)

Window:SetStatusAction("Unload", function()
	Library:Unload()
end, true)

-- last, so the autoload finds every control
Window:AddSettingsTab("WishForAnime", {})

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
	for _, st in pairs(loops) do
		pcall(st.set, false) -- Wish hands the game's auto-wish back, Gates leaves its run
	end
	table.clear(loops)
	for _, c in ipairs(conns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	table.clear(conns)
end

Library:OnUnload(function()
	stopAll()
	getgenv().wishAnimeStop = nil
end)

getgenv().wishAnimeStop = function()
	stopAll()
	pcall(function()
		Library:Unload()
	end)
	getgenv().wishAnimeStop = nil
end
