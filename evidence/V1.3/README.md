# Cassette v1.3 (Phase 1 · Reliable Player) Gate A Verification Evidence

Date: 2026-12-24  
Environment: Apple M4 Pro · macOS 15.7.4 · Xcode 26.3 (`17C529`) · iOS 26.2 SDK & Simulator Runtime

## 1. Phase 1 Work Packages Delivered (`S01–S08`)

| Package | Delivered Implementation | Verification Status |
|---|---|---|
| **S01 Observability & XCUITest Foundation** | Added `Core/PlaybackDiagnostics.swift` (privacy-safe ring log + counters), stable `accessibilityIdentifier`s across all 6 3D keys / shelf / tracks / settings, isolated `-CASSETTE_TEST_LIBRARY` launch arg, protected `evidence/V1/` from overwrite in `Scripts/test-all.sh`, added `CassetteUITests` target + `Scripts/test-simulator-e2e.sh`. | Host + Simulator E2E Verified |
| **S02 Serialized LibraryStore Transactions** | Serialized all `LibraryStore` read-modify-write transactions with `txLock` while keeping heavy file staging outside the lock; added `txID` to `StoreJournal`; preserved `journal.json` on recovery failure so retry never loses线索; 60-op concurrent mixed import+checkpoint stress test (`21/21` intact). | Host Verified (`Scripts/test-core.sh`) |
| **S03 Streaming Decoder & Lock-Free Real-Time DSP** | Replaced MainActor full-song `decodeStereoPCM` and real-time lock with fixed 1.0 MiB lock-free SPSC `PCMBufferQueue` (`Synchronization.Atomic`) + background `StreamingDecoder` (direct frame seek) + strictly lock-free/alloc-free/I/O-free/Task-free `DSPPlaybackCore.render()`; moved built-in album synthesis off MainActor. | Host Verified (`Scripts/test-audio.sh` off-MainActor render) |
| **S04 Playback Coordination & Unknown Duration** | Added serialized `activeProviderTask` cancellation in `PlayerController`; `Deck.swift` preserves per-track `optionalDurations: [Double?]`, removes 180s clamping for unknown-duration tracks (`>180s` verified), disables whole-tape `shortSeek` when unknown, and preserves last confirmed resume on `crossTrackFailed` (`failedTrackIndex` stored separately). | Host Verified (`Scripts/test-core.sh`) |
| **S05 Formal Apple Music Browser** | Added `Audio/MusicCatalogClient.swift` (`LiveMusicCatalogClient` + `MockMusicCatalogClient`) and `App/AppleMusicBrowser.swift` reachable from Tape Shelf; upgraded `MusicKitProvider` to preserve 1:1 `[Song?]` index alignment and duplicate-song queue slot mapping. | Build + Simulator E2E (Mock Catalog) Verified; Real DRM `Device-Verification Pending` |
| **S06 Shared Projection & Gesture Hygiene** | Added `Core/DeckProjection.swift` (≥ 44×52 pt 6-key hit targets), `Core/WindingGesture.swift` (center deadzone clears `lastAngle` preventing exit jump), reset `manualWindAngle` on load/eject, fixed iPhone header truncation. | Host + Simulator Verified |
| **S07 ArtworkRepository & Track/Tape LCD** | Added `Core/ArtworkRepository.swift` (bounded 32-entry LRU + explicit `.fallback`/`.builtIn`/`.embedded` revision eliminating 3D label cache collisions); upgraded LCD bar to distinguish track time vs. tape total time + tap-to-scrub; collapsed engineering diagnostics into Settings `DisclosureGroup`. | Build + Simulator Verified |
| **S08 Gate A Dual-Simulator E2E** | Executed `CassetteUITests` (`test01–test04`) via `xcodebuild test` on iPhone 13 Simulator + `Scripts/test-all.sh` + Universal `iphoneos26.2` build. | Simulator E2E Verified |
