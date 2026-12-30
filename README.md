# 校园网软路由一体包

> **本仓库包含两个独立产品，分别面向两台设备；Release 按 tag 前缀区分：**
>
> | 产品 | 设备 | 入口 |
> |---|---|---|
> | **GrayRouter OpenWrt Lite**：组件化伪装 / 校园网认证（路由器端 CLI + GrayRouter Desk 桌面端，FlClash 同款液态玻璃界面） | 小米路由器 4A 百兆版（R4AC，OpenWrt） | [openwrt-lite/README.md](openwrt-lite/README.md) · Release `openwrt-lite-v*` · 版本见该 README |
> | **Ubuntu 校园网软路由 · GrayRouter 脚本包 + Ubuntu Soft Router 客户端**：把 Ubuntu 小主机变成能共享校园网的软路由 + Windows 客户端（Flutter，8 页） | Ubuntu 小主机 | [UbuntuClient/README.md](UbuntuClient/README.md) · Release `v1.*` · 版本见该 README |

## 给 AI / 接手的人（先看这里）

1. **先读 [`AGENTS.md`](AGENTS.md) 顶部「当前状态」**：两条线的目录边界、tag 前缀、发布 SOP、worktree 规矩、Latest 规则。
2. **按线找文档**：Ubuntu 线 → [`UbuntuClient/README.md`](UbuntuClient/README.md)（客户端）+ [`Ubuntuflie/`](Ubuntuflie/)（脚本包）+ [`docs/qqbot-manual.md`](docs/qqbot-manual.md)（QQBot AI/网页管理手册）；OpenWrt 线 → [`openwrt-lite/README.md`](openwrt-lite/README.md)。
3. **版本一致性**：发布前跑 `python tools/check_versions.py --line ubuntu|openwrt`（发版 workflow 严格拦；日常 CI 以 `--warn` 报告）。
4. **历史内容**：1.52 时代 NetPanel 的完整说明见 [`docs/history-netpanel.md`](docs/history-netpanel.md)；OpenWrt 早期摘要见 [`docs/history-openwrt-lite-root.md`](docs/history-openwrt-lite-root.md)。

## 这是什么

- **Ubuntu 线**（`UbuntuClient/` + `Ubuntuflie/`）：把一台 Ubuntu 小主机变成能共享校园网的软路由（GrayRouter 脚本包），配一个 Windows 客户端 Ubuntu Soft Router（Flutter，8 页：总览 / 设备 / 无线 / 组件 / 系统 / 测速 / Docker / 连接；2026-12-29 起移除客户端 QQBot 管理页，QQBot 改由 AI/网页管理，见 [`docs/qqbot-manual.md`](docs/qqbot-manual.md)）。
- **OpenWrt 线**（`openwrt-lite/`）：在小米路由器 4A 百兆版（R4AC / OpenWrt）上运行的轻量后端（路由器端 CLI）+ GrayRouter Desk 桌面端（Flutter）。
- 适用场景：宿舍 / 实验室只有一条需要网页登录（深澜 srun 一类）的校园网，想把网络分给手机、平板、第二台电脑。

## 快速开始

- **Ubuntu 线**：到 [Releases](https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/releases) 下载 `v*` 最新版（客户端 zip + `GrayRouter-<脚本包版本>.zip` + `SHA256SUMS`）；安装与用法看 [`UbuntuClient/README.md`](UbuntuClient/README.md)，QQBot 管理看 [`docs/qqbot-manual.md`](docs/qqbot-manual.md)。
- **OpenWrt 线**：到 Releases 下载 `openwrt-lite-v*` 最新版；部署与用法看 [`openwrt-lite/README.md`](openwrt-lite/README.md)。
- **历史版本（1.52.x 及以前，旧 NetPanel）**：说明已归档到 [`docs/history-netpanel.md`](docs/history-netpanel.md)。

## 版本 ↔ tag 对照（2026-12-23）

| tag 前缀 / 范围 | 属于 | 说明 |
|---|---|---|
| `v1.0.0` – `v1.52.1` | 旧 NetPanel（`Windowsfile/`，.NET） | 历史客户端；`v1.52.2`–`v1.55.0` 当时未打 tag（见根 `CHANGELOG.md` 历史段） |
| `v1.55.1` 起 | **Ubuntu 线**（Ubuntu Soft Router 客户端 + GrayRouter 脚本包） | 客户端版本号；脚本包版本另看 `Ubuntuflie/VERSION`（与客户端有意解耦） |
| `openwrt-lite-v*` | **OpenWrt 线**（GrayRouter OpenWrt Lite + GrayRouter Desk） | 另一产品，与 `v*` 互不影响 |

> GitHub 的 Latest 只有一个，会在两条线之间跳（谁最后发版谁是 Latest）；请按 tag 前缀找 Release，不要用 `/releases/latest` 判断某个产品的版本。

## 仓库地图（2026-12-23）

| 目录 | 是什么 | 状态 |
|---|---|---|
| [`UbuntuClient/`](UbuntuClient/README.md) | **Ubuntu Soft Router 客户端**（Flutter + prism_ui，8 页） | 在用 |
| [`Ubuntuflie/`](Ubuntuflie/) | **GrayRouter 脚本包**后端（Ubuntu 软路由脚本、组件、更新包签名校验） | 在用 |
| [`openwrt-lite/`](openwrt-lite/README.md) | **GrayRouter OpenWrt Lite**（另一产品：小米路由器 4A + GrayRouter Desk 桌面端） | 在用（另一条维护线） |
| [`Windowsfile/`](https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/tree/main/Windowsfile) | NetPanel 面板（.NET 10 / WPF） | 历史（≤1.52.x） |
| [`tools/`](tools/) | 发布 / 验签 / 预检脚本（`sign_release.py`、`pack_ubuntu_client.py`、`prepare_router_candidate.py`…） | 在用 |
| [`docs/`](docs/) | 历史文档（ARCHITECTURE / DEPLOY / HANDOFF…）+ 各版发布说明 `release-v*.md` | 历史 + 发布说明 |
| `plan/`、`ui-design/` | 早期方案 / 复查记录 / UI 设计稿 | 历史存档 |
| `ubunutu serverfiles/` | 早期 Ubuntu 服务器准备脚本（目录名原文如此） | 历史 |
| `.github/workflows/` | `ci.yml`（旧 NetPanel，仅 Windowsfile/tools 改动时跑）、`ubuntu-client.yml`（客户端 analyze/test）、`release-ubuntu.yml`（推 `v*` tag 自动构建并发布 Ubuntu 线 Release）、`openwrt-lite.yml`（另一产品） | 在用 |

> 旧目录一律保留不删；发布用的 zip 只放 GitHub Releases，不进 git。（原始 Ubuntu 脚本包目录说明：`Ubuntuflie/` 下 `install.sh` / `install-gui.sh` / `grayrouter-doctor.sh` / `lib/` / `bin/` / `docs/说明.txt`。）

---

## 许可

本仓库原创代码（Ubuntu 软路由脚本、NetPanel 面板、GrayRouter OpenWrt Lite 路由器端与 GrayRouter Desk 桌面端、文档）自 2026-12-22 起以 **GNU GPL-3.0** 发布，全文见 [`LICENSE`](LICENSE)。第三方组件保留各自许可，完整清单见 [`openwrt-lite/THIRD_PARTY.md`](openwrt-lite/THIRD_PARTY.md)。
