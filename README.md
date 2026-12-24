# Droplets

A Liquid Glass overlay for a computer-use agent, as an app to play with. There is no agent behind it: requests are pretend, and no real file or app is ever touched. It shares its name with the leading one of its four styles.

## Run

- `swift run` starts it from the source.
- `scripts/build_app.sh` builds `dist/Droplets.app`, which can be double-clicked.

It needs macOS 26 or later.

## What is in it

- **Preview window.** The four styles (Skyfall Glass, Droplets, Rail, Spotlight) on a pretend desktop, all with the same 21 states, steps that open, buttons that work, typed requests and a demo, wallpapers, and light and dark.
- **Live Droplets.** The full overlay on the real desktop: turn it on with the drop in the toolbar or menu bar, or ⌘L. Click the island or press ⌃Space to type a request, answer its questions, click the steps for details, stop, resume and undo. Drag the island to move it, and double-click it while a request runs to put it back. A practice window shows what the request does.
- **Settings (⌘,).** Colors and presets, tint strength, glass, verbose steps, sizes, gap, corners, speed and bounce, the idle island, which questions it asks, and the cursor. They change the Droplets in the preview and on the desktop, not the other three styles.

Requests that get an answer: "Put the Q3 receipts in a folder named Finance", "What did I spend in Q3?" and "Open the budget". Anything else is politely declined.

## Keys

⌘1 to ⌘4 style, ⌘[ and ⌘] state, ⌘P demo, ⌘L live Droplets, ⌃Space type a request while the live overlay is on.

## Source

- `Sources/Droplets/Overlay`: the Droplets style. `DropletsView` draws, `HUDContent` and `HUDStep` decide what to show, `HUDPanels` places it on the desktop, `Theme` holds what Settings changes.
- `Sources/Droplets/Session`: the events an agent sends, and the state they add up to.
- `Sources/Droplets/Play`: the pretend backend. `Story` has the scripts, `RequestPlayer` plays them and takes the clicks. A real agent would replace these two.
- `Sources/Droplets/Preview`: the preview window and the other three styles. They draw the same `HUDContent` from the same `RequestPlayer` as the Droplets, so a new state shows up in all of them.
- `Sources/Droplets/App`: the app, the live overlay and Settings.

The name on screen is in one place: `Product.name` in `Session/Vocabulary.swift`.

## Credits

The overlay was designed as a new interface for [Skyfall](https://github.com/PycKamil/skyfall) by Kamil Pyć, and parts of the source come from there under the MIT License. Keep `LICENSE` with every copy.
