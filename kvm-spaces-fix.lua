-- kvm-spaces-fix — make macOS desktop (Spaces) shortcuts work when the Mac is
-- controlled through a software KVM (Dell DDPM Network KVM and similar).
--
-- The problem
--   Software KVMs type on the controlled Mac by injecting key events. Apps accept
--   them, but macOS ignores them for its own Spaces shortcuts (⌃← ⌃→ ⌃↑ ⌃↓ ⌃1…⌃9).
--   A real Mac keyboard sends ⌃→ with the flags 0xA40101 (Control + fn + numeric
--   pad + device bits). Dell DDPM sends 0x20040000 (Control + the "synthetic event"
--   bit, no fn). Rewriting the shortcut in System Settings does not help.
--
-- The fix
--   When such a press comes from a known KVM app, drop it and post the same key
--   again the way a real keyboard does. macOS then switches Spaces itself, with its
--   normal animation. Every other key, and this Mac's own keyboard, is left alone.
--
-- Usage (in ~/.hammerspoon/init.lua):
--   kvmSpacesFix = require("kvm-spaces-fix")      -- keep it in a global
--   kvmSpacesFix.diagnose(30)                      -- optional: log raw key flags for 30 s
--
-- Log: ~/Library/Logs/kvm-spaces-fix.log

local M = {}
M.version = "1.0.0"

------------------------------------------------------------------------------
-- Settings. Edit here, or change kvmSpacesFix.config.* in init.lua and call kvmSpacesFix.start()
------------------------------------------------------------------------------
M.config = {
  -- A key press is handled when the app that injected it matches one of these
  -- (bundle id exact, or a case-insensitive part of the app's path).
  bundleIDs = { "Qisda.DDPM" },                    -- Dell Display and Peripheral Manager
  pathKeywords = { "ddpm", "qisda", "deskflow", "synergy", "barrier", "input-leap",
                   "inputleap", "sharemouse", "rustdesk", "sunshine", "teamviewer" },
  fixArrows = true,       -- ⌃← ⌃→ (switch desktop), ⌃↑ (Mission Control), ⌃↓ (App Exposé)
  fixNumbers = true,      -- ⌃1 … ⌃9 (go to desktop N; turn them on in System Settings first)
  logPath = os.getenv("HOME") .. "/Library/Logs/kvm-spaces-fix.log",
}

------------------------------------------------------------------------------
-- Log
------------------------------------------------------------------------------
local function log(msg)
  local path = M.config.logPath
  local attr = hs.fs.attributes(path)
  if attr and attr.size > 512 * 1024 then os.rename(path, path .. ".old") end
  local f = io.open(path, "a")
  if f then f:write(os.date("%Y-%m-%d %H:%M:%S  ") .. msg .. "\n"); f:close() end
end
M.log = log

------------------------------------------------------------------------------
-- Who injected this key press? A real keyboard has source pid 0.
------------------------------------------------------------------------------
local SOURCE_PID = hs.eventtap.event.properties.eventSourceUnixProcessID
local MY_PID = hs.processInfo.processID
local verdict = {}   -- pid -> true / false

local function fromKVM(ev)
  local pid = ev:getProperty(SOURCE_PID)
  if not pid or pid == 0 or pid == MY_PID then return false end
  if verdict[pid] ~= nil then return verdict[pid] end
  local app = hs.application.applicationForPID(pid)
  local bundle = (app and app:bundleID()) or ""
  local path = ((app and app:path()) or ""):lower()
  local yes = false
  for _, id in ipairs(M.config.bundleIDs) do if bundle == id then yes = true end end
  for _, word in ipairs(M.config.pathKeywords) do
    if path:find(word, 1, true) then yes = true end
  end
  verdict[pid] = yes
  log(string.format("injected keys from pid %d (%s) -> %s", pid,
    bundle ~= "" and bundle or (path ~= "" and path or "unknown app"),
    yes and "KVM, will fix" or "not a known KVM, ignored"))
  return yes
end

------------------------------------------------------------------------------
-- Keys we repair: keycode -> { key name, modifiers a real keyboard sends }
------------------------------------------------------------------------------
local K = hs.keycodes.map
local FIX = {}
local function buildFixTable()
  FIX = {}
  if M.config.fixArrows then
    for _, name in ipairs({ "left", "right", "up", "down" }) do
      FIX[K[name]] = { name, { "ctrl", "fn" } }
    end
  end
  if M.config.fixNumbers then
    for n = 1, 9 do FIX[K[tostring(n)]] = { tostring(n), { "ctrl" } } end
  end
end

local T = hs.eventtap.event.types
local held = {}   -- keycodes whose keyDown we replaced, so their keyUp is replaced too

local function onKey(ev)
  local code = ev:getKeyCode()
  local fix = FIX[code]
  if not fix then return false end

  if ev:getType() == T.keyDown then
    local f = ev:getFlags()
    if not (f.ctrl and not f.cmd and not f.alt and not f.shift) then return false end
    if not fromKVM(ev) then return false end
    held[code] = true
    hs.eventtap.event.newKeyEvent(fix[2], fix[1], true):post()
    return true
  end

  if not held[code] then return false end   -- keyUp of a key we did not touch
  held[code] = nil
  hs.eventtap.event.newKeyEvent(fix[2], fix[1], false):post()
  return true
end

------------------------------------------------------------------------------
-- Diagnose: log every key press with its raw flags and source, for N seconds.
-- Use it to check whether your KVM has this problem (see README).
------------------------------------------------------------------------------
function M.diagnose(seconds)
  seconds = seconds or 30
  if M.diagTap then M.diagTap:stop() end
  M.diagTap = hs.eventtap.new({ T.keyDown }, function(ev)
    local pid = ev:getProperty(SOURCE_PID) or -1
    local app = pid > 0 and hs.application.applicationForPID(pid) or nil
    local line = string.format("diagnose: key=%s keycode=%d flags=0x%X source=%s",
      hs.keycodes.map[ev:getKeyCode()] or "?", ev:getKeyCode(), ev:rawFlags(),
      pid == 0 and "real keyboard" or string.format("pid %d %s", pid, app and (app:bundleID() or app:name()) or ""))
    print(line); log(line)
    return false
  end):start()
  hs.timer.doAfter(seconds, function()
    if M.diagTap then M.diagTap:stop(); M.diagTap = nil end
    log("diagnose: finished")
    print("diagnose: finished, see " .. M.config.logPath)
  end)
  log(string.format("diagnose: logging every key press for %d s", seconds))
  return "diagnose running for " .. seconds .. " s — press ⌃→ on the KVM keyboard and on this Mac's keyboard"
end

------------------------------------------------------------------------------
-- Start / stop
------------------------------------------------------------------------------
M.tap = hs.eventtap.new({ T.keyDown, T.keyUp }, onKey)

function M.start()
  buildFixTable()
  if not hs.accessibilityState() then
    log("WARNING: Hammerspoon has no Accessibility permission. Turn it on in " ..
      "System Settings → Privacy & Security → Accessibility, then Reload Config.")
  end
  M.tap:start()
  M.watchdog:start()
  log(string.format("kvm-spaces-fix %s started (Hammerspoon %s, %s)", M.version,
    hs.processInfo.version, hs.host.operatingSystemVersionString()))
end

function M.stop()
  M.watchdog:stop()
  M.tap:stop()
  log("kvm-spaces-fix stopped")
end

-- macOS switches an event tap off after sleep or when it was slow: switch it back on.
M.watchdog = hs.timer.new(2, function()
  if not M.tap:isEnabled() then M.tap:start(); log("event tap was off, switched it back on") end
end)

-- The KVM app may restart with a new pid after sleep.
M.wake = hs.caffeinate.watcher.new(function(event)
  if event == hs.caffeinate.watcher.systemDidWake then verdict = {} end
end):start()

M.start()
return M
