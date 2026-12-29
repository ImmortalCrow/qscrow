import qs
import qs.services
import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pam

Scope {
    id: root

    enum ActionEnum { Unlock, Poweroff, Reboot }

    signal shouldReFocus()
    signal unlocked(targetAction: var)
    signal failed()

    // These properties are in the context and not individual lock surfaces
    // so all surfaces can share the same state.
    property string currentText: ""
    property string _submittedText: ""
    property bool unlockInProgress: false
    property bool showFailure: false
    property string failureMessage: ""
    property bool fingerprintsConfigured: false
    property var targetAction: LockContext.ActionEnum.Unlock
    property bool alsoInhibitIdle: false

    function resetTargetAction() {
        root.targetAction = LockContext.ActionEnum.Unlock;
    }

    function clearText() {
        root.currentText = "";
    }

    function resetClearTimer() {
        if (!root.unlockInProgress)
            passwordClearTimer.restart();
    }

    function reset() {
        passwordClearTimer.stop();
        pamTimeoutTimer.stop();
        root.resetTargetAction();
        root._submittedText = "";
        root.clearText();
        root.unlockInProgress = false;
        root.failureMessage = "";
        stopFingerPam();
    }

    Timer {
        id: passwordClearTimer
        interval: 15000
        onTriggered: {
            if (root.unlockInProgress) return;
            root.clearText();
            root.resetTargetAction();
        }
    }

    // Safety net: if PAM ever stalls/hangs without completing, recover cleanly
    // without weakening lock security so the user is never forced to reboot.
    Timer {
        id: pamTimeoutTimer
        interval: 12000
        onTriggered: {
            if (!root.unlockInProgress) return;
            console.warn("[LockContext] PAM authentication timed out; aborting stalled context");
            if (pam.active) pam.abort();
            root._submittedText = "";
            root.clearText();
            root.unlockInProgress = false;
            root.failureMessage = Translation.tr("Auth timed out — retry");
            GlobalStates.screenUnlockFailed = true;
            root.showFailure = true;
            root.failed();
            root.shouldReFocus();
        }
    }

    onCurrentTextChanged: {
        if (currentText.length > 0) {
            showFailure = false;
            failureMessage = "";
            GlobalStates.screenUnlockFailed = false;
        }
        GlobalStates.screenLockContainsCharacters = currentText.length > 0;
        if (!root.unlockInProgress)
            passwordClearTimer.restart();
    }

    function tryUnlock(alsoInhibitIdle = false) {
        if (root.unlockInProgress || pam.active)
            return;
        if (root.currentText.length === 0) {
            root.shouldReFocus();
            return;
        }
        passwordClearTimer.stop();
        root.alsoInhibitIdle = alsoInhibitIdle;
        root._submittedText = root.currentText;
        root.failureMessage = "";
        root.unlockInProgress = true;

        stopFingerPam();

        const started = pam.start();
        if (started === false) {
            console.warn("[LockContext] pam.start() returned false");
            root._submittedText = "";
            root.unlockInProgress = false;
            root.failureMessage = Translation.tr("Auth busy — retry");
            GlobalStates.screenUnlockFailed = true;
            root.showFailure = true;
            root.failed();
            root.shouldReFocus();
            return;
        }
        pamTimeoutTimer.restart();
    }

    function tryFingerUnlock() {
        if (root.fingerprintsConfigured && GlobalStates.screenLocked && !fingerPam.active) {
            fingerPam.start();
        }
    }

    function stopFingerPam() {
        if (fingerPam.active) {
            fingerPam.abort();
        }
    }

    Connections {
        target: GlobalStates
        function onScreenLockedChanged() {
            if (GlobalStates.screenLocked) {
                root.failureMessage = "";
                root.tryFingerUnlock();
            } else {
                pamTimeoutTimer.stop();
                passwordClearTimer.stop();
                root._submittedText = "";
                root.stopFingerPam();
            }
        }
    }

    Process {
        id: fingerprintCheckProc
        running: true
        command: ["bash", "-c", "fprintd-list $(whoami)"]
        stdout: StdioCollector {
            id: fingerprintOutputCollector
            onStreamFinished: {
                root.fingerprintsConfigured = fingerprintOutputCollector.text.includes("Fingerprints for user");
                if (GlobalStates.screenLocked)
                    root.tryFingerUnlock();
            }
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0) {
                // console.warn("[LockContext] fprintd-list command exited with error:", exitCode, exitStatus);
                root.fingerprintsConfigured = false;
            }
        }
    }
    
    PamContext {
        id: pam

        // pam_unix asks for a response for the password prompt; pam_faillock may send
        // informational/error messages explaining lockouts (e.g. "Account locked...").
        onPamMessage: {
            if (this.responseRequired) {
                this.respond(root._submittedText);
            } else if (this.message && this.message.trim().length > 0) {
                const msg = this.message.trim();
                console.warn("[LockContext] PAM message:", msg);
                if (!/password/i.test(msg))
                    root.failureMessage = msg;
            }
        }

        onCompleted: result => {
            pamTimeoutTimer.stop();
            root._submittedText = "";
            if (result == PamResult.Success) {
                root.failureMessage = "";
                root.unlocked(root.targetAction);
            } else {
                console.warn("[LockContext] PAM auth failed, result:", result, "layout:", KeyboardLayouts.currentLayoutCode, "msg:", root.failureMessage);
                root.clearText();
                root.unlockInProgress = false;
                GlobalStates.screenUnlockFailed = true;
                root.showFailure = true;
                root.failed();
                root.shouldReFocus();

                root.tryFingerUnlock();
            }
        }
    }

    PamContext {
        id: fingerPam

        configDirectory: "pam"
        config: "fprintd.conf"

        onCompleted: result => {
            if (result == PamResult.Success) {
                root.unlocked(root.targetAction);
                stopFingerPam();
            } else if (result == PamResult.Error) { // if timeout or etc..
                tryFingerUnlock()
            }
        }
    }
}
