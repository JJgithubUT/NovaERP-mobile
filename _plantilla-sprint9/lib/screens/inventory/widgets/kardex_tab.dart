import 'package:flutter/material.dart';

import '../../../core/config/app_colors.dart';

/// HU66 - Consulta de kardex de un producto.
///
/// Guia: `ListaPaginada<MovimientoKardex>` con `InventarioService.kardex`
/// (solo lectura, sin acciones de edicion ni baja). Filtros FUERA de la
/// lista: producto, almacen, tipo de movimiento y fechas (`FiltroFechas` de
/// screens/reports; el servicio ya manda AAAA-MM-DD y suma un dia a `hasta`).
/// Cada fila indica el SALDO RESULTANTE (el backend no lo trae: calcularlo
/// con `Decimal` sobre el historial completo del par producto-almacen, en un
/// archivo de logica pura con pruebas) y el documento de origen. Exportar a
/// CSV con `InventarioService.kardexCompleto` y `guardarArchivo`
/// (core/utils/descarga.dart).
///
/// Criterios (issue #6): filtros por producto, almacen, tipo de movimiento y
/// fechas; exportable a CSV (el backend no exporta el kardex: se arma en la
/// app); solo consulta; cada fila indica el saldo resultante. Error de
/// consulta: "No fue posible consultar el kardex del producto."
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
/// Contrato que usa InventarioScreen: la clase `KardexTab` (sin parametros)
/// con su estado publico `KardexTabState` y el metodo [recargar] (la llama la
/// pantalla tras registrar un movimiento, un ajuste o una transferencia).
/// Conservar esos nombres.
class KardexTab extends StatefulWidget {
  const KardexTab({super.key});

  @override
  State<KardexTab> createState() => KardexTabState();
}

class KardexTabState extends State<KardexTab> {
  /// Vuelve a pedir la primera pagina con los filtros vigentes.
  void recargar() {
    // TODO(HU66): recargar la lista.
  }

  @override
  Widget build(BuildContext context) {
    // TODO(HU66): reemplazar este marcador por la pestana.
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Text(
          'HU66: consulta de kardex pendiente.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textSecondary),
        ),
      ),
    );
  }
}
