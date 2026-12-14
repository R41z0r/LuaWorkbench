-- Each UI ships this file. Only the implementation is shared. Providers
-- register their own actions once their respective databases are ready.
local _, addon = ...
if not LibStub then return end
local major = 'LuaWorkbenchLauncher-1.0'
local launcher = LibStub:NewLibrary(major, 1)
addon.Launcher = launcher or LibStub(major)
if not launcher then return end

local name, L = 'LuaWorkbench', addon.L
local providers, fields = {}, { 'hide', 'minimapPos', 'lock' }
local current, snapshot, attached, hooked, dragHandler
local loggedIn = not _G.IsLoggedIn or _G.IsLoggedIn()

local function revision(db)
 return tonumber(db.revision) or 0
end

local function copy(from, to)
 for _, key in ipairs(fields) do to[key] = from[key] end
 to.revision = from.revision
end

-- LibDBIcon writes directly to the active profile. Keep the two SV tables
-- independent and avoid advancing the revision on a plain login or reload.
local function sync()
 if not current then return end
 for _, key in ipairs(fields) do
  if current[key] ~= snapshot[key] then
   current.revision = math.max(revision(current) + 1, (_G.time and _G.time() or 0) * 1000)
   copy(current, snapshot)
   for _, provider in pairs(providers) do copy(current, provider.db) end
   return
  end
 end
end

local function selectProfile()
 local editor, diagnostics = providers.editor, providers.diagnostics
 current = editor and editor.db or diagnostics and diagnostics.db
 if not current then return end
 if editor and diagnostics then
  if revision(diagnostics.db) > revision(editor.db) then copy(diagnostics.db, editor.db)
  else copy(editor.db, diagnostics.db) end
 end
 snapshot = {}
 copy(current, snapshot)
end

local function click(_, button)
 local editor, diagnostics = providers.editor, providers.diagnostics
 local right = button == 'RightButton'
 local target = right and diagnostics or editor or diagnostics
 if not target then return end
 if right and not (editor and diagnostics) and target.options then
  local ok, result = pcall(target.options)
  if ok and result ~= false then return end
 end
 local ok, result = pcall(target.open)
 if ok and result ~= false then return end
 -- Do not keep routing clicks into a failed UI.
 launcher:Unregister(target == editor and 'editor' or 'diagnostics')
 local fallback = providers.editor or providers.diagnostics
 if fallback then pcall(fallback.open) end
end

local clicks = ({
 deDE = { 'Linksklick', 'Rechtsklick' },
 enUS = { 'Left-click', 'Right-click' },
 esES = { 'Clic izquierdo', 'Clic derecho' },
 esMX = { 'Clic izquierdo', 'Clic derecho' },
 frFR = { 'Clic gauche', 'Clic droit' },
 itIT = { 'Clic sinistro', 'Clic destro' },
 koKR = { '왼쪽 클릭', '오른쪽 클릭' },
 ptBR = { 'Clique esquerdo', 'Clique direito' },
 ruRU = { 'Левая кнопка мыши', 'Правая кнопка мыши' },
 zhCN = { '左键单击', '右键单击' },
 zhTW = { '左鍵點擊', '右鍵點擊' },
})[GetLocale()] or { 'Left-click', 'Right-click' }

local function tooltip(tip)
 local editor, diagnostics = providers.editor, providers.diagnostics
 local source = editor or diagnostics
 if not source then return end
 tip:AddLine(name, 0.85, 0.9, 1)
 if editor then
  tip:AddLine(L.minimapHint, 1, 1, 1, true)
  tip:AddLine(L.minimapErrors, 1, 1, 1, true)
 else
  tip:AddDoubleLine(clicks[1], L.addonErrors)
  tip:AddDoubleLine(clicks[2], L.options)
 end
 local ok, count = pcall(source.count)
 if ok and type(count) == 'number' and count > 0 then
  tip:AddDoubleLine(L.sessionErrors, tostring(count), 1, 0.6, 0.4, 1, 0.6, 0.4)
 end
end

local function refresh()
 if not loggedIn then return end
 local icons = LibStub('LibDBIcon-1.0')
 if not current then
  if icons:IsRegistered(name) then icons:Hide(name) end
  return
 end
 local ldb = LibStub('LibDataBroker-1.1')
 local icon = 'Interface\\AddOns\\!!!LuaWorkbench' .. (providers.editor and '' or '_Diagnostics') .. '\\Assets\\Icon.tga'
 local broker = ldb:GetDataObjectByName(name)
 if not broker then
  broker = ldb:NewDataObject(name, { type = 'launcher', label = name, icon = icon, OnClick = click, OnTooltipShow = tooltip })
 else
  broker.icon, broker.OnClick, broker.OnTooltipShow = icon, click, tooltip
 end
 if not icons:IsRegistered(name) then icons:Register(name, broker, current)
 elseif icons.Refresh then icons:Refresh(name, current)
 elseif current.hide then icons:Hide(name)
 else icons:Show(name) end

 local button = icons.GetMinimapButton and icons:GetMinimapButton(name)
 -- Refresh can replace the drag script, including prior hooks.
 if button and (button ~= hooked or (button.GetScript and button:GetScript('OnDragStop') ~= dragHandler)) then
  button:HookScript('OnDragStop', sync)
  hooked = button
  dragHandler = button.GetScript and button:GetScript('OnDragStop')
 end
 if button and providers.diagnostics and button ~= attached then
  if pcall(providers.diagnostics.attach, button) then attached = button end
 end
end

function launcher:Register(kind, db, actions)
 if type(db) ~= 'table' then return end
 sync()
 actions.db = db
 providers[kind] = actions
 selectProfile()
 return pcall(refresh)
end

function launcher:Unregister(kind)
 sync()
 providers[kind] = nil
 selectProfile()
 return pcall(refresh)
end

function launcher:Toggle()
 if not current then return end
 current.hide = not current.hide
 sync()
 return pcall(refresh)
end

local frame = CreateFrame('Frame')
frame:RegisterEvent('PLAYER_LOGOUT')
if not loggedIn then frame:RegisterEvent('PLAYER_LOGIN') end
frame:SetScript('OnEvent', function(_, event)
 sync()
 if event == 'PLAYER_LOGIN' then
  loggedIn = true
  pcall(refresh)
 end
end)
