import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/auth/permisos.dart';
import '../../../core/config/app_colors.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/decimal.dart';
import '../../../core/utils/formato.dart';
import '../../../models/inventario.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/inventario_service.dart';
import 'mensajes_error.dart';

/// HU67 - Alerta de stock minimo. (La clase se llama `AlertasStockTab` para
/// no chocar con `AlertasTab` de screens/reports, que es de HU25.)
///
/// Que hace: lista las alertas que el servidor genera solo y deja marcarlas
/// como notificadas. Un trigger de la base crea una alerta con CADA movimiento
/// que deja la existencia de un par producto-almacen en o bajo el
/// `stock_minimo` del producto, y nunca las deduplica ni las cierra al reponer
/// el stock. Por eso la pestana las AGRUPA por (producto, almacen): una tarjeta
/// por par con la alerta mas reciente, cuantas hay, la existencia ACTUAL frente
/// al minimo (Stock repuesto / En el minimo / Por debajo del minimo) y la
/// sugerencia de reorden.
///
/// Arriba, fuera de la lista, van el filtro Pendientes (por defecto) /
/// Notificadas / Todas (`notificada=false` / `true` / sin parametro), el boton
/// "Actualizar alertas" (deslizar para actualizar no esta al alcance de quien
/// usa raton o lector de pantalla) y, una vez, una nota de cuando nacen las
/// alertas. Abajo, 88 px de margen para que el boton flotante "+" no tape la
/// ultima tarjeta.
///
/// Carga (en paralelo y sin tumbar la pantalla si algo falla):
///   - las alertas del filtro elegido (todas las paginas);
///   - el catalogo de productos y el de almacenes, porque la alerta trae solo
///     ids y el minimo vive en el producto;
///   - con `inventario:stock:leer`, las existencias, para la cifra ACTUAL (el
///     stock se cruza por SKU y nombre de almacen: la vista no trae ids).
/// Sin catalogos se muestran los ids abreviados; sin existencias se muestra la
/// existencia al disparo (y la sugerencia dice que parte de ella) y se avisa.
/// Cada fuente que falla avisa por separado; "Reintentar" solo se ofrece si
/// repetir la consulta puede arreglar algo (un 403 no).
///
/// Sugerencia de reorden: reponer hasta el doble del minimo, es decir
/// `max(2 x minimo - existencia, 0)` con aritmetica decimal exacta. Con el
/// stock ya repuesto, sin minimo, o con el producto o el almacen dados de baja,
/// la tarjeta lo dice en vez de sugerir una cantidad.
///
/// Criterios (issue #5):
///   CA1 "Alerta generada en maximo 5 minutos con sugerencia de reorden": el
///       servidor la crea al instante; aqui aparece al abrir la pestana, con
///       "Actualizar alertas" o al deslizar, o tras registrar un movimiento (no
///       hay notificaciones push ni actualizacion automatica).
///   CA2 "Umbral por producto y almacen; no se repite mas de una vez por
///       combinacion": el umbral es el `stock_minimo` del producto evaluado en
///       cada almacen (el backend no guarda un umbral por almacen); la
///       repeticion se resuelve agrupando, aqui no se inventa una ventana de
///       24 h que el servidor no aplica.
///   CA3 "Marcar como notificada conserva su historial": el boton marca CADA
///       alerta pendiente del par (`marcarAlertaNotificada`); las alertas se
///       conservan y se ven en los filtros "Notificadas" y "Todas". El backend
///       solo cambia la bandera: no envia ningun aviso y no se puede deshacer,
///       y la confirmacion lo dice.
///   CA4 error: "No fue posible procesar las alertas de stock." (primero el
///       criterio y debajo la causa del servidor).
///
/// Marcar como notificada exige `inventario:alertas:notificar`. Se hace una
/// peticion por alerta, en secuencia y con un solo envio a la vez (el backend
/// no tiene idempotencia de lote); si una falla se detiene, se recarga lo que
/// si se marco y se avisa.
///
/// Contrato que usa InventarioScreen: la clase `AlertasStockTab` con su estado
/// publico `AlertasStockTabState` y el metodo [AlertasStockTabState.recargar].
/// Conservar esos nombres. La pestana conserva su estado (filtro y lista) al
/// cambiar de pestana.
class AlertasStockTab extends StatefulWidget {
  const AlertasStockTab({super.key});

  @override
  State<AlertasStockTab> createState() => AlertasStockTabState();
}

enum _FiltroAlertas {
  pendientes('Pendientes', false),
  notificadas('Notificadas', true),
  todas('Todas', null);

  const _FiltroAlertas(this.etiqueta, this.notificada);

  final String etiqueta;

  /// Valor del parametro `notificada` del backend; null = no se manda (todas).
  final bool? notificada;
}

/// Resultado de una consulta que puede fallar sin tumbar a las demas.
class _Resultado<T> {
  const _Resultado.ok(this.valor) : error = null;
  const _Resultado.fallo(this.error) : valor = null;

  final T? valor;
  final Object? error;

  bool get ok => error == null;
}

/// Lo que hace falta para pintar cada tarjeta ademas de las alertas: nombres,
/// minimos y existencias. Cada fuente puede faltar (null) sin romper la lista.
class _Referencia {
  const _Referencia({
    this.productos,
    this.almacenes,
    this.existencias,
    this.consultoStock = false,
    this.errores = const [],
  });

  final Map<String, Producto>? productos;
  final Map<String, Almacen>? almacenes;

  /// Existencia fisica por [_claveStock]; null = no se pudo saber.
  final Map<String, Decimal>? existencias;

  /// Si se intento leer el stock (tiene `inventario:stock:leer`).
  final bool consultoStock;

  /// Fallos de las fuentes que se pidieron.
  final List<Object> errores;

  bool get hayFallos => errores.isNotEmpty;

  /// Vale la pena reintentar si algun fallo no fue un 403 (un permiso que falta
  /// no se arregla repitiendo la consulta).
  bool get reintentable =>
      errores.any((e) => !(e is ApiException && e.esPermisoDenegado));
}

class AlertasStockTabState extends State<AlertasStockTab>
    with AutomaticKeepAliveClientMixin<AlertasStockTab> {
  final _servicio = InventarioService();

  _FiltroAlertas _filtro = _FiltroAlertas.pendientes;

  /// Sube con cada carga: una respuesta que llega con otra generacion es de una
  /// consulta anterior (otro filtro, una recarga) y se descarta.
  int _generacion = 0;

  bool _cargando = true;
  Object? _error;
  List<GrupoAlertasStock> _grupos = const [];
  bool _truncado = false;

  _Referencia _referencia = const _Referencia();
  bool _referenciaLeida = false;

  /// Hay un "Marcar como notificada" en curso (confirmacion o envio). Bloquea
  /// los demas botones: el backend no tiene idempotencia de lote.
  bool _marcando = false;
  String? _claveMarcando;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  /// Vuelve a pedir todo (alertas, catalogos y existencias) con el filtro
  /// vigente. La llama InventarioScreen tras registrar un movimiento, un ajuste
  /// o una transferencia: pueden haber nacido alertas y cambiado el stock.
  void recargar() {
    _cargar();
  }

  /// Consulta que no lanza: devuelve el fallo para que cada fuente se degrade
  /// por su cuenta (se atrapa todo para no dejar el spinner girando).
  Future<_Resultado<T>> _intentar<T>(Future<T> Function() consulta) async {
    try {
      return _Resultado.ok(await consulta());
    } catch (e) {
      return _Resultado.fallo(e);
    }
  }

  Future<_Referencia> _cargarReferencia({required bool consultarStock}) async {
    // Las tres consultas salen a la vez; se espera a que terminen todas.
    final productosEnCurso = _intentar(
      () => _servicio.catalogoProductosPorId(),
    );
    final almacenesEnCurso = _intentar(
      () => _servicio.catalogoAlmacenesPorId(),
    );
    final stockEnCurso = consultarStock
        ? _intentar(() => _servicio.existencias())
        : null;

    final productos = await productosEnCurso;
    final almacenes = await almacenesEnCurso;
    final stock = stockEnCurso == null ? null : await stockEnCurso;

    return _Referencia(
      productos: productos.valor,
      almacenes: almacenes.valor,
      existencias: stock != null && stock.ok
          ? _indexarExistencias(stock.valor!)
          : null,
      consultoStock: consultarStock,
      errores: [
        if (!productos.ok) productos.error!,
        if (!almacenes.ok) almacenes.error!,
        if (stock != null && !stock.ok) stock.error!,
      ],
    );
  }

  /// Carga las alertas del filtro vigente junto con su referencia (nombres,
  /// minimos y existencias).
  ///
  /// [silencioso]: no vacia la lista ni muestra el indicador de carga (refresco
  /// al deslizar y recarga tras marcar). [refrescarReferencia] en false reusa
  /// lo ya leido al cambiar de filtro, siempre que no haya fallado nada: los
  /// catalogos y el stock no dependen del filtro.
  Future<void> _cargar({
    bool silencioso = false,
    bool refrescarReferencia = true,
  }) async {
    final generacion = ++_generacion;
    final filtro = _filtro;
    // Se lee antes de cualquier espera: despues de un await ya no se toca el
    // contexto.
    final consultarStock = context.read<AuthProvider>().puede(
      Permisos.stockLeer,
    );
    final reutilizar =
        !refrescarReferencia &&
        _referenciaLeida &&
        !_referencia.hayFallos &&
        _referencia.consultoStock == consultarStock;

    if (!silencioso) {
      setState(() {
        _cargando = true;
        _error = null;
        _grupos = const [];
      });
    }

    final alertasEnCurso = _intentar(
      () => _servicio.alertasCompletas(
        notificada: filtro.notificada,
        maxFilas: _maximoAlertas,
      ),
    );
    final referenciaEnCurso = reutilizar
        ? Future<_Referencia>.value(_referencia)
        : _cargarReferencia(consultarStock: consultarStock);

    final alertas = await alertasEnCurso;
    final referencia = await referenciaEnCurso;
    if (!mounted || generacion != _generacion) return;

    setState(() {
      _cargando = false;
      _referencia = referencia;
      _referenciaLeida = true;
      if (alertas.ok) {
        _error = null;
        _grupos = agruparAlertasStock(alertas.valor!.filas);
        _truncado = alertas.valor!.truncado;
      } else {
        _error = alertas.error;
        _grupos = const [];
        _truncado = false;
      }
    });
  }

  void _elegirFiltro(_FiltroAlertas nuevo) {
    if (nuevo == _filtro) return;
    setState(() => _filtro = nuevo);
    _cargar(refrescarReferencia: false);
  }

  // ----------------------------------------------------- marcar notificada

  Future<bool> _confirmarMarcado(int cantidad) async {
    final resultado = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Marcar como notificada'),
        // Con la letra grande y una pantalla baja el texto debe poder recorrerse.
        scrollable: true,
        content: Text(
          cantidad == 1
              ? 'Se marcará 1 alerta como notificada. No se envía ningún '
                    'aviso y no se puede deshacer.'
              : 'Se marcarán $cantidad alertas como notificadas. No se envía '
                    'ningún aviso y no se puede deshacer.',
          style: const TextStyle(
            fontSize: 14,
            height: 1.4,
            color: AppColors.black,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Marcar como notificada'),
          ),
        ],
      ),
    );
    return resultado ?? false;
  }

  void _avisar(Widget contenido, {required Color fondo, int segundos = 4}) {
    ScaffoldMessenger.of(context)
      // Un aviso nuevo reemplaza al anterior: sin esto, tras un error de varios
      // segundos el exito del reintento quedaria en cola sin verse.
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          backgroundColor: fondo,
          duration: Duration(seconds: segundos),
          content: contenido,
        ),
      );
  }

  /// Marca como notificadas TODAS las alertas pendientes del par, una por una.
  /// Si una falla, se detiene (las demas quedan pendientes), se recarga lo que
  /// si se marco y se explica que paso.
  Future<void> _marcar(GrupoAlertasStock grupo) async {
    if (_marcando) return;
    final pendientes = grupo.pendientes;
    if (pendientes.isEmpty) return;

    setState(() {
      _marcando = true;
      _claveMarcando = grupo.clave;
    });
    try {
      final confirmado = await _confirmarMarcado(pendientes.length);
      if (!confirmado || !mounted) return;

      var marcadas = 0;
      Object? fallo;
      for (final alerta in pendientes) {
        try {
          await _servicio.marcarAlertaNotificada(alerta.id);
          marcadas++;
        } catch (e) {
          fallo = e;
          break;
        }
        if (!mounted) return;
      }
      if (!mounted) return;

      if (fallo == null) {
        _avisar(
          Text(
            marcadas == 1
                ? 'Alerta marcada como notificada.'
                : 'Alertas marcadas como notificadas.',
            style: const TextStyle(color: Colors.white),
          ),
          fondo: Colors.green.shade800,
        );
      } else {
        _avisar(
          _ContenidoError(
            criterio: _errorAlertas,
            causa: fallo is ApiException ? causaDeError(fallo) : null,
            progreso: marcadas == 0
                ? null
                : 'Se marcaron $marcadas de ${pendientes.length}.',
            sobreOscuro: true,
          ),
          fondo: AppColors.primary,
          segundos: 7,
        );
      }

      // Lo marcado ya cambio en el servidor (todo o parte): se vuelve a leer sin
      // vaciar la lista. Mientras tanto el boton sigue bloqueado.
      await _cargar(silencioso: true);
    } finally {
      if (mounted) {
        setState(() {
          _marcando = false;
          _claveMarcando = null;
        });
      }
    }
  }

  // ------------------------------------------------------------ construccion

  /// Existencia fisica ACTUAL del par, o null si no se puede saber (sin
  /// permiso de stock, fallo la lectura o no se resolvio el producto o el
  /// almacen). Un par sin fila de stock no tiene existencias: cero.
  Decimal? _existenciaActual(Producto? producto, Almacen? almacen) {
    final mapa = _referencia.existencias;
    if (mapa == null || producto == null || almacen == null) return null;
    return mapa[_claveStock(producto.sku, almacen.nombre)] ?? Decimal.cero;
  }

  /// Avisos discretos sobre lo que no se pudo leer (uno por fuente; vacia =
  /// nada que avisar).
  List<String> _avisos(_Referencia r) {
    final avisos = <String>[];

    final sinProductos = r.productos == null;
    final sinAlmacenes = r.almacenes == null;
    if (sinProductos || sinAlmacenes) {
      final cuales = sinProductos && sinAlmacenes
          ? 'de productos ni de almacenes'
          : (sinProductos ? 'de los productos' : 'de los almacenes');
      avisos.add(
        'No se pudieron cargar los nombres $cuales; se muestran sus '
        'identificadores abreviados.',
      );
    }
    if (!r.consultoStock) {
      avisos.add(
        'Sin permiso para consultar existencias: se muestra la existencia al '
        'disparar la alerta.',
      );
    } else if (r.existencias == null) {
      avisos.add(
        'No se pudo consultar la existencia actual: se muestra la existencia '
        'al disparar la alerta.',
      );
    }
    return avisos;
  }

  Widget _filtros() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final f in _FiltroAlertas.values)
                  _PastillaFiltro(
                    etiqueta: f.etiqueta,
                    activa: _filtro == f,
                    onTap: () => _elegirFiltro(f),
                  ),
              ],
            ),
          ),
          // Deslizar para actualizar no se puede hacer con el raton ni con un
          // lector de pantalla: el boton cubre esos casos.
          Tooltip(
            message: 'Actualizar alertas',
            child: TextButton(
              style: TextButton.styleFrom(
                foregroundColor: AppColors.primary,
                minimumSize: const Size(44, 40),
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              // Con una carga o un envio en curso no hay nada que actualizar.
              onPressed: _cargando || _marcando ? null : () => _cargar(),
              child: const Text('Actualizar'),
            ),
          ),
        ],
      ),
    );
  }

  /// Notas sobre la lista: que son las alertas y lo que no se pudo leer.
  Widget _cabecera() {
    final avisos = _avisos(_referencia);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Nota(
            icono: Icons.info_outline,
            color: AppColors.textSecondary,
            texto:
                'Las alertas se generan al instante con cada movimiento que '
                'deja el stock en o bajo el mínimo.',
          ),
          for (var i = 0; i < avisos.length; i++)
            _Nota(
              icono: Icons.warning_amber_rounded,
              color: _textoAmbar,
              texto: avisos[i],
              // Un solo "Reintentar" (en el ultimo aviso) y solo si repetir la
              // consulta puede arreglar algo.
              onReintentar: i == avisos.length - 1 && _referencia.reintentable
                  ? () => _cargar(silencioso: true)
                  : null,
            ),
          if (_truncado)
            _Nota(
              icono: Icons.info_outline,
              color: _textoAmbar,
              texto:
                  'Hay más alertas de las que se pueden mostrar: se listan '
                  'las ${Formato.cantidad('$_maximoAlertas')} más recientes.',
            ),
        ],
      ),
    );
  }

  Widget _cuerpo(bool puedeNotificar) {
    if (_cargando) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      );
    }

    final error = _error;
    if (error != null) {
      final sinPermiso = error is ApiException && error.esPermisoDenegado;
      return _EstadoMensaje(
        icono: sinPermiso ? Icons.lock_outline : Icons.cloud_off_outlined,
        titulo: sinPermiso ? 'Sin permiso para ver esto' : 'No se pudo cargar',
        criterio: _errorAlertas,
        causa: error is ApiException ? causaDeError(error) : null,
        onReintentar: sinPermiso ? null : _cargar,
      );
    }

    // Deslizar hacia abajo vuelve a leer todo sin vaciar la lista.
    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: () => _cargar(silencioso: true),
      child: _grupos.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
              children: [
                _cabecera(),
                SizedBox(
                  height: MediaQuery.of(context).size.height * 0.4,
                  child: _EstadoMensaje(
                    icono: Icons.notifications_none,
                    titulo: _filtro == _FiltroAlertas.pendientes
                        ? 'Sin alertas pendientes'
                        : 'Sin alertas de stock mínimo',
                  ),
                ),
              ],
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              // El margen inferior deja pasar la ultima tarjeta por encima del
              // boton flotante "+" de la pantalla.
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
              itemCount: _grupos.length + 1,
              itemBuilder: (contexto, indice) {
                if (indice == 0) return _cabecera();
                final grupo = _grupos[indice - 1];
                final producto = _referencia.productos?[grupo.productoId];
                final almacen = _referencia.almacenes?[grupo.almacenId];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _TarjetaGrupo(
                    key: ValueKey(grupo.clave),
                    grupo: grupo,
                    producto: producto,
                    almacen: almacen,
                    existencia: _existenciaActual(producto, almacen),
                    puedeNotificar: puedeNotificar,
                    ocupado: _claveMarcando == grupo.clave,
                    bloqueado: _marcando,
                    onMarcar: () => _marcar(grupo),
                  ),
                );
              },
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // obligatorio con AutomaticKeepAliveClientMixin
    final puedeNotificar = context.select<AuthProvider, bool>(
      (a) => a.puede(Permisos.alertasNotificar),
    );

    // Los filtros viven FUERA de la lista: no se reconstruyen en cada carga y
    // siguen a la vista aunque la consulta falle.
    return Column(
      // Estirada: los filtros y las notas arrancan en el mismo borde izquierdo.
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _filtros(),
        Expanded(child: _cuerpo(puedeNotificar)),
      ],
    );
  }
}

// ===========================================================================
// Piezas
// ===========================================================================

class _TarjetaGrupo extends StatelessWidget {
  const _TarjetaGrupo({
    super.key,
    required this.grupo,
    required this.producto,
    required this.almacen,
    required this.existencia,
    required this.puedeNotificar,
    required this.ocupado,
    required this.bloqueado,
    required this.onMarcar,
  });

  final GrupoAlertasStock grupo;
  final Producto? producto;
  final Almacen? almacen;

  /// Existencia fisica actual; null = se desconoce (se usa la del disparo).
  final Decimal? existencia;
  final bool puedeNotificar;

  /// Este par es el que se esta marcando.
  final bool ocupado;

  /// Algun par se esta marcando: ningun boton acepta otro toque.
  final bool bloqueado;
  final VoidCallback onMarcar;

  /// La linea de sugerencia de reorden (CA1) o por que no hay.
  _Sugerencia? _sugerencia({
    required Decimal cifra,
    required EstadoAlertaStock? estado,
  }) {
    final p = producto;
    if (p == null) return null; // sin el minimo no hay con que calcular
    final minimo = p.stockMinimoDec;
    if (!minimo.esPositivo) {
      return const _Sugerencia(
        'Sin mínimo configurado: no hay sugerencia.',
        Icons.info_outline,
        AppColors.textSecondary,
      );
    }

    // Con el stock ya repuesto no hay nada que pedir. Si la alerta sigue
    // pendiente se explica por que: el servidor no las cierra solo.
    if (estado == EstadoAlertaStock.repuesto) {
      return _Sugerencia(
        grupo.hayPendientes
            ? 'No hace falta reponer. La alerta sigue pendiente hasta que se '
                  'marque como notificada.'
            : 'No hace falta reponer.',
        Icons.remove_shopping_cart_outlined,
        AppColors.textSecondary,
      );
    }

    final reponer = sugerenciaReorden(minimo: minimo, existencia: cifra)!;
    // Solo pasa sin la existencia actual (el minimo se edito despues de la
    // alerta y la cifra del disparo ya lo supera): no se afirma nada.
    if (reponer.esCero) return null;
    if (!p.activo) {
      return const _Sugerencia(
        'No se sugiere reponer: el producto está descontinuado.',
        Icons.block,
        AppColors.textSecondary,
      );
    }
    if (almacen != null && !almacen!.activo) {
      return const _Sugerencia(
        'No se sugiere reponer: el almacén está inactivo.',
        Icons.block,
        AppColors.textSecondary,
      );
    }
    final unidades = reponer == _uno ? 'unidad' : 'unidades';
    // Sin la existencia actual (falta el permiso de stock o fallo su lectura) la
    // cuenta parte de la existencia al disparo: se dice en la propia linea.
    final base = estado == null ? ', según la existencia al disparo' : '';
    return _Sugerencia(
      'Reponer ${Formato.cantidad(reponer.toString())} $unidades '
      '(hasta el doble del mínimo$base)',
      Icons.add_shopping_cart,
      AppColors.black,
    );
  }

  @override
  Widget build(BuildContext context) {
    final alerta = grupo.masReciente;
    final nombre = producto?.nombre ?? 'Producto ${_idCorto(grupo.productoId)}';
    final nombreAlmacen =
        almacen?.nombre ?? 'Almacén ${_idCorto(grupo.almacenId)}';
    final identificacion = [
      if (producto != null) producto!.sku,
      nombreAlmacen,
      if (producto != null && !producto!.activo) 'Descontinuado',
      if (almacen != null && !almacen!.activo) 'Almacén inactivo',
    ].join(' · ');

    final minimo = producto?.stockMinimoDec;
    final cifra = existencia ?? alerta.cantidadAlDisparoDec;
    final estado = minimo != null && existencia != null
        ? estadoDeAlertaStock(minimo: minimo, existencia: existencia!)
        : null;
    final sugerencia = _sugerencia(cifra: cifra, estado: estado);

    final colorEstado = switch (estado) {
      EstadoAlertaStock.repuesto => _textoVerde,
      EstadoAlertaStock.enElMinimo => _textoAmbar,
      _ => AppColors.primary,
    };
    final iconoEstado = switch (estado) {
      EstadoAlertaStock.repuesto => Icons.check_circle_outline,
      EstadoAlertaStock.enElMinimo => Icons.error_outline,
      _ => Icons.warning_amber_rounded,
    };

    // "3 alertas en este par" y, cuando solo una parte espera acuse (filtro
    // Todas), cuantas son: "2 alertas en este par (1 pendiente)".
    final enPar = grupo.alertas.length;
    final pendientes = grupo.pendientes.length;
    final String? detalleDePar;
    if (enPar < 2) {
      detalleDePar = null;
    } else if (pendientes > 0 && pendientes < enPar) {
      detalleDePar =
          '$enPar alertas en este par '
          '($pendientes ${pendientes == 1 ? 'pendiente' : 'pendientes'})';
    } else {
      detalleDePar = '$enPar alertas en este par';
    }

    final fecha = alerta.disparadaEn == null
        ? 'Alerta sin fecha'
        : 'Alerta del ${Formato.fechaHora(alerta.disparadaEn)}';
    final textoFecha = existencia == null
        ? fecha
        : '$fecha (quedaban ${Formato.cantidad(alerta.cantidadAlDisparo)})';

    return Material(
      color: AppColors.white,
      elevation: 2,
      shadowColor: AppColors.black.withValues(alpha: 0.25),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Todo el texto de la tarjeta se lee de corrido (un solo foco del
            // lector de pantalla); el boton queda aparte porque se acciona.
            MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              nombre,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: AppColors.black,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              identificacion,
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      grupo.hayPendientes
                          ? const _Insignia(
                              icono: Icons.notifications_active_outlined,
                              texto: 'Pendiente',
                              color: _textoAmbar,
                            )
                          : const _Insignia(
                              icono: Icons.check,
                              texto: 'Notificada',
                              color: AppColors.textSecondary,
                            ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '${existencia != null ? 'Existencia actual' : 'Existencia al disparo'}: '
                    '${Formato.cantidad(cifra.toString())}'
                    '${producto == null ? '' : ' · Mínimo: ${Formato.cantidad(producto!.stockMinimo)}'}',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.black,
                    ),
                  ),
                  if (estado != null) ...[
                    const SizedBox(height: 6),
                    _LineaIcono(
                      icono: iconoEstado,
                      color: colorEstado,
                      texto: estado.etiqueta,
                      negrita: true,
                    ),
                  ],
                  if (sugerencia != null) ...[
                    const SizedBox(height: 6),
                    _LineaIcono(
                      icono: sugerencia.icono,
                      color: sugerencia.color,
                      texto: sugerencia.texto,
                    ),
                  ],
                  const SizedBox(height: 10),
                  Text(
                    textoFecha,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  if (detalleDePar != null)
                    Text(
                      detalleDePar,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
            if (puedeNotificar && grupo.hayPendientes) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton(
                  onPressed: bloqueado ? null : onMarcar,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    side: BorderSide(
                      color: bloqueado
                          ? AppColors.grey.withValues(alpha: 0.5)
                          : AppColors.primary.withValues(alpha: 0.45),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: ocupado
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.primary,
                          ),
                        )
                      : const Text('Marcar como notificada'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Texto de la sugerencia con su icono y color.
class _Sugerencia {
  const _Sugerencia(this.texto, this.icono, this.color);

  final String texto;
  final IconData icono;
  final Color color;
}

/// Linea de la tarjeta con un icono; el estado va siempre con texto, no solo
/// con color.
class _LineaIcono extends StatelessWidget {
  const _LineaIcono({
    required this.icono,
    required this.color,
    required this.texto,
    this.negrita = false,
  });

  final IconData icono;
  final Color color;
  final String texto;
  final bool negrita;

  @override
  Widget build(BuildContext context) {
    // Sin icono: el estado se lee por su texto y su color.
    return Text(
      texto,
      style: TextStyle(
        fontSize: 13,
        height: 1.3,
        fontWeight: negrita ? FontWeight.w700 : FontWeight.w500,
        color: color,
      ),
    );
  }
}

/// Pastilla de estado ("Pendiente" / "Notificada"): icono y texto.
class _Insignia extends StatelessWidget {
  const _Insignia({
    required this.icono,
    required this.texto,
    required this.color,
  });

  final IconData icono;
  final String texto;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(
          texto.toUpperCase(),
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
            color: color,
          ),
        ),
      ),
    );
  }
}

/// Nota breve sobre la lista, con un "Reintentar" opcional.
class _Nota extends StatelessWidget {
  const _Nota({
    required this.icono,
    required this.color,
    required this.texto,
    this.onReintentar,
  });

  final IconData icono;
  final Color color;
  final String texto;
  final VoidCallback? onReintentar;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 2, 0, 2),
      // Barra de color en lugar de icono.
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: color, width: 3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Text(
              texto,
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.35,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          if (onReintentar != null)
            TextButton(
              onPressed: onReintentar,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.primary,
                minimumSize: const Size(48, 40),
              ),
              child: const Text('Reintentar'),
            ),
        ],
      ),
    );
  }
}

/// Estado de pantalla completa (vacio o error), con el mismo aspecto que el de
/// `ListaPaginada`. En el error, el criterio del issue va SIEMPRE primero y la
/// causa del servidor debajo.
class _EstadoMensaje extends StatelessWidget {
  const _EstadoMensaje({
    required this.icono,
    required this.titulo,
    this.criterio,
    this.causa,
    this.onReintentar,
  });

  final IconData icono;
  final String titulo;
  final String? criterio;
  final String? causa;
  final VoidCallback? onReintentar;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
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
            if (criterio != null) ...[
              const SizedBox(height: 8),
              _ContenidoError(criterio: criterio!, causa: causa),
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
      ),
    );
  }
}

/// El texto de error del issue y, debajo, la causa (dos `Text` separados: el
/// criterio queda como texto propio y exacto).
class _ContenidoError extends StatelessWidget {
  const _ContenidoError({
    required this.criterio,
    this.causa,
    this.progreso,
    this.sobreOscuro = false,
  });

  final String criterio;
  final String? causa;

  /// Cuantas alertas alcanzaron a marcarse antes del fallo.
  final String? progreso;

  /// Sobre el fondo oscuro de un SnackBar el texto es blanco.
  final bool sobreOscuro;

  @override
  Widget build(BuildContext context) {
    final principal = sobreOscuro ? Colors.white : AppColors.textSecondary;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: sobreOscuro
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        Text(
          criterio,
          textAlign: sobreOscuro ? TextAlign.start : TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            fontWeight: sobreOscuro ? FontWeight.w600 : FontWeight.normal,
            color: principal,
          ),
        ),
        if (causa != null)
          Text(
            causa!,
            textAlign: sobreOscuro ? TextAlign.start : TextAlign.center,
            style: TextStyle(fontSize: 13, color: principal),
          ),
        if (progreso != null)
          Text(progreso!, style: TextStyle(fontSize: 13, color: principal)),
      ],
    );
  }
}

// ===========================================================================
// Constantes y logica pura (sin Flutter): se prueba directamente
// ===========================================================================

/// Mensaje general de error de la historia (issue #5), tal cual.
const _errorAlertas = 'No fue posible procesar las alertas de stock.';

/// Tope de alertas que se descargan por consulta (el servicio recorre paginas
/// de 100). Si se alcanza, la pestana avisa que hay mas.
const _maximoAlertas = 2000;

/// Colores de texto que SI llegan al contraste 4.5:1 sobre blanco y sobre su
/// propio tinte (los de `AppColors` para estados no llegan).
const _textoVerde = Color(0xFF1B5E20);
const _textoAmbar = Color(0xFF8A4B00);

final Decimal _dos = Decimal.deEntero(2);
final Decimal _uno = Decimal.deEntero(1);

/// Cuanto reponer para dejar el par producto-almacen en el doble de su minimo:
/// `max(2 x minimo - existencia, 0)`, siempre con aritmetica decimal exacta.
/// Es null cuando el producto no tiene minimo (0 o negativo): sin umbral no hay
/// con que calcular.
@visibleForTesting
Decimal? sugerenciaReorden({
  required Decimal minimo,
  required Decimal existencia,
}) {
  if (!minimo.esPositivo) return null;
  final faltante = minimo * _dos - existencia;
  return faltante.esNegativo ? Decimal.cero : faltante;
}

/// Situacion de la existencia frente al minimo. El backend dispara la alerta
/// cuando la existencia es IGUAL o menor al minimo, de ahi tres estados: la
/// igualdad no es "por debajo" aunque ya sea alerta.
@visibleForTesting
enum EstadoAlertaStock {
  repuesto('Stock repuesto'),
  enElMinimo('En el mínimo'),
  bajoElMinimo('Por debajo del mínimo');

  const EstadoAlertaStock(this.etiqueta);

  final String etiqueta;
}

/// Compara la existencia con el minimo (ambos exactos).
@visibleForTesting
EstadoAlertaStock estadoDeAlertaStock({
  required Decimal minimo,
  required Decimal existencia,
}) {
  if (existencia > minimo) return EstadoAlertaStock.repuesto;
  if (existencia == minimo) return EstadoAlertaStock.enElMinimo;
  return EstadoAlertaStock.bajoElMinimo;
}

/// Las alertas de un mismo par producto-almacen, de la mas reciente a la mas
/// antigua.
@visibleForTesting
class GrupoAlertasStock {
  const GrupoAlertasStock._(this.productoId, this.almacenId, this.alertas);

  final String productoId;
  final String almacenId;

  /// Nunca vacia; ordenada de la mas reciente a la mas antigua (a igual
  /// instante, la de id mayor: el servidor no desempata y varias alertas de una
  /// misma transaccion comparten fecha).
  final List<AlertaStock> alertas;

  /// Identifica el par; los ids son UUID, no contienen la barra.
  String get clave => '$productoId|$almacenId';

  AlertaStock get masReciente => alertas.first;

  /// Las que aun esperan acuse (las unicas que se pueden marcar).
  List<AlertaStock> get pendientes =>
      alertas.where((a) => !a.notificada).toList(growable: false);

  bool get hayPendientes => alertas.any((a) => !a.notificada);
}

/// Agrupa las alertas por (producto, almacen) y ordena los grupos de la alerta
/// mas reciente a la mas antigua. Ignora ids repetidos: al recorrer paginas
/// mientras nacen alertas nuevas, una misma fila puede llegar dos veces.
@visibleForTesting
List<GrupoAlertasStock> agruparAlertasStock(Iterable<AlertaStock> alertas) {
  final vistas = <int>{};
  final porPar = <String, List<AlertaStock>>{};
  for (final alerta in alertas) {
    if (!vistas.add(alerta.id)) continue;
    final clave = '${alerta.productoId}|${alerta.almacenId}';
    (porPar[clave] ??= []).add(alerta);
  }

  final grupos = <GrupoAlertasStock>[];
  for (final lista in porPar.values) {
    lista.sort(_masRecientePrimero);
    grupos.add(
      GrupoAlertasStock._(
        lista.first.productoId,
        lista.first.almacenId,
        List<AlertaStock>.unmodifiable(lista),
      ),
    );
  }
  grupos.sort((a, b) => _masRecientePrimero(a.masReciente, b.masReciente));
  return grupos;
}

int _masRecientePrimero(AlertaStock a, AlertaStock b) {
  final fechaA = a.disparadaEn?.microsecondsSinceEpoch ?? 0;
  final fechaB = b.disparadaEn?.microsecondsSinceEpoch ?? 0;
  final porFecha = fechaB.compareTo(fechaA);
  return porFecha != 0 ? porFecha : b.id.compareTo(a.id);
}

/// Clave para cruzar una alerta con su fila de stock: la vista de existencias
/// trae el SKU y el NOMBRE del almacen (no ids), y ambos son unicos por tenant.
String _claveStock(String sku, String almacen) =>
    '${sku.trim()}\u0000${almacen.trim()}';

/// Existencia fisica por par, sumando por si una vista trajera mas de una fila.
Map<String, Decimal> _indexarExistencias(List<StockDisponible> filas) {
  final mapa = <String, Decimal>{};
  for (final fila in filas) {
    final clave = _claveStock(fila.sku, fila.almacen);
    mapa[clave] = (mapa[clave] ?? Decimal.cero) + fila.cantidadDec;
  }
  return mapa;
}

/// Primeros 8 caracteres de un id, para cuando no se pudo resolver el nombre.
String _idCorto(String id) => id.length <= 8 ? id : id.substring(0, 8);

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
