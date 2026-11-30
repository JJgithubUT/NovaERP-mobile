import 'package:flutter/services.dart';

/// Validaciones de captura que reflejan las reglas del backend de inventario
/// (middleware de entrada + servicios), para que el usuario vea el error junto
/// al campo y no despues de un viaje al servidor.
///
/// El backend acepta un numero como cadena que cumpla `^-?\d+(\.\d+)?$`: sin
/// exponente, sin coma, sin ".5" ni "5.". Los topes de digitos son 9 enteros y
/// 3 decimales para cantidades y stock minimo, y 10 enteros y 4 decimales para
/// costos y precios.
class Validadores {
  static final RegExp _numero = RegExp(r'^-?\d+(\.\d+)?$');
  static final RegExp _soloCeros = RegExp(r'^0*(\.0*)?$');

  /// Valida un numero decimal capturado como texto. Devuelve el mensaje de
  /// error o null si es correcto.
  ///
  /// [mensajeVacio] es lo que se muestra si es [obligatorio] y no hay nada, y
  /// [mensajeCero] si el valor es cero y [permitirCero] es false. Por defecto
  /// los negativos se rechazan; [permitirNegativo] es para el ajuste, cuya
  /// cantidad lleva signo.
  static String? decimal(
    String? valor, {
    bool obligatorio = true,
    String mensajeVacio = 'Campo obligatorio',
    String mensajeCero = 'Debe ser mayor que cero',
    int enteros = 9,
    int decimales = 3,
    bool permitirNegativo = false,
    bool permitirCero = true,
  }) {
    final texto = valor?.trim() ?? '';
    if (texto.isEmpty) return obligatorio ? mensajeVacio : null;

    if (!_numero.hasMatch(texto)) {
      return 'Ingrese un número válido (con punto decimal)';
    }

    final negativo = texto.startsWith('-');
    if (negativo && !permitirNegativo) return 'No puede ser negativo';

    final sinSigno = negativo ? texto.substring(1) : texto;
    final partes = sinSigno.split('.');
    final parteEntera = partes.first.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    // Los ceros finales no cuentan como decimales (el backend los descarta antes
    // de contar: "10.0000" es valido para una cantidad de 3 decimales).
    final parteDecimal = partes.length > 1
        ? partes[1].replaceFirst(RegExp(r'0+$'), '')
        : '';

    if (parteEntera.length > enteros) {
      return 'Máximo $enteros dígitos enteros';
    }
    if (parteDecimal.length > decimales) {
      return decimales == 0
          ? 'No admite decimales'
          : 'Máximo $decimales decimales';
    }

    if (!permitirCero && _soloCeros.hasMatch(sinSigno)) return mensajeCero;
    return null;
  }

  /// Cantidad de una operacion de stock: mayor que cero, 9 enteros y 3
  /// decimales.
  static String? cantidadPositiva(String? valor) =>
      decimal(valor, mensajeVacio: 'Ingrese la cantidad', permitirCero: false);

  /// Texto con largo maximo; obligatorio salvo que se diga lo contrario.
  static String? texto(
    String? valor, {
    required String mensajeVacio,
    int? max,
    bool obligatorio = true,
  }) {
    final t = valor?.trim() ?? '';
    if (t.isEmpty) return obligatorio ? mensajeVacio : null;
    if (max != null && t.length > max) return 'Máximo $max caracteres';
    return null;
  }

  /// Formateadores de teclado para un campo decimal: cambia la coma por punto
  /// (teclados en español) y deja pasar solo digitos, punto y, si se pide,
  /// el signo menos.
  static List<TextInputFormatter> formateadoresDecimal({
    bool permitirNegativo = false,
  }) => [
    TextInputFormatter.withFunction(
      (anterior, nuevo) =>
          nuevo.copyWith(text: nuevo.text.replaceAll(',', '.')),
    ),
    FilteringTextInputFormatter.allow(
      permitirNegativo ? RegExp(r'[0-9.\-]') : RegExp(r'[0-9.]'),
    ),
  ];
}
