import UIKit

/// Startpunkt der App. Kein Storyboard, keine fremden Bibliotheken.
@main
final class AppStart: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        Dateien.aufraeumen()
        Tresor.nichtSichern()
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let c = UISceneConfiguration(name: "Haupt", sessionRole: connectingSceneSession.role)
        c.delegateClass = Fenster.self
        return c
    }

    // Keine Tastaturen von anderen Herstellern: Sie könnten mitlesen, was getippt wird.
    func application(_ application: UIApplication, shouldAllowExtensionPointIdentifier extensionPointIdentifier: UIApplication.ExtensionPointIdentifier) -> Bool {
        return extensionPointIdentifier != .keyboard
    }
}

final class Fenster: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var deckel: UIView?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let s = scene as? UIWindowScene else { return }
        let w = UIWindow(windowScene: s)
        w.backgroundColor = .black
        w.rootViewController = Haupt()
        w.makeKeyAndVisible()
        window = w
    }

    // Vorschau im App-Umschalter verdecken. Das iPhone macht dieses Bild, sobald die App in den Hintergrund geht.
    func sceneWillResignActive(_ scene: UIScene) {
        guard let w = window, deckel == nil else { return }
        let v = UIView(frame: w.bounds)
        v.backgroundColor = .black
        v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        let bild = UIImageView(image: UIImage(systemName: "lock.fill"))
        bild.tintColor = UIColor(red: 48 / 255, green: 209 / 255, blue: 88 / 255, alpha: 1)
        bild.contentMode = .scaleAspectFit
        bild.frame = CGRect(x: 0, y: 0, width: 56, height: 56)
        bild.center = CGPoint(x: v.bounds.midX, y: v.bounds.midY)
        bild.autoresizingMask = [.flexibleTopMargin, .flexibleBottomMargin, .flexibleLeftMargin, .flexibleRightMargin]
        v.addSubview(bild)
        w.addSubview(v)
        deckel = v
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        deckel?.removeFromSuperview()
        deckel = nil
    }
}
