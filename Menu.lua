local _, addon = ...
local W, UI = addon.Workspace, addon.UI

function W:OpenMenu(owner, entries, parent, minWidth)
 local host = parent or self
 if not host.contextMenu then
  local menu = CreateFrame('Frame', nil, parent or self.window)
  host.contextMenu = menu
  menu:SetFrameStrata('TOOLTIP'); menu:SetClampedToScreen(true); menu:EnableMouse(true)
  UI:Background(menu, { 0.12, 0.14, 0.18, 1 })
  menu.scroll = UI:Scroll(menu)
  menu.scroll:SetPoint('TOPLEFT', 4, -4); menu.scroll:SetPoint('BOTTOMRIGHT', -15, 4)
  menu.content = CreateFrame('Frame', nil, menu.scroll); menu.content:SetWidth(220)
  menu.scroll:SetScrollChild(menu.content)
  function menu:RefreshScrollRange()
   local range = math.max(0, self.content:GetHeight() - (self:GetHeight() - 8))
   self.scrollRange = range
   self.scroll.bar:SetMinMaxValues(0, range)
   self.scroll.bar:SetValue(math.min(range, self.scroll:GetVerticalScroll()))
   self.scroll.bar:SetShown(range > 0)
  end
  menu.scroll:SetScript('OnScrollRangeChanged', function() menu:RefreshScrollRange() end)
  menu.scroll:SetScript('OnMouseWheel', function(_, delta)
   menu.scroll.bar:SetValue(math.max(0, math.min(menu.scrollRange or 0, menu.scroll:GetVerticalScroll() - delta * 48)))
  end)
  menu.measure = UI:Text(menu, '', 12)
  menu.measure:SetWordWrap(false); menu.measure:Hide()
  menu.buttons = {}
  local function dismiss()
   if menu:IsMouseOver() or (menu.toggleOwner and menu.toggleOwner:IsMouseOver()) or (parent and parent == owner and owner:IsMouseOver()) then return end
   menu:Hide()
  end
  -- Polling can miss a click that starts and ends between two frames.
  local events = _G.C_EventUtils
  if events and events.IsEventValid and events.IsEventValid('GLOBAL_MOUSE_DOWN') then
   menu.globalClick = true
   menu:SetScript('OnEvent', dismiss)
   menu:SetScript('OnHide', function() menu:UnregisterEvent('GLOBAL_MOUSE_DOWN') end)
  else
   menu:SetScript('OnUpdate', function()
    local down = IsMouseButtonDown('LeftButton') or IsMouseButtonDown('RightButton')
    if not down then menu.waitForMouseRelease = nil
    elseif not menu.waitForMouseRelease then dismiss() end
   end)
  end
 end
 local menu = host.contextMenu
 if menu.globalClick then menu:RegisterEvent('GLOBAL_MOUSE_DOWN')
 else menu.waitForMouseRelease = IsMouseButtonDown('LeftButton') or IsMouseButtonDown('RightButton') end
 local width, measured, labels = minWidth or 242, {}, {}
 for index, entry in ipairs(entries) do
  labels[index] = UI:AddonIcon(entry.addonName) .. entry.text:gsub('|', '||')
  if entry.color then labels[index] = '|cff' .. entry.color .. labels[index] .. '|r' end
  menu.measure:SetText(labels[index])
  measured[index] = menu.measure:GetStringWidth()
  width = math.max(width, math.ceil(measured[index]) + 38)
 end
 local screenWidth = UIParent:GetWidth() * UIParent:GetEffectiveScale() / menu:GetEffectiveScale()
 width = math.min(width, math.max(80, math.min(600, screenWidth - 24)))
 menu:SetSize(width, math.min(320, #entries * 28 + 8))
 menu.content:SetWidth(width - 22)
 menu.content:SetHeight(#entries * 28)
 for index, entry in ipairs(entries) do
  local button = menu.buttons[index]
  if not button then
   button = CreateFrame('Button', nil, menu.content); button:SetSize(220, 26)
   button.text = UI:Text(button, '', 12); button.text:SetPoint('LEFT', 8, 0); button.text:SetWidth(204); button.text:SetWordWrap(false)
   button.selected = UI:Background(button, { 0.12, 0.28, 0.46, 1 })
   button.selected:Hide()
   button.marker = button:CreateTexture(nil, 'ARTWORK')
   button.marker:SetColorTexture(0.4, 0.86, 1, 1)
   button.marker:SetPoint('TOPLEFT'); button.marker:SetPoint('BOTTOMLEFT'); button.marker:SetWidth(3)
   button.marker:Hide()
   local hover = button:CreateTexture(nil, 'HIGHLIGHT'); hover:SetAllPoints(); hover:SetColorTexture(1, 1, 1, 0.08); hover:Hide()
   button:SetScript('OnEnter', function()
    hover:Show()
    if button.tooltipText then
     GameTooltip:SetOwner(button, 'ANCHOR_RIGHT'); GameTooltip:ClearLines()
     GameTooltip:AddLine(button.tooltipText, 0.85, 0.9, 1, true); GameTooltip:Show()
    end
   end)
   local function leave()
    hover:Hide()
    if GameTooltip:IsOwned(button) then GameTooltip:Hide() end
   end
   button:SetScript('OnLeave', leave); button:SetScript('OnHide', leave)
   button:SetScript('OnClick', function() menu:Hide(); button.action() end)
   menu.buttons[index] = button
  end
  button:SetWidth(width - 22); button.text:SetWidth(width - 38)
  button.tooltipText = measured[index] > width - 38 and entry.text:gsub('|', '||') or nil
  button.action = entry.action
  button.selected:SetShown(entry.selected == true)
  button.marker:SetShown(entry.selected == true)
  button.text:SetTextColor(entry.selected and 0.9 or 0.78, entry.selected and 0.95 or 0.82, entry.selected and 1 or 0.9)
  button.text:SetText(labels[index])
  button:SetPoint('TOPLEFT', 0, -(index - 1) * 28); button:Show()
 end
 for index = #entries + 1, #menu.buttons do menu.buttons[index]:Hide() end
 menu.rename = menu.buttons[1]
 menu:ClearAllPoints()
 if parent and owner == parent then menu:SetPoint('TOPLEFT', owner, 'BOTTOMLEFT', 0, -3)
 else menu:SetPoint('TOPLEFT', owner, 'TOPRIGHT', 3, 0) end
 menu.scroll:SetVerticalScroll(0); menu:Show()
 menu.scroll:UpdateScrollChildRect()
 menu:RefreshScrollRange()
end
