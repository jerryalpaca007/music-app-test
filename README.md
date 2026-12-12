# Shelf — native FLAC player (macOS, Swift/SwiftUI)

- Build + package + sign: `./package.sh` → `build/Shelf.app` (Intel, command-line tools only, no Xcode)
- Pure Apple frameworks: AVFoundation/CoreAudio (FLAC decode, tags, art), no third-party packages
- Bit-perfect mode switches the output device to each track's sample rate (Settings, gear icon)
- Online (optional, Settings): artist photos (Deezer), bios (Wikipedia), synced lyrics (LRCLIB)
- Click test (hidden, muted, never touches the real output device or saved settings):
  `open -W -n -g --env "SHELF_SCRIPT=size 1280 800; wait 5; click 42 316; wait 2; state; shot /path.png" --stdout log.txt build/Shelf.app`
  `scroll F` (0 to 1) scrolls the longest list on the page and `esc` presses Escape.
  Commands: size, wait, click, move, play, state, shot, mini. Coordinates are window points from the top left.
  Buttons respond to these clicks; drag gestures (the seek bar) and hover do not.
