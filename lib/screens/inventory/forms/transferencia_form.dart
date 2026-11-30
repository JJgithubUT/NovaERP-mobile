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

/// HU65 - Transferencia de mercancia entre almacenes. Devuelve true si se
/// registro.
///
/// Que hace: el usuario elige el producto, el almacen de origen, el almacen de
/// destino y la cantidad. Ve la existencia del producto en cada almacen y el
/// saldo que quedaria en los dos. Guarda con
/// `InventarioService.registrarTransferencia`: el backend genera, en una sola
/// transaccion, la salida del origen y la entrada del destino. El boton se
/// bloquea mientras envia (el backend no tiene idempotencia: un reintento
/// duplicaria la transferencia) y la pantalla no se puede cerrar a medio envio.
///
/// Sin el permiso de existencias (`inventario:stock:leer`) no se muestran las
/// tarjetas ni se valida la cantidad en el cliente: decide el servidor y su
/// 422 explica la existencia del origen. Lo mismo pasa si la existencia del
/// origen no se conoce (nunca tuvo movimientos o la consulta fallo): no se
/// inventa un bloqueo.
///
/// Pantalla chica y accesibilidad: todos los campos van en un solo hijo de la
/// lista de la base (que solo construye lo cercano a la pantalla), asi la
/// validacion nunca se salta un campo y, si algo falla, la vista sube hasta el
/// primer campo con error. El campo de texto se une a su etiqueta para el
/// lector de pantalla y su aviso admite hasta 3 lineas (el numero del final de
/// "La cantidad supera lo disponible en el origen (X)." no se corta).
///
/// Criterios (issue #7):
///  - CA1 dos movimientos ligados y atomicos (los garantiza el backend); se
///    bloquea si la cantidad excede lo DISPONIBLE en el origen ("La cantidad
///    supera lo disponible en el origen (X)."). El servidor compara con la
///    existencia fisica (mas permisiva): si aun asi responde 422 de stock se
///    muestra su mensaje con la existencia real y se vuelve a consultar el
///    origen.
///  - CA2 se exigen producto, origen, destino y cantidad ("Elija un
///    producto.", "Elija el almacen de origen.", "Elija el almacen de
///    destino.") y origen y destino deben ser distintos: el selector del
///    destino no ofrece el origen y, si al cambiar el origen coincide con el
///    destino ya elegido, el destino se limpia con el aviso "El almacen de
///    destino debe ser distinto del de origen." (todos los textos de pantalla
///    llevan sus tildes).
///  - CA3 ambos movimientos quedan enlazados por el mismo identificador (lo
///    hace el backend: referencia "transferencia" con el id de la
///    transferencia); el formulario lo explica en una nota.
///  - CA4 error general: "No fue posible realizar la transferencia entre
///    almacenes." (siempre primero; debajo, la causa que explica el servidor).
///
/// Contrato que usa InventarioScreen: la funcion `abrirTransferencia`.
/// Conservar el nombre y la firma.
Future<bool> abrirTransferencia(BuildContext context) async {
  final guardado = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const _FormularioTransferencia(),
    ),
  );
  return guardado ?? false;
}

// ---------------------------------------------------------------------------
// Logica pura (sin Flutter): se prueba directamente en
// test/transferencia_form_test.dart.
// ---------------------------------------------------------------------------

/// Cantidad capturada como decimal exacto, o null si el texto no es una
/// cantidad valida de operacion (vacia, mal formada, cero o con demasiados
/// digitos).
@visibleForTesting
Decimal? cantidadDeTransferencia(String? texto) {
  if (Validadores.cantidadPositiva(texto) != null) return null;
  return Decimal.tryParse(texto!.trim());
}

/// Mensaje de campo cuando la cantidad excede lo DISPONIBLE en el origen, o
/// null si no aplica (no hay cantidad valida o no se conoce la existencia).
///
/// Disponible = fisico - reservado: es lo que pide el criterio (el backend solo
/// compara con el fisico, asi que esta validacion es mas estricta a proposito).
/// [origen] es null cuando el par nunca tuvo movimientos o la consulta fallo
/// (por ejemplo sin permiso de stock): en ese caso no se bloquea nada y decide
/// el servidor.
@visibleForTesting
String? errorSuperaDisponible({String? cantidad, StockDisponible? origen}) {
  if (origen == null) return null;
  final pedida = cantidadDeTransferencia(cantidad);
  if (pedida == null) return null;
  if (pedida <= origen.disponibleDec) return null;
  return 'La cantidad supera lo disponible en el origen '
      '(${Formato.cantidad(origen.disponible)}).';
}

/// Mensaje cuando origen y destino son el mismo almacen, o null.
@visibleForTesting
String? errorMismoAlmacen(Almacen? origen, Almacen? destino) {
  if (origen == null || destino == null || origen.id != destino.id) {
    return null;
  }
  return 'El almacén de destino debe ser distinto del de origen.';
}

// ---------------------------------------------------------------------------
// Formulario
// ---------------------------------------------------------------------------

class _FormularioTransferencia extends StatefulWidget {
  const _FormularioTransferencia();

  @override
  State<_FormularioTransferencia> createState() =>
      _FormularioTransferenciaState();
}

class _FormularioTransferenciaState extends State<_FormularioTransferencia> {
  static const _criterio =
      'No fue posible realizar la transferencia entre almacenes.';

  final _formKey = GlobalKey<FormState>();
  final _servicio = InventarioService();
  final _cantidad = TextEditingController();

  // Para llevar la vista al primer campo con error cuando el formulario es
  // mas alto que la pantalla.
  final _llaveProducto = GlobalKey();
  final _llaveOrigen = GlobalKey();
  final _llaveDestino = GlobalKey();
  final _llaveCantidad = GlobalKey();

  Producto? _producto;
  Almacen? _origen;
  Almacen? _destino;

  /// Fila de existencias del producto en el ORIGEN, tal como la cargo la
  /// tarjeta. Es null si el par nunca tuvo movimientos, si la consulta fallo o
  /// mientras carga: en esos casos no se valida la cantidad en el cliente y
  /// decide el servidor.
  StockDisponible? _existenciaOrigen;

  /// Sube cuando hay que volver a consultar el origen aunque no cambie el par
  /// (tras un 422 de stock): cambia la Key de su tarjeta.
  int _versionOrigen = 0;

  String? _errorProducto;
  String? _errorOrigen;
  String? _errorDestino;

  bool _enviando = false;
  String? _error;
  String? _campoConError;

  @override
  void dispose() {
    _cantidad.dispose();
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

  Future<void> _elegirOrigen() async {
    final elegido = await elegirAlmacen(context, titulo: 'Almacén de origen');
    if (!mounted || elegido == null) return;
    setState(() {
      if (elegido.id != _origen?.id) {
        _alCambiarElPar();
      } else {
        _quitarErrorDe('almacen_origen_id');
      }
      _origen = elegido;
      _errorOrigen = null;
      // El destino debe ser otro almacen: si el origen nuevo coincide con el
      // destino ya elegido, este se limpia y se explica por que.
      final choque = errorMismoAlmacen(elegido, _destino);
      if (choque != null) {
        _destino = null;
        _errorDestino = choque;
      }
    });
  }

  Future<void> _elegirDestino() async {
    final elegido = await elegirAlmacen(
      context,
      titulo: 'Almacén de destino',
      excluirId: _origen?.id,
    );
    if (!mounted || elegido == null) return;
    setState(() {
      _quitarErrorDe('almacen_destino_id');
      _destino = elegido;
      _errorDestino = null;
    });
  }

  /// Otro producto u otro origen: la existencia cargada del origen y cualquier
  /// error del servidor ya no corresponden a lo que se va a enviar.
  void _alCambiarElPar() {
    _existenciaOrigen = null;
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

  /// Un cambio en la cantidad reconstruye el formulario: las tarjetas
  /// recalculan el saldo en vivo y las validaciones se vuelven a evaluar.
  void _alEditarCantidad() => setState(() => _quitarErrorDe('cantidad'));

  void _alCargarOrigen(StockDisponible? fila) {
    if (!mounted) return;
    setState(() => _existenciaOrigen = fila);
  }

  // --------------------------------------------------------- validaciones

  String? _validarCantidad(String? valor) =>
      Validadores.cantidadPositiva(valor) ??
      errorSuperaDisponible(cantidad: valor, origen: _existenciaOrigen);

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
    // toques seguidos enviarian dos transferencias (el backend no deduplica).
    if (_enviando) return;

    final cantidadValida = _formKey.currentState?.validate() ?? false;
    final producto = _producto;
    final origen = _origen;
    final destino = _destino;
    final errorProducto = producto == null ? 'Elija un producto.' : null;
    final errorOrigen = origen == null ? 'Elija el almacén de origen.' : null;
    final errorDestino = destino == null
        ? 'Elija el almacén de destino.'
        : errorMismoAlmacen(origen, destino);

    if (!cantidadValida ||
        producto == null ||
        origen == null ||
        destino == null ||
        errorDestino != null) {
      setState(() {
        _errorProducto = errorProducto;
        _errorOrigen = errorOrigen;
        _errorDestino = errorDestino;
      });
      _llevarAlPrimerError([
        if (errorProducto != null) _llaveProducto,
        if (errorOrigen != null) _llaveOrigen,
        if (errorDestino != null) _llaveDestino,
        if (_validarCantidad(_cantidad.text) != null) _llaveCantidad,
      ]);
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _enviando = true;
      _error = null;
      _campoConError = null;
      _errorProducto = null;
      _errorOrigen = null;
      _errorDestino = null;
    });

    try {
      await _servicio.registrarTransferencia(
        productoId: producto.id,
        almacenOrigenId: origen.id,
        almacenDestinoId: destino.id,
        cantidad: _cantidad.text.trim(),
      );
      if (!mounted) return;
      // La pantalla base avisa del exito y refresca existencias, kardex y
      // alertas.
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      // El 422 de stock trae la existencia real del origen: se vuelve a
      // consultar para que la tarjeta y la validacion local dejen de usar el
      // dato viejo.
      final fueDeStock = e.extra?.containsKey('stock_actual') ?? false;
      setState(() {
        _enviando = false;
        _error = _textoDelError(e);
        _campoConError = e.campo;
        if (fueDeStock) {
          _versionOrigen++;
          _existenciaOrigen = null;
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

  /// Criterio + causa. Sin respuesta del servidor no se sabe si la
  /// transferencia llego a guardarse y el backend no deduplica: se pide
  /// comprobarlo antes de repetirla (un segundo envio la registraria dos
  /// veces).
  String _textoDelError(ApiException e) {
    final texto = textoDeError(e, _criterio);
    if (!e.esErrorDeRed) return texto;
    return '$texto\nAntes de repetirla, compruebe si la transferencia ya '
        'quedó registrada (por ejemplo, en el Kardex).';
  }

  // ----------------------------------------------------------------- vista

  @override
  Widget build(BuildContext context) {
    final puedeVerExistencia = context.watch<AuthProvider>().puede(
      Permisos.stockLeer,
    );
    final cantidad = cantidadDeTransferencia(_cantidad.text);

    return PopScope(
      // Cerrar a medio envio dejaria la transferencia registrada sin que la
      // pantalla base se entere (no refrescaria ni avisaria).
      canPop: !_enviando,
      child: PantallaFormulario(
        titulo: 'Transferencia entre almacenes',
        formKey: _formKey,
        etiquetaBoton: 'Realizar transferencia',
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
                key: _llaveOrigen,
                icono: Icons.warehouse_outlined,
                etiqueta: 'Almacén de origen',
                marcador: 'Elegir almacén de origen',
                texto: _origen?.nombre,
                detalle: _origen?.ubicacion,
                error: _errorOrigen,
                resaltado: _campoConError == 'almacen_origen_id',
                onTap: _enviando ? null : _elegirOrigen,
              ),
              // Sin el permiso de stock la consulta responderia 403: la tarjeta
              // solo mostraria un error que no se puede resolver. El servidor
              // sigue validando contra la existencia del origen y la explica en
              // su 422.
              if (puedeVerExistencia)
                TarjetaExistencia(
                  key: ValueKey('origen-$_versionOrigen'),
                  productoId: _producto?.id,
                  almacenId: _origen?.id,
                  titulo: 'Existencia en el almacén de origen',
                  cambio: cantidad == null ? null : -cantidad,
                  alCargar: _alCargarOrigen,
                ),
              _CampoElegir(
                key: _llaveDestino,
                icono: Icons.warehouse_outlined,
                etiqueta: 'Almacén de destino',
                marcador: 'Elegir almacén de destino',
                texto: _destino?.nombre,
                detalle: _destino?.ubicacion,
                error: _errorDestino,
                ayuda: 'Debe ser un almacén activo distinto del de origen.',
                resaltado: _campoConError == 'almacen_destino_id',
                onTap: _enviando ? null : _elegirDestino,
              ),
              if (puedeVerExistencia)
                TarjetaExistencia(
                  key: const ValueKey('destino'),
                  productoId: _producto?.id,
                  almacenId: _destino?.id,
                  titulo: 'Existencia en el almacén de destino',
                  cambio: cantidad,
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
                    ayuda:
                        'Mayor que cero y sin pasar de lo disponible en el origen. '
                        'Hasta 3 decimales.',
                    resaltado: _campoConError == 'cantidad',
                    validador: _validarCantidad,
                    onCambio: (_) => _alEditarCantidad(),
                    accionTeclado: TextInputAction.done,
                  ),
                ),
              ),
              const _Nota(
                titulo: 'Una sola operación, dos movimientos',
                detalle:
                    'Se registran dos movimientos ligados (salida en el origen y '
                    'entrada en el destino) en una sola operación. Se guardan los '
                    'dos o ninguno, y ambos quedan enlazados por el mismo '
                    'identificador en el Kardex.',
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

/// `CampoSeleccion` de la base con el mensaje de "falta elegir" pegado debajo
/// del campo (en rojo y con el borde resaltado), para que se vea sin tener que
/// desplazarse hasta el aviso del final del formulario. Si no hay error,
/// muestra [ayuda] (una nota gris) en el mismo lugar.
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
    this.ayuda,
    this.resaltado = false,
  });

  final IconData icono;
  final String etiqueta;
  final String marcador;
  final String? texto;
  final String? detalle;
  final String? error;
  final String? ayuda;
  final bool resaltado;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final mensaje = error ?? ayuda;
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
        if (mensaje != null)
          // `CampoSeleccion` deja 18 px bajo el campo: el mensaje se sube
          // sobre ese margen para quedar junto al campo al que se refiere.
          Transform.translate(
            offset: const Offset(0, -14),
            child: Padding(
              // 14 de izquierda: alineado con el texto dentro del campo.
              padding: const EdgeInsets.only(left: 14, right: 14, bottom: 4),
              child: Semantics(
                liveRegion: error != null,
                child: Text(
                  mensaje,
                  style: TextStyle(
                    fontSize: 12,
                    color: error != null
                        ? Theme.of(context).colorScheme.error
                        : AppColors.textSecondary,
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
/// un telefono de 360 dp, "La cantidad supera lo disponible en el origen (35)."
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
