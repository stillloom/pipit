# Pipit

Describe a widget and Pipit puts it in your Mac’s menu bar. Make a clock or a countdown offline, [use your Claude or ChatGPT plan](#use-your-claude-or-chatgpt-plan) or [write a custom script](#custom-scripts).

**[Download Pipit for Mac](https://github.com/stillloom/pipit/releases/latest/download/Pipit.dmg)** · macOS 14 or later · Apple silicon and Intel

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/clock-dark.png">
  <img src="docs/clock.png" width="760" alt="Pipit showing Tokyo and London in the menu bar, with the date and local time in the open menu">
</picture>

## Make a world clock

1. Open the disk image and drag Pipit to Applications.
2. Open Pipit, type **Time in Tokyo and London** and click **Make**.
3. Click **Add to Menu Bar**. Click the clocks at the top of your screen to see the date and your local time.

You can close the window. Pipit keeps your widgets running until you quit and brings them back when you reopen it. In **My Widgets**, click a widget to edit it or use the switch to turn it off.

## Other widgets to try

| Try typing | What you get |
| --- | --- |
| Days until 2030-01-01 | A countdown in calendar days |
| Moon phase | The moon’s shape and approximate illumination |
| Free disk space | Available storage, with battery and uptime in the menu |
| Year progress | A small progress bar and the percentage of the year elapsed |

These work offline. Pick any of the [ten built-in widgets](Sources/PipitCore/Gallery) to edit its title, menu and refresh interval.

## Use your Claude or ChatGPT plan

Already signed in through Terminal? Click **Built-in** below your request and choose **Claude Code** or **Codex**. Once Pipit confirms your sign-in, click **Done**. You can make and revise widgets and custom scripts without an API key.

Try **“Show the temperature in Lisbon, with wind speed in the menu.”** Pipit shows the feed address before you load it.

For first-time setup, install one of these tools and sign in through Terminal.

| Install | Run in Terminal | Sign in with |
| --- | --- | --- |
| [Claude Code](https://code.claude.com/docs/en/setup) | `claude auth login` | [Your Claude account](https://support.claude.com/en/articles/15036540-use-the-claude-agent-sdk-with-your-claude-plan) |
| [Codex](https://developers.openai.com/codex/cli/) | `codex login` | [ChatGPT](https://developers.openai.com/codex/auth/) |

Requests count toward your plan’s usage limits. Pipit checks your sign-in before each request and stops if the tool is using an API key.

Choose a model in **Settings → Model** or leave the choice to Claude Code or Codex. To switch while you work, click the model name beside your request. For a custom model ID, choose **Other…** in Settings.

For a second account or a custom installation, open **Settings → Options**. You can choose the command or select the account folder you use for `CLAUDE_CONFIG_DIR` or `CODEX_HOME`.

If Pipit can’t find Node.js, run `node -p 'process.execPath'` in Terminal. Copy the path, click **Choose Node.js…** in Pipit, press **⇧⌘G** and paste it. Your existing sign-in still works.

For a local model, choose [Ollama](https://ollama.com) in **Settings**. For API billing, choose **Claude API** or **OpenAI API** and add your key.

## Custom scripts

Choose **File → Custom Script**. Describe what you want, open a saved script or try **Office Hours Example**. The example counts how many of four offices are open. Click the count to see local times, with closed offices grouped under *After hours*.

**Read the code before you run it.** A custom script can change files and send data over the network. If you trust it, choose **Add to Menu Bar… → Run and Add**. Pipit runs the script immediately and shows the result in the window and the menu bar.

To revise it, open **My Widgets**, select the widget and click **Edit Script**. The last approved version keeps running while you edit. Pipit saves its own copy, so changing the original file won’t change your widget.

Scripts can combine feeds, call local tools and build [menus with colors, links and submenus](docs/widgets.md#custom-scripts).

## Already using xbar or SwiftBar?

Pipit runs widgets on its own. To keep using [xbar](https://github.com/matryer/xbar) or [SwiftBar](https://github.com/swiftbar/SwiftBar), choose it in **Settings → Run new widgets in**. For SwiftBar, select the same plugin folder in both apps. Existing plugins stay where they are.

## Share a widget

Choose **File → Export Widget** to save a `.pipit` file. A friend can open it in Pipit and try it before installing. For a shared gallery, choose the same synced folder in **Settings → Gallery** on each Mac, then use **Share to Folder** from the widget’s menu.

[Contribute a widget](CONTRIBUTING.md) to the public gallery or [read the file format](docs/widgets.md).

## Privacy

- **Built-in** works on your Mac. A widget with a web feed contacts that address on each refresh.
- **Your chosen model** receives your request and the widget or script you ask it to revise. Remove secrets before sending code.
- **Claude Code and Codex** handle sign-in on your Mac. Pipit runs the installed command in an empty temporary folder and passes your request through standard input. It never reads your login tokens.
- **API keys** you enter in Pipit go into macOS Keychain.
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
