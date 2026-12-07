--!nonstrict
local util = require("./lib/util.luau")

local DATA = noctalia.pluginDataDir() or "/tmp/noctalia-media-downloader-plus"
local QUEUE_FILE = DATA .. "/queue.json"
local HISTORY_FILE = DATA .. "/history.json"
local JOBS_DIR = DATA .. "/jobs"
local ARCHIVE_FILE = DATA .. "/archive.txt"

local RUNNER = [[
dir=$1
shift
mkdir -p "$dir"
"$@" >"$dir/output.log" 2>&1 &
pid=$!
printf '%s' "$pid" >"$dir/pid"
wait "$pid"
printf '%s' "$?" >"$dir/exit"
]]

local REQUIRED = { "yt-dlp", "ffmpeg" }
local INSTALLERS = {
  { command = "pacman", install = "sudo pacman -S --needed yt-dlp ffmpeg" },
  { command = "apt", install = "sudo apt install yt-dlp ffmpeg" },
  { command = "dnf", install = "sudo dnf install yt-dlp ffmpeg" },
  { command = "zypper", install = "sudo zypper install yt-dlp ffmpeg" },
  { command = "nix", install = "nix profile install nixpkgs#yt-dlp nixpkgs#ffmpeg" },
}

local items = {}
local history = {}
local paused = false
local counter = 0
local lastCommand = nil
local missing = {}
local installCommand = nil

local function cfg(key, fallback)
  local value = noctalia.getConfig(key)
  if value == nil then
    return fallback
  end
  return value
end

local function folder()
  local value = cfg("folder", "~/Downloads")
  if type(value) ~= "string" or value == "" then
    value = "~/Downloads"
  end
  return noctalia.expandPath(value)
end

local function jobDir(item)
  return JOBS_DIR .. "/" .. item.id
end

local function readPid(item)
  local text = noctalia.readFile(jobDir(item) .. "/pid")
  return tonumber(util.trim(text or ""))
end

local function processAlive(item)
  local pid = readPid(item)
  if pid == nil then
    return false
  end
  local cmdline = noctalia.readFile("/proc/" .. tostring(pid) .. "/cmdline")
  return cmdline ~= nil and cmdline:find(item.id, 1, true) ~= nil
end

local function saveQueue()
  local text = noctalia.json.encode({ items = items, counter = counter, paused = paused })
  if text then
    noctalia.writeFile(QUEUE_FILE, text)
  end
end

local function saveHistory()
  local text = noctalia.json.encode({ entries = history })
  if text then
    noctalia.writeFile(HISTORY_FILE, text)
  end
end

local function publicItem(item)
  return {
    id = item.id,
    url = item.url,
    title = item.title or "",
    status = item.status,
    progress = item.progress or 0,
    speed = item.speed,
    eta = item.eta,
    error = item.error,
    mode = item.mode,
    quality = item.quality,
    audio_format = item.audioFormat,
    audio_quality = item.audioQuality,
    mute = item.mute == true,
    playlist = item.playlist == true,
    skipped = item.skipped == true,
    path = item.files and item.files[1] or nil,
    file_count = item.files and #item.files or 0,
    title_count = item.titleCount or 0,
    created_at = item.createdAt,
  }
end

local function publish()
  local counts = { queued = 0, running = 0, done = 0, failed = 0, canceled = 0 }
  local current = nil
  local progress = 0
  local public = {}
  for _, item in ipairs(items) do
    if counts[item.status] ~= nil then
      counts[item.status] = counts[item.status] + 1
    end
    if item.status == "running" and current == nil then
      current = item
      progress = item.progress or 0
    end
    table.insert(public, publicItem(item))
  end
  noctalia.state.set("model", {
    items = public,
    history = history,
    counts = counts,
    paused = paused,
    folder = folder(),
    folder_label = cfg("folder", "~/Downloads"),
    missing = missing,
    install_command = installCommand,
    current = current and current.title or "",
    progress = progress,
  })
end

local function checkDeps()
  missing = {}
  for _, name in ipairs(REQUIRED) do
    if not noctalia.commandExists(name) then
      table.insert(missing, name)
    end
  end
  installCommand = nil
  for _, candidate in ipairs(INSTALLERS) do
    if noctalia.commandExists(candidate.command) then
      installCommand = candidate.install
      break
    end
  end
end

local function readLog(item)
  local text = noctalia.readFile(jobDir(item) .. "/output.log")
  if not text then
    return
  end
  local offset = tonumber(item.logOffset) or 0
  if offset > #text then
    offset = 0
  end
  local chunk = text:sub(offset + 1)
  local cut = chunk:match(".*()\n")
  if not cut then
    return
  end
  local complete = chunk:sub(1, cut)
  item.logOffset = offset + cut
  for line in complete:gmatch("[^\n]+") do
    local progress = line:match("^MDP_PROGRESS|(.*)$")
    local title = line:match("^MDP_TITLE|(.*)$")
    local file = line:match("^MDP_FILE|(.*)$")
    local errorLine = line:match("^ERROR:%s*(.*)$")
    if progress then
      local done, total, speed, eta = progress:match("^([^|]*)|([^|]*)|([^|]*)|([^|]*)")
      done = tonumber(done)
      total = tonumber(total)
      if done and total and total > 0 then
        item.progress = math.clamp(done / total, 0, 1)
      end
      item.speed = tonumber(speed)
      item.eta = tonumber(eta)
    elseif title then
      local clean = util.trim(title)
      if clean ~= "" then
        item.titleCount = (item.titleCount or 0) + 1
        if item.title == nil or item.title == "" then
          item.title = clean
        end
      end
    elseif file then
      local clean = util.trim(file)
      item.files = item.files or {}
      if clean ~= "" then
        local seen = false
        for _, saved in ipairs(item.files) do
          if saved == clean then
            seen = true
            break
          end
        end
        if not seen then
          table.insert(item.files, clean)
        end
      end
    elseif errorLine then
      item.error = util.trim(errorLine)
    elseif line:find("has already been recorded in the archive", 1, true) then
      item.skipped = true
    end
  end
end

local function addHistory(item)
  if item.skipped or not item.files or #item.files == 0 then
    return
  end
  table.insert(history, 1, {
    title = item.title and item.title ~= "" and item.title or item.url,
    path = item.files[1],
    url = item.url,
    mode = item.mode,
    at = os.time(),
  })
  local limit = math.clamp(tonumber(cfg("history_limit", 50)) or 50, 10, 200)
  while #history > limit do
    table.remove(history)
  end
  saveHistory()
end

local function notify(item)
  if not cfg("notify", true) then
    return
  end
  local name = item.title and item.title ~= "" and item.title or item.url
  if item.status == "done" then
    if item.skipped then
      noctalia.notify(noctalia.tr("notify.skipped_title"), name)
      return
    end
    local path = item.files and item.files[1]
    if path then
      noctalia.notify(noctalia.tr("notify.done_title"), name, {
        actions = {
          { id = "open", label = noctalia.tr("notify.open") },
          { id = "reveal", label = noctalia.tr("notify.reveal") },
        },
        onAction = "onNotifyAction",
        context = path,
      })
    else
      noctalia.notify(noctalia.tr("notify.done_title"), name)
    end
  elseif item.status == "failed" then
    local body = name
    if item.error and item.error ~= "" then
      body = body .. ": " .. item.error
    end
    noctalia.notifyError(noctalia.tr("notify.failed_title"), body)
  end
end

local function finish(item, exitCode)
  readLog(item)
  if exitCode == 0 then
    item.status = "done"
    item.progress = 1
    if item.files == nil or #item.files == 0 then
      item.skipped = true
    end
    addHistory(item)
  elseif item.canceling then
    item.status = "canceled"
  else
    item.status = "failed"
    if item.error == nil or item.error == "" then
      item.error = noctalia.tr("errors.exit_code", { code = exitCode })
    end
  end
  item.canceling = nil
  item.killed = nil
  item.speed = nil
  item.eta = nil
  item.exitCode = exitCode
  item.finishedAt = os.time()
  if item.status == "done" or item.status == "canceled" then
    for _, name in ipairs({ "output.log", "pid", "exit", "config" }) do
      noctalia.removeFile(jobDir(item) .. "/" .. name)
    end
  end
  notify(item)
  saveQueue()
  publish()
end

local function outputTemplate(item)
  if item.playlist then
    return "%(playlist_title,playlist_id|Playlist)s/%(playlist_index&{} - |)s%(title)s [%(id)s].%(ext)s"
  end
  return "%(title)s [%(id)s].%(ext)s"
end

local function buildArgs(item, dir)
  local args = {
    "yt-dlp",
    "--newline",
    "--no-colors",
    "--no-warnings",
    "--progress",
    "--progress-delta", "0.5",
    "--progress-template",
    "download:MDP_PROGRESS|%(progress.downloaded_bytes)s|%(progress.total_bytes,progress.total_bytes_estimate)s|%(progress.speed)s|%(progress.eta)s",
    "--no-simulate",
    "--print", "before_dl:MDP_TITLE|%(title)s",
    "--print", "after_move:MDP_FILE|%(filepath)s",
    "--paths", folder(),
    "--output", outputTemplate(item),
    "--config-locations", dir .. "/config",
  }

  if item.playlist then
    if item.playlistItems and item.playlistItems ~= "" then
      table.insert(args, "--playlist-items")
      table.insert(args, item.playlistItems)
    end
  else
    table.insert(args, "--no-playlist")
  end

  if item.archive then
    table.insert(args, "--download-archive")
    table.insert(args, ARCHIVE_FILE)
  end

  local browser = cfg("cookies_browser", "none")
  if browser ~= "none" then
    table.insert(args, "--cookies-from-browser")
    table.insert(args, browser)
  end

  local proxy = cfg("proxy", "")
  if proxy ~= "" then
    table.insert(args, "--proxy")
    table.insert(args, proxy)
  end

  local rate = cfg("rate_limit", "")
  if rate ~= "" then
    table.insert(args, "--limit-rate")
    table.insert(args, rate)
  end

  local fragments = tonumber(cfg("concurrent_fragments", 1)) or 1
  if fragments > 1 then
    table.insert(args, "--concurrent-fragments")
    table.insert(args, tostring(fragments))
  end

  if cfg("restrict_filenames", false) then
    table.insert(args, "--restrict-filenames")
  end

  if item.embedMetadata then
    table.insert(args, "--embed-metadata")
  end
  if item.embedThumbnail and not (item.mode == "audio" and item.audioFormat == "wav") then
    table.insert(args, "--embed-thumbnail")
  end
  if item.sponsorblock then
    table.insert(args, "--sponsorblock-remove")
    table.insert(args, "default")
  end

  if item.mode == "audio" then
    table.insert(args, "--format")
    table.insert(args, "ba/b")
    table.insert(args, "--extract-audio")
    table.insert(args, "--audio-format")
    table.insert(args, item.audioFormat)
    if item.audioQuality ~= "best" and item.audioFormat ~= "flac" and item.audioFormat ~= "wav" then
      table.insert(args, "--audio-quality")
      table.insert(args, item.audioQuality .. "K")
    end
  else
    local format = "bv*+ba/b"
    if item.quality == "worst" then
      format = "wv*+wa/w"
    end
    table.insert(args, "--format")
    table.insert(args, format)

    local sort = {}
    if item.quality ~= "best" and item.quality ~= "worst" then
      table.insert(sort, "res:" .. item.quality)
    end
    if item.container == "mp4" then
      table.insert(sort, "vcodec:h264")
      table.insert(sort, "acodec:aac")
    elseif item.container == "webm" then
      table.insert(sort, "vcodec:vp9")
      table.insert(sort, "acodec:opus")
    end
    if #sort > 0 then
      table.insert(args, "--format-sort")
      table.insert(args, table.concat(sort, ","))
    end
    if item.container ~= "auto" then
      table.insert(args, "--merge-output-format")
      table.insert(args, item.container)
      table.insert(args, "--remux-video")
      table.insert(args, item.container)
    end

    if item.subtitles then
      local languages = cfg("subtitle_languages", "en")
      if type(languages) ~= "string" or languages == "" then
        languages = "en"
      end
      table.insert(args, "--write-subs")
      table.insert(args, "--sub-langs")
      table.insert(args, languages)
    end

    if item.mute then
      local pluginDir = noctalia.pluginDir() or "."
      table.insert(args, "--exec")
      table.insert(args, "sh " .. util.shellQuote(pluginDir .. "/scripts/strip-audio.sh") .. " {}")
    end
  end

  for _, extra in ipairs(util.splitArgs(cfg("extra_args", ""))) do
    table.insert(args, extra)
  end

  table.insert(args, "--")
  table.insert(args, item.url)
  return args
end

local function start(item)
  item.status = "running"
  item.progress = 0
  item.speed = nil
  item.eta = nil
  item.error = nil
  item.skipped = false
  item.files = {}
  item.logOffset = 0
  item.titleCount = 0
  item.startedAt = os.time()
  local dir = jobDir(item)
  noctalia.mkdirAll(dir)
  noctalia.mkdirAll(folder())
  noctalia.writeFile(dir .. "/config", "")
  local argv = { "sh", "-c", RUNNER, "mdp", dir }
  for _, arg in ipairs(buildArgs(item, dir)) do
    table.insert(argv, arg)
  end
  if not noctalia.runAsync(argv) then
    item.status = "failed"
    item.error = noctalia.tr("errors.spawn_failed")
  end
  saveQueue()
  publish()
end

local function activeCount()
  local count = 0
  for _, item in ipairs(items) do
    if item.status == "running" then
      count = count + 1
    end
  end
  return count
end

local function startNext()
  if paused or #missing > 0 then
    return
  end
  local limit = math.clamp(tonumber(cfg("max_concurrent", 1)) or 1, 1, 3)
  while activeCount() < limit do
    local nextItem = nil
    for _, item in ipairs(items) do
      if item.status == "queued" then
        nextItem = item
        break
      end
    end
    if nextItem == nil then
      return
    end
    start(nextItem)
  end
end

local function trimItems()
  while #items > 100 do
    local removed = false
    for index, item in ipairs(items) do
      if item.status ~= "running" and item.status ~= "queued" then
        table.remove(items, index)
        removed = true
        break
      end
    end
    if not removed then
      return
    end
  end
end

local function enqueue(data)
  if #missing > 0 then
    checkDeps()
  end
  local url = util.normalizeUrl(data.url or "")
  if not util.isUrl(url) then
    noctalia.notifyError(noctalia.tr("notify.failed_title"), noctalia.tr("errors.invalid_url"))
    return
  end
  counter = counter + 1
  local item = {
    id = tostring(noctalia.nowMs()) .. "-" .. tostring(counter),
    url = url,
    title = util.trim(data.title or ""),
    status = "queued",
    progress = 0,
    mode = data.mode == "audio" and "audio" or "video",
    quality = data.quality or cfg("video_quality", "1080"),
    container = data.container or cfg("video_container", "auto"),
    audioFormat = data.audio_format or cfg("audio_format", "mp3"),
    audioQuality = data.audio_quality or cfg("audio_quality", "192"),
    mute = data.mute == true,
    playlist = data.playlist == true,
    subtitles = data.subtitles == true,
    sponsorblock = data.sponsorblock ~= false,
    embedThumbnail = data.embed_thumbnail ~= false,
    embedMetadata = data.embed_metadata ~= false,
    archive = data.archive ~= false,
    playlistItems = util.trim(data.playlist_items or ""),
    createdAt = os.time(),
    files = {},
  }
  table.insert(items, item)
  trimItems()
  saveQueue()
  publish()
  startNext()
end

local function findItem(id)
  for index, item in ipairs(items) do
    if item.id == id then
      return item, index
    end
  end
  return nil, nil
end

local function removeJobFiles(item)
  local dir = jobDir(item)
  for _, name in ipairs({ "output.log", "pid", "exit", "config" }) do
    noctalia.removeFile(dir .. "/" .. name)
  end
end

local function cancel(id)
  local item = findItem(id)
  if item == nil then
    return
  end
  if item.status == "queued" then
    item.status = "canceled"
    saveQueue()
    publish()
  elseif item.status == "running" then
    item.canceling = true
    local pid = readPid(item)
    if pid and processAlive(item) then
      noctalia.runAsync({ "kill", "-TERM", tostring(pid) })
      item.killed = true
    end
    publish()
  end
end

local function resetItem(item)
  removeJobFiles(item)
  item.status = "queued"
  item.progress = 0
  item.speed = nil
  item.eta = nil
  item.error = nil
  item.skipped = false
  item.files = {}
  item.logOffset = 0
  item.titleCount = 0
  item.canceling = nil
  item.killed = nil
  item.exitCode = nil
end

local function retry(id)
  local item = findItem(id)
  if item == nil then
    return
  end
  if item.status == "failed" or item.status == "canceled" then
    resetItem(item)
    saveQueue()
    publish()
    startNext()
  end
end

local function remove(id)
  local item, index = findItem(id)
  if item == nil or index == nil then
    return
  end
  if item.status == "running" then
    cancel(id)
    return
  end
  removeJobFiles(item)
  table.remove(items, index)
  saveQueue()
  publish()
end

local function clearFinished()
  for index = #items, 1, -1 do
    local item = items[index]
    if item.status ~= "running" and item.status ~= "queued" then
      removeJobFiles(item)
      table.remove(items, index)
    end
  end
  saveQueue()
  publish()
end

local function cancelAll()
  for _, item in ipairs(items) do
    if item.status == "queued" then
      item.status = "canceled"
    elseif item.status == "running" then
      item.canceling = true
      local pid = readPid(item)
      if pid and processAlive(item) then
        noctalia.runAsync({ "kill", "-TERM", tostring(pid) })
        item.killed = true
      end
    end
  end
  saveQueue()
  publish()
end

local function removeHistory(index)
  local position = tonumber(index)
  if position and history[position] then
    table.remove(history, position)
    saveHistory()
    publish()
  end
end

local function requeueHistory(index)
  local position = tonumber(index)
  local entry = position and history[position]
  if entry then
    enqueue({ url = entry.url, mode = entry.mode })
  end
end

local function onCommand(command)
  if type(command) ~= "table" or command.nonce == nil or command.nonce == lastCommand then
    return
  end
  lastCommand = command.nonce
  local data = type(command.data) == "table" and command.data or {}
  if command.kind == "enqueue" then
    enqueue(data)
  elseif command.kind == "cancel" then
    cancel(data.id)
  elseif command.kind == "retry" then
    retry(data.id)
  elseif command.kind == "remove" then
    remove(data.id)
  elseif command.kind == "clear_finished" then
    clearFinished()
  elseif command.kind == "cancel_all" then
    cancelAll()
  elseif command.kind == "pause" then
    paused = true
    saveQueue()
    publish()
  elseif command.kind == "resume" then
    paused = false
    saveQueue()
    startNext()
    publish()
  elseif command.kind == "remove_history" then
    removeHistory(data.index)
  elseif command.kind == "requeue_history" then
    requeueHistory(data.index)
  end
end

function update()
  noctalia.setUpdateInterval(1000)
  for _, item in ipairs(items) do
    if item.status == "running" then
      readLog(item)
      if item.canceling and not item.killed then
        local pid = readPid(item)
        if pid and processAlive(item) then
          noctalia.runAsync({ "kill", "-TERM", tostring(pid) })
          item.killed = true
        end
      end
      local exitText = noctalia.readFile(jobDir(item) .. "/exit")
      local code = tonumber(util.trim(exitText or ""))
      if code then
        finish(item, code)
      elseif not processAlive(item) and os.time() - (item.startedAt or 0) > 5 then
        finish(item, -1)
      end
    end
  end
  startNext()
  publish()
end

function onIpc(event, payload)
  if event == "enqueue" then
    enqueue({ url = payload or "" })
  elseif event == "pause" then
    paused = true
    saveQueue()
    publish()
  elseif event == "resume" then
    paused = false
    saveQueue()
    startNext()
    publish()
  elseif event == "cancel-all" then
    cancelAll()
  elseif event == "clear-finished" then
    clearFinished()
  end
end

function onConfigChanged()
  checkDeps()
  startNext()
  publish()
end

function onExit(_, reason)
  if reason ~= "uninstall" then
    saveQueue()
  end
end

function onNotifyAction(id, path)
  if type(path) ~= "string" then
    return
  end
  if id == "open" then
    noctalia.openPath(path)
  elseif id == "reveal" then
    noctalia.revealPath(path)
  end
end

checkDeps()

do
  local rawQueue = noctalia.readFile(QUEUE_FILE)
  if rawQueue then
    local saved = noctalia.json.decode(rawQueue)
    if type(saved) == "table" then
      items = type(saved.items) == "table" and saved.items or {}
      counter = tonumber(saved.counter) or 0
      paused = saved.paused == true
    end
  end
  local rawHistory = noctalia.readFile(HISTORY_FILE)
  if rawHistory then
    local saved = noctalia.json.decode(rawHistory)
    if type(saved) == "table" and type(saved.entries) == "table" then
      history = saved.entries
    end
  end
end

for _, item in ipairs(items) do
  item.logOffset = 0
  item.killed = nil
  if item.status == "running" and not processAlive(item) then
    local exitText = noctalia.readFile(jobDir(item) .. "/exit")
    if tonumber(util.trim(exitText or "")) == nil then
      item.status = "queued"
      item.progress = 0
      item.speed = nil
      item.eta = nil
    end
  end
end

do
  local initial = noctalia.state.get("command")
  if type(initial) == "table" then
    lastCommand = initial.nonce
  end
end

noctalia.state.watch("command", onCommand)
startNext()
publish()
