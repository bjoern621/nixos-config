pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications

Singleton {
    id: root

    signal notificationReceived(string uid, var notification)
    signal notificationClosed(string uid)

    readonly property int maxHistoryEntries: 50
    readonly property string historyFilePath: Quickshell.env("HOME") + "/.local/share/quickshell/notification-history.json"

    // Live server notifications get uids in the "n" namespace, rows restored from disk get "h".
    // Server restarts its ids at 1 every session.
    // Without the split, a recycled id resolves a restored row to an unrelated live notification.
    property int uidCounter: 0

    ListModel {
        id: _history
    }

    readonly property alias history: _history

    function _historyRows() {
        const rows = [];
        for (let i = 0; i < _history.count; i++) {
            const r = _history.get(i);
            rows.push({
                notifId: r.notifId,
                appName: r.appName,
                summary: r.summary,
                body: r.body,
                urgency: r.urgency,
                timestamp: r.timestamp,
                desktopEntry: r.desktopEntry
            });
        }
        return rows;
    }

    function _persistHistory() {
        historyFile.setText(JSON.stringify(_historyRows()));
    }

    function _rowIndex(uid) {
        for (let i = 0; i < _history.count; i++) {
            if (_history.get(i).uid === uid)
                return i;
        }
        return -1;
    }

    // Still-tracked notification behind a history row.
    // null once the client closed it, and for rows restored from a previous session.
    function _liveFor(uid) {
        if (!uid.startsWith("n"))
            return null;
        const idx = _rowIndex(uid);
        if (idx < 0)
            return null;
        const notifId = _history.get(idx).notifId;
        const tracked = server.trackedNotifications.values;
        for (let i = 0; i < tracked.length; i++) {
            if (tracked[i].id === notifId)
                return tracked[i];
        }
        return null;
    }

    function _uidForNotifId(notifId) {
        for (let i = 0; i < _history.count; i++) {
            const r = _history.get(i);
            if (r.notifId === notifId && r.uid.startsWith("n"))
                return r.uid;
        }
        return "";
    }

    function _entryFor(uid) {
        const idx = _rowIndex(uid);
        if (idx < 0)
            return null;
        const row = _history.get(idx);
        const entry = row.desktopEntry !== "" ? DesktopEntries.byId(row.desktopEntry) : null;
        if (entry)
            return entry;
        return row.appName !== "" ? DesktopEntries.heuristicLookup(row.appName) : null;
    }

    function _appendNotification(n) {
        while (_history.count >= maxHistoryEntries)
            _evictAt(_history.count - 1);

        const uid = "n" + (++uidCounter);
        _history.insert(0, {
            uid: uid,
            notifId: n.id,
            appName: n.appName || "",
            summary: n.summary || "",
            body: n.body || "",
            urgency: n.urgency ?? 1,
            timestamp: Date.now(),
            desktopEntry: n.desktopEntry || ""
        });
        _persistHistory();
        return uid;
    }

    // Dropping a row also closes its notification.
    // Else the client keeps waiting on a notification nothing can display.
    function _evictAt(index) {
        const n = _liveFor(_history.get(index).uid);
        if (n)
            n.dismiss();
        _history.remove(index);
    }

    function clearHistory() {
        while (_history.count > 0)
            _evictAt(_history.count - 1);
        _persistHistory();
    }

    function removeAt(index) {
        if (index < 0 || index >= _history.count)
            return;
        _evictAt(index);
        _persistHistory();
    }

    // Closes the notification client-side, keeps the row.
    // Dismissed toast stays readable in the notification center.
    function dismiss(uid) {
        const n = _liveFor(uid);
        if (n)
            n.dismiss();
    }

    // Action keyed "default" fires on a click of the notification body.
    // Never rendered as a button.
    function actionsFor(uid) {
        const n = _liveFor(uid);
        if (!n)
            return [];
        const out = [];
        for (let i = 0; i < n.actions.length; i++) {
            if (n.actions[i].identifier === "default")
                continue;
            out.push({
                index: i,
                text: n.actions[i].text
            });
        }
        return out;
    }

    function invokeAction(uid, index) {
        const n = _liveFor(uid);
        if (!n || index < 0 || index >= n.actions.length)
            return false;
        n.actions[index].invoke();
        return true;
    }

    // Window-class candidates for the app that sent uid.
    function _windowNames(uid) {
        const idx = _rowIndex(uid);
        if (idx < 0)
            return [];
        const row = _history.get(idx);
        const names = [row.desktopEntry, row.appName];
        const entry = _entryFor(uid);
        if (entry) {
            names.push(entry.startupClass);
            names.push(entry.id.replace(/\.desktop$/, ""));
            names.push(entry.name);
        }
        return names;
    }

    // Clients without a default action still expect a click to raise them.
    // Desktop entry is launched instead.
    //
    // Invoking the action makes the client open the right conversation,
    // but it cannot focus itself on Wayland,
    // so the window is pulled forward here.
    // A launch of an app that is not running maps its window too late,
    // so the dispatch matches nothing and stays silent.
    function invokeDefault(uid) {
        const n = _liveFor(uid);
        if (n) {
            for (let i = 0; i < n.actions.length; i++) {
                if (n.actions[i].identifier === "default") {
                    n.actions[i].invoke();
                    WindowFocus.focusApp(0, _windowNames(uid));
                    return true;
                }
            }
        }
        const entry = _entryFor(uid);
        if (!entry)
            return false;
        entry.execute();
        WindowFocus.focusApp(0, _windowNames(uid));
        return true;
    }

    function hasClickAction(uid) {
        const n = _liveFor(uid);
        if (n) {
            for (let i = 0; i < n.actions.length; i++) {
                if (n.actions[i].identifier === "default")
                    return true;
            }
        }
        return _entryFor(uid) !== null;
    }

    // Notification can go away without this shell asking.
    // Client withdraws it, or an action destroys it.
    // Toasts for notifications that no longer exist have to stop being shown.
    Instantiator {
        model: server.trackedNotifications

        delegate: Connections {
            required property var modelData
            readonly property int notifId: modelData.id

            target: modelData

            function onClosed(reason) {
                const uid = root._uidForNotifId(notifId);
                if (uid !== "")
                    root.notificationClosed(uid);
            }
        }
    }

    StateFile {
        id: historyFile
        path: root.historyFilePath
    }

    function _restoreHistory() {
        const raw = historyFile.text().trim();
        if (raw.length === 0)
            return;
        let restored;
        try {
            restored = JSON.parse(raw);
        } catch (e) {
            // Without the reset, history stays empty for every future session.
            console.warn("[NotificationListener] history unparseable, resetting:", root.historyFilePath);
            _persistHistory();
            return;
        }
        if (!Array.isArray(restored))
            return;
        const limit = Math.min(restored.length, maxHistoryEntries);
        for (let i = 0; i < limit; i++) {
            const r = restored[i];
            _history.append({
                uid: "h" + i,
                notifId: r.notifId ?? 0,
                appName: r.appName ?? "",
                summary: r.summary ?? "",
                body: r.body ?? "",
                urgency: r.urgency ?? 1,
                timestamp: r.timestamp ?? 0,
                desktopEntry: r.desktopEntry ?? ""
            });
        }
    }

    NotificationServer {
        id: server

        keepOnReload: false
        // Clients send actions only to a server that advertises them.
        // Clients keep a notification past its timeout only if the server advertises persistence.
        // Notification center needs both.
        actionsSupported: true
        persistenceSupported: true

        onNotification: n => {
            n.tracked = true;
            root.notificationReceived(root._appendNotification(n), n);
        }
    }

    Component.onCompleted: _restoreHistory()
}
