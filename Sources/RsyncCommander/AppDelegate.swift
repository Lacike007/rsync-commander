// Len macOS: tento súbor potrebuje AppKit. Na Linuxe sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import AppKit
import SwiftUI
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation, NSWindowDelegate, UNUserNotificationCenterDelegate {
    private var statusItem: NSStatusItem?
    private var scheduleEditor: ScheduleEditor?
    private var transfers: TransfersWindowController?
    private var settings: SettingsWindowController?
    private var aiMenuRef: NSMenu?
    private var aiSettingsItemRef: NSMenuItem?
    private var glossaryItemRef: NSMenuItem?
    private let menu = NSMenu()
    private(set) var jobs: [RsyncJob] = []
    private var jobItems: [UUID: NSMenuItem] = [:]
    private var commander: CommanderWindowController?
    private var flashText: String?
    private let jobsMenu = NSMenu()
    private var flashToken = 0
    private var tool: RsyncTool { RsyncTool.current }

    private static let speedPresets: [Double] = [0, 1, 5, 10, 25, 50, 100]

    // MARK: - Životný cyklus

    /// „Ukázať vo Finderi“ z iných aplikácií, keď je appka nastavená ako prehliadač súborov (NSFileViewer):
    /// AppKit pošle udalosť „ukáž položky“ (misc/mvis) – otvorí sa ich priečinok s položkami označenými.
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(revealEvent(_:reply:)),
                                                     forEventClass: AEEventClass(kAEMiscStandards), andEventID: AEEventID(kAEMakeObjectsVisible))
    }

    @objc private func revealEvent(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let direct = event.paramDescriptor(forKeyword: keyDirectObject) else { return }
        var paths: [String] = []
        let items = direct.numberOfItems > 0 ? (1...direct.numberOfItems).compactMap { direct.atIndex($0) } : [direct]
        for item in items {
            if let url = item.coerce(toDescriptorType: typeFileURL)?.fileURLValue { paths.append(url.path) }
        }
        if !paths.isEmpty { openCommander(mode: nil, sources: paths) }
    }

    /// Appka sa spustila so súbormi alebo priečinkom (Finder, `open -a`): tipy na začiatok sa nezobrazia.
    var openedWithFiles = CommandLine.arguments.dropFirst().contains { !$0.hasPrefix("-") && FileManager.default.fileExists(atPath: $0) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        ToolMinimums.load()   // najnižšie bezpečné verzie z podpísaného manifestu, uloženého pri poslednej kontrole (podpis sa overí znova)
        TimeMachine.startWatching()
        RsyncJob.cleanupInBackground = true
        Preferences.applyAppearance()
        _ = RsyncTool.current // zistíme rsync hneď, skôr než sa začne čokoľvek asynchrónne
        buildMainMenu()
        NotificationCenter.default.addObserver(self, selector: #selector(showAISettings), name: AI.showSettings, object: nil)
        NotificationCenter.default.addObserver(forName: Features.changed, object: nil, queue: .main) { [weak self] _ in self?.applyFeatureVisibility() }

        menu.delegate = self
        applyMenuBarIcon()

        NSApp.servicesProvider = self
        Self.sweepTemporaryFiles()
        NSUpdateDynamicServices()

        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }

        // Spustenie appky rovno otvorí okno; do menu lišty sa stiahne až po jeho zatvorení.
        // Spustenie po prihlásení (kvôli zálohám na disk) ostane na pozadí.
        let atLogin = LoginStart.launchedByLogin(NSAppleEventManager.shared().currentAppleEvent)
        DispatchQueue.main.async { [weak self] in
            guard let self, self.commander == nil else { return }
            if atLogin && !self.openedWithFiles {
                if !Preferences.showMenuBarIcon {
                    self.openCommander(mode: nil, sources: [])
                    self.commander?.window.miniaturize(nil)
                }
                return
            }
            self.openCommander(mode: nil, sources: [])
        }
        // Až keď okno stojí, aby prípadná ponuka novej verzie neprišla skôr než appka sama.
        // Prehľad nástrojov (len pri prvom spustení) je obyčajné okno: ponuka novej verzie sa môže ukázať nad ním, obe sa dajú ovládať.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            Cloud.refreshStoragesIfOutdated()   // úložiská zo staršej verzie v ponuke priečinkov (na pozadí, bez okna)
            // Potichu na pozadí: raz za deň podpísaný zoznam najnižších verzií nástrojov, raz za 7 dní (len ak to používateľ zapol) novšie verzie.
            DispatchQueue.main.asyncAfter(deadline: .now() + 18) { ToolLatest.runAtLaunch() }
            // Úvodné okná cez ModalQueue: naplánovaný prenos, ktorý medzitým beží, ukazuje priebeh ďalej.
            ModalQueue.run {
                // Po prihlásení žiadne úvodné okná – ukážu sa pri bežnom spustení.
                if atLogin {
                    Tips.noteSkippedStart()
                    UpdateCheck.checkAtLaunch()
                    return
                }
                // Tipy na začiatok / „Čo je nové“ idú ako prvé (nie pri otvorení so súbormi); ostatné okná až po nich.
                if let self { if self.openedWithFiles { Tips.noteSkippedStart() } else { Tips.showAtStartup() } }
                self?.askAboutBackgroundOnce()
                Dependencies.checkAtFirstLaunch()
                UpdateCheck.checkAtLaunch()
                Tips.openDeferredFeatures()   // „Vybrať funkcie…“ z poslednej karty tipov: až po ostatných úvodných oknách
            }
        }
        // Naplánované prenosy: appka ich spúšťa sama, kým beží.
        let scheduler = TransferScheduler.shared
        // Pri naplánovanom prenose nikto nemusí sedieť pri počítači: bez otázky, „Opýtať sa“ = spustiť hneď.
        scheduler.start = { [weak self] options in
            self?.start(options, choice: Preferences.whenBusy == .queue ? .queue : .now)
        }
        scheduler.notify = { [weak self] title, body in self?.notify(title: title, body: body) }
        NotificationCenter.default.addObserver(forName: ShredTasks.changed, object: nil, queue: .main) { [weak self] _ in
            self?.updateStatus()
            // Odložené odpojenie sieťového disku čakalo aj na úlohy mimo prenosov (MKV, rýchle akcie, prepisovanie).
            NetworkMountTracker.shared.transfersChanged()
        }
        scheduler.changed = { [weak self] in
            self?.transfers?.reload()
            self?.updateStatus()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            scheduler.begin()
            RemoteEditor.shared.offerUnsent()   // úpravy zo servera, ktoré sa minule neodoslali
        }
        // Sieťové disky pripojené appkou: pri uspaní a zmene siete sa odpoja (okrem tých, ktoré používa prenos).
        let mounts = NetworkMountTracker.shared
        mounts.busyPaths = { [weak self] in
            (self?.jobs ?? []).filter { $0.state.isActive }
                .flatMap { ($0.options.networkRoots ?? []) + NetworkVolumes.localPaths($0.options) } + ShredTasks.activePaths + Deletions.activePaths + TransferScheduler.cleaningPaths
        }
        mounts.status = { [weak self] text in self?.commander?.showStatus(text) }
        mounts.begin()
        // Zálohy na disk: rovnaká cesta spustenia ako naplánované prenosy.
        let backups = DiskBackupManager.shared
        backups.start = { [weak self] options, created in
            self?.start(options, choice: Preferences.whenBusy == .queue ? .queue : .now) { created($0.id) }?.id
        }
        backups.cancel = { [weak self] id in self?.jobs.first { $0.id == id }?.cancel() }
        backups.notify = { [weak self] title, body in self?.notify(title: title, body: body) }
        DiskBackupWindowController.onVisibilityChange = { [weak self] in self?.refreshPolicy() }
        DiskBackupSystem.attach(backups, busyPaths: mounts.busyPaths)
    }

    // MARK: - Beh na pozadí

    /// Raz (pri prvom spustení, aj po aktualizácii zo staršej verzie): appka po zatvorení okna nekončí –
    /// ikona v menu lište býva za výrezom displeja schovaná, tak to treba povedať a nechať vybrať.
    private func askAboutBackgroundOnce() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "backgroundAsked") else { return }
        defaults.set(true, forKey: "backgroundAsked")
        let alert = NSAlert()
        alert.messageText = L("Rsync Commander beží aj na pozadí")
        let place = Preferences.showMenuBarIcon
            ? L("Po zatvorení okna appka nekončí – ostane ikona v menu lište vpravo hore, kde vidno aj priebeh prenosov. Na Macu s výrezom displeja môže byť ikona schovaná za výrezom, keď je v lište veľa ikon.")
            : L("Po zatvorení okna appka nekončí – ostane v Docku a priebeh prenosov ukazuje okno Prenosy.")
        alert.informativeText = place + "\n\n" + L("Naplánované prenosy sa spúšťajú, len kým appka beží. Okno znova otvoríte opätovným spustením appky. Zmeniť sa to dá kedykoľvek v Nastavenia → Všeobecné.")
        alert.addButton(withTitle: L("Nechať bežať na pozadí"))
        alert.addButton(withTitle: L("Ukončiť pri zatvorení okna"))
        NSApp.activate(ignoringOtherApps: true)
        Preferences.quitOnWindowClose = alert.runModal() == .alertSecondButtonReturn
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
            let windows = [self.commander?.window, self.transfers?.window, self.settings?.window, DiskBackupWindowController.current?.window]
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
            controller.onEditSchedule = { [weak self] item in self?.editSchedule(item) }
            transfers = controller
        }
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        transfers?.show(activate: activate)
    }

    /// „Zmeniť čas“ v okne prenosov.
    private func editSchedule(_ item: ScheduledTransfer) {
        let editor = ScheduleEditor()
        scheduleEditor = editor
        editor.present(options: item.options, name: item.name, existing: item, on: transfers?.window) { updated in
            TransferScheduler.shared.replace(updated)
        }
    }

    @objc private func showDiskBackups() {
        DiskBackupWindowController.show()
    }

    @objc private func showSettings() {
        prepareSettings()
        settings?.show()
    }

    @objc private func showAISettings(_ sender: Any? = nil) {
        prepareSettings()
        settings?.showAI(api: ((sender as? Notification)?.object as? String) == "api")
    }

    /// Z okna Funkcie a doplnky: Nastavenia → AI na podkarte prepisu reči („whisper“), prekladu („translate“) alebo základu („ai“).
    func openAISettings(tab: String) {
        prepareSettings()
        settings?.showAI(translate: tab == "translate", whisper: tab == "whisper")
    }

    @objc private func showTranslateGlossaries() { openAISettings(tab: "translate") }

    private func prepareSettings() {
        if settings == nil {
            let controller = SettingsWindowController()
            controller.onMenuBarIconChange = { [weak self] in self?.applyMenuBarIcon() }
            controller.onLanguageChange = { [weak self] code in self?.applyLanguage(code) }
            controller.onClose = { [weak self] in self?.refreshPolicy() }
            settings = controller
        }
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
    }

    private func remove(_ job: RsyncJob) {
        jobs.removeAll { $0 === job }
        updateStatus()
        transfers?.reload()
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Zdieľané ssh spojenia by inak ostali otvorené ešte 10 minút.
        SSH.closeConnections()
        ArchiveReader.cleanUp()
        RemoteEditor.shared.cleanUpOnQuit()
        CastController.shared.shutdownForQuit()
        TranslateController.shared.shutdownForQuit()
        OllamaKeeper.shared.shutdownForQuit()
        ModelDownloads.shared.shutdownForQuit()
        CloudController.shared.shutdownForQuit()
        TranscribeController.shared.shutdownForQuit()
    }

    /// Zmaže zvyšky po minulých behoch v dočasnom priečinku: skripty pre Terminál, zoznamy pre rsync
    /// a sokety procesov, ktoré už nebežia.
    private static func sweepTemporaryFiles() {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory
        let prefixes = ["rsc-", "rscommander-", "rsynccommander-", "rsyncfinder-", "rs-commander-install", "rsync-commander-install"]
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
        guard GlossaryEditor.confirmQuit() else { return .terminateCancel }   // rozpísaný slovník
        // Prepisovanie uprostred súboru by ho nechalo poškodený: najprv sa opýtať. Spýtame sa na všetko (vymazanie zariadenia,
        // ukladanie stôp, prepisovanie) a až keď je každá odpoveď „ukončiť“, zruší sa čokoľvek. „Počkať“ v ktoromkoľvek
        // dialógu nezruší nič.
        let wipes = ShredTasks.all.filter { $0.isActive && $0.isDeviceWipe }
        let shredding = ShredTasks.all.filter { $0.isActive && !$0.isDeviceWipe && !$0.isMedia }
        let media = ShredTasks.all.filter { $0.isActive && $0.isMedia && !$0.isQuick }
        let quick = ShredTasks.all.filter { $0.isActive && $0.isQuick }
        let active = jobs.filter { $0.state.isActive }
        let scheduled = TransferScheduler.shared.pending
        let deleting = Deletions.jobs
        let asked = QuitFlow.signature(wipes: wipes.map(\.id), shreds: shredding.map(\.id), media: media.map(\.id), quick: quick.map(\.id),
                                       jobs: active.map(\.id), scheduled: scheduled.map(\.id), deletions: deleting.map(\.id))
        // Zrušiť sa dá len prepisovanie bez hesla správcu; formátovanie a príkaz s heslom sa zastaviť nedajú.
        let cancellable = wipes.filter { !AdminWipeTasks.ids.contains($0.id) }
        var questions: [() -> Bool] = []
        if !wipes.isEmpty {
            // Vymazanie celého zariadenia: nejde o súbor; po ukončení by ostalo zariadenie prepísané a bez oddielov.
            questions.append {
                NSApp.activate(ignoringOtherApps: true)
                let alert = NSAlert()
                alert.alertStyle = .critical
                alert.messageText = L("Vymazávanie zariadenia ešte beží")
                alert.informativeText = L("Ak appku ukončíte teraz, vymazávanie zariadenia sa preruší a zariadenie môže ostať prepísané a bez oddielov. Odporúčame počkať.") + " " + DeviceWipe.howToFormatAgain
                alert.addButton(withTitle: L("Počkať"))
                alert.addButton(withTitle: cancellable.count == wipes.count ? L("Zrušiť a ukončiť") : L("Ukončiť aj tak"))
                return alert.runKeyed() == .alertSecondButtonReturn
            }
        }
        if !deleting.isEmpty {
            questions.append {
                NSApp.activate(ignoringOtherApps: true)
                let alert = NSAlert()
                alert.messageText = L("Mazanie ešte beží")
                alert.informativeText = L("Ak appku ukončíte teraz, dokončí sa už len práve spracúvaná položka a ostatné ostanú na mieste.")
                alert.addButton(withTitle: L("Počkať"))
                alert.addButton(withTitle: L("Zastaviť a ukončiť"))
                return alert.runKeyed() == .alertSecondButtonReturn
            }
        }
        if !media.isEmpty {
            // Nedokončený súbor sa pri zrušení zmaže; originál sa nikdy nemení.
            questions.append {
                NSApp.activate(ignoringOtherApps: true)
                let alert = NSAlert()
                alert.messageText = L("Ukladanie stôp a titulkov ešte beží")
                alert.informativeText = L("Ak appku ukončíte teraz, nedokončený súbor sa zmaže. Originál ostane bez zmeny.")
                alert.addButton(withTitle: L("Počkať"))
                alert.addButton(withTitle: L("Zrušiť a ukončiť"))
                return alert.runKeyed() == .alertSecondButtonReturn
            }
        }
        if !quick.isEmpty {
            questions.append {
                NSApp.activate(ignoringOtherApps: true)
                let alert = NSAlert()
                let cloudOnly = quick.allSatisfy { $0.isCloud }
                alert.messageText = cloudOnly ? L("Prenos do cloudu ešte beží") : L("Rýchla akcia ešte beží")
                alert.informativeText = cloudOnly
                    ? L("Ak appku ukončíte teraz, prenos sa preruší: časť súborov ostane neprenesená a v cieli môže ostať neúplný súbor.")
                    : L("Ak appku ukončíte teraz, rozrobená práca sa preruší: časť súborov ostane nespracovaná a môže ostať neúplný výsledok.")
                alert.addButton(withTitle: L("Počkať"))
                alert.addButton(withTitle: L("Zrušiť a ukončiť"))
                return alert.runKeyed() == .alertSecondButtonReturn
            }
        }
        if !shredding.isEmpty {
            questions.append {
                NSApp.activate(ignoringOtherApps: true)
                let alert = NSAlert()
                alert.alertStyle = .critical
                alert.messageText = L("Prepisovanie ešte beží")
                alert.informativeText = L("Ak appku ukončíte teraz, súbor, ktorý sa práve prepisuje, ostane poškodený a ostatné položky sa nezmažú.")
                alert.addButton(withTitle: L("Počkať"))
                alert.addButton(withTitle: L("Zrušiť a ukončiť"))
                return alert.runKeyed() == .alertSecondButtonReturn
            }
        }
        // Prenosy a naplánované prenosy sa pýtajú tiež PRED akýmkoľvek rušením: „Nechať bežať“ nesmie nechať appku
        // bežať s už zrušeným vymazaním zariadenia či prepisovaním.
        if active.isEmpty, let next = scheduled.first, let when = next.nextRun {
            questions.append {
                NSApp.activate(ignoringOtherApps: true)
                let alert = NSAlert()
                alert.messageText = scheduled.count == 1 ? L("Je naplánovaný prenos") : L("Naplánované prenosy (\(scheduled.count))")
                alert.informativeText = L("Kým je appka vypnutá, naplánované prenosy sa nespustia. Najbližší: „\(next.name)“ \(TransferSchedule.describe(when)). Po ďalšom spustení sa appka na zmeškané opýta.")
                alert.addButton(withTitle: L("Ukončiť"))
                alert.addButton(withTitle: L("Nechať bežať"))
                return alert.runKeyed() == .alertFirstButtonReturn
            }
        }
        if !active.isEmpty {
            questions.append {
                NSApp.activate(ignoringOtherApps: true)
                let alert = NSAlert()
                alert.messageText = active.count == 1 ? L("Prebieha prenos") : L("Prebiehajú prenosy (\(active.count))")
                alert.informativeText = L("Ukončením sa prebiehajúce prenosy zrušia. Neskôr sa dajú spustiť znova a rsync naviaže tam, kde skončil.")
                alert.addButton(withTitle: L("Ukončiť a zrušiť prenosy"))
                alert.addButton(withTitle: L("Nechať bežať"))
                return alert.runKeyed() == .alertFirstButtonReturn
            }
        }
        guard QuitFlow.confirmAll(questions) else { return .terminateCancel }
        // Počas dialógov sa mohlo niečo nové rozbehnúť (alebo skončiť prenos, takže vznikla otázka o naplánovaných): odpovede
        // by už neplatili, nič sa nezruší a používateľ sa opýta znova.
        let nowActive = jobs.filter { $0.state.isActive }
        let nowScheduled = TransferScheduler.shared.pending
        let now = QuitFlow.signature(
            wipes: ShredTasks.all.filter { $0.isActive && $0.isDeviceWipe }.map(\.id),
            shreds: ShredTasks.all.filter { $0.isActive && !$0.isDeviceWipe && !$0.isMedia }.map(\.id),
            media: ShredTasks.all.filter { $0.isActive && $0.isMedia && !$0.isQuick }.map(\.id),
            quick: ShredTasks.all.filter { $0.isActive && $0.isQuick }.map(\.id),
            jobs: nowActive.map(\.id), scheduled: nowScheduled.map(\.id), deletions: Deletions.jobs.map(\.id))
        if QuitFlow.changed(asked: asked, now: now) { return .terminateCancel }
        if questions.isEmpty { return .terminateNow }
        // Zrušenie z dialógu nikdy nepočíta ako druhá žiadosť „prestať čakať“.
        cancellable.forEach { $0.cancel(escalating: false) }
        media.forEach { $0.cancel(escalating: false) }
        quick.forEach { $0.cancel(escalating: false) }   // zabije aj nástroj (gs, qpdf…), práca a súbor s heslom sa upracú
        shredding.forEach { $0.cancel(escalating: false) }
        quitting = true
        active.forEach { $0.cancel() }
        Deletions.cancelAll()
        // Vlákna zrušia po aktuálnom bloku; chvíľu na ne počkáme (najviac ~5 s).
        let all = cancellable + media + quick + shredding
        let deadline = Date().addingTimeInterval(media.isEmpty && quick.isEmpty ? 2 : 5)
        while all.contains(where: { $0.isActive }) && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        // Rozrobená položka mazania sa dokončí (ďalšia sa už nezačne); najviac minútu, aby mŕtvy disk appku nedržal.
        guard Deletions.replyWhenIdle(limit: 60, { sender.reply(toApplicationShouldTerminate: true) }) else { return .terminateNow }
        sender.windows.forEach { $0.orderOut(nil) }
        return .terminateLater
    }

    /// Súbory pustené na appku alebo `open -a "Rsync Commander" <cesty>`.
    /// Jeden priečinok (napr. keď je appka predvolená na otváranie priečinkov) sa otvorí v paneli,
    /// inak sa položky označia v ich priečinku.
    func application(_ application: NSApplication, open urls: [URL]) {
        let paths = urls.filter { $0.isFileURL }.map { $0.path }
        guard !paths.isEmpty else { return }
        openedWithFiles = true
        if paths.count == 1, let values = try? URL(fileURLWithPath: paths[0]).resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]),
           values.isDirectory == true, values.isPackage != true {
            openCommander(mode: nil, sources: [], folder: paths[0])
        } else {
            openCommander(mode: nil, sources: paths)
        }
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

    private func openCommander(mode: JobMode?, sources: [String], folder: String? = nil) {
        if commander == nil {
            let controller = CommanderWindowController()
            controller.onStart = { [weak self] options in self?.confirmAndStart(options) ?? false }
            controller.onStartTogether = { [weak self] list in self?.startTogether(list) }
            controller.onClose = { [weak self] in
                self?.refreshPolicy()
                // Ukončenie až po zatvorení okna; pri bežiacom alebo naplánovanom prenose sa appka ešte opýta.
                if Preferences.quitOnWindowClose { ModalLater.run { NSApp.terminate(nil) } }   // ukončenie sa môže pýtať na bežiace prenosy
            }
            controller.onShowTransfers = { [weak self] in self?.showTransfers(activate: true) }
            controller.jobs = { [weak self] in self?.jobs ?? [] }
            commander = controller
            updateStatus()   // nové okno (napr. po zmene jazyka) hneď ukáže, či niečo beží
            if let job = jobs.first(where: { $0.state.isActive }) ?? jobs.first {
                controller.follow(job)
            }
        }
        commander?.show(sources: sources, mode: mode, folder: folder)
    }

    /// Ukáže vytvorené súbory v aktívnom paneli hlavného okna (zatvorené okno sa najprv otvorí).
    func showInPane(_ paths: [String]) {
        openCommander(mode: nil, sources: [])
        commander?.reveal(paths)
    }

    /// Pri deštruktívnych režimoch sa najprv opýta. Vráti true, ak sa úloha spustila.
    private func confirmAndStart(_ original: JobOptions, choice: StartChoice? = nil) -> Bool {
        var options = original
        options.destination = options.destination.trimmingCharacters(in: .whitespaces)
        let what = options.contentsOnly
            ? L("obsah priečinka „\(options.sources.first ?? "")“")
            : (options.sources.count == 1
                ? quoted((options.sources[0] as NSString).lastPathComponent)
                : L("položiek: \(options.sources.count)"))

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

        // Server, o ktorom už vieme, že nemá rsync: rovno ponúknuť prenos cez SSH.
        if options.viaSSH != true, let host = SSHFallback.hostWithoutRsync(options) {
            return SSHFallback.offer(options, host: host) { [weak self] ssh in self?.start(ssh, choice: choice) }
        }

        Preferences.save(options)
        guard OverwriteCheck.applies(to: options) else {
            start(options, choice: choice)
            return true
        }
        // Najprv zistíme, čo by sa v cieli prepísalo; prenos sa spustí až po odpovedi.
        commander?.showStatus(L("Kontrolujem, čo už v cieli je…"))
        let checked = Date()
        OverwriteCheck.run(options) { [weak self] result in
            guard let self else { return }
            // Pri kopírovaní, kde už v cieli všetko je, to povieme rovno – inak by to vyzeralo, že sa nič nestalo.
            if let result, result.nothingToDo, options.mode == .copy {
                self.commander?.showStatus(L("V cieli už všetko je – nebolo čo kopírovať."))
                self.askInTurn(options.shortTitle) {
                    NSApp.activate(ignoringOtherApps: true)
                    let alert = NSAlert()
                    alert.messageText = L("V cieli už všetko je")
                    alert.informativeText = L("Všetky súbory z výberu sú v cieli „\(options.destination)“ s rovnakou veľkosťou aj časom zmeny, preto sa nič nekopíruje a nie je ani čo prepísať.\n\nAk chcete istotu, že sa zhoduje aj obsah, dajte ho overiť kontrolnými súčtami.")
                    alert.addButton(withTitle: "OK")
                    alert.addButton(withTitle: L("Overiť obsah"))
                    if alert.runKeyed() == .alertSecondButtonReturn {
                        var verify = options
                        verify.mode = .verify
                        self.start(verify, choice: choice)
                }
                }
                return
            }
            if result == nil || result?.incomplete == true {
                // Nevieme, čo by sa prepísalo: bez odpovede sa nič nespustí.
                self.askInTurn(options.shortTitle) { [weak self] in
                    guard let self else { return }
                    NSApp.activate(ignoringOtherApps: true)
                    let alert = NSAlert()
                    alert.alertStyle = .warning
                    alert.messageText = L("Nepodarilo sa skontrolovať, čo sa v cieli prepíše")
                    alert.informativeText = L("Kontrola zlyhala alebo nevidela všetko (napríklad nečitateľný priečinok alebo nedostupný server). Prenos by mohol prepísať súbory v cieli bez opýtania.\n\n\(options.shortTitle)")
                    alert.addButton(withTitle: L("Neprepisovať existujúce"))
                    alert.addButton(withTitle: L("Preniesť aj tak"))
                    alert.addButton(withTitle: L("Zrušiť"))
                    switch alert.runKeyed() {
                    case .alertFirstButtonReturn:
                        var keeping = options
                        keeping.ignoreExisting = true
                        self.start(keeping, choice: choice)
                    case .alertSecondButtonReturn:
                        self.proceed(options, choice: choice, result: result ?? .init(), since: checked, unknownAccepted: true)
                    default:
                        self.commander?.showStatus(L("Prenos zrušený – nič sa nezmenilo."))
                    }
                }
                return
            }
            self.proceed(options, choice: choice, result: result ?? .init(), since: checked, unknownAccepted: false)
        }
        return true
    }

    /// Po kontrole: pri odlišných súboroch sa opýta a spustí prenos.
    private func proceed(_ options: JobOptions, choice: StartChoice?, result: OverwriteCheck.Result, since checked: Date,
                         unknownAccepted: Bool) {
            guard !result.conflicts.isEmpty else {
                startChecked(options, choice: choice, shown: [:], skipped: [], since: checked, unknownAccepted: unknownAccepted)
                return
            }
            // K odlišným súborom ešte zistíme veľkosti na oboch stranách, aby bolo vidno, čo sa čím prepíše.
            OverwriteCheck.details(result, options: options) { [weak self] target, source in
                // Stav súborov hneď po zistení údajov, ktoré otázka ukáže – tá môže na rad prísť až oveľa neskôr.
                let seen = OverwriteRecheck.Snapshot(result: result, target: target, source: source)
                    .stamped(options.destination).shown
                // Po jednom a mimo hlavnej fronty; odpoveď platí pre tento prenos (options), bez nej sa nič nespustí.
                self?.askInTurn(options.shortTitle) { [weak self] in
                    guard let self else { return }
                    guard let skipped = OverwriteCheck.askEach(result, options: options, target: target, source: source) else {
                        self.commander?.showStatus(L("Prenos zrušený – nič sa nezmenilo."))
                        return
                    }
                    self.startChecked(options, choice: choice, shown: seen, skipped: skipped, since: checked,
                                      unknownAccepted: unknownAccepted)
                }
            }
    }

    /// Spustí skontrolovaný prenos. Ak od kontroly do cieľa písal iný prenos (fronta beží aj počas otázok),
    /// skontroluje sa znova a opýta sa na to, čo pribudlo.
    private func startChecked(_ options: JobOptions, choice: StartChoice?, shown: [String: String], skipped: [String], since: Date,
                              unknownAccepted: Bool) {
        // Otázka „hneď alebo do fronty“ ešte pred kontrolou: aj počas nej sa do cieľa zapisuje.
        if choice == nil, Preferences.whenBusy == .ask, jobs.contains(where: { $0.state.isActive }) {
            askInTurn(options.shortTitle) { [weak self] in
                guard let self else { return }
                guard let decided = self.askWhenBusy(options) else {
                    self.commander?.showStatus(L("Prenos zrušený – nič sa nezmenilo."))
                    return
                }
                self.startChecked(options, choice: decided, shown: shown, skipped: skipped, since: since,
                                  unknownAccepted: unknownAccepted)
            }
            return
        }
        OverwriteRecheck.settle(
            destination: options.destination, since: since, shown: shown, skipped: skipped,
            touched: { [weak self] since in
                guard let self else { return false }
                return self.writes.touched(options.destination, since: since,
                                           running: self.jobs.filter { $0.state == .running || $0.state == .paused }.map(\.options))
            },
            ended: { [weak self] in self?.writes.ended(options.destination, since: $0) ?? false },
            check: { done in
                OverwriteCheck.run(options) { result in
                    // Neznámy výsledok prejde len vtedy, keď s ním používateľ už raz súhlasil.
                    guard unknownAccepted || result?.incomplete == false else { return done(nil) }
                    let result = result ?? .init()
                    OverwriteCheck.details(result, options: options) { done(.init(result: result, target: $0, source: $1)) }
                }
            },
            ask: { [weak self] fresh, answer in
                self?.askInTurn(options.shortTitle) {
                    answer(OverwriteCheck.askEach(fresh.result, options: options, target: fresh.target, source: fresh.source))
                }
            },
            done: { [weak self] skipped, checked, seen in
                guard let self else { return }
                guard let skipped else {
                    self.commander?.showStatus(L("Prenos zrušený – nič sa nezmenilo."))
                    return
                }
                // Medzitým sa rozbehol iný prenos a treba sa opýtať, ako tento spustiť – a potom znova skontrolovať.
                if choice == nil, Preferences.whenBusy == .ask, self.jobs.contains(where: { $0.state.isActive }) {
                    self.startChecked(options, choice: nil, shown: seen, skipped: skipped, since: checked,
                                      unknownAccepted: unknownAccepted)
                    return
                }
                self.start(options, choice: choice,
                           check: QueuedCheck(since: checked, shown: seen, skipped: skipped, unknownAccepted: unknownAccepted))
            })
    }

    /// Cieľe, do ktorých prenosy tohto behu už zapísali.
    private var writes = DestinationWrites()

    /// Otázka k prenosu cez `ModalQueue`: kým sa nedá ukázať (otvorené je iné okno), stavový riadok a výpis povedia,
    /// ktorý prenos čaká na odpoveď.
    private func askInTurn(_ title: String, _ block: @escaping () -> Void) {
        var noted = false
        ModalQueue.run(onWait: { [weak self] in
            noted = true
            self?.commander?.showWaiting(L("„\(title)“ čaká na vašu odpoveď – zatvorte najprv otvorené okno."))
        }) { [weak self] in
            if noted { self?.commander?.showStatus("") }
            block()
        }
    }

    enum StartChoice { case now, queue }

    /// Prenosy, ktoré patria k sebe (synchronizácia po porovnaní: doprava a doľava): otázka najviac raz, všetky
    /// pôjdu rovnako – hneď, alebo do fronty.
    private func startTogether(_ list: [JobOptions]) {
        guard let first = list.first else { return }
        var choice = StartChoice.now
        if jobs.contains(where: { $0.state.isActive }) {
            guard let decided = askWhenBusy(first) else {
                commander?.showStatus(L("Prenos zrušený – nič sa nezmenilo."))
                return
            }
            choice = decided
        }
        list.forEach { _ = confirmAndStart($0, choice: choice) }
    }

    /// Prenosy vo fronte v poradí, v akom sa spustia.
    private var queueOrder: [UUID] = []
    /// Na ktoré prenosy čaká prenos vo fronte: tie, čo bežali, keď ho používateľ zadal.
    private var queueWaits: [UUID: Set<UUID>] = [:]
    /// Prenosy spustené z fronty: kým beží jeden z nich, ďalší z fronty čaká (fronta ide po jednom).
    private var fromQueue: Set<UUID> = []

    /// Výsledok kontroly prepísania, s ktorým prenos išiel do fronty: kedy sa zisťovalo, čo používateľ videl a čo
    /// z toho preskočil. Prenosy bez nej (naplánované, bez kontroly) sa z fronty spúšťajú bez otázok.
    struct QueuedCheck {
        var since: Date
        var shown: [String: String]
        var skipped: [String]
        /// Používateľ súhlasil s prenosom, hoci sa nedalo zistiť, čo sa prepíše.
        var unknownAccepted = false
    }
    private var queueChecks: [UUID: QueuedCheck] = [:]
    /// Prenosy z fronty, ktorých cieľ sa práve kontroluje znova alebo čakajú na odpoveď. Kým tu nejaký je, fronta stojí.
    private var queueAsking: Set<UUID> = []
    /// Len pre test: kontrola cieľa, otázka a hlásenie o zlyhaní bez skutočných okien.
    var queueRecheck: ((JobOptions, @escaping (OverwriteRecheck.Snapshot?) -> Void) -> Void)?
    var queueAsk: ((OverwriteRecheck.Snapshot, @escaping ([String]?) -> Void) -> Void)?
    var queueFailure: ((RsyncJob, String) -> Void)?

    /// `choice` nil = podľa nastavenia „Keď už beží iný prenos“ (pri „Opýtať sa“ otázka). Vráti nil, keď
    /// používateľ prenos zrušil.
    @discardableResult
    func start(_ options: JobOptions, choice: StartChoice? = nil, check: QueuedCheck? = nil,
               created: ((RsyncJob) -> Void)? = nil) -> RsyncJob? {
        let busy = jobs.contains { $0.state.isActive }
        var how = StartChoice.now
        if busy {
            guard let decided = choice ?? askWhenBusy(options) else {
                commander?.showStatus(L("Prenos zrušený – nič sa nezmenilo."))
                return nil
            }
            how = decided
        }
        // Prenos, ktorý by písal na to isté miesto ako bežiaci, nejde popri ňom ani pri „Spustiť hneď“.
        let mustWait = how == .now && !colliding(options).isEmpty
        if mustWait { how = .queue }
        var options = options
        // Preskočené súbory sa z prenosu (aj z overenia) vynechajú. Do fronty ide prenos ešte bez zoznamu: ten sa
        // zostaví až pri spustení, aj s tým, na čo sa dovtedy ešte opýta.
        if let skipped = check?.skipped, !skipped.isEmpty {
            // Bez zoznamu by sa preskočené súbory prepísali – vtedy radšej prenos nespustiť.
            guard OverwriteCheck.canExclude(skipped),
                  let list = how == .queue ? "" : OverwriteCheck.writeExcludes(skipped) else {
                commander?.showStatus(L("Preskočené súbory sa nedajú z prenosu vynechať – prenos sa nespustil."))
                NSSound.beep()
                return nil
            }
            if how == .now {
                options.skipListPath = list
                options.skippedByAnswer = true
            }
        }
        let job = RsyncJob(options: options, tool: tool)
        job.onUpdate = { [weak self] job in self?.jobUpdated(job) }
        job.onFinish = { [weak self] job in self?.jobFinished(job) }
        job.onOutput = { [weak self] job, text in self?.commander?.jobOutput(job, text) }
        jobs.insert(job, at: 0)
        created?(job)   // ešte pred spustením: úloha môže skončiť hneď
        if how == .queue {
            queueWaits[job.id] = Set(jobs.filter { $0.state == .running || $0.state == .paused }.map(\.id))
            queueOrder.append(job.id)
            queueChecks[job.id] = check
            job.markQueued()
            startNextQueued()
        } else {
            launch(job)
        }
        updateStatus()
        commander?.jobChanged(job)
        if mustWait, job.state == .queued { commander?.showWaiting(Self.collisionNote(options)) }
        transfers?.reload()
        // Bez ikony v lište je okno prenosov jediné miesto, kde vidno priebeh po zatvorení panelov.
        if !Preferences.showMenuBarIcon { showTransfers(activate: false) }
        return job
    }

    /// Bežiace prenosy, ktoré zapisujú na to isté miesto ako tento.
    private func colliding(_ options: JobOptions) -> [RsyncJob] {
        jobs.filter { ($0.state == .running || $0.state == .paused) && DestinationWrites.collide($0.options, options) }
    }

    private static func collisionNote(_ options: JobOptions) -> String {
        L("„\(options.shortTitle)“ čaká vo fronte: iný prenos práve zapisuje na to isté miesto.")
    }

    /// Otázka, keď už iný prenos beží: hneď popri ňom, alebo do fronty. Nil = zrušiť.
    private func askWhenBusy(_ options: JobOptions) -> StartChoice? {
        switch Preferences.whenBusy {
        case .queue: return .queue
        case .now: return .now
        case .ask: break
        }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        if !colliding(options).isEmpty {
            alert.messageText = L("Iný prenos práve zapisuje na to isté miesto")
            alert.informativeText = L("„\(options.shortTitle)“ počká vo fronte, kým ten prenos skončí. Naraz by si mohli navzájom prepísať súbory.")
            alert.addButton(withTitle: L("Do fronty"))
            alert.addButton(withTitle: L("Zrušiť"))
            return alert.runKeyed() == .alertFirstButtonReturn ? .queue : nil
        }
        alert.messageText = L("Už beží iný prenos")
        alert.informativeText = L("„\(options.shortTitle)“ môže začať hneď popri ňom, alebo počkať vo fronte, kým skončí to, čo beží teraz. Prenosy vo fronte idú po jednom.")
        alert.addButton(withTitle: L("Do fronty"))
        alert.addButton(withTitle: L("Spustiť hneď"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = L("Nabudúce sa nepýtať (dá sa zmeniť v Nastaveniach)")
        let choice: StartChoice?
        switch alert.runKeyed() {
        case .alertFirstButtonReturn: choice = .queue
        case .alertSecondButtonReturn: choice = .now
        default: choice = nil
        }
        if let choice, alert.suppressionButton?.state == .on {
            Preferences.whenBusy = choice == .queue ? .queue : .now
        }
        return choice
    }

    private func launch(_ job: RsyncJob) {
        commander?.follow(job)
        job.start()
        if job.options.openTerminal || job.options.dryRun {
            openTerminal(for: job)
        }
    }

    /// Spustí prvý prenos z fronty, keď skončilo všetko, na čo čaká, a nebeží iný prenos z fronty.
    /// Pri ukončovaní sa prenosy rušia po jednom: ďalší z fronty sa medzitým nesmie spustiť.
    private var quitting = false

    private func startNextQueued() {
        guard !quitting else { return }
        queueOrder.removeAll { id in !jobs.contains { $0.id == id && $0.state == .queued } }
        guard !queueOrder.contains(where: queueAsking.contains),
              let id = queueOrder.first, let next = jobs.first(where: { $0.id == id }) else { return }
        let waits = queueWaits[id] ?? []
        let blocked = jobs.contains { ($0.state == .running || $0.state == .paused)
            && (fromQueue.contains($0.id) || waits.contains($0.id)) }
        guard !blocked, colliding(next.options).isEmpty else { return }
        beginQueued(next, inTurn: true)
    }

    @objc private func startNow(_ sender: NSMenuItem) {
        if let job = sender.representedObject as? RsyncJob { startQueuedNow(job) }
    }

    func startQueuedNow(_ job: RsyncJob) {
        guard job.state == .queued, !queueAsking.contains(job.id) else { return }
        guard colliding(job.options).isEmpty else {
            commander?.showStatus(Self.collisionNote(job.options))
            NSSound.beep()
            return
        }
        beginQueued(job, inTurn: false)
    }

    /// Prenos z fronty je na rade. Keď od jeho kontroly do cieľa nikto iný nepísal, spustí sa; inak sa cieľ
    /// skontroluje znova a opýta sa len na to, čo používateľ ešte nevidel. Spustí sa najviac raz.
    private func beginQueued(_ job: RsyncJob, inTurn: Bool) {
        let destination = job.options.destination
        let touched: (Date) -> Bool = { [weak self] since in
            guard let self else { return false }
            return self.writes.touched(destination, since: since,
                                       running: self.jobs.filter { $0.state == .running || $0.state == .paused }.map(\.options))
        }
        guard let check = queueChecks[job.id], touched(check.since) else {
            runQueued(job, skipped: queueChecks[job.id]?.skipped ?? [], inTurn: inTurn)
            return
        }
        queueAsking.insert(job.id)
        job.setAwaitingAnswer(true)
        transfers?.reload()
        // Medzitým zrušený prenos (aj pri ukončení appky): nič sa už nekontroluje, nepýta ani nespúšťa.
        let waiting: () -> Bool = { [weak self, weak job] in
            guard let self, let job else { return false }
            return job.state == .queued && self.queueAsking.contains(job.id)
        }
        var failed = false
        OverwriteRecheck.settle(
            destination: destination, since: check.since, shown: check.shown, skipped: check.skipped,
            touched: touched,
            ended: { [weak self] in self?.writes.ended(destination, since: $0) ?? false },
            check: { [weak self] done in
                guard let self, waiting() else { return }
                let options = job.options
                let finish: (OverwriteRecheck.Snapshot?) -> Void = { failed = $0 == nil; done($0) }
                if let recheck = self.queueRecheck { return recheck(options, finish) }
                OverwriteCheck.run(options) { result in
                    guard check.unknownAccepted || result?.incomplete == false else { return finish(nil) }
                    let result = result ?? .init()
                    OverwriteCheck.details(result, options: options) { finish(.init(result: result, target: $0, source: $1)) }
                }
            },
            ask: { [weak self] fresh, answer in
                guard let self, waiting() else { return }
                if let ask = self.queueAsk { return ask(fresh, answer) }
                self.askInTurn(job.options.shortTitle) {
                    guard waiting() else { return }
                    answer(OverwriteCheck.askEach(fresh.result, options: job.options, target: fresh.target,
                                                  source: fresh.source, transfer: job.options.shortTitle))
                }
            },
            done: { [weak self] skipped, checked, seen in
                guard let self, waiting() else { return }
                self.queueAsking.remove(job.id)
                job.setAwaitingAnswer(false)
                if let skipped {
                    if self.colliding(job.options).isEmpty {
                        self.runQueued(job, skipped: skipped, inTurn: inTurn)
                    } else {
                        // Počas kontroly sa na to isté miesto rozbehol iný prenos: ostáva vo fronte, odpovede si pamätá.
                        self.queueChecks[job.id] = QueuedCheck(since: checked, shown: seen, skipped: skipped,
                                                               unknownAccepted: check.unknownAccepted)
                    }
                } else if failed {
                    job.refuse(L("Nepodarilo sa znova skontrolovať, čo v cieli už je – prenos sa nespustil a nič sa neprepísalo."))
                } else {
                    job.cancel()
                }
                self.startNextQueued()
            })
    }

    /// Zálohy z fronty, ktorých disk sa tesne pred spustením už overil.
    private var backupsChecked: Set<UUID> = []

    private func runQueued(_ job: RsyncJob, skipped: [String], inTurn: Bool) {
        guard job.state == .queued else { return }
        // Záloha na disk čakala vo fronte: disk sa overí a priečinok pripraví znova. Kým to trvá, fronta stojí.
        if DiskBackupManager.shared.owns(job.id), backupsChecked.remove(job.id) == nil {
            queueAsking.insert(job.id)
            DiskBackupManager.shared.recheck(job.id) { [weak self] problem in
                guard let self else { return }
                self.queueAsking.remove(job.id)
                guard job.state == .queued else { return }
                if let problem {
                    job.refuse(problem)
                } else if self.colliding(job.options).isEmpty {
                    self.backupsChecked.insert(job.id)
                    self.runQueued(job, skipped: skipped, inTurn: inTurn)
                }
                self.startNextQueued()
            }
            return
        }
        if !skipped.isEmpty {
            guard OverwriteCheck.canExclude(skipped), let list = OverwriteCheck.writeExcludes(skipped) else {
                job.refuse(L("Preskočené súbory sa nedajú z prenosu vynechať – prenos sa nespustil."))
                return
            }
            job.setSkipList(list)
        }
        queueOrder.removeAll { $0 == job.id }
        queueWaits[job.id] = nil
        queueChecks[job.id] = nil
        if inTurn { fromQueue.insert(job.id) }
        launch(job)
        updateStatus()
        transfers?.reload()
    }

    /// Posunie prenos vo fronte o jedno miesto (tag -1 = skôr, +1 = neskôr).
    @objc private func moveInQueue(_ sender: NSMenuItem) {
        guard let job = sender.representedObject as? RsyncJob, let index = queueOrder.firstIndex(of: job.id) else { return }
        let target = index + sender.tag
        guard queueOrder.indices.contains(target) else { return }
        queueOrder.swapAt(index, target)
        // Prenos, ktorý sa dostal dopredu, čaká len na to, na čo čakal ten, s ktorým sa vymenil, aj na neho samého
        // nie: fronta ide po jednom, takže stačí spojiť obe množiny.
        let union = (queueWaits[job.id] ?? []).union(queueWaits[queueOrder[index]] ?? [])
        queueWaits[job.id] = union
        queueWaits[queueOrder[index]] = union
        transfers?.reload()
        startNextQueued()
    }

    /// Poradie čakajúceho prenosu vo fronte (1 = ďalší na rade), nil = nie je vo fronte.
    func queuePosition(_ job: RsyncJob) -> Int? {
        queueOrder.firstIndex(of: job.id).map { $0 + 1 }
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
        // Zrušený alebo odmietnutý čakajúci prenos do cieľa nič nezapísal.
        if job.launches > 0 { writes.finished(job.options) }
        queueAsking.remove(job.id)
        queueChecks[job.id] = nil
        transfers?.update(job)
        updateStatus()
        commander?.jobChanged(job)
        // Ďalší prenos z fronty sa spustí skôr, než sa ukáže okno s výsledkom: inak by fronta stála,
        // kým okno niekto nezavrie (napr. celú noc).
        startNextQueued()
        // Sieťový disk, ktorého odpojenie čakalo na tento prenos.
        NetworkMountTracker.shared.transfersChanged()
        // Naplánovaný prenos vybaví plánovač (oznámenie, opakovanie po chybe spojenia) – bez okien, ktoré by
        // čakali na niekoho pri počítači.
        if TransferScheduler.shared.jobFinished(job) {
            flash(job.state == .succeeded ? "✓" : "✗")
            transfers?.reload()
            return
        }
        // Záloha na disk: tiež len oznámenie, bez okien.
        if let result = DiskBackupManager.result(of: job), DiskBackupManager.shared.jobFinished(job.id, result, partly: !job.tooBig.isEmpty) {
            flash(job.state == .succeeded ? "✓" : "✗")
            transfers?.reload()
            return
        }
        switch job.state {
        case .succeeded:
            if job.options.mode == .verify {
                ModalQueue.run { [weak self] in self?.showVerifyResult(job) }
            } else {
                flash("✓")
                notify(title: job.options.shortTitle, body: job.statusText)
            }
        case .failed(let message):
            flash("✗")
            // Zlyhalo to preto, že server nemá rsync: ponúknuť to isté cez SSH.
            if job.options.viaSSH != true, SSHFallback.failedForMissingRsync(job),
               let host = SSHFallback.remoteHost(job.options) {
                RemoteLister.hostsWithoutRsync.insert(host)
                askInTurn(job.options.shortTitle) {
                    NSApp.activate(ignoringOtherApps: true)
                    _ = SSHFallback.offer(job.options, host: host) { [weak self] ssh in self?.start(ssh) }
                }
                break
            }
            // Súbory nad 4 GB na disk FAT32: nič sa neprenieslo, ponúknuť to isté bez nich.
            if !job.tooBig.isEmpty, job.options.ownTempDir != true, queueFailure == nil {
                askInTurn(job.options.shortTitle) { [weak self] in self?.offerWithoutTooBig(job) }
                break
            }
            notify(title: L("rsync zlyhal"), body: message)
            if let queueFailure { queueFailure(job, message); break }
            ModalQueue.run { [weak self] in self?.showFailure(job, message: message) }
        default:
            break
        }
    }

    private func updateStatus() {
        let active = jobs.filter { $0.state.isActive }
        let shreds = ShredTasks.all.filter { $0.isActive }
        let activeCount = active.count + shreds.count
        commander?.showTransfersBusy(activeCount > 0 || ShredTasks.hasSettling, waitingForDevice: activeCount == 0 && ShredTasks.hasSettling)
        let shredPercents = shreds.filter { $0.total > 0 }.map { Int(min(100, $0.done * 100 / $0.total)) }
        let knownPercents = active.compactMap { $0.percent } + shredPercents
        NSApp.dockTile.badgeLabel = activeCount == 0 ? nil
            : (knownPercents.isEmpty ? "…" : "\(knownPercents.reduce(0, +) / knownPercents.count)%")
        guard let button = statusItem?.button else { return }
        var text = ""
        if activeCount == 1, let job = active.first {
            if job.state == .paused {
                text = "⏸" + (job.percent.map { " \($0)%" } ?? "")
            } else if let percent = job.percent {
                text = "\(percent)%" + (job.speed.isEmpty ? "" : " \(job.speed)")
            } else {
                text = job.phase == .verify ? L("overujem…") : "…"
            }
        } else if activeCount == 1 {
            text = shredPercents.first.map { "\($0)%" } ?? "…"
        } else if activeCount > 1 {
            let avg = knownPercents.isEmpty ? "" : " \(knownPercents.reduce(0, +) / knownPercents.count)%"
            text = "\(activeCount)×\(avg)"
        } else if let flashText {
            text = flashText
        } else if let next = TransferScheduler.shared.next?.nextRun {
            // Hodiny pri ikone: niečo je naplánované (a kedy).
            text = "⏰ " + TransferSchedule.timeFormatter.string(from: next)
        }
        button.title = text.isEmpty ? "" : " " + text
        button.toolTip = active.first.map { "\($0.options.shortTitle)\n\($0.statusText)\n\($0.currentFile)" }
            ?? shreds.first.map { "\($0.title)\n\($0.statusText)" } ?? "Rsync Commander"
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
        let scheduled = TransferScheduler.shared.pending
        if let next = scheduled.first, let when = next.nextRun {
            menu.addItem(item(L("⏰ Naplánované (\(scheduled.count)) – najbližší \(TransferSchedule.describe(when))…"),
                              #selector(showTransfers as () -> Void)))
        }
        let saved = SavedJobs.all
        if !saved.isEmpty {
            let entry = NSMenuItem(title: L("Uložené úlohy"), action: nil, keyEquivalent: "")
            let sub = NSMenu()
            saved.forEach { sub.addItem(savedJobItem($0)) }
            entry.submenu = sub
            menu.addItem(entry)
        }
        menu.addItem(.separator())

        if jobs.isEmpty && !ShredTasks.hasActive {
            let empty = NSMenuItem(title: L("Žiadne prenosy"), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        for job in jobs {
            let entry = NSMenuItem(title: menuTitle(for: job), action: nil, keyEquivalent: "")
            entry.submenu = submenu(for: job)
            menu.addItem(entry)
            jobItems[job.id] = entry
        }
        for task in ShredTasks.all where task.isActive {
            menu.addItem(item("\(task.title)   —   \(task.statusText)", #selector(showTransfers as () -> Void)))
        }

        menu.addItem(.separator())
        if jobs.contains(where: { !$0.state.isActive }) {
            menu.addItem(item(L("Vymazať dokončené zo zoznamu"), #selector(clearFinished)))
        }
        menu.addItem(item(L("Otvoriť priečinok s logmi"), #selector(openLogsFolder)))
        menu.addItem(item(L("Nastavenia…"), #selector(showSettings)))
        menu.addItem(languageMenuItem())
        menu.addItem(item(L("Návod…"), #selector(openHelp)))
        menu.addItem(item(L("Terminálová verzia…"), #selector(showTerminalCommand)))
        menu.addItem(item(L("Skontrolovať aktualizácie…"), #selector(checkForUpdates)))
        menu.addItem(item(L("Pomocné nástroje…"), #selector(showDependencies)))
        menu.addItem(item(L("Funkcie a doplnky…"), #selector(showFeatures)))
        menu.addItem(item(L("O aplikácii Rsync Commander"), #selector(showAbout)))
        menu.addItem(.separator())
        let version = NSMenuItem(title: "Rsync Commander \(UpdateCheck.currentVersion)", action: nil, keyEquivalent: "")
        version.isEnabled = false
        menu.addItem(version)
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
        if job.state == .queued && !job.awaitingAnswer {
            let now = item(L("Spustiť hneď"), #selector(startNow(_:)), job)
            if !colliding(job.options).isEmpty {
                now.action = nil   // bez akcie je položka sivá
                now.toolTip = L("Iný prenos práve zapisuje na to isté miesto")
            }
            sub.addItem(now)
            if let index = queueOrder.firstIndex(of: job.id) {
                if index > 0 {
                    let earlier = item(L("Posunúť vo fronte dopredu"), #selector(moveInQueue(_:)), job)
                    earlier.tag = -1
                    sub.addItem(earlier)
                }
                if index < queueOrder.count - 1 {
                    let later = item(L("Posunúť vo fronte dozadu"), #selector(moveInQueue(_:)), job)
                    later.tag = 1
                    sub.addItem(later)
                }
            }
            sub.addItem(.separator())
        } else if job.state.isActive {
            sub.addItem(item(job.state == .paused ? L("Pokračovať") : L("Pozastaviť"), #selector(togglePause(_:)), job))

            let speedItem = NSMenuItem(title: L("Limit rýchlosti"), action: nil, keyEquivalent: "")
            let speedMenu = NSMenu()
            for preset in Self.speedPresets {
                let title = preset == 0 ? L("Bez limitu") : "\(Int(preset)) " + L("MB/s")
                let entry = item(title, #selector(setSpeed(_:)), job)
                entry.tag = Int(preset)
                entry.state = job.speedLimitMB == preset ? .on : .off
                speedMenu.addItem(entry)
            }
            if !Self.speedPresets.contains(job.speedLimitMB) {
                let custom = NSMenuItem(title: "\(job.speedLimitMB) " + L("MB/s"), action: nil, keyEquivalent: "")
                custom.state = .on
                speedMenu.addItem(custom)
            }
            speedItem.submenu = speedMenu
            sub.addItem(speedItem)
            sub.addItem(.separator())
        }
        // Prenos viacerých súborov: jeden z nich sa dá vyradiť (čakajúce, aj počas prenosu).
        if job.canSkipSources {
            let skipItem = NSMenuItem(title: L("Vynechať z prenosu"), action: nil, keyEquivalent: "")
            let skipMenu = NSMenu()
            for source in job.options.sources {
                let entry = item((source as NSString).lastPathComponent, #selector(skipSource(_:)), job)
                entry.toolTip = source
                entry.identifier = NSUserInterfaceItemIdentifier(source)
                if job.isDone(source: source) {
                    entry.title += "  ✓"
                    entry.action = nil
                }
                skipMenu.addItem(entry)
            }
            skipItem.submenu = skipMenu
            sub.addItem(skipItem)
            sub.addItem(.separator())
        }
        sub.addItem(item(L("Zobraziť priebeh v Termináli"), #selector(showInTerminal(_:)), job))
        sub.addItem(item(L("Otvoriť log"), #selector(openLog(_:)), job))
        if case .failed = job.state, AIAPI.ready {
            sub.addItem(item(L("Vysvetliť cez AI"), #selector(explainJob(_:)), job))
        }
        if !RsyncCommand.isRemote(job.options.destination) {
            sub.addItem(item(L("Ukázať cieľ vo Finderi"), #selector(revealDestination(_:)), job))
        }
        sub.addItem(.separator())
        if job.state.isActive {
            sub.addItem(item(L("Zrušiť prenos"), #selector(cancelJob(_:)), job))
        } else {
            sub.addItem(item(L("Odstrániť zo zoznamu"), #selector(removeJob(_:)), job))
        }
        return sub
    }

    @objc private func skipSource(_ sender: NSMenuItem) {
        guard let job = sender.representedObject as? RsyncJob, let source = sender.identifier?.rawValue else { return }
        job.skip(source: source)
    }

    /// Zlyhaný prenos z okna Prenosy: odošle sa len hláška a posledné chybové riadky.
    @objc private func explainJob(_ sender: NSMenuItem) {
        guard let job = sender.representedObject as? RsyncJob, case .failed(let message) = job.state else { return }
        let lines = job.errorLines.suffix(30)
        AIAnswerController.explain(title: L("Prenos zlyhal"),
                                   details: message + (lines.isEmpty ? "" : "\n\n" + lines.joined(separator: "\n")))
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
        for (code, title) in [("system", L("Podľa systému"))] + Lang.codes.map({ ($0, Lang.titles[$0] ?? $0) }) {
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
        let backupsVisible = DiskBackupWindowController.current?.window.isVisible ?? false
        DiskBackupWindowController.current?.window.close()
        commander = nil
        transfers = nil
        settings = nil
        if commanderVisible { openCommander(mode: nil, sources: []) }
        if transfersVisible { showTransfers(activate: false) }
        if settingsVisible { showSettings() }
        if backupsVisible { showDiskBackups() }
        Dependencies.rebuildWindow()
    }

    @objc private func showTips() { Tips.showTour() }
    @objc private func showWhatsNew() { Tips.showWhatsNew() }

    @objc private func openHelp() {
        NSWorkspace.shared.open(Help.url)
    }

    @objc private func showTerminalCommand() {
        NSApp.activate(ignoringOtherApps: true)
        TerminalCommand.show()
    }

    @objc private func checkForUpdates() {
        UpdateCheck.checkNow()
    }

    /// O aplikácii: verzia appky a rsyncu, licencia a odkaz na zdrojové kódy (štandardné okno macOS).
    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        let tool = RsyncTool.current
        let small = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let base: [NSAttributedString.Key: Any] = [.font: small, .foregroundColor: NSColor.labelColor, .paragraphStyle: style]
        let credits = NSMutableAttributedString(
            string: L("Dvojpanelový správca súborov nad rsyncom") + "\n\nrsync \(tool.version) – \(tool.path)\n" + L("Licencia MIT") + "\n",
            attributes: base)
        var link = base
        link[.link] = URL(string: "https://github.com/Lacike007/rsync-commander")!
        credits.append(NSAttributedString(string: "github.com/Lacike007/rsync-commander", attributes: link))
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Rsync Commander",
            .applicationVersion: UpdateCheck.currentVersion,
            .version: "",
            .credits: credits,
        ])
    }

    @objc private func showDependencies() {
        Dependencies.show()
    }

    @objc private func showFeatures() { Features.show() }

    /// Skryje (nie len zašedne) položky ponúk skupín, ktoré človek vypol v okne Funkcie a doplnky. Pravé tlačidlo a rýchle akcie
    /// kontrolujú to isté pri každom otvorení.
    func applyFeatureVisibility() {
        let content = Features.content, hidden = Features.hidden
        func off(_ key: String) -> Bool { Features.menuHidden(content, hidden: hidden, key: key) }
        let byCommand: [Int: String] = [WindowCommand.askAI.rawValue: "ai", WindowCommand.aiAgent.rawValue: "ai", WindowCommand.tidy.rawValue: "ai",
                                        WindowCommand.aiPlan.rawValue: "ai", WindowCommand.translate.rawValue: "translate",
                                        WindowCommand.translateHelp.rawValue: "translate", WindowCommand.sendToTV.rawValue: "tv", WindowCommand.cloud.rawValue: "cloud"]
        guard let main = NSApp.mainMenu else { return }
        for top in main.items {
            guard let menu = top.submenu else { continue }
            for item in menu.items where item.action == #selector(windowCommand(_:)) {
                if let key = byCommand[item.tag] { item.isHidden = off(key) || (item.tag == WindowCommand.translateHelp.rawValue && TranslateUI.menuState().ready) }
            }
            if menu === aiMenuRef {
                aiSettingsItemRef?.isHidden = off("ai")
                glossaryItemRef?.isHidden = off("translate")
                top.isHidden = off("ai") && off("translate")
            }
            let kinds = menu.items.map { $0.isSeparatorItem ? "sep" : ($0.isHidden ? "hidden" : "item") }
            if kinds.contains("hidden") || menu === aiMenuRef {
                let keep = Features.tidySeparators(kinds)
                for (index, item) in menu.items.enumerated() where item.isSeparatorItem { item.isHidden = !keep[index] }
            }
        }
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
        printf '\\033]0;%s\\007' \(RsyncCommand.shellQuote(String(job.options.shortTitle.unicodeScalars.filter { $0.value >= 0x20 && $0.value != 0x7f })))
        echo \(RsyncCommand.shellQuote(L("Náhľad priebehu – Ctrl+C alebo zatvorenie okna prenos NEPRERUŠÍ (prenos zrušíte z ikony v menu lište).")))
        echo
        # Riadiace znaky zo servera či z názvov súborov sa do Terminálu nepúšťajú (okrem nového riadka a tabulátora).
        tail -n +1 -f \(log) > >(LC_ALL=C tr -d '\\000-\\010\\013\\014\\016-\\037\\177') &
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
        if (try? TerminalApp.chosen.open(folder: NSHomeDirectory(), script: url)) == nil {
            NSWorkspace.shared.open(job.logURL)
        }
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

    private func offerWithoutTooBig(_ job: RsyncJob) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("Súbory nad 4 GB sa na FAT32 nezmestia")
        alert.informativeText = job.tooBig.prefix(10).joined(separator: "\n")
            + (job.tooBig.count > 10 ? "\n(+\(job.tooBig.count - 10))" : "")
            + "\n\n" + L("Nič sa zatiaľ neprenieslo. Ostatné sa dá preniesť bez nich; pre veľké súbory použite disk exFAT.")
        alert.addButton(withTitle: L("Preniesť ostatné"))
        alert.addButton(withTitle: L("Zrušiť"))
        guard alert.runKeyed() == .alertFirstButtonReturn else {
            // Zoznamy, ktoré úloha nechala pre tento prenos, už nikto nepotrebuje.
            for list in [job.options.skipListPath, job.options.filesFromPath].compactMap({ $0 })
            where (list as NSString).lastPathComponent.hasPrefix("rsc-") {
                try? FileManager.default.removeItem(atPath: list)
            }
            return
        }
        var options = job.options
        options.extraArgs = [options.extraArgs, FAT32Limit.skipOption].filter { !$0.isEmpty }.joined(separator: " ")
        start(options)
    }

    private func showFailure(_ job: RsyncJob, message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = L("Prenos zlyhal")
        var text = "\(job.options.shortTitle)\n\n\(message)"
        let errors = job.errorLines.suffix(5)
        if !errors.isEmpty { text += "\n\n" + errors.joined(separator: "\n") }
        if !job.differences.isEmpty {
            text += "\n\n" + job.differences.prefix(10).joined(separator: "\n")
        }
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: L("Otvoriť log"))
        if AIAPI.ready { alert.addButton(withTitle: L("Vysvetliť cez AI")) }
        switch alert.runKeyed() {
        case .alertSecondButtonReturn:
            NSWorkspace.shared.open(job.logURL)
        case .alertThirdButtonReturn:
            let lines = job.errorLines.suffix(30)
            AIAnswerController.explain(title: L("Prenos zlyhal"),
                                       details: message + (lines.isEmpty ? "" : "\n\n" + lines.joined(separator: "\n")))
        default:
            break
        }
    }

    private func notify(title: String, body: String) {
        // Mimo appky (testy) centrum oznámení nie je a jeho použitie by program ukončilo.
        guard Bundle.main.bundleIdentifier != nil else { return }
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
        jobsMenu.addItem(command(L("Naplánovať prenos…"), .scheduleJob))
        let scheduledItem = NSMenuItem(title: L("Naplánované prenosy…"), action: #selector(showTransfers as () -> Void), keyEquivalent: "")
        scheduledItem.target = self
        jobsMenu.addItem(scheduledItem)
        let backupsItem = NSMenuItem(title: L("Zálohy na disk…"), action: #selector(showDiskBackups), keyEquivalent: "")
        backupsItem.target = self
        jobsMenu.addItem(backupsItem)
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
        if menuItem.tag == WindowCommand.translate.rawValue {
            let state = TranslateUI.menuState()
            let count = commander?.translatableSelection.count ?? 0
            menuItem.title = (count > 1 ? L("Preložiť (\(count))…") : L("Preložiť…")) + state.suffix
            guard state.ready else { return false }
        }
        if menuItem.tag == WindowCommand.translateHelp.rawValue {
            menuItem.isHidden = TranslateUI.menuState().ready || Features.isMenuHidden("translate")
        }
        if menuItem.tag == WindowCommand.toggleHidden.rawValue {
            menuItem.state = commander?.showsHidden == true ? .on : .off
        }
        return window.isKeyWindow && window.attachedSheet == nil
    }

    func buildMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        let settingsItem = NSMenuItem(title: L("Nastavenia…"), action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        let aboutItem = NSMenuItem(title: L("O aplikácii Rsync Commander"), action: #selector(showAbout), keyEquivalent: "")
        aboutItem.target = self
        appMenu.addItem(aboutItem)
        appMenu.addItem(.separator())
        let updateItem = NSMenuItem(title: L("Skontrolovať aktualizácie…"), action: #selector(checkForUpdates), keyEquivalent: "")
        updateItem.target = self
        appMenu.addItem(updateItem)
        let helpersItem = NSMenuItem(title: L("Pomocné nástroje…"), action: #selector(showDependencies), keyEquivalent: "")
        helpersItem.target = self
        appMenu.addItem(helpersItem)
        let featuresItem = NSMenuItem(title: L("Funkcie a doplnky…"), action: #selector(showFeatures), keyEquivalent: "")
        featuresItem.target = self
        appMenu.addItem(featuresItem)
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
        // Rovnaké položky má okno na Linuxe a Windowse (tam v menu Súbor a Panel).
        paneMenu.addItem(command(L("Pripojiť sa k serveru…"), .connect, "k"))
        paneMenu.addItem(command(L("Cloudové úložisko…"), .cloud))
        paneMenu.addItem(command(L("Zrušiť prístup medzi servermi…"), .forgetPair, ""))
        paneMenu.addItem(command(L("Otvoriť zoznam súborov…"), .openList, ""))
        paneMenu.addItem(command(L("Náhľad"), .preview, "y"))
        paneMenu.addItem(command(L("Informácie"), .info, "i"))
        paneMenu.addItem(command(L("Poslať do TV alebo projektora…"), .sendToTV, ""))
        paneMenu.addItem(.separator())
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
        toolsMenu.addItem(command(L("Porovnať súbory…"), .diffFiles, "d", [.command, .option]))
        toolsMenu.addItem(command(L("Hľadať súbory…"), .search, "f", [.command, .shift]))
        toolsMenu.addItem(command(L("Hľadať duplicity…"), .duplicates, "f", [.command, .option, .shift]))
        toolsMenu.addItem(command(L("Hromadne premenovať…"), .multiRename, "r", [.command, .shift]))
        toolsMenu.addItem(command(L("Zmeniť dátum a atribúty…"), .attributes, "a", [.command, .option]))
        toolsMenu.addItem(command(L("Kontrolné súčty…"), .checksums, "k", [.command, .option]))
        toolsMenu.addItem(command(L("Spočítať veľkosť priečinkov"), .folderSizes, "i", [.command, .option]))
        toolsMenu.addItem(command(L("Čo zaberá miesto…"), .spaceUsage, "u", [.command, .option]))
        toolsMenu.addItem(command(L("Vymazať USB kľúč, kartu alebo externý disk…"), .wipeDevice, ""))
        toolsMenu.addItem(command(L("Premenovať USB kľúč, kartu alebo externý disk…"), .renameDevice, ""))
        toolsMenu.addItem(.separator())
        toolsMenu.addItem(command(L("Otvoriť Terminál v tomto priečinku"), .terminal, "t", [.command, .option]))
        toolsMenu.addItem(command(L("TFTP – zariadenie v sieti…"), .tftp, ""))
        toolsMenu.addItem(command(L("Sériová konzola…"), .serialConsole, ""))
        toolsItem.submenu = toolsMenu

        // AI má vlastné menu hneď za Nástrojmi (pred Úlohami).
        let aiItem = NSMenuItem()
        let aiMenu = NSMenu(title: L("AI"))
        aiMenu.addItem(command(L("Spýtať sa AI…"), .askAI, "j", [.command, .option]))
        aiMenu.addItem(command(L("Otvoriť AI agenta v tomto priečinku"), .aiAgent, "j", [.command, .option, .shift]))
        aiMenu.addItem(.separator())
        aiMenu.addItem(command(L("Roztriediť priečinok (AI)…"), .tidy, ""))
        aiMenu.addItem(command(L("Čo s označenými? (AI)…"), .aiPlan, ""))
        aiMenu.addItem(.separator())
        // Preložiť…: bez Ollamy a modelu je vypnuté (dovetok sa dopĺňa pri otvorení menu) a pod ním je „Ako nainštalovať prekladač…“.
        aiMenu.addItem(command(L("Preložiť…"), .translate, ""))
        aiMenu.addItem(command(L("Ako nainštalovať prekladač…"), .translateHelp, ""))
        let glossaries = NSMenuItem(title: L("Slovníky prekladu…"), action: #selector(showTranslateGlossaries), keyEquivalent: "")
        glossaries.target = self
        aiMenu.addItem(glossaries)
        glossaryItemRef = glossaries
        aiMenu.addItem(.separator())
        let aiSettings = NSMenuItem(title: L("Nastavenia AI…"), action: #selector(showAISettings), keyEquivalent: "")
        aiSettings.target = self
        aiMenu.addItem(aiSettings)
        aiItem.submenu = aiMenu
        aiMenuRef = aiMenu
        aiSettingsItemRef = aiSettings
        main.addItem(paneItem)
        main.addItem(toolsItem)
        main.addItem(aiItem)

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
        let tipsItem = NSMenuItem(title: L("Tipy na začiatok…"), action: #selector(showTips), keyEquivalent: "")
        tipsItem.target = self
        helpMenu.addItem(tipsItem)
        let featuresHelp = NSMenuItem(title: L("Funkcie a doplnky…"), action: #selector(showFeatures), keyEquivalent: "")
        featuresHelp.target = self
        helpMenu.addItem(featuresHelp)
        let whatsNewItem = NSMenuItem(title: L("Čo je nové…"), action: #selector(showWhatsNew), keyEquivalent: "")
        whatsNewItem.target = self
        helpMenu.addItem(whatsNewItem)
        let terminal = NSMenuItem(title: L("Terminálová verzia…"), action: #selector(showTerminalCommand), keyEquivalent: "")
        terminal.target = self
        helpMenu.addItem(terminal)
        helpMenu.addItem(.separator())
        let helpAbout = NSMenuItem(title: L("O aplikácii Rsync Commander"), action: #selector(showAbout), keyEquivalent: "")
        helpAbout.target = self
        helpMenu.addItem(helpAbout)
        helpItem.submenu = helpMenu
        main.addItem(helpItem)

        NSApp.mainMenu = main
        NSApp.helpMenu = helpMenu
        applyFeatureVisibility()
    }
}

/// Server bez rsyncu: otázka, či preniesť súbory cez SSH (tar cez ssh).
enum SSHFallback {
    static func remoteHost(_ options: JobOptions) -> String? {
        (options.sources + [options.destination]).compactMap { RemoteLocation($0)?.host }.first
    }

    static func hostWithoutRsync(_ options: JobOptions) -> String? {
        let hosts = (options.sources + [options.destination]).compactMap { RemoteLocation($0)?.host }
        return hosts.first { RemoteLister.hostsWithoutRsync.contains($0) }
    }

    static func failedForMissingRsync(_ job: RsyncJob) -> Bool {
        job.errorLines.contains { $0 == RemoteLister.missingRsyncMessage || RemoteLister.isMissingRsync($0) }
    }

    /// Opýta sa a pri súhlase zavolá `start` s úlohou cez SSH. Vráti true, ak sa prenos spustil.
    @discardableResult
    static func offer(_ options: JobOptions, host: String, start: (JobOptions) -> Void) -> Bool {
        let alert = NSAlert()
        alert.messageText = L("Na serveri „\(host)“ nie je rsync")
        guard options.mode == .copy || options.mode == .move else {
            alert.informativeText = L("Zrkadlenie a overenie potrebujú rsync aj na serveri. Nainštalujte ho tam (napr. sudo apt install rsync), alebo súbory len skopírujte – kopírovanie a presun idú aj cez SSH.")
            alert.addButton(withTitle: "OK")
            _ = alert.runKeyed()
            return false
        }
        alert.informativeText = L("Súbory sa dajú preniesť aj cez SSH (zbalia sa programom tar a na druhej strane rozbalia). Oproti rsyncu sa prenesie všetko, nielen zmeny, súbory s rovnakým menom v cieli sa prepíšu a prenos sa neoveruje kontrolnými súčtami.")
            + (options.mode == .move ? L("\n\nZdroj sa zmaže hneď po úspešnom prenose.") : "")
        alert.addButton(withTitle: options.mode == .move ? L("Presunúť cez SSH") : L("Kopírovať cez SSH"))
        alert.addButton(withTitle: L("Zrušiť"))
        guard alert.runKeyed() == .alertFirstButtonReturn else { return false }
        var ssh = options
        ssh.viaSSH = true
        ssh.verifyAfter = false
        start(ssh)
        return true
    }
}

/// Poradie otázok pri ukončení appky (čistá funkcia, aby sa dala vyskúšať): pýta sa postupne a skončí pri prvom „počkať“;
/// true len keď každá odpoveď bola „ukončiť“.
enum QuitFlow {
    /// Čo sa pri ukončení pýta: množina značiek úloh, aby sa po dialógoch dalo poznať, že sa stav zmenil.
    static func signature(wipes: [UUID], shreds: [UUID], media: [UUID], quick: [UUID], jobs: [UUID], scheduled: [UUID],
                          deletions: [UUID] = []) -> Set<String> {
        var result = Set<String>()
        for (kind, ids) in [("wipe", wipes), ("shred", shreds), ("media", media), ("quick", quick), ("job", jobs), ("delete", deletions)] {
            for id in ids { result.insert(kind + id.uuidString) }
        }
        // Naplánované prenosy sa pýtajú len keď nebeží žiadny prenos.
        if jobs.isEmpty { for id in scheduled { result.insert("sched" + id.uuidString) } }
        return result
    }

    /// Objavilo sa niečo, na čo sa používateľ nepýtal.
    static func changed(asked: Set<String>, now: Set<String>) -> Bool { !now.isSubset(of: asked) }

    static func confirmAll(_ questions: [() -> Bool]) -> Bool {
        for ask in questions where !ask() { return false }
        return true
    }
}
#endif
