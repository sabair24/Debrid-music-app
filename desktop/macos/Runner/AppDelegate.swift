import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  /// "Inspreken" in het menu van het icoon in het Dock: wat lang drukken op een gsm is.
  override func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
    let menu = NSMenu()
    let regel = NSMenuItem(title: "Inspreken", action: #selector(inspreken(_:)), keyEquivalent: "")
    regel.target = self
    menu.addItem(regel)
    return menu
  }

  @objc private func inspreken(_ sender: Any?) {
    NSApp.activate(ignoringOtherApps: true)
    mainFlutterWindow?.makeKeyAndOrderFront(nil)
    Inspraak.vanBuiten()
  }
}
