// Rýchla akcia „Prepísať reč na text (whisper)“: zvuk či video → .txt vedľa súboru, celé na tomto počítači.
// Appka whisper nepribaľuje ani nesťahuje – použije ho, len keď je nainštalovaný: whisper.cpp (`whisper-cli`,
// MIT) s modelom ggml-*.bin, alebo OpenAI Whisper (`whisper`, MIT). Pre whisper.cpp prevedie iné formáty cez ffmpeg.
#if canImport(AppKit)
import Foundation

enum Whisper {
    static let audioExtensions: Set<String> = ["mp3", "m4a", "wav", "ogg", "oga", "opus", "flac", "aac", "wma", "aiff", "aif",
                                               "mp4", "m4v", "mov", "mkv", "webm", "avi"]

    // MARK: - Modely

    /// Model z katalógu (oficiálne súbory whisper.cpp na Hugging Face, veľkosť a SHA-256 na overenie stiahnutia).
    struct CatalogModel {
        let file: String
        let size: Int64
        let sha256: String
        let multilingual: Bool
        let note: String
        var url: URL { URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/" + file)! }
    }

    static let recommended = "ggml-large-v3-turbo-q5_0.bin"

    static var catalog: [CatalogModel] {
        [CatalogModel(file: "ggml-large-v3-turbo-q5_0.bin", size: 574_041_195, sha256: "394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2",
                      multilingual: true, note: L("odporúčaný – takmer presnosť large-v3, rýchly, ~1 GB pamäte")),
         CatalogModel(file: "ggml-large-v3-turbo.bin", size: 1_624_555_275, sha256: "1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69",
                      multilingual: true, note: L("to isté bez kompresie, ~2 GB pamäte")),
         CatalogModel(file: "ggml-large-v3.bin", size: 3_095_033_483, sha256: "64d182b440b98d5203c4f9bd541544d84c605196c4f7b845dfa11fb23594d1e2",
                      multilingual: true, note: L("najpresnejší, ale pomalší, ~4 GB pamäte")),
         CatalogModel(file: "ggml-medium.bin", size: 1_533_763_059, sha256: "6c14d5adee5f86394037b4e4e8b59f1673b6cee10e3cf0b11bbdbee79c156208",
                      multilingual: true, note: L("stredný, ~2 GB pamäte")),
         CatalogModel(file: "ggml-small.bin", size: 487_601_967, sha256: "1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b",
                      multilingual: true, note: L("slabší počítač – slovenčina a čeština s chybami")),
         CatalogModel(file: "ggml-small.en.bin", size: 487_614_201, sha256: "c6138d6d58ecc8322097e0f987c32f1be8bb0a18532a3f88f734d1bbf9c41e5d",
                      multilingual: false, note: L("v angličtine o niečo presnejší, iné jazyky neprepíše")),
         CatalogModel(file: "ggml-base.bin", size: 147_951_465, sha256: "60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe",
                      multilingual: true, note: L("len na vyskúšanie")),
         CatalogModel(file: "ggml-tiny.bin", size: 77_691_713, sha256: "be07e048e1e599ad46341c8d2a135645097a538221678b7acdd1b1919c6e1b21",
                      multilingual: true, note: L("len na vyskúšanie"))]
    }

    /// Priečinok, do ktorého appka modely sťahuje (a z ktorého ich vie aj zmazať).
    static var modelFolder: String { NSHomeDirectory() + "/.cache/whisper.cpp" }

    /// Predvolený model z Nastavení (celá cesta); nil = vybrať najlepší nainštalovaný.
    static var defaultModel: String? {
        // Len celá cesta k existujúcemu bežnému súboru, inak sa hodnota ignoruje.
        get { UserDefaults.standard.string(forKey: "whisperModel").flatMap { isRegularFile($0) ? $0 : nil } }
        set { UserDefaults.standard.set(newValue ?? "", forKey: "whisperModel") }
    }

    /// Všetky nájdené modely (cesty) zo všetkých obvyklých priečinkov.
    static func installedModels() -> [String] {
        let fm = FileManager.default
        let home = NSHomeDirectory()
        let folders = [modelFolder, home + "/.cache/whisper", home + "/Library/Application Support/whisper.cpp",
                       home + "/models", "/opt/homebrew/share/whisper-cpp", "/usr/local/share/whisper-cpp",
                       "/opt/homebrew/share/whisper-cpp/models", "/usr/share/whisper.cpp/models"]
        var found: [String] = []
        for folder in folders {
            for name in ((try? fm.contentsOfDirectory(atPath: folder)) ?? []).sorted() where name.hasPrefix("ggml-") && name.hasSuffix(".bin") {
                let path = (folder as NSString).appendingPathComponent(name)
                if isGgml(path) { found.append(path) }   // nedokončené či pokazené stiahnutie nie je model
            }
        }
        return found
    }

    static func isAudio(_ path: String) -> Bool { audioExtensions.contains((path as NSString).pathExtension.lowercased()) }

    enum Engine: Equatable {
        case cpp(tool: String, model: String)
        case openAI(tool: String)
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private static var searchPath: [String] {
        let home = NSHomeDirectory()
        let env = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        return env + ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", home + "/.local/bin", home + "/bin"]
    }

    static func tool(_ name: String) -> String? {
        if let own = ToolPaths.customForName(name) { return own }   // vlastná cesta z Pomocných nástrojov (len keď prešla kontrolou)
        for dir in searchPath where dir.hasPrefix("/") {
            let path = (dir as NSString).appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath: path) { return path }
        }
        return nil
    }

    /// Súbor začína kúzlom ggml („lmgg“), takže nejde o poškodené či nedokončené stiahnutie.
    static func isGgml(_ path: String) -> Bool {
        guard let handle = FileHandle(forReadingAtPath: path) else { return false }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: 4)) == Data([0x6c, 0x6d, 0x67, 0x67])
    }

    private static func isRegularFile(_ path: String) -> Bool {
        guard path.hasPrefix("/") else { return false }
        let real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        return (try? FileManager.default.attributesOfItem(atPath: real))?[.type] as? FileAttributeType == .typeRegular
    }

    /// Model pre whisper.cpp: RSC_WHISPER_MODEL, inak najlepší ggml-*.bin z obvyklých miest (turbo, large-v3, medium, small…).
    static func model() -> String? {
        let fm = FileManager.default
        if let custom = ProcessInfo.processInfo.environment["RSC_WHISPER_MODEL"], isRegularFile(custom) { return custom }
        if let chosen = defaultModel, fm.fileExists(atPath: chosen) { return chosen }
        let found = installedModels()
        // Najlepší nainštalovaný: turbo (takmer kvalita large-v3, niekoľkokrát rýchlejší), potom large-v3, medium, small…
        let order = ["large-v3-turbo", "large-v3", "large", "medium", "small", "base", "tiny"]
        // Viacjazyčné modely majú prednosť; anglické (.en) prepisujú len angličtinu, berú sa len keď iný nie je.
        func rank(_ path: String) -> Int {
            let name = (path as NSString).lastPathComponent
            let size = order.firstIndex { name.hasPrefix("ggml-" + $0) } ?? order.count
            return (isEnglishOnly(path) ? 100 : 0) + size
        }
        return found.sorted { (rank($0), $0) < (rank($1), $1) }.first
    }

    /// Model len pre angličtinu (ggml-small.en.bin, ggml-base.en-q5_1.bin…).
    static func isEnglishOnly(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent.lowercased()
        return name.contains(".en.") || name.contains(".en-") || name.hasSuffix(".en.bin")
    }

    /// Varovanie pre Pomocné nástroje: nainštalovaný model vie len angličtinu.
    static var modelWarning: String? {
        guard tool("whisper-cli") ?? tool("whisper-cpp") != nil, let model = model(), isEnglishOnly(model) else { return nil }
        return L("Model \((model as NSString).lastPathComponent) vie len angličtinu – slovenčinu, češtinu ani iné jazyky neprepíše. Stiahnite viacjazyčný model (bez .en v názve), napr. ggml-large-v3-turbo-q5_0.bin.")
    }

    /// Čo je k dispozícii: whisper.cpp s modelom, inak OpenAI whisper; nil + vysvetlenie, čo chýba.
    static func engine() -> (engine: Engine?, missing: String) {
        if let cli = tool("whisper-cli") ?? tool("whisper-cpp") {
            if let model = model() { return (.cpp(tool: cli, model: model), "") }
            if let openAI = tool("whisper") { return (.openAI(tool: openAI), "") }
            return (nil, L("whisper.cpp je nainštalovaný, ale chýba model. Stiahnite napr. ggml-large-v3-turbo-q5_0.bin z https://huggingface.co/ggerganov/whisper.cpp do ~/.cache/whisper.cpp (alebo nastavte RSC_WHISPER_MODEL)."))
        }
        if let openAI = tool("whisper") { return (.openAI(tool: openAI), "") }
        return (nil, L("Prepis reči potrebuje whisper na tomto počítači: whisper.cpp (macOS: brew install whisper-cpp, plus model ggml-large-v3-turbo-q5_0.bin) alebo OpenAI Whisper (pip install openai-whisper). Nič sa neposiela na internet."))
    }

    /// Prepíše súbory; vráti vytvorené .txt. Beží mimo hlavného vlákna (môže trvať minúty).
    static func transcribe(_ paths: [String]) throws -> [String] {
        let found = engine()
        guard let engine = found.engine else { throw Failure(message: found.missing) }
        var made: [String] = []
        for rawPath in paths where isAudio(rawPath) {
            try QuickWork.checkCancelled()
            // Celá (štandardizovaná) cesta – nástroje nikdy nedostanú meno, ktoré by si vyložili ako URL či prepínač.
            let path = URL(fileURLWithPath: rawPath).standardizedFileURL.path
            let folder = (path as NSString).deletingLastPathComponent
            let base = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            // Ten istý súbor naraz neprepisuje druhá úloha (nový prepis s ukladaním, `rscc transcribe`, druhá inštancia).
            guard let lock = Transcribe.lockSource(path) else { throw Failure(message: L("Tento súbor sa práve prepisuje inde.")) }
            defer { Transcribe.unlockSource(path, lock) }
            let work = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-whisper-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: work) }
            let text: String
            switch engine {
            case .cpp(let cli, let model):
                // whisper.cpp spoľahlivo číta WAV 16 kHz mono – ostatné formáty sa najprv prevedú cez ffmpeg.
                var input = path
                if (path as NSString).pathExtension.lowercased() != "wav" {
                    guard let ffmpeg = tool("ffmpeg") else {
                        throw Failure(message: L("Na prepis formátu „\((path as NSString).pathExtension)“ cez whisper.cpp treba ffmpeg (brew install ffmpeg), alebo použite súbor WAV."))
                    }
                    input = work.appendingPathComponent("audio.wav").path
                    try run(ffmpeg, ["-nostdin", "-hide_banner", "-loglevel", "error", "-protocol_whitelist", "file", "-i", "file:" + path, "-ar", "16000", "-ac", "1", "-c:a", "pcm_s16le", input])
                }
                let prefix = work.appendingPathComponent("out").path
                try run(cli, ["-m", model, "-l", "auto", "-otxt", "-of", prefix, "-np", "-f", input])
                text = (try? String(contentsOfFile: prefix + ".txt", encoding: .utf8)) ?? ""
            case .openAI(let tool):
                try run(tool, [path, "--output_format", "txt", "--output_dir", work.path, "--verbose", "False"])
                let out = ((try? FileManager.default.contentsOfDirectory(atPath: work.path)) ?? []).first { $0.hasSuffix(".txt") }
                text = out.flatMap { try? String(contentsOfFile: work.appendingPathComponent($0).path, encoding: .utf8) } ?? ""
            }
            let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else { throw Failure(message: L("V súbore „\((path as NSString).lastPathComponent)“ sa nenašla žiadna reč.")) }
            let target = QuickActions.freePath(folder: folder, base: base, ext: "txt")
            try Data((cleaned + "\n").utf8).write(to: URL(fileURLWithPath: target), options: .withoutOverwriting)
            made.append(target)
        }
        return made
    }

    private static func run(_ tool: String, _ arguments: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        let err = Pipe()
        p.standardError = err
        try p.run()
        QuickWork.register(p)
        let data = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        QuickWork.unregister(p)
        guard p.terminationStatus == 0 else {
            let line = String(decoding: data.suffix(2000), as: UTF8.self).split(whereSeparator: \.isNewline).last.map(String.init) ?? ""
            throw Failure(message: L("\((tool as NSString).lastPathComponent) skončil s chybou \(p.terminationStatus)") + (line.isEmpty ? "" : ": " + line))
        }
    }
}
#endif
