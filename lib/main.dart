import 'dart:io';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:printnotes/providers/customization_provider.dart';
import 'package:printnotes/providers/editor_config_provider.dart';
import 'package:printnotes/providers/navigation_provider.dart';
import 'package:printnotes/providers/selecting_provider.dart';
import 'package:printnotes/providers/settings_provider.dart';
import 'package:printnotes/providers/theme_provider.dart';
import 'package:printnotes/ui/screens/home/main_screen.dart';
import 'package:printnotes/utils/configs/data_path.dart';
import 'package:printnotes/utils/configs/user_intro.dart';
import 'package:printnotes/utils/configs/user_preference.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  if (Platform.isIOS || Platform.isMacOS) {
    throw Exception('Platform not supported: ${Platform.operatingSystem}');
  }

  if (Platform.isLinux || Platform.isWindows) {
    setupWindow();
  }

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(create: (_) => NavigationProvider()),
        ChangeNotifierProxyProvider<NavigationProvider, SettingsProvider>(
          create: (_) => SettingsProvider(),
          update: (_, nav, settings) => settings!..setNavigationProvider(nav),
        ),
        ChangeNotifierProvider(create: (_) => EditorConfigProvider()),
        ChangeNotifierProvider(create: (_) => SelectingProvider()),
        ChangeNotifierProvider(create: (_) => CustomizationProvider()),
      ],
      child: const App(),
    ),
  );
}

Future<void> setupWindow() async {
  final window = WindowManager.instance.getCurrent()!;

  window.title = 'Anota App';
  window.setSize(const Size(1000, 700).toNative(), false);
  window.minimumSize = const Size(640, 480).toNative();

  window.center();
  window.show();

  WindowManager.instance.addListener((event) {
    switch (event) {
      case WindowFocusedEvent():
        debugPrint('window ${event.windowId} focused');

      case WindowResizedEvent():
        debugPrint(
          'window ${event.windowId} is now ${event.newSize.toSize()}',
        );

      default:
        break;
    }
  });

  window.addListener((event) async {
    if (event is WindowCloseRequestedEvent) {
      if (!await confirmClose()) {
        event.request.cancel();
      }
    }
  });
}

Future<bool> confirmClose() async {
  final context = navigatorKey.currentContext;

  if (context == null) return false;

  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      title: const Text('Close application?'),
      content: const Text('Are you sure you want to close this window?'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Close'),
        ),
      ],
    ),
  );

  return result ?? false;
}

class App extends StatefulWidget {
  const App({super.key});

  static late SharedPreferences localStorage;

  static Future init() async {
    localStorage = await SharedPreferences.getInstance();
  }

  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> {
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    loadApp();
  }

  void loadApp() async {
    await App.init().then(
      (value) async {
        await _setTitleBarVisibility();
        await _setBottomBarVisibility();
        await _checkStorageAccess();
        if (mounted) {
          final readSettings = context.read<SettingsProvider>();
          final readNavProv = context.read<NavigationProvider>();
          readNavProv.initRouteHistory(readSettings.mainDir);
        }
        setState(() => _isLoading = false);
      },
    );
  }

  Future<void> _setTitleBarVisibility() async {
    final isTitleBarHidden = UserAdvancedPref.getTitleBarVisibility();
    if (Platform.isLinux || Platform.isWindows) {
      final window = WindowManager.instance.getCurrent()!;

      window.titleBarStyle = isTitleBarHidden ? TitleBarStyle.hidden : TitleBarStyle.normal;
    }
  }

  Future<void> _setBottomBarVisibility() async {
    final isBottomBarVisible = UserAdvancedPref.getBottomBarPersistence();
    if (Platform.isAndroid) {
      SystemChrome.setEnabledSystemUIMode(
          isBottomBarVisible ? SystemUiMode.manual : SystemUiMode.immersiveSticky,
          overlays: [SystemUiOverlay.top, SystemUiOverlay.bottom]);
    }
  }

  Future<void> _checkStorageAccess() async {
    final String? mainDir = await DataPath.selectedDirectory;
    final Directory defaultDir = await getApplicationDocumentsDirectory();
    final bool isNewUser = UserFirstTime.getShowIntro;

    if (mainDir != null) {
      if (Platform.isAndroid && isNewUser != true && mainDir != defaultDir.path) {
        final status = await Permission.manageExternalStorage.request();
        if (!status.isGranted) {
          throw "Please allow storage permission to access files";
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      // Splash Screen to make sure everything loads in
      return Container(
        color: Color.fromRGBO(77, 143, 255, 1),
        width: double.maxFinite,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Image.asset(
              "assets/app_icon_no-bg.png",
              height: 200,
              width: 200,
            ),
            SizedBox(height: 100),
            CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation(Colors.white),
            ),
          ],
        ),
      );
    }
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, child) {
        return DynamicColorBuilder(
          builder: (lightDynamic, darkDynamic) {
            return MaterialApp(
              navigatorKey: navigatorKey,
              title: 'Print(Notes)',
              theme: ThemeData(
                  colorScheme: themeProvider.useDynamicColor
                      ? (themeProvider.getThemeData(context).brightness == Brightness.light
                          ? lightDynamic
                          : darkDynamic?.copyWith(
                              surface: Provider.of<ThemeProvider>(context).pureBlack
                                  ? Colors.black
                                  : null))
                      : themeProvider.getThemeData(context)),
              themeMode: themeProvider.themeMode,
              home: const MainPage(),
              debugShowCheckedModeBanner: false,
            );
          },
        );
      },
    );
  }
}
