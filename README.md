# Cassette

**Open-Source 3D Virtual Cassette Player for iOS & iPadOS**  
*Swift 6 · Metal PBR / IBL · Live Stereo Analog Tape DSP · XPBD Jam Physics · MIT License*

> 把一张专辑装进实时 3D 渲染的虚拟磁带随身听：在深色工作室界面中直接点按机身 3D 实体按键、观看仓门向外翻开与 1:1 专辑封面磁带入仓、在透明探索版机身上透视三齿轮与磁头压带轮联动、开启实时立体声磁带音色 DSP，并在散带时亲手顺时针卷回。

*Cassette is an independent open-source project with original industrial design, original code, and compliant assets. It has no affiliation with DECK-MAN or Sony.*

---

## Visual Showcase (v1.6)

| iPhone 13 (PBR Shadows + Side A/B Flip + Direct 3D Keys) | iPad Pro 11" (Dual-Column Studio Workbench) |
| :---: | :---: |
| ![iPhone 13 Home](evidence/V1.6/simulator/iphone13-v16-home.png) | ![iPad Pro Workbench](evidence/V1.6/simulator/ipad-pro-v16-workbench.png) |

| T-01 PBR Shadows & Glass Glare | 6DoF Cassette Insertion | C-03 Meshing 3-Gear + Flywheel | Custom Orange Shell (Side B) |
| :---: | :---: | :---: | :---: |
| ![T-01 PBR](evidence/V1.6/themes/t01-silver.png) | ![6DoF Insert](evidence/V1.6/themes/t01-6dof-insert.png) | ![C-03 Meshing](evidence/V1.6/themes/c03-transparent.png) | ![Studio Orange Side B](evidence/V1.6/themes/t01-shell-orange-sideb.png) |

---

## Core Features

- **3 Original 3D Chassis Themes (Metal Forward PBR + Pre-Filtered Studio IBL)**
  - **T-01 Classic Silver**: Anisotropic GGX brushed aluminum, dark-tinted Fresnel acrylic window, tactile orange Play key.
  - **B-02 Retro Blue-Silver**: Anodized retro blue body with brushed silver top trim and high-contrast keycaps.
  - **C-03 Clear Edition**: Translucent polycarbonate front shell revealing rotating 3-gear drive train, studio PCB traces, glowing status LED, and engaging magnetic head / rubber pinch roller.
  - **Khronos PBR Neutral Tone Mapping** (Apache-2.0, see [ThirdPartyNotices.md](ThirdPartyNotices.md)) + attitude-driven environment reflections (Core Motion on device / manual sliders in Simulator).
- **Direct 3D Hardware Key Interaction**
  - Tap and hold the 6 physical 3D keys (`REW`, `PLAY`, `PAUSE`, `STOP`, `FWD`, `EJECT`) directly on the Metal canvas—no duplicate SwiftUI button row.
  - Includes spring-damped depression, mechanical interlock latching, 350 ms long-press mute scrub with drag-out cancel, and full VoiceOver accessibility.
- **Album-Cover Cassette Shelf & Crash-Safe Local Library**
  - Ships with 4 original, copyright-free illustrated stereo albums (*Midnight Express 1984*, *Blue Hour Sessions*, *Sunny Day Cassette*, *Tokyo 1984 FM*) so the shelf feels alive out of the box.
  - Import your own local albums (`MP3`, `M4A`, `AAC`, `WAV`, `CAF`) with off-main-thread PCM decode probing, embedded ID3/MP4 1:1 album cover extraction mapped directly onto the 3D cassette label, per-tape resume persistence, and write-ahead `journal.json` + `Quarantine/` crash recovery.
- **Live Stereo Analog Tape DSP & Unified Mechanical SFX**
  - Real-time stereo `AVAudioSourceNode` pipeline (`DSPPlaybackCore`) featuring ~110 Hz head bump, soft-clip saturation, HF roll-off, Wow/Flutter modulation, independent decorrelated stereo tape hiss, brickwall limiter, and bit-identical bypass when off.
  - Procedural mechanical click/latch/door/ratchet SFX routed through the shared `AVAudioEngine` mixer (bypassing Tape DSP so clicks stay crisp).
- **Analytical Reels & XPBD Tape Jam Physics**
  - Analytical media-position reel rotation with squared-radius area conservation (zero frame-integration drift).
  - Triggerable XPBD loose-tape ribbon simulation with signed clockwise dual-reel winding (live GPU reel/gear rotation under your finger) and an accessible `Auto-Wind Tape` equivalent.
- **Multi-Form-Factor, Bilingual & Optional Dual-Source**
  - Adaptive iPhone portrait, full-height iPad dual-column album gallery, and in-app Foldable 4-posture simulator (`Closed / Open / Laptop / Tent`) with hysteresis.
  - Full Simplified Chinese (`简体中文`) & English (`English`) localization.
  - Production `MusicKitProvider` (catalog resolution + `ApplicationMusicPlayer` queue) plus optional Simulator `MockMusicKitProvider` (disabled by default in the shelf; opt-in under Settings).

---

## Architecture

```text
ios-cassette/
├── App/                  # SwiftUI multi-form-factor UI, PlayerController, direct 3D key hit-testing
├── Audio/                # TapeAudioEngine (live AVAudioSourceNode), TapeDSP, MechanicalFeedback, MusicKitProviders
├── Core/                 # Pure-Swift Deck FSM, analytical ReelGeometry, DeckMechanics, TapePhysics (XPBD),
│                         # crash-safe LibraryStore, ArtworkGenerator, FormFactor, L10n
├── Materials/            # Parametric 3D MaterialScene, MaterialRenderer, MaterialStudy.metal, MotionController, USDZ loader
├── Tests/                # Host Core/Physics/Store/DSP checks, off-MainActor AudioChecks, Mac GPU CaptureMaterials
├── Scripts/              # Reproducible build & automated verification scripts
├── evidence/             # Versioned visual renders, simulator captures, and regression logs
└── Cassette.xcodeproj/   # Universal iPhone + iPad Xcode project (iOS 18.0+, Swift 6)
```

---

## Quickstart

### Requirements
- macOS with **Xcode 16+ / 26+** (tested on Apple M4 Pro, macOS 15.7.4, Xcode 26.3, iOS 26.2 SDK)
- Metal Toolchain installed (for shader compilation & `xcodebuild`)

### Run Automated Regression & Release Hygiene Suite
```bash
# Full open-source release hygiene audit + Core/Audio checks
bash Scripts/verify-release.sh

# Full local regression + Metal shader compile + Mac GPU render verification
bash Scripts/test-all.sh
```

### Developer & Open-Source Governance Docs
- [Architecture Guide](docs/ARCHITECTURE.md) · [USDZ Chassis Spec v1.5](docs/USDZ-SPEC.md) · [Add a Theme](docs/ADD-A-THEME.md) · [Add a USDZ Chassis](docs/ADD-A-CHASSIS.md)
- [Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Privacy](PRIVACY.md) · [Security](SECURITY.md) · [Third-Party Notices](ThirdPartyNotices.md) · [Real-Device Matrix (D01–D14)](evidence/V1.5/device/D01-D14-MATRIX.md)
This runs:
1. `Scripts/test-core.sh` — Deck FSM, analytical reels, XPBD jam physics, foldable hinge hysteresis, USDZ validation, stereo `TapeDSPProcessor` (100 rapid toggles), delete-crash journal recovery, and `ArtworkGenerator`.
2. `Scripts/test-audio.sh` — Offline multi-sample-rate audio anchor tests + off-MainActor `TapeAudioEngine` (`AVAudioSourceNode` + live stereo `TapeDSP`) verification.
3. `Scripts/test-metal.sh` — iOS Metal shader compilation (`MaterialStudy.metal` → `default.metallib`).
4. `Scripts/capture-materials.sh` — Mac GPU 3-theme + outward door-open + latched key render verification.

### Build for iOS / Simulator
```bash
# Universal iOS Device build (unsigned)
bash Scripts/build-ios.sh /tmp/cassette-ios-build

# iOS Simulator build
xcodebuild -project Cassette.xcodeproj -target Cassette -configuration Debug \
  -sdk iphonesimulator SYMROOT=/tmp/cassette-sim-build ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO build
```
Or open `Cassette.xcodeproj` in Xcode, select any iPhone or iPad Simulator, and press **Run (`⌘R`)**.

---

## Verification Status & Boundaries

This project strictly separates verified evidence from real-device-only items:

| Capability | Status | Evidence |
|---|---|---|
| Core FSM, Analytical Reels, XPBD Physics, Foldable Hysteresis, Crash-Safe Store | **Host Verified** | `Scripts/test-core.sh` |
| Live Stereo `TapeDSP` + Off-MainActor `AVAudioSourceNode` + Multi-Rate Audio | **Host Verified** | `Scripts/test-audio.sh` |
| 3 Themes (`T-01 / B-02 / C-03`), Outward Door, 1:1 Cover Art, Pressed 3D Keys | **Mac GPU + Simulator Verified** | `evidence/V1.2/themes/`, `evidence/V1.2/simulator/` |
| Universal `iphoneos` + `iphonesimulator` Compilation (Swift 6, iOS 18+) | **Build Verified** | `Scripts/build-ios.sh` |
| Apple Music DRM Playback (`MusicKitProvider`), Core Haptics Feel, Physical Gyroscope, Real VoiceOver, Thermal Soak | **Device-Verification Pending** | Compiles cleanly for `iphoneos`; requires physical iOS device |

---

## Documentation & Licensing

- Product & Engineering Docs: [MRD.md](MRD.md) · [PRD.md](PRD.md) · [PLAN.md](PLAN.md) · [HANDOFF.md](HANDOFF.md) · [source-review.md](source-review.md)
- Contributing Guide: [CONTRIBUTING.md](CONTRIBUTING.md)
- License: Original code is licensed under the **MIT License** ([LICENSE](LICENSE)). Third-party notices and shader provenance are documented in [ThirdPartyNotices.md](ThirdPartyNotices.md).
