import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'app.dart';
import 'core/app_controller.dart';
import 'core/background_controller.dart';
import 'core/license/license_controller.dart';
import 'core/locale_controller.dart';
import 'core/settings_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LiquidGlassWidgets.initialize();

  final AppController controller = AppController();
  final SettingsController settings = SettingsController();
  final BackgroundController background = BackgroundController();
  final LicenseController license = LicenseController();
  final LocaleController locale = LocaleController();

  controller.init();
  settings.load();
  background.load();
  license.load();
  locale.load();

  runApp(LiquidGlassWidgets.wrap(
    brightnessResolver: Theme.maybeBrightnessOf,
    // 根据设备温度/负载自动降档玻璃质量，稳帧 + 省电
    adaptiveQuality: true,
    child: TideApp(
      controller: controller,
      settings: settings,
      background: background,
      license: license,
      locale: locale,
    ),
  ));
}
