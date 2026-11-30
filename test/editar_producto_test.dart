import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novaerpmobile/core/auth/permisos.dart';
import 'package:novaerpmobile/core/config/api_constants.dart';
import 'package:novaerpmobile/core/network/api_client.dart';
import 'package:novaerpmobile/core/widgets/accion_tile.dart';
import 'package:novaerpmobile/core/widgets/campo_formulario.dart';
import 'package:novaerpmobile/models/inventario.dart';
import 'package:novaerpmobile/screens/inventory/detalle_producto.dart';
import 'package:novaerpmobile/screens/inventory/forms/editar_producto_form.dart';
import 'package:novaerpmobile/screens/inventory/widgets/accion_editar_producto.dart';
import 'package:novaerpmobile/screens/inventory/widgets/pantalla_formulario.dart';
import 'package:provider/provider.dart';

import 'ayuda/api_falsa.dart';

/// HU59 - Edicion de un producto (issue #17): la fila de la ficha, el
/// formulario con los datos vigentes, que solo viaje lo que cambio, la
/// confirmacion, los errores del servidor y que no se pueda enviar dos veces.
///
/// Todo contra el backend simulado (`ayuda/api_falsa.dart`): no hay red.
void main() {
  late ApiFalsa api;

  /// Cuantas veces la fila avisó a la ficha que se edito.
  var editados = 0;

  setUp(() {
    api = ApiFalsa.instalar();
    editados = 0;
  });
  tearDown(ApiFalsa.restaurar);

  const criterio = 'No fue posible actualizar la información del producto.';
  const textoConfirmacion =
      'Los cambios modificarán permanentemente la información del producto. '
      '¿Desea continuar?';
  const avisoCosto =
      'Cambiar el costo de referencia revalúa de inmediato todo el inventario '
      'de este producto.';

  /// Fila real del listado (EJ-001 de la BD de desarrollo): los decimales
  /// llegan con la escala de lectura ("137.5000", "10.000").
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

  /// Un producto sin descripcion (la API la devuelve null).
  const sinDescripcion = Producto(
    id: 'adbd31c6-ccdd-467f-9a24-fa6355bbc326',
    sku: 'PRD-0030',
    nombre: 'Manguera reforzada tipo 2',
    costoReferencia: '11.0000',
    precioVenta: '160.0000',
    stockMinimo: '5.000',
    activo: true,
  );

  String rutaDe(Producto p) => '${ApiConstants.productos}${p.id}/';

  void respondeExito([Producto p = producto]) =>
      api.responde('PATCH', rutaDe(p), {
        'id': p.id,
        'sku': p.sku,
        'nombre': p.nombre,
        'descripcion': p.descripcion,
        'costo_referencia': p.costoReferencia,
        'precio_venta': p.precioVenta,
        'stock_minimo': p.stockMinimo,
        'activo': true,
      });

  void respondeError(
    int estado,
    Map<String, dynamic> cuerpo, [
    Producto p = producto,
  ]) => api.responde('PATCH', rutaDe(p), cuerpo, estado: estado);

  Future<void> montar(
    WidgetTester tester, {
    Iterable<String> permisos = const [
      Permisos.productosLeer,
      Permisos.productosEditar,
    ],
    Producto prod = producto,
    double alto = 1600,
    double ancho = 411,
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
          home: Scaffold(
            body: ListView(
              children: [
                AccionEditarProducto(
                  producto: prod,
                  onEditado: () => editados++,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Monta la fila y abre el formulario tocandola.
  Future<void> abrir(
    WidgetTester tester, {
    Producto prod = producto,
    double alto = 1600,
    double ancho = 411,
    double escala = 1.0,
  }) async {
    await montar(tester, prod: prod, alto: alto, ancho: ancho, escala: escala);
    await tester.tap(find.byType(AccionTile));
    await tester.pumpAndSettle();
  }

  Finder campoDe(String etiqueta) => find.byWidgetPredicate(
    (w) => w is CampoFormulario && w.etiqueta == etiqueta,
  );

  Finder entradaDe(String etiqueta) => find.descendant(
    of: campoDe(etiqueta),
    matching: find.byType(TextFormField),
  );

  String textoDe(WidgetTester tester, String etiqueta) =>
      tester.widget<TextFormField>(entradaDe(etiqueta)).controller!.text;

  bool resaltado(WidgetTester tester, String etiqueta) =>
      tester.widget<CampoFormulario>(campoDe(etiqueta)).resaltado;

  /// Desplaza la lista hasta que [objetivo] este construido y a la vista (la
  /// lista solo construye lo que se ve, y con la letra grande el formulario es
  /// mas alto que la pantalla). El dedo baja por el margen izquierdo, donde no
  /// hay ningun campo que se quede con el gesto. [bajando] en false sube.
  Future<void> verHasta(
    WidgetTester tester,
    Finder objetivo, {
    bool bajando = true,
  }) async {
    final lista = find.byType(Scrollable).first;
    final inicio = tester.getTopLeft(lista) + const Offset(4, 300);
    for (var i = 0; i < 60 && objetivo.evaluate().isEmpty; i++) {
      await tester.dragFrom(inicio, Offset(0, bajando ? -150 : 150));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.ensureVisible(objetivo);
    // Deja asentarse el desplazamiento: el campo con el foco se vuelve a
    // mostrar solo y puede mover un poco la lista.
    await tester.pumpAndSettle();
  }

  Future<void> escribir(
    WidgetTester tester,
    String etiqueta,
    String texto,
  ) async {
    await verHasta(tester, entradaDe(etiqueta));
    await tester.enterText(entradaDe(etiqueta), texto);
  }

  const descripcion = 'Descripción (opcional)';
  const costo = 'Costo de referencia';
  const precio = 'Precio de venta';
  const minimo = 'Stock mínimo (opcional)';

  final botonGuardar = find.widgetWithText(ElevatedButton, 'Guardar cambios');
  final dialogo = find.byType(AlertDialog);
  final confirmar = find.descendant(
    of: dialogo,
    matching: find.text('Guardar cambios'),
  );
  final cancelar = find.descendant(
    of: dialogo,
    matching: find.text('Cancelar'),
  );

  /// Toca "Guardar cambios" del formulario y espera el dialogo.
  Future<void> pedirGuardar(WidgetTester tester) async {
    await verHasta(tester, botonGuardar);
    await tester.tap(botonGuardar);
    await tester.pumpAndSettle();
  }

  /// Confirma el dialogo y espera la respuesta simulada.
  Future<void> aceptar(WidgetTester tester) async {
    await tester.tap(confirmar);
    await esperarRed(tester);
    await tester.pumpAndSettle();
  }

  Future<void> guardarYConfirmar(WidgetTester tester) async {
    await pedirGuardar(tester);
    await aceptar(tester);
  }

  Map<String, dynamic> cuerpoEnviado([Producto p = producto]) =>
      Map<String, dynamic>.from(
        api.de('PATCH', rutaDe(p)).single.cuerpo as Map,
      );

  group('la fila de la ficha', () {
    testWidgets('sin el permiso de editar no se pinta nada', (tester) async {
      await montar(tester, permisos: [Permisos.productosLeer]);

      expect(find.byType(AccionTile), findsNothing);
      expect(find.text('Editar producto'), findsNothing);
    });

    testWidgets('con el permiso muestra la fila con su detalle', (
      tester,
    ) async {
      await montar(tester);

      expect(find.text('Editar producto'), findsOneWidget);
      expect(
        find.text('Descripción, precio, costo y stock mínimo'),
        findsOneWidget,
      );
    });

    testWidgets('tocarla abre el formulario de edicion', (tester) async {
      await abrir(tester);

      expect(find.byType(PantallaFormulario), findsOneWidget);
      expect(botonGuardar, findsOneWidget);
    });

    testWidgets('un doble toque abre un solo formulario', (tester) async {
      await montar(tester);

      await tester.tap(find.byType(AccionTile));
      // El Navigator absorbe los toques del mismo cuadro que abrio la ruta: el
      // segundo no llega a la fila (no es un fallo de la prueba).
      await tester.tap(find.byType(AccionTile), warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(
        find.byType(PantallaFormulario, skipOffstage: false),
        findsOneWidget,
      );
    });
  });

  group('el formulario precargado', () {
    testWidgets('trae los datos vigentes SIN ceros de relleno', (tester) async {
      await abrir(tester);

      expect(textoDe(tester, descripcion), 'Producto de ejemplo 1');
      expect(textoDe(tester, costo), '137.5');
      expect(textoDe(tester, precio), '199.38');
      expect(textoDe(tester, minimo), '10');
    });

    testWidgets('una descripcion nula se precarga vacia', (tester) async {
      await abrir(tester, prod: sinDescripcion);

      expect(textoDe(tester, descripcion), '');
      expect(textoDe(tester, costo), '11');
      expect(textoDe(tester, precio), '160');
      expect(textoDe(tester, minimo), '5');
    });

    testWidgets('SKU y nombre son de solo lectura y se explica por que', (
      tester,
    ) async {
      await abrir(tester);

      expect(find.text('EJ-001'), findsOneWidget);
      expect(find.text('Bomba centrífuga 1/2 HP'), findsOneWidget);
      expect(
        find.text('No se editan: identifican al producto en el historial'),
        findsOneWidget,
      );
      // Solo los cuatro campos editables son campos de texto.
      expect(find.byType(TextFormField), findsNWidgets(4));
      expect(campoDe('SKU'), findsNothing);
      expect(campoDe('Nombre'), findsNothing);
    });

    testWidgets('no ofrece unidad de medida (el backend no la guarda)', (
      tester,
    ) async {
      await abrir(tester);

      expect(find.textContaining('nidad de medida'), findsNothing);
    });

    testWidgets('avisa que la edicion no afecta los movimientos ya hechos', (
      tester,
    ) async {
      await abrir(tester);

      expect(
        find.text(
          'La edición no afecta los movimientos de inventario ya registrados.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('titulo, boton y etiquetas de los campos', (tester) async {
      await abrir(tester);

      expect(find.text('Editar producto'), findsOneWidget);
      expect(
        tester
            .widgetList<CampoFormulario>(find.byType(CampoFormulario))
            .map((c) => c.etiqueta)
            .toList(),
        [descripcion, costo, precio, minimo],
      );
    });

    testWidgets('el recuadro de SKU y nombre se lee como un solo dato', (
      tester,
    ) async {
      final semantica = tester.ensureSemantics();
      await abrir(tester);

      expect(
        tester.getSemantics(find.text('EJ-001')).label,
        contains('EJ-001'),
      );
      expect(tester.getSemantics(find.text('EJ-001')).label, contains('SKU'));
      semantica.dispose();
    });
  });

  group('lector de pantalla', () {
    testWidgets('cada campo editable se anuncia con su etiqueta', (
      tester,
    ) async {
      final semantica = tester.ensureSemantics();
      await abrir(tester);

      for (final etiqueta in [descripcion, costo, precio, minimo]) {
        expect(
          tester.getSemantics(entradaDe(etiqueta)).label,
          startsWith(etiqueta),
          reason: etiqueta,
        );
      }
      semantica.dispose();
    });
  });

  group('letra grande en un telefono chico', () {
    testWidgets(
      'con la letra al doble en 360 dp el formulario y el dialogo no se '
      'desbordan',
      (tester) async {
        await abrir(tester, alto: 640, ancho: 360, escala: 2.0);
        await escribir(tester, costo, '140');
        await escribir(tester, precio, '210');
        await escribir(tester, minimo, '12');

        await pedirGuardar(tester);

        // El dialogo (con su resumen) cabe, se desplaza y sus botones quedan a
        // la vista.
        expect(dialogo, findsOneWidget);
        expect(confirmar, findsOneWidget);
        expect(cancelar, findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'con la letra al triple un campo invalido fuera de pantalla tambien se '
      'detecta',
      (tester) async {
        await abrir(tester, alto: 640, ancho: 360, escala: 3.0);
        // El costo se deja vacio; sin foco, al bajar al boton queda desmontado.
        await escribir(tester, costo, '');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump();
        await verHasta(tester, botonGuardar);
        // Con la letra asi de grande la lista (que solo construye lo que se ve)
        // deja todos los campos sin montar y `Form.validate` no tendria nada
        // que revisar.
        final sinCamposMontados = find
            .byType(CampoFormulario)
            .evaluate()
            .isEmpty;

        await tester.tap(botonGuardar);
        await tester.pumpAndSettle();

        // El costo vacio se detecta aunque su campo no este en pantalla: en el
        // propio campo (si la lista lo tuviera montado) o en el aviso.
        expect(
          find.textContaining('Ingrese el costo de referencia'),
          findsOneWidget,
        );
        expect(dialogo, findsNothing);
        expect(api.peticiones, isEmpty);
        if (!sinCamposMontados) return;

        // El aviso nombra el campo.
        expect(
          find.text('Costo de referencia: Ingrese el costo de referencia'),
          findsOneWidget,
        );

        // Al volver arriba el campo senalado esta resaltado; corregirlo quita
        // el resaltado y el aviso.
        await verHasta(tester, entradaDe(costo), bajando: false);
        expect(resaltado(tester, costo), isTrue);
        await tester.enterText(entradaDe(costo), '140');
        await tester.pump();
        expect(resaltado(tester, costo), isFalse);
        expect(find.textContaining('Ingrese el costo'), findsNothing);
      },
    );
  });

  group('sin cambios no hay peticion', () {
    testWidgets('guardar sin tocar nada avisa y no pide confirmacion', (
      tester,
    ) async {
      await abrir(tester);

      await tester.ensureVisible(botonGuardar);
      await tester.pump();
      await tester.tap(botonGuardar);
      await tester.pumpAndSettle();

      expect(find.text('No hay cambios que guardar.'), findsOneWidget);
      expect(dialogo, findsNothing);
      expect(api.peticiones, isEmpty);
    });

    testWidgets('escribir el mismo valor con otra escala no es un cambio', (
      tester,
    ) async {
      await abrir(tester);
      await escribir(tester, costo, '137.50');
      await escribir(tester, precio, '199.3800');
      await escribir(tester, minimo, '10.000');

      await tester.tap(botonGuardar);
      await tester.pumpAndSettle();

      expect(find.text('No hay cambios que guardar.'), findsOneWidget);
      expect(api.peticiones, isEmpty);
    });

    testWidgets('el punto suelto al final ("11.") se lee como el entero', (
      tester,
    ) async {
      await abrir(tester, prod: sinDescripcion);
      await escribir(tester, costo, '11.');
      await escribir(tester, minimo, '5.');

      await tester.ensureVisible(botonGuardar);
      await tester.pump();
      await tester.tap(botonGuardar);
      await tester.pumpAndSettle();

      expect(find.text('No hay cambios que guardar.'), findsOneWidget);
      expect(api.peticiones, isEmpty);
    });

    testWidgets('volver al valor original tras editar tampoco es un cambio', (
      tester,
    ) async {
      await abrir(tester);
      await escribir(tester, precio, '210');
      await escribir(tester, precio, '199.38');

      await tester.tap(botonGuardar);
      await tester.pumpAndSettle();

      expect(find.text('No hay cambios que guardar.'), findsOneWidget);
      expect(api.peticiones, isEmpty);
    });

    testWidgets('espacios de mas en la descripcion no son un cambio', (
      tester,
    ) async {
      await abrir(tester);
      await escribir(tester, descripcion, '  Producto de ejemplo 1  ');

      await tester.tap(botonGuardar);
      await tester.pumpAndSettle();

      expect(find.text('No hay cambios que guardar.'), findsOneWidget);
    });

    testWidgets('una descripcion vacia sobre un producto sin ella no cambia', (
      tester,
    ) async {
      await abrir(tester, prod: sinDescripcion);
      await escribir(tester, descripcion, '   ');

      await tester.ensureVisible(botonGuardar);
      await tester.pump();
      await tester.tap(botonGuardar);
      await tester.pumpAndSettle();

      expect(find.text('No hay cambios que guardar.'), findsOneWidget);
      expect(api.peticiones, isEmpty);
    });

    testWidgets('el aviso se va en cuanto se edita algo', (tester) async {
      await abrir(tester);
      await tester.ensureVisible(botonGuardar);
      await tester.pump();
      await tester.tap(botonGuardar);
      await tester.pumpAndSettle();
      expect(find.text('No hay cambios que guardar.'), findsOneWidget);

      await escribir(tester, precio, '210');
      await tester.pump();

      expect(find.text('No hay cambios que guardar.'), findsNothing);
    });
  });

  group('solo viaja lo que cambio', () {
    testWidgets('cambiar solo el precio manda solo el precio', (tester) async {
      respondeExito();
      await abrir(tester);
      await escribir(tester, precio, '210');

      await guardarYConfirmar(tester);

      expect(cuerpoEnviado(), {'precio_venta': '210'});
    });

    testWidgets('costo y stock minimo juntos, sin tocar lo demas', (
      tester,
    ) async {
      respondeExito();
      await abrir(tester);
      await escribir(tester, costo, '140.25');
      await escribir(tester, minimo, '12.5');

      await guardarYConfirmar(tester);

      expect(cuerpoEnviado(), {
        'costo_referencia': '140.25',
        'stock_minimo': '12.5',
      });
    });

    testWidgets('los cuatro campos a la vez', (tester) async {
      respondeExito();
      await abrir(tester);
      await escribir(tester, descripcion, '  Bomba de 1/2 HP  ');
      await escribir(tester, costo, '140');
      await escribir(tester, precio, '210.5000');
      await escribir(tester, minimo, '12');

      await guardarYConfirmar(tester);

      expect(cuerpoEnviado(), {
        'descripcion': 'Bomba de 1/2 HP',
        'costo_referencia': '140',
        'precio_venta': '210.5000',
        'stock_minimo': '12',
      });
    });

    testWidgets('nunca viajan el SKU, el nombre ni activo', (tester) async {
      respondeExito();
      await abrir(tester);
      await escribir(tester, precio, '1');

      await guardarYConfirmar(tester);

      final cuerpo = cuerpoEnviado();
      for (final clave in ['sku', 'nombre', 'activo', 'id']) {
        expect(cuerpo.containsKey(clave), isFalse, reason: clave);
      }
    });

    testWidgets('borrar la descripcion manda null (la borra)', (tester) async {
      respondeExito();
      await abrir(tester);
      await escribir(tester, descripcion, '');

      await guardarYConfirmar(tester);

      final cuerpo = cuerpoEnviado();
      expect(cuerpo, {'descripcion': null});
      expect(cuerpo.containsKey('descripcion'), isTrue);
    });

    testWidgets('ponerle descripcion a un producto que no tenia', (
      tester,
    ) async {
      respondeExito(sinDescripcion);
      await abrir(tester, prod: sinDescripcion);
      await escribir(tester, descripcion, 'Ahora si tiene');

      await guardarYConfirmar(tester);

      expect(cuerpoEnviado(sinDescripcion), {'descripcion': 'Ahora si tiene'});
    });

    testWidgets('el stock minimo vacio vale cero, como en el alta', (
      tester,
    ) async {
      respondeExito();
      await abrir(tester);
      await escribir(tester, minimo, '');

      await guardarYConfirmar(tester);

      expect(cuerpoEnviado(), {'stock_minimo': '0'});
    });

    testWidgets('cero es un valor valido para costo, precio y minimo (>= 0)', (
      tester,
    ) async {
      respondeExito();
      await abrir(tester);
      await escribir(tester, costo, '0');
      await escribir(tester, precio, '0.00');
      await escribir(tester, minimo, '0');

      await guardarYConfirmar(tester);

      expect(cuerpoEnviado(), {
        'costo_referencia': '0',
        'precio_venta': '0.00',
        'stock_minimo': '0',
      });
    });

    testWidgets('el PATCH va a la ruta del producto', (tester) async {
      respondeExito();
      await abrir(tester);
      await escribir(tester, precio, '210');

      await guardarYConfirmar(tester);

      expect(
        api.de('PATCH', '/api/inventario/productos/${producto.id}/'),
        hasLength(1),
      );
    });
  });

  group('confirmacion antes de enviar', () {
    testWidgets('pide confirmar con el texto del criterio y dos botones', (
      tester,
    ) async {
      await abrir(tester);
      await escribir(tester, precio, '210');

      await pedirGuardar(tester);

      expect(dialogo, findsOneWidget);
      expect(
        find.descendant(of: dialogo, matching: find.text(textoConfirmacion)),
        findsOneWidget,
      );
      expect(cancelar, findsOneWidget);
      expect(confirmar, findsOneWidget);
      // Todavia no salio nada.
      expect(api.peticiones, isEmpty);
    });

    testWidgets('cancelar no envia y deja el formulario como estaba', (
      tester,
    ) async {
      await abrir(tester);
      await escribir(tester, precio, '210');
      await pedirGuardar(tester);

      await tester.tap(cancelar);
      await tester.pumpAndSettle();

      expect(dialogo, findsNothing);
      expect(api.peticiones, isEmpty);
      expect(textoDe(tester, precio), '210');
      expect(find.byType(PantallaFormulario), findsOneWidget);
      expect(editados, 0);
      // El boton sigue disponible para volver a intentarlo.
      expect(tester.widget<ElevatedButton>(botonGuardar).onPressed, isNotNull);
    });

    testWidgets('tocar fuera del dialogo cancela', (tester) async {
      await abrir(tester);
      await escribir(tester, precio, '210');
      await pedirGuardar(tester);

      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      expect(dialogo, findsNothing);
      expect(api.peticiones, isEmpty);
    });

    testWidgets('tras cancelar se puede guardar de nuevo', (tester) async {
      respondeExito();
      await abrir(tester);
      await escribir(tester, precio, '210');
      await pedirGuardar(tester);
      await tester.tap(cancelar);
      await tester.pumpAndSettle();

      await guardarYConfirmar(tester);

      expect(api.de('PATCH', rutaDe(producto)), hasLength(1));
      expect(editados, 1);
    });

    testWidgets('el aviso de revaluacion solo sale si cambia el costo', (
      tester,
    ) async {
      await abrir(tester);
      await escribir(tester, precio, '210');
      await escribir(tester, minimo, '20');

      await pedirGuardar(tester);

      expect(find.text(avisoCosto), findsNothing);
    });

    testWidgets('si cambia el costo se advierte que revalua el inventario', (
      tester,
    ) async {
      await abrir(tester);
      await escribir(tester, costo, '140');

      await pedirGuardar(tester);

      expect(
        find.descendant(of: dialogo, matching: find.text(textoConfirmacion)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialogo, matching: find.text(avisoCosto)),
        findsOneWidget,
      );
    });

    testWidgets('el dialogo resume que cambia, con antes y despues', (
      tester,
    ) async {
      await abrir(tester);
      await escribir(tester, descripcion, 'Otra descripcion');
      await escribir(tester, costo, '140');
      await escribir(tester, precio, '210');
      await escribir(tester, minimo, '12');

      await pedirGuardar(tester);

      expect(find.text('Descripción: se actualizará'), findsOneWidget);
      expect(
        find.text('Costo de referencia: de \$137.50 a \$140.00'),
        findsOneWidget,
      );
      expect(
        find.text('Precio de venta: de \$199.38 a \$210.00'),
        findsOneWidget,
      );
      expect(find.text('Stock mínimo: de 10 a 12'), findsOneWidget);
    });

    testWidgets('borrar la descripcion se anuncia como "se borrara"', (
      tester,
    ) async {
      await abrir(tester);
      await escribir(tester, descripcion, '');

      await pedirGuardar(tester);

      expect(find.text('Descripción: se borrará'), findsOneWidget);
    });

    testWidgets('un segundo toque mientras se cierra el dialogo no cierra el '
        'formulario ni duplica el envio', (tester) async {
      respondeExito();
      final pausa = _AdaptadorConPausa(api);
      ApiClient.instancia.adaptadorParaPruebas = pausa;
      await abrir(tester);
      await escribir(tester, precio, '210');
      await pedirGuardar(tester);

      await tester.tap(confirmar);
      // El dialogo se esta cerrando (animacion) y llega otro toque encima.
      await tester.pump(const Duration(milliseconds: 40));
      await tester.tap(confirmar, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 40));
      await esperarRed(tester);

      // El formulario sigue abierto esperando la respuesta: no se cerro de mas.
      expect(find.byType(PantallaFormulario), findsOneWidget);
      expect(editados, 0);
      expect(pausa.llegadas, 1);

      pausa.liberar();
      await esperarRed(tester);
      await tester.pumpAndSettle();

      expect(api.de('PATCH', rutaDe(producto)), hasLength(1));
      expect(editados, 1);
    });
  });

  group('desde el teclado', () {
    testWidgets('la tecla "listo" del ultimo campo pide la confirmacion', (
      tester,
    ) async {
      await abrir(tester);
      await escribir(tester, minimo, '12');

      await tester.showKeyboard(entradaDe(minimo));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      // Pide confirmar igual que con el boton: todavia no salio nada.
      expect(dialogo, findsOneWidget);
      expect(api.peticiones, isEmpty);
    });

    testWidgets('"listo" con un dato invalido valida y no abre nada', (
      tester,
    ) async {
      await abrir(tester);
      await escribir(tester, costo, '1.23456');

      await tester.showKeyboard(entradaDe(minimo));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(find.text('Máximo 4 decimales'), findsOneWidget);
      expect(dialogo, findsNothing);
      expect(api.peticiones, isEmpty);
    });
  });

  group('validacion en el cliente (no hay dialogo ni peticion)', () {
    testWidgets('costo y precio vacios piden el dato', (tester) async {
      await abrir(tester);
      await escribir(tester, costo, '');
      await escribir(tester, precio, '');

      await tester.ensureVisible(botonGuardar);
      await tester.pump();
      await tester.tap(botonGuardar);
      await tester.pumpAndSettle();

      expect(find.text('Ingrese el costo de referencia'), findsOneWidget);
      expect(find.text('Ingrese el precio de venta'), findsOneWidget);
      expect(dialogo, findsNothing);
      expect(api.peticiones, isEmpty);
    });

    testWidgets('mas de 4 decimales o 10 enteros en costo y precio', (
      tester,
    ) async {
      await abrir(tester);
      await escribir(tester, costo, '1.23456');
      await escribir(tester, precio, '12345678901');

      await tester.ensureVisible(botonGuardar);
      await tester.pump();
      await tester.tap(botonGuardar);
      await tester.pumpAndSettle();

      expect(find.text('Máximo 4 decimales'), findsOneWidget);
      expect(find.text('Máximo 10 dígitos enteros'), findsOneWidget);
      expect(api.peticiones, isEmpty);
    });

    testWidgets('stock minimo: 3 decimales y 9 enteros como maximo', (
      tester,
    ) async {
      await abrir(tester);
      await escribir(tester, minimo, '1.2345');
      await tester.pump();
      expect(find.text('Máximo 3 decimales'), findsOneWidget);

      await escribir(tester, minimo, '1234567890');
      await tester.pump();
      expect(find.text('Máximo 9 dígitos enteros'), findsOneWidget);
      expect(api.peticiones, isEmpty);
    });

    testWidgets('la descripcion no pasa de 2000 caracteres', (tester) async {
      await abrir(tester);
      await escribir(tester, descripcion, 'D' * 2001);

      await tester.ensureVisible(botonGuardar);
      await tester.pump();
      await tester.tap(botonGuardar);
      await tester.pumpAndSettle();

      expect(find.text('Máximo 2000 caracteres'), findsOneWidget);
      expect(api.peticiones, isEmpty);
    });

    testWidgets('no deja teclear el signo menos: nada negativo (CA2)', (
      tester,
    ) async {
      await abrir(tester);

      await escribir(tester, costo, '-5');
      await escribir(tester, precio, '-1.5');
      await escribir(tester, minimo, '-3');

      expect(textoDe(tester, costo), '5');
      expect(textoDe(tester, precio), '1.5');
      expect(textoDe(tester, minimo), '3');
    });

    testWidgets('un numero mal formado no pasa', (tester) async {
      await abrir(tester);
      await escribir(tester, costo, '1.2.3');

      await tester.ensureVisible(botonGuardar);
      await tester.pump();
      await tester.tap(botonGuardar);
      await tester.pumpAndSettle();

      expect(
        find.text('Ingrese un número válido (con punto decimal)'),
        findsOneWidget,
      );
      expect(api.peticiones, isEmpty);
    });
  });

  group('errores del servidor', () {
    testWidgets('422 con campo: criterio + causa y resalta ese campo', (
      tester,
    ) async {
      respondeError(422, {
        'detail': 'costo_referencia debe ser >= 0.',
        'campo': 'costo_referencia',
      });
      await abrir(tester);
      await escribir(tester, costo, '140');

      await guardarYConfirmar(tester);

      expect(
        find.text('$criterio\ncosto_referencia debe ser >= 0.'),
        findsOneWidget,
      );
      expect(resaltado(tester, costo), isTrue);
      expect(resaltado(tester, precio), isFalse);
      expect(resaltado(tester, minimo), isFalse);
      expect(resaltado(tester, descripcion), isFalse);
      // Sigue abierto, con lo que se habia escrito.
      expect(textoDe(tester, costo), '140');
      expect(editados, 0);
    });

    for (final (campo, etiqueta) in [
      ('descripcion', descripcion),
      ('precio_venta', precio),
      ('stock_minimo', minimo),
    ]) {
      testWidgets('un 422 con campo "$campo" resalta "$etiqueta"', (
        tester,
      ) async {
        respondeError(422, {'detail': 'Dato no valido.', 'campo': campo});
        await abrir(tester);
        await escribir(tester, precio, '210');

        await guardarYConfirmar(tester);

        expect(resaltado(tester, etiqueta), isTrue);
      });
    }

    testWidgets('editar el campo resaltado quita el resaltado y el mensaje', (
      tester,
    ) async {
      respondeError(422, {
        'detail': 'precio_venta debe ser >= 0.',
        'campo': 'precio_venta',
      });
      await abrir(tester);
      await escribir(tester, precio, '210');
      await guardarYConfirmar(tester);
      expect(resaltado(tester, precio), isTrue);

      await escribir(tester, costo, '140');
      await tester.pump();
      expect(resaltado(tester, precio), isTrue);

      await escribir(tester, precio, '220');
      await tester.pump();

      expect(resaltado(tester, precio), isFalse);
      expect(find.textContaining('precio_venta debe ser'), findsNothing);
    });

    testWidgets('un campo que el formulario no edita no resalta nada', (
      tester,
    ) async {
      respondeError(422, {
        'detail': 'SKU ya existe en este tenant.',
        'campo': 'sku',
      });
      await abrir(tester);
      await escribir(tester, precio, '210');

      await guardarYConfirmar(tester);

      expect(
        find.text('$criterio\nSKU ya existe en este tenant.'),
        findsOneWidget,
      );
      for (final etiqueta in [descripcion, costo, precio, minimo]) {
        expect(resaltado(tester, etiqueta), isFalse, reason: etiqueta);
      }
    });

    testWidgets('404: explica que el producto ya no existe', (tester) async {
      respondeError(404, {'detail': 'No encontrado'});
      await abrir(tester);
      await escribir(tester, precio, '210');

      await guardarYConfirmar(tester);

      expect(find.text('$criterio\nEl producto ya no existe.'), findsOneWidget);
      expect(find.textContaining('No encontrado'), findsNothing);
    });

    testWidgets('sin red: criterio + causa generica, sin la URL tecnica', (
      tester,
    ) async {
      api.en(
        'PATCH',
        rutaDe(producto),
        (_) => throw const SocketException('sin red'),
      );
      await abrir(tester);
      await escribir(tester, precio, '210');

      await guardarYConfirmar(tester);

      expect(
        find.text(
          '$criterio\nNo se pudo conectar con el servidor. Revise su '
          'conexión e intente de nuevo.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Destino'), findsNothing);
    });

    testWidgets('500: criterio + "intente de nuevo"', (tester) async {
      respondeError(500, {'detail': 'Traceback...'});
      await abrir(tester);
      await escribir(tester, precio, '210');

      await guardarYConfirmar(tester);

      expect(
        find.text('$criterio\nIntente de nuevo en unos minutos.'),
        findsOneWidget,
      );
    });

    testWidgets('403: explica que falta el permiso', (tester) async {
      respondeError(403, {
        'detail': 'No cuenta con permisos para esta operacion',
        'permiso_requerido': 'inventario:productos:editar',
      });
      await abrir(tester);
      await escribir(tester, precio, '210');

      await guardarYConfirmar(tester);

      expect(
        find.text('$criterio\nNo cuenta con permisos para esta operación.'),
        findsOneWidget,
      );
    });

    testWidgets('tras un fallo el formulario no gira y se puede reenviar', (
      tester,
    ) async {
      respondeError(500, {'detail': 'x'});
      await abrir(tester);
      await escribir(tester, precio, '210');
      await guardarYConfirmar(tester);

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.widget<ElevatedButton>(botonGuardar).onPressed, isNotNull);
      expect(tester.widget<TextFormField>(entradaDe(precio)).enabled, isTrue);

      respondeExito();
      await guardarYConfirmar(tester);

      expect(api.de('PATCH', rutaDe(producto)), hasLength(2));
      expect(editados, 1);
    });

    testWidgets(
      'un fallo inesperado (no de la API): solo el criterio y el formulario '
      'sigue usable',
      (tester) async {
        respondeError(401, {'detail': 'No autorizado o sesion expirada'});
        await abrir(tester);
        // Un 401 avisa al AuthProvider para cerrar la sesion; aqui ese aviso
        // truena, que es la manera de provocar un error que no es de la API.
        ApiClient.instancia.onSesionInvalida = () =>
            throw StateError('falla inesperada');
        addTearDown(() => ApiClient.instancia.onSesionInvalida = null);
        await escribir(tester, precio, '210');

        await guardarYConfirmar(tester);

        // Sin causa que explicar: el criterio tal cual, sin trazas tecnicas.
        expect(find.text(criterio), findsOneWidget);
        expect(find.textContaining('falla inesperada'), findsNothing);
        for (final etiqueta in [descripcion, costo, precio, minimo]) {
          expect(resaltado(tester, etiqueta), isFalse, reason: etiqueta);
        }
        // No se queda girando: boton disponible y campos editables.
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(
          tester.widget<ElevatedButton>(botonGuardar).onPressed,
          isNotNull,
        );
        expect(tester.widget<TextFormField>(entradaDe(precio)).enabled, isTrue);
        expect(editados, 0);
      },
    );
  });

  group('exito', () {
    testWidgets('avisa "Producto actualizado.", cierra y llama a onEditado', (
      tester,
    ) async {
      respondeExito();
      await abrir(tester);
      await escribir(tester, precio, '210');

      await guardarYConfirmar(tester);

      expect(find.text('Producto actualizado.'), findsOneWidget);
      expect(find.byType(PantallaFormulario), findsNothing);
      expect(editados, 1);
    });

    testWidgets('el aviso reemplaza a uno anterior que siga a la vista', (
      tester,
    ) async {
      respondeExito();
      await abrir(tester);
      // Un aviso de otra operacion que todavia esta en la cola del mensajero.
      ScaffoldMessenger.of(
        tester.element(find.byType(PantallaFormulario)),
      ).showSnackBar(const SnackBar(content: Text('Aviso anterior')));
      await tester.pump();
      await escribir(tester, precio, '210');

      await guardarYConfirmar(tester);

      // Sin esto el nuevo esperaria su turno detras del anterior.
      expect(find.text('Aviso anterior'), findsNothing);
      expect(find.text('Producto actualizado.'), findsOneWidget);
    });

    testWidgets('cerrar el formulario sin guardar no avisa ni llama nada', (
      tester,
    ) async {
      await abrir(tester);
      await escribir(tester, precio, '210');

      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();

      expect(find.byType(PantallaFormulario), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(editados, 0);
      expect(api.peticiones, isEmpty);
    });

    testWidgets('despues de editar se puede abrir otra vez la fila', (
      tester,
    ) async {
      respondeExito();
      await abrir(tester);
      await escribir(tester, precio, '210');
      await guardarYConfirmar(tester);

      await tester.tap(find.byType(AccionTile));
      await tester.pumpAndSettle();

      expect(find.byType(PantallaFormulario), findsOneWidget);
    });
  });

  group('dentro de la ficha real (abrirDetalleProducto)', () {
    /// Lo que devolvio la ficha al cerrarse (null mientras sigue abierta): es lo
    /// que lee el catalogo para saber si debe recargarse.
    bool? alCerrar;

    Future<void> abrirFicha(WidgetTester tester) async {
      alCerrar = null;
      tester.view.physicalSize = const Size(411, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: sesionConPermisos([
            Permisos.productosLeer,
            Permisos.productosEditar,
          ]),
          child: MaterialApp(
            home: Builder(
              builder: (contexto) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () async {
                      alCerrar = await abrirDetalleProducto(contexto, producto);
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
      await tester.pumpAndSettle();
    }

    testWidgets(
      'editar: avisa, cierra la ficha y el catalogo se entera (true)',
      (tester) async {
        respondeExito();
        await abrirFicha(tester);
        expect(find.text('Ficha del producto'), findsOneWidget);

        await tester.tap(find.byType(AccionTile));
        await tester.pumpAndSettle();
        await escribir(tester, precio, '210');
        await guardarYConfirmar(tester);

        // De vuelta en el catalogo, con el aviso a la vista.
        expect(find.text('Producto actualizado.'), findsOneWidget);
        expect(find.text('Ficha del producto'), findsNothing);
        expect(alCerrar, isTrue);
        expect(cuerpoEnviado(), {'precio_venta': '210'});
      },
    );

    testWidgets(
      'cerrar el formulario sin guardar deja la ficha abierta, sin aviso',
      (tester) async {
        await abrirFicha(tester);

        await tester.tap(find.byType(AccionTile));
        await tester.pumpAndSettle();
        await escribir(tester, precio, '210');
        await tester.tap(find.byType(CloseButton));
        await tester.pumpAndSettle();

        expect(find.text('Ficha del producto'), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
        expect(alCerrar, isNull);
        expect(api.peticiones, isEmpty);
      },
    );

    testWidgets('un error al guardar deja la ficha y el formulario abiertos', (
      tester,
    ) async {
      respondeError(500, {'detail': 'x'});
      await abrirFicha(tester);

      await tester.tap(find.byType(AccionTile));
      await tester.pumpAndSettle();
      await escribir(tester, precio, '210');
      await guardarYConfirmar(tester);

      expect(find.byType(PantallaFormulario), findsOneWidget);
      expect(
        find.text('$criterio\nIntente de nuevo en unos minutos.'),
        findsOneWidget,
      );
      expect(alCerrar, isNull);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('sin editar nada, volver de la ficha devuelve false', (
      tester,
    ) async {
      await abrirFicha(tester);

      await tester.tap(find.byTooltip('Volver'));
      await tester.pumpAndSettle();

      expect(find.text('Ficha del producto'), findsNothing);
      expect(alCerrar, isFalse);
    });
  });

  group('sin dobles envios', () {
    testWidgets('dos toques en "Guardar cambios": un dialogo y un PATCH', (
      tester,
    ) async {
      respondeExito();
      await abrir(tester);
      await escribir(tester, precio, '210');

      await tester.ensureVisible(botonGuardar);
      await tester.pump();
      await tester.tap(botonGuardar);
      // El Navigator absorbe los toques del cuadro en que abre una ruta: el
      // segundo toque no llega al boton.
      await tester.tap(botonGuardar, warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(dialogo, findsOneWidget);
      await aceptar(tester);

      expect(api.de('PATCH', rutaDe(producto)), hasLength(1));
    });

    testWidgets(
      'dos activaciones del lector de pantalla en el mismo cuadro piden la '
      'confirmacion una sola vez',
      (tester) async {
        final semantica = tester.ensureSemantics();
        respondeExito();
        await abrir(tester);
        await escribir(tester, precio, '210');
        await verHasta(tester, botonGuardar);

        // El lector de pantalla activa el boton por semantica, sin pasar por
        // el Navigator (que solo absorbe toques): la segunda activacion llega
        // antes de que el dialogo se vea.
        final boton = find.semantics.byLabel('Guardar cambios');
        tester.semantics.tap(boton);
        tester.semantics.tap(boton);
        await tester.pumpAndSettle();

        expect(dialogo, findsOneWidget);
        expect(api.peticiones, isEmpty);
        await aceptar(tester);
        expect(api.de('PATCH', rutaDe(producto)), hasLength(1));
        semantica.dispose();
      },
    );

    testWidgets(
      'mientras envia: boton con indicador, campos bloqueados y no se sale',
      (tester) async {
        respondeExito();
        final pausa = _AdaptadorConPausa(api);
        ApiClient.instancia.adaptadorParaPruebas = pausa;
        await abrir(tester);
        await escribir(tester, precio, '210');

        await pedirGuardar(tester);
        await tester.tap(confirmar);
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(
          tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
          isNull,
        );
        expect(
          tester.widget<TextFormField>(entradaDe(precio)).enabled,
          isFalse,
        );

        // Salir con la X no cierra mientras la peticion va en camino.
        await tester.tap(find.byType(CloseButton));
        await tester.pump();
        expect(find.byType(PantallaFormulario), findsOneWidget);

        pausa.liberar();
        await esperarRed(tester);
        await tester.pumpAndSettle();

        expect(find.byType(PantallaFormulario), findsNothing);
        expect(editados, 1);
        expect(api.de('PATCH', rutaDe(producto)), hasLength(1));
      },
    );
  });

  group('sinCerosDeRelleno (logica pura)', () {
    test('quita los ceros de la escala sin perder precision', () {
      expect(sinCerosDeRelleno('137.5000'), '137.5');
      expect(sinCerosDeRelleno('199.3800'), '199.38');
      expect(sinCerosDeRelleno('10.000'), '10');
      expect(sinCerosDeRelleno('100.000'), '100');
      expect(sinCerosDeRelleno('0.0010'), '0.001');
      expect(sinCerosDeRelleno('1234567.1200'), '1234567.12');
      expect(sinCerosDeRelleno('137.5125'), '137.5125');
    });

    test('el cero, en cualquier forma, es "0"', () {
      expect(sinCerosDeRelleno('0.0000'), '0');
      expect(sinCerosDeRelleno('0.000'), '0');
      expect(sinCerosDeRelleno('0E-7'), '0');
      expect(sinCerosDeRelleno('0'), '0');
      expect(sinCerosDeRelleno('-0.00'), '0');
    });

    test('lo que no cambia, no cambia', () {
      expect(sinCerosDeRelleno('50'), '50');
      expect(sinCerosDeRelleno('7.25'), '7.25');
      expect(sinCerosDeRelleno('1000'), '1000');
    });

    test('un texto que no es numero se devuelve recortado', () {
      expect(sinCerosDeRelleno(''), '');
      expect(sinCerosDeRelleno(' abc '), 'abc');
    });
  });

  group('cambiosDeProducto (logica pura)', () {
    Map<String, dynamic> cambios({
      Producto actual = producto,
      String desc = 'Producto de ejemplo 1',
      String c = '137.5',
      String p = '199.38',
      String m = '10',
    }) => cambiosDeProducto(
      actual,
      descripcion: desc,
      costoReferencia: c,
      precioVenta: p,
      stockMinimo: m,
    );

    test('lo mismo que hay no es un cambio', () {
      expect(cambios(), isEmpty);
    });

    test('compara como numeros, no como texto', () {
      expect(cambios(c: '137.50', p: '199.380', m: '10.000'), isEmpty);
      expect(cambios(c: '0137.5', m: '010'), isEmpty);
    });

    test('un cambio minimo de escala SI cuenta (137.5001)', () {
      expect(cambios(c: '137.5001'), {'costo_referencia': '137.5001'});
    });

    test('solo incluye los campos que cambian', () {
      expect(cambios(p: '210'), {'precio_venta': '210'});
      expect(cambios(m: '0'), {'stock_minimo': '0'});
      expect(cambios(desc: 'Otra'), {'descripcion': 'Otra'});
    });

    test('la descripcion vacia es null (borrar) y recorta espacios', () {
      expect(cambios(desc: ''), {'descripcion': null});
      expect(cambios(desc: '   '), {'descripcion': null});
      expect(cambios(desc: '  Otra  '), {'descripcion': 'Otra'});
    });

    test('el stock minimo vacio vale cero', () {
      expect(cambios(m: ''), {'stock_minimo': '0'});
      expect(cambios(actual: sinStock(), m: ''), isEmpty);
    });

    test('un producto sin descripcion no cambia con texto en blanco', () {
      expect(
        cambios(actual: sinDescripcion, desc: '  ', c: '11', p: '160', m: '5'),
        isEmpty,
      );
    });

    test('lo no numerico se ignora (ya lo rechazo el validador)', () {
      expect(cambios(c: 'abc'), isEmpty);
    });
  });

  group('resumenDeCambios (logica pura)', () {
    test('una linea por campo, en el orden del formulario', () {
      final lineas = resumenDeCambios(producto, {
        'descripcion': 'Nueva',
        'costo_referencia': '140',
        'precio_venta': '210.5',
        'stock_minimo': '12',
      });

      expect(lineas, [
        'Descripción: se actualizará',
        'Costo de referencia: de \$137.50 a \$140.00',
        'Precio de venta: de \$199.38 a \$210.50',
        'Stock mínimo: de 10 a 12',
      ]);
    });

    test('borrar la descripcion', () {
      expect(resumenDeCambios(producto, {'descripcion': null}), [
        'Descripción: se borrará',
      ]);
    });

    test('un importe con mas de dos decimales se muestra completo', () {
      expect(resumenDeCambios(producto, {'costo_referencia': '137.5125'}), [
        'Costo de referencia: de \$137.50 a \$137.5125',
      ]);
    });

    test('importes grandes agrupan miles y el minimo conserva decimales', () {
      const caro = Producto(
        id: 'x',
        sku: 'X',
        nombre: 'X',
        costoReferencia: '1500.0000',
        precioVenta: '2500.0000',
        stockMinimo: '2.500',
        activo: true,
      );

      expect(
        resumenDeCambios(caro, {
          'precio_venta': '12345.5',
          'stock_minimo': '3.25',
        }),
        [
          'Precio de venta: de \$2,500.00 a \$12,345.50',
          'Stock mínimo: de 2.5 a 3.25',
        ],
      );
    });

    test('sin cambios no hay lineas', () {
      expect(resumenDeCambios(producto, {}), isEmpty);
    });
  });
}

/// Un producto con stock minimo cero (para probar "vacio = 0").
Producto sinStock() => const Producto(
  id: 'z',
  sku: 'Z',
  nombre: 'Z',
  descripcion: 'Producto de ejemplo 1',
  costoReferencia: '137.5000',
  precioVenta: '199.3800',
  stockMinimo: '0.000',
  activo: true,
);

/// Retiene la respuesta del backend simulado hasta que la prueba la libera:
/// asi se puede mirar el formulario "enviando". Cuenta cuantas peticiones
/// llegaron.
class _AdaptadorConPausa implements HttpClientAdapter {
  _AdaptadorConPausa(this._interno);

  final ApiFalsa _interno;
  final _liberada = Completer<void>();

  /// Peticiones que llegaron al adaptador (aunque aun no respondan).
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
    llegadas++;
    await _liberada.future;
    return _interno.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}
