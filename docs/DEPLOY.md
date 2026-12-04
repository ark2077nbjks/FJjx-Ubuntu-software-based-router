# 首次部署手册（T3）

更新：2026-12-03。适用范围：把一台 Ubuntu 小主机从零装成 GrayRouter 软路由，并在出问题时能从本机终端救回来。

本文只写命令和判断方法，不代替真机验证。标「待真机验证」的条目是照脚本静态内容写的，软路由上线前没有真机结果。红线：不要在开发机或任何非目标机器上执行本文的改动类命令；不连接软路由；文档里不写账号、密码和本机地址。

## 0. 先读这三条

1. 所有改动类命令都要在小主机**本机终端**执行，不要隔着 SSH 做第一次安装和救援。最坏情况下网络断了，SSH 也一起断。
2. 用小主机上的**普通账号登录，再 `sudo`**。不要先 `sudo -i` 进 root shell 再跑 `install.sh`：安装末段的 `install-extras.sh` 需要 `SUDO_USER` 找面板账号，root shell 里这个变量为空，会直接失败（`install-extras.sh:20-25`）。
3. 命令里的 `<解压目录>` 指安装包解压后的目录。面板发布版 `NetPanel 1.52.0` 与内嵌软路由压缩包 `GrayRouter-1.51.4` 是独立版本，不能把后者称为 1.52.0。

## 1. 准备

### 1.1 登录小主机本地终端

接上键盘和显示器，用普通账号登录。图形界面卡住时按 `Ctrl+Alt+F3` 切到文字终端，处理完再按 `Ctrl+Alt+F1`（或 `F2`）回图形界面。

预期：出现 shell 提示符，`whoami` 输出你的普通账号名。

失败时看哪里：黑屏但机器有电，先换一个 TTY（`Ctrl+Alt+F2`～`F6`）；仍无画面查显示器和电源，不要先怀疑安装包。

### 1.2 确认系统与依赖

命令：

```bash
. /etc/os-release; echo "$NAME $VERSION_ID"; command -v nmcli ip nft iw
```

预期：打印 Ubuntu 版本；`nmcli`、`ip`、`nft`、`iw` 都有路径。缺哪个就补齐：

```bash
sudo apt update && sudo apt install -y network-manager iproute2 nftables iw
```

失败时看哪里：`apt` 报网络错误说明小主机当前还没上网，先用手机热点或网线让它能访问软件源；`--dry-run` 和 `--verify` 不依赖这一步的联网，但真装需要。

### 1.3 把安装包放到小主机并解压

命令（把 zip 和路径换成实际值）：

```bash
cd ~ && unzip GrayRouter-1.51.7.zip && cd GrayRouter-1.51.7 && ls
```

预期：能看到 `install.sh`、`uninstall.sh`、`grayrouter-doctor.sh`、`bin/`、`lib/`、`etc/`、`VERSION`。

失败时看哪里：`unzip` 不存在先 `sudo apt install -y unzip`；目录里没有 `lib/common.sh` 或 `lib/detect.sh` 说明包不完整，重新解压，不要继续装。

### 1.4 校验安装包（已知限制，待 T4 修）

命令：

```bash
sha256sum GrayRouter-1.51.4.zip
```

预期：得到一个 64 位十六进制值，与发布方给出的值一致。

**当前不要用 `sha256sum -c SHA256SUMS` 判断包坏没坏**：仓库和 1.51.7 包内的 `SHA256SUMS` 仍写着 `GrayRouter-1.51.6.zip` 和 `NetPanel.exe` 的旧哈希，与 1.51.7 包不匹配（已知问题，待 T4 统一）。这一步只做记录和人工核对。

失败时看哪里：哈希不一致就重新传输；不要跳过校验直接装。

## 2. 只读检查（S8 第 1 段）

这一段不改任何东西。全过才进第 3 段。

### 2.1 环境体检

命令（文件在包根目录，名字是 `grayrouter-doctor.sh`）：

```bash
bash grayrouter-doctor.sh
```

> 说明：仓库实际文件名为 `Ubuntuflie/grayrouter-doctor.sh`，解压后就是 `<解压目录>/grayrouter-doctor.sh`。

预期：依次打印【系统】【依赖】【网卡清单】【当前出网】【已有无线连接 / 热点】【端口占用】【这台机器能做哪些拓扑】，最后一行是「结论：可以装。建议拓扑 …」或「结论：不满足任何拓扑，不能装软路由。」

失败时看哪里：看【依赖】里哪个 `✗`；看【网卡清单】是不是只有一块网口；端口 7890/1080/80/443 被占用会提示，冲突就换端口或先停掉占用程序再装。

### 2.2 演练安装（不改东西）

命令：

```bash
sudo bash install.sh --dry-run
```

预期：走完 0/7～5/7，打印「拓扑 / WAN / LAN / LAN 网关 / 加固 / 落点 / 不会改动」，最后一行「演练结束（没有改动任何东西）」，退出码 0。中途会让你选拓扑和填 SSID/密码，按提示输入。

失败时看哪里：提示「依赖不全」按第 1.2 节补齐；提示「没有找到任何物理网卡」查网卡和驱动；非交互执行时没给 `--topology` 会报「后台运行或参数给了…」，改成在终端里交互执行。

## 3. 救命通道（S8 第 2 段）

这一段只确认「出事时有工具可用」，**不运行 rescue / panic / restore-scripts 的改动动作**。过不了这一段，不允许进入第 4 段的安装或任何 `--apply`。

前提：第 2 段全过，并且小主机旁确实有键盘显示器（Q7 已确认可以接）。

### 3.1 确认包里有三个救援脚本

命令（在当前解压目录执行）：

```bash
ls -l bin/grayrouter-rescue.sh bin/grayrouter-panic.sh bin/grayrouter-restore-scripts.sh
```

预期：三个文件都在，大小为几百到几千字节。

失败时看哪里：缺文件说明包不完整，重新解压完整包；不要用缺救援脚本的包安装。

### 3.2 救援脚本语法预检（只读）

命令：

```bash
bash -n bin/grayrouter-rescue.sh bin/grayrouter-panic.sh bin/grayrouter-restore-scripts.sh && echo OK
```

预期：只打印 `OK`。`bash -n` 只检查语法，不执行任何命令。

失败时看哪里：哪一行报错就说明包里的脚本坏了，换完整包；不要装一个语法都过不了的救援通道。

### 3.3 确认卸载入口还在

命令：

```bash
ls -l uninstall.sh lib/common.sh
```

预期：两个文件都在当前解压目录里。

失败时看哪里：缺 `lib/common.sh` 时 `uninstall.sh` 会直接退出，重新解压完整包；**卸载脚本不在系统里，保留解压目录到确认安装成功之后**。

### 3.4 通过条件

第 3.1～3.3 全部通过，并且第 4 段装完后按 4.4 再验一次系统里的入口仍通过，才算救命通道就绪。任一不通过：不装、不改，先把问题记下来。

## 4. 首次安装（S8 第 3 段，改动项）

### 4.1 安装

命令（推荐交互向导，避免密码进入 shell 历史）：

```bash
sudo bash install.sh
```

自动化写法（密码会留在 shell 历史，仅在无人值守时用）：

```bash
sudo bash install.sh --yes --topology=A --ssid=MyAP --password='至少8位' --lan-ip=192.168.50.1
```

预期：依次走 0/7～7/7，打印「装前脚本快照」「配置写入 /etc/grayrouter/config.env」「脚本安装到 /opt/grayrouter/bin」「已建 /usr/local/bin 兼容链接」，附加单元段打印各项 `✓`，最后「安装完成。手机/电脑连 WiFi「…」或用网线接 LAN 口即可上网。」

失败时看哪里：
- 安装日志：`/var/lib/grayrouter/install.log`
- 操作流水（卸载按它逆序撤销）：`/var/lib/grayrouter/journal.tsv`
- 服务状态：`systemctl status grayrouter ua3f --no-pager`
- 附加单元报「无法确定面板账号」：说明不是用普通账号 `sudo`，退出后用普通账号重新执行第 4.1 条。
- 脚本语法预检失败会在落盘前中止，不会留下半装状态；按提示修包或换完整包。

### 4.2 装后自检（只读）

命令：

```bash
sudo bash install.sh --verify
```

预期：逐行 `CHECK|名字|ok|说明`，最后一行 `VERIFY_SUMMARY|fail=0`，退出码 0。各项包括配置文件、NetworkManager、LAN/AP 连接、LAN 地址、IP 转发、伪装层进程、伪装规则表、开机自启、出口连通。

失败时看哪里：看哪一行是 `fail`；配置文件缺失看 `/etc/grayrouter/config.env`；出口连通失败先查上游网线/校园网认证；伪装层失败看 `systemctl status ua3f` 和 `nft list table ip gray_ua3f`。

### 4.3 运行状态（只读）

命令：

```bash
sudo /opt/grayrouter/bin/router-status.sh
```

预期：打印【模式】【LAN / 热点】【客户端】【WAN / 上游】【转发 / 出网】【端口 / 冲突】；LAN 连接活动、LAN 有 IP、WAN 有 IP/默认网关、`ip_forward=1`、路由器能出网。

失败时看哪里：按报 `✗` 的段查；LAN 没起来看 `systemctl status grayrouter`；WAN 没 IP 看网线和上游认证；没有默认路由看 `ip route show default`。

### 4.4 装完再确认救命通道

命令：

```bash
ls -l /usr/local/bin/grayrouter-rescue.sh /usr/local/bin/grayrouter-panic.sh /usr/local/bin/grayrouter-restore-scripts.sh
sudo grayrouter-restore-scripts.sh list
```

预期：三个链接存在；`list` 能列出本次安装前生成的快照（`scripts-*_pre-install.tar.gz`），首次安装没有旧脚本时提示没有快照也算可达。

失败时看哪里：同第 3.1、3.2 节。这一步不过，后面任何改动类操作都不要做。

### 4.5 让客户端上网（验证）

命令（在小主机上，确认 NAT 后从 WAN 侧探公网）：

```bash
curl -s -m 6 -o /dev/null -w '%{http_code}\n' https://www.baidu.com
```

预期：`200` 或 `301`/`302` 一类 2xx/3xx。

失败时看哪里：先看第 4.3 节；再看客户端是否拿到 `192.168.50.x` 地址、网关是否是 `192.168.50.1`；校园网需要认证时先完成认证。

## 5. 本地终端救网（Q7）

适用：面板打不开、SSH 不通、刚改完就断网。全部在小主机本机终端用普通账号 `sudo` 执行。

### 5.1 第一步：先跑 rescue

命令：

```bash
sudo grayrouter-rescue.sh
```

预期：按 ①～⑤ 打印：关闭自动切换、删除 `metric 50` 默认路由、确认/重连主 WAN、重连拿 IP、校园网重新认证（有 bitsrun 时）、最后「√ 已恢复：<网口>（<IP>）能上公网」或「× 还是不通：检查网线 / 校园网是否被别的设备占用（一号一设备）」，并打印当前默认路由。

失败时看哪里：`/var/log/grayrouter-wanfail.log`；提示「还是没默认路由」先查网线和对端口；「还是没地址」查网线/上游 DHCP；认证失败看 bitsrun 的 `Config.yaml` 是否还在原目录。rescue 不改 LAN/AP，只动它自己加的 `metric 50` 路由和坏掉的 WAN。

### 5.2 第二步：热点回滚到 2.4GHz（panic）

命令：

```bash
sudo grayrouter-panic.sh manual
```

预期：打印目标 `band=bg channel=6`（或备份里的值），依次尝试 L1 nmcli 改参数、L2 备份 profile 覆盖、L3 重启 NetworkManager；成功打印「✅ L1/L2/L3 成功，已回到 2.4GHz」，退出码 0；全失败打印「❌ 前三层都没成功。最后一招：重启这台机器」，退出码 3。

失败时看哪里：`/var/log/grayrouter-panic.log`；备份参数在 `/root/grayrouter-backup/settings.txt`，profile 备份在 `/root/grayrouter-backup/Gray-Router.good.nmconnection`；退出码 3 就按提示 `sudo reboot`（netplan 开机会重建 2.4G 配置）。

注意：panic 会短暂断网，只能在本地终端做，不要隔着 SSH 执行。

### 5.3 第三步：脚本改坏了，回滚脚本

命令（先看有哪些快照）：

```bash
sudo grayrouter-restore-scripts.sh list
```

预期：列出 `/var/lib/grayrouter/snapshots/scripts-*.tar.gz`，并提示「恢复最近一份：sudo grayrouter-restore-scripts.sh restore latest」。

恢复命令：

```bash
sudo grayrouter-restore-scripts.sh restore latest
```

预期：打印「== 将恢复 ==」、快照名、文件数、前 12 个文件；输入 `y` 后先把当前脚本存成 `scripts-*_pre-restore.tar.gz`，再「✓ 已恢复脚本」，最后提示需要重启对应服务才完全生效（并打印服务名）。跳过确认用 `restore latest --yes`。

失败时看哪里：`/var/log/grayrouter-restore-scripts.log`；提示「快照包损坏，拒绝恢复」就换更早的快照；提示服务名时注意脚本里有一处笔误把 `grayrouter-watch.timer` 打成了 `grayrrouter-watch.timer`（`grayrouter-restore-scripts.sh:121`，待修），实际服务名是 `grayrouter-watch.timer`。重启网络相关服务会短暂断网，自己挑时机。

软路由更新后的版本化回退（需要安装包包含 `grayrouter-rollback.sh`）：

```bash
sudo grayrouter-rollback.sh list
sudo grayrouter-rollback.sh rollback previous
sudo grayrouter-rollback.sh rollback 1.51.4
```

`previous` 选择最近保存的版本命名快照；也可填写快照对应的 `X.Y.Z` 版本。恢复前会保留当前脚本为 `scripts-*_pre-rollback.tar.gz`，不会删除已有快照。默认需在本机终端输入 `y` 确认；恢复脚本文件不会重启相关服务，服务重启时机由操作者安排，网络服务重启可能短暂断网。

### 5.4 第四步：实在不行，卸载回原状

命令（必须在安装包解压目录里执行，脚本要读同目录 `lib/common.sh`）：

```bash
cd ~/GrayRouter-1.51.4 && sudo bash uninstall.sh
```

预期：提示「将撤销 GrayRouter 的所有改动（现有网络配置不受影响）。继续？ [n]」；输入 `y` 后走 1/3 停服务、2/3 按 `journal.tsv` 逆序回滚、3/3 清理，最后「卸载完成。WiFi 热点已删除；原有网络连接未受影响。」

失败时看哪里：`/var/lib/grayrouter/install.log`；`/var/lib/grayrouter/journal.tsv` 记录安装时做过的每一步，卸载按它逆序撤销；`journal.tsv` 缺失时脚本只提示「可能没装过」，不会强删系统网络配置。

## 6. S8 验证顺序（固定）

按下面顺序做，前一段不过不进下一段：

| 段 | 内容 | 命令 | 通过标准 | 失败时看哪里 |
|---|---|---|---|---|
| 1 只读 | 体检 | `bash grayrouter-doctor.sh` | 结论「可以装」 | 依赖/网卡清单 |
| 1 只读 | 演练 | `sudo bash install.sh --dry-run` | 「演练结束（没有改动任何东西）」 | 依赖、拓扑参数 |
| 2 救命通道 | 包内脚本在 | `ls -l bin/grayrouter-rescue.sh bin/grayrouter-panic.sh bin/grayrouter-restore-scripts.sh` | 三个文件都在 | 第 3.1 节 |
| 2 救命通道 | 语法预检 | `bash -n bin/grayrouter-rescue.sh bin/grayrouter-panic.sh bin/grayrouter-restore-scripts.sh && echo OK` | 打印 `OK` | 第 3.2 节 |
| 2 救命通道 | 卸载可用 | `ls -l uninstall.sh lib/common.sh` | 两个文件都在 | 重新解压完整包 |
| 3 改动 | 安装 | `sudo bash install.sh` | 打印「安装完成」 | `/var/lib/grayrouter/install.log` |
| 3 改动 | 装后自检 | `sudo bash install.sh --verify` | `VERIFY_SUMMARY\|fail=0` | 对应 `CHECK` 行 |
| 3 改动 | 再验救命通道 | `ls -l /usr/local/bin/grayrouter-{rescue,panic,restore-scripts}.sh` + `sudo grayrouter-restore-scripts.sh list` | 三个链接在；list 退出码 0 | 第 4.4 节 |
| 3 改动 | 每项改动后验外网 | `curl -s -m 6 -o /dev/null -w '%{http_code}\n' https://www.baidu.com` | 2xx/3xx | 第 4.3、4.5 节 |

**门禁规则**：第 2 段任一不通过，第 3 段不允许开始；第 3 段每一项改动做完，立刻重跑外网探测，不通过就停下并按第 5 节救网。T2 的验收脚本尚未进仓库，脚本级的「救命通道自检不过就拒绝 `--apply`」尚未落地，当前靠这张表人工执行（待 T2 完成、待真机验证）。

## 7. 面板侧（可选，待真机验证）

面板不参与软路由首次安装。需要时：

1. 把 `NetPanel.exe` 放到单独文件夹，首次启动会在同级 `data/` 生成空配置，按「首次设置」向导填软路由地址、账号、校园网用户名和密码。
2. 不复制桌面旧版的数据；旧版两个桌面目录只读，不删不改。
3. 面板里的「恢复上网」走三段确认；软路由不在线时只看本机网卡卡片。

### 7.1 面板版本回退

更新时保留的面板程序位于数据目录下的 `panel-versions/<版本>/NetPanel.exe`。退出当前面板后，可通过版本切换使用保留版本；手动切换时只替换当前程序文件并从原程序文件夹启动，不删除当前 `data/`。直接从保留版本目录运行副本时，面板会按副本所在位置解析数据目录，可能使用另一个相邻 `data/`。

### 7.2 数据迁移备份

当前 `DataMigration` 只在发现数据 schema 低于程序支持版本、需要迁移时备份整个数据目录；同级备份名为 `<数据目录名>.bak-<yyyyMMdd-HHmmss>`，例如 `data.bak-20261204-180420`，不是带连字符日期的 `data.bak-YYYY-MM-DD`。同秒重名时迁移会停止，不覆盖已有备份。迁移成功会保留备份；迁移失败或备份完成后的取消会从备份自动恢复数据，备份仍保留。要手动恢复时先完全退出面板，把当前数据目录移开，再将选中的备份复制回活动数据目录；保留原备份。

### 7.3 M6 状态

M6 面板更新与脚本包更新流程仍待协调者预检；脚本包更新、面板版本切换和回退均未在真机验证。本文不把尚未核验的远程命令入口写成操作步骤。

## 8. 当前实现与验证状态

- **B4 双向限速**：每台设备分别设置下载和上传速率，`0` 表示该方向不限速且保留规则，非零值为 `64–999999 kbit/s`。下载按 LAN 出方向目的 IP 分类，上传经 IFB 按源 IP 分类。尚未连接真实软路由验证。
- **B5 定时变更守卫**：变更确认窗口固定为 120 秒；确认后保留设置，超时未确认时由 systemd 定时任务执行对应回滚，覆盖路由/热点、WAN、网口角色和无线频段等守卫类型。尚未连接真实软路由验证。
- **R9 dnsmasq 恢复白名单**：备份中的 `dnsmasq-shared.d` 只接受空行、注释，以及 `dhcp-host=`、`cache-size=`、`min-cache-ttl=` 开头的配置行；其余内容会拒绝整包恢复。假根复核 5/5 通过，尚未在真实软路由验证；当前校验键名和前缀，不校验等号后的值。

## 9. 已知问题与待验证

- 版本号只用于各自组件：面板发布版为 1.52.0，内嵌软路由压缩包为 `GrayRouter-1.51.4`；发布前仍需分别核对两者的包名与校验值。
- `grayrouter-restore-scripts.sh:121` 提示里的 `grayrrouter-watch.timer` 是笔误，实际服务名 `grayrouter-watch.timer`。
- T2 验收脚本 `tools/field-test.sh` / `tools/field-test.ps1` 未进仓库，S8 的脚本级门禁尚未落地。
- 首次安装、`--verify`、rescue/panic/restore-scripts/uninstall 都未在真机跑过；本文命令以脚本静态内容为准，标的「待真机验证」需要软路由上线后逐条确认。
