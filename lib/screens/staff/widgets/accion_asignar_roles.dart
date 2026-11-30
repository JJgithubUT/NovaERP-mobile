import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/auth/permisos.dart';
import '../../../core/config/app_colors.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/widgets/accion_tile.dart';
import '../../../models/personal.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/personal_service.dart';

/// HU14 - Vincular roles a un usuario. Fila de accion de la seccion "Roles" de
/// la ficha del usuario (screens/staff/detalle_usuario.dart).
///
/// Solo se muestra con el permiso `core:asignaciones:crear`. Abre un selector
/// con los roles ACTIVOS del tenant que el usuario todavia no tiene; se pueden
/// elegir varios. Los privilegios del usuario son la union de los permisos de
/// todos sus roles (lo resuelve el backend).
///
/// El backend rechaza roles inactivos o de otro tenant, y el conjunto que
/// mezcla el rol Auditor con permisos de creacion, edicion o eliminacion; su
/// mensaje se muestra tal cual. Error general: "No fue posible asignar los roles
/// al usuario."
class AccionAsignarRoles extends StatefulWidget {
  const AccionAsignarRoles({
    super.key,
    required this.usuario,
    required this.rolesActuales,
    required this.onRoles,
  });

  final UsuarioDirectorio usuario;

  /// Roles que el usuario tiene ahora.
  final List<RolAsignado> rolesActuales;

  /// Se llama con la lista resultante tras asignar.
  final ValueChanged<List<RolAsignado>> onRoles;

  @override
  State<AccionAsignarRoles> createState() => _AccionAsignarRolesState();
}

class _AccionAsignarRolesState extends State<AccionAsignarRoles> {
  static const _errorGeneral = 'No fue posible asignar los roles al usuario.';

  final _servicio = PersonalService();
  bool _ocupado = false;

  void _avisar(String mensaje, {bool exito = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        backgroundColor: exito ? AppColors.success : AppColors.primary,
        content: Text(mensaje, style: const TextStyle(color: Colors.white)),
      ),
    );
  }

  Future<void> _asignar() async {
    final auth = context.read<AuthProvider>();
    setState(() => _ocupado = true);
    try {
      // CU1: el selector solo lista roles activos del tenant.
      final activos = await _servicio.rolesActivos();
      if (!mounted) return;
      final yaTiene = widget.rolesActuales.map((r) => r.id).toSet();
      final disponibles = activos
          .where((r) => !yaTiene.contains(r.id))
          .toList();

      if (disponibles.isEmpty) {
        _avisar('El usuario ya tiene todos los roles activos disponibles.');
        return;
      }

      final elegidos = await showModalBottomSheet<Set<String>>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => _HojaRoles(disponibles: disponibles),
      );
      if (elegidos == null || elegidos.isEmpty || !mounted) return;

      final resultantes = await _servicio.asignarRoles(
        widget.usuario.id,
        elegidos.toList(),
      );
      if (!mounted) return;
      if (auth.contexto?.usuario.id == widget.usuario.id) {
        await auth.recargarPerfil();
      }
      if (!mounted) return;
      _avisar(
        elegidos.length == 1
            ? 'Rol asignado correctamente.'
            : 'Roles asignados correctamente.',
        exito: true,
      );
      widget.onRoles(resultantes);
    } on ApiException catch (e) {
      if (!mounted) return;
      // Reglas de negocio (rol inactivo, Auditor con permisos de mutacion) y
      // permisos traen un mensaje especifico; el resto usa el texto general.
      _avisar(
        e.esReglaDeNegocio || e.esPermisoDenegado ? e.mensaje : _errorGeneral,
      );
    } catch (_) {
      if (!mounted) return;
      _avisar(_errorGeneral);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (!auth.puede(Permisos.asignacionesCrear)) {
      return const SizedBox.shrink();
    }

    return AccionTile(
      icono: Icons.person_add_alt_outlined,
      etiqueta: 'Asignar roles',
      detalle: 'Suma los permisos de los roles elegidos',
      deshabilitado: _ocupado,
      onTap: _asignar,
    );
  }
}

/// Hoja inferior con los roles asignables y casillas para elegir varios.
class _HojaRoles extends StatefulWidget {
  const _HojaRoles({required this.disponibles});

  final List<Rol> disponibles;

  @override
  State<_HojaRoles> createState() => _HojaRolesState();
}

class _HojaRolesState extends State<_HojaRoles> {
  final _elegidos = <String>{};

  static String _resumen(Rol rol) => rol.accesoTotal
      ? 'Acceso total'
      : '${rol.totalPermisos == 1 ? '1 permiso' : '${rol.totalPermisos} permisos'} · '
            '${rol.usuariosAsignados == 1 ? '1 usuario' : '${rol.usuariosAsignados} usuarios'}';

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.75,
      ),
      decoration: const BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.grey.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'FICHA DEL USUARIO',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.6,
                      color: AppColors.grey,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Asignar roles',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                      color: AppColors.black,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Solo se muestran los roles activos que el usuario aún no '
                    'tiene.',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: AppColors.grey,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Divider(
                    height: 1,
                    color: AppColors.grey.withValues(alpha: 0.15),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(22, 14, 22, 4),
                children: [
                  for (final rol in widget.disponibles)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _OpcionRol(
                        nombre: rol.nombre,
                        resumen: _resumen(rol),
                        elegido: _elegidos.contains(rol.id),
                        onTap: () => setState(() {
                          _elegidos.contains(rol.id)
                              ? _elegidos.remove(rol.id)
                              : _elegidos.add(rol.id);
                        }),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 10, 22, 18),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.primary,
                        minimumSize: const Size.fromHeight(50),
                        side: BorderSide(
                          color: AppColors.primary.withValues(alpha: 0.35),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      child: const Text('Cancelar'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _elegidos.isEmpty
                          ? null
                          : () => Navigator.of(context).pop(_elegidos),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: AppColors.primary.withValues(
                          alpha: 0.4,
                        ),
                        disabledForegroundColor: Colors.white,
                        elevation: 0,
                        minimumSize: const Size.fromHeight(50),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: Text(
                        _elegidos.isEmpty
                            ? 'Asignar'
                            : 'Asignar (${_elegidos.length})',
                      ),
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

/// Rol elegible: recuadro con borde fino; elegido con borde guinda, fondo
/// tenue y casilla marcada.
class _OpcionRol extends StatelessWidget {
  const _OpcionRol({
    required this.nombre,
    required this.resumen,
    required this.elegido,
    required this.onTap,
  });

  final String nombre;
  final String resumen;
  final bool elegido;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radio = BorderRadius.circular(12);

    return Material(
      color: elegido
          ? AppColors.primary.withValues(alpha: 0.05)
          : AppColors.white,
      borderRadius: radio,
      child: InkWell(
        onTap: onTap,
        borderRadius: radio,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          decoration: BoxDecoration(
            borderRadius: radio,
            border: Border.all(
              color: elegido
                  ? AppColors.primary
                  : AppColors.grey.withValues(alpha: 0.25),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      nombre,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.black,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      resumen,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.grey,
                      ),
                    ),
                  ],
                ),
              ),
              Checkbox(
                value: elegido,
                onChanged: (_) => onTap(),
                activeColor: AppColors.primary,
                side: BorderSide(
                  color: AppColors.grey.withValues(alpha: 0.6),
                  width: 1.5,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
