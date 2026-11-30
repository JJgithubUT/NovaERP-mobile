import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/auth/permisos.dart';
import '../../../core/widgets/accion_tile.dart';
import '../../../models/inventario.dart';
import '../../../providers/auth_provider.dart';
import '../forms/editar_producto_form.dart';

/// HU59 - Edicion de datos de un producto. Fila de accion de la ficha del
/// producto (screens/inventory/detalle_producto.dart).
///
/// Que hace: con el permiso `inventario:productos:editar` muestra la fila
/// "Editar producto" (sin el permiso no se pinta nada). Al tocarla abre el
/// formulario de forms/editar_producto_form.dart, que precarga los datos,
/// pide confirmacion y envia solo lo que cambio. Si se guardo, avisa
/// "Producto actualizado." y llama a [onEditado].
///
/// El aviso se muestra con el `ScaffoldMessenger` de la propia fila ANTES de
/// llamar a [onEditado]: la ficha se cierra en ese callback (sus datos ya no
/// son vigentes) y el aviso sigue visible sobre el catalogo.
///
/// Criterios (issue #17): la edicion no afecta movimientos ya registrados.
/// Campos editables segun el issue: descripcion, precio de venta, costo de
/// referencia, unidad de medida y stock minimo (el backend no tiene unidad
/// de medida). Error: "No fue posible actualizar la información del
/// producto."
///
/// Contrato que usa la ficha: conservar el nombre de la clase y sus
/// parametros.
class AccionEditarProducto extends StatefulWidget {
  const AccionEditarProducto({
    super.key,
    required this.producto,
    required this.onEditado,
  });

  final Producto producto;

  /// Se llama tras guardar: la ficha vuelve al catalogo, que se recarga.
  final VoidCallback onEditado;

  @override
  State<AccionEditarProducto> createState() => _AccionEditarProductoState();
}

class _AccionEditarProductoState extends State<AccionEditarProducto> {
  /// El formulario ya esta abierto: un doble toque no apila dos.
  bool _abierto = false;

  Future<void> _editar() async {
    if (_abierto) return;
    _abierto = true;

    // Se toma antes de esperar: el mensajero vive en la app, no en esta fila.
    final mensajero = ScaffoldMessenger.of(context);
    try {
      final guardado = await abrirEditarProducto(context, widget.producto);
      if (!guardado) return;

      mensajero
        // Reemplaza a cualquier aviso anterior que siga a la vista (por
        // ejemplo el de otra operacion reciente) en vez de esperar su turno.
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            // Verde oscuro: el verde de `AppColors.success` no llega al
            // contraste minimo con texto blanco.
            backgroundColor: Colors.green.shade800,
            content: const Text(
              'Producto actualizado.',
              style: TextStyle(color: Colors.white),
            ),
          ),
        );
      // La fila siempre sigue en pantalla mientras el formulario esta abierto,
      // pero un callback sobre una ficha ya cerrada no debe ejecutarse.
      if (mounted) widget.onEditado();
    } finally {
      _abierto = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (!auth.puede(Permisos.productosEditar)) return const SizedBox.shrink();

    return AccionTile(
      icono: Icons.edit_outlined,
      etiqueta: 'Editar producto',
      detalle: 'Descripción, precio, costo y stock mínimo',
      onTap: _editar,
    );
  }
}
