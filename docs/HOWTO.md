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
- [Copy to a server over SSH](#copy-to-a-server-over-ssh)
- [Favorite folders](#favorite-folders)
- [Open a file or preview it](#open-a-file-or-preview-it)
- [New folder, rename, delete](#new-folder-rename-delete)
- [Exclude some files](#exclude-some-files)
- [Change the language](#change-the-language)
- [When something doesn't work](#when-something-doesnt-work)

## First launch

1. Launch `RsyncFinder.app`. An icon with two panes and an arrow appears in the menu bar.
2. Click the icon → **Open Commander Window…**
3. If the app offers to install a newer rsync, we recommend accepting – with the rsync built
   into macOS, progress is only approximate. Details are in the
   [README](../README.md#installing-rsync).
4. The first time you open Documents, Desktop or an external drive, macOS asks for
   permission. Allow it – the window then comes back to the front by itself.

You can also open the window from Finder: select files or folders → right-click →
**Services** → *Rsync: Copy to…* The folder opens in the left pane with the items already
selected.

## Finding your way around the window

- **Two panes** side by side, each showing one folder.
- The **active pane** has a blue frame. It is the **source**. The other pane is the
  **destination**.
- The arrow on the buttons (e.g. *Copy →*) shows the direction of the transfer.
- Switch panes with `Tab` or by clicking into one.
- Enter a folder with `Enter` or a double-click; go up one level with `⌫`.
- `Enter` or a double-click on a file opens it in its default app; `Space` shows a preview.
- Select several items with `⌘` or `⇧`, as in Finder.
- The bottom line of the window shows the state of the latest job.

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
> check which pane has the blue frame and where the arrow points.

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

- **Menu bar:** the icon shows the percentage and speed.
- **Window:** the bottom line shows the phase, percentage, speed and time left.
- **Terminal:** tick **Progress in Terminal** before starting, or during a transfer choose
  icon → the job → **Show Progress in Terminal**. You see every file as it is transferred.

Closing the Terminal window or pressing `Ctrl-C` in it does **not** stop the transfer – it is
only a preview.

Job controls are in the icon's menu → the job:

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

## Copy to a server over SSH

1. Make sure you can log in to the server with a key and no password: `ssh user@server` in
   Terminal must get through without asking for one. (The app cannot type a password.)
2. In the pane that should be the destination, click the path field, type
   `user@server:/path/on/server` and press `Enter`.
3. The pane says it is a remote location – its contents are not listed.
4. Switch to the other pane, select the items and click **Copy →**.

Tips:

- On a slow link, turn on **Compression (-z)** under *More options*.
- A different port: type `-e 'ssh -p 2222'` into **Custom arguments**.
- A remote pane can only be the destination, not the source.

## Favorite folders

**Add:** right-click a folder in a pane → **Add to Favorites**. You can select several
folders at once. If the folder is already there, the menu shows *✓ Already in Favorites*.

**Open:** the folder button to the left of the path → the **Favorites** section.

**Remove:** right-click the folder → **Remove from Favorites**, or the folder button →
**Edit Favorites** → *Remove “name”*.

**Restore the originals** (Home, Desktop, Documents, Downloads): the folder button →
**Edit Favorites** → **Restore Defaults**.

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

## Change the language

Menu bar icon → **Jazyk / Language** → *System Default*, *Slovenčina* or *English*. The
window rebuilds immediately. The items in Finder's context menu follow the system language.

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

**Copying to a server fails immediately.** Try `ssh user@server` in Terminal. If it asks for
a password, set up key login (`ssh-copy-id user@server`).

**Where are the logs?** Icon → **Open Logs Folder**, or `~/Library/Logs/RsyncFinder/`.

Didn't find an answer? Ask in [Discussions](https://github.com/Lacike007/rsync-commander/discussions)
or open an [issue](https://github.com/Lacike007/rsync-commander/issues/new/choose).
