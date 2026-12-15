<img src="docs/icon.png" width="128" align="right" alt="">

# Rsync Commander

Dwupanelowy menedżer plików (w stylu Total Commandera) zbudowany na `rsync`, dla **macOS**, **Linuxa** i **Windows**.
Transfery z weryfikacją, serwery przez SSH, zaplanowane kopie zapasowe, bezpieczne usuwanie i opcjonalna pomoc AI – w oknie i w terminalu.

**[English](README.md)** · **[Slovensky](README.sk.md)** · **[Čeština](README.cs.md)** · **[Français](README.fr.md)** · **[Español](README.es.md)** · Polski

**❓ [Poradnik](docs/HOWTO.md)** – receptury krok po kroku; ten sam poradnik otwiera przycisk **?** w oknie aplikacji.

![Rsync Commander: dwa panele, pięć zdjęć zaznaczonych do kopii zapasowej](docs/screenshots/en/main.png)
<sub>Linux (KDE), ciemny motyw; okna na macOS i Windows mają taki sam układ.</sub>

## Co potrafi

- **Transfery:** kopiowanie, przenoszenie, kopia lustrzana (`--delete`), weryfikacja sumami kontrolnymi, wstrzymywanie, anulowanie i wznawianie, limit prędkości zmieniany w locie
- **Serwery przez SSH:** przeglądanie, wysyłanie i pobieranie bezpośrednio w panelu, transfer **z serwera na serwer**, udziały sieciowe SMB/AFP/NFS
- **Narzędzia:** porównywanie folderów i plików, wyszukiwanie plików i duplikatów, sumy kontrolne, co zajmuje miejsce, zbiorcza zmiana nazw
- **Zaplanowane kopie zapasowe:** o wybranej godzinie, codziennie lub w wybrane dni tygodnia, ze starymi wersjami na boku albo migawkami z datą
- **Nadpisz i usuń** (`F8`) oraz **wymazanie całego pendrive'a lub karty pamięci**
- **AI:** własne menu, własny klucz API, MCP dla Claude Desktop i Claude Code, zamiana mowy na tekst przez lokalny whisper
- **Terminal:** `rscc` do skryptów i crona oraz `rscc ui` – dwa panele jak w mc
- **Urządzenia sieciowe:** konsola szeregowa oraz wysyłanie/pobieranie przez TFTP
- Karty, ulubione, schowek jak w Finderze, przeciąganie myszą, podgląd i edycja plików
- Sześć języków interfejsu (angielski, słowacki, czeski, francuski, hiszpański, polski), jasny i ciemny motyw, motyw Norton / Volkov Commander

Wszystko szczegółowo: **[Wszystkie funkcje](docs/FEATURES.md)**.

**Nowości w 3.1:** **Nadpisz i usuń** (z uczciwą radą zależnie od rodzaju dysku), pełna dwupanelowa wersja w terminalu
(`rscc ui`), **zaplanowane transfery i kopie zapasowe**, **ochrona dysków sieciowych** (nic nie trafia na dysk lokalny, gdy
udział zniknie), więcej **AI** (Copilot, porządkowanie folderu, MCP) i Ustawienia w sześciu kartach.
[Informacje o wydaniu](https://github.com/Lacike007/rsync-commander/releases/latest)

**W następnej wersji:** transfer **z serwera na serwer**, **wymazanie całego pendrive'a lub karty pamięci**,
**menu AI** z opcją „co zrobić z zaznaczonymi”, **zamiana mowy na tekst** przez lokalny whisper (menedżer modeli w
Ustawieniach → AI) oraz **listy w panelu** (Otwórz listę plików).

| | |
|---|---|
| ![Menu Narzędzia](docs/screenshots/en/tools.png) | ![Porównanie folderów](docs/screenshots/en/compare.png) |
| **Menu Narzędzia** | **Porównanie folderów** – kierunek przy każdym pliku |
| ![Co zajmuje miejsce](docs/screenshots/en/space.png) | ![Wyszukiwanie duplikatów](docs/screenshots/en/duplicates.png) |
| **Co zajmuje miejsce** | **Wyszukiwanie duplikatów** według zawartości |
| ![rscc ui – dwa panele w terminalu](docs/screenshots/en/terminal-panes.png) | ![polecenia rscc w terminalu](docs/screenshots/en/terminal-commands.png) |
| **`rscc ui`** – dwa panele w terminalu, także przez ssh | **`rscc`** w skryptach i w cronie – kopiowanie i weryfikacja sumami kontrolnymi |

![Konsola szeregowa](docs/screenshots/en/serial.png)

## Instalacja

**macOS** (13 lub nowszy) i **Linux** – jedno polecenie:

```sh
curl -fsSL https://raw.githubusercontent.com/Lacike007/rsync-commander/main/scripts/get.sh | sh
```

Na Macu można też pobrać `RsyncCommander.zip` z [najnowszego wydania](https://github.com/Lacike007/rsync-commander/releases/latest).

**Linux** (Ubuntu, Debian, KDE neon, Mint), repozytorium apt:

```sh
sudo curl -fsSLo /usr/share/keyrings/rsync-commander.gpg https://lacike007.github.io/rsync-commander/rsync-commander.gpg
sudo curl -fsSLo /etc/apt/sources.list.d/rsync-commander.sources https://lacike007.github.io/rsync-commander/rsync-commander.sources
sudo apt update && sudo apt install rsync-commander
```

**Windows** (10 lub 11, 64-bitowy): pobierz `rsync-commander-<wersja>-windows-x64-setup.exe` ze
[strony wydań](https://github.com/Lacike007/rsync-commander/releases/latest) i uruchom (nie są potrzebne uprawnienia administratora).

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
