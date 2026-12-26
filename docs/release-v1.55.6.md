# Ubuntu Soft Router 1.55.6 · 客户端 + 脚本包 1.58.0（Docker 管理 + 单实例/多主题/版式）（2026-12-26）

在 `v1.55.5` 的基础上合并批次 1 与批次 2：新增 Docker 管理页（只读概览与日志、启停重启、删除已停止容器、新建自定义容器、镜像拉取与删除；不重启 dockerd、不自动 prune、不删数据卷），并加入单实例防重复启动、深色/浅色/跟随系统主题与 24px 版式对齐。其余页面（连接 / 总览 / 设备 / 无线 / 组件 / 系统 / 测速）保持原有功能。

## 下载

| 文件 | 说明 |
|---|---|
| `UbuntuSoftRouter-1.55.6-windows-x64.zip` | 客户端（白名单打包，不含任何本机配置）；解压后双击 `ubuntu_soft_router.exe` |
| `GrayRouter-1.58.0.zip` | 脚本包 1.58.0（已签名；`GrayRouter-1.58.0/SHA256SUMS`，Ed25519 k1；另托管在预发布 `scriptpack-v1.58.0`） |
| `SHA256SUMS` | 上面两个 zip 的 SHA256（`sha256sum -c SHA256SUMS` 可直接校验） |

- Windows 校验：`certutil -hashfile UbuntuSoftRouter-1.55.6-windows-x64.zip SHA256`（数值见附件 `SHA256SUMS`）。
- 脚本包 1.58.0 会随「系统 → 脚本更新」自动验签并拒绝降级；1.57.0 → 1.58.0 一次更新即可生效（本次无随包组件结构变更）。
- 客户端 zip 不含任何本机配置（`config.json` / `known_hosts.json` / `window.json` / `speedtest_custom.json` 都不含，首次运行自动生成）。

## 这一版有什么（1.55.5 → 1.55.6 / 脚本包 1.57.0 → 1.58.0）

**批次 1：单实例 + 多主题 + 版式对齐（纯客户端、零网络影响）**

- **单实例防重开**：Win32 会话级互斥体检测已运行实例，恢复并置前已有窗口（最小化则还原），第二进程退出；FFI 异常/非 Windows 放行启动。
- **深色 / 浅色 / 跟随系统主题**：标题栏调色盘菜单即时切换并写入 `config.json` `themeMode`；深浅两套关键配色通过 WCAG AA 4.5:1 回归。
- **版式对齐**：页面/总览网格/顶栏/忙碌条统一左右 24px；侧栏窄窗自动收起；详情面板遮罩改用主题令牌。

**批次 2：Docker 管理（需脚本包 1.58.0+）**

- **Docker 页**：存储占用（只读 `docker system df`）、容器列表（状态/镜像/重启策略/网络/端口/挂载/是否受管）、容器详情与日志侧栏（100/200/500 行、去控制字符、≤32KiB 截断）、启停重启（停止/重启确认）、删除已停止容器（运行中禁用删除，删除前确认）、新建容器表单、镜像列表/拉取镜像/删除指定镜像（确认）。
- **新建容器 v1 字段**：名称、本地镜像、重启策略 `no/unless-stopped/always`、网络 `bridge/host`、端口映射（≤20）、环境变量（≤30、每条≤512 字符）、目录挂载（≤20、每条≤400 字符）、是否立即启动；原始配置 JSON ≤4096 字节，客户端表单与 AppState 预检，超限本地报 `E_BAD_ARG`。不自动拉镜像、不支持 command 覆盖；host 网络禁端口映射；启动失败返回 `E_START_FAILED` 并保留容器；仅新建容器带 `grayrouter.managed=1` 标签。
- **不做的事**：不重启 dockerd、不自动 prune、不删除数据卷、不强制删除被使用镜像；不接管既有 `napcat` / `dozzle` 容器；拉镜像走 SSH 直连 `grayrouter-docker.sh pull`（600 秒超时、单并发不重试），其余操作走 ctl 白名单。
- **旧脚本包提示**：Docker 页检测 ctl 能力，缺少 Docker 命令时提示升级到 1.58.0+ 并支持「重新检查」。
- **导航**：Docker 位于测速之后（索引 6），连接改为 7；`USR_START_PAGE=0..7`。

**脚本包 1.58.0**

- 新增 `bin/grayrouter-docker.sh`（755，bash 入口 + 内嵌 python3；Docker CLI 全部参数数组调用、无 shell；单行 JSON envelope ≤60000 字节）：`overview` / `logs` / `action` / `remove` / `create` / `image-rm` / `pull`。
- `grayrouter-ctl.sh` 新增校验与分派：`docker-overview`、`docker-logs`、`docker-action`、`docker-remove`、`docker-create`（token 16–6000 字符、仅 `A-Za-z0-9_-`）、`docker-image-rm`；`package-files.txt` 纳管新脚本；`release-ubuntu.yml` 改为 `SCRIPT_PACK_VERSION=1.58.0` / `SCRIPT_PACK_TAG=scriptpack-v1.58.0`。
- 错误码：`E_BAD_ARG` / `E_DOCKER` / `E_DOCKER_PERM` / `E_NOT_FOUND` / `E_STATE` / `E_NAME_EXISTS` / `E_PULL_FAILED` / `E_START_FAILED` / `E_IN_USE` / `E_TIMEOUT` / `E_PROTOCOL` / `E_UNSUPPORTED`。

## 已知限制与验收状态

- **真机页面验收待完成**：客户端静态分析、86 个单测、Windows release 构建已通过；浅色主题全页目视、主题菜单真实点击、第二次启动唤醒、Docker 页真机点击（启停/删除/新建/拉取/旧脚本包提示）仍待主人点验。
- **脚本包 1.58.0 已发布并部署**：已签名发布预发布 `scriptpack-v1.58.0`（`GrayRouter-1.58.0.zip`）；2026-12-26 经 ctl `script-update` 真机升级到 1.58.0（升级前快照 `scripts-20261226_112314_pre-update-1798284194557719998.tar.gz`，可 `script-rollback previous` 回滚），归属 root、755，`/usr/local/bin/grayrouter-docker.sh` 软链已建；`caps` 含 `docker-overview` 等 6 条 Docker 命令，`docker-overview` / `docker-logs` 真机 ctl 实测通过。
- Docker 页 15s 轮询仅在页面挂载时运行；不显示实时 CPU/内存曲线，不做 Compose 栈编辑；D3（Dozzle/Dockge/Portainer 高级面板入口）本版未做。
- 拉镜像超时（600 秒）会断开 SSH 连接；重连后以 overview 结果为准，提示确认镜像是否已到。
- 兼容性：需要脚本包 1.58.0+；旧脚本包下 Docker ctl 命令返回 unknown，Docker 页显示升级提示。

## 验证

- 已自动验证：`flutter analyze` 0 issues；`flutter test` 86/86（新增 `test/docker_test.dart` 12 条、`test/docker_page_test.dart` 4 条，扩展 `test/frontend_enhancements_test.dart` 只读命令断言）；`flutter build windows --release` 成功；`tools/test-ctl-validate.sh` 161 passed / 8 failed（8 条为既有 Windows Git Bash 资源类旧用例，与本次无关，Docker 22 条全 PASS）；`python tools/check_versions.py --line ubuntu --tag v1.55.6` 通过；`tools/prepare_router_candidate.py` 候选 ZIP 含 755 的 `bin/grayrouter-docker.sh`。
- 真机脚本自测（2026-12-26，192.168.60.1，`zy-star` 直接执行 `/tmp` 脚本）：overview 读到 napcat/dozzle/hello-world 与磁盘/镜像；logs、pull busybox、create/start/stop/restart/remove/image-rm 与 `E_NOT_FOUND/E_BAD_ARG/E_NAME_EXISTS/E_STATE/E_IN_USE` 全通过；临时容器/主机目录/busybox 已清理，恢复 3 容器 / 3 镜像。
- 发布记录（2026-12-26）：`main` `0e4d15d`、tag `v1.55.6` 已推送；GitHub Release [`v1.55.6`](https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/releases/tag/v1.55.6) 已发布（`UbuntuSoftRouter-1.55.6-windows-x64.zip` 13,065,548 B sha256 `c76ccc1e83df24f5a34522d0d426bb7193d4fe610a8ba7affb020cf6b5de94f4`、`GrayRouter-1.58.0.zip` 6,629,566 B sha256 `0a3a41e3f5373a782ab8a83716b02a91256068b5132a690c1db670737f22ccaf`、`SHA256SUMS`、`release-v1.55.6.md`）；Release 流水线 run `51940450112` success，Ubuntu Client CI run `51940411149` success；脚本包 `scriptpack-v1.58.0` 预发布已上传并真机升级到 1.58.0。仍待主人完成客户端页面目视/点击验收。
