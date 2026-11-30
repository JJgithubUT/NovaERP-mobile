/// Configuracion de acceso al backend Django de NovaERP.
///
/// baseUrl y tenantSlug se inyectan en tiempo de compilacion para no tener que
/// tocar codigo al cambiar de entorno:
///
///   flutter run --dart-define-from-file=config/dev.json
///
/// 10.0.2.2 es el host de la maquina de desarrollo visto desde el emulador de
/// Android; en un dispositivo fisico hay que poner la IP de la LAN.
class ApiConstants {
  static const String _baseUrlCrudo = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://127.0.0.1:8000',
  );

  /// Base del API, siempre sin barra final: las rutas de abajo ya empiezan por
  /// '/', y dejar la barra produce URLs con '//' que confunden al depurar.
  static String get baseUrl => _baseUrlCrudo.endsWith('/')
      ? _baseUrlCrudo.substring(0, _baseUrlCrudo.length - 1)
      : _baseUrlCrudo;

  /// El backend es multi-tenant y exige el slug en el login. Se fija por
  /// compilacion: esta app se distribuye por empresa, asi que el usuario solo
  /// captura correo y contrasena.
  static const String tenantSlug = String.fromEnvironment(
    'TENANT_SLUG',
    defaultValue: 'demo',
  );

  // --- Autenticacion. El login es de dos fases: la contrasena solo devuelve
  // un reto de segundo factor; el token de sesion lo emite /otp/.
  static const String login = '/api/auth/login/';
  static const String otp = '/api/auth/otp/';
  static const String logout = '/api/auth/logout/';
  static const String recuperarPassword = '/api/auth/recuperar/';
  static const String restablecerPassword = '/api/auth/restablecer/';

  // --- Contexto del usuario autenticado: perfil, roles, permisos y modulos.
  static const String me = '/api/core/me/';

  // --- Sesiones propias (RF-19).
  static const String sesiones = '/api/core/sesiones/';
  static const String sesionesCerrarOtras = '/api/core/sesiones/cerrar-otras/';

  /// Ruta de una sesion concreta, por su jti (DELETE = logout remoto).
  static String sesion(String jti) => '/api/core/sesiones/$jti/';

  // --- Personal (EP01). Directorio, alta, edicion y estado de usuarios.
  static const String usuarios = '/api/core/usuarios/';
  static const String roles = '/api/core/roles/';

  /// Catalogo maestro de permisos, agrupado por dominio (selector de roles).
  static const String permisos = '/api/core/permisos/';

  // --- Auditoria (EP04). Bitacora del tenant y su exportacion a CSV o PDF.
  static const String bitacora = '/api/core/bitacora/';
  static const String bitacoraExportar = '/api/core/bitacora/export/';

  // --- Reportes (EP05). Actividad de usuarios; con ?formato=csv|pdf exporta.
  static const String reporteActividad = '/api/core/reportes/actividad/';

  // --- Inventario (EP06). Catalogos, operaciones de stock y consultas.
  static const String productos = '/api/inventario/productos/';
  static const String almacenes = '/api/inventario/almacenes/';
  static const String movimientos = '/api/inventario/movimientos/';
  static const String ajustes = '/api/inventario/ajustes/';
  static const String transferencias = '/api/inventario/transferencias/';
  static const String stockDisponible = '/api/inventario/stock-disponible/';
  static const String kardex = '/api/inventario/kardex/';
  static const String valuacion = '/api/inventario/valuacion/';
  static const String alertasStockMinimo =
      '/api/inventario/alertas-stock-minimo/';

  /// Ruta del acuse de una alerta de stock minimo (POST = marcar notificada).
  static String alertaNotificar(int id) =>
      '/api/inventario/alertas-stock-minimo/$id/notificar/';

  /// Base de la URL de activacion que se comparte al dar de alta un usuario,
  /// p. ej. 'https://erp.miempresa.com/activar'.
  ///
  /// El backend entrega el token pero NO arma la URL: la pantalla de activacion
  /// vive en el frontend web. Sin este valor la app comparte el token solo, en
  /// vez de inventar un dominio que no existe.
  static const String activacionUrlBase = String.fromEnvironment(
    'ACTIVACION_URL_BASE',
  );

  /// URL completa de activacion, o null si no hay base configurada.
  static String? enlaceActivacion(String token) {
    if (activacionUrlBase.isEmpty) return null;
    final base = activacionUrlBase.endsWith('/')
        ? activacionUrlBase.substring(0, activacionUrlBase.length - 1)
        : activacionUrlBase;
    return '$base?token=$token';
  }
}
