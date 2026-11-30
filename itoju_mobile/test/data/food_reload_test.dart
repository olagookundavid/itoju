import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itoju_mobile/data/account_service.dart';
import 'package:itoju_mobile/data/db/app_database.dart';
import 'package:itoju_mobile/data/providers.dart';
import 'package:itoju_mobile/features/metrics/notifiers/food_metric_notifier.dart';
import 'package:itoju_mobile/features/widgets/constants.dart';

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

  test('the first load shows the spinner', () async {
    final seen = <Loader?>[];
    c.listen(foodMetricProvider, (_, s) => seen.add(s.status));
    await c.read(foodMetricProvider.notifier).getFoodMetric('2026-05-01');
    expect(seen, contains(Loader.loading));
    expect(c.read(foodMetricProvider).status, Loader.loaded);
  });

  test('a reload after saving one meal never flips the page back to loading',
      () async {
    await c.read(foodMetricProvider.notifier).getFoodMetric('2026-05-01');
    final seen = <Loader?>[];
    c.listen(foodMetricProvider, (_, s) => seen.add(s.status));

    await c.read(foodMetricProvider.notifier).getFoodMetric('2026-05-01', silent: true);

    expect(seen, isNot(contains(Loader.loading)),
        reason: 'the spinner replaces every meal card and loses unsaved typing');
    expect(c.read(foodMetricProvider).foodModel, isNotNull);
  });

  test('a silent reload still picks up what was saved', () async {
    await c.read(foodMetricProvider.notifier).getFoodMetric('2026-05-01');
    await c.read(foodMetricProvider.notifier).updateFoodMetricMetric(
        '2026-05-01',
        FoodMetricModel(id: null, breakfastMeal: 'Oats', breakfastTags: const ['Dairy']));
    await c.read(foodMetricProvider.notifier).getFoodMetric('2026-05-01', silent: true);
    expect(c.read(foodMetricProvider).foodModel!.breakfastMeal, 'Oats');
  });
}
