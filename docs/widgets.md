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

## How installation works

Pipit validates the file, encodes the data and appends a fixed renderer to produce an executable `pipit-name.1m.sh` file. It uses tools included in macOS. You can close Pipit after installation. The host app runs the script on the schedule in the filename.

Only install executable plugins you trust. A `.sh` file from someone else can run arbitrary commands. Prefer sharing `.pipit` files so your own copy of Pipit builds the plugin.
