import Flutter
import UIKit

/// "Inspreken" bij lang drukken op het icoon (Info.plist, UIApplicationShortcutItems): de app open en
/// meteen luisteren.
class SceneDelegate: FlutterSceneDelegate {
  /// De app stond nog niet aan.
  override func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    if connectionOptions.shortcutItem?.type == Inspraak.snelkoppeling { Inspraak.vanBuiten() }
  }

  override func windowScene(
    _ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
    completionHandler: @escaping (Bool) -> Void
  ) {
    guard shortcutItem.type == Inspraak.snelkoppeling else {
      super.windowScene(windowScene, performActionFor: shortcutItem, completionHandler: completionHandler)
      return
    }
    Inspraak.vanBuiten()
    completionHandler(true)
  }
}
