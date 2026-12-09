local _, addon = ...
local L, UI, Console = addon.L, addon.UI, addon.Query.Console
local Countdown = { height = 28 }
addon.ScriptCountdown = Countdown

local Handle = {}
Handle.__index = Handle

local function isSecret(value)
 return _G.issecretvalue and _G.issecretvalue(value)
end

local function checkLabel(label)
 assert(not isSecret(label) and type(label) == 'string' and label:find('%S'), L.countdownInvalid)
 return (label:gsub('[\r\n\t]', ' '):gsub('|', '||'))
end

local function complete(handle, callback)
 if Countdown.active ~= handle then return false end
 Countdown.active = nil
 if handle.timer then handle.timer:Cancel() end
 handle.timer, handle.onTimeout, handle.onCancel = nil, nil, nil
 Countdown:Refresh()
 if callback then
  local ok, message = pcall(callback)
  if not ok then Console:Write(L.queryLuaError, message) end
 end
 return true
end

function Handle:Finish()
 return complete(self)
end

function Handle:Cancel()
 return complete(self, self.onCancel)
end

function Handle:SetLabel(label)
 if Countdown.active ~= self then return false end
 self.label = checkLabel(label)
 if Countdown.row then Countdown.row.label:SetText(self.label) end
 return true
end

function addon:Countdown(options)
 assert(not isSecret(options) and type(options) == 'table', L.countdownInvalid)
 assert(not Countdown.active, L.countdownAlreadyActive)
 local seconds, onTimeout, onCancel = options.seconds, options.onTimeout, options.onCancel
 assert(not isSecret(seconds) and type(seconds) == 'number' and seconds > 0 and seconds < math.huge, L.countdownInvalid)
 assert(not isSecret(onTimeout) and (onTimeout == nil or type(onTimeout) == 'function'), L.countdownInvalid)
 assert(not isSecret(onCancel) and (onCancel == nil or type(onCancel) == 'function'), L.countdownInvalid)
 local handle = setmetatable({
  label = checkLabel(options.label), duration = seconds, deadline = _G.GetTime() + seconds,
  onTimeout = onTimeout, onCancel = onCancel,
 }, Handle)
 handle.timer = C_Timer.NewTimer(seconds, function()
  handle.timer = nil
  complete(handle, handle.onTimeout)
 end)
 Countdown.active = handle
 Countdown:Refresh()
 return handle
end

function Countdown:Build(parent)
 local row = CreateFrame('Frame', nil, parent)
 self.row = row
 row:SetHeight(22)
 row:Hide()

 local bar = CreateFrame('StatusBar', nil, row)
 row.bar = bar
 UI:Background(bar, UI.colors.hover)
 bar:SetStatusBarTexture('Interface\\Buttons\\WHITE8x8')
 bar:SetStatusBarColor(0.13, 0.30, 0.52, 1)
 bar:SetMinMaxValues(0, 1)

 local time = UI:Text(bar, '', 11)
 row.time = time
 time:SetPoint('RIGHT', -8, 0)
 local label = UI:Text(bar, '', 11)
 row.label = label
 label:SetPoint('LEFT', 8, 0)
 label:SetPoint('RIGHT', time, 'LEFT', -10, 0)
 label:SetWordWrap(false)

 local stop = UI:Action(row, 'stop', L.countdownStop, L.countdownStop, function()
  if self.active then self.active:Cancel() end
 end)
 row.stop = stop
 stop:SetPoint('RIGHT')
 row:SetScript('OnUpdate', function() self:Update() end)
 row:SetScript('OnShow', function() self:Update() end)
end

function Countdown:Update()
 local handle = self.active
 if not handle then return end
 local row = self.row
 local remaining = math.max(0, handle.deadline - _G.GetTime())
 row.bar:SetValue(math.min(1, remaining / handle.duration))
 local seconds = math.ceil(remaining)
 if seconds ~= row.seconds then
  row.seconds = seconds
  row.time:SetText(L.countdownSeconds:format(seconds))
 end
end

function Countdown:Place(top)
 local row = self.row
 row:SetPoint('TOPLEFT', 6, -top)
 row:SetPoint('TOPRIGHT', -16, -top)
end

function Countdown:Refresh()
 local row, handle = self.row, self.active
 if not row then return end
 local changed = row:IsShown() ~= (handle ~= nil)
 if handle then
  local canStop = handle.onCancel ~= nil
  row.stop:SetShown(canStop)
  row.bar:ClearAllPoints()
  row.bar:SetPoint('TOPLEFT')
  if canStop then row.bar:SetPoint('BOTTOMRIGHT', row.stop, 'LEFT', -8, -11)
  else row.bar:SetPoint('BOTTOMRIGHT') end
  row.label:SetText(handle.label)
  self:Update()
 end
 row:SetShown(handle ~= nil)
 if changed then
  local workspace = addon.Workspace
  workspace:UpdateClearOnRunIndicator()
  workspace:Layout()
  workspace:UpdateStatus()
 end
end
