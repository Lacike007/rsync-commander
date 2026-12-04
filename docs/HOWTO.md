# Rsync Commander – how-to guide

English · **[Slovensky](HOWTO.sk.md)** · [back to README](../README.md)

Step-by-step recipes for common tasks.

- [First launch](#first-launch)
- [Finding your way around the window](#finding-your-way-around-the-window)
- [Copy a folder to an external drive](#copy-a-folder-to-an-external-drive)
- [Move files and be sure nothing got lost](#move-files-and-be-sure-nothing-got-lost)
- [Back up a folder by mirroring](#back-up-a-folder-by-mirroring)
- [Check that a copy is intact](#check-that-a-copy-is-intact)
- [Try it as a dry run](#try-it-as-a-dry-run)
- [Limit the speed](#limit-the-speed)
- [Watch, pause or cancel a transfer](#watch-pause-or-cancel-a-transfer)
- [Resume an interrupted transfer](#resume-an-interrupted-transfer)
- [Connect to a server (SSH / SFTP)](#connect-to-a-server-ssh--sftp)
- [Mount a network share (SMB, AFP, NFS)](#mount-a-network-share-smb-afp-nfs)
- [Favorite folders](#favorite-folders)
- [Open a file or preview it](#open-a-file-or-preview-it)
- [Edit a file in an editor](#edit-a-file-in-an-editor)
- [New folder, rename, delete](#new-folder-rename-delete)
- [Exclude some files](#exclude-some-files)
- [Menu bar icon or Dock](#menu-bar-icon-or-dock)
- [Change the language](#change-the-language)
- [When something doesn't work](#when-something-doesnt-work)

## First launch

1. Launch `RsyncFinder.app`. The two-pane window opens right away and the app is in the Dock
   like any other.
2. If the app offers to install a newer rsync, we recommend accepting – with the rsync built
   into macOS, progress is only approximate. Details are in the
   [README](../README.md#installing-rsync).
3. The first time you open Documents, Desktop or an external drive, macOS asks for
   permission. Allow it – the window then comes back to the front by itself.
4. When you close the window, the app retreats to the menu bar (an icon with two panes and an
   arrow) and leaves the Dock. Reopen the window from that icon. If you don't want it in the
   menu bar, see [Menu bar icon or Dock](#menu-bar-icon-or-dock).

You can also open the window from Finder: select files or folders → right-click →
**Services** → *Rsync: Copy to…* The folder opens in the left pane with the items already
selected.

## Finding your way around the window

- **Two panes** side by side, each showing one folder.
- The **active pane** is the one you clicked last; its path at the top is bold. It is the **source**. The other pane is the
  **destination**.
- The arrow on the buttons (e.g. *Copy →*) shows the direction of the transfer.
- Switch panes with `Tab` or by clicking into one.
- Enter a folder with `Enter` or a double-click; go up one level with `⌫`.
- `Enter` or a double-click on a file opens it in its default app; `Space` shows a preview.
- Select several items with `⌘` or `⇧`, as in Finder.
- The bottom line of the window shows the state of the latest job. The arrow at its start expands the rsync output.

## Copy a folder to an external drive

1. In the left pane, find the folder you want to copy and select it.
2. Go to the right pane (`Tab`), click the folder button to the left of the path and pick the
   external drive under **Volumes**. Open the destination folder on it.
3. Go back to the left pane (`Tab`).
4. Click **Copy →** or press `F5`.

The folder is copied *into* the destination, so you get `destination/folder-name`. Nothing is
deleted in the destination, and files that are already there and identical are skipped – so
it is safe to run the copy again.

With **Verify after transfer** on, a second pass compares checksums after copying. Only then
does the job finish as *✓ Done*.

## Move files and be sure nothing got lost

1. Leave **Verify after transfer** on (below the panes).
2. Select the items in the active pane and open the destination in the other one.
3. Click **Move →** or press `F6` and confirm.

The order is: copy → verify by checksum → only then delete from the source. If verification
finds a difference, the job fails and **the source is left untouched**.

With verification off, source files are deleted as they are transferred.

## Back up a folder by mirroring

Mirroring makes the destination an exact copy of the source. Unlike copying, it **deletes
from the destination whatever is no longer in the source**.

A whole folder against a whole folder:

1. In the left pane, **go into** the source folder (e.g. `Photos`).
2. In the right pane, **go into** the backup folder (e.g. `/Volumes/Backup/Photos`).
3. Select nothing in the left pane (clicking empty space clears the selection).
4. Click **Mirror →**.
5. In the warning, choose **Dry Run First**. A Terminal window opens and lists what would be
   copied and what would be deleted (the `deleting …` lines).
6. If the list looks right, click **Mirror →** again and choose **Mirror**.

If you select items in the source, only those are mirrored – and deletion happens only inside
the folders of the same name in the destination.

> Mind the direction. Mirroring an empty folder into a full one empties the full one. Always
> check which pane is active (bold path) and where the arrow on the button points.

## Check that a copy is intact

1. Open the original in one pane and the copy in the other.
2. Make the pane with the original active, with nothing selected (the whole contents are
   compared), or select only the items you care about.
3. Click **Verify →**.

Nothing is copied or changed. At the end you see either *Source and destination match* or a
list of differences. A line starting with `>f` is a file that is missing or different in the
copy.

Verification reads the full contents of every file on both sides, so it takes a while on
large data. Files that are *extra* in the copy are not reported – a mirror dry run shows
those.

## Try it as a dry run

1. Tick **Dry run** below the panes.
2. Start any action (Copy, Move, Mirror).

A Terminal window opens with a list of what would be transferred or deleted. Nothing changes
on disk. The checkbox clears itself after the run, so the next action runs for real.

## Limit the speed

**Before starting:** type the speed in MB/s into the **Limit** field below the panes. `0`
means unlimited.

**During a transfer:** menu bar icon → the job → **Speed Limit** → pick a value. The transfer
pauses for a moment and resumes right away with the new limit.

Useful when copying slows down your network or the rest of the computer.

## Watch, pause or cancel a transfer

Progress is shown in several places:

- **Bottom line of the window:** phase, percentage, speed and time left.
- **Output in the window:** the ▸ arrow at the start of the bottom line expands a low output
  pane (about 4 lines) where rsync's output appears live – every file as it is transferred
  and the progress line. You can scroll back in it and select and copy the text. The arrow
  collapses it again; the app remembers how you left it.
- **Transfers window:** the **Transfers…** button at the bottom right (or `⌘2`). A small
  window listing the jobs, each with a progress bar and buttons to pause, show more options
  and cancel.
- **Menu bar:** the icon shows the percentage and speed.
- **Dock:** the app icon carries a badge with the percentage.
- **Terminal:** tick **Progress in Terminal** before starting, or choose **Show Progress in
  Terminal** on a job. Closing the Terminal window does **not** stop the transfer – it is
  only a preview.

Job controls are in the Transfers window (the ⋯ button) and in the menu bar icon's menu →
the job:

| Item | What it does |
| --- | --- |
| Pause / Resume | stops the transfer and later continues from the same place |
| Speed Limit | changes the limit on the fly |
| Open Log | the full rsync output in a text file |
| Show Destination in Finder | opens the destination folder |
| Cancel Job | ends the transfer |

You get a notification when a job finishes. On an error or on differences found during
verification, a window shows the details with a button to open the log.

## Resume an interrupted transfer

If you cancel a transfer, a drive drops out or the network breaks, just **run the same action
again** with the same source and destination. Finished files are skipped and the file in
progress continues where it stopped (the *Resume partial files* option under *More options*,
on by default).

## Connect to a server (SSH / SFTP)

You can browse a server right in a pane and transfer files to and from it – much like in an
SFTP client.

1. Click the network (globe) button above the pane where you want the server.
2. Leave the type on **SSH / SFTP** and fill in **Server**. Add **User**, **Port** (if not
   22) and **Folder** (empty = home folder) as needed.
3. If you log in with a key that is not in `~/.ssh` under a standard name, pick it in the
   **Key file** row (the private key, not the `.pub`).
4. Leave **Add to Favorites** ticked if you plan to come back. Use **Name** to choose what
   the server is called in Favorites.
5. Click **Connect**. On the first connection the app asks whether you trust the server's
   key, then for the password (or the key's passphrase). In the password window you can tick
   **Save in Keychain** – it won't ask again.

After that you move around the pane as in a local folder: `Enter` goes into a folder, `⌫`
goes up one level.

- **Upload:** select local files in the other pane and click **Copy →**.
- **Download:** select files in the server pane and click **Copy →** towards the local pane.
- Move, Mirror and Verify work too, in both directions.
- **New Folder, Rename and Delete** work on the server as well. There is no Trash on a
  server, so deleting is always permanent.
- A server in Favorites has a network icon; click it to reconnect.

Good to know:

- **The password is asked once.** The connection stays open for 10 minutes after its last
  use, so browsing folders and running several transfers in a row does not ask again.
- **Passwords live in the macOS Keychain** if you save them (service “Rsync Commander”). You
  can delete or change them in the Keychain Access app. If the server rejects a saved
  password, the app asks again.
- **PuTTY keys (.ppk)** cannot be read by ssh on macOS. Convert them:
  `brew install putty` and `puttygen key.ppk -O private-openssh -o ~/.ssh/key`.
- **Importing from FileZilla:** click **Import from FileZilla…** in the connect dialog. SFTP
  sites are added to Favorites with their port, user, key file and folder, optionally with
  passwords (into the Keychain). FTP sites are skipped. Nothing changes in FileZilla.
- **The server must have rsync installed and allow SSH access.** That is the case on typical
  Linux servers and NAS boxes. Hosting that allows *only* SFTP or FTP without a shell does
  not work with rsync – you still need an SFTP/FTP client for those.
- You cannot transfer **between two servers**; one pane must be local.
- Files on a server cannot be opened by double-click or previewed – download them first.
  You can edit them directly with `F4`.
- You can also type the address straight into the path field: `user@server:/path` and `Enter`.
- On a slow link, turn on **Compression (-z)** under *More options*.

## Mount a network share (SMB, AFP, NFS)

1. Click the network button above a pane.
2. Choose **SMB (Windows, NAS)**, **AFP** or **NFS** and fill in the server and, if needed,
   the user and the shared folder.
3. Click **Connect**. Finder mounts the volume (it asks for the password); once connected
   you find it in the menu under the folder button → **Volumes**.

**Eject a volume:** the folder button → click the ⏏ icon to the right of the volume's name. It works
for external and network volumes and disk images, as in Finder. A pane that is open on that
volume first goes back to the home folder.

A mounted volume behaves like a local folder, so everything works on it, including Quick
Look and the Trash (if the volume supports it). You can add a folder on it to Favorites.

## Favorite folders

**Add:** right-click a folder in a pane → **Add to Favorites**. You can select several
folders at once. If the folder is already there, the menu shows *✓ Already in Favorites*.

**Open:** the folder button to the left of the path → the **Favorites** section.

**Remove:** right-click the folder → **Remove from Favorites**.

The list shows folders first and servers below a thin line.

**Edit, reorder, remove:** the folder button → **Edit Favorites…** A window opens with
the list split into Folders and Servers:

- **Custom Order / Alphabetical** – the switch at the top. In custom order, select an item
  and move it with the ▲ ▼ arrows; an item only moves within its own group.
- **Edit…** (or double-click) – changes the name in the list, e.g. `mini:local` instead of
  the server address (the address then appears in the tooltip), and also where the item
  points. For a folder that is its path; for a server the address, user, port, key file and
  folder – when something changes on the server you do not have to create the item again.
  The port and key file belong to the server and user, so they apply to every favorite on
  it. Nothing is renamed or moved on disk or on the server. A password in the Keychain is
  stored for the user and server pair; after changing them the app asks for it again on the
  first connection.
- **Remove** – removes the item from Favorites.
- **Restore Defaults…** – keeps only Home, Desktop, Documents and Downloads; servers are
  removed.

The lower part of the menu under the folder button acts on the folder **selected in the
pane**. If none is selected, it acts on the folder you are currently in. The name is always
spelled out in the item.

The same menu also has **Volumes** (mounted drives, automatic) and **Recent destinations**.

## Open a file or preview it

**Preview as in Finder:** select a file and press `Space` (or `⌘Y`). A Quick Look window
opens – it works for PDFs, images, videos, text files and anything else Finder can show. Use
the up and down arrows to move to other files without closing the preview; `Space` or `Esc`
closes it. With several files selected you can page through them in the preview.

**Open in the default app:** double-click the file, or press `Enter` or `⌘O`. With several
files selected, all of them open (at most 20 at once).

**Show in Finder:** right-click → *Show in Finder*.

All three are also in the right-click menu.

## Edit a file in an editor

Select a file and press `F4` (or the **Edit** button, or right-click → *Edit in Editor*).
Handy for config files and scripts.

- A **local file** opens directly in the editor.
- A **file on a server** is downloaded to a temporary folder and opened. Every time you save
  it in the editor, the app uploads it back to the server by itself; the bottom line of the
  window shows the state (*✓ name uploaded to the server*). If the upload fails, the app
  tells you and retries on the next save. Watching lasts while the app is running – so
  finish and save in the editor before you quit Rsync Commander.
- **Which editor:** app menu → **Settings…** → *Editor (F4)*. The list has the editors found
  (e.g. Nextpad++, Visual Studio Code, BBEdit), TextEdit and *Other Application…*.

Uploading overwrites the file on the server right after you save, without asking. For
important config files make a copy first (on the server: select → Copy to the local pane).

## New folder, rename, delete

Everything applies to the active pane. The same actions are in the right-click menu.

| Action | How | Note |
| --- | --- | --- |
| New Folder | `F7` or `⇧⌘N` | the name `2026/december` creates nested folders |
| Rename | `F2` or `⇧F6` | exactly one item must be selected |
| Delete | `F8` or `⌘⌫` | folders are deleted with their contents |

When deleting you choose **Move to Trash** (can be undone) or **Delete Permanently** (cannot).
Some network volumes have no Trash – only permanent deletion works there.

## Exclude some files

Expand **More options** below the panes:

- **Exclude .DS_Store** – on by default; Finder's files are not transferred.
- **Exclude** – comma-separated patterns, e.g. `*.tmp, node_modules, .git`.
- **Custom arguments** – anything else rsync supports, e.g. `--max-size=2G`.

Below the options is a preview of the command that runs when copying.

## Menu bar icon or Dock

App menu → **Settings…** (`⌘,`) → **Show icon in the menu bar**.

- **On** (default): while the window is open the app is in the Dock. When you close the
  window it retreats to the menu bar, which also shows transfer progress.
- **Off**: the app stays in the Dock like a regular application, even with the window
  closed. Click the Dock icon to reopen the window. Progress is shown as a badge on the icon
  and in the **Transfers** window, which opens by itself when a transfer starts.

Either way, transfers keep running after you close the window.

## Change the language

App menu → **Settings…** → *Jazyk / Language*, or menu bar icon → **Jazyk / Language** →
*System Default*, *Slovenčina* or *English*. The windows rebuild immediately. The items in
Finder's context menu follow the system language.

## When something doesn't work

**The app won't open (“developer cannot be verified”).** It is not signed with an Apple
certificate. System Settings → Privacy & Security → **Open Anyway**, or in Terminal:
`xattr -dr com.apple.quarantine /Applications/RsyncFinder.app`

**There are no Rsync items in Finder.** System Settings → Keyboard → Keyboard Shortcuts →
Services → Files and Folders, and tick them. Or run `killall Finder` in Terminal.

**A pane says “The folder can't be read”.** macOS has not allowed the app access. System
Settings → Privacy & Security → Files and Folders (or Full Disk Access) → allow RsyncFinder.

**The system keeps asking for permissions.** This happens after every rebuild from source –
the app is unsigned, so macOS treats each build as a new app.

**The percentage is off or there is no time left.** The rsync built into macOS is being used.
Install a newer one: icon → **Install a Newer rsync…**

**“rsync exited with code 23”.** Some files could not be transferred, usually because of
missing permissions or a full disk. Open the log – the exact reason is in the lines starting
with `rsync:`.

**“The rsync built into macOS cannot safely handle names…”.** You are using the rsync built
into macOS and the path on the server contains a space or a special character. This is a
safeguard: the old rsync would hand such a name to a shell on the server. Install a newer
rsync (icon → **Install a Newer rsync…**); with it there is no such limit.

**Connecting to a server fails.** Try `ssh user@server` in Terminal – if that fails too, the
problem is the address, port or login details. If ssh works but the pane reports an `rsync`
error, rsync is probably not installed on the server.

**The password window doesn't appear or is hidden.** Look behind other windows – the dialog
belongs to the system, not the app. Key login is more convenient: `ssh-copy-id user@server`.

**Where are the logs?** Icon → **Open Logs Folder**, or `~/Library/Logs/RsyncFinder/`.

Didn't find an answer? Ask in [Discussions](https://github.com/Lacike007/rsync-commander/discussions)
or open an [issue](https://github.com/Lacike007/rsync-commander/issues/new/choose).
