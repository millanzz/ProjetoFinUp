import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Mostra os lembretes de vencimento também com o app aberto.
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "FinUpAtalhos") {
      Atalhos.register(with: registrar)
    }
  }
}

/// "Nova despesa" e "Nova receita" ao segurar o ícone (itens no Info.plist).
/// O widget existe só no Android, então "podeFixar" responde não.
final class Atalhos: NSObject, FlutterPlugin, FlutterSceneLifeCycleDelegate {
  private let canal: FlutterMethodChannel

  /// Tocado com o app fechado: o app busca quando estiver pronto.
  private var pendente: String?

  private init(canal: FlutterMethodChannel) {
    self.canal = canal
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let canal = FlutterMethodChannel(
      name: "finup/atalhos", binaryMessenger: registrar.messenger())
    let atalhos = Atalhos(canal: canal)
    registrar.addMethodCallDelegate(atalhos, channel: canal)
    registrar.addSceneDelegate(atalhos)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "pendente":
      result(pendente)
      pendente = nil
    case "podeFixar", "fixar":
      result(false)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    pendente = connectionOptions?.shortcutItem?.type
    return pendente != nil
  }

  func windowScene(
    _ windowScene: UIWindowScene,
    performActionFor shortcutItem: UIApplicationShortcutItem,
    completionHandler: @escaping (Bool) -> Void
  ) -> Bool {
    canal.invokeMethod("abrir", arguments: shortcutItem.type)
    completionHandler(true)
    return true
  }
}
