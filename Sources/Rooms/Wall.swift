import SwiftUI

/// What is drawn on the desktop: the room's name, the time, and widgets that suit the room.
struct Wall: View {
    @Environment(Now.self) private var now
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let room = now.room {
                VStack(alignment: .leading, spacing: 30) {
                    TimelineView(.everyMinute) { t in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(room.name).font(.system(size: 76, weight: .medium, design: .serif)).tracking(-2)
                            Text("\(t.date.formatted(.dateTime.weekday(.wide).day().month(.wide))), \(t.date.formatted(date: .omitted, time: .shortened))")
                                .font(.system(size: 19, design: .serif)).opacity(0.85)
                        }
                    }
                    ForEach(room.widgets, id: \.self) { w in
                        Group {
                            switch w {
                            case .calendar: MonthCard(tint: room.tint)
                            case .network: NetworkCard(tint: room.tint)
                            case .projects: ProjectsCard(tint: room.tint)
                            case .servers: ServersCard(tint: room.tint)
                            case .system: SystemCard(tint: room.tint)
                            case .palette: PaletteCard()
                            }
                        }
                        .padding(20).frame(width: 330, alignment: .leading)
                        .background(.black.opacity(0.32), in: .rect(cornerRadius: 16))
                    }
                }
                .foregroundStyle(Color.ivory).shadow(color: .black.opacity(0.22), radius: 6, y: 1)
                .padding(.leading, 56).padding(.top, 40)
                .id(room.id).transition(.opacity)
            }
        }
    }
}

struct Heading: View { let text: String; var body: some View { Text(text).font(.system(size: 17, weight: .medium, design: .serif)) } }

/// Runs some work every few seconds, but only while the desktop can be seen.
struct Every: ViewModifier {
    @Environment(Now.self) private var now
    let seconds: Double, work: () async -> Void
    func body(content: Content) -> some View {
        content.task(id: now.visible) {
            while now.visible && !Task.isCancelled { await work(); try? await Task.sleep(for: .seconds(seconds)) }
        }
    }
}
extension View { func every(_ s: Double, _ work: @escaping () async -> Void) -> some View { modifier(Every(seconds: s, work: work)) } }

struct MonthCard: View {
    let tint: Color
    var body: some View {
        TimelineView(.everyMinute) { t in
            let cal = Calendar.current, today = cal.component(.day, from: t.date), start = cal.dateInterval(of: .month, for: t.date)!.start
            let lead = (cal.component(.weekday, from: start) - cal.firstWeekday + 7) % 7, days = cal.range(of: .day, in: .month, for: t.date)!.count
            let marks = (0..<7).map { cal.veryShortStandaloneWeekdaySymbols[($0 + cal.firstWeekday - 1) % 7] }
            VStack(alignment: .leading, spacing: 12) {
                Heading(text: t.date.formatted(.dateTime.month(.wide).year()))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 5) {
                    ForEach(0..<7, id: \.self) { Text(marks[$0]).font(.system(size: 11)).opacity(0.7) }
                    ForEach(100..<(100 + lead + days), id: \.self) { k in      // numbered apart from the weekday letters above
                        let d = k - 100 - lead + 1
                        Text(d > 0 ? "\(d)" : "").font(.system(size: 13, weight: d == today ? .bold : .regular)).monospacedDigit()
                            .foregroundStyle(d == today ? Color.black : Color.ivory).frame(width: 27, height: 27)
                            .background(d == today ? tint : .clear, in: .circle)
                    }
                }
            }
        }
    }
}

struct Graph: View {
    let values: [Double], tint: Color
    var body: some View {
        Canvas { g, s in
            let top = max(values.max() ?? 1, 0.0001), n = 40, w = s.width / Double(n)
            for (k, v) in values.suffix(n).enumerated() {
                let h = max(2, v / top * s.height), x = s.width - Double(min(values.count, n) - k) * w
                g.fill(Path(CGRect(x: x, y: s.height - h, width: w - 2.5, height: h)), with: .color(tint.opacity(0.45 + 0.55 * v / top)))
            }
        }
        .frame(height: 52)
    }
}

struct NetworkCard: View {
    let tint: Color
    @State private var last: (UInt64, UInt64, Date)?
    @State private var down: [Double] = []
    @State private var up = 0.0
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Heading(text: "Network")
            Graph(values: down, tint: tint)
            HStack { Label(rate(down.last ?? 0), systemImage: "arrow.down"); Spacer(); Label(rate(up), systemImage: "arrow.up") }.font(.system(size: 13)).monospacedDigit()
        }
        .every(2) {
            let (i, o) = Machine.traffic(), t = Date.now
            if let l = last, i >= l.0, o >= l.1 { let s = max(0.5, t.timeIntervalSince(l.2)); down = (down + [Double(i - l.0) / s]).suffix(40); up = Double(o - l.1) / s }
            last = (i, o, t)
        }
    }
    private func rate(_ b: Double) -> String { b > 1_000_000 ? String(format: "%.1f MB/s", b / 1_000_000) : "\(Int(b / 1000)) KB/s" }
}

struct SystemCard: View {
    let tint: Color
    @State private var cpu: [Double] = []
    @State private var ticks: (UInt64, UInt64)?
    @State private var memory = 0.0
    @State private var disk = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Heading(text: "This Mac")
            Graph(values: cpu, tint: tint)
            row("Processor", "\(Int((cpu.last ?? 0) * 100))%"); row("Memory in use", "\(Int(memory * 100))%"); row("Free space", disk)
        }
        .every(3) {
            let t = Machine.cpu()
            if let l = ticks, t.1 > l.1 { cpu = (cpu + [Double(t.0 - l.0) / Double(t.1 - l.1)]).suffix(40) }
            ticks = t; memory = Machine.memory(); disk = Machine.disk()
        }
    }
    private func row(_ a: String, _ b: String) -> some View { HStack { Text(a).opacity(0.8); Spacer(); Text(b).monospacedDigit() }.font(.system(size: 13)) }
}

struct ServersCard: View {
    let tint: Color
    @State private var servers: [Machine.Server] = []
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Heading(text: "Running servers")
            if servers.isEmpty { Text("None right now").font(.system(size: 13)).opacity(0.8) }
            ForEach(servers.prefix(4), id: \.port) { s in
                HStack { Circle().fill(tint).frame(width: 7); Text("localhost:\(String(s.port))").font(.system(size: 13, design: .monospaced)); Spacer(); Text(s.name).font(.system(size: 13)).opacity(0.8) }
            }
        }
        .every(10) { servers = await Machine.servers() }
    }
}

struct ProjectsCard: View {
    let tint: Color
    @State private var projects: [Machine.Project] = []
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Heading(text: "Projects")
            if projects.isEmpty { Text("Nothing in ~/Developer yet").font(.system(size: 13)).opacity(0.8) }
            ForEach(projects.prefix(6), id: \.name) { p in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(p.name).font(.system(size: 14, weight: .semibold)); Spacer()
                        Text(p.changes == 0 ? "all saved" : "\(p.changes) to commit").font(.system(size: 12)).foregroundStyle(p.changes == 0 ? Color.ivory.opacity(0.75) : tint)
                    }
                    Text(p.last).font(.system(size: 12)).opacity(0.8).lineLimit(1)
                }
            }
        }
        .every(45) { projects = await Machine.projects() }
    }
}

/// Five colours that change every day, for starting something new.
struct PaletteCard: View {
    private static let sets: [[UInt32]] = [
        [0xE4D8C0, 0xC9502F, 0x24211D, 0xD9A23C, 0x6C7558], [0x2C445B, 0xE9DCC4, 0xE07355, 0x121E2A, 0xA9C1CF], [0x59613F, 0xE8DCC3, 0x20231A, 0xE0A23F, 0xB9C08E],
        [0xDDB6A5, 0x2B1F2B, 0xBE3F2B, 0xF0E3D0, 0x7D4B58], [0x1F3A38, 0xE3D6BC, 0xD9843B, 0x5F8A7C, 0xF2C879], [0x2A2530, 0xE2A08A, 0xEADFCB, 0x8C3B33, 0x6E6480],
        [0xF1E9DA, 0x1D3557, 0xE4572E, 0xF3A712, 0xA8C686]]
    var body: some View {
        TimelineView(.everyMinute) { t in
            let set = Self.sets[(Calendar.current.ordinality(of: .day, in: .era, for: t.date) ?? 0) % Self.sets.count]
            VStack(alignment: .leading, spacing: 12) {
                Heading(text: "Today's colours")
                HStack(spacing: 0) { ForEach(set, id: \.self) { Color($0) } }.frame(height: 84).clipShape(.rect(cornerRadius: 8))
                HStack(spacing: 0) { ForEach(set, id: \.self) { Text(String(format: "%06X", $0)).font(.system(size: 10.5, design: .monospaced)).frame(maxWidth: .infinity) } }
            }
        }
    }
}
