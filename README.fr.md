<img src="docs/icon.png" width="128" align="right" alt="">

# Rsync Commander

Un gestionnaire de fichiers à deux panneaux (dans l’esprit de Total Commander) construit sur `rsync`, pour **macOS**
(avec intégration au menu contextuel du Finder et progression dans la barre des menus), **[Linux](#linux-kde-et-autres-environnements)**
et **[Windows](#windows)**.

**[English](README.md)** · **[Slovensky](README.sk.md)** · **[Čeština](README.cs.md)** · Français · **[Español](README.es.md)** · **[Polski](README.pl.md)**

**❓ [Guide pratique](docs/HOWTO.md)** (en anglais) – recettes pas à pas : copie vers un disque externe,
déplacements sûrs, sauvegardes en miroir, vérification, SSH, favoris, dépannage. Le même guide
s’ouvre avec le bouton **?** de la fenêtre de l’app.

![Rsync Commander : deux panneaux, cinq photos sélectionnées pour la sauvegarde](docs/screenshots/en/main.png)
<sub>Linux (KDE), apparence sombre ; les fenêtres macOS et Windows ont la même disposition.</sub>

**Nouveautés de la 3.1 :** **Écraser et supprimer** (avec des conseils honnêtes selon le type de disque), une version terminal
complète à deux panneaux (`rscc ui`), **transferts et sauvegardes planifiés**, **protection des disques réseau** (rien n’est
écrit sur le disque local quand un partage disparaît), plus d’**IA** (Copilot, tri d’un dossier, MCP) et des Réglages en six onglets.
[Notes de version](https://github.com/Lacike007/rsync-commander/releases/latest)

**Prévu dans la prochaine version :** transfert **de serveur à serveur**, **effacement d’une clé USB ou d’une carte mémoire entière**, un
**menu IA** avec « que faire des éléments sélectionnés », **transcription vocale** avec un whisper local (gestionnaire de modèles dans
Réglages → IA) et **listes dans un panneau** (Ouvrir une liste de fichiers).

- copie, déplacement, miroir (`--delete`) et vérification par sommes de contrôle
- demande avant d’écraser : liste les fichiers déjà présents dans la destination et différents, avec les tailles des deux côtés
- une limite de débit modifiable pendant un transfert
- pause, annulation et reprise des transferts interrompus
- progression dans la fenêtre (ligne d’état et volet repliable avec la sortie de rsync), dans une fenêtre Transferts, dans la barre des menus, sur l’icône du Dock et, en option, dans le Terminal
- créer, renommer et supprimer des dossiers directement dans les panneaux ; favoris modifiables
- **Écraser et supprimer** (`F8`) : les fichiers sont écrasés avant d’être supprimés – fiable sur les clés USB, les cartes mémoire et les disques durs ; sur les SSD, les systèmes de fichiers à copie sur écriture, les disques réseau et les dossiers cloud, l’app dit honnêtement qu’elle ne garantit rien. Voir [Overwrite and Delete](docs/HOWTO.md#overwrite-and-delete)
- comparaison de dossiers avec aperçu : pour chaque fichier, vous choisissez s’il est transféré et dans quel sens
- tâches enregistrées (p. ex. une sauvegarde régulière en un clic), file d’attente de transferts facultative
- presse-papiers comme dans le Finder (`⌘C`, `⌘V`, `⌥⌘V`), glisser-déposer entre panneaux et depuis/vers le Finder
- onglets dans les panneaux, historique précédent/suivant, filtre rapide, tailles des dossiers, recherche de fichiers, renommage par lot, Terminal ou SSH dans le dossier ouvert
- interface en anglais, slovaque, tchèque, français, espagnol et polonais, modifiable à tout moment
- apparence claire et sombre, ou celle du système ; un thème Norton / Volkov Commander (panneaux bleus, en-têtes jaunes, cadre double) et des couleurs personnalisées
- ouverture des fichiers dans leurs apps par défaut, aperçu avec Espace (Quick Look), modification dans un éditeur avec F4 – y compris pour les fichiers sur un serveur
- serveurs via SSH : navigation directement dans un panneau, envoi et téléchargement, fichiers de clé, mots de passe dans le Trousseau macOS, import des sites FileZilla ; partages réseau SMB/AFP/NFS
- **de serveur à serveur :** le serveur A dans un panneau, le serveur B dans l’autre, `F5` – rsync s’exécute sur A et envoie directement vers B (avec la clé d’hôte de B épinglée), ou via cet ordinateur quand A ne peut pas joindre B. Voir [Transfer from one server to another](docs/HOWTO.md#transfer-from-one-server-to-another)
- éventuellement sans icône dans la barre des menus – comme une app ordinaire du Dock
- **Outils :** comparer des dossiers et des fichiers, rechercher des fichiers et des doublons, renommage par lot, modifier la date et les attributs,
  sommes de contrôle (SHA-256, SHA-1, MD5, SHA-512, CRC32), tailles des dossiers et ce qui occupe de l’espace – aussi sur des serveurs via SSH
- **Transferts et sauvegardes planifiés :** dans 10 minutes, à une heure donnée, chaque jour, certains jours de la semaine ou toutes les N heures ;
  une seule copie à jour, anciennes versions conservées à part, ou instantanés datés (liens physiques, conservation des N derniers) ; nouvelles tentatives
  quand le serveur ou le disque est absent, maintient l’ordinateur éveillé. Voir [Scheduled transfers](docs/HOWTO.md#scheduled-transfers-and-backups)
- **Pour les équipements réseau :** console série via un câble USB et envoi/réception TFTP (firmware, configurations)
- **Effacer une clé USB ou une carte mémoire entière :** chaque secteur est écrasé par des zéros, puis une nouvelle partition exFAT/FAT32 est créée ; seuls les clés USB et les cartes sont proposées, jamais les disques internes ou de sauvegarde (menu Outils ; `rscc wipe-device`)
- **Listes dans un panneau :** résultats de recherche, doublons, différences d’une comparaison de dossiers ou liste de chemins en texte (menu Panneau sous macOS, Fichier sous Linux et Windows → *Ouvrir une liste de fichiers…*) affichés comme un panneau depuis lequel vous pouvez copier, déplacer ou supprimer
- **IA** (menu dédié dans la barre des menus) : interroger Claude, ChatGPT ou Gemini sur les fichiers sélectionnés, ouvrir un agent IA (Claude Code, Gemini CLI, Codex)
  dans le dossier, ou utiliser votre propre clé API pour obtenir des réponses directement dans l’app – y compris « que faire des éléments sélectionnés » (l’IA propose
  des étapes sûres comme ZIP, PDF, nouveau dossier ; rien ne s’exécute avant que vous l’ayez examiné) ; transcription vocale avec un whisper installé localement (les modèles sont téléchargés et gérés dans Réglages → IA → Transcription vocale) ; Claude Desktop et Claude Code peuvent utiliser
  Rsync Commander comme outil via MCP (`rscc mcp` : « sauvegarde Documents sur le serveur et vérifie-la », « quel transfert
  a échoué aujourd’hui et pourquoi ? »)
- **Dans le terminal :** `rscc` (paquet `rsync-commander-cli` sur les serveurs Linux) – copier, déplacer, mettre en miroir et vérifier depuis
  un script ou cron, avec le même moteur, les mêmes favoris et mots de passe que la fenêtre, p. ex. `rscc copy ~/Photos +backup` ;
  `rscc rm` supprime vers la Corbeille, définitivement ou avec écrasement ; `rscc ui` ouvre deux panneaux comme mc (file d’attente, archives comme dossiers, comparaison, renommage par lot, doublons).
  Voir [Terminal and scripts](docs/HOWTO.md#terminal-and-scripts-rscc) et `man rscc`

| | |
|---|---|
| ![Menu Outils](docs/screenshots/en/tools.png) | ![Comparaison de dossiers](docs/screenshots/en/compare.png) |
| **Menu Outils** | **Comparaison de dossiers** – choisissez le sens pour chaque fichier |
| ![Ce qui occupe de l’espace](docs/screenshots/en/space.png) | ![Rechercher les doublons](docs/screenshots/en/duplicates.png) |
| **Ce qui occupe de l’espace** | **Rechercher les doublons** par contenu |
| ![rscc ui – deux panneaux dans le terminal](docs/screenshots/en/terminal-panes.png) | ![commandes rscc dans le terminal](docs/screenshots/en/terminal-commands.png) |
| **`rscc ui`** – deux panneaux dans le terminal, y compris via ssh | **`rscc`** dans les scripts et cron – copier et vérifier avec des sommes de contrôle |

![Console série](docs/screenshots/en/serial.png)

## Prérequis

| Quoi | Nécessaire | Remarque |
|---|---|---|
| macOS | 13 ou plus récent, Apple Silicon ou Intel | |
| rsync sur votre Mac | **rien à installer** – l’app fonctionne avec l’`openrsync` intégré à macOS | limité : la progression n’est qu’une estimation, et les chemins de serveur contenant des espaces ou des caractères spéciaux sont refusés |
| rsync 3.1 ou plus récent | **recommandé** (`brew install rsync`) | l’app propose de l’installer au premier lancement, voir [Installer rsync](#installer-rsync) |
| Homebrew | uniquement pour installer le rsync récent | le bouton *Installer* le met aussi en place s’il manque |
| Archives | **rien à installer** – le `tar` intégré à macOS lit zip, tar (gz, bz2, xz, zst), 7z, rar, cab, lha, cpio, xar, deb, rpm | `arj`, et les fichiers 7z / rar que tar ne sait pas lire, nécessitent 7-Zip (`brew install sevenzip`) |
| Outils facultatifs | whisper.cpp et ffmpeg (transcription vocale), LibreOffice (documents en PDF), 7-Zip | utilisés uniquement s’ils sont installés ; **Outils auxiliaires…** les liste avec la commande d’installation |
| Pour les serveurs | accès SSH au serveur et `rsync` installé **sur le serveur** | les tailles de dossiers, la recherche et le renommage par lot utilisent aussi les commandes standard `du`, `find`, `mv` et `stat` du serveur |
| Pour compiler depuis les sources | Command Line Tools (`xcode-select --install`) | Xcode complet n’est pas nécessaire |

Rien d’autre n’est nécessaire – l’app n’installe rien d’elle-même. **Outils auxiliaires…** dans le menu de l’app
(et dans les Réglages) indique lesquels de ces outils sont installés et comment ajouter ceux qui manquent ; la fenêtre
s’ouvre d’elle-même au premier lancement si un outil recommandé manque.

## Installation

### Une seule commande (macOS et Linux)

```sh
curl -fsSL https://raw.githubusercontent.com/Lacike007/rsync-commander/main/scripts/get.sh | sh
```

Sur le Mac, elle télécharge l’app depuis la dernière version, vérifie son SHA-256 et la place dans
Applications (téléchargée par curl, elle ne porte pas d’indicateur de quarantaine et s’ouvre donc sans être bloquée). Sous
Linux avec apt (Ubuntu, Debian, KDE neon, Mint), elle ajoute le dépôt signé et installe le paquet
– les versions suivantes arrivent avec les mises à jour du système. Sous Fedora, RHEL (dnf/yum), openSUSE (zypper) et Arch Linux
(pacman), elle installe les dépendances avec le gestionnaire de paquets et l’app depuis le tar.gz dans
`~/.local` (à lancer en utilisateur normal ; sudo demande le mot de passe). Les téléchargements sont vérifiés d’après le
manifeste signé de la version (Ed25519 ; la clé publique est dans le script, pas dans la version). Cela nécessite
OpenSSL 3 (sur le Mac `brew install openssl@3`) ou python3 ; si aucun des deux n’est trouvé, l’installateur s’arrête
au lieu de continuer silencieusement – relancez-le avec `RSC_GET_UNVERIFIED=1` pour accepter le seul SHA-256 de la
version. Lisez d’abord le script si vous le souhaitez :
[`scripts/get.sh`](scripts/get.sh).

### App précompilée

1. Téléchargez `RsyncCommander.zip` depuis la [dernière version](https://github.com/Lacike007/rsync-commander/releases/latest)
   et décompressez-le. L’app fonctionne sur Apple Silicon et Intel, macOS 13 ou plus récent.
   Depuis la version 2.4, chaque version indique dans ses notes la somme SHA-256 du zip
   (et sous la forme `RsyncCommander.zip.sha256`) ; comparez-la avec `shasum -a 256 RsyncCommander.zip`.
2. Déplacez `Rsync Commander.app` dans votre dossier Applications. Certaines versions antérieures étaient
   installées sous un autre nom d’app ; supprimez cette ancienne copie lors de la mise à jour.
   Les réglages, favoris, journaux et mots de passe enregistrés sont repris au premier lancement.
3. L’app n’est pas signée avec un certificat Apple ; macOS la bloque donc au premier lancement.
   Autorisez-la dans Réglages Système → Confidentialité et sécurité → *Ouvrir quand même*, ou exécutez :
   ```sh
   xattr -dr com.apple.quarantine "/Applications/Rsync Commander.app"
   ```
4. Lancez-la. Les entrées du menu contextuel du Finder s’enregistrent d’elles-mêmes (parfois seulement après
   `killall Finder`).

### Depuis les sources

Il vous faut macOS 13 ou plus récent et les Command Line Tools (`xcode-select --install`). Xcode complet
n’est pas nécessaire.

```sh
git clone https://github.com/Lacike007/rsync-commander.git
cd rsync-commander
./scripts/build.sh install
```

Le script compile l’app, l’installe dans `~/Applications/Rsync Commander.app`, enregistre les entrées du
menu contextuel du Finder et la lance. macOS demande l’autorisation la première fois que l’app
accède à des dossiers protégés (Documents, disques externes).

## Installer rsync

macOS ne fournit que `openrsync`, qui ne sait pas indiquer la progression globale (`--info=progress2`). L’
app fonctionne avec lui, mais le pourcentage n’est qu’une estimation fondée sur le nombre de fichiers et il n’y a pas
de temps restant. rsync 3.1 ou plus récent est recommandé.

**En un clic :** si l’app ne trouve pas de rsync moderne, elle propose un bouton *Installer* à l’ouverture de la
fenêtre. La même option se trouve dans le menu de l’icône de la barre des menus (*Installer un rsync plus récent…*). Une fenêtre
du Terminal s’ouvre et lance l’installation – si Homebrew manque aussi, il est installé d’abord
(il demande le mot de passe de votre Mac).

**Manuellement :**

1. Installez [Homebrew](https://brew.sh) si vous ne l’avez pas :
   ```sh
   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
   ```
2. Installez rsync :
   ```sh
   brew install rsync
   ```
3. Revenez dans l’app – elle trouve toute seule le nouveau rsync (elle cherche dans `/opt/homebrew/bin` et
   `/usr/local/bin`).

Pour utiliser un rsync situé ailleurs :

```sh
defaults write local.rsynccommander rsyncPath /path/to/rsync
```

## Utilisation

La fenêtre s’ouvre dès le lancement de l’app ; après l’avoir fermée, rouvrez-la depuis l’icône de la barre des menus. Ou depuis le Finder : sélectionnez des fichiers ou des dossiers → clic droit
→ **Services** → *Rsync : Copier vers… / Déplacer vers… / Miroir vers… / Vérifier par rapport à…*. Le dossier contenant
les éléments sélectionnés s’ouvre dans le panneau de gauche.

Le **panneau actif** (celui sur lequel vous avez cliqué en dernier ; son chemin est en gras) est la source, l’**autre panneau** est la destination. La
flèche sur les boutons indique le sens.

| Action | Ce qu’elle fait |
| --- | --- |
| Copier | copie les éléments sélectionnés vers l’autre panneau ; ne supprime rien dans la destination |
| Déplacer | copie, puis supprime de la source (avec la vérification activée, seulement après son succès) |
| Miroir | fait de la destination une copie exacte de la source – **supprime** les fichiers en trop |
| Vérifier | ne copie rien ; compare les sommes de contrôle et liste les différences |
| Nouveau dossier | crée un dossier dans le panneau actif (`a/b/c` crée des dossiers imbriqués) |
| Renommer | renomme l’élément sélectionné dans le panneau actif |
| Supprimer | place les éléments sélectionnés dans la Corbeille ou les supprime définitivement, dossiers compris |

Sans sélection, Miroir et Vérifier agissent sur des dossiers entiers : le contenu du panneau actif
par rapport au contenu de l’autre. Avec une sélection, uniquement sur les éléments sélectionnés.

| Touche | |
| --- | --- |
| `Tab` | changer de panneau |
| `Enter`, double-clic, `⌘O` | ouvrir un dossier ; ouvrir un fichier dans son app par défaut |
| `Space` ou `⌘Y` | aperçu Quick Look, comme dans le Finder |
| `⌫`, ou `Enter` sur la ligne `..` | un niveau plus haut |
| `⌘[` / `⌘]` | dossier précédent / suivant (historique) |
| `⌘C`, `⌘V`, `⌥⌘V` | copier dans le presse-papiers, coller, déplacer ici |
| `⌘F` | filtrer les noms dans le panneau (`Esc` efface le filtre) |
| `⌥⌘I` | calculer les tailles des dossiers |
| `⇧⌘.` | afficher ou masquer les fichiers masqués (aussi la case *Fichiers masqués*) |
| `⌘T`, `⌘W`, `⌃Tab` | nouvel onglet, fermer l’onglet, onglet suivant |
| `⌘D` | comparer les dossiers des panneaux |
| `⇧⌘F` | rechercher des fichiers |
| `⇧⌘R` | renommer la sélection par lot |
| `⌥⌘T` | Terminal (SSH sur un serveur) dans le dossier ouvert |
| `⌘S` | enregistrer le transfert comme tâche |
| `F5` / `F6` | copier / déplacer |
| `F4` | modifier le fichier dans un éditeur (aussi directement sur un serveur) |
| `F2` ou `⇧F6` | renommer |
| `F7` ou `⇧⌘N` | nouveau dossier |
| `F8` ou `⌘⌫` | supprimer |
| `⌘R` | actualiser |
| saisie de texte | aller à un nom |

Un panneau se rafraîchit de lui-même quand une autre app enregistre, renomme ou supprime quelque chose dans le dossier qu’il
affiche (par exemple un téléchargement terminé) ; la sélection et la position de défilement sont conservées. Cela fonctionne
pour les dossiers locaux ; les panneaux affichant un serveur ou une archive s’actualisent avec `⌘R`.

**Favoris :** clic droit sur un dossier → *Ajouter aux favoris* ou *Retirer des favoris* ; si le
dossier y est déjà, le menu l’indique. Un clic droit sur un espace vide s’applique au dossier
actuellement ouvert dans le panneau. Le bouton en forme de dossier à gauche du chemin ouvre la liste des
favoris, des volumes montés et des destinations récentes ; vous pouvez aussi y rétablir la liste par défaut et, sous
*Modifier les favoris…*, changer le nom et le chemin d’un élément et, pour un serveur, son
adresse, son utilisateur, son port et son fichier de clé. Le menu contextuel propose aussi Renommer, Supprimer et Nouveau dossier.

**Langue :** l’interface est disponible en anglais, slovaque, tchèque, français, espagnol et polonais. Elle suit la langue du
système par défaut ; changez-la dans le menu de l’icône de la barre des menus ou dans le menu de l’app →
*Jazyk / Language*.

Sous les panneaux se trouvent les options de rsync : vérifier après le transfert, simulation, limite de débit, mode
archive, compression, motifs d’exclusion, arguments personnalisés, et un aperçu de la commande.

Pendant un transfert, l’icône de la barre des menus affiche le pourcentage et le débit. Son menu permet de mettre en pause
ou d’annuler chaque tâche, de changer sa limite de débit, ou d’ouvrir une fenêtre du Terminal avec la progression.

### À savoir

- **Changer la limite de débit pendant un transfert** l’interrompt et le reprend aussitôt avec la
  nouvelle limite (rsync ne peut pas faire autrement). Grâce à `--partial`, il poursuit le fichier
  en cours.
- **La fenêtre du Terminal n’est qu’un aperçu du journal.** La fermer n’arrête pas le transfert.
- **La vérification** signale ce qui manque ou diffère dans la destination. Les fichiers
  en trop dans la destination ne sont affichés qu’avec le miroir.
- **Serveurs :** le bouton réseau au-dessus d’un panneau se connecte à un serveur via SSH (ou monte un
  partage SMB/AFP/NFS). Vous pouvez parcourir le serveur, y envoyer des fichiers, en télécharger et le garder
  dans les Favoris. Il doit avoir rsync installé et autoriser l’accès SSH – un hébergement avec seulement
  SFTP/FTP et sans shell ne fonctionne pas. Les étapes sont dans le
  [guide](docs/HOWTO.md#connect-to-a-server-ssh--sftp).
- **Les archives** s’ouvrent comme des dossiers (Enter ou double-clic sur un zip, tar.gz, 7z, rar …). Elles sont
  en lecture seule : parcourir, ouvrir des fichiers et en copier avec F5, glisser-déposer ou ⌘C/⌘V. Voir le
  [guide](docs/HOWTO.md#open-an-archive-like-a-folder).
- **Rechercher des fichiers** (`⇧⌘F`) cherche par nom et, éventuellement, du texte dans les fichiers.
- **Langues** : slovaque, anglais, français, espagnol, tchèque et polonais (les quatre dernières traduites par IA).
- **IA** (`⌥⌘J`) : fichiers sélectionnés vers Claude, ChatGPT ou Gemini avec une question prête à l’emploi ou la vôtre (sans clé,
  l’app n’envoie rien d’elle-même) et un agent IA (Claude Code, Gemini CLI, Codex) dans le Terminal, dans le dossier ; Réglages → IA → Essentiel.
  Avec votre propre clé API (Claude, OpenAI, Gemini) ou votre propre serveur (Ollama, LM Studio), l’IA répond directement dans l’
  app et suggère des noms de fichiers d’après leur contenu dans Renommer par lot ; désactivé par défaut, Réglages → IA → IA avec clé.
- **TFTP** (Outils) : envoyer un firmware ou une configuration à un switch, un routeur, etc., ou en récupérer un fichier.
- **Console série** (Outils) : trouve toute seule le câble console USB et la vitesse de la ligne et ouvre la console d’un switch ou d’un routeur dans votre terminal (PuTTY sous Windows).
- **Modifier la date et les attributs** (`⌥⌘A`) : date de modification (aussi d’après l’EXIF d’une photo), lecture seule, masqué, exécutable – en masse.
- **Ce qui occupe de l’espace** (`⌥⌘U`) : les plus gros éléments d’un dossier, aussi sur un serveur ; descendre plus profond, afficher dans le panneau, placer dans la Corbeille.
- **Rechercher les doublons** (`⌥⇧⌘F`) : fichiers de contenu identique (SHA-256), marquer les copies et les placer dans la Corbeille.
- **Comparer les fichiers** (`⌥⌘D`) : deux fichiers texte ligne par ligne en couleur, fichiers binaires octet par octet.
- **Sommes de contrôle** (`⌥⌘K`) : SHA-256, SHA-1, MD5, SHA-512, CRC32, comparaison avec une somme de contrôle du presse-papiers,
  vérification depuis `SHA256SUMS`, aussi sur les serveurs ; rechercher un fichier sur VirusTotal d’après sa somme de contrôle (le fichier n’est pas envoyé).
- **Déplacer** supprime aussi les fichiers `.DS_Store` dans la source (quand leur exclusion est activée), afin qu’il ne reste pas
  de dossiers apparemment vides.
- Si les entrées n’apparaissent pas dans le menu du Finder : Réglages Système → Clavier → Raccourcis
  clavier → Services → Fichiers et dossiers, ou exécutez `killall Finder`.
- Les journaux se trouvent dans `~/Library/Logs/RsyncCommander/`.

## Sécurité

- **Version terminal (`rscc`, `rscc ui`) :** les noms de fichiers, chemins et messages provenant d’un serveur, d’une archive ou du moteur
  sont affichés en texte brut – les caractères de contrôle et ceux qui inversent le sens du texte (qui pourraient faire
  ressembler `invoice\u202Efdp.exe` à `invoiceexe.pdf`) sont écrits sous la forme `\xNN` / `\uNNNN`, jamais transmis au terminal,
  et jamais interprétés comme du balisage Rich/Textual. Dans les panneaux, le mot de passe ssh est demandé dans une boîte de dialogue : `rscc --askpass`
  se connecte aux panneaux via 127.0.0.1 avec un jeton aléatoire à usage unique que seuls les processus lancés par les panneaux
  connaissent ; rien n’est écrit sur le disque ni envoyé au terminal. Exécuté en root, `rscc` ne lit ni n’écrit de fichiers Python compilés.
- **Écraser et supprimer :** la boîte de dialogue de suppression peut écraser un fichier avec des données aléatoires avant de le supprimer, afin que
  les outils de récupération ordinaires ne puissent pas le restaurer. Cela fonctionne sur les clés USB, les cartes mémoire et les disques durs (la lecture des puces
  en laboratoire ne peut pas être totalement exclue sur la mémoire flash). Rien n’est garanti sur les SSD, les systèmes de fichiers à copie sur écriture
  (APFS, btrfs, ZFS), les instantanés, les disques réseau et les dossiers synchronisés avec le cloud, et l’app le dit avant de
  commencer. Pour de tels disques, utilisez plutôt dès le départ le chiffrement du disque (FileVault, LUKS, BitLocker). Les liens symboliques ne sont
  jamais suivis et les fichiers sur les serveurs ne sont jamais touchés. Cette option peut être désactivée dans les Réglages ; `rscc rm --overwrite` fait la même chose dans le terminal.
- **Effacement d’une clé USB ou d’une carte entière :** seuls les clés USB externes et les cartes mémoire jusqu’à 2 To sont proposées – jamais un disque
  interne, système ou de sauvegarde, une partition, un support live ou un disque à plateaux. Juste avant l’écriture, l’app vérifie
  à nouveau l’appareil (numéro de série, taille, modèle, partitions) ; vous confirmez avec un petit calcul après avoir vu la ligne complète de
  l’appareil, et la ligne de commande (`--yes`) doit nommer exactement l’appareil à effacer.
- **De serveur à serveur :** quand le serveur A ne peut pas se connecter à B, l’app crée une clé sur A et ajoute sa partie publique au fichier
  `authorized_keys` de B avec l’option `restrict` (pas de terminal, pas de redirection). Cela ne limite pas ce qui peut être exécuté sur
  B ; ne l’utilisez donc que si vous faites autant confiance à A qu’à B – sinon, transférez via cet ordinateur. La clé d’hôte de B n’est jamais
  acceptée à l’aveugle (A reçoit la clé que votre ordinateur connaît déjà) et *Supprimer l’accès entre serveurs…* supprime la clé.
- **Transcription vocale :** l’audio ne quitte jamais l’ordinateur. Les modèles ne sont téléchargés que depuis la source officielle de whisper.cpp
  et sont vérifiés par leur taille et leur SHA-256 avant utilisation ; seuls les modèles du dossier propre à l’app peuvent être supprimés.
- **Mots de passe de serveurs enregistrés :** `rscc` n’utilise le portefeuille du système que sur un ordinateur avec un bureau. Via ssh et sur un
  serveur sans bureau, un mot de passe n’est jamais lu depuis un portefeuille ni enregistré dedans – il est demandé à chaque fois puis oublié.
  Dans les **Réglages**, chaque utilisateur peut désactiver pour lui-même les mots de passe enregistrés ; **pour tout l’ordinateur**, ils peuvent être
  interdits ou de nouveau autorisés uniquement avec le mot de passe administrateur (macOS le demande dans sa propre fenêtre, Linux via
  polkit, Windows via UAC ; sur un serveur `sudo rscc policy saved-passwords off`). Cela écrit
  `/etc/rsync-commander/policy.conf` (Windows `C:\ProgramData\Rsync Commander\policy.conf`, lisible par tous,
  modifiable uniquement par les administrateurs) et s’applique à `rscc`, à la fenêtre de l’app et à son moteur. Lors de la désactivation,
  l’app propose de supprimer les mots de passe déjà enregistrés – uniquement dans votre propre portefeuille ; les autres utilisateurs de l’ordinateur ont
  leurs propres portefeuilles et suppriment les leurs eux-mêmes (tant que c’est interdit, ils ne sont pas utilisés). Les clés API de l’IA ne sont pas
  concernées. Utilisez des clés ssh sur les serveurs.
- **Sauvegardes planifiées :** le nettoyage des instantanés ne supprime que les dossiers nommés comme ceux que l’app crée
  (`2026-12-12_1500`) et uniquement ceux qu’elle a elle-même enregistrés ; le dossier des versions (`_verzie`) et le lien d’instantané
  n’acceptent que des noms relatifs sûrs, vérifiés à nouveau par le moteur. Les doublons ne sont supprimés qu’après une nouvelle vérification de chaque fichier
  (même fichier, contenu inchangé, une copie subsiste). Le renommage de plusieurs éléments n’écrase jamais un autre
  fichier, y compris quand seule la casse change.
- **Utilisez rsync 3.1 ou plus récent** (`brew install rsync`). Le rsync intégré à macOS transmet le
  chemin sur le serveur à un shell, de sorte qu’un nom de fichier contenant des caractères spéciaux pourrait être exécuté
  comme une commande sur le serveur. Avec un rsync plus récent, l’app envoie donc les noms protégés
  (`-s`), et avec le rsync intégré elle refuse de travailler avec des chemins de serveur contenant
  des espaces ou des caractères spéciaux.
- **Les mots de passe** des serveurs ne sont stockés que dans le Trousseau macOS, et seulement si vous cochez la
  case. Un mot de passe enregistré n’est utilisé que pour l’invite exacte que ssh construit pour ce serveur ; pour
  toute autre question du serveur, l’app vous demande toujours. Les phrases secrètes des clés ne sont jamais
  stockées par l’app.
- **Un mot de passe enregistré n’est remis qu’à un ssh lancé par l’app elle-même.** Pour chaque
  connexion, l’app en cours d’exécution crée une clé à usage unique valable deux minutes, qui
  fournit le mot de passe une seule fois. Exécuter le binaire de l’app avec `--askpass` depuis un autre endroit n’obtient
  rien du Trousseau. (Aucune app ne peut protéger complètement contre un autre programme qui s’exécute déjà
  sous votre compte : un tel programme peut, par exemple, faire utiliser à l’app son propre ssh via
  `-e` dans les options supplémentaires ou un `ProxyCommand` dans `~/.ssh/config`, et ce ssh devient alors celui de l’
  app. Si cela vous inquiète, activez la confirmation par Touch ID ci-dessous ou utilisez une clé.)
- **Seul un ssh lancé par l’app elle-même peut demander le mot de passe** : l’app vérifie que
  le processus demandeur est son propre descendant, si bien qu’une clé copiée depuis un autre processus est inutile.
  Dans les Réglages, vous pouvez aussi exiger **Touch ID ou le mot de passe de votre Mac** avant chaque utilisation d’un
  mot de passe enregistré. Le moyen le plus sûr de se connecter reste une clé SSH plutôt qu’un mot de passe.
- **La clé d’hôte du serveur** est vérifiée comme avec ssh seul ; pour un serveur inconnu, l’app demande.
- **Les clés API de l’IA** (Réglages → IA → IA avec clé) sont stockées dans le Trousseau (Linux : trousseau système via
  `secret-tool`, Windows : Gestionnaire d’identifications), jamais dans le fichier de réglages. Les fichiers ne vont vers un service d’IA
  qu’après un clic sur Envoyer, et la fenêtre indique d’abord quels fichiers vont où. Un serveur d’IA personnalisé doit
  être en `https://` ; le `http://` simple n’est accepté que pour cet ordinateur et les adresses de réseau privé, de sorte que
  ni la clé ni les fichiers ne circulent non chiffrés sur Internet. Les noms suggérés par l’IA ne sont
  affichés que dans le tableau de Renommer par lot et passent ses contrôles habituels (pas de barre oblique, pas de conflit avec des noms existants).
- **Un nom de serveur doit être un nom ordinaire** : lettres, chiffres, points, tirets, éventuellement
  `user@`. Une adresse commençant par un tiret est refusée partout (champ de chemin, fenêtre de
  connexion, favoris, import FileZilla, tâches enregistrées), car ssh la lirait comme une option.
- **Un chemin de fichier de clé ne peut pas contenir de guillemets, d’apostrophes ni de barres obliques inverses.** Un tel chemin n’est
  jamais enregistré ni utilisé, quelle que soit son origine (le formulaire, un import de favoris, FileZilla),
  car dans la commande ssh il pourrait se transformer en une autre option ssh.
- **Les connexions SSH partagées** ouvertes par l’app sont fermées à sa fermeture. Les scripts temporaires et
  les listes dans votre dossier temporaire privé sont supprimés après utilisation.
- **L’app est compilée avec le hardened runtime**, de sorte qu’un autre programme ne peut pas y charger sa propre
  bibliothèque pour lire ses éléments du Trousseau.
- **Les chemins provenant du presse-papiers et du glisser-déposer** ne sont acceptés que s’il s’agit de véritables
  chemins de fichiers ou d’adresses `user@server:path`, et ils sont transmis à rsync après un séparateur `--`.
  Une autre application ne peut donc pas glisser par le presse-papiers un « chemin » que
  rsync lirait comme une option.
- **Tailles de dossiers, recherche et renommage par lot sur un serveur** exécutent les commandes `du`, `find` et
  `mv` sur le serveur via SSH sous votre compte. Le renommage par lot change les noms dès que vous
  confirmez et ne peut pas être annulé.
- **La modification d’un fichier sur un serveur (F4)** écrase le fichier juste après l’enregistrement dans
  l’éditeur, sans demander.
- **Les archives sont en lecture seule.** La liste et l’extraction utilisent le `tar` du système (ou 7-Zip s’il est
  installé) ; rien n’est écrit dans une archive. Les éléments que vous ouvrez ou copiez sont d’abord extraits
  dans votre dossier temporaire privé et supprimés à la fermeture de l’app. Les entrées dont le chemin
  contient `..` ne sont pas affichées et ne peuvent pas être extraites. Les fichiers extraits d’une archive téléchargée
  conservent sa marque de quarantaine, de sorte que macOS avertit avant de les ouvrir comme il le ferait
  après une décompression dans le Finder ; si la marque ne peut pas être posée, l’extraction échoue. Les copies faites
  avec F5 conservent aussi la marque quand un rsync plus récent est installé (le rsync intégré à macOS
  ne peut pas la transmettre). Un lien symbolique dans une archive n’est jamais ouvert, seulement copié comme lien.
- **Le fichier d’export des favoris** est chiffré avec le mot de passe que vous choisissez (AES-256-GCM,
  clé dérivée avec scrypt, N = 2^17, r = 8, p = 1, ce qui exige 128 Mo de mémoire pour chaque essai ;
  les fichiers des anciennes versions, faits avec PBKDF2-HMAC-SHA256, peuvent encore être importés, mais les anciennes
  versions ne peuvent pas lire les nouveaux fichiers) ; sans lui, rien de ce qu’il contient ne peut être lu, et un fichier modifié est
  rejeté. Les mots de passe des serveurs ne sont inclus que si vous cochez la case. Sa solidité est celle
  du mot de passe : un code à 6 chiffres arrête un lecteur occasionnel, pas quelqu’un qui essaie tous les codes, de sorte que l’
  app avertit quand le mot de passe paraît faible (vous pouvez quand même l’utiliser). À l’import, chaque élément est vérifié comme toute donnée extérieure
  (noms de serveurs, chemins, ports, chemins de clés) et rien de ce que vous avez déjà n’est écrasé.
- **La recherche dans le contenu des fichiers sur un serveur** exécute `grep` là-bas via SSH sous votre compte.
- **Créer un PDF à partir de documents** exécute LibreOffice avec des réglages qui empêchent le document
  d’accéder au réseau : pas d’images ni de fichiers liés depuis le web ou un partage réseau, pas de mise à jour
  des liens, pas de macros. Une telle requête indiquerait à l’auteur que vous avez ouvert le document, et d’où. Le PDF utilise les copies enregistrées dans le
  document. Avec Microsoft Office sous Windows, les macros et la mise à jour des liens sont désactivées, mais Word peut quand même charger un modèle vers lequel le document pointe sur
  un partage réseau ; convertissez les documents d’expéditeurs inconnus avec LibreOffice.
- **Le téléchargement depuis un serveur sans rsync** (via SSH et `tar`) décompresse d’abord dans un dossier masqué
  à l’intérieur de la destination et ne déplace en place que les éléments demandés. Un serveur
  ne peut pas glisser d’autres fichiers (par exemple `.zshrc` quand vous téléchargez dans votre dossier personnel),
  et il ne peut pas modifier les permissions du dossier de destination.
- **Le renommage par lot sur un serveur** n’écrase jamais un élément existant, pas même un élément masqué qui
  n’apparaît pas dans la liste ; il s’arrête au premier nom déjà pris.
- **Un nom de fichier contenant un saut de ligne sur un serveur** est affiché avec `\#012` à la place du saut ; il
  ne peut jamais devenir une seconde entrée inventée dans la liste.
- **La seule connexion vers autre chose que vos serveurs est la vérification des mises à jour.** Au lancement, au
  plus une fois par jour, l’app demande à l’API publique de GitHub le numéro de la dernière version
  (`api.github.com`, sans compte ni identifiant ; GitHub voit votre adresse IP comme pour toute
  visite de page). Sous macOS et Linux, elle ne télécharge ni n’installe rien – elle propose seulement d’ouvrir la
  page de la version (Windows peut installer la mise à jour sur demande, voir [Windows](#windows)).
  Désactivez-la dans les Réglages (« Vérifier une fois par jour si une nouvelle version est disponible ») ; **Rechercher les mises à jour…**
  dans le menu fonctionne alors toujours à la demande.
- **Compresser en ZIP / 7z / tar.gz** ne stocke ni le nom de votre compte ou groupe dans l’archive,
  ni les attributs étendus de macOS (comme l’adresse d’où un fichier a été téléchargé). L’archive
  est d’abord écrite dans un dossier masqué, puis reçoit un nom libre sans rien écraser,
  de sorte qu’un lien placé sous ce nom dans un dossier partagé ne peut pas la rediriger.
- **L’app n’est pas signée** avec un certificat Apple. Si vous préférez ne pas exécuter un
  binaire téléchargé, compilez-la depuis les sources.

Signalez les problèmes de sécurité via
[Issues](https://github.com/Lacike007/rsync-commander/issues/new/choose).

## Développement

```sh
./scripts/build.sh            # builds build/Rsync Commander.app
./scripts/build.sh install    # + installs, registers the services and launches
./scripts/build.sh package    # universal app (arm64 + x86_64) zipped to build/RsyncCommander.zip
swift scripts/make_icon.swift # regenerates Resources/AppIcon.icns
./scripts/test.sh             # headless tests: self-tests and real local transfers with each rsync found
```

Les mêmes tests s’exécutent sur GitHub Actions à chaque push et pull request (`.github/workflows/test.yml`).

Le cœur peut être exercé sans l’interface :

```sh
.build/release/RsyncCommander --headless copy /destination /source --bw 10
.build/release/RsyncCommander -forceSystemRsync YES --headless verify /destination /source
.build/release/RsyncCommander -language en --headless copy /destination /source
```

| Fichier | Contenu |
| --- | --- |
| `RsyncCommand.swift` | recherche de rsync et construction de ses arguments |
| `RsyncJob.swift` | exécution d’une tâche par phases (transfert, vérification, suppression de la source), lecture de la progression |
| `CommanderWindow.swift`, `FilePane.swift` | la fenêtre à deux panneaux |
| `OptionsView.swift` | options sous les panneaux (SwiftUI) |
| `AppDelegate.swift` | icône de la barre des menus, Dock, services du Finder, notifications |
| `Remote.swift` | SSH : connexion partagée, fichiers de clé, liste des dossiers d’un serveur |
| `Keychain.swift`, `FileZillaImport.swift` | mots de passe du Trousseau et boîte de dialogue du mot de passe, import FileZilla |
| `LogPane.swift`, `TransfersWindow.swift`, `SettingsWindow.swift` | sortie de rsync dans la fenêtre, fenêtre des transferts, réglages |
| `RsyncInstaller.swift` | l’assistant d’installation de rsync |
| `Localization.swift`, `Translations.swift` | changement de langue et traductions anglaises |

Les chaînes sources sont en slovaque ; `L("…")` cherche le texte anglais dans `Translations.swift`, qui est
généré. Après avoir ajouté ou modifié du texte d’interface, exécutez `python3 scripts/l10n/wrap.py` : il enveloppe les nouvelles
chaînes slovaques dans `L()` et liste celles auxquelles il manque encore l’anglais ; ajoutez-les à
`scripts/l10n/en.py` puis relancez-le.

Le code évite délibérément les macros SwiftUI (`@State`, etc.), qui ne sont pas disponibles sans
Xcode complet.

## Linux (KDE et autres environnements)

Sous Linux, Rsync Commander est une **fenêtre Qt** (`linux/rsync_commander.py`, PySide6) au-dessus du même
moteur que sous macOS : les sources Swift y sont compilées sans fenêtre et assurent la liste des dossiers, les
archives, les transferts et la vérification d’écrasement ; la fenêtre les pilote. Testé sur KDE neon
24.04 (Plasma).

### Installation depuis le dépôt apt (Ubuntu, Debian, KDE neon, Mint)

Le plus simple est d’ajouter le dépôt Rsync Commander
[lacike007.github.io/rsync-commander](https://lacike007.github.io/rsync-commander) – quatre commandes dans un terminal :

```sh
sudo curl -fsSLo /usr/share/keyrings/rsync-commander.gpg https://lacike007.github.io/rsync-commander/rsync-commander.gpg
sudo curl -fsSLo /etc/apt/sources.list.d/rsync-commander.sources https://lacike007.github.io/rsync-commander/rsync-commander.sources
sudo apt update
sudo apt install rsync-commander
```

Les deux premières commandes téléchargent la clé publique avec laquelle les paquets sont signés et ajoutent la source à
`/etc/apt/sources.list.d`. Rsync Commander apparaît alors dans le menu des applications et dans Discover, et les nouvelles
versions arrivent avec les mises à jour régulières du système (Discover, `sudo apt upgrade`). Quand l’app trouve une nouvelle
version (Aide → Rechercher les mises à jour), **Mettre à jour maintenant** l’installe via apt directement depuis la fenêtre (le système
demande le mot de passe ; seul Rsync Commander est mis à jour) et relance l’app. Avec l’installation par tar.gz,
l’app ne fait qu’ouvrir la page de la version.
Les outils recommandés sont installés avec elle (archives, mots de passe dans le portefeuille, partages réseau, photos HEIC –
`libheif-examples`, assemblage de PDF – `poppler-utils`). Si l’un d’eux manque, l’app propose de l’installer
la première fois qu’il est nécessaire (le système demande le mot de passe), et Aide → Outils auxiliaires… propose un
bouton **Installer les manquants**.
Empreinte de la clé : `7F31 5B66 7CEB C34F 2885  D116 7FFC 8235 A573 62CD`.

**Sans terminal :** téléchargez `rsync-commander-cli_<version>_amd64.deb` et `rsync-commander_<version>_all.deb`
depuis la [page des versions](https://github.com/Lacike007/rsync-commander/releases/latest) et ouvrez-les dans cet ordre
(Discover, ou les deux à la fois : `sudo apt install ./rsync-commander*.deb`). Le premier est le moteur avec la
commande de terminal `rscc`, le second la fenêtre. Les paquets ajoutent eux-mêmes le même dépôt
(comme Chrome), de sorte que les mises à jour suivantes passent par Discover.

**Désinstallation :** `sudo apt remove rsync-commander rsync-commander-cli` ; supprimez le dépôt avec
`sudo rm /etc/apt/sources.list.d/rsync-commander.sources /usr/share/keyrings/rsync-commander.gpg`.

Il faut glibc 2.38 ou plus récent (Ubuntu 24.04+, Debian 13+, Mint 22+) et un processeur x86_64.
Pour les autres distributions (Fedora, Arch…), la page des versions propose `rsync-commander-<version>-linux-x86_64.tar.gz` :
décompressez-le et exécutez `./install.sh` (sans sudo ; `./install.sh --venv` si la distribution n’a pas PySide6).

### Compilation depuis les sources

```sh
git clone https://github.com/Lacike007/rsync-commander.git && cd rsync-commander
./scripts/linux/install-deps.sh --all     # apt packages for running, the window and building (asks first)
./scripts/linux/install-swift.sh          # Swift into your home folder, no sudo
./scripts/linux/build.sh                  # builds build/linux/rsynccommander
./scripts/linux/install.sh                # ~/.local/bin/rsync-commander + an entry in the application menu
./scripts/test.sh                         # the tests, including a click-through of the window
```

`./scripts/linux/install-deps.sh --check` liste seulement ce qui manque,
`./scripts/linux/build.sh --docker` compile sans Swift sur l’hôte, et
`./scripts/linux/install.sh --uninstall` le supprime à nouveau. Chaque exécution des tests sur GitHub Actions
publie aussi le moteur compilé sous la forme de l’artefact `rsynccommander-linux`.

La fenêtre est organisée comme celle de macOS :

- deux panneaux avec onglets, historique, favoris, serveurs, disques et filtre ; aperçu rapide avec Espace
- copier, déplacer, miroir, vérifier et comparer des dossiers, la question d’écrasement, options de transfert avec un
  aperçu de la commande rsync
- transferts en parallèle ou en file d’attente, la fenêtre Transferts avec une limite de débit par tâche, tâches enregistrées
- archives comme dossiers, glisser entre les panneaux et vers Dolphin, le presse-papiers, la corbeille avec vidage
- modification de fichiers sur un serveur, recherche de fichiers, renommage par lot, tailles des dossiers
- actions rapides : compresser en ZIP, 7z ou tar.gz, convertir des images avec qualité et taille, PDF, rotation, reconnaissance de texte (OCR, sur cet ordinateur), transferts via SSH vers un serveur sans rsync
- la boîte de dialogue de connexion (SSH avec port et clé ; SMB, AFP et NFS via `gio`), import depuis FileZilla
- transfert de serveur à serveur, listes dans un panneau, le menu IA et la transcription vocale (whisper.cpp)
- favoris avec couleurs et icônes, export et import de `.rscfav` (le même fichier que sous macOS)
- mots de passe de serveurs dans le portefeuille du système (KWallet, GNOME Keyring via `secret-tool`)
- réglages : langue, apparence claire et sombre, thèmes des panneaux, éditeur, vérification des mises à jour
- une icône de zone de notification avec la progression des transferts ; au premier lancement, l’app demande si elle continue à s’exécuter après la fermeture de la fenêtre (l’icône de la zone de notification est souvent masquée ou absente)

L’effacement d’une clé entière nécessite `udisks2`, `exfatprogs` et `dosfstools` (le deb les recommande ; l’app propose de les installer s’ils manquent), la transcription vocale nécessite `whisper.cpp` et `ffmpeg` (facultatifs, non fournis).

Par rapport à macOS, seule la confirmation d’un mot de passe enregistré par empreinte digitale manque. La vérification des
mises à jour fonctionne comme sous macOS : au plus une fois par jour, une requête anonyme vers GitHub ; elle peut être désactivée
dans les Réglages. Les réglages se trouvent dans `~/.config/rsync-commander`, les journaux dans `~/.local/state/rsynccommander/logs`.

**Pour le mainteneur :** `./scripts/linux/package.sh` construit le `.deb` et le `.tar.gz` dans `dist/`
(GitHub Actions les publie aussi sous la forme de l’artefact `rsync-commander-linux-packages`), et
`./scripts/linux/apt-repo.sh --publish` construit et publie le dépôt apt (la clé de signature se trouve dans
`~/.config/rsync-commander-release/gnupg`).

## Windows

Sous Windows, Rsync Commander est la même fenêtre Qt que sous Linux, au-dessus du même moteur. rsync, ssh
et bsdtar sont fournis (depuis [MSYS2](https://www.msys2.org) ; leurs licences sont installées dans
`engine\tools\share\licenses`), donc rien d’autre n’est à installer. Windows 10 ou 11, 64 bits.

**Installation :** téléchargez `rsync-commander-<version>-windows-x64-setup.exe` depuis la
[page des versions](https://github.com/Lacike007/rsync-commander/releases/latest) et exécutez-le. Il s’installe
pour l’utilisateur courant, sans droits d’administrateur, et ajoute Rsync Commander au menu Démarrer.
Désinstallez-le dans Paramètres → Applications.

L’installateur n’est pas signé ; Windows SmartScreen affiche donc *« Windows a protégé votre ordinateur »*
la première fois : cliquez sur **Informations complémentaires → Exécuter quand même**. Vous pouvez d’abord comparer le fichier avec la somme
SHA-256 des notes de version (`certutil -hashfile <fichier> SHA256`).

À savoir sous Windows :

- Les mots de passe de serveurs sont conservés dans le Gestionnaire d’identifications de Windows.
- Chaque commande sur un serveur ouvre sa propre connexion SSH (le ssh fourni ne peut pas en partager une).
  Avec un mot de passe non enregistré, il est demandé à chaque fois – l’enregistrer ou utiliser une clé évite cela.
- L’annulation d’un transfert peut laisser un fichier temporaire (`.name.XXXXXX`) dans le dossier de destination.
- Les photos HEIC sont lues par Windows lui-même, avec **Extensions d’image HEIF** (gratuites) et **Extensions vidéo
  HEVC** (peuvent être payantes) du Microsoft Store ; l’installateur les propose sur sa dernière page quand
  elles manquent. La conversion de HEIC en JPEG, PNG ou PDF fonctionne ; Windows ne peut pas enregistrer en HEIC, donc la rotation
  d’une photo HEIC ou l’enregistrement en HEIC n’y est pas disponible.
- L’effacement d’une clé USB ou d’une carte entière demande une seule fois les droits d’administrateur (UAC), avant le début de l’écriture.
- La transcription vocale et `ffmpeg` sont facultatifs et non fournis ; **Aide → Outils auxiliaires…** montre comment les ajouter.
- Mises à jour : **Aide → Rechercher les mises à jour… → Mettre à jour maintenant** télécharge le nouvel installateur, vérifie sa signature, l’installe et
  relance l’app (à partir de la version 2.7.2 ; les versions antérieures se mettent à jour en exécutant le nouvel installateur à la main).

## Licence et contribution

[MIT](LICENSE) – utilisez, modifiez et redistribuez le code librement ; conservez simplement le texte de la licence.
Les forks et les pull requests sont les bienvenus.

Les icônes de favoris de `Resources/Emoji` sont des [Fluent Emoji](https://github.com/microsoft/fluentui-emoji)
de Microsoft, utilisées sous licence MIT (texte dans `Resources/Emoji/LICENSE`) ;
`scripts/fetch_emoji.py` les télécharge à nouveau.

Le moteur Linux (deb et tar.gz) est compilé avec la bibliothèque standard de Swift, Foundation et ICU liées
statiquement ; leurs licences (Apache-2.0 avec Runtime Library Exception, Unicode License v3) sont installées à côté de
l’app (`/usr/share/doc/rsync-commander`, ou `licenses` dans le tar.gz).

L’installateur Windows contient aussi des programmes et bibliothèques distincts sous leurs propres licences :
Python (PSF), Qt, PySide6 et Shiboken6 (LGPL-3.0), cryptography avec OpenSSL (Apache-2.0), pypdf (BSD),
le bootloader PyInstaller (GPL-2.0 avec l’exception du bootloader), le runtime Swift et Foundation
(Apache-2.0) avec ICU (Unicode License v3), libxml2 (MIT), libcurl (licence curl) et zlib, le
runtime Microsoft Visual C++, et, depuis [MSYS2](https://www.msys2.org), rsync, OpenSSH (ssh, ssh-keygen),
bsdtar, bash (`sh.exe`), coreutils (`rm.exe`) et le msys2-runtime avec leurs bibliothèques (rsync, bash,
coreutils et msys2-runtime sont sous GPL-3.0 ; libiconv, libintl, libidn2 et gcc-libs sont sous (L)GPL). Le
dossier d’installation liste chacun d’eux avec sa version, le texte de sa licence et l’adresse de son code source
(`THIRD-PARTY-NOTICES.txt`, `licenses`, `engine\tools\VERSIONS.txt`). Les archives sources MSYS2 exactes
des paquets fournis sont publiées pour chaque version dans
[rsync-commander-sources](https://github.com/Lacike007/rsync-commander-sources/releases), avec un lien depuis chaque
version (et publiées sur [repo.msys2.org](https://repo.msys2.org/msys/sources/)) ; pendant au
moins trois ans après la dernière distribution d’une version, le code source complet correspondant de ces
composants GPL/LGPL est aussi disponible sur demande via une issue, pour un coût n’excédant pas celui de
sa fourniture. Il ne contient aucun codec HEVC : les photos HEIC sont lues par les extensions propres à Windows. Chaque build prend les derniers rsync et
OpenSSH de MSYS2, et une vérification hebdomadaire sur GitHub recherche les nouvelles CVE pour les versions de la dernière
version et ouvre une issue quand l’une d’elles s’applique ; un correctif parvient aux utilisateurs Windows avec la version suivante
par la mise à jour en un clic.

Les outils que l’app ne lance que s’ils sont installés (rsync de Homebrew, 7-Zip, LibreOffice, heif-convert,
pdfunite, tesseract, outils de comparaison comme VS Code, Meld, KDiff3 ou WinMerge, les agents IA Claude Code, Gemini CLI et
Codex) ne font pas partie de l’app et gardent leurs propres licences ; **Aide → Outils auxiliaires** indique chacun avec son
rôle. Les fonctions d’IA sans clé ne font qu’ouvrir les pages web de Claude, ChatGPT et Gemini, et la fenêtre des sommes de contrôle
que la page de VirusTotal – l’app ne leur envoie rien d’elle-même. Les API d’Anthropic, OpenAI et Google
ne sont appelées qu’après la saisie de votre propre clé dans Réglages → IA → IA avec clé, et seulement quand vous cliquez sur Envoyer ;
les conditions du service s’appliquent.
Claude, Anthropic, ChatGPT, OpenAI, Gemini, Google, Ollama, LM Studio, VirusTotal, Total Commander, Norton Commander, FileZilla, PuTTY, macOS, Finder, Windows et d’autres noms sont des marques de leurs propriétaires et ne sont mentionnés que pour décrire ce avec quoi l’app fonctionne ou ce à quoi elle ressemble ; Rsync Commander n’est
affilié à aucun d’eux.

Une idée ou un problème trouvé ?

- [Suggestion ou bug](https://github.com/Lacike007/rsync-commander/issues/new/choose) – via Issues
- [Question ou commentaire](https://github.com/Lacike007/rsync-commander/discussions) – via Discussions
