import Foundation
import ModelIO
import simd

@main
struct CoreChecks {
    static func expect(_ value: @autoclosure () -> Bool, _ label: String, line: UInt = #line) {
        guard value() else {
            FileHandle.standardError.write(Data("FAIL line \(line): \(label)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }

    static func main() {
        runT02CoreStateAndReels()
        runT06MechanicsAndReparenting()
        runT07TwentyCycleRegression()
        runT11SixKeyAndInterrupts()
        runB01LibraryStoreTransactionsAndRecovery()
        runP02USDZAdapterChecks()
        runP05P06XPBDAndJamChecks()
        runP07P08FoldableHingeChecks()
        runP11TapeDSPChecks()
        runV14Phase2Checks()
        print("ALL V1.4 CORE / PHYSICS / FOLDABLE / USDZ / DSP / STORE / DRIVETRAIN CHECKS PASSED")
    }

    static func runT02CoreStateAndReels() {
        for doorFirst in [true, false] {
            var deck = Deck()
            guard case let .prepare(preparation)? = deck.loadTape("A").only else { fatalError("missing preparation") }
            expect(deck.loadTape("A").isEmpty, "duplicate load suppressed")
            expect(deck.play().isEmpty, "Play during loading suppressed")
            if doorFirst { deck.closeDoor(load: preparation.load) }
            else { deck.prepared(preparation, durations: [17, 25]) }
            expect(deck.phase == .loading && !deck.latched, "one prerequisite is insufficient")
            if doorFirst { deck.prepared(preparation, durations: [17, 25]) }
            else { deck.closeDoor(load: preparation.load) }
            expect(deck.phase == .ready && !deck.latched, "READY is silent")
            guard case let .start(start, _, _)? = deck.play().only else { fatalError("missing Play") }
            expect(deck.stop().contains(.halt), "Stop cancels pending start")
            expect(deck.playbackStarted(start, success: true).isEmpty, "late playback confirmation suppressed")
            guard case let .start(newStart, _, _)? = deck.play().only else { fatalError("missing second Play") }
            expect(deck.playbackStarted(newStart, success: true) == [.playLatched], "lock once on confirmation")
            deck.updatePosition(newStart, track: 1, offset: 2, hostTime: 10)
            expect(deck.snapshot?.position == 19, "continuous tape position")
            let ejectEffects = deck.eject()
            expect(ejectEffects.contains(.halt) && ejectEffects.contains(.eject), "Eject stops and ejects")
        }
        let geometry = ReelGeometry(hubRadius: 11, fullRadius: 23, speed: 47.6)
        let duration = 213.0
        var worstError = 0.0
        for checkpoint in [0, 0.2, 12, 37.4, 180, duration] {
            let reference = referenceAngles(to: checkpoint, duration: duration)
            for frameRate in [30.0, 60, 120] {
                var time = 0.0
                while time < checkpoint {
                    time += (time >= 0.5 && time < 0.5 + 1 / frameRate) ? 0.2 : 1 / frameRate
                    let pose = geometry.pose(at: min(time, checkpoint), duration: duration)
                    expect(abs(pow(pose.supplyRadius, 2) + pow(pose.takeUpRadius, 2) - 650) < 1e-9, "reel area conservation")
                }
                let frame = geometry.pose(at: checkpoint, duration: duration)
                let supplyError = abs(remainder(frame.supplyAngle - reference.0, 2 * .pi))
                let takeUpError = abs(remainder(frame.takeUpAngle - reference.1, 2 * .pi))
                worstError = max(worstError, supplyError, takeUpError)
                expect(max(supplyError, takeUpError) < 0.01, "independent angular reference")
            }
        }
        // M03: Verify squared-radius visual mapping conserves visual area!
        let rMin = 4.8, rMax = 8.2
        let targetVisualSum = rMin * rMin + rMax * rMax
        for frac in [0.0, 0.25, 0.5, 0.75, 1.0] {
            let p = geometry.pose(at: frac * duration, duration: duration)
            let fs = (p.supplyRadius * p.supplyRadius - 121.0) / 408.0
            let ft = (p.takeUpRadius * p.takeUpRadius - 121.0) / 408.0
            let rL = sqrt(rMin * rMin + fs * (rMax * rMax - rMin * rMin))
            let rR = sqrt(rMin * rMin + ft * (rMax * rMax - rMin * rMin))
            expect(abs((rL * rL + rR * rR) - targetVisualSum) < 1e-9, "M03 visual squared-radius area conservation")
        }
        print("PASS T02/M03 core state, analytical reels (err=\(worstError) rad), and visual area conservation")
    }

    static func runT06MechanicsAndReparenting() {
        let cassetteWorld = SceneTransform.translation(SIMD3<Float>(0, 15, 5.8))
        let doorWorld = SceneTransform.doorWorldMatrix(hinge: SIMD3<Float>(0, 42, 4.4), angle: 0.45)
        let localUnderDoor = SceneTransform.reparentLocal(oldWorld: cassetteWorld, newParentWorld: doorWorld)
        let reconstructedWorld = doorWorld * localUnderDoor
        let corners: [SIMD4<Float>] = [
            SIMD4<Float>(-31.5, -15, 0, 1), SIMD4<Float>(31.5, -15, 0, 1),
            SIMD4<Float>(-31.5, 15, 0, 1), SIMD4<Float>(31.5, 15, 0, 1)
        ]
        var maxCornerJump: Float = 0
        for c in corners {
            maxCornerJump = max(maxCornerJump, simd_length((cassetteWorld * c) - (reconstructedWorld * c)))
        }
        expect(maxCornerJump < 1e-4, "reparenting preserves world corners")

        var mech = DeckMechanics()
        _ = mech.beginLoad(loadInstance: 1, skipAnimations: false)
        var doorClosedCount = 0
        for _ in 0..<120 {
            doorClosedCount += mech.step(dt: 1.0 / 60.0).filter { $0 == .doorClose }.count
        }
        expect(doorClosedCount == 1 && mech.takeDoorClosedLoad() == 1, "door closes once")
        _ = mech.setKeyLatched(.play, latched: true)
        var latchCount = 0
        for _ in 0..<60 {
            latchCount += mech.step(dt: 1.0 / 60.0).filter { $0 == .keyLatch(.play) }.count
        }
        expect(latchCount == 1, "Play latch fires exactly once")
        print("PASS T06 mechanics: reparent maxCornerJump=\(maxCornerJump) mm, one-shot latch")
    }

    static func runT07TwentyCycleRegression() {
        var deck = Deck()
        var staleTickets: [Deck.Ticket] = []
        for cycle in 1...20 {
            guard case let .prepare(prep)? = deck.loadTape(cycle % 2 == 0 ? "B" : "A").only else { fatalError() }
            deck.closeDoor(load: prep.load)
            deck.prepared(prep, durations: [12, 18])
            for old in staleTickets.suffix(3) {
                expect(deck.playbackStarted(old, success: true).isEmpty, "stale ticket ignored")
            }
            guard case let .start(start, _, _)? = deck.play().only else { fatalError() }
            expect(deck.playbackStarted(start, success: true) == [.playLatched], "cycle latch once")
            staleTickets.append(start)
            deck.updatePosition(start, track: 0, offset: 4.5, hostTime: UInt64(cycle))
            _ = deck.stop()
            _ = deck.eject()
        }
        print("PASS T07 20-cycle load->play->stop->eject regression")
    }

    static func runT11SixKeyAndInterrupts() {
        var deck = Deck()
        guard case let .prepare(prep)? = deck.loadTape("ALBUM").only else { fatalError() }
        deck.closeDoor(load: prep.load)
        // H03: Verify optional nil duration handling
        deck.preparedOptional(prep, durations: [15.0, nil, 25.0])
        expect(deck.phase == .ready && deck.hasUnknownDuration, "nil duration handled safely")

        guard case let .start(s1, _, _)? = deck.play().only else { fatalError() }
        _ = deck.playbackStarted(s1, success: true)
        deck.updatePosition(s1, track: 0, offset: 12, hostTime: 100)

        // S04: Unknown-duration track must NOT be clamped to 180s and must reject whole-tape shortSeek!
        var unknownDeck = Deck()
        guard case let .prepare(uPrep)? = unknownDeck.loadTape("UNKNOWN").only else { fatalError() }
        unknownDeck.closeDoor(load: uPrep.load)
        unknownDeck.preparedOptional(uPrep, durations: [nil, 30.0])
        expect(unknownDeck.hasUnknownDuration && unknownDeck.shortSeek(deltaSeconds: 10).isEmpty, "unknown duration disables whole-tape shortSeek")
        guard case let .start(uStart, _, _)? = unknownDeck.play().only else { fatalError() }
        _ = unknownDeck.playbackStarted(uStart, success: true)
        unknownDeck.updatePosition(uStart, track: 0, offset: 245.5, hostTime: 200)
        expect(abs(unknownDeck.offset - 245.5) < 1e-6, "unknown duration allows playback beyond 180s without clamping")

        // H06: Pause during preview MUST revoke previewRestorePlaying! (use known-duration deck)
        var pDeck = Deck()
        guard case let .prepare(pPrep)? = pDeck.loadTape("KNOWN").only else { fatalError() }
        pDeck.closeDoor(load: pPrep.load)
        pDeck.prepared(pPrep, durations: [30.0, 25.0])
        guard case let .start(s1, _, _)? = pDeck.play().only else { fatalError() }
        _ = pDeck.playbackStarted(s1, success: true)
        pDeck.updatePosition(s1, track: 0, offset: 12, hostTime: 100)

        _ = pDeck.beginPreview(.forward)
        pDeck.updatePreview(dt: 1.0)
        let pauseEffects = pDeck.pause()
        expect(pauseEffects.contains(.pauseAudio) && pDeck.previewPosition == nil && pDeck.phase == .paused, "Pause during preview revokes preview")
        expect(pDeck.cancelPreview().isEmpty, "cancelPreview after Pause does NOT resurrect playback")

        // H07 / S04: Cross-track failure preserves LAST CONFIRMED resume point (0, 12) & records failedTrackIndex=1!
        guard case let .start(s2, _, _)? = pDeck.play().only else { fatalError() }
        _ = pDeck.playbackStarted(s2, success: true)
        let failEffects = pDeck.crossTrackFailed(s2, track: 1)
        expect(pDeck.phase == .failed && pDeck.failedTrackIndex == 1 && failEffects.contains(.saveResume(tape: "KNOWN", track: 0, offset: 12)) && !failEffects.contains(.clearResume(tape: "KNOWN")), "crossTrackFailed preserves last confirmed resume")
        print("PASS T11/H03/H06/H07/S04 optional duration (>180s unclamped), preview-pause race, and cross-track failure semantics")
    }

    static func runB01LibraryStoreTransactionsAndRecovery() {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("cassette-b01-\(UUID().uuidString)", isDirectory: true)
        let srcDir = fm.temporaryDirectory.appendingPathComponent("cassette-b01-src-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? fm.removeItem(at: root)
            try? fm.removeItem(at: srcDir)
        }
        do {
            try fm.createDirectory(at: srcDir, withIntermediateDirectories: true)
            let f1 = srcDir.appendingPathComponent("Track1.mp3")
            try Data("dummy".utf8).write(to: f1)

            // 1. B01 Fault injection: fail index write after file move -> must rollback finalDir & keep memory clean!
            let store = try LibraryStore(rootURL: root)
            struct SimulatedDiskFull: Error {}
            store.testFaultBeforeIndexWrite = { throw SimulatedDiskFull() }
            var threw = false
            do {
                _ = try store.commitImport(title: "ShouldRollback", orderedCandidates: [
                    ImportCandidate(sourceURL: f1, displayTitle: "T1", duration: 60, failureReason: nil)
                ])
            } catch {
                threw = true
            }
            expect(threw, "fault injection threw")
            expect(store.index.tapes.isEmpty, "B01 failed import did not pollute memory index")
            let leftoverDirs = (try? fm.contentsOfDirectory(atPath: store.tapesRootURL.path)) ?? []
            expect(leftoverDirs.isEmpty, "B01 failed import rolled back moved final directory")

            // 2. Normal import + safe delete rollback on fault
            store.testFaultBeforeIndexWrite = nil
            let imported = try store.commitImport(title: "GoodAlbum", orderedCandidates: [
                ImportCandidate(sourceURL: f1, displayTitle: "T1", duration: 60, failureReason: nil)
            ])
            store.testFaultBeforeIndexWrite = { throw SimulatedDiskFull() }
            var delThrew = false
            do { try store.deleteTape(id: imported.id) } catch { delThrew = true }
            expect(delThrew && fm.fileExists(atPath: store.tapesRootURL.appendingPathComponent(imported.id).path), "B01 failed delete rolled back quarantined directory")

            // 3. Corrupted existing index.json -> must NOT overwrite with empty library, must backup & throw!
            try Data("{not-valid-json".utf8).write(to: store.indexURL)
            var corruptedCaught = false
            do {
                _ = try LibraryStore(rootURL: root)
            } catch LibraryStore.StoreError.corruptedIndex(let backupPath) {
                corruptedCaught = fm.fileExists(atPath: backupPath)
            }
            expect(corruptedCaught, "B01 corrupted index preserved as backup instead of overwritten")

            // 4. v0.4 legacy index migration compatibility
            let legacyJSON = """
            {"activeTapeID":null,"tapes":[{"accentHex":"#E85D2A","createdAt":"2026-12-23T00:00:00Z","id":"legacy-1","isBuiltInDemo":false,"tracks":[{"duration":42,"fileExtension":"mp3","fileName":"01.mp3","id":"tr-1","title":"OldTrack"}],"title":"LegacyTape"}],"version":1}
            """
            try Data(legacyJSON.utf8).write(to: store.indexURL)
            let migrated = try LibraryStore(rootURL: root)
            expect(migrated.index.version == 3 && migrated.index.tapes.first?.sourceType == .local, "B01 v0.4 index migrated cleanly to v3")
            print("PASS B01 transactional store: import rollback, delete rollback, corrupted backup, v0.4 migration")
        } catch {
            FileHandle.standardError.write(Data("FAIL B01: \(error)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }

    static func runP02USDZAdapterChecks() {
        // Valid minimal asset
        let validAsset = USDZChassisLoader.makeMinimalTestAsset()
        do {
            let result = try USDZChassisLoader.validate(asset: validAsset)
            expect(result.doorPivot == MaterialScene.doorHinge, "USDZ valid pivot matched")
        } catch {
            fatalError("valid minimal USDZ failed: \(error)")
        }
        // Missing required nodes
        let emptyAsset = MDLAsset()
        var missingCaught = false
        do { _ = try USDZChassisLoader.validate(asset: emptyAsset) }
        catch USDZChassisLoader.LoadError.missingRequiredNodes(let list) {
            missingCaught = (list.count == USDZChassisLoader.requiredNodes.count)
        } catch {}
        expect(missingCaught, "USDZ missing nodes rejected")

        // O02: USDZChassisProvider gracefully falls back to parametric geometry on missing USDZ
        let missingURL = FileManager.default.temporaryDirectory.appendingPathComponent("nonexistent-r04.usdz")
        let usdzProvider = USDZChassisProvider(providerID: "r04-test", displayName: "R-04 Test", assetURL: missingURL)
        expect(usdzProvider.isUsingFallback && usdzProvider.fallbackReason != nil, "USDZChassisProvider records fallback on missing file")
        let fallbackScene = usdzProvider.buildScene(layout: .sixKey)
        expect(!fallbackScene.solid.isEmpty && !fallbackScene.window.isEmpty, "USDZChassisProvider fallback builds valid 6-key mesh")
        print("PASS P02/O01/O02 USDZ 12-node 6-key spec & ChassisProvider graceful fallback verified")
    }

    static func runP05P06XPBDAndJamChecks() {
        var physics = TapePhysics()
        physics.triggerJam(initialSlack: 40.0)
        for _ in 0..<120 {
            physics.step(dt: 1.0 / 60.0)
        }
        for p in physics.positions {
            expect(p.x.isFinite && p.y.isFinite && p.z.isFinite, "XPBD finite positions")
            expect(p.y >= TapePhysics.floorY - 0.01, "XPBD respects floor boundary")
        }
        let tris = physics.buildRibbonTriangles()
        expect(!tris.isEmpty && tris.count % 3 == 0, "XPBD builds valid Ribbon triangles")

        // Wind until slack converges to 0
        var cleared = false
        for _ in 0..<25 {
            if physics.wind(deltaRadians: 0.4) {
                cleared = true
                break
            }
        }
        expect(cleared && !physics.isJammed && physics.slackLength == 0, "XPBD slack converges to 0 on winding")

        // Deck jam contract (H08)
        var deck = Deck()
        guard case let .prepare(prep)? = deck.loadTape("J").only else { fatalError() }
        deck.closeDoor(load: prep.load)
        deck.prepared(prep, durations: [30])
        guard case let .start(st, _, _)? = deck.play().only else { fatalError() }
        _ = deck.playbackStarted(st, success: true)
        deck.updatePosition(st, track: 0, offset: 9.0, hostTime: 50)
        let jamEffects = deck.triggerJam()
        expect(deck.phase == .jammed && jamEffects.contains(.halt) && deck.play().isEmpty, "Jam halts and blocks Play")
        deck.clearJam(load: prep.load)
        expect(deck.phase == .ready && abs(deck.confirmedPosition - 9.0) < 1e-9, "clearJam restores READY without changing position")
        print("PASS P05/P06 XPBD solver, Ribbon mesh, slack convergence, and Deck jam contract")
    }

    static func runP07P08FoldableHingeChecks() {
        var hinge = FoldableHingeState()
        // Hysteresis in (20, 75) retains Closed
        expect(hinge.updateAngle(45).isEmpty && hinge.posture == .closed, "Hysteresis keeps Closed at 45 deg")
        // Open at 140 pauses playback
        let openActions = hinge.updateAngle(140)
        expect(openActions == [.pauseOnOpen] && hinge.posture == .open, "Open at 140 emits pauseOnOpen")
        // Hysteresis in (20, 75) coming from Open retains Open
        expect(hinge.updateAngle(50).isEmpty && hinge.posture == .open, "Hysteresis keeps Open at 50 deg")

        // B02: Apple Music CANNOT arm auto-play on lid close!
        hinge.armClosePlayIntent(source: .appleMusic, load: 1, command: 1)
        expect(hinge.pendingCloseIntent == nil, "B02 Apple Music does not arm close-to-play")

        // Local tape arms one-shot intent consumed once on close
        hinge.armClosePlayIntent(source: .local, load: 2, command: 5)
        let closeActions = hinge.updateAngle(10)
        expect(closeActions == [.consumeClosePlayIntent(source: .local, load: 2, command: 5)] && hinge.pendingCloseIntent == nil, "One-shot close-play consumed once")
        // Tent mode toggle & exit
        _ = hinge.setTentMode(true)
        expect(hinge.posture == .tent, "Tent override active")
        _ = hinge.setTentMode(false)
        expect(hinge.posture == .closed, "Tent exit restores angle-derived posture")
        print("PASS P07/P08/B02/H05 foldable hinge intervals, hysteresis, Tent mode, and one-shot close-play policy")
    }

    static func runP11TapeDSPChecks() {
        let dsp = TapeDSPProcessor()
        let count = 4800
        var dry = [Float](repeating: 0, count: count)
        for i in 0..<count {
            dry[i] = Float(0.5 * sin(2.0 * .pi * 440.0 * Double(i) / 48_000.0))
        }
        // 1. Exact bypass when both DSP and static noise are off (stereo)
        var bypassL = dry
        var bypassR = dry
        bypassL.withUnsafeMutableBufferPointer { ptrL in
            bypassR.withUnsafeMutableBufferPointer { ptrR in
                dsp.processStereo(left: ptrL.baseAddress!, right: ptrR.baseAddress!, frameCount: count, sampleRate: 48_000)
            }
        }
        expect(bypassL == dry && bypassR == dry, "Stereo DSP off is bit-identical bypass")

        // 2. Active DSP + Static Noise: bounded peak, zero NaN, audible harmonic/hiss delta & stereo decorrelated hiss
        dsp.parameters.dspEnabled = true
        dsp.parameters.staticNoiseEnabled = true
        var wetL = dry
        var wetR = dry
        wetL.withUnsafeMutableBufferPointer { ptrL in
            wetR.withUnsafeMutableBufferPointer { ptrR in
                dsp.processStereo(left: ptrL.baseAddress!, right: ptrR.baseAddress!, frameCount: count, sampleRate: 48_000)
            }
        }
        var maxPeak: Float = 0
        var diffSum: Double = 0
        var lrDiffSum: Double = 0
        for i in 0..<count {
            expect(wetL[i].isFinite && wetR[i].isFinite, "Stereo DSP output finite")
            maxPeak = max(maxPeak, max(abs(wetL[i]), abs(wetR[i])))
            diffSum += abs(Double(wetL[i] - dry[i]))
            lrDiffSum += abs(Double(wetL[i] - wetR[i]))
        }
        expect(maxPeak <= 0.9801 && diffSum / Double(count) > 0.01 && lrDiffSum > 0.001, "Stereo DSP produces bounded analog coloration & stereo hiss")

        // 3. Rapid 100-toggle stability test (zero NaN, bounded)
        var toggleL = dry
        var toggleR = dry
        for t in 0..<100 {
            dsp.parameters.dspEnabled = (t % 2 == 0)
            dsp.parameters.staticNoiseEnabled = (t % 3 == 0)
            toggleL.withUnsafeMutableBufferPointer { ptrL in
                toggleR.withUnsafeMutableBufferPointer { ptrR in
                    dsp.processStereo(left: ptrL.baseAddress!, right: ptrR.baseAddress!, frameCount: 256, sampleRate: 48_000)
                }
            }
            for i in 0..<256 {
                expect(toggleL[i].isFinite && abs(toggleL[i]) <= 0.9801, "Rapid toggle L finite & bounded")
                expect(toggleR[i].isFinite && abs(toggleR[i]) <= 0.9801, "Rapid toggle R finite & bounded")
            }
        }

        // 4. R01 Crash-journal delete recovery verification (P0-03)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("cassette-journal-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        do {
            let s1 = try LibraryStore(rootURL: tmp)
            let srcFile = tmp.appendingPathComponent("src.wav")
            try Data("FAKE_AUDIO_BYTES".utf8).write(to: srcFile)
            let cand = ImportCandidate(sourceURL: srcFile, displayTitle: "Track 1", duration: 10.0, failureReason: nil)
            let tape = try s1.commitImport(title: "Crash Recovery Album", orderedCandidates: [cand], accentHex: "#2F6690")
            let liveDir = s1.tapesRootURL.appendingPathComponent(tape.id, isDirectory: true)
            let qDir = tmp.appendingPathComponent("Quarantine/del-\(tape.id)", isDirectory: true)
            // Simulate a crash mid-delete: liveDir moved to Quarantine, journal written, index NOT updated yet!
            try FileManager.default.moveItem(at: liveDir, to: qDir)
            let journalData = try JSONEncoder().encode(["operation": "deleting", "tapeID": tape.id, "stagingDirName": "del-\(tape.id)"])
            try journalData.write(to: tmp.appendingPathComponent("journal.json"))
            // Re-open store -> journal replay must restore liveDir cleanly!
            let s2 = try LibraryStore(rootURL: tmp)
            expect(FileManager.default.fileExists(atPath: liveDir.path), "Delete crash journal restored live tape directory")
            expect(s2.index.tapes.contains(where: { $0.id == tape.id }), "Index still contains restored tape")
            // Also verify ArtworkGenerator produces valid 512x512 CGImages
            let art = ArtworkGenerator.builtInCover(style: "night-train", title: "Midnight Express", artist: "TAPE LAB", accentHex: "#2F6690")
            expect(art != nil && art?.width == 512 && art?.height == 512, "ArtworkGenerator creates 512x512 cover")

            // 5. S02 60-op concurrent mixed LibraryStore transaction stress test (imports + checkpoints)
            let stressStore = try LibraryStore(rootURL: tmp.appendingPathComponent("stress", isDirectory: true))
            let baseTape = try stressStore.commitImport(title: "Base", orderedCandidates: [cand], accentHex: "#2F6690")
            DispatchQueue.concurrentPerform(iterations: 60) { i in
                if i % 3 == 0 {
                    _ = try? stressStore.commitImport(title: "Album \(i)", orderedCandidates: [cand], accentHex: "#D95D2B")
                } else {
                    try? stressStore.saveResume(tapeID: baseTape.id, trackIndex: 0, offsetSeconds: Double(i % 9) + 0.5)
                }
            }
            // 1 base + 20 concurrent imports = exactly 21 tapes, zero lost index entries!
            expect(stressStore.index.tapes.count == 21, "S02 concurrent imports + checkpoints lost zero index entries")

            // 6. S06 DeckProjection & WindingGestureState deadzone reset
            let proj = DeckProjection(viewSize: CGSize(width: 366, height: 398))
            let keys = proj.sixKeyGeometry()
            expect(keys.stepWidth >= 44.0 && keys.hitHeight >= 52.0, "S06 iPhone key hit target >= 44x52pt")
            var wg = WindingGestureState(deadzoneRadius: 14.0, maxStartRadius: 120.0)
            let lc = CGPoint(x: 100, y: 100), rc = CGPoint(x: 200, y: 100)
            _ = wg.update(location: CGPoint(x: 140, y: 100), startLocation: CGPoint(x: 140, y: 100), leftCenter: lc, rightCenter: rc)
            // Enter deadzone -> must clear lastAngle so exiting at opposite side returns nil (no jump!)
            let inDZ = wg.update(location: CGPoint(x: 102, y: 100), startLocation: CGPoint(x: 140, y: 100), leftCenter: lc, rightCenter: rc)
            let afterDZ = wg.update(location: CGPoint(x: 60, y: 100), startLocation: CGPoint(x: 140, y: 100), leftCenter: lc, rightCenter: rc)
            expect(inDZ == nil && afterDZ == nil, "S06 deadzone clears lastAngle preventing exit jump")
        } catch {
            fatalError("R01/S02/S06 Journal/Stress/Gesture check failed: \(error)")
        }

        print(String(format: "PASS P11/S02/S06 Stereo TapeDSP (100 toggles), Concurrent Store Stress (60 ops), DeckProjection & WindingGesture: peak=%.4f", maxPeak))
    }

    static func runV14Phase2Checks() {
        // 1. V03 DriveTrainKinematics exact opposite-direction tooth-ratio meshing
        let drive = DriveTrainKinematics.compute(supplyAngle: 1.1, takeUpAngle: 1.5)
        let expectedLeft: Float = 1.1 * 0.85
        let expectedIdler: Float = -expectedLeft * (14.0 / 11.0) + (.pi / 11.0)
        expect(abs(drive.leftGearAngle - expectedLeft) < 1e-5, "Left drive gear tracks supply shaft")
        expect(abs(drive.idlerGearAngle - expectedIdler) < 1e-5, "Idler gear meshes opposite direction at 14:11 tooth ratio")
        expect(abs(drive.flywheelAngle - ((1.1 + 1.5) * 1.45)) < 1e-4, "Flywheel spins coupled to reel transport")

        // 2. V06 Zero-duplication Mixtape & Cassette customization persistence
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("cassette-v14-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        do {
            let store = try LibraryStore(rootURL: tmp)
            let src = tmp.appendingPathComponent("song.wav")
            try Data("WAVE_BYTES".utf8).write(to: src)
            let orig = try store.commitImport(
                title: "Source Album",
                orderedCandidates: [ImportCandidate(sourceURL: src, displayTitle: "Track A", duration: 120, failureReason: nil)],
                accentHex: "#2F6690"
            )
            try store.updateCustomization(
                id: orig.id,
                title: "Custom Title",
                artist: "Studio Artist",
                accentHex: "#D95D2B",
                shellStyle: .studioOrange
            )
            let customized = store.index.tapes.first(where: { $0.id == orig.id })!
            expect(customized.shellStyle == CassetteShellStyle.studioOrange.rawValue && customized.artworkVersion == orig.artworkVersion + 1, "Customization updates shellStyle and bumps artworkVersion")

            var refTrack = orig.tracks[0]
            refTrack.sourceTapeID = orig.id
            let mix = try store.createMixtape(
                title: "My Mix",
                artist: "MIX LAB",
                accentHex: "#2A7B6F",
                shellStyle: .midnightBlue,
                tracks: [refTrack]
            )
            expect(mix.tracks.count == 1 && mix.tracks[0].sourceTapeID == orig.id, "Mixtape references sourceTapeID without duplicating audio")
            let resolvedURL = store.trackURL(tapeID: mix.id, track: mix.tracks[0])
            expect(resolvedURL.path.contains(orig.id) && FileManager.default.fileExists(atPath: resolvedURL.path), "Mixtape track resolves to original audio file")

            // 3. G03 Custom cover photo persistence
            try store.saveCustomCover(id: orig.id, jpegData: Data("JPEG_TEST_BYTES".utf8))
            expect(FileManager.default.fileExists(atPath: store.customCoverURL(tapeID: orig.id).path), "G03 custom cover persisted in tape directory")

            // 4. G02 180-degree Side A/B flip ritual apex & completion
            var flipMech = DeckMechanics()
            _ = flipMech.beginLoad(loadInstance: 1, skipAnimations: true)
            _ = flipMech.beginFlipSide(loadInstance: 1, skipAnimations: false)
            var apexHits = 0
            for _ in 0..<120 {
                _ = flipMech.step(dt: 1.0 / 60.0)
                if flipMech.takeFlipApex() { apexHits += 1 }
            }
            expect(apexHits == 1 && abs(flipMech.cassetteFlipYaw) < 1e-4 && flipMech.doorAngle == 0, "G02 Side A/B flip emits apex once and reseats cleanly")

            // 5. P01 Side A/B track partitioning & C46/C60/C90 tape length spec persistence
            var trA = orig.tracks[0]; trA.sourceTapeID = orig.id; trA.side = .sideA
            let trB = TrackRecord(id: "tr-b", title: "Side B Track", fileName: orig.tracks[0].fileName, duration: 95, fileExtension: "wav", sourceTapeID: orig.id, side: .sideB)
            let abMix = try store.createMixtape(
                title: "A/B Studio Mix",
                artist: "MIX LAB",
                accentHex: "#D95D2B",
                shellStyle: .matteBlack,
                lengthSpec: .c90,
                tracks: [trA, trB]
            )
            expect(abMix.tapeLengthSpec == .c90 && abMix.trackIndices(for: .sideA) == [0] && abMix.trackIndices(for: .sideB) == [1], "P01 explicit Side A/B partitioning and C90 spec persisted")

            // 6. P02 CassetteWidgetSnapshot UserDefaults round-trip
            let suiteName = "cassette.test.widget.\(UUID().uuidString)"
            let testDefaults = UserDefaults(suiteName: suiteName)!
            defer { testDefaults.removePersistentDomain(forName: suiteName) }
            let snap = CassetteWidgetSnapshot(
                tapeTitle: abMix.title,
                artist: abMix.artist,
                trackTitle: trB.title,
                sideLabel: TapeSide.sideB.label,
                lengthSpec: TapeLengthSpec.c90.rawValue,
                shellStyleRaw: CassetteShellStyle.matteBlack.rawValue,
                accentHex: "#D95D2B",
                isPlaying: true,
                progress: 0.64,
                updatedAt: Date()
            )
            WidgetSnapshotStore.save(snap, to: testDefaults)
            let loadedSnap = WidgetSnapshotStore.load(from: testDefaults)
            expect(loadedSnap.tapeTitle == abMix.title && loadedSnap.sideLabel == "SIDE B" && loadedSnap.lengthSpec == "C90" && loadedSnap.isPlaying, "P02 WidgetSnapshotStore round-trip verified")

            // 7. P1-3 Mixtape delete protection: source album referenced by Mixtape CANNOT be deleted!
            var refDeleteBlocked = false
            do {
                try store.deleteTape(id: orig.id)
            } catch LibraryStore.StoreError.referencedByMixtape(let names) {
                refDeleteBlocked = !names.isEmpty
            }
            expect(refDeleteBlocked && store.index.tapes.contains(where: { $0.id == orig.id }), "P1-3 deleting source album referenced by Mixtape is blocked")

            // 8. P2-13 Continuous unwrapped reel angles (monotonic across 2*pi wrap so gear ratios never jump!)
            let geom = ReelGeometry(hubRadius: 11, fullRadius: 23, speed: 47.6)
            let pEarly = geom.pose(at: 5.0, duration: 120.0)
            let pLater = geom.pose(at: 10.0, duration: 120.0)
            expect(pLater.supplyAngle > pEarly.supplyAngle && pLater.supplyAngle > 2 * .pi, "P2-13 ReelGeometry supplyAngle is continuous & unwrapped")

            // 9. P2-12 Shared 3D perspective DeckProjection shifts key & reel centers under yaw/pitch orbit
            let projFront = DeckProjection(viewSize: CGSize(width: 390, height: 424), yawDegrees: 0, pitchDegrees: 0)
            let projOrbit = DeckProjection(viewSize: CGSize(width: 390, height: 424), yawDegrees: -16, pitchDegrees: 8)
            expect(abs(projOrbit.sixKeyGeometry().centerX - projFront.sixKeyGeometry().centerX) > 2.0 && abs(projOrbit.leftReelCenter.y - projFront.leftReelCenter.y) > 1.0, "P2-12 DeckProjection tracks 3D perspective yaw/pitch orbit")
        } catch {
            fatalError("V14/V16/V17/V17.1 checks failed: \(error)")
        }
        print("PASS V1.7.1 Astra Remediation: Mixtape Delete Guard, Unwrapped Gear Angles, A/B Partition & WidgetSnapshot")
    }

    static func referenceAngles(to time: Double, duration: Double) -> (Double, Double) {
        let steps = 65_536
        let step = time / Double(steps)
        var supply = 0.0
        var takeUp = 0.0
        for index in 0..<steps {
            let fraction = (Double(index) + 0.5) * step / duration
            supply += 47.6 * step / sqrt(529 - 408 * fraction)
            takeUp += 47.6 * step / sqrt(121 + 408 * fraction)
        }
        return (supply, takeUp)
    }
}

private extension Array {
    var only: Element? { count == 1 ? first : nil }
}
