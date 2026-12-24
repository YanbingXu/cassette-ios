# Contributing to Cassette

Thank you for your interest in contributing to **Cassette**!

## Development & Verification Workflow

1. **Run the automated regression suite** before opening a PR:
   ```bash
   bash Scripts/test-all.sh
   ```
2. **Verify Universal iOS compilation**:
   ```bash
   bash Scripts/build-ios.sh /tmp/cassette-ios-build
   ```
3. **Inspect visual changes** whenever modifying `Materials/` or `App/`:
   ```bash
   bash Scripts/capture-materials.sh /tmp/cassette-themes v1-themes
   ```

## Swift 6 Concurrency & Real-Time Audio Rules

- **Never construct non-`@Sendable` ObjC/C callback blocks inline inside `@MainActor` methods** if CoreAudio, MediaRemote, or `MPNowPlayingInfoCenter` invokes them on background threads (e.g., `AVAudioSourceNode`, `MPMediaItemArtwork`, `MPRemoteCommand.addTarget`). Always isolate their creation in a `nonisolated static` factory helper so Swift 6 does not inject `_swift_task_checkIsolatedSwift` traps.
- **Zero heap allocation inside `DSPPlaybackCore.render` / `TapeDSPProcessor.processStereo`**: keep the real-time audio callback lock-light, finite (`NaN`-guarded), and bounded (`[-0.98, 0.98]`).

## Intellectual Property & Assets

- Original code is contributed under the **MIT License** ([LICENSE](LICENSE)).
- Do **not** commit copyrighted music, third-party album artwork, proprietary app assets, or Sony/Walkman/DECK-MAN trademarks.
- Any adapted third-party algorithm or shader snippet must be documented in [ThirdPartyNotices.md](ThirdPartyNotices.md) with upstream URL and original license terms.

## Commit Style

Use concise Conventional Commits (`feat(...)`, `fix(...)`, `docs(...)`, `test(...)`, `chore(...)`), keeping Core, Audio, Materials, UI, and Tests cleanly separated when practical.
