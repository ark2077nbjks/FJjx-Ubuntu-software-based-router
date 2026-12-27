// QQBot 页（P1）：只读看板 + 当前配置摘要 + 浏览器 WebUI 入口 + 必要运维（安装/连接/备份/卸载等）。
// 项目统一使用 prism_ui；Flutter 3.47+ 将 flutter/material.dart 标为 deprecated，暂保留以复用 Material 对话框/输入组件。
// ignore_for_file: deprecated_member_use
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_state.dart';
import '../../core/qqbot.dart';
import '../../core/url_opener.dart';

class QqbotPage extends StatefulWidget {
  final AppState state;
  const QqbotPage({super.key, required this.state});
  @override
  State<QqbotPage> createState() => _QqbotPageState();
}

class _QqbotPageState extends State<QqbotPage> {
  late final QqbotController c = QqbotController(widget.state);
  final _iid = TextEditingController(text: 'astrbot');
  final _port = TextEditingController(text: '6185');
  final _tag = TextEditingController(text: 'v4.30.5');
  final _mem = TextEditingController(text: '1024');
  String _selectedBackup = '';
  bool _wasConnected = false;

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_onState);
    _wasConnected = widget.state.connected;
    if (_wasConnected) unawaited(c.refresh());
  }

  void _onState() {
    if (!mounted) return;
    final nowConnected = widget.state.connected;
    if (nowConnected && !_wasConnected) unawaited(c.refresh());
    _wasConnected = nowConnected;
    setState(() {});
  }

  @override
  void dispose() {
    widget.state.removeListener(_onState);
    for (final x in [_iid, _port, _tag, _mem]) {
      x.dispose();
    }
    c.dispose();
    super.dispose();
  }

  Future<void> _copy(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('已复制$label')));
  }

  Future<void> _open(String url) async {
    if (!await openExternalUrl(url) && mounted) {
      await _copy('地址', url);
    }
  }

  Future<bool> _confirm(String title, String body) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('确认')),
        ],
      ),
    );
    return r == true;
  }

  Map<String, dynamic> _nextManifest() {
    if (c.catalog.isEmpty) return {'id': 'astrbot', 'name': 'AstrBot', 'description': ''};
    return c.catalog.first;
  }

  Future<void> _doInstall() async {
    final ok = await _confirm('安装 AstrBot', '将拉取镜像（最长约 10 分钟，占用外网带宽与磁盘），然后以内存限额创建容器并发布 WebUI 端口。不重启 dockerd，不改路由器网络。');
    if (!ok) return;
    await c.install({
      'backendId': _nextManifest()['id'] ?? 'astrbot',
      'instanceId': _iid.text.trim(),
      'webuiPort': int.tryParse(_port.text.trim()) ?? 6185,
      'imageTag': _tag.text.trim(),
      'memoryMb': int.tryParse(_mem.text.trim()) ?? 1024,
    });
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: AnimatedBuilder(
        animation: c,
        builder: (context, _) {
          return RefreshIndicator(
            onRefresh: () => c.refresh(),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Row(children: [
                  Expanded(child: Text('QQBot', style: Theme.of(context).textTheme.headlineSmall)),
                  IconButton(onPressed: c.busy || c.loading ? null : () => c.refresh(), icon: const Icon(Icons.refresh)),
                ]),
                const SizedBox(height: 4),
                Text('QQ 机器人控制平面（AstrBot + 现有 NapCat）。客户端只读看板；详细配置跳浏览器 WebUI。',
                    style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 12),
                if (!widget.state.connected) _banner('未连接路由器', error: true),
                if (c.checking) const LinearProgressIndicator(),
                if (c.loading && !c.busy) const LinearProgressIndicator(),
                if (c.busy) _busyCard(context),
                if (c.error.isNotEmpty) _banner(c.error, error: true),
                if (c.notice.isNotEmpty) _banner(c.notice),
                if (!c.supported && !c.checking && !c.loading)
                  _card(context, '需要升级脚本包', [
                    Text('QQBot 功能需要脚本包 1.59.0+（当前 ${widget.state.scriptVersion.isEmpty ? '未知' : widget.state.scriptVersion}）。旧包不会收到 qqbot-* 请求，避免 30 秒空等。'),
                    const SizedBox(height: 8),
                    OutlinedButton(onPressed: () => c.refresh(), child: const Text('重新探测')),
                  ]),
                if (c.supported) ...[
                  if (c.instances.isEmpty) _installCard(context) else ...[
                    for (final inst in c.instances) _instanceCard(context, inst),
                  ],
                  _napcatCard(context),
                  if (c.logs.isNotEmpty) _card(context, 'AstrBot 日志（脱敏尾部）', [
                    SelectableText(c.logs, style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12)),
                  ]),
                  if (c.diag.isNotEmpty) _card(context, '诊断（脱敏）', [
                    SelectableText(c.diag, style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12)),
                  ]),
                ],
                const SizedBox(height: 24),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _banner(String text, {bool error = false}) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: error ? cs.errorContainer : cs.primaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: SelectableText(text, style: TextStyle(color: error ? cs.onErrorContainer : cs.onPrimaryContainer)),
    );
  }

  Widget _busyCard(BuildContext context) => _card(context, '正在处理', [
        Row(children: [
          const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 12),
          Expanded(child: Text(c.busyText)),
        ]),
      ]);

  Widget _card(BuildContext context, String title, List<Widget> children) => Card(
        margin: const EdgeInsets.only(top: 12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            ...children,
          ]),
        ),
      );

  Widget _installCard(BuildContext context) {
    final m = _nextManifest();
    return _card(context, '安装 ${m['name'] ?? 'AstrBot'}', [
      Text('${m['description'] ?? ''}\n固定镜像 tag 与官方安全/时区/日志轮转；先 SSH 直连拉镜像（不进 ctl 队列），再快速创建容器并轮询启动。', style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        SizedBox(width: 160, child: TextField(controller: _iid, decoration: const InputDecoration(labelText: '实例名'))),
        SizedBox(width: 140, child: TextField(controller: _port, decoration: const InputDecoration(labelText: 'WebUI 端口'))),
        SizedBox(width: 170, child: TextField(controller: _tag, decoration: const InputDecoration(labelText: '镜像 tag'))),
        SizedBox(width: 130, child: TextField(controller: _mem, decoration: const InputDecoration(labelText: '内存 MiB'))),
      ]),
      const SizedBox(height: 10),
      FilledButton.icon(
        onPressed: c.busy || c.checking ? null : _doInstall,
        icon: const Icon(Icons.download),
        label: const Text('安装 QQBot 后端'),
      ),
      const SizedBox(height: 6),
      const Text('共享 Docker 内部网络连接 NapCat；6199 不暴露到 LAN，仅 6185 管理面板在 LAN。', style: TextStyle(fontSize: 12)),
    ]);
  }

  Widget _instanceCard(BuildContext context, Map<String, dynamic> inst) {
    final iid = '${inst['instanceId'] ?? ''}';
    final web = inst['webui'] is Map ? Map<String, dynamic>.from(inst['webui'] as Map) : <String, dynamic>{};
    final cont = inst['container'] is Map ? Map<String, dynamic>.from(inst['container'] as Map) : <String, dynamic>{};
    final ob = inst['onebot'] is Map ? Map<String, dynamic>.from(inst['onebot'] as Map) : <String, dynamic>{};
    final net = inst['network'] is Map ? Map<String, dynamic>.from(inst['network'] as Map) : <String, dynamic>{};
    final sum = inst['summary'] is Map ? Map<String, dynamic>.from(inst['summary'] as Map) : null;
    final token = '${inst['onebotToken'] ?? ''}';
    final port = inst['webuiPort'] ?? 6185;
    final path = '${inst['webuiUrlPath'] ?? '/'}';
    final baseUrl = 'http://${c.host}:$port$path';
    final running = cont['running'] == true;
    final health = '${web['health'] ?? 'unknown'}';
    final connected = ob['connected'] == true;
    final confirmed = ob['confirmed'] == true;
    return _card(context, 'AstrBot 实例 $iid', [
      Text('状态：$health｜容器：${cont['status'] ?? 'missing'}｜HTTP：${web['httpCode'] ?? 0}｜镜像：${inst['image'] ?? ''}'),
      if ((web['hint'] ?? '').toString().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('${web['hint']}', style: TextStyle(color: Theme.of(context).colorScheme.error))),
      Text('管理面板：$baseUrl｜网络：${inst['networkName'] ?? ''} 已接入=${net['attached'] == true}｜模式：${inst['hostMode'] ?? ''}'),
      if ((inst['summaryNote'] ?? '').toString().isNotEmpty) Text('摘要：${inst['summaryNote']}', style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.icon(onPressed: () => _open(baseUrl), icon: const Icon(Icons.open_in_browser), label: const Text('打开 AstrBot 管理面板')),
        OutlinedButton.icon(
          onPressed: c.busy ? null : () async {
            if (await _confirm('重启 AstrBot', '将短暂断开机器人，完成后再自动恢复。')) await c.control(iid, 'restart');
          },
          icon: const Icon(Icons.restart_alt),
          label: const Text('重启'),
        ),
        OutlinedButton(onPressed: c.busy ? null : () => c.control(iid, running ? 'stop' : 'start'), child: Text(running ? '停止' : '启动')),
        OutlinedButton(onPressed: c.busy ? null : () => c.loadLogs(iid), child: const Text('查看日志')),
        OutlinedButton(onPressed: c.busy ? null : () => c.loadDiag(iid), child: const Text('诊断')),
      ]),
      const Divider(height: 24),
      Text('OneBot 连接（NapCat）', style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 6),
      Text('受管条目：${ob['configured'] == true ? '已写入' : '未写入'}｜已连接=$connected｜日志确认=$confirmed｜预检=${ob['preflight'] is Map ? (ob['preflight'] as Map)['detail'] : '-'}'),
      if ((ob['target'] ?? '').toString().isNotEmpty) Text('目标：${ob['target']}', style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12)),
      const SizedBox(height: 6),
      SelectableText('OneBot v11 参数（先在 AstrBot 管理面板「机器人」创建并启用）：主机 0.0.0.0，端口 6199，路径 /ws，token 如下（页面掩码，按钮可复制）',
          style: Theme.of(context).textTheme.bodySmall),
      Row(children: [
        Expanded(child: SelectableText(token.isEmpty ? '（无 token）' : '${token.substring(0, 4)}••••${token.substring(token.length - 4)}', style: const TextStyle(fontFamily: 'JetBrainsMono'))),
        IconButton(onPressed: token.isEmpty ? null : () => _copy('OneBot token', token), icon: const Icon(Icons.copy), tooltip: '复制 token'),
      ]),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.tonal(
          onPressed: c.busy ? null : () async {
            if (await _confirm('连接 NapCat', '将把 NapCat 接入专用 Docker 网络、写入受管条目并重启 NapCat 一次（QQ 短暂离线）。写前自动备份，失败回滚；现有 nb2 条目原样保留。')) {
              await c.connectOneBot(iid);
            }
          },
          child: const Text('连接 NapCat'),
        ),
        OutlinedButton(
          onPressed: c.busy || ob['configured'] != true ? null : () async {
            if (await _confirm('断开 NapCat', '将移除受管条目并重启 NapCat 一次；nb2 不动。')) await c.disconnectOneBot(iid);
          },
          child: const Text('断开连接'),
        ),
      ]),
      if (sum != null) ...[
        const Divider(height: 24),
        Text('AstrBot 当前配置摘要（白名单，无 API Key）', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        Text('模型服务商：${(sum['providers'] as List?)?.length ?? 0} 个｜机器人平台：${(sum['platforms'] as List?)?.length ?? 0} 个｜白名单 ${sum['enableIdWhiteList'] == true ? '启用(${sum['whiteListCount'] ?? 0}人)' : '未启用'}'),
        for (final p in (sum['providers'] as List?) ?? const []) if (p is Map) Text('· ${p['id'] ?? ''}｜${p['type'] ?? ''}｜${p['model'] ?? ''}｜${p['api_base'] ?? ''}', style: const TextStyle(fontSize: 12)),
        for (final p in (sum['platforms'] as List?) ?? const []) if (p is Map) Text('· 平台 ${p['id'] ?? ''}｜${p['type'] ?? ''}｜${p['enable'] == true ? '启用' : '停用'}', style: const TextStyle(fontSize: 12)),
      ],
      const Divider(height: 24),
      Text('更多操作', style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton(onPressed: c.busy ? null : () => c.backup(iid), child: const Text('备份数据')),
        OutlinedButton(onPressed: c.busy || c.backups.isEmpty ? null : () async {
          if (await _confirm('恢复备份', '将停止 AstrBot、替换 data（必要时恢复 NapCat 受管配置并重启 NapCat）。失败自动回滚当前数据。')) {
            await c.restore(iid, _selectedBackup.isEmpty ? '${c.backups.first['name']}' : _selectedBackup);
          }
        }, child: const Text('恢复最近备份')),
        OutlinedButton(onPressed: c.busy ? null : () async {
          if (await _confirm('卸载 QQBot 容器', '删除 AstrBot 容器并断开共享网络；默认保留 data 与备份。')) await c.remove(iid);
        }, child: const Text('卸载（保留数据）')),
      ]),
      if (c.backups.isNotEmpty) ...[
        const SizedBox(height: 6),
        DropdownButton<String>(
          isExpanded: true,
          value: c.backups.any((b) => '${b['name']}' == _selectedBackup) ? _selectedBackup : null,
          hint: Text('备份：共 ${c.backups.length} 份（可选指定恢复）'),
          items: [
            for (final b in c.backups)
              DropdownMenuItem(value: '${b['name']}', child: Text('${b['name']}  (${((b['size'] ?? 0) / 1024).round()} KiB)')),
          ],
          onChanged: (v) => setState(() => _selectedBackup = v ?? ''),
        ),
      ],
    ]);
  }

  Widget _napcatCard(BuildContext context) {
    final n = c.napcat;
    if (n == null) return _card(context, 'NapCat', [const Text('正在探测 NapCat…（旧脚本包/探测失败时看诊断）')]);
    final w = n['webui'] is Map ? Map<String, dynamic>.from(n['webui'] as Map) : null;
    final port = w?['port'] ?? 6099;
    final path = w?['path'] ?? '/webui/';
    final url = 'http://${c.host}:$port$path';
    final token = '${w?['token'] ?? ''}';
    return _card(context, 'NapCat（现有容器，不重建）', [
      Text('容器：${n['container'] ?? 'napcat'}｜运行=${n['running'] == true}｜状态=${n['status'] ?? '-'}｜账号配置：${(n['accounts'] as List?)?.join(', ') ?? '-'}'),
      if ((n['error'] ?? '').toString().isNotEmpty) Text('${n['error']}', style: TextStyle(color: Theme.of(context).colorScheme.error)),
      if ((n['loginHint'] ?? '').toString().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('${n['loginHint']}')),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.tonalIcon(onPressed: w == null ? null : () => _open(url), icon: const Icon(Icons.open_in_browser), label: const Text('打开 NapCat 面板')),
        OutlinedButton(onPressed: token.isEmpty ? null : () => _copy('NapCat WebUI token', token), child: const Text('复制 NapCat 登录 token')),
      ]),
      const SizedBox(height: 4),
      Text('面板地址：$url${w?['enable2FA'] == true ? '（已开 2FA，需输验证器码）' : ''}', style: Theme.of(context).textTheme.bodySmall),
    ]);
  }
}
