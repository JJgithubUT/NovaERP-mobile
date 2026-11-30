import 'package:flutter/material.dart';

import '../../../core/config/app_colors.dart';

/// HU67 - Alerta de stock minimo.
///
/// Guia: Carga `InventarioService.alertasCompletas` y los catalogos de
/// nombres (`catalogoProductosPorId`, `catalogoAlmacenesPorId`), mas la
/// existencia actual (`existencias`). El backend crea una alerta por CADA
/// movimiento que deja el stock en o bajo el minimo, asi que hay duplicados:
/// agruparlas por (producto, almacen), mostrar la existencia y el minimo, y
/// una sugerencia de reorden (funcion pura con pruebas). "Marcar como
/// notificada" (solo con `Permisos.alertasNotificar`, con confirmacion) usa
/// `InventarioService.marcarAlertaNotificada`: solo cambia la bandera, no
/// envia nada y no se deshace; la alerta se conserva.
///
/// Criterios (issue #5): alerta con sugerencia de reorden; no se repite mas
/// de una vez por combinacion producto-almacen (lo resuelve la app agrupando;
/// el umbral por almacen y la ventana de 24 h no existen en el backend);
/// marcar como notificada conserva su historial. Error de alerta: "No fue
/// posible procesar las alertas de stock."
///
/// Piezas de la base: `ListaPaginada` (core/widgets), `ChipFiltro` y los
/// selectores `elegirProducto` / `elegirAlmacen` (screens/inventory/widgets),
/// `Decimal` y `Formato` (core/utils).
///
/// Avisos de la app terminada (mobile-2), que NO deben repetirse: la
/// `ListaPaginada` lleva la `GlobalKey<ListaPaginadaState<T>>` como `key` (con
/// una `ValueKey`, [recargar] no hace nada y la pantalla no se refresca tras
/// registrar algo); el buscador y los filtros van FUERA de la lista (en
/// `cabecera` desaparecen mientras carga o falla); la pestana conserva su
/// estado con `AutomaticKeepAliveClientMixin` (ver `ActividadTab`); y la lista
/// deja 88 px de margen inferior porque el boton flotante tapa la ultima fila.
///
/// Contrato que usa InventarioScreen: la clase `AlertasStockTab` (sin
/// parametros) con su estado publico `AlertasStockTabState` y el metodo
/// [recargar] (la llama la pantalla tras registrar un movimiento, un ajuste o
/// una transferencia). Conservar esos nombres.
class AlertasStockTab extends StatefulWidget {
  const AlertasStockTab({super.key});

  @override
  State<AlertasStockTab> createState() => AlertasStockTabState();
}

class AlertasStockTabState extends State<AlertasStockTab> {
  /// Vuelve a pedir la primera pagina con los filtros vigentes.
  void recargar() {
    // TODO(HU67): recargar la lista.
  }

  @override
  Widget build(BuildContext context) {
    // TODO(HU67): reemplazar este marcador por la pestana.
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Text(
          'HU67: alertas de stock mínimo pendiente.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textSecondary),
        ),
      ),
    );
  }
}
