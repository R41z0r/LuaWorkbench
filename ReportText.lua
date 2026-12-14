local _, addon = ...
if not addon.NativeErrors and not addon.Query then return end

-- A Lua syntax error may quote only the first byte of a multibyte token.
-- One malformed byte can blank the whole EditBox. Escape it on output only,
-- keeping the original strings for grouping, search and saved reports.
local function escapeByte(char)
 return ('\\x%02X'):format(char:byte())
end

local function displaySequence(bytes)
 local first, second = bytes:byte(1, 2)
 local size = 0
 if first >= 0xC2 and first <= 0xDF then
  size = 2
 elseif first >= 0xE0 and first <= 0xEF and second
  and (first ~= 0xE0 or second >= 0xA0) and (first ~= 0xED or second < 0xA0) then
  size = 3
 elseif first >= 0xF0 and first <= 0xF4 and second
  and (first ~= 0xF0 or second >= 0x90) and (first ~= 0xF4 or second < 0x90) then
  size = 4
 end
 if size == #bytes then return bytes end
 if size > #bytes then size = 0 end
 -- Extra continuation bytes do not invalidate the preceding character.
 return bytes:sub(1, size) .. bytes:sub(size + 1):gsub('.', escapeByte)
end

function addon.ReportText(text)
 -- Keep newlines and tabs. Other control bytes can also truncate a report.
 return (text:gsub('[%z\1-\8\11\12\14-\31\127-\255][\128-\191]?[\128-\191]?[\128-\191]?', displaySequence))
end
