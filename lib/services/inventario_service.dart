import '../core/config/api_constants.dart';
import '../core/network/api_client.dart';
import '../models/inventario.dart';
import '../models/paginado.dart';

/// Inventario del tenant (EP06: RF-53..RF-64 del backend; las HU son RF + 4):
/// catalogos de productos y almacenes, operaciones de stock (movimientos,
/// ajustes y transferencias) y consultas (stock, kardex, alertas y valuacion).
///
/// REPARTO DEL SPRINT: cada HU implementa SOLO su bloque (los marcados con
/// "HUxx"). Los bloques estan separados a proposito para que los pull requests
/// no se pisen. No muevas ni reordenes metodos ajenos.
///
/// Los listados devuelven el sobre paginado y los filtros nulos o vacios no se
/// envian: el backend valida todo parametro presente y un '' provocaria un 400.
/// `tamano` es el `page_size` (el backend responde 20 por defecto y 100 como
/// maximo).
class InventarioService {
  final ApiClient _api = ApiClient.instancia;

  // ===================================================================
  // BASE (ya hecho): consultas de apoyo que usan varias HU
  // ===================================================================

  /// Productos del tenant, paginados. Lo usan los selectores
  /// (screens/inventory/widgets/selectores.dart), el catalogo (HU58) y los
  /// catalogos de nombres (HU67).
  ///
  /// GET [ApiConstants.productos]   query: page, page_size, search (sku o
  /// nombre; distingue acentos), activo (omitido = activos y descontinuados)
  Future<Paginado<Producto>> productos({
    int pagina = 1,
    int? tamano,
    String? busqueda,
    bool? soloActivos,
  }) async {
    final json = await _api.get(
      ApiConstants.productos,
      query: _consulta({
        'page': pagina,
        'page_size': tamano,
        'search': busqueda,
        'activo': soloActivos,
      }),
    );
    return Paginado.fromJson(json, Producto.fromJson);
  }

  /// Almacenes del tenant, paginados. Lo usan los selectores, los filtros y el
  /// listado de HU61.
  ///
  /// GET [ApiConstants.almacenes]   query: page, page_size, search (nombre),
  /// activo
  Future<Paginado<Almacen>> almacenes({
    int pagina = 1,
    int? tamano,
    String? busqueda,
    bool? soloActivos,
  }) async {
    final json = await _api.get(
      ApiConstants.almacenes,
      query: _consulta({
        'page': pagina,
        'page_size': tamano,
        'search': busqueda,
        'activo': soloActivos,
      }),
    );
    return Paginado.fromJson(json, Almacen.fromJson);
  }

  /// Todos los almacenes activos, para los selectores y filtros. Recorre las
  /// paginas: un selector incompleto haria imposible elegir un almacen que
  /// existe.
  Future<List<Almacen>> almacenesActivos() async {
    final acumulados = <Almacen>[];
    var pagina = 1;
    while (true) {
      final lote = await almacenes(
        pagina: pagina,
        tamano: 100,
        soloActivos: true,
      );
      acumulados.addAll(lote.elementos);
      if (!lote.hayMasPaginas) break;
      pagina++;
    }
    return acumulados;
  }

  /// Existencias por producto y almacen (vista v_stock_disponible): fisico,
  /// reservado y disponible. Solo hay fila para los pares que alguna vez
  /// tuvieron un movimiento.
  ///
  /// GET [ApiConstants.stockDisponible]   query: page, page_size, producto_id,
  /// almacen_id
  /// Exige `inventario:stock:leer`. El backend traduce los UUID a las claves
  /// naturales de la vista (sku y nombre del almacen). Lo usan HU63 (consulta
  /// de stock) y, para mostrar o validar existencias, la ficha del producto
  /// (HU58, HU60), el alta de almacen (HU61) y los formularios de HU62, HU64
  /// y HU65.
  Future<Paginado<StockDisponible>> stockDisponible({
    int pagina = 1,
    int? tamano,
    String? productoId,
    String? almacenId,
  }) async {
    final json = await _api.get(
      ApiConstants.stockDisponible,
      query: _consulta({
        'page': pagina,
        'page_size': tamano,
        'producto_id': productoId,
        'almacen_id': almacenId,
      }),
    );
    return Paginado.fromJson(json, StockDisponible.fromJson);
  }

  /// Todas las filas de existencias que cumplen el filtro, recorriendo las
  /// paginas (100 por peticion). El backend no entrega totales por producto:
  /// quien los necesite los suma con `Decimal`.
  Future<List<StockDisponible>> existencias({
    String? productoId,
    String? almacenId,
  }) async {
    final recorrido = await recorrerPaginas<StockDisponible>(
      (pagina) => stockDisponible(
        pagina: pagina,
        tamano: 100,
        productoId: productoId,
        almacenId: almacenId,
      ),
      // Una fila por producto y almacen: el SKU y el nombre del almacen no se
      // repiten dentro del tenant.
      clave: (f) => '${f.sku}\u0000${f.almacen}',
    );
    return recorrido.filas;
  }

  /// Existencia de un producto en un almacen, o null si ese par nunca tuvo
  /// movimientos (no hay fila). Para mostrar "Existencia actual" al registrar
  /// una operacion.
  Future<StockDisponible?> existenciaEn({
    required String productoId,
    required String almacenId,
  }) async {
    final lote = await stockDisponible(
      productoId: productoId,
      almacenId: almacenId,
      tamano: 1,
    );
    return lote.elementos.isEmpty ? null : lote.elementos.first;
  }

  // ===================================================================
  // HU57 - Registro de nuevo producto en el catalogo
  // ===================================================================

  /// Alta de producto. Nace activo.
  ///
  /// POST [ApiConstants.productos]
  ///   body: {sku, nombre, descripcion?, costo_referencia, precio_venta,
  ///          stock_minimo}
  /// Exige `inventario:productos:crear`. 422 "SKU ya existe en este tenant."
  /// (campo 'sku') y 422 si costo o precio son negativos (campos
  /// 'costo_referencia' y 'precio_venta'). Un POST repetido crea otro producto
  /// (no hay idempotencia): el formulario no debe reenviar a ciegas.
  Future<Producto> crearProducto({
    required String sku,
    required String nombre,
    String? descripcion,
    required String costoReferencia,
    required String precioVenta,
    required String stockMinimo,
  }) async {
    final json = await _api.post(ApiConstants.productos, {
      'sku': sku,
      'nombre': nombre,
      if (descripcion != null && descripcion.trim().isNotEmpty)
        'descripcion': descripcion,
      'costo_referencia': costoReferencia,
      'precio_venta': precioVenta,
      'stock_minimo': stockMinimo,
    });
    return Producto.fromJson(json);
  }

  // ===================================================================
  // HU58 - Consulta del catalogo de productos
  // ===================================================================

  // Sin metodo propio: la consulta usa `productos` y `existencias` de la
  // BASE. Si la HU necesita otro (por ejemplo un filtro nuevo), se agrega
  // AQUI, sin tocar la BASE ni los bloques de otras HU.

  // ===================================================================
  // HU59 - Edicion de datos de un producto
  // ===================================================================

  /// Edicion parcial: solo se mandan los campos que cambian.
  ///
  /// PATCH [ApiConstants.productos]{id}/   body: {descripcion?,
  ///   costo_referencia?, precio_venta?, stock_minimo?}
  /// Exige `inventario:productos:editar`. No existe GET de un producto: la
  /// ficha trabaja con el objeto que trajo el catalogo. El backend ignora
  /// `activo` (no hay forma de reactivar) y rechaza con 422 los valores
  /// negativos.
  Future<Producto> editarProducto(
    String id,
    Map<String, dynamic> cambios,
  ) async {
    final json = await _api.patch('${ApiConstants.productos}$id/', cambios);
    return Producto.fromJson(json);
  }

  // ===================================================================
  // HU60 - Baja o descontinuacion de un producto
  // ===================================================================

  /// Baja logica: el backend nunca borra, pone activo=false y conserva el
  /// historial de movimientos y el kardex. No hay endpoint para reactivar y
  /// tampoco valida existencias (la ficha avisa antes de confirmar).
  ///
  /// DELETE [ApiConstants.productos]{id}/   (respuesta: {id, activo})
  /// Exige `inventario:productos:eliminar`.
  Future<void> darDeBajaProducto(String id) async {
    await _api.delete('${ApiConstants.productos}$id/');
  }

  // ===================================================================
  // HU61 - Registro de almacen o bodega
  // ===================================================================

  /// Alta de almacen. Nace activo.
  ///
  /// POST [ApiConstants.almacenes]   body: {nombre, ubicacion?}
  /// Exige `inventario:almacenes:crear`. 422 si el nombre ya existe en el
  /// tenant (campo 'nombre').
  Future<Almacen> crearAlmacen({
    required String nombre,
    String? ubicacion,
  }) async {
    final json = await _api.post(ApiConstants.almacenes, {
      'nombre': nombre,
      if (ubicacion != null && ubicacion.trim().isNotEmpty)
        'ubicacion': ubicacion,
    });
    return Almacen.fromJson(json);
  }

  /// Baja logica de un almacen. El backend NO valida existencias: la regla
  /// "no se elimina un almacen con stock" la aplica la pantalla (consulta
  /// `existencias(almacenId:)` antes de llamar a este metodo).
  ///
  /// DELETE [ApiConstants.almacenes]{id}/   (respuesta: {id, activo})
  /// Exige `inventario:almacenes:eliminar`.
  Future<void> darDeBajaAlmacen(String id) async {
    await _api.delete('${ApiConstants.almacenes}$id/');
  }

  // ===================================================================
  // HU62 - Registro de movimiento de inventario
  // ===================================================================

  /// Entrada o salida manual de stock.
  ///
  /// POST [ApiConstants.movimientos]   body: {tipo: 'entrada'|'salida',
  ///   producto_id, almacen_id, cantidad, costo_unitario?}
  /// Exige `inventario:movimientos:crear`. 422 si la salida deja el stock en
  /// negativo (el cuerpo trae `stock_actual`, ver `ApiException.extra`). El
  /// costo omitido se guarda como NULL (no se toma el del producto).
  Future<void> registrarMovimiento({
    required String tipo,
    required String productoId,
    required String almacenId,
    required String cantidad,
    String? costoUnitario,
  }) async {
    await _api.post(ApiConstants.movimientos, {
      'tipo': tipo,
      'producto_id': productoId,
      'almacen_id': almacenId,
      'cantidad': cantidad,
      if (costoUnitario != null && costoUnitario.trim().isNotEmpty)
        'costo_unitario': costoUnitario,
    });
  }

  // ===================================================================
  // HU63 - Consulta de stock actual y disponible
  // ===================================================================

  // Sin metodo propio: la consulta usa `stockDisponible` y `existencias` de la
  // BASE (las comparten la ficha del producto y los formularios de
  // operaciones). Si la HU necesita otro, se agrega AQUI.

  // ===================================================================
  // HU64 - Registro de ajuste de inventario
  // ===================================================================

  /// Ajuste por conteo fisico o merma. La cantidad lleva signo: positiva suma,
  /// negativa resta; el backend deriva de ahi el tipo de movimiento y rechaza
  /// el cero. El motivo solo admite 'conteo_fisico', 'merma' u 'otro'.
  ///
  /// POST [ApiConstants.ajustes]   body: {motivo, producto_id, almacen_id,
  ///   cantidad}
  /// Exige `inventario:ajustes:crear`. Se aplica de inmediato (no hay flujo de
  /// aprobacion en el backend).
  Future<void> registrarAjuste({
    required String motivo,
    required String productoId,
    required String almacenId,
    required String cantidad,
  }) async {
    await _api.post(ApiConstants.ajustes, {
      'motivo': motivo,
      'producto_id': productoId,
      'almacen_id': almacenId,
      'cantidad': cantidad,
    });
  }

  // ===================================================================
  // HU65 - Transferencia de mercancia entre almacenes
  // ===================================================================

  /// Traslado entre almacenes: el backend lo resuelve como dos movimientos
  /// ligados en una sola transaccion.
  ///
  /// POST [ApiConstants.transferencias]   body: {producto_id,
  ///   almacen_origen_id, almacen_destino_id, cantidad}
  /// Exige `inventario:transferencias:crear`. 422 si origen y destino son el
  /// mismo almacen o si la cantidad supera la existencia fisica del origen.
  Future<void> registrarTransferencia({
    required String productoId,
    required String almacenOrigenId,
    required String almacenDestinoId,
    required String cantidad,
  }) async {
    await _api.post(ApiConstants.transferencias, {
      'producto_id': productoId,
      'almacen_origen_id': almacenOrigenId,
      'almacen_destino_id': almacenDestinoId,
      'cantidad': cantidad,
    });
  }

  // ===================================================================
  // HU66 - Consulta de kardex de un producto
  // ===================================================================

  /// Historial de movimientos (vista v_kardex), de lo mas reciente a lo mas
  /// antiguo. Solo lectura.
  ///
  /// GET [ApiConstants.kardex]
  ///   query: page, page_size, producto_id, almacen_id, tipo, desde, hasta
  ///   (AAAA-MM-DD)
  /// Exige `inventario:kardex:leer`. OJO: el backend valida `desde` y `hasta`
  /// como fecha ISO sin hora (un toIso8601String() completo responde 400) y
  /// compara `hasta` contra las 00:00 de ese dia: para incluir el dia elegido
  /// hay que mandar el siguiente (ver `diaSiguiente` en AuditoriaService).
  /// Las filas no traen saldo: la pantalla lo calcula con `Decimal`.
  Future<Paginado<MovimientoKardex>> kardex({
    int pagina = 1,
    int? tamano,
    String? productoId,
    String? almacenId,
    String? tipo,
    DateTime? desde,
    DateTime? hasta,
  }) async {
    final json = await _api.get(
      ApiConstants.kardex,
      query: _consulta({
        'page': pagina,
        'page_size': tamano,
        'producto_id': productoId,
        'almacen_id': almacenId,
        'tipo': tipo,
        'desde': desde == null ? null : fechaDeConsulta(desde),
        // `hasta` EXCLUYE el dia que se manda (el backend compara contra las
        // 00:00): para que el dia elegido quede dentro se pide el siguiente.
        'hasta': hasta == null ? null : fechaDeConsulta(diaSiguiente(hasta)),
      }),
    );
    return Paginado.fromJson(json, MovimientoKardex.fromJson);
  }

  /// Todas las filas del kardex que cumplen el filtro, recorriendo las paginas
  /// (100 por peticion). Sirve para exportar a CSV y para calcular el saldo
  /// corrido. Se detiene en [maxFilas]; [truncado] avisa que hay mas.
  ///
  /// Ojo: el kardex llega de lo MAS RECIENTE a lo mas antiguo, asi que al
  /// truncar se pierden las filas antiguas. Un saldo corrido calculado con una
  /// lista truncada es incorrecto: quien lo calcule debe omitirlo cuando
  /// [truncado] sea true (es lo que hace `KardexTab`).
  Future<({List<MovimientoKardex> filas, bool truncado})> kardexCompleto({
    String? productoId,
    String? almacenId,
    String? tipo,
    DateTime? desde,
    DateTime? hasta,
    int maxFilas = 5000,
  }) async {
    final acumuladas = <MovimientoKardex>[];
    var pagina = 1;
    while (true) {
      final lote = await kardex(
        pagina: pagina,
        tamano: 100,
        productoId: productoId,
        almacenId: almacenId,
        tipo: tipo,
        desde: desde,
        hasta: hasta,
      );
      acumuladas.addAll(lote.elementos);
      if (!lote.hayMasPaginas) return (filas: acumuladas, truncado: false);
      if (acumuladas.length >= maxFilas) {
        return (filas: acumuladas.sublist(0, maxFilas), truncado: true);
      }
      pagina++;
    }
  }

  /// Dia de calendario como lo espera el backend: AAAA-MM-DD, sin hora ni
  /// zona.
  static String fechaDeConsulta(DateTime fecha) {
    String dd(int n, int ancho) => n.toString().padLeft(ancho, '0');
    return '${dd(fecha.year, 4)}-${dd(fecha.month, 2)}-${dd(fecha.day, 2)}';
  }

  /// El dia siguiente a [fecha]. Aritmetica de CALENDARIO: sumar una `Duration`
  /// de 24 h se equivoca en los dias con cambio de hora.
  static DateTime diaSiguiente(DateTime fecha) =>
      DateTime(fecha.year, fecha.month, fecha.day + 1);

  // ===================================================================
  // HU67 - Alerta de stock minimo
  // ===================================================================

  /// Alertas de stock por debajo del minimo, de la mas reciente a la mas
  /// antigua. Traen producto_id y almacen_id crudos (no nombres).
  ///
  /// GET [ApiConstants.alertasStockMinimo]
  ///   query: page, page_size, notificada, producto_id, almacen_id
  /// Exige `inventario:alertas:leer`. `notificada` omitido = todas; un valor
  /// vacio equivale a false (por eso no se manda cuando no hay filtro).
  Future<Paginado<AlertaStock>> alertas({
    int pagina = 1,
    int? tamano,
    bool? notificada,
    String? productoId,
    String? almacenId,
  }) async {
    final json = await _api.get(
      ApiConstants.alertasStockMinimo,
      query: _consulta({
        'page': pagina,
        'page_size': tamano,
        'notificada': notificada,
        'producto_id': productoId,
        'almacen_id': almacenId,
      }),
    );
    return Paginado.fromJson(json, AlertaStock.fromJson);
  }

  /// Todas las alertas que cumplen el filtro, recorriendo las paginas. Se
  /// detiene en [maxFilas]; [truncado] avisa que quedaron alertas sin leer (las
  /// mas ANTIGUAS: se recorre de la mas reciente a la mas antigua).
  Future<({List<AlertaStock> filas, bool truncado})> alertasCompletas({
    bool? notificada,
    int maxFilas = 2000,
  }) {
    return recorrerPaginas<AlertaStock>(
      (pagina) => alertas(pagina: pagina, tamano: 100, notificada: notificada),
      clave: (a) => a.id,
      maxFilas: maxFilas,
    );
  }

  /// Marca la alerta como notificada (acuse de recibo); la alerta se conserva.
  /// No envia ningun correo y no se puede deshacer.
  ///
  /// POST [ApiConstants.alertaNotificar]
  /// Exige `inventario:alertas:notificar`.
  Future<void> marcarAlertaNotificada(int id) async {
    await _api.post(ApiConstants.alertaNotificar(id));
  }

  /// Catalogo de productos indexado por id, para resolver nombres en las
  /// alertas. No existe un GET de un producto, asi que recorre las paginas.
  Future<Map<String, Producto>> catalogoProductosPorId() async {
    final catalogo = <String, Producto>{};
    var pagina = 1;
    while (true) {
      final lote = await productos(pagina: pagina, tamano: 100);
      for (final p in lote.elementos) {
        catalogo[p.id] = p;
      }
      if (!lote.hayMasPaginas) return catalogo;
      pagina++;
    }
  }

  /// Catalogo de almacenes (activos e inactivos) indexado por id.
  Future<Map<String, Almacen>> catalogoAlmacenesPorId() async {
    final catalogo = <String, Almacen>{};
    var pagina = 1;
    while (true) {
      final lote = await almacenes(pagina: pagina, tamano: 100);
      for (final a in lote.elementos) {
        catalogo[a.id] = a;
      }
      if (!lote.hayMasPaginas) return catalogo;
      pagina++;
    }
  }

  // ===================================================================
  // HU68 - Consulta de valuacion monetaria del inventario
  // ===================================================================

  /// Valuacion a costo de referencia por producto y almacen (vista
  /// v_valuacion_inventario).
  ///
  /// GET [ApiConstants.valuacion]   query: page, page_size, producto_id,
  /// almacen_id
  /// Exige `inventario:valuacion:leer`. El backend no entrega un total
  /// general: la pantalla lo suma con `Decimal` recorriendo todas las paginas.
  Future<Paginado<Valuacion>> valuacion({
    int pagina = 1,
    int? tamano,
    String? productoId,
    String? almacenId,
  }) async {
    final json = await _api.get(
      ApiConstants.valuacion,
      query: _consulta({
        'page': pagina,
        'page_size': tamano,
        'producto_id': productoId,
        'almacen_id': almacenId,
      }),
    );
    return Paginado.fromJson(json, Valuacion.fromJson);
  }

  /// Todas las filas de la valuacion que cumplen el filtro, recorriendo las
  /// paginas (100 por peticion): el backend no entrega un total general, asi
  /// que la pantalla lo suma con `Decimal`.
  ///
  /// Sin filas repetidas ni saltadas (ver [recorrerPaginas]): un renglon de
  /// mas o de menos cambiaria el total general.
  Future<List<Valuacion>> valuacionCompleta({
    String? productoId,
    String? almacenId,
  }) async {
    final recorrido = await recorrerPaginas<Valuacion>(
      (pagina) => valuacion(
        pagina: pagina,
        tamano: 100,
        productoId: productoId,
        almacenId: almacenId,
      ),
      clave: (f) => '${f.sku}\u0000${f.almacen}',
    );
    return recorrido.filas;
  }

  // ===================================================================
  // BASE (ya hecho)
  // ===================================================================

  /// Recorre TODAS las paginas de un listado y devuelve las filas sin repetir.
  ///
  /// El backend ordena algunos listados por columnas que pueden empatar
  /// (stock y valuacion por nombre de producto y de almacen; alertas por
  /// instante de disparo, y las dos alertas de una transferencia comparten
  /// instante). Con empates en el borde de una pagina la misma fila puede salir
  /// en dos paginas y otra no salir en ninguna, y un renglon de mas o de menos
  /// cambia, por ejemplo, el total de la valuacion. Por eso: se descartan las
  /// repetidas por [clave] y, si lo reunido no coincide con el total que
  /// declara el servidor, se recorre una vez mas.
  ///
  /// Con [maxFilas] se detiene al reunir esa cantidad (y [truncado] avisa que
  /// quedaban mas, las mas antiguas si el listado viene de lo mas reciente a lo
  /// mas antiguo).
  Future<({List<T> filas, bool truncado})> recorrerPaginas<T>(
    Future<Paginado<T>> Function(int pagina) pedir, {
    required Object Function(T fila) clave,
    int? maxFilas,
  }) async {
    var filas = <T>[];
    for (var intento = 0; ; intento++) {
      final vistas = <Object>{};
      filas = <T>[];
      var total = 0;
      var pagina = 1;
      var truncado = false;
      while (true) {
        final lote = await pedir(pagina);
        total = lote.total;
        for (final fila in lote.elementos) {
          if (vistas.add(clave(fila))) filas.add(fila);
        }
        if (!lote.hayMasPaginas) break;
        if (maxFilas != null && filas.length >= maxFilas) {
          truncado = true;
          break;
        }
        pagina++;
      }
      if (truncado && filas.length > maxFilas!) {
        filas = filas.sublist(0, maxFilas);
      }
      // Lo reunido debe llegar al total del servidor (salvo que se haya cortado
      // a proposito). Si faltan filas (una se salto en el borde de una pagina)
      // se intenta una vez mas; si sigue sin cuadrar se entrega lo reunido: es
      // lo mejor que se puede hacer. Que sobren no es un empate: es un
      // registro nuevo que entro mientras se leia.
      if (truncado || filas.length >= total || intento >= 1) {
        return (filas: filas, truncado: truncado);
      }
    }
  }

  /// Descarta parametros nulos o vacios antes de armar el query string. Los
  /// booleanos viajan como 'true' / 'false', que es lo que lee el backend.
  Map<String, dynamic> _consulta(Map<String, dynamic> parametros) {
    final limpio = <String, dynamic>{};
    parametros.forEach((clave, valor) {
      if (valor == null) return;
      if (valor is String && valor.trim().isEmpty) return;
      limpio[clave] = valor is bool ? (valor ? 'true' : 'false') : valor;
    });
    return limpio;
  }
}
