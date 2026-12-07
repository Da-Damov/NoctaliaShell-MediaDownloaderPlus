--!nonstrict
local util = require("./lib/util.luau")
local presets = require("./lib/presets.luau")

local model = noctalia.state.get("model") or { items = {}, history = {}, counts = {} }
local isOpen = false
local mode = "video"
local quality = "1080"
local container = "auto"
local audioFormat = "mp3"
local audioQuality = "192"
local mute = false
local playlist = false
local subtitles = false
local sponsorblock = true
local embedThumbnail = true
local embedMetadata = true
local archive = true
local playlistItems = ""
local advancedOpen = false
local url = ""
local urlVersion = 0
local message = ""
local commandCounter = 0
local render

local qualityLabels = presets.labels("settings.video_quality.options", presets.videoQualities)
local containerLabels = presets.labels("settings.video_container.options", presets.containers)
local formatLabels = presets.labels("settings.audio_format.options", presets.audioFormats)
local bitrateLabels = presets.labels("settings.audio_quality.options", presets.audioQualities)

local function tr(key, subst)
  return noctalia.tr(key, subst)
end

local function cfg(key, fallback)
  local value = noctalia.getConfig(key)
  if value == nil then
    return fallback
  end
  return value
end

local function countOf(name)
  return tonumber(model.counts and model.counts[name]) or 0
end

local function sendCommand(kind, data)
  commandCounter = commandCounter + 1
  noctalia.state.set("command", {
    nonce = "panel-" .. tostring(noctalia.nowMs()) .. "-" .. tostring(commandCounter),
    kind = kind,
    data = data or {},
  })
end

local function applyDefaults()
  quality = cfg("video_quality", "1080")
  container = cfg("video_container", "auto")
  audioFormat = cfg("audio_format", "mp3")
  audioQuality = cfg("audio_quality", "192")
  sponsorblock = cfg("sponsorblock", true)
  embedThumbnail = cfg("embed_thumbnail", true)
  embedMetadata = cfg("embed_metadata", true)
  archive = cfg("archive", true)
  subtitles = cfg("subtitles", false)
end

local function enqueue()
  local text = util.trim(url)
  if text == "" then
    message = tr("panel.url_required")
    render()
    return
  end
  local normalized = util.normalizeUrl(text)
  if not util.isUrl(normalized) then
    message = tr("panel.invalid_url")
    render()
    return
  end
  sendCommand("enqueue", {
    url = normalized,
    mode = mode,
    quality = quality,
    container = container,
    audio_format = audioFormat,
    audio_quality = audioQuality,
    mute = mute,
    playlist = playlist,
    subtitles = subtitles,
    sponsorblock = sponsorblock,
    embed_thumbnail = embedThumbnail,
    embed_metadata = embedMetadata,
    archive = archive,
    playlist_items = playlistItems,
  })
  url = ""
  urlVersion = urlVersion + 1
  message = tr("panel.queued")
  render()
end

local function paste()
  local text = noctalia.clipboardText()
  if text then
    url = util.firstLine(text)
    urlVersion = urlVersion + 1
    render()
  end
end

local function clearUrl()
  url = ""
  urlVersion = urlVersion + 1
  message = ""
  render()
end

local function statusText(item)
  if item.status == "running" then
    return tr("status.running")
  elseif item.status == "queued" then
    return tr("status.queued")
  elseif item.status == "done" then
    if item.skipped then
      return tr("status.skipped")
    end
    return tr("status.done")
  elseif item.status == "failed" then
    return tr("status.failed")
  elseif item.status == "canceled" then
    return tr("status.canceled")
  end
  return item.status or ""
end

local function statusColor(item)
  if item.status == "running" then
    return "primary"
  elseif item.status == "failed" then
    return "error"
  elseif item.status == "done" and not item.skipped then
    return "primary"
  end
  return "on_surface_variant"
end

local function itemTitle(item)
  if item.title and item.title ~= "" then
    return item.title
  end
  return tr("panel.no_title")
end

local function queueRow(item)
  local title = itemTitle(item)
  local subtitle = item.url or ""
  if (item.title_count or 0) > 1 then
    subtitle = tr("panel.items", { count = item.title_count })
  end

  local meta = {}
  if item.status == "running" then
    if item.speed then
      table.insert(meta, tr("panel.speed", { value = util.humanBytes(item.speed) }))
    end
    if item.eta then
      table.insert(meta, tr("panel.eta", { value = util.humanDuration(item.eta) }))
    end
  elseif item.status == "failed" and item.error then
    table.insert(meta, item.error)
  end

  local buttons = {}
  if item.status == "queued" or item.status == "running" then
    table.insert(buttons, ui.button({
      glyph = "close",
      variant = "ghost",
      controlSize = "sm",
      tooltip = tr("panel.cancel"),
      onClick = function()
        sendCommand("cancel", { id = item.id })
      end,
    }))
  end
  if item.status == "failed" or item.status == "canceled" then
    table.insert(buttons, ui.button({
      glyph = "refresh",
      variant = "ghost",
      controlSize = "sm",
      tooltip = tr("panel.retry"),
      onClick = function()
        sendCommand("retry", { id = item.id })
      end,
    }))
  end
  if item.status == "done" and item.path then
    table.insert(buttons, ui.button({
      glyph = "external-link",
      variant = "ghost",
      controlSize = "sm",
      tooltip = tr("panel.open"),
      onClick = function()
        noctalia.openPath(item.path)
      end,
    }))
    table.insert(buttons, ui.button({
      glyph = "folder",
      variant = "ghost",
      controlSize = "sm",
      tooltip = tr("panel.reveal"),
      onClick = function()
        noctalia.revealPath(item.path)
      end,
    }))
  end
  if item.status ~= "running" and item.status ~= "queued" then
    table.insert(buttons, ui.button({
      glyph = "trash",
      variant = "ghost",
      controlSize = "sm",
      tooltip = tr("panel.remove"),
      onClick = function()
        sendCommand("remove", { id = item.id })
      end,
    }))
  end

  local head = {
    ui.glyph({ name = item.mode == "audio" and "music" or "movie", size = 16, color = "primary" }),
    ui.column({ gap = 1, flexGrow = 1 }, {
      ui.label({ text = title, fontWeight = "medium", maxLines = 1 }),
      ui.label({ text = subtitle, fontSize = 10, color = "on_surface_variant", maxLines = 1 }),
    }),
    ui.label({ text = statusText(item), fontSize = 10, color = statusColor(item) }),
  }
  for _, button in ipairs(buttons) do
    table.insert(head, button)
  end

  local children = { ui.row({ align = "center", gap = 8 }, head) }
  if item.status == "running" then
    table.insert(children, ui.row({ align = "center", gap = 8 }, {
      ui.progress({ progress = item.progress or 0, height = 5, flexGrow = 1 }),
      ui.label({ text = math.floor((item.progress or 0) * 100) .. "%", fontSize = 10, color = "on_surface_variant" }),
    }))
  end
  if #meta > 0 then
    table.insert(children, ui.label({
      text = table.concat(meta, "  ·  "),
      fontSize = 10,
      color = item.status == "failed" and "error" or "on_surface_variant",
      maxLines = 2,
    }))
  end

  return ui.column({ key = "job-" .. tostring(item.id), gap = 6, fill = "surface_container", radius = 10, padding = 10 }, children)
end

local function historyRow(entry, index)
  local title = entry.title or entry.url or tr("panel.no_title")
  local subtitle = entry.url or ""
  if entry.at then
    local stamp = os.date("%Y-%m-%d %H:%M", entry.at)
    if stamp then
      subtitle = stamp .. "  ·  " .. subtitle
    end
  end

  local buttons = {}
  if entry.path and entry.path ~= "" then
    table.insert(buttons, ui.button({
      glyph = "external-link",
      variant = "ghost",
      controlSize = "sm",
      tooltip = tr("panel.open"),
      onClick = function()
        noctalia.openPath(entry.path)
      end,
    }))
    table.insert(buttons, ui.button({
      glyph = "folder",
      variant = "ghost",
      controlSize = "sm",
      tooltip = tr("panel.reveal"),
      onClick = function()
        noctalia.revealPath(entry.path)
      end,
    }))
  end
  if entry.url and entry.url ~= "" then
    table.insert(buttons, ui.button({
      glyph = "download",
      variant = "ghost",
      controlSize = "sm",
      tooltip = tr("panel.redownload"),
      onClick = function()
        sendCommand("requeue_history", { index = index })
      end,
    }))
  end
  table.insert(buttons, ui.button({
    glyph = "trash",
    variant = "ghost",
    controlSize = "sm",
    tooltip = tr("panel.remove"),
    onClick = function()
      sendCommand("remove_history", { index = index })
    end,
  }))

  local head = {
    ui.column({ gap = 1, flexGrow = 1 }, {
      ui.label({ text = title, maxLines = 1 }),
      ui.label({ text = subtitle, fontSize = 10, color = "on_surface_variant", maxLines = 1 }),
    }),
  }
  for _, button in ipairs(buttons) do
    table.insert(head, button)
  end

  return ui.row({ key = "history-" .. tostring(index), align = "center", gap = 6, paddingV = 4 }, head)
end

local function sectionHeader(title, right)
  local children = { ui.label({ text = title, fontWeight = "semibold", flexGrow = 1 }) }
  if right then
    table.insert(children, right)
  end
  return ui.row({ align = "center", gap = 8 }, children)
end

local function field(label, control)
  return ui.column({ gap = 4, flexGrow = 1 }, {
    ui.label({ text = label, fontSize = 11, color = "on_surface_variant" }),
    control,
  })
end

local function toggleField(label, checked, handler)
  return ui.row({ align = "center", gap = 10, flexGrow = 1 }, {
    ui.toggle({ checked = checked, onChange = handler }),
    ui.label({ text = label, flexGrow = 1, fontSize = 12 }),
  })
end

local function dependencyBanner()
  local missing = model.missing or {}
  if #missing == 0 then
    return nil
  end
  local children = {
    ui.label({
      text = tr("panel.deps_missing", { tools = table.concat(missing, ", ") }),
      color = "error",
      fontWeight = "medium",
    }),
  }
  if model.install_command and model.install_command ~= "" then
    table.insert(children, ui.row({ align = "center", gap = 8 }, {
      ui.label({ text = model.install_command, fontSize = 10, color = "on_surface_variant", flexGrow = 1, maxLines = 1 }),
      ui.button({
        glyph = "copy",
        variant = "ghost",
        controlSize = "sm",
        tooltip = tr("panel.install_copy"),
        onClick = function()
          noctalia.copyToClipboard(model.install_command, "text/plain")
          message = tr("panel.install_copied")
          render()
        end,
      }),
    }))
  end
  return ui.column({ fill = "error/0.1", radius = 10, padding = 10, gap = 6 }, children)
end

local function header()
  return ui.row({ align = "center", gap = 10 }, {
    ui.row({ width = 36, height = 36, radius = 10, fill = "primary/0.15", align = "center", justify = "center" }, {
      ui.glyph({ name = "download", size = 20, color = "primary" }),
    }),
    ui.column({ gap = 1, flexGrow = 1 }, {
      ui.label({ text = tr("panel.title"), fontSize = 16, fontWeight = "bold" }),
      ui.label({ text = tr("panel.subtitle"), fontSize = 10, color = "on_surface_variant" }),
    }),
    ui.button({
      glyph = "settings",
      variant = "ghost",
      tooltip = tr("panel.settings"),
      onClick = function()
        noctalia.openSettings()
      end,
    }),
    ui.button({
      glyph = "close",
      variant = "ghost",
      tooltip = tr("panel.close"),
      onClick = function()
        panel.close()
      end,
    }),
  })
end

local function urlSection()
  return ui.row({ gap = 8, align = "center" }, {
    ui.input({
      key = "url-" .. tostring(urlVersion),
      value = url,
      placeholder = tr("panel.url_placeholder"),
      flexGrow = 1,
      onChange = function(value)
        url = value
      end,
      onSubmit = function(value)
        url = value
        enqueue()
      end,
    }),
    ui.button({ glyph = "clipboard", variant = "secondary", tooltip = tr("panel.paste"), onClick = paste }),
    ui.button({ glyph = "backspace", variant = "ghost", tooltip = tr("panel.clear"), enabled = url ~= "", onClick = clearUrl }),
  })
end

local function modeRow()
  return ui.row({ gap = 8 }, {
    ui.button({
      text = tr("panel.video"),
      glyph = "movie",
      flexGrow = 1,
      variant = mode == "video" and "primary" or "secondary",
      onClick = function()
        mode = "video"
        render()
      end,
    }),
    ui.button({
      text = tr("panel.audio"),
      glyph = "music",
      flexGrow = 1,
      variant = mode == "audio" and "primary" or "secondary",
      onClick = function()
        mode = "audio"
        render()
      end,
    }),
  })
end

local function optionsCard()
  local children = {}
  if mode == "video" then
    table.insert(children, ui.row({ gap = 12 }, {
      field(tr("panel.quality"), ui.select({
        options = qualityLabels,
        selectedIndex = presets.index(presets.videoQualities, quality),
        onChange = function(index)
          quality = presets.value(presets.videoQualities, index)
          render()
        end,
      })),
      field(tr("panel.container"), ui.select({
        options = containerLabels,
        selectedIndex = presets.index(presets.containers, container),
        onChange = function(index)
          container = presets.value(presets.containers, index)
          render()
        end,
      })),
    }))
    table.insert(children, ui.row({ gap = 12 }, {
      toggleField(tr("panel.mute"), mute, function(value)
        mute = value == "true"
        render()
      end),
      toggleField(tr("panel.subtitles"), subtitles, function(value)
        subtitles = value == "true"
        render()
      end),
    }))
  else
    table.insert(children, ui.row({ gap = 12 }, {
      field(tr("panel.format"), ui.select({
        options = formatLabels,
        selectedIndex = presets.index(presets.audioFormats, audioFormat),
        onChange = function(index)
          audioFormat = presets.value(presets.audioFormats, index)
          render()
        end,
      })),
      field(tr("panel.bitrate"), ui.select({
        options = bitrateLabels,
        selectedIndex = presets.index(presets.audioQualities, audioQuality),
        onChange = function(index)
          audioQuality = presets.value(presets.audioQualities, index)
          render()
        end,
      })),
    }))
  end

  table.insert(children, ui.row({ gap = 12 }, {
    toggleField(tr("panel.playlist"), playlist, function(value)
      playlist = value == "true"
      render()
    end),
    toggleField(tr("panel.sponsorblock"), sponsorblock, function(value)
      sponsorblock = value == "true"
      render()
    end),
  }))
  table.insert(children, ui.row({ gap = 12 }, {
    toggleField(tr("panel.archive"), archive, function(value)
      archive = value == "true"
      render()
    end),
    toggleField(tr("panel.metadata"), embedMetadata, function(value)
      embedMetadata = value == "true"
      render()
    end),
  }))
  table.insert(children, ui.row({ gap = 12 }, {
    toggleField(tr("panel.thumbnail"), embedThumbnail, function(value)
      embedThumbnail = value == "true"
      render()
    end),
  }))
  table.insert(children, ui.button({
    text = tr("panel.advanced"),
    glyph = advancedOpen and "chevron-up" or "chevron-down",
    variant = "ghost",
    contentAlign = "start",
    onClick = function()
      advancedOpen = not advancedOpen
      render()
    end,
  }))
  if advancedOpen then
    table.insert(children, field(tr("panel.playlist_items"), ui.input({
      key = "playlist-items",
      value = playlistItems,
      placeholder = tr("panel.playlist_items_placeholder"),
      onChange = function(value)
        playlistItems = value
      end,
    })))
  end

  return ui.column({ fill = "surface_container", radius = 12, padding = 12, gap = 12 }, children)
end

local function queueSection()
  local right = ui.row({ gap = 2 }, {
    ui.button({
      glyph = model.paused and "play" or "pause",
      variant = "ghost",
      controlSize = "sm",
      tooltip = model.paused and tr("panel.resume") or tr("panel.pause"),
      onClick = function()
        sendCommand(model.paused and "resume" or "pause", {})
      end,
    }),
    ui.button({
      glyph = "trash",
      variant = "ghost",
      controlSize = "sm",
      tooltip = tr("panel.clear_finished"),
      onClick = function()
        sendCommand("clear_finished", {})
      end,
    }),
  })
  local children = { sectionHeader(tr("panel.queue"), right) }
  local summary = {}
  if countOf("running") > 0 then
    table.insert(summary, tr("panel.active", { count = countOf("running") }))
  end
  if countOf("queued") > 0 then
    table.insert(summary, tr("panel.waiting", { count = countOf("queued") }))
  end
  if model.paused then
    table.insert(summary, tr("status.paused"))
  end
  if #summary > 0 then
    table.insert(children, ui.label({ text = table.concat(summary, "  ·  "), fontSize = 10, color = "on_surface_variant" }))
  end
  local list = model.items or {}
  if #list == 0 then
    table.insert(children, ui.label({ text = tr("panel.queue_empty"), color = "on_surface_variant", fontSize = 12 }))
  else
    for _, item in ipairs(list) do
      table.insert(children, queueRow(item))
    end
  end
  return ui.column({ gap = 8 }, children)
end

local function historySection()
  local children = { sectionHeader(tr("panel.history")) }
  local list = model.history or {}
  if #list == 0 then
    table.insert(children, ui.label({ text = tr("panel.history_empty"), color = "on_surface_variant", fontSize = 12 }))
  else
    for index, entry in ipairs(list) do
      table.insert(children, historyRow(entry, index))
    end
  end
  return ui.column({ gap = 6 }, children)
end

render = function()
  if not isOpen then
    return
  end

  local scrollChildren = {
    urlSection(),
    modeRow(),
    optionsCard(),
    ui.row({ gap = 8, align = "center" }, {
      ui.button({
        text = tr("panel.add"),
        glyph = "download",
        variant = "primary",
        controlSize = "lg",
        flexGrow = 1,
        onClick = enqueue,
      }),
    }),
  }

  if message ~= "" then
    table.insert(scrollChildren, ui.label({ text = message, fontSize = 11, color = "primary" }))
  end

  local banner = dependencyBanner()
  if banner then
    table.insert(scrollChildren, 1, banner)
  end

  table.insert(scrollChildren, queueSection())
  table.insert(scrollChildren, historySection())

  panel.render(ui.column({ flexGrow = 1, gap = 12 }, {
    header(),
    ui.scroll({ flexGrow = 1, gap = 14 }, scrollChildren),
    ui.row({ align = "center", gap = 8 }, {
      ui.glyph({ name = "folder", size = 14, color = "on_surface_variant" }),
      ui.label({ text = model.folder or "", fontSize = 10, color = "on_surface_variant", flexGrow = 1, maxLines = 1 }),
      ui.button({
        glyph = "folder-open",
        variant = "ghost",
        controlSize = "sm",
        tooltip = tr("panel.open_folder"),
        onClick = function()
          if model.folder and model.folder ~= "" then
            noctalia.openPath(model.folder)
          end
        end,
      }),
    }),
  }))
end

function onOpen(context)
  isOpen = true
  local latest = noctalia.state.get("model")
  if type(latest) == "table" then
    model = latest
  end
  applyDefaults()
  message = ""
  if type(context) == "string" and util.trim(context) ~= "" then
    url = util.trim(context)
  else
    url = ""
  end
  urlVersion = urlVersion + 1
  render()
end

function onClose()
  isOpen = false
end

noctalia.state.watch("model", function(value)
  if type(value) == "table" then
    model = value
    if isOpen then
      render()
    end
  end
end)
