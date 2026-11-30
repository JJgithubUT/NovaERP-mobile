import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/config/app_colors.dart';
import '../../core/network/api_exception.dart';
import '../../core/utils/formato.dart';
import '../../models/personal.dart';
import '../../services/personal_service.dart';
import 'widgets/accion_asignar_roles.dart';
import 'widgets/accion_editar_usuario.dart';
import 'widgets/accion_suspension.dart';
import 'widgets/fila_rol_usuario.dart';

/// Ficha de un usuario con las acciones administrativas sobre el.
///
/// Devuelve true si algo cambio, para que el directorio se recargue.
///
/// Este archivo es BASE: ninguna HU necesita editarlo. Las acciones viven en
/// sus propios archivos y esta ficha solo las coloca:
///   HU07 -> widgets/accion_editar_usuario.dart
///   HU08 -> widgets/accion_suspension.dart
///   HU14 -> widgets/accion_asignar_roles.dart
///   HU15 -> widgets/fila_rol_usuario.dart
Future<bool> abrirDetalleUsuario(
  BuildContext context,
  UsuarioDirectorio usuario,
) async {
  final cambio = await Navigator.of(context).push<bool>(
    MaterialPageRoute(builder: (_) => _DetalleUsuario(usuario: usuario)),
  );
  return cambio ?? false;
}

class _DetalleUsuario extends StatefulWidget {
  const _DetalleUsuario({required this.usuario});

  final UsuarioDirectorio usuario;

  @override
  State<_DetalleUsuario> createState() => _DetalleUsuarioState();
}

class _DetalleUsuarioState extends State<_DetalleUsuario> {
  final _servicio = PersonalService();

  late String _estado = widget.usuario.estado;
  bool _huboCambios = false;

  /// Roles del usuario con su id. Nulo mientras se cargan.
  List<RolAsignado>? _roles;
  String? _errorRoles;

  @override
  void initState() {
    super.initState();
    _cargarRoles();
  }

  Future<void> _cargarRoles() async {
    setState(() {
      _roles = null;
      _errorRoles = null;
    });
    try {
      final roles = await _servicio.resolverRoles(widget.usuario.roles);
      if (!mounted) return;
      setState(() => _roles = roles);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorRoles = e.esPermisoDenegado
            ? 'No tiene permiso para consultar los roles.'
            : 'No fue posible cargar los roles del usuario.';
      });
    }
  }

  /// Las acciones de roles (HU14 y HU15) avisan aqui con la lista resultante.
  void _alCambiarRoles(List<RolAsignado> nuevos) {
    setState(() {
      _roles = nuevos;
      _huboCambios = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final usuario = widget.usuario;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (yaSalio, _) {
        if (!yaSalio) Navigator.of(context).pop(_huboCambios);
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: AppColors.background,
          body: ListView(
            padding: EdgeInsets.zero,
            children: [
              _Cabecera(
                iniciales: usuario.iniciales,
                nombre: usuario.nombreCompleto,
                correo: usuario.correo,
                estado: _estado,
                onVolver: () => Navigator.of(context).pop(_huboCambios),
              ),
              Transform.translate(
                offset: const Offset(0, -36),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _Seccion(
                            titulo: 'Datos',
                            hijos: [
                              _Fila(
                                titulo: 'Puesto',
                                valor: usuario.puesto ?? '—',
                              ),
                              _Fila(
                                titulo: 'Departamento',
                                valor: usuario.departamento ?? '—',
                              ),
                              _Fila(
                                titulo: 'Teléfono',
                                valor: usuario.telefono ?? '—',
                              ),
                              _Fila(
                                titulo: 'Último acceso',
                                valor: usuario.ultimoAcceso == null
                                    ? 'Nunca ha ingresado'
                                    : Formato.fechaHora(usuario.ultimoAcceso),
                              ),
                              _Fila(
                                titulo: 'Alta',
                                valor: Formato.fechaHora(usuario.creadoEn),
                                ultima: true,
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          _Seccion(
                            titulo: 'Roles',
                            hijos: [
                              if (_errorRoles != null)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    18,
                                    6,
                                    10,
                                    6,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          _errorRoles!,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            height: 1.4,
                                            color: AppColors.warning,
                                          ),
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: _cargarRoles,
                                        style: TextButton.styleFrom(
                                          foregroundColor: AppColors.primary,
                                          textStyle: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        child: const Text('Reintentar'),
                                      ),
                                    ],
                                  ),
                                )
                              else if (_roles == null)
                                const Padding(
                                  padding: EdgeInsets.all(16),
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
                                )
                              else ...[
                                if (_roles!.isEmpty)
                                  const Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 18,
                                      vertical: 12,
                                    ),
                                    child: Text(
                                      'Sin roles',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: AppColors.grey,
                                      ),
                                    ),
                                  ),
                                for (final rol in _roles!)
                                  FilaRolUsuario(
                                    usuario: usuario,
                                    rol: rol,
                                    esUnico: _roles!.length == 1,
                                    onRoles: _alCambiarRoles,
                                  ),
                                AccionAsignarRoles(
                                  usuario: usuario,
                                  rolesActuales: _roles!,
                                  onRoles: _alCambiarRoles,
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 16),
                          _Seccion(
                            titulo: 'Acciones',
                            hijos: [
                              AccionEditarUsuario(
                                usuario: usuario,
                                // Los datos mostrados ya no son vigentes: se
                                // vuelve al directorio, que se recarga.
                                onEditado: () =>
                                    Navigator.of(context).pop(true),
                              ),
                              AccionSuspension(
                                usuario: usuario,
                                estado: _estado,
                                onEstadoCambiado: (nuevo) => setState(() {
                                  _estado = nuevo;
                                  _huboCambios = true;
                                }),
                              ),
                            ],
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

// --------------------------------------------------------------- piezas UI

/// Franja primaria: flecha de volver, iniciales, nombre, correo y estado.
class _Cabecera extends StatelessWidget {
  const _Cabecera({
    required this.iniciales,
    required this.nombre,
    required this.correo,
    required this.estado,
    required this.onVolver,
  });

  final String iniciales;
  final String nombre;
  final String correo;
  final String estado;
  final VoidCallback onVolver;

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
                padding: EdgeInsets.fromLTRB(24, arriba + 64, 24, 68),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.white.withValues(alpha: 0.16),
                        border: Border.all(
                          color: AppColors.white.withValues(alpha: 0.30),
                        ),
                      ),
                      child: Text(
                        iniciales,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.4,
                          color: AppColors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      'FICHA DEL USUARIO',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 2.0,
                        color: AppColors.white.withValues(alpha: 0.7),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      nombre,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 28,
                        height: 1.15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.6,
                        color: AppColors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      correo,
                      style: TextStyle(
                        fontSize: 15,
                        color: AppColors.white.withValues(alpha: 0.85),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _Insignia(estado: estado),
                  ],
                ),
              ),
            ),
          ),
          // Flecha fija en la esquina superior izquierda.
          Positioned(
            top: arriba + 8,
            left: 8,
            child: IconButton(
              onPressed: onVolver,
              icon: const Icon(Icons.arrow_back_rounded),
              color: AppColors.white,
              tooltip: 'Volver',
            ),
          ),
        ],
      ),
    );
  }
}

/// Estado del usuario: etiqueta blanca sobre la franja con un punto de color.
class _Insignia extends StatelessWidget {
  const _Insignia({required this.estado});

  final String estado;

  @override
  Widget build(BuildContext context) {
    final (color, etiqueta) = switch (estado.toLowerCase()) {
      'activo' => (AppColors.success, 'Activo'),
      'suspendido' => (AppColors.primaryLight, 'Suspendido'),
      'pendiente' => (AppColors.warning, 'Pendiente de activación'),
      _ => (AppColors.grey, estado),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            etiqueta,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.black,
            ),
          ),
        ],
      ),
    );
  }
}

/// Tarjeta blanca con etiqueta de seccion.
class _Seccion extends StatelessWidget {
  const _Seccion({required this.titulo, required this.hijos});

  final String titulo;
  final List<Widget> hijos;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.only(top: 18, bottom: 6),
      clipBehavior: Clip.antiAlias,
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
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 4),
            child: Text(
              titulo.toUpperCase(),
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.6,
                color: AppColors.grey,
              ),
            ),
          ),
          ...hijos,
        ],
      ),
    );
  }
}

/// Fila etiqueta / valor, con linea fina debajo.
class _Fila extends StatelessWidget {
  const _Fila({required this.titulo, required this.valor, this.ultima = false});

  final String titulo;
  final String valor;

  /// La ultima fila del bloque no lleva linea debajo.
  final bool ultima;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 18),
      padding: const EdgeInsets.symmetric(vertical: 13),
      decoration: ultima
          ? null
          : BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: AppColors.grey.withValues(alpha: 0.12),
                ),
              ),
            ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(
              titulo,
              style: const TextStyle(fontSize: 13.5, color: AppColors.grey),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            flex: 3,
            child: Text(
              valor,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 14,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: AppColors.black,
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
