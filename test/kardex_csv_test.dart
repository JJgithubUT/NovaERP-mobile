import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:novaerpmobile/core/utils/decimal.dart';
import 'package:novaerpmobile/models/inventario.dart';
import 'package:novaerpmobile/screens/inventory/widgets/kardex_csv.dart';

/// HU66 (criterio 1): exportacion del kardex a CSV.
///
/// Logica pura: el archivo se arma en el dispositivo (el backend no exporta el
/// kardex). Las horas de prueba son LOCALES (`DateTime(...)`) para que el
/// resultado no dependa de la zona del equipo que corre las pruebas.

const _encabezado =
    'Fecha,SKU,Producto,Almacén,Tipo,Cantidad,Saldo,Costo unitario,Origen,'
    'Referencia';

MovimientoKardex _fila({
  int? id = 169,
  String sku = 'PRD-0030',
  String producto = 'Manguera reforzada tipo 2',
  String almacen = 'Almacén Oaxaca',
  String tipo = 'transferencia_salida',
  String cantidad = '5.000',
  String? costo = '100.0000',
  String? refTipo = 'transferencia',
  String? refId = 'c524cb52-cae3-426c-b458-ee82f9c4626b',
  DateTime? en,
  bool sinFecha = false,
}) => MovimientoKardex(
  movimientoId: id,
  sku: sku,
  producto: producto,
  almacen: almacen,
  tipo: tipo,
  cantidad: cantidad,
  costoUnitario: costo,
  referenciaTipo: refTipo,
  referenciaId: refId,
  ocurridoEn: sinFecha ? null : (en ?? DateTime(2026, 11, 16, 5, 47, 5)),
);

/// Lector minimo de CSV (RFC 4180) para comprobar que lo escrito se puede leer
/// de vuelta tal cual: campos entre comillas, comillas duplicadas y saltos de
/// linea dentro de un campo.
List<List<String>> _leerCsv(String texto) {
  final registros = <List<String>>[];
  var registro = <String>[];
  final campo = StringBuffer();
  var entreComillas = false;
  for (var i = 0; i < texto.length; i++) {
    final c = texto[i];
    if (entreComillas) {
      if (c == '"') {
        if (i + 1 < texto.length && texto[i + 1] == '"') {
          campo.write('"');
          i++;
        } else {
          entreComillas = false;
        }
      } else {
        campo.write(c);
      }
    } else if (c == '"') {
      entreComillas = true;
    } else if (c == ',') {
      registro.add(campo.toString());
      campo.clear();
    } else if (c == '\r') {
      // El salto de registro lo cierra el \n que sigue.
    } else if (c == '\n') {
      registro.add(campo.toString());
      campo.clear();
      registros.add(registro);
      registro = <String>[];
    } else {
      campo.write(c);
    }
  }
  if (campo.isNotEmpty || registro.isNotEmpty) {
    registro.add(campo.toString());
    registros.add(registro);
  }
  return registros;
}

/// Registro `n` (0 = encabezado) del CSV, ya separado en campos.
List<String> _registro(String csv, int n) => _leerCsv(csv)[n];

void main() {
  group('construirCsvKardex', () {
    test('sin filas solo trae el encabezado', () {
      expect(construirCsvKardex(const [], const {}), '$_encabezado\r\n');
    });

    test('el encabezado son las 10 columnas del criterio, en orden', () {
      expect(encabezadoCsvKardex, hasLength(10));
      expect(encabezadoCsvKardex.join(','), _encabezado);
    });

    test('una fila completa: fecha local, signo, saldo, costo y origen', () {
      final csv = construirCsvKardex([_fila()], {169: Decimal.parse('47')});

      expect(
        csv,
        '$_encabezado\r\n'
        '2026-11-16 05:47,PRD-0030,Manguera reforzada tipo 2,Almacén Oaxaca,'
        'Transferencia salida,-5,47,100.00,Transferencia,'
        'c524cb52-cae3-426c-b458-ee82f9c4626b\r\n',
      );
    });

    test('sin permiso para ver costos se omite la columna de costo unitario '
        '(encabezado y celdas)', () {
      final csv = construirCsvKardex(
        [_fila()],
        {169: Decimal.parse('47')},
        incluirCosto: false,
      );

      expect(
        csv,
        'Fecha,SKU,Producto,Almacén,Tipo,Cantidad,Saldo,Origen,Referencia'
        '\r\n'
        '2026-11-16 05:47,PRD-0030,Manguera reforzada tipo 2,Almacén Oaxaca,'
        'Transferencia salida,-5,47,Transferencia,'
        'c524cb52-cae3-426c-b458-ee82f9c4626b\r\n',
      );
      // Todos los registros tienen las mismas 9 columnas.
      for (final registro in _leerCsv(csv)) {
        expect(registro, hasLength(9));
      }
      // Por omision (con costos) sigue igual que siempre: 10 columnas.
      expect(
        _registro(construirCsvKardex([_fila()], const {}), 0),
        hasLength(10),
      );
    });

    test('separa los registros con CRLF, tambien el ultimo', () {
      final csv = construirCsvKardex([_fila(id: 1), _fila(id: 2)], const {});

      expect(csv.endsWith('\r\n'), isTrue);
      expect(RegExp(r'(?<!\r)\n').hasMatch(csv), isFalse, reason: 'LF suelto');
      expect(csv.split('\r\n'), hasLength(4)); // encabezado + 2 + vacio final
    });

    test('la cantidad lleva signo segun el tipo, sin separador de miles', () {
      const casos = {
        'entrada': '5',
        'ajuste_positivo': '5',
        'transferencia_entrada': '5',
        'salida': '-5',
        'ajuste_negativo': '-5',
        'transferencia_salida': '-5',
      };
      casos.forEach((tipo, esperada) {
        final csv = construirCsvKardex([_fila(tipo: tipo)], const {});
        expect(_registro(csv, 1)[5], esperada, reason: tipo);
      });

      final grande = construirCsvKardex([
        _fila(tipo: 'entrada', cantidad: '1234567.500'),
      ], const {});
      expect(_registro(grande, 1)[5], '1234567.5');
    });

    test('cantidad y saldo sin ceros de relleno y exactos con decimales', () {
      final csv = construirCsvKardex(
        [
          _fila(id: 1, tipo: 'entrada', cantidad: '2.500'),
          _fila(id: 2, tipo: 'salida', cantidad: '0.001'),
        ],
        {1: Decimal.parse('2.500'), 2: Decimal.parse('2.499')},
      );

      expect(_registro(csv, 1).sublist(5, 7), ['2.5', '2.5']);
      expect(_registro(csv, 2).sublist(5, 7), ['-0.001', '2.499']);
    });

    test(
      'una fila sin saldo deja la celda vacia en vez de inventar un numero',
      () {
        final csv = construirCsvKardex(
          [_fila(id: 1), _fila(id: null)],
          {2: Decimal.parse('9')},
        );

        expect(_registro(csv, 1)[6], '');
        expect(_registro(csv, 2)[6], '');
      },
    );

    test('un saldo negativo se exporta tal cual', () {
      final csv = construirCsvKardex([_fila()], {169: Decimal.parse('-3.000')});

      expect(_registro(csv, 1)[6], '-3');
    });

    test(
      'el costo conserva al menos 2 decimales y hasta los 4 del backend',
      () {
        String costo(String? valor) => _registro(
          construirCsvKardex([_fila(costo: valor)], const {}),
          1,
        )[7];

        expect(costo('100.0000'), '100.00');
        expect(costo('137.5000'), '137.50');
        expect(costo('12.3456'), '12.3456');
        expect(costo('0.0001'), '0.0001');
        expect(costo('0.0000'), '0.00');
        expect(costo('1234.5'), '1234.50');
        expect(costo(null), '');
      },
    );

    test('el origen va con su etiqueta y la referencia completa', () {
      final conReferencia = _registro(
        construirCsvKardex([_fila()], const {}),
        1,
      );
      expect(conReferencia[8], 'Transferencia');
      expect(conReferencia[9], 'c524cb52-cae3-426c-b458-ee82f9c4626b');

      final manual = _registro(
        construirCsvKardex([_fila(refTipo: 'manual', refId: null)], const {}),
        1,
      );
      expect(manual.sublist(8), ['Manual', '']);

      final sinOrigen = _registro(
        construirCsvKardex([_fila(refTipo: null, refId: null)], const {}),
        1,
      );
      expect(sinOrigen.sublist(8), ['', '']);

      final desconocido = _registro(
        construirCsvKardex([
          _fila(refTipo: 'devolucion', refId: 'D-9'),
        ], const {}),
        1,
      );
      expect(desconocido.sublist(8), ['devolucion', 'D-9']);
    });

    test('el tipo se escribe con la etiqueta de la pantalla', () {
      String tipo(String valor) =>
          _registro(construirCsvKardex([_fila(tipo: valor)], const {}), 1)[4];

      expect(tipo('entrada'), 'Entrada');
      expect(tipo('salida'), 'Salida');
      expect(tipo('ajuste_positivo'), 'Ajuste +');
      expect(tipo('ajuste_negativo'), 'Ajuste −');
      expect(tipo('transferencia_salida'), 'Transferencia salida');
      expect(tipo('transferencia_entrada'), 'Transferencia entrada');
    });

    test(
      'escapa comas, comillas y saltos de linea y se lee de vuelta igual',
      () {
        const producto = 'Motor "XL", 2 HP\nreforzado';
        const almacen = 'Bodega, norte';
        final csv = construirCsvKardex(
          [_fila(producto: producto, almacen: almacen)],
          {169: Decimal.parse('47')},
        );

        // En el texto crudo: entre comillas y con las comillas duplicadas.
        expect(csv, contains('"Motor ""XL"", 2 HP\nreforzado"'));
        expect(csv, contains('"Bodega, norte"'));

        final registros = _leerCsv(csv);
        expect(registros, hasLength(2));
        expect(registros[1], hasLength(10));
        expect(registros[1][2], producto);
        expect(registros[1][3], almacen);
        expect(registros[1][6], '47');
      },
    );

    test(
      'neutraliza las formulas en los textos (inyeccion en hojas de calculo)',
      () {
        final csv = construirCsvKardex([
          _fila(
            sku: '=CMD()',
            producto: '+SUMA(A1)',
            almacen: '@almacen',
            refId: '-1+1',
          ),
        ], const {});

        final r = _registro(csv, 1);
        expect(r[1], "'=CMD()");
        expect(r[2], "'+SUMA(A1)");
        expect(r[3], "'@almacen");
        expect(r[9], "'-1+1");
        // Los numeros negativos legitimos NO se tocan.
        expect(r[5], '-5');
      },
    );

    test(
      'un texto normal no se altera aunque contenga esos caracteres adentro',
      () {
        final csv = construirCsvKardex([
          _fila(producto: 'Cable 2-1 = 3 @ 5+'),
        ], const {});

        expect(_registro(csv, 1)[2], 'Cable 2-1 = 3 @ 5+');
      },
    );

    test('la fecha se escribe en hora local como aaaa-mm-dd hh:mm', () {
      final utc = DateTime.utc(2026, 1, 5, 9, 7, 59);
      final local = utc.toLocal();
      String dd(int n) => n.toString().padLeft(2, '0');
      final esperada =
          '${local.year}-${dd(local.month)}-${dd(local.day)} '
          '${dd(local.hour)}:${dd(local.minute)}';

      final csv = construirCsvKardex([_fila(en: utc)], const {});

      expect(_registro(csv, 1)[0], esperada);
      expect(
        _registro(construirCsvKardex([_fila(sinFecha: true)], const {}), 1)[0],
        '',
      );
    });

    test('respeta el orden de las filas que recibe', () {
      final csv = construirCsvKardex([
        _fila(id: 3, sku: 'C'),
        _fila(id: 1, sku: 'A'),
        _fila(id: 2, sku: 'B'),
      ], const {});

      expect(
        [for (var n = 1; n <= 3; n++) _registro(csv, n)[1]],
        ['C', 'A', 'B'],
      );
    });
  });

  group('codificarCsvKardex', () {
    test('empieza con la marca UTF-8 (EF BB BF) y el resto es el CSV', () {
      const csv = 'Almacén,Nota de crédito\r\n';

      final bytes = codificarCsvKardex(csv);

      expect(bytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
      expect(utf8.decode(bytes.sublist(3)), csv);
      // La e con acento va en UTF-8 (2 bytes), no en latin-1.
      expect(bytes.sublist(3, 11), utf8.encode('Almacén'));
    });

    test('un CSV vacio son solo los 3 bytes de la marca', () {
      expect(codificarCsvKardex(''), [0xEF, 0xBB, 0xBF]);
    });
  });

  group('nombreArchivoKardex', () {
    test('kardex-AAAAMMDD-HHMM.csv con ceros a la izquierda', () {
      expect(
        nombreArchivoKardex(DateTime(2026, 11, 23, 1, 5)),
        'kardex-20261123-0105.csv',
      );
      expect(
        nombreArchivoKardex(DateTime(2026, 1, 2, 13, 45, 59)),
        'kardex-20260102-1345.csv',
      );
    });
  });

  group('documento de origen', () {
    test('etiquetas de los 7 documentos conocidos', () {
      expect(etiquetaOrigenKardex('manual'), 'Manual');
      expect(etiquetaOrigenKardex('transferencia'), 'Transferencia');
      expect(etiquetaOrigenKardex('ajuste_inventario'), 'Ajuste de inventario');
      expect(etiquetaOrigenKardex('factura_venta'), 'Factura de venta');
      expect(etiquetaOrigenKardex('nota_credito'), 'Nota de crédito');
      expect(
        etiquetaOrigenKardex('recepcion_mercancia'),
        'Recepción de mercancía',
      );
      expect(etiquetaOrigenKardex('carga_inicial'), 'Carga inicial');
    });

    test('un documento desconocido se muestra tal cual', () {
      expect(
        etiquetaOrigenKardex('devolucion_proveedor'),
        'devolucion_proveedor',
      );
    });

    test('la referencia corta son los primeros 8 caracteres', () {
      expect(
        referenciaCortaKardex('c524cb52-cae3-426c-b458-ee82f9c4626b'),
        'c524cb52',
      );
      expect(referenciaCortaKardex('12345678'), '12345678');
      expect(referenciaCortaKardex('EJEMPLO'), 'EJEMPLO');
      expect(referenciaCortaKardex(''), '');
    });
  });
}
