# Hardware Hub

在 macOS 菜单栏查看 Mosaico、Paper S3 和 AI Passport 的局域网地址、桥接进程与日志。

<p align="center">
  <img src="screenshots/light.png" width="45%" alt="浅色面板">
  <img src="screenshots/dark.png" width="45%" alt="深色面板">
  <br>
  <sub>浅色与深色模式（示例数据）</sub>
</p>

需要 macOS 14+ 和 Swift 5.9+。在 `Sources/HardwareHub/Services.swift` 的 `DeviceDef` 中将示例 MAC 地址换成自己的设备地址。可选的 hint 用作首次连接前的 IP 提示。

运行 `bash build.sh` 生成 `build/Hardware Hub.app`。加上 `--install` 会安装到应用程序目录并打开。

## 配套服务

请单独配置下列 launchd 服务，日志放在 ~/Library/Logs。仅在可信局域网使用。

| 服务 | launchd 标签 | 端口 | 日志 |
| --- | --- | --- | --- |
| [Grok 语音](https://github.com/paulzheng116/PaulZs-Mosaico/tree/main/tools) | com.paulz.potato-grok-bridge | 47823 | potato-grok-bridge.log |
| [Passport 数据](https://github.com/paulzheng116/PaulZs-AI-Passport-Launcher/blob/main/tools/passport_bridge.py) | com.paulz.passport-bridge | 47822 | passport-bridge.log |

另见 [Paper S3](https://github.com/paulzheng116/PaulZs-PaperS3)。代码采用 MIT 许可。
