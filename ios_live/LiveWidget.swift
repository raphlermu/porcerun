import ActivityKit
import SwiftUI
import WidgetKit

@available(iOS 16.2, *)
private func kmText(_ km: Double) -> String {
  String(format: "%.2f", km).replacingOccurrences(of: ".", with: ",")
}

@available(iOS 16.2, *)
private func clock(_ s: Int) -> String {
  let h = s / 3600, m = (s % 3600) / 60, r = s % 60
  return h > 0 ? String(format: "%d:%02d:%02d", h, m, r) : String(format: "%d:%02d", m, r)
}

@available(iOS 16.2, *)
private struct ElapsedText: View {
  let state: RunLiveAttributes.ContentState
  var body: some View {
    if state.paused {
      Text(clock(state.seconds)).monospacedDigit()
    } else {
      Text(timerInterval: state.start...Date.distantFuture, countsDown: false).monospacedDigit()
    }
  }
}

@available(iOS 16.2, *)
private struct LockView: View {
  let state: RunLiveAttributes.ContentState
  let title: String
  var body: some View {
    HStack(spacing: 16) {
      Image(systemName: "figure.run").font(.system(size: 30, weight: .bold)).foregroundColor(Color(red: 1, green: 0.35, blue: 0.12))
      VStack(alignment: .leading, spacing: 2) {
        Text(title + (state.paused ? " · en pause" : "")).font(.caption).foregroundColor(.white.opacity(0.7))
        HStack(alignment: .firstTextBaseline, spacing: 4) {
          Text(kmText(state.km)).font(.system(size: 34, weight: .heavy, design: .rounded)).foregroundColor(.white)
          Text("km").font(.subheadline).foregroundColor(.white.opacity(0.7))
        }
      }
      Spacer()
      VStack(alignment: .trailing, spacing: 2) {
        ElapsedText(state: state).font(.system(size: 26, weight: .bold, design: .rounded)).foregroundColor(.white)
        Text(state.pace.isEmpty ? "allure -'--" : state.pace + " /km").font(.caption).foregroundColor(.white.opacity(0.7))
        if state.km > 0.05 && state.seconds > 0 {
          Text(String(format: "%.1f km/h", state.km / (Double(state.seconds) / 3600)).replacingOccurrences(of: ".", with: ",") + (state.elev > 0 ? " · D+ \(state.elev) m" : "")).font(.caption).foregroundColor(.white.opacity(0.7))
        }
      }
    }
    .padding(.horizontal, 18).padding(.vertical, 14)
  }
}

@available(iOS 16.2, *)
private struct ExtraRow: View {
  let state: RunLiveAttributes.ContentState
  var body: some View {
    HStack(spacing: 14) {
      if !state.turn.isEmpty {
        HStack(spacing: 5) {
          Image(systemName: state.turn == "Tout droit" ? "arrow.up" : (state.turnLeft ? "arrow.turn.up.left" : "arrow.turn.up.right")).font(.system(size: 22, weight: .heavy)).foregroundColor(.orange)
          Text(state.turn).font(.system(size: 17, weight: .bold, design: .rounded)).foregroundColor(.white)
        }
        .padding(.horizontal, 10).padding(.vertical, 4).background(Color.white.opacity(0.14), in: Capsule())
      }
      Spacer()
      if state.bpm > 0 {
        HStack(spacing: 4) { Image(systemName: "heart.fill").foregroundColor(.red); Text("\(state.bpm)").bold().foregroundColor(.white) }
      }
      if !state.bg.isEmpty {
        HStack(spacing: 4) { Image(systemName: "drop.fill").foregroundColor(.orange); Text(state.bg + " " + state.bga).bold().foregroundColor(.white) }
      }
    }
    .font(.subheadline)
  }
}

@available(iOS 16.2, *)
private struct LockFull: View {
  let state: RunLiveAttributes.ContentState
  let title: String
  var body: some View {
    VStack(spacing: 0) {
      LockView(state: state, title: title)
      if state.bpm > 0 || !state.bg.isEmpty || !state.turn.isEmpty {
        ExtraRow(state: state).padding(.horizontal, 18).padding(.bottom, 12)
      }
    }
  }
}

@available(iOS 16.2, *)
struct RunLiveWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: RunLiveAttributes.self) { ctx in
      LockFull(state: ctx.state, title: ctx.attributes.title)
        .activityBackgroundTint(Color(red: 0.16, green: 0.17, blue: 0.2))
        .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { ctx in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Text(kmText(ctx.state.km) + " km").font(.title2.bold())
        }
        DynamicIslandExpandedRegion(.trailing) {
          ElapsedText(state: ctx.state).font(.title2.bold()).frame(maxWidth: 110, alignment: .trailing)
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(spacing: 4) {
            Text(ctx.state.pace.isEmpty ? "Sortie en direct" : ctx.state.pace + " /km").foregroundColor(.secondary)
            if ctx.state.bpm > 0 || !ctx.state.bg.isEmpty || !ctx.state.turn.isEmpty { ExtraRow(state: ctx.state) }
          }
        }
      } compactLeading: {
        Text(kmText(ctx.state.km)).font(.caption.bold())
      } compactTrailing: {
        ElapsedText(state: ctx.state).font(.caption.bold()).frame(width: 46)
      } minimal: {
        Image(systemName: "figure.run")
      }
    }
  }
}

@main
@available(iOS 16.2, *)
struct PorcerunLiveBundle: WidgetBundle {
  var body: some Widget {
    RunLiveWidget()
  }
}
