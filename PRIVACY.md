# Privacy Policy

**Cassette** is an offline-first, open-source virtual cassette player.

- **Zero Telemetry & Zero Analytics**: Cassette does not collect, log, sell, or transmit usage analytics, device identifiers, or crash telemetry to any third-party server.
- **Local Audio Files**: Audio files imported via the iOS Files picker are copied strictly inside your app's local sandbox container (`Application Support/CassetteLibrary`). They never leave your device.
- **Apple Music (Optional)**: If you explicitly choose to browse or play Apple Music albums, Cassette uses Apple's native `MusicKit` framework (`NSAppleMusicUsageDescription`) solely to query the catalog and control `ApplicationMusicPlayer` on your device. No Apple Music tokens or listening history are stored outside Apple's system frameworks.
- **Motion Sensors (Optional)**: Core Motion attitude data (`CMMotionManager`) is processed solely in memory to rotate real-time Metal environment reflections and is never recorded or transmitted.
