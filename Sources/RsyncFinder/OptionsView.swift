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
                Text("MB/s")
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
                        TextField(L("vzory oddelené čiarkou, napr. *.tmp, node_modules"), text: $draft.options.excludes)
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
