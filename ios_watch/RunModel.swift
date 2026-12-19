import Foundation
import CoreLocation
import HealthKit
import WatchConnectivity
import WatchKit
import SwiftUI

struct Parcours: Identifiable { let id: String; let name: String; let km: Double; let pts: [CLLocationCoordinate2D]; let turns: [(CLLocationCoordinate2D, Bool)] }
struct Chemin: Identifiable { let id = UUID(); let kind: String; let pts: [CLLocationCoordinate2D] }

final class RunModel: NSObject, ObservableObject, WCSessionDelegate, CLLocationManagerDelegate, HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {
  static let shared = RunModel()
  @Published var parcours: [Parcours] = []
  @Published var route: [CLLocationCoordinate2D] = []
  @Published var turns: [(CLLocationCoordinate2D, Bool)] = []
  @Published var chemins: [Chemin] = []
  @Published var title = ""
  @Published var running = false
  @Published var fromPhone = false
  @Published var km = 0.0
  @Published var sec = 0
  @Published var pace = ""
  @Published var bpm = 0
  @Published var turnText = ""
  @Published var turnLeft = true
  @Published var turnDist = 0.0
  @Published var bg = ""
  @Published var bgv = 0
  @Published var bga = ""
  @Published var low = false
  @Published var trail: [CLLocationCoordinate2D] = []
  @Published var coord: CLLocationCoordinate2D?
  @Published var speed = 0.0
  @Published var fix = 0
  let store = HKHealthStore()
  let loc = CLLocationManager()
  var session: HKWorkoutSession?
  var routeBuilder: HKWorkoutRouteBuilder?
  var builder: HKLiveWorkoutBuilder?
  var last: CLLocation?
  var t0 = Date()
  var timer: Timer?
  var turnIdx = 0
  var bpms: [Double] = []

  override init() {
    super.init()
    if WCSession.isSupported() { WCSession.default.delegate = self; WCSession.default.activate() }
    loc.delegate = self
    loc.desiredAccuracy = kCLLocationAccuracyBestForNavigation
    loc.activityType = .fitness
    loc.distanceFilter = kCLDistanceFilterNone
  }

  /// Glycémie en g/L (la phone envoie des mg/dL)
  var bgText: String {
    if bgv > 0 { return String(format: "%.2f", Double(bgv) / 100).replacingOccurrences(of: ".", with: ",") + " g/L" + (bga.isEmpty ? "" : " " + bga) }
    return bg
  }

  // MARK: phone -> montre
  func session(_ s: WCSession, activationDidCompleteWith st: WCSessionActivationState, error: Error?) {
    DispatchQueue.main.async { self.apply(s.receivedApplicationContext) }
  }
  func session(_ s: WCSession, didReceiveApplicationContext c: [String: Any]) { DispatchQueue.main.async { self.apply(c) } }
  func session(_ s: WCSession, didReceiveMessage m: [String: Any]) { DispatchQueue.main.async { self.apply(m) } }
  func session(_ s: WCSession, didReceiveUserInfo u: [String: Any]) { DispatchQueue.main.async { self.apply(u) } }

  static func coords(_ a: Any?) -> [CLLocationCoordinate2D] {
    (a as? [[Double]] ?? []).compactMap { $0.count >= 2 ? CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) : nil }
  }
  static func turnsOf(_ a: Any?) -> [(CLLocationCoordinate2D, Bool)] {
    (a as? [[Double]] ?? []).compactMap { $0.count >= 3 ? (CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]), $0[2] > 0) : nil }
  }

  func apply(_ c: [String: Any]) {
    if let list = c["parcours"] as? [[String: Any]] {
      parcours = list.map { Parcours(id: $0["id"] as? String ?? UUID().uuidString, name: $0["name"] as? String ?? "Parcours", km: $0["km"] as? Double ?? 0, pts: Self.coords($0["pts"]), turns: Self.turnsOf($0["turns"])) }
    }
    if let r = c["route"] { route = Self.coords(r); turns = Self.turnsOf(c["turns"]); turnIdx = 0; title = c["title"] as? String ?? "" }
    if let ch = c["chemins"] as? [[String: Any]] { chemins = ch.map { Chemin(kind: $0["k"] as? String ?? "path", pts: Self.coords($0["p"])) } }
    if c["type"] as? String == "live" {
      fromPhone = true
      if !running { start(fromPhone: true) }
      km = c["km"] as? Double ?? km
      sec = c["sec"] as? Int ?? sec
      pace = c["pace"] as? String ?? pace
      if let t = c["turn"] as? String { turnText = t; turnLeft = c["left"] as? Bool ?? true; turnDist = c["dist"] as? Double ?? 0 }
      bg = c["bg"] as? String ?? bg
      bgv = (c["bgv"] as? NSNumber)?.intValue ?? 0
      bga = c["bga"] as? String ?? ""
      let l = c["low"] as? Bool ?? false
      if l && !low { WKInterfaceDevice.current().play(.failure) }
      low = l
    }
    if c["type"] as? String == "bg" {
      bg = c["bg"] as? String ?? ""
      bgv = (c["bgv"] as? NSNumber)?.intValue ?? 0
      bga = c["bga"] as? String ?? ""
      let l = c["low"] as? Bool ?? false
      if l && !low { WKInterfaceDevice.current().play(.failure) }
      low = l
    }
    if c["type"] as? String == "turnNow" { WKInterfaceDevice.current().play(turnLeft ? .directionDown : .directionUp) }
    if c["type"] as? String == "stop" { stop(save: false) }
  }

  // MARK: course
  func choose(_ p: Parcours) { route = p.pts; turns = p.turns; title = p.name; turnIdx = 0; start(fromPhone: false) }

  func start(fromPhone phone: Bool) {
    guard !running else { return }
    fromPhone = phone; running = true; coord = nil; km = 0; sec = 0; bpm = 0; bpms = []; last = nil; t0 = Date(); trail = []; pace = ""
    let types: Set<HKObjectType> = [HKQuantityType(.heartRate), HKQuantityType(.distanceWalkingRunning), HKObjectType.workoutType()]
    let share: Set<HKSampleType> = [HKObjectType.workoutType(), HKSeriesType.workoutRoute()]
    // on ne redemande l'autorisation Santé que si elle n'a jamais été donnée
    store.getRequestStatusForAuthorization(toShare: share, read: types) { status, _ in
      if status == .shouldRequest {
        self.store.requestAuthorization(toShare: share, read: types) { _, _ in
          DispatchQueue.main.async { self.beginWorkout() }
        }
      } else {
        DispatchQueue.main.async { self.beginWorkout() }
      }
    }
    loc.requestWhenInUseAuthorization()
    loc.startUpdatingLocation()
    timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
      guard let s = self, !s.fromPhone else { return }
      s.sec = Int(Date().timeIntervalSince(s.t0))
      if s.sec % 30 == 1, WCSession.default.isReachable { WCSession.default.sendMessage(["type": "askBG"], replyHandler: nil) }
      if s.km >= 0.05 { let p = Double(s.sec) / s.km; s.pace = String(format: "%d'%02d\"", Int(p) / 60, Int(p) % 60) }
    }
  }

  func beginWorkout() {
    let cfg = HKWorkoutConfiguration(); cfg.activityType = .running; cfg.locationType = .outdoor
    guard let s = try? HKWorkoutSession(healthStore: store, configuration: cfg) else { return }
    let b = s.associatedWorkoutBuilder()
    b.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: cfg)
    s.delegate = self; b.delegate = self
    session = s; builder = b
    routeBuilder = HKWorkoutRouteBuilder(healthStore: store, device: nil)
    s.startActivity(with: Date())
    loc.startUpdatingLocation()
    b.beginCollection(withStart: Date()) { _, _ in }
  }

  func stop(save: Bool) {
    guard running else { return }
    running = false
    timer?.invalidate(); loc.stopUpdatingLocation()
    session?.end()
    builder?.endCollection(withEnd: Date()) { _, _ in self.builder?.finishWorkout { w, _ in if let w = w { self.routeBuilder?.finishRoute(with: w, metadata: nil) { _, _ in } } } }
    if save && !fromPhone && km > 0.2 {
      let avg = bpms.isEmpty ? 0 : Int(bpms.reduce(0, +) / Double(bpms.count))
      WCSession.default.transferUserInfo(["type": "done", "km": km, "sec": sec, "bpm": avg, "title": title])
    }
    if WCSession.default.isReachable { WCSession.default.sendMessage(["type": "watchStop"], replyHandler: nil) }
  }

  func locationManager(_ m: CLLocationManager, didUpdateLocations ls: [CLLocation]) {
    routeBuilder?.insertRouteData(ls) { _, _ in }
    guard let l = ls.last, l.horizontalAccuracy >= 0, l.horizontalAccuracy < 30, abs(l.timestamp.timeIntervalSinceNow) < 10 else { return }
    DispatchQueue.main.async {
      if !self.fromPhone, let p = self.last { self.km += l.distance(from: p) / 1000 }
      self.last = l
      // position affichée lissée (la carte glisse au lieu de sauter)
      if let c = self.coord { self.coord = CLLocationCoordinate2D(latitude: c.latitude + (l.coordinate.latitude - c.latitude) * 0.6, longitude: c.longitude + (l.coordinate.longitude - c.longitude) * 0.6) } else { self.coord = l.coordinate }
      self.speed = max(0, l.speed)
      self.trail.append(l.coordinate)
      if self.trail.count > 3000 { self.trail.removeFirst(500) }
      self.fix += 1
      if !self.fromPhone && self.km >= 0.05 { let p = Double(self.sec) / self.km; self.pace = String(format: "%d'%02d\"", Int(p) / 60, Int(p) % 60) }
      if !self.fromPhone { self.guide(l) }
    }
  }

  func guide(_ l: CLLocation) {
    guard turnIdx < turns.count else { turnText = route.isEmpty ? "" : "Tout droit"; return }
    let (c, left) = turns[turnIdx]
    let d = l.distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude))
    turnLeft = left; turnDist = d
    turnText = d < 25 ? "Tourne \(left ? "à gauche" : "à droite")" : "Dans \(Int(d / 10) * 10) m"
    if d < 15 { WKInterfaceDevice.current().play(left ? .directionDown : .directionUp); turnIdx += 1 }
  }

  // MARK: HealthKit
  func workoutSession(_ s: HKWorkoutSession, didChangeTo t: HKWorkoutSessionState, from f: HKWorkoutSessionState, date: Date) {}
  func workoutSession(_ s: HKWorkoutSession, didFailWithError e: Error) {}
  func workoutBuilderDidCollectEvent(_ b: HKLiveWorkoutBuilder) {}
  func workoutBuilder(_ b: HKLiveWorkoutBuilder, didCollectDataOf types: Set<HKSampleType>) {
    let t = HKQuantityType(.heartRate)
    guard types.contains(t), let v = b.statistics(for: t)?.mostRecentQuantity()?.doubleValue(for: HKUnit.count().unitDivided(by: .minute())) else { return }
    DispatchQueue.main.async {
      self.bpm = Int(v); self.bpms.append(v)
      if WCSession.default.isReachable { WCSession.default.sendMessage(["type": "hr", "bpm": Int(v)], replyHandler: nil) }
    }
  }
}
