# Security Policy

## Supported Versions
| Version | Supported |
|---|---|
| `1.5.x` (OSS 1.0 RC) | Yes |
| `< 1.4` | Best-effort / upgrade recommended |

## Security Boundaries
- **Local Media Parsing**: Imported audio files are decoded using Apple's system `AVFoundation` / `AVAudioFile` APIs inside the iOS app sandbox. Malformed or unreadable files are rejected during off-main-thread probing without corrupting `index.json`.
- **Crash-Safe Storage**: `LibraryStore` uses a serialized transaction lock (`txLock`), write-ahead `journal.json`, and `Quarantine/` rollback so interrupted imports/deletes never silently corrupt or wipe the user's library.
- **External USDZ Assets**: `USDZChassisLoader` enforces strict node-name validation, finite transform checks, and a `150,000` triangle ceiling before activating any external model.

## Reporting a Vulnerability
Please report security issues privately via GitHub Security Advisories or by opening a minimal non-sensitive issue asking for a private contact channel. Do not post exploit payloads or personal data in public issues.
