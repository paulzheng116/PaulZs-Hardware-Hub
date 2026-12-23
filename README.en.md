# Hardware Hub

[简体中文](README.md) | English

A macOS menu bar app for your desktop hardware: see each device's local network address, start and stop its background services on your Mac, and check usage and logs.

<p align="center">
  <img src="screenshots/light-en.png" width="45%" alt="Light panel">
  <img src="screenshots/dark-en.png" width="45%" alt="Dark panel">
  <br>
  <sub>Light and dark mode (sample data)</sub>
</p>

Requires macOS 14+ and Swift 5.9+. Run `bash build.sh` to build `build/Hardware Hub.app`; add `--install` to install it in the Applications folder and open it.

The panel only shows devices that have been connected. A single device is shown directly; with more than one, switch between them in the drop-down menu.

The interface is available in English and Simplified Chinese. It follows the system language by default, and you can change it in Settings.

The gear at the bottom of the panel opens Settings: language, open at login, open without showing the window, and minimize to the menu bar when closing the window (on by default; it hides the Dock icon too).

## Supported devices

| Device | Project | Hub config |
| --- | --- | --- |
| ESP-Mosaico | [PaulZs-Mosaico](https://github.com/paulzheng116/PaulZs-Mosaico) | [mosaico.json](https://github.com/paulzheng116/PaulZs-Mosaico/blob/main/tools/hardware-hub/mosaico.json) |
| FoloToy AI Passport | [PaulZs-AI-Passport-Launcher](https://github.com/paulzheng116/PaulZs-AI-Passport-Launcher) | [passport.json](https://github.com/paulzheng116/PaulZs-AI-Passport-Launcher/blob/main/tools/hardware-hub/passport.json) |
| M5Stack Paper S3 | [PaulZs-PaperS3](https://github.com/paulzheng116/PaulZs-PaperS3) | [papers3.json](https://github.com/paulzheng116/PaulZs-PaperS3/blob/main/tools/hardware-hub/papers3.json) |

Put the matching JSON file in `~/.config/hardware-hub/` and fill in the board's MAC address. The board shows up once it joins the same Wi-Fi. For other hardware, write your own file in the format below.

## Configuration

No board or service is hard-coded in the Hub; everything is read from the JSON files in `~/.config/hardware-hub/`. Typically there is one file per board, and several boards can share a service. Changes take effect within a few seconds, no restart needed. "Config files" in Settings opens this folder.

Start from [`examples/my-board.json`](examples/my-board.json), or use the config that comes with the board's project.

**Devices: `devices`**

| Field | Description |
| --- | --- |
| `id`, `name` | Unique ID and display name (`name_en` for the English interface) |
| `mac` | Identifies the board on the local network, even if its IP changes. The board appears in the panel only after it has been seen |
| `ip` | Optional. Address to use until the board is first seen |
| `services` | The `label` of each service it uses |

**Services: `services`**. Background services managed by launchd. You need to set up `~/Library/LaunchAgents/<label>.plist` yourself first.

| Field | Description |
| --- | --- |
| `label`, `name` | launchd label and display name (`name_en` for the English interface) |
| `port`, `log` | Optional. Port to display and path of the log file |
| `usage` | Optional. Takes `value` (such as `views.0.total`) from the JSON at `url` or `file` and shows it as one line. `{value}` and `{limit}` in `format` are replaced with numbers. Also supports `scale`, `digits`, `compact` (K / M / B, or 万 / 亿 in Chinese), `date` (counts as 0 if it isn't today) and `every` (seconds between fetches) |
| `limit` | Optional. Turns a number in the plist's launch arguments into a stepper. The service restarts automatically after a change if it is running |
| `activity` | Optional. Reads the log to tell whether a device is in use. `start` is text from the line logged when the service starts. For long-lived connections set `online` and `offline`; for HTTP services set `"requests": true` |

`format` in both `usage` and `limit` can have a `format_en` counterpart for the English interface. Without `name_en` or `format_en`, `name` and `format` are used in both languages.

To check your config without opening the app:

```bash
"build/Hardware Hub.app/Contents/MacOS/HardwareHub" --check
```

Released under the MIT License.
