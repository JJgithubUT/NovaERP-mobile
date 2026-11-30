/// HU19 - Consulta y revocacion de sesiones activas.
///
/// Muestra solo las sesiones del propio usuario. Permite cerrar una sesion
/// remota o todas las demas. La sesion actual aparece marcada y no se puede
/// revocar desde aqui (para eso esta "Cerrar sesion" del perfil). Si el backend
/// responde 401, ApiClient limpia la sesion y AuthGate vuelve al login.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/config/app_colors.dart';
import '../../core/network/api_exception.dart';
import '../../models/sesion.dart';
import '../../services/sesiones_service.dart';

class SessionsScreen extends StatefulWidget {
  const SessionsScreen({super.key});

  @override
  State<SessionsScreen> createState() => _SessionsScreenState();
}

class _SessionsScreenState extends State<SessionsScreen> {
  final _service = SesionesService();

  List<Sesion> _sesiones = const [];
  bool _cargando = true;
  bool _trabajando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final sesiones = await _service.listar();
      if (!mounted) return;
      setState(() {
        _sesiones = sesiones;
        _cargando = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.mensaje;
        _cargando = false;
      });
    }
  }

  Future<bool> _confirmar(String titulo, String mensaje) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          titulo,
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
            color: AppColors.black,
          ),
        ),
        content: Text(
          mensaje,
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
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  void _aviso(String texto) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        content: Text(texto),
      ),
    );
  }

  Future<void> _revocar(Sesion sesion) async {
    final ok = await _confirmar(
      'Cerrar sesión',
      'Se cerrará la sesión en "${sesion.tipo.etiqueta}". Quien la use tendrá '
          'que iniciar sesión de nuevo.',
    );
    if (!ok || !mounted) return;

    setState(() => _trabajando = true);
    try {
      await _service.revocar(sesion.jti);
      if (!mounted) return;
      _aviso('Sesión cerrada.');
    } on ApiException catch (e) {
      if (!mounted) return;
      _aviso(e.mensaje);
    }
    if (!mounted) return;
    setState(() => _trabajando = false);
    await _cargar();
  }

  Future<void> _cerrarOtras() async {
    final ok = await _confirmar(
      'Cerrar las demás sesiones',
      'Se cerrarán todas las sesiones excepto la de este dispositivo.',
    );
    if (!ok || !mounted) return;

    setState(() => _trabajando = true);
    try {
      final n = await _service.cerrarOtras();
      if (!mounted) return;
      _aviso(n == 0 ? 'No había otras sesiones.' : 'Sesiones cerradas: $n.');
    } on ApiException catch (e) {
      if (!mounted) return;
      _aviso(e.mensaje);
    }
    if (!mounted) return;
    setState(() => _trabajando = false);
    await _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final hayOtras = _sesiones.any((s) => !s.actual);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: Column(
          children: [
            _Cabecera(
              total: _cargando || _error != null ? null : _sesiones.length,
              onVolver: () => Navigator.of(context).maybePop(),
            ),
            Expanded(child: _cuerpo(hayOtras)),
          ],
        ),
      ),
    );
  }

  Widget _cuerpo(bool hayOtras) {
    if (_cargando) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      );
    }
    if (_error != null) {
      return _Estado(
        mensaje: _error!,
        accion: OutlinedButton(
          onPressed: _cargar,
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.primary,
            side: BorderSide(color: AppColors.primary.withValues(alpha: 0.35)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: const Text('Reintentar'),
        ),
      );
    }
    if (_sesiones.isEmpty) {
      return const _Estado(mensaje: 'No hay sesiones activas.');
    }

    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: _cargar,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final sesion in _sesiones)
                    _TarjetaSesion(
                      sesion: sesion,
                      deshabilitado: _trabajando,
                      onCerrar: () => _revocar(sesion),
                    ),
                  if (hayOtras) ...[
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: _trabajando ? null : _cerrarOtras,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.primaryLight,
                        backgroundColor: AppColors.white,
                        minimumSize: const Size.fromHeight(50),
                        side: BorderSide(
                          color: AppColors.primaryLight.withValues(alpha: 0.35),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: const Text('Cerrar todas las demás sesiones'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Franja primaria con flecha de volver, etiqueta y titulo.
class _Cabecera extends StatelessWidget {
  const _Cabecera({required this.total, required this.onVolver});

  /// Numero de sesiones; null mientras carga o si hubo error.
  final int? total;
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
          Padding(
            padding: EdgeInsets.fromLTRB(24, arriba + 64, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'SEGURIDAD DE LA CUENTA',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2.0,
                    color: AppColors.white.withValues(alpha: 0.7),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Sesiones activas',
                  style: TextStyle(
                    fontSize: 28,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.6,
                    color: AppColors.white,
                  ),
                ),
                if (total != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    total == 1
                        ? '1 sesión abierta'
                        : '$total sesiones abiertas',
                    style: TextStyle(
                      fontSize: 15,
                      color: AppColors.white.withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ],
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

/// Mensaje de estado (error o vacio) dentro de una tarjeta.
class _Estado extends StatelessWidget {
  const _Estado({required this.mensaje, this.accion});

  final String mensaje;
  final Widget? accion;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: AppColors.black.withValues(alpha: 0.05),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                mensaje,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: AppColors.grey,
                ),
              ),
              if (accion != null) ...[const SizedBox(height: 14), accion!],
            ],
          ),
        ),
      ),
    );
  }
}

class _TarjetaSesion extends StatelessWidget {
  const _TarjetaSesion({
    required this.sesion,
    required this.deshabilitado,
    required this.onCerrar,
  });

  final Sesion sesion;
  final bool deshabilitado;
  final VoidCallback onCerrar;

  static String _fecha(DateTime? f) {
    if (f == null) return '—';
    final l = f.toLocal();
    String dos(int n) => n.toString().padLeft(2, '0');
    return '${dos(l.day)}/${dos(l.month)}/${l.year} ${dos(l.hour)}:${dos(l.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: AppColors.black.withValues(alpha: 0.05),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // La sesion actual se distingue con una franja guinda.
            Container(
              width: 4,
              color: sesion.actual ? AppColors.primary : Colors.transparent,
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 16, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            sesion.tipo.etiqueta,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.1,
                              color: AppColors.black,
                            ),
                          ),
                        ),
                        if (sesion.actual) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'ESTE DISPOSITIVO',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 12),
                    _Dato(
                      'IP',
                      sesion.ipOrigen.isEmpty ? '—' : sesion.ipOrigen,
                    ),
                    _Dato('Iniciada', _fecha(sesion.iniciadaEn)),
                    _Dato('Expira', _fecha(sesion.expiraEn)),
                    if (!sesion.actual) ...[
                      const SizedBox(height: 8),
                      Divider(
                        height: 1,
                        color: AppColors.grey.withValues(alpha: 0.15),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: deshabilitado ? null : onCerrar,
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.primaryLight,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 10,
                            ),
                            textStyle: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          child: const Text('Cerrar esta sesión'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Fila etiqueta / valor dentro de la tarjeta de sesion.
class _Dato extends StatelessWidget {
  const _Dato(this.etiqueta, this.valor);

  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Text(
              etiqueta,
              style: const TextStyle(fontSize: 12.5, color: AppColors.grey),
            ),
          ),
          Expanded(
            child: Text(
              valor,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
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
