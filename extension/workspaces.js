// SPDX-License-Identifier: MIT
//
// Workspace snapshot/merge/restore logic.
//
// Deliberately free of gnome-shell imports: everything here only talks to a
// workspace-manager-shaped object, so it can be exercised outside the shell
// with a fake. The shell glue lives in extension.js.

export function collect(workspaceManager, isMovable) {
    const originIndex = workspaceManager.get_active_workspace_index();
    const entries = [];
    let occupied = 0;

    for (let index = 0; index < workspaceManager.get_n_workspaces(); index++) {
        const workspace = workspaceManager.get_workspace_by_index(index);
        const windows = workspace.list_windows().filter(w => isMovable(w));

        if (windows.length > 0)
            occupied++;

        for (const window of windows) {
            const rect = window.get_frame_rect();
            entries.push({
                id: window.get_id(),
                index,
                x: rect.x,
                y: rect.y,
                width: rect.width,
                height: rect.height,
                maximized: isMaximized(window),
                fullscreen: window.is_fullscreen(),
            });
        }
    }

    return {originIndex, occupied, entries};
}

// mutter replaced get_maximized() with get_maximize_flags() and dropped the old
// one, so older shells only have the former and newer ones only the latter.
function isMaximized(window) {
    if (typeof window.get_maximize_flags === 'function')
        return Number(window.get_maximize_flags()) !== 0;

    return Number(window.get_maximized()) !== 0;
}

export function findWindow(workspaceManager, id) {
    for (let index = 0; index < workspaceManager.get_n_workspaces(); index++) {
        const workspace = workspaceManager.get_workspace_by_index(index);
        for (const window of workspace.list_windows()) {
            if (window.get_id() === id)
                return window;
        }
    }

    return null;
}

export function mergeOnto(workspaceManager, snapshot, timestamp) {
    const target = workspaceManager.get_workspace_by_index(snapshot.originIndex);

    for (const entry of snapshot.entries) {
        const window = findWindow(workspaceManager, entry.id);
        if (!window || window.get_workspace() === target)
            continue;

        window.change_workspace(target);
    }

    target.activate(timestamp);
    return target;
}

export function restoreAll(workspaceManager, snapshot, timestamp) {
    // Group the tracked windows by the workspace they came from.
    const groups = new Map();
    for (const entry of snapshot.entries) {
        const window = findWindow(workspaceManager, entry.id);
        if (!window)
            continue;

        if (!groups.has(entry.index))
            groups.set(entry.index, []);

        groups.get(entry.index).push({window, entry});
    }

    // Rebuild the workspaces left to right. With dynamic workspaces a gap
    // between two occupied workspaces cannot be preserved anyway, so the
    // groups are laid out from position 0 instead of by absolute index.
    const indices = [...groups.keys()].sort((a, b) => a - b);
    indices.forEach((index, position) => {
        const workspace = position < workspaceManager.get_n_workspaces()
            ? workspaceManager.get_workspace_by_index(position)
            : workspaceManager.append_new_workspace(false, timestamp);

        for (const {window, entry} of groups.get(index)) {
            if (window.get_workspace() !== workspace)
                window.change_workspace(workspace);

            if (canRestoreGeometry(window, entry)) {
                window.move_resize_frame(false, entry.x, entry.y,
                    entry.width, entry.height);
            }
        }
    });

    const home = Math.min(snapshot.originIndex,
        workspaceManager.get_n_workspaces() - 1);
    workspaceManager.get_workspace_by_index(home).activate(timestamp);

    return home;
}

export function canRestoreGeometry(window, entry) {
    // Maximized, fullscreen and tiled windows own their geometry; putting the
    // old frame back would fight the window manager.
    return !entry.maximized && !entry.fullscreen &&
        !isMaximized(window) && !window.is_fullscreen();
}

export function describe(workspaceManager, isMovable) {
    const workspaces = [];
    const active = workspaceManager.get_active_workspace_index();

    for (let index = 0; index < workspaceManager.get_n_workspaces(); index++) {
        const workspace = workspaceManager.get_workspace_by_index(index);
        workspaces.push({
            index,
            active: index === active,
            windows: workspace.list_windows()
                .filter(w => isMovable(w))
                .map(w => ({id: w.get_id(), wmClass: w.get_wm_class()})),
        });
    }

    return workspaces;
}
