import 'package:flutter/material.dart';

import '../../../core/config/app_colors.dart';

/// HU58 - Consulta del catalogo de productos.
///
/// Guia: `ListaPaginada<Producto>` con `InventarioService.productos`.
/// Buscador por SKU o nombre (pausa de 350 ms) y filtros FUERA de la lista:
/// estado (Activos / Descontinuados / Todos) y existencias (Todas / Con / Sin
/// / Bajo el minimo; es un filtro del cliente: carga todo y pagina en local,
/// usando `InventarioService.existencias`). Tocar un producto abre su ficha
/// con `abrirDetalleProducto` (screens/inventory/detalle_producto.dart); si
/// devuelve true, llamar [recargar]. Marcar los descontinuados con una
/// insignia de TEXTO. El precio se ve siempre; el costo solo con
/// `AuthProvider.veCostos`.
///
/// Criterios (issue #18): paginacion y aislamiento por tenant (lo aplica el
/// backend). El filtro por categoria no existe (el producto no tiene
/// categoria) y no hay un permiso aparte de precio/costo ni "configuracion"
/// por area: no inventarlos. Error de consulta: "No fue posible recuperar el
/// catálogo de productos."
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
/// Contrato que usa InventarioScreen: la clase `ProductosTab` (sin
/// parametros) con su estado publico `ProductosTabState` y el metodo
/// [recargar]. Conservar esos nombres.
class ProductosTab extends StatefulWidget {
  const ProductosTab({super.key});

  @override
  State<ProductosTab> createState() => ProductosTabState();
}

class ProductosTabState extends State<ProductosTab> {
  /// Vuelve a pedir la primera pagina con los filtros vigentes.
  void recargar() {
    // TODO(HU58): recargar la lista.
  }

  @override
  Widget build(BuildContext context) {
    // TODO(HU58): reemplazar este marcador por la pestana.
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Text(
          'HU58: catálogo de productos pendiente.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textSecondary),
        ),
      ),
    );
  }
}
