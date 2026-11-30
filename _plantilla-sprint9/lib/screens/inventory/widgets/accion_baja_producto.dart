import 'package:flutter/material.dart';

import '../../../core/widgets/accion_tile.dart';
import '../../../models/inventario.dart';

/// HU60 - Baja o descontinuacion de un producto.
///
/// Guia: Fila de accion de la ficha del producto
/// (screens/inventory/detalle_producto.dart). Visible solo con
/// `Permisos.productosEliminar`; si el producto ya no esta [activo] se
/// muestra deshabilitada. Pedir confirmacion explicita (avisar si el producto
/// aun tiene existencias, con `InventarioService.existencias`) y llamar a
/// `InventarioService.darDeBajaProducto` (DELETE = baja logica: el backend
/// pone activo=false y conserva historial y kardex; no hay endpoint para
/// reactivar). Avisar con [onBaja].
///
/// Criterios (issue #15): baja logica ("Descontinuado"); conserva el
/// historial de movimientos y el kardex; deja de estar disponible para nuevas
/// operaciones (el backend rechaza movimientos de un producto dado de baja).
/// Error de operacion: "No fue posible descontinuar el producto."
///
/// Piezas de la base: `AccionTile` (core/widgets), `PantallaFormulario`,
/// `textoDeError` y `Decimal`.
///
/// Contrato que usa la ficha: conservar el nombre de la clase y sus
/// parametros.
class AccionBajaProducto extends StatelessWidget {
  const AccionBajaProducto({
    super.key,
    required this.producto,
    required this.activo,
    required this.onBaja,
  });

  final Producto producto;

  /// Estado actual en pantalla (puede haber cambiado desde que se abrio).
  final bool activo;

  /// Se llama tras la baja, para que la ficha pinte "Descontinuado".
  final VoidCallback onBaja;

  @override
  Widget build(BuildContext context) {
    // TODO(HU60): implementar la accion.
    return const AccionTile(
      icono: Icons.remove_circle_outline,
      etiqueta: 'Descontinuar producto',
      detalle: 'HU60 pendiente',
      onTap: _sinAccion,
      deshabilitado: true,
    );
  }

  static void _sinAccion() {}
}
