// AppDelegate.swift -- the iOS app: a setup screen, then the game.

import SwiftUI
import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let w = UIWindow(windowScene: scene)
        w.rootViewController = UIHostingController(rootView: SetupView { [weak w] install in
            w?.rootViewController = GameViewController(install)
        })
        w.makeKeyAndVisible()
        window = w
    }

    func sceneWillResignActive(_ scene: UIScene) { GameRunner.willResignActive() }
    func sceneDidEnterBackground(_ scene: UIScene) { GameRunner.didEnterBackground() }
    func sceneDidBecomeActive(_ scene: UIScene) { GameRunner.didBecomeActive() }
}
