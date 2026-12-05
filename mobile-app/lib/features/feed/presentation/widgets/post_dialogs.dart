import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';

/// Capa: Presentation (Feature: feed - diálogos de publicación)
/// Responsabilidad: Diálogos compartidos por el feed y el perfil para editar
///   la descripción y confirmar la eliminación de una publicación propia, de
///   modo que ambas pantallas se comporten igual.

/// Devuelve la nueva descripción (sin espacios en los extremos) o `null` si se cancela.
Future<String?> showEditCaptionDialog(
  BuildContext context, {
  required String initialCaption,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _EditCaptionDialog(initialCaption: initialCaption),
  );
}

/// Devuelve `true` solo si el usuario confirma la eliminación.
Future<bool> confirmDeletePost(BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: AppColors.midnightSurface,
      title: const Text('Eliminar publicación'),
      content: const Text(
        '¿Seguro que deseas eliminar esta publicación? Esta acción no se puede deshacer.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancelar'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text(
            'Eliminar',
            style: TextStyle(color: AppColors.error),
          ),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

class _EditCaptionDialog extends StatefulWidget {
  final String initialCaption;

  const _EditCaptionDialog({required this.initialCaption});

  @override
  State<_EditCaptionDialog> createState() => _EditCaptionDialogState();
}

class _EditCaptionDialogState extends State<_EditCaptionDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialCaption);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.midnightSurface,
      title: const Text('Editar descripción'),
      content: TextField(
        controller: _controller,
        maxLines: 3,
        maxLength: 1000,
        decoration: const InputDecoration(
          hintText: 'Escribe una descripción...',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}
