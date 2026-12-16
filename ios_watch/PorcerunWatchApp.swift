import SwiftUI
import WatchKit
import HealthKit

class AppDelegate: NSObject, WKApplicationDelegate {
  func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
    RunModel.shared.start(fromPhone: true)
  }
}

@main
struct PorcerunWatchApp: App {
  @WKApplicationDelegateAdaptor(AppDelegate.self) var delegate
  @StateObject var m = RunModel.shared
  var body: some Scene {
    WindowGroup { RootView().environmentObject(m) }
  }
}
