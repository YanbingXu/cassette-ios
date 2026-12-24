# How to Add a New Chassis Theme or Cassette Shell Style

## Adding a Cassette Shell Style (Fastest Path)
1. Open `Core/CassetteDesign.swift` and add a new case to `CassetteShellStyle` with its linear RGB color and display name.
2. Add its localized label key in `Core/L10n.swift` (both `zh` and `en`).
3. See `Examples/StarterCassette/cassette-starter.json` for a reference preset descriptor.
4. Run `bash Scripts/test-core.sh` to verify persistence and compilation.

## Adding a 3D Walkman Chassis Theme
1. Add a new case to `ChassisTheme` in `Materials/MaterialRenderer.swift` (`modelCode`, `l10nKey`, `stampTitle`).
2. Add its surface material branch (albedo, roughness, metalness, anisotropy, window opacity) in `Materials/MaterialStudy.metal`.
3. Register its localized name in `Core/L10n.swift`.
4. Add a verification frame in `Tests/CaptureMaterials.swift` and run `bash Scripts/test-all.sh` to verify GPU rendering and visual distinctiveness.
5. See `Examples/StarterTheme/theme-starter.json` for a reference theme specification.
