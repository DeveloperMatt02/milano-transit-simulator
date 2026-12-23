/// Apple's controls in the iOS app, Material's everywhere else (PRODUCT.md principle 5, author's
/// decision of 2026-12-23).
///
/// Flutter's own `.adaptive` constructors also switch on macOS and in browsers on Apple devices.
/// The web app looks the same in every browser, so the choice is made here instead.
///
/// The time slider stays Material on iOS: Flutter's Cupertino slider drops the callback that
/// makes screen readers say the time instead of a percentage.
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../theme/noorda.dart';

/// True in the iOS app only.
bool appleControls(BuildContext context) => !kIsWeb && Theme.of(context).platform == TargetPlatform.iOS;

/// Work of unknown length: Apple's spinner on iOS.
class Spinner extends StatelessWidget {
  const Spinner({super.key, this.size, this.color});

  /// Diameter; null for the platform's usual size.
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final size = this.size;
    if (appleControls(context)) {
      final p = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
      return CupertinoActivityIndicator(radius: size == null ? 14 : size / 2, color: color ?? p.fg2);
    }
    if (size == null) return CircularProgressIndicator(color: color);
    return SizedBox.square(
      dimension: size,
      child: CircularProgressIndicator(strokeWidth: 2, color: color),
    );
  }
}

/// An on/off switch in the accent colour.
class AppSwitch extends StatelessWidget {
  const AppSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final p = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
    return appleControls(context)
        ? CupertinoSwitch(value: value, onChanged: onChanged, activeTrackColor: p.accent)
        : Switch(value: value, onChanged: onChanged, activeTrackColor: p.accent);
  }
}

/// One choice of a [RadioGroup]: a radio button, or a checkmark at the end of the row on iOS, as
/// in Apple's Settings.
class ChoiceRow<T> extends StatelessWidget {
  const ChoiceRow({super.key, required this.value, required this.title, this.subtitle});

  final T value;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final titleText = Text(title);
    final subtitleText = subtitle == null ? null : Text(subtitle!);
    if (!appleControls(context)) return RadioListTile<T>(value: value, title: titleText, subtitle: subtitleText);
    final p = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
    return RadioListTile<T>.adaptive(
      value: value,
      title: titleText,
      subtitle: subtitleText,
      useCupertinoCheckmarkStyle: true,
      controlAffinity: ListTileControlAffinity.trailing,
      activeColor: p.accent,
    );
  }
}

/// Asks for a date from [first] to [last]: Material's calendar, or Apple's wheels in a sheet with
/// Cancel and OK. Null when dismissed.
Future<DateTime?> pickDate(
  BuildContext context, {
  required DateTime initial,
  required DateTime first,
  required DateTime last,
}) {
  if (!appleControls(context)) {
    return showDatePicker(context: context, initialDate: initial, firstDate: first, lastDate: last);
  }
  return showCupertinoModalPopup<DateTime>(
    context: context,
    builder: (context) => _DateWheels(initial: initial, first: first, last: last),
  );
}

class _DateWheels extends StatefulWidget {
  const _DateWheels({required this.initial, required this.first, required this.last});

  final DateTime initial;
  final DateTime first;
  final DateTime last;

  @override
  State<_DateWheels> createState() => _DateWheelsState();
}

class _DateWheelsState extends State<_DateWheels> {
  late DateTime _date = widget.initial;

  /// The wheels can report a day outside the range while they roll back into it.
  DateTime get _picked => _date.isBefore(widget.first)
      ? widget.first
      : _date.isAfter(widget.last)
      ? widget.last
      : _date;

  @override
  Widget build(BuildContext context) {
    final p = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
    final m = MaterialLocalizations.of(context);
    Widget action(String label, FontWeight weight, VoidCallback onPressed) => CupertinoButton(
      onPressed: onPressed,
      child: Text(
        label,
        style: TextStyle(fontFamily: fontArchivo, color: p.accent, fontWeight: weight),
      ),
    );
    return Material(
      color: p.panel,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                action(m.cancelButtonLabel, FontWeight.w400, () => Navigator.pop(context)),
                action(m.okButtonLabel, FontWeight.w600, () => Navigator.pop(context, _picked)),
              ],
            ),
            SizedBox(
              height: 216,
              child: CupertinoTheme(
                data: CupertinoTheme.of(context).copyWith(
                  textTheme: CupertinoTextThemeData(
                    dateTimePickerTextStyle: TextStyle(fontFamily: fontArchivo, fontSize: 21, color: p.fg),
                  ),
                ),
                child: CupertinoDatePicker(
                  mode: CupertinoDatePickerMode.date,
                  initialDateTime: widget.initial,
                  minimumDate: widget.first,
                  maximumDate: widget.last,
                  onDateTimeChanged: (date) => _date = date,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
