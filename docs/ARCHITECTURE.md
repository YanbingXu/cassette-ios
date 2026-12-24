# Cassette Architecture Guide

Cassette is structured into four strictly layered modules so core physics, state transitions, audio DSP, and Metal rendering can be verified independently on macOS before running on iOS/iPadOS.

## Module Layers

1. **`Core/` (Pure Swift, Zero UIKit/SwiftUI/AVFoundation Coupling)**
   - `Deck.swift`: Deterministic transport finite state machine (`empty`, `loading`, `ready`, `starting`, `playing`, `paused`, `seeking`, `jammed`, `failed`) with monotonic `Ticket` ownership, optional track durations (`[Double?]`), and cross-track failure recovery.
   - `PlaybackClock.swift`: Analytical media-position reel rotation (`ReelGeometry`) with squared-radius area conservation.
   - `Mechanics.swift`: 6DoF cassette insertion/ejection (`Y + Z + Pitch`), outward door kinematics, and spring-damped 6-key travel.
   - `DriveTrain.swift`: Physically grounded `14T : 11T : 14T` meshing gear train + flywheel kinematics for C-03 Clear Edition.
   - `TapePhysics.swift`: XPBD loose-tape ribbon solver & signed clockwise winding recovery.
   - `LibraryStore.swift`: Serialized (`txLock`) crash-safe local album & zero-duplication Mixtape store with write-ahead `journal.json` and `Quarantine/` rollback.
   - `CassetteDesign.swift`, `DeckProjection.swift`, `WindingGesture.swift`, `ArtworkRepository.swift`, `ArtworkGenerator.swift`, `FormFactor.swift`, `PlaybackDiagnostics.swift`, `L10n.swift`.

2. **`Audio/` (Real-Time Lock-Free Audio & Dual-Source Providers)**
   - `PCMBufferQueue.swift`: Fixed 1.0 MiB lock-free SPSC ring buffer (`Synchronization.Atomic`).
   - `StreamingDecoder.swift`: Background `AVAudioFile` decoder filling the SPSC queue with exact frame seeking.
   - `TapeAudioEngine.swift`: Lock-free/alloc-free `AVAudioSourceNode` render core (`DSPPlaybackCore`) + `AVAudioEngine` mixer + `MPNowPlayingInfoCenter` / `MPRemoteCommandCenter` (isolated via `nonisolated static` factories for Swift 6 safety).
   - `TapeDSP.swift`: Real-time stereo analog coloration (head bump, soft-clip saturation, HF roll-off, wow/flutter, decorrelated stereo hiss, limiter, bit-identical bypass).
   - `MechanicalFeedback.swift`: Procedural mechanical click/latch/door/ratchet SFX routed cleanly outside Tape DSP.
   - `MusicKitProviders.swift` & `MusicCatalogClient.swift`: Production Apple Music provider + opt-in Simulator mock provider.

3. **`Materials/` (Metal Forward PBR + Pre-Filtered Studio IBL)**
   - `MaterialScene.swift`: Parametric 3D mechanical mesh generator (chassis, acrylic door, 6 keys, 5-screw cassette shell, reels, meshing 3-gear train, chrome flywheel, belt, PCB, magnetic head, side volume dial).
   - `MaterialStudy.metal`: Forward PBR shader with Anisotropic GGX brushed metal, Fresnel acrylic window, subtle 3D perspective + orbit, 6DoF cassette transforms, and Khronos PBR Neutral tone mapping.
   - `MaterialRenderer.swift`: Triple-buffered Metal renderer + dynamic 2D CoreGraphics album-cover cassette label texture pipeline.
   - `ChassisProvider.swift` & `USDZChassisLoader.swift`: Unified chassis provider abstraction with 12-node USDZ validation and guaranteed parametric fallback.

4. **`App/` (SwiftUI Multi-Form-Factor Studio UI)**
   - `PlayerController.swift`: `@MainActor` coordinator binding `Deck`, `DeckMechanics`, `TapePhysics`, `LibraryStore`, `Audio`, and `MaterialRenderer`.
   - `DeckPlayerScreen.swift`: Adaptive iPhone / iPad Dual-Column / Foldable 4-posture UI, direct 3D key hit-testing, 3D orbit inspection gesture, Focus Mode, and iPad inline track queue.
   - `ShelfAndSheets.swift`, `CassetteEditorSheet.swift`, `AppleMusicBrowser.swift`.
