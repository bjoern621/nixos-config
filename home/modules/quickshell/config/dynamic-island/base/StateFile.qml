// Small text file that keeps shell state across sessions.
// text() blocks: value read during load is in place before the first frame.
// setText() writes atomically and creates missing parent folders.

import QtQuick
import Quickshell.Io

FileView {
    preload: false
    // blockLoading blocks for the first path alone. WallpaperAccentResolver changes its path.
    blockAllReads: true
    printErrors: false
    onLoadFailed: error => {
        if (error !== FileViewError.FileNotFound)
            console.warn("[StateFile] read of " + path + " failed: " + FileViewError.toString(error));
    }
    onSaveFailed: error => console.warn("[StateFile] write of " + path + " failed: " + FileViewError.toString(error))
}
