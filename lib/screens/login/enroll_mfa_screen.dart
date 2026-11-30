import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/config/app_colors.dart';
import '../../core/widgets/custom_button.dart';
import '../../providers/auth_provider.dart';

/// Enrolamiento del segundo factor (primer acceso, o tras un reset de MFA).
///
/// El backend entrega el secreto y el otpauth_uri UNA SOLA VEZ, junto con el
/// reto de la fase 1. Si el usuario sale de aqui sin guardarlo, necesitara que
/// un administrador le resetee el MFA: de ahi el aviso y que no haya forma de
/// avanzar sin confirmar explicitamente.
class EnrollMfaScreen extends StatelessWidget {
  const EnrollMfaScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final reto = auth.reto;

    // Defensa por si se llega aqui sin reto (por ejemplo, tras un hot reload).
    if (reto == null) {
      return const Scaffold(
        backgroundColor: AppColors.background,
        body: Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
      );
    }

    final secreto = reto.secreto ?? '';
    final uri = reto.otpauthUri ?? '';

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SingleChildScrollView(
          child: Column(
            children: [
              _Cabecera(
                onVolver: () => context.read<AuthProvider>().cancelarReto(),
              ),
              Transform.translate(
                offset: const Offset(0, -44),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _Tarjeta(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const Text(
                                  'Vincule su autenticador',
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.3,
                                    color: AppColors.black,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                const Text(
                                  'Use Google Authenticator, Microsoft '
                                  'Authenticator o similar.',
                                  style: TextStyle(
                                    fontSize: 13,
                                    height: 1.4,
                                    color: AppColors.grey,
                                  ),
                                ),
                                const SizedBox(height: 20),
                                Divider(
                                  height: 1,
                                  color: AppColors.grey.withValues(alpha: 0.15),
                                ),
                                const SizedBox(height: 22),
                                if (uri.isNotEmpty) ...[
                                  const _Paso(
                                    numero: 1,
                                    titulo: 'Escanee el código QR',
                                    detalle:
                                        'Desde la app de autenticación de '
                                        'otro dispositivo.',
                                  ),
                                  const SizedBox(height: 16),
                                  _MarcoQr(uri: uri),
                                  const SizedBox(height: 22),
                                  const _SeparadorO(),
                                  const SizedBox(height: 22),
                                ],
                                _Paso(
                                  numero: uri.isNotEmpty ? 2 : 1,
                                  titulo: 'Copie la clave de configuración',
                                  detalle:
                                      'Si usa esta app en el mismo '
                                      'teléfono, péguela en su autenticador.',
                                ),
                                const SizedBox(height: 14),
                                _ClaveCopiable(secreto: secreto),
                                const SizedBox(height: 22),
                                const _AvisoUnaVez(),
                                const SizedBox(height: 24),
                                CustomButton(
                                  text: 'Ya lo guardé, continuar',
                                  onPressed: () => context
                                      .read<AuthProvider>()
                                      .confirmarEnrolamiento(),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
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

/// Franja primaria con boton de volver, icono y titulo del paso.
class _Cabecera extends StatelessWidget {
  const _Cabecera({required this.onVolver});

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
              constraints: const BoxConstraints(maxWidth: 460),
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, arriba + 8, 28, 84),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    IconButton(
                      onPressed: onVolver,
                      icon: const Icon(Icons.arrow_back_rounded),
                      color: AppColors.white,
                      tooltip: 'Volver',
                    ),
                    const SizedBox(height: 16),
                    Padding(
                      padding: const EdgeInsets.only(left: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.white.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: AppColors.white.withValues(alpha: 0.30),
                              ),
                            ),
                            child: const Icon(
                              Icons.qr_code_2_rounded,
                              color: AppColors.white,
                              size: 26,
                            ),
                          ),
                          const SizedBox(height: 24),
                          Text(
                            'CONFIGURACIÓN INICIAL',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 2.2,
                              color: AppColors.white.withValues(alpha: 0.7),
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Configure su\nsegundo factor',
                            style: TextStyle(
                              fontSize: 30,
                              height: 1.12,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.8,
                              color: AppColors.white,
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

/// Numero en circulo + titulo + detalle de un paso.
class _Paso extends StatelessWidget {
  const _Paso({
    required this.numero,
    required this.titulo,
    required this.detalle,
  });

  final int numero;
  final String titulo;
  final String detalle;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: AppColors.primary,
            shape: BoxShape.circle,
          ),
          child: Text(
            '$numero',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.white,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                titulo,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                  color: AppColors.black,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                detalle,
                style: const TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: AppColors.grey,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MarcoQr extends StatelessWidget {
  const _MarcoQr({required this.uri});

  final String uri;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.grey.withValues(alpha: 0.20)),
        ),
        // Fondo blanco fijo y sin color de marca: un QR con poco
        // contraste o tenido no siempre lo lee la camara.
        child: QrImageView(
          data: uri,
          size: 200,
          backgroundColor: Colors.white,
          eyeStyle: const QrEyeStyle(
            eyeShape: QrEyeShape.square,
            color: Colors.black,
          ),
          dataModuleStyle: const QrDataModuleStyle(
            dataModuleShape: QrDataModuleShape.square,
            color: Colors.black,
          ),
        ),
      ),
    );
  }
}

class _SeparadorO extends StatelessWidget {
  const _SeparadorO();

  @override
  Widget build(BuildContext context) {
    final linea = Expanded(
      child: Divider(height: 1, color: AppColors.grey.withValues(alpha: 0.15)),
    );
    return Row(
      children: [
        linea,
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            'O BIEN',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.6,
              color: AppColors.grey,
            ),
          ),
        ),
        linea,
      ],
    );
  }
}

class _ClaveCopiable extends StatelessWidget {
  const _ClaveCopiable({required this.secreto});

  final String secreto;

  /// El secreto base32 se lee mucho mejor partido en grupos de cuatro.
  String get _agrupado {
    final buffer = StringBuffer();
    for (var i = 0; i < secreto.length; i += 4) {
      if (i > 0) buffer.write(' ');
      buffer.write(secreto.substring(i, (i + 4).clamp(0, secreto.length)));
    }
    return buffer.toString();
  }

  Future<void> _copiar(BuildContext context) async {
    // Se copia sin espacios: los autenticadores no los aceptan.
    await Clipboard.setData(ClipboardData(text: secreto));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        backgroundColor: AppColors.primary,
        behavior: SnackBarBehavior.floating,
        content: Text(
          'Clave copiada al portapapeles',
          style: TextStyle(color: Colors.white),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.grey.withValues(alpha: 0.22)),
      ),
      child: Row(
        children: [
          Expanded(
            child: SelectableText(
              _agrupado,
              style: const TextStyle(
                fontSize: 15,
                fontFamily: 'monospace',
                fontWeight: FontWeight.w600,
                letterSpacing: 1.2,
                height: 1.5,
                color: AppColors.black,
              ),
            ),
          ),
          const SizedBox(width: 8),
          TextButton.icon(
            onPressed: () => _copiar(context),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.primary,
              backgroundColor: AppColors.primary.withValues(alpha: 0.08),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              textStyle: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('Copiar'),
          ),
        ],
      ),
    );
  }
}

class _AvisoUnaVez extends StatelessWidget {
  const _AvisoUnaVez();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.30)),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 3, color: AppColors.warning),
            const Expanded(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 18,
                      color: AppColors.warning,
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Se muestra una sola vez',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppColors.black,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Si pierde esta clave, un administrador tendrá '
                            'que restablecer su segundo factor.',
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.4,
                              color: AppColors.black,
                            ),
                          ),
                        ],
                      ),
                    ),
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

class _Tarjeta extends StatelessWidget {
  const _Tarjeta({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: AppColors.black.withValues(alpha: 0.08),
            blurRadius: 30,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: child,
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
