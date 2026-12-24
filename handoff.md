# Handoff

## Goal

A project of its own for the overlay UI: the preview with all styles, the full Droplets app without a backend, and Settings to adjust it. Focus: polishing the UI.

## Where it came from

- Preview and styles: branch `glass-ui-prototype` of the Skyfall clone, `prototypes/glass-ui`.
- Droplets: branch `droplets-ui` there (commits f310e06 and cf97fed), the redesign inside the real app. Nothing of it was pushed, and no pull request was opened.
- The preview's own copy of the Droplets is gone. It shows the real ones, so there is one source.
- The other three styles had seven mock states of their own (`Scenario`). Those are gone too: every style draws `HUDContent`, played by one `RequestPlayer`.

## Left out on purpose

- The agent, voice, models, permissions, onboarding, updates, action log and the Chinese texts. All texts are English through `String(localized:)`, ready for a String Catalog.
- In Skyfall, buttons that let it act take only a real mouse click, not one made by a program. Here they are plain buttons. A real agent needs that protection again.
- The panels show in screenshots. An agent that looks at the screen should hide them (`sharingType = .none`).

## Facts worth keeping

- Glass turns grey in a window that is not active. `HUDPanel` and `LiveGlassWindow` answer AppKit's undocumented `_hasActiveAppearance`. Without it, `LiveGlass.keepsTint` is false and drops paint their own color.
- The merge distance must be just above the gap (gap 6, merge 7). `Theme` keeps it that way.
- Never set `ignoresMouseEvents` on the HUD panel: without it, clicks pass between the drops.
- Each layer has its own `GlassEffectContainer`, and every drop that comes and goes a `glassEffectID`.
- When Stop leaves without Undo taking its place, it turns clear first, or its red runs through the island.
- A hosting view must not be a panel's own content view: SwiftUI then sizes the window against `PanelController` and the app crashes. `PanelContainer` is between them.
- An `orderOut` that fades still takes clicks, so the panels have no window animation.

- A new property of `DropletTheme` needs only a default value: saved themes are laid over the defaults.
- `BeadRows` wraps the steps. Their icons all have one width, or a bead could change its row when it is done.

- A state set while SwiftUI draws the window for the first time does not show: launch arguments are applied in `applicationWillFinishLaunching`.
- For pictures, start the app with `open -n ... --args`, one copy at a time: started directly it may get no window, and covered windows stop drawing. `--tour` goes through every state and prints its name.
- `FittingScroll` lets the steps give way when a style runs out of room; `PreviewStyleTests` checks that every state fits the smallest window.

- The pictures and videos of the README are in `docs/media`: the whole display on the normal desktop, other apps hidden, with the default look. `--live --demo` runs the Droplets, and `--over-desktop --style rail --demo` any other style. GitHub plays no video from the repository inside a README, so the first one is an animated WebP and the videos are links.

## Status

- **The style is not decided.** Droplets leads, but its user has noticed pain points in use. They have not said which yet: ask, do not guess.

- [x] Preview with four styles, all with the same 21 states and working buttons
- [x] Live overlay: typing, dragging, questions, details, stop, resume, undo, cursor, room for a click under the island
- [x] Verbose steps (on by default): every step under the island shows its name
- [x] Settings: colors, shape, motion, behavior, cursor
- [x] Tests (`swift test --no-parallel`; the panel tests need a real screen)
- [x] Named Droplets: app, code, folder, and the private repository `cjgaspari/droplets` on GitHub, branch `main`.
- [ ] App icon

## Decisions to confirm

Search the source for `CHOICE:`.
