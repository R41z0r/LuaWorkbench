local addonName, addon = ...
if type(_G.C_ScriptErrors and _G.C_ScriptErrors.Add) ~= 'function'
 or type(_G.issecretvalue) ~= 'function'
 or not (_G.Enum and _G.Enum.ScriptErrorType)
 or not (_G.C_EventUtils and _G.C_EventUtils.IsEventValid and _G.C_EventUtils.IsEventValid('SCRIPT_ERROR')) then return end

local types = _G.Enum.ScriptErrorType
local labels = {}
for _, name in ipairs({ 'Lua', 'Xml', 'Toc', 'Runtime' }) do
 if type(types[name]) ~= 'number' then return end
 labels[types[name]] = name:upper()
end

-- Keep the same read interface as the external source. Session zero is local
-- to this UI load. Capture never replaces the error handler or emits errors.
local native = { version = 1, failures = 0, callbackFailures = 0 }
addon.NativeErrors = native
local frame = CreateFrame('Frame')
local entries, byMessage, byID, bytes, overflow, latest
local maxEntries, maxBytes, maxSessions = 500, 2 * 1024 * 1024, 10
local subscribers, db, busy = {}, nil, false
local closing, snapshot, receiver
local started = _G.time()

function native:Clear()
 entries, byMessage, byID, bytes, overflow, latest = {}, {}, {}, 0, nil, nil
end
native:Clear()

function native:GetDB() return entries end
function native:GetLatestErrorID() return latest and tostring(latest) end
function native:GetSessionId() return 0 end
function native:GetErrorByID(id) return byID[id] end
function native:IsReady() return self.enabled == true end
function native:GetConfig() return db.mode, db.saveSessions == true, db.configRevision or 0, db.saveRevision or 0 end

function native:Subscribe(id, callback)
 subscribers[id] = callback
end

local function notify(errorID)
 for _, callback in pairs(subscribers) do
  if not pcall(callback, errorID) then native.callbackFailures = native.callbackFailures + 1 end
 end
end

local function readable(value)
 if _G.issecretvalue(value) then return '<secret>' end
 if type(value) == 'string' and value ~= '' then return value end
end

local function insert(message, stack, locals, now)
 local entry = { message = message, stack = stack, locals = locals, session = 0, counter = 0, firstTime = now }
 entries[#entries + 1] = entry
 byID[tostring(entry)] = entry
 return entry
end

local function capture(kind, text, trace, variables)
 local now = _G.time()
 local label = not _G.issecretvalue(kind) and labels[kind] or '<secret>'
 local message = label .. ': ' .. (readable(text) or '')
 local stack, locals = readable(trace), readable(variables)
 local stacks = byMessage[message]
 local entry = stacks and stacks[stack or '']
 if not entry then
  local size = #message + #(stack or '') + #(locals or '')
  if #entries >= maxEntries or bytes + size > maxBytes then
   overflow = overflow or insert(addon.L and addon.L.overflow or '…', nil, nil, now)
   entry = overflow
  else
   entry = insert(message, stack, locals, now)
   if label ~= '<secret>' then entry.errorType = label end
   bytes = bytes + size
   stacks = stacks or {}
   byMessage[message] = stacks
   stacks[stack or ''] = entry
  end
 end
 entry.counter, entry.time = entry.counter + 1, now
 latest = entry
 if not closing then notify(tostring(entry)) end
end

local function refresh(changed)
 local loaded = _G.C_AddOns and _G.C_AddOns.IsAddOnLoaded or _G.IsAddOnLoaded
 local active = not native.failed and (db.mode == 'on' or (db.mode == 'auto' and not (loaded and loaded('BugSack'))))
 if native.enabled ~= active then
  if active then frame:RegisterEvent('SCRIPT_ERROR') else frame:UnregisterEvent('SCRIPT_ERROR') end
  native.enabled, changed = active, true
 end
 if changed then notify(nil) end
end

function native:Configure(mode, saveSessions, revision, saveRevision)
 if mode ~= 'auto' and mode ~= 'on' and mode ~= 'off' then return false end
 local changed = db.mode ~= mode or db.saveSessions ~= (saveSessions == true)
 if db.mode ~= mode then
  self.failed = nil
  db.configRevision = revision or math.max(_G.time(), (db.configRevision or 0) + 1)
 elseif revision then db.configRevision = revision end
 if db.saveSessions ~= (saveSessions == true) then
  db.saveRevision = saveRevision or revision or math.max(_G.time(), (db.saveRevision or 0) + 1)
 elseif saveRevision then db.saveRevision = saveRevision end
 db.mode, db.saveSessions = mode, saveSessions == true
 refresh(changed)
 return true
end

-- Independent revisions prevent a history toggle from undoing a later
-- opt-out on a client where only the collector was loaded (and vice versa).
function native:Merge(mode, save, revision, saveRevision)
 local current, keep, currentRev, keepRev = self:GetConfig()
 revision, saveRevision = tonumber(revision) or 0, tonumber(saveRevision) or 0
 if current and (mode == nil or currentRev > revision or (currentRev == revision and mode ~= 'off')) then
  mode, revision = current, currentRev
 end
 -- A damaged mode does not invalidate a readable history preference.
 if db.saveSessions ~= nil and (save == nil or keepRev > saveRevision or (keepRev == saveRevision and save ~= false)) then
  save, saveRevision = keep, keepRev
 end
 -- Keep an independent storage decision while waiting for a capture mode.
 if mode == nil then
  if type(save) == 'boolean' then db.saveSessions, db.saveRevision = save, saveRevision end
  return
 end
 if mode == 'off' and current ~= 'off' then self:Clear() end
 self:Configure(mode, save, revision, saveRevision)
end

-- The display registers only after startup. For a failed or missing display
-- we keep the session here until a later, acknowledged import.
function native:SetArchiveReceiver(callback)
 receiver = callback
end

local function accepted(callback, session, current)
 if not callback then return false end
 local ok, result = pcall(callback, session, current)
 if not ok then native.callbackFailures = native.callbackFailures + 1 end
 return ok and result == true
end

function native:ImportSessions(callback)
 local sessions = db.sessions or {}
 for index = #sessions, 1, -1 do
  if accepted(callback, sessions[index]) then table.remove(sessions, index) end
 end
end

local function archive()
 if not latest or native.temporary or db.saveSessions ~= true or db.mode == 'off' then return end
 if db.mode == 'auto' and not native.enabled and not native.failed then return end
 -- Further SCRIPT_ERROR events can arrive during other logout handlers.
 -- Both possible owners retain this exact session table. Keep its newest
 -- report first without publishing another session or invoking the UI.
 if snapshot then
  local reports = snapshot.entries
  if reports[1] == latest then return end
  for i = 2, #reports do
   if reports[i] == latest then table.remove(reports, i); break end
  end
  table.insert(reports, 1, latest)
  return
 end
 local version, build = _G.GetBuildInfo()
 local reversed = { latest }
 for i = #entries, 1, -1 do
  if entries[i] ~= latest then reversed[#reversed + 1] = entries[i] end
 end
 db.serial = (db.serial or 0) + 1
 snapshot = {
  id = 'capture-' .. started .. '-' .. db.serial, started = started, version = version, build = build, entries = reversed,
 }
 if accepted(receiver, snapshot, true) then return end
 db.sessions = db.sessions or {}
 table.insert(db.sessions, 1, snapshot)
 while #db.sessions > maxSessions do table.remove(db.sessions) end
end

-- With LoadSavedVariablesFirst, an existing decision is available before
-- the next file. For an unknown installation wait for migration or /lwerrors.
local function dense(list, maximum)
 if type(list) ~= 'table' or #list > maximum then return false end
 local count = 0
 for key in pairs(list) do
  if type(key) ~= 'number' or key < 1 or key > #list or key % 1 ~= 0 then return false end
  count = count + 1
 end
 return count == #list
end

local function validHistory(sessions)
 if sessions == nil then return true end
 if not dense(sessions, maxSessions) then return false end
 for _, session in ipairs(sessions) do
  if type(session) ~= 'table' or type(session.id) ~= 'string' or type(session.started) ~= 'number'
   or type(session.version) ~= 'string' or not dense(session.entries, maxEntries + 1) then return false end
  for _, entry in ipairs(session.entries) do
   if type(entry) ~= 'table' or type(entry.message) ~= 'string' or type(entry.counter) ~= 'number'
    or (entry.firstTime ~= nil and type(entry.firstTime) ~= 'number')
    or (entry.time ~= nil and type(entry.time) ~= 'number')
    or (entry.stack ~= nil and type(entry.stack) ~= 'string')
    or (entry.locals ~= nil and type(entry.locals) ~= 'string') then return false end
  end
 end
 return true
end

local function initialize()
 db = _G.LuaWorkbenchCaptureDB
 if db == nil then
  db = {}
  _G.LuaWorkbenchCaptureDB = db
 elseif type(db) ~= 'table' or not validHistory(db.sessions)
  or (db.serial ~= nil and type(db.serial) ~= 'number')
  or (db.saveRevision ~= nil and type(db.saveRevision) ~= 'number')
  or (db.configRevision ~= nil and type(db.configRevision) ~= 'number')
  or (db.saveSessions ~= nil and type(db.saveSessions) ~= 'boolean')
  or (db.mode ~= nil and db.mode ~= 'auto' and db.mode ~= 'on' and db.mode ~= 'off') then
  -- Keep the original value untouched. Honor any readable decision even
  -- when the archive is corrupt, but never persist this temporary session.
  local old = type(db) == 'table' and db or {}
  db, native.temporary = {}, true
  if old.mode == 'auto' or old.mode == 'off' or old.mode == 'on' then
   db.mode = old.mode
   if type(old.configRevision) == 'number' then db.configRevision = old.configRevision end
  end
  -- The write barrier is temporary. Never synchronize it as an opt-out.
  if type(old.saveSessions) == 'boolean' then
   db.saveSessions = old.saveSessions
   if type(old.saveRevision) == 'number' then db.saveRevision = old.saveRevision end
  end
  native.failures = native.failures + 1
 end
 refresh()
 _G.LuaWorkbenchCapture = native
 -- Other addons' ADDON_LOADED handlers may have run before ours.
 local listeners = _G.LuaWorkbenchReadyV1
 if listeners then
  for _, listener in pairs(listeners) do
   if not pcall(listener, 'capture') then native.callbackFailures = native.callbackFailures + 1 end
  end
 end
end

frame:SetScript('OnEvent', function(_, event, ...)
 if event == 'ADDON_LOADED' then
  if (...) == addonName and not db then initialize()
  elseif (...) == 'BugSack' and db then refresh() end
 elseif event == 'PLAYER_LOGOUT' then
  closing = true
  if not pcall(archive) then native.failures = native.failures + 1 end
 elseif event == 'SCRIPT_ERROR' and native.enabled and not busy then
  busy = true
  local ok = pcall(capture, ...)
  if ok and closing and not pcall(archive) then native.failures = native.failures + 1 end
  if not ok then
   native.failures = native.failures + 1
   native.enabled, native.failed = false, true
   frame:UnregisterEvent('SCRIPT_ERROR')
   notify(nil)
   local warning, L = _G.UIErrorsFrame, addon.L
   if warning and L then
    local status = L.status:format(L.inactive, #entries, native.failures, native.callbackFailures)
    pcall(warning.AddMessage, warning, status .. '  /lwerrors latest', 1, 0.3, 0.3)
   end
  end
  busy = false
 end
end)
frame:RegisterEvent('ADDON_LOADED')
frame:RegisterEvent('PLAYER_LOGOUT')
if _G.LuaWorkbenchCaptureDB ~= nil then initialize() end

-- Raw output is local to chat. Escape markup and limit pasted data.
local function output(value)
 if type(value) ~= 'string' then return end
 local text = value:sub(1, 2000):gsub('|', '||')
 if addon.ReportText then text = addon.ReportText(text) end
 print(text .. (#value > 2000 and '…' or ''))
end

_G.SLASH_LUAWORKBENCHCAPTURE1 = '/lwerrors'
SlashCmdList.LUAWORKBENCHCAPTURE = function(input)
 local command = input:lower():match('^%s*(%S*)')
 local L = addon.L
 if command == 'on' or command == 'off' or command == 'auto' then
  native:Configure(command, db.saveSessions == true, nil, db.saveRevision or 0)
 elseif command == 'save' then
  local value = input:lower():match('^%s*save%s+(%S+)%s*$')
  if db.mode and (value == 'on' or value == 'off') then native:Configure(db.mode, value == 'on') end
 end
 if command == 'latest' or command == 'list' then
  local previous = db.sessions and db.sessions[1]
  local reports = type(previous) == 'table' and previous.entries
  if latest then reports = entries end
  if type(reports) ~= 'table' or #reports == 0 then print(L.empty); return end
  if not latest then print(L.previous) end
  if command == 'latest' then
   local entry = latest or reports[1]
   output(entry.message); output(entry.stack); output(entry.locals)
  else
   for i = 1, math.min(10, #reports) do
    local entry = reports[latest and #reports - i + 1 or i]
    output(('×%d  %s'):format(entry.counter, entry.message:sub(1, 200)))
   end
  end
 else
  local state = not db.mode and L.pending or (native:IsReady() and L.active or L.inactive)
  print(L.status:format(state, #entries, native.failures, native.callbackFailures))
  if native.temporary then print(L.temporary) end
  print('/lwerrors on / off / auto / latest / list / status')
  print('/lwerrors save on / off  (' .. (db.mode and db.saveSessions == true and L.active or L.inactive) .. ')')
 end
end
