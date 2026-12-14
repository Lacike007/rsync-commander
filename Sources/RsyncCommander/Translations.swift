// Anglické preklady. Kľúčom je slovenský zdrojový text, kde každá interpolácia je nahradená %@.
// V preklade sa dá poradie argumentov zmeniť zápisom %1$@, %2$@.
// Súbor generuje scripts/l10n/wrap.py z scripts/l10n/en.py – needitovať ručne.
enum Translations {
    static let en: [String: String] = [
        "V sieti…":
            "Nearby…",
        "Nájde počítače v miestnej sieti, ktoré ohlasujú SSH alebo zdieľanie súborov (Bonjour / mDNS)":
            "Finds computers on the local network that announce SSH or file sharing (Bonjour / mDNS)",
        "V sieti sa nič nenašlo (SSH, SMB)":
            "Nothing found on the network (SSH, SMB)",
        "Zmeniť dátum a atribúty…":
            "Change Date and Attributes…",
        "Zmeniť dátum a atribúty":
            "Change Date and Attributes",
        "Aj všetko v označených priečinkoch":
            "Also everything inside the selected folders",
        "Nemeniť":
            "Keep",
        "Teraz":
            "Now",
        "Podľa EXIF (dátum fotenia)":
            "From EXIF (date taken)",
        "Nastaviť na:":
            "Set to:",
        "Zapnúť":
            "Turn On",
        "Vypnúť":
            "Turn Off",
        "Dátum zmeny:":
            "Date modified:",
        "Len na čítanie:":
            "Read-only:",
        "Skrytý:":
            "Hidden:",
        "Spustiteľný:":
            "Executable:",
        "Použiť":
            "Apply",
        "Zmenené: %@":
            "Changed: %@",
        "bez dátumu v EXIF: %@":
            "without an EXIF date: %@",
        "nepodarilo sa: %@ (napr. %@)":
            "failed: %@ (e.g. %@)",
        "Atribúty sa menia na tomto počítači":
            "Attributes Are Changed on This Computer",
        "Označte súbory alebo priečinky, ktorým chcete zmeniť dátum či atribúty.":
            "Select the files or folders whose date or attributes you want to change.",
        "V priečinku je podpriečinok s menom „%@“ – zvoľte iný názov.":
            "There is a subfolder named “%@” in the folder – choose another name.",
        "TFTP – zariadenie v sieti…":
            "TFTP – Network Device…",
        "TFTP pracuje s priečinkom na tomto počítači":
            "TFTP Works with a Folder on This Computer",
        "súbor sa nenašiel":
            "file not found",
        "prístup odmietnutý":
            "access denied",
        "zariadeniu došlo miesto":
            "the device is out of space",
        "súbor už existuje":
            "the file already exists",
        "Adresa „%@“ sa nenašla.":
            "The address “%@” was not found.",
        "Prenos bol zrušený.":
            "The transfer was cancelled.",
        "Zariadenie odmietlo prenos: %@":
            "The device refused the transfer: %@",
        "Zariadenie neodpovedá. Skontrolujte adresu, či na ňom beží TFTP server (UDP port 69) a či ho nezablokoval firewall.":
            "The device does not answer. Check the address, that a TFTP server runs on it (UDP port 69) and that no firewall blocks it.",
        "Súbor sa nedá prečítať.":
            "The file cannot be read.",
        "Súbor je pre TFTP priveľký.":
            "The file is too large for TFTP.",
        "Súbor sa nedá zapísať.":
            "The file cannot be written.",
        "TFTP – zariadenie v sieti":
            "TFTP – Network Device",
        "Na nahranie firmvéru alebo konfigurácie do switcha, routera, telefónu a pod. a na stiahnutie súboru z neho. TFTP nemá heslo ani šifrovanie – používajte ho len v miestnej sieti.":
            "For uploading firmware or a configuration to a switch, router, phone etc. and downloading a file from it. TFTP has no password and no encryption – use it only on your local network.",
        "Odoslať súbor do zariadenia":
            "Send a File to the Device",
        "Stiahnuť súbor zo zariadenia":
            "Get a File from the Device",
        "napr. firmware.bin":
            "e.g. firmware.bin",
        "Zariadenie:":
            "Device:",
        "Port:":
            "Port:",
        "Smer:":
            "Direction:",
        "Názov v zariadení:":
            "Name on the device:",
        "Odoslať":
            "Send",
        "Stiahnuť":
            "Get",
        "Odošle sa: %@":
            "Will send: %@",
        "Uloží sa do: %@":
            "Will save to: %@",
        "Port je číslo od 1 do 65535.":
            "The port is a number from 1 to 65535.",
        "Zadajte adresu zariadenia, napr. 192.168.1.1.":
            "Enter the device's address, e.g. 192.168.1.1.",
        "Zadajte názov súboru v zariadení.":
            "Enter the file name on the device.",
        "„%@“ už v priečinku je":
            "“%@” Is Already in the Folder",
        "Prepísať ho súborom zo zariadenia?":
            "Replace it with the file from the device?",
        "Odosielam…":
            "Sending…",
        "Sťahujem…":
            "Downloading…",
        "✓ Odoslané.":
            "✓ Sent.",
        "✓ Stiahnuté do „%@“.":
            "✓ Saved to “%@”.",
        "Hľadať duplicity…":
            "Find Duplicates…",
        "Hľadať duplicity":
            "Find Duplicates",
        "Duplicity sa hľadajú na tomto počítači":
            "Duplicates Are Searched on This Computer",
        "Otvorte v paneli priečinok na disku.":
            "Open a folder on your disk in the pane.",
        "Prechádzam súbory: %@":
            "Scanning files: %@",
        "Porovnávam obsah: %@ z %@":
            "Comparing contents: %@ of %@",
        "Rovnaký obsah v priečinku %@ a jeho podpriečinkoch":
            "Identical content in %@ and its subfolders",
        "Označiť všetky okrem najstaršieho":
            "Mark All but the Oldest",
        "V každej skupine ostane neoznačený najstarší súbor (zvyčajne originál).":
            "In every group the oldest file (usually the original) stays unmarked.",
        "Ukázať v paneli":
            "Show in Pane",
        "Presunúť označené do koša…":
            "Move Marked to Trash…",
        "Žiadne duplicity sa nenašli.":
            "No duplicates found.",
        "Skupín: %@, navyše zaberajú %@":
            "Groups: %@, wasting %@",
        "označené: %@ (%@)":
            "marked: %@ (%@)",
        "V niektorej skupine sú označené všetky súbory":
            "All Files Are Marked in Some Group",
        "Aspoň jeden súbor z každej skupiny musí ostať. Odznačte ho a skúste znova.":
            "At least one file of each group has to stay. Unmark it and try again.",
        "Z koša ich ešte môžete vrátiť.":
            "You can still restore them from the Trash.",
        "Presunúť do koša":
            "Move to Trash",
        "Do koša sa nepodarilo presunúť: %@":
            "Could not move to the Trash: %@",
        "%@ × %@":
            "%@ × %@",
        "Porovnať súbory…":
            "Compare Files…",
        "Porovnať sa dajú súbory na tomto počítači":
            "Only Files on This Computer Can Be Compared",
        "Ktoré súbory porovnať?":
            "Which Files to Compare?",
        "Označte dva súbory v jednom paneli, alebo súbor v každom paneli (prípadne rovnomenný súbor v druhom paneli).":
            "Select two files in one pane, or a file in each pane (or a file with the same name in the other pane).",
        "Súbor „%@“ sa nedá prečítať.":
            "“%@” cannot be read.",
        "Súbor „%@“ je na porovnanie priveľký (viac ako 50 MB).":
            "“%@” is too large to compare (over 50 MB).",
        "Jeden súbor je začiatkom druhého, druhý je dlhší.":
            "One file is the beginning of the other; the other one is longer.",
        "Súbory sa líšia: %@":
            "The files differ: %@",
        "prvý rozdiel je na bajte %@":
            "the first difference is at byte %@",
        "Porovnať súbory":
            "Compare Files",
        "Otvoriť v…":
            "Open In…",
        "✓ Súbory sú rovnaké.":
            "✓ The files are identical.",
        "Riadky navyše: %@, chýbajúce: %@":
            "Lines added: %@, removed: %@",
        "(výpis je skrátený)":
            "(output truncated)",
        "Porovnať tieto dva súbory":
            "Compare These Two Files",
        "Porovnať s druhým panelom":
            "Compare with the Other Pane",
        "Vlastná adresa":
            "Custom Address",
        "Zhrň obsah v niekoľkých bodoch.":
            "Summarize the content in a few bullet points.",
        "Prelož do slovenčiny.":
            "Translate into English.",
        "Skontroluj gramatiku a chyby a navrhni opravy.":
            "Check the grammar and mistakes and suggest fixes.",
        "Popíš, čo je na obrázku.":
            "Describe what is in the picture.",
        "Vysvetli, čo robí tento kód alebo skript.":
            "Explain what this code or script does.",
        "Vytiahni dôležité údaje (dátumy, sumy, mená) do tabuľky.":
            "Extract the important data (dates, amounts, names) into a table.",
        "Navrhni výstižnejšie názvy týchto súborov.":
            "Suggest more fitting names for these files.",
        "%@ nie je nainštalovaný. Návod: %@":
            "%@ is not installed. How to install: %@",
        "Vložiť obsah textových súborov priamo do otázky":
            "Put the contents of the text files right into the question",
        "Otvoriť v appke Claude":
            "Open in the Claude App",
        "Spýtať sa AI":
            "Ask AI",
        "Služba:":
            "Service:",
        "Hotová otázka…":
            "Ready-made question…",
        "Čo má AI so súbormi urobiť?":
            "What should the AI do with the files?",
        "Nastavenia AI…":
            "AI Settings…",
        "Otvoriť %@":
            "Open %@",
        "Otvorí sa %@ s vašou otázkou aj obsahom súborov. Pred odoslaním ju ešte uvidíte a môžete upraviť.":
            "%@ opens with your question and the contents of the files. You will see it and can edit it before sending.",
        "Otvorí sa %@ s vašou otázkou. Súbory budú v schránke – v okne AI ich vložte (⌘V) alebo ich tam pretiahnite z panela. Odošlete až vy.":
            "%@ opens with your question. The files will be on the clipboard – paste them in the AI window (⌘V) or drag them there from the pane. You send it yourself.",
        "Otvorí sa %@. Súbory budú v schránke – vložte ich (⌘V) alebo ich tam pretiahnite z panela.":
            "%@ opens. The files will be on the clipboard – paste them (⌘V) or drag them there from the pane.",
        "Otázka je na odkaz pridlhá.":
            "The question is too long for a link.",
        "%@ nevie prevziať otázku z odkazu.":
            "%@ cannot take a question from a link.",
        "Otázka aj obsah súborov budú v schránke – v okne AI ich vložte (⌘V).":
            "The question and the contents of the files will be on the clipboard – paste them in the AI window (⌘V).",
        "Otázka bude v schránke – vložte ju (⌘V) a súbory tam pretiahnite z panela.":
            "The question will be on the clipboard – paste it (⌘V) and drag the files there from the pane.",
        "Zobrazovať AI v menu po pravom kliku":
            "Show AI in the right-click menu",
        "Claude otvárať v appke Claude (ak je nainštalovaná)":
            "Open Claude in the Claude app (when installed)",
        "Rsync Commander vie poslať súbory do AI, ktorú už používate – Claude, ChatGPT alebo Gemini. Netreba žiadny kľúč ani nastavovanie: appka otvorí okno služby v prehliadači (alebo v appke Claude) s vašou otázkou a súbory dá do schránky, odkiaľ ich vložíte (⌘V) alebo ich pretiahnete z panela. Sama nič neodosiela – o odoslaní rozhodnete vy v okne AI.":
            "Rsync Commander can hand files to the AI you already use – Claude, ChatGPT or Gemini. No key and no setup needed: the app opens the service in your browser (or in the Claude app) with your question and puts the files on the clipboard, so you paste them (⌘V) or drag them from the pane. It sends nothing by itself – you decide in the AI window.",
        "Ako na to: označte súbory → pravý klik → AI → Spýtať sa AI… Vyberte hotovú otázku (zhrnutie, preklad, kontrola chýb, popis obrázka …) alebo napíšte vlastnú. Prihlásiť sa treba v prehliadači, ako pri bežnom používaní služby.":
            "How: select files → right-click → AI → Ask AI… Pick a ready-made question (summary, translation, proofreading, describe a picture …) or write your own. Sign in to the service in your browser as usual.",
        "Predvolená služba:":
            "Default service:",
        "Vlastná adresa:":
            "Custom address:",
        "Napríklad firemný ChatGPT alebo iná služba na vlastnej adrese (len https). {prompt} sa nahradí otázkou; bez neho sa otázka dá do schránky.":
            "For example a company ChatGPT or another service at its own address (https only). {prompt} is replaced with the question; without it the question goes to the clipboard.",
        "Appka Claude sa nenašla.":
            "The Claude app was not found.",
        "Appka Claude":
            "Claude App",
        "Agent:":
            "Agent:",
        "AI agent pracuje priamo so súbormi v priečinku: vie ich čítať, upravovať, premenovať či triediť – na všetko sa najprv opýta. Spustí sa v Termináli cez pravý klik → AI → Otvoriť AI agenta v tomto priečinku (alebo Nástroje → Otvoriť AI agenta v tomto priečinku). Inštaluje sa raz podľa návodu na odkaze; Claude Code vyžaduje predplatné Claude alebo účet API.":
            "An AI agent works with the files in the folder directly: it can read, edit, rename or sort them – and asks before doing anything. It starts in Terminal via right-click → AI → Open AI Agent in This Folder (or Tools → Open AI Agent in This Folder). Install it once following the link; Claude Code needs a Claude subscription or an API account.",
        "Čo do AI vložíte, spracuje daná služba podľa svojich podmienok. Citlivé a firemné súbory posielajte len tam, kde to smiete (napr. do firemného ChatGPT).":
            "Whatever you put into an AI is processed by that service under its terms. Send sensitive and company files only where you are allowed to (e.g. your company ChatGPT).",
        "AI v prehliadači":
            "AI in the Browser",
        "AI agent v Termináli":
            "AI Agent in Terminal",
        "Návod na inštaláciu":
            "Installation Guide",
        "✓ Nainštalovaný: %@":
            "✓ Installed: %@",
        "Dokumentácia":
            "Documentation",
        "Nie je nainštalovaný.":
            "Not installed.",
        "Spýtať sa AI…":
            "Ask AI…",
        "Otvoriť AI agenta v tomto priečinku":
            "Open AI Agent in This Folder",
        "AI funguje so súbormi na tomto počítači":
            "AI Works with Files on This Computer",
        "Súbory zo servera alebo z archívu najprv skopírujte na disk.":
            "Copy files from a server or an archive to your disk first.",
        "Označte súbory, s ktorými má AI pracovať. Priečinky sa do AI vložiť nedajú – na prácu s celým priečinkom je AI agent (Nástroje → Otvoriť AI agenta v tomto priečinku).":
            "Select the files the AI should work with. Folders cannot be put into an AI – for a whole folder use the AI agent (Tools → Open AI Agent in This Folder).",
        "AI agent sa spúšťa v priečinku na tomto počítači":
            "The AI Agent Runs in a Folder on This Computer",
        "Na serveri ho spustíte sami v Termináli (Nástroje → Otvoriť Terminál v tomto priečinku), ak je tam nainštalovaný.":
            "On a server start it yourself in Terminal (Tools → Open Terminal in This Folder) if it is installed there.",
        "Všeobecné":
            "General",
        "Kontrolné súčty…":
            "Checksums…",
        "Overiť kontrolné súčty…":
            "Verify Checksums…",
        "Kontrolné súčty":
            "Checksums",
        "V priečinku %@":
            "In the folder %@",
        "Očakávaný súčet – vložte ho napr. zo stránky na stiahnutie":
            "Expected checksum – paste it e.g. from the download page",
        "Algoritmus:":
            "Algorithm:",
        "Porovnať s:":
            "Compare with:",
        "Kontrolný súčet":
            "Checksum",
        "Výsledok":
            "Result",
        "Overiť podľa súboru…":
            "Verify from File…",
        "Načíta súbor so súčtami (SHA256SUMS, súbor.iso.sha256 …) a overí súbory v ňom uvedené":
            "Reads a checksum file (SHA256SUMS, file.iso.sha256 …) and verifies the files listed in it",
        "Hľadať na VirusTotal":
            "Look Up on VirusTotal",
        "Otvorí v prehliadači výsledok kontroly súboru podľa jeho súčtu. Súbor sa nikam neodosiela.":
            "Opens the scan result for the file's checksum in the browser. The file itself is not uploaded anywhere.",
        "Uložiť…":
            "Save…",
        "Uloží súčty do súboru, ktorý prečíta aj sha256sum -c":
            "Saves the checksums to a file that sha256sum -c can read",
        "%@ sa na serveri počítať nedá – zvoľte SHA-256, SHA-1, MD5 alebo SHA-512.":
            "%@ cannot be computed on a server – choose SHA-256, SHA-1, MD5 or SHA-512.",
        "Počítam na serveri…":
            "Computing on the server…",
        "Počítam %@ z %@…":
            "Computing %@ of %@…",
        "Počítam…":
            "Computing…",
        "nezhoduje sa: %@":
            "mismatch: %@",
        "nedá sa prečítať: %@":
            "unreadable: %@",
        "zhoduje sa: %@":
            "match: %@",
        "Žiadne súbory.":
            "No files.",
        "Hotovo. Na porovnanie vložte očakávaný súčet.":
            "Done. Paste the expected checksum to compare.",
        "✓ Súčet sa zhoduje.":
            "✓ The checksum matches.",
        "✓ Všetky súčty sa zhodujú (%@).":
            "✓ All checksums match (%@).",
        "Vyberte súbor so súčtami (SHA256SUMS, súbor.iso.sha256 …)":
            "Choose a checksum file (SHA256SUMS, file.iso.sha256 …)",
        "Súbor so súčtami musí byť v priečinku panela.":
            "The checksum file must be in the pane's folder.",
        "V súbore „%@“ sa nenašli žiadne súčty.":
            "No checksums were found in “%@”.",
        "Súčty sú zo súboru „%@“":
            "Checksums come from “%@”",
        "Súčet je v schránke.":
            "The checksum is on the clipboard.",
        "Súčty sú v schránke (%@).":
            "The checksums are on the clipboard (%@).",
        "Uložené do „%@“.":
            "Saved to “%@”.",
        "✓ zhoduje sa":
            "✓ matches",
        "✗ nezhoduje sa":
            "✗ does not match",
        "nedá sa prečítať":
            "cannot be read",
        "chýba alebo sa nedá prečítať":
            "missing or cannot be read",
        "očakávaný: ":
            "expected: ",
        "Nie sú označené žiadne súbory":
            "No Files Selected",
        "Označte súbory, ktorým chcete spočítať kontrolný súčet, alebo súbor so súčtami (napr. SHA256SUMS).":
            "Select the files to checksum, or a checksum file (e.g. SHA256SUMS).",
        "Na serveri sa počítajú len súbory":
            "Only Files Are Checked on a Server",
        "Označte súbory – priečinky na serveri sa neprechádzajú.":
            "Select files – folders on a server are not scanned.",
        "Ukončením sa prebiehajúce prenosy zrušia. Neskôr sa dajú spustiť znova a rsync naviaže tam, kde skončil.":
            "Quitting cancels the running transfers. You can start them again later and rsync will pick up where it left off.",
        "Ukončiť a zrušiť prenosy":
            "Quit and Cancel Transfers",
        "Nechať bežať":
            "Keep Running",
        "Neboli vybrané žiadne súbory.":
            "No files were selected.",
        "obsah priečinka „%@“":
            "the contents of “%@”",
        "Zrkadlenie maže súbory v cieli":
            "Mirroring deletes files in the destination",
        "Priečinok „%@“ sa stane presnou kópiou priečinka „%@“. Všetko, čo je v cieli navyše, sa ZMAŽE. Nedá sa to vrátiť.":
            "“%@” will become an exact copy of “%@”. Anything extra in the destination will be DELETED. This cannot be undone.",
        "Do „%@“ sa zrkadlí %@. V rovnomenných priečinkoch v cieli sa ZMAŽE všetko, čo nie je v zdroji. Nedá sa to vrátiť.":
            "%2$@ will be mirrored into “%1$@”. In the folders of the same name in the destination, everything that is not in the source will be DELETED. This cannot be undone.",
        "Najprv skúška nanečisto":
            "Dry Run First",
        "Zrkadliť":
            "Mirror",
        "Zrušiť":
            "Cancel",
        "Presunúť %@?":
            "Move %@?",
        "Cieľ: %@\n\n":
            "Destination: %@\n\n",
        "Zdroj sa zmaže až po úspešnom overení kontrolnými súčtami.":
            "The source is deleted only after checksum verification succeeds.",
        "Overenie je vypnuté – zdrojové súbory sa mažú hneď po prenesení.":
            "Verification is off – source files are deleted as soon as they are transferred.",
        "Presunúť":
            "Move",
        "rsync zlyhal":
            "rsync failed",
        "overujem…":
            "verifying…",
        "Otvoriť okno s panelmi…":
            "Open Commander Window…",
        "Vymazať dokončené zo zoznamu":
            "Clear Finished Transfers",
        "Otvoriť priečinok s logmi":
            "Open Logs Folder",
        "Nainštalovať novší rsync…":
            "Install a Newer rsync…",
        "Ukončiť Rsync Commander":
            "Quit Rsync Commander",
        "Pokračovať":
            "Resume",
        "Pozastaviť":
            "Pause",
        "Limit rýchlosti":
            "Speed Limit",
        "Bez limitu":
            "No Limit",
        "Zobraziť priebeh v Termináli":
            "Show Progress in Terminal",
        "Otvoriť log":
            "Open Log",
        "Ukázať cieľ vo Finderi":
            "Show Destination in Finder",
        "Odstrániť zo zoznamu":
            "Remove from List",
        "Podľa systému":
            "System Default",
        "Náhľad priebehu – Ctrl+C alebo zatvorenie okna prenos NEPRERUŠÍ (prenos zrušíte z ikony v menu lište).":
            "Progress preview – Ctrl+C or closing this window does NOT stop the transfer (cancel it from the menu bar icon).",
        "Zdroj a cieľ sa zhodujú":
            "Source and destination match",
        "Kontrolné súčty všetkých súborov sedia.\n\n%@":
            "The checksums of all files match.\n\n%@",
        "Nájdených rozdielov: %@":
            "Differences found: %@",
        "\n… a ďalších %@":
            "\n… and %@ more",
        "Tieto položky v cieli chýbajú alebo sa líšia (> súbor by sa preniesol, *deleting je v cieli navyše):\n\n%@":
            "These items are missing or different in the destination (> the file would be transferred, *deleting is extra in the destination):\n\n%@",
        "Prenos zlyhal":
            "Transfer Failed",
        "Úpravy":
            "Edit",
        "Späť":
            "Undo",
        "Vystrihnúť":
            "Cut",
        "Kopírovať":
            "Copy",
        "Vložiť":
            "Paste",
        "Vybrať všetko":
            "Select All",
        "Skryté súbory":
            "Hidden files",
        "Nový priečinok  F7":
            "New Folder  F7",
        "Vytvorí priečinok v aktívnom paneli (F7 alebo ⇧⌘N)":
            "Creates a folder in the active pane (F7 or ⇧⌘N)",
        "Premenovať  F2":
            "Rename  F2",
        "Premenuje označenú položku v aktívnom paneli (F2 alebo ⇧F6)":
            "Renames the selected item in the active pane (F2 or ⇧F6)",
        "Zmazať  F8":
            "Delete  F8",
        "Zmaže označené položky v aktívnom paneli vrátane obsahu priečinkov (F8 alebo ⌘⌫)":
            "Deletes the selected items in the active pane, including folder contents (F8 or ⌘⌫)",
        "Vymeniť panely":
            "Swap panes",
        "Vymeniť obsah panelov":
            "Swap the two panes",
        "Otvoriť v druhom paneli rovnaký priečinok ako v aktívnom":
            "Open the active pane's folder in the other pane",
        "Obnoviť":
            "Refresh",
        "Obnoviť oba panely (⌘R)":
            "Refresh both panes (⌘R)",
        "Zdroj musí byť lokálny priečinok":
            "The source must be a local folder",
        "Vzdialené umiestnenie sa dá použiť iba ako cieľ. Prepnite sa do panela s lokálnymi súbormi.":
            "A remote location can only be used as a destination. Switch to the pane with local files.",
        "Nie je nič označené":
            "Nothing is selected",
        "skopírovať":
            "copy",
        "presunúť":
            "move",
        "Označte v aktívnom paneli súbory alebo priečinky, ktoré chcete %@.":
            "Select the files or folders you want to %@ in the active pane.",
        "Oba panely ukazujú ten istý priečinok":
            "Both panes show the same folder",
        "V druhom paneli otvorte cieľový priečinok.":
            "Open the destination folder in the other pane.",
        "Zdroj a cieľ sú rovnaké":
            "Source and destination are the same",
        "Označené položky už v cieľovom priečinku sú. V druhom paneli otvorte iný priečinok.":
            "The selected items are already in the destination folder. Open a different folder in the other pane.",
        "Cieľ je vnútri zdroja":
            "The destination is inside the source",
        "Cieľový priečinok leží v jednej z označených položiek.":
            "The destination folder is inside one of the selected items.",
        "Tu sa priečinok vytvoriť nedá":
            "A folder can't be created here",
        "Vo vzdialenom umiestnení sa priečinky vytvárať nedajú. Pri kopírovaní si rsync cieľový priečinok vytvorí sám.":
            "Folders can't be created in a remote location. When copying, rsync creates the destination folder itself.",
        "Nový priečinok":
            "New Folder",
        "Vytvorí sa v: %@":
            "It will be created in: %@",
        "Vytvoriť":
            "Create",
        "Priečinok sa nepodarilo vytvoriť":
            "The folder could not be created",
        "Označených je viac položiek":
            "More than one item is selected",
        "Na premenovanie označte v aktívnom paneli práve jednu položku.":
            "To rename, select exactly one item in the active pane.",
        "Premenovať „%@“":
            "Rename “%@”",
        "V priečinku: %@":
            "In folder: %@",
        "Premenovať":
            "Rename",
        "Neplatný názov":
            "Invalid name",
        "Názov nesmie obsahovať lomku.":
            "The name can't contain a slash.",
        "Názov je už použitý":
            "The name is already taken",
        "V tomto priečinku už existuje položka „%@“.":
            "An item named “%@” already exists in this folder.",
        "Premenovanie zlyhalo":
            "Renaming failed",
        "Označte v aktívnom paneli položky, ktoré chcete zmazať.":
            "Select the items you want to delete in the active pane.",
        "Zmazať „%@“?":
            "Delete “%@”?",
        "Z priečinka %@:\n\n%@":
            "From folder %@:\n\n%@",
        "\n\nPriečinky sa zmažú aj s celým obsahom.":
            "\n\nFolders are deleted together with everything inside them.",
        "\n\nZ Koša sa dajú položky obnoviť, zmazanie natrvalo sa vrátiť nedá.":
            "\n\nItems can be restored from the Trash; deleting permanently cannot be undone.",
        "Presunúť do Koša":
            "Move to Trash",
        "Zmazať natrvalo":
            "Delete Permanently",
        "Mažem %@…":
            "Deleting %@…",
        "Zmazané natrvalo: %@":
            "Permanently deleted: %@",
        "Presunuté do Koša: %@":
            "Moved to Trash: %@",
        "Niektoré položky sa nepodarilo zmazať":
            "Some items could not be deleted",
        "\n\nNa niektorých diskoch Kôš nie je – skúste Zmazať natrvalo.":
            "\n\nSome volumes have no Trash – try Delete Permanently.",
        "O úroveň vyššie":
            "Up One Level",
        "O úroveň vyššie (⌫)":
            "Up one level (⌫)",
        "Obľúbené priečinky a disky":
            "Favorite folders and volumes",
        "/cesta alebo user@server:/cesta":
            "/path or user@server:/path",
        "Vybrať priečinok…":
            "Choose a folder…",
        "Názov":
            "Name",
        "Veľkosť":
            "Size",
        "Zmenené":
            "Modified",
        "Otvoriť":
            "Open",
        "Vzdialené umiestnenie – obsah sa nezobrazuje, dá sa použiť iba ako cieľ.":
            "Remote location – contents are not shown; it can only be used as a destination.",
        "Priečinok sa nedá načítať: %@":
            "The folder can't be read: %@",
        "označené %@ z %@":
            "%@ of %@ selected",
        "voľné %@":
            "%@ free",
        "Obľúbené":
            "Favorites",
        "Disky":
            "Volumes",
        "Naposledy použité ciele":
            "Recent destinations",
        "Overiť":
            "Verify",
        "Skopíruje vybrané položky do cieľa. V cieli sa nič nemaže, existujúce zhodné súbory sa preskočia.":
            "Copies the selected items to the destination. Nothing is deleted there; identical existing files are skipped.",
        "Skopíruje položky do cieľa a potom ich zmaže zo zdroja. Ak je zapnuté overenie, zdroj sa zmaže až po úspešnom overení.":
            "Copies the items to the destination and then deletes them from the source. With verification on, the source is deleted only after verification succeeds.",
        "Urobí z cieľa presnú kópiu zdroja – v cieli ZMAŽE všetko, čo v zdroji nie je (--delete).":
            "Makes the destination an exact copy of the source – DELETES everything in the destination that is not in the source (--delete).",
        "Nič nekopíruje. Porovná zdroj s cieľom podľa kontrolných súčtov a vypíše rozdiely.":
            "Copies nothing. Compares the source with the destination by checksum and lists the differences.",
        "Mazanie zdroja":
            "Removing source",
        "Prenos":
            "Transfer",
        "Overovanie":
            "Verifying",
        "Overuje sa obsah kontrolnými súčtami…":
            "Verifying contents with checksums…",
        " · overené":
            " · verified",
        "Po prenose sa zdroj a cieľ porovnávajú kontrolnými súčtami. Pri veľkých súboroch to chvíľu trvá.":
            "After the transfer, source and destination are compared with checksums. With large files this takes a while.",
        "Zdroj a cieľ sa po prenose zhodujú (overené kontrolnými súčtami).":
            "Source and destination match after the transfer (verified with checksums).",
        "Upratovanie":
            "Cleaning up",
        "Domov":
            "Home",
        "Plocha":
            "Desktop",
        "Dokumenty":
            "Documents",
        "Stiahnuté":
            "Downloads",
        "Počítač (/)":
            "Computer (/)",
        "Po prenose overiť":
            "Verify after transfer",
        "Po prenose spustí druhý prechod s kontrolnými súčtami. Pri presune sa zdroj zmaže až po úspešnom overení.":
            "Runs a second checksum pass after the transfer. When moving, the source is deleted only after verification succeeds.",
        "Skúška nanečisto":
            "Dry run",
        "Nič sa nezmení, iba sa vypíše, čo by sa stalo.":
            "Nothing is changed; it only lists what would happen.",
        "Priebeh v Termináli":
            "Progress in Terminal",
        "Limit":
            "Limit",
        "0 = bez limitu. Dá sa zmeniť aj počas prenosu z ikony v menu lište.":
            "0 = unlimited. Can also be changed during a transfer from the menu bar icon.",
        "Ďalšie voľby":
            "More options",
        "Archívny režim (-a)":
            "Archive mode (-a)",
        "Zachová práva, vlastníka a časy.":
            "Preserves permissions, owner and times.",
        "Naviazať na čiastočné súbory (--partial)":
            "Resume partial files (--partial)",
        "Kompresia (-z)":
            "Compression (-z)",
        "Užitočné pri prenose cez sieť.":
            "Useful when transferring over a network.",
        "Porovnávať kontrolným súčtom (--checksum)":
            "Compare by checksum (--checksum)",
        "Zmeny zisťuje obsahom namiesto veľkosti a času. Pomalšie.":
            "Detects changes by content instead of size and time. Slower.",
        "Rozšírené atribúty (xattr)":
            "Extended attributes (xattr)",
        "Vynechať .DS_Store":
            "Exclude .DS_Store",
        "Vynechať":
            "Exclude",
        "vzory oddelené čiarkou, napr. *.tmp, node_modules":
            "comma-separated patterns, e.g. *.tmp, node_modules",
        "Vlastné parametre":
            "Custom arguments",
        "napr. --max-size=2G -e 'ssh -p 2222'":
            "e.g. --max-size=2G -e 'ssh -p 2222'",
        "Príkaz, ktorý by sa spustil pri kopírovaní":
            "The command that would run when copying",
        "Označte položky v aktívnom paneli – prenesú sa do priečinka v druhom paneli.":
            "Select items in the active pane – they will be transferred to the folder in the other pane.",
        "Odporúčame nainštalovať novší rsync":
            "We recommend installing a newer rsync",
        "Našiel sa len rsync vstavaný v macOS (%@). Appka s ním funguje, ale nevie ukázať celkové percentá ani zostávajúci čas – priebeh je len orientačný.":
            "Only the rsync built into macOS was found (%@). The app works with it, but it can't show overall percentage or time remaining – progress is only approximate.",
        "Tlačidlo Nainštalovať otvorí Terminál a spustí „brew install rsync“.":
            "The Install button opens Terminal and runs “brew install rsync”.",
        "Tlačidlo Nainštalovať otvorí Terminál, ktorý najprv nainštaluje Homebrew (správca balíkov z brew.sh, vypýta si heslo k Macu) a potom rsync.":
            "The Install button opens Terminal, which first installs Homebrew (the package manager from brew.sh; it asks for your Mac password) and then rsync.",
        "Nainštalovať":
            "Install",
        "Zobraziť návod":
            "Show Guide",
        "Neskôr":
            "Later",
        "Nabudúce sa nepýtať":
            "Don't ask again",
        "Rsync Commander – inštalácia rsyncu":
            "Rsync Commander – installing rsync",
        "Homebrew nie je nainštalovaný. Spúšťam oficiálny inštalátor z https://brew.sh":
            "Homebrew is not installed. Running the official installer from https://brew.sh",
        "(vypýta si heslo k Macu; inštalácia môže trvať niekoľko minút)":
            "(it asks for your Mac password; installation can take a few minutes)",
        "Inštalácia Homebrew zlyhala alebo bola prerušená.":
            "Homebrew installation failed or was interrupted.",
        "Homebrew sa nepodarilo nájsť.":
            "Homebrew could not be found.",
        "Hotovo. Vráťte sa do Rsync Commandera – nový rsync si nájde sám.":
            "Done. Go back to Rsync Commander – it will find the new rsync by itself.",
        "Inštalácia rsyncu zlyhala. Návod: https://github.com/Lacike007/rsync-commander":
            "Installing rsync failed. Guide: https://github.com/Lacike007/rsync-commander",
        "\n[pozastavené]\n":
            "\n[paused]\n",
        "\n[pokračujem]\n":
            "\n[resumed]\n",
        "bez limitu":
            "unlimited",
        "\n[zmena limitu rýchlosti: %@]\n":
            "\n[speed limit changed: %@]\n",
        "Pozastavené":
            "Paused",
        "zostáva %@":
            "%@ left",
        "✓ Zhoduje sa":
            "✓ Match",
        "✓ Hotovo":
            "✓ Done",
        " (nanečisto)":
            " (dry run)",
        "Zrušené":
            "Cancelled",
        "%@ h %@ min":
            "%@ h %@ min",
        "%@ min %@ s":
            "%@ min %@ s",
        "rsync sa nepodarilo spustiť: %@":
            "rsync could not be started: %@",
        "rsync skončil s kódom %@%@":
            "rsync exited with code %@%@",
        "\nOverenie: zdroj a cieľ sa zhodujú.\n":
            "\nVerification: source and destination match.\n",
        " – zdroj ostal nedotknutý":
            " – the source was left untouched",
        "Priečinok nie je prázdny, ostáva v zdroji: %@\n":
            "Folder is not empty, left in the source: %@\n",
        "✓ Už je medzi obľúbenými":
            "✓ Already in Favorites",
        "Pridané do obľúbených: %@":
            "Added to Favorites: %@",
        "Odobrané z obľúbených: %@":
            "Removed from Favorites: %@",
        "Do obľúbených sa dajú pridať len priečinky":
            "Only folders can be added to Favorites",
        "Pridať do obľúbených (%@)":
            "Add to Favorites (%@)",
        "Pridať do obľúbených":
            "Add to Favorites",
        "Odobrať z obľúbených (%@)":
            "Remove from Favorites (%@)",
        "Odobrať z obľúbených":
            "Remove from Favorites",
        "Zmazať":
            "Delete",
        "✓ „%@“ už je medzi obľúbenými":
            "✓ “%@” is already in Favorites",
        "Odobrať „%@“ z obľúbených":
            "Remove “%@” from Favorites",
        "Pridať „%@“ do obľúbených":
            "Add “%@” to Favorites",
        "Upraviť obľúbené":
            "Edit Favorites",
        "Obnoviť predvolené":
            "Restore Defaults",
        "Návod…":
            "How-To Guide…",
        "Návod (otvorí sa v prehliadači)":
            "How-to guide (opens in the browser)",
        "Pomocník":
            "Help",
        "Náhľad":
            "Quick Look",
        "Ukázať vo Finderi":
            "Show in Finder",
        "Prenosy…":
            "Transfers…",
        "Prenosy":
            "Transfers",
        "Nastavenia…":
            "Settings…",
        "Nastavenia":
            "Settings",
        "Okno":
            "Window",
        "Typ:":
            "Type:",
        "Okno s panelmi":
            "Commander Window",
        "Zobraziť alebo skryť výpis rsyncu":
            "Show or hide the rsync output",
        "Okno so zoznamom prenosov":
            "Window with the list of transfers",
        "Medzi dvoma servermi sa prenášať nedá":
            "Can't transfer between two servers",
        "rsync vie prenášať len medzi týmto Macom a serverom. V jednom z panelov otvorte lokálny priečinok.":
            "rsync can only transfer between this Mac and a server. Open a local folder in one of the panes.",
        "Zo servera %@:\n\n%@":
            "From server %@:\n\n%@",
        "\n\nNa serveri Kôš nie je – zmazanie sa nedá vrátiť.":
            "\n\nThere is no Trash on the server – deleting cannot be undone.",
        "Pripojiť sa k serveru":
            "Connect to Server",
        "SSH / SFTP: prehliadanie a prenos cez rsync. Použite tie isté údaje ako pre SFTP; server musí mať nainštalovaný rsync. SMB, AFP a NFS pripojí Finder ako disk a nájdete ho potom v ponuke Disky.":
            "SSH / SFTP: browsing and transfer through rsync. Use the same login details as for SFTP; the server must have rsync installed. SMB, AFP and NFS are mounted by Finder as a volume, which you then find under Volumes.",
        "SMB (Windows, NAS)":
            "SMB (Windows, NAS)",
        "/var/www  (prázdne = domovský priečinok)":
            "/var/www  (empty = home folder)",
        "Pridať do obľúbených (len SSH)":
            "Add to Favorites (SSH only)",
        "Používateľ:":
            "User:",
        "Priečinok:":
            "Folder:",
        "Pripojiť":
            "Connect",
        "Finder pripája disk – po pripojení ho nájdete v ponuke Disky.":
            "Finder is mounting the volume – once connected you will find it under Volumes.",
        "Pripojiť sa k serveru alebo sieťovému priečinku":
            "Connect to a server or network folder",
        "Pripájam sa a načítavam…":
            "Connecting and loading…",
        "Zobrazovať ikonu v menu lište":
            "Show icon in the menu bar",
        "Zapnuté: po zatvorení okna ostane appka v menu lište, kde vidno aj priebeh prenosov. Vypnuté: appka ostane v Docku ako bežná aplikácia a priebeh ukazuje okno Prenosy a odznak na ikone v Docku.":
            "On: after you close the window the app stays in the menu bar, which also shows transfer progress. Off: the app stays in the Dock like a regular application, and progress is shown in the Transfers window and as a badge on the Dock icon.",
        "Ďalšie možnosti":
            "More options",
        "Žiadne prenosy":
            "No transfers",
        "Názov v obľúbených (nepovinné)":
            "Name in Favorites (optional)",
        "nepovinné – napr. ~/.ssh/id_ed25519":
            "optional – e.g. ~/.ssh/id_ed25519",
        "Vybrať…":
            "Choose…",
        "Kľúčový súbor:":
            "Key file:",
        "Názov:":
            "Name:",
        "Importovať z FileZilly…":
            "Import from FileZilla…",
        "Kľúč je vo formáte PuTTY (.ppk)":
            "The key is in PuTTY format (.ppk)",
        "ssh v macOS tento formát nevie čítať. Preveďte ho na formát OpenSSH:\n\nbrew install putty\nputtygen kluc.ppk -O private-openssh -o ~/.ssh/kluc\n\na potom vyberte prevedený súbor.":
            "ssh on macOS cannot read this format. Convert it to OpenSSH format:\n\nbrew install putty\nputtygen key.ppk -O private-openssh -o ~/.ssh/key\n\nand then choose the converted file.",
        "Vyberte súbor so súkromným kľúčom (nie .pub)":
            "Choose the private key file (not the .pub one)",
        "Vybrať":
            "Choose",
        "Importovať miesta z FileZilly?":
            "Import sites from FileZilla?",
        "Miesta typu SFTP sa pridajú do obľúbených aj s portom, používateľom, kľúčovým súborom a priečinkom. Miesta typu FTP rsync nepodporuje, tie sa preskočia. Vo FileZille sa nič nezmení.":
            "SFTP sites are added to Favorites together with their port, user, key file and folder. rsync does not support FTP sites, so those are skipped. Nothing changes in FileZilla.",
        "Importovať aj uložené heslá do Kľúčenky macOS":
            "Also import saved passwords into the macOS Keychain",
        "Pridané do obľúbených (%@): ":
            "Added to Favorites (%@): ",
        "Už v obľúbených, nastavenia aktualizované (%@): ":
            "Already in Favorites, settings updated (%@): ",
        "Heslá uložené do Kľúčenky: %@":
            "Passwords saved to the Keychain: %@",
        "Preskočené (%@): ":
            "Skipped (%@): ",
        "Import z FileZilly dokončený":
            "FileZilla import finished",
        "Vo FileZille sa nenašli žiadne miesta.":
            "No sites were found in FileZilla.",
        "%@ – rsync vie len SSH/SFTP":
            "%@ – rsync only works over SSH/SFTP",
        "%@: kľúčový súbor sa nenašiel (%@)":
            "%@: key file not found (%@)",
        "%@: kľúč je vo formáte PuTTY (.ppk), ktorý ssh nevie čítať – treba ho previesť":
            "%@: the key is in PuTTY format (.ppk), which ssh cannot read – it needs converting",
        "Dôverovať tomuto serveru?":
            "Trust this server?",
        "Áno, pripojiť":
            "Yes, Connect",
        "Heslo ku kľúču":
            "Key passphrase",
        "Heslo pre %@":
            "Password for %@",
        "Uložené heslo server neprijal.":
            "The server did not accept the saved password.",
        "Uložiť do Kľúčenky":
            "Save in Keychain",
        "Server %@ sa pýta":
            "Server %@ asks",
        "Vlastné poradie":
            "Custom Order",
        "Podľa abecedy":
            "Alphabetical",
        "Posunúť vyššie":
            "Move up",
        "Posunúť nižšie":
            "Move down",
        "Premenovať…":
            "Rename…",
        "Odobrať":
            "Remove",
        "Odoberie položku z obľúbených":
            "Removes the item from Favorites",
        "Obnoviť predvolené…":
            "Restore Defaults…",
        "Hotovo":
            "Done",
        "Priečinky":
            "Folders",
        "Servery":
            "Servers",
        "Obnoviť predvolené obľúbené?":
            "Restore the default favorites?",
        "V zozname ostane len Domov, Plocha, Dokumenty a Stiahnuté. Všetky ostatné priečinky aj servery sa z obľúbených odoberú.":
            "Only Home, Desktop, Documents and Downloads will remain. All other folders and servers are removed from Favorites.",
        "Vysúvam…":
            "Ejecting…",
        "Disk sa nepodarilo vysunúť: %@":
            "The volume could not be ejected: %@",
        "Disk sa nepodarilo vysunúť":
            "The volume could not be ejected",
        "%@\n\nNajčastejšie ho ešte používa iná aplikácia alebo prebiehajúci prenos.":
            "%@\n\nUsually another application or a running transfer is still using it.",
        "Vysunuté: %@":
            "Ejected: %@",
        "Vysunúť":
            "Eject",
        "Upraviť obľúbené…":
            "Edit Favorites…",
        "Upraviť  F4":
            "Edit  F4",
        "Otvorí označený súbor v textovom editore. Súbor zo servera sa stiahne a po uložení nahrá späť.":
            "Opens the selected file in a text editor. A file on a server is downloaded and uploaded back after each save.",
        "Tab prepína panely · Enter otvorí · medzerník náhľad · ⌫ o úroveň vyššie · F4 upraviť · F5 kopírovať · F6 presunúť · F2 premenovať · F7 nový priečinok · F8 zmazať":
            "Tab switches panes · Enter opens · Space previews · ⌫ goes up · F4 edit · F5 copy · F6 move · F2 rename · F7 new folder · F8 delete",
        "Označte v aktívnom paneli súbor, ktorý chcete upraviť.":
            "Select the file you want to edit in the active pane.",
        "Priveľa súborov naraz":
            "Too many files at once",
        "Naraz sa dá otvoriť najviac 10 súborov.":
            "At most 10 files can be opened at once.",
        "Súbor sa nepodarilo stiahnuť":
            "The file could not be downloaded",
        "Sťahujem %@ zo servera…":
            "Downloading %@ from the server…",
        "%@: otvorené v editore. Po každom uložení sa nahrá späť na server.":
            "%@: opened in the editor. It is uploaded back to the server after every save.",
        "Nahrávam %@ na server…":
            "Uploading %@ to the server…",
        "✓ %@ nahrané na server (%@)":
            "✓ %@ uploaded to the server (%@)",
        "✗ %@ sa nepodarilo nahrať na server":
            "✗ %@ could not be uploaded to the server",
        "Zmeny sa nepodarilo nahrať na server":
            "The changes could not be uploaded to the server",
        "%@\n\n%@\n\nSúbor ostáva otvorený v editore – po ďalšom uložení sa nahrávanie skúsi znova.":
            "%@\n\n%@\n\nThe file stays open in the editor – the upload is retried after the next save.",
        "Upraviť v editore":
            "Edit in Editor",
        "Iná aplikácia…":
            "Other Application…",
        "Vyberte aplikáciu, v ktorej sa majú súbory upravovať":
            "Choose the application to edit files in",
        "Vstavaný rsync v macOS nevie bezpečne pracovať s názvami na serveri, ktoré obsahujú medzery alebo špeciálne znaky. Nainštalujte novší rsync: ikona v menu lište → Nainštalovať novší rsync…":
            "The rsync built into macOS cannot safely handle names on a server that contain spaces or special characters. Install a newer rsync: menu bar icon → Install a Newer rsync…",
        "Upraviť…":
            "Edit…",
        "Zmení názov, priečinok, a pri serveri aj adresu, používateľa, port a kľúč":
            "Changes the name, the folder and, for a server, also the address, user, port and key",
        "Upraviť obľúbenú položku":
            "Edit Favorite",
        "Port a kľúčový súbor patria k serveru a používateľovi – platia pre všetky obľúbené položky na ňom. Na serveri sa nič nemení.":
            "The port and key file belong to the server and user – they apply to every favorite on it. Nothing changes on the server.",
        "Mení sa len položka v obľúbených, nie priečinok na disku.":
            "Only the item in Favorites changes, not the folder on disk.",
        "Adresa:":
            "Address:",
        "Uložiť":
            "Save",
        "Neplatný server alebo používateľ":
            "Invalid server or user",
        "Zadajte názov alebo adresu servera, napr. server.example.com, a meno používateľa bez medzier.":
            "Enter the server name or address, e.g. server.example.com, and a user name without spaces.",
        "Neplatný port":
            "Invalid port",
        "Port je číslo od 1 do 65535. Prázdne pole znamená 22.":
            "The port is a number from 1 to 65535. An empty field means 22.",
        "Kľúčový súbor sa nenašiel":
            "Key file not found",
        "Taká položka už v obľúbených je":
            "This item is already in Favorites",
        "Chýba priečinok":
            "Folder missing",
        "Zadajte cestu k priečinku alebo ho vyberte tlačidlom Vybrať…":
            "Enter the path to the folder or pick it with the Choose… button",
        "Neplatná adresa":
            "Invalid address",
        "Priečinok sa nenašiel":
            "Folder not found",
        "Panel":
            "Pane",
        "Filtrovať názvy":
            "Filter Names",
        "Spočítať veľkosť priečinkov":
            "Calculate Folder Sizes",
        "Filtrovať":
            "Filter",
        "Filtrovať názvy v tomto priečinku (⌘F)":
            "Filter names in this folder (⌘F)",
        "Filtrovať názvy v tomto priečinku":
            "Filter names in this folder",
        "Nie je tu žiadny priečinok na spočítanie":
            "There is no folder here to calculate",
        "Spočítať veľkosť priečinka":
            "Calculate Folder Size",
        "Nástroje":
            "Tools",
        "Porovnať priečinky…":
            "Compare Folders…",
        "Porovnať…":
            "Compare…",
        "Porovná priečinky v oboch paneloch a ukáže rozdiely. Pri každom súbore sa dá zvoliť, či a ktorým smerom sa prenesie (⌘D).":
            "Compares the folders in both panes and shows the differences. For each file you choose whether and in which direction it is transferred (⌘D).",
        "Medzi dvoma servermi sa porovnávať nedá":
            "Cannot compare between two servers",
        "rsync vie pracovať len medzi týmto Macom a serverom. V jednom z panelov otvorte lokálny priečinok.":
            "rsync only works between this Mac and a server. Open a local folder in one of the panes.",
        "Toto umiestnenie sa porovnať nedá":
            "This location cannot be compared",
        "Porovnávať sa dá lokálny priečinok a priečinok na serveri cez SSH.":
            "You can compare a local folder and a folder on a server over SSH.",
        "V druhom paneli otvorte priečinok, s ktorým chcete porovnávať.":
            "Open the folder you want to compare with in the other pane.",
        "Porovnať aj obsah súborov (kontrolné súčty, pomalšie)":
            "Also compare file contents (checksums, slower)",
        "Porovnanie priečinkov":
            "Folder Comparison",
        "Vľavo: %@":
            "Left: %@",
        "Vpravo: %@":
            "Right: %@",
        "Smer":
            "Direction",
        "Súbor":
            "File",
        "Stav":
            "Status",
        "Označiť všetko":
            "Check All",
        "Zrušiť označenie":
            "Uncheck All",
        "Porovnať znova":
            "Compare Again",
        "Bez tejto voľby sa súbory porovnávajú podľa veľkosti a času zmeny.":
            "Without this option files are compared by size and modification time.",
        "Zavrieť":
            "Close",
        "Synchronizovať označené":
            "Synchronize Checked",
        "Medzerník označí alebo odznačí vybrané riadky. Klik na šípku otočí smer. Nič sa nemaže.":
            "Space checks or unchecks the selected rows. Click an arrow to flip the direction. Nothing is deleted.",
        "Porovnávam…":
            "Comparing…",
        "Porovnanie zlyhalo: %@":
            "Comparison failed: %@",
        "Synchronizovať označené (%@)":
            "Synchronize Checked (%@)",
        "Priečinky sa zhodujú – nie je čo prenášať.":
            "The folders match – nothing to transfer.",
        "Rozdielov: %@ · označené doprava: %@, doľava: %@":
            "Differences: %@ · checked to the right: %@, to the left: %@",
        " · nerozhodnuté: %@":
            " · undecided: %@",
        "len vľavo":
            "only on the left",
        "len vpravo":
            "only on the right",
        "novší vľavo":
            "newer on the left",
        "novší vľavo – prepíše sa starším":
            "newer on the left – will be overwritten by the older one",
        "novší vpravo – prepíše sa starším":
            "newer on the right – will be overwritten by the older one",
        "novší vpravo":
            "newer on the right",
        "líši sa, rovnaký čas":
            "differs, same time",
        "Kliknutím otočíte smer prenosu":
            "Click to flip the transfer direction",
        "Svetlý":
            "Light",
        "Tmavý":
            "Dark",
        "Vzhľad:":
            "Appearance:",
        "Presunúť sem":
            "Move Here",
        "Položky sú z viacerých miest":
            "The items come from several places",
        "Naraz sa dajú prenášať položky z tohto Macu alebo z jedného servera.":
            "You can transfer items from this Mac or from one server at a time.",
        "Položky už v cieľovom priečinku sú.":
            "The items are already in the destination folder.",
        "Cieľový priečinok leží v jednej z prenášaných položiek.":
            "The destination folder lies inside one of the transferred items.",
        "V schránke: %@ – ⌘V vloží kópiu, ⌥⌘V presunie":
            "On the clipboard: %@ – ⌘V pastes a copy, ⌥⌘V moves",
        "V schránke nie sú žiadne súbory":
            "There are no files on the clipboard",
        "Uložené úlohy":
            "Saved Jobs",
        "Uložiť ako úlohu…":
            "Save as Job…",
        "Spravovať úlohy…":
            "Manage Jobs…",
        "Úlohy":
            "Jobs",
        "Uložiť ako úlohu":
            "Save as Job",
        "Obsah priečinka %@":
            "Contents of %@",
        "Označené položky (%@) z %@":
            "Selected items (%@) from %@",
        "\n→ %@\n\nUloží sa aj aktuálne nastavenie volieb pod panelmi. Úlohu potom spustíte z menu Úlohy.":
            "\n→ %@\n\nThe current options below the panes are saved too. Run the job later from the Jobs menu.",
        "Režim:":
            "Mode:",
        "Úloha uložená – nájdete ju v menu Úlohy.":
            "Job saved – you will find it in the Jobs menu.",
        "Zdroj úlohy sa nenašiel":
            "The job's source was not found",
        "Spustiť úlohu „%@“?":
            "Run the job “%@”?",
        "Spustiť":
            "Run",
        "Premenovať úlohu":
            "Rename Job",
        "Predošlý priečinok":
            "Previous Folder",
        "Nasledujúci priečinok":
            "Next Folder",
        "Nová karta":
            "New Tab",
        "Ďalšia karta":
            "Next Tab",
        "Predošlá karta":
            "Previous Tab",
        "Zavrieť kartu alebo okno":
            "Close Tab or Window",
        "Tieto položky sa preniesť nedajú":
            "These items cannot be transferred",
        "Schránka alebo ťahaný obsah neobsahuje platné cesty k súborom.":
            "The clipboard or dragged content does not contain valid file paths.",
        "Spustiť hneď":
            "Start Now",
        "Hľadať súbory…":
            "Find Files…",
        "Hromadne premenovať…":
            "Batch Rename…",
        "Otvoriť Terminál v tomto priečinku":
            "Open Terminal in This Folder",
        "Označte v aktívnom paneli položky, ktoré chcete premenovať.":
            "Select the items you want to rename in the active pane.",
        "Premenovanie sa nedokončilo":
            "Renaming did not finish",
        "Tu sa Terminál otvoriť nedá":
            "Terminal cannot be opened here",
        "Terminál sa dá otvoriť v lokálnom priečinku alebo na serveri cez SSH.":
            "Terminal can be opened in a local folder or on a server over SSH.",
        "Terminál sa nepodarilo otvoriť":
            "Terminal could not be opened",
        "Čaká vo fronte":
            "Waiting in the queue",
        "Prenosy spúšťať po jednom (fronta)":
            "Run transfers one at a time (queue)",
        "Nový prenos počká, kým dobehne ten, čo práve beží. Čakajúci sa dá spustiť hneď z okna Prenosy.":
            "A new transfer waits until the running one finishes. A waiting transfer can be started right away from the Transfers window.",
        "Regulárny výraz":
            "Regular expression",
        "Hromadné premenovanie (%@)":
            "Batch Rename (%@)",
        "[N] = pôvodný názov bez prípony, [C] = počítadlo. Napr. „Dovolenka [C]“ alebo „[N]_kópia“. Prípona sa zachová.":
            "[N] = original name without extension, [C] = counter. E.g. “Holiday [C]” or “[N]_copy”. The extension is kept.",
        "text, ktorý sa má v názve nahradiť":
            "text to replace in the name",
        "čím (prázdne = odstrániť)":
            "with what (empty = remove)",
        "Bez zmeny":
            "Unchanged",
        "malé písmená":
            "lowercase",
        "VEĽKÉ PÍSMENÁ":
            "UPPERCASE",
        "číslic:":
            "digits:",
        "Písmená:":
            "Letters:",
        "Maska názvu:":
            "Name mask:",
        "Hľadať:":
            "Find:",
        "Nahradiť:":
            "Replace:",
        "Počítadlo od:":
            "Counter from:",
        "Pôvodný názov":
            "Original Name",
        "Nový názov":
            "New Name",
        "prázdny názov":
            "empty name",
        "lomka v názve":
            "slash in the name",
        "rovnaký názov viackrát":
            "same name more than once",
        "už existuje":
            "already exists",
        "Regulárny výraz nie je platný.":
            "The regular expression is not valid.",
        "Názvy s problémom: %@ – upravte pravidlá.":
            "Names with a problem: %@ – adjust the rules.",
        "Premenúvam…":
            "Renaming…",
        "Hľadať súbory":
            "Find Files",
        "V priečinku %@ a jeho podpriečinkoch":
            "In %@ and its subfolders",
        "časť názvu, alebo maska s * a ? (napr. *.jpg)":
            "part of the name, or a mask with * and ? (e.g. *.jpg)",
        "Napíšte, čo hľadáte, a stlačte Enter.":
            "Type what you are looking for and press Enter.",
        "Prejsť na súbor":
            "Go to File",
        "Hľadám…":
            "Searching…",
        "Nič sa nenašlo.":
            "Nothing found.",
        "Prvých %@ výsledkov – spresnite hľadanie.":
            "The first %@ results – refine your search.",
        "Nájdené: %@":
            "Found: %@",
        "Vybrať príklad…":
            "Choose an example…",
        "[N] = pôvodný názov bez prípony, [C] = počítadlo. Pri regulárnom výraze znamená $1 v poli Nahradiť text z prvej zátvorky. Prípona súboru sa nemení. Výsledok vidíte v tabuľke skôr, než čokoľvek potvrdíte.":
            "[N] = original name without extension, [C] = counter. With a regular expression, $1 in the Replace field means the text from the first parentheses. The file extension does not change. You see the result in the table before you confirm anything.",
        "Príklady:":
            "Examples:",
        "Očíslovať podľa poradia":
            "Number in order",
        "IMG_4821.jpg → Dovolenka 01.jpg":
            "IMG_4821.jpg → Holiday 01.jpg",
        "Názov [C]":
            "Name [C]",
        "Pridať text pred názov":
            "Add text before the name",
        "správa.pdf → 2026 správa.pdf":
            "report.pdf → 2026 report.pdf",
        "Text [N]":
            "Text [N]",
        "Pridať text za názov":
            "Add text after the name",
        "správa.pdf → správa kópia.pdf":
            "report.pdf → report copy.pdf",
        "[N] text":
            "[N] text",
        "Odstrániť alebo nahradiť časť názvu":
            "Remove or replace part of the name",
        "IMG_4821.jpg → Foto 4821.jpg":
            "IMG_4821.jpg → Photo 4821.jpg",
        "Podčiarkovníky a bodky na medzery":
            "Underscores and dots to spaces",
        "Moj.novy_subor.txt → Moj novy subor.txt":
            "My.new_file.txt → My new file.txt",
        "Všetko malými písmenami":
            "Everything in lowercase",
        "FOTKA.JPG → fotka.jpg":
            "PHOTO.JPG → photo.jpg",
        "Vrátiť pôvodné nastavenie":
            "Reset the rules",
        "Vyprázdni všetky polia":
            "Clears all fields",
        "Zavrieť kartu":
            "Close Tab",
        "Zavrieť kartu (⌘W)":
            "Close Tab (⌘W)",
        "Neproporcionálne písmo (ako v DOS-e)":
            "Monospaced font (as in DOS)",
        "Bežný vzhľad macOS":
            "Standard macOS Look",
        "Vlastné farby":
            "Custom Colors",
        "Téma okna:":
            "Window theme:",
        "Pozadie:":
            "Background:",
        "Súbory:":
            "Files:",
        "Priečinky:":
            "Folders:",
        "Kurzor:":
            "Cursor:",
        "Text v kurzore:":
            "Cursor text:",
        "Veľkosť a dátum:":
            "Size and date:",
        "Norton / Volkov Commander":
            "Norton / Volkov Commander",
        "Zelený terminál":
            "Green Terminal",
        "Jantárový terminál":
            "Amber Terminal",
        "Papier":
            "Paper",
        "Veľkosť sa nepodarilo zistiť: %@":
            "Could not get the size: %@",
        "Zobraziť skryté súbory":
            "Show Hidden Files",
        "Zobrazí aj súbory a priečinky, ktorých názov sa začína bodkou (⇧⌘.)":
            "Also shows files and folders whose name starts with a dot (⇧⌘.)",
        "Pozastaviť alebo pokračovať v prenose":
            "Pause or Resume Transfer",
        "Zrušiť prenos":
            "Cancel Transfer",
        "Pozastaví alebo znova spustí bežiaci prenos (⌘P)":
            "Pauses or resumes the running transfer (⌘P)",
        "Zruší bežiaci prenos (⌘.). Už prenesené súbory ostanú, neskôr sa dá pokračovať.":
            "Cancels the running transfer (⌘.). Files already transferred stay; you can continue later.",
        "Zrušiť prenos?":
            "Cancel the transfer?",
        "%@\n\nUž prenesené súbory ostanú na mieste. Keď ten istý prenos spustíte znova, rsync preskočí hotové súbory a naviaže tam, kde skončil.":
            "%@\n\nFiles already transferred stay in place. When you start the same transfer again, rsync skips the finished files and picks up where it left off.",
        "Kontrolujem, čo už v cieli je…":
            "Checking what is already in the destination…",
        "Prenos zrušený – nič sa nezmenilo.":
            "Transfer cancelled – nothing was changed.",
        "iná veľkosť":
            "different size",
        "iný čas zmeny":
            "different modification time",
        "iný obsah":
            "different contents",
        "líši sa":
            "differs",
        "Prepísať":
            "Overwrite",
        "Pred prepísaním súborov v cieli sa opýtať":
            "Ask before overwriting files in the destination",
        "Pred kopírovaním a presunom appka zistí, ktoré súbory v cieli už sú a líšia sa, a spýta sa, čo s nimi. Pri veľkých priečinkoch na serveri to chvíľu trvá.":
            "Before copying and moving, the app finds out which files already exist in the destination and differ, and asks what to do with them. With large folders on a server this takes a moment.",
        "Súbor v cieli už je":
            "The file already exists in the destination",
        "Zruší celý prenos, nič sa neprenesie":
            "Cancels the whole transfer, nothing is transferred",
        "Preskočiť":
            "Skip",
        "„%@“ v cieli už je  (%@ z %@)":
            "“%@” already exists in the destination  (%@ of %@)",
        "„%@“ v cieli už je":
            "“%@” already exists in the destination",
        "V cieli:   %@":
            "Destination:   %@",
        "Zdroj:     %@":
            "Source:        %@",
        "Použiť pre všetky ostatné (%@)":
            "Apply to all the rest (%@)",
        "V cieli už všetko je – nebolo čo kopírovať.":
            "Everything is already in the destination – there was nothing to copy.",
        "V cieli už všetko je":
            "Everything is already in the destination",
        "Všetky súbory z výberu sú v cieli „%@“ s rovnakou veľkosťou aj časom zmeny, preto sa nič nekopíruje a nie je ani čo prepísať.\n\nAk chcete istotu, že sa zhoduje aj obsah, dajte ho overiť kontrolnými súčtami.":
            "All files from the selection are in the destination “%@” with the same size and modification time, so nothing is copied and there is nothing to overwrite.\n\nIf you want to be sure the contents match too, verify them with checksums.",
        "Overiť obsah":
            "Verify Contents",
        "neplatný názov servera alebo používateľa":
            "invalid server or user name",
        "Neplatná adresa servera":
            "Invalid server address",
        "„%@“ nie je platná adresa. Server zadajte ako user@server:/cesta – názov smie obsahovať písmená, číslice, bodky a pomlčky a nesmie pomlčkou začínať.":
            "“%@” is not a valid address. Enter the server as user@server:/path – the name may contain letters, digits, dots and hyphens and must not start with a hyphen.",
        "použiť uložené heslo pre %@":
            "use the saved password for %@",
        "Pred použitím uloženého hesla žiadať Touch ID alebo heslo k Macu":
            "Require Touch ID or the Mac password before using a saved password",
        "Heslo k serveru uložené v Kľúčenke appka použije až po potvrdení odtlačkom alebo heslom k Macu – pri každom novom spojení so serverom. Chráni pred tým, kto si sadne k odomknutému Macu.":
            "A server password saved in the Keychain is used only after you confirm with your fingerprint or Mac password – on every new connection to the server. Protects against someone sitting down at your unlocked Mac.",
        "Bez farby":
            "No Color",
        "Červená":
            "Red",
        "Oranžová":
            "Orange",
        "Žltá":
            "Yellow",
        "Zelená":
            "Green",
        "Modrá":
            "Blue",
        "Fialová":
            "Purple",
        "Sivá":
            "Gray",
        "pôvodná":
            "default",
        "Kliknite na ikonu v palete alebo napíšte vlastný znak (⌃⌘medzerník otvorí všetky emoji). Prázdne pole = pôvodná ikona.":
            "Click an icon in the palette or type your own character (⌃⌘Space opens all emoji). Empty = the default icon.",
        "Pôvodná ikona":
            "Default Icon",
        "Skontrolovať aktualizácie…":
            "Check for Updates…",
        "Raz denne skontrolovať, či vyšla nová verzia":
            "Check once a day whether a new version is out",
        "Pri štarte, najviac raz za deň, sa appka spýta GitHubu na číslo posledného vydania. Neposiela pri tom nič o vás ani o vašich súboroch (GitHub vidí len vašu IP adresu, ako pri návšteve stránky) a nič sama nesťahuje. Je to jej jediné spojenie mimo vašich serverov.":
            "At launch, at most once a day, the app asks GitHub for the number of the latest release. It sends nothing about you or your files (GitHub only sees your IP address, as with any page visit) and downloads nothing by itself. It is the app's only connection to anything but your servers.",
        "Aktualizácie sa nepodarilo skontrolovať":
            "Could not check for updates",
        "GitHub neodpovedal. Skúste to neskôr alebo si pozrite stránku vydaní.":
            "GitHub did not answer. Try again later or look at the releases page.",
        "Otvoriť stránku vydaní":
            "Open Releases Page",
        "Máte najnovšiu verziu":
            "You have the latest version",
        "Rsync Commander %@ je aktuálny.":
            "Rsync Commander %@ is up to date.",
        "Je dostupná verzia %@":
            "Version %@ is available",
        "Máte verziu %@. Appka nič nesťahuje sama – otvorí stránku vydania v prehliadači, kde nájdete zip aj jeho kontrolný súčet.":
            "You have version %@. The app downloads nothing by itself – it opens the release page in your browser, where you will find the zip and its checksum.",
        "Otvoriť stránku vydania":
            "Open Release Page",
        "Preskočiť túto verziu":
            "Skip This Version",
        "Tento typ archívu appka nevie čítať.":
            "The app cannot read this type of archive.",
        "Archív sa nedá prečítať.":
            "The archive cannot be read.",
        "Položky musia byť z jedného archívu.":
            "The items must come from one archive.",
        "Položka sa v archíve nenašla. Obnovte panel (⌘R).":
            "The item was not found in the archive. Refresh the pane (⌘R).",
        "Položku sa nepodarilo rozbaliť.":
            "The item could not be extracted.",
        "7-Zip nie je nainštalovaný.":
            "7-Zip is not installed.",
        "Archív je len na čítanie":
            "Archives are read-only",
        "Vnútri archívu sa dá prechádzať, otvárať súbory a kopírovať ich von (F5). Meniť obsah archívu ani v ňom spúšťať nástroje appka nevie.":
            "Inside an archive you can browse, open files and copy them out (F5). The app cannot change an archive's contents or run tools inside it.",
        "Naraz sa dajú prenášať položky z jedného archívu.":
            "Items can be transferred from one archive at a time.",
        "Rozbaľujem z archívu…":
            "Extracting from the archive…",
        "Z archívu sa nepodarilo rozbaliť":
            "Could not extract from the archive",
        "Označte v archíve súbory alebo priečinky, ktoré chcete skopírovať.":
            "Select the files or folders in the archive that you want to copy.",
        "Do archívu sa nedá kopírovať a položky sa z neho nedajú presunúť – dajú sa len skopírovať von.":
            "You cannot copy into an archive or move items out of it – they can only be copied out.",
        "Z archívu sa nedá rozbaliť: %@":
            "Cannot extract from the archive: %@",
        "taký priečinok v archíve nie je":
            "there is no such folder in the archive",
        "Veľkosť priečinkov v archíve appka nepočíta":
            "The app does not calculate folder sizes inside an archive",
        "Čítam archív…":
            "Reading the archive…",
        "archív – len na čítanie":
            "archive – read-only",
        "Archív je len na čítanie – vložiť sa doň nedá":
            "Archives are read-only – you cannot paste into one",
        "Archív je len na čítanie – položky skopírujete von cez F5":
            "Archives are read-only – copy items out with F5",
        "text vnútri súborov (nepovinné) – veľkosť písmen nerozhoduje":
            "text inside files (optional) – case does not matter",
        "Hľadám v obsahu súborov…":
            "Searching file contents…",
        "Pomocné nástroje…":
            "Helper Tools…",
        "Pomocné nástroje":
            "Helper tools",
        "kopírovanie, presun, zrkadlenie a overenie – jadro appky":
            "copy, move, mirror and verify – the core of the app",
        "vstavaný v macOS: funguje s obmedzeniami, odporúča sa 3.1 alebo novší":
            "built into macOS: works with limits, 3.1 or newer is recommended",
        "pripojenie na servery (SSH / SFTP)":
            "connecting to servers (SSH / SFTP)",
        "súčasť macOS":
            "part of macOS",
        "archívy ako priečinky: zip, tar, tar.gz / bz2 / xz / zst, 7z, rar, cab, lha, cpio, xar, deb, rpm":
            "archives as folders: zip, tar, tar.gz / bz2 / xz / zst, 7z, rar, cab, lha, cpio, xar, deb, rpm",
        "archívy arj a tie 7z a rar, ktoré tar neprečíta":
            "arj archives, and the 7z and rar ones tar cannot read",
        "inštalácia chýbajúcich nástrojov príkazom brew":
            "installing missing tools with the brew command",
        "Všetko, čo appka vie využiť, je nainštalované.":
            "Everything the app can make use of is installed.",
        "Appka funguje aj bez označených nástrojov, len niektoré funkcie budú obmedzené. Príkazy spustite v Termináli a potom dajte Skontrolovať znova.":
            "The app works without the marked tools too, only some features will be limited. Run the commands in Terminal, then choose Check Again.",
        "nainštalované":
            "installed",
        "chýba":
            "missing",
        "Skontrolovať znova":
            "Check Again",
        "Rozbaleným súborom sa nepodarilo nastaviť značku karantény.":
            "Could not set the quarantine mark on the extracted files.",
        "Symbolický odkaz z archívu sa neotvára – skopírujte ho von":
            "A symbolic link from an archive is not opened – copy it out instead",
        "Program bsdtar nie je nainštalovaný.":
            "The bsdtar program is not installed.",
        "Exportovať…":
            "Export…",
        "Exportovať":
            "Export",
        "Uloží obľúbené priečinky a servery do súboru zašifrovaného heslom":
            "Saves favorite folders and servers to a password-encrypted file",
        "Importovať…":
            "Import…",
        "Pridá obľúbené zo súboru, ktorý vznikol cez Exportovať… (vypýta si heslo)":
            "Adds favorites from a file made with Export… (asks for its password)",
        "heslo alebo číselný kód":
            "password or numeric code",
        "to isté ešte raz":
            "the same once more",
        "Pribaliť aj heslá k serverom uložené v Kľúčenke (%@)":
            "Include server passwords saved in the Keychain (%@)",
        "Krátky číselný kód sa dá uhádnuť skúšaním. Ak súbor pôjde cez internet alebo budú v ňom heslá k serverom, použite dlhšie heslo.":
            "A short numeric code can be guessed by trying. If the file travels over the internet or holds server passwords, use a longer password.",
        "Exportovať obľúbené":
            "Export favorites",
        "Do súboru pôjdu obľúbené priečinky a servery s názvami, farbami, ikonami, portmi a cestami ku kľúčom. Súbor sa zašifruje heslom, ktoré si teraz zvolíte – pri importe ho bude treba zadať.":
            "The file will hold your favorite folders and servers with their names, colors, icons, ports and key file paths. It is encrypted with the password you choose now – you will need it to import.",
        "Heslá sa nezhodujú":
            "The passwords do not match",
        "Napíšte to isté heslo do oboch polí.":
            "Type the same password in both fields.",
        "Heslo je príliš krátke":
            "The password is too short",
        "S heslami k serverom vnútri musí mať heslo aspoň %@ znakov.":
            "With server passwords inside, the password must have at least %@ characters.",
        "Heslo alebo kód musí mať aspoň %@ znakov.":
            "The password or code must have at least %@ characters.",
        "Rsync Commander – obľúbené":
            "Rsync Commander – favorites",
        "Obľúbené sú exportované":
            "Favorites exported",
        "Položiek: %@, z toho s heslom k serveru: %@.\n%@":
            "Items: %@, of which with a server password: %@.\n%@",
        "Export sa nepodaril":
            "The export failed",
        "Importovať":
            "Import",
        "Súbor sa nedá prečítať":
            "The file cannot be read",
        "Vyberte súbor s exportom obľúbených (.rscfav).":
            "Choose a favorites export file (.rscfav).",
        "Nesprávne heslo":
            "Wrong password",
        "Heslo k súboru":
            "File password",
        "S týmto heslom sa súbor nedá otvoriť. Skúste to znova.":
            "The file cannot be opened with this password. Try again.",
        "Zadajte heslo alebo kód, ktorým bol export zašifrovaný.":
            "Enter the password or code the export was encrypted with.",
        "Toto nie je export obľúbených":
            "This is not a favorites export",
        "Vyberte súbor, ktorý vytvoril Rsync Commander cez Exportovať…":
            "Choose a file that Rsync Commander created with Export…",
        "Súbor sa nedá použiť":
            "The file cannot be used",
        "Export je poškodený alebo ho vytvorila novšia verzia appky.":
            "The export is damaged or was made by a newer version of the app.",
        "Importovať obľúbené?":
            "Import favorites?",
        "Uložiť do Kľúčenky aj heslá k serverom zo súboru (%@)":
            "Also save the server passwords from the file to the Keychain (%@)",
        "Pridané: %@":
            "Added: %@",
        "Už ste mali: %@":
            "Already present: %@",
        "Preskočené (neplatná adresa alebo cesta): %@":
            "Skipped (invalid address or path): %@",
        "Import je hotový":
            "Import finished",
        "Ťahaním zväčšíte alebo zmenšíte výpis pod panelmi":
            "Drag to make the output below the panes larger or smaller",
        "Farba:":
            "Color:",
        "Ikona:":
            "Icon:",
        "Nechať z názvu len číslo":
            "Keep only the number from the name",
        "scan_0042_final.pdf → 0042.pdf":
            "scan_0042_final.pdf → 0042.pdf",
        "Doplniť nulu pred jednociferné číslo":
            "Pad a single-digit number with a zero",
        "kapitola 3.txt → kapitola 03.txt":
            "chapter 3.txt → chapter 03.txt",
        "Vlastné príklady… (otvorí súbor v editore)":
            "Your Own Examples… (opens the file in an editor)",
        "Príklady, ktoré si napíšete sami, sa pridajú do tejto ponuky. Zmeny sa prejavia pri ďalšom otvorení tohto okna.":
            "Examples you write yourself are added to this menu. Changes show up the next time this window opens.",
        "Môj príklad: dátum na začiatok":
            "My example: date first",
        "Rýchle akcie":
            "Quick Actions",
        "Konvertovať obrázky (%@)":
            "Convert Images (%@)",
        "Konvertovať obrázok":
            "Convert Image",
        "Vytvoriť PDF":
            "Create PDF",
        "Otočiť doľava":
            "Rotate Left",
        "Otočiť doprava":
            "Rotate Right",
        "Zbaliť do %@ (%@)":
            "Compress to %@ (%@)",
        "Kľúč servera sa nezhoduje s tým, ktorý si ssh zapamätalo. Ak ste server nepreinštalovali ani nemenili, môže ísť o podvrhnutý server – nepripájajte sa, kým to neoveríte.":
            "The server's key does not match the one ssh remembered. If you have not reinstalled or changed the server, it may be an impostor – do not connect until you have checked.",
        "Server neodpovedá – vypršal čas na spojenie. Skontrolujte, či je zapnutý a dostupný v tejto sieti (alebo cez VPN) a či sedí adresa a port.":
            "The server does not answer – the connection timed out. Check that it is switched on and reachable from this network (or over VPN) and that the address and port are right.",
        "Server odmietol spojenie – na tomto porte nebeží SSH alebo ho blokuje firewall.":
            "The server refused the connection – SSH is not running on this port, or a firewall blocks it.",
        "Server nie je v sieti dosiahnuteľný – skontrolujte pripojenie k sieti alebo VPN.":
            "The server cannot be reached – check the network connection or VPN.",
        "Názov servera sa nedá nájsť – skontrolujte, či je napísaný správne.":
            "The server name cannot be found – check that it is spelled correctly.",
        "Server odmietol prihlásenie – skontrolujte meno, heslo alebo kľúč.":
            "The server refused the login – check the user name, password or key.",
        "Server spojenie nečakane ukončil.":
            "The server closed the connection unexpectedly.",
        "Nepodarilo sa pripojiť k serveru %@":
            "Could not connect to the server %@",
        "Priečinok na serveri %@ sa nedá načítať":
            "Cannot load the folder on the server %@",
        "Skúsiť znova":
            "Try Again",
        "Nezobrazovať":
            "Don't Show",
        "Vymazať":
            "Clear",
        "Ciele posledných prenosov v ponuke s obľúbenými nad panelom. Nezobrazovať: appka si ich ani nepamätá.":
            "Destinations of recent transfers in the favorites menu above the pane. Don't Show: the app does not remember them at all.",
        "Zabudne všetky naposledy použité ciele.":
            "Forgets all recently used destinations.",
        "Naposledy použité ciele:":
            "Recent destinations:",
        "%@ (predvolená)":
            "%@ (default)",
        "Nedá sa otvoriť: %@":
            "Cannot open: %@",
        "Vyberte aplikáciu, v ktorej sa majú súbory otvoriť":
            "Choose the application to open the files with",
        "Otvoriť pomocou":
            "Open With",
        "Zrušiť všetky (%@)…":
            "Cancel All (%@)…",
        "Zrušiť všetky prenosy (%@)?":
            "Cancel all transfers (%@)?",
        "Už prenesené súbory ostanú na mieste. Keď ten istý prenos spustíte znova, rsync preskočí hotové súbory a naviaže tam, kde skončil.":
            "Files already transferred stay in place. When you start the same transfer again, rsync skips the finished files and picks up where it left off.",
        "Zrušiť všetky":
            "Cancel All",
        "Zbaliť do %@":
            "Compress to %@",
        "Archív %@ sa nepodarilo vytvoriť.":
            "The %@ archive could not be created.",
        "Súbor sa nepodarilo uložiť do „%@“.":
            "The file could not be saved to “%@”.",
        "Nie je čo zbaliť.":
            "There is nothing to compress.",
        "Archív":
            "Archive",
        "Pracujem…":
            "Working…",
        "Rýchla akcia sa nepodarila":
            "The quick action failed",
        "sips skončil s chybou %@":
            "sips failed with error %@",
        "„%@“ sa nepodarilo previesť.":
            "“%@” could not be converted.",
        "Nie je čo spojiť.":
            "Nothing to combine.",
        "„%@“ sa nedá otvoriť ako PDF.":
            "“%@” cannot be opened as a PDF.",
        "„%@“ sa nedá otvoriť ako obrázok.":
            "“%@” cannot be opened as an image.",
        "PDF sa nepodarilo zapísať do „%@“.":
            "The PDF could not be written to “%@”.",
        "Na serveri nie je nainštalovaný rsync. Priečinky sa dajú prehliadať aj bez neho, ale na kopírovanie ho treba nainštalovať aj na server (napr. sudo apt install rsync).":
            "rsync is not installed on the server. Folders can be browsed without it, but copying needs rsync on the server too (e.g. sudo apt install rsync).",
        "Konvertovať obrázky (%@)…":
            "Convert Images (%@)…",
        "Konvertovať obrázok…":
            "Convert Image…",
        "Nové súbory vzniknú vedľa originálov, originály ostanú.":
            "The new files are created next to the originals; the originals stay.",
        "Konvertovať":
            "Convert",
        "Najviac %@ px na dlhšej strane":
            "At most %@ px on the longer side",
        "Pôvodná veľkosť":
            "Original size",
        "Pri formáte %@ sa kvalita nenastavuje (ukladá sa bez strát).":
            "%@ has no quality setting (it is saved without loss).",
        "Vysoká kvalita, väčší súbor.":
            "High quality, larger file.",
        "Bežná kvalita, rozdiel pri pozeraní takmer nevidno.":
            "Normal quality; the difference is hardly visible.",
        "Menší súbor, môže byť vidieť straty.":
            "Smaller file; the loss may be visible.",
        "Formát:":
            "Format:",
        "Kvalita:":
            "Quality:",
        "Veľkosť:":
            "Size:",
        "Na serveri „%@“ nie je rsync":
            "rsync is not installed on “%@”",
        "Zrkadlenie a overenie potrebujú rsync aj na serveri. Nainštalujte ho tam (napr. sudo apt install rsync), alebo súbory len skopírujte – kopírovanie a presun idú aj cez SSH.":
            "Mirroring and verifying need rsync on the server too. Install it there (e.g. sudo apt install rsync), or just copy the files – copying and moving also work over SSH.",
        "Súbory sa dajú preniesť aj cez SSH (zbalia sa programom tar a na druhej strane rozbalia). Oproti rsyncu sa prenesie všetko, nielen zmeny, súbory s rovnakým menom v cieli sa prepíšu a prenos sa neoveruje kontrolnými súčtami.":
            "The files can also be transferred over SSH (packed with tar and unpacked on the other side). Unlike rsync, everything is transferred, not just the changes, files with the same name in the destination are overwritten, and the transfer is not verified with checksums.",
        "\n\nZdroj sa zmaže hneď po úspešnom prenose.":
            "\n\nThe source is deleted right after a successful transfer.",
        "Presunúť cez SSH":
            "Move over SSH",
        "Kopírovať cez SSH":
            "Copy over SSH",
        "\n=== Prenos cez SSH (bez rsyncu) ===\n":
            "\n=== Transfer over SSH (without rsync) ===\n",
        "Nanečisto: nič sa neprenieslo.\n":
            "Dry run: nothing was transferred.\n",
        "Prenos cez SSH sa nepodarilo spustiť: %@":
            "The transfer over SSH could not start: %@",
        "„Ukázať vo Finderi“ otvárať v Rsync Commanderi":
            "Open “Show in Finder” in Rsync Commander",
        "„Ukázať vo Finderi“ v iných aplikáciách (napr. stiahnuté súbory v prehliadači) otvorí priečinok v paneli tejto appky a položku v ňom označí. Vo Finderi samotnom sa priečinky otvárajú ďalej vo Finderi a príkaz open v Termináli ich tiež pošle Finderu – macOS iné nastavenie pre priečinky nedovolí. Vypnutím sa vráti Finder.":
            "“Show in Finder” in other apps (such as downloads in a browser) opens the folder in a pane of this app and selects the item there. Inside Finder itself folders still open in Finder, and the open command in Terminal also sends them to Finder – macOS allows no other setting for folders. Turning it off brings Finder back.",
        "Nastavenie sa nepodarilo zmeniť":
            "The setting could not be changed",
        "macOS zmenu neprijal.":
            "macOS did not accept the change.",
        "Cloudové úložiská":
            "Cloud Storage",
        "Pripojiť sa k serveru…":
            "Connect to Server…",
        "Odoslať na server":
            "Send to Server",
        "Pripájam sa k %@…":
            "Connecting to %@…",
        "Heslo je slabé":
            "The password is weak",
        "Ak sa súbor dostane do cudzích rúk, také heslo sa dá uhádnuť skúšaním. Bezpečnejšie je aspoň 12 znakov s malými aj veľkými písmenami, číslicami a inými znakmi, alebo niekoľko náhodných slov za sebou.":
            "If the file gets into the wrong hands, such a password can be guessed by trying. Safer is at least 12 characters with lower and upper case letters, digits and other characters, or several random words in a row.",
        "Zmeniť heslo":
            "Change Password",
        "Použiť aj tak":
            "Use Anyway",
        "Niektorý z nových názvov už v priečinku existuje.":
            "One of the new names already exists in the folder.",
        "Priečinok a súbor s rovnakým názvom: %@":
            "A folder and a file with the same name: %@",
        "Prenos cez SSH skončil s kódom %@%@":
            "The transfer over SSH ended with code %@%@",
        "\nPrenesené: %@\n":
            "\nTransferred: %@\n",
        "Skopírované, ale zdroj sa nepodarilo zmazať: %@":
            "Copied, but the source could not be deleted: %@",
        "Zdroj zmazaný.\n":
            "Source deleted.\n",
        "Cez SSH sa dá naraz kopírovať len z jedného servera.":
            "Over SSH you can copy from only one server at a time.",
        "Cez SSH sa dá kopírovať len medzi týmto počítačom a serverom.":
            "Over SSH you can only copy between this computer and a server.",
        "O aplikácii Rsync Commander":
            "About Rsync Commander",
        "Dvojpanelový správca súborov nad rsyncom":
            "Two-pane file manager over rsync",
        "Licencia MIT":
            "MIT license",
        "Trvalo to viac ako 5 minút.":
            "It took more than 5 minutes.",
        "„%@“ sa nepodarilo previesť do PDF (LibreOffice).":
            "“%@” could not be converted to PDF (LibreOffice).",
        "Na prevod dokumentov do PDF treba LibreOffice. Stiahnete ho zo stránky libreoffice.org alebo nainštalujete príkazom:\n\nbrew install --cask libreoffice":
            "Converting documents to PDF needs LibreOffice. Download it from libreoffice.org or install it with:\n\nbrew install --cask libreoffice",
        "(treba LibreOffice)":
            "(needs LibreOffice)",
        "dokumenty (docx, xlsx, pptx, odt…) v rýchlej akcii Vytvoriť PDF":
            "documents (docx, xlsx, pptx, odt…) in the Create PDF quick action",
        "Odpoveď tu – %@ (API)":
            "Answer Here – %@ (API)",
        "Odpoveď priamo tu (API kľúč)…":
            "Answer Right Here (API Key)…",
        "Odpoveď sa ukáže v novom okne.":
            "The answer appears in a new window.",
        "Vlastný server (Ollama, LM Studio …)":
            "Own server (Ollama, LM Studio …)",
        "vlastný server":
            "own server",
        "nie je súbor":
            "not a file",
        "obrázok sa nedá prečítať":
            "image cannot be read",
        "PDF tento server nečíta":
            "this server does not read PDF",
        "PDF je väčšie ako 20 MB":
            "PDF is larger than 20 MB",
        "text je väčší ako 200 kB":
            "text is larger than 200 kB",
        "tento typ súboru AI neprečíta":
            "AI cannot read this file type",
        "spolu viac ako 30 MB":
            "more than 30 MB in total",
        "Odošle sa len otázka do %@.":
            "Only the question is sent to %@.",
        "Odošle sa otázka a %@ súb. (%@) do %@.":
            "The question and %@ file(s) (%@) are sent to %@.",
        "Neodošle sa: %@%@":
            "Not sent: %@%@",
        "Adresa servera musí začínať https:// (http:// len pre tento počítač alebo miestnu sieť).":
            "The server address must start with https:// (http:// only for this computer or the local network).",
        "Kľúč nebol prijatý (%@). Skontrolujte ho v Nastaveniach → AI s kľúčom.":
            "The key was not accepted (%@). Check it in Settings → AI with Key.",
        "Model alebo adresa sa nenašli (404). Skontrolujte model v Nastaveniach.":
            "Model or address not found (404). Check the model in Settings.",
        "Služba odmietla pre limit alebo minutý kredit (429). Skúste neskôr alebo skontrolujte účet.":
            "The service refused because of a rate limit or used-up credit (429). Try later or check your account.",
        "Odpoveď servera sa nedá prečítať.":
            "The server's answer cannot be read.",
        "AI odmietla na túto otázku odpovedať.":
            "The AI declined to answer this request.",
        "AI vrátila prázdnu odpoveď.":
            "The AI returned an empty answer.",
        "(Odpoveď je skrátená – dosiahla najväčšiu dĺžku.)":
            "(The answer is cut off – it reached the maximum length.)",
        "Pokyny používateľa: %@":
            "User instructions: %@",
        "Odpoveď AI":
            "AI Answer",
        "(bez otázky)":
            "(no question)",
        "Zastaviť":
            "Stop",
        "Čakám na odpoveď…":
            "Waiting for the answer…",
        "Zastavené.":
            "Stopped.",
        "Nepodarilo sa.":
            "Failed.",
        "Zapnúť AI priamo v appke (cez API)":
            "Turn on AI right in the app (via API)",
        "S vlastným API kľúčom odpovedá AI priamo v appke: zhrnie či preloží označené súbory, popíše obrázky a navrhne názvy súborov podľa obsahu (Hromadné premenovanie → Navrhnúť názvy cez AI). Platíte službe podľa spotreby; kľúč je uložený v Kľúčenke. Pred každým odoslaním appka ukáže, ktoré súbory a kam pôjdu.":
            "With your own API key the AI answers right in the app: it summarizes or translates the selected files, describes images and suggests file names by content (Batch Rename → Suggest Names with AI). You pay the service for what you use; the key is stored in the Keychain. Before anything is sent, the app shows which files go where.",
        "vložte kľúč":
            "paste the key",
        "Kľúč:":
            "Key:",
        "Odstrániť":
            "Remove",
        "Súbory sa posielajú len vtedy, keď kliknete na Odoslať, a len na adresu zvolenej služby. Vlastný server (napr. Ollama na tomto počítači) nechá súbory doma. Citlivé a firemné súbory posielajte len tam, kde to smiete.":
            "Files are sent only when you click Send, and only to the chosen service's address. An own server (e.g. Ollama on this computer) keeps the files at home. Send sensitive and company files only where you are allowed to.",
        "AI s vlastným kľúčom":
            "AI with Your Own Key",
        "Model:":
            "Model:",
        "Načítať zoznam":
            "Load List",
        "Vyskúšať":
            "Test",
        "✓ Kľúč je uložený v Kľúčenke.":
            "✓ The key is stored in the Keychain.",
        "Kľúč zatiaľ nie je uložený.":
            "No key stored yet.",
        "Kľúč netreba (len ak ho server vyžaduje).":
            "No key needed (only if the server requires one).",
        "Stiahnuť Ollama":
            "Download Ollama",
        "Kde získať kľúč":
            "Where to get a key",
        "Ollama: nainštalujte ju, stiahnite model (napr. ollama pull gemma3) a kliknite Načítať zoznam. Obrázky čítajú len modely, ktoré vedia pozerať (vision).":
            "Ollama: install it, download a model (e.g. ollama pull gemma3) and click Load List. Only vision models can read images.",
        "Kľúč sa nepodarilo uložiť do Kľúčenky.":
            "The key could not be stored in the Keychain.",
        "Načítavam…":
            "Loading…",
        "Služba nevrátila žiadne modely.":
            "The service returned no models.",
        "Modelov: %@. Vyberte jeden zo zoznamu.":
            "Models: %@. Choose one from the list.",
        "Najprv vyberte model.":
            "Choose a model first.",
        "Pýtam sa %@…":
            "Asking %@…",
        "✓ Funguje. Odpoveď: %@":
            "✓ Works. Answer: %@",
        "AI s kľúčom":
            "AI with Key",
        "pokyny pre AI, napr. dátum na začiatok (nepovinné)":
            "instructions for the AI, e.g. date first (optional)",
        "Navrhnúť názvy cez AI":
            "Suggest Names with AI",
        "AI číta len súbory na tomto počítači.":
            "The AI reads only files on this computer.",
        "Obsah označených súborov sa odošle do %@; AI navrhne názvy a vy ich v tabuľke skontrolujete.":
            "The content of the selected files is sent to %@; the AI suggests names and you check them in the table.",
        "Navrhnúť názvy cez AI…":
            "Suggest Names with AI…",
        "Treba vlastný API kľúč: Nastavenia → AI s kľúčom.":
            "Needs your own API key: Settings → AI with Key.",
        "AI:":
            "AI:",
        "AI číta súbory %@–%@ z %@…":
            "The AI is reading files %@–%@ of %@…",
        "Vysvetliť chybu: %@":
            "Explain the Error: %@",
        "Odošle sa len text chyby do %@.":
            "Only the error text is sent to %@.",
        "Odoslané:":
            "Sent:",
        "Vysvetliť cez AI":
            "Explain with AI",
        "Rozpoznať text (%@)":
            "Recognize Text (%@)",
        "Rozpoznať text":
            "Recognize Text",
        "V súboroch sa nenašiel žiadny text: %@":
            "No text was found in the files: %@",
        "„%@“ sa nedá otvoriť.":
            "“%@” cannot be opened.",
        "Čo zaberá miesto…":
            "What Takes Up Space…",
        "Čo zaberá miesto":
            "What Takes Up Space",
        "Veľkosti sa v archíve nepočítajú":
            "Sizes are not computed inside an archive",
        "Otvorte v paneli priečinok na disku alebo na serveri.":
            "Open a folder on a disk or a server in the pane.",
        "Presunúť do koša…":
            "Move to Trash…",
        "Počítam veľkosti…":
            "Computing sizes…",
        "Priečinok je prázdny alebo sa nedá prečítať.":
            "The folder is empty or cannot be read.",
        "Spolu %@ · položiek: %@":
            "Total %@ · items: %@",
        "Presunúť „%@“ do koša?":
            "Move “%@” to the Trash?",
        "Uvoľní sa približne %@, keď kôš vyprázdnite. Z koša ich ešte môžete vrátiť.":
            "About %@ is freed once you empty the Trash. You can still restore them from the Trash.",
        "odkaz na iný súbor":
            "a link to another file",
        "AI prečíta textové súbory (do 200 kB), obrázky (zmenšené) a PDF a navrhne názvy. Priečinky, odkazy a iné súbory sa neodošlú. Nič sa nepremenuje, kým to nepotvrdíte.":
            "The AI reads text files (up to 200 kB), images (scaled down) and PDFs and suggests names. Folders, links and other files are not sent. Nothing is renamed until you confirm.",
        "Na tomto serveri sa súčty počítať nedajú":
            "Checksums cannot be computed on this server",
        "Server je pripojený priamo cez rsync, bez ssh, takže na ňom nejde spustiť príkaz.":
            "The server is connected directly over rsync, without ssh, so no command can run on it.",
        "Terminál:":
            "Terminal:",
        "V ňom sa otvorí AI agent aj „Otvoriť Terminál v tomto priečinku“.":
            "The AI agent and “Open Terminal in This Folder” open in it.",
        "Preskočené súbory sa nedajú z prenosu vynechať – prenos sa nespustil.":
            "The skipped files cannot be left out of the transfer – the transfer did not start.",
        "Terminál (macOS)":
            "Terminal (macOS)",
        "Na serveri je to odkaz alebo zvláštny súbor, nie obyčajný súbor.":
            "On the server this is a link or a special file, not a regular file.",
        "Presunúť označené súbory (%@) do koša?":
            "Move the marked files (%@) to the Trash?",
        "Súbory (%@): %@%@":
            "Files (%@): %@%@",
        "Spýtať sa AI na označené súbory (%@)…":
            "Ask AI About the Selected Files (%@)…",
        "Vytvoriť PDF z označených súborov (%@)":
            "Create PDF from the Selected Files (%@)",
        "Hotovo, súborov: %@.":
            "Done, files: %@.",
        "Prebieha prenos":
            "A transfer is in progress",
        "Prebiehajú prenosy (%@)":
            "Transfers in progress (%@)",
        "položiek: %@":
            "items: %@",
        "filter: %@ z %@":
            "filter: %@ of %@",
        "Položky (%@) z %@":
            "Items (%@) from %@",
        "Zmazať položky (%@)?":
            "Delete the items (%@)?",
        "položky (%@)":
            "items (%@)",
        "Presunúť položky (%@) do koša?":
            "Move the items (%@) to the Trash?",
        "Položiek v súbore: %@. Pridajú sa tie, ktoré ešte nemáte; existujúce položky, porty, kľúče ani heslá sa neprepíšu.":
            "Items in the file: %@. Those you do not have yet will be added; existing items, ports, keys and passwords are not overwritten.",
        "Zmenených názvov: %@ z %@.":
            "Names to change: %@ of %@.",
        "Odoslať obsah položiek (%@) do %@?":
            "Send the content of the items (%@) to %@?",
        "AI navrhla názvy (%@) – skontrolujte ich v tabuľke a potom Premenovať.":
            "The AI suggested names (%@) – check them in the table, then Rename.",
        "⚠︎ Rozdielov: %@":
            "⚠︎ Differences: %@",
        "\nOverenie – rozdielov: %@.\n":
            "\nVerification – differences: %@.\n",
        "Overenie našlo rozdiely (%@)%@":
            "Verification found differences (%@)%@",
        "K portu nemáte prístup.":
            "You have no access to the port.",
        "V systéme chýba program screen.":
            "The screen program is missing from the system.",
        "Sériová konzola…":
            "Serial Console…",
        "USB sériový port":
            "USB serial port",
        "Port používa iný program (napr. už otvorená konzola).":
            "Another program is using the port (for example a console that is already open).",
        "Koniec: Ctrl-A, potom K a Y. Break (napr. obnova hesla): Ctrl-A, potom B.":
            "Quit: Ctrl-A, then K and Y. Break (e.g. password recovery): Ctrl-A, then B.",
        "konzola":
            "console",
        "Uložiť záznam relácie do priečinka panela":
            "Save a session log to the pane's folder",
        "Sériová konzola":
            "Serial Console",
        "Konzola switcha, routera a podobných zariadení cez USB konzolový kábel. Appka kábel nájde sama, zistí rýchlosť linky a otvorí konzolu v termináli (Nastavenia → AI → Terminál).":
            "Console of a switch, router or similar device over a USB console cable. The app finds the cable, detects the line speed and opens the console in a terminal (Settings → AI → Terminal).",
        "Zistiť automaticky":
            "Detect automatically",
        "Záznam sa ukladá do priečinka na disku – otvorte ho v paneli.":
            "The log is saved to a folder on disk – open one in the pane.",
        "Kábel:":
            "Cable:",
        "Rýchlosť:":
            "Speed:",
        "Otvoriť konzolu":
            "Open Console",
        "Nenašiel sa žiadny kábel – zapojte USB konzolový kábel":
            "No cable found – plug in a USB console cable",
        "Zisťujem rýchlosť linky…":
            "Detecting the line speed…",
        " – zariadenie odpovedá: %@":
            " – the device replies: %@",
        "✓ Rýchlosť %@ b/s":
            "✓ Speed %@ bps",
        "Zariadenie neodpovedalo – konzola je na 9600 b/s. Ak v nej nič nevidíte, stlačte Enter, prípadne zvoľte inú rýchlosť.":
            "The device did not reply – the console runs at 9600 bps. If you see nothing in it, press Enter or choose another speed.",
        "✓ Konzola je otvorená (%@ b/s).":
            "✓ The console is open (%@ bps).",
        "Terminálová verzia…":
            "Terminal Version…",
        "Dva panely ako v mc (F5 kopírovať, F10 koniec):":
            "Two panes like mc (F5 copy, F10 quit):",
        "Terminálová verzia (rscc)":
            "Terminal version (rscc)",
        "V Termináli môžete kopírovať, presúvať, zrkadliť a overovať aj bez okna – s tými istými obľúbenými a servermi, napríklad:":
            "In Terminal you can copy, move, mirror and verify without the window – with the same favorites and servers, for example:",
        "Príkaz má dve mená: rscc a rsync-commander-cli. Celý návod: man rscc alebo rscc --help.":
            "The command has two names: rscc and rsync-commander-cli. Full manual: man rscc or rscc --help.",
        "Chýba Python 3 – rscc ho potrebuje. Nainštalujte ho v Termináli jedným z príkazov:":
            "Python 3 is missing – rscc needs it. Install it in Terminal with one of these commands:",
        "Príkaz je pripravený: %@":
            "The command is ready: %@",
        "~/.local/bin/rscc dnes ukazuje inam: %@":
            "~/.local/bin/rscc currently points elsewhere: %@",
        "Pridať príkaz rscc":
            "Add the rscc Command",
        "Príkaz rscc sa nepodarilo pridať":
            "The rscc command could not be added",
        "%@ už existuje a nie je to odkaz – appka ho neprepíše.":
            "%@ already exists and is not a link – the app will not overwrite it.",
        "V balíku appky chýba rscc.py.":
            "rscc.py is missing from the app bundle.",
        "Príkaz rscc je pridaný":
            "The rscc command was added",
        "Otvorte nové okno Terminálu a skúste: rscc --help":
            "Open a new Terminal window and try: rscc --help",
        "Priečinok ~/.local/bin ešte nie je v PATH. Pridajte do ~/.zprofile tento riadok a otvorte nové okno Terminálu:":
            "The folder ~/.local/bin is not in PATH yet. Add this line to ~/.zprofile and open a new Terminal window:",
        "Nezabudnite ešte nainštalovať Python 3 (brew install python alebo xcode-select --install).":
            "Remember to install Python 3 as well (brew install python or xcode-select --install).",
        "Terminál: samotné rscc otvorí dva panely (inak len príkazy; panely vždy cez rscc ui)":
            "Terminal: plain rscc opens the two panes (otherwise it only lists the commands; the panes always open with rscc ui)",
        "Platí pre príkaz rscc v Termináli. Zapnuté: samotné rscc otvorí dvojpanelové rozhranie. Vypnuté: vypíše prehľad príkazov. Príkazy ako rscc copy, skripty a cron sa správajú vždy rovnako. To isté nastavíte aj príkazom rscc ui --default / --no-default alebo v paneloch cez F9.":
            "Applies to the rscc command in Terminal. On: plain rscc opens the two-pane interface. Off: it prints the list of commands. Commands such as rscc copy, scripts and cron always behave the same. You can also change this with rscc ui --default / --no-default, or in the panes with F9.",
        "jednorazovo":
            "one time",
        "každý deň o %@":
            "every day at %@",
        "o %@":
            "at %@",
        "každých %@ h":
            "every %@ h",
        "Po":
            "Mo",
        "Ut":
            "Tu",
        "St":
            "We",
        "Št":
            "Th",
        "Pi":
            "Fr",
        "So":
            "Sa",
        "Ne":
            "Su",
        "dnes %@":
            "today %@",
        "zajtra %@":
            "tomorrow %@",
        "Zmeškaný prenos „%@“":
            "Missed transfer “%@”",
        "Mal sa spustiť %@, keď appka nebežala.":
            "It was due to run %@ while the app was not running.",
        "Spustiť teraz":
            "Run Now",
        "Prenos sa spustí o 2 minúty":
            "The transfer starts in 2 minutes",
        "Zdroj sa nenašiel: %@":
            "Source not found: %@",
        "Disk %@ nie je pripojený.":
            "Disk %@ is not mounted.",
        "Prenos sa nepodarilo spustiť.":
            "The transfer could not be started.",
        "Zrušené.":
            "Cancelled.",
        "Prenos „%@“ zlyhal – skúsim to znova o 5 minút":
            "Transfer “%@” failed – I will try again in 5 minutes",
        "Pokus %@ zo %@: %@":
            "Attempt %@ of %@: %@",
        "Naplánovaný prenos „%@“ je hotový":
            "Scheduled transfer “%@” is done",
        "Naplánovaný prenos „%@“ zlyhal":
            "Scheduled transfer “%@” failed",
        "O chvíľu":
            "In a moment",
        "Jednorazovo v čase":
            "Once at a set time",
        "Každý deň":
            "Every Day",
        "Vo vybrané dni":
            "On Selected Days",
        "Opakovane každých N hodín":
            "Repeat Every N Hours",
        "Naplánovať prenos":
            "Schedule Transfer",
        "Zmeniť čas prenosu":
            "Change Transfer Time",
        "Appka musí v tom čase bežať (stačí v menu lište). Kým je niečo naplánované, Mac neprejde do spánku sám od seba – obrazovka zhasnúť môže, zatvorenie veka ho však uspí. Keď spojenie so serverom zlyhá alebo disk nie je pripojený, appka to skúsi znova 3-krát po 5 minútach.":
            "The app has to be running at that time (the menu bar is enough). While anything is scheduled, the Mac does not go to sleep on its own – the screen may turn off, but closing the lid will put it to sleep. If the server connection fails or the disk is not mounted, the app tries again 3 times, 5 minutes apart.",
        "Zrkadlenie zmaže v cieli súbory, ktoré v zdroji nie sú – v naplánovanom čase sa už nebude pýtať.":
            "Mirroring deletes files in the destination that are not in the source – at the scheduled time it will no longer ask.",
        "minút":
            "minutes",
        "hodín":
            "hours",
        "Kedy:":
            "When:",
        "O:":
            "In:",
        "Čas:":
            "Time:",
        "Dni:":
            "Days:",
        "Každých:":
            "Every:",
        "Naplánovať":
            "Schedule",
        "Tento čas už prešiel":
            "That time has already passed",
        "Zvoľte čas v budúcnosti.":
            "Choose a time in the future.",
        "Prvé spustenie: %@":
            "First run: %@",
        "Vyberte aspoň jeden deň.":
            "Choose at least one day.",
        "Tento čas už prešiel.":
            "That time has already passed.",
        "Zmeniť čas":
            "Change Time",
        "Zrušiť naplánovanie":
            "Cancel Schedule",
        "Práve beží":
            "Running now",
        "Ďalší pokus %@":
            "Next attempt %@",
        "Naplánované na %@":
            "Scheduled for %@",
        "Už sa nespustí":
            "Will not run again",
        "Zrušiť naplánovaný prenos „%@“?":
            "Cancel scheduled transfer “%@”?",
        "Nechať":
            "Keep",
        "Je naplánovaný prenos":
            "Transfer is scheduled",
        "Naplánované prenosy (%@)":
            "Scheduled Transfers (%@)",
        "Kým je appka vypnutá, naplánované prenosy sa nespustia. Najbližší: „%@“ %@. Po ďalšom spustení sa appka na zmeškané opýta.":
            "While the app is not running, scheduled transfers will not start. Next: “%@” %@. The next time the app starts, it will ask about missed ones.",
        "Ukončiť":
            "Quit",
        "⏰ Naplánované (%@) – najbližší %@…":
            "⏰ Scheduled (%@) – next %@…",
        "Naplánovať prenos…":
            "Schedule Transfer…",
        "Naplánované prenosy…":
            "Scheduled Transfers…",
        "Naplánované: „%@“ %@ – vidno ho v okne Prenosy.":
            "Scheduled: “%@” %@ – you can see it in the Transfers window.",
        "Naplánovať…":
            "Schedule…",
        "Prepísať len staršie súbory (novšie v cieli nechať)":
            "Overwrite only older files (keep newer ones at the destination)",
        "Neprepisovať súbory, ktoré v cieli už sú":
            "Do not overwrite files that already exist at the destination",
        "Po prenose overiť obsah kontrolnými súčtami":
            "After transfer, verify content with checksums",
        "Jedna aktuálna kópia – zmenené súbory sa prepíšu":
            "One current copy – changed files are overwritten",
        "Kópia + staré verzie bokom (_verzie/dátum)":
            "Copy + old versions set aside (_verzie/date)",
        "Každý beh do nového priečinka s dátumom (snímky)":
            "Each run into a new dated folder (snapshots)",
        "posledných snímok (staršie sa zmažú)":
            "latest snapshots (older ones are deleted)",
        "Ako ukladať:":
            "How to save:",
        "Ponechať:":
            "Keep:",
        "Súbory v cieli:":
            "Files at destination:",
        "Cieľ je vždy jedna aktuálna kópia. Zmenené súbory sa prepíšu, nedokončený súbor sa pri ďalšom behu dokončí.":
            "The destination is always one current copy. Changed files are overwritten; an unfinished file is completed on the next run.",
        "Pred prepísaním alebo zmazaním sa stará verzia súboru presunie do priečinka _verzie/dátum v cieli – nič sa nestratí. Staré verzie zaberajú miesto; zmazať ich môžete kedykoľvek.":
            "Before a file is overwritten or deleted, its old version is moved to the _verzie/date folder at the destination – nothing is lost. Old versions take up space; you can delete them at any time.",
        "Každá záloha je v novom priečinku s dátumom a časom. Nezmenené súbory sa len prepoja s predošlou zálohou (nezaberajú miesto znova). Funguje na diskoch s pevnými odkazmi (APFS, ext4, NTFS) a na serveroch; na FAT/exFAT sa kopíruje všetko.":
            "Each backup goes into a new folder named with the date and time. Unchanged files are only linked to the previous backup (they do not take up space again). Works on disks with hard links (APFS, ext4, NTFS) and on servers; on FAT/exFAT everything is copied.",
        "staré verzie v _verzie":
            "old versions in _verzie",
        "snímky %@/%@":
            "snapshots %@/%@",
        "len relatívna cesta bez „..“":
            "relative path only, without “..”",
        "len ../meno":
            "only ../name",
        "Appka beží z obrazu disku alebo z dočasného miesta. Presuňte ju najprv do priečinka Aplikácie a potom príkaz pridajte znova.":
            "The app is running from a disk image or a temporary location. Move it to the Applications folder first, then add the command again.",
        "Ukladať heslá k serverom do Kľúčenky":
            "Save server passwords in the Keychain",
        "Zmeniť pre celý Mac…":
            "Change for the Whole Mac…",
        "Vypnuté: heslo k serveru sa nikdy neuloží ani nepoužije z Kľúčenky – appka sa pýta zakaždým. Vypnúť si to môže každý sám; zapnúť len vtedy, keď to správca Macu nezakázal.":
            "Off: a server password is never saved or used from the Keychain – the app asks every time. Anyone can turn this off for themselves; it can be turned on only if the administrator of the Mac has not forbidden it.",
        "Pre všetkých používateľov tohto Macu: povolené":
            "For all users of this Mac: allowed",
        "Pre všetkých používateľov tohto Macu: zakázané správcom":
            "For all users of this Mac: forbidden by the administrator",
        "Zmazať aj uložené heslá k serverom?":
            "Also delete saved server passwords?",
        "Zmažú sa len heslá k serverom vo vašej Kľúčenke (API kľúče k AI ostanú). Ostatní používatelia tohto Macu majú vlastné Kľúčenky – svoje uložené heslá si musí každý zmazať sám. Nech ich zmažete alebo nie, kým je ukladanie vypnuté, appka ich nepoužije.":
            "Only the server passwords in your Keychain will be deleted (API keys for AI stay). Other users of this Mac have their own Keychains – each of them has to delete their saved passwords themselves. Whether you delete them or not, the app will not use them while saving is off.",
        "Zmazať moje uložené heslá":
            "Delete My Saved Passwords",
        "Zmazané heslá k serverom: %@":
            "Server passwords deleted: %@",
        "Povoliť uložené heslá na tomto Macu?":
            "Allow saved passwords on this Mac?",
        "Zakázať uložené heslá pre všetkých používateľov tohto Macu?":
            "Forbid saved passwords for all users of this Mac?",
        "Používatelia si potom môžu heslá k serverom ukladať do svojich Kľúčeniek (každý si to môže sám vypnúť).":
            "Users can then save server passwords in their own Keychains (each of them can turn it off for themselves).",
        "Žiadny používateľ tohto Macu si heslo k serveru neuloží ani nepoužije z Kľúčenky – appka sa bude pýtať zakaždým. Zrušiť to môže len správca.":
            "No user of this Mac will save a server password or use one from the Keychain – the app will ask every time. Only an administrator can undo this.",
        "macOS sa opýta na heslo správcu. Nastavenie sa zapíše do %@.":
            "macOS will ask for an administrator password. The setting is written to %@.",
        "Povoliť…":
            "Allow…",
        "Zakázať…":
            "Forbid…",
        "Už beží iný prenos": "Another transfer is already running",
        "„%@“ môže začať hneď popri ňom, alebo počkať vo fronte, kým skončí to, čo beží teraz. Prenosy vo fronte idú po jednom.": "“%@” can start right away alongside it, or wait in the queue until what is running now has finished. Queued transfers run one at a time.",
        "Do fronty": "Queue",
        "Nabudúce sa nepýtať (dá sa zmeniť v Nastaveniach)": "Don’t ask next time (can be changed in Settings)",
        "Posunúť vo fronte dopredu": "Move up in the queue",
        "Posunúť vo fronte dozadu": "Move down in the queue",
        "Opýtať sa": "Ask",
        "Zaradiť do fronty": "Add to the queue",
        "Spustiť hneď popri ňom": "Start now alongside it",
        "Prenos vo fronte počká, kým skončí všetko, čo bežalo, keď ste ho zadali, a prenosy pred ním vo fronte. V okne Prenosy sa dá spustiť hneď alebo posunúť vo fronte.": "A queued transfer waits until everything that was running when you added it, and the transfers ahead of it in the queue, have finished. In the Transfers window you can start it right away or move it in the queue.",
        "Keď už beží iný prenos:": "When another transfer is already running:",
        "Beží prenosov: %@": "Transfers running: %@",
        "Čaká vo fronte: %@": "Queued: %@",
        "Beží viac prenosov naraz: ktorý ukázať vo výpise a v riadku s priebehom": "Several transfers are running: which one to show in the output and in the progress row",
        "Rsync Commander ako nástroj pre AI (MCP)": "Rsync Commander as a Tool for AI (MCP)",
        "Claude Desktop, Claude Code a ďalšie aplikácie s podporou MCP môžu Rsync Commander používať ako nástroj: prezrieť priečinky aj na serveri, porovnať ich, kopírovať s overením kontrolnými súčtami a povedať, ktorý prenos zlyhal a prečo. Pred každým krokom sa vás aplikácia opýta. Presun a zrkadlenie (mažú súbory) sú vypnuté, kým ich nepovolíte (--allow-changes). Heslá k serverom sa berú len z Kľúčenky.": "Claude Desktop, Claude Code and other apps that support MCP can use Rsync Commander as a tool: browse folders, also on servers, compare them, copy with checksum verification and tell you which transfer failed and why. The app asks you before every step. Move and mirror (they delete files) stay off until you allow them (--allow-changes). Server passwords come only from the Keychain.",
        "Claude Desktop, Claude Code a ďalšie aplikácie s podporou MCP môžu Rsync Commander používať ako nástroj: prezrieť priečinky aj na serveri, porovnať ich, kopírovať s overením kontrolnými súčtami a povedať, ktorý prenos zlyhal a prečo. Pred každým krokom sa vás aplikácia opýta. Presun a zrkadlenie (mažú súbory) sú vypnuté, kým ich nepovolíte (--allow-changes). Heslá k serverom sa berú len z peňaženky systému.": "Claude Desktop, Claude Code and other apps that support MCP can use Rsync Commander as a tool: browse folders, also on servers, compare them, copy with checksum verification and tell you which transfer failed and why. The app asks you before every step. Move and mirror (they delete files) stay off until you allow them (--allow-changes). Server passwords come only from the system wallet.",
        "Príklady: „Zálohuj priečinok Dokumenty na server zaloha:/data a over, že dorazil celý.“ · „Porovnaj ~/Projekty s kópiou na serveri a povedz, čo na nej chýba.“ · „Ktorý prenos dnes zlyhal a prečo?“ · „Nájdi v Stiahnutých všetky PDF faktúry.“": "Examples: “Back up the Documents folder to the server backup:/data and check that all of it arrived.” · “Compare ~/Projects with the copy on the server and tell me what is missing there.” · “Which transfer failed today and why?” · “Find all PDF invoices in Downloads.”",
        "Skopírovať príkaz pre Claude Code": "Copy the Command for Claude Code",
        "Skopírovať nastavenie pre Claude Desktop": "Copy the Settings for Claude Desktop",
        "Chýba Python 3 – nainštalujte ho (brew install python alebo xcode-select --install) a skúste znova.": "Python 3 is missing – install it (brew install python or xcode-select --install) and try again.",
        "✓ Skopírované. Vložte príkaz do Terminálu (raz) a v Claude Code sa objavia nástroje Rsync Commandera.": "✓ Copied. Paste the command into Terminal (once) and Rsync Commander’s tools appear in Claude Code.",
        "✓ Skopírované. Vložte príkaz do terminálu (raz) a v Claude Code sa objavia nástroje Rsync Commandera.": "✓ Copied. Paste the command into a terminal (once) and Rsync Commander’s tools appear in Claude Code.",
        "✓ Skopírované. V Claude Desktop: Nastavenia → Developer → Edit Config, vložte časť „rsync-commander“ do „mcpServers“ a Claude reštartujte.": "✓ Copied. In Claude Desktop: Settings → Developer → Edit Config, paste the “rsync-commander” part into “mcpServers” and restart Claude.",
        "Príkaz rscc sa nenašiel – nainštalujte balík rsync-commander-cli.": "The rscc command was not found – install the rsync-commander-cli package.",
        "„%@“ je medzi označenými viackrát (z rôznych priečinkov). Do jedného priečinka sa naraz preniesť nedajú – jedna by prepísala druhú. Označte len jednu z nich.": "“%@” is selected more than once (from different folders). They cannot go into one folder at once – one would overwrite the other. Select only one of them.",
        "Do zoznamu výsledkov sa kopírovať nedá": "You cannot copy into a list of results",
        "Do zoznamu výsledkov sa vložiť nedá – otvorte priečinok": "You cannot paste into a list of results – open a folder",
        "Duplicity (%@ skupín)": "Duplicates (%@ groups)",
        "Hľadanie: %@": "Search: %@",
        "Hromadné premenovanie funguje v priečinku": "Batch rename works in a folder",
        "Položky v zozname výsledkov sú z rôznych priečinkov. Premenujte ich jednotlivo (F2), alebo otvorte ich priečinok.": "The items in the list of results come from different folders. Rename them one by one (F2), or open their folder.",
        "Stlačte ⌫ – vrátite sa do priečinka, z ktorého sa hľadalo.": "Press ⌫ to go back to the folder that was searched.",
        "Stlačte Backspace – vrátite sa do priečinka, z ktorého sa hľadalo.": "Press Backspace to go back to the folder that was searched.",
        "V druhom paneli otvorte priečinok, kam sa má kopírovať.": "Open the destination folder in the other pane.",
        "V zozname výsledkov sa priečinok vytvoriť nedá": "You cannot create a folder in a list of results",
        "Viac položiek má rovnaký názov": "Several items have the same name",
        "Všetky do panela": "All to the Pane",
        "Všetky duplicity sa ukážu v paneli ako zoznam – dajú sa porovnať, kopírovať či mazať ako v priečinku. ⌫ sa vráti do priečinka.": "All duplicates are shown in the pane as a list – compare, copy or delete them as in a folder. ⌫ goes back to the folder.",
        "Všetky duplicity sa ukážu v paneli ako zoznam – dajú sa porovnať, kopírovať či mazať ako v priečinku. Backspace sa vráti do priečinka.": "All duplicates are shown in the pane as a list – compare, copy or delete them as in a folder. Backspace goes back to the folder.",
        "Všetky nájdené položky sa ukážu v paneli ako zoznam – dajú sa kopírovať, presúvať, mazať či premenovať ako v priečinku. ⌫ sa vráti do priečinka.": "All found items are shown in the pane as a list – copy, move, delete or rename them as in a folder. ⌫ goes back to the folder.",
        "Všetky nájdené položky sa ukážu v paneli ako zoznam – dajú sa kopírovať, presúvať, mazať či premenovať ako v priečinku. Backspace sa vráti do priečinka.": "All found items are shown in the pane as a list – copy, move, delete or rename them as in a folder. Backspace goes back to the folder.",
        "výsledky – ⌫ späť do priečinka": "results – ⌫ back to the folder",
        "výsledky – Backspace späť do priečinka": "results – Backspace back to the folder",
        "Zobraziť v paneli": "Show in the Pane",
        "Označte v zozname výsledkov súbory alebo priečinky, ktoré chcete %@.": "Select the files or folders you want to %@ in the list of results.",
        "Viac…": "More…",
        "Menej": "Less",
        "AI neodpovedala v očakávanom tvare – skúste to opísať inak.": "The AI did not answer in the expected form – try describing it differently.",
        "Odošle sa:": "Will be sent:",
        "Skontrolujte, čo sa odošle, a kliknite na Odoslať.": "Check what will be sent and click Send.",
        "Vyplniť (AI)": "Fill In (AI)",
        "Odošle sa len táto veta do %@.": "Only this sentence is sent to %@.",
        "Vyplnené – skontrolujte to.": "Filled in – please check it.",
        "Opíšte, čo hľadáte – napr. fotky z leta 2024 väčšie ako 5 MB": "Describe what you are looking for – e.g. photos from summer 2024 larger than 5 MB",
        "Opísať slovami, čo vynechať (AI)": "Describe in words what to leave out (AI)",
        "Čo vynechať?": "What to leave out?",
        "napr. bez node_modules, dočasných súborov a videí": "e.g. without node_modules, temporary files and videos",
        "AI nenavrhla žiadne masky.": "The AI suggested no patterns.",
        "Doplnené: %@": "Added: %@",
        "napr. každý pracovný deň o 22:00, nechať 5 verzií": "e.g. every working day at 22:00, keep 5 versions",
        "Slovami:": "In words:",
        "Vyplnené – skontrolujte čas a dni.": "Filled in – check the time and days.",
        "Zhrnúť (AI)": "Summarize (AI)",
        "Zhrnutie porovnania": "Comparison Summary",
        "Odošlú sa len cesty rozdielov (%@), nie obsah súborov, do %@.": "Only the paths of the differences (%@) are sent to %@, not the contents of files.",
        "Roztriediť priečinok (AI)": "Sort Folder (AI)",
        "Roztriediť priečinok (AI)…": "Sort Folder (AI)…",
        "Pokyny (nepovinné) – napr. faktúry podľa roku, fotky zvlášť": "Instructions (optional) – e.g. invoices by year, photos separately",
        "Navrhnúť": "Suggest",
        "Presunúť do": "Move to",
        "V priečinku nie sú žiadne súbory.": "There are no files in the folder.",
        "Navrhnúť odošle len názvy týchto súborov (%@) do %@, nie ich obsah.": "Suggest sends only the names of these files (%@) to %@, not their contents.",
        "Priečinok má viac súborov – berie sa prvých %@.": "The folder has more files – the first %@ are used.",
        "Vrátiť späť": "Undo",
        "Presunúť označené": "Move Selected",
        "AI nenavrhla žiadne presuny.": "The AI suggested no moves.",
        "Návrh: %@ súborov do %@ priečinkov. Skontrolujte ho – stĺpec „Presunúť do“ sa dá upraviť, odznačené ostanú na mieste.": "Suggestion: %@ files into %@ folders. Check it – the “Move to” column can be edited, unchecked files stay where they are.",
        "Presunuté: %@.": "Moved: %@.",
        "Kým je okno otvorené, dá sa to vrátiť späť.": "While the window is open, this can be undone.",
        "Nepresunuté: %@": "Not moved: %@",
        "Vrátené späť.": "Undone.",
        "Vrátené späť, okrem %@ súborov (na pôvodnom mieste je už iný súbor).": "Undone, except for %@ files (another file is now in the original place).",
        "Roztriediť sa dá priečinok na tomto počítači": "Only a folder on this computer can be sorted",
        "Najprv zapnite AI s kľúčom": "Turn on AI with Key first",
        "Roztriedenie navrhuje AI cez API. Nastavte ju v Nastavenia → AI s kľúčom.": "The sorting is suggested by AI through an API. Set it up in Settings → AI with Key.",
        "Spustí sa, keď skončia prenosy pred ním.": "Starts when the transfers before it finish.",
        "Spustiť znova": "Run Again",
        "Druhý panel: ": "Other pane: ",
        "Cieľ:": "Destination:",
        "Vyskúšať spojenie": "Test Connection",
        "✓ Spojenie funguje, do priečinka sa dá zapisovať.": "✓ The connection works and the folder is writable.",
        "✗ Server odpovedá, ale priečinok neexistuje alebo sa doň nedá zapisovať.": "✗ The server answers, but the folder does not exist or is not writable.",
        "Pripojenie zlyhalo (kód %@).": "The connection failed (code %@).",
        "✗ Disk %@ nie je pripojený.": "✗ Disk %@ is not connected.",
        "✓ Priečinok existuje a dá sa doň zapisovať.": "✓ The folder exists and is writable.",
        "✗ Priečinok neexistuje alebo sa doň nedá zapisovať.": "✗ The folder does not exist or is not writable.",
        "Zvoľte ako cieľ priečinok na tomto Macu.": "Choose a folder on this Mac as the destination.",
        "Zvoľte ako cieľ priečinok na tomto počítači.": "Choose a folder on this computer as the destination.",
        "Vynechať z prenosu": "Leave Out of the Transfer",
        "\n[vynechané z prenosu: %@]\n": "\n[left out of the transfer: %@]\n",
        "Naplánované prenosy": "Scheduled Transfers",
        "Naplánované: „%@“ %@": "Scheduled: “%@” %@",
        "spolu %@": "%@ in total",
        "Otvoriť okno Prenosy": "Open the Transfers Window",
        "Vymazať dokončené": "Clear Finished",
        "Cesta nesmie začínať pomlčkou: %@": "A path must not start with a hyphen: %@",
        "Súbory s novým riadkom v názve sa na serveri nepočítajú: %@": "Files with a line break in the name are not checked on the server: %@",
        "Názov s novým riadkom sa nedá synchronizovať – skopírujte ho ručne.": "A name with a line break cannot be synchronized – copy it manually.",
        "Na mieste sieťového disku %@ je teraz pripojený iný server – prenos sa nespustil.": "A different server is now mounted in place of the network disk %@ – the transfer did not start.",
        "Na mieste sieťového disku %@ je teraz pripojený iný server – prenos sa zastavil.": "A different server is now mounted in place of the network disk %@ – the transfer stopped.",
        "Sieťový disk %@ nie je pripojený – prenos sa nespustil, aby nič nezapísal na tento počítač.": "The network disk %@ is not connected – the transfer did not start, so nothing is written to this computer.",
        "Sieťový disk %@ medzičasom zmizol – prenos sa zastavil, aby nič nezapísal na tento počítač.": "The network disk %@ has disappeared in the meantime – the transfer stopped so nothing is written to this computer.",
        "Sieťové disky odpojené (%@) – znova ich pripojíte v ponuke Disky.": "Network disks disconnected (%@) – reconnect them from the Disks menu.",
        "Sieťový disk %@ sa odpojí po skončení prenosu.": "The network disk %@ will be disconnected when the transfer ends.",
        "Sieťový disk %@ sa nepodarilo odpojiť: %@": "The network disk %@ could not be disconnected: %@",
        "Pripojiť znova: %@": "Reconnect: %@",
        "Pri odchode panela zo sieťového disku ponúknuť jeho vysunutie": "Offer to eject a network disk when a pane leaves it",
        "Vysunúť sieťový disk „%@“?": "Eject the network disk “%@”?",
        "Panel z neho odišiel a nepoužíva ho iný panel ani prenos.": "The pane has left it and no other pane or transfer uses it.",
        "Nechať pripojený": "Keep Connected",
        "Nepýtať sa": "Don’t Ask",
        "Zatvorením okna appku ukončiť (nebeží na pozadí)": "Quit the app when the window is closed (no background running)",
        "Naplánované prenosy sa spúšťajú, len kým appka beží.": "Scheduled transfers only start while the app is running.",
        "Rsync Commander beží aj na pozadí": "Rsync Commander Keeps Running in the Background",
        "Po zatvorení okna appka nekončí – ostane ikona v menu lište vpravo hore, kde vidno aj priebeh prenosov. Na Macu s výrezom displeja môže byť ikona schovaná za výrezom, keď je v lište veľa ikon.": "Closing the window does not quit the app – an icon stays in the menu bar at the top right, which also shows transfer progress. On a Mac with a notch the icon may be hidden behind the notch when the menu bar is full.",
        "Po zatvorení okna appka nekončí – ostane v Docku a priebeh prenosov ukazuje okno Prenosy.": "Closing the window does not quit the app – it stays in the Dock and the Transfers window shows transfer progress.",
        "Naplánované prenosy sa spúšťajú, len kým appka beží. Okno znova otvoríte opätovným spustením appky. Zmeniť sa to dá kedykoľvek v Nastavenia → Všeobecné.": "Scheduled transfers only start while the app is running. Launch the app again to reopen the window. You can change this at any time in Settings → General.",
        "Nechať bežať na pozadí": "Keep Running in the Background",
        "Ukončiť pri zatvorení okna": "Quit When the Window Closes",
        "Vzhľad": "Appearance",
        "Súbory a prenosy": "Files & Transfers",
        "Súbory": "Files",
        "Bezpečnosť": "Security",
        "Terminál": "Terminal",
        "Základ": "Basics",
        "Pri mazaní ponúkať aj „Prepísať a zmazať“": "When deleting, also offer “Overwrite and Delete”",
        "Súbor sa pred zmazaním prepíše náhodnými dátami, takže ho bežné záchranné programy neobnovia. Určené pre USB kľúče a pamäťové karty; na SSD to nie je spoľahlivé.": "The file is overwritten with random data before it is deleted, so ordinary recovery programs cannot restore it. Meant for USB sticks and memory cards; on an SSD it is not reliable.",
    ]
    static let fr: [String: String] = [
        "\n\nNa niektorých diskoch Kôš nie je – skúste Zmazať natrvalo.": "\n\nCertains volumes n’ont pas de Corbeille – essayez Supprimer définitivement.",
        "\n\nNa serveri Kôš nie je – zmazanie sa nedá vrátiť.": "\n\nIl n’y a pas de Corbeille sur le serveur – la suppression est irréversible.",
        "\n\nPriečinky sa zmažú aj s celým obsahom.": "\n\nLes dossiers sont supprimés avec tout leur contenu.",
        "\n\nZ Koša sa dajú položky obnoviť, zmazanie natrvalo sa vrátiť nedá.": "\n\nLes éléments peuvent être restaurés depuis la Corbeille ; la suppression définitive est irréversible.",
        "\n\nZdroj sa zmaže hneď po úspešnom prenose.": "\n\nLa source est supprimée juste après un transfert réussi.",
        "\n=== Prenos cez SSH (bez rsyncu) ===\n": "\n=== Transfert via SSH (sans rsync) ===\n",
        "\nOverenie: zdroj a cieľ sa zhodujú.\n": "\nVérification : la source et la destination concordent.\n",
        "\nPrenesené: %@\n": "\nTransféré : %@\n",
        "\n[pokračujem]\n": "\n[repris]\n",
        "\n[pozastavené]\n": "\n[en pause]\n",
        "\n[zmena limitu rýchlosti: %@]\n": "\n[limite de vitesse modifiée : %@]\n",
        "\n… a ďalších %@": "\n… et %@ de plus",
        "\n→ %@\n\nUloží sa aj aktuálne nastavenie volieb pod panelmi. Úlohu potom spustíte z menu Úlohy.": "\n→ %@\n\nLes options actuelles sous les panneaux sont également enregistrées. Lancez la tâche plus tard depuis le menu Tâches.",
        " (nanečisto)": " (simulation)",
        " · nerozhodnuté: %@": " · non décidé : %@",
        " – zdroj ostal nedotknutý": " – la source n’a pas été modifiée",
        "%@\n\n%@\n\nSúbor ostáva otvorený v editore – po ďalšom uložení sa nahrávanie skúsi znova.": "%@\n\n%@\n\nLe fichier reste ouvert dans l’éditeur – l’envoi sera retenté après le prochain enregistrement.",
        "%@\n\nNajčastejšie ho ešte používa iná aplikácia alebo prebiehajúci prenos.": "%@\n\nEn général, une autre application ou un transfert en cours l’utilise encore.",
        "%@\n\nUž prenesené súbory ostanú na mieste. Keď ten istý prenos spustíte znova, rsync preskočí hotové súbory a naviaže tam, kde skončil.": "%@\n\nLes fichiers déjà transférés restent en place. Si vous relancez le même transfert, rsync ignore les fichiers terminés et reprend là où il s’était arrêté.",
        "%@ (predvolená)": "%@ (par défaut)",
        "%@ h %@ min": "%@ h %@ min",
        "%@ min %@ s": "%@ min %@ s",
        "%@ nevie prevziať otázku z odkazu.": "%@ ne peut pas recevoir de question via un lien.",
        "%@ nie je nainštalovaný. Návod: %@": "%@ n’est pas installé. Installation : %@",
        "%@ sa na serveri počítať nedá – zvoľte SHA-256, SHA-1, MD5 alebo SHA-512.": "%@ ne peut pas être calculé sur un serveur – choisissez SHA-256, SHA-1, MD5 ou SHA-512.",
        "%@ × %@": "%@ × %@",
        "%@ – rsync vie len SSH/SFTP": "%@ – rsync ne fonctionne que via SSH/SFTP",
        "%@: kľúč je vo formáte PuTTY (.ppk), ktorý ssh nevie čítať – treba ho previesť": "%@ : la clé est au format PuTTY (.ppk), que ssh ne sait pas lire – elle doit être convertie",
        "%@: kľúčový súbor sa nenašiel (%@)": "%@ : fichier de clé introuvable (%@)",
        "%@: otvorené v editore. Po každom uložení sa nahrá späť na server.": "%@ : ouvert dans l’éditeur. Il est renvoyé sur le serveur après chaque enregistrement.",
        "(Odpoveď je skrátená – dosiahla najväčšiu dĺžku.)": "(La réponse est tronquée – longueur maximale atteinte.)",
        "(bez otázky)": "(sans question)",
        "(treba LibreOffice)": "(nécessite LibreOffice)",
        "(vypýta si heslo k Macu; inštalácia môže trvať niekoľko minút)": "(le mot de passe de votre Mac sera demandé ; l’installation peut prendre quelques minutes)",
        "(výpis je skrátený)": "(sortie tronquée)",
        "/cesta alebo user@server:/cesta": "/chemin ou utilisateur@serveur:/chemin",
        "/var/www  (prázdne = domovský priečinok)": "/var/www  (vide = dossier personnel)",
        "0 = bez limitu. Dá sa zmeniť aj počas prenosu z ikony v menu lište.": "0 = illimité. Modifiable aussi pendant un transfert depuis l’icône de la barre des menus.",
        "7-Zip nie je nainštalovaný.": "7-Zip n’est pas installé.",
        "AI agent pracuje priamo so súbormi v priečinku: vie ich čítať, upravovať, premenovať či triediť – na všetko sa najprv opýta. Spustí sa v Termináli cez pravý klik → AI → Otvoriť AI agenta v tomto priečinku (alebo Nástroje → Otvoriť AI agenta v tomto priečinku). Inštaluje sa raz podľa návodu na odkaze; Claude Code vyžaduje predplatné Claude alebo účet API.": "Un agent IA travaille directement avec les fichiers du dossier : il peut les lire, les modifier, les renommer ou les trier – et demande avant toute action. Il démarre dans le Terminal via clic droit → IA → Ouvrir l’agent IA dans ce dossier (ou Outils → Ouvrir l’agent IA dans ce dossier). Installez-le une fois en suivant le lien ; Claude Code nécessite un abonnement Claude ou un compte API.",
        "AI agent sa spúšťa v priečinku na tomto počítači": "L’agent IA s’exécute dans un dossier de cet ordinateur",
        "AI agent v Termináli": "Agent IA dans le Terminal",
        "AI funguje so súbormi na tomto počítači": "L’IA travaille avec les fichiers de cet ordinateur",
        "AI odmietla na túto otázku odpovedať.": "L’IA a refusé de répondre à cette demande.",
        "AI prečíta textové súbory (do 200 kB), obrázky (zmenšené) a PDF a navrhne názvy. Priečinky, odkazy a iné súbory sa neodošlú. Nič sa nepremenuje, kým to nepotvrdíte.": "L’IA lit les fichiers texte (jusqu’à 200 Ko), les images (réduites) et les PDF et propose des noms. Les dossiers, liens et autres fichiers ne sont pas envoyés. Rien n’est renommé avant votre confirmation.",
        "AI s kľúčom": "IA avec clé",
        "AI s vlastným kľúčom": "IA avec votre propre clé",
        "AI v prehliadači": "IA dans le navigateur",
        "AI vrátila prázdnu odpoveď.": "L’IA a renvoyé une réponse vide.",
        "AI číta len súbory na tomto počítači.": "L’IA ne lit que les fichiers de cet ordinateur.",
        "AI číta súbory %@–%@ z %@…": "L’IA lit les fichiers %@–%@ sur %@…",
        "AI:": "IA :",
        "Adresa servera musí začínať https:// (http:// len pre tento počítač alebo miestnu sieť).": "L’adresse du serveur doit commencer par https:// (http:// seulement pour cet ordinateur ou le réseau local).",
        "Adresa „%@“ sa nenašla.": "L’adresse « %@ » est introuvable.",
        "Adresa:": "Adresse :",
        "Agent:": "Agent :",
        "Aj všetko v označených priečinkoch": "Aussi tout le contenu des dossiers sélectionnés",
        "Ak sa súbor dostane do cudzích rúk, také heslo sa dá uhádnuť skúšaním. Bezpečnejšie je aspoň 12 znakov s malými aj veľkými písmenami, číslicami a inými znakmi, alebo niekoľko náhodných slov za sebou.": "Si le fichier tombe entre de mauvaises mains, un tel mot de passe peut être deviné par essais successifs. Plus sûr : au moins 12 caractères avec minuscules, majuscules, chiffres et autres caractères, ou plusieurs mots aléatoires à la suite.",
        "Ako na to: označte súbory → pravý klik → AI → Spýtať sa AI… Vyberte hotovú otázku (zhrnutie, preklad, kontrola chýb, popis obrázka …) alebo napíšte vlastnú. Prihlásiť sa treba v prehliadači, ako pri bežnom používaní služby.": "Comment : sélectionnez des fichiers → clic droit → IA → Demander à l’IA… Choisissez une question toute prête (résumé, traduction, relecture, description d’une image…) ou rédigez la vôtre. Connectez-vous au service dans votre navigateur comme d’habitude.",
        "Aktualizácie sa nepodarilo skontrolovať": "Impossible de rechercher les mises à jour",
        "Algoritmus:": "Algorithme :",
        "Appka Claude": "App Claude",
        "Appka Claude sa nenašla.": "L’app Claude est introuvable.",
        "Appka funguje aj bez označených nástrojov, len niektoré funkcie budú obmedzené. Príkazy spustite v Termináli a potom dajte Skontrolovať znova.": "L’app fonctionne aussi sans les outils indiqués, seules certaines fonctions seront limitées. Exécutez les commandes dans le Terminal, puis choisissez Vérifier à nouveau.",
        "Archív": "Archive",
        "Archív %@ sa nepodarilo vytvoriť.": "Impossible de créer l’archive %@.",
        "Archív je len na čítanie": "Les archives sont en lecture seule",
        "Archív je len na čítanie – položky skopírujete von cez F5": "Les archives sont en lecture seule – copiez-en les éléments avec F5",
        "Archív je len na čítanie – vložiť sa doň nedá": "Les archives sont en lecture seule – impossible d’y coller",
        "Archív sa nedá prečítať.": "Impossible de lire l’archive.",
        "Archívny režim (-a)": "Mode archive (-a)",
        "Aspoň jeden súbor z každej skupiny musí ostať. Odznačte ho a skúste znova.": "Au moins un fichier de chaque groupe doit rester. Retirez-lui la marque et réessayez.",
        "Atribúty sa menia na tomto počítači": "Les attributs se modifient sur cet ordinateur",
        "Bez farby": "Aucune couleur",
        "Bez limitu": "Aucune limite",
        "Bez tejto voľby sa súbory porovnávajú podľa veľkosti a času zmeny.": "Sans cette option, les fichiers sont comparés par taille et date de modification.",
        "Bez zmeny": "Inchangé",
        "Bežná kvalita, rozdiel pri pozeraní takmer nevidno.": "Qualité normale ; la différence est à peine visible.",
        "Bežný vzhľad macOS": "Apparence macOS standard",
        "Cez SSH sa dá kopírovať len medzi týmto počítačom a serverom.": "Via SSH, vous ne pouvez copier qu’entre cet ordinateur et un serveur.",
        "Cez SSH sa dá naraz kopírovať len z jedného servera.": "Via SSH, vous ne pouvez copier que depuis un seul serveur à la fois.",
        "Chýba priečinok": "Dossier manquant",
        "Ciele posledných prenosov v ponuke s obľúbenými nad panelom. Nezobrazovať: appka si ich ani nepamätá.": "Destinations des transferts récents dans le menu des favoris au-dessus du panneau. Ne pas afficher : l’app ne les mémorise pas du tout.",
        "Cieľ je vnútri zdroja": "La destination se trouve dans la source",
        "Cieľ: %@\n\n": "Destination : %@\n\n",
        "Cieľový priečinok leží v jednej z označených položiek.": "Le dossier de destination se trouve dans l’un des éléments sélectionnés.",
        "Cieľový priečinok leží v jednej z prenášaných položiek.": "Le dossier de destination se trouve dans l’un des éléments transférés.",
        "Claude otvárať v appke Claude (ak je nainštalovaná)": "Ouvrir Claude dans l’app Claude (si installée)",
        "Cloudové úložiská": "Stockage cloud",
        "Disk sa nepodarilo vysunúť": "Impossible d’éjecter le volume",
        "Disk sa nepodarilo vysunúť: %@": "Impossible d’éjecter le volume : %@",
        "Disky": "Disques",
        "Do archívu sa nedá kopírovať a položky sa z neho nedajú presunúť – dajú sa len skopírovať von.": "Impossible de copier dans une archive ou d’en déplacer des éléments – ils peuvent seulement en être copiés.",
        "Do koša sa nepodarilo presunúť: %@": "Impossible de placer dans la Corbeille : %@",
        "Do obľúbených sa dajú pridať len priečinky": "Seuls des dossiers peuvent être ajoutés aux favoris",
        "Do súboru pôjdu obľúbené priečinky a servery s názvami, farbami, ikonami, portmi a cestami ku kľúčom. Súbor sa zašifruje heslom, ktoré si teraz zvolíte – pri importe ho bude treba zadať.": "Le fichier contiendra vos dossiers et serveurs favoris avec leurs noms, couleurs, icônes, ports et chemins des fichiers de clé. Il est chiffré avec le mot de passe que vous choisissez maintenant – vous en aurez besoin pour l’importer.",
        "Do „%@“ sa zrkadlí %@. V rovnomenných priečinkoch v cieli sa ZMAŽE všetko, čo nie je v zdroji. Nedá sa to vrátiť.": "%2$@ sera mis en miroir dans « %1$@ ». Dans les dossiers du même nom à la destination, tout ce qui n’est pas dans la source sera SUPPRIMÉ. Cette action est irréversible.",
        "Dokumenty": "Documents",
        "Dokumentácia": "Documentation",
        "Domov": "Départ",
        "Doplniť nulu pred jednociferné číslo": "Compléter un nombre à un chiffre par un zéro",
        "Duplicity sa hľadajú na tomto počítači": "Les doublons sont recherchés sur cet ordinateur",
        "Dvojpanelový správca súborov nad rsyncom": "Gestionnaire de fichiers à deux panneaux basé sur rsync",
        "Dátum zmeny:": "Date de modification :",
        "Dôverovať tomuto serveru?": "Faire confiance à ce serveur ?",
        "Export je poškodený alebo ho vytvorila novšia verzia appky.": "L’export est endommagé ou a été créé par une version plus récente de l’app.",
        "Export sa nepodaril": "L’exportation a échoué",
        "Exportovať": "Exporter",
        "Exportovať obľúbené": "Exporter les favoris",
        "Exportovať…": "Exporter…",
        "FOTKA.JPG → fotka.jpg": "PHOTO.JPG → photo.jpg",
        "Farba:": "Couleur :",
        "Fialová": "Violet",
        "Filtrovať": "Filtre",
        "Filtrovať názvy": "Filtrer les noms",
        "Filtrovať názvy v tomto priečinku": "Filtrer les noms dans ce dossier",
        "Filtrovať názvy v tomto priečinku (⌘F)": "Filtrer les noms dans ce dossier (⌘F)",
        "Finder pripája disk – po pripojení ho nájdete v ponuke Disky.": "Le Finder monte le volume – une fois connecté, vous le trouverez sous Volumes.",
        "Formát:": "Format :",
        "GitHub neodpovedal. Skúste to neskôr alebo si pozrite stránku vydaní.": "GitHub n’a pas répondu. Réessayez plus tard ou consultez la page des versions.",
        "Heslo alebo kód musí mať aspoň %@ znakov.": "Le mot de passe ou le code doit comporter au moins %@ caractères.",
        "Heslo je príliš krátke": "Le mot de passe est trop court",
        "Heslo je slabé": "Le mot de passe est faible",
        "Heslo k serveru uložené v Kľúčenke appka použije až po potvrdení odtlačkom alebo heslom k Macu – pri každom novom spojení so serverom. Chráni pred tým, kto si sadne k odomknutému Macu.": "Un mot de passe de serveur enregistré dans le trousseau n’est utilisé qu’après confirmation par empreinte digitale ou mot de passe du Mac – à chaque nouvelle connexion au serveur. Protège contre quelqu’un qui s’installe devant votre Mac déverrouillé.",
        "Heslo k súboru": "Mot de passe du fichier",
        "Heslo ku kľúču": "Phrase secrète de la clé",
        "Heslo pre %@": "Mot de passe pour %@",
        "Heslá sa nezhodujú": "Les mots de passe ne correspondent pas",
        "Heslá uložené do Kľúčenky: %@": "Mots de passe enregistrés dans le trousseau : %@",
        "Homebrew nie je nainštalovaný. Spúšťam oficiálny inštalátor z https://brew.sh": "Homebrew n’est pas installé. Lancement du programme d’installation officiel depuis https://brew.sh",
        "Homebrew sa nepodarilo nájsť.": "Homebrew est introuvable.",
        "Hotovo": "Terminé",
        "Hotovo. Na porovnanie vložte očakávaný súčet.": "Terminé. Collez la somme de contrôle attendue pour comparer.",
        "Hotovo. Vráťte sa do Rsync Commandera – nový rsync si nájde sám.": "Terminé. Revenez à Rsync Commander – il trouvera le nouveau rsync tout seul.",
        "Hotová otázka…": "Question toute prête…",
        "Hromadne premenovať…": "Renommer par lot…",
        "Hromadné premenovanie (%@)": "Renommer par lot (%@)",
        "Hľadať duplicity": "Rechercher les doublons",
        "Hľadať duplicity…": "Rechercher les doublons…",
        "Hľadať na VirusTotal": "Rechercher sur VirusTotal",
        "Hľadať súbory": "Rechercher des fichiers",
        "Hľadať súbory…": "Rechercher des fichiers…",
        "Hľadať:": "Rechercher :",
        "Hľadám v obsahu súborov…": "Recherche dans le contenu des fichiers…",
        "Hľadám…": "Recherche…",
        "IMG_4821.jpg → Dovolenka 01.jpg": "IMG_4821.jpg → Vacances 01.jpg",
        "IMG_4821.jpg → Foto 4821.jpg": "IMG_4821.jpg → Photo 4821.jpg",
        "Ikona:": "Icône :",
        "Import je hotový": "Importation terminée",
        "Import z FileZilly dokončený": "Importation depuis FileZilla terminée",
        "Importovať": "Importer",
        "Importovať aj uložené heslá do Kľúčenky macOS": "Importer aussi les mots de passe enregistrés dans le trousseau macOS",
        "Importovať miesta z FileZilly?": "Importer les sites depuis FileZilla ?",
        "Importovať obľúbené?": "Importer les favoris ?",
        "Importovať z FileZilly…": "Importer depuis FileZilla…",
        "Importovať…": "Importer…",
        "Iná aplikácia…": "Autre application…",
        "Inštalácia Homebrew zlyhala alebo bola prerušená.": "L’installation de Homebrew a échoué ou a été interrompue.",
        "Inštalácia rsyncu zlyhala. Návod: https://github.com/Lacike007/rsync-commander": "L’installation de rsync a échoué. Guide : https://github.com/Lacike007/rsync-commander",
        "Jantárový terminál": "Terminal ambre",
        "Je dostupná verzia %@": "La version %@ est disponible",
        "Jeden súbor je začiatkom druhého, druhý je dlhší.": "Un fichier est le début de l’autre ; l’autre est plus long.",
        "Kde získať kľúč": "Où obtenir une clé",
        "Kliknite na ikonu v palete alebo napíšte vlastný znak (⌃⌘medzerník otvorí všetky emoji). Prázdne pole = pôvodná ikona.": "Cliquez sur une icône de la palette ou saisissez votre propre caractère (⌃⌘Espace ouvre tous les emoji). Vide = icône par défaut.",
        "Kliknutím otočíte smer prenosu": "Cliquez pour inverser le sens du transfert",
        "Kompresia (-z)": "Compression (-z)",
        "Kontrolné súčty": "Sommes de contrôle",
        "Kontrolné súčty všetkých súborov sedia.\n\n%@": "Les sommes de contrôle de tous les fichiers concordent.\n\n%@",
        "Kontrolné súčty…": "Sommes de contrôle…",
        "Kontrolný súčet": "Somme de contrôle",
        "Kontrolujem, čo už v cieli je…": "Vérification de ce qui se trouve déjà dans la destination…",
        "Konvertovať": "Convertir",
        "Konvertovať obrázky (%@)": "Convertir les images (%@)",
        "Konvertovať obrázky (%@)…": "Convertir les images (%@)…",
        "Konvertovať obrázok": "Convertir l’image",
        "Konvertovať obrázok…": "Convertir l’image…",
        "Kopírovať": "Copier",
        "Kopírovať cez SSH": "Copier via SSH",
        "Krátky číselný kód sa dá uhádnuť skúšaním. Ak súbor pôjde cez internet alebo budú v ňom heslá k serverom, použite dlhšie heslo.": "Un code numérique court peut être deviné par essais successifs. Si le fichier transite par Internet ou contient des mots de passe de serveur, utilisez un mot de passe plus long.",
        "Ktoré súbory porovnať?": "Quels fichiers comparer ?",
        "Kurzor:": "Curseur :",
        "Kvalita:": "Qualité :",
        "Kľúč je vo formáte PuTTY (.ppk)": "La clé est au format PuTTY (.ppk)",
        "Kľúč nebol prijatý (%@). Skontrolujte ho v Nastaveniach → AI s kľúčom.": "La clé n’a pas été acceptée (%@). Vérifiez-la dans Réglages → IA avec clé.",
        "Kľúč netreba (len ak ho server vyžaduje).": "Pas de clé nécessaire (sauf si le serveur l’exige).",
        "Kľúč sa nepodarilo uložiť do Kľúčenky.": "Impossible d’enregistrer la clé dans le Trousseau.",
        "Kľúč servera sa nezhoduje s tým, ktorý si ssh zapamätalo. Ak ste server nepreinštalovali ani nemenili, môže ísť o podvrhnutý server – nepripájajte sa, kým to neoveríte.": "La clé du serveur ne correspond pas à celle mémorisée par ssh. Si vous n’avez ni réinstallé ni changé le serveur, il peut s’agir d’un imposteur – ne vous connectez pas avant d’avoir vérifié.",
        "Kľúč zatiaľ nie je uložený.": "Aucune clé enregistrée pour l’instant.",
        "Kľúč:": "Clé :",
        "Kľúčový súbor sa nenašiel": "Fichier de clé introuvable",
        "Kľúčový súbor:": "Fichier de clé :",
        "Len na čítanie:": "Lecture seule :",
        "Licencia MIT": "Licence MIT",
        "Limit": "Limite",
        "Limit rýchlosti": "Limite de vitesse",
        "Maska názvu:": "Masque de nom :",
        "Mazanie zdroja": "Suppression de la source",
        "Mažem %@…": "Suppression de %@…",
        "Medzerník označí alebo odznačí vybrané riadky. Klik na šípku otočí smer. Nič sa nemaže.": "Espace coche ou décoche les lignes sélectionnées. Cliquez sur une flèche pour inverser le sens. Rien n’est supprimé.",
        "Medzi dvoma servermi sa porovnávať nedá": "Impossible de comparer entre deux serveurs",
        "Medzi dvoma servermi sa prenášať nedá": "Impossible de transférer entre deux serveurs",
        "Mení sa len položka v obľúbených, nie priečinok na disku.": "Seul l’élément des favoris change, pas le dossier sur le disque.",
        "Menší súbor, môže byť vidieť straty.": "Fichier plus petit ; la perte peut être visible.",
        "Miesta typu SFTP sa pridajú do obľúbených aj s portom, používateľom, kľúčovým súborom a priečinkom. Miesta typu FTP rsync nepodporuje, tie sa preskočia. Vo FileZille sa nič nezmení.": "Les sites SFTP sont ajoutés aux favoris avec leur port, utilisateur, fichier de clé et dossier. rsync ne prend pas en charge les sites FTP, ils sont donc ignorés. Rien n’est modifié dans FileZilla.",
        "Model alebo adresa sa nenašli (404). Skontrolujte model v Nastaveniach.": "Modèle ou adresse introuvable (404). Vérifiez le modèle dans les Réglages.",
        "Model:": "Modèle :",
        "Modelov: %@. Vyberte jeden zo zoznamu.": "Modèles : %@. Choisissez-en un dans la liste.",
        "Modrá": "Bleu",
        "Moj.novy_subor.txt → Moj novy subor.txt": "Mon.nouveau_fichier.txt → Mon nouveau fichier.txt",
        "Máte najnovšiu verziu": "Vous avez la dernière version",
        "Máte verziu %@. Appka nič nesťahuje sama – otvorí stránku vydania v prehliadači, kde nájdete zip aj jeho kontrolný súčet.": "Vous avez la version %@. L’app ne télécharge rien d’elle-même – elle ouvre la page de la version dans votre navigateur, où vous trouverez le zip et sa somme de contrôle.",
        "Môj príklad: dátum na začiatok": "Mon exemple : la date d’abord",
        "Na nahranie firmvéru alebo konfigurácie do switcha, routera, telefónu a pod. a na stiahnutie súboru z neho. TFTP nemá heslo ani šifrovanie – používajte ho len v miestnej sieti.": "Pour envoyer un firmware ou une configuration vers un commutateur, un routeur, un téléphone, etc., et en télécharger un fichier. TFTP n’a ni mot de passe ni chiffrement – utilisez-le uniquement sur votre réseau local.",
        "Na premenovanie označte v aktívnom paneli práve jednu položku.": "Pour renommer, sélectionnez exactement un élément dans le panneau actif.",
        "Na prevod dokumentov do PDF treba LibreOffice. Stiahnete ho zo stránky libreoffice.org alebo nainštalujete príkazom:\n\nbrew install --cask libreoffice": "La conversion de documents en PDF nécessite LibreOffice. Téléchargez-le depuis libreoffice.org ou installez-le avec :\n\nbrew install --cask libreoffice",
        "Na serveri ho spustíte sami v Termináli (Nástroje → Otvoriť Terminál v tomto priečinku), ak je tam nainštalovaný.": "Sur un serveur, lancez-le vous-même dans le Terminal (Outils → Ouvrir le Terminal dans ce dossier) s’il y est installé.",
        "Na serveri je to odkaz alebo zvláštny súbor, nie obyčajný súbor.": "Sur le serveur, c’est un lien ou un fichier spécial, pas un fichier ordinaire.",
        "Na serveri nie je nainštalovaný rsync. Priečinky sa dajú prehliadať aj bez neho, ale na kopírovanie ho treba nainštalovať aj na server (napr. sudo apt install rsync).": "rsync n’est pas installé sur le serveur. Les dossiers peuvent être parcourus sans lui, mais la copie nécessite aussi rsync sur le serveur (par ex. sudo apt install rsync).",
        "Na serveri sa počítajú len súbory": "Sur un serveur, seuls les fichiers sont vérifiés",
        "Na serveri „%@“ nie je rsync": "rsync n’est pas installé sur « %@ »",
        "Na tomto serveri sa súčty počítať nedajú": "Impossible de calculer les sommes de contrôle sur ce serveur",
        "Nabudúce sa nepýtať": "Ne plus demander",
        "Nahradiť:": "Remplacer :",
        "Nahrávam %@ na server…": "Envoi de %@ vers le serveur…",
        "Nainštalovať": "Installer",
        "Nainštalovať novší rsync…": "Installer un rsync plus récent…",
        "Najprv skúška nanečisto": "Simulation d’abord",
        "Najprv vyberte model.": "Choisissez d’abord un modèle.",
        "Najviac %@ px na dlhšej strane": "Au plus %@ px sur le côté le plus long",
        "Nanečisto: nič sa neprenieslo.\n": "Simulation : rien n’a été transféré.\n",
        "Naposledy použité ciele": "Destinations récentes",
        "Naposledy použité ciele:": "Destinations récentes :",
        "Napríklad firemný ChatGPT alebo iná služba na vlastnej adrese (len https). {prompt} sa nahradí otázkou; bez neho sa otázka dá do schránky.": "Par exemple un ChatGPT d’entreprise ou un autre service à sa propre adresse (https uniquement). {prompt} est remplacé par la question ; sans lui, la question est copiée dans le presse-papiers.",
        "Napíšte to isté heslo do oboch polí.": "Saisissez le même mot de passe dans les deux champs.",
        "Napíšte, čo hľadáte, a stlačte Enter.": "Saisissez ce que vous cherchez et appuyez sur Entrée.",
        "Naraz sa dajú prenášať položky z jedného archívu.": "Les éléments ne peuvent être transférés que depuis une archive à la fois.",
        "Naraz sa dajú prenášať položky z tohto Macu alebo z jedného servera.": "Vous pouvez transférer des éléments depuis ce Mac ou depuis un seul serveur à la fois.",
        "Naraz sa dá otvoriť najviac 10 súborov.": "10 fichiers au maximum peuvent être ouverts à la fois.",
        "Nasledujúci priečinok": "Dossier suivant",
        "Nastavenia": "Réglages",
        "Nastavenia AI…": "Réglages IA…",
        "Nastavenia…": "Réglages…",
        "Nastavenie sa nepodarilo zmeniť": "Impossible de modifier le réglage",
        "Nastaviť na:": "Définir à :",
        "Naviazať na čiastočné súbory (--partial)": "Reprendre les fichiers partiels (--partial)",
        "Navrhni výstižnejšie názvy týchto súborov.": "Propose des noms plus adaptés pour ces fichiers.",
        "Navrhnúť názvy cez AI": "Proposer des noms avec l’IA",
        "Navrhnúť názvy cez AI…": "Proposer des noms avec l’IA…",
        "Načíta súbor so súčtami (SHA256SUMS, súbor.iso.sha256 …) a overí súbory v ňom uvedené": "Lit un fichier de sommes de contrôle (SHA256SUMS, fichier.iso.sha256…) et vérifie les fichiers qui y sont listés",
        "Načítavam…": "Chargement…",
        "Načítať zoznam": "Charger la liste",
        "Našiel sa len rsync vstavaný v macOS (%@). Appka s ním funguje, ale nevie ukázať celkové percentá ani zostávajúci čas – priebeh je len orientačný.": "Seul le rsync intégré à macOS a été trouvé (%@). L’app fonctionne avec, mais ne peut pas afficher le pourcentage global ni le temps restant – la progression n’est qu’approximative.",
        "Neboli vybrané žiadne súbory.": "Aucun fichier n’a été sélectionné.",
        "Nechať bežať": "Continuer",
        "Nechať z názvu len číslo": "Ne garder que le numéro du nom",
        "Nedá sa otvoriť: %@": "Impossible d’ouvrir : %@",
        "Nemeniť": "Ne pas modifier",
        "Neodošle sa: %@%@": "Non envoyés : %@%@",
        "Neplatná adresa": "Adresse non valide",
        "Neplatná adresa servera": "Adresse de serveur non valide",
        "Neplatný názov": "Nom non valide",
        "Neplatný port": "Port non valide",
        "Neplatný server alebo používateľ": "Serveur ou utilisateur non valide",
        "Nepodarilo sa pripojiť k serveru %@": "Impossible de se connecter au serveur %@",
        "Nepodarilo sa.": "Échec.",
        "Neproporcionálne písmo (ako v DOS-e)": "Police à chasse fixe (comme sous DOS)",
        "Neskôr": "Plus tard",
        "Nesprávne heslo": "Mot de passe incorrect",
        "Nezobrazovať": "Ne pas afficher",
        "Nie je nainštalovaný.": "Non installé.",
        "Nie je nič označené": "Rien n’est sélectionné",
        "Nie je tu žiadny priečinok na spočítanie": "Il n’y a ici aucun dossier à calculer",
        "Nie je čo spojiť.": "Rien à combiner.",
        "Nie je čo zbaliť.": "Rien à compresser.",
        "Nie sú označené žiadne súbory": "Aucun fichier sélectionné",
        "Niektoré položky sa nepodarilo zmazať": "Certains éléments n’ont pas pu être supprimés",
        "Niektorý z nových názvov už v priečinku existuje.": "L’un des nouveaux noms existe déjà dans le dossier.",
        "Nič nekopíruje. Porovná zdroj s cieľom podľa kontrolných súčtov a vypíše rozdiely.": "Ne copie rien. Compare la source à la destination par somme de contrôle et liste les différences.",
        "Nič sa nenašlo.": "Aucun résultat.",
        "Nič sa nezmení, iba sa vypíše, čo by sa stalo.": "Rien n’est modifié ; liste seulement ce qui se passerait.",
        "Norton / Volkov Commander": "Norton / Volkov Commander",
        "Nová karta": "Nouvel onglet",
        "Nové súbory vzniknú vedľa originálov, originály ostanú.": "Les nouveaux fichiers sont créés à côté des originaux ; les originaux sont conservés.",
        "Nový názov": "Nouveau nom",
        "Nový prenos počká, kým dobehne ten, čo práve beží. Čakajúci sa dá spustiť hneď z okna Prenosy.": "Un nouveau transfert attend la fin de celui en cours. Un transfert en attente peut être lancé immédiatement depuis la fenêtre Transferts.",
        "Nový priečinok": "Nouveau dossier",
        "Nový priečinok  F7": "Nouveau dossier  F7",
        "Náhľad": "Aperçu",
        "Náhľad priebehu – Ctrl+C alebo zatvorenie okna prenos NEPRERUŠÍ (prenos zrušíte z ikony v menu lište).": "Aperçu de la progression – Ctrl+C ou la fermeture de cette fenêtre n’arrête PAS le transfert (annulez-le depuis l’icône de la barre des menus).",
        "Nájde počítače v miestnej sieti, ktoré ohlasujú SSH alebo zdieľanie súborov (Bonjour / mDNS)": "Trouve les ordinateurs du réseau local qui annoncent SSH ou le partage de fichiers (Bonjour / mDNS)",
        "Nájdené: %@": "Trouvé : %@",
        "Nájdených rozdielov: %@": "Différences trouvées : %@",
        "Nástroje": "Outils",
        "Návod (otvorí sa v prehliadači)": "Guide pratique (s’ouvre dans le navigateur)",
        "Návod na inštaláciu": "Guide d’installation",
        "Návod…": "Guide pratique…",
        "Názov": "Nom",
        "Názov [C]": "Nom [C]",
        "Názov je už použitý": "Ce nom est déjà utilisé",
        "Názov nesmie obsahovať lomku.": "Le nom ne peut pas contenir de barre oblique.",
        "Názov servera sa nedá nájsť – skontrolujte, či je napísaný správne.": "Le nom du serveur est introuvable – vérifiez son orthographe.",
        "Názov v obľúbených (nepovinné)": "Nom dans les favoris (facultatif)",
        "Názov v zariadení:": "Nom sur l’appareil :",
        "Názov:": "Nom :",
        "Názvy s problémom: %@ – upravte pravidlá.": "Noms posant problème : %@ – ajustez les règles.",
        "O aplikácii Rsync Commander": "À propos de Rsync Commander",
        "O úroveň vyššie": "Dossier parent",
        "O úroveň vyššie (⌫)": "Dossier parent (⌫)",
        "Oba panely ukazujú ten istý priečinok": "Les deux panneaux affichent le même dossier",
        "Obnoviť": "Actualiser",
        "Obnoviť oba panely (⌘R)": "Actualiser les deux panneaux (⌘R)",
        "Obnoviť predvolené": "Rétablir les valeurs par défaut",
        "Obnoviť predvolené obľúbené?": "Rétablir les favoris par défaut ?",
        "Obnoviť predvolené…": "Rétablir les valeurs par défaut…",
        "Obsah označených súborov sa odošle do %@; AI navrhne názvy a vy ich v tabuľke skontrolujete.": "Le contenu des fichiers sélectionnés est envoyé à %@ ; l’IA propose des noms que vous vérifiez dans le tableau.",
        "Obsah priečinka %@": "Contenu de %@",
        "Obľúbené": "Favoris",
        "Obľúbené priečinky a disky": "Dossiers et volumes favoris",
        "Obľúbené sú exportované": "Favoris exportés",
        "Odoberie položku z obľúbených": "Retire l’élément des favoris",
        "Odobrané z obľúbených: %@": "Retiré des favoris : %@",
        "Odobrať": "Retirer",
        "Odobrať z obľúbených": "Retirer des favoris",
        "Odobrať z obľúbených (%@)": "Retirer des favoris (%@)",
        "Odobrať „%@“ z obľúbených": "Retirer « %@ » des favoris",
        "Odosielam…": "Envoi…",
        "Odoslané:": "Envoyé :",
        "Odoslať": "Envoyer",
        "Odoslať na server": "Envoyer au serveur",
        "Odoslať súbor do zariadenia": "Envoyer un fichier à l’appareil",
        "Odošle sa len otázka do %@.": "Seule la question est envoyée à %@.",
        "Odošle sa len text chyby do %@.": "Seul le texte de l’erreur est envoyé à %@.",
        "Odošle sa otázka a %@ súb. (%@) do %@.": "La question et %@ fichier(s) (%@) sont envoyés à %@.",
        "Odošle sa: %@": "Sera envoyé : %@",
        "Odporúčame nainštalovať novší rsync": "Nous recommandons d’installer un rsync plus récent",
        "Odpoveď AI": "Réponse de l’IA",
        "Odpoveď priamo tu (API kľúč)…": "Réponse directement ici (clé API)…",
        "Odpoveď sa ukáže v novom okne.": "La réponse s’affiche dans une nouvelle fenêtre.",
        "Odpoveď servera sa nedá prečítať.": "La réponse du serveur est illisible.",
        "Odpoveď tu – %@ (API)": "Réponse ici – %@ (API)",
        "Odstrániť": "Supprimer",
        "Odstrániť alebo nahradiť časť názvu": "Supprimer ou remplacer une partie du nom",
        "Odstrániť zo zoznamu": "Retirer de la liste",
        "Okno": "Fenêtre",
        "Okno s panelmi": "Fenêtre Commander",
        "Okno so zoznamom prenosov": "Fenêtre avec la liste des transferts",
        "Ollama: nainštalujte ju, stiahnite model (napr. ollama pull gemma3) a kliknite Načítať zoznam. Obrázky čítajú len modely, ktoré vedia pozerať (vision).": "Ollama : installez-la, téléchargez un modèle (p. ex. ollama pull gemma3) et cliquez sur Charger la liste. Seuls les modèles de vision lisent les images.",
        "Oranžová": "Orange",
        "Otočiť doprava": "Faire pivoter à droite",
        "Otočiť doľava": "Faire pivoter à gauche",
        "Otvoriť": "Ouvrir",
        "Otvoriť %@": "Ouvrir %@",
        "Otvoriť AI agenta v tomto priečinku": "Ouvrir l’agent IA dans ce dossier",
        "Otvoriť Terminál v tomto priečinku": "Ouvrir le Terminal dans ce dossier",
        "Otvoriť log": "Ouvrir le journal",
        "Otvoriť okno s panelmi…": "Ouvrir la fenêtre Commander…",
        "Otvoriť pomocou": "Ouvrir avec",
        "Otvoriť priečinok s logmi": "Ouvrir le dossier des journaux",
        "Otvoriť stránku vydania": "Ouvrir la page de la version",
        "Otvoriť stránku vydaní": "Ouvrir la page des versions",
        "Otvoriť v appke Claude": "Ouvrir dans l’app Claude",
        "Otvoriť v druhom paneli rovnaký priečinok ako v aktívnom": "Ouvrir le dossier du panneau actif dans l’autre panneau",
        "Otvoriť v…": "Ouvrir dans…",
        "Otvorte v paneli priečinok na disku alebo na serveri.": "Ouvrez dans le panneau un dossier sur un disque ou un serveur.",
        "Otvorte v paneli priečinok na disku.": "Ouvrir un dossier de votre disque dans le panneau.",
        "Otvorí označený súbor v textovom editore. Súbor zo servera sa stiahne a po uložení nahrá späť.": "Ouvre le fichier sélectionné dans un éditeur de texte. Un fichier sur un serveur est téléchargé puis renvoyé après chaque enregistrement.",
        "Otvorí sa %@ s vašou otázkou aj obsahom súborov. Pred odoslaním ju ešte uvidíte a môžete upraviť.": "%@ s’ouvre avec votre question et le contenu des fichiers. Vous le verrez et pourrez le modifier avant l’envoi.",
        "Otvorí sa %@ s vašou otázkou. Súbory budú v schránke – v okne AI ich vložte (⌘V) alebo ich tam pretiahnite z panela. Odošlete až vy.": "%@ s’ouvre avec votre question. Les fichiers seront dans le presse-papiers – collez-les dans la fenêtre de l’IA (⌘V) ou faites-les-y glisser depuis le panneau. C’est vous qui envoyez.",
        "Otvorí sa %@. Súbory budú v schránke – vložte ich (⌘V) alebo ich tam pretiahnite z panela.": "%@ s’ouvre. Les fichiers seront dans le presse-papiers – collez-les (⌘V) ou faites-les-y glisser depuis le panneau.",
        "Otvorí v prehliadači výsledok kontroly súboru podľa jeho súčtu. Súbor sa nikam neodosiela.": "Ouvre dans le navigateur le résultat d’analyse correspondant à la somme de contrôle du fichier. Le fichier lui-même n’est envoyé nulle part.",
        "Otázka aj obsah súborov budú v schránke – v okne AI ich vložte (⌘V).": "La question et le contenu des fichiers seront dans le presse-papiers – collez-les dans la fenêtre de l’IA (⌘V).",
        "Otázka bude v schránke – vložte ju (⌘V) a súbory tam pretiahnite z panela.": "La question sera dans le presse-papiers – collez-la (⌘V) et faites-y glisser les fichiers depuis le panneau.",
        "Otázka je na odkaz pridlhá.": "La question est trop longue pour un lien.",
        "Overenie je vypnuté – zdrojové súbory sa mažú hneď po prenesení.": "La vérification est désactivée – les fichiers source sont supprimés dès qu’ils sont transférés.",
        "Overiť": "Vérifier",
        "Overiť kontrolné súčty…": "Vérifier les sommes de contrôle…",
        "Overiť obsah": "Vérifier le contenu",
        "Overiť podľa súboru…": "Vérifier depuis un fichier…",
        "Overovanie": "Vérification",
        "Označené položky (%@) z %@": "Éléments sélectionnés (%@) de %@",
        "Označené položky už v cieľovom priečinku sú. V druhom paneli otvorte iný priečinok.": "Les éléments sélectionnés sont déjà dans le dossier de destination. Ouvrez un autre dossier dans l’autre panneau.",
        "Označených je viac položiek": "Plusieurs éléments sont sélectionnés",
        "Označiť všetko": "Tout cocher",
        "Označiť všetky okrem najstaršieho": "Marquer tout sauf le plus ancien",
        "Označte dva súbory v jednom paneli, alebo súbor v každom paneli (prípadne rovnomenný súbor v druhom paneli).": "Sélectionnez deux fichiers dans un panneau, ou un fichier dans chaque panneau (ou un fichier portant le même nom dans l’autre panneau).",
        "Označte položky v aktívnom paneli – prenesú sa do priečinka v druhom paneli.": "Sélectionnez des éléments dans le panneau actif – ils seront transférés vers le dossier de l’autre panneau.",
        "Označte súbory alebo priečinky, ktorým chcete zmeniť dátum či atribúty.": "Sélectionnez les fichiers ou dossiers dont vous voulez modifier la date ou les attributs.",
        "Označte súbory – priečinky na serveri sa neprechádzajú.": "Sélectionnez des fichiers – les dossiers sur un serveur ne sont pas analysés.",
        "Označte súbory, ktorým chcete spočítať kontrolný súčet, alebo súbor so súčtami (napr. SHA256SUMS).": "Sélectionnez les fichiers dont calculer la somme de contrôle, ou un fichier de sommes de contrôle (par ex. SHA256SUMS).",
        "Označte súbory, s ktorými má AI pracovať. Priečinky sa do AI vložiť nedajú – na prácu s celým priečinkom je AI agent (Nástroje → Otvoriť AI agenta v tomto priečinku).": "Sélectionnez les fichiers avec lesquels l’IA doit travailler. Les dossiers ne peuvent pas être transmis à une IA – pour un dossier entier, utilisez l’agent IA (Outils → Ouvrir l’agent IA dans ce dossier).",
        "Označte v aktívnom paneli položky, ktoré chcete premenovať.": "Sélectionnez dans le panneau actif les éléments à renommer.",
        "Označte v aktívnom paneli položky, ktoré chcete zmazať.": "Sélectionnez dans le panneau actif les éléments à supprimer.",
        "Označte v aktívnom paneli súbor, ktorý chcete upraviť.": "Sélectionnez dans le panneau actif le fichier à modifier.",
        "Označte v aktívnom paneli súbory alebo priečinky, ktoré chcete %@.": "Sélectionnez dans le panneau actif les fichiers ou dossiers à %@.",
        "Označte v archíve súbory alebo priečinky, ktoré chcete skopírovať.": "Sélectionnez les fichiers ou dossiers de l’archive à copier.",
        "Očakávaný súčet – vložte ho napr. zo stránky na stiahnutie": "Somme de contrôle attendue – collez-la par ex. depuis la page de téléchargement",
        "Očíslovať podľa poradia": "Numéro d’ordre",
        "PDF je väčšie ako 20 MB": "PDF de plus de 20 Mo",
        "PDF sa nepodarilo zapísať do „%@“.": "Impossible d’écrire le PDF dans « %@ ».",
        "PDF tento server nečíta": "ce serveur ne lit pas les PDF",
        "Panel": "Panneau",
        "Papier": "Papier",
        "Plocha": "Bureau",
        "Po prenose overiť": "Vérifier après le transfert",
        "Po prenose spustí druhý prechod s kontrolnými súčtami. Pri presune sa zdroj zmaže až po úspešnom overení.": "Effectue un second passage de somme de contrôle après le transfert. Lors d’un déplacement, la source n’est supprimée qu’après une vérification réussie.",
        "Podčiarkovníky a bodky na medzery": "Tirets bas et points en espaces",
        "Podľa EXIF (dátum fotenia)": "Selon EXIF (date de prise de vue)",
        "Podľa abecedy": "Alphabétique",
        "Podľa systému": "Valeur par défaut du système",
        "Pokračovať": "Reprendre",
        "Pokyny používateľa: %@": "Instructions de l’utilisateur : %@",
        "Položiek: %@, z toho s heslom k serveru: %@.\n%@": "Éléments : %@, dont avec mot de passe de serveur : %@.\n%@",
        "Položka sa v archíve nenašla. Obnovte panel (⌘R).": "L’élément est introuvable dans l’archive. Actualisez le panneau (⌘R).",
        "Položku sa nepodarilo rozbaliť.": "Impossible d’extraire l’élément.",
        "Položky musia byť z jedného archívu.": "Les éléments doivent provenir d’une seule archive.",
        "Položky sú z viacerých miest": "Les éléments proviennent de plusieurs emplacements",
        "Položky už v cieľovom priečinku sú.": "Les éléments sont déjà dans le dossier de destination.",
        "Pomocné nástroje": "Outils auxiliaires",
        "Pomocné nástroje…": "Outils auxiliaires…",
        "Pomocník": "Aide",
        "Popíš, čo je na obrázku.": "Décris ce que montre l’image.",
        "Porovnanie priečinkov": "Comparaison de dossiers",
        "Porovnanie zlyhalo: %@": "La comparaison a échoué : %@",
        "Porovnať aj obsah súborov (kontrolné súčty, pomalšie)": "Comparer aussi le contenu des fichiers (sommes de contrôle, plus lent)",
        "Porovnať priečinky…": "Comparer les dossiers…",
        "Porovnať s druhým panelom": "Comparer avec l’autre panneau",
        "Porovnať s:": "Comparer avec :",
        "Porovnať sa dajú súbory na tomto počítači": "Seuls les fichiers de cet ordinateur peuvent être comparés",
        "Porovnať súbory": "Comparer les fichiers",
        "Porovnať súbory…": "Comparer les fichiers…",
        "Porovnať tieto dva súbory": "Comparer ces deux fichiers",
        "Porovnať znova": "Comparer à nouveau",
        "Porovnať…": "Comparer…",
        "Porovná priečinky v oboch paneloch a ukáže rozdiely. Pri každom súbore sa dá zvoliť, či a ktorým smerom sa prenesie (⌘D).": "Compare les dossiers des deux panneaux et affiche les différences. Pour chaque fichier, vous choisissez s’il est transféré et dans quel sens (⌘D).",
        "Porovnávam obsah: %@ z %@": "Comparaison du contenu : %@ sur %@",
        "Porovnávam…": "Comparaison…",
        "Porovnávať kontrolným súčtom (--checksum)": "Comparer par somme de contrôle (--checksum)",
        "Porovnávať sa dá lokálny priečinok a priečinok na serveri cez SSH.": "Vous pouvez comparer un dossier local et un dossier sur un serveur via SSH.",
        "Port a kľúčový súbor patria k serveru a používateľovi – platia pre všetky obľúbené položky na ňom. Na serveri sa nič nemení.": "Le port et le fichier de clé appartiennent au serveur et à l’utilisateur – ils s’appliquent à tous les favoris de ce serveur. Rien n’est modifié sur le serveur.",
        "Port je číslo od 1 do 65535.": "Le port est un nombre de 1 à 65535.",
        "Port je číslo od 1 do 65535. Prázdne pole znamená 22.": "Le port est un nombre de 1 à 65535. Un champ vide signifie 22.",
        "Port:": "Port :",
        "Posunúť nižšie": "Descendre",
        "Posunúť vyššie": "Monter",
        "Použiť": "Appliquer",
        "Použiť aj tak": "Utiliser quand même",
        "Použiť pre všetky ostatné (%@)": "Appliquer à tous les autres (%@)",
        "Používateľ:": "Utilisateur :",
        "Pozadie:": "Arrière-plan :",
        "Pozastavené": "En pause",
        "Pozastaviť": "Pause",
        "Pozastaviť alebo pokračovať v prenose": "Suspendre ou reprendre le transfert",
        "Pozastaví alebo znova spustí bežiaci prenos (⌘P)": "Suspend ou reprend le transfert en cours (⌘P)",
        "Počítadlo od:": "Compteur à partir de :",
        "Počítam %@ z %@…": "Calcul de %@ sur %@…",
        "Počítam na serveri…": "Calcul sur le serveur…",
        "Počítam veľkosti…": "Calcul des tailles…",
        "Počítam…": "Calcul…",
        "Počítač (/)": "Ordinateur (/)",
        "Pracujem…": "Traitement…",
        "Prechádzam súbory: %@": "Analyse des fichiers : %@",
        "Pred kopírovaním a presunom appka zistí, ktoré súbory v cieli už sú a líšia sa, a spýta sa, čo s nimi. Pri veľkých priečinkoch na serveri to chvíľu trvá.": "Avant de copier ou de déplacer, l’app détermine quels fichiers existent déjà dans la destination et diffèrent, et demande quoi en faire. Avec de gros dossiers sur un serveur, cela prend un moment.",
        "Pred použitím uloženého hesla žiadať Touch ID alebo heslo k Macu": "Exiger Touch ID ou le mot de passe du Mac avant d’utiliser un mot de passe enregistré",
        "Pred prepísaním súborov v cieli sa opýtať": "Demander avant d’écraser des fichiers dans la destination",
        "Predošlá karta": "Onglet précédent",
        "Predošlý priečinok": "Dossier précédent",
        "Predvolená služba:": "Service par défaut :",
        "Prejsť na súbor": "Aller au fichier",
        "Prelož do slovenčiny.": "Traduis en français.",
        "Premenovanie sa nedokončilo": "Le renommage n’est pas terminé",
        "Premenovanie zlyhalo": "Le renommage a échoué",
        "Premenovať": "Renommer",
        "Premenovať  F2": "Renommer  F2",
        "Premenovať úlohu": "Renommer la tâche",
        "Premenovať „%@“": "Renommer « %@ »",
        "Premenovať…": "Renommer…",
        "Premenuje označenú položku v aktívnom paneli (F2 alebo ⇧F6)": "Renomme l’élément sélectionné dans le panneau actif (F2 ou ⇧F6)",
        "Premenúvam…": "Renommage…",
        "Prenos": "Transfert",
        "Prenos bol zrušený.": "Le transfert a été annulé.",
        "Prenos cez SSH sa nepodarilo spustiť: %@": "Le transfert via SSH n’a pas pu démarrer : %@",
        "Prenos cez SSH skončil s kódom %@%@": "Le transfert via SSH s’est terminé avec le code %@%@",
        "Prenos zlyhal": "Le transfert a échoué",
        "Prenos zrušený – nič sa nezmenilo.": "Transfert annulé – rien n’a été modifié.",
        "Prenosy": "Transferts",
        "Prenosy spúšťať po jednom (fronta)": "Exécuter les transferts un par un (file d’attente)",
        "Prenosy…": "Transferts…",
        "Prepísať": "Écraser",
        "Prepísať ho súborom zo zariadenia?": "Le remplacer par le fichier de l’appareil ?",
        "Preskočené (%@): ": "Ignorés (%@) : ",
        "Preskočené (neplatná adresa alebo cesta): %@": "Ignorés (adresse ou chemin non valide) : %@",
        "Preskočené súbory sa nedajú z prenosu vynechať – prenos sa nespustil.": "Les fichiers ignorés ne peuvent pas être exclus du transfert – le transfert n’a pas démarré.",
        "Preskočiť": "Ignorer",
        "Preskočiť túto verziu": "Ignorer cette version",
        "Presunuté do Koša: %@": "Placé dans la Corbeille : %@",
        "Presunúť": "Déplacer",
        "Presunúť %@?": "Déplacer %@ ?",
        "Presunúť cez SSH": "Déplacer via SSH",
        "Presunúť do Koša": "Placer dans la Corbeille",
        "Presunúť do koša": "Placer dans la Corbeille",
        "Presunúť do koša…": "Placer dans la Corbeille…",
        "Presunúť označené do koša…": "Placer les éléments marqués dans la Corbeille…",
        "Presunúť sem": "Déplacer ici",
        "Presunúť „%@“ do koša?": "Placer « %@ » dans la Corbeille ?",
        "Pri formáte %@ sa kvalita nenastavuje (ukladá sa bez strát).": "%@ n’a pas de réglage de qualité (il est enregistré sans perte).",
        "Pri štarte, najviac raz za deň, sa appka spýta GitHubu na číslo posledného vydania. Neposiela pri tom nič o vás ani o vašich súboroch (GitHub vidí len vašu IP adresu, ako pri návšteve stránky) a nič sama nesťahuje. Je to jej jediné spojenie mimo vašich serverov.": "Au lancement, au plus une fois par jour, l’app demande à GitHub le numéro de la dernière version. Elle n’envoie rien sur vous ni sur vos fichiers (GitHub ne voit que votre adresse IP, comme pour toute visite de page) et ne télécharge rien d’elle-même. C’est la seule connexion de l’app à autre chose que vos serveurs.",
        "Pribaliť aj heslá k serverom uložené v Kľúčenke (%@)": "Inclure les mots de passe de serveur enregistrés dans le trousseau (%@)",
        "Pridané do obľúbených (%@): ": "Ajouté aux favoris (%@) : ",
        "Pridané do obľúbených: %@": "Ajouté aux favoris : %@",
        "Pridané: %@": "Ajoutés : %@",
        "Pridať do obľúbených": "Ajouter aux favoris",
        "Pridať do obľúbených (%@)": "Ajouter aux favoris (%@)",
        "Pridať do obľúbených (len SSH)": "Ajouter aux favoris (SSH uniquement)",
        "Pridať text pred názov": "Ajouter du texte avant le nom",
        "Pridať text za názov": "Ajouter du texte après le nom",
        "Pridať „%@“ do obľúbených": "Ajouter « %@ » aux favoris",
        "Pridá obľúbené zo súboru, ktorý vznikol cez Exportovať… (vypýta si heslo)": "Ajoute des favoris depuis un fichier créé avec Exporter… (demande son mot de passe)",
        "Priebeh v Termináli": "Progression dans le Terminal",
        "Priečinky": "Dossiers",
        "Priečinky sa zhodujú – nie je čo prenášať.": "Les dossiers concordent – rien à transférer.",
        "Priečinky:": "Dossiers :",
        "Priečinok a súbor s rovnakým názvom: %@": "Un dossier et un fichier portent le même nom : %@",
        "Priečinok je prázdny alebo sa nedá prečítať.": "Le dossier est vide ou illisible.",
        "Priečinok na serveri %@ sa nedá načítať": "Impossible de charger le dossier sur le serveur %@",
        "Priečinok nie je prázdny, ostáva v zdroji: %@\n": "Dossier non vide, laissé dans la source : %@\n",
        "Priečinok sa nedá načítať: %@": "Impossible de lire le dossier : %@",
        "Priečinok sa nenašiel": "Dossier introuvable",
        "Priečinok sa nepodarilo vytvoriť": "Impossible de créer le dossier",
        "Priečinok „%@“ sa stane presnou kópiou priečinka „%@“. Všetko, čo je v cieli navyše, sa ZMAŽE. Nedá sa to vrátiť.": "« %@ » deviendra une copie exacte de « %@ ». Tout ce qui est en trop dans la destination sera SUPPRIMÉ. Cette action est irréversible.",
        "Priečinok:": "Dossier :",
        "Pripojiť": "Se connecter",
        "Pripojiť sa k serveru": "Se connecter au serveur",
        "Pripojiť sa k serveru alebo sieťovému priečinku": "Se connecter à un serveur ou à un dossier réseau",
        "Pripojiť sa k serveru…": "Se connecter au serveur…",
        "Pripájam sa a načítavam…": "Connexion et chargement…",
        "Pripájam sa k %@…": "Connexion à %@…",
        "Priveľa súborov naraz": "Trop de fichiers à la fois",
        "Program bsdtar nie je nainštalovaný.": "Le programme bsdtar n’est pas installé.",
        "Prvých %@ výsledkov – spresnite hľadanie.": "Les %@ premiers résultats – affinez votre recherche.",
        "Príkaz, ktorý by sa spustil pri kopírovaní": "La commande qui serait exécutée lors de la copie",
        "Príklady, ktoré si napíšete sami, sa pridajú do tejto ponuky. Zmeny sa prejavia pri ďalšom otvorení tohto okna.": "Les exemples que vous rédigez vous-même sont ajoutés à ce menu. Les modifications apparaissent à la prochaine ouverture de cette fenêtre.",
        "Príklady:": "Exemples :",
        "Písmená:": "Lettres :",
        "Pôvodná ikona": "Icône par défaut",
        "Pôvodná veľkosť": "Taille d’origine",
        "Pôvodný názov": "Nom d’origine",
        "Pýtam sa %@…": "Question à %@…",
        "Raz denne skontrolovať, či vyšla nová verzia": "Vérifier une fois par jour si une nouvelle version est disponible",
        "Regulárny výraz": "Expression régulière",
        "Regulárny výraz nie je platný.": "L’expression régulière n’est pas valide.",
        "Režim:": "Mode :",
        "Riadky navyše: %@, chýbajúce: %@": "Lignes ajoutées : %@, supprimées : %@",
        "Rovnaký obsah v priečinku %@ a jeho podpriečinkoch": "Contenu identique dans %@ et ses sous-dossiers",
        "Rozbaleným súborom sa nepodarilo nastaviť značku karantény.": "Impossible d’appliquer la marque de quarantaine aux fichiers extraits.",
        "Rozbaľujem z archívu…": "Extraction de l’archive…",
        "Rozdielov: %@ · označené doprava: %@, doľava: %@": "Différences : %@ · cochées vers la droite : %@, vers la gauche : %@",
        "Rozpoznať text": "Reconnaître le texte",
        "Rozpoznať text (%@)": "Reconnaître le texte (%@)",
        "Rozšírené atribúty (xattr)": "Attributs étendus (xattr)",
        "Rsync Commander %@ je aktuálny.": "Rsync Commander %@ est à jour.",
        "Rsync Commander vie poslať súbory do AI, ktorú už používate – Claude, ChatGPT alebo Gemini. Netreba žiadny kľúč ani nastavovanie: appka otvorí okno služby v prehliadači (alebo v appke Claude) s vašou otázkou a súbory dá do schránky, odkiaľ ich vložíte (⌘V) alebo ich pretiahnete z panela. Sama nič neodosiela – o odoslaní rozhodnete vy v okne AI.": "Rsync Commander peut transmettre des fichiers à l’IA que vous utilisez déjà – Claude, ChatGPT ou Gemini. Aucune clé ni configuration nécessaire : l’app ouvre le service dans votre navigateur (ou dans l’app Claude) avec votre question et place les fichiers dans le presse-papiers ; vous les collez (⌘V) ou les faites glisser depuis le panneau. Elle n’envoie rien d’elle-même – c’est vous qui décidez dans la fenêtre de l’IA.",
        "Rsync Commander – inštalácia rsyncu": "Rsync Commander – installation de rsync",
        "Rsync Commander – obľúbené": "Rsync Commander – favoris",
        "Rýchla akcia sa nepodarila": "L’action rapide a échoué",
        "Rýchle akcie": "Actions rapides",
        "S heslami k serverom vnútri musí mať heslo aspoň %@ znakov.": "Avec des mots de passe de serveur inclus, le mot de passe doit comporter au moins %@ caractères.",
        "S týmto heslom sa súbor nedá otvoriť. Skúste to znova.": "Impossible d’ouvrir le fichier avec ce mot de passe. Réessayez.",
        "S vlastným API kľúčom odpovedá AI priamo v appke: zhrnie či preloží označené súbory, popíše obrázky a navrhne názvy súborov podľa obsahu (Hromadné premenovanie → Navrhnúť názvy cez AI). Platíte službe podľa spotreby; kľúč je uložený v Kľúčenke. Pred každým odoslaním appka ukáže, ktoré súbory a kam pôjdu.": "Avec votre propre clé API, l’IA répond directement dans l’app : elle résume ou traduit les fichiers sélectionnés, décrit les images et propose des noms de fichiers selon leur contenu (Renommage multiple → Proposer des noms avec l’IA). Vous payez le service selon l’usage ; la clé est stockée dans le Trousseau. Avant chaque envoi, l’app montre quels fichiers partent et où.",
        "SMB (Windows, NAS)": "SMB (Windows, NAS)",
        "SSH / SFTP: prehliadanie a prenos cez rsync. Použite tie isté údaje ako pre SFTP; server musí mať nainštalovaný rsync. SMB, AFP a NFS pripojí Finder ako disk a nájdete ho potom v ponuke Disky.": "SSH / SFTP : navigation et transfert via rsync. Utilisez les mêmes identifiants que pour SFTP ; rsync doit être installé sur le serveur. SMB, AFP et NFS sont montés par le Finder comme volume, que vous trouverez ensuite sous Volumes.",
        "Schránka alebo ťahaný obsah neobsahuje platné cesty k súborom.": "Le presse-papiers ou le contenu glissé ne contient pas de chemins de fichiers valides.",
        "Server %@ sa pýta": "Le serveur %@ demande",
        "Server je pripojený priamo cez rsync, bez ssh, takže na ňom nejde spustiť príkaz.": "Le serveur est connecté directement via rsync, sans ssh : aucune commande ne peut y être exécutée.",
        "Server neodpovedá – vypršal čas na spojenie. Skontrolujte, či je zapnutý a dostupný v tejto sieti (alebo cez VPN) a či sedí adresa a port.": "Le serveur ne répond pas – le délai de connexion a expiré. Vérifiez qu’il est allumé et accessible depuis ce réseau (ou via VPN) et que l’adresse et le port sont corrects.",
        "Server nie je v sieti dosiahnuteľný – skontrolujte pripojenie k sieti alebo VPN.": "Le serveur est injoignable – vérifiez la connexion réseau ou le VPN.",
        "Server odmietol prihlásenie – skontrolujte meno, heslo alebo kľúč.": "Le serveur a refusé la connexion – vérifiez le nom d’utilisateur, le mot de passe ou la clé.",
        "Server odmietol spojenie – na tomto porte nebeží SSH alebo ho blokuje firewall.": "Le serveur a refusé la connexion – SSH ne fonctionne pas sur ce port ou un pare-feu le bloque.",
        "Server spojenie nečakane ukončil.": "Le serveur a fermé la connexion de manière inattendue.",
        "Servery": "Serveurs",
        "Sivá": "Gris",
        "Skontrolovať aktualizácie…": "Rechercher les mises à jour…",
        "Skontrolovať znova": "Vérifier à nouveau",
        "Skontroluj gramatiku a chyby a navrhni opravy.": "Vérifie la grammaire et les fautes et propose des corrections.",
        "Skopírované, ale zdroj sa nepodarilo zmazať: %@": "Copié, mais impossible de supprimer la source : %@",
        "Skopíruje položky do cieľa a potom ich zmaže zo zdroja. Ak je zapnuté overenie, zdroj sa zmaže až po úspešnom overení.": "Copie les éléments vers la destination puis les supprime de la source. Avec la vérification activée, la source n’est supprimée qu’après une vérification réussie.",
        "Skopíruje vybrané položky do cieľa. V cieli sa nič nemaže, existujúce zhodné súbory sa preskočia.": "Copie les éléments sélectionnés vers la destination. Rien n’y est supprimé ; les fichiers identiques existants sont ignorés.",
        "Skryté súbory": "Fichiers masqués",
        "Skrytý:": "Masqué :",
        "Skupín: %@, navyše zaberajú %@": "Groupes : %@, espace perdu : %@",
        "Skúsiť znova": "Réessayer",
        "Skúška nanečisto": "Simulation",
        "Služba nevrátila žiadne modely.": "Le service n’a renvoyé aucun modèle.",
        "Služba odmietla pre limit alebo minutý kredit (429). Skúste neskôr alebo skontrolujte účet.": "Le service a refusé à cause d’une limite ou d’un crédit épuisé (429). Réessayez plus tard ou vérifiez votre compte.",
        "Služba:": "Service :",
        "Smer": "Sens",
        "Smer:": "Sens :",
        "Spolu %@ · položiek: %@": "Total %@ · éléments : %@",
        "Spočítať veľkosť priečinka": "Calculer la taille du dossier",
        "Spočítať veľkosť priečinkov": "Calculer la taille des dossiers",
        "Spravovať úlohy…": "Gérer les tâches…",
        "Spustiteľný:": "Exécutable :",
        "Spustiť": "Exécuter",
        "Spustiť hneď": "Démarrer maintenant",
        "Spustiť úlohu „%@“?": "Exécuter la tâche « %@ » ?",
        "Späť": "Annuler",
        "Spýtať sa AI": "Demander à l’IA",
        "Spýtať sa AI…": "Demander à l’IA…",
        "Stav": "État",
        "Stiahnuté": "Téléchargements",
        "Stiahnuť": "Recevoir",
        "Stiahnuť Ollama": "Télécharger Ollama",
        "Stiahnuť súbor zo zariadenia": "Recevoir un fichier de l’appareil",
        "Svetlý": "Clair",
        "Symbolický odkaz z archívu sa neotvára – skopírujte ho von": "Un lien symbolique d’une archive n’est pas ouvert – copiez-le plutôt à l’extérieur",
        "Synchronizovať označené": "Synchroniser les éléments cochés",
        "Synchronizovať označené (%@)": "Synchroniser les éléments cochés (%@)",
        "Súbor": "Fichier",
        "Súbor je pre TFTP priveľký.": "Le fichier est trop volumineux pour TFTP.",
        "Súbor sa nedá použiť": "Le fichier ne peut pas être utilisé",
        "Súbor sa nedá prečítať": "Impossible de lire le fichier",
        "Súbor sa nedá prečítať.": "Impossible de lire le fichier.",
        "Súbor sa nedá zapísať.": "Impossible d’écrire le fichier.",
        "Súbor sa nepodarilo stiahnuť": "Impossible de télécharger le fichier",
        "Súbor sa nepodarilo uložiť do „%@“.": "Impossible d’enregistrer le fichier dans « %@ ».",
        "Súbor so súčtami musí byť v priečinku panela.": "Le fichier de sommes de contrôle doit se trouver dans le dossier du panneau.",
        "Súbor v cieli už je": "Le fichier existe déjà dans la destination",
        "Súbor „%@“ je na porovnanie priveľký (viac ako 50 MB).": "« %@ » est trop volumineux pour être comparé (plus de 50 Mo).",
        "Súbor „%@“ sa nedá prečítať.": "Impossible de lire « %@ ».",
        "Súbory sa dajú preniesť aj cez SSH (zbalia sa programom tar a na druhej strane rozbalia). Oproti rsyncu sa prenesie všetko, nielen zmeny, súbory s rovnakým menom v cieli sa prepíšu a prenos sa neoveruje kontrolnými súčtami.": "Les fichiers peuvent aussi être transférés via SSH (empaquetés avec tar et décompressés de l’autre côté). Contrairement à rsync, tout est transféré, pas seulement les modifications, les fichiers du même nom dans la destination sont écrasés et le transfert n’est pas vérifié par sommes de contrôle.",
        "Súbory sa líšia: %@": "Les fichiers diffèrent : %@",
        "Súbory sa posielajú len vtedy, keď kliknete na Odoslať, a len na adresu zvolenej služby. Vlastný server (napr. Ollama na tomto počítači) nechá súbory doma. Citlivé a firemné súbory posielajte len tam, kde to smiete.": "Les fichiers ne sont envoyés que lorsque vous cliquez sur Envoyer, et uniquement à l’adresse du service choisi. Un serveur personnel (p. ex. Ollama sur cet ordinateur) garde les fichiers chez vous. N’envoyez des fichiers sensibles ou professionnels que là où vous en avez le droit.",
        "Súbory zo servera alebo z archívu najprv skopírujte na disk.": "Copiez d’abord les fichiers d’un serveur ou d’une archive sur votre disque.",
        "Súbory:": "Fichiers :",
        "Súčet je v schránke.": "La somme de contrôle est dans le presse-papiers.",
        "Súčty sú v schránke (%@).": "Les sommes de contrôle sont dans le presse-papiers (%@).",
        "Súčty sú zo súboru „%@“": "Les sommes de contrôle proviennent de « %@ »",
        "Sťahujem %@ zo servera…": "Téléchargement de %@ depuis le serveur…",
        "Sťahujem…": "Téléchargement…",
        "TFTP pracuje s priečinkom na tomto počítači": "TFTP fonctionne avec un dossier de cet ordinateur",
        "TFTP – zariadenie v sieti": "TFTP – Appareil réseau",
        "TFTP – zariadenie v sieti…": "TFTP – Appareil réseau…",
        "Tab prepína panely · Enter otvorí · medzerník náhľad · ⌫ o úroveň vyššie · F4 upraviť · F5 kopírovať · F6 presunúť · F2 premenovať · F7 nový priečinok · F8 zmazať": "Tab change de panneau · Entrée ouvre · Espace aperçu · ⌫ remonte · F4 modifier · F5 copier · F6 déplacer · F2 renommer · F7 nouveau dossier · F8 supprimer",
        "Taká položka už v obľúbených je": "Cet élément est déjà dans les favoris",
        "Tento typ archívu appka nevie čítať.": "L’app ne peut pas lire ce type d’archive.",
        "Teraz": "Maintenant",
        "Terminál (macOS)": "Terminal (macOS)",
        "Terminál sa dá otvoriť v lokálnom priečinku alebo na serveri cez SSH.": "Le Terminal peut être ouvert dans un dossier local ou sur un serveur via SSH.",
        "Terminál sa nepodarilo otvoriť": "Impossible d’ouvrir le Terminal",
        "Terminál:": "Terminal :",
        "Text [N]": "Texte [N]",
        "Text v kurzore:": "Texte du curseur :",
        "Tieto položky sa preniesť nedajú": "Ces éléments ne peuvent pas être transférés",
        "Tieto položky v cieli chýbajú alebo sa líšia (> súbor by sa preniesol, *deleting je v cieli navyše):\n\n%@": "Ces éléments sont absents ou différents dans la destination (> le fichier serait transféré, *deleting est en trop dans la destination) :\n\n%@",
        "Tlačidlo Nainštalovať otvorí Terminál a spustí „brew install rsync“.": "Le bouton Installer ouvre le Terminal et exécute « brew install rsync ».",
        "Tlačidlo Nainštalovať otvorí Terminál, ktorý najprv nainštaluje Homebrew (správca balíkov z brew.sh, vypýta si heslo k Macu) a potom rsync.": "Le bouton Installer ouvre le Terminal, qui installe d’abord Homebrew (le gestionnaire de paquets de brew.sh ; il demande le mot de passe de votre Mac), puis rsync.",
        "Tmavý": "Sombre",
        "Toto nie je export obľúbených": "Ce n’est pas un export de favoris",
        "Toto umiestnenie sa porovnať nedá": "Cet emplacement ne peut pas être comparé",
        "Treba vlastný API kľúč: Nastavenia → AI s kľúčom.": "Nécessite votre propre clé API : Réglages → IA avec clé.",
        "Trvalo to viac ako 5 minút.": "Cela a pris plus de 5 minutes.",
        "Tu sa Terminál otvoriť nedá": "Impossible d’ouvrir le Terminal ici",
        "Tu sa priečinok vytvoriť nedá": "Impossible de créer un dossier ici",
        "Typ:": "Type :",
        "Téma okna:": "Thème de la fenêtre :",
        "Ukončením sa prebiehajúce prenosy zrušia. Neskôr sa dajú spustiť znova a rsync naviaže tam, kde skončil.": "Quitter annule les transferts en cours. Vous pourrez les relancer plus tard et rsync reprendra là où il s’était arrêté.",
        "Ukončiť Rsync Commander": "Quitter Rsync Commander",
        "Ukončiť a zrušiť prenosy": "Quitter et annuler les transferts",
        "Ukázať cieľ vo Finderi": "Afficher la destination dans le Finder",
        "Ukázať v paneli": "Afficher dans le panneau",
        "Ukázať vo Finderi": "Afficher dans le Finder",
        "Uložené do „%@“.": "Enregistré dans « %@ ».",
        "Uložené heslo server neprijal.": "Le serveur n’a pas accepté le mot de passe enregistré.",
        "Uložené úlohy": "Tâches enregistrées",
        "Uložiť": "Enregistrer",
        "Uložiť ako úlohu": "Enregistrer comme tâche",
        "Uložiť ako úlohu…": "Enregistrer comme tâche…",
        "Uložiť do Kľúčenky": "Enregistrer dans le trousseau",
        "Uložiť do Kľúčenky aj heslá k serverom zo súboru (%@)": "Enregistrer aussi les mots de passe de serveur du fichier dans le trousseau (%@)",
        "Uložiť…": "Enregistrer…",
        "Uloží obľúbené priečinky a servery do súboru zašifrovaného heslom": "Enregistre les dossiers et serveurs favoris dans un fichier chiffré par mot de passe",
        "Uloží sa do: %@": "Sera enregistré dans : %@",
        "Uloží súčty do súboru, ktorý prečíta aj sha256sum -c": "Enregistre les sommes de contrôle dans un fichier lisible par sha256sum -c",
        "Upratovanie": "Nettoyage",
        "Upraviť  F4": "Modifier  F4",
        "Upraviť obľúbené": "Modifier les favoris",
        "Upraviť obľúbené…": "Modifier les favoris…",
        "Upraviť obľúbenú položku": "Modifier le favori",
        "Upraviť v editore": "Modifier dans l’éditeur",
        "Upraviť…": "Modifier…",
        "Urobí z cieľa presnú kópiu zdroja – v cieli ZMAŽE všetko, čo v zdroji nie je (--delete).": "Fait de la destination une copie exacte de la source – SUPPRIME tout ce qui, dans la destination, n’est pas dans la source (--delete).",
        "Uvoľní sa približne %@, keď kôš vyprázdnite. Z koša ich ešte môžete vrátiť.": "Environ %@ seront libérés quand vous viderez la Corbeille. Vous pouvez encore les restaurer.",
        "Už prenesené súbory ostanú na mieste. Keď ten istý prenos spustíte znova, rsync preskočí hotové súbory a naviaže tam, kde skončil.": "Les fichiers déjà transférés restent en place. Si vous relancez le même transfert, rsync ignore les fichiers terminés et reprend là où il s’était arrêté.",
        "Už ste mali: %@": "Déjà présents : %@",
        "Už v obľúbených, nastavenia aktualizované (%@): ": "Déjà dans les favoris, réglages mis à jour (%@) : ",
        "Užitočné pri prenose cez sieť.": "Utile pour les transferts en réseau.",
        "V cieli už všetko je": "Tout est déjà dans la destination",
        "V cieli už všetko je – nebolo čo kopírovať.": "Tout est déjà dans la destination – il n’y avait rien à copier.",
        "V cieli:   %@": "Destination :   %@",
        "V druhom paneli otvorte cieľový priečinok.": "Ouvrez le dossier de destination dans l’autre panneau.",
        "V druhom paneli otvorte priečinok, s ktorým chcete porovnávať.": "Ouvrez dans l’autre panneau le dossier avec lequel comparer.",
        "V každej skupine ostane neoznačený najstarší súbor (zvyčajne originál).": "Dans chaque groupe, le fichier le plus ancien (généralement l’original) reste non marqué.",
        "V niektorej skupine sú označené všetky súbory": "Tous les fichiers sont marqués dans un groupe",
        "V priečinku %@": "Dans le dossier %@",
        "V priečinku %@ a jeho podpriečinkoch": "Dans %@ et ses sous-dossiers",
        "V priečinku je podpriečinok s menom „%@“ – zvoľte iný názov.": "Le dossier contient un sous-dossier nommé « %@ » – choisissez un autre nom.",
        "V priečinku: %@": "Dans le dossier : %@",
        "V schránke nie sú žiadne súbory": "Il n’y a aucun fichier dans le presse-papiers",
        "V schránke: %@ – ⌘V vloží kópiu, ⌥⌘V presunie": "Dans le presse-papiers : %@ – ⌘V colle une copie, ⌥⌘V déplace",
        "V sieti sa nič nenašlo (SSH, SMB)": "Rien trouvé sur le réseau (SSH, SMB)",
        "V sieti…": "À proximité…",
        "V súbore „%@“ sa nenašli žiadne súčty.": "Aucune somme de contrôle trouvée dans « %@ ».",
        "V súboroch sa nenašiel žiadny text: %@": "Aucun texte trouvé dans les fichiers : %@",
        "V tomto priečinku už existuje položka „%@“.": "Un élément nommé « %@ » existe déjà dans ce dossier.",
        "V zozname ostane len Domov, Plocha, Dokumenty a Stiahnuté. Všetky ostatné priečinky aj servery sa z obľúbených odoberú.": "Seuls Départ, Bureau, Documents et Téléchargements resteront. Tous les autres dossiers et serveurs seront retirés des favoris.",
        "V ňom sa otvorí AI agent aj „Otvoriť Terminál v tomto priečinku“.": "L’agent IA et « Ouvrir le Terminal dans ce dossier » s’y ouvrent.",
        "VEĽKÉ PÍSMENÁ": "MAJUSCULES",
        "Veľkosti sa v archíve nepočítajú": "Les tailles ne sont pas calculées dans une archive",
        "Veľkosť": "Taille",
        "Veľkosť a dátum:": "Taille et date :",
        "Veľkosť priečinkov v archíve appka nepočíta": "L’app ne calcule pas la taille des dossiers à l’intérieur d’une archive",
        "Veľkosť sa nepodarilo zistiť: %@": "Impossible d’obtenir la taille : %@",
        "Veľkosť:": "Taille :",
        "Vlastná adresa": "Adresse personnalisée",
        "Vlastná adresa:": "Adresse personnalisée :",
        "Vlastné farby": "Couleurs personnalisées",
        "Vlastné parametre": "Arguments personnalisés",
        "Vlastné poradie": "Ordre personnalisé",
        "Vlastné príklady… (otvorí súbor v editore)": "Vos propres exemples… (ouvre le fichier dans un éditeur)",
        "Vlastný server (Ollama, LM Studio …)": "Serveur personnel (Ollama, LM Studio …)",
        "Vložiť": "Coller",
        "Vložiť obsah textových súborov priamo do otázky": "Insérer le contenu des fichiers texte directement dans la question",
        "Vnútri archívu sa dá prechádzať, otvárať súbory a kopírovať ich von (F5). Meniť obsah archívu ani v ňom spúšťať nástroje appka nevie.": "Dans une archive, vous pouvez parcourir, ouvrir des fichiers et les copier à l’extérieur (F5). L’app ne peut pas modifier le contenu d’une archive ni y exécuter des outils.",
        "Vo FileZille sa nenašli žiadne miesta.": "Aucun site trouvé dans FileZilla.",
        "Vo vzdialenom umiestnení sa priečinky vytvárať nedajú. Pri kopírovaní si rsync cieľový priečinok vytvorí sám.": "Impossible de créer des dossiers dans un emplacement distant. Lors de la copie, rsync crée lui-même le dossier de destination.",
        "Vpravo: %@": "Droite : %@",
        "Vrátiť pôvodné nastavenie": "Réinitialiser les règles",
        "Vstavaný rsync v macOS nevie bezpečne pracovať s názvami na serveri, ktoré obsahujú medzery alebo špeciálne znaky. Nainštalujte novší rsync: ikona v menu lište → Nainštalovať novší rsync…": "Le rsync intégré à macOS ne gère pas en toute sécurité les noms sur un serveur contenant des espaces ou des caractères spéciaux. Installez un rsync plus récent : icône de la barre des menus → Installer un rsync plus récent…",
        "Vyberte aplikáciu, v ktorej sa majú súbory otvoriť": "Choisissez l’application avec laquelle ouvrir les fichiers",
        "Vyberte aplikáciu, v ktorej sa majú súbory upravovať": "Choisissez l’application dans laquelle modifier les fichiers",
        "Vyberte súbor s exportom obľúbených (.rscfav).": "Choisissez un fichier d’export de favoris (.rscfav).",
        "Vyberte súbor so súkromným kľúčom (nie .pub)": "Choisissez le fichier de clé privée (pas le .pub)",
        "Vyberte súbor so súčtami (SHA256SUMS, súbor.iso.sha256 …)": "Choisissez un fichier de sommes de contrôle (SHA256SUMS, fichier.iso.sha256…)",
        "Vyberte súbor, ktorý vytvoril Rsync Commander cez Exportovať…": "Choisissez un fichier créé par Rsync Commander avec Exporter…",
        "Vybrať": "Choisir",
        "Vybrať priečinok…": "Choisir un dossier…",
        "Vybrať príklad…": "Choisir un exemple…",
        "Vybrať všetko": "Tout sélectionner",
        "Vybrať…": "Choisir…",
        "Vymazať": "Effacer",
        "Vymazať dokončené zo zoznamu": "Effacer les transferts terminés",
        "Vymeniť obsah panelov": "Permuter les deux panneaux",
        "Vymeniť panely": "Permuter les panneaux",
        "Vynechať": "Exclure",
        "Vynechať .DS_Store": "Exclure .DS_Store",
        "Vypnúť": "Désactiver",
        "Vyprázdni všetky polia": "Efface tous les champs",
        "Vyskúšať": "Tester",
        "Vysoká kvalita, väčší súbor.": "Haute qualité, fichier plus volumineux.",
        "Vystrihnúť": "Couper",
        "Vysunuté: %@": "Éjecté : %@",
        "Vysunúť": "Éjecter",
        "Vysvetli, čo robí tento kód alebo skript.": "Explique ce que fait ce code ou ce script.",
        "Vysvetliť cez AI": "Expliquer avec l’IA",
        "Vysvetliť chybu: %@": "Expliquer l’erreur : %@",
        "Vysúvam…": "Éjection…",
        "Vytiahni dôležité údaje (dátumy, sumy, mená) do tabuľky.": "Extrais les données importantes (dates, montants, noms) dans un tableau.",
        "Vytvoriť": "Créer",
        "Vytvoriť PDF": "Créer un PDF",
        "Vytvorí priečinok v aktívnom paneli (F7 alebo ⇧⌘N)": "Crée un dossier dans le panneau actif (F7 ou ⇧⌘N)",
        "Vytvorí sa v: %@": "Il sera créé dans : %@",
        "Vzdialené umiestnenie sa dá použiť iba ako cieľ. Prepnite sa do panela s lokálnymi súbormi.": "Un emplacement distant ne peut servir que de destination. Passez au panneau contenant les fichiers locaux.",
        "Vzdialené umiestnenie – obsah sa nezobrazuje, dá sa použiť iba ako cieľ.": "Emplacement distant – le contenu n’est pas affiché ; il ne peut servir que de destination.",
        "Vzhľad:": "Apparence :",
        "Výsledok": "Résultat",
        "Vľavo: %@": "Gauche : %@",
        "Všeobecné": "Général",
        "Všetko malými písmenami": "Tout en minuscules",
        "Všetko, čo appka vie využiť, je nainštalované.": "Tout ce que l’app peut utiliser est installé.",
        "Všetky súbory z výberu sú v cieli „%@“ s rovnakou veľkosťou aj časom zmeny, preto sa nič nekopíruje a nie je ani čo prepísať.\n\nAk chcete istotu, že sa zhoduje aj obsah, dajte ho overiť kontrolnými súčtami.": "Tous les fichiers de la sélection se trouvent dans la destination « %@ » avec la même taille et la même date de modification ; rien n’est donc copié et il n’y a rien à écraser.\n\nSi vous voulez être sûr que le contenu concorde aussi, vérifiez-le par sommes de contrôle.",
        "Z archívu sa nedá rozbaliť: %@": "Impossible d’extraire de l’archive : %@",
        "Z archívu sa nepodarilo rozbaliť": "Impossible d’extraire de l’archive",
        "Z koša ich ešte môžete vrátiť.": "Vous pouvez encore les restaurer depuis la Corbeille.",
        "Z priečinka %@:\n\n%@": "Du dossier %@ :\n\n%@",
        "Zabudne všetky naposledy použité ciele.": "Oublie toutes les destinations utilisées récemment.",
        "Zachová práva, vlastníka a časy.": "Conserve les autorisations, le propriétaire et les dates.",
        "Zadajte adresu zariadenia, napr. 192.168.1.1.": "Saisissez l’adresse de l’appareil, par ex. 192.168.1.1.",
        "Zadajte cestu k priečinku alebo ho vyberte tlačidlom Vybrať…": "Saisissez le chemin du dossier ou choisissez-le avec le bouton Choisir…",
        "Zadajte heslo alebo kód, ktorým bol export zašifrovaný.": "Saisissez le mot de passe ou le code avec lequel l’export a été chiffré.",
        "Zadajte názov alebo adresu servera, napr. server.example.com, a meno používateľa bez medzier.": "Saisissez le nom ou l’adresse du serveur, par ex. server.example.com, et un nom d’utilisateur sans espaces.",
        "Zadajte názov súboru v zariadení.": "Saisissez le nom du fichier sur l’appareil.",
        "Zapnuté: po zatvorení okna ostane appka v menu lište, kde vidno aj priebeh prenosov. Vypnuté: appka ostane v Docku ako bežná aplikácia a priebeh ukazuje okno Prenosy a odznak na ikone v Docku.": "Activé : après la fermeture de la fenêtre, l’app reste dans la barre des menus, qui affiche aussi la progression des transferts. Désactivé : l’app reste dans le Dock comme une application ordinaire, et la progression est affichée dans la fenêtre Transferts et en pastille sur l’icône du Dock.",
        "Zapnúť": "Activer",
        "Zapnúť AI priamo v appke (cez API)": "Activer l’IA directement dans l’app (via API)",
        "Zariadenie neodpovedá. Skontrolujte adresu, či na ňom beží TFTP server (UDP port 69) a či ho nezablokoval firewall.": "L’appareil ne répond pas. Vérifiez l’adresse, qu’un serveur TFTP y fonctionne (port UDP 69) et qu’aucun pare-feu ne le bloque.",
        "Zariadenie odmietlo prenos: %@": "L’appareil a refusé le transfert : %@",
        "Zariadenie:": "Appareil :",
        "Zastavené.": "Arrêté.",
        "Zastaviť": "Arrêter",
        "Zavrieť": "Fermer",
        "Zavrieť kartu": "Fermer l’onglet",
        "Zavrieť kartu (⌘W)": "Fermer l’onglet (⌘W)",
        "Zavrieť kartu alebo okno": "Fermer l’onglet ou la fenêtre",
        "Zbaliť do %@": "Compresser en %@",
        "Zbaliť do %@ (%@)": "Compresser en %@ (%@)",
        "Zdroj a cieľ sa zhodujú": "La source et la destination concordent",
        "Zdroj a cieľ sú rovnaké": "La source et la destination sont identiques",
        "Zdroj musí byť lokálny priečinok": "La source doit être un dossier local",
        "Zdroj sa zmaže až po úspešnom overení kontrolnými súčtami.": "La source n’est supprimée qu’après une vérification réussie des sommes de contrôle.",
        "Zdroj zmazaný.\n": "Source supprimée.\n",
        "Zdroj úlohy sa nenašiel": "La source de la tâche est introuvable",
        "Zdroj:     %@": "Source :        %@",
        "Zelená": "Vert",
        "Zelený terminál": "Terminal vert",
        "Zhrň obsah v niekoľkých bodoch.": "Résume le contenu en quelques points.",
        "Zmazané natrvalo: %@": "Supprimé définitivement : %@",
        "Zmazať": "Supprimer",
        "Zmazať  F8": "Supprimer  F8",
        "Zmazať natrvalo": "Supprimer définitivement",
        "Zmazať „%@“?": "Supprimer « %@ » ?",
        "Zmaže označené položky v aktívnom paneli vrátane obsahu priečinkov (F8 alebo ⌘⌫)": "Supprime les éléments sélectionnés dans le panneau actif, contenu des dossiers compris (F8 ou ⌘⌫)",
        "Zmenené": "Modifié",
        "Zmenené: %@": "Modifiés : %@",
        "Zmeniť dátum a atribúty": "Modifier la date et les attributs",
        "Zmeniť dátum a atribúty…": "Modifier la date et les attributs…",
        "Zmeniť heslo": "Changer le mot de passe",
        "Zmeny sa nepodarilo nahrať na server": "Impossible d’envoyer les modifications vers le serveur",
        "Zmeny zisťuje obsahom namiesto veľkosti a času. Pomalšie.": "Détecte les modifications par le contenu plutôt que par la taille et la date. Plus lent.",
        "Zmení názov, priečinok, a pri serveri aj adresu, používateľa, port a kľúč": "Change le nom, le dossier et, pour un serveur, aussi l’adresse, l’utilisateur, le port et la clé",
        "Zo servera %@:\n\n%@": "Du serveur %@ :\n\n%@",
        "Zobraziť alebo skryť výpis rsyncu": "Afficher ou masquer la sortie de rsync",
        "Zobraziť návod": "Afficher le guide",
        "Zobraziť priebeh v Termináli": "Afficher la progression dans le Terminal",
        "Zobraziť skryté súbory": "Afficher les fichiers masqués",
        "Zobrazovať AI v menu po pravom kliku": "Afficher l’IA dans le menu contextuel",
        "Zobrazovať ikonu v menu lište": "Afficher l’icône dans la barre des menus",
        "Zobrazí aj súbory a priečinky, ktorých názov sa začína bodkou (⇧⌘.)": "Affiche aussi les fichiers et dossiers dont le nom commence par un point (⇧⌘.)",
        "Zrkadlenie a overenie potrebujú rsync aj na serveri. Nainštalujte ho tam (napr. sudo apt install rsync), alebo súbory len skopírujte – kopírovanie a presun idú aj cez SSH.": "La mise en miroir et la vérification nécessitent aussi rsync sur le serveur. Installez-le là-bas (par ex. sudo apt install rsync), ou copiez simplement les fichiers – la copie et le déplacement fonctionnent aussi via SSH.",
        "Zrkadlenie maže súbory v cieli": "La mise en miroir supprime des fichiers dans la destination",
        "Zrkadliť": "Miroir",
        "Zrušené": "Annulé",
        "Zrušiť": "Annuler",
        "Zrušiť označenie": "Tout décocher",
        "Zrušiť prenos": "Annuler le transfert",
        "Zrušiť prenos?": "Annuler le transfert ?",
        "Zrušiť všetky": "Tout annuler",
        "Zrušiť všetky (%@)…": "Tout annuler (%@)…",
        "Zrušiť všetky prenosy (%@)?": "Annuler tous les transferts (%@) ?",
        "Zruší bežiaci prenos (⌘.). Už prenesené súbory ostanú, neskôr sa dá pokračovať.": "Annule le transfert en cours (⌘.). Les fichiers déjà transférés restent ; vous pourrez continuer plus tard.",
        "Zruší celý prenos, nič sa neprenesie": "Annule tout le transfert, rien n’est transféré",
        "[N] = pôvodný názov bez prípony, [C] = počítadlo. Napr. „Dovolenka [C]“ alebo „[N]_kópia“. Prípona sa zachová.": "[N] = nom d’origine sans extension, [C] = compteur. Par ex. « Vacances [C] » ou « [N]_copie ». L’extension est conservée.",
        "[N] = pôvodný názov bez prípony, [C] = počítadlo. Pri regulárnom výraze znamená $1 v poli Nahradiť text z prvej zátvorky. Prípona súboru sa nemení. Výsledok vidíte v tabuľke skôr, než čokoľvek potvrdíte.": "[N] = nom d’origine sans extension, [C] = compteur. Avec une expression régulière, $1 dans le champ Remplacer désigne le texte des premières parenthèses. L’extension du fichier ne change pas. Vous voyez le résultat dans le tableau avant de confirmer quoi que ce soit.",
        "[N] text": "[N] texte",
        "archív – len na čítanie": "archive – lecture seule",
        "archívy ako priečinky: zip, tar, tar.gz / bz2 / xz / zst, 7z, rar, cab, lha, cpio, xar, deb, rpm": "archives comme dossiers : zip, tar, tar.gz / bz2 / xz / zst, 7z, rar, cab, lha, cpio, xar, deb, rpm",
        "archívy arj a tie 7z a rar, ktoré tar neprečíta": "archives arj, ainsi que les 7z et rar que tar ne sait pas lire",
        "bez dátumu v EXIF: %@": "sans date EXIF : %@",
        "bez limitu": "illimité",
        "chýba": "manquant",
        "chýba alebo sa nedá prečítať": "manquant ou illisible",
        "dokumenty (docx, xlsx, pptx, odt…) v rýchlej akcii Vytvoriť PDF": "documents (docx, xlsx, pptx, odt…) dans l’action rapide Créer un PDF",
        "heslo alebo číselný kód": "mot de passe ou code numérique",
        "iná veľkosť": "taille différente",
        "iný obsah": "contenu différent",
        "iný čas zmeny": "date de modification différente",
        "inštalácia chýbajúcich nástrojov príkazom brew": "installation des outils manquants avec la commande brew",
        "kapitola 3.txt → kapitola 03.txt": "chapitre 3.txt → chapitre 03.txt",
        "kopírovanie, presun, zrkadlenie a overenie – jadro appky": "copier, déplacer, mettre en miroir et vérifier – le cœur de l’app",
        "len vpravo": "uniquement à droite",
        "len vľavo": "uniquement à gauche",
        "lomka v názve": "barre oblique dans le nom",
        "líši sa": "diffère",
        "líši sa, rovnaký čas": "diffère, même date",
        "macOS zmenu neprijal.": "macOS n’a pas accepté la modification.",
        "malé písmená": "minuscules",
        "nainštalované": "installé",
        "napr. --max-size=2G -e 'ssh -p 2222'": "par ex. --max-size=2G -e 'ssh -p 2222'",
        "napr. firmware.bin": "par ex. firmware.bin",
        "nedá sa prečítať": "illisible",
        "nedá sa prečítať: %@": "illisible : %@",
        "neplatný názov servera alebo používateľa": "nom de serveur ou d’utilisateur non valide",
        "nepodarilo sa: %@ (napr. %@)": "échec : %@ (p. ex. %@)",
        "nepovinné – napr. ~/.ssh/id_ed25519": "facultatif – par ex. ~/.ssh/id_ed25519",
        "nezhoduje sa: %@": "ne concorde pas : %@",
        "nie je súbor": "pas un fichier",
        "novší vpravo": "plus récent à droite",
        "novší vpravo – prepíše sa starším": "plus récent à droite – sera écrasé par le plus ancien",
        "novší vľavo": "plus récent à gauche",
        "novší vľavo – prepíše sa starším": "plus récent à gauche – sera écrasé par le plus ancien",
        "obrázok sa nedá prečítať": "image illisible",
        "obsah priečinka „%@“": "le contenu de « %@ »",
        "odkaz na iný súbor": "lien vers un autre fichier",
        "overujem…": "vérification…",
        "označené %@ z %@": "%@ sur %@ sélectionnés",
        "označené: %@ (%@)": "marqués : %@ (%@)",
        "očakávaný: ": "attendu : ",
        "pokyny pre AI, napr. dátum na začiatok (nepovinné)": "instructions pour l’IA, p. ex. la date en premier (facultatif)",
        "použiť uložené heslo pre %@": "utiliser le mot de passe enregistré pour %@",
        "presunúť": "déplacer",
        "pripojenie na servery (SSH / SFTP)": "connexion aux serveurs (SSH / SFTP)",
        "prvý rozdiel je na bajte %@": "la première différence se trouve à l’octet %@",
        "prázdny názov": "nom vide",
        "prístup odmietnutý": "accès refusé",
        "pôvodná": "par défaut",
        "rovnaký názov viackrát": "même nom plusieurs fois",
        "rsync sa nepodarilo spustiť: %@": "Impossible de démarrer rsync : %@",
        "rsync skončil s kódom %@%@": "rsync s’est terminé avec le code %@%@",
        "rsync vie pracovať len medzi týmto Macom a serverom. V jednom z panelov otvorte lokálny priečinok.": "rsync ne fonctionne qu’entre ce Mac et un serveur. Ouvrez un dossier local dans l’un des panneaux.",
        "rsync vie prenášať len medzi týmto Macom a serverom. V jednom z panelov otvorte lokálny priečinok.": "rsync ne peut transférer qu’entre ce Mac et un serveur. Ouvrez un dossier local dans l’un des panneaux.",
        "rsync zlyhal": "Échec de rsync",
        "scan_0042_final.pdf → 0042.pdf": "scan_0042_final.pdf → 0042.pdf",
        "sips skončil s chybou %@": "sips a échoué avec l’erreur %@",
        "skopírovať": "copier",
        "spolu viac ako 30 MB": "plus de 30 Mo au total",
        "správa.pdf → 2026 správa.pdf": "rapport.pdf → 2026 rapport.pdf",
        "správa.pdf → správa kópia.pdf": "rapport.pdf → rapport copie.pdf",
        "ssh v macOS tento formát nevie čítať. Preveďte ho na formát OpenSSH:\n\nbrew install putty\nputtygen kluc.ppk -O private-openssh -o ~/.ssh/kluc\n\na potom vyberte prevedený súbor.": "ssh sous macOS ne sait pas lire ce format. Convertissez-le au format OpenSSH :\n\nbrew install putty\nputtygen key.ppk -O private-openssh -o ~/.ssh/key\n\npuis choisissez le fichier converti.",
        "súbor sa nenašiel": "fichier introuvable",
        "súbor už existuje": "le fichier existe déjà",
        "súčasť macOS": "fait partie de macOS",
        "taký priečinok v archíve nie je": "ce dossier n’existe pas dans l’archive",
        "tento typ súboru AI neprečíta": "l’IA ne lit pas ce type de fichier",
        "text je väčší ako 200 kB": "texte de plus de 200 Ko",
        "text vnútri súborov (nepovinné) – veľkosť písmen nerozhoduje": "texte dans les fichiers (facultatif) – la casse n’a pas d’importance",
        "text, ktorý sa má v názve nahradiť": "texte à remplacer dans le nom",
        "to isté ešte raz": "la même chose une fois de plus",
        "už existuje": "existe déjà",
        "vlastný server": "serveur personnel",
        "vložte kľúč": "collez la clé",
        "voľné %@": "%@ disponibles",
        "vstavaný v macOS: funguje s obmedzeniami, odporúča sa 3.1 alebo novší": "intégré à macOS : fonctionne avec des limites, la version 3.1 ou plus récente est recommandée",
        "vzory oddelené čiarkou, napr. *.tmp, node_modules": "motifs séparés par des virgules, par ex. *.tmp, node_modules",
        "zariadeniu došlo miesto": "l’appareil n’a plus d’espace",
        "zhoduje sa: %@": "concorde : %@",
        "zostáva %@": "%@ restant",
        "Áno, pripojiť": "Oui, se connecter",
        "Úloha uložená – nájdete ju v menu Úlohy.": "Tâche enregistrée – vous la trouverez dans le menu Tâches.",
        "Úlohy": "Tâches",
        "Úpravy": "Édition",
        "Čaká vo fronte": "En attente dans la file",
        "Čakám na odpoveď…": "En attente de la réponse…",
        "Červená": "Rouge",
        "Čo do AI vložíte, spracuje daná služba podľa svojich podmienok. Citlivé a firemné súbory posielajte len tam, kde to smiete (napr. do firemného ChatGPT).": "Tout ce que vous transmettez à une IA est traité par ce service selon ses conditions. N’envoyez des fichiers sensibles ou professionnels que là où vous y êtes autorisé (par ex. le ChatGPT de votre entreprise).",
        "Čo má AI so súbormi urobiť?": "Que doit faire l’IA avec les fichiers ?",
        "Čo zaberá miesto": "Ce qui occupe de l’espace",
        "Čo zaberá miesto…": "Ce qui occupe de l’espace…",
        "Čítam archív…": "Lecture de l’archive…",
        "časť názvu, alebo maska s * a ? (napr. *.jpg)": "partie du nom, ou un masque avec * et ? (par ex. *.jpg)",
        "čím (prázdne = odstrániť)": "par quoi (vide = supprimer)",
        "číslic:": "chiffres :",
        "Ďalšia karta": "Onglet suivant",
        "Ďalšie možnosti": "Plus d’options",
        "Ďalšie voľby": "Plus d’options",
        "Ťahaním zväčšíte alebo zmenšíte výpis pod panelmi": "Faites glisser pour agrandir ou réduire la sortie sous les panneaux",
        "Žiadne duplicity sa nenašli.": "Aucun doublon trouvé.",
        "Žiadne prenosy": "Aucun transfert",
        "Žiadne súbory.": "Aucun fichier.",
        "Žltá": "Jaune",
        "„%@“ nie je platná adresa. Server zadajte ako user@server:/cesta – názov smie obsahovať písmená, číslice, bodky a pomlčky a nesmie pomlčkou začínať.": "« %@ » n’est pas une adresse valide. Saisissez le serveur sous la forme utilisateur@serveur:/chemin – le nom peut contenir des lettres, des chiffres, des points et des tirets et ne doit pas commencer par un tiret.",
        "„%@“ sa nedá otvoriť ako PDF.": "Impossible d’ouvrir « %@ » comme PDF.",
        "„%@“ sa nedá otvoriť ako obrázok.": "Impossible d’ouvrir « %@ » comme image.",
        "„%@“ sa nedá otvoriť.": "« %@ » ne peut pas être ouvert.",
        "„%@“ sa nepodarilo previesť do PDF (LibreOffice).": "Impossible de convertir « %@ » en PDF (LibreOffice).",
        "„%@“ sa nepodarilo previesť.": "Impossible de convertir « %@ ».",
        "„%@“ už v priečinku je": "« %@ » est déjà dans le dossier",
        "„%@“ v cieli už je": "« %@ » existe déjà dans la destination",
        "„%@“ v cieli už je  (%@ z %@)": "« %@ » existe déjà dans la destination  (%@ sur %@)",
        "„Ukázať vo Finderi“ otvárať v Rsync Commanderi": "Ouvrir « Afficher dans le Finder » dans Rsync Commander",
        "„Ukázať vo Finderi“ v iných aplikáciách (napr. stiahnuté súbory v prehliadači) otvorí priečinok v paneli tejto appky a položku v ňom označí. Vo Finderi samotnom sa priečinky otvárajú ďalej vo Finderi a príkaz open v Termináli ich tiež pošle Finderu – macOS iné nastavenie pre priečinky nedovolí. Vypnutím sa vráti Finder.": "« Afficher dans le Finder » dans d’autres apps (comme les téléchargements d’un navigateur) ouvre le dossier dans un panneau de cette app et y sélectionne l’élément. Dans le Finder lui-même, les dossiers s’ouvrent toujours dans le Finder, et la commande open dans le Terminal les envoie aussi au Finder – macOS ne permet aucun autre réglage pour les dossiers. La désactivation rétablit le Finder.",
        "✓ %@ nahrané na server (%@)": "✓ %@ envoyé vers le serveur (%@)",
        "✓ Funguje. Odpoveď: %@": "✓ Ça marche. Réponse : %@",
        "✓ Hotovo": "✓ Terminé",
        "✓ Kľúč je uložený v Kľúčenke.": "✓ La clé est stockée dans le Trousseau.",
        "✓ Nainštalovaný: %@": "✓ Installé : %@",
        "✓ Odoslané.": "✓ Envoyé.",
        "✓ Stiahnuté do „%@“.": "✓ Enregistré dans « %@ ».",
        "✓ Súbory sú rovnaké.": "✓ Les fichiers sont identiques.",
        "✓ Súčet sa zhoduje.": "✓ La somme de contrôle concorde.",
        "✓ Už je medzi obľúbenými": "✓ Déjà dans les favoris",
        "✓ Všetky súčty sa zhodujú (%@).": "✓ Toutes les sommes de contrôle concordent (%@).",
        "✓ Zhoduje sa": "✓ Concorde",
        "✓ zhoduje sa": "✓ concorde",
        "✓ „%@“ už je medzi obľúbenými": "✓ « %@ » est déjà dans les favoris",
        "✗ %@ sa nepodarilo nahrať na server": "✗ Impossible d’envoyer %@ vers le serveur",
        "✗ nezhoduje sa": "✗ ne concorde pas",
        "Presunúť označené súbory (%@) do koša?": "Placer les fichiers cochés (%@) dans la Corbeille ?",
        "Súbory (%@): %@%@": "Fichiers (%@) : %@%@",
        "Spýtať sa AI na označené súbory (%@)…": "Demander à l’IA à propos des fichiers sélectionnés (%@)…",
        "Vytvoriť PDF z označených súborov (%@)": "Créer un PDF à partir des fichiers sélectionnés (%@)",
        "Hotovo, súborov: %@.": "Terminé, fichiers : %@.",
        "Prebieha prenos": "Un transfert est en cours",
        "Prebiehajú prenosy (%@)": "Transferts en cours (%@)",
        "položiek: %@": "éléments : %@",
        "filter: %@ z %@": "filtre : %@ sur %@",
        "Položky (%@) z %@": "Éléments (%@) de %@",
        "Zmazať položky (%@)?": "Supprimer les éléments (%@) ?",
        "položky (%@)": "éléments (%@)",
        "Presunúť položky (%@) do koša?": "Placer les éléments (%@) dans la Corbeille ?",
        "Položiek v súbore: %@. Pridajú sa tie, ktoré ešte nemáte; existujúce položky, porty, kľúče ani heslá sa neprepíšu.": "Éléments dans le fichier : %@. Ceux que vous n’avez pas encore seront ajoutés ; les éléments, ports, clés et mots de passe existants ne sont pas écrasés.",
        "Zmenených názvov: %@ z %@.": "Noms à modifier : %@ sur %@.",
        "Odoslať obsah položiek (%@) do %@?": "Envoyer le contenu des éléments (%@) à %@ ?",
        "AI navrhla názvy (%@) – skontrolujte ich v tabuľke a potom Premenovať.": "L’IA a proposé des noms (%@) – vérifiez-les dans le tableau, puis Renommer.",
        "⚠︎ Rozdielov: %@": "⚠︎ Différences : %@",
        "\nOverenie – rozdielov: %@.\n": "\nVérification – différences : %@.\n",
        "Overenie našlo rozdiely (%@)%@": "La vérification a trouvé des différences (%@)%@",
        " – zariadenie odpovedá: %@": " – l’appareil répond : %@",
        "K portu nemáte prístup.": "Vous n’avez pas accès au port.",
        "Koniec: Ctrl-A, potom K a Y. Break (napr. obnova hesla): Ctrl-A, potom B.": "Quitter : Ctrl-A, puis K et Y. Break (p. ex. récupération du mot de passe) : Ctrl-A, puis B.",
        "Konzola switcha, routera a podobných zariadení cez USB konzolový kábel. Appka kábel nájde sama, zistí rýchlosť linky a otvorí konzolu v termináli (Nastavenia → AI → Terminál).": "Console d’un switch, d’un routeur ou d’un appareil similaire via un câble console USB. L’app trouve le câble, détecte la vitesse de la ligne et ouvre la console dans un terminal (Réglages → IA → Terminal).",
        "Kábel:": "Câble :",
        "Nenašiel sa žiadny kábel – zapojte USB konzolový kábel": "Aucun câble trouvé – branchez un câble console USB",
        "Otvoriť konzolu": "Ouvrir la console",
        "Port používa iný program (napr. už otvorená konzola).": "Un autre programme utilise le port (p. ex. une console déjà ouverte).",
        "Rýchlosť:": "Vitesse :",
        "Sériová konzola": "Console série",
        "Sériová konzola…": "Console série…",
        "USB sériový port": "Port série USB",
        "Uložiť záznam relácie do priečinka panela": "Enregistrer un journal de la session dans le dossier du panneau",
        "V systéme chýba program screen.": "Le programme screen manque dans le système.",
        "Zariadenie neodpovedalo – konzola je na 9600 b/s. Ak v nej nič nevidíte, stlačte Enter, prípadne zvoľte inú rýchlosť.": "L’appareil n’a pas répondu – la console est à 9600 b/s. Si vous n’y voyez rien, appuyez sur Entrée ou choisissez une autre vitesse.",
        "Zistiť automaticky": "Détecter automatiquement",
        "Zisťujem rýchlosť linky…": "Détection de la vitesse de la ligne…",
        "Záznam sa ukladá do priečinka na disku – otvorte ho v paneli.": "Le journal est enregistré dans un dossier sur le disque – ouvrez-en un dans le panneau.",
        "konzola": "console",
        "✓ Konzola je otvorená (%@ b/s).": "✓ La console est ouverte (%@ b/s).",
        "✓ Rýchlosť %@ b/s": "✓ Vitesse %@ b/s",
        "Overuje sa obsah kontrolnými súčtami…": "Vérification du contenu par sommes de contrôle…",
        " · overené": " · vérifié",
        "Po prenose sa zdroj a cieľ porovnávajú kontrolnými súčtami. Pri veľkých súboroch to chvíľu trvá.": "Après le transfert, la source et la destination sont comparées par sommes de contrôle. Avec de gros fichiers, cela prend un moment.",
        "Zdroj a cieľ sa po prenose zhodujú (overené kontrolnými súčtami).": "La source et la destination sont identiques après le transfert (vérifié par sommes de contrôle).",
        "Terminálová verzia…":
            "Version Terminal…",
        "Dva panely ako v mc (F5 kopírovať, F10 koniec):":
            "Deux panneaux comme dans mc (F5 copier, F10 quitter) :",
        "Terminálová verzia (rscc)":
            "Version Terminal (rscc)",
        "V Termináli môžete kopírovať, presúvať, zrkadliť a overovať aj bez okna – s tými istými obľúbenými a servermi, napríklad:":
            "Dans Terminal, vous pouvez copier, déplacer, mettre en miroir et vérifier sans la fenêtre – avec les mêmes favoris et serveurs, par exemple :",
        "Príkaz má dve mená: rscc a rsync-commander-cli. Celý návod: man rscc alebo rscc --help.":
            "La commande a deux noms : rscc et rsync-commander-cli. Mode d’emploi complet : man rscc ou rscc --help.",
        "Chýba Python 3 – rscc ho potrebuje. Nainštalujte ho v Termináli jedným z príkazov:":
            "Python 3 est absent – rscc en a besoin. Installez-le dans Terminal avec l’une de ces commandes :",
        "Príkaz je pripravený: %@":
            "La commande est prête : %@",
        "~/.local/bin/rscc dnes ukazuje inam: %@":
            "~/.local/bin/rscc pointe actuellement ailleurs : %@",
        "Pridať príkaz rscc":
            "Ajouter la commande rscc",
        "Príkaz rscc sa nepodarilo pridať":
            "Impossible d’ajouter la commande rscc",
        "%@ už existuje a nie je to odkaz – appka ho neprepíše.":
            "%@ existe déjà et n’est pas un lien – l’app ne l’écrasera pas.",
        "V balíku appky chýba rscc.py.":
            "rscc.py est absent du paquet de l’app.",
        "Príkaz rscc je pridaný":
            "La commande rscc a été ajoutée",
        "Otvorte nové okno Terminálu a skúste: rscc --help":
            "Ouvrez une nouvelle fenêtre Terminal et essayez : rscc --help",
        "Priečinok ~/.local/bin ešte nie je v PATH. Pridajte do ~/.zprofile tento riadok a otvorte nové okno Terminálu:":
            "Le dossier ~/.local/bin n’est pas encore dans PATH. Ajoutez cette ligne à ~/.zprofile et ouvrez une nouvelle fenêtre Terminal :",
        "Nezabudnite ešte nainštalovať Python 3 (brew install python alebo xcode-select --install).":
            "N’oubliez pas d’installer aussi Python 3 (brew install python ou xcode-select --install).",
        "Terminál: samotné rscc otvorí dva panely (inak len príkazy; panely vždy cez rscc ui)":
            "Terminal : rscc seul ouvre les deux panneaux (sinon il n’affiche que les commandes ; les panneaux s’ouvrent toujours avec rscc ui)",
        "Platí pre príkaz rscc v Termináli. Zapnuté: samotné rscc otvorí dvojpanelové rozhranie. Vypnuté: vypíše prehľad príkazov. Príkazy ako rscc copy, skripty a cron sa správajú vždy rovnako. To isté nastavíte aj príkazom rscc ui --default / --no-default alebo v paneloch cez F9.":
            "Concerne la commande rscc dans le Terminal. Activé : rscc seul ouvre l’interface à deux panneaux. Désactivé : il affiche la liste des commandes. Les commandes comme rscc copy, les scripts et cron se comportent toujours de la même façon. Vous pouvez aussi le régler avec rscc ui --default / --no-default, ou dans les panneaux avec F9.",
        "jednorazovo":
            "une seule fois",
        "každý deň o %@":
            "chaque jour à %@",
        "o %@":
            "à %@",
        "každých %@ h":
            "toutes les %@ h",
        "Po":
            "Lu",
        "Ut":
            "Ma",
        "St":
            "Me",
        "Št":
            "Je",
        "Pi":
            "Ve",
        "So":
            "Sa",
        "Ne":
            "Di",
        "dnes %@":
            "aujourd’hui %@",
        "zajtra %@":
            "demain %@",
        "Zmeškaný prenos „%@“":
            "Transfert manqué « %@ »",
        "Mal sa spustiť %@, keď appka nebežala.":
            "Il devait démarrer %@ alors que l’app n’était pas lancée.",
        "Spustiť teraz":
            "Lancer maintenant",
        "Prenos sa spustí o 2 minúty":
            "Le transfert démarre dans 2 minutes",
        "Zdroj sa nenašiel: %@":
            "Source introuvable : %@",
        "Disk %@ nie je pripojený.":
            "Le disque %@ n’est pas monté.",
        "Prenos sa nepodarilo spustiť.":
            "Le transfert n’a pas pu démarrer.",
        "Zrušené.":
            "Annulé.",
        "Prenos „%@“ zlyhal – skúsim to znova o 5 minút":
            "Le transfert « %@ » a échoué – nouvel essai dans 5 minutes",
        "Pokus %@ zo %@: %@":
            "Essai %@ sur %@ : %@",
        "Naplánovaný prenos „%@“ je hotový":
            "Le transfert planifié « %@ » est terminé",
        "Naplánovaný prenos „%@“ zlyhal":
            "Le transfert planifié « %@ » a échoué",
        "O chvíľu":
            "Dans un instant",
        "Jednorazovo v čase":
            "Une fois à une heure précise",
        "Každý deň":
            "Chaque jour",
        "Vo vybrané dni":
            "Certains jours",
        "Opakovane každých N hodín":
            "Répéter toutes les N heures",
        "Naplánovať prenos":
            "Planifier le transfert",
        "Zmeniť čas prenosu":
            "Modifier l’heure du transfert",
        "Appka musí v tom čase bežať (stačí v menu lište). Kým je niečo naplánované, Mac neprejde do spánku sám od seba – obrazovka zhasnúť môže, zatvorenie veka ho však uspí. Keď spojenie so serverom zlyhá alebo disk nie je pripojený, appka to skúsi znova 3-krát po 5 minútach.":
            "L’app doit être lancée à ce moment-là (la barre des menus suffit). Tant que quelque chose est planifié, le Mac ne se met pas en veille de lui-même – l’écran peut s’éteindre, mais fermer l’écran le met en veille. Si la connexion au serveur échoue ou si le disque n’est pas monté, l’app réessaie 3 fois à 5 minutes d’intervalle.",
        "Zrkadlenie zmaže v cieli súbory, ktoré v zdroji nie sú – v naplánovanom čase sa už nebude pýtať.":
            "Le miroir supprime dans la destination les fichiers absents de la source – à l’heure planifiée, il ne demandera plus de confirmation.",
        "minút":
            "minutes",
        "hodín":
            "heures",
        "Kedy:":
            "Quand :",
        "O:":
            "Dans :",
        "Čas:":
            "Heure :",
        "Dni:":
            "Jours :",
        "Každých:":
            "Toutes les :",
        "Naplánovať":
            "Planifier",
        "Tento čas už prešiel":
            "Cette heure est déjà passée",
        "Zvoľte čas v budúcnosti.":
            "Choisissez une heure dans le futur.",
        "Prvé spustenie: %@":
            "Premier lancement : %@",
        "Vyberte aspoň jeden deň.":
            "Choisissez au moins un jour.",
        "Tento čas už prešiel.":
            "Cette heure est déjà passée.",
        "Zmeniť čas":
            "Modifier l’heure",
        "Zrušiť naplánovanie":
            "Annuler la planification",
        "Práve beží":
            "En cours",
        "Ďalší pokus %@":
            "Prochain essai %@",
        "Naplánované na %@":
            "Planifié pour %@",
        "Už sa nespustí":
            "Ne sera plus lancé",
        "Zrušiť naplánovaný prenos „%@“?":
            "Annuler le transfert planifié « %@ » ?",
        "Nechať":
            "Garder",
        "Je naplánovaný prenos":
            "Un transfert est planifié",
        "Naplánované prenosy (%@)":
            "Transferts planifiés (%@)",
        "Kým je appka vypnutá, naplánované prenosy sa nespustia. Najbližší: „%@“ %@. Po ďalšom spustení sa appka na zmeškané opýta.":
            "Tant que l’app n’est pas lancée, les transferts planifiés ne démarrent pas. Prochain : « %@ » %@. Au prochain lancement, l’app demandera quoi faire des transferts manqués.",
        "Ukončiť":
            "Quitter",
        "⏰ Naplánované (%@) – najbližší %@…":
            "⏰ Planifiés (%@) – prochain %@…",
        "Naplánovať prenos…":
            "Planifier le transfert…",
        "Naplánované prenosy…":
            "Transferts planifiés…",
        "Naplánované: „%@“ %@ – vidno ho v okne Prenosy.":
            "Planifié : « %@ » %@ – visible dans la fenêtre Transferts.",
        "Naplánovať…":
            "Planifier…",
        "Prepísať len staršie súbory (novšie v cieli nechať)":
            "Écraser uniquement les fichiers plus anciens (garder les plus récents dans la destination)",
        "Neprepisovať súbory, ktoré v cieli už sú":
            "Ne pas écraser les fichiers déjà présents dans la destination",
        "Po prenose overiť obsah kontrolnými súčtami":
            "Après le transfert, vérifier le contenu avec des sommes de contrôle",
        "Jedna aktuálna kópia – zmenené súbory sa prepíšu":
            "Une seule copie actuelle – les fichiers modifiés sont écrasés",
        "Kópia + staré verzie bokom (_verzie/dátum)":
            "Copie + anciennes versions mises de côté (_verzie/date)",
        "Každý beh do nového priečinka s dátumom (snímky)":
            "Chaque exécution dans un nouveau dossier daté (instantanés)",
        "posledných snímok (staršie sa zmažú)":
            "derniers instantanés (les plus anciens sont supprimés)",
        "Ako ukladať:":
            "Mode de sauvegarde :",
        "Ponechať:":
            "Conserver :",
        "Súbory v cieli:":
            "Fichiers dans la destination :",
        "Cieľ je vždy jedna aktuálna kópia. Zmenené súbory sa prepíšu, nedokončený súbor sa pri ďalšom behu dokončí.":
            "La destination est toujours une seule copie à jour. Les fichiers modifiés sont écrasés ; un fichier inachevé est terminé à l’exécution suivante.",
        "Pred prepísaním alebo zmazaním sa stará verzia súboru presunie do priečinka _verzie/dátum v cieli – nič sa nestratí. Staré verzie zaberajú miesto; zmazať ich môžete kedykoľvek.":
            "Avant d’être écrasée ou supprimée, l’ancienne version d’un fichier est déplacée dans le dossier _verzie/date de la destination – rien n’est perdu. Les anciennes versions occupent de l’espace ; vous pouvez les supprimer à tout moment.",
        "Každá záloha je v novom priečinku s dátumom a časom. Nezmenené súbory sa len prepoja s predošlou zálohou (nezaberajú miesto znova). Funguje na diskoch s pevnými odkazmi (APFS, ext4, NTFS) a na serveroch; na FAT/exFAT sa kopíruje všetko.":
            "Chaque sauvegarde est placée dans un nouveau dossier portant la date et l’heure. Les fichiers inchangés sont simplement liés à la sauvegarde précédente (ils n’occupent pas d’espace supplémentaire). Fonctionne sur les disques prenant en charge les liens physiques (APFS, ext4, NTFS) et sur les serveurs ; sur FAT/exFAT, tout est copié.",
        "staré verzie v _verzie":
            "anciennes versions dans _verzie",
        "snímky %@/%@":
            "instantanés %@/%@",
        "len relatívna cesta bez „..“":
            "chemin relatif uniquement, sans « .. »",
        "len ../meno":
            "uniquement ../nom",
        "Appka beží z obrazu disku alebo z dočasného miesta. Presuňte ju najprv do priečinka Aplikácie a potom príkaz pridajte znova.":
            "L’app s’exécute depuis une image disque ou un emplacement temporaire. Déplacez-la d’abord dans le dossier Applications, puis ajoutez de nouveau la commande.",
        "Ukladať heslá k serverom do Kľúčenky":
            "Enregistrer les mots de passe des serveurs dans le Trousseau",
        "Zmeniť pre celý Mac…":
            "Modifier pour tout le Mac…",
        "Vypnuté: heslo k serveru sa nikdy neuloží ani nepoužije z Kľúčenky – appka sa pýta zakaždým. Vypnúť si to môže každý sám; zapnúť len vtedy, keď to správca Macu nezakázal.":
            "Désactivé : un mot de passe de serveur n’est jamais enregistré ni utilisé depuis le Trousseau – l’app le demande à chaque fois. Chacun peut le désactiver pour soi ; l’activer n’est possible que si l’administrateur du Mac ne l’a pas interdit.",
        "Pre všetkých používateľov tohto Macu: povolené":
            "Pour tous les utilisateurs de ce Mac : autorisé",
        "Pre všetkých používateľov tohto Macu: zakázané správcom":
            "Pour tous les utilisateurs de ce Mac : interdit par l’administrateur",
        "Zmazať aj uložené heslá k serverom?":
            "Supprimer aussi les mots de passe de serveur enregistrés ?",
        "Zmažú sa len heslá k serverom vo vašej Kľúčenke (API kľúče k AI ostanú). Ostatní používatelia tohto Macu majú vlastné Kľúčenky – svoje uložené heslá si musí každý zmazať sám. Nech ich zmažete alebo nie, kým je ukladanie vypnuté, appka ich nepoužije.":
            "Seuls les mots de passe de serveur de votre Trousseau seront supprimés (les clés API de l’IA restent). Les autres utilisateurs de ce Mac ont leur propre Trousseau – chacun doit supprimer lui-même ses mots de passe enregistrés. Que vous les supprimiez ou non, l’app ne les utilise pas tant que l’enregistrement est désactivé.",
        "Zmazať moje uložené heslá":
            "Supprimer mes mots de passe enregistrés",
        "Zmazané heslá k serverom: %@":
            "Mots de passe de serveur supprimés : %@",
        "Povoliť uložené heslá na tomto Macu?":
            "Autoriser les mots de passe enregistrés sur ce Mac ?",
        "Zakázať uložené heslá pre všetkých používateľov tohto Macu?":
            "Interdire les mots de passe enregistrés pour tous les utilisateurs de ce Mac ?",
        "Používatelia si potom môžu heslá k serverom ukladať do svojich Kľúčeniek (každý si to môže sám vypnúť).":
            "Les utilisateurs pourront alors enregistrer les mots de passe de serveur dans leur propre Trousseau (chacun peut le désactiver pour soi).",
        "Žiadny používateľ tohto Macu si heslo k serveru neuloží ani nepoužije z Kľúčenky – appka sa bude pýtať zakaždým. Zrušiť to môže len správca.":
            "Aucun utilisateur de ce Mac n’enregistrera ni n’utilisera de mot de passe de serveur depuis le Trousseau – l’app le demandera à chaque fois. Seul un administrateur peut annuler cela.",
        "macOS sa opýta na heslo správcu. Nastavenie sa zapíše do %@.":
            "macOS demandera le mot de passe d’un administrateur. Le réglage est écrit dans %@.",
        "Povoliť…":
            "Autoriser…",
        "Zakázať…":
            "Interdire…",
        "Už beží iný prenos": "Un autre transfert est déjà en cours",
        "„%@“ môže začať hneď popri ňom, alebo počkať vo fronte, kým skončí to, čo beží teraz. Prenosy vo fronte idú po jednom.": "« %@ » peut démarrer tout de suite en parallèle, ou attendre dans la file d’attente que ce qui tourne maintenant soit terminé. Les transferts en file d’attente s’exécutent un par un.",
        "Do fronty": "File d’attente",
        "Nabudúce sa nepýtať (dá sa zmeniť v Nastaveniach)": "Ne plus demander (modifiable dans les Réglages)",
        "Posunúť vo fronte dopredu": "Avancer dans la file d’attente",
        "Posunúť vo fronte dozadu": "Reculer dans la file d’attente",
        "Opýtať sa": "Demander",
        "Zaradiť do fronty": "Mettre en file d’attente",
        "Spustiť hneď popri ňom": "Démarrer tout de suite en parallèle",
        "Prenos vo fronte počká, kým skončí všetko, čo bežalo, keď ste ho zadali, a prenosy pred ním vo fronte. V okne Prenosy sa dá spustiť hneď alebo posunúť vo fronte.": "Un transfert en file d’attente attend la fin de tout ce qui tournait quand vous l’avez ajouté, et des transferts qui le précèdent dans la file. Dans la fenêtre Transferts, vous pouvez le démarrer tout de suite ou le déplacer dans la file.",
        "Keď už beží iný prenos:": "Quand un autre transfert est déjà en cours :",
        "Beží prenosov: %@": "Transferts en cours : %@",
        "Čaká vo fronte: %@": "En file d’attente : %@",
        "Beží viac prenosov naraz: ktorý ukázať vo výpise a v riadku s priebehom": "Plusieurs transferts sont en cours : lequel afficher dans la sortie et dans la ligne de progression",
        "Rsync Commander ako nástroj pre AI (MCP)": "Rsync Commander comme outil pour l’IA (MCP)",
        "Claude Desktop, Claude Code a ďalšie aplikácie s podporou MCP môžu Rsync Commander používať ako nástroj: prezrieť priečinky aj na serveri, porovnať ich, kopírovať s overením kontrolnými súčtami a povedať, ktorý prenos zlyhal a prečo. Pred každým krokom sa vás aplikácia opýta. Presun a zrkadlenie (mažú súbory) sú vypnuté, kým ich nepovolíte (--allow-changes). Heslá k serverom sa berú len z Kľúčenky.": "Claude Desktop, Claude Code et d’autres applications compatibles MCP peuvent utiliser Rsync Commander comme outil : parcourir des dossiers, y compris sur des serveurs, les comparer, copier avec vérification par sommes de contrôle et dire quel transfert a échoué et pourquoi. L’application vous demande avant chaque étape. Le déplacement et la mise en miroir (ils suppriment des fichiers) restent désactivés tant que vous ne les autorisez pas (--allow-changes). Les mots de passe des serveurs viennent uniquement du Trousseau.",
        "Claude Desktop, Claude Code a ďalšie aplikácie s podporou MCP môžu Rsync Commander používať ako nástroj: prezrieť priečinky aj na serveri, porovnať ich, kopírovať s overením kontrolnými súčtami a povedať, ktorý prenos zlyhal a prečo. Pred každým krokom sa vás aplikácia opýta. Presun a zrkadlenie (mažú súbory) sú vypnuté, kým ich nepovolíte (--allow-changes). Heslá k serverom sa berú len z peňaženky systému.": "Claude Desktop, Claude Code et d’autres applications compatibles MCP peuvent utiliser Rsync Commander comme outil : parcourir des dossiers, y compris sur des serveurs, les comparer, copier avec vérification par sommes de contrôle et dire quel transfert a échoué et pourquoi. L’application vous demande avant chaque étape. Le déplacement et la mise en miroir (ils suppriment des fichiers) restent désactivés tant que vous ne les autorisez pas (--allow-changes). Les mots de passe des serveurs viennent uniquement du portefeuille du système.",
        "Príklady: „Zálohuj priečinok Dokumenty na server zaloha:/data a over, že dorazil celý.“ · „Porovnaj ~/Projekty s kópiou na serveri a povedz, čo na nej chýba.“ · „Ktorý prenos dnes zlyhal a prečo?“ · „Nájdi v Stiahnutých všetky PDF faktúry.“": "Exemples : « Sauvegarde le dossier Documents sur le serveur backup:/data et vérifie que tout est arrivé. » · « Compare ~/Projets avec la copie sur le serveur et dis-moi ce qui y manque. » · « Quel transfert a échoué aujourd’hui et pourquoi ? » · « Trouve toutes les factures PDF dans Téléchargements. »",
        "Skopírovať príkaz pre Claude Code": "Copier la commande pour Claude Code",
        "Skopírovať nastavenie pre Claude Desktop": "Copier la configuration pour Claude Desktop",
        "Chýba Python 3 – nainštalujte ho (brew install python alebo xcode-select --install) a skúste znova.": "Python 3 manque – installez-le (brew install python ou xcode-select --install) puis réessayez.",
        "✓ Skopírované. Vložte príkaz do Terminálu (raz) a v Claude Code sa objavia nástroje Rsync Commandera.": "✓ Copié. Collez la commande dans le Terminal (une fois) et les outils de Rsync Commander apparaîtront dans Claude Code.",
        "✓ Skopírované. Vložte príkaz do terminálu (raz) a v Claude Code sa objavia nástroje Rsync Commandera.": "✓ Copié. Collez la commande dans un terminal (une fois) et les outils de Rsync Commander apparaîtront dans Claude Code.",
        "✓ Skopírované. V Claude Desktop: Nastavenia → Developer → Edit Config, vložte časť „rsync-commander“ do „mcpServers“ a Claude reštartujte.": "✓ Copié. Dans Claude Desktop : Réglages → Developer → Edit Config, collez la partie « rsync-commander » dans « mcpServers » et redémarrez Claude.",
        "Príkaz rscc sa nenašiel – nainštalujte balík rsync-commander-cli.": "La commande rscc est introuvable – installez le paquet rsync-commander-cli.",
        "„%@“ je medzi označenými viackrát (z rôznych priečinkov). Do jedného priečinka sa naraz preniesť nedajú – jedna by prepísala druhú. Označte len jednu z nich.": "« %@ » est sélectionné plusieurs fois (depuis des dossiers différents). Ils ne peuvent pas aller ensemble dans un même dossier – l’un écraserait l’autre. N’en sélectionnez qu’un.",
        "Do zoznamu výsledkov sa kopírovať nedá": "Impossible de copier dans une liste de résultats",
        "Do zoznamu výsledkov sa vložiť nedá – otvorte priečinok": "Impossible de coller dans une liste de résultats – ouvrez un dossier",
        "Duplicity (%@ skupín)": "Doublons (%@ groupes)",
        "Hľadanie: %@": "Recherche : %@",
        "Hromadné premenovanie funguje v priečinku": "Le renommage par lot fonctionne dans un dossier",
        "Položky v zozname výsledkov sú z rôznych priečinkov. Premenujte ich jednotlivo (F2), alebo otvorte ich priečinok.": "Les éléments de la liste de résultats viennent de dossiers différents. Renommez-les un par un (F2) ou ouvrez leur dossier.",
        "Stlačte ⌫ – vrátite sa do priečinka, z ktorého sa hľadalo.": "Appuyez sur ⌫ pour revenir au dossier dans lequel la recherche a été faite.",
        "Stlačte Backspace – vrátite sa do priečinka, z ktorého sa hľadalo.": "Appuyez sur Retour arrière pour revenir au dossier dans lequel la recherche a été faite.",
        "V druhom paneli otvorte priečinok, kam sa má kopírovať.": "Ouvrez le dossier de destination dans l’autre panneau.",
        "V zozname výsledkov sa priečinok vytvoriť nedá": "Impossible de créer un dossier dans une liste de résultats",
        "Viac položiek má rovnaký názov": "Plusieurs éléments ont le même nom",
        "Všetky do panela": "Tous dans le panneau",
        "Všetky duplicity sa ukážu v paneli ako zoznam – dajú sa porovnať, kopírovať či mazať ako v priečinku. ⌫ sa vráti do priečinka.": "Tous les doublons s’affichent dans le panneau sous forme de liste – comparez-les, copiez-les ou supprimez-les comme dans un dossier. ⌫ revient au dossier.",
        "Všetky duplicity sa ukážu v paneli ako zoznam – dajú sa porovnať, kopírovať či mazať ako v priečinku. Backspace sa vráti do priečinka.": "Tous les doublons s’affichent dans le panneau sous forme de liste – comparez-les, copiez-les ou supprimez-les comme dans un dossier. Retour arrière revient au dossier.",
        "Všetky nájdené položky sa ukážu v paneli ako zoznam – dajú sa kopírovať, presúvať, mazať či premenovať ako v priečinku. ⌫ sa vráti do priečinka.": "Tous les éléments trouvés s’affichent dans le panneau sous forme de liste – copiez-les, déplacez-les, supprimez-les ou renommez-les comme dans un dossier. ⌫ revient au dossier.",
        "Všetky nájdené položky sa ukážu v paneli ako zoznam – dajú sa kopírovať, presúvať, mazať či premenovať ako v priečinku. Backspace sa vráti do priečinka.": "Tous les éléments trouvés s’affichent dans le panneau sous forme de liste – copiez-les, déplacez-les, supprimez-les ou renommez-les comme dans un dossier. Retour arrière revient au dossier.",
        "výsledky – ⌫ späť do priečinka": "résultats – ⌫ retour au dossier",
        "výsledky – Backspace späť do priečinka": "résultats – Retour arrière vers le dossier",
        "Zobraziť v paneli": "Afficher dans le panneau",
        "Označte v zozname výsledkov súbory alebo priečinky, ktoré chcete %@.": "Sélectionnez dans la liste de résultats les fichiers ou dossiers à %@.",
        "Viac…": "Plus…",
        "Menej": "Moins",
        "AI neodpovedala v očakávanom tvare – skúste to opísať inak.": "L’IA n’a pas répondu sous la forme attendue – essayez de le décrire autrement.",
        "Odošle sa:": "Sera envoyé :",
        "Skontrolujte, čo sa odošle, a kliknite na Odoslať.": "Vérifiez ce qui sera envoyé puis cliquez sur Envoyer.",
        "Vyplniť (AI)": "Remplir (IA)",
        "Odošle sa len táto veta do %@.": "Seule cette phrase est envoyée à %@.",
        "Vyplnené – skontrolujte to.": "Rempli – vérifiez-le.",
        "Opíšte, čo hľadáte – napr. fotky z leta 2024 väčšie ako 5 MB": "Décrivez ce que vous cherchez – p. ex. photos de l’été 2024 de plus de 5 Mo",
        "Opísať slovami, čo vynechať (AI)": "Décrire en mots ce qu’il faut exclure (IA)",
        "Čo vynechať?": "Que faut-il exclure ?",
        "napr. bez node_modules, dočasných súborov a videí": "p. ex. sans node_modules, fichiers temporaires ni vidéos",
        "AI nenavrhla žiadne masky.": "L’IA n’a proposé aucun masque.",
        "Doplnené: %@": "Ajouté : %@",
        "napr. každý pracovný deň o 22:00, nechať 5 verzií": "p. ex. chaque jour ouvré à 22:00, garder 5 versions",
        "Slovami:": "En mots :",
        "Vyplnené – skontrolujte čas a dni.": "Rempli – vérifiez l’heure et les jours.",
        "Zhrnúť (AI)": "Résumer (IA)",
        "Zhrnutie porovnania": "Résumé de la comparaison",
        "Odošlú sa len cesty rozdielov (%@), nie obsah súborov, do %@.": "Seuls les chemins des différences (%@) sont envoyés à %@, pas le contenu des fichiers.",
        "Roztriediť priečinok (AI)": "Trier le dossier (IA)",
        "Roztriediť priečinok (AI)…": "Trier le dossier (IA)…",
        "Pokyny (nepovinné) – napr. faktúry podľa roku, fotky zvlášť": "Consignes (facultatif) – p. ex. factures par année, photos à part",
        "Navrhnúť": "Proposer",
        "Presunúť do": "Déplacer vers",
        "V priečinku nie sú žiadne súbory.": "Le dossier ne contient aucun fichier.",
        "Navrhnúť odošle len názvy týchto súborov (%@) do %@, nie ich obsah.": "Proposer envoie seulement les noms de ces fichiers (%@) à %@, pas leur contenu.",
        "Priečinok má viac súborov – berie sa prvých %@.": "Le dossier contient plus de fichiers – les %@ premiers sont utilisés.",
        "Vrátiť späť": "Annuler",
        "Presunúť označené": "Déplacer la sélection",
        "AI nenavrhla žiadne presuny.": "L’IA n’a proposé aucun déplacement.",
        "Návrh: %@ súborov do %@ priečinkov. Skontrolujte ho – stĺpec „Presunúť do“ sa dá upraviť, odznačené ostanú na mieste.": "Proposition : %@ fichiers dans %@ dossiers. Vérifiez-la – la colonne « Déplacer vers » est modifiable, les fichiers décochés restent en place.",
        "Presunuté: %@.": "Déplacés : %@.",
        "Kým je okno otvorené, dá sa to vrátiť späť.": "Tant que la fenêtre est ouverte, cela peut être annulé.",
        "Nepresunuté: %@": "Non déplacés : %@",
        "Vrátené späť.": "Annulé.",
        "Vrátené späť, okrem %@ súborov (na pôvodnom mieste je už iný súbor).": "Annulé, sauf %@ fichiers (un autre fichier occupe désormais leur emplacement d’origine).",
        "Roztriediť sa dá priečinok na tomto počítači": "Seul un dossier de cet ordinateur peut être trié",
        "Najprv zapnite AI s kľúčom": "Activez d’abord l’IA avec clé",
        "Roztriedenie navrhuje AI cez API. Nastavte ju v Nastavenia → AI s kľúčom.": "Le tri est proposé par l’IA via une API. Configurez-la dans Réglages → IA avec clé.",
        "Spustí sa, keď skončia prenosy pred ním.": "Démarre quand les transferts précédents sont terminés.",
        "Spustiť znova": "Redémarrer",
        "Druhý panel: ": "Autre panneau : ",
        "Cieľ:": "Destination :",
        "Vyskúšať spojenie": "Tester la connexion",
        "✓ Spojenie funguje, do priečinka sa dá zapisovať.": "✓ La connexion fonctionne et le dossier est accessible en écriture.",
        "✗ Server odpovedá, ale priečinok neexistuje alebo sa doň nedá zapisovať.": "✗ Le serveur répond, mais le dossier n’existe pas ou n’est pas accessible en écriture.",
        "Pripojenie zlyhalo (kód %@).": "La connexion a échoué (code %@).",
        "✗ Disk %@ nie je pripojený.": "✗ Le disque %@ n’est pas connecté.",
        "✓ Priečinok existuje a dá sa doň zapisovať.": "✓ Le dossier existe et est accessible en écriture.",
        "✗ Priečinok neexistuje alebo sa doň nedá zapisovať.": "✗ Le dossier n’existe pas ou n’est pas accessible en écriture.",
        "Zvoľte ako cieľ priečinok na tomto Macu.": "Choisissez un dossier de ce Mac comme destination.",
        "Zvoľte ako cieľ priečinok na tomto počítači.": "Choisissez un dossier de cet ordinateur comme destination.",
        "Vynechať z prenosu": "Retirer du transfert",
        "\n[vynechané z prenosu: %@]\n": "\n[retiré du transfert : %@]\n",
        "Naplánované prenosy": "Transferts planifiés",
        "Naplánované: „%@“ %@": "Planifié : « %@ » %@",
        "spolu %@": "%@ au total",
        "Otvoriť okno Prenosy": "Ouvrir la fenêtre Transferts",
        "Vymazať dokončené": "Effacer les terminés",
        "Cesta nesmie začínať pomlčkou: %@": "Un chemin ne doit pas commencer par un tiret : %@",
        "Súbory s novým riadkom v názve sa na serveri nepočítajú: %@": "Les fichiers dont le nom contient un saut de ligne ne sont pas vérifiés sur le serveur : %@",
        "Názov s novým riadkom sa nedá synchronizovať – skopírujte ho ručne.": "Un nom contenant un saut de ligne ne peut pas être synchronisé – copiez-le manuellement.",
        "Na mieste sieťového disku %@ je teraz pripojený iný server – prenos sa nespustil.": "Un autre serveur est maintenant monté à la place du disque réseau %@ – le transfert n’a pas démarré.",
        "Na mieste sieťového disku %@ je teraz pripojený iný server – prenos sa zastavil.": "Un autre serveur est maintenant monté à la place du disque réseau %@ – le transfert s’est arrêté.",
        "Sieťový disk %@ nie je pripojený – prenos sa nespustil, aby nič nezapísal na tento počítač.": "Le disque réseau %@ n’est pas connecté – le transfert n’a pas démarré afin de ne rien écrire sur cet ordinateur.",
        "Sieťový disk %@ medzičasom zmizol – prenos sa zastavil, aby nič nezapísal na tento počítač.": "Le disque réseau %@ a disparu entre-temps – le transfert s’est arrêté afin de ne rien écrire sur cet ordinateur.",
        "Sieťové disky odpojené (%@) – znova ich pripojíte v ponuke Disky.": "Disques réseau déconnectés (%@) – reconnectez-les depuis le menu Disques.",
        "Sieťový disk %@ sa odpojí po skončení prenosu.": "Le disque réseau %@ sera déconnecté à la fin du transfert.",
        "Sieťový disk %@ sa nepodarilo odpojiť: %@": "Impossible de déconnecter le disque réseau %@ : %@",
        "Pripojiť znova: %@": "Reconnecter : %@",
        "Pri odchode panela zo sieťového disku ponúknuť jeho vysunutie": "Proposer d’éjecter un disque réseau quand un panneau le quitte",
        "Vysunúť sieťový disk „%@“?": "Éjecter le disque réseau « %@ » ?",
        "Panel z neho odišiel a nepoužíva ho iný panel ani prenos.": "Le panneau l’a quitté et aucun autre panneau ni transfert ne l’utilise.",
        "Nechať pripojený": "Garder connecté",
        "Nepýtať sa": "Ne pas demander",
        "Appka musí v tom čase bežať (stačí ikona v oznamovacej oblasti). Kým je niečo naplánované, počítač neprejde do spánku sám od seba – obrazovka zhasnúť môže, zatvorenie veka notebooku ho však uspí. Keď spojenie so serverom zlyhá alebo disk nie je pripojený, appka to skúsi znova 3-krát po 5 minútach.": "L’app doit être en cours d’exécution à ce moment-là (l’icône dans la zone de notification suffit). Tant que quelque chose est planifié, l’ordinateur ne se met pas en veille de lui-même – l’écran peut s’éteindre, mais fermer le capot de l’ordinateur portable le met en veille. Si la connexion au serveur échoue ou si un disque n’est pas monté, l’app réessaie 3 fois à 5 minutes d’intervalle.",
        "Naplánovaný prenos": "Transfert planifié",
        "Používatelia si potom môžu heslá k serverom ukladať do svojich peňaženiek (každý si to môže sám vypnúť).": "Les utilisateurs pourront alors enregistrer les mots de passe de serveur dans leur propre portefeuille (chacun peut le désactiver pour soi).",
        "Povoliť uložené heslá na tomto počítači?": "Autoriser les mots de passe enregistrés sur cet ordinateur ?",
        "Pre všetkých používateľov tohto počítača: povolené": "Pour tous les utilisateurs de cet ordinateur : autorisé",
        "Pre všetkých používateľov tohto počítača: zakázané správcom": "Pour tous les utilisateurs de cet ordinateur : interdit par l’administrateur",
        "Systém nedovolil zabrániť uspaniu – počítač môže zaspať skôr, než sa naplánovaný prenos spustí.": "Le système n’a pas permis d’empêcher la mise en veille – l’ordinateur peut s’endormir avant le transfert planifié.",
        "Systém sa opýta na heslo správcu. Nastavenie sa zapíše do %@.": "Le système demandera le mot de passe d’un administrateur. Le réglage est écrit dans %@.",
        "Ukladať heslá k serverom do peňaženky systému": "Enregistrer les mots de passe des serveurs dans le portefeuille du système",
        "Vypnuté: heslo k serveru sa nikdy neuloží ani nepoužije z peňaženky – appka sa pýta zakaždým. Vypnúť si to môže každý sám; zapnúť len vtedy, keď to správca počítača nezakázal.": "Désactivé : un mot de passe de serveur n’est jamais enregistré ni utilisé depuis le portefeuille – l’app le demande à chaque fois. Chacun peut le désactiver pour soi ; l’activer n’est possible que si l’administrateur de l’ordinateur ne l’a pas interdit.",
        "Zakázať uložené heslá pre všetkých používateľov tohto počítača?": "Interdire les mots de passe enregistrés pour tous les utilisateurs de cet ordinateur ?",
        "Zmažú sa len heslá k serverom vo vašej peňaženke (API kľúče k AI ostanú). Ostatní používatelia tohto počítača majú vlastné peňaženky – svoje uložené heslá si musí každý zmazať sám. Nech ich zmažete alebo nie, kým je ukladanie vypnuté, appka ich nepoužije.": "Seuls les mots de passe de serveur de votre portefeuille seront supprimés (les clés API de l’IA restent). Les autres utilisateurs de cet ordinateur ont leur propre portefeuille – chacun doit supprimer lui-même ses mots de passe enregistrés. Que vous les supprimiez ou non, l’app ne les utilise pas tant que l’enregistrement est désactivé.",
        "Zmeniť pre celý počítač…": "Modifier pour tout l’ordinateur…",
        "Žiadny používateľ tohto počítača si heslo k serveru neuloží ani nepoužije z peňaženky – appka sa bude pýtať zakaždým. Zrušiť to môže len správca.": "Aucun utilisateur de cet ordinateur n’enregistrera ni n’utilisera de mot de passe de serveur depuis le portefeuille – l’app le demandera à chaque fois. Seul un administrateur peut annuler cela.",
        "Zatvorením okna appku ukončiť (nebeží na pozadí)": "Quitter l’app à la fermeture de la fenêtre (pas d’exécution en arrière-plan)",
        "Naplánované prenosy sa spúšťajú, len kým appka beží.": "Les transferts planifiés ne démarrent que tant que l’app est ouverte.",
        "Rsync Commander beží aj na pozadí": "Rsync Commander continue en arrière-plan",
        "Po zatvorení okna appka nekončí – ostane ikona v menu lište vpravo hore, kde vidno aj priebeh prenosov. Na Macu s výrezom displeja môže byť ikona schovaná za výrezom, keď je v lište veľa ikon.": "Fermer la fenêtre ne quitte pas l’app – une icône reste dans la barre des menus en haut à droite, qui affiche aussi la progression des transferts. Sur un Mac à encoche, l’icône peut être cachée derrière l’encoche si la barre est pleine.",
        "Po zatvorení okna appka nekončí – ostane v Docku a priebeh prenosov ukazuje okno Prenosy.": "Fermer la fenêtre ne quitte pas l’app – elle reste dans le Dock et la fenêtre Transferts affiche la progression.",
        "Naplánované prenosy sa spúšťajú, len kým appka beží. Okno znova otvoríte opätovným spustením appky. Zmeniť sa to dá kedykoľvek v Nastavenia → Všeobecné.": "Les transferts planifiés ne démarrent que tant que l’app est ouverte. Relancez l’app pour rouvrir la fenêtre. Modifiable à tout moment dans Réglages → Général.",
        "Nechať bežať na pozadí": "Continuer en arrière-plan",
        "Ukončiť pri zatvorení okna": "Quitter à la fermeture de la fenêtre",
        "Vzhľad": "Apparence",
        "Súbory a prenosy": "Fichiers et transferts",
        "Súbory": "Fichiers",
        "Bezpečnosť": "Sécurité",
        "Terminál": "Terminal",
        "Základ": "Essentiel",
        "Pri mazaní ponúkať aj „Prepísať a zmazať“": "Lors de la suppression, proposer aussi « Écraser et supprimer »",
        "Súbor sa pred zmazaním prepíše náhodnými dátami, takže ho bežné záchranné programy neobnovia. Určené pre USB kľúče a pamäťové karty; na SSD to nie je spoľahlivé.": "Le fichier est écrasé par des données aléatoires avant d’être supprimé, si bien que les logiciels de récupération courants ne peuvent pas le restaurer. Prévu pour les clés USB et les cartes mémoire ; sur un SSD ce n’est pas fiable.",
    ]
    static let es: [String: String] = [
        "\n\nNa niektorých diskoch Kôš nie je – skúste Zmazať natrvalo.": "\n\nAlgunos volúmenes no tienen Papelera; prueba Eliminar permanentemente.",
        "\n\nNa serveri Kôš nie je – zmazanie sa nedá vrátiť.": "\n\nEn el servidor no hay Papelera; la eliminación no se puede deshacer.",
        "\n\nPriečinky sa zmažú aj s celým obsahom.": "\n\nLas carpetas se eliminan junto con todo su contenido.",
        "\n\nZ Koša sa dajú položky obnoviť, zmazanie natrvalo sa vrátiť nedá.": "\n\nLos ítems se pueden restaurar desde la Papelera; la eliminación permanente no se puede deshacer.",
        "\n\nZdroj sa zmaže hneď po úspešnom prenose.": "\n\nEl origen se elimina justo después de una transferencia correcta.",
        "\n=== Prenos cez SSH (bez rsyncu) ===\n": "\n=== Transferencia por SSH (sin rsync) ===\n",
        "\nOverenie: zdroj a cieľ sa zhodujú.\n": "\nVerificación: el origen y el destino coinciden.\n",
        "\nPrenesené: %@\n": "\nTransferido: %@\n",
        "\n[pokračujem]\n": "\n[reanudado]\n",
        "\n[pozastavené]\n": "\n[en pausa]\n",
        "\n[zmena limitu rýchlosti: %@]\n": "\n[límite de velocidad cambiado: %@]\n",
        "\n… a ďalších %@": "\n… y %@ más",
        "\n→ %@\n\nUloží sa aj aktuálne nastavenie volieb pod panelmi. Úlohu potom spustíte z menu Úlohy.": "\n→ %@\n\nTambién se guardan las opciones actuales bajo los paneles. Ejecuta la tarea más tarde desde el menú Tareas.",
        " (nanečisto)": " (simulación)",
        " · nerozhodnuté: %@": " · sin decidir: %@",
        " – zdroj ostal nedotknutý": " – el origen no se ha modificado",
        "%@\n\n%@\n\nSúbor ostáva otvorený v editore – po ďalšom uložení sa nahrávanie skúsi znova.": "%@\n\n%@\n\nEl archivo sigue abierto en el editor; la subida se reintentará tras el siguiente guardado.",
        "%@\n\nNajčastejšie ho ešte používa iná aplikácia alebo prebiehajúci prenos.": "%@\n\nNormalmente otra aplicación o una transferencia en curso lo está usando.",
        "%@\n\nUž prenesené súbory ostanú na mieste. Keď ten istý prenos spustíte znova, rsync preskočí hotové súbory a naviaže tam, kde skončil.": "%@\n\nLos archivos ya transferidos se conservan. Si vuelves a iniciar la misma transferencia, rsync omite los archivos terminados y continúa donde lo dejó.",
        "%@ (predvolená)": "%@ (predeterminado)",
        "%@ h %@ min": "%@ h %@ min",
        "%@ min %@ s": "%@ min %@ s",
        "%@ nevie prevziať otázku z odkazu.": "%@ no puede recibir una pregunta desde un enlace.",
        "%@ nie je nainštalovaný. Návod: %@": "%@ no está instalado. Cómo instalarlo: %@",
        "%@ sa na serveri počítať nedá – zvoľte SHA-256, SHA-1, MD5 alebo SHA-512.": "%@ no se puede calcular en un servidor; elige SHA-256, SHA-1, MD5 o SHA-512.",
        "%@ × %@": "%@ × %@",
        "%@ – rsync vie len SSH/SFTP": "%@ – rsync solo funciona por SSH/SFTP",
        "%@: kľúč je vo formáte PuTTY (.ppk), ktorý ssh nevie čítať – treba ho previesť": "%@: la clave está en formato PuTTY (.ppk), que ssh no puede leer; hay que convertirla",
        "%@: kľúčový súbor sa nenašiel (%@)": "%@: no se encuentra el archivo de clave (%@)",
        "%@: otvorené v editore. Po každom uložení sa nahrá späť na server.": "%@: abierto en el editor. Se vuelve a subir al servidor cada vez que lo guardes.",
        "(Odpoveď je skrátená – dosiahla najväčšiu dĺžku.)": "(La respuesta está cortada: alcanzó la longitud máxima.)",
        "(bez otázky)": "(sin pregunta)",
        "(treba LibreOffice)": "(requiere LibreOffice)",
        "(vypýta si heslo k Macu; inštalácia môže trvať niekoľko minút)": "(pide la contraseña del Mac; la instalación puede tardar unos minutos)",
        "(výpis je skrátený)": "(salida truncada)",
        "/cesta alebo user@server:/cesta": "/ruta o usuario@servidor:/ruta",
        "/var/www  (prázdne = domovský priečinok)": "/var/www  (vacío = carpeta de inicio)",
        "0 = bez limitu. Dá sa zmeniť aj počas prenosu z ikony v menu lište.": "0 = ilimitado. También se puede cambiar durante una transferencia desde el icono de la barra de menús.",
        "7-Zip nie je nainštalovaný.": "7-Zip no está instalado.",
        "AI agent pracuje priamo so súbormi v priečinku: vie ich čítať, upravovať, premenovať či triediť – na všetko sa najprv opýta. Spustí sa v Termináli cez pravý klik → AI → Otvoriť AI agenta v tomto priečinku (alebo Nástroje → Otvoriť AI agenta v tomto priečinku). Inštaluje sa raz podľa návodu na odkaze; Claude Code vyžaduje predplatné Claude alebo účet API.": "Un agente de IA trabaja directamente con los archivos de la carpeta: puede leerlos, editarlos, renombrarlos u ordenarlos, y pregunta antes de hacer nada. Se inicia en Terminal con clic derecho → IA → Abrir agente de IA en esta carpeta (o Herramientas → Abrir agente de IA en esta carpeta). Instálalo una vez siguiendo el enlace; Claude Code requiere una suscripción a Claude o una cuenta de API.",
        "AI agent sa spúšťa v priečinku na tomto počítači": "El agente de IA se ejecuta en una carpeta de este ordenador",
        "AI agent v Termináli": "Agente de IA en Terminal",
        "AI funguje so súbormi na tomto počítači": "La IA trabaja con archivos de este ordenador",
        "AI odmietla na túto otázku odpovedať.": "La IA se negó a responder a esta solicitud.",
        "AI prečíta textové súbory (do 200 kB), obrázky (zmenšené) a PDF a navrhne názvy. Priečinky, odkazy a iné súbory sa neodošlú. Nič sa nepremenuje, kým to nepotvrdíte.": "La IA lee archivos de texto (hasta 200 kB), imágenes (reducidas) y PDF y propone nombres. No se envían carpetas, enlaces ni otros archivos. No se renombra nada hasta que lo confirme.",
        "AI s kľúčom": "IA con clave",
        "AI s vlastným kľúčom": "IA con tu propia clave",
        "AI v prehliadači": "IA en el navegador",
        "AI vrátila prázdnu odpoveď.": "La IA devolvió una respuesta vacía.",
        "AI číta len súbory na tomto počítači.": "La IA solo lee archivos de este ordenador.",
        "AI číta súbory %@–%@ z %@…": "La IA está leyendo los archivos %@–%@ de %@…",
        "AI:": "IA:",
        "Adresa servera musí začínať https:// (http:// len pre tento počítač alebo miestnu sieť).": "La dirección del servidor debe empezar por https:// (http:// solo para este ordenador o la red local).",
        "Adresa „%@“ sa nenašla.": "No se ha encontrado la dirección “%@”.",
        "Adresa:": "Dirección:",
        "Agent:": "Agente:",
        "Aj všetko v označených priečinkoch": "También todo dentro de las carpetas seleccionadas",
        "Ak sa súbor dostane do cudzích rúk, také heslo sa dá uhádnuť skúšaním. Bezpečnejšie je aspoň 12 znakov s malými aj veľkými písmenami, číslicami a inými znakmi, alebo niekoľko náhodných slov za sebou.": "Si el archivo cae en malas manos, una contraseña así se puede adivinar probando. Es más seguro usar al menos 12 caracteres con minúsculas, mayúsculas, dígitos y otros caracteres, o varias palabras aleatorias seguidas.",
        "Ako na to: označte súbory → pravý klik → AI → Spýtať sa AI… Vyberte hotovú otázku (zhrnutie, preklad, kontrola chýb, popis obrázka …) alebo napíšte vlastnú. Prihlásiť sa treba v prehliadači, ako pri bežnom používaní služby.": "Cómo: selecciona archivos → clic derecho → IA → Preguntar a la IA… Elige una pregunta predefinida (resumen, traducción, corrección, describir una imagen …) o escribe la tuya. Inicia sesión en el servicio en tu navegador como siempre.",
        "Aktualizácie sa nepodarilo skontrolovať": "No se han podido buscar actualizaciones",
        "Algoritmus:": "Algoritmo:",
        "Appka Claude": "App Claude",
        "Appka Claude sa nenašla.": "No se ha encontrado la app Claude.",
        "Appka funguje aj bez označených nástrojov, len niektoré funkcie budú obmedzené. Príkazy spustite v Termináli a potom dajte Skontrolovať znova.": "La app también funciona sin las herramientas marcadas, solo que algunas funciones estarán limitadas. Ejecuta los comandos en Terminal y luego elige Comprobar de nuevo.",
        "Archív": "Archivo comprimido",
        "Archív %@ sa nepodarilo vytvoriť.": "No se ha podido crear el archivo comprimido %@.",
        "Archív je len na čítanie": "Los archivos comprimidos son de solo lectura",
        "Archív je len na čítanie – položky skopírujete von cez F5": "Los archivos comprimidos son de solo lectura; copia los ítems fuera con F5",
        "Archív je len na čítanie – vložiť sa doň nedá": "Los archivos comprimidos son de solo lectura; no se puede pegar en ellos",
        "Archív sa nedá prečítať.": "No se puede leer el archivo comprimido.",
        "Archívny režim (-a)": "Modo archivo (-a)",
        "Aspoň jeden súbor z každej skupiny musí ostať. Odznačte ho a skúste znova.": "Debe quedar al menos un archivo de cada grupo. Desmárcalo y vuelve a intentarlo.",
        "Atribúty sa menia na tomto počítači": "Los atributos se cambian en este ordenador",
        "Bez farby": "Sin color",
        "Bez limitu": "Sin límite",
        "Bez tejto voľby sa súbory porovnávajú podľa veľkosti a času zmeny.": "Sin esta opción, los archivos se comparan por tamaño y fecha de modificación.",
        "Bez zmeny": "Sin cambios",
        "Bežná kvalita, rozdiel pri pozeraní takmer nevidno.": "Calidad normal; la diferencia apenas se nota.",
        "Bežný vzhľad macOS": "Aspecto estándar de macOS",
        "Cez SSH sa dá kopírovať len medzi týmto počítačom a serverom.": "Por SSH solo se puede copiar entre este ordenador y un servidor.",
        "Cez SSH sa dá naraz kopírovať len z jedného servera.": "Por SSH solo se puede copiar desde un servidor a la vez.",
        "Chýba priečinok": "Falta la carpeta",
        "Ciele posledných prenosov v ponuke s obľúbenými nad panelom. Nezobrazovať: appka si ich ani nepamätá.": "Destinos de las transferencias recientes en el menú de favoritos sobre el panel. No mostrar: la app no los recuerda en absoluto.",
        "Cieľ je vnútri zdroja": "El destino está dentro del origen",
        "Cieľ: %@\n\n": "Destino: %@\n\n",
        "Cieľový priečinok leží v jednej z označených položiek.": "La carpeta de destino está dentro de uno de los ítems seleccionados.",
        "Cieľový priečinok leží v jednej z prenášaných položiek.": "La carpeta de destino está dentro de uno de los ítems transferidos.",
        "Claude otvárať v appke Claude (ak je nainštalovaná)": "Abrir Claude en la app Claude (si está instalada)",
        "Cloudové úložiská": "Almacenamiento en la nube",
        "Disk sa nepodarilo vysunúť": "No se ha podido expulsar el volumen",
        "Disk sa nepodarilo vysunúť: %@": "No se ha podido expulsar el volumen: %@",
        "Disky": "Discos",
        "Do archívu sa nedá kopírovať a položky sa z neho nedajú presunúť – dajú sa len skopírovať von.": "No se puede copiar dentro de un archivo comprimido ni mover ítems fuera de él; solo se pueden copiar fuera.",
        "Do koša sa nepodarilo presunúť: %@": "No se ha podido mover a la Papelera: %@",
        "Do obľúbených sa dajú pridať len priečinky": "Solo se pueden añadir carpetas a Favoritos",
        "Do súboru pôjdu obľúbené priečinky a servery s názvami, farbami, ikonami, portmi a cestami ku kľúčom. Súbor sa zašifruje heslom, ktoré si teraz zvolíte – pri importe ho bude treba zadať.": "El archivo contendrá tus carpetas y servidores favoritos con sus nombres, colores, iconos, puertos y rutas de archivos de clave. Se cifra con la contraseña que elijas ahora; la necesitarás para importarlo.",
        "Do „%@“ sa zrkadlí %@. V rovnomenných priečinkoch v cieli sa ZMAŽE všetko, čo nie je v zdroji. Nedá sa to vrátiť.": "%2$@ se reflejará en “%1$@”. En las carpetas del mismo nombre del destino se ELIMINARÁ todo lo que no esté en el origen. Esto no se puede deshacer.",
        "Dokumenty": "Documentos",
        "Dokumentácia": "Documentación",
        "Domov": "Inicio",
        "Doplniť nulu pred jednociferné číslo": "Rellenar con un cero los números de una cifra",
        "Duplicity sa hľadajú na tomto počítači": "Los duplicados se buscan en este ordenador",
        "Dvojpanelový správca súborov nad rsyncom": "Gestor de archivos de dos paneles sobre rsync",
        "Dátum zmeny:": "Fecha de modificación:",
        "Dôverovať tomuto serveru?": "¿Confiar en este servidor?",
        "Export je poškodený alebo ho vytvorila novšia verzia appky.": "La exportación está dañada o la creó una versión más reciente de la app.",
        "Export sa nepodaril": "La exportación ha fallado",
        "Exportovať": "Exportar",
        "Exportovať obľúbené": "Exportar favoritos",
        "Exportovať…": "Exportar…",
        "FOTKA.JPG → fotka.jpg": "PHOTO.JPG → photo.jpg",
        "Farba:": "Color:",
        "Fialová": "Morado",
        "Filtrovať": "Filtrar",
        "Filtrovať názvy": "Filtrar nombres",
        "Filtrovať názvy v tomto priečinku": "Filtrar nombres en esta carpeta",
        "Filtrovať názvy v tomto priečinku (⌘F)": "Filtrar nombres en esta carpeta (⌘F)",
        "Finder pripája disk – po pripojení ho nájdete v ponuke Disky.": "Finder está montando el volumen; una vez conectado lo encontrarás en Volúmenes.",
        "Formát:": "Formato:",
        "GitHub neodpovedal. Skúste to neskôr alebo si pozrite stránku vydaní.": "GitHub no ha respondido. Vuelve a intentarlo más tarde o consulta la página de versiones.",
        "Heslo alebo kód musí mať aspoň %@ znakov.": "La contraseña o el código debe tener al menos %@ caracteres.",
        "Heslo je príliš krátke": "La contraseña es demasiado corta",
        "Heslo je slabé": "La contraseña es débil",
        "Heslo k serveru uložené v Kľúčenke appka použije až po potvrdení odtlačkom alebo heslom k Macu – pri každom novom spojení so serverom. Chráni pred tým, kto si sadne k odomknutému Macu.": "Una contraseña de servidor guardada en el llavero solo se usa tras confirmar con tu huella o la contraseña del Mac, en cada nueva conexión al servidor. Protege frente a alguien que se siente ante tu Mac desbloqueado.",
        "Heslo k súboru": "Contraseña del archivo",
        "Heslo ku kľúču": "Frase de contraseña de la clave",
        "Heslo pre %@": "Contraseña de %@",
        "Heslá sa nezhodujú": "Las contraseñas no coinciden",
        "Heslá uložené do Kľúčenky: %@": "Contraseñas guardadas en el llavero: %@",
        "Homebrew nie je nainštalovaný. Spúšťam oficiálny inštalátor z https://brew.sh": "Homebrew no está instalado. Ejecutando el instalador oficial de https://brew.sh",
        "Homebrew sa nepodarilo nájsť.": "No se ha encontrado Homebrew.",
        "Hotovo": "Hecho",
        "Hotovo. Na porovnanie vložte očakávaný súčet.": "Hecho. Pega la suma de comprobación esperada para compararla.",
        "Hotovo. Vráťte sa do Rsync Commandera – nový rsync si nájde sám.": "Hecho. Vuelve a Rsync Commander; encontrará el nuevo rsync por sí solo.",
        "Hotová otázka…": "Pregunta predefinida…",
        "Hromadne premenovať…": "Renombrado por lotes…",
        "Hromadné premenovanie (%@)": "Renombrado por lotes (%@)",
        "Hľadať duplicity": "Buscar duplicados",
        "Hľadať duplicity…": "Buscar duplicados…",
        "Hľadať na VirusTotal": "Consultar en VirusTotal",
        "Hľadať súbory": "Buscar archivos",
        "Hľadať súbory…": "Buscar archivos…",
        "Hľadať:": "Buscar:",
        "Hľadám v obsahu súborov…": "Buscando en el contenido de los archivos…",
        "Hľadám…": "Buscando…",
        "IMG_4821.jpg → Dovolenka 01.jpg": "IMG_4821.jpg → Vacaciones 01.jpg",
        "IMG_4821.jpg → Foto 4821.jpg": "IMG_4821.jpg → Foto 4821.jpg",
        "Ikona:": "Icono:",
        "Import je hotový": "Importación terminada",
        "Import z FileZilly dokončený": "Importación de FileZilla terminada",
        "Importovať": "Importar",
        "Importovať aj uložené heslá do Kľúčenky macOS": "Importar también las contraseñas guardadas al llavero de macOS",
        "Importovať miesta z FileZilly?": "¿Importar sitios desde FileZilla?",
        "Importovať obľúbené?": "¿Importar favoritos?",
        "Importovať z FileZilly…": "Importar desde FileZilla…",
        "Importovať…": "Importar…",
        "Iná aplikácia…": "Otra aplicación…",
        "Inštalácia Homebrew zlyhala alebo bola prerušená.": "La instalación de Homebrew ha fallado o se ha interrumpido.",
        "Inštalácia rsyncu zlyhala. Návod: https://github.com/Lacike007/rsync-commander": "La instalación de rsync ha fallado. Guía: https://github.com/Lacike007/rsync-commander",
        "Jantárový terminál": "Terminal ámbar",
        "Je dostupná verzia %@": "Está disponible la versión %@",
        "Jeden súbor je začiatkom druhého, druhý je dlhší.": "Un archivo es el principio del otro; el otro es más largo.",
        "Kde získať kľúč": "Dónde obtener una clave",
        "Kliknite na ikonu v palete alebo napíšte vlastný znak (⌃⌘medzerník otvorí všetky emoji). Prázdne pole = pôvodná ikona.": "Haz clic en un icono de la paleta o escribe tu propio carácter (⌃⌘Espacio abre todos los emojis). Vacío = icono predeterminado.",
        "Kliknutím otočíte smer prenosu": "Haz clic para invertir la dirección de la transferencia",
        "Kompresia (-z)": "Compresión (-z)",
        "Kontrolné súčty": "Sumas de comprobación",
        "Kontrolné súčty všetkých súborov sedia.\n\n%@": "Las sumas de comprobación de todos los archivos coinciden.\n\n%@",
        "Kontrolné súčty…": "Sumas de comprobación…",
        "Kontrolný súčet": "Suma de comprobación",
        "Kontrolujem, čo už v cieli je…": "Comprobando lo que ya hay en el destino…",
        "Konvertovať": "Convertir",
        "Konvertovať obrázky (%@)": "Convertir imágenes (%@)",
        "Konvertovať obrázky (%@)…": "Convertir imágenes (%@)…",
        "Konvertovať obrázok": "Convertir imagen",
        "Konvertovať obrázok…": "Convertir imagen…",
        "Kopírovať": "Copiar",
        "Kopírovať cez SSH": "Copiar por SSH",
        "Krátky číselný kód sa dá uhádnuť skúšaním. Ak súbor pôjde cez internet alebo budú v ňom heslá k serverom, použite dlhšie heslo.": "Un código numérico corto se puede adivinar probando. Si el archivo viaja por internet o contiene contraseñas de servidor, usa una contraseña más larga.",
        "Ktoré súbory porovnať?": "¿Qué archivos comparar?",
        "Kurzor:": "Cursor:",
        "Kvalita:": "Calidad:",
        "Kľúč je vo formáte PuTTY (.ppk)": "La clave está en formato PuTTY (.ppk)",
        "Kľúč nebol prijatý (%@). Skontrolujte ho v Nastaveniach → AI s kľúčom.": "La clave no fue aceptada (%@). Revísala en Ajustes → IA con clave.",
        "Kľúč netreba (len ak ho server vyžaduje).": "No hace falta clave (solo si el servidor la exige).",
        "Kľúč sa nepodarilo uložiť do Kľúčenky.": "No se pudo guardar la clave en el Llavero.",
        "Kľúč servera sa nezhoduje s tým, ktorý si ssh zapamätalo. Ak ste server nepreinštalovali ani nemenili, môže ísť o podvrhnutý server – nepripájajte sa, kým to neoveríte.": "La clave del servidor no coincide con la que ssh recordaba. Si no has reinstalado ni cambiado el servidor, podría ser un impostor: no te conectes hasta comprobarlo.",
        "Kľúč zatiaľ nie je uložený.": "Todavía no hay ninguna clave guardada.",
        "Kľúč:": "Clave:",
        "Kľúčový súbor sa nenašiel": "No se encuentra el archivo de clave",
        "Kľúčový súbor:": "Archivo de clave:",
        "Len na čítanie:": "Solo lectura:",
        "Licencia MIT": "Licencia MIT",
        "Limit": "Límite",
        "Limit rýchlosti": "Límite de velocidad",
        "Maska názvu:": "Máscara de nombre:",
        "Mazanie zdroja": "Eliminando el origen",
        "Mažem %@…": "Eliminando %@…",
        "Medzerník označí alebo odznačí vybrané riadky. Klik na šípku otočí smer. Nič sa nemaže.": "Espacio marca o desmarca las filas seleccionadas. Haz clic en una flecha para invertir la dirección. No se elimina nada.",
        "Medzi dvoma servermi sa porovnávať nedá": "No se puede comparar entre dos servidores",
        "Medzi dvoma servermi sa prenášať nedá": "No se puede transferir entre dos servidores",
        "Mení sa len položka v obľúbených, nie priečinok na disku.": "Solo cambia el elemento en Favoritos, no la carpeta del disco.",
        "Menší súbor, môže byť vidieť straty.": "Archivo más pequeño; la pérdida puede notarse.",
        "Miesta typu SFTP sa pridajú do obľúbených aj s portom, používateľom, kľúčovým súborom a priečinkom. Miesta typu FTP rsync nepodporuje, tie sa preskočia. Vo FileZille sa nič nezmení.": "Los sitios SFTP se añaden a Favoritos junto con su puerto, usuario, archivo de clave y carpeta. rsync no admite sitios FTP, así que se omiten. En FileZilla no cambia nada.",
        "Model alebo adresa sa nenašli (404). Skontrolujte model v Nastaveniach.": "No se encontró el modelo o la dirección (404). Revise el modelo en Ajustes.",
        "Model:": "Modelo:",
        "Modelov: %@. Vyberte jeden zo zoznamu.": "Modelos: %@. Elige uno de la lista.",
        "Modrá": "Azul",
        "Moj.novy_subor.txt → Moj novy subor.txt": "My.new_file.txt → My new file.txt",
        "Máte najnovšiu verziu": "Tienes la última versión",
        "Máte verziu %@. Appka nič nesťahuje sama – otvorí stránku vydania v prehliadači, kde nájdete zip aj jeho kontrolný súčet.": "Tienes la versión %@. La app no descarga nada por sí sola: abre la página de la versión en tu navegador, donde encontrarás el zip y su suma de comprobación.",
        "Môj príklad: dátum na začiatok": "Mi ejemplo: fecha primero",
        "Na nahranie firmvéru alebo konfigurácie do switcha, routera, telefónu a pod. a na stiahnutie súboru z neho. TFTP nemá heslo ani šifrovanie – používajte ho len v miestnej sieti.": "Para subir firmware o una configuración a un switch, router, teléfono, etc., y descargar un archivo de él. TFTP no tiene contraseña ni cifrado: úsalo solo en tu red local.",
        "Na premenovanie označte v aktívnom paneli práve jednu položku.": "Para renombrar, selecciona exactamente un ítem en el panel activo.",
        "Na prevod dokumentov do PDF treba LibreOffice. Stiahnete ho zo stránky libreoffice.org alebo nainštalujete príkazom:\n\nbrew install --cask libreoffice": "Convertir documentos a PDF requiere LibreOffice. Descárgalo de libreoffice.org o instálalo con:\n\nbrew install --cask libreoffice",
        "Na serveri ho spustíte sami v Termináli (Nástroje → Otvoriť Terminál v tomto priečinku), ak je tam nainštalovaný.": "En un servidor, inícialo tú mismo en Terminal (Herramientas → Abrir Terminal en esta carpeta) si está instalado allí.",
        "Na serveri je to odkaz alebo zvláštny súbor, nie obyčajný súbor.": "En el servidor es un enlace o un archivo especial, no un archivo normal.",
        "Na serveri nie je nainštalovaný rsync. Priečinky sa dajú prehliadať aj bez neho, ale na kopírovanie ho treba nainštalovať aj na server (napr. sudo apt install rsync).": "rsync no está instalado en el servidor. Las carpetas se pueden explorar sin él, pero para copiar también hace falta rsync en el servidor (p. ej., sudo apt install rsync).",
        "Na serveri sa počítajú len súbory": "En un servidor solo se comprueban archivos",
        "Na serveri „%@“ nie je rsync": "rsync no está instalado en “%@”",
        "Na tomto serveri sa súčty počítať nedajú": "En este servidor no se pueden calcular sumas de verificación",
        "Nabudúce sa nepýtať": "No volver a preguntar",
        "Nahradiť:": "Reemplazar:",
        "Nahrávam %@ na server…": "Subiendo %@ al servidor…",
        "Nainštalovať": "Instalar",
        "Nainštalovať novší rsync…": "Instalar un rsync más reciente…",
        "Najprv skúška nanečisto": "Simulación primero",
        "Najprv vyberte model.": "Elige primero un modelo.",
        "Najviac %@ px na dlhšej strane": "Como máximo %@ px en el lado más largo",
        "Nanečisto: nič sa neprenieslo.\n": "Simulación: no se ha transferido nada.\n",
        "Naposledy použité ciele": "Destinos recientes",
        "Naposledy použité ciele:": "Destinos recientes:",
        "Napríklad firemný ChatGPT alebo iná služba na vlastnej adrese (len https). {prompt} sa nahradí otázkou; bez neho sa otázka dá do schránky.": "Por ejemplo, un ChatGPT de empresa u otro servicio en tu propia dirección (solo https). {prompt} se sustituye por la pregunta; sin él, la pregunta va al portapapeles.",
        "Napíšte to isté heslo do oboch polí.": "Escribe la misma contraseña en ambos campos.",
        "Napíšte, čo hľadáte, a stlačte Enter.": "Escribe lo que buscas y pulsa Intro.",
        "Naraz sa dajú prenášať položky z jedného archívu.": "Los ítems se pueden transferir desde un solo archivo comprimido a la vez.",
        "Naraz sa dajú prenášať položky z tohto Macu alebo z jedného servera.": "Puedes transferir ítems desde este Mac o desde un solo servidor a la vez.",
        "Naraz sa dá otvoriť najviac 10 súborov.": "Se pueden abrir como máximo 10 archivos a la vez.",
        "Nasledujúci priečinok": "Carpeta siguiente",
        "Nastavenia": "Ajustes",
        "Nastavenia AI…": "Ajustes de IA…",
        "Nastavenia…": "Ajustes…",
        "Nastavenie sa nepodarilo zmeniť": "No se ha podido cambiar el ajuste",
        "Nastaviť na:": "Establecer en:",
        "Naviazať na čiastočné súbory (--partial)": "Reanudar archivos parciales (--partial)",
        "Navrhni výstižnejšie názvy týchto súborov.": "Sugiere nombres más adecuados para estos archivos.",
        "Navrhnúť názvy cez AI": "Proponer nombres con IA",
        "Navrhnúť názvy cez AI…": "Proponer nombres con IA…",
        "Načíta súbor so súčtami (SHA256SUMS, súbor.iso.sha256 …) a overí súbory v ňom uvedené": "Lee un archivo de sumas de comprobación (SHA256SUMS, file.iso.sha256 …) y verifica los archivos que contiene",
        "Načítavam…": "Cargando…",
        "Načítať zoznam": "Cargar lista",
        "Našiel sa len rsync vstavaný v macOS (%@). Appka s ním funguje, ale nevie ukázať celkové percentá ani zostávajúci čas – priebeh je len orientačný.": "Solo se ha encontrado el rsync integrado en macOS (%@). La app funciona con él, pero no puede mostrar el porcentaje total ni el tiempo restante; el progreso es solo aproximado.",
        "Neboli vybrané žiadne súbory.": "No se ha seleccionado ningún archivo.",
        "Nechať bežať": "Seguir ejecutando",
        "Nechať z názvu len číslo": "Conservar solo el número del nombre",
        "Nedá sa otvoriť: %@": "No se puede abrir: %@",
        "Nemeniť": "No cambiar",
        "Neodošle sa: %@%@": "No se envía: %@%@",
        "Neplatná adresa": "Dirección no válida",
        "Neplatná adresa servera": "Dirección de servidor no válida",
        "Neplatný názov": "Nombre no válido",
        "Neplatný port": "Puerto no válido",
        "Neplatný server alebo používateľ": "Servidor o usuario no válido",
        "Nepodarilo sa pripojiť k serveru %@": "No se ha podido conectar al servidor %@",
        "Nepodarilo sa.": "No se pudo.",
        "Neproporcionálne písmo (ako v DOS-e)": "Fuente monoespaciada (como en DOS)",
        "Neskôr": "Más tarde",
        "Nesprávne heslo": "Contraseña incorrecta",
        "Nezobrazovať": "No mostrar",
        "Nie je nainštalovaný.": "No instalado.",
        "Nie je nič označené": "No hay nada seleccionado",
        "Nie je tu žiadny priečinok na spočítanie": "Aquí no hay ninguna carpeta que calcular",
        "Nie je čo spojiť.": "No hay nada que combinar.",
        "Nie je čo zbaliť.": "No hay nada que comprimir.",
        "Nie sú označené žiadne súbory": "No hay archivos seleccionados",
        "Niektoré položky sa nepodarilo zmazať": "Algunos ítems no se han podido eliminar",
        "Niektorý z nových názvov už v priečinku existuje.": "Uno de los nombres nuevos ya existe en la carpeta.",
        "Nič nekopíruje. Porovná zdroj s cieľom podľa kontrolných súčtov a vypíše rozdiely.": "No copia nada. Compara el origen con el destino mediante suma de comprobación y enumera las diferencias.",
        "Nič sa nenašlo.": "No se ha encontrado nada.",
        "Nič sa nezmení, iba sa vypíše, čo by sa stalo.": "No se cambia nada; solo enumera lo que ocurriría.",
        "Norton / Volkov Commander": "Norton / Volkov Commander",
        "Nová karta": "Nueva pestaña",
        "Nové súbory vzniknú vedľa originálov, originály ostanú.": "Los archivos nuevos se crean junto a los originales; los originales se conservan.",
        "Nový názov": "Nombre nuevo",
        "Nový prenos počká, kým dobehne ten, čo práve beží. Čakajúci sa dá spustiť hneď z okna Prenosy.": "Una transferencia nueva espera a que termine la que está en curso. Una transferencia en espera se puede iniciar de inmediato desde la ventana Transferencias.",
        "Nový priečinok": "Nueva carpeta",
        "Nový priečinok  F7": "Nueva carpeta  F7",
        "Náhľad": "Vista previa",
        "Náhľad priebehu – Ctrl+C alebo zatvorenie okna prenos NEPRERUŠÍ (prenos zrušíte z ikony v menu lište).": "Vista del progreso: Ctrl+C o cerrar esta ventana NO detiene la transferencia (cancélala desde el icono de la barra de menús).",
        "Nájde počítače v miestnej sieti, ktoré ohlasujú SSH alebo zdieľanie súborov (Bonjour / mDNS)": "Busca ordenadores de la red local que anuncian SSH o compartición de archivos (Bonjour / mDNS)",
        "Nájdené: %@": "Encontrados: %@",
        "Nájdených rozdielov: %@": "Diferencias encontradas: %@",
        "Nástroje": "Herramientas",
        "Návod (otvorí sa v prehliadači)": "Guía práctica (se abre en el navegador)",
        "Návod na inštaláciu": "Guía de instalación",
        "Návod…": "Guía práctica…",
        "Názov": "Nombre",
        "Názov [C]": "Nombre [C]",
        "Názov je už použitý": "El nombre ya está en uso",
        "Názov nesmie obsahovať lomku.": "El nombre no puede contener una barra.",
        "Názov servera sa nedá nájsť – skontrolujte, či je napísaný správne.": "No se encuentra el nombre del servidor; comprueba que esté bien escrito.",
        "Názov v obľúbených (nepovinné)": "Nombre en Favoritos (opcional)",
        "Názov v zariadení:": "Nombre en el dispositivo:",
        "Názov:": "Nombre:",
        "Názvy s problémom: %@ – upravte pravidlá.": "Nombres con problemas: %@; ajusta las reglas.",
        "O aplikácii Rsync Commander": "Acerca de Rsync Commander",
        "O úroveň vyššie": "Subir un nivel",
        "O úroveň vyššie (⌫)": "Subir un nivel (⌫)",
        "Oba panely ukazujú ten istý priečinok": "Ambos paneles muestran la misma carpeta",
        "Obnoviť": "Actualizar",
        "Obnoviť oba panely (⌘R)": "Actualizar ambos paneles (⌘R)",
        "Obnoviť predvolené": "Restaurar valores predeterminados",
        "Obnoviť predvolené obľúbené?": "¿Restaurar los favoritos predeterminados?",
        "Obnoviť predvolené…": "Restaurar valores predeterminados…",
        "Obsah označených súborov sa odošle do %@; AI navrhne názvy a vy ich v tabuľke skontrolujete.": "El contenido de los archivos seleccionados se envía a %@; la IA propone nombres y tú los revisas en la tabla.",
        "Obsah priečinka %@": "Contenido de %@",
        "Obľúbené": "Favoritos",
        "Obľúbené priečinky a disky": "Carpetas y volúmenes favoritos",
        "Obľúbené sú exportované": "Favoritos exportados",
        "Odoberie položku z obľúbených": "Quita el elemento de Favoritos",
        "Odobrané z obľúbených: %@": "Quitado de Favoritos: %@",
        "Odobrať": "Quitar",
        "Odobrať z obľúbených": "Quitar de Favoritos",
        "Odobrať z obľúbených (%@)": "Quitar de Favoritos (%@)",
        "Odobrať „%@“ z obľúbených": "Quitar “%@” de Favoritos",
        "Odosielam…": "Enviando…",
        "Odoslané:": "Enviado:",
        "Odoslať": "Enviar",
        "Odoslať na server": "Enviar al servidor",
        "Odoslať súbor do zariadenia": "Enviar un archivo al dispositivo",
        "Odošle sa len otázka do %@.": "Solo se envía la pregunta a %@.",
        "Odošle sa len text chyby do %@.": "Solo se envía el texto del error a %@.",
        "Odošle sa otázka a %@ súb. (%@) do %@.": "Se envían la pregunta y %@ archivo(s) (%@) a %@.",
        "Odošle sa: %@": "Se enviará: %@",
        "Odporúčame nainštalovať novší rsync": "Recomendamos instalar un rsync más reciente",
        "Odpoveď AI": "Respuesta de la IA",
        "Odpoveď priamo tu (API kľúč)…": "Respuesta directamente aquí (clave API)…",
        "Odpoveď sa ukáže v novom okne.": "La respuesta aparece en una ventana nueva.",
        "Odpoveď servera sa nedá prečítať.": "No se puede leer la respuesta del servidor.",
        "Odpoveď tu – %@ (API)": "Respuesta aquí – %@ (API)",
        "Odstrániť": "Quitar",
        "Odstrániť alebo nahradiť časť názvu": "Quitar o reemplazar parte del nombre",
        "Odstrániť zo zoznamu": "Quitar de la lista",
        "Okno": "Ventana",
        "Okno s panelmi": "Ventana de Commander",
        "Okno so zoznamom prenosov": "Ventana con la lista de transferencias",
        "Ollama: nainštalujte ju, stiahnite model (napr. ollama pull gemma3) a kliknite Načítať zoznam. Obrázky čítajú len modely, ktoré vedia pozerať (vision).": "Ollama: instálala, descarga un modelo (p. ej. ollama pull gemma3) y haz clic en Cargar lista. Solo los modelos de visión leen imágenes.",
        "Oranžová": "Naranja",
        "Otočiť doprava": "Girar a la derecha",
        "Otočiť doľava": "Girar a la izquierda",
        "Otvoriť": "Abrir",
        "Otvoriť %@": "Abrir %@",
        "Otvoriť AI agenta v tomto priečinku": "Abrir agente de IA en esta carpeta",
        "Otvoriť Terminál v tomto priečinku": "Abrir Terminal en esta carpeta",
        "Otvoriť log": "Abrir registro",
        "Otvoriť okno s panelmi…": "Abrir ventana de Commander…",
        "Otvoriť pomocou": "Abrir con",
        "Otvoriť priečinok s logmi": "Abrir carpeta de registros",
        "Otvoriť stránku vydania": "Abrir página de la versión",
        "Otvoriť stránku vydaní": "Abrir página de versiones",
        "Otvoriť v appke Claude": "Abrir en la app Claude",
        "Otvoriť v druhom paneli rovnaký priečinok ako v aktívnom": "Abrir la carpeta del panel activo en el otro panel",
        "Otvoriť v…": "Abrir en…",
        "Otvorte v paneli priečinok na disku alebo na serveri.": "Abre en el panel una carpeta en un disco o en un servidor.",
        "Otvorte v paneli priečinok na disku.": "Abre una carpeta de tu disco en el panel.",
        "Otvorí označený súbor v textovom editore. Súbor zo servera sa stiahne a po uložení nahrá späť.": "Abre el archivo seleccionado en un editor de texto. Un archivo de un servidor se descarga y se vuelve a subir tras cada guardado.",
        "Otvorí sa %@ s vašou otázkou aj obsahom súborov. Pred odoslaním ju ešte uvidíte a môžete upraviť.": "%@ se abre con tu pregunta y el contenido de los archivos. Lo verás y podrás editarlo antes de enviarlo.",
        "Otvorí sa %@ s vašou otázkou. Súbory budú v schránke – v okne AI ich vložte (⌘V) alebo ich tam pretiahnite z panela. Odošlete až vy.": "%@ se abre con tu pregunta. Los archivos estarán en el portapapeles: pégalos en la ventana de la IA (⌘V) o arrástralos allí desde el panel. El envío lo haces tú.",
        "Otvorí sa %@. Súbory budú v schránke – vložte ich (⌘V) alebo ich tam pretiahnite z panela.": "Se abre %@. Los archivos estarán en el portapapeles: pégalos (⌘V) o arrástralos allí desde el panel.",
        "Otvorí v prehliadači výsledok kontroly súboru podľa jeho súčtu. Súbor sa nikam neodosiela.": "Abre en el navegador el resultado del análisis de la suma de comprobación del archivo. El archivo en sí no se sube a ningún sitio.",
        "Otázka aj obsah súborov budú v schránke – v okne AI ich vložte (⌘V).": "La pregunta y el contenido de los archivos estarán en el portapapeles: pégalos en la ventana de la IA (⌘V).",
        "Otázka bude v schránke – vložte ju (⌘V) a súbory tam pretiahnite z panela.": "La pregunta estará en el portapapeles: pégala (⌘V) y arrastra allí los archivos desde el panel.",
        "Otázka je na odkaz pridlhá.": "La pregunta es demasiado larga para un enlace.",
        "Overenie je vypnuté – zdrojové súbory sa mažú hneď po prenesení.": "La verificación está desactivada: los archivos de origen se eliminan en cuanto se transfieren.",
        "Overiť": "Verificar",
        "Overiť kontrolné súčty…": "Verificar sumas de comprobación…",
        "Overiť obsah": "Verificar contenido",
        "Overiť podľa súboru…": "Verificar desde archivo…",
        "Overovanie": "Verificando",
        "Označené položky (%@) z %@": "Ítems seleccionados (%@) de %@",
        "Označené položky už v cieľovom priečinku sú. V druhom paneli otvorte iný priečinok.": "Los ítems seleccionados ya están en la carpeta de destino. Abre otra carpeta en el otro panel.",
        "Označených je viac položiek": "Hay más de un ítem seleccionado",
        "Označiť všetko": "Marcar todo",
        "Označiť všetky okrem najstaršieho": "Marcar todos menos el más antiguo",
        "Označte dva súbory v jednom paneli, alebo súbor v každom paneli (prípadne rovnomenný súbor v druhom paneli).": "Selecciona dos archivos en un panel, o un archivo en cada panel (o un archivo con el mismo nombre en el otro panel).",
        "Označte položky v aktívnom paneli – prenesú sa do priečinka v druhom paneli.": "Selecciona ítems en el panel activo; se transferirán a la carpeta del otro panel.",
        "Označte súbory alebo priečinky, ktorým chcete zmeniť dátum či atribúty.": "Selecciona los archivos o carpetas cuya fecha o atributos quieres cambiar.",
        "Označte súbory – priečinky na serveri sa neprechádzajú.": "Selecciona archivos; las carpetas de un servidor no se examinan.",
        "Označte súbory, ktorým chcete spočítať kontrolný súčet, alebo súbor so súčtami (napr. SHA256SUMS).": "Selecciona los archivos para calcular la suma de comprobación, o un archivo de sumas de comprobación (p. ej., SHA256SUMS).",
        "Označte súbory, s ktorými má AI pracovať. Priečinky sa do AI vložiť nedajú – na prácu s celým priečinkom je AI agent (Nástroje → Otvoriť AI agenta v tomto priečinku).": "Selecciona los archivos con los que debe trabajar la IA. No se pueden pasar carpetas a una IA; para una carpeta entera usa el agente de IA (Herramientas → Abrir agente de IA en esta carpeta).",
        "Označte v aktívnom paneli položky, ktoré chcete premenovať.": "Selecciona en el panel activo los ítems que quieres renombrar.",
        "Označte v aktívnom paneli položky, ktoré chcete zmazať.": "Selecciona en el panel activo los ítems que quieres eliminar.",
        "Označte v aktívnom paneli súbor, ktorý chcete upraviť.": "Selecciona en el panel activo el archivo que quieres editar.",
        "Označte v aktívnom paneli súbory alebo priečinky, ktoré chcete %@.": "Selecciona en el panel activo los archivos o carpetas que quieres %@.",
        "Označte v archíve súbory alebo priečinky, ktoré chcete skopírovať.": "Selecciona los archivos o carpetas del archivo comprimido que quieres copiar.",
        "Očakávaný súčet – vložte ho napr. zo stránky na stiahnutie": "Suma de comprobación esperada: pégala, p. ej., desde la página de descarga",
        "Očíslovať podľa poradia": "Número de orden",
        "PDF je väčšie ako 20 MB": "PDF de más de 20 MB",
        "PDF sa nepodarilo zapísať do „%@“.": "No se ha podido escribir el PDF en “%@”.",
        "PDF tento server nečíta": "este servidor no lee PDF",
        "Panel": "Panel",
        "Papier": "Papel",
        "Plocha": "Escritorio",
        "Po prenose overiť": "Verificar tras la transferencia",
        "Po prenose spustí druhý prechod s kontrolnými súčtami. Pri presune sa zdroj zmaže až po úspešnom overení.": "Hace una segunda pasada de sumas de comprobación tras la transferencia. Al mover, el origen solo se elimina si la verificación es correcta.",
        "Podčiarkovníky a bodky na medzery": "Guiones bajos y puntos a espacios",
        "Podľa EXIF (dátum fotenia)": "Según EXIF (fecha de captura)",
        "Podľa abecedy": "Alfabético",
        "Podľa systému": "Predeterminado del sistema",
        "Pokračovať": "Reanudar",
        "Pokyny používateľa: %@": "Instrucciones del usuario: %@",
        "Položiek: %@, z toho s heslom k serveru: %@.\n%@": "Ítems: %@, de los cuales con contraseña de servidor: %@.\n%@",
        "Položka sa v archíve nenašla. Obnovte panel (⌘R).": "No se ha encontrado el ítem en el archivo comprimido. Actualiza el panel (⌘R).",
        "Položku sa nepodarilo rozbaliť.": "No se ha podido extraer el ítem.",
        "Položky musia byť z jedného archívu.": "Los ítems deben proceder de un solo archivo comprimido.",
        "Položky sú z viacerých miest": "Los ítems proceden de varios lugares",
        "Položky už v cieľovom priečinku sú.": "Los ítems ya están en la carpeta de destino.",
        "Pomocné nástroje": "Herramientas auxiliares",
        "Pomocné nástroje…": "Herramientas auxiliares…",
        "Pomocník": "Ayuda",
        "Popíš, čo je na obrázku.": "Describe lo que hay en la imagen.",
        "Porovnanie priečinkov": "Comparación de carpetas",
        "Porovnanie zlyhalo: %@": "La comparación ha fallado: %@",
        "Porovnať aj obsah súborov (kontrolné súčty, pomalšie)": "Comparar también el contenido de los archivos (sumas de comprobación, más lento)",
        "Porovnať priečinky…": "Comparar carpetas…",
        "Porovnať s druhým panelom": "Comparar con el otro panel",
        "Porovnať s:": "Comparar con:",
        "Porovnať sa dajú súbory na tomto počítači": "Solo se pueden comparar archivos de este ordenador",
        "Porovnať súbory": "Comparar archivos",
        "Porovnať súbory…": "Comparar archivos…",
        "Porovnať tieto dva súbory": "Comparar estos dos archivos",
        "Porovnať znova": "Comparar de nuevo",
        "Porovnať…": "Comparar…",
        "Porovná priečinky v oboch paneloch a ukáže rozdiely. Pri každom súbore sa dá zvoliť, či a ktorým smerom sa prenesie (⌘D).": "Compara las carpetas de ambos paneles y muestra las diferencias. Para cada archivo eliges si se transfiere y en qué dirección (⌘D).",
        "Porovnávam obsah: %@ z %@": "Comparando contenido: %@ de %@",
        "Porovnávam…": "Comparando…",
        "Porovnávať kontrolným súčtom (--checksum)": "Comparar por suma de comprobación (--checksum)",
        "Porovnávať sa dá lokálny priečinok a priečinok na serveri cez SSH.": "Puedes comparar una carpeta local y una carpeta de un servidor por SSH.",
        "Port a kľúčový súbor patria k serveru a používateľovi – platia pre všetky obľúbené položky na ňom. Na serveri sa nič nemení.": "El puerto y el archivo de clave pertenecen al servidor y al usuario; se aplican a todos sus favoritos. En el servidor no cambia nada.",
        "Port je číslo od 1 do 65535.": "El puerto es un número de 1 a 65535.",
        "Port je číslo od 1 do 65535. Prázdne pole znamená 22.": "El puerto es un número de 1 a 65535. Un campo vacío significa 22.",
        "Port:": "Puerto:",
        "Posunúť nižšie": "Bajar",
        "Posunúť vyššie": "Subir",
        "Použiť": "Aplicar",
        "Použiť aj tak": "Usar de todos modos",
        "Použiť pre všetky ostatné (%@)": "Aplicar a todos los restantes (%@)",
        "Používateľ:": "Usuario:",
        "Pozadie:": "Fondo:",
        "Pozastavené": "En pausa",
        "Pozastaviť": "Pausar",
        "Pozastaviť alebo pokračovať v prenose": "Pausar o reanudar la transferencia",
        "Pozastaví alebo znova spustí bežiaci prenos (⌘P)": "Pausa o reanuda la transferencia en curso (⌘P)",
        "Počítadlo od:": "Contador desde:",
        "Počítam %@ z %@…": "Calculando %@ de %@…",
        "Počítam na serveri…": "Calculando en el servidor…",
        "Počítam veľkosti…": "Calculando tamaños…",
        "Počítam…": "Calculando…",
        "Počítač (/)": "Ordenador (/)",
        "Pracujem…": "Trabajando…",
        "Prechádzam súbory: %@": "Examinando archivos: %@",
        "Pred kopírovaním a presunom appka zistí, ktoré súbory v cieli už sú a líšia sa, a spýta sa, čo s nimi. Pri veľkých priečinkoch na serveri to chvíľu trvá.": "Antes de copiar y mover, la app averigua qué archivos ya existen en el destino y son diferentes, y pregunta qué hacer con ellos. Con carpetas grandes en un servidor esto tarda un momento.",
        "Pred použitím uloženého hesla žiadať Touch ID alebo heslo k Macu": "Pedir Touch ID o la contraseña del Mac antes de usar una contraseña guardada",
        "Pred prepísaním súborov v cieli sa opýtať": "Preguntar antes de sobrescribir archivos en el destino",
        "Predošlá karta": "Pestaña anterior",
        "Predošlý priečinok": "Carpeta anterior",
        "Predvolená služba:": "Servicio predeterminado:",
        "Prejsť na súbor": "Ir al archivo",
        "Prelož do slovenčiny.": "Traduce al español.",
        "Premenovanie sa nedokončilo": "El renombrado no ha terminado",
        "Premenovanie zlyhalo": "El renombrado ha fallado",
        "Premenovať": "Renombrar",
        "Premenovať  F2": "Renombrar  F2",
        "Premenovať úlohu": "Renombrar tarea",
        "Premenovať „%@“": "Renombrar “%@”",
        "Premenovať…": "Renombrar…",
        "Premenuje označenú položku v aktívnom paneli (F2 alebo ⇧F6)": "Renombra el ítem seleccionado en el panel activo (F2 o ⇧F6)",
        "Premenúvam…": "Renombrando…",
        "Prenos": "Transferencia",
        "Prenos bol zrušený.": "Se ha cancelado la transferencia.",
        "Prenos cez SSH sa nepodarilo spustiť: %@": "No se ha podido iniciar la transferencia por SSH: %@",
        "Prenos cez SSH skončil s kódom %@%@": "La transferencia por SSH ha terminado con el código %@%@",
        "Prenos zlyhal": "La transferencia ha fallado",
        "Prenos zrušený – nič sa nezmenilo.": "Transferencia cancelada; no se ha cambiado nada.",
        "Prenosy": "Transferencias",
        "Prenosy spúšťať po jednom (fronta)": "Ejecutar las transferencias de una en una (cola)",
        "Prenosy…": "Transferencias…",
        "Prepísať": "Sobrescribir",
        "Prepísať ho súborom zo zariadenia?": "¿Reemplazarlo por el archivo del dispositivo?",
        "Preskočené (%@): ": "Omitidos (%@): ",
        "Preskočené (neplatná adresa alebo cesta): %@": "Omitido (dirección o ruta no válida): %@",
        "Preskočené súbory sa nedajú z prenosu vynechať – prenos sa nespustil.": "Los archivos omitidos no se pueden excluir de la transferencia: la transferencia no se inició.",
        "Preskočiť": "Omitir",
        "Preskočiť túto verziu": "Omitir esta versión",
        "Presunuté do Koša: %@": "Movido a la Papelera: %@",
        "Presunúť": "Mover",
        "Presunúť %@?": "¿Mover %@?",
        "Presunúť cez SSH": "Mover por SSH",
        "Presunúť do Koša": "Mover a la Papelera",
        "Presunúť do koša": "Mover a la Papelera",
        "Presunúť do koša…": "Mover a la papelera…",
        "Presunúť označené do koša…": "Mover marcados a la Papelera…",
        "Presunúť sem": "Mover aquí",
        "Presunúť „%@“ do koša?": "¿Mover “%@” a la papelera?",
        "Pri formáte %@ sa kvalita nenastavuje (ukladá sa bez strát).": "%@ no tiene ajuste de calidad (se guarda sin pérdida).",
        "Pri štarte, najviac raz za deň, sa appka spýta GitHubu na číslo posledného vydania. Neposiela pri tom nič o vás ani o vašich súboroch (GitHub vidí len vašu IP adresu, ako pri návšteve stránky) a nič sama nesťahuje. Je to jej jediné spojenie mimo vašich serverov.": "Al iniciarse, como máximo una vez al día, la app pregunta a GitHub el número de la última versión. No envía nada sobre ti ni sobre tus archivos (GitHub solo ve tu dirección IP, como en cualquier visita a una página) y no descarga nada por sí sola. Es la única conexión de la app con algo que no sean tus servidores.",
        "Pribaliť aj heslá k serverom uložené v Kľúčenke (%@)": "Incluir las contraseñas de servidor guardadas en el llavero (%@)",
        "Pridané do obľúbených (%@): ": "Añadido a Favoritos (%@): ",
        "Pridané do obľúbených: %@": "Añadido a Favoritos: %@",
        "Pridané: %@": "Añadidos: %@",
        "Pridať do obľúbených": "Añadir a Favoritos",
        "Pridať do obľúbených (%@)": "Añadir a Favoritos (%@)",
        "Pridať do obľúbených (len SSH)": "Añadir a Favoritos (solo SSH)",
        "Pridať text pred názov": "Añadir texto antes del nombre",
        "Pridať text za názov": "Añadir texto después del nombre",
        "Pridať „%@“ do obľúbených": "Añadir “%@” a Favoritos",
        "Pridá obľúbené zo súboru, ktorý vznikol cez Exportovať… (vypýta si heslo)": "Añade favoritos desde un archivo creado con Exportar… (pide su contraseña)",
        "Priebeh v Termináli": "Progreso en Terminal",
        "Priečinky": "Carpetas",
        "Priečinky sa zhodujú – nie je čo prenášať.": "Las carpetas coinciden; no hay nada que transferir.",
        "Priečinky:": "Carpetas:",
        "Priečinok a súbor s rovnakým názvom: %@": "Una carpeta y un archivo con el mismo nombre: %@",
        "Priečinok je prázdny alebo sa nedá prečítať.": "La carpeta está vacía o no se puede leer.",
        "Priečinok na serveri %@ sa nedá načítať": "No se puede cargar la carpeta en el servidor %@",
        "Priečinok nie je prázdny, ostáva v zdroji: %@\n": "La carpeta no está vacía; se ha dejado en el origen: %@\n",
        "Priečinok sa nedá načítať: %@": "No se puede leer la carpeta: %@",
        "Priečinok sa nenašiel": "No se ha encontrado la carpeta",
        "Priečinok sa nepodarilo vytvoriť": "No se ha podido crear la carpeta",
        "Priečinok „%@“ sa stane presnou kópiou priečinka „%@“. Všetko, čo je v cieli navyše, sa ZMAŽE. Nedá sa to vrátiť.": "“%@” se convertirá en una copia exacta de “%@”. Todo lo que sobre en el destino se ELIMINARÁ. Esto no se puede deshacer.",
        "Priečinok:": "Carpeta:",
        "Pripojiť": "Conectar",
        "Pripojiť sa k serveru": "Conectar al servidor",
        "Pripojiť sa k serveru alebo sieťovému priečinku": "Conectar a un servidor o carpeta de red",
        "Pripojiť sa k serveru…": "Conectar al servidor…",
        "Pripájam sa a načítavam…": "Conectando y cargando…",
        "Pripájam sa k %@…": "Conectando a %@…",
        "Priveľa súborov naraz": "Demasiados archivos a la vez",
        "Program bsdtar nie je nainštalovaný.": "El programa bsdtar no está instalado.",
        "Prvých %@ výsledkov – spresnite hľadanie.": "Los primeros %@ resultados; afina la búsqueda.",
        "Príkaz, ktorý by sa spustil pri kopírovaní": "El comando que se ejecutaría al copiar",
        "Príklady, ktoré si napíšete sami, sa pridajú do tejto ponuky. Zmeny sa prejavia pri ďalšom otvorení tohto okna.": "Los ejemplos que escribas tú se añaden a este menú. Los cambios aparecen la próxima vez que se abra esta ventana.",
        "Príklady:": "Ejemplos:",
        "Písmená:": "Letras:",
        "Pôvodná ikona": "Icono predeterminado",
        "Pôvodná veľkosť": "Tamaño original",
        "Pôvodný názov": "Nombre original",
        "Pýtam sa %@…": "Preguntando a %@…",
        "Raz denne skontrolovať, či vyšla nová verzia": "Comprobar una vez al día si hay una nueva versión",
        "Regulárny výraz": "Expresión regular",
        "Regulárny výraz nie je platný.": "La expresión regular no es válida.",
        "Režim:": "Modo:",
        "Riadky navyše: %@, chýbajúce: %@": "Líneas añadidas: %@, eliminadas: %@",
        "Rovnaký obsah v priečinku %@ a jeho podpriečinkoch": "Contenido idéntico en %@ y sus subcarpetas",
        "Rozbaleným súborom sa nepodarilo nastaviť značku karantény.": "No se ha podido poner la marca de cuarentena en los archivos extraídos.",
        "Rozbaľujem z archívu…": "Extrayendo del archivo comprimido…",
        "Rozdielov: %@ · označené doprava: %@, doľava: %@": "Diferencias: %@ · marcadas hacia la derecha: %@, hacia la izquierda: %@",
        "Rozpoznať text": "Reconocer texto",
        "Rozpoznať text (%@)": "Reconocer texto (%@)",
        "Rozšírené atribúty (xattr)": "Atributos extendidos (xattr)",
        "Rsync Commander %@ je aktuálny.": "Rsync Commander %@ está actualizado.",
        "Rsync Commander vie poslať súbory do AI, ktorú už používate – Claude, ChatGPT alebo Gemini. Netreba žiadny kľúč ani nastavovanie: appka otvorí okno služby v prehliadači (alebo v appke Claude) s vašou otázkou a súbory dá do schránky, odkiaľ ich vložíte (⌘V) alebo ich pretiahnete z panela. Sama nič neodosiela – o odoslaní rozhodnete vy v okne AI.": "Rsync Commander puede pasar archivos a la IA que ya usas: Claude, ChatGPT o Gemini. No hace falta clave ni configuración: la app abre el servicio en tu navegador (o en la app Claude) con tu pregunta y pone los archivos en el portapapeles, para que los pegues (⌘V) o los arrastres desde el panel. No envía nada por sí sola; tú decides en la ventana de la IA.",
        "Rsync Commander – inštalácia rsyncu": "Rsync Commander – instalando rsync",
        "Rsync Commander – obľúbené": "Rsync Commander – favoritos",
        "Rýchla akcia sa nepodarila": "La acción rápida ha fallado",
        "Rýchle akcie": "Acciones rápidas",
        "S heslami k serverom vnútri musí mať heslo aspoň %@ znakov.": "Si incluye contraseñas de servidor, la contraseña debe tener al menos %@ caracteres.",
        "S týmto heslom sa súbor nedá otvoriť. Skúste to znova.": "El archivo no se puede abrir con esta contraseña. Vuelve a intentarlo.",
        "S vlastným API kľúčom odpovedá AI priamo v appke: zhrnie či preloží označené súbory, popíše obrázky a navrhne názvy súborov podľa obsahu (Hromadné premenovanie → Navrhnúť názvy cez AI). Platíte službe podľa spotreby; kľúč je uložený v Kľúčenke. Pred každým odoslaním appka ukáže, ktoré súbory a kam pôjdu.": "Con tu propia clave API, la IA responde directamente en la app: resume o traduce los archivos seleccionados, describe imágenes y propone nombres de archivo según su contenido (Renombrado múltiple → Proponer nombres con IA). Pagas al servicio según el uso; la clave se guarda en el Llavero. Antes de cada envío, la app muestra qué archivos se envían y adónde.",
        "SMB (Windows, NAS)": "SMB (Windows, NAS)",
        "SSH / SFTP: prehliadanie a prenos cez rsync. Použite tie isté údaje ako pre SFTP; server musí mať nainštalovaný rsync. SMB, AFP a NFS pripojí Finder ako disk a nájdete ho potom v ponuke Disky.": "SSH / SFTP: exploración y transferencia con rsync. Usa los mismos datos de acceso que para SFTP; el servidor debe tener rsync instalado. Finder monta SMB, AFP y NFS como un volumen, que luego encontrarás en Volúmenes.",
        "Schránka alebo ťahaný obsah neobsahuje platné cesty k súborom.": "El portapapeles o el contenido arrastrado no contiene rutas de archivo válidas.",
        "Server %@ sa pýta": "El servidor %@ pregunta",
        "Server je pripojený priamo cez rsync, bez ssh, takže na ňom nejde spustiť príkaz.": "El servidor está conectado directamente por rsync, sin ssh, así que no se puede ejecutar ningún comando en él.",
        "Server neodpovedá – vypršal čas na spojenie. Skontrolujte, či je zapnutý a dostupný v tejto sieti (alebo cez VPN) a či sedí adresa a port.": "El servidor no responde: se ha agotado el tiempo de conexión. Comprueba que esté encendido y accesible desde esta red (o por VPN) y que la dirección y el puerto sean correctos.",
        "Server nie je v sieti dosiahnuteľný – skontrolujte pripojenie k sieti alebo VPN.": "No se puede acceder al servidor; comprueba la conexión de red o la VPN.",
        "Server odmietol prihlásenie – skontrolujte meno, heslo alebo kľúč.": "El servidor ha rechazado el inicio de sesión; comprueba el nombre de usuario, la contraseña o la clave.",
        "Server odmietol spojenie – na tomto porte nebeží SSH alebo ho blokuje firewall.": "El servidor ha rechazado la conexión: SSH no se ejecuta en este puerto o un cortafuegos lo bloquea.",
        "Server spojenie nečakane ukončil.": "El servidor ha cerrado la conexión inesperadamente.",
        "Servery": "Servidores",
        "Sivá": "Gris",
        "Skontrolovať aktualizácie…": "Buscar actualizaciones…",
        "Skontrolovať znova": "Comprobar de nuevo",
        "Skontroluj gramatiku a chyby a navrhni opravy.": "Revisa la gramática y los errores y sugiere correcciones.",
        "Skopírované, ale zdroj sa nepodarilo zmazať: %@": "Copiado, pero no se ha podido eliminar el origen: %@",
        "Skopíruje položky do cieľa a potom ich zmaže zo zdroja. Ak je zapnuté overenie, zdroj sa zmaže až po úspešnom overení.": "Copia los ítems al destino y luego los elimina del origen. Con la verificación activada, el origen solo se elimina si la verificación es correcta.",
        "Skopíruje vybrané položky do cieľa. V cieli sa nič nemaže, existujúce zhodné súbory sa preskočia.": "Copia los ítems seleccionados al destino. Allí no se elimina nada; los archivos idénticos existentes se omiten.",
        "Skryté súbory": "Archivos ocultos",
        "Skrytý:": "Oculto:",
        "Skupín: %@, navyše zaberajú %@": "Grupos: %@, espacio desperdiciado: %@",
        "Skúsiť znova": "Reintentar",
        "Skúška nanečisto": "Simulación",
        "Služba nevrátila žiadne modely.": "El servicio no devolvió ningún modelo.",
        "Služba odmietla pre limit alebo minutý kredit (429). Skúste neskôr alebo skontrolujte účet.": "El servicio rechazó la solicitud por un límite o crédito agotado (429). Inténtelo más tarde o revise su cuenta.",
        "Služba:": "Servicio:",
        "Smer": "Dirección",
        "Smer:": "Dirección:",
        "Spolu %@ · položiek: %@": "Total %@ · elementos: %@",
        "Spočítať veľkosť priečinka": "Calcular tamaño de la carpeta",
        "Spočítať veľkosť priečinkov": "Calcular tamaños de las carpetas",
        "Spravovať úlohy…": "Gestionar tareas…",
        "Spustiteľný:": "Ejecutable:",
        "Spustiť": "Ejecutar",
        "Spustiť hneď": "Iniciar ahora",
        "Spustiť úlohu „%@“?": "¿Ejecutar la tarea “%@”?",
        "Späť": "Deshacer",
        "Spýtať sa AI": "Preguntar a la IA",
        "Spýtať sa AI…": "Preguntar a la IA…",
        "Stav": "Estado",
        "Stiahnuté": "Descargas",
        "Stiahnuť": "Obtener",
        "Stiahnuť Ollama": "Descargar Ollama",
        "Stiahnuť súbor zo zariadenia": "Obtener un archivo del dispositivo",
        "Svetlý": "Claro",
        "Symbolický odkaz z archívu sa neotvára – skopírujte ho von": "Un enlace simbólico de un archivo comprimido no se abre; cópialo fuera",
        "Synchronizovať označené": "Sincronizar marcados",
        "Synchronizovať označené (%@)": "Sincronizar marcados (%@)",
        "Súbor": "Archivo",
        "Súbor je pre TFTP priveľký.": "El archivo es demasiado grande para TFTP.",
        "Súbor sa nedá použiť": "No se puede usar el archivo",
        "Súbor sa nedá prečítať": "No se puede leer el archivo",
        "Súbor sa nedá prečítať.": "No se puede leer el archivo.",
        "Súbor sa nedá zapísať.": "No se puede escribir el archivo.",
        "Súbor sa nepodarilo stiahnuť": "No se ha podido descargar el archivo",
        "Súbor sa nepodarilo uložiť do „%@“.": "No se ha podido guardar el archivo en “%@”.",
        "Súbor so súčtami musí byť v priečinku panela.": "El archivo de sumas de comprobación debe estar en la carpeta del panel.",
        "Súbor v cieli už je": "El archivo ya existe en el destino",
        "Súbor „%@“ je na porovnanie priveľký (viac ako 50 MB).": "“%@” es demasiado grande para compararlo (más de 50 MB).",
        "Súbor „%@“ sa nedá prečítať.": "No se puede leer “%@”.",
        "Súbory sa dajú preniesť aj cez SSH (zbalia sa programom tar a na druhej strane rozbalia). Oproti rsyncu sa prenesie všetko, nielen zmeny, súbory s rovnakým menom v cieli sa prepíšu a prenos sa neoveruje kontrolnými súčtami.": "Los archivos también se pueden transferir por SSH (empaquetados con tar y desempaquetados en el otro lado). A diferencia de rsync, se transfiere todo, no solo los cambios, los archivos con el mismo nombre en el destino se sobrescriben y la transferencia no se verifica con sumas de comprobación.",
        "Súbory sa líšia: %@": "Los archivos son diferentes: %@",
        "Súbory sa posielajú len vtedy, keď kliknete na Odoslať, a len na adresu zvolenej služby. Vlastný server (napr. Ollama na tomto počítači) nechá súbory doma. Citlivé a firemné súbory posielajte len tam, kde to smiete.": "Los archivos solo se envían cuando haces clic en Enviar, y solo a la dirección del servicio elegido. Un servidor propio (p. ej. Ollama en este ordenador) mantiene los archivos en casa. Envía archivos sensibles o de empresa solo donde esté permitido.",
        "Súbory zo servera alebo z archívu najprv skopírujte na disk.": "Primero copia a tu disco los archivos de un servidor o de un archivo comprimido.",
        "Súbory:": "Archivos:",
        "Súčet je v schránke.": "La suma de comprobación está en el portapapeles.",
        "Súčty sú v schránke (%@).": "Las sumas de comprobación están en el portapapeles (%@).",
        "Súčty sú zo súboru „%@“": "Las sumas de comprobación proceden de “%@”",
        "Sťahujem %@ zo servera…": "Descargando %@ del servidor…",
        "Sťahujem…": "Descargando…",
        "TFTP pracuje s priečinkom na tomto počítači": "TFTP trabaja con una carpeta de este ordenador",
        "TFTP – zariadenie v sieti": "TFTP – Dispositivo de red",
        "TFTP – zariadenie v sieti…": "TFTP – Dispositivo de red…",
        "Tab prepína panely · Enter otvorí · medzerník náhľad · ⌫ o úroveň vyššie · F4 upraviť · F5 kopírovať · F6 presunúť · F2 premenovať · F7 nový priečinok · F8 zmazať": "Tab cambia de panel · Intro abre · Espacio previsualiza · ⌫ sube · F4 editar · F5 copiar · F6 mover · F2 renombrar · F7 nueva carpeta · F8 eliminar",
        "Taká položka už v obľúbených je": "Este elemento ya está en Favoritos",
        "Tento typ archívu appka nevie čítať.": "La app no puede leer este tipo de archivo comprimido.",
        "Teraz": "Ahora",
        "Terminál (macOS)": "Terminal (macOS)",
        "Terminál sa dá otvoriť v lokálnom priečinku alebo na serveri cez SSH.": "Terminal se puede abrir en una carpeta local o en un servidor por SSH.",
        "Terminál sa nepodarilo otvoriť": "No se ha podido abrir Terminal",
        "Terminál:": "Terminal:",
        "Text [N]": "Texto [N]",
        "Text v kurzore:": "Texto del cursor:",
        "Tieto položky sa preniesť nedajú": "Estos ítems no se pueden transferir",
        "Tieto položky v cieli chýbajú alebo sa líšia (> súbor by sa preniesol, *deleting je v cieli navyše):\n\n%@": "Estos ítems faltan o son diferentes en el destino (> el archivo se transferiría, *deleting sobra en el destino):\n\n%@",
        "Tlačidlo Nainštalovať otvorí Terminál a spustí „brew install rsync“.": "El botón Instalar abre Terminal y ejecuta “brew install rsync”.",
        "Tlačidlo Nainštalovať otvorí Terminál, ktorý najprv nainštaluje Homebrew (správca balíkov z brew.sh, vypýta si heslo k Macu) a potom rsync.": "El botón Instalar abre Terminal, que primero instala Homebrew (el gestor de paquetes de brew.sh; pide la contraseña del Mac) y después rsync.",
        "Tmavý": "Oscuro",
        "Toto nie je export obľúbených": "Esto no es una exportación de favoritos",
        "Toto umiestnenie sa porovnať nedá": "Esta ubicación no se puede comparar",
        "Treba vlastný API kľúč: Nastavenia → AI s kľúčom.": "Necesitas tu propia clave API: Ajustes → IA con clave.",
        "Trvalo to viac ako 5 minút.": "Ha tardado más de 5 minutos.",
        "Tu sa Terminál otvoriť nedá": "Aquí no se puede abrir Terminal",
        "Tu sa priečinok vytvoriť nedá": "Aquí no se puede crear una carpeta",
        "Typ:": "Tipo:",
        "Téma okna:": "Tema de la ventana:",
        "Ukončením sa prebiehajúce prenosy zrušia. Neskôr sa dajú spustiť znova a rsync naviaže tam, kde skončil.": "Al salir se cancelan las transferencias en curso. Puedes volver a iniciarlas más tarde y rsync continuará donde lo dejó.",
        "Ukončiť Rsync Commander": "Salir de Rsync Commander",
        "Ukončiť a zrušiť prenosy": "Salir y cancelar transferencias",
        "Ukázať cieľ vo Finderi": "Mostrar destino en Finder",
        "Ukázať v paneli": "Mostrar en el panel",
        "Ukázať vo Finderi": "Mostrar en Finder",
        "Uložené do „%@“.": "Guardado en “%@”.",
        "Uložené heslo server neprijal.": "El servidor no ha aceptado la contraseña guardada.",
        "Uložené úlohy": "Tareas guardadas",
        "Uložiť": "Guardar",
        "Uložiť ako úlohu": "Guardar como tarea",
        "Uložiť ako úlohu…": "Guardar como tarea…",
        "Uložiť do Kľúčenky": "Guardar en el llavero",
        "Uložiť do Kľúčenky aj heslá k serverom zo súboru (%@)": "Guardar también en el llavero las contraseñas de servidor del archivo (%@)",
        "Uložiť…": "Guardar…",
        "Uloží obľúbené priečinky a servery do súboru zašifrovaného heslom": "Guarda las carpetas y servidores favoritos en un archivo cifrado con contraseña",
        "Uloží sa do: %@": "Se guardará en: %@",
        "Uloží súčty do súboru, ktorý prečíta aj sha256sum -c": "Guarda las sumas de comprobación en un archivo que sha256sum -c puede leer",
        "Upratovanie": "Limpiando",
        "Upraviť  F4": "Editar  F4",
        "Upraviť obľúbené": "Editar favoritos",
        "Upraviť obľúbené…": "Editar favoritos…",
        "Upraviť obľúbenú položku": "Editar favorito",
        "Upraviť v editore": "Editar en el editor",
        "Upraviť…": "Editar…",
        "Urobí z cieľa presnú kópiu zdroja – v cieli ZMAŽE všetko, čo v zdroji nie je (--delete).": "Convierte el destino en una copia exacta del origen: ELIMINA todo lo del destino que no esté en el origen (--delete).",
        "Uvoľní sa približne %@, keď kôš vyprázdnite. Z koša ich ešte môžete vrátiť.": "Se liberarán unos %@ al vaciar la papelera. Aún puedes restaurarlos desde ella.",
        "Už prenesené súbory ostanú na mieste. Keď ten istý prenos spustíte znova, rsync preskočí hotové súbory a naviaže tam, kde skončil.": "Los archivos ya transferidos se conservan. Si vuelves a iniciar la misma transferencia, rsync omite los archivos terminados y continúa donde lo dejó.",
        "Už ste mali: %@": "Ya existentes: %@",
        "Už v obľúbených, nastavenia aktualizované (%@): ": "Ya estaba en Favoritos, ajustes actualizados (%@): ",
        "Užitočné pri prenose cez sieť.": "Útil al transferir por red.",
        "V cieli už všetko je": "Todo está ya en el destino",
        "V cieli už všetko je – nebolo čo kopírovať.": "Todo está ya en el destino; no había nada que copiar.",
        "V cieli:   %@": "Destino:   %@",
        "V druhom paneli otvorte cieľový priečinok.": "Abre la carpeta de destino en el otro panel.",
        "V druhom paneli otvorte priečinok, s ktorým chcete porovnávať.": "Abre en el otro panel la carpeta con la que quieres comparar.",
        "V každej skupine ostane neoznačený najstarší súbor (zvyčajne originál).": "En cada grupo, el archivo más antiguo (normalmente el original) queda sin marcar.",
        "V niektorej skupine sú označené všetky súbory": "Todos los archivos están marcados en algún grupo",
        "V priečinku %@": "En la carpeta %@",
        "V priečinku %@ a jeho podpriečinkoch": "En %@ y sus subcarpetas",
        "V priečinku je podpriečinok s menom „%@“ – zvoľte iný názov.": "En la carpeta hay una subcarpeta llamada “%@”; elige otro nombre.",
        "V priečinku: %@": "En la carpeta: %@",
        "V schránke nie sú žiadne súbory": "No hay archivos en el portapapeles",
        "V schránke: %@ – ⌘V vloží kópiu, ⌥⌘V presunie": "En el portapapeles: %@; ⌘V pega una copia, ⌥⌘V mueve",
        "V sieti sa nič nenašlo (SSH, SMB)": "No se encontró nada en la red (SSH, SMB)",
        "V sieti…": "Cercanos…",
        "V súbore „%@“ sa nenašli žiadne súčty.": "No se han encontrado sumas de comprobación en “%@”.",
        "V súboroch sa nenašiel žiadny text: %@": "No se encontró texto en los archivos: %@",
        "V tomto priečinku už existuje položka „%@“.": "Ya existe un ítem llamado “%@” en esta carpeta.",
        "V zozname ostane len Domov, Plocha, Dokumenty a Stiahnuté. Všetky ostatné priečinky aj servery sa z obľúbených odoberú.": "Solo quedarán Inicio, Escritorio, Documentos y Descargas. Todas las demás carpetas y servidores se quitarán de Favoritos.",
        "V ňom sa otvorí AI agent aj „Otvoriť Terminál v tomto priečinku“.": "En él se abren el agente de IA y “Abrir Terminal en esta carpeta”.",
        "VEĽKÉ PÍSMENÁ": "MAYÚSCULAS",
        "Veľkosti sa v archíve nepočítajú": "No se calculan tamaños dentro de un archivo comprimido",
        "Veľkosť": "Tamaño",
        "Veľkosť a dátum:": "Tamaño y fecha:",
        "Veľkosť priečinkov v archíve appka nepočíta": "La app no calcula tamaños de carpetas dentro de un archivo comprimido",
        "Veľkosť sa nepodarilo zistiť: %@": "No se ha podido obtener el tamaño: %@",
        "Veľkosť:": "Tamaño:",
        "Vlastná adresa": "Dirección personalizada",
        "Vlastná adresa:": "Dirección personalizada:",
        "Vlastné farby": "Colores personalizados",
        "Vlastné parametre": "Argumentos personalizados",
        "Vlastné poradie": "Orden personalizado",
        "Vlastné príklady… (otvorí súbor v editore)": "Tus propios ejemplos… (abre el archivo en un editor)",
        "Vlastný server (Ollama, LM Studio …)": "Servidor propio (Ollama, LM Studio …)",
        "Vložiť": "Pegar",
        "Vložiť obsah textových súborov priamo do otázky": "Incluir el contenido de los archivos de texto directamente en la pregunta",
        "Vnútri archívu sa dá prechádzať, otvárať súbory a kopírovať ich von (F5). Meniť obsah archívu ani v ňom spúšťať nástroje appka nevie.": "Dentro de un archivo comprimido puedes explorar, abrir archivos y copiarlos fuera (F5). La app no puede cambiar el contenido de un archivo comprimido ni ejecutar herramientas dentro de él.",
        "Vo FileZille sa nenašli žiadne miesta.": "No se han encontrado sitios en FileZilla.",
        "Vo vzdialenom umiestnení sa priečinky vytvárať nedajú. Pri kopírovaní si rsync cieľový priečinok vytvorí sám.": "No se pueden crear carpetas en una ubicación remota. Al copiar, rsync crea la carpeta de destino por sí mismo.",
        "Vpravo: %@": "Derecha: %@",
        "Vrátiť pôvodné nastavenie": "Restablecer las reglas",
        "Vstavaný rsync v macOS nevie bezpečne pracovať s názvami na serveri, ktoré obsahujú medzery alebo špeciálne znaky. Nainštalujte novší rsync: ikona v menu lište → Nainštalovať novší rsync…": "El rsync integrado en macOS no puede manejar con seguridad nombres de un servidor que contengan espacios o caracteres especiales. Instala un rsync más reciente: icono de la barra de menús → Instalar un rsync más reciente…",
        "Vyberte aplikáciu, v ktorej sa majú súbory otvoriť": "Elige la aplicación con la que abrir los archivos",
        "Vyberte aplikáciu, v ktorej sa majú súbory upravovať": "Elige la aplicación con la que editar los archivos",
        "Vyberte súbor s exportom obľúbených (.rscfav).": "Elige un archivo de exportación de favoritos (.rscfav).",
        "Vyberte súbor so súkromným kľúčom (nie .pub)": "Elige el archivo de clave privada (no el .pub)",
        "Vyberte súbor so súčtami (SHA256SUMS, súbor.iso.sha256 …)": "Elige un archivo de sumas de comprobación (SHA256SUMS, file.iso.sha256 …)",
        "Vyberte súbor, ktorý vytvoril Rsync Commander cez Exportovať…": "Elige un archivo que Rsync Commander haya creado con Exportar…",
        "Vybrať": "Elegir",
        "Vybrať priečinok…": "Elegir una carpeta…",
        "Vybrať príklad…": "Elegir un ejemplo…",
        "Vybrať všetko": "Seleccionar todo",
        "Vybrať…": "Elegir…",
        "Vymazať": "Borrar",
        "Vymazať dokončené zo zoznamu": "Borrar transferencias terminadas",
        "Vymeniť obsah panelov": "Intercambiar los dos paneles",
        "Vymeniť panely": "Intercambiar paneles",
        "Vynechať": "Excluir",
        "Vynechať .DS_Store": "Excluir .DS_Store",
        "Vypnúť": "Desactivar",
        "Vyprázdni všetky polia": "Borra todos los campos",
        "Vyskúšať": "Probar",
        "Vysoká kvalita, väčší súbor.": "Alta calidad, archivo más grande.",
        "Vystrihnúť": "Cortar",
        "Vysunuté: %@": "Expulsado: %@",
        "Vysunúť": "Expulsar",
        "Vysvetli, čo robí tento kód alebo skript.": "Explica qué hace este código o script.",
        "Vysvetliť cez AI": "Explicar con IA",
        "Vysvetliť chybu: %@": "Explicar el error: %@",
        "Vysúvam…": "Expulsando…",
        "Vytiahni dôležité údaje (dátumy, sumy, mená) do tabuľky.": "Extrae los datos importantes (fechas, importes, nombres) en una tabla.",
        "Vytvoriť": "Crear",
        "Vytvoriť PDF": "Crear PDF",
        "Vytvorí priečinok v aktívnom paneli (F7 alebo ⇧⌘N)": "Crea una carpeta en el panel activo (F7 o ⇧⌘N)",
        "Vytvorí sa v: %@": "Se creará en: %@",
        "Vzdialené umiestnenie sa dá použiť iba ako cieľ. Prepnite sa do panela s lokálnymi súbormi.": "Una ubicación remota solo se puede usar como destino. Cambia al panel con archivos locales.",
        "Vzdialené umiestnenie – obsah sa nezobrazuje, dá sa použiť iba ako cieľ.": "Ubicación remota: el contenido no se muestra; solo se puede usar como destino.",
        "Vzhľad:": "Apariencia:",
        "Výsledok": "Resultado",
        "Vľavo: %@": "Izquierda: %@",
        "Všeobecné": "General",
        "Všetko malými písmenami": "Todo en minúsculas",
        "Všetko, čo appka vie využiť, je nainštalované.": "Todo lo que la app puede aprovechar está instalado.",
        "Všetky súbory z výberu sú v cieli „%@“ s rovnakou veľkosťou aj časom zmeny, preto sa nič nekopíruje a nie je ani čo prepísať.\n\nAk chcete istotu, že sa zhoduje aj obsah, dajte ho overiť kontrolnými súčtami.": "Todos los archivos de la selección están en el destino “%@” con el mismo tamaño y fecha de modificación, así que no se copia nada y no hay nada que sobrescribir.\n\nSi quieres asegurarte de que el contenido también coincide, verifícalo con sumas de comprobación.",
        "Z archívu sa nedá rozbaliť: %@": "No se puede extraer del archivo comprimido: %@",
        "Z archívu sa nepodarilo rozbaliť": "No se ha podido extraer del archivo comprimido",
        "Z koša ich ešte môžete vrátiť.": "Aún puedes restaurarlos desde la Papelera.",
        "Z priečinka %@:\n\n%@": "De la carpeta %@:\n\n%@",
        "Zabudne všetky naposledy použité ciele.": "Olvida todos los destinos usados recientemente.",
        "Zachová práva, vlastníka a časy.": "Conserva permisos, propietario y fechas.",
        "Zadajte adresu zariadenia, napr. 192.168.1.1.": "Introduce la dirección del dispositivo, p. ej., 192.168.1.1.",
        "Zadajte cestu k priečinku alebo ho vyberte tlačidlom Vybrať…": "Introduce la ruta de la carpeta o elígela con el botón Elegir…",
        "Zadajte heslo alebo kód, ktorým bol export zašifrovaný.": "Introduce la contraseña o el código con que se cifró la exportación.",
        "Zadajte názov alebo adresu servera, napr. server.example.com, a meno používateľa bez medzier.": "Introduce el nombre o la dirección del servidor, p. ej., server.example.com, y un nombre de usuario sin espacios.",
        "Zadajte názov súboru v zariadení.": "Introduce el nombre del archivo en el dispositivo.",
        "Zapnuté: po zatvorení okna ostane appka v menu lište, kde vidno aj priebeh prenosov. Vypnuté: appka ostane v Docku ako bežná aplikácia a priebeh ukazuje okno Prenosy a odznak na ikone v Docku.": "Activado: al cerrar la ventana, la app permanece en la barra de menús, que también muestra el progreso de las transferencias. Desactivado: la app permanece en el Dock como una aplicación normal y el progreso se muestra en la ventana Transferencias y como globo en el icono del Dock.",
        "Zapnúť": "Activar",
        "Zapnúť AI priamo v appke (cez API)": "Activar la IA directamente en la app (por API)",
        "Zariadenie neodpovedá. Skontrolujte adresu, či na ňom beží TFTP server (UDP port 69) a či ho nezablokoval firewall.": "El dispositivo no responde. Comprueba la dirección, que tenga un servidor TFTP en ejecución (puerto UDP 69) y que ningún cortafuegos lo bloquee.",
        "Zariadenie odmietlo prenos: %@": "El dispositivo ha rechazado la transferencia: %@",
        "Zariadenie:": "Dispositivo:",
        "Zastavené.": "Detenido.",
        "Zastaviť": "Detener",
        "Zavrieť": "Cerrar",
        "Zavrieť kartu": "Cerrar pestaña",
        "Zavrieť kartu (⌘W)": "Cerrar pestaña (⌘W)",
        "Zavrieť kartu alebo okno": "Cerrar pestaña o ventana",
        "Zbaliť do %@": "Comprimir en %@",
        "Zbaliť do %@ (%@)": "Comprimir en %@ (%@)",
        "Zdroj a cieľ sa zhodujú": "El origen y el destino coinciden",
        "Zdroj a cieľ sú rovnaké": "El origen y el destino son el mismo",
        "Zdroj musí byť lokálny priečinok": "El origen debe ser una carpeta local",
        "Zdroj sa zmaže až po úspešnom overení kontrolnými súčtami.": "El origen solo se elimina si la verificación por suma de comprobación es correcta.",
        "Zdroj zmazaný.\n": "Origen eliminado.\n",
        "Zdroj úlohy sa nenašiel": "No se ha encontrado el origen de la tarea",
        "Zdroj:     %@": "Origen:        %@",
        "Zelená": "Verde",
        "Zelený terminál": "Terminal verde",
        "Zhrň obsah v niekoľkých bodoch.": "Resume el contenido en unos pocos puntos.",
        "Zmazané natrvalo: %@": "Eliminado permanentemente: %@",
        "Zmazať": "Eliminar",
        "Zmazať  F8": "Eliminar  F8",
        "Zmazať natrvalo": "Eliminar permanentemente",
        "Zmazať „%@“?": "¿Eliminar “%@”?",
        "Zmaže označené položky v aktívnom paneli vrátane obsahu priečinkov (F8 alebo ⌘⌫)": "Elimina los ítems seleccionados en el panel activo, incluido el contenido de las carpetas (F8 o ⌘⌫)",
        "Zmenené": "Modificado",
        "Zmenené: %@": "Cambiados: %@",
        "Zmeniť dátum a atribúty": "Cambiar fecha y atributos",
        "Zmeniť dátum a atribúty…": "Cambiar fecha y atributos…",
        "Zmeniť heslo": "Cambiar contraseña",
        "Zmeny sa nepodarilo nahrať na server": "No se han podido subir los cambios al servidor",
        "Zmeny zisťuje obsahom namiesto veľkosti a času. Pomalšie.": "Detecta los cambios por contenido en lugar de por tamaño y fecha. Más lento.",
        "Zmení názov, priečinok, a pri serveri aj adresu, používateľa, port a kľúč": "Cambia el nombre, la carpeta y, en un servidor, también la dirección, el usuario, el puerto y la clave",
        "Zo servera %@:\n\n%@": "Del servidor %@:\n\n%@",
        "Zobraziť alebo skryť výpis rsyncu": "Mostrar u ocultar la salida de rsync",
        "Zobraziť návod": "Mostrar guía",
        "Zobraziť priebeh v Termináli": "Mostrar progreso en Terminal",
        "Zobraziť skryté súbory": "Mostrar archivos ocultos",
        "Zobrazovať AI v menu po pravom kliku": "Mostrar IA en el menú del clic derecho",
        "Zobrazovať ikonu v menu lište": "Mostrar icono en la barra de menús",
        "Zobrazí aj súbory a priečinky, ktorých názov sa začína bodkou (⇧⌘.)": "Muestra también los archivos y carpetas cuyo nombre empieza por punto (⇧⌘.)",
        "Zrkadlenie a overenie potrebujú rsync aj na serveri. Nainštalujte ho tam (napr. sudo apt install rsync), alebo súbory len skopírujte – kopírovanie a presun idú aj cez SSH.": "Reflejar y verificar también requieren rsync en el servidor. Instálalo allí (p. ej., sudo apt install rsync) o simplemente copia los archivos: copiar y mover también funcionan por SSH.",
        "Zrkadlenie maže súbory v cieli": "El espejo elimina archivos en el destino",
        "Zrkadliť": "Reflejar",
        "Zrušené": "Cancelado",
        "Zrušiť": "Cancelar",
        "Zrušiť označenie": "Desmarcar todo",
        "Zrušiť prenos": "Cancelar transferencia",
        "Zrušiť prenos?": "¿Cancelar la transferencia?",
        "Zrušiť všetky": "Cancelar todo",
        "Zrušiť všetky (%@)…": "Cancelar todo (%@)…",
        "Zrušiť všetky prenosy (%@)?": "¿Cancelar todas las transferencias (%@)?",
        "Zruší bežiaci prenos (⌘.). Už prenesené súbory ostanú, neskôr sa dá pokračovať.": "Cancela la transferencia en curso (⌘.). Los archivos ya transferidos se conservan; puedes continuar más tarde.",
        "Zruší celý prenos, nič sa neprenesie": "Cancela toda la transferencia; no se transfiere nada",
        "[N] = pôvodný názov bez prípony, [C] = počítadlo. Napr. „Dovolenka [C]“ alebo „[N]_kópia“. Prípona sa zachová.": "[N] = nombre original sin extensión, [C] = contador. P. ej., “Vacaciones [C]” o “[N]_copia”. La extensión se conserva.",
        "[N] = pôvodný názov bez prípony, [C] = počítadlo. Pri regulárnom výraze znamená $1 v poli Nahradiť text z prvej zátvorky. Prípona súboru sa nemení. Výsledok vidíte v tabuľke skôr, než čokoľvek potvrdíte.": "[N] = nombre original sin extensión, [C] = contador. Con una expresión regular, $1 en el campo Reemplazar significa el texto de los primeros paréntesis. La extensión del archivo no cambia. Verás el resultado en la tabla antes de confirmar nada.",
        "[N] text": "[N] texto",
        "archív – len na čítanie": "archivo comprimido: solo lectura",
        "archívy ako priečinky: zip, tar, tar.gz / bz2 / xz / zst, 7z, rar, cab, lha, cpio, xar, deb, rpm": "archivos comprimidos como carpetas: zip, tar, tar.gz / bz2 / xz / zst, 7z, rar, cab, lha, cpio, xar, deb, rpm",
        "archívy arj a tie 7z a rar, ktoré tar neprečíta": "archivos arj, y los 7z y rar que tar no puede leer",
        "bez dátumu v EXIF: %@": "sin fecha EXIF: %@",
        "bez limitu": "ilimitado",
        "chýba": "falta",
        "chýba alebo sa nedá prečítať": "falta o no se puede leer",
        "dokumenty (docx, xlsx, pptx, odt…) v rýchlej akcii Vytvoriť PDF": "documentos (docx, xlsx, pptx, odt…) en la acción rápida Crear PDF",
        "heslo alebo číselný kód": "contraseña o código numérico",
        "iná veľkosť": "tamaño diferente",
        "iný obsah": "contenido diferente",
        "iný čas zmeny": "fecha de modificación diferente",
        "inštalácia chýbajúcich nástrojov príkazom brew": "instalar las herramientas que faltan con el comando brew",
        "kapitola 3.txt → kapitola 03.txt": "capítulo 3.txt → capítulo 03.txt",
        "kopírovanie, presun, zrkadlenie a overenie – jadro appky": "copiar, mover, reflejar y verificar: el núcleo de la app",
        "len vpravo": "solo a la derecha",
        "len vľavo": "solo a la izquierda",
        "lomka v názve": "barra en el nombre",
        "líši sa": "difiere",
        "líši sa, rovnaký čas": "difiere, misma fecha",
        "macOS zmenu neprijal.": "macOS no ha aceptado el cambio.",
        "malé písmená": "minúsculas",
        "nainštalované": "instalado",
        "napr. --max-size=2G -e 'ssh -p 2222'": "p. ej., --max-size=2G -e 'ssh -p 2222'",
        "napr. firmware.bin": "p. ej., firmware.bin",
        "nedá sa prečítať": "no se puede leer",
        "nedá sa prečítať: %@": "ilegible: %@",
        "neplatný názov servera alebo používateľa": "nombre de servidor o de usuario no válido",
        "nepodarilo sa: %@ (napr. %@)": "fallaron: %@ (p. ej. %@)",
        "nepovinné – napr. ~/.ssh/id_ed25519": "opcional; p. ej., ~/.ssh/id_ed25519",
        "nezhoduje sa: %@": "no coincide: %@",
        "nie je súbor": "no es un archivo",
        "novší vpravo": "más reciente a la derecha",
        "novší vpravo – prepíše sa starším": "más reciente a la derecha; el más antiguo lo sobrescribirá",
        "novší vľavo": "más reciente a la izquierda",
        "novší vľavo – prepíše sa starším": "más reciente a la izquierda; el más antiguo lo sobrescribirá",
        "obrázok sa nedá prečítať": "la imagen no se puede leer",
        "obsah priečinka „%@“": "el contenido de “%@”",
        "odkaz na iný súbor": "enlace a otro archivo",
        "overujem…": "verificando…",
        "označené %@ z %@": "%@ de %@ seleccionados",
        "označené: %@ (%@)": "marcados: %@ (%@)",
        "očakávaný: ": "esperado: ",
        "pokyny pre AI, napr. dátum na začiatok (nepovinné)": "instrucciones para la IA, p. ej. la fecha al principio (opcional)",
        "použiť uložené heslo pre %@": "usar la contraseña guardada para %@",
        "presunúť": "mover",
        "pripojenie na servery (SSH / SFTP)": "conectarse a servidores (SSH / SFTP)",
        "prvý rozdiel je na bajte %@": "la primera diferencia está en el byte %@",
        "prázdny názov": "nombre vacío",
        "prístup odmietnutý": "acceso denegado",
        "pôvodná": "predeterminado",
        "rovnaký názov viackrát": "el mismo nombre más de una vez",
        "rsync sa nepodarilo spustiť: %@": "no se ha podido iniciar rsync: %@",
        "rsync skončil s kódom %@%@": "rsync ha terminado con el código %@%@",
        "rsync vie pracovať len medzi týmto Macom a serverom. V jednom z panelov otvorte lokálny priečinok.": "rsync solo funciona entre este Mac y un servidor. Abre una carpeta local en uno de los paneles.",
        "rsync vie prenášať len medzi týmto Macom a serverom. V jednom z panelov otvorte lokálny priečinok.": "rsync solo puede transferir entre este Mac y un servidor. Abre una carpeta local en uno de los paneles.",
        "rsync zlyhal": "rsync ha fallado",
        "scan_0042_final.pdf → 0042.pdf": "scan_0042_final.pdf → 0042.pdf",
        "sips skončil s chybou %@": "sips ha fallado con el error %@",
        "skopírovať": "copiar",
        "spolu viac ako 30 MB": "más de 30 MB en total",
        "správa.pdf → 2026 správa.pdf": "informe.pdf → 2026 informe.pdf",
        "správa.pdf → správa kópia.pdf": "informe.pdf → informe copia.pdf",
        "ssh v macOS tento formát nevie čítať. Preveďte ho na formát OpenSSH:\n\nbrew install putty\nputtygen kluc.ppk -O private-openssh -o ~/.ssh/kluc\n\na potom vyberte prevedený súbor.": "ssh en macOS no puede leer este formato. Conviértelo al formato OpenSSH:\n\nbrew install putty\nputtygen key.ppk -O private-openssh -o ~/.ssh/key\n\ny luego elige el archivo convertido.",
        "súbor sa nenašiel": "no se ha encontrado el archivo",
        "súbor už existuje": "el archivo ya existe",
        "súčasť macOS": "incluido en macOS",
        "taký priečinok v archíve nie je": "esa carpeta no existe en el archivo comprimido",
        "tento typ súboru AI neprečíta": "la IA no lee este tipo de archivo",
        "text je väčší ako 200 kB": "texto de más de 200 kB",
        "text vnútri súborov (nepovinné) – veľkosť písmen nerozhoduje": "texto dentro de los archivos (opcional); no distingue mayúsculas y minúsculas",
        "text, ktorý sa má v názve nahradiť": "texto que reemplazar en el nombre",
        "to isté ešte raz": "lo mismo otra vez",
        "už existuje": "ya existe",
        "vlastný server": "servidor propio",
        "vložte kľúč": "pega la clave",
        "voľné %@": "%@ libres",
        "vstavaný v macOS: funguje s obmedzeniami, odporúča sa 3.1 alebo novší": "integrado en macOS: funciona con limitaciones; se recomienda la 3.1 o posterior",
        "vzory oddelené čiarkou, napr. *.tmp, node_modules": "patrones separados por comas, p. ej., *.tmp, node_modules",
        "zariadeniu došlo miesto": "el dispositivo no tiene espacio",
        "zhoduje sa: %@": "coincide: %@",
        "zostáva %@": "quedan %@",
        "Áno, pripojiť": "Sí, conectar",
        "Úloha uložená – nájdete ju v menu Úlohy.": "Tarea guardada; la encontrarás en el menú Tareas.",
        "Úlohy": "Tareas",
        "Úpravy": "Edición",
        "Čaká vo fronte": "En espera en la cola",
        "Čakám na odpoveď…": "Esperando la respuesta…",
        "Červená": "Rojo",
        "Čo do AI vložíte, spracuje daná služba podľa svojich podmienok. Citlivé a firemné súbory posielajte len tam, kde to smiete (napr. do firemného ChatGPT).": "Todo lo que pasas a una IA lo procesa ese servicio según sus condiciones. Envía archivos confidenciales y de empresa solo donde tengas permiso (p. ej., el ChatGPT de tu empresa).",
        "Čo má AI so súbormi urobiť?": "¿Qué debe hacer la IA con los archivos?",
        "Čo zaberá miesto": "Qué ocupa espacio",
        "Čo zaberá miesto…": "Qué ocupa espacio…",
        "Čítam archív…": "Leyendo el archivo comprimido…",
        "časť názvu, alebo maska s * a ? (napr. *.jpg)": "parte del nombre o una máscara con * y ? (p. ej., *.jpg)",
        "čím (prázdne = odstrániť)": "por qué (vacío = quitar)",
        "číslic:": "dígitos:",
        "Ďalšia karta": "Pestaña siguiente",
        "Ďalšie možnosti": "Más opciones",
        "Ďalšie voľby": "Otras opciones",
        "Ťahaním zväčšíte alebo zmenšíte výpis pod panelmi": "Arrastra para agrandar o reducir la salida bajo los paneles",
        "Žiadne duplicity sa nenašli.": "No se han encontrado duplicados.",
        "Žiadne prenosy": "No hay transferencias",
        "Žiadne súbory.": "No hay archivos.",
        "Žltá": "Amarillo",
        "„%@“ nie je platná adresa. Server zadajte ako user@server:/cesta – názov smie obsahovať písmená, číslice, bodky a pomlčky a nesmie pomlčkou začínať.": "“%@” no es una dirección válida. Introduce el servidor como usuario@servidor:/ruta; el nombre puede contener letras, dígitos, puntos y guiones y no puede empezar por guion.",
        "„%@“ sa nedá otvoriť ako PDF.": "“%@” no se puede abrir como PDF.",
        "„%@“ sa nedá otvoriť ako obrázok.": "“%@” no se puede abrir como imagen.",
        "„%@“ sa nedá otvoriť.": "No se puede abrir “%@”.",
        "„%@“ sa nepodarilo previesť do PDF (LibreOffice).": "No se ha podido convertir “%@” a PDF (LibreOffice).",
        "„%@“ sa nepodarilo previesť.": "No se ha podido convertir “%@”.",
        "„%@“ už v priečinku je": "“%@” ya está en la carpeta",
        "„%@“ v cieli už je": "“%@” ya existe en el destino",
        "„%@“ v cieli už je  (%@ z %@)": "“%@” ya existe en el destino  (%@ de %@)",
        "„Ukázať vo Finderi“ otvárať v Rsync Commanderi": "Abrir “Mostrar en Finder” en Rsync Commander",
        "„Ukázať vo Finderi“ v iných aplikáciách (napr. stiahnuté súbory v prehliadači) otvorí priečinok v paneli tejto appky a položku v ňom označí. Vo Finderi samotnom sa priečinky otvárajú ďalej vo Finderi a príkaz open v Termináli ich tiež pošle Finderu – macOS iné nastavenie pre priečinky nedovolí. Vypnutím sa vráti Finder.": "“Mostrar en Finder” en otras apps (como las descargas de un navegador) abre la carpeta en un panel de esta app y selecciona allí el ítem. Dentro del propio Finder las carpetas siguen abriéndose en Finder, y el comando open en Terminal también las envía a Finder: macOS no permite otro ajuste para las carpetas. Al desactivarlo vuelve Finder.",
        "✓ %@ nahrané na server (%@)": "✓ %@ subido al servidor (%@)",
        "✓ Funguje. Odpoveď: %@": "✓ Funciona. Respuesta: %@",
        "✓ Hotovo": "✓ Hecho",
        "✓ Kľúč je uložený v Kľúčenke.": "✓ La clave está guardada en el Llavero.",
        "✓ Nainštalovaný: %@": "✓ Instalado: %@",
        "✓ Odoslané.": "✓ Enviado.",
        "✓ Stiahnuté do „%@“.": "✓ Guardado en “%@”.",
        "✓ Súbory sú rovnaké.": "✓ Los archivos son idénticos.",
        "✓ Súčet sa zhoduje.": "✓ La suma de comprobación coincide.",
        "✓ Už je medzi obľúbenými": "✓ Ya está en Favoritos",
        "✓ Všetky súčty sa zhodujú (%@).": "✓ Todas las sumas de comprobación coinciden (%@).",
        "✓ Zhoduje sa": "✓ Coinciden",
        "✓ zhoduje sa": "✓ coincide",
        "✓ „%@“ už je medzi obľúbenými": "✓ “%@” ya está en Favoritos",
        "✗ %@ sa nepodarilo nahrať na server": "✗ No se ha podido subir %@ al servidor",
        "✗ nezhoduje sa": "✗ no coincide",
        "Presunúť označené súbory (%@) do koša?": "¿Mover los archivos marcados (%@) a la Papelera?",
        "Súbory (%@): %@%@": "Archivos (%@): %@%@",
        "Spýtať sa AI na označené súbory (%@)…": "Preguntar a la IA sobre los archivos seleccionados (%@)…",
        "Vytvoriť PDF z označených súborov (%@)": "Crear PDF a partir de los archivos seleccionados (%@)",
        "Hotovo, súborov: %@.": "Hecho, archivos: %@.",
        "Prebieha prenos": "Hay una transferencia en curso",
        "Prebiehajú prenosy (%@)": "Transferencias en curso (%@)",
        "položiek: %@": "ítems: %@",
        "filter: %@ z %@": "filtro: %@ de %@",
        "Položky (%@) z %@": "Elementos (%@) de %@",
        "Zmazať položky (%@)?": "¿Eliminar los elementos (%@)?",
        "položky (%@)": "elementos (%@)",
        "Presunúť položky (%@) do koša?": "¿Mover los elementos (%@) a la Papelera?",
        "Položiek v súbore: %@. Pridajú sa tie, ktoré ešte nemáte; existujúce položky, porty, kľúče ani heslá sa neprepíšu.": "Elementos en el archivo: %@. Se añadirán los que aún no tengas; los elementos, puertos, claves y contraseñas existentes no se sobrescriben.",
        "Zmenených názvov: %@ z %@.": "Nombres que cambiarán: %@ de %@.",
        "Odoslať obsah položiek (%@) do %@?": "¿Enviar el contenido de los elementos (%@) a %@?",
        "AI navrhla názvy (%@) – skontrolujte ich v tabuľke a potom Premenovať.": "La IA propuso nombres (%@): revísalos en la tabla y luego Renombrar.",
        "⚠︎ Rozdielov: %@": "⚠︎ Diferencias: %@",
        "\nOverenie – rozdielov: %@.\n": "\nVerificación – diferencias: %@.\n",
        "Overenie našlo rozdiely (%@)%@": "La verificación ha encontrado diferencias (%@)%@",
        " – zariadenie odpovedá: %@": " – el dispositivo responde: %@",
        "K portu nemáte prístup.": "No tiene acceso al puerto.",
        "Koniec: Ctrl-A, potom K a Y. Break (napr. obnova hesla): Ctrl-A, potom B.": "Salir: Ctrl-A, luego K e Y. Break (p. ej. recuperar la contraseña): Ctrl-A, luego B.",
        "Konzola switcha, routera a podobných zariadení cez USB konzolový kábel. Appka kábel nájde sama, zistí rýchlosť linky a otvorí konzolu v termináli (Nastavenia → AI → Terminál).": "Consola de un switch, router o dispositivo similar mediante un cable de consola USB. La app encuentra el cable, detecta la velocidad de la línea y abre la consola en un terminal (Ajustes → IA → Terminal).",
        "Kábel:": "Cable:",
        "Nenašiel sa žiadny kábel – zapojte USB konzolový kábel": "No se encontró ningún cable – conecte un cable de consola USB",
        "Otvoriť konzolu": "Abrir consola",
        "Port používa iný program (napr. už otvorená konzola).": "Otro programa está usando el puerto (p. ej. una consola ya abierta).",
        "Rýchlosť:": "Velocidad:",
        "Sériová konzola": "Consola serie",
        "Sériová konzola…": "Consola serie…",
        "USB sériový port": "Puerto serie USB",
        "Uložiť záznam relácie do priečinka panela": "Guardar un registro de la sesión en la carpeta del panel",
        "V systéme chýba program screen.": "Falta el programa screen en el sistema.",
        "Zariadenie neodpovedalo – konzola je na 9600 b/s. Ak v nej nič nevidíte, stlačte Enter, prípadne zvoľte inú rýchlosť.": "El dispositivo no respondió – la consola está a 9600 b/s. Si no ve nada en ella, pulse Intro o elija otra velocidad.",
        "Zistiť automaticky": "Detectar automáticamente",
        "Zisťujem rýchlosť linky…": "Detectando la velocidad de la línea…",
        "Záznam sa ukladá do priečinka na disku – otvorte ho v paneli.": "El registro se guarda en una carpeta del disco – abra una en el panel.",
        "konzola": "consola",
        "✓ Konzola je otvorená (%@ b/s).": "✓ La consola está abierta (%@ b/s).",
        "✓ Rýchlosť %@ b/s": "✓ Velocidad %@ b/s",
        "Overuje sa obsah kontrolnými súčtami…": "Verificando el contenido con sumas de comprobación…",
        " · overené": " · verificado",
        "Po prenose sa zdroj a cieľ porovnávajú kontrolnými súčtami. Pri veľkých súboroch to chvíľu trvá.": "Tras la transferencia, el origen y el destino se comparan con sumas de comprobación. Con archivos grandes tarda un poco.",
        "Zdroj a cieľ sa po prenose zhodujú (overené kontrolnými súčtami).": "El origen y el destino coinciden tras la transferencia (verificado con sumas de comprobación).",
        "Terminálová verzia…":
            "Versión de Terminal…",
        "Dva panely ako v mc (F5 kopírovať, F10 koniec):":
            "Dos paneles como en mc (F5 copiar, F10 salir):",
        "Terminálová verzia (rscc)":
            "Versión de Terminal (rscc)",
        "V Termináli môžete kopírovať, presúvať, zrkadliť a overovať aj bez okna – s tými istými obľúbenými a servermi, napríklad:":
            "En Terminal puede copiar, mover, reflejar y verificar también sin la ventana, con los mismos favoritos y servidores, por ejemplo:",
        "Príkaz má dve mená: rscc a rsync-commander-cli. Celý návod: man rscc alebo rscc --help.":
            "El comando tiene dos nombres: rscc y rsync-commander-cli. Manual completo: man rscc o rscc --help.",
        "Chýba Python 3 – rscc ho potrebuje. Nainštalujte ho v Termináli jedným z príkazov:":
            "Falta Python 3, que rscc necesita. Instálelo en Terminal con uno de estos comandos:",
        "Príkaz je pripravený: %@":
            "El comando está listo: %@",
        "~/.local/bin/rscc dnes ukazuje inam: %@":
            "~/.local/bin/rscc apunta ahora a otro sitio: %@",
        "Pridať príkaz rscc":
            "Añadir el comando rscc",
        "Príkaz rscc sa nepodarilo pridať":
            "No se pudo añadir el comando rscc",
        "%@ už existuje a nie je to odkaz – appka ho neprepíše.":
            "%@ ya existe y no es un enlace: la app no lo sobrescribirá.",
        "V balíku appky chýba rscc.py.":
            "Falta rscc.py en el paquete de la app.",
        "Príkaz rscc je pridaný":
            "El comando rscc se ha añadido",
        "Otvorte nové okno Terminálu a skúste: rscc --help":
            "Abra una nueva ventana de Terminal e inténtelo: rscc --help",
        "Priečinok ~/.local/bin ešte nie je v PATH. Pridajte do ~/.zprofile tento riadok a otvorte nové okno Terminálu:":
            "La carpeta ~/.local/bin aún no está en PATH. Añada esta línea a ~/.zprofile y abra una nueva ventana de Terminal:",
        "Nezabudnite ešte nainštalovať Python 3 (brew install python alebo xcode-select --install).":
            "No olvide instalar también Python 3 (brew install python o xcode-select --install).",
        "Terminál: samotné rscc otvorí dva panely (inak len príkazy; panely vždy cez rscc ui)":
            "Terminal: rscc solo abre los dos paneles (si no, solo muestra los comandos; los paneles siempre se abren con rscc ui)",
        "Platí pre príkaz rscc v Termináli. Zapnuté: samotné rscc otvorí dvojpanelové rozhranie. Vypnuté: vypíše prehľad príkazov. Príkazy ako rscc copy, skripty a cron sa správajú vždy rovnako. To isté nastavíte aj príkazom rscc ui --default / --no-default alebo v paneloch cez F9.":
            "Se aplica al comando rscc en Terminal. Activado: rscc solo abre la interfaz de dos paneles. Desactivado: muestra la lista de comandos. Comandos como rscc copy, los scripts y cron se comportan siempre igual. También puede cambiarlo con rscc ui --default / --no-default, o en los paneles con F9.",
        "jednorazovo":
            "una sola vez",
        "každý deň o %@":
            "cada día a las %@",
        "o %@":
            "a las %@",
        "každých %@ h":
            "cada %@ h",
        "Po":
            "Lu",
        "Ut":
            "Ma",
        "St":
            "Mi",
        "Št":
            "Ju",
        "Pi":
            "Vi",
        "So":
            "Sá",
        "Ne":
            "Do",
        "dnes %@":
            "hoy %@",
        "zajtra %@":
            "mañana %@",
        "Zmeškaný prenos „%@“":
            "Transferencia perdida «%@»",
        "Mal sa spustiť %@, keď appka nebežala.":
            "Debía iniciarse %@ cuando la app no estaba en marcha.",
        "Spustiť teraz":
            "Ejecutar ahora",
        "Prenos sa spustí o 2 minúty":
            "La transferencia comienza en 2 minutos",
        "Zdroj sa nenašiel: %@":
            "No se encontró el origen: %@",
        "Disk %@ nie je pripojený.":
            "El disco %@ no está montado.",
        "Prenos sa nepodarilo spustiť.":
            "No se pudo iniciar la transferencia.",
        "Zrušené.":
            "Cancelado.",
        "Prenos „%@“ zlyhal – skúsim to znova o 5 minút":
            "La transferencia «%@» falló – lo intentaré de nuevo en 5 minutos",
        "Pokus %@ zo %@: %@":
            "Intento %@ de %@: %@",
        "Naplánovaný prenos „%@“ je hotový":
            "La transferencia programada «%@» ha terminado",
        "Naplánovaný prenos „%@“ zlyhal":
            "La transferencia programada «%@» falló",
        "O chvíľu":
            "En un momento",
        "Jednorazovo v čase":
            "Una vez a una hora concreta",
        "Každý deň":
            "Cada día",
        "Vo vybrané dni":
            "En días elegidos",
        "Opakovane každých N hodín":
            "Repetir cada N horas",
        "Naplánovať prenos":
            "Programar transferencia",
        "Zmeniť čas prenosu":
            "Cambiar la hora de la transferencia",
        "Appka musí v tom čase bežať (stačí v menu lište). Kým je niečo naplánované, Mac neprejde do spánku sám od seba – obrazovka zhasnúť môže, zatvorenie veka ho však uspí. Keď spojenie so serverom zlyhá alebo disk nie je pripojený, appka to skúsi znova 3-krát po 5 minútach.":
            "La app debe estar en marcha a esa hora (basta con la barra de menús). Mientras haya algo programado, el Mac no se suspende por sí solo: la pantalla puede apagarse, pero al cerrar la tapa se suspende. Si falla la conexión con el servidor o el disco no está montado, la app lo reintenta 3 veces con 5 minutos de diferencia.",
        "Zrkadlenie zmaže v cieli súbory, ktoré v zdroji nie sú – v naplánovanom čase sa už nebude pýtať.":
            "El espejo borra en el destino los archivos que no están en el origen; a la hora programada ya no preguntará.",
        "minút":
            "minutos",
        "hodín":
            "horas",
        "Kedy:":
            "Cuándo:",
        "O:":
            "En:",
        "Čas:":
            "Hora:",
        "Dni:":
            "Días:",
        "Každých:":
            "Cada:",
        "Naplánovať":
            "Programar",
        "Tento čas už prešiel":
            "Esa hora ya pasó",
        "Zvoľte čas v budúcnosti.":
            "Elija una hora en el futuro.",
        "Prvé spustenie: %@":
            "Primera ejecución: %@",
        "Vyberte aspoň jeden deň.":
            "Elija al menos un día.",
        "Tento čas už prešiel.":
            "Esa hora ya pasó.",
        "Zmeniť čas":
            "Cambiar hora",
        "Zrušiť naplánovanie":
            "Cancelar programación",
        "Práve beží":
            "En marcha ahora",
        "Ďalší pokus %@":
            "Próximo intento %@",
        "Naplánované na %@":
            "Programada para %@",
        "Už sa nespustí":
            "Ya no se ejecutará",
        "Zrušiť naplánovaný prenos „%@“?":
            "¿Cancelar la transferencia programada «%@»?",
        "Nechať":
            "Conservar",
        "Je naplánovaný prenos":
            "Hay una transferencia programada",
        "Naplánované prenosy (%@)":
            "Transferencias programadas (%@)",
        "Kým je appka vypnutá, naplánované prenosy sa nespustia. Najbližší: „%@“ %@. Po ďalšom spustení sa appka na zmeškané opýta.":
            "Mientras la app no esté en marcha, las transferencias programadas no se iniciarán. Próxima: «%@» %@. La próxima vez que se inicie la app, preguntará por las perdidas.",
        "Ukončiť":
            "Salir",
        "⏰ Naplánované (%@) – najbližší %@…":
            "⏰ Programadas (%@) – próxima %@…",
        "Naplánovať prenos…":
            "Programar transferencia…",
        "Naplánované prenosy…":
            "Transferencias programadas…",
        "Naplánované: „%@“ %@ – vidno ho v okne Prenosy.":
            "Programada: «%@» %@ – se ve en la ventana Transferencias.",
        "Naplánovať…":
            "Programar…",
        "Prepísať len staršie súbory (novšie v cieli nechať)":
            "Sobrescribir solo los archivos más antiguos (conservar los más nuevos en el destino)",
        "Neprepisovať súbory, ktoré v cieli už sú":
            "No sobrescribir los archivos que ya existen en el destino",
        "Po prenose overiť obsah kontrolnými súčtami":
            "Tras la transferencia, verificar el contenido con sumas de verificación",
        "Jedna aktuálna kópia – zmenené súbory sa prepíšu":
            "Una copia actual – los archivos modificados se sobrescriben",
        "Kópia + staré verzie bokom (_verzie/dátum)":
            "Copia + versiones antiguas aparte (_verzie/fecha)",
        "Každý beh do nového priečinka s dátumom (snímky)":
            "Cada ejecución en una carpeta nueva con fecha (instantáneas)",
        "posledných snímok (staršie sa zmažú)":
            "últimas instantáneas (las más antiguas se eliminan)",
        "Ako ukladať:":
            "Cómo guardar:",
        "Ponechať:":
            "Conservar:",
        "Súbory v cieli:":
            "Archivos en el destino:",
        "Cieľ je vždy jedna aktuálna kópia. Zmenené súbory sa prepíšu, nedokončený súbor sa pri ďalšom behu dokončí.":
            "El destino es siempre una única copia actual. Los archivos modificados se sobrescriben; un archivo sin terminar se completa en la siguiente ejecución.",
        "Pred prepísaním alebo zmazaním sa stará verzia súboru presunie do priečinka _verzie/dátum v cieli – nič sa nestratí. Staré verzie zaberajú miesto; zmazať ich môžete kedykoľvek.":
            "Antes de sobrescribirse o eliminarse, la versión antigua de un archivo se mueve a la carpeta _verzie/fecha del destino: no se pierde nada. Las versiones antiguas ocupan espacio; puede eliminarlas cuando quiera.",
        "Každá záloha je v novom priečinku s dátumom a časom. Nezmenené súbory sa len prepoja s predošlou zálohou (nezaberajú miesto znova). Funguje na diskoch s pevnými odkazmi (APFS, ext4, NTFS) a na serveroch; na FAT/exFAT sa kopíruje všetko.":
            "Cada copia de seguridad va a una carpeta nueva con la fecha y la hora. Los archivos sin cambios solo se enlazan con la copia anterior (no vuelven a ocupar espacio). Funciona en discos con enlaces físicos (APFS, ext4, NTFS) y en servidores; en FAT/exFAT se copia todo.",
        "staré verzie v _verzie":
            "versiones antiguas en _verzie",
        "snímky %@/%@":
            "instantáneas %@/%@",
        "len relatívna cesta bez „..“":
            "solo ruta relativa, sin «..»",
        "len ../meno":
            "solo ../nombre",
        "Appka beží z obrazu disku alebo z dočasného miesta. Presuňte ju najprv do priečinka Aplikácie a potom príkaz pridajte znova.":
            "La app se ejecuta desde una imagen de disco o una ubicación temporal. Muévala primero a la carpeta Aplicaciones y vuelva a añadir el comando.",
        "Ukladať heslá k serverom do Kľúčenky":
            "Guardar las contraseñas de servidores en el Llavero",
        "Zmeniť pre celý Mac…":
            "Cambiar para todo el Mac…",
        "Vypnuté: heslo k serveru sa nikdy neuloží ani nepoužije z Kľúčenky – appka sa pýta zakaždým. Vypnúť si to môže každý sám; zapnúť len vtedy, keď to správca Macu nezakázal.":
            "Desactivado: la contraseña de un servidor nunca se guarda ni se usa desde el Llavero: la app la pide cada vez. Cada usuario puede desactivarlo por sí mismo; solo se puede activar si el administrador del Mac no lo ha prohibido.",
        "Pre všetkých používateľov tohto Macu: povolené":
            "Para todos los usuarios de este Mac: permitido",
        "Pre všetkých používateľov tohto Macu: zakázané správcom":
            "Para todos los usuarios de este Mac: prohibido por el administrador",
        "Zmazať aj uložené heslá k serverom?":
            "¿Eliminar también las contraseñas de servidor guardadas?",
        "Zmažú sa len heslá k serverom vo vašej Kľúčenke (API kľúče k AI ostanú). Ostatní používatelia tohto Macu majú vlastné Kľúčenky – svoje uložené heslá si musí každý zmazať sám. Nech ich zmažete alebo nie, kým je ukladanie vypnuté, appka ich nepoužije.":
            "Solo se eliminarán las contraseñas de servidor de su Llavero (las claves API de la IA se conservan). Los demás usuarios de este Mac tienen su propio Llavero: cada uno debe eliminar él mismo sus contraseñas guardadas. Las elimine o no, la app no las usará mientras el guardado esté desactivado.",
        "Zmazať moje uložené heslá":
            "Eliminar mis contraseñas guardadas",
        "Zmazané heslá k serverom: %@":
            "Contraseñas de servidor eliminadas: %@",
        "Povoliť uložené heslá na tomto Macu?":
            "¿Permitir las contraseñas guardadas en este Mac?",
        "Zakázať uložené heslá pre všetkých používateľov tohto Macu?":
            "¿Prohibir las contraseñas guardadas para todos los usuarios de este Mac?",
        "Používatelia si potom môžu heslá k serverom ukladať do svojich Kľúčeniek (každý si to môže sám vypnúť).":
            "Los usuarios podrán entonces guardar las contraseñas de servidor en sus propios Llaveros (cada uno puede desactivarlo por sí mismo).",
        "Žiadny používateľ tohto Macu si heslo k serveru neuloží ani nepoužije z Kľúčenky – appka sa bude pýtať zakaždým. Zrušiť to môže len správca.":
            "Ningún usuario de este Mac guardará una contraseña de servidor ni la usará desde el Llavero: la app la pedirá cada vez. Solo un administrador puede revertirlo.",
        "macOS sa opýta na heslo správcu. Nastavenie sa zapíše do %@.":
            "macOS pedirá la contraseña de un administrador. El ajuste se escribe en %@.",
        "Povoliť…":
            "Permitir…",
        "Zakázať…":
            "Prohibir…",
        "Už beží iný prenos": "Ya hay otra transferencia en curso",
        "„%@“ môže začať hneď popri ňom, alebo počkať vo fronte, kým skončí to, čo beží teraz. Prenosy vo fronte idú po jednom.": "“%@” puede empezar ahora mismo a la vez, o esperar en la cola a que termine lo que se está ejecutando. Las transferencias en cola se ejecutan de una en una.",
        "Do fronty": "A la cola",
        "Nabudúce sa nepýtať (dá sa zmeniť v Nastaveniach)": "No volver a preguntar (se puede cambiar en Ajustes)",
        "Posunúť vo fronte dopredu": "Adelantar en la cola",
        "Posunúť vo fronte dozadu": "Retrasar en la cola",
        "Opýtať sa": "Preguntar",
        "Zaradiť do fronty": "Poner en la cola",
        "Spustiť hneď popri ňom": "Iniciar ahora a la vez",
        "Prenos vo fronte počká, kým skončí všetko, čo bežalo, keď ste ho zadali, a prenosy pred ním vo fronte. V okne Prenosy sa dá spustiť hneď alebo posunúť vo fronte.": "Una transferencia en cola espera a que terminen todas las que estaban en curso cuando la añadió y las que van delante en la cola. En la ventana Transferencias puede iniciarla de inmediato o moverla en la cola.",
        "Keď už beží iný prenos:": "Cuando ya hay otra transferencia en curso:",
        "Beží prenosov: %@": "Transferencias en curso: %@",
        "Čaká vo fronte: %@": "En cola: %@",
        "Beží viac prenosov naraz: ktorý ukázať vo výpise a v riadku s priebehom": "Hay varias transferencias en curso: cuál mostrar en la salida y en la fila de progreso",
        "Rsync Commander ako nástroj pre AI (MCP)": "Rsync Commander como herramienta para la IA (MCP)",
        "Claude Desktop, Claude Code a ďalšie aplikácie s podporou MCP môžu Rsync Commander používať ako nástroj: prezrieť priečinky aj na serveri, porovnať ich, kopírovať s overením kontrolnými súčtami a povedať, ktorý prenos zlyhal a prečo. Pred každým krokom sa vás aplikácia opýta. Presun a zrkadlenie (mažú súbory) sú vypnuté, kým ich nepovolíte (--allow-changes). Heslá k serverom sa berú len z Kľúčenky.": "Claude Desktop, Claude Code y otras aplicaciones compatibles con MCP pueden usar Rsync Commander como herramienta: explorar carpetas, también en servidores, compararlas, copiar con verificación por sumas de comprobación y decir qué transferencia falló y por qué. La aplicación le pregunta antes de cada paso. Mover y reflejar (borran archivos) están desactivados hasta que los permita (--allow-changes). Las contraseñas de los servidores se toman solo del Llavero.",
        "Claude Desktop, Claude Code a ďalšie aplikácie s podporou MCP môžu Rsync Commander používať ako nástroj: prezrieť priečinky aj na serveri, porovnať ich, kopírovať s overením kontrolnými súčtami a povedať, ktorý prenos zlyhal a prečo. Pred každým krokom sa vás aplikácia opýta. Presun a zrkadlenie (mažú súbory) sú vypnuté, kým ich nepovolíte (--allow-changes). Heslá k serverom sa berú len z peňaženky systému.": "Claude Desktop, Claude Code y otras aplicaciones compatibles con MCP pueden usar Rsync Commander como herramienta: explorar carpetas, también en servidores, compararlas, copiar con verificación por sumas de comprobación y decir qué transferencia falló y por qué. La aplicación le pregunta antes de cada paso. Mover y reflejar (borran archivos) están desactivados hasta que los permita (--allow-changes). Las contraseñas de los servidores se toman solo del almacén de contraseñas del sistema.",
        "Príklady: „Zálohuj priečinok Dokumenty na server zaloha:/data a over, že dorazil celý.“ · „Porovnaj ~/Projekty s kópiou na serveri a povedz, čo na nej chýba.“ · „Ktorý prenos dnes zlyhal a prečo?“ · „Nájdi v Stiahnutých všetky PDF faktúry.“": "Ejemplos: «Haz una copia de la carpeta Documentos en el servidor backup:/data y comprueba que llegó completa.» · «Compara ~/Proyectos con la copia del servidor y dime qué falta allí.» · «¿Qué transferencia falló hoy y por qué?» · «Busca todas las facturas PDF en Descargas.»",
        "Skopírovať príkaz pre Claude Code": "Copiar el comando para Claude Code",
        "Skopírovať nastavenie pre Claude Desktop": "Copiar la configuración para Claude Desktop",
        "Chýba Python 3 – nainštalujte ho (brew install python alebo xcode-select --install) a skúste znova.": "Falta Python 3: instálelo (brew install python o xcode-select --install) e inténtelo de nuevo.",
        "✓ Skopírované. Vložte príkaz do Terminálu (raz) a v Claude Code sa objavia nástroje Rsync Commandera.": "✓ Copiado. Pegue el comando en Terminal (una vez) y las herramientas de Rsync Commander aparecerán en Claude Code.",
        "✓ Skopírované. Vložte príkaz do terminálu (raz) a v Claude Code sa objavia nástroje Rsync Commandera.": "✓ Copiado. Pegue el comando en un terminal (una vez) y las herramientas de Rsync Commander aparecerán en Claude Code.",
        "✓ Skopírované. V Claude Desktop: Nastavenia → Developer → Edit Config, vložte časť „rsync-commander“ do „mcpServers“ a Claude reštartujte.": "✓ Copiado. En Claude Desktop: Ajustes → Developer → Edit Config, pegue la parte «rsync-commander» dentro de «mcpServers» y reinicie Claude.",
        "Príkaz rscc sa nenašiel – nainštalujte balík rsync-commander-cli.": "No se encontró el comando rscc: instale el paquete rsync-commander-cli.",
        "„%@“ je medzi označenými viackrát (z rôznych priečinkov). Do jedného priečinka sa naraz preniesť nedajú – jedna by prepísala druhú. Označte len jednu z nich.": "«%@» está seleccionado varias veces (de carpetas distintas). No pueden ir a la vez a una misma carpeta: uno sobrescribiría al otro. Seleccione solo uno.",
        "Do zoznamu výsledkov sa kopírovať nedá": "No se puede copiar a una lista de resultados",
        "Do zoznamu výsledkov sa vložiť nedá – otvorte priečinok": "No se puede pegar en una lista de resultados: abra una carpeta",
        "Duplicity (%@ skupín)": "Duplicados (%@ grupos)",
        "Hľadanie: %@": "Búsqueda: %@",
        "Hromadné premenovanie funguje v priečinku": "El cambio de nombre por lotes funciona en una carpeta",
        "Položky v zozname výsledkov sú z rôznych priečinkov. Premenujte ich jednotlivo (F2), alebo otvorte ich priečinok.": "Los elementos de la lista de resultados son de carpetas distintas. Cámbieles el nombre uno a uno (F2) o abra su carpeta.",
        "Stlačte ⌫ – vrátite sa do priečinka, z ktorého sa hľadalo.": "Pulse ⌫ para volver a la carpeta en la que se buscó.",
        "Stlačte Backspace – vrátite sa do priečinka, z ktorého sa hľadalo.": "Pulse Retroceso para volver a la carpeta en la que se buscó.",
        "V druhom paneli otvorte priečinok, kam sa má kopírovať.": "Abra la carpeta de destino en el otro panel.",
        "V zozname výsledkov sa priečinok vytvoriť nedá": "No se puede crear una carpeta en una lista de resultados",
        "Viac položiek má rovnaký názov": "Varios elementos tienen el mismo nombre",
        "Všetky do panela": "Todos al panel",
        "Všetky duplicity sa ukážu v paneli ako zoznam – dajú sa porovnať, kopírovať či mazať ako v priečinku. ⌫ sa vráti do priečinka.": "Todos los duplicados se muestran en el panel como lista: compárelos, cópielos o bórrelos como en una carpeta. ⌫ vuelve a la carpeta.",
        "Všetky duplicity sa ukážu v paneli ako zoznam – dajú sa porovnať, kopírovať či mazať ako v priečinku. Backspace sa vráti do priečinka.": "Todos los duplicados se muestran en el panel como lista: compárelos, cópielos o bórrelos como en una carpeta. Retroceso vuelve a la carpeta.",
        "Všetky nájdené položky sa ukážu v paneli ako zoznam – dajú sa kopírovať, presúvať, mazať či premenovať ako v priečinku. ⌫ sa vráti do priečinka.": "Todos los elementos encontrados se muestran en el panel como lista: cópielos, muévalos, bórrelos o cámbieles el nombre como en una carpeta. ⌫ vuelve a la carpeta.",
        "Všetky nájdené položky sa ukážu v paneli ako zoznam – dajú sa kopírovať, presúvať, mazať či premenovať ako v priečinku. Backspace sa vráti do priečinka.": "Todos los elementos encontrados se muestran en el panel como lista: cópielos, muévalos, bórrelos o cámbieles el nombre como en una carpeta. Retroceso vuelve a la carpeta.",
        "výsledky – ⌫ späť do priečinka": "resultados: ⌫ vuelve a la carpeta",
        "výsledky – Backspace späť do priečinka": "resultados: Retroceso vuelve a la carpeta",
        "Zobraziť v paneli": "Mostrar en el panel",
        "Označte v zozname výsledkov súbory alebo priečinky, ktoré chcete %@.": "Seleccione en la lista de resultados los archivos o carpetas que quiere %@.",
        "Viac…": "Más…",
        "Menej": "Menos",
        "AI neodpovedala v očakávanom tvare – skúste to opísať inak.": "La IA no respondió en el formato esperado: intente describirlo de otra manera.",
        "Odošle sa:": "Se enviará:",
        "Skontrolujte, čo sa odošle, a kliknite na Odoslať.": "Compruebe lo que se enviará y haga clic en Enviar.",
        "Vyplniť (AI)": "Rellenar (IA)",
        "Odošle sa len táto veta do %@.": "Solo se envía esta frase a %@.",
        "Vyplnené – skontrolujte to.": "Rellenado: compruébelo.",
        "Opíšte, čo hľadáte – napr. fotky z leta 2024 väčšie ako 5 MB": "Describa lo que busca, p. ej. fotos del verano de 2024 de más de 5 MB",
        "Opísať slovami, čo vynechať (AI)": "Describir con palabras qué excluir (IA)",
        "Čo vynechať?": "¿Qué excluir?",
        "napr. bez node_modules, dočasných súborov a videí": "p. ej. sin node_modules, archivos temporales ni vídeos",
        "AI nenavrhla žiadne masky.": "La IA no propuso ninguna máscara.",
        "Doplnené: %@": "Añadido: %@",
        "napr. každý pracovný deň o 22:00, nechať 5 verzií": "p. ej. cada día laborable a las 22:00, conservar 5 versiones",
        "Slovami:": "Con palabras:",
        "Vyplnené – skontrolujte čas a dni.": "Rellenado: compruebe la hora y los días.",
        "Zhrnúť (AI)": "Resumir (IA)",
        "Zhrnutie porovnania": "Resumen de la comparación",
        "Odošlú sa len cesty rozdielov (%@), nie obsah súborov, do %@.": "Solo se envían a %2$@ las rutas de las diferencias (%1$@), no el contenido de los archivos.",
        "Roztriediť priečinok (AI)": "Ordenar la carpeta (IA)",
        "Roztriediť priečinok (AI)…": "Ordenar la carpeta (IA)…",
        "Pokyny (nepovinné) – napr. faktúry podľa roku, fotky zvlášť": "Indicaciones (opcional), p. ej. facturas por año, fotos aparte",
        "Navrhnúť": "Proponer",
        "Presunúť do": "Mover a",
        "V priečinku nie sú žiadne súbory.": "La carpeta no contiene archivos.",
        "Navrhnúť odošle len názvy týchto súborov (%@) do %@, nie ich obsah.": "Proponer envía a %2$@ solo los nombres de estos archivos (%1$@), no su contenido.",
        "Priečinok má viac súborov – berie sa prvých %@.": "La carpeta tiene más archivos: se usan los primeros %@.",
        "Vrátiť späť": "Deshacer",
        "Presunúť označené": "Mover lo marcado",
        "AI nenavrhla žiadne presuny.": "La IA no propuso ningún movimiento.",
        "Návrh: %@ súborov do %@ priečinkov. Skontrolujte ho – stĺpec „Presunúť do“ sa dá upraviť, odznačené ostanú na mieste.": "Propuesta: %@ archivos en %@ carpetas. Revísela: la columna «Mover a» se puede editar y lo desmarcado se queda donde está.",
        "Presunuté: %@.": "Movidos: %@.",
        "Kým je okno otvorené, dá sa to vrátiť späť.": "Mientras la ventana esté abierta, se puede deshacer.",
        "Nepresunuté: %@": "No movidos: %@",
        "Vrátené späť.": "Deshecho.",
        "Vrátené späť, okrem %@ súborov (na pôvodnom mieste je už iný súbor).": "Deshecho, salvo %@ archivos (en su lugar original ya hay otro archivo).",
        "Roztriediť sa dá priečinok na tomto počítači": "Solo se puede ordenar una carpeta de este ordenador",
        "Najprv zapnite AI s kľúčom": "Active primero la IA con clave",
        "Roztriedenie navrhuje AI cez API. Nastavte ju v Nastavenia → AI s kľúčom.": "La ordenación la propone la IA mediante una API. Configúrela en Ajustes → IA con clave.",
        "Spustí sa, keď skončia prenosy pred ním.": "Empieza cuando terminen las transferencias anteriores.",
        "Spustiť znova": "Reiniciar",
        "Druhý panel: ": "Otro panel: ",
        "Cieľ:": "Destino:",
        "Vyskúšať spojenie": "Probar la conexión",
        "✓ Spojenie funguje, do priečinka sa dá zapisovať.": "✓ La conexión funciona y se puede escribir en la carpeta.",
        "✗ Server odpovedá, ale priečinok neexistuje alebo sa doň nedá zapisovať.": "✗ El servidor responde, pero la carpeta no existe o no se puede escribir en ella.",
        "Pripojenie zlyhalo (kód %@).": "La conexión falló (código %@).",
        "✗ Disk %@ nie je pripojený.": "✗ El disco %@ no está conectado.",
        "✓ Priečinok existuje a dá sa doň zapisovať.": "✓ La carpeta existe y se puede escribir en ella.",
        "✗ Priečinok neexistuje alebo sa doň nedá zapisovať.": "✗ La carpeta no existe o no se puede escribir en ella.",
        "Zvoľte ako cieľ priečinok na tomto Macu.": "Elija como destino una carpeta de este Mac.",
        "Zvoľte ako cieľ priečinok na tomto počítači.": "Elija como destino una carpeta de este ordenador.",
        "Vynechať z prenosu": "Quitar de la transferencia",
        "\n[vynechané z prenosu: %@]\n": "\n[quitado de la transferencia: %@]\n",
        "Naplánované prenosy": "Transferencias programadas",
        "Naplánované: „%@“ %@": "Programado: «%@» %@",
        "spolu %@": "%@ en total",
        "Otvoriť okno Prenosy": "Abrir la ventana Transferencias",
        "Vymazať dokončené": "Borrar terminadas",
        "Cesta nesmie začínať pomlčkou: %@": "Una ruta no puede empezar con un guion: %@",
        "Súbory s novým riadkom v názve sa na serveri nepočítajú: %@": "Los archivos con un salto de línea en el nombre no se comprueban en el servidor: %@",
        "Názov s novým riadkom sa nedá synchronizovať – skopírujte ho ručne.": "Un nombre con un salto de línea no se puede sincronizar: cópialo manualmente.",
        "Na mieste sieťového disku %@ je teraz pripojený iný server – prenos sa nespustil.": "Ahora hay otro servidor montado en lugar del disco de red %@: la transferencia no se inició.",
        "Na mieste sieťového disku %@ je teraz pripojený iný server – prenos sa zastavil.": "Ahora hay otro servidor montado en lugar del disco de red %@: la transferencia se detuvo.",
        "Sieťový disk %@ nie je pripojený – prenos sa nespustil, aby nič nezapísal na tento počítač.": "El disco de red %@ no está conectado: la transferencia no se inició para no escribir nada en este ordenador.",
        "Sieťový disk %@ medzičasom zmizol – prenos sa zastavil, aby nič nezapísal na tento počítač.": "El disco de red %@ ha desaparecido entretanto: la transferencia se detuvo para no escribir nada en este ordenador.",
        "Sieťové disky odpojené (%@) – znova ich pripojíte v ponuke Disky.": "Discos de red desconectados (%@): vuelve a conectarlos desde el menú Discos.",
        "Sieťový disk %@ sa odpojí po skončení prenosu.": "El disco de red %@ se desconectará cuando termine la transferencia.",
        "Sieťový disk %@ sa nepodarilo odpojiť: %@": "No se pudo desconectar el disco de red %@: %@",
        "Pripojiť znova: %@": "Volver a conectar: %@",
        "Pri odchode panela zo sieťového disku ponúknuť jeho vysunutie": "Ofrecer expulsar un disco de red cuando un panel lo abandona",
        "Vysunúť sieťový disk „%@“?": "¿Expulsar el disco de red «%@»?",
        "Panel z neho odišiel a nepoužíva ho iný panel ani prenos.": "El panel lo ha abandonado y ningún otro panel ni transferencia lo usa.",
        "Nechať pripojený": "Mantener conectado",
        "Nepýtať sa": "No preguntar",
        "Appka musí v tom čase bežať (stačí ikona v oznamovacej oblasti). Kým je niečo naplánované, počítač neprejde do spánku sám od seba – obrazovka zhasnúť môže, zatvorenie veka notebooku ho však uspí. Keď spojenie so serverom zlyhá alebo disk nie je pripojený, appka to skúsi znova 3-krát po 5 minútach.": "La app debe estar en ejecución en ese momento (basta con el icono en la bandeja del sistema). Mientras haya algo programado, el equipo no entra en suspensión por sí solo: la pantalla puede apagarse, pero cerrar la tapa del portátil lo suspende. Si falla la conexión con el servidor o un disco no está montado, la app lo reintenta 3 veces con 5 minutos de intervalo.",
        "Naplánovaný prenos": "Transferencia programada",
        "Používatelia si potom môžu heslá k serverom ukladať do svojich peňaženiek (každý si to môže sám vypnúť).": "Los usuarios podrán entonces guardar las contraseñas de servidor en sus propios monederos (cada uno puede desactivarlo por sí mismo).",
        "Povoliť uložené heslá na tomto počítači?": "¿Permitir las contraseñas guardadas en este equipo?",
        "Pre všetkých používateľov tohto počítača: povolené": "Para todos los usuarios de este equipo: permitido",
        "Pre všetkých používateľov tohto počítača: zakázané správcom": "Para todos los usuarios de este equipo: prohibido por el administrador",
        "Systém nedovolil zabrániť uspaniu – počítač môže zaspať skôr, než sa naplánovaný prenos spustí.": "El sistema no permitió evitar la suspensión: el equipo puede suspenderse antes de que empiece la transferencia programada.",
        "Systém sa opýta na heslo správcu. Nastavenie sa zapíše do %@.": "El sistema pedirá la contraseña de un administrador. El ajuste se escribe en %@.",
        "Ukladať heslá k serverom do peňaženky systému": "Guardar las contraseñas de servidores en el monedero del sistema",
        "Vypnuté: heslo k serveru sa nikdy neuloží ani nepoužije z peňaženky – appka sa pýta zakaždým. Vypnúť si to môže každý sám; zapnúť len vtedy, keď to správca počítača nezakázal.": "Desactivado: la contraseña de un servidor nunca se guarda ni se usa desde el monedero: la app la pide cada vez. Cada usuario puede desactivarlo por sí mismo; solo se puede activar si el administrador del equipo no lo ha prohibido.",
        "Zakázať uložené heslá pre všetkých používateľov tohto počítača?": "¿Prohibir las contraseñas guardadas para todos los usuarios de este equipo?",
        "Zmažú sa len heslá k serverom vo vašej peňaženke (API kľúče k AI ostanú). Ostatní používatelia tohto počítača majú vlastné peňaženky – svoje uložené heslá si musí každý zmazať sám. Nech ich zmažete alebo nie, kým je ukladanie vypnuté, appka ich nepoužije.": "Solo se eliminarán las contraseñas de servidor de su monedero (las claves API de la IA se conservan). Los demás usuarios de este equipo tienen su propio monedero: cada uno debe eliminar él mismo sus contraseñas guardadas. Las elimine o no, la app no las usará mientras el guardado esté desactivado.",
        "Zmeniť pre celý počítač…": "Cambiar para todo el equipo…",
        "Žiadny používateľ tohto počítača si heslo k serveru neuloží ani nepoužije z peňaženky – appka sa bude pýtať zakaždým. Zrušiť to môže len správca.": "Ningún usuario de este equipo guardará una contraseña de servidor ni la usará desde el monedero: la app la pedirá cada vez. Solo un administrador puede revertirlo.",
        "Zatvorením okna appku ukončiť (nebeží na pozadí)": "Salir de la app al cerrar la ventana (sin ejecución en segundo plano)",
        "Naplánované prenosy sa spúšťajú, len kým appka beží.": "Las transferencias programadas solo se inician mientras la app está en ejecución.",
        "Rsync Commander beží aj na pozadí": "Rsync Commander sigue ejecutándose en segundo plano",
        "Po zatvorení okna appka nekončí – ostane ikona v menu lište vpravo hore, kde vidno aj priebeh prenosov. Na Macu s výrezom displeja môže byť ikona schovaná za výrezom, keď je v lište veľa ikon.": "Cerrar la ventana no cierra la app: queda un icono en la barra de menús, arriba a la derecha, que también muestra el progreso de las transferencias. En un Mac con muesca, el icono puede quedar oculto tras la muesca si la barra está llena.",
        "Po zatvorení okna appka nekončí – ostane v Docku a priebeh prenosov ukazuje okno Prenosy.": "Cerrar la ventana no cierra la app: sigue en el Dock y la ventana Transferencias muestra el progreso.",
        "Naplánované prenosy sa spúšťajú, len kým appka beží. Okno znova otvoríte opätovným spustením appky. Zmeniť sa to dá kedykoľvek v Nastavenia → Všeobecné.": "Las transferencias programadas solo se inician mientras la app está en ejecución. Vuelva a abrir la app para recuperar la ventana. Puede cambiarlo en cualquier momento en Ajustes → General.",
        "Nechať bežať na pozadí": "Seguir en segundo plano",
        "Ukončiť pri zatvorení okna": "Salir al cerrar la ventana",
        "Vzhľad": "Apariencia",
        "Súbory a prenosy": "Archivos y transferencias",
        "Súbory": "Archivos",
        "Bezpečnosť": "Seguridad",
        "Terminál": "Terminal",
        "Základ": "Básico",
        "Pri mazaní ponúkať aj „Prepísať a zmazať“": "Al eliminar, ofrecer también «Sobrescribir y eliminar»",
        "Súbor sa pred zmazaním prepíše náhodnými dátami, takže ho bežné záchranné programy neobnovia. Určené pre USB kľúče a pamäťové karty; na SSD to nie je spoľahlivé.": "El archivo se sobrescribe con datos aleatorios antes de eliminarse, así que los programas de recuperación habituales no pueden restaurarlo. Pensado para memorias USB y tarjetas de memoria; en un SSD no es fiable.",
    ]
    static let cs: [String: String] = [
        "\n\nNa niektorých diskoch Kôš nie je – skúste Zmazať natrvalo.": "\n\nNěkteré disky Koš nemají – zkuste Smazat natrvalo.",
        "\n\nNa serveri Kôš nie je – zmazanie sa nedá vrátiť.": "\n\nNa serveru Koš není – smazání nelze vrátit.",
        "\n\nPriečinky sa zmažú aj s celým obsahom.": "\n\nSložky se smažou i s celým obsahem.",
        "\n\nZ Koša sa dajú položky obnoviť, zmazanie natrvalo sa vrátiť nedá.": "\n\nZ Koše lze položky obnovit, trvalé smazání vrátit nelze.",
        "\n\nZdroj sa zmaže hneď po úspešnom prenose.": "\n\nZdroj se smaže ihned po úspěšném přenosu.",
        "\n=== Prenos cez SSH (bez rsyncu) ===\n": "\n=== Přenos přes SSH (bez rsyncu) ===\n",
        "\nOverenie: zdroj a cieľ sa zhodujú.\n": "\nOvěření: zdroj a cíl se shodují.\n",
        "\nPrenesené: %@\n": "\nPřeneseno: %@\n",
        "\n[pokračujem]\n": "\n[pokračuji]\n",
        "\n[pozastavené]\n": "\n[pozastaveno]\n",
        "\n[zmena limitu rýchlosti: %@]\n": "\n[změna limitu rychlosti: %@]\n",
        "\n… a ďalších %@": "\n… a dalších %@",
        "\n→ %@\n\nUloží sa aj aktuálne nastavenie volieb pod panelmi. Úlohu potom spustíte z menu Úlohy.": "\n→ %@\n\nUloží se i aktuální nastavení voleb pod panely. Úlohu pak spustíte z nabídky Úlohy.",
        " (nanečisto)": " (nanečisto)",
        " · nerozhodnuté: %@": " · nerozhodnuto: %@",
        " – zdroj ostal nedotknutý": " – zdroj zůstal nedotčený",
        "%@\n\n%@\n\nSúbor ostáva otvorený v editore – po ďalšom uložení sa nahrávanie skúsi znova.": "%@\n\n%@\n\nSoubor zůstává otevřený v editoru – po dalším uložení se nahrání zkusí znovu.",
        "%@\n\nNajčastejšie ho ešte používa iná aplikácia alebo prebiehajúci prenos.": "%@\n\nNejčastěji ho ještě používá jiná aplikace nebo probíhající přenos.",
        "%@\n\nUž prenesené súbory ostanú na mieste. Keď ten istý prenos spustíte znova, rsync preskočí hotové súbory a naviaže tam, kde skončil.": "%@\n\nUž přenesené soubory zůstanou na místě. Když stejný přenos spustíte znovu, rsync přeskočí hotové soubory a naváže tam, kde skončil.",
        "%@ (predvolená)": "%@ (výchozí)",
        "%@ h %@ min": "%@ h %@ min",
        "%@ min %@ s": "%@ min %@ s",
        "%@ nevie prevziať otázku z odkazu.": "%@ neumí převzít dotaz z odkazu.",
        "%@ nie je nainštalovaný. Návod: %@": "%@ není nainstalovaný. Návod: %@",
        "%@ sa na serveri počítať nedá – zvoľte SHA-256, SHA-1, MD5 alebo SHA-512.": "%@ nelze na serveru spočítat – zvolte SHA-256, SHA-1, MD5 nebo SHA-512.",
        "%@ × %@": "%@ × %@",
        "%@ – rsync vie len SSH/SFTP": "%@ – rsync umí jen SSH/SFTP",
        "%@: kľúč je vo formáte PuTTY (.ppk), ktorý ssh nevie čítať – treba ho previesť": "%@: klíč je ve formátu PuTTY (.ppk), který ssh neumí číst – je třeba ho převést",
        "%@: kľúčový súbor sa nenašiel (%@)": "%@: soubor s klíčem nebyl nalezen (%@)",
        "%@: otvorené v editore. Po každom uložení sa nahrá späť na server.": "%@: otevřeno v editoru. Po každém uložení se nahraje zpět na server.",
        "(Odpoveď je skrátená – dosiahla najväčšiu dĺžku.)": "(Odpověď je zkrácená – dosáhla maximální délky.)",
        "(bez otázky)": "(bez otázky)",
        "(treba LibreOffice)": "(je třeba LibreOffice)",
        "(vypýta si heslo k Macu; inštalácia môže trvať niekoľko minút)": "(vyžádá si heslo k Macu; instalace může trvat několik minut)",
        "(výpis je skrátený)": "(výpis je zkrácený)",
        "/cesta alebo user@server:/cesta": "/cesta nebo user@server:/cesta",
        "/var/www  (prázdne = domovský priečinok)": "/var/www  (prázdné = domovská složka)",
        "0 = bez limitu. Dá sa zmeniť aj počas prenosu z ikony v menu lište.": "0 = bez limitu. Lze změnit i během přenosu z ikony v řádku nabídek.",
        "7-Zip nie je nainštalovaný.": "7-Zip není nainstalovaný.",
        "AI agent pracuje priamo so súbormi v priečinku: vie ich čítať, upravovať, premenovať či triediť – na všetko sa najprv opýta. Spustí sa v Termináli cez pravý klik → AI → Otvoriť AI agenta v tomto priečinku (alebo Nástroje → Otvoriť AI agenta v tomto priečinku). Inštaluje sa raz podľa návodu na odkaze; Claude Code vyžaduje predplatné Claude alebo účet API.": "AI agent pracuje přímo se soubory ve složce: umí je číst, upravovat, přejmenovávat či třídit – na všechno se nejdřív zeptá. Spustí se v Terminálu přes pravé kliknutí → AI → Otevřít AI agenta v této složce (nebo Nástroje → Otevřít AI agenta v této složce). Instaluje se jednou podle návodu na odkazu; Claude Code vyžaduje předplatné Claude nebo účet API.",
        "AI agent sa spúšťa v priečinku na tomto počítači": "AI agent se spouští ve složce na tomto počítači",
        "AI agent v Termináli": "AI agent v Terminálu",
        "AI funguje so súbormi na tomto počítači": "AI funguje se soubory na tomto počítači",
        "AI odmietla na túto otázku odpovedať.": "AI odmítla na tuto otázku odpovědět.",
        "AI prečíta textové súbory (do 200 kB), obrázky (zmenšené) a PDF a navrhne názvy. Priečinky, odkazy a iné súbory sa neodošlú. Nič sa nepremenuje, kým to nepotvrdíte.": "AI přečte textové soubory (do 200 kB), obrázky (zmenšené) a PDF a navrhne názvy. Složky, odkazy a jiné soubory se neodešlou. Nic se nepřejmenuje, dokud to nepotvrdíte.",
        "AI s kľúčom": "AI s klíčem",
        "AI s vlastným kľúčom": "AI s vlastním klíčem",
        "AI v prehliadači": "AI v prohlížeči",
        "AI vrátila prázdnu odpoveď.": "AI vrátila prázdnou odpověď.",
        "AI číta len súbory na tomto počítači.": "AI čte jen soubory na tomto počítači.",
        "AI číta súbory %@–%@ z %@…": "AI čte soubory %@–%@ z %@…",
        "AI:": "AI:",
        "Adresa servera musí začínať https:// (http:// len pre tento počítač alebo miestnu sieť).": "Adresa serveru musí začínat https:// (http:// jen pro tento počítač nebo místní síť).",
        "Adresa „%@“ sa nenašla.": "Adresa „%@“ nebyla nalezena.",
        "Adresa:": "Adresa:",
        "Agent:": "Agent:",
        "Aj všetko v označených priečinkoch": "I vše v označených složkách",
        "Ak sa súbor dostane do cudzích rúk, také heslo sa dá uhádnuť skúšaním. Bezpečnejšie je aspoň 12 znakov s malými aj veľkými písmenami, číslicami a inými znakmi, alebo niekoľko náhodných slov za sebou.": "Pokud se soubor dostane do cizích rukou, takové heslo lze uhodnout zkoušením. Bezpečnější je aspoň 12 znaků s malými i velkými písmeny, číslicemi a jinými znaky, nebo několik náhodných slov za sebou.",
        "Ako na to: označte súbory → pravý klik → AI → Spýtať sa AI… Vyberte hotovú otázku (zhrnutie, preklad, kontrola chýb, popis obrázka …) alebo napíšte vlastnú. Prihlásiť sa treba v prehliadači, ako pri bežnom používaní služby.": "Jak na to: označte soubory → pravé kliknutí → AI → Zeptat se AI… Vyberte hotový dotaz (shrnutí, překlad, kontrola chyb, popis obrázku …) nebo napište vlastní. Přihlásit se je třeba v prohlížeči, jako při běžném používání služby.",
        "Aktualizácie sa nepodarilo skontrolovať": "Aktualizace se nepodařilo zkontrolovat",
        "Algoritmus:": "Algoritmus:",
        "Appka Claude": "Aplikace Claude",
        "Appka Claude sa nenašla.": "Aplikace Claude nebyla nalezena.",
        "Appka funguje aj bez označených nástrojov, len niektoré funkcie budú obmedzené. Príkazy spustite v Termináli a potom dajte Skontrolovať znova.": "Aplikace funguje i bez označených nástrojů, jen některé funkce budou omezené. Příkazy spusťte v Terminálu a pak klikněte na Zkontrolovat znovu.",
        "Archív": "Archiv",
        "Archív %@ sa nepodarilo vytvoriť.": "Archiv %@ se nepodařilo vytvořit.",
        "Archív je len na čítanie": "Archiv je jen pro čtení",
        "Archív je len na čítanie – položky skopírujete von cez F5": "Archiv je jen pro čtení – položky zkopírujete ven přes F5",
        "Archív je len na čítanie – vložiť sa doň nedá": "Archiv je jen pro čtení – nelze do něj vkládat",
        "Archív sa nedá prečítať.": "Archiv nelze přečíst.",
        "Archívny režim (-a)": "Archivní režim (-a)",
        "Aspoň jeden súbor z každej skupiny musí ostať. Odznačte ho a skúste znova.": "Aspoň jeden soubor z každé skupiny musí zůstat. Odznačte ho a zkuste znovu.",
        "Atribúty sa menia na tomto počítači": "Atributy se mění na tomto počítači",
        "Bez farby": "Bez barvy",
        "Bez limitu": "Bez limitu",
        "Bez tejto voľby sa súbory porovnávajú podľa veľkosti a času zmeny.": "Bez této volby se soubory porovnávají podle velikosti a času změny.",
        "Bez zmeny": "Beze změny",
        "Bežná kvalita, rozdiel pri pozeraní takmer nevidno.": "Běžná kvalita, rozdíl při prohlížení téměř není vidět.",
        "Bežný vzhľad macOS": "Běžný vzhled macOS",
        "Cez SSH sa dá kopírovať len medzi týmto počítačom a serverom.": "Přes SSH lze kopírovat jen mezi tímto počítačem a serverem.",
        "Cez SSH sa dá naraz kopírovať len z jedného servera.": "Přes SSH lze najednou kopírovat jen z jednoho serveru.",
        "Chýba priečinok": "Chybí složka",
        "Ciele posledných prenosov v ponuke s obľúbenými nad panelom. Nezobrazovať: appka si ich ani nepamätá.": "Cíle posledních přenosů v nabídce s oblíbenými nad panelem. Nezobrazovat: aplikace si je ani nepamatuje.",
        "Cieľ je vnútri zdroja": "Cíl je uvnitř zdroje",
        "Cieľ: %@\n\n": "Cíl: %@\n\n",
        "Cieľový priečinok leží v jednej z označených položiek.": "Cílová složka leží v jedné z označených položek.",
        "Cieľový priečinok leží v jednej z prenášaných položiek.": "Cílová složka leží v jedné z přenášených položek.",
        "Claude otvárať v appke Claude (ak je nainštalovaná)": "Claude otevírat v aplikaci Claude (pokud je nainstalovaná)",
        "Cloudové úložiská": "Cloudová úložiště",
        "Disk sa nepodarilo vysunúť": "Disk se nepodařilo vysunout",
        "Disk sa nepodarilo vysunúť: %@": "Disk se nepodařilo vysunout: %@",
        "Disky": "Disky",
        "Do archívu sa nedá kopírovať a položky sa z neho nedajú presunúť – dajú sa len skopírovať von.": "Do archivu nelze kopírovat a položky z něj nelze přesouvat – lze je jen zkopírovat ven.",
        "Do koša sa nepodarilo presunúť: %@": "Do koše se nepodařilo přesunout: %@",
        "Do obľúbených sa dajú pridať len priečinky": "Do oblíbených lze přidat jen složky",
        "Do súboru pôjdu obľúbené priečinky a servery s názvami, farbami, ikonami, portmi a cestami ku kľúčom. Súbor sa zašifruje heslom, ktoré si teraz zvolíte – pri importe ho bude treba zadať.": "Do souboru půjdou oblíbené složky a servery s názvy, barvami, ikonami, porty a cestami ke klíčům. Soubor se zašifruje heslem, které si teď zvolíte – při importu ho bude třeba zadat.",
        "Do „%@“ sa zrkadlí %@. V rovnomenných priečinkoch v cieli sa ZMAŽE všetko, čo nie je v zdroji. Nedá sa to vrátiť.": "Do „%@“ se zrcadlí %@. Ve stejnojmenných složkách v cíli se SMAŽE vše, co není ve zdroji. Nelze to vrátit.",
        "Dokumenty": "Dokumenty",
        "Dokumentácia": "Dokumentace",
        "Domov": "Domů",
        "Doplniť nulu pred jednociferné číslo": "Doplnit nulu před jednociferné číslo",
        "Duplicity sa hľadajú na tomto počítači": "Duplicity se hledají na tomto počítači",
        "Dvojpanelový správca súborov nad rsyncom": "Dvoupanelový správce souborů nad rsyncem",
        "Dátum zmeny:": "Datum změny:",
        "Dôverovať tomuto serveru?": "Důvěřovat tomuto serveru?",
        "Export je poškodený alebo ho vytvorila novšia verzia appky.": "Export je poškozený nebo ho vytvořila novější verze aplikace.",
        "Export sa nepodaril": "Export se nezdařil",
        "Exportovať": "Exportovat",
        "Exportovať obľúbené": "Exportovat oblíbené",
        "Exportovať…": "Exportovat…",
        "FOTKA.JPG → fotka.jpg": "FOTKA.JPG → fotka.jpg",
        "Farba:": "Barva:",
        "Fialová": "Fialová",
        "Filtrovať": "Filtrovat",
        "Filtrovať názvy": "Filtrovat názvy",
        "Filtrovať názvy v tomto priečinku": "Filtrovat názvy v této složce",
        "Filtrovať názvy v tomto priečinku (⌘F)": "Filtrovat názvy v této složce (⌘F)",
        "Finder pripája disk – po pripojení ho nájdete v ponuke Disky.": "Finder připojuje disk – po připojení ho najdete v nabídce Disky.",
        "Formát:": "Formát:",
        "GitHub neodpovedal. Skúste to neskôr alebo si pozrite stránku vydaní.": "GitHub neodpověděl. Zkuste to později nebo si prohlédněte stránku vydání.",
        "Heslo alebo kód musí mať aspoň %@ znakov.": "Heslo nebo kód musí mít aspoň %@ znaků.",
        "Heslo je príliš krátke": "Heslo je příliš krátké",
        "Heslo je slabé": "Heslo je slabé",
        "Heslo k serveru uložené v Kľúčenke appka použije až po potvrdení odtlačkom alebo heslom k Macu – pri každom novom spojení so serverom. Chráni pred tým, kto si sadne k odomknutému Macu.": "Heslo k serveru uložené v Klíčence aplikace použije až po potvrzení otiskem prstu nebo heslem k Macu – při každém novém spojení se serverem. Chrání před tím, kdo si sedne k odemčenému Macu.",
        "Heslo k súboru": "Heslo k souboru",
        "Heslo ku kľúču": "Heslo ke klíči",
        "Heslo pre %@": "Heslo pro %@",
        "Heslá sa nezhodujú": "Hesla se neshodují",
        "Heslá uložené do Kľúčenky: %@": "Hesla uložená do Klíčenky: %@",
        "Homebrew nie je nainštalovaný. Spúšťam oficiálny inštalátor z https://brew.sh": "Homebrew není nainstalovaný. Spouštím oficiální instalátor z https://brew.sh",
        "Homebrew sa nepodarilo nájsť.": "Homebrew se nepodařilo najít.",
        "Hotovo": "Hotovo",
        "Hotovo. Na porovnanie vložte očakávaný súčet.": "Hotovo. Pro porovnání vložte očekávaný součet.",
        "Hotovo. Vráťte sa do Rsync Commandera – nový rsync si nájde sám.": "Hotovo. Vraťte se do Rsync Commanderu – nový rsync si najde sám.",
        "Hotová otázka…": "Hotový dotaz…",
        "Hromadne premenovať…": "Hromadně přejmenovat…",
        "Hromadné premenovanie (%@)": "Hromadné přejmenování (%@)",
        "Hľadať duplicity": "Hledat duplicity",
        "Hľadať duplicity…": "Hledat duplicity…",
        "Hľadať na VirusTotal": "Hledat na VirusTotal",
        "Hľadať súbory": "Hledat soubory",
        "Hľadať súbory…": "Hledat soubory…",
        "Hľadať:": "Hledat:",
        "Hľadám v obsahu súborov…": "Hledám v obsahu souborů…",
        "Hľadám…": "Hledám…",
        "IMG_4821.jpg → Dovolenka 01.jpg": "IMG_4821.jpg → Dovolená 01.jpg",
        "IMG_4821.jpg → Foto 4821.jpg": "IMG_4821.jpg → Foto 4821.jpg",
        "Ikona:": "Ikona:",
        "Import je hotový": "Import je hotový",
        "Import z FileZilly dokončený": "Import z FileZilly dokončen",
        "Importovať": "Importovat",
        "Importovať aj uložené heslá do Kľúčenky macOS": "Importovat i uložená hesla do Klíčenky macOS",
        "Importovať miesta z FileZilly?": "Importovat místa z FileZilly?",
        "Importovať obľúbené?": "Importovat oblíbené?",
        "Importovať z FileZilly…": "Importovat z FileZilly…",
        "Importovať…": "Importovat…",
        "Iná aplikácia…": "Jiná aplikace…",
        "Inštalácia Homebrew zlyhala alebo bola prerušená.": "Instalace Homebrew selhala nebo byla přerušena.",
        "Inštalácia rsyncu zlyhala. Návod: https://github.com/Lacike007/rsync-commander": "Instalace rsyncu selhala. Návod: https://github.com/Lacike007/rsync-commander",
        "Jantárový terminál": "Jantarový terminál",
        "Je dostupná verzia %@": "Je dostupná verze %@",
        "Jeden súbor je začiatkom druhého, druhý je dlhší.": "Jeden soubor je začátkem druhého, druhý je delší.",
        "Kde získať kľúč": "Kde získat klíč",
        "Kliknite na ikonu v palete alebo napíšte vlastný znak (⌃⌘medzerník otvorí všetky emoji). Prázdne pole = pôvodná ikona.": "Klikněte na ikonu v paletě nebo napište vlastní znak (⌃⌘mezerník otevře všechna emoji). Prázdné pole = původní ikona.",
        "Kliknutím otočíte smer prenosu": "Kliknutím otočíte směr přenosu",
        "Kompresia (-z)": "Komprese (-z)",
        "Kontrolné súčty": "Kontrolní součty",
        "Kontrolné súčty všetkých súborov sedia.\n\n%@": "Kontrolní součty všech souborů sedí.\n\n%@",
        "Kontrolné súčty…": "Kontrolní součty…",
        "Kontrolný súčet": "Kontrolní součet",
        "Kontrolujem, čo už v cieli je…": "Kontroluji, co už v cíli je…",
        "Konvertovať": "Převést",
        "Konvertovať obrázky (%@)": "Převést obrázky (%@)",
        "Konvertovať obrázky (%@)…": "Převést obrázky (%@)…",
        "Konvertovať obrázok": "Převést obrázek",
        "Konvertovať obrázok…": "Převést obrázek…",
        "Kopírovať": "Kopírovat",
        "Kopírovať cez SSH": "Kopírovat přes SSH",
        "Krátky číselný kód sa dá uhádnuť skúšaním. Ak súbor pôjde cez internet alebo budú v ňom heslá k serverom, použite dlhšie heslo.": "Krátký číselný kód lze uhodnout zkoušením. Pokud soubor půjde přes internet nebo v něm budou hesla k serverům, použijte delší heslo.",
        "Ktoré súbory porovnať?": "Které soubory porovnat?",
        "Kurzor:": "Kurzor:",
        "Kvalita:": "Kvalita:",
        "Kľúč je vo formáte PuTTY (.ppk)": "Klíč je ve formátu PuTTY (.ppk)",
        "Kľúč nebol prijatý (%@). Skontrolujte ho v Nastaveniach → AI s kľúčom.": "Klíč nebyl přijat (%@). Zkontrolujte ho v Nastavení → AI s klíčem.",
        "Kľúč netreba (len ak ho server vyžaduje).": "Klíč není potřeba (jen pokud ho server vyžaduje).",
        "Kľúč sa nepodarilo uložiť do Kľúčenky.": "Klíč se nepodařilo uložit do Klíčenky.",
        "Kľúč servera sa nezhoduje s tým, ktorý si ssh zapamätalo. Ak ste server nepreinštalovali ani nemenili, môže ísť o podvrhnutý server – nepripájajte sa, kým to neoveríte.": "Klíč serveru se neshoduje s tím, který si ssh zapamatovalo. Pokud jste server nepřeinstalovali ani neměnili, může jít o podvržený server – nepřipojujte se, dokud to neověříte.",
        "Kľúč zatiaľ nie je uložený.": "Klíč zatím není uložen.",
        "Kľúč:": "Klíč:",
        "Kľúčový súbor sa nenašiel": "Soubor s klíčem nebyl nalezen",
        "Kľúčový súbor:": "Soubor s klíčem:",
        "Len na čítanie:": "Jen pro čtení:",
        "Licencia MIT": "Licence MIT",
        "Limit": "Limit",
        "Limit rýchlosti": "Limit rychlosti",
        "Maska názvu:": "Maska názvu:",
        "Mazanie zdroja": "Mazání zdroje",
        "Mažem %@…": "Mažu %@…",
        "Medzerník označí alebo odznačí vybrané riadky. Klik na šípku otočí smer. Nič sa nemaže.": "Mezerník označí nebo odznačí vybrané řádky. Kliknutí na šipku otočí směr. Nic se nemaže.",
        "Medzi dvoma servermi sa porovnávať nedá": "Mezi dvěma servery nelze porovnávat",
        "Medzi dvoma servermi sa prenášať nedá": "Mezi dvěma servery nelze přenášet",
        "Mení sa len položka v obľúbených, nie priečinok na disku.": "Mění se jen položka v oblíbených, ne složka na disku.",
        "Menší súbor, môže byť vidieť straty.": "Menší soubor, mohou být vidět ztráty.",
        "Miesta typu SFTP sa pridajú do obľúbených aj s portom, používateľom, kľúčovým súborom a priečinkom. Miesta typu FTP rsync nepodporuje, tie sa preskočia. Vo FileZille sa nič nezmení.": "Místa typu SFTP se přidají do oblíbených i s portem, uživatelem, souborem s klíčem a složkou. Místa typu FTP rsync nepodporuje, ta se přeskočí. Ve FileZille se nic nezmění.",
        "Model alebo adresa sa nenašli (404). Skontrolujte model v Nastaveniach.": "Model nebo adresa nenalezeny (404). Zkontrolujte model v Nastavení.",
        "Model:": "Model:",
        "Modelov: %@. Vyberte jeden zo zoznamu.": "Modelů: %@. Vyberte jeden ze seznamu.",
        "Modrá": "Modrá",
        "Moj.novy_subor.txt → Moj novy subor.txt": "Muj.novy_soubor.txt → Muj novy soubor.txt",
        "Máte najnovšiu verziu": "Máte nejnovější verzi",
        "Máte verziu %@. Appka nič nesťahuje sama – otvorí stránku vydania v prehliadači, kde nájdete zip aj jeho kontrolný súčet.": "Máte verzi %@. Aplikace nic nestahuje sama – otevře stránku vydání v prohlížeči, kde najdete zip i jeho kontrolní součet.",
        "Môj príklad: dátum na začiatok": "Můj příklad: datum na začátek",
        "Na nahranie firmvéru alebo konfigurácie do switcha, routera, telefónu a pod. a na stiahnutie súboru z neho. TFTP nemá heslo ani šifrovanie – používajte ho len v miestnej sieti.": "K nahrání firmwaru nebo konfigurace do switche, routeru, telefonu apod. a ke stažení souboru z něj. TFTP nemá heslo ani šifrování – používejte ho jen v místní síti.",
        "Na premenovanie označte v aktívnom paneli práve jednu položku.": "Pro přejmenování označte v aktivním panelu právě jednu položku.",
        "Na prevod dokumentov do PDF treba LibreOffice. Stiahnete ho zo stránky libreoffice.org alebo nainštalujete príkazom:\n\nbrew install --cask libreoffice": "Pro převod dokumentů do PDF je třeba LibreOffice. Stáhnete ho ze stránky libreoffice.org nebo nainstalujete příkazem:\n\nbrew install --cask libreoffice",
        "Na serveri ho spustíte sami v Termináli (Nástroje → Otvoriť Terminál v tomto priečinku), ak je tam nainštalovaný.": "Na serveru ho spustíte sami v Terminálu (Nástroje → Otevřít Terminál v této složce), pokud je tam nainstalovaný.",
        "Na serveri je to odkaz alebo zvláštny súbor, nie obyčajný súbor.": "Na serveru je to odkaz nebo zvláštní soubor, ne obyčejný soubor.",
        "Na serveri nie je nainštalovaný rsync. Priečinky sa dajú prehliadať aj bez neho, ale na kopírovanie ho treba nainštalovať aj na server (napr. sudo apt install rsync).": "Na serveru není nainstalovaný rsync. Složky lze procházet i bez něj, ale pro kopírování ho je třeba nainstalovat i na server (např. sudo apt install rsync).",
        "Na serveri sa počítajú len súbory": "Na serveru se počítají jen soubory",
        "Na serveri „%@“ nie je rsync": "Na serveru „%@“ není rsync",
        "Na tomto serveri sa súčty počítať nedajú": "Na tomto serveru nelze počítat kontrolní součty",
        "Nabudúce sa nepýtať": "Příště se neptat",
        "Nahradiť:": "Nahradit:",
        "Nahrávam %@ na server…": "Nahrávám %@ na server…",
        "Nainštalovať": "Nainstalovat",
        "Nainštalovať novší rsync…": "Nainstalovat novější rsync…",
        "Najprv skúška nanečisto": "Nejdřív zkouška nanečisto",
        "Najprv vyberte model.": "Nejprve vyberte model.",
        "Najviac %@ px na dlhšej strane": "Nejvýše %@ px na delší straně",
        "Nanečisto: nič sa neprenieslo.\n": "Nanečisto: nic se nepřeneslo.\n",
        "Naposledy použité ciele": "Naposledy použité cíle",
        "Naposledy použité ciele:": "Naposledy použité cíle:",
        "Napríklad firemný ChatGPT alebo iná služba na vlastnej adrese (len https). {prompt} sa nahradí otázkou; bez neho sa otázka dá do schránky.": "Například firemní ChatGPT nebo jiná služba na vlastní adrese (jen https). {prompt} se nahradí dotazem; bez něj se dotaz vloží do schránky.",
        "Napíšte to isté heslo do oboch polí.": "Napište stejné heslo do obou polí.",
        "Napíšte, čo hľadáte, a stlačte Enter.": "Napište, co hledáte, a stiskněte Enter.",
        "Naraz sa dajú prenášať položky z jedného archívu.": "Najednou lze přenášet položky z jednoho archivu.",
        "Naraz sa dajú prenášať položky z tohto Macu alebo z jedného servera.": "Najednou lze přenášet položky z tohoto Macu nebo z jednoho serveru.",
        "Naraz sa dá otvoriť najviac 10 súborov.": "Najednou lze otevřít nejvýše 10 souborů.",
        "Nasledujúci priečinok": "Následující složka",
        "Nastavenia": "Nastavení",
        "Nastavenia AI…": "Nastavení AI…",
        "Nastavenia…": "Nastavení…",
        "Nastavenie sa nepodarilo zmeniť": "Nastavení se nepodařilo změnit",
        "Nastaviť na:": "Nastavit na:",
        "Naviazať na čiastočné súbory (--partial)": "Navázat na částečné soubory (--partial)",
        "Navrhni výstižnejšie názvy týchto súborov.": "Navrhni výstižnější názvy těchto souborů.",
        "Navrhnúť názvy cez AI": "Navrhnout názvy přes AI",
        "Navrhnúť názvy cez AI…": "Navrhnout názvy přes AI…",
        "Načíta súbor so súčtami (SHA256SUMS, súbor.iso.sha256 …) a overí súbory v ňom uvedené": "Načte soubor se součty (SHA256SUMS, soubor.iso.sha256 …) a ověří soubory v něm uvedené",
        "Načítavam…": "Načítám…",
        "Načítať zoznam": "Načíst seznam",
        "Našiel sa len rsync vstavaný v macOS (%@). Appka s ním funguje, ale nevie ukázať celkové percentá ani zostávajúci čas – priebeh je len orientačný.": "Byl nalezen jen rsync vestavěný v macOS (%@). Aplikace s ním funguje, ale neumí ukázat celkové procento ani zbývající čas – průběh je jen orientační.",
        "Neboli vybrané žiadne súbory.": "Nebyly vybrány žádné soubory.",
        "Nechať bežať": "Nechat běžet",
        "Nechať z názvu len číslo": "Ponechat z názvu jen číslo",
        "Nedá sa otvoriť: %@": "Nelze otevřít: %@",
        "Nemeniť": "Neměnit",
        "Neodošle sa: %@%@": "Neodešle se: %@%@",
        "Neplatná adresa": "Neplatná adresa",
        "Neplatná adresa servera": "Neplatná adresa serveru",
        "Neplatný názov": "Neplatný název",
        "Neplatný port": "Neplatný port",
        "Neplatný server alebo používateľ": "Neplatný server nebo uživatel",
        "Nepodarilo sa pripojiť k serveru %@": "Nepodařilo se připojit k serveru %@",
        "Nepodarilo sa.": "Nepodařilo se.",
        "Neproporcionálne písmo (ako v DOS-e)": "Neproporcionální písmo (jako v DOSu)",
        "Neskôr": "Později",
        "Nesprávne heslo": "Nesprávné heslo",
        "Nezobrazovať": "Nezobrazovat",
        "Nie je nainštalovaný.": "Není nainstalovaný.",
        "Nie je nič označené": "Nic není označeno",
        "Nie je tu žiadny priečinok na spočítanie": "Není tu žádná složka ke spočítání",
        "Nie je čo spojiť.": "Není co spojit.",
        "Nie je čo zbaliť.": "Není co zabalit.",
        "Nie sú označené žiadne súbory": "Nejsou označeny žádné soubory",
        "Niektoré položky sa nepodarilo zmazať": "Některé položky se nepodařilo smazat",
        "Niektorý z nových názvov už v priečinku existuje.": "Některý z nových názvů už ve složce existuje.",
        "Nič nekopíruje. Porovná zdroj s cieľom podľa kontrolných súčtov a vypíše rozdiely.": "Nic nekopíruje. Porovná zdroj s cílem podle kontrolních součtů a vypíše rozdíly.",
        "Nič sa nenašlo.": "Nic nebylo nalezeno.",
        "Nič sa nezmení, iba sa vypíše, čo by sa stalo.": "Nic se nezmění, jen se vypíše, co by se stalo.",
        "Norton / Volkov Commander": "Norton / Volkov Commander",
        "Nová karta": "Nová karta",
        "Nové súbory vzniknú vedľa originálov, originály ostanú.": "Nové soubory vzniknou vedle originálů, originály zůstanou.",
        "Nový názov": "Nový název",
        "Nový prenos počká, kým dobehne ten, čo práve beží. Čakajúci sa dá spustiť hneď z okna Prenosy.": "Nový přenos počká, dokud nedoběhne ten, který právě běží. Čekající lze spustit hned z okna Přenosy.",
        "Nový priečinok": "Nová složka",
        "Nový priečinok  F7": "Nová složka  F7",
        "Náhľad": "Náhled",
        "Náhľad priebehu – Ctrl+C alebo zatvorenie okna prenos NEPRERUŠÍ (prenos zrušíte z ikony v menu lište).": "Náhled průběhu – Ctrl+C nebo zavření okna přenos NEPŘERUŠÍ (přenos zrušíte z ikony v řádku nabídek).",
        "Nájde počítače v miestnej sieti, ktoré ohlasujú SSH alebo zdieľanie súborov (Bonjour / mDNS)": "Najde počítače v místní síti, které ohlašují SSH nebo sdílení souborů (Bonjour / mDNS)",
        "Nájdené: %@": "Nalezeno: %@",
        "Nájdených rozdielov: %@": "Nalezených rozdílů: %@",
        "Nástroje": "Nástroje",
        "Návod (otvorí sa v prehliadači)": "Návod (otevře se v prohlížeči)",
        "Návod na inštaláciu": "Návod k instalaci",
        "Návod…": "Návod…",
        "Názov": "Název",
        "Názov [C]": "Název [C]",
        "Názov je už použitý": "Název je už použitý",
        "Názov nesmie obsahovať lomku.": "Název nesmí obsahovat lomítko.",
        "Názov servera sa nedá nájsť – skontrolujte, či je napísaný správne.": "Název serveru nelze najít – zkontrolujte, zda je napsaný správně.",
        "Názov v obľúbených (nepovinné)": "Název v oblíbených (nepovinné)",
        "Názov v zariadení:": "Název v zařízení:",
        "Názov:": "Název:",
        "Názvy s problémom: %@ – upravte pravidlá.": "Problematické názvy: %@ – upravte pravidla.",
        "O aplikácii Rsync Commander": "O aplikaci Rsync Commander",
        "O úroveň vyššie": "O úroveň výš",
        "O úroveň vyššie (⌫)": "O úroveň výš (⌫)",
        "Oba panely ukazujú ten istý priečinok": "Oba panely ukazují stejnou složku",
        "Obnoviť": "Obnovit",
        "Obnoviť oba panely (⌘R)": "Obnovit oba panely (⌘R)",
        "Obnoviť predvolené": "Obnovit výchozí",
        "Obnoviť predvolené obľúbené?": "Obnovit výchozí oblíbené?",
        "Obnoviť predvolené…": "Obnovit výchozí…",
        "Obsah označených súborov sa odošle do %@; AI navrhne názvy a vy ich v tabuľke skontrolujete.": "Obsah označených souborů se odešle do %@; AI navrhne názvy a vy je v tabulce zkontrolujete.",
        "Obsah priečinka %@": "Obsah složky %@",
        "Obľúbené": "Oblíbené",
        "Obľúbené priečinky a disky": "Oblíbené složky a disky",
        "Obľúbené sú exportované": "Oblíbené jsou exportované",
        "Odoberie položku z obľúbených": "Odebere položku z oblíbených",
        "Odobrané z obľúbených: %@": "Odebráno z oblíbených: %@",
        "Odobrať": "Odebrat",
        "Odobrať z obľúbených": "Odebrat z oblíbených",
        "Odobrať z obľúbených (%@)": "Odebrat z oblíbených (%@)",
        "Odobrať „%@“ z obľúbených": "Odebrat „%@“ z oblíbených",
        "Odosielam…": "Odesílám…",
        "Odoslané:": "Odesláno:",
        "Odoslať": "Odeslat",
        "Odoslať na server": "Odeslat na server",
        "Odoslať súbor do zariadenia": "Odeslat soubor do zařízení",
        "Odošle sa len otázka do %@.": "Odešle se jen otázka do %@.",
        "Odošle sa len text chyby do %@.": "Odešle se jen text chyby do %@.",
        "Odošle sa otázka a %@ súb. (%@) do %@.": "Odešle se otázka a %@ soub. (%@) do %@.",
        "Odošle sa: %@": "Odešle se: %@",
        "Odporúčame nainštalovať novší rsync": "Doporučujeme nainstalovat novější rsync",
        "Odpoveď AI": "Odpověď AI",
        "Odpoveď priamo tu (API kľúč)…": "Odpověď přímo zde (klíč API)…",
        "Odpoveď sa ukáže v novom okne.": "Odpověď se zobrazí v novém okně.",
        "Odpoveď servera sa nedá prečítať.": "Odpověď serveru nelze přečíst.",
        "Odpoveď tu – %@ (API)": "Odpověď zde – %@ (API)",
        "Odstrániť": "Odstranit",
        "Odstrániť alebo nahradiť časť názvu": "Odstranit nebo nahradit část názvu",
        "Odstrániť zo zoznamu": "Odstranit ze seznamu",
        "Okno": "Okno",
        "Okno s panelmi": "Okno s panely",
        "Okno so zoznamom prenosov": "Okno se seznamem přenosů",
        "Ollama: nainštalujte ju, stiahnite model (napr. ollama pull gemma3) a kliknite Načítať zoznam. Obrázky čítajú len modely, ktoré vedia pozerať (vision).": "Ollama: nainstalujte ji, stáhněte model (např. ollama pull gemma3) a klikněte na Načíst seznam. Obrázky čtou jen modely, které umí vidět (vision).",
        "Oranžová": "Oranžová",
        "Otočiť doprava": "Otočit doprava",
        "Otočiť doľava": "Otočit doleva",
        "Otvoriť": "Otevřít",
        "Otvoriť %@": "Otevřít %@",
        "Otvoriť AI agenta v tomto priečinku": "Otevřít AI agenta v této složce",
        "Otvoriť Terminál v tomto priečinku": "Otevřít Terminál v této složce",
        "Otvoriť log": "Otevřít log",
        "Otvoriť okno s panelmi…": "Otevřít okno s panely…",
        "Otvoriť pomocou": "Otevřít pomocí",
        "Otvoriť priečinok s logmi": "Otevřít složku s logy",
        "Otvoriť stránku vydania": "Otevřít stránku vydání",
        "Otvoriť stránku vydaní": "Otevřít stránku vydání",
        "Otvoriť v appke Claude": "Otevřít v aplikaci Claude",
        "Otvoriť v druhom paneli rovnaký priečinok ako v aktívnom": "Otevřít v druhém panelu stejnou složku jako v aktivním",
        "Otvoriť v…": "Otevřít v…",
        "Otvorte v paneli priečinok na disku alebo na serveri.": "Otevřete v panelu složku na disku nebo na serveru.",
        "Otvorte v paneli priečinok na disku.": "Otevřete v panelu složku na disku.",
        "Otvorí označený súbor v textovom editore. Súbor zo servera sa stiahne a po uložení nahrá späť.": "Otevře označený soubor v textovém editoru. Soubor ze serveru se stáhne a po uložení nahraje zpět.",
        "Otvorí sa %@ s vašou otázkou aj obsahom súborov. Pred odoslaním ju ešte uvidíte a môžete upraviť.": "Otevře se %@ s vaším dotazem i obsahem souborů. Před odesláním ho ještě uvidíte a můžete upravit.",
        "Otvorí sa %@ s vašou otázkou. Súbory budú v schránke – v okne AI ich vložte (⌘V) alebo ich tam pretiahnite z panela. Odošlete až vy.": "Otevře se %@ s vaším dotazem. Soubory budou ve schránce – v okně AI je vložte (⌘V) nebo je tam přetáhněte z panelu. Odešlete až vy.",
        "Otvorí sa %@. Súbory budú v schránke – vložte ich (⌘V) alebo ich tam pretiahnite z panela.": "Otevře se %@. Soubory budou ve schránce – vložte je (⌘V) nebo je tam přetáhněte z panelu.",
        "Otvorí v prehliadači výsledok kontroly súboru podľa jeho súčtu. Súbor sa nikam neodosiela.": "Otevře v prohlížeči výsledek kontroly souboru podle jeho součtu. Soubor se nikam neodesílá.",
        "Otázka aj obsah súborov budú v schránke – v okne AI ich vložte (⌘V).": "Dotaz i obsah souborů budou ve schránce – v okně AI je vložte (⌘V).",
        "Otázka bude v schránke – vložte ju (⌘V) a súbory tam pretiahnite z panela.": "Dotaz bude ve schránce – vložte ho (⌘V) a soubory tam přetáhněte z panelu.",
        "Otázka je na odkaz pridlhá.": "Dotaz je pro odkaz příliš dlouhý.",
        "Overenie je vypnuté – zdrojové súbory sa mažú hneď po prenesení.": "Ověření je vypnuté – zdrojové soubory se mažou hned po přenesení.",
        "Overiť": "Ověřit",
        "Overiť kontrolné súčty…": "Ověřit kontrolní součty…",
        "Overiť obsah": "Ověřit obsah",
        "Overiť podľa súboru…": "Ověřit podle souboru…",
        "Overovanie": "Ověřování",
        "Označené položky (%@) z %@": "Označené položky (%@) z %@",
        "Označené položky už v cieľovom priečinku sú. V druhom paneli otvorte iný priečinok.": "Označené položky už v cílové složce jsou. V druhém panelu otevřete jinou složku.",
        "Označených je viac položiek": "Je označeno více položek",
        "Označiť všetko": "Označit vše",
        "Označiť všetky okrem najstaršieho": "Označit všechny kromě nejstaršího",
        "Označte dva súbory v jednom paneli, alebo súbor v každom paneli (prípadne rovnomenný súbor v druhom paneli).": "Označte dva soubory v jednom panelu, nebo soubor v každém panelu (případně stejnojmenný soubor v druhém panelu).",
        "Označte položky v aktívnom paneli – prenesú sa do priečinka v druhom paneli.": "Označte položky v aktivním panelu – přenesou se do složky v druhém panelu.",
        "Označte súbory alebo priečinky, ktorým chcete zmeniť dátum či atribúty.": "Označte soubory nebo složky, kterým chcete změnit datum či atributy.",
        "Označte súbory – priečinky na serveri sa neprechádzajú.": "Označte soubory – složky na serveru se neprocházejí.",
        "Označte súbory, ktorým chcete spočítať kontrolný súčet, alebo súbor so súčtami (napr. SHA256SUMS).": "Označte soubory, kterým chcete spočítat kontrolní součet, nebo soubor se součty (např. SHA256SUMS).",
        "Označte súbory, s ktorými má AI pracovať. Priečinky sa do AI vložiť nedajú – na prácu s celým priečinkom je AI agent (Nástroje → Otvoriť AI agenta v tomto priečinku).": "Označte soubory, se kterými má AI pracovat. Složky do AI vložit nelze – pro práci s celou složkou je tu AI agent (Nástroje → Otevřít AI agenta v této složce).",
        "Označte v aktívnom paneli položky, ktoré chcete premenovať.": "Označte v aktivním panelu položky, které chcete přejmenovat.",
        "Označte v aktívnom paneli položky, ktoré chcete zmazať.": "Označte v aktivním panelu položky, které chcete smazat.",
        "Označte v aktívnom paneli súbor, ktorý chcete upraviť.": "Označte v aktivním panelu soubor, který chcete upravit.",
        "Označte v aktívnom paneli súbory alebo priečinky, ktoré chcete %@.": "Označte v aktivním panelu soubory nebo složky, které chcete %@.",
        "Označte v archíve súbory alebo priečinky, ktoré chcete skopírovať.": "Označte v archivu soubory nebo složky, které chcete zkopírovat.",
        "Očakávaný súčet – vložte ho napr. zo stránky na stiahnutie": "Očekávaný součet – vložte ho např. ze stránky ke stažení",
        "Očíslovať podľa poradia": "Očíslovat podle pořadí",
        "PDF je väčšie ako 20 MB": "PDF je větší než 20 MB",
        "PDF sa nepodarilo zapísať do „%@“.": "PDF se nepodařilo zapsat do „%@“.",
        "PDF tento server nečíta": "tento server nečte PDF",
        "Panel": "Panel",
        "Papier": "Papír",
        "Plocha": "Plocha",
        "Po prenose overiť": "Po přenosu ověřit",
        "Po prenose spustí druhý prechod s kontrolnými súčtami. Pri presune sa zdroj zmaže až po úspešnom overení.": "Po přenosu spustí druhý průchod s kontrolními součty. Při přesunu se zdroj smaže až po úspěšném ověření.",
        "Podčiarkovníky a bodky na medzery": "Podtržítka a tečky na mezery",
        "Podľa EXIF (dátum fotenia)": "Podle EXIF (datum pořízení)",
        "Podľa abecedy": "Podle abecedy",
        "Podľa systému": "Podle systému",
        "Pokračovať": "Pokračovat",
        "Pokyny používateľa: %@": "Pokyny uživatele: %@",
        "Položiek: %@, z toho s heslom k serveru: %@.\n%@": "Položek: %@, z toho s heslem k serveru: %@.\n%@",
        "Položka sa v archíve nenašla. Obnovte panel (⌘R).": "Položka nebyla v archivu nalezena. Obnovte panel (⌘R).",
        "Položku sa nepodarilo rozbaliť.": "Položku se nepodařilo rozbalit.",
        "Položky musia byť z jedného archívu.": "Položky musí být z jednoho archivu.",
        "Položky sú z viacerých miest": "Položky jsou z více míst",
        "Položky už v cieľovom priečinku sú.": "Položky už v cílové složce jsou.",
        "Pomocné nástroje": "Pomocné nástroje",
        "Pomocné nástroje…": "Pomocné nástroje…",
        "Pomocník": "Nápověda",
        "Popíš, čo je na obrázku.": "Popiš, co je na obrázku.",
        "Porovnanie priečinkov": "Porovnání složek",
        "Porovnanie zlyhalo: %@": "Porovnání selhalo: %@",
        "Porovnať aj obsah súborov (kontrolné súčty, pomalšie)": "Porovnat i obsah souborů (kontrolní součty, pomalejší)",
        "Porovnať priečinky…": "Porovnat složky…",
        "Porovnať s druhým panelom": "Porovnat s druhým panelem",
        "Porovnať s:": "Porovnat s:",
        "Porovnať sa dajú súbory na tomto počítači": "Porovnat lze soubory na tomto počítači",
        "Porovnať súbory": "Porovnat soubory",
        "Porovnať súbory…": "Porovnat soubory…",
        "Porovnať tieto dva súbory": "Porovnat tyto dva soubory",
        "Porovnať znova": "Porovnat znovu",
        "Porovnať…": "Porovnat…",
        "Porovná priečinky v oboch paneloch a ukáže rozdiely. Pri každom súbore sa dá zvoliť, či a ktorým smerom sa prenesie (⌘D).": "Porovná složky v obou panelech a ukáže rozdíly. U každého souboru lze zvolit, zda a kterým směrem se přenese (⌘D).",
        "Porovnávam obsah: %@ z %@": "Porovnávám obsah: %@ z %@",
        "Porovnávam…": "Porovnávám…",
        "Porovnávať kontrolným súčtom (--checksum)": "Porovnávat kontrolním součtem (--checksum)",
        "Porovnávať sa dá lokálny priečinok a priečinok na serveri cez SSH.": "Porovnávat lze místní složku a složku na serveru přes SSH.",
        "Port a kľúčový súbor patria k serveru a používateľovi – platia pre všetky obľúbené položky na ňom. Na serveri sa nič nemení.": "Port a soubor s klíčem patří k serveru a uživateli – platí pro všechny oblíbené položky na něm. Na serveru se nic nemění.",
        "Port je číslo od 1 do 65535.": "Port je číslo od 1 do 65535.",
        "Port je číslo od 1 do 65535. Prázdne pole znamená 22.": "Port je číslo od 1 do 65535. Prázdné pole znamená 22.",
        "Port:": "Port:",
        "Posunúť nižšie": "Posunout níž",
        "Posunúť vyššie": "Posunout výš",
        "Použiť": "Použít",
        "Použiť aj tak": "Přesto použít",
        "Použiť pre všetky ostatné (%@)": "Použít pro všechny ostatní (%@)",
        "Používateľ:": "Uživatel:",
        "Pozadie:": "Pozadí:",
        "Pozastavené": "Pozastaveno",
        "Pozastaviť": "Pozastavit",
        "Pozastaviť alebo pokračovať v prenose": "Pozastavit nebo pokračovat v přenosu",
        "Pozastaví alebo znova spustí bežiaci prenos (⌘P)": "Pozastaví nebo znovu spustí běžící přenos (⌘P)",
        "Počítadlo od:": "Počítadlo od:",
        "Počítam %@ z %@…": "Počítám %@ z %@…",
        "Počítam na serveri…": "Počítám na serveru…",
        "Počítam veľkosti…": "Počítám velikosti…",
        "Počítam…": "Počítám…",
        "Počítač (/)": "Počítač (/)",
        "Pracujem…": "Pracuji…",
        "Prechádzam súbory: %@": "Procházím soubory: %@",
        "Pred kopírovaním a presunom appka zistí, ktoré súbory v cieli už sú a líšia sa, a spýta sa, čo s nimi. Pri veľkých priečinkoch na serveri to chvíľu trvá.": "Před kopírováním a přesunem aplikace zjistí, které soubory v cíli už jsou a liší se, a zeptá se, co s nimi. U velkých složek na serveru to chvíli trvá.",
        "Pred použitím uloženého hesla žiadať Touch ID alebo heslo k Macu": "Před použitím uloženého hesla vyžadovat Touch ID nebo heslo k Macu",
        "Pred prepísaním súborov v cieli sa opýtať": "Před přepsáním souborů v cíli se zeptat",
        "Predošlá karta": "Předchozí karta",
        "Predošlý priečinok": "Předchozí složka",
        "Predvolená služba:": "Výchozí služba:",
        "Prejsť na súbor": "Přejít na soubor",
        "Prelož do slovenčiny.": "Přelož do češtiny.",
        "Premenovanie sa nedokončilo": "Přejmenování se nedokončilo",
        "Premenovanie zlyhalo": "Přejmenování selhalo",
        "Premenovať": "Přejmenovat",
        "Premenovať  F2": "Přejmenovat  F2",
        "Premenovať úlohu": "Přejmenovat úlohu",
        "Premenovať „%@“": "Přejmenovat „%@“",
        "Premenovať…": "Přejmenovat…",
        "Premenuje označenú položku v aktívnom paneli (F2 alebo ⇧F6)": "Přejmenuje označenou položku v aktivním panelu (F2 nebo ⇧F6)",
        "Premenúvam…": "Přejmenovávám…",
        "Prenos": "Přenos",
        "Prenos bol zrušený.": "Přenos byl zrušen.",
        "Prenos cez SSH sa nepodarilo spustiť: %@": "Přenos přes SSH se nepodařilo spustit: %@",
        "Prenos cez SSH skončil s kódom %@%@": "Přenos přes SSH skončil s kódem %@%@",
        "Prenos zlyhal": "Přenos selhal",
        "Prenos zrušený – nič sa nezmenilo.": "Přenos zrušen – nic se nezměnilo.",
        "Prenosy": "Přenosy",
        "Prenosy spúšťať po jednom (fronta)": "Přenosy spouštět po jednom (fronta)",
        "Prenosy…": "Přenosy…",
        "Prepísať": "Přepsat",
        "Prepísať ho súborom zo zariadenia?": "Přepsat ho souborem ze zařízení?",
        "Preskočené (%@): ": "Přeskočeno (%@): ",
        "Preskočené (neplatná adresa alebo cesta): %@": "Přeskočeno (neplatná adresa nebo cesta): %@",
        "Preskočené súbory sa nedajú z prenosu vynechať – prenos sa nespustil.": "Přeskočené soubory nelze z přenosu vynechat – přenos se nespustil.",
        "Preskočiť": "Přeskočit",
        "Preskočiť túto verziu": "Přeskočit tuto verzi",
        "Presunuté do Koša: %@": "Přesunuto do Koše: %@",
        "Presunúť": "Přesunout",
        "Presunúť %@?": "Přesunout %@?",
        "Presunúť cez SSH": "Přesunout přes SSH",
        "Presunúť do Koša": "Přesunout do Koše",
        "Presunúť do koša": "Přesunout do koše",
        "Presunúť do koša…": "Přesunout do koše…",
        "Presunúť označené do koša…": "Přesunout označené do koše…",
        "Presunúť sem": "Přesunout sem",
        "Presunúť „%@“ do koša?": "Přesunout „%@“ do koše?",
        "Pri formáte %@ sa kvalita nenastavuje (ukladá sa bez strát).": "U formátu %@ se kvalita nenastavuje (ukládá se bezeztrátově).",
        "Pri štarte, najviac raz za deň, sa appka spýta GitHubu na číslo posledného vydania. Neposiela pri tom nič o vás ani o vašich súboroch (GitHub vidí len vašu IP adresu, ako pri návšteve stránky) a nič sama nesťahuje. Je to jej jediné spojenie mimo vašich serverov.": "Při spuštění, nejvýše jednou denně, se aplikace zeptá GitHubu na číslo posledního vydání. Neposílá přitom nic o vás ani o vašich souborech (GitHub vidí jen vaši IP adresu, jako při návštěvě stránky) a nic sama nestahuje. Je to její jediné spojení mimo vaše servery.",
        "Pribaliť aj heslá k serverom uložené v Kľúčenke (%@)": "Přibalit i hesla k serverům uložená v Klíčence (%@)",
        "Pridané do obľúbených (%@): ": "Přidáno do oblíbených (%@): ",
        "Pridané do obľúbených: %@": "Přidáno do oblíbených: %@",
        "Pridané: %@": "Přidáno: %@",
        "Pridať do obľúbených": "Přidat do oblíbených",
        "Pridať do obľúbených (%@)": "Přidat do oblíbených (%@)",
        "Pridať do obľúbených (len SSH)": "Přidat do oblíbených (jen SSH)",
        "Pridať text pred názov": "Přidat text před název",
        "Pridať text za názov": "Přidat text za název",
        "Pridať „%@“ do obľúbených": "Přidat „%@“ do oblíbených",
        "Pridá obľúbené zo súboru, ktorý vznikol cez Exportovať… (vypýta si heslo)": "Přidá oblíbené ze souboru, který vznikl přes Exportovat… (vyžádá si heslo)",
        "Priebeh v Termináli": "Průběh v Terminálu",
        "Priečinky": "Složky",
        "Priečinky sa zhodujú – nie je čo prenášať.": "Složky se shodují – není co přenášet.",
        "Priečinky:": "Složky:",
        "Priečinok a súbor s rovnakým názvom: %@": "Složka a soubor se stejným názvem: %@",
        "Priečinok je prázdny alebo sa nedá prečítať.": "Složka je prázdná nebo ji nelze přečíst.",
        "Priečinok na serveri %@ sa nedá načítať": "Složku na serveru %@ nelze načíst",
        "Priečinok nie je prázdny, ostáva v zdroji: %@\n": "Složka není prázdná, zůstává ve zdroji: %@\n",
        "Priečinok sa nedá načítať: %@": "Složku nelze načíst: %@",
        "Priečinok sa nenašiel": "Složka nebyla nalezena",
        "Priečinok sa nepodarilo vytvoriť": "Složku se nepodařilo vytvořit",
        "Priečinok „%@“ sa stane presnou kópiou priečinka „%@“. Všetko, čo je v cieli navyše, sa ZMAŽE. Nedá sa to vrátiť.": "Složka „%@“ se stane přesnou kopií složky „%@“. Vše, co je v cíli navíc, se SMAŽE. Nelze to vrátit.",
        "Priečinok:": "Složka:",
        "Pripojiť": "Připojit",
        "Pripojiť sa k serveru": "Připojit se k serveru",
        "Pripojiť sa k serveru alebo sieťovému priečinku": "Připojit se k serveru nebo síťové složce",
        "Pripojiť sa k serveru…": "Připojit se k serveru…",
        "Pripájam sa a načítavam…": "Připojuji se a načítám…",
        "Pripájam sa k %@…": "Připojuji se k %@…",
        "Priveľa súborov naraz": "Příliš mnoho souborů najednou",
        "Program bsdtar nie je nainštalovaný.": "Program bsdtar není nainstalovaný.",
        "Prvých %@ výsledkov – spresnite hľadanie.": "Prvních %@ výsledků – upřesněte hledání.",
        "Príkaz, ktorý by sa spustil pri kopírovaní": "Příkaz, který by se spustil při kopírování",
        "Príklady, ktoré si napíšete sami, sa pridajú do tejto ponuky. Zmeny sa prejavia pri ďalšom otvorení tohto okna.": "Příklady, které si napíšete sami, se přidají do této nabídky. Změny se projeví při dalším otevření tohoto okna.",
        "Príklady:": "Příklady:",
        "Písmená:": "Písmena:",
        "Pôvodná ikona": "Původní ikona",
        "Pôvodná veľkosť": "Původní velikost",
        "Pôvodný názov": "Původní název",
        "Pýtam sa %@…": "Ptám se %@…",
        "Raz denne skontrolovať, či vyšla nová verzia": "Jednou denně zkontrolovat, zda vyšla nová verze",
        "Regulárny výraz": "Regulární výraz",
        "Regulárny výraz nie je platný.": "Regulární výraz není platný.",
        "Režim:": "Režim:",
        "Riadky navyše: %@, chýbajúce: %@": "Řádky navíc: %@, chybějící: %@",
        "Rovnaký obsah v priečinku %@ a jeho podpriečinkoch": "Stejný obsah ve složce %@ a jejích podsložkách",
        "Rozbaleným súborom sa nepodarilo nastaviť značku karantény.": "Rozbaleným souborům se nepodařilo nastavit značku karantény.",
        "Rozbaľujem z archívu…": "Rozbaluji z archivu…",
        "Rozdielov: %@ · označené doprava: %@, doľava: %@": "Rozdílů: %@ · označeno doprava: %@, doleva: %@",
        "Rozpoznať text": "Rozpoznat text",
        "Rozpoznať text (%@)": "Rozpoznat text (%@)",
        "Rozšírené atribúty (xattr)": "Rozšířené atributy (xattr)",
        "Rsync Commander %@ je aktuálny.": "Rsync Commander %@ je aktuální.",
        "Rsync Commander vie poslať súbory do AI, ktorú už používate – Claude, ChatGPT alebo Gemini. Netreba žiadny kľúč ani nastavovanie: appka otvorí okno služby v prehliadači (alebo v appke Claude) s vašou otázkou a súbory dá do schránky, odkiaľ ich vložíte (⌘V) alebo ich pretiahnete z panela. Sama nič neodosiela – o odoslaní rozhodnete vy v okne AI.": "Rsync Commander umí poslat soubory do AI, kterou už používáte – Claude, ChatGPT nebo Gemini. Není třeba žádný klíč ani nastavování: aplikace otevře okno služby v prohlížeči (nebo v aplikaci Claude) s vaším dotazem a soubory vloží do schránky, odkud je vložíte (⌘V) nebo je přetáhnete z panelu. Sama nic neodesílá – o odeslání rozhodnete vy v okně AI.",
        "Rsync Commander – inštalácia rsyncu": "Rsync Commander – instalace rsyncu",
        "Rsync Commander – obľúbené": "Rsync Commander – oblíbené",
        "Rýchla akcia sa nepodarila": "Rychlá akce se nezdařila",
        "Rýchle akcie": "Rychlé akce",
        "S heslami k serverom vnútri musí mať heslo aspoň %@ znakov.": "S hesly k serverům uvnitř musí mít heslo aspoň %@ znaků.",
        "S týmto heslom sa súbor nedá otvoriť. Skúste to znova.": "S tímto heslem soubor nelze otevřít. Zkuste to znovu.",
        "S vlastným API kľúčom odpovedá AI priamo v appke: zhrnie či preloží označené súbory, popíše obrázky a navrhne názvy súborov podľa obsahu (Hromadné premenovanie → Navrhnúť názvy cez AI). Platíte službe podľa spotreby; kľúč je uložený v Kľúčenke. Pred každým odoslaním appka ukáže, ktoré súbory a kam pôjdu.": "S vlastním klíčem API odpovídá AI přímo v aplikaci: shrne či přeloží označené soubory, popíše obrázky a navrhne názvy souborů podle obsahu (Hromadné přejmenování → Navrhnout názvy přes AI). Službě platíte podle spotřeby; klíč je uložen v Klíčence. Před každým odesláním aplikace ukáže, které soubory a kam půjdou.",
        "SMB (Windows, NAS)": "SMB (Windows, NAS)",
        "SSH / SFTP: prehliadanie a prenos cez rsync. Použite tie isté údaje ako pre SFTP; server musí mať nainštalovaný rsync. SMB, AFP a NFS pripojí Finder ako disk a nájdete ho potom v ponuke Disky.": "SSH / SFTP: procházení a přenos přes rsync. Použijte stejné údaje jako pro SFTP; server musí mít nainstalovaný rsync. SMB, AFP a NFS připojí Finder jako disk a najdete ho pak v nabídce Disky.",
        "Schránka alebo ťahaný obsah neobsahuje platné cesty k súborom.": "Schránka nebo tažený obsah neobsahuje platné cesty k souborům.",
        "Server %@ sa pýta": "Server %@ se ptá",
        "Server je pripojený priamo cez rsync, bez ssh, takže na ňom nejde spustiť príkaz.": "Server je připojen přímo přes rsync, bez ssh, takže na něm nelze spustit příkaz.",
        "Server neodpovedá – vypršal čas na spojenie. Skontrolujte, či je zapnutý a dostupný v tejto sieti (alebo cez VPN) a či sedí adresa a port.": "Server neodpovídá – vypršel čas na spojení. Zkontrolujte, zda je zapnutý a dostupný v této síti (nebo přes VPN) a zda sedí adresa a port.",
        "Server nie je v sieti dosiahnuteľný – skontrolujte pripojenie k sieti alebo VPN.": "Server není v síti dosažitelný – zkontrolujte připojení k síti nebo VPN.",
        "Server odmietol prihlásenie – skontrolujte meno, heslo alebo kľúč.": "Server odmítl přihlášení – zkontrolujte jméno, heslo nebo klíč.",
        "Server odmietol spojenie – na tomto porte nebeží SSH alebo ho blokuje firewall.": "Server odmítl spojení – na tomto portu neběží SSH nebo ho blokuje firewall.",
        "Server spojenie nečakane ukončil.": "Server spojení nečekaně ukončil.",
        "Servery": "Servery",
        "Sivá": "Šedá",
        "Skontrolovať aktualizácie…": "Zkontrolovat aktualizace…",
        "Skontrolovať znova": "Zkontrolovat znovu",
        "Skontroluj gramatiku a chyby a navrhni opravy.": "Zkontroluj gramatiku a chyby a navrhni opravy.",
        "Skopírované, ale zdroj sa nepodarilo zmazať: %@": "Zkopírováno, ale zdroj se nepodařilo smazat: %@",
        "Skopíruje položky do cieľa a potom ich zmaže zo zdroja. Ak je zapnuté overenie, zdroj sa zmaže až po úspešnom overení.": "Zkopíruje položky do cíle a pak je smaže ze zdroje. Pokud je zapnuté ověření, zdroj se smaže až po úspěšném ověření.",
        "Skopíruje vybrané položky do cieľa. V cieli sa nič nemaže, existujúce zhodné súbory sa preskočia.": "Zkopíruje vybrané položky do cíle. V cíli se nic nemaže, existující shodné soubory se přeskočí.",
        "Skryté súbory": "Skryté soubory",
        "Skrytý:": "Skrytý:",
        "Skupín: %@, navyše zaberajú %@": "Skupin: %@, navíc zabírají %@",
        "Skúsiť znova": "Zkusit znovu",
        "Skúška nanečisto": "Zkouška nanečisto",
        "Služba nevrátila žiadne modely.": "Služba nevrátila žádné modely.",
        "Služba odmietla pre limit alebo minutý kredit (429). Skúste neskôr alebo skontrolujte účet.": "Služba odmítla kvůli limitu nebo vyčerpanému kreditu (429). Zkuste to později nebo zkontrolujte účet.",
        "Služba:": "Služba:",
        "Smer": "Směr",
        "Smer:": "Směr:",
        "Spolu %@ · položiek: %@": "Celkem %@ · položek: %@",
        "Spočítať veľkosť priečinka": "Spočítat velikost složky",
        "Spočítať veľkosť priečinkov": "Spočítat velikost složek",
        "Spravovať úlohy…": "Spravovat úlohy…",
        "Spustiteľný:": "Spustitelný:",
        "Spustiť": "Spustit",
        "Spustiť hneď": "Spustit hned",
        "Spustiť úlohu „%@“?": "Spustit úlohu „%@“?",
        "Späť": "Zpět",
        "Spýtať sa AI": "Zeptat se AI",
        "Spýtať sa AI…": "Zeptat se AI…",
        "Stav": "Stav",
        "Stiahnuté": "Stažené",
        "Stiahnuť": "Stáhnout",
        "Stiahnuť Ollama": "Stáhnout Ollama",
        "Stiahnuť súbor zo zariadenia": "Stáhnout soubor ze zařízení",
        "Svetlý": "Světlý",
        "Symbolický odkaz z archívu sa neotvára – skopírujte ho von": "Symbolický odkaz z archivu se neotevírá – zkopírujte ho ven",
        "Synchronizovať označené": "Synchronizovat označené",
        "Synchronizovať označené (%@)": "Synchronizovat označené (%@)",
        "Súbor": "Soubor",
        "Súbor je pre TFTP priveľký.": "Soubor je pro TFTP příliš velký.",
        "Súbor sa nedá použiť": "Soubor nelze použít",
        "Súbor sa nedá prečítať": "Soubor nelze přečíst",
        "Súbor sa nedá prečítať.": "Soubor nelze přečíst.",
        "Súbor sa nedá zapísať.": "Do souboru nelze zapisovat.",
        "Súbor sa nepodarilo stiahnuť": "Soubor se nepodařilo stáhnout",
        "Súbor sa nepodarilo uložiť do „%@“.": "Soubor se nepodařilo uložit do „%@“.",
        "Súbor so súčtami musí byť v priečinku panela.": "Soubor se součty musí být ve složce panelu.",
        "Súbor v cieli už je": "Soubor v cíli už je",
        "Súbor „%@“ je na porovnanie priveľký (viac ako 50 MB).": "Soubor „%@“ je pro porovnání příliš velký (víc než 50 MB).",
        "Súbor „%@“ sa nedá prečítať.": "Soubor „%@“ nelze přečíst.",
        "Súbory sa dajú preniesť aj cez SSH (zbalia sa programom tar a na druhej strane rozbalia). Oproti rsyncu sa prenesie všetko, nielen zmeny, súbory s rovnakým menom v cieli sa prepíšu a prenos sa neoveruje kontrolnými súčtami.": "Soubory lze přenést i přes SSH (zabalí se programem tar a na druhé straně rozbalí). Na rozdíl od rsyncu se přenese všechno, nejen změny, soubory se stejným jménem v cíli se přepíšou a přenos se neověřuje kontrolními součty.",
        "Súbory sa líšia: %@": "Soubory se liší: %@",
        "Súbory sa posielajú len vtedy, keď kliknete na Odoslať, a len na adresu zvolenej služby. Vlastný server (napr. Ollama na tomto počítači) nechá súbory doma. Citlivé a firemné súbory posielajte len tam, kde to smiete.": "Soubory se odesílají jen tehdy, když kliknete na Odeslat, a jen na adresu zvolené služby. Vlastní server (např. Ollama na tomto počítači) nechá soubory doma. Citlivé a firemní soubory posílejte jen tam, kde smíte.",
        "Súbory zo servera alebo z archívu najprv skopírujte na disk.": "Soubory ze serveru nebo z archivu nejdřív zkopírujte na disk.",
        "Súbory:": "Soubory:",
        "Súčet je v schránke.": "Součet je ve schránce.",
        "Súčty sú v schránke (%@).": "Součty jsou ve schránce (%@).",
        "Súčty sú zo súboru „%@“": "Součty jsou ze souboru „%@“",
        "Sťahujem %@ zo servera…": "Stahuji %@ ze serveru…",
        "Sťahujem…": "Stahuji…",
        "TFTP pracuje s priečinkom na tomto počítači": "TFTP pracuje se složkou na tomto počítači",
        "TFTP – zariadenie v sieti": "TFTP – zařízení v síti",
        "TFTP – zariadenie v sieti…": "TFTP – zařízení v síti…",
        "Tab prepína panely · Enter otvorí · medzerník náhľad · ⌫ o úroveň vyššie · F4 upraviť · F5 kopírovať · F6 presunúť · F2 premenovať · F7 nový priečinok · F8 zmazať": "Tab přepíná panely · Enter otevře · mezerník náhled · ⌫ o úroveň výš · F4 upravit · F5 kopírovat · F6 přesunout · F2 přejmenovat · F7 nová složka · F8 smazat",
        "Taká položka už v obľúbených je": "Taková položka už v oblíbených je",
        "Tento typ archívu appka nevie čítať.": "Tento typ archivu aplikace neumí číst.",
        "Teraz": "Teď",
        "Terminál (macOS)": "Terminál (macOS)",
        "Terminál sa dá otvoriť v lokálnom priečinku alebo na serveri cez SSH.": "Terminál lze otevřít v místní složce nebo na serveru přes SSH.",
        "Terminál sa nepodarilo otvoriť": "Terminál se nepodařilo otevřít",
        "Terminál:": "Terminál:",
        "Text [N]": "Text [N]",
        "Text v kurzore:": "Text v kurzoru:",
        "Tieto položky sa preniesť nedajú": "Tyto položky nelze přenést",
        "Tieto položky v cieli chýbajú alebo sa líšia (> súbor by sa preniesol, *deleting je v cieli navyše):\n\n%@": "Tyto položky v cíli chybí nebo se liší (> soubor by se přenesl, *deleting je v cíli navíc):\n\n%@",
        "Tlačidlo Nainštalovať otvorí Terminál a spustí „brew install rsync“.": "Tlačítko Nainstalovat otevře Terminál a spustí „brew install rsync“.",
        "Tlačidlo Nainštalovať otvorí Terminál, ktorý najprv nainštaluje Homebrew (správca balíkov z brew.sh, vypýta si heslo k Macu) a potom rsync.": "Tlačítko Nainstalovat otevře Terminál, který nejdřív nainstaluje Homebrew (správce balíčků z brew.sh, vyžádá si heslo k Macu) a pak rsync.",
        "Tmavý": "Tmavý",
        "Toto nie je export obľúbených": "Toto není export oblíbených",
        "Toto umiestnenie sa porovnať nedá": "Toto umístění nelze porovnat",
        "Treba vlastný API kľúč: Nastavenia → AI s kľúčom.": "Je potřeba vlastní klíč API: Nastavení → AI s klíčem.",
        "Trvalo to viac ako 5 minút.": "Trvalo to víc než 5 minut.",
        "Tu sa Terminál otvoriť nedá": "Zde nelze otevřít Terminál",
        "Tu sa priečinok vytvoriť nedá": "Zde nelze vytvořit složku",
        "Typ:": "Typ:",
        "Téma okna:": "Motiv okna:",
        "Ukončením sa prebiehajúce prenosy zrušia. Neskôr sa dajú spustiť znova a rsync naviaže tam, kde skončil.": "Ukončením se probíhající přenosy zruší. Později je lze spustit znovu a rsync naváže tam, kde skončil.",
        "Ukončiť Rsync Commander": "Ukončit Rsync Commander",
        "Ukončiť a zrušiť prenosy": "Ukončit a zrušit přenosy",
        "Ukázať cieľ vo Finderi": "Zobrazit cíl ve Finderu",
        "Ukázať v paneli": "Zobrazit v panelu",
        "Ukázať vo Finderi": "Zobrazit ve Finderu",
        "Uložené do „%@“.": "Uloženo do „%@“.",
        "Uložené heslo server neprijal.": "Server uložené heslo nepřijal.",
        "Uložené úlohy": "Uložené úlohy",
        "Uložiť": "Uložit",
        "Uložiť ako úlohu": "Uložit jako úlohu",
        "Uložiť ako úlohu…": "Uložit jako úlohu…",
        "Uložiť do Kľúčenky": "Uložit do Klíčenky",
        "Uložiť do Kľúčenky aj heslá k serverom zo súboru (%@)": "Uložit do Klíčenky i hesla k serverům ze souboru (%@)",
        "Uložiť…": "Uložit…",
        "Uloží obľúbené priečinky a servery do súboru zašifrovaného heslom": "Uloží oblíbené složky a servery do souboru zašifrovaného heslem",
        "Uloží sa do: %@": "Uloží se do: %@",
        "Uloží súčty do súboru, ktorý prečíta aj sha256sum -c": "Uloží součty do souboru, který přečte i sha256sum -c",
        "Upratovanie": "Úklid",
        "Upraviť  F4": "Upravit  F4",
        "Upraviť obľúbené": "Upravit oblíbené",
        "Upraviť obľúbené…": "Upravit oblíbené…",
        "Upraviť obľúbenú položku": "Upravit oblíbenou položku",
        "Upraviť v editore": "Upravit v editoru",
        "Upraviť…": "Upravit…",
        "Urobí z cieľa presnú kópiu zdroja – v cieli ZMAŽE všetko, čo v zdroji nie je (--delete).": "Udělá z cíle přesnou kopii zdroje – v cíli SMAŽE vše, co ve zdroji není (--delete).",
        "Uvoľní sa približne %@, keď kôš vyprázdnite. Z koša ich ešte môžete vrátiť.": "Uvolní se přibližně %@, až koš vysypete. Z koše je ještě můžete vrátit.",
        "Už prenesené súbory ostanú na mieste. Keď ten istý prenos spustíte znova, rsync preskočí hotové súbory a naviaže tam, kde skončil.": "Už přenesené soubory zůstanou na místě. Když stejný přenos spustíte znovu, rsync přeskočí hotové soubory a naváže tam, kde skončil.",
        "Už ste mali: %@": "Už jste měli: %@",
        "Už v obľúbených, nastavenia aktualizované (%@): ": "Už v oblíbených, nastavení aktualizováno (%@): ",
        "Užitočné pri prenose cez sieť.": "Užitečné při přenosu přes síť.",
        "V cieli už všetko je": "V cíli už je všechno",
        "V cieli už všetko je – nebolo čo kopírovať.": "V cíli už je všechno – nebylo co kopírovat.",
        "V cieli:   %@": "V cíli:   %@",
        "V druhom paneli otvorte cieľový priečinok.": "V druhém panelu otevřete cílovou složku.",
        "V druhom paneli otvorte priečinok, s ktorým chcete porovnávať.": "V druhém panelu otevřete složku, se kterou chcete porovnávat.",
        "V každej skupine ostane neoznačený najstarší súbor (zvyčajne originál).": "V každé skupině zůstane neoznačený nejstarší soubor (obvykle originál).",
        "V niektorej skupine sú označené všetky súbory": "V některé skupině jsou označeny všechny soubory",
        "V priečinku %@": "Ve složce %@",
        "V priečinku %@ a jeho podpriečinkoch": "Ve složce %@ a jejích podsložkách",
        "V priečinku je podpriečinok s menom „%@“ – zvoľte iný názov.": "Ve složce je podsložka s názvem „%@“ – zvolte jiný název.",
        "V priečinku: %@": "Ve složce: %@",
        "V schránke nie sú žiadne súbory": "Ve schránce nejsou žádné soubory",
        "V schránke: %@ – ⌘V vloží kópiu, ⌥⌘V presunie": "Ve schránce: %@ – ⌘V vloží kopii, ⌥⌘V přesune",
        "V sieti sa nič nenašlo (SSH, SMB)": "V síti se nic nenašlo (SSH, SMB)",
        "V sieti…": "V síti…",
        "V súbore „%@“ sa nenašli žiadne súčty.": "V souboru „%@“ nebyly nalezeny žádné součty.",
        "V súboroch sa nenašiel žiadny text: %@": "V souborech nebyl nalezen žádný text: %@",
        "V tomto priečinku už existuje položka „%@“.": "V této složce už existuje položka „%@“.",
        "V zozname ostane len Domov, Plocha, Dokumenty a Stiahnuté. Všetky ostatné priečinky aj servery sa z obľúbených odoberú.": "V seznamu zůstane jen Domů, Plocha, Dokumenty a Stažené soubory. Všechny ostatní složky i servery se z oblíbených odeberou.",
        "V ňom sa otvorí AI agent aj „Otvoriť Terminál v tomto priečinku“.": "Otevře se v něm AI agent i „Otevřít Terminál v této složce“.",
        "VEĽKÉ PÍSMENÁ": "VELKÁ PÍSMENA",
        "Veľkosti sa v archíve nepočítajú": "Velikosti se v archivu nepočítají",
        "Veľkosť": "Velikost",
        "Veľkosť a dátum:": "Velikost a datum:",
        "Veľkosť priečinkov v archíve appka nepočíta": "Velikost složek v archivu aplikace nepočítá",
        "Veľkosť sa nepodarilo zistiť: %@": "Velikost se nepodařilo zjistit: %@",
        "Veľkosť:": "Velikost:",
        "Vlastná adresa": "Vlastní adresa",
        "Vlastná adresa:": "Vlastní adresa:",
        "Vlastné farby": "Vlastní barvy",
        "Vlastné parametre": "Vlastní parametry",
        "Vlastné poradie": "Vlastní pořadí",
        "Vlastné príklady… (otvorí súbor v editore)": "Vlastní příklady… (otevře soubor v editoru)",
        "Vlastný server (Ollama, LM Studio …)": "Vlastní server (Ollama, LM Studio …)",
        "Vložiť": "Vložit",
        "Vložiť obsah textových súborov priamo do otázky": "Vložit obsah textových souborů přímo do dotazu",
        "Vnútri archívu sa dá prechádzať, otvárať súbory a kopírovať ich von (F5). Meniť obsah archívu ani v ňom spúšťať nástroje appka nevie.": "Uvnitř archivu lze procházet, otevírat soubory a kopírovat je ven (F5). Měnit obsah archivu ani v něm spouštět nástroje aplikace neumí.",
        "Vo FileZille sa nenašli žiadne miesta.": "Ve FileZille nebyla nalezena žádná místa.",
        "Vo vzdialenom umiestnení sa priečinky vytvárať nedajú. Pri kopírovaní si rsync cieľový priečinok vytvorí sám.": "Ve vzdáleném umístění nelze vytvářet složky. Při kopírování si rsync cílovou složku vytvoří sám.",
        "Vpravo: %@": "Vpravo: %@",
        "Vrátiť pôvodné nastavenie": "Vrátit původní nastavení",
        "Vstavaný rsync v macOS nevie bezpečne pracovať s názvami na serveri, ktoré obsahujú medzery alebo špeciálne znaky. Nainštalujte novší rsync: ikona v menu lište → Nainštalovať novší rsync…": "Vestavěný rsync v macOS neumí bezpečně pracovat s názvy na serveru, které obsahují mezery nebo speciální znaky. Nainstalujte novější rsync: ikona v řádku nabídek → Nainstalovat novější rsync…",
        "Vyberte aplikáciu, v ktorej sa majú súbory otvoriť": "Vyberte aplikaci, ve které se mají soubory otevřít",
        "Vyberte aplikáciu, v ktorej sa majú súbory upravovať": "Vyberte aplikaci, ve které se mají soubory upravovat",
        "Vyberte súbor s exportom obľúbených (.rscfav).": "Vyberte soubor s exportem oblíbených (.rscfav).",
        "Vyberte súbor so súkromným kľúčom (nie .pub)": "Vyberte soubor se soukromým klíčem (ne .pub)",
        "Vyberte súbor so súčtami (SHA256SUMS, súbor.iso.sha256 …)": "Vyberte soubor se součty (SHA256SUMS, soubor.iso.sha256 …)",
        "Vyberte súbor, ktorý vytvoril Rsync Commander cez Exportovať…": "Vyberte soubor, který vytvořil Rsync Commander přes Exportovat…",
        "Vybrať": "Vybrat",
        "Vybrať priečinok…": "Vybrat složku…",
        "Vybrať príklad…": "Vybrat příklad…",
        "Vybrať všetko": "Vybrat vše",
        "Vybrať…": "Vybrat…",
        "Vymazať": "Vymazat",
        "Vymazať dokončené zo zoznamu": "Vymazat dokončené ze seznamu",
        "Vymeniť obsah panelov": "Prohodit obsah panelů",
        "Vymeniť panely": "Prohodit panely",
        "Vynechať": "Vynechat",
        "Vynechať .DS_Store": "Vynechat .DS_Store",
        "Vypnúť": "Vypnout",
        "Vyprázdni všetky polia": "Vyprázdní všechna pole",
        "Vyskúšať": "Vyzkoušet",
        "Vysoká kvalita, väčší súbor.": "Vysoká kvalita, větší soubor.",
        "Vystrihnúť": "Vyjmout",
        "Vysunuté: %@": "Vysunuto: %@",
        "Vysunúť": "Vysunout",
        "Vysvetli, čo robí tento kód alebo skript.": "Vysvětli, co dělá tento kód nebo skript.",
        "Vysvetliť cez AI": "Vysvětlit přes AI",
        "Vysvetliť chybu: %@": "Vysvětlit chybu: %@",
        "Vysúvam…": "Vysouvám…",
        "Vytiahni dôležité údaje (dátumy, sumy, mená) do tabuľky.": "Vytáhni důležité údaje (data, částky, jména) do tabulky.",
        "Vytvoriť": "Vytvořit",
        "Vytvoriť PDF": "Vytvořit PDF",
        "Vytvorí priečinok v aktívnom paneli (F7 alebo ⇧⌘N)": "Vytvoří složku v aktivním panelu (F7 nebo ⇧⌘N)",
        "Vytvorí sa v: %@": "Vytvoří se v: %@",
        "Vzdialené umiestnenie sa dá použiť iba ako cieľ. Prepnite sa do panela s lokálnymi súbormi.": "Vzdálené umístění lze použít jen jako cíl. Přepněte se do panelu s místními soubory.",
        "Vzdialené umiestnenie – obsah sa nezobrazuje, dá sa použiť iba ako cieľ.": "Vzdálené umístění – obsah se nezobrazuje, lze ho použít jen jako cíl.",
        "Vzhľad:": "Vzhled:",
        "Výsledok": "Výsledek",
        "Vľavo: %@": "Vlevo: %@",
        "Všeobecné": "Obecné",
        "Všetko malými písmenami": "Vše malými písmeny",
        "Všetko, čo appka vie využiť, je nainštalované.": "Vše, co aplikace umí využít, je nainstalované.",
        "Všetky súbory z výberu sú v cieli „%@“ s rovnakou veľkosťou aj časom zmeny, preto sa nič nekopíruje a nie je ani čo prepísať.\n\nAk chcete istotu, že sa zhoduje aj obsah, dajte ho overiť kontrolnými súčtami.": "Všechny soubory z výběru jsou v cíli „%@“ se stejnou velikostí i časem změny, proto se nic nekopíruje a není ani co přepsat.\n\nPokud chcete jistotu, že se shoduje i obsah, nechte ho ověřit kontrolními součty.",
        "Z archívu sa nedá rozbaliť: %@": "Z archivu nelze rozbalit: %@",
        "Z archívu sa nepodarilo rozbaliť": "Z archivu se nepodařilo rozbalit",
        "Z koša ich ešte môžete vrátiť.": "Z koše je ještě můžete vrátit.",
        "Z priečinka %@:\n\n%@": "Ze složky %@:\n\n%@",
        "Zabudne všetky naposledy použité ciele.": "Zapomene všechny naposledy použité cíle.",
        "Zachová práva, vlastníka a časy.": "Zachová práva, vlastníka a časy.",
        "Zadajte adresu zariadenia, napr. 192.168.1.1.": "Zadejte adresu zařízení, např. 192.168.1.1.",
        "Zadajte cestu k priečinku alebo ho vyberte tlačidlom Vybrať…": "Zadejte cestu ke složce nebo ji vyberte tlačítkem Vybrat…",
        "Zadajte heslo alebo kód, ktorým bol export zašifrovaný.": "Zadejte heslo nebo kód, kterým byl export zašifrován.",
        "Zadajte názov alebo adresu servera, napr. server.example.com, a meno používateľa bez medzier.": "Zadejte název nebo adresu serveru, např. server.example.com, a jméno uživatele bez mezer.",
        "Zadajte názov súboru v zariadení.": "Zadejte název souboru v zařízení.",
        "Zapnuté: po zatvorení okna ostane appka v menu lište, kde vidno aj priebeh prenosov. Vypnuté: appka ostane v Docku ako bežná aplikácia a priebeh ukazuje okno Prenosy a odznak na ikone v Docku.": "Zapnuto: po zavření okna zůstane aplikace v řádku nabídek, kde je vidět i průběh přenosů. Vypnuto: aplikace zůstane v Docku jako běžná aplikace a průběh ukazuje okno Přenosy a odznak na ikoně v Docku.",
        "Zapnúť": "Zapnout",
        "Zapnúť AI priamo v appke (cez API)": "Zapnout AI přímo v aplikaci (přes API)",
        "Zariadenie neodpovedá. Skontrolujte adresu, či na ňom beží TFTP server (UDP port 69) a či ho nezablokoval firewall.": "Zařízení neodpovídá. Zkontrolujte adresu, zda na něm běží TFTP server (UDP port 69) a zda ho nezablokoval firewall.",
        "Zariadenie odmietlo prenos: %@": "Zařízení odmítlo přenos: %@",
        "Zariadenie:": "Zařízení:",
        "Zastavené.": "Zastaveno.",
        "Zastaviť": "Zastavit",
        "Zavrieť": "Zavřít",
        "Zavrieť kartu": "Zavřít kartu",
        "Zavrieť kartu (⌘W)": "Zavřít kartu (⌘W)",
        "Zavrieť kartu alebo okno": "Zavřít kartu nebo okno",
        "Zbaliť do %@": "Zabalit do %@",
        "Zbaliť do %@ (%@)": "Zabalit do %@ (%@)",
        "Zdroj a cieľ sa zhodujú": "Zdroj a cíl se shodují",
        "Zdroj a cieľ sú rovnaké": "Zdroj a cíl jsou stejné",
        "Zdroj musí byť lokálny priečinok": "Zdroj musí být místní složka",
        "Zdroj sa zmaže až po úspešnom overení kontrolnými súčtami.": "Zdroj se smaže až po úspěšném ověření kontrolními součty.",
        "Zdroj zmazaný.\n": "Zdroj smazán.\n",
        "Zdroj úlohy sa nenašiel": "Zdroj úlohy nebyl nalezen",
        "Zdroj:     %@": "Zdroj:     %@",
        "Zelená": "Zelená",
        "Zelený terminál": "Zelený terminál",
        "Zhrň obsah v niekoľkých bodoch.": "Shrň obsah v několika bodech.",
        "Zmazané natrvalo: %@": "Smazáno natrvalo: %@",
        "Zmazať": "Smazat",
        "Zmazať  F8": "Smazat  F8",
        "Zmazať natrvalo": "Smazat natrvalo",
        "Zmazať „%@“?": "Smazat „%@“?",
        "Zmaže označené položky v aktívnom paneli vrátane obsahu priečinkov (F8 alebo ⌘⌫)": "Smaže označené položky v aktivním panelu včetně obsahu složek (F8 nebo ⌘⌫)",
        "Zmenené": "Změněno",
        "Zmenené: %@": "Změněno: %@",
        "Zmeniť dátum a atribúty": "Změnit datum a atributy",
        "Zmeniť dátum a atribúty…": "Změnit datum a atributy…",
        "Zmeniť heslo": "Změnit heslo",
        "Zmeny sa nepodarilo nahrať na server": "Změny se nepodařilo nahrát na server",
        "Zmeny zisťuje obsahom namiesto veľkosti a času. Pomalšie.": "Změny zjišťuje podle obsahu místo velikosti a času. Pomalejší.",
        "Zmení názov, priečinok, a pri serveri aj adresu, používateľa, port a kľúč": "Změní název, složku a u serveru i adresu, uživatele, port a klíč",
        "Zo servera %@:\n\n%@": "Ze serveru %@:\n\n%@",
        "Zobraziť alebo skryť výpis rsyncu": "Zobrazit nebo skrýt výpis rsyncu",
        "Zobraziť návod": "Zobrazit návod",
        "Zobraziť priebeh v Termináli": "Zobrazit průběh v Terminálu",
        "Zobraziť skryté súbory": "Zobrazit skryté soubory",
        "Zobrazovať AI v menu po pravom kliku": "Zobrazovat AI v nabídce po pravém kliknutí",
        "Zobrazovať ikonu v menu lište": "Zobrazovat ikonu v řádku nabídek",
        "Zobrazí aj súbory a priečinky, ktorých názov sa začína bodkou (⇧⌘.)": "Zobrazí i soubory a složky, jejichž název začíná tečkou (⇧⌘.)",
        "Zrkadlenie a overenie potrebujú rsync aj na serveri. Nainštalujte ho tam (napr. sudo apt install rsync), alebo súbory len skopírujte – kopírovanie a presun idú aj cez SSH.": "Zrcadlení a ověření potřebují rsync i na serveru. Nainstalujte ho tam (např. sudo apt install rsync), nebo soubory jen zkopírujte – kopírování a přesun fungují i přes SSH.",
        "Zrkadlenie maže súbory v cieli": "Zrcadlení maže soubory v cíli",
        "Zrkadliť": "Zrcadlit",
        "Zrušené": "Zrušeno",
        "Zrušiť": "Zrušit",
        "Zrušiť označenie": "Zrušit označení",
        "Zrušiť prenos": "Zrušit přenos",
        "Zrušiť prenos?": "Zrušit přenos?",
        "Zrušiť všetky": "Zrušit všechny",
        "Zrušiť všetky (%@)…": "Zrušit všechny (%@)…",
        "Zrušiť všetky prenosy (%@)?": "Zrušit všechny přenosy (%@)?",
        "Zruší bežiaci prenos (⌘.). Už prenesené súbory ostanú, neskôr sa dá pokračovať.": "Zruší běžící přenos (⌘.). Už přenesené soubory zůstanou, později lze pokračovat.",
        "Zruší celý prenos, nič sa neprenesie": "Zruší celý přenos, nic se nepřenese",
        "[N] = pôvodný názov bez prípony, [C] = počítadlo. Napr. „Dovolenka [C]“ alebo „[N]_kópia“. Prípona sa zachová.": "[N] = původní název bez přípony, [C] = počítadlo. Např. „Dovolená [C]“ nebo „[N]_kopie“. Přípona se zachová.",
        "[N] = pôvodný názov bez prípony, [C] = počítadlo. Pri regulárnom výraze znamená $1 v poli Nahradiť text z prvej zátvorky. Prípona súboru sa nemení. Výsledok vidíte v tabuľke skôr, než čokoľvek potvrdíte.": "[N] = původní název bez přípony, [C] = počítadlo. U regulárního výrazu znamená $1 v poli Nahradit text z první závorky. Přípona souboru se nemění. Výsledek vidíte v tabulce dřív, než cokoli potvrdíte.",
        "[N] text": "[N] text",
        "archív – len na čítanie": "archiv – jen pro čtení",
        "archívy ako priečinky: zip, tar, tar.gz / bz2 / xz / zst, 7z, rar, cab, lha, cpio, xar, deb, rpm": "archivy jako složky: zip, tar, tar.gz / bz2 / xz / zst, 7z, rar, cab, lha, cpio, xar, deb, rpm",
        "archívy arj a tie 7z a rar, ktoré tar neprečíta": "archivy arj a ty 7z a rar, které tar nepřečte",
        "bez dátumu v EXIF: %@": "bez data v EXIF: %@",
        "bez limitu": "bez limitu",
        "chýba": "chybí",
        "chýba alebo sa nedá prečítať": "chybí nebo nelze přečíst",
        "dokumenty (docx, xlsx, pptx, odt…) v rýchlej akcii Vytvoriť PDF": "dokumenty (docx, xlsx, pptx, odt…) v rychlé akci Vytvořit PDF",
        "heslo alebo číselný kód": "heslo nebo číselný kód",
        "iná veľkosť": "jiná velikost",
        "iný obsah": "jiný obsah",
        "iný čas zmeny": "jiný čas změny",
        "inštalácia chýbajúcich nástrojov príkazom brew": "instalace chybějících nástrojů příkazem brew",
        "kapitola 3.txt → kapitola 03.txt": "kapitola 3.txt → kapitola 03.txt",
        "kopírovanie, presun, zrkadlenie a overenie – jadro appky": "kopírování, přesun, zrcadlení a ověření – jádro aplikace",
        "len vpravo": "jen vpravo",
        "len vľavo": "jen vlevo",
        "lomka v názve": "lomítko v názvu",
        "líši sa": "liší se",
        "líši sa, rovnaký čas": "liší se, stejný čas",
        "macOS zmenu neprijal.": "macOS změnu nepřijal.",
        "malé písmená": "malá písmena",
        "nainštalované": "nainstalováno",
        "napr. --max-size=2G -e 'ssh -p 2222'": "např. --max-size=2G -e 'ssh -p 2222'",
        "napr. firmware.bin": "např. firmware.bin",
        "nedá sa prečítať": "nelze přečíst",
        "nedá sa prečítať: %@": "nelze přečíst: %@",
        "neplatný názov servera alebo používateľa": "neplatný název serveru nebo uživatele",
        "nepodarilo sa: %@ (napr. %@)": "nepodařilo se: %@ (např. %@)",
        "nepovinné – napr. ~/.ssh/id_ed25519": "nepovinné – např. ~/.ssh/id_ed25519",
        "nezhoduje sa: %@": "neshoduje se: %@",
        "nie je súbor": "není soubor",
        "novší vpravo": "novější vpravo",
        "novší vpravo – prepíše sa starším": "novější vpravo – přepíše se starším",
        "novší vľavo": "novější vlevo",
        "novší vľavo – prepíše sa starším": "novější vlevo – přepíše se starším",
        "obrázok sa nedá prečítať": "obrázek nelze přečíst",
        "obsah priečinka „%@“": "obsah složky „%@“",
        "odkaz na iný súbor": "odkaz na jiný soubor",
        "overujem…": "ověřuji…",
        "označené %@ z %@": "označeno %@ z %@",
        "označené: %@ (%@)": "označeno: %@ (%@)",
        "očakávaný: ": "očekávaný: ",
        "pokyny pre AI, napr. dátum na začiatok (nepovinné)": "pokyny pro AI, např. datum na začátek (nepovinné)",
        "použiť uložené heslo pre %@": "použít uložené heslo pro %@",
        "presunúť": "přesunout",
        "pripojenie na servery (SSH / SFTP)": "připojení k serverům (SSH / SFTP)",
        "prvý rozdiel je na bajte %@": "první rozdíl je na bajtu %@",
        "prázdny názov": "prázdný název",
        "prístup odmietnutý": "přístup odepřen",
        "pôvodná": "původní",
        "rovnaký názov viackrát": "stejný název vícekrát",
        "rsync sa nepodarilo spustiť: %@": "rsync se nepodařilo spustit: %@",
        "rsync skončil s kódom %@%@": "rsync skončil s kódem %@%@",
        "rsync vie pracovať len medzi týmto Macom a serverom. V jednom z panelov otvorte lokálny priečinok.": "rsync umí pracovat jen mezi tímto Macem a serverem. V jednom z panelů otevřete místní složku.",
        "rsync vie prenášať len medzi týmto Macom a serverom. V jednom z panelov otvorte lokálny priečinok.": "rsync umí přenášet jen mezi tímto Macem a serverem. V jednom z panelů otevřete místní složku.",
        "rsync zlyhal": "rsync selhal",
        "scan_0042_final.pdf → 0042.pdf": "scan_0042_final.pdf → 0042.pdf",
        "sips skončil s chybou %@": "sips skončil s chybou %@",
        "skopírovať": "zkopírovat",
        "spolu viac ako 30 MB": "celkem více než 30 MB",
        "správa.pdf → 2026 správa.pdf": "zpráva.pdf → 2026 zpráva.pdf",
        "správa.pdf → správa kópia.pdf": "zpráva.pdf → zpráva kopie.pdf",
        "ssh v macOS tento formát nevie čítať. Preveďte ho na formát OpenSSH:\n\nbrew install putty\nputtygen kluc.ppk -O private-openssh -o ~/.ssh/kluc\n\na potom vyberte prevedený súbor.": "ssh v macOS tento formát neumí číst. Převeďte ho do formátu OpenSSH:\n\nbrew install putty\nputtygen kluc.ppk -O private-openssh -o ~/.ssh/kluc\n\na pak vyberte převedený soubor.",
        "súbor sa nenašiel": "soubor nebyl nalezen",
        "súbor už existuje": "soubor už existuje",
        "súčasť macOS": "součást macOS",
        "taký priečinok v archíve nie je": "taková složka v archivu není",
        "tento typ súboru AI neprečíta": "tento typ souboru AI nepřečte",
        "text je väčší ako 200 kB": "text je větší než 200 kB",
        "text vnútri súborov (nepovinné) – veľkosť písmen nerozhoduje": "text uvnitř souborů (nepovinné) – na velikosti písmen nezáleží",
        "text, ktorý sa má v názve nahradiť": "text, který se má v názvu nahradit",
        "to isté ešte raz": "totéž ještě jednou",
        "už existuje": "už existuje",
        "vlastný server": "vlastní server",
        "vložte kľúč": "vložte klíč",
        "voľné %@": "volné %@",
        "vstavaný v macOS: funguje s obmedzeniami, odporúča sa 3.1 alebo novší": "vestavěný v macOS: funguje s omezeními, doporučuje se 3.1 nebo novější",
        "vzory oddelené čiarkou, napr. *.tmp, node_modules": "vzory oddělené čárkou, např. *.tmp, node_modules",
        "zariadeniu došlo miesto": "zařízení došlo místo",
        "zhoduje sa: %@": "shoduje se: %@",
        "zostáva %@": "zbývá %@",
        "Áno, pripojiť": "Ano, připojit",
        "Úloha uložená – nájdete ju v menu Úlohy.": "Úloha uložena – najdete ji v nabídce Úlohy.",
        "Úlohy": "Úlohy",
        "Úpravy": "Úpravy",
        "Čaká vo fronte": "Čeká ve frontě",
        "Čakám na odpoveď…": "Čekám na odpověď…",
        "Červená": "Červená",
        "Čo do AI vložíte, spracuje daná služba podľa svojich podmienok. Citlivé a firemné súbory posielajte len tam, kde to smiete (napr. do firemného ChatGPT).": "Co do AI vložíte, zpracuje daná služba podle svých podmínek. Citlivé a firemní soubory posílejte jen tam, kam smíte (např. do firemního ChatGPT).",
        "Čo má AI so súbormi urobiť?": "Co má AI se soubory udělat?",
        "Čo zaberá miesto": "Co zabírá místo",
        "Čo zaberá miesto…": "Co zabírá místo…",
        "Čítam archív…": "Čtu archiv…",
        "časť názvu, alebo maska s * a ? (napr. *.jpg)": "část názvu, nebo maska s * a ? (např. *.jpg)",
        "čím (prázdne = odstrániť)": "čím (prázdné = odstranit)",
        "číslic:": "číslic:",
        "Ďalšia karta": "Další karta",
        "Ďalšie možnosti": "Další možnosti",
        "Ďalšie voľby": "Další volby",
        "Ťahaním zväčšíte alebo zmenšíte výpis pod panelmi": "Tažením zvětšíte nebo zmenšíte výpis pod panely",
        "Žiadne duplicity sa nenašli.": "Žádné duplicity nebyly nalezeny.",
        "Žiadne prenosy": "Žádné přenosy",
        "Žiadne súbory.": "Žádné soubory.",
        "Žltá": "Žlutá",
        "„%@“ nie je platná adresa. Server zadajte ako user@server:/cesta – názov smie obsahovať písmená, číslice, bodky a pomlčky a nesmie pomlčkou začínať.": "„%@“ není platná adresa. Server zadejte jako user@server:/cesta – název smí obsahovat písmena, číslice, tečky a pomlčky a nesmí pomlčkou začínat.",
        "„%@“ sa nedá otvoriť ako PDF.": "„%@“ nelze otevřít jako PDF.",
        "„%@“ sa nedá otvoriť ako obrázok.": "„%@“ nelze otevřít jako obrázek.",
        "„%@“ sa nedá otvoriť.": "„%@“ nelze otevřít.",
        "„%@“ sa nepodarilo previesť do PDF (LibreOffice).": "„%@“ se nepodařilo převést do PDF (LibreOffice).",
        "„%@“ sa nepodarilo previesť.": "„%@“ se nepodařilo převést.",
        "„%@“ už v priečinku je": "„%@“ už ve složce je",
        "„%@“ v cieli už je": "„%@“ v cíli už je",
        "„%@“ v cieli už je  (%@ z %@)": "„%@“ v cíli už je  (%@ z %@)",
        "„Ukázať vo Finderi“ otvárať v Rsync Commanderi": "„Zobrazit ve Finderu“ otevírat v Rsync Commanderu",
        "„Ukázať vo Finderi“ v iných aplikáciách (napr. stiahnuté súbory v prehliadači) otvorí priečinok v paneli tejto appky a položku v ňom označí. Vo Finderi samotnom sa priečinky otvárajú ďalej vo Finderi a príkaz open v Termináli ich tiež pošle Finderu – macOS iné nastavenie pre priečinky nedovolí. Vypnutím sa vráti Finder.": "„Zobrazit ve Finderu“ v jiných aplikacích (např. stažené soubory v prohlížeči) otevře složku v panelu této aplikace a položku v ní označí. Ve Finderu samotném se složky otevírají dál ve Finderu a příkaz open v Terminálu je také pošle Finderu – macOS jiné nastavení pro složky nedovolí. Vypnutím se vrátí Finder.",
        "✓ %@ nahrané na server (%@)": "✓ %@ nahráno na server (%@)",
        "✓ Funguje. Odpoveď: %@": "✓ Funguje. Odpověď: %@",
        "✓ Hotovo": "✓ Hotovo",
        "✓ Kľúč je uložený v Kľúčenke.": "✓ Klíč je uložen v Klíčence.",
        "✓ Nainštalovaný: %@": "✓ Nainstalováno: %@",
        "✓ Odoslané.": "✓ Odesláno.",
        "✓ Stiahnuté do „%@“.": "✓ Staženo do „%@“.",
        "✓ Súbory sú rovnaké.": "✓ Soubory jsou stejné.",
        "✓ Súčet sa zhoduje.": "✓ Součet se shoduje.",
        "✓ Už je medzi obľúbenými": "✓ Už je mezi oblíbenými",
        "✓ Všetky súčty sa zhodujú (%@).": "✓ Všechny součty se shodují (%@).",
        "✓ Zhoduje sa": "✓ Shoduje se",
        "✓ zhoduje sa": "✓ shoduje se",
        "✓ „%@“ už je medzi obľúbenými": "✓ „%@“ už je mezi oblíbenými",
        "✗ %@ sa nepodarilo nahrať na server": "✗ %@ se nepodařilo nahrát na server",
        "✗ nezhoduje sa": "✗ neshoduje se",
        "Presunúť označené súbory (%@) do koša?": "Přesunout označené soubory (%@) do koše?",
        "Súbory (%@): %@%@": "Soubory (%@): %@%@",
        "Spýtať sa AI na označené súbory (%@)…": "Zeptat se AI na vybrané soubory (%@)…",
        "Vytvoriť PDF z označených súborov (%@)": "Vytvořit PDF z vybraných souborů (%@)",
        "Hotovo, súborov: %@.": "Hotovo, souborů: %@.",
        "Prebieha prenos": "Probíhá přenos",
        "Prebiehajú prenosy (%@)": "Probíhají přenosy (%@)",
        "položiek: %@": "položek: %@",
        "filter: %@ z %@": "filtr: %@ z %@",
        "Položky (%@) z %@": "Položky (%@) z %@",
        "Zmazať položky (%@)?": "Smazat položky (%@)?",
        "položky (%@)": "položky (%@)",
        "Presunúť položky (%@) do koša?": "Přesunout položky (%@) do koše?",
        "Položiek v súbore: %@. Pridajú sa tie, ktoré ešte nemáte; existujúce položky, porty, kľúče ani heslá sa neprepíšu.": "Položek v souboru: %@. Přidají se ty, které ještě nemáte; existující položky, porty, klíče ani hesla se nepřepíšou.",
        "Zmenených názvov: %@ z %@.": "Změní se názvů: %@ z %@.",
        "Odoslať obsah položiek (%@) do %@?": "Odeslat obsah položek (%@) do %@?",
        "AI navrhla názvy (%@) – skontrolujte ich v tabuľke a potom Premenovať.": "AI navrhla názvy (%@) – zkontrolujte je v tabulce a pak Přejmenovat.",
        "⚠︎ Rozdielov: %@": "⚠︎ Rozdílů: %@",
        "\nOverenie – rozdielov: %@.\n": "\nOvěření – rozdílů: %@.\n",
        "Overenie našlo rozdiely (%@)%@": "Ověření našlo rozdíly (%@)%@",
        " – zariadenie odpovedá: %@": " – zařízení odpovídá: %@",
        "K portu nemáte prístup.": "K portu nemáte přístup.",
        "Koniec: Ctrl-A, potom K a Y. Break (napr. obnova hesla): Ctrl-A, potom B.": "Konec: Ctrl-A, potom K a Y. Break (např. obnova hesla): Ctrl-A, potom B.",
        "Konzola switcha, routera a podobných zariadení cez USB konzolový kábel. Appka kábel nájde sama, zistí rýchlosť linky a otvorí konzolu v termináli (Nastavenia → AI → Terminál).": "Konzole switche, routeru a podobných zařízení přes USB konzolový kabel. Aplikace kabel najde sama, zjistí rychlost linky a otevře konzoli v terminálu (Nastavení → AI → Terminál).",
        "Kábel:": "Kabel:",
        "Nenašiel sa žiadny kábel – zapojte USB konzolový kábel": "Nenašel se žádný kabel – připojte USB konzolový kabel",
        "Otvoriť konzolu": "Otevřít konzoli",
        "Port používa iný program (napr. už otvorená konzola).": "Port používá jiný program (např. už otevřená konzole).",
        "Rýchlosť:": "Rychlost:",
        "Sériová konzola": "Sériová konzole",
        "Sériová konzola…": "Sériová konzole…",
        "USB sériový port": "USB sériový port",
        "Uložiť záznam relácie do priečinka panela": "Uložit záznam relace do složky panelu",
        "V systéme chýba program screen.": "V systému chybí program screen.",
        "Zariadenie neodpovedalo – konzola je na 9600 b/s. Ak v nej nič nevidíte, stlačte Enter, prípadne zvoľte inú rýchlosť.": "Zařízení neodpovědělo – konzole běží na 9600 b/s. Pokud v ní nic nevidíte, stiskněte Enter, případně zvolte jinou rychlost.",
        "Zistiť automaticky": "Zjistit automaticky",
        "Zisťujem rýchlosť linky…": "Zjišťuji rychlost linky…",
        "Záznam sa ukladá do priečinka na disku – otvorte ho v paneli.": "Záznam se ukládá do složky na disku – otevřete ji v panelu.",
        "konzola": "konzole",
        "✓ Konzola je otvorená (%@ b/s).": "✓ Konzole je otevřená (%@ b/s).",
        "✓ Rýchlosť %@ b/s": "✓ Rychlost %@ b/s",
        "Overuje sa obsah kontrolnými súčtami…": "Ověřuje se obsah kontrolními součty…",
        " · overené": " · ověřeno",
        "Po prenose sa zdroj a cieľ porovnávajú kontrolnými súčtami. Pri veľkých súboroch to chvíľu trvá.": "Po přenosu se zdroj a cíl porovnávají kontrolními součty. U velkých souborů to chvíli trvá.",
        "Zdroj a cieľ sa po prenose zhodujú (overené kontrolnými súčtami).": "Zdroj a cíl se po přenosu shodují (ověřeno kontrolními součty).",
        "Terminálová verzia…":
            "Verze pro Terminál…",
        "Dva panely ako v mc (F5 kopírovať, F10 koniec):":
            "Dva panely jako v mc (F5 kopírovat, F10 konec):",
        "Terminálová verzia (rscc)":
            "Verze pro Terminál (rscc)",
        "V Termináli môžete kopírovať, presúvať, zrkadliť a overovať aj bez okna – s tými istými obľúbenými a servermi, napríklad:":
            "V Terminálu můžete kopírovat, přesouvat, zrcadlit a ověřovat i bez okna – se stejnými oblíbenými a servery, například:",
        "Príkaz má dve mená: rscc a rsync-commander-cli. Celý návod: man rscc alebo rscc --help.":
            "Příkaz má dvě jména: rscc a rsync-commander-cli. Celý návod: man rscc nebo rscc --help.",
        "Chýba Python 3 – rscc ho potrebuje. Nainštalujte ho v Termináli jedným z príkazov:":
            "Chybí Python 3, který rscc potřebuje. Nainstalujte ho v Terminálu jedním z těchto příkazů:",
        "Príkaz je pripravený: %@":
            "Příkaz je připraven: %@",
        "~/.local/bin/rscc dnes ukazuje inam: %@":
            "~/.local/bin/rscc dnes ukazuje jinam: %@",
        "Pridať príkaz rscc":
            "Přidat příkaz rscc",
        "Príkaz rscc sa nepodarilo pridať":
            "Příkaz rscc se nepodařilo přidat",
        "%@ už existuje a nie je to odkaz – appka ho neprepíše.":
            "%@ už existuje a není to odkaz – appka ho nepřepíše.",
        "V balíku appky chýba rscc.py.":
            "V balíčku appky chybí rscc.py.",
        "Príkaz rscc je pridaný":
            "Příkaz rscc je přidán",
        "Otvorte nové okno Terminálu a skúste: rscc --help":
            "Otevřete nové okno Terminálu a zkuste: rscc --help",
        "Priečinok ~/.local/bin ešte nie je v PATH. Pridajte do ~/.zprofile tento riadok a otvorte nové okno Terminálu:":
            "Složka ~/.local/bin ještě není v PATH. Přidejte do ~/.zprofile tento řádek a otevřete nové okno Terminálu:",
        "Nezabudnite ešte nainštalovať Python 3 (brew install python alebo xcode-select --install).":
            "Nezapomeňte ještě nainstalovat Python 3 (brew install python nebo xcode-select --install).",
        "Terminál: samotné rscc otvorí dva panely (inak len príkazy; panely vždy cez rscc ui)":
            "Terminál: samotné rscc otevře dva panely (jinak jen příkazy; panely vždy přes rscc ui)",
        "Platí pre príkaz rscc v Termináli. Zapnuté: samotné rscc otvorí dvojpanelové rozhranie. Vypnuté: vypíše prehľad príkazov. Príkazy ako rscc copy, skripty a cron sa správajú vždy rovnako. To isté nastavíte aj príkazom rscc ui --default / --no-default alebo v paneloch cez F9.":
            "Platí pro příkaz rscc v Terminálu. Zapnuto: samotné rscc otevře dvoupanelové rozhraní. Vypnuto: vypíše přehled příkazů. Příkazy jako rscc copy, skripty a cron se chovají vždy stejně. Totéž nastavíte i příkazem rscc ui --default / --no-default nebo v panelech klávesou F9.",
        "jednorazovo":
            "jednorázově",
        "každý deň o %@":
            "každý den v %@",
        "o %@":
            "v %@",
        "každých %@ h":
            "každých %@ h",
        "Po":
            "Po",
        "Ut":
            "Út",
        "St":
            "St",
        "Št":
            "Čt",
        "Pi":
            "Pá",
        "So":
            "So",
        "Ne":
            "Ne",
        "dnes %@":
            "dnes %@",
        "zajtra %@":
            "zítra %@",
        "Zmeškaný prenos „%@“":
            "Zmeškaný přenos „%@“",
        "Mal sa spustiť %@, keď appka nebežala.":
            "Měl se spustit %@, když aplikace nebyla spuštěná.",
        "Spustiť teraz":
            "Spustit teď",
        "Prenos sa spustí o 2 minúty":
            "Přenos se spustí za 2 minuty",
        "Zdroj sa nenašiel: %@":
            "Zdroj nebyl nalezen: %@",
        "Disk %@ nie je pripojený.":
            "Disk %@ není připojen.",
        "Prenos sa nepodarilo spustiť.":
            "Přenos se nepodařilo spustit.",
        "Zrušené.":
            "Zrušeno.",
        "Prenos „%@“ zlyhal – skúsim to znova o 5 minút":
            "Přenos „%@“ selhal – zkusím to znovu za 5 minut",
        "Pokus %@ zo %@: %@":
            "Pokus %@ z %@: %@",
        "Naplánovaný prenos „%@“ je hotový":
            "Naplánovaný přenos „%@“ je hotový",
        "Naplánovaný prenos „%@“ zlyhal":
            "Naplánovaný přenos „%@“ selhal",
        "O chvíľu":
            "Za chvíli",
        "Jednorazovo v čase":
            "Jednorázově v čase",
        "Každý deň":
            "Každý den",
        "Vo vybrané dni":
            "Ve vybrané dny",
        "Opakovane každých N hodín":
            "Opakovaně každých N hodin",
        "Naplánovať prenos":
            "Naplánovat přenos",
        "Zmeniť čas prenosu":
            "Změnit čas přenosu",
        "Appka musí v tom čase bežať (stačí v menu lište). Kým je niečo naplánované, Mac neprejde do spánku sám od seba – obrazovka zhasnúť môže, zatvorenie veka ho však uspí. Keď spojenie so serverom zlyhá alebo disk nie je pripojený, appka to skúsi znova 3-krát po 5 minútach.":
            "Aplikace musí v tu dobu běžet (stačí v liště nabídek). Dokud je něco naplánováno, Mac neusne sám od sebe – obrazovka zhasnout může, zavření víka ho však uspí. Když selže spojení se serverem nebo disk není připojen, aplikace to zkusí znovu 3krát po 5 minutách.",
        "Zrkadlenie zmaže v cieli súbory, ktoré v zdroji nie sú – v naplánovanom čase sa už nebude pýtať.":
            "Zrcadlení smaže v cíli soubory, které ve zdroji nejsou – v naplánovaný čas se už nebude ptát.",
        "minút":
            "minut",
        "hodín":
            "hodin",
        "Kedy:":
            "Kdy:",
        "O:":
            "Za:",
        "Čas:":
            "Čas:",
        "Dni:":
            "Dny:",
        "Každých:":
            "Každých:",
        "Naplánovať":
            "Naplánovat",
        "Tento čas už prešiel":
            "Tento čas už uplynul",
        "Zvoľte čas v budúcnosti.":
            "Zvolte čas v budoucnosti.",
        "Prvé spustenie: %@":
            "První spuštění: %@",
        "Vyberte aspoň jeden deň.":
            "Vyberte alespoň jeden den.",
        "Tento čas už prešiel.":
            "Tento čas už uplynul.",
        "Zmeniť čas":
            "Změnit čas",
        "Zrušiť naplánovanie":
            "Zrušit naplánování",
        "Práve beží":
            "Právě běží",
        "Ďalší pokus %@":
            "Další pokus %@",
        "Naplánované na %@":
            "Naplánováno na %@",
        "Už sa nespustí":
            "Už se nespustí",
        "Zrušiť naplánovaný prenos „%@“?":
            "Zrušit naplánovaný přenos „%@“?",
        "Nechať":
            "Ponechat",
        "Je naplánovaný prenos":
            "Je naplánovaný přenos",
        "Naplánované prenosy (%@)":
            "Naplánované přenosy (%@)",
        "Kým je appka vypnutá, naplánované prenosy sa nespustia. Najbližší: „%@“ %@. Po ďalšom spustení sa appka na zmeškané opýta.":
            "Dokud aplikace neběží, naplánované přenosy se nespustí. Nejbližší: „%@“ %@. Po dalším spuštění se aplikace zeptá na zmeškané.",
        "Ukončiť":
            "Ukončit",
        "⏰ Naplánované (%@) – najbližší %@…":
            "⏰ Naplánováno (%@) – nejbližší %@…",
        "Naplánovať prenos…":
            "Naplánovat přenos…",
        "Naplánované prenosy…":
            "Naplánované přenosy…",
        "Naplánované: „%@“ %@ – vidno ho v okne Prenosy.":
            "Naplánováno: „%@“ %@ – vidět v okně Přenosy.",
        "Naplánovať…":
            "Naplánovat…",
        "Prepísať len staršie súbory (novšie v cieli nechať)":
            "Přepsat jen starší soubory (novější v cíli ponechat)",
        "Neprepisovať súbory, ktoré v cieli už sú":
            "Nepřepisovat soubory, které už v cíli jsou",
        "Po prenose overiť obsah kontrolnými súčtami":
            "Po přenosu ověřit obsah kontrolními součty",
        "Jedna aktuálna kópia – zmenené súbory sa prepíšu":
            "Jedna aktuální kopie – změněné soubory se přepíšou",
        "Kópia + staré verzie bokom (_verzie/dátum)":
            "Kopie + staré verze stranou (_verzie/datum)",
        "Každý beh do nového priečinka s dátumom (snímky)":
            "Každý běh do nové složky s datem (snímky)",
        "posledných snímok (staršie sa zmažú)":
            "posledních snímků (starší se smažou)",
        "Ako ukladať:":
            "Jak ukládat:",
        "Ponechať:":
            "Ponechat:",
        "Súbory v cieli:":
            "Soubory v cíli:",
        "Cieľ je vždy jedna aktuálna kópia. Zmenené súbory sa prepíšu, nedokončený súbor sa pri ďalšom behu dokončí.":
            "Cíl je vždy jedna aktuální kopie. Změněné soubory se přepíšou, nedokončený soubor se při dalším běhu dokončí.",
        "Pred prepísaním alebo zmazaním sa stará verzia súboru presunie do priečinka _verzie/dátum v cieli – nič sa nestratí. Staré verzie zaberajú miesto; zmazať ich môžete kedykoľvek.":
            "Před přepsáním nebo smazáním se stará verze souboru přesune do složky _verzie/datum v cíli – nic se neztratí. Staré verze zabírají místo; smazat je můžete kdykoli.",
        "Každá záloha je v novom priečinku s dátumom a časom. Nezmenené súbory sa len prepoja s predošlou zálohou (nezaberajú miesto znova). Funguje na diskoch s pevnými odkazmi (APFS, ext4, NTFS) a na serveroch; na FAT/exFAT sa kopíruje všetko.":
            "Každá záloha je v nové složce s datem a časem. Nezměněné soubory se jen propojí s předchozí zálohou (nezabírají místo znovu). Funguje na discích s pevnými odkazy (APFS, ext4, NTFS) a na serverech; na FAT/exFAT se kopíruje vše.",
        "staré verzie v _verzie":
            "staré verze v _verzie",
        "snímky %@/%@":
            "snímky %@/%@",
        "len relatívna cesta bez „..“":
            "jen relativní cesta bez „..“",
        "len ../meno":
            "jen ../jméno",
        "Appka beží z obrazu disku alebo z dočasného miesta. Presuňte ju najprv do priečinka Aplikácie a potom príkaz pridajte znova.":
            "Aplikace běží z obrazu disku nebo z dočasného umístění. Nejprve ji přesuňte do složky Aplikace a pak příkaz přidejte znovu.",
        "Ukladať heslá k serverom do Kľúčenky":
            "Ukládat hesla k serverům do Klíčenky",
        "Zmeniť pre celý Mac…":
            "Změnit pro celý Mac…",
        "Vypnuté: heslo k serveru sa nikdy neuloží ani nepoužije z Kľúčenky – appka sa pýta zakaždým. Vypnúť si to môže každý sám; zapnúť len vtedy, keď to správca Macu nezakázal.":
            "Vypnuto: heslo k serveru se nikdy neuloží ani nepoužije z Klíčenky – aplikace se ptá pokaždé. Vypnout si to může každý sám; zapnout jen tehdy, když to správce Macu nezakázal.",
        "Pre všetkých používateľov tohto Macu: povolené":
            "Pro všechny uživatele tohoto Macu: povoleno",
        "Pre všetkých používateľov tohto Macu: zakázané správcom":
            "Pro všechny uživatele tohoto Macu: zakázáno správcem",
        "Zmazať aj uložené heslá k serverom?":
            "Smazat i uložená hesla k serverům?",
        "Zmažú sa len heslá k serverom vo vašej Kľúčenke (API kľúče k AI ostanú). Ostatní používatelia tohto Macu majú vlastné Kľúčenky – svoje uložené heslá si musí každý zmazať sám. Nech ich zmažete alebo nie, kým je ukladanie vypnuté, appka ich nepoužije.":
            "Smažou se jen hesla k serverům ve vaší Klíčence (API klíče k AI zůstanou). Ostatní uživatelé tohoto Macu mají vlastní Klíčenky – každý si svá uložená hesla musí smazat sám. Ať je smažete, nebo ne, dokud je ukládání vypnuté, aplikace je nepoužije.",
        "Zmazať moje uložené heslá":
            "Smazat má uložená hesla",
        "Zmazané heslá k serverom: %@":
            "Smazaná hesla k serverům: %@",
        "Povoliť uložené heslá na tomto Macu?":
            "Povolit uložená hesla na tomto Macu?",
        "Zakázať uložené heslá pre všetkých používateľov tohto Macu?":
            "Zakázat uložená hesla pro všechny uživatele tohoto Macu?",
        "Používatelia si potom môžu heslá k serverom ukladať do svojich Kľúčeniek (každý si to môže sám vypnúť).":
            "Uživatelé si pak mohou hesla k serverům ukládat do svých Klíčenek (každý si to může sám vypnout).",
        "Žiadny používateľ tohto Macu si heslo k serveru neuloží ani nepoužije z Kľúčenky – appka sa bude pýtať zakaždým. Zrušiť to môže len správca.":
            "Žádný uživatel tohoto Macu si heslo k serveru neuloží ani nepoužije z Klíčenky – aplikace se bude ptát pokaždé. Zrušit to může jen správce.",
        "macOS sa opýta na heslo správcu. Nastavenie sa zapíše do %@.":
            "macOS se zeptá na heslo správce. Nastavení se zapíše do %@.",
        "Povoliť…":
            "Povolit…",
        "Zakázať…":
            "Zakázat…",
        "Už beží iný prenos": "Už běží jiný přenos",
        "„%@“ môže začať hneď popri ňom, alebo počkať vo fronte, kým skončí to, čo beží teraz. Prenosy vo fronte idú po jednom.": "„%@“ může začít hned vedle něj, nebo počkat ve frontě, dokud neskončí to, co běží teď. Přenosy ve frontě běží po jednom.",
        "Do fronty": "Do fronty",
        "Nabudúce sa nepýtať (dá sa zmeniť v Nastaveniach)": "Příště se neptat (lze změnit v Nastavení)",
        "Posunúť vo fronte dopredu": "Posunout ve frontě dopředu",
        "Posunúť vo fronte dozadu": "Posunout ve frontě dozadu",
        "Opýtať sa": "Zeptat se",
        "Zaradiť do fronty": "Zařadit do fronty",
        "Spustiť hneď popri ňom": "Spustit hned vedle něj",
        "Prenos vo fronte počká, kým skončí všetko, čo bežalo, keď ste ho zadali, a prenosy pred ním vo fronte. V okne Prenosy sa dá spustiť hneď alebo posunúť vo fronte.": "Přenos ve frontě počká, dokud neskončí vše, co běželo, když jste ho zadali, a přenosy před ním ve frontě. V okně Přenosy ho lze spustit hned nebo posunout ve frontě.",
        "Keď už beží iný prenos:": "Když už běží jiný přenos:",
        "Beží prenosov: %@": "Běží přenosů: %@",
        "Čaká vo fronte: %@": "Čeká ve frontě: %@",
        "Beží viac prenosov naraz: ktorý ukázať vo výpise a v riadku s priebehom": "Běží více přenosů najednou: který ukázat ve výpisu a v řádku s průběhem",
        "Rsync Commander ako nástroj pre AI (MCP)": "Rsync Commander jako nástroj pro AI (MCP)",
        "Claude Desktop, Claude Code a ďalšie aplikácie s podporou MCP môžu Rsync Commander používať ako nástroj: prezrieť priečinky aj na serveri, porovnať ich, kopírovať s overením kontrolnými súčtami a povedať, ktorý prenos zlyhal a prečo. Pred každým krokom sa vás aplikácia opýta. Presun a zrkadlenie (mažú súbory) sú vypnuté, kým ich nepovolíte (--allow-changes). Heslá k serverom sa berú len z Kľúčenky.": "Claude Desktop, Claude Code a další aplikace s podporou MCP mohou Rsync Commander používat jako nástroj: procházet složky i na serveru, porovnávat je, kopírovat s ověřením kontrolními součty a říct, který přenos selhal a proč. Před každým krokem se vás aplikace zeptá. Přesun a zrcadlení (mažou soubory) jsou vypnuté, dokud je nepovolíte (--allow-changes). Hesla k serverům se berou jen z Klíčenky.",
        "Claude Desktop, Claude Code a ďalšie aplikácie s podporou MCP môžu Rsync Commander používať ako nástroj: prezrieť priečinky aj na serveri, porovnať ich, kopírovať s overením kontrolnými súčtami a povedať, ktorý prenos zlyhal a prečo. Pred každým krokom sa vás aplikácia opýta. Presun a zrkadlenie (mažú súbory) sú vypnuté, kým ich nepovolíte (--allow-changes). Heslá k serverom sa berú len z peňaženky systému.": "Claude Desktop, Claude Code a další aplikace s podporou MCP mohou Rsync Commander používat jako nástroj: procházet složky i na serveru, porovnávat je, kopírovat s ověřením kontrolními součty a říct, který přenos selhal a proč. Před každým krokem se vás aplikace zeptá. Přesun a zrcadlení (mažou soubory) jsou vypnuté, dokud je nepovolíte (--allow-changes). Hesla k serverům se berou jen z úložiště hesel systému.",
        "Príklady: „Zálohuj priečinok Dokumenty na server zaloha:/data a over, že dorazil celý.“ · „Porovnaj ~/Projekty s kópiou na serveri a povedz, čo na nej chýba.“ · „Ktorý prenos dnes zlyhal a prečo?“ · „Nájdi v Stiahnutých všetky PDF faktúry.“": "Příklady: „Zálohuj složku Dokumenty na server zaloha:/data a ověř, že dorazila celá.“ · „Porovnej ~/Projekty s kopií na serveru a řekni, co v ní chybí.“ · „Který přenos dnes selhal a proč?“ · „Najdi ve Stažených všechny PDF faktury.“",
        "Skopírovať príkaz pre Claude Code": "Zkopírovat příkaz pro Claude Code",
        "Skopírovať nastavenie pre Claude Desktop": "Zkopírovat nastavení pro Claude Desktop",
        "Chýba Python 3 – nainštalujte ho (brew install python alebo xcode-select --install) a skúste znova.": "Chybí Python 3 – nainstalujte ho (brew install python nebo xcode-select --install) a zkuste to znovu.",
        "✓ Skopírované. Vložte príkaz do Terminálu (raz) a v Claude Code sa objavia nástroje Rsync Commandera.": "✓ Zkopírováno. Vložte příkaz do Terminálu (jednou) a v Claude Code se objeví nástroje Rsync Commanderu.",
        "✓ Skopírované. Vložte príkaz do terminálu (raz) a v Claude Code sa objavia nástroje Rsync Commandera.": "✓ Zkopírováno. Vložte příkaz do terminálu (jednou) a v Claude Code se objeví nástroje Rsync Commanderu.",
        "✓ Skopírované. V Claude Desktop: Nastavenia → Developer → Edit Config, vložte časť „rsync-commander“ do „mcpServers“ a Claude reštartujte.": "✓ Zkopírováno. V Claude Desktop: Nastavení → Developer → Edit Config, vložte část „rsync-commander“ do „mcpServers“ a Claude restartujte.",
        "Príkaz rscc sa nenašiel – nainštalujte balík rsync-commander-cli.": "Příkaz rscc se nenašel – nainstalujte balíček rsync-commander-cli.",
        "„%@“ je medzi označenými viackrát (z rôznych priečinkov). Do jedného priečinka sa naraz preniesť nedajú – jedna by prepísala druhú. Označte len jednu z nich.": "„%@“ je mezi označenými vícekrát (z různých složek). Do jedné složky se najednou přenést nedají – jedna by přepsala druhou. Označte jen jednu z nich.",
        "Do zoznamu výsledkov sa kopírovať nedá": "Do seznamu výsledků nelze kopírovat",
        "Do zoznamu výsledkov sa vložiť nedá – otvorte priečinok": "Do seznamu výsledků nelze vložit – otevřete složku",
        "Duplicity (%@ skupín)": "Duplicity (%@ skupin)",
        "Hľadanie: %@": "Hledání: %@",
        "Hromadné premenovanie funguje v priečinku": "Hromadné přejmenování funguje ve složce",
        "Položky v zozname výsledkov sú z rôznych priečinkov. Premenujte ich jednotlivo (F2), alebo otvorte ich priečinok.": "Položky v seznamu výsledků jsou z různých složek. Přejmenujte je jednotlivě (F2), nebo otevřete jejich složku.",
        "Stlačte ⌫ – vrátite sa do priečinka, z ktorého sa hľadalo.": "Stiskněte ⌫ – vrátíte se do složky, ve které se hledalo.",
        "Stlačte Backspace – vrátite sa do priečinka, z ktorého sa hľadalo.": "Stiskněte Backspace – vrátíte se do složky, ve které se hledalo.",
        "V druhom paneli otvorte priečinok, kam sa má kopírovať.": "Ve druhém panelu otevřete složku, kam se má kopírovat.",
        "V zozname výsledkov sa priečinok vytvoriť nedá": "V seznamu výsledků nelze vytvořit složku",
        "Viac položiek má rovnaký názov": "Více položek má stejný název",
        "Všetky do panela": "Všechny do panelu",
        "Všetky duplicity sa ukážu v paneli ako zoznam – dajú sa porovnať, kopírovať či mazať ako v priečinku. ⌫ sa vráti do priečinka.": "Všechny duplicity se ukážou v panelu jako seznam – lze je porovnat, kopírovat či mazat jako ve složce. ⌫ se vrátí do složky.",
        "Všetky duplicity sa ukážu v paneli ako zoznam – dajú sa porovnať, kopírovať či mazať ako v priečinku. Backspace sa vráti do priečinka.": "Všechny duplicity se ukážou v panelu jako seznam – lze je porovnat, kopírovat či mazat jako ve složce. Backspace se vrátí do složky.",
        "Všetky nájdené položky sa ukážu v paneli ako zoznam – dajú sa kopírovať, presúvať, mazať či premenovať ako v priečinku. ⌫ sa vráti do priečinka.": "Všechny nalezené položky se ukážou v panelu jako seznam – lze je kopírovat, přesouvat, mazat či přejmenovat jako ve složce. ⌫ se vrátí do složky.",
        "Všetky nájdené položky sa ukážu v paneli ako zoznam – dajú sa kopírovať, presúvať, mazať či premenovať ako v priečinku. Backspace sa vráti do priečinka.": "Všechny nalezené položky se ukážou v panelu jako seznam – lze je kopírovat, přesouvat, mazat či přejmenovat jako ve složce. Backspace se vrátí do složky.",
        "výsledky – ⌫ späť do priečinka": "výsledky – ⌫ zpět do složky",
        "výsledky – Backspace späť do priečinka": "výsledky – Backspace zpět do složky",
        "Zobraziť v paneli": "Zobrazit v panelu",
        "Označte v zozname výsledkov súbory alebo priečinky, ktoré chcete %@.": "Označte v seznamu výsledků soubory nebo složky, které chcete %@.",
        "Viac…": "Více…",
        "Menej": "Méně",
        "AI neodpovedala v očakávanom tvare – skúste to opísať inak.": "AI neodpověděla v očekávané podobě – zkuste to popsat jinak.",
        "Odošle sa:": "Odešle se:",
        "Skontrolujte, čo sa odošle, a kliknite na Odoslať.": "Zkontrolujte, co se odešle, a klikněte na Odeslat.",
        "Vyplniť (AI)": "Vyplnit (AI)",
        "Odošle sa len táto veta do %@.": "Odešle se jen tato věta do %@.",
        "Vyplnené – skontrolujte to.": "Vyplněno – zkontrolujte to.",
        "Opíšte, čo hľadáte – napr. fotky z leta 2024 väčšie ako 5 MB": "Popište, co hledáte – např. fotky z léta 2024 větší než 5 MB",
        "Opísať slovami, čo vynechať (AI)": "Popsat slovy, co vynechat (AI)",
        "Čo vynechať?": "Co vynechat?",
        "napr. bez node_modules, dočasných súborov a videí": "např. bez node_modules, dočasných souborů a videí",
        "AI nenavrhla žiadne masky.": "AI nenavrhla žádné masky.",
        "Doplnené: %@": "Doplněno: %@",
        "napr. každý pracovný deň o 22:00, nechať 5 verzií": "např. každý pracovní den ve 22:00, nechat 5 verzí",
        "Slovami:": "Slovy:",
        "Vyplnené – skontrolujte čas a dni.": "Vyplněno – zkontrolujte čas a dny.",
        "Zhrnúť (AI)": "Shrnout (AI)",
        "Zhrnutie porovnania": "Shrnutí porovnání",
        "Odošlú sa len cesty rozdielov (%@), nie obsah súborov, do %@.": "Odešlou se jen cesty rozdílů (%@), ne obsah souborů, do %@.",
        "Roztriediť priečinok (AI)": "Roztřídit složku (AI)",
        "Roztriediť priečinok (AI)…": "Roztřídit složku (AI)…",
        "Pokyny (nepovinné) – napr. faktúry podľa roku, fotky zvlášť": "Pokyny (nepovinné) – např. faktury podle roku, fotky zvlášť",
        "Navrhnúť": "Navrhnout",
        "Presunúť do": "Přesunout do",
        "V priečinku nie sú žiadne súbory.": "Ve složce nejsou žádné soubory.",
        "Navrhnúť odošle len názvy týchto súborov (%@) do %@, nie ich obsah.": "Navrhnout odešle jen názvy těchto souborů (%@) do %@, ne jejich obsah.",
        "Priečinok má viac súborov – berie sa prvých %@.": "Složka má víc souborů – bere se prvních %@.",
        "Vrátiť späť": "Vrátit zpět",
        "Presunúť označené": "Přesunout označené",
        "AI nenavrhla žiadne presuny.": "AI nenavrhla žádné přesuny.",
        "Návrh: %@ súborov do %@ priečinkov. Skontrolujte ho – stĺpec „Presunúť do“ sa dá upraviť, odznačené ostanú na mieste.": "Návrh: %@ souborů do %@ složek. Zkontrolujte ho – sloupec „Přesunout do“ lze upravit, neoznačené zůstanou na místě.",
        "Presunuté: %@.": "Přesunuto: %@.",
        "Kým je okno otvorené, dá sa to vrátiť späť.": "Dokud je okno otevřené, dá se to vrátit zpět.",
        "Nepresunuté: %@": "Nepřesunuto: %@",
        "Vrátené späť.": "Vráceno zpět.",
        "Vrátené späť, okrem %@ súborov (na pôvodnom mieste je už iný súbor).": "Vráceno zpět, kromě %@ souborů (na původním místě už je jiný soubor).",
        "Roztriediť sa dá priečinok na tomto počítači": "Roztřídit lze složku na tomto počítači",
        "Najprv zapnite AI s kľúčom": "Nejprve zapněte AI s klíčem",
        "Roztriedenie navrhuje AI cez API. Nastavte ju v Nastavenia → AI s kľúčom.": "Roztřídění navrhuje AI přes API. Nastavte ji v Nastavení → AI s klíčem.",
        "Spustí sa, keď skončia prenosy pred ním.": "Spustí se, až skončí přenosy před ním.",
        "Spustiť znova": "Spustit znovu",
        "Druhý panel: ": "Druhý panel: ",
        "Cieľ:": "Cíl:",
        "Vyskúšať spojenie": "Vyzkoušet spojení",
        "✓ Spojenie funguje, do priečinka sa dá zapisovať.": "✓ Spojení funguje, do složky lze zapisovat.",
        "✗ Server odpovedá, ale priečinok neexistuje alebo sa doň nedá zapisovať.": "✗ Server odpovídá, ale složka neexistuje nebo do ní nelze zapisovat.",
        "Pripojenie zlyhalo (kód %@).": "Připojení selhalo (kód %@).",
        "✗ Disk %@ nie je pripojený.": "✗ Disk %@ není připojen.",
        "✓ Priečinok existuje a dá sa doň zapisovať.": "✓ Složka existuje a lze do ní zapisovat.",
        "✗ Priečinok neexistuje alebo sa doň nedá zapisovať.": "✗ Složka neexistuje nebo do ní nelze zapisovat.",
        "Zvoľte ako cieľ priečinok na tomto Macu.": "Zvolte jako cíl složku na tomto Macu.",
        "Zvoľte ako cieľ priečinok na tomto počítači.": "Zvolte jako cíl složku na tomto počítači.",
        "Vynechať z prenosu": "Vynechat z přenosu",
        "\n[vynechané z prenosu: %@]\n": "\n[vynecháno z přenosu: %@]\n",
        "Naplánované prenosy": "Naplánované přenosy",
        "Naplánované: „%@“ %@": "Naplánováno: „%@“ %@",
        "spolu %@": "celkem %@",
        "Otvoriť okno Prenosy": "Otevřít okno Přenosy",
        "Vymazať dokončené": "Vymazat dokončené",
        "Cesta nesmie začínať pomlčkou: %@": "Cesta nesmí začínat pomlčkou: %@",
        "Súbory s novým riadkom v názve sa na serveri nepočítajú: %@": "Soubory s novým řádkem v názvu se na serveru nepočítají: %@",
        "Názov s novým riadkom sa nedá synchronizovať – skopírujte ho ručne.": "Název s novým řádkem nelze synchronizovat – zkopírujte ho ručně.",
        "Na mieste sieťového disku %@ je teraz pripojený iný server – prenos sa nespustil.": "Na místě síťového disku %@ je teď připojen jiný server – přenos se nespustil.",
        "Na mieste sieťového disku %@ je teraz pripojený iný server – prenos sa zastavil.": "Na místě síťového disku %@ je teď připojen jiný server – přenos se zastavil.",
        "Sieťový disk %@ nie je pripojený – prenos sa nespustil, aby nič nezapísal na tento počítač.": "Síťový disk %@ není připojen – přenos se nespustil, aby nic nezapsal do tohoto počítače.",
        "Sieťový disk %@ medzičasom zmizol – prenos sa zastavil, aby nič nezapísal na tento počítač.": "Síťový disk %@ mezitím zmizel – přenos se zastavil, aby nic nezapsal do tohoto počítače.",
        "Sieťové disky odpojené (%@) – znova ich pripojíte v ponuke Disky.": "Síťové disky odpojeny (%@) – znovu je připojíte v nabídce Disky.",
        "Sieťový disk %@ sa odpojí po skončení prenosu.": "Síťový disk %@ se odpojí po skončení přenosu.",
        "Sieťový disk %@ sa nepodarilo odpojiť: %@": "Síťový disk %@ se nepodařilo odpojit: %@",
        "Pripojiť znova: %@": "Znovu připojit: %@",
        "Pri odchode panela zo sieťového disku ponúknuť jeho vysunutie": "Při odchodu panelu ze síťového disku nabídnout jeho vysunutí",
        "Vysunúť sieťový disk „%@“?": "Vysunout síťový disk „%@“?",
        "Panel z neho odišiel a nepoužíva ho iný panel ani prenos.": "Panel z něj odešel a nepoužívá ho jiný panel ani přenos.",
        "Nechať pripojený": "Nechat připojený",
        "Nepýtať sa": "Neptat se",
        "Appka musí v tom čase bežať (stačí ikona v oznamovacej oblasti). Kým je niečo naplánované, počítač neprejde do spánku sám od seba – obrazovka zhasnúť môže, zatvorenie veka notebooku ho však uspí. Keď spojenie so serverom zlyhá alebo disk nie je pripojený, appka to skúsi znova 3-krát po 5 minútach.": "Aplikace musí v tu dobu běžet (stačí ikona v oznamovací oblasti). Dokud je něco naplánováno, počítač sám neusne – obrazovka zhasnout může, zavření víka notebooku ho však uspí. Když spojení se serverem selže nebo disk není připojen, aplikace to zkusí znovu 3krát po 5 minutách.",
        "Naplánovaný prenos": "Naplánovaný přenos",
        "Používatelia si potom môžu heslá k serverom ukladať do svojich peňaženiek (každý si to môže sám vypnúť).": "Uživatelé si pak mohou hesla k serverům ukládat do svých peněženek (každý si to může sám vypnout).",
        "Povoliť uložené heslá na tomto počítači?": "Povolit uložená hesla na tomto počítači?",
        "Pre všetkých používateľov tohto počítača: povolené": "Pro všechny uživatele tohoto počítače: povoleno",
        "Pre všetkých používateľov tohto počítača: zakázané správcom": "Pro všechny uživatele tohoto počítače: zakázáno správcem",
        "Systém nedovolil zabrániť uspaniu – počítač môže zaspať skôr, než sa naplánovaný prenos spustí.": "Systém nedovolil zabránit uspání – počítač může usnout dřív, než se naplánovaný přenos spustí.",
        "Systém sa opýta na heslo správcu. Nastavenie sa zapíše do %@.": "Systém se zeptá na heslo správce. Nastavení se zapíše do %@.",
        "Ukladať heslá k serverom do peňaženky systému": "Ukládat hesla k serverům do peněženky systému",
        "Vypnuté: heslo k serveru sa nikdy neuloží ani nepoužije z peňaženky – appka sa pýta zakaždým. Vypnúť si to môže každý sám; zapnúť len vtedy, keď to správca počítača nezakázal.": "Vypnuto: heslo k serveru se nikdy neuloží ani nepoužije z peněženky – aplikace se ptá pokaždé. Vypnout si to může každý sám; zapnout jen tehdy, když to správce počítače nezakázal.",
        "Zakázať uložené heslá pre všetkých používateľov tohto počítača?": "Zakázat uložená hesla pro všechny uživatele tohoto počítače?",
        "Zmažú sa len heslá k serverom vo vašej peňaženke (API kľúče k AI ostanú). Ostatní používatelia tohto počítača majú vlastné peňaženky – svoje uložené heslá si musí každý zmazať sám. Nech ich zmažete alebo nie, kým je ukladanie vypnuté, appka ich nepoužije.": "Smažou se jen hesla k serverům ve vaší peněžence (API klíče k AI zůstanou). Ostatní uživatelé tohoto počítače mají vlastní peněženky – každý si svá uložená hesla musí smazat sám. Ať je smažete, nebo ne, dokud je ukládání vypnuté, aplikace je nepoužije.",
        "Zmeniť pre celý počítač…": "Změnit pro celý počítač…",
        "Žiadny používateľ tohto počítača si heslo k serveru neuloží ani nepoužije z peňaženky – appka sa bude pýtať zakaždým. Zrušiť to môže len správca.": "Žádný uživatel tohoto počítače si heslo k serveru neuloží ani nepoužije z peněženky – aplikace se bude ptát pokaždé. Zrušit to může jen správce.",
        "Zatvorením okna appku ukončiť (nebeží na pozadí)": "Zavřením okna aplikaci ukončit (neběží na pozadí)",
        "Naplánované prenosy sa spúšťajú, len kým appka beží.": "Naplánované přenosy se spouštějí, jen dokud aplikace běží.",
        "Rsync Commander beží aj na pozadí": "Rsync Commander běží i na pozadí",
        "Po zatvorení okna appka nekončí – ostane ikona v menu lište vpravo hore, kde vidno aj priebeh prenosov. Na Macu s výrezom displeja môže byť ikona schovaná za výrezom, keď je v lište veľa ikon.": "Zavřením okna aplikace nekončí – zůstane ikona v řádku nabídek vpravo nahoře, kde je vidět i průběh přenosů. Na Macu s výřezem displeje může být ikona schovaná za výřezem, když je v řádku hodně ikon.",
        "Po zatvorení okna appka nekončí – ostane v Docku a priebeh prenosov ukazuje okno Prenosy.": "Zavřením okna aplikace nekončí – zůstane v Docku a průběh přenosů ukazuje okno Přenosy.",
        "Naplánované prenosy sa spúšťajú, len kým appka beží. Okno znova otvoríte opätovným spustením appky. Zmeniť sa to dá kedykoľvek v Nastavenia → Všeobecné.": "Naplánované přenosy se spouštějí, jen dokud aplikace běží. Okno znovu otevřete opětovným spuštěním aplikace. Změnit to lze kdykoli v Nastavení → Obecné.",
        "Nechať bežať na pozadí": "Nechat běžet na pozadí",
        "Ukončiť pri zatvorení okna": "Ukončit při zavření okna",
        "Vzhľad": "Vzhled",
        "Súbory a prenosy": "Soubory a přenosy",
        "Súbory": "Soubory",
        "Bezpečnosť": "Zabezpečení",
        "Terminál": "Terminál",
        "Základ": "Základ",
        "Pri mazaní ponúkať aj „Prepísať a zmazať“": "Při mazání nabízet i „Přepsat a smazat“",
        "Súbor sa pred zmazaním prepíše náhodnými dátami, takže ho bežné záchranné programy neobnovia. Určené pre USB kľúče a pamäťové karty; na SSD to nie je spoľahlivé.": "Soubor se před smazáním přepíše náhodnými daty, takže ho běžné záchranné programy neobnoví. Určeno pro USB klíče a paměťové karty; na SSD to není spolehlivé.",
    ]
    static let pl: [String: String] = [
        "\n\nNa niektorých diskoch Kôš nie je – skúste Zmazať natrvalo.": "\n\nNiektóre woluminy nie mają kosza – spróbuj Usuń trwale.",
        "\n\nNa serveri Kôš nie je – zmazanie sa nedá vrátiť.": "\n\nNa serwerze nie ma kosza – usunięcia nie można cofnąć.",
        "\n\nPriečinky sa zmažú aj s celým obsahom.": "\n\nFoldery są usuwane razem z całą zawartością.",
        "\n\nZ Koša sa dajú položky obnoviť, zmazanie natrvalo sa vrátiť nedá.": "\n\nElementy można przywrócić z kosza; trwałego usunięcia nie można cofnąć.",
        "\n\nZdroj sa zmaže hneď po úspešnom prenose.": "\n\nŹródło zostanie usunięte zaraz po udanym transferze.",
        "\n=== Prenos cez SSH (bez rsyncu) ===\n": "\n=== Transfer przez SSH (bez rsync) ===\n",
        "\nOverenie: zdroj a cieľ sa zhodujú.\n": "\nWeryfikacja: źródło i cel są zgodne.\n",
        "\nPrenesené: %@\n": "\nPrzesłano: %@\n",
        "\n[pokračujem]\n": "\n[wznowiono]\n",
        "\n[pozastavené]\n": "\n[wstrzymano]\n",
        "\n[zmena limitu rýchlosti: %@]\n": "\n[zmieniono limit prędkości: %@]\n",
        "\n… a ďalších %@": "\n… i %@ więcej",
        "\n→ %@\n\nUloží sa aj aktuálne nastavenie volieb pod panelmi. Úlohu potom spustíte z menu Úlohy.": "\n→ %@\n\nBieżące opcje pod panelami również zostaną zapisane. Uruchom zadanie później z menu Zadania.",
        " (nanečisto)": " (próbny przebieg)",
        " · nerozhodnuté: %@": " · nierozstrzygnięte: %@",
        " – zdroj ostal nedotknutý": " – źródło pozostało nietknięte",
        "%@\n\n%@\n\nSúbor ostáva otvorený v editore – po ďalšom uložení sa nahrávanie skúsi znova.": "%@\n\n%@\n\nPlik pozostaje otwarty w edytorze – wysyłanie zostanie ponowione po następnym zapisie.",
        "%@\n\nNajčastejšie ho ešte používa iná aplikácia alebo prebiehajúci prenos.": "%@\n\nZwykle używa go jeszcze inna aplikacja lub trwający transfer.",
        "%@\n\nUž prenesené súbory ostanú na mieste. Keď ten istý prenos spustíte znova, rsync preskočí hotové súbory a naviaže tam, kde skončil.": "%@\n\nJuż przesłane pliki pozostają na miejscu. Gdy ponownie uruchomisz ten sam transfer, rsync pominie ukończone pliki i będzie kontynuować tam, gdzie skończył.",
        "%@ (predvolená)": "%@ (domyślnie)",
        "%@ h %@ min": "%@ godz. %@ min",
        "%@ min %@ s": "%@ min %@ s",
        "%@ nevie prevziať otázku z odkazu.": "%@ nie może przyjąć pytania z linku.",
        "%@ nie je nainštalovaný. Návod: %@": "%@ nie jest zainstalowany. Jak zainstalować: %@",
        "%@ sa na serveri počítať nedá – zvoľte SHA-256, SHA-1, MD5 alebo SHA-512.": "%@ nie można obliczyć na serwerze – wybierz SHA-256, SHA-1, MD5 lub SHA-512.",
        "%@ × %@": "%@ × %@",
        "%@ – rsync vie len SSH/SFTP": "%@ – rsync działa tylko przez SSH/SFTP",
        "%@: kľúč je vo formáte PuTTY (.ppk), ktorý ssh nevie čítať – treba ho previesť": "%@: klucz jest w formacie PuTTY (.ppk), którego ssh nie potrafi odczytać – trzeba go przekonwertować",
        "%@: kľúčový súbor sa nenašiel (%@)": "%@: nie znaleziono pliku klucza (%@)",
        "%@: otvorené v editore. Po každom uložení sa nahrá späť na server.": "%@: otwarto w edytorze. Po każdym zapisie jest wysyłany z powrotem na serwer.",
        "(Odpoveď je skrátená – dosiahla najväčšiu dĺžku.)": "(Odpowiedź jest ucięta – osiągnęła maksymalną długość.)",
        "(bez otázky)": "(bez pytania)",
        "(treba LibreOffice)": "(wymaga LibreOffice)",
        "(vypýta si heslo k Macu; inštalácia môže trvať niekoľko minút)": "(poprosi o hasło do Maca; instalacja może potrwać kilka minut)",
        "(výpis je skrátený)": "(wynik obcięty)",
        "/cesta alebo user@server:/cesta": "/ścieżka lub user@serwer:/ścieżka",
        "/var/www  (prázdne = domovský priečinok)": "/var/www  (puste = folder domowy)",
        "0 = bez limitu. Dá sa zmeniť aj počas prenosu z ikony v menu lište.": "0 = bez limitu. Można to zmienić także podczas transferu z ikony na pasku menu.",
        "7-Zip nie je nainštalovaný.": "7-Zip nie jest zainstalowany.",
        "AI agent pracuje priamo so súbormi v priečinku: vie ich čítať, upravovať, premenovať či triediť – na všetko sa najprv opýta. Spustí sa v Termináli cez pravý klik → AI → Otvoriť AI agenta v tomto priečinku (alebo Nástroje → Otvoriť AI agenta v tomto priečinku). Inštaluje sa raz podľa návodu na odkaze; Claude Code vyžaduje predplatné Claude alebo účet API.": "Agent AI pracuje bezpośrednio z plikami w folderze: może je czytać, edytować, zmieniać im nazwy lub sortować – i pyta przed każdą czynnością. Uruchamia się w Terminalu przez prawy przycisk → AI → Otwórz agenta AI w tym folderze (lub Narzędzia → Otwórz agenta AI w tym folderze). Zainstaluj go raz według linku; Claude Code wymaga subskrypcji Claude lub konta API.",
        "AI agent sa spúšťa v priečinku na tomto počítači": "Agent AI działa w folderze na tym komputerze",
        "AI agent v Termináli": "Agent AI w Terminalu",
        "AI funguje so súbormi na tomto počítači": "AI pracuje z plikami na tym komputerze",
        "AI odmietla na túto otázku odpovedať.": "AI odmówiła odpowiedzi na to pytanie.",
        "AI prečíta textové súbory (do 200 kB), obrázky (zmenšené) a PDF a navrhne názvy. Priečinky, odkazy a iné súbory sa neodošlú. Nič sa nepremenuje, kým to nepotvrdíte.": "AI przeczyta pliki tekstowe (do 200 kB), obrazy (zmniejszone) i PDF i zaproponuje nazwy. Foldery, dowiązania i inne pliki nie zostaną wysłane. Nic nie zostanie przemianowane, dopóki nie potwierdzisz.",
        "AI s kľúčom": "AI z kluczem",
        "AI s vlastným kľúčom": "AI z własnym kluczem",
        "AI v prehliadači": "AI w przeglądarce",
        "AI vrátila prázdnu odpoveď.": "AI zwróciła pustą odpowiedź.",
        "AI číta len súbory na tomto počítači.": "AI czyta tylko pliki na tym komputerze.",
        "AI číta súbory %@–%@ z %@…": "AI czyta pliki %@–%@ z %@…",
        "AI:": "AI:",
        "Adresa servera musí začínať https:// (http:// len pre tento počítač alebo miestnu sieť).": "Adres serwera musi zaczynać się od https:// (http:// tylko dla tego komputera lub sieci lokalnej).",
        "Adresa „%@“ sa nenašla.": "Nie znaleziono adresu „%@”.",
        "Adresa:": "Adres:",
        "Agent:": "Agent:",
        "Aj všetko v označených priečinkoch": "Także wszystko w zaznaczonych folderach",
        "Ak sa súbor dostane do cudzích rúk, také heslo sa dá uhádnuť skúšaním. Bezpečnejšie je aspoň 12 znakov s malými aj veľkými písmenami, číslicami a inými znakmi, alebo niekoľko náhodných slov za sebou.": "Jeśli plik trafi w niepowołane ręce, takie hasło można odgadnąć metodą prób. Bezpieczniej jest użyć co najmniej 12 znaków z małymi i wielkimi literami, cyframi i innymi znakami lub kilku losowych słów z rzędu.",
        "Ako na to: označte súbory → pravý klik → AI → Spýtať sa AI… Vyberte hotovú otázku (zhrnutie, preklad, kontrola chýb, popis obrázka …) alebo napíšte vlastnú. Prihlásiť sa treba v prehliadači, ako pri bežnom používaní služby.": "Jak: zaznacz pliki → prawy przycisk → AI → Zapytaj AI… Wybierz gotowe pytanie (podsumowanie, tłumaczenie, korekta, opis obrazu …) lub napisz własne. Zaloguj się do usługi w przeglądarce jak zwykle.",
        "Aktualizácie sa nepodarilo skontrolovať": "Nie można sprawdzić dostępności aktualizacji",
        "Algoritmus:": "Algorytm:",
        "Appka Claude": "Aplikacja Claude",
        "Appka Claude sa nenašla.": "Nie znaleziono aplikacji Claude.",
        "Appka funguje aj bez označených nástrojov, len niektoré funkcie budú obmedzené. Príkazy spustite v Termináli a potom dajte Skontrolovať znova.": "Aplikacja działa także bez zaznaczonych narzędzi, tylko niektóre funkcje będą ograniczone. Uruchom polecenia w Terminalu, a następnie wybierz Sprawdź ponownie.",
        "Archív": "Archiwum",
        "Archív %@ sa nepodarilo vytvoriť.": "Nie można utworzyć archiwum %@.",
        "Archív je len na čítanie": "Archiwa są tylko do odczytu",
        "Archív je len na čítanie – položky skopírujete von cez F5": "Archiwa są tylko do odczytu – kopiuj elementy na zewnątrz klawiszem F5",
        "Archív je len na čítanie – vložiť sa doň nedá": "Archiwa są tylko do odczytu – nie można do nich wklejać",
        "Archív sa nedá prečítať.": "Nie można odczytać archiwum.",
        "Archívny režim (-a)": "Tryb archiwum (-a)",
        "Aspoň jeden súbor z každej skupiny musí ostať. Odznačte ho a skúste znova.": "Co najmniej jeden plik z każdej grupy musi pozostać. Odznacz go i spróbuj ponownie.",
        "Atribúty sa menia na tomto počítači": "Atrybuty zmienia się na tym komputerze",
        "Bez farby": "Bez koloru",
        "Bez limitu": "Bez limitu",
        "Bez tejto voľby sa súbory porovnávajú podľa veľkosti a času zmeny.": "Bez tej opcji pliki są porównywane według rozmiaru i czasu modyfikacji.",
        "Bez zmeny": "Bez zmian",
        "Bežná kvalita, rozdiel pri pozeraní takmer nevidno.": "Normalna jakość; różnica jest ledwo widoczna.",
        "Bežný vzhľad macOS": "Standardowy wygląd macOS",
        "Cez SSH sa dá kopírovať len medzi týmto počítačom a serverom.": "Przez SSH można kopiować tylko między tym komputerem a serwerem.",
        "Cez SSH sa dá naraz kopírovať len z jedného servera.": "Przez SSH można kopiować jednocześnie tylko z jednego serwera.",
        "Chýba priečinok": "Brak folderu",
        "Ciele posledných prenosov v ponuke s obľúbenými nad panelom. Nezobrazovať: appka si ich ani nepamätá.": "Cele ostatnich transferów w menu ulubionych nad panelem. Nie pokazuj: aplikacja w ogóle ich nie zapamiętuje.",
        "Cieľ je vnútri zdroja": "Cel znajduje się wewnątrz źródła",
        "Cieľ: %@\n\n": "Cel: %@\n\n",
        "Cieľový priečinok leží v jednej z označených položiek.": "Folder docelowy znajduje się wewnątrz jednego z zaznaczonych elementów.",
        "Cieľový priečinok leží v jednej z prenášaných položiek.": "Folder docelowy leży wewnątrz jednego z przesyłanych elementów.",
        "Claude otvárať v appke Claude (ak je nainštalovaná)": "Otwórz Claude w aplikacji Claude (jeśli jest zainstalowana)",
        "Cloudové úložiská": "Magazyn w chmurze",
        "Disk sa nepodarilo vysunúť": "Nie można wysunąć woluminu",
        "Disk sa nepodarilo vysunúť: %@": "Nie można wysunąć woluminu: %@",
        "Disky": "Dyski",
        "Do archívu sa nedá kopírovať a položky sa z neho nedajú presunúť – dajú sa len skopírovať von.": "Nie można kopiować do archiwum ani przenosić z niego elementów – można je tylko skopiować na zewnątrz.",
        "Do koša sa nepodarilo presunúť: %@": "Nie można przenieść do kosza: %@",
        "Do obľúbených sa dajú pridať len priečinky": "Do Ulubionych można dodawać tylko foldery",
        "Do súboru pôjdu obľúbené priečinky a servery s názvami, farbami, ikonami, portmi a cestami ku kľúčom. Súbor sa zašifruje heslom, ktoré si teraz zvolíte – pri importe ho bude treba zadať.": "Plik będzie zawierał Twoje ulubione foldery i serwery wraz z nazwami, kolorami, ikonami, portami i ścieżkami plików kluczy. Jest szyfrowany hasłem, które teraz wybierzesz – będzie potrzebne do importu.",
        "Do „%@“ sa zrkadlí %@. V rovnomenných priečinkoch v cieli sa ZMAŽE všetko, čo nie je v zdroji. Nedá sa to vrátiť.": "%2$@ zostanie odzwierciedlone jako lustrzana kopia w „%1$@”. W folderach o tej samej nazwie w celu wszystko, czego nie ma w źródle, zostanie USUNIĘTE. Tego nie można cofnąć.",
        "Dokumenty": "Dokumenty",
        "Dokumentácia": "Dokumentacja",
        "Domov": "Folder domowy",
        "Doplniť nulu pred jednociferné číslo": "Uzupełnij liczbę jednocyfrową zerem",
        "Duplicity sa hľadajú na tomto počítači": "Duplikaty są wyszukiwane na tym komputerze",
        "Dvojpanelový správca súborov nad rsyncom": "Dwupanelowy menedżer plików oparty na rsync",
        "Dátum zmeny:": "Data modyfikacji:",
        "Dôverovať tomuto serveru?": "Ufać temu serwerowi?",
        "Export je poškodený alebo ho vytvorila novšia verzia appky.": "Eksport jest uszkodzony lub został utworzony przez nowszą wersję aplikacji.",
        "Export sa nepodaril": "Eksport nie powiódł się",
        "Exportovať": "Eksportuj",
        "Exportovať obľúbené": "Eksportuj ulubione",
        "Exportovať…": "Eksportuj…",
        "FOTKA.JPG → fotka.jpg": "PHOTO.JPG → photo.jpg",
        "Farba:": "Kolor:",
        "Fialová": "Fioletowy",
        "Filtrovať": "Filtr",
        "Filtrovať názvy": "Filtruj nazwy",
        "Filtrovať názvy v tomto priečinku": "Filtruj nazwy w tym folderze",
        "Filtrovať názvy v tomto priečinku (⌘F)": "Filtruj nazwy w tym folderze (⌘F)",
        "Finder pripája disk – po pripojení ho nájdete v ponuke Disky.": "Finder montuje wolumin – po połączeniu znajdziesz go w sekcji Woluminy.",
        "Formát:": "Format:",
        "GitHub neodpovedal. Skúste to neskôr alebo si pozrite stránku vydaní.": "GitHub nie odpowiedział. Spróbuj ponownie później lub zajrzyj na stronę wydań.",
        "Heslo alebo kód musí mať aspoň %@ znakov.": "Hasło lub kod musi mieć co najmniej %@ znaków.",
        "Heslo je príliš krátke": "Hasło jest za krótkie",
        "Heslo je slabé": "Hasło jest słabe",
        "Heslo k serveru uložené v Kľúčenke appka použije až po potvrdení odtlačkom alebo heslom k Macu – pri každom novom spojení so serverom. Chráni pred tým, kto si sadne k odomknutému Macu.": "Hasło do serwera zapisane w pęku kluczy jest używane dopiero po potwierdzeniu odciskiem palca lub hasłem do Maca – przy każdym nowym połączeniu z serwerem. Chroni przed kimś, kto usiądzie przy Twoim odblokowanym Macu.",
        "Heslo k súboru": "Hasło pliku",
        "Heslo ku kľúču": "Hasło klucza",
        "Heslo pre %@": "Hasło dla %@",
        "Heslá sa nezhodujú": "Hasła nie są zgodne",
        "Heslá uložené do Kľúčenky: %@": "Hasła zapisane w pęku kluczy: %@",
        "Homebrew nie je nainštalovaný. Spúšťam oficiálny inštalátor z https://brew.sh": "Homebrew nie jest zainstalowany. Uruchamianie oficjalnego instalatora z https://brew.sh",
        "Homebrew sa nepodarilo nájsť.": "Nie można znaleźć Homebrew.",
        "Hotovo": "Gotowe",
        "Hotovo. Na porovnanie vložte očakávaný súčet.": "Gotowe. Wklej oczekiwaną sumę kontrolną, aby porównać.",
        "Hotovo. Vráťte sa do Rsync Commandera – nový rsync si nájde sám.": "Gotowe. Wróć do Rsync Commander – sam znajdzie nowy rsync.",
        "Hotová otázka…": "Gotowe pytanie…",
        "Hromadne premenovať…": "Zmień nazwy grupowo…",
        "Hromadné premenovanie (%@)": "Zmień nazwy grupowo (%@)",
        "Hľadať duplicity": "Znajdź duplikaty",
        "Hľadať duplicity…": "Znajdź duplikaty…",
        "Hľadať na VirusTotal": "Sprawdź w VirusTotal",
        "Hľadať súbory": "Znajdź pliki",
        "Hľadať súbory…": "Znajdź pliki…",
        "Hľadať:": "Znajdź:",
        "Hľadám v obsahu súborov…": "Przeszukiwanie zawartości plików…",
        "Hľadám…": "Wyszukiwanie…",
        "IMG_4821.jpg → Dovolenka 01.jpg": "IMG_4821.jpg → Wakacje 01.jpg",
        "IMG_4821.jpg → Foto 4821.jpg": "IMG_4821.jpg → Zdjęcie 4821.jpg",
        "Ikona:": "Ikona:",
        "Import je hotový": "Import zakończony",
        "Import z FileZilly dokončený": "Import z FileZilla zakończony",
        "Importovať": "Importuj",
        "Importovať aj uložené heslá do Kľúčenky macOS": "Importuj także zapisane hasła do pęku kluczy macOS",
        "Importovať miesta z FileZilly?": "Zaimportować witryny z FileZilla?",
        "Importovať obľúbené?": "Zaimportować ulubione?",
        "Importovať z FileZilly…": "Importuj z FileZilla…",
        "Importovať…": "Importuj…",
        "Iná aplikácia…": "Inna aplikacja…",
        "Inštalácia Homebrew zlyhala alebo bola prerušená.": "Instalacja Homebrew nie powiodła się lub została przerwana.",
        "Inštalácia rsyncu zlyhala. Návod: https://github.com/Lacike007/rsync-commander": "Instalacja rsync nie powiodła się. Instrukcja: https://github.com/Lacike007/rsync-commander",
        "Jantárový terminál": "Bursztynowy terminal",
        "Je dostupná verzia %@": "Dostępna jest wersja %@",
        "Jeden súbor je začiatkom druhého, druhý je dlhší.": "Jeden plik jest początkiem drugiego; drugi jest dłuższy.",
        "Kde získať kľúč": "Gdzie zdobyć klucz",
        "Kliknite na ikonu v palete alebo napíšte vlastný znak (⌃⌘medzerník otvorí všetky emoji). Prázdne pole = pôvodná ikona.": "Kliknij ikonę w palecie lub wpisz własny znak (⌃⌘Spacja otwiera wszystkie emoji). Puste = domyślna ikona.",
        "Kliknutím otočíte smer prenosu": "Kliknij, aby odwrócić kierunek transferu",
        "Kompresia (-z)": "Kompresja (-z)",
        "Kontrolné súčty": "Sumy kontrolne",
        "Kontrolné súčty všetkých súborov sedia.\n\n%@": "Sumy kontrolne wszystkich plików są zgodne.\n\n%@",
        "Kontrolné súčty…": "Sumy kontrolne…",
        "Kontrolný súčet": "Suma kontrolna",
        "Kontrolujem, čo už v cieli je…": "Sprawdzanie, co już jest w celu…",
        "Konvertovať": "Konwertuj",
        "Konvertovať obrázky (%@)": "Konwertuj obrazy (%@)",
        "Konvertovať obrázky (%@)…": "Konwertuj obrazy (%@)…",
        "Konvertovať obrázok": "Konwertuj obraz",
        "Konvertovať obrázok…": "Konwertuj obraz…",
        "Kopírovať": "Kopiuj",
        "Kopírovať cez SSH": "Kopiuj przez SSH",
        "Krátky číselný kód sa dá uhádnuť skúšaním. Ak súbor pôjde cez internet alebo budú v ňom heslá k serverom, použite dlhšie heslo.": "Krótki kod liczbowy można odgadnąć metodą prób. Jeśli plik będzie przesyłany przez internet lub zawiera hasła do serwerów, użyj dłuższego hasła.",
        "Ktoré súbory porovnať?": "Które pliki porównać?",
        "Kurzor:": "Kursor:",
        "Kvalita:": "Jakość:",
        "Kľúč je vo formáte PuTTY (.ppk)": "Klucz jest w formacie PuTTY (.ppk)",
        "Kľúč nebol prijatý (%@). Skontrolujte ho v Nastaveniach → AI s kľúčom.": "Klucz nie został przyjęty (%@). Sprawdź go w Ustawieniach → AI z kluczem.",
        "Kľúč netreba (len ak ho server vyžaduje).": "Klucz nie jest potrzebny (tylko jeśli serwer go wymaga).",
        "Kľúč sa nepodarilo uložiť do Kľúčenky.": "Nie udało się zapisać klucza w Pęku kluczy.",
        "Kľúč servera sa nezhoduje s tým, ktorý si ssh zapamätalo. Ak ste server nepreinštalovali ani nemenili, môže ísť o podvrhnutý server – nepripájajte sa, kým to neoveríte.": "Klucz serwera nie zgadza się z tym, który zapamiętał ssh. Jeśli nie reinstalowano ani nie zmieniano serwera, może to być podszywający się serwer – nie łącz się, dopóki tego nie sprawdzisz.",
        "Kľúč zatiaľ nie je uložený.": "Klucz nie jest jeszcze zapisany.",
        "Kľúč:": "Klucz:",
        "Kľúčový súbor sa nenašiel": "Nie znaleziono pliku klucza",
        "Kľúčový súbor:": "Plik klucza:",
        "Len na čítanie:": "Tylko do odczytu:",
        "Licencia MIT": "Licencja MIT",
        "Limit": "Limit",
        "Limit rýchlosti": "Limit prędkości",
        "Maska názvu:": "Maska nazwy:",
        "Mazanie zdroja": "Usuwanie źródła",
        "Mažem %@…": "Usuwanie %@…",
        "Medzerník označí alebo odznačí vybrané riadky. Klik na šípku otočí smer. Nič sa nemaže.": "Spacja zaznacza lub odznacza wybrane wiersze. Kliknij strzałkę, aby odwrócić kierunek. Nic nie jest usuwane.",
        "Medzi dvoma servermi sa porovnávať nedá": "Nie można porównywać między dwoma serwerami",
        "Medzi dvoma servermi sa prenášať nedá": "Nie można przesyłać między dwoma serwerami",
        "Mení sa len položka v obľúbených, nie priečinok na disku.": "Zmienia się tylko element w Ulubionych, nie folder na dysku.",
        "Menší súbor, môže byť vidieť straty.": "Mniejszy plik; utrata jakości może być widoczna.",
        "Miesta typu SFTP sa pridajú do obľúbených aj s portom, používateľom, kľúčovým súborom a priečinkom. Miesta typu FTP rsync nepodporuje, tie sa preskočia. Vo FileZille sa nič nezmení.": "Witryny SFTP są dodawane do Ulubionych wraz z portem, użytkownikiem, plikiem klucza i folderem. rsync nie obsługuje witryn FTP, więc są one pomijane. W FileZilla nic się nie zmienia.",
        "Model alebo adresa sa nenašli (404). Skontrolujte model v Nastaveniach.": "Nie znaleziono modelu lub adresu (404). Sprawdź model w Ustawieniach.",
        "Model:": "Model:",
        "Modelov: %@. Vyberte jeden zo zoznamu.": "Modeli: %@. Wybierz jeden z listy.",
        "Modrá": "Niebieski",
        "Moj.novy_subor.txt → Moj novy subor.txt": "My.new_file.txt → My new file.txt",
        "Máte najnovšiu verziu": "Masz najnowszą wersję",
        "Máte verziu %@. Appka nič nesťahuje sama – otvorí stránku vydania v prehliadači, kde nájdete zip aj jeho kontrolný súčet.": "Masz wersję %@. Aplikacja sama niczego nie pobiera – otwiera stronę wydania w przeglądarce, gdzie znajdziesz plik zip i jego sumę kontrolną.",
        "Môj príklad: dátum na začiatok": "Mój przykład: najpierw data",
        "Na nahranie firmvéru alebo konfigurácie do switcha, routera, telefónu a pod. a na stiahnutie súboru z neho. TFTP nemá heslo ani šifrovanie – používajte ho len v miestnej sieti.": "Do wysyłania oprogramowania układowego lub konfiguracji do przełącznika, routera, telefonu itp. oraz pobierania z niego pliku. TFTP nie ma hasła ani szyfrowania – używaj go tylko w sieci lokalnej.",
        "Na premenovanie označte v aktívnom paneli práve jednu položku.": "Aby zmienić nazwę, zaznacz dokładnie jeden element w aktywnym panelu.",
        "Na prevod dokumentov do PDF treba LibreOffice. Stiahnete ho zo stránky libreoffice.org alebo nainštalujete príkazom:\n\nbrew install --cask libreoffice": "Konwersja dokumentów do PDF wymaga LibreOffice. Pobierz go ze strony libreoffice.org lub zainstaluj poleceniem:\n\nbrew install --cask libreoffice",
        "Na serveri ho spustíte sami v Termináli (Nástroje → Otvoriť Terminál v tomto priečinku), ak je tam nainštalovaný.": "Na serwerze uruchom go samodzielnie w Terminalu (Narzędzia → Otwórz Terminal w tym folderze), jeśli jest tam zainstalowany.",
        "Na serveri je to odkaz alebo zvláštny súbor, nie obyčajný súbor.": "Na serwerze to dowiązanie lub plik specjalny, a nie zwykły plik.",
        "Na serveri nie je nainštalovaný rsync. Priečinky sa dajú prehliadať aj bez neho, ale na kopírovanie ho treba nainštalovať aj na server (napr. sudo apt install rsync).": "rsync nie jest zainstalowany na serwerze. Foldery można przeglądać bez niego, ale kopiowanie wymaga rsync także na serwerze (np. sudo apt install rsync).",
        "Na serveri sa počítajú len súbory": "Na serwerze sprawdzane są tylko pliki",
        "Na serveri „%@“ nie je rsync": "rsync nie jest zainstalowany na „%@”",
        "Na tomto serveri sa súčty počítať nedajú": "Na tym serwerze nie można obliczać sum kontrolnych",
        "Nabudúce sa nepýtať": "Nie pytaj ponownie",
        "Nahradiť:": "Zamień:",
        "Nahrávam %@ na server…": "Wysyłanie %@ na serwer…",
        "Nainštalovať": "Zainstaluj",
        "Nainštalovať novší rsync…": "Zainstaluj nowszy rsync…",
        "Najprv skúška nanečisto": "Najpierw próbny przebieg",
        "Najprv vyberte model.": "Najpierw wybierz model.",
        "Najviac %@ px na dlhšej strane": "Maksymalnie %@ px na dłuższym boku",
        "Nanečisto: nič sa neprenieslo.\n": "Próbny przebieg: nic nie zostało przesłane.\n",
        "Naposledy použité ciele": "Ostatnie cele",
        "Naposledy použité ciele:": "Ostatnie cele:",
        "Napríklad firemný ChatGPT alebo iná služba na vlastnej adrese (len https). {prompt} sa nahradí otázkou; bez neho sa otázka dá do schránky.": "Na przykład firmowy ChatGPT lub inna usługa pod własnym adresem (tylko https). {prompt} jest zastępowane pytaniem; bez niego pytanie trafia do schowka.",
        "Napíšte to isté heslo do oboch polí.": "Wpisz to samo hasło w obu polach.",
        "Napíšte, čo hľadáte, a stlačte Enter.": "Wpisz, czego szukasz, i naciśnij Enter.",
        "Naraz sa dajú prenášať položky z jedného archívu.": "Elementy można przesyłać jednocześnie tylko z jednego archiwum.",
        "Naraz sa dajú prenášať položky z tohto Macu alebo z jedného servera.": "Elementy można przesyłać z tego Maca lub jednocześnie z jednego serwera.",
        "Naraz sa dá otvoriť najviac 10 súborov.": "Jednocześnie można otworzyć maksymalnie 10 plików.",
        "Nasledujúci priečinok": "Następny folder",
        "Nastavenia": "Ustawienia",
        "Nastavenia AI…": "Ustawienia AI…",
        "Nastavenia…": "Ustawienia…",
        "Nastavenie sa nepodarilo zmeniť": "Nie można zmienić ustawienia",
        "Nastaviť na:": "Ustaw na:",
        "Naviazať na čiastočné súbory (--partial)": "Wznawiaj częściowe pliki (--partial)",
        "Navrhni výstižnejšie názvy týchto súborov.": "Zaproponuj trafniejsze nazwy dla tych plików.",
        "Navrhnúť názvy cez AI": "Zaproponuj nazwy przez AI",
        "Navrhnúť názvy cez AI…": "Zaproponuj nazwy przez AI…",
        "Načíta súbor so súčtami (SHA256SUMS, súbor.iso.sha256 …) a overí súbory v ňom uvedené": "Odczytuje plik sum kontrolnych (SHA256SUMS, plik.iso.sha256 …) i weryfikuje wymienione w nim pliki",
        "Načítavam…": "Wczytywanie…",
        "Načítať zoznam": "Wczytaj listę",
        "Našiel sa len rsync vstavaný v macOS (%@). Appka s ním funguje, ale nevie ukázať celkové percentá ani zostávajúci čas – priebeh je len orientačný.": "Znaleziono tylko rsync wbudowany w macOS (%@). Aplikacja z nim działa, ale nie może pokazać ogólnego procentu ani pozostałego czasu – postęp jest tylko przybliżony.",
        "Neboli vybrané žiadne súbory.": "Nie zaznaczono żadnych plików.",
        "Nechať bežať": "Kontynuuj",
        "Nechať z názvu len číslo": "Zachowaj z nazwy tylko numer",
        "Nedá sa otvoriť: %@": "Nie można otworzyć: %@",
        "Nemeniť": "Nie zmieniaj",
        "Neodošle sa: %@%@": "Nie zostanie wysłane: %@%@",
        "Neplatná adresa": "Nieprawidłowy adres",
        "Neplatná adresa servera": "Nieprawidłowy adres serwera",
        "Neplatný názov": "Nieprawidłowa nazwa",
        "Neplatný port": "Nieprawidłowy port",
        "Neplatný server alebo používateľ": "Nieprawidłowy serwer lub użytkownik",
        "Nepodarilo sa pripojiť k serveru %@": "Nie można połączyć się z serwerem %@",
        "Nepodarilo sa.": "Nie udało się.",
        "Neproporcionálne písmo (ako v DOS-e)": "Czcionka o stałej szerokości (jak w DOS)",
        "Neskôr": "Później",
        "Nesprávne heslo": "Nieprawidłowe hasło",
        "Nezobrazovať": "Nie pokazuj",
        "Nie je nainštalovaný.": "Nie zainstalowano.",
        "Nie je nič označené": "Nic nie jest zaznaczone",
        "Nie je tu žiadny priečinok na spočítanie": "Nie ma tu folderu do obliczenia",
        "Nie je čo spojiť.": "Nie ma nic do połączenia.",
        "Nie je čo zbaliť.": "Nie ma nic do skompresowania.",
        "Nie sú označené žiadne súbory": "Nie zaznaczono plików",
        "Niektoré položky sa nepodarilo zmazať": "Niektórych elementów nie można było usunąć",
        "Niektorý z nových názvov už v priečinku existuje.": "Jedna z nowych nazw już istnieje w folderze.",
        "Nič nekopíruje. Porovná zdroj s cieľom podľa kontrolných súčtov a vypíše rozdiely.": "Niczego nie kopiuje. Porównuje źródło z celem według sumy kontrolnej i wyświetla różnice.",
        "Nič sa nenašlo.": "Nic nie znaleziono.",
        "Nič sa nezmení, iba sa vypíše, čo by sa stalo.": "Nic nie jest zmieniane; wyświetla tylko, co by się stało.",
        "Norton / Volkov Commander": "Norton / Volkov Commander",
        "Nová karta": "Nowa karta",
        "Nové súbory vzniknú vedľa originálov, originály ostanú.": "Nowe pliki są tworzone obok oryginałów; oryginały pozostają.",
        "Nový názov": "Nowa nazwa",
        "Nový prenos počká, kým dobehne ten, čo práve beží. Čakajúci sa dá spustiť hneď z okna Prenosy.": "Nowy transfer czeka, aż zakończy się bieżący. Oczekujący transfer można uruchomić od razu z okna Transfery.",
        "Nový priečinok": "Nowy folder",
        "Nový priečinok  F7": "Nowy folder  F7",
        "Náhľad": "Podgląd",
        "Náhľad priebehu – Ctrl+C alebo zatvorenie okna prenos NEPRERUŠÍ (prenos zrušíte z ikony v menu lište).": "Podgląd postępu – Ctrl+C lub zamknięcie tego okna NIE zatrzymuje transferu (anuluj go z ikony na pasku menu).",
        "Nájde počítače v miestnej sieti, ktoré ohlasujú SSH alebo zdieľanie súborov (Bonjour / mDNS)": "Znajduje komputery w sieci lokalnej, które ogłaszają SSH lub udostępnianie plików (Bonjour / mDNS)",
        "Nájdené: %@": "Znaleziono: %@",
        "Nájdených rozdielov: %@": "Znalezione różnice: %@",
        "Nástroje": "Narzędzia",
        "Návod (otvorí sa v prehliadači)": "Poradnik (otwiera się w przeglądarce)",
        "Návod na inštaláciu": "Instrukcja instalacji",
        "Návod…": "Poradnik…",
        "Názov": "Nazwa",
        "Názov [C]": "Nazwa [C]",
        "Názov je už použitý": "Nazwa jest już zajęta",
        "Názov nesmie obsahovať lomku.": "Nazwa nie może zawierać ukośnika.",
        "Názov servera sa nedá nájsť – skontrolujte, či je napísaný správne.": "Nie można znaleźć nazwy serwera – sprawdź, czy jest poprawnie zapisana.",
        "Názov v obľúbených (nepovinné)": "Nazwa w Ulubionych (opcjonalnie)",
        "Názov v zariadení:": "Nazwa na urządzeniu:",
        "Názov:": "Nazwa:",
        "Názvy s problémom: %@ – upravte pravidlá.": "Nazwy z problemem: %@ – dostosuj reguły.",
        "O aplikácii Rsync Commander": "Rsync Commander – informacje",
        "O úroveň vyššie": "Poziom wyżej",
        "O úroveň vyššie (⌫)": "Poziom wyżej (⌫)",
        "Oba panely ukazujú ten istý priečinok": "Oba panele pokazują ten sam folder",
        "Obnoviť": "Odśwież",
        "Obnoviť oba panely (⌘R)": "Odśwież oba panele (⌘R)",
        "Obnoviť predvolené": "Przywróć domyślne",
        "Obnoviť predvolené obľúbené?": "Przywrócić domyślne ulubione?",
        "Obnoviť predvolené…": "Przywróć domyślne…",
        "Obsah označených súborov sa odošle do %@; AI navrhne názvy a vy ich v tabuľke skontrolujete.": "Zawartość zaznaczonych plików zostanie wysłana do %@; AI zaproponuje nazwy, a Ty sprawdzisz je w tabeli.",
        "Obsah priečinka %@": "Zawartość %@",
        "Obľúbené": "Ulubione",
        "Obľúbené priečinky a disky": "Ulubione foldery i woluminy",
        "Obľúbené sú exportované": "Ulubione zostały wyeksportowane",
        "Odoberie položku z obľúbených": "Usuwa element z Ulubionych",
        "Odobrané z obľúbených: %@": "Usunięto z Ulubionych: %@",
        "Odobrať": "Usuń",
        "Odobrať z obľúbených": "Usuń z Ulubionych",
        "Odobrať z obľúbených (%@)": "Usuń z Ulubionych (%@)",
        "Odobrať „%@“ z obľúbených": "Usuń „%@” z Ulubionych",
        "Odosielam…": "Wysyłanie…",
        "Odoslané:": "Wysłano:",
        "Odoslať": "Wyślij",
        "Odoslať na server": "Wyślij na serwer",
        "Odoslať súbor do zariadenia": "Wyślij plik do urządzenia",
        "Odošle sa len otázka do %@.": "Zostanie wysłane tylko pytanie do %@.",
        "Odošle sa len text chyby do %@.": "Zostanie wysłany tylko tekst błędu do %@.",
        "Odošle sa otázka a %@ súb. (%@) do %@.": "Zostanie wysłane pytanie i %@ plik(i) (%@) do %@.",
        "Odošle sa: %@": "Zostanie wysłane: %@",
        "Odporúčame nainštalovať novší rsync": "Zalecamy zainstalowanie nowszego rsync",
        "Odpoveď AI": "Odpowiedź AI",
        "Odpoveď priamo tu (API kľúč)…": "Odpowiedź bezpośrednio tutaj (klucz API)…",
        "Odpoveď sa ukáže v novom okne.": "Odpowiedź pojawi się w nowym oknie.",
        "Odpoveď servera sa nedá prečítať.": "Nie można odczytać odpowiedzi serwera.",
        "Odpoveď tu – %@ (API)": "Odpowiedź tutaj – %@ (API)",
        "Odstrániť": "Usuń",
        "Odstrániť alebo nahradiť časť názvu": "Usuń lub zamień część nazwy",
        "Odstrániť zo zoznamu": "Usuń z listy",
        "Okno": "Okno",
        "Okno s panelmi": "Okno Commandera",
        "Okno so zoznamom prenosov": "Okno z listą transferów",
        "Ollama: nainštalujte ju, stiahnite model (napr. ollama pull gemma3) a kliknite Načítať zoznam. Obrázky čítajú len modely, ktoré vedia pozerať (vision).": "Ollama: zainstaluj ją, pobierz model (np. ollama pull gemma3) i kliknij Wczytaj listę. Obrazy czytają tylko modele z obsługą wizji (vision).",
        "Oranžová": "Pomarańczowy",
        "Otočiť doprava": "Obróć w prawo",
        "Otočiť doľava": "Obróć w lewo",
        "Otvoriť": "Otwórz",
        "Otvoriť %@": "Otwórz %@",
        "Otvoriť AI agenta v tomto priečinku": "Otwórz agenta AI w tym folderze",
        "Otvoriť Terminál v tomto priečinku": "Otwórz Terminal w tym folderze",
        "Otvoriť log": "Otwórz dziennik",
        "Otvoriť okno s panelmi…": "Otwórz okno Commandera…",
        "Otvoriť pomocou": "Otwórz za pomocą",
        "Otvoriť priečinok s logmi": "Otwórz folder dzienników",
        "Otvoriť stránku vydania": "Otwórz stronę wydania",
        "Otvoriť stránku vydaní": "Otwórz stronę wydań",
        "Otvoriť v appke Claude": "Otwórz w aplikacji Claude",
        "Otvoriť v druhom paneli rovnaký priečinok ako v aktívnom": "Otwórz folder aktywnego panelu w drugim panelu",
        "Otvoriť v…": "Otwórz w…",
        "Otvorte v paneli priečinok na disku alebo na serveri.": "Otwórz w panelu folder na dysku lub na serwerze.",
        "Otvorte v paneli priečinok na disku.": "Otwórz w panelu folder z dysku.",
        "Otvorí označený súbor v textovom editore. Súbor zo servera sa stiahne a po uložení nahrá späť.": "Otwiera zaznaczony plik w edytorze tekstu. Plik na serwerze jest pobierany i wysyłany z powrotem po każdym zapisie.",
        "Otvorí sa %@ s vašou otázkou aj obsahom súborov. Pred odoslaním ju ešte uvidíte a môžete upraviť.": "%@ otworzy się z Twoim pytaniem i zawartością plików. Zobaczysz je i możesz edytować przed wysłaniem.",
        "Otvorí sa %@ s vašou otázkou. Súbory budú v schránke – v okne AI ich vložte (⌘V) alebo ich tam pretiahnite z panela. Odošlete až vy.": "%@ otworzy się z Twoim pytaniem. Pliki będą w schowku – wklej je w oknie AI (⌘V) lub przeciągnij je tam z panelu. Wysyłasz samodzielnie.",
        "Otvorí sa %@. Súbory budú v schránke – vložte ich (⌘V) alebo ich tam pretiahnite z panela.": "%@ się otworzy. Pliki będą w schowku – wklej je (⌘V) lub przeciągnij je tam z panelu.",
        "Otvorí v prehliadači výsledok kontroly súboru podľa jeho súčtu. Súbor sa nikam neodosiela.": "Otwiera w przeglądarce wynik skanowania dla sumy kontrolnej pliku. Sam plik nie jest nigdzie wysyłany.",
        "Otázka aj obsah súborov budú v schránke – v okne AI ich vložte (⌘V).": "Pytanie i zawartość plików będą w schowku – wklej je w oknie AI (⌘V).",
        "Otázka bude v schránke – vložte ju (⌘V) a súbory tam pretiahnite z panela.": "Pytanie będzie w schowku – wklej je (⌘V) i przeciągnij tam pliki z panelu.",
        "Otázka je na odkaz pridlhá.": "Pytanie jest za długie na link.",
        "Overenie je vypnuté – zdrojové súbory sa mažú hneď po prenesení.": "Weryfikacja jest wyłączona – pliki źródłowe są usuwane, gdy tylko zostaną przesłane.",
        "Overiť": "Weryfikuj",
        "Overiť kontrolné súčty…": "Weryfikuj sumy kontrolne…",
        "Overiť obsah": "Weryfikuj zawartość",
        "Overiť podľa súboru…": "Weryfikuj z pliku…",
        "Overovanie": "Weryfikowanie",
        "Označené položky (%@) z %@": "Zaznaczone elementy (%@) z %@",
        "Označené položky už v cieľovom priečinku sú. V druhom paneli otvorte iný priečinok.": "Zaznaczone elementy są już w folderze docelowym. Otwórz inny folder w drugim panelu.",
        "Označených je viac položiek": "Zaznaczono więcej niż jeden element",
        "Označiť všetko": "Zaznacz wszystko",
        "Označiť všetky okrem najstaršieho": "Zaznacz wszystkie poza najstarszym",
        "Označte dva súbory v jednom paneli, alebo súbor v každom paneli (prípadne rovnomenný súbor v druhom paneli).": "Zaznacz dwa pliki w jednym panelu lub po jednym pliku w każdym panelu (albo plik o tej samej nazwie w drugim panelu).",
        "Označte položky v aktívnom paneli – prenesú sa do priečinka v druhom paneli.": "Zaznacz elementy w aktywnym panelu – zostaną przesłane do folderu w drugim panelu.",
        "Označte súbory alebo priečinky, ktorým chcete zmeniť dátum či atribúty.": "Zaznacz pliki lub foldery, którym chcesz zmienić datę lub atrybuty.",
        "Označte súbory – priečinky na serveri sa neprechádzajú.": "Zaznacz pliki – foldery na serwerze nie są skanowane.",
        "Označte súbory, ktorým chcete spočítať kontrolný súčet, alebo súbor so súčtami (napr. SHA256SUMS).": "Zaznacz pliki do obliczenia sumy kontrolnej lub plik sum kontrolnych (np. SHA256SUMS).",
        "Označte súbory, s ktorými má AI pracovať. Priečinky sa do AI vložiť nedajú – na prácu s celým priečinkom je AI agent (Nástroje → Otvoriť AI agenta v tomto priečinku).": "Zaznacz pliki, z którymi ma pracować AI. Folderów nie można przekazać do AI – dla całego folderu użyj agenta AI (Narzędzia → Otwórz agenta AI w tym folderze).",
        "Označte v aktívnom paneli položky, ktoré chcete premenovať.": "Zaznacz w aktywnym panelu elementy, którym chcesz zmienić nazwy.",
        "Označte v aktívnom paneli položky, ktoré chcete zmazať.": "Zaznacz w aktywnym panelu elementy, które chcesz usunąć.",
        "Označte v aktívnom paneli súbor, ktorý chcete upraviť.": "Zaznacz w aktywnym panelu plik, który chcesz edytować.",
        "Označte v aktívnom paneli súbory alebo priečinky, ktoré chcete %@.": "Zaznacz w aktywnym panelu pliki lub foldery, które chcesz %@.",
        "Označte v archíve súbory alebo priečinky, ktoré chcete skopírovať.": "Zaznacz w archiwum pliki lub foldery, które chcesz skopiować.",
        "Očakávaný súčet – vložte ho napr. zo stránky na stiahnutie": "Oczekiwana suma kontrolna – wklej ją np. ze strony pobierania",
        "Očíslovať podľa poradia": "Numer porządkowy",
        "PDF je väčšie ako 20 MB": "PDF większy niż 20 MB",
        "PDF sa nepodarilo zapísať do „%@“.": "Nie można zapisać pliku PDF w „%@”.",
        "PDF tento server nečíta": "ten serwer nie czyta PDF",
        "Panel": "Panel",
        "Papier": "Papier",
        "Plocha": "Pulpit",
        "Po prenose overiť": "Weryfikuj po transferze",
        "Po prenose spustí druhý prechod s kontrolnými súčtami. Pri presune sa zdroj zmaže až po úspešnom overení.": "Po transferze wykonuje drugie przejście z sumami kontrolnymi. Przy przenoszeniu źródło jest usuwane dopiero po udanej weryfikacji.",
        "Podčiarkovníky a bodky na medzery": "Podkreślenia i kropki na spacje",
        "Podľa EXIF (dátum fotenia)": "Według EXIF (data wykonania)",
        "Podľa abecedy": "Alfabetycznie",
        "Podľa systému": "Domyślne systemowe",
        "Pokračovať": "Wznów",
        "Pokyny používateľa: %@": "Instrukcje użytkownika: %@",
        "Položiek: %@, z toho s heslom k serveru: %@.\n%@": "Elementy: %@, w tym z hasłem do serwera: %@.\n%@",
        "Položka sa v archíve nenašla. Obnovte panel (⌘R).": "Nie znaleziono elementu w archiwum. Odśwież panel (⌘R).",
        "Položku sa nepodarilo rozbaliť.": "Nie można wyodrębnić elementu.",
        "Položky musia byť z jedného archívu.": "Elementy muszą pochodzić z jednego archiwum.",
        "Položky sú z viacerých miest": "Elementy pochodzą z kilku miejsc",
        "Položky už v cieľovom priečinku sú.": "Elementy są już w folderze docelowym.",
        "Pomocné nástroje": "Narzędzia pomocnicze",
        "Pomocné nástroje…": "Narzędzia pomocnicze…",
        "Pomocník": "Pomoc",
        "Popíš, čo je na obrázku.": "Opisz, co jest na obrazie.",
        "Porovnanie priečinkov": "Porównanie folderów",
        "Porovnanie zlyhalo: %@": "Porównanie nie powiodło się: %@",
        "Porovnať aj obsah súborov (kontrolné súčty, pomalšie)": "Porównuj także zawartość plików (sumy kontrolne, wolniej)",
        "Porovnať priečinky…": "Porównaj foldery…",
        "Porovnať s druhým panelom": "Porównaj z drugim panelem",
        "Porovnať s:": "Porównaj z:",
        "Porovnať sa dajú súbory na tomto počítači": "Można porównywać tylko pliki na tym komputerze",
        "Porovnať súbory": "Porównaj pliki",
        "Porovnať súbory…": "Porównaj pliki…",
        "Porovnať tieto dva súbory": "Porównaj te dwa pliki",
        "Porovnať znova": "Porównaj ponownie",
        "Porovnať…": "Porównaj…",
        "Porovná priečinky v oboch paneloch a ukáže rozdiely. Pri každom súbore sa dá zvoliť, či a ktorým smerom sa prenesie (⌘D).": "Porównuje foldery w obu panelach i pokazuje różnice. Dla każdego pliku wybierasz, czy i w którym kierunku zostanie przesłany (⌘D).",
        "Porovnávam obsah: %@ z %@": "Porównywanie zawartości: %@ z %@",
        "Porovnávam…": "Porównywanie…",
        "Porovnávať kontrolným súčtom (--checksum)": "Porównuj według sumy kontrolnej (--checksum)",
        "Porovnávať sa dá lokálny priečinok a priečinok na serveri cez SSH.": "Można porównać folder lokalny z folderem na serwerze przez SSH.",
        "Port a kľúčový súbor patria k serveru a používateľovi – platia pre všetky obľúbené položky na ňom. Na serveri sa nič nemení.": "Port i plik klucza należą do serwera i użytkownika – dotyczą każdego ulubionego elementu na nim. Na serwerze nic się nie zmienia.",
        "Port je číslo od 1 do 65535.": "Port to liczba od 1 do 65535.",
        "Port je číslo od 1 do 65535. Prázdne pole znamená 22.": "Port to liczba od 1 do 65535. Puste pole oznacza 22.",
        "Port:": "Port:",
        "Posunúť nižšie": "Przesuń w dół",
        "Posunúť vyššie": "Przesuń w górę",
        "Použiť": "Zastosuj",
        "Použiť aj tak": "Użyj mimo to",
        "Použiť pre všetky ostatné (%@)": "Zastosuj do wszystkich pozostałych (%@)",
        "Používateľ:": "Użytkownik:",
        "Pozadie:": "Tło:",
        "Pozastavené": "Wstrzymano",
        "Pozastaviť": "Wstrzymaj",
        "Pozastaviť alebo pokračovať v prenose": "Wstrzymaj lub wznów transfer",
        "Pozastaví alebo znova spustí bežiaci prenos (⌘P)": "Wstrzymuje lub wznawia trwający transfer (⌘P)",
        "Počítadlo od:": "Licznik od:",
        "Počítam %@ z %@…": "Obliczanie %@ z %@…",
        "Počítam na serveri…": "Obliczanie na serwerze…",
        "Počítam veľkosti…": "Obliczam rozmiary…",
        "Počítam…": "Obliczanie…",
        "Počítač (/)": "Komputer (/)",
        "Pracujem…": "Pracuję…",
        "Prechádzam súbory: %@": "Skanowanie plików: %@",
        "Pred kopírovaním a presunom appka zistí, ktoré súbory v cieli už sú a líšia sa, a spýta sa, čo s nimi. Pri veľkých priečinkoch na serveri to chvíľu trvá.": "Przed kopiowaniem i przenoszeniem aplikacja sprawdza, które pliki już istnieją w celu i się różnią, i pyta, co z nimi zrobić. Przy dużych folderach na serwerze zajmuje to chwilę.",
        "Pred použitím uloženého hesla žiadať Touch ID alebo heslo k Macu": "Wymagaj Touch ID lub hasła do Maca przed użyciem zapisanego hasła",
        "Pred prepísaním súborov v cieli sa opýtať": "Pytaj przed nadpisaniem plików w celu",
        "Predošlá karta": "Poprzednia karta",
        "Predošlý priečinok": "Poprzedni folder",
        "Predvolená služba:": "Domyślna usługa:",
        "Prejsť na súbor": "Przejdź do pliku",
        "Prelož do slovenčiny.": "Przetłumacz na polski.",
        "Premenovanie sa nedokončilo": "Zmiana nazw nie została ukończona",
        "Premenovanie zlyhalo": "Zmiana nazwy nie powiodła się",
        "Premenovať": "Zmień nazwę",
        "Premenovať  F2": "Zmień nazwę  F2",
        "Premenovať úlohu": "Zmień nazwę zadania",
        "Premenovať „%@“": "Zmień nazwę „%@”",
        "Premenovať…": "Zmień nazwę…",
        "Premenuje označenú položku v aktívnom paneli (F2 alebo ⇧F6)": "Zmienia nazwę zaznaczonego elementu w aktywnym panelu (F2 lub ⇧F6)",
        "Premenúvam…": "Zmienianie nazw…",
        "Prenos": "Transfer",
        "Prenos bol zrušený.": "Transfer został anulowany.",
        "Prenos cez SSH sa nepodarilo spustiť: %@": "Nie można rozpocząć transferu przez SSH: %@",
        "Prenos cez SSH skončil s kódom %@%@": "Transfer przez SSH zakończył się kodem %@%@",
        "Prenos zlyhal": "Transfer nie powiódł się",
        "Prenos zrušený – nič sa nezmenilo.": "Transfer anulowany – nic nie zostało zmienione.",
        "Prenosy": "Transfery",
        "Prenosy spúšťať po jednom (fronta)": "Wykonuj transfery pojedynczo (kolejka)",
        "Prenosy…": "Transfery…",
        "Prepísať": "Nadpisz",
        "Prepísať ho súborom zo zariadenia?": "Zastąpić go plikiem z urządzenia?",
        "Preskočené (%@): ": "Pominięto (%@): ",
        "Preskočené (neplatná adresa alebo cesta): %@": "Pominięto (nieprawidłowy adres lub ścieżka): %@",
        "Preskočené súbory sa nedajú z prenosu vynechať – prenos sa nespustil.": "Pominiętych plików nie da się wyłączyć z transferu – transfer nie został uruchomiony.",
        "Preskočiť": "Pomiń",
        "Preskočiť túto verziu": "Pomiń tę wersję",
        "Presunuté do Koša: %@": "Przeniesiono do kosza: %@",
        "Presunúť": "Przenieś",
        "Presunúť %@?": "Przenieść %@?",
        "Presunúť cez SSH": "Przenieś przez SSH",
        "Presunúť do Koša": "Przenieś do kosza",
        "Presunúť do koša": "Przenieś do kosza",
        "Presunúť do koša…": "Przenieś do kosza…",
        "Presunúť označené do koša…": "Przenieś zaznaczone do kosza…",
        "Presunúť sem": "Przenieś tutaj",
        "Presunúť „%@“ do koša?": "Przenieść „%@” do kosza?",
        "Pri formáte %@ sa kvalita nenastavuje (ukladá sa bez strát).": "%@ nie ma ustawienia jakości (jest zapisywany bezstratnie).",
        "Pri štarte, najviac raz za deň, sa appka spýta GitHubu na číslo posledného vydania. Neposiela pri tom nič o vás ani o vašich súboroch (GitHub vidí len vašu IP adresu, ako pri návšteve stránky) a nič sama nesťahuje. Je to jej jediné spojenie mimo vašich serverov.": "Przy uruchomieniu, najwyżej raz dziennie, aplikacja pyta GitHub o numer najnowszego wydania. Nie wysyła nic o Tobie ani Twoich plikach (GitHub widzi tylko Twój adres IP, jak przy każdej wizycie na stronie) i sama niczego nie pobiera. To jedyne połączenie aplikacji z czymkolwiek poza Twoimi serwerami.",
        "Pribaliť aj heslá k serverom uložené v Kľúčenke (%@)": "Dołącz hasła do serwerów zapisane w pęku kluczy (%@)",
        "Pridané do obľúbených (%@): ": "Dodano do Ulubionych (%@): ",
        "Pridané do obľúbených: %@": "Dodano do Ulubionych: %@",
        "Pridané: %@": "Dodano: %@",
        "Pridať do obľúbených": "Dodaj do Ulubionych",
        "Pridať do obľúbených (%@)": "Dodaj do Ulubionych (%@)",
        "Pridať do obľúbených (len SSH)": "Dodaj do Ulubionych (tylko SSH)",
        "Pridať text pred názov": "Dodaj tekst przed nazwą",
        "Pridať text za názov": "Dodaj tekst po nazwie",
        "Pridať „%@“ do obľúbených": "Dodaj „%@” do Ulubionych",
        "Pridá obľúbené zo súboru, ktorý vznikol cez Exportovať… (vypýta si heslo)": "Dodaje ulubione z pliku utworzonego przez Eksportuj… (pyta o jego hasło)",
        "Priebeh v Termináli": "Postęp w Terminalu",
        "Priečinky": "Foldery",
        "Priečinky sa zhodujú – nie je čo prenášať.": "Foldery są zgodne – nie ma nic do przesłania.",
        "Priečinky:": "Foldery:",
        "Priečinok a súbor s rovnakým názvom: %@": "Folder i plik o tej samej nazwie: %@",
        "Priečinok je prázdny alebo sa nedá prečítať.": "Folder jest pusty lub nie można go odczytać.",
        "Priečinok na serveri %@ sa nedá načítať": "Nie można wczytać folderu na serwerze %@",
        "Priečinok nie je prázdny, ostáva v zdroji: %@\n": "Folder nie jest pusty, pozostawiono w źródle: %@\n",
        "Priečinok sa nedá načítať: %@": "Nie można odczytać folderu: %@",
        "Priečinok sa nenašiel": "Nie znaleziono folderu",
        "Priečinok sa nepodarilo vytvoriť": "Nie można utworzyć folderu",
        "Priečinok „%@“ sa stane presnou kópiou priečinka „%@“. Všetko, čo je v cieli navyše, sa ZMAŽE. Nedá sa to vrátiť.": "„%@” stanie się dokładną kopią „%@”. Wszystko, co jest dodatkowo w celu, zostanie USUNIĘTE. Tego nie można cofnąć.",
        "Priečinok:": "Folder:",
        "Pripojiť": "Połącz",
        "Pripojiť sa k serveru": "Połącz z serwerem",
        "Pripojiť sa k serveru alebo sieťovému priečinku": "Połącz z serwerem lub folderem sieciowym",
        "Pripojiť sa k serveru…": "Połącz z serwerem…",
        "Pripájam sa a načítavam…": "Łączenie i wczytywanie…",
        "Pripájam sa k %@…": "Łączenie z %@…",
        "Priveľa súborov naraz": "Za dużo plików naraz",
        "Program bsdtar nie je nainštalovaný.": "Program bsdtar nie jest zainstalowany.",
        "Prvých %@ výsledkov – spresnite hľadanie.": "Pierwsze wyniki (%@) – zawęź wyszukiwanie.",
        "Príkaz, ktorý by sa spustil pri kopírovaní": "Polecenie, które zostałoby uruchomione przy kopiowaniu",
        "Príklady, ktoré si napíšete sami, sa pridajú do tejto ponuky. Zmeny sa prejavia pri ďalšom otvorení tohto okna.": "Przykłady, które napiszesz sam, są dodawane do tego menu. Zmiany pojawią się przy następnym otwarciu tego okna.",
        "Príklady:": "Przykłady:",
        "Písmená:": "Litery:",
        "Pôvodná ikona": "Domyślna ikona",
        "Pôvodná veľkosť": "Oryginalny rozmiar",
        "Pôvodný názov": "Oryginalna nazwa",
        "Pýtam sa %@…": "Pytam %@…",
        "Raz denne skontrolovať, či vyšla nová verzia": "Sprawdzaj raz dziennie, czy jest nowa wersja",
        "Regulárny výraz": "Wyrażenie regularne",
        "Regulárny výraz nie je platný.": "Wyrażenie regularne jest nieprawidłowe.",
        "Režim:": "Tryb:",
        "Riadky navyše: %@, chýbajúce: %@": "Dodane wiersze: %@, usunięte: %@",
        "Rovnaký obsah v priečinku %@ a jeho podpriečinkoch": "Identyczna zawartość w %@ i jego podfolderach",
        "Rozbaleným súborom sa nepodarilo nastaviť značku karantény.": "Nie można ustawić znacznika kwarantanny na wyodrębnionych plikach.",
        "Rozbaľujem z archívu…": "Wyodrębnianie z archiwum…",
        "Rozdielov: %@ · označené doprava: %@, doľava: %@": "Różnice: %@ · zaznaczone w prawo: %@, w lewo: %@",
        "Rozpoznať text": "Rozpoznaj tekst",
        "Rozpoznať text (%@)": "Rozpoznaj tekst (%@)",
        "Rozšírené atribúty (xattr)": "Atrybuty rozszerzone (xattr)",
        "Rsync Commander %@ je aktuálny.": "Rsync Commander %@ jest aktualny.",
        "Rsync Commander vie poslať súbory do AI, ktorú už používate – Claude, ChatGPT alebo Gemini. Netreba žiadny kľúč ani nastavovanie: appka otvorí okno služby v prehliadači (alebo v appke Claude) s vašou otázkou a súbory dá do schránky, odkiaľ ich vložíte (⌘V) alebo ich pretiahnete z panela. Sama nič neodosiela – o odoslaní rozhodnete vy v okne AI.": "Rsync Commander może przekazać pliki do AI, którego już używasz – Claude, ChatGPT lub Gemini. Bez klucza i bez konfiguracji: aplikacja otwiera usługę w przeglądarce (lub w aplikacji Claude) z Twoim pytaniem i umieszcza pliki w schowku, więc wklejasz je (⌘V) lub przeciągasz z panelu. Sama niczego nie wysyła – decydujesz w oknie AI.",
        "Rsync Commander – inštalácia rsyncu": "Rsync Commander – instalowanie rsync",
        "Rsync Commander – obľúbené": "Rsync Commander – ulubione",
        "Rýchla akcia sa nepodarila": "Szybka czynność nie powiodła się",
        "Rýchle akcie": "Szybkie czynności",
        "S heslami k serverom vnútri musí mať heslo aspoň %@ znakov.": "Gdy plik zawiera hasła do serwerów, hasło musi mieć co najmniej %@ znaków.",
        "S týmto heslom sa súbor nedá otvoriť. Skúste to znova.": "Nie można otworzyć pliku tym hasłem. Spróbuj ponownie.",
        "S vlastným API kľúčom odpovedá AI priamo v appke: zhrnie či preloží označené súbory, popíše obrázky a navrhne názvy súborov podľa obsahu (Hromadné premenovanie → Navrhnúť názvy cez AI). Platíte službe podľa spotreby; kľúč je uložený v Kľúčenke. Pred každým odoslaním appka ukáže, ktoré súbory a kam pôjdu.": "Z własnym kluczem API AI odpowiada bezpośrednio w aplikacji: streszcza lub tłumaczy zaznaczone pliki, opisuje obrazy i proponuje nazwy plików według zawartości (Zbiorcza zmiana nazw → Zaproponuj nazwy przez AI). Płacisz usłudze według zużycia; klucz jest zapisany w Pęku kluczy. Przed każdym wysłaniem aplikacja pokazuje, które pliki i dokąd trafią.",
        "SMB (Windows, NAS)": "SMB (Windows, NAS)",
        "SSH / SFTP: prehliadanie a prenos cez rsync. Použite tie isté údaje ako pre SFTP; server musí mať nainštalovaný rsync. SMB, AFP a NFS pripojí Finder ako disk a nájdete ho potom v ponuke Disky.": "SSH / SFTP: przeglądanie i transfer przez rsync. Użyj tych samych danych logowania co dla SFTP; serwer musi mieć zainstalowany rsync. SMB, AFP i NFS montuje Finder jako wolumin, który potem znajdziesz w sekcji Woluminy.",
        "Schránka alebo ťahaný obsah neobsahuje platné cesty k súborom.": "Schowek ani przeciągnięta zawartość nie zawierają prawidłowych ścieżek plików.",
        "Server %@ sa pýta": "Serwer %@ pyta",
        "Server je pripojený priamo cez rsync, bez ssh, takže na ňom nejde spustiť príkaz.": "Serwer jest połączony bezpośrednio przez rsync, bez ssh, więc nie da się na nim uruchomić polecenia.",
        "Server neodpovedá – vypršal čas na spojenie. Skontrolujte, či je zapnutý a dostupný v tejto sieti (alebo cez VPN) a či sedí adresa a port.": "Serwer nie odpowiada – upłynął limit czasu połączenia. Sprawdź, czy jest włączony i osiągalny z tej sieci (lub przez VPN) oraz czy adres i port są prawidłowe.",
        "Server nie je v sieti dosiahnuteľný – skontrolujte pripojenie k sieti alebo VPN.": "Serwer jest nieosiągalny – sprawdź połączenie sieciowe lub VPN.",
        "Server odmietol prihlásenie – skontrolujte meno, heslo alebo kľúč.": "Serwer odrzucił logowanie – sprawdź nazwę użytkownika, hasło lub klucz.",
        "Server odmietol spojenie – na tomto porte nebeží SSH alebo ho blokuje firewall.": "Serwer odrzucił połączenie – SSH nie działa na tym porcie lub blokuje go zapora.",
        "Server spojenie nečakane ukončil.": "Serwer nieoczekiwanie zamknął połączenie.",
        "Servery": "Serwery",
        "Sivá": "Szary",
        "Skontrolovať aktualizácie…": "Sprawdź dostępność aktualizacji…",
        "Skontrolovať znova": "Sprawdź ponownie",
        "Skontroluj gramatiku a chyby a navrhni opravy.": "Sprawdź gramatykę i błędy i zaproponuj poprawki.",
        "Skopírované, ale zdroj sa nepodarilo zmazať: %@": "Skopiowano, ale nie można usunąć źródła: %@",
        "Skopíruje položky do cieľa a potom ich zmaže zo zdroja. Ak je zapnuté overenie, zdroj sa zmaže až po úspešnom overení.": "Kopiuje elementy do celu, a następnie usuwa je ze źródła. Przy włączonej weryfikacji źródło jest usuwane dopiero po udanej weryfikacji.",
        "Skopíruje vybrané položky do cieľa. V cieli sa nič nemaže, existujúce zhodné súbory sa preskočia.": "Kopiuje zaznaczone elementy do celu. Nic nie jest tam usuwane; identyczne istniejące pliki są pomijane.",
        "Skryté súbory": "Ukryte pliki",
        "Skrytý:": "Ukryty:",
        "Skupín: %@, navyše zaberajú %@": "Grupy: %@, marnowane miejsce: %@",
        "Skúsiť znova": "Spróbuj ponownie",
        "Skúška nanečisto": "Próbny przebieg",
        "Služba nevrátila žiadne modely.": "Usługa nie zwróciła żadnych modeli.",
        "Služba odmietla pre limit alebo minutý kredit (429). Skúste neskôr alebo skontrolujte účet.": "Usługa odmówiła z powodu limitu lub wyczerpanego kredytu (429). Spróbuj później lub sprawdź konto.",
        "Služba:": "Usługa:",
        "Smer": "Kierunek",
        "Smer:": "Kierunek:",
        "Spolu %@ · položiek: %@": "Razem %@ · elementów: %@",
        "Spočítať veľkosť priečinka": "Oblicz rozmiar folderu",
        "Spočítať veľkosť priečinkov": "Oblicz rozmiary folderów",
        "Spravovať úlohy…": "Zarządzaj zadaniami…",
        "Spustiteľný:": "Wykonywalny:",
        "Spustiť": "Uruchom",
        "Spustiť hneď": "Uruchom teraz",
        "Spustiť úlohu „%@“?": "Uruchomić zadanie „%@”?",
        "Späť": "Cofnij",
        "Spýtať sa AI": "Zapytaj AI",
        "Spýtať sa AI…": "Zapytaj AI…",
        "Stav": "Stan",
        "Stiahnuté": "Pobrane",
        "Stiahnuť": "Pobierz",
        "Stiahnuť Ollama": "Pobierz Ollama",
        "Stiahnuť súbor zo zariadenia": "Pobierz plik z urządzenia",
        "Svetlý": "Jasny",
        "Symbolický odkaz z archívu sa neotvára – skopírujte ho von": "Dowiązanie symboliczne z archiwum nie jest otwierane – zamiast tego skopiuj je na zewnątrz",
        "Synchronizovať označené": "Synchronizuj zaznaczone",
        "Synchronizovať označené (%@)": "Synchronizuj zaznaczone (%@)",
        "Súbor": "Plik",
        "Súbor je pre TFTP priveľký.": "Plik jest za duży dla TFTP.",
        "Súbor sa nedá použiť": "Nie można użyć pliku",
        "Súbor sa nedá prečítať": "Nie można odczytać pliku",
        "Súbor sa nedá prečítať.": "Nie można odczytać pliku.",
        "Súbor sa nedá zapísať.": "Nie można zapisać pliku.",
        "Súbor sa nepodarilo stiahnuť": "Nie można pobrać pliku",
        "Súbor sa nepodarilo uložiť do „%@“.": "Nie można zapisać pliku w „%@”.",
        "Súbor so súčtami musí byť v priečinku panela.": "Plik sum kontrolnych musi znajdować się w folderze panelu.",
        "Súbor v cieli už je": "Plik już istnieje w celu",
        "Súbor „%@“ je na porovnanie priveľký (viac ako 50 MB).": "„%@” jest za duży do porównania (ponad 50 MB).",
        "Súbor „%@“ sa nedá prečítať.": "Nie można odczytać „%@”.",
        "Súbory sa dajú preniesť aj cez SSH (zbalia sa programom tar a na druhej strane rozbalia). Oproti rsyncu sa prenesie všetko, nielen zmeny, súbory s rovnakým menom v cieli sa prepíšu a prenos sa neoveruje kontrolnými súčtami.": "Pliki można przesłać także przez SSH (spakowane za pomocą tar i rozpakowane po drugiej stronie). W przeciwieństwie do rsync przesyłane jest wszystko, nie tylko zmiany, pliki o tej samej nazwie w celu są nadpisywane, a transfer nie jest weryfikowany sumami kontrolnymi.",
        "Súbory sa líšia: %@": "Pliki się różnią: %@",
        "Súbory sa posielajú len vtedy, keď kliknete na Odoslať, a len na adresu zvolenej služby. Vlastný server (napr. Ollama na tomto počítači) nechá súbory doma. Citlivé a firemné súbory posielajte len tam, kde to smiete.": "Pliki są wysyłane tylko po kliknięciu Wyślij i tylko na adres wybranej usługi. Własny serwer (np. Ollama na tym komputerze) zostawia pliki u Ciebie. Poufne i firmowe pliki wysyłaj tylko tam, gdzie wolno.",
        "Súbory zo servera alebo z archívu najprv skopírujte na disk.": "Najpierw skopiuj pliki z serwera lub archiwum na swój dysk.",
        "Súbory:": "Pliki:",
        "Súčet je v schránke.": "Suma kontrolna jest w schowku.",
        "Súčty sú v schránke (%@).": "Sumy kontrolne są w schowku (%@).",
        "Súčty sú zo súboru „%@“": "Sumy kontrolne pochodzą z „%@”",
        "Sťahujem %@ zo servera…": "Pobieranie %@ z serwera…",
        "Sťahujem…": "Pobieranie…",
        "TFTP pracuje s priečinkom na tomto počítači": "TFTP działa z folderem na tym komputerze",
        "TFTP – zariadenie v sieti": "TFTP – urządzenie sieciowe",
        "TFTP – zariadenie v sieti…": "TFTP – urządzenie sieciowe…",
        "Tab prepína panely · Enter otvorí · medzerník náhľad · ⌫ o úroveň vyššie · F4 upraviť · F5 kopírovať · F6 presunúť · F2 premenovať · F7 nový priečinok · F8 zmazať": "Tab przełącza panele · Enter otwiera · Spacja podgląd · ⌫ poziom wyżej · F4 edytuj · F5 kopiuj · F6 przenieś · F2 zmień nazwę · F7 nowy folder · F8 usuń",
        "Taká položka už v obľúbených je": "Ten element jest już w Ulubionych",
        "Tento typ archívu appka nevie čítať.": "Aplikacja nie potrafi odczytać tego typu archiwum.",
        "Teraz": "Teraz",
        "Terminál (macOS)": "Terminal (macOS)",
        "Terminál sa dá otvoriť v lokálnom priečinku alebo na serveri cez SSH.": "Terminal można otworzyć w folderze lokalnym lub na serwerze przez SSH.",
        "Terminál sa nepodarilo otvoriť": "Nie można otworzyć Terminala",
        "Terminál:": "Terminal:",
        "Text [N]": "Tekst [N]",
        "Text v kurzore:": "Tekst kursora:",
        "Tieto položky sa preniesť nedajú": "Tych elementów nie można przesłać",
        "Tieto položky v cieli chýbajú alebo sa líšia (> súbor by sa preniesol, *deleting je v cieli navyše):\n\n%@": "Tych elementów brakuje w celu lub się różnią (> plik zostałby przesłany, *deleting jest nadmiarowy w celu):\n\n%@",
        "Tlačidlo Nainštalovať otvorí Terminál a spustí „brew install rsync“.": "Przycisk Zainstaluj otwiera Terminal i uruchamia „brew install rsync”.",
        "Tlačidlo Nainštalovať otvorí Terminál, ktorý najprv nainštaluje Homebrew (správca balíkov z brew.sh, vypýta si heslo k Macu) a potom rsync.": "Przycisk Zainstaluj otwiera Terminal, który najpierw instaluje Homebrew (menedżer pakietów z brew.sh; poprosi o hasło do Maca), a potem rsync.",
        "Tmavý": "Ciemny",
        "Toto nie je export obľúbených": "To nie jest eksport ulubionych",
        "Toto umiestnenie sa porovnať nedá": "Tej lokalizacji nie można porównać",
        "Treba vlastný API kľúč: Nastavenia → AI s kľúčom.": "Potrzebny własny klucz API: Ustawienia → AI z kluczem.",
        "Trvalo to viac ako 5 minút.": "Trwało to ponad 5 minut.",
        "Tu sa Terminál otvoriť nedá": "Tutaj nie można otworzyć Terminala",
        "Tu sa priečinok vytvoriť nedá": "Tutaj nie można utworzyć folderu",
        "Typ:": "Typ:",
        "Téma okna:": "Motyw okna:",
        "Ukončením sa prebiehajúce prenosy zrušia. Neskôr sa dajú spustiť znova a rsync naviaže tam, kde skončil.": "Zakończenie anuluje trwające transfery. Możesz je później uruchomić ponownie, a rsync będzie kontynuować tam, gdzie skończył.",
        "Ukončiť Rsync Commander": "Zakończ Rsync Commander",
        "Ukončiť a zrušiť prenosy": "Zakończ i anuluj transfery",
        "Ukázať cieľ vo Finderi": "Pokaż cel w Finderze",
        "Ukázať v paneli": "Pokaż w panelu",
        "Ukázať vo Finderi": "Pokaż w Finderze",
        "Uložené do „%@“.": "Zapisano w „%@”.",
        "Uložené heslo server neprijal.": "Serwer nie zaakceptował zapisanego hasła.",
        "Uložené úlohy": "Zapisane zadania",
        "Uložiť": "Zapisz",
        "Uložiť ako úlohu": "Zapisz jako zadanie",
        "Uložiť ako úlohu…": "Zapisz jako zadanie…",
        "Uložiť do Kľúčenky": "Zapisz w pęku kluczy",
        "Uložiť do Kľúčenky aj heslá k serverom zo súboru (%@)": "Zapisz także hasła do serwerów z pliku w pęku kluczy (%@)",
        "Uložiť…": "Zapisz…",
        "Uloží obľúbené priečinky a servery do súboru zašifrovaného heslom": "Zapisuje ulubione foldery i serwery do pliku zaszyfrowanego hasłem",
        "Uloží sa do: %@": "Zostanie zapisane w: %@",
        "Uloží súčty do súboru, ktorý prečíta aj sha256sum -c": "Zapisuje sumy kontrolne do pliku, który potrafi odczytać sha256sum -c",
        "Upratovanie": "Porządkowanie",
        "Upraviť  F4": "Edytuj  F4",
        "Upraviť obľúbené": "Edytuj ulubione",
        "Upraviť obľúbené…": "Edytuj ulubione…",
        "Upraviť obľúbenú položku": "Edytuj ulubiony",
        "Upraviť v editore": "Edytuj w edytorze",
        "Upraviť…": "Edytuj…",
        "Urobí z cieľa presnú kópiu zdroja – v cieli ZMAŽE všetko, čo v zdroji nie je (--delete).": "Czyni cel dokładną kopią źródła – USUWA w celu wszystko, czego nie ma w źródle (--delete).",
        "Uvoľní sa približne %@, keď kôš vyprázdnite. Z koša ich ešte môžete vrátiť.": "Zwolni się około %@ po opróżnieniu kosza. Z kosza można je jeszcze przywrócić.",
        "Už prenesené súbory ostanú na mieste. Keď ten istý prenos spustíte znova, rsync preskočí hotové súbory a naviaže tam, kde skončil.": "Już przesłane pliki pozostają na miejscu. Gdy ponownie uruchomisz ten sam transfer, rsync pominie ukończone pliki i będzie kontynuować tam, gdzie skończył.",
        "Už ste mali: %@": "Już istniejące: %@",
        "Už v obľúbených, nastavenia aktualizované (%@): ": "Już w Ulubionych, zaktualizowano ustawienia (%@): ",
        "Užitočné pri prenose cez sieť.": "Przydatne przy transferze przez sieć.",
        "V cieli už všetko je": "Wszystko jest już w celu",
        "V cieli už všetko je – nebolo čo kopírovať.": "Wszystko jest już w celu – nie było nic do skopiowania.",
        "V cieli:   %@": "Cel:   %@",
        "V druhom paneli otvorte cieľový priečinok.": "Otwórz folder docelowy w drugim panelu.",
        "V druhom paneli otvorte priečinok, s ktorým chcete porovnávať.": "Otwórz w drugim panelu folder, z którym chcesz porównać.",
        "V každej skupine ostane neoznačený najstarší súbor (zvyčajne originál).": "W każdej grupie najstarszy plik (zwykle oryginał) pozostaje niezaznaczony.",
        "V niektorej skupine sú označené všetky súbory": "W którejś grupie zaznaczono wszystkie pliki",
        "V priečinku %@": "W folderze %@",
        "V priečinku %@ a jeho podpriečinkoch": "W %@ i jego podfolderach",
        "V priečinku je podpriečinok s menom „%@“ – zvoľte iný názov.": "W folderze jest podfolder o nazwie „%@” – wybierz inną nazwę.",
        "V priečinku: %@": "W folderze: %@",
        "V schránke nie sú žiadne súbory": "W schowku nie ma plików",
        "V schránke: %@ – ⌘V vloží kópiu, ⌥⌘V presunie": "W schowku: %@ – ⌘V wkleja kopię, ⌥⌘V przenosi",
        "V sieti sa nič nenašlo (SSH, SMB)": "Nic nie znaleziono w sieci (SSH, SMB)",
        "V sieti…": "W pobliżu…",
        "V súbore „%@“ sa nenašli žiadne súčty.": "W „%@” nie znaleziono sum kontrolnych.",
        "V súboroch sa nenašiel žiadny text: %@": "W plikach nie znaleziono tekstu: %@",
        "V tomto priečinku už existuje položka „%@“.": "Element o nazwie „%@” już istnieje w tym folderze.",
        "V zozname ostane len Domov, Plocha, Dokumenty a Stiahnuté. Všetky ostatné priečinky aj servery sa z obľúbených odoberú.": "Pozostaną tylko Folder domowy, Biurko, Dokumenty i Pobrane. Wszystkie inne foldery i serwery zostaną usunięte z Ulubionych.",
        "V ňom sa otvorí AI agent aj „Otvoriť Terminál v tomto priečinku“.": "Otwiera się w nim agent AI oraz „Otwórz Terminal w tym folderze”.",
        "VEĽKÉ PÍSMENÁ": "WIELKIE LITERY",
        "Veľkosti sa v archíve nepočítajú": "Rozmiary nie są liczone w archiwum",
        "Veľkosť": "Rozmiar",
        "Veľkosť a dátum:": "Rozmiar i data:",
        "Veľkosť priečinkov v archíve appka nepočíta": "Aplikacja nie oblicza rozmiarów folderów wewnątrz archiwum",
        "Veľkosť sa nepodarilo zistiť: %@": "Nie można ustalić rozmiaru: %@",
        "Veľkosť:": "Rozmiar:",
        "Vlastná adresa": "Własny adres",
        "Vlastná adresa:": "Własny adres:",
        "Vlastné farby": "Własne kolory",
        "Vlastné parametre": "Własne argumenty",
        "Vlastné poradie": "Własna kolejność",
        "Vlastné príklady… (otvorí súbor v editore)": "Własne przykłady… (otwiera plik w edytorze)",
        "Vlastný server (Ollama, LM Studio …)": "Własny serwer (Ollama, LM Studio …)",
        "Vložiť": "Wklej",
        "Vložiť obsah textových súborov priamo do otázky": "Wstaw zawartość plików tekstowych bezpośrednio do pytania",
        "Vnútri archívu sa dá prechádzať, otvárať súbory a kopírovať ich von (F5). Meniť obsah archívu ani v ňom spúšťať nástroje appka nevie.": "Wewnątrz archiwum można przeglądać, otwierać pliki i kopiować je na zewnątrz (F5). Aplikacja nie może zmieniać zawartości archiwum ani uruchamiać w nim narzędzi.",
        "Vo FileZille sa nenašli žiadne miesta.": "W FileZilla nie znaleziono żadnych witryn.",
        "Vo vzdialenom umiestnení sa priečinky vytvárať nedajú. Pri kopírovaní si rsync cieľový priečinok vytvorí sám.": "W lokalizacji zdalnej nie można tworzyć folderów. Przy kopiowaniu rsync sam utworzy folder docelowy.",
        "Vpravo: %@": "Prawy: %@",
        "Vrátiť pôvodné nastavenie": "Resetuj reguły",
        "Vstavaný rsync v macOS nevie bezpečne pracovať s názvami na serveri, ktoré obsahujú medzery alebo špeciálne znaky. Nainštalujte novší rsync: ikona v menu lište → Nainštalovať novší rsync…": "rsync wbudowany w macOS nie radzi sobie bezpiecznie z nazwami na serwerze zawierającymi spacje lub znaki specjalne. Zainstaluj nowszy rsync: ikona na pasku menu → Zainstaluj nowszy rsync…",
        "Vyberte aplikáciu, v ktorej sa majú súbory otvoriť": "Wybierz aplikację do otwierania plików",
        "Vyberte aplikáciu, v ktorej sa majú súbory upravovať": "Wybierz aplikację do edycji plików",
        "Vyberte súbor s exportom obľúbených (.rscfav).": "Wybierz plik eksportu ulubionych (.rscfav).",
        "Vyberte súbor so súkromným kľúčom (nie .pub)": "Wybierz plik klucza prywatnego (nie .pub)",
        "Vyberte súbor so súčtami (SHA256SUMS, súbor.iso.sha256 …)": "Wybierz plik sum kontrolnych (SHA256SUMS, plik.iso.sha256 …)",
        "Vyberte súbor, ktorý vytvoril Rsync Commander cez Exportovať…": "Wybierz plik utworzony przez Rsync Commander poleceniem Eksportuj…",
        "Vybrať": "Wybierz",
        "Vybrať priečinok…": "Wybierz folder…",
        "Vybrať príklad…": "Wybierz przykład…",
        "Vybrať všetko": "Zaznacz wszystko",
        "Vybrať…": "Wybierz…",
        "Vymazať": "Wyczyść",
        "Vymazať dokončené zo zoznamu": "Wyczyść zakończone transfery",
        "Vymeniť obsah panelov": "Zamień oba panele miejscami",
        "Vymeniť panely": "Zamień panele",
        "Vynechať": "Wyklucz",
        "Vynechať .DS_Store": "Wyklucz .DS_Store",
        "Vypnúť": "Wyłącz",
        "Vyprázdni všetky polia": "Czyści wszystkie pola",
        "Vyskúšať": "Wypróbuj",
        "Vysoká kvalita, väčší súbor.": "Wysoka jakość, większy plik.",
        "Vystrihnúť": "Wytnij",
        "Vysunuté: %@": "Wysunięto: %@",
        "Vysunúť": "Wysuń",
        "Vysvetli, čo robí tento kód alebo skript.": "Wyjaśnij, co robi ten kod lub skrypt.",
        "Vysvetliť cez AI": "Wyjaśnij przez AI",
        "Vysvetliť chybu: %@": "Wyjaśnij błąd: %@",
        "Vysúvam…": "Wysuwanie…",
        "Vytiahni dôležité údaje (dátumy, sumy, mená) do tabuľky.": "Wyodrębnij ważne dane (daty, kwoty, nazwy) do tabeli.",
        "Vytvoriť": "Utwórz",
        "Vytvoriť PDF": "Utwórz PDF",
        "Vytvorí priečinok v aktívnom paneli (F7 alebo ⇧⌘N)": "Tworzy folder w aktywnym panelu (F7 lub ⇧⌘N)",
        "Vytvorí sa v: %@": "Zostanie utworzony w: %@",
        "Vzdialené umiestnenie sa dá použiť iba ako cieľ. Prepnite sa do panela s lokálnymi súbormi.": "Lokalizacji zdalnej można używać tylko jako celu. Przełącz się na panel z plikami lokalnymi.",
        "Vzdialené umiestnenie – obsah sa nezobrazuje, dá sa použiť iba ako cieľ.": "Lokalizacja zdalna – zawartość nie jest wyświetlana; można jej używać tylko jako celu.",
        "Vzhľad:": "Wygląd:",
        "Výsledok": "Rezultat",
        "Vľavo: %@": "Lewy: %@",
        "Všeobecné": "Ogólne",
        "Všetko malými písmenami": "Wszystko małymi literami",
        "Všetko, čo appka vie využiť, je nainštalované.": "Wszystko, z czego aplikacja może skorzystać, jest zainstalowane.",
        "Všetky súbory z výberu sú v cieli „%@“ s rovnakou veľkosťou aj časom zmeny, preto sa nič nekopíruje a nie je ani čo prepísať.\n\nAk chcete istotu, že sa zhoduje aj obsah, dajte ho overiť kontrolnými súčtami.": "Wszystkie pliki z zaznaczenia są w celu „%@” z tym samym rozmiarem i czasem modyfikacji, więc nic nie jest kopiowane i nie ma czego nadpisywać.\n\nJeśli chcesz mieć pewność, że zawartość także jest zgodna, zweryfikuj ją sumami kontrolnymi.",
        "Z archívu sa nedá rozbaliť: %@": "Nie można wyodrębnić z archiwum: %@",
        "Z archívu sa nepodarilo rozbaliť": "Nie można wyodrębnić z archiwum",
        "Z koša ich ešte môžete vrátiť.": "Nadal możesz je przywrócić z kosza.",
        "Z priečinka %@:\n\n%@": "Z folderu %@:\n\n%@",
        "Zabudne všetky naposledy použité ciele.": "Zapomina wszystkie ostatnio używane cele.",
        "Zachová práva, vlastníka a časy.": "Zachowuje uprawnienia, właściciela i czasy.",
        "Zadajte adresu zariadenia, napr. 192.168.1.1.": "Wpisz adres urządzenia, np. 192.168.1.1.",
        "Zadajte cestu k priečinku alebo ho vyberte tlačidlom Vybrať…": "Wpisz ścieżkę do folderu lub wybierz go przyciskiem Wybierz…",
        "Zadajte heslo alebo kód, ktorým bol export zašifrovaný.": "Wpisz hasło lub kod, którym zaszyfrowano eksport.",
        "Zadajte názov alebo adresu servera, napr. server.example.com, a meno používateľa bez medzier.": "Wpisz nazwę lub adres serwera, np. server.example.com, oraz nazwę użytkownika bez spacji.",
        "Zadajte názov súboru v zariadení.": "Wpisz nazwę pliku na urządzeniu.",
        "Zapnuté: po zatvorení okna ostane appka v menu lište, kde vidno aj priebeh prenosov. Vypnuté: appka ostane v Docku ako bežná aplikácia a priebeh ukazuje okno Prenosy a odznak na ikone v Docku.": "Włączone: po zamknięciu okna aplikacja pozostaje na pasku menu, który pokazuje także postęp transferu. Wyłączone: aplikacja pozostaje w Docku jak zwykła aplikacja, a postęp jest pokazywany w oknie Transfery i jako plakietka na ikonie w Docku.",
        "Zapnúť": "Włącz",
        "Zapnúť AI priamo v appke (cez API)": "Włącz AI bezpośrednio w aplikacji (przez API)",
        "Zariadenie neodpovedá. Skontrolujte adresu, či na ňom beží TFTP server (UDP port 69) a či ho nezablokoval firewall.": "Urządzenie nie odpowiada. Sprawdź adres, czy działa na nim serwer TFTP (port UDP 69) i czy nie blokuje go zapora.",
        "Zariadenie odmietlo prenos: %@": "Urządzenie odrzuciło transfer: %@",
        "Zariadenie:": "Urządzenie:",
        "Zastavené.": "Zatrzymano.",
        "Zastaviť": "Zatrzymaj",
        "Zavrieť": "Zamknij",
        "Zavrieť kartu": "Zamknij kartę",
        "Zavrieť kartu (⌘W)": "Zamknij kartę (⌘W)",
        "Zavrieť kartu alebo okno": "Zamknij kartę lub okno",
        "Zbaliť do %@": "Kompresuj do %@",
        "Zbaliť do %@ (%@)": "Kompresuj do %@ (%@)",
        "Zdroj a cieľ sa zhodujú": "Źródło i cel są zgodne",
        "Zdroj a cieľ sú rovnaké": "Źródło i cel są takie same",
        "Zdroj musí byť lokálny priečinok": "Źródło musi być folderem lokalnym",
        "Zdroj sa zmaže až po úspešnom overení kontrolnými súčtami.": "Źródło jest usuwane dopiero po udanej weryfikacji sum kontrolnych.",
        "Zdroj zmazaný.\n": "Źródło usunięte.\n",
        "Zdroj úlohy sa nenašiel": "Nie znaleziono źródła zadania",
        "Zdroj:     %@": "Źródło:        %@",
        "Zelená": "Zielony",
        "Zelený terminál": "Zielony terminal",
        "Zhrň obsah v niekoľkých bodoch.": "Podsumuj treść w kilku punktach.",
        "Zmazané natrvalo: %@": "Trwale usunięto: %@",
        "Zmazať": "Usuń",
        "Zmazať  F8": "Usuń  F8",
        "Zmazať natrvalo": "Usuń trwale",
        "Zmazať „%@“?": "Usunąć „%@”?",
        "Zmaže označené položky v aktívnom paneli vrátane obsahu priečinkov (F8 alebo ⌘⌫)": "Usuwa zaznaczone elementy w aktywnym panelu wraz z zawartością folderów (F8 lub ⌘⌫)",
        "Zmenené": "Zmodyfikowano",
        "Zmenené: %@": "Zmieniono: %@",
        "Zmeniť dátum a atribúty": "Zmień datę i atrybuty",
        "Zmeniť dátum a atribúty…": "Zmień datę i atrybuty…",
        "Zmeniť heslo": "Zmień hasło",
        "Zmeny sa nepodarilo nahrať na server": "Nie można wysłać zmian na serwer",
        "Zmeny zisťuje obsahom namiesto veľkosti a času. Pomalšie.": "Wykrywa zmiany według zawartości zamiast rozmiaru i czasu. Wolniejsze.",
        "Zmení názov, priečinok, a pri serveri aj adresu, používateľa, port a kľúč": "Zmienia nazwę, folder, a dla serwera także adres, użytkownika, port i klucz",
        "Zo servera %@:\n\n%@": "Z serwera %@:\n\n%@",
        "Zobraziť alebo skryť výpis rsyncu": "Pokaż lub ukryj wyjście rsync",
        "Zobraziť návod": "Pokaż instrukcję",
        "Zobraziť priebeh v Termináli": "Pokaż postęp w Terminalu",
        "Zobraziť skryté súbory": "Pokaż ukryte pliki",
        "Zobrazovať AI v menu po pravom kliku": "Pokaż AI w menu prawego przycisku",
        "Zobrazovať ikonu v menu lište": "Pokaż ikonę na pasku menu",
        "Zobrazí aj súbory a priečinky, ktorých názov sa začína bodkou (⇧⌘.)": "Pokazuje także pliki i foldery, których nazwa zaczyna się od kropki (⇧⌘.)",
        "Zrkadlenie a overenie potrebujú rsync aj na serveri. Nainštalujte ho tam (napr. sudo apt install rsync), alebo súbory len skopírujte – kopírovanie a presun idú aj cez SSH.": "Lustrzana kopia i weryfikacja wymagają rsync także na serwerze. Zainstaluj go tam (np. sudo apt install rsync) lub po prostu skopiuj pliki – kopiowanie i przenoszenie działają także przez SSH.",
        "Zrkadlenie maže súbory v cieli": "Lustrzana kopia usuwa pliki w celu",
        "Zrkadliť": "Lustrzana kopia",
        "Zrušené": "Anulowano",
        "Zrušiť": "Anuluj",
        "Zrušiť označenie": "Odznacz wszystko",
        "Zrušiť prenos": "Anuluj transfer",
        "Zrušiť prenos?": "Anulować transfer?",
        "Zrušiť všetky": "Anuluj wszystko",
        "Zrušiť všetky (%@)…": "Anuluj wszystko (%@)…",
        "Zrušiť všetky prenosy (%@)?": "Anulować wszystkie transfery (%@)?",
        "Zruší bežiaci prenos (⌘.). Už prenesené súbory ostanú, neskôr sa dá pokračovať.": "Anuluje trwający transfer (⌘.). Już przesłane pliki pozostają; możesz kontynuować później.",
        "Zruší celý prenos, nič sa neprenesie": "Anuluje cały transfer, nic nie zostanie przesłane",
        "[N] = pôvodný názov bez prípony, [C] = počítadlo. Napr. „Dovolenka [C]“ alebo „[N]_kópia“. Prípona sa zachová.": "[N] = oryginalna nazwa bez rozszerzenia, [C] = licznik. Np. „Wakacje [C]” lub „[N]_kopia”. Rozszerzenie zostaje zachowane.",
        "[N] = pôvodný názov bez prípony, [C] = počítadlo. Pri regulárnom výraze znamená $1 v poli Nahradiť text z prvej zátvorky. Prípona súboru sa nemení. Výsledok vidíte v tabuľke skôr, než čokoľvek potvrdíte.": "[N] = oryginalna nazwa bez rozszerzenia, [C] = licznik. Przy wyrażeniu regularnym $1 w polu Zamień oznacza tekst z pierwszych nawiasów. Rozszerzenie pliku się nie zmienia. Wynik zobaczysz w tabeli, zanim cokolwiek potwierdzisz.",
        "[N] text": "[N] tekst",
        "archív – len na čítanie": "archiwum – tylko do odczytu",
        "archívy ako priečinky: zip, tar, tar.gz / bz2 / xz / zst, 7z, rar, cab, lha, cpio, xar, deb, rpm": "archiwa jako foldery: zip, tar, tar.gz / bz2 / xz / zst, 7z, rar, cab, lha, cpio, xar, deb, rpm",
        "archívy arj a tie 7z a rar, ktoré tar neprečíta": "archiwa arj oraz te archiwa 7z i rar, których tar nie potrafi odczytać",
        "bez dátumu v EXIF: %@": "bez daty EXIF: %@",
        "bez limitu": "bez limitu",
        "chýba": "brak",
        "chýba alebo sa nedá prečítať": "brak lub nie można odczytać",
        "dokumenty (docx, xlsx, pptx, odt…) v rýchlej akcii Vytvoriť PDF": "dokumenty (docx, xlsx, pptx, odt…) w szybkiej czynności Utwórz PDF",
        "heslo alebo číselný kód": "hasło lub kod liczbowy",
        "iná veľkosť": "inny rozmiar",
        "iný obsah": "inna zawartość",
        "iný čas zmeny": "inny czas modyfikacji",
        "inštalácia chýbajúcich nástrojov príkazom brew": "instalowanie brakujących narzędzi poleceniem brew",
        "kapitola 3.txt → kapitola 03.txt": "rozdział 3.txt → rozdział 03.txt",
        "kopírovanie, presun, zrkadlenie a overenie – jadro appky": "kopiowanie, przenoszenie, lustrzana kopia i weryfikacja – podstawa aplikacji",
        "len vpravo": "tylko po prawej",
        "len vľavo": "tylko po lewej",
        "lomka v názve": "ukośnik w nazwie",
        "líši sa": "różni się",
        "líši sa, rovnaký čas": "różni się, ten sam czas",
        "macOS zmenu neprijal.": "macOS nie zaakceptował zmiany.",
        "malé písmená": "małe litery",
        "nainštalované": "zainstalowano",
        "napr. --max-size=2G -e 'ssh -p 2222'": "np. --max-size=2G -e 'ssh -p 2222'",
        "napr. firmware.bin": "np. firmware.bin",
        "nedá sa prečítať": "nie można odczytać",
        "nedá sa prečítať: %@": "nieczytelne: %@",
        "neplatný názov servera alebo používateľa": "nieprawidłowa nazwa serwera lub użytkownika",
        "nepodarilo sa: %@ (napr. %@)": "nie powiodło się: %@ (np. %@)",
        "nepovinné – napr. ~/.ssh/id_ed25519": "opcjonalnie – np. ~/.ssh/id_ed25519",
        "nezhoduje sa: %@": "niezgodne: %@",
        "nie je súbor": "to nie plik",
        "novší vpravo": "nowszy po prawej",
        "novší vpravo – prepíše sa starším": "nowszy po prawej – zostanie nadpisany starszym",
        "novší vľavo": "nowszy po lewej",
        "novší vľavo – prepíše sa starším": "nowszy po lewej – zostanie nadpisany starszym",
        "obrázok sa nedá prečítať": "nie można odczytać obrazu",
        "obsah priečinka „%@“": "zawartość „%@”",
        "odkaz na iný súbor": "dowiązanie do innego pliku",
        "overujem…": "weryfikowanie…",
        "označené %@ z %@": "zaznaczono %@ z %@",
        "označené: %@ (%@)": "zaznaczone: %@ (%@)",
        "očakávaný: ": "oczekiwano: ",
        "pokyny pre AI, napr. dátum na začiatok (nepovinné)": "instrukcje dla AI, np. data na początku (opcjonalnie)",
        "použiť uložené heslo pre %@": "użyj zapisanego hasła dla %@",
        "presunúť": "przenieść",
        "pripojenie na servery (SSH / SFTP)": "łączenie z serwerami (SSH / SFTP)",
        "prvý rozdiel je na bajte %@": "pierwsza różnica jest w bajcie %@",
        "prázdny názov": "pusta nazwa",
        "prístup odmietnutý": "odmowa dostępu",
        "pôvodná": "domyślnie",
        "rovnaký názov viackrát": "ta sama nazwa więcej niż raz",
        "rsync sa nepodarilo spustiť: %@": "nie można uruchomić rsync: %@",
        "rsync skončil s kódom %@%@": "rsync zakończył działanie z kodem %@%@",
        "rsync vie pracovať len medzi týmto Macom a serverom. V jednom z panelov otvorte lokálny priečinok.": "rsync działa tylko między tym Makiem a serwerem. Otwórz folder lokalny w jednym z paneli.",
        "rsync vie prenášať len medzi týmto Macom a serverom. V jednom z panelov otvorte lokálny priečinok.": "rsync może przesyłać tylko między tym Makiem a serwerem. Otwórz folder lokalny w jednym z paneli.",
        "rsync zlyhal": "rsync nie powiódł się",
        "scan_0042_final.pdf → 0042.pdf": "scan_0042_final.pdf → 0042.pdf",
        "sips skončil s chybou %@": "sips zakończył się błędem %@",
        "skopírovať": "skopiować",
        "spolu viac ako 30 MB": "łącznie ponad 30 MB",
        "správa.pdf → 2026 správa.pdf": "raport.pdf → 2026 raport.pdf",
        "správa.pdf → správa kópia.pdf": "raport.pdf → raport kopia.pdf",
        "ssh v macOS tento formát nevie čítať. Preveďte ho na formát OpenSSH:\n\nbrew install putty\nputtygen kluc.ppk -O private-openssh -o ~/.ssh/kluc\n\na potom vyberte prevedený súbor.": "ssh w macOS nie potrafi odczytać tego formatu. Przekonwertuj go do formatu OpenSSH:\n\nbrew install putty\nputtygen key.ppk -O private-openssh -o ~/.ssh/key\n\na następnie wybierz przekonwertowany plik.",
        "súbor sa nenašiel": "nie znaleziono pliku",
        "súbor už existuje": "plik już istnieje",
        "súčasť macOS": "część systemu macOS",
        "taký priečinok v archíve nie je": "w archiwum nie ma takiego folderu",
        "tento typ súboru AI neprečíta": "AI nie odczyta tego typu pliku",
        "text je väčší ako 200 kB": "tekst większy niż 200 kB",
        "text vnútri súborov (nepovinné) – veľkosť písmen nerozhoduje": "tekst wewnątrz plików (opcjonalnie) – wielkość liter nie ma znaczenia",
        "text, ktorý sa má v názve nahradiť": "tekst do zamiany w nazwie",
        "to isté ešte raz": "to samo jeszcze raz",
        "už existuje": "już istnieje",
        "vlastný server": "własny serwer",
        "vložte kľúč": "wklej klucz",
        "voľné %@": "wolne: %@",
        "vstavaný v macOS: funguje s obmedzeniami, odporúča sa 3.1 alebo novší": "wbudowany w macOS: działa z ograniczeniami, zalecana jest wersja 3.1 lub nowsza",
        "vzory oddelené čiarkou, napr. *.tmp, node_modules": "wzorce oddzielone przecinkami, np. *.tmp, node_modules",
        "zariadeniu došlo miesto": "na urządzeniu brakuje miejsca",
        "zhoduje sa: %@": "zgodne: %@",
        "zostáva %@": "pozostało: %@",
        "Áno, pripojiť": "Tak, połącz",
        "Úloha uložená – nájdete ju v menu Úlohy.": "Zadanie zapisane – znajdziesz je w menu Zadania.",
        "Úlohy": "Zadania",
        "Úpravy": "Edycja",
        "Čaká vo fronte": "Oczekuje w kolejce",
        "Čakám na odpoveď…": "Czekam na odpowiedź…",
        "Červená": "Czerwony",
        "Čo do AI vložíte, spracuje daná služba podľa svojich podmienok. Citlivé a firemné súbory posielajte len tam, kde to smiete (napr. do firemného ChatGPT).": "Wszystko, co przekażesz AI, jest przetwarzane przez tę usługę zgodnie z jej warunkami. Pliki poufne i firmowe wysyłaj tylko tam, gdzie wolno (np. do firmowego ChatGPT).",
        "Čo má AI so súbormi urobiť?": "Co AI ma zrobić z plikami?",
        "Čo zaberá miesto": "Co zajmuje miejsce",
        "Čo zaberá miesto…": "Co zajmuje miejsce…",
        "Čítam archív…": "Odczytywanie archiwum…",
        "časť názvu, alebo maska s * a ? (napr. *.jpg)": "część nazwy lub maska z * i ? (np. *.jpg)",
        "čím (prázdne = odstrániť)": "na co (puste = usuń)",
        "číslic:": "cyfr:",
        "Ďalšia karta": "Następna karta",
        "Ďalšie možnosti": "Więcej opcji",
        "Ďalšie voľby": "Więcej opcji",
        "Ťahaním zväčšíte alebo zmenšíte výpis pod panelmi": "Przeciągnij, aby powiększyć lub zmniejszyć wyjście pod panelami",
        "Žiadne duplicity sa nenašli.": "Nie znaleziono duplikatów.",
        "Žiadne prenosy": "Brak transferów",
        "Žiadne súbory.": "Brak plików.",
        "Žltá": "Żółty",
        "„%@“ nie je platná adresa. Server zadajte ako user@server:/cesta – názov smie obsahovať písmená, číslice, bodky a pomlčky a nesmie pomlčkou začínať.": "„%@” nie jest prawidłowym adresem. Wpisz serwer jako user@serwer:/ścieżka – nazwa może zawierać litery, cyfry, kropki i łączniki i nie może zaczynać się od łącznika.",
        "„%@“ sa nedá otvoriť ako PDF.": "Nie można otworzyć „%@” jako PDF.",
        "„%@“ sa nedá otvoriť ako obrázok.": "Nie można otworzyć „%@” jako obrazu.",
        "„%@“ sa nedá otvoriť.": "Nie można otworzyć „%@”.",
        "„%@“ sa nepodarilo previesť do PDF (LibreOffice).": "Nie można przekonwertować „%@” do PDF (LibreOffice).",
        "„%@“ sa nepodarilo previesť.": "Nie można przekonwertować „%@”.",
        "„%@“ už v priečinku je": "„%@” już jest w folderze",
        "„%@“ v cieli už je": "„%@” już istnieje w celu",
        "„%@“ v cieli už je  (%@ z %@)": "„%@” już istnieje w celu  (%@ z %@)",
        "„Ukázať vo Finderi“ otvárať v Rsync Commanderi": "Otwieraj „Pokaż w Finderze” w Rsync Commander",
        "„Ukázať vo Finderi“ v iných aplikáciách (napr. stiahnuté súbory v prehliadači) otvorí priečinok v paneli tejto appky a položku v ňom označí. Vo Finderi samotnom sa priečinky otvárajú ďalej vo Finderi a príkaz open v Termináli ich tiež pošle Finderu – macOS iné nastavenie pre priečinky nedovolí. Vypnutím sa vráti Finder.": "„Pokaż w Finderze” w innych aplikacjach (np. pobrane pliki w przeglądarce) otwiera folder w panelu tej aplikacji i zaznacza w nim element. W samym Finderze foldery nadal otwierają się w Finderze, a polecenie open w Terminalu również wysyła je do Findera – macOS nie pozwala na inne ustawienie dla folderów. Wyłączenie przywraca Findera.",
        "✓ %@ nahrané na server (%@)": "✓ %@ wysłano na serwer (%@)",
        "✓ Funguje. Odpoveď: %@": "✓ Działa. Odpowiedź: %@",
        "✓ Hotovo": "✓ Gotowe",
        "✓ Kľúč je uložený v Kľúčenke.": "✓ Klucz jest zapisany w Pęku kluczy.",
        "✓ Nainštalovaný: %@": "✓ Zainstalowano: %@",
        "✓ Odoslané.": "✓ Wysłano.",
        "✓ Stiahnuté do „%@“.": "✓ Zapisano w „%@”.",
        "✓ Súbory sú rovnaké.": "✓ Pliki są identyczne.",
        "✓ Súčet sa zhoduje.": "✓ Suma kontrolna jest zgodna.",
        "✓ Už je medzi obľúbenými": "✓ Już w Ulubionych",
        "✓ Všetky súčty sa zhodujú (%@).": "✓ Wszystkie sumy kontrolne są zgodne (%@).",
        "✓ Zhoduje sa": "✓ Zgodne",
        "✓ zhoduje sa": "✓ zgodne",
        "✓ „%@“ už je medzi obľúbenými": "✓ „%@” jest już w Ulubionych",
        "✗ %@ sa nepodarilo nahrať na server": "✗ Nie można wysłać %@ na serwer",
        "✗ nezhoduje sa": "✗ niezgodne",
        "Presunúť označené súbory (%@) do koša?": "Przenieść zaznaczone pliki (%@) do kosza?",
        "Súbory (%@): %@%@": "Pliki (%@): %@%@",
        "Spýtať sa AI na označené súbory (%@)…": "Zapytaj AI o zaznaczone pliki (%@)…",
        "Vytvoriť PDF z označených súborov (%@)": "Utwórz PDF z zaznaczonych plików (%@)",
        "Hotovo, súborov: %@.": "Gotowe, plików: %@.",
        "Prebieha prenos": "Trwa transfer",
        "Prebiehajú prenosy (%@)": "Trwają transfery (%@)",
        "položiek: %@": "elementów: %@",
        "filter: %@ z %@": "filtr: %@ z %@",
        "Položky (%@) z %@": "Elementy (%@) z %@",
        "Zmazať položky (%@)?": "Usunąć elementy (%@)?",
        "položky (%@)": "elementy (%@)",
        "Presunúť položky (%@) do koša?": "Przenieść elementy (%@) do kosza?",
        "Položiek v súbore: %@. Pridajú sa tie, ktoré ešte nemáte; existujúce položky, porty, kľúče ani heslá sa neprepíšu.": "Elementów w pliku: %@. Te, których jeszcze nie masz, zostaną dodane; istniejące elementy, porty, klucze i hasła nie są nadpisywane.",
        "Zmenených názvov: %@ z %@.": "Zmieni się nazw: %@ z %@.",
        "Odoslať obsah položiek (%@) do %@?": "Wysłać zawartość elementów (%@) do %@?",
        "AI navrhla názvy (%@) – skontrolujte ich v tabuľke a potom Premenovať.": "AI zaproponowała nazwy (%@) – sprawdź je w tabeli, a potem Zmień nazwę.",
        "⚠︎ Rozdielov: %@": "⚠︎ Różnice: %@",
        "\nOverenie – rozdielov: %@.\n": "\nWeryfikacja – różnice: %@.\n",
        "Overenie našlo rozdiely (%@)%@": "Weryfikacja wykryła różnice (%@)%@",
        " – zariadenie odpovedá: %@": " – urządzenie odpowiada: %@",
        "K portu nemáte prístup.": "Nie masz dostępu do portu.",
        "Koniec: Ctrl-A, potom K a Y. Break (napr. obnova hesla): Ctrl-A, potom B.": "Koniec: Ctrl-A, potem K i Y. Break (np. odzyskiwanie hasła): Ctrl-A, potem B.",
        "Konzola switcha, routera a podobných zariadení cez USB konzolový kábel. Appka kábel nájde sama, zistí rýchlosť linky a otvorí konzolu v termináli (Nastavenia → AI → Terminál).": "Konsola switcha, routera i podobnych urządzeń przez kabel konsolowy USB. Aplikacja sama znajdzie kabel, wykryje prędkość linii i otworzy konsolę w terminalu (Ustawienia → AI → Terminal).",
        "Kábel:": "Kabel:",
        "Nenašiel sa žiadny kábel – zapojte USB konzolový kábel": "Nie znaleziono kabla – podłącz kabel konsolowy USB",
        "Otvoriť konzolu": "Otwórz konsolę",
        "Port používa iný program (napr. už otvorená konzola).": "Port jest używany przez inny program (np. już otwartą konsolę).",
        "Rýchlosť:": "Prędkość:",
        "Sériová konzola": "Konsola szeregowa",
        "Sériová konzola…": "Konsola szeregowa…",
        "USB sériový port": "Port szeregowy USB",
        "Uložiť záznam relácie do priečinka panela": "Zapisz dziennik sesji w folderze panelu",
        "V systéme chýba program screen.": "W systemie brakuje programu screen.",
        "Zariadenie neodpovedalo – konzola je na 9600 b/s. Ak v nej nič nevidíte, stlačte Enter, prípadne zvoľte inú rýchlosť.": "Urządzenie nie odpowiedziało – konsola działa z prędkością 9600 b/s. Jeśli nic w niej nie widać, naciśnij Enter lub wybierz inną prędkość.",
        "Zistiť automaticky": "Wykryj automatycznie",
        "Zisťujem rýchlosť linky…": "Wykrywanie prędkości linii…",
        "Záznam sa ukladá do priečinka na disku – otvorte ho v paneli.": "Dziennik jest zapisywany w folderze na dysku – otwórz go w panelu.",
        "konzola": "konsola",
        "✓ Konzola je otvorená (%@ b/s).": "✓ Konsola jest otwarta (%@ b/s).",
        "✓ Rýchlosť %@ b/s": "✓ Prędkość %@ b/s",
        "Overuje sa obsah kontrolnými súčtami…": "Weryfikowanie zawartości sumami kontrolnymi…",
        " · overené": " · zweryfikowano",
        "Po prenose sa zdroj a cieľ porovnávajú kontrolnými súčtami. Pri veľkých súboroch to chvíľu trvá.": "Po przesłaniu źródło i cel są porównywane sumami kontrolnymi. Przy dużych plikach trwa to chwilę.",
        "Zdroj a cieľ sa po prenose zhodujú (overené kontrolnými súčtami).": "Źródło i cel są zgodne po przesłaniu (zweryfikowano sumami kontrolnymi).",
        "Terminálová verzia…":
            "Wersja terminalowa…",
        "Dva panely ako v mc (F5 kopírovať, F10 koniec):":
            "Dwa panele jak w mc (F5 kopiuj, F10 zakończ):",
        "Terminálová verzia (rscc)":
            "Wersja terminalowa (rscc)",
        "V Termináli môžete kopírovať, presúvať, zrkadliť a overovať aj bez okna – s tými istými obľúbenými a servermi, napríklad:":
            "W aplikacji Terminal możesz kopiować, przenosić, tworzyć lustrzane kopie i weryfikować także bez okna – z tymi samymi ulubionymi i serwerami, na przykład:",
        "Príkaz má dve mená: rscc a rsync-commander-cli. Celý návod: man rscc alebo rscc --help.":
            "Polecenie ma dwie nazwy: rscc i rsync-commander-cli. Pełna instrukcja: man rscc lub rscc --help.",
        "Chýba Python 3 – rscc ho potrebuje. Nainštalujte ho v Termináli jedným z príkazov:":
            "Brakuje Python 3, którego potrzebuje rscc. Zainstaluj go w aplikacji Terminal jednym z poleceń:",
        "Príkaz je pripravený: %@":
            "Polecenie jest gotowe: %@",
        "~/.local/bin/rscc dnes ukazuje inam: %@":
            "~/.local/bin/rscc wskazuje obecnie gdzie indziej: %@",
        "Pridať príkaz rscc":
            "Dodaj polecenie rscc",
        "Príkaz rscc sa nepodarilo pridať":
            "Nie udało się dodać polecenia rscc",
        "%@ už existuje a nie je to odkaz – appka ho neprepíše.":
            "%@ już istnieje i nie jest dowiązaniem – aplikacja go nie nadpisze.",
        "V balíku appky chýba rscc.py.":
            "W pakiecie aplikacji brakuje rscc.py.",
        "Príkaz rscc je pridaný":
            "Polecenie rscc zostało dodane",
        "Otvorte nové okno Terminálu a skúste: rscc --help":
            "Otwórz nowe okno aplikacji Terminal i spróbuj: rscc --help",
        "Priečinok ~/.local/bin ešte nie je v PATH. Pridajte do ~/.zprofile tento riadok a otvorte nové okno Terminálu:":
            "Folderu ~/.local/bin nie ma jeszcze w PATH. Dodaj do ~/.zprofile tę linię i otwórz nowe okno aplikacji Terminal:",
        "Nezabudnite ešte nainštalovať Python 3 (brew install python alebo xcode-select --install).":
            "Pamiętaj, aby zainstalować też Python 3 (brew install python lub xcode-select --install).",
        "Terminál: samotné rscc otvorí dva panely (inak len príkazy; panely vždy cez rscc ui)":
            "Terminal: samo rscc otwiera dwa panele (w przeciwnym razie tylko wypisuje polecenia; panele zawsze otwiera rscc ui)",
        "Platí pre príkaz rscc v Termináli. Zapnuté: samotné rscc otvorí dvojpanelové rozhranie. Vypnuté: vypíše prehľad príkazov. Príkazy ako rscc copy, skripty a cron sa správajú vždy rovnako. To isté nastavíte aj príkazom rscc ui --default / --no-default alebo v paneloch cez F9.":
            "Dotyczy polecenia rscc w Terminalu. Włączone: samo rscc otwiera interfejs dwóch paneli. Wyłączone: wypisuje listę poleceń. Polecenia takie jak rscc copy, skrypty i cron zawsze działają tak samo. To samo ustawisz poleceniem rscc ui --default / --no-default albo w panelach klawiszem F9.",
        "jednorazovo":
            "jednorazowo",
        "každý deň o %@":
            "codziennie o %@",
        "o %@":
            "o %@",
        "každých %@ h":
            "co %@ godz.",
        "Po":
            "Pn",
        "Ut":
            "Wt",
        "St":
            "Śr",
        "Št":
            "Cz",
        "Pi":
            "Pt",
        "So":
            "So",
        "Ne":
            "Nd",
        "dnes %@":
            "dziś %@",
        "zajtra %@":
            "jutro %@",
        "Zmeškaný prenos „%@“":
            "Pominięty transfer „%@”",
        "Mal sa spustiť %@, keď appka nebežala.":
            "Miał się uruchomić %@, gdy aplikacja nie była uruchomiona.",
        "Spustiť teraz":
            "Uruchom teraz",
        "Prenos sa spustí o 2 minúty":
            "Transfer uruchomi się za 2 minuty",
        "Zdroj sa nenašiel: %@":
            "Nie znaleziono źródła: %@",
        "Disk %@ nie je pripojený.":
            "Dysk %@ nie jest zamontowany.",
        "Prenos sa nepodarilo spustiť.":
            "Nie udało się uruchomić transferu.",
        "Zrušené.":
            "Anulowano.",
        "Prenos „%@“ zlyhal – skúsim to znova o 5 minút":
            "Transfer „%@” nie powiódł się – spróbuję ponownie za 5 minut",
        "Pokus %@ zo %@: %@":
            "Próba %@ z %@: %@",
        "Naplánovaný prenos „%@“ je hotový":
            "Zaplanowany transfer „%@” zakończony",
        "Naplánovaný prenos „%@“ zlyhal":
            "Zaplanowany transfer „%@” nie powiódł się",
        "O chvíľu":
            "Za chwilę",
        "Jednorazovo v čase":
            "Jednorazowo o wybranej godzinie",
        "Každý deň":
            "Codziennie",
        "Vo vybrané dni":
            "W wybrane dni",
        "Opakovane každých N hodín":
            "Powtarzaj co N godzin",
        "Naplánovať prenos":
            "Zaplanuj transfer",
        "Zmeniť čas prenosu":
            "Zmień godzinę transferu",
        "Appka musí v tom čase bežať (stačí v menu lište). Kým je niečo naplánované, Mac neprejde do spánku sám od seba – obrazovka zhasnúť môže, zatvorenie veka ho však uspí. Keď spojenie so serverom zlyhá alebo disk nie je pripojený, appka to skúsi znova 3-krát po 5 minútach.":
            "Aplikacja musi być wtedy uruchomiona (wystarczy w pasku menu). Dopóki coś jest zaplanowane, Mac nie przechodzi w stan uśpienia sam z siebie – ekran może zgasnąć, ale zamknięcie klapy uśpi komputer. Gdy połączenie z serwerem zawiedzie lub dysk nie jest zamontowany, aplikacja ponawia próbę 3 razy co 5 minut.",
        "Zrkadlenie zmaže v cieli súbory, ktoré v zdroji nie sú – v naplánovanom čase sa už nebude pýtať.":
            "Lustro usuwa w miejscu docelowym pliki, których nie ma w źródle – o zaplanowanej godzinie nie zapyta już o potwierdzenie.",
        "minút":
            "minut",
        "hodín":
            "godzin",
        "Kedy:":
            "Kiedy:",
        "O:":
            "Za:",
        "Čas:":
            "Godzina:",
        "Dni:":
            "Dni:",
        "Každých:":
            "Co:",
        "Naplánovať":
            "Zaplanuj",
        "Tento čas už prešiel":
            "Ta godzina już minęła",
        "Zvoľte čas v budúcnosti.":
            "Wybierz godzinę w przyszłości.",
        "Prvé spustenie: %@":
            "Pierwsze uruchomienie: %@",
        "Vyberte aspoň jeden deň.":
            "Wybierz co najmniej jeden dzień.",
        "Tento čas už prešiel.":
            "Ta godzina już minęła.",
        "Zmeniť čas":
            "Zmień godzinę",
        "Zrušiť naplánovanie":
            "Anuluj zaplanowanie",
        "Práve beží":
            "Właśnie działa",
        "Ďalší pokus %@":
            "Następna próba %@",
        "Naplánované na %@":
            "Zaplanowano na %@",
        "Už sa nespustí":
            "Już się nie uruchomi",
        "Zrušiť naplánovaný prenos „%@“?":
            "Anulować zaplanowany transfer „%@”?",
        "Nechať":
            "Zostaw",
        "Je naplánovaný prenos":
            "Transfer jest zaplanowany",
        "Naplánované prenosy (%@)":
            "Zaplanowane transfery (%@)",
        "Kým je appka vypnutá, naplánované prenosy sa nespustia. Najbližší: „%@“ %@. Po ďalšom spustení sa appka na zmeškané opýta.":
            "Gdy aplikacja nie jest uruchomiona, zaplanowane transfery się nie uruchomią. Najbliższy: „%@” %@. Po następnym uruchomieniu aplikacja zapyta o pominięte.",
        "Ukončiť":
            "Zakończ",
        "⏰ Naplánované (%@) – najbližší %@…":
            "⏰ Zaplanowane (%@) – najbliższy %@…",
        "Naplánovať prenos…":
            "Zaplanuj transfer…",
        "Naplánované prenosy…":
            "Zaplanowane transfery…",
        "Naplánované: „%@“ %@ – vidno ho v okne Prenosy.":
            "Zaplanowano: „%@” %@ – widać w oknie Transfery.",
        "Naplánovať…":
            "Zaplanuj…",
        "Prepísať len staršie súbory (novšie v cieli nechať)":
            "Nadpisuj tylko starsze pliki (nowsze w miejscu docelowym zostaw)",
        "Neprepisovať súbory, ktoré v cieli už sú":
            "Nie nadpisuj plików, które już są w miejscu docelowym",
        "Po prenose overiť obsah kontrolnými súčtami":
            "Po transferze zweryfikuj zawartość sumami kontrolnymi",
        "Jedna aktuálna kópia – zmenené súbory sa prepíšu":
            "Jedna aktualna kopia – zmienione pliki są nadpisywane",
        "Kópia + staré verzie bokom (_verzie/dátum)":
            "Kopia + stare wersje osobno (_verzie/data)",
        "Každý beh do nového priečinka s dátumom (snímky)":
            "Każde uruchomienie do nowego folderu z datą (migawki)",
        "posledných snímok (staršie sa zmažú)":
            "ostatnich migawek (starsze zostaną usunięte)",
        "Ako ukladať:":
            "Jak zapisywać:",
        "Ponechať:":
            "Zachowaj:",
        "Súbory v cieli:":
            "Pliki w miejscu docelowym:",
        "Cieľ je vždy jedna aktuálna kópia. Zmenené súbory sa prepíšu, nedokončený súbor sa pri ďalšom behu dokončí.":
            "Cel to zawsze jedna aktualna kopia. Zmienione pliki są nadpisywane, niedokończony plik zostanie dokończony przy następnym uruchomieniu.",
        "Pred prepísaním alebo zmazaním sa stará verzia súboru presunie do priečinka _verzie/dátum v cieli – nič sa nestratí. Staré verzie zaberajú miesto; zmazať ich môžete kedykoľvek.":
            "Przed nadpisaniem lub usunięciem stara wersja pliku jest przenoszona do folderu _verzie/data w miejscu docelowym – nic nie zginie. Stare wersje zajmują miejsce; możesz je usunąć w dowolnej chwili.",
        "Každá záloha je v novom priečinku s dátumom a časom. Nezmenené súbory sa len prepoja s predošlou zálohou (nezaberajú miesto znova). Funguje na diskoch s pevnými odkazmi (APFS, ext4, NTFS) a na serveroch; na FAT/exFAT sa kopíruje všetko.":
            "Każda kopia zapasowa trafia do nowego folderu z datą i godziną. Niezmienione pliki są tylko dowiązywane do poprzedniej kopii (nie zajmują miejsca ponownie). Działa na dyskach z twardymi dowiązaniami (APFS, ext4, NTFS) oraz na serwerach; na FAT/exFAT kopiowane jest wszystko.",
        "staré verzie v _verzie":
            "stare wersje w _verzie",
        "snímky %@/%@":
            "migawki %@/%@",
        "len relatívna cesta bez „..“":
            "tylko ścieżka względna bez „..”",
        "len ../meno":
            "tylko ../nazwa",
        "Appka beží z obrazu disku alebo z dočasného miesta. Presuňte ju najprv do priečinka Aplikácie a potom príkaz pridajte znova.":
            "Aplikacja działa z obrazu dysku lub z tymczasowej lokalizacji. Najpierw przenieś ją do folderu Aplikacje, a potem dodaj polecenie ponownie.",
        "Ukladať heslá k serverom do Kľúčenky":
            "Zapisuj hasła do serwerów w Pęku kluczy",
        "Zmeniť pre celý Mac…":
            "Zmień dla całego Maca…",
        "Vypnuté: heslo k serveru sa nikdy neuloží ani nepoužije z Kľúčenky – appka sa pýta zakaždým. Vypnúť si to môže každý sám; zapnúť len vtedy, keď to správca Macu nezakázal.":
            "Wyłączone: hasło do serwera nigdy nie jest zapisywane ani używane z Pęku kluczy – aplikacja pyta za każdym razem. Każdy może to wyłączyć sam; włączyć można tylko wtedy, gdy administrator Maca tego nie zabronił.",
        "Pre všetkých používateľov tohto Macu: povolené":
            "Dla wszystkich użytkowników tego Maca: dozwolone",
        "Pre všetkých používateľov tohto Macu: zakázané správcom":
            "Dla wszystkich użytkowników tego Maca: zabronione przez administratora",
        "Zmazať aj uložené heslá k serverom?":
            "Usunąć także zapisane hasła do serwerów?",
        "Zmažú sa len heslá k serverom vo vašej Kľúčenke (API kľúče k AI ostanú). Ostatní používatelia tohto Macu majú vlastné Kľúčenky – svoje uložené heslá si musí každý zmazať sám. Nech ich zmažete alebo nie, kým je ukladanie vypnuté, appka ich nepoužije.":
            "Zostaną usunięte tylko hasła do serwerów w Twoim Pęku kluczy (klucze API do AI pozostaną). Pozostali użytkownicy tego Maca mają własne Pęki kluczy – każdy musi usunąć swoje zapisane hasła sam. Niezależnie od tego, czy je usuniesz, dopóki zapisywanie jest wyłączone, aplikacja ich nie użyje.",
        "Zmazať moje uložené heslá":
            "Usuń moje zapisane hasła",
        "Zmazané heslá k serverom: %@":
            "Usunięte hasła do serwerów: %@",
        "Povoliť uložené heslá na tomto Macu?":
            "Zezwolić na zapisane hasła na tym Macu?",
        "Zakázať uložené heslá pre všetkých používateľov tohto Macu?":
            "Zabronić zapisanych haseł wszystkim użytkownikom tego Maca?",
        "Používatelia si potom môžu heslá k serverom ukladať do svojich Kľúčeniek (každý si to môže sám vypnúť).":
            "Użytkownicy będą mogli zapisywać hasła do serwerów w swoich Pękach kluczy (każdy może to sam wyłączyć).",
        "Žiadny používateľ tohto Macu si heslo k serveru neuloží ani nepoužije z Kľúčenky – appka sa bude pýtať zakaždým. Zrušiť to môže len správca.":
            "Żaden użytkownik tego Maca nie zapisze ani nie użyje hasła do serwera z Pęku kluczy – aplikacja będzie pytać za każdym razem. Cofnąć to może tylko administrator.",
        "macOS sa opýta na heslo správcu. Nastavenie sa zapíše do %@.":
            "macOS poprosi o hasło administratora. Ustawienie zostanie zapisane w %@.",
        "Povoliť…":
            "Zezwól…",
        "Zakázať…":
            "Zabroń…",
        "Už beží iný prenos": "Inny transfer już trwa",
        "„%@“ môže začať hneď popri ňom, alebo počkať vo fronte, kým skončí to, čo beží teraz. Prenosy vo fronte idú po jednom.": "„%@” może ruszyć od razu obok niego albo poczekać w kolejce, aż skończy się to, co trwa teraz. Transfery w kolejce działają po jednym.",
        "Do fronty": "Do kolejki",
        "Nabudúce sa nepýtať (dá sa zmeniť v Nastaveniach)": "Nie pytaj następnym razem (można zmienić w Ustawieniach)",
        "Posunúť vo fronte dopredu": "Przesuń w kolejce do przodu",
        "Posunúť vo fronte dozadu": "Przesuń w kolejce do tyłu",
        "Opýtať sa": "Zapytaj",
        "Zaradiť do fronty": "Dodaj do kolejki",
        "Spustiť hneď popri ňom": "Uruchom od razu obok niego",
        "Prenos vo fronte počká, kým skončí všetko, čo bežalo, keď ste ho zadali, a prenosy pred ním vo fronte. V okne Prenosy sa dá spustiť hneď alebo posunúť vo fronte.": "Transfer w kolejce czeka, aż skończy się wszystko, co trwało w chwili jego dodania, oraz transfery przed nim w kolejce. W oknie Transfery można go uruchomić od razu albo przesunąć w kolejce.",
        "Keď už beží iný prenos:": "Gdy inny transfer już trwa:",
        "Beží prenosov: %@": "Trwające transfery: %@",
        "Čaká vo fronte: %@": "W kolejce: %@",
        "Beží viac prenosov naraz: ktorý ukázať vo výpise a v riadku s priebehom": "Trwa kilka transferów naraz: który pokazać w wynikach i w wierszu postępu",
        "Rsync Commander ako nástroj pre AI (MCP)": "Rsync Commander jako narzędzie dla AI (MCP)",
        "Claude Desktop, Claude Code a ďalšie aplikácie s podporou MCP môžu Rsync Commander používať ako nástroj: prezrieť priečinky aj na serveri, porovnať ich, kopírovať s overením kontrolnými súčtami a povedať, ktorý prenos zlyhal a prečo. Pred každým krokom sa vás aplikácia opýta. Presun a zrkadlenie (mažú súbory) sú vypnuté, kým ich nepovolíte (--allow-changes). Heslá k serverom sa berú len z Kľúčenky.": "Claude Desktop, Claude Code i inne aplikacje obsługujące MCP mogą używać Rsync Commandera jako narzędzia: przeglądać foldery, także na serwerach, porównywać je, kopiować z weryfikacją sumami kontrolnymi i mówić, który transfer się nie powiódł i dlaczego. Aplikacja pyta przed każdym krokiem. Przenoszenie i odbicie lustrzane (usuwają pliki) są wyłączone, dopóki ich nie zezwolisz (--allow-changes). Hasła do serwerów są brane tylko z Pęku kluczy.",
        "Claude Desktop, Claude Code a ďalšie aplikácie s podporou MCP môžu Rsync Commander používať ako nástroj: prezrieť priečinky aj na serveri, porovnať ich, kopírovať s overením kontrolnými súčtami a povedať, ktorý prenos zlyhal a prečo. Pred každým krokom sa vás aplikácia opýta. Presun a zrkadlenie (mažú súbory) sú vypnuté, kým ich nepovolíte (--allow-changes). Heslá k serverom sa berú len z peňaženky systému.": "Claude Desktop, Claude Code i inne aplikacje obsługujące MCP mogą używać Rsync Commandera jako narzędzia: przeglądać foldery, także na serwerach, porównywać je, kopiować z weryfikacją sumami kontrolnymi i mówić, który transfer się nie powiódł i dlaczego. Aplikacja pyta przed każdym krokiem. Przenoszenie i odbicie lustrzane (usuwają pliki) są wyłączone, dopóki ich nie zezwolisz (--allow-changes). Hasła do serwerów są brane tylko z portfela systemu.",
        "Príklady: „Zálohuj priečinok Dokumenty na server zaloha:/data a over, že dorazil celý.“ · „Porovnaj ~/Projekty s kópiou na serveri a povedz, čo na nej chýba.“ · „Ktorý prenos dnes zlyhal a prečo?“ · „Nájdi v Stiahnutých všetky PDF faktúry.“": "Przykłady: „Zrób kopię folderu Dokumenty na serwerze backup:/data i sprawdź, czy dotarła cała.” · „Porównaj ~/Projekty z kopią na serwerze i powiedz, czego tam brakuje.” · „Który transfer dziś się nie powiódł i dlaczego?” · „Znajdź w Pobranych wszystkie faktury PDF.”",
        "Skopírovať príkaz pre Claude Code": "Kopiuj polecenie dla Claude Code",
        "Skopírovať nastavenie pre Claude Desktop": "Kopiuj ustawienia dla Claude Desktop",
        "Chýba Python 3 – nainštalujte ho (brew install python alebo xcode-select --install) a skúste znova.": "Brak Pythona 3 – zainstaluj go (brew install python lub xcode-select --install) i spróbuj ponownie.",
        "✓ Skopírované. Vložte príkaz do Terminálu (raz) a v Claude Code sa objavia nástroje Rsync Commandera.": "✓ Skopiowano. Wklej polecenie do Terminala (raz), a w Claude Code pojawią się narzędzia Rsync Commandera.",
        "✓ Skopírované. Vložte príkaz do terminálu (raz) a v Claude Code sa objavia nástroje Rsync Commandera.": "✓ Skopiowano. Wklej polecenie do terminala (raz), a w Claude Code pojawią się narzędzia Rsync Commandera.",
        "✓ Skopírované. V Claude Desktop: Nastavenia → Developer → Edit Config, vložte časť „rsync-commander“ do „mcpServers“ a Claude reštartujte.": "✓ Skopiowano. W Claude Desktop: Ustawienia → Developer → Edit Config, wklej część „rsync-commander” do „mcpServers” i uruchom Claude ponownie.",
        "Príkaz rscc sa nenašiel – nainštalujte balík rsync-commander-cli.": "Nie znaleziono polecenia rscc – zainstaluj pakiet rsync-commander-cli.",
        "„%@“ je medzi označenými viackrát (z rôznych priečinkov). Do jedného priečinka sa naraz preniesť nedajú – jedna by prepísala druhú. Označte len jednu z nich.": "„%@” jest zaznaczony kilka razy (z różnych folderów). Nie mogą trafić naraz do jednego folderu – jeden nadpisałby drugi. Zaznacz tylko jeden.",
        "Do zoznamu výsledkov sa kopírovať nedá": "Nie można kopiować do listy wyników",
        "Do zoznamu výsledkov sa vložiť nedá – otvorte priečinok": "Nie można wkleić do listy wyników – otwórz folder",
        "Duplicity (%@ skupín)": "Duplikaty (%@ grup)",
        "Hľadanie: %@": "Wyszukiwanie: %@",
        "Hromadné premenovanie funguje v priečinku": "Zmiana nazw wielu plików działa w folderze",
        "Položky v zozname výsledkov sú z rôznych priečinkov. Premenujte ich jednotlivo (F2), alebo otvorte ich priečinok.": "Elementy na liście wyników pochodzą z różnych folderów. Zmień ich nazwy pojedynczo (F2) lub otwórz ich folder.",
        "Stlačte ⌫ – vrátite sa do priečinka, z ktorého sa hľadalo.": "Naciśnij ⌫, aby wrócić do przeszukiwanego folderu.",
        "Stlačte Backspace – vrátite sa do priečinka, z ktorého sa hľadalo.": "Naciśnij Backspace, aby wrócić do przeszukiwanego folderu.",
        "V druhom paneli otvorte priečinok, kam sa má kopírovať.": "W drugim panelu otwórz folder docelowy.",
        "V zozname výsledkov sa priečinok vytvoriť nedá": "Na liście wyników nie można utworzyć folderu",
        "Viac položiek má rovnaký názov": "Kilka elementów ma tę samą nazwę",
        "Všetky do panela": "Wszystkie do panelu",
        "Všetky duplicity sa ukážu v paneli ako zoznam – dajú sa porovnať, kopírovať či mazať ako v priečinku. ⌫ sa vráti do priečinka.": "Wszystkie duplikaty pojawią się w panelu jako lista – można je porównać, kopiować lub usuwać jak w folderze. ⌫ wraca do folderu.",
        "Všetky duplicity sa ukážu v paneli ako zoznam – dajú sa porovnať, kopírovať či mazať ako v priečinku. Backspace sa vráti do priečinka.": "Wszystkie duplikaty pojawią się w panelu jako lista – można je porównać, kopiować lub usuwać jak w folderze. Backspace wraca do folderu.",
        "Všetky nájdené položky sa ukážu v paneli ako zoznam – dajú sa kopírovať, presúvať, mazať či premenovať ako v priečinku. ⌫ sa vráti do priečinka.": "Wszystkie znalezione elementy pojawią się w panelu jako lista – można je kopiować, przenosić, usuwać lub zmieniać nazwy jak w folderze. ⌫ wraca do folderu.",
        "Všetky nájdené položky sa ukážu v paneli ako zoznam – dajú sa kopírovať, presúvať, mazať či premenovať ako v priečinku. Backspace sa vráti do priečinka.": "Wszystkie znalezione elementy pojawią się w panelu jako lista – można je kopiować, przenosić, usuwać lub zmieniać nazwy jak w folderze. Backspace wraca do folderu.",
        "výsledky – ⌫ späť do priečinka": "wyniki – ⌫ powrót do folderu",
        "výsledky – Backspace späť do priečinka": "wyniki – Backspace powrót do folderu",
        "Zobraziť v paneli": "Pokaż w panelu",
        "Označte v zozname výsledkov súbory alebo priečinky, ktoré chcete %@.": "Zaznacz na liście wyników pliki lub foldery, które chcesz %@.",
        "Viac…": "Więcej…",
        "Menej": "Mniej",
        "AI neodpovedala v očakávanom tvare – skúste to opísať inak.": "AI nie odpowiedziała w oczekiwanej formie – spróbuj opisać to inaczej.",
        "Odošle sa:": "Zostanie wysłane:",
        "Skontrolujte, čo sa odošle, a kliknite na Odoslať.": "Sprawdź, co zostanie wysłane, i kliknij Wyślij.",
        "Vyplniť (AI)": "Wypełnij (AI)",
        "Odošle sa len táto veta do %@.": "Do %@ zostanie wysłane tylko to zdanie.",
        "Vyplnené – skontrolujte to.": "Wypełniono – sprawdź to.",
        "Opíšte, čo hľadáte – napr. fotky z leta 2024 väčšie ako 5 MB": "Opisz, czego szukasz – np. zdjęcia z lata 2024 większe niż 5 MB",
        "Opísať slovami, čo vynechať (AI)": "Opisz słowami, co pominąć (AI)",
        "Čo vynechať?": "Co pominąć?",
        "napr. bez node_modules, dočasných súborov a videí": "np. bez node_modules, plików tymczasowych i filmów",
        "AI nenavrhla žiadne masky.": "AI nie zaproponowała żadnych masek.",
        "Doplnené: %@": "Dodano: %@",
        "napr. každý pracovný deň o 22:00, nechať 5 verzií": "np. w każdy dzień roboczy o 22:00, zachować 5 wersji",
        "Slovami:": "Słowami:",
        "Vyplnené – skontrolujte čas a dni.": "Wypełniono – sprawdź godzinę i dni.",
        "Zhrnúť (AI)": "Podsumuj (AI)",
        "Zhrnutie porovnania": "Podsumowanie porównania",
        "Odošlú sa len cesty rozdielov (%@), nie obsah súborov, do %@.": "Do %2$@ zostaną wysłane tylko ścieżki różnic (%1$@), nie zawartość plików.",
        "Roztriediť priečinok (AI)": "Uporządkuj folder (AI)",
        "Roztriediť priečinok (AI)…": "Uporządkuj folder (AI)…",
        "Pokyny (nepovinné) – napr. faktúry podľa roku, fotky zvlášť": "Wskazówki (opcjonalnie) – np. faktury według roku, zdjęcia osobno",
        "Navrhnúť": "Zaproponuj",
        "Presunúť do": "Przenieś do",
        "V priečinku nie sú žiadne súbory.": "W folderze nie ma plików.",
        "Navrhnúť odošle len názvy týchto súborov (%@) do %@, nie ich obsah.": "Zaproponuj wysyła do %2$@ tylko nazwy tych plików (%1$@), nie ich zawartość.",
        "Priečinok má viac súborov – berie sa prvých %@.": "Folder ma więcej plików – brane jest pierwszych %@.",
        "Vrátiť späť": "Cofnij",
        "Presunúť označené": "Przenieś zaznaczone",
        "AI nenavrhla žiadne presuny.": "AI nie zaproponowała żadnych przeniesień.",
        "Návrh: %@ súborov do %@ priečinkov. Skontrolujte ho – stĺpec „Presunúť do“ sa dá upraviť, odznačené ostanú na mieste.": "Propozycja: %@ plików do %@ folderów. Sprawdź ją – kolumnę „Przenieś do” można edytować, odznaczone zostaną na miejscu.",
        "Presunuté: %@.": "Przeniesiono: %@.",
        "Kým je okno otvorené, dá sa to vrátiť späť.": "Dopóki okno jest otwarte, można to cofnąć.",
        "Nepresunuté: %@": "Nie przeniesiono: %@",
        "Vrátené späť.": "Cofnięto.",
        "Vrátené späť, okrem %@ súborov (na pôvodnom mieste je už iný súbor).": "Cofnięto, z wyjątkiem %@ plików (w pierwotnym miejscu jest już inny plik).",
        "Roztriediť sa dá priečinok na tomto počítači": "Uporządkować można tylko folder na tym komputerze",
        "Najprv zapnite AI s kľúčom": "Najpierw włącz AI z kluczem",
        "Roztriedenie navrhuje AI cez API. Nastavte ju v Nastavenia → AI s kľúčom.": "Uporządkowanie proponuje AI przez API. Skonfiguruj ją w Ustawienia → AI z kluczem.",
        "Spustí sa, keď skončia prenosy pred ním.": "Rozpocznie się, gdy zakończą się transfery przed nim.",
        "Spustiť znova": "Uruchom ponownie",
        "Druhý panel: ": "Drugi panel: ",
        "Cieľ:": "Cel:",
        "Vyskúšať spojenie": "Sprawdź połączenie",
        "✓ Spojenie funguje, do priečinka sa dá zapisovať.": "✓ Połączenie działa, do folderu można zapisywać.",
        "✗ Server odpovedá, ale priečinok neexistuje alebo sa doň nedá zapisovať.": "✗ Serwer odpowiada, ale folder nie istnieje lub nie można do niego zapisywać.",
        "Pripojenie zlyhalo (kód %@).": "Połączenie nie powiodło się (kod %@).",
        "✗ Disk %@ nie je pripojený.": "✗ Dysk %@ nie jest podłączony.",
        "✓ Priečinok existuje a dá sa doň zapisovať.": "✓ Folder istnieje i można do niego zapisywać.",
        "✗ Priečinok neexistuje alebo sa doň nedá zapisovať.": "✗ Folder nie istnieje lub nie można do niego zapisywać.",
        "Zvoľte ako cieľ priečinok na tomto Macu.": "Wybierz jako cel folder na tym Macu.",
        "Zvoľte ako cieľ priečinok na tomto počítači.": "Wybierz jako cel folder na tym komputerze.",
        "Vynechať z prenosu": "Pomiń w transferze",
        "\n[vynechané z prenosu: %@]\n": "\n[pominięte w transferze: %@]\n",
        "Naplánované prenosy": "Zaplanowane transfery",
        "Naplánované: „%@“ %@": "Zaplanowane: „%@” %@",
        "spolu %@": "razem %@",
        "Otvoriť okno Prenosy": "Otwórz okno Transfery",
        "Vymazať dokončené": "Wyczyść zakończone",
        "Cesta nesmie začínať pomlčkou: %@": "Ścieżka nie może zaczynać się od myślnika: %@",
        "Súbory s novým riadkom v názve sa na serveri nepočítajú: %@": "Pliki ze znakiem nowej linii w nazwie nie są sprawdzane na serwerze: %@",
        "Názov s novým riadkom sa nedá synchronizovať – skopírujte ho ručne.": "Nazwy ze znakiem nowej linii nie można zsynchronizować – skopiuj ją ręcznie.",
        "Na mieste sieťového disku %@ je teraz pripojený iný server – prenos sa nespustil.": "W miejscu dysku sieciowego %@ jest teraz podłączony inny serwer – transfer nie został uruchomiony.",
        "Na mieste sieťového disku %@ je teraz pripojený iný server – prenos sa zastavil.": "W miejscu dysku sieciowego %@ jest teraz podłączony inny serwer – transfer został zatrzymany.",
        "Sieťový disk %@ nie je pripojený – prenos sa nespustil, aby nič nezapísal na tento počítač.": "Dysk sieciowy %@ nie jest podłączony – transfer nie został uruchomiony, aby nic nie zapisać na tym komputerze.",
        "Sieťový disk %@ medzičasom zmizol – prenos sa zastavil, aby nič nezapísal na tento počítač.": "Dysk sieciowy %@ w międzyczasie zniknął – transfer został zatrzymany, aby nic nie zapisać na tym komputerze.",
        "Sieťové disky odpojené (%@) – znova ich pripojíte v ponuke Disky.": "Dyski sieciowe odłączone (%@) – podłączysz je ponownie w menu Dyski.",
        "Sieťový disk %@ sa odpojí po skončení prenosu.": "Dysk sieciowy %@ zostanie odłączony po zakończeniu transferu.",
        "Sieťový disk %@ sa nepodarilo odpojiť: %@": "Nie udało się odłączyć dysku sieciowego %@: %@",
        "Pripojiť znova: %@": "Podłącz ponownie: %@",
        "Pri odchode panela zo sieťového disku ponúknuť jeho vysunutie": "Proponuj wysunięcie dysku sieciowego, gdy panel go opuszcza",
        "Vysunúť sieťový disk „%@“?": "Wysunąć dysk sieciowy „%@”?",
        "Panel z neho odišiel a nepoužíva ho iný panel ani prenos.": "Panel go opuścił i nie używa go żaden inny panel ani transfer.",
        "Nechať pripojený": "Pozostaw podłączony",
        "Nepýtať sa": "Nie pytaj",
        "Appka musí v tom čase bežať (stačí ikona v oznamovacej oblasti). Kým je niečo naplánované, počítač neprejde do spánku sám od seba – obrazovka zhasnúť môže, zatvorenie veka notebooku ho však uspí. Keď spojenie so serverom zlyhá alebo disk nie je pripojený, appka to skúsi znova 3-krát po 5 minútach.": "Aplikacja musi wtedy działać (wystarczy ikona w zasobniku systemowym). Dopóki coś jest zaplanowane, komputer nie przejdzie sam w stan uśpienia – ekran może zgasnąć, ale zamknięcie klapy laptopa go uśpi. Gdy połączenie z serwerem zawiedzie lub dysk nie jest podłączony, aplikacja spróbuje ponownie 3 razy w odstępach 5 minut.",
        "Naplánovaný prenos": "Zaplanowany transfer",
        "Používatelia si potom môžu heslá k serverom ukladať do svojich peňaženiek (každý si to môže sám vypnúť).": "Użytkownicy będą mogli zapisywać hasła do serwerów w swoich portfelach (każdy może to sam wyłączyć).",
        "Povoliť uložené heslá na tomto počítači?": "Zezwolić na zapisane hasła na tym komputerze?",
        "Pre všetkých používateľov tohto počítača: povolené": "Dla wszystkich użytkowników tego komputera: dozwolone",
        "Pre všetkých používateľov tohto počítača: zakázané správcom": "Dla wszystkich użytkowników tego komputera: zabronione przez administratora",
        "Systém nedovolil zabrániť uspaniu – počítač môže zaspať skôr, než sa naplánovaný prenos spustí.": "System nie pozwolił zapobiec uśpieniu – komputer może zasnąć, zanim zaplanowany transfer się rozpocznie.",
        "Systém sa opýta na heslo správcu. Nastavenie sa zapíše do %@.": "System poprosi o hasło administratora. Ustawienie zostanie zapisane w %@.",
        "Ukladať heslá k serverom do peňaženky systému": "Zapisuj hasła do serwerów w portfelu systemowym",
        "Vypnuté: heslo k serveru sa nikdy neuloží ani nepoužije z peňaženky – appka sa pýta zakaždým. Vypnúť si to môže každý sám; zapnúť len vtedy, keď to správca počítača nezakázal.": "Wyłączone: hasło do serwera nigdy nie jest zapisywane ani używane z portfela – aplikacja pyta za każdym razem. Każdy może to wyłączyć sam; włączyć można tylko wtedy, gdy administrator komputera tego nie zabronił.",
        "Zakázať uložené heslá pre všetkých používateľov tohto počítača?": "Zabronić zapisanych haseł wszystkim użytkownikom tego komputera?",
        "Zmažú sa len heslá k serverom vo vašej peňaženke (API kľúče k AI ostanú). Ostatní používatelia tohto počítača majú vlastné peňaženky – svoje uložené heslá si musí každý zmazať sám. Nech ich zmažete alebo nie, kým je ukladanie vypnuté, appka ich nepoužije.": "Zostaną usunięte tylko hasła do serwerów w Twoim portfelu (klucze API do AI pozostaną). Pozostali użytkownicy tego komputera mają własne portfele – każdy musi usunąć swoje zapisane hasła sam. Niezależnie od tego, czy je usuniesz, dopóki zapisywanie jest wyłączone, aplikacja ich nie użyje.",
        "Zmeniť pre celý počítač…": "Zmień dla całego komputera…",
        "Žiadny používateľ tohto počítača si heslo k serveru neuloží ani nepoužije z peňaženky – appka sa bude pýtať zakaždým. Zrušiť to môže len správca.": "Żaden użytkownik tego komputera nie zapisze ani nie użyje hasła do serwera z portfela – aplikacja będzie pytać za każdym razem. Cofnąć to może tylko administrator.",
        "Zatvorením okna appku ukončiť (nebeží na pozadí)": "Zamknięcie okna kończy aplikację (bez działania w tle)",
        "Naplánované prenosy sa spúšťajú, len kým appka beží.": "Zaplanowane transfery uruchamiają się tylko, gdy aplikacja działa.",
        "Rsync Commander beží aj na pozadí": "Rsync Commander działa także w tle",
        "Po zatvorení okna appka nekončí – ostane ikona v menu lište vpravo hore, kde vidno aj priebeh prenosov. Na Macu s výrezom displeja môže byť ikona schovaná za výrezom, keď je v lište veľa ikon.": "Zamknięcie okna nie kończy aplikacji – zostaje ikona na pasku menu w prawym górnym rogu, która pokazuje też postęp transferów. Na Macu z wycięciem ekranu ikona może być schowana za wycięciem, gdy pasek jest pełny.",
        "Po zatvorení okna appka nekončí – ostane v Docku a priebeh prenosov ukazuje okno Prenosy.": "Zamknięcie okna nie kończy aplikacji – zostaje w Docku, a postęp pokazuje okno Transfery.",
        "Naplánované prenosy sa spúšťajú, len kým appka beží. Okno znova otvoríte opätovným spustením appky. Zmeniť sa to dá kedykoľvek v Nastavenia → Všeobecné.": "Zaplanowane transfery uruchamiają się tylko, gdy aplikacja działa. Okno otworzysz ponownie, uruchamiając aplikację jeszcze raz. Można to zmienić w dowolnej chwili w Ustawienia → Ogólne.",
        "Nechať bežať na pozadí": "Pozostaw w tle",
        "Ukončiť pri zatvorení okna": "Zakończ po zamknięciu okna",
        "Vzhľad": "Wygląd",
        "Súbory a prenosy": "Pliki i transfery",
        "Súbory": "Pliki",
        "Bezpečnosť": "Bezpieczeństwo",
        "Terminál": "Terminal",
        "Základ": "Podstawy",
        "Pri mazaní ponúkať aj „Prepísať a zmazať“": "Przy usuwaniu proponuj też „Nadpisz i usuń”",
        "Súbor sa pred zmazaním prepíše náhodnými dátami, takže ho bežné záchranné programy neobnovia. Určené pre USB kľúče a pamäťové karty; na SSD to nie je spoľahlivé.": "Plik przed usunięciem zostaje nadpisany losowymi danymi, więc zwykłe programy do odzyskiwania go nie przywrócą. Przeznaczone dla pendrive’ów i kart pamięci; na dysku SSD nie jest to niezawodne.",
    ]

    static func table(_ language: String) -> [String: String] {
        switch language {
        case "fr": return fr
        case "es": return es
        case "cs": return cs
        case "pl": return pl
        default: return en
        }
    }
}
