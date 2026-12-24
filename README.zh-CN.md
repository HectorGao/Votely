<div align="center">

<a href="https://github.com/HectorGao/Votely/releases/latest"><img src="docs/screenshots/votely.png" width="112" alt="Votely"></a>

# Votely

### 说一句，钉在桌面上。

按住口述快捷键说「一分钟后提醒我喝水」。松开，桌面就多了一张「喝水」便签。<br>
一次说几件事，Votely 会按顺序叠好。开会不方便讲话时，打字写下日期和任务也能安排提醒。

[![正式版](https://img.shields.io/github/v/release/HectorGao/Votely?label=Release&color=B04424)](https://github.com/HectorGao/Votely/releases/latest)
![macOS 26 及以上](https://img.shields.io/badge/macOS-26%2B-232624?logo=apple&logoColor=white)
![Apple 芯片](https://img.shields.io/badge/Apple%20Silicon-arm64-486476)
![Windows x64 预览版](https://img.shields.io/badge/Windows-x64%20preview-62665F)

**[Mac 版 · DMG](https://github.com/HectorGao/Votely/releases/download/v0.9.1/Votely-0.9.1-macOS-arm64.dmg)** · **[Windows 预览版 · EXE](https://github.com/HectorGao/Votely/releases/download/v0.9.1/Votely-0.9.1-Windows-x64.exe)** · [使用手势](#桌面操作) · [反馈问题](https://github.com/HectorGao/Votely/issues) · [English](README.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/guide-split-dark.png">
  <img src="docs/screenshots/guide-split.png" width="758" alt="一次说完取快递、买牛奶、写周报，Votely 自动拆成三张，只给取快递设了十分钟后的提醒">
</picture>

<sub>「十分钟后提醒我取快递，然后买牛奶，最后写周报。」</sub>

</div>

## 第一次使用

**Mac 版**　搭载 Apple 芯片的 Mac，macOS 26 或更高版本

1. 打开 [DMG 安装盘](https://github.com/HectorGao/Votely/releases/download/v0.9.1/Votely-0.9.1-macOS-arm64.dmg)，把 Votely 拖进「应用程序」，从那里打开。[发布页](https://github.com/HectorGao/Votely/releases/latest)的 ZIP 也供自动更新使用。
2. 在[新手引导](docs/screenshots/guide.png)右上角选择语言，然后说一句话，或点「用示例生成」。前两步会创建真实便签和提醒，可在对应步骤撤销。点麦克风才会请求权限，首次可能需要安装普通话语音资源。
3. 平时按住 **⌃⌥V** 口述，松开保存。按 **⌃⌥N** 打字。时间含糊或正在续写草稿时，可以先核对。菜单栏的「设置 → 通用」能重看引导。

> 当前安装包采用临时签名，尚未通过 Apple 公证。若 macOS 拦截打开，请核实下载来源并阅读 [Apple 的说明](https://support.apple.com/zh-cn/102445)。

**[Windows 预览版](docs/screenshots/windows.png)**　Windows 11 x64，.NET Framework 4.8 或更高版本

把[单文件 EXE](https://github.com/HectorGao/Votely/releases/download/v0.9.1/Votely-0.9.1-Windows-x64.exe) 放在可写入的文件夹里直接打开。按 **Ctrl+Alt+N** 打字，按住 **Ctrl+Alt+V** 口述，松开保存。内置[离线普通话识别](Windows/SpeechNotices.txt)，无需安装中文语音包。第一次口述需要一点时间准备。

按住 **Alt** 点托盘图标可收起或还原便签，右键进入[设置](docs/screenshots/windows-settings.png)、切换置顶或重看新手引导。预览版尚无 Windows 发布者签名。使用 0.8 版的用户请先退出，再手动替换一次 EXE。从 0.9 版起支持自动更新。

## 打字也能安排提醒

输入 **2027年1月8号要做ppt汇报**，便签正文会保留「做ppt汇报」，**1 月 8 日上午 9 点提醒，1 月 8 日结束时截止**。写成「2027年1月8号下午三点要做ppt汇报」，就会在 **14:45** 提醒，**15:00** 截止。

<p align="center"><img src="docs/screenshots/typed-preview.png" width="442" alt="输入日期和任务，保存前同时显示提醒时间与截止日期"></p>

钉到桌面前可以核对时间，点时钟调整，也可以取消识别、只保留文字。写明「提前半小时提醒我」会优先采用，写「只设截止」则保持静音。如果任务就在今天，且已经过了上午 9 点，默认 10 分钟后提醒。当天剩余时间不足时，可以自己选时间。改写已有定时便签的正文，不会覆盖手动选好的时间。

## 时间一眼就能看懂

说「**明天下午五点前交稿**」，纸边会随截止时间临近而缩短、变色。说「**明天下午五点前提醒我交稿**」，在 **16:45** 弹出提醒卡，便签继续显示 **17:00 截止**。点「知道了」后，到截止时不会再弹一次。还可以设置[每天、工作日或每周重复](docs/screenshots/repeat.png)。

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/desktop-dark.png">
    <img src="docs/screenshots/desktop-light.png" width="348" alt="一周、一天、十分钟，同一把时间尺上的三条倒计时">
  </picture>
</p>

[时间刻度](docs/screenshots/settings-time.png)用日历表示超过一天。还剩 24 小时时变成时钟，最后一小时换成计时器，到点显示感叹号。

在[桌面便签](docs/screenshots/paper-clock.png)或[编辑器](docs/screenshots/time.png)里点时钟，再点年、月、日、时或分。把指针停在高亮数字上，上滚增加，下滚减少。双击日期能打开日历。保存可按 **⌘↩**，Windows 上按 **Ctrl+Enter**。

## 桌面操作

- **翻页与完成**　用滚轮或双指[翻动一叠便签](docs/screenshots/stack-turn.gif)，也能点露出的标题。点圆圈完成。在「已完成」里右键点一条记录，可以恢复或删除。误删后五秒内点「撤销」，便签会回到「已完成」。
- **摇散与叠放**　按住便签顶部点阵快速左右摇动，再摇一次按原序叠回。想自己排序，长按约半秒，拖到其他便签上稍停，[逐张收拢](docs/screenshots/collect.gif)。
- **原地编辑**　双击正文改字。拖右下角调整所有便签的大小，双击恢复。鼠标悬停在图标上约 1.5 秒可查看操作提示。
- **单张置顶**　实心图钉表示便签已置顶。在卡片或[全部便签](docs/screenshots/pins-mixed.png)里点一下图钉，只取消这一张。**3/4** 表示四张中有三张置顶。点「全部置顶」恢复全部，单独移出的便签也会回到原叠。
- **让出桌面**　按住 **⌥** 点 Mac 菜单栏声纹图标，或按住 **Alt** 点 Windows 托盘图标，收起或还原全部便签。普通点按打开[列表](docs/screenshots/library.png)。点便签上的月亮，只看[专注中的一张](docs/screenshots/focus.png)。

<p align="center"><img src="docs/screenshots/shake.gif" width="730" alt="按住一叠便签摇散，再按原顺序叠回"></p>

## 数据与更新

两端都在本机转写普通话，无需账号，不保存录音。便签和草稿以明文 JSON 保存。Mac 上位于 `~/Library/Application Support/Votely/board.json`，Windows 上位于 `%LOCALAPPDATA%\Votely\board.json`。界面默认跟随系统，可在「设置」左下角切换简体中文或英文。

运行时即使收起便签，也会弹出[提醒卡](docs/screenshots/typed-alert.png)。退出后，Mac 需要允许系统通知。Windows 可在「设置 → 提醒与时间」开启退出后的系统通知，最多预约 64 次。若系统通知不可用，请保持 Votely 在托盘运行。

默认启动时及每小时检查 GitHub 正式版，核对更新签名和安装包后，空闲时重启安装。可在「设置 → 软件更新」关闭。Mac 0.3 及更早版本需手动升级一次。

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

构建 Windows 版需要 Python 3.10+ 和 .NET 10 SDK。第一步会下载并校验离线识别模型和运行库。在 Mac 上也能用相同命令交叉编译。

```sh
python3 Windows/prepare_speech.py
dotnet run --project Windows/Checks/Checks.csproj -c Release
dotnet restore Windows/Votely/Votely.csproj --locked-mode
dotnet build Windows/Votely/Votely.csproj -c Release --no-restore
```

[Windows 窗口测试](.github/workflows/windows.yml)在 Windows 上直接运行单个 EXE，只截取测试窗口。

</details>
