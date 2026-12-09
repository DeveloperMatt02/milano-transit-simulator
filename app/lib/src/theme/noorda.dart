/// Noorda light and dark: the themes of the Lite app (css/style.css, js/themes.js), inspired by
/// Bob Noorda's 1964 wayfinding for the Milan metro: solid panels, a red band, a bold grotesk
/// (Archivo), monospaced figures (IBM Plex Mono), thick flat lines. Fiord stays in the Lite app
/// only (author's decision, F4). "Automatic" is [ThemeMode.system].
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:transit_core/transit_core.dart';

/// What the map and the panels need beyond [ColorScheme].
@immutable
class TransitPalette extends ThemeExtension<TransitPalette> {
  const TransitPalette({
    required this.mapStyle,
    required this.panel,
    required this.hair,
    required this.fg,
    required this.fg2,
    required this.fg3,
    required this.surface2,
    required this.accent,
    required this.warn,
    required this.ok,
    required this.brand,
    required this.focus,
    required this.clock,
    required this.stationCore,
    required this.interchangeRing,
    required this.vehicleRing,
    required this.lineColors,
    required this.modeColors,
  });

  /// OpenFreeMap style of the base map.
  final String mapStyle;
  final Color panel;
  final Color hair;
  final Color fg;
  final Color fg2;
  final Color fg3;
  final Color surface2;
  final Color accent;

  /// Estimated-times notices.
  final Color warn;

  /// A vehicle at the platform.
  final Color ok;

  /// The red band.
  final Color brand;
  final Color focus;
  final Color clock;
  final Color stationCore;
  final Color interchangeRing;
  final Color vehicleRing;

  /// Metro lines by id.
  final Map<String, Color> lineColors;

  /// Surface lines by mode (as in the Lite app: one colour per mode).
  final Map<TransitMode, Color> modeColors;

  /// Colour of a line on the map and on its badge.
  Color lineColor(String lineId, TransitMode mode) =>
      lineColors[lineId] ?? modeColors[mode] ?? modeColors[TransitMode.bus]!;

  @override
  TransitPalette copyWith() => this;

  /// Themes switch at once (the map style cannot be interpolated).
  @override
  TransitPalette lerp(TransitPalette? other, double t) => other == null || t < 0.5 ? this : other;
}

/// OpenFreeMap's styles. Override with `--dart-define=MAP_STYLE_BASE_URL=.../` (trailing slash),
/// for instance to an address that does not answer, to see the plain style of `map_style.dart`.
const _openFreeMap = String.fromEnvironment(
  'MAP_STYLE_BASE_URL',
  defaultValue: 'https://tiles.openfreemap.org/styles/',
);

const noordaLight = TransitPalette(
  mapStyle: '${_openFreeMap}positron',
  panel: Color(0xFFFFFFFF),
  hair: Color(0xFFE3E6EA),
  fg: Color(0xFF111418),
  fg2: Color(0xFF454B53),
  fg3: Color(0xFF6A717A),
  surface2: Color(0xFFF4F5F7),
  accent: Color(0xFFD0201A),
  warn: Color(0xFFA95400),
  ok: Color(0xFF0D7A3B),
  brand: Color(0xFFE2231A),
  focus: Color(0xFF1165B0),
  clock: Color(0xFFD0201A),
  stationCore: Color(0xFFFFFFFF),
  interchangeRing: Color(0xFF111418),
  vehicleRing: Color(0xFFFFFFFF),
  lineColors: {
    'M1': Color(0xFFE2231A),
    'M2': Color(0xFF00873F),
    'M3': Color(0xFFF5C400),
    'M4': Color(0xFF1165B0),
    'M5': Color(0xFF8E4799),
  },
  modeColors: {
    TransitMode.metro: Color(0xFF454B53),
    TransitMode.tram: Color(0xFFE07800),
    TransitMode.trolleybus: Color(0xFF00873F),
    TransitMode.bus: Color(0xFF1165B0),
  },
);

const noordaDark = TransitPalette(
  mapStyle: '${_openFreeMap}dark',
  panel: Color(0xFF17191D),
  hair: Color(0xFF2A2E34),
  fg: Color(0xFFF1F2F4),
  fg2: Color(0xFFBCC2CA),
  fg3: Color(0xFF8D959F),
  surface2: Color(0xFF1F2226),
  accent: Color(0xFFFF4D40),
  warn: Color(0xFFFFAE42),
  ok: Color(0xFF4FD07F),
  brand: Color(0xFFE2231A),
  focus: Color(0xFF6FB0FF),
  clock: Color(0xFFFF4D40),
  stationCore: Color(0xFF17191D),
  interchangeRing: Color(0xFFF1F2F4),
  vehicleRing: Color(0xFF17191D),
  lineColors: {
    'M1': Color(0xFFE0261C),
    'M2': Color(0xFF00843F),
    'M3': Color(0xFFFFD21F),
    'M4': Color(0xFF1F74C8),
    'M5': Color(0xFF9B53B0),
  },
  modeColors: {
    TransitMode.metro: Color(0xFFBCC2CA),
    TransitMode.tram: Color(0xFFFF9A1F),
    TransitMode.trolleybus: Color(0xFF21C36B),
    TransitMode.bus: Color(0xFF3C8DE0),
  },
);

const fontArchivo = 'Archivo';
const fontMono = 'IBMPlexMono';

ThemeData noordaTheme(Brightness brightness) {
  final p = brightness == Brightness.dark ? noordaDark : noordaLight;
  final scheme = ColorScheme(
    brightness: brightness,
    // On the dark accent white is 3.3:1: the panel's near black is 5.3:1 (date picker, switches).
    primary: p.accent,
    onPrimary: brightness == Brightness.dark ? p.panel : const Color(0xFFFFFFFF),
    secondary: p.focus,
    onSecondary: brightness == Brightness.dark ? p.panel : const Color(0xFFFFFFFF),
    error: p.accent,
    onError: brightness == Brightness.dark ? p.panel : const Color(0xFFFFFFFF),
    surface: p.panel,
    onSurface: p.fg,
    onSurfaceVariant: p.fg2,
    surfaceContainerHighest: p.surface2,
    outline: p.fg3,
    outlineVariant: p.hair,
  );
  final base = ThemeData(colorScheme: scheme, fontFamily: fontArchivo, useMaterial3: true);
  // Keyboard focus as on the Lite app (`:focus-visible { outline: 2px solid var(--focus) }`): a
  // 2 px ring in the focus blue on icon buttons (chips: [chipFocusRing]), a stronger focus tint
  // on the rest (rows, switches, radios, the slider). Material's default is a faint grey layer.
  final ring = BorderSide(color: p.focus, width: 2);
  final focusTint = p.focus.withValues(alpha: 0.24);
  WidgetStateProperty<Color?> focusOverlay() =>
      WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.focused) ? focusTint : null);
  return base.copyWith(
    extensions: [p],
    focusColor: focusTint,
    textTheme: base.textTheme.apply(bodyColor: p.fg, displayColor: p.fg),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        side: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.focused) ? ring : null),
      ),
    ),
    switchTheme: SwitchThemeData(overlayColor: focusOverlay()),
    radioTheme: RadioThemeData(overlayColor: focusOverlay()),
    sliderTheme: SliderThemeData(overlayColor: focusTint),
  );
}

/// The keyboard focus ring of a chip (as [noordaTheme]'s on icon buttons), set on each chip:
/// Flutter cannot interpolate a chip theme border that is only there when focused.
WidgetStateBorderSide chipFocusRing(BuildContext context) {
  final p = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
  return WidgetStateBorderSide.resolveWith(
    (states) => states.contains(WidgetState.focused) ? BorderSide(color: p.focus, width: 2) : null,
  );
}

/// `#RRGGBB` for map styles and GeoJSON.
String cssHex(Color color) => '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// WCAG relative luminance.
double relativeLuminance(Color color) {
  double channel(double c) => c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(color.r) + 0.7152 * channel(color.g) + 0.0722 * channel(color.b);
}

/// WCAG contrast ratio (1–21).
double contrastRatio(Color a, Color b) {
  final la = relativeLuminance(a);
  final lb = relativeLuminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// Badge text on a line colour: white when it meets WCAG AA, otherwise dark (yellow M3), as in
/// the Lite app (`prefersDarkText`).
Color badgeTextOn(Color background) =>
    contrastRatio(background, const Color(0xFFFFFFFF)) >= 4.5 ? const Color(0xFFFFFFFF) : const Color(0xFF111418);
