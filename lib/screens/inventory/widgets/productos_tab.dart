import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LengthLimitingTextInputFormatter;
import 'package:provider/provider.dart';

import '../../../core/auth/permisos.dart';
import '../../../core/config/app_colors.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/decimal.dart';
import '../../../core/utils/formato.dart';
import '../../../core/widgets/lista_paginada.dart';
import '../../../models/inventario.dart';
import '../../../models/paginado.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/inventario_service.dart';
import '../detalle_producto.dart';
import 'mensajes_error.dart';

/// HU58 - Consulta del catalogo de productos.
///
/// Pestana "Productos" de Inventario: lista paginada (20 por pagina, la pide el
/// servidor y la limita al tenant del usuario) con buscador por SKU o nombre y
/// dos grupos de filtros FUERA de la lista, para que sigan a la vista mientras
/// carga o si la consulta falla:
///
///   Estado       -> Activos (por defecto) / Descontinuados / Todos. Se manda
///                   al backend (`activo=true|false`; "Todos" no manda nada).
///   Existencias  -> Todas / Con existencias / Sin existencias / Bajo el minimo.
///                   Solo con `inventario:stock:leer`. El backend NO filtra por
///                   stock (`/productos/` no trae existencias), asi que con
///                   cualquier valor distinto de "Todas" la pestana descarga el
///                   catalogo que cumple la busqueda y el estado (todas las
///                   paginas) y todo el stock, suma por SKU y filtra y pagina en
///                   el dispositivo. Ver [CatalogoConExistencias].
///
/// Cada fila muestra nombre, SKU, precio de venta, stock minimo y, si esta dado
/// de baja, la insignia "Descontinuado" (con texto, no solo color). El costo de
/// referencia solo se ve con `AuthProvider.veCostos`; el precio lo ve todo el
/// que lee el catalogo. Con un filtro de existencias la fila agrega el
/// disponible ("Disp. 35", o "Disp. 3 de 8" si hay reservado). Sobre la lista
/// va el total ("77 productos"). Tocar una fila abre la ficha
/// ([abrirDetalleProducto]); si algo cambio (edicion o baja) se recarga.
///
/// Criterios (issue #18):
///  - CA1 estado: filtro "Estado". Stock disponible: filtro "Existencias"
///    (en el dispositivo; el backend no lo ofrece). Segregacion de precio y
///    costo: el costo solo con `veCostos` (el backend manda ambos a todos).
///    Categoria: NO existe en el modelo del backend, por eso no hay filtro.
///  - CA2 aislamiento por tenant (lo impone el backend con el JWT) y
///    paginacion (scroll infinito, 20 por pagina).
///  - CA3 campos distintos para Ventas y Compras "segun configuracion": el
///    backend no tiene tal configuracion; la app solo distingue el costo.
///  - CA4 error de consulta: "No fue posible recuperar el catálogo de
///    productos." (tambien si falla la descarga del modo existencias).
///
/// "Bajo el minimo" compara la existencia FISICA total del producto (suma de
/// todos sus almacenes) contra su stock minimo; las alertas del backend y la
/// ficha comparan por almacen. Un producto sin movimientos tiene existencia 0.
///
/// Las existencias son la foto del momento de la descarga: un movimiento, un
/// ajuste o una transferencia registrados despues no se reflejan en "Disp."
/// hasta deslizar para actualizar o llamar a `recargar` (InventarioScreen solo
/// recarga stock, kardex y alertas tras una operacion).
///
/// Contrato que usa InventarioScreen: la clase `ProductosTab` con su estado
/// publico `ProductosTabState` y el metodo `recargar`. Conservar esos nombres.
class ProductosTab extends StatefulWidget {
  const ProductosTab({super.key, this.abrirFicha});

  /// Solo para pruebas: reemplaza [abrirDetalleProducto] para comprobar que la
  /// pestana se recarga (o no) al volver de la ficha sin depender de las
  /// acciones de edicion y baja, que viven en otros archivos.
  @visibleForTesting
  final Future<bool> Function(BuildContext contexto, Producto producto)?
  abrirFicha;

  @override
  State<ProductosTab> createState() => ProductosTabState();
}

class ProductosTabState extends State<ProductosTab>
    with AutomaticKeepAliveClientMixin<ProductosTab> {
  /// Pausa tras la ultima tecla antes de consultar: sin ella cada letra seria
  /// una peticion.
  static const _esperaBusqueda = Duration(milliseconds: 350);

  /// Mensaje del criterio CA4 (con su punto final).
  static const _errorConsulta =
      'No fue posible recuperar el catálogo de productos.';

  final _servicio = InventarioService();
  late final _catalogoLocal = CatalogoConExistencias(servicio: _servicio);
  final _listaKey = GlobalKey<ListaPaginadaState<FilaCatalogo>>();
  final _busquedaController = TextEditingController();
  Timer? _temporizador;

  String _busqueda = '';
  EstadoCatalogo _estado = EstadoCatalogo.activos;
  FiltroExistencias _existencias = FiltroExistencias.todas;

  /// Total que declara la consulta vigente (null mientras llega o si fallo).
  int? _total;

  /// Con true, la proxima carga de la primera pagina puede usar la copia del
  /// catalogo ya descargada. Solo lo pide el cambio entre filtros de
  /// existencias; recargar, reintentar y deslizar para actualizar la descartan.
  bool _reutilizarCopia = false;

  /// Resultado filtrado de la ultima carga del modo existencias: de aqui salen
  /// las paginas 2 en adelante. [_secuenciaLocal] descarta una descarga lenta
  /// que termina despues de otra mas reciente.
  List<FilaCatalogo>? _filasLocales;
  int _secuenciaLocal = 0;

  bool _abriendoFicha = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _temporizador?.cancel();
    _busquedaController.dispose();
    super.dispose();
  }

  /// Vuelve a pedir la primera pagina con la busqueda y los filtros vigentes.
  /// La llama InventarioScreen tras registrar un producto y la propia pestana
  /// al volver de la ficha con cambios. Descarta lo que el modo existencias
  /// tuviera guardado.
  void recargar() {
    _catalogoLocal.descartar();
    _filasLocales = null;
    // El total viejo no debe quedar sobre una lista que se vacia o que falla.
    if (mounted && _total != null) setState(() => _total = null);
    _recargarLista();
  }

  void _recargarLista({bool reutilizarCopia = false}) {
    // `recargar` de la lista llama a `cargar` de inmediato: el indicador solo
    // vale para esa llamada.
    _reutilizarCopia = reutilizarCopia;
    _listaKey.currentState?.recargar();
    _reutilizarCopia = false;
  }

  // ----------------------------------------------------------------- consulta

  Future<Paginado<FilaCatalogo>> _cargarPagina(int pagina) async {
    try {
      return _existencias == FiltroExistencias.todas
          ? await _paginaDelServidor(pagina)
          : await _paginaLocal(pagina);
    } catch (e) {
      // Los fallos los atrapa la lista: el de la red o el servidor muestra el
      // criterio con su causa, y cualquier otro (una respuesta que no se pudo
      // leer) el criterio solo, siempre con su "Reintentar". No se fabrica aqui
      // una `ApiException`: sin estado HTTP pasaria por "sin conexion". Solo se
      // deja constancia para depurar.
      if (e is! ApiException) {
        debugPrint('ProductosTab: error inesperado al consultar: $e');
      }
      rethrow;
    }
  }

  Future<Paginado<FilaCatalogo>> _paginaDelServidor(int pagina) async {
    final lote = await _servicio.productos(
      pagina: pagina,
      busqueda: _busqueda.isEmpty ? null : _busqueda,
      soloActivos: _estado.soloActivos,
    );
    return Paginado(
      total: lote.total,
      pagina: lote.pagina,
      tamanoPagina: lote.tamanoPagina,
      numeroPaginas: lote.numeroPaginas,
      elementos: [for (final p in lote.elementos) FilaCatalogo(p)],
    );
  }

  Future<Paginado<FilaCatalogo>> _paginaLocal(int pagina) async {
    var filas = pagina == 1 ? null : _filasLocales;
    if (filas == null) {
      final secuencia = ++_secuenciaLocal;
      final datos = await _catalogoLocal.obtener(
        busqueda: _busqueda.isEmpty ? null : _busqueda,
        soloActivos: _estado.soloActivos,
        reutilizar: _reutilizarCopia,
      );
      filas = filtrarPorExistencias(
        datos.productos,
        datos.existencias,
        _existencias,
      );
      if (secuencia == _secuenciaLocal) _filasLocales = filas;
    }
    return paginarLocal(filas, pagina);
  }

  void _alCargarDatos(List<FilaCatalogo> acumulado, int total) {
    if (!mounted || _total == total) return;
    setState(() => _total = total);
  }

  // ---------------------------------------------------------- busqueda y filtros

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
    setState(() {
      _busqueda = limpio;
      _total = null;
    });
    _recargarLista();
  }

  void _limpiarBusqueda() {
    _temporizador?.cancel();
    _busquedaController.clear();
    setState(() {});
    _aplicarBusqueda('');
  }

  void _elegirEstado(EstadoCatalogo estado) {
    if (estado == _estado) return;
    setState(() {
      _estado = estado;
      _total = null;
    });
    _recargarLista();
  }

  void _elegirExistencias(FiltroExistencias filtro) {
    if (filtro == _existencias) return;
    setState(() {
      _existencias = filtro;
      _total = null;
    });
    // Entre filtros de existencias el catalogo y el stock ya descargados
    // sirven: solo cambia lo que se muestra.
    _recargarLista(reutilizarCopia: true);
  }

  Future<void> _abrirFicha(Producto producto) async {
    // Dos toques seguidos abririan dos fichas.
    if (_abriendoFicha) return;
    _abriendoFicha = true;
    try {
      final abrir = widget.abrirFicha ?? abrirDetalleProducto;
      final huboCambios = await abrir(context, producto);
      if (!mounted) return;
      if (huboCambios) recargar();
    } finally {
      _abriendoFicha = false;
    }
  }

  // -------------------------------------------------------------------- vista

  @override
  Widget build(BuildContext context) {
    super.build(context); // obligatorio con AutomaticKeepAliveClientMixin
    final auth = context.watch<AuthProvider>();
    final puedeVerStock = auth.puede(Permisos.stockLeer);
    final veCostos = auth.veCostos;

    if (!puedeVerStock && _existencias != FiltroExistencias.todas) {
      // Perdio el permiso con un filtro de existencias puesto: sin las pastillas
      // no habria como quitarlo. Se vuelve al listado normal.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _existencias == FiltroExistencias.todas) return;
        setState(() {
          _existencias = FiltroExistencias.todas;
          _total = null;
        });
        _recargarLista();
      });
    }

    // El buscador y los filtros viven FUERA de la lista: dentro de ella no se
    // verian mientras carga ni si la consulta falla, y cada busqueda
    // reconstruiria el campo de texto y le quitaria el foco.
    return Column(
      // A todo el ancho: con el centrado de siempre, una fila de pastillas que
      // cabe entera (la de estado) quedaria en medio y no al margen izquierdo.
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: TextField(
            controller: _busquedaController,
            textInputAction: TextInputAction.search,
            autocorrect: false,
            enableSuggestions: false,
            // El SKU y el nombre no pasan de 200 caracteres: una busqueda mas
            // larga nunca encontraria nada.
            inputFormatters: [LengthLimitingTextInputFormatter(200)],
            decoration: InputDecoration(
              hintText: 'Buscar por SKU o nombre',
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
        // Un solo carrusel horizontal: primero el estado y, tras una linea
        // divisoria, las existencias. Ocupa un renglon en vez de dos.
        _CarruselFiltros(
          grupos: [
            _GrupoPastillas<EstadoCatalogo>(
              rotulo: 'Filtrar por estado',
              opciones: {for (final e in EstadoCatalogo.values) e: e.etiqueta},
              elegida: _estado,
              alElegir: _elegirEstado,
            ),
            if (puedeVerStock)
              _GrupoPastillas<FiltroExistencias>(
                rotulo: 'Filtrar por existencias',
                opciones: {
                  for (final f in FiltroExistencias.values) f: f.etiqueta,
                },
                elegida: _existencias,
                alElegir: _elegirExistencias,
              ),
          ],
        ),
        _Resumen(total: _total),
        Expanded(
          child: ListaPaginada<FilaCatalogo>(
            key: _listaKey,
            cargar: _cargarPagina,
            mensajeError: _errorConsulta,
            causaDelError: causaDeError,
            mensajeVacio: mensajeVacioDelCatalogo(
              busqueda: _busqueda,
              estado: _estado,
              existencias: puedeVerStock
                  ? _existencias
                  : FiltroExistencias.todas,
            ),
            iconoVacio: _busqueda.isEmpty
                ? Icons.inventory_2_outlined
                : Icons.search_off,
            // Cada fila es una tarjeta con su margen: sin lineas entre ellas. El
            // boton flotante tapa la ultima fila si no se deja margen.
            separador: false,
            padding: const EdgeInsets.only(top: 4, bottom: 88),
            onDatosCargados: _alCargarDatos,
            itemBuilder: (contexto, fila) => _FilaProducto(
              fila: fila,
              veCostos: veCostos,
              onAbrir: () => _abrirFicha(fila.producto),
            ),
          ),
        ),
      ],
    );
  }
}

// =====================================================================
// Logica sin Flutter: filtro por existencias y paginacion en el dispositivo
// =====================================================================

/// Filtro "Estado" del catalogo.
enum EstadoCatalogo {
  activos('Activos', true),
  descontinuados('Descontinuados', false),
  todos('Todos', null);

  const EstadoCatalogo(this.etiqueta, this.soloActivos);

  final String etiqueta;

  /// Lo que se manda como `activo`; null = no se manda (activos y descontinuados).
  final bool? soloActivos;
}

/// Filtro "Existencias" del catalogo (se calcula en el dispositivo).
enum FiltroExistencias {
  todas('Todas'),
  conExistencias('Con existencias'),
  sinExistencias('Sin existencias'),
  bajoMinimo('Bajo el mínimo');

  const FiltroExistencias(this.etiqueta);

  final String etiqueta;
}

/// Existencia de un producto sumada en todos sus almacenes.
class ExistenciasProducto {
  const ExistenciasProducto({required this.fisico, required this.disponible});

  /// El producto no tiene filas de stock: nunca se ha movido.
  static final ExistenciasProducto ninguna = ExistenciasProducto(
    fisico: Decimal.cero,
    disponible: Decimal.cero,
  );

  /// Existencia fisica (lo que hay en los almacenes).
  final Decimal fisico;

  /// Fisico menos lo reservado por pedidos.
  final Decimal disponible;
}

/// Una fila del catalogo: el producto y, en el modo existencias, su stock.
class FilaCatalogo {
  const FilaCatalogo(this.producto, [this.existencias]);

  final Producto producto;
  final ExistenciasProducto? existencias;
}

/// Suma fisico y disponible de todos los almacenes de cada producto. El stock
/// no trae el id del producto sino su SKU, y por eso la llave es el SKU. Un
/// producto sin filas no aparece en el mapa.
Map<String, ExistenciasProducto> sumarExistenciasPorSku(
  Iterable<StockDisponible> filas,
) {
  final porSku = <String, ExistenciasProducto>{};
  for (final fila in filas) {
    final previo = porSku[fila.sku];
    porSku[fila.sku] = ExistenciasProducto(
      fisico: (previo?.fisico ?? Decimal.cero) + fila.cantidadDec,
      disponible: (previo?.disponible ?? Decimal.cero) + fila.disponibleDec,
    );
  }
  return porSku;
}

/// Si [producto] cumple [filtro] segun sus [existencias] (null = sin filas de
/// stock, equivale a cero).
///
///  - con existencias: disponible mayor que cero;
///  - sin existencias: disponible cero o menos (incluye los sin movimientos y
///    los que tienen todo reservado);
///  - bajo el minimo: tiene stock minimo (mayor que cero) y la existencia
///    fisica total es igual o menor a el.
bool cumpleFiltroExistencias(
  Producto producto,
  ExistenciasProducto? existencias,
  FiltroExistencias filtro,
) {
  final fisico = existencias?.fisico ?? Decimal.cero;
  final disponible = existencias?.disponible ?? Decimal.cero;
  return switch (filtro) {
    FiltroExistencias.todas => true,
    FiltroExistencias.conExistencias => disponible.esPositivo,
    FiltroExistencias.sinExistencias => !disponible.esPositivo,
    FiltroExistencias.bajoMinimo =>
      producto.stockMinimoDec.esPositivo && fisico <= producto.stockMinimoDec,
  };
}

/// Los productos que cumplen [filtro], en el mismo orden del catalogo, cada uno
/// con su existencia (ceros si no tiene filas de stock).
List<FilaCatalogo> filtrarPorExistencias(
  List<Producto> productos,
  Map<String, ExistenciasProducto> existencias,
  FiltroExistencias filtro,
) {
  final filas = <FilaCatalogo>[];
  for (final producto in productos) {
    final suyas = existencias[producto.sku];
    if (cumpleFiltroExistencias(producto, suyas, filtro)) {
      filas.add(FilaCatalogo(producto, suyas ?? ExistenciasProducto.ninguna));
    }
  }
  return filas;
}

/// Corta [elementos] en paginas de [tamano] y devuelve la [pagina] pedida (desde
/// 1) con el mismo sobre que el backend, para seguir usando `ListaPaginada`.
Paginado<T> paginarLocal<T>(List<T> elementos, int pagina, {int tamano = 20}) {
  final numeroPaginas = elementos.isEmpty
      ? 1
      : (elementos.length + tamano - 1) ~/ tamano;
  final numero = pagina < 1 ? 1 : pagina;
  final inicio = (numero - 1) * tamano;
  final fin = inicio + tamano > elementos.length
      ? elementos.length
      : inicio + tamano;
  return Paginado(
    total: elementos.length,
    pagina: numero,
    tamanoPagina: tamano,
    numeroPaginas: numeroPaginas,
    elementos: inicio >= elementos.length
        ? <T>[]
        : elementos.sublist(inicio, fin),
  );
}

/// Texto del estado vacio segun lo que el usuario tiene puesto. Sin busqueda ni
/// filtro elegido (el estado "Activos" es el de arranque, no una eleccion) dice
/// que el catalogo esta vacio; con una busqueda o un filtro, que no hay
/// resultados y entre que productos se busco (para que no parezca que el
/// producto no existe cuando solo esta descontinuado).
String mensajeVacioDelCatalogo({
  required String busqueda,
  required EstadoCatalogo estado,
  required FiltroExistencias existencias,
}) {
  final texto = busqueda.trim();
  final base = switch (estado) {
    EstadoCatalogo.activos => 'productos activos',
    EstadoCatalogo.descontinuados => 'productos descontinuados',
    EstadoCatalogo.todos => 'productos',
  };
  final criterio = switch (existencias) {
    FiltroExistencias.todas => '',
    FiltroExistencias.conExistencias => ' con existencias',
    FiltroExistencias.sinExistencias => ' sin existencias',
    FiltroExistencias.bajoMinimo => ' bajo el mínimo',
  };
  final quienes = '$base$criterio';

  if (texto.isNotEmpty) {
    final entre = quienes == 'productos' ? '' : ' entre los $quienes';
    // El backend busca distinguiendo acentos: "valvula" no encuentra "Válvula".
    return 'Sin resultados para "${_citar(texto)}"$entre. '
        'La búsqueda distingue acentos.';
  }
  if (existencias != FiltroExistencias.todas ||
      estado == EstadoCatalogo.descontinuados) {
    return 'Sin resultados: no hay $quienes';
  }
  return 'No hay productos en el catálogo';
}

/// El principio de [texto] para citarlo en un mensaje: una busqueda de 200
/// caracteres no debe convertir el aviso en un muro de letras (ni desbordarlo).
String _citar(String texto, {int maximo = 40}) {
  final letras = texto.runes.toList();
  if (letras.length <= maximo) return texto;
  return '${String.fromCharCodes(letras.take(maximo)).trimRight()}…';
}

/// Catalogo completo (todas las paginas) con el stock de todos los almacenes,
/// que el modo existencias necesita porque el backend no filtra por stock.
///
/// Conserva la ultima descarga: al pasar de "Con existencias" a "Sin
/// existencias" no hace falta volver a pedir nada. La copia solo se reutiliza
/// si se pide ([obtener] con `reutilizar`), si la busqueda y el estado son los
/// mismos y si tiene menos de [vigencia]: las existencias cambian con cada
/// movimiento y esta pestana no se entera de los que se registran en otras.
/// Dos peticiones iguales a la vez comparten una sola descarga.
class CatalogoConExistencias {
  CatalogoConExistencias({
    InventarioService? servicio,
    DateTime Function()? reloj,
    this.vigencia = const Duration(minutes: 1),
  }) : _servicio = servicio ?? InventarioService(),
       _reloj = reloj ?? DateTime.now;

  final InventarioService _servicio;
  final DateTime Function() _reloj;

  /// Cuanto tiempo puede reutilizarse una copia.
  final Duration vigencia;

  ({String firma, DatosCatalogo datos, DateTime cuando})? _copia;
  ({Object marca, String firma, Future<DatosCatalogo> descarga})? _enCurso;

  /// Sube con [descartar]: una descarga que empezo antes ya no deja copia.
  int _generacion = 0;

  /// El catalogo que cumple [busqueda] y [soloActivos] con todo el stock.
  /// Con [reutilizar] devuelve la copia guardada si es del mismo catalogo y esta
  /// vigente; sin el, siempre pide al servidor. Lanza `ApiException` si falla
  /// cualquiera de las dos descargas.
  Future<DatosCatalogo> obtener({
    String? busqueda,
    bool? soloActivos,
    bool reutilizar = false,
  }) {
    final firma = '${(busqueda ?? '').trim()}|${soloActivos ?? 'todos'}';

    final copia = _copia;
    if (reutilizar &&
        copia != null &&
        copia.firma == firma &&
        _reloj().difference(copia.cuando) < vigencia) {
      return Future.value(copia.datos);
    }

    final enCurso = _enCurso;
    if (enCurso != null && enCurso.firma == firma) return enCurso.descarga;

    final marca = Object();
    final descarga = _descargar(marca, firma, busqueda, soloActivos);
    _enCurso = (marca: marca, firma: firma, descarga: descarga);
    return descarga;
  }

  /// Olvida la copia y la descarga en curso (el catalogo cambio o el usuario
  /// pidio actualizar).
  void descartar() {
    _generacion++;
    _copia = null;
    _enCurso = null;
  }

  Future<DatosCatalogo> _descargar(
    Object marca,
    String firma,
    String? busqueda,
    bool? soloActivos,
  ) async {
    final generacion = _generacion;
    try {
      // Las dos descargas van a la vez. `Future.wait` espera a las dos aunque
      // una falle: ninguna queda suelta con su error sin atender.
      final resultados = await Future.wait<Object>([
        _todosLosProductos(busqueda, soloActivos),
        _servicio.existencias(),
      ]);
      final datos = DatosCatalogo(
        productos: resultados[0] as List<Producto>,
        existencias: sumarExistenciasPorSku(
          resultados[1] as List<StockDisponible>,
        ),
      );
      if (generacion == _generacion) {
        _copia = (firma: firma, datos: datos, cuando: _reloj());
      }
      return datos;
    } finally {
      if (_enCurso?.marca == marca) _enCurso = null;
    }
  }

  /// Todas las paginas del catalogo (100 por peticion), en el orden del
  /// servidor (por SKU). Si el catalogo cambia mientras se recorre, un producto
  /// podria llegar dos veces: se queda con la primera.
  Future<List<Producto>> _todosLosProductos(
    String? busqueda,
    bool? soloActivos,
  ) async {
    final vistos = <String, Producto>{};
    var pagina = 1;
    while (true) {
      final lote = await _servicio.productos(
        pagina: pagina,
        tamano: 100,
        busqueda: busqueda,
        soloActivos: soloActivos,
      );
      for (final p in lote.elementos) {
        vistos.putIfAbsent('${p.id}|${p.sku}', () => p);
      }
      if (!lote.hayMasPaginas || lote.elementos.isEmpty) break;
      pagina++;
    }
    return vistos.values.toList();
  }
}

/// Lo que descarga [CatalogoConExistencias]: los productos y su existencia por
/// SKU.
class DatosCatalogo {
  const DatosCatalogo({required this.productos, required this.existencias});

  final List<Producto> productos;
  final Map<String, ExistenciasProducto> existencias;
}

// =====================================================================
// Piezas de la interfaz
// =====================================================================

/// Carrusel horizontal con todos los grupos de filtros en un solo renglon,
/// separados por una linea fina. Todas las pastillas existen siempre (un
/// lector de pantalla las recorre aunque esten fuera de la vista).
///
/// El deslizamiento admite tambien el raton: en la web de escritorio, con la
/// ventana angosta, Flutter solo arrastra con el dedo y las ultimas pastillas
/// quedarian fuera de alcance.
class _CarruselFiltros extends StatelessWidget {
  const _CarruselFiltros({required this.grupos});

  final List<Widget> grupos;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 46,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(
          context,
        ).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              for (var i = 0; i < grupos.length; i++) ...[
                if (i > 0)
                  Container(
                    width: 1,
                    height: 22,
                    margin: const EdgeInsets.symmetric(horizontal: 10),
                    color: AppColors.grey.withValues(alpha: 0.35),
                  ),
                grupos[i],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Un grupo de pastillas dentro del carrusel. [rotulo] es el nombre del grupo
/// para el lector de pantalla ("Filtrar por estado"); la elegida se distingue
/// por color invertido y negrita, y se anuncia como seleccionada.
class _GrupoPastillas<T> extends StatelessWidget {
  const _GrupoPastillas({
    required this.rotulo,
    required this.opciones,
    required this.elegida,
    required this.alElegir,
  });

  final String rotulo;
  final Map<T, String> opciones;
  final T elegida;
  final ValueChanged<T> alElegir;

  @override
  Widget build(BuildContext context) {
    final entradas = opciones.entries.toList();
    return Semantics(
      container: true,
      label: rotulo,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < entradas.length; i++)
            Padding(
              padding: EdgeInsets.only(right: i == entradas.length - 1 ? 0 : 8),
              child: _PastillaFiltro(
                etiqueta: entradas[i].value,
                activa: entradas[i].key == elegida,
                onTap: () => alElegir(entradas[i].key),
              ),
            ),
        ],
      ),
    );
  }
}

/// Total de la consulta vigente, sobre la lista ("77 productos"). Reserva su
/// altura aunque no haya numero para que la lista no salte al llegar el dato.
class _Resumen extends StatelessWidget {
  const _Resumen({required this.total});

  final int? total;

  @override
  Widget build(BuildContext context) {
    final cantidad = total;
    return SizedBox(
      height: 34,
      child: Align(
        alignment: Alignment.bottomLeft,
        child: cantidad == null
            ? null
            : Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                // Un lector de pantalla anuncia el nuevo total al filtrar.
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    cantidad == 1
                        ? '1 producto'
                        : '${Formato.cantidad('$cantidad')} productos',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

class _FilaProducto extends StatelessWidget {
  const _FilaProducto({
    required this.fila,
    required this.veCostos,
    required this.onAbrir,
  });

  final FilaCatalogo fila;
  final bool veCostos;
  final VoidCallback onAbrir;

  /// "Disp. 35"; si hay reservado, "Disp. 3 de 8" (disponible de fisico).
  static String _textoDisponible(ExistenciasProducto e) {
    final disponible = Formato.cantidad(e.disponible.toString());
    if (e.disponible == e.fisico) return 'Disp. $disponible';
    return 'Disp. $disponible de ${Formato.cantidad(e.fisico.toString())}';
  }

  @override
  Widget build(BuildContext context) {
    final producto = fila.producto;
    final existencias = fila.existencias;

    final precios = [
      producto.sku,
      'Precio ${Formato.moneda(producto.precioVenta)}',
      if (veCostos) 'Costo ${Formato.moneda(producto.costoReferencia)}',
    ].join(' · ');
    final existencia = [
      'Mín. ${Formato.cantidad(producto.stockMinimo)}',
      if (existencias != null) _textoDisponible(existencias),
    ].join(' · ');

    return _TarjetaFila(
      // Descontinuado: franja gris, ademas de la insignia con texto.
      franja: producto.activo ? null : AppColors.grey,
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
        onTap: onAbrir,
        isThreeLine: true,
        titleAlignment: ListTileTitleAlignment.center,
        title: Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              producto.nombre,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 14.5,
                color: AppColors.black,
              ),
            ),
            if (!producto.activo) const _Insignia('Descontinuado'),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                precios,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
              Text(
                existencia,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        trailing: const Icon(
          Icons.chevron_right_rounded,
          size: 22,
          color: AppColors.grey,
        ),
      ),
    );
  }
}

/// Insignia con texto (no solo color) para el estado del producto.
class _Insignia extends StatelessWidget {
  const _Insignia(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.grey.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        texto,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: AppColors.black,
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
