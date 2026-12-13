local _, addon = ...
local W, UI, L, Console = addon.Workspace, addon.UI, addon.L, addon.Query.Console
local D = { errors = {}, addonErrors = {}, previewLines = {}, previewCount = 0 }
addon.Diagnostics = D

local bugGrabbedEvent = 'BugGrabber.BugGrabbed'

function D:AvailableGrabber()
 local grabber, registry = _G.BugGrabber, _G.EventRegistry
 if type(grabber) == 'table' and type(grabber.GetDB) == 'function' and type(grabber.GetSessionId) == 'function'
  and type(grabber.GetErrorByID) == 'function' and registry and registry.RegisterCallback and registry.UnregisterCallback and registry.TriggerEvent then
  return grabber
 end
end

local function sessionError(entry, session)
 return type(entry) == 'table' and entry.session == session and not entry.source
end

-- Keep the broker's own texture and click/drag handling intact. Only the
-- red overlay animates, and only while a new error is waiting to be viewed.
function D:AttachErrorIndicator(button)
 if not button or not button.icon or self.indicatorButton == button then return end
 self.indicatorButton = button
 local tint = button:CreateTexture(nil, 'ARTWORK', nil, 1)
 tint:SetAllPoints(button.icon)
 tint:SetColorTexture(1, 0.02, 0.02, 0.68)
 local pulse = tint:CreateAnimationGroup()
 pulse:SetLooping('BOUNCE')
 local fade = pulse:CreateAnimation('Alpha')
 fade:SetFromAlpha(1)
 fade:SetToAlpha(0)
 fade:SetDuration(0.65)
 fade:SetSmoothing('IN_OUT')
 self.errorTint, self.errorPulse = tint, pulse
 button:HookScript('OnShow', function() self:UpdateErrorIndicator() end)
 button:HookScript('OnHide', function() pulse:Stop() end)
 self:UpdateErrorIndicator()
end

function D:UpdateErrorIndicator()
 if not self.errorTint then return end
 local active = self.grabber and #self.addonErrors > 0
 local flash = active and self.unreadAddonError and self.indicatorButton:IsVisible()
 if not flash then self.errorPulse:Stop() end
 self.errorTint:SetShown(active == true)
 if flash and not self.errorPulse:IsPlaying() then self.errorPulse:Play() end
end

function D:RefreshAddonErrors()
 local grabber = self.grabber
 local errors = {}
 if grabber then
  local db, session = grabber:GetDB(), grabber:GetSessionId()
  for index = #(db or {}), 1, -1 do
   local entry = db[index]
   if sessionError(entry, session) then errors[#errors + 1] = entry end
  end
 end
 if #errors == 0 then
  self.addonFilter = nil
  self.unreadAddonError, self.latestAddonError = nil, nil
 elseif #self.addonErrors == 0 and not self.latestAddonError then
  self.unreadAddonError = tostring(errors[1])
 end
 self.addonErrors = errors
 self:UpdateErrorIndicator()
 self:UpdateBadge()
 if self.panel and self.panel:IsVisible() and self.addonTab then self:RefreshErrors() end
end

function D:CancelDeferredError()
 self.deferredAddonError = nil
 self.addonEvents:UnregisterEvent('PLAYER_REGEN_ENABLED')
end

function D:OpenAddonError(errorID)
 if W.db.options.addonErrorPopup == false or self.unreadAddonError ~= errorID then return end
 -- Don't replace the report or search the player is already reading.
 if self.panel and self.panel:IsVisible() then return end
 if UI:InCombat() then
  self.deferredAddonError = errorID
  self.addonEvents:RegisterEvent('PLAYER_REGEN_ENABLED')
  return
 end
 local now = _G.GetTime()
 if errorID == self.lastAutoError and now < self.nextAutoOpen then return end
 self.lastAutoError, self.nextAutoOpen = errorID, now + 15
 self:ShowErrors(errorID)
end

function D:NotifyAddonError(errorID)
 local options = W.db.options
 if options.addonErrorPopup == false and options.addonErrorSound == false then return end
 if not self.grabber:GetErrorByID(errorID) then return end
 local now = _G.GetTime()
 if options.addonErrorSound ~= false and now >= (self.nextErrorSound or 0) then
  self.nextErrorSound = now + 15
  _G.PlaySound((_G.SOUNDKIT and _G.SOUNDKIT.RAID_WARNING) or 8959, 'Master')
 end
 self:OpenAddonError(errorID)
end

function D:OnAddonError(errorID)
 -- Repeated errors keep their original position in BugGrabber's database.
 self.latestAddonError, self.unreadAddonError = errorID, errorID
 self.pendingAddonError = errorID
 if self.addonRefreshPending then return end
 self.addonRefreshPending = true
 C_Timer.After(0.2, function()
  self.addonRefreshPending = nil
  local pending = self.pendingAddonError
  self.pendingAddonError = nil
  if not self.grabber or not pending then return end
  self:RefreshAddonErrors()
  self:NotifyAddonError(pending)
 end)
end

function D:UpdateAddonErrorSource()
 local mode = W.db.options.addonErrorMode
 local isLoaded = _G.C_AddOns and _G.C_AddOns.IsAddOnLoaded or _G.IsAddOnLoaded
 local bugSackLoaded = isLoaded and isLoaded('BugSack')
 local grabber
 if mode == 'on' or (mode ~= 'off' and not bugSackLoaded) then grabber = self:AvailableGrabber() end
 if self.grabber == grabber then return end
 local registry = _G.EventRegistry
 if self.grabber then registry:UnregisterCallback(bugGrabbedEvent, self) end
 self.grabber = grabber
 self.pendingAddonError, self.latestAddonError = nil, nil
 if grabber then
  registry:RegisterCallback(bugGrabbedEvent, function(owner, errorID) owner:OnAddonError(errorID) end, self)
  -- BugGrabber suppresses its fallback chat links for the rest of this UI session.
  registry:TriggerEvent('BugGrabber.DisplayRegistered')
 else
  self:CancelDeferredError()
  self.addonTab = nil
 end
 self:RefreshAddonErrors()
 if self.panel then
  self:LayoutErrorTabs()
  self:RefreshErrors()
 end
end

function D:InitializeAddonErrors()
 local events = CreateFrame('Frame')
 self.addonEvents = events
 events:RegisterEvent('ADDON_LOADED')
 events:RegisterEvent('PLAYER_LOGIN')
 events:SetScript('OnEvent', function(_, event, name)
  if event == 'PLAYER_REGEN_ENABLED' then
   local pending = self.deferredAddonError
   self:CancelDeferredError()
   if self.grabber and pending and self.grabber:GetErrorByID(pending) then self:OpenAddonError(pending) end
  elseif event == 'PLAYER_LOGIN' then
   events:UnregisterEvent(event)
   self:UpdateAddonErrorSource()
   -- Errors may have been collected before our callback was registered.
   -- Wait for BugSack's load state to settle before alerting the player.
   if self.grabber and not self.latestAddonError and self.unreadAddonError and self.addonErrors[1] then
    self:OnAddonError(tostring(self.addonErrors[1]))
   end
  elseif name == '!BugGrabber' or name == 'BugSack' then
   self:UpdateAddonErrorSource()
  end
 end)
 self:UpdateAddonErrorSource()
end

function D:Record(message, stack, id, name, event)
 message = Console:Format(message)
 local entry
 for index, item in ipairs(self.errors) do
  if item.id == id and item.event == event and item.message == message then
   entry = table.remove(self.errors, index); break
  end
 end
 entry = entry or { id = id, name = name or L.newSnippet, event = event, message = message, count = 0 }
 entry.name = name or L.newSnippet
 entry.count = entry.count + 1
 entry.time = _G.date and _G.date('%H:%M:%S') or ''
 entry.stack = stack and Console:FormatStack(stack) or nil
 table.insert(self.errors, 1, entry)
 if #self.errors > 100 then table.remove(self.errors) end
 self.nextOutputError = true
 self:UpdateBadge()
 if self.panel and self.panel:IsShown() and not self.addonTab and not self.refreshPending then
  self.refreshPending = true
  C_Timer.After(0.2, function()
   self.refreshPending = nil
   if self.panel:IsShown() and not self.addonTab then self:RefreshErrors() end
  end)
 end
end

function D:ClearAddonErrors()
 if not self.grabber or not self.addonTab then return end
 -- Reset() would also erase previous sessions and received reports.
 local db, session = self.grabber:GetDB(), self.grabber:GetSessionId()
 for i = #(db or {}), 1, -1 do
  if sessionError(db[i], session) then table.remove(db, i) end
 end
 self:CancelDeferredError()
 self.pendingAddonError, self.latestAddonError, self.unreadAddonError = nil, nil, nil
 self.lastAutoError, self.nextAutoOpen, self.nextErrorSound = nil, nil, nil
 self.selected = nil
 self:RefreshAddonErrors()
 self.panel.errorSearch:SetText('')
 self.panel.errorList:SetVerticalScroll(0)
end

function D:ClearErrors()
 self.errors, self.selected = {}, nil
 self:UpdateBadge()
 self:RefreshErrors()
end

function D:ErrorCount()
 return #self.errors + #self.addonErrors
end

function D:UpdateBadge()
 local count = self:ErrorCount()
 local color = count > 0 and { 1, 0.32, 0.18, 1 } or { 0.76, 0.81, 0.9, 1 }
 if self.errorButton then UI:ButtonColor(self.errorButton, color) end
 if self.miniErrorButton then UI:ButtonColor(self.miniErrorButton, color) end
 if self.badge then self.badge:SetText(count > 0 and tostring(count) or '') end
 if self.miniBadge then self.miniBadge:SetText(count > 0 and tostring(count) or '') end
end

function D:BuildButton(parent, anchor)
 local button = UI:Button(parent, '!', L.sessionErrors, function() self:ShowErrors() end, { 1, 0.5, 0.45, 1 })
 button:SetPoint('RIGHT', anchor, 'LEFT', -10, 0)
 self.errorButton = button
 self.badge = UI:Text(button, '', 9); self.badge:SetPoint('BOTTOMRIGHT', 3, 1)
 self:UpdateBadge()
 return button
end

-- Blizzard tools are loaded only when requested, and external toggles stay observable.
function D:RefreshDeveloperTools()
 if not self.developerButtons then return end
 for _, name in ipairs({ 'FrameStackTooltip', 'EventTrace' }) do
  local frame = _G[name]
  if frame and not self.developerHooks[frame] then
   self.developerHooks[frame] = true
   frame:HookScript('OnShow', function() self:RefreshDeveloperTools() end)
   frame:HookScript('OnHide', function() self:RefreshDeveloperTools() end)
  end
 end
 local getBool = _G.C_CVar and _G.C_CVar.GetCVarBool or _G.GetCVarBool
 local stack = getBool and getBool('fstack_enabled') or false
 local trace = _G.EventTrace and _G.EventTrace:IsShown() or false
 for key, active in pairs({ frameStack = stack, eventTrace = trace }) do
  local button = self.developerButtons[key]
  button.active:SetShown(active)
  UI:ButtonColor(button, active and { 0.35, 0.9, 0.5, 1 } or { 0.76, 0.81, 0.9, 1 })
 end
end

function D:ToggleDeveloperTool(kind)
 if kind == 'inspector' then addon.Inspector:Pick(); return end
 if kind == 'tableInspect' then
  local inspect = _G.SlashCmdList and _G.SlashCmdList.TABLEINSPECT
  if inspect then inspect('')
  elseif _G.UIErrorsFrame then _G.UIErrorsFrame:AddMessage(L.developerToolUnavailable, 1, 0.3, 0.3) end
  return
 end
 -- Loading Event Trace creates a visible frame; toggle from the pre-load state.
 local traceWasShown = kind == 'eventTrace' and _G.EventTrace and _G.EventTrace:IsShown() or false
 local loader = _G.C_AddOns and _G.C_AddOns.LoadAddOn or _G.LoadAddOn
 local loaded = loader and loader(kind == 'frameStack' and 'Blizzard_DebugTools' or 'Blizzard_EventTrace')
 if loaded then
  if kind == 'frameStack' and _G.FrameStackTooltip_ToggleDefaults then
   _G.FrameStackTooltip_ToggleDefaults()
  elseif kind == 'frameStack' and _G.FrameStackTooltip_Toggle then
   _G.FrameStackTooltip_Toggle()
  elseif kind == 'eventTrace' and _G.EventTrace then
   _G.EventTrace:SetShown(not traceWasShown)
  else
   loaded = false
  end
 end
 if not loaded and _G.UIErrorsFrame then _G.UIErrorsFrame:AddMessage(L.developerToolUnavailable, 1, 0.3, 0.3) end
 self:RefreshDeveloperTools()
end

function D:BuildDeveloperButtons(parent, anchor)
 self.developerButtons, self.developerHooks = {}, {}
 for _, kind in ipairs({ 'inspector', 'tableInspect', 'eventTrace', 'frameStack' }) do
  local button = UI:Button(parent, kind, L[kind .. 'Tool'], function() self:ToggleDeveloperTool(kind) end)
  button:SetPoint('RIGHT', anchor, 'LEFT', -3, 0)
  button.active = UI:Background(button, { 0.08, 0.25, 0.14, 1 })
  button.active:Hide()
  self.developerButtons[kind], anchor = button, button
 end
 local events = CreateFrame('Frame')
 events:RegisterEvent('CVAR_UPDATE')
 events:RegisterEvent('ADDON_LOADED')
 events:SetScript('OnEvent', function(_, event, name)
  if (event == 'CVAR_UPDATE' and name == 'fstack_enabled') or
   (event == 'ADDON_LOADED' and (name == 'Blizzard_DebugTools' or name == 'Blizzard_EventTrace')) then
   self:RefreshDeveloperTools()
  end
 end)
 parent:HookScript('OnShow', function() self:RefreshDeveloperTools() end)
 self:RefreshDeveloperTools()
end

-- Use the first identifiable addon frame, not every library in the trace.
local function pathAddon(value)
 if not value then return end
 local text = Console:FormatStack(value)
 for name in text:gmatch('[Aa]dd[Oo]ns[/\\]([^/\\\r\n]+)[/\\]') do
  if not name:match('^Blizzard_') then return name end
 end
end

local function errorAddon(entry)
 return pathAddon(entry.message) or pathAddon(entry.stack) or ''
end

local function filterName(name)
 if not name then return L.addonErrorAll end
 return name ~= '' and name or L.addonErrorUnassigned
end

function D:OpenAddonFilter(button)
 local names, seen, entries = {}, {}, {}
 for _, entry in ipairs(self.addonErrors) do
  local name = errorAddon(entry)
  if not seen[name] then names[#names + 1] = name; seen[name] = true end
 end
 table.sort(names, function(a, b) return a:lower() < b:lower() end)
 local function choice(name)
  entries[#entries + 1] = { text = filterName(name), addonName = name, selected = self.addonFilter == name, action = function()
   self.addonFilter, self.selected = name, nil
   self.panel.errorList:SetVerticalScroll(0)
   self:RefreshErrors()
  end }
 end
 choice(nil)
 for _, name in ipairs(names) do choice(name) end
 W:OpenMenu(button, entries, button)
end

local function tint(color, text)
 return '|cff' .. color .. text .. '|r'
end

local function traceLine(line, message)
 if #line > 4096 then return line end
 local path, number, rest = line:match('^(.-%.lua%]?:)(%d+)(.*)$')
 if not path then path, number, rest = line:match('^(.-%]:)(%d+)(.*)$') end
 local prefix = ''
 if path then
  local builtin = path:find('Blizzard_', 1, true)
  prefix = tint(builtin and '99a5b6' or 'f2ca75', path) .. tint('82dc99', number)
 end
 local color = message and 'ff938f' or (line:find('[C]', 1, true) or line:find('Blizzard_', 1, true)) and '99a5b6' or 'cad6ea'
 local text = (rest or line):gsub("(['\"`])(.-)%1", function(q, value)
  return '|r' .. tint('79c7ff', q .. value .. q) .. '|cff' .. color
 end)
 return prefix .. tint(color, text)
end

local function localLine(line)
 if #line > 4096 then return line end
 local key, eq, value = line:match('^([^=]+)(=%s*)(.*)$')
 if not key then return line end
 local color = value == 'nil' and 'ff8383' or (value == 'true' or value == 'false') and 'ffac63'
  or tonumber(value) and 'd7a0ff' or '79c7ff'
 return tint('f2ca75', key) .. eq .. tint(color, value)
end

local function colorReport(header, message, stack, variables)
 local result = tint('9aacc4', header) .. '\n\n' .. message:gsub('[^\r\n]+', function(line) return traceLine(line, true) end)
 if stack then result = result .. '\n\n' .. stack:gsub('[^\r\n]+', traceLine) end
 if variables then result = result .. '\n\n' .. tint('9aacc4', L.addonErrorLocals) .. '\n' .. variables:gsub('[^\r\n]+', localLine) end
 return result
end

function D:LayoutErrorTabs()
 local panel = self.panel
 local available = self.grabber ~= nil
 for index, tab in ipairs(self.tabs) do
  tab:SetShown(available)
  tab.active:SetShown(index == (self.addonTab and 2 or 1))
 end
 panel.clearAddonErrors:SetShown(self.addonTab == true)
 panel.clearErrors:SetShown(not self.addonTab)
 panel.addonFilter:SetShown(self.addonTab == true)
 panel.errorSearch:SetShown(self.addonTab == true)
 local listTop = self.addonTab and -98 or (available and -66 or -38)
 panel.errorList:ClearAllPoints()
 panel.errorList:SetPoint('TOPLEFT', 16, listTop)
 panel.errorList:SetPoint('TOPRIGHT', -28, listTop)
 self.detail.frame:ClearAllPoints()
 self.detail.frame:SetPoint('TOPLEFT', panel.errorList, 'BOTTOMLEFT', -4, -8)
 self.detail.frame:SetPoint('BOTTOMRIGHT', -12, 16)
end

function D:SelectErrorTab(addonTab, entry)
 self.addonTab = addonTab and self.grabber ~= nil
 self.selected = entry
 self.panel.errorList:SetVerticalScroll(0)
 self:LayoutErrorTabs()
 self:RefreshErrors()
end

function D:RefreshErrors()
 if not self.panel then return end
 local addonTab = self.addonTab
 local errors = self.errors
 if addonTab then
  local query = self.panel.errorSearch:GetText():lower()
  local filter = self.panel.addonFilter
  local name = filterName(self.addonFilter):gsub('|', '||')
  local caption = UI:AddonIcon(self.addonFilter) .. name
  if filter.label:GetText() ~= caption then
   filter.label:SetText(caption)
   UI:Tooltip(filter, name)
  end
  errors = self.addonErrors
  if query ~= '' or self.addonFilter then
   errors = {}
   local function matches(value)
    return value and Console:FormatStack(value):lower():find(query, 1, true)
   end
   for _, entry in ipairs(self.addonErrors) do
    if (not self.addonFilter or errorAddon(entry) == self.addonFilter)
     and (query == '' or matches(entry.message) or matches(entry.stack) or matches(entry.locals)) then
     errors[#errors + 1] = entry
    end
   end
  end
 end
 local previous = self.displayedEntry
 local found = false
 for _, entry in ipairs(errors) do if entry == self.selected then found = true; break end end
 if not found then self.selected = errors[1] end
 local offset = self.detail.scrollFrame:GetVerticalScroll()
 for index, entry in ipairs(errors) do
  local row = self.rows[index]
  if not row then
   row = CreateFrame('Button', nil, self.content); row:SetHeight(24)
   row.label = UI:Text(row, '', 11); row.label:SetPoint('LEFT', 6, 0); row.label:SetPoint('RIGHT', -6, 0); row.label:SetWordWrap(false)
   row.background = UI:Background(row)
   row:SetScript('OnClick', function() self.selected = row.entry; self:RefreshErrors() end)
   self.rows[index] = row
  end
  row.entry = entry
  local label
  local prefix = ''
  if addonTab then
   local headline = Console:FormatStack(entry.message):match('^[^\r\n]*')
   local name = errorAddon(entry)
   if name ~= '' then
    prefix = UI:AddonIcon(name) .. tint('f2ca75', (name:gsub('|', '||'))) .. '  '
    local folder, file = headline:match('^%[?Interface[/\\][Aa]dd[Oo]ns[/\\]([^/\\]+)[/\\](.*)$')
    if folder == name then headline = file:gsub('%.lua%]:', '.lua:', 1) end
   end
   label = ('×%s  %s'):format(entry.counter or 1, headline)
  else
   label = entry.time .. '  ' .. entry.name .. '  [' .. (entry.event or L.manualRun) .. ']  ×' .. entry.count
  end
  row.label:SetText(prefix .. label:gsub('|', '||'))
  row:SetPoint('TOPLEFT', 0, -(index - 1) * 26); row:SetPoint('TOPRIGHT', 0, -(index - 1) * 26)
  row.background:SetColorTexture(unpack(self.selected == entry and { 0.12, 0.24, 0.38, 1 } or UI.colors.panel))
  row:Show()
 end
 for index = #errors + 1, #self.rows do
  self.rows[index].entry = nil
  self.rows[index]:Hide()
 end
 self.content:SetHeight(math.max(1, #errors * 26))
 local entry = self.selected
 local source = entry and addonTab and errorAddon(entry) or ''
 self.detail.label:SetText(source ~= '' and (L.errorDetails .. '   ·   ' .. UI:AddonIcon(source) .. source:gsub('|', '||')) or L.errorDetails)
 local header, message, stack, variables
 if entry and addonTab then
  local when = type(entry.time) == 'number' and _G.date('%Y-%m-%d %H:%M:%S', entry.time) or ''
  local version, build = _G.GetBuildInfo()
  header = ('WoW %s (%s)  %s  ×%s'):format(version, build, when, entry.counter or 1)
  message = Console:FormatStack(entry.message)
  stack = entry.stack and Console:FormatStack(entry.stack)
  variables = entry.locals and Console:FormatStack(entry.locals)
 elseif entry then
  header = entry.name .. '\n' .. entry.time .. '  [' .. (entry.event or L.manualRun) .. ']  ×' .. entry.count
  message, stack = entry.message, entry.stack
 end
 local empty = not entry and (addonTab and L.noAddonErrors or L.noSessionErrors)
 local last = self.lastReport
 if not last or last.header ~= header or last.message ~= message or last.stack ~= stack
  or last.variables ~= variables or last.empty ~= empty then
  self.lastReport = { header = header, message = message, stack = stack, variables = variables, empty = empty }
  if previous ~= entry then self.detail:ClearFocus() end
  if entry then
   header, message = header:gsub('|', '||'), message:gsub('|', '||')
   stack = stack and stack:gsub('|', '||')
   variables = variables and variables:gsub('|', '||')
   self.detail:SetText(colorReport(header, message, stack, variables))
  else
   self.detail:SetText(empty)
  end
 end
 self.displayedEntry = entry
 if addonTab and entry and self.panel:IsVisible() and self.unreadAddonError == tostring(entry) then
  self.unreadAddonError = nil
  self:UpdateErrorIndicator()
 end
 self.detail.scrollFrame:SetVerticalScroll(previous == entry and offset or 0)
end

function D:ShowErrors(errorID, latest)
 if not latest and not errorID and self.panel and self.panel:IsVisible() then self.panel:Hide(); return end
 W:Initialize()
 if not self.panel then self:BuildErrors() end
 self.panel:Show()
 self.panel:Raise()
 self:RefreshAddonErrors()
 if latest or errorID or (#self.errors == 0 and #self.addonErrors > 0) then
  local id = errorID or self.latestAddonError
  local entry = self.grabber and id and self.grabber:GetErrorByID(id)
  local useAddon = self.grabber and (entry or #self.addonErrors > 0 or #self.errors == 0)
  self.addonFilter = nil
  self.panel.errorSearch:SetText('')
  self:SelectErrorTab(useAddon, entry)
 else
  self:RefreshErrors()
 end
end

function D:BuildErrors()
 local panel = CreateFrame('Frame', 'LuaWorkbenchSessionErrors', UIParent)
 self.panel = panel
 panel:Hide()
 panel:SetFrameStrata('DIALOG')
 panel:SetToplevel(true)
 panel:EnableMouse(true)
 panel:SetResizable(true)
 local function restoreSize()
  local width, height = UIParent:GetWidth(), UIParent:GetHeight()
  local maxW, maxH = math.max(1, width - 32), math.max(1, height - 32)
  local minW, minH = math.min(420, maxW), math.min(300, maxH)
  local saved = W.db.panelSizes and W.db.panelSizes.errors
  panel:SetResizeBounds(minW, minH, maxW, maxH)
  panel:SetSize(math.min(maxW, math.max(minW, saved and saved.width or 560)),
   math.min(maxH, math.max(minH, saved and saved.height or 380)))
 end
 restoreSize()
 local window = W.window
 local left = window and window:IsShown() and window:GetLeft()
 local right = left and window:GetRight()
 local useLeft = right and left > UIParent:GetWidth() - right
 panel:SetPoint(useLeft and 'LEFT' or 'RIGHT', UIParent, useLeft and 'LEFT' or 'RIGHT', useLeft and 16 or -16, 0)
 local stop = UI:MovablePanel(panel, 'errors')
 panel:HookScript('OnShow', restoreSize)
 local grip = CreateFrame('Button', nil, panel)
 panel.resizeGrip = grip
 grip:SetPoint('BOTTOMRIGHT'); grip:SetSize(18, 18)
 UI:Text(grip, '//', 12):SetPoint('CENTER')
 grip:SetScript('OnMouseDown', function(_, button)
  if button == 'LeftButton' then panel.resizingPanel = true; panel:StartSizing('BOTTOMRIGHT') end
 end)
 grip:SetScript('OnMouseUp', stop)
 UI:Background(panel, { 0.09, 0.11, 0.15, 1 }); UI:Border(panel, { 0.28, 0.34, 0.43, 1 })
 _G.UISpecialFrames[#_G.UISpecialFrames + 1] = 'LuaWorkbenchSessionErrors'
 local title = UI:Text(panel, 'LuaWorkbench  ·  ' .. L.sessionErrors, 13)
 title:SetPoint('TOPLEFT', 12, -10); title:SetWordWrap(false)
 local close = UI:Button(panel, 'close', _G.CLOSE, function() panel:Hide() end); close:SetPoint('TOPRIGHT', -3, -2)
 self.tabs = {}
 for index, label in ipairs({ L.scriptErrors, L.addonErrors }) do
  local addonTab = index == 2
  local tab = UI:Button(panel, '', label, function() self:SelectErrorTab(addonTab) end, nil, true)
  tab:SetHeight(24)
  if addonTab then
   tab:SetPoint('TOPLEFT', panel, 'TOP', 2, -34); tab:SetPoint('TOPRIGHT', -16, -34)
  else
   tab:SetPoint('TOPLEFT', 16, -34); tab:SetPoint('TOPRIGHT', panel, 'TOP', -2, -34)
  end
  UI:Text(tab, label, 11):SetPoint('CENTER')
  tab.active = UI:Background(tab, UI.colors.accent); tab.active:ClearAllPoints()
  tab.active:SetPoint('BOTTOMLEFT', 1, 0); tab.active:SetPoint('BOTTOMRIGHT', -1, 0); tab.active:SetHeight(2)
  self.tabs[index] = tab
 end
 panel.clearErrors = UI:Action(panel, 'clear', L.clearOutputAction, L.errorHistoryHelp, function() self:ClearErrors() end)
 panel.clearErrors:SetPoint('RIGHT', close, 'LEFT', -4, 0)
 panel.clearErrors:SetFrameLevel(panel.dragHandle:GetFrameLevel() + 1)
 title:SetPoint('TOPRIGHT', panel.clearErrors, 'TOPLEFT', -6, -8)
 panel.clearAddonErrors = UI:Action(panel, 'clear', L.clearOutputAction, L.clearAddonErrorsHint, function() self:ClearAddonErrors() end)
 panel.clearAddonErrors:SetPoint('TOPRIGHT', -16, -64)
 local filter = UI:Button(panel, '', L.addonErrorAll, function() self:OpenAddonFilter(panel.addonFilter) end, nil, true)
 panel.addonFilter = filter
 filter:SetPoint('TOPLEFT', 16, -64); filter:SetWidth(135)
 UI:Background(filter, UI.colors.hover)
 filter.label = UI:Text(filter, L.addonErrorAll, 11)
 filter.label:SetPoint('LEFT', 7, 0); filter.label:SetPoint('RIGHT', -20, 0); filter.label:SetWordWrap(false)
 UI:Text(filter, 'v', 11):SetPoint('RIGHT', -6, 0)
 local search = CreateFrame('EditBox', nil, panel); panel.errorSearch = search
 search:SetPoint('TOPLEFT', filter, 'TOPRIGHT', 6, 0); search:SetPoint('TOPRIGHT', panel.clearAddonErrors, 'TOPLEFT', -8, 0); search:SetHeight(28)
 search:SetAutoFocus(false); search:SetFontObject(ChatFontNormal); search:SetTextInsets(7, 26, 0, 0)
 UI:Background(search, UI.colors.hover); UI:Tooltip(search, L.searchAddonErrors)
 local placeholder = UI:Text(search, L.searchAddonErrors, 11); placeholder:SetPoint('LEFT', 7, 0); placeholder:SetAlpha(0.6)
 placeholder:SetPoint('RIGHT', -6, 0); placeholder:SetWordWrap(false)
 search:SetScript('OnTextChanged', function(box)
  placeholder:SetShown(box:GetText() == '')
  if self.addonTab then self.panel.errorList:SetVerticalScroll(0); self:RefreshErrors() end
 end)
 UI:SearchClear(search)
 search:SetScript('OnEnterPressed', function(box) box:ClearFocus() end)
 search:SetScript('OnEscapePressed', function(box) box:ClearFocus() end)
 local scroll = UI:Scroll(panel); panel.errorList = scroll
 local function sizeList(_, _, height)
  scroll:SetHeight(26 * math.max(2, math.min(7, math.floor(height / 120))))
 end
 panel:SetScript('OnSizeChanged', sizeList)
 sizeList(panel, panel:GetWidth(), panel:GetHeight())
 self.content = CreateFrame('Frame', nil, scroll); self.content:SetSize(math.max(1, panel:GetWidth() - 44), 1); scroll:SetScrollChild(self.content)
 scroll:SetScript('OnSizeChanged', function(_, width) self.content:SetWidth(width) end)
 self.rows = {}
 self.detail = UI:Editor(panel, L.errorDetails, true)
 self.detail.label:SetHeight(18); self.detail.label:SetWordWrap(false)
 filter:HookScript('OnHide', function() if filter.contextMenu then filter.contextMenu:Hide() end end)
 panel:HookScript('OnHide', function() self.detail:ClearFocus() end)
 local copy = UI:Action(self.detail.frame, 'copy', L.copyOutputAction, L.copyOutputHint, function() self.detail:SetFocus(); self.detail:HighlightText() end)
 panel.copyError = copy
 copy:SetPoint('TOPRIGHT', -8, -2)
 self:LayoutErrorTabs()
end

function D:PreviewLineLimit()
 local value = tonumber(W.db.options.minimizedOutputLines) or 3
 return math.max(1, math.min(20, math.floor(value)))
end

function D:RefreshPreview()
 local limit = self:PreviewLineLimit()
 while #self.previewLines > limit do table.remove(self.previewLines, 1) end
 if not self.preview then return end
 local count = #self.previewLines
 self.previewTitle:SetText(count < self.previewCount and string.format(L.previewShowingLines, count, self.previewCount)
  or string.format(L.newOutputLines, self.previewCount))
 self.previewTitle:SetTextColor(self.previewFailed and 1 or 0.55, self.previewFailed and 0.4 or 0.76, self.previewFailed and 0.4 or 1)
 local top, rowHeight = 16 + self.previewTitle:GetStringHeight(), 17
 for index, text in ipairs(self.previewLines) do
  local row = self.previewRows[index]
  if not row then
   row = UI:Text(self.preview, '', 11); self.previewRows[index] = row
   row:SetJustifyV('TOP'); row:SetWordWrap(false)
  end
  row:ClearAllPoints(); row:SetPoint('TOPLEFT', 10, -top - (index - 1) * rowHeight)
  row:SetPoint('TOPRIGHT', -10, -top - (index - 1) * rowHeight); row:SetHeight(rowHeight)
  row:SetText(text:gsub('|', '||')); row:Show()
 end
 for index = count + 1, #self.previewRows do self.previewRows[index]:Hide() end
 self.preview:SetHeight(top + count * rowHeight + 8)
 self.previewDirty, self.previewTick = nil, 0
end

function D:ResetPreview()
 self.previewLines, self.previewCount, self.previewFailed, self.previewDirty = {}, 0, nil, nil
 self.previewAge, self.previewTick = 0, 0
 if self.preview then
  self.preview:Hide()
  for _, row in ipairs(self.previewRows) do row:Hide() end
 end
end

function D:QueueOutput(text)
 local failed = self.nextOutputError
 self.nextOutputError = nil
 if not W.db or not W.db.options.minimizedOutput or not W.minimized or not W.minibar or not W.minibar:IsShown() then return end
 local first, limit = self.previewCount == 0, self:PreviewLineLimit()
 -- Display text has already passed through Console:Format; no secret values are inspected here.
 for sourceLine in (text .. '\n'):gmatch('(.-)\n') do
  local line = sourceLine:gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', ''):gsub('||', '|')
  if #line > 180 then line = line:sub(1, 180):gsub('[\194-\244][\128-\191]*$', '') .. '…' end
  self.previewLines[#self.previewLines + 1] = line
  if #self.previewLines > limit then table.remove(self.previewLines, 1) end
  self.previewCount = self.previewCount + 1
 end
 self.previewFailed = self.previewFailed or failed
 self.previewDirty, self.previewAge = true, 0
 if not self.preview then self:BuildPreview() end
 if first then self:RefreshPreview() end
 self.preview:SetAlpha(1)
 self.preview:ClearAllPoints(); self.preview:SetPoint('TOPLEFT', W.minibar, 'BOTTOMLEFT', 0, addon.Debugger and addon.Debugger.paused and -34 or -4)
 self.preview:Show()
end

function D:BuildPreview()
 local preview = CreateFrame('Button', nil, W.minibar); self.preview = preview
 preview:SetSize(320, 55); preview:SetPoint('TOPLEFT', W.minibar, 'BOTTOMLEFT', 0, -4)
 preview:SetClampedToScreen(true)
 UI:Background(preview, { 0.07, 0.09, 0.13, 0.96 }); UI:Border(preview, { 0.25, 0.32, 0.42, 1 })
 self.previewTitle = UI:Text(preview, '', 11); self.previewTitle:SetPoint('TOPLEFT', 10, -8); self.previewTitle:SetPoint('TOPRIGHT', -10, -8)
 self.previewTitle:SetHeight(0); self.previewTitle:SetWordWrap(true)
 self.previewRows = {}
 preview:SetScript('OnClick', function() W:Show() end)
 preview:SetScript('OnUpdate', function(_, elapsed)
  if not W.minimized or not W.db.options.minimizedOutput then self:ResetPreview(); return end
  self.previewAge = (self.previewAge or 0) + elapsed
  self.previewTick = (self.previewTick or 0) + elapsed
  if self.previewDirty and self.previewTick >= 0.2 then
   self:RefreshPreview()
  end
  local fade = math.max(0, math.min(1, (self.previewAge - 4) / 1.5))
  preview:SetAlpha(1 - fade)
  preview:ClearAllPoints(); preview:SetPoint('TOPLEFT', W.minibar, 'BOTTOMLEFT', 0, -4 - (addon.Debugger and addon.Debugger.paused and 30 or 0) + fade * 8)
  if fade >= 1 then self:ResetPreview() end
 end)
 preview:SetScript('OnHide', function() preview:SetAlpha(1) end)
end
