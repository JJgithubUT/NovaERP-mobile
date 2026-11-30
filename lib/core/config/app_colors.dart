import 'package:flutter/material.dart';

class AppColors {
  // ===========================
  // Colores principales
  // ===========================

  /// Guinda principal
  static const Color primary = Color(0xFF73030D);

  /// Guinda claro / Hover
  static const Color primaryLight = Color(0xFF9E1A22);

  /// Fondo principal
  static const Color background = Color(0xFFF2F2F2);

  /// Negro principal
  static const Color black = Color(0xFF0D0D0D);

  /// Gris
  static const Color grey = Color(0xFFAFAFAF);

  /// Gris oscuro para texto secundario sobre fondo claro: `grey` (#AFAFAF)
  /// no llega al contraste minimo de lectura (4.5:1) sobre blanco; este si
  /// (5.3:1). Lo usan las pantallas de inventario.
  static const Color textSecondary = Color(0xFF6B6B6B);

  /// Blanco
  static const Color white = Colors.white;

  // ===========================
  // Estados
  // ===========================

  static const Color success = Colors.green;
  static const Color warning = Colors.orange;
  static const Color error = Colors.red;

  // ===========================
  // Textos
  // ===========================

  static const Color title = black;
  static const Color subtitle = grey;

  // ===========================
  // Botones
  // ===========================

  static const Color button = primary;
  static const Color buttonHover = primaryLight;
}
