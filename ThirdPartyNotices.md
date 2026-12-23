# Third-Party Notices & File Provenance

All original source files authored for **Cassette** are licensed under the **MIT License** (see [LICENSE](LICENSE)).
Third-party code, shader snippets, and algorithm references retain their respective original licenses below.

---

## 1. Adapted Code & Shaders

### Khronos PBR Neutral Tone Mapping
- **Used in**: `Materials/MaterialStudy.metal` (`pbrNeutralToneMapping`)
- **Upstream**: https://github.com/KhronosGroup/ToneMapping (`PBR_Neutral/pbrNeutral.glsl`, `main` specification release)
- **License**: Apache License 2.0 (see full Apache 2.0 terms at https://www.apache.org/licenses/LICENSE-2.0)
- **Modification**: Ported from GLSL to Metal Shading Language (`float3`, `static`), preserving original compression constants and math.
- **Notice**: Copyright (c) The Khronos Group Inc. Licensed under the Apache License, Version 2.0; distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND.

---

## 2. Clean-Room Design & Algorithm References (No Code Copied Directly)

### Tape Shelf (`F1reC/tape-shelf`)
- **Commit Studied**: `d320d03b2842926728d26d6ac9561d77b8df7e06`
- **License**: MIT License
- **Usage**: Referenced for mechanical transport interlock UX, key damping coefficients, and reel area-conservation physics; implemented independently in Swift/Metal.

### Metal 4 Basics (`metal-by-example/metal-4-basics`)
- **Commit Studied**: `fce3e152dede29d67bbe62caa173636472297265`
- **License**: Apache License 2.0 (with `Shaders/LICENSE` noting Holger Dammertz `radicalInverse_VdC` under CC BY 3.0; example models CC BY 4.0 and Beach HDRI CC0 are **not** included in this repository).
- **Usage**: Referenced for Metal PBR/IBL pipeline architecture and environment rotation matrix concept; all geometry, studio IBL, and shaders in this repository are authored independently without importing third-party models or HDRIs.

---

## 3. Per-File Provenance Summary

| Path | Classification | License | Notes |
|---|---|---|---|
| `Core/*.swift` | Original | MIT | State machine, analytical reel clock, XPBD physics, transactional store, L10n |
| `Audio/*.swift` | Original | MIT | AVAudioEngine local playback, MusicKit/Mock providers, procedural SFX, Tape DSP |
| `Materials/MaterialScene.swift` | Original | MIT | Parametric 3D mechanical geometry (chassis, reels, gears, head, roller, keys) |
| `Materials/MaterialRenderer.swift` | Original | MIT | Metal forward PBR/IBL renderer, triple-buffered uniforms, dynamic label/cover texture |
| `Materials/MaterialStudy.metal` | Original + Adapted snippet | MIT + Apache-2.0 (Khronos tone mapper) | Contains MSL port of Khronos PBR Neutral tone mapper |
| `Materials/MotionController.swift` | Original | MIT | Core Motion attitude filtering & deterministic test sequence injection |
| `Materials/USDZChassisLoader.swift` | Original | MIT | Model I/O USDZ chassis validation & loading adapter |
| `App/*.swift` | Original | MIT | SwiftUI multi-form-factor UI, carousel, foldable hinge controller |
| `Tests/*.swift`, `Scripts/*.sh` | Original | MIT | Automated verification suites & reproducible build scripts |
