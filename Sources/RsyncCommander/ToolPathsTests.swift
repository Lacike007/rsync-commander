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
        check("neplatná: dôvod a čo sa používa", Dependencies.customLine(shown) == L("vlastná cesta neplatí: \(L("súbor nie je spustiteľný"))") + " – " + L("používa sa /usr/bin/ffmpeg"))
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
