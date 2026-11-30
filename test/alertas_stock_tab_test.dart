import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novaerpmobile/core/auth/permisos.dart';
import 'package:novaerpmobile/core/config/api_constants.dart';
import 'package:novaerpmobile/core/utils/decimal.dart';
import 'package:novaerpmobile/core/utils/formato.dart';
import 'package:novaerpmobile/models/inventario.dart';
import 'package:novaerpmobile/screens/inventory/inventario_screen.dart';
import 'package:novaerpmobile/screens/inventory/widgets/alertas_stock_tab.dart';
import 'package:provider/provider.dart';

import 'ayuda/api_falsa.dart';

/// HU67: alertas de stock minimo.
///
/// La logica pura (sugerencia de reorden, estado frente al minimo y agrupacion)
/// se prueba directo; la pestana, contra el backend simulado de `ApiFalsa` con
/// las formas REALES de la API (filas tomadas de la base de desarrollo): la
/// alerta trae solo ids y la existencia al disparo, el producto trae el minimo y
/// el stock trae SKU y nombre de almacen.
void main() {
  // ----------------------------------------------------------- datos de prueba

  // Ids tomados de los ejemplos reales del backend; los demas son del mismo
  // estilo.
  const idTornillo = '0a0d739d-f679-483b-b263-a86bd770580e';
  const idBanda = '2ebdac4d-8f9f-4d27-8317-576ea5881ac8';
  const idCinta = '7c1f0e52-3b8d-4a52-9b0e-61d6f4a1c2d3';
  const idTuxtla = 'c1bee069-1480-4956-833b-be786dcd79ec';
  const idOaxaca = '5d2f60a7-9a1c-4d4e-a1a8-3c1c9b9c2b11';

  /// Clave con la que la pestana identifica cada tarjeta (producto|almacen).
  String par(String producto, String almacen) => '$producto|$almacen';

  Map<String, dynamic> alerta(
    int id,
    String producto,
    String almacen, {
    String cantidad = '3.000',
    String fecha = '2026-11-16T16:26:03.823785+00:00',
    bool notificada = false,
  }) => {
    'id': id,
    'producto_id': producto,
    'almacen_id': almacen,
    'cantidad_al_disparo': cantidad,
    'disparada_en': fecha,
    'notificada': notificada,
  };

  Map<String, dynamic> producto(
    String id,
    String sku,
    String nombre, {
    String minimo = '20.000',
    bool activo = true,
  }) => {
    'id': id,
    'sku': sku,
    'nombre': nombre,
    'descripcion': null,
    'costo_referencia': '1.0000',
    'precio_venta': '2.0000',
    'stock_minimo': minimo,
    'activo': activo,
  };

  Map<String, dynamic> almacen(
    String id,
    String nombre, {
    bool activo = true,
  }) => {'id': id, 'nombre': nombre, 'ubicacion': null, 'activo': activo};

  Map<String, dynamic> stock(
    String sku,
    String producto,
    String almacen,
    String cantidad,
  ) => {
    'sku': sku,
    'producto': producto,
    'almacen': almacen,
    'cantidad': cantidad,
    'reservado': '0.000',
    'disponible': cantidad,
  };

  /// Fecha de la alerta tal como se vera en pantalla (hora local).
  String enPantalla(String iso) => Formato.fechaHora(DateTime.parse(iso));

  // ------------------------------------------------------ backend simulado

  late ApiFalsa api;
  late _Mundo mundo;

  setUp(() {
    api = ApiFalsa.instalar();
    mundo = _Mundo();
  });
  tearDown(ApiFalsa.restaurar);

  /// Un mundo con cuatro pares y ocho alertas (tres del mismo par, y otras tres
  /// que comparten instante).
  void mundoBase() {
    mundo
      ..productos.addAll([
        producto(
          idTornillo,
          'PRD-0022',
          'Tornillo hexagonal',
          minimo: '20.000',
        ),
        producto(idBanda, 'PRD-0026', 'Banda en V tipo 2', minimo: '10.000'),
        producto(idCinta, 'PRD-0030', 'Cinta métrica', minimo: '0.000'),
      ])
      ..almacenes.addAll([
        almacen(idTuxtla, 'Almacén Tuxtla'),
        almacen(idOaxaca, 'Almacén Oaxaca'),
      ])
      ..stock.addAll([
        stock('PRD-0022', 'Tornillo hexagonal', 'Almacén Tuxtla', '5.000'),
        stock('PRD-0026', 'Banda en V tipo 2', 'Almacén Tuxtla', '10.000'),
        stock('PRD-0026', 'Banda en V tipo 2', 'Almacén Oaxaca', '35.000'),
        stock('PRD-0030', 'Cinta métrica', 'Almacén Tuxtla', '0.000'),
      ])
      ..alertas.addAll([
        alerta(
          21,
          idTornillo,
          idTuxtla,
          cantidad: '8.000',
          fecha: '2026-11-16T16:00:00+00:00',
        ),
        alerta(
          22,
          idTornillo,
          idTuxtla,
          cantidad: '6.000',
          fecha: '2026-11-16T17:00:00+00:00',
        ),
        alerta(
          23,
          idTornillo,
          idTuxtla,
          cantidad: '5.000',
          fecha: '2026-11-16T18:00:00+00:00',
        ),
        alerta(
          20,
          idBanda,
          idTuxtla,
          cantidad: '10.000',
          fecha: '2026-11-16T15:00:00+00:00',
        ),
        alerta(
          19,
          idBanda,
          idOaxaca,
          cantidad: '9.000',
          fecha: '2026-11-16T14:00:00+00:00',
        ),
        // Las tres comparten instante (como las ids 5-7 reales del backend).
        alerta(
          5,
          idCinta,
          idTuxtla,
          cantidad: '0.000',
          fecha: '2026-11-15T10:00:00+00:00',
        ),
        alerta(
          6,
          idCinta,
          idTuxtla,
          cantidad: '0.000',
          fecha: '2026-11-15T10:00:00+00:00',
        ),
        alerta(
          7,
          idCinta,
          idTuxtla,
          cantidad: '0.000',
          fecha: '2026-11-15T10:00:00+00:00',
        ),
      ]);
  }

  /// Una alerta ya notificada del par banda-Tuxtla (historial).
  Map<String, dynamic> alertaVieja() => alerta(
    30,
    idBanda,
    idTuxtla,
    cantidad: '4.000',
    notificada: true,
    fecha: '2026-11-10T10:00:00+00:00',
  );

  const lector = [Permisos.alertasLeer, Permisos.stockLeer];
  const completo = [
    Permisos.alertasLeer,
    Permisos.alertasNotificar,
    Permisos.stockLeer,
  ];

  /// Espera a que termine lo que este en marcha: la red simulada responde en el
  /// reloj real, asi que se sondea (en vez de dormir un tiempo fijo que una
  /// maquina cargada podria no cumplir) hasta que dos vueltas seguidas no
  /// sacan peticiones nuevas y no queda ningun indicador de carga. Sirve igual
  /// para una carga, para varios envios encadenados (marcar un par son varios
  /// POST y luego la recarga) y para una pagina que no pide nada. Un tope
  /// evita colgarse si algo no acaba.
  Future<void> asentar(WidgetTester tester) async {
    var antes = -1;
    var quietas = 0;
    for (var vuelta = 0; vuelta < 100 && quietas < 2; vuelta++) {
      await esperarRed(tester, milisegundos: 60);
      final girando =
          find.byType(CircularProgressIndicator).evaluate().isNotEmpty ||
          find.byType(RefreshProgressIndicator).evaluate().isNotEmpty;
      quietas = api.peticiones.length == antes && !girando ? quietas + 1 : 0;
      antes = api.peticiones.length;
    }
  }

  Widget envolver(
    Widget hijo, {
    Iterable<String> permisos = completo,
    double? escalaDeTexto,
    bool conBotonFlotante = false,
  }) => ChangeNotifierProvider.value(
    value: sesionConPermisos(permisos),
    child: MaterialApp(
      builder: escalaDeTexto == null
          ? null
          : (contexto, pantalla) => MediaQuery(
              data: MediaQuery.of(
                contexto,
              ).copyWith(textScaler: TextScaler.linear(escalaDeTexto)),
              child: pantalla!,
            ),
      home: Scaffold(
        body: hijo,
        // Como en InventarioScreen: el "+" flota sobre la esquina de la lista.
        floatingActionButton: conBotonFlotante
            ? FloatingActionButton(
                tooltip: 'Registrar',
                onPressed: () {},
                child: const Icon(Icons.add),
              )
            : null,
      ),
    ),
  );

  /// Monta la pestana en una pantalla de telefono (411 de ancho; larga, para
  /// que se construyan todas las tarjetas) y espera la primera carga. Las rutas
  /// del backend simulado ya deben estar instaladas.
  Future<void> montar(
    WidgetTester tester, {
    Iterable<String> permisos = completo,
    double? escalaDeTexto,
    Key? clave,
    Size pantalla = const Size(411, 2400),
    bool conBotonFlotante = false,
  }) async {
    tester.view.physicalSize = pantalla;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      envolver(
        AlertasStockTab(key: clave),
        permisos: permisos,
        escalaDeTexto: escalaDeTexto,
        conBotonFlotante: conBotonFlotante,
      ),
    );
    await asentar(tester);
  }

  /// Instala el mundo tal como esta y monta la pestana.
  Future<void> abrir(
    WidgetTester tester, {
    Iterable<String> permisos = completo,
    double? escalaDeTexto,
    Key? clave,
    Size pantalla = const Size(411, 2400),
    bool conBotonFlotante = false,
  }) async {
    mundo.instalar(api);
    await montar(
      tester,
      permisos: permisos,
      escalaDeTexto: escalaDeTexto,
      clave: clave,
      pantalla: pantalla,
      conBotonFlotante: conBotonFlotante,
    );
  }

  Finder tarjeta(String productoId, String almacenId) =>
      find.byKey(ValueKey(par(productoId, almacenId)));

  Finder botonDe(String productoId, String almacenId) => find.descendant(
    of: tarjeta(productoId, almacenId),
    matching: find.text('Marcar como notificada'),
  );

  Finder enLaTarjeta(String productoId, String almacenId, String texto) =>
      find.descendant(
        of: tarjeta(productoId, almacenId),
        matching: find.text(texto),
      );

  Finder confirmar() => find.descendant(
    of: find.byType(AlertDialog),
    matching: find.widgetWithText(TextButton, 'Marcar como notificada'),
  );

  Finder cancelar() => find.descendant(
    of: find.byType(AlertDialog),
    matching: find.widgetWithText(TextButton, 'Cancelar'),
  );

  /// Pulsa "Marcar como notificada" en una tarjeta y espera a que salga el
  /// cuadro de confirmacion.
  Future<void> pedirMarcar(
    WidgetTester tester,
    String productoId,
    String almacenId,
  ) async {
    await tester.tap(botonDe(productoId, almacenId));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// Confirma el cuadro y deja correr los envios y la recarga.
  Future<void> confirmarYEsperar(WidgetTester tester) async {
    await tester.tap(confirmar());
    await tester.pump();
    await asentar(tester);
  }

  /// Los botones de las tarjetas ("Marcar como notificada").
  Iterable<OutlinedButton> botones(WidgetTester tester) =>
      tester.widgetList<OutlinedButton>(
        find.byWidgetPredicate((w) => w is OutlinedButton),
      );

  List<String> postsEnviados() => [
    for (final p in api.peticiones)
      if (p.metodo == 'POST') p.ruta,
  ];

  const nota =
      'Las alertas se generan al instante con cada movimiento que deja el '
      'stock en o bajo el mínimo.';
  const criterio = 'No fue posible procesar las alertas de stock.';

  // ==========================================================================
  // Logica pura
  // ==========================================================================

  group('sugerenciaReorden', () {
    Decimal d(String s) => Decimal.parse(s);

    test('con la existencia bajo el minimo repone hasta el doble', () {
      expect(
        sugerenciaReorden(minimo: d('10.000'), existencia: d('3.000')),
        d('17'),
      );
    });

    test('en el minimo exacto sugiere reponer el minimo completo', () {
      expect(sugerenciaReorden(minimo: d('10'), existencia: d('10')), d('10'));
    });

    test('entre el minimo y el doble solo faltan unidades para el doble', () {
      expect(sugerenciaReorden(minimo: d('10'), existencia: d('15')), d('5'));
    });

    test('con la existencia repuesta no sugiere nada y nunca es negativa', () {
      final exacto = sugerenciaReorden(minimo: d('10'), existencia: d('20'));
      final deSobra = sugerenciaReorden(minimo: d('10'), existencia: d('25'));

      expect(exacto, d('0'));
      expect(exacto!.esCero, isTrue);
      expect(deSobra, d('0'));
      expect(deSobra!.esNegativo, isFalse);
    });

    test('sin minimo configurado (0 o negativo) no hay sugerencia', () {
      expect(sugerenciaReorden(minimo: d('0.000'), existencia: d('5')), isNull);
      expect(sugerenciaReorden(minimo: d('0'), existencia: d('0')), isNull);
      expect(sugerenciaReorden(minimo: d('-3'), existencia: d('1')), isNull);
    });

    test('es exacta con decimales: sin errores de coma flotante', () {
      // Con double, 2 * 0.1 - 0.05 = 0.15000000000000002.
      final a = sugerenciaReorden(minimo: d('0.1'), existencia: d('0.05'));
      final b = sugerenciaReorden(minimo: d('2.500'), existencia: d('1.250'));

      expect(a, d('0.15'));
      expect(a.toString(), '0.15');
      expect(b, d('3.75'));
      expect(b!.toStringAsFixed(3), '3.750');
    });

    test('una existencia negativa suma al faltante', () {
      expect(sugerenciaReorden(minimo: d('10'), existencia: d('-5')), d('25'));
    });
  });

  group('estadoDeAlertaStock', () {
    Decimal d(String s) => Decimal.parse(s);

    test('compara la existencia con el minimo', () {
      expect(
        estadoDeAlertaStock(minimo: d('10'), existencia: d('3')),
        EstadoAlertaStock.bajoElMinimo,
      );
      expect(
        estadoDeAlertaStock(minimo: d('10'), existencia: d('10')),
        EstadoAlertaStock.enElMinimo,
      );
      expect(
        estadoDeAlertaStock(minimo: d('10'), existencia: d('10.5')),
        EstadoAlertaStock.repuesto,
      );
    });

    test('compara valores, no textos: 10.000 es igual a 10', () {
      expect(
        estadoDeAlertaStock(minimo: d('10.000'), existencia: d('10')),
        EstadoAlertaStock.enElMinimo,
      );
    });

    test(
      'con minimo 0, tener 0 es estar en el minimo y tener algo es repuesto',
      () {
        expect(
          estadoDeAlertaStock(minimo: d('0'), existencia: d('0.000')),
          EstadoAlertaStock.enElMinimo,
        );
        expect(
          estadoDeAlertaStock(minimo: d('0'), existencia: d('0.001')),
          EstadoAlertaStock.repuesto,
        );
      },
    );

    test('las etiquetas son las del criterio', () {
      expect(EstadoAlertaStock.bajoElMinimo.etiqueta, 'Por debajo del mínimo');
      expect(EstadoAlertaStock.enElMinimo.etiqueta, 'En el mínimo');
      expect(EstadoAlertaStock.repuesto.etiqueta, 'Stock repuesto');
    });
  });

  group('agruparAlertasStock', () {
    List<AlertaStock> modelos(List<Map<String, dynamic>> filas) => [
      for (final f in filas) AlertaStock.fromJson(f),
    ];

    test('las alertas del mismo par forman un solo grupo', () {
      final grupos = agruparAlertasStock(
        modelos([
          alerta(1, idTornillo, idTuxtla),
          alerta(2, idTornillo, idTuxtla),
          alerta(3, idTornillo, idTuxtla),
        ]),
      );

      expect(grupos, hasLength(1));
      expect(grupos.single.alertas, hasLength(3));
      expect(grupos.single.productoId, idTornillo);
      expect(grupos.single.almacenId, idTuxtla);
    });

    test('el mismo producto en otro almacen es otro grupo', () {
      final grupos = agruparAlertasStock(
        modelos([
          alerta(1, idBanda, idTuxtla),
          alerta(2, idBanda, idOaxaca),
          alerta(3, idTornillo, idOaxaca),
        ]),
      );

      expect(grupos, hasLength(3));
    });

    test(
      'dentro del grupo va primero la mas reciente; a igual instante, la de id mayor',
      () {
        final grupos = agruparAlertasStock(
          modelos([
            alerta(5, idCinta, idTuxtla, fecha: '2026-11-15T10:00:00+00:00'),
            alerta(7, idCinta, idTuxtla, fecha: '2026-11-15T10:00:00+00:00'),
            alerta(6, idCinta, idTuxtla, fecha: '2026-11-15T10:00:00+00:00'),
            alerta(9, idCinta, idTuxtla, fecha: '2026-11-14T10:00:00+00:00'),
          ]),
        );

        expect([for (final a in grupos.single.alertas) a.id], [7, 6, 5, 9]);
        expect(grupos.single.masReciente.id, 7);
      },
    );

    test('los grupos se ordenan por su alerta mas reciente', () {
      final grupos = agruparAlertasStock(
        modelos([
          alerta(1, idBanda, idTuxtla, fecha: '2026-11-14T10:00:00+00:00'),
          alerta(2, idTornillo, idTuxtla, fecha: '2026-11-16T10:00:00+00:00'),
          alerta(3, idBanda, idOaxaca, fecha: '2026-11-15T10:00:00+00:00'),
          // Una alerta vieja del primer par no lo mueve de lugar.
          alerta(4, idBanda, idTuxtla, fecha: '2026-11-01T10:00:00+00:00'),
        ]),
      );

      expect(
        [for (final g in grupos) g.productoId],
        [idTornillo, idBanda, idBanda],
      );
      expect(
        [for (final g in grupos) g.almacenId],
        [idTuxtla, idOaxaca, idTuxtla],
      );
    });

    test(
      'una alerta repetida (paginas que se solapan) cuenta una sola vez',
      () {
        final grupos = agruparAlertasStock(
          modelos([
            alerta(1, idBanda, idTuxtla),
            alerta(1, idBanda, idTuxtla),
            alerta(2, idBanda, idTuxtla),
          ]),
        );

        expect(grupos.single.alertas, hasLength(2));
      },
    );

    test('pendientes: solo las que aun esperan acuse', () {
      final grupo = agruparAlertasStock(
        modelos([
          alerta(1, idBanda, idTuxtla, notificada: true),
          alerta(2, idBanda, idTuxtla),
          alerta(3, idBanda, idTuxtla),
        ]),
      ).single;

      expect(grupo.hayPendientes, isTrue);
      expect([for (final a in grupo.pendientes) a.id], [3, 2]);

      final resuelto = agruparAlertasStock(
        modelos([alerta(1, idBanda, idTuxtla, notificada: true)]),
      ).single;
      expect(resuelto.hayPendientes, isFalse);
      expect(resuelto.pendientes, isEmpty);
    });

    test('sin fecha va al final y sin alertas no hay grupos', () {
      final grupos = agruparAlertasStock(
        modelos([
          {...alerta(1, idBanda, idTuxtla), 'disparada_en': null},
          alerta(2, idTornillo, idTuxtla),
        ]),
      );

      expect([for (final g in grupos) g.masReciente.id], [2, 1]);
      expect(agruparAlertasStock(const []), isEmpty);
    });
  });

  // ==========================================================================
  // La pestana
  // ==========================================================================

  group('lista de alertas', () {
    testWidgets(
      'cada tarjeta dice producto, SKU, almacen, fecha, existencia y minimo',
      (tester) async {
        mundoBase();
        await abrir(tester);

        // Nombres y no ids.
        expect(find.text('Tornillo hexagonal'), findsOneWidget);
        expect(find.text('PRD-0022 · Almacén Tuxtla'), findsOneWidget);
        expect(
          enLaTarjeta(
            idTornillo,
            idTuxtla,
            'Existencia actual: 5 · Mínimo: 20',
          ),
          findsOneWidget,
        );
        // La fecha es la de la alerta MAS RECIENTE del par, en hora local, con
        // la existencia que quedaba al dispararse.
        expect(
          enLaTarjeta(
            idTornillo,
            idTuxtla,
            'Alerta del ${enPantalla('2026-11-16T18:00:00+00:00')} '
            '(quedaban 5)',
          ),
          findsOneWidget,
        );
        expect(find.textContaining(idTornillo), findsNothing);
        expect(find.textContaining('0a0d739d'), findsNothing);
      },
    );

    testWidgets(
      'agrupa: tres alertas del mismo par son una tarjeta con "3 alertas en este par"',
      (tester) async {
        mundoBase();
        await abrir(tester);

        expect(tarjeta(idTornillo, idTuxtla), findsOneWidget);
        expect(find.text('Tornillo hexagonal'), findsOneWidget);
        expect(
          enLaTarjeta(idTornillo, idTuxtla, '3 alertas en este par'),
          findsOneWidget,
        );
        // Las tres del par de la cinta tambien se juntan; los pares con una
        // sola alerta no dicen nada de repeticion.
        expect(
          enLaTarjeta(idCinta, idTuxtla, '3 alertas en este par'),
          findsOneWidget,
        );
        expect(find.textContaining('alertas en este par'), findsNWidgets(2));
        // 4 pares = 4 tarjetas, aunque hay 8 alertas.
        expect(find.text('Marcar como notificada'), findsNWidgets(4));
      },
    );

    testWidgets('ordena de la alerta mas reciente a la mas antigua', (
      tester,
    ) async {
      mundoBase();
      await abrir(tester);

      // Ultima alerta de cada par: tornillo 18:00, banda-Tuxtla 15:00,
      // banda-Oaxaca 14:00 y cinta (15 de noviembre).
      double y(String productoId, String almacenId) =>
          tester.getTopLeft(tarjeta(productoId, almacenId)).dy;
      expect(
        y(idTornillo, idTuxtla),
        lessThan(y(idBanda, idTuxtla)),
        reason: 'la alerta de las 18:00 va antes que la de las 15:00',
      );
      expect(y(idBanda, idTuxtla), lessThan(y(idBanda, idOaxaca)));
      expect(y(idBanda, idOaxaca), lessThan(y(idCinta, idTuxtla)));
    });

    testWidgets('la nota informativa sale una sola vez, no por tarjeta', (
      tester,
    ) async {
      mundoBase();
      await abrir(tester);

      expect(find.text(nota), findsOneWidget);
    });

    testWidgets('pide las alertas pendientes por defecto, de 100 en 100', (
      tester,
    ) async {
      mundoBase();
      await abrir(tester);

      final consulta = api.de('GET', ApiConstants.alertasStockMinimo).single;
      expect(consulta.query['notificada'], 'false');
      expect(consulta.query['page_size'], '100');
      // Y de una vez todo lo que hace falta para pintar: catalogos y stock.
      expect(api.de('GET', ApiConstants.productos), hasLength(1));
      expect(api.de('GET', ApiConstants.almacenes), hasLength(1));
      expect(api.de('GET', ApiConstants.stockDisponible), hasLength(1));
    });

    testWidgets('recorre todas las paginas de alertas', (tester) async {
      mundoBase();
      mundo.alertas.clear();
      // 250 alertas de 250 pares distintos = 3 paginas de 100.
      for (var i = 1; i <= 250; i++) {
        mundo.alertas.add(
          alerta(
            i,
            idTornillo,
            '${i.toString().padLeft(8, '0')}-0000',
            fecha: '2026-11-16T10:00:00+00:00',
          ),
        );
      }
      await abrir(tester);
      await asentar(tester);

      final paginas = [
        for (final p in api.de('GET', ApiConstants.alertasStockMinimo))
          p.query['page'],
      ];
      expect(paginas, ['1', '2', '3']);
      // Con la misma fecha, primero la de id mayor; sin almacen conocido se ve
      // el id abreviado.
      expect(find.text('PRD-0022 · Almacén 00000250'), findsOneWidget);
    });

    testWidgets('avisa cuando hay mas alertas de las que se descargan', (
      tester,
    ) async {
      mundoBase();
      mundo.alertas.clear();
      for (var i = 1; i <= 2050; i++) {
        mundo.alertas.add(
          alerta(i, idTornillo, idTuxtla, fecha: '2026-11-16T10:00:00+00:00'),
        );
      }
      await abrir(tester);
      await asentar(tester);

      expect(
        find.text(
          'Hay más alertas de las que se pueden mostrar: se listan las 2,000 '
          'más recientes.',
        ),
        findsOneWidget,
      );
    });
  });

  group('estado y sugerencia de reorden', () {
    testWidgets(
      'por debajo del minimo: avisa y sugiere reponer hasta el doble',
      (tester) async {
        mundoBase();
        await abrir(tester);

        // Existencia 5, minimo 20: faltan 2 x 20 - 5 = 35.
        expect(
          enLaTarjeta(idTornillo, idTuxtla, 'Por debajo del mínimo'),
          findsOneWidget,
        );
        expect(
          enLaTarjeta(
            idTornillo,
            idTuxtla,
            'Reponer 35 unidades (hasta el doble del mínimo)',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'en el minimo exacto no dice "por debajo" y sugiere reponer el minimo',
      (tester) async {
        mundoBase();
        await abrir(tester);

        expect(
          enLaTarjeta(idBanda, idTuxtla, 'Existencia actual: 10 · Mínimo: 10'),
          findsOneWidget,
        );
        expect(enLaTarjeta(idBanda, idTuxtla, 'En el mínimo'), findsOneWidget);
        expect(
          enLaTarjeta(idBanda, idTuxtla, 'Por debajo del mínimo'),
          findsNothing,
        );
        expect(
          enLaTarjeta(
            idBanda,
            idTuxtla,
            'Reponer 10 unidades (hasta el doble del mínimo)',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('stock repuesto: lo dice y ya no sugiere reponer', (
      tester,
    ) async {
      mundoBase();
      await abrir(tester);

      expect(
        enLaTarjeta(idBanda, idOaxaca, 'Existencia actual: 35 · Mínimo: 10'),
        findsOneWidget,
      );
      expect(enLaTarjeta(idBanda, idOaxaca, 'Stock repuesto'), findsOneWidget);
      // La alerta sigue pendiente (el servidor no la cierra solo): se explica
      // y se puede marcar.
      expect(
        enLaTarjeta(
          idBanda,
          idOaxaca,
          'No hace falta reponer. La alerta sigue pendiente hasta que se '
          'marque como notificada.',
        ),
        findsOneWidget,
      );
      expect(botonDe(idBanda, idOaxaca), findsOneWidget);
      // Y no propone ninguna cantidad a reponer.
      expect(
        find.descendant(
          of: tarjeta(idBanda, idOaxaca),
          matching: find.textContaining('Reponer'),
        ),
        findsNothing,
      );
    });

    testWidgets('stock repuesto con la alerta ya notificada: solo lo dice', (
      tester,
    ) async {
      mundoBase();
      mundo.alertas.add(
        alerta(
          31,
          idBanda,
          idOaxaca,
          cantidad: '4.000',
          notificada: true,
          fecha: '2026-11-10T10:00:00+00:00',
        ),
      );
      await abrir(tester);

      await tester.tap(find.text('Notificadas'));
      await tester.pump();
      await asentar(tester);

      expect(enLaTarjeta(idBanda, idOaxaca, 'Stock repuesto'), findsOneWidget);
      expect(
        enLaTarjeta(idBanda, idOaxaca, 'No hace falta reponer.'),
        findsOneWidget,
      );
      expect(find.textContaining('sigue pendiente'), findsNothing);
    });

    testWidgets('sin minimo configurado no hay sugerencia', (tester) async {
      mundoBase();
      await abrir(tester);

      expect(
        enLaTarjeta(idCinta, idTuxtla, 'Existencia actual: 0 · Mínimo: 0'),
        findsOneWidget,
      );
      expect(
        enLaTarjeta(
          idCinta,
          idTuxtla,
          'Sin mínimo configurado: no hay sugerencia.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('con decimales la sugerencia es exacta', (tester) async {
      mundo
        ..productos.add(
          producto(idTornillo, 'PRD-0022', 'Tornillo', minimo: '2.500'),
        )
        ..almacenes.add(almacen(idTuxtla, 'Almacén Tuxtla'))
        ..stock.add(stock('PRD-0022', 'Tornillo', 'Almacén Tuxtla', '1.250'))
        ..alertas.add(alerta(1, idTornillo, idTuxtla));
      await abrir(tester);

      expect(
        find.text('Existencia actual: 1.25 · Mínimo: 2.5'),
        findsOneWidget,
      );
      expect(
        find.text('Reponer 3.75 unidades (hasta el doble del mínimo)'),
        findsOneWidget,
      );
    });

    testWidgets('una sola unidad se escribe en singular', (tester) async {
      mundo
        ..productos.add(
          producto(idTornillo, 'PRD-0022', 'Tornillo', minimo: '1.000'),
        )
        ..almacenes.add(almacen(idTuxtla, 'Almacén Tuxtla'))
        ..stock.add(stock('PRD-0022', 'Tornillo', 'Almacén Tuxtla', '1.000'))
        ..alertas.add(alerta(1, idTornillo, idTuxtla));
      await abrir(tester);

      expect(
        find.text('Reponer 1 unidad (hasta el doble del mínimo)'),
        findsOneWidget,
      );
    });

    testWidgets('un par sin fila de stock tiene existencia cero', (
      tester,
    ) async {
      mundoBase();
      mundo.stock.clear();
      await abrir(tester);

      expect(
        enLaTarjeta(idTornillo, idTuxtla, 'Existencia actual: 0 · Mínimo: 20'),
        findsOneWidget,
      );
      expect(
        enLaTarjeta(
          idTornillo,
          idTuxtla,
          'Reponer 40 unidades (hasta el doble del mínimo)',
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      'producto descontinuado o almacen inactivo: se dice y no se sugiere reponer',
      (tester) async {
        mundo
          ..productos.addAll([
            producto(idTornillo, 'PRD-0022', 'Tornillo', activo: false),
            producto(idBanda, 'PRD-0026', 'Banda'),
          ])
          ..almacenes.addAll([
            almacen(idTuxtla, 'Almacén Tuxtla'),
            almacen(idOaxaca, 'Almacén Oaxaca', activo: false),
          ])
          ..stock.addAll([
            stock('PRD-0022', 'Tornillo', 'Almacén Tuxtla', '5.000'),
            stock('PRD-0026', 'Banda', 'Almacén Oaxaca', '5.000'),
          ])
          ..alertas.addAll([
            alerta(1, idTornillo, idTuxtla),
            alerta(2, idBanda, idOaxaca),
          ]);
        await abrir(tester);

        expect(
          find.text('PRD-0022 · Almacén Tuxtla · Descontinuado'),
          findsOneWidget,
        );
        expect(
          find.text('No se sugiere reponer: el producto está descontinuado.'),
          findsOneWidget,
        );
        expect(
          find.text('PRD-0026 · Almacén Oaxaca · Almacén inactivo'),
          findsOneWidget,
        );
        expect(
          find.text('No se sugiere reponer: el almacén está inactivo.'),
          findsOneWidget,
        );
        expect(find.textContaining('Reponer'), findsNothing);
      },
    );

    testWidgets(
      'el minimo es el actual del producto, no el de cuando se disparo',
      (tester) async {
        // El producto se edito despues: ahora su minimo es 4 y la existencia (5)
        // ya lo supera aunque la alerta nacio con 3.
        mundo
          ..productos.add(
            producto(idTornillo, 'PRD-0022', 'Tornillo', minimo: '4.000'),
          )
          ..almacenes.add(almacen(idTuxtla, 'Almacén Tuxtla'))
          ..stock.add(stock('PRD-0022', 'Tornillo', 'Almacén Tuxtla', '5.000'))
          ..alertas.add(alerta(1, idTornillo, idTuxtla, cantidad: '3.000'));
        await abrir(tester);

        expect(find.text('Stock repuesto'), findsOneWidget);
        expect(find.textContaining('quedaban 3'), findsOneWidget);
      },
    );

    testWidgets(
      'con las alertas reales de la carga inicial (existencia igual al minimo)',
      (tester) async {
        // Filas con la forma real de GET /alertas-stock-minimo/ (base de
        // desarrollo): las ids 17 a 19 nacieron de entradas que dejaron la
        // existencia EXACTAMENTE en el minimo (20.000) y comparten instante.
        mundo
          ..productos.addAll([
            producto(idTornillo, 'PRD-0001', 'Producto uno', minimo: '20.000'),
            producto(idBanda, 'PRD-0002', 'Producto dos', minimo: '20.000'),
          ])
          ..almacenes.add(almacen(idTuxtla, 'Almacén Tuxtla'))
          ..stock.addAll([
            stock('PRD-0001', 'Producto uno', 'Almacén Tuxtla', '20.000'),
            stock('PRD-0002', 'Producto dos', 'Almacén Tuxtla', '20.000'),
          ])
          ..alertas.addAll([
            {
              'id': 17,
              'producto_id': idTornillo,
              'almacen_id': idTuxtla,
              'cantidad_al_disparo': '20.000',
              'disparada_en': '2026-11-16T16:26:03.823785+00:00',
              'notificada': false,
            },
            {
              'id': 18,
              'producto_id': idBanda,
              'almacen_id': idTuxtla,
              'cantidad_al_disparo': '20.000',
              'disparada_en': '2026-11-16T16:26:03.823785+00:00',
              'notificada': false,
            },
          ]);
        await abrir(tester);

        // Igual al minimo no es "por debajo": se dice como es y se sugiere
        // reponer el minimo completo (2 x 20 - 20).
        expect(
          find.text('Existencia actual: 20 · Mínimo: 20'),
          findsNWidgets(2),
        );
        expect(find.text('En el mínimo'), findsNWidgets(2));
        expect(find.text('Por debajo del mínimo'), findsNothing);
        expect(
          find.text('Reponer 20 unidades (hasta el doble del mínimo)'),
          findsNWidgets(2),
        );
        // Mismo instante: la de id mayor va primero.
        expect(
          tester.getTopLeft(tarjeta(idBanda, idTuxtla)).dy,
          lessThan(tester.getTopLeft(tarjeta(idTornillo, idTuxtla)).dy),
        );
      },
    );
  });

  group('filtros', () {
    testWidgets('Pendientes es el filtro inicial', (tester) async {
      mundoBase();
      await abrir(tester);

      ChoiceChip chip(String texto) =>
          tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, texto));
      expect(chip('Pendientes').selected, isTrue);
      expect(chip('Notificadas').selected, isFalse);
      expect(chip('Todas').selected, isFalse);
    });

    testWidgets('cada filtro manda su parametro: false, true y ninguno', (
      tester,
    ) async {
      mundoBase();
      mundo.alertas.add(alertaVieja());
      await abrir(tester);

      await tester.tap(find.text('Notificadas'));
      await tester.pump();
      await asentar(tester);
      await tester.tap(find.text('Todas'));
      await tester.pump();
      await asentar(tester);
      await tester.tap(find.text('Pendientes'));
      await tester.pump();
      await asentar(tester);

      final consultas = api.de('GET', ApiConstants.alertasStockMinimo);
      expect(
        [for (final c in consultas) c.query['notificada']],
        ['false', 'true', null, 'false'],
      );
      // Sin filtro el parametro no viaja (un valor vacio equivale a false).
      expect(consultas[2].query.containsKey('notificada'), isFalse);
    });

    testWidgets('Notificadas muestra las ya marcadas, con su historial', (
      tester,
    ) async {
      mundoBase();
      mundo.alertas.add(alertaVieja());
      await abrir(tester);
      expect(find.text('Notificada'), findsNothing);

      await tester.tap(find.text('Notificadas'));
      await tester.pump();
      await asentar(tester);

      expect(tarjeta(idBanda, idTuxtla), findsOneWidget);
      expect(tarjeta(idTornillo, idTuxtla), findsNothing);
      // Conserva su historial: fecha y existencia al disparo, marcada como
      // notificada y sin boton para volver a marcarla.
      expect(enLaTarjeta(idBanda, idTuxtla, 'Notificada'), findsOneWidget);
      expect(
        enLaTarjeta(
          idBanda,
          idTuxtla,
          'Alerta del ${enPantalla('2026-11-10T10:00:00+00:00')} '
          '(quedaban 4)',
        ),
        findsOneWidget,
      );
      expect(find.text('Marcar como notificada'), findsNothing);
    });

    testWidgets('Todas junta pendientes y notificadas en un mismo par', (
      tester,
    ) async {
      mundoBase();
      mundo.alertas.add(alertaVieja());
      await abrir(tester);

      await tester.tap(find.text('Todas'));
      await tester.pump();
      await asentar(tester);

      // El par de la banda en Tuxtla: una pendiente (20) y una notificada (30).
      expect(
        enLaTarjeta(idBanda, idTuxtla, '2 alertas en este par (1 pendiente)'),
        findsOneWidget,
      );
      expect(enLaTarjeta(idBanda, idTuxtla, 'Pendiente'), findsOneWidget);
      expect(botonDe(idBanda, idTuxtla), findsOneWidget);
    });

    testWidgets('en Todas, con varias pendientes el conteo va en plural', (
      tester,
    ) async {
      mundoBase();
      mundo.alertas.add(
        alerta(
          31,
          idTornillo,
          idTuxtla,
          cantidad: '9.000',
          notificada: true,
          fecha: '2026-11-10T10:00:00+00:00',
        ),
      );
      await abrir(tester);

      await tester.tap(find.text('Todas'));
      await tester.pump();
      await asentar(tester);

      // Tres pendientes (21, 22, 23) y una ya notificada (31).
      expect(
        enLaTarjeta(
          idTornillo,
          idTuxtla,
          '4 alertas en este par (3 pendientes)',
        ),
        findsOneWidget,
      );
      // Y el boton solo cubre las pendientes.
      await pedirMarcar(tester, idTornillo, idTuxtla);
      expect(
        find.text(
          'Se marcarán 3 alertas como notificadas. No se envía ningún aviso y '
          'no se puede deshacer.',
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      'cambiar de filtro no vuelve a pedir catalogos ni existencias',
      (tester) async {
        mundoBase();
        await abrir(tester);

        await tester.tap(find.text('Notificadas'));
        await tester.pump();
        await asentar(tester);
        await tester.tap(find.text('Todas'));
        await tester.pump();
        await asentar(tester);

        expect(api.de('GET', ApiConstants.alertasStockMinimo), hasLength(3));
        expect(api.de('GET', ApiConstants.productos), hasLength(1));
        expect(api.de('GET', ApiConstants.almacenes), hasLength(1));
        expect(api.de('GET', ApiConstants.stockDisponible), hasLength(1));
      },
    );

    testWidgets('tocar el filtro que ya esta elegido no consulta de nuevo', (
      tester,
    ) async {
      mundoBase();
      await abrir(tester);

      await tester.tap(find.text('Pendientes'));
      await tester.pump();
      await asentar(tester);

      expect(api.de('GET', ApiConstants.alertasStockMinimo), hasLength(1));
    });

    testWidgets(
      'si se cambia de filtro con prisa gana el ultimo, no la respuesta que tarda mas',
      (tester) async {
        mundoBase();
        mundo.instalarCatalogos(api);
        // "Notificadas" tarda mas: 3 paginas encadenadas frente a 1 de "Todas".
        final lentas = <Map<String, dynamic>>[
          for (var i = 0; i < 250; i++)
            alerta(100 + i, idBanda, 'viejo-$i', notificada: true),
        ];
        api.en('GET', ApiConstants.alertasStockMinimo, (p) {
          final filtro = p.query['notificada'];
          if (filtro == 'true') return _paginar(lentas, p);
          if (filtro == null) {
            return _paginar([alerta(1, idTornillo, idTuxtla)], p);
          }
          return _paginar([alerta(2, idBanda, idOaxaca)], p);
        });
        await montar(tester);

        await tester.tap(find.text('Notificadas'));
        await tester.pump();
        await tester.tap(find.text('Todas'));
        await tester.pump();
        await asentar(tester);

        expect(find.text('Tornillo hexagonal'), findsOneWidget);
        expect(find.textContaining('viejo-'), findsNothing);
        expect(
          tester
              .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Todas'))
              .selected,
          isTrue,
        );
      },
    );
  });

  group('recargar()', () {
    testWidgets('vuelve a pedir todo, con el filtro vigente, y pinta lo nuevo', (
      tester,
    ) async {
      mundoBase();
      final clave = GlobalKey<AlertasStockTabState>();
      await abrir(tester, clave: clave);
      await tester.tap(find.text('Todas'));
      await tester.pump();
      await asentar(tester);
      expect(find.text('Cinta métrica'), findsOneWidget);
      expect(find.text('Cable'), findsNothing);

      // Nace una alerta nueva (un movimiento la dispara en el servidor).
      mundo.productos.add(
        producto('p-cable', 'PRD-9', 'Cable', minimo: '5.000'),
      );
      mundo.alertas.add(
        alerta(40, 'p-cable', idTuxtla, fecha: '2026-11-17T10:00:00+00:00'),
      );
      clave.currentState!.recargar();
      await tester.pump();
      await asentar(tester);

      expect(find.text('Cable'), findsOneWidget);
      final consultas = api.de('GET', ApiConstants.alertasStockMinimo);
      expect(consultas, hasLength(3), reason: 'inicial, Todas y recargar');
      expect(consultas.last.query.containsKey('notificada'), isFalse);
      // La recarga SI vuelve a leer catalogos y existencias: pudieron cambiar.
      expect(api.de('GET', ApiConstants.productos), hasLength(2));
      expect(api.de('GET', ApiConstants.stockDisponible), hasLength(2));
    });

    testWidgets(
      'mientras recarga muestra el indicador de carga y despues la lista',
      (tester) async {
        mundoBase();
        final clave = GlobalKey<AlertasStockTabState>();
        await abrir(tester, clave: clave);

        clave.currentState!.recargar();
        await tester.pump();
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(find.text('Tornillo hexagonal'), findsNothing);
        // Los filtros no desaparecen mientras carga.
        expect(find.text('Pendientes'), findsOneWidget);

        await asentar(tester);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.text('Tornillo hexagonal'), findsOneWidget);
      },
    );

    testWidgets('desliza para actualizar sin vaciar la lista', (tester) async {
      mundoBase();
      // El gesto pide arrastrar una cuarta parte del alto de la pantalla: con
      // una pantalla de telefono basta un arrastre normal.
      await abrir(tester, pantalla: const Size(411, 800));

      await tester.fling(find.byType(ListView), const Offset(0, 500), 1000);
      await tester.pump();
      // La lista sigue a la vista mientras llegan los datos nuevos.
      expect(find.text('Tornillo hexagonal'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await asentar(tester);
      await tester.pumpAndSettle();

      expect(api.de('GET', ApiConstants.alertasStockMinimo), hasLength(2));
      expect(find.text('Tornillo hexagonal'), findsOneWidget);
    });
  });

  // Deslizar para actualizar no lo hacen el raton ni un lector de pantalla: el
  // boton "Actualizar alertas" hace lo mismo que `recargar()`.
  group('boton Actualizar alertas', () {
    testWidgets(
      'vuelve a pedir alertas, catalogos y existencias con el filtro vigente',
      (tester) async {
        mundoBase();
        await abrir(tester);
        await tester.tap(find.text('Todas'));
        await tester.pump();
        await asentar(tester);
        expect(find.text('Cable'), findsNothing);

        // Nace una alerta nueva (un movimiento la dispara en el servidor).
        mundo.productos.add(
          producto('p-cable', 'PRD-9', 'Cable', minimo: '5.000'),
        );
        mundo.alertas.add(
          alerta(40, 'p-cable', idTuxtla, fecha: '2026-11-17T10:00:00+00:00'),
        );
        await tester.tap(find.byTooltip('Actualizar alertas'));
        await tester.pump();
        await asentar(tester);

        expect(find.text('Cable'), findsOneWidget);
        final consultas = api.de('GET', ApiConstants.alertasStockMinimo);
        expect(consultas, hasLength(3), reason: 'inicial, Todas y actualizar');
        // Con el mismo filtro (Todas = sin el parametro).
        expect(consultas.last.query.containsKey('notificada'), isFalse);
        expect(api.de('GET', ApiConstants.productos), hasLength(2));
        expect(api.de('GET', ApiConstants.almacenes), hasLength(2));
        expect(api.de('GET', ApiConstants.stockDisponible), hasLength(2));
      },
    );

    testWidgets('esta inhabilitado mientras carga y mide lo de un pulgar', (
      tester,
    ) async {
      mundoBase();
      mundo.instalar(api);
      tester.view.physicalSize = const Size(411, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(envolver(const AlertasStockTab()));
      await tester.pump();

      IconButton boton() => tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.refresh),
      );
      expect(boton().onPressed, isNull, reason: 'la primera carga sigue');

      await asentar(tester);
      expect(boton().onPressed, isNotNull);
      expect(
        tester.getSize(find.byTooltip('Actualizar alertas')).shortestSide,
        greaterThanOrEqualTo(40),
      );
    });

    testWidgets('tras un error de carga tambien sirve para reintentar', (
      tester,
    ) async {
      mundoBase();
      mundo.instalar(api);
      var intentos = 0;
      api.en('GET', ApiConstants.alertasStockMinimo, (p) {
        intentos++;
        if (intentos == 1) return const Respuesta(500, {'detail': 'boom'});
        return _paginar(mundo.alertas, p);
      });
      await montar(tester);
      expect(find.text(criterio), findsOneWidget);

      await tester.tap(find.byTooltip('Actualizar alertas'));
      await tester.pump();
      await asentar(tester);

      expect(find.text(criterio), findsNothing);
      expect(find.text('Tornillo hexagonal'), findsOneWidget);
    });
  });

  group('marcar como notificada', () {
    testWidgets(
      'confirma, manda un POST por cada alerta pendiente (id entero) y recarga',
      (tester) async {
        mundoBase();
        await abrir(tester);
        expect(postsEnviados(), isEmpty);

        await pedirMarcar(tester, idTornillo, idTuxtla);

        // Antes de enviar nada se explica el alcance.
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(
          find.text(
            'Se marcarán 3 alertas como notificadas. No se envía ningún aviso '
            'y no se puede deshacer.',
          ),
          findsOneWidget,
        );
        expect(postsEnviados(), isEmpty);

        await confirmarYEsperar(tester);

        // De la mas reciente a la mas antigua, a la ruta con el id entero.
        expect(postsEnviados(), [
          '/api/inventario/alertas-stock-minimo/23/notificar/',
          '/api/inventario/alertas-stock-minimo/22/notificar/',
          '/api/inventario/alertas-stock-minimo/21/notificar/',
        ]);
        expect(
          api.de('POST', ApiConstants.alertaNotificar(23)).single.cuerpo,
          isEmpty,
        );

        // Aviso de exito y la lista ya sin ese par (las alertas siguen
        // existiendo, solo cambiaron de bandera).
        expect(find.text('Alertas marcadas como notificadas.'), findsOneWidget);
        expect(find.byType(AlertDialog), findsNothing);
        expect(tarjeta(idTornillo, idTuxtla), findsNothing);
        expect(tarjeta(idBanda, idTuxtla), findsOneWidget);
        expect(api.de('GET', ApiConstants.alertasStockMinimo), hasLength(2));
        expect(
          mundo.alertas.where((a) => a['notificada'] == true),
          hasLength(3),
        );
        expect(mundo.alertas, hasLength(8), reason: 'el historial se conserva');
      },
    );

    testWidgets('una sola alerta: el texto va en singular', (tester) async {
      mundoBase();
      await abrir(tester);

      await pedirMarcar(tester, idBanda, idOaxaca);
      expect(
        find.text(
          'Se marcará 1 alerta como notificada. No se envía ningún aviso y no '
          'se puede deshacer.',
        ),
        findsOneWidget,
      );
      await confirmarYEsperar(tester);

      expect(postsEnviados(), [ApiConstants.alertaNotificar(19)]);
      expect(find.text('Alerta marcada como notificada.'), findsOneWidget);
    });

    testWidgets(
      'el historial se conserva: las marcadas aparecen en Notificadas',
      (tester) async {
        mundoBase();
        await abrir(tester);
        await pedirMarcar(tester, idTornillo, idTuxtla);
        await confirmarYEsperar(tester);

        await tester.tap(find.text('Notificadas'));
        await tester.pump();
        await asentar(tester);

        expect(
          enLaTarjeta(idTornillo, idTuxtla, '3 alertas en este par'),
          findsOneWidget,
        );
        expect(enLaTarjeta(idTornillo, idTuxtla, 'Notificada'), findsOneWidget);
        expect(botonDe(idTornillo, idTuxtla), findsNothing);
      },
    );

    testWidgets('cancelar no manda nada ni recarga', (tester) async {
      mundoBase();
      await abrir(tester);

      await pedirMarcar(tester, idTornillo, idTuxtla);
      await tester.tap(cancelar());
      await tester.pump();
      await asentar(tester);

      expect(postsEnviados(), isEmpty);
      expect(api.de('GET', ApiConstants.alertasStockMinimo), hasLength(1));
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      // Y el boton queda disponible de nuevo.
      await pedirMarcar(tester, idTornillo, idTuxtla);
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets(
      'si una alerta falla se detiene, explica y recarga lo que si se marco',
      (tester) async {
        mundoBase();
        mundo.fallos[22] = const Respuesta(500, {'detail': 'boom'});
        await abrir(tester);

        await pedirMarcar(tester, idTornillo, idTuxtla);
        await confirmarYEsperar(tester);

        // 23 se marco, 22 fallo y 21 ni se intento.
        expect(postsEnviados(), [
          ApiConstants.alertaNotificar(23),
          ApiConstants.alertaNotificar(22),
        ]);
        // Primero el criterio, luego la causa y cuantas alcanzaron a marcarse.
        expect(find.text(criterio), findsOneWidget);
        expect(find.text('Intente de nuevo en unos minutos.'), findsOneWidget);
        expect(find.text('Se marcaron 1 de 3.'), findsOneWidget);
        double y(String texto) => tester.getTopLeft(find.text(texto)).dy;
        expect(y(criterio), lessThan(y('Intente de nuevo en unos minutos.')));
        expect(
          y('Intente de nuevo en unos minutos.'),
          lessThan(y('Se marcaron 1 de 3.')),
        );
        expect(find.text('Alertas marcadas como notificadas.'), findsNothing);
        // La lista se recargo: el par sigue pendiente, ya solo con las 2 que no
        // se marcaron.
        expect(api.de('GET', ApiConstants.alertasStockMinimo), hasLength(2));
        expect(
          enLaTarjeta(idTornillo, idTuxtla, '2 alertas en este par'),
          findsOneWidget,
        );
        expect(botonDe(idTornillo, idTuxtla), findsOneWidget);
        expect(
          mundo.alertas.singleWhere((a) => a['id'] == 23)['notificada'],
          isTrue,
        );
        expect(
          mundo.alertas.singleWhere((a) => a['id'] == 21)['notificada'],
          isFalse,
        );
      },
    );

    testWidgets('un rechazo del servidor se explica con su causa', (
      tester,
    ) async {
      mundoBase();
      mundo.fallos[19] = const Respuesta(422, {
        'detail': 'La alerta ya no existe.',
      });
      await abrir(tester);

      await pedirMarcar(tester, idBanda, idOaxaca);
      await confirmarYEsperar(tester);

      expect(find.text(criterio), findsOneWidget);
      expect(find.text('La alerta ya no existe.'), findsOneWidget);
      // No alcanzo a marcar ninguna: no se dice "0 de 1".
      expect(find.textContaining('Se marcaron'), findsNothing);
      // El boton queda libre para volver a intentarlo.
      expect(botonDe(idBanda, idOaxaca), findsOneWidget);
      for (final boton in botones(tester)) {
        expect(boton.onPressed, isNotNull);
      }
    });

    testWidgets('el exito de un reintento reemplaza al aviso de error', (
      tester,
    ) async {
      mundoBase();
      mundo.fallos[19] = const Respuesta(500, {'detail': 'boom'});
      await abrir(tester);

      await pedirMarcar(tester, idBanda, idOaxaca);
      await confirmarYEsperar(tester);
      expect(find.text(criterio), findsOneWidget);

      // El servidor ya responde bien: el segundo intento muestra su aviso de
      // inmediato, sin esperar a que se acabe el de error (7 s).
      mundo.fallos.clear();
      await pedirMarcar(tester, idBanda, idOaxaca);
      await confirmarYEsperar(tester);
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Alerta marcada como notificada.'), findsOneWidget);
      expect(find.text(criterio), findsNothing);
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('sin permiso para notificar no hay boton', (tester) async {
      mundoBase();
      await abrir(tester, permisos: lector);

      expect(find.text('Tornillo hexagonal'), findsOneWidget);
      expect(find.text('Marcar como notificada'), findsNothing);
      // Pero sigue viendo el estado de cada par.
      expect(find.text('Pendiente'), findsWidgets);
    });

    testWidgets('un doble toque no duplica la confirmacion ni los envios', (
      tester,
    ) async {
      mundoBase();
      await abrir(tester);

      await tester.tap(botonDe(idBanda, idOaxaca));
      // El segundo toque ya cae sobre la cortina del primer cuadro (o sobre el
      // boton, si llegara antes): en ningun caso abre otro.
      await tester.tap(botonDe(idBanda, idOaxaca), warnIfMissed: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(confirmar());
      await tester.pump();
      // Mientras envia, ningun boton acepta otro toque y se ve el progreso.
      for (final boton in botones(tester)) {
        expect(boton.onPressed, isNull);
      }
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await asentar(tester);

      expect(postsEnviados(), [ApiConstants.alertaNotificar(19)]);
    });

    testWidgets(
      'dos pulsaciones antes de que el boton se redibuje no abren dos cuadros',
      (tester) async {
        mundoBase();
        await abrir(tester);

        // El segundo toque llega antes de que la pantalla se redibuje con el
        // boton ya deshabilitado (el primer cuadro todavia ni se pinta): solo
        // el candado interno impide el doble envio.
        final boton = tester.widget<OutlinedButton>(
          find.descendant(
            of: tarjeta(idBanda, idOaxaca),
            matching: find.byType(OutlinedButton),
          ),
        );
        boton.onPressed!();
        boton.onPressed!();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.tap(confirmar());
        await tester.pump();
        await asentar(tester);

        expect(postsEnviados(), [ApiConstants.alertaNotificar(19)]);
      },
    );

    testWidgets(
      'mientras se marca un par, los botones de los demas tambien esperan',
      (tester) async {
        mundoBase();
        await abrir(tester);

        await pedirMarcar(tester, idBanda, idOaxaca);
        // Con el cuadro abierto el envio aun no empezo, pero ya hay uno en curso.
        for (final boton in botones(tester)) {
          expect(boton.onPressed, isNull);
        }
        await tester.tap(cancelar());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        // Al cancelar se habilitan otra vez.
        for (final boton in botones(tester)) {
          expect(boton.onPressed, isNotNull);
        }
      },
    );

    testWidgets('si se sale de la pantalla a mitad del envio no revienta', (
      tester,
    ) async {
      mundoBase();
      await abrir(tester);

      await pedirMarcar(tester, idTornillo, idTuxtla);
      await tester.tap(confirmar());
      await tester.pump();
      // La pestana desaparece (por ejemplo, se cerro la sesion) mientras
      // responden los envios.
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: SizedBox())),
      );
      await asentar(tester);

      expect(tester.takeException(), isNull);
    });

    testWidgets('en Todas, un par mixto marca solo las pendientes', (
      tester,
    ) async {
      mundoBase();
      mundo.alertas.add(alertaVieja());
      await abrir(tester);
      await tester.tap(find.text('Todas'));
      await tester.pump();
      await asentar(tester);

      await pedirMarcar(tester, idBanda, idTuxtla);
      expect(
        find.text(
          'Se marcará 1 alerta como notificada. No se envía ningún aviso y no '
          'se puede deshacer.',
        ),
        findsOneWidget,
      );
      await confirmarYEsperar(tester);

      expect(postsEnviados(), [ApiConstants.alertaNotificar(20)]);
      // Ya sin pendientes: queda como notificada y sin boton.
      expect(enLaTarjeta(idBanda, idTuxtla, 'Notificada'), findsOneWidget);
      expect(botonDe(idBanda, idTuxtla), findsNothing);
    });
  });

  group('lo que no se pudo leer', () {
    testWidgets(
      'catalogos sin permiso (403): ids abreviados y un aviso, sin romper',
      (tester) async {
        mundoBase();
        mundo.instalar(api);
        const sinPermiso = {
          'detail': 'No tiene permiso para esta acción.',
          'permiso_requerido': 'inventario:productos:leer',
        };
        api.responde('GET', ApiConstants.productos, sinPermiso, estado: 403);
        api.responde('GET', ApiConstants.almacenes, sinPermiso, estado: 403);
        await montar(tester);

        // Las alertas se ven igual, con el id abreviado a 8 caracteres.
        expect(find.text('Producto 0a0d739d'), findsOneWidget);
        expect(find.text('Producto 2ebdac4d'), findsNWidgets(2));
        expect(find.text('Almacén c1bee069'), findsWidgets);
        expect(find.text('Almacén 5d2f60a7'), findsOneWidget);
        expect(find.textContaining(idTornillo), findsNothing);
        expect(
          find.textContaining(
            'No se pudieron cargar los nombres de productos ni de almacenes',
          ),
          findsOneWidget,
        );
        // Sin el producto no hay minimo: se muestra la existencia del disparo y
        // no se inventa una sugerencia.
        expect(find.text('Existencia al disparo: 5'), findsOneWidget);
        expect(find.textContaining('Reponer'), findsNothing);
        // Con un 403 repetir la consulta no arregla nada: no se ofrece.
        expect(find.text('Reintentar'), findsNothing);
        // Y todavia se puede marcar (el permiso de notificar es otro).
        expect(find.text('Marcar como notificada'), findsWidgets);
      },
    );

    testWidgets(
      'un error del servidor en los catalogos avisa y ofrece reintentar',
      (tester) async {
        mundoBase();
        mundo.instalar(api);
        var intentos = 0;
        api.en('GET', ApiConstants.productos, (p) {
          intentos++;
          if (intentos == 1) return const Respuesta(500, {'detail': 'boom'});
          return _paginar(mundo.productos, p);
        });
        await montar(tester);

        expect(
          find.textContaining(
            'No se pudieron cargar los nombres de los productos',
          ),
          findsOneWidget,
        );
        expect(find.text('Producto 0a0d739d'), findsOneWidget);
        // Los almacenes si cargaron: se ven sus nombres.
        expect(find.text('Almacén Oaxaca'), findsOneWidget);

        await tester.tap(find.text('Reintentar'));
        await tester.pump();
        await asentar(tester);

        expect(find.text('Tornillo hexagonal'), findsOneWidget);
        expect(find.textContaining('No se pudieron cargar'), findsNothing);
        expect(find.text('Reintentar'), findsNothing);
      },
    );

    testWidgets(
      'sin permiso de stock no lo pide: usa la existencia al disparo y lo explica',
      (tester) async {
        mundoBase();
        await abrir(
          tester,
          permisos: [Permisos.alertasLeer, Permisos.alertasNotificar],
        );

        expect(api.de('GET', ApiConstants.stockDisponible), isEmpty);
        // Cifra del disparo (5 de la mas reciente), minimo y sugerencia a
        // partir de ella, con el aviso de por que.
        expect(
          enLaTarjeta(
            idTornillo,
            idTuxtla,
            'Existencia al disparo: 5 · Mínimo: 20',
          ),
          findsOneWidget,
        );
        expect(
          enLaTarjeta(
            idTornillo,
            idTuxtla,
            'Reponer 35 unidades '
            '(hasta el doble del mínimo, según la existencia al disparo)',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('Existencia actual'), findsNothing);
        expect(find.text('Stock repuesto'), findsNothing);
        expect(
          find.textContaining('Sin permiso para consultar existencias'),
          findsOneWidget,
        );
        // No hay nada que reintentar: es un permiso.
        expect(find.text('Reintentar'), findsNothing);
      },
    );

    testWidgets(
      'si falla la lectura del stock avisa, usa la del disparo y deja reintentar',
      (tester) async {
        mundoBase();
        mundo.instalar(api);
        var intentos = 0;
        api.en('GET', ApiConstants.stockDisponible, (p) {
          intentos++;
          if (intentos == 1) return const Respuesta(500, {'detail': 'boom'});
          return _paginar(mundo.stock, p);
        });
        await montar(tester);

        expect(
          find.textContaining('No se pudo consultar la existencia actual'),
          findsOneWidget,
        );
        expect(
          find.text('Existencia al disparo: 5 · Mínimo: 20'),
          findsOneWidget,
        );
        expect(find.text('Por debajo del mínimo'), findsNothing);

        await tester.tap(find.text('Reintentar'));
        await tester.pump();
        await asentar(tester);

        expect(find.text('Existencia actual: 5 · Mínimo: 20'), findsOneWidget);
        expect(find.text('Por debajo del mínimo'), findsOneWidget);
        expect(find.textContaining('No se pudo consultar'), findsNothing);
      },
    );

    testWidgets('al cambiar de filtro reintenta lo que habia fallado', (
      tester,
    ) async {
      mundoBase();
      mundo.instalar(api);
      var intentos = 0;
      api.en('GET', ApiConstants.stockDisponible, (p) {
        intentos++;
        if (intentos == 1) return const Respuesta(500, {'detail': 'boom'});
        return _paginar(mundo.stock, p);
      });
      await montar(tester);
      expect(
        find.textContaining('No se pudo consultar la existencia actual'),
        findsOneWidget,
      );

      await tester.tap(find.text('Todas'));
      await tester.pump();
      await asentar(tester);

      expect(find.textContaining('No se pudo consultar'), findsNothing);
      expect(find.text('Existencia actual: 5 · Mínimo: 20'), findsOneWidget);
    });
  });

  group('estados de la pantalla', () {
    testWidgets(
      'si fallan las alertas: el texto del criterio, la causa y Reintentar',
      (tester) async {
        mundoBase();
        mundo.instalar(api);
        var intentos = 0;
        api.en('GET', ApiConstants.alertasStockMinimo, (p) {
          intentos++;
          if (intentos == 1) return const Respuesta(500, {'detail': 'boom'});
          return _paginar(mundo.alertas, p);
        });
        await montar(tester);

        expect(find.text(criterio), findsOneWidget);
        expect(find.text('Intente de nuevo en unos minutos.'), findsOneWidget);
        expect(find.text('Reintentar'), findsOneWidget);
        // El mensaje del criterio va SIEMPRE primero y la causa debajo.
        expect(
          tester.getTopLeft(find.text(criterio)).dy,
          lessThan(
            tester
                .getTopLeft(find.text('Intente de nuevo en unos minutos.'))
                .dy,
          ),
        );
        // Los filtros siguen a la vista aunque la consulta falle.
        expect(find.text('Pendientes'), findsOneWidget);
        expect(find.text('Notificadas'), findsOneWidget);
        expect(find.text('Tornillo hexagonal'), findsNothing);

        await tester.tap(find.text('Reintentar'));
        await tester.pump();
        await asentar(tester);

        expect(find.text(criterio), findsNothing);
        expect(find.text('Tornillo hexagonal'), findsOneWidget);
      },
    );

    testWidgets('sin red: criterio primero y la causa de conexion debajo', (
      tester,
    ) async {
      mundoBase();
      await abrir(tester);
      // Se cae la red: la peticion ni llega al servidor.
      api.en(
        'GET',
        ApiConstants.alertasStockMinimo,
        (_) => throw DioException(
          requestOptions: RequestOptions(path: ApiConstants.alertasStockMinimo),
          type: DioExceptionType.connectionError,
        ),
      );
      await tester.tap(find.text('Notificadas'));
      await tester.pump();
      await asentar(tester);

      expect(find.text(criterio), findsOneWidget);
      expect(
        find.text(
          'No se pudo conectar con el servidor. Revise su conexión e intente '
          'de nuevo.',
        ),
        findsOneWidget,
      );
      // Sin la URL tecnica del cliente.
      expect(find.textContaining('Destino'), findsNothing);
      expect(find.text('Reintentar'), findsOneWidget);
    });

    testWidgets(
      'sin permiso para ver alertas (403): lo dice y no ofrece reintentar',
      (tester) async {
        mundoBase();
        mundo.instalar(api);
        api.responde('GET', ApiConstants.alertasStockMinimo, {
          'detail': 'No tiene permiso para esta acción.',
          'permiso_requerido': 'inventario:alertas:leer',
        }, estado: 403);
        await montar(tester);

        expect(find.text('Sin permiso para ver esto'), findsOneWidget);
        expect(find.text(criterio), findsOneWidget);
        expect(
          find.text('No cuenta con permisos para esta operación.'),
          findsOneWidget,
        );
        expect(find.text('Reintentar'), findsNothing);
      },
    );

    testWidgets('mientras carga: indicador y los filtros a la vista', (
      tester,
    ) async {
      mundoBase();
      mundo.instalar(api);
      tester.view.physicalSize = const Size(411, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(envolver(const AlertasStockTab()));
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Pendientes'), findsOneWidget);
      expect(find.text('Sin alertas pendientes'), findsNothing);

      await asentar(tester);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('si se sale de la pantalla mientras carga no revienta', (
      tester,
    ) async {
      mundoBase();
      mundo.instalar(api);
      tester.view.physicalSize = const Size(411, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(envolver(const AlertasStockTab()));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // La pestana desaparece (por ejemplo, se cerro la sesion) con las cuatro
      // consultas en vuelo: al llegar sus respuestas no hay nada que pintar.
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: SizedBox())),
      );
      await asentar(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(AlertasStockTab), findsNothing);
    });

    testWidgets('sin alertas pendientes: mensaje propio y la nota', (
      tester,
    ) async {
      await abrir(tester);

      expect(find.text('Sin alertas pendientes'), findsOneWidget);
      expect(find.text(nota), findsOneWidget);
      expect(find.text('Reintentar'), findsNothing);
    });

    testWidgets(
      'sin alertas notificadas ni en Todas: "Sin alertas de stock mínimo"',
      (tester) async {
        await abrir(tester);

        await tester.tap(find.text('Notificadas'));
        await tester.pump();
        await asentar(tester);
        expect(find.text('Sin alertas de stock mínimo'), findsOneWidget);
        expect(find.text('Sin alertas pendientes'), findsNothing);

        await tester.tap(find.text('Todas'));
        await tester.pump();
        await asentar(tester);
        expect(find.text('Sin alertas de stock mínimo'), findsOneWidget);
      },
    );

    testWidgets(
      'con la lista vacia tambien se puede deslizar para actualizar',
      (tester) async {
        await abrir(tester, pantalla: const Size(411, 800));
        mundo.productos.add(producto(idTornillo, 'PRD-0022', 'Tornillo'));
        mundo.almacenes.add(almacen(idTuxtla, 'Almacén Tuxtla'));
        mundo.alertas.add(alerta(1, idTornillo, idTuxtla));

        await tester.fling(find.byType(ListView), const Offset(0, 500), 1000);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await asentar(tester);
        await tester.pumpAndSettle();

        expect(find.text('Tornillo'), findsOneWidget);
        expect(find.text('Sin alertas pendientes'), findsNothing);
      },
    );
  });

  group('conserva su estado y se ve bien', () {
    testWidgets(
      'al cambiar de pestana conserva el filtro y no vuelve a pedir nada',
      (tester) async {
        mundoBase();
        mundo.alertas.add(alertaVieja());
        mundo.instalar(api);
        tester.view.physicalSize = const Size(411, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: sesionConPermisos(completo),
            child: MaterialApp(
              home: DefaultTabController(
                length: 2,
                child: Scaffold(
                  appBar: AppBar(
                    bottom: const TabBar(
                      tabs: [
                        Tab(text: 'A'),
                        Tab(text: 'B'),
                      ],
                    ),
                  ),
                  body: const TabBarView(
                    children: [
                      AlertasStockTab(),
                      Center(child: Text('otra pestana')),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await asentar(tester);
        await tester.tap(find.text('Notificadas'));
        await tester.pump();
        await asentar(tester);
        final antes = api.peticiones.length;

        await tester.tap(find.text('B'));
        await tester.pumpAndSettle();
        expect(find.text('otra pestana'), findsOneWidget);
        await tester.tap(find.text('A'));
        await tester.pumpAndSettle();

        expect(
          tester
              .widget<ChoiceChip>(
                find.widgetWithText(ChoiceChip, 'Notificadas'),
              )
              .selected,
          isTrue,
          reason: 'el filtro elegido sigue aplicado al volver',
        );
        expect(tarjeta(idBanda, idTuxtla), findsOneWidget);
        expect(
          api.peticiones.length,
          antes,
          reason: 'no repite ninguna consulta',
        );
      },
    );

    testWidgets('el boton se puede tocar con el pulgar (>= 40 dp)', (
      tester,
    ) async {
      mundoBase();
      await abrir(tester);

      final alto = tester.getSize(
        find.byWidgetPredicate((w) => w is OutlinedButton).first,
      );
      expect(alto.height, greaterThanOrEqualTo(40));
      // Los filtros miden 32 dp pero su area de toque se amplia a 48.
      for (final etiqueta in ['Pendientes', 'Notificadas', 'Todas']) {
        final chip = tester.widget<ChoiceChip>(
          find.widgetWithText(ChoiceChip, etiqueta),
        );
        expect(
          chip.materialTapTargetSize ?? MaterialTapTargetSize.padded,
          MaterialTapTargetSize.padded,
          reason: etiqueta,
        );
      }
    });

    testWidgets(
      'el texto de cada tarjeta se lee de corrido y el boton queda aparte',
      (tester) async {
        mundoBase();
        final semantica = tester.ensureSemantics();
        await abrir(tester);

        final nodo = tester.getSemantics(find.text('Tornillo hexagonal'));
        expect(nodo.label, contains('Tornillo hexagonal'));
        expect(nodo.label, contains('PRD-0022 · Almacén Tuxtla'));
        expect(nodo.label, contains('Pendiente'));
        expect(nodo.label, contains('Existencia actual: 5 · Mínimo: 20'));
        expect(nodo.label, contains('Por debajo del mínimo'));
        expect(nodo.label, contains('Reponer 35 unidades'));
        expect(nodo.label, contains('3 alertas en este par'));
        // El boton es otro nodo, con su nombre y accionable.
        final boton = tester
            .getSemantics(botonDe(idTornillo, idTuxtla))
            .getSemanticsData();
        expect(boton.label, 'Marcar como notificada');
        expect(boton.hasAction(SemanticsAction.tap), isTrue);
        semantica.dispose();
      },
    );

    testWidgets('con la letra al doble de tamano no se desborda nada', (
      tester,
    ) async {
      mundoBase();
      await abrir(tester, escalaDeTexto: 2.0, pantalla: const Size(411, 800));

      expect(find.text('Tornillo hexagonal'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // Y recorrer la lista hasta el final tampoco rompe.
      await tester.drag(find.byType(ListView), const Offset(0, -4000));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('el ultimo par no queda tapado por el boton flotante', (
      tester,
    ) async {
      mundoBase();
      await abrir(
        tester,
        pantalla: const Size(411, 800),
        conBotonFlotante: true,
      );

      // Hasta el final de la lista. La lista construye sus tarjetas conforme
      // se acerca, asi que el largo real se conoce poco a poco: un solo
      // arrastre puede quedarse corto y se repite hasta llegar.
      for (var i = 0; i < 3; i++) {
        await tester.drag(find.byType(ListView), const Offset(0, -3000));
        await tester.pumpAndSettle();
      }

      final boton = tester.getRect(botonDe(idCinta, idTuxtla));
      final flotante = tester.getRect(find.byType(FloatingActionButton));
      expect(
        boton.overlaps(flotante),
        isFalse,
        reason: 'el boton de la ultima tarjeta ($boton) choca con el "+"',
      );
      expect(boton.bottom, lessThanOrEqualTo(flotante.top));
    });

    testWidgets(
      'el cuadro de confirmacion cabe con la letra al doble en una pantalla baja',
      (tester) async {
        mundoBase();
        await abrir(tester, escalaDeTexto: 2.0, pantalla: const Size(360, 480));

        // La tarjeta es mas alta que la pantalla: se baja hasta su boton.
        await tester.scrollUntilVisible(
          botonDe(idTornillo, idTuxtla),
          100,
          scrollable: find.descendant(
            of: find.byType(AlertasStockTab),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.pumpAndSettle();
        await pedirMarcar(tester, idTornillo, idTuxtla);

        expect(find.byType(AlertDialog), findsOneWidget);
        expect(tester.takeException(), isNull);
        // Los dos botones siguen a mano aunque el texto no quepa de una vez.
        expect(cancelar(), findsOneWidget);
        expect(confirmar(), findsOneWidget);
        await tester.tap(cancelar());
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
      },
    );
  });

  group('dentro de InventarioScreen', () {
    // Mismo contrato que usa la app: la pantalla base arma la pestana solo con
    // `alertas:leer`, la identifica con una `GlobalKey<AlertasStockTabState>` y
    // llama a `recargar()` tras registrar un movimiento, un ajuste o una
    // transferencia (pueden nacer alertas).
    testWidgets('se monta como unica vista y recargar() vuelve a pedir todo', (
      tester,
    ) async {
      mundoBase();
      mundo.instalar(api);
      tester.view.physicalSize = const Size(411, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: sesionConPermisos(const [
            Permisos.alertasLeer,
            Permisos.alertasNotificar,
          ]),
          child: const MaterialApp(home: InventarioScreen()),
        ),
      );
      await asentar(tester);

      expect(find.byType(AlertasStockTab), findsOneWidget);
      expect(find.byType(TabBar), findsNothing);
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.text('Tornillo hexagonal'), findsOneWidget);
      expect(api.de('GET', ApiConstants.alertasStockMinimo), hasLength(1));

      // Un movimiento acaba de dejar una alerta nueva.
      mundo.productos.add(
        producto('p-cable', 'PRD-9', 'Cable', minimo: '5.000'),
      );
      mundo.alertas.add(
        alerta(40, 'p-cable', idTuxtla, fecha: '2026-11-17T10:00:00+00:00'),
      );
      tester
          .state<AlertasStockTabState>(find.byType(AlertasStockTab))
          .recargar();
      await tester.pump();
      await asentar(tester);

      expect(api.de('GET', ApiConstants.alertasStockMinimo), hasLength(2));
      expect(find.text('Cable'), findsOneWidget);
    });
  });
}

// ===========================================================================
// Backend simulado
// ===========================================================================

/// Sobre paginado como lo arma el backend: `page` y `page_size` de la peticion
/// (100 por pagina como maximo) y `num_pages` real.
Respuesta _paginar(List<Map<String, dynamic>> filas, Peticion p) {
  final tamano = (int.tryParse(p.query['page_size'] ?? '') ?? 20).clamp(1, 100);
  final pagina = int.tryParse(p.query['page'] ?? '') ?? 1;
  final numPaginas = filas.isEmpty ? 1 : (filas.length / tamano).ceil();
  return Respuesta(
    200,
    ApiFalsa.pagina(
      filas.skip((pagina - 1) * tamano).take(tamano).toList(),
      paginaActual: pagina,
      numPaginas: numPaginas,
      total: filas.length,
    ),
  );
}

/// Los datos que el servidor tendria: alertas, catalogos y stock. Los POST de
/// "notificar" cambian la bandera de la alerta, como el backend real.
class _Mundo {
  final alertas = <Map<String, dynamic>>[];
  final productos = <Map<String, dynamic>>[];
  final almacenes = <Map<String, dynamic>>[];
  final stock = <Map<String, dynamic>>[];

  /// Respuesta de error a un POST de notificar, por id de alerta.
  final fallos = <int, Respuesta>{};

  /// Orden del servidor: `-disparada_en`, sin desempate.
  List<Map<String, dynamic>> _recientesPrimero(
    Iterable<Map<String, dynamic>> filas,
  ) => [...filas]
    ..sort((a, b) => '${b['disparada_en']}'.compareTo('${a['disparada_en']}'));

  void instalarCatalogos(ApiFalsa api) {
    api.en('GET', ApiConstants.productos, (p) => _paginar(productos, p));
    api.en('GET', ApiConstants.almacenes, (p) => _paginar(almacenes, p));
    api.en('GET', ApiConstants.stockDisponible, (p) => _paginar(stock, p));
  }

  void instalar(ApiFalsa api) {
    instalarCatalogos(api);
    api.en('GET', ApiConstants.alertasStockMinimo, (p) {
      final filtro = p.query['notificada'];
      final filas = alertas.where(
        (a) => filtro == null || a['notificada'] == (filtro == 'true'),
      );
      return _paginar(_recientesPrimero(filas), p);
    });
    for (final a in alertas) {
      final id = a['id'] as int;
      api.en('POST', ApiConstants.alertaNotificar(id), (_) {
        final fallo = fallos[id];
        if (fallo != null) return fallo;
        a['notificada'] = true;
        return Respuesta(200, a);
      });
    }
  }
}
