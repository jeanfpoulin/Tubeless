<p align="center">
  <img
    src="priv/static/images/logo-white-wordmark-with-background.png"
    alt="Tubeless logo"
    width="1000"
  />
</p>

<div align="center">

[![](https://img.shields.io/github/v/release/jeanfpoulin/Tubeless?style=for-the-badge&color=purple)](https://github.com/jeanfpoulin/Tubeless/releases)
[![](https://img.shields.io/github/actions/workflow/status/jeanfpoulin/Tubeless/release-please.yml?style=for-the-badge)](https://github.com/jeanfpoulin/Tubeless/actions/workflows/release-please.yml)
[![](https://img.shields.io/github/license/jeanfpoulin/Tubeless?style=for-the-badge&color=ee512b)](LICENSE)

</div>

<div align="center">

# Your next YouTube media manager

</div>

## Table of contents

- [What it does](#what-it-does)
- [What's new in this fork](#whats-new-in-this-fork)
- [Features](#features)
- [Screenshots](#screenshots)
- [Installation and configuration](#installation-and-configuration)
- [Migrating from Pinchflat or another Tubeless image](#migrating-from-pinchflat-or-another-tubeless-image)
- [Documentation](#documentation)
- [Contributing](#contributing)
- [Stability disclaimer](#stability-disclaimer)
- [Legal Use \& Disclaimer](#legal-use--disclaimer)
- [License](#license)

> [!IMPORTANT]
> Tubeless is the actively developed successor to [Pinchflat](https://github.com/kieraneglin/pinchflat). The original `CommunityMaintained/tubeless` repository was taken down, and the `GhostMaintainers/Tubeless` archive only receives dependency updates. This repository picks up development from there: new features, bug fixes, and performance work. Your existing Pinchflat or Tubeless database works as-is.

## What it does

Tubeless is a self-hosted app for downloading YouTube content, built on [yt-dlp](https://github.com/yt-dlp/yt-dlp). It's lightweight, self-contained, and easy to use. You set rules for how to download content from YouTube channels or playlists, and it does the rest, checking for new content on a schedule. It's a good fit for feeding a media center (Plex, Jellyfin, Kodi), building a podcast library, or archiving media.

Tubeless is best suited to channels and playlists, though you can also add single videos by link. It isn't meant for watching content in the app. It downloads to disk, and you watch with a media center app or VLC.

If it doesn't fit your use case, please open a feature request. You can also look at these alternatives: [Youtarr](https://github.com/DialmasterOrg/Youtarr), [Tube Archivist](https://github.com/tubearchivist/tubearchivist), [ytdl-sub](https://github.com/jmbannon/ytdl-sub), and [TubeSync](https://github.com/meeb/tubesync).

> **Legal:** Tubeless is a self-hosted automation tool for content you have the right to access and copy. It contains no DRM circumvention and is not affiliated with YouTube, Google, Plex, or Jellyfin. It's provided free, as-is, with no warranty and no liability. See [DISCLAIMER.md](./DISCLAIMER.md) and [LICENSE](./LICENSE). You must accept the terms on first startup.

## What's new in this fork

These features and fixes were added after development moved to this repository.

### Plex integration

- **Library refresh after each download.** Tubeless asks Plex to scan only the folder that changed, so new media shows up without a full library scan. Scans are debounced to about 30 seconds.
- **Playlist sync.** Each playlist source can be mirrored into a Plex playlist with the same name, in the source's playlist order. Tracks are matched by file path.
- **Optional removal of stale songs.** When turned on, songs that are no longer in the source are also removed from the Plex playlist. It's off by default, so playlists only grow unless you choose otherwise.
- **Manual sync.** **Sync to Plex now** in a source's Actions menu, and **Sync all to Plex** in Settings, bring media downloaded before Plex was set up into the library and playlists. Neither downloads anything.
- **Path mapping** for when Plex mounts your media folder at a different path than Tubeless does.
- A **Test** button checks the server URL and token. The token is only sent in the `X-Plex-Token` header.

### Downloading

- **Add a single video by link.** Each source page has an **Add to queue** box. Paste a YouTube or YouTube Music link (`watch`, `youtu.be`, Shorts, live, or embed) or a bare video ID. Tubeless looks it up, stores it on that source, and queues the download. Videos that are already downloaded, or that the source's profile would skip, are reported instead of queued.
- **Replace unavailable videos.** A new opt-in setting handles videos that become unavailable (members-only, private, or removed). Tubeless searches regular YouTube for the same title and keeps only candidates whose duration is within 3 seconds and that aren't already in the source. It downloads the first match and marks the original as replaced. This helps most with music playlists, where the same track is often uploaded more than once. A replacement that fails is never replaced again, so replacements can't chain.
- **Unavailable videos page.** Tools → Unavailable lists every video marked unavailable across all sources, newest first. Each row shows yt-dlp's reason, whether the video was replaced or skipped, and a link to the original.

### Job queue control

- **Pause and resume all queues** from Tools → Diagnostics. Running jobs finish, and nothing is cancelled or lost.
- **Run next job.** Run one job at a time, even while the queues are paused, to step through the queue and see each result before running the next.

### Performance

- **Faster source pages and pending counts.** Rewrote the "already being downloaded" check so it runs once per query instead of once per media item. This makes a big difference on libraries with a long download history.
- **Faster job cleanup.** New database indexes let the background job pruner jump straight to old jobs instead of scanning the whole job table, which used to hold the write lock for seconds on every run.
- **Faster diagnostics page.** The orphaned-tasks check now uses a single set-difference pass and caches its result for five minutes.

### Build fixes

- ffmpeg is pinned to a yt-dlp FFmpeg-Builds release that still exists, since older autobuild releases get pruned and break the image build.

## Features

The full feature set, including everything Tubeless inherited and added before this fork:

- **Channels and playlists on autopilot.** Rules-based downloads with scheduled indexing. Channels are indexed one tab at a time (videos, Shorts, livestreams), so nothing gets skipped.
- **Fast indexing.** Polls RSS feeds (or the YouTube Data API, with round-robin across multiple keys) every 10 minutes to pick up new uploads within minutes.
- **Indexing and download cutoff dates** to skip old content, which saves a lot of time on large channels.
- **Media profiles** for reusable download rules: resolution, audio and video codec preferences, container, Shorts and livestream handling, subtitles, thumbnails, metadata, and NFO files.
- **SponsorBlock**, with separate lists of categories to remove and categories to mark as chapters.
- **Filters** by title regex and by minimum and maximum duration. The Skipped tab shows why each item was skipped.
- **Option to ignore YouTube's AI-upscaled ("Super Resolution") formats.**
- **Media center output.** Jellyfin and Kodi NFO files plus series artwork, with flexible output path templates.
- **Podcasts.** RSS and OPML feeds served by Tubeless itself, or a static mode where an external web server (nginx, for example) hosts the library and feeds. Tubeless never has to be exposed in that mode.
- **Reconcile.** After you change output templates or other path settings, a dry-run plan moves existing files to match, without re-downloading. Optional online and full modes also backfill missing thumbnails and subtitles and re-download files in the wrong format.
- **Retention and quality upgrades.** Deletes old media automatically and re-downloads after a delay to get better quality.
- **Proxy support.** A manual proxy URL, or a `proxy.json` list with a random proxy picked per request.
- **Cookies support** for content that needs a signed-in session.
- **yt-dlp update policies:** stable, nightly, frozen nightly, pinned version, or nightly until stable catches up.
- **Notifications** through [Apprise](https://github.com/caronc/apprise), plus user scripts that run on media lifecycle events.
- **Diagnostics.** Queue health with requeue, reset, and delete actions, plus a stalled-job finder, database size statistics, online compaction, and integrity checks.
- **Offline database maintenance mode** (`MAINTENANCE_MODE`) for backups and repairs with the app stopped.
- **Prometheus metrics** and pre-built Grafana dashboards.
- **Single container with no external dependencies.** SQLite, background jobs, and the web UI all run in one image.

## Screenshots

<div align="center">

<img src="priv/static/images/app-form-screenshot.jpg" alt="Tubeless screenshot" width="1000" />
<img src="priv/static/images/app-screenshot.jpg" alt="Tubeless screenshot" width="1000" />

</div>

## Installation and configuration

#### Docker Compose (recommended)

```yaml
services:
  tubeless:
    image: ghcr.io/jeanfpoulin/tubeless:latest
    environment:
      # Set the timezone to your local timezone
      - TZ=America/Chicago
    ports:
      - '8945:8945'
    volumes:
      # Replace /host/path/to/config and /host/path/to/downloads
      # below with the paths of your choosing
      - /host/path/to/config:/config
      - /host/path/to/downloads:/downloads
```

Then open `http://<your-host>:8945`.

Common environment variables:

| Variable                    | Description                                                                         |
| --------------------------- | ----------------------------------------------------------------------------------- |
| `TZ`                        | Timezone used for schedules and displayed times                                     |
| `YT_DLP_WORKER_CONCURRENCY` | How many yt-dlp jobs run at once (default `2`). Lower it if YouTube rate-limits you |
| `PODCAST_PATH`              | Root of the static podcast library (default `<downloads>/podcasts`)                 |
| `MAINTENANCE_MODE`          | `true` boots into offline database maintenance mode instead of the app              |
| `LOG_LEVEL`                 | `debug`, `info`, `warning`, or `error`                                              |

## Migrating from Pinchflat or another Tubeless image

The database format is compatible, so no manual changes are needed. Stop the old container, change the image reference, and recreate it. Your `/config` and `/downloads` volumes carry over unchanged, and any pending migrations run on first boot.

```text
ghcr.io/kieraneglin/pinchflat:latest           →  ghcr.io/jeanfpoulin/tubeless:latest
ghcr.io/communitymaintained/tubeless:latest    →  ghcr.io/jeanfpoulin/tubeless:latest
ghcr.io/ghostmaintainers/tubeless:latest       →  ghcr.io/jeanfpoulin/tubeless:latest
```

> [!WARNING]
> Migrating from Pinchflat is one-way. Tubeless develops independently and doesn't guarantee compatibility with Pinchflat, so there is no supported way back once you've migrated. Back up your `/config` directory before switching if you want a safety net.

## Documentation

The original Tubeless wiki was taken down along with its repository. Until a new wiki is up:

- [DEVELOPMENT.md](DEVELOPMENT.md) covers indexing, proxies, podcasts, reconcile, database maintenance, Plex, and other features in depth.
- [Pinchflat's wiki](https://github.com/kieraneglin/pinchflat/wiki) still applies to most of the basics: installation, output templates, cookies, and media center setup.

## Contributing

PRs are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) and [DEVELOPMENT.md](DEVELOPMENT.md) to get started. Commits follow [Conventional Commits](https://www.conventionalcommits.org/), and releases are cut automatically by release-please.

## Stability disclaimer

This software is in active development, and anything can break at any time. There are no guarantees about the stability of this software, forward compatibility of updates, or the integrity of your data. Back up your `/config` directory.

## Legal Use & Disclaimer

This project is intended **only** for downloading and managing content you have the legal right to access and copy (for example, your own uploads, public-domain works, or content licensed for download). You are responsible for complying with copyright law, platform terms of service, and any applicable regulations.

**Not legal advice.** This repository provides software only. It is not affiliated with YouTube, Plex, Jellyfin, or any other platform. The authors and contributors do not endorse or encourage unauthorized copying, circumvention of access controls, or other unlawful use.

If you plan to use this project publicly, make sure your usage and documentation do **not** promote or facilitate infringement or bypass of technical protection measures.

## License

See the [LICENSE](LICENSE) file.
