import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/auth/permisos.dart';
import '../../core/config/app_colors.dart';
import '../../providers/auth_provider.dart';
import 'widgets/actividad_tab.dart';
import 'widgets/alertas_tab.dart';
import 'widgets/valuacion_tab.dart';

/// Modulo de reportes y notificaciones (EP05): actividad de usuarios y alertas
/// de seguridad.
///
/// Las pestanas salen de los permisos efectivos, no del nombre del rol:
///   Actividad -> `core:reportes:leer`
///   Alertas   -> `core:bitacora:leer`
///   Valuacion -> `inventario:valuacion:leer` (HU68, de inventario)
/// La bitacora de auditoria vive en su propio modulo (screens/audit).
///
/// Este archivo es BASE: ninguna HU de EP05 necesita editarlo. Cada una vive en
/// su archivo:
///   HU23 -> widgets/actividad_tab.dart (reporte, filtros y exportacion)
///   HU24 -> screens/audit/widgets/accion_exportar_bitacora.dart
///   HU25 -> widgets/alertas_tab.dart (alertas de seguridad)
///   HU68 -> widgets/valuacion_tab.dart (valuacion del inventario, EP06)
class ReportesScreen extends StatelessWidget {
  const ReportesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();

    final pestanas = <_Pestana>[
      if (auth.puede(Permisos.reportesLeer))
        const _Pestana('Actividad', ActividadTab()),
      if (auth.puede(Permisos.bitacoraLeer))
        const _Pestana('Alertas', AlertasTab()),
      if (auth.puede(Permisos.valuacionLeer))
        const _Pestana('Valuación', ValuacionTab()),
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
                        'Su rol no tiene acceso a los reportes.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.4,
                          color: AppColors.textSecondary,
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
      child: AnnotatedRegion<SystemUiOverlayStyle>(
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
        ),
      ),
    );
  }
}

/// Franja primaria con titulo del modulo y, si hay dos o mas pestanas, el
/// selector de pestanas.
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
                  'REPORTES Y NOTIFICACIONES',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2.0,
                    color: AppColors.white.withValues(alpha: 0.7),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Reportes',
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
  const _Pestana(this.etiqueta, this.contenido);

  final String etiqueta;
  final Widget contenido;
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
