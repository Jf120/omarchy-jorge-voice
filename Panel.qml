import QtQuick
import QtQuick.Controls as QQC
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "ThemeTokens.js" as ThemeTokens

Panel {
  id: root
  moduleName: "io.github.jf120.jorge-voice"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null

  readonly property string bridgePath: Qt.resolvedUrl("scripts/bridge.py").toString().replace(/^file:\/\//, "")

  // State exposed to BarWidget
  property bool busy: false
  property bool skillOk: true
  property int seedCount: 15
  property int learnedCount: 0
  property int unpushedCommits: 0
  readonly property int displaySampleCount: seedCount + learnedCount
  property bool agyAvailable: true
  property string selectedAgyModel: ""
  property string statusBanner: "Paste writing to capture instantly (0 tokens); click Consolidate to distill in batch."
  property bool statusIsError: false

  // Form state
  property string themeMode: String(setting("themeMode", "omarchy"))
  property bool diffMode: false
  property string selectedRegister: "auto"
  property string clipboardTarget: "final"

  readonly property var pal: ThemeTokens.palette(themeMode, Commons.Color)
  readonly property var registerOptions: [
    "auto", "school", "rushed", "professional", "spoken", "casual", "poetry", "ceremonial"
  ]

  function open() {
    root.controller.show()
    refreshStatus()
  }

  function close() {
    root.controller.hide()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.hostWidget || root, direction)
    return false
  }

  function baseParams() {
    return {
      skill_dir: String(setting("skillDir", "")),
      auto_push: Boolean(setting("autoPush", true)),
      notify: Boolean(setting("notify", true)),
      use_agy: Boolean(setting("perPasteAgy", false)),
      model: String(setting("agyModel", ""))
    }
  }

  function refreshStatus() {
    if (statusProc.running) return
    statusProc.command = ["python3", root.bridgePath, "status", JSON.stringify(baseParams())]
    statusProc.running = true
  }

  function pasteFromClipboard(targetBox) {
    if (clipProc.running) return
    root.clipboardTarget = targetBox
    clipProc.command = ["python3", root.bridgePath, "clipboard", "{}"]
    clipProc.running = true
  }

  function submitSample() {
    var finalTxt = String(finalInput.text || "").trim()
    if (root.busy || finalTxt.length === 0) {
      if (finalTxt.length === 0) {
        root.statusIsError = true
        root.statusBanner = "Paste or type your final writing sample first."
      }
      return
    }
    root.busy = true
    root.statusIsError = false
    var useAgyNow = Boolean(setting("perPasteAgy", false))
    root.statusBanner = useAgyNow
      ? ("Distilling via " + (root.selectedAgyModel || "agy") + " & running unit tests...")
      : "Capturing locally (0 tokens), running unit tests & syncing..."

    var payload = baseParams()
    payload.final_text = finalTxt
    payload.ai_draft = root.diffMode ? String(aiDraftInput.text || "").trim() : ""
    payload.register = root.selectedRegister
    payload.note = String(noteInput.text || "").trim()

    actionProc.command = ["python3", root.bridgePath, "ingest", JSON.stringify(payload)]
    actionProc.running = true
  }

  function runConsolidate() {
    if (root.busy) return
    root.busy = true
    root.statusIsError = false
    root.statusBanner = "Consolidating corpus via " + (root.selectedAgyModel || "lightest agy model") + "..."
    actionProc.command = ["python3", root.bridgePath, "consolidate", JSON.stringify(baseParams())]
    actionProc.running = true
  }

  function runGitSync() {
    if (root.busy) return
    root.busy = true
    root.statusIsError = false
    root.statusBanner = "Rebasing and pushing queued commits to GitHub..."
    actionProc.command = ["python3", root.bridgePath, "sync", JSON.stringify(baseParams())]
    actionProc.running = true
  }

  function applyStatusResponse(rawText) {
    try {
      var d = JSON.parse(String(rawText || "{}").trim())
      root.skillOk = Boolean(d.ok)
      if (!d.ok) {
        root.statusIsError = true
        root.statusBanner = String(d.error || "Skill directory missing.")
        return
      }
      root.seedCount = Number(d.seed_baseline_samples || 15)
      root.learnedCount = Number(d.total_samples || 0)
      root.unpushedCommits = Number(d.unpushed_commits || 0)
      root.agyAvailable = Boolean(d.agy_available)
      root.selectedAgyModel = String(d.selected_agy_model || "")
      if (d.latest_summary && !root.statusIsError) {
        root.statusBanner = "Last [" + (d.latest_register || "voice") + "]: " + d.latest_summary
      }
    } catch (e) {
      root.skillOk = false
    }
  }

  function applyActionResponse(rawText) {
    root.busy = false
    try {
      var d = JSON.parse(String(rawText || "{}").trim())
      if (!d.ok) {
        root.statusIsError = true
        root.statusBanner = String(d.error || "Action failed.")
        return
      }
      root.statusIsError = false
      if (d.status === "ingested") {
        root.learnedCount = Number(d.total_samples || root.learnedCount)
        root.unpushedCommits = Number(d.unpushed_commits || 0)
        root.statusBanner = "[" + d.register + " | " + d.sync_status + "] " + d.learning_summary
        finalInput.text = ""
        aiDraftInput.text = ""
        noteInput.text = ""
      } else if (d.status === "duplicate") {
        root.statusBanner = "Skipped duplicate: this exact sample is already in corpus/" + d.register + "."
      } else {
        root.unpushedCommits = Number(d.unpushed_commits || 0)
        root.statusBanner = String(d.summary || d.detail || "Completed.")
      }
      refreshStatus()
    } catch (e) {
      root.statusIsError = true
      root.statusBanner = "Unexpected CLI output: " + String(rawText || "").slice(0, 120)
    }
  }

  Component.onCompleted: {
    root.themeMode = String(setting("themeMode", "omarchy"))
    refreshStatus()
  }

  Process {
    id: statusProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyStatusResponse(text)
    }
  }

  Process {
    id: clipProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var d = JSON.parse(String(text || "{}").trim())
          if (d.ok) {
            if (root.clipboardTarget === "ai") aiDraftInput.text = String(d.text || "")
            else finalInput.text = String(d.text || "")
            root.statusIsError = false
          } else {
            root.statusIsError = true
            root.statusBanner = String(d.error || "Clipboard empty.")
          }
        } catch (e) {}
      }
    }
  }

  Process {
    id: actionProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyActionResponse(text)
    }
    onExited: function(code) {
      if (root.busy) root.busy = false
    }
  }

  component ActionBtn: Item {
    id: btnRoot
    property string label: ""
    property bool primary: false
    property bool selectedState: false
    property bool enabledState: true
    signal triggered()

    implicitWidth: btnLabel.implicitWidth + Style.space(20)
    implicitHeight: Style.space(28)

    Rectangle {
      visible: root.pal.isNb && btnRoot.enabledState && !btnMouse.pressed
      x: root.pal.shadowOffset
      y: root.pal.shadowOffset
      width: parent.width
      height: parent.height
      radius: root.pal.radiusControl
      color: root.pal.shadowColor
    }

    Rectangle {
      id: btnFace
      x: (root.pal.isNb && btnMouse.pressed && btnRoot.enabledState) ? 1 : 0
      y: (root.pal.isNb && btnMouse.pressed && btnRoot.enabledState) ? 1 : 0
      width: parent.width
      height: parent.height
      radius: root.pal.radiusControl
      color: {
        if (!btnRoot.enabledState) return root.pal.bgMuted
        if (btnRoot.primary) return btnMouse.containsMouse ? root.pal.accentHover : root.pal.accentPrimary
        if (btnRoot.selectedState) return root.pal.amberTint
        return btnMouse.containsMouse ? root.pal.bgHover : root.pal.bgSurface
      }
      border.width: btnRoot.primary || btnRoot.selectedState ? 2 : 1
      border.color: {
        if (!btnRoot.enabledState) return root.pal.divider
        if (btnRoot.primary) return root.pal.isNb ? "#111315" : root.pal.accentPrimary
        if (btnRoot.selectedState) return root.pal.accentPrimary
        return root.pal.borderStrong
      }

      Rectangle {
        visible: btnRoot.selectedState && !btnRoot.primary
        width: 3
        height: parent.height - 4
        x: 2
        y: 2
        radius: 1
        color: root.pal.accentPrimary
      }

      Text {
        id: btnLabel
        anchors.centerIn: parent
        text: btnRoot.label
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.bold: btnRoot.primary || btnRoot.selectedState
        color: {
          if (!btnRoot.enabledState) return root.pal.inkMuted
          if (btnRoot.primary) return root.pal.inkOnAccent
          return root.pal.inkPrimary
        }
      }
    }

    MouseArea {
      id: btnMouse
      anchors.fill: parent
      hoverEnabled: true
      enabled: btnRoot.enabledState
      cursorShape: btnRoot.enabledState ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: btnRoot.triggered()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.hostWidget || root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(430))
    contentHeight: panel.fittedContentHeight(panelCard.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Rectangle {
        id: panelCard
        width: parent.width
        implicitHeight: contentCol.implicitHeight + Style.space(20)
        radius: root.pal.radiusCard
        color: root.pal.bgCanvas
        border.width: root.pal.isNb ? 2 : 1
        border.color: root.pal.isNb ? root.pal.borderStrong : root.pal.divider

        Column {
          id: contentCol
          x: Style.space(10)
          y: Style.space(10)
          width: parent.width - Style.space(20)
          spacing: Style.space(8)

          // 1. Header + Theme Toggle
          Item {
            width: parent.width
            implicitHeight: Style.space(28)

            Column {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              spacing: 1

              Text {
                text: "Jorge Writing Voice"
                color: root.pal.inkPrimary
                font.family: root.bar ? root.bar.fontFamily : Style.font.family
                font.pixelSize: Style.font.title
                font.bold: true
              }

              Text {
                text: root.seedCount + " seed + " + root.learnedCount + " learned"
                      + (Boolean(root.setting("perPasteAgy", false)) ? "" : " \u2022 0-tok paste")
                      + (root.selectedAgyModel.length > 0
                          ? (" \u2022 " + root.selectedAgyModel)
                          : (root.agyAvailable ? " \u2022 agy ready" : " \u2022 offline"))
                color: root.pal.inkSecondary
                font.family: root.bar ? root.bar.fontFamily : Style.font.family
                font.pixelSize: Style.font.caption
              }
            }

            ActionBtn {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              label: "Theme: " + ThemeTokens.modeLabel(root.themeMode)
              onTriggered: root.themeMode = ThemeTokens.nextMode(root.themeMode)
            }
          }

          // 2. Mode Switcher (My Raw Writing vs AI Draft -> My Edit)
          Row {
            width: parent.width
            spacing: Style.space(6)

            ActionBtn {
              label: "My Raw Writing"
              selectedState: !root.diffMode
              onTriggered: root.diffMode = false
            }

            ActionBtn {
              label: "AI Draft \u2192 My Edit"
              selectedState: root.diffMode
              onTriggered: root.diffMode = true
            }
          }

          // 3. Optional Original AI Draft Box (Diff Mode)
          Column {
            visible: root.diffMode
            width: parent.width
            spacing: Style.space(4)

            Item {
              width: parent.width
              implicitHeight: Style.space(24)

              Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "Original AI Draft (before your edits)"
                color: root.pal.inkSecondary
                font.family: root.bar ? root.bar.fontFamily : Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              ActionBtn {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                label: "Paste AI Draft"
                enabledState: !root.busy
                onTriggered: root.pasteFromClipboard("ai")
              }
            }

            Rectangle {
              width: parent.width
              height: Style.space(76)
              radius: root.pal.radiusControl
              color: root.pal.bgSurface
              border.width: aiDraftInput.activeFocus ? 2 : 1
              border.color: aiDraftInput.activeFocus ? root.pal.accentPrimary : root.pal.divider

              QQC.ScrollView {
                anchors.fill: parent
                anchors.margins: Style.space(6)
                clip: true

                QQC.TextArea {
                  id: aiDraftInput
                  placeholderText: "Paste what the AI originally generated..."
                  placeholderTextColor: root.pal.inkMuted
                  color: root.pal.inkPrimary
                  wrapMode: TextEdit.Wrap
                  font.family: root.bar ? root.bar.fontFamily : Style.font.family
                  font.pixelSize: Style.font.bodySmall
                  background: null
                }
              }
            }
          }

          // 4. Final Writing Sample Box
          Column {
            width: parent.width
            spacing: Style.space(4)

            Item {
              width: parent.width
              implicitHeight: Style.space(24)

              Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: root.diffMode ? "My Final Version (how I rewrote it)" : "My Writing Sample"
                color: root.pal.inkSecondary
                font.family: root.bar ? root.bar.fontFamily : Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(4)

                ActionBtn {
                  label: "Paste Clipboard"
                  enabledState: !root.busy
                  onTriggered: root.pasteFromClipboard("final")
                }

                ActionBtn {
                  label: "Clear"
                  enabledState: !root.busy && (finalInput.text.length > 0 || aiDraftInput.text.length > 0)
                  onTriggered: {
                    finalInput.text = ""
                    aiDraftInput.text = ""
                    noteInput.text = ""
                  }
                }
              }
            }

            Rectangle {
              width: parent.width
              height: root.diffMode ? Style.space(105) : Style.space(135)
              radius: root.pal.radiusControl
              color: root.pal.bgSurface
              border.width: finalInput.activeFocus ? 2 : 1
              border.color: finalInput.activeFocus ? root.pal.accentPrimary : root.pal.divider

              QQC.ScrollView {
                anchors.fill: parent
                anchors.margins: Style.space(6)
                clip: true

                QQC.TextArea {
                  id: finalInput
                  placeholderText: "Paste an email, essay paragraph, talk excerpt, note, or poem you wrote... (Ctrl+Enter to submit)"
                  placeholderTextColor: root.pal.inkMuted
                  color: root.pal.inkPrimary
                  wrapMode: TextEdit.Wrap
                  font.family: root.bar ? root.bar.fontFamily : Style.font.family
                  font.pixelSize: Style.font.bodySmall
                  background: null
                  Keys.onPressed: function(event) {
                    if ((event.modifiers & Qt.ControlModifier) &&
                        (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
                      event.accepted = true
                      root.submitSample()
                    }
                  }
                }
              }
            }
          }

          // 5. Register Selector Pills
          Column {
            width: parent.width
            spacing: Style.space(4)

            Text {
              text: "Register"
              color: root.pal.inkSecondary
              font.family: root.bar ? root.bar.fontFamily : Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
            }

            Flow {
              width: parent.width
              spacing: Style.space(4)

              Repeater {
                model: root.registerOptions
                delegate: ActionBtn {
                  required property string modelData
                  label: modelData
                  selectedState: root.selectedRegister === modelData
                  enabledState: !root.busy
                  onTriggered: root.selectedRegister = modelData
                }
              }
            }
          }

          // 6. Optional 1-line Context Note
          Rectangle {
            width: parent.width
            height: Style.space(30)
            radius: root.pal.radiusControl
            color: root.pal.bgSurface
            border.width: noteInput.activeFocus ? 2 : 1
            border.color: noteInput.activeFocus ? root.pal.accentPrimary : root.pal.divider

            QQC.TextField {
              id: noteInput
              anchors.fill: parent
              anchors.leftMargin: Style.space(6)
              anchors.rightMargin: Style.space(6)
              placeholderText: "Optional note (e.g. ENG301 reflection, recruiter follow-up)..."
              placeholderTextColor: root.pal.inkMuted
              color: root.pal.inkPrimary
              font.family: root.bar ? root.bar.fontFamily : Style.font.family
              font.pixelSize: Style.font.bodySmall
              background: null
              onAccepted: root.submitSample()
            }
          }

          // 7. Action Buttons Row
          Row {
            width: parent.width
            spacing: Style.space(6)

            ActionBtn {
              label: root.busy ? "Processing\u2026" : "Learn & Sync"
              primary: true
              enabledState: !root.busy
              onTriggered: root.submitSample()
            }

            ActionBtn {
              label: "Consolidate"
              enabledState: !root.busy && root.learnedCount > 0
              onTriggered: root.runConsolidate()
            }

            ActionBtn {
              label: root.unpushedCommits > 0 ? ("Sync (\u2191" + root.unpushedCommits + ")") : "Sync Git"
              selectedState: root.unpushedCommits > 0
              enabledState: !root.busy
              onTriggered: root.runGitSync()
            }
          }

          // 8. Status Banner Strip
          Rectangle {
            width: parent.width
            implicitHeight: statusText.implicitHeight + Style.space(10)
            radius: root.pal.radiusControl
            color: root.pal.bgMuted
            border.width: 1
            border.color: root.statusIsError ? root.pal.accentRed : root.pal.divider

            Text {
              id: statusText
              x: Style.space(8)
              y: Style.space(5)
              width: parent.width - Style.space(16)
              text: root.statusBanner
              wrapMode: Text.WordWrap
              color: root.statusIsError ? root.pal.accentRed : root.pal.inkSecondary
              font.family: root.bar ? root.bar.fontFamily : Style.font.family
              font.pixelSize: Style.font.caption
            }
          }
        }
      }
    }
  }
}
