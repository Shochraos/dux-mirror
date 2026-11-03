import QtQuick
import qs.Modules.Plugins

PluginComponent {
    id: root

    readonly property var controller: pluginService?.pluginDaemonInstances[pluginId] ?? null

    ccWidgetIcon: "screen_share"
    ccWidgetPrimaryText: "Mirror"
    ccWidgetSecondaryText: controller?.mirrorState.message ?? "Controller unavailable"
    ccWidgetIsActive: controller?.mirrorState.active ?? false
    ccWidgetIsToggle: true
    onCcWidgetToggled: controller?.toggle()
}
