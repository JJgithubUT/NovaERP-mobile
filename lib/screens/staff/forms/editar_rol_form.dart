import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/config/app_colors.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/widgets/campo_formulario.dart';
import '../../../core/widgets/selector_permisos.dart';
import '../../../models/personal.dart';
import '../../../services/personal_service.dart';

/// HU12 - Modificar nombre y permisos de un rol existente. Devuelve true si se
/// guardaron cambios.
///
/// Precarga el rol y envia solo lo que cambio. El conjunto de permisos se manda
/// COMPLETO (el backend lo reemplaza entero). Los cambios surten efecto en la
/// siguiente peticion de cualquier usuario con el rol.
///
/// Los permisos de modulos que la empresa tiene desactivados (`inerte`) no se
/// pueden reenviar: el backend los rechaza. Por eso al guardar se retiran del
/// rol, y el formulario lo avisa antes.
Future<bool> abrirEdicionRol(BuildContext context, Rol rol) async {
  final guardado = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _FormularioEdicionRol(rol: rol),
    ),
  );
  return guardado ?? false;
}

const _errorGeneral = 'No fue posible actualizar el rol.';

class _FormularioEdicionRol extends StatefulWidget {
  const _FormularioEdicionRol({required this.rol});

  final Rol rol;

  @override
  State<_FormularioEdicionRol> createState() => _FormularioEdicionRolState();
}

class _FormularioEdicionRolState extends State<_FormularioEdicionRol> {
  final _formKey = GlobalKey<FormState>();
  final _servicio = PersonalService();
  late final _nombre = TextEditingController(text: widget.rol.nombre);

  List<DominioPermisos> _catalogo = const [];

  /// Codigos de los permisos inertes del catalogo: no se pueden enviar.
  Set<String> _inertes = {};

  late Set<String> _permisos = {...widget.rol.codigosPermisos};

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
        _inertes = {
          for (final d in catalogo)
            for (final p in d.permisos.where((p) => p.inerte)) p.codigo,
        };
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

  /// Permisos del rol que se retirarian por ser de un modulo inactivo.
  Set<String> get _inertesDelRol =>
      widget.rol.codigosPermisos.intersection(_inertes);

  /// Permisos que se enviarian: los elegidos, sin los inertes.
  Set<String> get _permisosAEnviar => _permisos.difference(_inertes);

  /// Solo lo que difiere del rol vigente.
  Map<String, dynamic> _cambios() {
    final cambios = <String, dynamic>{};
    final nombre = _nombre.text.trim();
    if (nombre != widget.rol.nombre) cambios['nombre'] = nombre;

    final originales = widget.rol.codigosPermisos.difference(_inertes);
    final nuevos = _permisosAEnviar;
    final igual =
        originales.length == nuevos.length && originales.containsAll(nuevos);
    // Los permisos solo se envian si el usuario cambio la seleccion. Si solo
    // renombra el rol, el conjunto (con sus permisos inertes) no se toca.
    if (!igual) cambios['permisos'] = nuevos.toList();
    return cambios;
  }

  Future<bool> _confirmar(Map<String, dynamic> cambios) async {
    final n = widget.rol.usuariosAsignados;
    final alcance = n == 0
        ? 'Ningún usuario tiene este rol por ahora.'
        : n == 1
        ? 'Se aplicará de inmediato a 1 usuario con este rol.'
        : 'Se aplicará de inmediato a los $n usuarios con este rol.';
    final retira = _inertesDelRol.isEmpty || !cambios.containsKey('permisos')
        ? ''
        : '\n\nSe retirarán ${_inertesDelRol.length} permisos de módulos '
              'inactivos.';

    final resultado = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Guardar cambios',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
            color: AppColors.black,
          ),
        ),
        content: Text(
          '$alcance$retira\n\n¿Desea continuar?',
          style: const TextStyle(
            fontSize: 14,
            height: 1.4,
            color: AppColors.grey,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            style: TextButton.styleFrom(foregroundColor: AppColors.grey),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.primaryLight,
              textStyle: const TextStyle(fontWeight: FontWeight.w700),
            ),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    return resultado ?? false;
  }

  Future<void> _guardar() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final cambios = _cambios();
    if (cambios.containsKey('permisos') && _permisosAEnviar.isEmpty) {
      setState(() {
        _error = 'El rol debe conservar al menos un permiso.';
        _campoConError = 'permisos';
      });
      return;
    }
    if (cambios.isEmpty) {
      setState(() {
        _error = 'No hay cambios que guardar.';
        _campoConError = null;
      });
      return;
    }
    if (!await _confirmar(cambios) || !mounted) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _enviando = true;
      _error = null;
      _campoConError = null;
    });

    try {
      await _servicio.editarRol(widget.rol.id, cambios);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        // 403 (rol de sistema) y 422 (nombre repetido, permisos invalidos)
        // traen un mensaje especifico; el resto usa el texto general.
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

    final n = widget.rol.usuariosAsignados;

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
              _Cabecera(
                nombreRol: widget.rol.nombre,
                usuarios: n,
                onCerrar: () => Navigator.of(context).maybePop(),
              ),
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
                            detalle: '${_permisosAEnviar.length} seleccionados',
                            detalleResaltado: _campoConError == 'permisos',
                            child: _seccionPermisos(),
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 16),
                            _BannerError(mensaje: _error!),
                          ],
                          const SizedBox(height: 20),
                          SizedBox(
                            height: 52,
                            child: ElevatedButton(
                              onPressed: puedeGuardar ? _guardar : null,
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
                                  : const Text('Guardar cambios'),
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

  /// Contenido de la tarjeta de permisos segun el estado del catalogo.
  Widget _seccionPermisos() {
    if (_cargandoCatalogo) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
      );
    }
    if (_errorCatalogo != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          children: [
            Text(
              _errorCatalogo!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13.5,
                height: 1.4,
                color: AppColors.warning,
              ),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: _cargarCatalogo,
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_inertesDelRol.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: AppColors.warning.withValues(alpha: 0.30),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(width: 3, color: AppColors.warning),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        'Este rol tiene ${_inertesDelRol.length} permisos de '
                        'módulos inactivos en la empresa. Si cambia la '
                        'selección de permisos, se retirarán del rol al '
                        'guardar.',
                        style: const TextStyle(
                          fontSize: 12.5,
                          height: 1.4,
                          color: AppColors.black,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        SelectorPermisos(
          catalogo: _catalogo,
          seleccionados: _permisos,
          habilitado: !_enviando,
          resaltado: _campoConError == 'permisos',
          onCambio: (nuevo) => setState(() {
            _permisos = nuevo;
            if (_campoConError == 'permisos') {
              _campoConError = null;
              _error = null;
            }
          }),
        ),
      ],
    );
  }
}

/// Franja primaria con boton de cerrar, etiqueta, titulo y alcance del rol.
class _Cabecera extends StatelessWidget {
  const _Cabecera({
    required this.nombreRol,
    required this.usuarios,
    required this.onCerrar,
  });

  final String nombreRol;
  final int usuarios;
  final VoidCallback onCerrar;

  @override
  Widget build(BuildContext context) {
    final arriba = MediaQuery.paddingOf(context).top;
    final alcance = usuarios == 0
        ? 'Sin usuarios asignados'
        : usuarios == 1
        ? '1 usuario con este rol'
        : '$usuarios usuarios con este rol';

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
                      'Editar rol',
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
                      '$nombreRol · $alcance',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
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
