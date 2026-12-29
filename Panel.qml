import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "io.github.omar-sv88.pangolin"
  ipcTarget: "io.github.omar-sv88.pangolin"

  property var status: Model.parseStatus("")
  property var account: Model.parseAccount("")
  property var resources: Model.parseResources("ok\n[]")
  property string notice: ""
  property int cursor: 0
  property bool cursorActive: false
  // Polls left at the fast rate after the user asks for a change.
  property int fastPolls: 0
  // "on" or "off" from the click until the tunnel gets there.
  property string pending: ""

  readonly property bool up: status.running && status.connected
  readonly property string stateText: strings.t(pending === "off" ? "disconnecting"
    : (pending === "on" ? "connecting" : (up ? "connected" : (status.running ? "connecting" : "disconnected"))))
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  // Every selectable row, in screen order.
  readonly property var rows: {
    var list = []
    // Plugins cannot install anything when added, so the panel offers it.
    if (!account.installed) return [{ index: 0, section: "", label: strings.t("action.install"), detail: "github.com/fosrl/cli", command: "sh " + quoted(localPath("install-cli.sh")) }]
    if (!account.loggedIn) list.push({ section: "", label: strings.t("action.login"), detail: "", command: "pangolin login" })
    // Disconnected, the panel is just its header.
    if (!status.running) {
      for (var m = 0; m < list.length; m++) list[m].index = m
      return list
    }
    for (var i = 0; i < status.sites.length; i++) {
      var s = status.sites[i]
      var how = !s.connected ? strings.t("site.down")
        : strings.t(s.local ? "site.local" : (s.relay ? "site.relay" : "site.direct")) + (s.rttMs > 0 ? " · " + Commons.I18n.formatNumber(s.rttMs) + " ms" : "")
      var ip = resources.addresses[s.id] || s.address
      list.push({ section: strings.t("section.sites"), label: s.name, detail: ip ? ip + " · " + how : how, copy: ip || s.name })
    }
    // Private resources first, then public.
    for (var k = 0; k < 2; k++) {
      for (var j = 0; j < resources.items.length; j++) {
        var r = resources.items[j]
        if (r.isPublic !== (k === 1)) continue
        list.push({ section: strings.t(r.isPublic ? "section.public" : "section.private"), label: r.name,
          detail: r.url ? r.url.replace(/^https?:\/\//, "") : r.copy, copy: r.copy, url: r.url })
      }
    }
    if (account.loggedIn) {
      list.push({ section: "—", label: strings.t("action.org"), detail: "", command: "pangolin select org" })
      list.push({ section: "—", label: strings.t("action.exit"), detail: "", command: "pangolin select exit-node" })
    }
    for (var n = 0; n < list.length; n++) list[n].index = n
    return list
  }
  // The "—" rows stay pinned under the scrolling list.
  readonly property var listRows: rows.filter(function(r) { return r.section !== "—" })
  readonly property var footerRows: rows.filter(function(r) { return r.section === "—" })

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function localPath(name) {
    return decodeURIComponent(Qt.resolvedUrl(name).toString().replace(/^file:\/\//, ""))
  }

  // For the one path that goes through a shell.
  function quoted(text) {
    return "'" + text.replace(/'/g, "'\\''") + "'"
  }

  // Kills a helper and its children if it has not finished in time.
  function deadline(seconds) {
    return ["timeout", "--kill-after=2", String(seconds)]
  }

  function refresh() {
    if (!statusProcess.running) statusProcess.running = true
    if (!accountProcess.running) accountProcess.running = true
  }

  function terminal(command) {
    root.fastPolls = 60
    root.close()
    Quickshell.execDetached(["omarchy-launch-floating-terminal-with-presentation", command])
  }

  function toggleTunnel() {
    if (!account.installed || pending !== "") return
    if (status.running) {
      root.notice = ""
      root.pending = "off"
      root.fastPolls = 30
      if (!exitProcess.running) {
        exitProcess.command = ["curl", "-sf", "--max-time", "5", "-X", "POST", "--unix-socket", status.socket, "http://localhost/exit"]
        exitProcess.running = true
      }
    } else if (!account.loggedIn) {
      terminal("pangolin login")
    } else if (account.service) {
      root.notice = ""
      root.pending = "on"
      root.fastPolls = 30
      if (!startProcess.running) startProcess.running = true
    } else {
      // Asks for the password once; from then on the service starts without it.
      terminal("sudo sh " + quoted(localPath("setup.sh")) + " && systemctl start pangolin-cli.service")
    }
  }

  function activate(row) {
    if (!row) return
    if (row.command) { terminal(row.command); return }
    if (row.url) {
      root.close()
      Quickshell.execDetached(["xdg-open", row.url])
      return
    }
    if (!row.copy) return
    Quickshell.execDetached(["wl-copy", "--", row.copy])
    root.notice = strings.t("copied").arg(row.copy)
  }

  onOpenedChanged: {
    if (!opened) return
    notice = ""
    cursor = 0
    cursorActive = false
    refresh()
    if (account.loggedIn && !resourceProcess.running) resourceProcess.running = true
  }
  onStatusChanged: {
    if ((pending === "on" && up) || (pending === "off" && !status.running)) pending = ""
  }
  onRowsChanged: cursor = Math.max(0, Math.min(cursor, rows.length - 1))

  Component.onCompleted: refresh()

  Timer {
    running: true
    repeat: true
    interval: root.pending !== "" ? 1000 : (root.fastPolls > 0 ? 2000 : (root.opened ? 3000 : 10000))
    onTriggered: {
      if (root.fastPolls > 0) root.fastPolls--
      // Gave up waiting.
      if (root.fastPolls === 0 && root.pending !== "") {
        if (root.pending === "on") root.notice = strings.t("connectFailed")
        root.pending = ""
      }
      root.refresh()
    }
  }

  Process {
    id: statusProcess
    command: root.deadline(10).concat(["sh", "-c", "for s in \"$@\"; do out=$(curl -sf --max-time 3 --max-filesize 1048576 --unix-socket \"$s\" http://localhost/status) && { printf '%s\\n%s' \"$s\" \"$out\"; exit; }; done", "sh"]).concat(Model.SOCKETS)
    stdout: StdioCollector { onStreamFinished: root.status = Model.parseStatus(text) }
  }

  Process {
    id: accountProcess
    command: root.deadline(10).concat(["sh", root.localPath("account.sh")])
    stdout: StdioCollector { onStreamFinished: if (text !== "") root.account = Model.parseAccount(text) }
  }

  Process {
    id: resourceProcess
    command: root.deadline(40).concat(["sh", root.localPath("resources.sh")])
    stdout: StdioCollector { onStreamFinished: root.resources = Model.parseResources(text) }
  }

  Process {
    id: startProcess
    command: root.deadline(30).concat(["systemctl", "start", "--no-ask-password", "pangolin-cli.service"])
    onExited: function(code) {
      if (code !== 0) {
        root.pending = ""
        root.notice = strings.t("connectFailed")
      }
      root.refresh()
    }
  }

  Process {
    id: exitProcess
    onExited: function(code) {
      if (code !== 0) root.pending = ""
      root.refresh()
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    iconComponent: Component {
      Item {
        PangolinIcon {
          id: mark
          anchors.centerIn: parent
          iconSize: button.iconSize
          color: root.barForeground
          // The pulse multiplies the state's opacity: animating opacity itself
          // would overwrite the binding and leave the icon dimmed.
          property real pulse: 1
          opacity: (root.up ? 1.0 : 0.45) * pulse

          SequentialAnimation on pulse {
            running: root.pending !== "" && Style.duration(600) > 0
            loops: Animation.Infinite
            onRunningChanged: if (!running) mark.pulse = 1
            NumberAnimation { to: 0.3; duration: Style.duration(600); easing.type: Easing.InOutSine }
            NumberAnimation { to: 1.0; duration: Style.duration(600); easing.type: Easing.InOutSine }
          }
        }
      }
    }
    tooltipText: strings.t("tooltip").arg(root.stateText)
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.toggleTunnel()
      else if (mouseButton === Qt.MiddleButton) root.refresh()
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(560))

    content: PanelKeyCatcher {
      implicitHeight: header.implicitHeight
        + (column.implicitHeight > 0 ? column.implicitHeight + Style.space(6) : 0)
        + (footer.implicitHeight > 0 ? footer.implicitHeight + Style.space(6) : 0)
      anchors.fill: parent
      onMoveRequested: function(dx, dy) {
        if (!root.cursorActive) { root.cursorActive = true; return }
        root.cursor = Math.max(0, Math.min(root.rows.length - 1, root.cursor + dy))
      }
      onActivateRequested: if (root.cursorActive) root.activate(root.rows[root.cursor])
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        if (t === "t") root.toggleTunnel()
        else if (t === "r") { root.refresh(); if (!resourceProcess.running) resourceProcess.running = true }
      }

      Component {
        id: rowDelegate

        Column {
          id: entry
          required property var modelData
          readonly property int index: modelData.index
          readonly property bool startsSection: modelData.section !== "" && (index === 0 || root.rows[index - 1].section !== modelData.section)
          width: parent ? parent.width : 0
          spacing: Style.space(6)

          PanelSeparator { visible: entry.startsSection; foreground: root.foreground }
          PanelSectionHeader {
            visible: entry.startsSection && entry.modelData.section !== "—"
            text: entry.modelData.section
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          CursorSurface {
            id: row
            width: parent.width
            implicitHeight: label.implicitHeight + Style.spacing.rowPaddingX
            hasCursor: root.cursorActive && root.cursor === entry.index
            foreground: root.foreground
            onHasCursorChanged: {
              if (!hasCursor || entry.parent !== column) return
              var y = entry.y + row.y
              if (y < flick.contentY) flick.contentY = y
              else if (y + row.height > flick.contentY + flick.height) flick.contentY = y + row.height - flick.height
            }

            Text {
              id: label
              textFormat: Text.PlainText
              anchors.left: parent.left
              anchors.right: detail.left
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: Style.space(10)
              anchors.rightMargin: Style.space(8)
              text: entry.modelData.label
              elide: Text.ElideRight
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
            }
            Text {
              id: detail
              textFormat: Text.PlainText
              anchors.right: parent.right
              anchors.rightMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              text: entry.modelData.detail
              width: Math.min(implicitWidth, row.width * 0.6)
              elide: Text.ElideRight
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }
            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: { root.cursor = entry.index; root.cursorActive = true }
              onClicked: root.activate(entry.modelData)
            }
          }
        }
      }

      Column {
        id: header
        anchors.top: parent.top
        width: parent.width
        spacing: Style.space(6)

        PanelHero {
          id: hero
          width: parent.width
          title: root.up ? (root.status.org || "Pangolin") : "Pangolin"
          meta: !root.account.installed ? "" : (root.account.loggedIn || root.status.running ? root.stateText : strings.t("loggedOut"))
          foreground: root.foreground
          fontFamily: root.fontFamily
          iconOpacity: root.up ? 1.0 : 0.5
          iconComponent: Component {
            PangolinIcon {
              iconSize: Style.font.display
              color: root.foreground
            }
          }
          trailingControl: Component {
            Row {
              visible: root.account.installed
              spacing: Style.space(8)

              Spinner {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.pending !== ""
                running: visible
                size: Style.font.display * 0.8
                color: root.foreground
              }

              ToggleSwitch {
                anchors.verticalCenter: parent.verticalCenter
                checked: root.pending !== "" ? root.pending === "on" : root.status.running
                busy: root.pending !== ""
                // Looks and behaves disabled while the tunnel is changing.
                enabled: root.pending === ""
                opacity: enabled ? 1.0 : 0.4
                foreground: hero.foreground
                onToggled: root.toggleTunnel()
              }
            }
          }
        }

        Text {
          textFormat: Text.PlainText
          width: parent.width
          visible: text !== ""
          text: !root.account.installed ? strings.t("missing")
            : root.notice !== "" ? root.notice
            : !root.status.running ? ""
              : root.status.error !== "" ? root.status.error
            : root.resources.error !== "" ? strings.t("resourcesFailed").arg(root.resources.error)
            : root.status.socket === Model.SOCKETS[1] ? strings.t("foreign")
            : root.account.email
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.WordWrap
        }
      }

      Flickable {
        id: flick
        anchors.top: header.bottom
        anchors.topMargin: column.implicitHeight > 0 ? Style.space(6) : 0
        anchors.bottom: footer.top
        anchors.bottomMargin: footer.height > 0 ? Style.space(6) : 0
        width: parent.width
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: column
          width: flick.width
          spacing: Style.space(6)

          Repeater {
            model: root.listRows
            delegate: rowDelegate
          }
        }
      }

      Column {
        id: footer
        anchors.bottom: parent.bottom
        width: parent.width
        spacing: Style.space(6)

        Repeater {
          model: root.footerRows
          delegate: rowDelegate
        }
      }
    }
  }
}
