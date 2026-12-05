/*
    Raster lock screen: the vault door.

    Authentication is taken over from the Breeze lock screen (LockScreenUi.qml / MainBlock.qml of
    plasma-desktop's org.kde.plasma.desktop shell package): the same `authenticator` calls, the same
    PAM timeout handling, the same wake / fade logic. Only the look is new.

    Based on Breeze:
    SPDX-FileCopyrightText: 2014 Aleix Pol Gonzalez <aleixpol@blue-systems.com>
    SPDX-FileCopyrightText: 2016 David Edmundson <davidedmundson@kde.org>
    SPDX-FileCopyrightText: 2026 Kristen McWilliam <kristen@kde.org>
    SPDX-FileCopyrightText: 2026 Arnd Rath
    SPDX-License-Identifier: GPL-2.0-or-later
*/

pragma ComponentBehavior: Bound

import QtQml
import QtQuick
import QtQuick.Window

import org.kde.kirigami as Kirigami
import org.kde.plasma.private.accessibility
import org.kde.plasma.workspace.components as PW
import org.kde.plasma.workspace.keyboardlayout as Keyboards
import org.kde.plasma.private.keyboardindicator as KeyboardIndicator
import org.kde.kscreenlocker as ScreenLocker
import org.kde.plasma.private.sessions

Item {
    id: ui

    // ---- texts (German, as in the design; one place to change) -----------------------------
    readonly property var locale: Qt.locale("de_DE")
    readonly property var texts: ({
        failed: "Entsperren fehlgeschlagen",
        fingerFailed: "Finger nicht erkannt",
        capsLock: "Feststelltaste an",
        slowKeys: "Tastenverzögerung an",
        hintFinger: "Passwort tippen oder Finger auflegen",
        hintPassword: "Passwort tippen",
        noPassword: "Enter: entsperren",
        keyboard: "Tastatur",
        volume: "Lautstärke",
        brightness: "Helligkeit",
        keyboardLight: "Tastaturlicht",
    })

    readonly property bool reducedMotion: Kirigami.Units.longDuration < 1

    // ---- state -----------------------------------------------------------------------------
    property bool passwordSent: false     // a password is with PAM, answer pending
    property bool unlocking: false        // succeeded: gear is opening, then Qt.quit()
    property bool noPasswordUnlock: false // succeeded without any prompt (Breeze: NoPasswordUnlock.qml)
    property int errorCount: 0            // blocks shown during the red phase
    property string pendingPassword
    property real lastKey: 0
    property int lastLength: 0
    property bool touchSeen: false
    readonly property bool fingerprintAvailable:
        (authenticator.authenticatorTypes & ScreenLocker.Authenticator.Fingerprint) !== 0

    readonly property int shownCount: frame.errorActive ? errorCount : input.text.length

    // message line: one line of text, then empty again
    property string message: ""
    property bool messageError: false

    function showMessage(text, isError, ms) {
        if (!text) return;
        message = text.split("\n")[0];
        messageError = isError;
        messageTimer.interval = ms || 3000;
        messageTimer.restart();
        lockScreenRoot.uiVisible = true;
    }

    function fail(text, clear) {
        errorCount = input.text.length;
        if (clear) root.clearPassword();
        frame.fail();
        showMessage(text, true, 3000);   // red together with the rest of the picture
    }

    // pam_fprintd: "Failed to match fingerprint" / "Fehler beim Abgleich des Fingerabdrucks"
    function isFingerMismatch(msg) {
        return /match|Abgleich|nicht erkannt/i.test(msg);
    }

    function submit() {
        if (unlocking || frame.errorActive) return;
        if (noPasswordUnlock) { openDoor(false); return; }
        if (!lockScreenRoot.uiVisible || input.text.length === 0) return;
        const password = input.text;
        passwordSent = true;
        if (authenticator.pamTimeout) {
            pendingPassword = password;
        } else {
            authenticator.respond(password);
        }
    }

    function openDoor(byFinger) {
        unlocking = true;
        message = "";
        if (byFinger) frame.fingerprintOpen(); else frame.open();
    }

    // The fingerprint reader runs next to the password only with the regular authenticator.
    Component.onCompleted: {
        if (authenticator.authenticator !== 0) {   // Regular
            authenticator.authenticator = 0;
        }
    }

    Connections {
        target: authenticator
        function onFailed(kind) {
            if (kind != 0) { // non-interactive (fingerprint): reported via onNoninteractiveError
                return;
            }
            // kscreenlocker also reports "failed" when its PAM worker drops off D-Bus, e.g.
            // while the door is already opening, or with no password sent at all. Red is only
            // for a password the user actually sent and that was turned down.
            if (ui.unlocking || !ui.passwordSent) {
                console.warn("raster lockscreen: failure without a pending password ignored");
                if (!ui.unlocking) authenticator.startAuthenticating();
                return;
            }
            ui.passwordSent = false;
            ui.fail(ui.texts.failed, true);
            authenticator.startAuthenticating();
        }

        function onSucceeded() {
            // This is important. It stops all pending authentication processes, preventing timeouts etc.
            authenticator.stopAuthenticating();
            const byFinger = !ui.passwordSent;
            if (!authenticator.hadPrompt && !byFinger) {
                ui.noPasswordUnlock = true;
                ui.showMessage(ui.texts.noPassword, false, 3600000);
                input.forceActiveFocus();
                return;
            }
            ui.openDoor(byFinger);
        }

        // Fingerprint errors. Red only for a finger that did not match. Errors of the reader or
        // its PAM worker (e.g. "Not connected to D-Bus server" when fprintd is just starting, or
        // when a correct password stops the fingerprint worker) are not the user's mistake: the
        // wheel stays as it is. Nothing from the reader while a password is being checked.
        function onNoninteractiveError(kind, auth) {
            const msg = auth && auth.errorMessage ? auth.errorMessage : "";
            if (ui.unlocking || ui.passwordSent || frame.errorActive || !ui.isFingerMismatch(msg)) {
                console.warn("raster lockscreen: fingerprint error ignored:", msg);
                return;
            }
            ui.fail(ui.texts.fingerFailed, false);
        }

        function onInfoMessageChanged() { ui.showMessage(authenticator.infoMessage, false); }
        function onErrorMessageChanged() { ui.showMessage(authenticator.errorMessage, true); }
        function onPromptForSecretChanged() { input.forceActiveFocus(); }

        function onPamTimeoutChanged() {
            if (!authenticator.pamTimeout && ui.pendingPassword.length > 0) {
                authenticator.respond(ui.pendingPassword);
                ui.pendingPassword = "";
            }
        }
    }

    Connections {
        target: frame
        function onOpened() { Qt.quit(); }
    }

    SessionManagement { id: sessionManagement }
    AccessibilityStatus { id: accessibilityStatus }
    KeyboardIndicator.KeyState { id: capsLockState; key: Qt.Key_CapsLock }

    Connections {
        target: sessionManagement
        function onAboutToSuspend() { root.clearPassword(); }
    }

    Timer { id: messageTimer; onTriggered: ui.message = "" }

    // ---- frame -----------------------------------------------------------------------------
    RasterFrame {
        id: frame
        anchors.fill: parent
        reducedMotion: ui.reducedMotion
        snow: false                 // no snow on the vault door
        ambient: false              // no twinkle either: a still lock screen costs no CPU
        dialCount: ui.shownCount
        centerRow: ui.keyboardCenterRow
    }

    // Above the on-screen keyboard, if KWin does not shrink the window for it.
    readonly property bool vkVisible: Keyboards.KWinVirtualKeyboard.visible
    readonly property int keyboardCenterRow: {
        if (!vkVisible || (Screen.height > 0 && ui.height < Screen.height - 1)) return -1;
        const kr = Qt.inputMethod.keyboardRectangle;
        const kbRows = kr.height > 0 ? Math.ceil(kr.height * frame.dpr / frame.step)
                                     : Math.ceil(frame.rows * .42);
        return Math.max(1, frame.rows - kbRows - frame.radius - 8);
    }

    // ---- input and wake (Breeze logic) -----------------------------------------------------
    MouseArea {
        id: lockScreenRoot

        property bool uiVisible: false
        property bool seenPositionChange: false
        property bool blockUI: containsMouse && (input.text.length > 0 || Keyboards.KWinVirtualKeyboard.visible)

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: uiVisible ? Qt.ArrowCursor : Qt.BlankCursor
        onPressed: mouse => {
            uiVisible = true;
            input.forceActiveFocus();
            if (input.text.length === 0 && !ui.unlocking && !ui.noPasswordUnlock && !ui.message) {
                ui.showMessage(ui.fingerprintAvailable ? ui.texts.hintFinger : ui.texts.hintPassword, false, 4000);
            }
            if (ui.noPasswordUnlock) ui.submit();
        }
        onPositionChanged: {
            uiVisible = seenPositionChange;
            seenPositionChange = true;
        }
        onUiVisibleChanged: {
            if (uiVisible) {
                Window.window.requestActivate();
            }
            if (blockUI) {
                fadeoutTimer.running = false;
            } else if (uiVisible) {
                fadeoutTimer.restart();
            }
            authenticator.startAuthenticating();
        }
        onBlockUIChanged: {
            if (blockUI) {
                fadeoutTimer.running = false;
                uiVisible = true;
            } else {
                fadeoutTimer.restart();
            }
        }

        Timer { // heart beat keeping the backend active for as long as we are in visible state
            interval: 1000
            running: !authenticator.unlocked && lockScreenRoot.uiVisible
            repeat: true
            onTriggered: authenticator.startAuthenticating()
        }
        Timer {
            id: fadeoutTimer
            interval: 10000
            onTriggered: {
                if (!lockScreenRoot.blockUI && input.text.length === 0) {
                    lockScreenRoot.uiVisible = false;
                }
            }
        }

        ScreenLocker.ActiveScreenMonitor {
            lockscreenState: ScreenLocker.LockscreenState
            window: lockScreenRoot.Window.window
            onActiveChanged: {
                if (!active) {
                    lockScreenRoot.uiVisible = false;
                }
            }
        }

        TapHandler {
            acceptedDevices: PointerDevice.TouchScreen
            onTapped: ui.touchSeen = true
        }
    }

    // The password field itself is invisible; the blocks below show it.
    TextInput {
        id: input
        x: -width - 10
        width: 10
        height: 10
        opacity: 0
        focus: true
        echoMode: TextInput.Password
        cursorVisible: false
        readOnly: ui.unlocking || ui.passwordSent || frame.errorActive
        inputMethodHints: Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
        text: PasswordSync.password

        onTextChanged: {
            if (text.length > ui.lastLength) ui.lastKey = frame.now();
            ui.lastLength = text.length;
            if (text.length > 0) {
                lockScreenRoot.uiVisible = true;
                fadeoutTimer.restart();
            }
        }
        onAccepted: ui.submit()
        Keys.onEnterPressed: ui.submit()
        Keys.onEscapePressed: {
            // Escape lets kscreenlocker turn the screen off: no prompt then.
            if (lockScreenRoot.uiVisible) {
                lockScreenRoot.uiVisible = false;
                if (Keyboards.KWinVirtualKeyboard.visible) {
                    Keyboards.KWinVirtualKeyboard.active = false;
                }
                root.clearPassword();
            }
        }
        Keys.onPressed: event => {
            lockScreenRoot.uiVisible = true;
            event.accepted = false;
        }

        Connections {
            target: root
            function onClearPassword() {
                ui.passwordSent = false;
                ui.pendingPassword = "";
                input.forceActiveFocus();
                input.text = "";
                input.text = Qt.binding(() => PasswordSync.password);
            }
        }
        Binding {
            target: PasswordSync
            property: "password"
            value: input.text
        }
        Component.onCompleted: forceActiveFocus()
    }

    // ---- message line: one line of message, else empty (no clock) ----------------------------
    readonly property string lineText: {
        if (message) return message;
        if (lockScreenRoot.uiVisible && capsLockState.locked) return texts.capsLock;
        if (lockScreenRoot.uiVisible && accessibilityStatus.slowKeysEnabled) return texts.slowKeys;
        return "";
    }
    readonly property color lineColor: {
        if (frame.jammed) return frame.sig;
        if (message) return messageError ? frame.sig : frame.topink;
        if (lockScreenRoot.uiVisible && (capsLockState.locked || accessibilityStatus.slowKeysEnabled)) return frame.topink;
        return frame.topmuted;
    }

    Text {
        id: line
        // Glass TTY is pixel sharp at 20 device pixels; centred between two dot rows.
        readonly property int devH: 20
        font.family: "Glass TTY VT220"
        font.pixelSize: Math.round(devH / frame.dpr)
        font.hintingPreference: Font.PreferNoHinting
        renderType: Text.NativeRendering
        color: ui.lineColor
        text: ui.lineText
        textFormat: Text.PlainText
        elide: Text.ElideRight
        width: Math.min(implicitWidth, ui.width - 2 * frame.gridX(2))
        x: Math.round((frame.deviceWidth - width * frame.dpr) / 2) / frame.dpr
        // top edge on a whole device pixel keeps the glyphs sharp (no verticalAlignment)
        y: Math.round((frame.cy + frame.radius + 2.5) * frame.step + .5 - implicitHeight * frame.dpr / 2) / frame.dpr
    }

    // ---- password blocks: 2×2 dots per letter, 1 dot gap, centred ---------------------------
    PasswordDots {
        frame: frame
        row: frame.cy + frame.radius + 5
        count: ui.shownCount
        lastKey: ui.lastKey
        awake: lockScreenRoot.uiVisible && !ui.unlocking && !ui.noPasswordUnlock
        dimmed: ui.passwordSent && !frame.errorActive
        hidden: ui.unlocking
    }

    // ---- bottom edge: on-screen keyboard (touch / tablet only), layout (if more than one) ---
    component EdgeLabel: Text {
        property bool lit: false
        font.family: "IBM Plex Mono"
        font.pixelSize: Math.round(15 / frame.dpr)
        color: frame.jammed ? frame.sig : lit ? frame.topink : frame.topquiet
        y: Math.round((frame.rows - 2) * frame.step + .5) / frame.dpr - height / 2
    }

    EdgeLabel {
        id: vkLabel
        visible: Keyboards.KWinVirtualKeyboard.available
                 && (Kirigami.Settings.tabletMode || ui.touchSeen)
        text: ui.texts.keyboard
        lit: vkArea.containsMouse || Keyboards.KWinVirtualKeyboard.visible
        x: frame.gridX(2)
        MouseArea {
            id: vkArea
            anchors.fill: parent
            anchors.margins: -frame.gridX(1)
            hoverEnabled: true
            onClicked: {
                if (Keyboards.KWinVirtualKeyboard.visible) {
                    Keyboards.KWinVirtualKeyboard.active = false;
                } else {
                    // Otherwise the password field loses focus and keystrokes get eaten
                    input.forceActiveFocus();
                    Keyboards.KWinVirtualKeyboard.forceActivate();
                }
            }
        }
    }

    EdgeLabel {
        id: layoutLabel
        visible: layoutSwitcher.hasMultipleKeyboardLayouts
        text: layoutSwitcher.layoutNames.shortName
        lit: layoutSwitcher.containsMouse || layoutFlash.running
        x: Math.round((frame.deviceWidth - width * frame.dpr) / 2) / frame.dpr

        PW.KeyboardLayoutSwitcher {
            id: layoutSwitcher
            anchors.fill: parent
            anchors.margins: -frame.gridX(1)
            hoverEnabled: true
            onLayoutNamesChanged: layoutFlash.restart()
        }
        Timer { id: layoutFlash; interval: 2000 }
    }

    // ---- OSD (volume, brightness): one line in the message line, no pop-up ------------------
    Item {
        objectName: "onScreenDisplay"
        visible: false
        property var osdValue
        property int osdMaxValue: 100
        property string osdAdditionalText
        property string icon
        property bool showingProgress: false
        property int timeout: 1800

        function show() {
            let label = "";
            if (icon.indexOf("keyboard-brightness") === 0) label = ui.texts.keyboardLight;
            else if (icon.indexOf("brightness") >= 0) label = ui.texts.brightness;
            else if (icon.indexOf("audio-volume") === 0 || icon.indexOf("microphone") === 0) label = ui.texts.volume;
            let text;
            if (showingProgress) {
                const pct = Math.round(Number(osdValue) * 100 / Math.max(1, osdMaxValue));
                text = (label ? label + " " : "") + pct + " %";
            } else {
                text = String(osdValue || osdAdditionalText || label);
            }
            ui.message = text;
            ui.messageError = false;
            messageTimer.interval = timeout;
            messageTimer.restart();
        }
    }
}
