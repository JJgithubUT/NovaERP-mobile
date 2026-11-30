import 'package:flutter_test/flutter_test.dart';
import 'package:novaerpmobile/core/config/api_constants.dart';
import 'package:novaerpmobile/services/inventario_service.dart';

import 'ayuda/api_falsa.dart';

/// Consultas BASE del servicio de inventario, contra un backend simulado:
/// que parametros salen (y cuales no) y que recorra todas las paginas.
void main() {
  late ApiFalsa api;
  final servicio = InventarioService();

  setUp(() => api = ApiFalsa.instalar());
  tearDown(ApiFalsa.restaurar);

  Map<String, dynamic> producto(String sku) => {
    'id': 'id-$sku',
    'sku': sku,
    'nombre': 'Producto $sku',
    'descripcion': null,
    'costo_referencia': '10.0000',
    'precio_venta': '15.0000',
    'stock_minimo': '5.000',
    'activo': true,
  };

  Map<String, dynamic> existencia(String sku, String almacen, String n) => {
    'sku': sku,
    'producto': 'Producto $sku',
    'almacen': almacen,
    'cantidad': n,
    'reservado': '0.000',
    'disponible': n,
  };

  test(
    'productos manda pagina, tamano, busqueda y activo; omite lo vacio',
    () async {
      api.responde(
        'GET',
        ApiConstants.productos,
        ApiFalsa.pagina([producto('A')]),
      );

      await servicio.productos(
        pagina: 2,
        tamano: 100,
        busqueda: 'tor',
        soloActivos: true,
      );
      await servicio.productos(busqueda: '  ');

      final q = api.de('GET', ApiConstants.productos);
      expect(q[0].query, {
        'page': '2',
        'page_size': '100',
        'search': 'tor',
        'activo': 'true',
      });
      // Un filtro vacio no se manda: el backend lo leeria como false/invalido.
      expect(q[1].query, {'page': '1'});
    },
  );

  test('soloActivos=false se manda como false, no se omite', () async {
    api.responde('GET', ApiConstants.productos, ApiFalsa.pagina(const []));

    await servicio.productos(soloActivos: false);

    expect(api.peticiones.single.query['activo'], 'false');
  });

  test('almacenesActivos recorre todas las paginas', () async {
    api.en('GET', ApiConstants.almacenes, (p) {
      final pagina = int.parse(p.query['page']!);
      return Respuesta(
        200,
        ApiFalsa.pagina(
          [
            {
              'id': 'a$pagina',
              'nombre': 'Almacén $pagina',
              'ubicacion': null,
              'activo': true,
            },
          ],
          paginaActual: pagina,
          numPaginas: 3,
        ),
      );
    });

    final almacenes = await servicio.almacenesActivos();

    expect(almacenes.map((a) => a.id), ['a1', 'a2', 'a3']);
    final consultas = api.de('GET', ApiConstants.almacenes);
    expect(consultas, hasLength(3));
    expect(consultas.every((c) => c.query['activo'] == 'true'), isTrue);
    expect(consultas.every((c) => c.query['page_size'] == '100'), isTrue);
  });

  test('existencias junta las paginas y pasa los filtros', () async {
    api.en('GET', ApiConstants.stockDisponible, (p) {
      final pagina = int.parse(p.query['page']!);
      return Respuesta(
        200,
        ApiFalsa.pagina(
          [existencia('A', 'Norte $pagina', '$pagina.000')],
          paginaActual: pagina,
          numPaginas: 2,
          total: 2,
        ),
      );
    });

    final filas = await servicio.existencias(productoId: 'p1');

    expect(filas.map((f) => f.cantidad), ['1.000', '2.000']);
    for (final c in api.de('GET', ApiConstants.stockDisponible)) {
      expect(c.query['producto_id'], 'p1');
      expect(c.query.containsKey('almacen_id'), isFalse);
    }
    // Cuadra con el total del servidor: se recorre una sola vez.
    expect(api.de('GET', ApiConstants.stockDisponible), hasLength(2));
  });

  group('recorrerPaginas: el orden del backend puede tener empates', () {
    /// Respuesta de una pagina de [filas] (cada una con su clave) dentro de un
    /// listado de [total] filas repartido en [numPaginas] paginas.
    Respuesta pagina(
      List<String> claves,
      int numero,
      int numPaginas,
      int total,
    ) => Respuesta(
      200,
      ApiFalsa.pagina(
        [for (final c in claves) existencia(c, 'Norte', '1.000')],
        paginaActual: numero,
        numPaginas: numPaginas,
        total: total,
      ),
    );

    test(
      'una fila repetida en el borde de dos paginas se cuenta una vez',
      () async {
        // El empate hizo que B saliera al final de la pagina 1 y al inicio de la 2.
        api.en('GET', ApiConstants.stockDisponible, (p) {
          return p.query['page'] == '1'
              ? pagina(['A', 'B'], 1, 2, 3)
              : pagina(['B', 'C'], 2, 2, 3);
        });

        final filas = await servicio.existencias();

        expect(filas.map((f) => f.sku), ['A', 'B', 'C']);
        expect(api.de('GET', ApiConstants.stockDisponible), hasLength(2));
      },
    );

    test('si una fila se salto, recorre otra vez y entrega las 4', () async {
      var recorrido = 0;
      api.en('GET', ApiConstants.stockDisponible, (p) {
        if (p.query['page'] == '1') recorrido++;
        if (recorrido == 1) {
          // Primer recorrido: B repetida y C saltada (se declaran 4).
          return p.query['page'] == '1'
              ? pagina(['A', 'B'], 1, 2, 4)
              : pagina(['B', 'D'], 2, 2, 4);
        }
        return p.query['page'] == '1'
            ? pagina(['A', 'B'], 1, 2, 4)
            : pagina(['C', 'D'], 2, 2, 4);
      });

      final filas = await servicio.existencias();

      expect(filas.map((f) => f.sku), ['A', 'B', 'C', 'D']);
      expect(recorrido, 2);
      expect(api.de('GET', ApiConstants.stockDisponible), hasLength(4));
    });

    test('si tras reintentar sigue sin cuadrar, entrega lo reunido (una sola '
        'repeticion)', () async {
      api.en('GET', ApiConstants.stockDisponible, (p) {
        return p.query['page'] == '1'
            ? pagina(['A', 'B'], 1, 2, 5)
            : pagina(['B', 'C'], 2, 2, 5);
      });

      final filas = await servicio.existencias();

      expect(filas.map((f) => f.sku), ['A', 'B', 'C']);
      // Dos recorridos de dos paginas: no hay mas intentos.
      expect(api.de('GET', ApiConstants.stockDisponible), hasLength(4));
    });

    test('con maxFilas se detiene y avisa que quedaron mas', () async {
      var peticiones = 0;
      api.en('GET', ApiConstants.stockDisponible, (p) {
        peticiones++;
        final n = int.parse(p.query['page']!);
        return pagina(['P${n}a', 'P${n}b', 'P${n}c'], n, 5, 15);
      });

      final recorrido = await servicio.recorrerPaginas(
        (n) => servicio.stockDisponible(pagina: n),
        clave: (f) => f.sku,
        maxFilas: 5,
      );

      expect(recorrido.truncado, isTrue);
      expect(recorrido.filas, hasLength(5));
      expect(recorrido.filas.first.sku, 'P1a');
      // 2 paginas (6 filas) bastan para reunir 5: no pide las otras 3.
      expect(peticiones, 2);
    });

    test(
      'con maxFilas y sin mas paginas entrega todo sin marcar recorte',
      () async {
        api.en('GET', ApiConstants.stockDisponible, (p) {
          return pagina(['A', 'B', 'C', 'D', 'E', 'F'], 1, 1, 6);
        });

        final recorrido = await servicio.recorrerPaginas(
          (n) => servicio.stockDisponible(pagina: n),
          clave: (f) => f.sku,
          maxFilas: 5,
        );

        expect(recorrido.truncado, isFalse);
        expect(recorrido.filas, hasLength(6));
      },
    );
  });

  test(
    'existenciaEn devuelve la fila, o null si el par nunca se movio',
    () async {
      api.responde(
        'GET',
        ApiConstants.stockDisponible,
        ApiFalsa.pagina([existencia('A', 'Norte', '35.000')]),
      );
      final fila = await servicio.existenciaEn(productoId: 'p', almacenId: 'a');
      expect(fila?.cantidad, '35.000');

      api.responde(
        'GET',
        ApiConstants.stockDisponible,
        ApiFalsa.pagina(const []),
      );
      expect(
        await servicio.existenciaEn(productoId: 'p', almacenId: 'a'),
        isNull,
      );
    },
  );
}
