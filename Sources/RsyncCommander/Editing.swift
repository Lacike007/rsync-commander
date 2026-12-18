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

/// Úprava súborov na serveri: súbor sa stiahne do dočasného priečinka, otvorí v editore
/// a po každom uložení sa nahrá späť. Sledovanie trvá, kým appka beží.
final class RemoteEditor {
    static let shared = RemoteEditor()

    private final class Session {
        let remote: RemoteLocation
        let local: URL
        var stamp: Date
        var size: Int
        var uploading = false

        init(remote: RemoteLocation, local: URL, stamp: Date, size: Int) {
            self.remote = remote
            self.local = local
            self.stamp = stamp
            self.size = size
        }
    }

    /// Krátke správy pre stavový riadok okna.
    var onStatus: ((String) -> Void)?
    /// Chyba, ktorú treba ukázať používateľovi (nadpis, text).
    var onFailure: ((String, String) -> Void)?

    private var sessions: [Session] = []
    /// Sledovanie priečinka s kópiami (FSEvents): appka sa zobudí len vtedy, keď editor niečo uloží.
    private var stream: FSEventStreamRef?
    /// Náhradný časovač, keby sa FSEvents nedali zapnúť.
    private var timer: Timer?
    private let root: URL

    private init() {
        root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("RsyncCommander/edit", isDirectory: true)
        // Zvyšky z minulého behu už nikto nesleduje.
        try? FileManager.default.removeItem(at: root)
    }

    /// Pri ukončení appky zmaže stiahnuté kópie, ak práve nič nenahrávame (inak by ostali až do ďalšieho spustenia).
    func cleanUpOnQuit() {
        guard !sessions.contains(where: { $0.uploading }) else { return }
        try? FileManager.default.removeItem(at: root)
    }

    private static func state(of url: URL) -> (Date, Int)? {
        // Len obyčajný súbor (attributesOfItem odkaz nenasleduje): odkaz zo servera by editor zaviedol
        // k inému súboru na tomto Macu.
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              let date = attributes[.modificationDate] as? Date else { return nil }
        return (date, (attributes[.size] as? NSNumber)?.intValue ?? 0)
    }

    func edit(_ fullPath: String) {
        guard let remote = RemoteLocation(fullPath) else { return }
        if let problem = RsyncCommand.remoteProblem(in: [remote.full]) {
            onFailure?(L("Súbor sa nepodarilo stiahnuť"), problem.message)
            return
        }
        if let existing = sessions.first(where: { $0.remote.full == remote.full }) {
            Editors.open([existing.local])
            return
        }
        let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            onFailure?(L("Súbor sa nepodarilo stiahnuť"), error.localizedDescription)
            return
        }
        let name = remote.lastComponent
        onStatus?(L("Sťahujem \(name) zo servera…"))
        RsyncRunner.run(["-t", "-e", SSH.remoteShell(for: remote.host)] + RsyncCommand.protectionArguments(tool: .current)
                            + ["--", remote.full, folder.path + "/"],
                        host: remote.host) { [weak self] status, output in
            guard let self else { return }
            let local = folder.appendingPathComponent(name)
            guard status == 0, let (stamp, size) = Self.state(of: local) else {
                let special = status == 0 && (try? FileManager.default.attributesOfItem(atPath: local.path)) != nil
                try? FileManager.default.removeItem(at: folder)
                self.onFailure?(L("Súbor sa nepodarilo stiahnuť"), special ? L("Na serveri je to odkaz alebo zvláštny súbor, nie obyčajný súbor.")
                                    : output.isEmpty ? "rsync \(status)" : output)
                return
            }
            self.sessions.append(Session(remote: remote, local: local, stamp: stamp, size: size))
            self.startWatching()
            Editors.open([local])
            self.onStatus?(L("\(name): otvorené v editore. Po každom uložení sa nahrá späť na server."))
        }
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

    private func check() {
        for session in sessions where !session.uploading {
            guard let (stamp, size) = Self.state(of: session.local),
                  stamp != session.stamp || size != session.size else { continue }
            session.stamp = stamp
            session.size = size
            upload(session)
        }
    }

    private func upload(_ session: Session) {
        session.uploading = true
        let name = session.remote.lastComponent
        onStatus?(L("Nahrávam \(name) na server…"))
        // --ignore-times: nahrať vždy. Bez toho by rsync preskočil súbor, ktorý má po úprave
        // rovnakú veľkosť a čas v tej istej sekunde ako pôvodný.
        RsyncRunner.run(["-t", "--ignore-times", "-e", SSH.remoteShell(for: session.remote.host)]
                            + RsyncCommand.protectionArguments(tool: .current)
                            + ["--", session.local.path, session.remote.full],
                        host: session.remote.host) { [weak self] status, output in
            session.uploading = false
            guard let self else { return }
            if status == 0 {
                let time = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
                self.onStatus?(L("✓ \(name) nahrané na server (\(time))"))
            } else {
                self.onStatus?(L("✗ \(name) sa nepodarilo nahrať na server"))
                self.onFailure?(L("Zmeny sa nepodarilo nahrať na server"),
                                L("\(session.remote.full)\n\n\(output.isEmpty ? "rsync \(status)" : output)\n\nSúbor ostáva otvorený v editore – po ďalšom uložení sa nahrávanie skúsi znova."))
            }
            // Uloženie počas nahrávania sa preskočilo a ďalšia udalosť už nemusí prísť: hneď sa porovná znova.
            self.check()
        }
    }
}

/// Jednorazové spustenie rsyncu na pozadí (stiahnutie alebo nahratie jedného súboru).
enum RsyncRunner {
    /// `completion(kód, chybový výstup)` sa volá na hlavnom vlákne.
    static func run(_ arguments: [String], host: String?, completion: @escaping (Int32, String) -> Void) {
        let tool = RsyncTool.current
        DispatchQueue.global(qos: .userInitiated).async {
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
