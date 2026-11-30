import 'package:flutter_test/flutter_test.dart';
import 'package:novaerpmobile/core/utils/decimal.dart';
import 'package:novaerpmobile/core/utils/formato.dart';

/// `Decimal` y `Formato`: la aritmetica exacta y el formato de las cantidades
/// e importes que entrega el backend (siempre como cadena).
void main() {
  group('Decimal.tryParse', () {
    test('lee enteros, decimales y la notacion cientifica del backend', () {
      expect(Decimal.tryParse('35.000'), Decimal.parse('35'));
      expect(Decimal.tryParse('-3.5'), Decimal.parse('-3.50'));
      expect(Decimal.tryParse('0E-7')!.esCero, isTrue);
      expect(Decimal.tryParse('1E-7'), Decimal.parse('0.0000001'));
      expect(Decimal.tryParse('1.5e3'), Decimal.parse('1500'));
      expect(Decimal.tryParse(' 12 '), Decimal.parse('12'));
    });

    test('rechaza lo que no es un decimal', () {
      for (final texto in ['', 'abc', '1,5', '.5', '5.', '--1', '1e', null]) {
        expect(Decimal.tryParse(texto), isNull, reason: '$texto');
      }
      expect(() => Decimal.parse('x'), throwsFormatException);
    });
  });

  group('aritmetica exacta', () {
    test('0.1 + 0.2 es exactamente 0.3 (con double no lo es)', () {
      expect(Decimal.parse('0.1') + Decimal.parse('0.2'), Decimal.parse('0.3'));
      expect(0.1 + 0.2 == 0.3, isFalse);
    });

    test('suma, resta y multiplicacion alinean las escalas', () {
      expect(Decimal.parse('1.5') + Decimal.parse('2.25'), Decimal.parse('3.75'));
      expect(Decimal.parse('10') - Decimal.parse('0.001'), Decimal.parse('9.999'));
      // cantidad x costo de referencia = valor total (3 + 4 decimales).
      expect(
        Decimal.parse('35.000') * Decimal.parse('137.5000'),
        Decimal.parse('4812.5'),
      );
      expect((-Decimal.parse('2')).esNegativo, isTrue);
    });

    test('compara por valor, no por escritura', () {
      expect(Decimal.parse('1.50') == Decimal.parse('1.5'), isTrue);
      expect(
        Decimal.parse('1.50').hashCode,
        Decimal.parse('1.5').hashCode,
      );
      expect(Decimal.parse('2') > Decimal.parse('1.999'), isTrue);
      expect(Decimal.parse('-1') < Decimal.cero, isTrue);
      expect(Decimal.parse('3') >= Decimal.parse('3.000'), isTrue);
    });

    test('sumar muchos valores no acumula error', () {
      var total = Decimal.cero;
      for (var i = 0; i < 1000; i++) {
        total += Decimal.parse('0.1');
      }
      expect(total, Decimal.parse('100'));
    });
  });

  group('toStringAsFixed', () {
    test('rellena y redondea medio hacia arriba', () {
      expect(Decimal.parse('2').toStringAsFixed(2), '2.00');
      expect(Decimal.parse('12.345').toStringAsFixed(2), '12.35');
      expect(Decimal.parse('12.3449').toStringAsFixed(2), '12.34');
      expect(Decimal.parse('-12.345').toStringAsFixed(2), '-12.35');
      expect(Decimal.parse('9.999').toStringAsFixed(0), '10');
    });

    test('nunca devuelve "-0.00"', () {
      expect(Decimal.parse('-0.004').toStringAsFixed(2), '0.00');
      expect(Decimal.parse('0E-7').toString(), '0.0000000');
    });
  });

  group('Formato', () {
    test('cantidad quita los ceros de relleno y agrupa los miles', () {
      expect(Formato.cantidad('10.000'), '10');
      expect(Formato.cantidad('2.500'), '2.5');
      expect(Formato.cantidad('1234567.5'), '1,234,567.5');
      expect(Formato.cantidad('100.000'), '100');
      expect(Formato.cantidad('0.0004'), '0');
      expect(Formato.cantidad('0E-7'), '0');
      expect(Formato.cantidad('-3.000'), '-3');
    });

    test('cantidad sin valor muestra una raya, no una cadena vacia', () {
      expect(Formato.cantidad(null), '—');
      expect(Formato.cantidad(''), '—');
    });

    test('moneda lleva dos decimales y el signo antes del simbolo', () {
      expect(Formato.moneda('137.5000'), r'$137.50');
      expect(Formato.moneda('2325139.0000000'), r'$2,325,139.00');
      expect(Formato.moneda('12.3456'), r'$12.35');
      expect(Formato.moneda('0E-7'), r'$0.00');
      expect(Formato.moneda('-5'), r'-$5.00');
      expect(Formato.moneda(null), '—');
    });

    test('dia da la fecha de calendario sin convertir de zona', () {
      expect(Formato.dia(DateTime(2026, 11, 3)), '03/11/2026');
      expect(Formato.dia(null), '—');
    });
  });
}
