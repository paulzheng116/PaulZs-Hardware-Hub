# Hardware Hub

简体中文 | [English](README.en.md)

在 macOS 菜单栏查看桌面硬件的局域网地址，启动、停止它们在 Mac 上的后台服务，看用量和日志。

<p align="center">
  <img src="screenshots/light.png" width="45%" alt="浅色面板">
  <img src="screenshots/dark.png" width="45%" alt="深色面板">
  <br>
  <sub>浅色与深色模式（示例数据）</sub>
</p>

需要 macOS 14+ 和 Swift 5.9+。运行 `bash build.sh` 生成 `build/Hardware Hub.app`，加上 `--install` 会安装到应用程序目录并打开。

面板只显示连上过的设备：一台就直接显示，多台可以在下拉菜单里切换。

界面有简体中文和英文，默认跟随系统语言，可以在设置里切换。

面板底部的齿轮是设置：语言、登录时打开、打开时不弹出窗口、关闭窗口时最小化到菜单栏（默认开，Dock 图标也会收起）。

## 已支持的设备

| 设备 | 项目 | Hub 配置 |
| --- | --- | --- |
| ESP-Mosaico | [PaulZs-Mosaico](https://github.com/paulzheng116/PaulZs-Mosaico) | [mosaico.json](https://github.com/paulzheng116/PaulZs-Mosaico/blob/main/tools/hardware-hub/mosaico.json) |
| FoloToy AI Passport | [PaulZs-AI-Passport-Launcher](https://github.com/paulzheng116/PaulZs-AI-Passport-Launcher) | [passport.json](https://github.com/paulzheng116/PaulZs-AI-Passport-Launcher/blob/main/tools/hardware-hub/passport.json) |
| M5Stack Paper S3 | [PaulZs-PaperS3](https://github.com/paulzheng116/PaulZs-PaperS3) | [papers3.json](https://github.com/paulzheng116/PaulZs-PaperS3/blob/main/tools/hardware-hub/papers3.json) |

把对应的 JSON 放进 `~/.config/hardware-hub/`，填上板子的 MAC，板子连上同一个 Wi-Fi 后就会出现。别的硬件照下面的格式写一份也能用。

## 配置

Hub 的代码里没有写死任何板子或服务，全部从 `~/.config/hardware-hub/` 里的 JSON 读。一般一块板子一个文件，几块板子可以共用一个服务；改完几秒内生效，不用重启。设置里的「配置文件」可以打开这个目录。

从 [`examples/my-board.json`](examples/my-board.json) 开始改，或者直接用板子项目自带的配置。

**设备 `devices`**

| 字段 | 说明 |
| --- | --- |
| `id`、`name` | 唯一标识、显示名称（英文界面用 `name_en`） |
| `mac` | 用来在局域网里认板子，IP 变了也能找到；认到过才会显示在面板上 |
| `ip` | 可选，第一次见到它之前先用的地址 |
| `services` | 用到的服务的 `label` |

**服务 `services`**：由 launchd 管理的后台服务，`~/Library/LaunchAgents/<label>.plist` 要自己先配好

| 字段 | 说明 |
| --- | --- |
| `label`、`name` | launchd 标签、显示名称（英文界面用 `name_en`） |
| `port`、`log` | 可选，显示的端口、日志文件路径 |
| `usage` | 可选，从 `url` 或 `file` 的 JSON 里取 `value`（如 `views.0.total`）显示成一行。`format` 里的 `{value}`、`{limit}` 会换成数字；还可以用 `scale`、`digits`、`compact`（万 / 亿，英文界面是 K / M / B）、`date`（不是今天就当 0）、`every`（多少秒拉一次） |
| `limit` | 可选，把 plist 启动参数里的一个数字做成步进器，改完自动重启服务 |
| `activity` | 可选，从日志看设备在不在用。`start` 是服务启动时那行里的字；长连接给 `online`、`offline`，HTTP 服务给 `"requests": true` |

`usage` 和 `limit` 里的 `format` 都可以再写一份 `format_en` 给英文界面用；没写就用 `format`。

检查配置写得对不对，不用开界面：

```bash
"build/Hardware Hub.app/Contents/MacOS/HardwareHub" --check
```

代码采用 MIT 许可。
