import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novaerpmobile/core/auth/permisos.dart';
import 'package:novaerpmobile/core/config/api_constants.dart';
import 'package:novaerpmobile/core/config/app_colors.dart';
import 'package:novaerpmobile/core/network/api_client.dart';
import 'package:novaerpmobile/core/utils/decimal.dart';
import 'package:novaerpmobile/models/inventario.dart';
import 'package:novaerpmobile/screens/inventory/widgets/chip_filtro.dart';
import 'package:novaerpmobile/screens/inventory/widgets/stock_tab.dart';
import 'package:provider/provider.dart';

import 'ayuda/api_falsa.dart';

/// HU63: consulta de stock actual y disponible (pestana Stock).
///
/// Todo contra el backend simulado de `ayuda/api_falsa.dart`; las filas de
/// ejemplo copian la forma real de `GET /api/inventario/stock-disponible/`
/// (sku, producto y almacen por nombre; cantidad, reservado y disponible como
/// cadenas con tres decimales).
void main() {
  late ApiFalsa api;

  setUp(() => api = ApiFalsa.instalar());
  tearDown(ApiFalsa.restaurar);

  const criterio = 'No fue posible consultar el stock del producto.';

  // ---------------------------------------------------------------- datos

  Map<String, dynamic> fila(
    String sku,
    String producto,
    String almacen,
    String cantidad,
    String reservado,
    String disponible,
  ) => {
    'sku': sku,
    'producto': producto,
    'almacen': almacen,
    'cantidad': cantidad,
    'reservado': reservado,
    'disponible': disponible,
  };

  Map<String, dynamic> producto(
    String id,
    String sku,
    String nombre, {
    bool activo = true,
  }) => {
    'id': id,
    'sku': sku,
    'nombre': nombre,
    'descripcion': null,
    'costo_referencia': '1.0000',
    'precio_venta': '2.0000',
    'stock_minimo': '0.000',
    'activo': activo,
  };

  Map<String, dynamic> almacen(
    String id,
    String nombre, {
    bool activo = true,
  }) => {'id': id, 'nombre': nombre, 'ubicacion': null, 'activo': activo};

  // Ids del catalogo simulado: el backend traduce producto_id a sku y
  // almacen_id al nombre del almacen.
  const skuPorProducto = {
    'p-bomba': 'EJ-001',
    'p-banda': 'PRD-0026',
    'p-viejo': 'VIEJO-1',
  };
  const almacenPorId = {
    'a-sur': 'Almacén Ejemplo Sur',
    'a-tepic': 'Almacén Tepic',
  };

  final bomba = fila(
    'EJ-001',
    'Bomba centrífuga 1/2 HP',
    'Almacén Ejemplo Sur',
    '35.000',
    '0.000',
    '35.000',
  );
  final bandaTepic = fila(
    'PRD-0026',
    'Banda en V tipo 2',
    'Almacén Tepic',
    '5.000',
    '0.000',
    '5.000',
  );
  final bandaVilla = fila(
    'PRD-0026',
    'Banda en V tipo 2',
    'Almacén Villahermosa',
    '0.000',
    '0.000',
    '0.000',
  );
  final transportadora = fila(
    'EJ-017',
    'Banda transportadora 1 HP',
    'Tienda Ejemplo Centro',
    '140.000',
    '12.500',
    '127.500',
  );

  /// Simula `GET stock-disponible`: filtra por producto_id y almacen_id y
  /// pagina de verdad (page y page_size, 20 por defecto como el backend).
  void servirStock(List<Map<String, dynamic>> Function() filas) {
    api.en('GET', ApiConstants.stockDisponible, (p) {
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
        producto('p-viejo', 'VIEJO-1', 'Tornillo descontinuado', activo: false),
      ]),
    );
    api.responde(
      'GET',
      ApiConstants.almacenes,
      ApiFalsa.pagina([
        almacen('a-sur', 'Almacén Ejemplo Sur'),
        almacen('a-tepic', 'Almacén Tepic'),
        almacen('a-cerrado', 'Almacén cerrado', activo: false),
      ]),
    );
  }

  List<Peticion> consultasDeStock() =>
      api.de('GET', ApiConstants.stockDisponible);

  // -------------------------------------------------------------- ayudas

  const permisosDeStock = [
    Permisos.stockLeer,
    Permisos.productosLeer,
    Permisos.almacenesLeer,
  ];

  Future<void> abrir(
    WidgetTester tester, {
    Iterable<String> permisos = permisosDeStock,
    GlobalKey<StockTabState>? llave,
  }) async {
    // Pantalla de telefono: es donde se usa.
    tester.view.physicalSize = const Size(411, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: sesionConPermisos(permisos),
        child: MaterialApp(
          home: Scaffold(body: StockTab(key: llave)),
        ),
      ),
    );
    await esperarRed(tester);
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
    // La hoja se cierra y la lista vuelve a pedir su primera pagina.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await esperarRed(tester);
  }

  Future<void> cambiarVista(WidgetTester tester, String vista) async {
    await tester.tap(find.text(vista));
    await tester.pump();
    await esperarRed(tester);
  }

  /// La tarjeta "Total del producto" (el `Material` mas cercano a su titulo).
  Finder tarjetaTotal() => find
      .ancestor(
        of: find.text('Total del producto'),
        matching: find.byType(Material),
      )
      .first;

  double contraste(Color a, Color b) {
    final claro = a.computeLuminance() > b.computeLuminance() ? a : b;
    final oscuro = identical(claro, a) ? b : a;
    return (claro.computeLuminance() + 0.05) /
        (oscuro.computeLuminance() + 0.05);
  }

  // ------------------------------------------------------- logica pura

  group('sumarExistencias', () {
    StockDisponible stock(String cantidad, String reservado, String disp) =>
        StockDisponible.fromJson(
          fila('A', 'P', 'X', cantidad, reservado, disp),
        );

    test(
      'suma exacta de decimales (0.1 + 0.2 es 0.3, no 0.30000000000000004)',
      () {
        final t = sumarExistencias([
          stock('0.100', '0.100', '0.000'),
          stock('0.200', '0.050', '0.150'),
        ]);

        expect(t.fisico, Decimal.parse('0.3'));
        expect(t.reservado, Decimal.parse('0.15'));
        expect(t.disponible, Decimal.parse('0.15'));
        expect(t.fisico.toString(), '0.300');
      },
    );

    test('no pierde precision con cifras de 9 enteros y 3 decimales', () {
      final t = sumarExistencias([
        stock('999999999.999', '0.000', '999999999.999'),
        stock('0.001', '0.000', '0.001'),
      ]);

      expect(t.fisico.toString(), '1000000000.000');
    });

    test('sin filas todo queda en cero', () {
      final t = sumarExistencias(const []);

      expect(t.fisico.esCero, isTrue);
      expect(t.reservado.esCero, isTrue);
      expect(t.disponible.esCero, isTrue);
    });

    test('un disponible negativo (reservado mayor que el fisico) resta', () {
      final t = sumarExistencias([
        stock('1.000', '4.000', '-3.000'),
        stock('10.000', '0.000', '10.000'),
      ]);

      expect(t.disponible, Decimal.parse('7'));
    });
  });

  group('consolidarStock', () {
    StockDisponible stock(Map<String, dynamic> f) =>
        StockDisponible.fromJson(f);

    test('agrupa por SKU, suma cada grupo y conserva el orden de llegada', () {
      final grupos = consolidarStock([
        stock(bandaTepic),
        stock(bandaVilla),
        stock(fila('EJ-001', 'Bomba', 'Norte', '10.500', '2.250', '8.250')),
        stock(fila('EJ-001', 'Bomba', 'Este', '0.125', '0.000', '0.125')),
      ]);

      expect(grupos.map((g) => g.sku), ['PRD-0026', 'EJ-001']);
      expect(grupos[0].producto, 'Banda en V tipo 2');
      expect(grupos[0].almacenes.map((f) => f.almacen), [
        'Almacén Tepic',
        'Almacén Villahermosa',
      ]);
      expect(grupos[0].totales.fisico, Decimal.parse('5'));
      expect(grupos[1].totales.fisico, Decimal.parse('10.625'));
      expect(grupos[1].totales.reservado, Decimal.parse('2.25'));
      expect(grupos[1].totales.disponible, Decimal.parse('8.375'));
    });

    test(
      'dos productos con el mismo nombre pero distinto SKU no se mezclan',
      () {
        final grupos = consolidarStock([
          stock(fila('A-1', 'Tornillo', 'Norte', '1.000', '0.000', '1.000')),
          stock(fila('A-2', 'Tornillo', 'Norte', '2.000', '0.000', '2.000')),
        ]);

        expect(grupos, hasLength(2));
      },
    );

    test('sin filas no hay grupos', () {
      expect(consolidarStock(const []), isEmpty);
    });
  });

  // ------------------------------------------------------ vista por almacen

  group('Por almacén', () {
    testWidgets('pide la primera página sin filtros ni parámetros vacíos', (
      tester,
    ) async {
      servirStock(() => [bandaTepic]);
      await abrir(tester);

      expect(consultasDeStock(), hasLength(1));
      expect(consultasDeStock().single.query, {'page': '1'});
      expect(find.text('Por almacén'), findsOneWidget);
      expect(find.text('Consolidado'), findsOneWidget);
    });

    testWidgets('los filtros quedan alineados al margen izquierdo', (
      tester,
    ) async {
      servirStock(() => [bandaTepic]);
      servirCatalogos();
      await abrir(tester);
      expect(tester.getTopLeft(find.byType(ChipFiltro).first).dx, 16);

      // Con un nombre largo los chips pasan a dos renglones, igual de alineados.
      await elegirEnHoja(
        tester,
        chip: 'Todos los productos',
        opcion: 'Bomba centrífuga 1/2 HP',
      );
      expect(tester.getTopLeft(find.byType(ChipFiltro).first).dx, 16);
      expect(tester.getTopLeft(find.byType(ChipFiltro).last).dx, 16);
    });

    testWidgets('el selector de vista usa la tipografía del tema', (
      tester,
    ) async {
      servirStock(() => [bandaTepic]);
      await abrir(tester);

      final contexto = tester.element(find.text('Por almacén'));
      expect(
        DefaultTextStyle.of(contexto).style.fontFamily,
        Theme.of(contexto).textTheme.labelLarge!.fontFamily,
      );
    });

    testWidgets(
      'cada fila muestra producto, SKU y almacén, el disponible y siempre físico y reservado',
      (tester) async {
        servirStock(() => [bandaTepic, transportadora]);
        await abrir(tester);

        expect(find.text('Banda en V tipo 2'), findsOneWidget);
        expect(find.text('PRD-0026 · Almacén Tepic'), findsOneWidget);
        expect(find.text('Físico 5 · Reservado 0'), findsOneWidget);

        expect(find.text('Banda transportadora 1 HP'), findsOneWidget);
        expect(find.text('EJ-017 · Tienda Ejemplo Centro'), findsOneWidget);
        expect(find.text('127.5'), findsOneWidget, reason: 'el disponible');
        expect(find.text('Físico 140 · Reservado 12.5'), findsOneWidget);
        expect(find.text('Disponible'), findsNWidgets(2));
        expect(find.text('Sin disponible'), findsNothing);
      },
    );

    testWidgets('disponible en cero o negativo se marca como Sin disponible', (
      tester,
    ) async {
      servirStock(
        () => [
          fila('A-1', 'Tornillo', 'Norte', '3.000', '3.000', '0.000'),
          fila('A-2', 'Tuerca', 'Sur', '1.000', '4.000', '-3.000'),
          fila('A-3', 'Clavo', 'Norte', '10.000', '0.000', '10.000'),
        ],
      );
      await abrir(tester);

      expect(find.text('Sin disponible'), findsNWidgets(2));
      expect(find.text('Disponible'), findsOneWidget);
      expect(find.text('-3'), findsOneWidget);

      // El aviso se distingue de lo normal y se lee: contraste de texto normal
      // (4.5:1) sobre el blanco y sobre el fondo de la pantalla.
      final aviso = tester
          .widget<Text>(find.text('Sin disponible').first)
          .style!
          .color!;
      expect(aviso, isNot(AppColors.black));
      expect(contraste(aviso, AppColors.white), greaterThanOrEqualTo(4.5));
      expect(contraste(aviso, AppColors.background), greaterThanOrEqualTo(4.5));
    });

    testWidgets('ningún texto de la pestaña es menor a 12 puntos', (
      tester,
    ) async {
      servirStock(() => [bandaTepic, bandaVilla, transportadora]);
      servirCatalogos();
      await abrir(tester);
      await elegirEnHoja(
        tester,
        chip: 'Todos los productos',
        opcion: 'Banda en V tipo 2',
      );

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
    });

    testWidgets('sin existencias muestra su mensaje', (tester) async {
      servirStock(() => []);
      await abrir(tester);

      expect(find.text('Aún no hay existencias registradas.'), findsOneWidget);
      expect(find.text('Reintentar'), findsNothing);
    });

    testWidgets(
      'el backend vacío con filtros dice que no hay para los filtros',
      (tester) async {
        servirStock(() => [bandaTepic]);
        servirCatalogos();
        await abrir(tester);
        await elegirEnHoja(
          tester,
          chip: 'Todos los productos',
          opcion: 'Bomba centrífuga 1/2 HP',
        );

        expect(
          find.text('No hay existencias para los filtros elegidos.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('filtrar por producto manda producto_id y la x lo quita', (
      tester,
    ) async {
      servirStock(() => [bomba, bandaTepic, bandaVilla]);
      servirCatalogos();
      await abrir(tester);
      expect(find.text('Bomba centrífuga 1/2 HP'), findsOneWidget);
      expect(find.text('Banda en V tipo 2'), findsNWidgets(2));

      await elegirEnHoja(
        tester,
        chip: 'Todos los productos',
        opcion: 'Banda en V tipo 2',
      );

      expect(consultasDeStock().last.query['producto_id'], 'p-banda');
      expect(consultasDeStock().last.query['page'], '1');
      expect(consultasDeStock().last.query.containsKey('almacen_id'), isFalse);
      // Queda el chip con el nombre elegido y solo las filas de ese producto.
      expect(find.text('Todos los productos'), findsNothing);
      expect(find.text('PRD-0026 · Almacén Tepic'), findsOneWidget);
      expect(find.text('EJ-001 · Almacén Ejemplo Sur'), findsNothing);

      await tester.tap(find.byTooltip('Quitar filtro'));
      await tester.pump();
      await esperarRed(tester);

      expect(consultasDeStock().last.query.containsKey('producto_id'), isFalse);
      expect(find.text('Todos los productos'), findsOneWidget);
      expect(find.text('EJ-001 · Almacén Ejemplo Sur'), findsOneWidget);
    });

    testWidgets(
      'filtrar por almacén manda almacen_id y se combina con el producto',
      (tester) async {
        servirStock(() => [bomba, bandaTepic, bandaVilla]);
        servirCatalogos();
        await abrir(tester);

        await elegirEnHoja(
          tester,
          chip: 'Todos los almacenes',
          opcion: 'Almacén Tepic',
        );
        expect(consultasDeStock().last.query['almacen_id'], 'a-tepic');
        expect(
          consultasDeStock().last.query.containsKey('producto_id'),
          isFalse,
        );
        expect(find.text('Banda en V tipo 2'), findsOneWidget);
        expect(find.text('Bomba centrífuga 1/2 HP'), findsNothing);

        await elegirEnHoja(
          tester,
          chip: 'Todos los productos',
          opcion: 'Banda en V tipo 2',
        );
        final ultima = consultasDeStock().last.query;
        expect(ultima['almacen_id'], 'a-tepic');
        expect(ultima['producto_id'], 'p-banda');
      },
    );

    testWidgets('los selectores ofrecen también descontinuados e inactivos', (
      tester,
    ) async {
      servirStock(() => [bandaTepic]);
      servirCatalogos();
      await abrir(tester);

      await tester.tap(find.text('Todos los productos'));
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);
      // Sin `activo`: el historial de un producto descontinuado tambien se
      // consulta.
      expect(
        api
            .de('GET', ApiConstants.productos)
            .single
            .query
            .containsKey('activo'),
        isFalse,
      );
      expect(find.text('VIEJO-1 · Descontinuado'), findsOneWidget);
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
      expect(find.text('Almacén cerrado'), findsOneWidget);
    });

    testWidgets(
      'con un producto elegido, el total del producto es la suma exacta',
      (tester) async {
        servirStock(
          () => [
            fila(
              'EJ-001',
              'Bomba centrífuga 1/2 HP',
              'Norte',
              '10.500',
              '2.250',
              '8.250',
            ),
            fila(
              'EJ-001',
              'Bomba centrífuga 1/2 HP',
              'Sur',
              '35.000',
              '0.000',
              '35.000',
            ),
            fila(
              'EJ-001',
              'Bomba centrífuga 1/2 HP',
              'Este',
              '0.125',
              '0.000',
              '0.125',
            ),
            bandaTepic,
          ],
        );
        servirCatalogos();
        await abrir(tester);
        expect(find.text('Total del producto'), findsNothing);

        await elegirEnHoja(
          tester,
          chip: 'Todos los productos',
          opcion: 'Bomba centrífuga 1/2 HP',
        );

        final tarjeta = tarjetaTotal();
        expect(find.text('Total del producto'), findsOneWidget);
        expect(
          find.descendant(
            of: tarjeta,
            matching: find.text('Bomba centrífuga 1/2 HP · 3 almacenes'),
          ),
          findsOneWidget,
        );
        // 10.5 + 35 + 0.125, 2.25 + 0 + 0 y 8.25 + 35 + 0.125.
        expect(
          find.descendant(of: tarjeta, matching: find.text('45.625')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: tarjeta, matching: find.text('2.25')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: tarjeta, matching: find.text('43.375')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: tarjeta, matching: find.text('Físico')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: tarjeta, matching: find.text('Reservado')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: tarjeta, matching: find.text('Disponible')),
          findsOneWidget,
        );
        // Cabe en una pagina: el total sale de las filas, sin otra consulta.
        expect(
          consultasDeStock().where((p) => p.query['page_size'] == '100'),
          isEmpty,
        );
      },
    );

    testWidgets(
      'producto sin movimientos: el total es cero y avisa que no hay disponible',
      (tester) async {
        servirStock(() => [bandaTepic]);
        servirCatalogos();
        await abrir(tester);

        await elegirEnHoja(
          tester,
          chip: 'Todos los productos',
          opcion: 'Bomba centrífuga 1/2 HP',
        );

        final tarjeta = tarjetaTotal();
        expect(
          find.descendant(
            of: tarjeta,
            matching: find.text(
              'Bomba centrífuga 1/2 HP · sin existencias registradas',
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: tarjeta, matching: find.text('Sin disponible')),
          findsOneWidget,
        );
      },
    );

    testWidgets('con producto y almacén el total indica el almacén', (
      tester,
    ) async {
      servirStock(() => [bomba, bandaTepic, bandaVilla]);
      servirCatalogos();
      await abrir(tester);

      await elegirEnHoja(
        tester,
        chip: 'Todos los almacenes',
        opcion: 'Almacén Tepic',
      );
      await elegirEnHoja(
        tester,
        chip: 'Todos los productos',
        opcion: 'Banda en V tipo 2',
      );

      expect(
        find.descendant(
          of: tarjetaTotal(),
          matching: find.text('Banda en V tipo 2 · Almacén Tepic'),
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      'si el producto ocupa más de una página, el total usa la carga completa',
      (tester) async {
        final muchas = [
          for (var i = 1; i <= 25; i++)
            fila(
              'EJ-001',
              'Bomba centrífuga 1/2 HP',
              'Almacén $i',
              '2.500',
              '0.500',
              '2.000',
            ),
        ];
        servirStock(() => muchas);
        servirCatalogos();
        await abrir(tester);

        await elegirEnHoja(
          tester,
          chip: 'Todos los productos',
          opcion: 'Bomba centrífuga 1/2 HP',
        );

        // La lista trajo 20 de 25: el total no puede salir de ahi.
        final completas = consultasDeStock().where(
          (p) =>
              p.query['page_size'] == '100' &&
              p.query['producto_id'] == 'p-bomba',
        );
        expect(completas, hasLength(1));
        final tarjeta = tarjetaTotal();
        expect(
          find.descendant(
            of: tarjeta,
            matching: find.text('Bomba centrífuga 1/2 HP · 25 almacenes'),
          ),
          findsOneWidget,
        );
        // 25 x 2.5, 25 x 0.5 y 25 x 2.
        expect(
          find.descendant(of: tarjeta, matching: find.text('62.5')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: tarjeta, matching: find.text('12.5')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: tarjeta, matching: find.text('50')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'si la carga completa del total falla, la tarjeta avisa y reintenta',
      (tester) async {
        final muchas = [
          for (var i = 1; i <= 25; i++)
            fila(
              'EJ-001',
              'Bomba centrífuga 1/2 HP',
              'Almacén $i',
              '2.500',
              '0.500',
              '2.000',
            ),
        ];
        var completaFalla = true;
        api.en('GET', ApiConstants.stockDisponible, (p) {
          if (p.query['page_size'] == '100') {
            return completaFalla
                ? const Respuesta(500, {'detail': 'boom'})
                : Respuesta(200, ApiFalsa.pagina(muchas));
          }
          return Respuesta(200, {
            'count': 25,
            'page': 1,
            'page_size': 20,
            'num_pages': 2,
            'results': muchas.take(20).toList(),
          });
        });
        servirCatalogos();
        await abrir(tester);
        await elegirEnHoja(
          tester,
          chip: 'Todos los productos',
          opcion: 'Bomba centrífuga 1/2 HP',
        );

        // La lista sigue util; solo la tarjeta explica que no pudo sumar.
        expect(find.text('Almacén 1'), findsNothing);
        expect(find.text('EJ-001 · Almacén 1'), findsOneWidget);
        final tarjeta = tarjetaTotal();
        expect(
          find.descendant(of: tarjeta, matching: find.text(criterio)),
          findsOneWidget,
        );

        completaFalla = false;
        await tester.tap(
          find.descendant(of: tarjeta, matching: find.text('Reintentar')),
        );
        await tester.pump();
        await esperarRed(tester);

        expect(
          find.descendant(of: tarjetaTotal(), matching: find.text(criterio)),
          findsNothing,
        );
        expect(
          find.descendant(of: tarjetaTotal(), matching: find.text('50')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'si falla la consulta muestra el texto del criterio y reintentar',
      (tester) async {
        api.responde('GET', ApiConstants.stockDisponible, {
          'detail': 'boom',
        }, estado: 500);
        await abrir(tester);

        expect(find.text(criterio), findsOneWidget);
        // La causa va en su propia linea, igual que en la vista Consolidado.
        expect(find.text('Intente de nuevo en unos minutos.'), findsOneWidget);
        expect(find.text('Reintentar'), findsOneWidget);
        // Los filtros y la vista no desaparecen con el error.
        expect(find.text('Todos los productos'), findsOneWidget);
        expect(find.text('Todos los almacenes'), findsOneWidget);
        expect(find.text('Por almacén'), findsOneWidget);

        servirStock(() => [bandaTepic]);
        await tester.tap(find.text('Reintentar'));
        await tester.pump();
        await esperarRed(tester);

        expect(find.text(criterio), findsNothing);
        expect(find.text('Intente de nuevo en unos minutos.'), findsNothing);
        expect(find.text('Banda en V tipo 2'), findsOneWidget);
      },
    );

    testWidgets(
      'sin permiso el servidor responde 403 y se explica sin reintentar',
      (tester) async {
        api.responde('GET', ApiConstants.stockDisponible, {
          'detail': 'No cuenta con permisos para esta operacion',
          'permiso_requerido': 'inventario:stock:leer',
        }, estado: 403);
        await abrir(tester);

        expect(find.text('Sin permiso para ver esto'), findsOneWidget);
        expect(find.text('Reintentar'), findsNothing);
      },
    );

    testWidgets(
      'recargar() vuelve a pedir la primera página y pinta lo nuevo',
      (tester) async {
        var filas = [bandaTepic];
        servirStock(() => filas);
        final llave = GlobalKey<StockTabState>();
        await abrir(tester, llave: llave);
        expect(consultasDeStock(), hasLength(1));
        expect(find.text('Físico 5 · Reservado 0'), findsOneWidget);

        // Un movimiento deja la existencia en 12.
        filas = [
          fila(
            'PRD-0026',
            'Banda en V tipo 2',
            'Almacén Tepic',
            '12.000',
            '0.000',
            '12.000',
          ),
        ];
        llave.currentState!.recargar();
        await tester.pump();
        await esperarRed(tester);

        expect(consultasDeStock(), hasLength(2));
        expect(consultasDeStock().last.query['page'], '1');
        expect(find.text('Físico 12 · Reservado 0'), findsOneWidget);
        expect(find.text('Físico 5 · Reservado 0'), findsNothing);
      },
    );

    testWidgets('recargar() conserva los filtros elegidos', (tester) async {
      servirStock(() => [bomba, bandaTepic]);
      servirCatalogos();
      final llave = GlobalKey<StockTabState>();
      await abrir(tester, llave: llave);
      await elegirEnHoja(
        tester,
        chip: 'Todos los productos',
        opcion: 'Banda en V tipo 2',
      );

      llave.currentState!.recargar();
      await tester.pump();
      await esperarRed(tester);

      expect(consultasDeStock().last.query['producto_id'], 'p-banda');
      expect(find.text('Banda en V tipo 2'), findsNWidgets(2)); // chip + fila
    });

    testWidgets(
      'al deslizar para actualizar se vuelve a pedir y se recalcula el total',
      (tester) async {
        var filas = [bandaTepic];
        servirStock(() => filas);
        servirCatalogos();
        await abrir(tester);
        await elegirEnHoja(
          tester,
          chip: 'Todos los productos',
          opcion: 'Banda en V tipo 2',
        );
        expect(
          find.descendant(of: tarjetaTotal(), matching: find.text('5')),
          findsWidgets,
        );

        filas = [
          fila(
            'PRD-0026',
            'Banda en V tipo 2',
            'Almacén Tepic',
            '8.000',
            '1.000',
            '7.000',
          ),
        ];
        await tester.fling(
          find.text('PRD-0026 · Almacén Tepic'),
          const Offset(0, 400),
          1000,
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await esperarRed(tester);
        await tester.pump(const Duration(seconds: 1));

        expect(
          find.descendant(of: tarjetaTotal(), matching: find.text('8')),
          findsOneWidget,
          reason: 'el fisico nuevo',
        );
        expect(
          find.descendant(of: tarjetaTotal(), matching: find.text('7')),
          findsOneWidget,
          reason: 'el disponible nuevo',
        );
      },
    );
  });

  // -------------------------------------------------------- vista consolidada

  group('Consolidado', () {
    final consolidadas = [
      bandaTepic,
      bandaVilla,
      fila(
        'EJ-001',
        'Bomba centrífuga 1/2 HP',
        'Almacén Norte',
        '10.500',
        '2.250',
        '8.250',
      ),
      bomba,
      fila(
        'EJ-001',
        'Bomba centrífuga 1/2 HP',
        'Almacén Este',
        '0.125',
        '0.000',
        '0.125',
      ),
    ];

    testWidgets(
      'una fila por producto con los totales exactos de sus almacenes',
      (tester) async {
        servirStock(() => consolidadas);
        await abrir(tester);
        await cambiarVista(tester, 'Consolidado');

        // Pide TODAS las filas de golpe (100 por pagina), no la lista paginada.
        final ultima = consultasDeStock().last;
        expect(ultima.query['page_size'], '100');
        expect(ultima.query['page'], '1');

        expect(find.text('Banda en V tipo 2'), findsOneWidget);
        expect(find.text('PRD-0026 · 2 almacenes'), findsOneWidget);
        expect(find.text('Físico 5 · Reservado 0'), findsOneWidget);

        expect(find.text('Bomba centrífuga 1/2 HP'), findsOneWidget);
        expect(find.text('EJ-001 · 3 almacenes'), findsOneWidget);
        // 10.5 + 35 + 0.125, 2.25 y 8.25 + 35 + 0.125.
        expect(find.text('Físico 45.625 · Reservado 2.25'), findsOneWidget);
        expect(find.text('43.375'), findsOneWidget);
        // El desglose esta plegado hasta tocar.
        expect(find.text('Almacén Norte'), findsNothing);
      },
    );

    testWidgets('al tocar un producto se despliega el desglose por almacén', (
      tester,
    ) async {
      servirStock(() => consolidadas);
      await abrir(tester);
      await cambiarVista(tester, 'Consolidado');

      await tester.tap(find.text('Bomba centrífuga 1/2 HP'));
      await tester.pumpAndSettle();

      expect(find.text('Almacén Norte'), findsOneWidget);
      expect(find.text('Almacén Ejemplo Sur'), findsOneWidget);
      expect(find.text('Almacén Este'), findsOneWidget);
      // Cada almacen con su fisico, reservado y disponible.
      expect(find.text('Físico 10.5 · Reservado 2.25'), findsOneWidget);
      expect(find.text('Físico 35 · Reservado 0'), findsOneWidget);
      expect(find.text('Físico 0.125 · Reservado 0'), findsOneWidget);

      await tester.tap(find.text('Bomba centrífuga 1/2 HP'));
      await tester.pumpAndSettle();
      expect(find.text('Almacén Norte'), findsNothing);
    });

    testWidgets('recorre todas las páginas y suma también la segunda', (
      tester,
    ) async {
      // 130 filas de un mismo producto en dos paginas de 100.
      final filas = [
        for (var i = 1; i <= 130; i++)
          fila(
            'EJ-001',
            'Bomba centrífuga 1/2 HP',
            'Almacén $i',
            '1.500',
            '0.500',
            '1.000',
          ),
      ];
      servirStock(() => filas);
      await abrir(tester);
      await cambiarVista(tester, 'Consolidado');

      final completas = consultasDeStock().where(
        (p) => p.query['page_size'] == '100',
      );
      expect(completas.map((p) => p.query['page']), ['1', '2']);
      // 130 x 1.5 = 195, 130 x 0.5 = 65 y 130 x 1 = 130.
      expect(find.text('EJ-001 · 130 almacenes'), findsOneWidget);
      expect(find.text('Físico 195 · Reservado 65'), findsOneWidget);
      expect(find.text('130'), findsWidgets);
    });

    testWidgets(
      'con un producto elegido hay una sola fila abierta y la tarjeta de total',
      (tester) async {
        servirStock(() => consolidadas);
        servirCatalogos();
        await abrir(tester);
        await cambiarVista(tester, 'Consolidado');
        await elegirEnHoja(
          tester,
          chip: 'Todos los productos',
          opcion: 'Bomba centrífuga 1/2 HP',
        );

        final ultima = consultasDeStock().last.query;
        expect(ultima['producto_id'], 'p-bomba');
        expect(ultima['page_size'], '100');

        // La tarjeta de total y el desglose a la vista, sin tocar nada.
        final tarjeta = tarjetaTotal();
        expect(
          find.descendant(
            of: tarjeta,
            matching: find.text('Bomba centrífuga 1/2 HP · 3 almacenes'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: tarjeta, matching: find.text('45.625')),
          findsOneWidget,
        );
        expect(find.text('Almacén Norte'), findsOneWidget);
        expect(find.text('Almacén Este'), findsOneWidget);
      },
    );

    testWidgets(
      'los filtros de producto y almacén se mandan igual que en la otra vista',
      (tester) async {
        servirStock(() => consolidadas);
        servirCatalogos();
        await abrir(tester);
        await cambiarVista(tester, 'Consolidado');

        await elegirEnHoja(
          tester,
          chip: 'Todos los almacenes',
          opcion: 'Almacén Tepic',
        );
        expect(consultasDeStock().last.query['almacen_id'], 'a-tepic');
        expect(consultasDeStock().last.query['page_size'], '100');
        expect(find.text('Banda en V tipo 2'), findsOneWidget);
        expect(find.text('Bomba centrífuga 1/2 HP'), findsNothing);

        await tester.tap(find.byTooltip('Quitar filtro'));
        await tester.pump();
        await esperarRed(tester);
        expect(
          consultasDeStock().last.query.containsKey('almacen_id'),
          isFalse,
        );
        expect(find.text('Bomba centrífuga 1/2 HP'), findsOneWidget);
      },
    );

    testWidgets(
      'cambiar de vista conserva los filtros y vuelve a pedir lo suyo',
      (tester) async {
        servirStock(() => consolidadas);
        servirCatalogos();
        await abrir(tester);
        await elegirEnHoja(
          tester,
          chip: 'Todos los productos',
          opcion: 'Banda en V tipo 2',
        );

        await cambiarVista(tester, 'Consolidado');
        expect(consultasDeStock().last.query['producto_id'], 'p-banda');
        expect(consultasDeStock().last.query['page_size'], '100');

        await cambiarVista(tester, 'Por almacén');
        expect(consultasDeStock().last.query['producto_id'], 'p-banda');
        expect(consultasDeStock().last.query.containsKey('page_size'), isFalse);
        expect(find.text('PRD-0026 · Almacén Tepic'), findsOneWidget);
        expect(find.text('PRD-0026 · Almacén Villahermosa'), findsOneWidget);
      },
    );

    testWidgets(
      'un producto sin disponible se marca también en la vista consolidada',
      (tester) async {
        servirStock(
          () => [
            fila('A-3', 'Clavo', 'Norte', '10.000', '0.000', '10.000'),
            fila('A-1', 'Tornillo', 'Norte', '3.000', '3.000', '0.000'),
            fila('A-1', 'Tornillo', 'Sur', '2.000', '2.000', '0.000'),
          ],
        );
        await abrir(tester);
        await cambiarVista(tester, 'Consolidado');

        // Solo el producto sin disponible lleva el aviso.
        expect(find.text('Sin disponible'), findsOneWidget);
        expect(find.text('Físico 5 · Reservado 5'), findsOneWidget);

        // Y tambien cada uno de sus almacenes al abrir el desglose.
        await tester.tap(find.text('Tornillo'));
        await tester.pumpAndSettle();
        expect(find.text('Sin disponible'), findsNWidgets(3));
      },
    );

    testWidgets('sin existencias muestra su mensaje', (tester) async {
      servirStock(() => []);
      await abrir(tester);
      await cambiarVista(tester, 'Consolidado');

      expect(find.text('Aún no hay existencias registradas.'), findsOneWidget);
    });

    testWidgets('si falla muestra el criterio, la causa y reintentar', (
      tester,
    ) async {
      servirStock(() => consolidadas);
      await abrir(tester);
      api.responde('GET', ApiConstants.stockDisponible, {
        'detail': 'boom',
      }, estado: 500);
      await cambiarVista(tester, 'Consolidado');

      expect(find.text(criterio), findsOneWidget);
      expect(find.text('Intente de nuevo en unos minutos.'), findsOneWidget);
      expect(find.text('Reintentar'), findsOneWidget);
      // Los filtros y el selector de vista siguen a la vista.
      expect(find.text('Todos los productos'), findsOneWidget);
      expect(find.text('Consolidado'), findsOneWidget);

      servirStock(() => consolidadas);
      await tester.tap(find.text('Reintentar'));
      await tester.pump();
      await esperarRed(tester);

      expect(find.text(criterio), findsNothing);
      expect(find.text('EJ-001 · 3 almacenes'), findsOneWidget);
    });

    testWidgets('un error que no es de la API tampoco deja la vista girando', (
      tester,
    ) async {
      // Un sobre con `count` que no es numero: `Paginado.fromJson` lanza un
      // TypeError (no una ApiException) al leerlo.
      api.en('GET', ApiConstants.stockDisponible, (p) {
        return p.query['page_size'] == '100'
            ? const Respuesta(200, {
                'count': 'no es un numero',
                'page': 1,
                'num_pages': 1,
                'results': <Object>[],
              })
            : Respuesta(200, ApiFalsa.pagina([bandaTepic]));
      });
      await abrir(tester);
      await cambiarVista(tester, 'Consolidado');

      expect(find.text(criterio), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Reintentar'), findsOneWidget);
    });

    testWidgets(
      'sin red explica la causa y no enseña la dirección del servidor',
      (tester) async {
        servirStock(() => consolidadas);
        await abrir(tester);
        ApiClient.instancia.adaptadorParaPruebas = _SinRed();
        await cambiarVista(tester, 'Consolidado');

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
      servirStock(() => consolidadas);
      await abrir(tester);
      api.responde('GET', ApiConstants.stockDisponible, {
        'detail': 'No cuenta con permisos para esta operacion',
      }, estado: 403);
      await cambiarVista(tester, 'Consolidado');

      expect(find.text('Sin permiso para ver esto'), findsOneWidget);
      // La explicacion lleva la tilde que el servidor omite.
      expect(
        find.text('No cuenta con permisos para esta operación.'),
        findsOneWidget,
      );
      expect(find.text('Reintentar'), findsNothing);
    });

    testWidgets(
      'recargar() vuelve a pedir todas las filas con los filtros vigentes',
      (tester) async {
        var filas = [bandaTepic, transportadora];
        servirStock(() => filas);
        final llave = GlobalKey<StockTabState>();
        await abrir(tester, llave: llave);
        await cambiarVista(tester, 'Consolidado');
        final antes = consultasDeStock().length;
        expect(find.text('Físico 5 · Reservado 0'), findsOneWidget);

        filas = [
          fila(
            'PRD-0026',
            'Banda en V tipo 2',
            'Almacén Tepic',
            '9.000',
            '0.000',
            '9.000',
          ),
          transportadora,
        ];
        llave.currentState!.recargar();
        await tester.pump();
        await esperarRed(tester);

        expect(consultasDeStock().length, antes + 1);
        expect(consultasDeStock().last.query['page_size'], '100');
        expect(find.text('Físico 9 · Reservado 0'), findsOneWidget);
      },
    );

    testWidgets(
      'recargar() con la vista por almacén no deja datos viejos al pasar a consolidado',
      (tester) async {
        var filas = [bandaTepic, transportadora];
        servirStock(() => filas);
        final llave = GlobalKey<StockTabState>();
        await abrir(tester, llave: llave);
        await cambiarVista(tester, 'Consolidado');
        await cambiarVista(tester, 'Por almacén');

        filas = [
          fila(
            'PRD-0026',
            'Banda en V tipo 2',
            'Almacén Tepic',
            '1.000',
            '0.000',
            '1.000',
          ),
          transportadora,
        ];
        llave.currentState!.recargar();
        await tester.pump();
        await esperarRed(tester);
        await cambiarVista(tester, 'Consolidado');

        expect(find.text('Físico 1 · Reservado 0'), findsOneWidget);
        expect(find.text('Físico 5 · Reservado 0'), findsNothing);
      },
    );
  });

  // ------------------------------------------------------------ robustez

  group('robustez', () {
    testWidgets(
      'activar el filtro dos veces antes de que se pinte abre una sola hoja',
      (tester) async {
        servirStock(() => [bandaTepic]);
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
      'en la vista consolidada una respuesta vieja no pisa a la vigente',
      (tester) async {
        servirStock(() => [bomba, bandaTepic]);
        servirCatalogos();
        await abrir(tester);
        // La carga completa SIN producto (la primera) queda retenida; la del
        // producto responde al instante y, despues, llega la vieja.
        final compuerta = _ConCompuerta(
          api,
          (o) =>
              o.path == ApiConstants.stockDisponible &&
              o.uri.queryParameters['page_size'] == '100' &&
              !o.uri.queryParameters.containsKey('producto_id'),
        );
        ApiClient.instancia.adaptadorParaPruebas = compuerta;
        await tester.tap(find.text('Consolidado'));
        await tester.pump();

        await elegirEnHoja(
          tester,
          chip: 'Todos los productos',
          opcion: 'Banda en V tipo 2',
        );
        expect(find.text('Banda en V tipo 2'), findsWidgets);
        expect(find.text('Bomba centrífuga 1/2 HP'), findsNothing);

        compuerta.abrir();
        await esperarRed(tester);

        expect(find.text('Bomba centrífuga 1/2 HP'), findsNothing);
        expect(find.text('PRD-0026 · 1 almacén'), findsOneWidget);
      },
    );

    testWidgets('si la pestaña se cierra con la carga en vuelo no hay error', (
      tester,
    ) async {
      servirStock(() => [bandaTepic]);
      await abrir(tester);
      final compuerta = _ConCompuerta(
        api,
        (o) =>
            o.path == ApiConstants.stockDisponible &&
            o.uri.queryParameters['page_size'] == '100',
      );
      ApiClient.instancia.adaptadorParaPruebas = compuerta;
      await tester.tap(find.text('Consolidado'));
      await tester.pump();

      // Se cierra sesion (o se sale del modulo) antes de que responda.
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      compuerta.abrir();
      await esperarRed(tester);

      expect(tester.takeException(), isNull);
    });

    testWidgets('recargar() sobre una pestaña ya desmontada no hace nada', (
      tester,
    ) async {
      servirStock(() => [bandaTepic]);
      final llave = GlobalKey<StockTabState>();
      await abrir(tester, llave: llave);
      final estado = llave.currentState!;
      final antes = consultasDeStock().length;

      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      estado.recargar();
      await esperarRed(tester);

      expect(tester.takeException(), isNull);
      expect(consultasDeStock(), hasLength(antes));
    });

    testWidgets(
      'al llegar al final pide la página siguiente y deja margen para el botón +',
      (tester) async {
        servirStock(
          () => [
            for (var i = 1; i <= 30; i++)
              fila(
                'SKU-$i',
                'Producto $i',
                'Almacén Tepic',
                '1.000',
                '0.000',
                '1.000',
              ),
          ],
        );
        await abrir(tester);
        expect(consultasDeStock(), hasLength(1));
        expect(find.text('SKU-30 · Almacén Tepic'), findsNothing);

        await tester.drag(find.byType(ListView), const Offset(0, -3000));
        await tester.pump();
        await esperarRed(tester);
        await tester.drag(find.byType(ListView), const Offset(0, -3000));
        await tester.pumpAndSettle();

        expect(consultasDeStock().map((p) => p.query['page']), ['1', '2']);
        // La ultima fila queda por encima del margen de 88 puntos: el boton
        // flotante de la pantalla base no la tapa.
        final lista = tester.getRect(find.byType(ListView));
        final ultima = tester.getRect(find.text('SKU-30 · Almacén Tepic'));
        expect(ultima.bottom, lessThanOrEqualTo(lista.bottom - 88));
      },
    );

    testWidgets(
      'las filas y la tarjeta se anuncian completas a un lector de pantalla',
      (tester) async {
        final semantica = tester.ensureSemantics();
        servirStock(() => [bomba, bandaTepic]);
        servirCatalogos();
        await abrir(tester);
        await elegirEnHoja(
          tester,
          chip: 'Todos los productos',
          opcion: 'Bomba centrífuga 1/2 HP',
        );

        expect(
          find.bySemanticsLabel(
            RegExp(
              r'Bomba centrífuga 1/2 HP, SKU EJ-001, almacén Almacén Ejemplo Sur\. '
              r'Disponible 35\. Físico 35\. Reservado 0\.',
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(
            RegExp(
              r'Total del producto\. Bomba centrífuga 1/2 HP · 1 almacén\. '
              r'Disponible 35\. Físico 35\. Reservado 0\.',
            ),
          ),
          findsOneWidget,
        );
        semantica.dispose();
      },
    );
  });

  // ------------------------------------------------------ permisos y estado

  group('permisos y estado', () {
    testWidgets('sin leer productos ni almacenes no se ofrecen sus filtros', (
      tester,
    ) async {
      servirStock(() => [bandaTepic]);
      await abrir(tester, permisos: [Permisos.stockLeer]);

      expect(find.text('Todos los productos'), findsNothing);
      expect(find.text('Todos los almacenes'), findsNothing);
      // La consulta y las dos vistas siguen disponibles.
      expect(find.text('Banda en V tipo 2'), findsOneWidget);
      expect(find.text('Consolidado'), findsOneWidget);
    });

    testWidgets('con solo uno de los dos permisos se ofrece solo ese filtro', (
      tester,
    ) async {
      servirStock(() => [bandaTepic]);
      await abrir(
        tester,
        permisos: [Permisos.stockLeer, Permisos.productosLeer],
      );

      expect(find.text('Todos los productos'), findsOneWidget);
      expect(find.text('Todos los almacenes'), findsNothing);
    });

    testWidgets('al cambiar de pestaña conserva filtros, vista y lo cargado', (
      tester,
    ) async {
      servirStock(() => [bomba, bandaTepic, bandaVilla]);
      servirCatalogos();
      tester.view.physicalSize = const Size(411, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: sesionConPermisos(permisosDeStock),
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
                    StockTab(),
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
      await cambiarVista(tester, 'Consolidado');
      final consultas = consultasDeStock().length;

      await tester.tap(find.text('Pestaña B'));
      await tester.pumpAndSettle();
      expect(find.text('otra pestana'), findsOneWidget);

      await tester.tap(find.text('Pestaña A'));
      await tester.pumpAndSettle();

      // Sigue el producto elegido, la vista consolidada y sus datos, sin pedir
      // nada de nuevo.
      expect(find.text('Total del producto'), findsOneWidget);
      expect(find.text('PRD-0026 · 2 almacenes'), findsOneWidget);
      expect(consultasDeStock(), hasLength(consultas));
    });

    testWidgets('nombres largos y cifras grandes no desbordan en un teléfono', (
      tester,
    ) async {
      final largo =
          'Banda transportadora reforzada con tela de nylon y refuerzo de acero ' *
          3;
      servirStock(
        () => [
          fila(
            'SKU-LARGO-0000000000000000000000000000001',
            largo,
            'Almacén de la zona industrial norte ' * 2,
            '999999999.999',
            '123456789.123',
            '876543210.876',
          ),
          fila('A-2', 'Tuerca', 'Sur', '1.000', '4.000', '-3.000'),
        ],
      );
      servirCatalogos();
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await abrir(tester);

      expect(tester.takeException(), isNull);
      await cambiarVista(tester, 'Consolidado');
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(ExpansionTile).first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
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
