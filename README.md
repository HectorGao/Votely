# Votely

**说一句，钉在 Mac 桌面上。** 按住 **⌃⌥V** 说「一分钟后提醒我喝水」，松开后，桌面留下「喝水」，到点弹出提醒卡。也能用 **⌃⌥N** 打字。

[下载 Mac 版](https://github.com/HectorGao/Votely/releases/latest) · [看翻页动图](docs/screenshots/stack-turn.gif) · Apple 芯片 · macOS 26 及以上 · 普通话本机转写

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/desktop-dark.png">
  <img src="docs/screenshots/desktop-light.png" width="348" alt="三张错开的便签，橙色、黄铜色和雾蓝色标出各自的时间">
</picture>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/completed-dark.png">
  <img src="docs/screenshots/completed.png" width="396" alt="按日期回看已完成的便签，可展开全文或恢复">
</picture>

## 一眼看清接下来要做的事

- **一叠看三张**　拖住顶部点阵，在另一张中央稍停后松开。滚轮或双指上下翻页，点下方摘要直接跳转。每张都有编号，可以单独完成。
- **时间写在纸边**　超过 24 小时用雾蓝，24 小时内用黄铜，最后一小时转为陶橙，到点变为酒红。只设截止会变色，明确设置提醒才弹卡。支持[每天、工作日和每周重复](docs/screenshots/repeat.png)。
- **就在纸上改**　[双击正文](docs/screenshots/inline.png)，按 **⌘↩** 保存，**Esc** 取消。点月亮[只看这一张](docs/screenshots/focus.png)，完成后可撤销或从「已完成」恢复。
- **一键让出桌面**　点[菜单栏图标](docs/screenshots/library.png)收起、显示或切换全部置顶，也能按住 **⌥** 点图标直接收放。全部置顶默认开启，关闭后保留单张图钉。

## 试着说

| 你说 | Votely 会做什么 |
| --- | --- |
| 给花浇水，半个小时之后提醒我 | 30 分钟后提醒 |
| 把报价单发给小林，明天下午五点之前提醒我 | [填入明天 16:45](docs/screenshots/spoken-time.png)，默认提前 15 分钟 |
| 明天下午三点开会，提前半小时提醒我 | 保留会议时间，14:30 提醒 |
| 给花浇水，十分钟后提醒我；明天下午五点前交稿；给录音笔买电池 | [逐条核对](docs/screenshots/split.png)，再拆成一叠 |

## 安装与设置

解压 ZIP，把 `Votely.app` 放入「应用程序」并打开。每次安装或升级首次启动都会准备[三张示例](docs/screenshots/welcome.png)，可以一起收起。改写过的示例会变成你的便签。

从菜单栏齿轮打开[设置](docs/screenshots/settings.png)。在「提醒与时间」点「试一下提醒卡」，3 秒后即可预览。Votely 运行时即使收起便签也会[弹卡](docs/screenshots/reminder.png)。退出后依赖 macOS 系统通知，请开启通知权限。

**0.3 及更早版本需手动升级一次。** 从 0.4 起，默认在启动时及运行期间每小时检查 GitHub 正式版。验证更新清单和安装包签名后，空闲时自动重启安装。在「软件更新」里可以手动检查。若只保留自动检查，有新版本时菜单栏会出现下载图标。

无需账号，不保存录音。便签和草稿保存在 `~/Library/Application Support/Votely/board.json`，未额外加密。首次口述需要麦克风权限，系统可能需要下载中文语音资源。

试用包使用本地临时签名，未经 Apple 公证，macOS 可能阻止打开。请先核实来源并参阅 [Apple 的说明](https://support.apple.com/zh-cn/102445)。

<details>
<summary>从源码构建与测试</summary>

使用 Swift 6.2 及以上和 macOS 26 或更新的 SDK。SwiftPM 会获取 [Sparkle 2.11.0](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.0)。

```sh
./script/build_and_run.sh
./script/test.sh
./script/build_and_run.sh --smoke
./script/build_and_run.sh --check-controls
./script/build_and_run.sh --check-stack
./script/build_and_run.sh --check-minute
python3 script/check_update.py
```

窗口测试使用隔离的应用和示例数据。计时测试实际等待一分钟，已安装相应资源时使用合成语音。更新测试使用本地回环地址和临时签名的测试包。测试不会打开麦克风或发送系统通知。

</details>
