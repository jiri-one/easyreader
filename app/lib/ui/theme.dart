import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const systemBars = SystemUiOverlayStyle(
  statusBarColor: Colors.white,
  statusBarIconBrightness: Brightness.dark,
  systemNavigationBarColor: Colors.white,
  systemNavigationBarIconBrightness: Brightness.dark,
  systemNavigationBarContrastEnforced: false,
);

ThemeData einkTheme() {
  const scheme = ColorScheme.light(
    primary: Colors.black,
    secondary: Colors.black,
    error: Colors.black,
    surface: Colors.white,
    onSurface: Colors.black,
    onSurfaceVariant: Colors.black,
    outline: Colors.black,
    surfaceTint: Colors.transparent,
    shadow: Colors.transparent,
  );
  const button = ButtonStyle(
    animationDuration: Duration.zero,
    minimumSize: WidgetStatePropertyAll(Size(48, 48)),
    shape: WidgetStatePropertyAll(RoundedRectangleBorder()),
    overlayColor: WidgetStatePropertyAll(Colors.transparent),
    foregroundColor: WidgetStatePropertyAll(Colors.black),
    elevation: WidgetStatePropertyAll(0),
    splashFactory: NoSplash.splashFactory,
  );
  const body = TextStyle(fontSize: 17, height: 1.25, color: Colors.black);
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: Colors.white,
    canvasColor: Colors.white,
    visualDensity: VisualDensity.standard,
    splashFactory: NoSplash.splashFactory,
    splashColor: Colors.transparent,
    highlightColor: Colors.transparent,
    hoverColor: Colors.transparent,
    shadowColor: Colors.transparent,
    iconTheme: const IconThemeData(color: Colors.black, size: 24),
    dividerTheme: const DividerThemeData(
      thickness: 1,
      space: 1,
      color: Colors.black,
    ),
    textTheme: const TextTheme(
      bodyMedium: body,
      bodyLarge: body,
      titleLarge: TextStyle(
        fontSize: 22,
        height: 1.2,
        fontWeight: FontWeight.w700,
      ),
      labelLarge: TextStyle(
        fontSize: 17,
        height: 1.25,
        fontWeight: FontWeight.w600,
      ),
    ),
    textButtonTheme: const TextButtonThemeData(style: button),
    iconButtonTheme: const IconButtonThemeData(style: button),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: button.copyWith(
        side: const WidgetStatePropertyAll(BorderSide(width: 1.5)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: button.copyWith(
        backgroundColor: const WidgetStatePropertyAll(Colors.black),
        foregroundColor: const WidgetStatePropertyAll(Colors.white),
      ),
    ),
  );
}

PageRouteBuilder<T> instantRoute<T>(WidgetBuilder builder) =>
    PageRouteBuilder<T>(
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (context, _, _) => builder(context),
    );
