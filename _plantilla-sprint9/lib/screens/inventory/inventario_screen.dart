import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/auth/permisos.dart';
import '../../core/config/app_colors.dart';
import '../../providers/auth_provider.dart';
import '../../providers/inventario_cambios.dart';
import 'forms/ajuste_form.dart';
import 'forms/almacen_form.dart';
import 'forms/movimiento_form.dart';
import 'forms/producto_form.dart';
import 'forms/transferencia_form.dart';
import 'widgets/alertas_stock_tab.dart';
import 'widgets/almacenes_tab.dart';
import 'widgets/kardex_tab.dart';
import 'widgets/productos_tab.dart';
import 'widgets/stock_tab.dart';

/// Modulo de inventario (EP06): existencias, catalogo de productos, almacenes,
/// kardex y alertas de stock minimo, mas el boton de registro (producto,
/// almacen, movimiento, ajuste y transferencia).
///
/// Las pestanas y las acciones del boton salen de los permisos efectivos, no del
/// nombre del rol:
///   Stock     -> `inventario:stock:leer`
///   Productos -> `inventario:productos:leer`
///   Almacenes -> `inventario:almacenes:leer`
///   Kardex    -> `inventario:kardex:leer`
///   Alertas   -> `inventario:alertas:leer`
/// La valuacion (HU68) vive en Reportes porque `Permisos.puertaReportes` incluye
/// `valuacionLeer`.
///
/// Este archivo es BASE: ninguna HU de EP06 necesita editarlo. Cada una vive en
/// su archivo:
///   HU57 -> forms/producto_form.dart
///   HU58 -> widgets/productos_tab.dart (y la ficha, detalle_producto.dart)
///   HU59 -> widgets/accion_editar_producto.dart
///   HU60 -> widgets/accion_baja_producto.dart
///   HU61 -> forms/almacen_form.dart y widgets/almacenes_tab.dart
///   HU62 -> forms/movimiento_form.dart
///   HU63 -> widgets/stock_tab.dart
///   HU64 -> forms/ajuste_form.dart
///   HU65 -> forms/transferencia_form.dart
///   HU66 -> widgets/kardex_tab.dart
///   HU67 -> widgets/alertas_stock_tab.dart
///   HU68 -> screens/reports/widgets/valuacion_tab.dart
class InventarioScreen extends StatefulWidget {
  const InventarioScreen({super.key});

  @override
  State<InventarioScreen> createState() => _InventarioScreenState();
}

class _InventarioScreenState extends State<InventarioScreen> {
  // Claves para refrescar cada pestana tras registrar algo: un movimiento
  // cambia el stock, el kardex y las alertas a la vez.
  final _stockKey = GlobalKey<StockTabState>();
  final _productosKey = GlobalKey<ProductosTabState>();
  final _almacenesKey = GlobalKey<AlmacenesTabState>();
  final _kardexKey = GlobalKey<KardexTabState>();
  final _alertasKey = GlobalKey<AlertasStockTabState>();

  @override
  void initState() {
    super.initState();
    InventarioCambios.version.addListener(_alCambiarInventario);
  }

  @override
  void dispose() {
    InventarioCambios.version.removeListener(_alCambiarInventario);
    super.dispose();
  }

  /// Una operacion de stock (o la edicion/baja de un producto) deja obsoleto lo
  /// que muestran las pestanas ya abiertas: las existencias, el catalogo con sus
  /// filtros de existencia, el kardex y las alertas. Las pestanas que aun no se
  /// han abierto no tienen estado y se cargaran frescas al abrirse.
  void _alCambiarInventario() {
    _stockKey.currentState?.recargar();
    _productosKey.currentState?.recargar();
    _kardexKey.currentState?.recargar();
    _alertasKey.currentState?.recargar();
  }

  /// Avisa a todo el que muestre inventario (estas pestanas y la valuacion de
  /// Reportes) que los datos cambiaron.
  void _refrescarTrasOperacion() => InventarioCambios.notificar();

  void _avisar(String mensaje) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        // Verde oscuro: el blanco sobre el verde de la paleta (4CAF50) da 2.8:1.
        backgroundColor: Colors.green.shade800,
        content: Text(mensaje, style: const TextStyle(color: Colors.white)),
      ),
    );
  }

  /// Una operacion de stock necesita ademas leer productos y almacenes: los
  /// selectores del formulario los consultan y, sin ese permiso, responderian
  /// 403 apenas se abriera la hoja.
  bool _puedeOperar(AuthProvider auth, String permisoDeAlta) =>
      auth.puede(permisoDeAlta) &&
      auth.puede(Permisos.productosLeer) &&
      auth.puede(Permisos.almacenesLeer);

  /// Acciones de registro disponibles. El alta de un catalogo exige tambien
  /// poder leerlo: crear algo y no poder verlo despues seria desconcertante.
  List<_Accion> _acciones(AuthProvider auth) {
    return [
      if (_puedeOperar(auth, Permisos.movimientosCrear))
        _Accion(
          icono: Icons.swap_vert,
          titulo: 'Entrada o salida',
          detalle: 'Registrar un movimiento manual',
          alPulsar: () async {
            if (await abrirMovimiento(context)) {
              _refrescarTrasOperacion();
              _avisar('Movimiento registrado.');
            }
          },
        ),
      if (_puedeOperar(auth, Permisos.ajustesCrear))
        _Accion(
          icono: Icons.tune,
          titulo: 'Ajuste',
          detalle: 'Conteo físico o merma',
          alPulsar: () async {
            if (await abrirAjuste(context)) {
              _refrescarTrasOperacion();
              _avisar('Ajuste registrado.');
            }
          },
        ),
      if (_puedeOperar(auth, Permisos.transferenciasCrear))
        _Accion(
          icono: Icons.compare_arrows,
          titulo: 'Transferencia',
          detalle: 'Traslado entre almacenes',
          alPulsar: () async {
            if (await abrirTransferencia(context)) {
              _refrescarTrasOperacion();
              _avisar('Transferencia registrada.');
            }
          },
        ),
      if (auth.puede(Permisos.productosCrear) &&
          auth.puede(Permisos.productosLeer))
        _Accion(
          icono: Icons.add_box_outlined,
          titulo: 'Nuevo producto',
          detalle: 'Alta en el catálogo',
          alPulsar: () async {
            if (await abrirAltaProducto(context)) {
              _productosKey.currentState?.recargar();
              _avisar('Producto registrado.');
            }
          },
        ),
      if (auth.puede(Permisos.almacenesCrear) &&
          auth.puede(Permisos.almacenesLeer))
        _Accion(
          icono: Icons.warehouse_outlined,
          titulo: 'Nuevo almacén',
          detalle: 'Alta de una ubicación de stock',
          alPulsar: () async {
            if (await abrirAltaAlmacen(context)) {
              _almacenesKey.currentState?.recargar();
              _avisar('Almacén registrado.');
            }
          },
        ),
    ];
  }

  Future<void> _menuAcciones(List<_Accion> acciones) async {
    // Con una sola accion disponible, el menu intermedio sobra.
    if (acciones.length == 1) {
      await acciones.first.alPulsar();
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      // Sin esto la hoja se limita a 9/16 de la pantalla y en un telefono de
      // 640 dp de alto las cinco acciones no caben (la ultima quedaba cortada).
      // Con el desplazamiento de abajo, si aun asi no caben (letra grande), se
      // pueden recorrer.
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (contexto) => Material(
        // `Material` y no un `Container` con color: los ListTile pintan su
        // fondo y el efecto al pulsar sobre el Material mas cercano.
        color: AppColors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    color: AppColors.grey.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                for (final accion in acciones)
                  ListTile(
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        accion.icono,
                        color: AppColors.primary,
                        size: 22,
                      ),
                    ),
                    title: Text(
                      accion.titulo,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      accion.detalle,
                      style: const TextStyle(fontSize: 12.5),
                    ),
                    onTap: () {
                      Navigator.of(contexto).pop();
                      accion.alPulsar();
                    },
                  ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();

    final pestanas = <_Pestana>[
      if (auth.puede(Permisos.stockLeer))
        _Pestana('Stock', Icons.inventory_outlined, StockTab(key: _stockKey)),
      if (auth.puede(Permisos.productosLeer))
        _Pestana(
          'Productos',
          Icons.qr_code_2_outlined,
          ProductosTab(key: _productosKey),
        ),
      if (auth.puede(Permisos.almacenesLeer))
        _Pestana(
          'Almacenes',
          Icons.warehouse_outlined,
          AlmacenesTab(key: _almacenesKey),
        ),
      if (auth.puede(Permisos.kardexLeer))
        _Pestana(
          'Kardex',
          Icons.receipt_long_outlined,
          KardexTab(key: _kardexKey),
        ),
      if (auth.puede(Permisos.alertasLeer))
        _Pestana(
          'Alertas',
          Icons.notifications_none,
          AlertasStockTab(key: _alertasKey),
        ),
    ];

    final acciones = _acciones(auth);

    // La puerta del modulo se puede abrir por un permiso sin pestana propia
    // (por ejemplo solo movimientos:leer).
    if (pestanas.isEmpty) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: _barra(null),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: Text(
              'Su rol no tiene permisos de consulta de inventario.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary),
            ),
          ),
        ),
      );
    }

    return DefaultTabController(
      length: pestanas.length,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: _barra(pestanas),
        body: TabBarView(children: [for (final p in pestanas) p.contenido]),
        floatingActionButton: acciones.isEmpty
            ? null
            : FloatingActionButton(
                // Etiqueta propia: Home guarda todas sus secciones en un
                // IndexedStack y dos botones flotantes con la etiqueta por
                // omision repiten el Hero ("multiple heroes share the same
                // tag") cada vez que se abre una pantalla.
                heroTag: 'inventario-registrar',
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                tooltip: 'Registrar',
                onPressed: () => _menuAcciones(acciones),
                child: const Icon(Icons.add),
              ),
      ),
    );
  }

  PreferredSizeWidget _barra(List<_Pestana>? pestanas) {
    return AppBar(
      elevation: 0,
      backgroundColor: AppColors.black,
      title: const Text(
        'Inventario',
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.5,
        ),
      ),
      bottom: pestanas == null || pestanas.length < 2
          ? null
          : TabBar(
              isScrollable: pestanas.length > 3,
              tabAlignment: pestanas.length > 3
                  ? TabAlignment.start
                  : TabAlignment.fill,
              indicatorColor: AppColors.primaryLight,
              indicatorWeight: 3,
              labelColor: Colors.white,
              unselectedLabelColor: AppColors.grey,
              labelStyle: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
              tabs: [
                for (final p in pestanas)
                  Tab(icon: Icon(p.icono, size: 20), text: p.etiqueta),
              ],
            ),
    );
  }
}

class _Pestana {
  const _Pestana(this.etiqueta, this.icono, this.contenido);

  final String etiqueta;
  final IconData icono;
  final Widget contenido;
}

class _Accion {
  const _Accion({
    required this.icono,
    required this.titulo,
    required this.detalle,
    required this.alPulsar,
  });

  final IconData icono;
  final String titulo;
  final String detalle;
  final Future<void> Function() alPulsar;
}
