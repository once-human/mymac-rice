import SwiftUI

/// The room's name, just above the Dock. The rest of the desktop is left free for your own widgets.
struct Wall: View {
    @Environment(Now.self) private var now
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
            if let room = now.room {
                Text(room.name).font(.system(size: 64, weight: .medium, design: .serif)).tracking(-1.6)
                    .foregroundStyle(Color(red: 0.96, green: 0.945, blue: 0.91)).shadow(color: .black.opacity(0.3), radius: 6, y: 1)
                    .padding(.leading, 44).padding(.bottom, 26)
                    .id(room.id).transition(.opacity)
            }
        }
    }
}
