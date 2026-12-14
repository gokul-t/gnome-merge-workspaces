// Drive the real extension/prefs.js widgets on a real GDK/Adw display and check
// that the shortcut capture dialog reads and writes the GSettings key.
//
// Run through test/prefs.sh, which provides the throwaway headless shell.
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Gtk from 'gi://Gtk';
import Adw from 'gi://Adw';
import Gdk from 'gi://Gdk';
import System from 'system';

// gjs has no URL global, so derive the checkout from this module's own path.
const HERE = GLib.filename_from_uri(import.meta.url)[0];
const REPO = GLib.path_get_dirname(GLib.path_get_dirname(HERE));

// prefs.js imports the base class from a shell resource a plain gjs process
// cannot resolve, so rewrite just that import to the stub.
const source = new TextDecoder().decode(
    GLib.file_get_contents(`${REPO}/extension/prefs.js`)[1]);
const patched = source.replace(
    /^import \{ExtensionPreferences\} from 'resource:[^']*';$/m,
    "import {ExtensionPreferences} from './stub-prefs.mjs';");
if (patched === source) {
    printerr('could not rewrite the base-class import in prefs.js');
    System.exit(1);
}

const tmp = GLib.dir_make_tmp('merge-workspaces-prefs-XXXXXX');
const underTest = GLib.build_filenamev([tmp, 'prefs.mjs']);
GLib.file_set_contents(underTest, patched);
GLib.file_set_contents(`${tmp}/stub-prefs.mjs`,
    GLib.file_get_contents(`${REPO}/test/stub-prefs.mjs`)[1]);

const prefs = (await import(`file://${underTest}`)).default;

function pump(ms = 300) {
    const end = GLib.get_monotonic_time() + ms * 1000;
    const ctx = GLib.MainContext.default();
    while (GLib.get_monotonic_time() < end) {
        while (ctx.pending())
            ctx.iteration(false);
        GLib.usleep(2000);
    }
}

function walk(widget, visit) {
    const hit = visit(widget);
    if (hit)
        return hit;
    for (let child = widget.get_first_child?.(); child;
        child = child.get_next_sibling()) {
        const nested = walk(child, visit);
        if (nested)
            return nested;
    }
    return null;
}

function keyController(widget) {
    const model = widget.observe_controllers();
    for (let i = 0; i < model.get_n_items(); i++) {
        const controller = model.get_item(i);
        if (controller instanceof Gtk.EventControllerKey)
            return controller;
    }
    return null;
}

function dialog() {
    const model = Gtk.Window.get_toplevels();
    for (let i = 0; i < model.get_n_items(); i++) {
        const window = model.get_item(i);
        if (window instanceof Gtk.Dialog && window.visible)
            return window;
    }
    return null;
}

const results = [];
function check(name, ok, detail = '') {
    results.push(ok);
    print(`${ok ? 'PASS' : 'FAIL'}  ${name}${detail ? `  (${detail})` : ''}`);
}

Gtk.init();

const metadata = {
    uuid: 'merge-workspaces@gokult',
    'settings-schema': 'org.gnome.shell.extensions.merge-workspaces',
    dir: Gio.File.new_for_path(`${REPO}/extension`),
    path: `${REPO}/extension`,
};
const instance = new prefs(metadata);
const settings = instance.getSettings();
settings.reset('toggle-shortcut');
pump(200);

const window = new Adw.PreferencesWindow();
window.set_default_size(720, 520);
instance.fillPreferencesWindow(window);
window.present();
pump(500);

const page = window.get_visible_page();
check('prefs adds a visible page', page instanceof Adw.PreferencesPage,
    page?.title ?? 'null');

const row = walk(window, w =>
    w instanceof Adw.ActionRow && w.title === 'Toggle merge' ? w : null);
check('the toggle row exists', row !== null);
check('the row is activatable', row?.activatable === true);

const shortcutLabel = () => walk(row, w =>
    w instanceof Gtk.ShortcutLabel ? w : null);
const disabledLabel = () => walk(row, w =>
    w instanceof Gtk.Label && w.label === 'Disabled' ? w : null);

check('the default leaves the shortcut unbound',
    settings.get_strv('toggle-shortcut').length === 0,
    JSON.stringify(settings.get_strv('toggle-shortcut')));
check('the shortcut label starts hidden',
    shortcutLabel()?.visible === false);
check('the "Disabled" label starts visible',
    disabledLabel()?.visible === true);

const COMBINATION = Gtk.accelerator_name(Gdk.KEY_w,
    Gdk.ModifierType.SUPER_MASK | Gdk.ModifierType.SHIFT_MASK);

// --- capture a new combination -------------------------------------------
row.activate();
pump(500);
let capture = dialog();
check('activating the row opens a capture dialog', capture !== null);
check('the dialog is modal and transient',
    capture?.modal === true && capture?.transient_for === window);
check('the dialog listens for keys', keyController(capture) !== null);

keyController(capture).emit('key-pressed', Gdk.KEY_w, 25,
    Gdk.ModifierType.SUPER_MASK | Gdk.ModifierType.SHIFT_MASK);
pump(400);
check('the pressed combination is stored',
    settings.get_strv('toggle-shortcut')[0] === COMBINATION,
    `${settings.get_strv('toggle-shortcut')[0] ?? 'unset'} vs ${COMBINATION}`);
check('the dialog closes', capture.visible === false);
check('the row label follows the setting',
    shortcutLabel()?.accelerator === COMBINATION,
    shortcutLabel()?.accelerator ?? 'null');

// --- a bare key must not become a global grab ----------------------------
row.activate();
pump(400);
capture = dialog();
keyController(capture).emit('key-pressed', Gdk.KEY_w, 25, 0);
pump(300);
check('a bare key is refused',
    settings.get_strv('toggle-shortcut')[0] === COMBINATION,
    settings.get_strv('toggle-shortcut')[0]);
check('...and the dialog stays open', capture.visible === true);

// --- Backspace unbinds ---------------------------------------------------
keyController(capture).emit('key-pressed', Gdk.KEY_BackSpace, 22, 0);
pump(300);
check('Backspace clears the binding',
    settings.get_strv('toggle-shortcut').length === 0,
    JSON.stringify(settings.get_strv('toggle-shortcut')));
check('the "Disabled" label becomes visible',
    disabledLabel()?.visible === true);
check('the shortcut label is hidden', shortcutLabel()?.visible === false);

// --- Escape leaves the binding alone -------------------------------------
settings.set_strv('toggle-shortcut', ['<Super>m']);
pump(200);
row.activate();
pump(400);
capture = dialog();
keyController(capture).emit('key-pressed', Gdk.KEY_Escape, 9, 0);
pump(200);
check('Escape keeps the current binding',
    settings.get_strv('toggle-shortcut')[0] === '<Super>m',
    settings.get_strv('toggle-shortcut')[0]);
check('Escape closes the dialog', capture.visible === false);

settings.reset('toggle-shortcut');

const failed = results.filter(result => !result).length;
print(`\n${results.length - failed}/${results.length} checks passed`);
System.exit(failed === 0 ? 0 : 1);
