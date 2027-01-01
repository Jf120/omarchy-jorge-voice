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

  // Internal state (no sample numbers shown in UI)
  property bool busy: false
  property bool skillOk: true
  property bool hasSamples: false
  property int unpushedCommits: 0
  property bool agyAvailable: true
  property string selectedAgyModel: ""
  property string statusBanner: "Paste writing to capture instantly (0 tokens); click Consolidate to distill in batch."
  property bool statusIsError: false
  property bool bannerSticky: false
  property string lastActionStderr: ""
  property bool actionHandled: false

  // View & History state
  property string view: "capture"
  property var historyEntries: []
  property bool historyLoading: false

  // Form state
  property string themeMode: String(setting("themeMode", "omarchy"))
  property bool diffMode: false
  property string selectedRegister: "auto"
  property string clipboardTarget: "final"

  // Check Voice state
  property string checkRegister: "school"
  property bool checkIgnoreQuotes: true
  property bool checkBusy: false
  property var checkResult: null
  property string checkStderr: ""
  property bool checkHandled: false

  readonly property var pal: ThemeTokens.palette(themeMode, Commons.Color)
  readonly property var registerOptions: [
    "auto", "school", "rushed", "professional", "spoken", "casual", "poetry", "ceremonial"
  ]
  readonly property var checkRegisterOptions: [
    "school", "rushed", "professional", "spoken", "casual", "poetry", "ceremonial"
  ]

  readonly property string subtitleStatus: {
    var modePart = Boolean(setting("perPasteAgy", false)) ? "per-paste agy" : "0-token paste"
    var modelPart = selectedAgyModel.length > 0
      ? selectedAgyModel
      : (agyAvailable ? "agy ready" : "offline")
    var remPart = Boolean(setting("syncRemembro", true)) ? " \u2022 remembro" : ""
    return modePart + " \u2022 " + modelPart + remPart
  }

  function open() {
    root.controller.show()
    refreshStatus()
    refreshHistory()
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
      sync_remembro: Boolean(setting("syncRemembro", true)),
      model: String(setting("agyModel", ""))
    }
  }

  function refreshStatus() {
    if (statusProc.running) return
    statusProc.command = ["python3", root.bridgePath, "status", JSON.stringify(baseParams())]
    statusProc.running = true
  }

  function refreshHistory() {
    if (historyProc.running) return
    root.historyLoading = true
    var params = baseParams()
    params.limit = 40
    historyProc.command = ["python3", root.bridgePath, "history", JSON.stringify(params)]
    historyProc.running = true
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
        root.bannerSticky = true
        root.statusBanner = "Paste or type your final writing sample first."
      }
      return
    }
    root.busy = true
    root.statusIsError = false
    root.bannerSticky = true
    root.lastActionStderr = ""
    root.actionHandled = false
    var useAgyNow = Boolean(setting("perPasteAgy", false))
    var syncRemNow = Boolean(setting("syncRemembro", true))
    var remHint = syncRemNow ? " + extracting Remembro notes" : ""
    root.statusBanner = useAgyNow
      ? ("Distilling via " + (root.selectedAgyModel || "agy") + remHint + " & running unit tests...")
      : ("Capturing locally (0 tokens), running unit tests, syncing" + remHint + "...")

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
    root.bannerSticky = true
    root.lastActionStderr = ""
    root.actionHandled = false
    root.statusBanner = "Consolidating corpus via " + (root.selectedAgyModel || "lightest agy model") + "..."
    actionProc.command = ["python3", root.bridgePath, "consolidate", JSON.stringify(baseParams())]
    actionProc.running = true
  }

  function runGitSync() {
    if (root.busy) return
    root.busy = true
    root.statusIsError = false
    root.bannerSticky = true
    root.lastActionStderr = ""
    root.actionHandled = false
    root.statusBanner = "Rebasing and pushing queued commits to GitHub..."
    actionProc.command = ["python3", root.bridgePath, "sync", JSON.stringify(baseParams())]
    actionProc.running = true
  }

  function runVoiceCheck() {
    var draftTxt = String(checkInput.text || "").trim()
    if (root.checkBusy || draftTxt.length === 0) {
      if (draftTxt.length === 0) {
        root.statusIsError = true
        root.bannerSticky = true
        root.statusBanner = "Paste or type a draft to check first."
      }
      return
    }
    var payload = baseParams()
    payload.text = draftTxt
    payload.register = root.checkRegister
    payload.ignore_quotes = root.checkIgnoreQuotes
    var rawTarget = String(checkTargetWordsInput.text || "").trim()
    if (rawTarget.length > 0) {
      var parsedTarget = parseInt(rawTarget, 10)
      if (isNaN(parsedTarget) || parsedTarget <= 0 || String(parsedTarget) !== rawTarget) {
        root.statusIsError = true
        root.bannerSticky = true
        root.statusBanner = "Target words must be a positive integer."
        return
      }
      payload.target_words = parsedTarget
    }

    root.checkBusy = true
    root.checkStderr = ""
    root.checkHandled = false
    root.statusIsError = false
    root.bannerSticky = true
    root.statusBanner = "Checking draft against " + root.checkRegister + " voice (0 tokens)..."
    checkProc.command = ["python3", root.bridgePath, "check", JSON.stringify(payload)]
    checkProc.running = true
  }

  function applyCheckResponse(rawText) {
    root.checkHandled = true
    root.checkBusy = false
    try {
      var d = JSON.parse(String(rawText || "{}").trim())
      if (!d.ok) {
        root.checkResult = null
        root.statusIsError = true
        root.bannerSticky = true
        root.statusBanner = String(d.error || "Voice check failed.")
        return
      }
      root.checkResult = d
      root.statusIsError = !Boolean(d.passed)
      root.bannerSticky = true
      var wordCount = (d.metrics && d.metrics.word_count !== undefined) ? d.metrics.word_count : 0
      var warnCount = Array.isArray(d.warnings) ? d.warnings.length : 0
      root.statusBanner = d.passed
        ? ("Voice Check [" + d.register + "]: PASS (" + wordCount + " words)")
        : ("Voice Check [" + d.register + "]: " + warnCount + " warning(s) found")
    } catch (e) {
      root.checkResult = null
      root.statusIsError = true
      root.bannerSticky = true
      root.statusBanner = "Unexpected check output: " + String(rawText || "").slice(0, 120)
    }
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
      root.hasSamples = Number(d.total_samples || 0) > 0
      root.unpushedCommits = Number(d.unpushed_commits || 0)
      root.agyAvailable = Boolean(d.agy_available)
      root.selectedAgyModel = String(d.selected_agy_model || "")
    } catch (e) {
      root.skillOk = false
    }
  }

  function applyHistoryResponse(rawText) {
    root.historyLoading = false
    try {
      var d = JSON.parse(String(rawText || "{}").trim())
      if (!d.ok || !Array.isArray(d.entries)) return
      root.historyEntries = d.entries
      if (!root.bannerSticky && !root.statusIsError) {
        for (var i = 0; i < d.entries.length; i++) {
          var e = d.entries[i]
          if (e && e.kind !== "repo") {
            var scopeLabel = e.kind === "consolidate" ? "consolidate" : (e.register || "voice")
            var whenPart = e.when ? (", " + e.when) : ""
            root.statusBanner = "Last [" + scopeLabel + whenPart + "]: " + String(e.summary || "")
            break
          }
        }
      }
    } catch (e) {}
  }

  function applyActionResponse(rawText) {
    root.actionHandled = true
    root.busy = false
    try {
      var d = JSON.parse(String(rawText || "{}").trim())
      if (!d.ok) {
        root.statusIsError = true
        root.bannerSticky = true
        root.statusBanner = String(d.error || "Action failed.")
        return
      }
      root.statusIsError = false
      root.bannerSticky = true
      var tsPrefix = Qt.formatTime(new Date(), "h:mm AP") + " \u2014 "
      if (d.status === "ingested") {
        root.hasSamples = true
        root.unpushedCommits = Number(d.unpushed_commits || 0)
        var remSuffix = ""
        if (d.remembro && typeof d.remembro === "object") {
          var rs = String(d.remembro.status || "")
          if (rs === "saved") {
            var nSaved = Number(d.remembro.notes_saved || 0)
            var nLocal = Number(d.remembro.local_only_count || 0)
            remSuffix = " \u00b7 Remembro: +" + nSaved + " note(s)" + (nLocal > 0 ? (" (" + nLocal + " local)") : "")
          } else if (rs === "skipped_no_info") {
            remSuffix = " \u00b7 Remembro: nothing pertinent"
          } else if (rs === "unavailable" || rs === "error") {
            var shortDetail = String(d.remembro.detail || rs).slice(0, 60)
            remSuffix = " \u00b7 Remembro: skipped (" + shortDetail + ")"
          }
        }
        root.statusBanner = tsPrefix + "[" + d.register + " | " + d.sync_status + "] " + d.learning_summary + remSuffix
        finalInput.text = ""
        aiDraftInput.text = ""
        noteInput.text = ""
      } else if (d.status === "duplicate") {
        root.statusBanner = tsPrefix + "Skipped duplicate: already saved in corpus/" + d.register + "."
      } else {
        root.unpushedCommits = Number(d.unpushed_commits || 0)
        root.statusBanner = tsPrefix + String(d.summary || d.detail || "Completed.")
      }
      refreshStatus()
      refreshHistory()
    } catch (e) {
      root.statusIsError = true
      root.bannerSticky = true
      root.statusBanner = "Unexpected CLI output: " + String(rawText || "").slice(0, 120)
    }
  }

  Component.onCompleted: {
    root.themeMode = String(setting("themeMode", "omarchy"))
    refreshStatus()
    refreshHistory()
  }

  Process {
    id: statusProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyStatusResponse(text)
    }
  }

  Process {
    id: historyProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyHistoryResponse(text)
    }
    onExited: function(code) {
      if (root.historyLoading) root.historyLoading = false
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
            else if (root.clipboardTarget === "check") checkInput.text = String(d.text || "")
            else finalInput.text = String(d.text || "")
            root.statusIsError = false
          } else {
            root.statusIsError = true
            root.bannerSticky = true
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
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.lastActionStderr = String(text || "").trim()
    }
    onExited: function(code) {
      if (root.busy) root.busy = false
      if (!root.actionHandled && code !== 0) {
        root.statusIsError = true
        root.bannerSticky = true
        root.statusBanner = root.lastActionStderr.length > 0
          ? ("Error: " + root.lastActionStderr.slice(0, 220))
          : ("Action failed (exit code " + code + ").")
      }
    }
  }

  Process {
    id: checkProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyCheckResponse(text)
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.checkStderr = String(text || "").trim()
    }
    onExited: function(code) {
      if (root.checkBusy) root.checkBusy = false
      if (!root.checkHandled && code !== 0) {
        root.checkResult = null
        root.statusIsError = true
        root.bannerSticky = true
        root.statusBanner = root.checkStderr.length > 0
          ? ("Check error: " + root.checkStderr.slice(0, 220))
          : ("Voice check failed (exit code " + code + ").")
      }
    }
  }

  component ActionBtn: Item {
    id: btnRoot
    property string label: ""
    property bool primary: false
    property bool selectedState: false
    property bool enabledState: true
    signal triggered()

    readonly property bool showAccentBar: btnRoot.selectedState && !btnRoot.primary
    readonly property int padLeft: showAccentBar ? Style.space(16) : Style.space(12)
    readonly property int padRight: Style.space(12)

    implicitWidth: Math.ceil(btnLabel.implicitWidth) + padLeft + padRight
    implicitHeight: Math.max(Math.ceil(btnLabel.implicitHeight) + Style.space(12), Style.space(30))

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
        visible: btnRoot.showAccentBar
        width: 3
        height: Math.max(8, parent.height - Style.space(10))
        x: Style.space(5)
        anchors.verticalCenter: parent.verticalCenter
        radius: 1
        color: root.pal.accentPrimary
      }

      Text {
        id: btnLabel
        x: btnRoot.padLeft
        anchors.verticalCenter: parent.verticalCenter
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
    contentWidth: panel.fittedContentWidth(Style.space(490))
    contentHeight: panel.fittedContentHeight(panelCard.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Rectangle {
        id: panelCard
        width: parent.width
        implicitHeight: contentCol.implicitHeight + (root.pal.isNb ? Style.space(24) : Style.space(8))
        radius: root.pal.radiusCard
        color: root.pal.isNb ? root.pal.bgCanvas : "transparent"
        border.width: root.pal.isNb ? 2 : 0
        border.color: root.pal.isNb ? root.pal.borderStrong : "transparent"

        Column {
          id: contentCol
          x: root.pal.isNb ? Style.space(12) : Style.space(4)
          y: root.pal.isNb ? Style.space(12) : Style.space(4)
          width: parent.width - (root.pal.isNb ? Style.space(24) : Style.space(8))
          spacing: Style.space(12)

          // 1. Header + Theme Toggle (non-overlapping columns)
          Item {
            width: parent.width
            implicitHeight: Math.max(headerTextCol.implicitHeight, themeBtn.implicitHeight)

            Column {
              id: headerTextCol
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              width: Math.max(Style.space(120), parent.width - themeBtn.width - Style.space(14))
              spacing: Style.space(3)

              Text {
                width: parent.width
                text: "Jorge Writing Voice"
                elide: Text.ElideRight
                color: root.pal.inkPrimary
                font.family: root.bar ? root.bar.fontFamily : Style.font.family
                font.pixelSize: Style.font.title
                font.bold: true
              }

              Text {
                width: parent.width
                text: root.subtitleStatus
                elide: Text.ElideRight
                color: root.pal.inkSecondary
                font.family: root.bar ? root.bar.fontFamily : Style.font.family
                font.pixelSize: Style.font.caption
              }
            }

            ActionBtn {
              id: themeBtn
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              label: "Theme: " + ThemeTokens.modeLabel(root.themeMode)
              onTriggered: root.themeMode = ThemeTokens.nextMode(root.themeMode)
            }
          }

          // 1b. View Toggle (Capture vs Check vs History)
          Row {
            width: parent.width
            spacing: Style.space(8)

            ActionBtn {
              label: "Capture"
              selectedState: root.view === "capture"
              onTriggered: root.view = "capture"
            }

            ActionBtn {
              label: "Check"
              selectedState: root.view === "check"
              onTriggered: root.view = "check"
            }

            ActionBtn {
              label: "History" + (root.historyEntries.length > 0 ? " (" + root.historyEntries.length + ")" : "")
              selectedState: root.view === "history"
              onTriggered: {
                root.view = "history"
                root.refreshHistory()
              }
            }
          }

          // Capture View Wrapper (Sections 2-7)
          Column {
            visible: root.view === "capture"
            width: parent.width
            spacing: Style.space(12)

            // 2. Mode Switcher (My Raw Writing vs AI Draft -> My Edit)
            Row {
              width: parent.width
              spacing: Style.space(8)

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
              spacing: Style.space(6)

              Item {
                width: parent.width
                implicitHeight: Math.max(aiLabel.implicitHeight, pasteAiBtn.implicitHeight)

                Text {
                  id: aiLabel
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                  width: Math.max(Style.space(80), parent.width - pasteAiBtn.width - Style.space(10))
                  elide: Text.ElideRight
                  text: "Original AI Draft (before your edits)"
                  color: root.pal.inkSecondary
                  font.family: root.bar ? root.bar.fontFamily : Style.font.family
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }

                ActionBtn {
                  id: pasteAiBtn
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  label: "Paste AI Draft"
                  enabledState: !root.busy
                  onTriggered: root.pasteFromClipboard("ai")
                }
              }

              Rectangle {
                width: parent.width
                height: Style.space(84)
                radius: root.pal.radiusControl
                color: root.pal.bgSurface
                border.width: aiDraftInput.activeFocus ? 2 : 1
                border.color: aiDraftInput.activeFocus ? root.pal.accentPrimary : root.pal.divider

                QQC.ScrollView {
                  anchors.fill: parent
                  anchors.margins: Style.space(8)
                  clip: true

                  QQC.TextArea {
                    id: aiDraftInput
                    placeholderText: "Paste what the AI originally generated..."
                    placeholderTextColor: root.pal.inkMuted
                    color: root.pal.inkPrimary
                    wrapMode: TextEdit.Wrap
                    leftPadding: Style.space(2)
                    rightPadding: Style.space(2)
                    topPadding: Style.space(2)
                    bottomPadding: Style.space(2)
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
              spacing: Style.space(6)

              Item {
                width: parent.width
                implicitHeight: Math.max(sampleLabel.implicitHeight, sampleBtnRow.implicitHeight)

                Text {
                  id: sampleLabel
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                  width: Math.max(Style.space(80), parent.width - sampleBtnRow.width - Style.space(10))
                  elide: Text.ElideRight
                  text: {
                    var base = root.diffMode ? "My Final Version (rewritten)" : "My Writing Sample"
                    var trimmed = String(finalInput.text || "").trim()
                    if (trimmed.length === 0) return base
                    var n = trimmed.split(/\s+/).length
                    return base + " \u00b7 " + n + " words"
                  }
                  color: root.pal.inkSecondary
                  font.family: root.bar ? root.bar.fontFamily : Style.font.family
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }

                Row {
                  id: sampleBtnRow
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(6)

                  ActionBtn {
                    label: "Paste Clipboard"
                    enabledState: !root.busy
                    onTriggered: root.pasteFromClipboard("final")
                  }

                  ActionBtn {
                    label: "Clear"
                    enabledState: !root.busy && (finalInput.text.length > 0 || aiDraftInput.text.length > 0 || noteInput.text.length > 0)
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
                height: root.diffMode ? Style.space(108) : Style.space(138)
                radius: root.pal.radiusControl
                color: root.pal.bgSurface
                border.width: finalInput.activeFocus ? 2 : 1
                border.color: finalInput.activeFocus ? root.pal.accentPrimary : root.pal.divider

                QQC.ScrollView {
                  anchors.fill: parent
                  anchors.margins: Style.space(8)
                  clip: true

                  QQC.TextArea {
                    id: finalInput
                    placeholderText: "Paste an email, essay paragraph, talk excerpt, note, or poem you wrote... (Ctrl+Enter to submit)"
                    placeholderTextColor: root.pal.inkMuted
                    color: root.pal.inkPrimary
                    wrapMode: TextEdit.Wrap
                    leftPadding: Style.space(2)
                    rightPadding: Style.space(2)
                    topPadding: Style.space(2)
                    bottomPadding: Style.space(2)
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
              spacing: Style.space(6)

              Text {
                text: "Register"
                color: root.pal.inkSecondary
                font.family: root.bar ? root.bar.fontFamily : Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              Flow {
                width: parent.width
                spacing: Style.space(6)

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
              implicitHeight: Math.max(Style.space(34), noteInput.implicitHeight + Style.space(8))
              height: implicitHeight
              radius: root.pal.radiusControl
              color: root.pal.bgSurface
              border.width: noteInput.activeFocus ? 2 : 1
              border.color: noteInput.activeFocus ? root.pal.accentPrimary : root.pal.divider

              QQC.TextField {
                id: noteInput
                anchors.fill: parent
                leftPadding: Style.space(10)
                rightPadding: Style.space(10)
                topPadding: Style.space(6)
                bottomPadding: Style.space(6)
                verticalAlignment: TextInput.AlignVCenter
                placeholderText: "Optional context note (e.g. ENG301 essay, recruiter email)"
                placeholderTextColor: root.pal.inkMuted
                color: root.pal.inkPrimary
                font.family: root.bar ? root.bar.fontFamily : Style.font.family
                font.pixelSize: Style.font.bodySmall
                background: null
                onAccepted: root.submitSample()
              }
            }

            // 7. Action Buttons Row
            Flow {
              width: parent.width
              spacing: Style.space(8)

              ActionBtn {
                label: root.busy ? "Processing\u2026" : "Learn & Sync"
                primary: true
                enabledState: !root.busy
                onTriggered: root.submitSample()
              }

              ActionBtn {
                label: "Consolidate"
                enabledState: !root.busy && root.hasSamples
                onTriggered: root.runConsolidate()
              }

              ActionBtn {
                label: root.unpushedCommits > 0 ? "Sync Pending" : "Sync Git"
                selectedState: root.unpushedCommits > 0
                enabledState: !root.busy
                onTriggered: root.runGitSync()
              }
            }
          }

          // Check Voice View (0-token local lint)
          Column {
            visible: root.view === "check"
            width: parent.width
            spacing: Style.space(12)

            Column {
              width: parent.width
              spacing: Style.space(6)

              Item {
                width: parent.width
                implicitHeight: Math.max(checkLabel.implicitHeight, checkBtnRow.implicitHeight)

                Text {
                  id: checkLabel
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                  width: Math.max(Style.space(80), parent.width - checkBtnRow.width - Style.space(10))
                  elide: Text.ElideRight
                  text: {
                    var base = "Draft to Check"
                    var trimmed = String(checkInput.text || "").trim()
                    if (trimmed.length === 0) return base
                    var n = trimmed.split(/\s+/).length
                    return base + " \u00b7 " + n + " words"
                  }
                  color: root.pal.inkSecondary
                  font.family: root.bar ? root.bar.fontFamily : Style.font.family
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }

                Row {
                  id: checkBtnRow
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(6)

                  ActionBtn {
                    label: "Paste Clipboard"
                    enabledState: !root.checkBusy
                    onTriggered: root.pasteFromClipboard("check")
                  }

                  ActionBtn {
                    label: "Clear"
                    enabledState: !root.checkBusy && (checkInput.text.length > 0 || checkTargetWordsInput.text.length > 0 || root.checkResult !== null)
                    onTriggered: {
                      checkInput.text = ""
                      checkTargetWordsInput.text = ""
                      root.checkResult = null
                    }
                  }
                }
              }

              Rectangle {
                width: parent.width
                height: Style.space(138)
                radius: root.pal.radiusControl
                color: root.pal.bgSurface
                border.width: checkInput.activeFocus ? 2 : 1
                border.color: checkInput.activeFocus ? root.pal.accentPrimary : root.pal.divider

                QQC.ScrollView {
                  anchors.fill: parent
                  anchors.margins: Style.space(8)
                  clip: true

                  QQC.TextArea {
                    id: checkInput
                    placeholderText: "Paste a Canvas discussion post, essay section, or email to lint locally... (Ctrl+Enter to check)"
                    placeholderTextColor: root.pal.inkMuted
                    color: root.pal.inkPrimary
                    wrapMode: TextEdit.Wrap
                    leftPadding: Style.space(2)
                    rightPadding: Style.space(2)
                    topPadding: Style.space(2)
                    bottomPadding: Style.space(2)
                    font.family: root.bar ? root.bar.fontFamily : Style.font.family
                    font.pixelSize: Style.font.bodySmall
                    background: null
                    Keys.onPressed: function(event) {
                      if ((event.modifiers & Qt.ControlModifier) &&
                          (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
                        event.accepted = true
                        root.runVoiceCheck()
                      }
                    }
                  }
                }
              }
            }

            Column {
              width: parent.width
              spacing: Style.space(6)

              Text {
                text: "Register"
                color: root.pal.inkSecondary
                font.family: root.bar ? root.bar.fontFamily : Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              Flow {
                width: parent.width
                spacing: Style.space(6)

                Repeater {
                  model: root.checkRegisterOptions
                  delegate: ActionBtn {
                    required property string modelData
                    label: modelData
                    selectedState: root.checkRegister === modelData
                    enabledState: !root.checkBusy
                    onTriggered: {
                      root.checkRegister = modelData
                      root.checkIgnoreQuotes = (modelData === "school" || modelData === "rushed")
                    }
                  }
                }
              }
            }

            Flow {
              width: parent.width
              spacing: Style.space(8)

              ActionBtn {
                label: "Ignore Quotes"
                selectedState: root.checkIgnoreQuotes
                enabledState: !root.checkBusy
                onTriggered: root.checkIgnoreQuotes = !root.checkIgnoreQuotes
              }

              Rectangle {
                width: Style.space(120)
                implicitHeight: Math.max(Style.space(30), checkTargetWordsInput.implicitHeight + Style.space(6))
                height: implicitHeight
                radius: root.pal.radiusControl
                color: root.pal.bgSurface
                border.width: checkTargetWordsInput.activeFocus ? 2 : 1
                border.color: checkTargetWordsInput.activeFocus ? root.pal.accentPrimary : root.pal.divider

                QQC.TextField {
                  id: checkTargetWordsInput
                  anchors.fill: parent
                  leftPadding: Style.space(8)
                  rightPadding: Style.space(8)
                  topPadding: Style.space(4)
                  bottomPadding: Style.space(4)
                  verticalAlignment: TextInput.AlignVCenter
                  placeholderText: "Target words"
                  placeholderTextColor: root.pal.inkMuted
                  color: root.pal.inkPrimary
                  font.family: root.bar ? root.bar.fontFamily : Style.font.family
                  font.pixelSize: Style.font.bodySmall
                  background: null
                  onAccepted: root.runVoiceCheck()
                }
              }

              ActionBtn {
                label: root.checkBusy ? "Checking\u2026" : "Check Voice"
                primary: true
                enabledState: !root.checkBusy
                onTriggered: root.runVoiceCheck()
              }
            }

            Rectangle {
              visible: root.checkResult !== null
              width: parent.width
              implicitHeight: checkResultCol.implicitHeight + Style.space(16)
              radius: root.pal.radiusControl
              color: root.pal.bgSurface
              border.width: 1
              border.color: (root.checkResult && !root.checkResult.passed) ? root.pal.accentRed : root.pal.accentGreen

              Column {
                id: checkResultCol
                x: Style.space(10)
                y: Style.space(8)
                width: parent.width - Style.space(20)
                spacing: Style.space(5)

                Text {
                  width: parent.width
                  text: {
                    if (!root.checkResult) return ""
                    var verdict = root.checkResult.passed ? "PASS" : "WARNINGS FOUND"
                    return verdict + " \u2022 " + String(root.checkResult.register || root.checkRegister)
                  }
                  color: (root.checkResult && !root.checkResult.passed) ? root.pal.accentRed : root.pal.accentGreen
                  font.family: root.bar ? root.bar.fontFamily : Style.font.family
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }

                Text {
                  width: parent.width
                  wrapMode: Text.WordWrap
                  text: {
                    var m = root.checkResult && root.checkResult.metrics
                    if (!m) return ""
                    return "Words: " + m.word_count
                      + " | Avg/Med: " + m.avg_sentence_words + "/" + m.median_sentence_words
                      + " | Contractions: " + m.contraction_count
                      + " | Em-dashes: " + m.em_dash_count
                  }
                  color: root.pal.inkSecondary
                  font.family: root.bar ? root.bar.fontFamily : Style.font.family
                  font.pixelSize: Style.font.caption
                }

                Repeater {
                  model: (root.checkResult && Array.isArray(root.checkResult.warnings)) ? root.checkResult.warnings : []
                  delegate: Text {
                    required property string modelData
                    width: checkResultCol.width
                    wrapMode: Text.WordWrap
                    text: "[!] " + modelData
                    color: root.pal.accentRed
                    font.family: root.bar ? root.bar.fontFamily : Style.font.family
                    font.pixelSize: Style.font.caption
                  }
                }

                Repeater {
                  model: (root.checkResult && Array.isArray(root.checkResult.notes)) ? root.checkResult.notes : []
                  delegate: Text {
                    required property string modelData
                    width: checkResultCol.width
                    wrapMode: Text.WordWrap
                    text: "[~] " + modelData
                    color: root.pal.inkSecondary
                    font.family: root.bar ? root.bar.fontFamily : Style.font.family
                    font.pixelSize: Style.font.caption
                  }
                }
              }
            }
          }

          // History View
          Column {
            visible: root.view === "history"
            width: parent.width
            spacing: Style.space(8)

            Item {
              width: parent.width
              implicitHeight: Math.max(historyHeaderText.implicitHeight, historyRefreshBtn.implicitHeight)

              Text {
                id: historyHeaderText
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "Recent activity"
                color: root.pal.inkSecondary
                font.family: root.bar ? root.bar.fontFamily : Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              ActionBtn {
                id: historyRefreshBtn
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                label: root.historyLoading ? "Refreshing\u2026" : "Refresh"
                enabledState: !root.historyLoading
                onTriggered: root.refreshHistory()
              }
            }

            Rectangle {
              width: parent.width
              height: Style.space(380)
              radius: root.pal.radiusControl
              color: root.pal.bgSurface
              border.width: 1
              border.color: root.pal.divider

              ListView {
                id: historyList
                visible: root.historyEntries.length > 0
                anchors.fill: parent
                anchors.margins: Style.space(6)
                clip: true
                spacing: Style.space(6)
                boundsBehavior: Flickable.StopAtBounds
                model: root.historyEntries
                QQC.ScrollBar.vertical: QQC.ScrollBar {}

                delegate: Rectangle {
                  id: historyCard
                  required property var modelData
                  property bool expanded: false

                  readonly property string entryKind: String((modelData && modelData.kind) || "repo")
                  readonly property string entryRegister: String((modelData && modelData.register) || "")
                  readonly property string entryModel: String((modelData && modelData.model) || "")
                  readonly property string entrySummary: String((modelData && modelData.summary) || "")
                  readonly property string entryNote: String((modelData && modelData.note) || "")
                  readonly property int entryWords: Number((modelData && modelData.word_count) || 0)
                  readonly property string entryWhen: String((modelData && modelData.when) || "")
                  readonly property string entryShort: String((modelData && modelData.short) || "")
                  readonly property bool entryPushed: Boolean(modelData && modelData.pushed)

                  width: ListView.view ? ListView.view.width : 0
                  implicitHeight: cardCol.implicitHeight + Style.space(16)
                  height: implicitHeight
                  radius: root.pal.radiusControl
                  color: root.pal.bgMuted
                  border.width: 1
                  border.color: root.pal.divider

                  Column {
                    id: cardCol
                    x: Style.space(8)
                    y: Style.space(8)
                    width: parent.width - Style.space(16)
                    spacing: Style.space(4)

                    Text {
                      width: parent.width
                      elide: Text.ElideRight
                      font.family: root.bar ? root.bar.fontFamily : Style.font.family
                      font.pixelSize: Style.font.caption
                      font.bold: true
                      color: {
                        if (historyCard.entryKind === "consolidate") return root.pal.accentSky
                        if (historyCard.entryKind === "ingest") return root.pal.accentPrimary
                        return root.pal.inkMuted
                      }
                      text: {
                        var badge = "REPO"
                        if (historyCard.entryKind === "consolidate") {
                          badge = "CONSOLIDATE" + (historyCard.entryModel ? " \u00b7 " + historyCard.entryModel : "")
                        } else if (historyCard.entryKind === "ingest") {
                          badge = (historyCard.entryRegister || "VOICE").toUpperCase()
                        }
                        if (historyCard.entryWords > 0) {
                          badge += " \u00b7 " + historyCard.entryWords + " words"
                        }
                        return badge
                      }
                    }

                    Text {
                      width: parent.width
                      text: historyCard.entrySummary
                      color: root.pal.inkPrimary
                      font.family: root.bar ? root.bar.fontFamily : Style.font.family
                      font.pixelSize: Style.font.bodySmall
                      wrapMode: Text.WordWrap
                      maximumLineCount: historyCard.expanded ? 50 : 2
                      elide: Text.ElideRight
                    }

                    Text {
                      visible: historyCard.entryNote.length > 0
                      width: parent.width
                      text: "Note: " + historyCard.entryNote
                      color: root.pal.inkSecondary
                      font.family: root.bar ? root.bar.fontFamily : Style.font.family
                      font.pixelSize: Style.font.caption
                      font.italic: true
                      wrapMode: Text.WordWrap
                      maximumLineCount: historyCard.expanded ? 12 : 1
                      elide: Text.ElideRight
                    }

                    Row {
                      width: parent.width
                      spacing: 0

                      Text {
                        text: historyCard.entryWhen + " \u2022 " + historyCard.entryShort + " \u2022 "
                        color: root.pal.inkMuted
                        font.family: root.bar ? root.bar.fontFamily : Style.font.family
                        font.pixelSize: Style.font.caption
                      }

                      Text {
                        text: historyCard.entryPushed ? "synced" : "local only"
                        color: historyCard.entryPushed ? root.pal.accentGreen : root.pal.warning
                        font.family: root.bar ? root.bar.fontFamily : Style.font.family
                        font.pixelSize: Style.font.caption
                        font.bold: true
                      }
                    }
                  }

                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: historyCard.expanded = !historyCard.expanded
                  }
                }
              }

              Text {
                visible: root.historyEntries.length === 0
                anchors.centerIn: parent
                width: parent.width - Style.space(32)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                color: root.pal.inkMuted
                font.family: root.bar ? root.bar.fontFamily : Style.font.family
                font.pixelSize: Style.font.bodySmall
                text: root.historyLoading
                  ? "Loading history\u2026"
                  : "No history yet \u2014 capture a sample to get started."
              }
            }
          }

          // 8. Status Banner Strip
          Rectangle {
            width: parent.width
            implicitHeight: statusText.implicitHeight + Style.space(14)
            radius: root.pal.radiusControl
            color: root.pal.bgMuted
            border.width: 1
            border.color: root.statusIsError ? root.pal.accentRed : root.pal.divider

            Text {
              id: statusText
              x: Style.space(10)
              y: Style.space(7)
              width: parent.width - Style.space(20)
              text: root.statusBanner
              wrapMode: Text.WordWrap
              lineHeight: 1.25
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
