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

/// HU64 - Registro de ajuste de inventario (conteo fisico o merma).
/// Devuelve true si se registro.
///
/// Guia: motivo del catalogo (desplegable), producto y almacen con los
/// selectores de la base, direccion (Sumar o Restar) y cantidad > 0. La
/// `TarjetaExistencia` muestra la existencia actual y el saldo resultante en
/// vivo; restar mas que la existencia fisica se rechaza antes de enviar (el
/// servidor valida contra la fisica, no contra la disponible). Con el motivo
/// "Conteo físico" y la existencia a la vista tambien se puede capturar la
/// existencia contada: la app calcula la diferencia con `Decimal` (contada
/// menos fisica) y la manda con su signo. Guarda con
/// `InventarioService.registrarAjuste` (la cantidad lleva signo: el backend
/// deriva ajuste_positivo o ajuste_negativo y rechaza el cero). Sin el permiso
/// de existencias (`inventario:stock:leer`) no se muestra la tarjeta ni se
/// valida el saldo en el cliente: decide el servidor y su 422 lo explica.
///
/// Criterios (issue #8):
///  - CA2: el registro exige un motivo del catalogo ("Merma", "Conteo físico",
///    "Daño", "Robo" y "Corrección de captura"). El backend solo admite
///    `merma`, `conteo_fisico` y `otro`: [MotivoAjuste] concentra el mapeo y el
///    formulario avisa cuando el nombre elegido no es el que queda registrado.
///    Sin motivo (o sin producto o almacen) no se envia nada: el aviso sale
///    junto al boton y el campo se resalta.
///  - CA4: error general "No fue posible registrar el ajuste de inventario."
///    en la primera linea del aviso; debajo, la causa que explica el servidor
///    (el 422 de stock agrega la existencia real y resalta la cantidad).
///  - CA1 y CA3 (umbral del tenant, "Pendiente de aprobación", flujo BPM): el
///    backend no los tiene. Todo ajuste se aplica de inmediato y queda a nombre
///    de quien lo captura; el formulario lo dice y no simula ninguna
///    aprobacion.
///
/// El backend no tiene idempotencia: un reintento duplicaria el ajuste, asi que
/// el boton queda bloqueado mientras envia y el formulario no se puede cerrar a
/// medio envio (el ajuste podria registrarse sin que nadie se entere). El
/// aviso verde de exito y la recarga de las pestanas los hace la pantalla base.
///
/// Contrato que usa InventarioScreen: la funcion `abrirAjuste`. Conservar el
/// nombre y la firma.
Future<bool> abrirAjuste(BuildContext context) async {
  final guardado = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const _FormularioAjuste(),
    ),
  );
  return guardado ?? false;
}

/// Mensaje general del criterio CA4 (issue #8).
const _errorCriterio = 'No fue posible registrar el ajuste de inventario.';

/// Motivos del catalogo del issue (CA2) y el codigo del backend en el que se
/// guarda cada uno.
///
/// El backend (y el CHECK de la tabla `ajuste_inventario`) solo admite tres
/// codigos: `conteo_fisico`, `merma` y `otro`. Los cinco motivos del issue se
/// reparten asi; este enum es la UNICA fuente del mapeo (el formulario y las
/// pruebas leen de aqui):
///
///   Merma                  -> merma
///   Conteo físico          -> conteo_fisico
///   Daño                   -> merma  (es una perdida de existencia)
///   Robo                   -> merma  (es una perdida de existencia)
///   Corrección de captura  -> otro
///
/// El backend guarda solo el codigo, no el nombre elegido: por eso el
/// formulario avisa "Se registra como: ..." cuando los dos difieren. Si el
/// backend amplia algun dia su catalogo basta con cambiar el `codigo` de la
/// fila que corresponda.
enum MotivoAjuste {
  merma('Merma', 'merma'),
  conteoFisico('Conteo físico', 'conteo_fisico'),
  danio('Daño', 'merma'),
  robo('Robo', 'merma'),
  correccionDeCaptura('Corrección de captura', 'otro');

  const MotivoAjuste(this.etiqueta, this.codigo);

  /// Nombre que ve el usuario (el del catalogo del issue).
  final String etiqueta;

  /// Valor que se manda en `motivo`.
  final String codigo;

  /// El unico motivo que admite capturar la existencia contada.
  bool get esConteo => this == conteoFisico;

  /// Nombre con el que queda registrado en el backend, o null si es el mismo
  /// que se eligio (no hace falta avisar nada).
  String? get seRegistraComo {
    final registrado = Formato.motivoAjuste(codigo);
    return registrado == etiqueta ? null : registrado;
  }
}

/// Cambio de existencia de un ajuste Sumar / Restar: la cantidad escrita con
/// el signo de la direccion. Null si el texto no es una cantidad valida
/// (vacia, no numerica, cero, o con mas de 9 enteros o 3 decimales).
@visibleForTesting
Decimal? cambioDeAjuste(String? texto, {required bool suma}) {
  if (Validadores.cantidadPositiva(texto) != null) return null;
  final valor = Decimal.parse(texto!.trim());
  return suma ? valor : -valor;
}

/// Diferencia de un conteo fisico: lo contado menos la existencia fisica
/// actual (positiva = sobra, negativa = falta). Null si lo contado no es un
/// numero valido (vacio, no numerico, negativo o fuera de rango). Cero es una
/// existencia contada valida.
@visibleForTesting
Decimal? diferenciaDeConteo(String? contada, Decimal fisico) {
  if (Validadores.decimal(contada) != null) return null;
  return Decimal.parse(contada!.trim()) - fisico;
}

/// Cantidad tal como se manda al backend: con su signo y sin ceros de relleno
/// ("-3", "2.5").
@visibleForTesting
String cantidadAjusteParaEnviar(Decimal valor) {
  final texto = valor.toString();
  if (!texto.contains('.')) return texto;
  return texto.replaceFirst(RegExp(r'\.?0+$'), '');
}

/// Mensaje de error si aplicar [cambio] deja el saldo fisico por debajo de
/// cero; null si cabe. [fisico] es la existencia fisica actual (no la
/// disponible: el backend valida contra la fisica).
@visibleForTesting
String? mensajeSaldoNegativo({
  required Decimal cambio,
  required Decimal fisico,
}) {
  if (!(fisico + cambio).esNegativo) return null;
  return 'El ajuste deja el saldo en negativo (existencia actual: '
      '${Formato.cantidad(fisico.toString())}).';
}

class _FormularioAjuste extends StatefulWidget {
  const _FormularioAjuste();

  @override
  State<_FormularioAjuste> createState() => _FormularioAjusteState();
}

class _FormularioAjusteState extends State<_FormularioAjuste> {
  static const _estiloEtiqueta = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w600,
    color: AppColors.black,
  );

  final _formKey = GlobalKey<FormState>();
  final _servicio = InventarioService();
  final _cantidad = TextEditingController();
  final _contada = TextEditingController();

  MotivoAjuste? _motivo;
  Producto? _producto;
  Almacen? _almacen;

  /// Direccion del ajuste: true = Sumar, false = Restar.
  bool _suma = true;

  /// El usuario eligio capturar la existencia contada (solo vale con el motivo
  /// "Conteo físico" y la existencia a la vista: ver [_usaConteo]).
  bool _modoContado = false;

  /// Fila de existencias del par producto-almacen elegido. Null = no se sabe:
  /// se esta consultando, la consulta fallo o ese par nunca tuvo movimientos
  /// (la tarjeta no distingue los casos). Sin fila no se valida nada en el
  /// cliente y se deja que decida el servidor, que es la verdad.
  StockDisponible? _existencia;

  /// Cambia para obligar a la tarjeta a consultar de nuevo (por ejemplo tras un
  /// 422 de stock, cuando la existencia que se veia ya no es la real).
  int _versionTarjeta = 0;

  bool _enviando = false;

  /// true desde el primer intento de enviar. El `Form` de la base valida TODOS
  /// sus campos en cuanto el usuario toca cualquiera; sin esta guarda, elegir
  /// el motivo bastaria para pintar "Ingrese la cantidad" en un campo que
  /// todavia no se ha tocado. Un campo vacio solo se marca como error despues
  /// de intentar enviar; con algo escrito se valida en vivo.
  bool _intentoEnvio = false;
  String? _error;

  /// Campo del backend (o del formulario) al que se refiere el error; se
  /// resalta hasta que el usuario lo corrige.
  String? _campoConError;

  @override
  void dispose() {
    _cantidad.dispose();
    _contada.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------- derivados

  /// Se puede capturar lo contado: motivo "Conteo físico" y existencia
  /// conocida con la que comparar.
  bool get _ofreceConteo => _motivo?.esConteo == true && _existencia != null;

  bool get _usaConteo => _ofreceConteo && _modoContado;

  /// Efecto del ajuste sobre la existencia fisica con lo que hay capturado, o
  /// null si todavia no hay una cantidad valida (o si no hay nada que ajustar).
  Decimal? get _cambio {
    if (_usaConteo) {
      final diferencia = diferenciaDeConteo(
        _contada.text,
        _existencia!.cantidadDec,
      );
      return diferencia == null || diferencia.esCero ? null : diferencia;
    }
    return cambioDeAjuste(_cantidad.text, suma: _suma);
  }

  // ----------------------------------------------------------- validadores

  bool _vacioSinIntento(String? valor) =>
      !_intentoEnvio && (valor?.trim().isEmpty ?? true);

  String? _validarCantidad(String? valor) {
    if (_vacioSinIntento(valor)) return null;
    final error = Validadores.cantidadPositiva(valor);
    if (error != null) return error;

    final fila = _existencia;
    if (_suma || fila == null) return null;
    return mensajeSaldoNegativo(
      cambio: -Decimal.parse(valor!.trim()),
      fisico: fila.cantidadDec,
    );
  }

  String? _validarContada(String? valor) {
    if (_vacioSinIntento(valor)) return null;
    final error = Validadores.decimal(
      valor,
      mensajeVacio: 'Ingrese la existencia contada',
    );
    if (error != null) return error;

    final fila = _existencia;
    if (fila == null) return null;
    final diferencia = diferenciaDeConteo(valor, fila.cantidadDec);
    if (diferencia != null && diferencia.esCero) {
      return 'La existencia contada coincide con la actual: no hay nada que '
          'ajustar.';
    }
    return null;
  }

  // ---------------------------------------------------------------- eventos

  void _alElegirMotivo(MotivoAjuste? motivo) {
    setState(() {
      _motivo = motivo;
      if (motivo?.esConteo != true) _modoContado = false;
      _limpiarErrorDe('motivo');
    });
  }

  /// Quita el aviso y el resaltado cuando lo que fallaba es justo [campo] y el
  /// usuario ya lo cambio.
  void _limpiarErrorDe(String campo) {
    if (_campoConError != campo) return;
    _campoConError = null;
    _error = null;
  }

  /// Otro producto u otro almacen: lo que se sabia de la existencia ya no
  /// vale, y una existencia contada de otro producto menos todavia.
  void _olvidarExistencia() {
    _existencia = null;
    _modoContado = false;
    _contada.clear();
    // El aviso y el resaltado de un envio anterior (por ejemplo el 422 de stock
    // con "Existencia actual: 3") hablaban del par que se acaba de cambiar.
    _error = null;
    _campoConError = null;
  }

  Future<void> _elegirProducto() async {
    final elegido = await elegirProducto(context);
    if (!mounted || elegido == null) return;
    setState(() {
      if (elegido.id != _producto?.id) _olvidarExistencia();
      _producto = elegido;
      _limpiarErrorDe('producto_id');
    });
  }

  Future<void> _elegirAlmacen() async {
    final elegido = await elegirAlmacen(context);
    if (!mounted || elegido == null) return;
    setState(() {
      if (elegido.id != _almacen?.id) _olvidarExistencia();
      _almacen = elegido;
      _limpiarErrorDe('almacen_id');
    });
  }

  void _alCargarExistencia(StockDisponible? fila) {
    if (!mounted) return;
    setState(() {
      _existencia = fila;
      // Sin una existencia conocida no hay con que comparar lo contado.
      if (fila == null) _modoContado = false;
    });
  }

  void _alEscribirCantidad(String _) {
    setState(() {
      // Solo el resaltado: el aviso (por ejemplo la existencia real que dio el
      // servidor) sigue a la vista mientras se corrige la cantidad.
      if (_campoConError == 'cantidad') _campoConError = null;
    });
  }

  // ------------------------------------------------------------------ envio

  /// Primer dato que falta entre los que se eligen en una lista (los campos de
  /// texto los valida el `Form`): el mensaje y el campo a resaltar. Va en el
  /// aviso de arriba del boton y no bajo el campo: el motivo, el producto y el
  /// almacen quedan al principio de un formulario largo, fuera de la vista
  /// cuando se toca "Registrar ajuste", y un error que no se ve parece un boton
  /// que no responde.
  ({String mensaje, String campo})? _faltante() {
    if (_motivo == null) {
      return (mensaje: 'Elija un motivo.', campo: 'motivo');
    }
    if (_producto == null) {
      return (mensaje: 'Elija un producto.', campo: 'producto_id');
    }
    if (_almacen == null) {
      return (mensaje: 'Elija un almacén.', campo: 'almacen_id');
    }
    return null;
  }

  /// Cantidad con signo lista para el backend, o null si no hay nada valido
  /// que mandar.
  String? _cantidadParaBackend() {
    final cambio = _cambio;
    return cambio == null ? null : cantidadAjusteParaEnviar(cambio);
  }

  Future<void> _enviar() async {
    // El boton ya se deshabilita mientras envia; esto cubre un segundo toque
    // que llegue antes de que se repinte. El backend no tiene idempotencia: un
    // reintento duplicaria el ajuste.
    if (_enviando) return;

    // Desde ahora un campo vacio tambien es un error (ver [_intentoEnvio]).
    _intentoEnvio = true;
    final camposValidos = _formKey.currentState?.validate() ?? false;
    final faltante = _faltante();
    if (faltante != null) {
      setState(() {
        _error = faltante.mensaje;
        _campoConError = faltante.campo;
      });
    } else if (!camposValidos) {
      // El error esta bajo el campo: el aviso de un intento anterior (que ya
      // no describe lo que pasa) se quita.
      setState(() {
        _error = null;
        _campoConError = null;
      });
    }
    if (!camposValidos || faltante != null) return;

    final cantidad = _cantidadParaBackend();
    if (cantidad == null) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _enviando = true;
      _error = null;
      _campoConError = null;
    });

    // Conteo fisico: la diferencia se calculo con la existencia que se leyo al
    // elegir el par. Si mientras se contaba entro o salio stock (otra persona,
    // una factura), esa diferencia ya no deja el saldo en lo contado: se vuelve
    // a consultar y, si cambio, se avisa en lugar de ajustar con un dato viejo.
    if (_usaConteo) {
      final nueva = await _existenciaSiCambio();
      if (!mounted) return;
      if (nueva != null) {
        setState(() {
          _enviando = false;
          _existencia = nueva;
          _versionTarjeta++;
          _error =
              'La existencia cambió mientras contaba: ahora es '
              '${Formato.cantidad(nueva.cantidad)}. Revise la diferencia y '
              'vuelva a registrar.';
        });
        return;
      }
    }

    try {
      await _servicio.registrarAjuste(
        motivo: _motivo!.codigo,
        productoId: _producto!.id,
        almacenId: _almacen!.id,
        cantidad: cantidad,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = _textoDelError(e);
        _campoConError = e.campo;
        if (e.extra?['stock_actual'] != null) {
          // La existencia que se veia ya no es la real: la tarjeta consulta de
          // nuevo para que el usuario vea con que cuenta de verdad. Mientras
          // llega, lo que se sabia se conserva (no se pierde la forma de
          // captura elegida); si la consulta falla, `alCargar` lo borra.
          _versionTarjeta++;
        }
      });
    } catch (_) {
      // Cualquier otro fallo (respuesta inesperada, un error de programacion):
      // el formulario nunca debe quedarse girando.
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = _errorCriterio;
        _campoConError = null;
      });
    }
  }

  /// La existencia fisica vigente si es distinta de la que se tiene en pantalla;
  /// null si sigue igual o si no se pudo comprobar (en ese caso el servidor sigue
  /// siendo quien valida que el saldo no quede negativo).
  Future<StockDisponible?> _existenciaSiCambio() async {
    final anterior = _existencia;
    if (anterior == null) return null;
    try {
      final actual = await _servicio.existenciaEn(
        productoId: _producto!.id,
        almacenId: _almacen!.id,
      );
      if (actual == null) return null;
      return actual.cantidadDec == anterior.cantidadDec ? null : actual;
    } catch (_) {
      return null;
    }
  }

  /// Criterio + causa. Sin respuesta del servidor no se sabe si el ajuste llego
  /// a guardarse y el backend no deduplica: se pide comprobarlo antes de
  /// repetirlo (un segundo envio ajustaria el stock dos veces).
  String _textoDelError(ApiException e) {
    final texto = textoDeError(e, _errorCriterio);
    if (!e.esErrorDeRed) return texto;
    return '$texto\nAntes de repetirlo, compruebe si el ajuste ya quedó '
        'registrado (por ejemplo, en el Kardex).';
  }

  // ------------------------------------------------------------------ vista

  /// Consultar existencias exige `inventario:stock:leer`. Sin ese permiso el
  /// servidor responde 403: no se pide ni se muestra la tarjeta (un "no se pudo
  /// consultar" por falta de permiso confundiria) y el servidor valida el
  /// ajuste. Sin sesion en el arbol (pruebas de widgets) se intenta consultar.
  bool _puedeVerExistencia(BuildContext context) {
    try {
      return context.watch<AuthProvider>().puede(Permisos.stockLeer);
    } on ProviderNotFoundException {
      return true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cambio = _cambio;
    final conExistencia = _puedeVerExistencia(context);

    return PopScope(
      // Mientras se envia no se puede salir: la peticion sigue en el servidor
      // y el usuario no veria como termino.
      canPop: !_enviando,
      child: PantallaFormulario(
        titulo: 'Ajuste de inventario',
        formKey: _formKey,
        etiquetaBoton: 'Registrar ajuste',
        enviando: _enviando,
        onEnviar: _enviar,
        error: _error,
        hijos: [
          _Etiquetado(etiqueta: 'Motivo', hijo: _selectorMotivo()),
          CampoSeleccion(
            icono: Icons.inventory_2_outlined,
            etiqueta: 'Producto',
            marcador: 'Elegir producto',
            texto: _producto?.nombre,
            detalle: _producto?.sku,
            resaltado: _campoConError == 'producto_id',
            onTap: _enviando ? null : _elegirProducto,
          ),
          CampoSeleccion(
            icono: Icons.warehouse_outlined,
            etiqueta: 'Almacén',
            marcador: 'Elegir almacén',
            texto: _almacen?.nombre,
            detalle: _almacen?.ubicacion,
            resaltado: _campoConError == 'almacen_id',
            onTap: _enviando ? null : _elegirAlmacen,
          ),
          if (conExistencia)
            TarjetaExistencia(
              key: ValueKey('existencia-$_versionTarjeta'),
              productoId: _producto?.id,
              almacenId: _almacen?.id,
              cambio: cambio,
              alCargar: _alCargarExistencia,
            ),
          if (_ofreceConteo)
            _Etiquetado(
              key: const ValueKey('forma-de-captura'),
              etiqueta: 'Forma de captura',
              hijo: _selectorFormaDeCaptura(),
            ),
          if (_usaConteo) ...[
            CampoFormulario(
              key: const ValueKey('campo-contada'),
              etiqueta: 'Existencia contada',
              controlador: _contada,
              habilitado: !_enviando,
              tipo: const TextInputType.numberWithOptions(decimal: true),
              formateadores: Validadores.formateadoresDecimal(),
              hint: '0',
              ayuda:
                  'Lo que hay físicamente en el almacén. La app calcula la '
                  'diferencia con la existencia actual.',
              resaltado: _campoConError == 'cantidad',
              validador: _validarContada,
              onCambio: _alEscribirCantidad,
              accionTeclado: TextInputAction.done,
            ),
            if (cambio != null) _LineaDiferencia(diferencia: cambio),
          ] else ...[
            _Etiquetado(
              key: const ValueKey('direccion-del-ajuste'),
              etiqueta: 'Dirección del ajuste',
              hijo: _selectorDireccion(),
            ),
            CampoFormulario(
              key: const ValueKey('campo-cantidad'),
              etiqueta: 'Cantidad',
              controlador: _cantidad,
              habilitado: !_enviando,
              tipo: const TextInputType.numberWithOptions(decimal: true),
              formateadores: Validadores.formateadoresDecimal(),
              hint: '0',
              ayuda: _suma
                  ? 'Unidades que entran a la existencia.'
                  : 'Unidades que salen de la existencia.',
              resaltado: _campoConError == 'cantidad',
              validador: _validarCantidad,
              onCambio: _alEscribirCantidad,
              accionTeclado: TextInputAction.done,
            ),
          ],
          const _AvisoAjuste(),
        ],
      ),
    );
  }

  Widget _selectorMotivo() {
    const estilo = TextStyle(fontSize: 15, color: AppColors.black);
    return DropdownButtonFormField<MotivoAjuste>(
      initialValue: _motivo,
      isExpanded: true,
      // Denso: la altura la da `contentPadding` (como en los demas campos), no
      // los 48 dp minimos del boton interno, que sumados al relleno dejaban el
      // campo mas alto que sus vecinos. El area tactil es todo el campo.
      isDense: true,
      style: estilo,
      dropdownColor: AppColors.white,
      borderRadius: BorderRadius.circular(12),
      hint: const Text(
        'Elegir motivo',
        style: TextStyle(fontSize: 15, color: AppColors.textSecondary),
      ),
      decoration: _decoracionDesplegable(
        resaltado: _campoConError == 'motivo',
        ayuda: _motivo?.seRegistraComo == null
            ? null
            : 'Se registra como: ${_motivo!.seRegistraComo}',
      ),
      items: [
        for (final motivo in MotivoAjuste.values)
          DropdownMenuItem(
            value: motivo,
            child: Text(motivo.etiqueta, style: estilo),
          ),
      ],
      onChanged: _enviando ? null : _alElegirMotivo,
    );
  }

  InputDecoration _decoracionDesplegable({
    required bool resaltado,
    String? ayuda,
  }) {
    OutlineInputBorder borde(Color color, [double ancho = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: color, width: ancho),
        );
    final gris = AppColors.grey.withValues(alpha: 0.3);

    return InputDecoration(
      filled: true,
      fillColor: AppColors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      helperText: ayuda,
      helperMaxLines: 2,
      helperStyle: const TextStyle(
        fontSize: 12.5,
        color: AppColors.textSecondary,
      ),
      errorStyle: const TextStyle(fontSize: 12.5, color: AppColors.primary),
      border: borde(gris),
      enabledBorder: resaltado ? borde(AppColors.primary, 1.5) : borde(gris),
      errorBorder: borde(AppColors.primary, 1.5),
      focusedErrorBorder: borde(AppColors.primary, 2),
    );
  }

  Widget _selectorDireccion() {
    return SegmentedButton<bool>(
      showSelectedIcon: false,
      expandedInsets: EdgeInsets.zero,
      style: _estiloSegmentos,
      segments: const [
        ButtonSegment(value: true, icon: Icon(Icons.add), label: Text('Sumar')),
        ButtonSegment(
          value: false,
          icon: Icon(Icons.remove),
          label: Text('Restar'),
        ),
      ],
      selected: {_suma},
      onSelectionChanged: _enviando
          ? null
          : (valor) => setState(() => _suma = valor.first),
    );
  }

  Widget _selectorFormaDeCaptura() {
    return SegmentedButton<bool>(
      showSelectedIcon: false,
      expandedInsets: EdgeInsets.zero,
      style: _estiloSegmentos,
      segments: const [
        ButtonSegment(value: false, label: Text('Sumar o restar')),
        ButtonSegment(value: true, label: Text('Existencia contada')),
      ],
      selected: {_modoContado},
      onSelectionChanged: _enviando
          ? null
          : (valor) => setState(() => _modoContado = valor.first),
    );
  }

  static final ButtonStyle _estiloSegmentos = ButtonStyle(
    backgroundColor: WidgetStateProperty.resolveWith(
      (estados) => estados.contains(WidgetState.selected)
          ? AppColors.primary.withValues(alpha: 0.12)
          : AppColors.white,
    ),
    foregroundColor: WidgetStateProperty.resolveWith((estados) {
      if (estados.contains(WidgetState.disabled)) {
        return AppColors.textSecondary;
      }
      return estados.contains(WidgetState.selected)
          ? AppColors.primary
          : AppColors.black;
    }),
    side: WidgetStatePropertyAll(
      BorderSide(color: AppColors.grey.withValues(alpha: 0.6)),
    ),
    textStyle: const WidgetStatePropertyAll(
      TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    ),
  );
}

/// Etiqueta sobre un control que no es un campo de texto, con el mismo estilo
/// y el mismo espacio que `CampoFormulario`.
class _Etiquetado extends StatelessWidget {
  const _Etiquetado({super.key, required this.etiqueta, required this.hijo});

  final String etiqueta;
  final Widget hijo;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(etiqueta, style: _FormularioAjusteState._estiloEtiqueta),
          const SizedBox(height: 8),
          hijo,
        ],
      ),
    );
  }
}

/// "Diferencia: +5" / "Diferencia: -3": lo que se va a registrar a partir de la
/// existencia contada. El signo va en el texto, no solo en el color.
class _LineaDiferencia extends StatelessWidget {
  const _LineaDiferencia({required this.diferencia});

  /// Distinta de cero (con cero no hay nada que ajustar).
  final Decimal diferencia;

  @override
  Widget build(BuildContext context) {
    final sobra = diferencia.esPositivo;
    // Verde oscuro: `AppColors.success` no llega al contraste de lectura.
    final color = sobra ? const Color(0xFF2E7D32) : AppColors.primary;
    final cantidad = Formato.cantidad(diferencia.toString());

    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Row(
          children: [
            Icon(
              sobra ? Icons.add_circle_outline : Icons.remove_circle_outline,
              size: 18,
              color: color,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Diferencia: ${sobra ? '+' : ''}$cantidad',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Aviso fijo del formulario: el backend no tiene flujo de aprobacion, asi que
/// no se promete ninguno.
class _AvisoAjuste extends StatelessWidget {
  const _AvisoAjuste();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      // Aire abajo: si el servidor rechaza el ajuste, el aviso de error de la
      // base se pinta justo debajo y sin esto los dos cuadros quedan pegados.
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        // Tinte suave: el texto secundario (`textSecondary`) llega al contraste
        // 4.5:1 sobre este fondo; con un tinte mas fuerte se queda en 4.47:1.
        color: AppColors.grey.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 18, color: AppColors.textSecondary),
          SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'El ajuste se aplica de inmediato y queda registrado con su '
                  'nombre.',
                  style: TextStyle(fontSize: 13, color: AppColors.black),
                ),
                SizedBox(height: 4),
                Text(
                  'No se puede editar ni eliminar; para corregirlo, registre '
                  'otro ajuste.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
