<img src="docs/icon.png" width="128" align="right" alt="">

# Rsync Commander

Dwupanelowy menedżer plików (w stylu Total Commandera) zbudowany na `rsync`, dla **macOS**
(z integracją z menu kontekstowym Findera i postępem na pasku menu), **[Linuxa](#linux-kde-i-inne-środowiska)**
i **[Windows](#windows)**.

**[English](README.md)** · **[Slovensky](README.sk.md)** · **[Čeština](README.cs.md)** · **[Français](README.fr.md)** · **[Español](README.es.md)** · Polski

**❓ [Poradnik](docs/HOWTO.md)** (po angielsku) – receptury krok po kroku: kopiowanie na dysk zewnętrzny,
bezpieczne przenoszenie, kopie lustrzane, weryfikacja, SSH, ulubione, rozwiązywanie problemów. Ten sam poradnik
otwiera się przyciskiem **?** w oknie aplikacji.

![Rsync Commander: dwa panele, pięć zdjęć zaznaczonych do kopii zapasowej](docs/screenshots/en/main.png)
<sub>Linux (KDE), ciemny motyw; okna na macOS i Windows mają taki sam układ.</sub>

**Nowości w 3.1:** **Nadpisz i usuń** (z uczciwą poradą dla każdego dysku), pełna dwupanelowa wersja terminalowa
(`rscc ui`), **zaplanowane transfery i kopie zapasowe**, **bezpieczeństwo dysków sieciowych** (nic nie ląduje na dysku
lokalnym, gdy udział zniknie), więcej **AI** (Copilot, sortowanie folderu, MCP) i Ustawienia w sześciu kartach.
[Informacje o wydaniu](https://github.com/Lacike007/rsync-commander/releases/latest)

**W następnej wersji:** transfer **serwer do serwera**, **wymazywanie całego pendrive'a lub karty pamięci**,
**menu AI** z opcją „co zrobić z zaznaczonymi elementami”, **zamiana mowy na tekst** z lokalnym whisperem (menedżer modeli w
Ustawienia → AI) i **listy w panelu** (Otwórz listę plików).

- kopiowanie, przenoszenie, kopia lustrzana (`--delete`) i weryfikacja sum kontrolnych
- pyta przed nadpisaniem: wypisuje pliki, które już istnieją w miejscu docelowym i się różnią, z rozmiarami po obu stronach
- limit prędkości, który można zmienić w trakcie transferu
- pauza, anulowanie i wznawianie przerwanych transferów
- postęp w oknie (linia stanu i zwijany panel z wyjściem rsync), w oknie Transfery, na pasku menu, na ikonie w Docku i opcjonalnie w Terminalu
- tworzenie, zmiana nazwy i usuwanie folderów bezpośrednio w panelach; edytowalne ulubione
- **Nadpisz i usuń** (`F8`): pliki są nadpisywane przed usunięciem – niezawodnie na pendrive'ach, kartach pamięci i dyskach twardych; na SSD, systemach plików copy-on-write, dyskach sieciowych i folderach w chmurze aplikacja uczciwie mówi, że niczego nie gwarantuje. Zobacz [Nadpisz i usuń](docs/HOWTO.md#overwrite-and-delete)
- porównanie folderów z podglądem: dla każdego pliku wybierasz, czy i w którą stronę jest przesyłany
- zapisane zadania (np. regularna kopia zapasowa jednym kliknięciem), opcjonalna kolejka transferów
- schowek jak w Finderze (`⌘C`, `⌘V`, `⌥⌘V`), przeciąganie między panelami oraz z/do Findera
- karty w panelach, historia wstecz/dalej, szybki filtr, rozmiary folderów, wyszukiwanie plików, grupowa zmiana nazw, Terminal lub SSH w otwartym folderze
- interfejs po angielsku, słowacku, czesku, francusku, hiszpańsku i polsku, przełączany w trakcie działania
- jasny i ciemny motyw lub zgodny z systemem; motyw Norton / Volkov Commander (niebieskie panele, żółte nagłówki, podwójna ramka) i własne kolory
- otwieranie plików w domyślnych aplikacjach, podgląd klawiszem Spacja (Quick Look), edycja w edytorze klawiszem F4 – także plików na serwerze
- serwery przez SSH: przeglądanie w panelu, wysyłanie i pobieranie, pliki kluczy, hasła w Pęku kluczy macOS, import witryn z FileZilli; udziały sieciowe SMB/AFP/NFS
- **serwer do serwera:** serwer A w jednym panelu, serwer B w drugim, `F5` – rsync działa na A i wysyła prosto do B (z przypiętym kluczem hosta B) albo przez ten komputer, gdy A nie sięga do B. Zobacz [Transfer z jednego serwera na drugi](docs/HOWTO.md#transfer-from-one-server-to-another)
- opcjonalnie bez ikony na pasku menu – jako zwykła aplikacja w Docku
- **Narzędzia:** porównywanie folderów i plików, wyszukiwanie plików i duplikatów, grupowa zmiana nazw, zmiana daty i atrybutów,
  sumy kontrolne (SHA-256, SHA-1, MD5, SHA-512, CRC32), rozmiary folderów i to, co zajmuje miejsce – także na serwerach przez SSH
- **Zaplanowane transfery i kopie zapasowe:** za 10 minut, o określonej godzinie, codziennie, w wybrane dni tygodnia lub co N godzin;
  jedna aktualna kopia, stare wersje odkładane osobno albo kopie z datą (twarde dowiązania, zachowanie ostatnich N); ponawianie,
  gdy serwera lub dysku nie ma, komputer nie zasypia. Zobacz [Zaplanowane transfery](docs/HOWTO.md#scheduled-transfers-and-backups)
- **Dla urządzeń sieciowych:** konsola szeregowa przez kabel USB oraz wysyłanie i pobieranie przez TFTP (firmware, konfiguracje)
- **Wymaż cały pendrive lub kartę pamięci:** każdy sektor nadpisany zerami, potem nowa partycja exFAT/FAT32; oferowane są tylko pendrive'y i karty, nigdy dyski wewnętrzne ani kopii zapasowych (menu Narzędzia; `rscc wipe-device`)
- **Listy w panelu:** wyniki wyszukiwania, duplikaty, różnice z porównania folderów lub tekstowa lista ścieżek (menu Panel na macOS, Plik na Linuxie i Windows → *Otwórz listę plików…*) pokazane jako panel, z którego można kopiować, przenosić i usuwać
- **AI** (własne menu na pasku menu): zapytaj Claude, ChatGPT lub Gemini o zaznaczone pliki, otwórz agenta AI (Claude Code, Gemini CLI, Codex)
  w folderze albo użyj własnego klucza API, by dostawać odpowiedzi w samej aplikacji – w tym „co zrobić z zaznaczonymi elementami” (AI proponuje
  bezpieczne kroki, takie jak ZIP, PDF, nowy folder; nic się nie uruchomi, zanim tego nie sprawdzisz); zamiana mowy na tekst z lokalnie zainstalowanym whisperem (modele są pobierane i zarządzane w Ustawienia → AI → Transkrypcja mowy); Claude Desktop i Claude Code mogą używać
  Rsync Commandera jako narzędzia przez MCP (`rscc mcp`: „zrób kopię Dokumentów na serwerze i zweryfikuj ją”, „który transfer
  dziś się nie udał i dlaczego?”)
- **W terminalu:** `rscc` (pakiet `rsync-commander-cli` na serwerach Linuxa) – kopiowanie, przenoszenie, kopia lustrzana i weryfikacja ze
  skryptu lub crona, z tym samym silnikiem, ulubionymi i hasłami co okno, np. `rscc copy ~/Photos +backup`;
  `rscc rm` usuwa do Kosza, trwale lub z nadpisaniem; `rscc ui` otwiera dwa panele jak mc (kolejka, archiwa jako foldery, porównanie, grupowa zmiana nazw, duplikaty).
  Zobacz [Terminal i skrypty](docs/HOWTO.md#terminal-and-scripts-rscc) oraz `man rscc`

| | |
|---|---|
| ![Menu Narzędzia](docs/screenshots/en/tools.png) | ![Porównanie folderów](docs/screenshots/en/compare.png) |
| **Menu Narzędzia** | **Porównanie folderów** – wybierz kierunek dla każdego pliku |
| ![Co zajmuje miejsce](docs/screenshots/en/space.png) | ![Znajdź duplikaty](docs/screenshots/en/duplicates.png) |
| **Co zajmuje miejsce** | **Znajdź duplikaty** według zawartości |
| ![rscc ui – dwa panele w terminalu](docs/screenshots/en/terminal-panes.png) | ![polecenia rscc w terminalu](docs/screenshots/en/terminal-commands.png) |
| **`rscc ui`** – dwa panele w terminalu, także przez ssh | **`rscc`** w skryptach i cronie – kopiowanie i weryfikacja sum kontrolnych |

![Konsola szeregowa](docs/screenshots/en/serial.png)

## Wymagania

| Co | Potrzebne | Uwaga |
|---|---|---|
| macOS | 13 lub nowszy, Apple Silicon lub Intel | |
| rsync na Macu | **nic nie trzeba instalować** – aplikacja działa z `openrsync` wbudowanym w macOS | ograniczone: postęp jest tylko szacunkowy, a ścieżki na serwerze ze spacjami lub znakami specjalnymi są odrzucane |
| rsync 3.1 lub nowszy | **zalecany** (`brew install rsync`) | aplikacja proponuje instalację przy pierwszym uruchomieniu, zobacz [Instalacja rsync](#instalacja-rsync) |
| Homebrew | tylko do instalacji nowszego rsync | przycisk *Zainstaluj* doinstaluje go, jeśli go brakuje |
| Archiwa | **nic nie trzeba instalować** – wbudowany w macOS `tar` czyta zip, tar (gz, bz2, xz, zst), 7z, rar, cab, lha, cpio, xar, deb, rpm | `arj` oraz pliki 7z / rar, których tar nie czyta, wymagają 7-Zip (`brew install sevenzip`) |
| Narzędzia opcjonalne | whisper.cpp i ffmpeg (zamiana mowy na tekst), LibreOffice (dokumenty do PDF), 7-Zip | używane tylko, gdy są zainstalowane; **Narzędzia pomocnicze…** wypisuje je z poleceniem instalacji |
| Dla serwerów | dostęp SSH do serwera i `rsync` zainstalowany **na serwerze** | rozmiary folderów, wyszukiwanie i grupowa zmiana nazw używają też standardowych `du`, `find`, `mv` i `stat` serwera |
| Do budowania ze źródeł | Command Line Tools (`xcode-select --install`) | pełny Xcode nie jest wymagany |

Nic więcej nie jest potrzebne – aplikacja sama niczego nie instaluje. **Narzędzia pomocnicze…** w menu aplikacji
(i w Ustawieniach) pokazują, które z tych narzędzi są zainstalowane i jak dodać brakujące; otwierają się
same przy pierwszym uruchomieniu, jeśli brakuje czegoś zalecanego.

## Instalacja

### Jedno polecenie (macOS i Linux)

```sh
curl -fsSL https://raw.githubusercontent.com/Lacike007/rsync-commander/main/scripts/get.sh | sh
```

Na Macu pobiera aplikację z najnowszego wydania, weryfikuje jej SHA-256 i umieszcza ją w
Programach (pobrana przez curl nie ma flagi kwarantanny, więc otwiera się bez blokady). Na
Linuxie z apt (Ubuntu, Debian, KDE neon, Mint) dodaje podpisane repozytorium i instaluje pakiet
– późniejsze wersje przychodzą z aktualizacjami systemu. Na Fedorze, RHEL (dnf/yum), openSUSE (zypper) i Arch Linuxie
(pacman) instaluje zależności menedżerem pakietów, a aplikację z tar.gz do
`~/.local` (uruchom jako zwykły użytkownik; sudo zapyta o hasło). Pobrane pliki są sprawdzane względem
podpisanego manifestu wydania (Ed25519; klucz publiczny jest wewnątrz skryptu, nie w wydaniu). Potrzebny jest
OpenSSL 3 (na Macu `brew install openssl@3`) lub python3; jeśli nie ma żadnego z nich, instalator zatrzymuje się
zamiast kontynuować po cichu – uruchom go ponownie z `RSC_GET_UNVERIFIED=1`, aby zaakceptować samo SHA-256
z wydania. Jeśli chcesz, przeczytaj najpierw skrypt:
[`scripts/get.sh`](scripts/get.sh).

### Gotowa aplikacja

1. Pobierz `RsyncCommander.zip` z [najnowszego wydania](https://github.com/Lacike007/rsync-commander/releases/latest)
   i rozpakuj. Aplikacja działa na Apple Silicon i Intel, macOS 13 lub nowszy.
   Od wersji 2.4 każde wydanie podaje w notatkach sumę kontrolną SHA-256 pliku zip
   (oraz jako `RsyncCommander.zip.sha256`); porównaj ją z `shasum -a 256 RsyncCommander.zip`.
2. Przenieś `Rsync Commander.app` do folderu Programy. Niektóre wcześniejsze wersje były
   instalowane pod inną nazwą aplikacji; przy aktualizacji usuń starszą kopię.
   Ustawienia, ulubione, logi i zapisane hasła są przejmowane przy pierwszym uruchomieniu.
3. Aplikacja nie jest podpisana certyfikatem Apple, więc macOS blokuje ją przy pierwszym uruchomieniu.
   Zezwól na nią w Ustawienia systemowe → Prywatność i ochrona → *Otwórz mimo to* lub uruchom:
   ```sh
   xattr -dr com.apple.quarantine "/Applications/Rsync Commander.app"
   ```
4. Uruchom ją. Pozycje menu kontekstowego Findera rejestrują się same (czasem dopiero po
   `killall Finder`).

### Ze źródeł

Potrzebujesz macOS 13 lub nowszego i Command Line Tools (`xcode-select --install`). Pełny Xcode
nie jest wymagany.

```sh
git clone https://github.com/Lacike007/rsync-commander.git
cd rsync-commander
./scripts/build.sh install
```

Skrypt buduje aplikację, instaluje ją w `~/Applications/Rsync Commander.app`, rejestruje
pozycje menu kontekstowego Findera i uruchamia ją. macOS prosi o pozwolenie przy pierwszym
dostępie aplikacji do chronionych folderów (Dokumenty, dyski zewnętrzne).

## Instalacja rsync

macOS dostarcza tylko `openrsync`, który nie potrafi podawać ogólnego postępu (`--info=progress2`). Aplikacja
z nim działa, ale procent jest tylko szacunkiem opartym na liczbie plików i nie ma
czasu do końca. Zalecany jest rsync 3.1 lub nowszy.

**Jedno kliknięcie:** jeśli aplikacja nie znajdzie nowoczesnego rsync, proponuje przycisk *Zainstaluj* przy
otwarciu okna. To samo jest w menu ikony na pasku menu (*Zainstaluj nowszy rsync…*). Otwiera się okno
Terminala i uruchamia instalację – jeśli brakuje też Homebrew, jest instalowany jako pierwszy
(poprosi o hasło do Maca).

**Ręcznie:**

1. Zainstaluj [Homebrew](https://brew.sh), jeśli go nie masz:
   ```sh
   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
   ```
2. Zainstaluj rsync:
   ```sh
   brew install rsync
   ```
3. Wróć do aplikacji – sama znajdzie nowy rsync (szuka w `/opt/homebrew/bin` i
   `/usr/local/bin`).

Aby użyć rsync z własnej lokalizacji:

```sh
defaults write local.rsynccommander rsyncPath /path/to/rsync
```

## Użycie

Okno otwiera się zaraz po uruchomieniu aplikacji; po zamknięciu otwórz je ponownie z ikony na pasku menu. Albo z Findera: zaznacz pliki lub foldery → kliknij prawym przyciskiem
→ **Usługi** → *Rsync: Kopiuj do… / Przenieś do… / Lustrzana kopia do… / Weryfikuj względem…*. Folder
z zaznaczonymi elementami otwiera się w lewym panelu.

**Aktywny panel** (ten, w który kliknięto ostatnio; jego ścieżka jest pogrubiona) jest źródłem, **drugi panel** jest miejscem docelowym. Strzałka
na przyciskach pokazuje kierunek.

| Akcja | Co robi |
| --- | --- |
| Kopiuj | kopiuje zaznaczone elementy do drugiego panelu; niczego nie usuwa w miejscu docelowym |
| Przenieś | kopiuje, potem usuwa ze źródła (przy włączonej weryfikacji dopiero po jej powodzeniu) |
| Lustrzana kopia | robi z miejsca docelowego dokładną kopię źródła – **usuwa** tam nadmiarowe pliki |
| Weryfikuj | niczego nie kopiuje; porównuje sumy kontrolne i wypisuje różnice |
| Nowy folder | tworzy folder w aktywnym panelu (`a/b/c` tworzy zagnieżdżone foldery) |
| Zmień nazwę | zmienia nazwę zaznaczonego elementu w aktywnym panelu |
| Usuń | przenosi zaznaczone elementy do Kosza lub usuwa je trwale, razem z folderami |

Bez zaznaczenia Lustrzana kopia i Weryfikuj działają na całych folderach: zawartość aktywnego panelu
względem zawartości drugiego. Z zaznaczeniem – tylko na zaznaczonych elementach.

| Klawisz | |
| --- | --- |
| `Tab` | przełącz panel |
| `Enter`, dwukrotne kliknięcie, `⌘O` | otwórz folder; otwórz plik w domyślnej aplikacji |
| `Spacja` lub `⌘Y` | podgląd Quick Look, jak w Finderze |
| `⌫` lub `Enter` w wierszu `..` | jeden poziom wyżej |
| `⌘[` / `⌘]` | poprzedni / następny folder (historia) |
| `⌘C`, `⌘V`, `⌥⌘V` | kopiuj do schowka, wklej, przenieś tutaj |
| `⌘F` | filtruj nazwy w panelu (`Esc` czyści filtr) |
| `⌥⌘I` | oblicz rozmiary folderów |
| `⇧⌘.` | pokaż lub ukryj ukryte pliki (także pole wyboru *Ukryte pliki*) |
| `⌘T`, `⌘W`, `⌃Tab` | nowa karta, zamknij kartę, następna karta |
| `⌘D` | porównaj foldery w panelach |
| `⇧⌘F` | znajdź pliki |
| `⇧⌘R` | grupowa zmiana nazw zaznaczenia |
| `⌥⌘T` | Terminal (SSH na serwerze) w otwartym folderze |
| `⌘S` | zapisz transfer jako zadanie |
| `F5` / `F6` | kopiuj / przenieś |
| `F4` | edytuj plik w edytorze (także bezpośrednio na serwerze) |
| `F2` lub `⇧F6` | zmień nazwę |
| `F7` lub `⇧⌘N` | nowy folder |
| `F8` lub `⌘⌫` | usuń |
| `⌘R` | odśwież |
| pisanie | przejście do nazwy |

Panel odświeża się sam, gdy inna aplikacja zapisze, zmieni nazwę lub usunie coś w pokazywanym folderze
(na przykład zakończone pobieranie); zaznaczenie i pozycja przewijania pozostają. Działa to
dla folderów lokalnych; panele pokazujące serwer lub archiwum odświeża się klawiszami `⌘R`.

**Ulubione:** kliknij folder prawym przyciskiem → *Dodaj do Ulubionych* lub *Usuń z Ulubionych*; jeśli
folder już tam jest, menu to zaznacza. Kliknięcie prawym przyciskiem w puste miejsce dotyczy folderu
aktualnie otwartego w panelu. Przycisk folderu na lewo od ścieżki otwiera listę
ulubionych, zamontowanych woluminów i ostatnich miejsc docelowych; można tam też przywrócić domyślną listę
i w *Edytuj ulubione…* zmienić nazwę, ścieżkę elementu oraz, dla serwera, jego
adres, użytkownika, port i plik klucza. Menu kontekstowe zawiera też Zmień nazwę, Usuń i Nowy folder.

**Język:** interfejs jest dostępny po angielsku, słowacku, czesku, francusku, hiszpańsku i polsku. Domyślnie podąża za językiem
systemu; przełączysz go w menu ikony na pasku menu lub w menu aplikacji →
*Jazyk / Language*.

Pod panelami są opcje rsync: weryfikacja po transferze, próba bez zmian (dry run), limit prędkości, tryb
archiwum, kompresja, wzorce wykluczeń, własne argumenty i podgląd polecenia.

Podczas transferu ikona na pasku menu pokazuje procent i prędkość. Jej menu pozwala wstrzymać
lub anulować każde zadanie, zmienić jego limit prędkości albo otworzyć okno Terminala z postępem.

### Dobrze wiedzieć

- **Zmiana limitu prędkości w trakcie transferu** przerywa go i od razu wznawia z
  nowym limitem (rsync nie potrafi inaczej). Dzięki `--partial` kontynuuje
  przesyłany plik.
- **Okno Terminala to tylko podgląd logu.** Jego zamknięcie nie zatrzymuje transferu.
- **Weryfikacja** zgłasza, czego brakuje lub co się różni w miejscu docelowym. Pliki
  nadmiarowe w miejscu docelowym są pokazywane tylko przy kopii lustrzanej.
- **Serwery:** przycisk sieci nad panelem łączy z serwerem przez SSH (lub montuje
  udział SMB/AFP/NFS). Możesz przeglądać serwer, wysyłać na niego, pobierać z niego i trzymać go
  w Ulubionych. Musi mieć zainstalowany rsync i zezwalać na dostęp SSH – hosting tylko z
  SFTP/FTP i bez powłoki nie działa. Kroki są w
  [poradniku](docs/HOWTO.md#connect-to-a-server-ssh--sftp).
- **Archiwa** otwierają się jak foldery (Enter lub dwukrotne kliknięcie na zip, tar.gz, 7z, rar …). Są
  tylko do odczytu: przeglądanie, otwieranie plików i kopiowanie elementów na zewnątrz przez F5, przeciąganie lub ⌘C/⌘V. Zobacz
  [poradnik](docs/HOWTO.md#open-an-archive-like-a-folder).
- **Znajdź pliki** (`⇧⌘F`) szuka według nazwy i, opcjonalnie, tekstu wewnątrz plików.
- **Języki**: słowacki, angielski, francuski, hiszpański, czeski i polski (ostatnie cztery przetłumaczone przez AI).
- **AI** (`⌥⌘J`): zaznaczone pliki do Claude, ChatGPT lub Gemini z gotowym lub własnym pytaniem (bez klucza,
  aplikacja sama niczego nie wysyła) oraz agent AI (Claude Code, Gemini CLI, Codex) w Terminalu w folderze; Ustawienia → AI → Podstawy.
  Z własnym kluczem API (Claude, OpenAI, Gemini) lub własnym serwerem (Ollama, LM Studio) AI odpowiada w samej
  aplikacji i podpowiada nazwy plików według zawartości w Zmień nazwy grupowo; domyślnie wyłączone, Ustawienia → AI → AI z kluczem.
- **TFTP** (Narzędzia): wyślij firmware lub konfigurację na switch, router itp. albo pobierz z niego plik.
- **Konsola szeregowa** (Narzędzia): sama znajduje kabel konsoli USB i prędkość linii i otwiera konsolę switcha lub routera w Twoim terminalu (PuTTY na Windows).
- **Data i atrybuty** (`⌥⌘A`): data modyfikacji (także z EXIF zdjęcia), tylko do odczytu, ukryty, wykonywalny – zbiorczo.
- **Co zajmuje miejsce** (`⌥⌘U`): największe elementy folderu, także na serwerze; wejście głębiej, pokazanie w panelu, przeniesienie do Kosza.
- **Znajdź duplikaty** (`⌥⇧⌘F`): pliki o identycznej zawartości (SHA-256), oznacz kopie i przenieś je do Kosza.
- **Porównaj pliki** (`⌥⌘D`): dwa pliki tekstowe linia po linii w kolorze, pliki binarne bajt po bajcie.
- **Sumy kontrolne** (`⌥⌘K`): SHA-256, SHA-1, MD5, SHA-512, CRC32, porównanie z sumą ze schowka,
  weryfikacja z `SHA256SUMS`, także na serwerach; sprawdzenie pliku w VirusTotal według jego sumy (plik nie jest wysyłany).
- **Przenieś** usuwa też pliki `.DS_Store` w źródle (gdy ich wykluczanie jest włączone), aby nie
  zostawały pozornie puste foldery.
- Jeśli pozycje nie pojawiają się w menu Findera: Ustawienia systemowe → Klawiatura → Skróty
  klawiszowe → Usługi → Pliki i foldery, lub uruchom `killall Finder`.
- Logi są w `~/Library/Logs/RsyncCommander/`.

## Bezpieczeństwo

- **Wersja terminalowa (`rscc`, `rscc ui`):** nazwy plików, ścieżki i komunikaty z serwera, archiwum lub silnika
  są pokazywane jako zwykły tekst – znaki sterujące i znaki odwracające kierunek tekstu (przez które
  `invoice\u202Efdp.exe` mogłoby wyglądać jak `invoiceexe.pdf`) są zapisywane jako `\xNN` / `\uNNNN`, nigdy nie trafiają do terminala
  i nigdy nie są interpretowane jako znaczniki Rich/Textual. W panelach hasło ssh jest pobierane w oknie dialogowym: `rscc --askpass`
  łączy się z panelami przez 127.0.0.1 z losowym jednorazowym tokenem, który znają tylko procesy uruchomione przez panele;
  nic nie trafia na dysk ani do terminala. Uruchomiony jako root, `rscc` nie czyta ani nie zapisuje skompilowanych plików Pythona.
- **Nadpisz i usuń:** okno usuwania może nadpisać plik losowymi danymi przed usunięciem, aby
  zwykłe narzędzia do odzyskiwania nie mogły go przywrócić. Działa na pendrive'ach, kartach pamięci i dyskach HDD (odczytu kości
  w laboratorium nie da się w pełni wykluczyć na pamięci flash). Niczego nie gwarantuje na SSD, systemach plików copy-on-write
  (APFS, btrfs, ZFS), migawkach, dyskach sieciowych i folderach synchronizowanych z chmurą, a aplikacja mówi o tym przed
  rozpoczęciem. Dla takich dysków od początku używaj szyfrowania dysku (FileVault, LUKS, BitLocker). Dowiązania symboliczne
  nigdy nie są śledzone, a pliki na serwerach nigdy nie są ruszane. Można to wyłączyć w Ustawieniach; `rscc rm --overwrite` robi to samo w terminalu.
- **Wymazywanie całego pendrive'a lub karty:** oferowane są tylko zewnętrzne pendrive'y i karty pamięci do 2 TB – nigdy dysk
  wewnętrzny, systemowy ani z kopiami zapasowymi, partycja, nośnik live ani dysk talerzowy. Tuż przed zapisem aplikacja sprawdza
  urządzenie ponownie (numer seryjny, rozmiar, model, partycje); potwierdzasz małym działaniem arytmetycznym po zobaczeniu całego wiersza
  urządzenia, a wiersz poleceń (`--yes`) musi dokładnie wskazać, które urządzenie jest wymazywane.
- **Serwer do serwera:** gdy serwer A nie może zalogować się do B, aplikacja tworzy klucz na A i dodaje jego część publiczną do
  `authorized_keys` na B z opcją `restrict` (bez terminala, bez przekierowań). Nie ogranicza to tego, co można uruchomić na
  B, więc używaj tego tylko wtedy, gdy ufasz A tak samo jak B – w przeciwnym razie przesyłaj przez ten komputer. Klucz hosta B nigdy nie jest
  akceptowany w ciemno (A dostaje klucz, który zna już Twój komputer), a *Cofnij dostęp między serwerami…* usuwa klucz.
- **Zamiana mowy na tekst:** dźwięk nigdy nie opuszcza komputera. Modele są pobierane tylko z oficjalnego
  źródła whisper.cpp i przed użyciem weryfikowane po rozmiarze i SHA-256; usuwać można tylko modele w własnym folderze aplikacji.
- **Zapisane hasła do serwerów:** `rscc` używa portfela systemowego tylko na komputerze z pulpitem. Przez ssh i na
  serwerze bez pulpitu hasło nigdy nie jest odczytywane z portfela ani w nim zapisywane – jest pytane za każdym razem i zapominane.
  W **Ustawieniach** każdy użytkownik może wyłączyć dla siebie zapisane hasła; **dla całego komputera** można je
  zabronić lub ponownie zezwolić tylko za pomocą hasła administratora (macOS pyta we własnym oknie, Linux przez
  polkit, Windows przez UAC; na serwerze `sudo rscc policy saved-passwords off`). To zapisuje
  `/etc/rsync-commander/policy.conf` (Windows `C:\ProgramData\Rsync Commander\policy.conf`, odczyt dla wszystkich,
  zapis tylko dla administratorów) i dotyczy `rscc`, okna aplikacji i jej silnika. Przy wyłączaniu
  aplikacja proponuje usunięcie już zapisanych haseł – tylko z Twojego portfela; inni użytkownicy komputera mają
  własne portfele i usuwają swoje sami (gdy jest zabronione, nie są używane). Klucze API do AI nie
  są dotknięte. Na serwerach używaj kluczy ssh.
- **Zaplanowane kopie zapasowe:** czyszczenie migawek usuwa tylko foldery nazwane tak jak te tworzone przez aplikację
  (`2026-12-12_1500`) i tylko te, które sama zapisała; folder wersji (`_verzie`) i dowiązanie do migawki
  akceptują tylko bezpieczne nazwy względne, sprawdzane ponownie przez silnik. Duplikaty są usuwane dopiero po
  ponownym sprawdzeniu każdego pliku (ten sam plik, niezmieniona zawartość, kopia pozostaje). Zmiana nazw wielu elementów nigdy nie nadpisuje innego
  pliku, także gdy zmienia się tylko wielkość liter.
- **Używaj rsync 3.1 lub nowszego** (`brew install rsync`). Wbudowany w macOS rsync przekazuje
  ścieżkę na serwerze do powłoki, więc nazwa pliku ze znakami specjalnymi mogłaby zostać wykonana
  jako polecenie na serwerze. Z nowszym rsync aplikacja dlatego wysyła nazwy z zabezpieczeniem
  (`-s`), a z wbudowanym rsync odmawia pracy ze ścieżkami serwera zawierającymi
  spacje lub znaki specjalne.
- **Hasła** do serwerów są przechowywane tylko w Pęku kluczy macOS i tylko jeśli zaznaczysz
  pole. Zapisane hasło jest używane tylko dla dokładnie tego zapytania, które ssh buduje dla danego serwera; przy
  każdym innym pytaniu serwera aplikacja zawsze pyta Ciebie. Haseł do kluczy aplikacja nigdy
  nie przechowuje.
- **Zapisane hasło jest wydawane tylko ssh uruchomionemu przez samą aplikację.** Dla każdego
  połączenia działająca aplikacja tworzy jednorazowy klucz ważny dwie minuty, który
  wydaje hasło raz. Uruchomienie binarki aplikacji z `--askpass` z innego miejsca nie dostaje
  nic z Pęku kluczy. (Żadna aplikacja nie może w pełni chronić przed innym programem, który już
  działa na Twoim koncie: taki program może np. podać aplikacji własne ssh przez
  `-e` w Dodatkowych opcjach lub `ProxyCommand` w `~/.ssh/config`, a to ssh jest wtedy
  ssh samej aplikacji. Jeśli to Cię niepokoi, włącz potwierdzenie Touch ID opisane niżej lub użyj klucza.)
- **O hasło może pytać tylko ssh uruchomione przez samą aplikację**: aplikacja sprawdza, że
  pytający proces jest jej własnym potomkiem, więc klucz skopiowany z innego procesu jest bezużyteczny.
  W Ustawieniach możesz też wymagać **Touch ID lub hasła do Maca** przed każdym użyciem
  zapisanego hasła. Najbezpieczniejszym sposobem logowania jest nadal klucz SSH zamiast hasła.
- **Klucz hosta serwera** jest weryfikowany jak w zwykłym ssh; dla nieznanego serwera aplikacja pyta.
- **Klucze API do AI** (Ustawienia → AI → AI z kluczem) są przechowywane w Pęku kluczy (Linux: systemowy pęk kluczy przez
  `secret-tool`, Windows: Menedżer poświadczeń), nigdy w pliku ustawień. Pliki trafiają do usługi AI
  dopiero po kliknięciu Wyślij, a okno najpierw pokazuje, które pliki dokąd trafiają. Własny serwer AI musi
  być `https://`; zwykłe `http://` jest akceptowane tylko dla tego komputera i adresów sieci prywatnych, więc
  ani klucz, ani pliki nie podróżują niezaszyfrowane przez internet. Nazwy podpowiedziane przez AI są tylko
  pokazywane w tabeli Zmień nazwy grupowo i przechodzą jej zwykłe kontrole (bez ukośnika, bez kolizji z istniejącymi nazwami).
- **Nazwa serwera musi być zwykłą nazwą**: litery, cyfry, kropki, myślniki, opcjonalnie
  `user@`. Adres zaczynający się od myślnika jest odrzucany wszędzie (pole ścieżki, okno
  Połącz, ulubione, import z FileZilli, zapisane zadania), ponieważ ssh odczytałoby go jako opcję.
- **Ścieżka pliku klucza nie może zawierać cudzysłowów, apostrofów ani odwrotnych ukośników.** Taka ścieżka
  nigdy nie jest zapisywana ani używana, skądkolwiek pochodzi (formularz, import ulubionych, FileZilla),
  bo w poleceniu ssh mogłaby zamienić się w inną opcję ssh.
- **Współdzielone połączenia SSH** otwarte przez aplikację są zamykane przy jej zamknięciu. Tymczasowe skrypty i
  listy w Twoim prywatnym folderze tymczasowym są usuwane po użyciu.
- **Aplikacja jest zbudowana z hardened runtime**, więc inny program nie może załadować do niej własnej
  biblioteki, by odczytać jej elementy z Pęku kluczy.
- **Ścieżki ze schowka i z przeciągania** są akceptowane tylko, jeśli są prawidłowymi
  ścieżkami plików lub adresami `user@server:path`, i są przekazywane do rsync po separatorze
  `--`. Inna aplikacja nie może więc przemycić przez schowek „ścieżki”,
  którą rsync odczytałby jako opcję.
- **Rozmiary folderów, wyszukiwanie i grupowa zmiana nazw na serwerze** uruchamiają polecenia `du`, `find` i
  `mv` na serwerze przez SSH na Twoim koncie. Grupowa zmiana nazw zmienia nazwy od razu po
  potwierdzeniu i nie można jej cofnąć.
- **Edycja pliku na serwerze (F4)** nadpisuje plik zaraz po zapisaniu w
  edytorze, bez pytania.
- **Archiwa są tylko czytane.** Listowanie i rozpakowywanie uruchamiają systemowy `tar` (lub 7-Zip, jeśli
  jest zainstalowany); nic nie jest zapisywane do archiwum. Elementy, które otwierasz lub kopiujesz na zewnątrz, są najpierw rozpakowywane
  do Twojego prywatnego folderu tymczasowego i usuwane przy zamknięciu aplikacji. Wpisy, których ścieżka
  zawiera `..`, nie są pokazywane i nie można ich rozpakować. Pliki rozpakowane z pobranego
  archiwum zachowują jego znacznik kwarantanny, więc macOS ostrzega przed ich otwarciem tak samo, jak
  po rozpakowaniu w Finderze; jeśli nie da się ustawić znacznika, rozpakowanie kończy się niepowodzeniem. Kopie wykonane
  przez F5 też zachowują znacznik, gdy zainstalowany jest nowszy rsync (wbudowany w macOS
  nie potrafi go przenieść). Dowiązanie symboliczne wewnątrz archiwum nigdy nie jest otwierane, tylko kopiowane jako dowiązanie.
- **Plik eksportu ulubionych** jest szyfrowany wybranym przez Ciebie hasłem (AES-256-GCM,
  klucz wyprowadzany przez scrypt, N = 2^17, r = 8, p = 1, co wymaga 128 MB pamięci na każdą próbę;
  pliki ze starszych wersji, wykonane z PBKDF2-HMAC-SHA256, nadal można importować, ale starsze
  wersje nie odczytają nowych plików); bez hasła nic w środku nie da się odczytać, a zmieniony plik jest
  odrzucany. Hasła do serwerów są dołączane tylko, jeśli zaznaczysz pole. Siła szyfrowania to siła
  hasła: 6-cyfrowy kod zatrzyma przypadkowego czytelnika, ale nie kogoś, kto sprawdzi wszystkie kody, więc
  aplikacja ostrzega, gdy hasło wygląda na słabe (nadal możesz go użyć). Przy imporcie każdy element jest sprawdzany jak każde dane z zewnątrz
  (nazwy serwerów, ścieżki, porty, ścieżki kluczy) i nic, co już masz, nie jest nadpisywane.
- **Wyszukiwanie zawartości plików na serwerze** uruchamia tam `grep` przez SSH na Twoim koncie.
- **Utwórz PDF z dokumentów** uruchamia LibreOffice z ustawieniami, które blokują dokumentowi
  dostęp do sieci: żadnych obrazów ani powiązanych plików z internetu lub udziału sieciowego, żadnych aktualizacji
  łączy, żadnych makr. Takie żądanie powiedziałoby autorowi, że i skąd otworzyłeś
  dokument. PDF używa kopii zapisanych wewnątrz dokumentu. Z Microsoft Office na Windows
  makra i aktualizacje łączy są wyłączone, ale Word może nadal załadować szablon, na który dokument wskazuje na
  udziale sieciowym; dokumenty od nieznanych nadawców konwertuj tam przy użyciu LibreOffice.
- **Pobieranie z serwera bez rsync** (przez SSH i `tar`) rozpakowuje najpierw do ukrytego folderu
  wewnątrz miejsca docelowego i przenosi na miejsce tylko elementy, o które prosiłeś. Serwer
  nie może podrzucić innych plików (na przykład `.zshrc`, gdy pobierasz do folderu domowego)
  i nie może zmienić uprawnień folderu docelowego.
- **Grupowa zmiana nazw na serwerze** nigdy nie nadpisuje istniejącego elementu, nawet ukrytego, który
  nie jest pokazany na liście; zatrzymuje się na pierwszej nazwie, która jest już zajęta.
- **Nazwa pliku z podziałem wiersza na serwerze** jest pokazywana z `\#012` w miejscu podziału; nigdy
  nie może zamienić się w drugi, zmyślony wpis na liście.
- **Jedynym połączeniem z czymkolwiek poza Twoimi serwerami jest sprawdzanie aktualizacji.** Przy uruchomieniu, co
  najwyżej raz dziennie, aplikacja pyta publiczne API GitHuba o numer najnowszego wydania
  (`api.github.com`, bez konta, bez identyfikatorów; GitHub widzi Twój adres IP jak przy każdej
  wizycie na stronie). Na macOS i Linuxie niczego nie pobiera ani nie instaluje – tylko proponuje otwarcie
  strony wydania (Windows może zainstalować aktualizację na życzenie, zobacz [Windows](#windows)).
  Wyłącz to w Ustawieniach („Sprawdzaj raz dziennie, czy jest nowa wersja”); **Sprawdź dostępność aktualizacji…**
  w menu nadal działa na żądanie.
- **Kompresja do ZIP / 7z / tar.gz** nie zapisuje w archiwum nazwy Twojego konta ani grupy,
  ani rozszerzonych atrybutów macOS (takich jak adres, z którego pobrano plik). Archiwum
  jest najpierw zapisywane do ukrytego folderu, a potem dostaje wolną nazwę bez nadpisywania
  czegokolwiek, więc dowiązanie podłożone pod tą nazwą we wspólnym folderze nie może go przekierować.
- **Aplikacja nie jest podpisana** certyfikatem Apple. Jeśli wolisz nie uruchamiać
  pobranego pliku binarnego, zbuduj ją ze źródeł.

Problemy z bezpieczeństwem zgłaszaj przez
[Issues](https://github.com/Lacike007/rsync-commander/issues/new/choose).

## Rozwój

```sh
./scripts/build.sh            # builds build/Rsync Commander.app
./scripts/build.sh install    # + installs, registers the services and launches
./scripts/build.sh package    # universal app (arm64 + x86_64) zipped to build/RsyncCommander.zip
swift scripts/make_icon.swift # regenerates Resources/AppIcon.icns
./scripts/test.sh             # headless tests: self-tests and real local transfers with each rsync found
```

Te same testy działają na GitHub Actions przy każdym pushu i pull requeście (`.github/workflows/test.yml`).

Rdzeń można uruchomić bez interfejsu:

```sh
.build/release/RsyncCommander --headless copy /destination /source --bw 10
.build/release/RsyncCommander -forceSystemRsync YES --headless verify /destination /source
.build/release/RsyncCommander -language en --headless copy /destination /source
```

| Plik | Zawartość |
| --- | --- |
| `RsyncCommand.swift` | znajdowanie rsync i budowanie jego argumentów |
| `RsyncJob.swift` | uruchamianie zadania w fazach (transfer, weryfikacja, usunięcie źródła), odczyt postępu |
| `CommanderWindow.swift`, `FilePane.swift` | okno dwupanelowe |
| `OptionsView.swift` | opcje pod panelami (SwiftUI) |
| `AppDelegate.swift` | ikona na pasku menu, Dock, usługi Findera, powiadomienia |
| `Remote.swift` | SSH: współdzielone połączenie, pliki kluczy, listowanie folderów na serwerze |
| `Keychain.swift`, `FileZillaImport.swift` | hasła w Pęku kluczy i okno hasła, import z FileZilli |
| `LogPane.swift`, `TransfersWindow.swift`, `SettingsWindow.swift` | wyjście rsync w oknie, okno transferów, ustawienia |
| `RsyncInstaller.swift` | pomocnik instalacji rsync |
| `Localization.swift`, `Translations.swift` | przełączanie języka i angielskie tłumaczenia |

Teksty źródłowe są po słowacku; `L("…")` wyszukuje angielski tekst w `Translations.swift`, który jest
generowany. Po dodaniu lub zmianie tekstu interfejsu uruchom `python3 scripts/l10n/wrap.py`: opakowuje nowe
słowackie ciągi w `L()` i wypisuje te, którym nadal brakuje angielskiego; dodaj je do
`scripts/l10n/en.py` i uruchom go ponownie.

Kod celowo unika makr SwiftUI (`@State` itd.), które są niedostępne bez
pełnego Xcode.

## Linux (KDE i inne środowiska)

Na Linuxie Rsync Commander jest **oknem Qt** (`linux/rsync_commander.py`, PySide6) nad tym samym
silnikiem co na macOS: źródła Swift budują się tam bez okna i zajmują się listowaniem,
archiwami, transferami i sprawdzaniem nadpisania; okno nimi steruje. Przetestowano na KDE neon
24.04 (Plasma).

### Instalacja z repozytorium apt (Ubuntu, Debian, KDE neon, Mint)

Najłatwiej dodać repozytorium Rsync Commandera
[lacike007.github.io/rsync-commander](https://lacike007.github.io/rsync-commander) – cztery polecenia w terminalu:

```sh
sudo curl -fsSLo /usr/share/keyrings/rsync-commander.gpg https://lacike007.github.io/rsync-commander/rsync-commander.gpg
sudo curl -fsSLo /etc/apt/sources.list.d/rsync-commander.sources https://lacike007.github.io/rsync-commander/rsync-commander.sources
sudo apt update
sudo apt install rsync-commander
```

Pierwsze dwa polecenia pobierają klucz publiczny, którym podpisane są pakiety, i dodają źródło do
`/etc/apt/sources.list.d`. Rsync Commander pojawia się wtedy w menu aplikacji i w Discover, a nowe
wersje przychodzą ze zwykłymi aktualizacjami systemu (Discover, `sudo apt upgrade`). Gdy aplikacja znajdzie nową
wersję (Pomoc → Sprawdź dostępność aktualizacji…), **Aktualizuj teraz** instaluje ją przez apt prosto z okna (system
pyta o hasło; aktualizowany jest tylko Rsync Commander) i uruchamia aplikację ponownie. Przy instalacji z tar.gz
aplikacja tylko otwiera stronę wydania.
Zalecane narzędzia instalują się razem (archiwa, hasła w portfelu, udziały sieciowe, zdjęcia HEIC –
`libheif-examples`, łączenie PDF – `poppler-utils`). Jeśli któregoś brakuje, aplikacja proponuje jego instalację
przy pierwszej potrzebie (system pyta o hasło), a Pomoc → Narzędzia pomocnicze… ma przycisk
**Zainstaluj brakujące**.
Odcisk klucza: `7F31 5B66 7CEB C34F 2885  D116 7FFC 8235 A573 62CD`.

**Bez terminala:** pobierz `rsync-commander-cli_<version>_amd64.deb` i `rsync-commander_<version>_all.deb`
ze [strony wydań](https://github.com/Lacike007/rsync-commander/releases/latest) i otwórz je w tej kolejności
(Discover lub oba naraz: `sudo apt install ./rsync-commander*.deb`). Pierwszy to silnik z
poleceniem terminalowym `rscc`, drugi to okno. Pakiety same dodają to samo repozytorium
(jak Chrome), więc późniejsze aktualizacje przychodzą przez Discover.

**Odinstalowanie:** `sudo apt remove rsync-commander rsync-commander-cli`; usuń repozytorium przez
`sudo rm /etc/apt/sources.list.d/rsync-commander.sources /usr/share/keyrings/rsync-commander.gpg`.

Wymaga glibc 2.38 lub nowszego (Ubuntu 24.04+, Debian 13+, Mint 22+) i procesora x86_64.
Dla innych dystrybucji (Fedora, Arch…) strona wydań ma `rsync-commander-<version>-linux-x86_64.tar.gz`:
rozpakuj go i uruchom `./install.sh` (bez sudo; `./install.sh --venv`, jeśli dystrybucja nie ma PySide6).

### Budowanie ze źródeł

```sh
git clone https://github.com/Lacike007/rsync-commander.git && cd rsync-commander
./scripts/linux/install-deps.sh --all     # apt packages for running, the window and building (asks first)
./scripts/linux/install-swift.sh          # Swift into your home folder, no sudo
./scripts/linux/build.sh                  # builds build/linux/rsynccommander
./scripts/linux/install.sh                # ~/.local/bin/rsync-commander + an entry in the application menu
./scripts/test.sh                         # the tests, including a click-through of the window
```

`./scripts/linux/install-deps.sh --check` tylko wypisuje, czego brakuje,
`./scripts/linux/build.sh --docker` buduje bez Swifta na hoście, a
`./scripts/linux/install.sh --uninstall` ponownie to usuwa. Każde uruchomienie testów na GitHub Actions
wysyła też zbudowany silnik jako artefakt `rsynccommander-linux`.

Okno ma taki sam układ jak to z macOS:

- dwa panele z kartami, historią, ulubionymi, serwerami, dyskami i filtrem; szybki podgląd klawiszem Spacja
- kopiowanie, przenoszenie, kopia lustrzana, weryfikacja i porównanie folderów, pytanie o nadpisanie, opcje transferu z
  podglądem polecenia rsync
- transfery równoległe lub w kolejce, okno Transfery z limitem prędkości dla każdego zadania, zapisane zadania
- archiwa jako foldery, przeciąganie między panelami i do Dolphina, schowek, kosz z opróżnianiem
- edycja plików na serwerze, wyszukiwanie plików, grupowa zmiana nazw, rozmiary folderów
- szybkie akcje: kompresja do ZIP, 7z lub tar.gz, konwersja obrazów z jakością i rozmiarem, PDF, obrót, rozpoznawanie tekstu (OCR, na tym komputerze), transfery przez SSH na serwer bez rsync
- okno połączenia (SSH z portem i kluczem; SMB, AFP i NFS przez `gio`), import z FileZilli
- transfer serwer do serwera, listy w panelu, menu AI i zamiana mowy na tekst (whisper.cpp)
- ulubione z kolorami i ikonami, eksport i import `.rscfav` (ten sam plik co na macOS)
- hasła do serwerów w portfelu systemowym (KWallet, GNOME Keyring przez `secret-tool`)
- ustawienia: język, jasny i ciemny motyw, motywy paneli, edytor, sprawdzanie aktualizacji
- ikona w zasobniku z postępem transferu; przy pierwszym uruchomieniu aplikacja pyta, czy ma działać dalej po zamknięciu okna (ikona w zasobniku bywa ukryta lub jej brak)

Wymazywanie całego pendrive'a wymaga `udisks2`, `exfatprogs` i `dosfstools` (deb je zaleca; aplikacja proponuje ich instalację, gdy brakuje), zamiana mowy na tekst wymaga `whisper.cpp` i `ffmpeg` (opcjonalne, niedołączone).

W porównaniu z macOS brakuje tylko potwierdzania zapisanego hasła odciskiem palca. Sprawdzanie
aktualizacji działa jak na macOS: co najwyżej raz dziennie, jedno anonimowe żądanie do GitHuba; można je wyłączyć
w Ustawieniach. Ustawienia są w `~/.config/rsync-commander`, logi w `~/.local/state/rsynccommander/logs`.

**Dla opiekuna projektu:** `./scripts/linux/package.sh` buduje `.deb` i `.tar.gz` do `dist/`
(GitHub Actions wysyła je także jako artefakt `rsync-commander-linux-packages`), a
`./scripts/linux/apt-repo.sh --publish` buduje i publikuje repozytorium apt (klucz podpisujący jest w
`~/.config/rsync-commander-release/gnupg`).

## Windows

Na Windows Rsync Commander to to samo okno Qt co na Linuxie, nad tym samym silnikiem. rsync, ssh
i bsdtar są dołączone (z [MSYS2](https://www.msys2.org); ich licencje są instalowane w
`engine\tools\share\licenses`), więc nic więcej nie trzeba instalować. Windows 10 lub 11, 64-bit.

**Instalacja:** pobierz `rsync-commander-<version>-windows-x64-setup.exe` ze
[strony wydań](https://github.com/Lacike007/rsync-commander/releases/latest) i uruchom go. Instaluje
dla bieżącego użytkownika, bez praw administratora, i dodaje Rsync Commander do menu Start.
Odinstalujesz go w Ustawienia → Aplikacje.

Instalator nie jest podpisany cyfrowo, więc Windows SmartScreen pokazuje *„System Windows ochronił Twój komputer”*
przy pierwszym uruchomieniu: kliknij **Więcej informacji → Uruchom mimo to**. Możesz wcześniej porównać plik z sumą kontrolną
SHA-256 w informacjach o wydaniu (`certutil -hashfile <file> SHA256`).

Dobrze wiedzieć na Windows:

- Hasła do serwerów są przechowywane w Menedżerze poświadczeń Windows.
- Każde polecenie na serwerze otwiera własne połączenie SSH (dołączone ssh nie potrafi współdzielić jednego).
  Przy haśle, które nie jest zapisane, jest ono pytane za każdym razem – zapisanie go lub użycie klucza temu zapobiega.
- Anulowanie transferu może zostawić plik tymczasowy (`.name.XXXXXX`) w folderze docelowym.
- Zdjęcia HEIC są odczytywane przez samego Windows, z **HEIF Image Extensions** (bezpłatne) i **HEVC Video
  Extensions** (mogą być płatne) ze sklepu Microsoft Store; instalator proponuje je na ostatniej stronie, gdy
  ich brakuje. Konwersja HEIC do JPEG, PNG lub PDF działa; Windows nie potrafi zapisać HEIC, więc obracanie
  zdjęcia HEIC ani zapis jako HEIC nie są tam dostępne.
- Wymazywanie całego pendrive'a lub karty prosi o prawa administratora (UAC) raz, przed rozpoczęciem zapisu.
- Zamiana mowy na tekst i `ffmpeg` są opcjonalne i niedołączone; **Pomoc → Narzędzia pomocnicze…** pokazuje, jak je dodać.
- Aktualizacje: **Pomoc → Sprawdź dostępność aktualizacji… → Aktualizuj teraz** pobiera nowy instalator, sprawdza jego podpis, instaluje go i
  uruchamia aplikację ponownie (od wersji 2.7.2; wcześniejsze wersje aktualizuje się, uruchamiając nowy instalator ręcznie).

## Licencja i współpraca

[MIT](LICENSE) – używaj, modyfikuj i rozpowszechniaj kod swobodnie; zachowaj tylko tekst licencji.
Forki i pull requesty są mile widziane.

Ikony ulubionych w `Resources/Emoji` pochodzą z [Fluent Emoji](https://github.com/microsoft/fluentui-emoji)
firmy Microsoft, używane na licencji MIT (tekst w `Resources/Emoji/LICENSE`);
`scripts/fetch_emoji.py` pobiera je ponownie.

Silnik na Linuxa (deb i tar.gz) jest zbudowany ze standardową biblioteką Swift, Foundation i ICU
dołączonymi statycznie; ich licencje (Apache-2.0 z Runtime Library Exception, Unicode License v3) są instalowane obok
aplikacji (`/usr/share/doc/rsync-commander` lub `licenses` w tar.gz).

Instalator dla Windows zawiera też osobne programy i biblioteki na własnych licencjach:
Python (PSF), Qt, PySide6 i Shiboken6 (LGPL-3.0), cryptography z OpenSSL (Apache-2.0), pypdf (BSD),
bootloader PyInstaller (GPL-2.0 z wyjątkiem dla bootloadera), środowisko uruchomieniowe Swift i Foundation
(Apache-2.0) z ICU (Unicode License v3), libxml2 (MIT), libcurl (licencja curl) i zlib,
Microsoft Visual C++ Runtime, a z [MSYS2](https://www.msys2.org) rsync, OpenSSH (ssh, ssh-keygen),
bsdtar, bash (`sh.exe`), coreutils (`rm.exe`) i msys2-runtime z ich bibliotekami (rsync, bash,
coreutils i msys2-runtime są na GPL-3.0; libiconv, libintl, libidn2 i gcc-libs są na (L)GPL). Zainstalowany
folder wymienia każdy z nich z wersją, tekstem licencji i adresem jego kodu źródłowego
(`THIRD-PARTY-NOTICES.txt`, `licenses`, `engine\tools\VERSIONS.txt`). Dokładne archiwa źródłowe MSYS2
dołączonych pakietów są publikowane dla każdej wersji w
[rsync-commander-sources](https://github.com/Lacike007/rsync-commander-sources/releases), z linkiem w każdym
wydaniu (oraz publikowane w [repo.msys2.org](https://repo.msys2.org/msys/sources/)); przez co
najmniej trzy lata od ostatniego rozpowszechniania wersji pełny odpowiadający jej kod źródłowy tych
komponentów GPL/LGPL jest też dostępny na żądanie przez zgłoszenie (issue), za nie więcej niż koszt
jego dostarczenia. Nie zawiera kodeka HEVC: zdjęcia HEIC są odczytywane przez własne rozszerzenia Windows. Każda kompilacja bierze najnowszy rsync i
OpenSSH z MSYS2, a cotygodniowa kontrola na GitHubie wyszukuje nowe CVE dla wersji w najnowszym
wydaniu i otwiera zgłoszenie, gdy któraś dotyczy; poprawka trafia do użytkowników Windows z następnym wydaniem
przez aktualizację jednym kliknięciem.

Narzędzia, które aplikacja tylko uruchamia, gdy są zainstalowane (rsync z Homebrew, 7-Zip, LibreOffice, heif-convert,
pdfunite, tesseract, narzędzia diff, takie jak VS Code, Meld, KDiff3 lub WinMerge, agenci AI Claude Code, Gemini CLI i
Codex) nie są częścią aplikacji i zachowują własne licencje; **Pomoc → Narzędzia pomocnicze** wymienia każde z nich z jego
przeznaczeniem. Funkcje AI bez klucza tylko otwierają strony internetowe Claude, ChatGPT i Gemini, a okno sum kontrolnych
tylko stronę VirusTotal – aplikacja sama niczego do nich nie wysyła. API Anthropic, OpenAI i Google
są wywoływane dopiero po wpisaniu własnego klucza w Ustawienia → AI → AI z kluczem i tylko po kliknięciu Wyślij;
obowiązują warunki danej usługi.
Claude, Anthropic, ChatGPT, OpenAI, Gemini, Google, Ollama, LM Studio, VirusTotal, Total Commander, Norton Commander, FileZilla, PuTTY, macOS, Finder, Windows i inne nazwy są znakami towarowymi ich właścicieli i są wspominane tylko po to, by opisać, z czym aplikacja współpracuje lub co przypomina; Rsync Commander nie
jest z nimi powiązany.

Masz pomysł lub znalazłeś problem?

- [Sugestia lub błąd](https://github.com/Lacike007/rsync-commander/issues/new/choose) – przez Issues
- [Pytanie lub uwaga](https://github.com/Lacike007/rsync-commander/discussions) – przez Discussions
