import SwiftUI

@main
struct PocketCarRemoteApp: App {
    @StateObject private var relay = RelayClient()
    @StateObject private var parking = ParkingStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(relay)
                .environmentObject(parking)
                .preferredColorScheme(nil)
        }
    }
}
