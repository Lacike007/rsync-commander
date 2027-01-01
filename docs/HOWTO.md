# Rsync Commander – how-to guide

English · **[Slovensky](HOWTO.sk.md)** · [back to README](../README.md)

Step-by-step recipes for common tasks.

- [First launch](#first-launch)
- [Finding your way around the window](#finding-your-way-around-the-window)
- [Copy a folder to an external drive](#copy-a-folder-to-an-external-drive)
- [What happens to files that are already in the destination](#what-happens-to-files-that-are-already-in-the-destination)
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
- [See details of a video or the size of a folder](#see-details-of-a-video-or-the-size-of-a-folder)
- [Remove audio tracks or subtitles from a video, or save the subtitles separately](#remove-audio-tracks-or-subtitles-from-a-video-or-save-the-subtitles-separately)
- [Edit a file in an editor](#edit-a-file-in-an-editor)
- [New folder, rename, delete](#new-folder-rename-delete)
- [Compare two folders and transfer only the differences](#compare-two-folders-and-transfer-only-the-differences)
- [Compare two files by content](#compare-two-files-by-content)
- [Save a transfer as a job](#save-a-transfer-as-a-job)
- [Scheduled transfers and backups](#scheduled-transfers-and-backups)
- [Backups to a disk](#backups-to-a-disk)
- [Clipboard and drag and drop](#clipboard-and-drag-and-drop)
- [Tabs, history, filter and folder sizes](#tabs-history-filter-and-folder-sizes)
- [Find files](#find-files)
- [Find duplicates](#find-duplicates)
- [What takes up space](#what-takes-up-space)
- [Change the date and attributes](#change-the-date-and-attributes)
- [Checksums (SHA-256, MD5 …) and VirusTotal](#checksums-sha-256-md5--and-virustotal)
- [AI: Claude, ChatGPT, Gemini, Copilot and an AI agent](#ai-claude-chatgpt-gemini-copilot-and-an-ai-agent)
  - [Rsync Commander as a tool for AI (MCP)](#rsync-commander-as-a-tool-for-ai-mcp)
- [Open an archive like a folder](#open-an-archive-like-a-folder)
- [Features and add-ons](#features-and-add-ons)
- [Helper tools](#helper-tools)
- [Rename several items at once](#rename-several-items-at-once)
- [Terminal in the open folder](#terminal-in-the-open-folder)
- [TFTP: firmware to a switch or router](#tftp-firmware-to-a-switch-or-router)
- [Serial console of a switch or router](#serial-console-of-a-switch-or-router)
- [Present on a TV or projector without a cable](#present-on-a-tv-or-projector-without-a-cable)
- [Transfer queue](#transfer-queue)
- [Light and dark appearance](#light-and-dark-appearance)
- [Themes: Norton / Volkov Commander and custom colors](#themes-norton--volkov-commander-and-custom-colors)
- [Exclude some files](#exclude-some-files)
- [Menu bar icon or Dock](#menu-bar-icon-or-dock)
- [Change the language](#change-the-language)
- [Check for updates](#check-for-updates)
- [Terminal and scripts (rscc)](#terminal-and-scripts-rscc)
- [When something doesn't work](#when-something-doesnt-work)

## First launch

1. Launch `Rsync Commander.app`. The two-pane window opens right away and the app is in the Dock
   like any other.
2. Nothing else needs to be installed: the app carries its own GNU rsync. Details are in
   [Installing rsync](INSTALL.md#installing-rsync).
3. The first time you open Documents, Desktop or an external drive, macOS asks for
   permission. Allow it – the window then comes back to the front by itself.
4. When you close the window, the app retreats to the menu bar (an icon with two panes and an
   arrow) and leaves the Dock. Reopen the window from that icon. If you don't want it in the
   menu bar, see [Menu bar icon or Dock](#menu-bar-icon-or-dock). On first launch the app asks once
   whether it should keep running in the background after the window closes.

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
- `Enter` or a double-click on a file opens it in its default app; `Space` shows a preview, `⌘I` information (see [details of a video or the size of a folder](#see-details-of-a-video-or-the-size-of-a-folder)).
- Select several items with `⌘` or `⇧`, as in Finder.
- **Dialogs work from the keyboard:** the arrow keys or `Tab` move the highlighted button, `Enter` presses it, `Esc` cancels the dialog.
- The bottom line of the window shows the state of the latest job. The arrow at its start expands the rsync output.
- **Default start folders:** in **Settings → Files & Transfers → Files → Default folders of the panes** choose for the left
  and the right pane separately either *Last opened folder* (the default) or *Always this folder* (button *Choose…*).
  The pane opens there at start. The same folder is used when the disk of an open pane disappears: after you pull a
  USB stick, a moment later the pane goes to its default folder (or to your home folder when none is set or it is on the
  missing disk) and the bottom line says that the folder is no longer available. When only a folder is gone but the
  disk is still there, the pane goes to the nearest existing parent folder. Servers and network disks are never moved.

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

## What happens to files that are already in the destination

Before copying and moving, the app first finds out what is already in the destination (a dry
run, nothing is transferred):

- **An identical file** (same size and modification time) is skipped – always, without asking.
  If everything is already in the destination this way, the app says so (“Everything is
  already in the destination”) and offers to verify the contents with checksums.
- **A file that exists in the destination but differs** is not overwritten without your
  consent. The app asks about each such file separately and shows its size and date in the
  destination and in the source:
  - **Overwrite** – the file in the destination is replaced with the one from the source,
  - **Skip** – the file in the destination stays as it is (when moving, it also stays in the source),
  - **Cancel** – the whole transfer is cancelled, nothing changes.

  If you do not want to answer for every file, tick **Apply to all the rest** – the answer
  is repeated for the remaining files of this transfer. The next transfer asks again.

If nothing in the destination differs, the transfer starts right away. You can turn the
question off in **Settings → Files & Transfers → Files** (*Ask before overwriting files in the destination*) – differing
files are then overwritten without asking, as plain rsync does. Mirroring has its own warning.

**An interrupted transfer:** an incomplete file has a different size than the source, so the
next run lists it among the differing ones; after *Overwrite* rsync completes it. You can
check whether a copy is complete at any time with **Verify**.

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

**The quickest way is right in the window with the panes:** while a transfer runs, the bottom
row shows **Pause** (**Resume** while paused) and **Cancel Transfer** next to the status.
The shortcuts `⌘P` and `⌘.` and the **Jobs** menu do the same. Cancelling asks for
confirmation; files already transferred stay, and the next run picks up where it left off.

**Several transfers at once:** every copy or move (F5, F6) is a transfer of its own, even when
you start it while another one runs. When more than one runs, **Cancel Transfer ▾** shows a list
in the order you started them – pick the one to cancel (first, second, third…) and the others
keep going. **Cancel All** is at the end of the list. Each transfer can also be cancelled in the
**Transfers…** window.

The rsync output under the panes can be made taller: **drag the line** between the button
bar and the options up (the panes shrink) or down. Dragging up also opens the output when
it is hidden; dragging it all the way down hides it. The height is remembered.

Progress is shown in several places:

- **Bottom line of the window:** phase, percentage, speed and time left. The time left is calculated by Rsync
  Commander itself from the bytes transferred and the speed of the last seconds (the time rsync prints is not used: it
  jumps and at the end of a file it shows the time already elapsed). It appears after a few seconds and from about
  1 %. **Known limit:** when part of the destination already exists (for example after an interrupted run), the
  estimate is pessimistic at first and gets better as the transfer goes on. The same text is shown in the Transfers
  window (on Linux and Windows too) and, on the Mac, in the menu of the menu bar icon.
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
| Cancel Transfer | ends the transfer |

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
   **Nearby…** next to the Server field finds computers on the local network that announce SSH or
   file sharing (Bonjour / mDNS – Macs with Remote Login on, NAS boxes, Linux with avahi); picking
   one fills in the server, port and type. On the Mac the system asks once for local network access.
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

**When the server does not answer** (switched off, off the network, wrong port, password
refused), a window says in plain words what happened and also shows the exact ssh message.
**Try Again** connects once more. If it says the server's key does not match and you have not
changed the server, do not connect until you have checked – it may be an impostor.

- **Does the server answer?** Under the Server field of the dialog a coloured dot shows whether
  the server's SSH port answers (answers / does not answer / checking…). It is only a plain TCP
  connection (2 seconds, no login, nothing is sent), made when the dialog opens, when you change
  the server or the port, and with **Check again**. The address and port are the ones ssh would
  use, so names from `~/.ssh/config` work; a server behind a jump host (ProxyJump/ProxyCommand)
  is not probed.
- **Free space:** the footer of a pane showing a server says "free …", like for a local folder.
  The app asks the server (`df`) in the background over the already open connection, never
  asks for a password for it, and shows nothing when the server has no `df` or does not answer
  within 5 seconds. Before you upload more than the server reports as free, a warning offers
  **Continue anyway** (the figure is approximate: quotas, files that will be overwritten). On
  Windows every command uses its own connection, so a server that only accepts a password
  (no key) shows no free space there. Free space is also shown for USB sticks, network volumes
  and the disk holding an open archive.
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
- **A server without rsync:** you can still browse it (the listing uses a plain command over
  SSH). When you copy or move, the app asks whether to transfer the files **over SSH** – it
  packs them into a tar archive on one side and unpacks them on the other; the server only
  needs `sh` and `tar`. Unlike rsync, everything is transferred (not just the changes), files
  with the same name in the destination are overwritten, and the transfer is not verified. A
  move deletes the source right after a successful transfer. Mirroring and verifying need rsync –
  install it on the server (e.g. `sudo apt install rsync`).
- **SSH access with a shell** is required. Hosting that allows *only* SFTP or FTP without a
  shell does not work – you still need an SFTP/FTP client for those.
- You cannot transfer **between two servers**; one pane must be local.
- Files on a server cannot be opened by double-click or previewed – download them first.
  You can edit them directly with `F4`.
- You can also type the address straight into the path field: `user@server:/path` and `Enter`.
- On a slow link, turn on **Compression (-z)** under *More options*.

## Transfer from one server to another

Open server A in one pane and server B in the other and press `F5` (copy), `F6` (move), or choose
mirror or verify – just like a normal transfer. It also works with drag and drop, saved jobs and
scheduled transfers.

The app first checks whether server A can log in to server B:

- **It can** – rsync runs directly on server A and sends to B. The data does not pass through your computer.
- **A cannot log in to B** – the app offers *Set up access*: it creates a key `~/.ssh/rsync-commander-…`
  on server A (no passphrase) and adds its public part to `~/.ssh/authorized_keys` on server B with the
  `restrict` option (no terminal, no forwarding). Needed only once. Note: the key does not limit what can
  be run on B – anyone who takes over server A or obtains this key can also reach your account on B.
  If you do not trust A as much as B, use a transfer via this computer instead.
- **A direct transfer is not possible** (A cannot reach B, B is only reachable through a jump host/proxy,
  rsync is missing on A) – the app offers *Transfer via this computer*: the data is first downloaded to a
  temporary folder, then uploaded to B, and the temporary copy is deleted (also after an error or cancel).
  Free space is checked before it starts.
- **Server B's host key does not match** – the direct transfer does not start (the server may be spoofed).
  Host key checking is never turned off; a transfer via this computer is safe because your computer verifies B itself.

Server B's host key is never accepted blindly on A: the app hands A the key your computer already knows.
If you have never connected to B, connect to it normally first and confirm its key.

Pause and cancel work as with a normal transfer – rsync on server A is paused or stopped.
When moving, the source on A is deleted only after the copy on B has been verified.

**Remove the access:** open both servers in the panes and choose *Pane → Remove access between servers…*
(Linux and Windows: the *File* menu). The key line is removed from server B and the key is deleted on A;
other keys stay.

Comparing folders on two servers is not possible yet, and AI over MCP cannot start a server-to-server transfer.

## Mount a network share (SMB, AFP, NFS)

1. Click the network button above a pane.
2. Choose **SMB (Windows, NAS)**, **AFP** or **NFS** and fill in the server and, if needed,
   the user and the shared folder.
3. Click **Connect**. Finder mounts the volume (it asks for the password); once connected
   you find it in the menu under the folder button → **Volumes**.

**Time Machine disks (macOS only):** a connected disk that is a Time Machine destination shows a clock icon in the
folder-button menu → **Disks**, with a **Time Machine: name** submenu below it. It shows the time of the latest
backup (or the progress while one runs) and offers **Back Up Now** (a normal Time Machine backup to that disk),
**Stop Backing Up** and **Open Backups** (browse the backups in the pane; you can copy files out of them, but never
into them - macOS protects them). Everything goes through the system `tmutil` tool. If macOS refuses, the app says so;
reading the latest backup or the backups folder may need **Full Disk Access** for Rsync Commander (System Settings →
Privacy & Security → Full Disk Access, then restart the app). Wiping such a disk stays refused.

**Eject a volume:** the folder button → click the ⏏ icon to the right of the volume's name (in the Linux and Windows window also from the
keyboard: select the volume's row in the menu and press Ctrl+E; clicking the rest of the row opens the volume). It works
for external and network volumes and disk images, as in Finder. A pane that is open on that
volume first goes back to the home folder. If the same physical disk holds other mounted volumes
(for example a USB SSD with several partitions), a short list of them appears with **Eject All** (default),
**Only "name"** and **Cancel**, as in Finder. Eject All unmounts every volume of the disk without force and
names any volume that is still in use (the disk then stays connected). Internal and network disks are
never offered this way. On Linux it uses `udisksctl` (unmount, then power off). On Windows the ⏏ icon is shown for USB sticks, cards and USB disks (not mounted VHD/ISO files); Windows always ejects the whole device, so when one disk has several drive letters you get only **Eject All** or **Cancel**. If a task is running on any volume of the disk, or the list of volumes changed after you confirmed, nothing is ejected and you are told so. After an eject, a green strip in the panel says which volumes were successfully ejected.

When a disk cannot be ejected because another app is working with it (an open file, a virtual machine, a terminal in a folder on the disk), the app says so and, where it can, names that app (macOS: from `diskutil` and `lsof`, Linux: from `/proc`, Windows: from the system's answer). If a volume is already known to be in use, none of the volumes is unmounted. System processes of other users (such as Spotlight) cannot be named.

A mounted volume behaves like a local folder, so everything works on it, including Quick
Look and the Trash (if the volume supports it). You can add a folder on it to Favorites.
A network volume sometimes shows nothing for a moment when first opened (the connection is still
being set up, or macOS is waiting for access to be allowed). The pane tries again by itself a few
times over a few seconds, so there is no need to refresh it by hand.

**Safeguards for network volumes:**

- **A transfer never writes to this computer instead of the network volume.** When you start,
  queue or schedule a transfer whose source or destination is on a network volume, the app
  remembers that volume (scheduled transfers keep it). Right before rsync starts, it checks that the
  volume is still mounted as a network volume. If it is not (or an ordinary folder of the same name
  is there now), the transfer fails with a clear message and nothing is written; a scheduled
  transfer tries again in 5 minutes.
- **Volumes the app mounted are unmounted before sleep and when the network changes** (another
  Wi-Fi, cable, gateway). Otherwise macOS could reconnect on a foreign network to a server with the
  same name or address and hand it your login (the NTLM hash of the password). A volume that a
  running or queued transfer uses is unmounted only after the transfer ends. Panes on the volume go
  back to the home folder and the status line says what happened. Volumes you mounted in Finder or
  otherwise are never touched.
- **The app never reconnects on its own.** Under the folder button → **Volumes** you find
  **Reconnect: server/share** for each volume the app mounted that is no longer mounted; one
  click opens the remembered address again. The list is kept across launches (without passwords),
  but nothing happens without your click. A volume you eject yourself disappears from it.
- **Offer to eject when leaving** (Settings → Files & Transfers → Transfers, off by default): when a pane leaves a network volume
  and neither the other pane nor a transfer uses it, the app asks **Eject** / **Keep mounted**;
  **Don't ask** turns the option off.

On networks you do not trust (hotels, cafés, conferences), use a VPN to reach your file server and
turn on SMB signing on the server (and on the Mac: `signing_required=yes` in `/etc/nsmb.conf`).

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
  The same form has a **Color** (seven colors like Finder tags; shown as a dot in the
  corner of the icon) and an **Icon** – click one of the 50 icons in the palette or type your own
  emoji (⌃⌘Space). By default the item keeps its original icon and no color. The palette icons
  are Microsoft Fluent Emoji (3D style, MIT license) bundled with the app; any other emoji you
  type is drawn by macOS.
- **Remove** – removes the item from Favorites.
- **Restore Defaults…** – keeps only Home, Desktop, Documents and Downloads; servers are
  removed.
- **Export…** – saves all favorites (folders and servers with their names, colors, icons,
  ports and key file paths) to one `.rscfav` file. You choose a password or numeric code of
  at least 6 characters and the file is encrypted with it. Optionally the file can also
  carry the server passwords saved in the Keychain; then the password must have at least 8
  characters. A short numeric code can be guessed by trying, so use a longer password when
  the file leaves your hands.
- **Import…** – choose such a file and enter its password. Items you do not have yet are
  added; nothing you already have (items, ports, keys, passwords) is overwritten. If the file
  carries server passwords, a checkbox decides whether they go to the Keychain.

The lower part of the menu under the folder button acts on the folder **selected in the
pane**. If none is selected, it acts on the folder you are currently in. The name is always
spelled out in the item.

The same menu also has **Volumes** (mounted drives, automatic), **Cloud Storage** (Proton Drive,
iCloud Drive, Google Drive, OneDrive, Dropbox… – those you are signed in to in the system and see
in Finder or Explorer; on Linux, accounts connected through the system are listed with the drives)
and **Recent destinations**.
How many to show (5 by default, at most 20) is set in **Settings → Files & Transfers → Files** in the *Recent destinations*
row; *Don't Show* turns them off and the app stops remembering them. **Clear** next to it empties
the list.

## Open a file or preview it

**Preview as in Finder:** select a file and press `Space` (or `⌘Y`). A Quick Look window
opens – it works for PDFs, images, videos, text files and anything else Finder can show. Use
the up and down arrows to move to other files without closing the preview; `Space` or `Esc`
closes it. With several files selected you can page through them in the preview.

**Open in the default app:** double-click the file, or press `Enter` or `⌘O`. With several
files selected, all of them open (at most 20 at once).

**Open in another app:** right-click → *Open With* lists the apps that know the file type (the
default one first) and *Other Application…*. On Windows it opens the system's "Open with" window.

**Show in Finder:** right-click → *Show in Finder*.

**Send to Server:** right-click files or folders → *Send to Server* → a server from your favorites.
They are copied into the folder saved in that favorite (without one, into your home folder on the
server), without opening the server in a pane. The app logs in as when you open the server (saved
password, key, port); when it cannot connect, a window says why and offers *Try Again*.

All three are also in the right-click menu.

## See details of a video or the size of a folder

Select a file or folder and press `⌘I` (`Alt+Enter` on Linux, Windows and in `rscc ui`), or choose **Get Info**
in the Panel menu. The window shows the path, the type, the exact size in bytes, the dates, the permissions and
owner (on Windows the attributes), where a link points, and the disk with its free space.

- **A folder:** its total size and the numbers of files and subfolders are counted in the background, so the window
  opens at once and the numbers fill in as the counting goes on. Counting stays on the same disk and does not follow
  links, so a lecture archive on a network share is not walked twice.
- **A video or an audio recording** (a lecture recording, for example): the length, the video and audio tracks and
  the subtitles. They are read with `ffprobe`, which comes with `ffmpeg` – without ffmpeg these rows are missing
  (**Help → Helper Tools…** shows how to install it).
- **A photo or a scan:** the dimensions in pixels and, when the file has it, the date taken.
- **On a server or in an archive** only what the listing already knows is shown – nothing is downloaded.

On the Mac the window follows the selection while it is open: move with the arrow keys and it shows the next
item. `Space` shows it too, instead of Quick Look, for items Quick Look cannot show (folders, MKV files, files of an
unknown type). On Linux and Windows the preview of such items shows the same rows.

## Remove audio tracks or subtitles from a video, or save the subtitles separately

A video downloaded as MKV often carries five dubs and twenty subtitle languages. Select the video (one file; MKV, MKA,
MKS or WebM) → right-click → **Quick Actions → Audio Tracks and Subtitles…**.

1. The window lists every track: type, language, codec, name and the flags *default* and *forced*. Video always stays.
2. Untick the dubs and subtitles you do not want. In the *Default* column pick the audio and the subtitle track a
   player should start with (for subtitles you can also pick none).
3. **Save Edited File** writes a new file "name (upravené).mkv" next to the video. The original is never changed or
   overwritten; if the name is taken, the new file is "(upravené 2)" and so on. The tracks are copied, not
   re-encoded, so it is fast and loses nothing. The work runs in the **Transfers** window (all systems): a row with
   a progress bar, **Stop** cancels it and deletes the unfinished file, and the main window stays usable. If you quit
   the app or try to eject the disk meanwhile, the app waits for it (quitting asks first).
4. **Save Subtitles Separately** instead extracts the ticked subtitle tracks into files next to the video –
   "name.cs.srt", "name.en.srt", "name.cs.forced.srt"; image subtitles become ".sup", styled ones ".ass". An existing
   file is never overwritten ("name.cs.2.srt").

The work is done by **MKVToolNix** (GPL, free; the app only calls it and does not bundle it). If it is missing, the
menu entry says so and offers the install: macOS `brew install mkvtoolnix` (the button opens Terminal), Linux
`sudo apt install mkvtoolnix`, Windows `winget install -e --id MoritzBunkus.MKVToolNix` (the app also looks in
`%ProgramFiles%\MKVToolNix`). **Help → Helper Tools…** shows whether it is installed.

**Several videos at once.** Select several MKV, MKA, MKS or WebM files (nothing else in the selection) → right-click →
**Quick Actions → Audio Tracks and Subtitles (n)…**.

1. The window reads the tracks of all the videos and lists the **languages found** for audio and for subtitles, each
   with the number of videos that have it ("en (4 of 5 videos)"). Tick the languages to keep.
2. Pick the **default audio language** (or "as in the file"), and decide whether to **keep the video** and whether to
   **also save the subtitles separately**.
3. The preview under the options says how many videos will be processed. A video that would be left **with no audio
   track** is skipped (and so is a video where nothing would change); the Transfers row lists which ones and why.
4. **Start** processes the videos one after another in a single row of **Transfers** ("Video 2/5: name – 40 %"). Each video
   gets its own "name (upravené).mkv", exactly as with one video. **Stop** ends the current video (its unfinished
   file is deleted) and the remaining ones; the videos already finished stay. A video that fails does not stop the others.

In the terminal the same is `rscc mkv info|keep|subs` (see [Terminal and scripts](#terminal-and-scripts-rscc)), in `rscc ui` F9 → *Audio tracks and subtitles…*.

## Compress to ZIP / 7z / tar.gz, convert an image, rotate it or create a PDF

Like *Quick Actions* in Finder: select files or folders (for example HEIC photos from an iPhone) → right-click →
**Quick Actions**:

- **Compress to ZIP** packs the selected files and folders (with their contents) into a ZIP next to
  them: one item gives "name.zip", several give "Archive.zip"; if one already exists, it gets a
  number ("Archive 2.zip"). Names with accents are stored as UTF-8, so Windows, Linux and macOS
  unpack them correctly; no `._name` files or `__MACOSX` folder are added. Works on every system
  without installing anything.
- **Compress to 7z** and **Compress to tar.gz** do the same in another format: 7z is smaller
  (LZMA2), tar.gz suits Linux and servers. macOS handles both by itself; Linux handles tar.gz and
  writes 7z with 7-Zip or bsdtar (if neither is there, the app offers to install the `7zip`
  package); Windows uses an installed 7-Zip, otherwise the tool bundled with the app.
- **Convert Image…** opens a window with the format (JPEG, PNG, HEIC, TIFF, PDF), the quality
  (a 10–100 % slider for JPEG and HEIC; 85 % is normal quality, below 70 % the loss may show) and the
  size (original, or at most 3000 / 1600 / 800 px on the longer side; smaller images are not
  enlarged). The last choices are remembered. The new file appears next to the original with the
  same name and the new extension; if one already exists, it gets a number ("photo 2.jpg"). The
  original stays, so a JPEG can also just be made smaller or compressed more.
- **Create PDF** combines the selected images and PDFs into one file, in the order shown in the pane,
  named after the first one. Documents (docx, xlsx, pptx, odt, rtf, csv…) are converted too:
  with LibreOffice on macOS and Linux (system package, Flatpak, Snap or AppImage), and on Windows
  with Microsoft Word, Excel and PowerPoint or with LibreOffice. Without one of them the item is
  greyed out and says what is needed; *Helper Tools* shows the install command. WPS Office and
  ONLYOFFICE cannot convert without a window, so they are not used.
- <a id="pdf-tools"></a>**PDF** (submenu, only when a PDF is selected; several PDFs are processed one after another) – the
  results are always new files next to the original, nothing is overwritten (an existing name gets a
  number: `contract (pages 1-3) 2.pdf`). Long jobs run in the background like the other quick actions.
  - **Split into Pages** makes the folder `contract – pages` with `contract 01.pdf`, `contract 02.pdf`…
  - **Extract Pages…** asks for pages such as `1-3,7` and saves `contract (pages 1-3,7).pdf`. The list is
    checked strictly: no zero, nothing past the last page, no reversed range (`5-2`), nothing but digits,
    commas and dashes; for several PDFs all are checked before anything is written.
  - **Rotate Pages…** turns all pages (leave the field empty) or the chosen ones by 90 ° clockwise, 180 ° or
    90 ° counterclockwise → `contract (rotated).pdf`.
  - **Reduce: Small / Medium / For printing** → `contract (reduced).pdf` through Ghostscript (`-dPDFSETTINGS`
    `/screen`, `/ebook`, `/printer`). Ghostscript (AGPL) is optional and not bundled; the app only calls it
    when you installed it (`brew install ghostscript`, `sudo apt install ghostscript`,
    `winget install ArtifexSoftware.GhostScript`), otherwise the items are dimmed and say so. When the
    result would not be smaller, nothing is created and the app tells you. On Linux the distribution's Ghostscript (`/usr/bin/gs`) is accepted from 9.55; a newer one (10.03.1 or later) is recommended, and the app says so after reducing with an older one.
  - **Lock with Password…** (the password is asked twice, fields are masked) → `contract (locked).pdf`;
    **Unlock…** asks for the current password → `contract (unlocked).pdf` without a password. A forgotten
    password cannot be recovered. Passwords with a line break are refused. Split, extract, rotate and
    reduce refuse a locked PDF and tell you to unlock it first.
  - How it is done: on the Mac with PDFKit (no extra tool); on Linux and Windows with the pypdf library
    (bundled on Windows), otherwise with `qpdf` (`sudo apt install qpdf`; the app offers to install it).
    Passwords are never passed on a command line: pypdf takes them inside the app, qpdf from a temporary
    file readable only by you that is deleted right after. Locking uses AES-256 on Linux and Windows
    (on the Mac the system's PDFKit chooses the strength).
  - In the terminal the same is `rscc pdf split|pages|rotate|compress|lock|unlock|info` (see [Terminal and scripts](#terminal-and-scripts-rscc)), in `rscc ui` F9 → *PDF…*; there the password is also asked without echo and never given as an argument.
- **Rotate Left / Right** rotates the images in place (as in Finder).
- **Recognize Text** reads the text from images and scanned PDFs (OCR) and saves it next to them as
  `name.txt`. It runs on this computer only, nothing is sent: on the Mac through the system (Vision), on
  Windows through Windows OCR (languages follow the installed language packs), on Linux through
  `tesseract` (`sudo apt install tesseract-ocr tesseract-ocr-slk`; without it the item is dimmed). PDF
  pages that already contain text are just copied out.
- **Transcribe Speech to Text** turns audio and video (mp3, m4a, wav, ogg, opus, flac, mp4, mov, mkv…) into
  `name.txt` next to the file (an existing file is never overwritten, you get `name 2.txt`). It runs entirely on
  this computer and nothing is uploaded. The app does not bundle whisper and uses it only when installed: either
  whisper.cpp (`whisper-cli`; macOS: `brew install whisper-cpp`; Linux: your distribution's package or
  https://github.com/ggml-org/whisper.cpp; Windows: a build of the same project) with a `ggml-*.bin` model (e.g.
  `ggml-large-v3-turbo-q5_0.bin` from https://huggingface.co/ggerganov/whisper.cpp into `~/.cache/whisper.cpp`, on Windows
  `%LOCALAPPDATA%\whisper.cpp`; `RSC_WHISPER_MODEL` points to another file), or OpenAI Whisper
  (`pip install openai-whisper`). Formats other than WAV are converted for whisper.cpp with `ffmpeg`. Both
  tools are MIT-licensed and not part of the app. Transcribing can take minutes.

  **Windows, two buttons:** in **Settings → AI → Speech to Text** the button **Install whisper.cpp** downloads a pinned
  whisper.cpp build (release b5907 from GitHub, 22 MB on x64, 4 MB on ARM64; picked by the processor), checks its size
  and SHA-256, unpacks it safely and puts `whisper-cli.exe` with its DLLs into `%LOCALAPPDATA%\whisper.cpp\rsync-commander` (a folder owned by the app; your own `bin` next to it is never touched and wins if it has a `whisper-cli.exe`).
  **Install ffmpeg** (also in **Help → Helper Tools**) runs `winget install Gyan.FFmpeg` in a console window; when it
  ends, the app finds ffmpeg without a restart. pip is not needed on Windows.

  **Which model:** the app takes the best one installed (turbo → large-v3 → medium → small → base → tiny).

  | Model (file) | Size | When |
  |---|---|---|
  | `ggml-large-v3-turbo-q5_0.bin` | 574 MB | **recommended** – nearly large-v3 accuracy, several times faster; on an M1–M4 Mac usually faster than real time |
  | `ggml-large-v3-turbo.bin` | 1.6 GB | the same without compression (slightly more accurate, more memory) |
  | `ggml-large-v3.bin` | 3.1 GB | the most accurate but much slower – for long recordings only on a strong computer |
  | `ggml-small.bin` | 488 MB | weaker computers without a GPU; fine for English, visible errors in Slovak and Czech |
  | `ggml-base.bin`, `ggml-tiny.bin` | 148 / 78 MB | just for trying it out |

  **By language:**
  - **Slovak, Czech, Polish and every language other than English:** only **multilingual** models – files **without**
    `.en` in the name. Best `large-v3-turbo` or `large-v3`; `small` works but with visible errors (diacritics, names,
    numbers). The language is detected from the recording.
  - **English:** a smaller model is enough; there are also English-only models `*.en.bin` (e.g. `ggml-small.en.bin`)
    that are slightly more accurate in English – but they **cannot transcribe Slovak or Czech** (they turn the
    recording into English nonsense). The app therefore prefers a multilingual model and Helper Tools warn when only
    an `.en` model is available.

  For Slovak, Czech and other smaller languages use turbo or large-v3 – small models make noticeably more mistakes.
  Installation on a Mac (Apple Silicon):

  ```sh
  brew install whisper-cpp ffmpeg
  mkdir -p ~/.cache/whisper.cpp
  curl -L -o ~/.cache/whisper.cpp/ggml-large-v3-turbo-q5_0.bin \
    https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin
  ```

  **Models in the app:** in **Settings → AI → Speech to Text** models can be downloaded with one click, chosen as the
  default (the circle), deleted, and you can also pick a **custom model** (**Choose Custom Model…**; the app checks that
  it is a ggml model). Downloads come only from the official whisper.cpp source on Hugging Face, show progress, can be
  cancelled, and the finished file is **verified by size and SHA-256 checksum** before use – if it does not match it is
  deleted. Only models inside the app's model folder (`~/.cache/whisper.cpp`, on Windows `%LOCALAPPDATA%\whisper.cpp`)
  can be deleted. A custom `ggml-*.bin` model can also simply be **put into the model folder** (button **Open Models
  Folder**) – it shows up in the list. With no default model chosen, the best installed multilingual one is used.

  **Hardware** (memory is approximate, while transcribing):

  | Computer | What it takes | Recommended model |
  |---|---|---|
  | Mac with Apple Silicon (M1 or newer), 8 GB RAM or more | whisper.cpp uses the GPU (Metal) by itself | `large-v3-turbo-q5_0` (~1 GB RAM), with 16 GB also `large-v3` |
  | Mac with an Intel CPU | CPU only – slower | `small`, turbo for short recordings |
  | Linux / Windows with an NVIDIA GPU | whisper.cpp built with CUDA (most packages are not) | `large-v3-turbo` or `large-v3` |
  | Linux / Windows CPU only (4–8 cores) | works, but slower than real time | `small`; turbo if you don't mind waiting |

  Memory per model: tiny ~0.3 GB, base ~0.4 GB, small ~1 GB, turbo-q5_0 ~1 GB, turbo ~2 GB, large-v3 ~4 GB.
  The first transcription takes longer (the model is loaded into memory).

  **Where to check what is current:**
  - whisper.cpp models and their sizes: https://huggingface.co/ggerganov/whisper.cpp
  - whisper.cpp documentation and requirements (Memory usage, Metal/CUDA support): https://github.com/ggml-org/whisper.cpp
  - accuracy comparison of models (English only): https://huggingface.co/spaces/hf-audio/open_asr_leaderboard
  - an independent comparison for Slovak (Whisper, Slovak fine-tunes, commercial services):
    https://github.com/ltchurik/sk-asr-bench

  Advanced: there are models fine-tuned for Slovak (e.g. `NaiveNeuron/whisper-large-v3-sk` on Hugging Face) that are
  more accurate in Slovak; for whisper.cpp they must first be converted to ggml (`models/convert-h5-to-ggml.py` in the
  whisper.cpp project) and set with `RSC_WHISPER_MODEL`.

The new files (ZIP, PDF or converted images) are selected in the pane when done. The conversion uses the system tool `sips`;
nothing needs to be installed.

## Edit a file in an editor

Select a file and press `F4` (or the **Edit** button, or right-click → *Edit in Editor*).
Handy for config files and scripts.

- A **local file** opens directly in the editor.
- A **file on a server** is downloaded to a temporary folder and opened. Every time you save
  it in the editor, the app uploads it back to the server by itself; the bottom line of the
  window shows the state (*✓ name uploaded to the server*). If the upload fails, the app
  tells you and retries on the next save. Watching lasts while the app is running – so
  finish and save in the editor before you quit Rsync Commander.
- **Which editor:** app menu → **Settings…** → Files & Transfers → Files → *Editor (F4)*. The list has the editors found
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
When a move to the Trash fails, the app asks again before deleting permanently. Ordinary keys do not confirm that question
(Enter and Esc cancel it): confirm it with the mouse, or from the keyboard with **⌥⌘⌫** (Linux and Windows **Ctrl+Shift+Delete**).
Deleting runs in the background and you can keep browsing; if it takes longer, a small window shows the progress, with **Stop** (items not yet processed stay) and **Hide** (the status line keeps showing the progress).

### Overwrite and Delete

The last option in the delete dialog is **Overwrite and Delete…**. It is meant for a USB stick or a
memory card from which a file (for example a scanned contract) should disappear so that ordinary
recovery tools cannot bring it back. A second dialog says honestly what kind of disk it is:

- **USB stick, memory card, HDD:** overwriting works. Ordinary recovery tools cannot restore the file;
  reading the chips in a lab cannot be fully excluded on flash memory.
- **SSD, copy-on-write file systems (APFS, btrfs, ZFS), network disks and cloud-synced folders:** the app
  warns that overwriting guarantees nothing (the disk may keep old blocks, snapshots or copies elsewhere)
  and offers **Delete Permanently Only**.
- **Encrypted disk (FileVault, LUKS, BitLocker):** an ordinary permanent delete is enough, and the app says so.

The dialog shows the count and size. On FAT and exFAT the hidden `._name` companion files that macOS
creates are overwritten too, but only files that really are such companions (recognised by their header), not any file whose name starts with `._`. An optional checkbox also overwrites the items in the stick's own Trash
(`.Trashes`, `.Trash-1000`). You confirm by typing the result of a small sum (e.g. 4 + 7). Progress appears as a row in the **Transfers** window
with a **Cancel** button (in `rscc ui` on the Transfers screen, `Ctrl+T`; the panes stay usable meanwhile). If you cancel in the middle of a file,
that one file is already damaged but keeps its name. If you quit the app while overwriting runs, it asks first
(**Wait** / **Cancel and Quit**), because the file being overwritten would stay damaged.

The same option is offered in the **What Takes Up Space** and **Find Duplicates** windows (in `rscc ui` Duplicates with F8).

Rules: one pass of random data plus a flush to disk, truncate, rename to a random name, delete; folders
recursively. Links (symlinks) are never followed – only the link is deleted. A file that has another
hard-link name is not overwritten – only this name is removed. Other mounted disks inside a folder are
skipped. Only local files are overwritten, never files on a server.

The offer is on by default. Turn it off in **Settings → Files & Transfers → Files**
(*Offer Overwrite and Delete when deleting*) or in `rscc ui` with F9. The setting is shared by the app,
`rscc` and `rscc ui`. From the terminal use `rscc rm --overwrite file`
(see [Terminal and scripts](#terminal-and-scripts-rscc)).

## Compare two folders and transfer only the differences

1. Open the first folder in one pane and the second in the other (one may be on a server).
2. Click **Compare…** (or `⌘D`).
3. A list of the files that differ opens. Each has a direction and a status:
   - **→ only on the left** / **← only on the right** – the file exists on one side only,
   - **→ newer on the left** / **← newer on the right** – it exists on both sides, one is newer,
   - **≠ differs, same time** – the app cannot tell which one is right; it is unchecked and you decide.
4. Uncheck what you do not want to transfer. Click the arrow of a changed file to flip its
   direction. `Space` checks or unchecks the selected rows.
5. **Synchronize Checked** starts the transfer – one left to right and one right to left.

Comparing changes nothing and synchronizing **never deletes**; use Mirror to delete in the
destination. By default size and modification time are compared. **Also compare file
contents** computes checksums – slower, but it also catches files with the same size and
time. The patterns from the *Exclude* field apply here too.

## Compare two files by content

Select two files in one pane, or a file in the active pane and another in the other pane (a
file with the same name is enough), and choose right-click → **Compare These Two Files** /
**Compare with the Other Pane** (or **Tools → Compare Files…**, `⌥⌘D`, `Ctrl+Alt+D` on Linux and
Windows). For text files the window shows the differing lines in colour (green added, red
removed); for binary files it says whether they are identical and where the first difference
is. If you have a diff tool (VS Code, BBEdit, Kaleidoscope, Meld, KDiff3, WinMerge …),
**Open In…** opens the files in it.

## Save a transfer as a job

Useful for what you do repeatedly – for example backing up photos to an external drive.

1. Set the panes as for a normal transfer: source in the active pane, destination in the
   other. Select items, or select nothing and the job works with the whole folder.
2. Menu **Jobs → Save as Job…** (`⌘S`), enter a name and a mode (Copy, Move, Mirror,
   Verify). The options below the panes are saved too (verification, limit, excludes…).
3. Run the job from the **Jobs** menu, or from the menu bar icon → **Saved Jobs**.
   The app asks before running; mirror and move show the same confirmations as elsewhere.

**Jobs → Manage Jobs…** renames or removes a job.

## Scheduled transfers and backups

“Copy this to the server in 10 minutes”, “back up Documents every evening at 22:00” – the app runs it itself,
as long as it is running (the menu bar or tray icon is enough; no cron, launchd or Task Scheduler needed).

1. Set the panes as for a normal transfer (select items, or nothing for the whole folder), then
   **Jobs → Schedule Transfer…**. A saved job can be scheduled too: **Jobs → Manage Jobs… → Schedule…**.
2. **Destination:** the folder in the other pane or any favorite folder or server. **Test Connection** checks
   right away that the server answers and the folder is writable (the disk is connected).
3. **When:** in N minutes, once at a time, every day, on chosen weekdays, or every N hours. The window shows
   when it runs first. A one-off transfer leaves the scheduled list after it succeeds (the result stays in
   its transfer row); a failed one stays with ✗ and can be run again.
4. **How to store it:**
   - **One current copy – changed files are overwritten** (default). A file that did not finish is
     completed on the next run.
   - **Copy + old versions aside:** before a file is overwritten or deleted, its old version is moved to
     `_verzie/date` in the destination – nothing is lost. Delete old versions whenever you like.
   - **A new dated folder on every run (snapshots):** like Time Machine. Unchanged files are only linked to
     the previous backup (hard links), so they take no extra space. Keep the last N snapshots (default 10),
     older ones are deleted – only the ones the app created itself. Works on APFS, ext4, NTFS and servers;
     on FAT/exFAT every file is copied again.
   - **Files in the destination:** overwrite only older files, or do not overwrite existing ones; verify
     with checksums (on by default).
5. The scheduled transfer appears at the top of the **Transfers** window (“⏰ Scheduled for 22:00”) with
   **Run now**, **Change time** and **Cancel**; the next time is shown next to the menu bar icon (in the tray
   tooltip on Linux and Windows).

What the app does around it:
- While anything is scheduled, and while any transfer, erase of a whole stick or "Overwrite and Delete" is running,
  the computer does not go to sleep when idle (the screen may turn off; closing a laptop lid still puts it to sleep).
  `rscc` does the same during a transfer, `rm --overwrite` and `wipe-device`.
- Two minutes before the start and after the end you get a notification. Nothing asks questions at that
  time – a scheduled mirror is confirmed when you schedule it.
- If the server cannot be reached or the disk is not connected, it tries again 3 times after 5 minutes.
- When quitting it reminds you that scheduled transfers do not run while the app is closed; a run missed
  while the app was not running is offered at the next start.

## Backups to a disk

Folders (for example Documents and Pictures) are backed up to an external disk, USB stick or SD card as soon as
you connect it. You set it up once.

1. Connect the disk, then **Jobs → Back up to a disk…** → **Add Disk…**. When a new disk is connected for the
   first time, the app also asks by itself (**Set Up Backup…** / **Not Now**). To stop the question for one disk,
   tick **Do not ask again for this disk** and press **Not Now**; for all disks, use **Settings → Backups**
   (**Ask whether to back up to a disk when it is connected for the first time**).
2. **What is backed up:** **Add Folder…**. A whole disk cannot be added. Neither can two folders with the same
   name (e.g. `Documents/Photos` and `Pictures/Photos`), because they would be mixed together on the disk.
3. **When the disk is connected:** **Back up automatically in the background** (default), **Ask first**, or
   **Do nothing, I will start it myself**. Optionally **Eject the disk after a successful backup**.
4. **Save**. Start the first backup with **Back Up Now**.

The backup runs in the **Transfers** window, where you can pause or cancel it. You get a notification when it
ends.

The app has to be running (the menu bar or tray icon is enough). To have it always running, turn on
**Settings → Backups → Start Rsync Commander after login** (the portable version and Flatpak do not have this
option). When the app starts, a disk that is already connected is backed up automatically only if the last
backup did not finish or is older than 12 hours.

**Where the files are:** on the disk in `Rsync Commander/<computer name>/`, e.g.
`Rsync Commander/<computer>/Documents/`. They are ordinary files – you can open and copy them without the app.
If the disk already holds a backup of another computer with the same name, the app does not overwrite it and uses the folder `<computer name> (2)`.
Disconnect the disk only after the notification “The backup is done.”

- **Restore:** copy the file or folder from the disk back to the computer.
- **Deleted files:** what you delete on the computer stays in the backup.
- **Older versions:** before a changed file is overwritten, its previous version is moved to
  `_verzie/<date_time>/` in the backup folder. Restore it the same way – copy it back.
- **How many versions:** **Older versions of each file** – with **All** (default) no older version is deleted
  automatically. With a limit, the app deletes the oldest ones after a successful backup. With **None** a
  changed file is simply overwritten. The app warns you when the disk is running out of space.

**A disk pulled out:** no half-written file is left under its proper name. An automatic backup finishes at the
next connection (with the other choices, you confirm or start it yourself).

**“There is no backup from this app on this disk yet.”** The app writes a mark into the backup folder. If it is
missing on the disk (for example the disk was reformatted or the folder deleted), an automatic backup does not
start by itself and the app asks first: a disk identifier alone can be imitated, and your files could be copied
to someone else's disk.

**Keep in mind:**
- The backup is **not encrypted** – whoever holds the disk can read the files.
- Symbolic links are not copied to FAT and exFAT disks. FAT32 cannot hold a file larger than 4 GB: such files are found before the transfer and nothing starts; the window offers to transfer the rest, in Terminal (`rscc`) add `--rsync-args "--max-size=4294967295"`. A disk backup copies the rest and reports them.
- One disk at home does not protect against fire or theft; keep a second one elsewhere.

## Clipboard and drag and drop

- `⌘C` copies the selected items to the clipboard, `⌘V` pastes them into the folder in the
  active pane, `⌥⌘V` moves them there. This also works between Finder and the app.
- You can drag items from pane to pane, onto a folder in the list, from Finder into a pane
  and from a pane to Finder. Dropping means a **copy**; hold `⌘` to move.
- Pasting and dropping start a normal rsync transfer with the current options; a move asks
  for confirmation.

## Tabs, history, filter and folder sizes

- **The `..` row** at the top of the list leads one level up – `Enter` or double-click. After
  opening a folder the cursor is on it, so you can walk around with the keyboard alone.
- **History:** `⌘[` returns to the previous folder, `⌘]` goes forward again.
- **Tabs:** `⌘T` opens a new tab in the pane, `⌘W` or the small “x” on the tab closes it, `⌃Tab` switches. The tab bar
  appears when a pane has more than one. Tabs with local folders are remembered.
- **Filter:** `⌘F` (or the button next to the path) shows a field; the list narrows as you
  type, ignoring case and accents. `Enter` returns to the list, `Esc` clears the filter.
- **Hidden files** (names starting with a dot): `⇧⌘.` as in Finder, menu **Pane → Show Hidden
  Files**, or the *Hidden files* checkbox below the panes. It applies to both panes, on a
  server too, and is remembered.
- **Folder sizes:** `⌥⌘I` or right-click → *Calculate Folder Size*. It measures the selected
  folders; with none selected, all folders in the pane. On a server it runs `du`.

## Find files

Menu **Tools → Find Files…** (`⇧⌘F`) searches by name in the active pane's folder and all
its subfolders. Type part of the name, or a mask with `*` and `?` (e.g. `*.jpg`).
The second field searches for **text inside files** (case and accents do not matter). Fill
in both to search only in files whose name matches, or leave the name empty to search every
file. Binary files and files over 50 MB are skipped.
Double-click a result (or **Go to File**) to open its folder in the pane with the file
selected. On a server the search runs `find`, and `grep` for text inside files.

**List in the pane:** results can be shown in the pane as a list (**Show in the Pane**) and copied, moved or
deleted as in a folder; `⌫` returns to the folder. The same is done by **To Panes** in the **Compare Folders**
window (differing items: left ones on the left, right ones on the right; a side on a server is skipped) and by
**Open File List…** (Pane menu on the Mac, File menu on Linux and Windows): pick a UTF-8 text file (at most 16 MB,
at most 20,000 paths) with one path per line – absolute, with `~`, or relative to the folder of the list, `#`
starts a comment – or a checksum list (`SHA256SUMS`). Only existing items on this computer are shown, and the
status tells how many are missing.

## Change the date and attributes

Right-click → **Change Date and Attributes…** (or **Tools**, `⌥⌘A`, `Ctrl+Alt+A` on Linux and Windows)
changes all selected items at once:

- **Date modified**: now, a given date and time, or **from EXIF** – photos get the date they were
  taken (handy after copying from a phone, when they all carry the copy date).
- **Read-only**, **Hidden** (Mac and Windows; on Linux a hidden file is one whose name starts with a
  dot) and **Executable** (Mac and Linux) – turn on, turn off or keep.
- **Also everything inside the selected folders** does the same for everything inside.

## What takes up space

**Tools → What Takes Up Space…** (`⌥⌘U`, `Ctrl+Alt+U` on Linux and Windows, or right-click in the pane)
lists the items of the pane's folder from the largest, with size and share. It also works on a server
(over SSH, like `du`). Double-click a folder to go in, **Up One Level** to go back, **Show in Pane** selects the item in
the pane. On this computer items can be **moved to the Trash** right away (after asking) or [overwritten and deleted](#overwrite-and-delete). It counts space on
disk and stays on one disk – disks mounted inside the folder are not included.

## Find duplicates

**Tools → Find Duplicates…** (`⌥⇧⌘F`, `Ctrl+Alt+Shift+F` on Linux and Windows) finds files with
**identical content** (whatever their names) in the active pane's folder and its subfolders. It
compares the size first, then the beginning of the file and finally the SHA-256 checksum of the
whole content, so the result is certain. Empty and hidden files are skipped.

Results come in groups, the biggest waste of space first. **Mark All but the Oldest** keeps the
original in every group; single files can be ticked or unticked. **Move Marked to Trash…** moves
them to the Trash (they can be restored) – the app never lets you mark a whole group. **Show in
Pane** (or a double-click) opens the file's folder with the file selected. Instead of the Trash you can also choose
[Overwrite and Delete](#overwrite-and-delete) (in `rscc ui` with F8).

## Checksums (SHA-256, MD5 …) and VirusTotal

Downloaded an ISO, a firmware or an installer and the page lists its SHA-256? Select the file
and choose **Checksums…** from the right-click menu (or **Tools → Checksums…**, `⌥⌘K`,
`Ctrl+Alt+K` on Linux and Windows).

- Just copy the checksum from the page **before** opening the window – the app takes it from
  the clipboard, picks the algorithm by its length and shows **✓ matches** or **✗ does not
  match** right away. You can also paste it into **Compare with**.
- Algorithms: SHA-256, SHA-1, MD5, SHA-512 and CRC32. For a selected folder every file in it
  (subfolders too) is checked.
- **Verify from File…**, or right-click a checksum file (`SHA256SUMS`, `x.iso.sha256`, `.md5` …)
  → **Verify Checksums…**, verifies every file listed in it.
- **Save…** writes the checksums to a file that `sha256sum -c` can read; **Copy** puts them on the clipboard.
- **Look Up on VirusTotal** opens the scan result for the file's checksum in the browser. The
  file itself is not uploaded – if VirusTotal does not know it yet, the page says so.
- On a server the checksums are computed there over SSH (`sha256sum`, `md5sum` …); nothing is downloaded.

## AI: Claude, ChatGPT, Gemini, Copilot and an AI agent

You can hand files to the AI you already use. No key and no setup – the app opens the service
in your browser and you decide what gets sent. The app itself sends nothing anywhere.

All AI features are in the **AI** menu in the menu bar (right after Tools) and, for files, in the right-click menu.

1. Select files → right-click → **AI → Ask AI…** (or in the menu bar **AI → Ask AI…**, `⌥⌘J`, `Ctrl+Alt+J`
   on Linux and Windows).
2. Pick the service (Claude, ChatGPT, Gemini, Copilot) and a **ready-made question** – summary,
   translation, proofreading, describe a picture, explain code, data into a table, better file
   names – or write your own.
3. **Open Claude** opens the service with the question filled in. The files are on the clipboard:
   paste them in the AI window (`⌘V` / `Ctrl+V`) or drag them there from the pane. Short text
   files (up to 6,000 characters together) can go right into the question.

Gemini gets the question in the link too; Google does not document that link, so when the files
are part of the question, the whole question is also on the clipboard – if Gemini does not fill it
in, just paste it (`⌘V` / `Ctrl+V`). Copilot (copilot.microsoft.com) has no link that carries a question, so only its page opens and
the question is on the clipboard – paste it (`⌘V` / `Ctrl+V`). On the Mac (and Windows) Claude can open in the Claude app instead of the browser.

An **AI agent** (Claude Code, Gemini CLI, Codex or GitHub Copilot CLI) works with the files in the folder directly –
it can read, edit, rename or sort them and asks before doing anything. Right-click → **AI → Open
AI Agent in This Folder** starts it in Terminal in the pane's folder. Install it once, e.g.
[Claude Code](https://code.claude.com/docs/en/quickstart) or
[GitHub Copilot CLI](https://docs.github.com/en/copilot/how-tos/copilot-cli/set-up-copilot-cli/install-copilot-cli) (command `copilot`, log in on first run).

Everything is set in **Settings → AI → Basics**: the default service, a custom address (e.g. a company
ChatGPT), which agent to start (the tab shows whether it is installed and links to its guide), which
**terminal** opens it – on the Mac Terminal, iTerm, Ghostty, WezTerm, kitty or Alacritty, on Linux
Konsole, GNOME Terminal, Ghostty, kitty and others, on Windows Windows Terminal, PowerShell or cmd;
the same terminal is used for Open Terminal in This Folder – and whether AI appears in the right-click menu. Whatever you put into an AI is processed by that
service under its terms – send sensitive and company files only where you are allowed to.

### AI in the app (answers right in the app)

The AI can answer right in the app: through **Local AI** on this computer ([Ollama](https://ollama.com), no key),
through your own server (LM Studio and others) or with your own API key (Claude, OpenAI, Gemini). It is off by default.

**Local AI:** in **Settings → AI → Basics** click **Set Up Local AI…**. If Ollama is missing, its installation is
offered. The catalog has Gemma 4 (E2B 4.6 GB from 8 GB of RAM, 12B 8 GB from 16 GB, 26B 18.7 GB from 32 GB, on a Mac with Apple silicon 7.5 / 7.7 / 16.1 GB;
Apache 2.0 licence, reads text and pictures). **Download** asks first; progress is in the Transfers window with Cancel.
In **Other model** you can enter a name from the [Ollama library](https://ollama.com/library) (e.g. `qwen3:8b`) or
`hf.co/namespace/repo`; check its size, licence and memory needs on the model's page. The model list shows every model
in Ollama that runs on this computer – Local AI never uses cloud or remote ones. A model downloaded from this tab is
selected and AI in the app is turned on (unless another installed model is already selected).

A cancelled download leaves parts of files in Ollama; the **Delete Unfinished Download…** button (here and in **AI → Translation**) removes them after you confirm, and finished models stay. While an Ollama the app did not start is running, complete files without a model are removed only after an hour (or once you quit it). On Linux the button is offered only when the app runs Ollama itself (not for a system service or an Ollama you started).

1. **Settings → AI → AI in the App**: choose the service. For an online service paste the key and **Save** (the key
   goes to the Keychain; on Linux to the system keyring through `secret-tool`, on Windows to the Credential
   Manager). **Where to get a key** opens the service's page. For your own server enter its address
   (e.g. `http://localhost:1234/v1`) – no key needed.
2. **Load List** shows the models the service offers; for Claude the default is `claude-opus-5-5`.
   **Test** sends a short test question.
3. In the **Ask AI** window choose **Answer Here – … (API)**. Below the question you see what is sent
   and where (text files up to 200 kB, images scaled to 1568 px, PDF up to 20 MB; anything else is
   not sent). The answer opens in its own window – copy it or save it as `.md`.
4. **Batch Rename → Suggest Names with AI**: the AI reads the content of the selected files (15 at a
   time) and suggests names; the field next to the button takes instructions ("date first", "no
   accents"). The extension is kept and the suggestions show in the table – nothing is renamed until
   **Rename**. The window's rules (mask, replace, lower case) apply on top of the AI's names.

5. When a transfer fails or a server folder cannot be loaded, the error window has **Explain with AI** –
   only the error text is sent (no files) and the AI says in plain words what happened and what to do.
   A failed transfer in the **Transfers** window has the same item in its menu.
6. **In words** – type a sentence and click **Fill In (AI)**; only that sentence is sent and the AI fills
   in the form, which you check before anything happens:
   - **Find Files**: "photos from summer 2024 larger than 5 MB" → masks `*.jpg *.heic …`, size and date
     range (the search itself runs on your computer or the server; several masks separated by spaces work
     without AI too).
   - **Copy options → Exclude → ✨**: "without node_modules, temporary files and videos" →
     `node_modules/, *.tmp, *~, *.mp4 …` added to the field.
   - **Schedule a Transfer → In words**: "every working day at 22:00, keep 5 versions" → when, time, days,
     how to keep copies. Source and destination stay those of the transfer.
7. **Compare Folders → Summarize (AI)**: a few sentences on what differs and what to synchronize. Before
   sending, the window shows exactly what goes out – the paths of the differences (at most 300), never
   the contents of files – and sends only after **Send**.
8. **AI → Sort Folder (AI)…**: the AI gets only the names of the files in the folder (at most 300)
   and suggests subfolders (Invoices, Photos/2024 …). The table shows the suggestion; edit the target,
   uncheck what should stay, then **Move Selected**. Nothing is overwritten (a file whose name is already
   in the target stays put) and while the window is open, **Undo** moves everything back and removes the
   folders it created if they are empty.
9. **AI → What to Do with the Selected? (AI)…**: select up to 100 items in the pane (a folder on
   this computer) and the AI gets only their **names, whether each is a folder or a file, and sizes** –
   never contents (the window names the server it goes to). It proposes at most 6 steps from a fixed
   list: pack into ZIP, make a PDF, convert to JPEG/PNG, recognize text, write SHA-256 checksums
   (`SHA256SUMS.txt`), move into a **new** subfolder, rename one item (the extension stays) or copy to
   the other pane (the normal transfer with verification). **Nothing is deleted or overwritten.** The
   app strictly validates every step itself (unknown actions, foreign item numbers and unsafe names are
   dropped); you see them in the table, can uncheck some, and only **Run Selected** runs them one by one.
   Afterwards the proposal is cleared – ask for a new one with **Suggest**.

You pay the service for what you use. Your own server (e.g. Ollama on this computer) keeps the files
at home. The own-server address must be `https://`; `http://` is allowed only for this computer and
the local network.

### Rsync Commander as a tool for AI (MCP)

Claude Desktop, Claude Code and other apps that support **MCP** (Model Context Protocol) can use Rsync
Commander as a tool. You tell the AI what you want; it looks at folders, compares them, starts a copy
with checksum verification and follows it. The app asks you before every step.

**Setup:** **Settings → AI → MCP**:
- **Copy the Command for Claude Code**: paste the command into a terminal once.
- **Copy the Settings for Claude Desktop**: in Claude Desktop open *Settings → Developer → Edit Config*,
  paste the “rsync-commander” part into “mcpServers” and restart Claude.

On Linux and Windows the command is `rscc mcp`. On a Mac it needs Python 3 (`brew install python` or
`xcode-select --install`). Overview: `rscc mcp --help`.

**Examples of what to ask:**
- “Back up the Documents folder to the server backup:/data and check that all of it arrived.”
- “Compare ~/Projects with the copy on the server and tell me what is missing there.”
- “Which transfer failed today and why?” (it reads the transfer logs, also from the app window and scheduled runs)
- “Find all PDF invoices in Downloads.”
- “Is ~/Photos/2026 the same as the copy on the NAS? Verify it with checksums.”

**What the AI may do:**
- **Always allowed:** browse folders (also on servers over SSH), find files, compare, compute
  checksums, copy and verify.
- **Move and mirror** delete files, so they are off. Allow them with `rscc mcp --allow-changes` in the
  AI app's settings. Even then the AI should run a dry run first and show you the result.
- Without `--allow-changes` a copy **never overwrites** a file that already exists in the destination, and
  local paths must lie in your **home folder**, the **system temporary folder** or on an **external drive**
  (`/Volumes/…` on a Mac, `/media`, `/run/media`, `/mnt` on Linux, another drive letter on Windows);
  everything else (`/`, `/opt`, `/Applications`, `C:\` …) is refused. Even there, hidden folders and files
  (`.ssh`, `.config`, `.zshrc` …), `~/Library`, `AppData`, folders with programs (every folder on `PATH`,
  `~/bin`, `~/Applications`), `LaunchAgents`/`LaunchDaemons`, the Windows `Startup` folder and PowerShell
  profiles (`Documents/PowerShell`, `Documents/WindowsPowerShell`) cannot be a source or a destination and are
  not transferred from inside a copied folder either (upper and lower case alike). The same rules apply to
  listing, finding, comparing and checksums; `hidden: true` is ignored. Checksums are computed only for
  regular files. Windows network paths (`\\server\share`) are refused. A server whose host key you do not
  know yet is not connected (its host-key question is answered “no”).
- **Servers** are reached only over SSH (`user@server:/path`); the rsync daemon (`rsync://…`, `server::…`) is
  always refused. As on this computer, only the server home folder (`~/…`, relative paths, `/home/<name>/…`,
  `/Users/<name>/…`, `C:/Users/<name>/…`), `/tmp` and drives (`/mnt/…`, `/media/…`, `/Volumes/…`, `/volume1/…`,
  `/share/…`) are allowed – web folders such as `/var/www`, `/srv`, `~/public_html` or `/volume1/web` are not. Inside them hidden
  names, `Library`, `AppData`, `LaunchAgents`, `Startup`, `PowerShell`/`WindowsPowerShell`, `~/bin` and
  `~/Applications` are refused (in any letter case, also with look-alike letters such as `ſ`), and so are
  shared Windows profiles (`C:/Users/All Users`, `Default`, `Public`), NAS system folders (`@appstore` …),
  path parts starting with `-`, the system disk of a Mac server (`/Volumes/Macintosh HD/usr` …),
  backslashes, `C:folder`, wildcards, `..` and another user's `~name` – even with `--allow-changes`. Symbolic
  links on the server cannot be checked from here – a link in an ordinary folder can still lead elsewhere. That is
  why transfers started by the AI never copy symbolic links, and a copy is refused when the destination already
  has a link where a folder would go (files would be written through it).
  Checksums handle at most 20 GB per call.
- **Protection model (both modes):** credential places (SSH and GPG keys, cloud and tool tokens, browser
  profiles, password stores, shell history …) are never readable or copyable by the AI, and login and startup
  places (shell startup files, autostart, LaunchAgents, PowerShell profiles, program folders) are never writable –
  with or without `--allow-changes`. They are recognised by place **and** by the file's identity, so another
  spelling of the path, a symbolic link, a hard link or a link target does not get around it. The default mode
  additionally hides hidden files and system folders. **The limits, plainly:** the list is by name and place and
  cannot be complete; `.env` files and key files kept elsewhere (for example a `*.pem` in Documents) are **not**
  recognised; a copy of the home folder on another disk (a backup, a clone) is **not** recognised. So do not keep
  real secrets where the AI may read.
- **Server passwords** come only from the system wallet (Keychain, KWallet/GNOME Keyring, Credential
  Manager) or an SSH key. The AI never sees them.
- File names and listings the AI receives are data only. Rsync Commander tells it so, but keep an eye
  on dangerous steps (deleting) yourself.
- When the AI app disconnects, transfers it started are cancelled.

## Offline file translation

`rscc translate` translates subtitles and documents on this computer through [Ollama](https://ollama.com). Only a model running locally is used: the address is always `127.0.0.1`, nothing leaves the computer, and models marked as cloud models are refused.

On a computer you share with other people, another user's program could occupy the Ollama port (`127.0.0.1:11434`) and receive the text you translate. On such a computer, start your own Ollama first and keep it running.

- **Formats:** srt, vtt (numbers and times stay), txt, md, docx, odt, epub (formatting stays), plus the three below.
- **Subtitles of a video (mkv, webm):** **Translate…** on a video lists its subtitle tracks; you pick one (by default the first text track in the source language, otherwise the first text track). Text tracks (SRT, ASS/SSA, WebVTT) can be translated; picture subtitles (PGS, VobSub) are listed but greyed out with the reason “picture subtitles cannot be translated”. The video is only read: the track is extracted into the private folder of the translation. The result is placed next to the video as `Video.sk.srt` (`.vtt` for WebVTT), the name players such as VLC, mpv, Plex or Jellyfin load by themselves; a partial result is `Video (sk, čiastočný).srt`, which is deliberately not loaded. ASS/SSA becomes SRT: text and timings stay, styles, positions and effects are dropped (a note says so). It needs MKVToolNix (`mkvmerge`, `mkvextract`); when it is missing you get the same offer as for the other video tools. Stop and resume work per track (`rscc translate Video.mkv --tracks` lists them, `--track N` picks one). mp4/m4v subtitles are not supported.
- **PDF and images (png, jpg, tif, heic):** the text of the document is translated and the result is a text file next to the original, `name (sk).txt` (never a translated PDF); pages are separated by lines `--- 2 ---`. The text layer is used when there is one; scans and images go through the text recognition of the system (Vision on macOS, tesseract or Windows OCR elsewhere). Limits: 500 pages, 200 MB per PDF, 100 MB per image, 8 MB of text, 30 minutes of recognition; a password-protected PDF has to be unlocked first. `rscc` alone reads the text layer with pypdf or pdftotext and scans with tesseract.
- **Result:** a new file next to the original, `name (sk).ext`; the original is never overwritten and a taken name gets a number.
- **Installing Ollama:** when it is missing, **Settings → AI → Translation**, **Helper Tools** and **Features** offer **Install Ollama…**. Nothing happens before you confirm the shown command: on macOS `brew install ollama` in Terminal (without Homebrew the download page opens), on Windows `winget install -e --id Ollama.Ollama` (without winget the page opens), on Linux the distribution package through apt when there is one. Otherwise the window shows the official command `curl -fsSL https://ollama.com/install.sh | sh` to copy: it asks for the administrator password and installs a system service, so the app never runs it. After the installation return to the window or click **Check Again**.
- **Downloading a model:** in the catalog of Settings → AI → Translation click **Download (size)** and confirm (the confirmation shows the size, the free disk space, a warning when the computer has too little memory for the model and a link to the [Gemma Terms of Use](https://ai.google.dev/gemma/terms) that apply to TranslateGemma). The progress is in the catalog and in Transfers, both with **Cancel**; one model downloads at a time and closing Settings does not stop it. When you start a stopped download again, Ollama usually continues where it stopped; older versions may start again from the beginning. **Delete…** removes a model (after a confirmation; other programs that use Ollama lose it too; refused while a translation uses Ollama). In the terminal: `rscc translate --models`, `rscc translate --pull translategemma:12b`, `rscc translate --remove translategemma:12b` (`--yes` skips the question). Only models of the app's catalog are downloaded or deleted, and nothing is downloaded without your confirmation.
- **Ollama starts and stops by itself:** when Ollama is installed but not running, the app starts `ollama serve` for the time of a translation (only on `127.0.0.1`, with cloud features switched off, output in the `ollama-serve.log` file in the logs folder) and stops it about a minute after the last translation, so the model does not keep holding memory. A row in Transfers says so and offers **Keep Running** (until you quit the app) and **Stop Now**. An Ollama you started yourself (a terminal, the Ollama app, a service) is never stopped. On macOS the program inside the Ollama app (`Ollama.app/Contents/Resources/ollama`) is used too; the app window itself is never launched, so if that program is missing start Ollama yourself. `rscc translate` with several files in one call keeps one Ollama for all of them; in a script that calls it once per file, start `ollama serve` yourself or pass all files in one call, otherwise the model is loaded again each time. Switch it off in Settings → AI → Translation (**Start and stop Ollama automatically**) or with `rscc translate --no-start-ollama`. On Windows, if you close the app while another translation (for example `rscc`) is still using the Ollama the app started, Ollama keeps running until you stop it or sign out.
- **Usage:** `rscc translate book.epub --to sk` (also `--from`, `--tone formal|informal`, `--model`, `--json`). `rscc translate --status` shows whether Ollama runs, which models are installed, the recommended model for the memory and graphics card of this computer and a short note on every model.
- **Glossary:** `--glossary terms.txt` is a UTF-8 file with one entry per line, `source = target` (two tab-separated columns or a `.csv` from a spreadsheet work too); lines starting with `#` are comments. At most 200 entries of 100 characters per side; only the terms found in a segment are sent to the model. For example:

  ```
  # my terms
  printer = tlačiareň
  invoice = faktúra
  ```

- **Speed:** short neighbouring lines (for example a table of contents) are sent together, so they go faster.
- **From the window (macOS, Linux, Windows):** right-click a file → Quick Actions → **Translate…** (srt, vtt, txt, md, docx, odt, epub). The dialog sets the target and source language, tone, model and glossary; each file gets its own row in Transfers with the progress, the last translated sentence and a remaining-time estimate (files are translated one at a time). When Ollama is only not running, the item stays available and the app starts it (unless you switched the automatic start off); if it then turns out that no model is installed, you get the steps. When Ollama is missing or no model is installed, the item is disabled and **How to Install the Translator…** below it shows the steps (on the Mac it opens **Helper Tools**, where Ollama and the translation model are listed separately). **Stop** saves the unfinished translation; the next **Translate…** of the same file into the same language offers **Continue** or **Start Over**. Ollama and the model are also listed in **Helper Tools**; if you want more, there is the separate program [Perfect Offline Translator](https://offlinetranslator.app).
- **Translation window:** it opens when a translation starts (one for all files started together) and shows the file, language, model, progress, remaining time and the translated text as it appears; for a very long text only the end is kept. **Stop** stops the running file, **Continue** resumes it with the same choices, **Save Translation So Far…** writes the partial file; when finished there are **Show in Pane** and **Copy Text**. **Close** only closes the window, the translation goes on; **Show Translation** in the row in Transfers opens it again.
- **From the AI menu:** **AI → Translate…** does the same for the files selected in the active pane (under the same conditions as above it is disabled with the note “(needs Ollama and a model)” and followed by **How to Install the Translator…**). The right-click quick action stays as it was.
- **Any language pair:** the dialog has **Translate to** and **From language** (default *Automatic*), so English → French or German → Slovak work the same as anything → Slovak. There are 51 languages (those of the TranslateGemma models; regional variants such as `pt-br` or `zh-tw` work in `rscc translate --to`), and their names are shown in the language of the app. When the chosen model is not known to support the source or target language, the dialog shows a note (it never blocks); Hy-MT3 is marked as “languages not known” because the catalog has no list for it.
- **Glossary in the window:** a glossary says how names, technical terms and other words must always be translated; you usually do not need one, the model knows ordinary words. **Glossary (optional)** → **New…** opens a small table with two columns, *Original term* and *Translation*: type the pairs (Enter or Tab moves on), or paste two columns copied from a spreadsheet, then **Save**. You do not choose a place or a format: the app keeps the file in its own data folder; if it already holds a glossary of that language, that one opens. **Open as Text** edits the same file in your text editor. **Choose…** takes a file you already have: `source = target` per line (as above), two tab-separated columns, or a `.csv` from a spreadsheet (commas or semicolons, saved as UTF-8). The file is read again when you press **Translate**. **Clear Choice** translates without one. **What is a glossary and where to get one?** under the buttons explains this in the app and links to places where official terms can be looked up (IATE, Microsoft Terminology).
- **One glossary per language:** **AI → Translation Glossaries…** (or **Settings → AI → Translation → Glossaries**) assigns a file to each target language: pick the language, then **Choose…** or **New…**; **Edit** opens it in the same table (comments and lines you did not change stay as they are; a `.csv` is never rewritten, the app saves its own copy; a file that cannot be read is not overwritten: you get the line number and **Open as Text**), **Remove** only forgets the assignment (the file stays). The **Translate…** window preselects the glossary of the chosen target language and follows when you change it, until you choose or clear one by hand. **Always use for this language** in the window stores the chosen file for that language. A missing or broken file is reported under the field and the translation can still run without it. A continued translation keeps the glossary it started with.
- **Settings → AI → Translation:** shows whether Ollama is running, not running or not installed, the installed models, the recommendation for the memory and graphics card of this computer and a catalog of models with disk and RAM needs, supported languages and the **Download** / **Delete…** button of each one (the `ollama pull …` command is in the tooltip), plus a link to ollama.com. Here you also choose the **default model, target language and tone**; the Translate… dialog starts with them.
- **Saved continuously:** the translation is saved after every finished request, so an app quit, a crash or a power loss loses at most the request in flight. **Translate…** on the same file and language then offers **Continue**. In the terminal: `rscc translate FILE --to sk --resume`.
- **Save what is done so far:** after **Stop** (button in the row in Transfers, or in the **Translate…** dialog) **Save Translation So Far…** writes a real file next to the original, for example `contract (sk, čiastočný).docx` (the word means "partial"): translated segments are in place, the rest stays in the original language. Nothing is overwritten (a taken name gets a number), the saved state stays, so **Continue** still works and the final file is not affected. In the terminal: `rscc translate FILE --to sk --save-partial`.

**Which model?**

| Model | Disk | Memory (RAM) | For |
|---|---|---|---|
| TranslateGemma 4B | about 3.3 GB | 8 GB | quick tries; the quality is clearly weaker |
| TranslateGemma 12B | about 8 GB | 16 GB | **recommended**: documents and subtitles |
| TranslateGemma 27B | about 17 GB | 32 GB or more; on Linux and Windows also a graphics card with 16 GB | demanding texts; best style, slow |

Hy-MT3 (the smallest model) is found among the installed models by the name `hy-mt`.

### What we tested

Apple M4, 24 GB RAM, Ollama 0.40.25, English → Slovak:

- **Short business texts** (8 sentences): 4B took 8 s, 12B 23 s. 4B mixes in Czech words and wrong genders, 12B is nearly right.
- **36 subtitles:** 4B about 23 s.
- **Moby Dick** (Project Gutenberg EPUB), chapter 1 with 12B: readable but with word errors (the title “THE WHALE” became “VLAK”). Long paragraphs ran at about 35 characters per second, memory about 9 GB.
- **Moby Dick, the first four paragraphs** (about 2,750 characters) with 27B: 6 min 44 s (about 7 characters per second), memory 16.6 GB, the Mac swapped heavily. The style is clearly better, but errors remain (“Volajte mi Izmael”, “lath and plaster” → “šalátové dosky”).

Linux notebook, NVIDIA RTX 3060 Laptop with 6 GB, 41 GB RAM, Ollama 0.40.15, English → Slovak; one run each, while the computer was in normal use:

- **36 subtitles:** 4B 9 s, 12B 99 s.
- **Moby Dick, the same four paragraphs:** 4B 14 s (about 195 characters per second), 12B 2 min 53 s (about 16 characters per second). 4B fits on the graphics card completely; of 12B about a quarter runs on the processor, hence the difference.
- **Quality:** 12B is clearly better. 4B sometimes makes up words or meaning. Both turned “Service contract” into “Služobná zmluva”.

**Conclusion:** 12B for documents and subtitles; 27B for demanding texts on Macs with an Apple chip and 32 GB or more, or on Linux and Windows computers with 32 GB and a graphics card with at least 16 GB. Without such a card the app recommends 12B at most; you can still choose 27B yourself. A translated book is fine for understanding, not for publishing.

Speed depends on your computer; a strong GPU helps a lot. **We welcome your own results** (computer, RAM/GPU, model, language pair, time, how good it was) as an [issue](https://github.com/Lacike007/rsync-commander/issues/new/choose) in the project repository or by e-mail to <rsynccommander.relapse181@passmail.net>.

## Speech to text with live saving

**Transcribe Speech to Text** (right-click an audio or video file → Quick Actions) turns speech into text on this computer with [whisper.cpp](https://github.com/ggml-org/whisper.cpp); nothing is sent to the internet. On the Mac install whisper.cpp as **Helper Tools** shows; on Windows use **Install whisper.cpp** in **Settings → AI → Speech to Text**; on Linux take your distribution’s package or build it from the project. Models (`ggml-*.bin`) are downloaded and managed in **Settings → AI → Speech to Text** on all three, only when you click.

- **Settings first:** the dialog asks for the **model** (the installed ones, the default is preselected and a line says which model will be used, with a note on speed and quality), the **language** (**Automatic** or a specific one), the **output** (`.txt`, optionally `.srt` and `.vtt` subtitles with times) and **Translate speech into English** (whisper's built-in translation; only multilingual models, off by default).
- **Live window and Transfers:** every file gets a row in Transfers (files go one at a time) and a window with the text so far, which scrolls, can be selected and has **Copy Text**. The percentage is computed from the end of the last segment and the length of the file; when the length is unknown, no percentage is shown. **Show Transcript** in the row reopens the window.
- **Where the result is:** when it finishes, the window shows **Saved: name.txt** (also `.srt` and `.vtt`) and the full path of the folder, the one with the original; **Show in Pane** opens that folder in the active pane and selects the files. The same applies after **Save Transcript So Far…**.
- **Saved continuously:** each finished segment is saved at once to a private folder of the app, so quitting, a crash or a power loss loses at most the segment in flight. **Stop** keeps everything; the next **Transcribe…** of the same file with the same model and language offers **Continue** (whisper starts again from the last finished segment) or **Start Over**. If the source file changed (size or date), the saved state is not used.
- **Save what is done so far:** **Save Transcript So Far…** writes `lecture (čiastočný).txt` (the word means "partial") next to the original and overwrites nothing; the state stays, so **Continue** still works.
- **Safe with hostile audio:** the text is plain text only, control characters are removed, line and total length are limited, and nothing is passed to a shell. Stop and quit end the whole process, including whisper's helpers.
- **Terminal:** `rscc transcribe lecture.mp3 --language sk --format txt,srt` (also `--model`, `--translate`, `--json`, `--resume`, `--save-partial`, `--models`); see `man rscc`.

## Open an archive like a folder

Press **Enter** (or double-click) on an archive – zip, tar, tar.gz / bz2 / xz / zst, 7z, rar,
cab, lha, cpio, xar, deb, rpm – and the pane shows what is inside. Go deeper and back with
the usual keys; the `..` row at the top leaves the archive.

- **Copy out:** select items and press **F5** (or drag them to the other pane, or ⌘C and
  ⌘V). The app extracts them to a temporary folder and copies them to the destination.
- **Open a file:** Enter extracts it to a temporary folder and opens it in its usual app.
- **Read-only:** you cannot copy into an archive, move, delete or rename inside it; the app
  says so when you try. To open the archive in its own app instead, use right-click →
  **Show in Finder**.
- `arj` archives, and 7z or rar files the built-in tar cannot read, need 7-Zip:
  `brew install sevenzip`. Without it, Enter on an `.arj` opens it in its default app.
- An archive inside an archive is not entered; copy it out first.

## Features and add-ons

The app can do a lot, and you do not have to use everything. **Help → Features and Add-ons…** (also in the app menu on the Mac, in the menu bar icon's menu, as a button in **Helper Tools**, and on the last card of the getting-started tips) opens one window with the features **grouped by what you want to do**: speech to text, file translation, PDF tools, videos and subtitles, documents to PDF, archives, sending to a TV, text recognition, HEIC photos, USB sticks and disks (Linux), network disks and passwords (Linux) and the AI assistant. Groups that do not exist on your system (for example HEIC photos on the Mac) are not listed.

Each group shows what it gives you in one sentence, whether it is **ready** or what is **missing**, the approximate download size where it is known, and the programs outside the app it uses with their licence where the project states it (none of them is part of the app). Then:

- **Install** appears only where the system has a safe automatic way the app already uses: Homebrew in Terminal on the Mac, winget in a console window (and the whisper.cpp installer in Settings) on Windows, the system's password window with `apt` on Linux. It first shows you **the exact command**; nothing is installed until you confirm.
- **How to do it by hand** lists the same command (or the program's own website, https only) for every missing part. Models (speech to text, translation) are never downloaded silently: **Model Settings…** leads to the Settings tab where you choose and download them.
- **Show in menus** (groups that have menu items) turns the group's menu items and quick actions off – they are hidden, not just greyed out – so you get a simpler app. The setting is stored per computer; come back to this window to turn them on again.

On Windows the installer has a page **What do you want to use?** with the same groups (all ticked by default). The installer installs nothing extra: it only remembers the choice; at the first start the app hides the groups you did not tick from its menus and, if you left some out, opens this window with your choices marked. Silent installs, the one-click update and winget do not show the page and never change your settings.

## Helper tools

**Helper Tools…** in the app menu, in the menu bar icon's menu and in Settings lists the
tools the app relies on – rsync, ssh, tar, 7-Zip, Homebrew – and the optional ones (LibreOffice, MKVToolNix for audio tracks and subtitles in MKV, Ghostscript for reducing PDFs, qpdf on Linux, whisper.cpp and
ffmpeg for speech to text and for video details in the info window; on Linux also udisks2, exfatprogs, dosfstools and ntfs-3g for erasing or renaming a stick, card or external disk) with what each
is for, whether it is installed, and the command that installs it. Optional tools are not bundled – the app uses them
only when they are installed. Run the command in Terminal and press
**Check Again**. The window opens by itself once, on first launch, only if rsync or ssh is missing or too weak; everything optional is chosen in [Features and add-ons](#features-and-add-ons) instead.

The window is split into the tabs **Basics**, **Documents**, **Audio and Video** and **Translation and Cloud**; a number after a tab's name says how many of its tools are missing or too old. It can be resized, each tab scrolls on its own, and on the Mac you can keep using the app while it is open (Esc or ⌘W closes it).

Each installed tool also shows its **version**. A tool below the minimum the app can work with (for example
Ghostscript before 10.03.1, which has known holes in its safe mode) is flagged as too old. **Update** uses
the package manager the tool was installed with – Homebrew on macOS, apt on Linux, winget on Windows – and first
shows you the exact command; it runs only after you confirm (macOS: in Terminal; Linux: with the system's
password window; Windows: in a console window). Nothing updates by itself. A tool installed by hand has
**Open Page** instead, which opens its download page. The tools bundled with the Windows installer (rsync, ssh)
are updated together with the app.

**Check for Newer Versions** (button in Helper Tools) asks only the package manager each tool was installed with
whether a newer version exists – Homebrew on macOS (`brew outdated`, from its local lists, without `brew update`),
apt on Linux (`apt-cache policy`, from the local package lists; no root, no `apt update`), winget on Windows
(`winget upgrade`). Nothing is downloaded or installed; the result appears quietly under the tool as *A newer
version is available: X*. For a tool installed by hand the version cannot be determined – the row says so and shows
the tool's download page. The result is stored with the version it was checked for, so it disappears once you update.
**Settings → Check for newer tool versions once a week** (off by default) does the same check in the background at
most once every 7 days when the app starts; it never shows a pop-up.

**Lowest safe versions.** The app has a built-in minimum for some tools (Ghostscript 10.03.1, rclone 1.65). Each
release may additionally carry a short list of higher minimums inside its signed update manifest
(`rsync-commander-update.json`, Ed25519 signature). The app reads it only when the signature verifies, validates it
strictly and takes the higher of the two – a manifest can only raise a minimum, never lower it. A tool below the
raised minimum is flagged in Helper Tools with the reason; for tools that open files from untrusted sources
(Ghostscript, qpdf, ffmpeg, MKVToolNix, 7-Zip, LibreOffice, tesseract) a release can also make the app refuse to use
it (where the app already refuses a too-old Ghostscript, it uses the raised number). The manifest is fetched from the
latest release on GitHub at most once a day – when *Check once a day for a new version* or the weekly tool check is
on, and whenever you press **Check for Newer Versions** – and kept locally (its signature is checked again every time
it is loaded). Older app versions ignore the extra field. Models (speech-to-text, translation) are never updated
automatically and no "newer model" check exists.

### Own path to a helper program

The app finds its helper programs (ffmpeg, qpdf, Ghostscript, MKVToolNix, 7-Zip, LibreOffice, rclone, Ollama, whisper.cpp, tesseract, git …) in the usual places, exactly as before. If yours lives somewhere else, click **Choose Path…** in its row and pick the program; **Restore Default** goes back to the normal search. Nothing changes for a tool without an own path. The same setting is shared by the Mac app, the Linux/Windows window and the terminal tool: `rscc tools path` lists the paths, `rscc tools path ffmpeg /opt/tools/ffmpeg` sets one and `rscc tools path ffmpeg --reset` removes it.

The choice is checked at once and an invalid path is not saved (the reason is shown): the path must be complete, the file must have the right name (`ffmpeg`, `qpdf`, `gs` …), be executable, and – the safety rule – **belong to you or to an administrator (root) and not be writable by anyone else**, and so must its folders – every folder on the way counts, including folders reached through symbolic links; a group-writable folder is fine only when the group is your own private group (Linux, local accounts only – never on the Mac, and never for directory-service accounts). On Windows the file must be an `.exe` on a fixed local disk (not a network, removable or virtual drive); in Program Files or your profile it is accepted at once, elsewhere (for example `D:\tools`) the app checks the folder permissions and, if anybody other than you, SYSTEM, Administrators and TrustedInstaller can write there or owns it (any other user, group, Domain Users, Everyone…), asks once whether to use it anyway (the answer is remembered with the path; in `rscc` add `--accept-shared`). On Windows the app stores and runs the real path (after links and junctions) and tells you when it differs from the one you picked; if a stored path later leads through a link or junction, it is invalid until you choose it again. A program on a network share or any disk without real file owners (the usual FAT/exFAT USB stick or SD card, NTFS, SMB/NFS/sshfs, shared folders of virtual machines) is refused, because permissions guarantee nothing there – copy it to a local disk. The same holds for a link on the way that is stored on such a disk (Mac, Linux). The Mac and Linux do not check whether a disk is removable: a stick with a file system that keeps owners (APFS, Mac OS Extended with ownership enabled, ext4) is judged like any other disk. ACLs are checked too: if they let somebody else change the file or a folder on the way, the program is not accepted. The tools `pdftotext`, `pdftoppm` and `git` have no row in the window; set them only with `rscc tools path`. On the Mac choose the program inside an `.app` (for example `LibreOffice.app/Contents/MacOS/soffice`), not the `.app` itself. If a chosen path stops being valid (the disk is unplugged, the file is gone) the app falls back to the normal search and the row says so. The version checks apply to such a tool as usual; the **Update** button is not offered for it – update it yourself. For MKVToolNix choose `mkvmerge` (`mkvextract` is taken from the same folder) and for ffmpeg choose `ffmpeg` (`ffprobe` likewise).

## Rename several items at once

1. Select the items and choose **Tools → Batch Rename…** (`⇧⌘R`).
2. The easiest way is to pick a ready-made recipe from the **Examples** menu – each one
   shows what becomes what (numbering, text before or after the name, replacing part of
   the name, underscores to spaces, only the number from the name, padding a single-digit
   number with a zero). Choosing one fills in the fields and the table shows the result on
   your files right away; then just overwrite the sample text. The last item, **Your Own
   Examples…**, opens `~/Library/Application Support/RsyncCommander/rename-presets.json`,
   where you can add recipes of your own (`title`, `example`, `mask`, `find`, `replace`,
   `regex`, `digits`, `letterCase`; only `title` is required). They appear in the menu the
   next time the window opens.
3. You can also set the rules by hand; the table always shows the original and the new name:
   - **Name mask** – `[N]` is the original name without extension, `[C]` a counter.
     E.g. `Holiday [C]` gives *Holiday 01.jpg, Holiday 02.jpg…*
   - **Find / Replace** – replaces text in the name; an empty *Replace* removes it.
     With *Regular expression* the pattern is a regex and `$1`, `$2` work in the replacement.
   - **Counter from** and **digits** – where counting starts and how many digits to pad to.
   - **Letters** – unchanged, lowercase or uppercase.
4. **Rename**. The file extension is kept. Collisions (the same name twice, a name that
   already exists in the folder) are red and block the rename.

Batch rename cannot be undone.

## Terminal in the open folder

**Tools → Open Terminal in This Folder** (`⌥⌘T`). In a local folder Terminal opens right
there; on a server it logs in over SSH with the same port and key and changes to the open
folder.


## TFTP: firmware to a switch or router

Switches, routers, IP phones and other devices often take firmware or a configuration over TFTP.
**Tools → TFTP – Network Device…** does it without another program:

- **Send a File to the Device**: select the file in the pane, enter the device's address (e.g.
  `192.168.1.1`) and the name it expects, and click **Send**.
- **Get a File from the Device** (e.g. a configuration backup): enter its name; it is saved to the
  pane's folder. If a file of that name is already there, the app asks.

TFTP has no password and no encryption, so use it only on your local network. If the device does
not answer, check the address, that its TFTP server is on (UDP port 69) and the firewall. The app is
a TFTP *client* – when the device fetches the file from the computer by itself, you need a TFTP server.

## Serial console of a switch or router

**Tools → Serial Console…** opens the console of a switch, router or similar device over a USB
console cable, without looking up the port name or the line speed:

- The app finds the cable by itself and names it after its chip (FTDI, Prolific, CH340, CP210x,
  Cisco USB Console …). Bluetooth ports are left out. A cable plugged in while the window is open
  appears on its own.
- **Speed: Detect automatically** sends Enter at 9600, 115200, 38400, 19200 and 57600 bps and
  takes the speed at which the device answers with readable text (`Switch>`, `login:` …). Most
  switches use 9600, MikroTik and many routers 115200. You can also pick the speed yourself.
- **Open Console** opens it in your terminal (Settings → AI → Basics → Terminal): on the Mac with `screen`,
  on Linux with `tio`, `picocom`, `screen` or `minicom` – whichever is installed; if none is, the app
  offers to install `tio`. On Windows it opens PuTTY and offers to install it with winget.
- **Save a session log to the pane's folder** keeps everything the console showed (e.g. the output
  of `show running-config`).

How to quit and send a Break (password recovery) is shown in the window and in the terminal:
in `screen` Ctrl-A then K, Break Ctrl-A then B. On Linux, if you have no access to the port, the
app tells you which group to join (usually `dialout`).

## Present on a TV or projector without a cable

Works with TVs and projectors that understand DLNA/UPnP and with Chromecast (also TVs and soundbars with Chromecast built in). Typical uses: holiday photos on the living-room TV, a lecture recording, slides in a meeting room.

1. Connect the computer to the **same network** as the TV or projector (the same Wi-Fi or the same cable network).
2. Select the files (or a folder; a PDF or presentation also works). PPTX/ODP need LibreOffice; on the Mac save a Keynote file as PDF first.
3. **Panel → Send to a TV or projector…** (macOS) or **Tools → Send to a TV or projector…** / right-click (Linux, Windows). In `rscc ui` press F9 → *Send to TV…*, in the terminal `rscc cast FILE...`.
4. Pick the device from the list (found automatically in a few seconds) and press **Send**.
5. Control the playback in the window: pause/play, ±10 s, ±1 min, jump to a time, previous/next, volume, mute, Stop. Keys: Space, ←/→, ↓/↑, +/-, m, n/p, Esc.
6. Press **Stop** when you are done. Until then the computer serves the files and stays awake; after Stop nothing listens any more.

The operating system may ask to allow incoming connections (Mac: for Python; Windows: for the app). Allow it, otherwise the TV cannot fetch the file. On the Mac, casting needs Python 3 (`brew install python` or `xcode-select --install`).

### What "Convert for TV" does for a Chromecast

A Chromecast plays far less than a DLNA TV, so the app converts what it cannot play. The converted picture is always **H.264 High, 8-bit, at most 1920×1080** (smaller videos are not enlarged, 4K videos are scaled down; above 60 frames per second the rate is capped, for 4K sources at 30) with **stereo AAC** sound; it needs ffmpeg. A 4K HDR video (HDR10, Dolby Vision, HLG) is turned into an ordinary SDR picture (BT.709). Chromecast models known to play 4K (Ultra, Google TV) may get an H.264/HEVC file in MP4 untouched, but converted files are always the safe 1080p, and an unknown model is treated as a plain Chromecast. The app measures the speed first; if the conversion would be slower than playing, it picks a faster setting (or the hardware encoder on a Mac) and says so in the status line. If ffmpeg lacks the `zscale` filter, the colours of HDR videos may be a little less accurate (the status line tells you). The first audio track is sent; subtitles are not burned in.

If the device refuses a file, the window shows "The device rejected the file", what was tried and what to do. A text log of every send (device, file name, the decision with the ffmpeg arguments, status changes, errors; never addresses with tokens) is saved, one file per send, the last 20 are kept:

- Mac: `~/Library/Logs/RsyncCommander/cast/`
- Linux: `~/.local/state/rsynccommander/logs/cast/`
- Windows: `%LOCALAPPDATA%\Rsync Commander\Logs\cast\`

### Projector without a network

- **(a) The projector's own Wi-Fi or Wi-Fi Direct hotspot:** connect the computer to it. The computer may lose its internet connection unless it is also on a cable.
- **(b) A phone hotspot:** switch it on and join the computer and the projector to it.
- **(c) A network cable straight from the computer to the projector:** both choose 169.254.x.x addresses by themselves and DLNA works.

### The projector only does Miracast

Use **Mirror the screen…** (Windows: the Cast pane, Win+K; Mac: AirPlay in Control Center; Linux: GNOME Network Displays). Then the file opens full screen in its default app.

### The TV does not start playing

- The computer and the TV must be on the **same network** (not a guest Wi-Fi, not a separate router behind another).
- The **firewall** may block incoming connections: allow it when the system asks, or in its settings.
- A **VPN** on the computer often hides the local network: switch it off for the time.
- Tick **Convert for TV**: ffmpeg then converts the file into a form every device plays (it needs ffmpeg installed).

## Transfer queue

When nothing is running, a transfer starts right away. When another transfer is already running
(F5, F6, drag and drop, paste, a saved job), the app asks: **Queue** or **Start Now** alongside it.

- **Queue:** the transfer waits until everything that was running when you added it, and the
  transfers ahead of it in the queue, have finished. Queued transfers run one at a time – for example
  several large copies to the same server that would otherwise share the line.
- **Start Now:** it runs alongside the others.
- A transfer that would write to the same place as a running one does not run alongside it, even with **Start Now**:
  it waits in the queue so the two cannot overwrite each other’s files. Different items going into one folder still run together.
- Tick **Don’t ask next time** and the app remembers the answer. Change it in **Settings → Files & Transfers → Transfers → When
  another transfer is already running** (Ask / Add to the queue / Start now alongside it).
- In the Transfers window, *More options* (⋯) lets you **start** a waiting transfer **right away** or
  **move it up / down in the queue**. Waiting transfers are subtly amber.
- **Leave Out of the Transfer:** when several files go in one transfer (e.g. 8 episodes of a series), ⋯
  removes one of them – a waiting transfer just drops it, a running one stops and continues right away
  without it (files already transferred are skipped, the partly copied one is finished). Finished files
  have a ✓ in the list.
- Synchronizing after a folder comparison (both directions) asks only once; both parts go the same
  way. Scheduled transfers never ask (nobody may be at the computer): they queue only when Settings
  say *Add to the queue*, otherwise they start right away.

With several transfers running, the line under the panes stays on one transfer and shows how many
are running; choose which one it shows (including its rsync output) in the list next to the output
triangle.

## Instead of Finder (macOS)

**Settings → General → Open “Show in Finder” in Rsync Commander**: when you choose *Show in Finder* in
another app (for example for a downloaded file in a browser), its folder opens in a pane of
Rsync Commander with the file selected. A folder dropped on the app's icon in the Dock opens
right in a pane. Inside Finder itself folders still open in Finder, and `open folder` in
Terminal also sends them to Finder – macOS does not allow another app for folders; in
Terminal use `open -a "Rsync Commander" folder`. Turning it off brings Finder back.

## Light and dark appearance

**Settings → Appearance**: *System Default*, *Light* or *Dark*.

## Themes: Norton / Volkov Commander and custom colors

**Settings → Appearance → Window theme** recolors the window with the panes:

- **Standard macOS Look** – the default.
- **Norton / Volkov Commander** – the look of the DOS-era file managers: blue panels with a
  double frame, yellow column headers, vertical lines between columns, a teal cursor,
  `▶SUB-DIR◀` next to folders, the active pane's path in the cursor color and the buttons
  below the panes drawn like the function-key bar. (Up to version 2.3 these were two themes.)
- **Green Terminal**, **Amber Terminal**, **Paper** – more ready-made themes.
- **Custom Colors** – unlocks six colors (background, files, folders, cursor, text in the
  cursor, size and date) and the monospaced font option. It starts from the theme that was
  selected before, so you only adjust what you do not like.

The change applies immediately. A theme changes the pane colors, the column headers, the
window background and the title bar; buttons and fields stay native (except in the Norton /
Volkov Commander theme) and only switch to their light or dark variant
to match the background. Helper windows (compare, search, rename) keep the standard look.

## Exclude some files

Expand **More options** below the panes:

- **Exclude .DS_Store** – on by default; Finder's files are not transferred.
- **Exclude** – comma-separated patterns, e.g. `*.tmp, node_modules, .git`.
- **Custom arguments** – anything else rsync supports, e.g. `--max-size=2G`.

Below the options is a preview of the command that runs when copying.

## Menu bar icon or Dock

App menu → **Settings…** (`⌘,`) → General → **Show icon in the menu bar**.

- **On** (default): while the window is open the app is in the Dock. When you close the
  window it retreats to the menu bar, which also shows transfer progress.
- **Off**: the app stays in the Dock like a regular application, even with the window
  closed. Click the Dock icon to reopen the window. Progress is shown as a badge on the icon
  and in the **Transfers** window, which opens by itself when a transfer starts.

Either way, transfers keep running after you close the window.

On first launch the app asks once whether it should keep running in the background after the window
closes. The menu bar icon is often hidden behind the notch on Macs, so the window could not be
reopened from it (the Dock always works). On Windows the tray icon is often under the ^ arrow, and on
GNOME it may be missing. You can change the answer in Settings. On the Mac there is also
**Quit the app when the window is closed (no background running)** in General: closing the window
then quits the app and stops running transfers.

## Change the language

App menu → **Settings…** → *Jazyk / Language*, or menu bar icon → **Jazyk / Language** →
*System Default*, *Slovenčina*, *English*, *Français*, *Español*, *Čeština* or *Polski*. The windows
rebuild immediately. The items in Finder's context menu follow the system language. On Linux and
Windows the choice is in **Settings → General**; the Windows installer speaks the same languages.
French, Spanish, Czech and Polish were translated by AI – if you find clumsy wording, please tell us
through Issues. This guide is in Slovak and English.

## Check for updates

Once a day at launch the app asks GitHub whether a newer release exists. If so, a small
window offers **Open Release Page**, **Later** or **Skip This Version**; the app never
downloads or installs anything by itself. To check right away use **Check for Updates…** in
the app menu or the menu bar icon's menu. The daily check can be turned off in
**Settings → General → Check once a day whether a new version is out**.

Besides the release number, the same daily check also downloads the small signed update manifest (`rsync-commander-update.json` and its `.sig`, a few kilobytes) from the same GitHub release. It is a list, not a program: the app verifies its signature and takes the lowest safe versions of the helper tools from it (see [Helper tools](#helper-tools)). Nothing else is downloaded.

On Windows and on Linux installed from the apt repository the window also has **Update Now**.
Windows downloads the signed installer and verifies it; Linux installs the new version through apt
(the system asks for the administrator password, only Rsync Commander is updated). Then the app
restarts.

## Getting started tips and What's new

At the very first start the app shows a short tour (8 cards: space bar, right mouse button, F-keys, Tools and AI menus, Transfers, servers, favourites). Use **Skip** or close the window any time. After an update to a new version (3.5 → 3.6, not for patch releases) it shows **What's new** once. Both can be opened again from the Help menu: **Getting Started Tips…** and **What's New…**. They are not shown when the app is opened with files. The texts for all six languages live in one shared file, `linux/tips.json`; to add a note for a release, add an entry under `whatsNew` → version with `title` and `text` in sk, en, fr, es, cs and pl (`linux/tips_selftest.py` checks it).

## Terminal and scripts (rscc)

**`rscc`** is Rsync Commander in the terminal: the same engine as the window, so copies, moves, mirroring and
checksum verification behave identically, and favorites, server ports, keys and passwords are taken from the
app. Use it on a server without a desktop, in a script, or in a scheduled backup. The long name
`rsync-commander-cli` works too.

**Installing it**
- **Linux:** the package `rsync-commander-cli` (no Qt, meant for servers), or from the tar.gz
  `./install.sh --cli` on a machine without a desktop. With the app installed, `rscc` is already there.
- **macOS:** in the app **Help → Terminal version…** links `rscc` into your PATH. It needs Python 3, which
  macOS does not ship: `brew install python`, or `xcode-select --install` (Command Line Tools).
- **Windows:** the installer puts `rscc` on PATH (open a new terminal window after installing – windows that were
  already open do not see it); it works in PowerShell and in Windows Terminal.

**Two panes like mc:** `rscc ui` (or `rscc ui ~/Documents +backup`). Tab switches the pane, Insert or Shift+↑/↓ selects, F5 copies and F6
moves to the other pane (verified with checksums), F7 new folder, F8 delete (also offers Overwrite and Delete…), F9 menu (mirror, verify, compare,
theme), F10 quits, F1 lists all keys. Typing jumps to a name, Ctrl+F3–F6 sort, Ctrl+F filters, Ctrl+Space
shows folder sizes, Alt+Enter information about the item; F5/F6 offer a dry run, speed limit and exclusions; when a transfer is already running it asks whether to queue the new one or start it now (Ctrl+T lists transfers: N start now, − / + move in the queue); F9 also has TFTP (send the selected file to a switch or router, or download into the pane's folder) and the serial console (the panes step aside while tio, picocom, minicom or screen runs in the same terminal; PuTTY on Windows); Alt+F7 (or F9 → Find Files) finds files by name masks and optionally by text inside, also on a server, and shows the results as a list in the pane – F3, F5, F6, F8 and Shift+F6 work on them as in a folder, Backspace goes back; in Find duplicates P puts all copies into the pane; Esc and a digit stand in for the F keys (Esc 5 = F5). Plain `rscc`
prints the overview of commands (the first time it asks once whether to open the panes instead); after `rscc ui --default` (or F9 → Open the panes with plain rscc) it opens
the panes instead – only in a terminal, scripts and cron are not affected. `rscc ui --no-default` switches back.

**Everyday commands** (`rscc --help`, `rscc copy --help`, `man rscc`):

```sh
rscc copy ~/Photos +backup                   # copy and verify with checksums
rscc copy --dry-run ~/Documents me@nas:/srv  # only show what would happen
rscc move ~/Downloads/invoices +backup       # the source is deleted after verification
rscc mirror --dry-run ~/Documents +backup    # then without --dry-run (asks first)
rscc verify ~/Photos +backup                 # only compare checksums
rscc compare ~/Documents /Volumes/Backup/Documents
rscc ls -a me@nas:/srv
rscc sum report.pdf                          # SHA-256; --check SHA256SUMS verifies
rscc rm ~/Downloads/invoice.pdf              # to the Trash; --permanent deletes, --overwrite overwrites and deletes
rscc copy srvA:/data srvB:/backup            # from one server to another (directly, or --via-host)
```

- From one server to another: `rscc copy srvA:/x srvB:/y` (also move, mirror, verify). rscc first checks whether
  A can log in to B; if not, in a terminal it offers to set up access or to transfer via this computer, in a script
  it exits with status 4 and a hint. `--via-host` transfers via this computer right away. Access is managed with
  `rscc pair check|setup|forget srvA srvB` (setup and forget ask first, `--yes` skips the question).
  See [Transfer from one server to another](#transfer-from-one-server-to-another).
- `rscc rm PATH… [--permanent | --overwrite] [-y]` deletes local items. By default they go to the Trash
  (macOS through the app's engine, Linux through `gio trash`, Windows to the Recycle Bin); `--permanent`
  deletes for good; `--overwrite` overwrites and deletes (it shows advice for that disk and asks for the sum
  unless you pass `-y`). Without a terminal it refuses unless you pass `--yes` (exit code 3). It refuses server
  paths and the disk root. Ctrl+C cancels overwriting (exit code 130). See [Overwrite and Delete](#overwrite-and-delete).
- `rscc wipe-device [DEVICE] [--fs exfat|fat32] [--name NAME] [--method format|overwrite] [-y]` erases a whole USB stick,
  card or external USB disk (menu **Tools → Erase USB Stick, Card or External Disk…** in the app). `--method format` is quick: only a new empty file system is created, and the old data can
  still be recovered with recovery tools. `--method overwrite` (the default, slow) first overwrites everything with
  zeros, which makes recovery as hard as possible; on flash memory a complete erase cannot be guaranteed. In the app the
  same choice is in the dialog (**Method**, preset to overwrite). Either way one partition is created. Without an argument it lists the devices that can
  be erased: USB sticks, memory cards (SD) and external USB disks (hard disks and SSDs too), never an internal disk, the
  system disk or a partition. On Linux, macOS and Windows a device is offered only up to 2 TiB (the MBR partition table cannot
  address more).
  Before writing it checks the serial number, size, model and partitions again. It asks for the sum and prints
  the whole device line first (path, serial number, size, model, partitions); without a terminal it refuses
  unless you pass `--yes` (exit code 3). With `--yes` you must also say WHAT is erased: `--serial SERIAL`, or
  `--expect-size BYTES` together with `--expect-model MODEL` (`rscc wipe-device` prints the values), otherwise
  it refuses (exit code 3). Live media, disks that hold the system, your home folder, swap or this app, and loop devices are never offered. Ctrl+C cancels
  (exit code 130); once writing has started the device is unusable until formatted again, before that nothing is erased. Linux: needs UDisks2; Windows: administrator
  prompt (UAC), cancelling also works afterwards (the running erase is stopped, the device is then partly erased); macOS: use the app window.
- `rscc label-device [VOLUME NAME]` (or `VOLUME --name NAME`) renames the volume of a USB stick, memory card or external USB disk (menu **Tools → Rename USB Stick, Card or External Disk…** in the app). Only the name changes: no formatting, no partition changes, the files stay untouched. Without an argument it lists the volumes that can be renamed (the same devices as for erasing: USB, SD, external disks; never internal or system disks); volumes that are read-only, locked, of a file system that cannot be renamed here (NTFS on macOS, for example) or not mounted on macOS are listed with the reason. `VOLUME` is the id (`sdb1`, `E:`, `disk4s1`), the path (`/dev/sdb1`), the drive letter or the volume name if it is unambiguous. Name rules: FAT upper-cases it and allows at most 11 characters without accents; exFAT 11 characters (11 bytes on macOS); NTFS 32; ext2/3/4 16 bytes; btrfs 255 bytes; XFS 12 bytes without spaces; APFS and macOS Extended up to 255 bytes without `/`, `:` and a leading dot; a name never starts with `-`. Before renaming it checks again that the device and volume are the same as in the list. Linux: through UDisks2 (no sudo); FAT, exFAT, NTFS and XFS volumes cannot be renamed while mounted, so the volume is unmounted for a moment and mounted again (the mount point follows the new name, e.g. `/media/you/OLD` becomes `/media/you/NEW`, and the panes inside it follow); if something is using the volume, the rename is refused and nothing changes; ext2/3/4 and btrfs are renamed while mounted. If a tool is missing it names the package (`dosfstools`, `exfatprogs`, `ntfs-3g`). Windows: the drive letter stays; if Windows asks for administrator rights, run the program as administrator. If macOS asks for administrator rights for the volume, rename it in Disk Utility.
- `rscc pdf info|split|pages|rotate|compress|lock|unlock FILE...` does the [PDF tools](#pdf-tools) from the terminal (also F9 → *PDF…* in `rscc ui`). The result is always a new file next to the original, one path per line; several files are processed one after another and the exit code is 1 if any failed. `info` shows pages, whether it is locked and the size; `split` makes the folder `name – pages` (above 200 pages or when disk space is tight it asks, in a script add `--yes`); `pages --pages 1-3,7`; `rotate --angle 90|180|270 [--pages 2,4-6]`; `compress [--quality small|medium|print]` (needs Ghostscript; when the result would not be smaller nothing is created and the exit code is 1); `lock` and `unlock`. **Passwords are never accepted as an argument** (`--password`, `-p` are refused with exit code 3, because every user could see them in `ps`): `lock` asks twice at the prompt without echo, `unlock` once, or give it on the first line of standard input with `--password-stdin` (`rscc pdf lock --password-stdin report.pdf < pass.txt`). `--json` prints one JSON object with the result of every file.
- `rscc mkv info|keep|subs FILE...` edits audio tracks and subtitles of MKV, MKA, MKS and WebM files (needs MKVToolNix; also F9 → *Audio tracks and subtitles…* in `rscc ui`). `info` lists the tracks (number, type, language, codec, name, default, forced; `--json` gives the whole list). `keep --audio sk,en --subs cs,en` writes a **new** file `video (upravené).mkv` next to the video with only the audio and subtitle tracks in those languages (`all` and `none` also work; video always stays; 2-letter and 3-letter codes are accepted); `keep --tracks 0,1,4` picks exact track numbers and `--default 1,4` the default tracks. A language that is not in the file is an error, so all tracks are never dropped silently. `subs [--lang cs,en | --tracks 3,4]` saves the subtitles next to the video (`video.cs.srt`). The original is never overwritten, Ctrl+C stops mkvmerge and deletes the unfinished file.
- Paths: a local one, `server:/path` or `user@server:/path`, and **`+name`** for a favorite from the app
  (`rscc fav` lists them; `+name/subfolder` works too). Add and remove:
  `rscc fav add server:/srv/backups --name backups`, `rscc fav remove backups`, in the panes F9 → Add to favorites
  and Delete in the F2 list. It is the same list as in the app window; on a server without the window it is stored
  where the window finds it if it is installed later. Passwords are never stored in favorites.
- Copying goes **into** the destination: `rscc copy ~/Photos +backup` creates `backup/Photos`. A slash at the
  end of the source (`Photos/`) or `--contents` transfers just the contents of the folder.
- Useful options: `-n` dry run, `--bw 10` speed limit in MB/s, `--exclude '*.tmp'`, `-u` overwrite only older
  files, `--skip-existing`, `-c` compare by content, `-q` only errors, `--json` progress for scripts.
- **Mirroring** deletes extra files in the destination, so it asks. In a script it needs `--yes`, otherwise
  it refuses.
- A server password comes from the system wallet (Linux: `secret-tool`, Windows: Credential Manager, macOS:
  Keychain); if it is not there, rscc asks on the terminal. **The wallet is used only at a computer with a
  desktop:** over ssh and on a server without a desktop a password is neither read nor saved – it is asked every
  time and forgotten right away. An administrator can forbid saved passwords for the whole computer with the line
  `saved-passwords = off` in `/etc/rsync-commander/policy.conf` (Windows: `C:\ProgramData\Rsync Commander\policy.conf`),
  a single user with `RSCC_SAVED_PASSWORDS=off` or by turning it off in the window's Settings (Security). On a server without the
  window: `sudo rscc policy saved-passwords off` (state: `rscc policy`). This applies to rscc and to the app window. Servers and cron
  should use a key file (ssh key), not a password.

**Exit codes** – the script decides by them: `0` done, `1` error, `2` verification or comparison found
differences, `3` wrong usage, `4` server unreachable or login failed, `130` interrupted.

**Scheduling**

*Linux – cron* (`crontab -e`), every night at 2:30 (cron has a short `PATH`: with the tar.gz install write
`~/.local/bin/rscc` instead of `rscc`):

```
30 2 * * * rscc mirror --yes -q ~/Documents /mnt/backup >>~/rscc.log 2>&1
```

*macOS – launchd.* Save as `~/Library/LaunchAgents/local.backup.plist` (change the paths – launchd
does not expand `~`; `PATH` is there so that `rscc` finds Python 3 from Homebrew), then `launchctl load ~/Library/LaunchAgents/local.backup.plist`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>local.backup</string>
  <key>ProgramArguments</key><array>
    <string>/Users/me/.local/bin/rscc</string><string>mirror</string><string>--yes</string><string>-q</string>
    <string>/Users/me/Documents</string><string>/Volumes/Backup</string>
  </array>
  <key>EnvironmentVariables</key><dict>
    <key>PATH</key><string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin</string>
  </dict>
  <key>StartCalendarInterval</key><dict>
    <key>Hour</key><integer>2</integer><key>Minute</key><integer>30</integer>
  </dict>
</dict></plist>
```

*Windows – Task Scheduler*, every day at 2:30 (in PowerShell or Command Prompt):

```
schtasks /create /tn "Backup documents" /sc daily /st 02:30 /tr "rscc mirror --yes -q C:\Users\me\Documents D:\Backup"
```

**An e-mail when it fails** (Linux and macOS, with a working `mail` command):

```sh
#!/bin/sh
rscc copy -q ~/invoices backup.example.com:/srv/invoices
status=$?
if [ "$status" -ne 0 ]; then
    echo "Backup of invoices failed (code $status)" | mail -s "Backup failed" me@example.com
fi
```

Run the script from cron or launchd instead of the `rscc` line. Exit code `2` means that the checksums
found a difference, code `4` that the server could not be reached.

**Security.** File names, paths and messages that come from a server or from the engine are printed with
control characters escaped as `\xNN`, so a crafted file name cannot drive your terminal.

## Cloud storage (rclone)

Rsync Commander can work with cloud storage through [rclone](https://rclone.org) (MIT licence). rclone is an **optional external tool**: the app does not bundle it, you install it yourself (macOS: `brew install rclone`; Windows: `winget install Rclone.Rclone`; Linux: your package manager or rclone.org), version 1.65 or newer. Services: S3 (any S3-compatible service), OneDrive, Dropbox, Google Drive and Proton Drive (**experimental**: rclone has that backend in beta).

The app keeps **its own rclone configuration**, separate from your own `rclone.conf`. It is encrypted by rclone; the random password sits in the system keychain (Keychain, Secret Service, Credential Manager) and is passed to rclone only in the environment of the child process, never in arguments or logs. You always sign in yourself, in your browser: the app never sees your password. AI applications connected through `rscc mcp` have no access to the cloud.

### In the window (Linux, Windows and macOS)

The storages are on the **Cloud** tab of the **Connect to Server** window: the network button of a pane (or `⌘K` / `Ctrl+K`) and then the **Cloud** tab. It also opens directly with **Panel → Cloud Storage…** (Mac), **File → Cloud Storage…** (Linux, Windows) or **Cloud Storage…** in the folder button menu of a pane. rclone is asked only when the Cloud tab is shown. A storage opens in the pane the window was opened from. The folder button menu also lists your set-up storages (for example *onedrive (OneDrive, rclone)*) next to the cloud folders of the system; a click opens it in that pane. The menu shows the last known list and starts nothing, so storages set up with an older version appear after the Cloud tab has been opened once. In the Mac app a pane in the cloud also has its own right-click menu (Open, Copy to the other pane (F5), New folder, Rename, Delete, Refresh), secret fields are masked and emptied after sending, and quitting the app while a cloud transfer runs asks first and then stops rclone cleanly. If rclone is missing, **Panel → Cloud Storage…** says so on the Cloud tab and the **Helper Tools** window lists rclone with its version and an **Update** button.

The **Cloud** tab lists the storages that are set up (name and service). **Add…** asks for the service (S3, OneDrive, Dropbox, Google Drive, Proton Drive – the last one is marked *experimental*), a **name** for the storage and the details of the service:

- **S3:** provider, server address (endpoint), region, access key and secret key (the secret key is masked and the field is emptied as soon as it is sent).
- **OneDrive, Dropbox:** nothing is needed (optionally your own client_id and client_secret). The app shows *Sign in in the browser…* and opens the sign-in link in your browser; **Stop** cancels it and leaves nothing half-created. Only a link to this computer (`127.0.0.1` / `localhost`) is ever opened. If rclone asks a further question (for example which OneDrive drive to use), it appears as a choice window.
- **Google Drive:** through rclone it may not work (see [below](#google-drive-three-ways)); on macOS and Windows we recommend Google's own app.
- **Proton Drive (experimental):** user name, password and, if you use it, the two-factor code. rclone has this backend in beta; do not keep the only copy of important files there.

The name is yours to choose (letters, digits, `_` and `-`, 2 to 32 characters); the window proposes `onedrive`, `s3-2` and so on and tells you in a sentence when a name is not valid or already taken. **Remove…** asks for confirmation; the files in the cloud stay, only the app's access is removed. **Open in pane** (or a double click) shows the storage in the pane. When a sign-in in the browser finishes or fails, or rclone asks a question, the app comes back to the front; after a success the new storage is selected and `Enter` opens it. If the system does not let the app take the focus, its Dock or taskbar icon asks for attention.

If rclone is missing, too old or not trustworthy, the Cloud tab explains it, shows how to install it and has a button for **Helper Tools**, where rclone is listed with its version and an **Update** button.

**Which rclone is trusted.** The app only runs an rclone that nobody else could have swapped. On macOS and Linux the file, every folder above it (up to `/`) and every link on the way must belong to you or to root, and nobody else may be able to write to the file or to its folder (a shared folder such as `/tmp` is accepted only as a higher level, never as the folder that holds rclone). On Windows the app cannot read file permissions, so it accepts only the places that are protected by default: `%ProgramFiles%`, `%ProgramFiles(x86)%` and your own profile (`%LOCALAPPDATA%`, `%USERPROFILE%`, which is where winget and Scoop put it). An rclone in a folder such as `C:\tools` is not accepted; move it to one of those places.

**Limits.** If the app is killed hard (not closed), on Linux the rclone processes it started end with it; on macOS a running copy ends by itself about a second later, when rclone writes its next progress line to the closed pipe (checked); on Windows it may run to the end. On Windows rclone must be started by the app itself: a Scoop "shim" (a launcher that starts the real rclone) is refused, install rclone with `winget install Rclone.Rclone`. If another process is setting up the storage at the same moment, the app says so and you try again in a moment. An idle control interface (rcd) stays until you log out or restart on macOS and Windows – it is only reachable through a private socket (Windows: a local port, checked against the owning process) and a random one-time login. Names in the cloud that contain `\` are not shown (they would address a different object) and a local file with `\` in its name is not uploaded: rename it. On Windows, cloud names that Windows cannot store (`:`, `<>"|?*`, `CON`, `NUL`, `COM1`…, a trailing dot or space) are refused when downloading.

### Working in the panes

A storage is shown in a pane as `cloud://name/folder`; you can also type that address into the path field. The listing runs in the background and can be abandoned by navigating elsewhere; if a storage cannot be opened the pane returns to where it was and says why. Navigation, refresh, **New folder**, **Rename** and **Delete** work as on a server (delete asks for confirmation, is permanent, and a folder is removed with everything in it). The free space is shown where the service reports it.

**F5** (or dragging) between a cloud pane and a local pane copies in both directions. It appears as a row in **Transfers** with bytes, percentage and speed and a **Stop** button, and ends with a line that says how it was verified: *verified by checksum*, or *only the size was verified*. "Verified" is said only when checksums really were compared and every copied file was compared: on S3-like services (S3, B2, Azure Blob, Swift, WebDAV) the checksum is only metadata written by the uploading program, so the data is **downloaded back and compared** (up to 1 GiB per item; above that only the size is compared, and it says so). An empty folder says there was nothing to verify. A mismatch is an error. After a folder download the app also walks the folder: a link leaving the target, or a name that is unsafe on Windows (including `COM0`/`LPT0`), is reported as an error, even with verification off. If the target already contains an item you are asked: **Overwrite**, **Skip existing** or **Cancel** – nothing is overwritten silently. One cloud transfer runs at a time.

The app refuses these with an explanatory sentence (never silently): move (F6), mirror and verify, cloud-to-cloud and cloud-to-server transfers, scheduled and saved transfers, favourites to cloud paths, and archives, quick actions, preview, editing and translation of cloud files. Copy the files to this computer first. Cloud locations are not restored when the app starts.

### In the terminal

`rscc cloud --help`; the pane address `cloud://name/path` is accepted everywhere, and `name:path` in `rscc cloud`:

    rscc cloud add s3 mybucket --provider Minio --endpoint https://s3.example.org --access-key AKIA…     # the secret key is asked
    rscc cloud add onedrive od                      # the browser opens, sign in, allow the access
    rscc cloud ls od:Documents
    rscc cloud copy ~/Photos/trip.jpg od:Pictures   # up; afterwards the checksums are compared
    rscc cloud copy od:Pictures/trip.jpg ~/Downloads
    rscc cloud mkdir|rename|delete …

After copying, the checksums are compared where the service has them. Where it has none (or only for some files), the app says openly that only the size was verified. Not available yet: move, mirror, cloud-to-cloud copies and scheduled cloud transfers.

### Google Drive: three ways

**Connecting Google Drive through rclone may not work.** The sign-in is decided by Google and rclone; Rsync Commander has no influence on it. On macOS and Windows we recommend Google's official app (the first way); on Linux your own key.

**1. Google's own app (macOS and Windows, recommended).** Install [Google Drive for desktop](https://www.google.com/drive/download/) (the window has the button **Download Google Drive…**) and sign in there. The disk then appears in Rsync Commander by itself among **Cloud storage** in the folder button menu (on Windows it is also a drive of its own, such as `G:`). rclone is not used. There is no such app for Linux.

**2. Your own key (the recommended way through rclone).** *Add…* → Google Drive → **Own key (recommended)**. The window has a button for every page:

1. [Create a project](https://console.cloud.google.com/projectcreate) (any name). Check that it is the selected project on the following pages.
2. [Google Drive API](https://console.cloud.google.com/apis/library/drive.googleapis.com): click **Enable**.
3. [OAuth consent](https://console.cloud.google.com/auth/overview): **Get started**, app name, your e-mail, Audience **External**, **Create**. Then under **Audience** click **Publish app**. While the app is in testing mode you must add yourself as a test user and the sign-in expires after 7 days. If the button is greyed out, Google wants a home page and a privacy policy address under **Branding** first.
4. [Create the client](https://console.cloud.google.com/auth/clients/create): Application type **Desktop app**, **Create**. Copy the Client ID and Client secret right away and paste them into the app.

At sign-in Google warns that the app is not verified: choose **Advanced** and continue (it is your own app). rclone's guide also lists scopes to add under *Data Access*; see [Making your own client_id](https://rclone.org/drive/#making-your-own-client-id) if Google asks for them. In the terminal: `rscc cloud add drive gd --client-id …` (the client secret is then asked for without showing it; without a terminal send it as one line on standard input and add `--secret-stdin`; `--client-secret` still works but the secret shows in the process list).

**3. rclone's shared key.** No preparation: choose **rclone's shared key** (in the terminal: `rscc cloud add drive gd`). Google limits new sign-ins for it, so it may refuse you with a page saying the app has reached its limit of new sign-ins; rclone does not learn about that and keeps waiting. Then press **Stop** (`Ctrl+C` in the terminal) and use your own key; no half-created storage stays behind. The key is also [being retired and will stop working during 2026](https://rclone.org/drive/#making-your-own-client-id); no exact day is given. When it stops, remove the storage and add it again with your own key.

The client secret of a desktop application is not confidential in Google's own terms. The app passes it to rclone through rclone's authenticated control interface, so it does not appear in rclone's command line; only if you type it into an `rscc` command is it visible in that command's line.

## When something doesn't work

**The app won't open (“developer cannot be verified”).** It is not signed with an Apple
certificate. System Settings → Privacy & Security → **Open Anyway**, or in Terminal:
`xattr -dr com.apple.quarantine "/Applications/Rsync Commander.app"`

**There are no Rsync items in Finder.** System Settings → Keyboard → Keyboard Shortcuts →
Services → Files and Folders, and tick them. Or run `killall Finder` in Terminal.

**A pane says “The folder can't be read”.** macOS has not allowed the app access. System
Settings → Privacy & Security → Files and Folders (or Full Disk Access) → allow Rsync Commander.

**The system keeps asking for permissions.** This happens after every rebuild from source –
the app is unsigned, so macOS treats each build as a new app.

**“rsync exited with code 23”.** Some files could not be transferred, usually because of
missing permissions or a full disk. Open the log – the exact reason is in the lines starting
with `rsync:`.

**“The rsync on the server is old…”.** The server runs `openrsync` (another Mac) or an old rsync, and the path on the
server contains a space or a special character. This is a safeguard: such an rsync hands the name to a shell on the
server. Install GNU rsync 3.1 or newer there; on a Mac (`brew install rsync`) also add
`--rsync-path=/opt/homebrew/bin/rsync` to Extra options.

**“This server has Apple's old rsync (openrsync)…”.** With such a server only a plain copy works. Move, mirroring,
older versions, “skip existing” and “newer only” are not started. Install GNU rsync there as above.

**Connecting to a server fails.** Try `ssh user@server` in Terminal – if that fails too, the
problem is the address, port or login details. If ssh works but the pane reports an `rsync`
error, rsync is probably not installed on the server.

**The password window doesn't appear or is hidden.** Look behind other windows – the dialog
belongs to the system, not the app. Key login is more convenient: `ssh-copy-id user@server`.

**Where are the logs?** Icon → **Open Logs Folder**, or `~/Library/Logs/RsyncCommander/`.

Didn't find an answer? Ask in [Discussions](https://github.com/Lacike007/rsync-commander/discussions) or write to <rsynccommander.relapse181@passmail.net>
or open an [issue](https://github.com/Lacike007/rsync-commander/issues/new/choose).
