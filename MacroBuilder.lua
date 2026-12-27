local _, addon = ...
local W, L, UI = addon.Workspace, addon.L, addon.UI
local B = {}
addon.MacroBuilder = B

-- Focus can move from the source editor to any builder field before F5 is released.
local function releaseShortcut(_, key)
 if key == 'F5' then W.f5Held = nil end
end

local commands = { '#showtooltip', '#show', '/cast', '/castsequence', '/castrandom', '/use', '/stopcasting',
 '/cancelaura', '/cancelform', '/startattack', '/stopattack', '/target', '/targetenemy', '/targetlasttarget',
 '/focus', '/clearfocus', '/assist', '/petattack', '/petfollow', '/equip', '/equipset', '/run', '/script' }
local known = {}
for _, name in ipairs(commands) do known[name] = true end
local conditions = { '@mouseover', '@focus', '@player', '@target', '@cursor', 'mod:shift', 'mod:ctrl', 'mod:alt',
 'nomod', 'help', 'harm', 'exists', 'nodead', 'dead', 'combat', 'nocombat', 'stealth', 'mounted' }
local templates = { '/cast [@mouseover,help,nodead][] ', '/cast [@focus,harm,nodead][] ',
 '/cast [mod:shift,@player][] ', '/cast [@cursor] ', '/castsequence reset=combat ', '/stopcasting\n/cast ' }

-- Check structure only. Blizzard resolves localized commands, targets and spells.
local function problem(text)
 local n, warning = 0
 for line in (text .. '\n'):gmatch('(.-)\n') do
  n = n + 1
  local command, args = line:match('^%s*(%S+)%s*(.*)$')
  if command then
   command = command:lower()
   if not command:match('^[/#].') then return L.macroLine:format(n) end
   if command == '/run' or command == '/script' then
    if args == '' or (_G.loadstring and not _G.loadstring(args, '=LuaWorkbench')) then return L.macroLine:format(n) end
   elseif command == '/cast' or command == '/castsequence' or command == '/use' or command == '/castrandom' then
    local rest = args:gsub('%b[]', ''):match('^%s*(.-)%s*$')
    if rest == '' or rest:find('[%[%]]') or args:find('%[[^%]]*%[') or args:find('%[%s*,')
     or args:find(',%s*%]') or rest:match('^reset=%S*$') then return L.macroLine:format(n) end
   elseif not known[command] and command:sub(1,1) == '/' then
    warning = warning or L.macroUnknown:format(n)
   end
  end
 end
 return nil, warning
end

local function spells()
 local list, seen = {}, {}
 local book, bank = _G.C_SpellBook, _G.Enum and _G.Enum.SpellBookSpellBank
 if not book or not bank or not _G.Enum.SpellBookItemType or not book.GetNumSpellBookSkillLines
  or not book.GetSpellBookSkillLineInfo or not book.GetSpellBookItemInfo then return list end
 for i = 1, book.GetNumSpellBookSkillLines() do
  local line = book.GetSpellBookSkillLineInfo(i)
  if line then
   for slot = line.itemIndexOffset + 1, line.itemIndexOffset + line.numSpellBookItems do
    local info = book.GetSpellBookItemInfo(slot, bank.Player)
    if info and info.itemType == _G.Enum.SpellBookItemType.Spell and not info.isPassive and info.name
     and info.name ~= '' and not seen[info.name] then
     seen[info.name] = true
     local id = info.spellID or info.actionID
     list[#list+1] = { name=info.name, key=info.name:lower(), slot=slot, bank=bank.Player, id=id, icon=info.iconID or 134400 }
    end
   end
  end
 end
 table.sort(list,function(a,b) return a.key < b.key end)
 return list
end

local function current(p)
 local text = p.preview:GetText()
 local at = p.preview.editBox:GetCursorPosition()
 local before = text:sub(1, at)
 local start = before:match('.*\n()') or 1
 local finish = (text:find('\n', at + 1, true) or (#text + 1)) - 1
 return text, at, start, finish, text:sub(start, finish)
end

local function replace(p, text, pos)
 p.preview:SetText(text)
 p.preview:SetFocus()
 p.preview:SetCursorPosition(pos)
 B:Refresh(p)
end

local groupKey = { dead='life', nodead='life', help='relation', harm='relation', combat='battle', nocombat='battle' }
local function conditionKey(part)
 if part:sub(1,1) == '@' or part:match('^target=') then return 'unit' end
 if part:match('^mod:') or part == 'nomod' then return 'modifier' end
 return groupKey[part] or part
end

local function insert(p, kind, value)
 local text, at, start, finish, line = current(p)
 local head, tail = text:sub(1,start-1), text:sub(finish+1)
 if kind == 'command' then
  local args = line:match('^%s*[/#]%S*%s*(.*)') or line
  local prefix = head .. value .. ' '
  replace(p, prefix .. args .. tail, #prefix)
 elseif kind == 'template' then
  local prefix = text:match('^%s*$') and '#showtooltip\n' or head .. (line:match('%S') and line .. '\n' or '')
  replace(p, prefix .. value .. tail, #prefix + #value)
 elseif kind == 'condition' then
  local cmd, args = line:match('^%s*(/%S+)%s*(.*)')
  if not cmd or cmd == '/run' or cmd == '/script' then
   if line:match('%S') then head = head .. line .. '\n' end
   cmd, args = '/cast', ''
  end
  local group, rest = args:match('^%[([^%]]*)%]%s*(.*)')
  local result = {}
  for part in (group or ''):gmatch('[^,%s]+') do
   if conditionKey(part) ~= conditionKey(value) then result[#result+1] = part end
  end
  if conditionKey(value) == 'unit' then table.insert(result, 1, value) else result[#result+1] = value end
  local prefix = head .. cmd .. ' [' .. table.concat(result, ',') .. ']'
  local body = rest or args
  local updated = prefix .. (body:sub(1,1) == '[' and '' or ' ') .. body
  replace(p, updated .. tail, #updated)
 else
  local prefix = text:sub(1,at)
  local cmd, args = line:match('^%s*(/%S+)%s*(.*)')
  cmd = cmd and cmd:lower()
  if not line:match('%S') then prefix = head .. '/cast '; at = finish
  elseif not cmd or cmd == '/run' or cmd == '/script' then
   prefix = head .. line .. '\n/cast '; at = finish
  elseif at == finish then
   -- Keep finished casts intact and append sequence entries with a comma.
   local last = args:match('([^;]*)$'):gsub('%b[]',''):match('^%s*(.-)%s*$')
   if (cmd == '/cast' or cmd == '/use') and last ~= '' then
    prefix = prefix .. '\n/cast '
   elseif (cmd == '/castsequence' or cmd == '/castrandom') and last ~= '' and
    not last:match('^reset=%S*$') and not last:match(',$') then
    prefix = prefix .. ', '
   elseif not prefix:match('%s$') then prefix = prefix .. ' ' end
  elseif not prefix:match('%s$') then prefix = prefix .. ' ' end
  replace(p, prefix .. value .. text:sub(at+1), #prefix+#value)
 end
end

-- Keep the macro visible while browsing. Use the same spell cursor as Blizzard.
local function layoutPreview(p)
 local bottom = p.saveToggle:GetChecked() and 116 or 80
 local picker = p.picker
 p.preview.frame:SetPoint('BOTTOMRIGHT',picker and picker:IsShown() and -260 or -10,bottom)
 if picker then picker:SetPoint('BOTTOMRIGHT',-10,bottom) end
end

local function buildSpellPicker(p)
 local picker = CreateFrame('Frame',nil,p)
 p.picker = picker
 picker:SetPoint('TOPRIGHT',-10,-77)
 picker:SetWidth(243)
 picker:EnableMouse(true)
 UI:Background(picker,UI.colors.background)
 local search = CreateFrame('EditBox',nil,picker)
 picker.search = search
 search:SetScript('OnKeyUp',releaseShortcut)
 search:SetPoint('TOPLEFT',6,-6); search:SetSize(231,26)
 search:SetAutoFocus(false); search:SetFontObject(ChatFontNormal)
 search:SetTextInsets(7,28,0,0); search:SetJustifyH('LEFT')
 UI:Background(search,UI.colors.hover)
 local hint = UI:Text(search,L.macroSearch,11)
 hint:SetPoint('LEFT',8,0); hint:SetTextColor(0.6,0.65,0.73)
 local scroll = UI:Scroll(picker)
 scroll:SetPoint('TOPLEFT',6,-37); scroll:SetPoint('BOTTOMRIGHT',-18,6)
 local content = CreateFrame('Frame',nil,scroll)
 content:SetSize(219,1); scroll:SetScrollChild(content)
 local empty = UI:Text(picker,L.noResults,12)
 empty:SetPoint('CENTER',0,-12)
 local rows = {}
 picker.rows = rows
 local function choose(spell)
  if not spell or not p:IsVisible() then return end
  insert(p,'spell',spell.name)
 end
 local function rowAt(i)
  if rows[i] then return rows[i] end
  local row = CreateFrame('Button',nil,content)
  rows[i] = row
  row:SetSize(219,32); row:SetPoint('TOPLEFT',0,-(i-1)*32)
  local hover = row:CreateTexture(nil,'HIGHLIGHT')
  hover:SetAllPoints(); hover:SetColorTexture(0.25,0.55,0.9,0.24)
  row.icon = row:CreateTexture(nil,'ARTWORK')
  row.icon:SetSize(26,26); row.icon:SetPoint('LEFT',2,0)
  row.icon:SetTexCoord(0.07,0.93,0.07,0.93)
  row.label = UI:Text(row,'',12)
  row.label:SetPoint('LEFT',35,0); row.label:SetPoint('RIGHT',-3,0); row.label:SetWordWrap(false)
  row:SetScript('OnEnter',function(self)
   GameTooltip:SetOwner(self,'ANCHOR_RIGHT')
   GameTooltip:SetText(self.spell.name)
   if self.spell.id then GameTooltip:AddLine('ID '..self.spell.id) end
   GameTooltip:AddLine(L.macroDrag,0.65,0.8,1,true); GameTooltip:Show()
  end)
  local function leave(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end
  row:SetScript('OnLeave',leave); row:SetScript('OnHide',leave)
  row:SetScript('OnClick',function(self) choose(self.spell) end)
  row:RegisterForDrag('LeftButton')
  row:SetScript('OnDragStart',function(self)
   local book, spell = _G.C_SpellBook, self.spell
   if not spell or not book or not book.PickupSpellBookItem or not _G.GetCursorInfo or _G.GetCursorInfo() then return end
   -- Talents or specialization can change while the picker is open.
   local info = book.GetSpellBookItemInfo(spell.slot,spell.bank)
   if not info or info.name ~= spell.name or (info.spellID or info.actionID) ~= spell.id then return end
   leave(self)
   book.PickupSpellBookItem(spell.slot,spell.bank)
  end)
  return row
 end
 local function filter()
  local query = search:GetText():match('^%s*(.-)%s*$'):lower()
  hint:SetShown(search:GetText()=='')
  local count = 0
  for _,spell in ipairs(picker.list or {}) do
   if spell.key:find(query,1,true) or tostring(spell.id or '') == query then
    count = count+1
    local row = rowAt(count)
    row.spell = spell
    row.label:SetText(spell.name); row.icon:SetTexture(spell.icon); row:Show()
   end
  end
  for i=count+1,#rows do rows[i].spell=nil; rows[i]:Hide() end
  content:SetHeight(math.max(1,count*32))
  scroll:UpdateScrollChildRect(); scroll:SetVerticalScroll(0)
  empty:SetShown(count==0)
 end
 search:SetScript('OnTextChanged',filter)
 search:SetScript('OnEnterPressed',function() if rows[1] then choose(rows[1].spell) end end)
 search:SetScript('OnEscapePressed',function() picker:Hide(); p.preview:SetFocus() end)
 UI:SearchClear(search,filter)
 picker:SetScript('OnShow',function()
  layoutPreview(p)
  p.spells.active:Show()
  picker:RegisterEvent('SPELLS_CHANGED')
  picker.list = spells()
  search:SetText(''); filter(); search:SetFocus()
 end)
 picker:SetScript('OnEvent',function() picker.list = spells(); filter() end)
 picker:SetScript('OnHide',function()
  p.spells.active:Hide()
  picker:UnregisterEvent('SPELLS_CHANGED')
  search:ClearFocus()
  layoutPreview(p)
 end)
 picker:Hide()
 return picker
end

-- Accept a spell carried from Blizzard's spellbook even with our picker closed.
local function receiveSpell(p)
 if not p:IsVisible() or not _G.GetCursorInfo or not _G.ClearCursor then return end
 local kind, slot, bank, id = _G.GetCursorInfo()
 if kind ~= 'spell' then return end
 local name
 if id and _G.C_Spell and _G.C_Spell.GetSpellName then name = _G.C_Spell.GetSpellName(id) end
 if not id and type(slot)=='number' and type(bank)=='number' and _G.C_SpellBook and _G.C_SpellBook.GetSpellBookItemInfo then
  local info = _G.C_SpellBook.GetSpellBookItemInfo(slot,bank)
  name = info and info.name
 end
 if not name or name=='' then return end
 insert(p,'spell',name)
 _G.ClearCursor()
end

local function menu(p, owner, kind, values)
 if p.picker then p.picker:Hide() end
 if p.contextMenu and p.contextMenu.toggleOwner == owner then p.contextMenu:Hide(); return end
 if p.contextMenu then p.contextMenu:Hide() end
 local entries = {}
 for _, value in ipairs(values) do
  local choice = value
  entries[#entries+1] = { text = choice:gsub('\n','  →  '), action = function() insert(p, kind, choice) end }
 end
 if #entries == 0 then p.status:SetText(L.noResults); return end
 local first = not p.contextMenu
 W:OpenMenu(owner, entries, p, 156)
 if first then
  p.contextMenu:HookScript('OnHide',function(frame)
   if frame.toggleOwner then frame.toggleOwner.active:Hide(); frame.toggleOwner = nil end
  end)
 end
 p.contextMenu.toggleOwner = owner
 owner.active:Show()
 p.contextMenu:ClearAllPoints()
 p.contextMenu:SetPoint('TOPLEFT', owner, 'BOTTOMLEFT', 0, -2)
end

function B:Complete(text, at, limit)
 local before = text:sub(1, at)
 local prefix = before:match('^%s*([/#]%a*)$') or before:match('\n[ \t]*([/#]%a*)$')
 if not prefix then return {} end
 prefix = prefix:lower()
 local items = {}
 for _, command in ipairs(commands) do
  if command:sub(1,#prefix) == prefix and command ~= prefix then
   items[#items+1] = { name=command, kind='keyword' }
   if #items == limit then break end
  end
 end
 return items, at-#prefix
end

local function suggest(p)
 local items = B:Complete(p.preview.editBox:GetText(), p.preview.editBox:GetCursorPosition(), #p.suggestions)
 for i, button in ipairs(p.suggestions) do
  button.value = items[i] and items[i].name
  if button.value then button.label:SetText(button.value) end
  button:SetShown(button.value ~= nil)
 end
end

function B:Refresh(p)
 if not p:IsVisible() then return end
 local text = W:NormalizeSource(p.preview:GetText())
 local count = W:CharacterCount(text)
 local excess = count - p.limit
 local issue, warning
 if excess <= 0 then issue, warning = problem(text) end
 local empty = not text:find('%S')
 local message = excess > 0 and L.macroOverLimit:format(excess) or issue or warning
 p.preview.label:SetText(count .. '/' .. p.limit .. '  ·  ' .. (message or L.copyOutputHint))
 if message then p.preview.label:SetTextColor(1, 0.53, 0.35)
 else p.preview.label:SetTextColor(0.78, 0.82, 0.9) end
 p.command = not empty and not issue and excess <= 0 and text or nil
 p.updateRun(p)
 local combat = UI:InCombat()
 local canSave = p.saveToggle:GetChecked() and p.command and not combat and p.name:GetText():find('%S') and _G.CreateMacro and _G.GetMacroIndexByName
 local canApply = not empty and not addon.Query.Editor:IsReadOnly(addon.Query.Console.input)
 p.apply:SetEnabled(canApply)
 p.apply:SetAlpha(canApply and 1 or 0.5)
 p.apply.label:SetText(p.converted and L.newSnippet or L.macroApply)
 p.save:SetEnabled(not not canSave)
 p.save:SetAlpha(canSave and 1 or 0.5)
 p.status:SetText(combat and (_G.ERR_NOT_IN_COMBAT or L.macroRunHint) or p.feedback or '')
 suggest(p)
end

local function save(p)
 B:Refresh(p)
 if not p:IsVisible() or not p.saveToggle:GetChecked() or not p.command or UI:InCombat() then return end
 local name = p.name:GetText():match('^%s*(.-)%s*$')
 if name == '' or name:find('["|%c]') or not _G.CreateMacro or not _G.GetMacroIndexByName then
  p.status:SetText(L.macroFailure); return
 end
 local ok, existing = pcall(_G.GetMacroIndexByName, name)
 if not ok or (existing and existing > 0) then p.status:SetText(L.macroFailure); return end
 local made, index = pcall(_G.CreateMacro, name, 134400, p.command, p.character)
 if made and type(index)=='number' and index > 0 then
  p.name:SetText('')
  p.feedback = L.macroSaved:format(name)
  p.status:SetText(p.feedback)
 else p.status:SetText(L.macroFailure) end
end

local function action(p, text, x, y, width, callback)
 local button = CreateFrame('Button', nil, p)
 button:SetPoint('TOPLEFT', x, -y); button:SetSize(width, 28)
 UI:Background(button, UI.colors.hover)
 button.label = UI:Text(button, text, 11)
 button.label:SetPoint('LEFT', 4, 0); button.label:SetPoint('RIGHT', -4, 0)
 button.label:SetJustifyH('CENTER')
 local hover = button:CreateTexture(nil, 'HIGHLIGHT')
 hover:SetAllPoints(); hover:SetColorTexture(1,1,1,0.12)
 button:SetScript('OnClick', callback)
 return button
end

local function markActive(button, pickerPanel)
 local active = CreateFrame('Frame',nil,button)
 active:SetAllPoints()
 active:EnableMouse(false)
 local fill = button:CreateTexture(nil,'BORDER')
 fill:SetAllPoints()
 fill:SetColorTexture(0.13,0.29,0.48,1)
 active:SetScript('OnShow',function() fill:Show(); button.label:SetTextColor(1,1,1) end)
 active:SetScript('OnHide',function() fill:Hide(); button.label:SetTextColor(0.78,0.82,0.9) end)
 fill:Hide()
 active:Hide()
 button.active = active
 local line = active:CreateTexture(nil,'ARTWORK')
 line:SetPoint('BOTTOMLEFT'); line:SetPoint('BOTTOMRIGHT'); line:SetHeight(2)
 line:SetColorTexture(unpack(UI.colors.accent))
 if pickerPanel then
  local close = UI:Button(active,'close',_G.CLOSE,function() pickerPanel.picker:Hide() end)
  close:SetSize(22,24); close:SetPoint('RIGHT',-2,0)
  button.closePicker = close
 end
end

function B:Build(p, limit)
 p.limit, p.suggestions, p.character = limit, {}, false
 p.preview.editBox:SetJustifyH('LEFT')
 p.apply = action(p,L.macroApply,466,357,150,function()
  local input, editor = addon.Query.Console.input, addon.Query.Editor
  if W.current ~= p.scriptId or input:GetText() ~= p.original or editor:IsReadOnly(input) then return end
  local text = W:NormalizeSource(p.preview:GetText())
  if not text:find('%S') then return end
  local new = p.converted
  p:Hide()
  if new then
   W:New()
   W:EndRename(false)
   W.language = 'macro'
  end
  editor:SetSource(input, text, #text)
  input:SetFocus()
 end)
 p.commands = action(p,L.macroCommands,10,42,146,function(b) menu(p,b,'command',commands) end)
 p.conditions = action(p,L.macroConditions,163,42,146,function(b) menu(p,b,'condition',conditions) end)
 p.spells = action(p,L.macroSpells,316,42,146,function()
  if p.contextMenu then p.contextMenu:Hide() end
  local picker = p.picker or buildSpellPicker(p)
  picker:SetShown(not picker:IsShown())
 end)
 local function drop() receiveSpell(p) end
 p.preview.editBox:SetScript('OnReceiveDrag',drop)
 p.preview.scrollFrame:SetScript('OnReceiveDrag',drop)
 p.preview.frame:SetScript('OnReceiveDrag',drop)
 p:HookScript('OnHide',function() if p.picker then p.picker:Hide() end end)
 p.templates = action(p,L.macroTemplates,469,42,147,function(b) menu(p,b,'template',templates) end)
 markActive(p.spells,p)
 for _,button in ipairs({p.commands,p.conditions,p.templates}) do markActive(button) end
 for i=1,4 do
  local button = action(p,'',0,0,146,function(b) insert(p,'command',b.value) end)
  button:ClearAllPoints()
  button:SetPoint('TOPLEFT',p.preview.frame,'BOTTOMLEFT',(i-1)*153,-4)
  p.suggestions[i] = button
 end
 local label = UI:Text(p, _G.NAME or L.textSnippetName, 11)
 label:SetPoint('TOPLEFT',12,-328)
 p.name = CreateFrame('EditBox',nil,p)
 p.name:SetPoint('TOPLEFT',80,-320); p.name:SetSize(220,28)
 p.name:SetAutoFocus(false); p.name:SetFontObject(ChatFontNormal)
 p.name:SetTextInsets(7,7,0,0); p.name:SetMaxLetters(16); p.name:SetCountInvisibleLetters(true)
 UI:Background(p.name,UI.colors.hover)
 p.name:SetScript('OnKeyUp',releaseShortcut)
 p.preview.editBox:SetScript('OnKeyUp',releaseShortcut)
 p.name:SetScript('OnEscapePressed',function(box) box:ClearFocus() end)
 p.scope = action(p,L.macroAccount,308,320,150,function(b)
  p.character = not p.character
  b.label:SetText(p.character and L.macroCharacter or L.macroAccount)
 end)
 p.save = action(p,L.macroCreate,466,320,150,function() save(p) end)
 UI:Tooltip(p.save,L.macroCreate)
 p.status = UI:Text(p,'',11)
 local function toggleSave(button)
  local show = not not button:GetChecked()
  if not show then p.name:ClearFocus() end
  label:SetShown(show)
  p.name:SetShown(show)
  p.scope:SetShown(show)
  p.save:SetShown(show)
  layoutPreview(p)
  self:Refresh(p)
 end
 p.saveToggle = UI:Check(p,L.macroSave,toggleSave)
 p.saveToggle:SetPoint('TOPLEFT',12,-359)
 p.saveToggle:SetWidth(34+p.saveToggle.label:GetStringWidth())
 p.status:SetPoint('LEFT',p.saveToggle,'RIGHT',8,0)
 p.status:SetPoint('RIGHT',p.apply,'LEFT',-8,0)
 p:HookScript('OnHide',function() p.saveToggle:SetChecked(false); toggleSave(p.saveToggle) end)
 toggleSave(p.saveToggle)
 p.name:SetScript('OnTextChanged',function() self:Refresh(p) end)
 p.preview.changed = function() p.feedback = nil; self:Refresh(p) end
 p.preview.editBox:HookScript('OnCursorChanged',function() if p:IsVisible() then suggest(p) end end)
 p.preview.editBox:SetScript('OnTabPressed',function()
  local first = p.suggestions[1]
  if first:IsShown() then insert(p,'command',first.value) end
 end)
end
