import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/auth/permisos.dart';
import '../../core/config/app_colors.dart';
import '../../core/network/api_exception.dart';
import '../../core/utils/decimal.dart';
import '../../core/utils/formato.dart';
import '../../models/inventario.dart';
import '../../providers/auth_provider.dart';
import '../../providers/inventario_cambios.dart';
import '../../services/inventario_service.dart';
import 'widgets/accion_baja_producto.dart';
import 'widgets/accion_editar_producto.dart';
import 'widgets/mensajes_error.dart';

/// Ficha de un producto: sus datos, sus existencias por almacen y las acciones
/// administrativas sobre el.
///
/// Devuelve true si algo cambio, para que el catalogo se recargue. El backend no
/// tiene un GET de un solo producto (las rutas de detalle solo aceptan PATCH y
/// DELETE): la ficha trabaja con el objeto que trajo el catalogo.
///
/// Este archivo es BASE: ninguna HU necesita editarlo. Las acciones viven en sus
/// propios archivos y esta ficha solo las coloca:
///   HU59 -> widgets/accion_editar_producto.dart
///   HU60 -> widgets/accion_baja_producto.dart
/// La abre `ProductosTab` (HU58) con [abrirDetalleProducto].
Future<bool> abrirDetalleProducto(
  BuildContext context,
  Producto producto,
) async {
  final cambio = await Navigator.of(context).push<bool>(
    MaterialPageRoute(builder: (_) => _DetalleProducto(producto: producto)),
  );
  final huboCambio = cambio ?? false;
  // Editar costos o precios, cambiar el minimo o dar de baja deja obsoletos el
  // catalogo, las alertas y la valuacion: se avisa a todos, no solo al catalogo.
  if (huboCambio) InventarioCambios.notificar();
  return huboCambio;
}

class _DetalleProducto extends StatefulWidget {
  const _DetalleProducto({required this.producto});

  final Producto producto;

  @override
  State<_DetalleProducto> createState() => _DetalleProductoState();
}

class _DetalleProductoState extends State<_DetalleProducto> {
  final _servicio = InventarioService();

  late bool _activo = widget.producto.activo;
  bool _huboCambios = false;

  // Existencias del producto en cada almacen. null = cargando.
  List<StockDisponible>? _existencias;
  String? _errorExistencias;

  @override
  void initState() {
    super.initState();
    // Puede llegar a esta ficha quien no tiene permiso de stock: no se pide.
    final auth = context.read<AuthProvider>();
    if (auth.puede(Permisos.stockLeer)) {
      _cargarExistencias();
    } else {
      _existencias = const [];
    }
  }

  Future<void> _cargarExistencias() async {
    setState(() {
      _existencias = null;
      _errorExistencias = null;
    });
    try {
      final filas = await _servicio.existencias(productoId: widget.producto.id);
      if (!mounted) return;
      setState(() => _existencias = filas);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _existencias = const [];
        // El mensaje fijo del criterio y la causa, sin la URL tecnica que trae
        // `e.mensaje` cuando no hay red.
        _errorExistencias = textoDeError(
          e,
          'No fue posible consultar el stock del producto.',
        );
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _existencias = const [];
        _errorExistencias = 'No se pudieron consultar las existencias.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final producto = widget.producto;
    final auth = context.watch<AuthProvider>();
    final puedeVerStock = auth.puede(Permisos.stockLeer);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (yaSalio, _) {
        if (!yaSalio) Navigator.of(context).pop(_huboCambios);
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.black,
          elevation: 0,
          iconTheme: const IconThemeData(color: Colors.white),
          title: const Text(
            'Ficha del producto',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
          ),
          leading: IconButton(
            tooltip: 'Volver',
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.of(context).pop(_huboCambios),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Center(
              child: Column(
                children: [
                  CircleAvatar(
                    radius: 38,
                    backgroundColor: AppColors.primary.withValues(alpha: 0.1),
                    child: const Icon(
                      Icons.inventory_2_outlined,
                      size: 32,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    producto.nombre,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: AppColors.black,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    producto.sku,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _Insignia(activo: _activo),
                ],
              ),
            ),
            const SizedBox(height: 28),

            _Seccion(
              titulo: 'Datos',
              hijos: [
                _Fila(
                  icono: Icons.notes_outlined,
                  titulo: 'Descripción',
                  valor: (producto.descripcion ?? '').trim().isEmpty
                      ? '—'
                      : producto.descripcion!,
                ),
                if (auth.veCostos)
                  _Fila(
                    icono: Icons.payments_outlined,
                    titulo: 'Costo de referencia',
                    valor: Formato.moneda(producto.costoReferencia),
                  ),
                _Fila(
                  icono: Icons.sell_outlined,
                  titulo: 'Precio de venta',
                  valor: Formato.moneda(producto.precioVenta),
                ),
                _Fila(
                  icono: Icons.low_priority,
                  titulo: 'Stock mínimo',
                  valor: Formato.cantidad(producto.stockMinimo),
                ),
              ],
            ),

            if (puedeVerStock) ...[
              const SizedBox(height: 20),
              _SeccionExistencias(
                producto: producto,
                existencias: _existencias,
                error: _errorExistencias,
                onReintentar: _cargarExistencias,
              ),
            ],

            // Sin permiso para editar ni para dar de baja las dos acciones
            // se ocultan solas: no se pinta un titulo sin filas debajo.
            if (auth.puede(Permisos.productosEditar) ||
                auth.puede(Permisos.productosEliminar)) ...[
              const SizedBox(height: 20),
              _Seccion(
                titulo: 'Acciones',
                hijos: [
                  AccionEditarProducto(
                    producto: producto,
                    // Los datos mostrados ya no son vigentes: se vuelve al
                    // catalogo, que se recarga.
                    onEditado: () => Navigator.of(context).pop(true),
                  ),
                  AccionBajaProducto(
                    producto: producto,
                    activo: _activo,
                    onBaja: () => setState(() {
                      _activo = false;
                      _huboCambios = true;
                    }),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------------------- existencias

class _SeccionExistencias extends StatelessWidget {
  const _SeccionExistencias({
    required this.producto,
    required this.existencias,
    required this.error,
    required this.onReintentar,
  });

  final Producto producto;
  final List<StockDisponible>? existencias;
  final String? error;
  final VoidCallback onReintentar;

  @override
  Widget build(BuildContext context) {
    final filas = existencias;

    Widget cuerpo;
    if (filas == null) {
      cuerpo = const Padding(
        padding: EdgeInsets.all(20),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: AppColors.primary,
            ),
          ),
        ),
      );
    } else if (error != null) {
      cuerpo = Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text(
              error!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
              ),
            ),
            TextButton(
              onPressed: onReintentar,
              child: const Text('Reintentar'),
            ),
          ],
        ),
      );
    } else if (filas.isEmpty) {
      cuerpo = const Padding(
        padding: EdgeInsets.all(16),
        child: Text(
          'Sin existencias registradas: este producto nunca ha tenido '
          'movimientos.',
          style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
      );
    } else {
      var fisico = Decimal.cero;
      var reservado = Decimal.cero;
      var disponible = Decimal.cero;
      for (final f in filas) {
        fisico += f.cantidadDec;
        reservado += f.reservadoDec;
        disponible += f.disponibleDec;
      }
      cuerpo = Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                _Total(
                  etiqueta: 'Físico',
                  valor: Formato.cantidad(fisico.toString()),
                ),
                _Total(
                  etiqueta: 'Reservado',
                  valor: Formato.cantidad(reservado.toString()),
                ),
                _Total(
                  etiqueta: 'Disponible',
                  valor: Formato.cantidad(disponible.toString()),
                  destacado: true,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          for (final f in filas) _FilaAlmacen(fila: f, minimo: producto),
        ],
      );
    }

    return _Seccion(titulo: 'Existencias', hijos: [cuerpo]);
  }
}

class _Total extends StatelessWidget {
  const _Total({
    required this.etiqueta,
    required this.valor,
    this.destacado = false,
  });

  final String etiqueta;
  final String valor;
  final bool destacado;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            valor,
            style: TextStyle(
              fontSize: destacado ? 20 : 17,
              fontWeight: FontWeight.bold,
              color: destacado ? AppColors.primary : AppColors.black,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            etiqueta,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _FilaAlmacen extends StatelessWidget {
  const _FilaAlmacen({required this.fila, required this.minimo});

  final StockDisponible fila;
  final Producto minimo;

  @override
  Widget build(BuildContext context) {
    // La misma regla del backend para generar la alerta: existencia fisica en
    // el almacen igual o menor al minimo del producto. Con la igualdad ya hay
    // alerta pero la existencia no esta "por debajo": el texto lo distingue,
    // igual que la pestana Alertas.
    final conMinimo = minimo.stockMinimoDec.esPositivo;
    final enElMinimo = conMinimo && fila.cantidadDec == minimo.stockMinimoDec;
    final bajoElMinimo = conMinimo && fila.cantidadDec < minimo.stockMinimoDec;

    return ListTile(
      dense: true,
      title: Text(fila.almacen),
      subtitle: enElMinimo || bajoElMinimo
          ? Text(
              bajoElMinimo ? 'Por debajo del mínimo' : 'En el mínimo',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.primary,
                fontWeight: FontWeight.w600,
              ),
            )
          : null,
      trailing: Text(
        '${Formato.cantidad(fila.disponible)} disp. de '
        '${Formato.cantidad(fila.cantidad)}',
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    );
  }
}

// --------------------------------------------------------------- piezas UI

class _Insignia extends StatelessWidget {
  const _Insignia({required this.activo});

  final bool activo;

  @override
  Widget build(BuildContext context) {
    final color = activo ? AppColors.success : AppColors.textSecondary;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        activo ? 'Activo' : 'Descontinuado',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: activo ? Colors.green.shade800 : color,
        ),
      ),
    );
  }
}

class _Seccion extends StatelessWidget {
  const _Seccion({required this.titulo, required this.hijos});

  final String titulo;
  final List<Widget> hijos;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          titulo,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: AppColors.black,
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 10),
        Material(
          color: AppColors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: AppColors.grey.withValues(alpha: 0.2)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(children: hijos),
        ),
      ],
    );
  }
}

class _Fila extends StatelessWidget {
  const _Fila({required this.icono, required this.titulo, required this.valor});

  final IconData icono;
  final String titulo;
  final String valor;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      leading: Icon(icono, size: 20, color: AppColors.textSecondary),
      title: Text(
        titulo,
        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
      ),
      subtitle: Text(
        valor,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: AppColors.black,
        ),
      ),
    );
  }
}
