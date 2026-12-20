// GrayRouter Desk 入口：加载配置/凭据，进入 FlClash 风格外壳。
// 窗口标题、尺寸、居中与最小尺寸由 windows/runner（Win32）负责，不引入额外原生依赖。
import 'package:material_ui/material_ui.dart';

import 'core/app_state.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = await AppState.create();
  runApp(GrayRouterApp(state: state));
}

class GrayRouterApp extends StatelessWidget {
  final AppState state;
  const GrayRouterApp({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GrayRouter Desk',
      debugShowCheckedModeBanner: false,
      theme: buildGrTheme(),
      home: Shell(state: state),
    );
  }
}
