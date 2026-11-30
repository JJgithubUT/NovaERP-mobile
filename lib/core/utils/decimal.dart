/// Decimal exacto (entero grande + escala) para sumar, restar y comparar
/// cantidades e importes sin los errores de redondeo de `double`.
///
/// El backend entrega los decimales como cadena ("35.000", "137.5000" y, en la
/// valuacion, hasta "4812.5000000"; el cero llega como "0E-7"). Esta clase los
/// lee tal cual, incluida la notacion cientifica, y solo se convierte a texto
/// al mostrarlos (ver `Formato`).
///
/// Uso tipico: el total de la valuacion, el stock consolidado de un producto y
/// el saldo corrido del kardex.
class Decimal implements Comparable<Decimal> {
  const Decimal._(this._unidades, this._escala);

  /// Valor sin la coma: 12.34 = 1234 con escala 2.
  final BigInt _unidades;
  final int _escala;

  static final Decimal cero = Decimal._(BigInt.zero, 0);

  static final RegExp _formato = RegExp(
    r'^([+-]?)(\d+)(?:\.(\d+))?(?:[eE]([+-]?\d+))?$',
  );

  /// Lee un decimal. Devuelve null si el texto no lo es (vacio, "abc", "1,5").
  static Decimal? tryParse(String? texto) {
    if (texto == null) return null;
    final m = _formato.firstMatch(texto.trim());
    if (m == null) return null;

    final signo = m.group(1) == '-' ? -1 : 1;
    final enteros = m.group(2)!;
    final fraccion = m.group(3) ?? '';
    final exponente = int.tryParse(m.group(4) ?? '0');
    if (exponente == null || exponente.abs() > 1000) return null;

    var unidades = BigInt.parse('$enteros$fraccion');
    var escala = fraccion.length - exponente;
    if (escala < 0) {
      // 1.5E3: no hay decimales, se multiplica.
      unidades *= BigInt.from(10).pow(-escala);
      escala = 0;
    }
    return Decimal._(signo < 0 ? -unidades : unidades, escala);
  }

  /// Como [tryParse], pero lanza FormatException si el texto no es decimal.
  factory Decimal.parse(String texto) =>
      tryParse(texto) ?? (throw FormatException('Decimal no valido', texto));

  /// Entero JS-seguro convertido a Decimal (para contadores).
  factory Decimal.deEntero(int valor) => Decimal._(BigInt.from(valor), 0);

  bool get esCero => _unidades == BigInt.zero;
  bool get esNegativo => _unidades.isNegative;
  bool get esPositivo => !esNegativo && !esCero;

  Decimal abs() => esNegativo ? -this : this;

  Decimal operator -() => Decimal._(-_unidades, _escala);

  Decimal operator +(Decimal otro) {
    final escala = _escala > otro._escala ? _escala : otro._escala;
    return Decimal._(_a(escala) + otro._a(escala), escala);
  }

  Decimal operator -(Decimal otro) => this + (-otro);

  Decimal operator *(Decimal otro) =>
      Decimal._(_unidades * otro._unidades, _escala + otro._escala);

  bool operator <(Decimal otro) => compareTo(otro) < 0;
  bool operator <=(Decimal otro) => compareTo(otro) <= 0;
  bool operator >(Decimal otro) => compareTo(otro) > 0;
  bool operator >=(Decimal otro) => compareTo(otro) >= 0;

  /// Unidades expresadas con [escala] decimales (solo para escalas >= la propia).
  BigInt _a(int escala) => _unidades * BigInt.from(10).pow(escala - _escala);

  @override
  int compareTo(Decimal otro) {
    final escala = _escala > otro._escala ? _escala : otro._escala;
    return _a(escala).compareTo(otro._a(escala));
  }

  @override
  bool operator ==(Object other) => other is Decimal && compareTo(other) == 0;

  @override
  int get hashCode {
    // Dos escrituras del mismo numero ("1.50" y "1.5") deben dar el mismo hash.
    var u = _unidades;
    var e = _escala;
    final diez = BigInt.from(10);
    while (e > 0 && u % diez == BigInt.zero) {
      u ~/= diez;
      e--;
    }
    return Object.hash(u, e);
  }

  /// Texto con exactamente [decimales] decimales, redondeando medio hacia
  /// arriba (en valor absoluto). Nunca devuelve "-0.00".
  String toStringAsFixed(int decimales) {
    BigInt u;
    if (decimales >= _escala) {
      u = _unidades * BigInt.from(10).pow(decimales - _escala);
    } else {
      final factor = BigInt.from(10).pow(_escala - decimales);
      final absoluto = _unidades.abs();
      var cociente = absoluto ~/ factor;
      if ((absoluto % factor) * BigInt.two >= factor) cociente += BigInt.one;
      u = _unidades.isNegative ? -cociente : cociente;
    }

    final negativo = u.isNegative && u != BigInt.zero;
    var digitos = u.abs().toString();
    if (decimales == 0) return '${negativo ? '-' : ''}$digitos';

    digitos = digitos.padLeft(decimales + 1, '0');
    final enteros = digitos.substring(0, digitos.length - decimales);
    final fraccion = digitos.substring(digitos.length - decimales);
    return '${negativo ? '-' : ''}$enteros.$fraccion';
  }

  /// Representacion decimal plana, sin notacion cientifica ("0E-7" -> "0.0000000").
  @override
  String toString() => toStringAsFixed(_escala);

  /// Para mostrar o graficar; no usar para sumar.
  double toDouble() => double.parse(toString());
}
