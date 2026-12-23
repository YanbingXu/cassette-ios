# Cassette v1.2 Verification & Acceptance Closure Evidence

Date: 2026-12-24  
Environment: Apple M4 Pro · macOS 15.7.4 · Xcode 26.3 (`17C529`) · iOS 26.2 SDK & Simulator Runtime

## 1. Acceptance Findings Resolved (R01–R06)

| Workstream | Finding IDs | Fix Summary | Verification Evidence |
|---|---|---|---|
| **R01 Storage & Lifecycle** | P0-03, P0-04, P1-05, P1-06, P1-09 | Write-ahead `journal.json` + isolated `Quarantine/` restores live tape directory on delete-crash; `pressEject()` persists resume before clearing `activeTape`; off-main-thread `commitImportAsync` + real PCM decode probe in `inspectAudioFile`; ticket-safe async start/seek cancellation; freshest interruption position + `nonisolated` `MPMediaItemArtwork` for Now Playing. | `Scripts/test-core.sh` (`Delete-Journal Crash Recovery`), `Scripts/test-audio.sh`, Simulator launch without Swift 6 isolation trap |
| **R02 3D Geometry & Rendering** | P1-01, P1-03, P2 | Added independent `Part.middleGear = 18` rotating around `(0, -11.5)` (fixes right-edge protrusion); door hinge swings **outward (+Z)** via `-u.params.y`; `slotIndex` advances only after `makeRenderCommandEncoder` succeeds; dynamic per-theme stamps (`T-01`, `B-02`, `C-03`); refined `C-03` studio PCB; exact `59×10.6 mm` / `640×115 px` 1:1 album cover art mapping. | `themes/t01-silver.png`, `themes/t01-door-open.png`, `themes/b02-blue-silver.png`, `themes/c03-transparent.png` |
| **R03 Live Stereo TapeDSP & Unified SFX** | P0-01, H10 | Upgraded `TapeDSPProcessor` to stereo with head bump (~110 Hz), soft-clip saturation, HF roll-off, Wow/Flutter, decorrelated stereo tape hiss, brickwall limiter; wired LIVE into `TapeAudioEngine` via `AVAudioSourceNode` (`DSPPlaybackCore`); attached `MechanicalFeedback` SFX to the shared `TapeAudioEngine` mixer (bypassing DSP). | `Scripts/test-core.sh` (`Stereo TapeDSP 100 toggles`), `Scripts/test-audio.sh` |
| **R04 Winding, Jam & VoiceOver** | P1-04, P1-10 | Signed circular winding bound to actual left/right reel centers (no `abs()` shake cheating); live `manualWindAngle` drives GPU reels & gears under finger; `triggerTapeJam()` rejects `.failed`; removed `.accessibilityElement(children: .ignore)` from container wrapping `Auto-Wind Tape` and 3D keys. | `DeckPlayerScreen.swift`, `PlayerController.swift`, `Scripts/test-core.sh` |
| **R05 Dark Studio Immersion & Direct 3D Keys** | User Acceptance + UX Gap | Dark industrial studio theme (`#0A0B0F`), removed duplicate second row of SwiftUI buttons in favor of **direct 1:1 hit-testing on the 6 physical 3D Walkman keys** (`REW`, `PLAY`, `PAUSE`, `STOP`, `FWD`, `EJECT`), 4 original illustrated 512×512 retro album covers (`Core/ArtworkGenerator.swift`), inline iPhone album cassette strip, full-height iPad 2-column album gallery, Carousel/Grid/List shelf modes, complete ZH/EN `L10n`. | `simulator/iphone13-v12-dark-home.png`, `simulator/ipad-pro-v12-dark-dual.png` |
| **R06 MusicKit, Foldable & Privacy** | P0-02, P1-07, P1-08, P2 | Implemented `MusicKitProvider` catalog resolution (`MusicCatalogResourceRequest<Song>`) + `ApplicationMusicPlayer.shared.queue` assignment; indeterminate progress bar & constant reel spin for `hasUnknownDuration`; explicit `autoPlayOnClose` toggle + command-ticket check + Tent-mode door completion; removed personal GitHub URL from `source-review.md` & expanded Khronos Apache-2.0 notice in `ThirdPartyNotices.md`. | `iphoneos26.2` + `iphonesimulator26.2` builds pass; `source-review.md`, `ThirdPartyNotices.md` |

## 2. Visual Artifacts Captured

- `themes/t01-silver.png`: T-01 Classic Silver with 1:1 album cover on cassette label
- `themes/t01-door-open.png`: T-01 with acrylic door visibly swung outward (+Z) at -15° yaw
- `themes/b02-blue-silver.png`: B-02 Retro Blue-Silver (`B-02` / `RETRO BLUE EDITION`)
- `themes/c03-transparent.png`: C-03 Clear Edition (`C-03` / `CLEAR EDITION`) with all 3 gears centered and glowing LED
- `simulator/iphone13-v12-dark-home.png`: Live iPhone 13 Simulator dark studio UI, direct 3D keys, inline album-cover cassette strip
- `simulator/ipad-pro-v12-dark-dual.png`: Live iPad Pro 11-inch Simulator full-height 2-column album gallery + 3D Walkman

## 3. Honest Real-Device Boundary (`Device-Verification Pending`)
- Apple Music real DRM playback (`MusicKitProvider` compiles cleanly against `iphoneos26.2`, requires signed-in physical iOS device)
- Core Haptics physical actuator feel, physical Core Motion gyroscope, 10-minute lockscreen/thermal soak, real VoiceOver speaker walkthrough
