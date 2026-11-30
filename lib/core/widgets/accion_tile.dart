import 'package:flutter/material.dart';

import '../config/app_colors.dart';

/// Fila de accion de una ficha (icono, titulo y detalle). La usan las acciones
/// administrativas sobre un usuario (editar, suspender...).
///
/// [peligrosa] la pinta con el color de aviso (acciones que bloquean acceso).
class AccionTile extends StatelessWidget {
  const AccionTile({
    super.key,
    required this.icono,
    required this.etiqueta,
    required this.detalle,
    required this.onTap,
    this.deshabilitado = false,
    this.peligrosa = false,
  });

  final IconData icono;
  final String etiqueta;
  final String detalle;
  final VoidCallback onTap;
  final bool deshabilitado;
  final bool peligrosa;

  @override
  Widget build(BuildContext context) {
    final color = deshabilitado
        ? AppColors.grey
        : (peligrosa ? AppColors.primaryLight : AppColors.primary);
    // El texto de una fila deshabilitada sigue siendo informacion util (por
    // ejemplo "La baja no se puede revertir"): se queda en el gris de texto, no
    // en el gris de los iconos (2.2:1).
    const colorTextoDeshabilitado = AppColors.textSecondary;

    return ListTile(
      enabled: !deshabilitado,
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icono, size: 20, color: color),
      ),
      title: Text(
        etiqueta,
        style: TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w600,
          color: deshabilitado ? colorTextoDeshabilitado : AppColors.black,
        ),
      ),
      subtitle: Text(
        detalle,
        style: TextStyle(
          fontSize: 12,
          color: deshabilitado ? colorTextoDeshabilitado : null,
        ),
      ),
      onTap: deshabilitado ? null : onTap,
    );
  }
}
