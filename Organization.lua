local _, addon = ...
local W, L = addon.Workspace, addon.L

function W:TreeRows()
 local snippets = addon.Search:SnippetRows(self.db, self.snippetSearch:GetText())
 local query = self.snippetSearch:GetText()
 local rows, folders = {}, {}
 for id, folder in pairs(self.db.folders) do folders[#folders + 1] = { id = id, name = folder.name, folder = true, matches = {} } end
 table.sort(folders, function(a, b) if a.name == b.name then return a.id < b.id end; return a.name < b.name end)
 for _, folder in ipairs(folders) do
  local children = {}
  for _, snippet in ipairs(snippets) do
   if self.db.folderBySnippet[snippet.id] == folder.id then snippet.indent = true; children[#children + 1] = snippet end
  end
  if query == '' or #children > 0 or folder.name:lower():find(query:lower(), 1, true) then
   folder.expanded = query ~= '' or not self.db.folders[folder.id].collapsed
   folder.hasChildren = #children > 0
   rows[#rows + 1] = folder
   if folder.expanded then for _, child in ipairs(children) do rows[#rows + 1] = child end end
  end
 end
 for _, snippet in ipairs(snippets) do
  if not self.db.folders[self.db.folderBySnippet[snippet.id]] then rows[#rows + 1] = snippet end
 end
 return rows
end

-- A damaged counter must still advance to a distinct decimal ID in Lua 5.1.
function W:NextSerial(value)
 if type(value) ~= 'number' or not (value >= 0 and value < 99999999999999) then return 1 end
 return math.floor(value) + 1
end

function W:NewFolder()
 self:EndRename(false)
 local id
 repeat
  self.db.folderSerial = self:NextSerial(self.db.folderSerial)
  id = 'folder' .. self.db.folderSerial
 until not self.db.folders[id]
 self.db.folders[id] = { name = L.newFolder .. ' ' .. self.db.folderSerial }
 self.selectedFolder = id
 self.snippetSearch:SetText('')
 self:RefreshTree()
 self:BeginRename(id)
 return id
end

function W:MoveSnippet(id, folder)
 self:Capture()
 self.db.folderBySnippet[id] = folder
 if folder then self.db.folders[folder].collapsed = nil end
 self:RefreshTree()
end

function W:RemoveFolder(id)
 for snippet, folder in pairs(self.db.folderBySnippet) do if folder == id then self.db.folderBySnippet[snippet] = nil end end
 self.db.folders[id] = nil
 if self.selectedFolder == id then self.selectedFolder = nil end
 self:RefreshTree()
end

function W:ShowSnippetMenu(button)
 self:EndRename(false)
 local id = button.row.id
 local entries = { { text = L.rename, action = function() self:BeginRename(id) end } }
 if button.row.folder then
  entries[#entries + 1] = { text = L.newSnippet, action = function() self.selectedFolder = id; self:New() end }
  entries[#entries + 1] = { text = L.removeFolder, action = function() self:RemoveFolder(id) end }
 else
  if self.db.snippets[id] and self:IsSnippetDirty(id) then
   entries[#entries + 1] = { text = L.revertSaved, action = function() StaticPopup_Show('LUAWORKBENCH_REVERT', nil, nil, id) end }
  end
  local destinations, folders = {}, {}
  local currentFolder = self.db.folderBySnippet[id]
  if currentFolder then destinations[#destinations + 1] = { text = L.rootFolder, action = function() self:MoveSnippet(id, nil) end } end
  for folderID, folder in pairs(self.db.folders) do
   if folderID ~= currentFolder then folders[#folders + 1] = { id = folderID, name = folder.name } end
  end
  table.sort(folders, function(a, b) return a.name < b.name end)
  for _, folder in ipairs(folders) do
   local target = folder.id
   destinations[#destinations + 1] = { text = folder.name, action = function() self:MoveSnippet(id, target) end }
  end
  if #destinations > 0 then
   entries[#entries + 1] = { text = L.moveTo, action = function() self:OpenMenu(button, destinations) end }
  end
  entries[#entries + 1] = { text = L.delete, action = function() self:Select(id); StaticPopup_Show('LUAWORKBENCH_DELETE', nil, nil, id) end }
 end
 self:OpenMenu(button, entries)
end

function W:PruneBreakpoints()
 local db, debugger = self.db, addon.Debugger
 if not debugger or type(db.debugBreakpoints) ~= 'table' then return end
 for id, record in pairs(db.debugBreakpoints) do
  if not db.drafts[id] then
   local saved = db.snippets[id]
   if not saved then
    debugger:RemoveBreakpoints(id)
   elseif db.options.restoreDrafts == false and type(record) == 'table' and type(saved.source) == 'string' then
    -- Keep valid points, but never archive the discarded edit as their source.
    local source = self:NormalizeSource(saved.source)
    if record.source ~= source then debugger:GetBreakpoints(id, source) end
   end
  end
 end
end

function W:DiscardSessionDrafts()
 for id in pairs(self.db.drafts) do
  if not self.db.snippets[id] then
   self.db.folderBySnippet[id], self.db.clearOnRun[id], self.db.autoRun[id], self.db.helperModules[id] = nil, nil, nil, nil
  end
 end
 self.db.drafts = {}
 self:PruneBreakpoints()
 if not self.db.snippets[self.db.selected] then self.db.selected = nil end
end

function W:RevertSaved(id)
 local saved = self.db.snippets[id]
 if not saved then return end
 self:EndRename(false)
 self.db.drafts[id] = { name = saved.name, source = saved.source, language = saved.language }
 if self.current == id then
  -- Do not recapture the current editor over the restored snapshot in Select.
  self.current = nil
  self:Select(id)
 else
  self:RefreshTree()
 end
end

StaticPopupDialogs.LUAWORKBENCH_REVERT = {
 text = L.confirmRevert,
 button1 = _G.ACCEPT, button2 = _G.CANCEL,
 OnAccept = function(_, id) W:RevertSaved(id) end,
 timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}
