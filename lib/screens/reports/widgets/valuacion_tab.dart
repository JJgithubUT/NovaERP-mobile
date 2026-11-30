import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/auth/permisos.dart';
import '../../../core/config/app_colors.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/decimal.dart';
import '../../../core/utils/formato.dart';
import '../../../models/inventario.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/inventario_cambios.dart';
import '../../../services/inventario_service.dart';
import '../../inventory/widgets/chip_filtro.dart';
import '../../inventory/widgets/mensajes_error.dart';
import '../../inventory/widgets/selectores.dart';

/// HU68 - Consulta de valuacion monetaria del inventario.
///
/// Que hace: calcula cuanto vale el inventario. El backend entrega una linea
/// por producto y almacen (cantidad, costo de referencia y valor total) pero no
/// un total general: se piden TODAS las lineas (`valuacionCompleta`, todas las
/// paginas) y el total se suma aqui con `Decimal`, sin `double` y sin
/// redondear linea por linea (cada valor trae hasta 7 decimales; el cero llega
/// como "0E-7" y nunca se muestra en notacion cientifica).
///
/// Arriba, FUERA de la lista, van los filtros por producto y almacen (selectores
/// de la base, con los descontinuados e inactivos incluidos), la pastilla
/// "Ocultar existencias en cero" (activa al arrancar; solo esconde lineas, el
/// total siempre las incluye) y el metodo de valuacion con el boton para
/// actualizar. Debajo, una lista local con la tarjeta de resumen ("Valor total
/// del inventario", lineas y unidades, la hora del calculo y los subtotales por
/// almacen cuando hay mas de uno) y una fila por linea: producto, SKU y
/// almacen, "cantidad x costo" y el valor total.
///
/// Los chips de filtro solo se ofrecen a quien puede leer productos y
/// almacenes (`inventario:productos:leer` / `inventario:almacenes:leer`): sin
/// ese permiso el selector respondia 403 apenas se abria.
///
/// Esta pestana vive en Reportes, lejos de las pantallas que cambian el
/// inventario. Se mantiene al dia escuchando `InventarioCambios.version`: tras
/// un movimiento, un ajuste, una transferencia o la edicion o baja de un
/// producto se vuelve a calcular sola (si ya estaba abierta). Ademas la tarjeta
/// dice cuando se calculo el resultado y el boton de actualizar (o deslizar
/// hacia abajo) lo vuelve a calcular a mano.
///
/// Criterios (issue #4): consulta por almacen y/o producto con cantidad, costo
/// de referencia y valor total; se indica el metodo de valuacion vigente junto
/// al resultado. El criterio habla de PEPS o costo promedio ponderado "por
/// tenant", pero el backend usa UN solo metodo (valor = cantidad x costo de
/// referencia vigente del producto) y no guarda ninguna configuracion: se
/// muestra ese metodo, siempre, y no se ofrecen los otros como opciones.
/// Error: "No fue posible calcular la valuación monetaria del inventario."
///
/// Vive en screens/reports porque `Permisos.puertaReportes` incluye
/// `valuacionLeer`. Contrato que usa ReportesScreen: la clase `ValuacionTab`
/// (sin parametros) con su estado publico `ValuacionTabState` y el metodo
/// [ValuacionTabState.recargar]. Conservar esos nombres.
///
/// La pestana conserva sus filtros y el scroll al cambiar de pestana
/// (`AutomaticKeepAliveClientMixin`).
class ValuacionTab extends StatefulWidget {
  const ValuacionTab({super.key});

  @override
  State<ValuacionTab> createState() => ValuacionTabState();
}

// ------------------------------------------------------------- logica pura

/// Una linea tiene existencia cuando su cantidad no es cero.
bool valuacionConExistencia(Valuacion fila) => !fila.cantidadDec.esCero;

/// Total, lineas y unidades de un conjunto de lineas de valuacion.
class ResumenValuacion {
  const ResumenValuacion({
    required this.total,
    required this.lineas,
    required this.unidades,
  });

  final Decimal total;
  final int lineas;
  final Decimal unidades;
}

/// Suma EXACTA (con `Decimal`) del valor y de las unidades de [filas].
ResumenValuacion resumirValuacion(Iterable<Valuacion> filas) {
  var total = Decimal.cero;
  var unidades = Decimal.cero;
  var lineas = 0;
  for (final fila in filas) {
    total += fila.valorTotalDec;
    unidades += fila.cantidadDec;
    lineas++;
  }
  return ResumenValuacion(total: total, lineas: lineas, unidades: unidades);
}

/// El valor de un almacen (sus lineas con existencia).
class SubtotalAlmacen {
  const SubtotalAlmacen({
    required this.almacen,
    required this.valor,
    required this.lineas,
    required this.unidades,
  });

  final String almacen;
  final Decimal valor;
  final int lineas;
  final Decimal unidades;
}

/// Subtotal por almacen de las lineas con existencia (las demas no aportan
/// nada), del que mas vale al que menos; a igual valor, por nombre. El
/// almacen se identifica por su nombre: el backend no manda su id y el nombre
/// es unico en el tenant.
List<SubtotalAlmacen> subtotalesPorAlmacen(Iterable<Valuacion> filas) {
  final grupos = <String, List<Valuacion>>{};
  for (final fila in filas) {
    if (!valuacionConExistencia(fila)) continue;
    (grupos[fila.almacen] ??= <Valuacion>[]).add(fila);
  }
  final subtotales = <SubtotalAlmacen>[];
  for (final grupo in grupos.entries) {
    final resumen = resumirValuacion(grupo.value);
    subtotales.add(
      SubtotalAlmacen(
        almacen: grupo.key,
        valor: resumen.total,
        lineas: resumen.lineas,
        unidades: resumen.unidades,
      ),
    );
  }
  subtotales.sort((a, b) {
    final porValor = b.valor.compareTo(a.valor);
    return porValor != 0 ? porValor : a.almacen.compareTo(b.almacen);
  });
  return subtotales;
}

/// Costo unitario con los decimales que de verdad trae (hasta 4) y al menos
/// dos: "137.5000" -> "$137.50" y "12.3456" -> "$12.3456". Con solo dos
/// decimales, "3 x $12.35" no cuadraria con el total mostrado.
String formatoCostoUnitario(String? valor) {
  final numero = Decimal.tryParse(valor);
  if (numero == null) return Formato.moneda(valor);

  final partes = numero.abs().toStringAsFixed(4).split('.');
  var fraccion = partes[1];
  while (fraccion.length > 2 && fraccion.endsWith('0')) {
    fraccion = fraccion.substring(0, fraccion.length - 1);
  }
  // Reutiliza el agrupado de miles de `Formato.moneda` y le quita los dos
  // decimales para poner los propios.
  final entero = Formato.moneda(
    partes[0],
  ).substring(1).replaceFirst(RegExp(r'\.00$'), '');
  final esCero = partes[0] == '0' && fraccion.replaceAll('0', '').isEmpty;
  return '${numero.esNegativo && !esCero ? '-' : ''}\$$entero.$fraccion';
}

// ----------------------------------------------------------------- pestana

class ValuacionTabState extends State<ValuacionTab>
    with AutomaticKeepAliveClientMixin<ValuacionTab> {
  static const _errorConsulta =
      'No fue posible calcular la valuación monetaria del inventario.';

  /// El unico metodo que existe en el backend; se muestra SIEMPRE (con
  /// resultado, vacio, cargando o en error).
  static const _metodo =
      'Método de valuación: costo de referencia vigente de cada producto';

  final _servicio = InventarioService();

  Producto? _producto;
  Almacen? _almacen;
  bool _ocultarCeros = true;
  bool _eligiendo = false;

  // Todas las lineas que cumplen los filtros. null y sin error = cargando.
  List<Valuacion>? _filas;
  Object? _error;

  // Cuando llegaron las lineas (hora de este dispositivo): la tarjeta lo
  // muestra para que se vea que tan reciente es el resultado.
  DateTime? _calculadoEn;

  // Sube con cada consulta: una respuesta que llega con otra generacion es de
  // unos filtros anteriores y se ignora.
  int _generacion = 0;

  bool get _cargando => _filas == null && _error == null;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    InventarioCambios.version.addListener(_alCambiarInventario);
    _pedir(++_generacion);
  }

  @override
  void dispose() {
    InventarioCambios.version.removeListener(_alCambiarInventario);
    super.dispose();
  }

  /// Algo cambio en el inventario (movimiento, ajuste, transferencia, edicion o
  /// baja de un producto): las cifras que se ven ya no son las vigentes.
  void _alCambiarInventario() {
    if (mounted) _recargar();
  }

  /// Vuelve a calcular la valuacion con los filtros vigentes.
  void recargar() {
    _recargar();
  }

  Future<void> _recargar() async {
    if (!mounted) return;
    setState(() {
      _filas = null;
      _error = null;
    });
    await _pedir(++_generacion);
  }

  Future<void> _pedir(int generacion) async {
    try {
      final filas = await _servicio.valuacionCompleta(
        productoId: _producto?.id,
        almacenId: _almacen?.id,
      );
      if (!mounted || generacion != _generacion) return;
      setState(() {
        _filas = filas;
        _calculadoEn = DateTime.now();
      });
    } catch (error) {
      // Se atrapa todo (no solo ApiException): la pestana nunca debe quedarse
      // girando.
      if (!mounted || generacion != _generacion) return;
      setState(() => _error = error);
    }
  }

  void _aplicarFiltro(void Function() cambio) {
    setState(cambio);
    _recargar();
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

  @override
  Widget build(BuildContext context) {
    super.build(context); // obligatorio con AutomaticKeepAliveClientMixin

    // Los selectores de producto y de almacen consultan los catalogos: sin su
    // permiso de lectura responderian 403 al abrirse, asi que no se ofrecen.
    final sesion = context.watch<AuthProvider>();
    final verProductos = sesion.puede(Permisos.productosLeer);
    final verAlmacenes = sesion.puede(Permisos.almacenesLeer);

    // Los filtros y el metodo viven FUERA de la lista: dentro, no se verian
    // mientras carga o falla.
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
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
                FilterChip(
                  label: const Text('Ocultar existencias en cero'),
                  selected: _ocultarCeros,
                  showCheckmark: true,
                  checkmarkColor: AppColors.primary,
                  selectedColor: AppColors.primary.withValues(alpha: 0.12),
                  backgroundColor: AppColors.white,
                  side: BorderSide(
                    color: _ocultarCeros
                        ? AppColors.primary.withValues(alpha: 0.5)
                        : AppColors.grey.withValues(alpha: 0.5),
                  ),
                  labelStyle: TextStyle(
                    fontSize: 13,
                    fontWeight: _ocultarCeros
                        ? FontWeight.w600
                        : FontWeight.w500,
                    color: _ocultarCeros ? AppColors.primary : AppColors.black,
                  ),
                  onSelected: (valor) => setState(() => _ocultarCeros = valor),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 4, 0),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  _metodo,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              // Esta pestana vive en Reportes y nada la avisa cuando cambia el
              // inventario: el boton (y la hora de calculo de la tarjeta)
              // dejan al usuario volver a calcular cuando lo necesite.
              IconButton(
                tooltip: 'Actualizar valuación',
                icon: const Icon(Icons.refresh),
                color: AppColors.primary,
                onPressed: _cargando ? null : _recargar,
              ),
            ],
          ),
        ),
        Expanded(child: _cuerpo()),
      ],
    );
  }

  Widget _cuerpo() {
    final error = _error;
    if (error != null) {
      return _Desplazable(
        hijo: _EstadoConsulta.deError(
          error,
          criterio: _errorConsulta,
          onReintentar: _recargar,
        ),
      );
    }

    final filas = _filas;
    if (filas == null) return const _Cargando();

    if (filas.isEmpty) {
      return _Desplazable(
        onRefresh: _recargar,
        hijo: const _EstadoConsulta(
          icono: Icons.savings_outlined,
          titulo: 'Sin inventario que valuar con estos filtros.',
        ),
      );
    }

    // El total y los subtotales cuentan TODAS las lineas, aunque las de cero
    // esten ocultas: un cero no suma, pero tampoco hay que esconderlo del
    // conteo.
    final visibles = _ocultarCeros
        ? filas.where(valuacionConExistencia).toList()
        : filas;
    final resumen = resumirValuacion(filas);
    final subtotales = _almacen == null
        ? subtotalesPorAlmacen(filas)
        : const <SubtotalAlmacen>[];
    final ocultas = filas.length - visibles.length;

    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: _recargar,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: visibles.isEmpty ? 2 : visibles.length + 1,
        itemBuilder: (contexto, indice) {
          if (indice == 0) {
            return _TarjetaResumen(
              resumen: resumen,
              ocultas: ocultas,
              subtotales: subtotales,
              calculadoEn: _calculadoEn,
            );
          }
          if (visibles.isEmpty) return const _SinLineasConExistencia();
          return _FilaValuacion(fila: visibles[indice - 1]);
        },
      ),
    );
  }
}

// -------------------------------------------------------------------- textos

String _textoLineas(int cuantas) =>
    cuantas == 1 ? '1 línea' : '$cuantas líneas';

String _textoUnidades(Decimal unidades) {
  final texto = Formato.cantidad(unidades.toString());
  return texto == '1' ? '1 unidad' : '$texto unidades';
}

String _moneda(Decimal valor) => Formato.moneda(valor.toString());

// ------------------------------------------------------------------ tarjeta

/// Resumen del resultado: valor total, lineas y unidades, lo que se oculta por
/// estar en cero y los subtotales por almacen.
class _TarjetaResumen extends StatelessWidget {
  const _TarjetaResumen({
    required this.resumen,
    required this.ocultas,
    required this.subtotales,
    required this.calculadoEn,
  });

  final ResumenValuacion resumen;
  final int ocultas;
  final List<SubtotalAlmacen> subtotales;

  /// Cuando se calculo (hora local de este dispositivo).
  final DateTime? calculadoEn;

  @override
  Widget build(BuildContext context) {
    final total = _moneda(resumen.total);
    final conteo =
        '${_textoLineas(resumen.lineas)} · ${_textoUnidades(resumen.unidades)}';
    final calculado = calculadoEn == null
        ? null
        : 'Calculado el ${Formato.fechaHora(calculadoEn)}';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Material(
        color: AppColors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: AppColors.grey.withValues(alpha: 0.4)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                container: true,
                label:
                    'Valor total del inventario: $total. $conteo.'
                    '${calculado == null ? '' : ' $calculado.'}',
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Valor total del inventario',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.black,
                        ),
                      ),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          total,
                          style: const TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        conteo,
                        style: const TextStyle(
                          fontSize: 14,
                          color: AppColors.black,
                        ),
                      ),
                      if (ocultas > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            ocultas == 1
                                ? '1 línea sin existencia oculta'
                                : '$ocultas líneas sin existencia ocultas',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      if (calculado != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            calculado,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (subtotales.length > 1) ...[
                const SizedBox(height: 8),
                Divider(
                  height: 1,
                  color: AppColors.grey.withValues(alpha: 0.5),
                ),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(bottom: 4),
                  shape: const Border(),
                  collapsedShape: const Border(),
                  iconColor: AppColors.primary,
                  collapsedIconColor: AppColors.textSecondary,
                  title: const Text(
                    'Subtotales por almacén',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.black,
                    ),
                  ),
                  children: [
                    for (final subtotal in subtotales)
                      _FilaSubtotal(subtotal: subtotal),
                  ],
                ),
              ] else
                const SizedBox(height: 6),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilaSubtotal extends StatelessWidget {
  const _FilaSubtotal({required this.subtotal});

  final SubtotalAlmacen subtotal;

  @override
  Widget build(BuildContext context) {
    final valor = _moneda(subtotal.valor);
    final detalle =
        '${_textoLineas(subtotal.lineas)} · '
        '${_textoUnidades(subtotal.unidades)}';

    return Semantics(
      // Solo el nombre: los almacenes ya se llaman "Almacén Central", "Almacén
      // Oaxaca"... y anteponer la palabra la hacia leer dos veces.
      label: '${subtotal.almacen}: $valor. $detalle.',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      subtotal.almacen,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.black,
                      ),
                    ),
                    Text(
                      detalle,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    valor,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.black,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// -------------------------------------------------------------------- filas

/// Una linea de la valuacion: producto, SKU y almacen, "cantidad x costo" y,
/// a la derecha, el valor total.
class _FilaValuacion extends StatelessWidget {
  const _FilaValuacion({required this.fila});

  final Valuacion fila;

  @override
  Widget build(BuildContext context) {
    final cantidad = Formato.cantidad(fila.cantidad);
    final costo = formatoCostoUnitario(fila.costoReferencia);
    final valor = Formato.moneda(fila.valorTotal);
    final sinExistencia = !valuacionConExistencia(fila);

    return Column(
      children: [
        Semantics(
          label:
              '${fila.producto}, SKU ${fila.sku}, almacén ${fila.almacen}. '
              '$cantidad por $costo. Valor total $valor.',
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
                        Text(
                          '$cantidad × $costo',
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
                    constraints: const BoxConstraints(maxWidth: 140),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        valor,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: sinExistencia
                              ? AppColors.textSecondary
                              : AppColors.black,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const Divider(height: 1, indent: 16, endIndent: 16),
      ],
    );
  }
}

/// Aviso cuando hay lineas pero todas estan en cero y estan ocultas.
class _SinLineasConExistencia extends StatelessWidget {
  const _SinLineasConExistencia();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.fromLTRB(32, 24, 32, 24),
      child: Text(
        'No hay líneas con existencia. Desactive “Ocultar existencias en cero” '
        'para ver las líneas en cero.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
      ),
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
        semanticsLabel: 'Calculando la valuación',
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
          Icon(icono, size: 48, color: AppColors.grey),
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
            OutlinedButton.icon(
              onPressed: onReintentar,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Reintentar'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primary,
              ),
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
