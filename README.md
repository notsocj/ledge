<p align="center">
  <img src="Branding/AppIcon.svg" width="112" alt="">
</p>

<h1 align="center">Ledge</h1>

<p align="center">
  The MacBook notch, put to work. Free and open source, for Mac and Windows.
</p>

<p align="center">
  <a href="https://github.com/notsocj/ledge/releases/latest"><img src="https://img.shields.io/github/v/release/notsocj/ledge?label=release&color=43689A" alt="Latest release"></a>
  <a href="https://github.com/notsocj/ledge/releases"><img src="https://img.shields.io/github/downloads/notsocj/ledge/total?color=43689A" alt="Downloads"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-43689A" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/Windows-10%2B-43689A" alt="Windows 10 or later">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/notsocj/ledge?color=43689A" alt="MIT license"></a>
</p>

<p align="center">
  <a href="https://github.com/notsocj/ledge/releases/latest/download/Ledge.dmg"><b>Download for Mac</b></a>
  &nbsp;·&nbsp;
  <a href="windows/README.md#install"><b>Windows</b></a>
  &nbsp;·&nbsp;
  <a href="#install">Homebrew</a>
  &nbsp;·&nbsp;
  <a href="#build-it-yourself">Build it yourself</a>
  &nbsp;·&nbsp;
  <a href="https://keepledge.vercel.app">Website</a>
</p>

<p align="center">
  <img src="docs/readme/ledge.gif" width="100%" alt="The Ledge island: closed in the notch, a meeting alert sliding out, then opening on Home and moving through Music, Stats, Ports and Colors">
</p>

Ledge turns the MacBook notch into a small, quiet island of everyday tools. Hover the notch and it
opens: the song that's playing, your next event and your Claude limit, with every other tool a tab away.
Point at the song for its controls, or click the date for the week. Brief
alerts (volume, battery, a meeting starting, an AI agent waiting on you) expand the same island in place,
then it settles back to its compact shape. On Macs without a notch it sits at the top of the screen as a pill, and on Windows
it floats as a pill at the top centre of the screen.

## Install

[Download Ledge.dmg](https://github.com/notsocj/ledge/releases/latest/download/Ledge.dmg), open it and
drag Ledge to Applications. Or with Homebrew:

```sh
brew tap notsocj/ledge && brew trust notsocj/ledge
brew install --cask notsocj/ledge/ledge
```

Ledge needs macOS 14 or later on Apple Silicon. Releases are signed and notarized by Apple.

Starting with 0.1.4, Ledge checks for updates automatically. Use **Check for Updates…** in its menu,
or turn automatic checks off in **Settings → Updates**. You choose when to install and relaunch.
Copies older than 0.1.4 need one manual update to get the updater.

Use **Preview notification** in the Mac menu or Settings to try the island's animation. Notification
sounds can be switched off in Settings. Important alerts go first, repeats are grouped, and pending
alerts expire rather than appearing late after you close Home.

### Windows

Download `Ledge-win-Setup.exe` from the newest
[Windows release](https://github.com/notsocj/ledge/releases) and run it; it installs without admin rights
and keeps itself up to date. It needs Windows 10 (2004) or later. The Windows version has the island,
personas and setup, now playing, calendar (from an ICS link), timer, ports, clipboard, shelf, color
picker and the same alerts, including Claude Code and Codex. Everything about it, from building it to
releasing it, is in [windows/README.md](windows/README.md).

## How it works

<img src="docs/readme/moments.png" width="100%" alt="Three states of the island: closed in the notch with music on one side and a timer on the other; a meeting alert growing out of the notch; and open on Home with the song, the next event and the Claude limit">

## What you do decides what you get

On first launch you tell Ledge what you do: Developer, Designer, Creator, Student, Professional or
Essentials. Each one ranks the tools, so Ledge switches on what fits, puts your most-used tabs nearest
the notch, and chooses what Home and the closed notch show.

<img src="docs/readme/personas.png" width="100%" alt="Home for each of the six personas, each leading with different tools">

Pick more than one and each tool takes its best rank; the first one you picked breaks ties and
decides Home. Change it any time in Settings, where every tool can also be switched on or off.

## Tools

<table>
  <tr>
    <td width="50%"><img src="site/assets/tab-music.png" alt="Music tab with synced lyrics"><br><b>Now playing</b>, from any app or only Spotify, with synced lyrics</td>
    <td width="50%"><img src="site/assets/tab-stats.png" alt="Stats tab"><br><b>Stats</b>: CPU, memory, network, battery, Claude and Codex limits</td>
  </tr>
  <tr>
    <td><img src="site/assets/tab-ports.png" alt="Ports tab"><br><b>Ports</b>: what's running on localhost, and stop it</td>
    <td><img src="site/assets/tab-colors.png" alt="Colors tab"><br><b>Colors</b>: pick from anywhere on screen, keep a palette</td>
  </tr>
</table>

**In the island:** Home · Now playing with synced lyrics · File shelf · Color picker · Clipboard
history · Timer and focus sessions · Notes · System stats · Localhost ports · Calendar week on Home · Optional F1 companion

**F1 companion** is off by default. Enable it in Settings → In the island on Mac, or the Windows
tool settings. It shows a next-race countdown, the weekend schedule in your local time and the
latest published podium. While F1 is your selected tab, the closed island shows its countdown; hover it
to open the weekend. Choose another tab, like Home, and the closed island goes quiet. Active timers, music
and ordinary notifications keep priority. Countdown ticks are quiet and opening uses the existing
island animation. Data comes from [Jolpica](https://jolpi.ca/): this is a schedule/results companion,
not live timing. After the scheduled start it shows “Results pending” while publication catches up.
Saved data stays available offline, with its update status. Missing session times are marked TBC.

**Everywhere:** Volume and brightness in the notch · Battery and AirPods alerts · Meeting countdown ·
Agent alerts for Claude Code and Codex · Mic mute · Mic and camera in use · Window snapping · Keep
awake · Screenshots · Audio output switching · World clock · Menu bar icon settings

| Shortcut | Does |
| --- | --- |
| ⌃⌥ ← → ↑ ↓ | Snap the front window to a half of the screen |
| ⌃⌥ ↩ | Fill the screen with the front window |
| ⌃⌥ S | Screenshot an area (saved, copied, and put on the shelf) |
| ⌃⌥ P | Pick a color anywhere on screen |
| ⌃⌥ M | Mute or unmute the microphone |

Mute, keep awake, screenshots, the color picker and sound output are also in Ledge's menu bar menu, and
keep awake is the eye at the end of the island's top row.

## Privacy

Everything stays on the Mac. Clipboard history is kept in memory only, and items password managers
mark as secret are skipped. Notes are a file in `~/Library/Application Support/Ledge`. Calendar
events are read through macOS's own calendar access and never leave the Mac.

Optional features use the network: synced lyrics are looked up on [LRCLIB](https://lrclib.net) by song
title and artist, and the Claude usage meter asks Anthropic's API using the login Claude Code already
saved in your Keychain (read only; Ledge never refreshes or changes it).

When explicitly enabled, F1 fetches public schedules/results from `api.jolpi.ca` and caches them
locally; no account or API key is needed and no personal content is sent. Normal refreshes are
30 minutes apart (5 minutes while results are pending). Turning it off cancels requests and polling.
Jolpica receives normal network information such as IP address and the Ledge version in the user-agent.
The Mac updater also checks the signed update feed as described above.
Jolpica's data is [CC BY-NC-SA 4.0](https://github.com/jolpica/jolpica-f1/blob/main/TERMS.md).

Agent alerts, when you connect them in Settings, add a small command to `~/.claude/settings.json`
and `~/.codex/config.toml`. Ledge asks first, saves a backup of each file next to it, and keeps an
existing Codex `notify` command working by running it afterwards. Disconnect removes it again.

## Build it yourself

Requires macOS 14 or later, Apple Silicon, Xcode (Swift 6) and CMake.

```bash
./build.sh && open build/Ledge.app
```

`build.sh` fetches and builds [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter),
builds the app, and assembles `build/Ledge.app`. Tests: `swift test`.

Builds are signed ad hoc, for the Mac they're built on. macOS treats each build as a new app, so after
rebuilding, remove and re-add Ledge under System Settings › Privacy & Security › Accessibility.

To review the design without clicking through it, `open build/Ledge.app --args --snapshot <folder>`
renders every persona, tab, setup step and closed-notch banner to PNGs and quits. It previews layouts
without changing your settings.

For notifications alone, `open build/Ledge.app --args --notification-preview <folder>` renders a
six-state contact sheet and individual native previews without starting tools or reading your settings.
Add `--notification-motion` to capture 30 fps sequences in `<folder>/frames`, `interruption-frames`
and `reduced-motion-frames`. The existing island widens and deepens with a gentle jelly rebound while
text stays steady below the physical camera cutout, then contracts with a faster ease-out. No separate
notification pill is added. Reduce Motion uses a fade,
and keyboard feedback (volume, brightness, microphone, screenshot and color picker) appears immediately.

`open build/Ledge.app --args --home-music-preview <folder>` captures Home's music/calendar row,
calendar-first and music-only layouts, and the empty player with demo content and no live integrations.

`open build/Ledge.app --args --f1-preview <folder>` captures the native F1 weekend, compact countdown,
results-pending and empty states with fixed demo data, without contacting Jolpica or changing settings.

## Layout

```
Sources/Ledge/
  LedgeApp.swift       app entry, menu bar item, Settings window
  NotchPanel.swift       the island window, hover, banners, tool wiring
  NotchView.swift        island shell: closed states, tab icons, open layout
  Design.swift           colours, type scale, motion, notch shape, icons, buttons
  Persona.swift          personas and how they merge into a layout
  Preferences.swift      tools, switches, Settings
  Onboarding.swift       setup inside the island
  MediaTab.swift, NowPlaying.swift, Lyrics.swift, Usage.swift
  Tools/                 one file per tool
Icons/                   Solar icons (SVG) and the Claude and Codex marks
Tests/LedgeTests/
windows/                 Ledge for Windows (WPF, .NET 9); see windows/README.md
```

## Credits

- Icons: [Solar](https://www.figma.com/community/file/1166831539721848736) by 480 Design, CC BY 4.0,
  via [Iconify](https://iconify.design). Credited in Settings as the license requires.
- Now playing: [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) by Jonas van den
  Berg, BSD 3-Clause; its license ships inside the app.
- Synced lyrics: [LRCLIB](https://lrclib.net).
- The Claude and Codex marks belong to Anthropic and OpenAI and identify whose usage is shown.
- Windows: [Poppins](https://github.com/itfoundry/Poppins) (SIL Open Font License), [Ical.Net](https://github.com/rianjs/ical.net)
  and [Velopack](https://velopack.io) (both MIT); see [windows/README.md](windows/README.md#credits).

## Releasing

This section is the Mac release; Windows releases are a `windows-v` tag, see
[windows/README.md](windows/README.md#releasing).

`./build.sh dmg` also packs `site/Ledge.dmg`. `./build.sh release` signs that DMG with your Developer
ID, sends it to Apple for notarization, staples the ticket, checks that Gatekeeper accepts it, and
publishes it as the GitHub Release for the version in `Info.plist` (bump both
`CFBundleShortVersionString` and `CFBundleVersion` first). The site's Download buttons and the
[Homebrew cask](https://github.com/notsocj/homebrew-ledge) both fetch `releases/latest/download/Ledge.dmg`.
The build includes Sparkle and signs its nested helpers before signing Ledge. It needs, once:

1. A **Developer ID Application** certificate: Xcode › Settings › Accounts › Manage Certificates › + ›
   Developer ID Application.
2. Notarization credentials saved in your keychain: `xcrun notarytool store-credentials ledge`
   (it asks for your Apple ID, team ID and an app-specific password from account.apple.com).
3. The Sparkle Ed25519 private key in the login Keychain under account `com.ledge.Ledge`. The public
   key is in `Info.plist`; never commit or print the private key. On a new release machine, securely
   transfer that existing key rather than generating a replacement for shipped apps.

The release script creates and verifies a signed `site/appcast.xml` with a version-specific archive
URL after notarization. Commit and deploy that file only after the GitHub release is published. Add
release notes at `releases/mac-<version>.md` before building to embed them in the feed. Published DMGs
are immutable: use a new version for any change. Update archives are verified before extraction;
the feed is signed too. Profile reporting and unattended installation are disabled.

Downloads per release: `gh api repos/notsocj/ledge/releases --jq '.[] | "\(.tag_name) \(.assets[0].download_count)"'`.

Builds are signed with the Developer ID whenever the certificate is present, with the hardened runtime
and the calendar entitlement in `Ledge.entitlements`.

## Showreel and README pictures

`video/` is a Remotion project (`cd video && npm i && npm run dev` to preview). It holds:

- `LedgeShowreel`, a 42-second motion showreel voiced and scored with ElevenLabs (voice: Justin Case).
- `LedgeOneTake`, a 29-second cut with one continuous camera that follows a cursor across a MacBook
  and dives into the notch. Its camera is simulated in `video/src/onetake/rig.ts`.
- `ReadmeLoop`, `ReadmeMoments` and `ReadmePersonas`, the pictures in this README (`video/src/readme`).

Render with `npx remotion render <id> out/<name>.mp4`; the README loop is
`npx remotion render ReadmeLoop ../docs/readme/ledge.gif --codec gif --every-nth-frame 2`, and the stills
`npx remotion still ReadmeMoments ../docs/readme/moments.png` (same for `ReadmePersonas`). The island
images in `video/public/img/readme` are made with `--snapshot` and cropped with `site/crop.swift`; the two
videos keep the older design's images in `video/public/img`.

## Contributing

Issues and pull requests are welcome. Run `swift test` before sending a change, and use
`--snapshot` (see Building) to check how it looks across personas. For the Windows version, run
`dotnet test windows/Ledge.Tests`; its `--snapshot` works the same way, and CI renders it on every push
(see [windows/README.md](windows/README.md#snapshots)).

## Known gaps

- Lyrics come from a crowd-sourced service without a lyrics license.
- The Claude usage endpoint is undocumented; check Anthropic's terms for this use of Claude Code's login.
- Now playing and brightness use private macOS APIs that can change in updates.
- Confirm the Ledge name with a trademark search.
