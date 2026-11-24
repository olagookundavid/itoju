import 'package:flutter_test/flutter_test.dart';
import 'package:itoju_mobile/data/feature_spotlight.dart';

void main() {
  final now = DateTime(2026, 12, 24, 9);
  DateTime ago(int days) => now.subtract(Duration(days: days));

  group('pickSpotlight', () {
    test('shows nothing until the 30-day clock has been started', () {
      expect(pickSpotlight(used: const {}, now: now, lastShown: null), isNull);
    });

    test('shows nothing before 30 days are up', () {
      expect(pickSpotlight(used: const {}, now: now, lastShown: ago(29)), isNull);
      expect(pickSpotlight(used: const {}, now: now, lastShown: ago(1)), isNull);
    });

    test('shows the first unused feature once 30 days are up', () {
      expect(pickSpotlight(used: const {}, now: now, lastShown: ago(30)),
          AppFeature.water);
      expect(pickSpotlight(used: const {}, now: now, lastShown: ago(90)),
          AppFeature.water);
    });

    test('skips features the person already uses', () {
      expect(
          pickSpotlight(
              used: {AppFeature.water, AppFeature.checkins}, now: now, lastShown: ago(31)),
          AppFeature.medReminders);
    });

    test('moves on from the feature shown last time, then wraps round', () {
      expect(
          pickSpotlight(
              used: const {},
              now: now,
              lastShown: ago(31),
              lastFeature: AppFeature.water),
          AppFeature.checkins);
      expect(
          pickSpotlight(
              used: const {},
              now: now,
              lastShown: ago(31),
              lastFeature: AppFeature.bloodPressure),
          AppFeature.water);
    });

    test('rotation skips used features too', () {
      expect(
          pickSpotlight(
              used: {AppFeature.checkins, AppFeature.medReminders},
              now: now,
              lastShown: ago(31),
              lastFeature: AppFeature.water),
          AppFeature.bloodPressure);
    });

    test('with only the last-shown feature left unused, it is offered again', () {
      expect(
          pickSpotlight(
              used: {
                AppFeature.checkins,
                AppFeature.medReminders,
                AppFeature.bloodPressure,
              },
              now: now,
              lastShown: ago(31),
              lastFeature: AppFeature.water),
          AppFeature.water);
    });

    test('shows nothing when every feature is in use', () {
      expect(
          pickSpotlight(
              used: AppFeature.values.toSet(), now: now, lastShown: ago(60)),
          isNull);
    });

    test('leaves out features that are hidden for now', () {
      expect(
          pickSpotlight(
              used: const {},
              now: now,
              lastShown: ago(31),
              hidden: {AppFeature.water}),
          AppFeature.checkins);
    });
  });

  test('every feature has words for its card', () {
    for (final f in AppFeature.values) {
      final b = kFeatureBlurbs[f];
      expect(b, isNotNull, reason: f.name);
      expect(b!.title, isNotEmpty);
      expect(b.body, isNotEmpty);
      expect(b.cta, isNotEmpty);
    }
  });

  test('featureByName reads back a stored name, and ignores junk', () {
    for (final f in AppFeature.values) {
      expect(featureByName(f.name), f);
    }
    expect(featureByName('nope'), isNull);
    expect(featureByName(null), isNull);
  });
}
