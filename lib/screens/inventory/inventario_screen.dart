import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
        // `Material` y no un `Container` con color: las filas pintan su efecto
        // al pulsar sobre el Material mas cercano.
        color: AppColors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.grey.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'INVENTARIO',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.6,
                    color: AppColors.grey,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Registrar',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    color: AppColors.black,
                  ),
                ),
                const SizedBox(height: 16),
                Divider(
                  height: 1,
                  color: AppColors.grey.withValues(alpha: 0.15),
                ),
                const SizedBox(height: 14),
                for (final accion in acciones)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _OpcionAccion(
                      accion: accion,
                      onTap: () {
                        Navigator.of(contexto).pop();
                        accion.alPulsar();
                      },
                    ),
                  ),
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
        _Pestana('Stock', StockTab(key: _stockKey)),
      if (auth.puede(Permisos.productosLeer))
        _Pestana('Productos', ProductosTab(key: _productosKey)),
      if (auth.puede(Permisos.almacenesLeer))
        _Pestana('Almacenes', AlmacenesTab(key: _almacenesKey)),
      if (auth.puede(Permisos.kardexLeer))
        _Pestana('Kardex', KardexTab(key: _kardexKey)),
      if (auth.puede(Permisos.alertasLeer))
        _Pestana('Alertas', AlertasStockTab(key: _alertasKey)),
    ];

    final acciones = _acciones(auth);

    // La puerta del modulo se puede abrir por un permiso sin pestana propia
    // (por ejemplo solo movimientos:leer).
    if (pestanas.isEmpty) {
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: AppColors.background,
          body: Column(
            children: [
              const _Cabecera(pestanas: null),
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 420),
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: AppColors.white,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.black.withValues(alpha: 0.06),
                            blurRadius: 24,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: const Text(
                        'Su rol no tiene permisos de consulta de inventario.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.4,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return DefaultTabController(
      length: pestanas.length,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: AppColors.background,
          body: Column(
            children: [
              _Cabecera(pestanas: pestanas),
              Expanded(
                child: TabBarView(
                  children: [for (final p in pestanas) p.contenido],
                ),
              ),
            ],
          ),
          floatingActionButton: acciones.isEmpty
              ? null
              : FloatingActionButton.extended(
                  // Etiqueta propia: Home guarda todas sus secciones en un
                  // IndexedStack y dos botones flotantes con la etiqueta por
                  // omision repiten el Hero ("multiple heroes share the same
                  // tag") cada vez que se abre una pantalla.
                  heroTag: 'inventario-registrar',
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  elevation: 3,
                  highlightElevation: 5,
                  extendedPadding: const EdgeInsets.symmetric(horizontal: 22),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  tooltip: 'Registrar',
                  onPressed: () => _menuAcciones(acciones),
                  label: const Text(
                    'Registrar',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                ),
        ),
      ),
    );
  }
}

/// Franja primaria con titulo del modulo y, si hay dos o mas pestanas, las
/// pestanas como pastillas desplazables.
class _Cabecera extends StatelessWidget {
  const _Cabecera({required this.pestanas});

  final List<_Pestana>? pestanas;

  @override
  Widget build(BuildContext context) {
    final arriba = MediaQuery.paddingOf(context).top;
    final conPestanas = pestanas != null && pestanas!.length >= 2;

    return Container(
      width: double.infinity,
      color: AppColors.primary,
      child: Stack(
        children: [
          const Positioned(top: -70, right: -70, child: _Anillo(size: 240)),
          const Positioned(top: -20, right: -20, child: _Anillo(size: 140)),
          Padding(
            padding: EdgeInsets.fromLTRB(0, arriba + 20, 0, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'PRODUCTOS Y ALMACENES',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 2.0,
                          color: AppColors.white.withValues(alpha: 0.7),
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Inventario',
                        style: TextStyle(
                          fontSize: 28,
                          height: 1.15,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.6,
                          color: AppColors.white,
                        ),
                      ),
                    ],
                  ),
                ),
                if (conPestanas) ...[
                  const SizedBox(height: 18),
                  _PestanasPastilla(pestanas: pestanas!),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Pestanas como pastillas: la activa blanca con texto guinda, las demas con
/// borde blanco translucido. Se desplazan si no caben (hasta cinco).
class _PestanasPastilla extends StatelessWidget {
  const _PestanasPastilla({required this.pestanas});

  final List<_Pestana> pestanas;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 36,
      child: TabBar(
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        labelPadding: const EdgeInsets.symmetric(horizontal: 4),
        dividerColor: Colors.transparent,
        indicatorSize: TabBarIndicatorSize.tab,
        indicator: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(10),
        ),
        labelColor: AppColors.primary,
        unselectedLabelColor: AppColors.white.withValues(alpha: 0.9),
        labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        unselectedLabelStyle: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        splashBorderRadius: BorderRadius.circular(10),
        tabs: [
          for (final p in pestanas)
            Tab(
              height: 36,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppColors.white.withValues(alpha: 0.30),
                  ),
                ),
                child: Text(p.etiqueta),
              ),
            ),
        ],
      ),
    );
  }
}

/// Opcion del menu "Registrar": recuadro con borde fino, titulo, detalle y
/// flecha.
class _OpcionAccion extends StatelessWidget {
  const _OpcionAccion({required this.accion, required this.onTap});

  final _Accion accion;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radio = BorderRadius.circular(12);

    return Material(
      color: AppColors.white,
      borderRadius: radio,
      child: InkWell(
        onTap: onTap,
        borderRadius: radio,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 13, 10, 13),
          decoration: BoxDecoration(
            borderRadius: radio,
            border: Border.all(color: AppColors.grey.withValues(alpha: 0.25)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      accion.titulo,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.black,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      accion.detalle,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 22,
                color: AppColors.grey,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Anillo blanco muy tenue para la cabecera (mismo detalle que el login).
class _Anillo extends StatelessWidget {
  const _Anillo({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: AppColors.white.withValues(alpha: 0.10),
            width: 1.5,
          ),
        ),
      ),
    );
  }
}

class _Pestana {
  const _Pestana(this.etiqueta, this.contenido);

  final String etiqueta;
  final Widget contenido;
}

class _Accion {
  const _Accion({
    required this.titulo,
    required this.detalle,
    required this.alPulsar,
  });

  final String titulo;
  final String detalle;
  final Future<void> Function() alPulsar;
}
