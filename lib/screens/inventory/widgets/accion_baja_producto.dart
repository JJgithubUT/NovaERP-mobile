import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/auth/permisos.dart';
import '../../../core/config/app_colors.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/decimal.dart';
import '../../../core/utils/formato.dart';
import '../../../core/widgets/accion_tile.dart';
import '../../../models/inventario.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/inventario_cambios.dart';
import '../../../services/inventario_service.dart';
import 'mensajes_error.dart';

/// HU60 - Baja o descontinuacion de un producto. Fila de accion de la ficha
/// del producto (screens/inventory/detalle_producto.dart).
///
/// Que hace: con el permiso `inventario:productos:eliminar` muestra la fila
/// "Descontinuar producto" (sin el permiso no se pinta nada). Si el producto ya
/// esta descontinuado la fila queda deshabilitada: no existe un endpoint para
/// reactivarlo.
///
/// Al tocarla, y si el usuario puede consultar stock, primero busca las
/// existencias del producto: el backend NO valida que no queden unidades, asi
/// que el dialogo de confirmacion avisa cuantas quedaran "atrapadas" (siguen
/// en el inventario pero ya no se pueden mover). Si esa consulta falla no
/// bloquea la baja: el dialogo sale sin el aviso. Confirmada la baja llama a
/// `InventarioService.darDeBajaProducto` (DELETE = baja logica: el backend pone
/// activo=false y conserva historial y kardex), avisa "Producto
/// descontinuado." y llama a [onBaja] para que la ficha pinte "Descontinuado".
///
/// Criterios (issue #15): baja logica ("Descontinuado"); conserva historial y
/// kardex; el producto deja de estar disponible para nuevas operaciones (el
/// backend rechaza movimientos, ajustes y transferencias de un producto de
/// baja; cotizaciones, pedidos y ordenes de compra son de otros modulos).
/// Error de operacion (CA3): "No fue posible descontinuar el producto." con la
/// causa del servidor debajo.
///
/// Contrato que usa la ficha: conservar el nombre de la clase y sus
/// parametros.
class AccionBajaProducto extends StatefulWidget {
  const AccionBajaProducto({
    super.key,
    required this.producto,
    required this.activo,
    required this.onBaja,
  });

  final Producto producto;

  /// Estado actual en pantalla (puede haber cambiado desde que se abrio).
  final bool activo;

  /// Se llama tras la baja, para que la ficha pinte "Descontinuado".
  final VoidCallback onBaja;

  @override
  State<AccionBajaProducto> createState() => _AccionBajaProductoState();
}

// ------------------------------------------------------------ logica pura

/// Lo que dice el dialogo sobre el producto que se descontinua.
String textoDeBaja(String nombre) =>
    '«$nombre» dejará de estar disponible para nuevos movimientos, ajustes y '
    'transferencias. Su historial y su kardex se conservan. Esta acción no se '
    'puede deshacer desde la app.';

/// Aviso de las unidades que quedan en inventario, o null si no queda nada.
///
/// Cuenta la existencia FISICA (la que valida el backend al mover stock) de
/// los almacenes donde hay algo. "{N} unidades en {k} almacenes": N es la
/// suma exacta (`Decimal`) y puede traer decimales.
String? avisoDeExistencias(List<StockDisponible> filas) {
  var total = Decimal.cero;
  var almacenes = 0;
  for (final fila in filas) {
    final cantidad = fila.cantidadDec;
    if (cantidad.esPositivo) {
      total += cantidad;
      almacenes++;
    }
  }
  if (almacenes == 0) return null;

  final cantidadTexto = Formato.cantidad(total.toString());
  final unaUnidad = total == Decimal.deEntero(1);
  final unidades = unaUnidad ? '1 unidad' : '$cantidadTexto unidades';
  final lugares = almacenes == 1 ? '1 almacén' : '$almacenes almacenes';
  final destino = unaUnidad
      ? 'quedará en el inventario pero no podrá moverse.'
      : 'quedarán en el inventario pero no podrán moverse.';
  return 'Aún tiene $unidades en $lugares: $destino';
}

// ----------------------------------------------------------------- accion

class _AccionBajaProductoState extends State<AccionBajaProducto> {
  static const _criterio = 'No fue posible descontinuar el producto.';

  final _servicio = InventarioService();

  /// Hay una baja en curso (consulta de existencias, dialogo o envio): evita
  /// que un doble toque abra dos dialogos o mande dos DELETE.
  bool _ocupado = false;

  void _avisar(
    ScaffoldMessengerState mensajero,
    String mensaje, {
    bool exito = false,
  }) {
    mensajero
      // Un aviso nuevo reemplaza al anterior: sin esto, el exito de un
      // reintento esperaria en la cola a que termine el error previo.
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          // Verde oscuro y guinda: el verde y el rojo estandar no llegan al
          // contraste minimo con texto blanco.
          backgroundColor: exito ? Colors.green.shade800 : AppColors.primary,
          // El error trae dos lineas (criterio y causa): se deja mas tiempo.
          duration: Duration(seconds: exito ? 4 : 6),
          content: Text(mensaje, style: const TextStyle(color: Colors.white)),
        ),
      );
  }

  /// El aviso de existencias, o null si no hay nada que avisar o no se pudo
  /// consultar (la baja no depende de esa consulta).
  Future<String?> _consultarExistencias() async {
    try {
      final filas = await _servicio.existencias(productoId: widget.producto.id);
      return avisoDeExistencias(filas);
    } catch (_) {
      return null;
    }
  }

  Future<bool> _confirmar(String? avisoExistencias) async {
    final resultado = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Descontinuar producto'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(textoDeBaja(widget.producto.nombre)),
            if (avisoExistencias != null) ...[
              const SizedBox(height: 12),
              Text(
                avisoExistencias,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(
              'Descontinuar',
              style: TextStyle(color: AppColors.primaryLight),
            ),
          ),
        ],
      ),
    );
    return resultado ?? false;
  }

  Future<void> _descontinuar() async {
    if (_ocupado) return;
    setState(() => _ocupado = true);

    // Se toman antes de esperar: el mensajero vive en la app, no en esta fila,
    // y asi el resultado se avisa aunque la ficha ya se haya cerrado.
    final mensajero = ScaffoldMessenger.of(context);
    final puedeVerStock = context.read<AuthProvider>().puede(
      Permisos.stockLeer,
    );

    try {
      final aviso = puedeVerStock ? await _consultarExistencias() : null;
      if (!mounted) return;
      if (!await _confirmar(aviso) || !mounted) return;

      await _servicio.darDeBajaProducto(widget.producto.id);
      _avisar(mensajero, 'Producto descontinuado.', exito: true);
      if (mounted) {
        widget.onBaja();
      } else {
        // La ficha se cerro mientras llegaba la respuesta: ya nadie va a avisar
        // al catalogo (la ficha solo lo hace al volver con cambios). Se avisa
        // aqui para que el catalogo, las alertas y la valuacion se pongan al
        // dia en vez de seguir mostrando el producto como activo.
        InventarioCambios.notificar();
      }
    } on ApiException catch (e) {
      // El "No encontrado" del servidor no le dice nada a quien descontinua:
      // el producto ya no existe para este usuario (se depuro o el id no es de
      // su empresa).
      _avisar(
        mensajero,
        e.statusCode == 404
            ? '$_criterio\nEl producto ya no existe.'
            : textoDeError(e, _criterio),
      );
    } catch (_) {
      _avisar(mensajero, _criterio);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (!auth.puede(Permisos.productosEliminar)) {
      return const SizedBox.shrink();
    }

    if (!widget.activo) {
      return const AccionTile(
        icono: Icons.block,
        etiqueta: 'Producto descontinuado',
        detalle: 'Ya no se ofrece. La baja no se puede revertir desde la app.',
        onTap: _sinAccion,
        deshabilitado: true,
      );
    }

    return AccionTile(
      icono: Icons.remove_circle_outline,
      etiqueta: 'Descontinuar producto',
      detalle: _ocupado
          ? 'Procesando…'
          : 'Deja de ofrecerse; su historial y su kardex se conservan',
      peligrosa: true,
      deshabilitado: _ocupado,
      onTap: _descontinuar,
    );
  }

  static void _sinAccion() {}
}
