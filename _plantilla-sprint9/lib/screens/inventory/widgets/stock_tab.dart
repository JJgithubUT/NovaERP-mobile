import 'package:flutter/material.dart';

import '../../../core/config/app_colors.dart';

/// HU63 - Consulta de stock actual y disponible.
///
/// Guia: Filtros de producto y almacen (`ChipFiltro` + selectores, FUERA de
/// la lista) y dos vistas: por almacen (`ListaPaginada<StockDisponible>` con
/// `InventarioService.stockDisponible`: fisico, reservado y disponible) y
/// consolidado (suma por producto con `Decimal` sobre `existencias`, con el
/// desglose por almacen). Con un producto elegido, una tarjeta de total.
///
/// Criterios (issue #9): muestra stock fisico, reservado y disponible, por
/// almacen y consolidado (el backend no consolida: se suma en la app). El
/// stock se mantiene en una tabla cacheada por trigger; la pantalla solo debe
/// refrescarse tras operar. Error de consulta: "No fue posible consultar el
/// stock del producto."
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
/// Contrato que usa InventarioScreen: la clase `StockTab` (sin parametros)
/// con su estado publico `StockTabState` y el metodo [recargar] (la llama la
/// pantalla tras registrar un movimiento, un ajuste o una transferencia).
/// Conservar esos nombres.
class StockTab extends StatefulWidget {
  const StockTab({super.key});

  @override
  State<StockTab> createState() => StockTabState();
}

class StockTabState extends State<StockTab> {
  /// Vuelve a pedir la primera pagina con los filtros vigentes.
  void recargar() {
    // TODO(HU63): recargar la lista.
  }

  @override
  Widget build(BuildContext context) {
    // TODO(HU63): reemplazar este marcador por la pestana.
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Text(
          'HU63: consulta de stock pendiente.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textSecondary),
        ),
      ),
    );
  }
}
