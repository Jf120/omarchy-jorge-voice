import QtQuick
import Quickshell
import qs.Ui

BarWidget {
  id: root
  moduleName: "io.github.jf120.jorge-voice"

  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false
  readonly property bool popoutSwitchClosing: panelLoader.item ? panelLoader.item.popoutSwitchClosing === true : false

  readonly property bool busy: panelLoader.item ? panelLoader.item.busy === true : false
  readonly property bool skillOk: panelLoader.item ? panelLoader.item.skillOk === true : true
  readonly property int displayCount: panelLoader.item ? panelLoader.item.displaySampleCount : 15
  readonly property int unpushedCount: panelLoader.item ? panelLoader.item.unpushedCommits : 0

  readonly property string badgeText: {
    if (busy) return "\u270E \u2026"
    if (!skillOk) return "\u270E !"
    if (unpushedCount > 0) return "\u270E " + displayCount + " \u2191" + unpushedCount
    return "\u270E " + displayCount
  }

  readonly property string badgeTooltip: {
    if (busy) return "Jorge Voice: Distilling sample with agy..."
    if (!skillOk) return "Jorge Voice: Skill repo not found (click to configure)"
    if (unpushedCount > 0) return "Jorge Voice: " + displayCount + " samples (" + unpushedCount + " offline commit waiting to sync)"
    return "Jorge Voice: " + displayCount + " samples learned (click to paste writing)"
  }

  function open() {
    if (panelLoader.item) panelLoader.item.open()
  }

  function close() {
    if (panelLoader.item) panelLoader.item.close()
  }

  function toggle() {
    if (panelLoader.item) panelLoader.item.toggle()
  }

  function closeForPopoutSwitch() {
    if (panelLoader.item) panelLoader.item.closeForPopoutSwitch()
  }

  function injectPanel() {
    if (!panelLoader.item) return
    panelLoader.item.bar = root.bar
    panelLoader.item.anchorItem = button
    panelLoader.item.hostWidget = root
    panelLoader.item.settings = root.settings
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight
  onBarChanged: injectPanel()
  onSettingsChanged: injectPanel()

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
    }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.badgeText
    active: root.busy || !root.skillOk
    tooltipText: root.badgeTooltip
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.LeftButton) root.toggle()
    }
  }
}
