import 'dart:io';

import 'package:bpmine/core/config_store.dart';
import 'package:bpmine/core/db/app_database.dart';
import 'package:bpmine/data/sync/lan_sync_service.dart';
import 'package:bpmine/ui/theme/metro_theme.dart';
import 'package:bpmine/ui/widgets/lan_sync_view.dart';
import 'package:bpmine/ui/widgets/metro_toast.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'LanSyncView renders cleanly on desktop and mobile with PIN boxes and manual IP toggle',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('bpmine_sync_ui_');
      final db = AppDatabase(NativeDatabase.memory());
      final cfg = ConfigStore(
        dir.path,
        const AppConfig(deviceId: 'ui_node', deviceName: 'MyPC', syncPin: '4821'),
      );
      final svc = LanSyncService(db: db, configStore: cfg, enableUdp: false);
      final toast = MetroToastController();

      Widget buildApp() => MaterialApp(
            theme: buildMetroThemeData(MetroColors.dark),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: LanSyncView(
                  colors: MetroColors.dark,
                  lanSync: svc,
                  configStore: cfg,
                  toast: toast,
                ),
              ),
            ),
          );

      addTearDown(() async {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        await tester.runAsync(() async {
          await svc.stop();
          await db.close();
          try {
            dir.deleteSync(recursive: true);
          } catch (_) {}
        });
      });

      // Desktop viewport
      tester.view.physicalSize = const Size(1100, 800);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(buildApp());
      await tester.pump();

      expect(find.text('MyPC'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
      expect(find.text('8'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('Синхронизация выключена'), findsOneWidget);

      // Toggle manual IP connect panel
      await tester.tap(find.byIcon(Icons.add_link).first);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);

      // Mobile viewport
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      expect(find.text('MyPC'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
