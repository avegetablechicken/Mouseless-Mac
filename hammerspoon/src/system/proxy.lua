-- System proxy helpers.
--
-- These helpers manage macOS system proxy settings using `networksetup`,
-- and provide a unified interface for different proxy clients and modes
-- (PAC / Global).

-- Disable all system proxy settings for the given network service
local function disable_proxy(networkservice)
  networkservice = networkservice or getNetworkService()
  local cmds = {
    'networksetup -setproxyautodiscovery "' .. networkservice .. '" off',
    'networksetup -setautoproxystate "' .. networkservice .. '" off',
    'networksetup -setwebproxystate "' .. networkservice .. '" off',
    'networksetup -setsecurewebproxystate "' .. networkservice .. '" off',
    'networksetup -setsocksfirewallproxystate "' .. networkservice .. '" off',
  }
  hs.execute(table.concat(cmds, ' && '))
end

local ProxyConfigs

-- Enable system proxy using PAC file for a proxy client
local function enable_proxy_PAC(client, location)
  local networkservice = getNetworkService()
  local cmds = {
    'networksetup -setproxyautodiscovery "' .. networkservice .. '" off',
    'networksetup -setwebproxystate "' .. networkservice .. '" off',
    'networksetup -setsecurewebproxystate "' .. networkservice .. '" off',
    'networksetup -setsocksfirewallproxystate "' .. networkservice .. '" off',
  }

  if client ~= nil then
    local config = ProxyConfigs[client]
    if location then
      config = config[location]
    end
    local PACFile = config.PAC
    tinsert(cmds, 'networksetup -setautoproxyurl "' .. networkservice .. '" ' .. PACFile)
  end
  tinsert(cmds, 'networksetup -setautoproxystate "' .. networkservice .. '" on')
  hs.execute(table.concat(cmds, ' && '))
end

-- Enable system proxy using global (HTTP / HTTPS / SOCKS) mode
local function enable_proxy_global(client, location, mode)
  local networkservice = getNetworkService()
  local cmds = {
    'networksetup -setproxyautodiscovery "' .. networkservice .. '" off',
    'networksetup -setautoproxystate "' .. networkservice .. '" off',
  }

  local addrs
  if client ~= nil then
    local config = ProxyConfigs[client]
    if location and config then config = config[location] end
    addrs = config and (config[mode or "global"] or config.global) or {}
  end
  for index, protocol in ipairs({ "webproxy", "securewebproxy", "socksfirewallproxy" }) do
    local host = addrs and addrs[index * 2 - 1]
    local port = addrs and addrs[index * 2]
    local enabled = client == nil or (host ~= nil and port ~= nil)
    if host and port then
      tinsert(cmds, 'networksetup -set' .. protocol .. ' "' .. networkservice .. '" ' .. host .. ' ' .. port)
    end
    tinsert(cmds, 'networksetup -set' .. protocol .. 'state "' .. networkservice .. '" ' .. (enabled and "on" or "off"))
  end

  hs.execute(table.concat(cmds, ' && '))
end

local proxyAppBundleIDs = {
  V2RayX = "cenmrev.V2RayX",
  V2rayU = "net.yanue.V2rayU",
  v2rayN = "2dust.v2rayN",
  MonoCloud = "com.MonoCloud.MonoProxyMac",
  ["Clash Verge Rev"] = "io.github.clash-verge-rev.clash-verge-rev",
}

-- Preserve the configuration names used by proxy-specific integrations.
function ProxyAppConfigurationName(bundleID)
  for name, appID in pairs(proxyAppBundleIDs) do
    if appID == bundleID then return name end
  end
end

-- Read-only installation metadata for the Configuration GUI.
function ProxyAppInstallationStatus()
  local result = {}
  for name, appid in pairs(proxyAppBundleIDs) do
    local path = hs.application.pathForBundleID(appid)
    result[name] = path ~= nil and path ~= "" and hs.fs.attributes(path, "mode") == "directory"
  end
  return result
end

-- Toggle connect/disconnect VPN using `V2RayX`
local function toggleV2RayX(enable, alert)
  local appid = proxyAppBundleIDs.V2RayX
  if find(appid) == nil then
    hs.application.launchOrFocusByBundleID(appid)
  end

  local appUI = toappui(find(appid))
  local menu = getc(appUI.AXExtrasMenuBar, AX.MenuBarItem, 1, AX.Menu, 1)
  if menu == nil then
    if alert then
      hs.alert("Error occurred while loading/unloading V2ray core in \"V2RayX\"")
    end
    return false
  end

  local set
  if enable == true then
    local load = getc(menu, AX.MenuItem, "Load core")
    if load ~= nil then
      load:performAction(AX.Press)
      set = true
    end
  elseif enable == false then
    local unload = getc(menu, AX.MenuItem, "Unload core")
    if unload ~= nil then
      unload:performAction(AX.Press)
      set = false
    end
  else
    local unload = getc(menu, AX.MenuItem, "Unload core")
    if unload ~= nil then
      unload:performAction(AX.Press)
      set = false
    else
      local load = getc(menu, AX.MenuItem, "Load core")
      load:performAction(AX.Press)
      set = true
    end
  end

  if enable == true or set then
    local unload = getc(menu, AX.MenuItem, "Unload core")
    if unload == nil then
      if alert then
        hs.alert("Error occurred while loading V2ray core in \"V2RayX\"")
      end
      return false
    end
  end

  if alert then
    if set == 0 then
      hs.alert("V2Ray core loaded in \"V2RayX\"")
    else
      hs.alert("V2Ray core unloaded in \"V2RayX\"")
    end
  end

  return true
end

local function v2rayUTitle(appid, legacyTitle, modernTitle)
  local appVer = applicationVersion(appid)
  local title = appVer and appVer >= "5" and modernTitle or legacyTitle
  return localizedString(title, appid) or title
end

local function findV2rayUMenuItem(menu, title, allowSuffix)
  return tfind(getc(menu, AX.MenuItem) or {}, function(item)
    local actual = item.AXTitle
    return actual == title or allowSuffix and actual
        and actual:sub(1, #title + 1) == title .. " "
  end)
end

-- Toggle connect/disconnect VPN using `V2rayU`
local function toggleV2RayU(enable, alert)
  local appid = proxyAppBundleIDs.V2rayU
  if find(appid) == nil then
    hs.application.launchOrFocusByBundleID(appid)
  end

  local appUI = toappui(find(appid))
  local menu = getc(appUI.AXExtrasMenuBar, AX.MenuBarItem, 1, AX.Menu, 1)
  if menu == nil then
    if alert then
      hs.alert("Error occurred while loading/unloading V2ray core in \"V2rayU\"")
    end
    return false
  end

  local set
  local appVer = applicationVersion(appid)
  local modern = appVer and appVer >= "5"
  local turnOnTitle = v2rayUTitle(appid, "Turn v2ray-core On", "Start Core")
  local turnOffTitle = v2rayUTitle(appid, "Turn v2ray-core Off", "Stop Core")
  if enable == true then
    local turnOn = findV2rayUMenuItem(menu, turnOnTitle, modern)
    if turnOn ~= nil then
      turnOn:performAction(AX.Press)
      set = true
    end
  elseif enable == false then
    local turnOff = findV2rayUMenuItem(menu, turnOffTitle, modern)
    if turnOff ~= nil then
      turnOff:performAction(AX.Press)
      set = false
    end
  else
    local turnOff = findV2rayUMenuItem(menu, turnOffTitle, modern)
    if turnOff ~= nil then
      turnOff:performAction(AX.Press)
      set = false
    else
      local turnOn = findV2rayUMenuItem(menu, turnOnTitle, modern)
      if turnOn == nil then return false end
      turnOn:performAction(AX.Press)
      set = true
    end
  end

  if enable == true or set then
    local turnOff = findV2rayUMenuItem(menu, turnOffTitle, modern)
    if turnOff == nil then
      if alert then
        hs.alert("Error occurred while loading V2ray core in \"V2rayU\"")
      end
      return false
    end
  end

  if alert then
    if set then
      hs.alert("V2Ray core loaded in \"V2rayU\"")
    else
      hs.alert("V2Ray core unloaded in \"V2rayU\"")
    end
  end

  return true
end

-- Ensure a proxy client is running before using its local proxy ports
local function ensureProxyAppRunning(appname)
  local appid = proxyAppBundleIDs[appname]
  if find(appid) == nil then
    hs.application.launchOrFocusByBundleID(appid)
  end

  return true
end

local function findV2rayNElement(element, predicate, depth)
  if element == nil or (depth or 0) > 40 then return end
  if predicate(element) then return element end
  for _, child in ipairs(element.AXChildren or {}) do
    local found = findV2rayNElement(child, predicate, (depth or 0) + 1)
    if found then return found end
  end
end

local function v2rayNRoutingName()
  local path = os.getenv("HOME")
      .. "/Library/Application Support/v2rayN/guiConfigs/guiNDB.db"
  if not exists(path) then return end
  local db = hs.sqlite3.open(path, hs.sqlite3.OPEN_READONLY)
  if db == nil then return end
  local name
  local ok = pcall(function()
    for row in db:nrows("SELECT Remarks FROM RoutingItem WHERE IsActive = 1 LIMIT 1") do
      name = row.Remarks
    end
  end)
  db:close()
  if ok then return name end
end

local function matchesV2rayNRoute(name, mode)
  if type(name) ~= "string" then return false end
  local title = (ProxyConfigs.v2rayN.routing or {})[mode]
  if title ~= nil and title ~= "" then return name == title end
  local keyword = mode == "global" and "Global" or "Whitelist"
  return name:find(keyword, 1, true) ~= nil
end

-- Bring up the v2rayN main window; returns its UI once it is frontmost.
local v2rayNReopenedAt = 0
local function v2rayNWindowUI(app)
  local appUI = toappui(app)
  if not app:isFrontmost() or #app:visibleWindows() == 0 then
    if #app:visibleWindows() == 0 and appUI.AXExtrasMenuBar ~= nil then
      clickRightMenuBarItem(proxyAppBundleIDs.v2rayN, "Display GUI")
    elseif #app:visibleWindows() == 0 then
      -- Activation shows no window; reopening does, also while the menu bar
      -- item is collapsed in overflow.
      local now = hs.timer.secondsSinceEpoch()
      if now - v2rayNReopenedAt >= 1 then
        v2rayNReopenedAt = now
        hs.task.new("/usr/bin/open", nil, { "-b", proxyAppBundleIDs.v2rayN }):start()
      end
    else
      app:activate(true)
    end
    return
  end
  return appUI
end

local function clickV2rayNMode(mode)
  ensureProxyAppRunning("v2rayN")
  local appid = proxyAppBundleIDs.v2rayN
  local app = find(appid)
  if app == nil then return false end
  if matchesV2rayNRoute(v2rayNRoutingName(), mode) then return true end
  local appUI = v2rayNWindowUI(app)
  if appUI == nil then return false end
  local routing = findV2rayNElement(appUI, function(element)
    return element.AXIdentifier == "cmbRoutings2"
  end)
  if routing == nil then return false end
  if routing.AXExpanded ~= true then
    routing:performAction("AXShowMenu")
    return false
  end
  local item = findV2rayNElement(routing, function(element)
    return element.AXRole == AX.MenuItem and element.AXEnabled ~= false
        and matchesV2rayNRoute(element.AXTitle, mode)
  end)
  if item and item.AXEnabled ~= false then
    -- Avalonia routing items expose neither AXPress nor writable AXSelected.
    leftClickAndRestore(item, app)
  end
  return false -- The existing activation timer retries until the route is saved.
end

local function v2rayNTunEnabled()
  local path = os.getenv("HOME")
      .. "/Library/Application Support/v2rayN/guiConfigs/guiNConfig.json"
  local config = exists(path) and hs.json.read(path) or nil
  return get(config, "TunModeItem", "EnableTun") == true
end

-- Click v2rayN's TUN toggle once its main window is up.
local function clickV2rayNTun(enable)
  local app = find(proxyAppBundleIDs.v2rayN)
  if app == nil then return false end
  if v2rayNTunEnabled() == enable then return true end
  local hidden = #app:visibleWindows() == 0
  local appUI
  local deadline = hs.timer.secondsSinceEpoch() + 5
  hs.timer.waitUntil(function()
    appUI = v2rayNWindowUI(app)
    return appUI ~= nil or hs.timer.secondsSinceEpoch() >= deadline
  end, function()
    local toggle = findV2rayNElement(appUI, function(element)
      return element.AXIdentifier == "togEnableTun"
    end)
    local value = toggle and toggle.AXValue
    if toggle and (value == 1 or value == true) ~= enable then
      -- The Avalonia toggle exposes no AXPress action.
      leftClickAndRestore(toggle, app)
    end
    -- Turning TUN mode off needs no password, so restore the window at once;
    -- callers enabling it restore the window after the prompt.
    local window = hidden and not enable and app:mainWindow()
    if window then window:close(); app:hide() end
  end, 0.1)
  return true
end

local function clashVergeModeMenu(appid)
  local app = find(appid)
  if app == nil then return end
  local menu = getc(toappui(app).AXExtrasMenuBar,
      AX.MenuBarItem, 1, AX.Menu, 1)
  local outboundTitle = localizedString("Outbound Modes", appid)
  local outboundItem = outboundTitle and tfind(
      getc(menu, AX.MenuItem) or {}, function(item)
        local title = item.AXTitle
        return title == outboundTitle
            or title and title:sub(1, #outboundTitle + 2)
              == outboundTitle .. " ("
      end)
  return getc(outboundItem, AX.Menu, 1) or menu
end

local function clickClashVergeMode(title)
  local appid = proxyAppBundleIDs["Clash Verge Rev"]
  local menu = clashVergeModeMenu(appid)
  title = localizedString(title, appid)
  local item = getc(menu, AX.MenuItem, title)
  if item == nil then return false end
  item:performAction(AX.Press)
  return true
end

-- Outbound modes are matched by title, as their positions vary across versions;
-- the description lines after the first are ignored.
-- With `checked`, only the ticked mode matches.
local function monoCloudOutboundMode(pattern, checked)
  local app = find(proxyAppBundleIDs.MonoCloud)
  local menu = app and getc(toappui(app).AXExtrasMenuBar, AX.MenuBarItem, 1,
      AX.Menu, 1, AX.MenuItem, "Outbound Mode", AX.Menu, 1)
  for i, item in ipairs(getc(menu, AX.MenuItem) or {}) do
    if (item.AXTitle or ""):match("^[^\n]*"):find(pattern, 1, true)
        and (not checked or item.AXMenuItemMarkChar == "✓") then
      return i, item
    end
  end
end

-- MonoCloud's saved settings, readable while its menu bar item is collapsed
-- in overflow
local function monoCloudSettings()
  local path = os.getenv("HOME") .. "/Library/Application Support/MonoProxy/config.json"
  return exists(path) and hs.json.read(path) or nil
end

-- Toggle connect/disconnect VPN using `MonoCloud`
local function toggleMonoCloud(enable, alert)
  local appid = proxyAppBundleIDs.MonoCloud
  if find(appid) == nil then
    hs.application.launchOrFocusByBundleID(appid)
  end

  local appUI = toappui(find(appid))
  local appVer = applicationVersion(appid)
  local proxyItemTitle = "Set As System Proxy"
  if appVer and appVer >= "1.0" then
    proxyItemTitle = "System Proxy"
  end
  local menuItem = getc(appUI.AXExtrasMenuBar, AX.MenuBarItem, 1,
      AX.Menu, 1, AX.MenuItem, proxyItemTitle)
  if menuItem == nil then
    if alert then
      hs.alert("Error occurred. Please retry")
    end
    return false
  end

  local ticked = menuItem.AXMenuItemMarkChar
  local set
  if enable == true then
    if ticked ~= "✓" then
      menuItem:performAction(AX.Press)
      set = true
    end
  elseif enable == false then
    if ticked == "✓" then
      menuItem:performAction(AX.Press)
      set = false
    end
  else
    menuItem:performAction(AX.Press)
    set = ticked ~= "✓"
  end

  if alert then
    if set then
      hs.alert("Set MonoCloud as system proxy")
    else
      hs.alert("Unset MonoCloud as system proxy")
    end
  end

  return true
end

-- TUN mode detection. Finds utun interfaces with IPv4 addresses, then
-- verifies via netstat that host TCP connections are actually flowing
-- through them. This excludes idle utun interfaces (e.g. Parallels shared
-- networking) that have an IP but don't carry host internet traffic.
-- Interfaces routing the internet or fake IPs (198.18.0.0/15) also count:
-- with the system proxy kept on, few connections pass through them.
local tunActive = false
local tunInfo = nil
local tunCheckTask
-- Proxy whose TUN mode was enabled from the menu, kept across reloads.
local tunOwner = hs.settings.get("proxy.tunOwner")
local tunActivating = false
local tunServiceDir = hs.fs.temporaryDirectory() .. "hammerspoon-tun/"
local tunServiceFlag = tunServiceDir .. "running"
local tunServiceFailed = false
-- "proxyClientTUN" in misc.json prefers the TUN mode built into clients.
local preferClientTUN = exists("config/misc.json")
    and get(hs.json.read("config/misc.json"), "proxyClientTUN") == true
-- Files written by the root TUN service live where only root can write.
local TUN_SERVICE_ROOT = "/var/run/hammerspoon-tun"

-- Whether the root TUN service of this Hammerspoon session is up; it
-- refreshes its heartbeat file every second.
local function tunServiceSession()
  local modified = hs.fs.attributes(TUN_SERVICE_ROOT .. ".alive", "modification")
  return modified ~= nil and os.time() - modified <= 3
end

-- Whether the root TUN service has been asked to run sing-box
local function tunServiceRunning()
  local flag = tunServiceSession() and io.open(tunServiceFlag)
  if not flag then return false end
  local wanted = flag:read("a")
  flag:close()
  return wanted ~= "" and wanted ~= "stop"
end

-- Address of the TUN service's interface, which also identifies an instance
-- left from an earlier configuration
local TUN_SERVICE_ADDRESS = "172.19.0.1"

local function tunServiceActive()
  return tunServiceRunning() or tunActive and tfind(tunInfo or {}, function(info)
    return info.address == TUN_SERVICE_ADDRESS
  end) ~= nil
end
local tunController
local TUN_SHELL_CMD = [[
  routes=" $(for ip in 1.1.1.1 198.18.0.1; do route -n get $ip 2>/dev/null | awk '/interface:/{print $2}'; done | tr '\n' ' ')"
  for iface in $(ifconfig 2>/dev/null | awk '/^utun[0-9]/{gsub(/:.*/,"",$1); print $1}'); do
    addr=$(ifconfig "$iface" 2>/dev/null | awk '/inet / && $2!="127.0.0.1"{print $2}')
    if [ -n "$addr" ]; then
      count=$(netstat -an -p tcp 2>/dev/null | grep -c "$addr")
      case "$routes" in *" $iface "*) count=1;; esac
      if [ "$count" -gt 0 ]; then echo "$iface $addr"; fi
    fi
  done
]]

local function updateTUNState(result)
  local detected = result and result ~= ""
  if detected then
    tunInfo = {}
    for iface, addr in result:gmatch("(%S+)%s+(%S+)") do
      tinsert(tunInfo, {interface = iface, address = addr})
    end
    if #tunInfo == 0 then tunInfo = nil end
  else
    tunInfo = nil
  end
  if detected ~= tunActive then
    tunActive = detected
    return true
  end
  return false
end

local function checkTUNState(callback)
  if tunCheckTask ~= nil then return end
  local task = hs.task.new("/bin/zsh", function(exitCode, stdout)
    tunCheckTask = nil
    if exitCode ~= 0 then return end
    local changed = updateTUNState(stdout)
    -- Forget an owner whose TUN interface has gone, unless the TUN service
    -- started here is still running.
    if not tunActive and tunOwner and not tunActivating
        and not tunServiceActive() then
      tunOwner = nil
      hs.settings.set("proxy.tunOwner", nil)
    end
    if callback then callback(changed) end
  end, { "-c", TUN_SHELL_CMD })
  if task == nil then return end
  tunCheckTask = task
  if not task:start() then tunCheckTask = nil end
end

-- TUN mode.
--
-- TUN mode applies to the active proxy and leaves the system proxy as is.
-- Clients with a built-in TUN mode are switched in the client; for others,
-- sing-box captures traffic into a TUN interface and forwards it to the
-- proxy's SOCKS5 (or HTTP) endpoint. It runs as root and stops once the
-- control file asks it to, so only its first start in a Hammerspoon session
-- needs a password.
local function shellQuote(s)
  return "'" .. s:gsub("'", "'\\''") .. "'"
end

-- Endpoint that the TUN service forwards traffic of a proxy to
local function tunOutbound(name)
  local config = ProxyConfigs[name]
  if config and config.locations then
    local rc = executeCondition(config.condition, true)
    config = rc >= 0 and config[config.locations[rc + 1]] or nil
  end
  local addrs = config and config.global or {}
  if addrs[5] and addrs[6] then
    return { tag = "proxy", type = "socks",
             server = addrs[5], server_port = tonumber(addrs[6]) }
  elseif addrs[1] and addrs[2] then
    return { tag = "proxy", type = "http",
             server = addrs[1], server_port = tonumber(addrs[2]) }
  end
end

-- Homebrew installs command line tools outside Hammerspoon's PATH.
local function findHomebrewExecutable(name)
  return tfind({ "/opt/homebrew/bin/" .. name, "/usr/local/bin/" .. name },
      function(path) return hs.fs.attributes(path, "mode") == "file" end)
end

local PAC_ROUTE_TYPES = {
  PROXY = "http", HTTP = "http", SOCKS = "socks", SOCKS4 = "socks", SOCKS5 = "socks",
}

-- Evaluate a PAC file through macOS CFNetwork so both single-URL exit probes
-- and TUN-mode batch queries match system proxy resolution without external tools.
local SYSTEM_PAC_EVAL_SCRIPT = [=[
ObjC.import("Foundation");
ObjC.import("CFNetwork");
ObjC.import("stdlib");
function run(argv) {
  var pac = $.NSString.stringWithContentsOfFileEncodingError(argv[0], $.NSUTF8StringEncoding, null);
  if (pac.isNil()) pac = $.NSString.stringWithContentsOfFileEncodingError(argv[0], $.NSISOLatin1StringEncoding, null);
  if (pac.isNil()) $.exit(2);
  var batch = argv[1] === "file";
  var urls;
  if (batch) {
    var text = $.NSString.stringWithContentsOfFileEncodingError(argv[2], $.NSUTF8StringEncoding, null);
    if (text.isNil()) $.exit(2);
    urls = text.js.split(/\r?\n/).filter(function(s) { return s.length > 0; });
  } else {
    urls = [argv[2]];
  }
  var lines = [];
  for (var i = 0; i < urls.length; i++) {
    var target = $.NSURL.URLWithString(urls[i]);
    if (target.isNil()) {
      if (batch) continue;
      $.exit(1);
    }
    var err = Ref();
    var ref = $.CFNetworkCopyProxiesForAutoConfigurationScript(pac, target, err);
    var arr = ObjC.castRefToObject(ref);
    if (arr.isNil()) $.exit(1);
    var items = ObjC.deepUnwrap(arr) || [];
    var routes = [];
    for (var j = 0; j < items.length; j++) {
      var item = items[j];
      var t = item.kCFProxyTypeKey;
      if (t === "kCFProxyTypeNone") {
        routes.push("DIRECT");
      } else if (t === "kCFProxyTypeHTTP" || t === "kCFProxyTypeHTTPS" || t === "kCFProxyTypeSOCKS") {
        var host = item.kCFProxyHostNameKey;
        var port = item.kCFProxyPortNumberKey;
        if (host && port) {
          if (host.indexOf(":") !== -1 && host[0] !== "[") host = "[" + host + "]";
          var kind = t === "kCFProxyTypeSOCKS"
            ? (item.kCFStreamPropertySOCKSVersion === "kCFStreamSocketSOCKSVersion4" ? "SOCKS4" : "SOCKS5")
            : "PROXY";
          routes.push(kind + " " + host + ":" + port);
        }
      }
    }
    lines.push(batch ? (urls[i] + " : " + routes.join("; ")) : routes.join("; "));
  }
  return lines.join("\n");
}
]=]

-- Domain or IPv4 address in a PAC string literal, such as a gfwlist rule
local function pacLiteralHost(literal)
  local host = literal:gsub("\\/", "/"):gsub("^@@", ""):gsub("^||", "")
      :gsub("^|", ""):gsub("^%a+://", ""):gsub("^%*?%.", ""):match("^[%w%.%-]+")
  if host and (host:match("%.%a[%w%-]*$") or host:match("^%d+%.%d+%.%d+%.%d+$")) then
    return host:lower()
  end
end

-- Outbounds, route rules and final outbound from a PAC file evaluated with
-- macOS CFNetwork. TUN mode sees no URLs, so every host the PAC mentions is
-- evaluated, and hosts routed like the PAC's default need no rule unless
-- they are exceptions under a host routed otherwise.
local function systemPACRoute(body)
  mkdir(tunServiceDir)
  local pacPath, urlsPath = tunServiceDir .. "proxy.pac", tunServiceDir .. "urls.txt"
  local hosts, seen = { "hammerspoon-tun.invalid" }, {}
  for literal in body:gmatch('"([^"\n]*)"') do
    local host = pacLiteralHost(literal)
    if host and not seen[host] then seen[host] = true; tinsert(hosts, host) end
  end
  for literal in body:gmatch("'([^'\n]*)'") do
    local host = pacLiteralHost(literal)
    if host and not seen[host] then seen[host] = true; tinsert(hosts, host) end
  end
  local pacFile, urlsFile = io.open(pacPath, "w"), io.open(urlsPath, "w")
  if pacFile == nil or urlsFile == nil then return end
  pacFile:write(body)
  pacFile:close()
  for _, host in ipairs(hosts) do urlsFile:write("https://", host, "/\n") end
  urlsFile:close()
  local output, ok = hs.execute(strfmt(
      "/usr/bin/osascript -l JavaScript -e %s -- %s file %s",
      shellQuote(SYSTEM_PAC_EVAL_SCRIPT), shellQuote(pacPath), shellQuote(urlsPath)))
  if not ok then return end

  local outbounds, routes = {}, {}
  local function outboundTag(route)
    if route == "DIRECT" then return "direct" end
    local kind, host, port = route:match("^([%u%d]+)%s+%[?([^%s%]]+)%]?:(%d+)$")
    if PAC_ROUTE_TYPES[kind] == nil then return end
    local tag = kind .. " " .. host .. ":" .. port
    if not tfind(outbounds, function(o) return o.tag == tag end) then
      local outbound = { tag = tag, type = PAC_ROUTE_TYPES[kind],
                         server = host, server_port = tonumber(port) }
      if kind == "SOCKS4" then outbound.version = "4a" end
      tinsert(outbounds, outbound)
    end
    return tag
  end
  for line in output:gmatch("[^\n]+") do
    local host, result = line:match("^https://(.-)/ : (.*)$")
    local route = result and (result:match("^%s*([^;]-)%s*;") or result:match("^%s*(.-)%s*$"))
    if host and route then routes[host] = outboundTag(route) end
  end
  local final = routes["hammerspoon-tun.invalid"]
  if final == nil then return end

  local groups, order = {}, {}
  local function add(tag, host)
    if groups[tag] == nil then
      groups[tag] = { domains = {}, addresses = {} }
      tinsert(order, tag)
    end
    if host:match("^%d+%.%d+%.%d+%.%d+$") then
      tinsert(groups[tag].addresses, host .. "/32")
    else
      tinsert(groups[tag].domains, host)
    end
  end
  local exceptions = {}
  for i = 2, #hosts do
    local host, tag = hosts[i], routes[hosts[i]]
    if tag and tag ~= final then
      add(tag, host)
    elseif tag == final then
      local parent = host:match("^[^.]+%.(.+)$")
      while parent do
        if routes[parent] and routes[parent] ~= final then
          tinsert(exceptions, host)
          break
        end
        parent = parent:match("^[^.]+%.(.+)$")
      end
    end
  end
  local rules = {}
  if #exceptions > 0 then
    tinsert(rules, { domain_suffix = exceptions, outbound = final })
  end
  for _, tag in ipairs(order) do
    local group = groups[tag]
    if #group.domains > 0 then
      tinsert(rules, { domain_suffix = group.domains, outbound = tag })
    end
    if #group.addresses > 0 then
      tinsert(rules, { ip_cidr = group.addresses, outbound = tag })
    end
  end
  return outbounds, rules, final
end

local function startTUNService(name)
  local outbounds, pacRules, final
  local info = NetworkWatcher:proxies()
  if info.ProxyAutoConfigEnable == 1 then
    local status, body = hs.http.get(info.ProxyAutoConfigURLString)
    if status == 200 and body ~= nil then
      outbounds, pacRules, final = systemPACRoute(body)
    end
    if outbounds == nil then
      hs.alert("Unable to evaluate the PAC file for TUN mode.")
      return false
    end
  else
    local outbound = tunOutbound(name)
    if outbound == nil then return false end
    outbounds, final = { outbound }, "proxy"
  end

  local singbox = findHomebrewExecutable("sing-box")
  if singbox == nil then
    hs.alert("sing-box is not installed, so TUN mode cannot be started. Install it with: brew install sing-box")
    return false
  end

  local rules = {
    { action = "sniff" },
    { protocol = "dns", action = "hijack-dns" },
    { ip_is_private = true, outbound = "direct" },
  }
  -- Let local proxy clients reach their servers directly instead of looping
  -- their own connections back into the TUN interface.
  for _, outbound in ipairs(outbounds) do
    if outbound.server == "127.0.0.1" or outbound.server == "localhost" then
      local path = hs.execute(strfmt(
          "pid=$(/usr/sbin/lsof -nP -iTCP:%d -sTCP:LISTEN -t | head -1); "
          .. '[ -n "$pid" ] && /bin/ps -o comm= -p "$pid"', outbound.server_port))
      path = path and path:match("^%s*(.-)%s*$")
      if path and path ~= "" then
        tinsert(rules, 3, { process_path = { path }, outbound = "direct" })
      end
    end
  end
  for _, rule in ipairs(pacRules or {}) do tinsert(rules, rule) end
  tinsert(outbounds, { type = "direct", tag = "direct" })
  local singboxConfig = {
    log = { level = "warn" },
    dns = {
      servers = {
        { type = "fakeip", tag = "fakeip", inet4_range = "198.18.0.0/15" },
        { type = "local", tag = "local" },
      },
      rules = {{ query_type = { "A", "AAAA" }, server = "fakeip" }},
      final = "local",
    },
    inbounds = {{ type = "tun", tag = "tun-in",
                  address = { TUN_SERVICE_ADDRESS .. "/30" }, auto_route = true }},
    outbounds = outbounds,
    route = {
      auto_detect_interface = true,
      default_domain_resolver = "local",
      rules = rules,
      final = final,
    },
  }

  mkdir(tunServiceDir)
  local configPath = tunServiceDir .. "config.json"
  local scriptPath = tunServiceDir .. "run.sh"
  if not hs.json.write(singboxConfig, configPath, true, true) then return false end
  local flag = io.open(tunServiceFlag, "w")
  if flag == nil then return false end
  flag:write(tostring(hs.timer.absoluteTime()))
  flag:close()
  tunServiceFailed = false
  -- A running service restarts sing-box with the new configuration.
  if tunServiceSession() then return true end

  -- The service runs as root until Hammerspoon quits or the control file is
  -- removed. It runs sing-box with a root-owned copy of the configuration,
  -- rejecting settings that make sing-box write files, and writes only
  -- under TUN_SERVICE_ROOT.
  local script = io.open(scriptPath, "w")
  if script == nil then return false end
  script:write(strfmt([[
control=%s
config=%s
copy=%s.json
current=
pid=
while kill -0 %d 2>/dev/null && [ -e "$control" ]; do
  touch %s.alive
  wanted=$(cat "$control")
  if [ "$wanted" != "$current" ]; then
    [ -n "$pid" ] && kill $pid && wait $pid
    pid=
    current=$wanted
    if [ "$wanted" != stop ] && cp "$config" "$copy" \
        && ! grep -qE '"(output|cache_file|path|external_ui|external_controller)"' "$copy"; then
      %s run -c "$copy" > %s.log 2>&1 &
      pid=$!
    fi
  fi
  sleep 1
done
[ -n "$pid" ] && kill $pid
rm -f "$copy" %s.alive
]], shellQuote(tunServiceFlag), shellQuote(configPath), TUN_SERVICE_ROOT,
    hs.processInfo.processID, TUN_SERVICE_ROOT, shellQuote(singbox),
    TUN_SERVICE_ROOT, TUN_SERVICE_ROOT))
  script:close()

  local command = strfmt("(umask 077; cp %s %s.sh && /bin/sh %s.sh) > /dev/null 2>&1 &",
      shellQuote(scriptPath), TUN_SERVICE_ROOT, TUN_SERVICE_ROOT)
  -- Ask for the password only in the system's authorization dialog.
  local function authorizeWithPassword()
    local task = hs.task.new("/usr/bin/osascript", function(exitCode)
      if exitCode ~= 0 then tunServiceFailed = true end
    end, { "-e", 'do shell script "' .. command:gsub('\\', '\\\\'):gsub('"', '\\"')
        .. '" with prompt "Hammerspoon needs administrator privileges to start TUN mode."'
        .. ' with administrator privileges' })
    if task == nil or not task:start() then tunServiceFailed = true end
  end
  -- sudo tries Touch ID where PAM enables pam_tid. Without a terminal it
  -- cannot ask for a password, so failing or cancelling Touch ID falls back
  -- to the system dialog. Run asynchronously so neither blocks Hammerspoon.
  local task = hs.task.new("/usr/bin/sudo", function(exitCode)
    if exitCode ~= 0 then authorizeWithPassword() end
  end, { "--", "/bin/sh", "-c", command })
  if task == nil or not task:start() then authorizeWithPassword() end
  return true
end

-- Enable TUN mode for the active proxy, trying only once.
local function enableTUN(name)
  local appid = proxyAppBundleIDs[name]
  -- Hammerspoon's TUN service is used unless clients are set to use their
  -- own or sing-box is not installed.
  local clientTUN = preferClientTUN or findHomebrewExecutable("sing-box") == nil
  local appVer = appid and clientTUN and applicationVersion(appid)
  if appVer and name == "MonoCloud" and appVer >= "1.0" then
    -- MonoCloud provides Enhanced Mode (TUN) since 1.0.
    return clickRightMenuBarItem(appid, "Enhanced Mode (TUN)")
  elseif appVer and name == "v2rayN" and appVer >= "7.2.2" then
    -- v2rayN runs its TUN core with sudo on macOS since 7.2.2.
    return clickV2rayNTun(true)
  end
  return startTUNService(name)
end

-- Turn off the TUN mode enabled from the menu, trying only once.
local function disableTUN()
  if tunOwner == nil then return true end
  local appid = proxyAppBundleIDs[tunOwner]
  if tunServiceActive() then
    local flag = io.open(tunServiceFlag, "w")
    if flag then flag:write("stop"); flag:close() end
  elseif appid and find(appid) ~= nil then
    if tunOwner == "MonoCloud" then
      clickRightMenuBarItem(appid, "Local Proxy Only")
    elseif tunOwner == "v2rayN" then
      clickV2rayNTun(false)
    end
  end
  tunOwner = nil
  hs.settings.set("proxy.tunOwner", nil)
  return true
end

-- Proxy activation strategies.
--
-- Maps proxy clients and modes (global / pac) to activation routines,
-- combining application toggling and system proxy configuration.

-- Activate proxy client and configure system proxy according to mode
local proxyActivateFuncs = {
  V2RayX = {
    global = function()
      if toggleV2RayX(true) then
        if clickRightMenuBarItem(proxyAppBundleIDs.V2RayX, "Global Mode") then
          return enable_proxy_global("V2RayX")
        end
      end
      return false
    end,
    pac = function()
      if toggleV2RayX(true) then
        if clickRightMenuBarItem(proxyAppBundleIDs.V2RayX, "PAC Mode") then
          return enable_proxy_PAC("V2RayX")
        end
      end
      return false
    end
  },

  V2rayU = {
    global = function()
      local appid = proxyAppBundleIDs.V2rayU
      if toggleV2RayU(true) then
        local title = v2rayUTitle(appid, "Global Mode",
            "Global Mode (set system proxies)")
        if clickRightMenuBarItem(appid, title) then
          return enable_proxy_global("V2rayU")
        end
      end
      return false
    end,
    pac = function()
      local appid = proxyAppBundleIDs.V2rayU
      if toggleV2RayU(true) then
        local title = v2rayUTitle(appid, "Pac Mode",
            "PAC Mode (pac rule Proxy)")
        if clickRightMenuBarItem(appid, title) then
          return enable_proxy_PAC("V2rayU")
        end
      end
      return false
    end
  },

  v2rayN = {
    global = function()
      if clickV2rayNMode("global") then
        return enable_proxy_global("v2rayN")
      end
      return false
    end,
    pac = function()
      if clickV2rayNMode("pac") then
        return enable_proxy_global("v2rayN", nil, "pac")
      end
      return false
    end
  },

  ["Clash Verge Rev"] = {
    global = function()
      if ensureProxyAppRunning("Clash Verge Rev")
          and clickClashVergeMode("Global Mode") then
        return enable_proxy_global("Clash Verge Rev")
      end
      return false
    end,
    pac = function()
      if ensureProxyAppRunning("Clash Verge Rev")
          and clickClashVergeMode("Rule Mode") then
        return enable_proxy_global("Clash Verge Rev")
      end
      return false
    end
  },

  MonoCloud = {
    global = function()
      local index = monoCloudOutboundMode("Global")
      if index and toggleMonoCloud(false) then
        if clickRightMenuBarItem(proxyAppBundleIDs.MonoCloud, { "Outbound Mode", index }) then
          return enable_proxy_global("MonoCloud")
        end
      end
      return false
    end,
    pac = function()
      local index = monoCloudOutboundMode("Rule")
      if index and toggleMonoCloud(false) then
        if clickRightMenuBarItem(proxyAppBundleIDs.MonoCloud, { "Outbound Mode", index }) then
          return enable_proxy_global("MonoCloud")
        end
      end
      return false
    end
  }
}

-- menubar for proxy
local proxy = hs.menubar.new(true, "PROXY")
require("utils.menubar").register(proxy)
local proxyIconPath = hs.configdir .. "/static/menubar/"
local proxyIconCacheDir = hs.fs.temporaryDirectory()
    .. hs.settings.bundleID .. "/images/"
local proxyForIcon = ""
local proxyAppIconBundleID
local composedProxyIcons = {}
local proxyUsesLightForeground
local nextProxyThemeCheck = 0

local function imageLuminanceAt(image, x, y)
  local color = image:colorAt(hs.geometry.point(x, y))
  local rgb = color and hs.drawing.color.asRGB(color)
  if type(rgb) ~= "table" then return end
  return 0.2126 * rgb.red + 0.7152 * rgb.green + 0.0722 * rgb.blue
end

-- Read the actual foreground used for a template icon in the menu bar.
-- This can differ from the global interface style because of the wallpaper.
local function menuBarUsesLightForeground()
  local app = hs.application.frontmostApplication()
  if not app then return end
  local appleMenu = getc(toappui(app), AX.MenuBar, 1, AX.MenuBarItem, 1)
  if not appleMenu or not appleMenu.AXPosition or not appleMenu.AXSize then
    return
  end
  local frame = hs.geometry.rect(
      appleMenu.AXPosition.x, appleMenu.AXPosition.y,
      appleMenu.AXSize.w, appleMenu.AXSize.h)
  local screen = hs.screen.mainScreen()
  local screenFrame = screen:fullFrame()
  if not frame or frame.x < screenFrame.x or frame.y < screenFrame.y
      or frame.x + frame.w > screenFrame.x + screenFrame.w
      or frame.y + frame.h > screenFrame.y + screenFrame.h then
    return
  end

  local snapshot = screen:snapshot(frame)
  if not snapshot then return end
  local size = snapshot:size()
  if size.w < 4 or size.h < 4 then return end

  local foreground = imageLuminanceAt(snapshot, size.w / 2, size.h / 2)
  local backgrounds = {
    imageLuminanceAt(snapshot, 1, 1),
    imageLuminanceAt(snapshot, size.w - 2, 1),
    imageLuminanceAt(snapshot, 1, size.h - 2),
    imageLuminanceAt(snapshot, size.w - 2, size.h - 2),
  }
  if not foreground or backgrounds[1] == nil or backgrounds[2] == nil
      or backgrounds[3] == nil or backgrounds[4] == nil then
    return
  end
  local background = (backgrounds[1] + backgrounds[2]
      + backgrounds[3] + backgrounds[4]) / 4
  if math.abs(foreground - background) < 0.15 then return end
  return foreground > background
end

local function composeProxyIcon(bundleID, lightForeground)
  local appVer = tostring(applicationVersion(bundleID) or "unknown")
  local cacheKey = bundleID .. "-" .. appVer
      .. (lightForeground and "-white" or "-black")
  local cacheFile = proxyIconCacheDir .. "proxy-" .. cacheKey .. ".png"
  if composedProxyIcons[cacheKey] then return composedProxyIcons[cacheKey] end
  if exists(cacheFile) then
    composedProxyIcons[cacheKey] = hs.image.imageFromPath(cacheFile)
    if composedProxyIcons[cacheKey] then return composedProxyIcons[cacheKey] end
  end

  local appIcon = hs.image.imageFromAppBundle(bundleID)
  if not appIcon then return end

  local color = { white = lightForeground and 1 or 0 }
  local canvas = hs.canvas.new({ x = 0, y = 0, w = 18, h = 18 })
  local center, nodes = { x = 8, y = 8.8 }, {{ x = 4.2, y = 4.7 }, { x = 12, y = 4.7 }, { x = 8, y = 13.6 }}
  for _, node in ipairs(nodes) do
    canvas:appendElements({ type = "segments", action = "stroke", coordinates = { center, node }, strokeColor = color, strokeWidth = 1.4 },
      { type = "circle", action = "fill", center = node, radius = 1.6, fillColor = color })
  end
  canvas:appendElements(
    { type = "circle", action = "fill", center = center, radius = 2, fillColor = color },
    { type = "image", image = appIcon, imageAlpha = 1,
      frame = { x = 8.8, y = 8.8, w = 9.0, h = 9.0 },
      imageScaling = "scaleProportionally" })

  local icon = canvas:imageFromCanvas()
  canvas:delete()
  composedProxyIcons[cacheKey] = icon
  if icon then
    mkdir(proxyIconCacheDir)
    icon:saveToFile(cacheFile, false, "PNG")
  end
  return icon
end

local function applyProxyIcon()
  local icon = "proxy.pdf"
  local template = true
  if proxyForIcon == "" then
    if not composedProxyIcons.disabled then
      local canvas = hs.canvas.new({ x = 0, y = 0, w = 18, h = 18 })
      canvas:appendElements(
        { type = "image", image = hs.image.imageFromPath(proxyIconPath .. "proxy.pdf") },
        { type = "rectangle", action = "fill", fillColor = { white = 0.55 },
          compositeRule = "sourceIn" })
      composedProxyIcons.disabled = canvas:imageFromCanvas()
      canvas:delete()
    end
    icon = composedProxyIcons.disabled
    template = false
  elseif proxyAppIconBundleID then
    local composed = composeProxyIcon(
        proxyAppIconBundleID, proxyUsesLightForeground)
    if composed then icon, template = composed, false end
  end
  if type(icon) == "string" then icon = proxyIconPath .. icon end
  proxy:setIcon(icon, template)
  local label = proxyForIcon
  if label == "" then label = "Off" end
  proxy:setTooltip("Proxy: " .. label)
end

local function refreshProxyIconTheme(force)
  if not proxyAppIconBundleID then return end
  local now = hs.timer.secondsSinceEpoch()
  if not force and now < nextProxyThemeCheck then return end

  local detected = menuBarUsesLightForeground()
  nextProxyThemeCheck = now + (detected == nil and 1 or 5)
  if detected ~= nil and detected ~= proxyUsesLightForeground then
    proxyUsesLightForeground = detected
    applyProxyIcon()
  end
end

-- Set the proxy icon, composing a third-party app icon when available.
local function setProxyIcon(enabledProxy)
  proxyForIcon = enabledProxy or ""
  proxyAppIconBundleID = proxyAppBundleIDs[proxyForIcon]
  if proxyAppIconBundleID then
    local detected = menuBarUsesLightForeground()
    if detected == nil then detected = hs.host.interfaceStyle() == "Dark" end
    proxyUsesLightForeground = detected
  end
  applyProxyIcon()
end

setProxyIcon(nil)
SystemProxyThemeWatcher = hs.distributednotifications.new(function()
  hs.timer.doAfter(0.1, function() refreshProxyIconTheme(true) end)
end, "AppleInterfaceThemeChangedNotification"):start()
local proxyMenu = {}

-- Proxy configuration loader.
--
-- Loads and normalizes proxy configurations from JSON files,
-- supporting optional conditions and multiple locations.
ProxyConfigs = {}

local function parseProxyModes(spec, client)
  local config = { routing = {} }
  if type(spec.pac) == "string" then config.PAC = spec.pac end
  for _, mode in ipairs({ "global", "pac" }) do
    local settings = spec[mode]
    if type(settings) == "table" then
      local addresses = settings
      if client == "v2rayN" and mode == "pac" then addresses = type(spec.global) == "table" and spec.global or {} end
      local httpIp, httpPort = (type(addresses.http) == "string" and addresses.http or ""):match("(.+):(%d+)")
      local httpsIp, httpsPort = (type(addresses.https) == "string" and addresses.https or ""):match("(.+):(%d+)")
      local socksIp, socksPort = (type(addresses.socks5) == "string" and addresses.socks5 or ""):match("(.+):(%d+)")
      config[mode] = { httpIp, httpPort, httpsIp, httpsPort, socksIp, socksPort }
      config.routing[mode] = settings.routing
    end
  end
  return config
end

-- Parse proxy configuration definitions into normalized runtime structure
local function parseProxyConfigurations(configs)
  for name, config in pairs(configs) do
    ProxyConfigs[name] = config.locations == nil and parseProxyModes(config, name) or {}
    if config.condition ~= nil then
      ProxyConfigs[name].condition = config.condition
      if config.locations ~= nil then
        ProxyConfigs[name].locations = config.locations
        for _, loc in ipairs(config.locations) do
          ProxyConfigs[name][loc] = parseProxyModes(config[loc], name)
        end
      end
    end
  end
end

local proxyConfigs
if exists("config/proxy.json") then
  proxyConfigs = hs.json.read("config/proxy.json")
end
if proxyConfigs ~= nil then
  parseProxyConfigurations(proxyConfigs)
end

local privateProxyConfigs
if exists("config/proxy-local.json") then
  privateProxyConfigs = hs.json.read("config/proxy-local.json")
end
if privateProxyConfigs ~= nil then
  parseProxyConfigurations(privateProxyConfigs)
end

-- Shared styled text for section headers, mimicking macOS standard
-- section header appearance (smaller bold system font, secondary label color).
local SECTION_HEADER_STYLE = {
  font = { name = ".AppleSystemUIFontBold", size = 11 },
  color = { list = "System", name = "secondaryLabelColor" },
}

local function styledTitle(text)
  return hs.styledtext.new(text, SECTION_HEADER_STYLE)
end

-- Proxy menubar.
--
-- Builds and maintains a dynamic menubar menu reflecting
-- current system proxy state and available proxy configurations.

local proxyMenuItemCandidates =
{
  {
    appname = "V2RayX",
    shortcut = 'x',
    items = {
      {
        title = "    Global Mode",
        fn = proxyActivateFuncs.V2RayX.global
      },

      {
        title = "    PAC Mode",
        fn = proxyActivateFuncs.V2RayX.pac
      }
    }
  },

  {
    appname = "V2rayU",
    shortcut = 'u',
    items = {
      {
        title = "    Global Mode",
        fn = proxyActivateFuncs.V2rayU.global
      },

      {
        title = "    PAC Mode",
        fn = proxyActivateFuncs.V2rayU.pac
      }
    }
  },

  {
    appname = "v2rayN",
    shortcut = 'n',
    items = {
      {
        title = "    Global Mode",
        fn = proxyActivateFuncs.v2rayN.global
      },
      {
        title = "    PAC Mode",
        fn = proxyActivateFuncs.v2rayN.pac
      }
    }
  },

  {
    appname = "Clash Verge Rev",
    shortcut = 'c',
    items = {
      {
        title = "    Global Mode",
        fn = proxyActivateFuncs["Clash Verge Rev"].global
      },

      {
        title = "    PAC Mode",
        fn = proxyActivateFuncs["Clash Verge Rev"].pac
      }
    }
  },

  {
    appname = "MonoCloud",
    shortcut = 'm',
    items = {
      {
        title = "    Global Mode",
        fn = proxyActivateFuncs.MonoCloud.global
      },

      {
        title = "    PAC Mode",
        fn = proxyActivateFuncs.MonoCloud.pac
      }
    }
  },
}

-- Proxy menu registration and state synchronization.
--
-- This section:
-- - Detects current system proxy state
-- - Matches it against configured proxy definitions
-- - Builds the menubar menu accordingly
-- - Reacts to network changes and service switches

-- Wrap proxy menu item to update checked state and extra info dynamically
local registerProxyMenu
local parseProxyInfo
local proxyActivationTimer
local proxyLaunchTimer
-- How each proxy mode is activated, keyed by "<proxy>/<mode>", so that
-- System Proxy and TUN Mode can activate the current or last proxy mode.
local proxyModeSpecs = {}

local function updateProxyWrapper(wrapped, appname)
  if appname and wrapped.tun == nil and rawget(wrapped, "title") then
    proxyModeSpecs[appname .. "/" .. wrapped.title:match("%S+")] = wrapped
  end
  local fn = function(mod, item)
    if proxyLaunchTimer then
      proxyLaunchTimer:stop()
      proxyLaunchTimer = nil
    end
    if proxyActivationTimer then
      proxyActivationTimer:stop()
      proxyActivationTimer = nil
    end
    tunActivating = false
    local appid = proxyAppBundleIDs[appname]
    local previousApp = appid and find(appid)
    local restoreV2rayN = appname == "v2rayN"
        and (previousApp == nil or #previousApp:visibleWindows() == 0)
    local collapseOverflow
    local reveal = require("utils.menubar_reveal")
    -- Like the system proxy, TUN mode carries over to the activated proxy:
    -- it is switched off for the previous one and on for the new one. The
    -- TUN service also follows the PAC rules of the mode, so it restarts.
    local controller = tunOwner or tunActive and tunController() or nil
    -- System Proxy leaves TUN mode even for the same proxy; TUN Mode chosen
    -- while direct activates the last proxy mode with TUN mode.
    local leaveTUN = controller ~= nil and wrapped.tun ~= true
        and (appname == nil or controller ~= appname or tunServiceActive()
             or wrapped.noTUN)
    local carryTUN = leaveTUN and wrapped.tun == nil and appname ~= nil
        and not wrapped.noTUN or wrapped.withTUN
    local tunApp = leaveTUN and not tunServiceActive()
        and proxyAppBundleIDs[controller] and find(proxyAppBundleIDs[controller]) or nil
    if tunApp and tunApp ~= previousApp
        and OS_VERSION >= OS["Golden Gate"]:withMinor(2) then
      local collapsed = reveal.collapsedSources(tunApp)
      collapseOverflow = collapsed and reveal.expandFor(collapsed[1]) or nil
    end
    local run = function()
      if leaveTUN then
        leaveTUN = false
        tunOwner = controller
        disableTUN()
      end
      local activated = wrapped.fn(mod, item) ~= false
      if activated and wrapped.tun then
        tunOwner, tunActivating = appname, true
        hs.settings.set("proxy.tunOwner", appname)
      end
      return activated
    end
    local matched = false
    local activate = function()
      local activated = run()
      -- Enabling TUN mode may wait for an administrator password.
      local deadline = hs.timer.secondsSinceEpoch() + (wrapped.tun and 60 or 10)
      proxyActivationTimer = hs.timer.waitUntil(function()
        -- TUN mode is switched only once, whether or not that succeeds.
        if not activated and wrapped.tun == nil
            and (appid == nil or find(appid) ~= nil) then
          activated = run()
        end
        -- Confirm the TUN state repeatedly until it matches the switch.
        if wrapped.tun then
          checkTUNState()
          return not activated or tunActive or tunServiceFailed
              or hs.timer.secondsSinceEpoch() >= deadline
        elseif wrapped.tun == false then
          checkTUNState()
          return not tunActive or hs.timer.secondsSinceEpoch() >= deadline
        end
        local enabledProxy, mode = parseProxyInfo(NetworkWatcher:proxies())
        matched = activated and enabledProxy == (appname or "")
            and (appname == nil or mode == wrapped.title:match("%S+"))
        return matched or hs.timer.secondsSinceEpoch() >= deadline
      end, function()
        proxyActivationTimer = nil
        if wrapped.tun then
          tunActivating = false
          if not tunActive then activated = false end
        end
        if restoreV2rayN then
          local app = find(appid)
          local window = app and app:mainWindow()
          if window then window:close(); app:hide() end
        end
        if collapseOverflow then collapseOverflow() end
        registerProxyMenu(false)
        if not activated then hs.alert("Unable to activate " .. (appname or "proxy")) end
        if carryTUN and matched then
          -- Wait for the previous TUN interface to go before starting anew.
          local tunDeadline = hs.timer.secondsSinceEpoch() + 10
          proxyActivationTimer = hs.timer.waitUntil(function()
            checkTUNState()
            return not tunActive or hs.timer.secondsSinceEpoch() >= tunDeadline
          end, function()
            proxyActivationTimer = nil
            updateProxyWrapper({
              title = "TUN Mode",
              fn = function() return enableTUN(appname) end,
              tun = true,
            }, appname).fn()
          end, 0.2)
        end
      end, 0.1)
    end
    if appid == nil then
      activate()
      return
    end
    local ready = function()
      local app = find(appid)
      if app == nil then return false end
      if appname == "v2rayN" then return true end
      local menu = getc(toappui(app).AXExtrasMenuBar,
          AX.MenuBarItem, 1, AX.Menu, 1)
      return #(getc(menu, AX.MenuItem) or {}) > 0
    end
    if ready() then
      activate()
      return
    end
    -- Since macOS 27.2 the menu of an icon collapsed in overflow is unreadable;
    -- expand overflow until the operation below is done.
    local collapsed = previousApp and OS_VERSION >= OS["Golden Gate"]:withMinor(2)
        and reveal.collapsedSources(previousApp)
    collapseOverflow = collapsed and reveal.expandFor(collapsed[1]) or collapseOverflow
    ensureProxyAppRunning(appname)
    local deadline = hs.timer.secondsSinceEpoch() + 10
    proxyActivationTimer = hs.timer.waitUntil(function()
      return ready() or hs.timer.secondsSinceEpoch() >= deadline
    end, function()
      proxyActivationTimer = nil
      if ready() then
        activate()
      else
        if collapseOverflow then collapseOverflow() end
        hs.alert("Error occurred while starting " .. appname .. ". Please retry")
      end
    end, 0.1)
  end

  return {
    title = wrapped.title,
    fn = fn,
    shortcut = wrapped.shortcut,
    checked = wrapped.checked,
  }
end

-- Register proxy menu entries for a specific proxy configuration
local function proxyMenuShortcut(index)
  return index < 10 and tostring(index) or index < 36 and string.char(index + 55) or nil
end

local function registerHTTPProxyEntries(menu, addr)
  addr = addr or {}
  local function endpoint(host, port)
    if host == nil or host == "" or port == nil or port == "" then return nil end
    return host .. ":" .. port
  end
  local http = endpoint(addr[1], addr[2])
  local https = endpoint(addr[3], addr[4])
  if http and http == https then
    tinsert(menu, { title = "HTTP(S)  " .. http, disabled = true })
  else
    if http then
      tinsert(menu, { title = "HTTP  " .. http, disabled = true })
    end
    if https then
      tinsert(menu, { title = "HTTPS  " .. https, disabled = true })
    end
  end
end

local function registerProxyMenuEntry(name, enabled, mode, proxyMenuIdx)
  local config, loc
  if ProxyConfigs[name].locations then
    local locations = ProxyConfigs[name].locations
    local rc = executeCondition(ProxyConfigs[name].condition, true)
    if rc >= 0 and #locations > rc then loc = locations[rc + 1]
    else return proxyMenuIdx end
    config = ProxyConfigs[name][loc]
  else
    if ProxyConfigs[name].condition
        and not executeCondition(ProxyConfigs[name].condition) then
      return proxyMenuIdx
    end
    config = ProxyConfigs[name]
  end
  if config ~= nil then
    tinsert(proxyMenu, { title = "-" })
    tinsert(proxyMenu, { title = styledTitle(name), disabled = true })
    if enabled and mode ~= nil then
      if mode == "PAC" then
        local PACFile = config.PAC
        tinsert(proxyMenu, {
          title = "PAC URL  " .. PACFile,
          disabled = true
        })
      else
        local addr = config.global
        registerHTTPProxyEntries(proxyMenu, addr)
        if addr and addr[5] and addr[6] then
          tinsert(proxyMenu, { title = "SOCKS5  " .. addr[5] .. ":" .. addr[6], disabled = true })
        end
      end
    end
    if config.global ~= nil then
      tinsert(proxyMenu, updateProxyWrapper({
        title = "    Global Mode",
        fn = function() enable_proxy_global(name, loc) end,
        shortcut = proxyMenuShortcut(proxyMenuIdx),
        checked = enabled and mode == "Global"
      }, name))
      proxyMenuIdx = proxyMenuIdx + 1
    end
    if config.PAC ~= nil then
      tinsert(proxyMenu, updateProxyWrapper({
        title = "    PAC Mode",
        fn = function() enable_proxy_PAC(name, loc) end,
        shortcut = proxyMenuShortcut(proxyMenuIdx),
        checked = enabled and mode == "PAC"
      }, name))
      proxyMenuIdx = proxyMenuIdx + 1
    end
  end
  return proxyMenuIdx
end

-- Parse current system proxy state and detect enabled proxy and mode
local function proxyAddressesMatch(info, addrs)
  if not addrs then return false end
  local active = false
  for index, protocol in ipairs({ "HTTP", "HTTPS", "SOCKS" }) do
    local host, port = addrs[index * 2 - 1], addrs[index * 2]
    local enabled = info[protocol .. "Enable"] == 1
    if host and port then
      if not enabled or host ~= info[protocol .. "Proxy"] or port ~= tostring(info[protocol .. "Port"]) then return false end
      active = true
    elseif enabled then return false end
  end
  return active
end

-- Mode of a proxy from its client's own state where it serves both modes
-- through the same addresses
local function proxyClientMode(appname)
  local appid = proxyAppBundleIDs[appname]
  if appname == "Clash Verge Rev" then
    if find(appid) == nil then return end
    local outboundModeMenu = clashVergeModeMenu(appid)
    if outboundModeMenu == nil then return end
    local ruleMode = getc(outboundModeMenu, AX.MenuItem,
        localizedString("Rule Mode", appid))
    local globalMode = getc(outboundModeMenu, AX.MenuItem,
        localizedString("Global Mode", appid))
    if ruleMode and ruleMode.AXMenuItemMarkChar == "✓" then
      return "PAC"
    elseif globalMode and globalMode.AXMenuItemMarkChar == "✓" then
      return "Global"
    end
  elseif appname == "v2rayN" then
    local name = v2rayNRoutingName()
    if matchesV2rayNRoute(name, "global") then
      return "Global"
    elseif matchesV2rayNRoute(name, "pac") then
      return "PAC"
    end
  elseif appname == "MonoCloud" then
    -- Saved outbound modes: 0 rule-based, 1 lite, 2 global, 3 advanced
    -- rule-based. Rule-based modes serve as PAC mode.
    local outbound = get(monoCloudSettings(), "active_outbound_mode")
    if outbound == 2 then
      return "Global"
    elseif outbound == 0 or outbound == 3 then
      return "PAC"
    elseif outbound == 1 then
      return
    end
    if monoCloudOutboundMode("Global", true) then
      return "Global"
    elseif monoCloudOutboundMode("Rule", true) then
      return "PAC"
    end
  else
    return "Global"
  end
end

-- Proxy whose client runs the active TUN mode, if it can be told
tunController = function()
  if tunOwner then return tunOwner end
  -- The TUN service forwards to the proxy set as the system proxy.
  if tunServiceActive() then
    local enabledProxy = parseProxyInfo(NetworkWatcher:proxies(), false)
    if enabledProxy ~= "" then return enabledProxy end
  end
  if find(proxyAppBundleIDs.v2rayN) and v2rayNTunEnabled() then
    return "v2rayN"
  end
  local app = find(proxyAppBundleIDs.MonoCloud)
  local enhanced = app and get(monoCloudSettings(), "tun_actived")
  if enhanced == nil and app then
    local item = getc(toappui(app).AXExtrasMenuBar, AX.MenuBarItem, 1,
        AX.Menu, 1, AX.MenuItem, "Enhanced Mode (TUN)")
    enhanced = item and item.AXMenuItemMarkChar == "✓"
  end
  if enhanced then return "MonoCloud" end
end

parseProxyInfo = function(info, require_mode)
  if require_mode == nil then require_mode = true end
  local enabledProxy = ""
  local mode = nil
  if info.ProxyAutoConfigEnable == 1 then
    for appname, config in pairs(ProxyConfigs) do
      if config.locations == nil then
        if config.PAC ~= nil
            and info.ProxyAutoConfigURLString:match(config.PAC) then
          enabledProxy = appname
          mode = "PAC"
        end
      else
        for _, loc in ipairs(config.locations) do
          local spec = config[loc]
          if spec.PAC ~= nil
              and info.ProxyAutoConfigURLString:match(spec.PAC) then
            enabledProxy = appname
            mode = "PAC"
            break
          end
        end
      end
      if mode ~= nil then break end
    end
  elseif info.HTTPEnable == 1 or info.HTTPSEnable == 1 or info.SOCKSEnable == 1 then
    for appname, config in pairs(ProxyConfigs) do
      if config.locations == nil then
        for _, proxyMode in ipairs({ "global", "pac" }) do
          local addrs = config[proxyMode]
          if proxyAddressesMatch(info, addrs) then
            enabledProxy = appname
            break
          end
        end
      else
        for _, loc in pairs(config.locations) do
          local spec = config[loc]
          if proxyAddressesMatch(info, spec.global) then
            enabledProxy = appname
            break
          end
        end
      end
      if enabledProxy ~= "" then
        if require_mode then mode = proxyClientMode(enabledProxy) end
        break
      end
    end
  end
  if require_mode then
    return enabledProxy, mode
  else
    return enabledProxy
  end
end

local proxyExitItem
local proxyExitMenu
local proxyExitCheckedAt = 0
local proxyExitRequest = 0
local proxyExitTask
local proxyExitTimer
local proxyExitCredentials = {}
local proxyExitAuthCancel

local function promptProxyExitCredentials(address, request)
  local thread = coroutine.running()
  local view, finished
  local function finish(username, password)
    if finished then return end
    finished = true
    proxyExitAuthCancel = nil
    hs.timer.doAfter(0, function()
      view:windowCallback(nil):delete()
      if request == proxyExitRequest then
        assert(coroutine.resume(thread, username, password))
      end
    end)
  end
  local controller = hs.webview.usercontent.new("proxyExitAuth")
  controller:setCallback(function(message)
    local body = message.body
    if type(body) ~= "table" then return end
    if body.cancel then
      finish()
    elseif type(body.username) == "string" and type(body.password) == "string" then
      finish(body.username, body.password)
    end
  end)
  local frame = hs.screen.mainScreen():frame()
  view = hs.webview.new({ x = frame.x + (frame.w - 400) / 2,
    y = frame.y + (frame.h - 300) / 2, w = 400, h = 300 },
    { privateBrowsing = true, javaScriptCanOpenWindowsAutomatically = false }, controller)
      :windowStyle({ "titled", "closable" }):windowTitle("Proxy Authentication Required")
      :allowTextEntry(true):windowCallback(function(action)
        if action == "closing" then finish() end
      end)
  local escapedAddress = address:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")
  view:html([=[<!doctype html><html lang="en"><meta charset="utf-8">
    <meta name="color-scheme" content="light dark">
    <style>
      body { font: 13px -apple-system, sans-serif; margin: 24px; }
      p { margin: 0 0 18px; overflow-wrap: anywhere; opacity: .7; }
      label { display: block; margin: 12px 0 5px; }
      input { box-sizing: border-box; width: 100%; padding: 7px; font: inherit; }
      footer { display: flex; justify-content: flex-end; gap: 8px; margin-top: 20px; }
      button { padding: 6px 18px; font: inherit; }
    </style><p>]=] .. escapedAddress .. [=[</p>
    <form id="auth" autocomplete="off">
      <label for="username">Username</label><input id="username" autofocus spellcheck="false" autocapitalize="none">
      <label for="password">Password</label><input id="password" type="password" autocomplete="off">
      <footer><button type="button" id="cancel">Cancel</button><button type="submit">Connect</button></footer>
    </form><script>
      const send = body => window.webkit.messageHandlers.proxyExitAuth.postMessage(body);
      document.getElementById('auth').onsubmit = event => {
        event.preventDefault();
        send({username: document.getElementById('username').value,
              password: document.getElementById('password').value});
      };
      document.getElementById('cancel').onclick = () => send({cancel: true});
      document.addEventListener('keydown', event => {
        if (event.key === 'Escape') { event.preventDefault(); send({cancel: true}); }
      });
    </script></html>]=]):show()
  proxyExitAuthCancel = function() finish() end
  view:hswindow():focus()
  return coroutine.yield()
end

local PROXY_EXIT_HELP = {
  pac_unreachable = "The configured PAC URL did not respond. Check the PAC URL and its local web server.",
  pac_invalid = "macOS could not evaluate the configured PAC file. Check the PAC file syntax.",
  pac_no_route = "The PAC file returned no route for the exit IP request. Check its FindProxyForURL result.",
  route_unsupported = "The PAC file returned an unsupported route. Use DIRECT, PROXY, HTTP, HTTPS, or SOCKS.",
  request_timeout = "The exit IP lookup timed out. Check the network and selected proxy, then retry.",
  proxy_auth_required = "The proxy server requires a username and password for the exit IP lookup.",
  request_failed = "The selected proxy route could not reach the exit IP service. Check that the proxy server is running.",
  response_invalid = "The exit IP service returned invalid data. Retry or check access to ipinfo.io.",
}

local function setProxyExitFailure(failure)
  proxyExitItem.tooltip = failure and
      (PROXY_EXIT_HELP[failure] or failure:match("^HTTP .+") or PROXY_EXIT_HELP.request_failed) or nil
end

local function awaitProxyExitTask(path, args, input, timeout, request, outputToFile)
  local thread = coroutine.running()
  local task
  local outputPath, inputPath
  if (not input and outputToFile ~= false) or outputToFile then
    outputPath = os.tmpname()
    tinsert(args, "--output")
    tinsert(args, outputPath)
  end
  local function cleanup()
    if inputPath then os.remove(inputPath); inputPath = nil end
    if outputPath then os.remove(outputPath); outputPath = nil end
  end
  local function finish(status, body)
    if outputPath then
      if status == 0 then
        local file = io.open(outputPath, "rb")
        if file then
          body = file:read("*a")
          file:close()
        else
          status, body = -1, ""
        end
      end
    end
    cleanup()
    if not task or proxyExitTask ~= task then return end
    proxyExitTask = nil
    if proxyExitTimer then proxyExitTimer:stop(); proxyExitTimer = nil end
    if request == proxyExitRequest then
      assert(coroutine.resume(thread, status, body))
    end
  end
  -- File output avoids pipe limits and menu-tracking delays in stream callbacks.
  if input then
    inputPath = os.tmpname()
    local file = io.open(inputPath, "wb")
    if not file then cleanup(); return -1, "" end
    local written = file:write(input)
    local closed = file:close()
    if not written or not closed then cleanup(); return -1, "" end
    for i, arg in ipairs(args) do
      if arg == "-" then args[i] = inputPath end
    end
  end
  task = hs.task.new(path, finish, args)
  if not task then cleanup(); return -1, "" end
  proxyExitTask = task
  if not task:start() then
    proxyExitTask = nil
    cleanup()
    return -1, ""
  end
  proxyExitTimer = hs.timer.doAfter(timeout, function()
    task:terminate()
    finish(-1, "")
  end)
  return coroutine.yield()
end

local function queryProxyExit(request, deadline)
  local function curl(url, address, timeout)
    local credentials = proxyExitCredentials[address]
    local input
    if credentials then
      local escaped = credentials:gsub("\\", "\\\\"):gsub('"', '\\"')
          :gsub("\r", "\\r"):gsub("\n", "\\n"):gsub("\t", "\\t"):gsub("\v", "\\v")
      input = 'proxy-user = "' .. escaped .. '"\n'
    end
    local args = {
      "-q", "--silent", "--show-error", "--fail", "--connect-timeout", "5",
      "--max-time", tostring(timeout), "--proxy", address,
      "--write-out", "%{http_connect} %{http_code}",
      "--noproxy", address == "" and "*" or "",
      "--header", "Cache-Control: no-cache", "--url", url,
    }
    if input then
      tinsert(args, "--config"); tinsert(args, "-"); tinsert(args, "--proxy-basic")
    end
    return awaitProxyExitTask("/usr/bin/curl", args, input, timeout + 1, request, true)
  end
  local routes = { "DIRECT" }
  local settings = NetworkWatcher:proxies()
  if settings.ProxyAutoConfigEnable == 1 then
    local status, body = curl(settings.ProxyAutoConfigURLString, "", 10)
    if status ~= 0 then return nil, status == 28 and "request_timeout" or "pac_unreachable" end
    local code, result = awaitProxyExitTask("/usr/bin/osascript",
        { "-l", "JavaScript", "-e", SYSTEM_PAC_EVAL_SCRIPT, "--", "-", "url", "https://www.google.com/" },
        body, 5, request)
    if code ~= 0 then return nil, "pac_invalid" end
    routes = {}
    for entry in result:gmatch("[^;]+") do
      local route = entry:match("^%s*(.-)%s*$")
      if route ~= "" then tinsert(routes, route) end
    end
    if #routes == 0 then return nil, "pac_no_route" end
  else
    for _, kind in ipairs({ "HTTPS", "HTTP", "SOCKS" }) do
      if settings[kind .. "Enable"] == 1 then
        local host = settings[kind .. "Proxy"]
        if host:find(":", 1, true) and host:sub(1, 1) ~= "[" then host = "[" .. host .. "]" end
        routes = { (kind == "SOCKS" and "SOCKS5 " or "PROXY ")
            .. host .. ":" .. settings[kind .. "Port"] }
        break
      end
    end
  end
  local schemes = { PROXY = "http", HTTP = "http", HTTPS = "https",
    SOCKS = "socks4a", SOCKS4 = "socks4a", SOCKS5 = "socks5h" }
  -- Only use fallbacks explicitly selected by the PAC.
  local failure = "request_failed"
  for _, route in ipairs(routes) do
    local remaining = math.floor(deadline - hs.timer.secondsSinceEpoch())
    if remaining <= 0 then return nil, "request_timeout" end
    local kind, address = route:match("^(%S+)%s+(%S+)$")
    if route == "DIRECT" then
      address = ""
    elseif schemes[kind] then
      address = schemes[kind] .. "://" .. address
    else
      return nil, "route_unsupported"
    end
    if address ~= "" and proxyExitCredentials[address] == nil then
      local code, saved = awaitProxyExitTask("/usr/bin/security",
          { "find-generic-password", "-s", "Hammerspoon Proxy Exit", "-a", address, "-w" },
          nil, 15, request, false)
      proxyExitCredentials[address] = code == 0 and saved:gsub("\n$", "") or false
      remaining = math.floor(deadline - hs.timer.secondsSinceEpoch())
      if remaining <= 0 then return nil, "request_timeout" end
    end
    local enteredCredentials
    local status, body = curl("https://ipinfo.io/json", address, math.min(12, remaining))
    if body:match("^407 ") and address ~= "" then
      local promptedAt = hs.timer.secondsSinceEpoch()
      proxyExitCredentials[address] = nil
      local username, password = promptProxyExitCredentials(address, request)
      if username == nil or request ~= proxyExitRequest then
        return nil, "proxy_auth_required"
      end
      deadline = deadline + hs.timer.secondsSinceEpoch() - promptedAt
      proxyExitCredentials[address] = username .. ":" .. password
      enteredCredentials = proxyExitCredentials[address]
      remaining = math.floor(deadline - hs.timer.secondsSinceEpoch())
      if remaining <= 0 then return nil, "request_timeout" end
      status, body = curl("https://ipinfo.io/json", address, math.min(12, remaining))
      if status ~= 0 then proxyExitCredentials[address] = nil end
    end
    if status ~= 0 and body:match(" 429$") then
      remaining = math.floor(deadline - hs.timer.secondsSinceEpoch())
      if remaining <= 0 then return nil, "request_timeout" end
      status, body = curl("https://1.1.1.1/cdn-cgi/trace", address, math.min(12, remaining))
      if status == 0 then
        body = hs.json.encode({ ip = body:match("\nip=([^\r\n]+)"),
          country = body:match("\nloc=([^\r\n]+)") })
      end
    end
    if status == 0 then
      local ok, info = pcall(hs.json.decode, body or "")
      if ok and type(info) == "table" and type(info.ip) == "string"
          and info.ip:match("^%d+%.%d+%.%d+%.%d+$") then
        if enteredCredentials then
          local code = awaitProxyExitTask("/usr/bin/security",
              { "add-generic-password", "-U", "-s", "Hammerspoon Proxy Exit",
                "-a", address, "-w", enteredCredentials }, nil, 15, request, false)
          if code ~= 0 then
            hs.alert.show("Proxy connected, but credentials could not be saved to Keychain. Please enter them again after reloading.")
          end
        end
        return info
      end
      failure = "response_invalid"
    elseif body:match("^407 ") then
      failure = "proxy_auth_required"
    elseif status == 28 then
      failure = "request_timeout"
    elseif body:match(" [45]%d%d$") then
      failure = "HTTP " .. body:sub(-3) .. (body:sub(-3) == "429" and ": Too many requests to the exit IP service. Please retry later." or ": The exit IP service returned an HTTP error.")
    end
  end
  return nil, failure
end

local function refreshProxyExit(force)
  if not proxyExitItem then return end
  local now = hs.timer.secondsSinceEpoch()
  if not force and now - proxyExitCheckedAt < 60 then return end
  proxyExitCheckedAt = now
  proxyExitRequest = proxyExitRequest + 1
  if proxyExitAuthCancel then proxyExitAuthCancel() end
  local request = proxyExitRequest
  local item, menu = proxyExitItem, proxyExitMenu
  if proxyExitTimer then proxyExitTimer:stop(); proxyExitTimer = nil end
  if proxyExitTask then
    local task = proxyExitTask
    proxyExitTask = nil
    task:terminate()
  end
  if not getNetworkService() then
    item.title = "No Network Access"
    setProxyExitFailure()
    proxy:setMenu(menu)
    return
  end
  if force then
    item.title = "Loading Server..."
    setProxyExitFailure()
  end
  RunCoroutine(function()
    local info, failure = queryProxyExit(request, now + 45)
    if request ~= proxyExitRequest then return end
    item.title = "Server inaccessible"
    setProxyExitFailure(failure)
    if info then
      local country = type(info.country) == "string" and info.country:upper() or ""
      local flag = ""
      if country:match("^[A-Z][A-Z]$") then
        flag = utf8.char(0x1F1E6 + country:byte(1) - 65,
            0x1F1E6 + country:byte(2) - 65) .. " "
      end
      item.title = "Server  " .. info.ip .. " " .. flag
      setProxyExitFailure()
    end
    proxy:setMenu(menu)
  end)
end

local function registerProxySettingsEntry(menu)
  tinsert(menu, { title = "-" })
  proxyExitItem = { title = "Loading Server...", disabled = true }
  proxyExitMenu = menu
  for i, entry in ipairs(menu) do
    if type(entry.title) == "string" and
        (entry.title:match("^PAC URL%s+") or entry.title:match("^HTTP[S()]*%s+")) then
      tinsert(menu, i, proxyExitItem)
      break
    end
  end
  refreshProxyExit(true)
  tinsert(menu, {
    title = "Show in " .. hs.application.nameForBundleID("com.apple.systempreferences"),
    fn = function()
      local app = OS_VERSION < OS.Ventura
          and hs.application.open("com.apple.systempreferences", 2, true)
          or hs.application.get("com.apple.systempreferences")
      local action = function()
        if OS_VERSION < OS.Ventura then
          hs.osascript.applescript([[
            tell application id "com.apple.systempreferences"
              set current pane to pane "com.apple.preference.network"
              repeat until anchor "Proxies" of current pane exists
                delay 0.1
              end repeat
              reveal anchor "Proxies" of current pane
            end tell
          ]])
        else
          hs.urlevent.openURLWithBundle(
              "x-apple.systempreferences:com.apple.Network-Settings.extension?Proxies",
              "com.apple.systempreferences")
        end
      end

      local win = app and app:focusedWindow()
      if win and win:role() == AX.Sheet then
        hs.application.launchOrFocusByBundleID("com.apple.systempreferences")
        hs.timer.waitUntil(function() return app:isFrontmost() end, function()
          hs.eventtap.keyStroke({"cmd"}, ".")
          hs.timer.waitUntil(function()
            local w = app:focusedWindow()
            return not w or w:role() ~= AX.Sheet
          end, action, 0.1)
        end, 0.05)
      else
        action()
      end
    end
  })
end

-- Build and register proxy menubar according to current system state
local function registerProxyMenuImpl(enabledProxy, mode)
  if enabledProxy == nil then
    enabledProxy, mode = parseProxyInfo(NetworkWatcher:proxies())
  end
  -- A client's TUN mode carries traffic regardless of the system proxy.
  local controller = tunActive and tunController()
  if controller and controller ~= enabledProxy and proxyAppBundleIDs[controller] then
    enabledProxy, mode = controller, proxyClientMode(controller)
  end
  setProxyIcon(enabledProxy)
  local current = enabledProxy ~= "" and mode and enabledProxy .. "/" .. mode
  if current and current ~= hs.settings.get("proxy.lastMode") then
    hs.settings.set("proxy.lastMode", current)
  end
  current = current or hs.settings.get("proxy.lastMode")
  -- Activate the current or last proxy mode with or without TUN mode.
  local function activateCurrent(options)
    return function(mod, item)
      local spec = current and proxyModeSpecs[current]
      if spec == nil then return end
      updateProxyWrapper(setmetatable(options, { __index = spec }),
          current:match("^(.*)/")).fn(mod, item)
    end
  end

  proxyMenu =
  {
    {
      title = "Information",
      fn = function()
        local info = NetworkWatcher
            :contents("State:/Network/Global/Proxies")["State:/Network/Global/Proxies"]
        local enabled, m = parseProxyInfo(info)
        local header
        if enabled ~= "" then
          header = "Enabled: " .. enabled
          if m ~= nil then
            header = header .. " (" .. m .. ")"
          end
        else
          header = "No Proxy Enabled"
        end

        local content = header .. [[


          Details:

          Auto Proxy Discovery: ]] .. (info.ProxyAutoDiscoveryEnable == 1 and "On" or "Off") .. [[ 

          Auto Proxy:
          URL: ]] .. (info.ProxyAutoConfigURLString or "(null)") .. [[ 
          Enabled: ]] .. (info.ProxyAutoConfigEnable == 1 and "Yes" or "No") .. [[ 

          HTTP Proxy:
          Enabled: ]] .. (info.HTTPEnable == 1 and "Yes" or "No") .. [[ 
          Server: ]] .. (info.HTTPProxy or "").. [[ 
          Port: ]] .. (info.HTTPPort or 0) .. [[ 

          HTTPS Proxy:
          Enabled: ]] .. (info.HTTPSEnable == 1 and "Yes" or "No") .. [[ 
          Server: ]] .. (info.HTTPSProxy or "") .. [[ 
          Port: ]] .. (info.HTTPSPort or 0) .. [[ 

          SOCKS Proxy:
          Enabled: ]] .. (info.SOCKSEnable == 1 and "Yes" or "No") .. [[ 
          Server: ]] .. (info.SOCKSProxy or "") .. [[ 
          Port: ]] .. (info.SOCKSPort or 0)
        hs.focus()
        hs.dialog.blockAlert("Proxy Configuration", content)
      end
    },

    { title = "-" },

    updateProxyWrapper({
      title = "Direct",
      fn = function() disable_proxy() end,
      shortcut = '0',
      checked = enabledProxy == "" and not tunActive
    }),
  }

  local systemProxyItem = {
    title = "System Proxy",
    fn = activateCurrent({ noTUN = true }),
    shortcut = 's',
    checked = enabledProxy ~= "" and not tunActive,
  }
  tinsert(proxyMenu, systemProxyItem)

  local tunItem
  -- TUN mode switched on in a client itself can also be switched off here.
  if controller or tunOwner then
    tunItem = updateProxyWrapper({
      title = "TUN Mode",
      -- Switched off as the TUN mode left behind when activating no proxy.
      fn = function() end,
      tun = false,
    })
  elseif enabledProxy ~= "" then
    tunItem = updateProxyWrapper({
      title = "TUN Mode",
      fn = function() return enableTUN(enabledProxy) end,
      tun = true,
    }, enabledProxy)
    -- TUN mode started elsewhere cannot be controlled here.
    tunItem.disabled = tunActive or tunOutbound(enabledProxy) == nil
        and NetworkWatcher:proxies().ProxyAutoConfigEnable ~= 1
  else
    tunItem = { title = "TUN Mode", fn = activateCurrent({ withTUN = true }) }
    tunItem.disabled = tunActive
  end
  tunItem.shortcut = 't'
  -- Marked only once detection confirms TUN mode is running.
  tunItem.checked = tunActive
  tinsert(proxyMenu, tunItem)
  for _, info in ipairs(tunActive and tunInfo or {}) do
    tinsert(proxyMenu, {
      title = strfmt("    %s  %s", info.interface, info.address),
      disabled = true
    })
  end

  local proxyMenuIdx = 1
  local otherProxies = {}
  for name, _ in pairs(ProxyConfigs) do
    if tfind(proxyMenuItemCandidates,
          function(item)
            return item.appname == name
          end) == nil then
      if name == "System" then
        proxyMenuIdx = registerProxyMenuEntry('System',
            enabledProxy == "System", mode, proxyMenuIdx)
      else
        tinsert(otherProxies, name)
      end
    end
  end

  for _, candidate in ipairs(proxyMenuItemCandidates) do
    local appid = proxyAppBundleIDs[candidate.appname]
    if ProxyConfigs[candidate.appname] ~= nil and installed(appid) then
      tinsert(proxyMenu, { title = "-" })
      tinsert(proxyMenu, {
        title = styledTitle(candidate.appname),
        fn = function()
          local actionFunc = function()
            clickRightMenuBarItem(appid)
          end
          if find(appid) == nil then
            local previous = tfind(proxyMenu, function(entry)
              return entry.checked and entry.fn
                  and entry.title ~= "System Proxy" and entry.title ~= "TUN Mode"
            end)
            local service = getNetworkService()
            local originalProxy, originalMode = parseProxyInfo(NetworkWatcher:proxies())
            local lastProxy, lastMode = originalProxy, originalMode
            local changedAt
            local deadline = hs.timer.secondsSinceEpoch() + 10
            if proxyLaunchTimer then proxyLaunchTimer:stop() end
            hs.application.launchOrFocusByBundleID(appid)
            proxyLaunchTimer = hs.timer.waitUntil(function()
              local currentProxy, currentMode = parseProxyInfo(NetworkWatcher:proxies())
              local now = hs.timer.secondsSinceEpoch()
              if currentProxy ~= lastProxy or currentMode ~= lastMode then
                lastProxy, lastMode, changedAt = currentProxy, currentMode, now
              end
              return changedAt ~= nil and now - changedAt >= 0.5 or now >= deadline
            end, function()
              proxyLaunchTimer = nil
              if previous and service == getNetworkService()
                  and (lastProxy ~= originalProxy or lastMode ~= originalMode) then
                previous.fn({})
              end
            end, 0.1)
            hs.timer.waitUntil(
              function() return find(appid) ~= nil end,
              actionFunc)
          else
            actionFunc()
          end
        end,
        shortcut = candidate.shortcut
      })
      if candidate.appname == enabledProxy and mode ~= nil then
        if mode == "PAC" and
            ProxyConfigs[candidate.appname]["PAC"] ~= nil then
          local PACFile = ProxyConfigs[candidate.appname]["PAC"]
          tinsert(proxyMenu, {
            title = "PAC URL  " .. PACFile,
            disabled = true,
          })
        elseif ProxyConfigs[candidate.appname]["global"] ~= nil then
          local addr = ProxyConfigs[candidate.appname][mode:lower()]
              or ProxyConfigs[candidate.appname].global
          registerHTTPProxyEntries(proxyMenu, addr)
          if addr and addr[5] and addr[6] then
            tinsert(proxyMenu, { title = "SOCKS5  " .. addr[5] .. ":" .. addr[6], disabled = true })
          end
        end
      end

      for _, menuItem in ipairs(candidate.items) do
        menuItem.shortcut = proxyMenuShortcut(proxyMenuIdx)
        local checked = (candidate.appname == enabledProxy)
            and mode and menuItem.title:match(mode) ~= nil
        menuItem.checked = checked
        tinsert(proxyMenu, updateProxyWrapper(menuItem, candidate.appname))
        proxyMenuIdx = proxyMenuIdx + 1
      end
    end
  end

  for _, name in ipairs(otherProxies) do
    proxyMenuIdx = registerProxyMenuEntry(
        name, enabledProxy == name,
        mode, proxyMenuIdx)
  end

  -- Proxy modes are registered while their items are built above.
  local hasCurrent = current ~= nil and proxyModeSpecs[current] ~= nil
  systemProxyItem.disabled = not hasCurrent
  if enabledProxy == "" and not hasCurrent then tunItem.disabled = true end

  registerProxySettingsEntry(proxyMenu)
  proxy:setMenu(proxyMenu)
end

-- Register proxy menubar with retry logic on network availability

registerProxyMenu = function(retry, enabledProxy, mode)
  if not getNetworkService() then
    setProxyIcon("")
    local menu = {{
      title = "No Network Access",
      disabled = true
    }}
    registerProxySettingsEntry(menu)
    proxy:setMenu(menu)
    if not retry then
      return false
    else
      hs.timer.waitUntil(getNetworkService,
        function() registerProxyMenu(false) end,
        3
      )
      return false
    end
  elseif getNetworkService() == 'iPhone USB' then
    proxyExitRequest = proxyExitRequest + 1
    proxyExitItem = nil
    setProxyIcon("")
    local menu = {{
      title = "Proxy Configured on iPhone",
      disabled = true
    }}
    proxy:setMenu(menu)
    return true
  else
    registerProxyMenuImpl(enabledProxy, mode)
    return true
  end
end

local proxySettings
if exists("config/misc.json") then
  proxySettings = hs.json.read("config/misc.json").proxy
end

-- Network watcher callback to re-register proxy menu on network changes
local lastIpv4State
local function registerProxyMenuWrapper(storeObj, changedKeys)
  NetworkMonitorKeys = tifilter(NetworkMonitorKeys, function(key)
    return key:match("Setup:/Network/Service/(.-)/Proxies") == nil
  end)
  local Ipv4State = NetworkWatcher
      :contents("State:/Network/Global/IPv4")
      ["State:/Network/Global/IPv4"]
  local enabledProxy, enabledMode
  if Ipv4State ~= nil then
    local curNetID = Ipv4State["PrimaryService"]
    tinsert(NetworkMonitorKeys, "Setup:/Network/Service/" .. curNetID .. "/Proxies")
    -- Setting the system proxy is pointless while TUN mode is on.
    if lastIpv4State == nil and proxySettings ~= nil then
      updateTUNState(hs.execute(TUN_SHELL_CMD))
    end
    if lastIpv4State == nil and proxySettings ~= nil and not tunActive then
      for _, cfg in ipairs(proxySettings) do
        if cfg.condition == nil or executeCondition(cfg.condition) then
          for _, candidate in ipairs(cfg.candidates or {}) do
            local name, mode = candidate.name, candidate.mode
            if ProxyConfigs[name] ~= nil
                and (candidate.condition == nil
                    or executeCondition(candidate.condition)) then
              local config, loc
              if ProxyConfigs[name].condition ~= nil then
                if ProxyConfigs[name].locations then
                  local locations = ProxyConfigs[name].locations
                  local rc = executeCondition(ProxyConfigs[name].condition, true)
                  if rc >= 0 and #locations > rc then loc = locations[rc + 1] end
                  if loc then
                    config = ProxyConfigs[name][loc]
                  end
                elseif executeCondition(ProxyConfigs[name].condition) then
                  config = ProxyConfigs[name]
                end
              else
                config = ProxyConfigs[name]
              end
              if config ~= nil then
                enabledProxy = name
                if mode == "global" then
                  enabledMode = "Global"
                elseif mode == "pac" then
                  enabledMode = "PAC"
                end
                local curProxy, curMode = parseProxyInfo(NetworkWatcher:proxies())
                if curProxy == enabledProxy and curMode == enabledMode then
                  goto L_PROXY_SET
                end
                local actFunc = get(proxyActivateFuncs, name, mode)
                if actFunc ~= nil then
                  actFunc()
                elseif mode == "global" then
                  enable_proxy_global(name, loc)
                elseif mode == "pac" then
                  enable_proxy_PAC(name, loc)
                end
                goto L_PROXY_SET
              end
            end
          end
        end
      end
      disable_proxy()
    end
  end
  ::L_PROXY_SET::
  NetworkWatcher:monitorKeys(NetworkMonitorKeys)
  checkTUNState(function(changed)
    if changed then registerProxyMenu(true) end
  end)
  registerProxyMenu(true, enabledProxy, enabledMode)
  lastIpv4State = Ipv4State
end
registerProxyMenuWrapper()


local menubarHK = KeybindingConfigs.hotkeys.global or {}

local proxies = localizedSystemString({
  { "Proxies", "/System/Library/SystemProfiler/SPNetworkReporter.spreporter",
    "Localizable", literal = true },
  { "proxies", "/System/Library/ExtensionKit/Extensions/Network.appex", "Localizable" },
})
local proxyHotkey = bindHotkeySpec(menubarHK["showProxyMenu"],
    rememberEnglishMessage(proxies and localizedShowHide(true, proxies), "Show Proxy Menu"),
function()
  -- Items hidden by a menu bar manager are revealed by popupRightMenuBarItem.
  popupRightMenuBarItem(proxy)
end)
if proxyHotkey then
  proxyHotkey.kind = HK.MENUBAR
  proxyHotkey.icon = require("hotkey_icons")({msg = "Show Proxy Menu"})
end

for appname, appid in pairs(proxyAppBundleIDs) do
  ExecOnSilentLaunch(appid, function()
    ExecOnSilentQuit(appid, function()
      if getNetworkService() ~= nil then
        local enabledProxy = parseProxyInfo(NetworkWatcher:proxies(), false)
        if enabledProxy == appname then
          disable_proxy()
        end
      end
      if tunOwner == appname then disableTUN() end
    end)
  end)
end

local function SystemProxy_applicationInstalledCallback(files, flagTables)
  for i = 1, #files do
    if files[i]:match("V2RayX")
        or files[i]:match("V2rayU")
        or files[i]:match("v2rayN")
        or files[i]:match("Clash Verge")
        or files[i]:match("MonoProxyMac") then
      registerProxyMenu(true)
    end
  end
end

registerApplicationInstalledCallback(SystemProxy_applicationInstalledCallback)

local function SystemProxy_networkChangedCallback(storeObj, changedKeys)
  registerProxyMenuWrapper(storeObj, changedKeys)
end

registerNetworkChangedCallback(SystemProxy_networkChangedCallback)


-- utun interfaces do not create SCDynamicStore keys, so network callbacks
-- cannot detect TUN changes. Poll instead, but skip during startup.
ExecContinuously(function()
  if FLAGS["LOADING"] then return end
  checkTUNState(function(changed)
    if changed then registerProxyMenu(true) end
  end)
  refreshProxyIconTheme(false)
  refreshProxyExit(false)
end)
