import ActivityKit
import Foundation

/// Données de la « Sortie en direct » (écran verrouillé et Dynamic Island)
@available(iOS 16.1, *)
struct RunLiveAttributes: ActivityAttributes {
  public struct ContentState: Codable, Hashable {
    var km: Double
    var start: Date
    var seconds: Int
    var pace: String
    var paused: Bool
    var bpm: Int = 0
    var bg: String = ""
    var bga: String = ""
    var turn: String = ""
    var turnLeft: Bool = true
    var elev: Int = 0
  }
  var title: String
}
