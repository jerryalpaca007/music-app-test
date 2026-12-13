# Shelf — native FLAC player (macOS, Swift/SwiftUI)

- Build + package + sign: `./package.sh` → `build/Shelf.app` (Intel, command-line tools only, no Xcode)
- Pure Apple frameworks: AVFoundation/CoreAudio (FLAC decode, tags, art), no third-party packages
- Bit-perfect mode switches the output device to each track's sample rate (Settings, gear icon)
- Online (optional, Settings): artist photos (Deezer), bios (Wikipedia), synced lyrics (word by word from lrc.red, or line by line from LRCLIB, matched to the exact recording using the file's ISRC; the source is chosen in Settings)
- Click test (hidden, muted, never touches the real output device or saved settings):
  `open -W -n -g --env "SHELF_SCRIPT=size 1280 800; wait 5; click 42 316; wait 2; state; shot /path.png" --stdout log.txt build/Shelf.app`
  `scroll F` (0 to 1) scrolls the longest list on the page and `esc` presses Escape.
  `snap /path.png` also captures 3D transforms (the artist wheel), which `shot` cannot.
  Commands: size, wait, click, drag, swipe, move, play, state, shot, snap, mini, menu, flick. Coordinates are window points from the top left.
  Buttons respond to these clicks. `drag X Y X2 Y2` only works when it starts on a button (a card);
  the seek bar, empty space and hover cannot be faked. `swipe X Y DX DY` fakes a two-finger swipe.

## Cover art cache
On first launch every cover is saved in the sizes the app draws (`covers/`, `thumbs/`, `crate72/` in `~/Library/Application Support/Shelf`), then only read back. Settings has a Rebuild button.

Search is a sidebar page (Command-F). Artist photos come from TheAudioDB, then Deezer, then Wikipedia.
