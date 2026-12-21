import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "i18n/I18n.js" as I18n

BarWidget {
  id: root
  moduleName: "io.github.shidesheng.omarchy-airplay-xiaomitv"

  readonly property string ctlPath: String(Qt.resolvedUrl("bin/omarchy-airplay-run")).replace(/^file:\/\//, "")
  readonly property string runnerPath: ctlPath
  readonly property string localeName: Qt.locale().name

  property var receivers: []
  property string selectedName: ""
  property string selectedAddress: ""
  property string selectedDeviceId: ""
  property string selectedPort: ""
  property bool audioEnabled: false
  property bool pendingAudioRestart: false
  property bool receiverAvailable: false
  property bool pairingRequired: false
  property bool pairingPromptActive: false
  property string discoveryError: ""
  property string streamError: ""
  property string networkDescription: ""
  property string firewallError: ""
  property bool firewallManaged: false
  property string forgettingAddress: ""
  property bool deliberateStop: false
  property string queuedPairCode: ""
  property string pendingStartPairCode: ""
  property bool pendingStartAfterDiscovery: false
  property bool pairingAttemptInFlight: false

  readonly property bool mirroring: mirrorProcess.running
  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false

  // Omarchy 4.5 / 4.6+ supports left and right bars. A vertical bar exposes
  // root.vertical, root.barSize and root.fixedEdge through the BarWidget base;
  // use a square slot sized to the bar thickness there so the AirPlay glyph
  // stays centered, and keep the horizontal status slot on top/bottom bars.
  readonly property bool verticalBar: root.vertical
  readonly property real barSlotSize: root.vertical ? root.barSize : Style.bar.statusSlot
  readonly property bool firewallBusy: firewallAllowProcess.running || firewallSaveProcess.running
  readonly property string barEdge: root.fixedEdge

  readonly property var mirroredProperties: [
    "bar", "settings", "receivers", "selectedName", "selectedAddress",
    "selectedDeviceId", "selectedPort", "audioEnabled", "receiverAvailable", "pairingRequired", "pairingPromptActive", "discoveryError", "streamError", "mirroring",
    "networkDescription", "firewallError", "firewallManaged"
  ]

  function boolSetting(key, fallback) {
    var value = root.setting(key, fallback)
    if (typeof value === "boolean") return value
    return String(value).toLowerCase() === "true"
  }

  function t(key, values) { return I18n.t(root.localeName, key, values) }

  function notify(title, message) {
    Quickshell.execDetached(["omarchy-notification-send", "-g", "󰐨", title, message])
  }

  function injectPanel() {
    var target = panelLoader.item
    if (!target) return
    if ("anchorItem" in target) target.anchorItem = button
    if ("hostWidget" in target) target.hostWidget = root
    for (var i = 0; i < root.mirroredProperties.length; i++) {
      var name = root.mirroredProperties[i]
      if (name in target) target[name] = root[name]
    }
  }

  function open() {
    if (panelLoader.item) panelLoader.item.open()
    root.discover()
    root.refreshNetwork()
  }

  function close() {
    if (panelLoader.item) panelLoader.item.close()
  }

  function togglePanel() {
    if (root.opened) root.close()
    else root.open()
  }

  function discover() {
    if (discoverProcess.running) return
    root.discoveryError = ""
    discoverProcess.command = [root.ctlPath, "discover"]
    discoverProcess.running = true
    root.injectPanel()
  }

  function parseReceivers(text) {
    var found = []
    var lines = String(text).trim().split("\n")
    for (var i = 0; i < lines.length; i++) {
      if (lines[i] === "") continue
      var fields = lines[i].split("\t")
      if (fields.length >= 2) found.push({
        name: fields[0],
        address: fields[1],
        deviceId: fields[2] || "",
        paired: fields[3] === "1",
        port: fields[4] || ""
      })
    }
    return found
  }

  function selectReceiver(name, address, deviceId, port) {
    root.selectedName = name
    root.selectedAddress = address
    root.selectedDeviceId = deviceId || ""
    root.selectedPort = port ? String(port) : ""
    root.receiverAvailable = true
    root.pairingPromptActive = false
    for (var i = 0; i < root.receivers.length; i++) {
      if (root.receivers[i].address === address) root.pairingRequired = !root.receivers[i].paired
    }
    saveProcess.command = [root.ctlPath, "save", name, address, root.selectedDeviceId, root.selectedPort]
    saveProcess.running = true
    root.checkPairing()
    root.refreshFirewallState()
    root.injectPanel()
  }

  function refreshNetwork() {
    networkProcess.command = [root.ctlPath, "network"]
    networkProcess.running = true
  }

  function refreshFirewallState() {
    root.firewallManaged = false
    root.firewallError = ""
    if (root.selectedDeviceId === "") { root.injectPanel(); return }
    firewallLoadProcess.command = [root.ctlPath, "firewall-load", root.selectedDeviceId]
    firewallLoadProcess.running = true
  }

  function allowSelectedReceiver() {
    if (root.selectedDeviceId === "" || root.selectedAddress === "") return "no-receiver"
    if (root.firewallBusy) return "authorizing-firewall"
    root.firewallError = ""
    firewallAllowProcess.targetDeviceId = root.selectedDeviceId
    firewallAllowProcess.targetAddress = root.selectedAddress
    firewallAllowProcess.targetPortRange = String(root.setting("portRange", "60000-60010"))
    firewallAllowProcess.command = [root.runnerPath, "--timeout", "120", "--", "pkexec", "/usr/bin/ufw", "allow", "from", firewallAllowProcess.targetAddress,
      "to", "any", "port", firewallAllowProcess.targetPortRange.replace("-", ":"), "proto", "udp"]
    firewallAllowProcess.running = true
    root.injectPanel()
    return "authorizing-firewall"
  }

  function clearSelection() {
    if (root.mirroring) root.stop()
    root.selectedName = ""
    root.selectedAddress = ""
    root.selectedDeviceId = ""
    root.receiverAvailable = false
    root.pairingRequired = false
    root.pairingPromptActive = false
    clearProcess.command = [root.ctlPath, "clear"]
    clearProcess.running = true
    root.injectPanel()
  }

  function checkPairing() {
    if (root.selectedDeviceId === "") {
      root.pairingRequired = true
      root.injectPanel()
      return
    }
    pairingCheckProcess.command = [root.ctlPath, "paired", root.selectedDeviceId]
    pairingCheckProcess.running = true
  }

  function forgetReceiver(receiver) {
    if (!receiver || receiver.deviceId === "") {
      root.streamError = root.t("pairingCannotForget")
      root.injectPanel()
      return
    }
    if (root.mirroring && receiver.address === root.selectedAddress) root.stop()
    root.forgettingAddress = receiver.address
    pendingForgetReceiver = receiver
    firewallLookupForForgetProcess.command = [root.ctlPath, "firewall-load", receiver.deviceId]
    firewallLookupForForgetProcess.running = true
    if (receiver.address === root.selectedAddress) {
      root.pairingRequired = true
      root.pairingPromptActive = false
      root.injectPanel()
    }
  }

  function setReceiverPairing(address, paired) {
    var updated = []
    for (var i = 0; i < root.receivers.length; i++) {
      var receiver = root.receivers[i]
      updated.push({
        name: receiver.name,
        address: receiver.address,
        deviceId: receiver.deviceId,
        paired: receiver.address === address ? paired : receiver.paired,
        port: receiver.port
      })
    }
    root.receivers = updated
    if (root.selectedAddress === address) root.pairingRequired = !paired
    root.injectPanel()
  }

  function streamCommand(pairCode) {
    var executable = String(root.setting("doubletakePath", "doubletake"))
    var portRange = String(root.setting("portRange", "60000-60010"))
    var codec = String(root.setting("videoCodec", "h264"))
    var encoder = String(root.setting("hardwareEncoder", "auto"))
    var fps = Number(root.setting("fps", 30))
    var latency = Number(root.setting("targetLatencyMs", 180))
    if (!(executable === "doubletake" || /^\/[A-Za-z0-9._/-]*\/doubletake$/.test(executable))) return null
    if (!/^\d{1,5}-\d{1,5}$/.test(portRange) || ["h264", "hevc", "auto"].indexOf(codec) < 0 ||
        ["auto", "vaapi", "nvenc", "openh264", "none"].indexOf(encoder) < 0 || fps < 15 || fps > 60 || latency < 0 || latency > 1000) return null
    var command = ["env"]
    var vaapiDriver = String(root.setting("vaapiDriver", ""))
    if (vaapiDriver !== "") command.push("LIBVA_DRIVER_NAME=" + vaapiDriver)
    command.push(executable)
    command.push("-target", root.selectedAddress)
    // Receivers such as Xiaomi TVs advertise their AirPlay listener on a
    // non-default port; DoubleTake defaults to 7000 and would be refused.
    if (/^\d{1,5}$/.test(root.selectedPort) && Number(root.selectedPort) > 0 && Number(root.selectedPort) < 65536)
      command.push("-port", root.selectedPort)
    if (/^[0-9A-Fa-f:]{2,64}$/.test(root.selectedDeviceId)) command.push("-device-id", root.selectedDeviceId)
    command.push("-port-range", portRange, "-video-codec", codec, "-hwaccel", encoder, "-fps", String(fps), "-target-latency-ms", String(latency))
    if (!root.audioEnabled) command.push("-no-audio")
    // Do not pass the pairing code on argv: local process listings could expose it.
    // The runner reads it from stdin and forwards it via DOUBLETAKE_CODE.
    if (pairCode !== "") command.push("-pair")
    var runner = [root.runnerPath, "--timeout", "0"]
    if (pairCode !== "") runner.push("--pair-code-stdin")
    return runner.concat(["--"]).concat(command)
  }

  function launchStream(pairCode) {
    root.streamError = ""
    root.deliberateStop = false
    var cleanPairCode = String(pairCode || "")
    var command = root.streamCommand(cleanPairCode)
    if (command === null) { root.streamError = "Invalid DoubleTake settings"; root.injectPanel(); return "invalid-settings" }
    mirrorProcess.pendingPairCode = cleanPairCode
    mirrorProcess.command = command
    mirrorProcess.running = true
    root.notify(root.t("mirroringTitle"), root.t("connecting", { name: root.selectedName }))
    root.injectPanel()
    return "starting"
  }

  function start(pairCode) {
    if (root.mirroring) return "already-running"
    if (clearRestoreProcess.running) return "preparing-capture"
    if (root.selectedAddress === "") {
      root.open()
      return "no-receiver"
    }
    if (root.selectedPort === "") {
      // A saved target from an older version has no port. Discover it first so
      // the receiver's advertised port is used instead of DoubleTake's 7000.
      root.pendingStartPairCode = pairCode || ""
      root.pendingStartAfterDiscovery = true
      root.discover()
      return "discovering-port"
    }
    // Do not ask for a PIN before connecting: many receivers (for example
    // Xiaomi TVs) accept a direct connection. The PIN prompt is revealed only
    // if the connection attempt actually fails.
    if ((pairCode || "") === "") root.pairingPromptActive = false
    root.pendingStartPairCode = pairCode || ""
    if (root.boolSetting("alwaysPromptForCapture", true) && root.selectedDeviceId !== "") {
      clearRestoreProcess.command = [root.ctlPath, "clear-restore", root.selectedDeviceId]
      clearRestoreProcess.running = true
      return "preparing-capture"
    }
    return root.launchStream(root.pendingStartPairCode)
  }

  function stop(silent) {
    if (!root.mirroring) return "stopped"
    root.deliberateStop = true
    mirrorProcess.running = false
    if (!silent) root.notify(root.t("mirroringTitle"), root.t("stopped", { name: root.selectedName }))
    root.injectPanel()
    return "stopping"
  }

  function pair(code) {
    var clean = String(code).replace(/\s/g, "")
    if (!/^\d{4}$/.test(clean)) return "invalid-code"
    root.setReceiverPairing(root.selectedAddress, true)
    root.pairingPromptActive = false
    root.pairingAttemptInFlight = true
    pairingCompleteTimer.restart()
    if (root.mirroring) {
      root.queuedPairCode = clean
      root.stop(true)
      return "restarting-for-pairing"
    }
    return root.start(clean)
  }

  function toggleStream() {
    if (root.mirroring) return root.stop()
    return root.start("")
  }

  function toggleAudio() {
    root.audioEnabled = !root.audioEnabled
    audioSaveProcess.command = [root.ctlPath, "audio-save", root.audioEnabled ? "1" : "0"]
    audioSaveProcess.running = true
    // DoubleTake only reads -no-audio at startup, so restart an active
    // session to apply the change immediately. The capture selection was
    // already cleared for this session, so the portal picker reappears if it
    // is configured to.
    if (root.mirroring) {
      root.pendingAudioRestart = true
      root.stop(true)
    }
    root.injectPanel()
    return root.audioEnabled ? "audio-on" : "audio-off"
  }

  Component.onCompleted: {
    root.audioEnabled = root.boolSetting("audio", false)
    audioLoadProcess.command = [root.ctlPath, "audio-load"]
    audioLoadProcess.running = true
    loadProcess.command = [root.ctlPath, "load"]
    loadProcess.running = true
    root.discover()
    root.refreshNetwork()
  }

  Component.onDestruction: {
    loadProcess.running = false; networkProcess.running = false; firewallLoadProcess.running = false
    firewallAllowProcess.running = false; firewallLookupForForgetProcess.running = false; firewallRemoveProcess.running = false
    saveProcess.running = false; clearProcess.running = false; clearRestoreProcess.running = false
    pairingCheckProcess.running = false; forgetProcess.running = false; discoverProcess.running = false; mirrorProcess.running = false
    audioLoadProcess.running = false; audioSaveProcess.running = false
  }

  onBarChanged: root.injectPanel()
  onSettingsChanged: root.injectPanel()

  Process {
    id: loadProcess
    property string outText: ""
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: loadProcess.outText = text }
    onExited: function(code) {
      if (code === 0) {
        var fields = String(loadProcess.outText).trim().split("\t")
        if (fields.length >= 2) {
          root.selectedName = fields[0]
          root.selectedAddress = fields[1]
          root.selectedDeviceId = fields[2] || ""
          root.selectedPort = fields[3] || ""
          root.receiverAvailable = false
          root.checkPairing()
        }
      }
      loadProcess.outText = ""
      root.injectPanel()
    }
  }

  property var pendingForgetReceiver: null

  function finishForget() {
    if (!pendingForgetReceiver) return
    forgetProcess.command = [root.ctlPath, "forget", pendingForgetReceiver.deviceId]
    forgetProcess.running = true
    pendingForgetReceiver = null
  }

  Process {
    id: networkProcess
    property string outText: ""
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: networkProcess.outText = text }
    onExited: function(code) {
      if (code === 0) {
        var fields = String(networkProcess.outText).trim().split("\t")
        root.networkDescription = fields.length >= 4 && fields[3] !== ""
          ? (fields[0] + " · " + fields[3]) : ""
      } else root.networkDescription = ""
      networkProcess.outText = ""
      root.injectPanel()
    }
  }

  Process {
    id: firewallLoadProcess
    property string outText: ""
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: firewallLoadProcess.outText = text }
    onExited: function(code) {
      var fields = String(firewallLoadProcess.outText).trim().split("\t")
      root.firewallManaged = code === 0 && fields.length >= 3 && fields[1] === root.selectedAddress
      firewallLoadProcess.outText = ""
      root.injectPanel()
    }
  }

  Process {
    id: firewallAllowProcess
    property string errText: ""
    property string targetDeviceId: ""
    property string targetAddress: ""
    property string targetPortRange: ""
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: firewallAllowProcess.errText = text }
    onExited: function(code) {
      if (code === 0) {
        firewallSaveProcess.command = [root.ctlPath, "firewall-save", firewallAllowProcess.targetDeviceId, firewallAllowProcess.targetAddress,
          firewallAllowProcess.targetPortRange]
        firewallSaveProcess.running = true
        if (firewallAllowProcess.targetDeviceId === root.selectedDeviceId) root.firewallManaged = true
        root.notify(root.t("firewallAllowedTitle"), root.t("firewallAllowed", { address: firewallAllowProcess.targetAddress }))
      } else root.firewallError = root.t("firewallAllowFailed")
      firewallAllowProcess.errText = ""
      root.injectPanel()
    }
  }

  Process {
    id: firewallSaveProcess
    onExited: function(code) {
      if (code !== 0) root.firewallError = root.t("firewallAllowFailed")
      root.injectPanel()
    }
  }

  Process {
    id: firewallLookupForForgetProcess
    property string outText: ""
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: firewallLookupForForgetProcess.outText = text }
    onExited: function(code) {
      var fields = String(firewallLookupForForgetProcess.outText).trim().split("\t")
      firewallLookupForForgetProcess.outText = ""
      if (code !== 0 || fields.length < 3) { root.finishForget(); return }
      firewallRemoveProcess.command = [root.runnerPath, "--timeout", "120", "--", "pkexec", "/usr/bin/ufw", "--force", "delete", "allow", "from", fields[1],
        "to", "any", "port", String(fields[2]).replace("-", ":"), "proto", "udp"]
      firewallRemoveProcess.running = true
    }
  }

  Process {
    id: firewallRemoveProcess
    onExited: function(code) {
      if (code === 0 && pendingForgetReceiver) {
        if (pendingForgetReceiver.address === root.selectedAddress) root.firewallManaged = false
        firewallClearProcess.command = [root.ctlPath, "firewall-clear", pendingForgetReceiver.deviceId]
        firewallClearProcess.running = true
        root.finishForget()
      } else {
        root.firewallError = root.t("firewallRemoveFailed")
        pendingForgetReceiver = null
      }
      root.injectPanel()
    }
  }

  Process { id: firewallClearProcess }

  Timer {
    id: pairingCompleteTimer
    interval: 8000
    repeat: false
    onTriggered: {
      root.pairingAttemptInFlight = false
      root.discover()
    }
  }

  Process {
    id: saveProcess
    stderr: StdioCollector { waitForEnd: true }
  }

  Process {
    id: audioLoadProcess
    property string outText: ""
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: audioLoadProcess.outText = text }
    onExited: function(code) {
      var value = String(audioLoadProcess.outText).trim()
      if (code === 0 && (value === "0" || value === "1")) root.audioEnabled = value === "1"
      audioLoadProcess.outText = ""
      root.injectPanel()
    }
  }

  Process {
    id: audioSaveProcess
    stderr: StdioCollector { waitForEnd: true }
  }

  Process { id: clearProcess }

  Process {
    id: clearRestoreProcess
    property string errText: ""
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: clearRestoreProcess.errText = text }
    onExited: function(code) {
      if (code === 0) root.launchStream(root.pendingStartPairCode)
      else {
        root.streamError = String(clearRestoreProcess.errText).trim() || root.t("capturePreparationFailed")
        root.injectPanel()
      }
      clearRestoreProcess.errText = ""
    }
  }

  Process {
    id: pairingCheckProcess
    onExited: function(code) {
      root.pairingRequired = code !== 0
      root.injectPanel()
    }
  }

  Process {
    id: forgetProcess
    property string errText: ""
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: forgetProcess.errText = text }
    onExited: function(code) {
      if (code !== 0) root.streamError = String(forgetProcess.errText).trim() || root.t("pairingForgetFailed")
      else {
        if (root.forgettingAddress === root.selectedAddress) root.firewallManaged = false
        root.notify(root.t("pairingForgottenTitle"), root.t("pairingForgotten"))
        root.discover()
      }
      root.forgettingAddress = ""
      forgetProcess.errText = ""
      root.injectPanel()
    }
  }

  Process {
    id: discoverProcess
    property string outText: ""
    property string errText: ""
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: discoverProcess.outText = text }
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: discoverProcess.errText = text }
    onExited: function(code) {
      if (code === 0) {
        root.receivers = root.parseReceivers(discoverProcess.outText)
        for (var i = 0; i < root.receivers.length; i++) {
          if (root.receivers[i].address === root.selectedAddress && root.receivers[i].port !== "") {
            var portChanged = root.selectedPort !== root.receivers[i].port
            root.selectedPort = root.receivers[i].port
            if (portChanged && !saveProcess.running) {
              saveProcess.command = [root.ctlPath, "save", root.selectedName, root.selectedAddress, root.selectedDeviceId, root.selectedPort]
              saveProcess.running = true
            }
          }
        }
        root.receiverAvailable = root.selectedAddress !== "" && root.receivers.some(function(receiver) {
          return receiver.address === root.selectedAddress
        })
        root.discoveryError = root.receivers.length === 0 ? root.t("noReceivers") : ""
        if (root.pendingStartAfterDiscovery) {
          root.pendingStartAfterDiscovery = false
          var pendingCode = root.pendingStartPairCode
          root.pendingStartPairCode = ""
          if (root.selectedPort !== "") Qt.callLater(function() { root.start(pendingCode) })
          else {
            root.pairingPromptActive = true
            root.streamError = root.t("receiverPortUnknown")
            root.injectPanel()
          }
        }
      } else {
        root.receivers = []
        root.receiverAvailable = false
        root.discoveryError = String(discoverProcess.errText).trim() || root.t("discoveryFailed")
        root.pendingStartAfterDiscovery = false
        root.pendingStartPairCode = ""
      }
      discoverProcess.outText = ""
      discoverProcess.errText = ""
      root.injectPanel()
    }
  }

  Process {
    id: mirrorProcess
    property string errText: ""
    property string pendingPairCode: ""
    stdinEnabled: true
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: mirrorProcess.errText = text }
    onStarted: {
      if (mirrorProcess.pendingPairCode !== "") {
        write(mirrorProcess.pendingPairCode)
        mirrorProcess.pendingPairCode = ""
      }
      stdinEnabled = false
    }
    onExited: function(code) {
      var wasDeliberate = root.deliberateStop
      root.deliberateStop = false
      if (root.pendingAudioRestart) {
        root.pendingAudioRestart = false
        Qt.callLater(function() { root.launchStream("") })
      } else if (root.queuedPairCode !== "") {
        var codeToUse = root.queuedPairCode
        root.queuedPairCode = ""
        Qt.callLater(function() { root.start(codeToUse) })
      } else if (!wasDeliberate && code !== 0) {
        if (root.pairingAttemptInFlight) root.setReceiverPairing(root.selectedAddress, false)
        root.pairingAttemptInFlight = false
        pairingCompleteTimer.stop()
        root.pairingRequired = true
        root.pairingPromptActive = true
        var detail = String(mirrorProcess.errText).trim()
        if (detail !== "") {
          var detailLines = detail.split("\n")
          detail = detailLines[detailLines.length - 1].slice(0, 240)
        }
        root.streamError = root.t("connectionFailed", { code: code }) + (detail === "" ? "" : " " + root.t("connectionDetail", { detail: detail }))
        root.notify(root.t("connectionFailedTitle"), root.streamError)
      }
      mirrorProcess.errText = ""
      root.injectPanel()
    }
  }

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

  implicitWidth: root.verticalBar ? root.barSize : button.implicitWidth
  implicitHeight: root.verticalBar ? root.barSlotSize : button.implicitHeight

  IpcHandler {
    target: "io.github.shidesheng.omarchy-airplay-xiaomitv"
    function open(): void { root.open() }
    function close(): void { root.close() }
    function discover(): void { root.discover() }
    function select(name: string, address: string, deviceId: string): string {
      var port = ""
      for (var i = 0; i < root.receivers.length; i++) {
        if (root.receivers[i].address === address) port = root.receivers[i].port
      }
      root.selectReceiver(name, address, deviceId, port)
      return "selected " + name + " (" + address + ")"
    }
    function unselect(): void { root.clearSelection() }
    function start(): string { return root.start("") }
    function stop(): string { return root.stop() }
    function toggle(): string { return root.toggleStream() }
    function toggleAudio(): string { return root.toggleAudio() }
    function audio(): string { return root.audioEnabled ? "audio-on" : "audio-off" }
    function pair(code: string): string { return root.pair(code) }
    function status(): string {
      if (root.mirroring) return "mirroring " + root.selectedName + " (" + root.selectedAddress + ")"
      if (root.selectedAddress !== "") return "stopped; selected " + root.selectedName + " (" + root.selectedAddress + ")"
      return "stopped; no receiver selected"
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰐨"
    active: root.mirroring
    dimmed: !root.mirroring
    slotSize: root.barSlotSize
    fontSize: Style.font.icon
    tooltipText: root.mirroring
      ? root.t("tooltipMirroring", { name: root.selectedName })
      : root.t("tooltipChoose")
    onPressed: function(mouseButton) {
      root.togglePanel()
    }
  }
}
