/// The monthly "have you tried this?" nudge on Home: once every 30 days, point
/// the person at one feature they have not used yet. Pure Dart, so it is
/// unit-testable.
library;

/// How long after one spotlight is dismissed (or acted on) the next may appear.
const Duration kSpotlightEvery = Duration(days: 30);

/// The features worth pointing out, in the order they are offered.
enum AppFeature { water, checkins, medReminders, bloodPressure }

class FeatureBlurb {
  const FeatureBlurb(this.title, this.body, this.cta);

  final String title;
  final String body;

  /// The button label.
  final String cta;
}

const Map<AppFeature, FeatureBlurb> kFeatureBlurbs = {
  AppFeature.water: FeatureBlurb(
    'Water reminders',
    'Are you drinking enough water? Get a gentle nudge through the day, at '
        'the times you choose.',
    'Set up water reminders',
  ),
  AppFeature.checkins: FeatureBlurb(
    'Daily check-ins',
    'A friendly good-morning note, and an evening nudge only on days you '
        'have not logged anything.',
    'Set up check-ins',
  ),
  AppFeature.medReminders: FeatureBlurb(
    'Medication reminders',
    'Never miss a dose: reminders on the days and times you choose, and you '
        'can keep the medication name private.',
    'Set up reminders',
  ),
  AppFeature.bloodPressure: FeatureBlurb(
    'Blood pressure tracking',
    'Log your readings and see how they trend over 7 and 30 days.',
    'Track blood pressure',
  ),
};

/// The feature to spotlight right now, or null for none.
///
/// [lastShown] is when the previous spotlight was dismissed or acted on, and
/// also where the clock starts the first time, so a null means "not started":
/// nothing is shown. [used] are features the person already uses and [hidden]
/// ones to skip for now (for example one already being promoted by its own
/// card). The pick moves on from [lastFeature], wrapping round, so it is not the
/// same feature every month.
AppFeature? pickSpotlight({
  required Set<AppFeature> used,
  required DateTime now,
  required DateTime? lastShown,
  AppFeature? lastFeature,
  Set<AppFeature> hidden = const {},
}) {
  if (lastShown == null) return null;
  if (now.difference(lastShown) < kSpotlightEvery) return null;
  final candidates = [
    for (final f in AppFeature.values)
      if (!used.contains(f) && !hidden.contains(f)) f,
  ];
  if (candidates.isEmpty) return null;
  if (lastFeature == null) return candidates.first;
  for (final f in candidates) {
    if (f.index > lastFeature.index) return f;
  }
  return candidates.first;
}

AppFeature? featureByName(Object? name) {
  for (final f in AppFeature.values) {
    if (f.name == name) return f;
  }
  return null;
}
