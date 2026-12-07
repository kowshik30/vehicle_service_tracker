import 'package:flutter/material.dart';

/// Shared visual language for the garage, record forms, and report controls.
abstract final class GarageTheme {
  static ThemeData build(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final scheme =
        ColorScheme.fromSeed(
          seedColor: const Color(0xFF3268EF),
          brightness: brightness,
        ).copyWith(
          primary: Color(dark ? 0xFF98B7FF : 0xFF2859D6),
          onPrimary: Color(dark ? 0xFF08235F : 0xFFFFFFFF),
          primaryContainer: Color(dark ? 0xFF1C335D : 0xFFEAF0FF),
          onPrimaryContainer: Color(dark ? 0xFFDCE7FF : 0xFF16366D),
          secondary: Color(dark ? 0xFFB7C7E5 : 0xFF475D7E),
          onSecondary: Color(dark ? 0xFF172C48 : 0xFFFFFFFF),
          secondaryContainer: Color(dark ? 0xFF27364D : 0xFFE8EDF5),
          onSecondaryContainer: Color(dark ? 0xFFDFE7F5 : 0xFF233650),
          surface: Color(dark ? 0xFF0D1420 : 0xFFF4F6FA),
          onSurface: Color(dark ? 0xFFE8EDF6 : 0xFF17243A),
          onSurfaceVariant: Color(dark ? 0xFFA6B3C8 : 0xFF56657A),
          surfaceContainerLowest: Color(dark ? 0xFF090F18 : 0xFFFFFFFF),
          surfaceContainerLow: Color(dark ? 0xFF162131 : 0xFFFFFFFF),
          surfaceContainer: Color(dark ? 0xFF1B283B : 0xFFEDF1F7),
          surfaceContainerHigh: Color(dark ? 0xFF223149 : 0xFFE6ECF4),
          surfaceContainerHighest: Color(dark ? 0xFF2B3B52 : 0xFFDFE6F0),
          outline: Color(dark ? 0xFF718198 : 0xFF738198),
          outlineVariant: Color(dark ? 0xFF2D3C52 : 0xFFD9E1ED),
          error: Color(dark ? 0xFFFFB4AE : 0xFFB42332),
          onError: Color(dark ? 0xFF5D1420 : 0xFFFFFFFF),
          errorContainer: Color(dark ? 0xFF48212A : 0xFFFDECEE),
          onErrorContainer: Color(dark ? 0xFFFFDAD6 : 0xFF7C1726),
          surfaceTint: Colors.transparent,
          inverseSurface: Color(dark ? 0xFFE8EDF6 : 0xFF17243A),
          onInverseSurface: Color(dark ? 0xFF17243A : 0xFFF4F6FA),
          inversePrimary: Color(dark ? 0xFF2859D6 : 0xFF98B7FF),
        );
    final base = ThemeData(useMaterial3: true, colorScheme: scheme);
    final rounded = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: scheme.outlineVariant.withValues(alpha: .65)),
    );
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: scheme.outlineVariant),
    );
    final textTheme = base.textTheme.copyWith(
      headlineMedium: base.textTheme.headlineMedium?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -.8,
        height: 1.2,
      ),
      titleLarge: base.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -.35,
      ),
      titleMedium: base.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
      ),
      bodyMedium: base.textTheme.bodyMedium?.copyWith(height: 1.5),
      labelMedium: base.textTheme.labelMedium?.copyWith(
        color: scheme.onSurfaceVariant,
      ),
    );
    return base.copyWith(
      scaffoldBackgroundColor: scheme.surface,
      textTheme: textTheme,
      extensions: [
        GarageStatus(
          success: Color(dark ? 0xFF79D9B3 : 0xFF137553),
          warning: Color(dark ? 0xFFF1C16D : 0xFF8A5700),
        ),
      ],
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: textTheme.titleLarge,
        iconTheme: IconThemeData(color: scheme.onSurfaceVariant),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        margin: const EdgeInsets.symmetric(vertical: 6),
        shape: rounded,
        clipBehavior: Clip.antiAlias,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.primaryContainer,
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => textTheme.labelMedium?.copyWith(
            color: states.contains(WidgetState.selected)
                ? scheme.primary
                : scheme.onSurfaceVariant,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? scheme.primary
                : scheme.onSurfaceVariant,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLow,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 17,
        ),
        border: inputBorder,
        enabledBorder: inputBorder,
        focusedBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
        errorBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: scheme.error),
        ),
        focusedErrorBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: scheme.error, width: 2),
        ),
        labelStyle: TextStyle(color: scheme.onSurfaceVariant),
        hintStyle: TextStyle(color: scheme.onSurfaceVariant),
        helperStyle: TextStyle(color: scheme.onSurfaceVariant),
        prefixIconColor: scheme.onSurfaceVariant,
        suffixIconColor: scheme.onSurfaceVariant,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            letterSpacing: .1,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: scheme.primary,
          side: BorderSide(color: scheme.outline),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: scheme.surfaceContainerLow,
        selectedColor: scheme.primaryContainer,
        labelStyle: TextStyle(
          color: scheme.onSurface,
          fontWeight: FontWeight.w500,
        ),
        iconTheme: IconThemeData(color: scheme.primary, size: 18),
        side: BorderSide(color: scheme.outlineVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: scheme.primary,
        unselectedLabelColor: scheme.onSurfaceVariant,
        indicatorColor: scheme.primary,
        dividerColor: scheme.outlineVariant,
        labelStyle: const TextStyle(fontWeight: FontWeight.w700),
        unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: scheme.onSurfaceVariant,
        textColor: scheme.onSurface,
        subtitleTextStyle: textTheme.bodyMedium?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: rounded,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: scheme.outline,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: TextStyle(color: scheme.onInverseSurface),
        actionTextColor: scheme.inversePrimary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}

@immutable
class GarageStatus extends ThemeExtension<GarageStatus> {
  const GarageStatus({required this.success, required this.warning});
  final Color success, warning;
  @override
  GarageStatus copyWith({Color? success, Color? warning}) => GarageStatus(
    success: success ?? this.success,
    warning: warning ?? this.warning,
  );
  @override
  GarageStatus lerp(GarageStatus? other, double t) => other == null
      ? this
      : GarageStatus(
          success: Color.lerp(success, other.success, t)!,
          warning: Color.lerp(warning, other.warning, t)!,
        );
}
