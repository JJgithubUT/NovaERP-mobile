import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novaerpmobile/core/auth/permisos.dart';
import 'package:novaerpmobile/core/config/api_constants.dart';
import 'package:novaerpmobile/core/network/api_client.dart';
import 'package:novaerpmobile/core/utils/decimal.dart';
import 'package:novaerpmobile/models/inventario.dart';
import 'package:novaerpmobile/screens/inventory/widgets/chip_filtro.dart';
import 'package:novaerpmobile/screens/reports/widgets/valuacion_tab.dart';
import 'package:provider/provider.dart';

import 'ayuda/api_falsa.dart';

/// HU68: valuacion monetaria del inventario (pestana Valuacion de Reportes).
///
/// Todo contra el backend simulado de `ayuda/api_falsa.dart`; las filas de
/// ejemplo copian la forma real de `GET /api/inventario/valuacion/` (sku,
/// producto y almacen por nombre; cantidad con 3 decimales, costo con 4 y
/// valor total con 7; el cero llega como "0E-7").
void main() {
  late ApiFalsa api;

  setUp(() => api = ApiFalsa.instalar());
  tearDown(ApiFalsa.restaurar);

  const criterio =
      'No fue posible calcular la valuación monetaria del inventario.';
  const metodo =
      'Método de valuación: costo de referencia vigente de cada producto';

  // ---------------------------------------------------------------- datos

  Map<String, dynamic> linea(
    String sku,
    String producto,
    String almacen,
    String cantidad,
    String costo,
    String valor,
  ) => {
    'sku': sku,
    'producto': producto,
    'almacen': almacen,
    'cantidad': cantidad,
    'costo_referencia': costo,
    'valor_total': valor,
  };

  Map<String, dynamic> producto(String id, String sku, String nombre) => {
    'id': id,
    'sku': sku,
    'nombre': nombre,
    'descripcion': null,
    'costo_referencia': '1.0000',
    'precio_venta': '2.0000',
    'stock_minimo': '0.000',
    'activo': true,
  };

  Map<String, dynamic> almacen(String id, String nombre) => {
    'id': id,
    'nombre': nombre,
    'ubicacion': null,
    'activo': true,
  };

  const skuPorProducto = {'p-bomba': 'EJ-001', 'p-banda': 'PRD-0026'};
  const almacenPorId = {
    'a-sur': 'Almacén Ejemplo Sur',
    'a-tepic': 'Almacén Tepic',
    'a-centro': 'Tienda Ejemplo Centro',
  };

  // Filas reales del backend (backend.md 6.8), mas una con siete decimales.
  final bandaTepic = linea(
    'PRD-0026',
    'Banda en V tipo 2',
    'Almacén Tepic',
    '5.000',
    '1.0000',
    '5.0000000',
  );
  final bandaVilla = linea(
    'PRD-0026',
    'Banda en V tipo 2',
    'Almacén Villahermosa',
    '0.000',
    '1.0000',
    '0E-7',
  );
  final bomba = linea(
    'EJ-001',
    'Bomba centrífuga 1/2 HP',
    'Almacén Ejemplo Sur',
    '35.000',
    '137.5000',
    '4812.5000000',
  );
  final tornillo = linea(
    'EJ-077',
    'Tornillo galvanizado',
    'Almacén Ejemplo Sur',
    '3.333',
    '1.2345',
    '4.1145885',
  );

  /// Las cuatro lineas: 5 + 0 + 4812.5 + 4.1145885 = 4821.6145885.
  List<Map<String, dynamic>> inventario() => [
    bandaTepic,
    bandaVilla,
    bomba,
    tornillo,
  ];

  /// Simula `GET valuacion`: filtra por producto_id y almacen_id y pagina de
  /// verdad (page y page_size).
  void servirValuacion(List<Map<String, dynamic>> Function() filas) {
    api.en('GET', ApiConstants.valuacion, (p) {
      final productoId = p.query['producto_id'];
      final almacenId = p.query['almacen_id'];
      final visibles = filas()
          .where(
            (f) =>
                (productoId == null ||
                    skuPorProducto[productoId] == f['sku']) &&
                (almacenId == null || almacenPorId[almacenId] == f['almacen']),
          )
          .toList();
      final tamano = int.tryParse(p.query['page_size'] ?? '') ?? 20;
      final paginas = visibles.isEmpty ? 1 : (visibles.length / tamano).ceil();
      final pagina = (int.tryParse(p.query['page'] ?? '') ?? 1).clamp(
        1,
        paginas,
      );
      return Respuesta(200, {
        'count': visibles.length,
        'page': pagina,
        'page_size': tamano,
        'num_pages': paginas,
        'results': visibles.skip((pagina - 1) * tamano).take(tamano).toList(),
      });
    });
  }

  void servirCatalogos() {
    api.responde(
      'GET',
      ApiConstants.productos,
      ApiFalsa.pagina([
        producto('p-bomba', 'EJ-001', 'Bomba centrífuga 1/2 HP'),
        producto('p-banda', 'PRD-0026', 'Banda en V tipo 2'),
      ]),
    );
    api.responde(
      'GET',
      ApiConstants.almacenes,
      ApiFalsa.pagina([
        almacen('a-sur', 'Almacén Ejemplo Sur'),
        almacen('a-tepic', 'Almacén Tepic'),
        almacen('a-centro', 'Tienda Ejemplo Centro'),
      ]),
    );
  }

  List<Peticion> consultas() => api.de('GET', ApiConstants.valuacion);

  // -------------------------------------------------------------- ayudas

  const permisosDeValuacion = [
    Permisos.valuacionLeer,
    Permisos.productosLeer,
    Permisos.almacenesLeer,
  ];

  Future<void> abrir(
    WidgetTester tester, {
    Iterable<String> permisos = permisosDeValuacion,
    GlobalKey<ValuacionTabState>? llave,
    bool esperar = true,
  }) async {
    // Pantalla de telefono: es donde se usa.
    tester.view.physicalSize = const Size(411, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: sesionConPermisos(permisos),
        child: MaterialApp(
          home: Scaffold(body: ValuacionTab(key: llave)),
        ),
      ),
    );
    if (esperar) await esperarRed(tester);
  }

  /// Abre la hoja del chip [chip], elige [opcion] y espera la nueva consulta.
  Future<void> elegirEnHoja(
    WidgetTester tester, {
    required String chip,
    required String opcion,
  }) async {
    await tester.tap(find.text(chip));
    await tester.pump(const Duration(milliseconds: 400));
    await esperarRed(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text(opcion),
      ),
    );
    // La hoja se cierra y se vuelve a calcular.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await esperarRed(tester);
  }

  // ------------------------------------------------------- logica pura

  group('resumirValuacion', () {
    Valuacion v(String cantidad, String valor) =>
        Valuacion.fromJson(linea('A', 'P', 'X', cantidad, '1.0000', valor));

    test('suma el valor con los siete decimales, sin perder nada', () {
      final r = resumirValuacion([
        v('5.000', '5.0000000'),
        v('0.000', '0E-7'),
        v('35.000', '4812.5000000'),
        v('3.333', '4.1145885'),
      ]);

      expect(r.total.toString(), '4821.6145885');
      expect(r.lineas, 4);
      expect(r.unidades.toString(), '43.333');
    });

    test('no se equivoca donde un double sí: 2.675 se redondea a 2.68', () {
      // Con double, 1.3375 + 1.3375 es 2.67499999999999982 y se mostraria 2.67.
      final r = resumirValuacion([
        v('1.000', '1.3375000'),
        v('1.000', '1.3375000'),
      ]);

      expect(r.total, Decimal.parse('2.675'));
      expect(r.total.toStringAsFixed(2), '2.68');
    });

    test('maneja valores diminutos y enormes a la vez', () {
      final r = resumirValuacion([
        v('1.000', '9999999999.9999999'),
        v('1.000', '0.0000001'),
      ]);

      expect(r.total.toString(), '10000000000.0000000');
    });

    test('el cero en notación científica no estorba ni cuenta unidades', () {
      final r = resumirValuacion([v('0.000', '0E-7'), v('0.000', '0E-7')]);

      expect(r.total.esCero, isTrue);
      expect(r.lineas, 2);
      expect(r.unidades.esCero, isTrue);
    });

    test('sin líneas todo queda en cero', () {
      final r = resumirValuacion(const []);

      expect(r.total.esCero, isTrue);
      expect(r.lineas, 0);
    });
  });

  group('subtotalesPorAlmacen', () {
    List<Valuacion> lineas(List<Map<String, dynamic>> filas) =>
        filas.map(Valuacion.fromJson).toList();

    test(
      'agrupa por almacén, del que más vale al que menos, y salta los vacíos',
      () {
        final subtotales = subtotalesPorAlmacen(
          lineas([
            bandaTepic,
            bandaVilla,
            bomba,
            tornillo,
            linea(
              'EJ-050',
              'Motor eléctrico 2"',
              'Tienda Ejemplo Centro',
              '95.000',
              '995.0000',
              '94525.0000000',
            ),
          ]),
        );

        expect(subtotales.map((s) => s.almacen), [
          'Tienda Ejemplo Centro',
          'Almacén Ejemplo Sur',
          'Almacén Tepic',
        ]);
        expect(subtotales[0].valor.toString(), '94525.0000000');
        expect(subtotales[1].valor.toString(), '4816.6145885');
        expect(subtotales[1].lineas, 2);
        expect(subtotales[1].unidades.toString(), '38.333');
        // Villahermosa solo tiene una linea en cero: no aporta nada.
        expect(
          subtotales.any((s) => s.almacen == 'Almacén Villahermosa'),
          isFalse,
        );
      },
    );

    test('a igual valor se ordena por nombre', () {
      final subtotales = subtotalesPorAlmacen(
        lineas([
          linea('A', 'P', 'Zeta', '1.000', '5.0000', '5.0000000'),
          linea('B', 'Q', 'Alfa', '1.000', '5.0000', '5.0000000'),
        ]),
      );

      expect(subtotales.map((s) => s.almacen), ['Alfa', 'Zeta']);
    });

    test('sin existencias no hay subtotales', () {
      expect(subtotalesPorAlmacen(lineas([bandaVilla])), isEmpty);
    });
  });

  group('formatoCostoUnitario', () {
    test('conserva los decimales que trae el costo y al menos dos', () {
      expect(formatoCostoUnitario('137.5000'), r'$137.50');
      expect(formatoCostoUnitario('1.0000'), r'$1.00');
      expect(formatoCostoUnitario('12.3456'), r'$12.3456');
      expect(formatoCostoUnitario('12.3400'), r'$12.34');
      expect(formatoCostoUnitario('0.5050'), r'$0.505');
    });

    test('agrupa los miles y respeta el signo', () {
      expect(formatoCostoUnitario('1234567.8900'), r'$1,234,567.89');
      expect(formatoCostoUnitario('-5.5000'), r'-$5.50');
    });

    test('el cero, incluido el científico, y lo que no es número', () {
      expect(formatoCostoUnitario('0.0000'), r'$0.00');
      expect(formatoCostoUnitario('0E-7'), r'$0.00');
      expect(formatoCostoUnitario('-0.00001'), r'$0.00');
      expect(formatoCostoUnitario(null), '—');
      expect(formatoCostoUnitario('abc'), 'abc');
    });
  });

  // ----------------------------------------------------------- la pestana

  group('resultado', () {
    testWidgets('pide todas las líneas sin filtros ni parámetros vacíos', (
      tester,
    ) async {
      servirValuacion(inventario);
      await abrir(tester);

      expect(consultas(), hasLength(1));
      expect(consultas().single.query, {'page': '1', 'page_size': '100'});
    });

    testWidgets(
      'el total es la suma exacta de TODAS las líneas, incluidas las de cero',
      (tester) async {
        servirValuacion(inventario);
        await abrir(tester);

        expect(find.text('Valor total del inventario'), findsOneWidget);
        // 5 + 0 + 4812.5 + 4.1145885 = 4821.6145885
        expect(find.text(r'$4,821.61'), findsOneWidget);
        expect(find.text('4 líneas · 43.333 unidades'), findsOneWidget);
        expect(find.text('1 línea sin existencia oculta'), findsOneWidget);
      },
    );

    testWidgets(
      'redondea el total una sola vez, sobre la suma exacta (2.675 es 2.68)',
      (tester) async {
        servirValuacion(
          () => [
            linea('A-1', 'Uno', 'Norte', '1.000', '1.3375', '1.3375000'),
            linea('A-2', 'Dos', 'Norte', '1.000', '1.3375', '1.3375000'),
          ],
        );
        await abrir(tester);

        expect(find.text(r'$2.68'), findsOneWidget);
        // Cada linea, por separado, se ve redondeada a centavos.
        expect(find.text(r'$1.34'), findsNWidgets(2));
      },
    );

    testWidgets(
      'cada línea muestra producto, SKU y almacén, cantidad × costo y valor',
      (tester) async {
        servirValuacion(inventario);
        await abrir(tester);

        expect(find.text('Bomba centrífuga 1/2 HP'), findsOneWidget);
        expect(find.text('EJ-001 · Almacén Ejemplo Sur'), findsOneWidget);
        expect(find.text(r'35 × $137.50'), findsOneWidget);
        expect(find.text(r'$4,812.50'), findsOneWidget);

        // El costo se ve con sus decimales para que la multiplicacion cuadre.
        expect(find.text('Tornillo galvanizado'), findsOneWidget);
        expect(find.text(r'3.333 × $1.2345'), findsOneWidget);
        expect(find.text(r'$4.11'), findsOneWidget);

        expect(find.text('PRD-0026 · Almacén Tepic'), findsOneWidget);
        expect(find.text(r'5 × $1.00'), findsOneWidget);
        expect(find.text(r'$5.00'), findsOneWidget);
      },
    );

    testWidgets('nunca muestra notación científica', (tester) async {
      servirValuacion(inventario);
      await abrir(tester);
      await tester.tap(find.text('Ocultar existencias en cero'));
      await tester.pump();

      // Las lineas en cero ya se ven, y ninguna dice 0E-7.
      expect(find.text('PRD-0026 · Almacén Villahermosa'), findsOneWidget);
      expect(find.textContaining('E-'), findsNothing);
      expect(find.textContaining('e-'), findsNothing);
    });

    testWidgets(
      'ocultar existencias en cero está activo y se puede quitar sin pedir nada',
      (tester) async {
        servirValuacion(inventario);
        await abrir(tester);

        final pastilla = tester.widget<FilterChip>(find.byType(FilterChip));
        expect(pastilla.selected, isTrue);
        expect(find.text('PRD-0026 · Almacén Villahermosa'), findsNothing);
        expect(find.text('Banda en V tipo 2'), findsOneWidget); // solo Tepic

        await tester.tap(find.text('Ocultar existencias en cero'));
        await tester.pump();

        expect(
          tester.widget<FilterChip>(find.byType(FilterChip)).selected,
          isFalse,
        );
        expect(find.text('PRD-0026 · Almacén Villahermosa'), findsOneWidget);
        expect(find.text(r'0 × $1.00'), findsOneWidget);
        expect(find.text(r'$0.00'), findsOneWidget);
        // El total no cambia (los ceros no suman) y el aviso de ocultas se va.
        expect(find.text(r'$4,821.61'), findsOneWidget);
        expect(find.text('1 línea sin existencia oculta'), findsNothing);
        // Es un filtro local: no hubo otra consulta.
        expect(consultas(), hasLength(1));

        await tester.tap(find.text('Ocultar existencias en cero'));
        await tester.pump();
        expect(find.text('PRD-0026 · Almacén Villahermosa'), findsNothing);
        expect(consultas(), hasLength(1));
      },
    );

    testWidgets(
      'si todas las líneas están en cero lo explica y el total es cero',
      (tester) async {
        servirValuacion(() => [bandaVilla]);
        await abrir(tester);

        expect(find.text(r'$0.00'), findsOneWidget);
        expect(find.text('1 línea · 0 unidades'), findsOneWidget);
        expect(
          find.textContaining('No hay líneas con existencia'),
          findsOneWidget,
        );
        expect(
          find.text('Sin inventario que valuar con estos filtros.'),
          findsNothing,
        );

        await tester.tap(find.text('Ocultar existencias en cero'));
        await tester.pump();
        expect(
          find.textContaining('No hay líneas con existencia'),
          findsNothing,
        );
        expect(find.text('PRD-0026 · Almacén Villahermosa'), findsOneWidget);
      },
    );

    testWidgets('con más de una página suma también las siguientes', (
      tester,
    ) async {
      // 130 lineas: las primeras 100 (una pagina) valen 1 y las 30 de la
      // segunda valen 2.
      servirValuacion(
        () => [
          for (var i = 1; i <= 130; i++)
            linea(
              'SKU-$i',
              'Producto $i',
              'Almacén Tepic',
              '1.000',
              i <= 100 ? '1.0000' : '2.0000',
              i <= 100 ? '1.0000000' : '2.0000000',
            ),
        ],
      );
      await abrir(tester);

      expect(consultas().map((p) => p.query['page']), ['1', '2']);
      expect(consultas().every((p) => p.query['page_size'] == '100'), isTrue);
      // 100 x 1 + 30 x 2 = 160.
      expect(find.text(r'$160.00'), findsOneWidget);
      expect(find.text('130 líneas · 130 unidades'), findsOneWidget);
    });

    testWidgets(
      'ningún texto de la pestaña es menor a 12 puntos y cabe en un teléfono',
      (tester) async {
        servirValuacion(inventario);
        tester.platformDispatcher.textScaleFactorTestValue = 1.5;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await abrir(tester);

        for (final texto in tester.widgetList<Text>(find.byType(Text))) {
          final tamano = texto.style?.fontSize;
          if (tamano != null) {
            expect(
              tamano,
              greaterThanOrEqualTo(12),
              reason: 'texto "${texto.data}"',
            );
          }
        }
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('nombres largos y cifras enormes no desbordan', (tester) async {
      servirValuacion(
        () => [
          linea(
            'SKU-LARGO-0000000000000000000000000000001',
            'Banda transportadora reforzada con tela de nylon y refuerzo de acero ' *
                3,
            'Almacén de la zona industrial norte ' * 3,
            '999999999.999',
            '9999999999.9999',
            '9999999999999999.9999999',
          ),
          linea(
            'A-2',
            'Tuerca',
            'Almacén Tepic',
            '1.000',
            '1.0000',
            '1.0000000',
          ),
        ],
      );
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await abrir(tester);

      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Subtotales por almacén'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'el resumen y las filas se anuncian completos a un lector de pantalla',
      (tester) async {
        final semantica = tester.ensureSemantics();
        servirValuacion(inventario);
        await abrir(tester);

        expect(
          find.bySemanticsLabel(
            RegExp(r'Valor total del inventario: \$4,821\.61\. 4 líneas'),
          ),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(
            RegExp(
              r'Bomba centrífuga 1/2 HP, SKU EJ-001, almacén Almacén Ejemplo Sur\. '
              r'35 por \$137\.50\. Valor total \$4,812\.50\.',
            ),
          ),
          findsOneWidget,
        );
        semantica.dispose();
      },
    );
  });

  // ------------------------------------------------------------ subtotales

  group('subtotales por almacén', () {
    List<Map<String, dynamic>> variosAlmacenes() => [
      bandaTepic,
      bandaVilla,
      bomba,
      tornillo,
      linea(
        'EJ-050',
        'Motor eléctrico 2"',
        'Tienda Ejemplo Centro',
        '95.000',
        '995.0000',
        '94525.0000000',
      ),
    ];

    testWidgets(
      'con varios almacenes con valor aparecen, del que más vale al que menos',
      (tester) async {
        servirValuacion(variosAlmacenes);
        await abrir(tester);

        expect(find.text('Subtotales por almacén'), findsOneWidget);
        // Plegado hasta tocar.
        expect(find.text('Tienda Ejemplo Centro'), findsNothing);

        await tester.tap(find.text('Subtotales por almacén'));
        await tester.pumpAndSettle();

        final centro = tester.getTopLeft(find.text('Tienda Ejemplo Centro')).dy;
        final sur = tester.getTopLeft(find.text('Almacén Ejemplo Sur')).dy;
        final tepic = tester.getTopLeft(find.text('Almacén Tepic')).dy;
        expect(centro, lessThan(sur));
        expect(sur, lessThan(tepic));

        expect(find.text(r'$94,525.00'), findsOneWidget);
        expect(find.text('1 línea · 95 unidades'), findsOneWidget);
        // 4812.5 + 4.1145885 = 4816.6145885
        expect(find.text(r'$4,816.61'), findsOneWidget);
        expect(find.text('2 líneas · 38.333 unidades'), findsOneWidget);
        expect(find.text('1 línea · 5 unidades'), findsOneWidget);
        // El almacen que solo tiene una linea en cero no aparece.
        expect(find.text('Almacén Villahermosa'), findsNothing);
        // La suma de los subtotales es el total.
        // 94525 + 4816.6145885 + 5 = 99346.6145885
        expect(find.text(r'$99,346.61'), findsOneWidget);
      },
    );

    testWidgets('el lector de pantalla lee cada subtotal con el nombre del '
        'almacén una sola vez', (tester) async {
      final semantica = tester.ensureSemantics();
      servirValuacion(variosAlmacenes);
      await abrir(tester);
      await tester.tap(find.text('Subtotales por almacén'));
      await tester.pumpAndSettle();

      // "Almacén Ejemplo Sur: $4,816.61. ..." y no "Almacén Almacén Ejemplo Sur".
      expect(
        find.bySemanticsLabel(
          RegExp(r'^Almacén Ejemplo Sur: \$4,816\.61\. 2 líneas'),
        ),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp(r'Almacén Almacén')), findsNothing);
      semantica.dispose();
    });

    testWidgets('con un solo almacén con valor no se ofrecen', (tester) async {
      servirValuacion(
        () => [
          bandaTepic,
          bandaVilla,
          {...bomba, 'almacen': 'Almacén Tepic'},
        ],
      );
      await abrir(tester);

      expect(find.text('Subtotales por almacén'), findsNothing);
    });

    testWidgets('con un almacén elegido tampoco', (tester) async {
      servirValuacion(variosAlmacenes);
      servirCatalogos();
      await abrir(tester);
      expect(find.text('Subtotales por almacén'), findsOneWidget);

      await elegirEnHoja(
        tester,
        chip: 'Todos los almacenes',
        opcion: 'Almacén Ejemplo Sur',
      );

      expect(find.text('Subtotales por almacén'), findsNothing);
      // El total ya es solo el de ese almacen: 4812.5 + 4.1145885.
      expect(find.text(r'$4,816.61'), findsOneWidget);
    });
  });

  // --------------------------------------------------------------- filtros

  group('filtros', () {
    testWidgets('filtrar por producto manda producto_id y la x lo quita', (
      tester,
    ) async {
      servirValuacion(inventario);
      servirCatalogos();
      await abrir(tester);
      expect(find.text('Bomba centrífuga 1/2 HP'), findsOneWidget);

      await elegirEnHoja(
        tester,
        chip: 'Todos los productos',
        opcion: 'Banda en V tipo 2',
      );

      expect(consultas().last.query['producto_id'], 'p-banda');
      expect(consultas().last.query['page'], '1');
      expect(consultas().last.query.containsKey('almacen_id'), isFalse);
      // Se recalcula todo: solo la banda, con su total.
      expect(find.text('Todos los productos'), findsNothing);
      expect(find.text('Bomba centrífuga 1/2 HP'), findsNothing);
      expect(find.text(r'$5.00'), findsWidgets);
      expect(find.text('2 líneas · 5 unidades'), findsOneWidget);

      await tester.tap(find.byTooltip('Quitar filtro'));
      await tester.pump();
      await esperarRed(tester);

      expect(consultas().last.query.containsKey('producto_id'), isFalse);
      expect(find.text('Todos los productos'), findsOneWidget);
      expect(find.text(r'$4,821.61'), findsOneWidget);
    });

    testWidgets(
      'filtrar por almacén manda almacen_id y se combina con el producto',
      (tester) async {
        servirValuacion(inventario);
        servirCatalogos();
        await abrir(tester);

        await elegirEnHoja(
          tester,
          chip: 'Todos los almacenes',
          opcion: 'Almacén Ejemplo Sur',
        );
        expect(consultas().last.query['almacen_id'], 'a-sur');
        expect(consultas().last.query.containsKey('producto_id'), isFalse);

        await elegirEnHoja(
          tester,
          chip: 'Todos los productos',
          opcion: 'Bomba centrífuga 1/2 HP',
        );
        final ultima = consultas().last.query;
        expect(ultima['almacen_id'], 'a-sur');
        expect(ultima['producto_id'], 'p-bomba');
        expect(find.text(r'$4,812.50'), findsWidgets);
        expect(find.text('1 línea · 35 unidades'), findsOneWidget);
      },
    );

    testWidgets('los selectores ofrecen también descontinuados e inactivos', (
      tester,
    ) async {
      servirValuacion(inventario);
      servirCatalogos();
      await abrir(tester);

      await tester.tap(find.text('Todos los productos'));
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);
      expect(
        api
            .de('GET', ApiConstants.productos)
            .single
            .query
            .containsKey('activo'),
        isFalse,
      );
      await tester.tapAt(const Offset(10, 10)); // cierra la hoja
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('Todos los almacenes'));
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);
      expect(
        api
            .de('GET', ApiConstants.almacenes)
            .single
            .query
            .containsKey('activo'),
        isFalse,
      );
    });

    testWidgets('sin leer productos ni almacenes no se ofrecen sus filtros', (
      tester,
    ) async {
      servirValuacion(inventario);
      await abrir(tester, permisos: [Permisos.valuacionLeer]);

      expect(find.text('Todos los productos'), findsNothing);
      expect(find.text('Todos los almacenes'), findsNothing);
      // La pastilla local y el resultado siguen ahi.
      expect(find.text('Ocultar existencias en cero'), findsOneWidget);
      expect(find.text(r'$4,821.61'), findsOneWidget);
    });

    testWidgets('con solo uno de los dos permisos se ofrece solo ese filtro', (
      tester,
    ) async {
      servirValuacion(inventario);
      await abrir(
        tester,
        permisos: [Permisos.valuacionLeer, Permisos.almacenesLeer],
      );

      expect(find.text('Todos los productos'), findsNothing);
      expect(find.text('Todos los almacenes'), findsOneWidget);
    });
  });

  // ------------------------------------------------------------ actualizar

  group('actualizar y hora del cálculo', () {
    /// El boton de actualizar de la barra del metodo.
    Finder botonActualizar() => find.widgetWithIcon(IconButton, Icons.refresh);

    testWidgets(
      'la tarjeta dice cuándo se calculó, con la hora de este dispositivo',
      (tester) async {
        servirValuacion(inventario);
        await abrir(tester);

        final textos = tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data ?? '')
            .where((t) => t.startsWith('Calculado el '))
            .toList();
        expect(textos, hasLength(1));
        final m = RegExp(
          r'^Calculado el (\d{2})/(\d{2})/(\d{4}) (\d{2}):(\d{2})$',
        ).firstMatch(textos.single);
        expect(m, isNotNull, reason: textos.single);
        final calculado = DateTime(
          int.parse(m!.group(3)!),
          int.parse(m.group(2)!),
          int.parse(m.group(1)!),
          int.parse(m.group(4)!),
          int.parse(m.group(5)!),
        );
        expect(
          DateTime.now().difference(calculado).abs(),
          lessThan(const Duration(minutes: 5)),
        );
      },
    );

    testWidgets('el botón vuelve a calcular y refleja el inventario nuevo', (
      tester,
    ) async {
      var filas = [bandaTepic];
      servirValuacion(() => filas);
      await abrir(tester);
      expect(find.text(r'$5.00'), findsWidgets);
      expect(consultas(), hasLength(1));

      // Un movimiento (en Inventario) deja la banda en 9 unidades.
      filas = [
        linea(
          'PRD-0026',
          'Banda en V tipo 2',
          'Almacén Tepic',
          '9.000',
          '1.0000',
          '9.0000000',
        ),
      ];
      await tester.tap(botonActualizar());
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await esperarRed(tester);

      expect(consultas(), hasLength(2));
      expect(find.text(r'$9.00'), findsWidgets);
      expect(find.textContaining('Calculado el '), findsOneWidget);
    });

    testWidgets('tiene tooltip y mide al menos 40 puntos', (tester) async {
      servirValuacion(inventario);
      await abrir(tester);

      expect(find.byTooltip('Actualizar valuación'), findsOneWidget);
      final caja = tester.getSize(botonActualizar());
      expect(caja.width, greaterThanOrEqualTo(40));
      expect(caja.height, greaterThanOrEqualTo(40));
    });

    testWidgets(
      'mientras calcula está deshabilitado: no se piden dos cálculos a la vez',
      (tester) async {
        servirValuacion(inventario);
        await abrir(tester, esperar: false);

        expect(tester.widget<IconButton>(botonActualizar()).onPressed, isNull);
        await tester.tap(botonActualizar(), warnIfMissed: false);
        await esperarRed(tester);

        expect(consultas(), hasLength(1));
        expect(
          tester.widget<IconButton>(botonActualizar()).onPressed,
          isNotNull,
        );
      },
    );

    testWidgets('sin inventario también se puede volver a calcular', (
      tester,
    ) async {
      var filas = <Map<String, dynamic>>[];
      servirValuacion(() => filas);
      await abrir(tester);
      expect(
        find.text('Sin inventario que valuar con estos filtros.'),
        findsOneWidget,
      );
      expect(find.textContaining('Calculado el '), findsNothing);

      // Se registra el primer movimiento y el usuario actualiza.
      filas = [bandaTepic];
      await tester.tap(botonActualizar());
      await tester.pump();
      await esperarRed(tester);

      expect(
        find.text('Sin inventario que valuar con estos filtros.'),
        findsNothing,
      );
      expect(find.text(r'$5.00'), findsWidgets);
    });

    testWidgets(
      'si el cálculo falla, el botón sigue disponible para intentarlo de nuevo',
      (tester) async {
        api.responde('GET', ApiConstants.valuacion, {
          'detail': 'boom',
        }, estado: 500);
        await abrir(tester);
        expect(find.text(criterio), findsOneWidget);
        expect(
          tester.widget<IconButton>(botonActualizar()).onPressed,
          isNotNull,
        );

        servirValuacion(inventario);
        await tester.tap(botonActualizar());
        await tester.pump();
        await esperarRed(tester);

        expect(find.text(criterio), findsNothing);
        expect(find.text(r'$4,821.61'), findsOneWidget);
      },
    );
  });

  // ------------------------------------------------------------- el metodo

  group('método de valuación', () {
    testWidgets('se indica junto al resultado', (tester) async {
      servirValuacion(inventario);
      await abrir(tester);

      expect(find.text(metodo), findsOneWidget);
      // Ni PEPS ni promedio ponderado: el backend usa un solo metodo y no hay
      // nada que elegir.
      expect(find.textContaining('PEPS'), findsNothing);
      expect(find.textContaining('romedio'), findsNothing);
    });

    testWidgets('se indica mientras carga', (tester) async {
      servirValuacion(inventario);
      await abrir(tester, esperar: false);

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text(metodo), findsOneWidget);
      await esperarRed(tester);
    });

    testWidgets('se indica cuando no hay inventario', (tester) async {
      servirValuacion(() => []);
      await abrir(tester);

      expect(
        find.text('Sin inventario que valuar con estos filtros.'),
        findsOneWidget,
      );
      expect(find.text(metodo), findsOneWidget);
    });

    testWidgets('se indica cuando la consulta falla', (tester) async {
      api.responde('GET', ApiConstants.valuacion, {
        'detail': 'boom',
      }, estado: 500);
      await abrir(tester);

      expect(find.text(criterio), findsOneWidget);
      expect(find.text(metodo), findsOneWidget);
    });

    testWidgets('se indica con filtros y con las líneas en cero visibles', (
      tester,
    ) async {
      servirValuacion(inventario);
      servirCatalogos();
      await abrir(tester);
      await elegirEnHoja(
        tester,
        chip: 'Todos los productos',
        opcion: 'Banda en V tipo 2',
      );
      await tester.tap(find.text('Ocultar existencias en cero'));
      await tester.pump();

      expect(find.text(metodo), findsOneWidget);
    });
  });

  // -------------------------------------------------------------- estados

  group('estados', () {
    testWidgets(
      'sin inventario muestra su mensaje y los filtros siguen a la vista',
      (tester) async {
        servirValuacion(() => []);
        await abrir(tester);

        expect(
          find.text('Sin inventario que valuar con estos filtros.'),
          findsOneWidget,
        );
        expect(find.text('Valor total del inventario'), findsNothing);
        expect(find.text('Reintentar'), findsNothing);
        expect(find.text('Todos los productos'), findsOneWidget);
        expect(find.text('Ocultar existencias en cero'), findsOneWidget);
      },
    );

    testWidgets(
      'si falla muestra el criterio, la causa y reintentar, y reintentar funciona',
      (tester) async {
        api.responde('GET', ApiConstants.valuacion, {
          'detail': 'boom',
        }, estado: 500);
        await abrir(tester);

        expect(find.text(criterio), findsOneWidget);
        expect(find.text('Intente de nuevo en unos minutos.'), findsOneWidget);
        expect(find.text('Reintentar'), findsOneWidget);
        expect(find.text('Valor total del inventario'), findsNothing);
        // Los filtros no desaparecen con el error: se puede cambiar la consulta.
        expect(find.text('Todos los productos'), findsOneWidget);
        expect(find.text('Todos los almacenes'), findsOneWidget);

        servirValuacion(inventario);
        await tester.tap(find.text('Reintentar'));
        await tester.pump();
        await esperarRed(tester);

        expect(find.text(criterio), findsNothing);
        expect(find.text(r'$4,821.61'), findsOneWidget);
        expect(consultas(), hasLength(2));
      },
    );

    testWidgets(
      'sin red explica la causa y no enseña la dirección del servidor',
      (tester) async {
        ApiClient.instancia.adaptadorParaPruebas = _SinRed();
        await abrir(tester);

        expect(find.text(criterio), findsOneWidget);
        expect(
          find.text(
            'No se pudo conectar con el servidor. Revise su conexión e intente de nuevo.',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('Destino'), findsNothing);
        expect(find.text('Reintentar'), findsOneWidget);
      },
    );

    testWidgets('sin permiso (403) lo explica sin ofrecer reintentar', (
      tester,
    ) async {
      api.responde('GET', ApiConstants.valuacion, {
        'detail': 'No cuenta con permisos para esta operacion',
        'permiso_requerido': 'inventario:valuacion:leer',
      }, estado: 403);
      await abrir(tester);

      expect(find.text('Sin permiso para ver esto'), findsOneWidget);
      // La explicacion lleva la tilde que el servidor omite.
      expect(
        find.text('No cuenta con permisos para esta operación.'),
        findsOneWidget,
      );
      expect(find.text('Reintentar'), findsNothing);
      expect(find.text(criterio), findsNothing);
    });

    testWidgets(
      'un error que no es de la API tampoco deja la pestaña girando',
      (tester) async {
        // Un sobre con `count` que no es numero: `Paginado.fromJson` lanza un
        // TypeError (no una ApiException) al leerlo.
        api.responde('GET', ApiConstants.valuacion, {
          'count': 'no es un numero',
          'page': 1,
          'num_pages': 1,
          'results': <Object>[],
        });
        await abrir(tester);

        expect(find.text(criterio), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.text('Reintentar'), findsOneWidget);
      },
    );

    testWidgets('recargar() vuelve a calcular con los filtros vigentes', (
      tester,
    ) async {
      var filas = inventario();
      servirValuacion(() => filas);
      servirCatalogos();
      final llave = GlobalKey<ValuacionTabState>();
      await abrir(tester, llave: llave);
      await elegirEnHoja(
        tester,
        chip: 'Todos los productos',
        opcion: 'Banda en V tipo 2',
      );
      final antes = consultas().length;
      expect(find.text('2 líneas · 5 unidades'), findsOneWidget);

      // Un movimiento deja la banda en 9 unidades.
      filas = [
        linea(
          'PRD-0026',
          'Banda en V tipo 2',
          'Almacén Tepic',
          '9.000',
          '1.0000',
          '9.0000000',
        ),
        bandaVilla,
      ];
      llave.currentState!.recargar();
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await esperarRed(tester);

      expect(consultas().length, antes + 1);
      expect(consultas().last.query['producto_id'], 'p-banda');
      expect(find.text('2 líneas · 9 unidades'), findsOneWidget);
      expect(find.text(r'$9.00'), findsWidgets);
    });

    testWidgets('al deslizar para actualizar se vuelve a pedir', (
      tester,
    ) async {
      var filas = [bandaTepic];
      servirValuacion(() => filas);
      await abrir(tester);
      expect(find.text(r'$5.00'), findsWidgets);

      filas = [
        linea(
          'PRD-0026',
          'Banda en V tipo 2',
          'Almacén Tepic',
          '7.000',
          '1.0000',
          '7.0000000',
        ),
      ];
      await tester.fling(
        find.text('Banda en V tipo 2'),
        const Offset(0, 400),
        1000,
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await esperarRed(tester);
      await tester.pump(const Duration(seconds: 1));

      expect(consultas(), hasLength(2));
      expect(find.text(r'$7.00'), findsWidgets);
    });

    testWidgets(
      'una respuesta de unos filtros anteriores no pisa a la vigente',
      (tester) async {
        servirValuacion(inventario);
        servirCatalogos();
        // La consulta SIN filtro (la primera) queda retenida; la del producto
        // responde al instante y, despues, llega la vieja.
        final compuerta = _ConCompuerta(
          api,
          (o) =>
              o.path == ApiConstants.valuacion &&
              !o.uri.queryParameters.containsKey('producto_id'),
        );
        ApiClient.instancia.adaptadorParaPruebas = compuerta;
        await abrir(tester, esperar: false);

        await elegirEnHoja(
          tester,
          chip: 'Todos los productos',
          opcion: 'Banda en V tipo 2',
        );
        expect(find.text('2 líneas · 5 unidades'), findsOneWidget);

        compuerta.abrir();
        await esperarRed(tester);

        // Lo que queda en pantalla es lo ultimo que se pidio.
        expect(find.text('2 líneas · 5 unidades'), findsOneWidget);
        expect(find.text('4 líneas · 43.333 unidades'), findsNothing);
        expect(consultas(), hasLength(2));
      },
    );

    testWidgets(
      'si la pestaña se cierra con la consulta en vuelo no hay error',
      (tester) async {
        servirValuacion(inventario);
        final compuerta = _ConCompuerta(
          api,
          (o) => o.path == ApiConstants.valuacion,
        );
        ApiClient.instancia.adaptadorParaPruebas = compuerta;
        await abrir(tester, esperar: false);

        // Se cierra sesion (o se sale de Reportes) antes de que responda.
        await tester.pumpWidget(const MaterialApp(home: SizedBox()));
        compuerta.abrir();
        await esperarRed(tester);

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('recargar() sobre una pestaña ya desmontada no hace nada', (
      tester,
    ) async {
      servirValuacion(inventario);
      final llave = GlobalKey<ValuacionTabState>();
      await abrir(tester, llave: llave);
      final estado = llave.currentState!;
      final antes = consultas().length;

      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      estado.recargar();
      await esperarRed(tester);

      expect(tester.takeException(), isNull);
      expect(consultas(), hasLength(antes));
    });

    testWidgets(
      'activar el filtro dos veces antes de que se pinte abre una sola hoja',
      (tester) async {
        servirValuacion(inventario);
        servirCatalogos();
        await abrir(tester);

        // Un lector de pantalla puede activar el chip dos veces seguidas, sin
        // que entre un cuadro de por medio.
        final chip = tester.widget<ChipFiltro>(find.byType(ChipFiltro).first);
        chip.onTap!();
        chip.onTap!();
        await tester.pump(const Duration(milliseconds: 400));
        await esperarRed(tester);

        expect(find.byType(BottomSheet), findsOneWidget);
        expect(api.de('GET', ApiConstants.productos), hasLength(1));
      },
    );

    testWidgets(
      'al cambiar de pestaña conserva filtros, pastilla y lo cargado',
      (tester) async {
        servirValuacion(inventario);
        servirCatalogos();
        tester.view.physicalSize = const Size(411, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: sesionConPermisos(permisosDeValuacion),
            child: MaterialApp(
              home: DefaultTabController(
                length: 2,
                child: Scaffold(
                  appBar: AppBar(
                    bottom: const TabBar(
                      tabs: [
                        Tab(text: 'Pestaña A'),
                        Tab(text: 'Pestaña B'),
                      ],
                    ),
                  ),
                  body: const TabBarView(
                    children: [
                      ValuacionTab(),
                      Center(child: Text('otra pestana')),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await esperarRed(tester);
        await elegirEnHoja(
          tester,
          chip: 'Todos los productos',
          opcion: 'Banda en V tipo 2',
        );
        await tester.tap(find.text('Ocultar existencias en cero'));
        await tester.pump();
        final antes = consultas().length;

        await tester.tap(find.text('Pestaña B'));
        await tester.pumpAndSettle();
        expect(find.text('otra pestana'), findsOneWidget);

        await tester.tap(find.text('Pestaña A'));
        await tester.pumpAndSettle();

        // Sigue el producto elegido y la pastilla quitada, sin pedir nada.
        expect(find.text('Banda en V tipo 2'), findsWidgets);
        expect(
          tester.widget<FilterChip>(find.byType(FilterChip)).selected,
          isFalse,
        );
        expect(find.text('PRD-0026 · Almacén Villahermosa'), findsOneWidget);
        expect(consultas(), hasLength(antes));
      },
    );
  });
}

/// Un cliente HTTP al que no le llega ninguna respuesta (sin red, servidor
/// caido): lanza el mismo error de conexion que Dio en un telefono.
class _SinRed implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    throw DioException(
      requestOptions: options,
      type: DioExceptionType.connectionError,
      error: 'sin red',
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Deja pasar las peticiones al backend simulado, salvo las que [retener]
/// marca: esas esperan a que la prueba llame a [abrir]. Sirve para que una
/// respuesta vieja llegue DESPUES de otra mas reciente.
class _ConCompuerta implements HttpClientAdapter {
  _ConCompuerta(this._base, this._retener);

  final ApiFalsa _base;
  final bool Function(RequestOptions) _retener;
  final _compuerta = Completer<void>();

  void abrir() => _compuerta.complete();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (_retener(options)) await _compuerta.future;
    return _base.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}
