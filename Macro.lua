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

function W:MacroText(source)
 source = self:NormalizeSource(source)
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
 local show = self.db.options.macroButton ~= false
 self.macroButton:SetShown(show)
 self.formatButton:SetPoint('RIGHT', show and self.macroButton or self.searchButton, 'LEFT', show and 0 or -2, 0)
 addon.Automation.name:SetPoint('TOPRIGHT', show and -194 or -178, -10)
 if not show and self.macroPanel then self.macroPanel:Hide() end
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
 panel:SetScript('OnEvent', updateRun)
 panel:SetScript('OnHide', function()
  panel:UnregisterEvent('PLAYER_REGEN_DISABLED')
  panel:UnregisterEvent('PLAYER_REGEN_ENABLED')
  panel.command, panel.source = nil, nil
  updateRun(panel)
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
 local panel = self.macroPanel
 self:HidePanels(panel)
 input:ClearFocus()
 if not panel then
  panel = CreateFrame('Frame', 'LuaWorkbenchMacroPreview', self.window)
  self.macroPanel = panel
  panel:SetSize(560, 210)
  panel:SetPoint('CENTER')
  panel:SetFrameLevel(self.window:GetFrameLevel() + 40)
  panel:EnableMouse(true)
  UI:Background(panel, UI.colors.panel)
  UI:Border(panel, { 0.28, 0.34, 0.43, 1 })
  local close = UI:Button(panel, 'close', _G.CLOSE, function() panel:Hide() end)
  close:SetPoint('TOPRIGHT', -6, -5)
  local title = UI:Text(panel, L.macroify, 14)
  title:SetPoint('TOPLEFT', 14, -12)
  local preview = UI:Editor(panel, '', true)
  panel.preview = preview
  preview.frame:SetPoint('TOPLEFT', 10, -38)
  preview.frame:SetPoint('BOTTOMRIGHT', -10, 10)
  preview.editBox:SetScript('OnEscapePressed', function() panel:Hide() end)
  local copy = UI:Button(preview.frame, 'copy', L.copyOutputHint, function()
   preview:SetFocus()
   preview:HighlightText()
  end)
  copy:SetPoint('TOPRIGHT', -4, -2)
  createRunButton(panel, close)
  _G.UISpecialFrames[#_G.UISpecialFrames + 1] = 'LuaWorkbenchMacroPreview'
 end
 panel.source = source
 panel:Show()
 local preview = panel.preview
 preview:SetText(text)
 local count = preview.editBox:GetNumLetters() or self:CharacterCount(text)
 local excess = count - macroLimit
 local hint = excess > 0 and L.macroOverLimit:format(excess) or L.copyOutputHint
 preview.label:SetText(count .. '/' .. macroLimit .. '  ·  ' .. hint)
 if excess > 0 then preview.label:SetTextColor(1, 0.42, 0.35)
 else preview.label:SetTextColor(0.78, 0.82, 0.9) end
 panel.command = excess <= 0 and text or nil
 panel:RegisterEvent('PLAYER_REGEN_DISABLED')
 panel:RegisterEvent('PLAYER_REGEN_ENABLED')
 updateRun(panel)
 preview.scrollFrame:SetVerticalScroll(0)
 preview:SetFocus()
 preview:HighlightText()
end
