/// Entidades del modulo de inventario, con la forma exacta que devuelven los
/// serializadores de inventario/services/*.py.
///
/// Los decimales se conservan como cadena porque asi viajan (para no perder
/// precision); el formateo vive en core/utils/formato.dart y la aritmetica en
/// core/utils/decimal.dart.
library;

import '../core/utils/decimal.dart';

class Producto {
  final String id;
  final String sku;
  final String nombre;
  final String? descripcion;
  final String costoReferencia;
  final String precioVenta;
  final String stockMinimo;
  final bool activo;

  const Producto({
    required this.id,
    required this.sku,
    required this.nombre,
    required this.costoReferencia,
    required this.precioVenta,
    required this.stockMinimo,
    required this.activo,
    this.descripcion,
  });

  factory Producto.fromJson(Map<String, dynamic> json) => Producto(
    id: json['id']?.toString() ?? '',
    sku: json['sku']?.toString() ?? '',
    nombre: json['nombre']?.toString() ?? '',
    descripcion: json['descripcion']?.toString(),
    costoReferencia: json['costo_referencia']?.toString() ?? '0',
    precioVenta: json['precio_venta']?.toString() ?? '0',
    stockMinimo: json['stock_minimo']?.toString() ?? '0',
    activo: json['activo'] == true,
  );

  /// Estado tal como lo nombra el criterio de aceptacion de la baja (HU60).
  String get etiquetaEstado => activo ? 'Activo' : 'Descontinuado';

  Decimal get stockMinimoDec => Decimal.tryParse(stockMinimo) ?? Decimal.cero;
}

class Almacen {
  final String id;
  final String nombre;
  final String? ubicacion;
  final bool activo;

  const Almacen({
    required this.id,
    required this.nombre,
    required this.activo,
    this.ubicacion,
  });

  factory Almacen.fromJson(Map<String, dynamic> json) => Almacen(
    id: json['id']?.toString() ?? '',
    nombre: json['nombre']?.toString() ?? '',
    ubicacion: json['ubicacion']?.toString(),
    activo: json['activo'] == true,
  );

  String get etiquetaEstado => activo ? 'Activo' : 'Inactivo';
}

/// Fila de la vista SQL v_stock_disponible. Ojo: expone el SKU y el NOMBRE del
/// almacen, no sus UUIDs (por eso el backend traduce ?producto_id= internamente).
class StockDisponible {
  final String sku;
  final String producto;
  final String almacen;
  final String cantidad;
  final String reservado;
  final String disponible;

  const StockDisponible({
    required this.sku,
    required this.producto,
    required this.almacen,
    required this.cantidad,
    required this.reservado,
    required this.disponible,
  });

  factory StockDisponible.fromJson(Map<String, dynamic> json) =>
      StockDisponible(
        sku: json['sku']?.toString() ?? '',
        producto: json['producto']?.toString() ?? '',
        almacen: json['almacen']?.toString() ?? '',
        cantidad: json['cantidad']?.toString() ?? '0',
        reservado: json['reservado']?.toString() ?? '0',
        disponible: json['disponible']?.toString() ?? '0',
      );

  /// Existencia fisica, reservada y disponible como decimal exacto.
  Decimal get cantidadDec => Decimal.tryParse(cantidad) ?? Decimal.cero;
  Decimal get reservadoDec => Decimal.tryParse(reservado) ?? Decimal.cero;
  Decimal get disponibleDec => Decimal.tryParse(disponible) ?? Decimal.cero;
}

/// Fila del kardex (v_kardex): el historial de movimientos ya resuelto con
/// nombres en vez de ids.
class MovimientoKardex {
  final int? movimientoId;
  final String sku;
  final String producto;
  final String almacen;
  final String tipo;
  final String cantidad;
  final String? costoUnitario;
  final String? referenciaTipo;
  final String? referenciaId;
  final DateTime? ocurridoEn;

  const MovimientoKardex({
    required this.sku,
    required this.producto,
    required this.almacen,
    required this.tipo,
    required this.cantidad,
    this.movimientoId,
    this.costoUnitario,
    this.referenciaTipo,
    this.referenciaId,
    this.ocurridoEn,
  });

  factory MovimientoKardex.fromJson(Map<String, dynamic> json) {
    final fecha = json['ocurrido_en']?.toString();
    return MovimientoKardex(
      movimientoId: (json['movimiento_id'] as num?)?.toInt(),
      sku: json['sku']?.toString() ?? '',
      producto: json['producto']?.toString() ?? '',
      almacen: json['almacen']?.toString() ?? '',
      tipo: json['tipo']?.toString() ?? '',
      cantidad: json['cantidad']?.toString() ?? '0',
      costoUnitario: json['costo_unitario']?.toString(),
      referenciaTipo: json['referencia_tipo']?.toString(),
      referenciaId: json['referencia_id']?.toString(),
      ocurridoEn: fecha == null ? null : DateTime.tryParse(fecha),
    );
  }

  /// Si el movimiento suma o resta stock. Lo decide el tipo, no el signo de la
  /// cantidad: el backend siempre guarda cantidades positivas.
  bool get esEntrada => const {
    'entrada',
    'ajuste_positivo',
    'transferencia_entrada',
  }.contains(tipo);

  Decimal get cantidadDec => Decimal.tryParse(cantidad) ?? Decimal.cero;

  /// Cantidad con el signo que le corresponde segun el tipo.
  Decimal get cantidadConSigno => esEntrada ? cantidadDec : -cantidadDec;
}

/// Fila de v_valuacion_inventario: cuanto vale el inventario a costo.
class Valuacion {
  final String sku;
  final String producto;
  final String almacen;
  final String cantidad;
  final String costoReferencia;
  final String valorTotal;

  const Valuacion({
    required this.sku,
    required this.producto,
    required this.almacen,
    required this.cantidad,
    required this.costoReferencia,
    required this.valorTotal,
  });

  factory Valuacion.fromJson(Map<String, dynamic> json) => Valuacion(
    sku: json['sku']?.toString() ?? '',
    producto: json['producto']?.toString() ?? '',
    almacen: json['almacen']?.toString() ?? '',
    cantidad: json['cantidad']?.toString() ?? '0',
    costoReferencia: json['costo_referencia']?.toString() ?? '0',
    valorTotal: json['valor_total']?.toString() ?? '0',
  );

  /// El backend manda el cero como "0E-7": se lee con `Decimal`, que la
  /// entiende.
  Decimal get cantidadDec => Decimal.tryParse(cantidad) ?? Decimal.cero;
  Decimal get valorTotalDec => Decimal.tryParse(valorTotal) ?? Decimal.cero;
}

/// Alerta de stock por debajo del minimo configurado en el producto.
class AlertaStock {
  final int id;
  final String productoId;
  final String almacenId;
  final String cantidadAlDisparo;
  final DateTime? disparadaEn;
  final bool notificada;

  const AlertaStock({
    required this.id,
    required this.productoId,
    required this.almacenId,
    required this.cantidadAlDisparo,
    required this.notificada,
    this.disparadaEn,
  });

  factory AlertaStock.fromJson(Map<String, dynamic> json) {
    final fecha = json['disparada_en']?.toString();
    return AlertaStock(
      id: (json['id'] as num?)?.toInt() ?? 0,
      productoId: json['producto_id']?.toString() ?? '',
      almacenId: json['almacen_id']?.toString() ?? '',
      cantidadAlDisparo: json['cantidad_al_disparo']?.toString() ?? '0',
      disparadaEn: fecha == null ? null : DateTime.tryParse(fecha),
      notificada: json['notificada'] == true,
    );
  }

  Decimal get cantidadAlDisparoDec =>
      Decimal.tryParse(cantidadAlDisparo) ?? Decimal.cero;
}
