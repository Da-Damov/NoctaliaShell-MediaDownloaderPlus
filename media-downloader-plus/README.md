# Media Downloader Plus

Download audio and video from the links you already have open, with quality presets, a background
queue, live progress in the bar, and a history of finished files. It is built on `yt-dlp` and
`ffmpeg`, so it works with every site those tools support.

## Plugin

| Field | Value |
| --- | --- |
| ID | `da-damov/media-downloader-plus` |
| Entries | Bar widget: `progress`; panel: `downloader`; service: `queue`; shortcut: `toggle`; launcher provider: `download` |
| Launcher Prefix | `/dl` |

## Requirements

Install `yt-dlp` and `ffmpeg` on `PATH`. The plugin also uses `sh` and `kill` from the normal POSIX
userland. A working network connection is required, and some sites need cookies from a logged-in
browser, which you can enable under Browser cookies.

## Usage

Enable the plugin, then open the main panel:

```sh
noctalia msg panel-toggle da-damov/media-downloader-plus:downloader
```

Paste a link, pick Video or Audio, choose a quality or format, and press Add to queue. The queue
service keeps downloading after the panel closes, and the bar widget shows the current percentage
or the number of waiting jobs.

- **Panel** (`downloader`): the full interface. It also accepts a URL as context:
  `noctalia msg panel-open da-damov/media-downloader-plus:downloader "https://example.com/video"`.
- **Bar widget** (`progress`): click to open the panel, right click to open the plugin settings.
- **Shortcut** (`toggle`): add it in Settings → Control Center. It opens the panel and lights up
  while something is downloading or waiting.
- **Launcher provider** (`download`): type `/dl`, paste a link, and choose a quick preset. An empty
  query lists the panel action, a link found in the clipboard, and recent history.

When a download finishes, a notification offers Open and Show in folder. The History section of
the panel keeps the same actions plus Download again.

## Settings

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `folder` | `folder` | `~/Downloads` | Where finished files are saved. |
| `video_quality` | `select` | `1080` | Quality preselected in the panel. It is a preference: the source must offer it. |
| `video_container` | `select` | `auto` | Container for video downloads. A forced container remuxes the result and can fail when the codecs do not fit. |
| `audio_format` | `select` | `mp3` | Format for audio-only downloads. |
| `audio_quality` | `select` | `192` | Bitrate when converting lossy audio. Ignored for FLAC and WAV. |
| `embed_metadata` | `bool` | `true` | Write title, artist, and other tags into the file. |
| `embed_thumbnail` | `bool` | `true` | Embed cover art when the format supports it. |
| `sponsorblock` | `bool` | `true` | Remove sponsor and intro segments through SponsorBlock. |
| `subtitles` | `bool` | `false` | Download subtitle files for video downloads. |
| `subtitle_languages` | `string` | `en` | Comma-separated subtitle languages, for example `en,ru`. |
| `archive` | `bool` | `true` | Remember downloaded ids and skip them next time. |
| `max_concurrent` | `int` | `1` | Downloads running at once, from 1 to 3. |
| `concurrent_fragments` | `int` | `1` | Fragments fetched in parallel for HLS and DASH streams. |
| `history_limit` | `int` | `50` | Number of entries kept in the history list. |
| `cookies_browser` | `select` | `none` | Browser to read cookies from for private or age-restricted media. |
| `proxy` | `string` | empty | HTTP, HTTPS, or SOCKS proxy for downloads. |
| `rate_limit` | `string` | empty | Speed limit such as `5M` or `800K`. |
| `restrict_filenames` | `bool` | `false` | Use ASCII-only file names. |
| `notify` | `bool` | `true` | Notify when a download finishes or fails. |
| `extra_args` | `string` | empty | Extra `yt-dlp` arguments, split like a shell command line. |

The bar widget has its own settings for the icon and for showing progress text.

## IPC

The queue service accepts these events:

```sh
noctalia msg plugin da-damov/media-downloader-plus:queue all enqueue "https://example.com/video"
noctalia msg plugin da-damov/media-downloader-plus:queue all pause
noctalia msg plugin da-damov/media-downloader-plus:queue all resume
noctalia msg plugin da-damov/media-downloader-plus:queue all cancel-all
noctalia msg plugin da-damov/media-downloader-plus:queue all clear-finished
```

`enqueue` uses the current plugin defaults for mode, quality, and toggles. Use the panel or the
launcher when you want different options.

## Notes

- Downloads are detached `yt-dlp` processes, so they continue when the panel closes or the service
  reloads. Cancelling sends `SIGTERM`; partial `.part` files may remain and are resumed next time.
- Files are written to the configured folder. Queue state, history, per-job logs, and the download
  archive live in Noctalia's per-plugin data directory.
- Network access happens through `yt-dlp`: the media site itself, SponsorBlock when enabled, and
  browser cookie databases when Browser cookies is set. Nothing is sent anywhere else.
- The plugin spawns `yt-dlp`, `ffmpeg`, `sh`, and `kill` only. It does not download or execute code.
- A quality preset is a preference. If the source has nothing at that height, `yt-dlp` picks the
  closest available format.
- Playlist downloads are placed in a subfolder named after the playlist.
- Cookies are read locally by `yt-dlp`. Keep the setting on `none` if you do not need them.
- UI strings ship in English, Russian, Spanish, and French under `translations/`. Other languages
  are handled through Noctalia Translate.
