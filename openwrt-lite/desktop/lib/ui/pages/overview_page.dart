// 概览：设备信息 + 6 张状态卡（基础/伪装/深澜/资源/体检/联网）。
import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../theme.dart';
import '../widgets.dart';

class OverviewPage extends StatelessWidget {
  final AppState state;
  final void Function(int index) onNavigate;

  const OverviewPage({super.key, required this.state, required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    if (!state.connected) {
      return PageScroll(
        children: [
          EmptyHint(
            icon: state.connecting ? Icons.sync_rounded : Icons.wifi_off_rounded,
            title: state.connecting ? '正在连接路由器…' : '尚未连接路由器',
            desc: state.connError ??
                '请确认电脑已连接到路由器网络，并在「设置」里填写路由器地址、私钥或密码，然后点击连接。',
            action: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton.icon(
                  onPressed: state.connecting ? null : () => state.connect(),
                  icon: const Icon(Icons.link_rounded, size: 18),
                  label: const Text('连接路由器'),
                ),
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  onPressed: () => onNavigate(7),
                  icon: const Icon(Icons.settings_outlined, size: 18),
                  label: const Text('连接设置'),
                ),
              ],
            ),
          ),
        ],
      );
    }
    final st = state.state;
    if (st == null) {
      return PageScroll(children: [_NotInstalled(state: state)]);
    }
    final caps = state.caps;
    final chk = state.check;
    return PageScroll(
      children: [
        _HeroCard(state: state, st: st, caps: caps),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, c) {
            final w = ((c.maxWidth - 28) / 3).clamp(230.0, 420.0).toDouble();
            return Wrap(
              spacing: 14,
              runSpacing: 14,
              children: [
                SizedBox(width: w, child: _baseCard(st)),
                SizedBox(width: w, child: _camoCard(st, () => onNavigate(2))),
                SizedBox(width: w, child: _srunCard(st, () => onNavigate(3))),
                SizedBox(width: w, child: _resCard(caps)),
                SizedBox(width: w, child: _checkCard(chk, () => onNavigate(4))),
                SizedBox(width: w, child: _netCard(st, () => onNavigate(3))),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        _QuickActions(state: state, onNavigate: onNavigate),
      ],
    );
  }

  Widget _baseCard(RouterState st) => _StatCard(
        icon: Icons.memory_rounded,
        color: GrColors.primary,
        title: '基础组件',
        value: 'v${st.ver}',
        sub: st.verifyOk ? '程序文件完整（sha256 校验通过）' : '程序文件校验：${st.verify.isEmpty ? '未知' : st.verify}',
      );

  Widget _camoCard(RouterState st, VoidCallback onTap) => _StatCard(
        icon: Icons.masks_rounded,
        color: st.camoRunning ? GrColors.ok : (st.camoInstalled ? GrColors.warn : GrColors.faint),
        title: '伪装组件',
        value: !st.camoInstalled ? '未安装' : (st.camoRunning ? '运行中' : '未开启'),
        sub: 'UA2F · TTL · IPID · NTP 劫持',
        onTap: onTap,
      );

  Widget _srunCard(RouterState st, VoidCallback onTap) {
    String value;
    if (!st.srunInstalled) {
      value = '未安装';
    } else if (!st.srunCfgOk) {
      value = '待填写账号';
    } else if (st.onlineYes) {
      value = '已在线';
    } else if (st.srunAutoOn) {
      value = st.watchRunning ? '自动认证中' : '自动认证（守护未运行）';
    } else {
      value = '未开启自动认证';
    }
    final color = !st.srunInstalled
        ? GrColors.faint
        : (!st.srunCfgOk ? GrColors.warn : (st.onlineYes ? GrColors.ok : GrColors.info));
    return _StatCard(
      icon: Icons.wifi_tethering_rounded,
      color: color,
      title: '深澜认证',
      value: value,
      sub: '接口 ${st.iface.isEmpty ? '-' : st.iface} · ${st.modeCn}',
      onTap: onTap,
    );
  }

  Widget _resCard(Capabilities? caps) => _StatCard(
        icon: Icons.sd_storage_rounded,
        color: GrColors.primary,
        title: '存储与内存',
        value: 'overlay 剩余 ${formatKb(caps?.overlayFreeKb)}',
        sub: '可用内存 ${formatKb(caps?.memAvailKb)}',
      );

  Widget _checkCard(CheckResult? chk, VoidCallback onTap) {
    final color = chk == null ? GrColors.faint : (chk.ok ? GrColors.ok : (chk.fail > 0 ? GrColors.fail : GrColors.warn));
    return _StatCard(
      icon: Icons.health_and_safety_rounded,
      color: color,
      title: '配置体检',
      value: chk == null ? '未检查' : (chk.ok ? '配置够用' : '${chk.fail} 项不足'),
      sub: chk == null ? '点击进入体检页刷新' : '${chk.pass} 通过 · ${chk.warn} 警告 · ${chk.fail} 不足 · ${chk.info} 提示',
      onTap: onTap,
    );
  }

  Widget _netCard(RouterState st, VoidCallback onTap) => _StatCard(
        icon: Icons.public_rounded,
        color: st.onlineYes ? GrColors.ok : GrColors.info,
        title: '联网探测',
        value: st.onlineYes ? '已在线（HTTP 204）' : (st.hasIpv4On ? '尚未认证' : '无 IPv4'),
        sub: '出口 ${st.iface.isEmpty ? '-' : st.iface} ${st.hasIpv4On ? '已获取 IPv4' : '未获取 IPv4'}',
        onTap: onTap,
      );
}

class _HeroCard extends StatelessWidget {
  final AppState state;
  final RouterState st;
  final Capabilities? caps;

  const _HeroCard({required this.state, required this.st, required this.caps});

  @override
  Widget build(BuildContext context) {
    final model = (caps?.model.isNotEmpty ?? false) ? caps!.model : 'OpenWrt 路由器';
    final osText = caps?.osText ?? 'OpenWrt（系统信息未知）';
    return GrCard(
      padding: const EdgeInsets.all(20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          GrIconBox(Icons.router_rounded, GrColors.primary, size: 54),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(model, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: GrColors.text)),
                const SizedBox(height: 4),
                Text('$osText · ${state.config.host}', style: const TextStyle(fontSize: 12.5, color: GrColors.subtext)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    StatusPill(st.modeCn, st.isRouter ? GrColors.ok : GrColors.warn, icon: Icons.swap_horiz_rounded),
                    StatusPill('架构 ${caps?.arch.isEmpty ?? true ? '-' : caps!.arch}', GrColors.info, icon: Icons.memory_rounded),
                    StatusPill(
                      st.verifyOk ? '程序校验 ok' : '程序校验 ${st.verify.isEmpty ? '未知' : st.verify}',
                      st.verifyOk ? GrColors.ok : GrColors.warn,
                      icon: Icons.verified_rounded,
                    ),
                    StatusPill('包管理 ${caps?.pkg.isEmpty ?? true ? '-' : caps!.pkg}', GrColors.faint, icon: Icons.inventory_2_outlined),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          OutlinedButton.icon(
            onPressed: state.openWeb,
            icon: const Icon(Icons.open_in_browser_rounded, size: 17),
            label: const Text('OpenWrt 网页'),
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String value;
  final String sub;
  final VoidCallback? onTap;

  const _StatCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.value,
    required this.sub,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GrCard(
      padding: const EdgeInsets.all(16),
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GrIconBox(icon, color, size: 38),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 12, color: GrColors.subtext)),
                const SizedBox(height: 3),
                Text(
                  value,
                  style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, color: GrColors.text, height: 1.25),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  sub,
                  style: const TextStyle(fontSize: 11.5, color: GrColors.subtext, height: 1.35),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickActions extends StatelessWidget {
  final AppState state;
  final void Function(int index) onNavigate;
  const _QuickActions({required this.state, required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    final st = state.state!;
    return GrCard(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              '常用操作：装组件 → 填深澜账号 → 体检 → 测试登录 → 开启自动认证；伪装组件可随时开关。',
              style: TextStyle(fontSize: 12.5, color: GrColors.subtext),
            ),
          ),
          if (!st.camoInstalled)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: OutlinedButton.icon(
                onPressed: state.busy ? null : () => onNavigate(1),
                icon: const Icon(Icons.masks_rounded, size: 17),
                label: const Text('安装伪装'),
              ),
            ),
          if (!st.srunInstalled)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: OutlinedButton.icon(
                onPressed: state.busy ? null : () => onNavigate(1),
                icon: const Icon(Icons.wifi_tethering_rounded, size: 17),
                label: const Text('安装深澜'),
              ),
            ),
          FilledButton.icon(
            onPressed: () => onNavigate(4),
            icon: const Icon(Icons.health_and_safety_rounded, size: 17),
            label: const Text('查看体检'),
          ),
        ],
      ),
    );
  }
}

class _NotInstalled extends StatelessWidget {
  final AppState state;
  const _NotInstalled({required this.state});

  @override
  Widget build(BuildContext context) {
    final ver = state.packageVersion.isEmpty ? '（未内置安装包）' : 'v${state.packageVersion}';
    return GrCard(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 36),
      child: Column(
        children: [
          const GrIconBox(Icons.download_rounded, GrColors.warn, size: 56),
          const SizedBox(height: 16),
          const Text(
            '路由器上还没有安装 OpenWrt Lite 基础组件',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: GrColors.text),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Text(
              '已连接到 ${state.config.host}，检测到 OpenWrt，但还没有 grayrouter-owrt。点击下面按钮会把桌面端内置安装包 $ver 上传到路由器，并安装基础组件与当前设备支持的组件（不支持的架构会自动跳过）。',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: GrColors.subtext, height: 1.6),
            ),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: state.busy ? null : state.installFromScratch,
            icon: const Icon(Icons.system_update_alt_rounded, size: 18),
            label: const Text('上传安装包并安装'),
          ),
        ],
      ),
    );
  }
}
