import 'package:flutter/material.dart';

import '../../../core/config/app_colors.dart';

/// HU57 - Registro de nuevo producto en el catalogo. Devuelve true si se registro.
///
/// Guia: Campos: SKU (obligatorio, max. 64), nombre (obligatorio, max. 200),
/// descripcion (opcional), costo de referencia y precio de venta (>= 0, 10
/// enteros y 4 decimales) y stock minimo (opcional, >= 0, 9.3). Guardar con
/// `InventarioService.crearProducto` (la descripcion vacia no se envia) y
/// cerrar con `Navigator.pop(true)`: la pantalla base recarga el catalogo y
/// avisa.
///
/// Criterios (issue #16): el SKU es unico dentro del tenant y se rechaza el
/// duplicado (422, campo 'sku', "SKU ya existe en este tenant."); precio de
/// venta y costo deben ser >= 0 (campos 'costo_referencia' y 'precio_venta').
/// Resaltar el campo con `ApiException.campo`. No hay "maneja lotes", lote ni
/// caducidad: el producto del backend no los guarda. Error general: "No fue
/// posible registrar el producto."
///
/// Piezas de la base: `PantallaFormulario` (armazon: barra, Form, error y
/// boton con spinner), `CampoFormulario` (core/widgets), `Validadores` y
/// `Decimal` (core/utils), `textoDeError` (mensaje del criterio + causa del
/// servidor, screens/inventory/widgets/mensajes_error.dart).
///
/// Contrato que usa InventarioScreen: la funcion `abrirAltaProducto`.
/// Conservar el nombre y la firma.
Future<bool> abrirAltaProducto(BuildContext context) async {
  final guardado = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const _FormularioProducto(),
    ),
  );
  return guardado ?? false;
}

class _FormularioProducto extends StatelessWidget {
  const _FormularioProducto();

  @override
  Widget build(BuildContext context) {
    // TODO(HU57): reemplazar este marcador por el formulario.
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.black,
        iconTheme: const IconThemeData(color: Colors.white),
        title: const Text(
          'Nuevo producto',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
      ),
      body: const Center(
        child: Text(
          'HU57: formulario pendiente.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
      ),
    );
  }
}
