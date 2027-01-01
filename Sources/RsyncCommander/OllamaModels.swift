// Sťahovanie a mazanie modelov pre preklad aj lokálne AI (cez jadro `rscc translate-serve` a lokálnu Ollamu) a inštalácia Ollamy.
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
    /// Katalóg lokálneho AI (Gemma 4): licencia Apache 2.0.
    static let apacheCard = "https://ai.google.dev/gemma/docs/core/model_card_4"
    static let library = "https://ollama.com/library"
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

    fileprivate func refreshStatus(adopt: String? = nil) {
        TranslateController.shared.invalidate()
        TranslateController.shared.refresh(force: true) { [weak self] status in
            if let adopt { Self.select(adopt, installed: status.installed) }
            self?.notify()
            NotificationCenter.default.post(name: Self.finished, object: nil)
        }
    }

    /// Model stiahnutý z karty AI v appke sa vyberie pre lokálne AI a – ako pri uložení kľúča – AI sa zapne.
    static func select(_ name: String, installed: [String] = []) {
        if AIAPI.adoptLocalModel(name, installed: installed), AIAPI.entry == .local { AIAPI.enabled = true }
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
        lines.append(item.ai ? L("Licencia modelu: Apache 2.0") : L("Model podlieha podmienkam Gemma (Gemma Terms of Use):"))
        return lines.joined(separator: "\n\n")
    }

    static func confirmDownload(_ item: TranslateStatus.CatalogItem, free: Int64?) -> NSAlert {
        confirm(title: L("Stiahnuť model \(item.label)?"), text: confirmText(item, free: free), url: item.ai ? apacheCard : gemmaTerms)
    }

    // MARK: Vlastný model („Iný model“)

    /// Rovnaké pravidlo ako `custom_model_name` v jadre (to rozhoduje; tu len aby sa zlé meno odmietlo pred potvrdením):
    /// meno[:značka], priestor/meno[:značka] alebo hf.co/priestor/repozitár[:značka]; žiadny iný server, „..“ ani cloud.
    static func validCustomName(_ name: String) -> Bool {
        let part = "[A-Za-z0-9][A-Za-z0-9._-]*"
        let pattern = "(?:hf\\.co/\(part)/\(part)|(?:[A-Za-z0-9][A-Za-z0-9_-]*/)?\(part))(?::[A-Za-z0-9_][A-Za-z0-9._-]*)?"
        guard name.utf8.count <= 128, !name.contains(".."),
              name.range(of: pattern, options: .regularExpression) == name.startIndex..<name.endIndex else { return false }
        return !name.lowercased().split(whereSeparator: { !($0.isASCII && ($0.isLetter || $0.isNumber)) }).contains("cloud")
    }

    static var invalidNameText: String {
        L("Meno modelu nie je platné. Zadajte ho v tvare meno:značka, priestor/meno alebo hf.co/priestor/repozitár (cloudové modely sa nesťahujú).")
    }

    /// Stránka modelu, kde si používateľ overí veľkosť, licenciu a nároky.
    static func modelPage(_ name: String) -> String {
        var path = name
        if let colon = name.lastIndex(of: ":"), !name[colon...].contains("/") { path = String(name[..<colon]) }
        if path.hasPrefix("hf.co/") { return "https://huggingface.co/" + path.dropFirst("hf.co/".count) }
        return "https://ollama.com/" + (path.contains("/") ? path : "library/" + path)
    }

    static func confirmCustomText(_ name: String, free: Int64?) -> String {
        var lines = [L("Do programu Ollama na tomto počítači sa stiahne model \(name).")]
        if let free { lines.append(L("Voľné miesto na disku: \(Translate.size(free)).")) }
        lines.append(L("Veľkosť, licenciu ani nároky na pamäť appka pri tomto modeli nepozná – overte si ich na stránke modelu."))
        return lines.joined(separator: "\n\n")
    }

    static func confirmCustom(_ name: String, free: Int64?) -> NSAlert {
        confirm(title: L("Stiahnuť model \(name)?"), text: confirmCustomText(name, free: free), url: modelPage(name))
    }

    /// „library/qwen3:8b“ vedie Ollama ako „qwen3:8b“; predpona sa preto zahodí ešte pred potvrdením a sťahovaním.
    static func stripLibrary(_ name: String) -> String {
        name.lowercased().hasPrefix("library/") ? String(name.dropFirst("library/".count)) : name
    }

    func downloadCustom(_ typed: String, free: Int64?) {
        guard !isBusy else { return }
        let name = Self.stripLibrary(typed)
        guard Self.validCustomName(name) else {
            message = (Self.invalidNameText, true)
            return notify()
        }
        NSApp.activate(ignoringOtherApps: true)
        guard Self.confirmCustom(name, free: free).runKeyed() == .alertFirstButtonReturn else { return }
        start(model: name, custom: true, ai: true)
    }

    private static func confirm(title: String, text: String, url: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        let link = NSTextField(labelWithAttributedString: NSAttributedString(string: url, attributes: [
            .link: URL(string: url)!, .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)]))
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
        start(model: name, ai: item.ai)
    }

    /// Po potvrdení: riadok v Prenosoch a požiadavka `pull` jadru. `custom`: model mimo katalógov; `ai`: po stiahnutí sa vyberie
    /// pre lokálne AI, ak ešte žiadny lokálny model vybraný nie je.
    func start(model name: String, custom: Bool = false, ai: Bool = false) {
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
                case "finished":
                    if ai { Self.select(name) }
                    self.end(L("Model \(name) je stiahnutý a overený."), failed: false, cancelled: false, adopt: ai ? name : nil)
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
        var request: [String: Any] = ["cmd": "pull", "model": name, "auto": Translate.autoOllama]
        if custom { request["custom"] = true }
        fresh.send(request)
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

    private func end(_ text: String, failed: Bool, cancelled: Bool, adopt: String? = nil) {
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
        refreshStatus(adopt: adopt)   // vybraný, ale už nenainštalovaný model nahradí ten stiahnutý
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

    // MARK: Nedokončené sťahovania

    static func unfinishedKeptText(_ kept: Int64) -> String {
        L("Celé súbory (\(Translate.size(kept))) ostávajú: Ollama beží a môže ich ešte potrebovať. Ukončite Ollamu alebo to skúste o hodinu.")
    }

    static func confirmUnfinished(size: Int64, kept: Int64 = 0) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = L("Zmazať nedokončené sťahovanie?")
        alert.informativeText = L("Uvoľní sa približne \(Translate.size(size)). Dokončené modely ostanú. Ďalšie sťahovanie sa začne od začiatku. Prídu o ne aj rozrobené sťahovania iných programov do tej istej Ollamy.")
        if kept > 0 { alert.informativeText += "\n\n" + unfinishedKeptText(kept) }
        alert.alertStyle = .warning
        alert.addButton(withTitle: L("Zmazať"))
        alert.addButton(withTitle: L("Zrušiť"))
        // Predvolené tlačidlo (Enter) je Zrušiť.
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[1].keyEquivalent = "\r"
        return alert
    }

    func deleteUnfinished(size: Int64, kept: Int64) {
        guard !isBusy else { return }
        NSApp.activate(ignoringOtherApps: true)
        guard Self.confirmUnfinished(size: size, kept: kept).runKeyed() == .alertFirstButtonReturn else { return }
        startUnfinishedRemoval()
    }

    /// Po potvrdení: jadro zoznam spočíta znova (veľkosť ani cesty z okna sa neposielajú).
    func startUnfinishedRemoval() {
        guard !isBusy else { return }
        message = nil
        guard let fresh = TranslateConnection() else {
            message = (L("Jadro prekladu sa nepodarilo spustiť: ") + L("Chýba súčasť aplikácie (rscc.py)."), true)
            return notify()
        }
        fresh.onEvent = { [weak self, weak fresh] event in
            guard let self, let fresh, self.removal === fresh else { return }
            switch event {
            case .unfinished(let ok, let freed, let kept, let text):
                var done = freed > 0 || kept == 0 ? [L("Nedokončené sťahovanie je zmazané (uvoľnené \(Translate.size(freed))).")] : []
                if kept > 0 { done.append(Self.unfinishedKeptText(kept)) }
                self.endRemoval(ok ? done.joined(separator: " ") : text, failed: !ok)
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
        removing = ""   // nezhoduje sa so žiadnym modelom, len blokuje ďalšie akcie
        fresh.send(["cmd": "unfinished_delete"])
        notify()
    }

    // MARK: Mazanie

    static func confirmRemoval(_ item: TranslateStatus.CatalogItem) -> NSAlert {
        confirmRemoval(name: item.installedAs ?? item.label, size: item.size ?? item.disk)
    }

    static func confirmRemoval(name: String, size: Int64?) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = L("Zmazať model \(name)?")
        alert.informativeText = size.map { L("Uvoľní sa približne \(Translate.size($0)). Prídu oň aj iné programy, ktoré používajú Ollamu; nabudúce by ho bolo treba stiahnuť znova.") }
            ?? L("Prídu oň aj iné programy, ktoré používajú Ollamu; nabudúce by ho bolo treba stiahnuť znova.")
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

    /// Model mimo katalógov („Ďalšie modely“).
    func removeOther(_ model: TranslateStatus.OtherModel) {
        guard !isBusy else { return }
        NSApp.activate(ignoringOtherApps: true)
        guard Self.confirmRemoval(name: model.name, size: model.size).runKeyed() == .alertFirstButtonReturn else { return }
        startRemoval(model: model.name, custom: true)
    }

    func startRemoval(model name: String, custom: Bool = false) {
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
                if ok { AIAPI.forgetLocalModel(name) }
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
        var request: [String: Any] = ["cmd": "remove", "model": name, "auto": Translate.autoOllama]
        if custom { request["custom"] = true }
        fresh.send(request)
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

/// Riadky katalógu modelov (spoločné pre preklad a lokálne AI): Stiahnuť (veľkosť) / Nainštalovaný + Zmazať… / priebeh so Zrušiť.
final class ModelCatalogView: NSStackView {
    private var actions: [ButtonAction] = []
    private var bar: (progress: NSProgressIndicator, label: NSTextField)?
    private(set) var shownBusy: String?

    static var busyKey: String? {
        let downloads = ModelDownloads.shared
        return downloads.current.map { "pull " + $0.model + ($0.cancelling ? " stop" : "") } ?? downloads.removing.map { "remove " + $0 }
    }

    func clear() {
        for old in arrangedSubviews { removeArrangedSubview(old); old.removeFromSuperview() }
        actions = []
        bar = nil
        shownBusy = Self.busyKey
        orientation = .vertical
        alignment = .leading
        spacing = 8
    }

    /// Položka katalógu; `facts` sú riadky pod názvom, `installed` = program Ollama na počítači je.
    func add(_ item: TranslateStatus.CatalogItem, recommended: Bool, facts: [String], status: TranslateStatus, installed: Bool) {
        let downloads = ModelDownloads.shared
        var title = item.label
        if recommended { title += "  · " + L("odporúčaný pre tento počítač") }
        let side = NSStackView()
        var below: NSView?
        if let current = downloads.current, current.model == item.pullName {
            below = progressRow(current)
        } else if item.installedAs != nil {
            let mark = NSTextField(labelWithString: "✓ " + L("Nainštalovaný"))
            mark.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            let remove = button(downloads.removing == item.installedAs ? L("Mažem…") : L("Zmazať…")) { downloads.remove(item) }
            remove.isEnabled = !downloads.isBusy && status.engineProblem == nil
            side.addArrangedSubview(mark)
            side.addArrangedSubview(remove)
        } else if item.pullName != nil {
            let get = button(L("Stiahnuť (\(Translate.size(item.disk)))")) { downloads.download(item, free: status.free) }
            get.isEnabled = !downloads.isBusy && installed && status.engineProblem == nil
            if !installed { get.toolTip = L("Najprv nainštalujte Ollamu.") }
            side.addArrangedSubview(get)
        }
        addRow(title, facts: facts, tip: item.pullName.map { "ollama pull " + $0 }, side: side, below: below)
    }

    /// Model mimo katalógov: nainštalovaný, dá sa zmazať; počas sťahovania vlastného modelu riadok s priebehom.
    func add(other model: TranslateStatus.OtherModel, status: TranslateStatus) {
        let downloads = ModelDownloads.shared
        let side = NSStackView()
        let remove = button(downloads.removing == model.name ? L("Mažem…") : L("Zmazať…")) { downloads.removeOther(model) }
        remove.isEnabled = !downloads.isBusy && status.engineProblem == nil
        side.addArrangedSubview(remove)
        addRow(model.name, facts: model.size.map { [Translate.size($0)] } ?? [], tip: nil, side: side)
    }

    func addDownloading(_ current: ModelDownloads.Current) {
        addRow(current.model, facts: [], tip: nil, side: NSStackView(), below: progressRow(current))
    }

    /// „Zmazať nedokončené sťahovanie (…)…“ – len keď nejaké je a nič práve nebeží.
    func addUnfinished(_ status: TranslateStatus) {
        let size = status.unfinished, kept = status.unfinishedKept
        guard size > 0 || kept > 0, !ModelDownloads.shared.isBusy else { return }
        guard size > 0 else {   // niet čo zmazať, ale treba povedať prečo
            let note = NSTextField(wrappingLabelWithString: ModelDownloads.unfinishedKeptText(kept))
            note.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            note.textColor = .secondaryLabelColor
            note.preferredMaxLayoutWidth = 410
            return addArrangedSubview(note)
        }
        addArrangedSubview(button(L("Zmazať nedokončené sťahovanie (\(Translate.size(size)))…")) { ModelDownloads.shared.deleteUnfinished(size: size, kept: kept) })
    }

    /// Priebeh má vlastný riadok na celú šírku: v úzkom stĺpci vpravo sa text orezával.
    private func progressRow(_ current: ModelDownloads.Current) -> NSView {
        let progress = NSProgressIndicator()
        progress.isIndeterminate = false
        progress.maxValue = 100
        progress.widthAnchor.constraint(equalToConstant: 120).isActive = true
        let label = NSTextField(labelWithString: "")
        label.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        label.textColor = .secondaryLabelColor
        bar = (progress, label)
        let cancel = button(L("Zrušiť")) { ModelDownloads.shared.cancel() }
        cancel.isEnabled = !current.cancelling
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        progress.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [progress, label, cancel])
        row.spacing = 8
        return row
    }

    private func addRow(_ title: String, facts: [String], tip: String?, side: NSStackView, below: NSView? = nil) {
        let head = NSTextField(wrappingLabelWithString: title)
        head.preferredMaxLayoutWidth = 270
        head.font = NSFont.boldSystemFont(ofSize: NSFont.smallSystemFontSize)
        let info = NSTextField(wrappingLabelWithString: facts.joined(separator: "\n"))
        info.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        info.textColor = .secondaryLabelColor
        info.preferredMaxLayoutWidth = 270
        info.isHidden = facts.isEmpty
        let texts = NSStackView(views: [head, info])
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 2
        texts.widthAnchor.constraint(equalToConstant: 275).isActive = true
        side.orientation = .vertical
        side.alignment = .trailing
        side.spacing = 4
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let line = NSStackView(views: [texts, spacer, side])
        line.alignment = .top
        line.spacing = 6
        line.widthAnchor.constraint(equalToConstant: 410).isActive = true
        texts.toolTip = tip
        guard let below else { return addArrangedSubview(line) }
        let both = NSStackView(views: [line, below])
        both.orientation = .vertical
        both.alignment = .leading
        both.spacing = 6
        addArrangedSubview(both)
    }

    func showProgress() {
        guard let bar, let current = ModelDownloads.shared.current else { return }
        bar.progress.doubleValue = Double(current.percent)
        bar.label.stringValue = current.cancelling ? L("Ruším…")
            : current.total > 0 ? "\(current.percent) % · " + L("\(Translate.size(current.done)) z \(Translate.size(current.total))") : L("Pripravujem…")
    }

    private func button(_ title: String, _ action: @escaping () -> Void) -> NSButton {
        let handler = ButtonAction(action)
        actions.append(handler)
        let button = NSButton(title: title, target: handler, action: #selector(ButtonAction.fire))
        button.bezelStyle = .rounded
        button.controlSize = .small
        return button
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
