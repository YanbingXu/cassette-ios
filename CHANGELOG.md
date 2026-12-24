# Changelog

All notable changes to **Cassette** are documented in this file.

## [1.7.1] - 2026-12-24 (GPT Astra Independent Audit Remediation)
### Fixed
- **P1-1 Audio Render Lifecycle Barrier**: Added `activeRenderCallbacks` atomic counter and bounded `waitForRenderQuiescence()` barrier in `DSPPlaybackCore` before resetting SPSC ring or decoder epoch.
- **P1-2 MusicKit Stale Async Side-Effect Guard**: Added monotonic `opGeneration` + `Task.isCancelled` checks in `MusicKitProvider.prepare()` and `start()` before mutating `resolvedSongs` or invoking `ApplicationMusicPlayer.shared.play()`.
- **P1-3 Mixtape Source Delete Protection**: `LibraryStore.deleteTape(id:)` now blocks deleting a source album referenced by any Mixtape (`StoreError.referencedByMixtape`).
- **P1-4 Widget Extension Embedding**: Added `PBXTargetDependency` + `Embed Foundation Extensions` copy phase (`dstSubfolderSpec = 13`) in `project.pbxproj`; verified `Cassette.app/PlugIns/CassetteWidget.appex` exists on both `iphoneos` and `iphonesimulator`.
- **P1-5 Side A/B Ordering & Label Sync**: Mixtape creation now partitions tracks strictly into `[Side A...] + [Side B...]`, and `PlayerController.syncPublishedState()` keeps `activeSideLabel` derived from `activeTape.side(forTrackAt: deck.track)`.
- **P1-6 Delete Rollback Journal Preservation**: `LibraryStore.deleteTape(id:)` only clears `journal.json` when rollback `moveItem` actually succeeds.
- **P1-7 XCUITest False-Positive Fix**: Replaced `status.label.contains("PLAY")` with `status.label.hasPrefix("PLAY")` so `READY · 按机身 PLAY 开始` can never cause a false pass.
- **P2 Remediations**: Bounded `ArtworkGenerator` cache (max 24 entries), removed `2π` wrap in `ReelGeometry` so gear/flywheel angles stay continuous (`P2-13`), marked `USDZChassisProvider` fallback honestly (`P2-14`), published empty-deck Widget snapshot on Eject (`P2-15`), and unified `Info.plist` versions to `1.7.1`.

## [1.7.0-rc1] - 2026-12-24 (Final Polish Sprint · P01–P03)
### Added
- **True Side A / Side B Track Partitioning & C46/C60/C90 Specs (`P01`)**: Added `TapeSide`, `TapeLengthSpec` (`C46`/`C60`/`C90`), Side A/B grouped sections with side durations in `TrackListSheet`, per-track `SIDE A / SIDE B` toggle pills in the Mixtape builder, and live `C46/C60/C90` stamp on the 3D cassette label.
- **iOS Home Screen WidgetKit Extension (`P02`)**: Added `Core/WidgetSnapshotStore.swift` and `CassetteWidget` extension target (`Widget/CassetteWidget.swift`, `systemSmall` & `systemMedium` retro cassette widgets synced live from `PlayerController`).
- **`LibraryCoordinator` Extraction & CI Upgrade (`P03`)**: Extracted `App/LibraryCoordinator.swift` from `PlayerController` and added `CassetteWidget` build verification to `.github/workflows/ci.yml`.

## [1.6.0-rc1] - 2026-12-24 (Self-Audit Closure Sprint · G01–G06)
### Added
- **Metal PBR Lighting & Detail Upgrade (`G01`)**: Added corner screw AO, recessed bay & key-well contact shadows, outer machined bevel vignette, dynamic door-open cavity shading, diagonal acrylic glass specular glare streak, etched tape-gauge micro-ticks between reels, and vintage `A` / `B` side stamp on the 3D cassette label.
- **Side A / Side B 180° Physical Flip Ritual (`G02`)**: Added `DeckMechanics.beginFlipSide(...)` 180° Y-axis flip choreography with exact apex texture swap and interactive `↻ SIDE A / SIDE B` flip pill on the OLED bar.
- **Custom Photo Cover Import (`G03`)**: Integrated `PhotosUI` `PhotosPicker` in `CassetteEditorSheet` with 1:1 512×512 JPEG crop & atomic persistence in `LibraryStore.saveCustomCover(...)`.
- **Shelf Drag-and-Drop Cassette Loading (`G04`)**: Added `.draggable(tape.id)` on album shelf cards and `.dropDestination(for: String.self)` with glowing amber drop border on the 3D Walkman canvas.
- **Expanded 7-Test Simulator E2E Suite (`G05`)**: Added `test05` (Side A/B flip), `test06` (Focus Mode enter/exit), and `test07` (Cassette Studio & Mixtape tabs) in `CassetteUITests`.

## [1.5.0-rc1] - 2026-12-24 (Phase 3 · Flagship Open Source / Gate C)
### Added
- **USDZ 12-Node 6-Key Spec & `ChassisProvider` (`O01–O02`)**: Upgraded `USDZChassisLoader` to enforce the full 12-node 6-key + door pivot + dual reel + head + label contract, and introduced `ChassisProvider` (`ParametricChassisProvider` + `USDZChassisProvider` with guaranteed graceful fallback).
- **Developer & Extension Docs (`O03–O04`)**: Added `docs/USDZ-SPEC.md`, `Schemas/chassis-v1.schema.json`, `docs/ARCHITECTURE.md`, `docs/ADD-A-THEME.md`, `docs/ADD-A-CHASSIS.md`, starter theme/cassette presets under `Examples/`, and transparent pending manifest for `Assets/Chassis/R04/`.
- **Open-Source Governance & Audit (`O05`)**: Added `PRIVACY.md`, `SECURITY.md`, `PROVENANCE.json`, and `ASSET-MANIFEST.json`.
- **CI & Release Hygiene (`O06`, `O08`)**: Added `.github/workflows/ci.yml`, `Scripts/verify-release.sh`, GitHub Issue/PR templates, and `evidence/V1.5/device/D01-D14-MATRIX.md` (honestly tracking real-device-only items as `Device-Verification Pending`).

## [1.4.0] - 2026-12-24 (Phase 2 · Immersive Cassette / Gate B)
### Added
- **3D Perspective & Gesture Orbit (`V01–V02`)**: Upgraded Metal camera to subtle 3D perspective with drag-to-inspect yaw/pitch orbit and smooth spring return.
- **6DoF Cassette Insertion (`V03`)**: Upgraded cassette load/eject to 6DoF (`Y + Z + Pitch`) angled slide-in choreography coordinated with the outward glass door.
- **High-Detail Mechanics & C-03 Meshing Drive Train (`V04–V05`)**: Added `DriveTrainKinematics` (`14T : 11T : 14T` exact opposite-direction tooth-ratio meshing), chrome flywheel, drive belt, PCB IC traces, side volume dial, and 5 cassette micro-screws.
- **Custom Cassette Studio & Zero-Duplication Mixtape (`V06`)**: Added 5 physical cassette shell styles (`CassetteShellStyle`), live title/artist/accent editor (`CassetteEditorSheet`), and cross-album Mixtape builder referencing `sourceTapeID` with zero file duplication.
- **Focus Mode & iPad Track Queue (`V07`)**: Added distraction-free full-screen Focus Mode and iPad inline horizontal track queue workbench.

## [1.3.0] - 2026-12-24 (Phase 1 · Reliable Player / Gate A)
### Added
- **Lock-Free Streaming Audio (`S03`)**: Replaced full-track RAM decode with 1.0 MiB fixed SPSC `PCMBufferQueue` + background `StreamingDecoder` + strictly lock-free/alloc-free `DSPPlaybackCore.render()`.
- **Concurrent-Safe `LibraryStore` (`S02`)**: Serialized transactions with `txLock`, `txID` journal tracking, and 60-op concurrent mixed stress verification.
- **Formal Apple Music Browser (`S05`)**: Added `MusicCatalogClient`, `AppleMusicBrowser`, and 1:1 `[Song?]` index alignment.
- **Shared Projection, Winding Gesture & Artwork LRU (`S06–S07`)**: Added `DeckProjection`, `WindingGestureState`, `ArtworkRepository`, dual track/tape LCD with tap-to-scrub, and `CassetteUITests`.

## [1.2.0] - 2026-12-24
- Dark studio UI, direct 3D 6-key hit-testing, 4 original illustrated built-in albums, Swift 6 `nonisolated static` audio/media callback isolation, 3D pressed key depth-clipping fix, and live stereo `TapeDSP`.

## [1.1.0] - 2026-12-23
- Initial DECK-MAN open-source alternative milestone (`V1-M1` through `V1-M6`): 3 Metal PBR themes, XPBD tape jam physics, foldable 4-posture simulator, and bilingual ZH/EN UI.

## [0.4.0] - 2026-12-23
- Initial local virtual cassette player prototype (`M0–M6`).
