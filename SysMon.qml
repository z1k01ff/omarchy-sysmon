import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Fleet.js" as Fleet
import "Model.js" as Model

// CPU, RAM, video memory and disk space of this computer, and of the machines
// picked from ~/.ssh/config. Left click opens a panel with every machine and the
// details of one; right click opens btop. scripts/run.sh takes the readings.
Panel {
  id: root
  moduleName: "z1k01ff.sysmon"
  ipcTarget: "z1k01ff.sysmon"

  readonly property int historySize: 90
  readonly property int localSeconds: 2
  readonly property int remoteSeconds: 5

  // A machine is known by its ssh host; "" is this computer.
  readonly property string here: ""
  property var knownHosts: []
  readonly property var remotes: Model.chosen(setting("machines", []), knownHosts)
  readonly property var machines: [here].concat(remotes)
  property var views: ({})                       // machine → Model.reading()
  property var seen: ({})                        // machine → when it was last heard, ms
  property var histories: ({})
  property real now: Date.now()

  property bool leading: false                   // set by Fleet.js
  property string selected: here
  property bool choosing: false
  property var programs: Model.programs("", 1)

  readonly property var blank: Model.reading('{"cores":[],"load":[],"mem":{},"disk":{}}')
  readonly property var local: views[here] || blank
  readonly property var view: views[selected] || blank
  readonly property var history: histories[selected] || ({ cpu: [], ram: [], vram: [], busy: [] })

  readonly property color fg: Commons.Color.popups.text
  readonly property color dim: Util.alpha(fg, 0.6)
  readonly property color track: Util.alpha(fg, 0.12)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  // A monitor on its side has no room for the other machines' numbers.
  readonly property bool wide: Screen.width >= 1800
  readonly property bool roomy: Screen.width >= 1400 && remotes.length <= 3

  readonly property string cpuIcon: "󰻠"
  readonly property string ramIcon: "\uefc5"

  function tint(severity, normal) {
    return severity === 2 ? Commons.Color.urgent : (severity === 1 ? Commons.Color.warning : normal)
  }
  function level(metric, pct, normal) { return tint(Model.severity(metric, pct), normal) }
  // Every machine has a tint of its own, turned away from the theme's accent.
  function machineColor(machine) {
    const turns = [0, 0.22, 0.78, 0.36, 0.64, 0.5]
    const accent = Commons.Color.accent
    const hue = accent.hslHue < 0 ? 0.6 : accent.hslHue
    return Qt.hsla((hue + turns[Math.max(0, (machines || []).indexOf(machine)) % turns.length]) % 1,
      Math.max(0.45, accent.hslSaturation), accent.hslLightness, 1)
  }
  function num(value, decimals) { return Commons.I18n.formatNumber(value, decimals || 0) }
  function pct(value) { return num(value) + "%" }
  function gib(bytes) { return num(bytes / 1073741824, 1) }
  function gibWhole(bytes) { return num(Math.round(bytes / 1073741824)) }
  function rate(bytes) { return strings.t("mbps").arg(num(bytes / 1e6, 1)) }

  function title(machine) { return machine === here ? strings.t("thisMachine") : machine }
  function online(machine) { return !!views[machine] && now - seen[machine] < 25000 }
  function kindIcon(machine) {
    const known = views[machine]
    return !known || known.kind === "server" ? "󰒋" : (known.kind === "laptop" ? "󰌢" : "󰪫")
  }
  function tip(machine) {
    if (!online(machine)) return strings.t("tipOffline").arg(title(machine))
    const v = views[machine]
    const text = strings.t(v.gpu && v.gpu.own ? "tipVram" : "tip")
      .arg(title(machine)).arg(num(v.cpu)).arg(num(v.ram)).arg(num(v.space))
    return v.gpu && v.gpu.own ? text.arg(num(v.vram)) : text
  }

  function receive(machine, line) {
    const next = Model.reading(line)
    if (!next) return
    now = Date.now()
    views = Model.withKey(views, machine, next)
    seen = Model.withKey(seen, machine, now)
    histories = Model.withKey(histories, machine, Model.remember(histories[machine], next, historySize))
  }

  function select(machine) {
    if (selected === machine) return
    selected = machine
    programs = Model.programs("", 1)
    programsProc.running = false
    programsTimer.restart()
  }
  function step(by) {
    const at = machines.indexOf(selected) + by
    if (at >= 0 && at < machines.length) select(machines[at])
  }

  function setWatched(host, on) {
    const list = knownHosts.filter(h => h === host ? on : remotes.indexOf(h) >= 0)
    const entry = Model.withKey(settings || {}, "machines", list)
    entry.id = moduleName
    settings = entry
    if (bar && bar.shell && typeof bar.shell.updateEntryInline === "function")
      bar.shell.updateEntryInline(moduleName, entry)
  }

  onRemotesChanged: if (selected !== here && remotes.indexOf(selected) < 0) select(here)
  onOpenedChanged: {
    if (opened) hostsProc.running = true
    else { choosing = false; select(here) }
  }
  Component.onCompleted: Fleet.join(root)
  Component.onDestruction: Fleet.leave(root)

  // ---------- Readings ----------

  readonly property string runner: decodeURIComponent(String(Qt.resolvedUrl("scripts/run.sh")).replace("file://", ""))

  // One lasting process per machine; it is started again a while after it ends.
  Instantiator {
    model: root.leading ? root.machines : []
    delegate: QtObject {
      id: watcher
      required property string modelData
      property int wait: 5000
      property Process process: Process {
        running: true
        command: ["sh", root.runner, "watch", String(watcher.modelData === root.here ? root.localSeconds : root.remoteSeconds)]
          .concat(watcher.modelData === root.here ? [] : [watcher.modelData])
        stdout: SplitParser {
          onRead: function(line) {
            watcher.wait = 5000
            Fleet.publish(watcher.modelData, line)
          }
        }
        onExited: watcher.retry.start()
      }
      property Timer retry: Timer {
        interval: watcher.wait
        onTriggered: {
          watcher.wait = Math.min(60000, watcher.wait * 2)
          watcher.process.running = true
        }
      }
    }
  }

  Process {
    id: hostsProc
    running: true
    command: ["sh", root.runner.replace(/run\.sh$/, "hosts.sh")]
    stdout: StdioCollector {
      onStreamFinished: {
        const found = Model.hosts(text)
        if (found.join() !== root.knownHosts.join()) root.knownHosts = found
      }
    }
  }

  Process {
    id: programsProc
    property string machine: ""
    command: ["sh", root.runner, "programs", "-"].concat(machine === root.here ? [] : [machine])
    stdout: StdioCollector {
      onStreamFinished: if (programsProc.machine === root.selected && text !== "")
        root.programs = Model.programs(text, root.view.cores.length)
    }
  }
  Timer {
    id: programsTimer
    interval: root.selected === root.here ? 2500 : 5000
    running: root.opened
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      if (programsProc.running) return
      programsProc.machine = root.selected
      programsProc.running = true
    }
  }

  // Notices a machine that went quiet.
  Timer {
    interval: 5000
    running: root.remotes.length > 0
    repeat: true
    onTriggered: root.now = Date.now()
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ---------- Bar ----------

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: " "                                    // keeps the button visible; barRow paints the content
    labelVisible: false
    fixedWidth: vertical ? -1 : barRow.implicitWidth + scaledHorizontalMargin * 2
    fixedHeight: vertical ? barRow.implicitHeight + scaledVerticalPadding * 2 : -1
    horizontalMargin: root.wide ? 3 : 1
    tooltipText: root.opened ? "" : root.machines.map(root.tip).concat([strings.t("tipHint")]).join("\n")
    onPressed: function(b) {
      if (b === Qt.RightButton) {
        if (root.bar) root.bar.run("omarchy-launch-or-focus-tui btop")
      } else {
        root.toggle()
      }
    }
  }

  TextMetrics {
    id: twoDigits
    text: "00%"
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
  }

  component Meter: Row {
    id: meter
    property string icon: ""
    property string label: ""
    property color color: root.barForeground
    property color iconColor: color
    spacing: Style.space(3)
    Text {
      text: meter.icon
      textFormat: Text.PlainText
      color: meter.iconColor
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
      renderType: Text.NativeRendering
      anchors.verticalCenter: parent.verticalCenter
    }
    Text {
      visible: text !== ""
      // Room for two digits, so the neighbours hold still as the numbers change.
      width: Math.max(implicitWidth, twoDigits.advanceWidth)
      text: meter.label
      textFormat: Text.PlainText
      color: meter.color
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      renderType: Text.NativeRendering
      anchors.verticalCenter: parent.verticalCenter
    }
  }

  // One machine's stretch of the bar: its tint, and a line where it begins.
  component Segment: Rectangle {
    id: segment
    property string machine: ""
    default property alias meters: inner.data
    width: button.vertical ? button.width : inner.implicitWidth + Style.space(root.wide ? 14 : 8)
    height: button.vertical ? inner.implicitHeight + Style.space(12) : button.height
    color: Util.alpha(root.machineColor(machine), 0.16)
    Rectangle {
      width: button.vertical ? parent.width : 1
      height: button.vertical ? 1 : parent.height
      color: Util.alpha(root.machineColor(segment.machine), 0.7)
    }
    Grid {
      id: inner
      anchors.centerIn: parent
      columns: button.vertical ? 1 : 99
      spacing: Style.space(root.wide ? 8 : 5)
    }
  }

  Grid {
    id: barRow
    anchors.centerIn: button
    columns: button.vertical ? 1 : 99
    Segment {
      machine: root.here
      Meter { icon: root.cpuIcon; label: root.pct(root.local.cpu); color: root.level("cpu", root.local.cpu, root.barForeground) }
      Meter { icon: root.ramIcon; label: root.pct(root.local.ram); color: root.level("ram", root.local.ram, root.barForeground) }
      Meter {
        visible: root.local.gpu !== null
        icon: "󰢮"
        label: !root.local.gpu ? "" : (root.local.gpu.own ? root.pct(root.local.vram) : root.gib(root.local.gpu.used) + "G")
        color: root.local.gpu && root.local.gpu.own ? root.level("vram", root.local.vram, root.barForeground) : root.barForeground
      }
      Meter { icon: "󰋊"; label: root.pct(root.local.space); color: root.level("space", root.local.space, root.barForeground) }
    }

    // The other machines: CPU and RAM, and the icon takes the color of whatever is worst.
    Repeater {
      model: root.remotes
      delegate: Segment {
        id: remote
        required property string modelData
        readonly property bool up: root.online(modelData)
        readonly property var shown: root.views[modelData] || root.blank
        machine: modelData
        Meter {
          icon: root.kindIcon(remote.modelData)
          iconColor: remote.up ? root.tint(Model.worst(remote.shown), root.barForeground) : Util.alpha(root.barForeground, 0.35)
        }
        Meter {
          visible: root.roomy && remote.up && !button.vertical
          icon: root.cpuIcon
          label: root.pct(remote.shown.cpu)
          color: root.level("cpu", remote.shown.cpu, root.barForeground)
        }
        Meter {
          visible: root.roomy && remote.up && !button.vertical
          icon: root.ramIcon
          label: root.pct(remote.shown.ram)
          color: root.level("ram", remote.shown.ram, root.barForeground)
        }
      }
    }
  }
  Rectangle {
    visible: !button.vertical
    anchors.left: barRow.right
    width: 1
    height: button.height
    color: Util.alpha(root.machineColor(root.machines[root.machines.length - 1]), 0.7)
  }

  // ---------- Panel ----------

  component Caption: Text {
    color: root.dim
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
    font.bold: true
    font.letterSpacing: 1
    textFormat: Text.PlainText
    elide: Text.ElideRight
  }

  component Value: Text {
    color: root.fg
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
    textFormat: Text.PlainText
    elide: Text.ElideRight
  }

  component Header: Item {
    id: header
    property string title: ""
    property string detail: ""
    property string figure: ""
    property color figureColor: root.fg
    width: parent ? parent.width : 0
    implicitHeight: Math.max(names.implicitHeight, big.implicitHeight)
    Column {
      id: names
      anchors.left: parent.left
      anchors.right: big.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(2)
      Caption { width: parent.width; text: header.title }
      Value { width: parent.width; text: header.detail }
    }
    Text {
      id: big
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      text: header.figure
      textFormat: Text.PlainText
      color: header.figureColor
      font.family: root.fontFamily
      font.pixelSize: Style.font.display
      font.bold: true
    }
  }

  component Graph: Canvas {
    property var values: []
    property color lineColor: Commons.Color.accent
    width: parent ? parent.width : 0
    height: Style.space(34)
    onValuesChanged: requestPaint()
    onLineColorChanged: requestPaint()
    onWidthChanged: requestPaint()
    onPaint: {
      const ctx = getContext("2d")
      ctx.reset()
      ctx.fillStyle = root.track
      ctx.fillRect(0, 0, width, height)
      if (values.length < 2) return
      const step = width / (root.historySize - 1)
      const x0 = width - (values.length - 1) * step
      const y = v => height - Math.min(100, Math.max(0, v)) / 100 * (height - 2) - 1
      ctx.beginPath()
      ctx.moveTo(x0, y(values[0]))
      for (let i = 1; i < values.length; i++) ctx.lineTo(x0 + i * step, y(values[i]))
      ctx.strokeStyle = lineColor
      ctx.lineWidth = 1.5
      ctx.stroke()
      ctx.lineTo(width, height)
      ctx.lineTo(x0, height)
      ctx.closePath()
      ctx.fillStyle = Util.alpha(lineColor, 0.22)
      ctx.fill()
    }
  }

  component Programs: Column {
    id: programs
    property string title: ""
    property var rows: []
    property bool memory: false
    spacing: Style.space(3)
    Caption { width: parent.width; text: programs.title }
    Repeater {
      model: programs.rows
      delegate: Item {
        id: program
        required property var modelData
        width: programs.width
        implicitHeight: name.implicitHeight
        Value {
          id: name
          anchors.left: parent.left
          anchors.right: amount.left
          anchors.rightMargin: Style.space(6)
          text: program.modelData.name + (program.modelData.count > 1 ? " ×" + program.modelData.count : "")
        }
        Value {
          id: amount
          anchors.right: parent.right
          color: root.dim
          text: programs.memory ? strings.t("gb").arg(root.gib(program.modelData.value))
            : root.num(program.modelData.value, 1) + "%"
        }
      }
    }
  }

  // A number over a thin bar, in the table of machines.
  component Cell: Item {
    id: cell
    property string metric: ""
    property int amount: 0
    property bool known: true
    width: root.cellWidth
    height: parent ? parent.height : 0
    Value {
      id: cellText
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.top: parent.top
      anchors.topMargin: Style.space(4)
      text: cell.known ? root.pct(cell.amount) : "–"
      color: cell.known ? root.level(cell.metric, cell.amount, root.fg) : root.dim
    }
    Rectangle {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.leftMargin: Style.space(5)
      anchors.rightMargin: Style.space(5)
      anchors.top: cellText.bottom
      anchors.topMargin: Style.space(2)
      height: Style.space(3)
      color: root.track
      Rectangle {
        height: parent.height
        width: cell.known ? parent.width * cell.amount / 100 : 0
        color: root.level(cell.metric, cell.amount, Commons.Color.accent)
        Behavior on width { NumberAnimation { duration: Style.duration(250); easing.type: Easing.OutCubic } }
      }
    }
  }
  readonly property real cellWidth: Style.space(62)

  // A block of the details, on the selected machine's tint and under a line of it.
  component Section: Rectangle {
    property bool shaded: false
    default property alias content: sectionColumn.data
    width: parent ? parent.width : 0
    height: sectionColumn.implicitHeight + Style.space(14)
    color: Util.alpha(root.machineColor(root.selected), shaded ? 0.13 : 0.05)
    Rectangle {
      width: parent.width
      height: 1
      color: Util.alpha(root.machineColor(root.selected), 0.6)
    }
    Column {
      id: sectionColumn
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.margins: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(6)
    }
  }


  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(460))
    contentHeight: panel.fittedContentHeight(column.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onMoveRequested: function(dx, dy) { if (dy !== 0) root.step(dy) }

      Flickable {
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        Column {
          id: column
          width: parent.width
          spacing: Style.space(8)

          // ----- Machines -----
          Item {
            width: parent.width
            height: chooseLabel.implicitHeight
            visible: root.knownHosts.length > 0 || root.remotes.length > 0
            Row {
              spacing: Style.space(10)
              Caption { text: strings.t("machines") }
              Caption {
                id: chooseLabel
                text: strings.t(root.choosing ? "done" : "choose")
                color: chooseArea.containsMouse ? root.fg : Commons.Color.accent
                font.bold: false
                font.letterSpacing: 0
                MouseArea {
                  id: chooseArea
                  anchors.fill: parent
                  anchors.margins: -Style.space(4)
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.choosing = !root.choosing
                }
              }
            }
            Row {
              anchors.right: parent.right
              visible: root.remotes.length > 0
              Repeater {
                model: ["colCpu", "colRam", "colVram", "colDisk"]
                delegate: Caption {
                  required property string modelData
                  width: root.cellWidth
                  horizontalAlignment: Text.AlignHCenter
                  text: strings.t(modelData)
                }
              }
            }
          }

          Column {
            width: parent.width
            visible: root.choosing
            spacing: Style.space(6)
            Value {
              width: parent.width
              wrapMode: Text.WordWrap
              color: root.dim
              text: strings.t("chooseHint")
            }
            Flow {
              width: parent.width
              spacing: Style.space(6)
              Repeater {
                model: root.knownHosts
                delegate: Button {
                  required property string modelData
                  text: modelData
                  bordered: true
                  selected: root.remotes.indexOf(modelData) >= 0
                  onClicked: root.setWatched(modelData, !selected)
                }
              }
            }
          }

          Column {
            width: parent.width
            visible: root.remotes.length > 0
            spacing: Style.space(2)
            Repeater {
              model: root.remotes.length > 0 ? root.machines : []
              delegate: Rectangle {
                id: machineRow
                required property string modelData
                readonly property bool up: root.online(modelData)
                readonly property var shown: root.views[modelData] || root.blank
                readonly property bool current: root.selected === modelData
                width: parent.width
                height: Style.space(30)
                radius: Style.cornerRadius
                color: Util.alpha(root.machineColor(modelData), current ? 0.28 : (rowArea.containsMouse ? 0.2 : 0.1))
                Rectangle {
                  width: Style.space(3)
                  height: parent.height
                  color: root.machineColor(machineRow.modelData)
                }
                MouseArea {
                  id: rowArea
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.select(machineRow.modelData)
                }
                Text {
                  id: machineIcon
                  anchors.left: parent.left
                  anchors.leftMargin: Style.space(12)
                  anchors.verticalCenter: parent.verticalCenter
                  text: root.kindIcon(machineRow.modelData)
                  textFormat: Text.PlainText
                  color: machineRow.up ? root.fg : root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.subtitle
                }
                Value {
                  anchors.left: machineIcon.right
                  anchors.leftMargin: Style.space(8)
                  anchors.right: cells.visible ? cells.left : quiet.left
                  anchors.verticalCenter: parent.verticalCenter
                  text: root.title(machineRow.modelData)
                  color: machineRow.up ? root.fg : root.dim
                  font.bold: machineRow.current
                }
                Value {
                  id: quiet
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  visible: !machineRow.up
                  color: root.dim
                  text: strings.t(root.views[machineRow.modelData] ? "offline" : "connecting")
                }
                Row {
                  id: cells
                  anchors.right: parent.right
                  height: parent.height
                  visible: machineRow.up
                  Cell { metric: "cpu"; amount: machineRow.shown.cpu }
                  Cell { metric: "ram"; amount: machineRow.shown.ram }
                  Cell { metric: "vram"; amount: machineRow.shown.vram; known: machineRow.shown.gpu !== null }
                  Cell { metric: "space"; amount: machineRow.shown.space }
                }
              }
            }
          }

          // ----- The selected machine -----
          Column {
            width: parent.width
            Section {
              Header {
                title: strings.t("cpu")
                detail: [strings.tn("threads", root.view.cores.length).arg(root.num(root.view.cores.length)),
                  strings.t("load").arg(root.view.load.map(l => root.num(l, 1)).join("  "))]
                  .concat(root.view.temp > 0 ? [root.view.temp + "°C"] : []).join(" · ")
                figure: root.pct(root.view.cpu)
                figureColor: root.level("cpu", root.view.cpu, root.fg)
              }
              Graph { values: root.history.cpu; lineColor: root.level("cpu", root.view.cpu, Commons.Color.accent) }
              Row {
                id: coreRow
                width: parent.width
                height: Style.space(16)
                spacing: root.view.cores.length > 32 ? 1 : Style.space(3)
                Repeater {
                  model: root.view.cores.length
                  delegate: Rectangle {
                    id: core
                    required property int index
                    readonly property int busy: root.view.cores[index] || 0
                    width: (coreRow.width - coreRow.spacing * (root.view.cores.length - 1)) / root.view.cores.length
                    height: coreRow.height
                    color: root.track
                    Rectangle {
                      anchors.bottom: parent.bottom
                      width: parent.width
                      height: Math.max(1, parent.height * core.busy / 100)
                      color: root.level("cpu", core.busy, Commons.Color.accent)
                      Behavior on height { NumberAnimation { duration: Style.duration(250); easing.type: Easing.OutCubic } }
                    }
                  }
                }
              }
            }
            Section {
              shaded: true
              Header {
                title: strings.t("ram")
                detail: strings.t("ofGb").arg(root.gib(root.view.mem.used)).arg(root.gib(root.view.mem.total))
                figure: root.pct(root.view.ram)
                figureColor: root.level("ram", root.view.ram, root.fg)
              }
              Graph { values: root.history.ram; lineColor: root.level("ram", root.view.ram, Commons.Color.accent) }
              Value {
                width: parent.width
                color: root.dim
                text: strings.t("cacheSwap").arg(root.gib(root.view.mem.cache)).arg(root.gib(root.view.mem.swapUsed)).arg(root.gib(root.view.mem.swapTotal))
              }
            }
            Section {
              visible: root.view.gpu !== null
              Column {
                width: parent.width
                spacing: Style.space(6)
                readonly property var gpu: root.view.gpu || ({ own: false, used: 0, total: 0, load: 0, temp: 0 })
                id: gpuSection
                Header {
                  title: strings.t(gpuSection.gpu.own ? "vram" : "vramShared")
                  detail: gpuSection.gpu.own
                    ? [strings.t("ofGb").arg(root.gib(gpuSection.gpu.used)).arg(root.gib(gpuSection.gpu.total)),
                       strings.t("gpuLoad").arg(root.num(gpuSection.gpu.load))]
                      .concat(gpuSection.gpu.temp > 0 ? [gpuSection.gpu.temp + "°C"] : []).join(" · ")
                    : strings.t("gb").arg(root.gib(gpuSection.gpu.used))
                  figure: root.pct(root.view.vram)
                  figureColor: root.level("vram", root.view.vram, root.fg)
                }
                Graph { values: root.history.vram; lineColor: root.level("vram", root.view.vram, Commons.Color.accent) }
                Value {
                  width: parent.width
                  visible: text !== ""
                  color: root.dim
                  text: root.programs.gpu.slice(0, 3).map(p => p.name + " " + root.gib(p.value)).join(" · ")
                }
              }
            }
            Section {
              shaded: true
              Header {
                title: strings.t("disk")
                detail: strings.t("ofGb").arg(root.gibWhole(root.view.disk.used)).arg(root.gibWhole(root.view.disk.total)) +
                  " · " + strings.t("diskFree").arg(root.gibWhole(root.view.disk.free))
                figure: root.pct(root.view.space)
                figureColor: root.level("space", root.view.space, root.fg)
              }
              Graph { values: root.history.busy }
              Value {
                width: parent.width
                color: root.dim
                text: strings.t("diskIo").arg(root.num(root.view.disk.busy)).arg(root.rate(root.view.disk.read)).arg(root.rate(root.view.disk.write))
              }
            }
            Section {
              Row {
                width: parent.width
                // Five rows from the start, so the card doesn't jump when they arrive.
                height: Style.space(118)
                spacing: Style.space(16)
                Programs {
                  width: (parent.width - parent.spacing) / 2
                  title: strings.t("topCpu")
                  rows: root.programs.cpu
                }
                Programs {
                  width: (parent.width - parent.spacing) / 2
                  title: strings.t("topRam")
                  rows: root.programs.mem
                  memory: true
                }
              }
            }
          }
        }
      }
    }
  }
}
