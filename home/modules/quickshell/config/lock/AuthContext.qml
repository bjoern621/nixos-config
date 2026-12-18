import QtQuick
import Quickshell
import Quickshell.Services.Greetd
import Quickshell.Services.Pam

// Shared authentication state for all login panels, on session lock and greeter alike.
// Based on the official Quickshell lockscreen example's LockContext.
// Adds face and passkey attempts, routed through the PAM stack of modules/login-auth.nix.
//
// Backend: PamContext in the user's own process (session lock), or greetd (greeter).
// greetd runs the same stack as root and reports the outcome over its socket.
Scope {
	id: root

	// Credential accepted.
	// Lock releases itself.
	// Greeter starts the session.
	signal succeeded()

	// Authenticate through greetd instead of PamContext.
	property bool viaGreetd: false

	// Account the panel shows and authenticates.
	// PamContext checks the process owner whatever this holds.
	property string user: Quickshell.env("USER") || ""

	// State lives here, not in the per-screen surfaces, so every monitor renders
	// the same password buffer and status.
	property string currentText: ""
	property bool showFailure: false
	property string failureMessage: ""

	// Derived from the backend, never mirrored.
	// pam.start() returns false and emits no signal when the stack cannot start:
	// config dir not a directory, config file missing, getpwuid_r failure.
	// Mirrored flag would stick true forever there, disabling field and buttons
	// with no timeout and no escape, recoverable only from a TTY.
	// abortConversation() emits activeChanged before completed, so this clears
	// before the handler below runs.
	// greetd stays busy from session creation through launch, so a second attempt cannot start.
	readonly property bool unlockInProgress: viaGreetd ? Greetd.state !== GreetdState.Inactive : pam.active

	// Which attempt is in flight: "password", "face" or "passkey". Determines what
	// gets sent to PAM when it asks for a response, and which failure message to
	// show.
	property string attemptKind: ""

	// Response for passkey attempt.
	// PAM stack (modules/login-auth.nix) routes it to pam_u2f.
	// No secret: key still gates.
	readonly property string passkeySentinel: "__fido2_passkey__"

	// Clear the failure text once the user starts typing again.
	onCurrentTextChanged: showFailure = false

	// Instance is resident and reused across lock cycles: shell.qml does not quit
	// on unlock, so a previous password buffer and failure text outlive it.
	// unlockInProgress needs no reset, it tracks the backend.
	function reset() {
		currentText = "";
		showFailure = false;
		failureMessage = "";
		attemptKind = "";
	}

	function tryPassword() {
		if (currentText === "") return;
		start("password");
	}

	function tryFace() {
		start("face");
	}

	function tryPasskey() {
		start("passkey");
	}

	function start(kind: string): void {
		if (unlockInProgress) return;
		attemptKind = kind;
		showFailure = false;
		if (viaGreetd)
			Greetd.createSession(user);
		else
			pam.start();
	}

	// pam_unix prompts once for the password. Send the typed text for a
	// password attempt, or an empty string for a face attempt (which the PAM
	// stack detects and reroutes to howdy).
	function response(): string {
		return attemptKind === "face" ? ""
			: attemptKind === "passkey" ? passkeySentinel
			: currentText;
	}

	// Sole outcome path of both backends.
	// error: stack or plumbing failure, not a rejected credential.
	// Naming the attempt would blame the password for a camera or howdy fault.
	function finish(accepted: bool, error: bool): void {
		// Plaintext outlives unlock otherwise.
		// Lock process stays resident.
		// Lid close hibernates via before_sleep_cmd, snapshotting heap to disk.
		// Assign before showFailure: onCurrentTextChanged clears it.
		currentText = "";

		if (accepted) {
			attemptKind = "";
			succeeded();
			return;
		}

		failureMessage = error ? "Authentifizierung fehlgeschlagen"
			: attemptKind === "face" ? "Gesicht nicht erkannt"
			: attemptKind === "passkey" ? "Schlüssel nicht erkannt"
			: "Falsches Passwort";
		showFailure = true;
		// Clear last: message above reads it.
		attemptKind = "";
	}

	PamContext {
		id: pam

		// configDirectory defaults to /etc/pam.d.
		config: "quickshell-lock"

		onPamMessage: {
			if (this.responseRequired)
				this.respond(root.response());
		}

		// Sole outcome handler, PamResult.Error included.
		// PamContext emits error() then completed(PamResult.Error), synchronously.
		// Separate onError would report twice and lose its message to this branch.
		onCompleted: result => root.finish(result === PamResult.Success, result === PamResult.Error)
	}

	// Greetd acks messages that need no response itself (howdy and pam_u2f cues).
	// authFailure: credential rejected. error: greetd or PAM plumbing.
	// Both end the greetd session, so the next attempt creates a new one.
	Connections {
		target: root.viaGreetd ? Greetd : null

		function onAuthMessage(message: string, error: bool, responseRequired: bool, echoResponse: bool): void {
			if (responseRequired)
				Greetd.respond(root.response());
		}
		function onReadyToLaunch(): void {
			root.finish(true, false);
		}
		function onAuthFailure(message: string): void {
			root.finish(false, false);
		}
		function onError(error: string): void {
			root.finish(false, true);
		}
	}
}
