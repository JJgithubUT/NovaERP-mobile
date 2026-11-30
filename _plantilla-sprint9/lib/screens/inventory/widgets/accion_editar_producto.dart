import 'package:flutter/material.dart';

import '../../../core/widgets/accion_tile.dart';
import '../../../models/inventario.dart';

/// HU59 - Edicion de datos de un producto.
///
/// Guia: Fila de accion de la ficha del producto
/// (screens/inventory/detalle_producto.dart). Visible solo con
/// `Permisos.productosEditar`. Al tocarla abre un formulario (crear
/// `forms/editar_producto_form.dart`, con `PantallaFormulario`) con los datos
/// vigentes; SKU y nombre se muestran sin editar. Campos editables:
/// descripcion, costo de referencia, precio de venta y stock minimo. Enviar
/// SOLO los campos que cambiaron con `InventarioService.editarProducto`
/// (comparar con `Decimal`), pedir confirmacion antes de guardar y avisar si
/// cambia el costo (revalua todo el inventario del producto). Llamar a
/// [onEditado] al terminar.
///
/// Criterios (issue #17): la edicion no afecta los movimientos ya registrados
/// (la hace el backend); campos editables segun el issue: descripcion, precio
/// de venta, costo de referencia, unidad de medida y stock minimo. La unidad
/// de medida no existe en el backend: no mostrarla. Error: "No fue posible
/// actualizar la información del producto."
///
/// Piezas de la base: `AccionTile` (core/widgets), `PantallaFormulario`,
/// `textoDeError` y `Decimal`.
///
/// Contrato que usa la ficha: conservar el nombre de la clase y sus
/// parametros.
class AccionEditarProducto extends StatelessWidget {
  const AccionEditarProducto({
    super.key,
    required this.producto,
    required this.onEditado,
  });

  final Producto producto;

  /// Se llama tras guardar: la ficha vuelve al catalogo, que se recarga.
  final VoidCallback onEditado;

  @override
  Widget build(BuildContext context) {
    // TODO(HU59): implementar la accion.
    return const AccionTile(
      icono: Icons.edit_outlined,
      etiqueta: 'Editar producto',
      detalle: 'HU59 pendiente',
      onTap: _sinAccion,
      deshabilitado: true,
    );
  }

  static void _sinAccion() {}
}
