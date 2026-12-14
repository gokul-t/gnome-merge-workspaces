// SPDX-License-Identifier: MIT
//
// Merge Workspaces
//
// First press: remember which workspace every normal window lives on, then
// move all of them onto the active workspace.
// Second press: move each window back to its original workspace, in the
// original left-to-right order, and restore its floating geometry.
//
// The shortcut comes from the `toggle-shortcut` setting, which prefs.js edits
// and which can also be written with gsettings. The same actions are exported
// over D-Bus so a key remapper can trigger them without a shortcut.
//
// The state lives in this process only; disabling the extension restores the
// windows instead of leaving them piled up.

import Gio from 'gi://Gio';
import Meta from 'gi://Meta';
import Shell from 'gi://Shell';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';

import {collect, describe, mergeOnto, restoreAll} from './workspaces.js';

const SHORTCUT_KEY = 'toggle-shortcut';

const BUS_PATH = '/org/gnome/Shell/Extensions/MergeWorkspaces';
const BUS_IFACE = 'org.gnome.Shell.Extensions.MergeWorkspaces';

const BUS_XML = `
<node>
  <interface name="${BUS_IFACE}">
    <method name="Toggle"/>
    <method name="Merge"/>
    <method name="Restore"/>
    <method name="GetState">
      <arg type="s" direction="out" name="state"/>
    </method>
  </interface>
</node>`;

export default class MergeWorkspacesExtension extends Extension {
    enable() {
        this._snapshot = null;
        this._exported = null;
        this._bound = false;
        this._settings = this.getSettings();
        this._settingsChanged = this._settings.connect(
            `changed::${SHORTCUT_KEY}`, () => this._bindShortcut());

        this._bindShortcut();
        this._exportDbus();
    }

    disable() {
        // Never leave the session in the merged state when the extension goes
        // away (logout, `gnome-extensions disable`, upgrade, ...).
        if (this._snapshot)
            this._restore();

        if (this._settingsChanged) {
            this._settings.disconnect(this._settingsChanged);
            this._settingsChanged = 0;
        }

        if (this._bound) {
            Main.wm.removeKeybinding(SHORTCUT_KEY);
            this._bound = false;
        }

        this._unexportDbus();
        this._snapshot = null;
        this._settings = null;
    }

    _bindShortcut() {
        // Re-registering on every settings change keeps the shell's copy in
        // sync with what the preferences dialog just wrote.
        if (this._bound) {
            Main.wm.removeKeybinding(SHORTCUT_KEY);
            this._bound = false;
        }

        Main.wm.addKeybinding(SHORTCUT_KEY, this._settings,
            Meta.KeyBindingFlags.NONE,
            Shell.ActionMode.NORMAL | Shell.ActionMode.OVERVIEW,
            () => this._toggle());
        this._bound = true;
    }

    _exportDbus() {
        const node = Gio.DBusNodeInfo.new_for_xml(BUS_XML);
        const implementation = {
            Toggle: () => this._toggle(),
            Merge: () => this._merge(),
            Restore: () => this._restore(),
            GetState: () => JSON.stringify(this._describe()),
        };

        this._exported = Gio.DBusExportedObject.wrapJSObject(
            node.interfaces[0], implementation);
        this._exported.export(Gio.DBus.session, BUS_PATH);
    }

    _unexportDbus() {
        if (!this._exported)
            return;

        this._exported.unexport();
        this._exported = null;
    }

    _toggle() {
        if (this._snapshot)
            this._restore();
        else
            this._merge();
    }

    _merge() {
        if (this._snapshot)
            return;

        const workspaceManager = global.workspace_manager;
        const snapshot = collect(workspaceManager, w => this._isMovable(w));

        if (snapshot.occupied < 2) {
            Main.notify('Merge Workspaces',
                'Nothing to merge: the windows are already on one workspace.');
            return;
        }

        // Snapshot before moving anything: the ids stay valid while the
        // windows are alive, and dead windows are simply skipped on restore.
        this._snapshot = snapshot;
        mergeOnto(workspaceManager, snapshot, global.get_current_time());

        Main.notify('Merge Workspaces',
            `Merged ${snapshot.entries.length} windows from ` +
            `${snapshot.occupied} workspaces. ` +
            'Press the shortcut again to put them back.');
    }

    _restore() {
        if (!this._snapshot)
            return;

        const snapshot = this._snapshot;
        this._snapshot = null;

        restoreAll(global.workspace_manager, snapshot, global.get_current_time());
    }

    _describe() {
        return {
            merged: this._snapshot !== null,
            originIndex: this._snapshot ? this._snapshot.originIndex : null,
            tracked: this._snapshot ? this._snapshot.entries.length : 0,
            workspaces: describe(global.workspace_manager,
                w => this._isMovable(w)),
        };
    }

    _isMovable(window) {
        // Dialogs ride along with their transient parent, sticky windows are
        // already everywhere, and docks/desktop windows are not ours to move.
        return window.get_window_type() === Meta.WindowType.NORMAL &&
            !window.is_on_all_workspaces() &&
            !window.is_skip_taskbar() &&
            !window.is_override_redirect();
    }
}
