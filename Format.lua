local _, addon = ...
local Console = addon.Query.Console

function Console:Format(value, colorSecrets)
 local hidden = colorSecrets and "|cff88ff88<secret>|r" or "<secret>"
	if _G.issecretvalue and _G.issecretvalue(value) then return hidden end
	local ok, text = pcall(tostring, value)
	if not ok then return "<unprintable>" end
	if _G.issecretvalue and _G.issecretvalue(text) then return hidden end
	if type(text) ~= "string" then return "<unprintable>" end
	return (text:sub(1, 4000):gsub("\t", "    "))
end

-- Captured traces are retained in diagnostics without the output value limit.
function Console:FormatStack(value)
 if _G.issecretvalue and _G.issecretvalue(value) then return '<secret>' end
 if type(value) == 'string' then return value end
 return self:Format(value)
end

local function tint(color, text)
 return '|cff' .. color .. text .. '|r'
end

function addon.TraceLine(line, message)
 if #line > 4096 then return line end
 local path, number, rest = line:match('^(.-%.lua%]?:)(%d+)(.*)$')
 if not path then path, number, rest = line:match('^(.-%]:)(%d+)(.*)$') end
 local prefix = ''
 if path and not message and path:find('in function ', 1, true) then path = nil; rest = nil end
 if path then
  local builtin = path:find('Blizzard_', 1, true)
  prefix = tint(builtin and '81b6e8' or 'f2ca75', path) .. tint('82dc99', number)
 end
 local body = rest or line
 if not message then
  local start, finish = body:find('in function ', 1, true)
  if not start then start, finish = body:find('in local ', 1, true) end
  if start then
   local call = body:sub(finish + 1)
   local location, sourceLine = call:match('^(<.-:)(%d+)>$')
   if location then
    call = tint('81b6e8', location) .. tint('82dc99', sourceLine) .. tint('81b6e8', '>')
   else
    call = tint('ff9cde', call)
   end
   return prefix .. tint('98999f', body:sub(1, finish)) .. call
  end
 end
 local color = message and 'ff938f' or (line:find('[C]', 1, true) or line:find('Blizzard_', 1, true)) and '81b6e8' or 'cad6ea'
 local text = body:gsub("(['\"`])(.-)%1", function(q, value)
  return '|r' .. tint('79c7ff', q .. value .. q) .. '|cff' .. color
 end)
 return prefix .. tint(color, text)
end
