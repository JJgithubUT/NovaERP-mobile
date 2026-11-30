import 'package:flutter/material.dart';

import '../../../core/config/app_colors.dart';

/// HU61 - Registro de almacen o bodega. Devuelve true si se registro.
///
/// Guia: Campos: nombre (obligatorio, max. 200) y direccion o ubicacion
/// (opcional, max. 200); el estado es informativo: un almacen nuevo nace
/// Activo. Guardar con `InventarioService.crearAlmacen` y cerrar con
/// `Navigator.pop(true)`. La lista de almacenes y la baja protegida viven en
/// `widgets/almacenes_tab.dart` (tambien HU61).
///
/// Criterios (issue #14): campos minimos: nombre, direccion/ubicacion y
/// estado (Activo/Inactivo); el nombre es unico por tenant (422, campo
/// 'nombre'). Error general: "No fue posible registrar el almacén."
///
/// Piezas de la base: `PantallaFormulario` (armazon: barra, Form, error y
/// boton con spinner), `CampoFormulario` (core/widgets), `Validadores` y
/// `Decimal` (core/utils), `textoDeError` (mensaje del criterio + causa del
/// servidor, screens/inventory/widgets/mensajes_error.dart).
///
/// Contrato que usa InventarioScreen: la funcion `abrirAltaAlmacen`.
/// Conservar el nombre y la firma.
Future<bool> abrirAltaAlmacen(BuildContext context) async {
  final guardado = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const _FormularioAlmacen(),
    ),
  );
  return guardado ?? false;
}

class _FormularioAlmacen extends StatelessWidget {
  const _FormularioAlmacen();

  @override
  Widget build(BuildContext context) {
    // TODO(HU61): reemplazar este marcador por el formulario.
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.black,
        iconTheme: const IconThemeData(color: Colors.white),
        title: const Text(
          'Nuevo almacén',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
      ),
      body: const Center(
        child: Text(
          'HU61: formulario pendiente.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
      ),
    );
  }
}
