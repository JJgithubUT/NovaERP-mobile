import 'package:flutter_test/flutter_test.dart';
import 'package:novaerpmobile/core/utils/decimal.dart';
import 'package:novaerpmobile/models/inventario.dart';

/// Forma real de `GET /api/inventario/productos/` (catalogo_service.
/// serialize_producto), tomada de la base de desarrollo (producto EJ-001).
/// Los decimales viajan como cadena para no perder precision.
const _producto = {
  'id': 'f4cf36a5-450f-431a-af6e-68764fcf6e45',
  'sku': 'EJ-001',
  'nombre': 'Bomba centrífuga 1/2 HP',
  'descripcion': 'Producto de ejemplo 1',
  'costo_referencia': '137.5000',
  'precio_venta': '199.3800',
  'stock_minimo': '10.000',
  'activo': true,
};

/// Forma real de `GET /api/inventario/kardex/` (consulta_service.
/// serialize_kardex): sin saldo, con nombres en vez de ids.
Map<String, dynamic> _kardex(String tipo, {String cantidad = '5.000'}) => {
  'movimiento_id': 169,
  'sku': 'PRD-0030',
  'producto': 'Manguera reforzada tipo 2',
  'almacen': 'Almacén Oaxaca',
  'tipo': tipo,
  'cantidad': cantidad,
  'costo_unitario': '100.0000',
  'referencia_tipo': 'transferencia',
  'referencia_id': 'c524cb52-cae3-426c-b458-ee82f9c4626b',
  'ocurrido_en': '2026-11-16T05:47:05.838997+00:00',
};

void main() {
  test('Producto.fromJson conserva los decimales como cadena', () {
    final p = Producto.fromJson(Map<String, dynamic>.from(_producto));

    expect(p.sku, 'EJ-001');
    expect(p.descripcion, 'Producto de ejemplo 1');
    expect(p.costoReferencia, '137.5000');
    expect(p.precioVenta, '199.3800');
    expect(p.stockMinimo, '10.000');
    expect(p.activo, isTrue);
    expect(p.etiquetaEstado, 'Activo');
    expect(p.stockMinimoDec, Decimal.parse('10'));
  });

  test('Producto descontinuado se rotula "Descontinuado" y la descripcion '
      'puede ser nula', () {
    final p = Producto.fromJson({
      ..._producto,
      'descripcion': null,
      'activo': false,
    });

    expect(p.descripcion, isNull);
    expect(p.etiquetaEstado, 'Descontinuado');
  });

  test('Almacen.fromJson acepta una ubicacion vacia', () {
    final a = Almacen.fromJson({
      'id': 'a1',
      'nombre': 'Central',
      'ubicacion': null,
      'activo': false,
    });

    expect(a.ubicacion, isNull);
    expect(a.activo, isFalse);
    expect(a.etiquetaEstado, 'Inactivo');
  });

  test('StockDisponible.fromJson lee fisico, reservado y disponible', () {
    final s = StockDisponible.fromJson({
      'sku': 'EJ-001',
      'producto': 'Bomba centrífuga 1/2 HP',
      'almacen': 'Almacén Ejemplo Sur',
      'cantidad': '35.000',
      'reservado': '5.000',
      'disponible': '30.000',
    });

    expect(s.cantidad, '35.000');
    expect(s.reservado, '5.000');
    expect(s.disponibleDec, Decimal.parse('30'));
    expect(s.cantidadDec - s.reservadoDec, s.disponibleDec);
  });

  test('MovimientoKardex: el tipo decide si suma o resta', () {
    for (final tipo in [
      'entrada',
      'ajuste_positivo',
      'transferencia_entrada',
    ]) {
      final m = MovimientoKardex.fromJson(_kardex(tipo));
      expect(m.esEntrada, isTrue, reason: tipo);
      expect(m.cantidadConSigno, Decimal.parse('5'), reason: tipo);
    }
    for (final tipo in ['salida', 'ajuste_negativo', 'transferencia_salida']) {
      final m = MovimientoKardex.fromJson(_kardex(tipo));
      expect(m.esEntrada, isFalse, reason: tipo);
      expect(m.cantidadConSigno, Decimal.parse('-5'), reason: tipo);
    }
  });

  test('MovimientoKardex.fromJson lee la hora en UTC y el costo nulo', () {
    final m = MovimientoKardex.fromJson(_kardex('entrada'));
    final sinCosto = MovimientoKardex.fromJson({
      ..._kardex('salida'),
      'costo_unitario': null,
      'referencia_tipo': 'manual',
      'referencia_id': null,
    });

    expect(m.movimientoId, 169);
    expect(m.ocurridoEn?.isUtc, isTrue);
    expect(m.costoUnitario, '100.0000');
    expect(sinCosto.costoUnitario, isNull);
    expect(sinCosto.referenciaId, isNull);
  });

  test('Valuacion lee el cero en notacion cientifica del backend', () {
    final v = Valuacion.fromJson({
      'sku': 'PRD-0026',
      'producto': 'Banda en V tipo 2',
      'almacen': 'Almacén Villahermosa',
      'cantidad': '0.000',
      'costo_referencia': '1.0000',
      'valor_total': '0E-7',
    });
    final con = Valuacion.fromJson({
      'sku': 'EJ-001',
      'producto': 'Bomba centrífuga 1/2 HP',
      'almacen': 'Almacén Ejemplo Sur',
      'cantidad': '35.000',
      'costo_referencia': '137.5000',
      'valor_total': '4812.5000000',
    });

    expect(v.valorTotal, '0E-7');
    expect(v.valorTotalDec.esCero, isTrue);
    expect(con.valorTotalDec, Decimal.parse('4812.5'));
    expect(
      con.cantidadDec * Decimal.parse(con.costoReferencia),
      con.valorTotalDec,
    );
  });

  test('AlertaStock lee su forma del backend', () {
    final a = AlertaStock.fromJson({
      'id': 17,
      'producto_id': '0a0d739d-f679-483b-b263-a86bd770580e',
      'almacen_id': 'c1bee069-1480-4956-833b-be786dcd79ec',
      'cantidad_al_disparo': '20.000',
      'disparada_en': '2026-11-16T16:26:03.823785+00:00',
      'notificada': false,
    });

    expect(a.id, 17);
    expect(a.notificada, isFalse);
    expect(a.cantidadAlDisparoDec, Decimal.parse('20'));
    expect(a.disparadaEn?.isUtc, isTrue);
  });
}
