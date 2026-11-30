import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/config/app_colors.dart';
import '../../core/widgets/custom_button.dart';
import '../../providers/auth_provider.dart';
import 'login_screen.dart' show BannerErrorAuth;

/// Fase 2 del login: el codigo de 6 digitos del autenticador.
///
/// Aviso al usuario incluido a proposito: el backend cuenta los fallos de OTP
/// en el mismo contador que los de contrasena, asi que insistir a ciegas puede
/// bloquear la cuenta.
class OtpScreen extends StatefulWidget {
  const OtpScreen({super.key});

  @override
  State<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends State<OtpScreen> {
  final _codigoController = TextEditingController();
  final _focusNode = FocusNode();

  static const _longitudCodigo = 6;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _focusNode.requestFocus(),
    );
  }

  @override
  void dispose() {
    _codigoController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _verificar() async {
    final codigo = _codigoController.text.trim();
    if (codigo.length != _longitudCodigo) return;
    FocusScope.of(context).unfocus();

    final ok = await context.read<AuthProvider>().validarOtp(codigo);
    if (!ok && mounted) {
      // Un codigo rechazado no se reintenta tal cual: se limpia para que el
      // usuario teclee el siguiente que genere su autenticador.
      _codigoController.clear();
      _focusNode.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SingleChildScrollView(
          child: Column(
            children: [
              _Cabecera(
                onVolver: auth.cargando
                    ? null
                    : () => context.read<AuthProvider>().cancelarReto(),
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
                                  'Código de verificación',
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.3,
                                    color: AppColors.black,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                const Text(
                                  'Escriba el código de 6 dígitos que muestra '
                                  'su aplicación de autenticación.',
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
                                const SizedBox(height: 24),
                                _CampoCodigo(
                                  controller: _codigoController,
                                  focusNode: _focusNode,
                                  longitud: _longitudCodigo,
                                  habilitado: !auth.cargando,
                                  onCompleto: _verificar,
                                ),
                                const SizedBox(height: 28),
                                CustomButton(
                                  text: 'Verificar',
                                  isLoading: auth.cargando,
                                  onPressed: _verificar,
                                ),
                              ],
                            ),
                          ),
                          if (auth.error != null) ...[
                            const SizedBox(height: 16),
                            BannerErrorAuth(mensaje: auth.error!),
                          ],
                          const SizedBox(height: 24),
                          const _AvisoIntentos(),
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

  final VoidCallback? onVolver;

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
                padding: EdgeInsets.fromLTRB(16, arriba + 72, 28, 84),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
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
                              Icons.phonelink_lock_outlined,
                              color: AppColors.white,
                              size: 26,
                            ),
                          ),
                          const SizedBox(height: 24),
                          Text(
                            'PASO 2 DE 2',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 2.2,
                              color: AppColors.white.withValues(alpha: 0.7),
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Verificación en\ndos pasos',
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
          // Flecha fija en la esquina superior izquierda de la pantalla,
          // fuera del bloque centrado del contenido.
          Positioned(
            top: arriba + 8,
            left: 8,
            child: IconButton(
              onPressed: onVolver,
              icon: const Icon(Icons.arrow_back_rounded),
              color: AppColors.white,
              disabledColor: AppColors.white.withValues(alpha: 0.4),
              tooltip: 'Volver',
            ),
          ),
        ],
      ),
    );
  }
}

/// Seis casillas visibles sobre un TextField invisible.
///
/// El TextField real sigue recibiendo el teclado, el pegado y el autocompletado
/// del sistema (`oneTimeCode`); las casillas solo pintan su contenido.
class _CampoCodigo extends StatelessWidget {
  const _CampoCodigo({
    required this.controller,
    required this.focusNode,
    required this.longitud,
    required this.habilitado,
    required this.onCompleto,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final int longitud;
  final bool habilitado;
  final VoidCallback onCompleto;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: habilitado ? focusNode.requestFocus : null,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Campo real, invisible.
          Opacity(
            opacity: 0,
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              enabled: habilitado,
              keyboardType: TextInputType.number,
              maxLength: longitud,
              showCursor: false,
              enableInteractiveSelection: false,
              autofillHints: const [AutofillHints.oneTimeCode],
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                counterText: '',
                border: InputBorder.none,
              ),
              onChanged: (valor) {
                // Envio automatico al completar los 6 digitos: es lo que
                // espera cualquiera que venga de otra app con 2FA.
                if (valor.length == longitud) onCompleto();
              },
            ),
          ),
          // Casillas visibles.
          IgnorePointer(
            child: ListenableBuilder(
              listenable: Listenable.merge([controller, focusNode]),
              builder: (context, _) {
                final texto = controller.text;
                final enfocado = focusNode.hasFocus;
                return Row(
                  children: [
                    for (var i = 0; i < longitud; i++) ...[
                      if (i == longitud ~/ 2) const SizedBox(width: 12),
                      Expanded(
                        child: _Casilla(
                          digito: i < texto.length ? texto[i] : '',
                          activa:
                              enfocado &&
                              (i == texto.length ||
                                  (texto.length == longitud &&
                                      i == longitud - 1)),
                          habilitado: habilitado,
                        ),
                      ),
                      if (i < longitud - 1 && i != longitud ~/ 2 - 1)
                        const SizedBox(width: 8),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Casilla extends StatelessWidget {
  const _Casilla({
    required this.digito,
    required this.activa,
    required this.habilitado,
  });

  final String digito;
  final bool activa;
  final bool habilitado;

  @override
  Widget build(BuildContext context) {
    final lleno = digito.isNotEmpty;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      height: 56,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: lleno
            ? AppColors.primary.withValues(alpha: 0.05)
            : AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          width: activa ? 1.8 : 1,
          color: activa
              ? AppColors.primary
              : AppColors.grey.withValues(alpha: lleno ? 0.35 : 0.22),
        ),
      ),
      child: Text(
        digito,
        style: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w700,
          color: habilitado
              ? AppColors.black
              : AppColors.grey.withValues(alpha: 0.7),
        ),
      ),
    );
  }
}

class _AvisoIntentos extends StatelessWidget {
  const _AvisoIntentos();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.grey.withValues(alpha: 0.15)),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, size: 16, color: AppColors.grey),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Los intentos fallidos pueden bloquear la cuenta '
              'temporalmente. El código cambia cada 30 segundos.',
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: AppColors.grey,
              ),
            ),
          ),
        ],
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
