import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/config/app_colors.dart';

/// BASE de inventario: armazon comun de los formularios de EP06 (alta de
/// producto y de almacen, edicion de producto, movimiento, ajuste y
/// transferencia). Ya hecho: ninguna HU lo edita.
///
/// Pone la barra, el `Form` con validacion al interactuar, los campos que le
/// pasen ([hijos]), el aviso de error del servidor ([error]) y el boton con su
/// indicador de envio. Cada HU conserva lo suyo: sus campos, sus validaciones
/// y la llamada al servicio.
class PantallaFormulario extends StatelessWidget {
  const PantallaFormulario({
    super.key,
    required this.titulo,
    required this.formKey,
    required this.hijos,
    required this.etiquetaBoton,
    required this.enviando,
    required this.onEnviar,
    this.error,
  });

  final String titulo;
  final GlobalKey<FormState> formKey;
  final List<Widget> hijos;
  final String etiquetaBoton;

  /// Mientras es true el boton muestra el indicador y no responde: es lo que
  /// evita registrar dos veces lo mismo (el backend no tiene idempotencia).
  final bool enviando;
  final VoidCallback onEnviar;

  /// Mensaje del servidor o de la HU (por ejemplo el texto fijo del criterio).
  final String? error;

  /// Lleva a la vista el primer campo con error (el de mas arriba) del
  /// formulario [formKey]. Se llama justo despues de que `validate()` falle.
  ///
  /// `Form.validate()` solo pinta los errores: con el formulario mas alto que la
  /// pantalla el campo invalido suele quedar arriba y fuera de vista mientras el
  /// usuario esta junto al boton, y "Registrar" parecia no hacer nada. Espera al
  /// cuadro siguiente para que los errores ya esten pintados.
  ///
  /// Los formularios con campos que no son de texto (selectores de producto y
  /// almacen) llevan su propia cuenta de errores y no lo usan.
  static void llevarAlPrimerError(GlobalKey<FormState> formKey) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final raiz = formKey.currentContext;
      if (raiz == null || !raiz.mounted) return;

      BuildContext? primero;
      void visitar(Element elemento) {
        if (primero != null) return;
        if (elemento is StatefulElement) {
          final estado = elemento.state;
          if (estado is FormFieldState && estado.hasError) {
            primero = elemento;
            return;
          }
        }
        elemento.visitChildren(visitar);
      }

      (raiz as Element).visitChildren(visitar);
      final destino = primero;
      if (destino != null && destino.mounted) {
        Scrollable.ensureVisible(
          destino,
          alignment: 0.1,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // Los formularios que se abren como dialogo de pantalla completa cierran
    // con una X; los que se apilan como pagina normal, con una flecha.
    final ruta = ModalRoute.of(context);
    final esDialogo = ruta is PageRoute && ruta.fullscreenDialog;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: Form(
          key: formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          // SingleChildScrollView + Column y no un ListView: el ListView solo
          // construye lo que esta cerca de la pantalla y `Form.validate()` no
          // revisa los campos que no estan construidos. En un telefono chico o
          // con la letra muy grande se podia enviar el formulario con los
          // campos de arriba vacios. Aqui todos existen siempre.
          //
          // Cada hijo va en su propio `Semantics(container: true)`: era lo que
          // hacia el ListView (cada fila es una frontera de semantica) y es lo
          // que une la etiqueta de un control con el control, en vez de mezclar
          // todos los textos del formulario en un solo nodo para el lector de
          // pantalla.
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Cabecera(
                  titulo: titulo,
                  esDialogo: esDialogo,
                  onCerrar: () => Navigator.of(context).maybePop(),
                ),
                Transform.translate(
                  offset: const Offset(0, -44),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Tarjeta blanca con los campos de la HU.
                            Container(
                              padding: const EdgeInsets.fromLTRB(20, 22, 20, 6),
                              decoration: BoxDecoration(
                                color: AppColors.white,
                                borderRadius: BorderRadius.circular(16),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.black.withValues(
                                      alpha: 0.08,
                                    ),
                                    blurRadius: 26,
                                    offset: const Offset(0, 12),
                                  ),
                                ],
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (final hijo in hijos)
                                    Semantics(container: true, child: hijo),
                                ],
                              ),
                            ),
                            if (error != null) ...[
                              const SizedBox(height: 16),
                              Semantics(
                                container: true,
                                child: AvisoError(mensaje: error!),
                              ),
                            ],
                            const SizedBox(height: 20),
                            Semantics(
                              container: true,
                              child: SizedBox(
                                height: 52,
                                child: ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.primary,
                                    foregroundColor: Colors.white,
                                    disabledBackgroundColor: AppColors.primary
                                        .withValues(alpha: 0.4),
                                    disabledForegroundColor: Colors.white,
                                    elevation: 0,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  onPressed: enviando ? null : onEnviar,
                                  child: enviando
                                      ? const SizedBox(
                                          width: 22,
                                          height: 22,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.5,
                                            color: Colors.white,
                                          ),
                                        )
                                      : Text(
                                          etiquetaBoton,
                                          style: const TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                ),
                              ),
                            ),
                            SizedBox(
                              height: MediaQuery.paddingOf(context).bottom + 4,
                            ),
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
      ),
    );
  }
}

/// Franja primaria con boton de cerrar o volver, etiqueta y titulo.
class _Cabecera extends StatelessWidget {
  const _Cabecera({
    required this.titulo,
    required this.esDialogo,
    required this.onCerrar,
  });

  final String titulo;
  final bool esDialogo;
  final VoidCallback onCerrar;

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
                padding: EdgeInsets.fromLTRB(28, arriba + 64, 28, 84),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'INVENTARIO',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 2.0,
                        color: AppColors.white.withValues(alpha: 0.7),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Semantics(
                      header: true,
                      child: Text(
                        titulo,
                        style: const TextStyle(
                          fontSize: 28,
                          height: 1.15,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.6,
                          color: AppColors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Boton fijo en la esquina superior izquierda.
          Positioned(
            top: arriba + 8,
            left: 8,
            child: IconButton(
              onPressed: onCerrar,
              icon: Icon(
                esDialogo ? Icons.close_rounded : Icons.arrow_back_rounded,
              ),
              color: AppColors.white,
              tooltip: esDialogo ? 'Cerrar' : 'Volver',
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

/// Recuadro rojizo con un mensaje de error. Lo usa [PantallaFormulario] y
/// cualquier otra pantalla que deba explicar por que una operacion no se hizo.
class AvisoError extends StatelessWidget {
  const AvisoError({super.key, required this.mensaje});

  final String mensaje;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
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
      ),
    );
  }
}
