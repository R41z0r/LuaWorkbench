local _, addon = ...
local W, L = {}, addon.L
addon.Workspace = W
addon.Query = { Console = {} }

function W:Recover(db)
 local options = type(db) == 'table' and db.options
 local mode = type(options) == 'table' and options.addonErrorMode
 if mode ~= 'auto' and mode ~= 'on' then mode = 'off' end
 self.temporary = true
 self.db = { options = { addonErrorMode = mode }, minimap = {},
  saveRevision = type(db) == 'table' and tonumber(db.saveRevision) or 0,
  configRevision = type(db) == 'table' and tonumber(db.configRevision) or 0 }
 -- Keep original opt-out revisions separate from the live display settings.
 if type(options) == 'table' then
  if options.addonErrorMode == 'off' then self.offRevision = self.db.configRevision end
  if options.saveErrorSessions == false then self.noArchiveRevision = self.db.saveRevision end
 end
 if type(options) == 'table' and type(options.saveErrorSessions) == 'boolean' then
  self.db.options.saveErrorSessions = options.saveErrorSessions
 end
end

-- A malformed database must not be overwritten with a new, empty history.
function W:Initialize()
 if self.db then return end
 local db = _G.LuaWorkbenchDiagnosticsDB
 if db == nil then
  db = {}
  _G.LuaWorkbenchDiagnosticsDB = db
 end
 if type(db) ~= 'table' then
  return self:Recover(db)
 end
 for _, key in ipairs({ 'options', 'minimap', 'panelSizes', 'panelPositions', 'addonErrorHistory' }) do
  if db[key] ~= nil and type(db[key]) ~= 'table' then
   return self:Recover(db)
  end
 end
 db.minimap = db.minimap or {}
 db.options = db.options or {}
 self.db = db
end

-- Keep the emergency path independent of the panel, formatter, and launcher.
-- Read our own saved history even if another field forced a temporary UI DB.
local function rawText(value, limit)
 if _G.issecretvalue and _G.issecretvalue(value) then return '<secret>' end
 if type(value) ~= 'string' then return end
 local text = value:sub(1, limit):gsub('|', '||')
 if addon.ReportText then text = addon.ReportText(text) end
 return text .. (#value > limit and '…' or '')
end

local function readReport(history, sessionIndex, reportIndex)
 local session = history[sessionIndex]
 if type(session) ~= 'table' or type(session.entries) ~= 'table' then return end
 local entry = session.entries[reportIndex]
 if type(entry) == 'table' then return entry end
end

_G.SLASH_LUAWORKBENCHDIAGNOSTICS1 = '/lwdiag'
SlashCmdList.LUAWORKBENCHDIAGNOSTICS = function(input)
 local command, index, report = input:lower():match('^%s*(%S*)%s*(%S*)%s*(%S*)')
 local ready = addon.OpenDiagnostics and not addon.Diagnostics.failed
 local db = _G.LuaWorkbenchDiagnosticsDB
 local history = type(db) == 'table' and db.addonErrorHistory
 if type(history) ~= 'table' then history = {} end
 if command == 'status' then
  print(ready and L.ready or L.diagnosticsFailure)
  print(L.diagnosticsArchive:format(#history))
  print('/lwdiag latest  ·  /lwdiag list')
 elseif command == 'list' then
  local found = false
  for i = 1, math.min(10, #history) do
   local entry = readReport(history, i, 1)
   local text = entry and rawText(entry.message, 180)
   if text then
    print(('/lwdiag latest %d  ·  %s'):format(i, text))
    found = true
   end
  end
  if not found then print(L.diagnosticsEmpty) end
 elseif command == 'latest' then
  local entry = readReport(history, index == '' and 1 or tonumber(index), report == '' and 1 or tonumber(report))
  local text = entry and rawText(entry.message, 2000)
  if not text then print(L.diagnosticsEmpty); return end
  print(text)
  local stack, variables = rawText(entry.stack, 2000), rawText(entry.locals, 2000)
  if stack then print(stack) end
  if variables then print(variables) end
 elseif ready then
  addon.OpenDiagnostics(command)
 else
  print(L.diagnosticsFailure)
 end
end
