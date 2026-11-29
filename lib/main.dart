import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/app_state.dart';
import 'core/config.dart';
import 'core/theme.dart';
import 'home_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppConfig.load();
  final state = await AppState.create();
  runApp(ChangeNotifierProvider.value(value: state, child: const EleApp()));
  state.connect();
}

class EleApp extends StatelessWidget {
  const EleApp({super.key});

  @override
  Widget build(BuildContext context) {
    final mode = context.select<AppState, ThemeMode>((s) => s.themeMode);
    return MaterialApp(
      title: AppConfig.instance.get('app_title', 'ele toolkit'),
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(Brightness.light),
      darkTheme: AppTheme.build(Brightness.dark),
      themeMode: mode,
      home: const HomePage(),
    );
  }
}
