import SwiftUI
import WidgetKit

struct CassetteWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: CassetteWidgetSnapshot
}

struct CassetteTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> CassetteWidgetEntry {
        CassetteWidgetEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (CassetteWidgetEntry) -> Void) {
        completion(CassetteWidgetEntry(date: Date(), snapshot: WidgetSnapshotStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CassetteWidgetEntry>) -> Void) {
        let snap = WidgetSnapshotStore.load()
        let entry = CassetteWidgetEntry(date: Date(), snapshot: snap)
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}

struct CassetteWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: CassetteWidgetEntry

    private var shellColor: Color {
        let style = CassetteShellStyle(rawValue: entry.snapshot.shellStyleRaw) ?? .classicBrown
        let rgb = style.shellRGB
        return Color(
            red: Double(min(1, rgb.x * 1.45 + 0.08)),
            green: Double(min(1, rgb.y * 1.45 + 0.08)),
            blue: Double(min(1, rgb.z * 1.45 + 0.08))
        )
    }

    private var accentColor: Color {
        let cleaned = entry.snapshot.accentHex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        return Color(
            red: Double((int >> 16) & 0xFF) / 255.0,
            green: Double((int >> 8) & 0xFF) / 255.0,
            blue: Double(int & 0xFF) / 255.0
        )
    }

    var body: some View {
        Group {
            if family == .systemSmall {
                smallLayout
            } else {
                mediumLayout
            }
        }
        .containerBackground(for: .widget) {
            Color(red: 0.05, green: 0.06, blue: 0.08)
        }
    }

    private var smallLayout: some View {
        VStack(alignment: .leading, spacing: 8) {
            miniCassetteGraphic(height: 68)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.snapshot.tapeTitle)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(entry.snapshot.trackTitle)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.68))
                    .lineLimit(1)
            }
            progressStrip
        }
    }

    private var mediumLayout: some View {
        HStack(spacing: 14) {
            miniCassetteGraphic(height: 98)
                .frame(width: 148)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(entry.snapshot.isPlaying ? Color.orange : Color.green.opacity(0.8))
                        .frame(width: 7, height: 7)
                    Text(entry.snapshot.isPlaying ? "PLAYING" : "READY")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(entry.snapshot.isPlaying ? .orange : .white.opacity(0.7))
                    Spacer()
                    Text("\(entry.snapshot.sideLabel) · \(entry.snapshot.lengthSpec)")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.6))
                }
                Text(entry.snapshot.tapeTitle)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(entry.snapshot.trackTitle)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
                Text(entry.snapshot.artist)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.48))
                    .lineLimit(1)
                Spacer(minLength: 2)
                progressStrip
            }
        }
    }

    private func miniCassetteGraphic(height: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(shellColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.white.opacity(0.18), lineWidth: 1)
                )
            VStack(spacing: 6) {
                // Cream vintage paper label + accent stripe + A/B stamp
                HStack(spacing: 4) {
                    Text(entry.snapshot.tapeTitle)
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.black.opacity(0.85))
                        .lineLimit(1)
                    Spacer()
                    Text(entry.snapshot.sideLabel.contains("B") ? "B" : "A")
                        .font(.system(size: 8, weight: .black, design: .monospaced))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 2))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(Color(red: 0.95, green: 0.92, blue: 0.85))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(accentColor).frame(height: 3)
                }
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .padding(.horizontal, 7)

                // Dark twin-reel window
                HStack(spacing: 16) {
                    reelHub
                    reelHub
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(Color.black.opacity(0.72), in: Capsule())
            }
            .padding(.vertical, 6)
        }
        .frame(height: height)
    }

    private var reelHub: some View {
        Circle()
            .stroke(Color(red: 0.90, green: 0.85, blue: 0.76), lineWidth: 2.5)
            .frame(width: 14, height: 14)
            .background(Circle().fill(Color.black.opacity(0.6)))
    }

    private var progressStrip: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.14))
                Capsule()
                    .fill(accentColor)
                    .frame(width: geo.size.width * min(max(entry.snapshot.progress, 0), 1))
            }
        }
        .frame(height: 4)
    }
}

struct CassetteHomeWidget: Widget {
    let kind: String = "CassetteHomeWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CassetteTimelineProvider()) { entry in
            CassetteWidgetView(entry: entry)
        }
        .configurationDisplayName("Cassette Deck")
        .description("Display your currently loaded virtual cassette, Side A/B status, and playback progress.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct CassetteWidgetBundle: WidgetBundle {
    var body: some Widget {
        CassetteHomeWidget()
    }
}
