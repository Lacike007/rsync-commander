// Sťahovanie a mazanie prekladových modelov (cez jadro `rscc translate-serve` a lokálnu Ollamu) a inštalácia Ollamy.
// Nič sa nesťahuje ani neinštaluje bez kliknutia a potvrdenia. Sťahovanie žije mimo okna Nastavení: má riadok v Prenosoch
// so Zrušiť, takže zatvorenie okna ho nezastaví; naraz beží jedno.
#if canImport(AppKit)
import AppKit

final class ModelDownloads {
    static let shared = ModelDownloads()
    /// Zmena stavu alebo priebehu (hlavné vlákno).
    static let changed = Notification.Name("ModelDownloadsChanged")
    /// Po stiahnutí alebo zmazaní, keď je známy nový stav (Pomocné nástroje a Funkcie sa obnovia).
    static let finished = Notification.Name("ModelDownloadsFinished")
    static let gemmaTerms = "https://ai.google.dev/gemma/terms"
    /// Rezerva voľného miesta, ktorú jadro pri sťahovaní necháva (PULL_RESERVE).
    static let reserve: Int64 = 2_000_000_000

    struct Current {
        let model: String
        var done: Int64 = 0
        var total: Int64 = 0
        var percent = 0
        var cancelling = false
    }

    private(set) var current: Current?
    private(set) var removing: String?
    /// Posledný výsledok na zobrazenie pod katalógom (chyba alebo „stiahnutý“).
    private(set) var message: (text: String, isError: Bool)?
    private var connection: TranslateConnection?
    private var removal: TranslateConnection?
    private var task: ShredTask?

    var isBusy: Bool { current != nil || removing != nil }

    private func notify() {
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }

    fileprivate func refreshStatus() {
        TranslateController.shared.invalidate()
        TranslateController.shared.refresh(force: true) { [weak self] _ in
            self?.notify()
            NotificationCenter.default.post(name: Self.finished, object: nil)
        }
    }

    // MARK: Sťahovanie

    /// Text potvrdenia: veľkosť, voľné miesto, upozornenie na pamäť a podmienky modelu.
    static func confirmText(_ item: TranslateStatus.CatalogItem, free: Int64?) -> String {
        var lines = [L("Do programu Ollama na tomto počítači sa stiahne \(Translate.size(item.disk)).")]
        if let free {
            lines.append(L("Voľné miesto na disku: \(Translate.size(free))."))
            if free < item.disk + reserve { lines.append(L("Pozor: miesta je primálo, sťahovanie sa nemusí začať.")) }
        }
        if item.shortOf == "ram" { lines.append(L("Upozornenie: model chce viac pamäte (RAM), než tento počítač má; bude veľmi pomalý alebo sa nespustí.")) }
        if item.shortOf == "gpu" { lines.append(L("Upozornenie: model chce grafickú kartu s aspoň 16 GB pamäte; bez nej bude veľmi pomalý.")) }
        lines.append(L("Model podlieha podmienkam Gemma (Gemma Terms of Use):"))
        return lines.joined(separator: "\n\n")
    }

    static func confirmDownload(_ item: TranslateStatus.CatalogItem, free: Int64?) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = L("Stiahnuť model \(item.label)?")
        alert.informativeText = confirmText(item, free: free)
        let link = NSTextField(labelWithAttributedString: NSAttributedString(string: gemmaTerms, attributes: [
            .link: URL(string: gemmaTerms)!, .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)]))
        link.allowsEditingTextAttributes = true
        link.isSelectable = true
        alert.accessoryView = link
        alert.addButton(withTitle: L("Stiahnuť"))
        alert.addButton(withTitle: L("Zrušiť"))
        // Predvolené tlačidlo (Enter) je Zrušiť.
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[1].keyEquivalent = "\r"
        return alert
    }

    func download(_ item: TranslateStatus.CatalogItem, free: Int64?) {
        guard let name = item.pullName, !isBusy else { return }
        NSApp.activate(ignoringOtherApps: true)
        guard Self.confirmDownload(item, free: free).runKeyed() == .alertFirstButtonReturn else { return }
        start(model: name)
    }

    /// Po potvrdení: riadok v Prenosoch a požiadavka `pull` jadru.
    func start(model name: String) {
        guard !isBusy else { return }
        message = nil
        guard let fresh = TranslateConnection() else {
            message = (L("Jadro prekladu sa nepodarilo spustiť: ") + L("Chýba súčasť aplikácie (rscc.py)."), true)
            return notify()
        }
        let row = ShredTask(title: L("Sťahujem model \(name)"), total: 100)
        row.isMedia = true
        row.isQuick = true
        row.note = L("Pripravujem…")
        row.onCancel = { [weak self] in DispatchQueue.main.async { self?.cancel() } }
        fresh.onEvent = { [weak self, weak fresh] event in
            guard let self, let fresh, self.connection === fresh else { return }
            switch event {
            case .pull(let model, let state, let done, let total, let percent, let cancelled, let text) where model == name:
                switch state {
                case "progress": self.progress(done: done, total: total, percent: percent)
                case "finished": self.end(L("Model \(name) je stiahnutý a overený."), failed: false, cancelled: false)
                default: self.end(text, failed: true, cancelled: cancelled)
                }
            case .ollama(let state, _, _) where state == "starting" && self.current?.percent == 0:
                self.task?.note = L("Spúšťam Ollamu…")
                self.post()
            case .error(let text): self.end(text, failed: true, cancelled: false)
            default: break
            }
        }
        fresh.onExit = { [weak self, weak fresh] in
            guard let self, let fresh, self.connection === fresh else { return }
            self.end(L("Jadro prekladu skončilo bez výsledku."), failed: true, cancelled: false)
        }
        do { try fresh.launch() } catch {
            message = (L("Jadro prekladu sa nepodarilo spustiť: ") + error.localizedDescription, true)
            return notify()
        }
        connection = fresh
        task = row
        current = Current(model: name)
        ShredTasks.add(row)
        fresh.send(["cmd": "pull", "model": name, "auto": Translate.autoOllama])
        notify()
    }

    private func post() {
        NotificationCenter.default.post(name: ShredTasks.changed, object: task)
    }

    private func progress(done: Int64, total: Int64, percent: Int) {
        current?.done = done
        current?.total = total
        current?.percent = percent
        guard current?.cancelling != true else { return }
        task?.done = Int64(percent)
        task?.note = "\(percent) % · " + L("\(Translate.size(done)) z \(Translate.size(total))")
        post()
        notify()
    }

    func cancel() {
        guard current != nil, current?.cancelling != true else { return }
        current?.cancelling = true
        task?.note = L("Ruším…")
        connection?.send(["cmd": "pull_stop"])
        post()
        notify()
    }

    private func end(_ text: String, failed: Bool, cancelled: Bool) {
        guard current != nil else { return }
        current = nil
        message = (text, failed && !cancelled)
        if let task {
            task.resultText = text
            if cancelled {
                task.state = .cancelled
            } else if failed {
                task.errors = [text]
                task.state = .failed(text)
            } else {
                task.done = 100
                task.state = .succeeded
            }
            post()
        }
        task = nil
        close(&connection)
        notify()
        refreshStatus()
    }

    /// Jadro po zavretí zastaví Ollamu, ktorú spustilo, ak ju nikto iný nepoužíva.
    private func close(_ link: inout TranslateConnection?) {
        link?.onEvent = nil
        link?.onExit = nil
        link?.close()
        link = nil
    }

    /// Pri ukončení appky: jadro dostane SIGTERM, preruší sťahovanie a zastaví našu Ollamu.
    func shutdownForQuit() {
        connection?.killNow()
        removal?.killNow()
    }

    // MARK: Mazanie

    static func confirmRemoval(_ item: TranslateStatus.CatalogItem) -> NSAlert {
        let name = item.installedAs ?? item.label
        let alert = NSAlert()
        alert.messageText = L("Zmazať model \(name)?")
        alert.informativeText = L("Uvoľní sa približne \(Translate.size(item.size ?? item.disk)). Prídu oň aj iné programy, ktoré používajú Ollamu; nabudúce by ho bolo treba stiahnuť znova.")
        alert.alertStyle = .warning
        alert.addButton(withTitle: L("Zmazať"))
        alert.addButton(withTitle: L("Zrušiť"))
        // Predvolené tlačidlo (Enter) je Zrušiť.
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[1].keyEquivalent = "\r"
        return alert
    }

    func remove(_ item: TranslateStatus.CatalogItem) {
        guard let name = item.installedAs, !isBusy else { return }
        NSApp.activate(ignoringOtherApps: true)
        guard Self.confirmRemoval(item).runKeyed() == .alertFirstButtonReturn else { return }
        startRemoval(model: name)
    }

    func startRemoval(model name: String) {
        guard !isBusy else { return }
        message = nil
        guard let fresh = TranslateConnection() else {
            message = (L("Jadro prekladu sa nepodarilo spustiť: ") + L("Chýba súčasť aplikácie (rscc.py)."), true)
            return notify()
        }
        fresh.onEvent = { [weak self, weak fresh] event in
            guard let self, let fresh, self.removal === fresh else { return }
            switch event {
            case .removed(let model, let ok, let text) where model == name:
                self.endRemoval(ok ? L("Model \(name) je zmazaný.") : text, failed: !ok)
            case .error(let text): self.endRemoval(text, failed: true)
            default: break
            }
        }
        fresh.onExit = { [weak self, weak fresh] in
            guard let self, let fresh, self.removal === fresh else { return }
            self.endRemoval(L("Jadro prekladu skončilo bez výsledku."), failed: true)
        }
        do { try fresh.launch() } catch {
            message = (L("Jadro prekladu sa nepodarilo spustiť: ") + error.localizedDescription, true)
            return notify()
        }
        removal = fresh
        removing = name
        fresh.send(["cmd": "remove", "model": name, "auto": Translate.autoOllama])
        notify()
    }

    private func endRemoval(_ text: String, failed: Bool) {
        guard removing != nil else { return }
        removing = nil
        message = (text, failed)
        close(&removal)
        notify()
        refreshStatus()
    }
}

/// „Nainštalovať Ollamu…“: s Homebrew po potvrdení `brew install ollama` v Termináli (formula má program `ollama`, ktorý appka vie
/// spustiť sama; cask je aplikácia, ktorú appka nespúšťa), bez Homebrew stránka na stiahnutie.
enum OllamaInstall {
    static let page = "https://ollama.com/download"
    static var title: String { L("Nainštalovať Ollamu…") }

    static var isInstalled: Bool {
        Dependencies.firstExecutable(["ollama"]) != nil || FileManager.default.fileExists(atPath: "/Applications/Ollama.app")
    }

    static func command(brew: String?) -> [String]? {
        guard let brew, brew.hasPrefix("/") else { return nil }
        return [brew, "install", "ollama"]
    }

    static func confirm(_ command: [String]) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = L("Nainštalovať: \("Ollama")?")
        alert.informativeText = L("Spustí sa tento príkaz v Termináli (Homebrew):") + "\n\n"
            + command.map { ToolUpdatesText.quote($0) }.joined(separator: " ") + "\n\n" + L("Nič sa nezmení, kým to nepotvrdíte.")
        alert.addButton(withTitle: L("Nainštalovať"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[1].keyEquivalent = "\r"
        return alert
    }

    private static var watcher: NSObjectProtocol?

    /// Keď sa po inštalácii vrátite do appky, Ollama sa nájde sama (bez reštartu) a okná sa obnovia.
    private static func watch() {
        guard watcher == nil else { return }
        watcher = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            guard isInstalled else { return }
            if let watcher { NotificationCenter.default.removeObserver(watcher) }
            watcher = nil
            ModelDownloads.shared.refreshStatus()
        }
    }

    static func run() {
        watch()
        NSApp.activate(ignoringOtherApps: true)
        guard let command = command(brew: RsyncInstaller.brewPath) else {
            NSWorkspace.shared.open(URL(string: page)!)
            return
        }
        guard confirm(command).runKeyed() == .alertFirstButtonReturn else { return }
        ToolUpdates.runInTerminal([command], title: "Ollama", install: true)
    }
}
#endif
