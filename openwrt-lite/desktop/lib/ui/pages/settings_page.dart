// 设置页：连接（私钥/密码）、主机指纹信任（TOFU）、OpenWrt 原生功能指引、关于。
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../../core/config.dart';
import '../theme.dart';
import '../widgets.dart';

class SettingsPage extends StatefulWidget {
  final AppState state;
  const SettingsPage({super.key, required this.state});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _host;
  late final TextEditingController _port;
  late final TextEditingController _user;
  late final TextEditingController _keyPath;
  late final TextEditingController _passphrase;
  late final TextEditingController _password;
  late String _auth;
  late bool _remember;
  bool _obscure = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    final c = widget.state.config;
    _host = TextEditingController(text: c.host);
    _port = TextEditingController(text: '${c.port}');
    _user = TextEditingController(text: c.user);
    _keyPath = TextEditingController(text: c.keyPath);
    _passphrase = TextEditingController();
    _password = TextEditingController();
    _auth = c.authType == 'password' ? 'password' : 'key';
    _remember = c.rememberPassword;
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    _user.dispose();
    _keyPath.dispose();
    _passphrase.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _apply() async {
    final s = widget.state;
    final port = int.tryParse(_port.text.trim());
    if (port == null) {
      setState(() => _error = '端口必须是数字（默认 22）');
      return;
    }
    if (_auth == 'key' && _keyPath.text.trim().isEmpty) {
      setState(() => _error = '私钥方式需要填写私钥文件路径');
      return;
    }
    if (_auth == 'key' && !File(_keyPath.text.trim()).existsSync()) {
      setState(() => _error = '私钥文件不存在：${_keyPath.text.trim()}');
      return;
    }
    if (_auth == 'password' && _password.text.isEmpty && !s.connected) {
      // 允许使用凭据管理器里已保存的密码；没有会在 applyConfig 里提示
    }
    setState(() => _error = null);
    await s.applyConfig(
      host: _host.text,
      port: port,
      user: _user.text,
      authType: _auth,
      keyPath: _keyPath.text,
      passphrase: _passphrase.text,
      password: _password.text,
      rememberPassword: _remember,
    );
    if (mounted) _password.clear();
  }

  Future<void> _browseKey() async {
    try {
      final r = await Process.run('powershell', [
        '-NoProfile',
        '-STA',
        '-Command',
        r"Add-Type -AssemblyName System.Windows.Forms; $d = New-Object System.Windows.Forms.OpenFileDialog; $d.Title = 'Select SSH private key'; $d.Filter = 'All files|*.*'; if ($d.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { [Console]::Out.Write($d.FileName) }",
      ]);
      final out = '${r.stdout}'.trim();
      if (out.isNotEmpty && mounted) {
        setState(() => _keyPath.text = out);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('无法打开文件选择框：$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final c = s.config;
    return PageScroll(
      children: [
        _connectionCard(s),
        const SizedBox(height: 14),
        _trustCard(context, s, c),
        const SizedBox(height: 14),
        _nativeCard(s),
        const SizedBox(height: 14),
        _aboutCard(),
      ],
    );
  }

  Widget _connectionCard(AppState s) {
    final busy = s.busy;
    return GrCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const GrIconBox(Icons.settings_ethernet_rounded, GrColors.primary, size: 42),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('连接设置', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: GrColors.text)),
                    SizedBox(height: 3),
                    Text('桌面端通过 SSH 直连路由器 grayrouter-owrt，不依赖 PowerShell / ssh.exe / tar.exe。', style: TextStyle(fontSize: 12.5, color: GrColors.subtext)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (s.connecting)
                const StatusPill('连接中…', GrColors.info, icon: Icons.sync_rounded)
              else if (s.connected)
                const StatusPill('已连接', GrColors.ok, icon: Icons.check_rounded)
              else
                const StatusPill('未连接', GrColors.warn, icon: Icons.link_off_rounded),
            ],
          ),
          if (s.connError != null && !s.connected) ...[
            const SizedBox(height: 12),
            InfoBanner(s.connError!, color: GrColors.fail, icon: Icons.error_outline_rounded),
          ],
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 4,
                child: TextField(
                  controller: _host,
                  enabled: !busy,
                  style: const TextStyle(fontSize: 13.5, color: GrColors.text),
                  decoration: const InputDecoration(labelText: '路由器地址', hintText: '192.168.60.2'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _port,
                  enabled: !busy,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(fontSize: 13.5, color: GrColors.text),
                  decoration: const InputDecoration(labelText: 'SSH 端口', hintText: '22'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _user,
                  enabled: !busy,
                  style: const TextStyle(fontSize: 13.5, color: GrColors.text),
                  decoration: const InputDecoration(labelText: '用户名', hintText: 'root'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('登录方式', style: TextStyle(fontSize: 12.5, color: GrColors.subtext)),
              ChoiceChip(
                label: const Text('私钥登录（推荐）'),
                selected: _auth == 'key',
                showCheckmark: false,
                onSelected: busy ? null : (_) => setState(() => _auth = 'key'),
                backgroundColor: GrColors.surface,
                selectedColor: GrColors.primary.withValues(alpha: 0.22),
                side: BorderSide(color: _auth == 'key' ? GrColors.primary : GrColors.border),
                labelStyle: TextStyle(
                  fontSize: 12.5,
                  color: _auth == 'key' ? GrColors.primary : GrColors.subtext,
                  fontWeight: _auth == 'key' ? FontWeight.w600 : FontWeight.w400,
                ),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
              ),
              ChoiceChip(
                label: const Text('密码登录'),
                selected: _auth == 'password',
                showCheckmark: false,
                onSelected: busy ? null : (_) => setState(() => _auth = 'password'),
                backgroundColor: GrColors.surface,
                selectedColor: GrColors.primary.withValues(alpha: 0.22),
                side: BorderSide(color: _auth == 'password' ? GrColors.primary : GrColors.border),
                labelStyle: TextStyle(
                  fontSize: 12.5,
                  color: _auth == 'password' ? GrColors.primary : GrColors.subtext,
                  fontWeight: _auth == 'password' ? FontWeight.w600 : FontWeight.w400,
                ),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (_auth == 'key') ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _keyPath,
                    enabled: !busy,
                    style: const TextStyle(fontSize: 13, color: GrColors.text),
                    decoration: const InputDecoration(
                      labelText: '私钥文件路径（OpenSSH 格式，如 id_rsa / id_ed25519）',
                      hintText: r'例如 C:\Users\你\.ssh\id_rsa',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: OutlinedButton.icon(
                    onPressed: busy ? null : _browseKey,
                    icon: const Icon(Icons.folder_open_rounded, size: 17),
                    label: const Text('浏览…'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _passphrase,
              enabled: !busy,
              obscureText: true,
              style: const TextStyle(fontSize: 13.5, color: GrColors.text),
              decoration: const InputDecoration(
                labelText: '私钥口令（可选；没有就留空）',
                helperText: '私钥口令只保存在本次运行内存中，不写入任何文件。',
              ),
            ),
          ] else ...[
            TextField(
              controller: _password,
              enabled: !busy,
              obscureText: _obscure,
              style: const TextStyle(fontSize: 13.5, color: GrColors.text),
              decoration: InputDecoration(
                labelText: '路由器密码（root 密码）',
                hintText: '留空表示使用 Windows 凭据管理器里已保存的密码',
                suffixIcon: IconButton(
                  tooltip: _obscure ? '显示密码' : '隐藏密码',
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18),
                ),
              ),
            ),
            const SizedBox(height: 8),
            InkWell(
              onTap: busy ? null : () => setState(() => _remember = !_remember),
              borderRadius: BorderRadius.circular(6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Checkbox(
                    value: _remember,
                    onChanged: busy ? null : (v) => setState(() => _remember = v ?? false),
                    activeColor: GrColors.primary,
                    side: const BorderSide(color: GrColors.border),
                    visualDensity: VisualDensity.compact,
                  ),
                  const Text('记住密码（保存到 Windows 凭据管理器，不写进配置文件）', style: TextStyle(fontSize: 12.5, color: GrColors.subtext)),
                ],
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: const TextStyle(fontSize: 12.5, color: GrColors.fail)),
          ],
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: busy || s.connecting ? null : _apply,
                icon: const Icon(Icons.link_rounded, size: 18),
                label: Text(s.connected ? '保存并重新连接' : '保存并连接'),
              ),
              OutlinedButton.icon(
                onPressed: s.connected && !busy ? s.disconnect : null,
                icon: const Icon(Icons.link_off_rounded, size: 17),
                label: const Text('断开连接'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _trustCard(BuildContext context, AppState s, AppConfig c) {
    return GrCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              GrIconBox(Icons.verified_user_rounded, GrColors.ok, size: 42),
              SizedBox(width: 12),
              Text('安全与信任', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: GrColors.text)),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            '首次连接时会自动记住路由器 SSH 主机密钥指纹（TOFU）；之后指纹一旦变化就拒绝连接，防止中间人攻击。路由器重刷固件或换了设备后，确认安全再重置指纹。',
            style: TextStyle(fontSize: 12.5, color: GrColors.subtext, height: 1.6),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: GrColors.bg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: GrColors.border),
            ),
            child: SelectableText(
              c.hostKey.isEmpty ? '尚未信任任何主机密钥（下次连接时自动记住）' : c.hostKey,
              style: TextStyle(
                fontFamily: 'Consolas',
                fontFamilyFallback: const ['Courier New'],
                fontSize: 12,
                color: c.hostKey.isEmpty ? GrColors.faint : const Color(0xFFC9D3E3),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: s.busy || c.hostKey.isEmpty
                    ? null
                    : () async {
                        final ok = await confirmDialog(
                          context,
                          title: '重置信任指纹',
                          message: '将清除已记住的主机密钥指纹，并断开当前连接。\n\n下次连接会重新信任新的主机密钥（TOFU）。只有在你确认路由器被重刷、换过设备或密钥合法变更时才这样做。',
                          confirmLabel: '重置并断开',
                          danger: true,
                        );
                        if (ok) await s.resetHostKey();
                      },
                icon: const Icon(Icons.restart_alt_rounded, size: 17),
                label: const Text('重置信任指纹'),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  '配置文件：%APPDATA%\\GrayRouterDesk\\config.json（不含密码）',
                  style: TextStyle(fontSize: 11.5, color: GrColors.faint),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _nativeCard(AppState s) {
    return GrCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const GrIconBox(Icons.open_in_new_rounded, GrColors.info, size: 42),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'OpenWrt 原生功能（本工具不接管）',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: GrColors.text),
                ),
              ),
              OutlinedButton.icon(
                onPressed: s.openWeb,
                icon: const Icon(Icons.open_in_browser_rounded, size: 17),
                label: const Text('打开 OpenWrt 网页'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          MonoBox(s.nativeHelpText, maxHeight: 300),
        ],
      ),
    );
  }

  Widget _aboutCard() {
    final pkg = widget.state.packageVersion.isEmpty ? '未内置' : 'v${widget.state.packageVersion}';
    return GrCard(
      padding: const EdgeInsets.all(20),
      child: Row(
        children: [
          const GrIconBox(Icons.router_rounded, GrColors.primary, size: 46),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('GrayRouter Desk', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: GrColors.text)),
                const SizedBox(height: 4),
                Text(
                  '桌面端 v$kAppVersion · 内置安装包 $pkg · 路由器端 grayrouter-owrt v0.5.0+ · Flutter + dartssh2 直连 SSH',
                  style: const TextStyle(fontSize: 12.5, color: GrColors.subtext, height: 1.5),
                ),
                const SizedBox(height: 8),
                const Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    StatusPill('密码存系统凭据管理器', GrColors.ok, icon: Icons.lock_rounded),
                    StatusPill('主机指纹 TOFU', GrColors.ok, icon: Icons.verified_user_rounded),
                    StatusPill('更新包 sha256 校验', GrColors.ok, icon: Icons.fingerprint_rounded),
                    StatusPill('sysupgrade 保留配置', GrColors.info, icon: Icons.save_rounded),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
