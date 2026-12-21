// Raster Stats – the thresholds (percent).
import QtQuick
import QtQuick.Controls as QQC
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property alias cfg_loadWarn: loadWarn.value
    property alias cfg_loadCritical: loadCritical.value
    property alias cfg_batteryWarn: batteryWarn.value
    property alias cfg_batteryCritical: batteryCritical.value

    Kirigami.FormLayout {
        QQC.SpinBox { id: loadWarn; from: 1; to: 100; Kirigami.FormData.label: i18n("CPU and RAM, warning from (%):") }
        QQC.SpinBox { id: loadCritical; from: 1; to: 100; Kirigami.FormData.label: i18n("CPU and RAM, critical from (%):") }
        QQC.SpinBox { id: batteryWarn; from: 0; to: 100; Kirigami.FormData.label: i18n("Battery, warning at (%):") }
        QQC.SpinBox { id: batteryCritical; from: 0; to: 100; Kirigami.FormData.label: i18n("Battery, critical at (%):") }
    }
}
