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

struct RunView: View {
  @EnvironmentObject var m: RunModel
  @State var pos: MapCameraPosition = .userLocation(followsHeading: true, fallback: .automatic)
  @State var confirm = false
  var body: some View {
    TabView {
      ZStack(alignment: .bottom) {
        Map(position: $pos) {
          ForEach(m.chemins) { c in
            MapPolyline(coordinates: c.pts).stroke(c.kind == "track" ? Color.brown : Color(red: 0.2, green: 0.55, blue: 0.2), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: c.kind == "track" ? [5, 3] : [2, 3]))
          }
          if m.route.count > 1 { MapPolyline(coordinates: m.route).stroke(.orange, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round)) }
          UserAnnotation()
        }
        .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
        if !m.turnText.isEmpty {
          HStack(spacing: 6) {
            Image(systemName: m.turnText == "Tout droit" ? "arrow.up" : (m.turnLeft ? "arrow.turn.up.left" : "arrow.turn.up.right")).font(.title2.bold())
            Text(m.turnText).font(.headline).lineLimit(1).minimumScaleFactor(0.6)
          }
          .padding(.horizontal, 10).padding(.vertical, 6)
          .background(.orange, in: Capsule()).foregroundStyle(.white)
          .padding(.bottom, 4)
        }
      }
      .ignoresSafeArea(edges: .bottom)
      VStack(alignment: .leading, spacing: 4) {
        Text(m.title.isEmpty ? "Course" : m.title).font(.footnote).foregroundStyle(.orange)
        Text(String(format: "%.2f km", m.km)).font(.system(size: 34, weight: .bold, design: .rounded))
        Text(String(format: "%d:%02d", m.sec / 60, m.sec % 60)).font(.title3.monospacedDigit())
        Text(m.pace.isEmpty ? "–'––\" /km" : "\(m.pace) /km").font(.title3)
        HStack { Image(systemName: "heart.fill").foregroundStyle(.red); Text(m.bpm > 0 ? "\(m.bpm)" : "--") }.font(.title3)
        if !m.bg.isEmpty {
          HStack { Image(systemName: "drop.fill").foregroundStyle(m.low ? .red : .orange); Text(m.bg).bold() }.font(.title3)
            .padding(m.low ? 4 : 0).background(m.low ? Color.red.opacity(0.3) : .clear, in: RoundedRectangle(cornerRadius: 8))
        }
        if !m.fromPhone {
          Button("Terminer") { confirm = true }.tint(.red)
        }
      }
      .confirmationDialog("Terminer la course ?", isPresented: $confirm) {
        Button("Oui, terminer", role: .destructive) { m.stop(save: true) }
        Button("Non", role: .cancel) {}
      }
    }
    .tabViewStyle(.verticalPage)
  }
}
