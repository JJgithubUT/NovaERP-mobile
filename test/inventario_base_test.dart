import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novaerpmobile/core/auth/permisos.dart';
import 'package:novaerpmobile/core/config/api_constants.dart';
import 'package:novaerpmobile/core/network/api_exception.dart';
import 'package:novaerpmobile/core/utils/decimal.dart';
import 'package:novaerpmobile/core/widgets/campo_formulario.dart';
import 'package:novaerpmobile/models/inventario.dart';
import 'package:novaerpmobile/screens/inventory/detalle_producto.dart';
import 'package:novaerpmobile/screens/inventory/widgets/chip_filtro.dart';
import 'package:novaerpmobile/screens/inventory/widgets/mensajes_error.dart';
import 'package:novaerpmobile/screens/inventory/widgets/pantalla_formulario.dart';
import 'package:novaerpmobile/screens/inventory/widgets/selectores.dart';
import 'package:novaerpmobile/screens/inventory/widgets/tarjeta_existencia.dart';
import 'package:provider/provider.dart';

import 'ayuda/api_falsa.dart';

/// Piezas BASE de inventario que usan varias HU: textos de error, selectores,
/// chip de filtro, tarjeta de existencia y las puertas de permiso.
void main() {
  late ApiFalsa api;

  setUp(() => api = ApiFalsa.instalar());
  tearDown(ApiFalsa.restaurar);

  const criterio = 'No fue posible registrar el producto.';

  group('textoDeError: primero el mensaje del criterio, luego la causa', () {
    test('una regla de negocio agrega lo que dijo el servidor', () {
      const e = ApiException(
        statusCode: 422,
        mensaje: 'SKU ya existe en este tenant.',
        campo: 'sku',
      );

      expect(
        textoDeError(e, criterio),
        '$criterio\nSKU ya existe en este tenant.',
      );
    });

    test('el 422 de stock insuficiente agrega la existencia real', () {
      const e = ApiException(
        statusCode: 422,
        mensaje:
            'Stock insuficiente: la operacion dejaria el stock por debajo de '
            'cero.',
        extra: {'stock_actual': '5.000', 'campo': 'cantidad'},
      );

      expect(textoDeError(e, criterio), contains('Existencia actual: 5.'));
    });

    test('sin red no se muestra la URL tecnica del cliente', () {
      const e = ApiException(
        mensaje: 'No se pudo establecer la conexión.\n\nDestino: http://x/',
      );

      final texto = textoDeError(e, criterio);

      expect(texto, startsWith(criterio));
      expect(texto, contains('Revise su conexión'));
      expect(texto, isNot(contains('Destino')));
    });

    test('403 y 5xx tienen su propia explicacion', () {
      expect(
        textoDeError(
          const ApiException(statusCode: 403, mensaje: 'x'),
          criterio,
        ),
        contains('No cuenta con permisos'),
      );
      expect(
        textoDeError(
          const ApiException(statusCode: 500, mensaje: 'Traceback...'),
          criterio,
        ),
        '$criterio\nIntente de nuevo en unos minutos.',
      );
    });

    test('un error que no es de la API deja solo el criterio', () {
      expect(textoDeError(StateError('x'), criterio), criterio);
    });
  });

  group('puertas de permiso', () {
    test('el kardex abre Inventario y no Reportes', () {
      expect(Permisos.puertaInventario, contains(Permisos.kardexLeer));
      expect(Permisos.puertaReportes, isNot(contains(Permisos.kardexLeer)));
    });

    test('la valuacion abre Reportes y no Inventario', () {
      expect(Permisos.puertaReportes, contains(Permisos.valuacionLeer));
      expect(
        Permisos.puertaInventario,
        isNot(contains(Permisos.valuacionLeer)),
      );
    });

    test('el costo solo lo ve quien edita el catalogo o ve la valuacion', () {
      expect(sesionConPermisos([Permisos.productosLeer]).veCostos, isFalse);
      expect(sesionConPermisos([Permisos.productosEditar]).veCostos, isTrue);
      expect(sesionConPermisos([Permisos.valuacionLeer]).veCostos, isTrue);
    });
  });

  group('selectores', () {
    Widget app(Future<void> Function(BuildContext) abrir) => MaterialApp(
      home: Builder(
        builder: (contexto) => Scaffold(
          body: TextButton(
            onPressed: () => abrir(contexto),
            child: const Text('abrir'),
          ),
        ),
      ),
    );

    Map<String, dynamic> prod(String sku, {bool activo = true}) => {
      'id': 'id-$sku',
      'sku': sku,
      'nombre': 'Producto $sku',
      'descripcion': null,
      'costo_referencia': '1.0000',
      'precio_venta': '2.0000',
      'stock_minimo': '0.000',
      'activo': activo,
    };

    testWidgets('elegirProducto busca al escribir, con una pausa', (
      tester,
    ) async {
      api.en('GET', ApiConstants.productos, (p) {
        final busqueda = p.query['search'];
        return Respuesta(
          200,
          ApiFalsa.pagina([
            if (busqueda == null) prod('A-1') else prod('TOR-9'),
          ]),
        );
      });
      Producto? elegido;
      await tester.pumpWidget(
        app((c) async => elegido = await elegirProducto(c)),
      );
      await tester.tap(find.text('abrir'));
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);
      expect(find.text('Producto A-1'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'tor');
      // Antes de la pausa no se pide nada nuevo.
      await tester.pump(const Duration(milliseconds: 100));
      expect(api.de('GET', ApiConstants.productos), hasLength(1));
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);

      final consultas = api.de('GET', ApiConstants.productos);
      expect(consultas.last.query['search'], 'tor');
      // Para registrar operaciones solo se ofrecen los activos.
      expect(consultas.last.query['activo'], 'true');
      expect(find.text('Producto TOR-9'), findsOneWidget);

      await tester.tap(find.text('Producto TOR-9'));
      await tester.pumpAndSettle();
      expect(elegido?.sku, 'TOR-9');
    });

    testWidgets(
      'elegirProducto como filtro tambien ofrece los descontinuados',
      (tester) async {
        api.responde(
          'GET',
          ApiConstants.productos,
          ApiFalsa.pagina([prod('VIEJO', activo: false)]),
        );
        await tester.pumpWidget(
          app((c) async => elegirProducto(c, soloActivos: false)),
        );
        await tester.tap(find.text('abrir'));
        await tester.pump(const Duration(milliseconds: 400));
        await esperarRed(tester);

        expect(api.peticiones.single.query.containsKey('activo'), isFalse);
        expect(find.text('VIEJO · Descontinuado'), findsOneWidget);
      },
    );

    testWidgets('elegirAlmacen carga la lista, reintenta si falla y excluye', (
      tester,
    ) async {
      var intentos = 0;
      api.en('GET', ApiConstants.almacenes, (_) {
        intentos++;
        if (intentos == 1) return const Respuesta(500, {'detail': 'boom'});
        return Respuesta(
          200,
          ApiFalsa.pagina([
            {'id': 'a1', 'nombre': 'Norte', 'ubicacion': 'MTY', 'activo': true},
            {'id': 'a2', 'nombre': 'Sur', 'ubicacion': null, 'activo': true},
          ]),
        );
      });
      Almacen? elegido;
      await tester.pumpWidget(
        app(
          (c) async => elegido = await elegirAlmacen(
            c,
            excluirId: 'a1',
            titulo: 'Destino',
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);

      // Falla la primera vez: se avisa y se ofrece reintentar (no se queda
      // diciendo "no hay almacenes").
      expect(find.text('Reintentar'), findsOneWidget);
      expect(find.text('No hay almacenes disponibles'), findsNothing);

      await tester.tap(find.text('Reintentar'));
      await tester.pump();
      await esperarRed(tester);

      expect(find.text('Destino'), findsOneWidget);
      expect(
        find.text('Norte'),
        findsNothing,
        reason: 'excluido por excluirId',
      );
      expect(find.text('Sur'), findsOneWidget);
      await tester.tap(find.text('Sur'));
      await tester.pumpAndSettle();
      expect(elegido?.id, 'a2');
    });

    testWidgets('CampoSeleccion con etiqueta anuncia producto y eleccion', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CampoSeleccion(
              icono: Icons.inventory_2_outlined,
              etiqueta: 'Producto',
              marcador: 'Elegir producto',
              texto: 'Tornillo',
              detalle: 'SKU-1',
              onTap: () {},
            ),
          ),
        ),
      );

      expect(find.text('Producto'), findsOneWidget);
      expect(find.text('Tornillo'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Producto: Tornillo, SKU-1'),
        findsOneWidget,
      );
    });
  });

  group('ChipFiltro', () {
    testWidgets('sin valor muestra el marcador; con valor, la x lo quita', (
      tester,
    ) async {
      var limpio = 0;
      Widget chip(String? valor) => MaterialApp(
        home: Scaffold(
          body: ChipFiltro(
            icono: Icons.inventory_2_outlined,
            marcador: 'Todos los productos',
            valor: valor,
            onTap: () {},
            onLimpiar: () => limpio++,
          ),
        ),
      );

      await tester.pumpWidget(chip(null));
      expect(find.text('Todos los productos'), findsOneWidget);
      expect(find.byIcon(Icons.close), findsNothing);

      await tester.pumpWidget(chip('Tornillo'));
      expect(find.text('Tornillo'), findsOneWidget);
      // La x se puede tocar con el pulgar (36 dp, no los 15 de la app vieja).
      expect(
        tester.getSize(find.byType(InkResponse)).shortestSide,
        greaterThanOrEqualTo(36),
      );
      await tester.tap(find.byIcon(Icons.close));
      expect(limpio, 1);
    });
  });

  group('TarjetaExistencia', () {
    Map<String, dynamic> fila(String cantidad, String disponible) => {
      'sku': 'A',
      'producto': 'Producto A',
      'almacen': 'Norte',
      'cantidad': cantidad,
      'reservado': '0.000',
      'disponible': disponible,
    };

    Widget tarjeta({
      String? producto = 'p',
      String? almacen = 'a',
      Decimal? cambio,
      ValueChanged<StockDisponible?>? alCargar,
    }) => MaterialApp(
      home: Scaffold(
        body: TarjetaExistencia(
          productoId: producto,
          almacenId: almacen,
          cambio: cambio,
          alCargar: alCargar,
        ),
      ),
    );

    testWidgets('muestra fisico y disponible, y el saldo resultante', (
      tester,
    ) async {
      api.responde(
        'GET',
        ApiConstants.stockDisponible,
        ApiFalsa.pagina([fila('35.000', '30.000')]),
      );
      StockDisponible? cargada;
      await tester.pumpWidget(
        tarjeta(cambio: Decimal.parse('-5'), alCargar: (f) => cargada = f),
      );
      await esperarRed(tester);

      expect(find.text('Físico 35 · Disponible 30'), findsOneWidget);
      expect(find.text('Saldo resultante: 30'), findsOneWidget);
      expect(cargada?.cantidad, '35.000');
    });

    testWidgets('un par sin movimientos se explica y no es un error', (
      tester,
    ) async {
      api.responde(
        'GET',
        ApiConstants.stockDisponible,
        ApiFalsa.pagina(const []),
      );
      await tester.pumpWidget(tarjeta(cambio: Decimal.parse('4')));
      await esperarRed(tester);

      expect(
        find.textContaining('nunca ha tenido movimientos'),
        findsOneWidget,
      );
      expect(find.text('Saldo resultante: 4'), findsOneWidget);
    });

    testWidgets('sin producto o sin almacen no consulta ni pinta nada', (
      tester,
    ) async {
      await tester.pumpWidget(tarjeta(almacen: null));
      await esperarRed(tester);

      expect(api.peticiones, isEmpty);
      expect(find.byType(TarjetaExistencia), findsOneWidget);
      expect(find.textContaining('Físico'), findsNothing);
    });

    testWidgets('si falla la consulta ofrece reintentar', (tester) async {
      api.responde('GET', ApiConstants.stockDisponible, {
        'detail': 'x',
      }, estado: 403);
      StockDisponible? cargada = StockDisponible.fromJson(const {});
      await tester.pumpWidget(tarjeta(alCargar: (f) => cargada = f));
      await esperarRed(tester);

      expect(find.text('No se pudo consultar la existencia.'), findsOneWidget);
      expect(find.text('Reintentar'), findsOneWidget);
      expect(cargada, isNull);
    });
  });

  group('ficha del producto: existencias frente al minimo', () {
    Producto conMinimo(String minimo) => Producto(
      id: 'p-1',
      sku: 'EJ-001',
      nombre: 'Bomba centrífuga',
      descripcion: 'Producto de ejemplo',
      costoReferencia: '10.0000',
      precioVenta: '20.0000',
      stockMinimo: minimo,
      activo: true,
    );

    Map<String, dynamic> existencia(String almacen, String cantidad) => {
      'sku': 'EJ-001',
      'producto': 'Bomba centrífuga',
      'almacen': almacen,
      'cantidad': cantidad,
      'reservado': '0.000',
      'disponible': cantidad,
    };

    Future<void> abrirFicha(
      WidgetTester tester,
      Producto producto,
      List<Map<String, dynamic>> filas,
    ) async {
      api.responde('GET', ApiConstants.stockDisponible, ApiFalsa.pagina(filas));
      tester.view.physicalSize = const Size(411, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: sesionConPermisos([
            Permisos.productosLeer,
            Permisos.stockLeer,
          ]),
          child: MaterialApp(
            home: Builder(
              builder: (contexto) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => abrirDetalleProducto(contexto, producto),
                    child: const Text('abrir'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      await esperarRed(tester);
    }

    testWidgets('por debajo del minimo lo dice', (tester) async {
      await abrirFicha(tester, conMinimo('5.000'), [
        existencia('Norte', '3.000'),
      ]);

      expect(find.text('Por debajo del mínimo'), findsOneWidget);
      expect(find.text('En el mínimo'), findsNothing);
    });

    testWidgets('con la existencia IGUAL al minimo dice "En el mínimo", no '
        '"por debajo" (igual que la pestana Alertas)', (tester) async {
      await abrirFicha(tester, conMinimo('5.000'), [
        existencia('Norte', '5.000'),
      ]);

      expect(find.text('En el mínimo'), findsOneWidget);
      expect(find.text('Por debajo del mínimo'), findsNothing);
    });

    testWidgets('sobre el minimo no avisa nada', (tester) async {
      await abrirFicha(tester, conMinimo('5.000'), [
        existencia('Norte', '8.000'),
      ]);

      expect(find.text('En el mínimo'), findsNothing);
      expect(find.text('Por debajo del mínimo'), findsNothing);
    });

    testWidgets('sin minimo configurado no avisa, ni con existencia cero', (
      tester,
    ) async {
      await abrirFicha(tester, conMinimo('0.000'), [
        existencia('Norte', '0.000'),
      ]);

      expect(find.text('En el mínimo'), findsNothing);
      expect(find.text('Por debajo del mínimo'), findsNothing);
    });

    testWidgets('cada almacen se evalua por separado (las decimales cuentan)', (
      tester,
    ) async {
      await abrirFicha(tester, conMinimo('5.000'), [
        existencia('Almacén A', '4.999'),
        existencia('Almacén B', '5.000'),
        existencia('Almacén C', '5.001'),
      ]);

      expect(find.text('Por debajo del mínimo'), findsOneWidget);
      expect(find.text('En el mínimo'), findsOneWidget);
      // Cada texto va bajo su almacen.
      expect(
        find.descendant(
          of: find.widgetWithText(ListTile, 'Almacén A'),
          matching: find.text('Por debajo del mínimo'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.widgetWithText(ListTile, 'Almacén B'),
          matching: find.text('En el mínimo'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.widgetWithText(ListTile, 'Almacén C'),
          matching: find.byType(Text),
        ),
        findsNWidgets(2),
        reason: 'solo el nombre y la cifra: sin aviso',
      );
    });
  });

  group('PantallaFormulario', () {
    /// Formulario de 12 campos (mas alto que la pantalla) cuyo [vacio]-esimo
    /// campo obligatorio esta vacio; el boton queda abajo.
    Widget formulario(GlobalKey<FormState> llave, int vacio) {
      final controladores = [
        for (var i = 0; i < 12; i++)
          TextEditingController(text: i == vacio ? '' : 'x'),
      ];
      return MaterialApp(
        home: PantallaFormulario(
          titulo: 'Prueba',
          formKey: llave,
          etiquetaBoton: 'Guardar',
          enviando: false,
          // Como los formularios que usan la ayuda: si falla, se lleva a la vista
          // el primer campo con error.
          onEnviar: () {
            if (!llave.currentState!.validate()) {
              PantallaFormulario.llevarAlPrimerError(llave);
            }
          },
          hijos: [
            for (var i = 0; i < 12; i++)
              CampoFormulario(
                etiqueta: 'Campo $i',
                controlador: controladores[i],
                validador: (v) =>
                    (v ?? '').isEmpty ? 'Falta el campo $i' : null,
              ),
          ],
        ),
      );
    }

    testWidgets('al tocar el boton lleva a la vista el campo con error que '
        'quedo arriba, fuera de la pantalla', (tester) async {
      tester.view.physicalSize = const Size(411, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final llave = GlobalKey<FormState>();
      await tester.pumpWidget(formulario(llave, 0));

      // El usuario baja hasta el boton: el primer campo queda arriba, fuera.
      await tester.scrollUntilVisible(
        find.text('Guardar'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.getTopLeft(find.text('Campo 0')).dy, lessThan(0));

      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();

      // El error existe y el campo ya se ve: el boton no parece muerto.
      expect(find.text('Falta el campo 0'), findsOneWidget);
      final y = tester.getTopLeft(find.text('Falta el campo 0')).dy;
      expect(y, greaterThanOrEqualTo(0));
      expect(y, lessThan(640));
    });

    testWidgets('con varios errores va al de mas arriba', (tester) async {
      tester.view.physicalSize = const Size(411, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final llave = GlobalKey<FormState>();
      await tester.pumpWidget(formulario(llave, 3));

      await tester.scrollUntilVisible(
        find.text('Guardar'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();

      final y = tester.getTopLeft(find.text('Falta el campo 3')).dy;
      expect(y, greaterThanOrEqualTo(0));
      expect(y, lessThan(640));
    });

    testWidgets('con el formulario valido no se mueve nada', (tester) async {
      tester.view.physicalSize = const Size(411, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final llave = GlobalKey<FormState>();
      // Ningun campo vacio (el indice 99 no existe).
      await tester.pumpWidget(formulario(llave, 99));

      await tester.scrollUntilVisible(
        find.text('Guardar'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      final antes = tester.getTopLeft(find.text('Guardar')).dy;
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Falta el campo'), findsNothing);
      expect(tester.getTopLeft(find.text('Guardar')).dy, antes);
    });
  });
}
