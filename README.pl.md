<img src="docs/icon.png" width="128" align="right" alt="">

# Rsync Commander

Dwupanelowy menedżer plików (w stylu Total Commandera) zbudowany na `rsync`, dla **macOS**, **Linuksa** i **Windows**, **z AI na życzenie**.
Transfery z weryfikacją, serwery przez SSH, zaplanowane kopie zapasowe i bezpieczne usuwanie – w oknie i w terminalu.
AI jest opcjonalne i domyślnie wyłączone; jeśli je włączysz, podpowiada, co zrobić z zaznaczonymi plikami, i odpowiada na pytania o nie. Strona: **[lacike007.github.io/rsync-commander](https://lacike007.github.io/rsync-commander/pl/)**

**[English](README.md)** · **[Slovensky](README.sk.md)** · **[Čeština](README.cs.md)** · **[Français](README.fr.md)** · **[Español](README.es.md)** · Polski

**❓ [Poradnik](docs/HOWTO.md)** – receptury krok po kroku; ten sam poradnik otwiera przycisk **?** w oknie aplikacji.

![Rsync Commander: dwa panele, pięć zdjęć zaznaczonych do kopii zapasowej](docs/screenshots/pl/main.png)
<sub>Linux (KDE), ciemny motyw; okna na macOS i Windows mają taki sam układ.</sub>

## Opcjonalne AI, na Twoich zasadach

Aby korzystać z Rsync Commandera, AI nie jest potrzebne: jest domyślnie wyłączone, a aplikacja działa w pełni bez niego. Jeśli je włączysz,
pomaga w tym, co już robisz z plikami – i nigdy nie działa na własną rękę.

- **Co zrobić z zaznaczonymi?** Powiedz, czego chcesz („przygotuj to do wysłania klientowi”), a AI zaproponuje kroki
  z ustalonego zestawu, który aplikacja potrafi wykonać – nowy folder, ZIP, PDF, konwersja obrazów, rozpoznawanie
  tekstu, sumy kontrolne, kopia do drugiego panelu. Sprawdzasz je i odznaczasz; nic nie jest usuwane ani nadpisywane.
  Wysyłane są tylko nazwy, rodzaje i rozmiary.
- **Odpowiedzi w samej aplikacji:** streszczanie, tłumaczenie, opisy zdjęć, nazwy według zawartości w zbiorczej
  zmianie nazw, porządkowanie bałaganu w folderze (z cofnięciem), podsumowanie porównania folderów, wyjaśnienie
  nieudanego transferu; opisz słowami wyszukiwanie, wykluczenia lub harmonogram, a AI wypełni formularz.
- **Twój klucz, Twój wybór:** Claude, OpenAI lub Gemini z własnym kluczem API albo model lokalny (Ollama, LM Studio),
  żeby nic nie opuszczało komputera. Bez klucza: Claude, ChatGPT lub Gemini w przeglądarce albo Claude Code,
  Gemini CLI, Codex w folderze. Wyłączone, dopóki tego nie włączysz; pliki wychodzą tylko po kliknięciu Wyślij.
- **Claude może korzystać z aplikacji** przez MCP (`rscc mcp`): tworzyć kopie, kopiować, weryfikować, „który transfer dziś się nie udał i dlaczego?”
- **Zamiana mowy na tekst** przez lokalny whisper – żadne nagranie nie jest wysyłane.
- **Tłumaczenie offline** dokumentów, napisów (także z plików wideo MKV), PDF-ów i obrazów przez lokalny model Ollama – nic nie opuszcza komputera.

| | |
|---|---|
| ![Co zrobić z zaznaczonymi? (AI)](docs/screenshots/pl/ai-plan.png) | ![Odpowiedź AI w aplikacji](docs/screenshots/pl/ai-answer.png) |
| **Co zrobić z zaznaczonymi?** – proponowane kroki, uruchamiane dopiero po Twoim sprawdzeniu | **Odpowiedzi w samej aplikacji** z własnym kluczem |

## Co potrafi

- **Transfery:** kopiowanie, przenoszenie, kopia lustrzana (`--delete`), weryfikacja sumami kontrolnymi, wstrzymywanie, anulowanie i wznawianie, limit prędkości zmieniany w locie
- **Serwery przez SSH:** przeglądanie, wysyłanie i pobieranie bezpośrednio w panelu, transfer **z serwera na serwer**, udziały sieciowe SMB/AFP/NFS; widać wolne miejsce na serwerze
- **Chmura** przez rclone: S3, OneDrive, Dropbox, Google Drive i Proton Drive (eksperymentalnie) otwierają się w panelu; kopiowanie w obie strony, a wynik uczciwie mówi, czy porównano sumy kontrolne, czy tylko rozmiary (Google Drive przez rclone może nie działać, [szczegóły](docs/HOWTO.md#google-drive-three-ways))
- **Narzędzia:** porównywanie folderów i plików, wyszukiwanie plików i duplikatów, sumy kontrolne, co zajmuje miejsce, zbiorcza zmiana nazw
- **Zaplanowane kopie zapasowe:** o wybranej godzinie, codziennie lub w wybrane dni tygodnia, ze starymi wersjami na boku albo migawkami z datą
- **Kopie na dysk:** wybrane foldery są kopiowane po podłączeniu dysku zewnętrznego, pendrive'a lub karty SD; poprzednie wersje zmienionych plików zostają (bez szyfrowania), [jak to zrobić](docs/HOWTO.md#backups-to-a-disk)
- **Nadpisz i usuń** (`F8`) oraz **wymazanie lub zmiana nazwy całego pendrive'a, karty pamięci lub dysku zewnętrznego**
- **AI:** własne menu, własny klucz API lub model lokalny, MCP dla Claude Desktop i Claude Code, zamiana mowy na tekst (patrz wyżej)
- **Terminal:** `rscc` do skryptów i crona oraz `rscc ui` – dwa panele jak w mc
- **Wysyłanie na telewizor lub projektor:** pliki wideo, muzyka, zdjęcia i prezentacje bez kabla (DLNA i Chromecast), sterowane z komputera
- **Narzędzia do PDF i plików wideo:** podział, wyodrębnianie stron, obracanie, zmniejszanie, blokowanie hasłem i odblokowywanie PDF; zachowanie wybranych ścieżek dźwiękowych i napisów w plikach wideo MKV, także w kilku plikach naraz (darmowe Ghostscript i MKVToolNix aplikacja tylko wywołuje, nie dołącza ich)
- **Urządzenia sieciowe:** konsola szeregowa oraz wysyłanie/pobieranie przez TFTP
- Karty, ulubione, schowek jak w Finderze, przeciąganie myszą, podgląd, informacje o pliku i edycja plików
- Sześć języków interfejsu (angielski, słowacki, czeski, francuski, hiszpański, polski), jasny i ciemny motyw, motyw Norton / Volkov Commander

Wszystko szczegółowo: **[Wszystkie funkcje](docs/FEATURES.md)**. Na stronie: [wszystko, co potrafi](https://lacike007.github.io/rsync-commander/pl/features.html) i [jak jest testowany](https://lacike007.github.io/rsync-commander/pl/features.html#testing).

**Nowości w 3.6.0:** **kopie zapasowe na dysk**, które ruszają po jego podłączeniu i zachowują poprzednie wersje
zmienionych plików; aplikacja na Maca ma własny **GNU rsync** i nie używa już `openrsync` wbudowanego w macOS (z nim
przenoszenie potrafi zawiesić się na zawsze, a kopia lustrzana ze starszymi wersjami potrafi usunąć pliki bez ich
zapisania i zgłosić powodzenie); oraz poprawki **przypadków, w których można było stracić pliki** albo transfer był
zgłaszany jako zakończony, choć czegoś brakowało.
[Informacje o wydaniu](https://github.com/Lacike007/rsync-commander/releases/latest)

| | |
|---|---|
| ![Menu kontekstowe dokumentu z szybkimi działaniami: spakuj, utwórz PDF, przetłumacz](docs/screenshots/pl/context-menu.png) | ![Szybkie działania dla trzech zdjęć: spakuj, konwertuj, PDF, rozpoznaj tekst, obróć, przetłumacz](docs/screenshots/pl/context-image.png) |
| **Prawy klik na dokumencie** | **Prawy klik na zdjęciach** |
| ![Szybkie działania dla nagrania wykładu: spisanie mowy, ścieżki dźwiękowe i napisy, tłumaczenie](docs/screenshots/pl/context-media.png) | ![Menu kontekstowe z podmenu AI: zapytaj o zaznaczone pliki lub otwórz agenta AI w folderze](docs/screenshots/pl/context-ai.png) |
| **Prawy klik na pliku wideo** | **AI pod prawym przyciskiem** |
| ![Narzędzia do dźwięku i wideo: jednego brakuje, jest przy nim polecenie instalacji, inne ma własną ścieżkę](docs/screenshots/pl/helper-media.png) | ![Propozycja rozłożenia ośmiu plików do czterech folderów, każdy wiersz można odznaczyć](docs/screenshots/pl/ai-tidy.png) |
| **Sprawdza narzędzia pomocnicze** | **Porządkowanie folderu** |
| ![Menu AI](docs/screenshots/pl/ai-menu.png) | ![Ustawienia – AI z kluczem](docs/screenshots/pl/settings-ai.png) |
| **Menu AI** obok Narzędzi | **Ustawienia → AI** – Claude, OpenAI, Gemini lub model lokalny |
| ![Menu Narzędzia](docs/screenshots/pl/tools.png) | ![Porównanie folderów](docs/screenshots/pl/compare.png) |
| **Menu Narzędzia** | **Porównanie folderów** – kierunek przy każdym pliku |
| ![Co zajmuje miejsce](docs/screenshots/pl/space.png) | ![Wyszukiwanie duplikatów](docs/screenshots/pl/duplicates.png) |
| **Co zajmuje miejsce** | **Wyszukiwanie duplikatów** według zawartości |
| ![Informacje o pliku wideo: długość, rozdzielczość, ścieżki dźwiękowe, napisy](docs/screenshots/pl/info.png) | ![Wyślij na telewizor lub projektor: lista urządzeń](docs/screenshots/pl/send-tv.png) |
| **Informacje** o pliku (Alt+Enter), tu plik wideo | **Wyślij na telewizor lub projektor** bez kabla |
| ![Tłumaczenie napisów: język docelowy, ton i model lokalny](docs/screenshots/pl/translate.png) | ![Zakończona transkrypcja z tekstem, zapisanym plikiem i przyciskiem Pokaż w panelu](docs/screenshots/pl/transcribe.png) |
| **Tłumaczenie offline** napisów i dokumentów | **Mowa na tekst** na własnym komputerze |
| ![Folder z chmury w lewym panelu obok lokalnej kopii zapasowej](docs/screenshots/pl/cloud-pane.png) | ![Okno Funkcje i dodatki ze stanem każdej grupy funkcji](docs/screenshots/pl/features.png) |
| **Folder z chmury w panelu,** kopiowanie w obie strony | **Funkcje i dodatki:** co jest gotowe, a czego brakuje |
| ![rscc ui – dwa panele w terminalu](docs/screenshots/pl/terminal-panes.png) | ![polecenia rscc w terminalu](docs/screenshots/pl/terminal-commands.png) |
| **`rscc ui`** – dwa panele w terminalu, także przez ssh | **`rscc`** w skryptach i w cronie – kopiowanie i weryfikacja sumami kontrolnymi |

![Konsola szeregowa](docs/screenshots/pl/serial.png)

## Instalacja

**macOS** (13 lub nowszy) i **Linux** – jedno polecenie:

```sh
curl -fsSL https://raw.githubusercontent.com/Lacike007/rsync-commander/main/scripts/get.sh | sh
```

Na Ubuntu 24.04 i Linux Mint 22 (ta sama baza) to jedno polecenie też działa: te systemy nie mają pakietów PySide6, więc aplikacja instaluje się z tar.gz z własnym środowiskiem Pythona. Nowe wersje nie przychodzą wtedy przez apt: aplikacja je zgłasza i otwiera stronę wydania, albo uruchom polecenie ponownie.

Na Macu można też pobrać `RsyncCommander.zip` z [najnowszego wydania](https://github.com/Lacike007/rsync-commander/releases/latest).

**Linux** (Debian 13+, Ubuntu 25.04+, KDE neon – systemy z pakietami PySide6), repozytorium apt, kroki ręczne:

```sh
sudo curl -fsSLo /usr/share/keyrings/rsync-commander.gpg https://lacike007.github.io/rsync-commander/rsync-commander.gpg
sudo curl -fsSLo /etc/apt/sources.list.d/rsync-commander.sources https://lacike007.github.io/rsync-commander/rsync-commander.sources
sudo apt update && sudo apt install rsync-commander
```

**Windows** (10 lub 11, 64-bitowy): pobierz `rsync-commander-<wersja>-windows-x64-setup.exe` ze
[strony wydań](https://github.com/Lacike007/rsync-commander/releases/latest) i uruchom (nie są potrzebne uprawnienia administratora).

**Windows na ARM** (ARM64, np. laptopy ze Snapdragonem): pobierz zamiast tego `rsync-commander-<wersja>-windows-arm64-setup.exe` – wersja natywna (przenośna: `…-windows-arm64-portable.zip`, `…-windows-arm64-cli-portable.zip`). Dołączone rsync, ssh i bsdtar to programy x64, które Windows uruchamia w emulacji. Instalator x64 działa też na ARM.

**Wersja przenośna** (Windows i Linux, bez instalacji – także z pendrive’a): rozpakuj
`rsync-commander-<wersja>-windows-x64-portable.zip` lub `rsync-commander-<wersja>-linux-x86_64-portable.tar.gz` i
uruchom `Rsync Commander.exe` lub `./rsync-commander`. Ustawienia, ulubione i logi zostają w folderze `data` obok,
zapisywanie haseł do serwerów jest domyślnie wyłączone, a ulubione na pendrivie działają, nawet gdy dostanie on inną
literę dysku. Przy pierwszym uruchomieniu SmartScreen w Windows ostrzega przed niepodpisanym programem (Więcej
informacji → Uruchom mimo to). Zip dla Maca działa z dowolnego miejsca już teraz. Tylko dla terminala (rscc z dwoma panelami, bez okna), mniejsze: `…-windows-x64-cli-portable.zip` i `…-linux-x86_64-cli-portable.tar.gz`. Szczegóły: `portable.txt` w archiwum.

**AppImage** (Linux x86_64, jeden plik, z własnym Pythonem i Qt): `chmod +x rsync-commander-<wersja>-linux-x86_64.AppImage && ./rsync-commander-<wersja>-linux-x86_64.AppImage` – z systemu potrzebuje rsync i ssh oraz FUSE (albo `--appimage-extract-and-run`); zob. [docs/INSTALL.md](docs/INSTALL.md#appimage-linux-x86_64).

Więcej: **[docs/INSTALL.md](docs/INSTALL.md)** – wymagania, inne dystrybucje Linuxa, budowanie ze źródeł.

## Dokumentacja

Poniższe dokumenty są po angielsku.

- [Poradnik](docs/HOWTO.md) – receptury krok po kroku
- [Wszystkie funkcje](docs/FEATURES.md) – funkcje, użycie, warto wiedzieć
- [Szczegóły instalacji](docs/INSTALL.md) – wymagania, rsync, Linux, Windows
- [Bezpieczeństwo](SECURITY.md) – jak aplikacja chroni Twoje dane; zgłaszanie podatności
- [Rozwój](docs/DEVELOPMENT.md) – budowanie, testy, licencje dołączonych komponentów
- `man rscc` – polecenie terminala

## Licencja i współpraca

[MIT](LICENSE) – kod można swobodnie używać, modyfikować i rozpowszechniać, wystarczy zachować tekst licencji.
Forki i pull requesty są mile widziane.

Instalator dla Windows zawiera rsync, OpenSSH i inne programy na licencjach GPL/LGPL z [MSYS2](https://www.msys2.org).
Ich dokładne archiwa źródłowe są publikowane przy każdej wersji w
[rsync-commander-sources](https://github.com/Lacike007/rsync-commander-sources/releases), a pełny odpowiadający
kod źródłowy jest też dostępny na życzenie przez issue. Licencje wszystkich dołączonych komponentów i uwagi
o znakach towarowych: [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md#licenses-of-bundled-components-and-trademarks).

Masz pomysł albo coś nie działa?

- [Propozycja lub błąd](https://github.com/Lacike007/rsync-commander/issues/new/choose) – przez Issues
- [Pytanie lub uwaga](https://github.com/Lacike007/rsync-commander/discussions) – przez Discussions
- E-mail (bez konta na GitHubie): <rsynccommander.relapse181@passmail.net>
