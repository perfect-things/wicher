> [!CAUTION]
> This is a vibe-coded app.
> You should not use it if you don't understand the risk!

> [!NOTE]
> I developed this for fun and personal use.
> I will also not accept contributions, issues or feature requests.

<hr>

# wicher

A tiny macOS **window switcher**: an ⌘Tab-style HUD that lists *windows*, not just apps, with type-to-search.

<img src="Resources/icons.png" alt="Icons view" width=800>

<a href="Resources/list.png"><img src="Resources/list.png" alt="List view" height=140></a>
<a href="Resources/settings-general.png"><img src="Resources/settings-general.png" alt="Settings: General" height=140></a>
<a href="Resources/settings-appearance.png"><img src="Resources/settings-appearance.png" alt="Settings: Appearance" height=140></a>
<a href="Resources/settings-switchers.png"><img src="Resources/settings-switchers.png" alt="Settings: Switchers" height=140></a>
<a href="Resources/settings-exceptions.png"><img src="Resources/settings-exceptions.png" alt="Settings: Exceptions" height=140></a>




## Install

```sh
brew install --cask perfect-things/tap/wicher
```

Or grab the `.dmg` from [Releases](https://github.com/perfect-things/wicher/releases).
Wicher is self-signed, not notarized: the first launch of a downloaded copy needs
**System Settings → Privacy & Security → Open Anyway** (Homebrew installs skip this).
Apple Silicon, macOS 26+. Needs only **Accessibility** access (no Screen Recording).

## Usage

- **⌥Tab** opens the switcher; hold ⌥ and tap Tab to cycle, release ⌥ to switch.
  **⇧⌥Tab** cycles backward, **Esc** cancels. Arrow keys, scroll and the mouse work too.
- **Type** to fuzzy-search window titles and app names; **Esc** clears the search.
- **⌥\`** shows only the current app's windows.
- Add more switchers, each with its own shortcut and filters, in **Settings**
  (menu-bar icon, or ⌘, while the switcher is open). Any chord can be recorded,
  including ⌘Tab — it replaces the system shortcut while wicher runs.
- Each switcher shows a **List** of windows or a row of **Icons**, like ⌘Tab; each
  layout has its own sizes in **Settings → Appearance**.
- **Appearance**: each layout has a live, to-scale preview, and its own background and
  selection highlight for Light and Dark mode — Glass, Clear glass, Frosted glass, Blurred or Solid,
  each with a tint. With the theme on System, both modes are shown side by side.
- **Badges**: icons show the app's notification badge from the Dock ("Show badges", on by
  default, per layout).

## Build

```sh
scripts/build.sh    # produces Wicher.app
swift test          # unit tests
open Wicher.app
```

Or use the `justfile` (`just` lists the tasks). Run
`scripts/make-signing-identity.sh` once so the Accessibility grant survives
rebuilds; otherwise the app is ad-hoc signed and macOS re-asks each time.

## License

[GPL-3.0-or-later](LICENSE)
