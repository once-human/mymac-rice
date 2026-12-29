import AppIntents
import SwiftUI
import WidgetKit

/// Buttons for Control Centre. This part runs in Apple's sandbox, so it only asks Rooms to do the opening.
@main struct Controls: WidgetBundle {
    var body: some Widget { DesktopControl(); ClaudeControl(); OnkarControl(); ChatGPTControl(); TelegramControl(); DriveControl() }
}

struct Ask: AppIntent {
    static let title: LocalizedStringResource = "Open with Rooms"
    static let isDiscoverable = false
    @Parameter(title: "What") var what: String
    init() {}
    init(_ what: String) { self.what = what }
    func perform() async throws -> some IntentResult {
        DistributedNotificationCenter.default().postNotificationName(.init("local.oncehuman.rooms.open"), object: what, userInfo: nil, deliverImmediately: true)
        return .result()
    }
}

/// The desktop you're on. Click it for Mission Control.
struct DesktopControl: ControlWidget {
    struct Now: ControlValueProvider {
        let previewValue = "Desktop"
        func currentValue() async throws -> String {
            guard let n = Spaces.current() else { return "Full screen" }
            return Room.all.first { $0.id == n }?.name ?? "Desktop \(n)"
        }
    }
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "rooms.desktop", provider: Now()) { name in
            ControlWidgetButton(action: Ask("desktop")) { Label(name, systemImage: "rectangle.3.group") }
        }.displayName("Current Desktop").description("Shows the desktop you're on and opens Mission Control.")
    }
}

private func button(_ what: String, _ name: LocalizedStringResource, _ symbol: String) -> some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "rooms." + what) { ControlWidgetButton(action: Ask(what)) { Label { Text(name) } icon: { Image(systemName: symbol) } } }.displayName(name)
}
struct ClaudeControl: ControlWidget { var body: some ControlWidgetConfiguration { button("claude", "Claude", "asterisk") } }
struct OnkarControl: ControlWidget { var body: some ControlWidgetConfiguration { button("onkar", "Claude Onkar", "asterisk.circle") } }
struct ChatGPTControl: ControlWidget { var body: some ControlWidgetConfiguration { button("chatgpt", "ChatGPT", "bubble.left.and.text.bubble.right") } }
struct TelegramControl: ControlWidget { var body: some ControlWidgetConfiguration { button("telegram", "Telegram", "paperplane.fill") } }
struct DriveControl: ControlWidget { var body: some ControlWidgetConfiguration { button("drive", "Google Drive", "externaldrive.badge.icloud") } }
