# Real-Device Verification Matrix (`D01–D14`)

> [!IMPORTANT]
> **Status Policy**: Under the approved **Simulator-First E2E** strategy, all 14 items below are honestly tracked as **`Device-Verification Pending`** until executed on physical iPhone / iPad hardware with an active Apple Developer signing profile and Apple Music subscription. No item below is claimed as verified on Simulator.

| ID | Category | Verification Item | Pass Criteria | Current Status |
|---|---|---|---|---|
| D01 | Apple Music | Real `MusicAuthorization.request()` & catalog browse | User grants permission, searches real album, loads tape with 1:1 cover | `Device-Verification Pending` |
| D02 | Apple Music | Real FairPlay DRM playback & cross-track sync | Real Apple Music tracks play continuously; reels track actual media time | `Device-Verification Pending` |
| D03 | Background | 10-minute lock-screen background playback | Zero unexpected pause/termination; Now Playing elapsed time stays accurate | `Device-Verification Pending` |
| D04 | Audio Route | Bluetooth headphones connect/disconnect & phone call interruption | Auto-pause on route removal; clean resume after interruption | `Device-Verification Pending` |
| D05 | Haptics | Physical Core Haptics key click, latch, door close, jam ratchet | Distinct tactile patterns felt on Taptic Engine; zero audio glitch | `Device-Verification Pending` |
| D06 | Motion | Physical Core Motion gyroscope IBL reflection shift | Smooth brushed-metal highlight sweep without jitter or geometry drift | `Device-Verification Pending` |
| D07 | Thermal / FPS | 30-minute playback thermal state & frame pacing | Steady 60 FPS active / paused MTKView when idle; nominal/fair thermal state | `Device-Verification Pending` |
| D08 | Memory | 60-minute long-form FLAC/WAV streaming playback | Peak resident memory bounded; SPSC queue stays at fixed 1.0 MiB | `Device-Verification Pending` |
| D09 | Accessibility | Real-device VoiceOver navigation across 6 direct 3D keys & shelf | All 6 keys announce latch state; Auto-Wind Jam reachable without circular drag | `Device-Verification Pending` |
| D10 | iPad Pencil | Apple Pencil circular winding on XPBD tape jam | Smooth clockwise retraction and ratchet feedback on iPad Pro | `Device-Verification Pending` |
| D11 | Lock Screen | Remote Command Center Play/Pause/Next/Prev/Scrub | Hardware/lock-screen controls synchronize 3D key latch & reel state | `Device-Verification Pending` |
| D12 | Multi-Format | Real Files app import of user MP3 / M4A / AAC / WAV / FLAC albums | Embedded ID3/MP4 covers map 1:1 onto 3D cassette label; resume persists | `Device-Verification Pending` |
| D13 | Crash Recovery | Force-kill mid-import / mid-delete on device | Next cold launch replays `journal.json` cleanly with zero library loss | `Device-Verification Pending` |
| D14 | Mixtape | Cross-album Mixtape playback & shell customization persistence | Zero duplicate files on disk; custom shell survives cold relaunch | `Device-Verification Pending` |
