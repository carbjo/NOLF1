# No One Lives Forever — native macOS port

A native Apple Silicon port of *The Operative: No One Lives Forever*
(Game of the Year Edition). The game's own code runs on a LithTech 2 engine
layer written for macOS: no emulation, no Wine, no virtual machine.

![The splash screen](screenshots/splash.png)

![Marrakech, M01S02: "Meet Bruno in the main lobby"](screenshots/marrakech.png)

## What it is

- **The original game code**, compiled for arm64 macOS: the client shell
  (interface, weapons, HUD, cinematics) and the object DLL (AI, triggers,
  doors, the mission logic).
- **A new engine** behind LithTech 2's own interface (the SDK headers):
  world, rendering, collision and physics, models and animation, sound and
  music, input, save games. The GPL Jupiter EX source (NOLF 2's engine) was
  used as a reference.
- **As close to the original as possible.** The few changes to the game's own
  sources are listed one by one in [DEVIATIONS.md](DEVIATIONS.md).

## Features

- Metal renderer (software renderer as fallback), widescreen resolutions,
  display-synced 60 fps
- CoreAudio sound; the music through the port's own DirectMusic replacement
  (DLS synth and style playback), and the Mac release's recorded music as it is
- The game's menus, missions, saves and quick save/load, custom key bindings
- A SwiftUI launcher (`NOLF1.app`) that finds the game data, or imports it from
  the game discs, and starts the game

## Requirements

- A Mac with Apple Silicon and Xcode, to build
- **Your own copy of No One Lives Forever, Game of the Year Edition** — the
  installed game folder, the two Windows discs, or the Mac disc (or images of
  them). The game data is not part of this project.

## Building and playing

Open `NOLF1.xcodeproj` and build the `NOLF1 Launcher` scheme (it builds and
embeds `nolf1`, the engine and client, and `libnolfobject.dylib`, the game's
object DLL). Run `NOLF1.app`, tell it where the game is, and press **Play**:

- **Choose…** uses an installed game folder (or a folder with both copied
  Windows discs) where it is.
- **Import disc…** copies the game off its discs, which are not needed
  afterwards. It takes a disc in the drive, a folder, or a disc image, and
  recognises the game by its files. The Windows edition is two discs: choose
  both at once, or one after the other.

Any image macOS can open will do; ISO is the safe choice, and formats such as
DAA have to be converted first. The Mac disc is an exception: macOS no longer
reads its file system, so the disc itself does not show up, but the importer
reads an *image* of it, and unpacks the game from the installer on it.

An import takes 1 to 1.1 GB in `~/Library/Application Support/NOLF1/Game Data`.
On the command line: `NOLF1.app/Contents/MacOS/NOLF1 --import <folder> <disc or image>...`

Settings are kept in `~/Library/Application Support/NOLF1`, logs in
`~/Library/Logs/NOLF1`.

## iPhone and iPad (experimental)

The scheme `NOLF1 iOS` builds the same game as an iOS app (iOS 16 or later).
Choose your team under Signing & Capabilities and run it on a device or in the
simulator. **Import Game…** takes an image of the Mac disc or an installed game
folder from the Files app. So far the app has only been tested in the simulator.

The controls are the touch overlay of PocketShaver (`ios/Overlay`):

- In play: a movement stick, a weapon wheel and buttons; drag anywhere else to
  look around. While one finger looks, a second one on the free part of the
  screen fires. Dragging on **Fire** aims while shooting. Crouch, run and
  objectives stay on after a tap, and last as long as the finger when held.
- In menus a tap is a click. Drag a finger to move the pointer, which keeps a
  distance so that your thumb does not cover it; a second finger clicks, and a
  quick swipe with it changes the distance (above, far above, beside or
  diagonally above). The buttons at the side go back, open the keyboard and open
  the settings; a cutscene has a **Skip** button instead.
- **Two-finger steering** in the settings turns the second finger off.
- Two layouts are included, "Drag to look" and "Two sticks". Swipe left or right
  with three fingers to switch, down to edit, up to hide the buttons. **Edit
  Buttons…** in the settings does the same without the swipe.

Leaving the app pauses the game. Choosing Quit in the game closes the app.

## Legal

No One Lives Forever, The Operative and their associated logos are trademarks
of Twentieth Century Fox Film Corporation. LithTech is a trademark of
LithTech, Inc. This project contains no game data; you need a legally owned
copy of the game to play.
