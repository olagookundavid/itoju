import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itoju_mobile/data/account_service.dart';
import 'package:itoju_mobile/data/db/app_database.dart';
import 'package:itoju_mobile/data/providers.dart';
import 'package:itoju_mobile/features/metrics/notifiers/symptoms_notifier.dart';

class _Account extends AccountService {
  @override
  Future<String> deterministicNamespaceId() async => 'acct';
}

void main() {
  late AppDatabase db;
  late ProviderContainer c;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    c = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      accountServiceProvider.overrideWithValue(_Account()),
    ]);
  });
  tearDown(() {
    c.dispose();
    db.close();
  });

  Future<int> shown(String? term) async {
    await c.read(symsProvider.notifier).getFilteredSymptoms(searchTerm: term);
    return c.read(symsProvider).filteredSymsModel!.length;
  }

  test('typing narrows the list, and clearing the box brings everything back', () async {
    await c.read(symsProvider.notifier).getSymptoms();
    final all = c.read(symsProvider).symsModels!.length;
    expect(all, greaterThan(5));

    final narrowed = await shown('a');
    expect(narrowed, lessThan(all));
    expect(await shown(''), all, reason: 'it used to stay on the last letter');
    expect(await shown('a'), narrowed);
    expect(await shown(null), all);
    expect(await shown('   '), all);
  });

  test('a word that matches nothing gives an empty list, not an error', () async {
    await c.read(symsProvider.notifier).getSymptoms();
    expect(await shown('zzzzqqq'), 0);
  });

  test('search ignores case and surrounding spaces', () async {
    await c.read(symsProvider.notifier).getSymptoms();
    final lower = await shown('pain');
    expect(await shown('  PAIN '), lower);
  });

  test('searching before the list has loaded does nothing', () async {
    await c.read(symsProvider.notifier).getFilteredSymptoms(searchTerm: 'a');
    expect(c.read(symsProvider).symsModels, isEmpty);
    expect(c.read(symsProvider).filteredSymsModel, isEmpty);
  });
}
