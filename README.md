# omarchy-airplay-xiaomitv

Omarchy AirPlay 投屏插件（适配小米电视）。

一个 Omarchy 状态栏插件：发现局域网内的 AirPlay 接收设备，并通过
[DoubleTake](https://github.com/omarroth/doubletake) 把 Wayland 桌面镜像投屏出去。

它面向 Apple TV 以及兼容 AirPlay 的接收设备。插件会发现接收端、记住选中的设备，
并让你直接在 Omarchy 状态栏里完成配对、开始、停止或忘记设备。

**本项目针对小米电视做了专门适配**：小米电视的 AirPlay 服务通常监听非默认端口
（实测为 `47000`），且多数型号连接时不需要 PIN 码。原版插件默认使用 `7000` 端口、
并强制先输入 PIN，导致连接被拒绝。本项目已修复这些问题，小米电视可直连投屏。

![AirPlay 投屏接收设备列表](preview.png)

> 英文维护者说明（安装、权限、依赖与审核要点）：[notes.md](notes.md)。

## 小米电视适配优化

相比上游版本，本项目包含以下针对性修改：

- **使用设备广播的真实 AirPlay 端口**：从 mDNS/Avahi 的 SRV 记录读取端口，而不是
  假定 DoubleTake 默认的 `7000`。小米电视（端口 `47000`）无需任何手动配置即可连接。
- **无需 PIN，直接连接**：先尝试直接连接；只有当连接失败、电视显示 PIN 时，才弹出
  PIN 输入框。小米电视等免 PIN 设备点一下就能投屏。
- **投屏不再 2 分钟自动断开**：移除了原有的 `--timeout 120`，投屏进程不会被定时杀掉。
- **修复设备 ID 解析**：从 TXT 记录中正确提取 `deviceid`，连接时一并传给 DoubleTake。
- **正确显示中文设备名**：按 UTF-8 解码 mDNS 转义，像“客厅电视”这样的中文名称不再乱码。
- **地址显示带端口**：设备列表显示为 `192.168.123.200:47000`，便于确认实际连接端口。
- **端口持久化**：选中的设备会连同端口一起保存；旧版本保存的设备在启动时会自动
  重新发现端口后再连接。
- **连接失败显示具体原因**：状态栏会给出 DoubleTake 的错误详情，方便排查。
- **子进程不再阻塞终端**：启动 DoubleTake 时使用 `stdin=DEVNULL`，避免后台进程等待输入。

## Omarchy 4.5 / 4.6+ 兼容性

本项目已适配 Omarchy 4.5 / 4.6+（Qt 6.12）：

- **颜色引用**：使用 `import qs.Commons as Commons` 并通过 `Commons.Color.*` 访问主题色，
  避免 Qt 6.12 新增的 `QtQuick.Color` 类型遮蔽裸 `Color` 引用。
- **垂直状态栏**：读取 `root.vertical`、`root.barSize` 和 `root.fixedEdge`，在左侧 / 右侧
  状态栏中使用与状态栏厚度一致的正方形图标槽位，顶部 / 底部状态栏保持原有横向布局。
- 通过 `omarchy plugin validate` 与 `qmllint` 静态检查。

## 功能特性

- 通过 mDNS/Avahi 发现 AirPlay 接收设备。
- 使用每台设备实际广播的 AirPlay 端口，兼容非默认端口设备（如端口 `47000` 的小米电视）。
- 在状态栏直接开始 / 停止桌面镜像投屏。
- 支持顶部 / 底部横向状态栏，以及 Omarchy 4.5+ 的左侧 / 右侧垂直状态栏。
- 支持带 PIN 的接收设备；免 PIN 设备（如多数小米电视）可直接连接。
- 可选择、取消选择、忘记单台接收设备。
- **独立的音频开关**：面板下方的 **Send audio** 开关可单独开启或关闭音频，不影响视频；
  投屏过程中切换会自动重启投屏使改动立即生效，选择会被持久化保存。
- 默认每次新会话都弹出 Wayland 屏幕 / 窗口 / 区域选择器。
- 可配置编码格式、硬件编码器、帧率、延迟、音频和 UDP 端口范围。
- 内置英文与挪威语（Bokmål / Nynorsk）界面，可按需扩展其他语言。
- 提供 `io.github.shidesheng.omarchy-airplay-xiaomitv` IPC 命令，便于绑定快捷键或脚本调用。

## 环境要求

这是一个面向 Omarchy / Arch Linux 的插件，需要：

- 支持插件的 `omarchy-shell` 的 Omarchy。
- 可用的 Wayland 采集门户。Omarchy 通常自带 PipeWire 和
  `xdg-desktop-portal-hyprland`。
- [DoubleTake](https://github.com/omarroth/doubletake)，AirPlay 发送端。
- Avahi 用于发现接收设备，包括 `avahi-daemon` 服务。
- `jq`（可选），仅用于 README 中的 `omarchy plugin list --json` 示例；插件运行时不依赖 `jq`。
- Python 3（标准 Omarchy / Arch 安装自带），用于安全、有界的本地状态与进程管理。
- DoubleTake 所需的 GStreamer 运行时插件。
- 可选的防火墙辅助：`ufw` 与 Polkit 的 `pkexec`。

安装所需仓库软件包：

```sh
sudo pacman -S --needed \
  avahi \
  gstreamer gst-plugins-base gst-plugins-good gst-plugins-bad \
  gst-plugins-ugly gst-libav \
  pipewire xdg-desktop-portal xdg-desktop-portal-hyprland
```

使用你的 AUR 助手安装稳定版 DoubleTake：

```sh
yay -S --needed doubletake
```

如果你确实需要最新上游改动，可以改用 `doubletake-git`。请勿与 `doubletake` 同时安装。

启用接收设备发现：

```sh
sudo systemctl enable --now avahi-daemon
```

安装插件前先确认关键依赖：

```sh
command -v doubletake
command -v avahi-browse
systemctl is-active avahi-daemon
```

### 防火墙

正常情况下无需手动配置防火墙规则。每个活动的接收设备会使用至少三个本地 UDP 端口；
插件默认使用 `60000-60010` 范围。

当 UFW 拦截入站媒体流量时，选中该设备，然后在插件里选择
**允许所选设备**。插件会识别当前活动的 Wi-Fi / 以太网，仅为该设备当前的 IPv4 地址
放行配置的 UDP 端口范围。任何改动前，Polkit 都会弹出系统管理员授权提示。

插件只记录自己创建的规则，并在你对该设备选择 **忘记** 时删除对应规则。此功能是可选的，
依赖 `ufw` 和 `pkexec`（Polkit）。如果系统没有 UFW 或 Polkit，请按系统文档自行配置防火墙；
不要把端口范围开放给不受信任的网络。

## 安装

### 从 GitHub 安装

```sh
omarchy plugin add https://github.com/shidesheng/omarchy-airplay-xiaomitv.git --enable
omarchy bar move io.github.shidesheng.omarchy-airplay-xiaomitv --section right
```

第一条命令会把插件以用户副本的形式安装到 `~/.config/omarchy/plugins/` 下，
不会修改 Omarchy 自带的文件。

> 本仓库：<https://github.com/shidesheng/omarchy-airplay-xiaomitv>（含小米电视适配）。
> 上游原仓库：<https://github.com/ETroll/omarchy-airplay>。

### 从 Omarchy 插件市场安装

市场条目通过后，可以从 Omarchy 插件浏览器安装，或使用市场提供的安装命令。
市场条目指向同一个公开 GitHub 仓库，不会单独托管插件副本。

### 本地开发

本地开发时，克隆仓库并链接到用户插件目录：

```sh
git clone https://github.com/shidesheng/omarchy-airplay-xiaomitv.git
cd omarchy-airplay-xiaomitv
ln -s "$PWD" ~/.config/omarchy/plugins/io.github.shidesheng.omarchy-airplay-xiaomitv
omarchy-shell shell rescanPlugins
omarchy bar move io.github.shidesheng.omarchy-airplay-xiaomitv --section right
```

`~/.config/omarchy/plugins/` 下的改动通常会自动重载。如果修改 manifest 后插件没有出现，
运行 `omarchy-shell shell rescanPlugins`。

### 从旧版本升级（插件 ID 变更）

插件 ID 已从 `io.github.etroll.omarchy-airplay` 改为
`io.github.shidesheng.omarchy-airplay-xiaomitv`，避免与上游插件以及其他 fork 冲突。
升级时重新安装并重新放置状态栏控件：

```sh
omarchy plugin remove io.github.etroll.omarchy-airplay
omarchy plugin add https://github.com/shidesheng/omarchy-airplay-xiaomitv.git --enable
omarchy bar move io.github.shidesheng.omarchy-airplay-xiaomitv --section right
```

升级后需要在面板里重新选择一次接收设备；本地保存的音频开关状态
（`~/.config/omarchy-airplay/audio.state`）不受影响。

## 使用

点击状态栏上的 AirPlay 图标，打开或关闭接收设备列表。点击某一行选中设备；
再次点击该行取消选择。点击右侧的屏幕图标开始或停止投屏。

对于新设备，选中后点一次屏幕图标即可。支持直连的设备（例如多数小米电视和其他
AirPlay 兼容电视）会立即开始投屏。如果连接失败且电视显示 PIN，输入 PIN 后选择
**配对并连接**。DoubleTake 会把该设备凭据保存到
`~/.config/doubletake/credentials.json` 供后续使用。PIN 输入框只会在连接尝试失败后出现。

垃圾桶图标只对已配对的设备显示。它会删除该设备在 DoubleTake 中保存的凭据，
下次连接需要重新配对；不会对设备本身做任何修改。

接收设备列表下方的 **Send audio** 开关用于单独控制音频：开关打开时投屏同步发送
电脑音频，关闭时只传输画面。该状态会保存到本地，
重启插件后仍然保留。若在投屏过程中切换，插件会自动重启当前投屏会话，
让新的音频设置立即生效（若启用了采集选择器，会再次弹出选择源）。

默认启用 **每次选择采集源**。每次新的投屏会话都会打开采集门户选择器，
让你选择屏幕、窗口或区域。它只会清除该设备已保存的采集选择，不影响 AirPlay 配对。

## 配置

在 Omarchy 中打开插件设置，可配置 DoubleTake 可执行文件、视频编码、硬件编码器、
帧率、目标延迟、音频以及 UDP 端口范围。

`h264` 是兼容性默认值。在较新的 Intel 显卡上，把 VAAPI 驱动设为 `iHD` 并使用
`vaapi` 通常能获得不错的低延迟效果。在混合显卡系统上，明确选择可用的编码器
通常比 `auto` 更可靠。

设置中的 **Mirror audio** 只作为新会话的音频默认值；面板里的 **Send audio** 开关
可随时单独切换音频，并以本地保存的状态为准。

常用 IPC 调用：

```sh
omarchy-shell io.github.shidesheng.omarchy-airplay-xiaomitv status
omarchy-shell io.github.shidesheng.omarchy-airplay-xiaomitv toggle
omarchy-shell io.github.shidesheng.omarchy-airplay-xiaomitv discover
omarchy-shell io.github.shidesheng.omarchy-airplay-xiaomitv select "客厅电视" 192.168.123.200 0c:79:55:d9:c0:a6
omarchy-shell io.github.shidesheng.omarchy-airplay-xiaomitv unselect
omarchy-shell io.github.shidesheng.omarchy-airplay-xiaomitv toggleAudio
omarchy-shell io.github.shidesheng.omarchy-airplay-xiaomitv audio
```

## 故障排查

### 列表里没有接收设备

先确认 Avahi 正在运行，再测试发现：

```sh
systemctl is-active avahi-daemon
avahi-browse --resolve --terminate _airplay._tcp
```

电脑和接收设备必须在同一网络，且网络不能屏蔽多播 DNS。

### 不弹出采集选择器，或投屏是黑屏

确认 PipeWire 和 Hyprland 门户正在运行，然后停止投屏并从设备行重新开始。
必须先在选择器里选中采集源，视频才会开始。

### 投屏能连上但不刷新

尝试 `h264` + 30 FPS，然后显式选择与你的显卡匹配的编码器（`vaapi`、`nvenc` 或软件编码）。
如果启用了 UFW，对所选设备使用 **允许所选设备** 后重试。

### 小米电视连接被拒绝

确认插件读到的是电视广播的端口，而不是 `7000`：

```sh
avahi-browse --resolve --terminate _airplay._tcp
```

输出中的 SRV 记录会带有类似 `47000` 的端口号。插件会自动使用该端口并在列表中显示为
`地址:端口`。如果仍是旧版本保存的设备，重新发现一次即可自动更新端口。

### 查看插件校验结果与日志

```sh
omarchy plugin validate ~/.config/omarchy/plugins/io.github.shidesheng.omarchy-airplay-xiaomitv
omarchy plugin list --json | jq '.[] | select(.id == "io.github.shidesheng.omarchy-airplay-xiaomitv")'
qs log -p "$OMARCHY_PATH/shell" --tail 100
```

## 卸载

先停止正在进行的投屏，然后按 manifest ID 卸载插件：

```sh
omarchy plugin remove io.github.shidesheng.omarchy-airplay-xiaomitv
```

这只会删除已安装的插件副本，不会卸载 DoubleTake、移除 Avahi，也不会删除已保存的设备凭据。
如果你想同时清除所有 DoubleTake 配对，请在确认没有需要保留的凭据后，自行删除
`~/.config/doubletake/credentials.json`。

## 安全与隐私

插件以用户权限运行。安装前请审阅本仓库及其依赖。屏幕内容会发送到局域网内选中的
AirPlay 接收设备。请只与受信任的设备配对，并将防火墙规则限制在受信任的设备地址。

接收设备发现被限制为最多 32 台 IPv4 设备，名称经过清洗并限制长度。本地状态和 DoubleTake
凭据只从用户所有、非组 / 其他可写、且不跟随符号链接的普通文件中读取。
外部辅助进程带有超时、输出上限和进程组清理。

## 多语言

插件默认使用英文，并在系统语言为 `nb`、`nn`、`no` 时选择挪威语文本。
翻译位于 `i18n/I18n.js`，按英文映射相同的消息键即可添加其他语言。

## 许可证

[MIT](LICENSE)
