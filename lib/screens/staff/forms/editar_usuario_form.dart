import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/config/app_colors.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/widgets/campo_formulario.dart';
import '../../../models/personal.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/personal_service.dart';
import '../widgets/enlace_activacion.dart';

/// HU07 - Edicion de un usuario existente. Devuelve true si se guardaron
/// cambios.
///
/// Precarga los datos vigentes, aplica las mismas validaciones del alta
/// (HU05), pide confirmacion explicita y envia SOLO los campos que cambiaron.
/// Si cambia el correo el backend deja al usuario en "pendiente de
/// verificacion" y devuelve un token nuevo, que se muestra igual que en el alta.
///
/// Los roles NO se editan aqui: se gestionan en HU14/HU15.
Future<bool> abrirEdicionUsuario(
  BuildContext context,
  UsuarioDirectorio usuario,
) async {
  final guardado = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _FormularioEdicion(usuario: usuario),
    ),
  );
  return guardado ?? false;
}

class _FormularioEdicion extends StatefulWidget {
  const _FormularioEdicion({required this.usuario});

  final UsuarioDirectorio usuario;

  @override
  State<_FormularioEdicion> createState() => _FormularioEdicionState();
}

class _FormularioEdicionState extends State<_FormularioEdicion> {
  final _formKey = GlobalKey<FormState>();
  final _servicio = PersonalService();

  late final _correo = TextEditingController(text: widget.usuario.correo);
  late final _nombre = TextEditingController(
    text: widget.usuario.nombreCompleto,
  );
  late final _telefono = TextEditingController(
    text: widget.usuario.telefono ?? '',
  );
  late final _puesto = TextEditingController(text: widget.usuario.puesto ?? '');
  late final _departamento = TextEditingController(
    text: widget.usuario.departamento ?? '',
  );

  bool _enviando = false;
  String? _error;
  String? _campoConError;

  /// El backend solo deja que cada quien edite su nombre y su telefono; correo,
  /// puesto y departamento los cambia un administrador sobre otra persona.
  bool get _esPropio =>
      context.read<AuthProvider>().contexto?.usuario.id == widget.usuario.id;

  @override
  void dispose() {
    for (final c in [_correo, _nombre, _telefono, _puesto, _departamento]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Solo lo que difiere de los datos vigentes.
  Map<String, dynamic> _cambios() {
    final u = widget.usuario;
    final cambios = <String, dynamic>{};
    void comparar(String clave, String nuevo, String? actual) {
      if (nuevo.trim() != (actual ?? '')) cambios[clave] = nuevo.trim();
    }

    comparar('nombre_completo', _nombre.text, u.nombreCompleto);
    comparar('telefono', _telefono.text, u.telefono);
    if (!_esPropio) {
      comparar('correo', _correo.text, u.correo);
      comparar('puesto', _puesto.text, u.puesto);
      comparar('departamento', _departamento.text, u.departamento);
    }
    return cambios;
  }

  Future<bool> _confirmar() async {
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
        content: const Text(
          'Los cambios modificarán permanentemente la información del usuario. '
          '¿Desea continuar?',
          style: TextStyle(fontSize: 14, height: 1.4, color: AppColors.grey),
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

  String _mensajeDe(ApiException e) {
    // Mensajes diferenciados: permisos, usuario inexistente, y el resto
    // (correo duplicado, datos invalidos) los trae el backend en `mensaje`.
    if (e.esPermisoDenegado) {
      return 'No tiene permisos para editar usuarios.';
    }
    if (e.statusCode == 404) return 'El usuario ya no existe.';
    return e.mensaje;
  }

  Future<void> _guardar() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final cambios = _cambios();
    if (cambios.isEmpty) {
      setState(() => _error = 'No hay cambios que guardar.');
      return;
    }
    if (!await _confirmar() || !mounted) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _enviando = true;
      _error = null;
      _campoConError = null;
    });

    try {
      final resultado = await _servicio.editarUsuario(
        widget.usuario.id,
        cambios,
      );
      if (!mounted) return;

      final token = resultado.tokenActivacion;
      if (cambios.containsKey('correo') && token != null && token.isNotEmpty) {
        await mostrarEnlaceActivacion(
          context,
          nombreUsuario: resultado.nombreCompleto,
          correo: resultado.correo,
          token: token,
        );
      }

      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = _mensajeDe(e);
        _campoConError = e.campo;
      });
    } catch (_) {
      // Cualquier otro fallo (red caida, respuesta inesperada, un error de
      // programacion): el formulario nunca debe quedarse girando.
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = 'No se pudo guardar. Revise su conexión e intente de nuevo.';
        _campoConError = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final esPropio = _esPropio;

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
                nombre: widget.usuario.nombreCompleto,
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
                            titulo: 'DATOS DE LA CUENTA',
                            children: [
                              CampoFormulario(
                                etiqueta: 'Correo electrónico',
                                controlador: _correo,
                                habilitado: !_enviando && !esPropio,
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
                                resaltado: _campoConError == 'nombre_completo',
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
                          const SizedBox(height: 16),
                          _Tarjeta(
                            titulo: 'PUESTO Y DEPARTAMENTO',
                            children: [
                              CampoFormulario(
                                etiqueta: 'Puesto (opcional)',
                                controlador: _puesto,
                                habilitado: !_enviando && !esPropio,
                                resaltado: _campoConError == 'puesto',
                              ),
                              CampoFormulario(
                                etiqueta: 'Departamento (opcional)',
                                controlador: _departamento,
                                habilitado: !_enviando && !esPropio,
                                resaltado: _campoConError == 'departamento',
                              ),
                            ],
                          ),
                          if (esPropio) ...[
                            const SizedBox(height: 16),
                            const _Nota(
                              'Solo puede modificar su nombre y su teléfono. El '
                              'correo, el puesto y el departamento los cambia un '
                              'administrador.',
                            ),
                          ],
                          if (_error != null) ...[
                            const SizedBox(height: 16),
                            _BannerError(mensaje: _error!),
                          ],
                          const SizedBox(height: 20),
                          SizedBox(
                            height: 52,
                            child: ElevatedButton(
                              onPressed: _enviando ? null : _guardar,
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
}

/// Franja primaria con boton de cerrar, etiqueta, titulo y nombre del usuario.
class _Cabecera extends StatelessWidget {
  const _Cabecera({required this.nombre, required this.onCerrar});

  final String nombre;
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
                      'Editar usuario',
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
                      nombre,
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

/// Tarjeta blanca con etiqueta de seccion.
class _Tarjeta extends StatelessWidget {
  const _Tarjeta({required this.titulo, required this.children});

  final String titulo;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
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
          Text(
            titulo,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.6,
              color: AppColors.grey,
            ),
          ),
          const SizedBox(height: 14),
          ...children,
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
