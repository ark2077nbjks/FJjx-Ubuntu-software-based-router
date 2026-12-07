# rc.2 打包冒烟清单（草案）

- 日期：2026-12-06
- 起草：代码审核
- 状态：**草案（未执行）**。冻结收尾、GPT代码 停写 `tools/` 后由总指挥通知，再按本单正式跑。
- 对象：`release-test/NetPanel-1.52.0-rc.2`（面板 `1.52.0-rc.2`，嵌入脚本包 `1.51.4`）
- 依据：`tools/make_release.py`（第 52–56 行强校验内嵌包哈希；第 58–63 行收集 rescue；第 100–119 行生成 rescue/data/versions.json）

## 0. 打包前置

- [ ] 基线：在冻结后的源码（最新基线提交）上打包，记录提交号/tag。
- [ ] `Windowsfile/src/NetPanel.csproj` 的 `<Version>` = `1.52.0`（脚本第 41 行读它，`base_version` 必须匹配 `x.y.z`）。
- [ ] `Ubuntuflie/GrayRouter-1.51.4.zip` 存在（脚本第 52–53 行缺文件直接退出）。
- [ ] `release-test/NetPanel-1.52.0-rc.2` **不存在**（脚本第 49–50 行拒绝覆盖已有产物）。
- [ ] 运行：`python tools/make_release.py 2`（bash 下 `python3`；rc 号必须是正整数，不得带前导 0）。脚本会 `dotnet clean` Debug/Release 后 `dotnet publish`，退出码须为 0。

## 1. 包结构（静态核对）

- [ ] `NetPanel.exe` 存在；单文件自包含（`--self-contained true` + `PublishSingleFile=true` + `IncludeNativeLibrariesForSelfExtract`），体积约 187 MB 量级。
- [ ] `versions.json` 存在且可解析（JSON 合法），键为 `panel`、`embeddedScriptPack`。
- [ ] `rescue/` 下**正好 5 个**文件：`RescueTargets.ps1`、`一键恢复网络.bat`、`恢复网络默认.ps1`、`救命(SSH).bat`、`救命(SSH).ps1`；**无 `.bak*`**（脚本第 58–61 行按后缀过滤 `.bak`）。
- [ ] `data/` 下**只有** `README.md`，内容为「本目录不包含旧配置或用户数据…」（第 105–110 行）。
- [ ] 包内**无 `Ubuntuflie/`、无 `bin/`、无 `obj/`**（`dotnet publish --output` 只出运行时产物，脚本不复制源码目录）。
- [ ] `rescue/` 布局与运行时一致：`Windowsfile/src/Views/SystemView.xaml.cs:53` 读 `<exe 目录>/rescue`，包内是 `rescue/` 子目录而非与 exe 平铺。

## 2. versions.json 三处一致

- [ ] 第 1 处：`versions.json.panel` = `1.52.0-rc.2`。
- [ ] 第 2 处：`NetPanel.exe` 的 `ProductVersion` / `FileVersion` = `1.52.0-rc.2`（脚本以 `-p:Version=1.52.0-rc.2` 传入，双击属性页或 `(Get-Item).VersionInfo` 核对）。
- [ ] 第 3 处：`Windowsfile/src/NetPanel.csproj` 与 `Ubuntuflie/VERSION` = `1.52.0`（基线稳定版，不带 `-rc` 后缀；rc 后缀只出现在发布包）。
- [ ] 嵌入脚本包：`versions.json.embeddedScriptPack` = `1.51.4`，且与内嵌包版本一致；发布说明/CHANGELOG 写清「面板 1.52.0（rc.2）/ 嵌入脚本包冻结 1.51.4，新脚本 1.52.x 另做」（PLAN item 29）。

## 3. SHA256 与内嵌资源一致

- [ ] `sha256(Windowsfile/src/assets/GrayRouter.zip)` == `sha256(Ubuntuflie/GrayRouter-1.51.4.zip)` == `Ubuntuflie/SHA256SUMS` 的 `GrayRouter-1.51.4.zip` 行 = `B146D0D927D2BB1F32DDA3DEBF4FB6A37E36DB333B4ED7FF35A545C16E511327`（脚本第 54–56 行会强校验，不一致直接退出）。
- [ ] **校验文件（总指挥已定：成熟发布附校验文件，由 GPT代码 在 `tools/` 生成，代码审核不改 `tools/`）**：rc.2 包内生成的 `SHA256SUMS`（或同名校验文件）逐行与包内实际文件复算一致——至少覆盖 `NetPanel.exe` 与 `rescue/` 5 个文件；若含嵌入包行，也须等于 `B146…511327`。任一行不符即判不通过。
- [ ] 可选：逐文件记录 `rescue/` 5 个文件的 SHA256，便于比对「打包后未被改动」。

## 4. 启动冒烟（GUI，双击）

- [ ] 双击 `NetPanel.exe` 能启动（会请求管理员权限，属正常）。
- [ ] **浅色**外观启动不崩，主窗口正常显示。
- [ ] **深色**外观（Windows 深色模式 / 侧栏随系统外观）启动不崩，主窗口正常显示。
- [ ] **首次向导**：用空 `data/`（或首次启动、无配置）能弹出首次设置向导（两步），而非直接进主界面；向导能走完或能关闭。
- [ ] 既有行为不回归（可选）：单实例锁、托盘、切页不崩、诊断页不弹「出错了」错误框（前端-19 已修，重点复核）。

## 5. 记录与判据

- [ ] 每项填：负责人 / 时间 / 结果（通过/不通过/未核）/ 证据（截图、哈希、ProductVersion 输出）。
- [ ] 失败项写「现象 + 复现步骤」，**不改包内文件**，回到源码修后重出 rc.N+1。
- [ ] 全部通过后，把结果回填 `放行核对.md` 第 5 条，并由总指挥通知所有者。

## 已知口径（本轮核对，供打包时对照）

- 面板：`1.52.0`（rc.2 包为 `1.52.0-rc.2`）；嵌入脚本包：`1.51.4`。
- `Ubuntuflie/` 现有 `GrayRouter-1.51.2 ~ 1.51.7` 六个 zip；发布按既定用 `1.51.4` 嵌入，`SHA256SUMS` 是否保留 `1.51.7` 行待总指挥定。
