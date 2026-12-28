# Rooms

Gives each macOS desktop a name, a wallpaper and its own widgets.

| Desktop | Name | Shows |
|---|---|---|
| 1 | Home | This month |
| 2 | Browse | Network speed |
| 3 | Claude | Projects in `~/Developer/now-playing`, and what isn't committed |
| 4 | Build | Processor, memory, free space, and running dev servers |
| 5 | Studio | Five colours that change daily |

The current name is in the menu bar. Tap **Globe** or **Option** on its own to open Mission Control. This needs permission in **System Settings > Privacy & Security > Accessibility**. Rooms notices only that a key was pressed, never which one.

Widgets stop working when windows cover them, so they don't slow the Mac down.

## Change it

Edit the list at the top of `Sources/Rooms/Rooms.swift`, then run `./build.sh`. You need Xcode and macOS 15 or later.
