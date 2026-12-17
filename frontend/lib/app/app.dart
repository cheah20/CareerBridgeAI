import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/widgets/motion.dart';
import '../core/widgets/tooltips.dart';
import 'router.dart';
import 'theme/app_theme.dart';

class CareerBridgeApp extends ConsumerWidget {
  const CareerBridgeApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choice = ref.watch(themeChoiceProvider);
    return MaterialApp.router(
      title: 'CareerBridge AI',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(tokensFor(choice)),
      // short fade between themes, none with reduced motion
      themeAnimationDuration: motionTime(context, 280),
      themeAnimationCurve: Curves.easeOutCubic,
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) => TooltipOnFocus(child: child!),
    );
  }
}
