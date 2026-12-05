"""Shows desktop notification once editor session reached relay or arrived from it.

Editor writes session.gvariant at close.
Drafts trigger nothing: they change while typing.
Usage: notify <folder id> <relay device id> <notify-send path>
"""

import json
import os
import subprocess
import sys
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

API_URL = "http://127.0.0.1:8384/rest"
SESSION_FILE = "session.gvariant"
EVENT_TYPES = "LocalChangeDetected,RemoteChangeDetected,FolderCompletion,StateChanged"
POLL_TIMEOUT_SECONDS = 60


def read_api_key():
    state_home = os.environ.get("XDG_STATE_HOME", os.path.expanduser("~/.local/state"))
    config = ET.parse(os.path.join(state_home, "syncthing", "config.xml"))
    key = config.getroot().findtext("gui/apikey")
    assert key, "syncthing config.xml must hold gui/apikey"
    return key


def fetch_events(key, since, limit=None, timeout=POLL_TIMEOUT_SECONDS):
    query = {"events": EVENT_TYPES, "since": since, "timeout": timeout}
    if limit:
        query["limit"] = limit
    request = urllib.request.Request(
        f"{API_URL}/events?{urllib.parse.urlencode(query)}",
        headers={"X-API-Key": key},
    )
    with urllib.request.urlopen(request, timeout=timeout + 10) as response:
        return json.load(response)


def notify(notify_send, summary, body):
    subprocess.run(
        [notify_send, "--app-name=Texteditor", "--icon=org.gnome.TextEditor", summary, body],
        check=False,
    )


def main():
    folder, relay, notify_send = sys.argv[1:]
    key = read_api_key()
    # Subscription outlives this process.
    # Skips buffered events, else restart replays old syncs.
    latest = fetch_events(key, 0, limit=1, timeout=1)
    since = latest[-1]["id"] if latest else 0
    session_sent = False
    session_received = False

    while True:
        for event in fetch_events(key, since):
            since = event["id"]
            data = event["data"]
            if data.get("folder") != folder:
                continue
            kind = event["type"]
            if kind == "LocalChangeDetected" and data.get("path") == SESSION_FILE:
                session_sent = True
            elif kind == "RemoteChangeDetected" and data.get("path") == SESSION_FILE:
                session_received = True
            elif kind == "FolderCompletion" and data.get("device") == relay and data.get("completion") == 100 and session_sent:
                session_sent = False
                notify(notify_send, "Tabs und Entwürfe synchronisiert", "Offene Dateien und Entwürfe liegen auf dem Server.")
            elif kind == "StateChanged" and data.get("to") == "idle" and session_received:
                session_received = False
                notify(notify_send, "Tabs und Entwürfe synchronisiert", "Neuer Stand vom Server. Der Editor lädt ihn beim nächsten Start.")


if __name__ == "__main__":
    main()
