import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novaerpmobile/core/auth/permisos.dart';
import 'package:novaerpmobile/core/config/api_constants.dart';
import 'package:novaerpmobile/core/config/app_colors.dart';
import 'package:novaerpmobile/core/network/api_client.dart';
import 'package:novaerpmobile/core/network/archivo_descargado.dart';
import 'package:novaerpmobile/core/utils/formato.dart';
import 'package:novaerpmobile/core/widgets/lista_paginada.dart';
import 'package:novaerpmobile/models/inventario.dart';
import 'package:novaerpmobile/screens/inventory/inventario_screen.dart';
import 'package:novaerpmobile/screens/inventory/widgets/kardex_tab.dart';
import 'package:novaerpmobile/screens/reports/widgets/filtro_fechas.dart';
import 'package:novaerpmobile/services/inventario_service.dart';
import 'package:provider/provider.dart';

import 'ayuda/api_falsa.dart';

/// HU66: pestana de kardex, contra un backend simulado que filtra y pagina
/// como el real (orden `-ocurrido_en, -movimiento_id`, `hasta` exclusivo).
///
/// Los datos son los de la base de desarrollo (backend.md 6.7): PRD-0030 en
/// "Almacen Oaxaca" tiene 9 movimientos cuyo saldo corrido real es 50, 45, 55,
/// 52, 47, 53, 57, 52, 57; el movimiento 170 es la entrada de la transferencia
/// en "Almacen Tampico". Los ids, tipos y cantidades son reales; las horas y
/// los documentos de origen de algunas filas son representativos.

const _prd0030 = 'p-prd0030';
const _ej001 = 'p-ej001';
const _oaxaca = 'a-oaxaca';
const _tampico = 'a-tampico';
const _ejemploSur = 'a-sur';

const _errorCriterio = 'No fue posible consultar el kardex del producto.';

Map<String, dynamic> _fila(
  int id,
  String tipo,
  String cantidad,
  String en, {
  String sku = 'PRD-0030',
  String producto = 'Manguera reforzada tipo 2',
  String almacen = 'Almacén Oaxaca',
  String? costo,
  String? refTipo,
  String? refId,
}) => {
  'movimiento_id': id,
  'sku': sku,
  'producto': producto,
  'almacen': almacen,
  'tipo': tipo,
  'cantidad': cantidad,
  'costo_unitario': costo,
  'referencia_tipo': refTipo,
  'referencia_id': refId,
  'ocurrido_en': en,
};

/// De lo mas antiguo a lo mas reciente (el servidor los invierte).
List<Map<String, dynamic>> _historial() => [
  _fila(
    120,
    'entrada',
    '35.000',
    '2026-11-16T05:30:00+00:00',
    sku: 'EJ-001',
    producto: 'Bomba centrífuga 1/2 HP',
    almacen: 'Almacén Ejemplo Sur',
    costo: '137.5000',
    refTipo: 'carga_inicial',
    refId: 'EJEMPLO',
  ),
  _fila(
    125,
    'salida',
    '2.500',
    '2026-11-16T05:31:00+00:00',
    sku: 'EJ-001',
    producto: 'Bomba centrífuga 1/2 HP',
    almacen: 'Almacén Ejemplo Sur',
    refTipo: 'factura_venta',
    refId: '9f1c2d3e-0000-4000-8000-00000000f001',
  ),
  _fila(
    165,
    'entrada',
    '50.000',
    '2026-11-16T05:40:00+00:00',
    refTipo: 'recepcion_mercancia',
    refId: '5d7e8f90-1111-4222-8333-444455556666',
  ),
  _fila(166, 'salida', '5.000', '2026-11-16T05:41:00+00:00', refTipo: 'manual'),
  _fila(
    167,
    'ajuste_positivo',
    '10.000',
    '2026-11-16T05:42:00+00:00',
    refTipo: 'ajuste_inventario',
    refId: 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee',
  ),
  _fila(
    168,
    'ajuste_negativo',
    '3.000',
    '2026-11-16T05:43:00+00:00',
    refTipo: 'ajuste_inventario',
    refId: 'bbbbbbbb-bbbb-4ccc-8ddd-eeeeeeeeeeee',
  ),
  _fila(
    169,
    'transferencia_salida',
    '5.000',
    '2026-11-16T05:47:05.838997+00:00',
    costo: '100.0000',
    refTipo: 'transferencia',
    refId: 'c524cb52-cae3-426c-b458-ee82f9c4626b',
  ),
  _fila(
    170,
    'transferencia_entrada',
    '5.000',
    '2026-11-16T05:47:05.838997+00:00',
    almacen: 'Almacén Tampico',
    costo: '100.0000',
    refTipo: 'transferencia',
    refId: 'c524cb52-cae3-426c-b458-ee82f9c4626b',
  ),
  _fila(171, 'entrada', '6.000', '2026-11-16T05:50:00+00:00'),
  _fila(172, 'entrada', '4.000', '2026-11-16T05:51:00+00:00'),
  _fila(
    173,
    'salida',
    '5.000',
    '2026-11-16T05:52:00+00:00',
    refTipo: 'factura_venta',
    refId: '0e0e0e0e-0000-4000-8000-000000000173',
  ),
  _fila(
    174,
    'entrada',
    '5.000',
    '2026-11-16T05:53:00+00:00',
    refTipo: 'nota_credito',
    refId: '81531327-9294-4ed1-a37c-fe1627946d80',
  ),
];

/// Saldo que debe verse en cada fila, de arriba (lo mas reciente) hacia abajo.
const _saldosEnPantalla = [
  'Saldo 57', // 174
  'Saldo 52', // 173
  'Saldo 57', // 172
  'Saldo 53', // 171
  'Saldo 5', // 170 (Almacén Tampico: primer movimiento del par)
  'Saldo 47', // 169
  'Saldo 52', // 168
  'Saldo 55', // 167
  'Saldo 45', // 166
  'Saldo 50', // 165
  'Saldo 32.5', // 125
  'Saldo 35', // 120
];

/// Adaptador que retiene las peticiones que cumplen una condicion hasta que la
/// prueba las libera: permite ver la pestana "a mitad" de una consulta (por
/// ejemplo, con el saldo de un filtro viejo todavia en camino) sin depender de
/// los tiempos de la red.
class _Retenedor implements HttpClientAdapter {
  _Retenedor(this._interno);

  final ApiFalsa _interno;
  final _retenciones =
      <({bool Function(RequestOptions) cuando, Completer<void> liberar})>[];

  /// Retiene toda peticion que cumpla [cuando]; la devuelta se libera con
  /// `complete()`.
  Completer<void> retener(bool Function(RequestOptions) cuando) {
    final liberar = Completer<void>();
    _retenciones.add((cuando: cuando, liberar: liberar));
    return liberar;
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    for (final r in _retenciones) {
      if (r.cuando(options)) {
        await r.liberar.future;
        break;
      }
    }
    return _interno.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}

/// Backend del kardex: filtra por producto, almacen, tipo y fechas y pagina.
class _ServidorKardex {
  _ServidorKardex(List<Map<String, dynamic>> ascendente)
    : filas = ascendente.reversed.toList();

  /// Lo mas reciente primero, como lo entrega el backend.
  final List<Map<String, dynamic>> filas;

  static const _skuPorProducto = {_prd0030: 'PRD-0030', _ej001: 'EJ-001'};
  static const _almacenPorId = {
    _oaxaca: 'Almacén Oaxaca',
    _tampico: 'Almacén Tampico',
    _ejemploSur: 'Almacén Ejemplo Sur',
  };

  /// Un movimiento nuevo: es el mas reciente.
  void agregar(Map<String, dynamic> fila) => filas.insert(0, fila);

  Respuesta atender(Peticion p) {
    final q = p.query;
    final conFechas = q.containsKey('desde') || q.containsKey('hasta');
    final datos = filas.where((f) {
      if (q.containsKey('producto_id') &&
          f['sku'] != _skuPorProducto[q['producto_id']]) {
        return false;
      }
      if (q.containsKey('almacen_id') &&
          f['almacen'] != _almacenPorId[q['almacen_id']]) {
        return false;
      }
      if (q.containsKey('tipo') && f['tipo'] != q['tipo']) return false;
      if (!conFechas) return true;
      final en = DateTime.parse(f['ocurrido_en'] as String);
      if (q.containsKey('desde') &&
          en.isBefore(DateTime.parse('${q['desde']}T00:00:00Z'))) {
        return false;
      }
      // `hasta` EXCLUYE el dia: se compara contra la medianoche.
      if (q.containsKey('hasta') &&
          !en.isBefore(DateTime.parse('${q['hasta']}T00:00:00Z'))) {
        return false;
      }
      return true;
    }).toList();

    final tamano = int.tryParse(q['page_size'] ?? '') ?? 20;
    final paginas = math.max(1, (datos.length / tamano).ceil());
    final pagina = math.min(int.tryParse(q['page'] ?? '') ?? 1, paginas);
    return Respuesta(200, {
      'count': datos.length,
      'page': pagina,
      'page_size': tamano,
      'num_pages': paginas,
      'results': datos.skip((pagina - 1) * tamano).take(tamano).toList(),
    });
  }
}

Map<String, dynamic> _producto(String id, String sku, String nombre) => {
  'id': id,
  'sku': sku,
  'nombre': nombre,
  'descripcion': null,
  'costo_referencia': '100.0000',
  'precio_venta': '150.0000',
  'stock_minimo': '10.000',
  'activo': true,
};

Map<String, dynamic> _almacen(String id, String nombre) => {
  'id': id,
  'nombre': nombre,
  'ubicacion': null,
  'activo': true,
};

/// Razon de contraste WCAG 2.1 entre dos colores (el texto normal necesita al
/// menos 4.5:1).
double _contraste(Color a, Color b) {
  double canal(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  double luminancia(Color c) =>
      0.2126 * canal(c.r) + 0.7152 * canal(c.g) + 0.0722 * canal(c.b);
  final la = luminancia(a);
  final lb = luminancia(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// Quien ve costos (`AuthProvider.veCostos`: edita el catalogo o ve la
/// valuacion) ve tambien el costo unitario de cada movimiento.
const _permisosTodos = [
  Permisos.kardexLeer,
  Permisos.productosLeer,
  Permisos.almacenesLeer,
  Permisos.productosEditar,
];

/// Lo mismo pero SIN permiso para ver costos.
const _permisosSinCostos = [
  Permisos.kardexLeer,
  Permisos.productosLeer,
  Permisos.almacenesLeer,
];

void main() {
  late ApiFalsa api;
  late _ServidorKardex servidor;
  late List<ArchivoDescargado> guardados;

  setUp(() {
    api = ApiFalsa.instalar();
    servidor = _ServidorKardex(_historial());
    guardados = [];
    api.en('GET', ApiConstants.kardex, (p) => servidor.atender(p));
    api.responde(
      'GET',
      ApiConstants.productos,
      ApiFalsa.pagina([
        _producto(_prd0030, 'PRD-0030', 'Manguera reforzada tipo 2'),
        _producto(_ej001, 'EJ-001', 'Bomba centrífuga 1/2 HP'),
      ]),
    );
    api.responde(
      'GET',
      ApiConstants.almacenes,
      ApiFalsa.pagina([
        _almacen(_oaxaca, 'Almacén Oaxaca'),
        _almacen(_tampico, 'Almacén Tampico'),
        _almacen(_ejemploSur, 'Almacén Ejemplo Sur'),
      ]),
    );
  });
  tearDown(ApiFalsa.restaurar);

  /// Peticiones del listado (20 por pagina) y del historial para el saldo (y
  /// la exportacion: 100 por pagina).
  List<Peticion> listas() => api
      .de('GET', ApiConstants.kardex)
      .where((p) => p.query['page_size'] != '100')
      .toList();
  List<Peticion> lotes() => api
      .de('GET', ApiConstants.kardex)
      .where((p) => p.query['page_size'] == '100')
      .toList();

  Future<void> guardar(ArchivoDescargado archivo) async =>
      guardados.add(archivo);

  /// Pantalla de telefono; [alto] grande para que se construyan todas las
  /// filas (la lista es perezosa).
  Future<void> abrir(
    WidgetTester tester, {
    Iterable<String> permisos = _permisosTodos,
    double ancho = 411,
    double alto = 3000,
    GlobalKey<KardexTabState>? llave,
    Future<void> Function(ArchivoDescargado)? alGuardar,
  }) async {
    tester.view.physicalSize = Size(ancho, alto);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: sesionConPermisos(permisos),
        child: MaterialApp(
          home: Scaffold(
            body: KardexTab(key: llave, guardar: alGuardar ?? guardar),
          ),
        ),
      ),
    );
    await esperarRed(tester);
  }

  /// Deja terminar una animacion (hoja, aviso) y las peticiones que dispara.
  Future<void> pasar(WidgetTester tester, {int milisegundos = 300}) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await esperarRed(tester, milisegundos: milisegundos);
  }

  List<String> saldosVisibles(WidgetTester tester) => tester
      .widgetList<Text>(find.textContaining('Saldo '))
      .map((t) => t.data!)
      .toList();

  Finder enHoja(Finder buscado) =>
      find.descendant(of: find.byType(BottomSheet), matching: buscado);

  group('listado', () {
    testWidgets('sin permiso para ver costos las filas no muestran el costo '
        'unitario (igual que el catalogo)', (tester) async {
      await abrir(tester, permisos: _permisosSinCostos);

      expect(tester.takeException(), isNull);
      expect(find.textContaining('Costo \$'), findsNothing);
      // El resto de cada fila sigue completo: saldo y documento de origen.
      expect(saldosVisibles(tester), _saldosEnPantalla);
      expect(find.text('Origen: Manual'), findsOneWidget);
      expect(find.text('Origen: Transferencia · c524cb52'), findsNWidgets(2));
    });

    testWidgets('muestra cada movimiento con signo, saldo, costo y origen', (
      tester,
    ) async {
      await abrir(tester);

      expect(tester.takeException(), isNull);
      // CA3: cada fila indica el saldo resultante (los 9 reales de PRD-0030 en
      // Oaxaca y los de los otros dos pares), del mas reciente al mas antiguo.
      expect(saldosVisibles(tester), _saldosEnPantalla);

      // Identificacion de la fila.
      expect(find.text('PRD-0030 · Almacén Oaxaca'), findsNWidgets(9));
      expect(find.text('PRD-0030 · Almacén Tampico'), findsOneWidget);
      expect(find.text('Manguera reforzada tipo 2'), findsNWidgets(10));
      expect(find.text('Bomba centrífuga 1/2 HP'), findsNWidgets(2));

      // Cantidad con signo (entradas con +, salidas con el signo menos) y sin
      // ceros de relleno.
      expect(find.text('+5'), findsNWidgets(2)); // 170 y 174
      expect(find.text('−5'), findsNWidgets(3)); // 166, 169 y 173
      expect(find.text('+50'), findsOneWidget);
      expect(find.text('−2.5'), findsOneWidget);
      expect(find.text('+35'), findsOneWidget);

      // Tipo y fecha en hora local.
      final transferencia = Formato.fechaHora(
        DateTime.parse('2026-11-16T05:47:05.838997+00:00'),
      );
      expect(
        find.text('Transferencia salida · $transferencia'),
        findsOneWidget,
      );
      expect(
        find.text('Transferencia entrada · $transferencia'),
        findsOneWidget,
      );

      // Costo (solo si lo hay) y documento de origen con su referencia.
      expect(find.text('Costo \$100.00'), findsNWidgets(2));
      expect(find.text('Costo \$137.50'), findsOneWidget);
      expect(find.text('Origen: Transferencia · c524cb52'), findsNWidgets(2));
      expect(find.text('Origen: Nota de crédito · 81531327'), findsOneWidget);
      expect(find.text('Origen: Manual'), findsOneWidget);
      expect(find.text('Origen: Carga inicial · EJEMPLO'), findsOneWidget);
      expect(
        find.text('Origen: Recepción de mercancía · 5d7e8f90'),
        findsOneWidget,
      );
      expect(
        find.text('Origen: Ajuste de inventario · aaaaaaaa'),
        findsOneWidget,
      );
      expect(find.text('Origen: Factura de venta · 0e0e0e0e'), findsOneWidget);
      expect(find.text('Origen: Factura de venta · 9f1c2d3e'), findsOneWidget);
      // Los dos movimientos sin documento de origen (171 y 172) no llevan la
      // linea: 10 de las 12 filas la muestran.
      expect(find.textContaining('Origen: '), findsNWidgets(10));

      // Resumen del resultado.
      expect(find.text('12 movimientos'), findsOneWidget);
    });

    testWidgets('un saldo negativo (historial inconsistente) se muestra', (
      tester,
    ) async {
      servidor = _ServidorKardex([
        _fila(
          1,
          'entrada',
          '2.000',
          '2026-11-16T05:00:00+00:00',
          sku: 'NEG-001',
          producto: 'Producto con faltante',
        ),
        _fila(
          2,
          'salida',
          '5.000',
          '2026-11-16T05:01:00+00:00',
          sku: 'NEG-001',
          producto: 'Producto con faltante',
        ),
      ]);
      api.en('GET', ApiConstants.kardex, (p) => servidor.atender(p));
      await abrir(tester, alto: 800);

      // Lo mas reciente primero: la salida deja -3; no se oculta ni se
      // "corrige" a cero.
      expect(saldosVisibles(tester), ['Saldo -3', 'Saldo 2']);
    });

    testWidgets('el saldo se calcula con el historial completo del servidor', (
      tester,
    ) async {
      await abrir(tester);

      // Una peticion para la lista (20 filas por pagina) y otra, aparte, para
      // el historial (100 por pagina) SIN tipo ni fechas.
      expect(listas(), hasLength(1));
      final historial = lotes();
      expect(historial, hasLength(1));
      expect(historial.single.query, {'page': '1', 'page_size': '100'});
    });

    testWidgets('el saldo se calcula con un historial de varias paginas', (
      tester,
    ) async {
      // 230 entradas de 1 en un mismo par: el historial (100 por pagina) son 3
      // paginas y el saldo de la mas reciente es el total.
      servidor = _ServidorKardex([
        for (var i = 1; i <= 230; i++)
          _fila(
            i,
            'entrada',
            '1.000',
            '2026-11-16T${(5 + i ~/ 60).toString().padLeft(2, '0')}:'
                '${(i % 60).toString().padLeft(2, '0')}:00+00:00',
            sku: 'PAG-001',
            producto: 'Producto de paginas',
            almacen: 'Almacén Norte',
          ),
      ]);
      api.en('GET', ApiConstants.kardex, (p) => servidor.atender(p));
      await abrir(tester, alto: 800);

      // El historial se pidio completo y en orden.
      expect(lotes().map((p) => p.query['page']), ['1', '2', '3']);
      // La fila mas reciente (la 230) lleva el total; cada anterior, uno menos.
      expect(saldosVisibles(tester).take(3), [
        'Saldo 230',
        'Saldo 229',
        'Saldo 228',
      ]);
      expect(find.text('230 movimientos'), findsOneWidget);
    });

    testWidgets('los textos de las filas tienen contraste suficiente (4.5:1)', (
      tester,
    ) async {
      await abrir(tester);

      final textos = {
        'cantidad de entrada': find.text('+50'),
        'cantidad de salida': find.text('−2.5'),
        'saldo': find.text('Saldo 52'),
        'sku y almacen': find.text('PRD-0030 · Almacén Oaxaca'),
        'tipo y fecha': find.textContaining('Transferencia salida · '),
        'costo': find.text('Costo \$137.50'),
        'origen': find.text('Origen: Manual'),
        'resumen': find.text('12 movimientos'),
      };
      textos.forEach((nombre, buscado) {
        final color = tester.widget<Text>(buscado.first).style!.color!;
        // Sobre el gris de fondo de la pantalla (mas oscuro que el blanco).
        expect(
          _contraste(color, AppColors.background),
          greaterThanOrEqualTo(4.5),
          reason: nombre,
        );
      });
    });

    testWidgets('es solo lectura: ninguna fila ofrece editar ni eliminar', (
      tester,
    ) async {
      await abrir(tester);

      expect(find.byIcon(Icons.edit), findsNothing);
      expect(find.byIcon(Icons.edit_outlined), findsNothing);
      expect(find.byIcon(Icons.delete), findsNothing);
      expect(find.byIcon(Icons.delete_outline), findsNothing);
      expect(find.text('Editar'), findsNothing);
      expect(find.text('Eliminar'), findsNothing);
      expect(find.byType(Dismissible), findsNothing);
      expect(find.byType(PopupMenuButton<String>), findsNothing);
      // Las filas no son tocables: nada que abra un detalle o una edicion.
      final lista = find.byType(ListaPaginada<MovimientoKardex>);
      expect(
        find.descendant(of: lista, matching: find.byType(InkWell)),
        findsNothing,
      );
      expect(
        find.descendant(of: lista, matching: find.byType(ListTile)),
        findsNothing,
      );
    });

    testWidgets(
      'cada fila se anuncia como una sola frase para el lector de pantalla',
      (tester) async {
        final semantica = tester.ensureSemantics();
        await abrir(tester);

        expect(
          find.bySemanticsLabel(
            RegExp(
              r'^Transferencia salida: resta 5\. Manguera reforzada tipo 2, '
              r'SKU PRD-0030, Almacén Oaxaca\. saldo resultante 47\. .*'
              r'Costo \$100\.00\. Origen: Transferencia · c524cb52$',
            ),
          ),
          findsOneWidget,
        );
        expect(find.byTooltip('Exportar a CSV'), findsOneWidget);
        semantica.dispose();
      },
    );

    testWidgets('a 411 px de ancho no desborda ni con la lista vacia', (
      tester,
    ) async {
      servidor.filas.clear();
      await abrir(tester, alto: 800);

      expect(tester.takeException(), isNull);
      expect(find.text('Aún no hay movimientos registrados'), findsOneWidget);
    });

    testWidgets(
      'los tres filtros se ven completos en un telefono y no se encimen',
      (tester) async {
        await abrir(tester, alto: 800);

        const etiquetas = [
          'Todos los productos',
          'Todos los almacenes',
          'Todos los tipos',
        ];
        final rects = [for (final e in etiquetas) tester.getRect(find.text(e))];
        for (var i = 0; i < etiquetas.length; i++) {
          // Ninguno queda escondido a la derecha de la pantalla (un
          // desplazamiento horizontal los dejaba fuera de alcance).
          expect(rects[i].left, greaterThanOrEqualTo(0), reason: etiquetas[i]);
          expect(rects[i].right, lessThanOrEqualTo(411), reason: etiquetas[i]);
        }
        // Ni se tapan entre si ni con el boton de exportar.
        final exportar = tester.getRect(find.byTooltip('Exportar a CSV'));
        for (var i = 0; i < rects.length; i++) {
          expect(rects[i].overlaps(exportar), isFalse, reason: etiquetas[i]);
          for (var j = i + 1; j < rects.length; j++) {
            expect(
              rects[i].overlaps(rects[j]),
              isFalse,
              reason: '${etiquetas[i]} y ${etiquetas[j]}',
            );
          }
        }
        // El boton de exportar mide al menos 40 dp (area tactil).
        expect(exportar.width, greaterThanOrEqualTo(40));
        expect(exportar.height, greaterThanOrEqualTo(40));
      },
    );

    testWidgets('a 360 px con la letra al doble y datos largos no desborda', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      // Un movimiento con nombre largo y cifras grandes, el mas reciente.
      servidor.agregar(
        _fila(
          300,
          'entrada',
          '1234567.500',
          '2026-11-17T08:00:00+00:00',
          sku: 'SKU-MUY-LARGO-0001',
          producto:
              'Compresor industrial de tornillo rotativo con secador '
              'integrado de alta presion',
          almacen: 'Almacén de refacciones y consumibles del centro',
          costo: '1234567.8912',
          refTipo: 'recepcion_mercancia',
          refId: '5d7e8f90-1111-4222-8333-444455556666',
        ),
      );
      await abrir(tester, ancho: 360, alto: 3000);

      final excepcion = tester.takeException();
      expect(
        excepcion,
        isNull,
        reason: excepcion is FlutterError ? excepcion.toStringDeep() : null,
      );
      expect(find.text('+1,234,567.5'), findsOneWidget);
      expect(find.text('Saldo 1,234,567.5'), findsOneWidget);
      // Las cifras se reducen para caber: no se cortan ni salen de la fila
      // (margen derecho de 16 px).
      for (final cifra in ['+1,234,567.5', 'Saldo 1,234,567.5']) {
        final rect = tester.getRect(find.text(cifra));
        expect(rect.right, lessThanOrEqualTo(360 - 16 + 0.5), reason: cifra);
        expect(rect.left, greaterThan(0), reason: cifra);
      }
    });

    testWidgets('pide la siguiente pagina al llegar al final', (tester) async {
      // 45 movimientos: la lista pide 20 por pagina.
      servidor = _ServidorKardex([
        for (var i = 1; i <= 45; i++)
          _fila(
            i,
            'entrada',
            '1.000',
            '2026-11-16T05:${(i % 60).toString().padLeft(2, '0')}:00+00:00',
            sku: 'PAG-001',
            producto: 'Producto de paginas',
          ),
      ]);
      api.en('GET', ApiConstants.kardex, (p) => servidor.atender(p));
      await abrir(tester, alto: 800);

      expect(listas().map((p) => p.query['page']), ['1']);
      await tester.drag(
        find.byType(ListaPaginada<MovimientoKardex>),
        const Offset(0, -6000),
      );
      await pasar(tester);

      // Pidio la pagina 2 (y, si el gesto sigue hasta el final, la 3): siempre
      // en orden y sin repetir ninguna.
      final paginas = listas().map((p) => int.parse(p.query['page']!)).toList();
      expect(paginas.length, greaterThanOrEqualTo(2));
      expect(paginas, [for (var i = 1; i <= paginas.length; i++) i]);
      expect(find.text('45 movimientos'), findsOneWidget);
    });
  });

  group('estados', () {
    testWidgets(
      'si falla la consulta muestra el texto del criterio y reintentar',
      (tester) async {
        api.responde('GET', ApiConstants.kardex, {
          'detail': 'Error interno',
        }, estado: 500);
        // Pantalla alta: tras el reintento se construyen las 12 filas.
        await abrir(tester);

        expect(find.text(_errorCriterio), findsOneWidget);
        // Debajo del criterio, la causa en su propia linea (como en Alertas).
        expect(find.text('Intente de nuevo en unos minutos.'), findsOneWidget);
        expect(find.text('Reintentar'), findsOneWidget);
        // El aviso del saldo no se suma al error de la lista (no hay filas).
        expect(
          find.text('No se pudo calcular el saldo de los movimientos.'),
          findsNothing,
        );
        // Los filtros siguen a la mano para cambiar la consulta.
        expect(find.text('Todos los tipos'), findsOneWidget);
        expect(find.text('7 días'), findsOneWidget);

        // Reintentar vuelve a consultar y, con el servicio recuperado, muestra
        // las filas. El saldo, que tambien habia fallado, se pide solo: no hay
        // que tocar un segundo "Reintentar".
        api.en('GET', ApiConstants.kardex, (p) => servidor.atender(p));
        await tester.tap(find.text('Reintentar'));
        await pasar(tester);

        expect(find.text(_errorCriterio), findsNothing);
        expect(find.text('Intente de nuevo en unos minutos.'), findsNothing);
        expect(find.text('Manguera reforzada tipo 2'), findsWidgets);
        expect(
          find.text('No se pudo calcular el saldo de los movimientos.'),
          findsNothing,
        );
        expect(saldosVisibles(tester), _saldosEnPantalla);
      },
    );

    testWidgets('sin permiso (403) lo dice en vez de "no hay movimientos"', (
      tester,
    ) async {
      api.responde('GET', ApiConstants.kardex, {
        'detail': 'No cuenta con permisos para esta operacion',
        'permiso_requerido': 'inventario:kardex:leer',
      }, estado: 403);
      await abrir(tester, alto: 800);

      expect(find.text('Sin permiso para ver esto'), findsOneWidget);
      expect(find.text('Sin movimientos con estos filtros'), findsNothing);
    });

    testWidgets('una respuesta ilegible no deja la lista girando', (
      tester,
    ) async {
      // `movimiento_id` deberia ser un numero: al leerlo falla con algo que
      // NO es una ApiException (y `ListaPaginada` solo atrapa esas).
      api.responde('GET', ApiConstants.kardex, {
        'count': 1,
        'page': 1,
        'page_size': 20,
        'num_pages': 1,
        'results': [
          {'movimiento_id': 'no-es-un-numero', 'sku': 'X', 'tipo': 'entrada'},
        ],
      });
      await abrir(tester, alto: 800);

      expect(find.text(_errorCriterio), findsOneWidget);
      // No se sabe explicar el fallo: ni se inventa que no hay red ni que el
      // servidor fallo.
      expect(find.textContaining('conectar'), findsNothing);
      expect(find.textContaining('unos minutos'), findsNothing);
      expect(find.text('Reintentar'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.takeException(), isNull);

      // El servicio vuelve a la normalidad: Reintentar lo recupera.
      api.en('GET', ApiConstants.kardex, (p) => servidor.atender(p));
      await tester.tap(find.text('Reintentar'));
      await pasar(tester);
      expect(find.text(_errorCriterio), findsNothing);
      expect(find.text('12 movimientos'), findsOneWidget);
    });

    testWidgets('vacio sin filtros y vacio con filtros tienen mensaje propio', (
      tester,
    ) async {
      servidor.filas.clear();
      await abrir(tester, alto: 800);
      expect(find.text('Aún no hay movimientos registrados'), findsOneWidget);

      await tester.tap(find.text('Todos los tipos'));
      await pasar(tester);
      await tester.tap(enHoja(find.text('Salida')));
      await pasar(tester);

      expect(find.text('Sin movimientos con estos filtros'), findsOneWidget);
      expect(find.text('Aún no hay movimientos registrados'), findsNothing);
    });

    testWidgets(
      'si falla solo el saldo, las filas se ven y se puede reintentar',
      (tester) async {
        var historialCaido = true;
        api.en('GET', ApiConstants.kardex, (p) {
          if (p.query['page_size'] == '100' && historialCaido) {
            return const Respuesta(500, {'detail': 'Error interno'});
          }
          return servidor.atender(p);
        });
        await abrir(tester);

        // Las filas llegan, sin saldo, y un aviso lo explica.
        expect(find.text('Manguera reforzada tipo 2'), findsWidgets);
        expect(
          find.text('No se pudo calcular el saldo de los movimientos.'),
          findsOneWidget,
        );
        expect(saldosVisibles(tester), everyElement('Saldo —'));
        expect(saldosVisibles(tester), hasLength(12));

        historialCaido = false;
        await tester.tap(find.text('Reintentar'));
        await pasar(tester);

        expect(
          find.text('No se pudo calcular el saldo de los movimientos.'),
          findsNothing,
        );
        expect(saldosVisibles(tester), _saldosEnPantalla);
      },
    );

    testWidgets(
      'un historial de mas de 5,000 movimientos no muestra saldos equivocados',
      (tester) async {
        servidor = _ServidorKardex([
          for (var i = 1; i <= 5100; i++)
            _fila(
              i,
              'entrada',
              '1.000',
              '2026-11-16T05:00:00+00:00',
              sku: 'GRANDE',
            ),
        ]);
        api.en('GET', ApiConstants.kardex, (p) => servidor.atender(p));
        await abrir(tester, alto: 800);

        expect(
          find.text(
            'El historial supera los 5,000 movimientos y no se puede calcular '
            'el saldo. Filtre por producto para verlo completo.',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('Saldo '), findsNothing);
        // Las filas si se ven.
        expect(find.text('+1'), findsWidgets);
        expect(find.text('5,100 movimientos'), findsOneWidget);
        // No se bajaron 5,000 filas para tirarlas: basto con ver el total.
        expect(lotes(), hasLength(1));
      },
    );
  });

  group('filtros', () {
    testWidgets(
      'producto: el selector incluye descontinuados y filtra lista y saldo',
      (tester) async {
        await abrir(tester);
        final listasAntes = listas().length;
        final lotesAntes = lotes().length;

        await tester.tap(find.text('Todos los productos'));
        await pasar(tester);
        // Para consultar el historial de uno dado de baja: sin el filtro activo.
        expect(
          api
              .de('GET', ApiConstants.productos)
              .last
              .query
              .containsKey('activo'),
          isFalse,
        );
        await tester.tap(enHoja(find.text('Manguera reforzada tipo 2')));
        await pasar(tester);

        expect(
          find.text('PRD-0030 · Manguera reforzada tipo 2'),
          findsOneWidget,
        );
        expect(listas(), hasLength(listasAntes + 1));
        expect(listas().last.query['producto_id'], _prd0030);
        // El historial del saldo tambien se pide para ese producto.
        expect(lotes(), hasLength(lotesAntes + 1));
        expect(lotes().last.query, {
          'page': '1',
          'page_size': '100',
          'producto_id': _prd0030,
        });
        // Solo quedan filas de ese producto, con sus saldos.
        expect(find.text('Bomba centrífuga 1/2 HP'), findsNothing);
        expect(saldosVisibles(tester), _saldosEnPantalla.sublist(0, 10));
        expect(find.text('10 movimientos'), findsOneWidget);

        // Quitar el filtro vuelve a todo.
        await tester.tap(find.byTooltip('Quitar filtro'));
        await pasar(tester);

        expect(listas().last.query.containsKey('producto_id'), isFalse);
        expect(lotes().last.query.containsKey('producto_id'), isFalse);
        expect(find.text('Bomba centrífuga 1/2 HP'), findsNWidgets(2));
      },
    );

    testWidgets(
      'el saldo en camino de un filtro anterior no pisa al del filtro vigente',
      (tester) async {
        // El historial SIN filtro de producto responde que pasa del tope (seria
        // el aviso de "no hay saldo") y se retiene; el de un producto llega al
        // instante.
        bool historialSinProducto(RequestOptions o) =>
            o.queryParameters['page_size'] == 100 &&
            !o.queryParameters.containsKey('producto_id');
        api.en('GET', ApiConstants.kardex, (p) {
          if (p.query['page_size'] == '100' &&
              !p.query.containsKey('producto_id')) {
            return Respuesta(
              200,
              ApiFalsa.pagina(const [], total: 6000, numPaginas: 60),
            );
          }
          return servidor.atender(p);
        });
        final retenedor = _Retenedor(api);
        ApiClient.instancia.adaptadorParaPruebas = retenedor;
        final liberar = retenedor.retener(historialSinProducto);

        await abrir(tester);
        // La lista ya trajo las filas, pero el saldo sigue en camino.
        expect(saldosVisibles(tester), everyElement('Saldo —'));

        await tester.tap(find.text('Todos los productos'));
        await pasar(tester);
        await tester.tap(enHoja(find.text('Manguera reforzada tipo 2')));
        await pasar(tester);
        expect(saldosVisibles(tester), _saldosEnPantalla.sublist(0, 10));

        // Llega, tarde, el historial del filtro anterior: se descarta.
        liberar.complete();
        await esperarRed(tester);

        expect(
          find.textContaining('no se puede calcular el saldo'),
          findsNothing,
        );
        expect(saldosVisibles(tester), _saldosEnPantalla.sublist(0, 10));
        expect(find.text('10 movimientos'), findsOneWidget);
      },
    );

    testWidgets(
      'almacen: el selector incluye inactivos y filtra lista y saldo',
      (tester) async {
        await abrir(tester);

        await tester.tap(find.text('Todos los almacenes'));
        await pasar(tester);
        expect(
          api
              .de('GET', ApiConstants.almacenes)
              .last
              .query
              .containsKey('activo'),
          isFalse,
        );
        await tester.tap(enHoja(find.text('Almacén Tampico')));
        await pasar(tester);

        expect(listas().last.query['almacen_id'], _tampico);
        expect(lotes().last.query['almacen_id'], _tampico);
        // El chip muestra el almacen; la fila, la entrada de la transferencia.
        expect(find.text('Almacén Tampico'), findsOneWidget);
        expect(find.text('PRD-0030 · Almacén Tampico'), findsOneWidget);
        expect(saldosVisibles(tester), ['Saldo 5']);
      },
    );

    testWidgets(
      'tipo: ofrece Todos y los 6 tipos y filtra sin recalcular el saldo',
      (tester) async {
        await abrir(tester);
        final lotesAntes = lotes().length;

        await tester.tap(find.text('Todos los tipos'));
        await pasar(tester);
        for (final opcion in [
          'Todos',
          'Entrada',
          'Salida',
          'Ajuste +',
          'Ajuste −',
          'Transferencia salida',
          'Transferencia entrada',
        ]) {
          expect(enHoja(find.text(opcion)), findsOneWidget, reason: opcion);
        }
        await tester.tap(enHoja(find.text('Salida')));
        await pasar(tester);

        expect(listas().last.query['tipo'], 'salida');
        // El tipo no cambia el saldo: no se vuelve a pedir el historial.
        expect(lotes(), hasLength(lotesAntes));
        // El chip dice el tipo elegido y solo quedan las 3 salidas...
        expect(find.text('Salida'), findsOneWidget);
        expect(find.text('3 movimientos'), findsOneWidget);
        // ...con el saldo REAL de cada una (el de todo el historial, no el de
        // las salidas solas).
        expect(saldosVisibles(tester), ['Saldo 52', 'Saldo 45', 'Saldo 32.5']);

        // Elegir "Todos" lo quita.
        await tester.tap(find.text('Salida'));
        await pasar(tester);
        await tester.tap(enHoja(find.text('Todos')));
        await pasar(tester);
        expect(listas().last.query.containsKey('tipo'), isFalse);
        expect(find.text('Todos los tipos'), findsOneWidget);
      },
    );

    testWidgets('la x de cada filtro lo quita y vuelve a consultar', (
      tester,
    ) async {
      await abrir(tester);
      await tester.tap(find.text('Todos los almacenes'));
      await pasar(tester);
      await tester.tap(enHoja(find.text('Almacén Tampico')));
      await pasar(tester);
      await tester.tap(find.text('Todos los tipos'));
      await pasar(tester);
      await tester.tap(enHoja(find.text('Entrada')));
      await pasar(tester);
      expect(listas().last.query['almacen_id'], _tampico);
      expect(listas().last.query['tipo'], 'entrada');
      final lotesAntes = lotes().length;

      // La primera x es la del almacen (el producto no tiene valor).
      await tester.tap(find.byTooltip('Quitar filtro').first);
      await pasar(tester);

      expect(listas().last.query.containsKey('almacen_id'), isFalse);
      expect(listas().last.query['tipo'], 'entrada');
      // Cambia el par del saldo: el historial se vuelve a pedir, sin almacen.
      expect(lotes(), hasLength(lotesAntes + 1));
      expect(lotes().last.query.containsKey('almacen_id'), isFalse);
      expect(find.text('Todos los almacenes'), findsOneWidget);

      // La que queda es la del tipo: el historial no cambia.
      await tester.tap(find.byTooltip('Quitar filtro'));
      await pasar(tester);

      expect(listas().last.query.containsKey('tipo'), isFalse);
      expect(lotes(), hasLength(lotesAntes + 1));
      expect(find.text('Todos los tipos'), findsOneWidget);
      expect(find.text('Limpiar filtros'), findsNothing);
    });

    testWidgets('fechas: manda AAAA-MM-DD y suma un dia a hasta', (
      tester,
    ) async {
      await abrir(tester);

      final antes = DateTime.now();
      await tester.tap(find.text('7 días'));
      await pasar(tester);
      final despues = DateTime.now();

      final consulta = listas().last.query;
      String dia(DateTime f) => InventarioService.fechaDeConsulta(f);
      final desdeEsperado = {
        for (final hoy in [antes, despues])
          dia(DateTime(hoy.year, hoy.month, hoy.day - 6)),
      };
      final hastaEsperado = {
        for (final hoy in [antes, despues])
          dia(DateTime(hoy.year, hoy.month, hoy.day + 1)),
      };
      expect(consulta['desde'], matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
      expect(consulta['hasta'], matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
      expect(desdeEsperado, contains(consulta['desde']));
      expect(hastaEsperado, contains(consulta['hasta']));
      // Las fechas no cambian el saldo: el historial se pide sin ellas.
      expect(lotes(), hasLength(1));
      // Aviso del corte en UTC.
      expect(find.textContaining('día UTC'), findsOneWidget);
      // El periodo elegido se lee completo: los atajos del selector no marcan
      // cual esta activo.
      final periodos = {
        for (final hoy in [antes, despues])
          'Periodo: ${Formato.dia(DateTime(hoy.year, hoy.month, hoy.day - 6))}'
              ' al ${Formato.dia(hoy)}',
      };
      expect(
        periodos,
        contains(tester.widget<Text>(find.textContaining('Periodo: ')).data),
      );
    });

    testWidgets('fechas: el atajo Hoy pide solo el dia de hoy', (tester) async {
      await abrir(tester);

      final antes = DateTime.now();
      await tester.tap(find.text('Hoy'));
      await pasar(tester);
      final despues = DateTime.now();

      final consulta = listas().last.query;
      String dia(DateTime f) => InventarioService.fechaDeConsulta(f);
      expect({
        for (final hoy in [antes, despues]) dia(hoy),
      }, contains(consulta['desde']));
      expect({
        for (final hoy in [antes, despues])
          dia(DateTime(hoy.year, hoy.month, hoy.day + 1)),
      }, contains(consulta['hasta']));
      // Un solo dia: el periodo no repite la fecha.
      expect({
        for (final hoy in [antes, despues]) 'Periodo: ${Formato.dia(hoy)}',
      }, contains(tester.widget<Text>(find.textContaining('Periodo: ')).data));
    });

    testWidgets('fechas: un rango a medida incluye el dia final completo', (
      tester,
    ) async {
      await abrir(tester);
      final filtro = tester.widget<FiltroFechas>(find.byType(FiltroFechas));

      // Lo que entrega el selector de rango al aplicar: dias de calendario
      // (sin hora). Se llama el callback y no el cuadro de dialogo porque el
      // selector de Flutter desborda con la letra de prueba; lo que importa
      // aqui es lo que la pestana hace con las fechas.
      filtro.onCambio(DateTime(2026, 11, 1), DateTime(2026, 11, 16));
      await pasar(tester);

      var consulta = listas().last.query;
      expect(consulta['desde'], '2026-11-01');
      // `hasta` = el dia elegido MAS UNO: el backend excluye el dia que recibe.
      expect(consulta['hasta'], '2026-11-17');
      // Y el dia final entra de verdad: todos los movimientos son del 16.
      expect(find.text('12 movimientos'), findsOneWidget);
      expect(find.text('Periodo: 01/11/2026 al 16/11/2026'), findsOneWidget);

      // Terminar el rango un dia antes deja fuera esos movimientos.
      filtro.onCambio(DateTime(2026, 11, 1), DateTime(2026, 11, 15));
      await pasar(tester);

      consulta = listas().last.query;
      expect(consulta['hasta'], '2026-11-16');
      expect(find.text('Sin movimientos con estos filtros'), findsOneWidget);

      // Con una sola fecha (el selector no lo ofrece, pero el callback lo
      // admite): solo viaja esa y el periodo lo dice.
      filtro.onCambio(DateTime(2026, 11, 1), null);
      await pasar(tester);
      expect(find.text('Periodo: desde el 01/11/2026'), findsOneWidget);
      expect(listas().last.query['desde'], '2026-11-01');
      expect(listas().last.query.containsKey('hasta'), isFalse);

      filtro.onCambio(null, DateTime(2026, 11, 16));
      await pasar(tester);
      expect(find.text('Periodo: hasta el 16/11/2026'), findsOneWidget);
      expect(listas().last.query.containsKey('desde'), isFalse);
      expect(listas().last.query['hasta'], '2026-11-17');
    });

    // Prueba sin widgets: la peticion real (de mentira) necesita el reloj real.
    test('el servicio incluye el dia final: hasta = ese dia + 1', () async {
      final servicio = InventarioService();

      // Todo el kardex de prueba ocurre el 2026-11-16 (UTC).
      final mismoDia = await servicio.kardex(
        desde: DateTime(2026, 11, 16),
        hasta: DateTime(2026, 11, 16),
      );
      final diaAnterior = await servicio.kardex(
        desde: DateTime(2026, 11, 1),
        hasta: DateTime(2026, 11, 15),
      );

      final consultas = api.de('GET', ApiConstants.kardex);
      expect(consultas[0].query['desde'], '2026-11-16');
      expect(consultas[0].query['hasta'], '2026-11-17');
      expect(consultas[1].query['desde'], '2026-11-01');
      expect(consultas[1].query['hasta'], '2026-11-16');
      expect(mismoDia.total, 12);
      expect(diaAnterior.total, 0);
    });

    testWidgets(
      'limpiar filtros quita todo y vuelve a pedir lista e historial',
      (tester) async {
        await abrir(tester);
        // Sin filtros no hay boton.
        expect(find.text('Limpiar filtros'), findsNothing);

        await tester.tap(find.text('Todos los productos'));
        await pasar(tester);
        await tester.tap(enHoja(find.text('Manguera reforzada tipo 2')));
        await pasar(tester);
        await tester.tap(find.text('Todos los tipos'));
        await pasar(tester);
        await tester.tap(enHoja(find.text('Entrada')));
        await pasar(tester);
        await tester.tap(find.text('30 días'));
        await pasar(tester);
        expect(find.text('Limpiar filtros'), findsOneWidget);
        expect(find.textContaining('día UTC'), findsOneWidget);

        await tester.tap(find.text('Limpiar filtros'));
        await pasar(tester);

        expect(find.text('Limpiar filtros'), findsNothing);
        expect(find.textContaining('día UTC'), findsNothing);
        expect(find.text('Todos los productos'), findsOneWidget);
        expect(find.text('Todos los tipos'), findsOneWidget);
        expect(listas().last.query, {'page': '1'});
        expect(lotes().last.query, {'page': '1', 'page_size': '100'});
        expect(saldosVisibles(tester), _saldosEnPantalla);
      },
    );

    testWidgets(
      'sin permiso de leer productos o almacenes no se ofrecen sus filtros',
      (tester) async {
        await abrir(tester, permisos: [Permisos.kardexLeer]);

        expect(find.text('Todos los productos'), findsNothing);
        expect(find.text('Todos los almacenes'), findsNothing);
        // El tipo y las fechas no dependen de otros permisos.
        expect(find.text('Todos los tipos'), findsOneWidget);
        expect(find.text('30 días'), findsOneWidget);
        expect(saldosVisibles(tester), _saldosEnPantalla);
      },
    );
  });

  group('recarga', () {
    testWidgets('recargar() vuelve a pedir la lista y recalcula los saldos', (
      tester,
    ) async {
      final llave = GlobalKey<KardexTabState>();
      await abrir(tester, llave: llave);
      expect(listas(), hasLength(1));
      expect(lotes(), hasLength(1));

      // Se registra un movimiento (como lo haria el boton "+" de la pantalla).
      servidor.agregar(
        _fila(
          175,
          'entrada',
          '3.000',
          '2026-11-16T06:10:00+00:00',
          refTipo: 'manual',
        ),
      );
      llave.currentState!.recargar();
      await pasar(tester);

      expect(listas(), hasLength(2));
      expect(listas().last.query, {'page': '1'});
      expect(lotes(), hasLength(2));
      expect(saldosVisibles(tester), ['Saldo 60', ..._saldosEnPantalla]);
      expect(find.text('13 movimientos'), findsOneWidget);
    });

    testWidgets('recargar() respeta los filtros vigentes', (tester) async {
      final llave = GlobalKey<KardexTabState>();
      await abrir(tester, llave: llave);
      await tester.tap(find.text('Todos los tipos'));
      await pasar(tester);
      await tester.tap(enHoja(find.text('Entrada')));
      await pasar(tester);

      llave.currentState!.recargar();
      await pasar(tester);

      expect(listas().last.query['tipo'], 'entrada');
    });

    testWidgets(
      'al deslizar para actualizar, un movimiento nuevo recalcula el saldo',
      (tester) async {
        await abrir(tester);
        expect(lotes(), hasLength(1));

        // Otro usuario registra un movimiento; esta pantalla solo desliza para
        // actualizar la lista (no pasa por recargar() de la pestana).
        servidor.agregar(
          _fila(176, 'salida', '1.000', '2026-11-16T06:20:00+00:00'),
        );
        // Es lo que ejecuta el gesto de deslizar (RefreshIndicator.onRefresh).
        // Sin `await`: el futuro espera la red y esta prueba usa el reloj
        // simulado.
        unawaited(
          tester
              .state<ListaPaginadaState<MovimientoKardex>>(
                find.byType(ListaPaginada<MovimientoKardex>),
              )
              .recargar(),
        );
        await pasar(tester);

        expect(
          lotes(),
          hasLength(2),
          reason: 'el saldo ya no cubre la fila nueva',
        );
        expect(saldosVisibles(tester), ['Saldo 56', ..._saldosEnPantalla]);
      },
    );

    testWidgets(
      'conserva los filtros y no vuelve a pedir nada al cambiar de pestana',
      (tester) async {
        tester.view.physicalSize = const Size(411, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: sesionConPermisos(_permisosTodos),
            child: MaterialApp(
              home: DefaultTabController(
                length: 2,
                child: Scaffold(
                  appBar: AppBar(
                    bottom: const TabBar(
                      tabs: [
                        Tab(text: 'Kardex'),
                        Tab(text: 'Otra'),
                      ],
                    ),
                  ),
                  body: TabBarView(
                    children: [
                      KardexTab(guardar: guardar),
                      const Center(child: Text('otra pestana')),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await esperarRed(tester);
        await tester.tap(find.text('Todos los tipos'));
        await pasar(tester);
        await tester.tap(enHoja(find.text('Salida')));
        await pasar(tester);
        final consultas = api.de('GET', ApiConstants.kardex).length;

        await tester.tap(find.text('Otra'));
        await tester.pumpAndSettle();
        expect(find.text('otra pestana'), findsOneWidget);
        await tester.tap(find.text('Kardex'));
        await tester.pumpAndSettle();

        expect(find.text('Salida'), findsOneWidget, reason: 'el filtro sigue');
        expect(find.text('Todos los tipos'), findsNothing);
        expect(api.de('GET', ApiConstants.kardex), hasLength(consultas));
      },
    );
  });

  group('ciclo de vida', () {
    /// Monta la pestana sin esperar la red (para poder cerrarla a medias).
    Future<void> montar(WidgetTester tester) async {
      tester.view.physicalSize = const Size(411, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: sesionConPermisos(_permisosTodos),
          child: MaterialApp(
            home: Scaffold(body: KardexTab(guardar: guardar)),
          ),
        ),
      );
    }

    testWidgets('si se cierra con la lista y el saldo en camino no falla', (
      tester,
    ) async {
      final retenedor = _Retenedor(api);
      ApiClient.instancia.adaptadorParaPruebas = retenedor;
      final liberar = retenedor.retener((_) => true);

      await montar(tester);
      await esperarRed(tester);
      // La pestana desaparece (por ejemplo, al cerrar sesion) y despues
      // responde el servidor: ni el listado ni el saldo deben tocar el estado.
      await tester.pumpWidget(const SizedBox());
      liberar.complete();
      await esperarRed(tester);

      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'si se cierra mientras exporta no entrega el archivo ni falla',
      (tester) async {
        await abrir(tester);
        await tester.tap(find.text('Todos los tipos'));
        await pasar(tester);
        await tester.tap(enHoja(find.text('Salida')));
        await pasar(tester);

        // Solo la peticion de la exportacion (la unica del historial con tipo).
        final retenedor = _Retenedor(api);
        ApiClient.instancia.adaptadorParaPruebas = retenedor;
        final liberar = retenedor.retener(
          (o) =>
              o.queryParameters['page_size'] == 100 &&
              o.queryParameters['tipo'] == 'salida',
        );
        await tester.tap(find.byTooltip('Exportar a CSV'));
        await esperarRed(tester);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        await tester.pumpWidget(const SizedBox());
        liberar.complete();
        await esperarRed(tester);

        expect(guardados, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('exportar a CSV', () {
    /// Registros del CSV entregado, sin la marca UTF-8 y sin el ultimo vacio.
    List<String> registros(ArchivoDescargado archivo) {
      final texto = utf8.decode(archivo.bytes.sublist(3));
      return texto.split('\r\n')..removeLast();
    }

    testWidgets('sin permiso para ver costos el CSV no lleva la columna de '
        'costo unitario', (tester) async {
      await abrir(tester, permisos: _permisosSinCostos);

      await tester.tap(find.byTooltip('Exportar a CSV'));
      await pasar(tester);

      final filas = registros(guardados.single);
      expect(filas, hasLength(13));
      expect(
        filas.first,
        'Fecha,SKU,Producto,Almacén,Tipo,Cantidad,Saldo,Origen,Referencia',
      );
      // La transferencia 169 conserva todo lo demas pero ya no el 100.00.
      expect(
        filas.singleWhere((f) => f.contains('Transferencia salida')),
        contains(
          ',PRD-0030,Manguera reforzada tipo 2,Almacén Oaxaca,'
          'Transferencia salida,-5,47,Transferencia,'
          'c524cb52-cae3-426c-b458-ee82f9c4626b',
        ),
      );
      for (final fila in filas) {
        expect(fila, isNot(contains('100.00')));
        expect(fila, isNot(contains('137.50')));
      }
    });

    testWidgets('entrega un CSV con los 12 movimientos, saldo incluido', (
      tester,
    ) async {
      await abrir(tester);

      await tester.tap(find.byTooltip('Exportar a CSV'));
      await pasar(tester);

      final archivo = guardados.single;
      expect(archivo.nombre, matches(RegExp(r'^kardex-\d{8}-\d{4}\.csv$')));
      expect(archivo.tipo, 'text/csv');
      // Marca UTF-8 para que Excel lea los acentos.
      expect(archivo.bytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);

      final filas = registros(archivo);
      expect(filas, hasLength(13)); // encabezado + 12
      expect(
        filas.first,
        'Fecha,SKU,Producto,Almacén,Tipo,Cantidad,Saldo,Costo unitario,'
        'Origen,Referencia',
      );
      // La transferencia 169: signo, saldo real (47), costo y referencia.
      final transferencia = filas.singleWhere(
        (f) => f.contains('Transferencia salida'),
      );
      expect(
        transferencia,
        contains(
          ',PRD-0030,Manguera reforzada tipo 2,Almacén Oaxaca,'
          'Transferencia salida,-5,47,100.00,Transferencia,'
          'c524cb52-cae3-426c-b458-ee82f9c4626b',
        ),
      );
      // La nota de credito 174 (+5, saldo 57, sin costo).
      expect(
        filas.singleWhere((f) => f.contains('81531327-9294')),
        contains(
          ',Entrada,5,57,,Nota de crédito,81531327-9294-4ed1-a37c-fe1627946d80',
        ),
      );

      expect(find.text('Se exportaron 12 movimientos.'), findsOneWidget);
      // El boton vuelve a estar disponible.
      expect(find.byTooltip('Exportar a CSV'), findsOneWidget);
    });

    testWidgets('exporta con los mismos filtros y conserva el saldo real', (
      tester,
    ) async {
      await abrir(tester);
      await tester.tap(find.text('Todos los tipos'));
      await pasar(tester);
      await tester.tap(enHoja(find.text('Salida')));
      await pasar(tester);
      final antes = lotes().length;

      await tester.tap(find.byTooltip('Exportar a CSV'));
      await pasar(tester);

      // Una sola peticion de exportacion, con el filtro de tipo.
      expect(lotes(), hasLength(antes + 1));
      expect(lotes().last.query['tipo'], 'salida');
      final filas = registros(guardados.single);
      expect(filas, hasLength(4)); // encabezado + 3 salidas
      // Saldo de todo el historial (45, 52, 32.5), no de las salidas solas.
      expect(filas.where((f) => f.contains(',Salida,-5,45,')), hasLength(1));
      expect(filas.where((f) => f.contains(',Salida,-5,52,')), hasLength(1));
      expect(
        filas.where((f) => f.contains(',Salida,-2.5,32.5,')),
        hasLength(1),
      );
      expect(find.text('Se exportaron 3 movimientos.'), findsOneWidget);
    });

    testWidgets('si el saldo no estaba calculado, el archivo lo calcula', (
      tester,
    ) async {
      var historialCaido = true;
      api.en('GET', ApiConstants.kardex, (p) {
        if (p.query['page_size'] == '100' && historialCaido) {
          return const Respuesta(500, {'detail': 'Error interno'});
        }
        return servidor.atender(p);
      });
      await abrir(tester);
      expect(saldosVisibles(tester), everyElement('Saldo —'));

      // Vuelve el servidor y se exporta sin tocar el aviso del saldo.
      historialCaido = false;
      await tester.tap(find.byTooltip('Exportar a CSV'));
      await pasar(tester);

      final filas = registros(guardados.single);
      expect(filas, hasLength(13));
      expect(
        filas.singleWhere((f) => f.contains('Transferencia salida')),
        contains(',Transferencia salida,-5,47,100.00,'),
      );
    });

    testWidgets(
      'si la respuesta de la exportacion es ilegible avisa el criterio',
      (tester) async {
        await abrir(tester);
        api.responde('GET', ApiConstants.kardex, {
          'count': 1,
          'page': 1,
          'page_size': 100,
          'num_pages': 1,
          'results': [
            {'movimiento_id': 'no-es-un-numero'},
          ],
        });

        await tester.tap(find.byTooltip('Exportar a CSV'));
        await pasar(tester);

        final aviso = tester.widget<Text>(
          find.descendant(
            of: find.byType(SnackBar),
            matching: find.byType(Text),
          ),
        );
        // Solo el criterio: no hay una causa del servidor que agregar.
        expect(aviso.data, _errorCriterio);
        expect(guardados, isEmpty);
        expect(find.byTooltip('Exportar a CSV'), findsOneWidget);
      },
    );

    testWidgets('los avisos tienen contraste suficiente con su texto blanco', (
      tester,
    ) async {
      await abrir(tester);
      Color fondoDelAviso() =>
          tester.widget<SnackBar>(find.byType(SnackBar)).backgroundColor!;
      Color textoDelAviso() => tester
          .widget<Text>(
            find.descendant(
              of: find.byType(SnackBar),
              matching: find.byType(Text),
            ),
          )
          .style!
          .color!;

      await tester.tap(find.byTooltip('Exportar a CSV'));
      await pasar(tester);
      expect(find.text('Se exportaron 12 movimientos.'), findsOneWidget);
      expect(
        _contraste(textoDelAviso(), fondoDelAviso()),
        greaterThanOrEqualTo(4.5),
        reason: 'aviso de exito',
      );

      api.responde('GET', ApiConstants.kardex, {
        'detail': 'Error interno',
      }, estado: 500);
      await tester.tap(find.byTooltip('Exportar a CSV'));
      await pasar(tester);
      // El aviso de exito sale (animacion) y entra el de error.
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining(_errorCriterio), findsOneWidget);
      expect(
        _contraste(textoDelAviso(), fondoDelAviso()),
        greaterThanOrEqualTo(4.5),
        reason: 'aviso de error',
      );
    });

    testWidgets(
      'si una fila llega dos veces al leer las paginas no se repite',
      (tester) async {
        await abrir(tester);
        await tester.tap(find.text('Todos los tipos'));
        await pasar(tester);
        await tester.tap(enHoja(find.text('Salida')));
        await pasar(tester);

        // Alguien registra un movimiento entre las dos lecturas: todo se corre
        // una fila y la 166 cierra la pagina 1 y abre la 2.
        final salidas = servidor.filas.where((f) => f['tipo'] == 'salida');
        final [s173, s166, s125] = salidas.toList();
        api.en('GET', ApiConstants.kardex, (p) {
          if (p.query['page_size'] == '100' && p.query['tipo'] == 'salida') {
            final pagina = int.parse(p.query['page']!);
            return Respuesta(200, {
              'count': 3,
              'page': pagina,
              'page_size': 100,
              'num_pages': 2,
              'results': pagina == 1 ? [s173, s166] : [s166, s125],
            });
          }
          return servidor.atender(p);
        });

        await tester.tap(find.byTooltip('Exportar a CSV'));
        await pasar(tester);

        final filas = registros(guardados.single);
        expect(filas, hasLength(4)); // encabezado + 3 (y no 4)
        expect(filas.where((f) => f.contains(',Salida,-5,45,')), hasLength(1));
        expect(find.text('Se exportaron 3 movimientos.'), findsOneWidget);
      },
    );

    testWidgets('con una sola fila el aviso va en singular', (tester) async {
      await abrir(tester);
      await tester.tap(find.text('Todos los almacenes'));
      await pasar(tester);
      await tester.tap(enHoja(find.text('Almacén Tampico')));
      await pasar(tester);

      await tester.tap(find.byTooltip('Exportar a CSV'));
      await pasar(tester);

      expect(find.text('Se exportó 1 movimiento.'), findsOneWidget);
    });

    testWidgets('sin movimientos avisa y no entrega ningun archivo', (
      tester,
    ) async {
      await abrir(tester);
      // Producto EJ-001 en Oaxaca: nunca tuvo movimientos ahi.
      await tester.tap(find.text('Todos los productos'));
      await pasar(tester);
      await tester.tap(enHoja(find.text('Bomba centrífuga 1/2 HP')));
      await pasar(tester);
      await tester.tap(find.text('Todos los almacenes'));
      await pasar(tester);
      await tester.tap(enHoja(find.text('Almacén Oaxaca')));
      await pasar(tester);
      expect(find.text('Sin movimientos con estos filtros'), findsOneWidget);

      await tester.tap(find.byTooltip('Exportar a CSV'));
      await pasar(tester);

      expect(
        find.text('No hay movimientos que exportar con estos filtros.'),
        findsOneWidget,
      );
      expect(guardados, isEmpty);
    });

    testWidgets(
      'si falla la consulta avisa con el texto del criterio y se puede reintentar',
      (tester) async {
        await abrir(tester);
        api.responde('GET', ApiConstants.kardex, {
          'detail': 'Error interno',
        }, estado: 500);

        await tester.tap(find.byTooltip('Exportar a CSV'));
        await pasar(tester);

        expect(
          find.textContaining(_errorCriterio),
          findsOneWidget,
          reason: 'el aviso',
        );
        expect(
          find.textContaining('Intente de nuevo en unos minutos.'),
          findsOneWidget,
        );
        expect(guardados, isEmpty);
        // El boton no se queda girando.
        expect(find.byTooltip('Exportar a CSV'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);

        api.en('GET', ApiConstants.kardex, (p) => servidor.atender(p));
        await tester.tap(find.byTooltip('Exportar a CSV'));
        await pasar(tester);
        expect(guardados, hasLength(1));
      },
    );

    testWidgets('si el servidor niega el permiso lo explica tras el criterio', (
      tester,
    ) async {
      await abrir(tester);
      api.responde('GET', ApiConstants.kardex, {
        'detail': 'No cuenta con permisos para esta operacion',
        'permiso_requerido': 'inventario:kardex:leer',
      }, estado: 403);

      await tester.tap(find.byTooltip('Exportar a CSV'));
      await pasar(tester);

      // Primero el mensaje del criterio y debajo la causa.
      final aviso = tester.widget<Text>(
        find.descendant(of: find.byType(SnackBar), matching: find.byType(Text)),
      );
      expect(
        aviso.data,
        '$_errorCriterio\nNo cuenta con permisos para esta operación.',
      );
      expect(guardados, isEmpty);
    });

    testWidgets(
      'si no se puede entregar el archivo lo dice con su propio texto',
      (tester) async {
        await abrir(
          tester,
          alGuardar: (_) async => throw StateError('sin hoja de compartir'),
        );

        await tester.tap(find.byTooltip('Exportar a CSV'));
        await pasar(tester);

        expect(
          find.text('No fue posible guardar el archivo CSV.'),
          findsOneWidget,
        );
        expect(find.text(_errorCriterio), findsNothing);
        expect(find.byTooltip('Exportar a CSV'), findsOneWidget);
      },
    );

    testWidgets('un doble toque no exporta dos veces', (tester) async {
      await abrir(tester);
      final antes = lotes().length;

      final boton = find.byTooltip('Exportar a CSV');
      await tester.tap(boton);
      await tester.tap(boton, warnIfMissed: false);
      await pasar(tester);

      expect(guardados, hasLength(1));
      expect(lotes(), hasLength(antes + 1));
    });

    testWidgets('mientras exporta el boton se cambia por un indicador', (
      tester,
    ) async {
      await abrir(tester);

      await tester.tap(find.byTooltip('Exportar a CSV'));
      await tester.pump();

      expect(find.byTooltip('Exportar a CSV'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await pasar(tester);
      expect(find.byTooltip('Exportar a CSV'), findsOneWidget);
    });

    testWidgets('un kardex enorme se exporta hasta el tope y lo avisa', (
      tester,
    ) async {
      servidor = _ServidorKardex([
        for (var i = 1; i <= 5100; i++)
          _fila(
            i,
            'entrada',
            '1.000',
            '2026-11-16T05:00:00+00:00',
            sku: 'GRANDE',
          ),
      ]);
      api.en('GET', ApiConstants.kardex, (p) => servidor.atender(p));
      await abrir(tester, alto: 800);

      await tester.tap(find.byTooltip('Exportar a CSV'));
      await pasar(tester, milisegundos: 3000);

      expect(registros(guardados.single), hasLength(5001));
      expect(
        find.text(
          'Se exportaron 5,000 movimientos (el máximo por archivo). Acote los '
          'filtros para exportar el resto. El saldo quedó vacío: el historial '
          'supera los 5,000 movimientos.',
        ),
        findsOneWidget,
      );
      // Sin saldo: la columna va vacia (nunca un numero inventado).
      expect(registros(guardados.single)[1], contains(',Entrada,1,,'));
    });
  });

  group('dentro de la pantalla de inventario', () {
    /// La pantalla base con la pestana Kardex y el boton flotante "+".
    Future<void> abrirPantalla(WidgetTester tester) async {
      tester.view.physicalSize = const Size(411, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      // Con un permiso de alta aparece el boton "+"; la pestana de almacenes
      // (la que alta exige leer) se muestra primero y el kardex, despues.
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: sesionConPermisos([
            Permisos.kardexLeer,
            Permisos.almacenesLeer,
            Permisos.almacenesCrear,
          ]),
          child: const MaterialApp(home: InventarioScreen()),
        ),
      );
      await esperarRed(tester);
      await tester.tap(
        find.descendant(of: find.byType(TabBar), matching: find.text('Kardex')),
      );
      await pasar(tester);
    }

    testWidgets('la pestana Kardex carga sus movimientos con saldo', (
      tester,
    ) async {
      await abrirPantalla(tester);

      expect(find.text('Manguera reforzada tipo 2'), findsWidgets);
      expect(saldosVisibles(tester), isNotEmpty);
      expect(find.text('12 movimientos'), findsOneWidget);
      expect(find.byTooltip('Exportar a CSV'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('la ultima fila no queda tapada por el boton flotante', (
      tester,
    ) async {
      await abrirPantalla(tester);

      // Hasta el final de la lista (el movimiento mas antiguo).
      await tester.drag(
        find.byType(ListaPaginada<MovimientoKardex>),
        const Offset(0, -3000),
      );
      await pasar(tester);

      // La linea mas baja de la ultima fila (su documento de origen) queda por
      // encima del boton: el margen inferior de la lista le deja sitio.
      final ultimaLinea = tester.getRect(
        find.text('Origen: Carga inicial · EJEMPLO'),
      );
      final boton = tester.getRect(find.byType(FloatingActionButton));
      expect(
        ultimaLinea.bottom,
        lessThanOrEqualTo(boton.top),
        reason: 'el margen inferior de la lista deja libre el boton "+"',
      );
    });

    testWidgets(
      'la pantalla puede recargar la pestana tras registrar un movimiento',
      (tester) async {
        await abrirPantalla(tester);
        final antes = listas().length;

        // Como hace InventarioScreen tras un movimiento, un ajuste o una
        // transferencia.
        servidor.agregar(
          _fila(175, 'entrada', '3.000', '2026-11-16T06:10:00+00:00'),
        );
        tester.state<KardexTabState>(find.byType(KardexTab)).recargar();
        await pasar(tester);

        expect(listas(), hasLength(antes + 1));
        expect(find.text('13 movimientos'), findsOneWidget);
        expect(find.text('Saldo 60'), findsOneWidget);
      },
    );
  });
}
