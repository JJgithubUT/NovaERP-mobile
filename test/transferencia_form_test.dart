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
import 'package:novaerpmobile/screens/inventory/forms/transferencia_form.dart';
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

/// HU65: formulario de transferencia entre almacenes.
///
/// Todo contra el backend simulado de `ayuda/api_falsa.dart`. Las filas son las
/// reales de la base de desarrollo (backend.md 6.1, 6.2, 6.5 y 6.6).
void main() {
  late ApiFalsa api;
  bool? resultado;

  setUp(() {
    api = ApiFalsa.instalar();
    resultado = null;
  });
  tearDown(ApiFalsa.restaurar);

  const idProducto = 'f4cf36a5-450f-431a-af6e-68764fcf6e45';
  const idSur = 'd84fce85-c36a-4554-862b-f1e0d38117e7';
  const idNorte = 'c1bee069-1480-4956-833b-be786dcd79ec';
  const criterio = 'No fue posible realizar la transferencia entre almacenes.';

  const permisosCompletos = [
    Permisos.transferenciasCrear,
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

  const sur = {
    'id': idSur,
    'nombre': 'Almacén Ejemplo Sur',
    'ubicacion': 'Mérida, Yuc.',
    'activo': true,
  };

  const norte = {
    'id': idNorte,
    'nombre': 'Almacén Ejemplo Norte',
    'ubicacion': 'Monterrey, N.L.',
    'activo': true,
  };

  /// Fila de v_stock_disponible del producto en un almacen.
  Map<String, dynamic> fila(
    String almacen,
    String cantidad, {
    String reservado = '0.000',
  }) {
    final disponible = Decimal.parse(cantidad) - Decimal.parse(reservado);
    return {
      'sku': 'EJ-001',
      'producto': 'Bomba centrífuga 1/2 HP',
      'almacen': almacen,
      'cantidad': cantidad,
      'reservado': reservado,
      'disponible': disponible.toStringAsFixed(3),
    };
  }

  /// Declara el catalogo y las existencias: [fisicoOrigen] en el Sur (con
  /// [reservado]) y, si se da, [fisicoDestino] en el Norte (sin dato = ese par
  /// nunca tuvo movimientos).
  void catalogo({
    String? fisicoOrigen = '35.000',
    String reservado = '0.000',
    String? fisicoDestino,
  }) {
    api.responde('GET', ApiConstants.productos, ApiFalsa.pagina([producto]));
    api.responde('GET', ApiConstants.almacenes, ApiFalsa.pagina([sur, norte]));
    api.en('GET', ApiConstants.stockDisponible, (peticion) {
      final almacen = peticion.query['almacen_id'];
      final filas = <Map<String, dynamic>>[
        if (almacen == idSur && fisicoOrigen != null)
          fila('Almacén Ejemplo Sur', fisicoOrigen, reservado: reservado),
        if (almacen == idNorte && fisicoDestino != null)
          fila('Almacén Ejemplo Norte', fisicoDestino),
      ];
      return Respuesta(200, ApiFalsa.pagina(filas));
    });
  }

  /// Respuesta 201 del backend (la escala es la que se envio).
  Map<String, dynamic> creada(String cantidad) => {
    'id': 'dbf30c9d-0fcf-4869-9a1b-fae00f21e20a',
    'producto_id': idProducto,
    'almacen_origen_id': idSur,
    'almacen_destino_id': idNorte,
    'cantidad': cantidad,
    'created_at': '2026-11-23T06:16:49.614664+00:00',
  };

  /// 422 de stock insuficiente en el origen, con la existencia real.
  Map<String, dynamic> sinStock(String existencia) => {
    'detail':
        'Stock insuficiente: la operacion dejaria el stock por debajo de '
        'cero.',
    'campo': 'cantidad',
    'stock_actual': existencia,
  };

  /// Abre el formulario con la sesion dada. Por defecto la pantalla es alta
  /// (411 x 1800): las pruebas usan la fuente de prueba, que ocupa mas que la
  /// real, y una lista que no cabe solo construye lo cercano a la pantalla (el
  /// boton quedaria sin construir). El grupo "pantalla de telefono" usa
  /// 411 x 800 y recorre el formulario desplazandolo.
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
                    resultado = await abrirTransferencia(contexto),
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
  /// cierre. Deja en curso la consulta de las tarjetas (si ya hay par).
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

  Future<void> elegirProducto(WidgetTester tester) => elegirEnHoja(
    tester,
    marcador: 'Elegir producto',
    texto: 'Bomba centrífuga 1/2 HP',
  );

  Future<void> elegirOrigen(WidgetTester tester) => elegirEnHoja(
    tester,
    marcador: 'Elegir almacén de origen',
    texto: 'Almacén Ejemplo Sur',
  );

  Future<void> elegirDestino(WidgetTester tester) => elegirEnHoja(
    tester,
    marcador: 'Elegir almacén de destino',
    texto: 'Almacén Ejemplo Norte',
  );

  /// Elige producto, origen y destino y espera las dos existencias.
  Future<void> elegirTodo(WidgetTester tester) async {
    await elegirProducto(tester);
    await elegirOrigen(tester);
    await elegirDestino(tester);
    await esperarRed(tester);
  }

  // El unico campo de texto del formulario. Sin `.first`: un `Finder.first` lanza
  // si todavia no se construyo (la lista solo construye lo cercano), y
  // `scrollUntilVisible` necesita poder preguntar si ya existe.
  Finder campoCantidad() => find.byType(TextFormField);

  Future<void> escribir(WidgetTester tester, String texto) async {
    await tester.enterText(campoCantidad(), texto);
    await tester.pump();
  }

  /// Desplaza el formulario hasta que [objetivo] exista y se vea (una lista
  /// solo construye lo cercano a la pantalla).
  Future<void> alcanzar(WidgetTester tester, Finder objetivo) async {
    await tester.scrollUntilVisible(
      objetivo,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
  }

  Future<void> pulsarBoton(WidgetTester tester) async {
    final boton = find.text('Realizar transferencia');
    await alcanzar(tester, boton);
    await tester.tap(boton);
    await tester.pump();
  }

  CampoSeleccion selector(WidgetTester tester, int indice) =>
      tester.widget<CampoSeleccion>(find.byType(CampoSeleccion).at(indice));

  CampoFormulario campo(WidgetTester tester) =>
      tester.widget<CampoFormulario>(find.byType(CampoFormulario));

  ElevatedButton botonDeEnvio(WidgetTester tester) =>
      tester.widget<ElevatedButton>(find.byType(ElevatedButton));

  // -------------------------------------------------------------- pantalla

  group('pantalla inicial', () {
    testWidgets('muestra los campos del criterio y la nota de los dos '
        'movimientos', (tester) async {
      await abrir(tester);

      expect(find.text('Transferencia entre almacenes'), findsOneWidget);
      expect(find.text('Producto'), findsOneWidget);
      expect(find.text('Elegir producto'), findsOneWidget);
      expect(find.text('Almacén de origen'), findsOneWidget);
      expect(find.text('Elegir almacén de origen'), findsOneWidget);
      expect(find.text('Almacén de destino'), findsOneWidget);
      expect(find.text('Elegir almacén de destino'), findsOneWidget);
      expect(find.text('Cantidad'), findsOneWidget);
      expect(find.text('Realizar transferencia'), findsOneWidget);
      // CA1 y CA3: dos movimientos ligados en una sola operacion.
      expect(
        find.textContaining(
          'Se registran dos movimientos ligados (salida en el origen y '
          'entrada en el destino) en una sola operación.',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('enlazados por el mismo identificador'),
        findsOneWidget,
      );
    });

    testWidgets('el destino explica que debe ser distinto del origen', (
      tester,
    ) async {
      await abrir(tester);

      expect(
        find.text('Debe ser un almacén activo distinto del de origen.'),
        findsOneWidget,
      );
    });

    testWidgets('sin producto y almacenes no consulta existencias ni pinta '
        'tarjetas', (tester) async {
      catalogo();
      await abrir(tester);
      await esperarRed(tester);

      expect(api.de('GET', ApiConstants.stockDisponible), isEmpty);
      expect(find.textContaining('Físico'), findsNothing);
      expect(find.textContaining('Existencia en el almacén'), findsNothing);
    });

    testWidgets('el lector de pantalla oye cada campo con su nombre', (
      tester,
    ) async {
      final semantica = tester.ensureSemantics();
      await abrir(tester);

      // Selectores: etiqueta y estado en una sola frase (CampoSeleccion de la
      // base).
      expect(find.byType(CampoSeleccion), findsNWidgets(3));
      for (final frase in [
        'Producto: sin elegir',
        'Almacén de origen: sin elegir',
        'Almacén de destino: sin elegir',
      ]) {
        expect(
          find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.label == frase,
          ),
          findsOneWidget,
          reason: frase,
        );
      }

      // Campo de texto: la etiqueta y la ayuda se unen al campo (sin esto el
      // campo se oye sin nombre y las etiquetas suenan todas juntas).
      final datos = tester
          .getSemantics(find.byType(CampoFormulario))
          .getSemanticsData();
      expect(datos.flagsCollection.isTextField, isTrue);
      expect(datos.label, contains('Cantidad'));
      expect(datos.label, contains('sin pasar de lo disponible en el origen'));
      semantica.dispose();
    });
  });

  // ----------------------------------------------------- selectores y tarjetas

  group('selectores y existencias', () {
    testWidgets('solo ofrece productos y almacenes activos', (tester) async {
      catalogo();
      await abrir(tester);
      await elegirTodo(tester);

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
      expect(find.text('Mérida, Yuc.'), findsOneWidget);
      expect(find.text('Almacén Ejemplo Norte'), findsOneWidget);
      expect(find.text('Monterrey, N.L.'), findsOneWidget);
    });

    testWidgets('el selector del destino no ofrece el almacen de origen', (
      tester,
    ) async {
      catalogo();
      await abrir(tester);
      await elegirProducto(tester);
      await elegirOrigen(tester);

      await tester.tap(find.text('Elegir almacén de destino'));
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);

      final hoja = find.byType(BottomSheet);
      expect(
        find.descendant(of: hoja, matching: find.text('Almacén de destino')),
        findsOneWidget,
        reason: 'titulo de la hoja',
      );
      expect(
        find.descendant(of: hoja, matching: find.text('Almacén Ejemplo Norte')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: hoja, matching: find.text('Almacén Ejemplo Sur')),
        findsNothing,
        reason: 'el origen no se ofrece como destino',
      );
    });

    testWidgets('el selector del origen si ofrece todos los almacenes', (
      tester,
    ) async {
      catalogo();
      await abrir(tester);
      await tester.tap(find.text('Elegir almacén de origen'));
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);

      final hoja = find.byType(BottomSheet);
      expect(
        find.descendant(of: hoja, matching: find.text('Almacén de origen')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: hoja, matching: find.text('Almacén Ejemplo Sur')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: hoja, matching: find.text('Almacén Ejemplo Norte')),
        findsOneWidget,
      );
    });

    testWidgets('muestra la existencia del origen y la del destino por '
        'separado', (tester) async {
      catalogo(reservado: '5.000', fisicoDestino: '12.000');
      await abrir(tester);
      await elegirTodo(tester);

      expect(find.text('Existencia en el almacén de origen'), findsOneWidget);
      expect(find.text('Físico 35 · Disponible 30'), findsOneWidget);
      expect(find.text('Existencia en el almacén de destino'), findsOneWidget);
      expect(find.text('Físico 12 · Disponible 12'), findsOneWidget);

      final consultas = api.de('GET', ApiConstants.stockDisponible);
      expect(consultas, hasLength(2));
      expect(
        consultas.map((c) => (c.query['producto_id'], c.query['almacen_id'])),
        containsAll([(idProducto, idSur), (idProducto, idNorte)]),
      );
    });

    testWidgets('un destino sin movimientos se explica y no impide '
        'transferir', (tester) async {
      catalogo();
      api.responde(
        'POST',
        ApiConstants.transferencias,
        creada('4'),
        estado: 201,
      );
      await abrir(tester);
      await elegirTodo(tester);

      expect(
        find.textContaining('nunca ha tenido movimientos'),
        findsOneWidget,
      );
      await escribir(tester, '4');
      // Origen 35 - 4 y destino 0 + 4.
      expect(find.text('Saldo resultante: 31'), findsOneWidget);
      expect(find.text('Saldo resultante: 4'), findsOneWidget);

      await pulsarBoton(tester);
      await esperarRed(tester);
      await tester.pumpAndSettle();

      expect(resultado, isTrue);
    });

    testWidgets('el saldo resultante de cada almacen cambia en vivo con la '
        'cantidad', (tester) async {
      catalogo(fisicoDestino: '12.000');
      await abrir(tester);
      await elegirTodo(tester);

      // Sin cantidad valida no hay saldo.
      expect(find.textContaining('Saldo resultante'), findsNothing);

      await escribir(tester, '5');
      expect(find.text('Saldo resultante: 30'), findsOneWidget);
      expect(find.text('Saldo resultante: 17'), findsOneWidget);

      await escribir(tester, '12.5');
      expect(find.text('Saldo resultante: 22.5'), findsOneWidget);
      expect(find.text('Saldo resultante: 24.5'), findsOneWidget);

      // Una cantidad que no es valida quita los dos saldos.
      await escribir(tester, '0');
      expect(find.textContaining('Saldo resultante'), findsNothing);
    });

    testWidgets('no vuelve a consultar al teclear la cantidad', (tester) async {
      catalogo(fisicoDestino: '12.000');
      await abrir(tester);
      await elegirTodo(tester);

      await escribir(tester, '1');
      await escribir(tester, '12');
      await esperarRed(tester);

      expect(api.de('GET', ApiConstants.stockDisponible), hasLength(2));
    });

    testWidgets('elegir otro origen vuelve a consultar solo el origen', (
      tester,
    ) async {
      catalogo();
      await abrir(tester);
      await elegirProducto(tester);
      await elegirOrigen(tester);
      await esperarRed(tester);
      expect(api.de('GET', ApiConstants.stockDisponible), hasLength(1));

      // Cambia el origen al Norte: nueva consulta del origen.
      await elegirEnHoja(
        tester,
        marcador: 'Almacén Ejemplo Sur',
        texto: 'Almacén Ejemplo Norte',
      );
      await esperarRed(tester);

      final consultas = api.de('GET', ApiConstants.stockDisponible);
      expect(consultas, hasLength(2));
      expect(consultas.last.query['almacen_id'], idNorte);
    });
  });

  // -------------------------------------------------- origen distinto de destino

  group('origen y destino distintos', () {
    testWidgets('cambiar el origen al almacen del destino limpia el destino y '
        'lo explica', (tester) async {
      catalogo();
      await abrir(tester);
      await elegirTodo(tester);
      expect(find.text('Elegir almacén de destino'), findsNothing);

      await elegirEnHoja(
        tester,
        marcador: 'Almacén Ejemplo Sur',
        texto: 'Almacén Ejemplo Norte',
      );

      await esperarRed(tester);

      // El destino quedo vacio y resaltado, con el aviso del criterio.
      expect(find.text('Elegir almacén de destino'), findsOneWidget);
      expect(
        find.text('El almacén de destino debe ser distinto del de origen.'),
        findsOneWidget,
      );
      expect(selector(tester, 2).texto, isNull);
      expect(selector(tester, 2).resaltado, isTrue);
      expect(selector(tester, 1).texto, 'Almacén Ejemplo Norte');
    });

    testWidgets('al volver a elegir un destino valido se quita el aviso', (
      tester,
    ) async {
      catalogo();
      await abrir(tester);
      await elegirTodo(tester);
      await elegirEnHoja(
        tester,
        marcador: 'Almacén Ejemplo Sur',
        texto: 'Almacén Ejemplo Norte',
      );
      expect(
        find.text('El almacén de destino debe ser distinto del de origen.'),
        findsOneWidget,
      );

      await elegirEnHoja(
        tester,
        marcador: 'Elegir almacén de destino',
        texto: 'Almacén Ejemplo Sur',
      );
      await esperarRed(tester);

      expect(
        find.text('El almacén de destino debe ser distinto del de origen.'),
        findsNothing,
      );
      expect(selector(tester, 2).texto, 'Almacén Ejemplo Sur');
      expect(selector(tester, 2).resaltado, isFalse);
    });

    testWidgets('cambiar el origen a un almacen distinto conserva el destino', (
      tester,
    ) async {
      final central = {
        'id': '1ef58c63-b3bf-4dcf-86f2-44da9e411dbc',
        'nombre': 'Almacén Central',
        'ubicacion': 'Planta Puebla',
        'activo': true,
      };
      catalogo();
      api.responde(
        'GET',
        ApiConstants.almacenes,
        ApiFalsa.pagina([sur, norte, central]),
      );
      await abrir(tester);
      await elegirTodo(tester);

      await elegirEnHoja(
        tester,
        marcador: 'Almacén Ejemplo Sur',
        texto: 'Almacén Central',
      );
      await esperarRed(tester);

      expect(selector(tester, 1).texto, 'Almacén Central');
      expect(selector(tester, 2).texto, 'Almacén Ejemplo Norte');
      expect(
        find.text('El almacén de destino debe ser distinto del de origen.'),
        findsNothing,
      );
    });
  });

  // ------------------------------------------------------------ validacion

  group('validacion en el cliente', () {
    testWidgets('sin elegir nada pide producto, origen, destino y cantidad '
        'sin enviar', (tester) async {
      await abrir(tester);

      await pulsarBoton(tester);
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Elija un producto.'), findsOneWidget);
      expect(find.text('Elija el almacén de origen.'), findsOneWidget);
      expect(find.text('Elija el almacén de destino.'), findsOneWidget);
      expect(find.text('Ingrese la cantidad'), findsOneWidget);
      // Los campos faltantes quedan resaltados.
      expect(selector(tester, 0).resaltado, isTrue);
      expect(selector(tester, 1).resaltado, isTrue);
      expect(selector(tester, 2).resaltado, isTrue);
      expect(api.de('POST', ApiConstants.transferencias), isEmpty);
      expect(resultado, isNull);
    });

    testWidgets('al elegir lo que faltaba se quita su aviso', (tester) async {
      catalogo();
      await abrir(tester);
      await pulsarBoton(tester);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Elija un producto.'), findsOneWidget);

      await elegirProducto(tester);

      expect(find.text('Elija un producto.'), findsNothing);
      expect(find.text('Elija el almacén de origen.'), findsOneWidget);
      expect(find.text('Elija el almacén de destino.'), findsOneWidget);

      await elegirOrigen(tester);
      await esperarRed(tester);
      expect(find.text('Elija el almacén de origen.'), findsNothing);
      expect(find.text('Elija el almacén de destino.'), findsOneWidget);
    });

    testWidgets('con todo elegido pero sin cantidad pide la cantidad', (
      tester,
    ) async {
      catalogo();
      await abrir(tester);
      await elegirTodo(tester);

      await pulsarBoton(tester);
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Ingrese la cantidad'), findsOneWidget);
      expect(find.text('Elija un producto.'), findsNothing);
      expect(api.de('POST', ApiConstants.transferencias), isEmpty);
    });

    testWidgets('la cantidad debe ser un numero mayor que cero con 3 '
        'decimales', (tester) async {
      await abrir(tester);

      await escribir(tester, '0');
      expect(find.text('Debe ser mayor que cero'), findsOneWidget);

      await escribir(tester, '1.2345');
      expect(find.text('Máximo 3 decimales'), findsOneWidget);

      await escribir(tester, '1234567890');
      expect(find.text('Máximo 9 dígitos enteros'), findsOneWidget);

      await escribir(tester, '1.5');
      expect(find.textContaining('Máximo'), findsNothing);
      expect(find.text('Debe ser mayor que cero'), findsNothing);
    });

    testWidgets('la coma decimal se cambia por punto y no se admiten letras ni '
        'el signo menos', (tester) async {
      await abrir(tester);

      await escribir(tester, '2,5');
      expect(
        tester.widget<TextFormField>(campoCantidad()).controller!.text,
        '2.5',
      );
      await escribir(tester, '3abc');
      expect(
        tester.widget<TextFormField>(campoCantidad()).controller!.text,
        '3',
      );
      await escribir(tester, '-4');
      expect(
        tester.widget<TextFormField>(campoCantidad()).controller!.text,
        '4',
      );
    });
  });

  // ------------------------------------------------- limite por disponible

  group('cantidad mayor que lo disponible en el origen', () {
    testWidgets('el cliente la rechaza con el texto del criterio y sin POST', (
      tester,
    ) async {
      catalogo(fisicoDestino: '12.000');
      await abrir(tester);
      await elegirTodo(tester);

      await escribir(tester, '36');
      expect(
        find.text('La cantidad supera lo disponible en el origen (35).'),
        findsOneWidget,
      );

      await pulsarBoton(tester);
      await tester.pump(const Duration(milliseconds: 400));

      expect(api.de('POST', ApiConstants.transferencias), isEmpty);
      expect(resultado, isNull);
      expect(find.byType(PantallaFormulario), findsOneWidget);
    });

    testWidgets('al cambiar el origen la existencia vieja deja de bloquear '
        'mientras llega la nueva', (tester) async {
      final central = {
        'id': '1ef58c63-b3bf-4dcf-86f2-44da9e411dbc',
        'nombre': 'Almacén Central',
        'ubicacion': 'Planta Puebla',
        'activo': true,
      };
      catalogo(fisicoDestino: '12.000');
      api.responde(
        'GET',
        ApiConstants.almacenes,
        ApiFalsa.pagina([sur, norte, central]),
      );
      await abrir(tester);
      await elegirTodo(tester);
      await escribir(tester, '50');
      expect(find.textContaining('supera lo disponible'), findsOneWidget);

      // De aqui en adelante la consulta de existencias queda en espera.
      final retenido = _AdaptadorRetenido(api)..retener = true;
      ApiClient.instancia.adaptadorParaPruebas = retenido;
      await elegirEnHoja(
        tester,
        marcador: 'Almacén Ejemplo Sur',
        texto: 'Almacén Central',
      );
      // El texto de error de un campo se desvanece en 200 ms.
      await tester.pump(const Duration(milliseconds: 300));

      // La existencia del origen anterior ya no se usa y la nueva todavia no
      // llega: no hay nada con que bloquear.
      expect(find.textContaining('Consultando existencia'), findsOneWidget);
      expect(find.textContaining('supera lo disponible'), findsNothing);

      // Del origen nuevo (sin movimientos) no se conoce existencia: decide el
      // servidor, no el cliente.
      retenido.liberar.complete();
      await esperarRed(tester);
      expect(find.textContaining('supera lo disponible'), findsNothing);
    });

    testWidgets('el aviso de la cantidad puede ocupar varias lineas (no se '
        'corta con puntos suspensivos)', (tester) async {
      catalogo(fisicoDestino: '12.000');
      await abrir(tester);
      await elegirTodo(tester);
      await escribir(tester, '36');

      // Con una sola linea, en un telefono de 360 dp el numero del final se
      // perderia.
      final aviso = tester.widget<Text>(
        find.text('La cantidad supera lo disponible en el origen (35).'),
      );
      expect(aviso.maxLines, 3);
    });

    testWidgets('transferir exactamente lo disponible si se permite', (
      tester,
    ) async {
      catalogo();
      api.responde(
        'POST',
        ApiConstants.transferencias,
        creada('35'),
        estado: 201,
      );
      await abrir(tester);
      await elegirTodo(tester);

      await escribir(tester, '35');

      expect(find.textContaining('supera lo disponible'), findsNothing);
      expect(find.text('Saldo resultante: 0'), findsOneWidget);
      await pulsarBoton(tester);
      await esperarRed(tester);
      await tester.pumpAndSettle();

      expect(api.de('POST', ApiConstants.transferencias), hasLength(1));
      expect(resultado, isTrue);
    });

    testWidgets('compara con lo DISPONIBLE (fisico menos reservado), no con '
        'lo fisico', (tester) async {
      // 35 fisicos y 5 reservados: disponible 30. El criterio pide bloquear
      // por el disponible, aunque el servidor solo mire lo fisico.
      catalogo(reservado: '5.000');
      await abrir(tester);
      await elegirTodo(tester);

      await escribir(tester, '31');
      expect(
        find.text('La cantidad supera lo disponible en el origen (30).'),
        findsOneWidget,
      );

      await escribir(tester, '30');
      expect(find.textContaining('supera lo disponible'), findsNothing);
    });

    testWidgets('si la existencia llega despues de la cantidad tambien '
        'avisa', (tester) async {
      catalogo();
      await abrir(tester);
      await elegirProducto(tester);
      await escribir(tester, '99');
      expect(find.textContaining('supera lo disponible'), findsNothing);

      await elegirOrigen(tester);
      await esperarRed(tester);

      expect(
        find.text('La cantidad supera lo disponible en el origen (35).'),
        findsOneWidget,
      );
    });

    testWidgets('cambiar de origen descarta la existencia anterior', (
      tester,
    ) async {
      // El Norte nunca ha tenido movimientos de este producto.
      catalogo();
      await abrir(tester);
      await elegirTodo(tester);
      await escribir(tester, '50');
      expect(find.textContaining('supera lo disponible'), findsOneWidget);

      await elegirEnHoja(
        tester,
        marcador: 'Almacén Ejemplo Sur',
        texto: 'Almacén Ejemplo Norte',
      );
      await esperarRed(tester);
      // El texto de error de un campo se desvanece en 200 ms.
      await tester.pump(const Duration(milliseconds: 300));

      // Del origen nuevo no se conoce existencia: ya no se bloquea en el
      // cliente (decide el servidor).
      expect(find.textContaining('supera lo disponible'), findsNothing);
    });

    testWidgets('un origen sin movimientos no se bloquea en el cliente: '
        'decide el servidor', (tester) async {
      catalogo(fisicoOrigen: null);
      api.responde(
        'POST',
        ApiConstants.transferencias,
        sinStock('0'),
        estado: 422,
      );
      await abrir(tester);
      await elegirTodo(tester);
      expect(find.textContaining('nunca ha tenido movimientos'), findsWidgets);

      await escribir(tester, '5');
      expect(find.textContaining('supera lo disponible'), findsNothing);

      await pulsarBoton(tester);
      await esperarRed(tester);
      await esperarRed(tester);

      // El servidor es la verdad: la existencia actual llega en su 422.
      expect(api.de('POST', ApiConstants.transferencias), hasLength(1));
      expect(find.textContaining('Existencia actual: 0.'), findsOneWidget);
    });
  });

  // ------------------------------------------------------------------ envio

  group('envio', () {
    testWidgets('manda el cuerpo exacto y cierra con true', (tester) async {
      catalogo();
      api.responde(
        'POST',
        ApiConstants.transferencias,
        creada('5'),
        estado: 201,
      );
      await abrir(tester);
      await elegirTodo(tester);
      await escribir(tester, '5');

      await pulsarBoton(tester);
      await esperarRed(tester);
      await tester.pumpAndSettle();

      final envios = api.de('POST', ApiConstants.transferencias);
      expect(envios, hasLength(1));
      expect(envios.single.cuerpo, {
        'producto_id': idProducto,
        'almacen_origen_id': idSur,
        'almacen_destino_id': idNorte,
        'cantidad': '5',
      });
      expect(resultado, isTrue);
      expect(find.byType(PantallaFormulario), findsNothing);
    });

    testWidgets('la cantidad viaja como texto y recortada', (tester) async {
      catalogo();
      api.responde(
        'POST',
        ApiConstants.transferencias,
        creada('2.5'),
        estado: 201,
      );
      await abrir(tester);
      await elegirTodo(tester);
      await escribir(tester, ' 2.5 ');

      await pulsarBoton(tester);
      await esperarRed(tester);
      await tester.pumpAndSettle();

      expect(
        (api.de('POST', ApiConstants.transferencias).single.cuerpo
            as Map)['cantidad'],
        '2.5',
      );
    });

    testWidgets('un doble toque rapido envia una sola transferencia', (
      tester,
    ) async {
      catalogo();
      api.responde(
        'POST',
        ApiConstants.transferencias,
        creada('5'),
        estado: 201,
      );
      await abrir(tester);
      await elegirTodo(tester);
      await escribir(tester, '5');

      final boton = find.text('Realizar transferencia');
      await alcanzar(tester, boton);
      // Dos toques antes de que se pinte el siguiente cuadro: el backend no
      // deduplica, asi que el segundo no debe salir.
      await tester.tap(boton);
      await tester.tap(boton);
      await tester.pump();
      await esperarRed(tester);
      await tester.pumpAndSettle();

      expect(api.de('POST', ApiConstants.transferencias), hasLength(1));
      expect(resultado, isTrue);
    });

    testWidgets('mientras envia el boton gira, se bloquea y no deja cerrar', (
      tester,
    ) async {
      catalogo();
      api.responde(
        'POST',
        ApiConstants.transferencias,
        creada('5'),
        estado: 201,
      );
      await abrir(tester);
      await elegirTodo(tester);
      await escribir(tester, '5');

      await pulsarBoton(tester);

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
      expect(selector(tester, 2).onTap, isNull);
      expect(campo(tester).habilitado, isFalse);

      // Cerrar a medio envio dejaria la transferencia hecha sin avisar a la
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
      expect(api.peticiones, isEmpty);
    });
  });

  // ----------------------------------------------------- errores del servidor

  group('errores del servidor', () {
    /// Llena una transferencia valida de 5 unidades.
    Future<void> capturaValida(WidgetTester tester) async {
      await abrir(tester);
      await elegirTodo(tester);
      await escribir(tester, '5');
    }

    testWidgets('422 de stock: criterio, causa, existencia real y resaltado', (
      tester,
    ) async {
      catalogo();
      api.responde(
        'POST',
        ApiConstants.transferencias,
        sinStock('3.000'),
        estado: 422,
      );
      await capturaValida(tester);

      await pulsarBoton(tester);
      await esperarRed(tester);
      // El 422 de stock vuelve a consultar el origen: se espera esa consulta
      // para no dejar nada en vuelo al terminar la prueba.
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
      expect(campo(tester).resaltado, isTrue);
      expect(selector(tester, 0).resaltado, isFalse);
      expect(selector(tester, 1).resaltado, isFalse);
      expect(selector(tester, 2).resaltado, isFalse);
      // Se puede corregir y reintentar: nada quedo girando.
      expect(botonDeEnvio(tester).onPressed, isNotNull);
      expect(resultado, isNull);
    });

    testWidgets('tras un 422 de stock vuelve a consultar el origen y usa la '
        'existencia real', (tester) async {
      var fisico = '35.000';
      api.responde('GET', ApiConstants.productos, ApiFalsa.pagina([producto]));
      api.responde(
        'GET',
        ApiConstants.almacenes,
        ApiFalsa.pagina([sur, norte]),
      );
      api.en('GET', ApiConstants.stockDisponible, (peticion) {
        final filas = peticion.query['almacen_id'] == idSur
            ? [fila('Almacén Ejemplo Sur', fisico)]
            : <Map<String, dynamic>>[];
        return Respuesta(200, ApiFalsa.pagina(filas));
      });
      api.responde(
        'POST',
        ApiConstants.transferencias,
        sinStock('3.000'),
        estado: 422,
      );
      await abrir(tester);
      await elegirTodo(tester);
      await escribir(tester, '10');
      expect(find.text('Físico 35 · Disponible 35'), findsOneWidget);

      // Otro usuario saco mercancia: el servidor ya solo tiene 3 en el origen.
      fisico = '3.000';
      await pulsarBoton(tester);
      await esperarRed(tester);
      await esperarRed(tester);

      final consultasDelOrigen = api
          .de('GET', ApiConstants.stockDisponible)
          .where((c) => c.query['almacen_id'] == idSur);
      expect(consultasDelOrigen, hasLength(2));
      expect(find.text('Físico 3 · Disponible 3'), findsOneWidget);
      // Y la validacion local ya usa el dato nuevo.
      expect(
        find.text('La cantidad supera lo disponible en el origen (3).'),
        findsOneWidget,
      );
      expect(api.de('POST', ApiConstants.transferencias), hasLength(1));
    });

    testWidgets('422 de mismo almacen resalta el destino', (tester) async {
      catalogo();
      api.responde('POST', ApiConstants.transferencias, {
        'detail': 'El almacen origen y destino no pueden ser el mismo.',
        'campo': 'almacen_destino_id',
      }, estado: 422);
      await capturaValida(tester);

      await pulsarBoton(tester);
      await esperarRed(tester);

      expect(
        find.textContaining(
          '$criterio\nEl almacen origen y destino no pueden ser el mismo.',
        ),
        findsOneWidget,
      );
      expect(selector(tester, 2).resaltado, isTrue);
      expect(selector(tester, 1).resaltado, isFalse);
      expect(campo(tester).resaltado, isFalse);
    });

    testWidgets('422 de producto dado de baja resalta Producto y elegir otro '
        'quita el resaltado y el aviso', (tester) async {
      catalogo();
      api.responde('POST', ApiConstants.transferencias, {
        'detail': 'Producto no encontrado o dado de baja.',
        'campo': 'producto_id',
      }, estado: 422);
      await capturaValida(tester);

      await pulsarBoton(tester);
      await esperarRed(tester);

      expect(
        find.textContaining('Producto no encontrado o dado de baja.'),
        findsOneWidget,
      );
      expect(selector(tester, 0).resaltado, isTrue);
      expect(selector(tester, 1).resaltado, isFalse);

      await elegirEnHoja(
        tester,
        marcador: 'Bomba centrífuga 1/2 HP',
        texto: 'Bomba centrífuga 1/2 HP',
      );
      await esperarRed(tester);
      expect(selector(tester, 0).resaltado, isFalse);
      expect(find.textContaining(criterio), findsNothing);
    });

    testWidgets('422 de almacen de origen o de destino resalta su propio '
        'campo', (tester) async {
      catalogo();
      api.responde('POST', ApiConstants.transferencias, {
        'detail': 'Almacen no encontrado o dado de baja.',
        'campo': 'almacen_origen_id',
      }, estado: 422);
      await capturaValida(tester);

      await pulsarBoton(tester);
      await esperarRed(tester);
      expect(selector(tester, 1).resaltado, isTrue);
      expect(selector(tester, 2).resaltado, isFalse);

      api.responde('POST', ApiConstants.transferencias, {
        'detail': 'Almacen no encontrado o dado de baja.',
        'campo': 'almacen_destino_id',
      }, estado: 422);
      await pulsarBoton(tester);
      await esperarRed(tester);

      expect(selector(tester, 1).resaltado, isFalse);
      expect(selector(tester, 2).resaltado, isTrue);
    });

    testWidgets('editar la cantidad resaltada quita el resaltado y el aviso', (
      tester,
    ) async {
      catalogo();
      api.responde('POST', ApiConstants.transferencias, {
        'detail': 'cantidad debe ser mayor a cero.',
        'campo': 'cantidad',
      }, estado: 422);
      await capturaValida(tester);
      await pulsarBoton(tester);
      await esperarRed(tester);
      expect(campo(tester).resaltado, isTrue);
      expect(find.textContaining(criterio), findsOneWidget);

      await escribir(tester, '6');

      expect(campo(tester).resaltado, isFalse);
      expect(find.textContaining(criterio), findsNothing);
    });

    testWidgets('un 500 muestra el criterio y una causa generica sin '
        'detalles', (tester) async {
      catalogo();
      api.responde('POST', ApiConstants.transferencias, {
        'detail': 'Traceback (most recent call last)...',
      }, estado: 500);
      await capturaValida(tester);

      await pulsarBoton(tester);
      await esperarRed(tester);

      final texto = tester.widget<Text>(find.textContaining(criterio)).data!;
      expect(texto, '$criterio\nIntente de nuevo en unos minutos.');
      expect(find.textContaining('Traceback'), findsNothing);
      expect(botonDeEnvio(tester).onPressed, isNotNull);
    });

    testWidgets('sin permiso (403) lo explica despues del criterio', (
      tester,
    ) async {
      catalogo();
      api.responde('POST', ApiConstants.transferencias, {
        'detail': 'No cuenta con permisos para esta operacion',
        'permiso_requerido': 'inventario:transferencias:crear',
      }, estado: 403);
      await capturaValida(tester);

      await pulsarBoton(tester);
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
      catalogo();
      api.en(
        'POST',
        ApiConstants.transferencias,
        (p) => throw DioException(
          requestOptions: RequestOptions(path: p.ruta),
          type: DioExceptionType.connectionError,
        ),
      );
      await capturaValida(tester);

      await pulsarBoton(tester);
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
          'Antes de repetirla, compruebe si la transferencia ya quedó '
          'registrada',
        ),
      );
      expect(botonDeEnvio(tester).onPressed, isNotNull);
    });

    testWidgets('despues de un error se puede reintentar y registrar', (
      tester,
    ) async {
      catalogo();
      var intentos = 0;
      api.en('POST', ApiConstants.transferencias, (_) {
        intentos++;
        return intentos == 1
            ? const Respuesta(500, {'detail': 'boom'})
            : Respuesta(201, creada('5'));
      });
      await capturaValida(tester);

      await pulsarBoton(tester);
      await esperarRed(tester);
      expect(find.textContaining(criterio), findsOneWidget);
      expect(resultado, isNull);

      await pulsarBoton(tester);
      await esperarRed(tester);
      await tester.pumpAndSettle();

      expect(api.de('POST', ApiConstants.transferencias), hasLength(2));
      expect(resultado, isTrue);
    });

    testWidgets('un nuevo intento limpia el aviso anterior', (tester) async {
      catalogo();
      var intentos = 0;
      api.en('POST', ApiConstants.transferencias, (_) {
        intentos++;
        return intentos == 1
            ? const Respuesta(500, {'detail': 'boom'})
            : Respuesta(201, creada('5'));
      });
      await capturaValida(tester);
      await pulsarBoton(tester);
      await esperarRed(tester);
      expect(find.textContaining(criterio), findsOneWidget);

      await pulsarBoton(tester);
      // Al enviar de nuevo el aviso viejo desaparece de inmediato.
      expect(find.textContaining(criterio), findsNothing);
      await esperarRed(tester);
      await tester.pumpAndSettle();
    });
  });

  // ---------------------------------------------------------------- permisos

  group('permiso de stock', () {
    testWidgets('sin stock:leer no muestra tarjetas ni consulta existencias', (
      tester,
    ) async {
      catalogo();
      api.responde(
        'POST',
        ApiConstants.transferencias,
        creada('99'),
        estado: 201,
      );
      await abrir(
        tester,
        permisos: [
          Permisos.transferenciasCrear,
          Permisos.productosLeer,
          Permisos.almacenesLeer,
        ],
      );
      await elegirTodo(tester);
      await escribir(tester, '99');

      expect(api.de('GET', ApiConstants.stockDisponible), isEmpty);
      expect(find.textContaining('Físico'), findsNothing);
      expect(
        find.textContaining('No se pudo consultar la existencia'),
        findsNothing,
      );
      // Sin la existencia no hay validacion local: decide el servidor.
      expect(find.textContaining('supera lo disponible'), findsNothing);

      await pulsarBoton(tester);
      await esperarRed(tester);
      await tester.pumpAndSettle();
      expect(resultado, isTrue);
    });

    testWidgets('si la consulta de existencia falla, el formulario sigue '
        'sirviendo', (tester) async {
      api.responde('GET', ApiConstants.productos, ApiFalsa.pagina([producto]));
      api.responde(
        'GET',
        ApiConstants.almacenes,
        ApiFalsa.pagina([sur, norte]),
      );
      api.responde('GET', ApiConstants.stockDisponible, {
        'detail': 'boom',
      }, estado: 500);
      api.responde(
        'POST',
        ApiConstants.transferencias,
        creada('99'),
        estado: 201,
      );
      await abrir(tester);
      await elegirTodo(tester);
      expect(
        find.text('No se pudo consultar la existencia.'),
        findsNWidgets(2),
      );
      await escribir(tester, '99');

      // No se conoce la existencia: no se inventa un bloqueo.
      expect(find.textContaining('supera lo disponible'), findsNothing);
      await pulsarBoton(tester);
      await esperarRed(tester);
      await tester.pumpAndSettle();

      expect(resultado, isTrue);
    });
  });

  // ------------------------------------------------------------ logica pura

  group('logica pura', () {
    StockDisponible origen(String cantidad, {String reservado = '0.000'}) =>
        StockDisponible.fromJson({
          'sku': 'EJ-001',
          'producto': 'Bomba',
          'almacen': 'Sur',
          'cantidad': cantidad,
          'reservado': reservado,
          'disponible': (Decimal.parse(cantidad) - Decimal.parse(reservado))
              .toStringAsFixed(3),
        });

    Almacen almacen(String id) =>
        Almacen(id: id, nombre: 'Almacén $id', activo: true);

    test('cantidadDeTransferencia solo acepta cantidades validas', () {
      expect(cantidadDeTransferencia('5'), Decimal.parse('5'));
      expect(cantidadDeTransferencia(' 2.5 '), Decimal.parse('2.5'));
      expect(
        cantidadDeTransferencia('123456789.123'),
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
        expect(cantidadDeTransferencia(malo), isNull, reason: '"$malo"');
      }
      // 10 digitos enteros: pasa el limite del backend.
      expect(cantidadDeTransferencia('1234567890'), isNull);
    });

    test('errorSuperaDisponible bloquea solo lo que pasa de lo disponible', () {
      final existencia = origen('35.000');

      expect(
        errorSuperaDisponible(cantidad: '35.001', origen: existencia),
        'La cantidad supera lo disponible en el origen (35).',
      );
      // Justo lo que hay: permitido.
      expect(errorSuperaDisponible(cantidad: '35', origen: existencia), isNull);
      expect(
        errorSuperaDisponible(cantidad: '0.5', origen: existencia),
        isNull,
      );
      // Existencia desconocida: decide el servidor.
      expect(errorSuperaDisponible(cantidad: '99'), isNull);
      // Cantidad todavia invalida: ese error lo da el validador de la cantidad.
      expect(errorSuperaDisponible(cantidad: 'x', origen: existencia), isNull);
      expect(errorSuperaDisponible(origen: existencia), isNull);
    });

    test('errorSuperaDisponible compara con el disponible, no con el '
        'fisico', () {
      final existencia = origen('35.000', reservado: '10.000');

      expect(errorSuperaDisponible(cantidad: '25', origen: existencia), isNull);
      expect(
        errorSuperaDisponible(cantidad: '26', origen: existencia),
        'La cantidad supera lo disponible en el origen (25).',
      );
    });

    test('el mensaje muestra lo disponible sin ceros de relleno ni '
        'notacion', () {
      expect(
        errorSuperaDisponible(cantidad: '3', origen: origen('2.500')),
        'La cantidad supera lo disponible en el origen (2.5).',
      );
      expect(
        errorSuperaDisponible(cantidad: '1', origen: origen('0.000')),
        'La cantidad supera lo disponible en el origen (0).',
      );
      expect(
        errorSuperaDisponible(cantidad: '1501', origen: origen('1500.000')),
        'La cantidad supera lo disponible en el origen (1,500).',
      );
    });

    test('errorSuperaDisponible suma y compara sin errores de redondeo', () {
      // 0.1 + 0.2 con double daria 0.30000000000000004.
      final existencia = origen('0.300');
      expect(
        errorSuperaDisponible(cantidad: '0.3', origen: existencia),
        isNull,
      );
      expect(
        errorSuperaDisponible(cantidad: '0.301', origen: existencia),
        'La cantidad supera lo disponible en el origen (0.3).',
      );
    });

    test('errorMismoAlmacen solo avisa cuando son el mismo almacen', () {
      expect(
        errorMismoAlmacen(almacen('a'), almacen('a')),
        'El almacén de destino debe ser distinto del de origen.',
      );
      expect(errorMismoAlmacen(almacen('a'), almacen('b')), isNull);
      expect(errorMismoAlmacen(null, almacen('b')), isNull);
      expect(errorMismoAlmacen(almacen('a'), null), isNull);
      expect(errorMismoAlmacen(null, null), isNull);
    });
  });

  // ---------------------------------------------------- pantalla de telefono

  group('pantalla de telefono (411 x 800)', () {
    testWidgets('aunque la pantalla sea muy baja el campo existe y la '
        'validacion no se salta', (tester) async {
      await abrir(tester, alto: 300);

      // Una lista suelta solo construiria lo cercano a la pantalla; el
      // formulario va en un solo hijo y siempre tiene su campo.
      expect(find.byType(TextFormField), findsOneWidget);
      await escribir(tester, '1.2345');
      await alcanzar(tester, find.text('Realizar transferencia'));
      await tester.tap(find.text('Realizar transferencia'));
      await tester.pump();

      expect(find.text('Máximo 3 decimales'), findsOneWidget);
      expect(find.text('Elija un producto.'), findsOneWidget);
      expect(api.de('POST', ApiConstants.transferencias), isEmpty);
    });

    testWidgets('si la validacion falla lleva la vista al primer campo con '
        'error', (tester) async {
      await abrir(tester, alto: 400);
      final posicion = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      await alcanzar(tester, find.text('Realizar transferencia'));
      final antes = posicion.pixels;
      expect(antes, greaterThan(0), reason: 'hubo que bajar hasta el boton');

      await tester.tap(find.text('Realizar transferencia'));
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
        'desplazando y la transferencia sale', (tester) async {
      catalogo(fisicoDestino: '12.000');
      api.responde(
        'POST',
        ApiConstants.transferencias,
        creada('5'),
        estado: 201,
      );
      await abrir(tester, alto: 800);

      await elegirTodo(tester);
      await alcanzar(tester, campoCantidad());
      await escribir(tester, '5');
      await pulsarBoton(tester);
      await esperarRed(tester);
      await tester.pumpAndSettle();

      expect(api.de('POST', ApiConstants.transferencias).single.cuerpo, {
        'producto_id': idProducto,
        'almacen_origen_id': idSur,
        'almacen_destino_id': idNorte,
        'cantidad': '5',
      });
      expect(resultado, isTrue);
    });

    testWidgets('con el texto al 160 % no hay desbordes y el boton sigue a la '
        'mano', (tester) async {
      catalogo(fisicoDestino: '12.000');
      // Sin stock:leer no hay tarjetas de existencia: su fila "Consultando
      // existencia..." (de la base) no se parte en lineas y, con la fuente de
      // prueba (mas ancha que la real), desborda mientras carga.
      await abrir(
        tester,
        alto: 800,
        escalaTexto: 1.6,
        permisos: [
          Permisos.transferenciasCrear,
          Permisos.productosLeer,
          Permisos.almacenesLeer,
        ],
      );

      await elegirTodo(tester);
      await alcanzar(tester, campoCantidad());
      await escribir(tester, '40');
      await alcanzar(tester, find.text('Realizar transferencia'));

      // Un desborde de pantalla lanzaria una excepcion de Flutter y fallaria
      // la prueba.
      expect(tester.takeException(), isNull);
      expect(find.text('Realizar transferencia'), findsOneWidget);
    });

    testWidgets('el boton y los selectores tienen area tactil suficiente', (
      tester,
    ) async {
      await abrir(tester, alto: 800);

      for (var i = 0; i < 3; i++) {
        final selectorFinder = find.byType(CampoSeleccion).at(i);
        expect(
          tester.getSize(selectorFinder).height,
          greaterThanOrEqualTo(48),
          reason: 'selector $i',
        );
      }
      await alcanzar(tester, find.text('Realizar transferencia'));
      expect(
        tester.getSize(find.byType(ElevatedButton)).height,
        greaterThanOrEqualTo(48),
      );
    });
  });
}
