import Cocoa
import FlutterMacOS

private final class TreadmillMenuBarController {
  private let statusItem: NSStatusItem
  private let channel: FlutterMethodChannel
  private weak var window: NSWindow?

  private let statusHeader = NSMenuItem(title: "Not connected", action: nil, keyEquivalent: "")
  private let startItem = NSMenuItem(title: "Start", action: #selector(onStart), keyEquivalent: "")
  private let pauseItem = NSMenuItem(title: "Pause", action: #selector(onPause), keyEquivalent: "")
  private let stopItem = NSMenuItem(title: "Stop", action: #selector(onStop), keyEquivalent: "")
  private let speedUpBig = NSMenuItem(title: "Speed +0.5", action: #selector(onSpeedUpBig), keyEquivalent: "")
  private let speedDownBig = NSMenuItem(title: "Speed −0.5", action: #selector(onSpeedDownBig), keyEquivalent: "")
  private let speedUpFine = NSMenuItem(title: "Speed +0.1", action: #selector(onSpeedUpFine), keyEquivalent: "")
  private let speedDownFine = NSMenuItem(title: "Speed −0.1", action: #selector(onSpeedDownFine), keyEquivalent: "")

  init(window: NSWindow, messenger: FlutterBinaryMessenger) {
    self.window = window
    self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    self.channel = FlutterMethodChannel(
      name: "treadmill_control/menubar",
      binaryMessenger: messenger
    )

    let menu = NSMenu()
    statusHeader.isEnabled = false
    menu.addItem(statusHeader)
    menu.addItem(.separator())

    for item in [startItem, pauseItem, stopItem, speedUpBig, speedDownBig, speedUpFine, speedDownFine] {
      item.target = self
      item.isEnabled = false
    }

    menu.addItem(startItem)
    menu.addItem(pauseItem)
    menu.addItem(stopItem)
    menu.addItem(.separator())
    menu.addItem(speedUpBig)
    menu.addItem(speedDownBig)
    menu.addItem(speedUpFine)
    menu.addItem(speedDownFine)
    menu.addItem(.separator())

    let openItem = NSMenuItem(
      title: "Open Treadmill Control",
      action: #selector(onOpenWindow),
      keyEquivalent: ""
    )
    openItem.target = self
    menu.addItem(openItem)

    statusItem.menu = menu
    applyIcon(titleSuffix: nil)

    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "updateState", let args = call.arguments as? [String: Any] else {
        result(FlutterMethodNotImplemented)
        return
      }
      DispatchQueue.main.async {
        self?.update(with: args)
      }
      result(nil)
    }
  }

  private func applyIcon(titleSuffix: String?) {
    guard let button = statusItem.button else { return }
    if #available(macOS 11.0, *),
       let img = NSImage(systemSymbolName: "figure.walk", accessibilityDescription: "Treadmill Control") {
      img.isTemplate = true
      button.image = img
      button.imagePosition = titleSuffix == nil ? .imageOnly : .imageLeft
      button.title = titleSuffix.map { " \($0)" } ?? ""
    } else {
      button.image = nil
      button.title = titleSuffix.map { "TC \($0)" } ?? "TC"
    }
  }

  private func update(with args: [String: Any]) {
    let connected = (args["connected"] as? Bool) ?? false
    let deviceName = (args["deviceName"] as? String) ?? ""
    let runStateLabel = (args["runStateLabel"] as? String) ?? "Idle"
    let isRunning = (args["isRunning"] as? Bool) ?? false
    let isPaused = (args["isPaused"] as? Bool) ?? false
    let speedLabel = (args["speedLabel"] as? String) ?? ""
    let elapsed = (args["elapsed"] as? String) ?? ""

    if connected {
      let name = deviceName.isEmpty ? "Treadmill" : deviceName
      statusHeader.title = "\(name) • \(runStateLabel)"
    } else {
      statusHeader.title = "Not connected"
    }

    startItem.title = isPaused ? "Resume" : "Start"
    startItem.isEnabled = connected && !isRunning
    pauseItem.isEnabled = connected && isRunning
    stopItem.isEnabled = connected
    speedUpBig.isEnabled = connected
    speedDownBig.isEnabled = connected
    speedUpFine.isEnabled = connected
    speedDownFine.isEnabled = connected

    if connected && (isRunning || isPaused) {
      let suffix = elapsed.isEmpty ? speedLabel : "\(speedLabel) • \(elapsed)"
      applyIcon(titleSuffix: suffix)
    } else {
      applyIcon(titleSuffix: nil)
    }
  }

  private func sendAction(_ name: String, value: Any? = nil) {
    var payload: [String: Any] = ["name": name]
    if let value = value {
      payload["value"] = value
    }
    channel.invokeMethod("action", arguments: payload)
  }

  @objc private func onStart() { sendAction("start") }
  @objc private func onPause() { sendAction("pause") }
  @objc private func onStop() { sendAction("stop") }
  @objc private func onSpeedUpBig() { sendAction("adjustSpeed", value: 0.5) }
  @objc private func onSpeedDownBig() { sendAction("adjustSpeed", value: -0.5) }
  @objc private func onSpeedUpFine() { sendAction("adjustSpeed", value: 0.1) }
  @objc private func onSpeedDownFine() { sendAction("adjustSpeed", value: -0.1) }

  @objc private func onOpenWindow() {
    NSApp.activate(ignoringOtherApps: true)
    window?.makeKeyAndOrderFront(nil)
  }
}

class MainFlutterWindow: NSWindow {
  private var menuBarController: TreadmillMenuBarController?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    self.title = "Treadmill Control"
    self.minSize = NSSize(width: 480, height: 600)

    let targetSize = NSSize(width: 1020, height: 720)
    var windowFrame = self.frame
    if windowFrame.width < targetSize.width || windowFrame.height < targetSize.height {
      windowFrame.size = targetSize
      self.setFrame(windowFrame, display: true)
      self.center()
    } else {
      self.setFrame(windowFrame, display: true)
    }

    RegisterGeneratedPlugins(registry: flutterViewController)
    self.menuBarController = TreadmillMenuBarController(
      window: self,
      messenger: flutterViewController.engine.binaryMessenger
    )

    super.awakeFromNib()
  }
}
