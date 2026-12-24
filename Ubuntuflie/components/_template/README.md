# components/ 随包组件模板（按需工具型）

`Ubuntuflie/components/<id>/` 是**随脚本包一起铺装**的组件目录：`install.sh` 会把每个非 `_template` 的组件
复制到 `/opt/grayrouter/components/<id>/`，并把 `manifest.json` 写到 `/etc/grayrouter/components.d/<id>.json`
（先在组件页出现，可 开 / 关 / 重装 / 卸载）。``_` 开头的目录（如 `_template`）只做模板，不安装。

## 做一个新的按需工具组件

1. 复制模板并改名（`<id>` 满足 `^[a-z][a-z0-9-]{1,31}$`，且不能以 `_` 开头）：
   ```bash
   cp -r Ubuntuflie/components/_template Ubuntuflie/components/<id>
   ```
2. 改 `components/<id>/manifest.json`：把 `__ID__` 全部换成 `<id>`，改 `name` / `desc` / `version`。
3. 把组件本体放到 `components/<id>/payload`（文件或目录都行）。模板脚本约定：
   - 装好（`payload` 在）且没开关文件 `/etc/grayrouter/<id>.off` → `INSTALLED=1 / ENABLED=1 / RUNNING=1`（组件页显示运行中 = 可用）；
   - 关闭 = 写 `/etc/grayrouter/<id>.off`；开启 = 删它；
   - 卸载 = 删 `payload`、运行时目录 `/var/lib/grayrouter/<id>/`、开关文件（脚本与清单留下供「重装」）；
   - 重装 = 从 `/var/lib/grayrouter/comp-backup/<id>-*.tar.gz` 里找含 `payload` 的备份恢复（模板会跳过不含 payload 的备份）。
4. 需要让 Windows 客户端调用的话，加 `cli.sh`（`ctl comp-call <id> <子命令> [参数…]` 会执行它）：
   子命令和参数只允许 `[A-Za-z0-9_.:@+=/-]`，不能含空格、斜杠开头以外的怪字符。
5. 把新增文件逐行追加到 `Ubuntuflie/package-files.txt`（打包工具按它校验和打包），再走正常发版流程。
6. 本机测试：`sudo bash Ubuntuflie/install.sh`（会铺装 `components/<id>/`）；组件页刷新可见。

参考实现：`Ubuntuflie/components/speedtest/`（网络测速：manifest + status/enable/disable/reinstall/remove + cli.sh + engine.py + targets.json）。
