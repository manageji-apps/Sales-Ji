import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sales_ji/core/app_state.dart';
import 'package:sales_ji/core/db.dart';
import 'package:sales_ji/core/report_data.dart';
import 'package:sales_ji/core/store.dart';
import 'package:sales_ji/core/util.dart';
import 'package:sales_ji/screens/dashboard.dart';
import 'package:sales_ji/screens/forms.dart';
import 'package:sales_ji/screens/notifications_screen.dart';
import 'package:sales_ji/screens/reports_screen.dart';
import 'package:sales_ji/ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final ids = <String, String>{};
final samples = <String, Map<String, dynamic>>{
    tCustomer: {"name": "Sample name", "contact": "Sample contact", "mobile": "9000000001", "territory": "Sample territory", "category": "Prospect", "creditDays": "2"},
    tEnquiry: {"product": "Sample product", "qty": "2", "price": "100", "quoteDate": "2026-11-25", "validTill": "2026-12-05", "followUp": "2026-11-25", "status": "New"},
    tOrder: {"orderDate": "2026-11-25", "items": "Sample note", "amount": "100", "discount": "100", "total": "100", "deliveryDate": "2026-11-25", "mobile": "9000000001", "status": "Draft"},
    tInvoice: {"invoiceDate": "2026-11-25", "dueDate": "2026-12-05", "items": "Sample note", "amount": "100", "discount": "100", "taxPct": "0", "total": "100", "paid": "100", "balance": "100", "status": "Unpaid", "mobile": "9000000001"},
    tPayment: {"payDate": "2026-11-25", "amount": "100", "mode": "Cash", "reference": "Sample reference", "note": "Sample note"},
    tTarget: {"person": "Sample person", "month": "2026-11-25", "target": "100", "achieved": "100", "incentive": "100"},
    tVisit: {"visitDate": "2026-11-25", "executive": "Sample executive", "notes": "Sample note", "expense": "100"},
};

Future<void> show(WidgetTester t, Widget w, {Size size = const Size(420, 900)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  await t.runAsync(() async {
    await t.pumpWidget(MaterialApp(theme: buildTheme(Brightness.light), builder: (c, child) => SkyBackground(child: child!), home: KeyedSubtree(key: UniqueKey(), child: w)));
    for (var i = 0; i < 3; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 100));
    }
  });
  await t.pump(const Duration(milliseconds: 300));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('ji_test');
    await databaseFactory.setDatabasesPath(dir.path);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => dir.path);
    final a = AppState.instance;
    a.session = {'mobile': '9000000001', 'name': 'Admin One', 'role': 'admin', 'status': 'approved', 'orgId': 'org1', 'local': true};
    a.org = {'id': 'org1', 'name': 'Grace Org', 'code': 'ABCDEFGH'};
    final u = await Store.save(tUnit, data: {'name': 'Main branch'});
    ids[tUnit] = u.id;
    for (final e in samples.entries) {
      final d = {...e.value};
      if (specs[e.key]!.field('unitId') != null) d['unitId'] = u.id;
      ids[e.key] = (await Store.save(e.key, data: d)).id;
    }
  });

  testWidgets('dashboard on a phone and on a wide window', (t) async {
    await show(t, Scaffold(body: DashboardBody(open: (_) {})));
    expect(find.text('At a Glance'), findsOneWidget);
    await show(t, Scaffold(body: DashboardBody(open: (_) {}, showTools: false)), size: const Size(1280, 800));
    expect(find.text('At a Glance'), findsOneWidget);
  });

  testWidgets('every list, detail and form renders', (t) async {
    for (final spec in specs.values) {
      await show(t, EntityListScreen(spec: spec));
      expect(find.byType(RecordRow), findsWidgets, reason: spec.plural);
      await show(t, EntityDetailScreen(id: ids[spec.type]!, spec: spec));
      expect(find.text(spec.title), findsWidgets, reason: spec.title);
      await show(t, EntityEditScreen(spec: spec, id: ids[spec.type]));
      expect(find.byType(TextFormField), findsWidgets, reason: spec.title);
    }
  });

  testWidgets('alerts and reports', (t) async {
    await show(t, const NotificationsScreen());
    await show(t, const ReportsScreen());
    for (final n in reportNames) {
      final r = await t.runAsync(() => buildReport(n, DateRange(DateTime(2000), DateTime(2100))));
      expect(r!.headers, isNotEmpty, reason: n);
    }
  });
  test('customer: before-save rules accept the saved sample record', () async {
    final rec = await Store.get(ids[tCustomer]!);
    final d = await customerBefore({...rec!.data}, rec);
    expect(d, isNotNull);
  });
  test('order: before-save rules accept the saved sample record', () async {
    final rec = await Store.get(ids[tOrder]!);
    final d = await orderBefore({...rec!.data}, rec);
    expect(d, isNotNull);
  });
  test('invoice: before-save rules accept the saved sample record', () async {
    final rec = await Store.get(ids[tInvoice]!);
    final d = await invoiceBefore({...rec!.data}, rec);
    expect(d, isNotNull);
  });
  test('payment: before-save rules accept the saved sample record', () async {
    final rec = await Store.get(ids[tPayment]!);
    final d = await paymentBefore({...rec!.data}, rec);
    expect(d, isNotNull);
  });
  test('visit: before-save rules accept the saved sample record', () async {
    final rec = await Store.get(ids[tVisit]!);
    final d = await visitBefore({...rec!.data}, rec);
    expect(d, isNotNull);
  });
}
