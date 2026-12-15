<img src="docs/icon.png" width="128" align="right" alt="">

# Rsync Commander

Un gestionnaire de fichiers à deux panneaux (dans l’esprit de Total Commander) construit sur `rsync`, pour **macOS**, **Linux** et **Windows**.
Transferts avec vérification, serveurs via SSH, sauvegardes planifiées, suppression sécurisée et aide IA facultative – dans une fenêtre et dans le terminal.

**[English](README.md)** · **[Slovensky](README.sk.md)** · **[Čeština](README.cs.md)** · Français · **[Español](README.es.md)** · **[Polski](README.pl.md)**

**❓ [Guide pratique](docs/HOWTO.md)** – des recettes pas à pas ; le même guide s’ouvre avec le bouton **?** dans la fenêtre de l’app.

![Rsync Commander : deux panneaux, cinq photos sélectionnées pour la sauvegarde](docs/screenshots/en/main.png)
<sub>Linux (KDE), apparence sombre ; les fenêtres macOS et Windows ont la même disposition.</sub>

## Fonctionnalités

- **Transferts :** copier, déplacer, miroir (`--delete`), vérification par somme de contrôle, pause, annulation et reprise, limite de débit modifiable à la volée
- **Serveurs via SSH :** parcourir, envoyer et télécharger directement dans un panneau, transfert **de serveur à serveur**, partages réseau SMB/AFP/NFS
- **Outils :** comparer des dossiers et des fichiers, rechercher des fichiers et des doublons, sommes de contrôle, espace utilisé, renommage par lot
- **Sauvegardes planifiées :** à une heure donnée, chaque jour ou certains jours de la semaine, avec conservation des anciennes versions ou instantanés datés
- **Écraser et supprimer** (`F8`) et **effacement d’une clé USB ou d’une carte mémoire entière**
- **IA :** menu dédié, votre propre clé API, MCP pour Claude Desktop et Claude Code, transcription vocale avec un whisper local
- **Terminal :** `rscc` pour les scripts et cron, et `rscc ui` – deux panneaux comme mc
- **Équipements réseau :** console série et envoi/téléchargement TFTP
- Onglets, favoris, presse-papiers à la façon du Finder, glisser-déposer, aperçu et édition
- Six langues d’interface (anglais, slovaque, tchèque, français, espagnol, polonais), thèmes clair et sombre, un thème Norton / Volkov Commander

Chaque fonctionnalité en détail : **[Toutes les fonctionnalités](docs/FEATURES.md)**.

**Nouveautés de la 3.1 :** **Écraser et supprimer** (avec des conseils honnêtes selon le disque), une version
terminal complète à deux panneaux (`rscc ui`), **transferts et sauvegardes planifiés**, **sécurité des disques réseau**
(rien n’est écrit sur le disque local quand un partage disparaît), plus d’**IA** (Copilot, tri d’un dossier, MCP) et des
Réglages en six onglets.
[Notes de version](https://github.com/Lacike007/rsync-commander/releases/latest)

**Dans la prochaine version :** transfert **de serveur à serveur**, **effacement d’une clé USB ou d’une carte mémoire
entière**, un **menu IA** avec « que faire des éléments sélectionnés », la **transcription vocale** avec un whisper local
(gestionnaire de modèles dans Réglages → IA) et des **listes dans un panneau** (Ouvrir une liste de fichiers).

| | |
|---|---|
| ![Menu Outils](docs/screenshots/en/tools.png) | ![Comparaison de dossiers](docs/screenshots/en/compare.png) |
| **Menu Outils** | **Comparaison de dossiers** – choisissez le sens pour chaque fichier |
| ![Ce qui prend de la place](docs/screenshots/en/space.png) | ![Recherche de doublons](docs/screenshots/en/duplicates.png) |
| **Ce qui prend de la place** | **Recherche de doublons** par contenu |
| ![rscc ui – deux panneaux dans le terminal](docs/screenshots/en/terminal-panes.png) | ![Commandes rscc dans le terminal](docs/screenshots/en/terminal-commands.png) |
| **`rscc ui`** – deux panneaux dans le terminal, aussi via ssh | **`rscc`** dans les scripts et cron – copie et vérification par sommes de contrôle |

![Console série](docs/screenshots/en/serial.png)

## Installation

**macOS** (13 ou plus récent) et **Linux** – une seule commande :

```sh
curl -fsSL https://raw.githubusercontent.com/Lacike007/rsync-commander/main/scripts/get.sh | sh
```

Sur Mac, vous pouvez aussi télécharger `RsyncCommander.zip` depuis la [dernière version](https://github.com/Lacike007/rsync-commander/releases/latest).

**Linux** (Ubuntu, Debian, KDE neon, Mint), dépôt apt :

```sh
sudo curl -fsSLo /usr/share/keyrings/rsync-commander.gpg https://lacike007.github.io/rsync-commander/rsync-commander.gpg
sudo curl -fsSLo /etc/apt/sources.list.d/rsync-commander.sources https://lacike007.github.io/rsync-commander/rsync-commander.sources
sudo apt update && sudo apt install rsync-commander
```

**Windows** (10 ou 11, 64 bits) : téléchargez `rsync-commander-<version>-windows-x64-setup.exe` depuis la
[page des versions](https://github.com/Lacike007/rsync-commander/releases/latest) et lancez-le (aucun droit administrateur requis).

Plus de détails : **[docs/INSTALL.md](docs/INSTALL.md)** – prérequis, autres distributions Linux, compilation depuis les sources.

## Documentation

Les documents ci-dessous sont en anglais.

- [How-to guide](docs/HOWTO.md) – recettes pas à pas
- [All features](docs/FEATURES.md) – fonctionnalités, utilisation, bon à savoir
- [Installation details](docs/INSTALL.md) – prérequis, rsync, Linux, Windows
- [Security](SECURITY.md) – comment l’app protège vos données ; signaler une vulnérabilité
- [Development](docs/DEVELOPMENT.md) – compilation, tests, licences des composants inclus
- `man rscc` – la commande du terminal

## Licence et contributions

[MIT](LICENSE) – utilisez, modifiez et redistribuez le code librement ; conservez simplement le texte de la licence.
Les forks et pull requests sont les bienvenus.

L’installateur Windows inclut rsync, OpenSSH et d’autres programmes GPL/LGPL issus de [MSYS2](https://www.msys2.org).
Leurs archives sources exactes sont publiées pour chaque version dans
[rsync-commander-sources](https://github.com/Lacike007/rsync-commander-sources/releases), et le code source
correspondant complet est aussi disponible sur demande via une issue. Licences de tous les composants inclus et
mentions sur les marques : [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md#licenses-of-bundled-components-and-trademarks).

Une idée ou un problème ?

- [Suggestion ou bug](https://github.com/Lacike007/rsync-commander/issues/new/choose) – via Issues
- [Question ou commentaire](https://github.com/Lacike007/rsync-commander/discussions) – via Discussions
