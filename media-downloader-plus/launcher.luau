--!nonstrict
local util = require("./lib/util.luau")

local model = noctalia.state.get("model") or {}
local commandCounter = 0

local function sendCommand(kind, data)
  commandCounter = commandCounter + 1
  noctalia.state.set("command", {
    nonce = "launcher-" .. tostring(noctalia.nowMs()) .. "-" .. tostring(commandCounter),
    kind = kind,
    data = data or {},
  })
end

local function historyRows(filter)
  local rows = {}
  for index, entry in ipairs(model.history or {}) do
    if index > 8 then
      break
    end
    local title = entry.title or entry.url or ""
    local score = nil
    if filter ~= "" then
      score = noctalia.fuzzyScore(filter, title)
    end
    if filter == "" or score then
      table.insert(rows, {
        id = "history:" .. tostring(index),
        title = title,
        subtitle = entry.path or entry.url or "",
        glyph = entry.mode == "audio" and "music" or "movie",
        score = score,
      })
    end
  end
  return rows
end

function onQuery(text)
  local value = util.trim(text)
  local rows = {}
  if util.isUrl(value) then
    local url = util.normalizeUrl(value)
    table.insert(rows, {
      id = "enqueue:video:best:" .. url,
      title = noctalia.tr("launcher.video_best"),
      subtitle = url,
      glyph = "movie",
    })
    table.insert(rows, {
      id = "enqueue:video:1080:" .. url,
      title = noctalia.tr("launcher.video_1080"),
      subtitle = url,
      glyph = "movie",
    })
    table.insert(rows, {
      id = "enqueue:audio:best:" .. url,
      title = noctalia.tr("launcher.audio_mp3"),
      subtitle = url,
      glyph = "music",
    })
  elseif value == "" then
    local clipboard = util.firstLine(noctalia.clipboardText() or "")
    if util.isUrl(clipboard) then
      local url = util.normalizeUrl(clipboard)
      table.insert(rows, {
        id = "enqueue:video:best:" .. url,
        title = noctalia.tr("launcher.clipboard"),
        subtitle = url,
        glyph = "clipboard",
      })
    end
    table.insert(rows, {
      id = "panel",
      title = noctalia.tr("launcher.open_panel"),
      glyph = "download",
    })
    for _, row in ipairs(historyRows("")) do
      table.insert(rows, row)
    end
    if #rows == 1 then
      table.insert(rows, {
        id = "hint",
        title = noctalia.tr("launcher.hint"),
        glyph = "info-circle",
      })
    end
  else
    for _, row in ipairs(historyRows(value)) do
      table.insert(rows, row)
    end
    if #rows == 0 then
      table.insert(rows, {
        id = "hint",
        title = noctalia.tr("launcher.hint"),
        subtitle = value,
        glyph = "info-circle",
      })
    end
  end
  launcher.setResults(text, rows)
end

function onActivate(id)
  if id == "panel" then
    noctalia.togglePanel("da-damov/media-downloader-plus:downloader")
    return
  end
  local mode, quality, url = id:match("^enqueue:([^:]+):([^:]+):(.+)$")
  if mode then
    sendCommand("enqueue", {
      url = url,
      mode = mode,
      quality = quality,
      audio_format = "mp3",
    })
    noctalia.notify(noctalia.tr("launcher.queued", { title = url }), nil)
    return
  end
  local index = tonumber(id:match("^history:(%d+)$"))
  if index then
    local entry = (model.history or {})[index]
    if entry and entry.path and entry.path ~= "" then
      noctalia.openPath(entry.path)
    end
  end
end

noctalia.state.watch("model", function(value)
  if type(value) == "table" then
    model = value
  end
end)
