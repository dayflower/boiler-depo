# BoilerDepo

An unofficial macOS launcher that lists the games installed by Steam, filters them to those that run natively on Apple Silicon, and starts them directly without going through the Steam app. Rosetta is not required.

> [!NOTE]
> BoilerDepo is an unofficial, personal project. It is not affiliated with, endorsed by, or sponsored by Valve Corporation. Steam and the Steam logo are trademarks and/or registered trademarks of Valve Corporation in the U.S. and/or other countries.

## Motivation

I want to play Steam games on an Apple Silicon Mac without installing Rosetta. The Steam app itself can be installed without it, using a tool such as [steam-arm64-mac](https://github.com/i1rr/steam-arm64-mac), but launching games from it can still fail, even for games that support Apple Silicon. BoilerDepo finds those games and launches them directly.

## Build

Requires Xcode 26 or later. The app runs on macOS 14 or later.

```bash
./scripts/build-app.sh
```

The app is written to `dist/BoilerDepo.app`. Run the tests with `swift test`.

Run `make check` to lint the code with swift-format, which is included in Xcode, and `make format` to format it in place.

## Release

Run `./scripts/bump-version.sh patch` (or `minor`, `major`, or an explicit `X.Y.Z`) on `main` to open a version bump pull request. Merging it builds, signs and notarizes the app, publishes a GitHub Release, and updates the Homebrew tap.

## Usage

- Click a game to launch it.
- Turn off **Apple Silicon Only** to see every installed game.
- Game names are shown in your macOS language when Steam has a translation. Search matches the English name too.
- If a game contains several apps, the one Steam would launch is used. To change it, right-click it and use **App to Launch** to choose another one.
- Press Command-R to reload after installing or removing games.

## Keyboard and gamepad

| Action | Keyboard | Gamepad (Xbox names) |
| --- | --- | --- |
| Move the selection | Arrow keys | D-pad or left stick |
| Launch | Return | A |
| Open the action panel | Space | X |
| Close the panel | Esc | B |
| Toggle **Apple Silicon Only** | Command-Shift-A | Y |
| Search | Command-F, then Return to go back to the games | - |
| Reload | Command-R | In the action panel |

The action panel can also choose which app to launch and show the game in Finder. When a gamepad is connected, the bottom bar shows its buttons. Gamepad input is ignored while another app, such as a game, is in front.

## Tags and warnings

Tags show which architectures the game's executable supports: **Apple Silicon**, **Intel**, or both.

Warnings point out problems. Select a game or hover over it for details.

| Warning | Meaning | Can be launched |
| --- | --- | --- |
| Script or unknown format | The executable is not a Mach-O file, so its architectures are unknown. | Yes |
| Intel-only libraries | The executable supports Apple Silicon, but some bundled libraries do not. | Yes |
| No app found | The install folder contains no `.app`. | No |
| Damaged app | `Info.plist` or the executable is missing. | No |
| Not fully installed | Steam has not finished installing the game. | No |

## Limitations

- Translated names and the default app come from Steam's undocumented `appcache/appinfo` files. If they cannot be read, the English name and a guess based on app names are used.
- Installing and updating games is left to Steam.
- Achievements, online features and some games need the Steam client to be running and signed in.
- Steam Cloud saves may not sync, because Steam does not manage the launch.
- Games whose DRM requires launching from Steam are not supported.
- This launcher is a stopgap. Once the official Steam app fully supports Apple Silicon, it will no longer be needed.

## License

[MIT](LICENSE)
