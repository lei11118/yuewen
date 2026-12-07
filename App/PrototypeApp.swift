import SwiftUI

@main
public struct YuewenPrototypeApp: App {
    public init() {}

    public var body: some Scene {
        WindowGroup {
            if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
                Color.clear
            } else {
                PrototypeRootView()
            }
        }
    }
}
