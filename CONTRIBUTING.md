# Share a widget

Choose **File → Export Widget** in Pipit to save a `.pipit` file. Open the file on another Mac to preview it. You can also put it in a synced folder and choose that folder in **Settings → Gallery** on both Macs.

## Add it to the public gallery

1. Check the file in a text editor. Remove personal labels, locations you want to keep private, identifiers and credentials. Everyone can read the full URL of a web feed.
2. Add the file to [Sources/PipitCore/Gallery](Sources/PipitCore/Gallery) with a short, lowercase filename. Include the next two-digit number at the start to set its position.
3. Run `Scripts/swift test`. For a feed, also load the preview yourself. Explain where the data comes from, the refresh rate and how to check it.
4. Open a pull request. Use one example of the actual menu bar text in your description.

Gallery submissions should work on a clean Mac without extra software or an account. Keep titles short. Give each menu row a reason to be there. Skip replicas of existing widgets that only change a city or a label.

The app bundles accepted widgets at build time. A shared folder updates when Pipit becomes active. Opening a file never installs it.

## Develop Pipit

Use macOS 14 or later with Xcode 16 or newer. Run `Scripts/swift run Pipit` for development and `Scripts/build` to package a local app. The package has no third-party dependencies.

`Scripts/swift test` uses local stand-ins for Claude Code and Codex. To generate and preview a Tokyo clock with each signed-in tool, run `PIPIT_TEST_SUBSCRIPTIONS=1 Scripts/swift test --filter testLiveLoginAndClockWhenRequested`. This uses one request on each account.

The renderer in [Renderer.js](Sources/PipitCore/Renderer.js) runs under the JavaScript for Automation interpreter in macOS. It must stay self-contained. Changes to its bytes affect which older plugins Pipit recognizes as its own. Keep [the field reference](docs/widgets.md), validation, model instructions and tests in sync.
