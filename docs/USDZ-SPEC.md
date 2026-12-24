# Cassette USDZ Chassis Extension Specification (`v1.5`)

This specification defines the mechanical node hierarchy, coordinate conventions, triangle budget, and fallback rules required for external USDZ chassis models loaded by `USDZChassisLoader` and `USDZChassisProvider`.

## 1. Coordinate System & Units
- **Units**: Millimeters (`1.0 unit = 1.0 mm`), right-handed Y-up (`+X` right, `+Y` up, `+Z` toward viewer).
- **Chassis Origin**: `(0, 0, 0)` centered on the front face plane; nominal front panel bounds `[-44, +44] × [-54, +54] mm`.
- **Door Hinge Pivot (`DoorPivot`)**: Located along the lower-back edge of the cassette bay (`(0, 42, 4.4)` mm in reference geometry); positive rotation swings the acrylic door **outward toward `+Z`**.

## 2. Required Mechanical Nodes (12 Mandatory Names)

| Node Name | Role | Kinematic Binding |
|---|---|---|
| `Chassis` | Main outer body & backplate | Static root |
| `DoorPivot` | Cassette door hinge transform | Rotates outward (`+Z`) by `doorAngle` |
| `Key_REW` | Rewind keycap | Depresses along `-Z` + slight pitch |
| `Key_PLAY` | Play keycap (latched) | Depresses & latches on playback confirm |
| `Key_PAUSE` | Pause keycap (latched) | Depresses & latches when paused |
| `Key_STOP` | Stop keycap (momentary) | Momentary depression |
| `Key_FWD` | Fast-Forward keycap | Depresses on tap / latches during preview |
| `Key_EJECT` | Eject keycap (momentary) | Momentary depression + opens door |
| `Reel_Supply` | Left supply reel hub | Analytical angle `supplyAngle` |
| `Reel_TakeUp` | Right take-up reel hub | Analytical angle `takeUpAngle` |
| `Head_Assembly` | Magnetic read head + pinch roller | Translates along `+Y` by `headEngage` |
| `Cassette_Label` | Dynamic album cover UV quad | Bound to `MaterialRenderer` 2D label texture |

## 3. Performance & Validation Rules
- **Triangle Budget**: Total indexed triangles across all submeshes must not exceed **150,000** (`USDZChassisLoader.maxTriangleBudget`).
- **Finite Transforms**: `DoorPivot` translation must contain strictly finite (`!isNaN && !isInfinite`) floats.
- **Graceful Fallback**: If a USDZ asset is missing, unreadable, fails node/budget validation, or contains `0` triangles, `USDZChassisProvider` automatically falls back to `ParametricChassisProvider` and records `fallbackReason` without crashing.
- **License Requirement**: Every contributed USDZ asset must include its editable source file (`.blend` / `.usdc`) and an explicit permissive license (MIT / CC0 / CC-BY-4.0) recorded in `ASSET-MANIFEST.json`.
