local _, addon = ...
local W, L, UI = addon.Workspace, addon.L, addon.UI
local editor, console = addon.Query.Editor, addon.Query.Console

-- Search and cursor positions use byte offsets. Count UTF-8 characters only for display.
function W:CharacterCount(source)
 local _, count = source:gsub('[^\128-\191]', '')
 return count
end

local function singleLine(text)
 if not text:find('\n', 1, true) then return text end
 if text:sub(1, 1) ~= '[' then return (text:gsub('\\\n', '\\n')) end
 local width = #text:match('^%[=*%[')
 local body = text:sub(width + 1, -width - 1):gsub('^\n', '')
 return '"' .. body:gsub('\\', '\\\\'):gsub('"', '\\"'):gsub('\n', '\\n') .. '"'
end

-- Preserve lexical boundaries, in particular subtraction followed by unary minus,
-- numeric concatenation and a long string used as a table key.
local function separator(left, right)
 if not left then return false end
 local a, b = left:sub(-1), right:sub(1, 1)
 return (a:match('[%w_\128-\255]') and b:match('[%w_\128-\255]'))
  or (a == '.' and (b:match('[.%d]') or left:match('%d%.$') and b:match('[%a_]'))) or (b == '.' and a:match('%d'))
  or (a == '-' and b == '-') or (a == '[' and b:match('[%[=]'))
  or (a:match('[=~<>]') and b == '=')
end

function W:IsMacroSource(source, language)
 language = language or self.language
 if language == 'lua' or language == 'macro' then return language == 'macro' end
 return source:find('^%s*[/#]') ~= nil
end

local function macroName() return _G.MACRO or L.macroBuilder end

function W:UpdateLanguage()
 local macro = self:IsMacroSource(console.source or '')
 if self.toolbarMacro ~= macro then self:UpdateMacroButton() end
 local name = macro and macroName() or 'Lua'
 self.languageButton.label:SetText(self.language and name or L.addonErrorAutomatic .. ' · ' .. name)
end

function W:BuildLanguageMenu(window)
 local button = CreateFrame('Button', nil, window)
 self.languageButton = button
 button:SetSize(169, 26)
 button:SetPoint('BOTTOMRIGHT', -25, 4)
 button.label = UI:Text(button, '', 11)
 button.label:SetPoint('RIGHT', -21, 0)
 button.label:SetJustifyH('RIGHT')
 local arrow = UI:Button(button, 'dropdown', '', function() end)
 arrow:SetPoint('RIGHT'); arrow:SetWidth(16); arrow:EnableMouse(false)
 local hover = button:CreateTexture(nil, 'HIGHLIGHT')
 hover:SetAllPoints(); hover:SetColorTexture(1,1,1,0.08)
 button:SetScript('OnClick', function()
  local choices = {}
  local function option(name, value)
   choices[#choices+1] = { text=name, selected=self.language == value, action=function()
    if self.language == value or editor:IsReadOnly(console.input) then return end
    if self.macroPanel then self.macroPanel:Hide() end
    addon.Autocomplete:Hide()
    self.language, console.lastError = value, nil
    console:SetStatus(nil)
    console:ShowError()
    self:Capture()
    self:RefreshTree()
   end }
  end
  option(L.addonErrorAutomatic, nil)
  option('Lua', 'lua')
  option(macroName(), 'macro')
  self:OpenMenu(button, choices, nil, 154)
  self.contextMenu:ClearAllPoints()
  self.contextMenu:SetPoint('BOTTOMRIGHT', button, 'TOPRIGHT', 0, 3)
 end)
end

function W:MacroText(source)
 source = self:NormalizeSource(source)
 -- Language selects the Play action. Only the text determines whether it
 -- needs conversion, even when the user explicitly selected Macro.
 if self:IsMacroSource(source, 'auto') then return source end
 if self.language == 'macro' and not source:find('%S') then return '' end
 if not _G.loadstring then return nil, L.queryLuaUnavailable end
 local valid, message = _G.loadstring(source, '=LuaWorkbench')
 if not valid then return nil, message end
 local items = {}
 for _, token in ipairs(editor:ScanTokens(source)) do
  if token.kind ~= 'space' and token.kind ~= 'newline' and token.kind ~= 'comment' then
   token.line = 1
   items[#items + 1] = token
  end
 end
 if #items == 0 then return nil, L.macroEmpty end
 local boundaries = addon.DebugCompiler:StatementBoundaries(items)
 local parts, previous = {}
 for index, token in ipairs(items) do
  local text = token.kind == 'string' and singleLine(token.text) or token.text
  if boundaries and boundaries[index] then parts[#parts + 1] = ';'
  elseif separator(previous, text) or (not boundaries and previous and token.start > items[index-1].finish + 1) then
   parts[#parts + 1] = ' '
  end
  parts[#parts + 1] = text
  previous = text
 end
 local code = table.concat(parts)
 valid, message = _G.loadstring(code, '=LuaWorkbench')
 if not valid then return nil, message end
 return '/run ' .. code
end

function W:UpdateMacroButton()
 local macro = self:IsMacroSource(console.source or '')
 self.toolbarMacro = macro
 local show = not macro and self.db.options.macroButton ~= false
 self.formatButton:SetShown(not macro)
 self.runButton:SetPoint('RIGHT', macro and self.searchButton or self.formatButton, 'LEFT', -2, 0)
 self.runButton.tooltipOverride = macro and L.macroBuilder .. addon.ShortcutText('  (Ctrl+Enter)') or nil
 self.macroButton:SetShown(show)
 self.formatButton:SetPoint('RIGHT', show and self.macroButton or self.searchButton, 'LEFT', show and 0 or -2, 0)
 addon.Automation.name:SetPoint('TOPRIGHT', macro and -146 or show and -194 or -178, -10)

end

-- Blizzard_MacroUI limits MacroFrameText to 255 letters, including /run.
local macroLimit = 255
local function updateRun(panel)
 local button = panel.run
 local enabled = panel.command and not UI:InCombat() and panel:IsVisible()
 button:SetAttribute('macrotext', enabled and panel.command or nil)
 button:SetEnabled(not not enabled)
 button:SetAlpha(enabled and 1 or 0.45)
end

local function createRunButton(panel, close)
 -- The template supplies its own OnClick and combat guard. Never run the
 -- source through the editor as a fallback for a rejected macro.
 local button = CreateFrame('Button', nil, panel, 'InsecureActionButtonTemplate')
 button:RegisterForClicks('LeftButtonUp')
 button:SetAttribute('type', 'macro')
 button:SetAttribute('useOnKeyDown', false)
 local icon = UI:Button(button, 'play', L.macroRunHint, function() end, { 0.4, 0.88, 0.58, 1 })
 icon:SetPoint('LEFT'); icon:EnableMouse(false)
 local label = UI:Text(button, L.macroRun, 12)
 label:SetPoint('LEFT', 30, 0)
 button:SetSize(label:GetStringWidth() + 40, 28)
 button:SetPoint('RIGHT', close, 'LEFT', -6, 0)
 button:SetHighlightTexture('Interface\\Buttons\\WHITE8x8')
 button:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.12)
 UI:Tooltip(button, L.macroRunHint)
 panel.run = button
 panel.updateRun = updateRun
 panel:SetScript('OnEvent', function() addon.MacroBuilder:Refresh(panel) end)
 button:SetScript('PreClick', function()
  if panel.command ~= W:NormalizeSource(panel.preview:GetText()) or UI:InCombat() then button:SetAttribute('macrotext', nil) end
 end)
 panel:SetScript('OnHide', function()
  W.f5Held, panel.pendingFocus = nil, nil
  panel:UnregisterEvent('PLAYER_REGEN_DISABLED')
  panel:UnregisterEvent('PLAYER_REGEN_ENABLED')
  panel.command, panel.source = nil, nil
  updateRun(panel)
  if panel.contextMenu then panel.contextMenu:Hide() end
  panel.name:ClearFocus()
  panel.preview:ClearFocus()
 end)
end

function W:ShowMacro()
 local input = console.input
 local source = input:GetText()
 local text, message = self:MacroText(source)
 if not text then
  if self.macroPanel then self.macroPanel:Hide() end
  console:SetStatus(message, true)
  return
 end
 console.lastError = nil
 console:SetStatus(nil)
 console:ShowError()
 local panel = self.macroPanel
 self:HidePanels(panel)
 input:ClearFocus()
 if not panel then
  panel = CreateFrame('Frame', 'LuaWorkbenchMacroPreview', self.window)
  self.macroPanel = panel
  panel:SetSize(626, 396)
  panel:SetPoint('CENTER')
  panel:SetFrameLevel(self.window:GetFrameLevel() + 40)
  panel:EnableMouse(true)
  UI:Background(panel, UI.colors.panel)
  UI:Border(panel, { 0.28, 0.34, 0.43, 1 })
  local close = UI:Button(panel, 'close', _G.CLOSE, function() panel:Hide() end)
  close:SetPoint('TOPRIGHT', -6, -5)
  local title = UI:Text(panel, L.macroBuilder, 14)
  title:SetPoint('TOPLEFT', 14, -12)
  local preview = UI:Editor(panel, '', false)
  panel.preview = preview
  preview.frame:SetPoint('TOPLEFT', 10, -77)
  preview.frame:SetPoint('BOTTOMRIGHT', -10, 116)
  preview.editBox:SetScript('OnEscapePressed', function() panel:Hide() end)
  local copy = UI:Button(preview.frame, 'copy', L.copyOutputHint, function()
   preview:SetFocus()
   preview:HighlightText()
  end)
  copy:SetPoint('TOPRIGHT', -4, -2)
  createRunButton(panel, close)
  addon.MacroBuilder:Build(panel, macroLimit)
  _G.UISpecialFrames[#_G.UISpecialFrames + 1] = 'LuaWorkbenchMacroPreview'
 end
 local resume = panel.scriptId == self.current and panel.original == source and panel.initial == text
 panel.source, panel.original, panel.scriptId, panel.initial = source, source, self.current, text
 panel.converted = source:find('%S') ~= nil and not self:IsMacroSource(source, 'auto')
 panel:Show()
 local preview = panel.preview
 if not resume then
  panel.feedback = nil
  panel.name:SetText('')
  preview:SetText(text)
  preview.scrollFrame:SetVerticalScroll(0)
 end
 panel:RegisterEvent('PLAYER_REGEN_DISABLED')
 panel:RegisterEvent('PLAYER_REGEN_ENABLED')
 addon.MacroBuilder:Refresh(panel)
 -- Do not route the opening key's native character event into the preview.
 panel.pendingFocus = nil
 if self.f5Held then
  local request = {}
  panel.pendingFocus = request
  C_Timer.After(0, function()
   if panel.pendingFocus ~= request then return end
   panel.pendingFocus = nil
   if panel:IsVisible() and not panel.name:HasFocus() and not (panel.picker and panel.picker.search:HasFocus())
    and not (_G.GetCurrentKeyBoardFocus and _G.GetCurrentKeyBoardFocus()) then
    preview:SetFocus()
   end
  end)
 else
  preview:SetFocus()
 end
 if not resume then preview:SetCursorPosition(#text) end
end
