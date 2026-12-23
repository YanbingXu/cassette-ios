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
        print("ALL V1.1 CORE / PHYSICS / FOLDABLE / USDZ / DSP / STORE CHECKS PASSED")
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

        // H06: Pause during preview MUST revoke previewRestorePlaying!
        _ = deck.beginPreview(.forward)
        deck.updatePreview(dt: 1.0)
        let pauseEffects = deck.pause()
        expect(pauseEffects.contains(.pauseAudio) && deck.previewPosition == nil && deck.phase == .paused, "Pause during preview revokes preview")
        expect(deck.cancelPreview().isEmpty, "cancelPreview after Pause does NOT resurrect playback")

        // H07: Cross-track failure preserves resume & enters .failed (does NOT clearResume!)
        guard case let .start(s2, _, _)? = deck.play().only else { fatalError() }
        _ = deck.playbackStarted(s2, success: true)
        let failEffects = deck.crossTrackFailed(s2, track: 1)
        expect(deck.phase == .failed && failEffects.contains(.saveResume(tape: "ALBUM", track: 1, offset: 0)) && !failEffects.contains(.clearResume(tape: "ALBUM")), "crossTrackFailed preserves resume")
        print("PASS T11/H03/H06/H07 optional duration, preview-pause race, and cross-track failure semantics")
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
            missingCaught = !list.isEmpty
        } catch {}
        expect(missingCaught, "USDZ missing nodes rejected")
        print("PASS P02/M04 USDZ adapter: minimal fixture valid, missing-node fallback verified")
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
        } catch {
            fatalError("R01 Journal/Artwork check failed: \(error)")
        }

        print(String(format: "PASS P11/R01 Stereo TapeDSP (100 toggles), Delete-Journal Crash Recovery & ArtworkGenerator: peak=%.4f, meanDiff=%.4f", maxPeak, diffSum / Double(count)))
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
