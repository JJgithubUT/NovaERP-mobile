import '../../../core/network/api_exception.dart';
import '../../../core/utils/formato.dart';

/// BASE de inventario: arma el texto de error que ve el usuario cuando falla
/// una operacion. Ya hecho: ninguna HU lo edita.
///
/// Cada historia de EP06 fija un mensaje general ("No fue posible registrar el
/// producto."). Ese mensaje va SIEMPRE primero; debajo se agrega la causa que
/// el servidor explica cuando sirve de algo al usuario:
///
///   422 / 400 / 404  -> el `detail` del backend ("SKU ya existe en este
///                       tenant."); si trae `stock_actual`, se agrega la
///                       existencia real.
///   403              -> "No cuenta con permisos para esta operación."
///   sin red          -> "No se pudo conectar con el servidor..." (sin la URL
///                       tecnica que arma `ApiClient` para depurar)
///   5xx / otro       -> "Intente de nuevo en unos minutos."
///
/// [criterio] es el texto fijo del issue, tal cual (con su punto final).
String textoDeError(Object error, String criterio) {
  if (error is! ApiException) return criterio;

  final causa = causaDeError(error);
  return causa == null ? criterio : '$criterio\n$causa';
}

/// Solo la causa (la segunda linea de [textoDeError]), o null si no hay nada
/// util que agregar.
String? causaDeError(ApiException e) {
  if (e.esErrorDeRed) {
    return 'No se pudo conectar con el servidor. Revise su conexión e '
        'intente de nuevo.';
  }
  if (e.esPermisoDenegado) {
    return 'No cuenta con permisos para esta operación.';
  }

  final estado = e.statusCode ?? 0;
  if (estado >= 500) return 'Intente de nuevo en unos minutos.';

  var causa = e.mensaje.trim();
  if (causa.isEmpty) return null;

  // El 422 de stock insuficiente trae la existencia real: se muestra para que
  // el usuario sepa cuanto puede sacar.
  final existencia = e.extra?['stock_actual']?.toString();
  if (existencia != null && existencia.isNotEmpty) {
    causa = '$causa Existencia actual: ${Formato.cantidad(existencia)}.';
  }
  return causa;
}
