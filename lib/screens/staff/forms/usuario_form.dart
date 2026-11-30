import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/config/app_colors.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/widgets/campo_formulario.dart';
import '../../../models/personal.dart';
import '../../../services/personal_service.dart';
import '../widgets/enlace_activacion.dart';

/// Alta de usuario (RF-05). Devuelve true si se creo.
///
/// Al terminar muestra el enlace de activacion, que es la unica vez que el
/// backend lo entrega en claro.
Future<bool> abrirAltaUsuario(BuildContext context) async {
  final creado = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const _FormularioUsuario(),
    ),
  );
  return creado ?? false;
}

class _FormularioUsuario extends StatefulWidget {
  const _FormularioUsuario();

  @override
  State<_FormularioUsuario> createState() => _FormularioUsuarioState();
}

class _FormularioUsuarioState extends State<_FormularioUsuario> {
  final _formKey = GlobalKey<FormState>();
  final _servicio = PersonalService();

  final _correo = TextEditingController();
  final _nombre = TextEditingController();
  final _telefono = TextEditingController();
  final _puesto = TextEditingController();
  final _departamento = TextEditingController();

  List<Rol> _rolesDisponibles = const [];
  final _rolesElegidos = <String>{};

  bool _cargandoRoles = true;
  bool _enviando = false;
  String? _error;
  String? _campoConError;

  @override
  void initState() {
    super.initState();
    _cargarRoles();
  }

  @override
  void dispose() {
    for (final c in [_correo, _nombre, _telefono, _puesto, _departamento]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _cargarRoles() async {
    try {
      final roles = await _servicio.rolesActivos();
      if (!mounted) return;
      setState(() {
        _rolesDisponibles = roles;
        _cargandoRoles = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _cargandoRoles = false;
        // Sin permiso de lectura de roles se puede dar de alta igual; el
        // backend permite crear el usuario sin roles y asignarlos despues.
        if (!e.esPermisoDenegado) _error = e.mensaje;
      });
    }
  }

  Future<void> _crear() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    // RF-05/RN04: el backend exige al menos un rol. Avisarlo aqui evita un
    // viaje al servidor para que rebote con un 422.
    if (_rolesElegidos.isEmpty) {
      setState(() {
        _error = 'Debe asignar al menos un rol al usuario.';
        _campoConError = 'roles';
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
      final creado = await _servicio.crearUsuario(
        correo: _correo.text.trim(),
        nombreCompleto: _nombre.text.trim(),
        telefono: _telefono.text.trim(),
        puesto: _puesto.text.trim(),
        departamento: _departamento.text.trim(),
        rolesIds: _rolesElegidos.toList(),
      );

      if (!mounted) return;

      final token = creado.tokenActivacion;
      if (token != null && token.isNotEmpty) {
        await mostrarEnlaceActivacion(
          context,
          nombreUsuario: creado.nombreCompleto,
          correo: creado.correo,
          token: token,
        );
      }

      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = e.mensaje;
        _campoConError = e.campo;
      });
    } catch (_) {
      // Cualquier otro fallo (red caida, respuesta inesperada): el formulario
      // nunca debe quedarse girando.
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = 'No se pudo guardar. Revise su conexión e intente de nuevo.';
        _campoConError = null;
      });
    }
  }

  Widget _seccionRoles() {
    if (_cargandoRoles) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: AppColors.primary,
            ),
          ),
        ),
      );
    }
    if (_rolesDisponibles.isEmpty) {
      // Sin roles no se puede dar de alta a nadie: el backend rechaza el alta
      // sin al menos uno.
      return const Text(
        'No hay roles disponibles, o su cuenta no puede consultarlos. Cree un '
        'rol desde el portal web antes de dar de alta usuarios.',
        style: TextStyle(fontSize: 13, height: 1.4, color: AppColors.warning),
      );
    }
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final rol in _rolesDisponibles)
          _PastillaRol(
            etiqueta: rol.nombre,
            elegida: _rolesElegidos.contains(rol.id),
            onTap: _enviando
                ? null
                : () => setState(() {
                    if (_rolesElegidos.contains(rol.id)) {
                      _rolesElegidos.remove(rol.id);
                    } else {
                      _rolesElegidos.add(rol.id);
                    }
                  }),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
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
                            titulo: 'DATOS DE LA CUENTA',
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                CampoFormulario(
                                  etiqueta: 'Correo electrónico',
                                  controlador: _correo,
                                  habilitado: !_enviando,
                                  tipo: TextInputType.emailAddress,
                                  resaltado: _campoConError == 'correo',
                                  validador: (v) {
                                    final texto = v?.trim() ?? '';
                                    if (texto.isEmpty) {
                                      return 'El correo es obligatorio';
                                    }
                                    if (texto.length > 150) {
                                      return 'El correo no puede pasar de 150 '
                                          'caracteres';
                                    }
                                    if (!RegExp(
                                      r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
                                    ).hasMatch(texto)) {
                                      return 'Correo no válido';
                                    }
                                    return null;
                                  },
                                ),
                                CampoFormulario(
                                  etiqueta: 'Nombre completo',
                                  controlador: _nombre,
                                  habilitado: !_enviando,
                                  resaltado:
                                      _campoConError == 'nombre_completo',
                                  validador: (v) => (v?.trim().isEmpty ?? true)
                                      ? 'El nombre es obligatorio'
                                      : null,
                                ),
                                CampoFormulario(
                                  etiqueta: 'Teléfono (opcional)',
                                  controlador: _telefono,
                                  habilitado: !_enviando,
                                  tipo: TextInputType.phone,
                                  resaltado: _campoConError == 'telefono',
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          _Tarjeta(
                            titulo: 'PUESTO Y DEPARTAMENTO',
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                CampoFormulario(
                                  etiqueta: 'Puesto (opcional)',
                                  controlador: _puesto,
                                  habilitado: !_enviando,
                                  resaltado: _campoConError == 'puesto',
                                ),
                                CampoFormulario(
                                  etiqueta: 'Departamento (opcional)',
                                  controlador: _departamento,
                                  habilitado: !_enviando,
                                  resaltado: _campoConError == 'departamento',
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          _Tarjeta(
                            titulo: 'ROLES',
                            detalle: _rolesElegidos.isEmpty
                                ? 'Al menos uno'
                                : '${_rolesElegidos.length} seleccionados',
                            detalleResaltado: _campoConError == 'roles',
                            child: _seccionRoles(),
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 16),
                            _BannerError(mensaje: _error!),
                          ],
                          const SizedBox(height: 16),
                          const _Nota(
                            'Al crearlo recibirá un enlace de activación para '
                            'compartir con la persona. Se muestra una sola vez.',
                          ),
                          const SizedBox(height: 20),
                          SizedBox(
                            height: 52,
                            child: ElevatedButton(
                              onPressed: _enviando ? null : _crear,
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
                                  : const Text('Crear usuario'),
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

/// Rol elegible: blanco con borde fino; elegido en guinda con texto blanco.
class _PastillaRol extends StatelessWidget {
  const _PastillaRol({
    required this.etiqueta,
    required this.elegida,
    required this.onTap,
  });

  final String etiqueta;
  final bool elegida;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radio = BorderRadius.circular(10);

    return Material(
      color: elegida ? AppColors.primary : AppColors.white,
      borderRadius: radio,
      child: InkWell(
        onTap: onTap,
        borderRadius: radio,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: radio,
            border: Border.all(
              color: elegida
                  ? AppColors.primary
                  : AppColors.grey.withValues(alpha: 0.25),
            ),
          ),
          child: Text(
            etiqueta,
            style: TextStyle(
              fontSize: 13,
              fontWeight: elegida ? FontWeight.w700 : FontWeight.w500,
              color: elegida ? AppColors.white : AppColors.black,
            ),
          ),
        ),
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
                      'PERSONAL · USUARIOS',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 2.0,
                        color: AppColors.white.withValues(alpha: 0.7),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Nuevo usuario',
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
                      'Capture sus datos y asígnele al menos un rol.',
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

/// Nota informativa con franja lateral.
class _Nota extends StatelessWidget {
  const _Nota(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.grey.withValues(alpha: 0.18)),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 3, color: AppColors.primary),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  texto,
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    color: AppColors.grey,
                  ),
                ),
              ),
            ),
          ],
        ),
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
