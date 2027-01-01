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

    let quitItem = NSMenuItem(
      title: "Quit Treadmill Control",
      action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: "q"
    )
    menu.addItem(quitItem)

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
    let canStart = (args["canStart"] as? Bool) ?? (connected && !((args["isRunning"] as? Bool) ?? false))
    let isRunning = (args["isRunning"] as? Bool) ?? false
    let isPaused = (args["isPaused"] as? Bool) ?? false
    let speedLabel = (args["speedLabel"] as? String) ?? ""
    let unitLabel = (args["unitLabel"] as? String) ?? "km/h"
    let elapsed = (args["elapsed"] as? String) ?? ""

    if connected {
      let name = deviceName.isEmpty ? "Treadmill" : deviceName
      statusHeader.title = "\(name) • \(runStateLabel)"
    } else {
      statusHeader.title = "Not connected"
    }

    speedUpBig.title = "Speed +0.5 \(unitLabel)"
    speedDownBig.title = "Speed −0.5 \(unitLabel)"
    speedUpFine.title = "Speed +0.1 \(unitLabel)"
    speedDownFine.title = "Speed −0.1 \(unitLabel)"

    startItem.title = isPaused ? "Resume" : "Start"
    startItem.isEnabled = canStart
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
    self.isReleasedWhenClosed = false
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

    let iconChannel = FlutterMethodChannel(
      name: "treadmill_control/app_icon",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    iconChannel.setMethodCallHandler { call, result in
      guard call.method == "setIconBytes",
            let typedData = call.arguments as? FlutterStandardTypedData,
            let sourceImage = NSImage(data: typedData.data) else {
        result(FlutterMethodNotImplemented)
        return
      }
      DispatchQueue.main.async {
        NSApp.applicationIconImage = MainFlutterWindow.makeDockSquircleIcon(from: sourceImage)
      }
      result(nil)
    }

    super.awakeFromNib()
  }

  private static func makeDockSquircleIcon(from source: NSImage) -> NSImage {
    let size: CGFloat = 512
    let inset = size * 0.09765625
    let inner = size - (inset * 2)
    let radius = inner * 0.225
    let rect = NSRect(x: inset, y: inset, width: inner, height: inner)

    let output = NSImage(size: NSSize(width: size, height: size))
    output.lockFocus()
    NSGraphicsContext.current?.imageInterpolation = .high

    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.36)
    shadow.shadowOffset = NSSize(width: 0, height: -size * 0.012)
    shadow.shadowBlurRadius = size * 0.025
    shadow.set()

    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    NSColor.black.setFill()
    path.fill()

    NSShadow().set()
    path.addClip()
    source.draw(
      in: rect,
      from: NSRect(origin: .zero, size: source.size),
      operation: .sourceOver,
      fraction: 1.0
    )

    output.unlockFocus()
    return output
  }
}
