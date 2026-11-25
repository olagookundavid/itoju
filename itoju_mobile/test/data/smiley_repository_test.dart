import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:itoju_mobile/data/db/app_database.dart';
import 'package:itoju_mobile/data/repositories/smiley_repository.dart';

void main() {
  late AppDatabase db;
  late SmileyRepository repo;
  final fmt = DateFormat('yyyy-MM-dd');
  String daysAgo(int n) => fmt.format(DateTime.now().subtract(Duration(days: n)));
  final today = daysAgo(0);

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = SmileyRepository(db);
  });
  tearDown(() => db.close());

  Future<List<SmileyEntry>> live() =>
      (db.select(db.smileyEntries)..where((t) => t.deletedAt.isNull())).get();

  test('a mood for a past day is stored on that day, not today', () async {
    await repo.addSmiley(2, const ['tired'], daysAgo(3));

    expect((await repo.getLatestForDate(daysAgo(3)))?.id, 2);
    expect(await repo.getLatestForDate(today), isNull,
        reason: "today's mood must not be touched");
    final row = (await live()).single;
    expect(fmt.format(row.grantedAt), daysAgo(3));
  });

  test("choosing again changes the day's mood instead of adding one", () async {
    await repo.addSmiley(1, const [], today);
    await repo.addSmiley(3, const ['calm'], today);
    await repo.addSmiley(4, const [], today);

    final rows = await live();
    expect(rows, hasLength(1));
    expect(rows.single.smileyId, 4);
    expect(rows.single.syncState, 'pending');
    expect((await repo.getLatestForDate(today))?.id, 4);
  });

  test('extra entries left by older versions are retired on the next change',
      () async {
    final now = DateTime.now();
    for (final (i, id) in [(1, 'a'), (2, 'b'), (3, 'c')]) {
      await db.into(db.smileyEntries).insert(SmileyEntriesCompanion.insert(
            id: id,
            localUpdatedAt: now,
            smileyId: i,
            grantedAt: now.subtract(Duration(minutes: 10 - i)),
          ));
    }

    await repo.addSmiley(5, const [], today);

    final rows = await live();
    expect(rows, hasLength(1));
    expect(rows.single.smileyId, 5);
  });

  test('the 30-day counts are days, not taps', () async {
    final now = DateTime.now();
    // Three taps on one day from an older version, all "happy" (1).
    for (final (i, id) in [(1, 'a'), (2, 'b'), (3, 'c')]) {
      await db.into(db.smileyEntries).insert(SmileyEntriesCompanion.insert(
            id: id,
            localUpdatedAt: now,
            smileyId: 1,
            grantedAt: now.subtract(Duration(minutes: i)),
          ));
    }
    await repo.addSmiley(2, const [], daysAgo(2));

    final counts = await repo.countsForLastDays(30);
    expect(counts.totalCount, 2);
    int count(int id) => counts.smileys.firstWhere((s) => s.id == id).count!;
    expect(count(1), 1);
    expect(count(2), 1);
  });

  test("a day's latest mood wins when it has several", () async {
    final now = DateTime.now();
    await db.into(db.smileyEntries).insert(SmileyEntriesCompanion.insert(
        id: 'old', localUpdatedAt: now, smileyId: 1,
        grantedAt: now.subtract(const Duration(minutes: 5))));
    await db.into(db.smileyEntries).insert(SmileyEntriesCompanion.insert(
        id: 'new', localUpdatedAt: now, smileyId: 4, grantedAt: now));

    expect((await repo.getLatestForDate(today))?.id, 4);
    final counts = await repo.countsForLastDays(30);
    expect(counts.smileys.firstWhere((s) => s.id == 4).count, 1);
    expect(counts.smileys.firstWhere((s) => s.id == 1).count, 0);
  });
}
