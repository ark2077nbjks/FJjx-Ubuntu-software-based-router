// Docker 页（批次 2）：只读 overview/logs + 生命周期 + 拉镜像 + 自定义容器 + 镜像删除。
//
// 数据/动作全部经脚本包契约：
//   只读 ctl：docker-overview / docker-logs（加入 CtlClient.readOnlyCommands，可安全重试）
//   写 ctl：docker-action / docker-remove / docker-create / docker-image-rm（写命令不自动重试）
//   拉镜像：SSH 直连 /opt/grayrouter/bin/grayrouter-docker.sh pull <image>（不经 ctl，600s 超时）
// 服务端默认不重启 dockerd、不 prune、不删数据卷；这里每次停止/重启/删除/删镜像都要确认。
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/app_state.dart';
import '../../core/docker.dart';
import '../glyphs.dart';
import '../widgets.dart';

// ---------------------------------------------------------------------------
// 小工具
// ---------------------------------------------------------------------------

TextStyle _titleStyle(BuildContext c) =>
    AppTextStyle.footnote.of(c, emphasized: true).copyWith(color: c.colorScheme.onSurfaceVariant);

TextStyle _subStyle(BuildContext c) =>
    AppTextStyle.footnote.of(c, emphasized: true).copyWith(color: c.colorScheme.onSurface);

TextStyle _capStyle(BuildContext c) =>
    AppTextStyle.caption1.of(c).toTabular.copyWith(color: c.colorScheme.onSurfaceVariant);

String _replyText(DockerApiResult r) {
  final m = r.message.trim();
  return m.isNotEmpty ? m : r.code;
}

String _stateCn(DockerContainer c) {
  switch (c.state) {
    case 'running':
      return '运行中';
    case 'exited':
      return '已停止';
    case 'created':
      return '已创建';
    case 'paused':
      return '已暂停';
    case 'restarting':
      return '重启中';
    case 'removing':
      return '删除中';
    case 'dead':
      return '异常';
    default:
      return c.state.isEmpty ? '未知' : c.state;
  }
}

GrTone _stateTone(DockerContainer c) {
  if (c.isRunning) return GrTone.ok;
  if (c.state == 'exited' || c.state == 'created') return GrTone.neutral;
  if (c.state == 'dead') return GrTone.fail;
  return GrTone.warn;
}

String _restartCn(String policy) {
  switch (policy) {
    case 'unless-stopped':
      return '除非手动停止，否则自动拉起';
    case 'always':
      return '总是自动拉起';
    case 'on-failure':
      return '异常退出时拉起';
    case 'no':
    case '':
      return '不自动重启';
    default:
      return policy;
  }
}

String _diskCn(String type) {
  switch (type) {
    case 'Images':
      return '镜像';
    case 'Containers':
      return '容器可写层';
    case 'Local Volumes':
      return '数据卷';
    case 'Build Cache':
      return '构建缓存';
    default:
      return type.isEmpty ? '其他' : type;
  }
}

String _mountTypeCn(String type) {
  switch (type) {
    case 'bind':
      return '目录';
    case 'volume':
      return '数据卷';
    case 'tmpfs':
      return 'tmpfs';
    case 'npipe':
      return 'npipe';
    default:
      return type.isEmpty ? '挂载' : type;
  }
}

Widget _compactButton(Glyph glyph, String label, VoidCallback? onPressed) {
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

// ---------------------------------------------------------------------------
// 页面
// ---------------------------------------------------------------------------

class DockerPage extends StatefulWidget {
  final AppState state;
  const DockerPage({super.key, required this.state});

  @override
  State<DockerPage> createState() => _DockerPageState();
}

class _DockerPageState extends State<DockerPage> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // 进入页面先拉一次（只读）；页面不在时定时器随 State 销毁自动停止。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final s = widget.state;
      if (s.connected && !s.busy && !s.connecting) unawaited(s.refreshDocker());
    });
    // 窗口最小化/隐藏时跳过轮询（AppState.windowHidden 由 Shell 维护），恢复可见后下一拍继续。
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!mounted) return;
      final s = widget.state;
      if (!s.connected || s.windowHidden || s.busy || s.connecting || s.dockerLoading || s.dockerPullBusy || s.dockerUnsupported) {
        return;
      }
      unawaited(s.refreshDocker(quiet: true));
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  bool _locked(AppState s) => s.busy || s.connecting || s.dockerPullBusy || s.dockerLoading;

  Future<void> _refresh() async {
    final s = widget.state;
    if (_locked(s)) return;
    await s.refreshDocker();
  }

  Future<void> _createContainer() async {
    final s = widget.state;
    if (_locked(s)) return;
    final spec = await _showCreateDialog(context);
    if (spec == null || !mounted) return;
    final rep = await s.dockerCreate(spec);
    if (!mounted) return;
    if (rep.ok) {
      showGrBanner(context, '已创建容器 ${spec.name}');
    } else {
      showGrBanner(context, '创建 ${spec.name} 失败：${_replyText(rep)}', error: true);
    }
  }

  Future<void> _pullImage() async {
    final s = widget.state;
    if (_locked(s)) return;
    final image = await _showPullDialog(context);
    if (image == null || !mounted) return;
    final rep = await s.dockerPull(image);
    if (!mounted) return;
    if (rep.ok) {
      showGrBanner(context, '已拉取镜像：$image');
    } else {
      showGrBanner(context, '拉取镜像失败：${_replyText(rep)}', error: true);
    }
  }

  Future<void> _doAction(DockerContainer c, String action) async {
    final s = widget.state;
    if (_locked(s)) return;
    final label = action == 'start' ? '启动' : (action == 'stop' ? '停止' : '重启');
    if (action != 'start') {
      final ok = await confirmDialog(
        context,
        title: '$label容器 ${c.name}？',
        message: action == 'stop'
            ? '停止后容器内的服务会中断（例如 NapCat 机器人或 Dozzle 面板），可随时再启动。容器数据与挂载目录保留。'
            : '重启会让容器内的服务短暂中断，通常数秒后恢复。正在拉取镜像/传数据时请稍候。',
        confirmLabel: label,
        danger: action == 'stop',
      );
      if (ok != true || !mounted) return;
    }
    final rep = await s.dockerAction(c.name, action);
    if (!mounted) return;
    if (rep.ok) {
      showGrBanner(context, '$label ${c.name} 成功');
    } else {
      showGrBanner(context, '$label ${c.name} 失败：${_replyText(rep)}', error: true);
    }
  }

  Future<void> _removeContainer(DockerContainer c) async {
    final s = widget.state;
    if (_locked(s) || c.isRunning) return;
    final ok = await confirmDialog(
      context,
      title: '删除容器 ${c.name}？',
      message: '只删除这个已停止的容器；挂载目录与数据卷保留，镜像不删除。删除后不可撤销（可用同一配置重新创建）。',
      confirmLabel: '删除',
      danger: true,
    );
    if (ok != true || !mounted) return;
    final rep = await s.dockerRemove(c.name);
    if (!mounted) return;
    if (rep.ok) {
      showGrBanner(context, '已删除容器 ${c.name}');
    } else {
      showGrBanner(context, '删除容器失败：${_replyText(rep)}', error: true);
    }
  }

  Future<void> _removeImage(DockerImage img) async {
    final s = widget.state;
    if (_locked(s)) return;
    final ref = img.removeRef;
    final ok = await confirmDialog(
      context,
      title: '删除镜像 ${img.displayRef}？',
      message: '只删除这个镜像引用，不自动 prune，不删数据卷。仍被容器使用的镜像会被拒绝并给出提示。',
      confirmLabel: '删除',
      danger: true,
    );
    if (ok != true || !mounted) return;
    final rep = await s.dockerImageRemove(ref);
    if (!mounted) return;
    if (rep.ok) {
      showGrBanner(context, '已删除镜像 ${img.displayRef}');
    } else {
      showGrBanner(context, '删除镜像失败：${_replyText(rep)}', error: true);
    }
  }

  void _openDetail(DockerContainer c) {
    unawaited(showGrDetailSheet(
      context: context,
      title: '容器 · ${c.name}',
      builder: (_) => _ContainerDetailSheet(
        state: widget.state,
        container: c,
        onOpenLogs: () => _openLogs(c.name),
      ),
    ));
  }

  void _openLogs(String name) {
    unawaited(showGrDetailSheet(
      context: context,
      title: '日志 · $name',
      builder: (_) => _LogsSheet(state: widget.state, name: name),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final ov = s.dockerOverview;
    final locked = _locked(s);
    final children = <Widget>[
      const GrPageHeader(
        title: 'Docker 管理',
        subtitle: '容器、镜像与启停管理（只读展示与确认操作）',
      ),
      const SizedBox(height: 14),
    ];

    if (s.dockerError.isNotEmpty) {
      children.add(InfoBanner('刷新 Docker 失败：${s.dockerError}', tone: GrTone.fail, glyph: AppGlyphs.error));
      children.add(const SizedBox(height: 12));
    }
    if (s.dockerPullBusy) {
      children.add(_pullProgressBanner(context, s));
      children.add(const SizedBox(height: 12));
    }
    if (s.dockerUnsupported) {
      children.add(const InfoBanner(
        '当前软路由脚本包还没有 Docker 管理（docker-overview）。请先到「系统」页做「脚本更新」升级脚本包（1.58.0+），再回来；升级后也可点下面的「重新检查」。',
        tone: GrTone.warn,
        glyph: AppGlyphs.warning,
      ));
      children.add(const SizedBox(height: 12));
      children.add(GrCard(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Row(
          spacing: 12,
          children: [
            GrIconBox(AppGlyphs.resources, context.colorScheme.primary, size: 40),
            const Expanded(
              child: Text(
                'Docker 管理需要脚本包 1.58.0+：只读列表、日志、启停重启、拉镜像、新建/删除容器与删镜像。升级只替换脚本包，不会重启 dockerd 或重建现有容器。',
                style: TextStyle(fontSize: 12.8, height: 1.5),
              ),
            ),
            _tbtn(AppGlyphs.refresh, '重新检查', _locked(s) ? null : () => s.recheckDockerCaps()),
          ],
        ),
      ));
      return PageScroll(storageKey: 'scroll-docker', children: children);
    }

    if (ov == null) {
      if (!s.dockerLoaded || s.dockerLoading) {
        children.add(const EmptyHint(
          glyph: AppGlyphs.resources,
          title: '正在读取 Docker…',
          desc: '从软路由只读获取容器、镜像与磁盘统计（docker-overview）。',
        ));
      } else {
        children.add(EmptyHint(
          glyph: AppGlyphs.warning,
          title: 'Docker 数据还没加载成功',
          desc: s.dockerError.isEmpty ? '点下面重试，或点右上角刷新。' : s.dockerError,
          action: _compactButton(AppGlyphs.refresh, '重试', _locked(s) ? null : _refresh),
        ));
      }
      return PageScroll(storageKey: 'scroll-docker', children: children);
    }

    if (ov.truncated) {
      children.add(const InfoBanner(
        '容器 / 镜像数量较多，列表只展示前 80 个容器与 100 个镜像（含磁盘汇总截断）。其余仍保留在路由器上，可到容器终端用 docker 管理。',
        tone: GrTone.warn,
        glyph: AppGlyphs.warning,
      ));
      children.add(const SizedBox(height: 12));
    }

    children.add(_diskCard(context, ov));
    children.add(const SizedBox(height: 12));
    children.add(_containersCard(context, s, ov, locked));
    children.add(const SizedBox(height: 12));
    children.add(_imagesCard(context, s, ov, locked));
    children.add(const SizedBox(height: 12));
    children.add(Text(
      '管理约定：不重启 Docker 服务、不自动 prune、不删除数据卷；容器启停/重启与删除、删镜像都要确认。列表每 15 秒只读刷新，操作期间暂停。',
      style: _capStyle(context).copyWith(height: 1.5),
    ));

    return PageScroll(storageKey: 'scroll-docker', children: children);
  }

  Widget _pullProgressBanner(BuildContext context, AppState s) {
    final cs = context.colorScheme;
    return GrCard(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Row(
        spacing: 12,
        children: [
          const SizedBox(
            width: 34,
            child: ClipRRect(
              borderRadius: BorderRadius.all(Radius.circular(999)),
              child: LinearProgressIndicator(minHeight: 4, backgroundColor: Color(0x00000000)),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('正在拉取镜像：${s.dockerPullImage}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _subStyle(context)),
                const SizedBox(height: 2),
                Text('SSH 直连 docker pull（不用 ctl 队列，最长等待 10 分钟）；期间其他按钮暂停，其他页面仍可使用。', style: _capStyle(context)),
              ],
            ),
          ),
          GlyphIcon(AppGlyphs.cloudDownload, size: 18, color: cs.primary),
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

  Widget _diskCard(BuildContext context, DockerOverview ov) {
    final cs = context.colorScheme;
    final tiles = <Widget>[];
    for (final d in ov.disk) {
      tiles.add(SizedBox(
        width: 206,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: ShapeDecoration(
            color: GrTokens.of(context).inset,
            shape: AppShape.all(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_diskCn(d.type), maxLines: 1, overflow: TextOverflow.ellipsis, style: _titleStyle(context)),
              const SizedBox(height: 4),
              Text(
                d.size.isEmpty ? '—' : d.size,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.footnote.of(context, emphasized: true).toTabular.copyWith(color: cs.onSurface),
              ),
              const SizedBox(height: 2),
              Text('条目 ${d.totalCount.isEmpty ? '—' : d.totalCount} · 活跃 ${d.active.isEmpty ? '—' : d.active}', maxLines: 1, style: _capStyle(context)),
              Text('可回收 ${d.reclaimable.isEmpty ? '—' : d.reclaimable}', maxLines: 1, style: _capStyle(context)),
            ],
          ),
        ),
      ));
    }
    return GrCard(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: 8,
            children: [
              GrIconBox(AppGlyphs.dataUsage, cs.primary, size: 40),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Docker 存储占用', maxLines: 1, style: _titleStyle(context)),
                    const SizedBox(height: 2),
                    Text('来自 docker system df；仅统计展示，不自动清理（不 prune）。', maxLines: 2, overflow: TextOverflow.ellipsis, style: _capStyle(context)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (tiles.isEmpty)
            Text('暂无磁盘统计', style: _capStyle(context))
          else
            Wrap(spacing: 10, runSpacing: 10, children: tiles),
        ],
      ),
    );
  }

  Widget _containersCard(BuildContext context, AppState s, DockerOverview ov, bool locked) {
    final cs = context.colorScheme;
    final list = ov.containers;
    return GrCard(
            padding: const EdgeInsets.fromLTRB(20, 16, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: 8,
            children: [
              GrIconBox(AppGlyphs.resources, cs.primary, size: 40),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('容器', maxLines: 1, style: _titleStyle(context)),
                    const SizedBox(height: 2),
                    Text('列出路由器上的全部容器；生命周期操作与删除走 ctl 白名单，写入不自动重试。', maxLines: 2, overflow: TextOverflow.ellipsis, style: _capStyle(context)),
                  ],
                ),
              ),
              StatusPill('${list.length} 个', tone: GrTone.neutral),
              _tbtn(AppGlyphs.add, '新建容器', locked ? null : _createContainer),
            ],
          ),
          const SizedBox(height: 8),
          if (list.isEmpty)
            EmptyHint(
              glyph: AppGlyphs.resources,
              title: '还没有容器',
              desc: '先在「镜像」里拉取镜像，再点「新建容器」。已有容器若未被 Docker 列出，可点右上角刷新。',
              action: _compactButton(AppGlyphs.add, '新建容器', locked ? null : _createContainer),
            )
          else
            for (var i = 0; i < list.length; i++) ...[
              if (i > 0) Container(height: 1, color: GrTokens.of(context).divider),
              _containerTile(context, list[i], locked),
            ],
        ],
      ),
    );
  }

  Widget _containerTile(BuildContext context, DockerContainer c, bool locked) {
    final cs = context.colorScheme;
    final running = c.isRunning;
    final buttons = <Widget>[
      _tbtn(AppGlyphs.info, '详情', locked ? null : () => _openDetail(c)),
      _tbtn(AppGlyphs.logs, '日志', locked ? null : () => _openLogs(c.name)),
      if (!running) _tbtn(AppGlyphs.toggleOn, '启动', locked ? null : () => _doAction(c, 'start')),
      if (running) _tbtn(AppGlyphs.block, '停止', locked ? null : () => _doAction(c, 'stop')),
      if (running) _tbtn(AppGlyphs.refresh, '重启', locked ? null : () => _doAction(c, 'restart')),
      Tooltip(
        message: running ? '先停止容器再删除' : '删除已停止的容器（保留挂载与镜像）',
        child: TextButton.icon(
          onPressed: locked || running ? null : () => _removeContainer(c),
          style: ButtonStyle.from(foregroundColor: cs.destructive),
          icon: GlyphIcon(AppGlyphs.delete, size: 16),
          label: const Text('删除'),
        ),
      ),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Tooltip(
                            message: c.name,
                            child: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _subStyle(context)),
                          ),
                        ),
                        if (c.managed) ...[
                          const SizedBox(width: 6),
                          const StatusPill('受管', tone: GrTone.info),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(c.image.isEmpty ? '镜像未知' : c.image, maxLines: 1, overflow: TextOverflow.ellipsis, style: _capStyle(context)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusPill(_stateCn(c), tone: _stateTone(c)),
            ],
          ),
          const SizedBox(height: 6),
          Text(c.status.isEmpty ? _stateCn(c) : c.status, maxLines: 2, overflow: TextOverflow.ellipsis, style: _capStyle(context)),
          const SizedBox(height: 3),
          Text(
            '网络 ${c.networkMode.isEmpty ? '—' : c.networkMode} · 重启策略 ${_restartCn(c.restartPolicy)} · 挂载 ${c.mounts.length} 项',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: _capStyle(context),
          ),
          if (c.ports.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text('端口 ${c.ports.join('，')}', maxLines: 2, overflow: TextOverflow.ellipsis, style: _capStyle(context)),
          ] else ...[
            const SizedBox(height: 2),
            Text('端口 未映射', maxLines: 1, style: _capStyle(context)),
          ],
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: buttons),
        ],
      ),
    );
  }

  Widget _imagesCard(BuildContext context, AppState s, DockerOverview ov, bool locked) {
    final cs = context.colorScheme;
    final list = ov.images;
    return GrCard(
            padding: const EdgeInsets.fromLTRB(20, 16, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: 8,
            children: [
              GrIconBox(AppGlyphs.layers, cs.primary, size: 40),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('镜像', maxLines: 1, style: _titleStyle(context)),
                    const SizedBox(height: 2),
                    Text('拉取走 SSH 直连（不经 ctl，不自动重试）；删除只删指定引用，不强制 prune。', maxLines: 2, overflow: TextOverflow.ellipsis, style: _capStyle(context)),
                  ],
                ),
              ),
              StatusPill('${list.length} 个', tone: GrTone.neutral),
              _tbtn(AppGlyphs.cloudDownload, s.dockerPullBusy ? '拉取中…' : '拉取镜像', locked ? null : _pullImage),
            ],
          ),
          const SizedBox(height: 8),
          if (list.isEmpty)
            EmptyHint(
              glyph: AppGlyphs.layers,
              title: '还没有镜像',
              desc: '点「拉取镜像」按名称拉取（例如 busybox:latest、nginx:alpine）；拉取完成后再新建容器。',
              action: _compactButton(AppGlyphs.cloudDownload, '拉取镜像', locked ? null : _pullImage),
            )
          else
            for (var i = 0; i < list.length; i++) ...[
              if (i > 0) Container(height: 1, color: GrTokens.of(context).divider),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Tooltip(
                            message: list[i].displayRef,
                            child: Text(list[i].displayRef, maxLines: 1, overflow: TextOverflow.ellipsis, style: _subStyle(context)),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '大小 ${list[i].size.isEmpty ? '—' : list[i].size} · ID ${list[i].id.isEmpty ? '—' : list[i].id}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _capStyle(context),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Tooltip(
                      message: '删除指定镜像（被使用的镜像会被拒绝）',
                      child: TextButton.icon(
                        onPressed: locked ? null : () => _removeImage(list[i]),
                        style: ButtonStyle.from(foregroundColor: cs.destructive),
                        icon: GlyphIcon(AppGlyphs.delete, size: 16),
                        label: const Text('删除'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 弹窗：新建容器 / 拉镜像
// ---------------------------------------------------------------------------

Widget _dlgField(
  BuildContext ctx,
  String label,
  TextEditingController c,
  String hint, {
  bool multiline = false,
}) {
  final cs = ctx.colorScheme;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: AppTextStyle.footnote.of(ctx, emphasized: true).copyWith(color: cs.onSurfaceVariant)),
      const SizedBox(height: 4),
      TextField(
        controller: c,
        maxLines: multiline ? 2 : 1,
        decoration: InputDecoration(hintText: hint),
      ),
    ],
  );
}

Future<DockerCreateSpec?> _showCreateDialog(BuildContext context) {
  return showFloatingDialog<DockerCreateSpec>(
    context: context,
    child: const _CreateDockerDialog(),
  );
}

class _CreateDockerDialog extends StatefulWidget {
  const _CreateDockerDialog();

  @override
  State<_CreateDockerDialog> createState() => _CreateDockerDialogState();
}

class _CreateDockerDialogState extends State<_CreateDockerDialog> {
  final _nameC = TextEditingController();
  final _imageC = TextEditingController();
  final _portsC = TextEditingController();
  final _envC = TextEditingController();
  final _volC = TextEditingController();
  String _restart = 'unless-stopped';
  String _network = 'bridge';
  bool _start = true;
  String? _err;

  @override
  void dispose() {
    _nameC.dispose();
    _imageC.dispose();
    _portsC.dispose();
    _envC.dispose();
    _volC.dispose();
    super.dispose();
  }

  void _submit() {
    String? e = validateDockerName(_nameC.text);
    e ??= validateDockerImage(_imageC.text);
    final ports = splitDockerLines(_portsC.text);
    final env = splitDockerLines(_envC.text);
    final volumes = splitDockerLines(_volC.text);
    if (e == null) {
      if (ports.length > 20) {
        e = '端口映射最多 20 条';
      } else {
        final seen = <String>{};
        for (var i = 0; i < ports.length; i++) {
          final pe = validateDockerPort(ports[i]);
          if (pe != null) {
            e = '端口第 ${i + 1} 条：$pe';
            break;
          }
          if (!seen.add(ports[i])) {
            e = '端口映射重复：${ports[i]}';
            break;
          }
        }
      }
    }
    if (e == null && _network == 'host' && ports.isNotEmpty) {
      e = 'host 网络模式不使用端口映射，请清空端口（或改回 bridge）';
    }
    if (e == null) {
      if (env.length > 30) {
        e = '环境变量最多 30 条';
      } else {
        for (var i = 0; i < env.length; i++) {
          final ee = validateDockerEnv(env[i]);
          if (ee != null) {
            e = '环境变量第 ${i + 1} 条：$ee';
            break;
          }
        }
      }
    }
    if (e == null) {
      if (volumes.length > 20) {
        e = '目录挂载最多 20 条';
      } else {
        for (var i = 0; i < volumes.length; i++) {
          final ve = validateDockerVolume(volumes[i]);
          if (ve != null) {
            e = '目录挂载第 ${i + 1} 条：$ve';
            break;
          }
        }
      }
    }
    if (e == null) {
      final candidate = DockerCreateSpec(
        name: _nameC.text.trim(),
        image: _imageC.text.trim(),
        restart: _restart,
        network: _network,
        ports: ports,
        env: env,
        volumes: volumes,
        start: _start,
      );
      if (candidate.payloadBytes > 4096) {
        e = '新建配置超过 4096 字节（${candidate.payloadBytes} 字节），请精简环境变量或挂载路径';
      } else {
        Navigator.of(context).pop(candidate);
        return;
      }
    }
    setState(() => _err = e);
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return AlertDialog(
      title: '新建容器',
      hasFields: true,
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        TextButton(onPressed: _submit, child: const Text('创建')),
      ],
      child: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _dlgField(context, '容器名', _nameC, 'gr-test'),
              const SizedBox(height: 10),
              _dlgField(context, '镜像（需先拉取，创建时不会自动拉取）', _imageC, 'busybox:latest'),
              const SizedBox(height: 10),
              Text('重启策略', style: AppTextStyle.footnote.of(context, emphasized: true).copyWith(color: cs.onSurfaceVariant)),
              const SizedBox(height: 4),
              SegmentedControl<String>(
                segments: const [('no', '不重启'), ('unless-stopped', '停止后拉起'), ('always', '总是重启')],
                value: _restart,
                onChanged: (v) => setState(() => _restart = v),
              ),
              const SizedBox(height: 10),
              Text('网络模式', style: AppTextStyle.footnote.of(context, emphasized: true).copyWith(color: cs.onSurfaceVariant)),
              const SizedBox(height: 4),
              SegmentedControl<String>(
                segments: const [('bridge', 'bridge'), ('host', 'host（无端口映射）')],
                value: _network,
                onChanged: (v) => setState(() => _network = v),
              ),
              const SizedBox(height: 10),
              _dlgField(context, '端口映射（每行一条，最多 20 条）', _portsC, '18080:80/tcp', multiline: true),
              const SizedBox(height: 10),
              _dlgField(context, '环境变量（每行 KEY=VALUE，最多 30 条）', _envC, 'TZ=Asia/Shanghai', multiline: true),
              const SizedBox(height: 10),
              _dlgField(context, '目录挂载（每行 主机目录:容器目录[:ro]，最多 20 条）', _volC, '/home/zy-star/stacks/gr-test/data:/data', multiline: true),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '创建后立即启动（失败会保留已创建的容器）',
                      style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant),
                    ),
                  ),
                  GrSwitch(
                    value: _start,
                    onChanged: (v) => setState(() => _start = v),
                    semanticLabel: '创建后立即启动',
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '支持重启策略 no / unless-stopped / always，网络 bridge / host；不支持的字段（如 command）后续再扩。主机目录不存在时由 Docker 以 root 创建。',
                style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant, height: 1.45),
              ),
              if (_err != null) ...[
                const SizedBox(height: 8),
                Text(
                  _err!,
                  style: AppTextStyle.caption1.of(context, emphasized: true).copyWith(color: cs.destructive),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Future<String?> _showPullDialog(BuildContext context) {
  return showFloatingDialog<String>(
    context: context,
    child: const _PullDockerDialog(),
  );
}

class _PullDockerDialog extends StatefulWidget {
  const _PullDockerDialog();

  @override
  State<_PullDockerDialog> createState() => _PullDockerDialogState();
}

class _PullDockerDialogState extends State<_PullDockerDialog> {
  final _imageC = TextEditingController();
  String? _err;

  @override
  void dispose() {
    _imageC.dispose();
    super.dispose();
  }

  void _submit() {
    final e = validateDockerImage(_imageC.text);
    if (e != null) {
      setState(() => _err = e);
      return;
    }
    Navigator.of(context).pop(_imageC.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return AlertDialog(
      title: '拉取镜像',
      hasFields: true,
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        TextButton(onPressed: _submit, child: const Text('拉取')),
      ],
      child: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _dlgField(context, '镜像名（repo:tag）', _imageC, 'busybox:latest'),
              const SizedBox(height: 8),
              Text(
                '走 SSH 直连路由器 docker pull，不经 ctl 队列；可能需要数分钟，最长等待 10 分钟。拉了镜像不会自动创建容器。',
                style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant, height: 1.45),
              ),
              if (_err != null) ...[
                const SizedBox(height: 8),
                Text(
                  _err!,
                  style: AppTextStyle.caption1.of(context, emphasized: true).copyWith(color: cs.destructive),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 容器详情 / 日志侧栏
// ---------------------------------------------------------------------------

DockerContainer _latestContainer(AppState s, DockerContainer c) {
  final list = s.dockerOverview?.containers ?? const <DockerContainer>[];
  for (final item in list) {
    if (item.name == c.name) return item;
  }
  return c;
}

class _ContainerDetailSheet extends StatelessWidget {
  final AppState state;
  final DockerContainer container;
  final VoidCallback onOpenLogs;

  const _ContainerDetailSheet({
    required this.state,
    required this.container,
    required this.onOpenLogs,
  });

  Widget _kv(BuildContext context, String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 86,
            child: Text(k, style: _capStyle(context)),
          ),
          Expanded(
            child: SelectableText(
              v.isEmpty ? '—' : v,
              style: AppTextStyle.footnote.of(context).copyWith(color: context.colorScheme.onSurface, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = _latestContainer(state, container);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            StatusPill(_stateCn(c), tone: _stateTone(c)),
            const SizedBox(width: 8),
            if (c.managed) const StatusPill('受管', tone: GrTone.info),
            const Spacer(),
            _detailButton(AppGlyphs.logs, '查看日志', onOpenLogs),
          ],
        ),
        const SizedBox(height: 10),
        GrCard(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _kv(context, '容器名', c.name),
              _kv(context, '镜像', c.image),
              _kv(context, '状态', '${_stateCn(c)} · ${c.status.isEmpty ? '—' : c.status}'),
              _kv(context, '重启策略', _restartCn(c.restartPolicy)),
              _kv(context, '网络模式', c.networkMode),
              _kv(context, '端口映射', c.ports.isEmpty ? '未映射' : c.ports.join('\n')),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text('目录与卷挂载（${c.mounts.length} 项）', style: _titleStyle(context)),
        const SizedBox(height: 6),
        if (c.mounts.isEmpty)
          Text('没有挂载目录或数据卷。', style: _capStyle(context))
        else
          for (final m in c.mounts)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: ShapeDecoration(color: GrTokens.of(context).inset, shape: AppShape.all(12)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${_mountTypeCn(m.type)} · ${m.rw ? '可读写' : '只读'}', style: _capStyle(context)),
                    const SizedBox(height: 3),
                    SelectableText(m.source, style: _monoStyle(context)),
                    const SizedBox(height: 2),
                    SelectableText('→ ${m.destination}', style: _monoStyle(context)),
                  ],
                ),
              ),
            ),
        const SizedBox(height: 8),
        Text(
          '删除容器只删除容器本身，挂载目录与数据卷不会自动删除；镜像也不会自动删除。',
          style: _capStyle(context).copyWith(height: 1.5),
        ),
      ],
    );
  }

  Widget _detailButton(Glyph glyph, String label, VoidCallback onTap) {
    return TonalButtonTheme(
      size: TonalButtonSize.compact,
      child: TonalButton(
        size: TonalButtonSize.compact,
        glyph: glyph,
        label: label,
        onPressed: onTap,
      ),
    );
  }

  TextStyle _monoStyle(BuildContext context) => TextStyle(
        fontFamily: 'JetBrainsMono',
        fontFamilyFallback: const ['Consolas', 'Cascadia Mono', 'Courier New'],
        fontSize: 12,
        height: 1.5,
        color: context.colorScheme.onSurface,
      );
}

class _LogsSheet extends StatefulWidget {
  final AppState state;
  final String name;
  const _LogsSheet({required this.state, required this.name});

  @override
  State<_LogsSheet> createState() => _LogsSheetState();
}

class _LogsSheetState extends State<_LogsSheet> {
  int _lines = 200;
  String _text = '';
  String _err = '';
  bool _loading = true;
  bool _truncated = false;
  bool _copied = false;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final seq = ++_seq;
    if (mounted) {
      setState(() {
        _loading = true;
        _err = '';
        _copied = false;
      });
    }
    final rep = await widget.state.dockerLogs(widget.name, lines: _lines);
    if (!mounted || seq != _seq) return;
    setState(() {
      _loading = false;
      if (rep.ok) {
        _text = (rep.data['text'] ?? '').toString();
        _truncated = rep.data['truncated'] == true;
        _err = '';
      } else {
        _err = _replyText(rep);
      }
    });
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _text));
    if (!mounted) return;
    setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedControl<String>(
          segments: const [('100', '100 行'), ('200', '200 行'), ('500', '500 行')],
          value: '$_lines',
          onChanged: (v) {
            final n = int.tryParse(v);
            if (n == null || n == _lines) return;
            setState(() => _lines = n);
            unawaited(_load());
          },
        ),
        const SizedBox(height: 10),
        Row(
          spacing: 6,
          children: [
            Expanded(
              child: Text(
                '只读：docker logs --tail $_lines --timestamps；已去掉 ANSI/NUL，超出 32KiB 只保留末尾。',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: _capStyle(context),
              ),
            ),
            TextButton.icon(
              onPressed: _loading ? null : _load,
              icon: GlyphIcon(AppGlyphs.refresh, size: 16),
              label: const Text('刷新'),
            ),
            TextButton.icon(
              onPressed: _loading || _text.isEmpty ? null : _copy,
              icon: GlyphIcon(_copied ? AppGlyphs.check : AppGlyphs.copy, size: 16, color: _copied ? GrTokens.of(context).ok : null),
              label: Text(_copied ? '已复制' : '复制'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_loading)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ClipRRect(
                  borderRadius: BorderRadius.all(Radius.circular(999)),
                  child: LinearProgressIndicator(minHeight: 3, backgroundColor: Color(0x00000000)),
                ),
                const SizedBox(height: 10),
                Text('正在读取日志…', style: _capStyle(context)),
              ],
            ),
          )
        else if (_err.isNotEmpty)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InfoBanner(_err, tone: GrTone.fail, glyph: AppGlyphs.error),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: _compactButton(AppGlyphs.refresh, '重试', _load),
              ),
            ],
          )
        else if (_text.trim().isEmpty)
          EmptyHint(
            glyph: AppGlyphs.logs,
            title: '暂无日志输出',
            desc: '容器可能还没输出日志，或日志已被 Docker 日志驱动清空。',
            action: _compactButton(AppGlyphs.refresh, '刷新', _load),
          )
        else ...[
          if (_truncated) ...[
            InfoBanner('日志较长，只显示末尾约 32KiB。需要更早的内容请到路由器终端用 docker logs 查看。', tone: GrTone.warn),
            const SizedBox(height: 8),
          ],
          MonoBox(_text, maxHeight: 470),
        ],
      ],
    );
  }
}
