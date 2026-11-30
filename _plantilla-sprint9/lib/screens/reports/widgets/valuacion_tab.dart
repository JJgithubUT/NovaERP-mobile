import 'package:flutter/material.dart';

import '../../../core/config/app_colors.dart';

/// HU68 - Consulta de valuacion monetaria del inventario.
///
/// Guia: Carga todas las filas con `InventarioService.valuacionCompleta` y
/// las muestra con producto, almacen, cantidad, costo de referencia y valor
/// total. Filtros por producto y almacen (`ChipFiltro` + selectores, FUERA de
/// la lista). Tarjeta de resumen con el VALOR TOTAL sumado con `Decimal` (el
/// backend no da total y el cero llega como "0E-7"), subtotales por almacen e
/// indicacion del metodo vigente. Formatear con `Formato.cantidad` y
/// `Formato.moneda`.
///
/// Criterios (issue #4): consulta por almacen y/o producto con cantidad,
/// costo de referencia y valor total; indicar el metodo de valuacion vigente:
/// el backend solo calcula cantidad x costo de referencia (no hay PEPS ni
/// costo promedio ponderado por tenant: no mostrarlos como opciones). Error
/// de consulta: "No fue posible calcular la valuación monetaria del
/// inventario."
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
/// Contrato que usa ReportesScreen: la clase `ValuacionTab` (sin parametros)
/// con su estado publico `ValuacionTabState` y el metodo [recargar].
/// Conservar esos nombres.
class ValuacionTab extends StatefulWidget {
  const ValuacionTab({super.key});

  @override
  State<ValuacionTab> createState() => ValuacionTabState();
}

class ValuacionTabState extends State<ValuacionTab> {
  /// Vuelve a pedir la primera pagina con los filtros vigentes.
  void recargar() {
    // TODO(HU68): recargar la lista.
  }

  @override
  Widget build(BuildContext context) {
    // TODO(HU68): reemplazar este marcador por la pestana.
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Text(
          'HU68: valuación del inventario pendiente.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textSecondary),
        ),
      ),
    );
  }
}
