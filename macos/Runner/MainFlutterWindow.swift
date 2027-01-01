import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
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

    super.awakeFromNib()
  }
}
