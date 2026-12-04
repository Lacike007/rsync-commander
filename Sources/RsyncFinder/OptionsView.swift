import AppKit
import SwiftUI

/// Voľby rsyncu zdieľané medzi oknom a SwiftUI formulárom pod panelmi.
final class JobDraft: ObservableObject {
    @Published var options: JobOptions
    @Published var showAdvanced = false

    init(options: JobOptions) {
        self.options = options
    }
}

struct OptionsView: View {
    @ObservedObject var draft: JobDraft
    private var tool: RsyncTool { RsyncTool.current }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 18) {
                Toggle("Po prenose overiť", isOn: $draft.options.verifyAfter)
                    .help("Po prenose spustí druhý prechod s kontrolnými súčtami. Pri presune sa zdroj zmaže až po úspešnom overení.")
                Toggle("Skúška nanečisto", isOn: $draft.options.dryRun)
                    .help("Nič sa nezmení, iba sa vypíše, čo by sa stalo.")
                Toggle("Priebeh v Termináli", isOn: $draft.options.openTerminal)
                Spacer()
                Text("Limit")
                TextField("0", value: $draft.options.bwlimitMB, format: .number)
                    .frame(width: 60)
                    .multilineTextAlignment(.trailing)
                    .help("0 = bez limitu. Dá sa zmeniť aj počas prenosu z ikony v menu lište.")
                Text("MB/s")
            }

            DisclosureGroup("Ďalšie voľby", isExpanded: $draft.showAdvanced) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 18) {
                        Toggle("Archívny režim (-a)", isOn: $draft.options.archive)
                            .help("Zachová práva, vlastníka a časy.")
                        Toggle("Naviazať na čiastočné súbory (--partial)", isOn: $draft.options.partial)
                        Toggle("Kompresia (-z)", isOn: $draft.options.compress)
                            .help("Užitočné pri prenose cez sieť.")
                    }
                    HStack(spacing: 18) {
                        Toggle("Porovnávať kontrolným súčtom (--checksum)", isOn: $draft.options.checksumCompare)
                            .help("Zmeny zisťuje obsahom namiesto veľkosti a času. Pomalšie.")
                        Toggle("Rozšírené atribúty (xattr)", isOn: $draft.options.xattrs)
                        Toggle("Vynechať .DS_Store", isOn: $draft.options.excludeDSStore)
                    }
                    LabeledContent("Vynechať") {
                        TextField("vzory oddelené čiarkou, napr. *.tmp, node_modules", text: $draft.options.excludes)
                    }
                    LabeledContent("Vlastné parametre") {
                        TextField("napr. --max-size=2G -e 'ssh -p 2222'", text: $draft.options.extraArgs)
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
                .help("Príkaz, ktorý by sa spustil pri kopírovaní")
        }
    }

    private var preview: String {
        guard !draft.options.sources.isEmpty, !draft.options.destination.isEmpty else {
            return "Označte položky v aktívnom paneli – prenesú sa do priečinka v druhom paneli."
        }
        var options = draft.options
        options.mode = .copy
        return RsyncCommand.display(phase: .transfer(removeSources: false), options: options, tool: tool)
    }
}
