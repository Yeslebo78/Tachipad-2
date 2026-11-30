import UIKit

@UIApplicationMain
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        Theme.applyAppearance()
        SourceStore.shared.registerAuth()

        func nav(_ vc: UIViewController, _ title: String, _ icon: UIImage, large: Bool = true) -> UINavigationController {
            vc.title = title
            let n = UINavigationController(rootViewController: vc)
            n.navigationBar.prefersLargeTitles = large
            n.tabBarItem = UITabBarItem(title: title, image: icon, selectedImage: nil)
            return n
        }

        let tabs = UITabBarController()
        tabs.viewControllers = [
            nav(LibraryViewController(), "Bibliothèque", Icons.library),
            nav(SourcesViewController(), "Sources", Icons.browse),
            nav(HistoryViewController(), "Historique", Icons.history),
            nav(SettingsViewController(), "Réglages", Icons.settings)
        ]
        tabs.selectedIndex = Store.shared.library.isEmpty ? 1 : 0

        let w = UIWindow(frame: UIScreen.main.bounds)
        w.backgroundColor = Theme.background
        w.tintColor = Theme.accent
        w.rootViewController = tabs
        w.makeKeyAndVisible()
        window = w
        return true
    }
}
