// SPDX-License-Identifier: MIT
//
// Preferences page: the toggle shortcut is captured here instead of being a
// GNOME custom shortcut, so it can be changed without a keymap editor.

import Adw from 'gi://Adw';
import Gdk from 'gi://Gdk';
import Gtk from 'gi://Gtk';

import {ExtensionPreferences} from 'resource:///org/gnome/Shell/Extensions/js/extensions/prefs.js';

const SHORTCUT_KEY = 'toggle-shortcut';

// Drop the modifier bits that are noise for an accelerator: the bogus Super
// flag Xorg sets (64), NumLock (16) and CapsLock (2).
function fixModifiers(modifiers) {
    return modifiers & ~64 & ~16 & ~2;
}

export default class MergeWorkspacesPreferences extends ExtensionPreferences {
    fillPreferencesWindow(window) {
        const settings = this.getSettings();

        const page = new Adw.PreferencesPage({
            title: 'General',
            icon_name: 'preferences-system-symbolic',
        });

        const group = new Adw.PreferencesGroup({
            title: 'Shortcut',
            description: 'Merges every workspace onto the current one and ' +
                'restores the windows when pressed again. Leave it unbound ' +
                'if you prefer to trigger it from a key remapper.',
        });

        const row = new Adw.ActionRow({
            title: 'Toggle merge',
            subtitle: 'Click to set a different key',
            activatable: true,
        });

        const shortcutLabel = new Gtk.ShortcutLabel({valign: Gtk.Align.CENTER});
        const disabledLabel = new Gtk.Label({
            label: 'Disabled',
            css_classes: ['dim-label'],
            valign: Gtk.Align.CENTER,
        });
        row.add_suffix(shortcutLabel);
        row.add_suffix(disabledLabel);

        const sync = () => {
            const accelerator = settings.get_strv(SHORTCUT_KEY)[0] ?? null;
            shortcutLabel.accelerator = accelerator;
            shortcutLabel.visible = Boolean(accelerator);
            disabledLabel.visible = !accelerator;
        };
        sync();

        const changed = settings.connect(`changed::${SHORTCUT_KEY}`, sync);
        window.connect('close-request', () => {
            settings.disconnect(changed);
            return false;
        });

        row.connect('activated', () => this._capture(window, settings));

        group.add(row);
        page.add(group);
        window.add(page);
    }

    _capture(window, settings) {
        const dialog = new Gtk.Dialog({
            title: 'Set Shortcut',
            modal: true,
            useHeaderBar: 1,
            transientFor: window,
            widthRequest: 420,
            heightRequest: 200,
        });

        const box = new Gtk.Box({
            orientation: Gtk.Orientation.VERTICAL,
            spacing: 12,
            valign: Gtk.Align.CENTER,
            marginTop: 12,
            marginBottom: 12,
            marginStart: 12,
            marginEnd: 12,
        });
        box.append(new Gtk.Label({
            label: 'Enter a new shortcut for <b>Merge workspaces</b>.',
            useMarkup: true,
        }));
        box.append(new Gtk.Label({
            label: 'Press Esc to cancel, Backspace to disable the shortcut, ' +
                'or a key combination for the new one.',
            cssClasses: ['dim-label'],
            wrap: true,
        }));

        const controller = new Gtk.EventControllerKey({
            propagationPhase: Gtk.PropagationPhase.CAPTURE,
        });

        controller.connect('key-pressed', (_controller, keyval, _keycode, state) => {
            const modifiers = fixModifiers(state);

            if (keyval === Gdk.KEY_Escape && modifiers === 0) {
                dialog.close();
                return Gdk.EVENT_STOP;
            }

            if (keyval === Gdk.KEY_BackSpace && modifiers === 0) {
                settings.set_strv(SHORTCUT_KEY, []);
                dialog.close();
                return Gdk.EVENT_STOP;
            }

            // Modifier-only presses are not a usable shortcut, and a bare key
            // would become a global grab that swallows that letter everywhere.
            if (modifiers === 0 || !Gtk.accelerator_valid(keyval, modifiers))
                return Gdk.EVENT_STOP;

            settings.set_strv(SHORTCUT_KEY, [Gtk.accelerator_name(keyval, modifiers)]);
            dialog.close();
            return Gdk.EVENT_STOP;
        });

        dialog.add_controller(controller);
        dialog.set_child(box);
        dialog.show();
    }
}
