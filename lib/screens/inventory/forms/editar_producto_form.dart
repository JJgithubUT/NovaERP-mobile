import 'package:flutter/material.dart';

import '../../../core/config/app_colors.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/decimal.dart';
import '../../../core/utils/formato.dart';
import '../../../core/utils/validadores.dart';
import '../../../core/widgets/campo_formulario.dart';
import '../../../models/inventario.dart';
import '../../../services/inventario_service.dart';
import '../widgets/mensajes_error.dart';
import '../widgets/pantalla_formulario.dart';
import 'producto_form.dart' show NotaInformativa, ReglasProducto;

/// HU59 - Edicion de un producto del catalogo. Devuelve true si se guardaron
/// cambios.
///
/// Que hace: precarga los datos vigentes del producto (sin ceros de relleno:
/// "137.5", no "137.5000"), aplica las mismas validaciones del alta (HU57),
/// pide confirmacion y envia SOLO lo que cambio con
/// `InventarioService.editarProducto` (PATCH). Sin cambios no hay peticion: se
/// avisa "No hay cambios que guardar.".
///
/// El SKU y el nombre se muestran de solo lectura: identifican al producto en
/// el historial (el criterio solo deja editar descripcion, precio de venta,
/// costo de referencia y stock minimo). La unidad de medida del criterio no
/// existe en el backend, asi que no se ofrece.
///
/// Al enviar se revisan TODOS los campos con las mismas reglas, esten o no en
/// pantalla (ver `ReglasProducto.primerError`): la lista del formulario solo
/// construye lo que se ve y `Form.validate` no revisa los campos desmontados.
///
/// Criterios (issue #17): la edicion no afecta los movimientos ya registrados
/// (CA2; el aviso del costo explica que si revalua el inventario). Error
/// general (CA4): "No fue posible actualizar la información del producto." con
/// la causa del servidor debajo y el campo senalado resaltado.
///
/// Contrato que usa AccionEditarProducto: la funcion `abrirEditarProducto`.
/// El aviso de exito ("Producto actualizado.") lo muestra la accion.
Future<bool> abrirEditarProducto(
  BuildContext context,
  Producto producto,
) async {
  final guardado = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _FormularioEdicion(producto: producto),
    ),
  );
  return guardado ?? false;
}

// ------------------------------------------------------------ logica pura

/// Un decimal del backend como lo teclearia una persona: sin los ceros de
/// relleno de la escala ("137.5000" -> "137.5", "10.000" -> "10", "0E-7" ->
/// "0"). No pierde precision (no redondea) ni agrupa miles, para que el texto
/// vuelva a pasar por el validador y por el backend tal cual.
String sinCerosDeRelleno(String valor) {
  final numero = Decimal.tryParse(valor);
  if (numero == null) return valor.trim();

  var texto = numero.toString();
  if (texto.contains('.')) {
    texto = texto.replaceFirst(RegExp(r'0+$'), '');
    if (texto.endsWith('.')) texto = texto.substring(0, texto.length - 1);
  }
  return texto == '-0' || texto.isEmpty ? '0' : texto;
}

/// Lo que cambio respecto del producto vigente, listo para el PATCH.
///
/// Los numeros se comparan como `Decimal`, no como texto: "10.000" y "10" son
/// lo mismo. La descripcion vacia se manda como null (borrarla); un stock
/// minimo vacio vale cero, igual que en el alta.
Map<String, dynamic> cambiosDeProducto(
  Producto actual, {
  required String descripcion,
  required String costoReferencia,
  required String precioVenta,
  required String stockMinimo,
}) {
  final cambios = <String, dynamic>{};

  final nueva = descripcion.trim();
  if (nueva != (actual.descripcion ?? '').trim()) {
    cambios['descripcion'] = nueva.isEmpty ? null : nueva;
  }

  void numero(String clave, String capturado, String vigente) {
    final texto = ReglasProducto.numeroParaEnviar(capturado);
    final nuevo = Decimal.tryParse(texto);
    if (nuevo == null) return;
    if (nuevo != (Decimal.tryParse(vigente) ?? Decimal.cero)) {
      cambios[clave] = texto;
    }
  }

  numero('costo_referencia', costoReferencia, actual.costoReferencia);
  numero('precio_venta', precioVenta, actual.precioVenta);
  numero(
    'stock_minimo',
    stockMinimo.trim().isEmpty ? '0' : stockMinimo,
    actual.stockMinimo,
  );
  return cambios;
}

/// Una linea por cambio ("Precio de venta: de $199.38 a $210.00") para el
/// dialogo de confirmacion. [cambios] es lo que devolvio [cambiosDeProducto].
List<String> resumenDeCambios(Producto actual, Map<String, dynamic> cambios) {
  final lineas = <String>[];

  if (cambios.containsKey('descripcion')) {
    lineas.add(
      cambios['descripcion'] == null
          ? 'Descripción: se borrará'
          : 'Descripción: se actualizará',
    );
  }
  if (cambios.containsKey('costo_referencia')) {
    lineas.add(
      'Costo de referencia: de ${_dinero(actual.costoReferencia)} a '
      '${_dinero(cambios['costo_referencia'] as String)}',
    );
  }
  if (cambios.containsKey('precio_venta')) {
    lineas.add(
      'Precio de venta: de ${_dinero(actual.precioVenta)} a '
      '${_dinero(cambios['precio_venta'] as String)}',
    );
  }
  if (cambios.containsKey('stock_minimo')) {
    lineas.add(
      'Stock mínimo: de ${Formato.cantidad(actual.stockMinimo)} a '
      '${Formato.cantidad(cambios['stock_minimo'] as String)}',
    );
  }
  return lineas;
}

/// Importe con dos decimales; si el valor trae mas (137.5125) se muestra
/// completo para que un cambio de centesimas de centavo no parezca "igual".
String _dinero(String valor) {
  final numero = Decimal.tryParse(valor);
  if (numero == null) return valor;
  final aCentavos = Decimal.parse(numero.toStringAsFixed(2));
  return aCentavos == numero
      ? Formato.moneda(valor)
      : '\$${sinCerosDeRelleno(valor)}';
}

// ----------------------------------------------------------------- pantalla

class _FormularioEdicion extends StatefulWidget {
  const _FormularioEdicion({required this.producto});

  final Producto producto;

  @override
  State<_FormularioEdicion> createState() => _FormularioEdicionState();
}

class _FormularioEdicionState extends State<_FormularioEdicion> {
  static const _criterio =
      'No fue posible actualizar la información del producto.';
  static const _sinCambios = 'No hay cambios que guardar.';
  static const _textoConfirmacion =
      'Los cambios modificarán permanentemente la información del producto. '
      '¿Desea continuar?';
  static const _avisoCosto =
      'Cambiar el costo de referencia revalúa de inmediato todo el inventario '
      'de este producto.';

  /// Campos editables que el backend puede senalar en un 422.
  static const _camposResaltables = {
    'descripcion',
    'costo_referencia',
    'precio_venta',
    'stock_minimo',
  };

  final _formKey = GlobalKey<FormState>();
  final _servicio = InventarioService();

  late final _descripcion = TextEditingController(
    text: widget.producto.descripcion ?? '',
  );
  late final _costo = TextEditingController(
    text: sinCerosDeRelleno(widget.producto.costoReferencia),
  );
  late final _precio = TextEditingController(
    text: sinCerosDeRelleno(widget.producto.precioVenta),
  );
  late final _stockMinimo = TextEditingController(
    text: sinCerosDeRelleno(widget.producto.stockMinimo),
  );

  /// Cubre la confirmacion Y el envio: dos toques seguidos en "Guardar
  /// cambios" llegan antes de que aparezca el dialogo.
  bool _guardando = false;

  /// Solo el envio: lo que deshabilita los campos y muestra el indicador.
  bool _enviando = false;
  String? _error;
  String? _campoConError;

  @override
  void dispose() {
    for (final c in [_descripcion, _costo, _precio, _stockMinimo]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Un cambio en el campo que senalo el servidor quita el resaltado y su
  /// mensaje; cualquier cambio quita el aviso de "sin cambios".
  void _alEditar(String campo) {
    final quitaResaltado = _campoConError == campo;
    final quitaAviso = _error == _sinCambios;
    if (!quitaResaltado && !quitaAviso) return;
    setState(() {
      if (quitaResaltado) _campoConError = null;
      _error = null;
    });
  }

  Future<bool> _confirmar(Map<String, dynamic> cambios) async {
    final lineas = resumenDeCambios(widget.producto, cambios);
    final cambiaCosto = cambios.containsKey('costo_referencia');

    final resultado = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirmar cambios'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(_textoConfirmacion),
            const SizedBox(height: 12),
            for (final linea in lineas)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  linea,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            if (cambiaCosto) ...[
              const SizedBox(height: 8),
              const Text(_avisoCosto),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(
              'Guardar cambios',
              style: TextStyle(color: AppColors.primaryLight),
            ),
          ),
        ],
      ),
    );
    return resultado ?? false;
  }

  Future<void> _guardar() async {
    if (_guardando) return;
    if (!(_formKey.currentState?.validate() ?? false)) {
      // El campo con error puede quedar arriba, fuera de vista: se lleva a la
      // vista.
      PantallaFormulario.llevarAlPrimerError(_formKey);
      return;
    }

    // `validate` solo revisa los campos que estan en pantalla: se revisan aqui
    // todos, con las mismas reglas (ver `ReglasProducto.primerError`).
    final fuera = ReglasProducto.primerError([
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

    final cambios = cambiosDeProducto(
      widget.producto,
      descripcion: _descripcion.text,
      costoReferencia: _costo.text,
      precioVenta: _precio.text,
      stockMinimo: _stockMinimo.text,
    );
    if (cambios.isEmpty) {
      setState(() {
        _error = _sinCambios;
        _campoConError = null;
      });
      return;
    }

    _guardando = true;
    FocusScope.of(context).unfocus();
    try {
      if (!await _confirmar(cambios) || !mounted) return;

      setState(() {
        _enviando = true;
        _error = null;
        _campoConError = null;
      });
      await _servicio.editarProducto(widget.producto.id, cambios);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        // El producto ya no existe para este usuario (se depuro o el id no es
        // de su empresa): el "No encontrado" del servidor no le dice nada a
        // quien edita.
        _error = e.statusCode == 404
            ? '$_criterio\nEl producto ya no existe.'
            : textoDeError(e, _criterio);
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
    } finally {
      _guardando = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final producto = widget.producto;
    const teclaNumerica = TextInputType.numberWithOptions(decimal: true);

    // Mientras se envia no se puede salir: ver el alta (HU57).
    return PopScope(
      canPop: !_enviando,
      child: PantallaFormulario(
        titulo: 'Editar producto',
        formKey: _formKey,
        etiquetaBoton: 'Guardar cambios',
        enviando: _enviando,
        onEnviar: _guardar,
        error: _error,
        hijos: [
          _DatosFijos(sku: producto.sku, nombre: producto.nombre),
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
            'La edición no afecta los movimientos de inventario ya '
            'registrados.',
          ),
        ],
      ),
    );
  }
}

/// SKU y nombre del producto, de solo lectura, en un recuadro gris.
class _DatosFijos extends StatelessWidget {
  const _DatosFijos({required this.sku, required this.nombre});

  final String sku;
  final String nombre;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          // Gris claro: el texto secundario sigue llegando a 4.5:1 sobre el.
          color: Colors.grey.shade200,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.grey.withValues(alpha: 0.5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _DatoFijo(etiqueta: 'SKU', valor: sku),
            const SizedBox(height: 10),
            _DatoFijo(etiqueta: 'Nombre', valor: nombre),
            const SizedBox(height: 12),
            const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.lock_outline,
                  size: 16,
                  color: AppColors.textSecondary,
                ),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'No se editan: identifican al producto en el historial',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DatoFijo extends StatelessWidget {
  const _DatoFijo({required this.etiqueta, required this.valor});

  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) {
    // Etiqueta y valor se leen juntos ("SKU, EJ-001").
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            etiqueta,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            valor,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w500,
              color: AppColors.black,
            ),
          ),
        ],
      ),
    );
  }
}
