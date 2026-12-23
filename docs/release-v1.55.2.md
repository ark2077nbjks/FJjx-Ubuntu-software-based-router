# Ubuntu Soft Router 1.55.2 · 客户端（设备类型门禁）+ GrayRouter 脚本包 1.55.0（2026-12-23）

在 `v1.55.1` 的基础上，客户端新增 **设备类型识别 +「只连 Ubuntu」门禁**（客户端 1.55.2）；脚本包不变（仍是 1.55.0，资产与 `v1.55.1` 同一份）。
完整功能见上一条发布说明 `v1.55.1`（6 页客户端 + 组件全量管理 + 流量趋势 + 连接探测等）。

## 下载

| 文件 | 大小 | SHA256 |
|---|---:|---|
| `UbuntuSoftRouter-1.55.2-windows-x64.zip` | 12,617,292 字节 | `2b53769f80503154384b97eefdfe60ee443e809eab06788557641eaa4de096e9` |
| `GrayRouter-1.55.0.zip` | 6,590,150 字节 | `b3bc6e0894831ded44cac1ad1b80b3af5412c8179fd1e41069e9a2a583008e2b`（与 v1.55.1 同一份，已签名） |
| `SHA256SUMS` | — | 上面两行（`sha256sum -c SHA256SUMS` 可直接校验） |

- Windows 校验：`certutil -hashfile UbuntuSoftRouter-1.55.2-windows-x64.zip SHA256`
- 客户端 zip **不含任何本机配置**（`config.json` / `known_hosts.json` / `window.json` 都不含，首次运行自动生成）；解压后双击 `ubuntu_soft_router.exe`。

## 这一版有什么（1.55.1 → 1.55.2）

**默认只连 Ubuntu**（防误连别的设备）：

- **连接前（L1，banner 预检，不发凭据）**：连接前先读 SSH banner——`Ubuntu OpenSSH` 放行；`Dropbear` / 未标 Ubuntu 的 OpenSSH → 弹出「目标看起来不是 Ubuntu」卡片，**不发起 SSH、不发送用户名/密码/密钥**。banner 读不到/不通 → 不拦（交给后续流程报错）。
- **认证后（L2，权威判定）**：读 `/etc/os-release` 的 ID + `/var/lib/grayrouter/VERSION`：
  - `ID=ubuntu` + 有 GrayRouter 版本 → 绿条 **`已连接 · Ubuntu 软路由 · GrayRouter x.y.z · hostname`**
  - `ID=ubuntu` 无脚本包 → 橙条「Ubuntu · 未检测到 GrayRouter 脚本包」（允许连接）
  - 其它 Linux / 未知 → **自动断开** + 门禁卡片
- 卡片永远有出口：**「仍然连接（不推荐）」**（只对当前 `host:port` 有效；断开 / 取消 / 换地址即复位）。banner 可被改（如 `DebianBanner no`），所以最终判定永远以认证后的 `/etc/os-release` 为准；真正的身份校验仍是 SSH 主机指纹 TOFU。
- 候选列表加**类型徽标**：`Ubuntu OpenSSH` / `非 Ubuntu 设备 · Dropbear`（红字）/ `SSH · <banner>`。
- 底部说明加一句「默认只连 Ubuntu；其它设备会被拦下（可手动放行）」。

（同时包含 `v1.55.1` 的连接探测 P1：本机网络/网关/候选列表 + 连接失败 22 端口诊断 + 已连接身份条。）

## 已知限制

- 「认证后非 Ubuntu」这条路径没有真机实测（测试网络里只有一台 dropbear 设备，过不了认证）——由单测覆盖（`device_type_test` 9 条，共 40 条 `flutter test` 全过）。
- 锁屏不暂停采样（只做了最小化 / 隐藏暂停）。
- 组件 `core` 被关闭 / 卸载后只能 SSH 恢复：`sudo bash /opt/grayrouter/bin/grayrouter-components.sh enable core`。
- 连接探测 P2（mDNS、`/24` 扫描）/ P3（1.56.0 avahi 自愈）尚未做。
