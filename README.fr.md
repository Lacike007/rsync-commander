<img src="docs/icon.png" width="128" align="right" alt="">

# Rsync Commander

Un gestionnaire de fichiers à deux panneaux (dans l’esprit de Total Commander) construit sur `rsync`, pour **macOS**, **Linux** et **Windows**, **avec l’IA quand vous le voulez**.
Transferts avec vérification, serveurs via SSH, sauvegardes planifiées et suppression sécurisée – dans une fenêtre et dans le terminal.
L’IA est facultative et désactivée par défaut ; si vous l’activez, elle propose quoi faire des fichiers sélectionnés et répond à des questions à leur sujet. Site web : **[lacike007.github.io/rsync-commander](https://lacike007.github.io/rsync-commander/fr/)**

**[English](README.md)** · **[Slovensky](README.sk.md)** · **[Čeština](README.cs.md)** · Français · **[Español](README.es.md)** · **[Polski](README.pl.md)**

**❓ [Guide pratique](docs/HOWTO.md)** – des recettes pas à pas ; le même guide s’ouvre avec le bouton **?** dans la fenêtre de l’app.

![Rsync Commander : deux panneaux, cinq photos sélectionnées pour la sauvegarde](docs/screenshots/fr/main.png)
<sub>Linux (KDE), apparence sombre ; les fenêtres macOS et Windows ont la même disposition.</sub>

## Une IA facultative, selon vos conditions

Vous n’avez pas besoin de l’IA pour utiliser Rsync Commander : elle est désactivée par défaut et l’application fonctionne pleinement sans elle. Si vous l’activez,
elle vous aide dans ce que vous faites déjà avec vos fichiers – et elle n’agit jamais seule.

- **Que faire de la sélection ?** Dites ce que vous voulez (« prépare ça pour l’envoyer à un client ») et l’IA
  propose des étapes parmi un ensemble fixe que l’app sait faire – nouveau dossier, ZIP, PDF, conversion d’images,
  reconnaissance de texte, sommes de contrôle, copie vers l’autre panneau. Vous les vérifiez et décochez ce que vous
  voulez ; rien n’est supprimé ni écrasé. Seuls les noms, les types et les tailles sont envoyés.
- **Des réponses directement dans l’app :** résumer, traduire, décrire des photos, noms d’après le contenu dans le
  renommage par lot, trier un dossier en désordre (avec annulation), résumer une comparaison de dossiers, expliquer un
  transfert échoué ; décrivez une recherche, des exclusions ou une planification avec des mots et l’IA remplit le formulaire.
- **Votre clé, votre choix :** Claude, OpenAI ou Gemini avec votre propre clé API, ou un modèle local (Ollama, LM Studio)
  pour que rien ne quitte l’ordinateur. Sans clé : Claude, ChatGPT ou Gemini dans le navigateur, ou Claude Code,
  Gemini CLI, Codex dans le dossier. Désactivée tant que vous ne l’activez pas ; les fichiers ne partent qu’au clic sur Envoyer.
- **Claude peut utiliser l’app** via MCP (`rscc mcp`) : sauvegarder, copier, vérifier, « quel transfert a échoué aujourd’hui et pourquoi ? »
- **Transcription vocale** avec un whisper local – aucun audio n’est envoyé.
- **Traduction hors ligne** de documents, de sous-titres (aussi ceux des vidéos MKV), de PDF et d’images avec un modèle Ollama local – rien ne quitte l’ordinateur.

| | |
|---|---|
| ![Que faire de la sélection ? (IA)](docs/screenshots/fr/ai-plan.png) | ![Réponse de l’IA dans l’app](docs/screenshots/fr/ai-answer.png) |
| **Que faire de la sélection ?** – étapes proposées, exécutées seulement après votre vérification | **Des réponses directement dans l’app** avec votre propre clé |

## Fonctionnalités

- **Transferts :** copier, déplacer, miroir (`--delete`), vérification par somme de contrôle, pause, annulation et reprise, limite de débit modifiable à la volée
- **Serveurs via SSH :** parcourir, envoyer et télécharger directement dans un panneau, transfert **de serveur à serveur**, partages réseau SMB/AFP/NFS ; l’espace libre d’un serveur est affiché
- **Stockage cloud** via rclone : S3, OneDrive, Dropbox, Google Drive et Proton Drive (expérimental) s’ouvrent dans un panneau ; copie dans les deux sens, et le résultat dit honnêtement si les sommes de contrôle ou seulement les tailles ont été vérifiées (Google Drive via rclone peut ne pas fonctionner, [détails](docs/HOWTO.md#google-drive-three-ways))
- **Outils :** comparer des dossiers et des fichiers, rechercher des fichiers et des doublons, sommes de contrôle, espace utilisé, renommage par lot
- **Sauvegardes planifiées :** à une heure donnée, chaque jour ou certains jours de la semaine, avec conservation des anciennes versions ou instantanés datés
- **Sauvegardes sur disque :** les dossiers choisis sont sauvegardés quand vous connectez un disque externe, une clé USB ou une carte SD ; les versions précédentes des fichiers modifiés sont conservées (sans chiffrement), [mode d’emploi](docs/HOWTO.md#backups-to-a-disk)
- **Écraser et supprimer** (`F8`) et **effacement ou renommage d’une clé USB, d’une carte mémoire ou d’un disque externe entier**
- **IA :** menu dédié, votre propre clé API ou un modèle local, MCP pour Claude Desktop et Claude Code, transcription vocale (voir ci-dessus)
- **Terminal :** `rscc` pour les scripts et cron, et `rscc ui` – deux panneaux comme mc
- **Envoyer vers une TV ou un projecteur :** vidéos, musique, photos et diaporamas sans câble (DLNA et Chromecast), commandés depuis l’ordinateur
- **Outils PDF et vidéos :** diviser, extraire des pages, pivoter, réduire, verrouiller et déverrouiller des PDF ; garder les pistes audio et les sous-titres choisis des vidéos MKV, aussi pour plusieurs vidéos à la fois (les logiciels gratuits Ghostscript et MKVToolNix sont seulement appelés, pas fournis)
- **Équipements réseau :** console série et envoi/téléchargement TFTP
- Onglets, favoris, presse-papiers à la façon du Finder, glisser-déposer, aperçu, informations sur un fichier et édition
- Six langues d’interface (anglais, slovaque, tchèque, français, espagnol, polonais), thèmes clair et sombre, un thème Norton / Volkov Commander

Chaque fonctionnalité en détail : **[Toutes les fonctionnalités](docs/FEATURES.md)**. Sur le site : [tout ce qu’il sait faire](https://lacike007.github.io/rsync-commander/fr/features.html) et [comment il est testé](https://lacike007.github.io/rsync-commander/fr/features.html#testing).

**Nouveautés de la 3.6.0 :** **sauvegardes sur disque** qui démarrent à la connexion du disque et conservent les versions
précédentes des fichiers modifiés ; l’application Mac contient son propre **GNU rsync** et n’utilise plus l’`openrsync`
intégré à macOS (avec lui, un déplacement peut rester bloqué indéfiniment et un miroir avec anciennes versions peut
supprimer des fichiers sans les conserver tout en annonçant une réussite) ; et des corrections de **cas où des fichiers
pouvaient être perdus** ou un transfert était annoncé terminé alors qu’il manquait quelque chose.
[Notes de version](https://github.com/Lacike007/rsync-commander/releases/latest)

| | |
|---|---|
| ![Menu contextuel d’un document avec les actions rapides : compresser, créer un PDF, traduire](docs/screenshots/fr/context-menu.png) | ![Actions rapides pour trois photos : compresser, convertir, PDF, reconnaître le texte, pivoter, traduire](docs/screenshots/fr/context-image.png) |
| **Clic droit sur un document** | **Clic droit sur des photos** |
| ![Actions rapides pour l’enregistrement d’un cours : transcription, pistes audio et sous-titres, traduction](docs/screenshots/fr/context-media.png) | ![Menu contextuel avec le sous-menu IA : interroger sur les fichiers sélectionnés ou ouvrir un agent IA dans le dossier](docs/screenshots/fr/context-ai.png) |
| **Clic droit sur une vidéo** | **L’IA au clic droit** |
| ![Outils audio et vidéo : l’un manque, avec la commande d’installation, un autre utilise votre propre chemin](docs/screenshots/fr/helper-media.png) | ![Proposition de tri de huit fichiers dans quatre dossiers, chaque ligne peut être décochée](docs/screenshots/fr/ai-tidy.png) |
| **Elle vérifie ses outils auxiliaires** | **Trier un dossier** |
| ![Menu IA](docs/screenshots/fr/ai-menu.png) | ![Réglages – IA avec clé](docs/screenshots/fr/settings-ai.png) |
| **Menu IA** à côté d’Outils | **Réglages → IA** – Claude, OpenAI, Gemini ou un modèle local |
| ![Menu Outils](docs/screenshots/fr/tools.png) | ![Comparaison de dossiers](docs/screenshots/fr/compare.png) |
| **Menu Outils** | **Comparaison de dossiers** – choisissez le sens pour chaque fichier |
| ![Ce qui prend de la place](docs/screenshots/fr/space.png) | ![Recherche de doublons](docs/screenshots/fr/duplicates.png) |
| **Ce qui prend de la place** | **Recherche de doublons** par contenu |
| ![Informations sur une vidéo : durée, résolution, pistes audio, sous-titres](docs/screenshots/fr/info.png) | ![Envoyer vers une TV ou un projecteur : liste des appareils](docs/screenshots/fr/send-tv.png) |
| **Informations** sur un fichier (Alt+Entrée), ici une vidéo | **Envoyer vers une TV ou un projecteur** sans câble |
| ![Traduction de sous-titres : langue cible, ton et modèle local](docs/screenshots/fr/translate.png) | ![Transcription terminée avec le texte, le fichier enregistré et le bouton Afficher dans le panneau](docs/screenshots/fr/transcribe.png) |
| **Traduction hors ligne** de sous-titres et de documents | **La parole en texte,** sur votre ordinateur |
| ![Un dossier du cloud dans le panneau de gauche, à côté d’une sauvegarde locale](docs/screenshots/fr/cloud-pane.png) | ![Fenêtre Fonctions et modules avec l’état de chaque groupe de fonctions](docs/screenshots/fr/features.png) |
| **Un dossier du cloud dans un panneau,** copie dans les deux sens | **Fonctions et modules :** ce qui est prêt et ce qui manque |
| ![rscc ui – deux panneaux dans le terminal](docs/screenshots/fr/terminal-panes.png) | ![Commandes rscc dans le terminal](docs/screenshots/fr/terminal-commands.png) |
| **`rscc ui`** – deux panneaux dans le terminal, aussi via ssh | **`rscc`** dans les scripts et cron – copie et vérification par sommes de contrôle |

![Console série](docs/screenshots/fr/serial.png)

## Installation

**macOS** (13 ou plus récent) et **Linux** – une seule commande :

```sh
curl -fsSL https://raw.githubusercontent.com/Lacike007/rsync-commander/main/scripts/get.sh | sh
```

Sur Ubuntu 24.04 et Linux Mint 22 (même base), la commande unique fonctionne aussi : ces systèmes n'ont pas de paquets PySide6, l'application est donc installée depuis le tar.gz avec son propre environnement Python. Les nouvelles versions n'arrivent alors pas par apt : l'application les signale et ouvre la page de la version, ou relancez la commande.

Sur Mac, vous pouvez aussi télécharger `RsyncCommander.zip` depuis la [dernière version](https://github.com/Lacike007/rsync-commander/releases/latest).

**Linux** (Debian 13+, Ubuntu 25.04+, KDE neon – systèmes qui fournissent PySide6), dépôt apt, étapes manuelles :

```sh
sudo curl -fsSLo /usr/share/keyrings/rsync-commander.gpg https://lacike007.github.io/rsync-commander/rsync-commander.gpg
sudo curl -fsSLo /etc/apt/sources.list.d/rsync-commander.sources https://lacike007.github.io/rsync-commander/rsync-commander.sources
sudo apt update && sudo apt install rsync-commander
```

**Windows** (10 ou 11, 64 bits) : téléchargez `rsync-commander-<version>-windows-x64-setup.exe` depuis la
[page des versions](https://github.com/Lacike007/rsync-commander/releases/latest) et lancez-le (aucun droit administrateur requis).

**Windows sur ARM** (ARM64, p. ex. portables Snapdragon) : téléchargez plutôt `rsync-commander-<version>-windows-arm64-setup.exe` – version native (portable : `…-windows-arm64-portable.zip`, `…-windows-arm64-cli-portable.zip`). Les rsync, ssh et bsdtar fournis sont des programmes x64 que Windows exécute en émulation. L’installateur x64 fonctionne aussi sur ARM.

**Version portable** (Windows et Linux, sans installation – même depuis une clé USB) : décompressez
`rsync-commander-<version>-windows-x64-portable.zip` ou `rsync-commander-<version>-linux-x86_64-portable.tar.gz` et
lancez `Rsync Commander.exe` ou `./rsync-commander`. Les réglages, les favoris et les journaux restent dans le dossier
`data` à côté, l’enregistrement des mots de passe des serveurs est désactivé par défaut et les favoris sur la clé
fonctionnent même si elle reçoit une autre lettre de lecteur. Au premier lancement, SmartScreen de Windows avertit que
le programme n’est pas signé (Informations complémentaires → Exécuter quand même). Le zip pour Mac s’exécute déjà depuis
n’importe où. Pour le terminal seul (rscc avec ses deux panneaux, sans fenêtre), plus léger : `…-windows-x64-cli-portable.zip` et `…-linux-x86_64-cli-portable.tar.gz`. Détails : `portable.txt` dans l’archive.

**AppImage** (Linux x86_64, un seul fichier, avec son propre Python et Qt) : `chmod +x rsync-commander-<version>-linux-x86_64.AppImage && ./rsync-commander-<version>-linux-x86_64.AppImage` – il faut rsync et ssh du système et FUSE (ou `--appimage-extract-and-run`) ; voir [docs/INSTALL.md](docs/INSTALL.md#appimage-linux-x86_64).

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
- E-mail (sans compte GitHub): <rsynccommander.relapse181@passmail.net>
