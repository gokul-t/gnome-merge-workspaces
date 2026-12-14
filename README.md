# GNOME Merge Workspaces

Collapse every workspace into the one you are on, work with the two apps you
actually need side by side, then put everything back exactly where it was — all
with one reversible shortcut.

GNOME has no such toggle and no API a shell script could drive on Wayland, so
this is a small GNOME Shell extension (≈200 lines of GJS). It owns no keybinding
of its own; the shortcut is a normal GNOME custom shortcut, so it can be rebound
from **Settings → Keyboard** without touching the code.

```
  before            merged            restored
 ┌──┬──┬──┐        ┌───────┐        ┌──┬──┬──┐
 │A │B │C │  ───▶  │A B C  │  ───▶  │A │B │C │
 └──┴──┴──┘        └───────┘        └──┴──┴──┘
                   press again
```

## Behaviour

- **First press** — every normal window is moved onto the active workspace. The
  extension remembers which workspace each one came from, plus its floating
  geometry.
- **Second press** — each window goes back to its original workspace, in the
  original left-to-right order, the workspace you started on is re-activated,
  and floating windows get their old frame back.

Sticky windows ("visible on all workspaces"), docks, desktop icons and
override-redirect windows are left alone. Dialogs follow their parent window.
Minimized windows stay minimized.

Disabling the extension while merged restores the windows first, so a session
can never be left piled up.

## Install

Requires GNOME Shell 45 or newer. Developed and tested on GNOME Shell 51.2,
Wayland.

```sh
ghq get https://github.com/gokul-t/gnome-merge-workspaces
cd "$(ghq root)/github.com/gokul-t/gnome-merge-workspaces"
./install.sh                      # or: BINDING='<Super>w' ./install.sh
```

`install.sh` symlinks `extension/` into
`~/.local/share/gnome-shell/extensions/merge-workspaces@gokult`, enables it, and
registers the shortcut without touching shortcuts you already have.

**Log out and back in once.** A Wayland session cannot reload GNOME Shell in
place, so a brand new extension directory is only picked up by a fresh shell.
The extension is already marked enabled, so `Super+M` works straight after the
next login.

### Rebind it

**Settings → Keyboard → View and Customize Shortcuts → Custom Shortcuts →
Merge workspaces**. The key is a plain custom shortcut that runs
`gdbus`, so nothing needs rebuilding.

## Use

| Situation | What to do |
|---|---|
| Editor on workspace 1, terminal on workspace 3, need both | press `Super+M`, drag the terminal next to the editor (or `Ctrl+Super+h`/`l`, or your tiling extension) |
| Done pairing | press `Super+M` again — everything returns |
| One window only | `Super+Shift+Page_Up` / `Page_Down` moves just that window; no merge needed |

## D-Bus interface

The extension exports one object on the session bus, which is what the shortcut
calls. Handy for scripts and debugging:

```sh
# toggle merge / restore
gdbus call --session --dest org.gnome.Shell \
  --object-path /org/gnome/Shell/Extensions/MergeWorkspaces \
  --method org.gnome.Shell.Extensions.MergeWorkspaces.Toggle

# explicit variants
gdbus call ... --method org.gnome.Shell.Extensions.MergeWorkspaces.Merge
gdbus call ... --method org.gnome.Shell.Extensions.MergeWorkspaces.Restore

# JSON inventory: workspaces, their windows, and the tracked snapshot
gdbus call ... --method org.gnome.Shell.Extensions.MergeWorkspaces.GetState
```

## Caveats

- Workspaces are rebuilt left to right, so an empty workspace *between* two
  occupied ones is not preserved; the windows after the gap shift one workspace
  left. With dynamic workspaces that layout cannot exist anyway.
- Windows closed while merged are dropped from the snapshot.
- Maximized, fullscreen and tiled windows keep the window manager's geometry;
  only floating windows get their old frame back.
- Nothing is persisted across a logout: the snapshot lives in the shell process.

## Development

The workspace logic is deliberately separated from the shell glue
(`extension/workspaces.js` takes a workspace-manager-shaped object and imports
nothing from GNOME Shell), so it runs with plain Node against a fake shell:

```sh
node test/workspaces.test.mjs
```

The fake models mutter with and without dynamic-workspace pruning, so the
restore path is exercised against both behaviours.

After editing, reload by disabling and enabling the extension if the shell
already knows it:

```sh
gnome-extensions disable merge-workspaces@gokult
gnome-extensions enable merge-workspaces@gokult
```

Log errors with:

```sh
journalctl --user -f -o cat | grep -i merge-workspaces
```

Uninstall with `./uninstall.sh`.

## License

MIT — see [LICENSE](LICENSE).
