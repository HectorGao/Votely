<div align="center">

<a href="https://github.com/HectorGao/Votely/releases/latest"><img src="docs/screenshots/votely.png" width="112" alt="Votely"></a>

# Votely

### 说一句，钉在桌面上。

按住口述快捷键说「一分钟后提醒我喝水」。松开，桌面就多了一张「喝水」便签。<br>
一次说几件事，Votely 会按顺序叠好，每张都有自己的时间。

[![正式版](https://img.shields.io/github/v/release/HectorGao/Votely?label=Release&color=B04424)](https://github.com/HectorGao/Votely/releases/latest)
![macOS 26 及以上](https://img.shields.io/badge/macOS-26%2B-232624?logo=apple&logoColor=white)
![Apple 芯片](https://img.shields.io/badge/Apple%20Silicon-arm64-486476)
![Windows x64 预览版](https://img.shields.io/badge/Windows-x64%20preview-62665F)

**[Mac 版 · DMG](https://github.com/HectorGao/Votely/releases/download/v0.8.0/Votely-0.8.0-macOS-arm64.dmg)** · **[Windows 预览版 · EXE](https://github.com/HectorGao/Votely/releases/download/v0.8.0/Votely-0.8.0-Windows-x64.exe)** · [使用手势](#桌面操作) · [反馈问题](https://github.com/HectorGao/Votely/issues) · [English](README.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/guide-split-dark.png">
  <img src="docs/screenshots/guide-split.png" width="758" alt="一次说完取快递、买牛奶、写周报，Votely 自动拆成三张，只给取快递设了十分钟后的提醒">
</picture>

<sub>「十分钟后提醒我取快递，然后买牛奶，最后写周报。」</sub>

</div>

## 第一次使用

**Mac 版**　搭载 Apple 芯片的 Mac，macOS 26 或更高版本

1. 打开 [DMG 安装盘](https://github.com/HectorGao/Votely/releases/download/v0.8.0/Votely-0.8.0-macOS-arm64.dmg)，把 Votely 拖进「应用程序」，从那里打开。[发布页](https://github.com/HectorGao/Votely/releases/latest)的 ZIP 也供自动更新使用。
2. 在[新手引导](docs/screenshots/guide.png)右上角选择语言，然后说一句话，或点「用示例生成」。前两步会创建真实便签和提醒，可在对应步骤撤销。点麦克风才会请求权限，首次可能需要安装普通话语音资源。
3. 平时按住 **⌃⌥V** 口述，松开保存。按 **⌃⌥N** 打字。时间含糊或正在续写草稿时，可以先核对。菜单栏的「设置 → 通用」能重看引导。

> 当前安装包采用临时签名，尚未通过 Apple 公证。若 macOS 拦截打开，请核实下载来源并阅读 [Apple 的说明](https://support.apple.com/zh-cn/102445)。

**[Windows 预览版](docs/screenshots/windows.png)**　Windows 11 x64，.NET Framework 4.8 或更高版本

下载[单文件 EXE](https://github.com/HectorGao/Votely/releases/download/v0.8.0/Votely-0.8.0-Windows-x64.exe) 后直接运行。按 **Ctrl+Alt+N** 打字，按住 **Ctrl+Alt+V** 用本机安装的普通话语音识别器口述。缺少识别器时也可以点进输入框，按 **Win+H** 使用需要联网的 [Windows 语音键入](https://support.microsoft.com/zh-cn/accessibility/windows/use-voice-typing-to-talk-instead-of-type-on-your-pc)。

按住 **Alt** 点托盘图标可收起或显示便签，右键可进入设置或切换置顶。请保持 Votely 在托盘运行，退出后不会弹出提醒。预览版尚未签名，需要手动更新。便签保存在本机的 `%LOCALAPPDATA%\Votely\board.json`。

## 时间一眼就能看懂

说「**明天下午五点前交稿**」，纸边会随截止时间临近而缩短、变色。说「**明天下午五点前提醒我交稿**」，默认提前 15 分钟，在 16:45 弹出[提醒卡](docs/screenshots/reminder.png)。还可以设置[每天、工作日或每周重复](docs/screenshots/repeat.png)。

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/desktop-dark.png">
    <img src="docs/screenshots/desktop-light.png" width="348" alt="一周、一天、十分钟，同一把时间尺上的三条倒计时">
  </picture>
</p>

[时间刻度](docs/screenshots/settings-time.png)用日历表示超过一天。还剩 24 小时时变成时钟，最后一小时换成计时器，到点显示感叹号。

在[桌面便签](docs/screenshots/paper-clock.png)或[编辑器](docs/screenshots/time.png)里点时钟，再点年、月、日、时或分。把指针停在高亮数字上，上滚增加，下滚减少。Mac 上双击日期能打开日历。保存可按 **⌘↩**，Windows 上按 **Ctrl+Enter**。

## 桌面操作

- **翻页与完成**　用滚轮或双指[翻动一叠便签](docs/screenshots/stack-turn.gif)，也能点露出的标题。点圆圈完成。在「已完成」里右键点一条记录，可以恢复或删除。误删后五秒内点「撤销」，便签会回到「已完成」。
- **摇散与叠放**　按住便签顶部点阵快速左右摇动，再摇一次按原序叠回。想自己排序，长按约半秒，拖到其他便签上稍停，[逐张收拢](docs/screenshots/collect.gif)。
- **原地编辑**　双击正文改字。拖右下角调整所有便签的大小，双击恢复。鼠标悬停在图标上约 1.5 秒可查看操作提示。
- **在 Mac 上让出桌面**　按住 **⌥** 再点菜单栏声纹图标，收起或还原全部便签。普通点按打开列表，可切换「全部置顶」。点便签上的月亮，只看[专注中的一张](docs/screenshots/focus.png)。

<p align="center"><img src="docs/screenshots/shake.gif" width="730" alt="按住一叠便签摇散，再按原顺序叠回"></p>

## 数据与更新

普通话转写在 Mac 上进行，无需账号，不保存录音。便签和草稿以未额外加密的 JSON 保存在 `~/Library/Application Support/Votely/board.json`。界面支持简体中文和英文，默认跟随系统。可在「设置」窗口左下角的「语言」切换，已有便签、草稿和提醒时间会保留。两种界面都用普通话口述和识别时间。

Mac 版运行时收起桌面仍会提醒，退出后需允许 macOS 系统通知。默认启动时及每小时检查 GitHub 正式版，验证更新清单和安装包签名后，空闲时重启安装。可在[设置](docs/screenshots/settings.png)中关闭。0.3 及更早版本需手动升级一次。

<details>
<summary>从源码构建与测试</summary>

使用 Swift 6.2 或更新版本及 macOS 26 以上 SDK。SwiftPM 会获取 [Sparkle](https://github.com/sparkle-project/Sparkle)。

```sh
git clone https://github.com/HectorGao/Votely.git
cd Votely
./script/build_and_run.sh
./script/test.sh
python3 script/check_localization.py
./script/build_and_run.sh --smoke
./script/build_and_run.sh --check-guide
./script/build_and_run.sh --check-english
./script/build_and_run.sh --check-minute
./script/build_and_run.sh --check-wheel
./script/build_and_run.sh --check-controls
./script/build_and_run.sh --check-interactions
./script/build_and_run.sh --check-stack
./script/build_and_run.sh --check-paper
python3 script/check_update.py
```

窗口测试使用独立应用和临时数据。引导和提醒测试会实际等待一分钟，语音资源可用时使用合成音频。更新测试只连接本机测试服务器。

制作 Mac 安装盘时，在 Python 环境安装 `ds-store==1.3.3` 和 `mac-alias==2.2.2`，构建 Release 版应用后运行 `./script/make_dmg.sh`。

构建 Windows 版需要 .NET 10 SDK。在 Mac 上也能用相同命令交叉编译。

```sh
dotnet run --project Windows/Checks/Checks.csproj -c Release
dotnet restore Windows/Votely/Votely.csproj --locked-mode
dotnet build Windows/Votely/Votely.csproj -c Release --no-restore
```

[Windows 窗口测试](.github/workflows/windows.yml)在 Windows 上直接运行单个 EXE，只截取测试窗口。

</details>
