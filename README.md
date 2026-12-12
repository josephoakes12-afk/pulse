# Pulse

Your project numbers, in the Mac menu bar.

A small native app for accounts, bookings, players, readers, or anything else your sources measure. Connect an API, PostgreSQL, or Supabase. Pick the numbers you care about and leave Pulse running.

<img src="docs/pulse.jpg" width="364" alt="Pulse showing three example projects in its compact Mac menu-bar panel">

## Install

[Download for Mac](https://github.com/josephoakes12-afk/pulse/releases/latest/download/Pulse-0.1.0-macOS.dmg). Open the DMG and drag Pulse to Applications.

[Build from source](docs/development.md).

macOS 14 or later · Apple silicon and Intel

## Get started

1. Open Pulse from Applications.
2. Click **+**, paste your connection details, and add its credential.
3. Choose your metrics and click **Add Project**.

Use the range menu for **24h · 7d · 30d · Lifetime**. Click **ⓘ** to choose headline KPIs, drawer numbers and breakdowns, or the arrow to expand them. Click a project’s name to open the source, or its icon to change it.

Optional native alerts report new activity. Use **Test alert** in Settings to check them.

Choose **System**, **Light** or **Dark** in **Settings → General → Appearance**. Pulse follows your Mac by default. General also includes **Open at Login** and, for direct downloads, **Check for Updates**.

For desktop widgets, right-click the desktop → **Edit Widgets → Pulse**. Choose **Project** or **Overview**; right-click a widget to choose its project and time range. Keep Pulse running for fresh numbers. macOS controls widget refresh timing.

## Your data stays yours

Pulse runs on your Mac. Credentials stay in Keychain; settings and cached numbers stay in Application Support. Connections are read-only. There is no Pulse account or hosted service.

Optional **Settings → iCloud** syncs headline summaries and KPI choices through your private Apple account. A receiving Mac can show those numbers and use them in widgets without database credentials. Keep the collecting Mac running for fresh numbers. iPhone and iPad need a future companion app.

Refreshes run every five minutes while Pulse is open and your Mac is awake. Available history depends on the connected source.

[Connection guide](docs/connections.md) · [Build and contribute](docs/development.md) · [MIT license](LICENSE)
