# Ejector

**macOS says a disk can't be ejected "because one or more programs may be using it" — and won't tell you which one. Ejector does, and lets you quit it.**

[中文](README.zh-CN.md) · [Download](../../releases/latest) · [How it works](#how-it-works)

![Ejector preview](docs/screenshots/hero-en.png)

![Platform](https://img.shields.io/badge/macOS-14%2B-blue)
![Swift](https://img.shields.io/badge/Swift-6.4-orange)
![Size](https://img.shields.io/badge/App-%3C1%20MB-success)
![Dependencies](https://img.shields.io/badge/dependencies-none-brightgreen)
![Tests](https://img.shields.io/badge/tests-30%20passing-success)
![License](https://img.shields.io/badge/license-MIT-lightgrey)

## Why

When macOS refuses to eject an external disk, the only options it gives you are *Cancel* and *Force Eject* — it never names the process, and it never offers to quit it first. If you force it, you risk losing unsaved work; if you cancel, you have to hunt through Activity Monitor.

Ejector fills that gap:

- Lists who is blocking the eject — name, PID, user, reason (reading, writing, working directory, or declared to Disk Arbitration) and the file involved.
- Quits one process or all of them, with a single admin prompt only when a root process is involved.
- **Fix & eject**: one click loops *quit → retry* until the disk is really gone.
- Re-checks afterwards and only tells you it's safe to unplug once the volume is **actually** gone.
- Works for root daemons too (`mds`, `fseventsd`, `backupd`), which a normal user can't even see with `lsof`.

## Screenshots

![Ejector running on macOS](docs/screenshots/screen-en.png)

| Inspector window | Menu bar item |
| --- | --- |
| ![Inspector](docs/screenshots/window-en.png) | ![Menu bar](docs/screenshots/menu-bar.png) |

The app ships in English and Simplified Chinese, follows the system language, and accepts
`--lang en|zh`. Screenshots are real captures of the running app with a demo diagnosis —
no mockups.

Ejector is a menu bar app: it lives as the ⏏ icon in the menu bar. If you'd rather see it in
the Dock, enable **Show icon in Dock** from its menu. **Launch at login** is a checkbox in
the same menu (System Settings → General → Login Items after that).

## Install

### Download the `.dmg`

Grab the latest `Ejector-<version>.dmg` from [Releases](../../releases/latest), open it, and drag **Ejector** into *Applications*.
Then double-click **Ejector** in *Applications*: the app has an icon there, and it puts ⏏ in the
menu bar. Nothing appears in the Dock unless you turn on *Show icon in Dock*.

> The build is **ad-hoc signed, not notarized** (there is no Apple Developer ID behind this project yet). On first launch macOS may block it: right-click the app → **Open**, or run
> `xattr -dr com.apple.quarantine /Applications/Ejector.app`.

### Build from source

Requirements: macOS 14+, Command Line Tools (`xcode-select --install`). No Xcode, Homebrew, Node or any runtime needed.

```bash
git clone <repo> && cd ejector
bash scripts/build-app.sh      # builds release and packages dist/Ejector.app
open dist/Ejector.app          # ⏏ appears in the menu bar
```

Or build the DMG yourself:

```bash
bash scripts/build-dmg.sh      # → dist/Ejector-<version>.dmg
```

Uninstall: quit from the menu, turn off *Launch at login* if you enabled it, then delete the app.
No installer, no background helper, no kernel extension.

## How it works

Ejector doesn't guess and doesn't scan the whole system. It asks the system who is refusing, then looks up what that process has open.

```
Click "Inspect & eject…"
        │
        ▼
 getmntinfo lists ejectable volumes ──► diskutil unmount <mount>
                                            │ refused
                                            ▼
                     parse stderr: "dissented by PID 1234 (/path)"
                                            │
             ┌──────────────────────────────┴──────────────────────────────┐
             ▼                                                             ▼
   lsof -n -P -F pcuftan -- <mount>                          ps / proc_pidpath
   (scoped to the mount point)                                (name, path, user)
             └──────────────────────────────┬──────────────────────────────┘
                                            ▼
                    merge & dedupe → blocker list (reason / root / writing / daemon)
                                            │
                                            ▼
             SIGTERM → wait 2s → SIGKILL (on EPERM: one osascript admin prompt)
                                            │
                                            ▼
                  getmntinfo: is the volume still mounted?
                     ├─ yes → retry diskutil (each attempt names one dissenter)
                     └─ no  → ejected, safe to unplug
```

Design decisions that came out of testing on real hardware (see [`docs/adr/0001-architecture.md`](docs/adr/0001-architecture.md)):

1. **Disk Arbitration's dissent is the authoritative source.** A failed `diskutil unmount` prints `dissented by PID <pid> (<path>)`, even for root processes — information the GUI never surfaces.
2. **Loop, because it names one process at a time.** With two holders you need *unmount → parse → quit → retry*, up to 5 rounds.
3. **Trust the mount table, not the exit code.** `diskutil` was observed returning failure while the volume was already unmounted; success is decided by `getmntinfo`.
4. **Scope `lsof` to the mount point.** A bare `lsof` full-table scan hung for over 60 seconds on the test machine; scoped calls take milliseconds. Unprivileged `lsof` only sees the current user, so root blockers come from the DA dissent plus admin termination.

## Permissions & safety

- **Zero privilege at rest.** Diagnosis only runs `diskutil`, `lsof` and `ps` as the current user. No privileged helper is installed, no daemon runs in the background.
- **One admin prompt, only when needed.** Quitting a root process goes through `osascript … with administrator privileges`; nothing is elevated otherwise.
- **Paths and metadata only.** Ejector never reads file contents and never caches them.
- **No network.** There is no networking code in the app.
- Quitting a process is destructive: unsaved work may be lost. Ejector asks per process, and asks twice for system daemons (`mds` and friends may be restarted immediately by `launchd` — that's the OS, not a failure).

## Command line

The same engine is available as `ejectorctl`, handy for scripts and debugging:

```bash
.build/debug/ejectorctl list                              # ejectable external volumes
.build/debug/ejectorctl holders  "/Volumes/MyDisk"        # who has files open (no unmount attempt)
.build/debug/ejectorctl diagnose "/Volumes/MyDisk"        # try unmount + diagnose (really tries)
.build/debug/ejectorctl unmount  "/Volumes/MyDisk" --kill --force
```

Exit codes: `0` success, `2` blocked by processes, `3` bad arguments, `4` needs admin / volume missing, `5` execution failed.

## Limitations

- Kernel-level holders (e.g. a corrupted filesystem) are invisible; the app says so explicitly instead of pretending success.
- Quitting a process can lose unsaved data (see safety notes).
- Unprivileged `lsof` can't see other users' processes; root blockers rely on the DA dissent.
- Not implemented yet: Spotlight index exclusion helper, automatic force-unmount of a stuck volume, App Store distribution.
- *Fix & eject* can't help when the holder is invisible (kernel, corrupt filesystem); it reports that state instead of looping forever.

## Build & verify

```bash
bash scripts/verify.sh   # build → 30 unit tests → real APFS image e2e → app bundle → CLI smoke
```

The e2e test mounts a temporary APFS disk image, holds it open from a real process, and verifies diagnose/kill/unmount end to end. No real disk is touched.

If you don't have Xcode (no SwiftUI previews), you can still render the UI offscreen:

```bash
swift build
./.build/debug/Ejector --demo-window --lang en               # show the inspector with demo data
./.build/debug/Ejector --snapshot --lang en /tmp/win.png     # render the window offscreen
./.build/debug/Ejector --popup-menu                          # pop the menu bar menu for screenshots
```

## Project layout

```
Sources/EjectorCore/      pure logic (testable, no UI)
  MountTable.swift        getmntinfo mount table
  CommandRunner.swift     process execution with timeouts
  Dissenter.swift         parses diskutil's DA dissent
  Lsof.swift              mount-point-scoped lsof parsing
  ProcessInspector.swift  ps / proc_pidpath / kill(pid, 0)
  ProcessTerminator.swift plain termination + osascript elevation
  Blocker.swift           merges "system dissent" and "open files"
  EjectorEngine.swift     diagnosis & unmount orchestration
  Repair.swift            the "Fix & eject" loop (kill → retry)
  L10n.swift              English / Simplified Chinese strings
Sources/EjectorCLI/       ejectorctl
Sources/Ejector/          AppKit menu bar app (LoginItem.swift wraps SMAppService)
Assets/AppIcon.icns       app icon (regenerate: bash scripts/make-icon.sh)
Tests/EjectorCoreTests/   Swift Testing unit tests
scripts/verify.sh         full verification entry point
scripts/make-icon.sh      regenerate the app icon
scripts/make-hero.sh      regenerate README hero images
docs/adr/                 design decisions
```

## Roadmap

- [x] Launch at login (`SMAppService.mainApp`, menu toggle)
- [x] One-click fix: automatically quit all blockers until the eject succeeds
- [x] English + Simplified Chinese, with matching screenshots
- [ ] Spotlight index exclusion helper (`mdutil -i off`, requires admin)
- [ ] Developer ID signing + notarization so the download opens without a Gatekeeper detour

## License

[MIT](LICENSE) © 2026 Zihan Wang
