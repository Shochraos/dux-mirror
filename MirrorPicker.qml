pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Modals.Common
import qs.DCommon.Widgets

DModal {
    id: root

    required property var controller
    property string sourceName: ""
    property string targetName: ""
    readonly property var sourceOptions: controller.mirrorState.outputs.map(output => output.name)
    readonly property var targetOptions: sourceOptions.filter(name => name !== sourceName)
    readonly property bool validPair: sourceOptions.includes(sourceName) && targetOptions.includes(targetName) && sourceName !== targetName

    layerNamespace: "dms:dux-mirror-picker"
    modalWidth: Math.min(520, screenWidth - Theme.spacingXL * 2)
    readonly property Item dialogContent: contentLoader?.item as Item
    modalHeight: dialogContent ? Math.min(dialogContent.implicitHeight, screenHeight - Theme.spacingXL * 2) : 320
    onOpened: {
        sourceName = controller.mirrorState.source || "";
        targetName = controller.mirrorState.target || "";
    }
    onDialogClosed: controller.engine?.cancel()
    onShouldBeVisibleChanged: {
        if (!shouldBeVisible)
            controller.engine?.cancel();
    }
    onSourceOptionsChanged: {
        if (!sourceOptions.includes(sourceName))
            sourceName = "";
    }
    onTargetOptionsChanged: {
        if (!targetOptions.includes(targetName))
            targetName = "";
    }

    function start() {
        if (validPair)
            controller.engine.select(sourceName, targetName);
    }

    content: DDialog {
        id: dialog
        title: "Mirror a display"
        supportingText: "The source stays your desktop. The destination shows a copy of it, with black bars if the screen shapes differ."
        acceptEnabled: root.validPair
        onAccepted: root.start()
        onRejected: root.close()

        DDropdown {
            width: parent.width
            text: "Source"
            description: "Stays your desktop"
            options: root.sourceOptions
            currentValue: root.sourceName
            dropdownWidth: Math.max(120, width / 2)
            transientSurfaceTracker: root.transientSurfaceTracker
            onValueChanged: value => {
                root.sourceName = value;
                if (!root.targetName && root.targetOptions.length)
                    root.targetName = root.targetOptions[0];
            }
        }

        DDropdown {
            width: parent.width
            text: "Destination"
            description: "Shows the copy. Its workspaces move to another display."
            options: root.targetOptions
            currentValue: root.targetName
            dropdownWidth: Math.max(120, width / 2)
            transientSurfaceTracker: root.transientSurfaceTracker
            onValueChanged: value => root.targetName = value
        }

        actions: [
            DButton {
                text: "Cancel"
                backgroundColor: "transparent"
                textColor: Theme.primary
                onClicked: root.close()
            },
            DButton {
                text: "Start mirror"
                enabled: root.validPair
                onClicked: root.start()
            }
        ]
    }
}
