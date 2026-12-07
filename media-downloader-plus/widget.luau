--!nonstrict
local glyph = noctalia.getConfig("glyph") or "download"
local showText = noctalia.getConfig("show_text") ~= false
local model = noctalia.state.get("model") or {}

local function countOf(name)
  return tonumber(model.counts and model.counts[name]) or 0
end

local function render()
  local running = countOf("running")
  local queued = countOf("queued")
  barWidget.setGlyph(glyph)
  if showText and running > 0 then
    barWidget.setText(math.floor((model.progress or 0) * 100) .. "%")
  elseif showText and queued > 0 then
    barWidget.setText(tostring(queued))
  else
    barWidget.setText("")
  end

  local rows = {}
  if running > 0 then
    table.insert(rows, { key = noctalia.tr("widget.running"), value = tostring(running) })
  end
  if queued > 0 then
    table.insert(rows, { key = noctalia.tr("widget.queued"), value = tostring(queued) })
  end
  if model.current and model.current ~= "" then
    table.insert(rows, { key = noctalia.tr("widget.current"), value = model.current })
  end
  if #rows > 0 then
    barWidget.setTooltip(rows)
  else
    barWidget.setTooltip(noctalia.tr("widget.idle"))
  end
end

noctalia.state.watch("model", function(value)
  if type(value) == "table" then
    model = value
    render()
  end
end)

function update()
  noctalia.setUpdateInterval(1000)
  render()
end

function onClick()
  noctalia.togglePanel("da-damov/media-downloader-plus:downloader")
end

function onRightClick()
  noctalia.openSettings()
end

render()
