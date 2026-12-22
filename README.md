# Votely

**说一句，钉在 Mac 桌面上。** 按住 **⌃⌥V** 说「一分钟后提醒我喝水」，松开后，桌面留下「喝水」，到点弹出提醒卡。也能用 **⌃⌥N** 打字。

[下载 Mac 版](https://github.com/HectorGao/Votely/releases/latest) · [看便签摇散与叠回](docs/screenshots/shake.gif) · Apple 芯片 · macOS 26 及以上 · 普通话本机转写

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/desktop-dark.png">
  <img src="docs/screenshots/desktop-light.png" width="348" alt="一周、一天、十分钟，三张便签的时间条依次缩短">
</picture>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/completed-dark.png">
  <img src="docs/screenshots/completed.png" width="396" alt="按日期回看已完成的便签，可展开全文或恢复">
</picture>

## 一眼看清接下来要做的事

- **越短，越近**　每张便签都用同一把时间尺。雾蓝长线表示还有一天以上，黄铜线表示一天以内，最后一小时转为陶橙，到点收成酒红色圆点。两道刻度对应 1 小时和 1 天，最后一分钟显示秒数。
- **摇散再收拢**　按住正文或顶部点阵快速来回摇动。再摇一张或点「按原序叠回」收拢。也能用左上角菜单操作。
- **[长按，逐张叠放](docs/screenshots/collect.gif)**　长按约半秒，拖到另一张上松手即可叠放。想一次收多张，就在每张上停一下，按拾取顺序排在手里这张下面。松手前拖回原位可取消。
- **统一调大小**　拖动任意便签右下角，所有桌面便签同步缩放到 80%–150%。双击右下角恢复 100%，也能在[通用设置](docs/screenshots/settings.png)里调节。
- **就在纸上改**　[双击正文](docs/screenshots/inline.png)，点时钟或下层便签的倒计时[调整时间](docs/screenshots/paper-clock.png)。**⌘↩** 保存，**Esc** 取消。只设截止会变色，设置提醒才弹卡，支持[每天、工作日和每周重复](docs/screenshots/repeat.png)。
- **一叠看三张**　滚轮或双指[上下翻页](docs/screenshots/stack-turn.gif)，点下方标题直接跳转，点圆圈单独完成。点月亮[只看这一张](docs/screenshots/focus.png)。完成后可撤销，也能从「已完成」恢复。
- **一键让出桌面**　点[菜单栏图标](docs/screenshots/library.png)收起、显示或切换全部置顶，也能按住 **⌥** 点图标直接收放。全部置顶默认开启，关闭后保留单张图钉。

## 试着说

| 你说 | Votely 会做什么 |
| --- | --- |
| 给花浇水，半个小时之后提醒我 | 30 分钟后提醒 |
| 一周后提醒我整理照片 | 下周同一时刻提醒一次 |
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
./script/build_and_run.sh --check-paper
./script/build_and_run.sh --check-minute
python3 script/check_update.py
```

窗口测试使用隔离的应用和示例数据。计时测试实际等待一分钟，已安装相应资源时使用合成语音。更新测试使用本地回环地址和临时签名的测试包。测试不会打开麦克风或发送系统通知。

</details>
