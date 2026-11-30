/// The year to read when the Month tab is set to [month] (1-12).
///
/// The tab only offers month names, so a month later in the year than today can
/// only mean last year's: in January, picking "December" shows the December just
/// gone, not an empty one eleven months away.
int yearForMonth(int month, DateTime now) => month > now.month ? now.year - 1 : now.year;
