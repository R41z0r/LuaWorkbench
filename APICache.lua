local _, addon = ...
local Cache = {}
addon.APICache = Cache

local codec = _G.C_EncodingUtil
local pageSize = 48
local groups = { 'systems', 'functions', 'tables', 'events', 'callbacks' }
local children = { functions = 'Functions', tables = 'Tables', events = 'Events', callbacks = 'Callbacks' }
local fields = { Arguments = true, Returns = true, Payload = true, Fields = true }

local function cacheKey()
 if not (codec and codec.SerializeCBOR and codec.DeserializeCBOR and codec.CompressString
  and codec.DecompressString and codec.EncodeBase64 and codec.DecodeBase64) then return end
 local version, build, _, interface = _G.GetBuildInfo()
 return table.concat({ 4, _G.WOW_PROJECT_ID, version, build, interface, _G.GetLocale() }, ':')
end

local function encode(data)
 local binary = codec.SerializeCBOR(data)
 local compressed = codec.CompressString(binary, _G.Enum.CompressionMethod.Deflate, _G.Enum.CompressionLevel.OptimizeForSpeed)
 return assert(codec.EncodeBase64(assert(compressed)))
end

local function decode(text)
 local binary = assert(codec.DecodeBase64(text))
 local value = codec.DeserializeCBOR(assert(codec.DecompressString(binary, _G.Enum.CompressionMethod.Deflate)))
 assert(type(value) == 'table')
 return value
end

-- Blizzard mixes methods and parent links into the source tables. Store only
-- static data and rebuild the links from system ordinals when opening help.
local skip = { System=true, Functions=true, Tables=true, Events=true, Callbacks=true,
 Arguments=true, Returns=true, Fields=true, Payload=true, loweredName=true, loweredNamespaceName=true }
local function copyMetadata(source, target)
 for key, value in pairs(source) do
  if not skip[key] then
   local kind = type(value)
   if kind == 'string' or kind == 'boolean' or kind == 'number' then
    target[key] = value
   elseif kind == 'table' and type(key) == 'string' and (key == 'Documentation' or key:find('Secret') or key:find('Restrict')
    or key:find('Secure') or key:find('Protected')) then
    target[key] = value
   end
  end
 end
end

local function build(api, key)
 local docs = api.docs
 local cache = { key = key, pages = {} }
 local systems, functions = {}, {}
 for i, system in ipairs(docs.systems) do systems[system] = i end
 for _, group in ipairs(groups) do
  local source, pages = docs[group] or {}, {}
  cache.pages[group] = pages
  for first = 1, #source, pageSize do
   local page = {}
   for i = first, math.min(first + pageSize - 1, #source) do
    local info = source[i]
    local row = { System = systems[info.System] }
    copyMetadata(info, row)
    for field in pairs(fields) do
     if info[field] then
      local list = {}
      for j, item in ipairs(info[field]) do
       -- Fields carry many mixin methods and a cyclic parent. Project the
       -- data used by signatures, descriptions and restriction annotations.
       local data = { Name=item.Name, Type=item.Type, Nilable=item.Nilable }
       if item.EnumValue ~= nil then data.EnumValue = item.EnumValue end
       if item.Default ~= nil then data.Default = item.Default end
       if item.Value ~= nil then data.Value = item.Value end
       if item.InnerType then data.InnerType = item.InnerType end
       if item.Mixin then data.Mixin = item.Mixin end
       if item.Documentation then data.Documentation = item.Documentation end
       if item.SecretValue ~= nil then data.SecretValue = item.SecretValue end
       if item.NeverSecret ~= nil then data.NeverSecret = item.NeverSecret end
       if item.NeverSecretContents ~= nil then data.NeverSecretContents = item.NeverSecretContents end
       if item.ConditionalSecret ~= nil then data.ConditionalSecret = item.ConditionalSecret end
       if item.ConditionalSecretContents ~= nil then data.ConditionalSecretContents = item.ConditionalSecretContents end
       list[j] = data
      end
      row[field] = list
     end
    end
    page[#page + 1] = row
    if group == 'functions' then
     local name = api:IndexedName(info)
     -- Negative ordinals mark functions absent when the sorted list was built.
     if name then functions[name] = api.index[name] and i or -i end
    end
   end
   pages[#pages + 1] = encode(page)
  end
 end
 cache.header = encode({ functions = functions, names = addon.Autocomplete:Names(), unitEvents = api.unitEvents })
 return cache
end

function Cache:Save(api)
 local key = cacheKey()
 if not key or not api.docs.systems then return end
 local ok, cache = pcall(build, api, key)
 if ok then addon.Workspace.db.apiCache = cache end
end

local function restore(cache)
 local header = decode(cache.header)
 assert(type(header.names) == 'table' and #header.names > 0)
 for _, group in ipairs(groups) do
  assert(type(cache.pages[group]) == 'table')
  for _, page in ipairs(cache.pages[group]) do assert(type(page) == 'string') end
 end
 local index, names, kinds = header.functions, header.names, {}
 local changed, isSecret = false, _G.issecretvalue
 local limit = #cache.pages.functions * pageSize
 for name, ordinal in pairs(index) do
  assert(type(ordinal) == 'number' and ordinal ~= 0 and math.abs(ordinal) <= limit and ordinal % 1 == 0)
  local dot = name:find('.', 1, true)
  local owner = _G
  if dot then
   owner = rawget(_G, name:sub(1, dot - 1))
   if (isSecret and isSecret(owner)) or type(owner) ~= 'table' then owner = nil end
  end
  local fn = owner and rawget(owner, dot and name:sub(dot + 1) or name)
  if not (isSecret and isSecret(fn)) and type(fn) == 'function' then
   if ordinal < 0 then index[name], changed = -ordinal, true end
   kinds[name] = 'blizzardFunction'
  else
   if ordinal > 0 then changed = true end
   index[name] = nil
  end
 end
 -- Rebuild only if this login exposes a different set of functions.
 if changed then
  local seen = {}
  for _, name in ipairs(names) do
   if name == 'Enum' or name:sub(1, 5) == 'Enum.' then seen[name] = true end
  end
  for name in pairs(index) do
   seen[name] = true
   local ns = name:match('^([%w_]+)%.')
   if ns then seen[ns] = true end
  end
  names = {}
  for name in pairs(seen) do names[#names + 1] = name end
  table.sort(names)
 end
 return index, names, kinds, header.unitEvents
end

function Cache:Restore(api)
 local db = addon.Workspace.db
 local cache, key = db.apiCache, cacheKey()
 if not key or type(cache) ~= 'table' or cache.key ~= key then return false end
 local ok, index, names, kinds, unitEvents = pcall(restore, cache)
 if not ok then db.apiCache = nil; return false end
 self.pages, self.decoded = cache.pages, {}
 api.index, api.ready, api.unitEvents = index, true, unitEvents
 api:Refresh()
 local completion = addon.Autocomplete
 completion.names, completion.nameKinds, completion.revision = names, kinds, api.revision
 return true
end

function Cache:Page(group, number)
 local decoded = self.decoded[group]
 if not decoded then decoded = {}; self.decoded[group] = decoded end
 if decoded[number] then return decoded[number] end
 local page = decode(self.pages[group][number])
 assert(#page > 0 and #page <= pageSize)
 for _, row in ipairs(page) do
  assert(type(row.Name) == 'string')
  if row.System then
   local ordinal = row.System
   row.System = assert(self:Page('systems', math.ceil(ordinal / pageSize))[(ordinal - 1) % pageSize + 1])
  end
 end
 decoded[number] = page
 return page
end

function Cache:Function(ordinal)
 return assert(self:Page('functions', math.ceil(ordinal / pageSize))[(ordinal - 1) % pageSize + 1])
end

function Cache:Documents(checkpoint)
 local docs = {}
 for _, group in ipairs(groups) do
  local list, child = {}, children[group]
  docs[group] = list
  for number in ipairs(self.pages[group]) do
   local ok, page = pcall(self.Page, self, group, number)
   if not ok then return end
   for _, row in ipairs(page) do
    list[#list + 1] = row
    if child and row.System then
     local parent = row.System
     parent[child] = parent[child] or {}
     table.insert(parent[child], row)
    end
   end
   checkpoint(64)
  end
 end
 return docs
end
