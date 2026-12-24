# Droplets

Droplets is a research project about one question: how should an agent that uses your computer be laid out on the screen?

It is a macOS app with four Liquid Glass overlays to try and compare. There is no agent behind it: requests are pretend, and no real file or app is ever touched.

![A whole request in the Droplets style: heard, asked about, carried out and done](docs/media/droplets.webp)

*One request in the Droplets style, from the first word to Undo. [Watch the video](docs/media/droplets.mp4).*

## The goal

A chat assistant has a window of its own. An agent that clicks and types in your apps does not: it works in the same place you do, on top of the things it is working on. Its interface has to say what is going on without getting in the way of you or the agent.

The questions this project explores:

- **Place.** Where does the overlay sit, and what happens when it covers something the agent has to click?
- **Progress.** How much of the plan should show, and when does it become noise? What does a finished step still have to tell you?
- **Permission.** How does the agent ask before it acts, so that you know what you are agreeing to?
- **Control.** How do you stop it, take over the mouse, resume, or undo what it did?
- **Endings.** How do "done", "only shown", "declined", "stopped" and "failed" differ at a glance?
- **Quiet.** What is left on the screen when nothing is going on?

Each style is a different answer:

| | |
|---|---|
| ![Skyfall Glass asks before it clicks](docs/media/style-skyfall-glass.webp) | ![Droplets asks before it clicks](docs/media/style-droplets.webp) |
| **Skyfall Glass.** A request card above a bar at the bottom of the screen, the layout of the original Skyfall. [Video](docs/media/skyfall-glass.mp4) | **Droplets.** An island under the menu bar. The target app, the steps and Stop split off it as drops and merge back. [Video](docs/media/droplets.mp4) |
| ![Rail asks before it clicks](docs/media/style-rail.webp) | ![Spotlight asks before it clicks](docs/media/style-spotlight.webp) |
| **Rail.** A column at the edge of the screen, with a tile for each step. [Video](docs/media/rail.mp4) | **Spotlight.** A command field in the upper middle, with the steps listed under it like search results. [Video](docs/media/spotlight.mp4) |

These are the same moment in each style: the agent is about to move four files and asks first. All four show the same 21 states of the same requests, so that a comparison is about the layout and not about the content. No style has been chosen yet. Droplets leads, and the project is named after it.

## Where it came from

It started as a redesign of [Skyfall](https://github.com/PycKamil/skyfall) by Kamil Pyć, an open source computer-use agent for macOS that runs its models on the Mac. The first step was a mockup of its overlay in several Liquid Glass styles. Droplets was then built into a copy of the real app, to see it at work.

The interface turned out to be a subject of its own, so it moved here, without the agent. That leaves out the models, voice and system permissions, and makes every state easy to reach, repeat and adjust. What was learned here can go back into a real agent: the overlay is driven by the kind of events an agent sends.

## Run

- `swift run` starts it from the source.
- `scripts/build_app.sh` builds `dist/Droplets.app`, which can be double-clicked.

It needs macOS 26 or later.

## What is in it

- **Preview window.** The four styles (Skyfall Glass, Droplets, Rail, Spotlight) on a pretend desktop, all with the same 21 states, steps that open, buttons that work, typed requests and a demo, wallpapers, and light and dark.
- **Live Droplets.** The full overlay on the real desktop: turn it on with the drop in the toolbar or menu bar, or ⌘L. Click the island or press ⌃Space to type a request, answer its questions, click the steps for details, stop, resume and undo. Drag the island to move it, and double-click it while a request runs to put it back. A practice window shows what the request does.
- **Settings (⌘,).** Colors and presets, tint strength, glass, verbose steps, sizes, gap, corners, speed and bounce, the idle island, which questions it asks, and the cursor. They change the Droplets in the preview and on the desktop, not the other three styles.

Requests that get an answer: "Put the Q3 receipts in a folder named Finance", "What did I spend in Q3?" and "Open the budget". Anything else is politely declined.

![The preview window with the Droplets style asking for permission](docs/media/preview-window.webp)

*The preview window: pick a style and a state at the top.*

![The details of a finished step in the Droplets style](docs/media/step-details.webp)

*A finished step, opened to show what it did.*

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

Parts of the source come from [Skyfall](https://github.com/PycKamil/skyfall) by Kamil Pyć, under the MIT License. Keep `LICENSE` with every copy.
