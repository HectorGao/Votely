# Votely

**说一句，钉在 Mac 桌面上。** 按住 **⌃⌥V** 口述，松开就能留下便签。也可以先用 **⌃⌥N** 打字，再补一句「半小时后提醒我」。

[下载 Mac 版](https://github.com/HectorGao/Votely/releases/latest) · Apple 芯片 · macOS 26 及以上 · 普通话本机转写

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/desktop-dark.png">
  <img src="docs/screenshots/desktop-light.png" width="348" alt="桌面上叠放的三张便签，另外两张可以直接查看和勾选">
</picture>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/completed-dark.png">
  <img src="docs/screenshots/completed.png" width="396" alt="按日期回看已完成的便签，可展开全文或恢复">
</picture>

## 把桌面留给正在做的事

- **一叠看三张**　拖到另一张便签中央稍停，松开叠放。滚轮或双指上下翻页，点下面的标题直接跳转。需要对照时，只置顶其中一张。
- **提醒和截止分开**　只设截止，时间刻度会逐渐变色。明确说「提醒我」才安排通知。点时钟就能核对和修改。
- **顺手完成**　点「完成」或标题旁的圆圈，便签移入菜单栏的「已完成」。可以立即撤销，也可以按日期回看和恢复。

## 试着说三句话

| 你说 | Votely 会做什么 |
| --- | --- |
| 给花浇水，半个小时之后提醒我 | 留下「给花浇水」，30 分钟后提醒 |
| 把报价单发给小林，明天下午五点之前提醒我 | [填入明天 16:45](docs/screenshots/spoken-time.png)，默认提前 15 分钟 |
| 明天下午三点开会，提前半小时提醒我 | 保留会议时间，14:30 提醒 |

说「九点提醒我」会先请你确认上午或下午。说「之前」时，剩余时间在 15 分钟以内会改为提前 1 分钟。若来不及提前或时间已过，应用会请你调整。目前支持一次性提醒。

## 开始使用

解压下载的 ZIP，将 `Votely.app` 放入「应用程序」并打开。点菜单栏波形图标进入[全部便签](docs/screenshots/library.png)。第一次口述建议点麦克风授权，看到「正在听」再说话。已有正文时，口述结果会先供你核对，按 **⌘↩** 保存。

便签和草稿保存在 `~/Library/Application Support/Votely/board.json`，未额外加密。无需账号，不保存录音。缺少中文语音资源时可由系统下载，键入不受影响。系统提醒需要通知权限。

本次试用包使用临时签名，未经 Apple 公证，macOS 可能阻止打开。请先核实来源，参阅 [Apple 的说明](https://support.apple.com/zh-cn/102445)，也可以自行构建。

<details>
<summary>从源码构建与测试</summary>

使用 Swift 6.2 及以上和 macOS 26 或更新的 SDK，无第三方依赖。

```sh
./script/build_and_run.sh
./script/test.sh
./script/build_and_run.sh --smoke
```

最后一条会在独立应用包里使用示例数据进行窗口测试。安装了普通话语音和转写资源时还会测试合成语音。测试不会打开麦克风或发送系统提醒。

</details>
