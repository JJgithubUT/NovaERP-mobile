import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/auth/permisos.dart';
import '../../../core/config/app_colors.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/decimal.dart';
import '../../../core/utils/formato.dart';
import '../../../core/utils/validadores.dart';
import '../../../core/widgets/campo_formulario.dart';
import '../../../models/inventario.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/inventario_service.dart';
import '../widgets/mensajes_error.dart';
import '../widgets/pantalla_formulario.dart';
import '../widgets/selectores.dart';
import '../widgets/tarjeta_existencia.dart';

/// HU62 - Registro de movimiento de inventario (entrada o salida manual).
/// Devuelve true si se registro.
///
/// Que hace: el usuario elige el tipo (Entrada o Salida), el producto y el
/// almacen (solo activos, con los selectores de la base), la cantidad y, si
/// quiere, un costo unitario. Mientras captura ve la existencia actual del par
/// producto-almacen y el saldo que quedaria (`TarjetaExistencia`). Guarda con
/// `InventarioService.registrarMovimiento`; el boton se bloquea mientras envia
/// porque el backend no tiene idempotencia (un reintento duplicaria el
/// movimiento) y la pantalla no se puede cerrar a medio envio.
///
/// Sin el permiso de existencias (`inventario:stock:leer`) no se muestra la
/// tarjeta ni se valida la salida en el cliente: decide el servidor y su 422
/// explica la existencia. Lo mismo pasa si la existencia del par no se conoce
/// (nunca tuvo movimientos o la consulta fallo): no se inventa un bloqueo.
///
/// Pantalla chica y accesibilidad: todos los campos van en un solo hijo de la
/// lista de la base (que solo construye lo cercano a la pantalla), asi la
/// validacion nunca se salta un campo y, si algo falla, la vista sube hasta el
/// primer campo con error. Cada campo de texto se une a su etiqueta para el
/// lector de pantalla y el aviso de un campo admite hasta 3 lineas (el numero
/// del final de "La salida supera la existencia actual (X)." no se corta).
///
/// Criterios (issue #11):
///  - CA1 ninguna salida deja el stock por debajo de cero. Antes de enviar se
///    compara la cantidad con la existencia FISICA ya cargada ("La salida
///    supera la existencia actual (X)."). Si ese dato estaba viejo, el
///    servidor responde 422 con `stock_actual`: se muestra "Existencia actual:
///    X." y la tarjeta se vuelve a consultar. El backend no tiene "backorder":
///    el bloqueo es igual para todos.
///  - CA2 tipo, producto, almacen, cantidad y costo se capturan aqui; el saldo
///    resultante se calcula en vivo y se muestra, pero el backend NO lo
///    guarda (el kardex lo calcula la HU66); usuario y hora los fija el
///    servidor con el usuario del token y su reloj.
///  - CA3 el kardex es append-only: no existe editar ni borrar; la nota del
///    formulario indica que se corrige con un movimiento inverso o un ajuste.
///  - CA4 documento de origen: el servidor fija "manual"; se muestra como dato
///    informativo (el cliente no puede enviarlo).
///  - CA5 error general: "No fue posible registrar el movimiento de
///    inventario." (siempre primero; debajo, la causa que explica el
///    servidor).
///
/// El costo unitario es opcional e informativo: el backend lo guarda en el
/// movimiento pero no cambia el costo de referencia del producto (solo las
/// recepciones de compra lo hacen), y vacio queda NULL (no toma el del
/// producto).
///
/// Contrato que usa InventarioScreen: la funcion `abrirMovimiento`.
/// Conservar el nombre y la firma.
Future<bool> abrirMovimiento(BuildContext context) async {
  final guardado = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const _FormularioMovimiento(),
    ),
  );
  return guardado ?? false;
}

// ---------------------------------------------------------------------------
// Logica pura (sin Flutter): se prueba directamente en
// test/movimiento_form_test.dart.
// ---------------------------------------------------------------------------

/// Cantidad capturada como decimal exacto, o null si el texto no es una
/// cantidad valida de operacion (vacia, mal formada, cero o con demasiados
/// digitos).
@visibleForTesting
Decimal? cantidadDeMovimiento(String? texto) {
  if (Validadores.cantidadPositiva(texto) != null) return null;
  return Decimal.tryParse(texto!.trim());
}

/// Efecto del movimiento sobre la existencia fisica: la cantidad con signo
/// (positiva en una entrada, negativa en una salida), o null mientras no haya
/// una cantidad valida. Es lo que recibe `TarjetaExistencia.cambio` para pintar
/// el saldo resultante.
@visibleForTesting
Decimal? cambioDeMovimiento({required String tipo, String? cantidad}) {
  final valor = cantidadDeMovimiento(cantidad);
  if (valor == null) return null;
  return tipo == 'salida' ? -valor : valor;
}

/// Mensaje de campo cuando una SALIDA pide mas de lo que hay, o null si no
/// aplica (es una entrada, no hay cantidad valida o no se conoce la
/// existencia).
///
/// Se compara con la existencia FISICA, que es lo que valida el servidor (no
/// con la disponible): una salida de mercancia reservada si la acepta el
/// backend. [existencia] es null cuando el par nunca tuvo movimientos o la
/// consulta fallo (por ejemplo sin permiso de stock): en ese caso no se
/// bloquea nada y decide el servidor.
@visibleForTesting
String? errorSalidaSuperaExistencia({
  required String tipo,
  String? cantidad,
  StockDisponible? existencia,
}) {
  if (tipo != 'salida' || existencia == null) return null;
  final pedida = cantidadDeMovimiento(cantidad);
  if (pedida == null) return null;
  if (pedida <= existencia.cantidadDec) return null;
  return 'La salida supera la existencia actual '
      '(${Formato.cantidad(existencia.cantidad)}).';
}

// ---------------------------------------------------------------------------
// Formulario
// ---------------------------------------------------------------------------

class _FormularioMovimiento extends StatefulWidget {
  const _FormularioMovimiento();

  @override
  State<_FormularioMovimiento> createState() => _FormularioMovimientoState();
}

class _FormularioMovimientoState extends State<_FormularioMovimiento> {
  static const _criterio =
      'No fue posible registrar el movimiento de inventario.';

  final _formKey = GlobalKey<FormState>();
  final _servicio = InventarioService();
  final _cantidad = TextEditingController();
  final _costo = TextEditingController();

  // Para llevar la vista al primer campo con error cuando el formulario es
  // mas alto que la pantalla.
  final _llaveProducto = GlobalKey();
  final _llaveAlmacen = GlobalKey();
  final _llaveCantidad = GlobalKey();
  final _llaveCosto = GlobalKey();

  /// 'entrada' o 'salida' (los unicos tipos manuales que acepta el backend).
  String _tipo = 'entrada';
  Producto? _producto;
  Almacen? _almacen;

  /// Fila de existencias del par elegido, tal como la cargo la tarjeta. Es null
  /// si el par nunca tuvo movimientos, si la consulta fallo o mientras carga:
  /// en esos casos no se valida la salida en el cliente y decide el servidor.
  StockDisponible? _existencia;

  /// Sube cuando hay que volver a consultar la existencia aunque no cambie el
  /// par (tras un 422 de stock): cambia la Key de la tarjeta.
  int _versionTarjeta = 0;

  String? _errorProducto;
  String? _errorAlmacen;

  bool _enviando = false;
  String? _error;
  String? _campoConError;

  @override
  void dispose() {
    _cantidad.dispose();
    _costo.dispose();
    super.dispose();
  }

  // ----------------------------------------------------------- selecciones

  Future<void> _elegirProducto() async {
    final elegido = await elegirProducto(context);
    if (!mounted || elegido == null) return;
    setState(() {
      if (elegido.id != _producto?.id) {
        _alCambiarElPar();
      } else {
        _quitarErrorDe('producto_id');
      }
      _producto = elegido;
      _errorProducto = null;
    });
  }

  Future<void> _elegirAlmacen() async {
    final elegido = await elegirAlmacen(context);
    if (!mounted || elegido == null) return;
    setState(() {
      if (elegido.id != _almacen?.id) {
        _alCambiarElPar();
      } else {
        _quitarErrorDe('almacen_id');
      }
      _almacen = elegido;
      _errorAlmacen = null;
    });
  }

  /// Otro producto u otro almacen: la existencia cargada y cualquier error del
  /// servidor ya no corresponden a lo que se va a enviar.
  void _alCambiarElPar() {
    _existencia = null;
    _error = null;
    _campoConError = null;
  }

  /// Quita el resaltado (y el aviso que lo explica) cuando el usuario toca el
  /// campo que el servidor senalo.
  void _quitarErrorDe(String campo) {
    if (_campoConError != campo) return;
    _campoConError = null;
    _error = null;
  }

  /// Un cambio en un campo de texto reconstruye el formulario: la tarjeta
  /// recalcula el saldo en vivo y las validaciones se vuelven a evaluar.
  void _alEditar(String campo) => setState(() => _quitarErrorDe(campo));

  void _alCargarExistencia(StockDisponible? fila) {
    if (!mounted) return;
    setState(() => _existencia = fila);
  }

  // --------------------------------------------------------- validaciones

  String? _validarCantidad(String? valor) =>
      Validadores.cantidadPositiva(valor) ??
      errorSalidaSuperaExistencia(
        tipo: _tipo,
        cantidad: valor,
        existencia: _existencia,
      );

  String? _validarCosto(String? valor) =>
      Validadores.decimal(valor, obligatorio: false, enteros: 10, decimales: 4);

  /// Desplaza la lista hasta el primer campo con error: en un telefono el
  /// boton queda abajo y el campo culpable puede estar fuera de la pantalla.
  void _llevarAlPrimerError(List<GlobalKey> conError) {
    if (conError.isEmpty) return;
    final llave = conError.first;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final contexto = llave.currentContext;
      if (!mounted || contexto == null) return;
      Scrollable.ensureVisible(
        contexto,
        alignment: 0.1,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  // ----------------------------------------------------------------- envio

  Future<void> _enviar() async {
    // El indicador del boton tarda un cuadro en pintarse: sin esta guarda, dos
    // toques seguidos enviarian dos movimientos (el backend no deduplica).
    if (_enviando) return;

    final textosValidos = _formKey.currentState?.validate() ?? false;
    final producto = _producto;
    final almacen = _almacen;
    final errorProducto = producto == null ? 'Elija un producto.' : null;
    final errorAlmacen = almacen == null ? 'Elija un almacén.' : null;

    if (!textosValidos || producto == null || almacen == null) {
      setState(() {
        _errorProducto = errorProducto;
        _errorAlmacen = errorAlmacen;
      });
      _llevarAlPrimerError([
        if (errorProducto != null) _llaveProducto,
        if (errorAlmacen != null) _llaveAlmacen,
        if (_validarCantidad(_cantidad.text) != null) _llaveCantidad,
        if (_validarCosto(_costo.text) != null) _llaveCosto,
      ]);
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _enviando = true;
      _error = null;
      _campoConError = null;
      _errorProducto = null;
      _errorAlmacen = null;
    });

    final costo = _costo.text.trim();
    try {
      await _servicio.registrarMovimiento(
        tipo: _tipo,
        productoId: producto.id,
        almacenId: almacen.id,
        cantidad: _cantidad.text.trim(),
        costoUnitario: costo.isEmpty ? null : costo,
      );
      if (!mounted) return;
      // La pantalla base avisa del exito y refresca existencias, kardex y
      // alertas.
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      // El 422 de stock trae la existencia real: se vuelve a consultar para
      // que la tarjeta y la validacion local dejen de usar el dato viejo.
      final fueDeStock = e.extra?.containsKey('stock_actual') ?? false;
      setState(() {
        _enviando = false;
        _error = _textoDelError(e);
        _campoConError = e.campo;
        if (fueDeStock) {
          _versionTarjeta++;
          _existencia = null;
        }
      });
    } catch (_) {
      // Cualquier otro fallo (respuesta inesperada, error de programacion): el
      // formulario nunca debe quedarse girando.
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = _criterio;
        _campoConError = null;
      });
    }
  }

  /// Criterio + causa. Sin respuesta del servidor no se sabe si el movimiento
  /// llego a guardarse y el backend no deduplica: se pide comprobarlo antes de
  /// repetirlo (un segundo envio registraria el movimiento dos veces).
  String _textoDelError(ApiException e) {
    final texto = textoDeError(e, _criterio);
    if (!e.esErrorDeRed) return texto;
    return '$texto\nAntes de repetirlo, compruebe si el movimiento ya quedó '
        'registrado (por ejemplo, en el Kardex).';
  }

  // ----------------------------------------------------------------- vista

  @override
  Widget build(BuildContext context) {
    final puedeVerExistencia = context.watch<AuthProvider>().puede(
      Permisos.stockLeer,
    );
    final esSalida = _tipo == 'salida';

    return PopScope(
      // Cerrar a medio envio dejaria el movimiento registrado sin que la
      // pantalla base se entere (no refrescaria ni avisaria).
      canPop: !_enviando,
      child: PantallaFormulario(
        titulo: 'Registrar movimiento',
        formKey: _formKey,
        etiquetaBoton: esSalida ? 'Registrar salida' : 'Registrar entrada',
        enviando: _enviando,
        onEnviar: _enviar,
        error: _error,
        // Todos los campos van en UN solo hijo de la lista: la lista de la base
        // solo construye lo cercano a la pantalla y, en un telefono chico o con
        // el texto grande, un campo lejano no existiria (`validate()` lo
        // saltaria y "llevar al primer error" no tendria a donde ir).
        hijos: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // La etiqueta visible se lee como nombre del grupo (no como un
              // texto suelto junto a las demas etiquetas).
              const ExcludeSemantics(child: _Etiqueta('Tipo de movimiento')),
              const SizedBox(height: 8),
              Semantics(
                container: true,
                label: 'Tipo de movimiento',
                child: SegmentedButton<String>(
                  showSelectedIcon: false,
                  expandedInsets: EdgeInsets.zero,
                  style: SegmentedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    backgroundColor: AppColors.white,
                    foregroundColor: AppColors.black,
                    selectedBackgroundColor: AppColors.primary,
                    selectedForegroundColor: Colors.white,
                  ),
                  segments: const [
                    ButtonSegment(
                      value: 'entrada',
                      label: Text('Entrada'),
                      icon: Icon(Icons.south_west),
                    ),
                    ButtonSegment(
                      value: 'salida',
                      label: Text('Salida'),
                      icon: Icon(Icons.north_east),
                    ),
                  ],
                  selected: {_tipo},
                  onSelectionChanged: _enviando
                      ? null
                      : (seleccion) => setState(() {
                          _tipo = seleccion.first;
                          _error = null;
                          _campoConError = null;
                        }),
                ),
              ),
              const SizedBox(height: 18),
              _CampoElegir(
                key: _llaveProducto,
                icono: Icons.inventory_2_outlined,
                etiqueta: 'Producto',
                marcador: 'Elegir producto',
                texto: _producto?.nombre,
                detalle: _producto?.sku,
                error: _errorProducto,
                resaltado: _campoConError == 'producto_id',
                onTap: _enviando ? null : _elegirProducto,
              ),
              _CampoElegir(
                key: _llaveAlmacen,
                icono: Icons.warehouse_outlined,
                etiqueta: 'Almacén',
                marcador: 'Elegir almacén',
                texto: _almacen?.nombre,
                detalle: _almacen?.ubicacion,
                error: _errorAlmacen,
                resaltado: _campoConError == 'almacen_id',
                onTap: _enviando ? null : _elegirAlmacen,
              ),
              // Sin el permiso de stock la consulta responderia 403: la tarjeta
              // solo mostraria un error que no se puede resolver. El servidor
              // sigue validando la salida y explica la existencia en su 422.
              if (puedeVerExistencia)
                TarjetaExistencia(
                  key: ValueKey('existencia-$_versionTarjeta'),
                  productoId: _producto?.id,
                  almacenId: _almacen?.id,
                  titulo: 'Existencia actual en el almacén',
                  cambio: cambioDeMovimiento(
                    tipo: _tipo,
                    cantidad: _cantidad.text,
                  ),
                  alCargar: _alCargarExistencia,
                ),
              MergeSemantics(
                child: _ErrorEnVariasLineas(
                  child: CampoFormulario(
                    key: _llaveCantidad,
                    etiqueta: 'Cantidad',
                    controlador: _cantidad,
                    habilitado: !_enviando,
                    tipo: const TextInputType.numberWithOptions(decimal: true),
                    formateadores: Validadores.formateadoresDecimal(),
                    ayuda: esSalida
                        ? 'Mayor que cero y sin pasar de la existencia. Hasta 3 '
                              'decimales.'
                        : 'Mayor que cero. Hasta 3 decimales.',
                    resaltado: _campoConError == 'cantidad',
                    validador: _validarCantidad,
                    onCambio: (_) => _alEditar('cantidad'),
                    accionTeclado: TextInputAction.next,
                  ),
                ),
              ),
              MergeSemantics(
                child: _ErrorEnVariasLineas(
                  child: CampoFormulario(
                    key: _llaveCosto,
                    etiqueta: 'Costo unitario (opcional)',
                    controlador: _costo,
                    habilitado: !_enviando,
                    tipo: const TextInputType.numberWithOptions(decimal: true),
                    formateadores: Validadores.formateadoresDecimal(),
                    ayuda:
                        'Opcional. Es informativo: no cambia el costo de referencia '
                        'del producto.',
                    resaltado: _campoConError == 'costo_unitario',
                    validador: _validarCosto,
                    onCambio: (_) => _alEditar('costo_unitario'),
                    accionTeclado: TextInputAction.done,
                  ),
                ),
              ),
              const _Nota(
                titulo: 'Documento de origen: Manual',
                detalle:
                    'Queda registrado con su usuario y la hora del servidor. Un '
                    'movimiento no se edita ni se elimina: para corregirlo, '
                    'registre uno inverso o un ajuste.',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Piezas de apoyo (privadas)
// ---------------------------------------------------------------------------

/// Rotulo de un grupo de controles, con el mismo estilo que el de
/// `CampoFormulario`.
class _Etiqueta extends StatelessWidget {
  const _Etiqueta(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Text(
      texto,
      style: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: AppColors.black,
      ),
    );
  }
}

/// `CampoSeleccion` de la base con el mensaje de "falta elegir" pegado debajo
/// del campo (en rojo y con el borde resaltado), para que se vea sin tener que
/// desplazarse hasta el aviso del final del formulario.
class _CampoElegir extends StatelessWidget {
  const _CampoElegir({
    super.key,
    required this.icono,
    required this.etiqueta,
    required this.marcador,
    required this.onTap,
    this.texto,
    this.detalle,
    this.error,
    this.resaltado = false,
  });

  final IconData icono;
  final String etiqueta;
  final String marcador;
  final String? texto;
  final String? detalle;
  final String? error;
  final bool resaltado;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CampoSeleccion(
          icono: icono,
          etiqueta: etiqueta,
          marcador: marcador,
          texto: texto,
          detalle: detalle,
          resaltado: resaltado || error != null,
          onTap: onTap,
        ),
        if (error != null)
          // `CampoSeleccion` deja 18 px bajo el campo: el mensaje se sube
          // sobre ese margen para quedar junto al campo al que se refiere.
          Transform.translate(
            offset: const Offset(0, -14),
            child: Padding(
              // 14 de izquierda: alineado con el texto dentro del campo.
              padding: const EdgeInsets.only(left: 14, right: 14, bottom: 4),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  error!,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// El texto de error de un campo ocupa una sola linea y se corta con "...": en
/// un telefono de 360 dp, "La salida supera la existencia actual (1,234.567)."
/// perderia justo el numero del final. Aqui se permiten hasta 3 lineas (la base
/// de los campos no expone `errorMaxLines`, asi que se fija en el tema de este
/// campo).
class _ErrorEnVariasLineas extends StatelessWidget {
  const _ErrorEnVariasLineas({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Theme(
      data: tema.copyWith(
        inputDecorationTheme: tema.inputDecorationTheme.copyWith(
          errorMaxLines: 3,
        ),
      ),
      child: child,
    );
  }
}

/// Dato informativo del formulario (no se captura nada aqui). Se lee como un
/// solo bloque para el lector de pantalla.
class _Nota extends StatelessWidget {
  const _Nota({required this.titulo, required this.detalle});

  final String titulo;
  final String detalle;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          // 0.06 y no 0.1: con el tinte mas fuerte el texto secundario queda en
          // 4.48:1, justo por debajo del 4.5:1 minimo.
          color: AppColors.grey.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 1),
              child: Icon(
                Icons.info_outline,
                size: 20,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titulo,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.black,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    detalle,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
