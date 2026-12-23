#if canImport(AppKit)
import AppKit

/// Skúšky vlastných ciest k pomocným programom (`--toolpaths-selftest`): kontrola cesty, použitie v hľadaní programov a riadky
/// v Pomocných nástrojoch. Nič sa nezapisuje do nastavení appky (`overrideStored`).
extension ToolPaths {
    static func selfTest() -> Bool {
        var failed = 0
        func check(_ name: String, _ ok: Bool) {
            print(ok ? "ok   \(name)" : "FAIL \(name)")
            if !ok { failed += 1 }
        }
        let fm = FileManager.default
        let root = (NSTemporaryDirectory() as NSString).appendingPathComponent("rsc-toolpaths-\(getpid())")
        try? fm.removeItem(atPath: root)
        func make(_ folder: String, _ name: String, mode: Int = 0o755) -> String {
            let dir = root + "/" + folder
            try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
            let path = dir + "/" + name
            fm.createFile(atPath: path, contents: Data("#!/bin/sh\necho x\n".utf8), attributes: [.posixPermissions: mode])
            chmod(path, mode_t(mode))   // umask nesmie zmeniť práva
            return path
        }
        defer { try? fm.removeItem(atPath: root); overrideStored = nil }
        overrideStored = [:]

        let good = make("good", "ffmpeg")
        check("platná cesta", problem(tool: "ffmpeg", path: good) == nil)
        check("neznámy nástroj", problem(tool: "nonsense", path: good) != nil)
        check("relatívna cesta", problem(tool: "ffmpeg", path: "good/ffmpeg") == L("cesta musí byť úplná (absolútna)"))
        check("chýbajúci súbor", problem(tool: "ffmpeg", path: root + "/good/none") == L("súbor neexistuje"))
        check("priečinok", problem(tool: "ffmpeg", path: root + "/good") == L("nie je to obyčajný súbor (priečinok ani balík .app sa nedá použiť; vyberte program vo vnútri)"))
        let bundle = root + "/Some.app"
        try? fm.createDirectory(atPath: bundle + "/Contents/MacOS", withIntermediateDirectories: true)
        check("balík .app", problem(tool: "soffice", path: bundle) != nil)
        let plain = make("plain", "ffmpeg", mode: 0o644)
        check("nespustiteľný súbor", problem(tool: "ffmpeg", path: plain) == L("súbor nie je spustiteľný"))
        let wrong = make("wrong", "curl")
        check("zlé meno súboru", problem(tool: "ffmpeg", path: wrong) == L("názov súboru nezodpovedá programu"))
        let groupWritable = make("groupw", "ffmpeg", mode: 0o775)
        check("súbor zapisovateľný pre skupinu", problem(tool: "ffmpeg", path: groupWritable) != nil)
        let worldFolder = make("worldw", "ffmpeg")
        chmod(root + "/worldw", 0o777)
        check("priečinok zapisovateľný pre všetkých", problem(tool: "ffmpeg", path: worldFolder) != nil)
        let loose = root + "/loose"
        try? fm.createDirectory(atPath: loose, withIntermediateDirectories: true)
        try? fm.createSymbolicLink(atPath: loose + "/ffmpeg", withDestinationPath: good)
        chmod(loose, 0o777)
        check("odkaz vo voľnom priečinku", problem(tool: "ffmpeg", path: loose + "/ffmpeg") != nil)
        let tight = root + "/tight"
        try? fm.createDirectory(atPath: tight, withIntermediateDirectories: true)
        try? fm.createSymbolicLink(atPath: tight + "/ffmpeg", withDestinationPath: good)
        check("odkaz v bežnom priečinku na dobrý program", problem(tool: "ffmpeg", path: tight + "/ffmpeg") == nil)
        check("súbor cudzieho používateľa", problem(tool: "ffmpeg", path: good, uid: getuid() + 4321) != nil)

        // Odkazy na priečinky v ľubovoľnej hĺbke (M1): priečinok zapisovateľný pre všetkých s odkazom dovnútra dôveryhodného
        let trustedReal = make("trusted", "ffmpeg")
        let loosePrefix = root + "/P"
        try? fm.createDirectory(atPath: loosePrefix, withIntermediateDirectories: true)
        try? fm.createSymbolicLink(atPath: loosePrefix + "/bin", withDestinationPath: root + "/trusted")
        chmod(loosePrefix, 0o777)
        let viaDirLink = trustProblem(loosePrefix + "/bin/ffmpeg")
        check("odkaz na priečinok vo voľnom priečinku sa odmietne a pomenuje ho", viaDirLink != nil && viaDirLink!.contains(loosePrefix)
              && problem(tool: "ffmpeg", path: loosePrefix + "/bin/ffmpeg") != nil)
        try? fm.createDirectory(atPath: root + "/N1", withIntermediateDirectories: true)
        try? fm.createDirectory(atPath: root + "/N2", withIntermediateDirectories: true)
        try? fm.createSymbolicLink(atPath: root + "/N1/a", withDestinationPath: root + "/N2")
        try? fm.createSymbolicLink(atPath: root + "/N2/b", withDestinationPath: root + "/trusted")
        check("vnorené odkazy v bežných priečinkoch prejdú", trustProblem(root + "/N1/a/b/ffmpeg") == nil)
        chmod(root + "/N2", 0o777)
        check("vnorený odkaz vo voľnom priečinku sa odmietne", trustProblem(root + "/N1/a/b/ffmpeg") != nil)
        chmod(root + "/N2", 0o755)
        try? fm.createDirectory(atPath: root + "/L", withIntermediateDirectories: true)
        try? fm.createSymbolicLink(atPath: root + "/L/one", withDestinationPath: root + "/L/two")
        try? fm.createSymbolicLink(atPath: root + "/L/two", withDestinationPath: root + "/L/one")
        check("slučka odkazov sa odmietne (bez zacyklenia)", trustProblem(root + "/L/one/ffmpeg") != nil)
        _ = trustedReal
        let tmpFolder = "/tmp/rsc-toolpaths-\(getpid())"
        try? fm.createDirectory(atPath: tmpFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
        fm.createFile(atPath: tmpFolder + "/ffmpeg", contents: Data("#!/bin/sh\n".utf8), attributes: [.posixPermissions: 0o755])
        check("macOS /tmp → /private/tmp a /var → /private/var prejdú", trustProblem(tmpFolder + "/ffmpeg") == nil && trustProblem(good) == nil)
        try? fm.removeItem(atPath: tmpFolder)
        if fm.fileExists(atPath: "/opt/homebrew/bin/ffmpeg") {
            check("Homebrew odkaz ../Cellar/… prejde", trustProblem("/opt/homebrew/bin/ffmpeg") == nil)
        }
        check("systémový program cez odkaz priečinka (/etc/../bin/ls)", trustProblem("/bin/ls") == nil)
        // Dôvody pomenujú prvok; znaky, dĺžka, disk bez vlastníkov, whisper
        check("dôvod pomenuje súbor", problem(tool: "ffmpeg", path: groupWritable)?.contains(groupWritable) == true)
        check("dôvod pomenuje priečinok", problem(tool: "ffmpeg", path: worldFolder)?.contains(root + "/worldw") == true)
        check("riadiaci znak v ceste", problem(tool: "ffmpeg", path: good + "\n") == L("cesta obsahuje nepovolené znaky")
              && problem(tool: "ffmpeg", path: good + "\u{2028}") == L("cesta obsahuje nepovolené znaky"))
        check("príliš dlhá cesta", problem(tool: "ffmpeg", path: "/" + String(repeating: "a", count: 5000)) == L("cesta je príliš dlhá"))
        check("príliš veľké a pokazené nastavenie = žiadne cesty", parseRaw(String(repeating: "[", count: 60000)).isEmpty
              && parseRaw(String(repeating: "a", count: 70000)).isEmpty)
        check("pokazené nastavenie sa ignoruje", parseRaw("nie je json").isEmpty && parseRaw("[1,2]").isEmpty && parseRaw("{\"nonsense\": \"/x\"}").isEmpty)
        noOwnerDetector = { _ in true }
        check("disk bez vlastníkov súborov", problem(tool: "ffmpeg", path: good) == noOwnerReason())
        noOwnerDetector = { defaultNoOwner($0) }
        check("whisper-cli neprijme meno whisper", names["whisper-cli"]?.contains("whisper") == false
              && problem(tool: "whisper-cli", path: make("wh", "whisper")) == L("názov súboru nezodpovedá programu") && problem(tool: "whisper-cli", path: make("wh", "whisper-cli")) == nil)
        let pw = "root:x:0:0:r:/root:/bin/sh\nanna:x:1000:1000:A:/home/anna:/bin/sh\nbob:x:1001:1001:B:/home/bob:/bin/sh\n"
        let gr = "root:x:0:\nanna:x:1000:\nbob:x:1001:\n"
        check("súkromná skupina: pozitívny dôkaz z lokálnych súborov", privateGroup(1000, 1000, passwd: pw, group: gr, mac: false))
        check("skupina s ďalším členom nie je súkromná", !privateGroup(1000, 1000, passwd: pw, group: "anna:x:1000:bob\n", mac: false))
        check("iný používateľ s touto primárnou skupinou", !privateGroup(1000, 1000, passwd: pw + "carol:x:1002:1000::/h:/bin/sh\n", group: gr, mac: false))
        check("skupina s iným menom nie je súkromná", !privateGroup(1000, 1000, passwd: pw, group: "users:x:1000:\n", mac: false))
        check("účet mimo lokálnych súborov (adresárová služba) nie je súkromný", !privateGroup(1000, 1000, passwd: "root:x:0:0:r:/root:/bin/sh\n", group: gr, mac: false))
        check("skupina mimo lokálnych súborov nie je súkromná", !privateGroup(1000, 1000, passwd: pw, group: "root:x:0:\n", mac: false))
        check("macOS: súkromné skupiny neexistujú", !privateGroup(1000, 1000, passwd: pw, group: gr, mac: true))
        check("cudzie uid nie je súkromná skupina", !privateGroup(getgid(), getuid() + 4321))

        // Diferenciálna tabuľka: rovnaké prípady a verdikty ako _VERDICTS v linux/toolupdates_selftest.py; zmena pravidla sa robí v oboch naraz.
        let verdicts: [(String, String)] = [
            ("/usr/bin/ffmpeg", "ok"),
            ("/opt/my folder/ffmpeg", "ok"),
            ("/a/\u{301}b/c", "ok"),
            ("/a\u{200D}b", "ok"),
            ("/a\u{200C}b", "ok"),
            ("/a\u{AD}b", "ok"),
            ("/a\u{FE0F}b", "ok"),
            ("/a\u{627}\u{200C}\u{628}", "ok"),
            ("/a\u{A0}b", "ok"),
            ("/a\u{A1}b", "ok"),
            ("/a\u{2065}b", "ok"),
            ("/a\u{206A}b", "ok"),
            ("/a\u{202F}b", "ok"),
            ("/a\u{1F600}b", "ok"),
            ("/a\u{202E}b", "chars"),
            ("/a\u{202A}b", "chars"),
            ("/a\u{202B}b", "chars"),
            ("/a\u{202C}b", "chars"),
            ("/a\u{202D}b", "chars"),
            ("/a\u{200E}b", "chars"),
            ("/a\u{200F}b", "chars"),
            ("/a\u{61C}b", "chars"),
            ("/a\u{2066}b", "chars"),
            ("/a\u{2069}b", "chars"),
            ("/a\u{2028}b", "chars"),
            ("/a\u{2029}b", "chars"),
            ("/a\u{A}b", "chars"),
            ("/a\u{0}b", "chars"),
            ("/a\u{1F}b", "chars"),
            ("/a\u{7F}b", "chars"),
            ("/a\u{85}b", "chars"),
            ("/a\u{9F}b", "chars"),
            ("/a\u{9}b", "chars"),
            ("/" + String(repeating: "a", count: 4095), "ok"),
            ("/" + String(repeating: "a", count: 4096), "long"),
            ("/" + String(repeating: "\u{E9}", count: 2047), "ok"),
            ("/" + String(repeating: "\u{E9}", count: 2048), "long"),
            ("/" + String(repeating: "\u{1F600}", count: 1023), "ok"),
            ("/" + String(repeating: "\u{1F600}", count: 1024), "long"),
            ("/" + String(repeating: "a", count: 5000) + "\n", "long"),
        ]
        let wrongVerdicts = verdicts.filter { pathVerdict($0.0) != $0.1 }.map { String($0.0.prefix(20)) }
        check("znaky a dĺžka cesty: diferenciálna tabuľka \(verdicts.count) prípadov \(wrongVerdicts)", wrongVerdicts.isEmpty)
        // Cesta s kombinujúcim znakom na začiatku názvu: komponenty sa delia po bajtoch, každý prejde lstat
        try? fm.createDirectory(atPath: root + "/cm/\u{301}y", withIntermediateDirectories: true)
        fm.createFile(atPath: root + "/cm/\u{301}y/ffmpeg", contents: Data("#!/bin/sh\n".utf8), attributes: [.posixPermissions: 0o755])
        check("názov s kombinujúcim znakom na začiatku sa prejde po komponentoch", trustProblem(root + "/cm/\u{301}y/ffmpeg") == nil)
        try? fm.createDirectory(atPath: root + "/cl", withIntermediateDirectories: true)
        try? fm.createSymbolicLink(atPath: root + "/cl/\u{301}y", withDestinationPath: root + "/trusted")
        chmod(root + "/cl", 0o777)
        check("odkaz s kombinujúcim znakom vo voľnom priečinku sa odmietne", trustProblem(root + "/cl/\u{301}y/ffmpeg") != nil)
        check("absolútna cesta s kombinujúcim znakom za „/“", isAbsolute("/\u{301}x") && !isAbsolute("x/") && !isAbsolute(""))
        check("passwd/group: CRLF a medzery okolo členov", privateGroup(1000, 1000, passwd: "anna:x:1000:1000:A:/h:/bin/sh\r\n", group: "anna:x:1000: anna \r\n", mac: false))
        check("passwd: +1000 nie je uid", !privateGroup(1000, 1000, passwd: "anna:x:+1000:1000:A:/h:/bin/sh\n", group: "anna:x:1000:\n", mac: false))
        check("passwd: ne-ASCII číslice nie sú gid", !privateGroup(1000, 1000, passwd: "anna:x:1000:\u{661}\u{660}\u{660}\u{660}:A:/h:/bin/sh\n", group: "anna:x:1000:\n", mac: false))
        check("passwd: viac než 10 číslic nie je gid", !privateGroup(1000, 1000, passwd: "anna:x:1000:12345678901:A:/h:/bin/sh\n", group: "anna:x:1000:\n", mac: false))
        check("group: celošírkové číslice nie sú gid", !privateGroup(1000, 1000, passwd: "anna:x:1000:1000:A:/h:/bin/sh\n", group: "anna:x:\u{FF11}\u{FF10}\u{FF10}\u{FF10}:\n", mac: false))
        let virtual = ["virtiofs", "vboxsf", "fuse.vmhgfs-fuse", "prl_fs", "fuse.gvfsd-fuse", "fuse.rclone", "davfs", "fuse.davfs2", "ceph", "glusterfs", "lustre", "afs", "cifs", "exfat"]
        check("zoznam súborových systémov bez vlastníkov", virtual.allSatisfy { noOwnerFS.contains($0) } && !noOwnerFS.contains("apfs") && !noOwnerFS.contains("ext4"))
        #if os(macOS)
        check("koreňový disk macOS je miestny a má vlastníkov", !defaultNoOwner("/"))
        #endif
        // Odkaz ležiaci na disku bez vlastníkov (alebo sieťovom) sa odmietne, aj keď cieľ je na miestnom disku
        try? fm.createDirectory(atPath: root + "/netlink", withIntermediateDirectories: true)
        try? fm.createSymbolicLink(atPath: root + "/netlink/ffmpeg", withDestinationPath: good)
        noOwnerDetector = { $0.hasSuffix("/netlink") }
        check("odkaz na disku bez vlastníkov sa odmietne", trustProblem(root + "/netlink/ffmpeg") == noOwnerReason()
              && problem(tool: "ffmpeg", path: root + "/netlink/ffmpeg") == noOwnerReason() && trustProblem(good) == nil)
        try? fm.createSymbolicLink(atPath: root + "/tight/chain", withDestinationPath: root + "/netlink/ffmpeg")
        check("odkaz uprostred reťaze na disku bez vlastníkov sa odmietne", trustProblem(root + "/tight/chain") == noOwnerReason())
        noOwnerDetector = { $0.hasSuffix("/ffmpeg") }
        check("obyčajný súbor na disku bez vlastníkov sa odmietne aj pri automatickom hľadaní", trustProblem(good) == noOwnerReason() && !trusted(good))
        noOwnerDetector = { defaultNoOwner($0) }
        check("ten istý súbor na bežnom disku prejde", trusted(good))

        // ACL: pravidlo nad záznamami
        func entry(_ rights: UInt64, allow: Bool = true, inherit: Bool = false, user: Bool? = false, id: UInt32 = 12) -> ACLEntry {
            ACLEntry(allow: allow, inheritOnly: inherit, rights: rights, user: user, id: id)
        }
        let me = getuid()
        check("ACL: povolenie zápisu pre everyone", [1 << 2, 1 << 4, 1 << 5, 1 << 6, 1 << 12, 1 << 13].allSatisfy { aclAllowsOthers([entry($0)], me, adminOK: true) })
        check("ACL: čítanie, zápis atribútov, zamietnutie a len-dedenie nevadia",
              !aclAllowsOthers([entry(1 << 1 | 1 << 3 | 1 << 7 | 1 << 8 | 1 << 9 | 1 << 10 | 1 << 11), entry(aclDangerous, allow: false), entry(aclDangerous, inherit: true)], me, adminOK: false))
        check("ACL: ja a root smú", !aclAllowsOthers([entry(aclDangerous, user: true, id: me), entry(aclDangerous, user: true, id: 0)], me, adminOK: false))
        check("ACL: admin len tam, kde sa mu už verí", !aclAllowsOthers([entry(aclDangerous, id: adminGid)], me, adminOK: true)
              && aclAllowsOthers([entry(aclDangerous, id: adminGid)], me, adminOK: false) && aclAllowsOthers([entry(aclDangerous, user: true, id: adminGid)], me, adminOK: true))
        check("ACL: nezistiteľný vlastník záznamu je nedôveryhodný", aclAllowsOthers([entry(aclDangerous, user: nil, id: 0)], me, adminOK: true))
        aclReader = { _, _ in nil }
        check("ACL sa nedá prečítať = odmietne", trustProblem(good) != nil)
        aclReader = { defaultACL($0, follow: $1) }
        #if os(macOS)
        // Skutočné ACL na dočasných súboroch
        func acl(_ arguments: [String]) -> Bool {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/chmod")
            process.arguments = arguments
            guard (try? process.run()) != nil else { return false }
            process.waitUntilExit()
            return process.terminationStatus == 0
        }
        let aclFile = make("acl/bin", "ffmpeg"), aclDir = root + "/acl/bin"
        check("ACL: súbor bez ACL prejde", trustProblem(aclFile) == nil)
        for (what, target, rule) in [("súbore", aclFile, "everyone allow write"), ("súbore (append)", aclFile, "everyone allow append"),
                                     ("súbore (chown)", aclFile, "everyone allow chown"), ("súbore (skupina admin)", aclFile, "group:admin allow write"),
                                     ("priečinku (add_file)", aclDir, "everyone allow add_file"), ("priečinku (delete_child)", aclDir, "everyone allow delete_child"),
                                     ("priečinku (writesecurity)", aclDir, "group:staff allow writesecurity"), ("vzdialenejšom priečinku", root + "/acl", "everyone allow add_subdirectory")] {
            let added = acl(["+a", rule, target])
            check("ACL na \(what) sa odmietne", added && trustProblem(aclFile) != nil && problem(tool: "ffmpeg", path: aclFile) != nil)
            _ = acl(["-N", target])
        }
        for (what, target, rule) in [("zamietnutie", aclDir, "everyone deny delete"), ("čítanie", aclFile, "everyone allow read"),
                                     ("len na dedenie", aclDir, "everyone allow add_file,only_inherit,file_inherit"),
                                     ("admin na mojom priečinku", aclDir, "group:admin allow add_file"), ("ja", aclFile, "user:\(NSUserName()) allow write")] {
            let added = acl(["+a", rule, target])
            check("ACL \(what) prejde", added && trustProblem(aclFile) == nil)
            _ = acl(["-N", target])
        }
        try? fm.createSymbolicLink(atPath: root + "/tight/acl", withDestinationPath: aclFile)
        let linkACL = acl(["-h", "+a", "everyone allow delete", root + "/tight/acl"])
        check("ACL na samotnom odkaze sa odmietne", linkACL && trustProblem(root + "/tight/acl") != nil)
        check("bežné „everyone deny delete“ na domovskom priečinku nevadí", defaultACL(NSHomeDirectory(), follow: true).map { !aclAllowsOthers($0, me, adminOK: false) } == true)
        #endif
        // Použitie v hľadaní programov
        overrideStored = [:]
        check("bez nastavenia nič nevracia", custom("ffmpeg") == nil && customForName("ffmpeg") == nil && Whisper.tool("ffmpeg") != good)
        overrideStored = ["ffmpeg": good]
        check("platná cesta sa použije (custom, podľa mena, Whisper.tool)", custom("ffmpeg") == good && customForName("ffmpeg") == good && Whisper.tool("ffmpeg") == good)
        check("iný nástroj sa nemení", custom("qpdf") == nil)
        overrideStored = ["ffmpeg": plain]
        check("neplatná cesta sa nepoužije, dôvod sa vráti", custom("ffmpeg") == nil && status("ffmpeg").reason == L("súbor nie je spustiteľný") && Whisper.tool("ffmpeg") != plain)
        let ffprobe = make("good", "ffprobe")
        overrideStored = ["ffmpeg": good]
        check("spoločník ffprobe vedľa ffmpeg", custom("ffprobe") == ffprobe && Whisper.tool("ffprobe") == ffprobe)
        let mkvmerge = make("mkv", "mkvmerge"), mkvextract = make("mkv", "mkvextract")
        overrideStored = ["mkvmerge": mkvmerge]
        check("MKV: mkvmerge aj mkvextract z jedného priečinka", MKV.tool("mkvmerge") == mkvmerge && MKV.tool("mkvextract") == mkvextract)
        let seven = make("seven", "7zz"), soffice = make("office", "soffice"), git = make("gitdir", "git"), ollama = make("olla", "ollama")
        overrideStored = ["7z": seven, "soffice": soffice, "git": git, "ollama": ollama]
        check("7-Zip, LibreOffice, git, Ollama z vlastnej cesty",
              Archives.sevenZipPath == seven && (ProcessInfo.processInfo.environment["RSYNCCOMMANDER_SOFFICE"] != nil || QuickActions.officeTool() == soffice)
              && GitInfo.findGit() == git && Dependencies.firstExecutable(["ollama"]) == ollama)
        let qpdf = make("pdf", "qpdf"), gs = make("pdf", "gs")
        overrideStored = ["qpdf": qpdf, "gs": gs]
        let env = ProcessInfo.processInfo.environment
        check("qpdf a Ghostscript z vlastnej cesty", (env["RSYNCCOMMANDER_QPDF"] != nil || PDFTools.qpdf() == qpdf) && (env["RSYNCCOMMANDER_GS"] != nil || PDFTools.ghostscript() == gs))

        // Zmena nastavenia: neplatná sa neuloží, platná áno, vrátenie predvoleného
        overrideStored = [:]
        check("neplatná cesta sa neuloží", Dependencies.applyPath(toolID: "ffmpeg", path: plain) != nil && stored().isEmpty)
        check("relatívna cesta sa neuloží", Dependencies.applyPath(toolID: "ffmpeg", path: "ffmpeg") != nil && stored().isEmpty)
        check("platná cesta sa uloží", Dependencies.applyPath(toolID: "ffmpeg", path: good) == nil && stored()["ffmpeg"] == good)
        check("ostatné cesty ostanú", Dependencies.applyPath(toolID: "qpdf", path: qpdf) == nil && stored()["ffmpeg"] == good && stored()["qpdf"] == qpdf)
        check("vrátenie predvoleného", Dependencies.applyPath(toolID: "ffmpeg", path: nil) == nil && stored() == ["qpdf": qpdf])

        // Riadky v Pomocných nástrojoch
        let row = Dependencies.Tool(name: "ffmpeg", purpose: "", found: "/usr/bin/ffmpeg", warning: nil, hint: "")
        overrideStored = [:]
        var shown = Dependencies.annotate([row])[0]
        check("riadok bez vlastnej cesty: id nástroja, žiadny riadok", shown.toolID == "ffmpeg" && Dependencies.customLine(shown) == nil)
        overrideStored = ["ffmpeg": good]
        shown = Dependencies.annotate([Dependencies.Tool(name: "ffmpeg", purpose: "", found: good, warning: nil, hint: "")])[0]
        check("riadok s vlastnou cestou", Dependencies.customLine(shown) == L("vlastná cesta: \(good)"))
        overrideStored = ["ffmpeg": plain]
        shown = Dependencies.annotate([row])[0]
        check("neplatná: dôvod a čo sa používa", Dependencies.customLine(shown) == L("vlastná cesta neplatí: \(L("súbor nie je spustiteľný"))") + " – " + L("používa sa \("/usr/bin/ffmpeg")"))
        shown = Dependencies.annotate([Dependencies.Tool(name: "ffmpeg", purpose: "", found: nil, warning: nil, hint: "")])[0]
        check("neplatná a nič nenájdené", Dependencies.customLine(shown)?.hasSuffix(L("nenašlo sa")) == true)
        check("riadky bez vlastnej cesty: rsync, ssh, Homebrew", Dependencies.annotate(["rsync", "ssh", "Homebrew"].map {
            Dependencies.Tool(name: $0, purpose: "", found: nil, warning: nil, hint: "") }).allSatisfy { $0.toolID == nil })
        check("tabuľka riadkov má len známe id", Dependencies.rowToolIDs.values.allSatisfy { names[$0] != nil })

        print(failed == 0 ? "Všetko prešlo." : "Zlyhalo: \(failed)")
        return failed == 0
    }
}
#endif
