import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/auth/permisos.dart';
import '../../core/config/app_colors.dart';
import '../../providers/auth_provider.dart';
import '../audit/auditoria_screen.dart';
import '../inventory/inventario_screen.dart';
import '../profile/profile_screen.dart';
import '../reports/reportes_screen.dart';
import '../staff/staff_screen.dart';

/// Contenedor principal tras el login: panel de inicio y perfil.
///
/// Los modulos de negocio (inventario, reportes, personal) se agregan en
/// sprints posteriores; sus secciones se derivan de los permisos efectivos de
/// `/api/core/me/` (ver `AuthProvider.veInventario` y similares), no del
/// nombre del rol.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _indice = 0;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();

    // Las secciones salen de los permisos efectivos, no del nombre del rol.
    final secciones = <_Seccion>[
      const _Seccion(
        etiqueta: 'Inicio',
        icono: Icons.home_outlined,
        iconoActivo: Icons.home_rounded,
        pantalla: _PanelInicio(),
      ),
      if (auth.veInventario)
        const _Seccion(
          etiqueta: 'Inventario',
          icono: Icons.inventory_2_outlined,
          iconoActivo: Icons.inventory_2,
          pantalla: InventarioScreen(),
        ),
      if (auth.vePersonal)
        const _Seccion(
          etiqueta: 'Personal',
          icono: Icons.people_alt_outlined,
          iconoActivo: Icons.people_alt_rounded,
          pantalla: StaffScreen(),
        ),
      if (auth.puede(Permisos.bitacoraLeer))
        const _Seccion(
          etiqueta: 'Auditoría',
          icono: Icons.fact_check_outlined,
          iconoActivo: Icons.fact_check_rounded,
          pantalla: AuditoriaScreen(),
        ),
      if (auth.veReportes)
        const _Seccion(
          etiqueta: 'Reportes',
          icono: Icons.bar_chart_outlined,
          iconoActivo: Icons.bar_chart_rounded,
          pantalla: ReportesScreen(),
        ),
      const _Seccion(
        etiqueta: 'Perfil',
        icono: Icons.account_circle_outlined,
        iconoActivo: Icons.account_circle_rounded,
        pantalla: ProfileScreen(),
      ),
    ];

    // Si los permisos cambian y desaparece una seccion, el indice no se sale.
    final indice = _indice < secciones.length ? _indice : 0;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: IndexedStack(
        index: indice,
        children: [for (final s in secciones) s.pantalla],
      ),
      bottomNavigationBar: _BarraNavegacion(
        indice: indice,
        secciones: secciones,
        onTap: (i) => setState(() => _indice = i),
      ),
    );
  }
}

class _Seccion {
  const _Seccion({
    required this.etiqueta,
    required this.icono,
    required this.iconoActivo,
    required this.pantalla,
  });

  final String etiqueta;
  final IconData icono;
  final IconData iconoActivo;
  final Widget pantalla;
}

/// Barra inferior plana: la seccion activa se marca con una linea superior
/// del color primario, icono y texto en primario.
class _BarraNavegacion extends StatelessWidget {
  const _BarraNavegacion({
    required this.indice,
    required this.secciones,
    required this.onTap,
  });

  final int indice;
  final List<_Seccion> secciones;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        border: Border(
          top: BorderSide(color: AppColors.grey.withValues(alpha: 0.15)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 62,
          child: Row(
            children: [
              for (var i = 0; i < secciones.length; i++)
                Expanded(
                  child: _ItemNavegacion(
                    seccion: secciones[i],
                    activo: i == indice,
                    onTap: () => onTap(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ItemNavegacion extends StatelessWidget {
  const _ItemNavegacion({
    required this.seccion,
    required this.activo,
    required this.onTap,
  });

  final _Seccion seccion;
  final bool activo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Gris de texto (contraste 5.3:1) y no el gris de iconos (2.2:1).
    final color = activo ? AppColors.primary : AppColors.textSecondary;

    return InkWell(
      onTap: onTap,
      child: Column(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            height: 3,
            width: activo ? 28 : 0,
            decoration: const BoxDecoration(
              color: AppColors.primary,
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(3)),
            ),
          ),
          const Spacer(),
          Icon(
            activo ? seccion.iconoActivo : seccion.icono,
            size: 22,
            color: color,
          ),
          const SizedBox(height: 4),
          Text(
            seccion.etiqueta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              letterSpacing: 0.2,
              fontWeight: activo ? FontWeight.w700 : FontWeight.w500,
              color: color,
            ),
          ),
          const Spacer(),
        ],
      ),
    );
  }
}

class _PanelInicio extends StatelessWidget {
  const _PanelInicio();

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final nombre = auth.usuario?.nombreCompleto ?? '';
    final empresa = auth.contexto?.tenant.razonSocial ?? '';

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SingleChildScrollView(
          child: Column(
            children: [
              _Cabecera(nombre: nombre),
              Transform.translate(
                offset: const Offset(0, -36),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: _TarjetaEmpresa(empresa: empresa),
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

/// Franja superior primaria con marca, avatar, fecha y saludo.
class _Cabecera extends StatelessWidget {
  const _Cabecera({required this.nombre});

  final String nombre;

  static const _meses = [
    'enero',
    'febrero',
    'marzo',
    'abril',
    'mayo',
    'junio',
    'julio',
    'agosto',
    'septiembre',
    'octubre',
    'noviembre',
    'diciembre',
  ];
  static const _dias = [
    'lunes',
    'martes',
    'miércoles',
    'jueves',
    'viernes',
    'sábado',
    'domingo',
  ];

  String get _fechaHoy {
    final hoy = DateTime.now();
    return '${_dias[hoy.weekday - 1]}, ${hoy.day} de ${_meses[hoy.month - 1]}'
        .toUpperCase();
  }

  String get _saludo {
    final hora = DateTime.now().hour;
    if (hora < 12) return 'Buenos días';
    if (hora < 19) return 'Buenas tardes';
    return 'Buenas noches';
  }

  String get _iniciales {
    final partes = nombre
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (partes.isEmpty) return '';
    if (partes.length == 1) return partes.first[0].toUpperCase();
    return (partes.first[0] + partes[1][0]).toUpperCase();
  }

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
                padding: EdgeInsets.fromLTRB(24, arriba + 16, 24, 68),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text(
                          'NovaERP',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                            color: AppColors.white,
                          ),
                        ),
                        const Spacer(),
                        Container(
                          width: 38,
                          height: 38,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppColors.white.withValues(alpha: 0.16),
                            border: Border.all(
                              color: AppColors.white.withValues(alpha: 0.30),
                            ),
                          ),
                          child: _iniciales.isEmpty
                              ? const Icon(
                                  Icons.person_outline_rounded,
                                  size: 20,
                                  color: AppColors.white,
                                )
                              : Text(
                                  _iniciales,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.4,
                                    color: AppColors.white,
                                  ),
                                ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 36),
                    Text(
                      _fechaHoy,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 2.0,
                        color: AppColors.white.withValues(alpha: 0.7),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _saludo,
                      style: TextStyle(
                        fontSize: 15,
                        color: AppColors.white.withValues(alpha: 0.85),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      nombre.isEmpty ? 'Bienvenido' : nombre,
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

/// Tarjeta con la empresa (tenant) activa, montada sobre la cabecera.
class _TarjetaEmpresa extends StatelessWidget {
  const _TarjetaEmpresa({required this.empresa});

  final String empresa;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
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
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.apartment_rounded,
              color: AppColors.primary,
              size: 22,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'EMPRESA ACTIVA',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.6,
                    color: AppColors.grey,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  empresa.isEmpty ? '—' : empresa,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: AppColors.black,
                  ),
                ),
              ],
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
