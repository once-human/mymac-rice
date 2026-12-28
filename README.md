# Rooms

Gives each macOS desktop a name and a wallpaper: Home, Browse, Claude, Build and Studio.

The current name is in the menu bar. Tap **Globe** or **Option** on its own to open Mission Control. This needs permission in **System Settings > Privacy & Security > Accessibility**. Rooms notices only that a key was pressed, never which one.

The names are part of the wallpapers, so they move with the desktop. Home keeps its plain picture.

## Names in Mission Control

macOS can't rename desktops. Rooms covers just the words "Desktop 1" to "Desktop 5" with your names, on top of a picture of the bar kept in `bar/`. Apple's labels show for a moment while the bar slides in.

The pictures fit these five wallpapers in Dark Mode at 1680 by 1050. With another wallpaper, a sixth desktop or a full-screen app, you see Apple's labels. To redo them, take screenshots of the bar and run `swift tools/clean-bar.swift <folder>`.

## Change it

To rename a desktop, edit `tools/name-wallpapers.swift` and `Sources/Rooms/Rooms.swift`. Then run `swift tools/name-wallpapers.swift` and `./build.sh`. You need Xcode and macOS 15 or later.
