import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/brand_widgets.dart';
import '../../domain/entities/post_entity.dart';
import '../../domain/repositories/feed_repository.dart';

/// Definición de filtros deslizables alineados con los 6 filtros CUDA de UPSGlam.
class _PreviewFilter {
  final String code;
  final String label;
  final ColorFilter? colorFilter;

  const _PreviewFilter({
    required this.code,
    required this.label,
    required this.colorFilter,
  });
}

const _availableFilters = <_PreviewFilter>[
  _PreviewFilter(code: 'ORIGINAL', label: 'Original', colorFilter: null),
  _PreviewFilter(
    code: 'UPS_IDENTITY',
    label: 'UPS Glam',
    colorFilter: ColorFilter.matrix(<double>[
      1.12, 0.04, 0.00, 0, 8,
      0.02, 1.06, 0.00, 0, 4,
      0.00, 0.00, 0.94, 0, 0,
      0, 0, 0, 1, 0,
    ]),
  ),
  _PreviewFilter(
    code: 'NITIDEZ',
    label: 'Nitidez',
    colorFilter: ColorFilter.matrix(<double>[
      1.22, -0.06, -0.06, 0, -10,
      -0.06, 1.22, -0.06, 0, -10,
      -0.06, -0.06, 1.22, 0, -10,
      0, 0, 0, 1, 0,
    ]),
  ),
  _PreviewFilter(
    code: 'MEDIA',
    label: 'Suavizado',
    colorFilter: ColorFilter.matrix(<double>[
      0.95, 0.05, 0.05, 0, 12,
      0.05, 0.95, 0.05, 0, 12,
      0.05, 0.05, 0.95, 0, 12,
      0, 0, 0, 1, 0,
    ]),
  ),
  _PreviewFilter(
    code: 'LAPLACIANO',
    label: 'Bordes',
    colorFilter: ColorFilter.matrix(<double>[
      0.33, 0.59, 0.11, 0, 0,
      0.33, 0.59, 0.11, 0, 0,
      0.33, 0.59, 0.11, 0, 0,
      0, 0, 0, 1, 0,
    ]),
  ),
  _PreviewFilter(
    code: 'EXTRA_1',
    label: 'Cine',
    colorFilter: ColorFilter.matrix(<double>[
      1.10, 0.00, 0.00, 0, 0,
      0.00, 1.02, 0.02, 0, 0,
      0.00, 0.08, 1.12, 0, 6,
      0, 0, 0, 1, 0,
    ]),
  ),
  _PreviewFilter(
    code: 'EXTRA_2',
    label: 'Nocturno',
    colorFilter: ColorFilter.matrix(<double>[
      0.88, 0.00, 0.05, 0, -6,
      0.00, 0.92, 0.08, 0, -4,
      0.05, 0.10, 1.18, 0, 10,
      0, 0, 0, 1, 0,
    ]),
  ),
];

/// Capa: Presentation (Feature: feed - Create Post Camera & Filter Flow)
/// Responsabilidad: Flujo en 2 pasos tipo Instagram:
///   1) Abre la cámara inmediatamente, permite cambiar a galería y deslizar
///      filtros en horizontal; al tocar el visto (✓) avanza.
///   2) Pantalla para escribir descripción y publicar.
class CreatePostPage extends StatefulWidget {
  final String currentUserId;
  final FeedRepository feedRepository;
  final bool autoOpenCamera;

  const CreatePostPage({
    super.key,
    required this.currentUserId,
    required this.feedRepository,
    this.autoOpenCamera = true,
  });

  static Future<PostEntity?> open(
    BuildContext context, {
    required String currentUserId,
    required FeedRepository feedRepository,
    bool autoOpenCamera = true,
  }) {
    return Navigator.of(context).push<PostEntity>(
      MaterialPageRoute<PostEntity>(
        fullscreenDialog: true,
        builder: (_) => CreatePostPage(
          currentUserId: currentUserId,
          feedRepository: feedRepository,
          autoOpenCamera: autoOpenCamera,
        ),
      ),
    );
  }

  @override
  State<CreatePostPage> createState() => _CreatePostPageState();
}

class _CreatePostPageState extends State<CreatePostPage> {
  final _picker = ImagePicker();
  final _captionController = TextEditingController();

  Uint8List? _imageBytes;
  String _fileExtension = 'jpg';
  int _selectedFilterIndex = 0;
  bool _isCaptionStep = false;
  bool _isPublishing = false;

  @override
  void initState() {
    super.initState();
    // En móvil (Android/iOS) abre la cámara automáticamente tras terminar la
    // transición de ruta; en Web evita disparar el diálogo nativo sin gesto
    // directo del usuario (corrompe MouseTracker en Chrome).
    if (widget.autoOpenCamera && !kIsWeb) {
      Future<void>.delayed(const Duration(milliseconds: 300), () {
        if (mounted && _imageBytes == null) {
          _pickImage(ImageSource.camera);
        }
      });
    }
  }

  @override
  void dispose() {
    _captionController.dispose();
    super.dispose();
  }

  _PreviewFilter get _currentFilter => _availableFilters[_selectedFilterIndex];

  Future<void> _pickImage(ImageSource source) async {
    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 1920,
        maxHeight: 1920,
        imageQuality: 85,
      );
      if (picked == null || !mounted) return;

      final bytes = await picked.readAsBytes();
      final parts = picked.name.split('.');
      final ext = parts.length > 1 ? parts.last : 'jpg';

      if (!mounted) return;
      setState(() {
        _imageBytes = bytes;
        _fileExtension = ext;
        _isCaptionStep = false;
      });
    } catch (_) {
      if (!mounted) return;
      // Si la cámara no está disponible (ej. escritorio sin webcam), permite galería sin romper flujo.
      _showError('No se pudo abrir la cámara. Puedes elegir una foto de tu galería.');
    }
  }

  Future<void> _publish() async {
    final bytes = _imageBytes;
    if (bytes == null || _isPublishing) return;

    setState(() => _isPublishing = true);
    try {
      final caption = _captionController.text.trim();
      final created = await widget.feedRepository.createPost(
        userId: widget.currentUserId,
        imageBytes: bytes,
        fileExtension: _fileExtension,
        caption: caption.isEmpty ? null : caption,
      );
      if (!mounted) return;
      Navigator.of(context).pop(created);
    } on Failure catch (failure) {
      if (!mounted) return;
      _showError(failure.message);
    } catch (_) {
      if (!mounted) return;
      _showError('No se pudo publicar la foto.');
    } finally {
      if (mounted) {
        setState(() => _isPublishing = false);
      }
    }
  }

  void _showError(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(content: Text(message), backgroundColor: AppColors.error),
    );
  }

  Widget _applyFilter(Widget image, ColorFilter? filter) {
    if (filter == null) return image;
    return ColorFiltered(colorFilter: filter, child: image);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.midnightDeep,
      appBar: AppBar(
        leading: IconButton(
          icon: Icon(
            _isCaptionStep ? Icons.arrow_back_rounded : Icons.close_rounded,
          ),
          onPressed: _isPublishing
              ? null
              : () {
                  if (_isCaptionStep) {
                    setState(() => _isCaptionStep = false);
                  } else {
                    Navigator.of(context).pop();
                  }
                },
        ),
        title: Text(_isCaptionStep ? 'Nueva publicación' : 'Crear'),
        actions: [
          if (!_isCaptionStep && _imageBytes != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: IconButton.filled(
                tooltip: 'Continuar',
                style: IconButton.styleFrom(
                  backgroundColor: AppColors.gold,
                  foregroundColor: AppColors.midnightDeep,
                ),
                icon: const Icon(Icons.check_rounded),
                onPressed: () => setState(() => _isCaptionStep = true),
              ),
            ),
        ],
      ),
      body: UpsGlamBackdrop(
        child: SafeArea(
          child: _isCaptionStep ? _buildCaptionStep() : _buildCameraFilterStep(),
        ),
      ),
    );
  }

  Widget _buildCameraFilterStep() {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: _imageBytes != null
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: Container(
                      width: double.infinity,
                      color: Colors.black,
                      child: _applyFilter(
                        Image.memory(_imageBytes!, fit: BoxFit.contain),
                        _currentFilter.colorFilter,
                      ),
                    ),
                  )
                : ViewfinderCard(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.camera_alt_outlined,
                            size: 52,
                            color: AppColors.champagneLight,
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Captura tu momento',
                            style: textTheme.headlineSmall,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Toma una foto con tu cámara o elige una desde tu galería.',
                            style: textTheme.bodySmall,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 22),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () => _pickImage(ImageSource.gallery),
                                icon: const Icon(Icons.photo_library_outlined),
                                label: const Text('Galería'),
                              ),
                              const SizedBox(width: 12),
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.gold,
                                  foregroundColor: AppColors.midnightDeep,
                                  minimumSize: const Size(128, 52),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                ),
                                onPressed: () => _pickImage(ImageSource.camera),
                                icon: const Icon(Icons.camera_alt_rounded),
                                label: const Text(
                                  'Cámara',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        ),

        // Carrusel horizontal de filtros deslizables + acceso rápido a Galería y Cámara
        Container(
          padding: const EdgeInsets.fromLTRB(0, 12, 0, 14),
          decoration: const BoxDecoration(
            color: AppColors.midnightSurface,
            border: Border(
              top: BorderSide(color: AppColors.borderSubtle, width: 0.8),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 92,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: _availableFilters.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (context, index) {
                    final filter = _availableFilters[index];
                    final isSelected = index == _selectedFilterIndex;
                    return GestureDetector(
                      onTap: () => setState(() => _selectedFilterIndex = index),
                      child: SizedBox(
                        width: 68,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              width: 58,
                              height: 58,
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isSelected
                                      ? AppColors.champagneLight
                                      : AppColors.borderDefault,
                                  width: isSelected ? 2.2 : 1,
                                ),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(11),
                                child: _imageBytes != null
                                    ? _applyFilter(
                                        Image.memory(
                                          _imageBytes!,
                                          fit: BoxFit.cover,
                                        ),
                                        filter.colorFilter,
                                      )
                                    : Container(
                                        color: AppColors.midnightElevated,
                                        child: const Icon(
                                          Icons.auto_awesome_outlined,
                                          size: 22,
                                          color: AppColors.gold,
                                        ),
                                      ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              filter.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: isSelected
                                    ? FontWeight.w700
                                    : FontWeight.w400,
                                color: isSelected
                                    ? AppColors.champagneLight
                                    : AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton.icon(
                      onPressed: () => _pickImage(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined, size: 20),
                      label: const Text('Galería'),
                    ),
                    TextButton.icon(
                      onPressed: () => _pickImage(ImageSource.camera),
                      icon: const Icon(Icons.camera_alt_outlined, size: 20),
                      label: const Text('Cámara'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCaptionStep() {
    final textTheme = Theme.of(context).textTheme;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: ViewfinderCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_imageBytes != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: AspectRatio(
                      aspectRatio: 4 / 3,
                      child: _applyFilter(
                        Image.memory(_imageBytes!, fit: BoxFit.cover),
                        _currentFilter.colorFilter,
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(
                      Icons.auto_awesome_rounded,
                      size: 16,
                      color: AppColors.gold,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Filtro: ${_currentFilter.label}',
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.champagneLight,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _captionController,
                  enabled: !_isPublishing,
                  autofocus: true,
                  maxLines: 4,
                  maxLength: 1000,
                  decoration: const InputDecoration(
                    labelText: 'Descripción',
                    hintText: 'Escribe una descripción...',
                  ),
                ),
                const SizedBox(height: 16),
                GoldGradientButton(
                  label: 'Publicar',
                  icon: Icons.check_circle_outline_rounded,
                  isLoading: _isPublishing,
                  onPressed: _isPublishing ? null : _publish,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
