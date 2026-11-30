import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/config/app_colors.dart';
import '../../core/network/api_exception.dart';
import '../../core/widgets/custom_button.dart';
import '../../core/widgets/custom_textfield.dart';
import '../../services/auth_service.dart';
import '../login/login_screen.dart' show BannerErrorAuth;

/// HU18 - Paso 2: token del correo + nueva contrasena.
///
/// La app no tiene enlaces profundos, asi que el usuario pega aqui el token
/// que recibio por correo. El token es de un solo uso y vence en 1 hora; si
/// esta vencido o ya se uso, el backend responde igual en ambos casos.
/// Al restablecer, el backend invalida todas las sesiones previas.
class ResetPasswordScreen extends StatefulWidget {
  const ResetPasswordScreen({super.key});

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _tokenController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmarController = TextEditingController();
  final _authService = AuthService();

  bool _cargando = false;
  String? _error;

  @override
  void dispose() {
    _tokenController.dispose();
    _passwordController.dispose();
    _confirmarController.dispose();
    super.dispose();
  }

  Future<void> _restablecer() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();

    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      await _authService.restablecerPassword(
        _tokenController.text.trim(),
        _passwordController.text,
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      // Vuelve al login (raiz). El login sigue siendo lo que muestra AuthGate.
      Navigator.of(context).popUntil((ruta) => ruta.isFirst);
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Contraseña restablecida. Inicie sesión de nuevo.'),
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = e.mensaje;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SingleChildScrollView(
          child: Column(
            children: [
              _Cabecera(onVolver: () => Navigator.of(context).maybePop()),
              Transform.translate(
                offset: const Offset(0, -44),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Form(
                        key: _formKey,
                        child: _Tarjeta(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text(
                                'Datos de recuperación',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.3,
                                  color: AppColors.black,
                                ),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                'Pegue el código que recibió por correo y elija '
                                'una nueva contraseña. Al cambiarla se cerrarán '
                                'todas sus sesiones.',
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
                              CustomTextField(
                                labelText: 'Código de recuperación',
                                controller: _tokenController,
                                prefixIcon: Icons.vpn_key_outlined,
                                enabled: !_cargando,
                                textInputAction: TextInputAction.next,
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty)
                                    ? 'Ingrese el código recibido'
                                    : null,
                              ),
                              const SizedBox(height: 16),
                              CustomTextField(
                                labelText: 'Nueva contraseña',
                                controller: _passwordController,
                                obscureText: true,
                                prefixIcon: Icons.lock_outline,
                                enabled: !_cargando,
                                textInputAction: TextInputAction.next,
                                validator: (v) => (v == null || v.isEmpty)
                                    ? 'Ingrese la nueva contraseña'
                                    : null,
                              ),
                              const SizedBox(height: 16),
                              CustomTextField(
                                labelText: 'Confirmar contraseña',
                                controller: _confirmarController,
                                obscureText: true,
                                prefixIcon: Icons.lock_outline,
                                enabled: !_cargando,
                                textInputAction: TextInputAction.done,
                                onSubmitted: (_) => _restablecer(),
                                validator: (v) => v != _passwordController.text
                                    ? 'Las contraseñas no coinciden'
                                    : null,
                              ),
                              if (_error != null) ...[
                                const SizedBox(height: 16),
                                BannerErrorAuth(mensaje: _error!),
                              ],
                              const SizedBox(height: 24),
                              CustomButton(
                                text: 'Restablecer contraseña',
                                isLoading: _cargando,
                                onPressed: _restablecer,
                              ),
                            ],
                          ),
                        ),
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
                              Icons.password_rounded,
                              color: AppColors.white,
                              size: 26,
                            ),
                          ),
                          const SizedBox(height: 24),
                          Text(
                            'RECUPERACIÓN DE ACCESO',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 2.2,
                              color: AppColors.white.withValues(alpha: 0.7),
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Nueva\ncontraseña',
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
              tooltip: 'Volver',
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
