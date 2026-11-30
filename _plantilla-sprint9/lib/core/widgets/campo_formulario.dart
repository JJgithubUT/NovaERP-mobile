import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config/app_colors.dart';

/// Campo de texto con etiqueta encima, comun a los formularios (alta y edicion
/// de usuario, y los de inventario).
///
/// [resaltado] pinta el borde cuando el backend senala este campo como la
/// causa del error (ver `ApiException.campo`).
///
/// Los parametros opcionales de abajo (`hint`, `ayuda`, `maxLength`,
/// `maxLines`, `formateadores`, `accionTeclado`) existen para los formularios
/// con numeros y textos largos; los que ya usaban el campo no necesitan
/// cambiar nada.
class CampoFormulario extends StatelessWidget {
  const CampoFormulario({
    super.key,
    required this.etiqueta,
    required this.controlador,
    this.habilitado = true,
    this.tipo = TextInputType.text,
    this.resaltado = false,
    this.validador,
    this.onCambio,
    this.hint,
    this.ayuda,
    this.maxLength,
    this.maxLines = 1,
    this.formateadores,
    this.accionTeclado,
    this.alEnviar,
  });

  final String etiqueta;
  final TextEditingController controlador;
  final bool habilitado;
  final TextInputType tipo;
  final bool resaltado;
  final String? Function(String?)? validador;

  /// Para validar "en tiempo real" mientras se captura.
  final ValueChanged<String>? onCambio;

  /// Texto gris dentro del campo mientras esta vacio.
  final String? hint;

  /// Nota bajo el campo (formato esperado, limites...).
  final String? ayuda;

  /// Largo maximo. El contador no se muestra: el limite ya viene en la ayuda o
  /// el validador, y el contador ocupa espacio en una pantalla chica.
  final int? maxLength;

  /// Varias lineas para textos largos (por ejemplo la descripcion).
  final int maxLines;

  /// Restricciones de lo que se puede teclear (por ejemplo solo numeros).
  final List<TextInputFormatter>? formateadores;

  final TextInputAction? accionTeclado;
  final ValueChanged<String>? alEnviar;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      // MergeSemantics: la etiqueta es un Text aparte del campo; sin unirlos el
      // lector de pantalla leia las etiquetas por un lado y dejaba cada campo
      // sin nombre.
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              etiqueta,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.black,
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: controlador,
              enabled: habilitado,
              keyboardType: maxLines > 1 ? TextInputType.multiline : tipo,
              textInputAction: accionTeclado,
              onFieldSubmitted: alEnviar,
              validator: validador,
              onChanged: onCambio,
              maxLength: maxLength,
              maxLines: maxLines,
              inputFormatters: formateadores,
              decoration: InputDecoration(
                hintText: hint,
                helperText: ayuda,
                helperMaxLines: 3,
                // Sin esto el error se cortaba con "…" en una sola linea.
                errorMaxLines: 3,
                counterText: '',
                filled: true,
                fillColor: AppColors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: AppColors.grey.withValues(alpha: 0.3),
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: resaltado
                        ? AppColors.primary
                        : AppColors.grey.withValues(alpha: 0.3),
                    width: resaltado ? 1.5 : 1,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
