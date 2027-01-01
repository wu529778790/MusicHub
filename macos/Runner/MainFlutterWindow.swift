import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    // 应用只有深色主题：窗口（标题栏/红绿灯按钮）固定深色外观，
    // 否则系统浅色模式下标题栏发白、与内容割裂；Flutter 侧 platformBrightness 也随之稳定为 dark。
    self.appearance = NSAppearance(named: .darkAqua)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
