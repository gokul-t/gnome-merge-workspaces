import Gio from 'gi://Gio';
import Gtk from 'gi://Gtk';
import System from 'system';

// A minimal Wayland client, so the extension has a real Meta.Window to look at.
const app = new Gtk.Application({
    application_id: 'org.gokult.MergeWorkspacesProbe',
    flags: Gio.ApplicationFlags.NON_UNIQUE,
});

app.connect('activate', () => {
    new Gtk.ApplicationWindow({
        application: app,
        title: 'merge probe',
        default_width: 420,
        default_height: 300,
    }).present();
});

app.run([System.programInvocationName]);
