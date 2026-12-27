// QQ 机器人页：大白话一键管理（自动安装/接入/切号/名单），技术细节收进「高级详情」。
// 项目统一使用 prism_ui；Flutter 3.47+ 将 flutter/material.dart 标为 deprecated，暂保留以复用 Material 组件。
// ignore_for_file: deprecated_member_use
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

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
  Timer? _timer;
  String _selectedBackup = '';
  String _autoTriedKey = '';
  DateTime _autoTriedAt = DateTime.fromMillisecondsSinceEpoch(0);
  String _autoFailedKey = '';
  DateTime _nextPollAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _recoverUntil = DateTime.fromMillisecondsSinceEpoch(0);
  bool _wasConnected = false;

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_onState);
    _wasConnected = widget.state.connected;
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _tick());
    if (_wasConnected) unawaited(_loadAndAuto());
  }

  Future<void> _loadAndAuto() async {
    await c.refresh(quiet: true);
    if (mounted) _maybeAuto();
  }

  void _onState() {
    if (!mounted) return;
    final nowConnected = widget.state.connected;
    if (nowConnected && !_wasConnected) unawaited(_loadAndAuto());
    _wasConnected = nowConnected;
    setState(() {});
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.state.removeListener(_onState);
    for (final x in [_iid, _port, _tag, _mem]) {
      x.dispose();
    }
    c.dispose();
    super.dispose();
  }

  Future<void> _tick() async {
    if (!mounted || !widget.state.connected || c.busy || c.loading || c.checking) return;
    final now = DateTime.now();
    if (now.isBefore(_nextPollAt)) return;
    _nextPollAt = now.add(Duration(seconds: _pollSeconds()));
    await c.refreshStatusOnly();
    if (!mounted) return;
    _maybeAuto();
  }

  int _pollSeconds() {
    if (DateTime.now().isBefore(_recoverUntil)) return 3;
    if (!c.supported || c.instances.length != 1) return 8;
    final inst = c.instances.first;
    final login = _asMap(c.napcat?['login']);
    final loginQq = login['available'] == true && login['isLogin'] == true ? '${login['qq'] ?? ''}' : '';
    final ob = _asMap(inst['onebot']);
    final bound = '${inst['account'] ?? ''}';
    if (ob['connected'] == true && bound == loginQq) return 12;
    if (login['available'] == true && loginQq.isEmpty) return 3;
    return login['available'] == true ? 3 : 10;
  }

  Map<String, dynamic> _asMap(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

  String _autoKeyFor(Map<String, dynamic> instKey) {
    final n = c.napcat;
    final login = _asMap(n?['login']);
    final qq = login['isLogin'] == true ? '${login['qq'] ?? ''}' : '';
    final ob = _asMap(instKey['onebot']);
    return '$qq|${instKey['account'] ?? ''}|${ob['connected'] == true}';
  }

  String _currentAutoKey() {
    if (c.instances.length != 1) return '';
    return _autoKeyFor(c.instances.first);
  }

  Future<void> _autoConnect(String iid, String key) async {
    final ok = await c.connectOneBot(iid, auto: true);
    if (!mounted) return;
    setState(() {
      _autoFailedKey = ok ? '' : key;
      if (ok) _recoverUntil = DateTime.now().add(const Duration(seconds: 20));
    });
    if (ok) _maybeAuto();
  }

  void _maybeAuto() {
    if (!mounted || c.busy || c.loading || c.checking || !c.supported) return;
    if (DateTime.now().isBefore(_recoverUntil)) return;
    final list = c.instances;
    if (list.length != 1) return;
    final inst = list.first;
    final login = _asMap(c.napcat?['login']);
    if (login['available'] != true || login['isLogin'] != true) {
      _autoTriedKey = '';
      return;
    }
    final qq = '${login['qq'] ?? ''}';
    if (qq.isEmpty) return;
    final ob = _asMap(inst['onebot']);
    final bound = '${inst['account'] ?? ''}';
    if ('${inst['autoPausedFor'] ?? ''}' == qq) return;
    if (ob['connected'] == true && bound == qq) return;
    final key = _autoKeyFor(inst);
    final now = DateTime.now();
    if (_autoTriedKey == key && now.difference(_autoTriedAt) < const Duration(seconds: 45)) return;
    _autoTriedKey = key;
    _autoTriedAt = now;
    _autoFailedKey = '';
    final iid = '${inst['instanceId'] ?? ''}';
    if (iid.isNotEmpty) unawaited(_autoConnect(iid, key));
  }

  String? _napcatLoginUrl() {
    final n = c.napcat;
    if (n == null) return null;
    final w = _asMap(n['webui']);
    if (w.isEmpty) return null;
    final port = w['port'] ?? 6099;
    final path = '${w['path'] ?? '/webui/'}';
    var url = 'http://${c.host}:$port$path';
    final token = '${w['token'] ?? ''}';
    if (token.isNotEmpty) url = Uri.parse(url).replace(queryParameters: {'token': token}).toString();
    return url;
  }

  String _panelUrl(Map<String, dynamic> inst) =>
      'http://${c.host}:${inst['webuiPort'] ?? 6185}${inst['webuiUrlPath'] ?? '/'}';

  Future<void> _copy(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('已复制$label')));
  }

  Future<bool> _open(String url) async {
    if (await openExternalUrl(url)) return true;
    if (mounted) {
      await _copy('地址', url);
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('没有自动打开浏览器，地址已复制：$url')));
      }
    }
    return false;
  }

  Future<void> _openPanel(String url, String username, String password) async {
    final opened = await _open(url);
    if (!opened || password.isEmpty || !mounted) return;
    await Clipboard.setData(ClipboardData(text: password));
    if (!mounted) return;
    final who = username.isEmpty ? '' : '（账号 $username）';
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('已复制面板密码$who，打开后粘贴即可登录')));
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
    final ok = await _confirm(
      '一键安装并启动',
      '将下载并启动 QQ 机器人程序（约 2–5 分钟，只做一次），随后自动完成 QQ 对接并短暂重启相关服务一次，期间 QQ 可能短暂离线。请保持已连接路由器。',
    );
    if (!ok) return;
    _autoTriedKey = '';
    _autoFailedKey = '';
    _autoTriedAt = DateTime.fromMillisecondsSinceEpoch(0);
    await c.installAndConnect({
      'backendId': _nextManifest()['id'] ?? 'astrbot',
      'instanceId': _iid.text.trim(),
      'webuiPort': int.tryParse(_port.text.trim()) ?? 6185,
      'imageTag': _tag.text.trim(),
      'memoryMb': int.tryParse(_mem.text.trim()) ?? 1024,
    });
    if (mounted) _maybeAuto();
  }

  Future<void> _manualConnect(Map<String, dynamic> inst, String title) async {
    final iid = '${inst['instanceId'] ?? ''}';
    if (iid.isEmpty) return;
    final ok = await _confirm(title, '会自动完成连接设置，并短暂重启相关服务一次（QQ 可能短暂离线），完成后会出现在这里。');
    if (!ok) return;
    _autoTriedKey = _autoKeyFor(inst);
    _autoTriedAt = DateTime.now();
    _autoFailedKey = '';
    final done = await c.connectOneBot(iid);
    if (mounted) {
      setState(() {
        _autoFailedKey = done ? '' : _currentAutoKey();
        if (done) _recoverUntil = DateTime.now().add(const Duration(seconds: 20));
      });
      _maybeAuto();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: AnimatedBuilder(
        animation: c,
        builder: (context, _) {
          return RefreshIndicator(
            onRefresh: () async {
              await c.refresh(quiet: true);
              _maybeAuto();
            },
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Row(children: [
                  Expanded(child: Text('QQ 机器人', style: Theme.of(context).textTheme.headlineSmall)),
                  IconButton(onPressed: c.busy || c.loading ? null : () => c.refresh(), icon: const Icon(Icons.refresh), tooltip: '刷新'),
                ]),
                const SizedBox(height: 4),
                Text('一键安装、连接、换号；电脑或手机扫一下码就行。', style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 12),
                if (!widget.state.connected) _banner('还没连上路由器，请先在上方连接路由器。', error: true),
                if (c.checking) const LinearProgressIndicator(),
                if (c.loading && !c.busy) const LinearProgressIndicator(),
                if (c.busy) _busyCard(context),
                if (c.error.isNotEmpty) _banner(c.error, error: true),
                if (c.notice.isNotEmpty) _banner(c.notice),
                if (!c.supported && !c.checking && !c.loading && widget.state.connected)
                  _card(context, '需要升级脚本包', [
                    Text('QQBot 功能需要脚本包 1.59.1 以上（当前 ${widget.state.scriptVersion.isEmpty ? '未知' : widget.state.scriptVersion}）。升级后再点刷新即可。'),
                    const SizedBox(height: 8),
                    OutlinedButton(onPressed: () => c.refresh(), child: const Text('重新检查')),
                  ]),
                if (c.supported) ...[
                  if (c.instances.isEmpty) _installCard(context),
                  for (final inst in c.instances) _instanceMainCard(context, inst),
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

  Widget _statusHero({required IconData icon, required String title, required String subtitle, bool good = false}) {
    final cs = Theme.of(context).colorScheme;
    final bg = good ? cs.primaryContainer : cs.secondaryContainer;
    final fg = good ? cs.onPrimaryContainer : cs.onSecondaryContainer;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: fg, size: 30),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(color: fg, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(subtitle, style: TextStyle(color: fg)),
        ])),
      ]),
    );
  }

  Widget _installCard(BuildContext context) {
    final m = _nextManifest();
    final desc = '${m['description'] ?? ''}'.trim();
    return _card(context, 'QQ 机器人还没安装', [
      Text(desc.isEmpty ? '点一下就会自动装好并接上 QQ。' : desc),
      const SizedBox(height: 4),
      const Text('首次需要下载程序，约 2–5 分钟，只做一次。'),
      const SizedBox(height: 10),
      FilledButton.icon(
        onPressed: c.busy || c.checking ? null : _doInstall,
        icon: const Icon(Icons.download),
        label: const Text('一键安装并启动'),
      ),
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.zero,
        title: const Text('高级设置（不用懂，保持默认即可）'),
        children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            SizedBox(width: 150, child: TextField(controller: _iid, decoration: const InputDecoration(labelText: '名字'))),
            SizedBox(width: 130, child: TextField(controller: _port, decoration: const InputDecoration(labelText: '管理端口'))),
            SizedBox(width: 150, child: TextField(controller: _tag, decoration: const InputDecoration(labelText: '程序版本'))),
            SizedBox(width: 120, child: TextField(controller: _mem, decoration: const InputDecoration(labelText: '内存上限'))),
          ]),
        ],
      ),
    ]);
  }

  String _accessSignature(dynamic access) {
    if (access is! Map) return '';
    final fs = access['fields'];
    if (fs is! List) return '';
    return fs.whereType<Map>().map((f) {
      final vals = f['value'] is List ? (f['value'] as List).join(',') : '${f['value'] ?? ''}';
      return '${f['key']}=$vals';
    }).join(';');
  }

  Widget _instanceMainCard(BuildContext context, Map<String, dynamic> inst) {
    final cs = Theme.of(context).colorScheme;
    final iid = '${inst['instanceId'] ?? ''}';
    final web = _asMap(inst['webui']);
    final cont = _asMap(inst['container']);
    final ob = _asMap(inst['onebot']);
    final cn = c.napcat;
    final login = _asMap(cn?['login']);
    final nw = _asMap(cn?['webui']);
    final bound = '${inst['account'] ?? ''}';
    final running = cont['running'] == true;
    final connected = ob['connected'] == true;
    final loginAvailable = login['available'] == true;
    final loggedIn = loginAvailable && login['isLogin'] == true;
    final loginQq = loggedIn ? '${login['qq'] ?? ''}' : '';
    final nick = loggedIn ? '${login['nick'] ?? ''}' : '';
    final scanUrl = _napcatLoginUrl();
    final panelUrl = _panelUrl(inst);
    final panelAuth = _asMap(inst['panelAuth']);
    final panelUsername = '${panelAuth['username'] ?? ''}';
    final panelPassword = '${panelAuth['password'] ?? ''}';
    final qrUrl = loginAvailable && !loggedIn ? '${login['qrUrl'] ?? ''}'.trim() : '';
    final qrAccepted = login['qrAccepted'] == true;
    final recovering = running && !connected && bound.isNotEmpty && DateTime.now().isBefore(_recoverUntil) && !(loggedIn && bound == loginQq);
    final token = '${inst['onebotToken'] ?? ''}';
    final btnDisabled = c.busy || c.loading || c.checking;
    final autoFailed = _autoFailedKey.isNotEmpty && _autoFailedKey == _autoKeyFor(inst);
    var scanActionAdded = false;
    var showQr = false;
    Widget hero;
    final actions = <Widget>[];

    if (!running) {
      hero = _statusHero(icon: Icons.power_settings_new, title: 'QQ 机器人已停止', subtitle: '点一下启动并自动接好 QQ。');
      actions.add(FilledButton.icon(
        onPressed: btnDisabled ? null : () => _manualConnect(inst, '启动并接入 QQ'),
        icon: const Icon(Icons.play_arrow),
        label: const Text('一键启动并接入'),
      ));
    } else if (recovering) {
      hero = _statusHero(icon: Icons.sync, title: '正在恢复登录 QQ $bound', subtitle: '服务刚重启，正在用这个账号自动登录，请稍等几秒。');
    } else if (loggedIn && loginQq.isNotEmpty) {
      if (bound == loginQq && connected) {
        hero = _statusHero(
          icon: Icons.check_circle,
          good: true,
          title: '已接入 QQ $loginQq · 正在工作',
          subtitle: nick.isEmpty ? '可以开始聊天了。' : '登录账号：$nick；可以开始聊天了。',
        );
        actions.add(OutlinedButton.icon(
          onPressed: btnDisabled ? null : () => _manualConnect(inst, '重新连接 QQ $loginQq'),
          icon: const Icon(Icons.sync),
          label: const Text('重新连接'),
        ));
      } else if (bound == loginQq) {
        final paused = '${inst['autoPausedFor'] ?? ''}' == loginQq;
        hero = paused
            ? _statusHero(icon: Icons.link_off, title: '已断开 QQ 连接', subtitle: '需要时点一下重新接入。')
            : autoFailed
                ? _statusHero(icon: Icons.sync_problem, title: '还没接入 QQ $loginQq', subtitle: '自动接入没成功，点下面按钮重试；稍后也会自动再试。')
                : _statusHero(icon: Icons.sync, title: '正在接入 QQ $loginQq', subtitle: '稍等几秒会自动完成；也可以点下面按钮重试。');
        actions.add(FilledButton.icon(
          onPressed: btnDisabled ? null : () => _manualConnect(inst, '接入 QQ $loginQq'),
          icon: const Icon(Icons.link),
          label: Text('一键接入 QQ $loginQq'),
        ));
      } else {
        hero = _statusHero(
          icon: Icons.swap_horiz,
          title: '发现新 QQ $loginQq',
          subtitle: autoFailed
              ? (bound.isEmpty ? '自动接入没成功，点下面按钮重试；稍后也会自动再试。' : '自动切换没成功，点下面按钮重试；稍后也会自动再试。')
              : (bound.isEmpty ? '正在自动接入…' : '正在从 QQ $bound 自动切换过来…'),
        );
        actions.add(FilledButton.icon(
          onPressed: btnDisabled ? null : () => _manualConnect(inst, bound.isEmpty ? '接入 QQ $loginQq' : '切换到 QQ $loginQq'),
          icon: const Icon(Icons.swap_horiz),
          label: Text(bound.isEmpty ? '一键接入 QQ $loginQq' : '切换到 QQ $loginQq'),
        ));
      }
    } else if (loginAvailable && !loggedIn) {
      showQr = qrUrl.isNotEmpty;
      hero = qrAccepted
          ? _statusHero(icon: Icons.how_to_reg, title: '已扫码，请在手机上确认', subtitle: '在手机 QQ 里点确认后会自动接好，不用再点。')
          : _statusHero(icon: Icons.qr_code_scanner, title: '等待手机 QQ 扫码登录', subtitle: '用手机 QQ 扫下面的二维码，登录后会自动接好，不用再点。');
      if (scanUrl != null) {
        scanActionAdded = true;
        if (qrUrl.isEmpty) {
          actions.add(FilledButton.icon(
            onPressed: () => _open(scanUrl),
            icon: const Icon(Icons.open_in_browser),
            label: const Text('打开扫码登录页'),
          ));
        } else {
          actions.add(OutlinedButton.icon(
            onPressed: () => _open(scanUrl),
            icon: const Icon(Icons.open_in_browser),
            label: const Text('打不开二维码？用浏览器登录'),
          ));
        }
      }
      actions.add(OutlinedButton(
        onPressed: btnDisabled ? null : () => _manualConnect(inst, '连接 QQ'),
        child: const Text('我已扫码，立即连接'),
      ));
    } else if (connected && bound.isNotEmpty) {
      hero = _statusHero(
        icon: Icons.check_circle,
        good: true,
        title: '已接入 QQ $bound · 正在工作',
        subtitle: loginAvailable ? '连接正常。' : '连接已就绪；NapCat 登录信息读取稍慢，会自动重试（开了两步验证时以 NapCat 面板为准）。',
      );
      actions.add(OutlinedButton.icon(
        onPressed: btnDisabled ? null : () => _manualConnect(inst, '重新连接 QQ $bound'),
        icon: const Icon(Icons.sync),
        label: const Text('重新连接'),
      ));
    } else {
      hero = _statusHero(icon: Icons.link, title: '还没接入 QQ', subtitle: '点一下自动完成全部设置；还没登录 QQ 时会提示扫码。');
      actions.add(FilledButton.icon(
        onPressed: btnDisabled ? null : () => _manualConnect(inst, '连接 QQ'),
        icon: const Icon(Icons.link),
        label: const Text('一键接入 QQ'),
      ));
    }

    final ad = _asMap(ob['adapter']);
    final pre = _asMap(ob['preflight']);
    final sum = inst['summary'] is Map ? Map<String, dynamic>.from(inst['summary'] as Map) : null;
    final access = inst['access'];
    return _card(context, 'QQ 机器人', [
      hero,
      if (showQr)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: QqLoginQrPanel(data: qrUrl, accepted: qrAccepted),
        ),
      if ((c.napcat?['loginHint'] ?? '').toString().isNotEmpty && loginAvailable)
        Padding(padding: const EdgeInsets.only(top: 8), child: Text('${c.napcat?['loginHint']}', style: Theme.of(context).textTheme.bodySmall)),
      if (panelUsername.isNotEmpty && panelPassword.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('${inst['backendName'] ?? '机器人'} 面板账号：$panelUsername；点“模型/高级设置”会自动复制密码。', style: Theme.of(context).textTheme.bodySmall),
        ),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        ...actions,
        if (scanUrl != null && !scanActionAdded)
          OutlinedButton.icon(onPressed: () => _open(scanUrl), icon: const Icon(Icons.qr_code), label: const Text('打开扫码登录页')),
        OutlinedButton.icon(
          onPressed: () => _openPanel(panelUrl, panelUsername, panelPassword),
          icon: const Icon(Icons.settings),
          label: Text(panelPassword.isNotEmpty ? '模型/高级设置（自动复制密码）' : '模型/高级设置'),
        ),
      ]),
      if (access is Map && access['fields'] is List && (access['fields'] as List).isNotEmpty) ...[
        const SizedBox(height: 14),
        _AccessFormCard(
          key: ValueKey('access-$iid-${_accessSignature(access)}'),
          access: Map<String, dynamic>.from(access),
          busy: c.busy,
          onSave: (vals) => c.saveAccess(iid, vals),
        ),
      ] else ...[
        const SizedBox(height: 14),
        Text('谁可以和机器人聊天', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        const Text('机器人程序首次启动后，这里会出现 QQ 号名单，直接填号码即可。', style: TextStyle(fontSize: 12)),
      ],
      const SizedBox(height: 10),
      Card(
        margin: EdgeInsets.zero,
        child: ExpansionTile(
          title: const Text('高级详情（给懂的人看）'),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SelectableText('容器：${cont['status'] ?? 'missing'}｜HTTP：${web['httpCode'] ?? 0}｜镜像：${inst['image'] ?? ''}｜网络已接入：${_asMap(inst['network'])['attached'] == true}'),
                SelectableText('QQ 接入目标：${(ob['target'] ?? '').toString().isEmpty ? '尚未写入' : ob['target']}｜预检：${pre.isEmpty ? '-' : '${pre['reachable']} ${pre['detail'] ?? ''}'}'),
                SelectableText('适配器：${ad['found'] == true ? '${ad['adapterId']}（${ad['enabled'] == true ? '启用' : '停用'}）端口 ${ad['port'] ?? '-'}' : '尚未创建'}｜已重启：${cont['restartCount'] ?? 0} 次'),
                if ((web['hint'] ?? '').toString().isNotEmpty) Text('${web['hint']}', style: TextStyle(color: cs.error)),
                const SizedBox(height: 6),
                if (token.isNotEmpty)
                  Row(children: [
                    Expanded(child: SelectableText(token.length <= 8 ? '••••••••' : '${token.substring(0, 4)}••••${token.substring(token.length - 4)}', style: const TextStyle(fontFamily: 'JetBrainsMono'))),
                    IconButton(onPressed: () => _copy('连接密钥', token), icon: const Icon(Icons.copy), tooltip: '复制连接密钥'),
                  ]),
                if (nw.isNotEmpty)
                  Wrap(spacing: 8, runSpacing: 4, children: [
                    Text('NapCat：${cn?['container'] ?? 'napcat'}｜运行=${cn?['running'] == true}｜${cn?['loginHint'] ?? ''}', style: const TextStyle(fontSize: 12)),
                    TextButton(onPressed: () => _copy('NapCat 登录 token', '${nw['token'] ?? ''}'), child: const Text('复制 NapCat token')),
                  ]),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  OutlinedButton(
                    onPressed: btnDisabled ? null : () async {
                      if (await _confirm('重启机器人程序', '会短暂断开机器人，完成后自动恢复。')) await c.control(iid, 'restart');
                    },
                    child: const Text('重启程序'),
                  ),
                  OutlinedButton(onPressed: btnDisabled ? null : () => c.control(iid, running ? 'stop' : 'start'), child: Text(running ? '停止' : '启动')),
                  OutlinedButton(onPressed: btnDisabled ? null : () => c.loadLogs(iid), child: const Text('查看日志')),
                  OutlinedButton(onPressed: btnDisabled ? null : () => c.loadDiag(iid), child: const Text('诊断')),
                  OutlinedButton(onPressed: btnDisabled ? null : () => c.backup(iid), child: const Text('备份数据')),
                  OutlinedButton(
                    onPressed: btnDisabled || c.backups.isEmpty ? null : () async {
                      if (await _confirm('恢复备份', '会短暂停止机器人程序，恢复备份数据后会重新启动。')) {
                        await c.restore(iid, _selectedBackup.isEmpty ? '${c.backups.first['name']}' : _selectedBackup);
                      }
                    },
                    child: const Text('恢复最近备份'),
                  ),
                  OutlinedButton(
                    onPressed: btnDisabled || ob['configured'] != true ? null : () async {
                      if (await _confirm('断开 QQ 连接', '会移除本页的 QQ 连接设置并短暂重启 QQ 服务一次；其他连接不受影响，需要时可在上方点一键接入重新连接。')) await c.disconnectOneBot(iid);
                    },
                    child: const Text('断开 QQ 连接'),
                  ),
                  OutlinedButton(
                    onPressed: btnDisabled ? null : () async {
                      if (await _confirm('卸载机器人程序', '会删除机器人程序容器并断开连接，默认保留数据和备份。')) await c.remove(iid);
                    },
                    child: const Text('卸载（保留数据）'),
                  ),
                ]),
                if (c.backups.isNotEmpty)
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
                if (sum != null) ...[
                  const Divider(height: 20),
                  ..._summaryWidgets(context, sum),
                ],
                if (c.logs.isNotEmpty) ...[
                  const Divider(height: 20),
                  Text('运行日志（脱敏尾部）', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 4),
                  SelectableText(c.logs, style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12)),
                ],
                if (c.diag.isNotEmpty) ...[
                  const Divider(height: 20),
                  Text('诊断信息（脱敏）', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 4),
                  SelectableText(c.diag, style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12)),
                ],
              ]),
            ),
          ],
        ),
      ),
    ]);
  }

  List<Widget> _summaryWidgets(BuildContext context, Map<String, dynamic> sum) {
    final out = <Widget>[];
    final sections = sum['sections'];
    if (sections is List) {
      for (final sec in sections.whereType<Map>()) {
        out.add(Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('${sec['title'] ?? ''}', style: Theme.of(context).textTheme.titleSmall),
        ));
        for (final item in (sec['items'] is List ? sec['items'] as List : const []).whereType<Map>()) {
          final kind = '${item['kind'] ?? ''}';
          if (kind == 'list') {
            out.add(Text('${item['label'] ?? ''}：', style: const TextStyle(fontSize: 12)));
            for (final v in (item['values'] is List ? item['values'] as List : const [])) {
              out.add(Text('· $v', style: const TextStyle(fontSize: 12)));
            }
          } else {
            out.add(Text('${item['label'] ?? ''}：${item['value'] ?? ''}', style: const TextStyle(fontSize: 12)));
          }
        }
      }
      return out;
    }
    out.add(Text('模型服务商：${(sum['providers'] as List?)?.length ?? 0} 个｜机器人平台：${(sum['platforms'] as List?)?.length ?? 0} 个｜白名单 ${sum['enableIdWhiteList'] == true ? '已开启（${sum['whiteListCount'] ?? 0} 项）' : '未开启'}', style: const TextStyle(fontSize: 12)));
    for (final p in (sum['providers'] as List?) ?? const []) {
      if (p is Map) out.add(Text('· ${p['id'] ?? ''}｜${p['type'] ?? ''}｜${p['model'] ?? ''}｜${p['api_base'] ?? ''}', style: const TextStyle(fontSize: 12)));
    }
    for (final p in (sum['platforms'] as List?) ?? const []) {
      if (p is Map) out.add(Text('· 平台 ${p['id'] ?? ''}｜${p['type'] ?? ''}｜${p['enable'] == true ? '启用' : '停用'}', style: const TextStyle(fontSize: 12)));
    }
    return out;
  }
}

class QqLoginQrPanel extends StatelessWidget {
  final String data;
  final bool accepted;
  const QqLoginQrPanel({super.key, required this.data, this.accepted = false});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.black12),
          ),
          child: QrImageView(
            data: data,
            version: QrVersions.auto,
            size: 200,
            backgroundColor: Colors.white,
            eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Colors.black),
            dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Colors.black),
            semanticsLabel: 'QQ 登录二维码',
          ),
        ),
        const SizedBox(height: 8),
        Text(
          accepted ? '已扫码，请在手机上确认' : '打开手机 QQ 扫一扫（二维码过期会自动刷新）',
          style: Theme.of(context).textTheme.bodySmall,
          textAlign: TextAlign.center,
        ),
      ]),
    );
  }
}

class _AccessFormCard extends StatefulWidget {
  final Map<String, dynamic> access;
  final bool busy;
  final Future<bool> Function(Map<String, dynamic>) onSave;
  const _AccessFormCard({super.key, required this.access, required this.busy, required this.onSave});

  @override
  State<_AccessFormCard> createState() => _AccessFormCardState();
}

class _AccessFormCardState extends State<_AccessFormCard> {
  final List<Map<String, String>> _meta = [];
  final Map<String, TextEditingController> _ctrls = {};
  String _error = '';

  @override
  void initState() {
    super.initState();
    final fields = widget.access['fields'];
    if (fields is List) {
      for (final f in fields.whereType<Map>()) {
        final key = '${f['key'] ?? ''}';
        if (key.isEmpty) continue;
        final value = f['value'] is List ? (f['value'] as List).join('\n') : '${f['value'] ?? ''}';
        _meta.add({
          'key': key,
          'label': '${f['label'] ?? key}',
          'hint': '${f['hint'] ?? ''}',
          'placeholder': '${f['placeholder'] ?? ''}',
        });
        _ctrls[key] = TextEditingController(text: value);
      }
    }
  }

  @override
  void dispose() {
    for (final ctrl in _ctrls.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final values = <String, dynamic>{};
    for (final m in _meta) {
      final parsed = parseQqList(_ctrls[m['key']!]!.text);
      if (parsed.error.isNotEmpty) {
        setState(() => _error = '${m['label']}：${parsed.error}');
        return;
      }
      values[m['key']!] = parsed.values;
    }
    setState(() => _error = '');
    await widget.onSave(values);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final desc = '${widget.access['description'] ?? ''}';
    final saveLabel = '${widget.access['saveLabel'] ?? '保存并生效'}';
    final saveHint = '${widget.access['saveHint'] ?? ''}';
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${widget.access['title'] ?? '谁可以和机器人聊天'}', style: Theme.of(context).textTheme.titleMedium),
          if (desc.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(desc, style: Theme.of(context).textTheme.bodySmall)),
          const SizedBox(height: 8),
          for (final m in _meta)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextField(
                controller: _ctrls[m['key']],
                maxLines: 2,
                minLines: 1,
                decoration: InputDecoration(
                  labelText: m['label'],
                  helperText: (m['hint'] ?? '').isEmpty ? null : m['hint'],
                  hintText: (m['placeholder'] ?? '').isEmpty ? null : m['placeholder'],
                ),
              ),
            ),
          if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(_error, style: TextStyle(color: cs.error))),
          Row(children: [
            FilledButton(onPressed: widget.busy ? null : _save, child: Text(saveLabel)),
            const SizedBox(width: 10),
            if (saveHint.isNotEmpty) Expanded(child: Text(saveHint, style: Theme.of(context).textTheme.bodySmall)),
          ]),
        ]),
      ),
    );
  }
}
