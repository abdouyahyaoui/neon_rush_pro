import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'core/theme.dart';
import 'data/save_service.dart';
import 'screens/menu_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  await SaveService.instance.load();
  runApp(const NeonRushApp());
}

class NeonRushApp extends StatelessWidget {
  const NeonRushApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'NEON RUSH PRO',
        debugShowCheckedModeBanner: false,
        theme: Neon.theme(),
        home: const MenuScreen(),
      );
}
