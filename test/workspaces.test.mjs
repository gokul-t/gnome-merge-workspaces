import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';

import {
    collect, describe, findWindow, mergeOnto, restoreAll,
} from '../extension/workspaces.js';

let nextId = 1;

class FakeWindow {
    constructor({rect = {x: 10, y: 20, width: 800, height: 600}, maximized = false, fullscreen = false} = {}) {
        this.id = nextId++;
        this.rect = rect;
        this.maximized = maximized;
        this.fullscreen = fullscreen;
        this.workspace = null;
    }

    get_id() { return this.id; }
    get_frame_rect() { return {...this.rect}; }
    // mutter 49 replaced get_maximized() with this flags bitmask.
    get_maximize_flags() { return this.maximized ? 3 : 0; }
    is_fullscreen() { return this.fullscreen; }
    get_workspace() { return this.workspace; }
    get_wm_class() { return 'app'; }
    change_workspace(ws) { this.workspace.manager._move(this, ws); }
    move_resize_frame(interactive, x, y, w, h) {
        this.rect = {x, y, width: w, height: h};
        this.moved = true;
    }
}

// Shells from mutter 49 on expose the flags bitmask. Anything older would need
// get_maximized(), which extensions.gnome.org rejects for a 49+ shell-version,
// so the extension no longer claims those versions at all.
class FakeWorkspace {
    constructor(manager, index) {
        this.manager = manager;
        this.index = index;
        this.windows = [];
    }
    list_windows() { return [...this.windows]; }
    activate() { this.manager.active = this.manager.workspaces.indexOf(this); }
}

class FakeManager {
    // `spare` mimics mutter keeping one empty workspace at the end.
    // `pruneOnMove` mimics mutter dropping empty, non-active workspaces.
    constructor({count, active = 0, spare = false, pruneOnMove = true}) {
        this.spare = spare;
        this.pruneOnMove = pruneOnMove;
        this.workspaces = Array.from({length: count}, (_, i) => new FakeWorkspace(this, i));
        this.active = active;
    }

    get_n_workspaces() { return this.workspaces.length; }
    get_workspace_by_index(i) { return this.workspaces[i]; }
    get_active_workspace_index() { return this.active; }

    append_new_workspace(_force, _timestamp) {
        const ws = new FakeWorkspace(this, this.workspaces.length);
        this.workspaces.push(ws);
        return ws;
    }

    add(workspaceIndex, window) {
        const ws = this.workspaces[workspaceIndex];
        ws.windows.push(window);
        window.workspace = ws;
    }

    _move(window, target) {
        const source = window.workspace;
        source.windows = source.windows.filter(w => w !== window);
        target.windows.push(window);
        window.workspace = target;

        if (this.pruneOnMove)
            this._prune();

        if (this.spare && this.workspaces.every(ws => ws.windows.length > 0))
            this.append_new_workspace(false, 0);
    }

    _prune() {
        for (let i = this.workspaces.length - 1; i >= 0; i--) {
            const ws = this.workspaces[i];
            if (this.workspaces.length > 1 && ws.windows.length === 0 && i !== this.active)
                this.workspaces.splice(i, 1);
        }
    }

    layout() {
        // A trailing empty workspace is normal with dynamic workspaces; it is
        // not part of the layout we care about.
        const layout = this.workspaces.map(ws => ws.windows.map(w => w.id).sort((a, b) => a - b));
        while (layout.length > 1 && layout[layout.length - 1].length === 0)
            layout.pop();
        return layout;
    }
}

const isMovable = w => !w.fullscreen || true;

function build({count, active, spare, pruneOnMove, plan, windowClass = FakeWindow}) {
    const manager = new FakeManager({count, active, spare, pruneOnMove});
    const windows = [];
    plan.forEach((perWorkspace, index) => {
        for (const spec of perWorkspace) {
            const window = new windowClass(spec);
            manager.add(index, window);
            windows.push({window, index, spec});
        }
    });
    return {manager, windows};
}

function check(model) {
    // 1. Straightforward merge from the first workspace.
    {
        const {manager, windows} = build({...model, count: 3, active: 0, plan: [
            [{}, {}], [{}], [{}],
        ]});
        const snapshot = collect(manager, isMovable);
        assert.equal(snapshot.occupied, 3);
        assert.equal(snapshot.entries.length, 4);
        assert.equal(snapshot.originIndex, 0);

        mergeOnto(manager, snapshot, 0);
        assert.ok(manager.get_n_workspaces() >= 1);
        for (const {window} of windows)
            assert.equal(window.get_workspace(), manager.get_workspace_by_index(0));

        restoreAll(manager, snapshot, 0);
        assert.deepEqual(manager.layout(), [[windows[0].window.id, windows[1].window.id],
            [windows[2].window.id], [windows[3].window.id]]);
        for (const {window, spec} of windows) {
            assert.deepEqual(window.rect, spec.rect ?? {x: 10, y: 20, width: 800, height: 600});
        }
        assert.equal(manager.get_active_workspace_index(), 0);
    }

    // 2. Merging from a middle workspace and landing back on it.
    {
        const {manager, windows} = build({...model, count: 3, active: 1, plan: [
            [{}], [{}], [{}],
        ]});
        const snapshot = collect(manager, isMovable);
        assert.equal(snapshot.originIndex, 1);

        mergeOnto(manager, snapshot, 0);
        const merged = manager.get_workspace_by_index(manager.get_active_workspace_index());
        for (const {window} of windows)
            assert.equal(window.get_workspace(), merged);

        restoreAll(manager, snapshot, 0);
        assert.deepEqual(manager.layout(), [
            [windows[0].window.id], [windows[1].window.id], [windows[2].window.id],
        ]);
        assert.equal(manager.get_active_workspace_index(), 1);
    }

    // 3. Maximized windows keep the window manager's geometry.
    {
        const {manager, windows} = build({...model, count: 2, active: 0, plan: [
            [{maximized: true}], [{}],
        ]});
        const snapshot = collect(manager, isMovable);
        mergeOnto(manager, snapshot, 0);
        restoreAll(manager, snapshot, 0);
        assert.equal(windows[0].window.moved, undefined, 'maximized window geometry untouched');
        assert.equal(windows[1].window.moved, true, 'floating window geometry restored');
    }

    // 4. A window closed while merged is skipped, the rest still go home.
    {
        const {manager, windows} = build({...model, count: 3, active: 0, plan: [
            [{}], [{}], [{}],
        ]});
        const snapshot = collect(manager, isMovable);
        mergeOnto(manager, snapshot, 0);

        const closed = windows[2].window;
        closed.workspace.windows = closed.workspace.windows.filter(w => w !== closed);

        restoreAll(manager, snapshot, 0);
        assert.deepEqual(manager.layout(), [
            [windows[0].window.id], [windows[1].window.id],
        ]);
    }

    // 5. Toggle twice in a row is a no-op layout wise.
    {
        const {manager} = build({...model, count: 4, active: 2, plan: [
            [{}], [{}, {}], [{}], [{}],
        ]});
        const before = manager.layout();
        const first = collect(manager, isMovable);
        mergeOnto(manager, first, 0);
        restoreAll(manager, first, 0);
        assert.deepEqual(manager.layout(), before);

        const second = collect(manager, isMovable);
        mergeOnto(manager, second, 0);
        restoreAll(manager, second, 0);
        assert.deepEqual(manager.layout(), before);
        assert.equal(manager.get_active_workspace_index(), 2);
    }

    // 6. describe() reports the merged state.
    {
        const {manager} = build({...model, count: 2, active: 0, plan: [[{}], [{}]]});
        const snapshot = collect(manager, isMovable);
        mergeOnto(manager, snapshot, 0);
        const described = describe(manager, isMovable);
        assert.equal(described[0].windows.length, 2);
        assert.equal(described[0].active, true);
        assert.ok(findWindow(manager, described[0].windows[0].id));
    }
}

for (const model of [
    {spare: false, pruneOnMove: true},
    {spare: true, pruneOnMove: true},
    {spare: true, pruneOnMove: false},
    {spare: false, pruneOnMove: false},
]) {
    check(model);
    console.log('ok', JSON.stringify(model));
}

// extensions.gnome.org checks the source statically: a call to an API the
// declared shell-version no longer has is rejected even from a fallback branch.
// Guard the one that already got the extension rejected. Comments are stripped
// first so the code can still explain why the API is not used.
for (const file of ['extension.js', 'prefs.js', 'workspaces.js']) {
    const source = readFileSync(
        new URL(`../extension/${file}`, import.meta.url), 'utf8');
    const code = source.replace(/\/\/.*$/gm, '')
        .replace(/\/\*[\s\S]*?\*\//g, '');

    assert.ok(!/\bget_maximized\s*\(/.test(code),
        `${file} calls get_maximized(), which mutter removed in 51`);
}
console.log('ok no removed maximize API');

console.log('all workspace scenarios passed');
