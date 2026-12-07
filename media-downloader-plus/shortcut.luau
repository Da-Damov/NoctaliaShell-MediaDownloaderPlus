--!nonstrict
local model = noctalia.state.get("model") or {}

local function countOf(name)
  return tonumber(model.counts and model.counts[name]) or 0
end

local function render()
  shortcut.setLabel(noctalia.tr("shortcut.label"))
  shortcut.setIcon("download")
  shortcut.setActive(countOf("running") > 0 or countOf("queued") > 0)
end

noctalia.state.watch("model", function(value)
  if type(value) == "table" then
    model = value
    render()
  end
end)

function onClick()
  noctalia.togglePanel("da-damov/media-downloader-plus:downloader")
end

render()
