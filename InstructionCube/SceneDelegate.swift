import UIKit

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = RootTabController()
        window.backgroundColor = UIColor(red: 0.047, green: 0.059, blue: 0.090, alpha: 1)
        self.window = window
        window.makeKeyAndVisible()
    }
}
