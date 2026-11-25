import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itoju_mobile/features/widgets/confirm_delete.dart';

void main() {
  Future<bool?> ask(WidgetTester tester, Future<void> Function() answer) async {
    bool? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => result = await confirmDelete(context, 'sleep entry'),
            child: const Text('bin'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('bin'));
    await tester.pumpAndSettle();
    expect(find.text('Delete this sleep entry?'), findsOneWidget);
    expect(find.text('This cannot be undone.'), findsOneWidget);
    await answer();
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('Delete says yes', (tester) async {
    expect(await ask(tester, () => tester.tap(find.byKey(const Key('confirmDelete')))), isTrue);
  });

  testWidgets('Cancel says no', (tester) async {
    expect(await ask(tester, () => tester.tap(find.byKey(const Key('cancelDelete')))), isFalse);
  });

  testWidgets('tapping outside the dialog says no', (tester) async {
    expect(await ask(tester, () => tester.tapAt(const Offset(5, 5))), isFalse);
  });
}
