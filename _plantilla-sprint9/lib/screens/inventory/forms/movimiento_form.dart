import 'package:flutter/material.dart';

import '../../../core/config/app_colors.dart';

/// HU62 - Registro de movimiento de inventario (entrada o salida manual). Devuelve true si se registro.
///
/// Guia: Tipo (entrada o salida), producto y almacen con los selectores de
/// screens/inventory/widgets/selectores.dart (`elegirProducto`,
/// `elegirAlmacen`, `CampoSeleccion`), cantidad > 0 (9 enteros, 3 decimales)
/// y costo unitario opcional (>= 0; es informativo, NO cambia el costo del
/// producto). Mostrar la existencia con `TarjetaExistencia` (guarda la fila
/// que devuelve `alCargar` para validar que una salida no la exceda) y el
/// saldo resultante en vivo. Guardar con
/// `InventarioService.registrarMovimiento`.
///
/// Criterios (issue #11): ninguna salida puede dejar el stock por debajo de
/// cero (el backend responde 422 con `stock_actual`; no existe "backorder");
/// el movimiento queda en el kardex con tipo, producto, almacen, cantidad,
/// costo, usuario y fecha; en un movimiento manual el documento de origen es
/// "Manual". Error general: "No fue posible registrar el movimiento de
/// inventario."
///
/// Piezas de la base: `PantallaFormulario` (armazon: barra, Form, error y
/// boton con spinner), `CampoFormulario` (core/widgets), `Validadores` y
/// `Decimal` (core/utils), `textoDeError` (mensaje del criterio + causa del
/// servidor, screens/inventory/widgets/mensajes_error.dart).
///
/// Contrato que usa InventarioScreen: la funcion `abrirMovimiento`. Conservar
/// el nombre y la firma.
Future<bool> abrirMovimiento(BuildContext context) async {
  final guardado = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const _FormularioMovimiento(),
    ),
  );
  return guardado ?? false;
}

class _FormularioMovimiento extends StatelessWidget {
  const _FormularioMovimiento();

  @override
  Widget build(BuildContext context) {
    // TODO(HU62): reemplazar este marcador por el formulario.
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.black,
        iconTheme: const IconThemeData(color: Colors.white),
        title: const Text(
          'Registrar movimiento',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
      ),
      body: const Center(
        child: Text(
          'HU62: formulario pendiente.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
      ),
    );
  }
}
