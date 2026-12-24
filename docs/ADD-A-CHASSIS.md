# How to Contribute a Custom USDZ Chassis

1. Author your original 3D chassis in millimeters (`1 unit = 1 mm`, Y-up, front facing `+Z`) following [docs/USDZ-SPEC.md](USDZ-SPEC.md).
2. Ensure all **12 mandatory mechanical nodes** (`Chassis`, `DoorPivot`, `Key_REW`, `Key_PLAY`, `Key_PAUSE`, `Key_STOP`, `Key_FWD`, `Key_EJECT`, `Reel_Supply`, `Reel_TakeUp`, `Head_Assembly`, `Cassette_Label`) exist with finite transforms and total triangle count `<= 150,000`.
3. Create a directory `Assets/Chassis/<YourID>/` containing:
   - Your exported `.usdz`
   - Editable source file (e.g. `.blend`)
   - A manifest matching `Schemas/chassis-v1.schema.json`
4. Record file provenance and license in `ASSET-MANIFEST.json` and `PROVENANCE.json`.
5. Validate with `USDZChassisLoader.loadAndValidate(url:)` and run `bash Scripts/verify-release.sh`.
