<img src="docs/icon.png" width="128" align="right" alt="">

# Rsync Commander

Dvojpanelový správca súborov (v štýle Total Commandera) postavený nad `rsync`, pre **macOS**, **Linux** a **Windows**.
Prenosy s overením, servery cez SSH, naplánované zálohy, bezpečné mazanie a voliteľná pomoc AI – v okne aj v termináli.

**[English](README.md)** · Slovensky · **[Čeština](README.cs.md)** · **[Français](README.fr.md)** · **[Español](README.es.md)** · **[Polski](README.pl.md)**

**❓ [Návod](docs/HOWTO.sk.md)** – postupy krok za krokom; ten istý návod otvára tlačidlo **?** v okne appky.

![Rsync Commander: dva panely, päť fotiek označených na zálohu](docs/screenshots/sk/main.png)
<sub>Linux (KDE), tmavý vzhľad; okno na macOS a Windowse má rovnaké rozloženie.</sub>

## Čo vie

- **Prenosy:** kopírovanie, presun, zrkadlenie (`--delete`), overenie kontrolnými súčtami, pozastavenie, zrušenie a naviazanie, limit rýchlosti meniteľný za behu
- **Servery cez SSH:** prehliadanie, nahrávanie a sťahovanie priamo v paneli, prenos **zo servera na server**, sieťové zdieľania SMB/AFP/NFS
- **Nástroje:** porovnanie priečinkov a súborov, hľadanie súborov a duplicít, kontrolné súčty, čo zaberá miesto, hromadné premenovanie
- **Naplánované zálohy:** v čase, každý deň alebo vo vybrané dni, so starými verziami bokom alebo snímkami s dátumom
- **Prepísať a zmazať** (`F8`) a **vymazanie celého USB kľúča alebo pamäťovej karty**
- **AI:** vlastná ponuka, vlastný API kľúč, MCP pre Claude Desktop a Claude Code, prepis reči na text cez lokálny whisper
- **Terminál:** `rscc` do skriptov a cronu a `rscc ui` – dva panely ako v mc
- **Sieťové zariadenia:** sériová konzola a TFTP nahrávanie/sťahovanie
- Karty, obľúbené, schránka ako vo Finderi, ťahanie myšou, náhľad a úprava súborov
- Šesť jazykov rozhrania (slovenčina, angličtina, čeština, francúzština, španielčina, poľština), svetlý a tmavý vzhľad, téma Norton / Volkov Commander

Všetko podrobne: **[Všetky funkcie](docs/FEATURES.sk.md)**.

**Novinky v 3.1:** **Prepísať a zmazať** (s úprimnou radou podľa druhu disku), úplná dvojpanelová verzia v termináli
(`rscc ui`), **naplánované prenosy a zálohy**, **ochrana sieťových diskov** (nič sa neuloží na lokálny disk, keď
zdieľanie zmizne), viac **AI** (Copilot, usporiadanie priečinka, MCP) a Nastavenia v šiestich kartách.
[Poznámky k vydaniu](https://github.com/Lacike007/rsync-commander/releases/latest)

**Pripravované v ďalšej verzii:** prenos **zo servera na server**, **vymazanie celého USB kľúča alebo karty**,
**ponuka AI** s „čo s označenými“, **prepis reči na text** cez lokálny whisper (správca modelov v Nastaveniach → AI)
a **zoznamy v paneli** (Otvoriť zoznam súborov).

| | |
|---|---|
| ![Ponuka Nástroje](docs/screenshots/sk/tools.png) | ![Porovnanie priečinkov](docs/screenshots/sk/compare.png) |
| **Ponuka Nástroje** | **Porovnanie priečinkov** – smer pri každom súbore |
| ![Čo zaberá miesto](docs/screenshots/sk/space.png) | ![Hľadanie duplicít](docs/screenshots/sk/duplicates.png) |
| **Čo zaberá miesto** | **Hľadanie duplicít** podľa obsahu |
| ![rscc ui – dva panely v termináli](docs/screenshots/sk/terminal-panes.png) | ![príkazy rscc v termináli](docs/screenshots/sk/terminal-commands.png) |
| **`rscc ui`** – dva panely v termináli, aj cez ssh | **`rscc`** v skriptoch a v crone – kopírovanie a overenie kontrolnými súčtami |

![Sériová konzola](docs/screenshots/sk/serial.png)

## Inštalácia

**macOS** (13 alebo novší) a **Linux** – jeden príkaz:

```sh
curl -fsSL https://raw.githubusercontent.com/Lacike007/rsync-commander/main/scripts/get.sh | sh
```

Na Macu si môžete stiahnuť aj `RsyncCommander.zip` z [posledného vydania](https://github.com/Lacike007/rsync-commander/releases/latest).

**Linux** (Ubuntu, Debian, KDE neon, Mint), apt repozitár:

```sh
sudo curl -fsSLo /usr/share/keyrings/rsync-commander.gpg https://lacike007.github.io/rsync-commander/rsync-commander.gpg
sudo curl -fsSLo /etc/apt/sources.list.d/rsync-commander.sources https://lacike007.github.io/rsync-commander/rsync-commander.sources
sudo apt update && sudo apt install rsync-commander
```

**Windows** (10 alebo 11, 64-bit): stiahnite `rsync-commander-<verzia>-windows-x64-setup.exe` zo
[stránky vydaní](https://github.com/Lacike007/rsync-commander/releases/latest) a spustite ho (netreba práva správcu).

Viac: **[docs/INSTALL.sk.md](docs/INSTALL.sk.md)** – požiadavky, iné distribúcie Linuxu, zostavenie zo zdrojákov.

## Dokumentácia

- [Návod](docs/HOWTO.sk.md) – postupy krok za krokom
- [Všetky funkcie](docs/FEATURES.sk.md) – funkcie, použitie, dobré vedieť
- [Podrobnosti o inštalácii](docs/INSTALL.sk.md) – požiadavky, rsync, Linux, Windows
- [Bezpečnosť](SECURITY.sk.md) – ako appka chráni vaše dáta; nahlásenie zraniteľnosti
- [Vývoj](docs/DEVELOPMENT.sk.md) – zostavenie, testy, licencie pribalených súčastí
- `man rscc` – príkaz pre terminál

## Licencia a príspevky

[MIT](LICENSE) – kód môžete voľne používať, upravovať aj šíriť, stačí ponechať text licencie.
Forky a pull requesty sú vítané.

Inštalátor pre Windows obsahuje rsync, OpenSSH a ďalšie programy pod GPL/LGPL z [MSYS2](https://www.msys2.org).
Ich presné zdrojové archívy sú pri každej verzii zverejnené v
[rsync-commander-sources](https://github.com/Lacike007/rsync-commander-sources/releases) a úplný zodpovedajúci
zdrojový kód je k dispozícii aj na požiadanie cez issue. Licencie všetkých pribalených súčastí a poznámky
o ochranných známkach: [docs/DEVELOPMENT.sk.md](docs/DEVELOPMENT.sk.md#licencie-pribalených-súčastí-a-ochranné-známky).

Máte nápad, čo vylepšiť, alebo niečo nefunguje?

- [Návrh alebo chyba](https://github.com/Lacike007/rsync-commander/issues/new/choose) – cez Issues
- [Otázka alebo pripomienka](https://github.com/Lacike007/rsync-commander/discussions) – cez Discussions
