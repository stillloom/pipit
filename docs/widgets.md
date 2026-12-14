# Widget files

A `.pipit` file is UTF-8 JSON. Here is a complete example.

```json
{
  "name": "Tokyo time",
  "title": "TYO {time:Asia/Tokyo}",
  "menu": ["{weekday:Asia/Tokyo}, {date:Asia/Tokyo}", "Local time   {time}"],
  "interval": "1m"
}
```

The four fields above are required. Use up to ten rows. Pipit adds a Refresh item. The optional `source` and `link` fields accept HTTPS URLs. A link adds a menu item that opens the page in your browser.

Refresh intervals are `10s`, `1m`, `5m`, `15m`, `30m` and `1h`. Pick five minutes or longer for a web feed.

## Fields

| In the template | In the menu bar |
| --- | --- |
| `{time}`, `{time12}` | Local clock in 24-hour or 12-hour time |
| `{date}`, `{weekday}` | Local date or day of the week |
| `{time:Asia/Tokyo}` | A clock in another time zone. Date, weekday and time12 take the same argument. |
| `{week}`, `{yearDay}`, `{daysLeft}` | ISO week, day of the year or days remaining after today |
| `{days:2030-01-01}`, `{since:2020-01-01}` | Calendar days until or since a date |
| `{day}`, `{month}`, `{year}`, `{workday}` | Percentage elapsed. The workday runs from 09:00 to 17:00. |
| `{dayBar}`, `{yearBar}`, `{workBar}` | Eight ticks showing progress |
| `{moon}`, `{phase}`, `{illumination}` | Approximate moon symbol, phase and illuminated fraction |
| `{battery}`, `{power}`, `{free}`, `{uptime}` | Battery charge, power source, available storage or time since startup |
| `{json:items.0.price}`, `{round:items.0.price}` | First item's price from your feed, as returned or rounded to an integer |

## Web feeds

Use a public HTTPS endpoint that returns JSON directly. Pipit supports one GET request, no sign-in and no redirects. For example, a feed returning `{"current":{"temperature":17.8}}` can drive a title of `{round:current.temperature}°`. Use the actual URL in `source`. Never put keys in a URL. Every recipient of a widget can read the full address.

Review the address before loading a preview or installing a widget. Each refresh contacts that server from your Mac. The server sees the request, including your IP address. Field values are rendered as plain text. A feed that times out, changes shape or returns too much data shows an unavailable reading.

## How widgets run

Pipit validates each definition and renders it with tools included in macOS. **Add to Menu Bar** keeps the widget running in Pipit, even with the window closed. You can pause it in **My Widgets**.

For xbar or SwiftBar, **File → Export Plugin** combines the definition and the renderer in an executable file such as `pipit-name.1m.sh`. The other app reads the schedule from the filename.

Only install executable plugins you trust. A `.sh` file from someone else can run arbitrary commands. Prefer sharing `.pipit` files so your own copy of Pipit builds the plugin.

## Custom scripts

Open **File → Custom Script**. Give the script a name, choose a refresh interval and write or paste the code. The first line of output goes in the menu bar. A line containing `---` starts the menu. Here’s a clock with a submenu.

```sh
#!/bin/sh
echo "NY $(TZ=America/New_York /bin/date +%H:%M)"
echo '---'
echo 'Other offices'
echo "--London  $(TZ=Europe/London /bin/date +%H:%M)"
echo "--Tokyo   $(TZ=Asia/Tokyo /bin/date +%H:%M)"
echo '---'
echo 'Refresh | refresh=true'
```

Prefix a row with `--` for each level of nesting. Use another `---` for a separator. After a vertical bar, add space-separated attributes such as `color=green`, `color=#147A4E`, `href=https://example.com` or `refresh=true`. Pipit opens HTTPS links on click and ignores shell commands in menu attributes.

Pipit runs the approved script with your user account in an empty temporary directory. Use absolute paths for local files. Keep each run under 15 seconds and print up to 500 rows of UTF-8 text. A script can read or change files and contact the network. Review the entire script before you approve it.
