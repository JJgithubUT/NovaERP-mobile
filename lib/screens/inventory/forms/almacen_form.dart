import 'package:flutter/material.dart';

import '../../../core/config/app_colors.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/validadores.dart';
import '../../../core/widgets/campo_formulario.dart';
import '../../../services/inventario_service.dart';
import '../widgets/mensajes_error.dart';
import '../widgets/pantalla_formulario.dart';

/// HU61 - Registro de almacen o bodega. Devuelve true si se creo.
///
/// Campos (issue #14, CA2: nombre, direccion/ubicacion y estado):
///   Nombre                   obligatorio, maximo 200, unico dentro del tenant.
///   Direccion o ubicacion    opcional, maximo 200 (si va vacia no se envia).
///   Estado                   solo informativo: el backend siempre crea el
///                            almacen Activo y no existe forma de crearlo
///                            Inactivo (ni de reactivarlo), asi que no se
///                            ofrece como campo editable para no prometer algo
///                            que no se guarda.
///
/// Guarda con `InventarioService.crearAlmacen` y cierra con
/// `Navigator.pop(true)`: la pantalla base avisa "Almacén registrado." y
/// recarga la pestana de almacenes (no se repite el aviso aqui).
///
/// Criterio CA3 (error general, siempre en la primera linea del aviso):
/// "No fue posible registrar el almacén." Debajo va la causa que explica el
/// servidor; el nombre repetido (422, campo 'nombre') resalta el campo.
///
/// El backend no tiene idempotencia: un reintento duplicaria el registro, asi
/// que el boton queda bloqueado mientras envia y el formulario no se puede
/// cerrar a medio envio (el registro podria crearse sin que nadie se entere).
///
/// Contrato que usa InventarioScreen: la funcion `abrirAltaAlmacen`.
/// Conservar el nombre y la firma.
Future<bool> abrirAltaAlmacen(BuildContext context) async {
  final guardado = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const _FormularioAlmacen(),
    ),
  );
  return guardado ?? false;
}

class _FormularioAlmacen extends StatefulWidget {
  const _FormularioAlmacen();

  @override
  State<_FormularioAlmacen> createState() => _FormularioAlmacenState();
}

class _FormularioAlmacenState extends State<_FormularioAlmacen> {
  static const _criterio = 'No fue posible registrar el almacén.';

  /// Mismo tope que el backend para nombre y ubicacion.
  static const _maximo = 200;

  final _formKey = GlobalKey<FormState>();
  final _servicio = InventarioService();
  final _nombre = TextEditingController();
  final _ubicacion = TextEditingController();

  bool _enviando = false;
  String? _error;
  String? _campoConError;

  @override
  void dispose() {
    _nombre.dispose();
    _ubicacion.dispose();
    super.dispose();
  }

  /// Al corregir el campo que el servidor senalo, se quita su resaltado.
  void _alCorregir(String campo) {
    if (_campoConError == campo) setState(() => _campoConError = null);
  }

  Future<void> _guardar() async {
    // Un segundo toque puede llegar antes de que el boton se redibuje como
    // bloqueado: sin esta guarda se crearian dos almacenes.
    if (_enviando) return;
    if (!(_formKey.currentState?.validate() ?? false)) {
      PantallaFormulario.llevarAlPrimerError(_formKey);
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _enviando = true;
      _error = null;
      _campoConError = null;
    });

    try {
      await _servicio.crearAlmacen(
        nombre: _nombre.text.trim(),
        // Vacia no se envia (lo decide el servicio); se manda recortada.
        ubicacion: _ubicacion.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = _textoDelError(e);
        // Cada campo se resalta solo si el servidor lo nombra: un campo que
        // el formulario no tiene no pinta nada.
        _campoConError = e.campo;
      });
    } catch (_) {
      // Cualquier otro fallo (respuesta inesperada, un error de programacion):
      // el formulario nunca debe quedarse girando.
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = _criterio;
        _campoConError = null;
      });
    }
  }

  /// Criterio + causa. Sin respuesta del servidor no se sabe si el almacen llego
  /// a crearse (pasa con un corte de red justo despues de guardar): se pide
  /// comprobarlo antes de repetir, porque el segundo intento respondera "Ya
  /// existe un almacen con ese nombre".
  String _textoDelError(ApiException e) {
    final texto = textoDeError(e, _criterio);
    if (!e.esErrorDeRed) return texto;
    return '$texto\nAntes de repetirlo, compruebe si el almacén ya quedó '
        'registrado (por ejemplo, en la lista de almacenes).';
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);

    return PopScope(
      // Cerrar con el envio en curso dejaria un almacen creado sin aviso y sin
      // recarga de la lista. Un `Navigator.pop` programatico no se bloquea:
      // el exito sigue cerrando el formulario.
      canPop: !_enviando,
      // El tema de la app pinta la sugerencia de los campos en negro, igual que
      // lo escrito, y un campo vacio parece prellenado. Aqui se pinta en gris
      // oscuro (5.3:1 sobre el blanco del campo).
      child: Theme(
        data: tema.copyWith(
          inputDecorationTheme: tema.inputDecorationTheme.copyWith(
            hintStyle: const TextStyle(color: AppColors.textSecondary),
          ),
        ),
        child: PantallaFormulario(
          titulo: 'Nuevo almacén',
          formKey: _formKey,
          etiquetaBoton: 'Registrar almacén',
          enviando: _enviando,
          onEnviar: _guardar,
          error: _error,
          hijos: [
            CampoFormulario(
              etiqueta: 'Nombre',
              controlador: _nombre,
              habilitado: !_enviando,
              resaltado: _campoConError == 'nombre',
              hint: 'Ej. Almacén central',
              ayuda: 'Debe ser único: no puede repetir el de otro almacén.',
              accionTeclado: TextInputAction.next,
              onCambio: (_) => _alCorregir('nombre'),
              validador: (v) => Validadores.texto(
                v,
                mensajeVacio: 'El nombre es obligatorio',
                max: _maximo,
              ),
            ),
            CampoFormulario(
              etiqueta: 'Dirección o ubicación (opcional)',
              controlador: _ubicacion,
              habilitado: !_enviando,
              resaltado: _campoConError == 'ubicacion',
              hint: 'Ej. Monterrey, N.L.',
              ayuda: 'Ciudad, domicilio o referencia de la bodega.',
              accionTeclado: TextInputAction.done,
              alEnviar: (_) => _guardar(),
              onCambio: (_) => _alCorregir('ubicacion'),
              validador: (v) => Validadores.texto(
                v,
                mensajeVacio: '',
                obligatorio: false,
                max: _maximo,
              ),
            ),
            const _EstadoInformativo(),
          ],
        ),
      ),
    );
  }
}

/// El estado se muestra pero no se elige: un almacen nuevo siempre nace
/// Activo. Se lee como un solo bloque para el lector de pantalla. Fondo verde
/// claro (el mismo tono que la insignia "Activo" de la lista) y textos que
/// cumplen 4.5:1; el gris translucido que tenia antes dejaba la segunda linea
/// en 4.4:1.
class _EstadoInformativo extends StatelessWidget {
  const _EstadoInformativo();

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.green.shade50,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.green.shade200),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.check_circle_outline,
              size: 20,
              color: Colors.green.shade800,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Estado: Activo',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Colors.green.shade900,
                    ),
                  ),
                  const SizedBox(height: 2),
                  const Text(
                    'Un almacén nuevo nace activo.',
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
      ),
    );
  }
}
