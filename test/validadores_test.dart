import 'package:flutter_test/flutter_test.dart';
import 'package:novaerpmobile/core/utils/validadores.dart';

/// Las validaciones reflejan las del backend (`core/utils/entrada.py`): un
/// numero estricto `^-?\d+(\.\d+)?$` con tope de digitos enteros y decimales.
void main() {
  group('Validadores.decimal', () {
    test('acepta lo que el backend acepta', () {
      for (final v in ['0', '5', '12.5', '0.001', '999999999.999', ' 7 ']) {
        expect(Validadores.decimal(v), isNull, reason: v);
      }
    });

    test('rechaza lo que el backend rechaza con "numero valido"', () {
      for (final v in ['abc', '1e3', '1,5', '.5', '5.', '--1', '1 2']) {
        expect(Validadores.decimal(v), contains('número válido'), reason: v);
      }
    });

    test('obligatorio o no, segun se pida', () {
      expect(Validadores.decimal(''), 'Campo obligatorio');
      expect(Validadores.decimal(null, mensajeVacio: 'Falta'), 'Falta');
      expect(Validadores.decimal('', obligatorio: false), isNull);
    });

    test('negativos solo si se permiten', () {
      expect(Validadores.decimal('-1'), 'No puede ser negativo');
      expect(Validadores.decimal('-1', permitirNegativo: true), isNull);
    });

    test('el cero se rechaza cuando la cantidad debe ser positiva', () {
      expect(Validadores.cantidadPositiva('0'), 'Debe ser mayor que cero');
      expect(Validadores.cantidadPositiva('0.000'), 'Debe ser mayor que cero');
      expect(Validadores.cantidadPositiva('0.001'), isNull);
      expect(Validadores.cantidadPositiva(''), 'Ingrese la cantidad');
      // Ajuste: con signo y distinta de cero.
      expect(
        Validadores.decimal(
          '-0',
          permitirNegativo: true,
          permitirCero: false,
          mensajeCero: 'La cantidad no puede ser cero',
        ),
        'La cantidad no puede ser cero',
      );
    });

    test('topes de digitos: 9.3 para cantidades y 10.4 para dinero', () {
      expect(Validadores.decimal('1234567890'), 'Máximo 9 dígitos enteros');
      expect(Validadores.decimal('123456789'), isNull);
      expect(Validadores.decimal('1.2345'), 'Máximo 3 decimales');
      expect(
        Validadores.decimal('12345678901', enteros: 10, decimales: 4),
        'Máximo 10 dígitos enteros',
      );
      expect(
        Validadores.decimal('1234567890.1234', enteros: 10, decimales: 4),
        isNull,
      );
      expect(Validadores.decimal('1.5', decimales: 0), 'No admite decimales');
      // Los ceros a la izquierda no cuentan como digitos.
      expect(Validadores.decimal('000000000012'), isNull);
    });

    test(
      'los ceros finales no cuentan como decimales (igual que el backend)',
      () {
        // El backend descarta los ceros finales antes de contar los decimales:
        // "10.0000" es valido para una cantidad de 3 decimales.
        expect(Validadores.decimal('10.0000'), isNull);
        expect(Validadores.decimal('1.2500'), isNull);
        expect(
          Validadores.decimal('137.50000', enteros: 10, decimales: 4),
          isNull,
        );
        expect(Validadores.decimal('0.000'), isNull);
        // Un decimal significativo de mas sigue rechazado.
        expect(Validadores.decimal('1.2345'), 'Máximo 3 decimales');
        expect(Validadores.decimal('1.23450'), 'Máximo 3 decimales');
        expect(
          Validadores.decimal('1.23456', enteros: 10, decimales: 4),
          'Máximo 4 decimales',
        );
        // Sin decimales permitidos, ".0" tampoco cuenta.
        expect(Validadores.decimal('5.0', decimales: 0), isNull);
        expect(Validadores.decimal('5.1', decimales: 0), 'No admite decimales');
      },
    );
  });

  group('Validadores.texto', () {
    test('obligatorio y con largo maximo', () {
      expect(Validadores.texto('  ', mensajeVacio: 'Falta'), 'Falta');
      expect(
        Validadores.texto('abc', mensajeVacio: 'Falta', max: 2),
        'Máximo 2 caracteres',
      );
      expect(Validadores.texto('ab', mensajeVacio: 'Falta', max: 2), isNull);
      expect(
        Validadores.texto('', mensajeVacio: 'Falta', obligatorio: false),
        isNull,
      );
    });
  });

  group('formateadoresDecimal', () {
    String aplicar(String texto, {bool negativo = false}) {
      var valor = TextEditingValue.empty;
      for (final f in Validadores.formateadoresDecimal(
        permitirNegativo: negativo,
      )) {
        valor = f.formatEditUpdate(
          TextEditingValue.empty,
          TextEditingValue(text: valor.text.isEmpty ? texto : valor.text),
        );
      }
      return valor.text;
    }

    test('cambia la coma por punto y descarta letras', () {
      expect(aplicar('12,5'), '12.5');
      expect(aplicar('1a2b'), '12');
      expect(aplicar('-3'), '3');
      expect(aplicar('-3', negativo: true), '-3');
    });
  });
}
