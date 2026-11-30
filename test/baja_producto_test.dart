import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novaerpmobile/core/auth/permisos.dart';
import 'package:novaerpmobile/core/config/api_constants.dart';
import 'package:novaerpmobile/core/config/app_colors.dart';
import 'package:novaerpmobile/core/network/api_client.dart';
import 'package:novaerpmobile/core/widgets/accion_tile.dart';
import 'package:novaerpmobile/models/inventario.dart';
import 'package:novaerpmobile/providers/inventario_cambios.dart';
import 'package:novaerpmobile/screens/inventory/detalle_producto.dart';
import 'package:novaerpmobile/screens/inventory/widgets/accion_baja_producto.dart';
import 'package:provider/provider.dart';

import 'ayuda/api_falsa.dart';

/// HU60 - Baja de un producto (issue #15): la fila de la ficha, el dialogo de
/// confirmacion con el aviso de existencias, la baja logica (DELETE) y sus
/// errores, y que no se pueda disparar dos veces.
///
/// Todo contra el backend simulado (`ayuda/api_falsa.dart`): no hay red.
void main() {
  late ApiFalsa api;

  /// Estado que la "ficha" de la prueba le pasa a la fila (cambia con onBaja,
  /// como en la ficha real).
  var activo = true;
  var bajas = 0;

  setUp(() {
    api = ApiFalsa.instalar();
    activo = true;
    bajas = 0;
  });
  tearDown(ApiFalsa.restaurar);

  const criterio = 'No fue posible descontinuar el producto.';

  /// Fila real del listado (EJ-001 de la BD de desarrollo).
  const producto = Producto(
    id: 'f4cf36a5-450f-431a-af6e-68764fcf6e45',
    sku: 'EJ-001',
    nombre: 'Bomba centrífuga 1/2 HP',
    descripcion: 'Producto de ejemplo 1',
    costoReferencia: '137.5000',
    precioVenta: '199.3800',
    stockMinimo: '10.000',
    activo: true,
  );

  final ruta = '${ApiConstants.productos}${producto.id}/';

  const textoDialogo =
      '«Bomba centrífuga 1/2 HP» dejará de estar disponible para nuevos '
      'movimientos, ajustes y transferencias. Su historial y su kardex se '
      'conservan. Esta acción no se puede deshacer desde la app.';

  const todosLosPermisos = [
    Permisos.productosLeer,
    Permisos.productosEliminar,
    Permisos.stockLeer,
  ];

  /// Fila de la vista de stock (producto + almacen).
  Map<String, dynamic> existencia(
    String almacen,
    String cantidad, {
    String reservado = '0.000',
  }) => {
    'sku': 'EJ-001',
    'producto': 'Bomba centrífuga 1/2 HP',
    'almacen': almacen,
    'cantidad': cantidad,
    'reservado': reservado,
    'disponible': cantidad,
  };

  void respondeStock(List<Map<String, dynamic>> filas) =>
      api.responde('GET', ApiConstants.stockDisponible, ApiFalsa.pagina(filas));

  void respondeBaja() =>
      api.responde('DELETE', ruta, {'id': producto.id, 'activo': false});

  void respondeErrorBaja(int estado, Map<String, dynamic> cuerpo) =>
      api.responde('DELETE', ruta, cuerpo, estado: estado);

  /// Pantalla con un boton "ficha" que abre una ficha (otra ruta) con la fila,
  /// como la ficha real: asi se nota si algo cierra la ruta de mas.
  Future<void> montar(
    WidgetTester tester, {
    Iterable<String> permisos = todosLosPermisos,
    double ancho = 411,
    double alto = 800,
    double escala = 1.0,
  }) async {
    tester.view.physicalSize = Size(ancho, alto);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: sesionConPermisos(permisos),
        child: MaterialApp(
          builder: (contexto, hijo) => MediaQuery(
            data: MediaQuery.of(
              contexto,
            ).copyWith(textScaler: TextScaler.linear(escala)),
            child: hijo!,
          ),
          home: Builder(
            builder: (contexto) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(contexto).push(
                    MaterialPageRoute<void>(
                      builder: (_) => Scaffold(
                        appBar: AppBar(title: const Text('Ficha de prueba')),
                        body: StatefulBuilder(
                          builder: (_, actualizar) => ListView(
                            children: [
                              AccionBajaProducto(
                                producto: producto,
                                activo: activo,
                                onBaja: () => actualizar(() {
                                  bajas++;
                                  activo = false;
                                }),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  child: const Text('ficha'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ficha'));
    await tester.pumpAndSettle();
  }

  final fila = find.byType(AccionTile);
  final dialogo = find.byType(AlertDialog);
  final botonDescontinuar = find.descendant(
    of: dialogo,
    matching: find.text('Descontinuar'),
  );
  final botonCancelar = find.descendant(
    of: dialogo,
    matching: find.text('Cancelar'),
  );

  /// Toca la fila y espera el dialogo (pasa antes por la consulta de stock).
  Future<void> abrirDialogo(WidgetTester tester) async {
    await tester.tap(fila);
    await esperarRed(tester);
    await tester.pumpAndSettle();
  }

  Future<void> aceptar(WidgetTester tester) async {
    await tester.tap(botonDescontinuar);
    await esperarRed(tester);
    await tester.pumpAndSettle();
  }

  Future<void> descontinuar(WidgetTester tester) async {
    await abrirDialogo(tester);
    await aceptar(tester);
  }

  SnackBar avisoVisible(WidgetTester tester) =>
      tester.widget<SnackBar>(find.byType(SnackBar));

  group('la fila de la ficha', () {
    testWidgets('sin el permiso de eliminar no se pinta nada', (tester) async {
      await montar(tester, permisos: [Permisos.productosLeer]);

      expect(fila, findsNothing);
      expect(find.text('Descontinuar producto'), findsNothing);
    });

    testWidgets('sin el permiso tampoco se pinta si ya esta descontinuado', (
      tester,
    ) async {
      activo = false;
      await montar(tester, permisos: [Permisos.productosLeer]);

      expect(fila, findsNothing);
    });

    testWidgets('con el permiso y activo: "Descontinuar producto", peligrosa', (
      tester,
    ) async {
      await montar(tester);

      expect(find.text('Descontinuar producto'), findsOneWidget);
      expect(
        find.text('Deja de ofrecerse; su historial y su kardex se conservan'),
        findsOneWidget,
      );
      final tile = tester.widget<AccionTile>(fila);
      expect(tile.deshabilitado, isFalse);
      expect(tile.peligrosa, isTrue);
    });

    testWidgets('ya descontinuado: fila deshabilitada que lo explica', (
      tester,
    ) async {
      activo = false;
      await montar(tester);

      expect(find.text('Producto descontinuado'), findsOneWidget);
      expect(
        find.text(
          'Ya no se ofrece. La baja no se puede revertir desde la app.',
        ),
        findsOneWidget,
      );
      expect(find.text('Descontinuar producto'), findsNothing);
      expect(tester.widget<AccionTile>(fila).deshabilitado, isTrue);
    });

    testWidgets('la fila deshabilitada no abre dialogo ni manda nada', (
      tester,
    ) async {
      activo = false;
      await montar(tester);

      await tester.tap(fila);
      await tester.pumpAndSettle();

      expect(dialogo, findsNothing);
      expect(api.peticiones, isEmpty);
    });

    testWidgets('la fila deshabilitada se anuncia como deshabilitada', (
      tester,
    ) async {
      final semantica = tester.ensureSemantics();
      activo = false;
      await montar(tester);

      final s = tester.getSemantics(fila);
      // `isFalse`: aplica el estado habilitado y esta apagado (no es "n/a").
      expect(s.flagsCollection.isEnabled, ui.Tristate.isFalse);
      semantica.dispose();
    });
  });

  group('dialogo de confirmacion', () {
    testWidgets('sin existencias: titulo, texto del criterio y dos botones', (
      tester,
    ) async {
      respondeStock([]);
      await montar(tester);

      await abrirDialogo(tester);

      expect(
        find.descendant(
          of: dialogo,
          matching: find.text('Descontinuar producto'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialogo, matching: find.text(textoDialogo)),
        findsOneWidget,
      );
      expect(botonCancelar, findsOneWidget);
      expect(botonDescontinuar, findsOneWidget);
      expect(find.textContaining('Aún tiene'), findsNothing);
      // Solo consulto, no dio de baja.
      expect(api.de('DELETE', ruta), isEmpty);
    });

    testWidgets('consulta las existencias DE ESE producto', (tester) async {
      respondeStock([]);
      await montar(tester);

      await abrirDialogo(tester);

      final consultas = api.de('GET', ApiConstants.stockDisponible);
      expect(consultas, hasLength(1));
      expect(consultas.single.query['producto_id'], producto.id);
    });

    testWidgets(
      'con existencias avisa cuantas unidades y en cuantos almacenes',
      (tester) async {
        respondeStock([
          existencia('Almacén Oaxaca', '10.000'),
          existencia('Almacén Puebla', '5.000'),
        ]);
        await montar(tester);

        await abrirDialogo(tester);

        expect(
          find.text(
            'Aún tiene 15 unidades en 2 almacenes: quedarán en el inventario '
            'pero no podrán moverse.',
          ),
          findsOneWidget,
        );
        // El aviso se suma al texto del criterio, no lo reemplaza.
        expect(find.text(textoDialogo), findsOneWidget);
      },
    );

    testWidgets('una sola unidad en un solo almacen, en singular', (
      tester,
    ) async {
      respondeStock([existencia('Almacén Oaxaca', '1.000')]);
      await montar(tester);

      await abrirDialogo(tester);

      expect(
        find.text(
          'Aún tiene 1 unidad en 1 almacén: quedará en el inventario pero no '
          'podrá moverse.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('las filas en cero no cuentan como almacen con existencias', (
      tester,
    ) async {
      respondeStock([
        existencia('Almacén Oaxaca', '0.000'),
        existencia('Almacén Puebla', '3.000'),
      ]);
      await montar(tester);

      await abrirDialogo(tester);

      expect(
        find.text(
          'Aún tiene 3 unidades en 1 almacén: quedarán en el inventario pero '
          'no podrán moverse.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('solo filas en cero: no hay nada que avisar', (tester) async {
      respondeStock([existencia('Almacén Oaxaca', '0.000')]);
      await montar(tester);

      await abrirDialogo(tester);

      expect(dialogo, findsOneWidget);
      expect(find.textContaining('Aún tiene'), findsNothing);
    });

    testWidgets('suma exacta con decimales (0.1 + 0.2 = 0.3)', (tester) async {
      respondeStock([
        existencia('Almacén Oaxaca', '0.100'),
        existencia('Almacén Puebla', '0.200'),
      ]);
      await montar(tester);

      await abrirDialogo(tester);

      expect(
        find.text(
          'Aún tiene 0.3 unidades en 2 almacenes: quedarán en el inventario '
          'pero no podrán moverse.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('con muchas paginas de existencias las suma todas', (
      tester,
    ) async {
      api.en('GET', ApiConstants.stockDisponible, (p) {
        final pagina = int.parse(p.query['page'] ?? '1');
        return Respuesta(
          200,
          ApiFalsa.pagina(
            [existencia('Almacén $pagina', '2.000')],
            paginaActual: pagina,
            numPaginas: 2,
            total: 2,
          ),
        );
      });
      await montar(tester);

      await abrirDialogo(tester);

      expect(
        find.text(
          'Aún tiene 4 unidades en 2 almacenes: quedarán en el inventario '
          'pero no podrán moverse.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('sin permiso de stock ni lo consulta ni avisa', (tester) async {
      await montar(
        tester,
        permisos: [Permisos.productosLeer, Permisos.productosEliminar],
      );

      await abrirDialogo(tester);

      expect(dialogo, findsOneWidget);
      expect(find.text(textoDialogo), findsOneWidget);
      expect(api.de('GET', ApiConstants.stockDisponible), isEmpty);
    });

    testWidgets('si falla la consulta de existencias la baja sigue adelante', (
      tester,
    ) async {
      api.responde('GET', ApiConstants.stockDisponible, {
        'detail': 'x',
      }, estado: 500);
      respondeBaja();
      await montar(tester);

      await abrirDialogo(tester);

      expect(dialogo, findsOneWidget);
      expect(find.textContaining('Aún tiene'), findsNothing);
      // Y se puede confirmar igual.
      await aceptar(tester);
      expect(api.de('DELETE', ruta), hasLength(1));
    });

    testWidgets('sin red tambien: el dialogo sale sin el aviso', (
      tester,
    ) async {
      api.en(
        'GET',
        ApiConstants.stockDisponible,
        (_) => throw const SocketException('sin red'),
      );
      await montar(tester);

      await abrirDialogo(tester);

      expect(dialogo, findsOneWidget);
      expect(find.textContaining('Aún tiene'), findsNothing);
    });

    testWidgets('cancelar no da de baja, no avisa y deja la fila usable', (
      tester,
    ) async {
      respondeStock([existencia('Almacén Oaxaca', '10.000')]);
      await montar(tester);
      await abrirDialogo(tester);

      await tester.tap(botonCancelar);
      await tester.pumpAndSettle();

      expect(dialogo, findsNothing);
      expect(api.de('DELETE', ruta), isEmpty);
      expect(find.byType(SnackBar), findsNothing);
      expect(bajas, 0);
      expect(tester.widget<AccionTile>(fila).deshabilitado, isFalse);
      expect(find.text('Descontinuar producto'), findsOneWidget);
    });

    testWidgets('tocar fuera del dialogo tambien cancela', (tester) async {
      respondeStock([]);
      await montar(tester);
      await abrirDialogo(tester);

      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      expect(dialogo, findsNothing);
      expect(api.de('DELETE', ruta), isEmpty);
      expect(bajas, 0);
    });

    testWidgets(
      'con la letra al doble en un telefono de 360 dp el dialogo cabe',
      (tester) async {
        respondeStock([
          existencia('Almacén Oaxaca', '10.000'),
          existencia('Almacén Puebla', '5.000'),
        ]);
        await montar(tester, ancho: 360, alto: 640, escala: 2.0);

        await abrirDialogo(tester);

        expect(dialogo, findsOneWidget);
        expect(find.textContaining('Aún tiene 15 unidades'), findsOneWidget);
        expect(botonDescontinuar, findsOneWidget);
        expect(botonCancelar, findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('tras cancelar se puede volver a intentar', (tester) async {
      respondeStock([]);
      respondeBaja();
      await montar(tester);
      await abrirDialogo(tester);
      await tester.tap(botonCancelar);
      await tester.pumpAndSettle();

      await abrirDialogo(tester);
      await aceptar(tester);

      expect(api.de('DELETE', ruta), hasLength(1));
      expect(bajas, 1);
    });
  });

  group('baja exitosa', () {
    testWidgets('DELETE a la ruta del producto, aviso y callback', (
      tester,
    ) async {
      respondeStock([]);
      respondeBaja();
      await montar(tester);

      await descontinuar(tester);

      expect(
        api.de('DELETE', '/api/inventario/productos/${producto.id}/'),
        hasLength(1),
      );
      expect(find.text('Producto descontinuado.'), findsOneWidget);
      expect(bajas, 1);
      // El DELETE no lleva cuerpo ni se manda ningun PATCH.
      expect(api.de('DELETE', ruta).single.cuerpo, anyOf(isNull, isEmpty));
      expect(api.de('PATCH', ruta), isEmpty);
    });

    testWidgets('el aviso de exito es verde con texto blanco legible', (
      tester,
    ) async {
      respondeStock([]);
      respondeBaja();
      await montar(tester);

      await descontinuar(tester);

      expect(avisoVisible(tester).backgroundColor, Colors.green.shade800);
      expect(avisoVisible(tester).duration, const Duration(seconds: 4));
    });

    testWidgets('la ficha pinta el estado: la fila queda deshabilitada', (
      tester,
    ) async {
      respondeStock([]);
      respondeBaja();
      await montar(tester);

      await descontinuar(tester);

      expect(find.text('Producto descontinuado'), findsOneWidget);
      expect(find.text('Descontinuar producto'), findsNothing);
      expect(tester.widget<AccionTile>(fila).deshabilitado, isTrue);
    });

    testWidgets('con existencias, confirmar da de baja igual (no las toca)', (
      tester,
    ) async {
      respondeStock([existencia('Almacén Oaxaca', '10.000')]);
      respondeBaja();
      await montar(tester);

      await descontinuar(tester);

      expect(api.de('DELETE', ruta), hasLength(1));
      // Solo se consulta el stock: no se mueve ni se ajusta nada.
      expect(api.de('POST', ApiConstants.movimientos), isEmpty);
      expect(api.de('POST', ApiConstants.ajustes), isEmpty);
      expect(api.de('POST', ApiConstants.transferencias), isEmpty);
    });
  });

  group('errores de la baja', () {
    testWidgets(
      '422: criterio + la causa del servidor, sin avisar a la ficha',
      (tester) async {
        respondeStock([]);
        respondeErrorBaja(422, {
          'detail': 'Producto no encontrado o dado de baja.',
        });
        await montar(tester);

        await descontinuar(tester);

        expect(
          find.text('$criterio\nProducto no encontrado o dado de baja.'),
          findsOneWidget,
        );
        expect(avisoVisible(tester).backgroundColor, AppColors.primary);
        // Trae dos lineas (criterio y causa): se deja mas tiempo a la vista.
        expect(avisoVisible(tester).duration, const Duration(seconds: 6));
        expect(bajas, 0);
        expect(find.text('Producto descontinuado.'), findsNothing);
      },
    );

    testWidgets('404: explica que el producto ya no existe', (tester) async {
      respondeStock([]);
      respondeErrorBaja(404, {'detail': 'No encontrado'});
      await montar(tester);

      await descontinuar(tester);

      expect(find.text('$criterio\nEl producto ya no existe.'), findsOneWidget);
      expect(find.textContaining('No encontrado'), findsNothing);
    });

    testWidgets('403: explica que falta el permiso', (tester) async {
      respondeStock([]);
      respondeErrorBaja(403, {
        'detail': 'No cuenta con permisos para esta operacion',
        'permiso_requerido': 'inventario:productos:eliminar',
      });
      await montar(tester);

      await descontinuar(tester);

      expect(
        find.text('$criterio\nNo cuenta con permisos para esta operación.'),
        findsOneWidget,
      );
    });

    testWidgets('500: criterio + "intente de nuevo"', (tester) async {
      respondeStock([]);
      respondeErrorBaja(500, {'detail': 'Traceback...'});
      await montar(tester);

      await descontinuar(tester);

      expect(
        find.text('$criterio\nIntente de nuevo en unos minutos.'),
        findsOneWidget,
      );
      expect(find.textContaining('Traceback'), findsNothing);
    });

    testWidgets('sin red: criterio + causa generica, sin la URL tecnica', (
      tester,
    ) async {
      respondeStock([]);
      api.en('DELETE', ruta, (_) => throw const SocketException('sin red'));
      await montar(tester);

      await descontinuar(tester);

      expect(
        find.text(
          '$criterio\nNo se pudo conectar con el servidor. Revise su conexión '
          'e intente de nuevo.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Destino'), findsNothing);
    });

    testWidgets('tras un error la fila no queda bloqueada y se reintenta', (
      tester,
    ) async {
      respondeStock([]);
      respondeErrorBaja(500, {'detail': 'x'});
      await montar(tester);
      await descontinuar(tester);

      expect(tester.widget<AccionTile>(fila).deshabilitado, isFalse);
      expect(find.text('Descontinuar producto'), findsOneWidget);
      expect(bajas, 0);
      final avisoDeError = find.text(
        '$criterio\nIntente de nuevo en unos minutos.',
      );
      expect(avisoDeError, findsOneWidget);

      respondeBaja();
      await descontinuar(tester);

      expect(api.de('DELETE', ruta), hasLength(2));
      expect(bajas, 1);
      expect(find.text('Producto descontinuado'), findsOneWidget);
      // El exito reemplaza al error: no espera su turno en la cola de avisos.
      expect(avisoDeError, findsNothing);
      expect(find.text('Producto descontinuado.'), findsOneWidget);
    });

    testWidgets(
      'un fallo inesperado (no de la API): solo el criterio y la fila se '
      'libera',
      (tester) async {
        respondeStock([]);
        respondeErrorBaja(401, {'detail': 'No autorizado o sesion expirada'});
        await montar(tester);
        // Un 401 avisa al AuthProvider para cerrar la sesion; aqui ese aviso
        // truena, que es la manera de provocar un error que no es de la API.
        ApiClient.instancia.onSesionInvalida = () =>
            throw StateError('falla inesperada');
        addTearDown(() => ApiClient.instancia.onSesionInvalida = null);

        await descontinuar(tester);

        // Sin causa que explicar: el criterio tal cual, sin trazas tecnicas.
        expect(find.text(criterio), findsOneWidget);
        expect(find.textContaining('falla inesperada'), findsNothing);
        expect(avisoVisible(tester).backgroundColor, AppColors.primary);
        expect(tester.widget<AccionTile>(fila).deshabilitado, isFalse);
        expect(find.text('Procesando…'), findsNothing);
        expect(bajas, 0);
      },
    );
  });

  group('sin dobles disparos', () {
    testWidgets(
      'dos toques en el mismo cuadro: una sola consulta y un solo dialogo',
      (tester) async {
        respondeStock([]);
        respondeBaja();
        await montar(tester);

        // El segundo toque llega antes de que la fila se redibuje como ocupada
        // (y la consulta aun no abrio ningun dialogo que absorba el toque).
        await tester.tap(fila);
        await tester.tap(fila);
        await esperarRed(tester);
        await tester.pumpAndSettle();

        expect(api.de('GET', ApiConstants.stockDisponible), hasLength(1));
        expect(dialogo, findsOneWidget);
        await aceptar(tester);
        expect(api.de('DELETE', ruta), hasLength(1));
      },
    );

    testWidgets(
      'dos toques seguidos en la fila: una consulta, un dialogo, un DELETE',
      (tester) async {
        respondeStock([]);
        respondeBaja();
        final pausa = _AdaptadorConPausa(api, pausar: (o) => o.method == 'GET');
        ApiClient.instancia.adaptadorParaPruebas = pausa;
        await montar(tester);

        await tester.tap(fila);
        await tester.pump();
        // La consulta de existencias sigue en curso: la fila ya no responde.
        expect(find.text('Procesando…'), findsOneWidget);
        expect(tester.widget<AccionTile>(fila).deshabilitado, isTrue);
        await tester.tap(fila, warnIfMissed: false);
        await tester.pump();

        pausa.liberar();
        await esperarRed(tester);
        await tester.pumpAndSettle();

        expect(dialogo, findsOneWidget);
        await aceptar(tester);

        expect(pausa.llegadas, 1); // una sola consulta de stock retenida
        expect(api.de('GET', ApiConstants.stockDisponible), hasLength(1));
        expect(api.de('DELETE', ruta), hasLength(1));
      },
    );

    testWidgets(
      'mientras se da de baja la fila queda bloqueada y no repite el DELETE',
      (tester) async {
        respondeStock([]);
        respondeBaja();
        final pausa = _AdaptadorConPausa(
          api,
          pausar: (o) => o.method == 'DELETE',
        );
        ApiClient.instancia.adaptadorParaPruebas = pausa;
        await montar(tester);
        await abrirDialogo(tester);

        await tester.tap(botonDescontinuar);
        await tester.pumpAndSettle();

        // El dialogo ya se cerro y la baja va en camino.
        expect(dialogo, findsNothing);
        expect(find.text('Procesando…'), findsOneWidget);
        expect(tester.widget<AccionTile>(fila).deshabilitado, isTrue);
        await tester.tap(fila, warnIfMissed: false);
        await tester.pump();
        await esperarRed(tester);
        expect(dialogo, findsNothing);
        expect(pausa.llegadas, 1);

        pausa.liberar();
        await esperarRed(tester);
        await tester.pumpAndSettle();

        expect(api.de('DELETE', ruta), hasLength(1));
        expect(bajas, 1);
      },
    );

    testWidgets(
      'un segundo toque mientras el dialogo se cierra no cierra tambien la '
      'ficha',
      (tester) async {
        respondeStock([]);
        respondeBaja();
        final pausa = _AdaptadorConPausa(
          api,
          pausar: (o) => o.method == 'DELETE',
        );
        ApiClient.instancia.adaptadorParaPruebas = pausa;
        await montar(tester);
        await abrirDialogo(tester);

        await tester.tap(botonDescontinuar);
        // El dialogo se esta cerrando (animacion) y llega otro toque encima.
        await tester.pump(const Duration(milliseconds: 40));
        await tester.tap(botonDescontinuar, warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 40));
        await esperarRed(tester);
        await tester.pumpAndSettle();

        // La ficha sigue abierta y la baja se mando una sola vez.
        expect(find.text('Ficha de prueba'), findsOneWidget);
        expect(pausa.llegadas, 1);

        pausa.liberar();
        await esperarRed(tester);
        await tester.pumpAndSettle();

        expect(api.de('DELETE', ruta), hasLength(1));
        expect(bajas, 1);
        expect(find.text('Ficha de prueba'), findsOneWidget);
      },
    );

    testWidgets('si la ficha se cierra durante la baja no truena nada', (
      tester,
    ) async {
      respondeStock([]);
      respondeBaja();
      final pausa = _AdaptadorConPausa(
        api,
        pausar: (o) => o.method == 'DELETE',
      );
      ApiClient.instancia.adaptadorParaPruebas = pausa;
      final cambiosAntes = InventarioCambios.version.value;
      await montar(tester);
      await abrirDialogo(tester);
      await tester.tap(botonDescontinuar);
      await tester.pumpAndSettle();

      // La persona sale de la ficha con la peticion en camino.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Ficha de prueba'), findsNothing);

      pausa.liberar();
      await esperarRed(tester);
      await tester.pumpAndSettle();

      // El DELETE se hizo, el aviso se muestra y la ficha (ya cerrada) no se
      // toca: nada de `setState` sobre un widget desmontado.
      expect(api.de('DELETE', ruta), hasLength(1));
      expect(find.text('Producto descontinuado.'), findsOneWidget);
      expect(bajas, 0);
      expect(tester.takeException(), isNull);
      // Como la ficha ya no puede avisar, la accion avisa a todos que el
      // inventario cambio: el catalogo deja de mostrar el producto como activo.
      expect(InventarioCambios.version.value, cambiosAntes + 1);
    });
  });

  group('dentro de la ficha real (abrirDetalleProducto)', () {
    /// Lo que devolvio la ficha al cerrarse (null mientras sigue abierta): es lo
    /// que lee el catalogo para saber si debe recargarse.
    bool? alCerrar;

    /// Un producto que ya estaba descontinuado al abrir la ficha.
    const descontinuado = Producto(
      id: 'f4cf36a5-450f-431a-af6e-68764fcf6e45',
      sku: 'EJ-001',
      nombre: 'Bomba centrífuga 1/2 HP',
      descripcion: 'Producto de ejemplo 1',
      costoReferencia: '137.5000',
      precioVenta: '199.3800',
      stockMinimo: '10.000',
      activo: false,
    );

    Future<void> abrirFicha(
      WidgetTester tester, {
      Producto prod = producto,
    }) async {
      alCerrar = null;
      tester.view.physicalSize = const Size(411, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: sesionConPermisos(todosLosPermisos),
          child: MaterialApp(
            home: Builder(
              builder: (contexto) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () async {
                      alCerrar = await abrirDetalleProducto(contexto, prod);
                    },
                    child: const Text('catalogo'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('catalogo'));
      // La ficha pide las existencias del producto (hay permiso de stock).
      await esperarRed(tester);
      await tester.pumpAndSettle();
    }

    testWidgets(
      'la baja se ve en la ficha ("Descontinuado") y al volver el catalogo se '
      'entera (true)',
      (tester) async {
        respondeStock([existencia('Almacén Oaxaca', '10.000')]);
        respondeBaja();
        await abrirFicha(tester);
        expect(find.text('Activo'), findsOneWidget);
        expect(find.text('Descontinuar producto'), findsOneWidget);

        await abrirDialogo(tester);
        // El dialogo vuelve a consultar y avisa de las unidades que quedan.
        expect(
          find.text(
            'Aún tiene 10 unidades en 1 almacén: quedarán en el inventario '
            'pero no podrán moverse.',
          ),
          findsOneWidget,
        );
        await aceptar(tester);

        // La ficha cambia sola: la insignia y la fila de la accion.
        expect(find.text('Descontinuado'), findsOneWidget);
        expect(find.text('Activo'), findsNothing);
        expect(find.text('Producto descontinuado'), findsOneWidget);
        expect(find.text('Producto descontinuado.'), findsOneWidget);
        expect(api.de('DELETE', ruta), hasLength(1));
        expect(alCerrar, isNull);

        // Al volver, la ficha le avisa al catalogo que debe recargarse.
        await tester.tap(find.byTooltip('Volver'));
        await tester.pumpAndSettle();
        expect(find.text('Ficha del producto'), findsNothing);
        expect(alCerrar, isTrue);
      },
    );

    testWidgets(
      'cancelar el dialogo deja la ficha como estaba y devuelve false',
      (tester) async {
        respondeStock([]);
        await abrirFicha(tester);

        await abrirDialogo(tester);
        await tester.tap(botonCancelar);
        await tester.pumpAndSettle();

        expect(find.text('Activo'), findsOneWidget);
        expect(find.text('Descontinuar producto'), findsOneWidget);
        expect(api.de('DELETE', ruta), isEmpty);

        await tester.tap(find.byTooltip('Volver'));
        await tester.pumpAndSettle();
        expect(alCerrar, isFalse);
      },
    );

    testWidgets('un error en la baja deja la ficha activa y devuelve false', (
      tester,
    ) async {
      respondeStock([]);
      respondeErrorBaja(500, {'detail': 'x'});
      await abrirFicha(tester);

      await descontinuar(tester);

      expect(find.text('Activo'), findsOneWidget);
      expect(find.text('Descontinuado'), findsNothing);
      expect(
        find.text('$criterio\nIntente de nuevo en unos minutos.'),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip('Volver'));
      await tester.pumpAndSettle();
      expect(alCerrar, isFalse);
    });

    testWidgets(
      'un producto ya descontinuado abre la ficha con la fila deshabilitada',
      (tester) async {
        respondeStock([]);
        await abrirFicha(tester, prod: descontinuado);

        expect(find.text('Descontinuado'), findsOneWidget);
        expect(find.text('Producto descontinuado'), findsOneWidget);
        expect(tester.widget<AccionTile>(fila).deshabilitado, isTrue);

        await tester.tap(fila);
        await tester.pumpAndSettle();
        expect(dialogo, findsNothing);
        expect(api.de('DELETE', ruta), isEmpty);
      },
    );
  });

  group('avisoDeExistencias (logica pura)', () {
    StockDisponible fila(String almacen, String cantidad) => StockDisponible(
      sku: 'EJ-001',
      producto: 'Bomba',
      almacen: almacen,
      cantidad: cantidad,
      reservado: '0.000',
      disponible: cantidad,
    );

    test('sin filas o sin nada fisico no hay aviso', () {
      expect(avisoDeExistencias([]), isNull);
      expect(avisoDeExistencias([fila('A', '0.000'), fila('B', '0')]), isNull);
    });

    test('suma el fisico de los almacenes con existencias', () {
      expect(
        avisoDeExistencias([fila('A', '10.000'), fila('B', '5.500')]),
        'Aún tiene 15.5 unidades en 2 almacenes: quedarán en el inventario '
        'pero no podrán moverse.',
      );
    });

    test('singular cuando es exactamente una unidad', () {
      expect(
        avisoDeExistencias([fila('A', '1.000')]),
        'Aún tiene 1 unidad en 1 almacén: quedará en el inventario pero no '
        'podrá moverse.',
      );
    });

    test('1 unidad repartida en dos almacenes: "1 unidad en 2 almacenes"', () {
      expect(
        avisoDeExistencias([fila('A', '0.500'), fila('B', '0.500')]),
        'Aún tiene 1 unidad en 2 almacenes: quedará en el inventario pero no '
        'podrá moverse.',
      );
    });

    test('agrupa los miles', () {
      expect(
        avisoDeExistencias([fila('A', '1200.000'), fila('B', '350.000')]),
        'Aún tiene 1,550 unidades en 2 almacenes: quedarán en el inventario '
        'pero no podrán moverse.',
      );
    });

    test('un almacen con cantidad negativa o ilegible no cuenta', () {
      expect(avisoDeExistencias([fila('A', '-2.000'), fila('B', 'x')]), isNull);
    });

    test('el reservado no entra: se cuenta la existencia fisica', () {
      const f = StockDisponible(
        sku: 'EJ-001',
        producto: 'Bomba',
        almacen: 'A',
        cantidad: '10.000',
        reservado: '4.000',
        disponible: '6.000',
      );

      expect(
        avisoDeExistencias([f]),
        'Aún tiene 10 unidades en 1 almacén: quedarán en el inventario pero '
        'no podrán moverse.',
      );
    });
  });

  group('textoDeBaja (logica pura)', () {
    test('lleva el nombre entre comillas angulares y el criterio completo', () {
      expect(textoDeBaja('Bomba centrífuga 1/2 HP'), textoDialogo);
    });

    test('un nombre con comillas o simbolos se muestra tal cual', () {
      expect(
        textoDeBaja('Tubo 3/4" "PVC" & cía.'),
        startsWith('«Tubo 3/4" "PVC" & cía.» dejará de estar disponible'),
      );
    });
  });
}

/// Retiene la respuesta de las peticiones que cumplan [pausar] hasta que la
/// prueba la libera (las demas pasan directo al backend simulado): asi se
/// puede mirar la fila "ocupada". Cuenta las peticiones retenidas.
class _AdaptadorConPausa implements HttpClientAdapter {
  _AdaptadorConPausa(this._interno, {required this.pausar});

  final ApiFalsa _interno;
  final bool Function(RequestOptions) pausar;
  final _liberada = Completer<void>();

  /// Peticiones que llegaron al adaptador y debian esperar.
  int llegadas = 0;

  void liberar() {
    if (!_liberada.isCompleted) _liberada.complete();
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (pausar(options)) {
      llegadas++;
      await _liberada.future;
    }
    return _interno.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}
