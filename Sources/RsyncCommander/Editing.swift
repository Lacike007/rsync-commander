// Len macOS: tento súbor potrebuje AppKit. Na Linuxe sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import AppKit

/// Výber textového editora pre „Upraviť“ (F4).
enum Editors {
    private static let key = "editorPath"
    private static let known = ["Nextpad++", "CotEditor", "BBEdit", "Sublime Text", "Visual Studio Code", "Zed",
                                "TextMate", "Nova"]

    /// Nainštalované známe editory a nakoniec vždy TextEdit.
    static var installed: [URL] {
        let folders = ["/Applications", NSHomeDirectory() + "/Applications", "/System/Applications"]
        var found: [URL] = []
        for name in known + ["TextEdit"] {
            for folder in folders {
                let url = URL(fileURLWithPath: "\(folder)/\(name).app")
                if FileManager.default.fileExists(atPath: url.path) {
                    found.append(url)
                    break
                }
            }
        }
        return found
    }

    /// Zvolený editor; ak nie je zvolený alebo zmizol, prvý nájdený.
    static var current: URL? {
        get {
            if let path = UserDefaults.standard.string(forKey: key), FileManager.default.fileExists(atPath: path) {
                return URL(fileURLWithPath: path)
            }
            return installed.first
        }
        set { UserDefaults.standard.set(newValue?.path, forKey: key) }
    }

    static func name(_ url: URL) -> String {
        url.deletingPathExtension().lastPathComponent
    }

    static func open(_ files: [URL]) {
        // Stiahnutý súbor sa nikdy nepodáva predvolenému programu (mohol by ho spustiť): bez editora TextEdit.
        let editor = current ?? URL(fileURLWithPath: "/System/Applications/TextEdit.app")
        NSWorkspace.shared.open(files, withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
    }
}

/// Úprava súborov na serveri: súbor sa stiahne do priečinka appky, otvorí v editore a po každom uložení sa nahrá
/// späť. Sledovanie trvá, kým appka beží. Kópia so zmenami, ktoré sa na server nedostali, sa nezmaže: appka ju pri
/// ďalšom spustení ukáže.
final class RemoteEditor {
    static let shared = RemoteEditor()

    /// Stav súboru: čas zmeny a veľkosť.
    struct FileState: Codable, Equatable {
        var time: Double
        var size: Int

        /// Ten istý súbor na serveri (servery a FAT zaokrúhľujú čas).
        func sameAsServer(_ other: FileState) -> Bool { size == other.size && abs(time - other.time) < 2 }
    }

    /// Zápis vedľa priečinka s kópiou (`<priečinok>.json`).
    struct Manifest: Codable, Equatable {
        var remote: String
        /// Aký súbor má byť na serveri (stiahnutý alebo naposledy nahraný).
        var server: FileState
        /// Stav kópie, ktorý je už bezpečne inde; iný stav = neodoslané zmeny.
        var kept: FileState
    }

    struct Unsent {
        var remote: RemoteLocation
        var local: URL
        var manifest: Manifest
    }

    /// Čo je teraz na serveri.
    enum Server: Equatable { case file(FileState), missing, failed(String) }
    enum UnsentChoice { case send, save, discard, later }
    enum ChangedChoice { case overwrite, save, keep }

    private final class Session {
        let remote: RemoteLocation
        let local: URL
        /// Naposledy videný stav (zmena = nové uloženie v editore).
        var seen: FileState
        var server: FileState
        var kept: FileState
        var uploading = false

        init(remote: RemoteLocation, local: URL, seen: FileState, server: FileState, kept: FileState) {
            self.remote = remote
            self.local = local
            self.seen = seen
            self.server = server
            self.kept = kept
        }
    }

    /// Krátke správy pre stavový riadok okna.
    var onStatus: ((String) -> Void)?
    /// Chyba, ktorú treba ukázať používateľovi (nadpis, text).
    var onFailure: ((String, String) -> Void)?

    // Server a otázky; test ich nahradí.
    var probe: (RemoteLocation, @escaping (Server) -> Void) -> Void = RemoteEditor.askServer
    var send: (URL, RemoteLocation, @escaping (Int32, String) -> Void) -> Void = RemoteEditor.sendFile
    var askUnsent: (Unsent, @escaping (UnsentChoice) -> Void) -> Void = RemoteEditor.unsentAlert
    var askChanged: (String, Bool, @escaping (ChangedChoice) -> Void) -> Void = RemoteEditor.changedAlert
    var chooseDestination: (String) -> URL? = RemoteEditor.savePanel

    private var sessions: [Session] = []
    /// Sledovanie priečinka s kópiami (FSEvents): appka sa zobudí len vtedy, keď editor niečo uloží.
    private var stream: FSEventStreamRef?
    /// Náhradný časovač, keby sa FSEvents nedali zapnúť.
    private var timer: Timer?
    private let root: URL

    /// Nie v Caches: tie smie systém vyprázdniť a môžu tu ležať jediné kópie zmien.
    init(root: URL? = nil) {
        self.root = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("RsyncCommander/edit", isDirectory: true)
        // Zvyšky z minulého behu bez neodoslaných zmien už nikto nepotrebuje.
        cleanUp()
    }

    deinit {
        timer?.invalidate()
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }

    /// Pri ukončení appky zmaže stiahnuté kópie, ktorých obsah na serveri je.
    func cleanUpOnQuit() { cleanUp() }

    private func manifestURL(_ folder: URL) -> URL { folder.appendingPathExtension("json") }

    /// Vráti text chyby, keď sa zápis nepodaril.
    @discardableResult
    private func save(_ session: Session) -> String? {
        let manifest = Manifest(remote: session.remote.full, server: session.server, kept: session.kept)
        do {
            try JSONEncoder().encode(manifest).write(to: manifestURL(session.local.deletingLastPathComponent()), options: .atomic)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private func drop(_ folder: URL) {
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.removeItem(at: manifestURL(folder))
        sessions.removeAll { $0.local.deletingLastPathComponent().lastPathComponent == folder.lastPathComponent }
    }

    /// Priečinok s kópiou → neodoslaná zmena v ňom; nil = nič, o čo by sa dalo prísť.
    /// `keep`: zápis sa nedá prečítať, ale v priečinku niečo je – radšej nechať.
    private func inspect(_ folder: URL) -> (unsent: Unsent?, keep: Bool) {
        let data = try? Data(contentsOf: manifestURL(folder))
        // Bez zápisu: sťahovanie sa nedokončilo.
        guard let data else { return (nil, false) }
        guard let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
              let remote = RemoteLocation(manifest.remote) else { return (nil, true) }
        let local = folder.appendingPathComponent(remote.lastComponent)
        guard let state = Self.state(of: local), state != manifest.kept else { return (nil, false) }
        return (Unsent(remote: remote, local: local, manifest: manifest), true)
    }

    private func folders() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []).sorted()
            .filter { UUID(uuidString: $0) != nil }.map { root.appendingPathComponent($0, isDirectory: true) }
    }

    private func cleanUp() {
        for folder in folders() where !inspect(folder).keep { drop(folder) }
    }

    /// Neodoslané zmeny, s ktorými sa práve nepracuje.
    func unsent() -> [Unsent] {
        let open = Set(sessions.map { $0.local.deletingLastPathComponent().lastPathComponent })
        return folders().filter { !open.contains($0.lastPathComponent) }.compactMap { inspect($0).unsent }
    }

    /// Po štarte appky: na každú neodoslanú zmenu sa spýta.
    func offerUnsent() {
        unsent().forEach(offer)
    }

    private func offer(_ item: Unsent) {
        askUnsent(item) { [weak self] choice in
            guard let self, let state = Self.state(of: item.local) else { return }
            let folder = item.local.deletingLastPathComponent()
            switch choice {
            case .later: break
            case .discard: self.drop(folder)
            case .save:
                if self.saveElsewhere(item.local) { self.drop(folder) }
            case .send:
                guard !self.sessions.contains(where: { $0.local.deletingLastPathComponent().lastPathComponent == folder.lastPathComponent }) else { return }
                let session = Session(remote: item.remote, local: item.local, seen: state,
                                      server: item.manifest.server, kept: item.manifest.kept)
                self.sessions.append(session)
                self.startWatching()
                self.upload(session)
            }
        }
    }

    private func saveElsewhere(_ local: URL) -> Bool {
        guard let target = chooseDestination(local.lastPathComponent) else { return false }
        do {
            try Data(contentsOf: local).write(to: target, options: .atomic)
            return true
        } catch {
            report(L("Súbor sa nepodarilo uložiť"), error.localizedDescription)
            return false
        }
    }

    private func report(_ title: String, _ text: String) {
        if let onFailure { return onFailure(title, text) }
        ModalQueue.run {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = text
            alert.runModal()
        }
    }

    static func state(of url: URL) -> FileState? {
        // Len obyčajný súbor (attributesOfItem odkaz nenasleduje): odkaz zo servera by editor zaviedol
        // k inému súboru na tomto Macu.
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              let date = attributes[.modificationDate] as? Date else { return nil }
        return FileState(time: date.timeIntervalSince1970, size: (attributes[.size] as? NSNumber)?.intValue ?? 0)
    }

    func edit(_ fullPath: String) {
        guard let remote = RemoteLocation(fullPath) else { return }
        if let problem = RsyncCommand.remoteProblem(in: [remote.full]) {
            report(L("Súbor sa nepodarilo stiahnuť"), problem.message)
            return
        }
        if let existing = sessions.first(where: { $0.remote.full == remote.full }) {
            Editors.open([existing.local])
            return
        }
        // Staršia neodoslaná zmena toho istého súboru má prednosť pred novým stiahnutím.
        if let old = unsent().first(where: { $0.remote.full == remote.full }) { return offer(old) }
        let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            report(L("Súbor sa nepodarilo stiahnuť"), error.localizedDescription)
            return
        }
        let name = remote.lastComponent
        onStatus?(L("Sťahujem \(name) zo servera…"))
        RsyncRunner.run(["-t", "-e", SSH.remoteShell(for: remote.host)], paths: [remote.full, folder.path + "/"],
                        remote: remote) { [weak self] status, output in
            guard let self else { return }
            let local = folder.appendingPathComponent(name)
            guard status == 0, let state = Self.state(of: local) else {
                let special = status == 0 && (try? FileManager.default.attributesOfItem(atPath: local.path)) != nil
                try? FileManager.default.removeItem(at: folder)
                self.report(L("Súbor sa nepodarilo stiahnuť"), special ? L("Na serveri je to odkaz alebo zvláštny súbor, nie obyčajný súbor.")
                                    : output.isEmpty ? "rsync \(status)" : output)
                return
            }
            if let problem = self.adopt(remote, local, state) {
                self.report(L("Súbor sa nepodarilo stiahnuť"), problem)
                return
            }
            Editors.open([local])
            self.onStatus?(L("\(name): otvorené v editore. Po každom uložení sa nahrá späť na server."))
        }
    }

    /// Práve stiahnutá kópia: zapíše sa a sleduje. Keď sa zápis nepodarí, nedotknutá kópia sa zmaže a vráti sa chyba:
    /// bez zápisu by sa neskoršia neodoslaná zmena brala ako nedokončené sťahovanie a zmazala.
    @discardableResult
    func adopt(_ remote: RemoteLocation, _ local: URL, _ state: FileState) -> String? {
        let session = Session(remote: remote, local: local, seen: state, server: state, kept: state)
        if let problem = save(session) {
            drop(local.deletingLastPathComponent())
            return problem
        }
        sessions.append(session)
        startWatching()
        return nil
    }

    private func startWatching() {
        guard stream == nil, timer == nil else { return }
        // Sleduje sa celý priečinok s kópiami po jednotlivých súboroch, nie jeden otvorený súbor: editory často
        // ukladajú tak, že súbor nahradia novým. Pri každej udalosti sa porovná čas a veľkosť všetkých kópií (check).
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            // RemoteEditor.shared žije počas celého behu appky, preto stačí nezadržaný odkaz.
            Unmanaged<RemoteEditor>.fromOpaque(info).takeUnretainedValue().check()
        }
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer)
        if let stream = FSEventStreamCreate(nil, callback, &context, [root.path] as CFArray,
                                            FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.3, flags) {
            FSEventStreamSetDispatchQueue(stream, .main)
            if FSEventStreamStart(stream) {
                self.stream = stream
                return
            }
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in self?.check() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Nahrá kópie, ktoré editor od posledného pozretia uložil.
    func check() {
        for session in sessions where !session.uploading {
            guard let state = Self.state(of: session.local), state != session.seen else { continue }
            session.seen = state
            upload(session)
        }
    }

    /// Najprv sa overí, že na serveri je stále súbor, ktorý sa stiahol (alebo naposledy nahral).
    private func upload(_ session: Session) {
        session.uploading = true
        let name = session.remote.lastComponent
        onStatus?(L("Nahrávam \(name) na server…"))
        probe(session.remote) { [weak self] found in
            guard let self else { return }
            switch found {
            case .failed(let problem): self.failed(session, problem)
            case .file(let state) where state.sameAsServer(session.server): self.transfer(session)
            default:
                self.askChanged(session.remote.full, found == .missing) { [weak self] choice in
                    guard let self else { return }
                    switch choice {
                    case .overwrite: return self.transfer(session)
                    case .save:
                        if let state = Self.state(of: session.local), self.saveElsewhere(session.local) {
                            session.kept = state
                            self.save(session)
                        }
                    case .keep: break
                    }
                    session.uploading = false
                    self.onStatus?(L("\(name) sa na server nenahral"))
                    self.check()
                }
            }
        }
    }

    private func transfer(_ session: Session) {
        let name = session.remote.lastComponent
        let sent = Self.state(of: session.local)
        send(session.local, session.remote) { [weak self] status, output in
            guard let self else { return }
            guard status == 0, let sent else {
                return self.failed(session, output.isEmpty ? "rsync \(status)" : output)
            }
            session.uploading = false
            session.server = sent
            session.kept = sent
            self.save(session)
            let time = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
            self.onStatus?(L("✓ \(name) nahrané na server (\(time))"))
            // Uloženie počas nahrávania sa preskočilo a ďalšia udalosť už nemusí prísť: hneď sa porovná znova.
            self.check()
        }
    }

    private func failed(_ session: Session, _ problem: String) {
        session.uploading = false
        let name = session.remote.lastComponent
        onStatus?(L("✗ \(name) sa nepodarilo nahrať na server"))
        report(L("Zmeny sa nepodarilo nahrať na server"),
               L("\(session.remote.full)\n\n\(problem)\n\nSúbor ostáva otvorený v editore – po ďalšom uložení sa nahrávanie skúsi znova.")
                   + " " + L("Neodoslané zmeny ostanú uložené aj po ukončení appky a pri ďalšom spustení sa na ne spýta."))
        check()
    }

    // MARK: - Server a otázky

    private static func askServer(_ remote: RemoteLocation, completion: @escaping (Server) -> Void) {
        RemoteLister.list(argument: remote.full, host: remote.host, showHidden: true, fullPath: { $0 }) { entries, failure in
            if let entry = entries?.first(where: { $0.name == remote.lastComponent }) {
                // Súbor s nečitateľným dátumom na serveri je: neznámy čas sa s ničím nezhoduje, takže sa appka opýta.
                completion(.file(FileState(time: entry.modified?.timeIntervalSince1970 ?? -1, size: Int(entry.size ?? 0))))
            } else if entries != nil || failure?.contains("No such file or directory") == true {
                completion(.missing)
            } else {
                completion(.failed(failure ?? ""))
            }
        }
    }

    private static func sendFile(_ local: URL, _ remote: RemoteLocation, completion: @escaping (Int32, String) -> Void) {
        // --ignore-times: nahrať vždy. Bez toho by rsync preskočil súbor, ktorý má po úprave
        // rovnakú veľkosť a čas v tej istej sekunde ako pôvodný.
        RsyncRunner.run(["-t", "--ignore-times", "-e", SSH.remoteShell(for: remote.host)], paths: [local.path, remote.full],
                        remote: remote, completion: completion)
    }

    private static func unsentAlert(_ item: Unsent, completion: @escaping (UnsentChoice) -> Void) {
        ModalQueue.run {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = L("Neodoslané zmeny súboru „\(item.remote.lastComponent)“")
            alert.informativeText = L("Úpravy sa nedostali na server: \(item.remote.full)")
            alert.addButton(withTitle: L("Odoslať znova"))
            alert.addButton(withTitle: L("Uložiť inam…"))
            alert.addButton(withTitle: L("Zahodiť zmeny")).hasDestructiveAction = true
            alert.addButton(withTitle: L("Neskôr")).keyEquivalent = "\u{1b}"
            switch alert.runModal() {
            case .alertFirstButtonReturn: completion(.send)
            case .alertSecondButtonReturn: completion(.save)
            case .alertThirdButtonReturn: completion(.discard)
            default: completion(.later)
            }
        }
    }

    private static func changedAlert(_ full: String, missing: Bool, completion: @escaping (ChangedChoice) -> Void) {
        ModalQueue.run {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = missing ? L("Súbor na serveri už nie je") : L("Súbor na serveri sa medzitým zmenil")
            alert.informativeText = full + "\n\n" + L("Nahraním by sa prepísal stav na serveri vašou verziou.")
            alert.addButton(withTitle: L("Neodosielať")).keyEquivalent = "\u{1b}"
            alert.addButton(withTitle: L("Uložiť inam…"))
            alert.addButton(withTitle: L("Prepísať na serveri")).hasDestructiveAction = true
            switch alert.runModal() {
            case .alertSecondButtonReturn: completion(.save)
            case .alertThirdButtonReturn: completion(.overwrite)
            default: completion(.keep)
            }
        }
    }

    private static func savePanel(_ name: String) -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        return panel.runModal() == .OK ? panel.url : nil
    }
}

/// Jednorazové spustenie rsyncu na pozadí (stiahnutie alebo nahratie jedného súboru).
enum RsyncRunner {
    /// `completion(kód, chybový výstup)` sa volá na hlavnom vlákne.
    static func run(_ options: [String], paths: [String], remote: RemoteLocation,
                    completion: @escaping (Int32, String) -> Void) {
        let client = RsyncTool.current, host: String? = remote.host
        DispatchQueue.global(qos: .userInitiated).async {
            var tool = client
            tool.server = ServerRsync.probe(host: remote.host, extraArgs: "")
            if let problem = RsyncCommand.remoteProblem(in: [remote.full], tool: tool) {
                DispatchQueue.main.async { completion(1, problem.message) }
                return
            }
            let arguments = options + RsyncCommand.protectionArguments(tool: tool) + ["--"] + paths
            let p = Process()
            p.setExact(tool: tool.path, arguments: arguments)
            p.environment = SSH.environment(host: host)
            p.standardInput = FileHandle.nullDevice
            let pipe = Pipe()
            p.standardOutput = FileHandle.nullDevice
            p.standardError = pipe
            var status: Int32 = -1
            var output = ""
            do {
                try p.run()
                output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                p.waitUntilExit()
                status = p.terminationStatus
            } catch {
                output = error.localizedDescription
            }
            let lines = output.split(separator: "\n").map(String.init).filter { !$0.hasPrefix("rsync error:") }
            DispatchQueue.main.async { completion(status, lines.prefix(4).joined(separator: "\n")) }
        }
    }
}
#endif
