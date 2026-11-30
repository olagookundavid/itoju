import 'amounts.dart';
import 'limits.dart';

/// The urine quantity box: optional, so it starts empty (a stored 0 means "not
/// given"), and it takes a decimal such as 250.5 up to the 999.99 the server holds.
String quantityText(double quantity) =>
    quantity <= 0 ? '' : formatAmount(clampQuantity(quantity));

/// What was typed: "250", "250.5", "250,5"; anything else is "not given".
double quantityFromText(String text) =>
    clampQuantity(parseAmount(text) ?? 0);
