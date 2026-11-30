import 'package:flutter/material.dart';

import '../../../core/config/app_colors.dart';

/// HU65 - Transferencia de mercancia entre almacenes. Devuelve true si se registro.
///
/// Guia: Producto, almacen de origen, almacen de destino (el selector excluye
/// el origen) y cantidad > 0. `TarjetaExistencia` para origen y destino.
/// Validar en el formulario que la cantidad no exceda lo DISPONIBLE en el
/// origen y que origen y destino sean distintos. Guardar con
/// `InventarioService.registrarTransferencia`.
///
/// Criterios (issue #7): genera dos movimientos ligados de forma atomica (lo
/// hace el backend); bloqueo si excede la cantidad disponible en el origen;
/// origen y destino distintos (422). Error general: "No fue posible realizar
/// la transferencia entre almacenes."
///
/// Piezas de la base: `PantallaFormulario` (armazon: barra, Form, error y
/// boton con spinner), `CampoFormulario` (core/widgets), `Validadores` y
/// `Decimal` (core/utils), `textoDeError` (mensaje del criterio + causa del
/// servidor, screens/inventory/widgets/mensajes_error.dart).
///
/// Contrato que usa InventarioScreen: la funcion `abrirTransferencia`.
/// Conservar el nombre y la firma.
Future<bool> abrirTransferencia(BuildContext context) async {
  final guardado = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const _FormularioTransferencia(),
    ),
  );
  return guardado ?? false;
}

class _FormularioTransferencia extends StatelessWidget {
  const _FormularioTransferencia();

  @override
  Widget build(BuildContext context) {
    // TODO(HU65): reemplazar este marcador por el formulario.
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.black,
        iconTheme: const IconThemeData(color: Colors.white),
        title: const Text(
          'Transferir mercancía',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
      ),
      body: const Center(
        child: Text(
          'HU65: formulario pendiente.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
      ),
    );
  }
}
