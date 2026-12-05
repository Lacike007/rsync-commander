// Anglické preklady. Kľúčom je slovenský zdrojový text, kde každá interpolácia je nahradená %@.
// V preklade sa dá poradie argumentov zmeniť zápisom %1$@, %2$@.
// Súbor generuje scripts/l10n/wrap.py z scripts/l10n/en.py – needitovať ručne.
enum Translations {
    static let en: [String: String] = [
        "prenos":
            "A transfer",
        "%@ prenosov":
            "%@ transfers",
        "Prebieha %@":
            "%@ in progress",
        "Ukončením sa prebiehajúce úlohy zrušia. Neskôr sa dajú spustiť znova a rsync naviaže tam, kde skončil.":
            "Quitting cancels the running jobs. You can start them again later and rsync will pick up where it left off.",
        "Ukončiť a zrušiť úlohy":
            "Quit and Cancel Jobs",
        "Nechať bežať":
            "Keep Running",
        "Neboli vybrané žiadne súbory.":
            "No files were selected.",
        "obsah priečinka „%@“":
            "the contents of “%@”",
        "%@ položiek":
            "%@ items",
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
        "Rsync zlyhal":
            "Rsync failed",
        "overujem…":
            "verifying…",
        "Otvoriť okno s panelmi…":
            "Open Commander Window…",
        "Žiadne úlohy":
            "No jobs",
        "Vymazať dokončené zo zoznamu":
            "Clear Finished Jobs",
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
            "Unlimited",
        "Zobraziť priebeh v Termináli":
            "Show Progress in Terminal",
        "Otvoriť log":
            "Open Log",
        "Ukázať cieľ vo Finderi":
            "Show Destination in Finder",
        "Zrušiť úlohu":
            "Cancel Job",
        "Odstrániť zo zoznamu":
            "Remove from List",
        "Podľa systému":
            "System Default",
        "Náhľad priebehu – Ctrl-C alebo zatvorenie okna prenos NEPRERUŠÍ (úlohu zrušíte z ikony v menu lište).":
            "Progress preview – Ctrl-C or closing this window does NOT stop the transfer (cancel the job from the menu bar icon).",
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
        "Úloha zlyhala":
            "Job failed",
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
        "Zmazať %@ položiek?":
            "Delete %@ items?",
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
            "Go up",
        "O úroveň vyššie (⌫)":
            "Go up one level (⌫)",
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
        "⚠︎ %@ rozdielov":
            "⚠︎ %@ differences",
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
        "\nOverenie: %@ rozdielov.\n":
            "\nVerification: %@ differences.\n",
        " – zdroj ostal nedotknutý":
            " – the source was left untouched",
        "Overenie našlo %@ rozdielov%@":
            "Verification found %@ differences%@",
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
        "Preniesť miesta z FileZilly?":
            "Import sites from FileZilla?",
        "Miesta typu SFTP sa pridajú do obľúbených aj s portom, používateľom, kľúčovým súborom a priečinkom. Miesta typu FTP rsync nepodporuje, tie sa preskočia. Vo FileZille sa nič nezmení.":
            "SFTP sites are added to Favorites together with their port, user, key file and folder. rsync does not support FTP sites, so those are skipped. Nothing changes in FileZilla.",
        "Preniesť aj uložené heslá do Kľúčenky macOS":
            "Also import saved passwords into the macOS Keychain",
        "Preniesť":
            "Import",
        "Pridané do obľúbených (%@): ":
            "Added to Favorites (%@): ",
        "Už v obľúbených, nastavenia aktualizované (%@): ":
            "Already in Favorites, settings updated (%@): ",
        "Heslá uložené do Kľúčenky: %@":
            "Passwords saved to the Keychain: %@",
        "Preskočené (%@): ":
            "Skipped (%@): ",
        "Prenos z FileZilly dokončený":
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
            "There is no folder here to measure",
        "filter: %@ z %@ položiek":
            "filter: %@ of %@ items",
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
            "Move Item Here",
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
        "%@ položiek z %@":
            "%@ items from %@",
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
        "Zmení sa %@ z %@ názvov.":
            "%@ of %@ names will change.",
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
            "Text in cursor:",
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
        "Vyberte zo zoznamu alebo napíšte vlastný znak (⌃⌘medzerník otvorí všetky emoji). Prázdne pole = pôvodná ikona.":
            "Pick from the list or type your own character (⌃⌘Space opens all emoji). Empty = the default icon.",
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
    ]
}
