import QtQuick
import Quickshell
import qs.Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "io.github.jf120.jorge-voice"

  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false
  readonly property bool popoutSwitchClosing: panelLoader.item ? panelLoader.item.popoutSwitchClosing === true : false

  readonly property bool busy: panelLoader.item ? panelLoader.item.busy === true : false
  readonly property bool skillOk: panelLoader.item ? panelLoader.item.skillOk === true : true
  readonly property int unpushedCount: panelLoader.item ? panelLoader.item.unpushedCommits : 0

  readonly property string badgeTooltip: {
    if (busy) return "Jorge Writing Voice: Processing..."
    if (!skillOk) return "Jorge Writing Voice: Skill repo needs setup"
    if (unpushedCount > 0) return "Jorge Writing Voice: Offline changes ready to sync"
    return "Jorge Writing Voice"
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

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.busy ? "\uf110" : "\uf040"
    slotSize: Style.bar.iconSlot
    active: root.busy || !root.skillOk || root.unpushedCount > 0
    tooltipText: root.badgeTooltip
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.LeftButton) root.toggle()
    }
  }
}
