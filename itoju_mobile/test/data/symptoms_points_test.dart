import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:itoju_mobile/data/account_service.dart';
import 'package:itoju_mobile/data/db/app_database.dart';
import 'package:itoju_mobile/data/repositories/points_repository.dart';
import 'package:itoju_mobile/data/repositories/symptoms_repository.dart';

class _Account extends AccountService {
  @override
  Future<String> deterministicNamespaceId() async => 'acct';
}

void main() {
  late AppDatabase db;
  late SymptomsRepository repo;
  late PointsRepository points;
  final today = DateFormat('yyyy-MM-dd').format(DateTime.now());

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = SymptomsRepository(db, _Account());
    points = PointsRepository(db, _Account());
  });
  tearDown(() => db.close());

  test('logging a symptom earns 10 points', () async {
    expect(await repo.create(1, today), isTrue);
    expect((await points.getPoints()).todayPts, 10);
  });

  test('deleting a symptom and adding it back does not pay again', () async {
    await repo.create(1, today);
    final id = (await db.select(db.symptomMetrics).getSingle()).id;

    for (var i = 0; i < 3; i++) {
      await repo.delete(id);
      expect(await repo.create(1, today), isTrue, reason: 'it is revived');
    }

    expect((await points.getPoints()).todayPts, 10, reason: 'one award, not four');
    expect((await db.select(db.symptomMetrics).get()).where((r) => r.deletedAt == null),
        hasLength(1));
  });

  test('a different symptom on the same day still earns its own points', () async {
    await repo.create(1, today);
    await repo.create(2, today);
    expect((await points.getPoints()).todayPts, 20);
  });

  test('the same symptom twice in a row is refused and pays nothing extra', () async {
    await repo.create(1, today);
    expect(await repo.create(1, today), isFalse);
    expect((await points.getPoints()).todayPts, 10);
  });
}
