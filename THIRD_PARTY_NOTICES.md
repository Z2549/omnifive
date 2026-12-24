# 第三方组件与许可声明

OmniFive 自身以 GPL-3.0-or-later 发布。以下为随仓库分发或作为模块运行的第三方组件及其许可与来源说明。

## Atoll（灵动岛模块）— GPL-3.0

- 上游：<https://github.com/Ebullioscopic/Atoll>
- 基准版本：3.1.0，提交 `8211b196a72515eddc50b09ca38ea4014aa0aca4`
- 许可：GNU General Public License v3.0，全文见 `ThirdParty/Atoll/LICENSE`
- 本项目的修改：分支 `custom/minimal-music-hover-zh` —— 仅音乐播放时悬停展开刘海、补全 490 条简体中文翻译、简约界面功能。
- 修改说明：`ThirdParty/Atoll/修改说明.md`
- 修改补丁：`ThirdParty/Atoll/Atoll-简约音乐版.patch`
- 功能清单：`ThirdParty/Atoll/简约界面功能清单.md`
- 对应源码（完整归档）：`ThirdParty/Atoll/Atoll-minimal-music-zh.tar.gz`

依据 GPLv3，修改版 Atoll 的完整对应源码随本仓库一同提供。Atoll 模块以独立进程方式运行，未静态链接进宿主；OmniFive 宿主同样以 GPL-3.0-or-later 发布。

## AltSwitch（窗口切换模块）— MIT

- 仓库：<https://github.com/Z2549/AltSwitch>
- 许可：MIT License（见该仓库 LICENSE）
- 状态：自创项目，未修改。

## Ocomenu（右键菜单模块）— MIT

- 仓库：<https://github.com/Z2549/ocomenu>（上游 <https://github.com/piro0919/ocomenu>）
- 许可：MIT License，Copyright (c) 2026 piro0919（见该仓库 LICENSE）
- 状态：基于上游的修改版本，未在本仓库重复分发源码。

## MuKong（幕控模块）— MIT

- 仓库：<https://github.com/Z2549/mukong>
- 许可：MIT License（见该仓库 LICENSE，`desktop/package.json` 中声明 `"license": "MIT"`）
- 状态：自创项目，未修改。

## TerminalHotKey（终端热键）— 自创

- 原生内嵌在 OmniFive 宿主中（`Sources/OmniFive/TerminalHotkey.swift`），以 GPL-3.0-or-later 发布。