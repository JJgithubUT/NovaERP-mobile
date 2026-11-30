import 'package:flutter_test/flutter_test.dart';
import 'package:novaerpmobile/core/utils/decimal.dart';
import 'package:novaerpmobile/models/inventario.dart';
import 'package:novaerpmobile/screens/inventory/widgets/kardex_saldos.dart';

/// HU66 (criterio 3): saldo resultante de cada movimiento del kardex.
///
/// El backend no lo entrega: se calcula en el cliente como saldo corrido por
/// par (sku, almacen). Logica pura, sin red ni widgets.

final _base = DateTime.utc(2026, 11, 16, 5, 40);

MovimientoKardex _mov(
  int? id,
  String tipo,
  String cantidad, {
  String sku = 'PRD-0030',
  String almacen = 'Almacén Oaxaca',
  DateTime? en,
  bool sinFecha = false,
}) => MovimientoKardex(
  movimientoId: id,
  sku: sku,
  producto: 'Producto $sku',
  almacen: almacen,
  tipo: tipo,
  cantidad: cantidad,
  // Por defecto, un minuto por id: el orden cronologico es el del id.
  ocurridoEn: sinFecha ? null : (en ?? _base.add(Duration(minutes: id ?? 0))),
);

/// Los 9 movimientos REALES de PRD-0030 en Almacen Oaxaca (base de desarrollo,
/// backend.md 6.7): ids, tipos y cantidades son los de la base; las horas son
/// representativas (solo importa su orden).
List<MovimientoKardex> _prd0030Oaxaca() => [
  _mov(165, 'entrada', '50.000'),
  _mov(166, 'salida', '5.000'),
  _mov(167, 'ajuste_positivo', '10.000'),
  _mov(168, 'ajuste_negativo', '3.000'),
  _mov(169, 'transferencia_salida', '5.000'),
  _mov(171, 'entrada', '6.000'),
  _mov(172, 'entrada', '4.000'),
  _mov(173, 'salida', '5.000'),
  _mov(174, 'entrada', '5.000'),
];

const _saldosReales = {
  165: '50',
  166: '45',
  167: '55',
  168: '52',
  169: '47',
  171: '53',
  172: '57',
  173: '52',
  174: '57',
};

void _esperarSaldos(Map<int, Decimal> saldos, Map<int, String> esperados) {
  expect(saldos.keys.toSet(), esperados.keys.toSet());
  esperados.forEach((id, texto) {
    expect(
      saldos[id],
      Decimal.parse(texto),
      reason: 'saldo del movimiento $id',
    );
  });
}

void main() {
  group('calcularSaldos', () {
    test('PRD-0030 en Almacén Oaxaca: los 9 saldos reales de la base', () {
      // El backend entrega lo mas reciente primero: asi se prueba.
      final historial = _prd0030Oaxaca().reversed.toList();

      final saldos = calcularSaldos(historial);

      _esperarSaldos(saldos, _saldosReales);
      // El ultimo saldo coincide con la existencia fisica actual (57.000).
      expect(saldos[174], Decimal.parse('57.000'));
    });

    test('el resultado no depende del orden en que llega el historial', () {
      final ordenado = calcularSaldos(_prd0030Oaxaca());
      // Mezcla determinista: pares primero, impares despues, en reversa.
      final base = _prd0030Oaxaca();
      final mezclado = [
        for (var i = 0; i < base.length; i += 2) base[i],
        for (var i = 1; i < base.length; i += 2) base[i],
      ].reversed.toList();

      final saldos = calcularSaldos(mezclado);

      expect(saldos.keys.toSet(), ordenado.keys.toSet());
      for (final id in ordenado.keys) {
        expect(saldos[id], ordenado[id], reason: 'movimiento $id');
      }
    });

    test(
      'cada par (sku, almacen) lleva su propio saldo, aunque se mezclen',
      () {
        // PRD-0030: la transferencia 169 (salida de Oaxaca) tiene su entrada
        // (170) en Almacen Tampico, que ahi es el primer movimiento del par.
        final historial = [
          ..._prd0030Oaxaca(),
          _mov(
            170,
            'transferencia_entrada',
            '5.000',
            almacen: 'Almacén Tampico',
          ),
          _mov(120, 'entrada', '35.000', sku: 'EJ-001', almacen: 'Ejemplo Sur'),
          _mov(125, 'salida', '2.500', sku: 'EJ-001', almacen: 'Ejemplo Sur'),
          // Mismo producto en otro almacen y otro producto en Oaxaca: no se
          // suman entre si.
          _mov(
            126,
            'entrada',
            '7.000',
            sku: 'EJ-001',
            almacen: 'Almacén Oaxaca',
          ),
        ];
        // Como los entrega el backend: lo mas reciente primero.
        historial.sort((a, b) => b.movimientoId!.compareTo(a.movimientoId!));

        final saldos = calcularSaldos(historial);

        _esperarSaldos(saldos, {
          ..._saldosReales,
          170: '5',
          120: '35',
          125: '32.5',
          126: '7',
        });
      },
    );

    test('los movimientos del mismo instante se ordenan por id', () {
      // Una transferencia o una carga inicial registran varias filas en el
      // mismo instante: sin desempatar por id, la salida 5 quedaria antes de
      // la entrada 4 y el saldo intermedio saldria en negativo.
      final instante = DateTime.utc(2026, 11, 16, 16, 26, 3, 823);
      final historial = [
        _mov(5, 'salida', '3.000', en: instante),
        _mov(4, 'entrada', '3.000', en: instante),
        _mov(6, 'entrada', '1.000', en: instante),
      ];

      final saldos = calcularSaldos(historial);

      _esperarSaldos(saldos, {4: '3', 5: '0', 6: '1'});
    });

    test(
      'el instante manda sobre el id (un id mayor puede ser mas antiguo)',
      () {
        final historial = [
          _mov(10, 'entrada', '8.000', en: DateTime.utc(2026, 11, 16, 12)),
          _mov(11, 'entrada', '2.000', en: DateTime.utc(2026, 11, 16, 9)),
          _mov(12, 'salida', '1.000', en: DateTime.utc(2026, 11, 16, 15)),
        ];

        final saldos = calcularSaldos(historial);

        // Orden real: 11 (09:00), 10 (12:00), 12 (15:00).
        _esperarSaldos(saldos, {11: '2', 10: '10', 12: '9'});
      },
    );

    test('un historial vacio no tiene saldos', () {
      expect(calcularSaldos(const []), isEmpty);
    });

    test('suma exacta con decimales (nada de 0.30000000000000004)', () {
      final saldos = calcularSaldos([
        _mov(1, 'entrada', '0.100'),
        _mov(2, 'entrada', '0.200'),
        _mov(3, 'entrada', '1.001'),
        _mov(4, 'salida', '0.301'),
      ]);

      expect(saldos[2], Decimal.parse('0.3'));
      expect(saldos[2].toString(), '0.300');
      _esperarSaldos(saldos, {1: '0.1', 2: '0.3', 3: '1.301', 4: '1'});
      expect(saldos[4].toString(), '1.000');
    });

    test('una fila repetida (mismo id) cuenta una sola vez', () {
      // Paginar mientras alguien registra un movimiento desplaza las filas y
      // puede traer la misma dos veces.
      final entrada = _mov(1, 'entrada', '10.000');
      final salida = _mov(2, 'salida', '4.000');

      final saldos = calcularSaldos([entrada, salida, salida, entrada]);

      _esperarSaldos(saldos, {1: '10', 2: '6'});
    });

    test('una fila sin id suma al saldo pero no aparece en el resultado', () {
      final saldos = calcularSaldos([
        _mov(1, 'entrada', '10.000'),
        _mov(
          null,
          'salida',
          '3.000',
          en: _base.add(const Duration(minutes: 2)),
        ),
        _mov(3, 'entrada', '1.000'),
      ]);

      _esperarSaldos(saldos, {1: '10', 3: '8'});
    });

    test('el tipo decide el signo: ajustes y transferencias incluidos', () {
      final saldos = calcularSaldos([
        _mov(1, 'entrada', '20.000'),
        _mov(2, 'ajuste_negativo', '2.000'),
        _mov(3, 'transferencia_salida', '3.000'),
        _mov(4, 'ajuste_positivo', '1.000'),
        _mov(5, 'transferencia_entrada', '4.000'),
        _mov(6, 'salida', '5.000'),
      ]);

      _esperarSaldos(saldos, {
        1: '20',
        2: '18',
        3: '15',
        4: '16',
        5: '20',
        6: '15',
      });
    });

    test(
      'un historial inconsistente conserva el saldo negativo, sin ocultarlo',
      () {
        final saldos = calcularSaldos([
          _mov(1, 'entrada', '2.000'),
          _mov(2, 'salida', '5.000'),
        ]);

        expect(saldos[2], Decimal.parse('-3'));
        expect(saldos[2]!.esNegativo, isTrue);
      },
    );

    test('sin fecha cuenta como lo mas antiguo y no revienta', () {
      final saldos = calcularSaldos([
        _mov(2, 'salida', '1.000'),
        _mov(1, 'entrada', '4.000', sinFecha: true),
      ]);

      _esperarSaldos(saldos, {1: '4', 2: '3'});
    });

    test(
      'lo que no se puede ordenar va primero, llegue en el orden que llegue',
      () {
        final instante = DateTime.utc(2026, 11, 16, 8);

        // Sin fecha frente a con fecha, en los dos ordenes de llegada.
        for (final alReves in [false, true]) {
          final sinFecha = _mov(1, 'entrada', '4.000', sinFecha: true);
          final conFecha = _mov(2, 'salida', '1.000');
          final saldos = calcularSaldos(
            alReves ? [conFecha, sinFecha] : [sinFecha, conFecha],
          );
          _esperarSaldos(saldos, {1: '4', 2: '3'});
        }

        // Sin id frente a con id en el mismo instante, en los dos ordenes: la que
        // no tiene id cuenta como la mas antigua (no hay con que desempatar).
        for (final alReves in [false, true]) {
          final sinId = _mov(null, 'entrada', '4.000', en: instante);
          final conId = _mov(7, 'salida', '1.000', en: instante);
          final saldos = calcularSaldos(
            alReves ? [conId, sinId] : [sinId, conId],
          );
          _esperarSaldos(saldos, {7: '3'});
        }
      },
    );

    test('no modifica el historial recibido', () {
      final historial = _prd0030Oaxaca().reversed.toList();
      final ids = historial.map((m) => m.movimientoId).toList();

      calcularSaldos(historial);

      expect(historial.map((m) => m.movimientoId).toList(), ids);
    });
  });

  group('sinRepetidos', () {
    List<int?> ids(List<MovimientoKardex> filas) =>
        filas.map((f) => f.movimientoId).toList();

    test('quita las repetidas conservando el orden y la primera aparicion', () {
      final a = _mov(1, 'entrada', '1.000');
      final b = _mov(2, 'entrada', '2.000');
      final c = _mov(3, 'salida', '3.000');

      // Como llega al paginar mientras alguien registra un movimiento: la
      // ultima fila de una pagina vuelve a ser la primera de la siguiente.
      final filas = sinRepetidos([c, b, b, a, c]);

      expect(ids(filas), [3, 2, 1]);
      expect(identical(filas[0], c), isTrue);
    });

    test('sin repetidas devuelve lo mismo, y sin filas una lista vacia', () {
      final historial = _prd0030Oaxaca();

      expect(ids(sinRepetidos(historial)), ids(historial));
      expect(sinRepetidos(const []), isEmpty);
    });

    test('las filas sin id se conservan todas', () {
      final filas = sinRepetidos([
        _mov(null, 'entrada', '1.000'),
        _mov(null, 'entrada', '1.000'),
        _mov(5, 'salida', '1.000'),
        _mov(5, 'salida', '1.000'),
      ]);

      expect(ids(filas), [null, null, 5]);
    });

    test('no modifica la lista recibida', () {
      final entrada = [
        _mov(1, 'entrada', '1.000'),
        _mov(1, 'entrada', '1.000'),
      ];

      sinRepetidos(entrada);

      expect(entrada, hasLength(2));
    });
  });

  group('saldosCubren', () {
    test('es true si todas las filas con id tienen saldo', () {
      final historial = _prd0030Oaxaca();
      final saldos = calcularSaldos(historial);

      expect(saldosCubren(saldos, historial), isTrue);
      expect(saldosCubren(saldos, historial.take(3)), isTrue);
      expect(saldosCubren(saldos, const []), isTrue);
    });

    test('es false si un movimiento es posterior al calculo', () {
      final saldos = calcularSaldos(_prd0030Oaxaca());
      final nuevo = _mov(175, 'entrada', '1.000');

      expect(saldosCubren(saldos, [nuevo]), isFalse);
      expect(saldosCubren(saldos, [..._prd0030Oaxaca(), nuevo]), isFalse);
    });

    test('una fila sin id no cuenta como faltante', () {
      expect(saldosCubren(const {}, [_mov(null, 'entrada', '1.000')]), isTrue);
    });
  });
}
