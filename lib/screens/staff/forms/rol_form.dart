import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/config/app_colors.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/widgets/campo_formulario.dart';
import '../../../core/widgets/selector_permisos.dart';
import '../../../models/personal.dart';
import '../../../services/personal_service.dart';

/// HU10 - Crear rol de trabajo. Devuelve true si se creo.
///
/// El selector solo ofrece permisos del catalogo maestro, agrupados por
/// dominio (`GET /api/core/permisos/`). Se bloquea el guardado sin nombre y sin
/// al menos un permiso; el nombre repetido dentro de la empresa lo rechaza el
/// backend (422, campo 'nombre') y se muestra junto al campo.
///
/// Contrato que usa StaffScreen: la funcion `abrirAltaRol`.
Future<bool> abrirAltaRol(BuildContext context) async {
  final creado = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const _FormularioRol(),
    ),
  );
  return creado ?? false;
}

const _errorGeneral =
    'No fue posible crear el rol. Verifique los datos e intente nuevamente.';

class _FormularioRol extends StatefulWidget {
  const _FormularioRol();

  @override
  State<_FormularioRol> createState() => _FormularioRolState();
}

class _FormularioRolState extends State<_FormularioRol> {
  final _formKey = GlobalKey<FormState>();
  final _servicio = PersonalService();
  final _nombre = TextEditingController();

  List<DominioPermisos> _catalogo = const [];
  Set<String> _permisos = {};

  bool _cargandoCatalogo = true;
  String? _errorCatalogo;
  bool _enviando = false;
  String? _error;
  String? _campoConError;

  @override
  void initState() {
    super.initState();
    _cargarCatalogo();
  }

  @override
  void dispose() {
    _nombre.dispose();
    super.dispose();
  }

  Future<void> _cargarCatalogo() async {
    setState(() {
      _cargandoCatalogo = true;
      _errorCatalogo = null;
    });
    try {
      final catalogo = await _servicio.catalogoPermisos();
      if (!mounted) return;
      setState(() {
        _catalogo = catalogo;
        _cargandoCatalogo = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _cargandoCatalogo = false;
        _errorCatalogo = e.esPermisoDenegado
            ? e.mensaje
            : 'No fue posible cargar el catálogo de permisos.';
      });
    }
  }

  Future<void> _crear() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    // CU3: sin al menos un permiso no se guarda. Se avisa aqui para no hacer un
    // viaje al servidor que rebotaria con un 422.
    if (_permisos.isEmpty) {
      setState(() {
        _error = 'Debe seleccionar al menos un permiso.';
        _campoConError = 'permisos';
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _enviando = true;
      _error = null;
      _campoConError = null;
    });

    try {
      await _servicio.crearRol(
        nombre: _nombre.text.trim(),
        permisos: _permisos,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        // Las reglas de negocio (nombre repetido, permisos invalidos) traen un
        // mensaje especifico; cualquier otra falla usa el texto general.
        _error = e.esReglaDeNegocio || e.esPermisoDenegado
            ? e.mensaje
            : _errorGeneral;
        _campoConError = e.campo;
      });
    } catch (_) {
      // Cualquier otro fallo: el formulario nunca debe quedarse girando.
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = _errorGeneral;
        _campoConError = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final puedeGuardar =
        !_enviando && !_cargandoCatalogo && _errorCatalogo == null;

    final errorPermisos = _campoConError == 'permisos';

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              _Cabecera(onCerrar: () => Navigator.of(context).maybePop()),
              Transform.translate(
                offset: const Offset(0, -44),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _Tarjeta(
                            titulo: 'DATOS DEL ROL',
                            child: CampoFormulario(
                              etiqueta: 'Nombre del rol',
                              controlador: _nombre,
                              habilitado: !_enviando,
                              resaltado: _campoConError == 'nombre',
                              // Al corregir el nombre se quita el error que dejo
                              // el servidor (por ejemplo "ya existe un rol con
                              // ese nombre").
                              onCambio: (_) {
                                if (_campoConError == 'nombre') {
                                  setState(() {
                                    _campoConError = null;
                                    _error = null;
                                  });
                                }
                              },
                              validador: (v) {
                                final texto = v?.trim() ?? '';
                                if (texto.isEmpty) {
                                  return 'El nombre es obligatorio';
                                }
                                if (texto.length > 100) {
                                  return 'El nombre no puede pasar de 100 '
                                      'caracteres';
                                }
                                return null;
                              },
                            ),
                          ),
                          const SizedBox(height: 16),
                          _Tarjeta(
                            titulo: 'PERMISOS',
                            detalle: _permisos.isEmpty
                                ? 'Al menos uno'
                                : '${_permisos.length} seleccionados',
                            detalleResaltado: errorPermisos,
                            child: _cargandoCatalogo
                                ? const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 24),
                                    child: Center(
                                      child: CircularProgressIndicator(
                                        color: AppColors.primary,
                                      ),
                                    ),
                                  )
                                : _errorCatalogo != null
                                ? _ErrorCatalogo(
                                    mensaje: _errorCatalogo!,
                                    onReintentar: _cargarCatalogo,
                                  )
                                : SelectorPermisos(
                                    catalogo: _catalogo,
                                    seleccionados: _permisos,
                                    habilitado: !_enviando,
                                    resaltado: errorPermisos,
                                    onCambio: (nuevo) => setState(() {
                                      _permisos = nuevo;
                                      if (_campoConError == 'permisos') {
                                        _campoConError = null;
                                        _error = null;
                                      }
                                    }),
                                  ),
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 16),
                            _BannerError(mensaje: _error!),
                          ],
                          const SizedBox(height: 20),
                          SizedBox(
                            height: 52,
                            child: ElevatedButton(
                              onPressed: puedeGuardar ? _crear : null,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                                disabledBackgroundColor: AppColors.primary
                                    .withValues(alpha: 0.4),
                                disabledForegroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                textStyle: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              child: _enviando
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.5,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Text('Crear rol'),
                            ),
                          ),
                          SizedBox(
                            height: MediaQuery.paddingOf(context).bottom,
                          ),
                        ],
                      ),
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

class _ErrorCatalogo extends StatelessWidget {
  const _ErrorCatalogo({required this.mensaje, required this.onReintentar});

  final String mensaje;
  final VoidCallback onReintentar;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        children: [
          Text(
            mensaje,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13.5,
              height: 1.4,
              color: AppColors.warning,
            ),
          ),
          const SizedBox(height: 4),
          TextButton(
            onPressed: onReintentar,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.primary,
              textStyle: const TextStyle(fontWeight: FontWeight.w600),
            ),
            child: const Text('Reintentar'),
          ),
        ],
      ),
    );
  }
}

/// Franja primaria con boton de cerrar, etiqueta y titulo.
class _Cabecera extends StatelessWidget {
  const _Cabecera({required this.onCerrar});

  final VoidCallback onCerrar;

  @override
  Widget build(BuildContext context) {
    final arriba = MediaQuery.paddingOf(context).top;

    return Container(
      width: double.infinity,
      color: AppColors.primary,
      child: Stack(
        children: [
          const Positioned(top: -70, right: -70, child: _Anillo(size: 240)),
          const Positioned(top: -20, right: -20, child: _Anillo(size: 140)),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(
                padding: EdgeInsets.fromLTRB(28, arriba + 64, 28, 84),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'PERSONAL · ROLES',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 2.0,
                        color: AppColors.white.withValues(alpha: 0.7),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Nuevo rol',
                      style: TextStyle(
                        fontSize: 28,
                        height: 1.15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.6,
                        color: AppColors.white,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Asigne un nombre y elija sus permisos.',
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.4,
                        color: AppColors.white.withValues(alpha: 0.85),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Boton de cerrar fijo en la esquina superior izquierda.
          Positioned(
            top: arriba + 8,
            left: 8,
            child: IconButton(
              onPressed: onCerrar,
              icon: const Icon(Icons.close_rounded),
              color: AppColors.white,
              tooltip: 'Cerrar',
            ),
          ),
        ],
      ),
    );
  }
}

/// Tarjeta blanca con etiqueta de seccion (y un detalle opcional a la derecha).
class _Tarjeta extends StatelessWidget {
  const _Tarjeta({
    required this.titulo,
    required this.child,
    this.detalle,
    this.detalleResaltado = false,
  });

  final String titulo;
  final Widget child;
  final String? detalle;
  final bool detalleResaltado;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: AppColors.black.withValues(alpha: 0.08),
            blurRadius: 26,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  titulo,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.6,
                    color: AppColors.grey,
                  ),
                ),
              ),
              if (detalle != null)
                Text(
                  detalle!,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: detalleResaltado
                        ? AppColors.primary
                        : AppColors.grey,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _BannerError extends StatelessWidget {
  const _BannerError({required this.mensaje});

  final String mensaje;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.22)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.error_outline_rounded,
            size: 18,
            color: AppColors.primary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              mensaje,
              style: const TextStyle(
                fontSize: 13,
                height: 1.45,
                fontWeight: FontWeight.w500,
                color: AppColors.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Anillo blanco muy tenue para la cabecera (mismo detalle que el login).
class _Anillo extends StatelessWidget {
  const _Anillo({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: AppColors.white.withValues(alpha: 0.10),
            width: 1.5,
          ),
        ),
      ),
    );
  }
}
