import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/config/app_colors.dart';
import '../../core/routes/app_routes.dart';
import '../../core/widgets/custom_button.dart';
import '../../core/widgets/custom_textfield.dart';
import '../../providers/auth_provider.dart';

/// Fase 1 del login: correo y contrasena.
///
/// No navega: al terminar cambia el estado del AuthProvider y el AuthGate se
/// encarga de llevar al usuario al paso siguiente (codigo OTP o enrolamiento).
/// El tenant no se pide aqui; viene fijado por compilacion en ApiConstants.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _correoController = TextEditingController();
  final _passwordController = TextEditingController();

  @override
  void dispose() {
    _correoController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _entrar() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();

    await context.read<AuthProvider>().iniciarSesion(
      _correoController.text.trim(),
      _passwordController.text,
    );
    // El resultado se refleja solo: si fue bien cambia el estado y el AuthGate
    // sustituye esta pantalla; si fue mal, el banner de error se pinta abajo.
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
              const _Cabecera(),
              // La tarjeta sube y se monta sobre la franja de color.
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
                          _TarjetaFormulario(
                            formKey: _formKey,
                            correoController: _correoController,
                            passwordController: _passwordController,
                            cargando: auth.cargando,
                            onEntrar: _entrar,
                          ),
                          if (auth.error != null) ...[
                            const SizedBox(height: 16),
                            _BannerError(mensaje: auth.error!),
                          ],
                          const SizedBox(height: 28),
                          const _PieSeguridad(),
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

/// Franja superior con el color primario: logo, producto y bienvenida.
class _Cabecera extends StatelessWidget {
  const _Cabecera();

  @override
  Widget build(BuildContext context) {
    final arriba = MediaQuery.paddingOf(context).top;

    return Container(
      width: double.infinity,
      color: AppColors.primary,
      child: Stack(
        children: [
          // Detalle geometrico discreto: anillos finos en la esquina.
          Positioned(top: -70, right: -70, child: _Anillo(size: 240)),
          Positioned(top: -20, right: -20, child: _Anillo(size: 140)),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Padding(
                padding: EdgeInsets.fromLTRB(28, arriba + 36, 28, 84),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.white,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Image.asset(
                        'lib/assets/images/logo.png',
                        height: 36,
                        fit: BoxFit.contain,
                      ),
                    ),
                    const SizedBox(height: 32),
                    Text(
                      'ERP MÓVIL',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 2.2,
                        color: AppColors.white.withValues(alpha: 0.7),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Bienvenido',
                      style: TextStyle(
                        fontSize: 32,
                        height: 1.1,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.8,
                        color: AppColors.white,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Gestiona tu operación desde cualquier lugar.',
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.45,
                        color: AppColors.white.withValues(alpha: 0.82),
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

class _TarjetaFormulario extends StatelessWidget {
  const _TarjetaFormulario({
    required this.formKey,
    required this.correoController,
    required this.passwordController,
    required this.cargando,
    required this.onEntrar,
  });

  final GlobalKey<FormState> formKey;
  final TextEditingController correoController;
  final TextEditingController passwordController;
  final bool cargando;
  final VoidCallback onEntrar;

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
      child: Form(
        key: formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Inicia sesión',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: AppColors.black,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Usa tu correo y contraseña corporativos.',
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AppColors.grey,
              ),
            ),
            const SizedBox(height: 20),
            Divider(height: 1, color: AppColors.grey.withValues(alpha: 0.15)),
            const SizedBox(height: 20),
            CustomTextField(
              labelText: 'Correo electrónico',
              controller: correoController,
              keyboardType: TextInputType.emailAddress,
              prefixIcon: Icons.mail_outline_rounded,
              textInputAction: TextInputAction.next,
              validator: (v) {
                final valor = v?.trim() ?? '';
                if (valor.isEmpty) return 'Ingrese su correo';
                if (!valor.contains('@')) return 'Correo no válido';
                return null;
              },
            ),
            const SizedBox(height: 16),
            CustomTextField(
              labelText: 'Contraseña',
              controller: passwordController,
              obscureText: true,
              prefixIcon: Icons.lock_outline_rounded,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => onEntrar(),
              validator: (v) =>
                  (v == null || v.isEmpty) ? 'Ingrese su contraseña' : null,
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 10,
                  ),
                  textStyle: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onPressed: () => Navigator.of(
                  context,
                ).pushNamed(AppRoutes.recuperarPassword),
                child: const Text('¿Olvidó su contraseña?'),
              ),
            ),
            const SizedBox(height: 6),
            CustomButton(
              text: 'Continuar',
              isLoading: cargando,
              onPressed: onEntrar,
            ),
          ],
        ),
      ),
    );
  }
}

class _PieSeguridad extends StatelessWidget {
  const _PieSeguridad();

  @override
  Widget build(BuildContext context) {
    return const Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.shield_outlined, size: 14, color: AppColors.grey),
            SizedBox(width: 6),
            Text(
              'Verificación en dos pasos',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.grey,
              ),
            ),
          ],
        ),
        SizedBox(height: 4),
        Text(
          'Después se le pedirá un código de verificación.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, height: 1.4, color: AppColors.grey),
        ),
      ],
    );
  }
}

/// Anillo blanco muy tenue para la cabecera.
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

/// Banner de error compartido por las tres pantallas del flujo de acceso.
class _BannerError extends StatelessWidget {
  const _BannerError({required this.mensaje});

  final String mensaje;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.22)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.error_outline_rounded,
            size: 18,
            color: AppColors.primary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              mensaje,
              style: const TextStyle(
                fontSize: 13,
                height: 1.45,
                fontWeight: FontWeight.w500,
                color: AppColors.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Reutilizable desde otras pantallas del flujo de acceso.
class BannerErrorAuth extends StatelessWidget {
  const BannerErrorAuth({super.key, required this.mensaje});

  final String mensaje;

  @override
  Widget build(BuildContext context) => _BannerError(mensaje: mensaje);
}
