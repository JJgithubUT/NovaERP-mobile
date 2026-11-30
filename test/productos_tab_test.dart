import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novaerpmobile/core/auth/permisos.dart';
import 'package:novaerpmobile/core/config/api_constants.dart';
import 'package:novaerpmobile/core/config/app_colors.dart';
import 'package:novaerpmobile/core/network/api_exception.dart';
import 'package:novaerpmobile/core/utils/decimal.dart';
import 'package:novaerpmobile/core/widgets/lista_paginada.dart';
import 'package:novaerpmobile/models/inventario.dart';
import 'package:novaerpmobile/providers/auth_provider.dart';
import 'package:novaerpmobile/screens/inventory/widgets/productos_tab.dart';
import 'package:provider/provider.dart';

import 'ayuda/api_falsa.dart';

/// HU58: pestana Productos (consulta del catalogo).
///
/// Tres capas: la logica sin Flutter (suma de existencias, filtros, paginacion
/// local y textos), la descarga del catalogo con existencias contra un backend
/// simulado, y la pestana completa (busqueda, filtros, filas, paginacion,
/// errores, permisos, ficha y accesibilidad).
void main() {
  late ApiFalsa api;

  setUp(() => api = ApiFalsa.instalar());
  tearDown(ApiFalsa.restaurar);

  const criterio = 'No fue posible recuperar el catálogo de productos.';

  // ------------------------------------------------------------------ datos

  Map<String, dynamic> producto(
    String sku, {
    String? nombre,
    bool activo = true,
    String costo = '137.5000',
    String precio = '199.3800',
    String minimo = '10.000',
  }) => {
    'id': 'id-$sku',
    'sku': sku,
    'nombre': nombre ?? 'Producto $sku',
    'descripcion': null,
    'costo_referencia': costo,
    'precio_venta': precio,
    'stock_minimo': minimo,
    'activo': activo,
  };

  Map<String, dynamic> existencia(
    String sku,
    String almacen,
    String cantidad, {
    String reservado = '0.000',
  }) => {
    'sku': sku,
    'producto': 'Producto $sku',
    'almacen': almacen,
    'cantidad': cantidad,
    'reservado': reservado,
    'disponible': (Decimal.parse(cantidad) - Decimal.parse(reservado))
        .toStringAsFixed(3),
  };

  /// Siete productos pensados para los filtros de existencias (el que no tiene
  /// filas de stock, el que tiene todo reservado, el que esta justo en su
  /// minimo, uno repartido en dos almacenes y uno descontinuado).
  final catalogo = [
    producto('EJ-001', nombre: 'Bomba centrífuga 1/2 HP', minimo: '10.000'),
    producto(
      'EJ-002',
      nombre: 'Válvula de bola 1/2 HP',
      minimo: '15.000',
      costo: '155.0000',
      precio: '224.7500',
    ),
    producto('EJ-003', nombre: 'Tornillo hexagonal', minimo: '0.000'),
    producto('EJ-004', nombre: 'Motor eléctrico', minimo: '5.000'),
    producto('EJ-005', nombre: 'Banda en V', minimo: '8.000'),
    producto(
      'EJ-006',
      nombre: 'Compresor de aire',
      activo: false,
      minimo: '3.000',
    ),
    producto('EJ-007', nombre: 'Cable calibre 12', minimo: '10.000'),
  ];

  final stock = [
    existencia('EJ-001', 'Almacén Norte', '35.000'),
    existencia('EJ-002', 'Almacén Norte', '4.000'),
    existencia('EJ-002', 'Almacén Sur', '6.000'),
    existencia('EJ-004', 'Almacén Norte', '5.000', reservado: '5.000'),
    existencia('EJ-005', 'Almacén Norte', '0.000'),
    existencia('EJ-006', 'Almacén Sur', '20.000'),
    existencia('EJ-007', 'Almacén Norte', '10.000'),
  ];

  const conStock = [Permisos.productosLeer, Permisos.stockLeer];

  // -------------------------------------------------------- backend simulado

  /// Pagina como el backend: `page` (se acota a la ultima), `page_size` (20 por
  /// defecto, 100 como maximo).
  Respuesta paginar(Peticion p, List<Map<String, dynamic>> filas) {
    final pedido = int.tryParse(p.query['page_size'] ?? '') ?? 20;
    final tamano = pedido < 1 ? 1 : (pedido > 100 ? 100 : pedido);
    final paginas = filas.isEmpty ? 1 : (filas.length + tamano - 1) ~/ tamano;
    final pagina = (int.tryParse(p.query['page'] ?? '') ?? 1)
        .clamp(1, paginas)
        .toInt();
    return Respuesta(200, {
      'count': filas.length,
      'page': pagina,
      'page_size': tamano,
      'num_pages': paginas,
      'results': filas.skip((pagina - 1) * tamano).take(tamano).toList(),
    });
  }

  /// `GET /productos/` con `activo` y `search` como los resuelve el backend
  /// (busqueda en SKU o nombre, sin distinguir mayusculas pero SI acentos).
  void instalarCatalogo(List<Map<String, dynamic>> todos) {
    api.en('GET', ApiConstants.productos, (p) {
      var filas = todos;
      final activo = p.query['activo'];
      if (activo != null) {
        final quiere = activo == 'true';
        filas = [
          for (final f in filas)
            if (f['activo'] == quiere) f,
        ];
      }
      final texto = p.query['search']?.toLowerCase();
      if (texto != null) {
        filas = [
          for (final f in filas)
            if ('${f['sku']}'.toLowerCase().contains(texto) ||
                '${f['nombre']}'.toLowerCase().contains(texto))
              f,
        ];
      }
      return paginar(p, filas);
    });
  }

  void instalarStock(List<Map<String, dynamic>> filas) =>
      api.en('GET', ApiConstants.stockDisponible, (p) => paginar(p, filas));

  List<Map<String, dynamic>> muchos(int n) => [
    for (var i = 1; i <= n; i++) producto('P-${i.toString().padLeft(3, '0')}'),
  ];

  // =========================================================== logica pura

  group('sumarExistenciasPorSku', () {
    test('suma fisico y disponible de todos los almacenes con exactitud', () {
      final suma = sumarExistenciasPorSku([
        StockDisponible.fromJson(existencia('A', 'Norte', '0.100')),
        StockDisponible.fromJson(
          existencia('A', 'Sur', '0.200', reservado: '0.050'),
        ),
        StockDisponible.fromJson(existencia('B', 'Norte', '5.000')),
      ]);

      // Con double, 0.1 + 0.2 daria 0.30000000000000004.
      expect(suma['A']!.fisico, Decimal.parse('0.3'));
      expect(suma['A']!.disponible, Decimal.parse('0.25'));
      expect(suma['B']!.fisico, Decimal.parse('5'));
      expect(suma['B']!.disponible, Decimal.parse('5'));
      expect(suma.containsKey('C'), isFalse);
    });

    test('lee el cero en notacion cientifica que manda el backend', () {
      final suma = sumarExistenciasPorSku([
        StockDisponible.fromJson(const {
          'sku': 'Z',
          'producto': 'Z',
          'almacen': 'Norte',
          'cantidad': '0E-7',
          'reservado': '0E-7',
          'disponible': '0E-7',
        }),
      ]);

      expect(suma['Z']!.fisico.esCero, isTrue);
      expect(suma['Z']!.disponible.esCero, isTrue);
    });
  });

  group('cumpleFiltroExistencias', () {
    ExistenciasProducto ex(String fisico, String disponible) =>
        ExistenciasProducto(
          fisico: Decimal.parse(fisico),
          disponible: Decimal.parse(disponible),
        );
    Producto conMinimo(String minimo) =>
        Producto.fromJson(producto('X', minimo: minimo));

    test('con existencias: solo si queda algo disponible', () {
      final p = conMinimo('0.000');
      const f = FiltroExistencias.conExistencias;

      expect(cumpleFiltroExistencias(p, ex('3', '3'), f), isTrue);
      expect(cumpleFiltroExistencias(p, ex('0.001', '0.001'), f), isTrue);
      expect(
        cumpleFiltroExistencias(p, ex('5', '0'), f),
        isFalse,
        reason: 'hay fisico pero todo esta reservado',
      );
      expect(cumpleFiltroExistencias(p, null, f), isFalse);
    });

    test(
      'sin existencias: disponible cero o menos, tambien sin movimientos',
      () {
        final p = conMinimo('0.000');
        const f = FiltroExistencias.sinExistencias;

        expect(cumpleFiltroExistencias(p, null, f), isTrue);
        expect(cumpleFiltroExistencias(p, ex('0', '0'), f), isTrue);
        expect(cumpleFiltroExistencias(p, ex('5', '0'), f), isTrue);
        expect(cumpleFiltroExistencias(p, ex('5', '-1'), f), isTrue);
        expect(cumpleFiltroExistencias(p, ex('3', '3'), f), isFalse);
      },
    );

    test('bajo el minimo: fisico total igual o menor al minimo', () {
      final p = conMinimo('10.000');
      const f = FiltroExistencias.bajoMinimo;

      expect(cumpleFiltroExistencias(p, ex('9.999', '9.999'), f), isTrue);
      expect(
        cumpleFiltroExistencias(p, ex('10', '10'), f),
        isTrue,
        reason: 'igual al minimo cuenta (es la regla de las alertas)',
      );
      expect(cumpleFiltroExistencias(p, ex('10.001', '10.001'), f), isFalse);
      expect(
        cumpleFiltroExistencias(p, ex('4', '0'), f),
        isTrue,
        reason: 'esta bajo el minimo aunque todo este reservado',
      );
      expect(
        cumpleFiltroExistencias(p, ex('20', '5'), f),
        isFalse,
        reason:
            'hay 20 fisicos (15 reservados): se compara el fisico, no el '
            'disponible, y 20 supera el minimo de 10',
      );
      expect(
        cumpleFiltroExistencias(p, null, f),
        isTrue,
        reason: 'sin movimientos la existencia es cero',
      );
    });

    test('un producto sin stock minimo nunca esta bajo el minimo', () {
      final p = conMinimo('0.000');

      expect(
        cumpleFiltroExistencias(p, ex('0', '0'), FiltroExistencias.bajoMinimo),
        isFalse,
      );
      expect(
        cumpleFiltroExistencias(p, null, FiltroExistencias.bajoMinimo),
        isFalse,
      );
    });

    test('todas deja pasar cualquier producto', () {
      final p = conMinimo('10.000');

      expect(cumpleFiltroExistencias(p, null, FiltroExistencias.todas), isTrue);
      expect(
        cumpleFiltroExistencias(p, ex('99', '99'), FiltroExistencias.todas),
        isTrue,
      );
    });
  });

  group('filtrarPorExistencias', () {
    final productos = [for (final f in catalogo) Producto.fromJson(f)];
    final suma = sumarExistenciasPorSku([
      for (final f in stock) StockDisponible.fromJson(f),
    ]);

    List<String> skus(FiltroExistencias f) => [
      for (final fila in filtrarPorExistencias(productos, suma, f))
        fila.producto.sku,
    ];

    test('conserva el orden del catalogo', () {
      expect(skus(FiltroExistencias.todas), [
        'EJ-001',
        'EJ-002',
        'EJ-003',
        'EJ-004',
        'EJ-005',
        'EJ-006',
        'EJ-007',
      ]);
    });

    test('cada filtro deja justo los productos que le tocan', () {
      expect(skus(FiltroExistencias.conExistencias), [
        'EJ-001',
        'EJ-002',
        'EJ-006',
        'EJ-007',
      ]);
      expect(skus(FiltroExistencias.sinExistencias), [
        'EJ-003',
        'EJ-004',
        'EJ-005',
      ]);
      expect(skus(FiltroExistencias.bajoMinimo), [
        'EJ-002',
        'EJ-004',
        'EJ-005',
        'EJ-007',
      ]);
    });

    test('adjunta la existencia sumada; el que no tiene filas lleva ceros', () {
      final filas = filtrarPorExistencias(
        productos,
        suma,
        FiltroExistencias.todas,
      );

      final valvula = filas.firstWhere((f) => f.producto.sku == 'EJ-002');
      expect(valvula.existencias!.fisico, Decimal.parse('10'));
      expect(valvula.existencias!.disponible, Decimal.parse('10'));
      final motor = filas.firstWhere((f) => f.producto.sku == 'EJ-004');
      expect(motor.existencias!.fisico, Decimal.parse('5'));
      expect(motor.existencias!.disponible, Decimal.cero);
      final tornillo = filas.firstWhere((f) => f.producto.sku == 'EJ-003');
      expect(tornillo.existencias!.fisico, Decimal.cero);
      expect(tornillo.existencias!.disponible, Decimal.cero);
    });
  });

  group('paginarLocal', () {
    final cuarenta5 = List.generate(45, (i) => i + 1);

    test('corta en paginas de 20 con el mismo sobre que el backend', () {
      final p1 = paginarLocal(cuarenta5, 1);
      final p2 = paginarLocal(cuarenta5, 2);
      final p3 = paginarLocal(cuarenta5, 3);

      expect(p1.elementos, List.generate(20, (i) => i + 1));
      expect(p2.elementos.first, 21);
      expect(p2.elementos.last, 40);
      expect(p3.elementos, [41, 42, 43, 44, 45]);
      for (final p in [p1, p2, p3]) {
        expect(p.total, 45);
        expect(p.numeroPaginas, 3);
        expect(p.tamanoPagina, 20);
      }
      expect(p1.hayMasPaginas, isTrue);
      expect(p2.hayMasPaginas, isTrue);
      expect(p3.hayMasPaginas, isFalse);
    });

    test('una lista exacta de 20 es una sola pagina', () {
      final p = paginarLocal(List.generate(20, (i) => i), 1);

      expect(p.numeroPaginas, 1);
      expect(p.hayMasPaginas, isFalse);
      expect(p.elementos, hasLength(20));
    });

    test('una lista vacia es una pagina vacia, no cero paginas', () {
      final p = paginarLocal(<int>[], 1);

      expect(p.total, 0);
      expect(p.numeroPaginas, 1);
      expect(p.elementos, isEmpty);
      expect(p.hayMasPaginas, isFalse);
    });

    test('una pagina fuera de rango llega vacia y sin mas paginas', () {
      final p = paginarLocal(cuarenta5, 9);

      expect(p.elementos, isEmpty);
      expect(p.hayMasPaginas, isFalse);
    });

    test('respeta otro tamano de pagina', () {
      final p = paginarLocal(cuarenta5, 2, tamano: 10);

      expect(p.elementos.first, 11);
      expect(p.numeroPaginas, 5);
    });
  });

  group('mensajeVacioDelCatalogo', () {
    String mensaje({
      String busqueda = '',
      EstadoCatalogo estado = EstadoCatalogo.activos,
      FiltroExistencias existencias = FiltroExistencias.todas,
    }) => mensajeVacioDelCatalogo(
      busqueda: busqueda,
      estado: estado,
      existencias: existencias,
    );

    test('una busqueda larga se cita recortada, con puntos suspensivos', () {
      final largo = 'x' * 200;

      final texto = mensaje(busqueda: largo, estado: EstadoCatalogo.todos);

      expect(
        texto,
        'Sin resultados para "${'x' * 40}…". La búsqueda distingue acentos.',
      );
      // Justo en el limite se cita completa, sin puntos suspensivos.
      expect(
        mensaje(busqueda: 'y' * 40, estado: EstadoCatalogo.todos),
        'Sin resultados para "${'y' * 40}". La búsqueda distingue acentos.',
      );
      // El corte no deja un espacio colgando antes de los puntos.
      expect(
        mensaje(busqueda: '${'z' * 39} resto', estado: EstadoCatalogo.todos),
        'Sin resultados para "${'z' * 39}…". La búsqueda distingue acentos.',
      );
    });

    test('sin nada que filtrar dice que el catalogo esta vacio', () {
      // "Activos" es el estado de arranque, no una eleccion del usuario.
      expect(mensaje(), 'No hay productos en el catálogo');
      expect(
        mensaje(estado: EstadoCatalogo.todos),
        'No hay productos en el catálogo',
      );
    });

    test('con otro estado o un filtro de existencias habla de resultados', () {
      expect(
        mensaje(estado: EstadoCatalogo.descontinuados),
        'Sin resultados: no hay productos descontinuados',
      );
      expect(
        mensaje(existencias: FiltroExistencias.conExistencias),
        'Sin resultados: no hay productos activos con existencias',
      );
      expect(
        mensaje(
          estado: EstadoCatalogo.todos,
          existencias: FiltroExistencias.bajoMinimo,
        ),
        'Sin resultados: no hay productos bajo el mínimo',
      );
    });

    test(
      'con busqueda la menciona, dice entre cuales busco y avisa de acentos',
      () {
        expect(
          mensaje(busqueda: 'valvula', estado: EstadoCatalogo.todos),
          'Sin resultados para "valvula". La búsqueda distingue acentos.',
        );
        expect(
          mensaje(busqueda: ' valvula '),
          'Sin resultados para "valvula" entre los productos activos. '
          'La búsqueda distingue acentos.',
        );
        expect(
          mensaje(
            busqueda: 'tor',
            existencias: FiltroExistencias.sinExistencias,
          ),
          'Sin resultados para "tor" entre los productos activos sin '
          'existencias. La búsqueda distingue acentos.',
        );
      },
    );
  });

  // ============================================== descarga del catalogo

  group('CatalogoConExistencias', () {
    int pedidosCatalogo() => api.de('GET', ApiConstants.productos).length;
    int pedidosStock() => api.de('GET', ApiConstants.stockDisponible).length;

    test('descarga todas las paginas del catalogo y todo el stock', () async {
      instalarCatalogo(muchos(230));
      instalarStock([
        for (var i = 1; i <= 150; i++)
          existencia('P-${i.toString().padLeft(3, '0')}', 'Norte', '2.000'),
      ]);

      final datos = await CatalogoConExistencias().obtener(soloActivos: true);

      expect(datos.productos, hasLength(230));
      expect(datos.productos.first.sku, 'P-001');
      expect(datos.productos.last.sku, 'P-230');
      expect(datos.existencias, hasLength(150));
      final deCatalogo = api.de('GET', ApiConstants.productos);
      expect([for (final c in deCatalogo) c.query['page']], ['1', '2', '3']);
      for (final c in deCatalogo) {
        expect(c.query['page_size'], '100');
        expect(c.query['activo'], 'true');
        expect(c.query.containsKey('search'), isFalse);
      }
      final deStock = api.de('GET', ApiConstants.stockDisponible);
      expect([for (final c in deStock) c.query['page']], ['1', '2']);
      for (final c in deStock) {
        expect(c.query['page_size'], '100');
        expect(c.query.containsKey('producto_id'), isFalse);
      }
    });

    test(
      'con la busqueda y sin filtro de estado manda solo lo que hay',
      () async {
        instalarCatalogo(catalogo);
        instalarStock(stock);

        await CatalogoConExistencias().obtener(busqueda: 'motor');

        expect(api.de('GET', ApiConstants.productos).single.query, {
          'page': '1',
          'page_size': '100',
          'search': 'motor',
        });
      },
    );

    test(
      'reutilizar devuelve la copia del mismo catalogo sin pedir nada',
      () async {
        instalarCatalogo(catalogo);
        instalarStock(stock);
        final descarga = CatalogoConExistencias();

        final primera = await descarga.obtener(soloActivos: true);
        final segunda = await descarga.obtener(
          soloActivos: true,
          reutilizar: true,
        );

        expect(identical(primera, segunda), isTrue);
        expect(pedidosCatalogo(), 1);
        expect(pedidosStock(), 1);
      },
    );

    test('sin reutilizar vuelve a descargar', () async {
      instalarCatalogo(catalogo);
      instalarStock(stock);
      final descarga = CatalogoConExistencias();

      await descarga.obtener(soloActivos: true);
      await descarga.obtener(soloActivos: true);

      expect(pedidosCatalogo(), 2);
      expect(pedidosStock(), 2);
    });

    test('otra busqueda u otro estado no reutilizan la copia', () async {
      instalarCatalogo(catalogo);
      instalarStock(stock);
      final descarga = CatalogoConExistencias();

      await descarga.obtener(busqueda: 'a', soloActivos: true);
      await descarga.obtener(
        busqueda: 'b',
        soloActivos: true,
        reutilizar: true,
      );
      expect(pedidosCatalogo(), 2);
      await descarga.obtener(
        busqueda: 'b',
        soloActivos: false,
        reutilizar: true,
      );
      expect(pedidosCatalogo(), 3);
      await descarga.obtener(busqueda: ' b ', reutilizar: true);
      expect(pedidosCatalogo(), 4, reason: 'otro estado: todos');
      await descarga.obtener(busqueda: 'b ', reutilizar: true);
      expect(
        pedidosCatalogo(),
        4,
        reason: 'mismo catalogo: el espacio no cuenta',
      );
    });

    test('una copia con mas de un minuto ya no se reutiliza', () async {
      instalarCatalogo(catalogo);
      instalarStock(stock);
      var ahora = DateTime(2026, 11, 23, 10);
      final descarga = CatalogoConExistencias(reloj: () => ahora);

      await descarga.obtener();
      ahora = ahora.add(const Duration(seconds: 59));
      await descarga.obtener(reutilizar: true);
      expect(pedidosCatalogo(), 1, reason: 'a los 59 s sigue vigente');

      ahora = ahora.add(const Duration(seconds: 2));
      await descarga.obtener(reutilizar: true);
      expect(pedidosCatalogo(), 2, reason: 'a los 61 s ya vencio');
      expect(pedidosStock(), 2);
    });

    test('descartar obliga a descargar de nuevo', () async {
      instalarCatalogo(catalogo);
      instalarStock(stock);
      final descarga = CatalogoConExistencias();

      await descarga.obtener();
      descarga.descartar();
      await descarga.obtener(reutilizar: true);

      expect(pedidosCatalogo(), 2);
    });

    test('una descarga que iba en camino al descartar no deja copia', () async {
      instalarCatalogo(catalogo);
      instalarStock(stock);
      final descarga = CatalogoConExistencias();

      final enCamino = descarga.obtener();
      descarga.descartar();
      await enCamino;
      await descarga.obtener(reutilizar: true);

      expect(pedidosCatalogo(), 2, reason: 'lo que llego tarde no se guarda');
    });

    test(
      'dos peticiones iguales a la vez comparten una sola descarga',
      () async {
        instalarCatalogo(catalogo);
        instalarStock(stock);
        final descarga = CatalogoConExistencias();

        final a = descarga.obtener(soloActivos: true);
        final b = descarga.obtener(soloActivos: true);
        final datos = await Future.wait([a, b]);

        expect(identical(datos[0], datos[1]), isTrue);
        expect(pedidosCatalogo(), 1);
        expect(pedidosStock(), 1);
      },
    );

    test('si falla el stock lanza ApiException y no deja copia', () async {
      instalarCatalogo(catalogo);
      var falla = true;
      api.en(
        'GET',
        ApiConstants.stockDisponible,
        (p) => falla
            ? const Respuesta(500, {'detail': 'boom'})
            : paginar(p, stock),
      );
      final descarga = CatalogoConExistencias();

      await expectLater(descarga.obtener(), throwsA(isA<ApiException>()));
      falla = false;
      final datos = await descarga.obtener(reutilizar: true);

      expect(datos.productos, hasLength(catalogo.length));
      expect(pedidosCatalogo(), 2, reason: 'la copia incompleta no se guardo');
    });

    test('si falla el catalogo lanza ApiException', () async {
      api.responde('GET', ApiConstants.productos, {
        'detail': 'sin permiso',
      }, estado: 403);
      instalarStock(stock);

      await expectLater(
        CatalogoConExistencias().obtener(),
        throwsA(
          isA<ApiException>().having((e) => e.esPermisoDenegado, '403', true),
        ),
      );
    });

    test('un producto que llega en dos paginas se cuenta una vez', () async {
      // El catalogo cambio entre una pagina y otra: B se movio a la pagina 2.
      api.en('GET', ApiConstants.productos, (p) {
        final pagina = p.query['page'];
        return Respuesta(200, {
          'count': 3,
          'page': int.parse(pagina!),
          'page_size': 2,
          'num_pages': 2,
          'results': pagina == '1'
              ? [producto('A'), producto('B')]
              : [producto('B'), producto('C')],
        });
      });
      instalarStock(const []);

      final datos = await CatalogoConExistencias().obtener();

      expect([for (final p in datos.productos) p.sku], ['A', 'B', 'C']);
    });
  });

  // ================================================================ pestana

  group('pestana Productos', () {
    const alta = Size(411, 1600);

    Future<GlobalKey<ProductosTabState>> abrir(
      WidgetTester tester, {
      Iterable<String> permisos = const [Permisos.productosLeer],
      AuthProvider? sesion,
      Size pantalla = const Size(411, 800),
      double escalaTexto = 1.0,
      Future<bool> Function(BuildContext, Producto)? abrirFicha,
      bool esperar = true,
    }) async {
      tester.view.physicalSize = pantalla;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final llave = GlobalKey<ProductosTabState>();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: sesion ?? sesionConPermisos(permisos),
          child: MaterialApp(
            builder: (contexto, hijo) => MediaQuery(
              data: MediaQuery.of(
                contexto,
              ).copyWith(textScaler: TextScaler.linear(escalaTexto)),
              child: hijo!,
            ),
            home: Scaffold(
              backgroundColor: AppColors.background,
              body: ProductosTab(key: llave, abrirFicha: abrirFicha),
            ),
          ),
        ),
      );
      if (esperar) await esperarRed(tester);
      return llave;
    }

    Finder listaPrincipal() => find.descendant(
      of: find.byType(ListaPaginada<FilaCatalogo>),
      matching: find.byType(ListView),
    );

    Finder filaDe(String nombre) =>
        find.ancestor(of: find.text(nombre), matching: find.byType(ListTile));

    /// El texto del total ("77 productos") si esta en pantalla.
    Finder totalVisible() => find.byWidgetPredicate(
      (w) => w is Text && RegExp(r'^[\d,]+ productos?$').hasMatch(w.data ?? ''),
    );

    /// Los nombres de las filas que hay en pantalla, de arriba abajo.
    List<String> nombres(WidgetTester tester) => [
      for (final tile in tester.widgetList<ListTile>(find.byType(ListTile)))
        ((tile.title! as Wrap).children.first as Text).data!,
    ];

    /// Baja hasta el final de lo cargado y espera lo que eso pida: la lista pide
    /// la pagina siguiente al acercarse al final.
    Future<void> desplazarAlFinal(WidgetTester tester) async {
      await tester.drag(listaPrincipal(), const Offset(0, -6000));
      await tester.pump();
      await esperarRed(tester);
    }

    Future<void> tocar(WidgetTester tester, String texto) async {
      await tester.ensureVisible(find.text(texto));
      await tester.pump();
      await tester.tap(find.text(texto));
      await tester.pump();
      await esperarRed(tester);
    }

    Map<String, String> ultima(String metodo, String ruta) =>
        api.de(metodo, ruta).last.query;

    // ------------------------------------------------------------- listado

    testWidgets('pide la primera pagina de activos y muestra el total', (
      tester,
    ) async {
      instalarCatalogo(catalogo);
      await abrir(tester, pantalla: alta);

      expect(api.de('GET', ApiConstants.productos), hasLength(1));
      expect(api.peticiones.single.query, {'page': '1', 'activo': 'true'});
      expect(nombres(tester), [
        'Bomba centrífuga 1/2 HP',
        'Válvula de bola 1/2 HP',
        'Tornillo hexagonal',
        'Motor eléctrico',
        'Banda en V',
        'Cable calibre 12',
      ]);
      expect(find.text('6 productos'), findsOneWidget);
    });

    testWidgets('cada fila muestra nombre, SKU, precio y minimo', (
      tester,
    ) async {
      instalarCatalogo(catalogo);
      await abrir(tester, pantalla: alta);

      final bomba = filaDe('Bomba centrífuga 1/2 HP');
      expect(
        find.descendant(
          of: bomba,
          matching: find.text('EJ-001 · Precio \$199.38'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: bomba, matching: find.text('Mín. 10')),
        findsOneWidget,
      );
      final valvula = filaDe('Válvula de bola 1/2 HP');
      expect(
        find.descendant(
          of: valvula,
          matching: find.text('EJ-002 · Precio \$224.75'),
        ),
        findsOneWidget,
      );
      // Fuera del modo existencias no se inventa un "disponible".
      expect(find.textContaining('Disp.'), findsNothing);
      expect(find.text('Descontinuado'), findsNothing);
    });

    testWidgets('el producto descontinuado lleva la insignia con texto', (
      tester,
    ) async {
      instalarCatalogo(catalogo);
      await abrir(tester, pantalla: alta);
      await tocar(tester, 'Todos');

      expect(
        find.descendant(
          of: filaDe('Compresor de aire'),
          matching: find.text('Descontinuado'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: filaDe('Bomba centrífuga 1/2 HP'),
          matching: find.text('Descontinuado'),
        ),
        findsNothing,
      );
      expect(find.text('7 productos'), findsOneWidget);
    });

    for (final caso in [
      (
        'solo con productos:leer no ve el costo',
        [Permisos.productosLeer],
        false,
      ),
      (
        'con productos:editar ve el costo',
        [Permisos.productosLeer, Permisos.productosEditar],
        true,
      ),
      (
        'con valuacion:leer ve el costo',
        [Permisos.productosLeer, Permisos.valuacionLeer],
        true,
      ),
    ]) {
      final (nombre, permisos, veCosto) = caso;
      testWidgets(
        'segregacion de costo: $nombre; el precio lo ve todo el que lee',
        (tester) async {
          instalarCatalogo(catalogo);
          await abrir(tester, permisos: permisos, pantalla: alta);

          expect(
            find.text(
              veCosto
                  ? 'EJ-001 · Precio \$199.38 · Costo \$137.50'
                  : 'EJ-001 · Precio \$199.38',
            ),
            findsOneWidget,
          );
          if (!veCosto) expect(find.textContaining('Costo'), findsNothing);
        },
      );
    }

    testWidgets('el total usa separador de miles y singular para uno', (
      tester,
    ) async {
      api.responde(
        'GET',
        ApiConstants.productos,
        ApiFalsa.pagina([producto('A')], total: 1250, numPaginas: 63),
      );
      await abrir(tester);
      expect(find.text('1,250 productos'), findsOneWidget);

      api.responde(
        'GET',
        ApiConstants.productos,
        ApiFalsa.pagina([producto('A')]),
      );
      await tocar(tester, 'Todos');
      expect(find.text('1 producto'), findsOneWidget);
    });

    // ------------------------------------------------------------ busqueda

    testWidgets('la busqueda espera una pausa y manda search', (tester) async {
      instalarCatalogo(catalogo);
      await abrir(tester, pantalla: alta);

      await tester.enterText(find.byType(TextField), 'tor');
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        api.de('GET', ApiConstants.productos),
        hasLength(1),
        reason: 'antes de la pausa no se pide nada',
      );
      await tester.pump(const Duration(milliseconds: 300));
      await esperarRed(tester);

      expect(api.de('GET', ApiConstants.productos), hasLength(2));
      expect(ultima('GET', ApiConstants.productos), {
        'page': '1',
        'search': 'tor',
        'activo': 'true',
      });
      expect(nombres(tester), ['Tornillo hexagonal', 'Motor eléctrico']);
      expect(find.text('2 productos'), findsOneWidget);
    });

    testWidgets('escribir de corrido hace una sola consulta', (tester) async {
      instalarCatalogo(catalogo);
      await abrir(tester, pantalla: alta);

      await tester.enterText(find.byType(TextField), 'to');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.enterText(find.byType(TextField), 'tor');
      await tester.pump(const Duration(milliseconds: 200));
      expect(api.de('GET', ApiConstants.productos), hasLength(1));
      await tester.pump(const Duration(milliseconds: 300));
      await esperarRed(tester);

      expect(api.de('GET', ApiConstants.productos), hasLength(2));
      expect(ultima('GET', ApiConstants.productos)['search'], 'tor');
    });

    testWidgets('la accion buscar del teclado consulta sin esperar', (
      tester,
    ) async {
      instalarCatalogo(catalogo);
      await abrir(tester, pantalla: alta);
      // El teclado muestra la lupa ("buscar") en lugar del salto de linea.
      expect(
        tester.widget<TextField>(find.byType(TextField)).textInputAction,
        TextInputAction.search,
      );

      await tester.enterText(find.byType(TextField), 'bomba');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await esperarRed(tester);

      expect(ultima('GET', ApiConstants.productos)['search'], 'bomba');
      expect(nombres(tester), ['Bomba centrífuga 1/2 HP']);
      // Ya no queda la pausa pendiente: no hay una segunda consulta.
      await tester.pump(const Duration(milliseconds: 500));
      await esperarRed(tester);
      expect(api.de('GET', ApiConstants.productos), hasLength(2));
    });

    testWidgets('la busqueda no admite mas de 200 caracteres', (tester) async {
      instalarCatalogo(catalogo);
      await abrir(tester);

      // Un SKU o un nombre no pasan de 200: mas largo nunca encontraria nada.
      await tester.enterText(find.byType(TextField), 'a' * 250);
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);

      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        hasLength(200),
      );
      expect(ultima('GET', ApiConstants.productos)['search'], 'a' * 200);
      // Sin resultados: el aviso cita solo el principio y no se desborda.
      expect(tester.takeException(), isNull);
      expect(
        find.text(
          'Sin resultados para "${'a' * 40}…" entre los productos activos. '
          'La búsqueda distingue acentos.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('los espacios solos no cuentan como busqueda', (tester) async {
      instalarCatalogo(catalogo);
      await abrir(tester);

      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump(const Duration(milliseconds: 500));
      await esperarRed(tester);

      expect(api.de('GET', ApiConstants.productos), hasLength(1));
    });

    testWidgets(
      'el boton de limpiar solo aparece con texto y quita la busqueda',
      (tester) async {
        instalarCatalogo(catalogo);
        await abrir(tester, pantalla: alta);
        expect(find.byTooltip('Limpiar búsqueda'), findsNothing);

        await tester.enterText(find.byType(TextField), 'motor');
        await tester.pump(const Duration(milliseconds: 400));
        await esperarRed(tester);
        expect(find.byTooltip('Limpiar búsqueda'), findsOneWidget);
        expect(nombres(tester), ['Motor eléctrico']);

        await tester.tap(find.byTooltip('Limpiar búsqueda'));
        await tester.pump();
        await esperarRed(tester);

        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          isEmpty,
        );
        expect(find.byTooltip('Limpiar búsqueda'), findsNothing);
        expect(ultima('GET', ApiConstants.productos), {
          'page': '1',
          'activo': 'true',
        });
        expect(nombres(tester), hasLength(6));
      },
    );

    testWidgets('la busqueda distingue acentos y el aviso lo explica', (
      tester,
    ) async {
      instalarCatalogo(catalogo);
      await abrir(tester, pantalla: alta);

      await tester.enterText(find.byType(TextField), 'valvula');
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);

      expect(
        find.text(
          'Sin resultados para "valvula" entre los productos activos. '
          'La búsqueda distingue acentos.',
        ),
        findsOneWidget,
      );
      expect(find.text('0 productos'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'válvula');
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);
      expect(nombres(tester), ['Válvula de bola 1/2 HP']);
    });

    // -------------------------------------------------------------- estado

    testWidgets('el filtro de estado manda activo=true, activo=false o nada', (
      tester,
    ) async {
      instalarCatalogo(catalogo);
      await abrir(tester, pantalla: alta);

      await tocar(tester, 'Descontinuados');
      expect(ultima('GET', ApiConstants.productos), {
        'page': '1',
        'activo': 'false',
      });
      expect(nombres(tester), ['Compresor de aire']);

      await tocar(tester, 'Todos');
      expect(ultima('GET', ApiConstants.productos), {'page': '1'});
      expect(nombres(tester), hasLength(7));

      await tocar(tester, 'Activos');
      expect(ultima('GET', ApiConstants.productos), {
        'page': '1',
        'activo': 'true',
      });
      expect(nombres(tester), hasLength(6));
    });

    testWidgets('elegir el estado que ya esta puesto no consulta de nuevo', (
      tester,
    ) async {
      instalarCatalogo(catalogo);
      await abrir(tester);

      await tocar(tester, 'Activos');

      expect(api.de('GET', ApiConstants.productos), hasLength(1));
    });

    testWidgets('el estado y la busqueda se combinan', (tester) async {
      instalarCatalogo(catalogo);
      await abrir(tester, pantalla: alta);
      await tester.enterText(find.byType(TextField), 'compresor');
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);
      expect(find.text('0 productos'), findsOneWidget);

      await tocar(tester, 'Descontinuados');

      expect(ultima('GET', ApiConstants.productos), {
        'page': '1',
        'search': 'compresor',
        'activo': 'false',
      });
      expect(nombres(tester), ['Compresor de aire']);
    });

    // -------------------------------------------------------- existencias

    testWidgets('sin permiso de stock no hay filtro de existencias', (
      tester,
    ) async {
      instalarCatalogo(catalogo);
      final semantica = tester.ensureSemantics();
      await abrir(tester);

      expect(find.bySemanticsLabel('Filtrar por estado'), findsOneWidget);
      expect(find.bySemanticsLabel('Filtrar por existencias'), findsNothing);
      for (final texto in [
        'Todas',
        'Con existencias',
        'Sin existencias',
        'Bajo el mínimo',
      ]) {
        expect(find.text(texto), findsNothing, reason: texto);
      }
      expect(api.de('GET', ApiConstants.stockDisponible), isEmpty);
      semantica.dispose();
    });

    testWidgets('con permiso de stock aparecen las cuatro opciones', (
      tester,
    ) async {
      instalarCatalogo(catalogo);
      final semantica = tester.ensureSemantics();
      await abrir(tester, permisos: conStock);

      // Cada grupo se anuncia con su nombre ("Filtrar por existencias") para
      // el lector de pantalla.
      expect(find.bySemanticsLabel('Filtrar por estado'), findsOneWidget);
      expect(find.bySemanticsLabel('Filtrar por existencias'), findsOneWidget);
      for (final texto in [
        'Activos',
        'Descontinuados',
        'Todos',
        'Todas',
        'Con existencias',
        'Sin existencias',
        'Bajo el mínimo',
      ]) {
        expect(find.text(texto), findsOneWidget, reason: texto);
      }
      // Abrir la pestana no pide el stock: solo cuando se usa el filtro.
      expect(api.de('GET', ApiConstants.stockDisponible), isEmpty);
      semantica.dispose();
    });

    testWidgets('las pastillas arrancan en el margen izquierdo aunque quepan', (
      tester,
    ) async {
      instalarCatalogo(catalogo);
      await abrir(tester, permisos: conStock, pantalla: const Size(900, 800));

      // Cabe todo: ninguna fila debe quedar centrada.
      for (final texto in ['Activos', 'Todas']) {
        expect(
          tester.getTopLeft(find.widgetWithText(ChoiceChip, texto)).dx,
          16,
          reason: texto,
        );
      }
    });

    testWidgets(
      'las filas de pastillas se arrastran tambien con el raton (web)',
      (tester) async {
        instalarCatalogo(catalogo);
        // Ventana angosta: "Bajo el minimo" queda fuera de la vista.
        await abrir(tester, permisos: conStock, pantalla: const Size(320, 800));
        final ultima = find.widgetWithText(ChoiceChip, 'Bajo el mínimo');
        final antes = tester.getTopLeft(ultima).dx;
        expect(antes, greaterThan(320), reason: 'empieza fuera de la vista');

        final raton = await tester.startGesture(
          tester.getCenter(find.text('Todas')),
          kind: PointerDeviceKind.mouse,
        );
        // Primero el umbral del arrastre y luego el desplazamiento.
        await raton.moveBy(const Offset(-20, 0));
        await raton.moveBy(const Offset(-200, 0));
        await raton.up();
        await tester.pump();

        expect(
          tester.getTopLeft(ultima).dx,
          lessThan(antes - 100),
          reason: 'la fila siguio al raton',
        );
        // Arrastrar no cuenta como elegir la pastilla sobre la que se empezo.
        expect(api.de('GET', ApiConstants.productos), hasLength(1));
      },
    );

    testWidgets(
      'con existencias: descarga todo y deja los que tienen disponible',
      (tester) async {
        instalarCatalogo(catalogo);
        instalarStock(stock);
        await abrir(tester, permisos: conStock, pantalla: alta);

        await tocar(tester, 'Con existencias');

        // EJ-004 tiene fisico pero todo reservado; EJ-006 esta descontinuado.
        expect(nombres(tester), [
          'Bomba centrífuga 1/2 HP',
          'Válvula de bola 1/2 HP',
          'Cable calibre 12',
        ]);
        expect(find.text('3 productos'), findsOneWidget);
        expect(
          find.descendant(
            of: filaDe('Bomba centrífuga 1/2 HP'),
            matching: find.text('Mín. 10 · Disp. 35'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: filaDe('Válvula de bola 1/2 HP'),
            matching: find.text('Mín. 15 · Disp. 10'),
          ),
          findsOneWidget,
          reason: 'suma de sus dos almacenes: 4 + 6',
        );
        // Catalogo (activos) y stock, completos y en peticiones de 100.
        expect(ultima('GET', ApiConstants.productos), {
          'page': '1',
          'page_size': '100',
          'activo': 'true',
        });
        expect(ultima('GET', ApiConstants.stockDisponible), {
          'page': '1',
          'page_size': '100',
        });
      },
    );

    testWidgets(
      'sin existencias: incluye al que nunca se movio y al reservado',
      (tester) async {
        instalarCatalogo(catalogo);
        instalarStock(stock);
        await abrir(tester, permisos: conStock, pantalla: alta);

        await tocar(tester, 'Sin existencias');

        expect(nombres(tester), [
          'Tornillo hexagonal',
          'Motor eléctrico',
          'Banda en V',
        ]);
        expect(
          find.descendant(
            of: filaDe('Tornillo hexagonal'),
            matching: find.text('Mín. 0 · Disp. 0'),
          ),
          findsOneWidget,
          reason: 'sin filas de stock: cero',
        );
        expect(
          find.descendant(
            of: filaDe('Motor eléctrico'),
            matching: find.text('Mín. 5 · Disp. 0 de 5'),
          ),
          findsOneWidget,
          reason: 'hay 5 fisicos pero estan reservados',
        );
      },
    );

    testWidgets('bajo el minimo: compara el fisico total con el minimo', (
      tester,
    ) async {
      instalarCatalogo(catalogo);
      instalarStock(stock);
      await abrir(tester, permisos: conStock, pantalla: alta);

      await tocar(tester, 'Bajo el mínimo');

      // EJ-002: 4 + 6 = 10 <= 15. EJ-004: 5 <= 5. EJ-005: 0 <= 8. EJ-007: 10 <= 10.
      // EJ-001 (35 > 10) y EJ-003 (sin minimo) no.
      expect(nombres(tester), [
        'Válvula de bola 1/2 HP',
        'Motor eléctrico',
        'Banda en V',
        'Cable calibre 12',
      ]);
      expect(find.text('4 productos'), findsOneWidget);
    });

    testWidgets('lo reservado no cuenta: con 20 fisicos y 15 reservados', (
      tester,
    ) async {
      instalarCatalogo([
        producto('R-1', nombre: 'Reservado', minimo: '10.000'),
      ]);
      instalarStock([
        existencia('R-1', 'Norte', '20.000', reservado: '15.000'),
      ]);
      await abrir(tester, permisos: conStock);

      // Fisico 20 > minimo 10: no esta bajo el minimo (aunque queden 5).
      await tocar(tester, 'Bajo el mínimo');
      expect(nombres(tester), isEmpty);

      // Quedan 5 disponibles: tiene existencias y la fila muestra ambos datos.
      await tocar(tester, 'Con existencias');
      expect(nombres(tester), ['Reservado']);
      expect(find.text('Mín. 10 · Disp. 5 de 20'), findsOneWidget);

      await tocar(tester, 'Sin existencias');
      expect(nombres(tester), isEmpty);
    });

    testWidgets('cambiar entre filtros de existencias no vuelve a pedir nada', (
      tester,
    ) async {
      instalarCatalogo(catalogo);
      instalarStock(stock);
      await abrir(tester, permisos: conStock, pantalla: alta);

      await tocar(tester, 'Con existencias');
      await tocar(tester, 'Sin existencias');
      await tocar(tester, 'Bajo el mínimo');
      await tocar(tester, 'Con existencias');

      expect(api.de('GET', ApiConstants.productos), hasLength(2));
      expect(api.de('GET', ApiConstants.stockDisponible), hasLength(1));
      expect(nombres(tester), hasLength(3));
    });

    testWidgets('volver a "Todas" pagina otra vez en el servidor', (
      tester,
    ) async {
      instalarCatalogo(catalogo);
      instalarStock(stock);
      await abrir(tester, permisos: conStock, pantalla: alta);
      await tocar(tester, 'Con existencias');

      await tocar(tester, 'Todas');

      expect(ultima('GET', ApiConstants.productos), {
        'page': '1',
        'activo': 'true',
      });
      expect(api.de('GET', ApiConstants.stockDisponible), hasLength(1));
      expect(nombres(tester), hasLength(6));
      expect(find.textContaining('Disp.'), findsNothing);
    });

    testWidgets(
      'en modo existencias el estado y la busqueda vuelven a descargar',
      (tester) async {
        instalarCatalogo(catalogo);
        instalarStock(stock);
        await abrir(tester, permisos: conStock, pantalla: alta);
        await tocar(tester, 'Con existencias');

        await tocar(tester, 'Todos');
        expect(nombres(tester), [
          'Bomba centrífuga 1/2 HP',
          'Válvula de bola 1/2 HP',
          'Compresor de aire',
          'Cable calibre 12',
        ]);
        expect(ultima('GET', ApiConstants.productos), {
          'page': '1',
          'page_size': '100',
        });

        await tester.enterText(find.byType(TextField), 'cable');
        await tester.pump(const Duration(milliseconds: 400));
        await esperarRed(tester);
        expect(ultima('GET', ApiConstants.productos)['search'], 'cable');
        expect(nombres(tester), ['Cable calibre 12']);
        expect(api.de('GET', ApiConstants.stockDisponible), hasLength(3));
      },
    );

    testWidgets('el vacio del modo existencias menciona el filtro', (
      tester,
    ) async {
      instalarCatalogo([producto('A-1', nombre: 'Solo uno')]);
      instalarStock([existencia('A-1', 'Norte', '5.000')]);
      await abrir(tester, permisos: conStock);

      await tocar(tester, 'Sin existencias');

      expect(
        find.text('Sin resultados: no hay productos activos sin existencias'),
        findsOneWidget,
      );
      expect(find.text('0 productos'), findsOneWidget);
    });

    testWidgets(
      'si falla el stock muestra el texto del criterio y reintentar recupera',
      (tester) async {
        instalarCatalogo(catalogo);
        var falla = true;
        api.en(
          'GET',
          ApiConstants.stockDisponible,
          (p) => falla
              ? const Respuesta(500, {'detail': 'boom'})
              : paginar(p, stock),
        );
        await abrir(tester, permisos: conStock, pantalla: alta);

        await tocar(tester, 'Con existencias');

        expect(find.text(criterio), findsOneWidget);
        expect(find.text('Reintentar'), findsOneWidget);
        expect(nombres(tester), isEmpty, reason: 'nada a medias');
        // Los filtros siguen a la vista para poder salir del modo.
        expect(find.text('Todas'), findsOneWidget);
        expect(find.byType(TextField), findsOneWidget);

        falla = false;
        await tester.tap(find.text('Reintentar'));
        await tester.pump();
        await esperarRed(tester);

        expect(find.text(criterio), findsNothing);
        expect(nombres(tester), hasLength(3));
      },
    );

    testWidgets('recargar descarta la copia: vuelve a bajar catalogo y stock', (
      tester,
    ) async {
      instalarCatalogo(catalogo);
      instalarStock(stock);
      final llave = await abrir(tester, permisos: conStock, pantalla: alta);
      await tocar(tester, 'Con existencias');
      expect(api.de('GET', ApiConstants.stockDisponible), hasLength(1));

      llave.currentState!.recargar();
      await tester.pump();
      await esperarRed(tester);

      expect(api.de('GET', ApiConstants.productos), hasLength(3));
      expect(api.de('GET', ApiConstants.stockDisponible), hasLength(2));
      expect(nombres(tester), hasLength(3));
      // La copia nueva si sirve al cambiar de filtro.
      await tocar(tester, 'Sin existencias');
      expect(api.de('GET', ApiConstants.stockDisponible), hasLength(2));
    });

    testWidgets(
      'recargar en pleno descarga no se cuelga de la descarga vieja',
      (tester) async {
        instalarCatalogo(catalogo);
        instalarStock(stock);
        final llave = await abrir(tester, permisos: conStock, pantalla: alta);

        // Se elige el filtro y, antes de que llegue nada, alguien pide recargar
        // (por ejemplo la pantalla tras registrar un producto): lo que venia en
        // camino ya es viejo y se pide todo otra vez.
        await tester.tap(find.text('Con existencias'));
        await tester.pump();
        llave.currentState!.recargar();
        await tester.pump();
        await esperarRed(tester);

        expect(api.de('GET', ApiConstants.stockDisponible), hasLength(2));
        expect(nombres(tester), hasLength(3));
      },
    );

    testWidgets(
      'deslizar para actualizar en modo existencias vuelve a bajar todo',
      (tester) async {
        instalarCatalogo(catalogo);
        instalarStock(stock);
        await abrir(tester, permisos: conStock);
        await tocar(tester, 'Con existencias');
        expect(api.de('GET', ApiConstants.stockDisponible), hasLength(1));

        await tester.fling(listaPrincipal(), const Offset(0, 500), 1000);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await esperarRed(tester);

        expect(
          api.de('GET', ApiConstants.stockDisponible),
          hasLength(2),
          reason: 'actualizar no debe servirse de la copia',
        );
        expect(nombres(tester), hasLength(3));
      },
    );

    testWidgets(
      'el modo existencias pagina de 20 en 20 sin pedir mas al servidor',
      (tester) async {
        instalarCatalogo(muchos(45));
        instalarStock([
          for (var i = 1; i <= 45; i++)
            existencia('P-${i.toString().padLeft(3, '0')}', 'Norte', '10.000'),
        ]);
        await abrir(tester, permisos: conStock);

        await tocar(tester, 'Con existencias');
        expect(find.text('45 productos'), findsOneWidget);
        expect(find.text('Producto P-001'), findsOneWidget);
        expect(find.text('Producto P-021'), findsNothing);
        final pedidos = api.peticiones.length;

        await desplazarAlFinal(tester); // pagina 2 (local)
        await desplazarAlFinal(tester); // pagina 3 (local)
        await desplazarAlFinal(tester); // hasta el ultimo

        expect(find.text('Producto P-045'), findsOneWidget);
        expect(find.text('45 productos'), findsOneWidget);
        expect(
          api.peticiones.length,
          pedidos,
          reason: 'las paginas son locales',
        );
      },
    );

    // ---------------------------------------------------------- paginacion

    testWidgets('al llegar al final pide la pagina siguiente del servidor', (
      tester,
    ) async {
      instalarCatalogo(muchos(45));
      await abrir(tester);
      expect(find.text('45 productos'), findsOneWidget);
      expect(api.de('GET', ApiConstants.productos), hasLength(1));

      await desplazarAlFinal(tester);
      expect(api.de('GET', ApiConstants.productos), hasLength(2));
      expect(ultima('GET', ApiConstants.productos), {
        'page': '2',
        'activo': 'true',
      });

      await desplazarAlFinal(tester);
      expect(ultima('GET', ApiConstants.productos)['page'], '3');

      // Ya no hay mas: llegar al ultimo producto no pide otra pagina.
      await desplazarAlFinal(tester);
      expect(find.text('Producto P-045'), findsOneWidget);
      expect(api.de('GET', ApiConstants.productos), hasLength(3));
    });

    testWidgets('la lista deja margen abajo para el boton flotante', (
      tester,
    ) async {
      instalarCatalogo(catalogo);
      await abrir(tester);

      final lista = tester.widget<ListView>(listaPrincipal());

      expect(lista.padding, const EdgeInsets.only(bottom: 88));
    });

    // ------------------------------------------------------------ recargar

    testWidgets('recargar pide la primera pagina con los filtros vigentes', (
      tester,
    ) async {
      instalarCatalogo(catalogo);
      final llave = await abrir(tester, pantalla: alta);
      await tocar(tester, 'Todos');
      await tester.enterText(find.byType(TextField), 'motor');
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);
      final antes = api.de('GET', ApiConstants.productos).length;

      llave.currentState!.recargar();
      await tester.pump();
      await esperarRed(tester);

      expect(api.de('GET', ApiConstants.productos), hasLength(antes + 1));
      expect(ultima('GET', ApiConstants.productos), {
        'page': '1',
        'search': 'motor',
      });
    });

    testWidgets('recargar muestra lo que cambio en el servidor', (
      tester,
    ) async {
      final filas = [producto('A-1', nombre: 'Primero')];
      instalarCatalogo(filas);
      final llave = await abrir(tester);
      expect(nombres(tester), ['Primero']);

      filas.add(producto('A-2', nombre: 'Segundo'));
      llave.currentState!.recargar();
      await tester.pump();
      await esperarRed(tester);

      expect(nombres(tester), ['Primero', 'Segundo']);
      expect(find.text('2 productos'), findsOneWidget);
    });

    testWidgets('recargar no deja el total viejo sobre una lista que falla', (
      tester,
    ) async {
      instalarCatalogo(catalogo);
      final llave = await abrir(tester);
      expect(find.text('6 productos'), findsOneWidget);

      api.responde('GET', ApiConstants.productos, {
        'detail': 'boom',
      }, estado: 500);
      llave.currentState!.recargar();
      await tester.pump();
      expect(totalVisible(), findsNothing, reason: 'mientras vuelve a cargar');
      await esperarRed(tester);

      expect(find.text(criterio), findsOneWidget);
      expect(totalVisible(), findsNothing, reason: 'la consulta fallo');
    });

    // ---------------------------------------------------------- forma real

    testWidgets('forma real: las filas tal como las entrega el backend', (
      tester,
    ) async {
      // Respuesta de `GET /productos/?page_size=2` y fila con descripcion nula
      // (backend.md, seccion 6.1). Aqui importa la forma de las filas, no la
      // paginacion: con `num_pages` real (39) la lista, que ahora pide sola la
      // pagina siguiente mientras lo cargado no llena la pantalla, seguiria
      // pidiendo paginas a un servidor simulado que repite la primera.
      api.responde('GET', ApiConstants.productos, {
        'count': 77,
        'page': 1,
        'page_size': 2,
        'num_pages': 1,
        'results': [
          {
            'id': 'f4cf36a5-450f-431a-af6e-68764fcf6e45',
            'sku': 'EJ-001',
            'nombre': 'Bomba centrífuga 1/2 HP',
            'descripcion': 'Producto de ejemplo 1',
            'costo_referencia': '137.5000',
            'precio_venta': '199.3800',
            'stock_minimo': '10.000',
            'activo': true,
          },
          {
            'id': 'adbd31c6-ccdd-467f-9a24-fa6355bbc326',
            'sku': 'PRD-0030',
            'nombre': 'Manguera reforzada tipo 2',
            'descripcion': null,
            'costo_referencia': '11.0000',
            'precio_venta': '160.0000',
            'stock_minimo': '5.000',
            'activo': true,
          },
        ],
      });
      await abrir(
        tester,
        permisos: const [Permisos.productosLeer, Permisos.productosEditar],
      );

      expect(find.text('77 productos'), findsOneWidget);
      expect(
        find.text('EJ-001 · Precio \$199.38 · Costo \$137.50'),
        findsOneWidget,
      );
      expect(find.text('Mín. 10'), findsOneWidget);
      expect(
        find.text('PRD-0030 · Precio \$160.00 · Costo \$11.00'),
        findsOneWidget,
      );
      expect(find.text('Mín. 5'), findsOneWidget);
    });

    testWidgets('forma real: existencias de la vista v_stock_disponible', (
      tester,
    ) async {
      api.responde('GET', ApiConstants.productos, {
        'count': 2,
        'page': 1,
        'page_size': 100,
        'num_pages': 1,
        'results': [
          {
            'id': 'f4cf36a5-450f-431a-af6e-68764fcf6e45',
            'sku': 'EJ-001',
            'nombre': 'Bomba centrífuga 1/2 HP',
            'descripcion': 'Producto de ejemplo 1',
            'costo_referencia': '137.5000',
            'precio_venta': '199.3800',
            'stock_minimo': '10.000',
            'activo': true,
          },
          {
            'id': '89711314-2576-4d5a-be0b-71ab896e749e',
            'sku': 'EJ-002',
            'nombre': 'Válvula de bola 1/2 HP',
            'descripcion': 'Producto de ejemplo 2',
            'costo_referencia': '155.0000',
            'precio_venta': '224.7500',
            'stock_minimo': '15.000',
            'activo': true,
          },
        ],
      });
      // EJ-001 tiene 35 en un almacen; EJ-002 nunca se movio (sin fila).
      api.responde('GET', ApiConstants.stockDisponible, {
        'count': 1,
        'page': 1,
        'page_size': 100,
        'num_pages': 1,
        'results': [
          {
            'sku': 'EJ-001',
            'producto': 'Bomba centrífuga 1/2 HP',
            'almacen': 'Almacén Ejemplo Sur',
            'cantidad': '35.000',
            'reservado': '0.000',
            'disponible': '35.000',
          },
        ],
      });
      await abrir(tester, permisos: conStock);

      await tocar(tester, 'Con existencias');
      expect(nombres(tester), ['Bomba centrífuga 1/2 HP']);
      expect(find.text('Mín. 10 · Disp. 35'), findsOneWidget);

      await tocar(tester, 'Sin existencias');
      expect(nombres(tester), ['Válvula de bola 1/2 HP']);
      expect(find.text('Mín. 15 · Disp. 0'), findsOneWidget);
    });

    testWidgets('el minimo con decimales se muestra sin ceros de relleno', (
      tester,
    ) async {
      instalarCatalogo([
        producto('D-1', nombre: 'Cable', minimo: '2.500'),
        producto('D-2', nombre: 'Tubo', minimo: '1250.000'),
      ]);
      await abrir(tester);

      expect(find.text('Mín. 2.5'), findsOneWidget);
      expect(find.text('Mín. 1,250'), findsOneWidget);
    });

    // --------------------------------------------------------------- ficha

    testWidgets('tocar una fila abre la ficha del producto', (tester) async {
      instalarCatalogo(catalogo);
      await abrir(tester);

      await tester.tap(find.text('Motor eléctrico'));
      await tester.pumpAndSettle();

      expect(find.text('Ficha del producto'), findsOneWidget);
      expect(find.text('EJ-004'), findsOneWidget);

      // Volver sin cambios no recarga el catalogo.
      await tester.tap(find.byTooltip('Volver'));
      await tester.pumpAndSettle();
      expect(find.text('Ficha del producto'), findsNothing);
      expect(api.de('GET', ApiConstants.productos), hasLength(1));
    });

    testWidgets('al volver de la ficha con cambios recarga el catalogo', (
      tester,
    ) async {
      instalarCatalogo(catalogo);
      final abiertos = <String>[];
      await abrir(
        tester,
        abrirFicha: (contexto, p) async {
          abiertos.add(p.sku);
          return true;
        },
      );

      await tester.tap(find.text('Motor eléctrico'));
      await tester.pump();
      await esperarRed(tester);

      expect(abiertos, ['EJ-004']);
      expect(api.de('GET', ApiConstants.productos), hasLength(2));
      expect(ultima('GET', ApiConstants.productos)['page'], '1');
    });

    testWidgets('al volver de la ficha sin cambios no recarga', (tester) async {
      instalarCatalogo(catalogo);
      await abrir(tester, abrirFicha: (contexto, p) async => false);

      await tester.tap(find.text('Motor eléctrico'));
      await tester.pump();
      await esperarRed(tester);

      expect(api.de('GET', ApiConstants.productos), hasLength(1));
    });

    testWidgets('un doble toque abre una sola ficha', (tester) async {
      instalarCatalogo(catalogo);
      final cierre = Completer<bool>();
      var aperturas = 0;
      await abrir(
        tester,
        abrirFicha: (contexto, p) {
          aperturas++;
          return cierre.future;
        },
      );

      await tester.tap(find.text('Motor eléctrico'));
      await tester.tap(find.text('Motor eléctrico'));
      await tester.pump();
      expect(aperturas, 1);

      // Al volver se puede abrir otra.
      cierre.complete(false);
      await tester.pump();
      await tester.pump();
      await tester.tap(find.text('Motor eléctrico'));
      await tester.pump();
      expect(aperturas, 2);
    });

    // --------------------------------------------- carga, error y vacio

    testWidgets('mientras carga, el buscador y los filtros siguen a la vista', (
      tester,
    ) async {
      instalarCatalogo(catalogo);
      await abrir(tester, permisos: conStock, esperar: false);

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Activos'), findsOneWidget);
      expect(find.text('Con existencias'), findsOneWidget);
      // Aun no hay total que anunciar.
      expect(totalVisible(), findsNothing);

      await esperarRed(tester);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets(
      'si falla la consulta, el texto del criterio y los filtros siguen',
      (tester) async {
        api.responde('GET', ApiConstants.productos, {
          'detail': 'boom',
        }, estado: 500);
        await abrir(tester, permisos: conStock);

        expect(find.text(criterio), findsOneWidget);
        expect(find.text('Intente de nuevo en unos minutos.'), findsOneWidget);
        expect(find.text('Reintentar'), findsOneWidget);
        expect(find.text('boom'), findsNothing);
        // Mas importante: se puede cambiar de filtro o de busqueda para salir.
        expect(find.byType(TextField), findsOneWidget);
        expect(find.text('Activos'), findsOneWidget);
        expect(find.text('Todos'), findsOneWidget);
        expect(totalVisible(), findsNothing);

        instalarCatalogo(catalogo);
        await tester.tap(find.text('Reintentar'));
        await tester.pump();
        await esperarRed(tester);
        expect(find.text(criterio), findsNothing);
        expect(find.text('6 productos'), findsOneWidget);
      },
    );

    testWidgets(
      'sin conexion muestra el texto del criterio, no la URL tecnica',
      (tester) async {
        api.en(
          'GET',
          ApiConstants.productos,
          (_) => throw Exception('sin red'),
        );
        await abrir(tester);

        expect(find.text(criterio), findsOneWidget);
        expect(
          find.text(
            'No se pudo conectar con el servidor. Revise su conexión e '
            'intente de nuevo.',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('Destino'), findsNothing);
        expect(find.text('Reintentar'), findsOneWidget);
      },
    );

    testWidgets('una respuesta ilegible tampoco deja la lista cargando', (
      tester,
    ) async {
      // `count` no es numero: sin proteccion, la lista se quedaria girando.
      api.responde('GET', ApiConstants.productos, {
        'count': 'muchos',
        'results': const [],
      });
      await abrir(tester);

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text(criterio), findsOneWidget);
      // No se sabe explicar el fallo: ni se inventa que no hay red ni que el
      // servidor fallo.
      expect(find.textContaining('conectar'), findsNothing);
      expect(find.textContaining('unos minutos'), findsNothing);
    });

    testWidgets('el 403 del listado dice que falta permiso, no el criterio', (
      tester,
    ) async {
      api.responde('GET', ApiConstants.productos, {
        'detail': 'No cuenta con permisos para esta operacion',
        'permiso_requerido': 'inventario:productos:leer',
      }, estado: 403);
      await abrir(tester);

      expect(find.text('Sin permiso para ver esto'), findsOneWidget);
      expect(find.text(criterio), findsNothing);
      expect(find.text('Reintentar'), findsNothing);
    });

    testWidgets('sin productos dice que el catalogo esta vacio', (
      tester,
    ) async {
      instalarCatalogo(const []);
      await abrir(tester, permisos: conStock);

      expect(find.text('No hay productos en el catálogo'), findsOneWidget);
      expect(find.text('0 productos'), findsOneWidget);

      await tocar(tester, 'Todos');
      expect(find.text('No hay productos en el catálogo'), findsOneWidget);

      await tocar(tester, 'Descontinuados');
      expect(
        find.text('Sin resultados: no hay productos descontinuados'),
        findsOneWidget,
      );
    });

    // -------------------------------------------------- estado y permisos

    testWidgets('al cambiar de pestana conserva busqueda, filtros y datos', (
      tester,
    ) async {
      instalarCatalogo(catalogo);
      tester.view.physicalSize = alta;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: sesionConPermisos(const [Permisos.productosLeer]),
          child: MaterialApp(
            // Tres pestanas: con dos, la vecina se queda armada de todos modos
            // y la prueba no distinguiria si se conserva el estado.
            home: DefaultTabController(
              length: 3,
              child: Scaffold(
                appBar: AppBar(
                  bottom: const TabBar(
                    tabs: [
                      Tab(text: 'Uno'),
                      Tab(text: 'Dos'),
                      Tab(text: 'Tres'),
                    ],
                  ),
                ),
                body: const TabBarView(
                  children: [
                    ProductosTab(),
                    Center(child: Text('otra')),
                    Center(child: Text('lejana')),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await esperarRed(tester);
      await tocar(tester, 'Todos');
      await tester.enterText(find.byType(TextField), 'motor');
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);
      final pedidos = api.peticiones.length;

      // Un campo con el foco mantiene viva su pagina (EditableText lo hace
      // solo): se lo quito para que la prueba dependa de la pestana y no de eso.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();

      // "Tres" no es vecina de "Uno": sin AutomaticKeepAlive Flutter la
      // desarmaria y al volver el buscador estaria vacio.
      await tester.tap(find.text('Tres'));
      await tester.pumpAndSettle();
      expect(find.text('lejana'), findsOneWidget);
      await tester.tap(find.text('Uno'));
      await tester.pumpAndSettle();

      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'motor',
      );
      expect(find.text('Motor eléctrico'), findsOneWidget);
      expect(find.text('1 producto'), findsOneWidget);
      expect(api.peticiones.length, pedidos, reason: 'no vuelve a pedir nada');
    });

    testWidgets(
      'si pierde el permiso de stock con un filtro puesto vuelve al listado normal',
      (tester) async {
        instalarCatalogo(catalogo);
        instalarStock(stock);
        final sesion = sesionConPermisos(conStock);
        await abrir(tester, sesion: sesion, pantalla: alta);
        await tocar(tester, 'Con existencias');
        expect(nombres(tester), hasLength(3));

        // La sesion se actualiza y ya no incluye el stock.
        sesion.simularContexto(
          sesionConPermisos(const [Permisos.productosLeer]).contexto!,
        );
        await tester.pump();
        await tester.pump();
        await esperarRed(tester);

        expect(find.text('Con existencias'), findsNothing);
        expect(nombres(tester), hasLength(6));
        expect(find.textContaining('Disp.'), findsNothing);
        expect(ultima('GET', ApiConstants.productos), {
          'page': '1',
          'activo': 'true',
        });
      },
    );

    // ----------------------------------------------------- accesibilidad

    testWidgets('las pastillas marcan la elegida con texto accesible', (
      tester,
    ) async {
      instalarCatalogo(catalogo);
      final semantica = tester.ensureSemantics();
      await abrir(tester, permisos: conStock);

      expect(
        tester.getSemantics(find.widgetWithText(ChoiceChip, 'Activos')),
        isSemantics(label: 'Activos', isSelected: true, isButton: true),
      );
      expect(
        tester.getSemantics(find.widgetWithText(ChoiceChip, 'Todos')),
        isSemantics(label: 'Todos', isSelected: false, isButton: true),
      );
      semantica.dispose();
    });

    testWidgets('cumple las guias de area tactil y de etiquetas', (
      tester,
    ) async {
      instalarCatalogo(catalogo);
      instalarStock(stock);
      final semantica = tester.ensureSemantics();
      await abrir(tester, permisos: conStock, pantalla: alta);
      await tester.enterText(find.byType(TextField), 'a');
      await tester.pump();

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantica.dispose();
    });

    testWidgets('cumple la guia de contraste de texto', (tester) async {
      instalarCatalogo(catalogo);
      instalarStock(stock);
      final semantica = tester.ensureSemantics();
      await abrir(tester, permisos: conStock, pantalla: alta);
      await tocar(tester, 'Todos');
      await tocar(tester, 'Con existencias');

      await expectLater(tester, meetsGuideline(textContrastGuideline));
      semantica.dispose();
    });

    testWidgets(
      'ningun texto es menor de 12 ni usa el gris reservado a iconos',
      (tester) async {
        instalarCatalogo(catalogo);
        instalarStock(stock);
        await abrir(tester, permisos: conStock, pantalla: alta);
        await tocar(tester, 'Todos');
        await tocar(tester, 'Con existencias');

        for (final texto in tester.widgetList<Text>(find.byType(Text))) {
          final estilo = texto.style;
          expect(
            estilo?.fontSize ?? 14,
            greaterThanOrEqualTo(12),
            reason: '"${texto.data}"',
          );
          expect(
            estilo?.color,
            isNot(AppColors.grey),
            reason: '"${texto.data}" usa el gris de los iconos',
          );
        }
      },
    );

    testWidgets(
      'con texto al doble de tamano y nombres largos no se desborda',
      (tester) async {
        instalarCatalogo([
          producto(
            'SKU-MUY-LARGO-CON-MUCHOS-CARACTERES-0001',
            nombre:
                'Bomba centrífuga multietapa de acero inoxidable para uso '
                'industrial pesado 1/2 HP',
            activo: false,
          ),
          producto('EJ-002', nombre: 'Corto'),
        ]);
        instalarStock([
          existencia(
            'SKU-MUY-LARGO-CON-MUCHOS-CARACTERES-0001',
            'Norte',
            '8.000',
          ),
        ]);
        await abrir(
          tester,
          permisos: [...conStock, Permisos.productosEditar],
          escalaTexto: 2.0,
          pantalla: const Size(360, 1600),
        );
        await tocar(tester, 'Todos');
        await tocar(tester, 'Con existencias');

        expect(tester.takeException(), isNull);
        expect(find.text('Descontinuado'), findsOneWidget);
      },
    );

    testWidgets('en una pantalla angosta de 320 dp tampoco se desborda', (
      tester,
    ) async {
      instalarCatalogo(catalogo);
      instalarStock(stock);
      await abrir(
        tester,
        permisos: [...conStock, Permisos.productosEditar],
        pantalla: const Size(320, 1400),
      );
      await tocar(tester, 'Todos');
      await tocar(tester, 'Bajo el mínimo');

      expect(tester.takeException(), isNull);
      expect(nombres(tester), isNotEmpty);
    });
  });
}
