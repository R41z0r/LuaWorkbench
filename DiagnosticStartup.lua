local name, addon = ...
local W, D, L = addon.Workspace, addon.Diagnostics, addon.L
local api = { version = 1 }
local optionKeys = {
 addonErrorMode = true, addonErrorPopup = true, addonErrorSound = true,
 saveErrorSessions = true, blockMonitor = true,
}

local function dense(list)
 if type(list) ~= 'table' then return false end
 local count = 0
 for key in pairs(list) do
  if type(key) ~= 'number' or key < 1 or key > #list or key % 1 ~= 0 then return false end
  count = count + 1
 end
 return count == #list
end

local function timestamp(value)
 return type(value) == 'number' and value >= 0 and value <= 253402300799 and value % 1 == 0
end

local function validSession(session)
 if type(session) ~= 'table' or not timestamp(session.started) or type(session.version) ~= 'string'
  or not dense(session.entries) then return false end
 for _, entry in ipairs(session.entries) do
  if type(entry) ~= 'table' or type(entry.message) ~= 'string' then return false end
  if entry.time ~= nil and not timestamp(entry.time) then return false end
  if entry.firstTime ~= nil and not timestamp(entry.firstTime) then return false end
  for _, key in ipairs({ 'counter', 'total', 'session' }) do
   if entry[key] ~= nil and type(entry[key]) ~= 'number' then return false end
  end
  if (entry.stack and type(entry.stack) ~= 'string') or (entry.locals and type(entry.locals) ~= 'string') then return false end
 end
 return true
end

local function remember()
 local db = W.db
 if addon.Remember and not W.temporary and db.options.addonErrorMode then
  pcall(addon.Remember, db.options.addonErrorMode, db.options.saveErrorSessions == true, db.configRevision or 0, db.saveRevision or 0)
 end
end

-- A reset serial and a repeated timestamp can produce the same capture ID.
-- Replays may still carry the original ID after an earlier collision.
local function replay(session, old)
 local id = session.id
 if type(id) ~= 'string' or type(old.id) ~= 'string' then return false end
 if old.id:sub(1, #id) ~= id or old.id:find('[^+]', #id + 1) then return false end
 if session.started ~= old.started or session.version ~= old.version or session.build ~= old.build
  or #session.entries ~= #old.entries then return false end
 for i, entry in ipairs(session.entries) do
  local prior = old.entries[i]
  for key, value in pairs(entry) do if prior[key] ~= value then return false end end
  for key in pairs(prior) do if entry[key] == nil then return false end end
 end
 return true
end

-- Keep the ten most recent sessions across both providers. Acknowledge only
-- after insertion into a persistent destination, never into a recovery DB.
local function import(session, current)
 if W.temporary or not validSession(session) then return false end
 local history = W.db.addonErrorHistory or {}
 local index, ids = 1, {}
 for _, old in ipairs(history) do
  -- The session ending now is always new, even after a clock rollback.
  if session == old or (not current and replay(session, old)) then return true end
  if type(old.id) == 'string' then ids[old.id] = true end
  if not current and old.started > session.started then index = index + 1 end
 end
 while ids[session.id] do session.id = session.id .. '+' end
 table.insert(history, index, session)
 while #history > 10 do table.remove(history) end
 W.db.addonErrorHistory = history
 return true
end

function addon.SyncCapture()
 local db = W.db
 local mode, save, revision, saveRevision = addon.NativeErrors:GetConfig()
 if mode then
  -- The user can set storage in Diagnostics before enabling Capture.
  if not W.temporary and (tonumber(db.saveRevision) or 0) > saveRevision then
   saveRevision, save = db.saveRevision, db.options.saveErrorSessions
   addon.NativeErrors:Configure(mode, save, revision, saveRevision)
  end
  db.options.addonErrorMode, db.options.saveErrorSessions = mode, save
  db.configRevision, db.saveRevision = revision, saveRevision
  remember()
 end
end

local function connectCapture()
 local capture = _G.LuaWorkbenchCapture
 if not capture or capture.version ~= 1 then return end
 addon.NativeErrors = capture
 local db = W.db
 if W.temporary then
  local mode, save, revision, saveRevision = capture:GetConfig()
  if W.offRevision then mode, revision = 'off', W.offRevision end
  if W.noArchiveRevision then save, saveRevision = false, W.noArchiveRevision end
  if W.offRevision or W.noArchiveRevision then
   capture:Merge(mode, save, revision, saveRevision)
  end
  -- A temporary display must not send its defaults back to the collector
  -- when the user changes only one of the two settings.
  addon.SyncCapture()
  return
 end
 if capture:GetConfig() or db.options.addonErrorMode or db.options.saveErrorSessions ~= nil then
  capture:Merge(db.options.addonErrorMode, db.options.saveErrorSessions, db.configRevision, db.saveRevision)
  addon.SyncCapture()
 end
end

function api:IsReady()
 return self.ready and not D.failed
end

local function receive(session, current)
 if not api:IsReady() or W.temporary or W.db ~= _G.LuaWorkbenchDiagnosticsDB then return false end
 return import(session, current)
end

-- Configuration is needed before building the viewer. Archive ownership
-- changes only after successful startup, including late source changes.
local function acceptArchives()
 local capture = addon.NativeErrors
 if not capture or W.temporary or not api:IsReady() then return end
 capture:ImportSessions(receive)
 if capture.SetArchiveReceiver then capture:SetArchiveReceiver(receive) end
end

function api:GetOption(key)
 if key == 'saveErrorSessions' then return W.db.options[key] == true end
 if key == 'addonErrorMode' and not W.db.options[key] and addon.NativeErrors and not D.grabber then return 'off' end
 if optionKeys[key] then return W.db.options[key] end
end

function api:SetOption(key, value)
 if not optionKeys[key] then return end
 if key == 'addonErrorMode' then
  if value ~= 'auto' and value ~= 'on' and value ~= 'off' then return end
 elseif type(value) ~= 'boolean' then return end
 local db = W.db
 if key == 'addonErrorMode' and db.options.saveErrorSessions == nil then
  db.options.saveErrorSessions = false
 end
 db.options[key] = value
 if key == 'addonErrorMode' or key == 'saveErrorSessions' then
  local field = key == 'addonErrorMode' and 'configRevision' or 'saveRevision'
  db[field] = math.max(_G.time(), (tonumber(db[field]) or 0) + 1)
  if addon.NativeErrors and db.options.addonErrorMode then
   addon.NativeErrors:Configure(db.options.addonErrorMode, db.options.saveErrorSessions, db.configRevision or 0, db.saveRevision or 0)
  end
  remember()
  D:UpdateAddonErrorSource()
 elseif key == 'addonErrorPopup' and not value then D:CancelDeferredError()
 elseif key == 'blockMonitor' then D:SyncBlockMonitor() end
end

-- The editor sends only the old diagnostics fields after loading its own SV.
-- Keep unimportable history in the editor and retry on the next joint load.
function api:Migrate(legacy, history, size, position, receipt)
 local db = W.db
 if W.temporary then
  if type(receipt) == 'table' then
   -- Keep opt-outs for late Capture loads, without importing recovery defaults.
   if receipt.mode == 'off' then W.offRevision = math.max(W.offRevision or 0, tonumber(receipt.revision) or 0) end
   if receipt.save == false then W.noArchiveRevision = math.max(W.noArchiveRevision or 0, tonumber(receipt.saveRevision) or 0) end
  end
  -- Legacy opt-outs predate receipts and have revision zero per setting.
  if legacy.addonErrorMode == 'off' and (type(receipt) ~= 'table' or (tonumber(receipt.revision) or 0) == 0) then
   W.offRevision = W.offRevision or 0
  end
  if legacy.saveErrorSessions == false and (type(receipt) ~= 'table' or (tonumber(receipt.saveRevision) or 0) == 0) then
   W.noArchiveRevision = W.noArchiveRevision or 0
  end
  if W.offRevision or W.noArchiveRevision then
   connectCapture()
   D:UpdateAddonErrorSource()
  end
  return false
 end
 if not db.migrated then
  if legacy.addonErrorMode == 'off' and (tonumber(db.configRevision) or 0) == 0 then
   db.options.addonErrorMode = 'off'
  end
  if legacy.saveErrorSessions == false and (tonumber(db.saveRevision) or 0) == 0 then
   db.options.saveErrorSessions = false
  end
  for key in pairs(optionKeys) do
   if db.options[key] == nil then db.options[key] = legacy[key] end
  end
  for key, value in pairs({ panelSizes = size, panelPositions = position }) do
   if type(value) == 'table' then
    db[key] = db[key] or {}
    if not db[key].errors then
     db[key].errors = {}
     for field, v in pairs(value) do db[key].errors[field] = v end
    end
   end
  end
  db.migrated = 1
 end
 if type(receipt) == 'table' then
  local revision, old = tonumber(receipt.revision) or 0, tonumber(db.configRevision) or 0
  if revision > old or (revision == old and receipt.mode == 'off') then
   db.options.addonErrorMode, db.configRevision = receipt.mode, revision
  end
  revision, old = tonumber(receipt.saveRevision) or 0, tonumber(db.saveRevision) or 0
  if revision > old or (revision == old and receipt.save == false) then
   db.options.saveErrorSessions, db.saveRevision = receipt.save, revision
  end
 end
 D.awaitingEditor = nil
 connectCapture()
 D:SyncBlockMonitor()
 D:UpdateAddonErrorSource()
 if history == nil then return true end
 if not dense(history) or #history > 10 then return false end
 for _, session in ipairs(history) do if not validSession(session) then return false end end
 for i = #history, 1, -1 do
  if not import(history[i]) then return false end
 end
 return true
end

function api:RegisterEditor(editor)
 if not self:IsReady() then return false end
 D.errors, D.editorReady = editor.errors, true
 addon.UpdateEditorBadge, addon.Remember = editor.badge, editor.remember
 remember()
 D:ScriptChanged()
 return true
end

function api:AddonCount() return D:AddonCount() end
function api:ScriptChanged() D:ScriptChanged() end
function api:BindTaintButton(button) D:BindTaintButton(button) end
function api:RefreshTaint() D:RefreshTaint() end
function api:OpenTaintMenu(button) D:OpenTaintMenu(button) end
function api:ShowErrors(...)
 if not self:IsReady() then return false end
 D:ShowErrors(...)
 return self:IsReady()
end

local function options()
 local entries = {}
 local function choice(key, label, value, selected)
  entries[#entries + 1] = { text = label, selected = selected, action = function() api:SetOption(key, value) end }
 end
 local mode = api:GetOption('addonErrorMode') or 'auto'
 for _, pair in ipairs({{'auto', L.addonErrorAutomatic}, {'on', _G.ENABLE}, {'off', _G.DISABLE}}) do
  choice('addonErrorMode', L.addonErrors .. '  ·  ' .. pair[2], pair[1], pair[1] == mode)
 end
 for _, pair in ipairs({{'addonErrorPopup', L.addonErrorPopup}, {'addonErrorSound', L.addonErrorSound},
  {'saveErrorSessions', L.addonErrorSave}, {'blockMonitor', L.blockMonitor}}) do
  local enabled = api:GetOption(pair[1])
  if enabled == nil then enabled = pair[1] ~= 'blockMonitor' end
  choice(pair[1], pair[2], not enabled, enabled)
 end
 if addon.Launcher then
  entries[#entries+1] = { text = L.minimapToggle, selected = not W.db.minimap.hide,
   action = function() addon.Launcher:Toggle() end }
 end
 W:OpenMenu(UIParent, entries)
 local menu = W.contextMenu
 menu:ClearAllPoints()
 menu:SetPoint('CENTER', UIParent)
end

local function start()
 W:Initialize()
 if not dense(W.db.addonErrorHistory or {}) then W:Recover(W.db) end
 for _, session in ipairs(W.db.addonErrorHistory or {}) do
  if not validSession(session) then
   W:Recover(W.db)
   break
  end
 end
 connectCapture()
 D.awaitingEditor = not W.db.migrated and W.db.options.addonErrorMode == nil and not (_G.IsLoggedIn and _G.IsLoggedIn())
 if not D:InitializeAddonErrors() then return end
 api.ready = true
 _G.LuaWorkbenchDiagnostics = api
 _G.LuaWorkbenchReadyV1 = _G.LuaWorkbenchReadyV1 or {}
 local listeners = _G.LuaWorkbenchReadyV1
 listeners.diagnostics = function(module)
  if module == 'capture' and api:IsReady() then
   connectCapture()
   D:UpdateAddonErrorSource()
   acceptArchives()
  end
 end
 if listeners.editor then pcall(listeners.editor, 'diagnostics') end
 addon.OpenDiagnostics = function(command)
  if command == 'options' then options()
  elseif command == 'minimap' and addon.Launcher then addon.Launcher:Toggle()
  else api:ShowErrors(nil, true, command == 'blocks' or command == 'taint') end
 end
 acceptArchives()
 if addon.Launcher then
  addon.Launcher:Register('diagnostics', W.db.minimap, {
   open = function() return api:ShowErrors(nil, true) end, options = options,
   count = function() return D:ErrorCount() end,
   attach = function(button) D:AttachErrorIndicator(button) end,
  })
 end
end

local frame = CreateFrame('Frame')
frame:RegisterEvent('ADDON_LOADED')
frame:SetScript('OnEvent', function(_, _, loaded)
 if loaded == name then
  frame:UnregisterEvent('ADDON_LOADED')
  start()
 end
end)
