import 'package:flutter/material.dart';

import '../../../core/config/app_colors.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/decimal.dart';
import '../../../core/utils/validadores.dart';
import '../../../core/widgets/campo_formulario.dart';
import '../../../services/inventario_service.dart';
import '../widgets/mensajes_error.dart';
import '../widgets/pantalla_formulario.dart';

/// HU57 - Registro de nuevo producto en el catalogo. Devuelve true si se creo.
///
/// Que hace: formulario de pantalla completa con SKU, nombre, descripcion
/// (opcional), costo de referencia, precio de venta y stock minimo (opcional;
/// vacio = 0). Valida en el cliente lo mismo que el backend (largos maximos,
/// numeros de 10.4 y 9.3 digitos, sin negativos) y guarda con
/// `InventarioService.crearProducto`. El producto nace activo.
///
/// Si el servidor rechaza el alta se muestra el mensaje del criterio y, debajo,
/// la causa que explica el servidor ("SKU ya existe en este tenant."); cuando
/// la respuesta senala un campo, ese campo se resalta hasta que se edita. El
/// formulario nunca se queda girando y no se puede enviar dos veces seguidas
/// (el backend no tiene idempotencia: un reintento duplicaria el registro).
/// Al enviar se revisan TODOS los campos con las mismas reglas, esten o no en
/// pantalla (ver `ReglasProducto.primerError`): la lista del formulario solo
/// construye lo que se ve y `Form.validate` no revisa los campos desmontados.
///
/// Criterios (issue #16): el SKU es unico dentro del tenant (CA1 y CA3: el
/// backend responde 422, campo 'sku'); costo y precio deben ser >= 0 (CA2: el
/// teclado no deja escribir el signo menos y el validador lo rechaza). Error
/// general (CA5): "No fue posible registrar el producto." El CA4 ("maneja
/// lotes") no se puede cumplir: el producto del backend no tiene ese campo.
///
/// Contrato que usa InventarioScreen: la funcion `abrirAltaProducto`.
/// Conservar el nombre y la firma. El aviso de exito ("Producto registrado.")
/// lo muestra la pantalla, no este formulario.
Future<bool> abrirAltaProducto(BuildContext context) async {
  final guardado = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const _FormularioProducto(),
    ),
  );
  return guardado ?? false;
}

/// Reglas de captura del producto. Las comparten el alta (HU57) y la edicion
/// (HU59, forms/editar_producto_form.dart): mismos limites, mismos mensajes.
///
/// Topes del backend: sku 64, nombre 200, descripcion 2000; costo y precio
/// 10 enteros y 4 decimales; stock minimo 9 enteros y 3 decimales.
abstract final class ReglasProducto {
  static const int maxSku = 64;
  static const int maxNombre = 200;
  static const int maxDescripcion = 2000;

  static String? sku(String? valor) => Validadores.texto(
    valor,
    mensajeVacio: 'El SKU es obligatorio',
    max: maxSku,
  );

  static String? nombre(String? valor) => Validadores.texto(
    valor,
    mensajeVacio: 'El nombre es obligatorio',
    max: maxNombre,
  );

  static String? descripcion(String? valor) => Validadores.texto(
    valor,
    mensajeVacio: '',
    max: maxDescripcion,
    obligatorio: false,
  );

  static String? costoReferencia(String? valor) =>
      _importe(valor, 'Ingrese el costo de referencia');

  static String? precioVenta(String? valor) =>
      _importe(valor, 'Ingrese el precio de venta');

  /// Opcional: vacio equivale a cero.
  static String? stockMinimo(String? valor) => Validadores.decimal(
    normalizarNumero(valor),
    obligatorio: false,
    enteros: 9,
    decimales: 3,
  );

  static String? _importe(String? valor, String mensajeVacio) =>
      Validadores.decimal(
        normalizarNumero(valor),
        mensajeVacio: mensajeVacio,
        enteros: 10,
        decimales: 4,
      );

  /// Acepta lo que alguien escribe mientras teclea o con prisa: "5." (el punto
  /// va antes del siguiente digito) se lee como "5" y ".5" como "0.5". El
  /// backend solo admite `^-?\d+(\.\d+)?$`, asi que lo demas queda igual y lo
  /// rechaza el validador.
  static String normalizarNumero(String? texto) {
    final t = (texto ?? '').trim();
    if (RegExp(r'^\d+\.$').hasMatch(t)) return t.substring(0, t.length - 1);
    if (RegExp(r'^\.\d+$').hasMatch(t)) return '0$t';
    return t;
  }

  /// El texto que viaja al backend: normalizado y sin ceros a la izquierda
  /// ("007.50" -> "7.50"). Las escalas se respetan: "12.50" sigue siendo
  /// "12.50". Un texto que no es numero se devuelve tal cual (ya lo habra
  /// rechazado el validador).
  static String numeroParaEnviar(String? texto) {
    final normalizado = normalizarNumero(texto);
    final numero = Decimal.tryParse(normalizado);
    return numero == null ? normalizado : numero.toString();
  }

  /// Primer error entre [revisiones] (clave del campo, su etiqueta y el
  /// mensaje de su regla, o null si esta bien), con el texto listo para el
  /// aviso del formulario: "Etiqueta: mensaje".
  ///
  /// Sirve para revisar TODOS los campos al enviar: `Form.validate()` solo
  /// revisa los que estan montados y la lista del formulario construye solo lo
  /// que se ve. Con la letra muy grande en un telefono chico, un campo vacio
  /// que quedo lejos de la pantalla pasaria sin validarse y se mandaria vacio.
  static ({String clave, String texto})? primerError(
    List<(String, String, String?)> revisiones,
  ) {
    for (final (clave, etiqueta, mensaje) in revisiones) {
      if (mensaje != null) return (clave: clave, texto: '$etiqueta: $mensaje');
    }
    return null;
  }
}

class _FormularioProducto extends StatefulWidget {
  const _FormularioProducto();

  @override
  State<_FormularioProducto> createState() => _FormularioProductoState();
}

class _FormularioProductoState extends State<_FormularioProducto> {
  static const _criterio = 'No fue posible registrar el producto.';

  /// Campos del formulario que el backend puede senalar en un 422.
  static const _camposResaltables = {
    'sku',
    'nombre',
    'descripcion',
    'costo_referencia',
    'precio_venta',
    'stock_minimo',
  };

  final _formKey = GlobalKey<FormState>();
  final _servicio = InventarioService();

  final _sku = TextEditingController();
  final _nombre = TextEditingController();
  final _descripcion = TextEditingController();
  final _costo = TextEditingController();
  final _precio = TextEditingController();
  final _stockMinimo = TextEditingController();

  bool _enviando = false;
  String? _error;
  String? _campoConError;

  @override
  void dispose() {
    for (final c in [
      _sku,
      _nombre,
      _descripcion,
      _costo,
      _precio,
      _stockMinimo,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Un cambio en el campo que senalo el servidor quita el resaltado y el
  /// mensaje, que hablaba del valor anterior.
  void _alEditar(String campo) {
    if (_campoConError != campo) return;
    setState(() {
      _campoConError = null;
      _error = null;
    });
  }

  Future<void> _guardar() async {
    // Dos toques seguidos llegan antes de que el boton se redibuje.
    if (_enviando) return;
    if (!(_formKey.currentState?.validate() ?? false)) {
      // El formulario es mas alto que un telefono: el campo con error puede
      // quedar arriba, fuera de vista; se lleva a la vista.
      PantallaFormulario.llevarAlPrimerError(_formKey);
      return;
    }

    // `validate` solo revisa los campos que estan en pantalla: se revisan aqui
    // todos, con las mismas reglas (ver `ReglasProducto.primerError`).
    final fuera = ReglasProducto.primerError([
      ('sku', 'SKU', ReglasProducto.sku(_sku.text)),
      ('nombre', 'Nombre', ReglasProducto.nombre(_nombre.text)),
      (
        'descripcion',
        'Descripción',
        ReglasProducto.descripcion(_descripcion.text),
      ),
      (
        'costo_referencia',
        'Costo de referencia',
        ReglasProducto.costoReferencia(_costo.text),
      ),
      (
        'precio_venta',
        'Precio de venta',
        ReglasProducto.precioVenta(_precio.text),
      ),
      (
        'stock_minimo',
        'Stock mínimo',
        ReglasProducto.stockMinimo(_stockMinimo.text),
      ),
    ]);
    if (fuera != null) {
      setState(() {
        _error = fuera.texto;
        _campoConError = fuera.clave;
      });
      return;
    }

    final sku = _sku.text.trim();
    final nombre = _nombre.text.trim();
    final descripcion = _descripcion.text.trim();
    final costo = ReglasProducto.numeroParaEnviar(_costo.text);
    final precio = ReglasProducto.numeroParaEnviar(_precio.text);
    final minimo = _stockMinimo.text.trim().isEmpty
        ? '0'
        : ReglasProducto.numeroParaEnviar(_stockMinimo.text);

    FocusScope.of(context).unfocus();
    setState(() {
      _enviando = true;
      _error = null;
      _campoConError = null;
    });

    try {
      await _servicio.crearProducto(
        sku: sku,
        nombre: nombre,
        descripcion: descripcion.isEmpty ? null : descripcion,
        costoReferencia: costo,
        precioVenta: precio,
        stockMinimo: minimo,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = _textoDelError(e);
        _campoConError = _camposResaltables.contains(e.campo) ? e.campo : null;
      });
    } catch (_) {
      // Red caida, respuesta inesperada o un error de programacion: el
      // formulario no debe quedarse girando.
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = _criterio;
        _campoConError = null;
      });
    }
  }

  /// Criterio + causa. Sin respuesta del servidor no se sabe si el producto
  /// llego a crearse (pasa con un corte de red justo despues de guardar): se
  /// pide comprobarlo antes de repetir. Un segundo intento no duplicaria nada
  /// (el SKU es unico) pero respondera "SKU ya existe" y confundiria.
  String _textoDelError(ApiException e) {
    final texto = textoDeError(e, _criterio);
    if (!e.esErrorDeRed) return texto;
    return '$texto\nAntes de repetirlo, compruebe si el producto ya quedó '
        'registrado (por ejemplo, en el catálogo).';
  }

  @override
  Widget build(BuildContext context) {
    const teclaNumerica = TextInputType.numberWithOptions(decimal: true);

    // Mientras se envia no se puede salir: la peticion ya va en camino y, si
    // llegara despues de cerrar, el producto quedaria creado sin que el
    // catalogo se enterara.
    return PopScope(
      canPop: !_enviando,
      child: PantallaFormulario(
        titulo: 'Nuevo producto',
        formKey: _formKey,
        etiquetaBoton: 'Registrar producto',
        enviando: _enviando,
        onEnviar: _guardar,
        error: _error,
        hijos: [
          CampoFormulario(
            etiqueta: 'SKU',
            controlador: _sku,
            habilitado: !_enviando,
            resaltado: _campoConError == 'sku',
            ayuda: 'Debe ser único en el catálogo.',
            validador: ReglasProducto.sku,
            onCambio: (_) => _alEditar('sku'),
            accionTeclado: TextInputAction.next,
          ),
          CampoFormulario(
            etiqueta: 'Nombre',
            controlador: _nombre,
            habilitado: !_enviando,
            resaltado: _campoConError == 'nombre',
            validador: ReglasProducto.nombre,
            onCambio: (_) => _alEditar('nombre'),
            accionTeclado: TextInputAction.next,
          ),
          CampoFormulario(
            etiqueta: 'Descripción (opcional)',
            controlador: _descripcion,
            habilitado: !_enviando,
            resaltado: _campoConError == 'descripcion',
            maxLines: 3,
            validador: ReglasProducto.descripcion,
            onCambio: (_) => _alEditar('descripcion'),
          ),
          CampoFormulario(
            etiqueta: 'Costo de referencia',
            controlador: _costo,
            habilitado: !_enviando,
            resaltado: _campoConError == 'costo_referencia',
            tipo: teclaNumerica,
            formateadores: Validadores.formateadoresDecimal(),
            hint: '0.00',
            ayuda: 'No puede ser negativo',
            validador: ReglasProducto.costoReferencia,
            onCambio: (_) => _alEditar('costo_referencia'),
            accionTeclado: TextInputAction.next,
          ),
          CampoFormulario(
            etiqueta: 'Precio de venta',
            controlador: _precio,
            habilitado: !_enviando,
            resaltado: _campoConError == 'precio_venta',
            tipo: teclaNumerica,
            formateadores: Validadores.formateadoresDecimal(),
            hint: '0.00',
            ayuda: 'No puede ser negativo',
            validador: ReglasProducto.precioVenta,
            onCambio: (_) => _alEditar('precio_venta'),
            accionTeclado: TextInputAction.next,
          ),
          CampoFormulario(
            etiqueta: 'Stock mínimo (opcional)',
            controlador: _stockMinimo,
            habilitado: !_enviando,
            resaltado: _campoConError == 'stock_minimo',
            tipo: teclaNumerica,
            formateadores: Validadores.formateadoresDecimal(),
            hint: '0',
            ayuda: 'Umbral de la alerta de stock mínimo',
            validador: ReglasProducto.stockMinimo,
            onCambio: (_) => _alEditar('stock_minimo'),
            accionTeclado: TextInputAction.done,
            alEnviar: (_) => _guardar(),
          ),
          const NotaInformativa(
            'El producto nace Activo. Podrá editarlo o descontinuarlo desde '
            'su ficha.',
          ),
        ],
      ),
    );
  }
}

/// Renglon informativo con icono (no es un error ni un campo). Lo comparten el
/// alta y la edicion del producto.
class NotaInformativa extends StatelessWidget {
  const NotaInformativa(this.texto, {super.key});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.info_outline,
            size: 18,
            color: AppColors.textSecondary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              texto,
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
