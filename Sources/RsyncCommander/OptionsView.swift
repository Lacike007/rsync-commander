// Len macOS: tento súbor potrebuje AppKit. Na Linuxe sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import AppKit
import SwiftUI

/// Voľby rsyncu zdieľané medzi oknom a SwiftUI formulárom pod panelmi.
final class JobDraft: ObservableObject {
    @Published var options: JobOptions
    @Published var showAdvanced = false
    let aiExclude = AIExcludeModel()

    init(options: JobOptions) {
        self.options = options
    }
}

/// ✨ pri poli Vynechať: opíšte slovami, čo vynechať, a AI doplní masky (odošle sa len veta).
final class AIExcludeModel: ObservableObject {
    @Published var open = false
    @Published var sentence = ""
    @Published var note = ""
    @Published var busy = false
}

struct AIExcludeButton: View {
    @Binding var excludes: String
    @ObservedObject var model: AIExcludeModel

    var body: some View {
        Button("✨") { model.open = true }
            .buttonStyle(.borderless)
            .help(L("Opísať slovami, čo vynechať (AI)"))
            .popover(isPresented: $model.open, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("Čo vynechať?")).bold()
                    TextField(L("napr. bez node_modules, dočasných súborov a videí"), text: $model.sentence)
                        .frame(width: 360)
                        .onSubmit(fill)
                    HStack {
                        Text(model.note.isEmpty ? L("Odošle sa len táto veta do \(AIAPI.endpointHost(AIAPI.provider)).") : model.note)
                            .font(.caption).foregroundStyle(.secondary)
                            .frame(maxWidth: 280, alignment: .leading)
                        Spacer()
                        if model.busy { ProgressView().controlSize(.small) }
                        Button(L("Vyplniť (AI)"), action: fill).disabled(model.busy || model.sentence.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                .padding(14)
            }
    }

    private func fill() {
        let text = model.sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !model.busy else { return }
        model.busy = true
        model.note = L("Čakám na odpoveď…")
        AIAPI.fill(system: "You write rsync exclude patterns for a file manager.", prompt: AIAPI.excludePrompt(String(text.prefix(500))),
                   schema: AIAPI.excludeSchema,
                   starting: { model.note = $0 ? L("Spúšťam Ollamu…") : L("Čakám na odpoveď…") }) { result in
            model.busy = false
            switch result {
            case .success(let object):
                let patterns = AIAPI.excludePatterns(object)
                guard !patterns.isEmpty else { model.note = L("AI nenavrhla žiadne masky."); return }
                let current = excludes.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                let added = patterns.filter { !current.contains($0) }
                excludes = (current + added).joined(separator: ", ")
                model.note = "✓ " + L("Doplnené: \(added.joined(separator: " "))")
                if !added.isEmpty { model.open = false }
            case .failure(let error):
                model.note = error.localizedDescription
            }
        }
    }
}

struct OptionsView: View {
    @ObservedObject var draft: JobDraft
    private var tool: RsyncTool { RsyncTool.current }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 18) {
                Toggle(L("Po prenose overiť"), isOn: $draft.options.verifyAfter)
                    .help(L("Po prenose spustí druhý prechod s kontrolnými súčtami. Pri presune sa zdroj zmaže až po úspešnom overení."))
                Toggle(L("Skúška nanečisto"), isOn: $draft.options.dryRun)
                    .help(L("Nič sa nezmení, iba sa vypíše, čo by sa stalo."))
                Toggle(L("Priebeh v Termináli"), isOn: $draft.options.openTerminal)
                Spacer()
                Text(L("Limit"))
                TextField("0", value: $draft.options.bwlimitMB, format: .number)
                    .frame(width: 60)
                    .multilineTextAlignment(.trailing)
                    .help(L("0 = bez limitu. Dá sa zmeniť aj počas prenosu z ikony v menu lište."))
                Text(L("MB/s"))
            }

            DisclosureGroup(L("Ďalšie voľby"), isExpanded: $draft.showAdvanced) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 18) {
                        Toggle(L("Archívny režim (-a)"), isOn: $draft.options.archive)
                            .help(L("Zachová práva, vlastníka a časy."))
                        Toggle(L("Naviazať na čiastočné súbory (--partial)"), isOn: $draft.options.partial)
                        Toggle(L("Kompresia (-z)"), isOn: $draft.options.compress)
                            .help(L("Užitočné pri prenose cez sieť."))
                    }
                    HStack(spacing: 18) {
                        Toggle(L("Porovnávať kontrolným súčtom (--checksum)"), isOn: $draft.options.checksumCompare)
                            .help(L("Zmeny zisťuje obsahom namiesto veľkosti a času. Pomalšie."))
                        Toggle(L("Rozšírené atribúty (xattr)"), isOn: $draft.options.xattrs)
                        Toggle(L("Vynechať .DS_Store"), isOn: $draft.options.excludeDSStore)
                    }
                    LabeledContent(L("Vynechať")) {
                        HStack(spacing: 6) {
                            TextField(L("vzory oddelené čiarkou, napr. *.tmp, node_modules"), text: $draft.options.excludes)
                            if AIAPI.ready { AIExcludeButton(excludes: $draft.options.excludes, model: draft.aiExclude) }
                        }
                    }
                    LabeledContent(L("Vlastné parametre")) {
                        TextField(L("napr. --max-size=2G -e 'ssh -p 2222'"), text: $draft.options.extraArgs)
                    }
                }
                .padding(.top, 4)
            }

            Text(preview)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(L("Príkaz, ktorý by sa spustil pri kopírovaní"))
        }
    }

    private var preview: String {
        guard !draft.options.sources.isEmpty, !draft.options.destination.isEmpty else {
            return L("Označte položky v aktívnom paneli – prenesú sa do priečinka v druhom paneli.")
        }
        var options = draft.options
        options.mode = .copy
        return RsyncCommand.display(phase: .transfer(removeSources: false), options: options, tool: tool)
    }
}
#endif
