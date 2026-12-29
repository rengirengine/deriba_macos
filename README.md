# Deriba for macOS

The Mac app runs the `deriba` program and displays its JSON documents, but it does not link its code or read its data files. The documentation of `deriba`, including [json.md](../deriba_cli/wiki/json.md), is in the repository `deriba_cli`, which must be in the same directory as this one.

## Run

The app requires macOS 26 and Xcode 27. The Command Line Tools alone cannot build it.

```bash
swift run Deriba --demo
```

`--demo` displays invented measurements with an outage and a weak Wi-Fi signal. It does not require `deriba` and does not change your configuration.

```bash
swift run Deriba
```

Development builds run `../deriba_cli/bin/deriba`, which `make build` creates in `deriba_cli`. Set `DERIBA_PROGRAM` to use another copy. Repeat `make build` if the app reports a missing document.

The app from the website and the command line share `~/.config/deriba/config`. If you wrote this file yourself, the app displays your targets without changing them, until you choose to manage them in the settings. It then saves your file as `config.before-app` in the same folder.

## Test

```bash
swift test
```

`Tests/quick.sh` runs the same tests in several processes. Some tests call the `deriba` program with read-only commands or a temporary folder. Set `DERIBA_WITHOUT_PROGRAM=1` to skip them.

`GraphPictureTests` compares the graphs with the pictures in `Tests/DeribaTests/Pictures`. A failed test prints the folder that contains the new pictures and their differences. After an intended change, record them again:

```bash
DERIBA_RECORD_PICTURES=1 swift test --filter GraphPictureTests
```

GitHub runs the tests and the App Store archive after each push to `main` and for version tags. Pull requests do not start this workflow because a minute on a Mac costs ten times as much as on Linux. You can start it for a branch in the Actions tab. The secret `DERIBA_READ_TOKEN` gives the workflow access to `deriba_cli`. [release.md](../deriba_cli/wiki/developers/release.md) explains how to create it.

## Structure

The folders of `Sources/Deriba` are layers. New code should use only its own layer and the layers above it in this table. A few older types do not follow this rule, such as `DashboardChoice` and `ExportOffer`.

| Folder | Contents |
|---|---|
| `Retro` | commands of `deriba`, their documents, and the demo data |
| `Model` | state of the app, preferences, license |
| `Components` | shared views, words and number formats |
| `Graphs` | graphs and their drawing code |
| `Places` | pages of the sidebar |
| `Window`, `MenuBar`, `Settings`, `Help`, `App` | windows and menus |

`wiki/update.sh` in `deriba_cli` writes the JSON files in `Help`. Edit the wiki instead of these files.

### Add a graph

1. Add a type that conforms to `Graph` in `Graphs`, and add its `spec` to `GraphCatalogTests`.
2. Implement `drawing(of:context:)` with `TimePlot` for a time axis or `PiecePlot` for separate elements. Use the colors of `Inks` and the shapes of `Stage`.
3. Place `GraphSlot(YourGraph(...))` on a page. The slot loads the document, displays empty and failed states, and provides the export and the VoiceOver description.
4. Add the graph to `GraphPictureTests` and record its pictures.

Drawings must not depend on color alone: add a word, a number or a shape to each meaning. With Reduce Motion, they must display the final state at once.

### Add a page

Add a case to `Place` with its `SidebarItem`, write the view with `PlacePage`, and add it to `PlaceView`. Set the minimum width of the page with `smallestPageSize`, because a minimum width for the whole window breaks the layout of the sidebar and the inspector on macOS 27.

### Add a setting

Add the key and the default value to `Preferences` and a row to a pane in `Settings`. Objects in `Model` must read the `UserDefaults` that `AppModel` passes to them, because the demo and the tests keep their settings in memory. Settings for targets and notifications belong to `MeasurementPlan`, from which the app writes the configuration of `deriba`.

### Use another command

Add the command to `RetroCommand`, its document to `Retro/Documents`, a method to `Retro`, and an answer to `DemoRetroRunner`. Read the JSON output only, because the text output can change. If `deriba` recommends the command to users, add it to `AdvisedAction` and `Advice` so that the app displays a button.

## License

All functions are available for 14 days. Afterwards, measurements older than 24 hours, the report for the internet provider, questions, and automatic repairs require the full version. `Model/License.swift` contains these rules.

The App Store app sells the full version with StoreKit (`Model/Store.swift`). Other builds use the result of `deriba license --json`. Development builds do not lock anything because they do not contain the public key for licenses. To test purchases, run the app in Xcode, which uses the products in `AppStore/Deriba.storekit`.

## App Store

`AppStore/Deriba.xcodeproj` compiles the same sources and embeds `deriba` with `embed.sh` from `deriba_cli`.

1. Run `make build` in `deriba_cli`.
2. Create `AppStore/Local.xcconfig` with the values that `AppStore/Deriba.xcconfig` describes.
3. Open the project in Xcode and run the app.

```bash
AppStore/archive.sh
```

This script lists missing certificates and settings, and then creates the package. Add `--upload` to send it to App Store Connect. The archive fails if an embedded program requires a newer version of macOS than the app.

[Listing.md](AppStore/Listing.md) contains the texts for App Store Connect and the steps before the submission. Without a developer account, only the build, the archive script and the purchases in the StoreKit test session have been tested. The sandboxed recorder, its login agent, notifications and the upload still have to be tested with a signed build.
