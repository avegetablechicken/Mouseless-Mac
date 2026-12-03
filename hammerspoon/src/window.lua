-- Window movement / resize parameters (user-configurable)
local windowParams = KeybindingConfigs["parameters"] or {}
local moveStep = windowParams.windowMoveStep or 20
local resizeStep = windowParams.windowResizeStep or 100

-- Global window-related hotkeys
local winHK = KeybindingConfigs.hotkeys.global or {}

-- Cache original window frames for toggle-style maximize.
-- The cache is cleared whenever the window is moved or resized
-- by non-maximize (non-filling) operations.
local frameCacheMaximize = {}

local legacyWindowLayout = OS_VERSION < OS.Sequoia
local withWindowBuffer = LoadBuf.withWindowBuffer
local restoreHK
local function setWindowFrame(win, frame)
  if restoreHK and restoreHK.enabled then
    local previous = win:frame()
    if previous ~= frame then
      withWindowBuffer(win, function(buffer) buffer.previousLayoutFrame = previous end)
    end
  end
  win:setFrame(frame)
end

-- Functions in this file fall into two categories:
--
-- 1) Internal hotkey handlers
--    - Invoked directly by Hammerspoon hotkeys
--
-- 2) URL-triggered handlers
--    - Invoked via hs.urlevent
--    - Intended for external tools (e.g. Karabiner) to trigger

local function focusedWindowExist()
  return hs.window.focusedWindow() ~= nil
end

local function focusedWindowWrapper(fn)
  return function()
    local win = hs.window.focusedWindow()
    if win then return fn(win) end
  end
end

-- Create a window-operation hotkey.
local function newWindow(spec, message, pressedfn, releasedfn, repeatedfn, ...)
  pressedfn = focusedWindowWrapper(pressedfn)
  if releasedfn then
    releasedfn = focusedWindowWrapper(releasedfn)
  end
  if repeatedfn then
    repeatedfn = focusedWindowWrapper(repeatedfn)
  end
  local hotkey = newHotkeySpec(spec, message, pressedfn, releasedfn, repeatedfn, ...)
  if hotkey == nil then return nil end
  hotkey.kind = HK.WIN_OP
  hotkey.condition = focusedWindowExist
  return hotkey
end

-- Bind a window-operation hotkey.
local function bindWindow(spec, message, pressedfn, releasedfn, repeatedfn, ...)
  pressedfn = focusedWindowWrapper(pressedfn)
  if releasedfn then
    releasedfn = focusedWindowWrapper(releasedfn)
  end
  if repeatedfn then
    repeatedfn = focusedWindowWrapper(repeatedfn)
  end
  local hotkey = bindHotkeySpec(spec, message, pressedfn, releasedfn, repeatedfn, ...)
  if hotkey == nil then return nil end
  hotkey.kind = HK.WIN_OP
  hotkey.condition = focusedWindowExist
  return hotkey
end

-- Bind a window-movement hotkey.
local function bindMoveWindow(hkID, message, fn, repeatable)
  local spec = winHK[hkID]
  if spec == nil then return end
  local newFn = function(win)
    fn(win)
    -- Any manual move/resize invalidates the cached maximize frame
    frameCacheMaximize[win:id()] = nil
  end
  local repeatedfn = repeatable and newFn or nil
  local hotkey = bindWindow(spec, message, newFn, nil, repeatedfn)
  hotkey.subkind = HK.WIN_OP_.MOVE
  return hotkey
end

-- Register URL handlers for window movement operations.
local windowMoveToFuncs = {}
local windowMoveTowardsFuncs = {}
local function bindURLEventForWindowMove()
  hs.urlevent.bind("windowmove", function(eventName, params)
    local fn
    if params["mode"] == "to" then
      fn = windowMoveToFuncs[params["direction"]]
    elseif params["mode"] == "towards" then
      fn = windowMoveTowardsFuncs[params["direction"]]
    end
    if fn then
      local win = hs.window.focusedWindow()
      if win then fn(win) end
    end
  end)
end

-- Bind a window-move action to a URL-accessible entry point.
--
-- This function is used to expose window movement operations
-- to external programs through hs.urlevent.
local function bindMoveWindowURL(direction, mode, fn)
  local newFn = function(win)
    fn(win)
    frameCacheMaximize[win:id()] = nil
  end
  if mode == 1 then
    windowMoveToFuncs[direction] = newFn
  elseif mode == 2 then
    windowMoveTowardsFuncs[direction] = newFn
  end
end

-- Register URL handlers for window resize operations.
local windowResizeFuncs = {}
local function bindURLEventForWindowResize()
  hs.urlevent.bind("windowresize", function(eventName, params)
    local fn = windowResizeFuncs[params["mode"]]
    if fn then
      local win = hs.window.focusedWindow()
      if win then fn(win) end
    end
  end)
end

-- Bind a window-resize action to a URL-accessible entry point.
local function bindResizeWindowURL(mode, fn)
  local newFn = fn
  if mode ~= "max" then
    newFn = function(win)
      fn(win)
      frameCacheMaximize[win:id()] = nil
    end
  end
  windowResizeFuncs[mode] = newFn
end

-- Create a window resize hotkey.
local function newResizeWindow(hkID, message, fn, repeatable)
  local spec = winHK[hkID]
  if spec == nil then return end
  local newFn = fn
  if hkID ~= "fill" then
    newFn = function(win)
      fn(win)
      frameCacheMaximize[win:id()] = nil
    end
  end
  local repeatedfn = repeatable and newFn or nil
  local hotkey = newWindow(spec, message, newFn, nil, repeatedfn)
  hotkey.subkind = HK.WIN_OP_.MOVE_RESIZE
  return hotkey
end

-- Bind a window-resize hotkey.
local function bindResizeWindow(hkID, message, fn, repeatable)
  local spec = winHK[hkID]
  if spec == nil then return end
  local newFn = fn
  if hkID ~= "fill" then
    newFn = function(win)
      fn(win)
      frameCacheMaximize[win:id()] = nil
    end
  end
  local repeatedfn = repeatable and newFn or nil
  local hotkey = bindWindow(spec, message, newFn, nil, repeatedfn)
  hotkey.subkind = HK.WIN_OP_.MOVE_RESIZE
  return hotkey
end

-- Create or bind a window resize hotkey that may conflict with system behavior.
HotkeysResizeConflictedSinceSequia = {}
local function newResizeWindowMayConflict(...)
  if legacyWindowLayout then return bindResizeWindow(...) end
  local hotkey
  if FLAGS["LOADING"] and FLAGS["NO_MOVE_RESIZE"] then
    hotkey = bindResizeWindow(...)
  else
    hotkey = newResizeWindow(...)
  end
  tinsert(HotkeysResizeConflictedSinceSequia, hotkey)
  return hotkey
end

-- continuously move the focused window

-- Move towards top-left
bindMoveWindow("moveTowardsTopLeft", "Move towards Top-Left",
function(win)
  local f = win:frame()

  f.x = f.x - moveStep
  f.y = f.y - moveStep
  setWindowFrame(win, f)
end)

-- Move towards top
bindMoveWindow("moveTowardsTop", "Move towards Top",
function(win)
  local f = win:frame()

  f.y = f.y - moveStep
  setWindowFrame(win, f)
end)

-- Move towards top-right
bindMoveWindow("moveTowardsTopRight", "Move towards Top-Right",
function(win)
  local f = win:frame()

  f.x = f.x + moveStep
  f.y = f.y - moveStep
  setWindowFrame(win, f)
end)

-- Move towards left
bindMoveWindow("moveTowardsLeft", "Move towards Left",
function(win)
  local f = win:frame()

  f.x = f.x - moveStep
  setWindowFrame(win, f)
end)

-- Move towards right
bindMoveWindow("moveTowardsRight", "Move towards Right",
function(win)
  local f = win:frame()

  f.x = f.x + moveStep
  setWindowFrame(win, f)
end)

-- Move towards bottom-left
bindMoveWindow("moveTowardsBottomLeft", "Move towards Bottom-Left",
function(win)
  local f = win:frame()

  f.x = f.x - moveStep
  f.y = f.y + moveStep
  setWindowFrame(win, f)
end)

-- Move towards bottom
bindMoveWindow("moveTowardsBottom", "Move towards Bottom",
function(win)
  local f = win:frame()

  f.y = f.y + moveStep
  setWindowFrame(win, f)
end)

-- Move towards bottom-right
bindMoveWindow("moveTowardsBottomRight", "Move towards Bottom-Right",
function(win)
  local f = win:frame()

  f.x = f.x + moveStep
  f.y = f.y + moveStep
  setWindowFrame(win, f)
end)

-- Get the usable screen frame for a window.
--
-- This function adjusts the screen frame to account for system UI
-- elements (e.g. Stage Manager), so window positioning aligns with
-- what the user visually perceives as available space.
local windowManagerId = "com.apple.WindowManager"
local function getScreenFrame(win)
  local frame = win:screen():frame()
  local manager = find(windowManagerId)
  if manager then
    local groups = getc(toappui(manager), AX.Group)
    local g = tfind(groups or {}, function(g)
      return g.AXPosition.x == frame.x
    end)
    if g then
      local maxW = 0
      local buttons = getc(g, AX.List, 1, AX.Button) or {}
      if buttons[1] then
        if buttons[1].AXPosition.x > g.AXPosition.x then
          foreach(buttons, function(bt)
            if bt.AXSize.w > maxW then maxW = bt.AXSize.w end
          end)
        end
        maxW = (math.ceil(maxW / 10) - 3) * 10
        frame.w = frame.w - maxW
        if buttons[1].AXPosition.x - g.AXPosition.x < g.AXSize.w / 2 then
          frame.x = frame.x + maxW
        end
      end
    end
  end
  return frame
end

-- Move and zoom to left half
newResizeWindowMayConflict("zoomToLeftHalf", "Zoom To Left Half",
function(win)
  local f = win:frame()
  local screen = win:screen()
  local max = screen:frame()
  f.x = max.x
  f.y = max.y
  f.w = max.w / 2
  f.h = max.h
  setWindowFrame(win, f)
end)

-- Move and zoom to right half
newResizeWindowMayConflict("zoomToRightHalf", "Zoom To Right Half",
function(win)
  local f = win:frame()
  local screen = win:screen()
  local max = screen:frame()
  f.x = max.x + max.w / 2
  f.y = max.y
  f.w = max.w / 2
  f.h = max.h
  setWindowFrame(win, f)
end)

-- Move and zoom to top half
newResizeWindowMayConflict("zoomToTopHalf", "Zoom To Top Half",
function(win)
  local f = win:frame()
  local screen = win:screen()
  local max = screen:frame()
  f.x = max.x
  f.y = max.y
  f.w = max.w
  f.h = max.h / 2
  setWindowFrame(win, f)
end)

-- Move and zoom to bottom half
newResizeWindowMayConflict("zoomToBottomHalf", "Zoom To Bottom Half",
function(win)
  local f = win:frame()
  local screen = win:screen()
  local max = screen:frame()
  f.x = max.x
  f.y = max.y + max.h / 2
  f.w = max.w
  f.h = max.h / 2
  setWindowFrame(win, f)
end)

-- Move and zoom to top-left quadrant
bindResizeWindow("zoomToTopLeft", "Zoom to Top-Left",
function(win)
  local f = win:frame()
  local screen = win:screen()
  local max = screen:frame()
  f.x = max.x
  f.y = max.y
  f.w = max.w / 2
  f.h = max.h / 2
  setWindowFrame(win, f)
end)

-- Move and zoom to top-right quadrant
bindResizeWindow("zoomToTopRight", "Zoom to Top-Right",
function(win)
  local f = win:frame()
  local screen = win:screen()
  local max = screen:frame()
  f.x = max.x + max.w / 2
  f.y = max.y
  f.w = max.w / 2
  f.h = max.h / 2
  setWindowFrame(win, f)
end)

-- Move and zoom to bottom-left quadrant
bindResizeWindow("zoomToBottomLeft", "Zoom to Bottom-Left",
function(win)
  local f = win:frame()
  local screen = win:screen()
  local max = screen:frame()
  f.x = max.x
  f.y = max.y + max.h / 2
  f.w = max.w / 2
  f.h = max.h / 2
  setWindowFrame(win, f)
end)

-- Move and zoom to bottom-right quadrant
bindResizeWindow("zoomToBottomRight", "Zoom to Bottom-Right",
function(win)
  local f = win:frame()
  local screen = win:screen()
  local max = screen:frame()
  f.x = max.x + max.h / 2
  f.y = max.y + max.h / 2
  f.w = max.w / 2
  f.h = max.h / 2
  setWindowFrame(win, f)
end)

-- Move and zoom to left 1/3
bindResizeWindow("zoomToLeft1/3", "Zoom to Left 1/3",
function(win)
  local f = win:frame()
  local screen = win:screen()
  local max = screen:frame()
  f.x = max.x
  f.y = max.y
  f.w = max.w / 3
  f.h = max.h
  setWindowFrame(win, f)
end)

-- Move and zoom to right 1/3
bindResizeWindow("zoomToRight1/3", "Zoom to Right 1/3",
function(win)
  local f = win:frame()
  local screen = win:screen()
  local max = screen:frame()
  f.x = max.x + max.w * 2 / 3
  f.y = max.y
  f.w = max.w / 3
  f.h = max.h
  setWindowFrame(win, f)
end)

-- Move and zoom to left 2/3
bindResizeWindow("zoomToLeft2/3", "Zoom to Left 2/3",
function(win)
  local f = win:frame()
  local screen = win:screen()
  local max = screen:frame()
  f.x = max.x
  f.y = max.y
  f.w = max.w * 2 / 3
  f.h = max.h
  setWindowFrame(win, f)
end)

-- Move and zoom to right 2/3
bindResizeWindow("zoomToRight2/3", "Zoom to Right 2/3",
function(win)
  local f = win:frame()
  local screen = win:screen()
  local max = screen:frame()
  f.x = max.x + max.w / 3
  f.y = max.y
  f.w = max.w * 2 / 3
  f.h = max.h
  setWindowFrame(win, f)
end)

-- Toggle maximize for the focused window.
-- If the window is already maximized via this hotkey, restore
-- it to its previously cached frame.
local fillHK = newResizeWindowMayConflict("fill", "Fill",
function(win)
  if frameCacheMaximize[win:id()] then
    setWindowFrame(win, frameCacheMaximize[win:id()])
    frameCacheMaximize[win:id()] = nil
  else
    frameCacheMaximize[win:id()] = win:frame()
    local screen = win:screen()
    local max = screen:frame()
    setWindowFrame(win, max)
  end
end)
if fillHK then fillHK.subkind = HK.PRIVELLEGE end

-- Resize window by dragging a single border inward or outward.
-- The opposite border remains fixed.
local function bindResizeBorderWindow(...)
  local hotkey = bindResizeWindow(...)
  if hotkey then hotkey.subkind = HK.WIN_OP_.INPLACE_RESIZE end
  return hotkey
end

-- Expand left border
bindResizeBorderWindow("leftBorderExpand", "Expand Left Border",
function(win)
  local f = win:frame()
  local screen = win:screen()
  local max = screen:frame()

  local r = f.x + f.w
  f.x = math.max(max.x, f.x - resizeStep)
  f.w = r - f.x
  setWindowFrame(win, f)
end)

-- Shrink left border
bindResizeBorderWindow("leftBorderShrink", "Shrink Left Border",
function(win)
  local f = win:frame()

  local r = f.x + f.w
  f.w = math.max(resizeStep, f.w - resizeStep)
  f.x = r - f.w
  setWindowFrame(win, f)
end)

-- Expand right border
bindResizeBorderWindow("rightBorderExpand", "Expand Right Border",
function(win)
  local f = win:frame()
  local screen = win:screen()
  local max = screen:frame()

  f.w = math.min(max.x + max.w - f.x, f.w + resizeStep)
  setWindowFrame(win, f)
end)

-- Shrink right border
bindResizeBorderWindow("rightBorderShrink", "Shrink Right Border",
function(win)
  local f = win:frame()

  f.w = math.max(resizeStep, f.w - resizeStep)
  setWindowFrame(win, f)
end)

-- Expand top border
bindResizeBorderWindow("topBorderExpand", "Expand Top Border",
function(win)
  local f = win:frame()
  local screen = win:screen()
  local max = screen:frame()

  local b = f.y + f.h
  f.y = math.max(max.y, f.y - resizeStep)
  f.h = b - f.y
  setWindowFrame(win, f)
end)

-- Shrink top border
bindResizeBorderWindow("topBorderShrink", "Shrink Top Border",
function(win)
  local f = win:frame()

  local b = f.y + f.h
  f.h = math.max(resizeStep, f.h - resizeStep)
  f.y = b - f.h
  setWindowFrame(win, f)
end)

-- Expand bottom border
bindResizeBorderWindow("bottomBorderExpand", "Expand Bottom Border",
function(win)
  local f = win:frame()
  local screen = win:screen()
  local max = screen:frame()

  f.h = math.min(max.y + max.h - f.y, f.h + resizeStep)
  setWindowFrame(win, f)
end)

-- Shrink bottom border
bindResizeBorderWindow("bottomBorderShrink", "Shrink Bottom Border",
function(win)
  local f = win:frame()

  f.h = math.max(resizeStep, f.h - resizeStep)
  setWindowFrame(win, f)
end)

-- Move to top-left
bindMoveWindow("moveToTopLeft", "Move to Top-Left",
function(win)
  local f = win:frame()
  local max = getScreenFrame(win)

  f.x = max.x
  f.y = max.y
  setWindowFrame(win, f)
end)

-- Move to top
bindMoveWindow("moveToTop", "Move to Top",
function(win)
  local f = win:frame()
  local screen = win:screen()
  local max = screen:frame()

  f.y = max.y
  setWindowFrame(win, f)
end)

-- Move to top-right
bindMoveWindow("moveToTopRight", "Move to Top-Right",
function(win)
  local f = win:frame()
  local max = getScreenFrame(win)

  f.x = max.x + max.w - f.w
  f.y = max.y
  setWindowFrame(win, f)
end)

-- Move to left
bindMoveWindow("moveToLeft", "Move to Left",
function(win)
  local f = win:frame()
  local max = getScreenFrame(win)

  f.x = max.x
  setWindowFrame(win, f)
end)

-- Move to center
local centerHK = newResizeWindowMayConflict("moveToCenter", "Center",
function(win)
  local f = win:frame()
  local screen = win:screen()
  local max = screen:frame()

  -- make the bahavior consistent with the system "Center" shortcut
  f.x = max.x + math.ceil((max.w - f.w) / 2)
  f.y = max.y + math.ceil((max.h - f.h + 1) / 2)
  setWindowFrame(win, f)
end)
if centerHK then centerHK.subkind = HK.PRIVELLEGE end

restoreHK = newResizeWindowMayConflict("returnToPreviousSize", "Return to Previous Size", function(win)
  withWindowBuffer(win, function(buffer)
    if buffer.previousLayoutFrame then
      win:setFrame(buffer.previousLayoutFrame)
      buffer.previousLayoutFrame = nil
    end
  end)
end)

-- Move to right
bindMoveWindow("moveToRight", "Move to Right",
function(win)
  local f = win:frame()
  local max = getScreenFrame(win)

  f.x = max.x + max.w - f.w
  setWindowFrame(win, f)
end)

-- Move to bottom-left
bindMoveWindow("moveToBottomLeft", "Move to Bottom-Left",
function(win)
  local f = win:frame()
  local max = getScreenFrame(win)

  f.x = max.x
  f.y = max.y + max.h - f.h
  setWindowFrame(win, f)
end)

-- Move to bottom
bindMoveWindow("moveToBottom", "Move to Bottom",
function(win)
  local f = win:frame()
  local screen = win:screen()
  local max = screen:frame()

  f.y = max.y + max.h - f.h
  setWindowFrame(win, f)
end)

-- Move to bottom-right
bindMoveWindow("moveToBottomRight", "Move to Bottom-Right",
function(win)
  local f = win:frame()
  local max = getScreenFrame(win)

  f.x = max.x + max.w - f.w
  f.y = max.y + max.h - f.h
  setWindowFrame(win, f)
end)

-- Window-based switcher (Windows-style Alt-Tab behavior)
--
-- Visible windows across all user spaces are included.
-- NOTE: Fullscreen spaces are ignored unless they have been focused at least once.
local misc = winHK

local function bindWindowSwitch(...)
  local hotkey = bindHotkeySpec(...)
  if hotkey == nil then return nil end
  hotkey.kind = HK.QUICK_NAVIGATION
  return hotkey
end

-- Applications to be excluded from the window switcher.
--
-- The configuration supports two forms:
--   - A plain string bundle ID (treated as a boolean exclusion)
--   - A table mapping bundle IDs to hs.window.filter rules
--
-- The code below normalizes the configuration into a single table:
--   ignoredApps[bundleID] = filterRule | false
--
-- This allows flexible per-app filtering while keeping the runtime logic simple.
local ignoredApps
do
  local ignoredAppsLoaded = ApplicationConfigs["windowSwitcherIgnore"] or {}
  ignoredApps = tfind(ignoredAppsLoaded,
      function(item) return type(item) == 'table' end)
  if ignoredApps then
    ignoredApps = tcopy(ignoredApps)
  else
    ignoredApps = {}
  end
  for _, appid in ipairs(ignoredAppsLoaded) do
    if type(appid) == 'string' then
      ignoredApps[appid] = false
    end
  end
end

-- Keep the inventory, canvas, icons and thumbnails alive between invocations.
local browserBundleIDs = {
  "com.apple.Safari", "com.google.Chrome",
  "com.microsoft.edgemac", "com.microsoft.edgemac.Dev",
}
local browserSet = {}; for _, id in ipairs(browserBundleIDs) do browserSet[id] = true end
local hotkeyEnabledByWindowSwitcher = false
local function enabledByWindowSwitcherFunc() return hotkeyEnabledByWindowSwitcher end
local generalHotkeys, browserHotkeys = {}, {}
local engine

local function updateSwitcherHotkeys(active)
  hotkeyEnabledByWindowSwitcher = active
  FLAGS["SUSPEND"] = active
end

local filter = hs.window.filter.new():setDefaultFilter({})
local function configureSwitcherApp(app)
  if not app then return end
  local rule = ignoredApps[app:bundleID()]
  if rule ~= nil then filter:setAppFilter(app:name(), rule) end
end
for _, app in ipairs(hs.application.runningApplications()) do configureSwitcherApp(app) end
engine = require('window.switcher').new({
  filter = filter, browsers = browserSet, onActiveChange = updateSwitcherHotkeys,
  navigationKeys = {
    normal = {next=(misc.switchWindow or {}).key, back=(misc.switchWindowBackTriggered or {}).key},
    minimized = {next=(misc.switchWindowBack or {}).key, back=(misc.switchMinimizedWindowBackTriggered or {}).key},
    browsers = {next=(misc.switchBrowserWindow or {}).key, back=(misc.switchBrowserWindowBackTriggered or {}).key},
  },
})
OnPowerSavingChanged(function(saving)
  engine:setRefreshFactor(saving and PowerSavingFactor or 1)
end)
local switcherAppWatcher = hs.application.watcher.new(function(_, event, app)
  if event == hs.application.watcher.launched then configureSwitcherApp(app) end
end):start()

local function requiredModifiers(spec)
  local mods = spec.mods
  if type(mods) == 'string' then mods = {mods} end
  local aliases = {option='alt', control='ctrl', command='cmd'}
  local result = {}
  for _, mod in ipairs(mods) do result[#result+1] = aliases[mod] or mod end
  return result
end
local normalModifiers = misc["switchWindow"] and requiredModifiers(misc["switchWindow"])
local browserModifiers = misc["switchBrowserWindow"] and requiredModifiers(misc["switchBrowserWindow"])
local function navigate(mode, direction, repeated)
  engine:cycle(mode, direction, repeated, mode == 'browsers' and browserModifiers or normalModifiers)
end
-- Switcher messages borrowed from system localization resources,
-- e.g. 下个窗口, 网页浏览器 > 上个窗口
local function windowStepMessage(next)
  return localizedSystemString({
    { next and "VOTEventCommandRightElementCommunity"
        or "VOTEventCommandLeftElementCommunity",
      "/System/iOSSupport/System/Library/PrivateFrameworks/VoiceOverServices.framework",
      "VoiceOverCommands" },
  })
end
local function nextWindowMessage()
  return rememberEnglishMessage(windowStepMessage(true) or localizedSystemString({
    { "Cycle Through Windows", "/System/Library/Frameworks/AppKit.framework",
      "MenuCommands", literal = true },
  }), 'Next Window')
end
local function browserWindowMessage(next)
  local browser = localizedSystemString({
    { "Web Browser", "/System/Library/CoreServices/CoreTypes.bundle", "InfoPlist",
      literal = true },
  })
  local step = windowStepMessage(next)
  return rememberEnglishMessage(browser and step and browser .. ' > ' .. step,
      next and 'Next Browser Window' or 'Previous Browser Window')
end

local function bindSwitcher(key, message, mode, direction)
  return bindWindowSwitch(misc[key], message, function()
    if not engine.active then navigate(mode, direction, false) end
  end, nil, nil, {fn=enabledByWindowSwitcherFunc, or_=true})
end
local minimizedLaunchTap
local keytap = require('modal.keytap')
local function registerWindowSwitcher()
  generalHotkeys.next = bindSwitcher('switchWindow', nextWindowMessage(), 'normal', 1)
  local spec = misc["switchWindowBack"]
  if spec and not minimizedLaunchTap then
    local required = {}
    for _, modifier in ipairs(requiredModifiers(spec)) do required[modifier] = true end
    -- Only this key waits for the callback; other keys pass without Lua.
    minimizedLaunchTap = keytap.new({decide = {hs.eventtap.event.types.keyDown},
        keys = {{requiredModifiers(spec), spec.key}}}, function(event)
      if engine.active or FLAGS["SUSPEND"] then return false end
      if event:getKeyCode() ~= hs.keycodes.map[spec.key:lower()] then return false end
      if event:getProperty(hs.eventtap.event.properties.keyboardEventAutorepeat) == 1 then return false end
      local flags = event:getFlags()
      for _, modifier in ipairs({'alt', 'ctrl', 'cmd', 'shift', 'fn'}) do
        if (flags[modifier] == true) ~= (required[modifier] == true) then return false end
      end
      keytap.defer(navigate, 'minimized', 1, false)
      return true
    end)
  end
  if minimizedLaunchTap then minimizedLaunchTap:start() end
end
local function unregisterWindowSwitcher()
  if minimizedLaunchTap then minimizedLaunchTap:stop() end
  if engine.active and engine.mode ~= 'browsers' then engine:finish(false) end
  for key, hotkey in pairs(generalHotkeys) do hotkey:delete(); generalHotkeys[key] = nil end
end
if misc["switchWindow"] then
  local altTabBundleID = "com.lwouis.alt-tab-macos"
  if find(altTabBundleID) == nil then registerWindowSwitcher()
  else ExecOnSilentQuit(altTabBundleID, registerWindowSwitcher) end
  ExecOnSilentLaunch(altTabBundleID, function()
    unregisterWindowSwitcher()
    ExecOnSilentQuit(altTabBundleID, registerWindowSwitcher)
  end)
end
if misc["switchBrowserWindow"] then
  browserHotkeys.next = bindSwitcher('switchBrowserWindow',
      browserWindowMessage(true), 'browsers', 1)
  browserHotkeys.previous = bindSwitcher('switchBrowserWindowBack',
      browserWindowMessage(false), 'browsers', -1)
end
local previousShutdown = hs.shutdownCallback
hs.shutdownCallback = function()
  if minimizedLaunchTap then minimizedLaunchTap:stop() end
  engine:delete()
  switcherAppWatcher:stop()
  if previousShutdown then previousShutdown() end
end

-- show a dialog to specify a window title from all visible windows, use it to switch to a window
-- fixme: full screen space will be ignored if not once focused
local windowsNoun = localizedSystemString({
  { "Windows (Content Property Name)",
    "/System/Library/PrivateFrameworks/ContentKit.framework", "Localizable" },
  { "Windows", "/System/Library/ExtensionKit/Extensions/KeyboardSettings.appex",
    "DefaultShortcutsTable", literal = true },
})
bindWindowSwitch(misc["searchWindow"], rememberEnglishMessage(
    windowsNoun and localizedSearch(windowsNoun) or localizedSystemString({
      { "SCRWorkspace.switchWindow.title",
        "/System/Library/PrivateFrameworks/ScreenReader.framework", "SCRWorkspace" },
    }), 'Switch to Window'),
function()
  local wFilter = hs.window.filter.new()
  for appid, rule in pairs(ignoredApps) do
    if find(appid) then
      wFilter:setAppFilter(find(appid):name(), rule)
    end
  end
  local allWindows = wFilter:getWindows()
  local windows, ids = {}, {}
  for _, window in ipairs(allWindows) do
    -- The window switcher keeps hs.window.filter active, so it can retain destroyed windows.
    local ok, ended = pcall(function()
      return hs.axuielement.windowElement(window):isValid() == false end)
    if not (ok and ended) then
      tinsert(windows, window)
      tinsert(ids, window:id())
    end
  end

  if #windows == 0 then
    hs.alert.show("NO VALID WINDOWS")
    return
  end

  -- Reuse the switcher's preview cache, which keeps undistorted Stage Manager
  -- captures; snapshot only windows that have no cached preview yet.
  local snapshots = {}
  local function preview(window)
    local record = engine.records[window:id() or -1]
    if record and record.image then return record.image end
    if snapshots[window] == nil then snapshots[window] = window:snapshot(true) or false end
    return snapshots[window] or nil
  end

  local chooser = hs.chooser.new(function(choice)
    engine.previewListener = nil
    if not choice then return end
    choice.window:focus()
  end)
  chooser:searchSubText(true)
  chooser:choices(function()
    local choices = {}
    for _, window in ipairs(windows) do
      tinsert(choices, {
        text = window:title(),
        subText = window:application():name(),
        image = preview(window),
        window = window
      })
    end
    return choices
  end)
  chooser:show()
  engine:requestPreviews(ids, function()
    if chooser:isVisible() then chooser:refreshChoicesCallback(true) end
  end)
end)

require 'utils'

-- Favicon stores of supported browsers, relative to `~/Library`.
local browserFaviconStores = {
  ["com.apple.Safari"] = "Safari/Favicon Cache",
  ["com.google.Chrome"] = "Application Support/Google/Chrome",
  ["com.microsoft.edgemac"] = "Application Support/Microsoft Edge",
  ["com.microsoft.edgemac.Dev"] = "Application Support/Microsoft Edge Dev",
}

-- Look up tab favicons cached by a browser.
--
-- Safari maps page URLs to icon UUIDs and stores each icon in a file
-- named by the MD5 of its UUID; Chromium browsers keep PNG bitmaps
-- in the `Favicons` database of each profile.
-- Returns a lookup function and a function closing the databases.
local function tabFaviconLookup(browser)
  local base = os.getenv("HOME") .. "/Library/" .. browserFaviconStores[browser]
  local queries = {}
  -- `sql` filters `column` by the exact page URL, or by the site origin
  -- and a URL range covering every page of the same site, then prefers
  -- icons named for the current appearance (e.g. GitHub's
  -- `favicon-dark.svg`) and icons shared by more pages. Exact matches
  -- for the other appearance are left to the site query, as pages such
  -- as GitHub switch their icon when the appearance changes.
  local dark = hs.host.interfaceStyle() == "Dark" and 1 or 0
  local function addQuery(path, sql, column, toImage, immutable)
    if not exists(path) then return end
    -- Chromium keeps its databases exclusively locked once written to.
    local db = immutable
        and hs.sqlite3.open("file:" .. path:gsub(" ", "%%20") .. "?immutable=1",
            hs.sqlite3.OPEN_READONLY + hs.sqlite3.OPEN_URI)
        or hs.sqlite3.open(path, hs.sqlite3.OPEN_READONLY)
    if db == nil then return end
    local exact = db:prepare(strfmt(sql, dark, column .. " = ?", "matches"))
    local site = db:prepare(strfmt(sql, dark, strfmt("(%s = ? OR %s >= ? AND %s < ?)",
        column, column, column), "1"))
    if exact and site then
      tinsert(queries, { db = db, exact = exact, site = site, toImage = toImage })
    else
      if exact then exact:finalize() end
      if site then site:finalize() end
      db:close()
    end
  end
  if browser == "com.apple.Safari" then
    addQuery(base .. "/favicons.db",
        [[SELECT p.uuid, (instr(lower(i.url), 'dark') > 0) = %d AS matches
          FROM page_url p JOIN icon_info i ON i.uuid = p.uuid
          WHERE %s GROUP BY p.uuid HAVING %s
          ORDER BY matches DESC, count(*) DESC LIMIT 1]], "p.url",
        function(uuid)
          return hs.image.imageFromPath(
              base .. "/favicons/" .. hs.hash.MD5(uuid):upper())
        end)
  elseif exists(base) then
    for profile in hs.fs.dir(base) do
      if profile == "Default" or profile:match("^Profile %d+$") then
        addQuery(base .. "/" .. profile .. "/Favicons", [[
          SELECT (SELECT image_data FROM favicon_bitmaps
                  WHERE icon_id = m.icon_id ORDER BY width DESC LIMIT 1),
                 (instr(lower(f.url), 'dark') > 0) = %d AS matches
          FROM icon_mapping m JOIN favicons f ON f.id = m.icon_id
          WHERE %s GROUP BY m.icon_id HAVING %s
          ORDER BY matches DESC, count(*) DESC LIMIT 1
        ]], "m.page_url", function(data)
          return hs.image.imageFromURL(
              "data:image/png;base64," .. hs.base64.encode(data))
        end, true)
      end
    end
  end

  local function firstValue(stmt, ...)
    local value
    local args = { ... }
    pcall(function()
      stmt:bind_values(table.unpack(args))
      for v in stmt:urows() do value = v break end
    end)
    stmt:reset()
    return value
  end
  local function lookup(url)
    if url == nil then return end
    local passes = { function(query) return firstValue(query.exact, url) end }
    -- Pages with per-visit parameters or not yet loaded may only be
    -- cached under other URLs of the same site, whose icon the browser shows.
    local origin = url:match("^%a[%w+.-]*://[^/?#]+")
    if origin then
      tinsert(passes, function(query)
        return firstValue(query.site, origin, origin .. "/", origin .. "0")
      end)
    end
    for _, pass in ipairs(passes) do
      for _, query in ipairs(queries) do
        local value = pass(query)
        local image = value and query.toImage(value)
        if image then return image end
      end
    end
  end
  local function close()
    for _, query in ipairs(queries) do
      query.exact:finalize()
      query.site:finalize()
      query.db:close()
    end
  end
  return lookup, close
end

-- Select a window by title from the app's Window menu.
local function selectWindowMenuItem(app, windowMenuItem, title)
  -- The Window menu shortens long window titles to `prefix…suffix`.
  local menu = getc(toappui(app), AX.MenuBar, 1, AX.MenuBarItem, windowMenuItem, AX.Menu, 1)
  local item = menu and getc(menu, AX.MenuItem, title) == nil
      and tfind(getc(menu, AX.MenuItem), function(i)
    local prefix, suffix = (i.AXTitle or ""):match("^(.-)…(.*)$")
    return prefix ~= nil and title:sub(1, #prefix) == prefix
        and title:sub(#title - #suffix + 1) == suffix
  end)
  if item then title = item.AXTitle end
  -- Same-titled windows (e.g. in different profiles) are ambiguous in the
  -- menu; the target window was already ordered front before activation.
  local same = menu and tifilter(getc(menu, AX.MenuItem),
      function(i) return i.AXTitle == title end) or {}
  if #same > 1 then return end
  hs.timer.doAfter(0.1, function()
    if menuBarVisible() then
      app:selectMenuItem{ windowMenuItem, title }
    else
      hs.eventtap.keyStroke('fn⌃', 'F2')
      app:selectMenuItem{ windowMenuItem, title }
    end
  end)
end

-- Names of Safari profiles other than the default one.
--
-- Each File > New Window item identifies its profile, such as
-- `NewWork%20ProfileWindow?isDefaultProfile=false`.
local function safariNonDefaultProfiles(app)
  local fileMenu = localizedMenuBarItem('File', app:bundleID())
  local items = fileMenu and getc(toappui(app), AX.MenuBar, 1,
      AX.MenuBarItem, fileMenu, AX.Menu, 1, AX.MenuItem) or {}
  local profiles = {}
  for _, item in ipairs(items) do
    local name = (item.AXIdentifier or ""):match("^New(.+)Window%?isDefaultProfile=false$")
    if name then
      tinsert(profiles, (name:gsub("%%(%x%x)",
          function(hex) return string.char(tonumber(hex, 16)) end)))
    end
  end
  return profiles
end

-- Names of Chromium profiles other than the default one (`Default`).
local function chromiumNonDefaultProfiles(browser)
  local localState = hs.json.read(os.getenv("HOME") .. "/Library/"
      .. browserFaviconStores[browser] .. "/Local State") or {}
  local profiles = {}
  for dir, info in pairs((localState.profile or {}).info_cache or {}) do
    if dir ~= "Default" and type(info.name) == 'string' then
      tinsert(profiles, info.name)
    end
  end
  return profiles
end

-- Browser tab chooser.
--
-- Presents a unified chooser for switching between tabs across
-- all supported browsers.
local cancelTabSearch
local function browserChooser()
  local choices, requests, tasks = {}, {}, {}
  local chooser, deadline
  local closed, pending, failed = false, 0, false
  local function stopTasks()
    if deadline then deadline:stop(); deadline = nil end
    for _, task in ipairs(tasks) do
      if task:isRunning() then task:terminate() end
    end
  end
  local function cancel()
    if closed then return end
    closed = true
    stopTasks()
    if cancelTabSearch == cancel then cancelTabSearch = nil end
    chooser:hide()
  end
  cancelTabSearch = cancel

  -- Handle tab selection.
  --
  -- Tab activation is browser-specific and may involve:
  -- - Selecting the tab via AppleScript
  -- - Focusing the target window
  chooser = hs.chooser.new(function(choice)
    cancel()
    if not choice then return end
    local app = hs.application.applicationForPID(choice.pid)
    if not app or app:bundleID() ~= choice.browser then return end
    local safari = choice.browser == "com.apple.Safari"
    local script = [[
      (function() {
        var app = Application(]] .. choice.pid .. [[);
        var windows = app.windows();
        for (var i = 0; i < windows.length; i++) {
          var win = windows[i];
          if (win.id() != ]] .. choice.winID .. [[) continue;
          var tabs = win.tabs();
          for (var j = 0; j < tabs.length; j++) {
            if (]] .. (safari and 'j + 1' or 'tabs[j].id()') .. [[ != ]] .. choice.id .. [[) continue;
            ]] .. (safari and 'win.currentTab = tabs[j];' or 'win.activeTabIndex = j + 1;') .. [[
            win.index = 1;
            return win.name();
          }
        }
        return null;
      })();
    ]]
    local ok, result = hs.osascript.javascript(script)
    if not ok or not result then return end
    app:activate()
    local windowMenuItem = localizedMenuBarItem('Window', app:bundleID())
    if windowMenuItem == nil then return end
    selectWindowMenuItem(app, windowMenuItem, result)
  end)
  chooser:searchSubText(true)
  chooser:placeholderText("Loading tabs…")
  chooser:hideCallback(cancel)
  chooser:show()

  -- Target GUI processes explicitly: headless instances can share a bundle ID.
  for _, app in ipairs(hs.application.runningApplications()) do
    local browser = app:bundleID()
    if browserSet[browser] and app:kind() == 1 and #app:allWindows() > 0 then
      local safari = browser == "com.apple.Safari"
      local script = [[
        var app = Application(]] .. app:pid() .. [[);
        var result = [];
        app.windows().forEach(function(win) {
          var winName = win.name(), bounds = ]] .. (safari and 'null' or 'win.bounds()') .. [[;
          (win.tabs() || []).forEach(function(tab, index) {
            result.push({winID: win.id(), id: ]] .. (safari and 'index + 1' or 'tab.id()') .. [[,
              title: tab.]] .. (safari and 'name' or 'title') .. [[(), url: tab.url(),
              winName: winName, bounds: bounds});
          });
        });
        JSON.stringify(result);
      ]]
      local profiles = safari and safariNonDefaultProfiles(app)
          or chromiumNonDefaultProfiles(browser)
      -- Chromium names the profile only in accessibility window titles,
      -- such as `Title - Google Chrome - Work`, listed front to back like
      -- scripting windows.
      local axWindows = {}
      if not safari and #profiles > 0 then
        for _, win in ipairs(app:allWindows()) do
          tinsert(axWindows, { title = win:title(), frame = win:frame() })
        end
      end
      tinsert(requests, {browser = browser, pid = app:pid(), script = script,
          profiles = profiles, axWindows = axWindows})
    end
  end

  local function finishRequest(request, exitCode, output)
    if closed then return end
    pending = pending - 1
    local ok, tabs = false, nil
    if exitCode == 0 then ok, tabs = pcall(hs.json.decode, output) end
    if ok and type(tabs) == 'table' then
      local favicon, closeFavicons = tabFaviconLookup(request.browser)
      local appIcon = hs.image.imageFromAppBundle(request.browser)
      -- Profile shown in each window title when several profiles exist:
      -- Safari prefixes it (`Work — Title`); Chromium appends it to the
      -- accessibility title of the window with the same bounds, taking
      -- identical windows in order.
      local winProfiles = {}
      local function windowProfile(tab)
        if winProfiles[tab.winID] ~= nil then return winProfiles[tab.winID] end
        local title, b = type(tab.winName) == 'string' and tab.winName or nil, tab.bounds
        if title and b then
          title = nil
          for i, win in ipairs(request.axWindows) do
            local f = win.frame
            if (win.title or ""):find(tab.winName .. " - ", 1, true) == 1
                and f.x == b.x and f.y == b.y and f.w == b.width and f.h == b.height then
              title = table.remove(request.axWindows, i).title
              break
            end
          end
        end
        local profile = title and tfind(request.profiles, function(name)
          if b then return title:sub(-#name - 3) == " - " .. name end
          return title:find(name .. " — ", 1, true) == 1
        end)
        winProfiles[tab.winID] = profile or false
        return profile
      end
      for _, tab in ipairs(tabs) do
        local profile = windowProfile(tab)
        tinsert(choices, {
          text = tab.title,
          subText = profile and (profile .. " — " .. (tab.url or "")) or tab.url,
          image = favicon(tab.url) or appIcon,
          id = tab.id, winID = tab.winID,
          pid = request.pid, browser = request.browser,
        })
      end
      closeFavicons()
      chooser:choices(choices)
    else
      failed = true
    end
    if pending == 0 then
      if deadline then deadline:stop(); deadline = nil end
      chooser:placeholderText("Search tabs")
      if #choices == 0 then
        cancel()
        hs.alert.show(failed and "UNABLE TO READ BROWSER TABS" or "NO VALID TABS")
      end
    end
  end

  pending = #requests
  if pending == 0 then cancel(); hs.alert.show("NO VALID TABS"); return end
  -- Apple Events can stall after switching tabs. Keep that wait off Lua's thread.
  deadline = hs.timer.doAfter(15, function()
    cancel()
    hs.alert.show("TAB SEARCH TIMED OUT")
  end)
  for _, request in ipairs(requests) do
    local task = hs.task.new("/usr/bin/osascript", function(code, output)
      finishRequest(request, code, output)
    end, {'-l', 'JavaScript', '-e', request.script})
    if task then tinsert(tasks, task) end
    if not task or not task:start() then finishRequest(request, -1, '') end
  end
end

local shutdownBeforeTabSearch = hs.shutdownCallback
hs.shutdownCallback = function()
  if cancelTabSearch then cancelTabSearch() end
  if shutdownBeforeTabSearch then shutdownBeforeTabSearch() end
end

-- PDF / Tab chooser.
--
-- This chooser provides a unified interface to switch between:
--   - PDF documents in dedicated PDF apps
--   - PDF tabs opened in browsers
local function PDFChooser()
  local choices = {}

  -- `PDF Expert`
  local allWindowsPDFExpert, winTabTitlesPDFExpert
  if find("com.readdle.PDFExpert-Mac") ~= nil then
    local app = find("com.readdle.PDFExpert-Mac")
    local allWindows = hs.window.filter.new(false):allowApp(app:name()):getWindows()
    local winTabTitles = {}
    local winTitles = {}
    local winPaths = {}
    for _, win in ipairs(allWindows) do
      local winUI = towinui(win)
      local filePath = ""
      if #getc(winUI, AX.Unknown) ~= 0 then
        local winIdent = getc(winUI, AX.Unknown, 1).AXIdentifier
        filePath = winIdent:match("PDFTabContentView (.*%.pdf)$")
      end
      local toolbar = nil
      if win:isFullScreen() then
        toolbar = getc(winUI, AX.Group, 1, AX.Toolbar, 1)
      else
        toolbar = getc(winUI, AX.Toolbar, 1)
      end
      local tabList = getc(
          toolbar, AX.Group, 1, AX.TabGroup, 1, AX.ScrollArea, 1, AX.Group)
      local tabTitles = {}
      for _, tab in ipairs(tabList) do
        tinsert(tabTitles, tab.AXHelp)
      end
      tinsert(winTitles, win:title())
      tinsert(winPaths, filePath)
      tinsert(winTabTitles, tabTitles)
    end
    for winID, winTitle in ipairs(winTitles) do
      local tabTitles = winTabTitles[winID]
      for tabID, tabTitle in ipairs(tabTitles) do
        local choice =
            {
              text = tabTitle,
              image = hs.image.imageFromAppBundle(app:bundleID()),
              id = tabID,
              winID = winID,
              app = app:bundleID()
            }
        if winTitle == tabTitle then
          choice.subText = winPaths[winID]
        else
          choice.subText = 'INACTIVE in WINDOW: "' .. winTitle .. '"'
        end
        tinsert(choices, choice)
      end
    end
    allWindowsPDFExpert = allWindows
    winTabTitlesPDFExpert = winTabTitles
  end

  -- `UPDF`
  local allWindowsUPDF
  if find("com.superace.updf.mac") ~= nil then
    local app = find("com.superace.updf.mac")
    local allWindows = hs.window.filter.new(false):allowApp(app:name()):getWindows()
    local winTabTitles = {}
    local title = localizedMenuBarItem('Tab', app:bundleID())
    local menuBarItem = getc(toappui(app), AX.MenuBar, 1, AX.MenuBarItem, title)
    if menuBarItem then
      local subMenuItems = menuBarItem.AXChildren[1]
      local winTitles = {}
      local tabTitles = {}
      if #subMenuItems < 5 then
        menuBarItem:performAction(AX.Press)
        menuBarItem:performAction(AX.Cancel)
      end
      for i=5,#subMenuItems do
        local subMenuItem = subMenuItems[i]
        if subMenuItem.AXEnabled and subMenuItem.AXTitle ~= "" then
          tinsert(tabTitles, subMenuItem.AXTitle)
          if subMenuItem.AXMenuItemMarkChar == "✓" then
            tinsert(winTitles, subMenuItem.AXTitle)
          end
        elseif #tabTitles > 0 then
          tinsert(winTabTitles, tabTitles)
          tabTitles = {}
        end
      end
      if #tabTitles > 0 then
        tinsert(winTabTitles, tabTitles)
      end
      for i, winTitle in ipairs(winTitles) do
        tabTitles = winTabTitles[i]
        for _, tabTitle in ipairs(tabTitles) do
          local choice =
              {
                text = tabTitle,
                image = hs.image.imageFromAppBundle(app:bundleID()),
                winTitle = winTitle,
                app = app:bundleID()
              }
          if winTitle ~= tabTitle then
            choice.subText = 'INACTIVE in WINDOW: "' .. winTitle .. '"'
          end
          tinsert(choices, choice)
        end
      end
    end
    allWindowsUPDF = allWindows
  end

  -- `Preview`
  if find("com.apple.Preview") ~= nil then
    local app = find("com.apple.Preview")
    local ok, results = hs.osascript.applescript([[
      tell application id "]] .. app:bundleID() .. [[" to get {id, name} of (every window whose name ends with ".pdf")
    ]])
    if ok and #results[1] > 0 then
      for i=1,#results[1] do
        tinsert(choices,
            {
              text = results[2][i],
              image = hs.image.imageFromAppBundle(app:bundleID()),
              id = results[1][i],
              app = app:bundleID()
            })
      end
    end
  end

  -- browsers
  for _, browser in ipairs({"com.apple.Safari", "com.google.Chrome",
                            "com.microsoft.edgemac", "com.microsoft.edgemac.Dev"}) do
    local app = find(browser)
    if app ~= nil then
      local field, tabIDCmd
      if browser == "com.apple.Safari" then
        field = 'name'
        tabIDCmd = 'set theID to j\n'
      else
        field = 'title'
        tabIDCmd = 'set theID to id of atab\n'
      end
      local script = [[
        set theResult to ""
        tell application id "]] .. browser .. [["
          set windowList to every window
          repeat with aWindow in windowList
            set theWinID to ID of aWindow
            set tabList to every tab of aWindow
            repeat with j from 1 to count tabList
              set atab to item j of tabList
              set theUrl to URL of atab
              if theUrl ends with ".pdf" then
                ]] .. tabIDCmd .. [[
                set theTitle to ]] .. field .. [[ of atab
                set theResult to theResult & theWinID & "|||" & theID & "|||" & theUrl & "|||" & theTitle & "|||"
              end if
            end repeat
          end repeat
        end tell
        return theResult
      ]]
      local ok, result = hs.osascript.applescript(script)
      -- parse the result and add them to choices
      if ok then
        for winID, id, url, title in result:gmatch("(.-)%|%|%|(.-)%|%|%|(.-)%|%|%|(.-)%|%|%|") do
          tinsert(choices,
              {
                text = title,
                subText = url,
                image = hs.image.imageFromAppBundle(browser),
                id = id,
                winID = winID,
                app = browser
              })
        end
      end
    end
  end

  if #choices == 0 then
    hs.alert.show("NO VALID TABS")
    return
  end

  local chooser = hs.chooser.new(function(choice)
    if not choice then return end
    if choice.app == "com.readdle.PDFExpert-Mac" then
      allWindowsPDFExpert[choice.winID]:focus()
      if not tcontain(hs.spaces.activeSpaces(),
          hs.spaces.windowSpaces(allWindowsPDFExpert[choice.winID])[1]) then
        hs.timer.usleep(0.5 * 1000000)
      end
      if allWindowsPDFExpert[choice.winID]:title() ~= winTabTitlesPDFExpert[choice.winID][choice.id] then
        local app = find(choice.app)
        local isFullScreen = allWindowsPDFExpert[choice.winID]:isFullScreen()
        if not isFullScreen or findMenuItem(app, { 'View', 'Always Show Toolbar' }).ticked then
          local winUI = towinui(app:focusedWindow())
          if isFullScreen then
            winUI = getc(winUI, AX.Group, 1)
          end
          local aTab = getc(winUI, AX.Toolbar, 1, AX.Group, 1,
              AX.TabGroup, 1, AX.ScrollArea, 1, nil, choice.id)
          if aTab ~= nil then
            if leftClickAndRestore(uioffset(aTab, { 10, 0 }), app) then
              return
            end
          end
        end
        local activeIdx = tindex(winTabTitlesPDFExpert[choice.winID],
            allWindowsPDFExpert[choice.winID]:title()) or 0
        if activeIdx < choice.id then
          local _, menuItemPath = findMenuItem(app, { "Window", "Go to Next Tab" })
          for _=1,choice.id-activeIdx do
            app:selectMenuItem(menuItemPath)
          end
        else
          local _, menuItemPath = findMenuItem(app, { "Window", "Go to Previous Tab" })
          for _=1,activeIdx-choice.id do
            app:selectMenuItem(menuItemPath)
          end
        end
      end
    elseif choice.app == "com.superace.updf.mac" then
      local app = find(choice.app)
      local title = localizedMenuBarItem('Tab', app:bundleID())
      local menuBarItem = getc(toappui(app), AX.MenuBar, 1, AX.MenuBarItem, title)
      for _, window in ipairs(allWindowsUPDF) do
        if window:title() == choice.winTitle then
          window:focus()
          if window:isFullScreen() then
            hs.timer.usleep(1000000)
          end
          if choice.winTitle ~= choice.text then
            if #menuBarItem.AXChildren[1] < 5 then
              menuBarItem:performAction(AX.Press)
              menuBarItem:performAction(AX.Cancel)
            end
            app:selectMenuItem{ title, choice.text }
          end
          return
        end
      end
      app:activate()
      hs.timer.doAfter(0.1, function()
        if choice.winTitle ~= choice.text then
          if #menuBarItem.AXChildren[1] < 5 then
            menuBarItem:performAction(AX.Press)
            menuBarItem:performAction(AX.Cancel)
          end
          app:selectMenuItem{ title, choice.text }
        end
      end)
    elseif choice.app == "com.apple.Preview" then
      hs.osascript.applescript([[
        tell application id "]] .. choice.app .. [["
          activate
          set aWindow to window id ]] .. choice.id .. [[ 
          set index of aWindow to 1
        end tell
      ]])
    else
      local findTabCmd, focusTabCmd, titleField
      if choice.app == "com.apple.Safari" then
        findTabCmd = 'j is ' .. choice.id
        focusTabCmd = [[
          tell aWindow to set current tab to tab j
        ]]
        titleField = 'name'
      else
        findTabCmd = [[
          (id of item j of tabList is "]] .. tostring(choice.id) .. [[") or ¬
          (id of item j of tabList is ]] .. choice.id .. [[)]]
        focusTabCmd = [[
          tell aWindow to set active tab index to j
        ]]
        titleField = 'title'
      end
      local script = [[
        tell application id "]] .. choice.app .. [["
          set aWindow to window id ]] .. choice.winID .. [[ 
          set tabList to every tab of aWindow
          repeat with j from 1 to count of tabList
            if ]] .. findTabCmd .. [[ then
              ]] .. focusTabCmd .. [[
              set index of aWindow to 1
              return ]] .. titleField .. [[ of aWindow
            end if
          end repeat
        end tell
      ]]
      local ok, result = hs.osascript.applescript(script)

      if not ok then return end
      local app = find(choice.app)
      app:activate()
      local windowMenuItem = localizedMenuBarItem('Window', app:bundleID())
      if windowMenuItem == nil then return end
      selectWindowMenuItem(app, windowMenuItem, result)
    end
  end)
  chooser:choices(choices)
  chooser:show()
end

-- Show a chooser for switching to a tab across browsers and PDF applications.
local searchTabMessage = localizedSystemString({
  { "Search Tabs", "/System/Library/Frameworks/AppKit.framework", "WindowTabs",
    literal = true },
})
if searchTabMessage == nil then
  local tabs = localizedSystemString({
    { "Tabs (plural)", "/System/Library/PrivateFrameworks/WorkflowKit.framework",
      "Localizable" },
  })
  searchTabMessage = tabs and localizedSearch(tabs) or localizedSystemString({
    { "browser_SwitchToTabIntent_1.0.0_intent_title",
      "/System/Library/PrivateFrameworks/AppIntentSchemas.framework", "Localizable" },
  }, 'Switch to Tab')
end
bindWindowSwitch(misc["searchTab"], rememberEnglishMessage(searchTabMessage, 'Switch to Tab'),
function()
  if cancelTabSearch then cancelTabSearch() end
  local app = hs.application.frontmostApplication()
  local appid = app:bundleID()

  if tcontain({ "com.readdle.PDFExpert-Mac", "com.superace.updf.mac" }, appid) then
    PDFChooser()
    return
  end
  if appid == "com.apple.Preview" and app:mainWindow() ~= nil then
    local doc = towinui(app:mainWindow()).AXDocument
    if doc and doc:sub(-4) == '.pdf' then
      PDFChooser()
      return
    end
  end

  browserChooser()
end)

-- Bind a Stage Manager window-switch hotkey.
local function bindStageManagerWindow(spec, index)
  local condition = function()
    local buttons = CondBuf:get("stageManagerButtons", function()
      local manager = find(windowManagerId)
      if manager == nil then return {} end
      local frame = hs.screen.mainScreen():frame()
      local groups = getc(toappui(manager), AX.Group)
      local g = tfind(groups or {}, function(g)
        return g.AXPosition.x == frame.x
      end)
      return getc(g, AX.List, 1, AX.Button) or {}
    end)
    local button = buttons[index]
    return button ~= nil, button
  end
  local fn = function()
    local satisfied, button = condition()
    if satisfied and button then
      -- Workaround verified on macOS 27.0.1; the exact introduction is unconfirmed.
      if OS_VERSION < OS["Golden Gate"]:withPatch(1) then
        button:performAction(AX.Press)
        return
      end
      local event, point = hs.eventtap.event
      local regions, system = { button.AXFrame }, hs.axuielement.systemWideElement()
      for _ = 1, 25 do
        table.sort(regions, function(a, b) return a.w * a.h < b.w * b.h end)
        local region = regions[#regions]
        if region == nil then break end
        point = { x = region.x + region.w / 2, y = region.y + region.h / 2 }
        local hit = system:elementAtPosition(point)
        if hit == button then break end
        local blocked = hit and hit.AXFrame
        local checked = point
        point = nil
        if blocked == nil or blocked.w <= 0 or blocked.h <= 0
            or checked.x < blocked.x or checked.x >= blocked.x + blocked.w
            or checked.y < blocked.y or checked.y >= blocked.y + blocked.h then break end
        -- Remove the hit element's bounds from every remaining candidate region.
        local remaining = {}
        for _, r in ipairs(regions) do
          local left, top = math.max(r.x, blocked.x), math.max(r.y, blocked.y)
          local right = math.min(r.x + r.w, blocked.x + blocked.w)
          local bottom = math.min(r.y + r.h, blocked.y + blocked.h)
          if left >= right or top >= bottom then
            tinsert(remaining, r)
          else
            for _, piece in ipairs({
              { x = r.x, y = r.y, w = r.w, h = top - r.y },
              { x = r.x, y = bottom, w = r.w, h = r.y + r.h - bottom },
              { x = r.x, y = top, w = left - r.x, h = bottom - top },
              { x = right, y = top, w = r.x + r.w - right, h = bottom - top },
            }) do
              if piece.w > 0 and piece.h > 0 then tinsert(remaining, piece) end
            end
          end
        end
        regions = remaining
      end
      if point == nil then return end
      local mousePosition = hs.mouse.absolutePosition()
      for _, kind in ipairs({ event.types.leftMouseDown, event.types.leftMouseUp }) do
        event.newMouseEvent(kind, point, {}):setProperty(event.properties.mouseEventClickState, 1):post()
      end
      -- Restore the pointer only after the click has been handled.
      hs.timer.doAfter(0.1, function() hs.mouse.absolutePosition(mousePosition) end)
    end
  end
  local locApp = localizedString("Stage Manager", "com.apple.controlcenter",
                                 { localeFile = "StageManager",
                                   locale = applicationLocale(windowManagerId) })
  local locWindow = localizedString("Window", windowManagerId)
  local hotkey = bindHotkeySpec(spec, locApp..' > '..locWindow..' '..index, fn)
  hotkey.condition = condition
  hotkey.kind = HK.WIN_OP
  hotkey.subkind = HK.WIN_OP_.STAGE_MANAGER
  return hotkey
end

local function isStageManagerEnabled()
  local plistPath = hs.fs.pathToAbsolute(strfmt(
      "~/Library/Preferences/%s.plist", windowManagerId))
  if plistPath ~= nil then
    local defaults = hs.plist.read(plistPath)
    if defaults then
      return defaults.GloballyEnabled == true
    end
  end

  local globallyEnabled = hs.execute(strfmt([[
      defaults read '%s' GloballyEnabled | tr -d '\n'
    ]], windowManagerId))
  return globallyEnabled == "1"
end

local maxNumberOfStageManagerButtons = 6
local stageManagerWindowHotkeys
local function manageStageManagerWindowHotkeys()
  if not inFullscreenSpace() and isStageManagerEnabled() then
    if stageManagerWindowHotkeys == nil then
      stageManagerWindowHotkeys = {}
      for i=1,maxNumberOfStageManagerButtons do
        local hkID = "focusStageManagerWindow"..tostring(i)
        if winHK[hkID] then
          local hotkey = bindStageManagerWindow(winHK[hkID], i)
          tinsert(stageManagerWindowHotkeys, hotkey)
        end
      end
    else
      for _, hotkey in ipairs(stageManagerWindowHotkeys) do
        hotkey:enable()
      end
    end
  else
    for _, hotkey in ipairs(stageManagerWindowHotkeys or {}) do
      hotkey:delete()
    end
    stageManagerWindowHotkeys = nil
  end
end

if OS_VERSION >= OS.Ventura then
  manageStageManagerWindowHotkeys()
  local windowManagerPlistPath = hs.fs.pathToAbsolute(os.getenv("HOME")
      ..strfmt("/Library/Preferences/%s.plist", windowManagerId))
  WindowManagerPlistWatcher = hs.pathwatcher.new(
    windowManagerPlistPath,
    manageStageManagerWindowHotkeys
  ):start()
end

-- Register URL handlers for Stage Manager window switching.
local stageManagerWindowSwitchFuncs = {}
local function bindURLEventForStageManager()
  hs.urlevent.bind("stagemanager", function(eventName, params)
    if params["index"] then
      local index = tonumber(params["index"])
      local fn = stageManagerWindowSwitchFuncs[index]
      if fn then fn() end
    end
  end)
end

-- Bind a Stage Manager window-switch URL handler.
local function bindStageManagerWindowURL(index)
  local fn = function()
    local manager = find(windowManagerId)
    if manager then
      local frame = hs.screen.mainScreen():frame()
      local groups = getc(toappui(manager), AX.Group)
      local g = tfind(groups or {}, function(g)
        return g.AXPosition.x == frame.x
      end)
      if g then
        local button = getc(g, AX.List, 1, AX.Button, index)
        if button then button:performAction(AX.Press) end
      end
    end
  end
  stageManagerWindowSwitchFuncs[index] = fn
  local locApp = localizedString("Stage Manager", "com.apple.controlcenter",
                                 { localeFile = "StageManager",
                                   locale = applicationLocale(windowManagerId) })
  local locWindow = localizedString("Window", windowManagerId)
  registerURLHotkeyMessage("stagemanager", "index", tostring(index),
                           locApp..' > '..locWindow..' '..index)
end

local function Window_spaceChangedCallback()
  manageStageManagerWindowHotkeys()
end

registerSpaceChangedCallback(Window_spaceChangedCallback)
