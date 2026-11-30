import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/config/app_colors.dart';
import '../../core/routes/app_routes.dart';
import '../../providers/auth_provider.dart';

/// Perfil de la sesion en curso, con los datos reales de `/api/core/me/`.
///
/// No navega al cerrar sesion: al limpiarse el estado, AuthGate devuelve
/// automaticamente a la pantalla de login.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  Future<void> _recargar(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await context.read<AuthProvider>().recargarPerfil();
    if (!ok) {
      messenger.showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('No fue posible recuperar la información del perfil.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final contexto = auth.contexto;
    final usuario = contexto?.usuario;
    final mfaActivo = usuario?.mfaEnrolado ?? false;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SingleChildScrollView(
          child: Column(
            children: [
              _Cabecera(
                iniciales: usuario?.iniciales ?? '?',
                nombre: usuario?.nombreCompleto ?? 'Nombre no disponible',
                rol: contexto?.rolPrincipal ?? 'Sin rol',
                puedeVolver: Navigator.of(context).canPop(),
                onRecargar: () => _recargar(context),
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
                          _Tarjeta(
                            titulo: 'INFORMACIÓN DE LA CUENTA',
                            children: [
                              _Dato('Correo', usuario?.correo ?? '—'),
                              _Dato(
                                'Empresa',
                                contexto?.tenant.razonSocial ?? '—',
                              ),
                              _Dato('Estado', usuario?.estado ?? '—'),
                              _Dato(
                                'Roles',
                                (contexto?.roles.isEmpty ?? true)
                                    ? 'Sin roles'
                                    : contexto!.roles.join(', '),
                              ),
                              _Dato(
                                'Último acceso',
                                _formatearFecha(usuario?.ultimoAcceso),
                              ),
                            ],
                          ),
                          const SizedBox(height: 20),
                          _Tarjeta(
                            titulo: 'SEGURIDAD',
                            children: [
                              _Dato(
                                'Verificación en dos pasos',
                                mfaActivo ? 'Activa' : 'Pendiente',
                                colorValor: mfaActivo
                                    ? AppColors.black
                                    : AppColors.warning,
                              ),
                              _Enlace(
                                'Sesiones activas',
                                onTap: () => Navigator.of(
                                  context,
                                ).pushNamed(AppRoutes.sesiones),
                              ),
                            ],
                          ),

                          // Los permisos son largos; se muestran plegados para
                          // quien necesite comprobar por que ve (o no ve) una
                          // seccion.
                          if (contexto != null &&
                              contexto.permisos.isNotEmpty) ...[
                            const SizedBox(height: 20),
                            _Tarjeta(
                              titulo: 'PERMISOS',
                              children: [
                                _Permisos(
                                  permisos: contexto.permisos.toList()..sort(),
                                ),
                              ],
                            ),
                          ],

                          const SizedBox(height: 20),
                          _BotonCerrarSesion(cargando: auth.cargando),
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

  static String _formatearFecha(DateTime? fecha) {
    if (fecha == null) return 'Primer acceso';
    final local = fecha.toLocal();
    String dos(int n) => n.toString().padLeft(2, '0');
    return '${dos(local.day)}/${dos(local.month)}/${local.year} '
        '${dos(local.hour)}:${dos(local.minute)}';
  }
}

/// Franja primaria: acciones, avatar, nombre y rol.
class _Cabecera extends StatelessWidget {
  const _Cabecera({
    required this.iniciales,
    required this.nombre,
    required this.rol,
    required this.puedeVolver,
    required this.onRecargar,
  });

  final String iniciales;
  final String nombre;
  final String rol;
  final bool puedeVolver;
  final VoidCallback onRecargar;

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
                padding: EdgeInsets.fromLTRB(12, arriba + 8, 12, 68),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (puedeVolver)
                          IconButton(
                            onPressed: () => Navigator.of(context).maybePop(),
                            icon: const Icon(Icons.arrow_back_rounded),
                            color: AppColors.white,
                            tooltip: 'Volver',
                          ),
                        const Spacer(),
                        IconButton(
                          onPressed: onRecargar,
                          icon: const Icon(Icons.refresh_rounded),
                          color: AppColors.white,
                          tooltip: 'Actualizar',
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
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
                          const SizedBox(height: 24),
                          Text(
                            'MI PERFIL',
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
                          const SizedBox(height: 8),
                          Text(
                            rol,
                            style: TextStyle(
                              fontSize: 15,
                              color: AppColors.white.withValues(alpha: 0.85),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tarjeta blanca con etiqueta de seccion y filas separadas por lineas finas.
class _Tarjeta extends StatelessWidget {
  const _Tarjeta({required this.titulo, required this.children});

  final String titulo;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final linea = Divider(
      height: 1,
      indent: 18,
      endIndent: 18,
      color: AppColors.grey.withValues(alpha: 0.15),
    );

    return Container(
      padding: const EdgeInsets.only(top: 18, bottom: 6),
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
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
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
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) linea,
            children[i],
          ],
        ],
      ),
    );
  }
}

/// Fila etiqueta / valor.
class _Dato extends StatelessWidget {
  const _Dato(this.etiqueta, this.valor, {this.colorValor = AppColors.black});

  final String etiqueta;
  final String valor;
  final Color colorValor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(
              etiqueta,
              style: const TextStyle(fontSize: 13.5, color: AppColors.grey),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            flex: 3,
            child: Text(
              valor,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 14,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: colorValor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Fila que abre otra pantalla.
class _Enlace extends StatelessWidget {
  const _Enlace(this.texto, {required this.onTap});

  final String texto;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
        child: Row(
          children: [
            Expanded(
              child: Text(
                texto,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.black,
                ),
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              size: 22,
              color: AppColors.grey,
            ),
          ],
        ),
      ),
    );
  }
}

class _Permisos extends StatelessWidget {
  const _Permisos({required this.permisos});

  final List<String> permisos;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.fromLTRB(18, 0, 14, 0),
        iconColor: AppColors.primary,
        collapsedIconColor: AppColors.grey,
        title: Row(
          children: [
            const Expanded(
              child: Text(
                'Permisos vigentes',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.black,
                ),
              ),
            ),
            Text(
              '${permisos.length}',
              style: const TextStyle(fontSize: 14, color: AppColors.grey),
            ),
          ],
        ),
        childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final codigo in permisos)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: AppColors.grey.withValues(alpha: 0.18),
                    ),
                  ),
                  child: Text(
                    codigo,
                    style: const TextStyle(
                      fontSize: 11,
                      fontFamily: 'monospace',
                      color: AppColors.black,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BotonCerrarSesion extends StatelessWidget {
  const _BotonCerrarSesion({required this.cargando});

  final bool cargando;

  /// Pide confirmacion y cierra la sesion. El provider cierra en el
  /// dispositivo aunque el servidor no responda, asi que no hay error que mostrar.
  Future<void> _confirmar(BuildContext context) async {
    final auth = context.read<AuthProvider>();
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Cerrar sesión',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
            color: AppColors.black,
          ),
        ),
        content: const Text(
          '¿Seguro que deseas cerrar tu sesión?',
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
            child: const Text('Cerrar sesión'),
          ),
        ],
      ),
    );
    if (confirmado != true) return;
    await auth.cerrarSesion();
    // Sin navegacion: AuthGate reacciona al cambio de estado.
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.white,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: cargando ? null : () => _confirmar(context),
        splashColor: AppColors.primaryLight.withValues(alpha: 0.06),
        child: Container(
          height: 54,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: AppColors.primaryLight.withValues(alpha: 0.25),
            ),
          ),
          child: cargando
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.primaryLight,
                  ),
                )
              : const Text(
                  'Cerrar sesión',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryLight,
                  ),
                ),
        ),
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
