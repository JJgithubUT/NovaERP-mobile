import 'package:flutter/material.dart';

import '../../../core/config/app_colors.dart';

/// HU64 - Registro de ajuste de inventario. Devuelve true si se registro.
///
/// Guia: Motivo (obligatorio), producto, almacen, direccion (sumar o restar)
/// y cantidad > 0; se envia con signo. El catalogo del issue tiene 5 motivos
/// (Merma, Conteo fisico, Dano, Robo, Correccion de captura) y el backend
/// solo admite 3 (`merma`, `conteo_fisico`, `otro`): mantener el mapeo en UNA
/// constante documentada. Para "Conteo fisico" ofrecer capturar la existencia
/// contada y calcular la diferencia con `Decimal`. `TarjetaExistencia`
/// muestra existencia y saldo resultante. Guardar con
/// `InventarioService.registrarAjuste`.
///
/// Criterios (issue #8): requiere motivo del catalogo; no puede dejar el
/// stock por debajo de cero (422). El flujo de aprobacion por umbral
/// ("Pendiente de aprobacion", BPM) NO existe en el backend: el ajuste se
/// aplica de inmediato; no simularlo. Error general: "No fue posible
/// registrar el ajuste de inventario."
///
/// Piezas de la base: `PantallaFormulario` (armazon: barra, Form, error y
/// boton con spinner), `CampoFormulario` (core/widgets), `Validadores` y
/// `Decimal` (core/utils), `textoDeError` (mensaje del criterio + causa del
/// servidor, screens/inventory/widgets/mensajes_error.dart).
///
/// Contrato que usa InventarioScreen: la funcion `abrirAjuste`. Conservar el
/// nombre y la firma.
Future<bool> abrirAjuste(BuildContext context) async {
  final guardado = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const _FormularioAjuste(),
    ),
  );
  return guardado ?? false;
}

class _FormularioAjuste extends StatelessWidget {
  const _FormularioAjuste();

  @override
  Widget build(BuildContext context) {
    // TODO(HU64): reemplazar este marcador por el formulario.
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.black,
        iconTheme: const IconThemeData(color: Colors.white),
        title: const Text(
          'Registrar ajuste',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
      ),
      body: const Center(
        child: Text(
          'HU64: formulario pendiente.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
      ),
    );
  }
}
