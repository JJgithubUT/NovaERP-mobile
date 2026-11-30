import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novaerpmobile/core/auth/permisos.dart';
import 'package:novaerpmobile/core/config/api_constants.dart';
import 'package:novaerpmobile/core/config/app_colors.dart';
import 'package:novaerpmobile/core/config/app_theme.dart';
import 'package:novaerpmobile/core/network/api_client.dart';
import 'package:novaerpmobile/core/widgets/lista_paginada.dart';
import 'package:novaerpmobile/models/inventario.dart';
import 'package:novaerpmobile/screens/inventory/inventario_screen.dart';
import 'package:novaerpmobile/screens/inventory/widgets/almacenes_tab.dart';
import 'package:provider/provider.dart';

import 'ayuda/api_falsa.dart';

/// Adaptador que retiene las peticiones hasta que la prueba las libera: sirve
/// para ver la pestana "a mitad de la baja" sin depender de los tiempos de red.
class _AdaptadorPausado implements HttpClientAdapter {
  _AdaptadorPausado(this._interno, {this.pausar});

  final ApiFalsa _interno;
  final liberar = Completer<void>();

  /// Que peticiones se retienen; sin esto, todas.
  final bool Function(RequestOptions)? pausar;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (pausar == null || pausar!(options)) await liberar.future;
    return _interno.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}

/// Contraste entre dos colores opacos segun WCAG (de 1 a 21). El minimo AA para
/// texto normal es 4.5.
double contraste(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final claro = la > lb ? la : lb;
  final oscuro = la > lb ? lb : la;
  return (claro + 0.05) / (oscuro + 0.05);
}

/// Color con el que se pinta de verdad un texto: el declarado mezclado con el
/// estilo por defecto del tema. Un `Text` sin color explicito hereda el gris
/// claro del tema de la app (2.2:1 sobre blanco), y eso es lo que hay que medir.
Color colorDelTexto(WidgetTester tester, Finder texto) {
  final parrafo = tester.renderObject<RenderParagraph>(
    find.descendant(of: texto, matching: find.byType(RichText)).first,
  );
  return parrafo.text.style!.color!;
}

/// HU61 - pestana de almacenes: listado con buscador y filtro de estado, menu
/// de baja con permiso y la regla del criterio CA1 (un almacen con stock
/// existente no se da de baja), contra un backend simulado y con el tema real
/// de la app.
void main() {
  late ApiFalsa api;

  /// Lo que "hay en el servidor": el listado responde segun estos datos y la
  /// baja los modifica, como el backend de verdad.
  late List<Map<String, dynamic>> almacenes;

  /// Filas de la vista de existencias por id de almacen.
  late Map<String, List<Map<String, dynamic>>> existencias;

  const soloLectura = [Permisos.almacenesLeer];
  const conBaja = [
    Permisos.almacenesLeer,
    Permisos.almacenesEliminar,
    Permisos.stockLeer,
  ];
  const bajaSinStock = [Permisos.almacenesLeer, Permisos.almacenesEliminar];

  const mensajeConStock =
      'No puede eliminarse un almacén con stock existente; primero debe '
      'vaciarse mediante transferencia o ajuste.';

  Map<String, dynamic> alm(
    String id,
    String nombre, {
    String? ubicacion,
    bool activo = true,
  }) => {'id': id, 'nombre': nombre, 'ubicacion': ubicacion, 'activo': activo};

  Map<String, dynamic> fila(
    String sku,
    String producto,
    String almacen,
    String cantidad, {
    String reservado = '0.000',
  }) => {
    'sku': sku,
    'producto': producto,
    'almacen': almacen,
    'cantidad': cantidad,
    'reservado': reservado,
    'disponible': '0.000', // no se usa: la regla mira la existencia fisica
  };

  setUp(() {
    api = ApiFalsa.instalar();
    almacenes = [
      alm('a1', 'Almacén Central', ubicacion: 'Planta Puebla'),
      alm('a2', 'Almacén Norte'),
      alm('a3', 'Bodega Vieja', ubicacion: 'Mérida, Yuc.', activo: false),
    ];
    existencias = {};

    api.en('GET', ApiConstants.almacenes, (p) {
      var filas = almacenes.where((a) {
        return switch (p.query['activo']) {
          'true' => a['activo'] == true,
          'false' => a['activo'] == false,
          _ => true,
        };
      });
      // El backend busca solo en el nombre y distingue acentos.
      final texto = p.query['search']?.toLowerCase();
      if (texto != null) {
        filas = filas.where(
          (a) => (a['nombre'] as String).toLowerCase().contains(texto),
        );
      }
      return Respuesta(200, ApiFalsa.pagina(filas.toList()));
    });
    api.en(
      'GET',
      ApiConstants.stockDisponible,
      (p) => Respuesta(
        200,
        ApiFalsa.pagina(existencias[p.query['almacen_id']] ?? const []),
      ),
    );
    // La baja logica: el almacen deja de estar activo.
    for (final id in ['a1', 'a2', 'a3']) {
      api.en('DELETE', '${ApiConstants.almacenes}$id/', (_) {
        almacenes.firstWhere((a) => a['id'] == id)['activo'] = false;
        return Respuesta(200, {'id': id, 'activo': false});
      });
    }
  });
  tearDown(ApiFalsa.restaurar);

  /// Monta la pestana como la pantalla base: dentro de un Scaffold con su boton
  /// flotante y con el tema real de la app (sus colores por defecto importan:
  /// el texto sin color explicito sale en gris claro). Devuelve la clave para
  /// llamar a `recargar()`.
  Future<GlobalKey<AlmacenesTabState>> abrir(
    WidgetTester tester, {
    Iterable<String> permisos = soloLectura,
    double escalaDeLetra = 1.0,
  }) async {
    // Pantalla de telefono.
    tester.view.physicalSize = const Size(411, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final clave = GlobalKey<AlmacenesTabState>();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: sesionConPermisos(permisos),
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (contexto, hijo) => MediaQuery(
            data: MediaQuery.of(
              contexto,
            ).copyWith(textScaler: TextScaler.linear(escalaDeLetra)),
            child: hijo!,
          ),
          home: Scaffold(
            body: AlmacenesTab(key: clave),
            floatingActionButton: FloatingActionButton(
              tooltip: 'Registrar',
              onPressed: () {},
              child: const Icon(Icons.add),
            ),
          ),
        ),
      ),
    );
    await esperarRed(tester);
    return clave;
  }

  List<Peticion> consultas() => api.de('GET', ApiConstants.almacenes);

  Future<void> elegirFiltro(WidgetTester tester, String etiqueta) async {
    await tester.tap(find.widgetWithText(ChoiceChip, etiqueta));
    await tester.pump();
    await esperarRed(tester);
  }

  /// Menu de la fila -> "Dar de baja", hasta que aparece el dialogo (o el aviso)
  /// que corresponda.
  Future<void> iniciarBaja(WidgetTester tester, String nombre) async {
    await tester.tap(find.byTooltip('Acciones de $nombre'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dar de baja'));
    await tester.pump(const Duration(milliseconds: 400));
    await esperarRed(tester);
    await tester.pump(const Duration(milliseconds: 400));
  }

  group('listado', () {
    testWidgets('muestra nombre, ubicacion o "Sin ubicación" y estado', (
      tester,
    ) async {
      await abrir(tester);

      expect(find.text('Almacén Central'), findsOneWidget);
      expect(find.text('Planta Puebla'), findsOneWidget);
      expect(find.text('Almacén Norte'), findsOneWidget);
      expect(find.text('Sin ubicación'), findsOneWidget);
      // El estado siempre va con texto (no solo color).
      expect(find.text('Activo'), findsNWidgets(2));
      // Por defecto solo los activos: el inactivo ni se pide ni se ve.
      expect(find.text('Bodega Vieja'), findsNothing);
      expect(consultas().single.query, {'page': '1', 'activo': 'true'});
    });

    testWidgets('una ubicacion de solo espacios se trata como vacia', (
      tester,
    ) async {
      almacenes[0]['ubicacion'] = '   ';
      await abrir(tester);

      expect(find.text('Sin ubicación'), findsNWidgets(2));
    });

    testWidgets('Inactivos pide activo=false y marca la fila como Inactivo', (
      tester,
    ) async {
      await abrir(tester);

      await elegirFiltro(tester, 'Inactivos');

      expect(consultas().last.query['activo'], 'false');
      expect(find.text('Bodega Vieja'), findsOneWidget);
      expect(find.text('Mérida, Yuc.'), findsOneWidget);
      expect(find.text('Inactivo'), findsOneWidget);
      expect(find.text('Almacén Central'), findsNothing);
    });

    testWidgets('Todos no manda el parametro activo y mezcla los estados', (
      tester,
    ) async {
      await abrir(tester);

      await elegirFiltro(tester, 'Todos');

      expect(consultas().last.query.containsKey('activo'), isFalse);
      expect(find.text('Almacén Central'), findsOneWidget);
      expect(find.text('Bodega Vieja'), findsOneWidget);
      expect(find.text('Activo'), findsNWidgets(2));
      expect(find.text('Inactivo'), findsOneWidget);
    });

    testWidgets('el filtro vigente se ve seleccionado y volver a tocarlo no '
        'repite la consulta', (tester) async {
      await abrir(tester);

      bool seleccionado(String etiqueta) => tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, etiqueta))
          .selected;
      expect(seleccionado('Activos'), isTrue);
      expect(seleccionado('Inactivos'), isFalse);
      expect(seleccionado('Todos'), isFalse);

      await elegirFiltro(tester, 'Activos');
      expect(consultas(), hasLength(1));

      await elegirFiltro(tester, 'Todos');
      expect(seleccionado('Todos'), isTrue);
      expect(seleccionado('Activos'), isFalse);
    });

    testWidgets('las pastillas se pueden tocar con el pulgar', (tester) async {
      await abrir(tester);

      for (final etiqueta in ['Activos', 'Inactivos', 'Todos']) {
        final tamano = tester.getSize(
          find.widgetWithText(ChoiceChip, etiqueta),
        );
        expect(tamano.height, greaterThanOrEqualTo(40), reason: etiqueta);
      }
    });

    testWidgets('nombres y ubicaciones largos no desbordan la fila', (
      tester,
    ) async {
      almacenes[0]['nombre'] = 'Almacén ${'central ' * 28}';
      almacenes[0]['ubicacion'] = 'Calle ${'larga ' * 33}';
      await abrir(tester, permisos: conBaja);

      expect(tester.takeException(), isNull);
      // Los dos almacenes activos conservan su menu.
      expect(find.byType(PopupMenuButton<String>), findsNWidgets(2));
    });

    testWidgets('deja margen inferior para que el boton flotante no tape la '
        'ultima fila', (tester) async {
      await abrir(tester);

      final lista = tester.widget<ListView>(
        find.descendant(
          of: find.byType(ListaPaginada<Almacen>),
          matching: find.byType(ListView),
        ),
      );
      expect(lista.padding, const EdgeInsets.only(bottom: 88));
    });

    testWidgets('al llegar al final de la lista pide la pagina siguiente', (
      tester,
    ) async {
      api.en('GET', ApiConstants.almacenes, (p) {
        final pagina = int.parse(p.query['page']!);
        return Respuesta(
          200,
          ApiFalsa.pagina(
            [
              for (var i = 0; i < (pagina == 1 ? 20 : 1); i++)
                alm('p$pagina-$i', 'Bodega $pagina-$i'),
            ],
            paginaActual: pagina,
            numPaginas: 2,
            total: 21,
          ),
        );
      });
      await abrir(tester);
      expect(consultas(), hasLength(1));

      await tester.fling(find.byType(ListView), const Offset(0, -3000), 2000);
      await tester.pump();
      await esperarRed(tester);

      expect(consultas(), hasLength(2));
      expect(consultas().last.query['page'], '2');
      await tester.fling(find.byType(ListView), const Offset(0, -3000), 2000);
      await tester.pump();
      expect(find.text('Bodega 2-0'), findsOneWidget);
    });
  });

  group('busqueda', () {
    testWidgets('espera 350 ms antes de consultar y busca por nombre', (
      tester,
    ) async {
      await abrir(tester);

      await tester.enterText(find.byType(TextField), '  central ');
      await tester.pump(const Duration(milliseconds: 100));
      // Antes de la pausa no se pide nada nuevo.
      expect(consultas(), hasLength(1));

      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);

      expect(consultas(), hasLength(2));
      expect(consultas().last.query['search'], 'central');
      expect(consultas().last.query['activo'], 'true');
      expect(find.text('Almacén Central'), findsOneWidget);
      expect(find.text('Almacén Norte'), findsNothing);
    });

    testWidgets('teclear de corrido cuenta una sola consulta', (tester) async {
      await abrir(tester);

      for (final texto in ['n', 'no', 'nor', 'nort']) {
        await tester.enterText(find.byType(TextField), texto);
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);

      expect(consultas(), hasLength(2));
      expect(consultas().last.query['search'], 'nort');
    });

    testWidgets('la accion buscar del teclado consulta de inmediato', (
      tester,
    ) async {
      await abrir(tester);

      await tester.enterText(find.byType(TextField), 'norte');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await esperarRed(tester);

      expect(consultas().last.query['search'], 'norte');
      expect(find.text('Almacén Norte'), findsOneWidget);
    });

    testWidgets(
      'el boton limpiar borra el texto y vuelve a la lista completa',
      (tester) async {
        await abrir(tester);
        // Sin texto no hay boton para limpiar.
        expect(find.byTooltip('Limpiar búsqueda'), findsNothing);

        await tester.enterText(find.byType(TextField), 'norte');
        await tester.pump(const Duration(milliseconds: 400));
        await esperarRed(tester);
        expect(find.text('Almacén Central'), findsNothing);

        await tester.tap(find.byTooltip('Limpiar búsqueda'));
        await tester.pump();
        await esperarRed(tester);

        expect(consultas().last.query.containsKey('search'), isFalse);
        expect(find.text('Almacén Central'), findsOneWidget);
        expect(find.byTooltip('Limpiar búsqueda'), findsNothing);
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          isEmpty,
        );
      },
    );

    testWidgets(
      'limpiar antes de que corra la pausa no deja el boton colgado',
      (tester) async {
        await abrir(tester);

        await tester.enterText(find.byType(TextField), 'nor');
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byTooltip('Limpiar búsqueda'), findsOneWidget);

        await tester.tap(find.byTooltip('Limpiar búsqueda'));
        await tester.pump(const Duration(milliseconds: 500));
        await esperarRed(tester);

        expect(find.byTooltip('Limpiar búsqueda'), findsNothing);
        // Nunca se aplico la busqueda: no hubo consulta de mas.
        expect(consultas(), hasLength(1));
      },
    );

    testWidgets('el filtro de estado y la busqueda se combinan', (
      tester,
    ) async {
      await abrir(tester);

      await tester.enterText(find.byType(TextField), 'bodega');
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);
      expect(
        find.textContaining('No se encontraron almacenes activos'),
        findsOneWidget,
      );

      await elegirFiltro(tester, 'Inactivos');

      expect(consultas().last.query['search'], 'bodega');
      expect(consultas().last.query['activo'], 'false');
      expect(find.text('Bodega Vieja'), findsOneWidget);
    });

    testWidgets('sin resultados explica que la busqueda distingue acentos', (
      tester,
    ) async {
      await abrir(tester);

      // "almacen" sin tilde no encuentra "Almacén": el backend distingue.
      await tester.enterText(find.byType(TextField), 'almacen');
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);

      expect(
        find.text(
          'No se encontraron almacenes activos para «almacen». '
          'La búsqueda distingue acentos.',
        ),
        findsOneWidget,
      );
    });
  });

  group('estados de la lista', () {
    testWidgets('sin almacenes activos lo dice', (tester) async {
      almacenes.clear();
      await abrir(tester);

      expect(find.text('No hay almacenes activos'), findsOneWidget);
    });

    testWidgets('sin inactivos y sin ningun almacen, cada filtro su mensaje', (
      tester,
    ) async {
      almacenes.clear();
      await abrir(tester);

      await elegirFiltro(tester, 'Inactivos');
      expect(find.text('No hay almacenes inactivos'), findsOneWidget);

      await elegirFiltro(tester, 'Todos');
      expect(find.text('Aún no hay almacenes registrados'), findsOneWidget);
    });

    testWidgets('si falla la consulta: texto propio y Reintentar', (
      tester,
    ) async {
      var fallar = true;
      api.en('GET', ApiConstants.almacenes, (_) {
        return fallar
            ? const Respuesta(500, {'detail': 'Traceback...'})
            : Respuesta(200, ApiFalsa.pagina([almacenes.first]));
      });
      await abrir(tester);

      expect(
        find.text('No fue posible consultar los almacenes.'),
        findsOneWidget,
      );
      expect(find.text('Intente de nuevo en unos minutos.'), findsOneWidget);
      expect(find.text('Reintentar'), findsOneWidget);
      expect(find.textContaining('Traceback'), findsNothing);
      // Los filtros no dependen de la lista: siguen disponibles.
      expect(find.byType(TextField), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Todos'), findsOneWidget);

      fallar = false;
      await tester.tap(find.text('Reintentar'));
      await tester.pump();
      await esperarRed(tester);

      expect(find.text('Almacén Central'), findsOneWidget);
      expect(find.text('Reintentar'), findsNothing);
    });

    testWidgets('sin red tampoco se filtra la URL tecnica', (tester) async {
      api.en('GET', ApiConstants.almacenes, (_) {
        throw DioException(
          requestOptions: RequestOptions(path: ApiConstants.almacenes),
          type: DioExceptionType.connectionError,
        );
      });
      await abrir(tester);

      expect(
        find.text('No fue posible consultar los almacenes.'),
        findsOneWidget,
      );
      expect(
        find.text(
          'No se pudo conectar con el servidor. Revise su conexión e intente '
          'de nuevo.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Destino'), findsNothing);
    });

    testWidgets('403: Sin permiso para ver esto, sin Reintentar', (
      tester,
    ) async {
      api.responde('GET', ApiConstants.almacenes, {
        'detail': 'No cuenta con permisos para esta operacion',
        'permiso_requerido': 'inventario:almacenes:leer',
      }, estado: 403);
      await abrir(tester);

      expect(find.text('Sin permiso para ver esto'), findsOneWidget);
      expect(find.text('Reintentar'), findsNothing);
    });
  });

  group('menu de acciones', () {
    testWidgets('sin almacenes:eliminar ninguna fila trae menu', (
      tester,
    ) async {
      await abrir(tester);

      expect(find.byType(PopupMenuButton<String>), findsNothing);
      expect(find.text('Dar de baja'), findsNothing);
    });

    testWidgets('con el permiso, solo los almacenes activos traen menu', (
      tester,
    ) async {
      await abrir(tester, permisos: conBaja);
      await elegirFiltro(tester, 'Todos');

      expect(find.byTooltip('Acciones de Almacén Central'), findsOneWidget);
      expect(find.byTooltip('Acciones de Almacén Norte'), findsOneWidget);
      // El inactivo no se puede reactivar ni volver a dar de baja.
      expect(find.text('Bodega Vieja'), findsOneWidget);
      expect(find.byTooltip('Acciones de Bodega Vieja'), findsNothing);
      expect(find.byType(PopupMenuButton<String>), findsNWidgets(2));
    });

    testWidgets('el menu es tocable y ofrece Dar de baja', (tester) async {
      await abrir(tester, permisos: conBaja);

      final boton = find.byTooltip('Acciones de Almacén Central');
      expect(tester.getSize(boton).shortestSide, greaterThanOrEqualTo(40));

      await tester.tap(boton);
      await tester.pumpAndSettle();

      expect(find.text('Dar de baja'), findsOneWidget);
      expect(api.de('DELETE', '${ApiConstants.almacenes}a1/'), isEmpty);
    });
  });

  group('baja protegida (criterio: no se elimina un almacen con stock)', () {
    testWidgets('sin permiso de stock avisa y no consulta ni da de baja', (
      tester,
    ) async {
      await abrir(tester, permisos: bajaSinStock);

      await tester.tap(find.byTooltip('Acciones de Almacén Central'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dar de baja'));
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);

      expect(
        find.text(
          'No se puede verificar el stock de este almacén: falta el permiso '
          'de consulta de stock.',
        ),
        findsOneWidget,
      );
      expect(api.de('GET', ApiConstants.stockDisponible), isEmpty);
      expect(api.peticiones.where((p) => p.metodo == 'DELETE'), isEmpty);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('con stock muestra el mensaje exacto del criterio y no envia '
        'ninguna baja', (tester) async {
      existencias['a1'] = [
        fila('EJ-001', 'Bomba centrífuga 1/2 HP', 'Almacén Central', '35.000'),
        // Reservado = todo lo fisico: sigue habiendo stock fisico atrapado.
        fila(
          'EJ-002',
          'Válvula de bola',
          'Almacén Central',
          '3.000',
          reservado: '3.000',
        ),
        fila('EJ-003', 'Producto vacío', 'Almacén Central', '0.000'),
      ];
      await abrir(tester, permisos: conBaja);

      await iniciarBaja(tester, 'Almacén Central');

      expect(find.text(mensajeConStock), findsOneWidget);
      expect(find.text('No se puede dar de baja'), findsOneWidget);
      expect(find.text('Existencias en «Almacén Central»'), findsOneWidget);
      // Los productos con existencia, con su cantidad fisica...
      expect(find.text('Bomba centrífuga 1/2 HP'), findsOneWidget);
      expect(find.text('EJ-001'), findsOneWidget);
      expect(find.text('35'), findsOneWidget);
      expect(find.text('Válvula de bola'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      // ...y sin el que esta en cero.
      expect(find.text('Producto vacío'), findsNothing);
      // Es solo informativo: no hay confirmacion ni peticion de baja.
      expect(find.text('Entendido'), findsOneWidget);
      expect(find.text('Cancelar'), findsNothing);
      expect(find.text('Dar de baja el almacén'), findsNothing);
      expect(api.peticiones.where((p) => p.metodo == 'DELETE'), isEmpty);

      // Se consulto el stock de ESE almacen.
      final consulta = api.de('GET', ApiConstants.stockDisponible).single;
      expect(consulta.query['almacen_id'], 'a1');
    });

    testWidgets('despues de Entendido el menu vuelve a estar disponible', (
      tester,
    ) async {
      existencias['a1'] = [
        fila('EJ-001', 'Bomba centrífuga 1/2 HP', 'Almacén Central', '35.000'),
      ];
      await abrir(tester, permisos: conBaja);
      await iniciarBaja(tester, 'Almacén Central');

      await tester.tap(find.text('Entendido'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(
        tester
            .widget<PopupMenuButton<String>>(
              find.byType(PopupMenuButton<String>).first,
            )
            .enabled,
        isTrue,
      );
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(almacenes[0]['activo'], isTrue);
    });

    testWidgets('con muchos productos el aviso se puede recorrer', (
      tester,
    ) async {
      existencias['a1'] = [
        for (var i = 1; i <= 40; i++)
          fila('SKU-$i', 'Producto $i', 'Almacén Central', '$i.000'),
      ];
      await abrir(tester, permisos: conBaja);

      await iniciarBaja(tester, 'Almacén Central');

      expect(find.text(mensajeConStock), findsOneWidget);
      expect(tester.takeException(), isNull);
      // El boton sigue a la mano aunque la lista sea larga.
      expect(find.text('Entendido'), findsOneWidget);
    });

    testWidgets('con cientos de productos lista los primeros 50 y resume el '
        'resto', (tester) async {
      existencias['a1'] = [
        for (var i = 1; i <= 60; i++)
          fila('SKU-$i', 'Producto $i', 'Almacén Central', '$i.000'),
      ];
      await abrir(tester, permisos: conBaja);

      await iniciarBaja(tester, 'Almacén Central');

      expect(tester.takeException(), isNull);
      expect(find.text(mensajeConStock), findsOneWidget);
      expect(find.text('Producto 1'), findsOneWidget);
      expect(find.text('Producto 50'), findsOneWidget);
      expect(find.text('Producto 51'), findsNothing);
      expect(find.text('y 10 productos más con existencias.'), findsOneWidget);
      // Sigue siendo un aviso: sin baja y con su boton.
      expect(find.text('Entendido'), findsOneWidget);
      expect(api.peticiones.where((p) => p.metodo == 'DELETE'), isEmpty);
    });

    testWidgets('el resumen del resto concuerda en singular', (tester) async {
      existencias['a1'] = [
        for (var i = 1; i <= 51; i++)
          fila('SKU-$i', 'Producto $i', 'Almacén Central', '$i.000'),
      ];
      await abrir(tester, permisos: conBaja);

      await iniciarBaja(tester, 'Almacén Central');

      expect(find.text('y 1 producto más con existencias.'), findsOneWidget);
    });

    testWidgets('hasta 50 productos se listan todos y no hay resumen', (
      tester,
    ) async {
      existencias['a1'] = [
        for (var i = 1; i <= 50; i++)
          fila('SKU-$i', 'Producto $i', 'Almacén Central', '$i.000'),
      ];
      await abrir(tester, permisos: conBaja);

      await iniciarBaja(tester, 'Almacén Central');

      expect(find.text('Producto 50'), findsOneWidget);
      expect(find.textContaining('más con existencias'), findsNothing);
    });

    testWidgets('sin existencias distintas de cero se confirma y se da de '
        'baja', (tester) async {
      existencias['a1'] = [
        fila('EJ-003', 'Producto vacío', 'Almacén Central', '0.000'),
      ];
      await abrir(tester, permisos: conBaja);

      await iniciarBaja(tester, 'Almacén Central');

      expect(find.text('Dar de baja el almacén'), findsOneWidget);
      expect(
        find.text(
          '«Almacén Central» dejará de estar disponible para operar. '
          'No se puede reactivar desde la app.',
        ),
        findsOneWidget,
      );
      expect(find.text(mensajeConStock), findsNothing);
      expect(find.text('Cancelar'), findsOneWidget);
      // Todavia no se envio nada.
      expect(api.de('DELETE', '${ApiConstants.almacenes}a1/'), isEmpty);
    });

    testWidgets('baja exitosa: DELETE a la ruta correcta, aviso y lista '
        'recargada', (tester) async {
      await abrir(tester, permisos: conBaja);
      expect(find.text('Almacén Norte'), findsOneWidget);
      expect(consultas(), hasLength(1));

      await iniciarBaja(tester, 'Almacén Norte');
      await tester.tap(find.widgetWithText(TextButton, 'Dar de baja'));
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);
      await tester.pump(const Duration(milliseconds: 400));

      expect(api.de('DELETE', '${ApiConstants.almacenes}a2/'), hasLength(1));
      expect(find.text('Almacén dado de baja.'), findsOneWidget);
      // La lista se volvio a pedir y el almacen ya no esta entre los activos.
      expect(consultas(), hasLength(2));
      expect(consultas().last.query['activo'], 'true');
      expect(find.text('Almacén Norte'), findsNothing);
      expect(find.text('Almacén Central'), findsOneWidget);
      // Y el menu quedo libre otra vez.
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(
        tester
            .widget<PopupMenuButton<String>>(
              find.byType(PopupMenuButton<String>).first,
            )
            .enabled,
        isTrue,
      );
    });

    testWidgets('si mientras se confirma entra stock al almacen, no se envia la '
        'baja: se vuelve a comprobar justo antes', (tester) async {
      existencias['a2'] = const [];
      await abrir(tester, permisos: conBaja);
      await iniciarBaja(tester, 'Almacén Norte');
      expect(find.text('Dar de baja el almacén'), findsOneWidget);

      // El usuario tarda en decidir y otra persona registra una entrada de 10.
      existencias['a2'] = [
        fila('EJ-001', 'Producto nuevo', 'Almacén Norte', '10.000'),
      ];
      await tester.tap(find.widgetWithText(TextButton, 'Dar de baja'));
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);
      await tester.pump(const Duration(milliseconds: 400));

      // La baja NO sale y se explica por que (con el stock a la vista).
      expect(api.de('DELETE', '${ApiConstants.almacenes}a2/'), isEmpty);
      expect(almacenes[1]['activo'], isTrue);
      expect(find.text('No se puede dar de baja'), findsOneWidget);
      expect(find.text(mensajeConStock), findsOneWidget);
      expect(find.text('Producto nuevo'), findsOneWidget);
      expect(find.text('Almacén dado de baja.'), findsNothing);
      // Dos consultas de existencias: la de antes y la de justo antes del DELETE.
      expect(api.de('GET', ApiConstants.stockDisponible), hasLength(2));
    });

    testWidgets('los avisos dicen que el nombre queda reservado y que un '
        'producto descontinuado no se puede vaciar', (tester) async {
      await abrir(tester, permisos: conBaja);
      await iniciarBaja(tester, 'Almacén Norte');
      expect(
        find.text(
          'Su nombre seguirá reservado: no podrá usarse en otro almacén.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();

      existencias['a1'] = [
        fila('EJ-001', 'Producto viejo', 'Almacén Central', '5.000'),
      ];
      await iniciarBaja(tester, 'Almacén Central');
      expect(find.text(mensajeConStock), findsOneWidget);
      expect(
        find.textContaining('Si alguno de esos productos está descontinuado'),
        findsOneWidget,
      );
    });

    testWidgets('en la vista Todos la fila dada de baja pasa a Inactivo y '
        'pierde el menu', (tester) async {
      await abrir(tester, permisos: conBaja);
      await elegirFiltro(tester, 'Todos');
      expect(find.text('Inactivo'), findsOneWidget);

      await iniciarBaja(tester, 'Almacén Norte');
      await tester.tap(find.widgetWithText(TextButton, 'Dar de baja'));
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Inactivo'), findsNWidgets(2));
      expect(find.byTooltip('Acciones de Almacén Norte'), findsNothing);
      expect(find.byTooltip('Acciones de Almacén Central'), findsOneWidget);
    });

    testWidgets('cancelar la confirmacion no envia la baja', (tester) async {
      await abrir(tester, permisos: conBaja);

      await iniciarBaja(tester, 'Almacén Norte');
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(api.peticiones.where((p) => p.metodo == 'DELETE'), isEmpty);
      expect(find.text('Almacén dado de baja.'), findsNothing);
      expect(almacenes[1]['activo'], isTrue);
      // La lista no se recarga por nada.
      expect(consultas(), hasLength(1));
    });

    testWidgets('cerrar la confirmacion tocando fuera tambien cancela', (
      tester,
    ) async {
      await abrir(tester, permisos: conBaja);

      await iniciarBaja(tester, 'Almacén Norte');
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(api.peticiones.where((p) => p.metodo == 'DELETE'), isEmpty);
    });

    testWidgets('si la baja falla: criterio y causa, la lista no cambia y se '
        'puede reintentar', (tester) async {
      var intentos = 0;
      api.en('DELETE', '${ApiConstants.almacenes}a2/', (_) {
        intentos++;
        if (intentos == 1) {
          return const Respuesta(500, {'detail': 'Traceback...'});
        }
        almacenes[1]['activo'] = false;
        return const Respuesta(200, {'id': 'a2', 'activo': false});
      });
      await abrir(tester, permisos: conBaja);

      await iniciarBaja(tester, 'Almacén Norte');
      await tester.tap(find.widgetWithText(TextButton, 'Dar de baja'));
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);
      await tester.pump(const Duration(milliseconds: 400));

      expect(
        find.text(
          'No fue posible dar de baja el almacén.\n'
          'Intente de nuevo en unos minutos.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Traceback'), findsNothing);
      expect(find.text('Almacén dado de baja.'), findsNothing);
      expect(find.text('Almacén Norte'), findsOneWidget);
      expect(consultas(), hasLength(1));
      expect(find.byType(LinearProgressIndicator), findsNothing);

      // Reintento: ahora si. El aviso de exito no espera a que se acabe el de
      // error (6 s): lo reemplaza.
      await iniciarBaja(tester, 'Almacén Norte');
      await tester.tap(find.widgetWithText(TextButton, 'Dar de baja'));
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);
      await tester.pump(const Duration(milliseconds: 400));

      expect(intentos, 2);
      expect(find.text('Almacén dado de baja.'), findsOneWidget);
      expect(find.textContaining('No fue posible dar de baja'), findsNothing);
      expect(find.text('Almacén Norte'), findsNothing);
    });

    testWidgets('sin permiso en el servidor (403) la baja explica la causa', (
      tester,
    ) async {
      api.responde('DELETE', '${ApiConstants.almacenes}a2/', {
        'detail': 'No cuenta con permisos para esta operacion',
        'permiso_requerido': 'inventario:almacenes:eliminar',
      }, estado: 403);
      await abrir(tester, permisos: conBaja);

      await iniciarBaja(tester, 'Almacén Norte');
      await tester.tap(find.widgetWithText(TextButton, 'Dar de baja'));
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);
      await tester.pump(const Duration(milliseconds: 400));

      expect(
        find.text(
          'No fue posible dar de baja el almacén.\n'
          'No cuenta con permisos para esta operación.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('si el almacen ya no existe (404) avisa y recarga la lista', (
      tester,
    ) async {
      api.responde('DELETE', '${ApiConstants.almacenes}a2/', {
        'detail': 'No encontrado',
      }, estado: 404);
      await abrir(tester, permisos: conBaja);

      await iniciarBaja(tester, 'Almacén Norte');
      await tester.tap(find.widgetWithText(TextButton, 'Dar de baja'));
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);
      await tester.pump(const Duration(milliseconds: 400));

      expect(
        find.text('No fue posible dar de baja el almacén.\nNo encontrado'),
        findsOneWidget,
      );
      expect(consultas(), hasLength(2));
    });

    testWidgets('si no se pueden consultar las existencias no se da de baja', (
      tester,
    ) async {
      api.responde('GET', ApiConstants.stockDisponible, {
        'detail': 'boom',
      }, estado: 500);
      await abrir(tester, permisos: conBaja);

      await iniciarBaja(tester, 'Almacén Norte');

      expect(
        find.text(
          'No fue posible dar de baja el almacén.\n'
          'Intente de nuevo en unos minutos.',
        ),
        findsOneWidget,
      );
      // Sin poder comprobar el criterio, ni siquiera se pide confirmacion.
      expect(find.byType(AlertDialog), findsNothing);
      expect(api.peticiones.where((p) => p.metodo == 'DELETE'), isEmpty);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(
        tester
            .widget<PopupMenuButton<String>>(
              find.byType(PopupMenuButton<String>).first,
            )
            .enabled,
        isTrue,
      );
    });

    testWidgets('sin red al consultar las existencias tampoco se da de baja', (
      tester,
    ) async {
      api.en('GET', ApiConstants.stockDisponible, (_) {
        throw DioException(
          requestOptions: RequestOptions(path: ApiConstants.stockDisponible),
          type: DioExceptionType.connectionError,
        );
      });
      await abrir(tester, permisos: conBaja);

      await iniciarBaja(tester, 'Almacén Norte');

      expect(
        find.text(
          'No fue posible dar de baja el almacén.\n'
          'No se pudo conectar con el servidor. Revise su conexión e '
          'intente de nuevo.',
        ),
        findsOneWidget,
      );
      expect(api.peticiones.where((p) => p.metodo == 'DELETE'), isEmpty);
    });

    testWidgets('mientras verifica el stock hay barra de progreso y no se '
        'puede iniciar otra baja', (tester) async {
      await abrir(tester, permisos: conBaja);
      final pausado = _AdaptadorPausado(api);
      ApiClient.instancia.adaptadorParaPruebas = pausado;

      await tester.tap(find.byTooltip('Acciones de Almacén Central'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dar de baja'));
      await tester.pump(const Duration(milliseconds: 400));

      // La consulta de existencias esta en vuelo.
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      for (final menu in tester.widgetList<PopupMenuButton<String>>(
        find.byType(PopupMenuButton<String>),
      )) {
        expect(menu.enabled, isFalse);
      }
      await tester.tap(
        find.byTooltip('Acciones de Almacén Norte'),
        warnIfMissed: false,
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Dar de baja'), findsNothing);

      pausado.liberar.complete();
      await esperarRed(tester);
      await tester.pump(const Duration(milliseconds: 400));

      // Sin stock: se llega a la confirmacion, de una sola baja.
      expect(find.text('Dar de baja el almacén'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(api.de('GET', ApiConstants.stockDisponible), hasLength(1));
    });

    testWidgets('mientras se envia la baja sigue la barra y el menu queda '
        'bloqueado: una sola baja', (tester) async {
      await abrir(tester, permisos: conBaja);
      await iniciarBaja(tester, 'Almacén Norte');

      // Desde aqui la baja queda en vuelo hasta que la prueba la libere.
      final pausado = _AdaptadorPausado(api);
      ApiClient.instancia.adaptadorParaPruebas = pausado;
      await tester.tap(find.widgetWithText(TextButton, 'Dar de baja'));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      for (final menu in tester.widgetList<PopupMenuButton<String>>(
        find.byType(PopupMenuButton<String>),
      )) {
        expect(menu.enabled, isFalse);
      }
      await tester.tap(
        find.byTooltip('Acciones de Almacén Central'),
        warnIfMissed: false,
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Dar de baja'), findsNothing);

      pausado.liberar.complete();
      await esperarRed(tester);
      await tester.pump(const Duration(milliseconds: 400));

      expect(api.de('DELETE', '${ApiConstants.almacenes}a2/'), hasLength(1));
      // La consulta de antes del dialogo y la de justo antes del DELETE.
      expect(api.de('GET', ApiConstants.stockDisponible), hasLength(2));
      expect(find.text('Almacén dado de baja.'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });
  });

  group('recarga y estado', () {
    testWidgets('recargar() vuelve a pedir la primera pagina con los filtros '
        'vigentes', (tester) async {
      final clave = await abrir(tester);
      await elegirFiltro(tester, 'Inactivos');
      expect(consultas(), hasLength(2));

      clave.currentState!.recargar();
      await tester.pump();
      await esperarRed(tester);

      expect(consultas(), hasLength(3));
      expect(consultas().last.query, {'page': '1', 'activo': 'false'});
      expect(find.text('Bodega Vieja'), findsOneWidget);
    });

    testWidgets('un almacen registrado desde fuera aparece al recargar()', (
      tester,
    ) async {
      final clave = await abrir(tester);
      expect(find.text('Bodega Nueva'), findsNothing);

      almacenes.add(alm('a9', 'Bodega Nueva', ubicacion: 'Tijuana'));
      clave.currentState!.recargar();
      await tester.pump();
      await esperarRed(tester);

      expect(find.text('Bodega Nueva'), findsOneWidget);
      expect(find.text('Tijuana'), findsOneWidget);
    });

    testWidgets('recargar() tras un error de carga vuelve a intentar', (
      tester,
    ) async {
      var fallar = true;
      api.en('GET', ApiConstants.almacenes, (_) {
        return fallar
            ? const Respuesta(500, {'detail': 'boom'})
            : Respuesta(200, ApiFalsa.pagina([almacenes.first]));
      });
      final clave = await abrir(tester);
      expect(
        find.text('No fue posible consultar los almacenes.'),
        findsOneWidget,
      );

      fallar = false;
      clave.currentState!.recargar();
      await tester.pump();
      await esperarRed(tester);

      expect(find.text('Almacén Central'), findsOneWidget);
    });

    testWidgets('conserva filtro y busqueda al cambiar de pestana', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(411, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: sesionConPermisos(soloLectura),
          child: MaterialApp(
            theme: AppTheme.lightTheme,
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
                    AlmacenesTab(),
                    Center(child: Text('otra pestana')),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await esperarRed(tester);
      await elegirFiltro(tester, 'Todos');
      await tester.enterText(find.byType(TextField), 'vieja');
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);
      final antes = consultas().length;

      // Un campo con el foco mantiene viva su pagina por si solo (lo hace
      // EditableText): se suelta el foco para medir el keep alive de la
      // pestana y no ese efecto.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();

      await tester.tap(find.text('B'));
      await tester.pumpAndSettle();
      expect(find.text('otra pestana'), findsOneWidget);
      await tester.tap(find.text('A'));
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Todos'))
            .selected,
        isTrue,
      );
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'vieja',
      );
      expect(find.text('Bodega Vieja'), findsOneWidget);
      // Y no volvio a pedir nada solo por cambiar de pestana.
      expect(consultas(), hasLength(antes));
    });
  });

  group('regla del criterio (logica pura)', () {
    StockDisponible stock(
      String cantidad, {
      String reservado = '0.000',
      String sku = 'EJ-001',
    }) => StockDisponible(
      sku: sku,
      producto: 'Producto $sku',
      almacen: 'Almacén Central',
      cantidad: cantidad,
      reservado: reservado,
      disponible: '0.000', // no se usa: la regla mira la existencia fisica
    );

    test('sin filas no hay nada que impida la baja', () {
      expect(existenciasQueImpidenLaBaja(const <StockDisponible>[]), isEmpty);
    });

    test('una existencia fisica positiva la impide', () {
      final filas = [stock('35.000')];

      expect(existenciasQueImpidenLaBaja(filas), filas);
    });

    test('una existencia diminuta tambien cuenta', () {
      expect(existenciasQueImpidenLaBaja([stock('0.001')]), hasLength(1));
    });

    test('las filas en cero no la impiden, ni con la notacion cientifica del '
        'backend', () {
      for (final cero in ['0.000', '0', '0.0', '0E-7']) {
        expect(
          existenciasQueImpidenLaBaja([stock(cero)]),
          isEmpty,
          reason: 'cantidad "$cero"',
        );
      }
    });

    test('lo reservado no libera el almacen: cuenta la existencia fisica', () {
      // 3 fisicas, 3 reservadas, 0 disponibles: el stock sigue ahi.
      final fila = stock('3.000', reservado: '3.000');

      expect(existenciasQueImpidenLaBaja([fila]), [fila]);
    });

    test('un saldo negativo no es stock existente', () {
      expect(existenciasQueImpidenLaBaja([stock('-2.000')]), isEmpty);
    });

    test('devuelve solo las que la impiden y en el mismo orden', () {
      final a = stock('5.000', sku: 'A');
      final b = stock('0.000', sku: 'B');
      final c = stock('12.500', sku: 'C');

      expect(existenciasQueImpidenLaBaja([a, b, c]), [a, c]);
    });
  });

  group('carga de la lista', () {
    testWidgets('mientras llega la primera pagina muestra el indicador y los '
        'filtros ya estan a la mano', (tester) async {
      final pausado = _AdaptadorPausado(api);
      ApiClient.instancia.adaptadorParaPruebas = pausado;

      await abrir(tester);

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Almacén Central'), findsNothing);
      // El buscador y los filtros viven fuera de la lista: no esperan datos.
      expect(find.byType(TextField), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Activos'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Todos'), findsOneWidget);

      pausado.liberar.complete();
      await esperarRed(tester);

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Almacén Central'), findsOneWidget);
    });

    testWidgets('la respuesta tardia de un filtro anterior no pisa la lista', (
      tester,
    ) async {
      // La consulta de Activos queda en vuelo y el usuario cambia a Inactivos
      // antes de que llegue: solo debe verse lo ultimo que pidio.
      final pausado = _AdaptadorPausado(api);
      ApiClient.instancia.adaptadorParaPruebas = pausado;
      await abrir(tester);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Inactivos'));
      await tester.pump();

      pausado.liberar.complete();
      await esperarRed(tester);

      expect(consultas().map((p) => p.query['activo']), ['true', 'false']);
      expect(find.text('Bodega Vieja'), findsOneWidget);
      expect(find.text('Almacén Central'), findsNothing);
      expect(find.text('Almacén Norte'), findsNothing);
    });
  });

  group('si la pestana desaparece a mitad de un flujo', () {
    /// La pestana dentro de un interruptor: apagarlo la desmonta, como ocurre
    /// al cerrar sesion (un 401 devuelve al login) con una baja en curso.
    Future<ValueNotifier<bool>> abrirConInterruptor(WidgetTester tester) async {
      tester.view.physicalSize = const Size(411, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final visible = ValueNotifier<bool>(true);
      addTearDown(visible.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: sesionConPermisos(conBaja),
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: ValueListenableBuilder<bool>(
                valueListenable: visible,
                builder: (_, mostrar, _) =>
                    mostrar ? const AlmacenesTab() : const SizedBox(),
              ),
            ),
          ),
        ),
      );
      await esperarRed(tester);
      return visible;
    }

    testWidgets('mientras verifica el stock: al llegar la respuesta no truena '
        'ni pide la baja', (tester) async {
      final visible = await abrirConInterruptor(tester);
      final pausado = _AdaptadorPausado(api);
      ApiClient.instancia.adaptadorParaPruebas = pausado;

      await tester.tap(find.byTooltip('Acciones de Almacén Norte'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dar de baja'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      // La pestana se desmonta con la consulta de existencias en vuelo.
      visible.value = false;
      await tester.pump();
      expect(find.byType(AlmacenesTab), findsNothing);

      pausado.liberar.complete();
      await esperarRed(tester);
      await tester.pump(const Duration(milliseconds: 400));

      expect(tester.takeException(), isNull);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(api.peticiones.where((p) => p.metodo == 'DELETE'), isEmpty);
    });

    testWidgets('con la confirmacion abierta: aceptar ya no da de baja ni '
        'truena', (tester) async {
      final visible = await abrirConInterruptor(tester);
      await iniciarBaja(tester, 'Almacén Norte');
      expect(find.text('Dar de baja el almacén'), findsOneWidget);

      visible.value = false;
      await tester.pump();
      expect(find.byType(AlmacenesTab), findsNothing);
      // El dialogo es una ruta aparte: sigue abierto sobre la pantalla.
      expect(find.text('Dar de baja el almacén'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Dar de baja'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(AlertDialog), findsNothing);
      expect(api.peticiones.where((p) => p.metodo == 'DELETE'), isEmpty);
    });

    testWidgets('con la baja en vuelo: al llegar la respuesta no truena', (
      tester,
    ) async {
      final visible = await abrirConInterruptor(tester);
      await iniciarBaja(tester, 'Almacén Norte');
      // Solo el DELETE queda en vuelo: la comprobacion de existencias de justo
      // antes de enviarlo pasa sin esperar.
      final pausado = _AdaptadorPausado(
        api,
        pausar: (o) => o.method == 'DELETE',
      );
      ApiClient.instancia.adaptadorParaPruebas = pausado;
      await tester.tap(find.widgetWithText(TextButton, 'Dar de baja'));
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      visible.value = false;
      await tester.pump();
      pausado.liberar.complete();
      await esperarRed(tester);
      await tester.pump(const Duration(milliseconds: 400));

      // La baja si salio (ya estaba en vuelo); no queda nada por pintar.
      expect(api.de('DELETE', '${ApiConstants.almacenes}a2/'), hasLength(1));
      expect(tester.takeException(), isNull);
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('un solo envio de la baja', () {
    testWidgets('dos toques seguidos en "Dar de baja" del dialogo mandan una '
        'sola baja', (tester) async {
      await abrir(tester, permisos: conBaja);
      await iniciarBaja(tester, 'Almacén Norte');

      final confirmar = find.widgetWithText(TextButton, 'Dar de baja');
      await tester.tap(confirmar);
      // El dialogo todavia se esta cerrando cuando llega el segundo toque.
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(confirmar, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);
      await tester.pump(const Duration(milliseconds: 400));

      expect(tester.takeException(), isNull);
      expect(api.de('DELETE', '${ApiConstants.almacenes}a2/'), hasLength(1));
      expect(find.text('Almacén dado de baja.'), findsOneWidget);
    });
  });

  group('letra grande', () {
    testWidgets('con la letra al doble la lista y los avisos no desbordan', (
      tester,
    ) async {
      final nombre = 'Almacén ${'central ' * 20}';
      almacenes[0]['nombre'] = nombre;
      almacenes[0]['ubicacion'] = 'Calle ${'larga ' * 25}';
      existencias['a1'] = [
        fila(
          'EJ-001',
          'Bomba centrífuga de media pulgada con motor',
          nombre,
          '35.000',
        ),
      ];
      await abrir(tester, permisos: conBaja, escalaDeLetra: 2.0);
      expect(tester.takeException(), isNull);
      expect(find.byType(PopupMenuButton<String>), findsNWidgets(2));

      await iniciarBaja(tester, nombre);

      expect(tester.takeException(), isNull);
      expect(find.text(mensajeConStock), findsOneWidget);
      expect(find.text('Entendido'), findsOneWidget);
    });
  });

  group('contraste y accesibilidad', () {
    testWidgets('el calculo de contraste sigue la formula de WCAG', (
      tester,
    ) async {
      expect(contraste(Colors.black, Colors.white), closeTo(21, 0.01));
      expect(contraste(Colors.white, Colors.white), closeTo(1, 0.0001));
      // El gris claro de los subtitulos del tema no llega ni a 3:1.
      expect(contraste(AppColors.grey, Colors.white), lessThan(3));
      expect(
        contraste(AppColors.textSecondary, Colors.white),
        greaterThan(4.5),
      );
    });

    testWidgets('la sugerencia del buscador se distingue de lo escrito', (
      tester,
    ) async {
      await abrir(tester);

      // El tema de la app la pinta igual que el texto escrito (negro).
      final sugerencia = colorDelTexto(tester, find.text('Buscar por nombre'));
      expect(sugerencia, AppColors.textSecondary);
      expect(contraste(sugerencia, Colors.white), greaterThanOrEqualTo(4.5));
      final escrito = tester
          .widget<EditableText>(find.byType(EditableText))
          .style
          .color!;
      expect(escrito, isNot(sugerencia));
    });

    testWidgets('los textos de las filas y de las insignias llegan a 4.5:1', (
      tester,
    ) async {
      await abrir(tester);
      await elegirFiltro(tester, 'Todos');

      // Las insignias llevan su propio fondo (opaco).
      for (final etiqueta in ['Activo', 'Inactivo']) {
        final texto = find.text(etiqueta).first;
        final fondo =
            (tester
                        .widget<Container>(
                          find
                              .ancestor(
                                of: texto,
                                matching: find.byType(Container),
                              )
                              .first,
                        )
                        .decoration!
                    as BoxDecoration)
                .color!;
        expect(
          contraste(colorDelTexto(tester, texto), fondo),
          greaterThanOrEqualTo(4.5),
          reason: 'insignia "$etiqueta"',
        );
      }

      // El resto va directo sobre el fondo de la pantalla.
      for (final texto in [
        'Almacén Central',
        'Planta Puebla',
        'Sin ubicación',
        'Bodega Vieja',
        'Mérida, Yuc.',
      ]) {
        expect(
          contraste(
            colorDelTexto(tester, find.text(texto)),
            AppColors.background,
          ),
          greaterThanOrEqualTo(4.5),
          reason: '"$texto"',
        );
      }
    });

    /// Color de fondo del dialogo abierto.
    Color fondoDelDialogo(WidgetTester tester) => tester
        .widget<Material>(
          find
              .descendant(
                of: find.byType(AlertDialog),
                matching: find.byType(Material),
              )
              .first,
        )
        .color!;

    testWidgets('el aviso de baja bloqueada se lee: criterio, productos y '
        'cantidades llegan a 4.5:1 sobre el dialogo', (tester) async {
      existencias['a1'] = [
        fila('EJ-001', 'Bomba centrífuga 1/2 HP', 'Almacén Central', '35.000'),
      ];
      await abrir(tester, permisos: conBaja);
      await iniciarBaja(tester, 'Almacén Central');

      final fondo = fondoDelDialogo(tester);
      for (final texto in [
        'No se puede dar de baja',
        mensajeConStock,
        'Existencias en «Almacén Central»',
        'Bomba centrífuga 1/2 HP',
        'EJ-001',
        '35',
        'Entendido',
      ]) {
        expect(
          contraste(colorDelTexto(tester, find.text(texto)), fondo),
          greaterThanOrEqualTo(4.5),
          reason: '"$texto"',
        );
      }
    });

    testWidgets('la confirmacion se lee: titulo, mensaje y botones llegan a '
        '4.5:1', (tester) async {
      await abrir(tester, permisos: conBaja);
      await iniciarBaja(tester, 'Almacén Norte');

      final fondo = fondoDelDialogo(tester);
      for (final texto in [
        'Dar de baja el almacén',
        '«Almacén Norte» dejará de estar disponible para operar. '
            'No se puede reactivar desde la app.',
        'Cancelar',
      ]) {
        expect(
          contraste(colorDelTexto(tester, find.text(texto)), fondo),
          greaterThanOrEqualTo(4.5),
          reason: '"$texto"',
        );
      }
      // El boton de confirmar lleva el guinda de la app.
      expect(
        contraste(
          colorDelTexto(
            tester,
            find.descendant(
              of: find.byType(AlertDialog),
              matching: find.text('Dar de baja'),
            ),
          ),
          fondo,
        ),
        greaterThanOrEqualTo(4.5),
      );
    });

    testWidgets('los avisos de exito y de error llevan texto blanco legible', (
      tester,
    ) async {
      var fallar = true;
      api.en('DELETE', '${ApiConstants.almacenes}a2/', (_) {
        if (fallar) return const Respuesta(500, {'detail': 'boom'});
        almacenes[1]['activo'] = false;
        return const Respuesta(200, {'id': 'a2', 'activo': false});
      });
      await abrir(tester, permisos: conBaja);

      void revisarAviso(String texto) {
        final aviso = tester.widget<SnackBar>(find.byType(SnackBar));
        expect(
          contraste(
            colorDelTexto(tester, find.text(texto)),
            aviso.backgroundColor!,
          ),
          greaterThanOrEqualTo(4.5),
          reason: 'aviso "$texto"',
        );
      }

      await iniciarBaja(tester, 'Almacén Norte');
      await tester.tap(find.widgetWithText(TextButton, 'Dar de baja'));
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);
      await tester.pump(const Duration(milliseconds: 400));
      revisarAviso(
        'No fue posible dar de baja el almacén.\n'
        'Intente de nuevo en unos minutos.',
      );

      fallar = false;
      await iniciarBaja(tester, 'Almacén Norte');
      await tester.tap(find.widgetWithText(TextButton, 'Dar de baja'));
      await tester.pump(const Duration(milliseconds: 400));
      await esperarRed(tester);
      await tester.pump(const Duration(milliseconds: 400));
      revisarAviso('Almacén dado de baja.');
    });

    testWidgets('el buscador, los filtros, las filas y el menu tienen nombre '
        'para el lector de pantalla', (tester) async {
      final semantica = tester.ensureSemantics();
      try {
        await abrir(tester, permisos: conBaja);

        expect(
          find.semantics.byLabel('Buscar por nombre').evaluate().single,
          isSemantics(isTextField: true),
        );
        // El filtro vigente se anuncia como seleccionado y los demas no.
        expect(
          find.semantics.byLabel('Activos').evaluate().single,
          isSemantics(isButton: true, hasSelectedState: true, isSelected: true),
        );
        expect(
          find.semantics.byLabel('Todos').evaluate().single,
          isSemantics(
            isButton: true,
            hasSelectedState: true,
            isSelected: false,
          ),
        );
        // Cada fila se lee de corrido: nombre, ubicacion y estado.
        expect(
          find.semantics
              .byLabel('Almacén Central\nPlanta Puebla\nActivo')
              .evaluate(),
          hasLength(1),
        );
        expect(
          find.semantics
              .byLabel('Almacén Norte\nSin ubicación\nActivo')
              .evaluate(),
          hasLength(1),
        );
        // El menu dice de QUE almacen es, no solo "mas opciones".
        expect(
          tester.getSemantics(find.byTooltip('Acciones de Almacén Central')),
          isSemantics(isButton: true, tooltip: 'Acciones de Almacén Central'),
        );
      } finally {
        semantica.dispose();
      }
    });
  });

  group('con la pantalla de inventario (alta + listado)', () {
    // Mismo contrato que usa la app: InventarioScreen abre `abrirAltaAlmacen`
    // desde el boton "+" y, si se guardo, avisa y llama a `recargar()`.
    Future<void> abrirInventario(
      WidgetTester tester,
      Iterable<String> permisos,
    ) async {
      tester.view.physicalSize = const Size(411, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: sesionConPermisos(permisos),
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const InventarioScreen(),
          ),
        ),
      );
      await esperarRed(tester);
    }

    testWidgets('registrar un almacen desde "+" lo avisa y aparece en la '
        'lista sin recargar a mano', (tester) async {
      api.en('POST', ApiConstants.almacenes, (peticion) {
        final cuerpo = peticion.cuerpo as Map;
        final nuevo = alm(
          'n1',
          cuerpo['nombre'] as String,
          ubicacion: cuerpo['ubicacion'] as String?,
        );
        almacenes.add(nuevo);
        return Respuesta(201, nuevo);
      });
      await abrirInventario(tester, [
        Permisos.almacenesLeer,
        Permisos.almacenesCrear,
      ]);
      expect(find.text('Almacén Central'), findsOneWidget);
      expect(find.text('Bodega Sur'), findsNothing);

      // Con una sola accion disponible el boton abre el formulario directo.
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      expect(find.text('Nuevo almacén'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField).at(0), 'Bodega Sur');
      await tester.enterText(find.byType(TextFormField).at(1), 'Oaxaca');
      await tester.tap(find.byType(ElevatedButton));
      await tester.pump();
      await esperarRed(tester); // el POST
      await tester.pump(const Duration(milliseconds: 500));
      await esperarRed(tester); // la recarga de la lista

      expect(api.de('POST', ApiConstants.almacenes).single.cuerpo, {
        'nombre': 'Bodega Sur',
        'ubicacion': 'Oaxaca',
      });
      expect(find.text('Almacén registrado.'), findsOneWidget);
      expect(find.text('Bodega Sur'), findsOneWidget);
      expect(find.text('Oaxaca'), findsOneWidget);
      expect(consultas(), hasLength(2));
    });

    testWidgets('si el alta falla la lista no cambia ni se avisa de exito', (
      tester,
    ) async {
      api.responde('POST', ApiConstants.almacenes, {
        'detail': 'Ya existe un almacen con ese nombre en este tenant.',
        'campo': 'nombre',
      }, estado: 422);
      await abrirInventario(tester, [
        Permisos.almacenesLeer,
        Permisos.almacenesCrear,
      ]);

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).at(0),
        'Almacén Central',
      );
      await tester.tap(find.byType(ElevatedButton));
      await tester.pump();
      await esperarRed(tester);

      // Sigue en el formulario, con el error; nada de "registrado".
      expect(
        find.textContaining('No fue posible registrar el almacén.'),
        findsOneWidget,
      );
      expect(find.text('Almacén registrado.'), findsNothing);
      expect(consultas(), hasLength(1));
    });

    testWidgets('quien puede dar de baja pero no registrar ve el menu y no el '
        'boton "+"', (tester) async {
      await abrirInventario(tester, [
        Permisos.almacenesLeer,
        Permisos.almacenesEliminar,
      ]);

      expect(find.byTooltip('Acciones de Almacén Central'), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsNothing);
    });
  });
}
