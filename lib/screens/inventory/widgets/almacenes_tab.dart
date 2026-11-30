import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/auth/permisos.dart';
import '../../../core/config/app_colors.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/formato.dart';
import '../../../core/widgets/lista_paginada.dart';
import '../../../models/inventario.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/inventario_service.dart';
import 'mensajes_error.dart';

/// HU61 - Almacenes registrados y baja protegida.
///
/// Lista paginada de los almacenes del tenant: nombre, ubicacion (o "Sin
/// ubicación") y estado (Activo / Inactivo, siempre con texto). Arriba, fuera
/// de la lista, van el buscador por nombre (pausa de 350 ms) y el filtro de
/// estado: Activos (por defecto), Inactivos y Todos. El backend solo busca en
/// el nombre y distingue acentos; el mensaje de "sin resultados" lo recuerda.
///
/// Baja (issue #14, CA1: "No puede eliminarse un almacén con stock existente;
/// primero debe vaciarse mediante transferencia o ajuste."). Con el permiso
/// `inventario:almacenes:eliminar` cada almacen activo trae un menu con "Dar de
/// baja". El backend NO valida existencias (solo pone activo=false y deja el
/// stock atrapado, sin forma de reactivar), asi que la regla la aplica la
/// pantalla antes de pedir la baja:
///   1. Hace falta `inventario:stock:leer`: sin el no se puede comprobar el
///      stock y se avisa, sin dar de baja.
///   2. Consulta las existencias del almacen. Si alguna fila tiene existencia
///      fisica mayor que cero, muestra el mensaje del criterio con los
///      productos y cantidades (los primeros 50; el resto se resume en una
///      linea), y NO envia ninguna baja.
///   3. Sin stock, pide confirmacion y llama a `darDeBajaAlmacen`. Si la
///      consulta de existencias falla tampoco se da de baja: no se puede
///      garantizar el criterio.
/// Hay un solo flujo a la vez (el menu se deshabilita mientras tanto).
///
/// Mensajes propios (el issue no fija uno para la consulta ni para la baja):
/// "No fue posible consultar los almacenes." y "No fue posible dar de baja el
/// almacén.", seguidos de la causa del servidor cuando ayuda.
///
/// Conserva filtros, busqueda y scroll al cambiar de pestana (keep alive).
///
/// Colores: el tema de la app pinta el texto por defecto en gris claro (2.2:1
/// sobre blanco), asi que todo texto de esta pestana lleva su color explicito
/// y cumple 4.5:1 (insignias, dialogos y avisos incluidos).
///
/// Contrato que usa InventarioScreen: la clase `AlmacenesTab` con su estado
/// publico `AlmacenesTabState` y el metodo [recargar]. Conservar esos
/// nombres.
class AlmacenesTab extends StatefulWidget {
  const AlmacenesTab({super.key});

  @override
  State<AlmacenesTab> createState() => AlmacenesTabState();
}

/// Filtro de estado: el valor es el `activo` que entiende el backend (omitido
/// = activos e inactivos mezclados).
enum _Estado {
  activos('Activos', true),
  inactivos('Inactivos', false),
  todos('Todos', null);

  const _Estado(this.etiqueta, this.soloActivos);

  final String etiqueta;
  final bool? soloActivos;
}

/// En que va el flujo de baja. Solo hay uno a la vez.
enum _Fase {
  libre,
  verificando, // consultando las existencias del almacen
  confirmando, // dialogo abierto (aviso de stock o confirmacion)
  eliminando, // enviando la baja
}

/// Las filas de existencias que impiden dar de baja un almacen (criterio CA1):
/// las que tienen existencia FISICA mayor que cero. Cuenta la fisica y no el
/// disponible: un producto con todo reservado sigue ocupando el almacen y
/// quedaria atrapado al darlo de baja. Las filas en cero (el backend las
/// conserva tras vaciar un almacen, incluso como "0.000") no bloquean.
@visibleForTesting
List<StockDisponible> existenciasQueImpidenLaBaja(
  Iterable<StockDisponible> filas,
) => filas.where((fila) => fila.cantidadDec.esPositivo).toList();

/// Texto de los dialogos de esta pestana. El tema de la app pinta el texto por
/// defecto en gris claro, que sobre el blanco del dialogo no se lee bien.
const _estiloDialogo = TextStyle(
  fontSize: 14,
  height: 1.4,
  color: AppColors.black,
);

class AlmacenesTabState extends State<AlmacenesTab>
    with AutomaticKeepAliveClientMixin<AlmacenesTab> {
  /// Espera tras la ultima tecla antes de consultar.
  static const _esperaBusqueda = Duration(milliseconds: 350);

  static const _errorConsulta = 'No fue posible consultar los almacenes.';
  static const _errorBaja = 'No fue posible dar de baja el almacén.';
  static const _almacenConStock =
      'No puede eliminarse un almacén con stock existente; primero debe '
      'vaciarse mediante transferencia o ajuste.';
  static const _sinPermisoStock =
      'No se puede verificar el stock de este almacén: falta el permiso de '
      'consulta de stock.';

  /// Productos que lista el aviso de baja bloqueada antes de resumir el resto.
  static const _maxProductosEnAviso = 50;

  final _servicio = InventarioService();
  final _listaKey = GlobalKey<ListaPaginadaState<Almacen>>();
  final _busquedaController = TextEditingController();
  Timer? _temporizador;

  String _busqueda = '';
  _Estado _estado = _Estado.activos;
  _Fase _fase = _Fase.libre;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _temporizador?.cancel();
    _busquedaController.dispose();
    super.dispose();
  }

  /// Vuelve a pedir la primera pagina con la busqueda y el filtro vigentes.
  /// La llama InventarioScreen tras registrar un almacen y la propia pestana
  /// tras una baja.
  void recargar() => _listaKey.currentState?.recargar();

  // ---------------------------------------------------------------- filtros

  void _alEscribir(String valor) {
    // Refresca el boton de limpiar.
    setState(() {});
    _temporizador?.cancel();
    _temporizador = Timer(_esperaBusqueda, () => _aplicarBusqueda(valor));
  }

  void _aplicarBusqueda(String valor) {
    if (!mounted) return;
    final limpio = valor.trim();
    if (limpio == _busqueda) return;
    setState(() => _busqueda = limpio);
    recargar();
  }

  void _limpiarBusqueda() {
    _temporizador?.cancel();
    _busquedaController.clear();
    setState(() {});
    _aplicarBusqueda('');
  }

  void _elegirEstado(_Estado estado) {
    if (estado == _estado) return;
    setState(() => _estado = estado);
    recargar();
  }

  String get _mensajeVacio {
    final tipo = switch (_estado) {
      _Estado.activos => ' activos',
      _Estado.inactivos => ' inactivos',
      _Estado.todos => '',
    };
    if (_busqueda.isEmpty) {
      return _estado == _Estado.todos
          ? 'Aún no hay almacenes registrados'
          : 'No hay almacenes$tipo';
    }
    return 'No se encontraron almacenes$tipo para «$_busqueda». '
        'La búsqueda distingue acentos.';
  }

  // ------------------------------------------------------------------ avisos

  void _avisar(String mensaje, {bool exito = false}) {
    ScaffoldMessenger.of(context)
      // Un aviso nuevo reemplaza al anterior: sin esto, tras un error de hasta
      // 6 s el exito del reintento quedaria en cola y tardaria en verse.
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          // Verde oscuro y guinda: el verde y el rojo estandar no llegan al
          // contraste minimo con texto blanco.
          backgroundColor: exito ? Colors.green.shade800 : AppColors.primary,
          duration: Duration(seconds: exito ? 4 : 6),
          content: Text(mensaje, style: const TextStyle(color: Colors.white)),
        ),
      );
  }

  // -------------------------------------------------------------------- baja

  Future<void> _darDeBaja(Almacen almacen) async {
    // Un solo flujo a la vez: un segundo toque no debe abrir otro dialogo ni
    // enviar una segunda baja.
    if (_fase != _Fase.libre) return;

    if (!context.read<AuthProvider>().puede(Permisos.stockLeer)) {
      _avisar(_sinPermisoStock);
      return;
    }

    setState(() => _fase = _Fase.verificando);
    try {
      final existencias = await _servicio.existencias(almacenId: almacen.id);
      if (!mounted) return;

      final conStock = existenciasQueImpidenLaBaja(existencias);

      setState(() => _fase = _Fase.confirmando);
      if (conStock.isNotEmpty) {
        await _avisarStock(almacen, conStock);
        return;
      }
      if (!await _confirmar(almacen) || !mounted) return;

      // Entre la primera consulta y la confirmacion paso lo que el usuario tardo
      // en decidir: alguien pudo registrar una entrada en este almacen. El
      // backend NO valida existencias al dar de baja (solo esta pantalla las
      // cuida) y un almacen inactivo con stock ya no se puede mover ni
      // reactivar, asi que se vuelve a consultar justo antes de enviar.
      setState(() => _fase = _Fase.verificando);
      final vigentes = await _servicio.existencias(almacenId: almacen.id);
      if (!mounted) return;
      final ahoraConStock = existenciasQueImpidenLaBaja(vigentes);
      if (ahoraConStock.isNotEmpty) {
        setState(() => _fase = _Fase.confirmando);
        await _avisarStock(almacen, ahoraConStock);
        return;
      }

      setState(() => _fase = _Fase.eliminando);
      await _servicio.darDeBajaAlmacen(almacen.id);
      if (!mounted) return;
      _avisar('Almacén dado de baja.', exito: true);
      recargar();
    } on ApiException catch (e) {
      if (!mounted) return;
      _avisar(textoDeError(e, _errorBaja));
      // El almacen ya no existe: lo que se ve esta desactualizado.
      if (e.statusCode == 404) recargar();
    } catch (_) {
      // Cualquier otro fallo: el flujo nunca debe dejar la pestana bloqueada.
      if (!mounted) return;
      _avisar(_errorBaja);
    } finally {
      if (mounted) setState(() => _fase = _Fase.libre);
    }
  }

  Future<bool> _confirmar(Almacen almacen) async {
    final resultado = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Dar de baja el almacén'),
        // Un nombre de 200 caracteres en una pantalla baja no debe desbordar.
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '«${almacen.nombre}» dejará de estar disponible para operar. '
              'No se puede reactivar desde la app.',
              style: _estiloDialogo,
            ),
            const SizedBox(height: 8),
            // El backend no deja repetir el nombre ni de un almacen dado de
            // baja: sin este aviso, crear otro con el mismo nombre diria "Ya
            // existe" y parecería falso (la lista arranca en Activos).
            const Text(
              'Su nombre seguirá reservado: no podrá usarse en otro almacén.',
              style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: AppColors.primary),
            child: const Text(
              'Dar de baja',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
    return resultado ?? false;
  }

  /// Dialogo informativo del criterio CA1: no hay peticion de baja.
  ///
  /// Un almacen grande puede tener cientos de productos con existencias: el
  /// aviso lista los primeros [_maxProductosEnAviso] y resume el resto (con
  /// todos, el dialogo tardaria en abrir y nadie lee 400 renglones).
  Future<void> _avisarStock(Almacen almacen, List<StockDisponible> filas) {
    final visibles = filas.take(_maxProductosEnAviso).toList();
    final restantes = filas.length - visibles.length;

    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('No se puede dar de baja'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(_almacenConStock, style: _estiloDialogo),
            const SizedBox(height: 8),
            // Un producto descontinuado ya no se puede mover (el backend rechaza
            // entradas, salidas, ajustes y transferencias de un producto dado de
            // baja) y nada lo reactiva: su stock no se puede "vaciar".
            const Text(
              'Si alguno de esos productos está descontinuado, ya no se puede '
              'mover desde la app: mientras tenga existencias el almacén no '
              'podrá darse de baja.',
              style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            Text(
              'Existencias en «${almacen.nombre}»',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: AppColors.black,
              ),
            ),
            const SizedBox(height: 6),
            for (final fila in visibles) _FilaExistencia(fila: fila),
            if (restantes > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  restantes == 1
                      ? 'y 1 producto más con existencias.'
                      : 'y $restantes productos más con existencias.',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Entendido'),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    super.build(context); // obligatorio con AutomaticKeepAliveClientMixin
    final puedeDarDeBaja = context.watch<AuthProvider>().puede(
      Permisos.almacenesEliminar,
    );
    final libre = _fase == _Fase.libre;
    final trabajando = _fase == _Fase.verificando || _fase == _Fase.eliminando;

    // El buscador y los filtros viven FUERA de la lista: si estuvieran dentro,
    // cada busqueda reconstruiria el campo de texto y perderia el foco.
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: TextField(
            controller: _busquedaController,
            textInputAction: TextInputAction.search,
            // Son nombres propios ("Tampico", "Bodega 3"): el corrector del
            // teclado solo los estropearia.
            autocorrect: false,
            decoration: InputDecoration(
              hintText: 'Buscar por nombre',
              // El tema de la app pinta la sugerencia en negro, igual que lo
              // escrito: asi se distingue y llega a 5.3:1 sobre el blanco.
              hintStyle: const TextStyle(color: AppColors.textSecondary),
              prefixIcon: const Icon(
                Icons.search_rounded,
                size: 20,
                color: AppColors.grey,
              ),
              suffixIcon: _busquedaController.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Limpiar búsqueda',
                      icon: const Icon(Icons.close),
                      onPressed: _limpiarBusqueda,
                    ),
              filled: true,
              fillColor: AppColors.white,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 13),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: AppColors.grey.withValues(alpha: 0.3),
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: AppColors.grey.withValues(alpha: 0.3),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(
                  color: AppColors.primary,
                  width: 1.5,
                ),
              ),
            ),
            onChanged: _alEscribir,
            onSubmitted: (valor) {
              _temporizador?.cancel();
              _aplicarBusqueda(valor);
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final estado in _Estado.values)
                  _PastillaFiltro(
                    etiqueta: estado.etiqueta,
                    activa: _estado == estado,
                    onTap: () => _elegirEstado(estado),
                  ),
              ],
            ),
          ),
        ),
        // Espacio fijo: la barra aparece sin mover la lista.
        SizedBox(
          height: 3,
          child: trabajando
              ? const LinearProgressIndicator(
                  color: AppColors.primary,
                  semanticsLabel: 'Procesando',
                )
              : null,
        ),
        Expanded(
          child: ListaPaginada<Almacen>(
            key: _listaKey,
            cargar: (pagina) => _servicio.almacenes(
              pagina: pagina,
              busqueda: _busqueda.isEmpty ? null : _busqueda,
              soloActivos: _estado.soloActivos,
            ),
            mensajeError: _errorConsulta,
            causaDelError: causaDeError,
            mensajeVacio: _mensajeVacio,
            iconoVacio: Icons.warehouse_outlined,
            // Cada fila es una tarjeta con su margen: sin lineas entre ellas. El
            // boton flotante taparia la ultima fila.
            separador: false,
            padding: const EdgeInsets.only(top: 4, bottom: 88),
            itemBuilder: (contexto, almacen) => _FilaAlmacen(
              almacen: almacen,
              // Sin permiso o ya inactivo no hay menu: no existe reactivacion.
              conMenu: puedeDarDeBaja && almacen.activo,
              menuHabilitado: libre,
              onDarDeBaja: () => _darDeBaja(almacen),
            ),
          ),
        ),
      ],
    );
  }
}

class _FilaAlmacen extends StatelessWidget {
  const _FilaAlmacen({
    required this.almacen,
    required this.conMenu,
    required this.menuHabilitado,
    required this.onDarDeBaja,
  });

  final Almacen almacen;
  final bool conMenu;
  final bool menuHabilitado;
  final VoidCallback onDarDeBaja;

  @override
  Widget build(BuildContext context) {
    final ubicacion = (almacen.ubicacion ?? '').trim();

    return _TarjetaFila(
      // Inactivo: franja gris, ademas de la insignia con texto.
      franja: almacen.activo ? null : AppColors.grey,
      child: ListTile(
        contentPadding: EdgeInsets.fromLTRB(16, 6, conMenu ? 4 : 16, 6),
        title: Text(
          almacen.nombre,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 14.5,
            color: almacen.activo ? AppColors.black : AppColors.textSecondary,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            ubicacion.isEmpty ? 'Sin ubicación' : ubicacion,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12.5,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Insignia(activo: almacen.activo, etiqueta: almacen.etiquetaEstado),
            if (conMenu)
              PopupMenuButton<String>(
                tooltip: 'Acciones de ${almacen.nombre}',
                enabled: menuHabilitado,
                icon: const Icon(Icons.more_vert, color: AppColors.grey),
                color: AppColors.white,
                surfaceTintColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                onSelected: (_) => onDarDeBaja(),
                itemBuilder: (_) => const [
                  PopupMenuItem<String>(
                    value: 'baja',
                    // Con la letra al maximo el texto baja de renglon en lugar de
                    // salirse del menu.
                    child: Text(
                      'Dar de baja',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primaryLight,
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Estado con texto (no solo color). Fondo claro y texto oscuro del mismo tono,
/// ambos opacos: un tinte translucido sobre el fondo de la pantalla dejaba el
/// texto en 4.0:1, por debajo del minimo AA (4.5:1) para letra de 12 px.
class _Insignia extends StatelessWidget {
  const _Insignia({required this.activo, required this.etiqueta});

  final bool activo;

  /// "Activo" / "Inactivo", tal como lo nombra el modelo.
  final String etiqueta;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: activo ? Colors.green.shade50 : Colors.grey.shade300,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        etiqueta,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: activo ? Colors.green.shade900 : Colors.grey.shade800,
        ),
      ),
    );
  }
}

/// Producto y existencia fisica, dentro del aviso de baja bloqueada.
class _FilaExistencia extends StatelessWidget {
  const _FilaExistencia({required this.fila});

  final StockDisponible fila;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  fila.producto,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.black,
                  ),
                ),
                Text(
                  fila.sku,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            Formato.cantidad(fila.cantidad),
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: AppColors.black,
            ),
          ),
        ],
      ),
    );
  }
}

/// Tarjeta blanca de cada fila, con el mismo estilo que el resto de la app.
/// Con [franja] pinta una franja de color en el borde izquierdo (tipo o estado
/// de la fila, siempre acompanado de texto).
class _TarjetaFila extends StatelessWidget {
  const _TarjetaFila({required this.child, this.franja});

  final Widget child;
  final Color? franja;

  @override
  Widget build(BuildContext context) {
    final radio = BorderRadius.circular(16);
    final color = franja;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      decoration: BoxDecoration(
        borderRadius: radio,
        boxShadow: [
          BoxShadow(
            color: AppColors.black.withValues(alpha: 0.05),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: AppColors.white,
        borderRadius: radio,
        clipBehavior: Clip.antiAlias,
        // Stack y no Row + IntrinsicHeight: algunas filas usan LayoutBuilder,
        // que no admite medidas intrinsecas.
        child: color == null
            ? child
            : Stack(
                children: [
                  child,
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: 4,
                    child: ColoredBox(color: color),
                  ),
                ],
              ),
      ),
    );
  }
}

/// Opcion de filtro: blanca con borde fino; la elegida en guinda con texto
/// blanco. Mismo estilo que los filtros del resto de la app. Se anuncia como
/// seleccionada al lector de pantalla.
class _PastillaFiltro extends StatelessWidget {
  const _PastillaFiltro({
    required this.etiqueta,
    required this.activa,
    required this.onTap,
  });

  final String etiqueta;
  final bool activa;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radio = BorderRadius.circular(10);
    return Semantics(
      button: true,
      selected: activa,
      child: Material(
        color: activa ? AppColors.primary : AppColors.white,
        shape: RoundedRectangleBorder(
          borderRadius: radio,
          side: BorderSide(
            color: activa
                ? AppColors.primary
                : AppColors.grey.withValues(alpha: 0.35),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 34),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13),
              // heightFactor: sin el, el Center se estira a todo el alto que
              // le dejen y la pastilla deja de ser compacta.
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  etiqueta,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: activa ? FontWeight.w700 : FontWeight.w500,
                    color: activa ? AppColors.white : AppColors.black,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
