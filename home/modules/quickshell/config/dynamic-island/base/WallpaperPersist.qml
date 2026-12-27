// Keeps the picked wallpaper in ~/.local/share/quickshell/current-wallpaper.
// Globals.wallpaperPath starts on restore(). save(path) persists a new choice.

pragma Singleton

import QtQuick
import Quickshell

Singleton {
    // Fallback until a wallpaper is picked.
    readonly property string defaultPath: Quickshell.env("HOME") + "/.local/share/wallpapers/Mist.jpg"

    function restore() {
        return "file://" + (file.text().trim() || defaultPath);
    }

    function save(path) {
        Globals.wallpaperPath = "file://" + path;
        file.setText(path + "\n");
    }

    StateFile {
        id: file
        path: Quickshell.env("HOME") + "/.local/share/quickshell/current-wallpaper"
    }
}
