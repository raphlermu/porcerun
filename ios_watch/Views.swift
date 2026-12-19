import SwiftUI
import MapKit

struct RootView: View {
  @EnvironmentObject var m: RunModel
  var body: some View {
    if m.running { RunView() } else { ListView() }
  }
}

struct ListView: View {
  @EnvironmentObject var m: RunModel
  var body: some View {
    NavigationStack {
      List {
        Button { m.route = []; m.turns = []; m.title = "Sortie libre"; m.start(fromPhone: false) } label: {
          Label("Courir maintenant", systemImage: "figure.run").foregroundStyle(.orange)
        }
        if m.parcours.isEmpty { Text("Ouvre Porce'run sur l'iPhone pour recevoir les parcours du village.").font(.footnote).foregroundStyle(.secondary) }
        ForEach(m.parcours) { p in
          Button { m.choose(p) } label: {
            VStack(alignment: .leading) { Text(p.name).bold(); Text(String(format: "%.1f km", p.km)).font(.footnote).foregroundStyle(.secondary) }
          }
        }
      }.navigationTitle("Porce'run")
    }
  }
}

/// Tracé lissé (coins arrondis) : deux passes de Chaikin
func smoothed(_ p: [CLLocationCoordinate2D]) -> [CLLocationCoordinate2D] {
  if p.count < 3 { return p }
  var a = p
  if a.count > 1500 {
    let step = Int((Double(a.count) / 1500).rounded(.up))
    a = stride(from: 0, to: a.count, by: step).map { a[$0] } + [a[a.count - 1]]
  }
  for _ in 0..<2 {
    var n: [CLLocationCoordinate2D] = [a[0]]
    for i in 0..<(a.count - 1) {
      let p0 = a[i], p1 = a[i + 1]
      n.append(CLLocationCoordinate2D(latitude: p0.latitude * 0.75 + p1.latitude * 0.25, longitude: p0.longitude * 0.75 + p1.longitude * 0.25))
      n.append(CLLocationCoordinate2D(latitude: p0.latitude * 0.25 + p1.latitude * 0.75, longitude: p0.longitude * 0.25 + p1.longitude * 0.75))
    }
    n.append(a[a.count - 1])
    a = n
  }
  return a
}

/// Nuit ou jour à cet endroit (lever / coucher du soleil approximatifs)
func isNight(_ d: Date, lat: Double, lon: Double) -> Bool {
  let cal = Calendar(identifier: .gregorian)
  let n = Double(cal.ordinality(of: .day, in: .year, for: d) ?? 180)
  let decl = 23.44 * sin(2 * Double.pi * (284 + n) / 365) * Double.pi / 180
  let latR = lat * Double.pi / 180
  let cosH = -tan(latR) * tan(decl)
  if cosH >= 1 { return true }
  if cosH <= -1 { return false }
  let half = acos(cosH) * 180 / Double.pi / 15
  let noon = 12 - lon / 15
  var utc = Calendar(identifier: .gregorian)
  utc.timeZone = TimeZone(identifier: "UTC") ?? TimeZone.current
  let c = utc.dateComponents([.hour, .minute], from: d)
  let t = Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
  var diff = t - noon
  while diff > 12 { diff -= 24 }
  while diff < -12 { diff += 24 }
  return abs(diff) > half
}

struct RunView: View {
  @EnvironmentObject var m: RunModel
  var body: some View {
    TabView {
      MapPage()
      StatsPage()
    }
    .tabViewStyle(.verticalPage)
  }
}

/// Page 1 : carte claire zoomée sur moi, tracé orange, parcours bleu, flèche de virage
struct MapPage: View {
  @EnvironmentObject var m: RunModel
  @State var cam: MapCameraPosition = .userLocation(fallback: .automatic)
  @State var crown = 0.0
  @State var lastCrown = Date.distantPast

  var manual: Bool { abs(crown) > 0.05 }

  /// Hauteur de la caméra : suit l'allure, puis la couronne
  func distance() -> Double {
    let base: Double = m.speed < 1.5 ? 250 : (m.speed < 3.6 ? 350 : 500)
    return base * pow(0.6, crown)
  }

  func recenter() {
    guard let c = m.coord else { return }
    withAnimation(.easeInOut(duration: 0.8)) {
      cam = .camera(MapCamera(centerCoordinate: c, distance: distance(), heading: 0, pitch: 0))
    }
  }

  var arrowName: String {
    if m.turnText == "Tout droit" { return "arrow.up" }
    return m.turnLeft ? "arrow.turn.up.left" : "arrow.turn.up.right"
  }

  var turnLabel: String {
    if m.turnText.isEmpty { return "" }
    if m.turnText == "Tout droit" { return "Tout droit" }
    if m.turnDist > 0 && m.turnDist < 1000 { return "\(max(5, Int((m.turnDist / 5).rounded()) * 5)) m" }
    return m.turnText
  }

  var body: some View {
    ZStack(alignment: .top) {
      Map(position: $cam, interactionModes: []) {
        ForEach(m.chemins) { c in
          MapPolyline(coordinates: c.pts).stroke(c.kind == "track" ? Color.brown.opacity(0.6) : Color(red: 0.2, green: 0.55, blue: 0.2).opacity(0.6), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: c.kind == "track" ? [5, 3] : [2, 3]))
        }
        if m.route.count > 1 { MapPolyline(coordinates: smoothed(m.route)).stroke(Color(red: 0.18, green: 0.48, blue: 1.0), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round)) }
        if m.trail.count > 1 { MapPolyline(coordinates: smoothed(m.trail)).stroke(Color(red: 1.0, green: 0.48, blue: 0.0), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round)) }
        UserAnnotation()
      }
      .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
      .environment(\.colorScheme, .light)
      .ignoresSafeArea(edges: .bottom)

      if !m.turnText.isEmpty {
       VStack {
        HStack(spacing: 6) {
          Image(systemName: arrowName).font(.system(size: 26, weight: .heavy)).foregroundStyle(.orange)
          Text(turnLabel).font(.system(size: 17, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 12).padding(.vertical, 5)
        .background(.black.opacity(0.78), in: Capsule()).foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 4)
        Spacer()
       }
       .ignoresSafeArea(edges: .top) // tout en haut de l'écran, à gauche de l'heure
      }

      if manual {
        VStack {
          Spacer()
          Button { crown = 0; recenter() } label: {
            Label("Recentrer", systemImage: "location.fill").font(.footnote.bold())
          }
          .tint(.blue)
          .padding(.bottom, 2)
        }
      }
    }
    // couronne : zoom manuel, retour au zoom automatique après quelques secondes
    .focusable()
    .digitalCrownRotation($crown, from: -3, through: 3, by: 0.1, sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
    .onChange(of: crown) { _, _ in
      lastCrown = Date()
      recenter()
    }
    .onChange(of: m.fix) { _, _ in
      if manual && Date().timeIntervalSince(lastCrown) > 15 { crown = 0 }
      recenter()
    }
  }
}

/// Page 2 : stats posées sur la carte, de jour ou de nuit
struct StatsPage: View {
  @EnvironmentObject var m: RunModel
  @State var pos: MapCameraPosition = .userLocation(fallback: .automatic)
  @State var confirm = false

  var night: Bool {
    let c = m.coord
    return isNight(Date(), lat: c?.latitude ?? 49.2, lon: c?.longitude ?? 6.7)
  }

  var body: some View {
    let dark = night
    let ink: Color = .white // texte blanc avec ombre : lisible sur la carte de jour comme de nuit
    ZStack {
      // carte de jour (ou de nuit), plus contrastée, bien visible au milieu
      Map(position: $pos, interactionModes: []) { UserAnnotation() }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
        .environment(\.colorScheme, dark ? .dark : .light)
        .saturation(1.2)
        .ignoresSafeArea()
      VStack(alignment: .leading, spacing: 0) {
        // en haut : titre et distance
        VStack(alignment: .leading, spacing: 0) {
          Text(m.title.isEmpty ? "Sortie" : m.title).font(.caption2).foregroundStyle(.orange).lineLimit(1)
          Text(String(format: "%.2f km", m.km)).font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(ink)
        }
        .padding(.horizontal, 4).padding(.vertical, 2)
        .shadow(color: .black.opacity(0.9), radius: 2).shadow(color: .black.opacity(0.7), radius: 5)
        Spacer(minLength: 0)
        // en bas : temps, allure, cœur, glycémie, bouton
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 10) {
            Text(String(format: "%d:%02d", m.sec / 60, m.sec % 60)).font(.headline.monospacedDigit())
            Text(m.pace.isEmpty ? "–'––\" /km" : "\(m.pace) /km").font(.headline)
          }.foregroundStyle(ink)
          HStack(spacing: 10) {
            HStack(spacing: 3) { Image(systemName: "heart.fill").foregroundStyle(.red); Text(m.bpm > 0 ? "\(m.bpm)" : "--") }
            if !m.bgText.isEmpty {
              HStack(spacing: 3) { Image(systemName: "drop.fill").foregroundStyle(m.low ? .red : .orange); Text(m.bgText).bold() }
                .padding(m.low ? 3 : 0).background(m.low ? Color.red.opacity(0.35) : .clear, in: RoundedRectangle(cornerRadius: 6))
            }
          }.font(.subheadline).foregroundStyle(ink)
          Button { confirm = true } label: {
            Text("Terminer").font(.caption2.bold()).foregroundStyle(.white)
              .padding(.horizontal, 12).padding(.vertical, 4)
              .background(Color.red.opacity(0.55), in: Capsule())
          }
          .buttonStyle(.plain)
        }
        .padding(.horizontal, 4).padding(.vertical, 2)
        .shadow(color: .black.opacity(0.9), radius: 2).shadow(color: .black.opacity(0.7), radius: 5)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
      .padding(.horizontal, 4)
      .confirmationDialog("Terminer la sortie ?", isPresented: $confirm) {
        Button("Oui, terminer", role: .destructive) { m.stop(save: true) }
        Button("Non", role: .cancel) {}
      }
    }
  }
}
