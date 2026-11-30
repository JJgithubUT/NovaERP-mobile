import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novaerpmobile/core/auth/permisos.dart';
import 'package:novaerpmobile/core/config/api_constants.dart';
import 'package:novaerpmobile/core/network/api_client.dart';
import 'package:novaerpmobile/core/utils/decimal.dart';
import 'package:novaerpmobile/core/widgets/campo_formulario.dart';
import 'package:novaerpmobile/models/inventario.dart';
import 'package:novaerpmobile/screens/inventory/forms/movimiento_form.dart';
import 'package:novaerpmobile/screens/inventory/widgets/pantalla_formulario.dart';
import 'package:novaerpmobile/screens/inventory/widgets/selectores.dart';
import 'package:provider/provider.dart';

import 'ayuda/api_falsa.dart';

/// Adaptador que retiene las consultas de existencias (stock-disponible) mientras
/// [retener] sea true y deja pasar todo lo demas: permite ver el formulario "a
/// mitad de carga" sin depender de los tiempos de la red.
class _AdaptadorRetenido implements HttpClientAdapter {
  _AdaptadorRetenido(this._interno);

  final ApiFalsa _interno;
  bool retener = false;
  final liberar = Completer<void>();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (retener && options.uri.path == ApiConstants.stockDisponible) {
      await liberar.future;
    }
    return _interno.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}

/// HU62: formulario de movimiento de inventario (entrada o salida manual).
///
/// Todo contra el backend simulado de `ayuda/api_falsa.dart`. Las filas son las
/// reales de la base de desarrollo (backend.md 6.1, 6.2, 6.3 y 6.6).
void main() {
  late ApiFalsa api;
  bool? resultado;

  setUp(() {
    api = ApiFalsa.instalar();
    resultado = null;
  });
  tearDown(ApiFalsa.restaurar);

  const idProducto = 'f4cf36a5-450f-431a-af6e-68764fcf6e45';
  const idAlmacen = 'd84fce85-c36a-4554-862b-f1e0d38117e7';
  const criterio = 'No fue posible registrar el movimiento de inventario.';

  const permisosCompletos = [
    Permisos.movimientosCrear,
    Permisos.productosLeer,
    Permisos.almacenesLeer,
    Permisos.stockLeer,
  ];

  /// Producto EJ-001 de la base de desarrollo.
  const producto = {
    'id': idProducto,
    'sku': 'EJ-001',
    'nombre': 'Bomba centrífuga 1/2 HP',
    'descripcion': 'Producto de ejemplo 1',
    'costo_referencia': '137.5000',
    'precio_venta': '199.3800',
    'stock_minimo': '10.000',
    'activo': true,
  };

  const almacen = {
    'id': idAlmacen,
    'nombre': 'Almacén Ejemplo Sur',
    'ubicacion': 'Monterrey, N.L.',
    'activo': true,
  };

  /// Fila de v_stock_disponible del par EJ-001 / Almacen Ejemplo Sur.
  Map<String, dynamic> stock(String cantidad, {String reservado = '0.000'}) {
    final disponible = Decimal.parse(cantidad) - Decimal.parse(reservado);
    return {
      'sku': 'EJ-001',
      'producto': 'Bomba centrífuga 1/2 HP',
      'almacen': 'Almacén Ejemplo Sur',
      'cantidad': cantidad,
      'reservado': reservado,
      'disponible': disponible.toStringAsFixed(3),
    };
  }

  /// Declara el catalogo y la existencia del par.
  void catalogoConExistencia(String cantidad, {String reservado = '0.000'}) {
    api.responde('GET', ApiConstants.productos, ApiFalsa.pagina([producto]));
    api.responde('GET', ApiConstants.almacenes, ApiFalsa.pagina([almacen]));
    api.responde(
      'GET',
      ApiConstants.stockDisponible,
      ApiFalsa.pagina([stock(cantidad, reservado: reservado)]),
    );
  }

  /// Respuesta 201 del backend (la escala es la que se envio).
  Map<String, dynamic> creado(String tipo, String cantidad) => {
    'id': 275,
    'producto_id': idProducto,
    'almacen_id': idAlmacen,
    'tipo': tipo,
    'cantidad': cantidad,
    'costo_unitario': null,
    'referencia_tipo': 'manual',
    'referencia_id': null,
    'ocurrido_en': '2026-11-23T06:16:49.614664+00:00',
  };

  /// Abre el formulario con la sesion dada. Por defecto la pantalla es alta
  /// (411 x 1800): las pruebas usan la fuente de prueba, que ocupa el doble que
  /// la real, y una lista que no cabe solo construye lo cercano a la pantalla
  /// (el boton quedaria sin construir). Las pruebas del comportamiento en un
  /// telefono de verdad piden `alto: 800`.
  Future<void> abrir(
    WidgetTester tester, {
    Iterable<String> permisos = permisosCompletos,
    double alto = 1800,
    double escalaTexto = 1.0,
  }) async {
    tester.view.physicalSize = Size(411, alto);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: sesionConPermisos(permisos),
        child: MaterialApp(
          builder: (contexto, hijo) => MediaQuery(
            data: MediaQuery.of(
              contexto,
            ).copyWith(textScaler: TextScaler.linear(escalaTexto)),
            child: hijo!,
          ),
          home: Builder(
            builder: (contexto) => Scaffold(
              body: TextButton(
                onPressed: () async =>
                    resultado = await abrirMovimiento(contexto),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  /// Abre la hoja de un selector, elige la fila con [texto] y espera a que
  /// cierre. Deja en curso la consulta de la tarjeta (si ya hay par).
  Future<void> elegirEnHoja(
    WidgetTester tester, {
    required String marcador,
    required String texto,
  }) async {
    await tester.tap(find.text(marcador));
    await tester.pump(const Duration(milliseconds: 400));
    await esperarRed(tester);
    await tester.tap(find.text(texto).last);
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// Elige producto y almacen y espera la existencia.
  Future<void> elegirParCompleto(WidgetTester tester) async {
    await elegirEnHoja(
      tester,
      marcador: 'Elegir producto',
      texto: 'Bomba centrífuga 1/2 HP',
    );
    await elegirEnHoja(
      tester,
      marcador: 'Elegir almacén',
      texto: 'Almacén Ejemplo Sur',
    );
    await esperarRed(tester);
  }

  Finder campoTexto(int indice) => find.byType(TextFormField).at(indice);
  Finder campoCantidad() => campoTexto(0);
  Finder campoCosto() => campoTexto(1);

  Future<void> escribir(WidgetTester tester, Finder campo, String texto) async {
    await tester.enterText(campo, texto);
    await tester.pump();
  }

  Future<void> pulsar(WidgetTester tester, String etiqueta) async {
    final boton = find.text(etiqueta);
    await tester.ensureVisible(boton);
    await tester.pump();
    await tester.tap(boton);
    await tester.pump();
  }

  /// Desplaza el formulario hasta que [objetivo] exista y se vea (el boton de
  /// la base vive en una lista que solo construye lo cercano a la pantalla).
  Future<void> alcanzar(WidgetTester tester, Finder objetivo) async {
    await tester.scrollUntilVisible(
      objetivo,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
  }

  CampoSeleccion selector(WidgetTester tester, int indice) =>
      tester.widget<CampoSeleccion>(find.byType(CampoSeleccion).at(indice));

  CampoFormulario campo(WidgetTester tester, int indice) =>
      tester.widget<CampoFormulario>(find.byType(CampoFormulario).at(indice));

  ElevatedButton botonDeEnvio(WidgetTester tester) =>
      tester.widget<ElevatedButton>(find.byType(ElevatedButton));

  // -------------------------------------------------------------- pantalla

  group('pantalla inicial', () {
    testWidgets('muestra los campos del criterio y las notas informativas', (
      tester,
    ) async {
      await abrir(tester);

      expect(find.text('Registrar movimiento'), findsOneWidget);
      expect(find.text('Tipo de movimiento'), findsOneWidget);
      expect(find.text('Entrada'), findsOneWidget);
      expect(find.text('Salida'), findsOneWidget);
      expect(find.text('Producto'), findsOneWidget);
      expect(find.text('Elegir producto'), findsOneWidget);
      expect(find.text('Almacén'), findsOneWidget);
      expect(find.text('Elegir almacén'), findsOneWidget);
      expect(find.text('Cantidad'), findsOneWidget);
      expect(find.text('Costo unitario (opcional)'), findsOneWidget);
      // CA4: documento de origen. El servidor lo fija; solo se informa.
      expect(find.text('Documento de origen: Manual'), findsOneWidget);
      // CA3: append-only.
      expect(find.textContaining('no se edita ni se elimina'), findsOneWidget);
      expect(find.text('Registrar entrada'), findsOneWidget);
    });

    testWidgets('el costo no promete usar el del producto', (tester) async {
      await abrir(tester);

      // Defecto de la app terminada: decia "Se usa el costo del producto si se
      // deja vacio", y el backend guarda NULL.
      expect(
        find.text(
          'Opcional. Es informativo: no cambia el costo de referencia del '
          'producto.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Se usa el costo'), findsNothing);
    });

    testWidgets('empieza en Entrada y el boton dice lo que va a hacer', (
      tester,
    ) async {
      await abrir(tester);

      final segmentos = tester.widget<SegmentedButton<String>>(
        find.byType(SegmentedButton<String>),
      );
      expect(segmentos.selected, {'entrada'});

      await tester.tap(find.text('Salida'));
      await tester.pump();

      expect(find.text('Registrar salida'), findsOneWidget);
      expect(find.text('Registrar entrada'), findsNothing);
    });

    testWidgets('sin producto y almacen no consulta existencias', (
      tester,
    ) async {
      catalogoConExistencia('35.000');
      await abrir(tester);
      await esperarRed(tester);

      expect(api.de('GET', ApiConstants.stockDisponible), isEmpty);
      expect(find.textContaining('Físico'), findsNothing);
    });
  });

  // ----------------------------------------------------------- selectores

  group('selectores y existencia', () {
    testWidgets('solo ofrece productos y almacenes activos', (tester) async {
      catalogoConExistencia('35.000');
      await abrir(tester);
      await elegirParCompleto(tester);

      expect(
        api.de('GET', ApiConstants.productos).last.query['activo'],
        'true',
      );
      expect(
        api.de('GET', ApiConstants.almacenes).last.query['activo'],
        'true',
      );
      // La eleccion queda en los campos, con el SKU y la ubicacion.
      expect(find.text('Bomba centrífuga 1/2 HP'), findsOneWidget);
      expect(find.text('EJ-001'), findsOneWidget);
      expect(find.text('Almacén Ejemplo Sur'), findsOneWidget);
      expect(find.text('Monterrey, N.L.'), findsOneWidget);
    });

    testWidgets('al elegir el par muestra fisico y disponible del par', (
      tester,
    ) async {
      catalogoConExistencia('35.000', reservado: '5.000');
      await abrir(tester);
      await elegirParCompleto(tester);

      expect(find.text('Existencia actual en el almacén'), findsOneWidget);
      expect(find.text('Físico 35 · Disponible 30'), findsOneWidget);
      final consulta = api.de('GET', ApiConstants.stockDisponible).single;
      expect(consulta.query['producto_id'], idProducto);
      expect(consulta.query['almacen_id'], idAlmacen);
    });

    testWidgets(
      'el saldo resultante cambia en vivo con la cantidad y el tipo',
      (tester) async {
        catalogoConExistencia('35.000');
        await abrir(tester);
        await elegirParCompleto(tester);

        // Sin cantidad valida no hay saldo.
        expect(find.textContaining('Saldo resultante'), findsNothing);

        await escribir(tester, campoCantidad(), '5');
        expect(find.text('Saldo resultante: 40'), findsOneWidget);

        await escribir(tester, campoCantidad(), '12.5');
        expect(find.text('Saldo resultante: 47.5'), findsOneWidget);

        await tester.tap(find.text('Salida'));
        await tester.pump();
        expect(find.text('Saldo resultante: 22.5'), findsOneWidget);

        // Una cantidad que no es valida quita el saldo.
        await escribir(tester, campoCantidad(), '0');
        expect(find.textContaining('Saldo resultante'), findsNothing);
      },
    );

    testWidgets('no vuelve a consultar al teclear la cantidad', (tester) async {
      catalogoConExistencia('35.000');
      await abrir(tester);
      await elegirParCompleto(tester);

      await escribir(tester, campoCantidad(), '1');
      await escribir(tester, campoCantidad(), '12');
      await esperarRed(tester);

      expect(api.de('GET', ApiConstants.stockDisponible), hasLength(1));
    });

    testWidgets('un par sin movimientos se explica y no impide la entrada', (
      tester,
    ) async {
      api.responde('GET', ApiConstants.productos, ApiFalsa.pagina([producto]));
      api.responde('GET', ApiConstants.almacenes, ApiFalsa.pagina([almacen]));
      api.responde('GET', ApiConstants.stockDisponible, ApiFalsa.pagina([]));
      api.responde(
        'POST',
        ApiConstants.movimientos,
        creado('entrada', '4'),
        estado: 201,
      );
      await abrir(tester);
      await elegirParCompleto(tester);

      expect(
        find.textContaining('nunca ha tenido movimientos'),
        findsOneWidget,
      );
      await escribir(tester, campoCantidad(), '4');
      expect(find.text('Saldo resultante: 4'), findsOneWidget);

      await pulsar(tester, 'Registrar entrada');
      await esperarRed(tester);
      await tester.pumpAndSettle();

      expect(resultado, isTrue);
    });
  });

  // ------------------------------------------------------------ validacion

  group('validacion en el cliente', () {
    testWidgets(
      'sin elegir nada pide producto, almacen y cantidad sin enviar',
      (tester) async {
        await abrir(tester);

        await pulsar(tester, 'Registrar entrada');
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.text('Elija un producto.'), findsOneWidget);
        expect(find.text('Elija un almacén.'), findsOneWidget);
        expect(find.text('Ingrese la cantidad'), findsOneWidget);
        // Los campos faltantes quedan resaltados.
        expect(selector(tester, 0).resaltado, isTrue);
        expect(selector(tester, 1).resaltado, isTrue);
        expect(api.de('POST', ApiConstants.movimientos), isEmpty);
        expect(resultado, isNull);
      },
    );

    testWidgets('al elegir lo que faltaba se quita su aviso', (tester) async {
      catalogoConExistencia('35.000');
      await abrir(tester);
      await pulsar(tester, 'Registrar entrada');
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Elija un producto.'), findsOneWidget);

      await elegirEnHoja(
        tester,
        marcador: 'Elegir producto',
        texto: 'Bomba centrífuga 1/2 HP',
      );

      expect(find.text('Elija un producto.'), findsNothing);
      expect(find.text('Elija un almacén.'), findsOneWidget);
    });

    testWidgets(
      'la cantidad debe ser un numero mayor que cero con 3 decimales',
      (tester) async {
        await abrir(tester);

        await escribir(tester, campoCantidad(), '0');
        expect(find.text('Debe ser mayor que cero'), findsOneWidget);

        await escribir(tester, campoCantidad(), '1.2345');
        expect(find.text('Máximo 3 decimales'), findsOneWidget);

        await escribir(tester, campoCantidad(), '1234567890');
        expect(find.text('Máximo 9 dígitos enteros'), findsOneWidget);

        await escribir(tester, campoCantidad(), '1.5');
        expect(find.textContaining('Máximo'), findsNothing);
        expect(find.text('Debe ser mayor que cero'), findsNothing);
      },
    );

    testWidgets('la coma decimal se cambia por punto y no se admiten letras', (
      tester,
    ) async {
      await abrir(tester);

      await escribir(tester, campoCantidad(), '2,5');
      expect(
        tester.widget<TextFormField>(campoCantidad()).controller!.text,
        '2.5',
      );

      await escribir(tester, campoCantidad(), '3abc');
      expect(
        tester.widget<TextFormField>(campoCantidad()).controller!.text,
        '3',
      );
    });

    testWidgets('el costo es opcional pero no puede tener mas de 4 decimales', (
      tester,
    ) async {
      await abrir(tester);

      await escribir(tester, campoCosto(), '1.23456');
      expect(find.text('Máximo 4 decimales'), findsOneWidget);

      await escribir(tester, campoCosto(), '');
      expect(find.text('Máximo 4 decimales'), findsNothing);

      // Cero es un costo valido (el criterio pide >= 0).
      await escribir(tester, campoCosto(), '0');
      expect(find.text('Máximo 4 decimales'), findsNothing);
      expect(find.text('Debe ser mayor que cero'), findsNothing);
    });

    testWidgets('el costo no admite el signo menos', (tester) async {
      await abrir(tester);

      await escribir(tester, campoCosto(), '-5');

      expect(tester.widget<TextFormField>(campoCosto()).controller!.text, '5');
    });
  });

  // ------------------------------------------------------- salida sin stock

  group('salida mayor que la existencia', () {
    testWidgets('el cliente la rechaza con el texto del criterio y sin POST', (
      tester,
    ) async {
      catalogoConExistencia('35.000');
      await abrir(tester);
      await elegirParCompleto(tester);
      await tester.tap(find.text('Salida'));
      await tester.pump();

      await escribir(tester, campoCantidad(), '36');
      expect(
        find.text('La salida supera la existencia actual (35).'),
        findsOneWidget,
      );

      await pulsar(tester, 'Registrar salida');
      await tester.pump(const Duration(milliseconds: 400));

      expect(api.de('POST', ApiConstants.movimientos), isEmpty);
      expect(resultado, isNull);
      expect(find.byType(PantallaFormulario), findsOneWidget);
    });

    testWidgets('al elegir otro producto la existencia vieja deja de bloquear '
        'mientras llega la nueva', (tester) async {
      catalogoConExistencia('35.000');
      final otro = {
        ...producto,
        'id': 'otro-id',
        'sku': 'EJ-002',
        'nombre': 'Otra bomba',
      };
      api.responde(
        'GET',
        ApiConstants.productos,
        ApiFalsa.pagina([producto, otro]),
      );
      await abrir(tester);
      await elegirParCompleto(tester);
      await tester.tap(find.text('Salida'));
      await tester.pump();
      await escribir(tester, campoCantidad(), '50');
      expect(find.textContaining('supera la existencia'), findsOneWidget);

      // De aqui en adelante la consulta de existencias queda en espera.
      final retenido = _AdaptadorRetenido(api)..retener = true;
      ApiClient.instancia.adaptadorParaPruebas = retenido;
      await elegirEnHoja(
        tester,
        marcador: 'Bomba centrífuga 1/2 HP',
        texto: 'Otra bomba',
      );
      // El texto de error de un campo se desvanece en 200 ms.
      await tester.pump(const Duration(milliseconds: 300));

      // La existencia del producto anterior ya no se usa y la nueva todavia no
      // llega: no hay nada con que bloquear.
      expect(find.textContaining('Consultando existencia'), findsOneWidget);
      expect(find.textContaining('supera la existencia'), findsNothing);

      // Al llegar la existencia del producto nuevo la validacion vuelve.
      retenido.liberar.complete();
      await esperarRed(tester);
      expect(
        find.text('La salida supera la existencia actual (35).'),
        findsOneWidget,
      );
    });

    testWidgets('el aviso de la cantidad puede ocupar varias lineas (no se '
        'corta con puntos suspensivos)', (tester) async {
      catalogoConExistencia('35.000');
      await abrir(tester);
      await elegirParCompleto(tester);
      await tester.tap(find.text('Salida'));
      await tester.pump();
      await escribir(tester, campoCantidad(), '36');

      // Con una sola linea, en un telefono de 360 dp el numero del final se
      // perderia.
      final aviso = tester.widget<Text>(
        find.text('La salida supera la existencia actual (35).'),
      );
      expect(aviso.maxLines, 3);
    });

    testWidgets('sacar exactamente lo que hay si se permite', (tester) async {
      catalogoConExistencia('35.000');
      api.responde(
        'POST',
        ApiConstants.movimientos,
        creado('salida', '35'),
        estado: 201,
      );
      await abrir(tester);
      await elegirParCompleto(tester);
      await tester.tap(find.text('Salida'));
      await tester.pump();

      await escribir(tester, campoCantidad(), '35');

      expect(find.textContaining('supera la existencia'), findsNothing);
      expect(find.text('Saldo resultante: 0'), findsOneWidget);
      await pulsar(tester, 'Registrar salida');
      await esperarRed(tester);
      await tester.pumpAndSettle();

      expect(api.de('POST', ApiConstants.movimientos), hasLength(1));
      expect(resultado, isTrue);
    });

    testWidgets('la misma cantidad en una entrada no es un error', (
      tester,
    ) async {
      catalogoConExistencia('35.000');
      await abrir(tester);
      await elegirParCompleto(tester);

      await escribir(tester, campoCantidad(), '50');

      expect(find.textContaining('supera la existencia'), findsNothing);
    });

    testWidgets('cambiar de Salida a Entrada quita el error de la cantidad', (
      tester,
    ) async {
      catalogoConExistencia('35.000');
      await abrir(tester);
      await elegirParCompleto(tester);
      await tester.tap(find.text('Salida'));
      await tester.pump();
      await escribir(tester, campoCantidad(), '50');
      expect(find.textContaining('supera la existencia'), findsOneWidget);

      await tester.tap(find.text('Entrada'));
      await tester.pump();

      expect(find.textContaining('supera la existencia'), findsNothing);
    });

    testWidgets('compara con lo FISICO: puede sacar mercancia reservada', (
      tester,
    ) async {
      // El backend valida contra `cantidad`, no contra `disponible`: el
      // formulario no debe ser mas estricto que el servidor en un movimiento.
      catalogoConExistencia('35.000', reservado: '10.000');
      await abrir(tester);
      await elegirParCompleto(tester);
      await tester.tap(find.text('Salida'));
      await tester.pump();

      await escribir(tester, campoCantidad(), '30');

      expect(find.text('Físico 35 · Disponible 25'), findsOneWidget);
      expect(find.textContaining('supera la existencia'), findsNothing);
    });

    testWidgets('si la existencia llega despues de la cantidad tambien avisa', (
      tester,
    ) async {
      catalogoConExistencia('35.000');
      await abrir(tester);
      await tester.tap(find.text('Salida'));
      await tester.pump();
      await elegirEnHoja(
        tester,
        marcador: 'Elegir producto',
        texto: 'Bomba centrífuga 1/2 HP',
      );
      await escribir(tester, campoCantidad(), '99');
      expect(find.textContaining('supera la existencia'), findsNothing);

      await elegirEnHoja(
        tester,
        marcador: 'Elegir almacén',
        texto: 'Almacén Ejemplo Sur',
      );
      await esperarRed(tester);

      expect(
        find.text('La salida supera la existencia actual (35).'),
        findsOneWidget,
      );
    });

    testWidgets('cambiar de producto descarta la existencia anterior', (
      tester,
    ) async {
      catalogoConExistencia('35.000');
      final otro = {
        ...producto,
        'id': 'otro-id',
        'sku': 'EJ-002',
        'nombre': 'B',
      };
      api.responde(
        'GET',
        ApiConstants.productos,
        ApiFalsa.pagina([producto, otro]),
      );
      // El segundo producto nunca se ha movido en ese almacen.
      api.en('GET', ApiConstants.stockDisponible, (p) {
        final fila = p.query['producto_id'] == idProducto
            ? [stock('35.000')]
            : <Map<String, dynamic>>[];
        return Respuesta(200, ApiFalsa.pagina(fila));
      });
      await abrir(tester);
      await elegirParCompleto(tester);
      await tester.tap(find.text('Salida'));
      await tester.pump();
      await escribir(tester, campoCantidad(), '50');
      expect(find.textContaining('supera la existencia'), findsOneWidget);

      await elegirEnHoja(
        tester,
        marcador: 'Bomba centrífuga 1/2 HP',
        texto: 'B',
      );
      await esperarRed(tester);
      await tester.pump(const Duration(milliseconds: 500));

      // Del producto nuevo no se conoce existencia: ya no se bloquea en el
      // cliente (decide el servidor).
      expect(find.textContaining('supera la existencia'), findsNothing);
      expect(
        find.textContaining('nunca ha tenido movimientos'),
        findsOneWidget,
      );
    });
  });

  // ------------------------------------------------------------------ envio

  group('envio', () {
    testWidgets('una entrada manda el cuerpo exacto y cierra con true', (
      tester,
    ) async {
      catalogoConExistencia('35.000');
      api.responde(
        'POST',
        ApiConstants.movimientos,
        creado('entrada', '5'),
        estado: 201,
      );
      await abrir(tester);
      await elegirParCompleto(tester);
      await escribir(tester, campoCantidad(), '5');

      await pulsar(tester, 'Registrar entrada');
      await esperarRed(tester);
      await tester.pumpAndSettle();

      final envios = api.de('POST', ApiConstants.movimientos);
      expect(envios, hasLength(1));
      // El costo vacio NO se envia (se guarda NULL).
      expect(envios.single.cuerpo, {
        'tipo': 'entrada',
        'producto_id': idProducto,
        'almacen_id': idAlmacen,
        'cantidad': '5',
      });
      expect(resultado, isTrue);
      expect(find.byType(PantallaFormulario), findsNothing);
    });

    testWidgets(
      'una salida con costo manda tipo salida y el costo como texto',
      (tester) async {
        catalogoConExistencia('35.000');
        api.responde(
          'POST',
          ApiConstants.movimientos,
          creado('salida', '2.5'),
          estado: 201,
        );
        await abrir(tester);
        await elegirParCompleto(tester);
        await tester.tap(find.text('Salida'));
        await tester.pump();
        await escribir(tester, campoCantidad(), ' 2.5 ');
        await escribir(tester, campoCosto(), '137.5');

        await pulsar(tester, 'Registrar salida');
        await esperarRed(tester);
        await tester.pumpAndSettle();

        expect(api.de('POST', ApiConstants.movimientos).single.cuerpo, {
          'tipo': 'salida',
          'producto_id': idProducto,
          'almacen_id': idAlmacen,
          'cantidad': '2.5',
          'costo_unitario': '137.5',
        });
        expect(resultado, isTrue);
      },
    );

    testWidgets('un costo de cero SI se envia (es un costo valido)', (
      tester,
    ) async {
      catalogoConExistencia('35.000');
      api.responde(
        'POST',
        ApiConstants.movimientos,
        creado('entrada', '1'),
        estado: 201,
      );
      await abrir(tester);
      await elegirParCompleto(tester);
      await escribir(tester, campoCantidad(), '1');
      await escribir(tester, campoCosto(), '0');

      await pulsar(tester, 'Registrar entrada');
      await esperarRed(tester);
      await tester.pumpAndSettle();

      expect(
        api.de('POST', ApiConstants.movimientos).single.cuerpo,
        containsPair('costo_unitario', '0'),
      );
    });

    testWidgets('un doble toque rapido envia un solo movimiento', (
      tester,
    ) async {
      catalogoConExistencia('35.000');
      api.responde(
        'POST',
        ApiConstants.movimientos,
        creado('entrada', '5'),
        estado: 201,
      );
      await abrir(tester);
      await elegirParCompleto(tester);
      await escribir(tester, campoCantidad(), '5');

      final boton = find.text('Registrar entrada');
      await tester.ensureVisible(boton);
      await tester.pump();
      // Dos toques antes de que se pinte el siguiente cuadro: el backend no
      // deduplica, asi que el segundo no debe salir.
      await tester.tap(boton);
      await tester.tap(boton);
      await tester.pump();
      await esperarRed(tester);
      await tester.pumpAndSettle();

      expect(api.de('POST', ApiConstants.movimientos), hasLength(1));
      expect(resultado, isTrue);
    });

    testWidgets('mientras envia el boton gira, se bloquea y no deja cerrar', (
      tester,
    ) async {
      catalogoConExistencia('35.000');
      api.responde(
        'POST',
        ApiConstants.movimientos,
        creado('entrada', '5'),
        estado: 201,
      );
      await abrir(tester);
      await elegirParCompleto(tester);
      await escribir(tester, campoCantidad(), '5');

      await pulsar(tester, 'Registrar entrada');

      // En curso: indicador, boton sin accion y campos bloqueados.
      expect(botonDeEnvio(tester).onPressed, isNull);
      expect(
        find.descendant(
          of: find.byType(ElevatedButton),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      expect(selector(tester, 0).onTap, isNull);
      expect(selector(tester, 1).onTap, isNull);
      expect(campo(tester, 0).habilitado, isFalse);

      // Cerrar a medio envio dejaria el movimiento hecho sin avisar a la
      // pantalla base: la ruta no se cierra.
      await tester.tap(find.byType(CloseButton));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(PantallaFormulario), findsOneWidget);

      await esperarRed(tester);
      await tester.pumpAndSettle();
      expect(resultado, isTrue);
      expect(find.byType(PantallaFormulario), findsNothing);
    });

    testWidgets('sin envio en curso el formulario se puede cerrar con la X', (
      tester,
    ) async {
      await abrir(tester);

      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();

      expect(find.byType(PantallaFormulario), findsNothing);
      expect(resultado, isFalse);
    });
  });

  // ----------------------------------------------------- errores del servidor

  group('errores del servidor', () {
    /// Llena un formulario valido de entrada de 5 unidades.
    Future<void> capturaValida(
      WidgetTester tester, {
      String tipo = 'entrada',
    }) async {
      await abrir(tester);
      await elegirParCompleto(tester);
      if (tipo == 'salida') {
        await tester.tap(find.text('Salida'));
        await tester.pump();
      }
      await escribir(tester, campoCantidad(), '5');
    }

    testWidgets('422 de stock: criterio, causa, existencia real y resaltado', (
      tester,
    ) async {
      catalogoConExistencia('35.000');
      api.responde('POST', ApiConstants.movimientos, {
        'detail':
            'Stock insuficiente: la operacion dejaria el stock por debajo '
            'de cero.',
        'campo': 'cantidad',
        'stock_actual': '3.000',
      }, estado: 422);
      await capturaValida(tester, tipo: 'salida');

      await pulsar(tester, 'Registrar salida');
      await esperarRed(tester);
      // El 422 de stock vuelve a consultar la existencia: se espera esa
      // consulta para no dejar nada en vuelo al terminar la prueba.
      await esperarRed(tester);

      // El mensaje del criterio va primero; debajo, la causa y la existencia.
      final aviso = find.textContaining(criterio);
      expect(aviso, findsOneWidget);
      final texto = tester.widget<Text>(aviso).data!;
      expect(texto.split('\n').first, criterio);
      expect(
        texto,
        contains(
          'Stock insuficiente: la operacion dejaria el stock por debajo de '
          'cero. Existencia actual: 3.',
        ),
      );
      // Resalta el campo que senalo el servidor.
      expect(campo(tester, 0).resaltado, isTrue);
      expect(campo(tester, 1).resaltado, isFalse);
      expect(selector(tester, 0).resaltado, isFalse);
      // Se puede corregir y reintentar: nada quedo girando.
      expect(botonDeEnvio(tester).onPressed, isNotNull);
      expect(resultado, isNull);
    });

    testWidgets(
      'tras un 422 de stock vuelve a consultar y usa la existencia real',
      (tester) async {
        var fisico = '35.000';
        api.responde(
          'GET',
          ApiConstants.productos,
          ApiFalsa.pagina([producto]),
        );
        api.responde('GET', ApiConstants.almacenes, ApiFalsa.pagina([almacen]));
        api.en(
          'GET',
          ApiConstants.stockDisponible,
          (_) => Respuesta(200, ApiFalsa.pagina([stock(fisico)])),
        );
        api.responde('POST', ApiConstants.movimientos, {
          'detail':
              'Stock insuficiente: la operacion dejaria el stock por debajo '
              'de cero.',
          'campo': 'cantidad',
          'stock_actual': '3.000',
        }, estado: 422);
        await abrir(tester);
        await elegirParCompleto(tester);
        await tester.tap(find.text('Salida'));
        await tester.pump();
        await escribir(tester, campoCantidad(), '10');
        expect(find.text('Físico 35 · Disponible 35'), findsOneWidget);

        // Otro usuario saco mercancia: el servidor ya solo tiene 3.
        fisico = '3.000';
        await pulsar(tester, 'Registrar salida');
        await esperarRed(tester);
        await esperarRed(tester);

        expect(api.de('GET', ApiConstants.stockDisponible), hasLength(2));
        expect(find.text('Físico 3 · Disponible 3'), findsOneWidget);
        // Y la validacion local ya usa el dato nuevo.
        expect(
          find.text('La salida supera la existencia actual (3).'),
          findsOneWidget,
        );
        expect(api.de('POST', ApiConstants.movimientos), hasLength(1));
      },
    );

    testWidgets('422 de producto dado de baja resalta el campo Producto', (
      tester,
    ) async {
      catalogoConExistencia('35.000');
      api.responde('POST', ApiConstants.movimientos, {
        'detail': 'Producto no encontrado o dado de baja.',
        'campo': 'producto_id',
      }, estado: 422);
      await capturaValida(tester);

      await pulsar(tester, 'Registrar entrada');
      await esperarRed(tester);

      expect(
        find.textContaining('Producto no encontrado o dado de baja.'),
        findsOneWidget,
      );
      expect(selector(tester, 0).resaltado, isTrue);
      expect(selector(tester, 1).resaltado, isFalse);

      // Elegir otro producto quita el resaltado y el aviso.
      await elegirEnHoja(
        tester,
        marcador: 'Bomba centrífuga 1/2 HP',
        texto: 'Bomba centrífuga 1/2 HP',
      );
      expect(selector(tester, 0).resaltado, isFalse);
      expect(find.textContaining(criterio), findsNothing);
    });

    testWidgets('422 de almacen y de costo resaltan su propio campo', (
      tester,
    ) async {
      catalogoConExistencia('35.000');
      api.responde('POST', ApiConstants.movimientos, {
        'detail': 'Almacen no encontrado o dado de baja.',
        'campo': 'almacen_id',
      }, estado: 422);
      await capturaValida(tester);

      await pulsar(tester, 'Registrar entrada');
      await esperarRed(tester);
      expect(selector(tester, 1).resaltado, isTrue);

      api.responde('POST', ApiConstants.movimientos, {
        'detail': 'costo_unitario debe ser >= 0.',
        'campo': 'costo_unitario',
      }, estado: 422);
      await pulsar(tester, 'Registrar entrada');
      await esperarRed(tester);

      expect(selector(tester, 1).resaltado, isFalse);
      expect(campo(tester, 1).resaltado, isTrue);
      expect(
        find.textContaining('costo_unitario debe ser >= 0.'),
        findsOneWidget,
      );
    });

    testWidgets('editar el campo resaltado quita el resaltado y el aviso', (
      tester,
    ) async {
      catalogoConExistencia('35.000');
      api.responde('POST', ApiConstants.movimientos, {
        'detail': 'cantidad debe ser mayor a cero.',
        'campo': 'cantidad',
      }, estado: 422);
      await capturaValida(tester);
      await pulsar(tester, 'Registrar entrada');
      await esperarRed(tester);
      expect(campo(tester, 0).resaltado, isTrue);
      expect(find.textContaining(criterio), findsOneWidget);

      await escribir(tester, campoCantidad(), '6');

      expect(campo(tester, 0).resaltado, isFalse);
      expect(find.textContaining(criterio), findsNothing);
    });

    testWidgets(
      'un 500 muestra el criterio y una causa generica sin detalles',
      (tester) async {
        catalogoConExistencia('35.000');
        api.responde('POST', ApiConstants.movimientos, {
          'detail': 'Traceback (most recent call last)...',
        }, estado: 500);
        await capturaValida(tester);

        await pulsar(tester, 'Registrar entrada');
        await esperarRed(tester);

        final texto = tester.widget<Text>(find.textContaining(criterio)).data!;
        expect(texto, '$criterio\nIntente de nuevo en unos minutos.');
        expect(find.textContaining('Traceback'), findsNothing);
        expect(botonDeEnvio(tester).onPressed, isNotNull);
      },
    );

    testWidgets('sin permiso (403) lo explica despues del criterio', (
      tester,
    ) async {
      catalogoConExistencia('35.000');
      api.responde('POST', ApiConstants.movimientos, {
        'detail': 'No cuenta con permisos para esta operacion',
        'permiso_requerido': 'inventario:movimientos:crear',
      }, estado: 403);
      await capturaValida(tester);

      await pulsar(tester, 'Registrar entrada');
      await esperarRed(tester);

      expect(
        find.textContaining(
          '$criterio\nNo cuenta con permisos para esta operación.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('sin red avisa, sin la URL tecnica, y pide comprobar antes de '
        'repetir', (tester) async {
      catalogoConExistencia('35.000');
      api.en(
        'POST',
        ApiConstants.movimientos,
        (p) => throw DioException(
          requestOptions: RequestOptions(path: p.ruta),
          type: DioExceptionType.connectionError,
        ),
      );
      await capturaValida(tester);

      await pulsar(tester, 'Registrar entrada');
      await esperarRed(tester);

      final texto = tester.widget<Text>(find.textContaining(criterio)).data!;
      expect(texto.split('\n').first, criterio);
      expect(texto, contains('No se pudo conectar con el servidor.'));
      expect(texto, isNot(contains('Destino')));
      // Sin respuesta no se sabe si llego a guardarse: no se invita a repetir
      // a ciegas (el backend no deduplica).
      expect(
        texto,
        contains(
          'Antes de repetirlo, compruebe si el movimiento ya quedó registrado',
        ),
      );
      expect(botonDeEnvio(tester).onPressed, isNotNull);
    });

    testWidgets('despues de un error se puede reintentar y registrar', (
      tester,
    ) async {
      catalogoConExistencia('35.000');
      var intentos = 0;
      api.en('POST', ApiConstants.movimientos, (_) {
        intentos++;
        return intentos == 1
            ? const Respuesta(500, {'detail': 'boom'})
            : Respuesta(201, creado('entrada', '5'));
      });
      await capturaValida(tester);

      await pulsar(tester, 'Registrar entrada');
      await esperarRed(tester);
      expect(find.textContaining(criterio), findsOneWidget);
      expect(resultado, isNull);

      await pulsar(tester, 'Registrar entrada');
      await esperarRed(tester);
      await tester.pumpAndSettle();

      expect(api.de('POST', ApiConstants.movimientos), hasLength(2));
      expect(resultado, isTrue);
    });
  });

  // ---------------------------------------------------------------- permisos

  group('permiso de stock', () {
    testWidgets(
      'sin stock:leer no muestra la tarjeta ni consulta existencias',
      (tester) async {
        catalogoConExistencia('35.000');
        api.responde(
          'POST',
          ApiConstants.movimientos,
          creado('salida', '99'),
          estado: 201,
        );
        await abrir(
          tester,
          permisos: [
            Permisos.movimientosCrear,
            Permisos.productosLeer,
            Permisos.almacenesLeer,
          ],
        );
        await elegirParCompleto(tester);
        await tester.tap(find.text('Salida'));
        await tester.pump();
        await escribir(tester, campoCantidad(), '99');

        expect(api.de('GET', ApiConstants.stockDisponible), isEmpty);
        expect(find.textContaining('Físico'), findsNothing);
        expect(
          find.textContaining('No se pudo consultar la existencia'),
          findsNothing,
        );
        // Sin la existencia no hay validacion local: decide el servidor.
        expect(find.textContaining('supera la existencia'), findsNothing);

        await pulsar(tester, 'Registrar salida');
        await esperarRed(tester);
        await tester.pumpAndSettle();
        expect(resultado, isTrue);
      },
    );

    testWidgets(
      'si la consulta de existencia falla, el formulario sigue sirviendo',
      (tester) async {
        api.responde(
          'GET',
          ApiConstants.productos,
          ApiFalsa.pagina([producto]),
        );
        api.responde('GET', ApiConstants.almacenes, ApiFalsa.pagina([almacen]));
        api.responde('GET', ApiConstants.stockDisponible, {
          'detail': 'boom',
        }, estado: 500);
        api.responde(
          'POST',
          ApiConstants.movimientos,
          creado('salida', '99'),
          estado: 201,
        );
        await abrir(tester);
        await elegirParCompleto(tester);
        expect(
          find.text('No se pudo consultar la existencia.'),
          findsOneWidget,
        );
        await tester.tap(find.text('Salida'));
        await tester.pump();
        await escribir(tester, campoCantidad(), '99');

        // No se conoce la existencia: no se inventa un bloqueo.
        expect(find.textContaining('supera la existencia'), findsNothing);
        await pulsar(tester, 'Registrar salida');
        await esperarRed(tester);
        await tester.pumpAndSettle();

        expect(resultado, isTrue);
      },
    );
  });

  // ------------------------------------------------------------ logica pura

  group('logica pura', () {
    StockDisponible fila(String cantidad, {String reservado = '0.000'}) =>
        StockDisponible.fromJson({
          'sku': 'EJ-001',
          'producto': 'Bomba',
          'almacen': 'Sur',
          'cantidad': cantidad,
          'reservado': reservado,
          'disponible': (Decimal.parse(cantidad) - Decimal.parse(reservado))
              .toStringAsFixed(3),
        });

    test('cantidadDeMovimiento solo acepta cantidades validas', () {
      expect(cantidadDeMovimiento('5'), Decimal.parse('5'));
      expect(cantidadDeMovimiento(' 2.5 '), Decimal.parse('2.5'));
      expect(
        cantidadDeMovimiento('123456789.123'),
        Decimal.parse('123456789.123'),
      );
      for (final malo in [
        null,
        '',
        ' ',
        '0',
        '0.000',
        '-1',
        '1.2345',
        'abc',
        '5.',
      ]) {
        expect(cantidadDeMovimiento(malo), isNull, reason: '"$malo"');
      }
      // 10 digitos enteros: pasa el limite del backend.
      expect(cantidadDeMovimiento('1234567890'), isNull);
    });

    test('cambioDeMovimiento pone el signo segun el tipo', () {
      expect(
        cambioDeMovimiento(tipo: 'entrada', cantidad: '5'),
        Decimal.parse('5'),
      );
      expect(
        cambioDeMovimiento(tipo: 'salida', cantidad: '5'),
        Decimal.parse('-5'),
      );
      expect(cambioDeMovimiento(tipo: 'salida', cantidad: ''), isNull);
      expect(cambioDeMovimiento(tipo: 'entrada', cantidad: '0'), isNull);
    });

    test('el cambio y la existencia se suman sin errores de redondeo', () {
      // 0.1 + 0.2 con double daria 0.30000000000000004.
      final saldo =
          fila('0.100').cantidadDec +
          cambioDeMovimiento(tipo: 'entrada', cantidad: '0.2')!;
      expect(saldo, Decimal.parse('0.3'));
      expect(saldo.toString(), '0.300');
    });

    test(
      'errorSalidaSuperaExistencia: solo salidas, con existencia conocida',
      () {
        final existencia = fila('35.000');

        expect(
          errorSalidaSuperaExistencia(
            tipo: 'salida',
            cantidad: '35.001',
            existencia: existencia,
          ),
          'La salida supera la existencia actual (35).',
        );
        // Justo lo que hay: permitido.
        expect(
          errorSalidaSuperaExistencia(
            tipo: 'salida',
            cantidad: '35',
            existencia: existencia,
          ),
          isNull,
        );
        // Entrada: nunca.
        expect(
          errorSalidaSuperaExistencia(
            tipo: 'entrada',
            cantidad: '99',
            existencia: existencia,
          ),
          isNull,
        );
        // Existencia desconocida: decide el servidor.
        expect(
          errorSalidaSuperaExistencia(tipo: 'salida', cantidad: '99'),
          isNull,
        );
        // Cantidad todavia invalida: ese error lo da el validador de la cantidad.
        expect(
          errorSalidaSuperaExistencia(
            tipo: 'salida',
            cantidad: 'x',
            existencia: existencia,
          ),
          isNull,
        );
      },
    );

    test(
      'errorSalidaSuperaExistencia compara con el fisico, no el disponible',
      () {
        final existencia = fila('35.000', reservado: '10.000');

        expect(
          errorSalidaSuperaExistencia(
            tipo: 'salida',
            cantidad: '30',
            existencia: existencia,
          ),
          isNull,
        );
        expect(
          errorSalidaSuperaExistencia(
            tipo: 'salida',
            cantidad: '36',
            existencia: existencia,
          ),
          'La salida supera la existencia actual (35).',
        );
      },
    );

    test(
      'el mensaje muestra la existencia sin ceros de relleno ni notacion',
      () {
        expect(
          errorSalidaSuperaExistencia(
            tipo: 'salida',
            cantidad: '3',
            existencia: fila('2.500'),
          ),
          'La salida supera la existencia actual (2.5).',
        );
        expect(
          errorSalidaSuperaExistencia(
            tipo: 'salida',
            cantidad: '1',
            existencia: fila('0.000'),
          ),
          'La salida supera la existencia actual (0).',
        );
        expect(
          errorSalidaSuperaExistencia(
            tipo: 'salida',
            cantidad: '1',
            existencia: fila('1500.000'),
          ),
          isNull,
        );
        expect(
          errorSalidaSuperaExistencia(
            tipo: 'salida',
            cantidad: '1501',
            existencia: fila('1500.000'),
          ),
          'La salida supera la existencia actual (1,500).',
        );
      },
    );
  });

  testWidgets('el lector de pantalla oye cada campo con su nombre', (
    tester,
  ) async {
    final semantica = tester.ensureSemantics();
    await abrir(tester);

    // Selectores: etiqueta y estado en una sola frase (CampoSeleccion de la
    // base).
    expect(find.byType(CampoSeleccion), findsNWidgets(2));
    for (final frase in ['Producto: sin elegir', 'Almacén: sin elegir']) {
      expect(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == frase,
        ),
        findsOneWidget,
        reason: frase,
      );
    }

    // Entrada / Salida: el grupo lleva el nombre de la etiqueta visible.
    expect(
      tester.getSemantics(find.byType(SegmentedButton<String>)).label,
      'Tipo de movimiento',
    );

    // Campos de texto: la etiqueta y la ayuda se unen al campo (sin esto el
    // campo se oye sin nombre y las etiquetas suenan todas juntas).
    final nombres = ['Cantidad', 'Costo unitario (opcional)'];
    for (var i = 0; i < nombres.length; i++) {
      final datos = tester
          .getSemantics(find.byType(CampoFormulario).at(i))
          .getSemanticsData();
      expect(datos.flagsCollection.isTextField, isTrue, reason: nombres[i]);
      expect(datos.label, contains(nombres[i]));
    }
    expect(
      tester
          .getSemantics(find.byType(CampoFormulario).at(1))
          .getSemanticsData()
          .label,
      contains('no cambia el costo de referencia'),
    );
    semantica.dispose();
  });

  // ---------------------------------------------------- pantalla de telefono

  group('pantalla de telefono (411 x 800)', () {
    testWidgets('aunque la pantalla sea muy baja todos los campos existen y '
        'ninguno se salta la validacion', (tester) async {
      await abrir(tester, alto: 300);

      // Una lista suelta solo construiria lo cercano a la pantalla; el
      // formulario va en un solo hijo y siempre tiene sus dos campos.
      expect(find.byType(TextFormField), findsNWidgets(2));
      await escribir(tester, campoCosto(), '1.23456');
      await alcanzar(tester, find.text('Registrar entrada'));
      await tester.tap(find.text('Registrar entrada'));
      await tester.pump();

      expect(find.text('Máximo 4 decimales'), findsOneWidget);
      expect(find.text('Ingrese la cantidad'), findsOneWidget);
      expect(api.de('POST', ApiConstants.movimientos), isEmpty);
    });

    testWidgets('si la validacion falla lleva la vista al primer campo con '
        'error', (tester) async {
      await abrir(tester, alto: 400);
      final posicion = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      await alcanzar(tester, find.text('Registrar entrada'));
      final antes = posicion.pixels;
      expect(antes, greaterThan(0), reason: 'hubo que bajar hasta el boton');

      await tester.tap(find.text('Registrar entrada'));
      await tester.pump();
      // La animacion del desplazamiento arranca en el cuadro siguiente.
      await tester.pumpAndSettle();

      // La lista subio hasta el aviso del producto, que quedo a la vista (la
      // pantalla mide 400; la barra de arriba ocupa los primeros 56).
      expect(posicion.pixels, lessThan(antes));
      final rect = tester.getRect(find.text('Elija un producto.'));
      expect(rect.top, greaterThanOrEqualTo(56));
      expect(rect.bottom, lessThanOrEqualTo(400));
    });

    testWidgets('se recorre completo con el pulgar: el boton se alcanza '
        'desplazando y el movimiento sale', (tester) async {
      catalogoConExistencia('35.000');
      api.responde(
        'POST',
        ApiConstants.movimientos,
        creado('salida', '5'),
        estado: 201,
      );
      await abrir(tester, alto: 800);

      await elegirParCompleto(tester);
      await tester.tap(find.text('Salida'));
      await tester.pump();
      await alcanzar(tester, find.text('Cantidad'));
      await escribir(tester, campoCantidad(), '5');
      await alcanzar(tester, find.text('Registrar salida'));
      await tester.tap(find.text('Registrar salida'));
      await tester.pump();
      await esperarRed(tester);
      await tester.pumpAndSettle();

      expect(api.de('POST', ApiConstants.movimientos).single.cuerpo, {
        'tipo': 'salida',
        'producto_id': idProducto,
        'almacen_id': idAlmacen,
        'cantidad': '5',
      });
      expect(resultado, isTrue);
    });

    testWidgets('con el texto al 160 % no hay desbordes y el boton sigue a la '
        'mano', (tester) async {
      catalogoConExistencia('35.000');
      // Sin stock:leer no hay tarjeta de existencia: su fila "Consultando
      // existencia..." (de la base) no se parte en lineas y, con la fuente de
      // prueba (mas ancha que la real), desborda mientras carga.
      await abrir(
        tester,
        alto: 800,
        escalaTexto: 1.6,
        permisos: [
          Permisos.movimientosCrear,
          Permisos.productosLeer,
          Permisos.almacenesLeer,
        ],
      );

      await elegirParCompleto(tester);
      await tester.tap(find.text('Salida'));
      await tester.pump();
      await alcanzar(tester, find.text('Cantidad'));
      await escribir(tester, campoCantidad(), '40');
      await alcanzar(tester, find.text('Registrar salida'));

      // Un desborde de pantalla lanzaria una excepcion de Flutter y fallaria
      // la prueba.
      expect(tester.takeException(), isNull);
      expect(find.text('Registrar salida'), findsOneWidget);
    });

    testWidgets('el boton, el selector de tipo y los selectores tienen area '
        'tactil suficiente', (tester) async {
      await abrir(tester, alto: 800);

      expect(
        tester.getSize(find.byType(SegmentedButton<String>)).height,
        greaterThanOrEqualTo(48),
      );
      for (var i = 0; i < 2; i++) {
        expect(
          tester.getSize(find.byType(CampoSeleccion).at(i)).height,
          greaterThanOrEqualTo(48),
          reason: 'selector $i',
        );
      }
      await alcanzar(tester, find.text('Registrar entrada'));
      expect(
        tester.getSize(find.byType(ElevatedButton)).height,
        greaterThanOrEqualTo(48),
      );
    });
  });
}
