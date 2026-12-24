# R-04 Studio Reference Chassis (`Pending — External 3D Art Dependency`)

> [!NOTE]
> **Transparent Status**: `Pending (External 3D Art Dependency)`.  
> In accordance with Cassette's strict evidence policy, this directory does **not** ship a placeholder empty USDZ disguised as a finished hero model. Until an original, editable 3D model (`.blend` + exported `.usdz`) with verified MIT/CC0 provenance is authored and passes `USDZChassisLoader` validation (`<= 150,000` triangles, all 12 mechanical nodes), the app uses the production parametric chassis themes (`T-01`, `B-02`, `C-03`) via `ParametricChassisProvider`.

## Planned Deliverable
- Original rear/side inspectable reference Walkman chassis (`R-04 Studio Reference`)
- Conforms to [docs/USDZ-SPEC.md](../../../docs/USDZ-SPEC.md) and [Schemas/chassis-v1.schema.json](../../../Schemas/chassis-v1.schema.json)
- Loaded via `USDZChassisProvider` with automatic fallback to `ParametricChassisProvider`
