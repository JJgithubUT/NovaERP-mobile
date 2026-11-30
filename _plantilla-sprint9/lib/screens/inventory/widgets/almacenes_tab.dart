import 'package:flutter/material.dart';

import '../../../core/config/app_colors.dart';

/// HU61 - Registro de almacen o bodega (lista y baja protegida).
///
/// Guia: `ListaPaginada<Almacen>` con `InventarioService.almacenes`; buscador
/// por nombre y estado (Activos / Inactivos / Todos). Con
/// `Permisos.almacenesEliminar`, cada almacen activo ofrece "Dar de baja",
/// PROTEGIDA: antes de llamar a `InventarioService.darDeBajaAlmacen`
/// consultar `existencias(almacenId:)` y, si hay stock, mostrar el mensaje
/// del criterio sin hacer la baja (el backend NO valida existencias).
///
/// Criterios (issue #14): "No puede eliminarse un almacén con stock
/// existente; primero debe vaciarse mediante transferencia o ajuste." Estados
/// Activo/Inactivo visibles con texto. La lista usa el texto propio "No fue
/// posible consultar los almacenes." (el issue no fija uno para la consulta).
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
/// Contrato que usa InventarioScreen: la clase `AlmacenesTab` (sin
/// parametros) con su estado publico `AlmacenesTabState` y el metodo
/// [recargar]. Conservar esos nombres.
class AlmacenesTab extends StatefulWidget {
  const AlmacenesTab({super.key});

  @override
  State<AlmacenesTab> createState() => AlmacenesTabState();
}

class AlmacenesTabState extends State<AlmacenesTab> {
  /// Vuelve a pedir la primera pagina con los filtros vigentes.
  void recargar() {
    // TODO(HU61): recargar la lista.
  }

  @override
  Widget build(BuildContext context) {
    // TODO(HU61): reemplazar este marcador por la pestana.
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Text(
          'HU61: lista de almacenes pendiente.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textSecondary),
        ),
      ),
    );
  }
}
