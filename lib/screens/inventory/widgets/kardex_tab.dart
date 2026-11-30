import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/auth/permisos.dart';
import '../../../core/config/app_colors.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/archivo_descargado.dart';
import '../../../core/utils/decimal.dart';
import '../../../core/utils/descarga.dart';
import '../../../core/utils/formato.dart';
import '../../../core/widgets/lista_paginada.dart';
import '../../../models/inventario.dart';
import '../../../models/paginado.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/inventario_service.dart';
import '../../reports/widgets/filtro_fechas.dart';
import 'chip_filtro.dart';
import 'kardex_csv.dart';
import 'kardex_saldos.dart';
import 'mensajes_error.dart';
import 'selectores.dart';

/// HU66 - Consulta de kardex de un producto.
///
/// Historial de movimientos (solo lectura: el kardex es append-only, ninguna
/// fila ofrece editar ni eliminar), con:
///  - filtros por producto, almacen, tipo de movimiento y fechas, FUERA de la
///    lista (si estuvieran dentro, cada consulta los reconstruiria). Los chips
///    de producto y almacen incluyen los descontinuados e inactivos, porque su
///    historial sigue siendo consultable, y se ocultan sin el permiso de
///    lectura del catalogo correspondiente (su selector responderia 403). Los
///    chips fluyen en renglones (`Wrap`): en un telefono no se esconde ninguno
///    detras de un desplazamiento horizontal;
///  - el saldo resultante de cada movimiento y el documento de origen;
///  - exportacion a CSV con los mismos filtros.
///
/// Criterios (issue #6):
///  1. filtros por producto, almacen, tipo y fechas; exportable a CSV;
///  2. solo consulta, sin acciones de edicion o eliminacion;
///  3. cada fila indica el saldo resultante tras el movimiento;
///  4. error de consulta: "No fue posible consultar el kardex del producto."
///
/// Saldo (criterio 3). El backend no lo entrega (la vista v_kardex no lo
/// trae): se calcula aqui con `calcularSaldos` (kardex_saldos.dart). Como el
/// saldo depende de TODO el historial del par producto-almacen, la pestana lo
/// pide aparte, sin tipo ni fechas, en segundo plano (un guion en lugar del
/// saldo mientras llega). Si ese historial pasa de 5,000 movimientos no se calcula el saldo
/// de ninguna fila (un historial incompleto daria cifras equivocadas) y un
/// aviso pide filtrar por producto.
///
/// Fechas. El servicio manda AAAA-MM-DD y suma un dia a `hasta` (el backend lo
/// excluye). El backend corta los dias a medianoche UTC, no en hora local: la
/// pestana lo avisa cuando hay un filtro de fechas y escribe el periodo elegido
/// ("Periodo: 10/11/2026 al 16/11/2026"), porque los atajos del selector no
/// marcan cual esta activo.
///
/// Exportacion (criterio 1). Se arma en el dispositivo (kardex_csv.dart) con
/// los filtros vigentes, hasta 5,000 filas, y se entrega con `guardarArchivo`
/// (descarga en web, hoja de compartir en movil).
///
/// Avisos de la app terminada (mobile-2): la `ListaPaginada` lleva la
/// `GlobalKey` como `key` (con una `ValueKey`, [KardexTabState.recargar] no
/// haria nada) y la pestana conserva filtros y scroll al cambiar de pestana
/// con `AutomaticKeepAliveClientMixin`.
///
/// Contrato que usa InventarioScreen: la clase `KardexTab` (sin parametros
/// obligatorios) con su estado publico `KardexTabState` y el metodo
/// [KardexTabState.recargar]. Conservar esos nombres.
class KardexTab extends StatefulWidget {
  const KardexTab({super.key, this.guardar});

  /// Entrega el archivo exportado. Por defecto es `guardarArchivo` (descarga en
  /// la web, hoja de compartir en movil); las pruebas lo sustituyen porque no
  /// se puede descargar en ellas.
  @visibleForTesting
  final Future<void> Function(ArchivoDescargado archivo)? guardar;

  @override
  State<KardexTab> createState() => KardexTabState();
}

class KardexTabState extends State<KardexTab>
    with AutomaticKeepAliveClientMixin<KardexTab> {
  static const _errorConsulta =
      'No fue posible consultar el kardex del producto.';

  /// Tope de movimientos para el saldo y para el CSV. Coincide con el tope de
  /// `InventarioService.kardexCompleto` (50 peticiones de 100 filas).
  static const _topeMovimientos = 5000;

  final _servicio = InventarioService();
  final _listaKey = GlobalKey<ListaPaginadaState<MovimientoKardex>>();

  Producto? _producto;
  Almacen? _almacen;
  String? _tipo;
  DateTime? _desde;
  DateTime? _hasta;

  /// Movimientos que cumplen los filtros (el total que declara el servidor) y
  /// si la lista ya trajo alguna fila. Se reinician con cada consulta.
  int? _total;
  bool _hayFilas = false;

  /// Saldo resultante por id de movimiento. null = aun no se ha podido
  /// calcular. Se conserva el calculo anterior mientras llega el nuevo para no
  /// parpadear.
  Map<int, Decimal>? _saldos;

  /// El historial del producto/almacen elegido pasa del tope: no hay saldo.
  bool _saldosTruncados = false;
  bool _cargandoSaldos = false;
  bool _falloSaldos = false;

  /// Sube con cada calculo: una respuesta de otro filtro u otra recarga se
  /// descarta.
  int _generacionSaldos = 0;

  bool _exportando = false;

  @override
  bool get wantKeepAlive => true;

  bool get _hayFiltros =>
      _producto != null ||
      _almacen != null ||
      _tipo != null ||
      _desde != null ||
      _hasta != null;

  @override
  void initState() {
    super.initState();
    _cargarSaldos(notificar: false);
  }

  /// Vuelve a pedir la primera pagina con los filtros vigentes y recalcula los
  /// saldos. La llama InventarioScreen tras registrar un movimiento, un ajuste
  /// o una transferencia.
  void recargar() {
    if (!mounted) return;
    setState(() {
      _total = null;
      _hayFilas = false;
    });
    _listaKey.currentState?.recargar();
    _cargarSaldos();
  }

  // --------------------------------------------------------------- consulta

  /// Una pagina del kardex con los filtros vigentes (los lee al momento de
  /// pedirla: asi sirve igual la primera vez que tras `recargar()`).
  ///
  /// Los fallos los atrapa `ListaPaginada`: el de la red o el servidor muestra
  /// el criterio con su causa, y cualquier otro (una respuesta que no se pudo
  /// leer) el criterio solo, siempre con su "Reintentar". No se fabrica aqui una
  /// `ApiException` para este segundo caso: sin estado HTTP pasaria por "sin
  /// conexion" y se mostraria una causa que no es.
  Future<Paginado<MovimientoKardex>> _cargarPagina(int pagina) {
    return _servicio.kardex(
      pagina: pagina,
      productoId: _producto?.id,
      almacenId: _almacen?.id,
      tipo: _tipo,
      desde: _desde,
      hasta: _hasta,
    );
  }

  // --------------------------------------------------------------- filtros

  /// Aplica un cambio de filtros y vuelve a consultar. [historial] indica que
  /// cambio el producto o el almacen: el saldo se calcula con el historial de
  /// ese par, asi que hay que pedirlo de nuevo (el tipo y las fechas no lo
  /// afectan).
  void _aplicarFiltros(VoidCallback cambio, {bool historial = false}) {
    setState(() {
      cambio();
      _total = null;
      _hayFilas = false;
    });
    _listaKey.currentState?.recargar();
    if (historial) _cargarSaldos();
  }

  Future<void> _elegirProducto() async {
    final elegido = await elegirProducto(context, soloActivos: false);
    if (!mounted || elegido == null || elegido.id == _producto?.id) return;
    _aplicarFiltros(() => _producto = elegido, historial: true);
  }

  Future<void> _elegirAlmacen() async {
    final elegido = await elegirAlmacen(
      context,
      titulo: 'Elegir almacén',
      soloActivos: false,
    );
    if (!mounted || elegido == null || elegido.id == _almacen?.id) return;
    _aplicarFiltros(() => _almacen = elegido, historial: true);
  }

  Future<void> _elegirTipo() async {
    final eleccion = await showModalBottomSheet<_EleccionTipo>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _HojaTipos(actual: _tipo),
    );
    if (!mounted || eleccion == null || eleccion.tipo == _tipo) return;
    _aplicarFiltros(() => _tipo = eleccion.tipo);
  }

  void _cambiarFechas(DateTime? desde, DateTime? hasta) {
    // El selector de rango es una ruta aparte: puede cerrarse despues de que la
    // pestana se haya desmontado (por ejemplo, al cerrar sesion).
    if (!mounted) return;
    if (_mismoDia(desde, _desde) && _mismoDia(hasta, _hasta)) return;
    _aplicarFiltros(() {
      _desde = desde;
      _hasta = hasta;
    });
  }

  static bool _mismoDia(DateTime? a, DateTime? b) {
    if (a == null || b == null) return a == b;
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  void _limpiarFiltros() {
    final cambiaHistorial = _producto != null || _almacen != null;
    _aplicarFiltros(() {
      _producto = null;
      _almacen = null;
      _tipo = null;
      _desde = null;
      _hasta = null;
    }, historial: cambiaHistorial);
  }

  // ----------------------------------------------------------------- saldos

  /// Lee el historial COMPLETO (sin tipo ni fechas) del producto/almacen dado.
  ///
  /// No usa `kardexCompleto`: este recorre las paginas de la mas reciente a la
  /// mas antigua y, al llegar al tope, descarta lo antiguo (justo lo que el
  /// saldo necesita). Aqui, si el total ya excede el tope se avisa de
  /// inmediato (sin bajar miles de filas para tirarlas) y las paginas se leen
  /// en orden: una insercion concurrente solo puede repetir una fila (que
  /// `calcularSaldos` cuenta una vez), nunca saltarse una.
  ///
  /// Devuelve null si [vigente] deja de serlo (la pestana se cerro o llego una
  /// consulta mas nueva): se deja de pedir paginas.
  Future<({List<MovimientoKardex> filas, bool truncado})?> _leerHistorial({
    required String? productoId,
    required String? almacenId,
    required bool Function() vigente,
  }) async {
    final filas = <MovimientoKardex>[];
    var pagina = 1;
    while (true) {
      final lote = await _servicio.kardex(
        pagina: pagina,
        tamano: 100,
        productoId: productoId,
        almacenId: almacenId,
      );
      if (!vigente()) return null;
      if (lote.total > _topeMovimientos) {
        return (filas: const <MovimientoKardex>[], truncado: true);
      }
      filas.addAll(lote.elementos);
      if (pagina >= lote.numeroPaginas) return (filas: filas, truncado: false);
      pagina++;
    }
  }

  /// Pide el historial del producto/almacen elegido y calcula los saldos. Un
  /// fallo no tumba la lista: las filas se ven sin saldo y un aviso ofrece
  /// reintentar.
  Future<void> _cargarSaldos({bool notificar = true}) async {
    final generacion = ++_generacionSaldos;
    final productoId = _producto?.id;
    final almacenId = _almacen?.id;
    void empezar() {
      _cargandoSaldos = true;
      _falloSaldos = false;
    }

    if (notificar) {
      setState(empezar);
    } else {
      empezar();
    }

    bool vigente() => mounted && generacion == _generacionSaldos;

    ({List<MovimientoKardex> filas, bool truncado})? historial;
    try {
      historial = await _leerHistorial(
        productoId: productoId,
        almacenId: almacenId,
        vigente: vigente,
      );
    } catch (_) {
      // Se atrapa todo (no solo ApiException): el estado de "calculando" no
      // puede quedarse para siempre.
      if (!vigente()) return;
      setState(() {
        _cargandoSaldos = false;
        _falloSaldos = true;
      });
      return;
    }

    if (historial == null || !vigente()) return;
    final calculado = historial;
    setState(() {
      _cargandoSaldos = false;
      _saldosTruncados = calculado.truncado;
      _saldos = calculado.truncado ? const {} : calcularSaldos(calculado.filas);
    });
  }

  /// La lista trajo filas. Se recalcula el saldo si:
  ///  - alguna fila es mas nueva que el ultimo calculo (otro usuario registro
  ///    un movimiento y la lista se actualizo deslizando): el saldo ya no la
  ///    cubre; o
  ///  - el calculo habia fallado y la lista responde por primera vez desde
  ///    entonces (el servidor volvio): un reintento automatico, para que quien
  ///    toca "Reintentar" en la lista no tenga que tocarlo de nuevo en el
  ///    aviso del saldo. Solo una vez por consulta: no se insiste en cada
  ///    pagina si el saldo falla por su cuenta.
  void _alCargarFilas(List<MovimientoKardex> filas, int total) {
    if (!mounted) return;
    final primerasFilas = !_hayFilas && filas.isNotEmpty;
    setState(() {
      _total = total;
      _hayFilas = filas.isNotEmpty;
    });
    if (_cargandoSaldos) return;
    final saldos = _saldos;
    final desactualizado =
        saldos != null && !_saldosTruncados && !saldosCubren(saldos, filas);
    if (desactualizado || (_falloSaldos && primerasFilas)) _cargarSaldos();
  }

  // ------------------------------------------------------------ exportacion

  /// Saldos para el CSV: los ya calculados si cubren todas las filas a
  /// exportar; si no, vuelve a leer el historial. `truncado` = el historial
  /// pasa del tope y no hay saldo. null = la pestana se cerro.
  Future<({Map<int, Decimal> saldos, bool truncado})?> _saldosParaExportar(
    List<MovimientoKardex> filas, {
    required String? productoId,
    required String? almacenId,
  }) async {
    final actuales = _saldos;
    if (actuales != null && saldosCubren(actuales, filas)) {
      return (saldos: actuales, truncado: false);
    }

    final historial = await _leerHistorial(
      productoId: productoId,
      almacenId: almacenId,
      vigente: () => mounted,
    );
    if (historial == null) return null;
    return historial.truncado
        ? (saldos: const <int, Decimal>{}, truncado: true)
        : (saldos: calcularSaldos(historial.filas), truncado: false);
  }

  String _textoExportado(
    int cantidad, {
    required bool truncado,
    required bool sinSaldo,
  }) {
    final miles = Formato.cantidad('$cantidad');
    final base = truncado
        ? 'Se exportaron $miles movimientos (el máximo por archivo). Acote '
              'los filtros para exportar el resto.'
        : cantidad == 1
        ? 'Se exportó 1 movimiento.'
        : 'Se exportaron $miles movimientos.';
    return sinSaldo
        ? '$base El saldo quedó vacío: el historial supera los '
              '${Formato.cantidad('$_topeMovimientos')} movimientos.'
        : base;
  }

  Future<void> _exportar() async {
    if (_exportando) return;
    setState(() => _exportando = true);
    // Se toma antes de cualquier espera: el aviso sale aunque la pestana ya no
    // este (el mensajero pertenece a la aplicacion).
    final messenger = ScaffoldMessenger.of(context);
    final productoId = _producto?.id;
    final almacenId = _almacen?.id;
    final tipo = _tipo;
    final desde = _desde;
    final hasta = _hasta;
    final guardar = widget.guardar ?? guardarArchivo;
    // El costo solo sale en el archivo para quien lo ve en el catalogo.
    final incluirCosto = context.read<AuthProvider>().veCostos;

    void aviso(String texto, {Color? fondo}) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            backgroundColor: fondo,
            content: Text(
              texto,
              style: fondo == null
                  ? null
                  : const TextStyle(color: Colors.white),
            ),
          ),
        );
    }

    try {
      final ArchivoDescargado archivo;
      final String exito;
      try {
        final resultado = await _servicio.kardexCompleto(
          productoId: productoId,
          almacenId: almacenId,
          tipo: tipo,
          desde: desde,
          hasta: hasta,
          maxFilas: _topeMovimientos,
        );
        // Si alguien registro un movimiento mientras se leian las paginas, una
        // fila pudo llegar dos veces: el archivo no debe repetirla.
        final filas = sinRepetidos(resultado.filas);
        if (filas.isEmpty) {
          aviso('No hay movimientos que exportar con estos filtros.');
          return;
        }
        final saldos = await _saldosParaExportar(
          filas,
          productoId: productoId,
          almacenId: almacenId,
        );
        // La pestana se cerro mientras se armaba el archivo: no hay a quien
        // entregarselo.
        if (saldos == null || !mounted) return;
        archivo = ArchivoDescargado(
          bytes: codificarCsvKardex(
            construirCsvKardex(
              filas,
              saldos.saldos,
              incluirCosto: incluirCosto,
            ),
          ),
          nombre: nombreArchivoKardex(DateTime.now()),
          tipo: 'text/csv',
        );
        exito = _textoExportado(
          filas.length,
          truncado: resultado.truncado,
          sinSaldo: saldos.truncado,
        );
      } on ApiException catch (e) {
        aviso(textoDeError(e, _errorConsulta), fondo: _fondoError);
        return;
      } catch (_) {
        aviso(_errorConsulta, fondo: _fondoError);
        return;
      }

      try {
        await guardar(archivo);
      } catch (_) {
        aviso('No fue posible guardar el archivo CSV.', fondo: _fondoError);
        return;
      }
      aviso(exito, fondo: _fondoExito);
    } finally {
      if (mounted) setState(() => _exportando = false);
    }
  }

  // ------------------------------------------------------------------ vista

  Widget _botonExportar() {
    if (_exportando) {
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: 40, vertical: 10),
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: AppColors.primary,
            semanticsLabel: 'Exportando el kardex',
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(left: 4, right: 12),
      child: OutlinedButton(
        onPressed: _exportar,
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.primary,
          backgroundColor: AppColors.white,
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          side: BorderSide(color: AppColors.grey.withValues(alpha: 0.35)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        child: const Text('Exportar CSV'),
      ),
    );
  }

  /// "N movimientos", "Limpiar filtros" (si hay alguno) y el boton de exportar.
  Widget _barraResumen() {
    final total = _total;
    final texto = switch (total) {
      null || 0 => '',
      1 => '1 movimiento',
      _ => '${Formato.cantidad('$total')} movimientos',
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 4, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              texto,
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          if (_hayFiltros)
            TextButton(
              onPressed: _limpiarFiltros,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.primary,
                minimumSize: const Size(48, 44),
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: const Text('Limpiar filtros'),
            ),
          _botonExportar(),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // obligatorio con AutomaticKeepAliveClientMixin
    final auth = context.watch<AuthProvider>();
    final verProductos = auth.puede(Permisos.productosLeer);
    final verAlmacenes = auth.puede(Permisos.almacenesLeer);
    final producto = _producto;
    final almacen = _almacen;

    // Los filtros viven FUERA de la lista para no reconstruirlos en cada
    // consulta.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (verProductos)
                ChipFiltro(
                  icono: Icons.inventory_2_outlined,
                  marcador: 'Todos los productos',
                  valor: producto == null
                      ? null
                      : '${producto.sku} · ${producto.nombre}',
                  onTap: _elegirProducto,
                  onLimpiar: () =>
                      _aplicarFiltros(() => _producto = null, historial: true),
                ),
              if (verAlmacenes)
                ChipFiltro(
                  icono: Icons.warehouse_outlined,
                  marcador: 'Todos los almacenes',
                  valor: almacen?.nombre,
                  onTap: _elegirAlmacen,
                  onLimpiar: () =>
                      _aplicarFiltros(() => _almacen = null, historial: true),
                ),
              ChipFiltro(
                icono: Icons.swap_vert,
                marcador: 'Todos los tipos',
                valor: _tipo == null ? null : Formato.tipoMovimiento(_tipo!),
                onTap: _elegirTipo,
                onLimpiar: () => _aplicarFiltros(() => _tipo = null),
              ),
            ],
          ),
        ),
        FiltroFechas(desde: _desde, hasta: _hasta, onCambio: _cambiarFechas),
        if (_desde != null || _hasta != null)
          _NotaFechas(periodo: _textoPeriodo(_desde, _hasta)),
        _barraResumen(),
        if (_saldosTruncados)
          _Franja(
            icono: Icons.info_outline,
            color: Colors.orange.shade800,
            texto:
                'El historial supera los '
                '${Formato.cantidad('$_topeMovimientos')} movimientos y no se '
                'puede calcular el saldo. Filtre por producto para verlo '
                'completo.',
          )
        else if (_falloSaldos && _hayFilas)
          _Franja(
            icono: Icons.error_outline,
            color: AppColors.primary,
            texto: 'No se pudo calcular el saldo de los movimientos.',
            accion: 'Reintentar',
            onAccion: () => _cargarSaldos(),
          ),
        Expanded(
          child: ListaPaginada<MovimientoKardex>(
            key: _listaKey,
            cargar: _cargarPagina,
            mensajeError: _errorConsulta,
            causaDelError: causaDeError,
            mensajeVacio: _hayFiltros
                ? 'Sin movimientos con estos filtros'
                : 'Aún no hay movimientos registrados',
            iconoVacio: Icons.receipt_long_outlined,
            // Cada movimiento es una tarjeta con su margen: sin lineas entre
            // ellas. El boton flotante tapa la ultima fila sin este margen.
            separador: false,
            padding: const EdgeInsets.only(top: 4, bottom: 88),
            onDatosCargados: _alCargarFilas,
            itemBuilder: (contexto, fila) => _FilaKardex(
              fila: fila,
              saldo: _saldos?[fila.movimientoId],
              mostrarSaldo: !_saldosTruncados,
              mostrarCosto: auth.veCostos,
            ),
          ),
        ),
      ],
    );
  }
}

// Fondos de los avisos con texto blanco: los verde y rojo de la paleta
// (`AppColors.success` y `AppColors.error`) no llegan al contraste minimo de
// 4.5:1; estos si (5.1:1 y 5.6:1).
const _fondoExito = Color(0xFF2E7D32);
const _fondoError = Color(0xFFC62828);

// Entradas y salidas: texto sobre el fondo gris de la pantalla con contraste
// de al menos 4.5:1.
const _verdeEntrada = Color(0xFF1B5E20);
const _rojoSalida = Color(0xFFB71C1C);

/// El periodo elegido, con todas sus letras ("Periodo: 10/11/2026 al
/// 16/11/2026"): los atajos del selector de fechas no marcan cual esta activo
/// y la pastilla del rango a medida queda a medio ver en un telefono.
String _textoPeriodo(DateTime? desde, DateTime? hasta) {
  if (desde != null && hasta != null) {
    return KardexTabState._mismoDia(desde, hasta)
        ? 'Periodo: ${Formato.dia(desde)}'
        : 'Periodo: ${Formato.dia(desde)} al ${Formato.dia(hasta)}';
  }
  return desde != null
      ? 'Periodo: desde el ${Formato.dia(desde)}'
      : 'Periodo: hasta el ${Formato.dia(hasta)}';
}

/// Periodo elegido y aviso del corte en UTC, bajo los filtros.
class _NotaFechas extends StatelessWidget {
  const _NotaFechas({required this.periodo});

  final String periodo;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            periodo,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppColors.black,
            ),
          ),
          const Text(
            'Las fechas se filtran por día UTC (medianoche del servidor): '
            'pueden diferir unas horas de su hora local.',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// Franja de aviso con icono, texto y, si hace falta, un boton.
class _Franja extends StatelessWidget {
  const _Franja({
    required this.icono,
    required this.color,
    required this.texto,
    this.accion,
    this.onAccion,
  });

  /// Se conserva por compatibilidad; el aviso ya no dibuja icono (lo
  /// distingue la barra de color).
  final IconData icono;
  final Color color;
  final String texto;
  final String? accion;
  final VoidCallback? onAccion;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      // Se anuncia al aparecer: el usuario no ve el cambio si usa un lector de
      // pantalla.
      child: Semantics(
        liveRegion: true,
        container: true,
        child: Container(
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.07),
            border: Border(left: BorderSide(color: color, width: 3)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    texto,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.black,
                    ),
                  ),
                ),
                if (accion != null)
                  TextButton(
                    onPressed: onAccion,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      minimumSize: const Size(48, 44),
                    ),
                    child: Text(accion!),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Una fila del kardex. Solo lectura: no hay acciones.
class _FilaKardex extends StatelessWidget {
  const _FilaKardex({
    required this.fila,
    required this.saldo,
    required this.mostrarSaldo,
    required this.mostrarCosto,
  });

  final MovimientoKardex fila;

  /// El costo unitario del movimiento es informacion interna (igual que el
  /// costo de referencia del catalogo): solo lo ve quien tiene `veCostos`. En
  /// ajustes y transferencias el backend guarda ahi el costo de referencia del
  /// producto, asi que ocultarlo solo en el catalogo no bastaria.
  final bool mostrarCosto;

  /// Saldo resultante tras este movimiento; null = aun no se conoce.
  final Decimal? saldo;

  /// false cuando el historial no cabe y el saldo no se calcula (se oculta el
  /// renglon en vez de dejar un guion que nunca se llena).
  final bool mostrarSaldo;

  /// Linea del documento de origen: "Origen:", la etiqueta del documento y los
  /// primeros 8 caracteres de su referencia, separados por un punto medio. Es
  /// null si el movimiento no trae documento de origen.
  static String? _textoOrigen(MovimientoKardex fila) {
    final tipo = fila.referenciaTipo;
    final id = fila.referenciaId;
    final partes = [
      if (tipo != null) etiquetaOrigenKardex(tipo),
      if (id != null && id.isNotEmpty) referenciaCortaKardex(id),
    ];
    return partes.isEmpty ? null : 'Origen: ${partes.join(' · ')}';
  }

  @override
  Widget build(BuildContext context) {
    final entrada = fila.esEntrada;
    final color = entrada ? _verdeEntrada : _rojoSalida;
    final magnitud = Formato.cantidad(fila.cantidadDec.abs().toString());
    final cantidad = '${entrada ? '+' : '−'}$magnitud';
    final tipo = Formato.tipoMovimiento(fila.tipo);
    final fecha = Formato.fechaHora(fila.ocurridoEn);
    final origen = _textoOrigen(fila);
    final costo = !mostrarCosto || fila.costoUnitario == null
        ? null
        : 'Costo ${Formato.moneda(fila.costoUnitario)}';
    final saldoDec = saldo;
    final saldoTexto = saldoDec == null
        ? 'Saldo —'
        : 'Saldo ${Formato.cantidad(saldoDec.toString())}';

    // Lo que lee un lector de pantalla: una sola frase por movimiento.
    final descripcion = [
      '$tipo: ${entrada ? 'suma' : 'resta'} $magnitud',
      '${fila.producto}, SKU ${fila.sku}, ${fila.almacen}',
      if (mostrarSaldo && saldoDec != null)
        'saldo resultante ${Formato.cantidad(saldoDec.toString())}',
      fecha,
      ?costo,
      ?origen,
    ].join('. ');

    return _TarjetaFila(
      // Verde: entrada; rojo: salida (la cifra lleva ademas su signo).
      franja: color,
      child: Semantics(
        container: true,
        label: descripcion,
        child: ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 16, 14),
            child: LayoutBuilder(
              builder: (contexto, restriccion) => Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          fila.producto,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14.5,
                            color: AppColors.black,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${fila.sku} · ${fila.almacen}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        Text(
                          '$tipo · $fecha',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        if (costo != null || origen != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Wrap(
                              spacing: 12,
                              runSpacing: 2,
                              children: [
                                if (costo != null)
                                  Text(
                                    costo,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                if (origen != null)
                                  Text(
                                    origen,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  // El tope evita que unas cifras muy largas le quiten todo el
                  // espacio al nombre del producto; si no caben, la cifra se
                  // reduce en lugar de cortarse o desbordar.
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: restriccion.maxWidth * 0.42,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        _CifraAjustada(
                          texto: cantidad,
                          estilo: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: color,
                          ),
                        ),
                        if (mostrarSaldo)
                          _CifraAjustada(
                            texto: saldoTexto,
                            estilo: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: saldoDec == null
                                  ? AppColors.textSecondary
                                  : saldoDec.esNegativo
                                  ? AppColors.primary
                                  : AppColors.black,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Una cifra de una sola linea que se reduce (sin cortarse) cuando no cabe en
/// el ancho que tiene.
class _CifraAjustada extends StatelessWidget {
  const _CifraAjustada({required this.texto, required this.estilo});

  final String texto;
  final TextStyle estilo;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      child: Text(texto, style: estilo),
    );
  }
}

/// Lo que devuelve la hoja de tipos: [tipo] null = "Todos". Se envuelve para
/// distinguir "elegi Todos" de "cerre la hoja sin elegir" (null).
class _EleccionTipo {
  const _EleccionTipo(this.tipo);

  final String? tipo;
}

/// Hoja con los 6 tipos de movimiento del backend.
class _HojaTipos extends StatelessWidget {
  const _HojaTipos({required this.actual});

  final String? actual;

  static const _tipos = [
    'entrada',
    'salida',
    'ajuste_positivo',
    'ajuste_negativo',
    'transferencia_salida',
    'transferencia_entrada',
  ];

  Widget _opcion(BuildContext context, String etiqueta, String? tipo) {
    final elegido = tipo == actual;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 22),
      title: Text(
        etiqueta,
        style: TextStyle(
          fontSize: 14.5,
          fontWeight: elegido ? FontWeight.w700 : FontWeight.w500,
          color: elegido ? AppColors.primary : AppColors.black,
        ),
      ),
      selected: elegido,
      selectedColor: AppColors.primary,
      trailing: elegido
          ? const Icon(Icons.check_rounded, size: 20, color: AppColors.primary)
          : null,
      onTap: () => Navigator.of(context).pop(_EleccionTipo(tipo)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.white,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(top: 12, bottom: 18),
                decoration: BoxDecoration(
                  color: AppColors.grey.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'KARDEX',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.6,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Tipo de movimiento',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                      color: AppColors.black,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  _opcion(context, 'Todos', null),
                  for (final tipo in _tipos)
                    _opcion(context, Formato.tipoMovimiento(tipo), tipo),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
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
