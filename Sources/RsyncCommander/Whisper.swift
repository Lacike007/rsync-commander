// Rýchla akcia „Prepísať reč na text (whisper)“: zvuk či video → .txt vedľa súboru, celé na tomto počítači.
// Appka whisper nepribaľuje ani nesťahuje – použije ho, len keď je nainštalovaný: whisper.cpp (`whisper-cli`,
// MIT) s modelom ggml-*.bin, alebo OpenAI Whisper (`whisper`, MIT). Pre whisper.cpp prevedie iné formáty cez ffmpeg.
#if canImport(AppKit)
import Foundation

enum Whisper {
    static let audioExtensions: Set<String> = ["mp3", "m4a", "wav", "ogg", "oga", "opus", "flac", "aac", "wma", "aiff", "aif",
                                               "mp4", "m4v", "mov", "mkv", "webm", "avi"]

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
        for dir in searchPath {
            let path = (dir as NSString).appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath: path) { return path }
        }
        return nil
    }

    /// Model pre whisper.cpp: RSC_WHISPER_MODEL, inak najlepší ggml-*.bin z obvyklých miest (turbo, large-v3, medium, small…).
    static func model() -> String? {
        let fm = FileManager.default
        if let custom = ProcessInfo.processInfo.environment["RSC_WHISPER_MODEL"], fm.fileExists(atPath: custom) { return custom }
        let home = NSHomeDirectory()
        let folders = [home + "/.cache/whisper.cpp", home + "/.cache/whisper", home + "/Library/Application Support/whisper.cpp",
                       home + "/models", "/opt/homebrew/share/whisper-cpp", "/usr/local/share/whisper-cpp",
                       "/opt/homebrew/share/whisper-cpp/models", "/usr/share/whisper.cpp/models"]
        var found: [String] = []
        for folder in folders {
            for name in (try? fm.contentsOfDirectory(atPath: folder)) ?? [] where name.hasPrefix("ggml-") && name.hasSuffix(".bin") {
                found.append((folder as NSString).appendingPathComponent(name))
            }
        }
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
        for path in paths where isAudio(path) {
            let folder = (path as NSString).deletingLastPathComponent
            let base = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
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
                    try run(ffmpeg, ["-nostdin", "-hide_banner", "-loglevel", "error", "-i", path, "-ar", "16000", "-ac", "1", "-c:a", "pcm_s16le", input])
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
        let data = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else {
            let line = String(decoding: data.suffix(2000), as: UTF8.self).split(whereSeparator: \.isNewline).last.map(String.init) ?? ""
            throw Failure(message: L("\((tool as NSString).lastPathComponent) skončil s chybou \(p.terminationStatus)") + (line.isEmpty ? "" : ": " + line))
        }
    }
}
#endif
