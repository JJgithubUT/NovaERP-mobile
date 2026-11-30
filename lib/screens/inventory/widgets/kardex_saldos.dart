import '../../../core/utils/decimal.dart';
import '../../../models/inventario.dart';

/// HU66 - Saldo resultante de cada movimiento del kardex (criterio 3 del issue:
/// "Cada fila indica el saldo resultante tras el movimiento").
///
/// Logica pura, sin Flutter: la usan la pestana (`kardex_tab.dart`) y la
/// exportacion a CSV (`kardex_csv.dart`).
///
/// El backend NO entrega el saldo: la vista `v_kardex` solo trae las columnas
/// del movimiento (ver `MovimientoKardex`). Se reconstruye en el cliente como
/// el saldo corrido de cada par (SKU, almacen):
///
///   1. se agrupa el historial por (sku, almacen);
///   2. cada grupo se ordena de lo mas antiguo a lo mas reciente por
///      (ocurridoEn, movimientoId): el id desempata los movimientos que
///      comparten instante (una carga inicial o una transferencia registran
///      varias filas en el mismo momento);
///   3. se acumula `cantidadConSigno` (la cantidad es siempre positiva y el
///      tipo decide si suma o resta) con `Decimal`, nunca con `double`.
///
/// El resultado es valido SOLO si [historial] trae TODO el historial de cada
/// par que contiene (sin filtrar por tipo ni por fechas): con un hueco, el
/// saldo de todo lo posterior queda desfasado. Quien llama es responsable de
/// pedir el historial completo (la pestana lo hace y, si no cabe, no muestra
/// saldo).
///
/// Verificado contra datos reales de la base de desarrollo: PRD-0030 en el
/// almacen Oaxaca (movimientos 165 a 174) da 50, 45, 55, 52, 47, 53, 57, 52,
/// 57 y el ultimo coincide con la existencia fisica actual (57).
///
/// Devuelve `movimientoId -> saldo despues de ese movimiento`. Detalles:
///  - una fila repetida (mismo id) cuenta una sola vez: paginar mientras
///    alguien registra un movimiento desplaza las filas y puede traer la
///    misma dos veces;
///  - una fila sin id suma al saldo de las que le siguen pero no aparece en el
///    resultado (no hay con que identificarla).
Map<int, Decimal> calcularSaldos(List<MovimientoKardex> historial) {
  final grupos = <(String, String), List<MovimientoKardex>>{};
  for (final fila in sinRepetidos(historial)) {
    (grupos[(fila.sku, fila.almacen)] ??= <MovimientoKardex>[]).add(fila);
  }

  final saldos = <int, Decimal>{};
  for (final filas in grupos.values) {
    filas.sort(_cronologico);
    var saldo = Decimal.cero;
    for (final fila in filas) {
      saldo += fila.cantidadConSigno;
      final id = fila.movimientoId;
      if (id != null) saldos[id] = saldo;
    }
  }
  return saldos;
}

/// Quita las filas repetidas (mismo id de movimiento), conservando el orden y
/// la primera aparicion. Paginar mientras alguien registra un movimiento
/// desplaza las filas y puede traer la misma dos veces: sin esto, el saldo o el
/// archivo exportado la contarian doble. Las filas sin id se conservan todas
/// (no hay con que identificarlas).
List<MovimientoKardex> sinRepetidos(List<MovimientoKardex> filas) {
  final vistos = <int>{};
  return [
    for (final fila in filas)
      if (fila.movimientoId == null || vistos.add(fila.movimientoId!)) fila,
  ];
}

/// True si [saldos] tiene el saldo de TODAS las filas con id de [filas].
///
/// Sirve para saber si un calculo anterior sigue valiendo para lo que se esta
/// mostrando: un movimiento registrado despues del calculo no esta en el mapa.
bool saldosCubren(Map<int, Decimal> saldos, Iterable<MovimientoKardex> filas) {
  for (final fila in filas) {
    final id = fila.movimientoId;
    if (id != null && !saldos.containsKey(id)) return false;
  }
  return true;
}

/// Orden ascendente por instante y luego por id. Lo que no tiene fecha o id se
/// considera lo mas antiguo (no pasa con la API real: siempre vienen).
int _cronologico(MovimientoKardex a, MovimientoKardex b) {
  final fechaA = a.ocurridoEn;
  final fechaB = b.ocurridoEn;
  if (fechaA != null && fechaB != null) {
    final porFecha = fechaA.compareTo(fechaB);
    if (porFecha != 0) return porFecha;
  } else if (fechaA != null || fechaB != null) {
    return fechaA == null ? -1 : 1;
  }

  final idA = a.movimientoId;
  final idB = b.movimientoId;
  if (idA != null && idB != null) return idA.compareTo(idB);
  if (idA != null || idB != null) return idA == null ? -1 : 1;
  return 0;
}
