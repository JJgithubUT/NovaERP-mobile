import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/auth/permisos.dart';
import '../../core/config/app_colors.dart';
import '../../providers/auth_provider.dart';
import 'forms/rol_form.dart';
import 'forms/usuario_form.dart';
import 'widgets/roles_tab.dart';
import 'widgets/usuarios_tab.dart';

/// Modulo de personal: directorio de usuarios (EP01) y catalogo de roles (EP02).
///
/// Las pestanas y los botones de alta salen de los permisos efectivos, no del
/// nombre del rol. Un usuario con `core:roles:leer` pero sin `core:usuarios:leer`
/// ve solo la pestana de roles, y viceversa.
///
/// Este archivo es BASE: ninguna HU necesita editarlo. Cada una vive en su
/// archivo:
///   EP01  HU05 -> forms/usuario_form.dart
///         HU06 -> widgets/usuarios_tab.dart
///         HU07 -> widgets/accion_editar_usuario.dart
///         HU08 -> widgets/accion_suspension.dart
///   EP02  HU10 -> forms/rol_form.dart
///         HU11 -> widgets/roles_tab.dart y widgets/tarjeta_rol.dart
///         HU12 -> widgets/accion_editar_rol.dart
///         HU13 -> widgets/accion_eliminar_rol.dart
class StaffScreen extends StatefulWidget {
  const StaffScreen({super.key});

  @override
  State<StaffScreen> createState() => _StaffScreenState();
}

class _StaffScreenState extends State<StaffScreen> {
  final _usuariosKey = GlobalKey<UsuariosTabState>();
  final _rolesKey = GlobalKey<RolesTabState>();

  Future<void> _altaUsuario() async {
    if (await abrirAltaUsuario(context)) {
      _usuariosKey.currentState?.recargar();
    }
  }

  Future<void> _altaRol() async {
    if (await abrirAltaRol(context)) {
      _rolesKey.currentState?.recargar();
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();

    final pestanas = <_Pestana>[
      if (auth.puede(Permisos.usuariosLeer))
        _Pestana(
          etiqueta: 'Usuarios',
          contenido: UsuariosTab(key: _usuariosKey),
          // El alta solo tiene sentido junto al directorio: crear un usuario y
          // no poder verlo despues seria desconcertante.
          boton: auth.puede(Permisos.usuariosCrear)
              ? _Boton('Nuevo usuario', _altaUsuario)
              : null,
        ),
      if (auth.puede(Permisos.rolesLeer))
        _Pestana(
          etiqueta: 'Roles',
          contenido: RolesTab(key: _rolesKey),
          boton: auth.puede(Permisos.rolesCrear)
              ? _Boton('Nuevo rol', _altaRol)
              : null,
        ),
    ];

    if (pestanas.isEmpty) {
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: AppColors.background,
          body: Column(
            children: [
              const _Cabecera(pestanas: null),
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 420),
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: AppColors.white,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.black.withValues(alpha: 0.06),
                            blurRadius: 24,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: const Text(
                        'Su rol no tiene acceso a la gestión de personal.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.4,
                          color: AppColors.grey,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return DefaultTabController(
      length: pestanas.length,
      child: Builder(
        builder: (contexto) {
          final controlador = DefaultTabController.of(contexto);
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle.light,
            child: Scaffold(
              backgroundColor: AppColors.background,
              body: Column(
                children: [
                  _Cabecera(pestanas: pestanas),
                  Expanded(
                    child: TabBarView(
                      children: [for (final p in pestanas) p.contenido],
                    ),
                  ),
                ],
              ),
              // El boton cambia con la pestana: nuevo usuario o nuevo rol.
              floatingActionButton: AnimatedBuilder(
                animation: controlador,
                builder: (_, _) {
                  final boton = pestanas[controlador.index].boton;
                  if (boton == null) return const SizedBox.shrink();
                  return FloatingActionButton.extended(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    elevation: 3,
                    highlightElevation: 5,
                    extendedPadding: const EdgeInsets.symmetric(horizontal: 22),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    onPressed: boton.alPulsar,
                    label: Text(
                      boton.etiqueta,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Franja primaria con titulo del modulo y, si hay dos pestanas, el selector.
class _Cabecera extends StatelessWidget {
  const _Cabecera({required this.pestanas});

  final List<_Pestana>? pestanas;

  @override
  Widget build(BuildContext context) {
    final arriba = MediaQuery.paddingOf(context).top;
    final conPestanas = pestanas != null && pestanas!.length >= 2;

    return Container(
      width: double.infinity,
      color: AppColors.primary,
      child: Stack(
        children: [
          const Positioned(top: -70, right: -70, child: _Anillo(size: 240)),
          const Positioned(top: -20, right: -20, child: _Anillo(size: 140)),
          Padding(
            padding: EdgeInsets.fromLTRB(24, arriba + 20, 24, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'GESTIÓN DE PERSONAL',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2.0,
                    color: AppColors.white.withValues(alpha: 0.7),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Personal',
                  style: TextStyle(
                    fontSize: 28,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.6,
                    color: AppColors.white,
                  ),
                ),
                if (conPestanas) ...[
                  const SizedBox(height: 20),
                  _SelectorPestanas(pestanas: pestanas!),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Selector tipo segmentos: pestana activa en blanco con texto guinda.
class _SelectorPestanas extends StatelessWidget {
  const _SelectorPestanas({required this.pestanas});

  final List<_Pestana> pestanas;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.white.withValues(alpha: 0.20)),
      ),
      child: TabBar(
        dividerColor: Colors.transparent,
        indicatorSize: TabBarIndicatorSize.tab,
        indicator: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(9),
        ),
        labelColor: AppColors.primary,
        unselectedLabelColor: AppColors.white.withValues(alpha: 0.85),
        labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        unselectedLabelStyle: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        overlayColor: WidgetStatePropertyAll(
          AppColors.white.withValues(alpha: 0.06),
        ),
        splashBorderRadius: BorderRadius.circular(9),
        tabs: [for (final p in pestanas) Tab(height: 36, text: p.etiqueta)],
      ),
    );
  }
}

class _Pestana {
  const _Pestana({required this.etiqueta, required this.contenido, this.boton});

  final String etiqueta;
  final Widget contenido;
  final _Boton? boton;
}

class _Boton {
  const _Boton(this.etiqueta, this.alPulsar);

  final String etiqueta;
  final VoidCallback alPulsar;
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
