import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novaerpmobile/core/network/api_client.dart';
import 'package:novaerpmobile/models/usuario.dart';
import 'package:novaerpmobile/providers/auth_provider.dart';

/// Ayuda de pruebas (EP06): un backend simulado para probar pantallas sin red.
///
/// Bajo `flutter test` el cliente HTTP responde 400 a todo; con [ApiFalsa] cada
/// prueba declara las rutas que le importan y despues revisa que peticiones
/// salieron (metodo, ruta, query y cuerpo):
///
/// ```dart
/// final api = ApiFalsa.instalar();
/// api.responde('GET', '/api/inventario/productos/', {
///   'count': 1, 'page': 1, 'page_size': 20, 'num_pages': 1,
///   'results': [ ...producto... ],
/// });
/// await tester.pumpWidget(...);
/// await esperarRed(tester);
/// expect(api.de('GET', '/api/inventario/productos/'), hasLength(1));
/// ```
class Peticion {
  const Peticion(this.metodo, this.ruta, this.query, this.cuerpo);

  final String metodo;
  final String ruta;

  /// Query string ya decodificado (todo como texto).
  final Map<String, String> query;
  final dynamic cuerpo;

  @override
  String toString() => '$metodo $ruta $query $cuerpo';
}

class Respuesta {
  const Respuesta(this.estado, this.cuerpo);

  final int estado;
  final Object? cuerpo;
}

class ApiFalsa implements HttpClientAdapter {
  ApiFalsa._();

  /// Instala el adaptador simulado en el cliente unico de la app y simula el
  /// almacen seguro del token (sin el, el cliente falla al leer el token).
  /// Llamar en `setUp`; en `tearDown`, [restaurar].
  static ApiFalsa instalar() {
    // Las pruebas que no son de widgets (solo del servicio) no inicializan el
    // enlace con la plataforma: sin esto, el canal del almacen seguro falla.
    TestWidgetsFlutterBinding.ensureInitialized();
    final falsa = ApiFalsa._();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_canalAlmacen, (_) async => null);
    ApiClient.instancia.adaptadorParaPruebas = falsa;
    return falsa;
  }

  static const _canalAlmacen = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );

  static void restaurar() {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_canalAlmacen, null);
    ApiClient.instancia.adaptadorParaPruebas = HttpClientAdapterVacio();
  }

  /// Todo lo que salio, en orden.
  final peticiones = <Peticion>[];

  final _manejadores = <String, Respuesta Function(Peticion)>{};

  /// Respuesta fija para `metodo ruta`.
  void responde(
    String metodo,
    String ruta,
    Object? cuerpo, {
    int estado = 200,
  }) => en(metodo, ruta, (_) => Respuesta(estado, cuerpo));

  /// Que hacer con una ruta sin manejador. Por defecto responde 404 con el
  /// detalle de la peticion (para que la prueba falle con un mensaje util).
  /// [respondeTodoVacio] la cambia por listas vacias en todo GET.
  Respuesta Function(Peticion) alNoEncontrar = _noSimulada;

  static Respuesta _noSimulada(Peticion p) =>
      Respuesta(404, {'detail': 'Ruta no simulada: $p'});

  /// Todo GET sin manejador responde una lista vacia (y cualquier otro metodo
  /// 404). Para pruebas de pantallas completas donde solo importan algunas
  /// rutas.
  void respondeTodoVacio() => alNoEncontrar = (p) => p.metodo == 'GET'
      ? Respuesta(200, pagina(const []))
      : _noSimulada(p);

  /// Respuesta calculada a partir de la peticion (por ejemplo, segun la pagina
  /// o el filtro pedido).
  void en(String metodo, String ruta, Respuesta Function(Peticion) manejador) {
    _manejadores['${metodo.toUpperCase()} $ruta'] = manejador;
  }

  /// Las peticiones que salieron para `metodo ruta`.
  List<Peticion> de(String metodo, String ruta) => peticiones
      .where((p) => p.metodo == metodo.toUpperCase() && p.ruta == ruta)
      .toList();

  /// Sobre paginado del backend con [filas] (una sola pagina).
  static Map<String, dynamic> pagina(
    List<Map<String, dynamic>> filas, {
    int paginaActual = 1,
    int numPaginas = 1,
    int? total,
  }) => {
    'count': total ?? filas.length,
    'page': paginaActual,
    'page_size': 20,
    'num_pages': numPaginas,
    'results': filas,
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final peticion = Peticion(
      options.method.toUpperCase(),
      options.uri.path,
      Map<String, String>.from(options.uri.queryParameters),
      options.data,
    );
    peticiones.add(peticion);

    final manejador = _manejadores['${peticion.metodo} ${peticion.ruta}'];
    final respuesta = (manejador ?? alNoEncontrar)(peticion);

    return ResponseBody.fromString(
      jsonEncode(respuesta.cuerpo ?? const {}),
      respuesta.estado,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Adaptador que no responde nada: deja el cliente como estaba tras una
/// prueba (el cliente real de Dio no se puede reconstruir, es un singleton).
class HttpClientAdapterVacio implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString('{}', 400);

  @override
  void close({bool force = false}) {}
}

/// Sesion activa con exactamente estos permisos (sin pasar por el login).
AuthProvider sesionConPermisos(Iterable<String> permisos) {
  final auth = AuthProvider();
  auth.simularContexto(
    ContextoSesion.fromJson({
      'usuario': {
        'id': 'u1',
        'nombre_completo': 'Usuario de Prueba',
        'correo': 'prueba@acme.com',
        'estado': 'ACTIVO',
        'mfa_enrolado': true,
      },
      'tenant': {
        'id': 't1',
        'slug': 'acme',
        'razon_social': 'Acme',
        'estado': 'ACTIVO',
        'plan': 'BUSINESS',
      },
      'roles': ['Prueba'],
      'es_admin': false,
      'permisos': [
        for (final p in permisos) {'codigo': p},
      ],
      'modulos': [
        {'codigo': 'INVENTARIO'},
      ],
    }),
  );
  return auth;
}

/// Deja que terminen las peticiones (reales, fuera del reloj falso del test) y
/// pinta. Mismo truco que usan las pruebas de EP05.
Future<void> esperarRed(WidgetTester tester, {int milisegundos = 300}) async {
  await tester.runAsync(
    () => Future<void>.delayed(Duration(milliseconds: milisegundos)),
  );
  await tester.pump(const Duration(milliseconds: 100));
}
