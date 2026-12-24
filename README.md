# OmniFive · 五合一工具中枢

把 macOS 上五个各自为战的小工具收进一个轻量菜单栏宿主：**用哪个开哪个，关掉开关就结束对应进程，CPU 与内存占用归零。**

![OmniFive 控制中心](docs/screenshot.png)

## 五个模块

| 模块 | 做什么 | 运行方式 | 默认 |
| --- | --- | --- | --- |
| **灵动岛 Atoll** | 刘海 / 灵动岛多媒体面板：音乐播放、歌词、电量、HUD 与实时活动。基于 Atoll 3.1.0 的简约音乐版（仅音乐播放时悬停展开、简体中文补全），以 Release 重编。 | 独立进程（主进程 + `mediaremote-adapter` 辅助脚本） | 开启 |
| **窗口切换 AltSwitch** | ⌥Tab 窗口切换器与触控板手势：三指下滑最小化、上滑调度中心、左右跟手切窗。 | 独立进程 | 开启 |
| **右键菜单 Ocomenu** | 接管访达右键菜单：隐藏不常用项、自定义排序、运行脚本 / 打开方式 / 复制移动。 | 独立进程 | 开启 |
| **幕控 MuKong** | 用安卓手机在局域网遥控电脑视频：快进快退、选集、音量、拖动进度条。Electron 桌面端，体积与内存较大，因此默认关闭、按需启动。 | 独立进程（Electron 多进程） | 关闭 |
| **终端热键 TerminalHotKey** | 全局热键 ⌘⇧E 打开 Terminal。 | **原生内嵌在宿主**，不额外占进程；关闭时注销热键回调 | 开启 |

菜单栏图标的右键 / 左键菜单里也能直接看到运行数量与内存，支持「打开控制中心…」「全部开启」「全部关闭」「退出 OmniFive」以及逐个模块的开关。

## 架构

```
OmniFive.app（~2 MB，仅宿主）
├── 菜单栏图标 + 状态轮询（1.5 s 一次，仅在模块运行中读取）
├── 控制中心窗口（SwiftUI，关闭即释放窗口与视图树）
└── TerminalHotkey（Carbon 全局热键，随开关注册 / 注销）

~/Library/Application Support/OmniFive/Modules/
├── Atoll.app      （原样保留自身签名与 bundle id）
├── AltSwitch.app
├── Ocomenu.app
└── MuKong.app
```

几个关键设计：

- **模块不内嵌在宿主包内**：如果把模块 `.app` 塞进宿主 `Contents/Resources` 再 `posix_spawn`，macOS TCC 会把子进程的 responsible process 归到宿主，导致模块原有的隐私权限失效、缺失用途描述时直接崩溃。现在模块独立存放在 Application Support，由 `NSWorkspace`（LaunchServices）按需启动，保留各自 bundle id、签名与隐私授权。
- **彻底关闭**：每个模块记录启动返回的 PID，并监听其退出。停止时按模块包路径（`proc_pidpath` 前缀 + 进程参数匹配）终止主进程、Electron Helper 以及 `/usr/bin/perl .../mediaremote-adapter.pl` 这类解释器辅助进程，同时按 Bundle ID 一并结束本机其他副本（旧的 `/Applications`、构建目录等）里的同款应用，再兜底清理，确保没有残留进程和内存。
- **启停竞态保护**：每次 start / stop / restart / 全部关闭都会递增 `stopEpoch`，上一轮延后清理任务在发现 epoch 已变化时自动放弃，避免「刚关又立刻开」被误杀；停止过程中重新打开会在清理完成后自动重启。
- **内嵌热键零成本**：TerminalHotKey 不再作为独立 app 常驻，关闭模块即 `UnregisterEventHotKey`，不留监听或定时器。
- **孤儿进程自愈**：宿主被强制结束（如 `kill -9`）时模块可能来不及收到退出通知；下次启动 OmniFive 时会先按模块路径与 Bundle ID 清理遗留进程（包括此前从旧路径启动的副本），再按配置拉起，不会出现重复实例。
- **不泄漏权限提示**：宿主 `Info.plist` 合并了五个模块的全部 `*UsageDescription`（蓝牙、Apple Music、音频采集、摄像头、麦克风、屏幕录制、下载目录等）。
- **迁移旧版**：安装脚本会退出旧的五个独立应用并移除它们的登录项；旧 `.app` 本体保留，确认无误后可自行删除。OmniFive 首次启动通过 `SMAppService` 注册自身为登录项（可在控制中心底部开关）。

## 资源占用实测

测试环境：macOS 27.2.1，Apple Silicon。数值为 `footprint` 的 `phys_footprint`，不是含共享框架的 RSS，单位为 MB。

| 项目 | 进程数 | 物理占用 |
| --- | --- | --- |
| 宿主 OmniFive（仅菜单栏，未打开过控制中心） | 1 | 12 MB |
| 宿主 OmniFive（控制中心窗口打开） | 1 | 35 MB |
| 宿主 OmniFive（关闭窗口后） | 1 | 33 MB（视图与窗口已释放，余下为 SwiftUI/AppKit 框架缓存） |
| 灵动岛 Atoll | 2 | 51–57 MB |
| 窗口切换 AltSwitch | 1 | 32 MB |
| 右键菜单 Ocomenu | 1 | 47 MB |
| 幕控 MuKong（默认关闭） | 4 | 约 268 MB（Electron，仅开启时占用） |
| 终端热键 TerminalHotKey | 内嵌 | 0 MB |
| **任意模块关闭后** | **0** | **0 MB，0% CPU** |

默认 4 项开启时，控制中心顶部显示「宿主 35 MB + 模块 136 MB = 合计 171 MB」。

相对迁移前的可量化优化：

- **Atoll 从 Debug 换成 Release**：本机原安装包 132 MB（内含 121 MB `Atoll.debug.dylib`），现为 89 MB；且由旧 standalone 常驻变为可一键彻底关闭。
- **TerminalHotKey 从独立进程变为内嵌**：之前是 72 KB 的独立 app，常驻约 4.4 MB RSS；现在 0 额外进程、0 MB，关闭即注销热键。
- **MuKong 默认关闭**：Electron 运行时 4 进程约 268 MB，从「装了就可能常驻」改为「用时再开，不用为 0」，是整套方案里最大的内存收益。
- **控制中心窗口不常驻**：关闭窗口后 SwiftUI 视图树被清空并 `malloc_zone_pressure_relief` 交还空闲堆页，宿主回落到仅菜单栏状态。
- **宿主自身轻量**：Release 编译，bundle 2.2 MB，无第三方运行时依赖。

## 目录结构

```
Sources/OmniFive/
  main.swift              入口；--selftest 走自测分支
  AppDelegate.swift       菜单栏、控制中心窗口生命周期、登录项、启动清理
  Module.swift            单个模块模型（状态、PID、内存、stopEpoch、图标）
  ModuleManager.swift     模块注册表、开关 / 重启 / 全部启停、轮询
  ProcessLauncher.swift   LaunchServices 启动、按包路径查找与终止进程
  SystemMetrics.swift     footprint 读取与格式化
  TerminalHotkey.swift    Carbon 全局热键（内嵌）
  LoginItem.swift         SMAppService 登录项
  LegacyMigration.swift   退出旧版独立应用
  ControlCenterView.swift 控制中心界面
  SelfTest.swift          自动化自测（逐模块启停、残留与内存归零）
Resources/                Info.plist、AppIcon.icns、AppIcon-1024.png
scripts/assemble.sh       编译宿主并组装 build/OmniFive.app + build/Modules
scripts/install.sh        安装宿主与模块、移除旧登录项、启动
docs/screenshot.png       控制中心截图
ThirdParty/Atoll/         Atoll 修改说明、补丁、许可证、对应源码归档（GPLv3 合规）
```

## 构建与安装

要求：macOS 14+，Xcode / Swift 5.9+。本仓库提供宿主源码与修改版 Atoll 的完整对应源码，不托管其余模块的预编译二进制；请先按下方说明分别取得 / 构建四个模块：

- **Atoll**（GPLv3 修改版）：`ThirdParty/Atoll/Atoll-minimal-music-zh.tar.gz` 是完整源码（基准 `Ebullioscopic/Atoll` 3.1.0），用 Xcode 打开 `DynamicIsland.xcodeproj`，选择 `DynamicIsland` scheme、Release 配置构建得到 `Atoll.app`。也可以把 `Atoll-简约音乐版.patch` 打到上游同版本源码上。
- **AltSwitch**：<https://github.com/Z2549/AltSwitch>，Swift Package，构建得到 `AltSwitch.app`。
- **Ocomenu**：<https://github.com/Z2549/ocomenu>（上游 `piro0919/ocomenu`），构建得到 `Ocomenu.app`。
- **MuKong**：<https://github.com/Z2549/mukong>，Electron 桌面端，打包得到 `MuKong.app`。

然后：

```bash
cd OmniFive
./scripts/assemble.sh \
  --atoll /path/to/Atoll.app \
  --altswitch /path/to/AltSwitch.app \
  --ocomenu /path/to/Ocomenu.app \
  --mukong /path/to/MuKong.app
./scripts/install.sh
```

`assemble.sh` 会编译宿主，生成 `build/OmniFive.app`（约 2 MB）与 `build/Modules/`（约 352 MB）。`install.sh` 会：

1. 退出正在运行的 OmniFive 与旧版独立应用（Atoll / AltSwitch / Ocomenu / TerminalHotKey / MuKong）；
2. 删除旧版应用的登录项（不删除旧 `.app` 本体）；
3. 安装宿主到 `/Applications/OmniFive.app`，模块到 `~/Library/Application Support/OmniFive/Modules/`；
4. 启动 OmniFive，首次启动自动注册登录项。

> 本次构建为 ad-hoc 签名，未做 Apple 公证。首次从浏览器下载后如被拦截，到「系统设置 → 隐私与安全性」点「仍要打开」即可。

### 自测

```bash
OMNIFIVE_MODULES_DIR="$PWD/build/Modules" \
  ./build/OmniFive.app/Contents/MacOS/OmniFive --selftest
```

自测会逐个启动 / 关闭每个模块并核验：返回 PID 的进程已全部退出、按模块路径扫描残留为 0、`phys_footprint` 归零、终端热键已注销；最后输出 `SELFTEST PASSED`。自测使用独立的 `com.zjy.omnifive.selftest` 偏好域，不影响正式配置。

## 使用

- 点击菜单栏的 OmniFive 图标打开菜单；选「打开控制中心…」或直接 `open -a OmniFive` 打开窗口。
- 控制中心每个模块一张卡片：右侧开关控制启停，旁边可单独「重启」；底部有「全部关闭」「全部开启」「开机自启动」与「架构说明」。
- 关闭模块后，控制中心显示「已关闭」、0 MB、无 PID；此时该模块没有任何进程、没有 CPU 占用。
- 各模块首次被 OmniFive 拉起时，macOS 会按各模块自身身份弹出权限请求（辅助功能、蓝牙、媒体与音频等），按提示授权即可。权限跟着模块自己的 bundle id 走，卸载旧版后不需要重新配置已经授予的权限。

## 卸载

1. 退出 OmniFive；
2. 删除 `/Applications/OmniFive.app`；
3. 删除 `~/Library/Application Support/OmniFive`；
4. `defaults delete com.zjy.omnifive`；如「登录项与扩展」里仍有 OmniFive，一并移除即可。

## 已知限制

- 模块仍是独立 `.app`，只是被统一收纳、调度和彻底清理；宿主本身不代替它们实现功能。
- 若宿主被 `kill -9` 等强制结束，模块进程不会即时收到信号，会在**下一次启动 OmniFive** 时被自动清理；正常退出应用或点「全部关闭」则会立即清空。
- 控制中心窗口关闭后，SwiftUI / AppKit 框架会把约 20 MB 的已加载缓存留在进程地址空间里（宿主从 35 MB 降到 33 MB，不会回到首次启动前的 12 MB），这是系统框架行为，不影响模块内存归零。
- 关闭模块只是终止进程，不会撤销 macOS 系统里已授予的隐私权限记录（不占 CPU / 内存）。

## 许可证与致谢

OmniFive 以 **GPL-3.0-or-later** 发布，详见 [LICENSE](LICENSE) 与 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

- [Atoll](https://github.com/Ebullioscopic/Atoll)（GPL-3.0）：本仓库使用并分发了修改版（简约音乐版 + 简体中文补全）。对应的修改说明、补丁与完整源码归档放在 [`ThirdParty/Atoll/`](ThirdParty/Atoll/)，遵循 GPLv3。
- [AltSwitch](https://github.com/Z2549/AltSwitch)（MIT）：自创项目。
- [Ocomenu](https://github.com/Z2549/ocomenu)（MIT，上游 [piro0919/ocomenu](https://github.com/piro0919/ocomenu)）：MIT 许可。
- [MuKong](https://github.com/Z2549/mukong)（MIT）：自创项目。
- TerminalHotKey：自创项目，已内嵌进宿主。