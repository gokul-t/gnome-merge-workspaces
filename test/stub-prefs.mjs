import Gio from 'gi://Gio';

// Minimal stand-in for the shell's ExtensionPreferences base class. Only
// getSettings() and dir matter for this extension, and both are copied from
// sharedInternals.js so the schema lookup is identical.
export class ExtensionPreferences {
    constructor(metadata) {
        this.metadata = metadata;
    }

    get uuid() {
        return this.metadata.uuid;
    }

    get dir() {
        return this.metadata.dir;
    }

    getSettings(schema) {
        schema ||= this.metadata['settings-schema'];

        const schemaDir = this.dir.get_child('schemas');
        const defaultSource = Gio.SettingsSchemaSource.get_default();
        const schemaSource = schemaDir.query_exists(null)
            ? Gio.SettingsSchemaSource.new_from_directory(
                schemaDir.get_path(), defaultSource, false)
            : defaultSource;

        const schemaObj = schemaSource.lookup(schema, true);
        if (!schemaObj)
            throw new Error(`Schema ${schema} not found for ${this.uuid}`);

        return new Gio.Settings({settings_schema: schemaObj});
    }
}
