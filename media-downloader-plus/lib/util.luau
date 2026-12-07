--!nonstrict
local M = {}

function M.trim(value)
  return noctalia.string.trim(tostring(value or ""))
end

function M.shellQuote(value)
  return "'" .. tostring(value):gsub("'", "'\\''") .. "'"
end

function M.isUrl(value)
  local text = M.trim(value)
  if text:match("^https?://[%w.-]+") then
    return true
  end
  return text:match("^[%w-]+%.[%a][%w.-]*") ~= nil
end

function M.normalizeUrl(value)
  local text = M.trim(value)
  if text:match("^https?://") then
    return text
  end
  if text:match("^[%w-]+%.[%a][%w.-]*") then
    return "https://" .. text
  end
  return text
end

function M.firstLine(value)
  return tostring(value or ""):match("^[^\n\r]*") or ""
end

function M.humanBytes(value)
  local bytes = tonumber(value)
  if bytes == nil or bytes < 0 then
    return "0 B"
  end
  local units = { "B", "KiB", "MiB", "GiB", "TiB" }
  local index = 1
  while bytes >= 1024 and index < #units do
    bytes = bytes / 1024
    index = index + 1
  end
  if index == 1 then
    return string.format("%d %s", bytes, units[index])
  end
  return string.format("%.1f %s", bytes, units[index])
end

function M.humanDuration(value)
  local seconds = tonumber(value)
  if seconds == nil or seconds < 0 then
    return ""
  end
  seconds = math.floor(seconds)
  if seconds < 60 then
    return string.format("%ds", seconds)
  end
  local minutes = math.floor(seconds / 60)
  if minutes < 60 then
    return string.format("%dm %02ds", minutes, seconds % 60)
  end
  local hours = math.floor(minutes / 60)
  return string.format("%dh %02dm", hours, minutes % 60)
end

function M.basename(path)
  return tostring(path or ""):match("([^/]+)$") or tostring(path or "")
end

function M.splitArgs(text)
  local out = {}
  local current = {}
  local quote = nil
  local escaped = false
  for index = 1, #text do
    local char = text:sub(index, index)
    if escaped then
      table.insert(current, char)
      escaped = false
    elseif char == "\\" and quote ~= "'" then
      escaped = true
    elseif quote ~= nil then
      if char == quote then
        quote = nil
      else
        table.insert(current, char)
      end
    elseif char == "'" or char == '"' then
      quote = char
    elseif char:match("%s") then
      if #current > 0 then
        table.insert(out, table.concat(current))
        current = {}
      end
    else
      table.insert(current, char)
    end
  end
  if #current > 0 then
    table.insert(out, table.concat(current))
  end
  return out
end

function M.copy(value)
  if type(value) ~= "table" then
    return value
  end
  local out = {}
  for key, entry in pairs(value) do
    out[key] = M.copy(entry)
  end
  return out
end

return M
