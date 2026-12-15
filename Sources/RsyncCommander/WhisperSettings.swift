// Nastavenia → AI → Prepis reči: stav whispera, modely (nainštalované aj na stiahnutie), predvolený model,
// stiahnutie s overením SHA-256, zmazanie a vlastný model z ľubovoľného miesta.
#if canImport(AppKit)
import AppKit
import CryptoKit

final class WhisperSettingsPane: NSObject, URLSessionDownloadDelegate {
    let view = NSStackView()
    private let status = NSTextField(wrappingLabelWithString: "")
    private let rows = NSStackView()
    private let message = NSTextField(wrappingLabelWithString: "")
    private let progress = NSProgressIndicator()
    private let cancelButton = NSButton()
    private var session: URLSession?
    private var downloading: Whisper.CatalogModel?

    override init() {
        super.init()
        func heading(_ text: String) -> NSTextField {
            let label = NSTextField(labelWithString: text)
            label.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
            return label
        }
        func small(_ text: String) -> NSTextField {
            let label = NSTextField(wrappingLabelWithString: text)
            label.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            label.textColor = .secondaryLabelColor
            label.preferredMaxLayoutWidth = 410
            return label
        }
        let note = CollapsibleNote(L("Rýchla akcia Prepísať reč na text prepíše zvuk a video do .txt priamo na tomto počítači – nič sa neposiela na internet. Potrebuje whisper.cpp (brew install whisper-cpp) a jeden model. Pre slovenčinu, češtinu a ostatné jazyky okrem angličtiny použite viacjazyčný model; modely „len angličtina“ (.en) iné jazyky neprepíšu. Vlastný model (ggml-*.bin) stačí vložiť do priečinka modelov – objaví sa v zozname – alebo ho vyberte tlačidlom Vybrať vlastný model."))
        for item in [status, message] {
            item.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            item.preferredMaxLayoutWidth = 410
        }
        rows.orientation = .vertical
        rows.alignment = .leading
        rows.spacing = 6
        progress.isIndeterminate = false
        progress.minValue = 0
        progress.maxValue = 1
        progress.isHidden = true
        progress.widthAnchor.constraint(equalToConstant: 300).isActive = true
        cancelButton.title = L("Zrušiť sťahovanie")
        cancelButton.bezelStyle = .rounded
        cancelButton.target = self
        cancelButton.action = #selector(cancelDownload)
        cancelButton.isHidden = true
        let progressRow = NSStackView(views: [progress, cancelButton])
        progressRow.spacing = 8
        let open = NSButton(title: L("Otvoriť priečinok modelov"), target: self, action: #selector(openFolder))
        let custom = NSButton(title: L("Vybrať vlastný model…"), target: self, action: #selector(chooseCustom))
        for button in [open, custom] { button.bezelStyle = .rounded }
        let buttons = NSStackView(views: [open, custom])
        buttons.spacing = 8

        view.orientation = .vertical
        view.alignment = .leading
        view.spacing = 10
        for item in [heading(L("Prepis reči na text (whisper)")), note, status, heading(L("Modely")),
                     small(L("Krúžok = predvolený model. Keď nie je vybraný, použije sa najlepší nainštalovaný viacjazyčný.")), rows, progressRow,
                     message, buttons, small(L("Priečinok modelov: \(Whisper.modelFolder)"))] as [NSView] {
            view.addArrangedSubview(item)
        }
        refresh()
    }

    // MARK: - Zoznam

    private static func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    func refresh() {
        let engine = Whisper.engine()
        let cli = Whisper.tool("whisper-cli") ?? Whisper.tool("whisper-cpp")
        var text = cli.map { L("whisper.cpp: \($0)") } ?? L("whisper.cpp nie je nainštalovaný – na Macu: brew install whisper-cpp")
        text += "\n" + (Whisper.tool("ffmpeg").map { L("ffmpeg: \($0)") } ?? L("ffmpeg chýba – súbory okrem WAV sa neprevedú (brew install ffmpeg)"))
        if case .cpp(_, let model)? = engine.engine {
            text += "\n" + L("Použije sa: \((model as NSString).lastPathComponent)")
        }
        status.stringValue = text
        status.textColor = cli == nil ? .systemRed : .labelColor

        for view in rows.arrangedSubviews { rows.removeArrangedSubview(view); view.removeFromSuperview() }
        let installed = Whisper.installedModels()
        let current: String? = { if case .cpp(_, let model)? = engine.engine { return model }; return nil }()
        var shown = Set<String>()
        for model in Whisper.catalog {
            let path = installed.first { ($0 as NSString).lastPathComponent == model.file }
            if let path { shown.insert(path) }
            rows.addArrangedSubview(row(file: model.file, path: path, size: model.size,
                                        languages: model.multilingual ? L("všetky jazyky") : L("len angličtina"),
                                        note: model.note, catalog: model, current: current))
        }
        // Ďalšie nájdené modely a vlastný model z iného miesta.
        var others = installed.filter { !shown.contains($0) }
        if let chosen = Whisper.defaultModel, FileManager.default.fileExists(atPath: chosen), !installed.contains(chosen) { others.append(chosen) }
        for path in others {
            let size = ((try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? NSNumber)?.int64Value ?? 0
            rows.addArrangedSubview(row(file: (path as NSString).lastPathComponent, path: path, size: size,
                                        languages: Whisper.isEnglishOnly(path) ? L("len angličtina") : L("podľa modelu"),
                                        note: L("vlastný – \((path as NSString).deletingLastPathComponent)"), catalog: nil, current: current))
        }
    }

    private func row(file: String, path: String?, size: Int64, languages: String, note: String,
                     catalog: Whisper.CatalogModel?, current: String?) -> NSView {
        let radio = NSButton(radioButtonWithTitle: "", target: self, action: #selector(makeDefault(_:)))
        radio.identifier = NSUserInterfaceItemIdentifier(path ?? "")
        radio.state = path != nil && path == current ? .on : .off
        radio.isEnabled = path != nil
        radio.toolTip = L("Predvolený model")
        let name = NSTextField(labelWithString: file.replacingOccurrences(of: "ggml-", with: "").replacingOccurrences(of: ".bin", with: ""))
        name.font = file == Whisper.recommended ? NSFont.boldSystemFont(ofSize: NSFont.systemFontSize) : NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let info = NSTextField(wrappingLabelWithString: "\(Self.size(size)) · \(languages) · \(note)")
        info.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        info.textColor = catalog?.multilingual == false || (catalog == nil && Whisper.isEnglishOnly(file)) ? .systemOrange : .secondaryLabelColor
        info.preferredMaxLayoutWidth = 270
        let texts = NSStackView(views: [name, info])
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 1
        let action: NSButton
        if let path {
            action = NSButton(title: L("Zmazať"), target: self, action: #selector(deleteModel(_:)))
            action.identifier = NSUserInterfaceItemIdentifier(path)
            // Zmazať sa dá len to, čo je v priečinku modelov appky; vlastný súbor inde ostane, len sa prestane používať.
            action.isEnabled = (path as NSString).deletingLastPathComponent == Whisper.modelFolder
            if !action.isEnabled { action.toolTip = L("Súbor mimo priečinka modelov appka nemaže.") }
        } else {
            action = NSButton(title: L("Stiahnuť"), target: self, action: #selector(download(_:)))
            action.identifier = NSUserInterfaceItemIdentifier(file)
            action.isEnabled = downloading == nil
        }
        action.bezelStyle = .rounded
        action.controlSize = .small
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let line = NSStackView(views: [radio, texts, spacer, action])
        line.alignment = .centerY
        line.spacing = 6
        line.widthAnchor.constraint(equalToConstant: 410).isActive = true
        return line
    }

    // MARK: - Akcie

    @objc private func makeDefault(_ sender: NSButton) {
        guard let path = sender.identifier?.rawValue, !path.isEmpty else { return }
        Whisper.defaultModel = path
        refresh()
    }

    @objc private func deleteModel(_ sender: NSButton) {
        guard let path = sender.identifier?.rawValue, (path as NSString).deletingLastPathComponent == Whisper.modelFolder,
              let window = view.window else { return }
        let alert = NSAlert()
        alert.messageText = L("Zmazať model \((path as NSString).lastPathComponent)?")
        alert.informativeText = L("Uvoľní sa \(Self.size(((try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? NSNumber)?.int64Value ?? 0)). Model sa dá kedykoľvek stiahnuť znova.")
        alert.addButton(withTitle: L("Zmazať"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.beginKeyedSheet(for: window) { [self] response in
            guard response == .alertFirstButtonReturn else { return }
            try? FileManager.default.removeItem(atPath: path)
            if Whisper.defaultModel == path { Whisper.defaultModel = nil }
            refresh()
        }
    }

    @objc private func openFolder() {
        try? FileManager.default.createDirectory(atPath: Whisper.modelFolder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(URL(fileURLWithPath: Whisper.modelFolder, isDirectory: true))
    }

    @objc private func chooseCustom() {
        guard let window = view.window else { return }
        let open = NSOpenPanel()
        open.canChooseFiles = true
        open.canChooseDirectories = false
        open.message = L("Vyberte model whisper.cpp vo formáte ggml (súbor .bin).")
        open.beginSheetModal(for: window) { [self] response in
            guard response == .OK, let url = open.url else { return }
            // Model ggml začína „magickým“ číslom 0x67676d6c („ggml“ ako little-endian) – iný súbor by whisper.cpp aj tak odmietol.
            let head = (try? FileHandle(forReadingFrom: url)).flatMap { try? $0.read(upToCount: 4) } ?? Data()
            guard head == Data([0x6c, 0x6d, 0x67, 0x67]) else {
                message.stringValue = L("Súbor nie je model whisper.cpp (ggml).")
                message.textColor = .systemRed
                return
            }
            Whisper.defaultModel = url.path
            message.stringValue = L("Predvolený model: \(url.path)")
            message.textColor = .secondaryLabelColor
            refresh()
        }
    }

    // MARK: - Sťahovanie

    @objc private func download(_ sender: NSButton) {
        guard downloading == nil, let file = sender.identifier?.rawValue,
              let model = Whisper.catalog.first(where: { $0.file == file }) else { return }
        // Voľné miesto: model + rezerva 200 MB.
        let free = ((try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()))?[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
        guard free > model.size + 200_000_000 else {
            message.stringValue = L("Na disku nie je dosť miesta – treba \(Self.size(model.size)).")
            message.textColor = .systemRed
            return
        }
        // Zvyšky po prerušených sťahovaniach: len bežné súbory staršie než hodina (iné okno môže práve sťahovať), symlinky sa nenasledujú.
        if let names = try? FileManager.default.contentsOfDirectory(atPath: Whisper.modelFolder) {
            for name in names where name.hasPrefix(".download-") {
                let path = Whisper.modelFolder + "/" + name
                if let attrs = try? FileManager.default.attributesOfItem(atPath: path), attrs[.type] as? FileAttributeType == .typeRegular,
                   let modified = attrs[.modificationDate] as? Date, Date().timeIntervalSince(modified) > 3600 {
                    try? FileManager.default.removeItem(atPath: path)
                }
            }
        }
        downloading = model
        let session = URLSession(configuration: .default, delegate: self, delegateQueue: .main)
        self.session = session
        session.downloadTask(with: model.url).resume()
        progress.doubleValue = 0
        progress.isHidden = false
        cancelButton.isHidden = false
        message.stringValue = L("Sťahujem \(model.file) (\(Self.size(model.size)))…")
        message.textColor = .secondaryLabelColor
        refresh()
    }

    @objc private func cancelDownload() {
        session?.invalidateAndCancel()
        finishDownload(L("Sťahovanie zrušené."), error: false)
    }

    private func finishDownload(_ text: String, error: Bool) {
        session = nil
        downloading = nil
        progress.isHidden = true
        cancelButton.isHidden = true
        message.stringValue = text
        message.textColor = error ? .systemRed : .secondaryLabelColor
        refresh()
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let model = downloading else { return }
        if totalBytesWritten > model.size {   // viac než v katalógu – súbor je iný, sťahovanie sa zruší
            downloadTask.cancel()
            session.invalidateAndCancel()
            finishDownload(L("Stiahnutý súbor je väčší, než sa čakalo – sťahovanie sa zrušilo."), error: true)
            return
        }
        progress.doubleValue = Double(totalBytesWritten) / Double(max(model.size, 1))
        message.stringValue = L("Sťahujem \(model.file): \(Self.size(totalBytesWritten)) z \(Self.size(model.size))")
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let model = downloading else { return }
        guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200 else {
            finishDownload(L("Server nevrátil model (chybný stav odpovede)."), error: true)
            return
        }
        // Overenie mimo hlavného vlákna by bolo krajšie, ale súbor treba presunúť ešte v tomto volaní – presunie sa,
        // overí na pozadí a až potom dostane konečné meno.
        let staging = URL(fileURLWithPath: Whisper.modelFolder).appendingPathComponent(".download-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(atPath: Whisper.modelFolder, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: location, to: staging)
        } catch {
            finishDownload(L("Model sa nepodarilo uložiť: \(error.localizedDescription)"), error: true)
            return
        }
        message.stringValue = L("Overujem kontrolný súčet…")
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = Self.verify(staging, size: model.size, sha256: model.sha256)
            var problem: String?
            if ok {
                let target = URL(fileURLWithPath: Whisper.modelFolder).appendingPathComponent(model.file)
                // Atómicky: existujúci model nikdy nechýba (rename(2) nahradí cieľ naraz).
                if rename(staging.path, target.path) != 0 { problem = String(cString: strerror(errno)); try? FileManager.default.removeItem(at: staging) }
            } else {
                try? FileManager.default.removeItem(at: staging)
                problem = L("Stiahnutý súbor nesedí s kontrolným súčtom – zmazal sa. Skúste to znova.")
            }
            DispatchQueue.main.async {
                if let problem { self.finishDownload(problem, error: true); return }
                if Whisper.defaultModel == nil || !FileManager.default.fileExists(atPath: Whisper.defaultModel ?? "") {
                    Whisper.defaultModel = Whisper.modelFolder + "/" + model.file
                }
                self.finishDownload(L("✓ Model \(model.file) je stiahnutý a overený."), error: false)
            }
        }
    }

    /// Presmerovanie len na https (ako v Qt okne).
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(request.url?.scheme?.lowercased() == "https" ? request : nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, downloading != nil, (error as NSError).code != NSURLErrorCancelled else { return }
        finishDownload(L("Sťahovanie zlyhalo: \(error.localizedDescription)"), error: true)
    }

    static func selfTest() -> [String] {
        var failures: [String] = []
        func expect(_ ok: Bool, _ name: String) { if !ok { failures.append(name) } }
        let files = Whisper.catalog.map(\.file)
        expect(Set(files).count == files.count && files.contains(Whisper.recommended), "katalóg: jedinečné súbory, odporúčaný je v ňom")
        expect(Whisper.catalog.allSatisfy { $0.sha256.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil && $0.size > 0
                                             && $0.url.host == "huggingface.co" }, "katalóg: SHA-256, veľkosť, adresa")
        expect(Whisper.catalog.allSatisfy { $0.multilingual == !Whisper.isEnglishOnly($0.file) }, "katalóg: .en = len angličtina")
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-whisper-verify-\(UUID().uuidString)")
        try? Data("ahoj".utf8).write(to: temp)
        defer { try? FileManager.default.removeItem(at: temp) }
        let good = "18acf5bd4fd2b2c3cd2e9f1fcb3ab7a2ef91e72bc89e8c95c4c3b2abd04d1e46"   // SHA-256 z „ahoj“ sa vypočíta nižšie
        let real = SHA256.hash(data: Data("ahoj".utf8)).map { String(format: "%02x", $0) }.joined()
        expect(verify(temp, size: 4, sha256: real) && !verify(temp, size: 5, sha256: real) && !verify(temp, size: 4, sha256: good == real ? String(repeating: "0", count: 64) : good),
               "overenie stiahnutého modelu (veľkosť a SHA-256)")
        return failures
    }

    static func verify(_ url: URL, size: Int64, sha256: String) -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              (attributes[.size] as? NSNumber)?.int64Value == size, let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try? handle.read(upToCount: 4 * 1024 * 1024), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined() == sha256
    }
}
#endif
