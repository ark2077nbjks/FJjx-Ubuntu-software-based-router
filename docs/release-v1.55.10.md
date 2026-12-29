# Ubuntu Soft Router 1.55.10 · 客户端 + 脚本包 1.59.2（全站多主题 UI + 8 页精简：移除客户端 QQBot 页与 AI/网页管理手册）（2026-12-29）

客户端 1.55.10 汇总 1.55.9 之后的三项客户端改动：全站多主题 UI 视觉统一、客户端 9→8 页移除 QQBot 管理页并清理专属代码/依赖、新增 `docs/qqbot-manual.md` 供 AI/网页管理 QQBot。**脚本包沿用已签名的 1.59.2，无任何后端改动，无需更新路由器脚本包。**

## 下载

| 文件 | 说明 |
|---|---|
| `UbuntuSoftRouter-1.55.10-windows-x64.zip` | 客户端 1.55.10（GitHub 流水线构建，白名单打包不含本机配置）；解压后双击 `ubuntu_soft_router.exe`；13,043,551 B，sha256 `fec0f49b996e9962d9d924c09f42e901ba5122b725a2a18e2fabf5efd3a82af6` |
| `GrayRouter-1.59.2.zip` | 脚本包 1.59.2（已签名；与 v1.55.9 的脚本包为同一份资产，`Ubuntuflie/` 本轮零改动；6,663,934 B，sha256 `1c33974027743f35c73de3e87f0113d570e0d8241fa5b39df891aeccd53f641d`） |
| `SHA256SUMS` | 客户端与脚本包 zip 的 SHA256 |
| `release-v1.55.10.md` | 本发布说明 |

- 客户端 zip 不含本机配置（`config.json` / `known_hosts.json` / `window.json` / `speedtest_custom.json` 均不含，首次运行生成）；从旧版升级时保留原目录这些文件即可。
- 脚本包 1.59.2 已支持脚本更新验签/防降级、升级前自动快照；本版不要求重装或重启 AstrBot/NapCat。

## 本版变化（客户端 1.55.10+1）

### 1. 全站多主题 UI 视觉统一

- 新增 6 套内置主题（深海蓝默认 / 松石青 / 苔原绿 / 琥珀 / 绯霞 / 暮山紫）× 深色 / 浅色 / 跟随系统；标题栏调色盘打开「外观」面板实时预览并持久化到 `config.json`（`themePreset` + `themeMode`，缺省/非法回落深海蓝/深色）。
- 公共组件与页面统一令牌取色（`GrPageHeader` / `GrCard` / `GrInset` / 状态色 / 图表低饱和固定色板），内容区实色卡片、玻璃仅外壳；移除裸色、`SurfaceLevel` 直取与自造半透明底；删除页头重复的标题副标题，改紧凑面包屑。
- 配置旧数据兼容（缺 `themePreset` 自动回落），Docker 与 QQBot 后端行为保持原样。

### 2. 移除客户端 QQBot 管理页（9→8 页）

- 删除 QQBot 页面与导航项，页面导航为 8 项（总览 / 设备 / 无线 / 组件 / 系统 / 测速 / Docker / 连接）；`USR_START_PAGE` 范围改为 0..7。
- 删除仅 QQBot 页使用的代码、测试与依赖：`qqbot_page.dart`、`qqbot.dart`、`poll_gate.dart`、`url_opener.dart`、`qqbot_test.dart`、`poll_gate_test.dart`、`GrStatusHero` / `GrSectionCard`、`qr_flutter`（及其传递依赖 `qr`），并移除 `ctl_client.dart` 中 6 条 `qqbot-*` 只读白名单。
- **后端 QQBot 全部保留**：`Ubuntuflie/` 零改动，AstrBot 容器、NapCat 登录态、OneBot 接入、名单、备份、面板密码托管均不受影响，无需重启服务或容器。

### 3. QQBot 改由 AI/网页管理（新增手册）

- 新增 [`docs/qqbot-manual.md`](https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/blob/main/docs/qqbot-manual.md)：AI 优先走免 sudo 的 ctl 请求队列模板（含 rid 校验、单槽、二次解析、拒绝排查）、14 条 `qqbot-*` 命令与参数限制、`pull-image` 例外、AstrBot 6185 面板账号/密码取法与忘记自设密码兜底、NapCat 6099 `/webui/` 扫码与 `onebot-connect` 流程、副作用表与错误码速查。
- 同步根 `README.md`、`UbuntuClient/README.md`、`docs/README.md` 的 8 页口径与手册链接。

## 验证

- `flutter analyze --no-pub`：No issues found（0 issues）。
- `flutter test --no-pub`：93/93 全部通过（1.55.9 的 107 条减去 QQBot 页专属 10 条与 `poll_gate` 4 条，移除项之外的用例全保留）。
- Windows release 构建成功（GitHub 流水线重新 `pub get` / `analyze` / `test` / `build windows --release`）。
- 8 页 × 1280×720 × 深/浅 16 张截图 OCR 16/16 通过、16 张互不相同；归档在 AI Profile `plans/screenshots/remove-qqbot/` 与工作区 `tmp/ui_theme_shots/remove-qqbot/`。
- 真机只读核验（192.168.60.1，未重启服务/容器）：ctl `qqbot-status astrbot` 与 `qqbot-backend-logs astrbot 20` 返回 `done exit=0 ok=True`；AstrBot 6185 返回 200、NapCat `/webui/` 返回 200；脚本包 `--version` 为 1.59.2；非 root 直连脚本返回 `E_INTERNAL`（AI 按手册走 ctl 队列）。

## 升级说明与已知限制

- **从 v1.55.9 升级客户端**：解压覆盖或放进新目录后双击 `ubuntu_soft_router.exe`；旧目录的 `config.json`、`known_hosts.json`、`window.json`、`speedtest_custom.json` 建议保留（主题外观会写入 `config.json` 的 `themePreset`/`themeMode`）。
- **脚本包**：无需更新，继续使用 1.59.2；若路由器仍低于 1.59.2，请先到脚本包 Release（或 `scriptpack-v1.59.2`）升级。
- **QQBot 管理入口变化**：客户端不再显示 QQBot 页；AI 按 `docs/qqbot-manual.md` 使用 ctl 队列，网页管理打开 `http://<路由器IP>:6185/`（AstrBot）与 `http://<路由器IP>:6099/webui/`（NapCat，需 token）。
- 已知限制：16 张截图以 OCR + 哈希互异校验，未做模型目视；手册 §2.3 的忘记自设密码重置片段按后端源码签名核对、尚未实跑，下次忘记密码时验证；Docker Timer 隐藏门控等 P1 项未纳入本版。

## 发布记录（2026-12-29）

- GitHub Release `v1.55.10`（Latest，tag `v1.55.10`，提交 `6ab4169`；Release 流水线 run [`52489683898`](https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/actions/runs/52489683898) success；Ubuntu Client CI run [`52489672113`](https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/actions/runs/52489672113) success）。
- Release 资产（API 回读）：`UbuntuSoftRouter-1.55.10-windows-x64.zip` 13,043,551 B sha256 `fec0f49b996e9962d9d924c09f42e901ba5122b725a2a18e2fabf5efd3a82af6`、`GrayRouter-1.59.2.zip` 6,663,934 B sha256 `1c33974027743f35c73de3e87f0113d570e0d8241fa5b39df891aeccd53f641d`、`SHA256SUMS` 197 B、`release-v1.55.10.md`（本说明）。
- 远端下载验证（`gh release download v1.55.10` 到工作区 `tmp/release-v1.55.10-dl/`）：客户端 zip 13,043,551 B sha256 `fec0f49b996e9962d9d924c09f42e901ba5122b725a2a18e2fabf5efd3a82af6`、脚本包 zip 6,663,934 B sha256 `1c33974027743f35c73de3e87f0113d570e0d8241fa5b39df891aeccd53f641d`，与 `SHA256SUMS` 及 API digest 完全一致；脚本包资产与 `scriptpack-v1.59.2` 同哈希。
- 客户端 zip 白名单校验：24 个条目、解压 30,839,332 B，运行期配置 `config.json` / `known_hosts.json` / `window.json` / `speedtest_custom.json` 均不含；逐文件字节扫描无本机用户名 `adminzyfy`、无 `C:/Users` 本机路径（内嵌默认主机 `192.168.60.1` 为既有常量）。
- Release note 附件 `release-v1.55.10.md` 已同步为本记录版本（`gh release edit` + `gh release upload --clobber`）。
