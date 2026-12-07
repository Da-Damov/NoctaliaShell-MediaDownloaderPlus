--!nonstrict
local M = {}

M.videoQualities = { "best", "2160", "1440", "1080", "720", "480", "360", "worst" }
M.containers = { "auto", "mp4", "mkv", "webm" }
M.audioFormats = { "mp3", "m4a", "opus", "flac", "wav" }
M.audioQualities = { "best", "320", "256", "192", "128" }

function M.index(values, wanted)
  for index, value in ipairs(values) do
    if value == wanted then
      return index - 1
    end
  end
  return 0
end

function M.value(values, index)
  return values[(tonumber(index) or 0) + 1] or values[1]
end

function M.labels(prefix, values)
  local out = {}
  for index, value in ipairs(values) do
    out[index] = noctalia.tr(prefix .. "." .. value)
  end
  return out
end

return M
