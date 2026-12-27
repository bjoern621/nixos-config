// Keeps the picked design theme in ~/.local/share/quickshell/current-theme.
// Globals.designTheme starts on restore(). save(theme) persists a new choice.
// Mirrors WallpaperPersist.

pragma Singleton

import QtQuick
import Quickshell

Singleton {
    // Allowed themes. Unknown persisted value falls back to the first.
    readonly property var known: ["neo"]

    function restore() {
        const theme = file.text().trim();
        return known.indexOf(theme) >= 0 ? theme : known[0];
    }

    function save(theme) {
        if (known.indexOf(theme) < 0)
            return;
        Globals.designTheme = theme;
        file.setText(theme + "\n");
    }

    StateFile {
        id: file
        path: Quickshell.env("HOME") + "/.local/share/quickshell/current-theme"
    }
}
