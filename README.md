# Pipit

Pipit turns a sentence into a Mac menu bar widget. Try it live, then keep it running with [xbar](https://github.com/matryer/xbar) or [SwiftBar](https://github.com/swiftbar/SwiftBar).

**[Download Pipit for Mac](https://github.com/stillloom/pipit/releases/latest/download/Pipit.dmg)** · macOS 14 or later · Apple silicon and Intel

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/clock-dark.png">
  <img src="docs/clock.png" width="760" alt="Pipit showing Tokyo and London in the menu bar, with the date and local time in the open menu">
</picture>

## Make a world clock

1. Open the disk image and drag Pipit to Applications.
2. Open Pipit, type **Time in Tokyo and London** and click **Make**.
3. Choose **Try in Menu Bar**. Click the clocks to see the date and your local time.

That preview lasts until you leave the editor. No account, API key or other app required.

To keep the widget running after you quit Pipit, install [xbar](https://github.com/matryer/xbar/releases) or [SwiftBar](https://github.com/swiftbar/SwiftBar/releases). Choose **Add to xbar** or **Add to SwiftBar** in Pipit. For SwiftBar, select the same plugin folder in both apps.

## Other widgets to try

| Try typing | What you get |
| --- | --- |
| Days until 2030-01-01 | A countdown in calendar days |
| Moon phase | The moon’s shape and approximate illumination |
| Free disk space | Available storage, with battery and uptime in the menu |
| Year progress | A small progress bar and the percentage of the year elapsed |

These work offline. Pick any of the [ten built-in widgets](Sources/PipitCore/Gallery) to edit its title, menu and refresh interval.

For more flexible requests, open **Settings** and choose Claude or OpenAI with your own API key, or select a model running in [Ollama](https://ollama.com) on your Mac. Try **“Show the temperature in Lisbon, with wind speed in the menu.”** Pipit shows the feed address before you load it.

## Custom scripts

Choose **File → Custom Script** and open **Office Hours Example**. The menu bar shows how many of four offices are open. Click it to see local times, with closed offices grouped under *After hours*.

Change the cities by hand, ask a model to revise the script or start with your own code. Custom scripts can combine several feeds, call local tools and build nested menus. See the [xbar plugin guide](https://github.com/matryer/xbar-plugins/blob/main/CONTRIBUTING.md) and [SwiftBar plugin API](https://github.com/swiftbar/SwiftBar#plugin-api).

**Read custom scripts before installing them.** Pipit shows the code for review. Once installed, xbar or SwiftBar can run it immediately with your access to files and the network. Manage custom scripts in your menu bar app’s plugin folder.

## Share a widget

Choose **File → Export Widget** to save a `.pipit` file. A friend can open it in Pipit and try it before installing. For a shared gallery, choose the same synced folder in **Settings → Gallery** on each Mac, then use **Share to Folder** from the widget’s menu.

[Contribute a widget](CONTRIBUTING.md) to the public gallery or [read the file format](docs/widgets.md).

## Privacy

- **Built-in** works on your Mac. A widget with a web feed contacts that address on each refresh.
- **Claude, OpenAI and Ollama** receive your request and the widget or script you ask them to revise. Remove secrets before sending code. Pipit stores API keys in Keychain.
- **Standard widgets** use a fixed renderer. The model supplies data fields and labels. Installed widgets need no model connection.

## Build from source

You’ll need macOS and Xcode 16 or later.

```sh
git clone https://github.com/stillloom/pipit.git
cd pipit
Scripts/swift test
Scripts/build
open dist/Pipit.app
```

[MIT license](LICENSE) · [Stillloom](https://github.com/stillloom)
