#if canImport(AppKit)
import AppKit
import CryptoKit

/// Skúšky novších verzií (Homebrew), týždenného plánu a minimálnych verzií z podpísaného manifestu; volá `ToolUpdates.selfTest()`.
extension ToolUpdates {
    static func selfTestNewer(_ check: (String, Bool) -> Void) {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        // Týždenný plán (čistá funkcia)
        check("weekly: no last check = run", ToolLatest.weeklyDue(last: nil, now: now) && ToolLatest.weeklyDue(last: Date(timeIntervalSince1970: 0), now: now)
              && ToolLatest.weeklyDue(last: Date(timeIntervalSince1970: -5), now: now))
        check("weekly: at most once in 7 days", !ToolLatest.weeklyDue(last: now.addingTimeInterval(-3600), now: now)
              && !ToolLatest.weeklyDue(last: now.addingTimeInterval(-6.99 * 86400), now: now)
              && ToolLatest.weeklyDue(last: now.addingTimeInterval(-7 * 86400), now: now) && ToolLatest.weeklyDue(last: now.addingTimeInterval(-90 * 86400), now: now))
        check("weekly: clock set back = run, tiny skew = not", ToolLatest.weeklyDue(last: now.addingTimeInterval(10 * 86400), now: now)
              && !ToolLatest.weeklyDue(last: now.addingTimeInterval(60), now: now))
        check("weekly: daily interval", !ToolLatest.weeklyDue(last: now.addingTimeInterval(-3600), now: now, interval: 86400)
              && ToolLatest.weeklyDue(last: now.addingTimeInterval(-86400), now: now, interval: 86400))

        // Výstup `brew outdated --json=v2`
        let names: Set<String> = ["ghostscript", "libreoffice", "qpdf"]
        let json = """
        {"formulae":[{"name":"ghostscript","installed_versions":["10.3.1"],"current_version":"10.4.0","pinned":false},
                     {"name":"other","installed_versions":["1"],"current_version":"2"}],
         "casks":[{"name":"libreoffice","installed_versions":"24.8","current_version":"24.8.1"}]}
        """
        let parsed = ToolLatest.parseBrewOutdated(Data(json.utf8), names: names)
        check("brew json: outdated ones, only requested names", parsed == ["ghostscript": "10.4.0", "libreoffice": "24.8.1"])
        check("brew json: nothing outdated is an empty result, not nil", ToolLatest.parseBrewOutdated(Data(#"{"formulae":[],"casks":[]}"#.utf8), names: names) == [:])
        check("brew json: not json / wrong shape = nil", ToolLatest.parseBrewOutdated(Data("Error: No such keg".utf8), names: names) == nil
              && ToolLatest.parseBrewOutdated(Data("[1,2]".utf8), names: names) == nil && ToolLatest.parseBrewOutdated(Data("{}".utf8), names: names) == nil
              && ToolLatest.parseBrewOutdated(Data(), names: names) == nil)
        let hostile = #"{"formulae":[{"name":"ghostscript","current_version":"<script>alert(1)</script>"},{"name":"qpdf","current_version":"1;rm -rf /"},{"name":"libreoffice","current_version":5},{"name":["x"],"current_version":"1"},42,null,{"name":"qpdf"}],"casks":"nope"}"#
        check("brew json: hostile versions and types are dropped", ToolLatest.parseBrewOutdated(Data(hostile.utf8), names: names) == [:])
        check("brew json: very long version is dropped", ToolLatest.parseBrewOutdated(Data(("{\"formulae\":[{\"name\":\"qpdf\",\"current_version\":\"" + String(repeating: "9", count: 500) + "\"}]}").utf8), names: names) == [:])
        let big = "{\"formulae\":[" + String(repeating: #"{"name":"x","current_version":"1"},"#, count: 200_000) + #"{"name":"qpdf","current_version":"11.9.1"}]}"#
        check("brew json: huge output is refused", big.utf8.count > 2 * 1024 * 1024 && ToolLatest.parseBrewOutdated(Data(big.utf8), names: names) == nil)
        check("brew json: deep nesting does not crash", ToolLatest.parseBrewOutdated(Data((String(repeating: "[", count: 5000) + String(repeating: "]", count: 5000)).utf8), names: names) == nil)
        var many = "{\"formulae\":["
        for index in 0..<5000 { many += "{\"name\":\"n\(index)\",\"current_version\":\"1\"}," }
        many += "{\"name\":\"qpdf\",\"current_version\":\"11.9.1\"}]}"
        check("brew json: only the first 2000 items are read", ToolLatest.parseBrewOutdated(Data(many.utf8), names: names) == [:])
        check("shown version: plain characters only", ToolLatest.cleanShown("10.4.0_1") == "10.4.0_1" && ToolLatest.cleanShown("") == "" && ToolLatest.cleanShown("a1") == ""
              && ToolLatest.cleanShown("1 2") == "" && ToolLatest.cleanShown("1\n2") == "" && ToolLatest.cleanShown("1.0<") == "" && ToolLatest.cleanShown("10.4.0\n") == "")

        // Príkazy a prostredie
        let commands = ToolLatest.brewCommands(brew: "/opt/homebrew/bin/brew", formulae: ["ghostscript", "qpdf"], casks: ["libreoffice"])
        check("brew commands: exact argv, no shell, no update", commands.count == 2
              && commands[0].command == ["/opt/homebrew/bin/brew", "outdated", "--json=v2", "--formula", "ghostscript", "qpdf"]
              && commands[1].command == ["/opt/homebrew/bin/brew", "outdated", "--json=v2", "--cask", "libreoffice"])
        check("brew commands: relative brew refused", ToolLatest.brewCommands(brew: "brew", formulae: ["qpdf"], casks: []).isEmpty
              && ToolLatest.brewCommands(brew: "/opt/homebrew/bin/brew", formulae: [], casks: []).isEmpty)
        let env = ToolLatest.brewEnvironment(["PATH": "/usr/bin", "HOME": "/h", "DYLD_INSERT_LIBRARIES": "/x", "HOMEBREW_BREW_GIT_REMOTE": "evil", "LD_PRELOAD": "/y"])
        check("brew environment: minimal, no auto-update", env["PATH"] == "/usr/bin" && env["HOME"] == "/h" && env["HOMEBREW_NO_AUTO_UPDATE"] == "1"
              && env["DYLD_INSERT_LIBRARIES"] == nil && env["HOMEBREW_BREW_GIT_REMOTE"] == nil && env["LD_PRELOAD"] == nil)

        // Kontrola s vloženým spúšťaním
        let entries: [(name: String, manager: ToolUpdates.Manager)] = [("Ghostscript", .homebrewFormula("ghostscript")), ("qpdf", .homebrewFormula("qpdf")),
                                                                       ("LibreOffice", .homebrewCask("libreoffice")), ("ffmpeg", .manual)]
        var asked: [[String]] = []
        let done = ToolLatest.check(entries: entries, brew: "/opt/homebrew/bin/brew") { command in
            asked.append(command)
            return command.contains("--formula") ? Data(json.utf8) : Data(#"{"formulae":[],"casks":[]}"#.utf8)
        }
        check("check: newer / current / manual unknown", done["Ghostscript"] == ToolLatest.Result(kind: .newer, version: "10.4.0") && done["qpdf"] == ToolLatest.Result(kind: .current)
              && done["LibreOffice"] == ToolLatest.Result(kind: .current) && done["ffmpeg"] == ToolLatest.unknown)
        check("check: two brew questions, no root, nothing installed", asked.count == 2 && asked.allSatisfy { $0[1] == "outdated" && !$0.contains("upgrade") && !$0.contains("sudo") })
        let broken = ToolLatest.check(entries: entries, brew: "/opt/homebrew/bin/brew") { _ in nil }
        check("check: brew failure = unknown for all", broken.values.allSatisfy { $0 == ToolLatest.unknown } && broken.count == 4)
        let garbage = ToolLatest.check(entries: entries, brew: "/opt/homebrew/bin/brew") { _ in Data("Error: boom".utf8) }
        check("check: garbage output = unknown, not 'current'", garbage.values.allSatisfy { $0 == ToolLatest.unknown })
        check("check: no brew = unknown", ToolLatest.check(entries: entries, brew: nil) { _ in Data(json.utf8) }.values.allSatisfy { $0 == ToolLatest.unknown })
        check("check: only manual tools = brew not asked", { var calls = 0; _ = ToolLatest.check(entries: [("ffmpeg", .manual)], brew: "/opt/homebrew/bin/brew") { _ in calls += 1; return nil }; return calls == 0 }())
        // Skutočné spustenie falošného brew: nesmie dostať cudzie premenné a musí sa zastaviť pri nekonečnom výstupe.
        let dir = NSTemporaryDirectory() + "rsc-toollatest-\(getpid())"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let fakeBrew = dir + "/brew"
        try? "#!/bin/sh\nif [ -n \"$DYLD_INSERT_LIBRARIES\" ]; then echo '{\"formulae\":[],\"casks\":[]}'; exit 0; fi\nprintf '{\"formulae\":[{\"name\":\"qpdf\",\"current_version\":\"11.9.1\"}],\"casks\":[]}'\n".write(toFile: fakeBrew, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fakeBrew)
        setenv("DYLD_INSERT_LIBRARIES", "/nonexistent.dylib", 1)
        let real = ToolLatest.check(entries: [("qpdf", .homebrewFormula("qpdf"))], brew: fakeBrew)
        unsetenv("DYLD_INSERT_LIBRARIES")
        check("check: real run of a fake brew (no DYLD_* passed)", real["qpdf"] == ToolLatest.Result(kind: .newer, version: "11.9.1"))
        let endless = dir + "/endless"
        try? "#!/bin/sh\nwhile :; do echo '{\"formulae\":[{\"name\":\"qpdf\",\"current_version\":\"9\"}'; done\n".write(toFile: endless, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: endless)
        let started = Date()
        let capped = ToolLatest.check(entries: [("qpdf", .homebrewFormula("qpdf"))], brew: endless)
        check("check: endless brew output is capped", capped["qpdf"] == ToolLatest.unknown && Date().timeIntervalSince(started) < 30)

        // Uložený výsledok
        let stored = ToolLatest.serialize(done, installed: ["Ghostscript": "10.3.1", "qpdf": "11.9.0"], now: now)
        let back = ToolLatest.parse(stored)
        check("stored result round trip", back.checked == now && back.results["Ghostscript"] == ToolLatest.Result(kind: .newer, version: "10.4.0") && back.installed["qpdf"] == "11.9.0")
        check("stored result shown only for the same installed version",
              ToolLatest.visible(back.results, installedThen: back.installed, name: "Ghostscript", installedNow: "10.3.1").kind == .newer
              && ToolLatest.visible(back.results, installedThen: back.installed, name: "Ghostscript", installedNow: "10.4.0") == ToolLatest.unknown
              && ToolLatest.visible(back.results, installedThen: back.installed, name: "Ghostscript", installedNow: "") == ToolLatest.unknown)
        check("stored result: damaged data = empty", ToolLatest.parse("nonsense").results.isEmpty && ToolLatest.parse(nil).results.isEmpty
              && ToolLatest.parse(String(repeating: "x", count: 200_000)).results.isEmpty && ToolLatest.parse(#"{"tools":5}"#).results.isEmpty)
        check("stored result: foreign version and kind are dropped", ToolLatest.parse(#"{"checked":1,"tools":{"a":{"kind":"newer","version":"<b>"},"b":{"kind":"evil"},"c":{"kind":"current"}}}"#).results == ["c": ToolLatest.Result(kind: .current)])

        // Minimá z manifestu
        let good: [String: Any] = ["ghostscript": ["min": "10.4.0", "reason_sk": "diera v gs", "reason_en": "hole in gs", "block": true],
                                   "ffmpeg": ["min": "7.1"], "rclone": ["min": "1.70", "block": true]]
        let parsedMin = ToolMinimums.parse(good)
        check("minimums: valid entries", parsedMin["ghostscript"] == ToolMinimums.Entry(version: [10, 4, 0], reasonSk: "diera v gs", reasonEn: "hole in gs", block: true)
              && parsedMin["ffmpeg"] == ToolMinimums.Entry(version: [7, 1]))
        check("minimums: block only for tools that open untrusted files", parsedMin["rclone"]?.block == false)
        check("minimums: unknown tool ids dropped", ToolMinimums.parse(["evil": ["min": "1"], "../x": ["min": "1"]]).isEmpty)
        for bad in ["10.4.0.0.1", "10..4", "v10.4", "10.4-beta", "", "١٠.٤", "99999.1", " 10.4", "10.4\n", "10.4.0\n"] {
            check("minimums: bad version \(bad.debugDescription)", ToolMinimums.parse(["ghostscript": ["min": bad]]).isEmpty)
        }
        check("minimums: min must be a string", ToolMinimums.parse(["ghostscript": ["min": 10.4]]).isEmpty && ToolMinimums.parse(["ghostscript": "10.4"]).isEmpty
              && ToolMinimums.parse(["ghostscript": ["min": ["10"]]]).isEmpty)
        check("minimums: reason is plain text up to 160 characters",
              ToolMinimums.parse(["ghostscript": ["min": "10.4", "reason_sk": String(repeating: "x", count: 161)]])["ghostscript"]?.reasonSk == ""
              && ToolMinimums.parse(["ghostscript": ["min": "10.4", "reason_en": "<b>x</b>"]])["ghostscript"]?.reasonEn == ""
              && ToolMinimums.parse(["ghostscript": ["min": "10.4", "reason_en": "a\u{1B}[31mb"]])["ghostscript"]?.reasonEn == ""
              && ToolMinimums.parse(["ghostscript": ["min": "10.4", "reason_en": "a&amp;b"]])["ghostscript"]?.reasonEn == ""
              && ToolMinimums.parse(["ghostscript": ["min": "10.4", "reason_en": "ok text"]])["ghostscript"]?.reasonEn == "ok text")
        check("minimums: block must be a real true", ToolMinimums.parse(["ghostscript": ["min": "10.4", "block": "true"]])["ghostscript"]?.block == false)
        check("minimums: junk input", ToolMinimums.parse(nil).isEmpty && ToolMinimums.parse(5).isEmpty && ToolMinimums.parse([1, 2]).isEmpty && ToolMinimums.parse("x").isEmpty)
        var flood: [String: Any] = [:]
        for index in 0..<500 { flood["k\(index)"] = ["min": "1"] }
        check("minimums: huge list of unknown ids", ToolMinimums.parse(flood).isEmpty)
        check("minimums: ids match tool table", ToolMinimums.ids.count == 9 && ToolMinimums.ids.values.allSatisfy { name in specs.contains { $0.name == name } || name == "tesseract" }
              && ToolMinimums.id(forTool: "7-Zip") == "7zip" && ToolMinimums.id(forTool: "nothing") == nil)
        // Slučovanie: len zvyšuje
        check("merge: raises the minimum", ToolMinimums.merge(id: "ghostscript", builtin: [10, 3, 1], extra: parsedMin).minimum == [10, 4, 0])
        check("merge: a LOWER minimum is ignored", ToolMinimums.merge(id: "ghostscript", builtin: [10, 3, 1], extra: ["ghostscript": ToolMinimums.Entry(version: [9, 0])]).minimum == [10, 3, 1]
              && ToolMinimums.merge(id: "ghostscript", builtin: [10, 3, 1], extra: ["ghostscript": ToolMinimums.Entry(version: [9, 0])]).entry == nil)
        check("merge: an equal minimum changes nothing", ToolMinimums.merge(id: "ghostscript", builtin: [10, 3, 1], extra: ["ghostscript": ToolMinimums.Entry(version: [10, 3, 1], block: true)]).entry == nil)
        check("merge: without a built-in minimum the manifest counts", ToolMinimums.merge(id: "ffmpeg", builtin: nil, extra: parsedMin).minimum == [7, 1])
        check("merge: unknown tool = built-in", ToolMinimums.merge(id: "qpdf", builtin: [1], extra: parsedMin).minimum == [1])
        check("reason in the app language", ToolMinimums.reason(parsedMin["ghostscript"]!, language: "sk") == "diera v gs" && ToolMinimums.reason(parsedMin["ghostscript"]!, language: "fr") == "hole in gs"
              && ToolMinimums.reason(ToolMinimums.Entry(version: [1], reasonEn: "only en"), language: "sk") == "only en")

        // Podpis (odhodený kľúč)
        let key = Curve25519.Signing.PrivateKey()
        let keyHex = key.publicKey.rawRepresentation.map { String(format: "%02x", $0) }.joined()
        func manifest(_ version: String = "3.6.0", minimums: [String: Any]? = nil, app: String = "rsync-commander") -> Data {
            var object: [String: Any] = ["app": app, "version": version, "files": [String: String](), "sha256": [String: String]()]
            if let minimums { object["tool_minimums"] = minimums }
            return (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
        }
        func sign(_ data: Data) -> Data { Data(((try? key.signature(for: data)) ?? Data()).base64EncodedString().utf8) }
        let signed = manifest(minimums: good)
        let signature = sign(signed)
        let result = ToolMinimums.fromManifest(signed, signature: signature, keyHex: keyHex)
        check("manifest: valid signature, minimums read", result?.version == "3.6.0" && result?.minimums["ghostscript"]?.version == [10, 4, 0])
        check("manifest: changed bytes = no minimums", ToolMinimums.fromManifest(signed + Data(" ".utf8), signature: signature, keyHex: keyHex) == nil)
        check("manifest: wrong key = no minimums", ToolMinimums.fromManifest(signed, signature: signature, keyHex: ToolMinimums.publicKeyHex) == nil
              && ToolMinimums.fromManifest(signed, signature: signature, keyHex: String(repeating: "0", count: 64)) == nil)
        check("manifest: bad signature text", ToolMinimums.fromManifest(signed, signature: Data("AAAA".utf8), keyHex: keyHex) == nil && ToolMinimums.fromManifest(signed, signature: Data(), keyHex: keyHex) == nil
              && ToolMinimums.fromManifest(signed, signature: Data("!!!".utf8), keyHex: keyHex) == nil)
        let foreign = manifest(app: "other")
        check("manifest: another app is refused", ToolMinimums.fromManifest(foreign, signature: sign(foreign), keyHex: keyHex) == nil)
        let oddVersion = manifest("not-a-version")
        let newlineVersion = manifest("3.6.0\n")
        check("manifest: release version with a trailing newline refused", ToolMinimums.fromManifest(newlineVersion, signature: sign(newlineVersion), keyHex: keyHex) == nil)
        check("manifest: bad release version refused", ToolMinimums.fromManifest(oddVersion, signature: sign(oddVersion), keyHex: keyHex) == nil)
        let plain = manifest()
        check("manifest: without tool_minimums = none (older releases)", ToolMinimums.fromManifest(plain, signature: sign(plain), keyHex: keyHex)?.minimums.isEmpty == true)
        let packed = ToolMinimums.accept(manifest: signed, signature: signature, stored: nil, keyHex: keyHex)
        check("accept: stores a verified manifest and re-verifies on load", packed != nil && ToolMinimums.unpack(packed, keyHex: keyHex)?.minimums["ghostscript"]?.block == true)
        let older = manifest("3.5.0", minimums: [:])
        check("accept: an older manifest does not lower the minimums", ToolMinimums.accept(manifest: older, signature: sign(older), stored: packed, keyHex: keyHex) == nil)
        let newer = manifest("3.7.0", minimums: ["ghostscript": ["min": "10.5.0"]])
        check("accept: a newer manifest replaces", ToolMinimums.accept(manifest: newer, signature: sign(newer), stored: packed, keyHex: keyHex) != nil)
        check("accept: bad signature refused", ToolMinimums.accept(manifest: signed, signature: Data("AAAA".utf8), stored: nil, keyHex: keyHex) == nil)
        var tampered = (try? JSONSerialization.jsonObject(with: Data((packed ?? "{}").utf8))) as? [String: String] ?? [:]
        tampered["m"] = manifest(minimums: ["ghostscript": ["min": "1"]]).base64EncodedString()
        let tamperedText = String(decoding: (try? JSONSerialization.data(withJSONObject: tampered)) ?? Data(), as: UTF8.self)
        check("stored manifest edited by hand is discarded", ToolMinimums.unpack(tamperedText, keyHex: keyHex) == nil && ToolMinimums.unpack("nonsense", keyHex: keyHex) == nil
              && ToolMinimums.unpack(nil, keyHex: keyHex) == nil && ToolMinimums.unpack(String(repeating: "x", count: 300_000), keyHex: keyHex) == nil)
        check("built-in public key is a valid Ed25519 key", (try? Curve25519.Signing.PublicKey(rawRepresentation: Data(stride(from: 0, to: 64, by: 2).map {
            UInt8(ToolMinimums.publicKeyHex[ToolMinimums.publicKeyHex.index(ToolMinimums.publicKeyHex.startIndex, offsetBy: $0)...ToolMinimums.publicKeyHex.index(ToolMinimums.publicKeyHex.startIndex, offsetBy: $0 + 1)], radix: 16) ?? 0 }))) != nil)

        // Účinok v appke
        let before = ToolMinimums.active
        ToolMinimums.setActive(parsedMin)
        check("effect: blocking minimum raised only with block", ToolMinimums.blockingMinimum(toolName: "Ghostscript", builtin: PDFTools.ghostscriptMinimum) == [10, 4, 0]
              && ToolMinimums.blockingMinimum(toolName: "ffmpeg", builtin: [1]) == [1] && ToolMinimums.blockingMinimum(toolName: "rclone", builtin: [1, 65]) == [1, 65])
        check("effect: Helper Tools warn level uses the raised minimum", ToolMinimums.effective(toolName: "ffmpeg", builtin: nil).minimum == [7, 1]
              && ToolUpdates.isTooOld([7, 0], minimum: ToolMinimums.effective(toolName: "ffmpeg", builtin: nil).minimum))
        check("effect: use-time warning once per session", ToolMinimums.sessionWarning(toolName: "ffmpeg", installed: [7, 0], builtin: nil) != nil
              && ToolMinimums.sessionWarning(toolName: "ffmpeg", installed: [7, 0], builtin: nil) == nil
              && ToolMinimums.sessionWarning(toolName: "qpdf", installed: [1], builtin: nil) == nil)
        ToolMinimums.setActive([:])
        check("effect: without a manifest the built-in minimum stands", ToolMinimums.blockingMinimum(toolName: "Ghostscript", builtin: PDFTools.ghostscriptMinimum) == [10, 3, 1])
        ToolMinimums.setActive(before)
    }
}
#endif
