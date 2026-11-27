# MacVoice

macOS 上用键盘快捷键控制 Redmi A27u（Type-C 版）显示器音量的小工具。

## 背景

Mac mini 通过雷雳口连接 A27u 的 Type-C 口，耳机接在显示器的 3.5mm 口上时，macOS 看到的音频输出设备是 `Mi Monitor`。该设备没有软件音量属性，因此系统音量键只会弹出悬浮窗，无法真正调节音量。本程序通过 DDC/CI（VCP 0x62）直接控制显示器的音量。

## 环境要求

- Apple Silicon Mac（使用 `IOAVService` 的 DDC/CI 通道）
- macOS 13 或更高版本
- 显示器菜单中开启 DDC/CI
- 音频输出设备为显示器（程序会自动把 `Mi Monitor` 设为默认输出）

## 安装

```sh
cd /Volumes/Seagate/workspace/code/macVoice
./install.sh
```

安装会：

- 编译 Swift 源码
- 把带图标的 `MacVoice.app` 安装到 `~/Applications/MacVoice.app`，并注册到 Launchpad
- 不再注册开机自启的 LaunchAgent；重启系统后服务不会自动运行
- 注册日志清理任务 `com.scorpion.macvoice.logclean`（每天 03:00 清空日志）
- 生成默认配置文件 `~/Library/Application Support/MacVoice/config.json`

卸载：

```sh
./install.sh uninstall
```

## 使用

在 Launchpad 中点击 **MacVoice** 图标启动服务。启动后菜单栏会出现一个喇叭图标，点开可以勾选或取消“开机自启”：

- 勾选“开机自启”：以后登录系统时自动启动服务
- 不勾选：只有手动点击 MacVoice 图标时才会启动服务

服务启动后，直接按键盘上的音量键即可：

| 按键 | 功能 |
| --- | --- |
| Fn + F9 | 静音 / 取消静音 |
| Fn + F10 | 音量减少 |
| Fn + F11 | 音量增加 |

备用快捷键（当音量键无法被接管时可用）：

| 按键 | 功能 |
| --- | --- |
| Control + Option + ↑ | 音量增加 |
| Control + Option + ↓ | 音量减少 |
| Control + Option + M | 静音切换 |

每次调节会在屏幕右上角显示一个仿系统风格的音量条和百分比。

## 命令行

```sh
./macvoice                    # 启动后台服务（等同 --daemon）
./macvoice --daemon           # 启动后台服务
./macvoice --devices          # 列出音频输出设备
./macvoice --status           # 查看当前音量与工作模式
./macvoice --set 65           # 设置音量为 65%
./macvoice --mute             # 静音
./macvoice --unmute           # 取消静音
./macvoice --toggle           # 切换静音
./macvoice --ddc              # 读取显示器 DDC/CI 音量
./macvoice --ddc-set 65       # 直接通过 DDC/CI 设置显示器音量
./macvoice --config           # 查看配置文件路径和内容
./macvoice --watch-keys 30    # 诊断：记录按键代码 30 秒
./macvoice --autostart on     # 开启开机自启
./macvoice --autostart off    # 关闭开机自启
./macvoice --help             # 查看帮助
```

## 配置

配置文件：`~/Library/Application Support/MacVoice/config.json`

```json
{
  "autoSwitchToMonitor": true,
  "deviceNameKeywords": ["a27u", "redmi", "mi monitor"],
  "interceptSystemVolumeKeys": true,
  "showHUD": true,
  "volumeStep": 0.05,
  "volumeUp": {
    "keyCode": 126,
    "modifiers": ["control", "option"]
  },
  "volumeDown": {
    "keyCode": 125,
    "modifiers": ["control", "option"]
  },
  "mute": {
    "keyCode": 49,
    "modifiers": ["control", "option"]
  }
}
```

- `volumeStep`：每次按键的音量步长，`0.05` 表示 5%
- `showHUD`：是否显示右上角音量浮窗
- `autoSwitchToMonitor`：检测到显示器时自动设为默认输出
- `deviceNameKeywords`：用于识别显示器音频设备的名称关键词
- `interceptSystemVolumeKeys`：是否接管键盘自带音量键
- `volumeUp` / `volumeDown` / `mute`：备用快捷键，使用 macOS 虚拟键码

修改配置后，退出 MacVoice 再从 Launchpad 重新启动即可生效。如果已有一个实例在运行，重复启动会直接退出，不会开第二个。

## 日志

- 标准输出：`~/Library/Logs/MacVoice/stdout.log`
- 标准错误：`~/Library/Logs/MacVoice/stderr.log`
- 每天 03:00 由 `com.scorpion.macvoice.logclean` 自动清空，不会长期占用磁盘

## 故障排查

- 按音量键没有反应：确认显示器菜单已开启 DDC/CI，运行 `./macvoice --ddc` 看能否读到音量
- 音量变化但耳机没变化：部分显示器的 3.5mm 口是固定电平，不受显示器音量控制，只能使用显示器 OSD 或把耳机直插 Mac
- 出现两个音量弹窗：说明音量键未被接管，退出并从 Launchpad 重新启动；必要时在系统设置 > 隐私与安全性 > 辅助功能中勾选 `~/Applications/MacVoice.app`
- 查看按键代码：`./macvoice --watch-keys 30`，然后按音量键

## 许可证

Apache License 2.0，详见 [LICENSE](LICENSE)。
