local _, addon = ...
local W, UI, L, Console = addon.Workspace, addon.UI, addon.L, addon.Query.Console
local D = { errors = {}, previewLines = {}, previewCount = 0 }
addon.Diagnostics = D

-- Only script errors cross this boundary. The editor owns the list and keeps
-- its own viewer available when the optional display cannot handle a request.
local function ready(api)
 if type(api) ~= 'table' or api.version ~= 1 then return false end
 local ok, available = pcall(api.IsReady, api)
 return ok and available
end

local function call(method, ...)
 local api = D.display
 if not ready(api) then return end
 local ok, result = pcall(api[method], api, ...)
 if ok then return result end
end

function D:InitializeAddonErrors()
 local api = _G.LuaWorkbenchDiagnostics
 if self.display == api or not ready(api) then return end
 local ok, registered = pcall(api.RegisterEditor, api, {
  errors = self.errors,
  badge = function() self:UpdateBadge() end,
  remember = function(mode, save, revision, saveRevision)
   -- Replay only a known decision if Diagnostics is disabled next login.
   W.db.captureDecision = { mode = mode, save = save, revision = revision, saveRevision = saveRevision }
  end,
 })
 if ok and registered ~= false then
  self.display = api
  if self.panel then self.panel:Hide() end
  if self.developerButtons then self:BindTaintButton() end
  self:UpdateBadge()
 end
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
 call('ScriptChanged')
 if self.panel and self.panel:IsShown() and not self.refreshPending then
  self.refreshPending = true
  C_Timer.After(0.2, function()
   self.refreshPending = nil
   if self.panel:IsShown() then self:RefreshErrors() end
  end)
 end
end

function D:ClearErrors()
 for i = #self.errors, 1, -1 do self.errors[i] = nil end
 self.selected = nil
 self:UpdateBadge()
 self:RefreshErrors()
 call('ScriptChanged')
end

function D:ErrorCount()
 local count = call('AddonCount')
 return #self.errors + (type(count) == 'number' and count or 0)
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

function D:BindTaintButton()
 if not ready(self.display) or self.taintButton then return end
 local parent, anchor = self.developerParent, self.errorButton
 local taint = UI:Button(parent, '', 'taintLog  (/le taint)\n' .. L.taintHelp .. '\n\n' .. L.blockMonitor .. '  (/le blocks)\n' .. L.blockHelp, function() call('OpenTaintMenu', self.taintButton) end)
 self.taintButton = taint
 taint:SetPoint('RIGHT', anchor, 'LEFT', -3, 0)
 taint:SetWidth(58)
 taint.label = UI:Text(taint, '', 11)
 taint.label:SetPoint('CENTER')
 taint.active = UI:Background(taint, { 0.26, 0.19, 0.09, 1 })
 taint.monitor = UI:Background(taint, UI.colors.accent)
 taint.monitor:ClearAllPoints()
 taint.monitor:SetPoint('BOTTOMLEFT', 2, 0); taint.monitor:SetPoint('BOTTOMRIGHT', -2, 0); taint.monitor:SetHeight(2)
 taint.monitor:Hide()
 taint:HookScript('OnHide', function() if taint.contextMenu then taint.contextMenu:Hide() end end)
 taint:HookScript('OnShow', function() call('RefreshTaint') end)
 call('BindTaintButton', taint)
 local first = self.developerButtons.inspector
 first:ClearAllPoints()
 first:SetPoint('RIGHT', taint, 'LEFT', -3, 0)
end

function D:BuildDeveloperButtons(parent, anchor)
 self.developerParent = parent
 self.developerButtons, self.developerHooks = {}, {}
 for _, kind in ipairs({ 'inspector', 'tableInspect', 'eventTrace', 'frameStack' }) do
  local button = UI:Button(parent, kind, L[kind .. 'Tool'], function() self:ToggleDeveloperTool(kind) end)
  button:SetPoint('RIGHT', anchor, 'LEFT', -3, 0)
  button.active = UI:Background(button, { 0.08, 0.25, 0.14, 1 })
  button.active:Hide()
  self.developerButtons[kind], anchor = button, button
 end
 self:BindTaintButton()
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

local function tint(color, text)
 return '|cff' .. color .. text .. '|r'
end

local traceLine = addon.TraceLine

function D:DrawErrorRows()
 local errors = self.errors
 local scroll = self.panel.errorList
 local first = math.floor(scroll:GetVerticalScroll() / 26) + 1
 local visible = math.min(math.ceil(scroll:GetHeight() / 26) + 1, #errors - first + 1)
 for slot = 1, visible do
  local index = first + slot - 1
  local entry = errors[index]
  local row = self.rows[slot]
  if not row then
   row = CreateFrame('Button', nil, self.content); row:SetHeight(24)
   row.label = UI:Text(row, '', 11); row.label:SetPoint('LEFT', 6, 0); row.label:SetPoint('RIGHT', -6, 0); row.label:SetWordWrap(false)
   row.background = UI:Background(row)
   row:SetScript('OnClick', function() self.selected = row.entry; self:RefreshErrors() end)
   self.rows[slot] = row
  end
  row.entry = entry
  local label = entry.time .. '  ' .. entry.name .. '  [' .. (entry.event or L.manualRun) .. ']  ×' .. entry.count
  row.label:SetText((label:gsub('|', '||')))
  row:SetPoint('TOPLEFT', 0, -(index - 1) * 26); row:SetPoint('TOPRIGHT', 0, -(index - 1) * 26)
  row.background:SetColorTexture(unpack(self.selected == entry and { 0.12, 0.24, 0.38, 1 } or UI.colors.panel))
  row:Show()
 end
 for index = math.max(1, visible + 1), #self.rows do
  self.rows[index].entry = nil
  self.rows[index]:Hide()
 end
end

function D:RefreshErrors()
 if not self.panel then return end
 local previous = self.displayedEntry
 local offset = self.detail.scrollFrame:GetVerticalScroll()
 local found = false
 for _, entry in ipairs(self.errors) do if entry == self.selected then found = true; break end end
 if not found then self.selected = self.errors[1] end
 self.content:SetHeight(math.max(1, #self.errors * 26))
 self:DrawErrorRows()
 local entry = self.selected
 -- New failures should not reset a selection in an unrelated report.
 if entry and entry == previous and entry.count == self.displayedCount then return end
 if entry ~= previous then self.detail:ClearFocus() end
 if entry then
  local header = entry.name .. '\n' .. entry.time .. '  [' .. (entry.event or L.manualRun) .. ']  ×' .. entry.count
  local message = entry.message:gsub('|', '||')
  local report = tint('9aacc4', header:gsub('|', '||')) .. '\n\n' .. message:gsub('[^\r\n]+', function(line) return traceLine(line, true) end)
  if entry.stack then report = report .. '\n\n' .. entry.stack:gsub('|', '||'):gsub('[^\r\n]+', traceLine) end
  self.detail:SetText(addon.ReportText(report))
 else
  self.detail:SetText(L.noSessionErrors)
 end
 self.displayedEntry, self.displayedCount = entry, entry and entry.count
 self.detail.scrollFrame:SetVerticalScroll(previous == entry and offset or 0)
end

function D:ShowErrors(errorID, latest, blocks)
 if not self.display then self:InitializeAddonErrors() end
 if call('ShowErrors', errorID, latest, blocks) then return end
 if blocks then
  if _G.UIErrorsFrame then _G.UIErrorsFrame:AddMessage(L.developerToolUnavailable, 1, 0.3, 0.3) end
  return
 end
 if not latest and self.panel and self.panel:IsVisible() then self.panel:Hide(); return end
 W:Initialize()
 if not self.panel then self:BuildErrors() end
 if latest then self.selected = self.errors[1] end
 self.panel.errorList:SetVerticalScroll(0)
 self.panel:Show()
 self.panel:Raise()
 self:RefreshErrors()
end

function D:BuildErrors()
 local panel = CreateFrame('Frame', 'LuaWorkbenchScriptErrors', UIParent)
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
 _G.UISpecialFrames[#_G.UISpecialFrames + 1] = 'LuaWorkbenchScriptErrors'
 local title = UI:Text(panel, 'LuaWorkbench  ·  ' .. L.scriptErrors, 13)
 title:SetPoint('TOPLEFT', 12, -10); title:SetWordWrap(false)
 local close = UI:Button(panel, 'close', _G.CLOSE, function() panel:Hide() end); close:SetPoint('TOPRIGHT', -3, -2)
 panel.clearErrors = UI:Action(panel, 'clear', L.clearOutputAction, L.errorHistoryHelp, function() self:ClearErrors() end)
 panel.clearErrors:SetPoint('RIGHT', close, 'LEFT', -4, 0)
 panel.clearErrors:SetFrameLevel(panel.dragHandle:GetFrameLevel() + 1)
 title:SetPoint('TOPRIGHT', panel.clearErrors, 'TOPLEFT', -6, -8)
 local scroll = UI:Scroll(panel); panel.errorList = scroll
 scroll:SetPoint('TOPLEFT', 16, -40)
 scroll:SetPoint('TOPRIGHT', -28, -40)
 local function sizeList(_, _, height)
  scroll:SetHeight(26 * math.max(2, math.min(7, math.floor(height / 120))))
 end
 panel:SetScript('OnSizeChanged', sizeList)
 sizeList(panel, panel:GetWidth(), panel:GetHeight())
 self.content = CreateFrame('Frame', nil, scroll); self.content:SetSize(math.max(1, panel:GetWidth() - 44), 1); scroll:SetScrollChild(self.content)
 self.rows = {}
 scroll:SetScript('OnSizeChanged', function(_, width) self.content:SetWidth(width); self:DrawErrorRows() end)
 scroll:HookScript('OnVerticalScroll', function() self:DrawErrorRows() end)
 self.detail = UI:Editor(panel, L.errorDetails, true)
 self.detail.label:SetHeight(18); self.detail.label:SetWordWrap(false)
 panel:HookScript('OnHide', function() self.detail:ClearFocus() end)
 local copy = UI:Action(self.detail.frame, 'copy', L.copyOutputAction, L.copyOutputHint, function() self.detail:SetFocus(); self.detail:HighlightText() end)
 panel.copyError = copy
 copy:SetPoint('TOPRIGHT', -8, -2)
 self.detail.frame:SetPoint('TOPLEFT', panel.errorList, 'BOTTOMLEFT', -4, -8)
 self.detail.frame:SetPoint('BOTTOMRIGHT', -12, 16)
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
