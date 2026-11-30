import 'package:flutter/material.dart';

import '../../models/paginado.dart';
import '../config/app_colors.dart';
import '../network/api_exception.dart';

/// Lista con scroll infinito, recarga al deslizar y estados de carga, error y
/// vacio resueltos.
///
/// Todos los listados del backend devuelven el mismo sobre paginado, asi que
/// esta pieza se escribe una vez y la reutilizan las pestanas de inventario.
///
/// Para recargar desde fuera (por ejemplo tras registrar un movimiento) se
/// guarda una GlobalKey y se llama a `.currentState?.recargar()`. Para cambiar
/// los filtros basta con darle una Key distinta: el widget se reconstruye
/// desde cero y vuelve a la pagina 1.
class ListaPaginada<T> extends StatefulWidget {
  const ListaPaginada({
    super.key,
    required this.cargar,
    required this.itemBuilder,
    this.mensajeVacio = 'No hay registros',
    this.mensajeError,
    this.causaDelError,
    this.iconoVacio = Icons.inbox_outlined,
    this.cabecera,
    this.separador = true,
    this.padding,
    this.onDatosCargados,
  });

  /// Carga una pagina concreta (empezando en 1).
  final Future<Paginado<T>> Function(int pagina) cargar;

  final Widget Function(BuildContext contexto, T elemento) itemBuilder;
  final String mensajeVacio;

  /// Texto a mostrar si la consulta falla (en lugar del que devuelve el
  /// servidor). Util cuando el criterio de aceptacion fija el mensaje.
  final String? mensajeError;

  /// Explica el fallo en una linea aparte, debajo de [mensajeError] (por
  /// ejemplo "No se pudo conectar con el servidor..."). Solo se consulta cuando
  /// hay [mensajeError] y el servidor respondio con un error o no respondio: el
  /// 403 conserva el texto del servidor, y un fallo inesperado al leer la
  /// respuesta (que no se sabe explicar) muestra solo [mensajeError].
  final String? Function(ApiException error)? causaDelError;
  final IconData iconoVacio;

  /// Contenido fijo sobre la lista (buscador, filtros, totales).
  final Widget? cabecera;

  final bool separador;
  final EdgeInsets? padding;

  /// Avisa con todo lo acumulado hasta ahora y el total que declara el
  /// servidor. Lo usan los reportes para ir sumando importes conforme se
  /// cargan paginas, sin pedir el conjunto entero de golpe.
  final void Function(List<T> acumulado, int total)? onDatosCargados;

  @override
  State<ListaPaginada<T>> createState() => ListaPaginadaState<T>();
}

class ListaPaginadaState<T> extends State<ListaPaginada<T>> {
  final _scrollController = ScrollController();
  final _elementos = <T>[];

  /// Sube con cada recarga. Una respuesta que llega con otra generacion es de
  /// una consulta anterior (otra busqueda u otro filtro) y se descarta.
  int _generacion = 0;

  int _pagina = 0;
  int _total = 0;
  bool _hayMas = true;
  bool _cargando = false;
  ApiException? _error;

  /// Linea de causa de `_error` (ver [ListaPaginada.causaDelError]); null si no
  /// hay o no se supo explicar.
  String? _causa;

  int get total => _total;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_alDesplazar);
    _cargarSiguientePagina();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _alDesplazar() {
    if (!_scrollController.hasClients) return;
    final posicion = _scrollController.position;
    // Se pide la siguiente pagina un poco antes del final para que el usuario
    // no llegue a ver el hueco.
    if (posicion.pixels >= posicion.maxScrollExtent - 300) {
      _cargarSiguientePagina();
    }
  }

  Future<void> _cargarSiguientePagina() async {
    if (_cargando || !_hayMas) return;
    final generacion = _generacion;
    setState(() {
      _cargando = true;
      _error = null;
      _causa = null;
    });

    try {
      final lote = await widget.cargar(_pagina + 1);
      if (!mounted || generacion != _generacion) return;
      setState(() {
        _pagina = lote.pagina;
        _total = lote.total;
        _hayMas = lote.hayMasPaginas;
        _elementos.addAll(lote.elementos);
        _cargando = false;
      });
      // Tras el setState, para que quien escuche pueda reconstruir su cabecera
      // con el acumulado ya actualizado.
      widget.onDatosCargados?.call(List.unmodifiable(_elementos), _total);
      // Si lo cargado no llena la pantalla (ventana alta, zoom reducido) no hay
      // nada que desplazar y `_alDesplazar` nunca se dispararia: se comprueba
      // tras pintar y se pide la siguiente pagina hasta que haya de donde bajar.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && generacion == _generacion) _alDesplazar();
      });
    } on ApiException catch (e) {
      if (!mounted || generacion != _generacion) return;
      // La causa se arma aqui, una sola vez: el 403 y la ausencia de texto fijo
      // no la usan, y un fallo inesperado (rama de abajo) no tiene ninguna.
      final causa = widget.mensajeError == null || e.esPermisoDenegado
          ? null
          : widget.causaDelError?.call(e);
      setState(() {
        _error = e;
        _causa = causa;
        _cargando = false;
      });
    } catch (_) {
      // Cualquier otro fallo (por ejemplo un campo con un tipo inesperado al
      // leer la respuesta) se trata como error de consulta: sin esto el
      // indicador de carga giraria para siempre.
      if (!mounted || generacion != _generacion) return;
      setState(() {
        _error = ApiException(
          mensaje:
              widget.mensajeError ?? 'No fue posible completar la consulta.',
        );
        _cargando = false;
      });
    }
  }

  /// Vuelve a empezar desde la pagina 1 conservando la posicion del scroll en
  /// el tope. Se llama tras crear o modificar un registro, o al cambiar la
  /// busqueda o los filtros.
  ///
  /// Si hay una carga en curso se abandona: su respuesta ya no corresponde a
  /// lo que se pidio y se descarta.
  Future<void> recargar() async {
    _generacion++;
    setState(() {
      _elementos.clear();
      _pagina = 0;
      _hayMas = true;
      _cargando = false;
      _error = null;
      _causa = null;
    });
    // Al tope: si la respuesta llega en el mismo cuadro la lista no llega a
    // desmontarse y conservaria el desplazamiento viejo, que con menos
    // resultados deja ver solo las ultimas filas (por ejemplo al cambiar un
    // filtro estando abajo). Va DESPUES de reiniciar el estado: el salto avisa
    // al escuchador de scroll, que a lo sumo pide la pagina 1 (y la llamada de
    // abajo, ya con la carga en curso, no la repite).
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    await _cargarSiguientePagina();
  }

  /// Vuelve a pedir la primera pagina SIN vaciar la lista ni mostrar el
  /// indicador de carga: lo que ya se ve se queda hasta que llegan los datos
  /// nuevos. Para refrescos de fondo (por ejemplo al volver a la app), donde
  /// vaciar la lista seria un parpadeo molesto. Si falla, se conserva lo que ya
  /// se ve. No hace nada si ya hay una carga en curso.
  Future<void> actualizar() async {
    if (_cargando) return;
    final generacion = _generacion;
    try {
      final lote = await widget.cargar(1);
      if (!mounted || generacion != _generacion || _cargando) return;
      setState(() {
        _elementos
          ..clear()
          ..addAll(lote.elementos);
        _pagina = lote.pagina;
        _total = lote.total;
        _hayMas = lote.hayMasPaginas;
        _error = null;
        _causa = null;
      });
      widget.onDatosCargados?.call(List.unmodifiable(_elementos), _total);
    } on ApiException {
      // Se conserva lo que ya estaba en pantalla.
    } catch (_) {
      // Igual con cualquier otro fallo: el refresco de fondo no debe romper
      // lo que ya se ve.
    }
  }

  @override
  Widget build(BuildContext context) {
    // Primer intento fallido: no hay nada que mostrar mas que el error.
    if (_error != null && _elementos.isEmpty) {
      return _EstadoMensaje(
        icono: _error!.esPermisoDenegado
            ? Icons.lock_outline
            : Icons.cloud_off_outlined,
        titulo: _error!.esPermisoDenegado
            ? 'Sin permiso para ver esto'
            : 'No se pudo cargar',
        detalle: _error!.esPermisoDenegado
            ? _error!.mensaje
            : (widget.mensajeError ?? _error!.mensaje),
        causa: _causa,
        accion: _error!.esPermisoDenegado ? null : recargar,
      );
    }

    if (_cargando && _elementos.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      );
    }

    if (_elementos.isEmpty) {
      return RefreshIndicator(
        color: AppColors.primary,
        onRefresh: recargar,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            if (widget.cabecera != null) widget.cabecera!,
            SizedBox(
              height: MediaQuery.of(context).size.height * 0.5,
              child: _EstadoMensaje(
                icono: widget.iconoVacio,
                titulo: widget.mensajeVacio,
              ),
            ),
          ],
        ),
      );
    }

    // +1 por la cabecera (si la hay) y +1 por el pie (cargando / error de
    // pagina siguiente / fin de lista).
    final desplazamiento = widget.cabecera != null ? 1 : 0;
    final totalFilas = _elementos.length + desplazamiento + 1;

    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: recargar,
      child: ListView.separated(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: widget.padding ?? EdgeInsets.zero,
        itemCount: totalFilas,
        separatorBuilder: (_, indice) {
          if (!widget.separador) return const SizedBox.shrink();
          if (indice < desplazamiento) return const SizedBox.shrink();
          // Linea fina y tenue para las listas que conservan separador.
          return Divider(
            height: 1,
            thickness: 1,
            indent: 16,
            endIndent: 16,
            color: AppColors.grey.withValues(alpha: 0.15),
          );
        },
        itemBuilder: (contexto, indice) {
          if (widget.cabecera != null && indice == 0) return widget.cabecera!;

          final indiceElemento = indice - desplazamiento;
          if (indiceElemento < _elementos.length) {
            return widget.itemBuilder(contexto, _elementos[indiceElemento]);
          }
          return _Pie(
            cargando: _cargando,
            error: _error,
            mensajeError: widget.mensajeError,
            causa: _causa,
            hayMas: _hayMas,
            onReintentar: _cargarSiguientePagina,
          );
        },
      ),
    );
  }
}

class _Pie extends StatelessWidget {
  const _Pie({
    required this.cargando,
    required this.error,
    required this.hayMas,
    required this.onReintentar,
    this.mensajeError,
    this.causa,
  });

  final bool cargando;
  final ApiException? error;

  /// Mismo texto fijo que usa el estado de error de la primera pagina: si el
  /// criterio de aceptacion lo fija, tambien aplica al fallar una pagina
  /// posterior (y evita mostrar el texto tecnico con la URL del servidor).
  final String? mensajeError;

  /// Linea de causa bajo [mensajeError], si se supo explicar el fallo.
  final String? causa;
  final bool hayMas;
  final VoidCallback onReintentar;

  @override
  Widget build(BuildContext context) {
    if (cargando) {
      return const Padding(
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
    }

    // Fallo al pedir una pagina posterior: lo ya cargado sigue siendo util, asi
    // que se ofrece reintentar sin tirar la lista.
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: Column(
            children: [
              Text(
                error!.esPermisoDenegado
                    ? error!.mensaje
                    : (mensajeError ?? error!.mensaje),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                ),
              ),
              if (causa != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    causa!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: onReintentar,
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  textStyle: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      );
    }

    if (hayMas) return const SizedBox(height: 24);
    return const SizedBox(height: 32);
  }
}

class _EstadoMensaje extends StatelessWidget {
  const _EstadoMensaje({
    required this.icono,
    required this.titulo,
    this.detalle,
    this.causa,
    this.accion,
  });

  final IconData icono;
  final String titulo;
  final String? detalle;

  /// Segunda linea de explicacion, bajo [detalle] (ver
  /// [ListaPaginada.causaDelError]).
  final String? causa;
  final Future<void> Function()? accion;

  @override
  Widget build(BuildContext context) {
    // Desplazable: con la letra grande en un telefono chico el mensaje es mas
    // alto que el espacio que le toca (la mitad de la pantalla) y se
    // desbordaba; asi se puede recorrer. Con el tamano normal es un Center de
    // siempre: la vista se ajusta a su contenido.
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Icono discreto, en un circulo tenue.
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: AppColors.grey.withValues(alpha: 0.10),
                shape: BoxShape.circle,
              ),
              child: Icon(
                icono,
                size: 28,
                color: AppColors.grey.withValues(alpha: 0.9),
              ),
            ),
            const SizedBox(height: 18),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Column(
                children: [
                  Text(
                    titulo,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 16,
                      height: 1.3,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                      color: AppColors.black,
                    ),
                  ),
                  if (detalle != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      detalle!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 13,
                        height: 1.45,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                  if (causa != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      causa!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 13,
                        height: 1.45,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (accion != null) ...[
              const SizedBox(height: 18),
              OutlinedButton(
                onPressed: accion,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  backgroundColor: AppColors.white,
                  side: BorderSide(
                    color: AppColors.primary.withValues(alpha: 0.35),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: const Text('Reintentar'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
