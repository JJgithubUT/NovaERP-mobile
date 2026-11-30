import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/auth/permisos.dart';
import '../../../core/config/app_colors.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/decimal.dart';
import '../../../core/utils/formato.dart';
import '../../../core/widgets/lista_paginada.dart';
import '../../../models/inventario.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/inventario_service.dart';
import 'chip_filtro.dart';
import 'mensajes_error.dart';
import 'selectores.dart';

/// HU63 - Consulta de stock actual y disponible.
///
/// Que hace: muestra las existencias del tenant con su stock FISICO, RESERVADO
/// y DISPONIBLE (disponible = fisico - reservado) en dos vistas que se eligen
/// arriba:
///   - "Por almacen" (la de arranque): una fila por producto y almacen, con
///     scroll infinito (`InventarioService.stockDisponible`).
///   - "Consolidado": una fila por producto con la suma de todos sus almacenes
///     y, al tocarla, el desglose por almacen. El backend no entrega totales
///     por producto: se piden todas las filas (`InventarioService.existencias`)
///     y se suman aqui con `Decimal`, nunca con `double`.
///
/// Los filtros por producto y almacen (selectores de la base, con los
/// descontinuados e inactivos incluidos: su historial tambien se consulta) y el
/// selector de vista viven FUERA de la lista, para no perderlos mientras carga
/// o falla. Con un producto elegido aparece sobre la lista la tarjeta "Total
/// del producto" (fisico, reservado y disponible sumados) en AMBAS vistas: en
/// la de almacenes sale de las propias filas cuando ya llegaron todas y, si el
/// producto ocupa mas de una pagina, de una carga completa de respaldo.
///
/// Los chips de filtro solo se ofrecen a quien puede leer productos y
/// almacenes (`inventario:productos:leer` / `inventario:almacenes:leer`): sin
/// ese permiso el selector respondia 403 apenas se abria.
///
/// Criterios (issue #9): muestra stock fisico, reservado y disponible, por
/// almacen y consolidado. Se sirve de una capa cacheada que se refresca con
/// cada movimiento relevante: la pantalla base llama a [StockTabState.recargar]
/// tras registrar un movimiento, un ajuste o una transferencia. Error de
/// consulta: "No fue posible consultar el stock del producto."
///
/// Contrato que usa InventarioScreen: la clase `StockTab` (sin parametros) con
/// su estado publico `StockTabState` y el metodo [StockTabState.recargar].
/// Conservar esos nombres.
///
/// La pestana conserva sus filtros, la vista elegida y el scroll al cambiar de
/// pestana (`AutomaticKeepAliveClientMixin`).
class StockTab extends StatefulWidget {
  const StockTab({super.key});

  @override
  State<StockTab> createState() => StockTabState();
}

// ------------------------------------------------------------- logica pura

/// Fisico, reservado y disponible sumados (con `Decimal`, sin redondeos).
class TotalesStock {
  const TotalesStock({
    required this.fisico,
    required this.reservado,
    required this.disponible,
  });

  final Decimal fisico;
  final Decimal reservado;
  final Decimal disponible;
}

/// Suma exacta de las existencias de [filas]. Sin filas, todo en cero.
TotalesStock sumarExistencias(Iterable<StockDisponible> filas) {
  var fisico = Decimal.cero;
  var reservado = Decimal.cero;
  var disponible = Decimal.cero;
  for (final fila in filas) {
    fisico += fila.cantidadDec;
    reservado += fila.reservadoDec;
    disponible += fila.disponibleDec;
  }
  return TotalesStock(
    fisico: fisico,
    reservado: reservado,
    disponible: disponible,
  );
}

/// Las existencias de UN producto en todos los almacenes donde aparece.
class StockConsolidado {
  const StockConsolidado({
    required this.sku,
    required this.producto,
    required this.totales,
    required this.almacenes,
  });

  final String sku;
  final String producto;
  final TotalesStock totales;

  /// El desglose: una fila por almacen, en el orden en que llegaron.
  final List<StockDisponible> almacenes;
}

/// Agrupa las filas por SKU (unico por producto en el tenant) y suma cada
/// grupo. Conserva el orden de llegada: el backend ya ordena por nombre de
/// producto y luego por almacen.
List<StockConsolidado> consolidarStock(Iterable<StockDisponible> filas) {
  final grupos = <String, List<StockDisponible>>{};
  for (final fila in filas) {
    (grupos[fila.sku] ??= <StockDisponible>[]).add(fila);
  }
  return [
    for (final grupo in grupos.entries)
      StockConsolidado(
        sku: grupo.key,
        producto: grupo.value.first.producto,
        totales: sumarExistencias(grupo.value),
        almacenes: List.unmodifiable(grupo.value),
      ),
  ];
}

// ----------------------------------------------------------------- pestana

enum _Vista { porAlmacen, consolidado }

/// Naranja oscuro para el texto de aviso: `AppColors.warning` (naranja claro)
/// no llega al contraste minimo de lectura sobre blanco; este supera 6:1.
const _colorAviso = Color(0xFF9A3412);

/// Fondo del desglose por almacen dentro de una fila consolidada.
const _fondoDesglose = Color(0xFFF7F7F7);

class StockTabState extends State<StockTab>
    with AutomaticKeepAliveClientMixin<StockTab> {
  static const _errorConsulta =
      'No fue posible consultar el stock del producto.';

  final _servicio = InventarioService();
  final _listaKey = GlobalKey<ListaPaginadaState<StockDisponible>>();

  Producto? _producto;
  Almacen? _almacen;
  _Vista _vista = _Vista.porAlmacen;
  bool _eligiendo = false;

  // Lo que ya trajo la lista "por almacen": con eso se suma el total del
  // producto sin pedir nada mas, mientras la lista haya llegado completa.
  List<StockDisponible>? _filasLista;
  int _totalLista = 0;

  // Carga completa (todas las paginas): la vista consolidada y el respaldo del
  // total cuando el producto no cabe en la primera pagina de la lista.
  List<StockDisponible>? _existencias;
  bool _cargandoExistencias = false;
  Object? _errorExistencias;

  // Sube con cada carga completa o al descartarla: una respuesta que llega con
  // otra generacion es de unos filtros anteriores y se ignora.
  int _generacion = 0;

  @override
  bool get wantKeepAlive => true;

  bool get _hayFiltros => _producto != null || _almacen != null;

  String get _mensajeVacio => _hayFiltros
      ? 'No hay existencias para los filtros elegidos.'
      : 'Aún no hay existencias registradas.';

  /// Vuelve a pedir los datos de la vista activa con los filtros vigentes. La
  /// llama la pantalla base tras registrar un movimiento, un ajuste o una
  /// transferencia (el stock cambio).
  void recargar() {
    if (!mounted) return;
    if (_vista == _Vista.consolidado) {
      _cargarExistencias();
      return;
    }
    // La carga completa que sirvio de respaldo ya no es vigente: si el producto
    // sigue sin caber en una pagina, la lista avisara y se vuelve a pedir.
    if (_existencias != null || _errorExistencias != null) {
      setState(_descartarExistencias);
    }
    _listaKey.currentState?.recargar();
  }

  void _descartarExistencias() {
    _generacion++;
    _existencias = null;
    _errorExistencias = null;
    _cargandoExistencias = false;
  }

  /// Todas las filas que cumplen los filtros (todas las paginas).
  ///
  /// Con [conservar] (deslizar para actualizar) lo que ya se ve se queda hasta
  /// que llegan los datos nuevos.
  Future<void> _cargarExistencias({bool conservar = false}) async {
    if (!mounted) return;
    final generacion = ++_generacion;
    setState(() {
      if (!conservar) _existencias = null;
      _errorExistencias = null;
      _cargandoExistencias = true;
    });
    try {
      final filas = await _servicio.existencias(
        productoId: _producto?.id,
        almacenId: _almacen?.id,
      );
      if (!mounted || generacion != _generacion) return;
      setState(() {
        _existencias = filas;
        _cargandoExistencias = false;
      });
    } catch (error) {
      // Se atrapa todo (no solo ApiException): la vista nunca debe quedarse
      // girando.
      if (!mounted || generacion != _generacion) return;
      setState(() {
        _existencias = null;
        _errorExistencias = error;
        _cargandoExistencias = false;
      });
    }
  }

  /// Cambia un filtro y vuelve a pedir lo que se ve.
  void _aplicarFiltro(void Function() cambio) {
    setState(() {
      cambio();
      _descartarExistencias();
      _filasLista = null;
      _totalLista = 0;
    });
    if (_vista == _Vista.consolidado) {
      _cargarExistencias();
    } else {
      // La lista lee los filtros del estado al pedir cada pagina.
      _listaKey.currentState?.recargar();
    }
  }

  void _cambiarVista(_Vista nueva) {
    if (nueva == _vista) return;
    setState(() {
      _vista = nueva;
      _descartarExistencias();
      _filasLista = null;
      _totalLista = 0;
    });
    // La lista por almacen se construye de nuevo y pide sola su primera
    // pagina; la consolidada necesita todas las filas.
    if (nueva == _Vista.consolidado) _cargarExistencias();
  }

  Future<void> _elegirProducto() async {
    if (_eligiendo) return;
    _eligiendo = true;
    final elegido = await elegirProducto(context, soloActivos: false);
    _eligiendo = false;
    if (!mounted || elegido == null || elegido.id == _producto?.id) return;
    _aplicarFiltro(() => _producto = elegido);
  }

  Future<void> _elegirAlmacen() async {
    if (_eligiendo) return;
    _eligiendo = true;
    final elegido = await elegirAlmacen(
      context,
      titulo: 'Filtrar por almacén',
      soloActivos: false,
    );
    _eligiendo = false;
    if (!mounted || elegido == null || elegido.id == _almacen?.id) return;
    _aplicarFiltro(() => _almacen = elegido);
  }

  /// La lista por almacen avisa con todo lo acumulado y el total que declara
  /// el servidor tras cada pagina (o al recargarse).
  void _alCargarLista(List<StockDisponible> acumulado, int total) {
    if (!mounted || _vista != _Vista.porAlmacen) return;
    // Si lo acumulado no crecio, la lista volvio a la primera pagina (deslizar
    // para actualizar, reintentar): la carga completa de respaldo ya no vale.
    final volvioAEmpezar = acumulado.length <= (_filasLista?.length ?? 0);
    setState(() {
      if (volvioAEmpezar) _descartarExistencias();
      _filasLista = acumulado;
      _totalLista = total;
    });
    final incompleta = acumulado.length < total;
    if (_producto != null &&
        incompleta &&
        _existencias == null &&
        !_cargandoExistencias &&
        _errorExistencias == null) {
      _cargarExistencias();
    }
  }

  /// Filas sobre las que se suma el "Total del producto", o null si todavia no
  /// estan.
  List<StockDisponible>? get _filasDelTotal {
    if (_vista == _Vista.consolidado) return _existencias;
    final lista = _filasLista;
    if (lista != null && lista.length >= _totalLista) return lista;
    return _existencias;
  }

  String _alcance(Producto producto, List<StockDisponible> filas) {
    final almacen = _almacen;
    if (almacen != null) return '${producto.nombre} · ${almacen.nombre}';
    final cuantos = filas.map((f) => f.almacen).toSet().length;
    if (cuantos == 0) return '${producto.nombre} · sin existencias registradas';
    return '${producto.nombre} · ${_textoAlmacenes(cuantos)}';
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // obligatorio con AutomaticKeepAliveClientMixin

    // Los selectores de producto y de almacen consultan los catalogos: sin su
    // permiso de lectura responderian 403 al abrirse, asi que no se ofrecen.
    final sesion = context.watch<AuthProvider>();
    final verProductos = sesion.puede(Permisos.productosLeer);
    final verAlmacenes = sesion.puede(Permisos.almacenesLeer);

    // Los filtros y el selector de vista viven FUERA de la lista: dentro, cada
    // consulta los reconstruiria y no se verian mientras carga o falla.
    return Column(
      children: [
        if (verProductos || verAlmacenes)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (verProductos)
                    ChipFiltro(
                      icono: Icons.inventory_2_outlined,
                      marcador: 'Todos los productos',
                      valor: _producto?.nombre,
                      onTap: _elegirProducto,
                      onLimpiar: () => _aplicarFiltro(() => _producto = null),
                    ),
                  if (verAlmacenes)
                    ChipFiltro(
                      icono: Icons.warehouse_outlined,
                      marcador: 'Todos los almacenes',
                      valor: _almacen?.nombre,
                      onTap: _elegirAlmacen,
                      onLimpiar: () => _aplicarFiltro(() => _almacen = null),
                    ),
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: SegmentedButton<_Vista>(
            // A todo el ancho: las dos vistas se alcanzan igual de bien con el
            // pulgar de cualquier mano.
            expandedInsets: EdgeInsets.zero,
            segments: const [
              ButtonSegment(
                value: _Vista.porAlmacen,
                label: Text('Por almacén'),
                tooltip: 'Una fila por producto y almacén',
              ),
              ButtonSegment(
                value: _Vista.consolidado,
                label: Text('Consolidado'),
                tooltip: 'Una fila por producto con la suma de sus almacenes',
              ),
            ],
            selected: {_vista},
            onSelectionChanged: (seleccion) => _cambiarVista(seleccion.first),
            style: SegmentedButton.styleFrom(
              backgroundColor: AppColors.white,
              foregroundColor: AppColors.black,
              selectedBackgroundColor: AppColors.primary,
              selectedForegroundColor: AppColors.white,
              side: BorderSide(color: AppColors.grey.withValues(alpha: 0.45)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              // Parte del estilo del tema (no de uno vacio) para conservar la
              // tipografia de la app.
              textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        _tarjetaTotal(),
        Expanded(
          child: _vista == _Vista.porAlmacen
              ? _listaPorAlmacen()
              : _vistaConsolidada(),
        ),
      ],
    );
  }

  /// "Total del producto": solo con un producto elegido.
  Widget _tarjetaTotal() {
    final producto = _producto;
    if (producto == null) return const SizedBox.shrink();

    final filas = _filasDelTotal;
    if (filas != null) {
      return _TarjetaTotal(
        alcance: _alcance(producto, filas),
        totales: sumarExistencias(filas),
      );
    }
    // Solo la vista por almacen explica aqui la carga de respaldo; en la
    // consolidada el cuerpo ya muestra su propia carga o su error.
    if (_vista == _Vista.porAlmacen) {
      if (_cargandoExistencias) {
        return _TarjetaTotal(alcance: producto.nombre, cargando: true);
      }
      if (_errorExistencias != null) {
        return _TarjetaTotal(
          alcance: producto.nombre,
          error: _errorConsulta,
          onReintentar: _cargarExistencias,
        );
      }
    }
    return const SizedBox.shrink();
  }

  Widget _listaPorAlmacen() {
    return ListaPaginada<StockDisponible>(
      // La GlobalKey va como `key`: asi recargar() llega a la lista.
      key: _listaKey,
      cargar: (pagina) => _servicio.stockDisponible(
        pagina: pagina,
        productoId: _producto?.id,
        almacenId: _almacen?.id,
      ),
      onDatosCargados: _alCargarLista,
      mensajeError: _errorConsulta,
      causaDelError: causaDeError,
      mensajeVacio: _mensajeVacio,
      iconoVacio: Icons.inventory_outlined,
      // Cada fila es una tarjeta con su margen: sin lineas entre ellas. El
      // boton flotante de la pantalla base taparia la ultima fila.
      separador: false,
      padding: const EdgeInsets.only(top: 4, bottom: 88),
      itemBuilder: (contexto, fila) => _FilaStock(fila: fila),
    );
  }

  Widget _vistaConsolidada() {
    final error = _errorExistencias;
    if (error != null) {
      return _Desplazable(
        hijo: _EstadoConsulta.deError(
          error,
          criterio: _errorConsulta,
          onReintentar: _cargarExistencias,
        ),
      );
    }

    final filas = _existencias;
    if (filas == null) return const _Cargando();

    final grupos = consolidarStock(filas);
    if (grupos.isEmpty) {
      return _Desplazable(
        onRefresh: () => _cargarExistencias(conservar: true),
        hijo: _EstadoConsulta(
          icono: Icons.inventory_outlined,
          titulo: _mensajeVacio,
        ),
      );
    }

    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: () => _cargarExistencias(conservar: true),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 4, bottom: 88),
        itemCount: grupos.length,
        separatorBuilder: (_, _) => const SizedBox.shrink(),
        itemBuilder: (contexto, indice) => _FilaConsolidada(
          key: ValueKey('consolidado-${grupos[indice].sku}'),
          grupo: grupos[indice],
          // Con un solo producto el desglose es lo que se vino a ver.
          expandida: grupos.length == 1,
        ),
      ),
    );
  }
}

// -------------------------------------------------------------------- textos

String _textoAlmacenes(int cuantos) =>
    cuantos == 1 ? '1 almacén' : '$cuantos almacenes';

String _cantidad(Decimal valor) => Formato.cantidad(valor.toString());

/// Lo que lee un lector de pantalla para las tres cifras de una existencia.
String _lecturaCifras(TotalesStock t) =>
    'Disponible ${_cantidad(t.disponible)}'
    '${t.disponible.esPositivo ? '' : ', sin disponible'}. '
    'Físico ${_cantidad(t.fisico)}. Reservado ${_cantidad(t.reservado)}.';

// -------------------------------------------------------------------- filas

/// Una existencia en un almacen: producto, SKU y almacen a la izquierda; a la
/// derecha el disponible en grande y, debajo, el fisico y el reservado (los dos
/// siempre visibles).
class _FilaStock extends StatelessWidget {
  const _FilaStock({required this.fila});

  final StockDisponible fila;

  @override
  Widget build(BuildContext context) {
    final totales = sumarExistencias([fila]);

    return _TarjetaFila(
      child: Semantics(
        label:
            '${fila.producto}, SKU ${fila.sku}, almacén ${fila.almacen}. '
            '${_lecturaCifras(totales)}',
        child: ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        fila.producto,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.black,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${fila.sku} · ${fila.almacen}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 176),
                  child: _CifrasStock(totales: totales),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Columna derecha de una existencia: disponible, su rotulo y debajo el fisico
/// y el reservado. Con disponible cero o negativo el rotulo pasa a "Sin
/// disponible" y el numero toma el color de aviso.
class _CifrasStock extends StatelessWidget {
  const _CifrasStock({required this.totales, this.compacta = false});

  final TotalesStock totales;

  /// En el desglose por almacen (dentro de una fila consolidada) el numero es
  /// un poco menor para que el total del producto siga mandando.
  final bool compacta;

  @override
  Widget build(BuildContext context) {
    final sin = !totales.disponible.esPositivo;
    final aviso = sin ? _colorAviso : AppColors.black;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(
            _cantidad(totales.disponible),
            style: TextStyle(
              fontSize: compacta ? 16 : 19,
              fontWeight: FontWeight.w800,
              color: aviso,
            ),
          ),
        ),
        Text(
          sin ? 'Sin disponible' : 'Disponible',
          style: TextStyle(
            fontSize: 12,
            fontWeight: sin ? FontWeight.w700 : FontWeight.w500,
            color: sin ? _colorAviso : AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Físico ${_cantidad(totales.fisico)} · '
          'Reservado ${_cantidad(totales.reservado)}',
          textAlign: TextAlign.end,
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
      ],
    );
  }
}

/// Vista consolidada: un producto con la suma de sus almacenes; al tocarla se
/// despliega el desglose.
class _FilaConsolidada extends StatelessWidget {
  const _FilaConsolidada({
    super.key,
    required this.grupo,
    required this.expandida,
  });

  final StockConsolidado grupo;
  final bool expandida;

  @override
  Widget build(BuildContext context) {
    return _TarjetaFila(
      child: ExpansionTile(
        initiallyExpanded: expandida,
        tilePadding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        childrenPadding: EdgeInsets.zero,
        shape: const Border(),
        collapsedShape: const Border(),
        iconColor: AppColors.primary,
        collapsedIconColor: AppColors.textSecondary,
        title: Semantics(
          label:
              '${grupo.producto}, SKU ${grupo.sku}, '
              '${_textoAlmacenes(grupo.almacenes.length)}. '
              '${_lecturaCifras(grupo.totales)}',
          child: ExcludeSemantics(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        grupo.producto,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.black,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${grupo.sku} · ${_textoAlmacenes(grupo.almacenes.length)}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 164),
                  child: _CifrasStock(totales: grupo.totales),
                ),
              ],
            ),
          ),
        ),
        children: [
          ColoredBox(
            color: _fondoDesglose,
            child: Column(
              children: [
                for (final fila in grupo.almacenes) _FilaDesglose(fila: fila),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Una linea del desglose de una fila consolidada: el almacen y sus cifras.
class _FilaDesglose extends StatelessWidget {
  const _FilaDesglose({required this.fila});

  final StockDisponible fila;

  @override
  Widget build(BuildContext context) {
    final totales = sumarExistencias([fila]);

    return Semantics(
      label: 'Almacén ${fila.almacen}. ${_lecturaCifras(totales)}',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(32, 10, 16, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  fila.almacen,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.black,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 176),
                child: _CifrasStock(totales: totales, compacta: true),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ tarjeta

/// "Total del producto": fisico, reservado y disponible sumados.
class _TarjetaTotal extends StatelessWidget {
  const _TarjetaTotal({
    required this.alcance,
    this.totales,
    this.cargando = false,
    this.error,
    this.onReintentar,
  });

  /// De que es el total: "Producto · 3 almacenes".
  final String alcance;
  final TotalesStock? totales;
  final bool cargando;
  final String? error;
  final VoidCallback? onReintentar;

  @override
  Widget build(BuildContext context) {
    final t = totales;

    final Widget cuerpo;
    if (t != null) {
      final sin = !t.disponible.esPositivo;
      cuerpo = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _Cifra(valor: _cantidad(t.fisico), rotulo: 'Físico'),
          ),
          Expanded(
            child: _Cifra(valor: _cantidad(t.reservado), rotulo: 'Reservado'),
          ),
          Expanded(
            child: _Cifra(
              valor: _cantidad(t.disponible),
              rotulo: sin ? 'Sin disponible' : 'Disponible',
              destacada: true,
              aviso: sin,
            ),
          ),
        ],
      );
    } else if (cargando) {
      cuerpo = const Row(
        children: [
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.primary,
            ),
          ),
          SizedBox(width: 10),
          Text(
            'Calculando total…',
            style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
          ),
        ],
      );
    } else {
      cuerpo = Row(
        children: [
          Expanded(
            child: Text(
              error ?? '',
              style: const TextStyle(fontSize: 13, color: AppColors.black),
            ),
          ),
          TextButton(
            onPressed: onReintentar,
            style: TextButton.styleFrom(foregroundColor: AppColors.primary),
            child: const Text('Reintentar'),
          ),
        ],
      );
    }

    final contenido = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'TOTAL DEL PRODUCTO',
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.4,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          alcance,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 10),
        cuerpo,
      ],
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Material(
        color: AppColors.white,
        elevation: 2,
        shadowColor: AppColors.black.withValues(alpha: 0.25),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: t == null
              ? contenido
              : Semantics(
                  container: true,
                  label: 'Total del producto. $alcance. ${_lecturaCifras(t)}',
                  child: ExcludeSemantics(child: contenido),
                ),
        ),
      ),
    );
  }
}

class _Cifra extends StatelessWidget {
  const _Cifra({
    required this.valor,
    required this.rotulo,
    this.destacada = false,
    this.aviso = false,
  });

  final String valor;
  final String rotulo;
  final bool destacada;
  final bool aviso;

  @override
  Widget build(BuildContext context) {
    final color = aviso
        ? _colorAviso
        : (destacada ? AppColors.primary : AppColors.black);

    return Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            valor,
            style: TextStyle(
              fontSize: destacada ? 21 : 18,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          rotulo,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12,
            fontWeight: aviso ? FontWeight.w700 : FontWeight.w500,
            color: aviso ? _colorAviso : AppColors.textSecondary,
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ estados

class _Cargando extends StatelessWidget {
  const _Cargando();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: CircularProgressIndicator(
        color: AppColors.primary,
        semanticsLabel: 'Consultando el stock',
      ),
    );
  }
}

/// Mensaje centrado (vacio o error) con su icono y, si hace falta, el boton
/// para reintentar. Mismo aspecto que el de `ListaPaginada`, que no se puede
/// reutilizar porque es privado de ese archivo.
class _EstadoConsulta extends StatelessWidget {
  const _EstadoConsulta({
    required this.icono,
    required this.titulo,
    this.detalle,
    this.causa,
    this.onReintentar,
  });

  final IconData icono;
  final String titulo;
  final String? detalle;
  final String? causa;
  final VoidCallback? onReintentar;

  /// El estado de un fallo: sin permiso (403) no se reintenta; lo demas lleva
  /// el mensaje del criterio, la causa que explica el servidor y "Reintentar".
  factory _EstadoConsulta.deError(
    Object error, {
    required String criterio,
    required VoidCallback onReintentar,
  }) {
    if (error is ApiException && error.esPermisoDenegado) {
      return _EstadoConsulta(
        icono: Icons.lock_outline,
        titulo: 'Sin permiso para ver esto',
        // El texto de la base ya lleva la tilde que el servidor omite.
        detalle: causaDeError(error),
      );
    }
    return _EstadoConsulta(
      icono: Icons.cloud_off_outlined,
      titulo: 'No se pudo cargar',
      detalle: criterio,
      causa: error is ApiException ? causaDeError(error) : null,
      onReintentar: onReintentar,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: AppColors.grey.withValues(alpha: 0.10),
              shape: BoxShape.circle,
            ),
            child: Icon(icono, size: 28, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 16),
          Text(
            titulo,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: AppColors.black,
            ),
          ),
          if (detalle != null) ...[
            const SizedBox(height: 8),
            Text(
              detalle!,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, color: AppColors.black),
            ),
          ],
          if (causa != null) ...[
            const SizedBox(height: 6),
            Text(
              causa!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
              ),
            ),
          ],
          if (onReintentar != null) ...[
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: onReintentar,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primary,
                backgroundColor: AppColors.white,
                minimumSize: const Size(0, 44),
                side: BorderSide(
                  color: AppColors.primary.withValues(alpha: 0.35),
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text('Reintentar'),
            ),
          ],
        ],
      ),
    );
  }
}

/// Centra [hijo] en el espacio disponible y deja que se desplace si no cabe
/// (pantalla baja o letra grande). Con [onRefresh] tambien se puede deslizar
/// hacia abajo para actualizar aunque el contenido sea corto.
class _Desplazable extends StatelessWidget {
  const _Desplazable({required this.hijo, this.onRefresh});

  final Widget hijo;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final contenido = LayoutBuilder(
      builder: (contexto, restricciones) => SingleChildScrollView(
        physics: onRefresh == null
            ? null
            : const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: restricciones.maxHeight),
          child: Center(child: hijo),
        ),
      ),
    );
    if (onRefresh == null) return contenido;
    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: onRefresh!,
      child: contenido,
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
