import AppKit
import SwiftUI
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation, NSWindowDelegate, UNUserNotificationCenterDelegate {
    private var statusItem: NSStatusItem?
    private var transfers: TransfersWindowController?
    private var settings: SettingsWindowController?
    private let menu = NSMenu()
    private var jobs: [RsyncJob] = []
    private var jobItems: [UUID: NSMenuItem] = [:]
    private var commander: CommanderWindowController?
    private var flashText: String?
    private let jobsMenu = NSMenu()
    private var flashToken = 0
    private var tool: RsyncTool { RsyncTool.current }

    private static let speedPresets: [Double] = [0, 1, 5, 10, 25, 50, 100]

    // MARK: - Životný cyklus

    func applicationDidFinishLaunching(_ notification: Notification) {
        Preferences.applyAppearance()
        _ = RsyncTool.current // zistíme rsync hneď, skôr než sa začne čokoľvek asynchrónne
        buildMainMenu()

        menu.delegate = self
        applyMenuBarIcon()

        NSApp.servicesProvider = self
        Self.sweepTemporaryFiles()
        NSUpdateDynamicServices()

        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }

        // Spustenie appky rovno otvorí okno; do menu lišty sa stiahne až po jeho zatvorení.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.commander == nil else { return }
            self.openCommander(mode: nil, sources: [])
        }
    }

    // MARK: - Ikona v menu lište, Dock

    private func applyMenuBarIcon() {
        if Preferences.showMenuBarIcon {
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                if let button = item.button {
                    let image = Icons.statusItem()
                    image.accessibilityDescription = "Rsync Commander"
                    button.image = image
                    button.imagePosition = .imageLeading
                    button.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize(for: .small) + 1, weight: .regular)
                }
                item.menu = menu
                statusItem = item
            }
        } else if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
        updateStatus()
        refreshPolicy()
    }

    /// S ikonou v lište je appka v Docku len kým má otvorené okno; bez nej stále.
    private func refreshPolicy() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let windows = [self.commander?.window, self.transfers?.window, self.settings?.window]
            let anyVisible = windows.contains { $0?.isVisible == true }
            let wanted: NSApplication.ActivationPolicy = (!Preferences.showMenuBarIcon || anyVisible) ? .regular : .accessory
            if NSApp.activationPolicy() != wanted { NSApp.setActivationPolicy(wanted) }
        }
    }

    @objc private func showTransfers() {
        showTransfers(activate: true)
    }

    private func showTransfers(activate: Bool) {
        if transfers == nil {
            let controller = TransfersWindowController()
            controller.jobs = { [weak self] in self?.jobs ?? [] }
            controller.menuFor = { [weak self] job in self?.submenu(for: job) ?? NSMenu() }
            controller.onRemove = { [weak self] job in self?.remove(job) }
            controller.onClose = { [weak self] in self?.refreshPolicy() }
            transfers = controller
        }
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        transfers?.show(activate: activate)
    }

    @objc private func showSettings() {
        if settings == nil {
            let controller = SettingsWindowController()
            controller.onMenuBarIconChange = { [weak self] in self?.applyMenuBarIcon() }
            controller.onLanguageChange = { [weak self] code in self?.applyLanguage(code) }
            controller.onClose = { [weak self] in self?.refreshPolicy() }
            settings = controller
        }
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        settings?.show()
    }

    private func remove(_ job: RsyncJob) {
        jobs.removeAll { $0 === job }
        updateStatus()
        transfers?.reload()
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Zdieľané ssh spojenia by inak ostali otvorené ešte 10 minút.
        SSH.closeConnections()
    }

    /// Zmaže zvyšky po minulých behoch v dočasnom priečinku: skripty pre Terminál, zoznamy pre rsync
    /// a sokety procesov, ktoré už nebežia.
    private static func sweepTemporaryFiles() {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory
        let prefixes = ["rsc-", "rsynccommander-", "rsyncfinder-", "rsync-commander-install"]
        DispatchQueue.global(qos: .utility).async {
            for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
            where prefixes.contains(where: { name.hasPrefix($0) }) {
                let url = dir.appendingPathComponent(name)
                if name.hasPrefix("rsc-ask-"), name.hasSuffix(".sock") {
                    // Soket živého procesu (aj tohto) nechávame.
                    if let pid = Int32(name.dropFirst(8).dropLast(5)), kill(pid, 0) == 0 { continue }
                } else if let date = (try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date,
                          Date().timeIntervalSince(date) < 86_400 {
                    continue
                }
                try? fm.removeItem(at: url)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let active = jobs.filter { $0.state.isActive }
        guard !active.isEmpty else { return .terminateNow }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("Prebieha \(active.count == 1 ? L("prenos") : L("\(active.count) prenosov"))")
        alert.informativeText = L("Ukončením sa prebiehajúce úlohy zrušia. Neskôr sa dajú spustiť znova a rsync naviaže tam, kde skončil.")
        alert.addButton(withTitle: L("Ukončiť a zrušiť úlohy"))
        alert.addButton(withTitle: L("Nechať bežať"))
        guard alert.runKeyed() == .alertFirstButtonReturn else { return .terminateCancel }
        active.forEach { $0.cancel() }
        return .terminateNow
    }

    /// Súbory pustené na appku alebo `open -a "Rsync Commander" <cesty>`.
    func application(_ application: NSApplication, open urls: [URL]) {
        let paths = urls.filter { $0.isFileURL }.map { $0.path }
        if !paths.isEmpty { openCommander(mode: nil, sources: paths) }
    }

    // MARK: - Služba Findera (kontextové menu)

    @objc func runService(_ pboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let urls = pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        let paths = urls.map { $0.path }
        guard !paths.isEmpty else {
            error.pointee = L("Neboli vybrané žiadne súbory.") as NSString
            return
        }
        openCommander(mode: JobMode(rawValue: userData), sources: paths)
    }

    // MARK: - Dvojpanelové okno

    @objc private func openWindowFromMenu() {
        openCommander(mode: nil, sources: [])
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openCommander(mode: nil, sources: [])
        return false
    }

    private func openCommander(mode: JobMode?, sources: [String]) {
        if commander == nil {
            let controller = CommanderWindowController()
            controller.onStart = { [weak self] options in self?.confirmAndStart(options) ?? false }
            controller.onClose = { [weak self] in self?.refreshPolicy() }
            controller.onShowTransfers = { [weak self] in self?.showTransfers(activate: true) }
            controller.jobs = { [weak self] in self?.jobs ?? [] }
            commander = controller
            if let job = jobs.first(where: { $0.state.isActive }) ?? jobs.first {
                controller.follow(job)
            }
        }
        commander?.show(sources: sources, mode: mode)
    }

    /// Pri deštruktívnych režimoch sa najprv opýta. Vráti true, ak sa úloha spustila.
    private func confirmAndStart(_ original: JobOptions) -> Bool {
        var options = original
        options.destination = options.destination.trimmingCharacters(in: .whitespaces)
        let what = options.contentsOnly
            ? L("obsah priečinka „\(options.sources.first ?? "")“")
            : (options.sources.count == 1
                ? "„\((options.sources[0] as NSString).lastPathComponent)“"
                : L("\(options.sources.count) položiek"))

        if options.mode == .mirror && !options.dryRun {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = L("Zrkadlenie maže súbory v cieli")
            alert.informativeText = options.contentsOnly
                ? L("Priečinok „\(options.destination)“ sa stane presnou kópiou priečinka „\(options.sources.first ?? "")“. Všetko, čo je v cieli navyše, sa ZMAŽE. Nedá sa to vrátiť.")
                : L("Do „\(options.destination)“ sa zrkadlí \(what). V rovnomenných priečinkoch v cieli sa ZMAŽE všetko, čo nie je v zdroji. Nedá sa to vrátiť.")
            alert.addButton(withTitle: L("Najprv skúška nanečisto"))
            alert.addButton(withTitle: L("Zrkadliť"))
            alert.addButton(withTitle: L("Zrušiť"))
            switch alert.runKeyed() {
            case .alertFirstButtonReturn: options.dryRun = true
            case .alertSecondButtonReturn: break
            default: return false
            }
        } else if options.mode == .move && !options.dryRun {
            let alert = NSAlert()
            alert.messageText = L("Presunúť \(what)?")
            alert.informativeText = L("Cieľ: \(options.destination)\n\n") + (options.verifyAfter
                ? L("Zdroj sa zmaže až po úspešnom overení kontrolnými súčtami.")
                : L("Overenie je vypnuté – zdrojové súbory sa mažú hneď po prenesení."))
            alert.addButton(withTitle: L("Presunúť"))
            alert.addButton(withTitle: L("Zrušiť"))
            guard alert.runKeyed() == .alertFirstButtonReturn else { return false }
        }

        Preferences.save(options)
        guard OverwriteCheck.applies(to: options) else {
            start(options)
            return true
        }
        // Najprv zistíme, čo by sa v cieli prepísalo; prenos sa spustí až po odpovedi.
        commander?.showStatus(L("Kontrolujem, čo už v cieli je…"))
        OverwriteCheck.run(options) { [weak self] result in
            guard let self else { return }
            // Pri kopírovaní, kde už v cieli všetko je, to povieme rovno – inak by to vyzeralo, že sa nič nestalo.
            if let result, result.nothingToDo, options.mode == .copy {
                self.commander?.showStatus(L("V cieli už všetko je – nebolo čo kopírovať."))
                NSApp.activate(ignoringOtherApps: true)
                let alert = NSAlert()
                alert.messageText = L("V cieli už všetko je")
                alert.informativeText = L("Všetky súbory z výberu sú v cieli „\(options.destination)“ s rovnakou veľkosťou aj časom zmeny, preto sa nič nekopíruje a nie je ani čo prepísať.\n\nAk chcete istotu, že sa zhoduje aj obsah, dajte ho overiť kontrolnými súčtami.")
                alert.addButton(withTitle: "OK")
                alert.addButton(withTitle: L("Overiť obsah"))
                if alert.runKeyed() == .alertSecondButtonReturn {
                    var verify = options
                    verify.mode = .verify
                    self.start(verify)
                }
                return
            }
            guard let result, !result.conflicts.isEmpty else {
                self.start(options)
                return
            }
            // K odlišným súborom ešte zistíme veľkosti na oboch stranách, aby bolo vidno, čo sa čím prepíše.
            OverwriteCheck.details(result, options: options) { [weak self] target, source in
                guard let self else { return }
                var final = options
                guard let skipped = OverwriteCheck.askEach(result, options: options, target: target, source: source) else {
                    self.commander?.showStatus(L("Prenos zrušený – nič sa nezmenilo."))
                    return
                }
                // Preskočené súbory sa z prenosu (aj z overenia) vynechajú.
                if !skipped.isEmpty { final.skipListPath = OverwriteCheck.writeExcludes(skipped) }
                self.start(final)
            }
        }
        return true
    }

    private func start(_ options: JobOptions) {
        let job = RsyncJob(options: options, tool: tool)
        job.onUpdate = { [weak self] job in self?.jobUpdated(job) }
        job.onFinish = { [weak self] job in self?.jobFinished(job) }
        job.onOutput = { [weak self] job, text in self?.commander?.jobOutput(job, text) }
        let busy = jobs.contains { $0.state == .running || $0.state == .paused }
        jobs.insert(job, at: 0)
        if Preferences.queueTransfers && busy {
            job.markQueued()
        } else {
            launch(job)
        }
        updateStatus()
        commander?.jobChanged(job)
        transfers?.reload()
        // Bez ikony v lište je okno prenosov jediné miesto, kde vidno priebeh po zatvorení panelov.
        if !Preferences.showMenuBarIcon { showTransfers(activate: false) }
    }

    private func launch(_ job: RsyncJob) {
        commander?.follow(job)
        job.start()
        if job.options.openTerminal || job.options.dryRun {
            openTerminal(for: job)
        }
    }

    /// Keď nič nebeží, spustí najstaršiu úlohu čakajúcu vo fronte.
    private func startNextQueued() {
        guard !jobs.contains(where: { $0.state == .running || $0.state == .paused }),
              let next = jobs.last(where: { $0.state == .queued }) else { return }
        launch(next)
        updateStatus()
        transfers?.reload()
    }

    @objc private func startNow(_ sender: NSMenuItem) {
        guard let job = sender.representedObject as? RsyncJob, job.state == .queued else { return }
        launch(job)
        updateStatus()
        transfers?.reload()
    }

    // MARK: - Stav úloh

    private func jobUpdated(_ job: RsyncJob) {
        if let item = jobItems[job.id] {
            item.title = menuTitle(for: job)
        }
        transfers?.update(job)
        updateStatus()
        commander?.jobChanged(job)
    }

    private func jobFinished(_ job: RsyncJob) {
        transfers?.update(job)
        updateStatus()
        commander?.jobChanged(job)
        switch job.state {
        case .succeeded:
            if job.options.mode == .verify {
                showVerifyResult(job)
            } else {
                flash("✓")
                notify(title: job.options.shortTitle, body: job.statusText)
            }
        case .failed(let message):
            flash("✗")
            notify(title: L("Rsync zlyhal"), body: message)
            showFailure(job, message: message)
        default:
            break
        }
        startNextQueued()
    }

    private func updateStatus() {
        let active = jobs.filter { $0.state.isActive }
        let knownPercents = active.compactMap { $0.percent }
        NSApp.dockTile.badgeLabel = active.isEmpty ? nil
            : (knownPercents.isEmpty ? "…" : "\(knownPercents.reduce(0, +) / knownPercents.count)%")
        guard let button = statusItem?.button else { return }
        var text = ""
        if active.count == 1, let job = active.first {
            if job.state == .paused {
                text = "⏸" + (job.percent.map { " \($0)%" } ?? "")
            } else if let percent = job.percent {
                text = "\(percent)%" + (job.speed.isEmpty ? "" : " \(job.speed)")
            } else {
                text = job.phase == .verify ? L("overujem…") : "…"
            }
        } else if active.count > 1 {
            let known = active.compactMap { $0.percent }
            let avg = known.isEmpty ? "" : " \(known.reduce(0, +) / known.count)%"
            text = "\(active.count)×\(avg)"
        } else if let flashText {
            text = flashText
        }
        button.title = text.isEmpty ? "" : " " + text
        button.toolTip = active.first.map { "\($0.options.shortTitle)\n\($0.statusText)\n\($0.currentFile)" } ?? "Rsync Commander"
    }

    private func flash(_ text: String) {
        flashText = text
        flashToken += 1
        let token = flashToken
        updateStatus()
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, self.flashToken == token else { return }
            self.flashText = nil
            self.updateStatus()
        }
    }

    // MARK: - Menu v lište

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === jobsMenu {
            fillJobsMenu()
            return
        }
        menu.removeAllItems()
        jobItems.removeAll()

        menu.addItem(item(L("Otvoriť okno s panelmi…"), #selector(openWindowFromMenu)))
        menu.addItem(item(L("Prenosy…"), #selector(showTransfers as () -> Void)))
        let saved = SavedJobs.all
        if !saved.isEmpty {
            let entry = NSMenuItem(title: L("Uložené úlohy"), action: nil, keyEquivalent: "")
            let sub = NSMenu()
            saved.forEach { sub.addItem(savedJobItem($0)) }
            entry.submenu = sub
            menu.addItem(entry)
        }
        menu.addItem(.separator())

        if jobs.isEmpty {
            let empty = NSMenuItem(title: L("Žiadne úlohy"), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        for job in jobs {
            let entry = NSMenuItem(title: menuTitle(for: job), action: nil, keyEquivalent: "")
            entry.submenu = submenu(for: job)
            menu.addItem(entry)
            jobItems[job.id] = entry
        }

        menu.addItem(.separator())
        if jobs.contains(where: { !$0.state.isActive }) {
            menu.addItem(item(L("Vymazať dokončené zo zoznamu"), #selector(clearFinished)))
        }
        menu.addItem(item(L("Otvoriť priečinok s logmi"), #selector(openLogsFolder)))
        menu.addItem(item(L("Nastavenia…"), #selector(showSettings)))
        menu.addItem(languageMenuItem())
        menu.addItem(item(L("Návod…"), #selector(openHelp)))
        menu.addItem(.separator())
        let info = NSMenuItem(title: "rsync \(tool.version) – \(tool.path)", action: nil, keyEquivalent: "")
        info.isEnabled = false
        menu.addItem(info)
        if !tool.isModern {
            menu.addItem(item(L("Nainštalovať novší rsync…"), #selector(installRsync)))
        }
        menu.addItem(NSMenuItem(title: L("Ukončiť Rsync Commander"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func menuTitle(for job: RsyncJob) -> String {
        "\(job.options.shortTitle)   —   \(job.statusText)"
    }

    private func submenu(for job: RsyncJob) -> NSMenu {
        let sub = NSMenu()
        if job.state == .queued {
            sub.addItem(item(L("Spustiť hneď"), #selector(startNow(_:)), job))
            sub.addItem(.separator())
        } else if job.state.isActive {
            sub.addItem(item(job.state == .paused ? L("Pokračovať") : L("Pozastaviť"), #selector(togglePause(_:)), job))

            let speedItem = NSMenuItem(title: L("Limit rýchlosti"), action: nil, keyEquivalent: "")
            let speedMenu = NSMenu()
            for preset in Self.speedPresets {
                let title = preset == 0 ? L("Bez limitu") : "\(Int(preset)) MB/s"
                let entry = item(title, #selector(setSpeed(_:)), job)
                entry.tag = Int(preset)
                entry.state = job.speedLimitMB == preset ? .on : .off
                speedMenu.addItem(entry)
            }
            if !Self.speedPresets.contains(job.speedLimitMB) {
                let custom = NSMenuItem(title: "\(job.speedLimitMB) MB/s", action: nil, keyEquivalent: "")
                custom.state = .on
                speedMenu.addItem(custom)
            }
            speedItem.submenu = speedMenu
            sub.addItem(speedItem)
            sub.addItem(.separator())
        }
        sub.addItem(item(L("Zobraziť priebeh v Termináli"), #selector(showInTerminal(_:)), job))
        sub.addItem(item(L("Otvoriť log"), #selector(openLog(_:)), job))
        if !RsyncCommand.isRemote(job.options.destination) {
            sub.addItem(item(L("Ukázať cieľ vo Finderi"), #selector(revealDestination(_:)), job))
        }
        sub.addItem(.separator())
        if job.state.isActive {
            sub.addItem(item(L("Zrušiť úlohu"), #selector(cancelJob(_:)), job))
        } else {
            sub.addItem(item(L("Odstrániť zo zoznamu"), #selector(removeJob(_:)), job))
        }
        return sub
    }

    private func item(_ title: String, _ action: Selector, _ job: RsyncJob? = nil) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
        entry.target = self
        entry.representedObject = job
        return entry
    }

    @objc private func togglePause(_ sender: NSMenuItem) {
        (sender.representedObject as? RsyncJob)?.togglePause()
    }

    @objc private func setSpeed(_ sender: NSMenuItem) {
        (sender.representedObject as? RsyncJob)?.setSpeedLimit(Double(sender.tag))
    }

    @objc private func cancelJob(_ sender: NSMenuItem) {
        (sender.representedObject as? RsyncJob)?.cancel()
    }

    @objc private func removeJob(_ sender: NSMenuItem) {
        guard let job = sender.representedObject as? RsyncJob else { return }
        remove(job)
    }

    @objc private func clearFinished() {
        jobs.removeAll { !$0.state.isActive }
        updateStatus()
        transfers?.reload()
    }

    @objc private func showInTerminal(_ sender: NSMenuItem) {
        if let job = sender.representedObject as? RsyncJob { openTerminal(for: job) }
    }

    @objc private func openLog(_ sender: NSMenuItem) {
        if let job = sender.representedObject as? RsyncJob { NSWorkspace.shared.open(job.logURL) }
    }

    @objc private func revealDestination(_ sender: NSMenuItem) {
        guard let job = sender.representedObject as? RsyncJob else { return }
        let dest = RsyncCommand.normalizedDestination(job.options.destination)
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: dest)
    }

    // MARK: - Jazyk

    private func languageMenuItem() -> NSMenuItem {
        let entry = NSMenuItem(title: "Jazyk / Language", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for (code, title) in [("system", L("Podľa systému")), ("sk", "Slovenčina"), ("en", "English")] {
            let option = NSMenuItem(title: title, action: #selector(setLanguage(_:)), keyEquivalent: "")
            option.target = self
            option.representedObject = code
            option.state = Lang.setting == code ? .on : .off
            sub.addItem(option)
        }
        entry.submenu = sub
        return entry
    }

    @objc private func setLanguage(_ sender: NSMenuItem) {
        guard let code = sender.representedObject as? String else { return }
        applyLanguage(code)
    }

    private func applyLanguage(_ code: String) {
        guard code != Lang.setting else { return }
        Lang.setting = code
        buildMainMenu()
        // Okná sa postavia nanovo, aby sa preložili všetky ich texty.
        let commanderVisible = commander?.window.isVisible ?? false
        let transfersVisible = transfers?.window.isVisible ?? false
        let settingsVisible = settings?.window.isVisible ?? false
        commander?.window.close()
        transfers?.window.close()
        settings?.window.close()
        commander = nil
        transfers = nil
        settings = nil
        if commanderVisible { openCommander(mode: nil, sources: []) }
        if transfersVisible { showTransfers(activate: false) }
        if settingsVisible { showSettings() }
    }

    @objc private func openHelp() {
        NSWorkspace.shared.open(Help.url)
    }

    @objc private func installRsync() {
        RsyncInstaller.prompt()
    }

    @objc private func openLogsFolder() {
        let dir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/RsyncCommander", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    // MARK: - Terminál

    /// Otvorí okno Terminálu, ktoré naživo sleduje log úlohy. Samotný rsync beží v appke,
    /// takže zatvorenie okna prenos nepreruší.
    private func openTerminal(for job: RsyncJob) {
        let log = RsyncCommand.shellQuote(job.logURL.path)
        let done = RsyncCommand.shellQuote(job.doneURL.path)
        let script = """
        #!/bin/zsh
        rm -f -- "$0"
        clear
        printf '\\033]0;%s\\007' \(RsyncCommand.shellQuote(job.options.shortTitle))
        echo \(RsyncCommand.shellQuote(L("Náhľad priebehu – Ctrl-C alebo zatvorenie okna prenos NEPRERUŠÍ (úlohu zrušíte z ikony v menu lište).")))
        echo
        tail -n +1 -f \(log) &
        TAIL=$!
        trap 'kill $TAIL 2>/dev/null; exit 0' INT TERM HUP
        while [ ! -e \(done) ]; do sleep 0.5; done
        sleep 1
        kill $TAIL 2>/dev/null
        echo
        """
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("rsynccommander-\(job.id.uuidString.prefix(8)).command")
        do {
            try script.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        } catch {
            NSWorkspace.shared.open(job.logURL)
            return
        }
        let terminal = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        NSWorkspace.shared.open([url], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: - Výsledky

    private func showVerifyResult(_ job: RsyncJob) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        if job.differences.isEmpty {
            alert.messageText = L("Zdroj a cieľ sa zhodujú")
            alert.informativeText = L("Kontrolné súčty všetkých súborov sedia.\n\n\(job.options.shortTitle)")
            alert.addButton(withTitle: "OK")
            alert.runKeyed()
            return
        }
        alert.alertStyle = .warning
        alert.messageText = L("Nájdených rozdielov: \(job.differences.count)")
        var list = job.differences.prefix(15).joined(separator: "\n")
        if job.differences.count > 15 { list += L("\n… a ďalších \(job.differences.count - 15)") }
        alert.informativeText = L("Tieto položky v cieli chýbajú alebo sa líšia (> súbor by sa preniesol, *deleting je v cieli navyše):\n\n\(list)")
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: L("Otvoriť log"))
        if alert.runKeyed() == .alertSecondButtonReturn {
            NSWorkspace.shared.open(job.logURL)
        }
    }

    private func showFailure(_ job: RsyncJob, message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = L("Úloha zlyhala")
        var text = "\(job.options.shortTitle)\n\n\(message)"
        let errors = job.errorLines.suffix(5)
        if !errors.isEmpty { text += "\n\n" + errors.joined(separator: "\n") }
        if !job.differences.isEmpty {
            text += "\n\n" + job.differences.prefix(10).joined(separator: "\n")
        }
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: L("Otvoriť log"))
        if alert.runKeyed() == .alertSecondButtonReturn {
            NSWorkspace.shared.open(job.logURL)
        }
    }

    private func notify(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    // MARK: - Uložené úlohy

    private func savedJobItem(_ job: SavedJob) -> NSMenuItem {
        let entry = NSMenuItem(title: job.name, action: #selector(runSavedJob(_:)), keyEquivalent: "")
        entry.target = self
        entry.representedObject = job.id.uuidString
        entry.toolTip = SavedJobs.summary(job.options)
        return entry
    }

    private func fillJobsMenu() {
        jobsMenu.removeAllItems()
        jobsMenu.addItem(command(L("Uložiť ako úlohu…"), .saveJob, "s"))
        jobsMenu.addItem(command(L("Spravovať úlohy…"), .manageJobs))
        jobsMenu.addItem(.separator())
        jobsMenu.addItem(command(L("Pozastaviť alebo pokračovať v prenose"), .pauseJob, "p"))
        jobsMenu.addItem(command(L("Zrušiť prenos"), .cancelJob, "."))
        let saved = SavedJobs.all
        if !saved.isEmpty { jobsMenu.addItem(.separator()) }
        saved.forEach { jobsMenu.addItem(savedJobItem($0)) }
    }

    @objc private func runSavedJob(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let job = SavedJobs.all.first(where: { $0.id.uuidString == id }) else { return }
        // Potvrdenie sa ukazuje nad oknom s panelmi, preto ho najprv otvoríme.
        openCommander(mode: nil, sources: [])
        commander?.runSaved(job)
    }

    // MARK: - Hlavné menu

    private func command(_ title: String, _ command: WindowCommand, _ key: String = "",
                         _ modifiers: NSEvent.ModifierFlags = [.command]) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: #selector(windowCommand(_:)), keyEquivalent: key)
        entry.keyEquivalentModifierMask = modifiers
        entry.target = self
        entry.tag = command.rawValue
        return entry
    }

    /// ⌘W zavrie kartu panela; ak má panel len jednu kartu alebo je vpredu iné okno, zavrie okno.
    @objc private func closeTabOrWindow() {
        if let commander, commander.window.isKeyWindow, commander.window.attachedSheet == nil, commander.closeTab() {
            return
        }
        NSApp.keyWindow?.performClose(nil)
    }

    @objc private func windowCommand(_ sender: NSMenuItem) {
        guard let command = WindowCommand(rawValue: sender.tag) else { return }
        commander?.perform(command)
    }

    /// Príkazy panelov majú zmysel len vtedy, keď je okno s panelmi vpredu a nič ho neprekrýva.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard menuItem.action == #selector(windowCommand(_:)) else { return true }
        guard let window = commander?.window else { return false }
        if menuItem.tag == WindowCommand.pauseJob.rawValue || menuItem.tag == WindowCommand.cancelJob.rawValue {
            guard commander?.hasControllableJob == true else { return false }
        }
        if menuItem.tag == WindowCommand.toggleHidden.rawValue {
            menuItem.state = commander?.showsHidden == true ? .on : .off
        }
        return window.isKeyWindow && window.attachedSheet == nil
    }

    private func buildMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        let settingsItem = NSMenuItem(title: L("Nastavenia…"), action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(languageMenuItem())
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: L("Ukončiť Rsync Commander"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: L("Úpravy"))
        edit.addItem(NSMenuItem(title: L("Späť"), action: Selector(("undo:")), keyEquivalent: "z"))
        edit.addItem(.separator())
        edit.addItem(NSMenuItem(title: L("Vystrihnúť"), action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        edit.addItem(NSMenuItem(title: L("Kopírovať"), action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        edit.addItem(NSMenuItem(title: L("Vložiť"), action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        let pasteMove = NSMenuItem(title: L("Presunúť sem"), action: #selector(PaneTableView.pasteAndMove(_:)), keyEquivalent: "v")
        pasteMove.keyEquivalentModifierMask = [.command, .option]
        edit.addItem(pasteMove)
        edit.addItem(NSMenuItem(title: L("Vybrať všetko"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editItem.submenu = edit
        main.addItem(editItem)

        let paneItem = NSMenuItem()
        let paneMenu = NSMenu(title: L("Panel"))
        paneMenu.addItem(command(L("Filtrovať názvy"), .filter, "f"))
        paneMenu.addItem(command(L("Zobraziť skryté súbory"), .toggleHidden, ".", [.command, .shift]))
        paneMenu.addItem(.separator())
        paneMenu.addItem(command(L("Predošlý priečinok"), .back, "["))
        paneMenu.addItem(command(L("Nasledujúci priečinok"), .forward, "]"))
        paneMenu.addItem(.separator())
        paneMenu.addItem(command(L("Nová karta"), .newTab, "t"))
        paneMenu.addItem(command(L("Ďalšia karta"), .nextTab, "\t", [.control]))
        paneMenu.addItem(command(L("Predošlá karta"), .previousTab, "\t", [.control, .shift]))
        let close = NSMenuItem(title: L("Zavrieť kartu alebo okno"), action: #selector(closeTabOrWindow), keyEquivalent: "w")
        close.target = self
        paneMenu.addItem(close)
        paneItem.submenu = paneMenu

        let toolsItem = NSMenuItem()
        let toolsMenu = NSMenu(title: L("Nástroje"))
        toolsMenu.addItem(command(L("Porovnať priečinky…"), .compare, "d"))
        toolsMenu.addItem(command(L("Hľadať súbory…"), .search, "f", [.command, .shift]))
        toolsMenu.addItem(command(L("Hromadne premenovať…"), .multiRename, "r", [.command, .shift]))
        toolsMenu.addItem(command(L("Spočítať veľkosť priečinkov"), .folderSizes, "i", [.command, .option]))
        toolsMenu.addItem(.separator())
        toolsMenu.addItem(command(L("Otvoriť Terminál v tomto priečinku"), .terminal, "t", [.command, .option]))
        toolsItem.submenu = toolsMenu
        main.addItem(paneItem)
        main.addItem(toolsItem)

        let jobsItem = NSMenuItem()
        jobsMenu.title = L("Úlohy")
        jobsMenu.delegate = self
        fillJobsMenu()
        jobsItem.submenu = jobsMenu
        main.addItem(jobsItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: L("Okno"))
        let panes = NSMenuItem(title: L("Okno s panelmi"), action: #selector(openWindowFromMenu), keyEquivalent: "1")
        panes.target = self
        windowMenu.addItem(panes)
        let transfersItem = NSMenuItem(title: L("Prenosy"), action: #selector(showTransfers as () -> Void), keyEquivalent: "2")
        transfersItem.target = self
        windowMenu.addItem(transfersItem)
        windowItem.submenu = windowMenu
        main.addItem(windowItem)

        let helpItem = NSMenuItem()
        let helpMenu = NSMenu(title: L("Pomocník"))
        let guide = NSMenuItem(title: L("Návod…"), action: #selector(openHelp), keyEquivalent: "?")
        guide.target = self
        helpMenu.addItem(guide)
        helpItem.submenu = helpMenu
        main.addItem(helpItem)

        NSApp.mainMenu = main
        NSApp.helpMenu = helpMenu
    }
}
