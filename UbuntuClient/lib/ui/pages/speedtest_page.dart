// 测速页：网速 / 网站连通性 / 游戏延迟 三组按需测速。
//
// 测量全部在路由器上执行（ctl comp-call speedtest … → 组件 cli.sh / engine.py），
// 本页只做：检查组件状态 → 列预设 / 自定义目标 → 发起任务 → 轮询任务 JSON → 展示结果。
// 不做历史/趋势：只保留本页会话内每类最近一次结果，重新打开页面即清空。
//
// 兜底：组件未装 / 已关闭 / 脚本包太旧 / ctl 超时 / 任务卡死（>90 秒）都会给出明确提示与去处。

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/app_state.dart';
import '../../core/ctl_client.dart';
import '../../core/models.dart';
import '../../core/speedtest.dart';
import '../../core/ssh_client.dart';
import '../glyphs.dart';
import '../widgets.dart';

const String _kCompId = 'speedtest';

TextStyle _cardTitle(BuildContext c) => AppTextStyle.footnote
    .of(c, emphasized: true)
    .copyWith(color: c.colorScheme.onSurface);
TextStyle _cap(BuildContext c) => AppTextStyle.caption1
    .of(c)
    .toTabular
    .copyWith(color: c.colorScheme.onSurfaceVariant);
TextStyle _val(BuildContext c) => AppTextStyle.footnote
    .of(c, emphasized: true)
    .toTabular
    .copyWith(color: c.colorScheme.onSurface);

String _firstLine(String msg, String fallback) {
  final t = msg.trim();
  if (t.isEmpty) return fallback;
  final first = t.split('\n').first.trim();
  return first.isEmpty ? fallback : first;
}

class SpeedtestPage extends StatefulWidget {
  final AppState state;
  final void Function(int index)? onNavigate;
  const SpeedtestPage({super.key, required this.state, this.onNavigate});

  @override
  State<SpeedtestPage> createState() => _SpeedtestPageState();
}

class _SpeedtestPageState extends State<SpeedtestPage> {
  final SpeedCustomStore _store = SpeedCustomStore.defaultLocation();
  final Map<String, SpeedJob> _last = {}; // kind → 本页会话内最近一次结果（终态 / 启动失败）

  String _comp = 'loading'; // loading / ready / disabled / missing / broken / unsupported / error
  String _compMsg = '';
  int _loadToken = 0;
  bool _disposed = false;

  List<SpeedPreset> _presets = const [];
  bool _presetsLoading = false;
  bool _presetsLoaded = false;
  String _presetsErr = '';
  List<Map<String, dynamic>> _customs = const [];

  // 正在进行的任务
  bool _running = false;
  int _token = 0;
  String _runKind = '';
  String _runName = '';
  String _jobId = '';
  SpeedJob? _live;

  @override
  void initState() {
    super.initState();
    _customs = _store.load();
    _load();
  }

  @override
  void dispose() {
    _disposed = true;
    _loadToken++;
    _token++;
    super.dispose();
  }

  // ---------------------------------------------------------------- 组件状态 / 预设

  Future<void> _load() async {
    final token = ++_loadToken;
    if (mounted) {
      setState(() {
        _comp = 'loading';
        _compMsg = '';
      });
    }
    CtlResult r;
    try {
      r = await widget.state.ctl.invoke(
        'comp-list',
        timeout: const Duration(seconds: 15),
      );
    } catch (e) {
      if (!mounted || _disposed || token != _loadToken) return;
      setState(() {
        _comp = 'error';
        _compMsg = e is SshException ? e.message : '$e';
      });
      return;
    }
    if (!mounted || _disposed || token != _loadToken) return;
    if (r.state == 'unknown') {
      setState(() {
        _comp = 'unsupported';
        _compMsg = '';
      });
      return;
    }
    if (!r.ok) {
      setState(() {
        _comp = 'error';
        _compMsg = _firstLine(r.msg, '读取组件状态失败（退出码 ${r.exit}）');
      });
      return;
    }
    ComponentInfo? info;
    for (final c in ComponentInfo.parseList(r.msg)) {
      if (c.id == _kCompId) {
        info = c;
        break;
      }
    }
    if (info == null || !info.installed || info.state == 'missing') {
      setState(() {
        _comp = 'missing';
        _compMsg = '';
      });
      return;
    }
    if (info.state == 'broken') {
      setState(() {
        _comp = 'broken';
        _compMsg = info!.desc;
      });
      return;
    }
    if (!info.enabled || info.state != 'running') {
      setState(() {
        _comp = 'disabled';
        _compMsg = '';
      });
      return;
    }
    setState(() {
      _comp = 'ready';
      _compMsg = '';
    });
    await _loadPresets(token);
  }

  Future<void> _loadPresets(int loadToken) async {
    if (_presetsLoading) return;
    _presetsLoading = true;
    if (mounted) setState(() => _presetsErr = '');
    try {
      final r = await widget.state.ctl.invoke(
        'comp-call speedtest targets',
        timeout: const Duration(seconds: 15),
      );
      if (!mounted || _disposed || loadToken != _loadToken) return;
      if (r.ok) {
        final list = parseSpeedTargets(r.msg);
        setState(() {
          _presets = list;
          _presetsLoaded = true;
          _presetsErr = list.isEmpty
              ? '预设列表是空的（targets.json 可能坏了，去组件页点「重装」）'
              : '';
        });
      } else if (r.state == 'unknown') {
        setState(() => _comp = 'unsupported');
      } else {
        final er = parseSpeedCliError(r.msg);
        setState(() {
          _presetsErr = er.code.isEmpty
              ? _firstLine(r.msg, '读取预设失败（退出码 ${r.exit}）')
              : speedErrText(er.code, fallback: er.text);
        });
      }
    } catch (e) {
      if (!mounted || _disposed || loadToken != _loadToken) return;
      setState(() => _presetsErr = e is SshException ? e.message : '$e');
    } finally {
      _presetsLoading = false;
    }
  }

  // ---------------------------------------------------------------- 任务

  SpeedJob _errorJob(
    String kind,
    String name,
    String jobId,
    String code,
    String text,
  ) => SpeedJob(
    job: jobId,
    kind: kind,
    name: name,
    status: 'error',
    phase: 'done',
    error: code,
    errorText: text,
    durationMs: 0,
    target: const {},
    metrics: const {},
    samples: const [],
    verdictLevel: 'fail',
    verdictText: text,
  );

  void _finishError(
    String kind,
    String name,
    String jobId,
    String code,
    String text,
  ) {
    if (!mounted || _disposed) return;
    setState(() {
      _last[kind] = _errorJob(kind, name, jobId, code, text);
      _running = false;
      _jobId = '';
      _live = null;
    });
  }

  void _finishJob(SpeedJob job) {
    if (!mounted || _disposed) return;
    final kind = job.kind.isEmpty ? _runKind : job.kind;
    setState(() {
      _live = job;
      _last[kind] = job;
      _running = false;
      _jobId = '';
    });
  }

  Future<void> _startRun(String kind, String spec, String name) async {
    if (_running) return;
    final token = ++_token;
    final nm = name.trim().isEmpty ? kind : name.trim();
    setState(() {
      _running = true;
      _runKind = kind;
      _runName = nm;
      _jobId = '';
      _live = null;
      _last.remove(kind);
    });
    CtlResult r;
    try {
      r = await widget.state.ctl.invoke(
        'comp-call speedtest run $kind $spec',
        timeout: const Duration(seconds: 25),
      );
    } catch (e) {
      if (!mounted || _disposed || token != _token) return;
      _finishError(
        kind,
        nm,
        '',
        e is SshException ? 'E_CTL' : 'E_CTL',
        e is SshException ? e.message : '$e',
      );
      return;
    }
    if (!mounted || _disposed || token != _token) return;
    if (!r.ok) {
      final er = parseSpeedCliError(r.msg);
      final text = er.code.isEmpty
          ? _firstLine(r.msg, '启动测速失败（退出码 ${r.exit}）')
          : speedErrText(er.code, fallback: er.text);
      _finishError(kind, nm, '', er.code.isEmpty ? 'E_CTL' : er.code, text);
      if (er.code == 'E_DISABLED' ||
          er.code == 'E_MISSING' ||
          er.code == 'E_PRESETS') {
        _load();
      }
      return;
    }
    final jobId = _parseJobId(r.msg);
    if (jobId.isEmpty) {
      _finishError(
        kind,
        nm,
        '',
        'E_INTERNAL',
        '没有拿到任务号：${_firstLine(r.msg, '（空输出）')}',
      );
      return;
    }
    setState(() => _jobId = jobId);
    await _pollLoop(token, jobId, kind, nm);
  }

  String _parseJobId(String msg) {
    for (final raw in msg.split('\n')) {
      final t = raw.trim();
      if (t.startsWith('JOB=')) return t.substring(4).trim();
    }
    return '';
  }

  Future<void> _pollLoop(
    int token,
    String jobId,
    String kind,
    String name,
  ) async {
    final sw = Stopwatch()..start();
    var transient = 0;
    while (mounted && !_disposed && token == _token) {
      await Future<void>.delayed(const Duration(milliseconds: 650));
      if (!mounted || _disposed || token != _token) return;
      CtlResult r;
      try {
        r = await widget.state.ctl.invoke(
          'comp-call speedtest poll $jobId',
          timeout: const Duration(seconds: 15),
        );
      } catch (e) {
        transient++;
        if (transient >= 3) {
          _finishError(
            kind,
            name,
            jobId,
            'E_CTL',
            e is SshException ? e.message : '$e',
          );
          return;
        }
        continue;
      }
      if (!mounted || _disposed || token != _token) return;
      if (!r.ok) {
        final er = parseSpeedCliError(r.msg);
        if (er.code == 'E_NO_JOB') {
          _finishError(
            kind,
            name,
            jobId,
            er.code,
            speedErrText(er.code, fallback: er.text),
          );
          return;
        }
        transient++;
        if (transient >= 3) {
          _finishError(
            kind,
            name,
            jobId,
            er.code.isEmpty ? 'E_CTL' : er.code,
            er.code.isEmpty
                ? _firstLine(r.msg, '读取任务失败（退出码 ${r.exit}）')
                : speedErrText(er.code, fallback: er.text),
          );
          return;
        }
        continue;
      }
      transient = 0;
      final job = SpeedJob.parse(r.msg);
      if (job == null) continue;
      if (!job.running) {
        _finishJob(job);
        return;
      }
      if (mounted && !_disposed && token == _token) setState(() => _live = job);
      if (sw.elapsed > const Duration(seconds: 90)) {
        // 客户端兜底超时：尽力取消一下，别让后台一直占着单实例锁
        try {
          await widget.state.ctl.invoke(
            'comp-call speedtest cancel $jobId',
            timeout: const Duration(seconds: 15),
          );
        } catch (_) {}
        if (!mounted || _disposed || token != _token) return;
        final seen = job;
        setState(() {
          _last[kind] = SpeedJob(
            job: seen.job,
            kind: kind,
            name: name,
            status: 'error',
            phase: 'done',
            error: 'E_TIMEOUT',
            errorText: '90 秒没有结果（已尝试取消）',
            durationMs: seen.durationMs,
            target: seen.target,
            metrics: seen.metrics,
            samples: seen.samples,
            verdictLevel: 'fail',
            verdictText: '超时：90 秒没有结果（已尝试取消）',
          );
          _running = false;
          _jobId = '';
          _live = null;
        });
        return;
      }
    }
  }

  Future<void> _cancel() async {
    final jobId = _jobId;
    if (!_running || jobId.isEmpty) return;
    try {
      final r = await widget.state.ctl.invoke(
        'comp-call speedtest cancel $jobId',
        timeout: const Duration(seconds: 15),
      );
      if (!r.ok && mounted) {
        final er = parseSpeedCliError(r.msg);
        showGrBanner(
          context,
          '取消失败：${er.code.isEmpty ? _firstLine(r.msg, '退出码 ${r.exit}') : speedErrText(er.code, fallback: er.text)}',
          error: true,
        );
      }
    } catch (e) {
      if (mounted) {
        showGrBanner(
          context,
          '取消失败：${e is SshException ? e.message : e}',
          error: true,
        );
      }
    }
    // 不在这里改状态：下一轮 poll 会读到 canceled（引擎 / 服务端兜底都会写）
  }

  // ---------------------------------------------------------------- 自定义目标

  String _customLabel(Map<String, dynamic> t) {
    final name = (t['name'] ?? '').toString().trim();
    if (name.isNotEmpty) return name;
    final p = t['params'];
    if (p is Map) {
      final kind = t['kind'];
      if (kind == 'game') {
        final port = p['port'];
        return '${p['host']}${port is num && port > 0 ? ':$port' : ''}';
      }
      final u = kind == 'speed' ? p['download_url'] : p['url'];
      if (u != null) {
        try {
          return Uri.parse('$u').host;
        } catch (_) {}
      }
    }
    return '自定义';
  }

  static String _shortLabel(String s) =>
      s.length <= 14 ? s : '${s.substring(0, 13)}…';

  Future<void> _openCustom(String kind) async {
    if (_running) return;
    final target = await _showCustomDialog(context, kind);
    if (target == null || !mounted || _disposed) return;
    setState(() => _customs = _store.add(target));
    await _startRun(kind, encodeSpeedSpec(target), _customLabel(target));
  }

  Future<Map<String, dynamic>?> _showCustomDialog(
    BuildContext context,
    String kind,
  ) async {
    final nameC = TextEditingController();
    final aC = TextEditingController();
    final bC = TextEditingController();
    final cC = TextEditingController();
    final protoC = TextEditingController(text: kind == 'game' ? 'auto' : '');
    String? err;
    final title = switch (kind) {
      'speed' => '自定义测速源',
      'web' => '自定义网站',
      _ => '自定义游戏服务器',
    };
    final ok = await showFloatingDialog<bool>(
      context: context,
      child: StatefulBuilder(
        builder: (ctx, setSt) {
          final cs = ctx.colorScheme;
          void submit() {
            final r = _buildCustomTarget(
              kind,
              name: nameC.text,
              a: aC.text,
              b: bC.text,
              c: cC.text,
              proto: protoC.text,
            );
            if (r.error != null) {
              setSt(() => err = r.error);
              return;
            }
            Navigator.of(ctx).pop(true);
          }

          return AlertDialog(
            title: title,
            hasFields: true,
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('取消'),
              ),
              TextButton(onPressed: submit, child: const Text('开始测速')),
            ],
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _dlgField(ctx, '名称（可选）', nameC, '比如：公司出口 / 家里宽带'),
                  const SizedBox(height: 10),
                  if (kind == 'speed') ...[
                    _dlgField(
                      ctx,
                      '下载地址（http/https，必填）',
                      aC,
                      'https://mirrors.tuna.tsinghua.edu.cn/speedtest/1000mb.bin',
                    ),
                    const SizedBox(height: 10),
                    _dlgField(
                      ctx,
                      '上传地址（可选，留空只测下载）',
                      bC,
                      'https://speed.cloudflare.com/__up',
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '下载地址越大越准（会按 10 秒窗口 + 75MB 预算自动停）；上传要服务器接受 POST。',
                      style: _cap(ctx),
                    ),
                  ] else if (kind == 'web') ...[
                    _dlgField(
                      ctx,
                      '网址（http/https，必填）',
                      aC,
                      'https://www.baidu.com/',
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '只请求首页面首部，不下载整页；依次测 DNS → TCP → TLS → HTTP 首字节。',
                      style: _cap(ctx),
                    ),
                  ] else ...[
                    _dlgField(ctx, '主机（域名或 IPv4，必填）', aC, 'pvp.wanmei.com'),
                    const SizedBox(height: 10),
                    _dlgField(ctx, '端口（可选，0 或不填=不指定）', cC, '443'),
                    const SizedBox(height: 10),
                    _dlgField(
                      ctx,
                      '探测方式（auto / icmp / tcp / a2s）',
                      protoC,
                      'auto',
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'auto 会依次试 ICMP → TCP → A2S，用最先通的那个；选 tcp / a2s 时端口要填。',
                      style: _cap(ctx),
                    ),
                  ],
                  if (err != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      err!,
                      style: AppTextStyle.caption1
                          .of(ctx, emphasized: true)
                          .copyWith(color: cs.destructive),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
    Map<String, dynamic>? result;
    if (ok == true) {
      result = _buildCustomTarget(
        kind,
        name: nameC.text,
        a: aC.text,
        b: bC.text,
        c: cC.text,
        proto: protoC.text,
      ).target;
    }
    nameC.dispose();
    aC.dispose();
    bC.dispose();
    cC.dispose();
    protoC.dispose();
    return result;
  }

  ({Map<String, dynamic>? target, String? error}) _buildCustomTarget(
    String kind, {
    required String name,
    required String a,
    String b = '',
    String c = '',
    String proto = '',
  }) {
    final nm = name.trim();
    bool validUrl(String v) {
      if (v.isEmpty || v.contains(' ')) return false;
      final u = Uri.tryParse(v);
      return u != null &&
          (u.scheme == 'http' || u.scheme == 'https') &&
          u.host.isNotEmpty;
    }

    String hostOf(String v) {
      try {
        return Uri.parse(v).host;
      } catch (_) {
        return '';
      }
    }

    if (kind == 'speed') {
      final dl = a.trim();
      if (!validUrl(dl)) {
        return (target: null, error: '下载地址要以 http:// 或 https:// 开头，且是合法网址');
      }
      final up = b.trim();
      if (up.isNotEmpty && !validUrl(up)) {
        return (target: null, error: '上传地址同样要 http:// 或 https:// 开头');
      }
      final params = <String, dynamic>{'download_url': dl};
      if (up.isNotEmpty) params['upload_url'] = up;
      return (
        target: {
          'kind': 'speed',
          'name': nm.isEmpty ? hostOf(dl) : nm,
          'params': params,
        },
        error: null,
      );
    }
    if (kind == 'web') {
      final url = a.trim();
      if (!validUrl(url)) {
        return (target: null, error: '网址要以 http:// 或 https:// 开头，且是合法网址');
      }
      return (
        target: {
          'kind': 'web',
          'name': nm.isEmpty ? hostOf(url) : nm,
          'params': {'url': url},
        },
        error: null,
      );
    }
    final host = a.trim();
    if (host.isEmpty || host.contains(RegExp(r'\s'))) {
      return (target: null, error: '主机填域名或 IPv4，不要带空格或 http://');
    }
    if (host.length > 253) return (target: null, error: '主机名太长了');
    final pt = c.trim();
    var port = 0;
    if (pt.isNotEmpty) {
      final n = int.tryParse(pt);
      if (n == null || n < 0 || n > 65535) {
        return (target: null, error: '端口要是 0~65535 的数字');
      }
      port = n;
    }
    final pr = proto.trim().isEmpty ? 'auto' : proto.trim().toLowerCase();
    if (!const ['auto', 'icmp', 'tcp', 'a2s'].contains(pr)) {
      return (target: null, error: '探测方式只能是 auto / icmp / tcp / a2s');
    }
    if ((pr == 'tcp' || pr == 'a2s') && port <= 0) {
      return (target: null, error: '方式选 tcp 或 a2s 时端口要填 1~65535');
    }
    return (
      target: {
        'kind': 'game',
        'name': nm.isEmpty ? host : nm,
        'params': {'host': host, 'port': port, 'proto': pr},
      },
      error: null,
    );
  }

  Widget _dlgField(
    BuildContext ctx,
    String label,
    TextEditingController c,
    String hint,
  ) {
    final cs = ctx.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTextStyle.footnote
              .of(ctx, emphasized: true)
              .copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 4),
        TextField(
          controller: c,
          decoration: InputDecoration(hintText: hint),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- UI

  SpeedJob? _jobFor(String kind) {
    if (_running && _runKind == kind) {
      return _live ??
          SpeedJob(
            job: '',
            kind: kind,
            name: _runName,
            status: 'running',
            phase: 'queued',
            error: '',
            errorText: '',
            durationMs: 0,
            target: const {},
            metrics: const {},
            samples: const [],
            verdictLevel: 'info',
            verdictText: '等待结果…',
          );
    }
    return _last[kind];
  }

  Widget _statusCard(BuildContext context) {
    final cs = context.colorScheme;
    final loading = _comp == 'loading';
    final String title;
    final String desc;
    final List<Widget> actions = [];
    switch (_comp) {
      case 'unsupported':
        title = '脚本包太旧，还没有组件调用（comp-call）';
        desc = '测速组件是脚本包 1.56.0 随包带的。到「系统」页更新脚本包后再回来。';
        actions.add(_tbtn(AppGlyphs.refresh, '重新检查', _load));
        if (widget.onNavigate != null) {
          actions.add(
            _tbtn(AppGlyphs.settings, '去系统页', () => widget.onNavigate!(4)),
          );
        }
      case 'missing':
        title = '测速组件没找到';
        desc = '到「组件」页 →「自定义」分组找「网络测速」：找不到就升级脚本包（1.56.0+）；找到了点「重装」。';
        if (widget.onNavigate != null) {
          actions.add(
            _tbtn(AppGlyphs.puzzle, '去组件页', () => widget.onNavigate!(3)),
          );
        }
        actions.add(_tbtn(AppGlyphs.refresh, '重新检查', _load));
      case 'broken':
        title = '测速组件异常';
        desc = _compMsg.trim().isEmpty
            ? '组件状态 broken：到「组件」页点「重装」。'
            : _compMsg.trim();
        if (widget.onNavigate != null) {
          actions.add(
            _tbtn(AppGlyphs.puzzle, '去组件页', () => widget.onNavigate!(3)),
          );
        }
        actions.add(_tbtn(AppGlyphs.refresh, '重新检查', _load));
      case 'disabled':
        title = '测速组件已关闭';
        desc = '到「组件」页 →「自定义」分组 →「网络测速」点「开启」；开启后这里点「重新检查」。';
        if (widget.onNavigate != null) {
          actions.add(
            _tbtn(AppGlyphs.puzzle, '去组件页', () => widget.onNavigate!(3)),
          );
        }
        actions.add(_tbtn(AppGlyphs.refresh, '重新检查', _load));
      case 'error':
        title = '读不到组件状态';
        desc = _compMsg.trim().isEmpty ? 'ctl 通道没有响应。' : _compMsg.trim();
        actions.add(_tbtn(AppGlyphs.refresh, '重试', _load));
      default:
        title = loading ? '正在检查测速组件…' : '测速';
        desc = '';
    }

    return GrCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: 8,
            children: [
              if (loading)
                ActivityIndicator(size: 16, color: cs.primary)
              else
                GlyphIcon(
                  AppGlyphs.speed,
                  size: 18,
                  color: cs.onSurfaceVariant,
                ),
              Expanded(child: Text(title, style: _cardTitle(context))),
            ],
          ),
          if (desc.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(desc, style: _cap(context)),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: actions),
          ],
        ],
      ),
    );
  }

  Widget _tbtn(Glyph glyph, String label, VoidCallback? onPressed) {
    return TonalButtonTheme(
      size: TonalButtonSize.compact,
      child: TonalButton(
        size: TonalButtonSize.compact,
        glyph: glyph,
        label: label,
        onPressed: onPressed,
      ),
    );
  }

  Widget _chip(Glyph glyph, String label, VoidCallback? onPressed) =>
      _tbtn(glyph, label, onPressed);

  Widget _sectionCard(
    BuildContext context, {
    required String kind,
    required String title,
    required Glyph glyph,
    required String hint,
  }) {
    final cs = context.colorScheme;
    final busy = _running;
    final presets = _presets.where((p) => p.kind == kind).toList();
    final customs = _customs.where((t) => t['kind'] == kind).toList();
    final job = _jobFor(kind);
    final runningThis = _running && _runKind == kind;

    final kindGlyph = switch (kind) {
      'speed' => AppGlyphs.cloudDownload,
      'web' => AppGlyphs.link,
      _ => AppGlyphs.bolt,
    };

    return GrCard(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: 8,
            children: [
              GlyphIcon(glyph, size: 18, color: cs.onSurfaceVariant),
              Expanded(child: Text(title, style: _cardTitle(context))),
              if (runningThis) ...[
                ActivityIndicator(size: 14, color: cs.primary),
                Text(
                  speedPhaseText(job?.phase ?? 'queued'),
                  style: _cap(context),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Text(hint, style: _cap(context)),
          const SizedBox(height: 10),
          if (_presetsErr.isNotEmpty && !_presetsLoaded)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                _presetsErr,
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: cs.destructive),
              ),
            ),
          if (!_presetsLoaded && _presetsLoading)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                spacing: 6,
                children: [
                  ActivityIndicator(size: 12, color: cs.primary),
                  Text('正在读取预设…', style: _cap(context)),
                ],
              ),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final p in presets)
                _chip(
                  kindGlyph,
                  p.name,
                  (busy || !_presetsLoaded)
                      ? null
                      : () => _startRun(kind, 'p:${p.id}', p.name),
                ),
              for (final t in customs)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 2,
                  children: [
                    _chip(
                      AppGlyphs.link,
                      _shortLabel(_customLabel(t)),
                      busy
                          ? null
                          : () => _startRun(
                              kind,
                              encodeSpeedSpec(t),
                              _customLabel(t),
                            ),
                    ),
                    GrMiniIconButton(
                      glyph: AppGlyphs.close,
                      tooltip: '删掉这条自定义目标',
                      onPressed: busy
                          ? null
                          : () => setState(() => _customs = _store.remove(t)),
                    ),
                  ],
                ),
              _chip(
                AppGlyphs.sync,
                '自定义…',
                busy ? null : () => _openCustom(kind),
              ),
            ],
          ),
          if (_presetsLoaded && presets.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('这一类没有预设目标，点「自定义…」自己填一个。', style: _cap(context)),
            ),
          if (job != null) ...[
            const SizedBox(height: 12),
            _JobView(
              key: ValueKey('${job.kind}-${job.job}-${job.status}'),
              job: job,
              canCancel: runningThis && _jobId.isNotEmpty,
              onCancel: runningThis ? _cancel : null,
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return PageScroll(
      storageKey: 'speedtest',
      children: [
        const GrPageHeader(
          title: '网络测速',
          subtitle: '在路由器上测网速、网站连通性与游戏延迟',
        ),
        const SizedBox(height: 14),
        if (_comp != 'ready')
          _statusCard(context)
        else ...[
          _sectionCard(
            context,
            kind: 'speed',
            title: '网速（下载 / 上传）',
            glyph: AppGlyphs.speed,
            hint: '在路由器上跑下载 / 上传测速，约 10~30 秒，消耗几十 MB 流量。',
          ),
          const SizedBox(height: 12),
          _sectionCard(
            context,
            kind: 'web',
            title: '网站连通性',
            glyph: AppGlyphs.link,
            hint: '依次测 DNS → TCP → TLS → HTTP 首字节；ChatGPT 等被限制时只看连通性与状态码。',
          ),
          const SizedBox(height: 12),
          _sectionCard(
            context,
            kind: 'game',
            title: '游戏延迟',
            glyph: AppGlyphs.bolt,
            hint: 'ICMP / TCP 建连 / A2S 三种方式，按预设或自定义目标测平均延迟、抖动、丢包。',
          ),
          const SizedBox(height: 10),
          Text(
            '测量全部在路由器上执行（走路由器出口），结果不做历史记录，关掉页面或重开客户端就清空。自定义目标存在本机 speedtest_custom.json（与 config.json 同目录）。',
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: cs.onSurfaceVariant, height: 1.45),
          ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------- 结果视图

GrTone _levelTone(String level) => switch (level) {
  'ok' => GrTone.ok,
  'warn' => GrTone.warn,
  'fail' => GrTone.fail,
  _ => GrTone.info,
};

String _mb(num v) => v >= 1024 * 1024
    ? '${(v / (1024 * 1024)).toStringAsFixed(1)} MB'
    : '${(v / 1024).toStringAsFixed(0)} KB';

String _fmtMs(dynamic v) {
  if (v is! num) return '—';
  if (v >= 1000) return '${(v / 1000).toStringAsFixed(2)} s';
  return '${v.toStringAsFixed(v >= 100 ? 0 : 1)} ms';
}

class _JobView extends StatelessWidget {
  final SpeedJob job;
  final bool canCancel;
  final Future<void> Function()? onCancel;
  const _JobView({
    super.key,
    required this.job,
    this.canCancel = false,
    this.onCancel,
  });

  List<(String, String)> _metrics() {
    final m = job.metrics;
    String tx(dynamic v, String unit) {
      if (v is num) return '${v.toStringAsFixed(1)} $unit';
      if (v == null) return '—';
      return '$v $unit';
    }

    String num1(dynamic v, String unit) {
      if (v is num) return '${v.toStringAsFixed(1)} $unit';
      return '—';
    }

    final out = <(String, String)>[];
    switch (job.kind) {
      case 'speed':
        out.add(('下载', tx(m['download_mbps'], 'Mbps')));
        if (m['download_bytes'] is num) {
          out.add(('下载量', _mb(m['download_bytes'] as num)));
        }
        final up = m['upload_mbps'];
        if (up is num) {
          out.add(('上传', tx(up, 'Mbps')));
          if (m['upload_bytes'] is num) {
            out.add(('上传量', _mb(m['upload_bytes'] as num)));
          }
        } else if (m['upload_error'] != null) {
          out.add((
            '上传',
            speedErrText(
              '${m['upload_error']}',
              fallback: '${m['upload_error_text'] ?? ''}',
            ),
          ));
        } else {
          out.add(('上传', '未测（该源只测下载）'));
        }
        break;
      case 'web':
        if (m['http_status'] != null) {
          out.add(('HTTP 状态', '${m['http_status']}'));
        }
        if (m['ttfb_ms'] != null) out.add(('首字节', _fmtMs(m['ttfb_ms'])));
        if (m['tls_ms'] is num && (m['tls_ms'] as num) > 0) {
          out.add(('TLS 握手', _fmtMs(m['tls_ms'])));
        }
        if (m['tcp_ms'] != null) out.add(('TCP 建连', _fmtMs(m['tcp_ms'])));
        if (m['dns_ms'] != null) out.add(('DNS 解析', _fmtMs(m['dns_ms'])));
        if (m['total_ms'] != null) out.add(('总耗时', _fmtMs(m['total_ms'])));
        if (m['ip'] != null) out.add(('解析到 IP', '${m['ip']}'));
        break;
      case 'game':
        final method = '${m['method'] ?? ''}';
        if (method.isNotEmpty) out.add(('方式', method.toUpperCase()));
        if (m['rtt_avg_ms'] != null) out.add(('平均延迟', _fmtMs(m['rtt_avg_ms'])));
        if (m['jitter_ms'] != null) out.add(('抖动', _fmtMs(m['jitter_ms'])));
        if (m['loss_pct'] != null) out.add(('丢包', num1(m['loss_pct'], '%')));
        if (m['rtt_min_ms'] != null && m['rtt_max_ms'] != null) {
          out.add((
            '最小 / 最大',
            '${_fmtMs(m['rtt_min_ms'])} / ${_fmtMs(m['rtt_max_ms'])}',
          ));
        }
        if (m['sent'] != null && m['recv'] != null) {
          out.add(('收发', '${m['recv']} / ${m['sent']}'));
        }
        if (m['ip'] != null) out.add(('解析到 IP', '${m['ip']}'));
        break;
    }
    if (out.isEmpty && (m['ip'] != null)) out.add(('解析到 IP', '${m['ip']}'));
    if (job.durationMs > 0) {
      out.add(('耗时', '${(job.durationMs / 1000).toStringAsFixed(1)} s'));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final j = job;
    final running = j.running;
    final failed = j.failed || j.canceled;

    GrTone tone;
    String stateLabel;
    if (running) {
      tone = GrTone.info;
      stateLabel = '测速中';
    } else if (j.done) {
      tone = _levelTone(j.verdictLevel);
      stateLabel = j.verdictLevel == 'warn' ? '完成（有提示）' : '完成';
    } else if (j.canceled) {
      tone = GrTone.warn;
      stateLabel = '已取消';
    } else {
      tone = GrTone.fail;
      stateLabel = '失败';
    }

    final metrics = failed && j.metrics.isEmpty
        ? const <(String, String)>[]
        : _metrics();
    final errText = failed ? j.humanError : '';
    final tk = GrTokens.of(context);

    return GrInset(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: 8,
            children: [
              if (running) ActivityIndicator(size: 14, color: cs.primary),
              Expanded(
                child: Tooltip(
                  message: j.name,
                  child: Text(
                    j.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _cardTitle(context),
                  ),
                ),
              ),
              StatusPill(stateLabel, tone: tone),
              if (canCancel)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: TextButton(
                    onPressed: onCancel == null ? null : () => onCancel!(),
                    style: ButtonStyle.from(
                      foregroundColor: cs.onSurfaceVariant,
                    ),
                    child: const Text('取消'),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (running)
            Text(
              j.verdictText.isNotEmpty && j.verdictText != '等待结果…'
                  ? '${speedPhaseText(j.phase)}  ${j.verdictText}'
                  : speedPhaseText(j.phase),
              style: _cap(context),
            )
          else
            Text(
              errText.isNotEmpty
                  ? errText
                  : (j.verdictText.isEmpty
                        ? (j.done ? '完成' : '—')
                        : j.verdictText),
              style: AppTextStyle.footnote
                  .of(context, emphasized: true)
                  .copyWith(color: grToneFg(context, tone), height: 1.45),
            ),
          if (metrics.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in metrics)
                  Container(
                    constraints: const BoxConstraints(minWidth: 104),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: ShapeDecoration(
                      color: tk.card,
                      shape: AppShape.all(8).copyWith(side: BorderSide(color: tk.border)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(m.$1, style: _cap(context)),
                        const SizedBox(height: 2),
                        Text(m.$2, style: _val(context)),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
