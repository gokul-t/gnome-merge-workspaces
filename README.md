# GNOME Merge Workspaces

Collapse every workspace into the one you are on, work with the two apps you
actually need side by side, then put everything back exactly where it was — all
with one reversible shortcut.

GNOME has no such toggle and no API a shell script could drive on Wayland, so
this is a small GNOME Shell extension (a few hundred lines of GJS, no
dependencies).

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
can never be left piled up. Toggling when only one workspace has windows is a
no-op, and says so in a notification instead of pretending to merge.

The extension owns the shortcut itself — it is a setting of the extension, not
a GNOME custom shortcut — so it can be rebound from the Extensions app without
touching your keymap, or left unbound for a remapper to drive.

## Requirements

GNOME Shell 49 or newer. Developed and tested on GNOME Shell 51.2 (mutter 51)
on Wayland.

49 is the floor because that is where mutter added
`Meta.Window.get_maximize_flags()`, the only maximize API left; earlier shells
would need `get_maximized()`, which mutter removed in 51 and which
extensions.gnome.org rejects in any bundle that claims 49 or newer.

## Install

```sh
ghq get https://github.com/gokul-t/gnome-merge-workspaces
cd "$(ghq root)/github.com/gokul-t/gnome-merge-workspaces"
./install.sh
```

`install.sh` compiles the settings schema, symlinks `extension/` into
`~/.local/share/gnome-shell/extensions/merge-workspaces@gokult`, links the
`merge-workspaces` helper into `~/.local/bin`, enables the extension and leaves
the shortcut as it is: unbound on a fresh install, or whatever you picked in the
Extensions app. Pass `--binding` to set one.

The extension is also published on
[extensions.gnome.org](https://extensions.gnome.org/extension/12351/merge-workspaces/),
which installs just the extension and nothing else — no helper and no shortcut.
Pick the key in the Extensions app after installing from there.

**Log out and back in once.** A Wayland session cannot reload GNOME Shell in
place, so a brand new extension directory is only picked up by a fresh shell.
The extension is already marked enabled, so the shortcut works after the next
login.

### Choose the shortcut in the GUI

Open **Extensions** → **Merge Workspaces** → **gear icon**, click **Toggle
merge**, then press the key combination you want.

`Esc` cancels, `Backspace` removes the shortcut, and a bare key (no
`Ctrl`/`Alt`/`Super`/`Shift`) is refused so it cannot swallow a letter globally.
The change applies immediately: GNOME re-registers the keybinding when the
setting changes, so no logout is needed to rebind.

The shortcut ships unbound: there is no default key, so the extension cannot
collide with a shortcut or a remapper mapping you already have. Set it in the
GUI, or from the command line; re-running `install.sh` with `--binding` updates
the binding, and re-running it without leaves whatever you chose in the GUI
alone:

```sh
./install.sh --binding '<Super>w'
./install.sh --binding '<Super><Shift>j'
./install.sh --binding '<Control><Alt>m'
```

GNOME accepts the usual accelerator syntax: `<Super>`, `<Shift>`, `<Control>`,
`<Alt>`, plus a key name such as `w`, `j`, `F5`, `space`, `comma`, `Page_Down`.

Or leave it unbound and bind it wherever you like:

```sh
./install.sh --no-binding     # removes the shortcut for this extension
```

`--no-cli` skips the `~/.local/bin` helper if you do not want it. Run
`./install.sh --help` for the full list.

### Bind it from xremap

The `merge-workspaces` helper exists so a remapper can call it as a single
command — no quoting of a long `gdbus` line:

```yaml
keymap:
  - name: Workspace merge
    remap:
      Super-M: { exec: merge-workspaces }
```

Leave out `application:` to make it global; adding it would only fire while that
application has focus. xremap older than 0.10 spells it
`launch: ["merge-workspaces"]`.

Install with `--no-binding` if you bind it here, so the key is not registered
both in xremap and as an extension shortcut.

If `~/.local/bin` is not in the `PATH` that xremap sees, use the absolute path
`~/.local/bin/merge-workspaces`.

## Update

```sh
git pull
./install.sh          # re-links, recompiles the schema, keeps your binding
```

Then log out and back in: a running shell keeps the code it loaded, and
`gnome-extensions disable/enable` does not re-import changed files. Only
settings — including the shortcut — take effect without a login.

## Use

| Situation | What to do |
|---|---|
| Editor on workspace 1, terminal on workspace 3, need both | press the shortcut, then drag the terminal next to the editor (or use your tiling shortcut) |
| Done pairing | press the shortcut again — everything returns |
| One window only | `Super+Shift+Page_Up` / `Page_Down` moves just that window; no merge needed |

## Command line and D-Bus

```sh
merge-workspaces            # toggle merge / restore
merge-workspaces merge      # merge only
merge-workspaces restore    # restore only
merge-workspaces state      # JSON inventory: workspaces, windows, snapshot
```

The helper is a thin wrapper around the extension's one D-Bus object, which you
can also call directly:

```sh
gdbus call --session --dest org.gnome.Shell \
  --object-path /org/gnome/Shell/Extensions/MergeWorkspaces \
  --method org.gnome.Shell.Extensions.MergeWorkspaces.Toggle
```

Methods: `Toggle`, `Merge`, `Restore`, `GetState`.

## Caveats

- Workspaces are rebuilt left to right, so an empty workspace *between* two
  occupied ones is not preserved; the windows after the gap shift one workspace
  left. With dynamic workspaces that layout cannot exist anyway.
- Windows closed while merged are dropped from the snapshot.
- Maximized, fullscreen and tiled windows keep the window manager's geometry;
  only floating windows get their old frame back.
- Nothing is persisted across a logout: the snapshot lives in the shell process.
- The snapshot is per shell process, so do not merge, log out, and expect the
  windows to be put back afterwards.

## Packaging

```sh
make pack      # build/merge-workspaces@gokult.shell-extension.zip
make verify    # fail if any file under extension/ is missing from the zip
```

`make pack` runs `verify` on the result. That check exists because
`gnome-extensions pack` bundles only `extension.js`, `prefs.js`,
`metadata.json` and stylesheets: any other module has to be named with
`--extra-source`, and it says nothing when you forget. A bundle without
`workspaces.js` installs happily and then fails to import. The Makefile derives
the flags from `extension/*.js`, so adding a module is all it takes.

Only `extension/` is packed, so `install.sh`, `bin/`, `test/` and `LICENSE` stay
out of the bundle, as the review guidelines require. The schema ships as XML and
the shell compiles it on install.

The zip is what extensions.gnome.org wants: upload it with
`gnome-extensions upload` (GNOME Shell 49+) or the form on the site. Re-uploading
the same UUID publishes an update to the same listing. The site assigns the
version number itself, which is why `metadata.json` has no `version` key; the
git tags here are just GitHub releases and are unrelated to it.

## Development

The workspace logic is deliberately separated from the shell glue
(`extension/workspaces.js` takes a workspace-manager-shaped object and imports
nothing from GNOME Shell), so it runs with plain Node against a fake shell:

```sh
node test/workspaces.test.mjs
```

The fake models mutter with and without dynamic-workspace pruning, so the
restore path is exercised against both behaviours.

Two more scripts run the real thing against a real `gnome-shell --headless`,
each in its own session bus, runtime dir, config home, data home and dconf
database, as its own process group — they cannot read or write the session you
are logged into:

```sh
./test/smoke.sh    # loads the extension, opens a real window, calls Toggle
./test/prefs.sh    # builds the real prefs widgets, drives the shortcut dialog
```

`smoke.sh` is the one that catches shell API drift: `collect()` runs over live
`Meta.Window` objects, so a renamed method shows up as a failed D-Bus call
(`window.get_maximized is not a function`) instead of as a shortcut that
silently does nothing.

Layout:

```
extension/extension.js   shell glue: keybinding, D-Bus, notifications
extension/workspaces.js  collect/merge/restore, no shell imports
extension/prefs.js       Extensions app preferences page
extension/schemas/       toggle-shortcut setting
bin/merge-workspaces     helper for scripts and remappers
test/                    unit tests plus the two headless-shell scripts
Makefile                 packs the extension bundle and runs the test scripts
```

After editing `extension.js`, `workspaces.js` or `prefs.js`, log out and back in
to load the new code.

Log errors with:

```sh
journalctl --user -f -o cat | grep -i merge-workspaces
```

Uninstall with `./uninstall.sh`, which drops both symlinks and the extension's
settings (including the shortcut).

## License

MIT — see [LICENSE](LICENSE).
