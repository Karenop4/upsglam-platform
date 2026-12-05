import 'dart:async';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/brand_widgets.dart';
import '../../../studio/domain/entities/filter_option.dart';
import '../../../studio/domain/entities/processing_job_entity.dart';
import '../../../studio/presentation/state/gpu_result_cache.dart';
import '../../../studio/presentation/widgets/before_after_compare.dart';
import '../../../studio/domain/repositories/processing_repository.dart';
import '../../domain/entities/post_entity.dart';
import '../../domain/entities/story_entity.dart';
import '../../domain/repositories/feed_repository.dart';
import '../widgets/filter_catalog_presets.dart';
import '../widgets/filter_controls_panel.dart';
import '../widgets/live_filter_preview.dart';

enum CaptureMode { post, story }

/// Capa: Presentation (Feature: feed - Camera & Real-Time GPU Filter Flow)
/// Responsabilidad: Coordina el ciclo de vida de la cámara delantera/trasera,
///   captura de foto o selección de galería, procesamiento automático en GPU
///   CUDA y publicación como Post permanente o Historia de 24 horas.
class CreatePostPage extends StatefulWidget {
  final String currentUserId;
  final FeedRepository feedRepository;
  final ProcessingRepository processingRepository;
  final CaptureMode mode;

  const CreatePostPage({
    super.key,
    required this.currentUserId,
    required this.feedRepository,
    required this.processingRepository,
    this.mode = CaptureMode.post,
  });

  static Future<PostEntity?> open(
    BuildContext context, {
    required String currentUserId,
    required FeedRepository feedRepository,
    required ProcessingRepository processingRepository,
  }) {
    return Navigator.of(context).push<PostEntity>(
      MaterialPageRoute<PostEntity>(
        fullscreenDialog: true,
        builder: (_) => CreatePostPage(
          currentUserId: currentUserId,
          feedRepository: feedRepository,
          processingRepository: processingRepository,
          mode: CaptureMode.post,
        ),
      ),
    );
  }

  static Future<StoryEntity?> openStory(
    BuildContext context, {
    required String currentUserId,
    required FeedRepository feedRepository,
    required ProcessingRepository processingRepository,
  }) {
    return Navigator.of(context).push<StoryEntity>(
      MaterialPageRoute<StoryEntity>(
        fullscreenDialog: true,
        builder: (_) => CreatePostPage(
          currentUserId: currentUserId,
          feedRepository: feedRepository,
          processingRepository: processingRepository,
          mode: CaptureMode.story,
        ),
      ),
    );
  }

  @override
  State<CreatePostPage> createState() => _CreatePostPageState();
}

class _CreatePostPageState extends State<CreatePostPage>
    with WidgetsBindingObserver {
  final _picker = ImagePicker();
  final _captionController = TextEditingController();

  List<CameraDescription> _cameras = const [];
  CameraController? _cameraController;
  int _cameraIndex = 0;
  bool _isInitializingCamera = true;
  bool _isCapturing = false;
  bool _permissionPermanentlyDenied = false;
  String? _cameraError;

  List<FilterOption> _filters = [originalFilterOption, ...fallbackFilterCatalog];
  int _selectedFilterIndex = 0;
  int? _kernelSize;
  double? _intensity;

  Uint8List? _imageBytes;
  String _fileExtension = 'jpg';
  ProcessingJobEntity? _processedJob;
  /// Resultados GPU ya obtenidos para la imagen actual (por filtro y parámetros).
  final GpuResultCache _gpuResults = GpuResultCache();
  /// Muestra la original frente al resultado GPU con un divisor arrastrable.
  bool _isComparing = false;

  bool _isProcessingGpu = false;
  bool _isCaptionStep = false;
  bool _isPublishing = false;
  Timer? _autoApplyDebounce;
  int _gpuRequestSeq = 0;
  ui.FragmentProgram? _liveFilterProgram;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadLiveShader();
    _loadFiltersCatalog();
    _initCamera();
  }

  @override
  void dispose() {
    _autoApplyDebounce?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _cameraController?.dispose();
    _captionController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;
    if (state == AppLifecycleState.inactive) {
      controller.dispose();
      _cameraController = null;
    } else if (state == AppLifecycleState.resumed && _imageBytes == null) {
      _startCameraAt(_cameraIndex);
    }
  }

  FilterOption get _currentFilter => _filters[_selectedFilterIndex];
  bool get _isGpuFilterSelected => _currentFilter.code != 'ORIGINAL';

  Future<void> _loadLiveShader() async {
    if (!ui.ImageFilter.isShaderFilterSupported) return;
    try {
      final program =
          await ui.FragmentProgram.fromAsset('shaders/live_filters.frag');
      if (mounted) {
        setState(() => _liveFilterProgram = program);
      }
    } catch (e) {
      debugPrint('CreatePostPage._loadLiveShader skipped: $e');
    }
  }

  Future<void> _initCamera() async {
    if (kIsWeb) {
      if (mounted) {
        setState(() {
          _isInitializingCamera = false;
          _cameraError = 'Usa Galería o Cámara del navegador para subir tu foto.';
        });
      }
      return;
    }

    setState(() {
      _isInitializingCamera = true;
      _cameraError = null;
      _permissionPermanentlyDenied = false;
    });

    try {
      var status = await Permission.camera.status;
      if (!status.isGranted) {
        status = await Permission.camera.request();
      }
      if (!mounted) return;
      if (!status.isGranted) {
        setState(() {
          _isInitializingCamera = false;
          _permissionPermanentlyDenied = status.isPermanentlyDenied;
          _cameraError = status.isPermanentlyDenied
              ? 'El permiso de cámara está desactivado en ajustes del sistema.'
              : 'Necesitamos permiso de cámara para tomar fotos con filtros en vivo.';
        });
        return;
      }

      final cameras = await availableCameras();
      if (!mounted) return;
      if (cameras.isEmpty) {
        setState(() {
          _isInitializingCamera = false;
          _cameraError = 'No se detectó cámara disponible en el dispositivo.';
        });
        return;
      }
      _cameras = cameras;
      final frontIndex = cameras.indexWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
      );
      await _startCameraAt(frontIndex >= 0 ? frontIndex : 0);
    } catch (e, st) {
      debugPrint('CreatePostPage._initCamera error: $e\n$st');
      if (!mounted) return;
      setState(() {
        _isInitializingCamera = false;
        _cameraError = kDebugMode
            ? 'Error de cámara: $e'
            : 'No se pudo acceder a la cámara. Puedes habilitar el permiso o usar tu galería.';
      });
    }
  }

  Future<void> _startCameraAt(int index) async {
    if (_cameras.isEmpty) return;
    setState(() {
      _isInitializingCamera = true;
      _cameraError = null;
    });

    final previous = _cameraController;
    _cameraController = null;
    await previous?.dispose();

    final controller = CameraController(
      _cameras[index % _cameras.length],
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.jpeg,
    );

    try {
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _cameraIndex = index % _cameras.length;
        _cameraController = controller;
        _isInitializingCamera = false;
      });
    } catch (e, st) {
      debugPrint('CreatePostPage._startCameraAt error: $e\n$st');
      await controller.dispose();
      if (!mounted) return;
      setState(() {
        _isInitializingCamera = false;
        _cameraError = kDebugMode
            ? 'Error iniciando cámara: $e'
            : 'No se pudo iniciar la cámara. Puedes elegir una foto de tu galería.';
      });
    }
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2 || _isInitializingCamera || _isCapturing) return;
    await _startCameraAt(_cameraIndex + 1);
  }

  Future<void> _captureFromLiveCamera() async {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized || _isCapturing) {
      return;
    }

    setState(() => _isCapturing = true);
    try {
      final file = await controller.takePicture();
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        _imageBytes = bytes;
        _fileExtension = 'jpg';
        _processedJob = null;
        _gpuResults.clear();
        _isCaptionStep = false;
        _isCapturing = false;
      });

      if (_isGpuFilterSelected) {
        await _applyGpuFilter();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _isCapturing = false);
      _showError('No se pudo capturar la foto.');
    }
  }

  Future<void> _pickFromGallery() async {
    try {
      final picked = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1920,
        maxHeight: 1920,
        imageQuality: 88,
      );
      if (picked == null || !mounted) return;

      final bytes = await picked.readAsBytes();
      final parts = picked.name.split('.');
      final ext = parts.length > 1 ? parts.last : 'jpg';

      if (!mounted) return;
      setState(() {
        _imageBytes = bytes;
        _fileExtension = ext;
        _processedJob = null;
        _gpuResults.clear();
        _isCaptionStep = false;
      });

      if (_isGpuFilterSelected) {
        await _applyGpuFilter();
      }
    } catch (_) {
      if (!mounted) return;
      _showError('No se pudo abrir la galería.');
    }
  }

  Future<void> _loadFiltersCatalog() async {
    try {
      final remote = await widget.processingRepository.getFilters();
      if (!mounted || remote.isEmpty) return;
      final previousCode = _currentFilter.code;
      final updated = [originalFilterOption, ...remote];
      final nextIndex = updated.indexWhere((f) => f.code == previousCode);
      final safeIndex = nextIndex >= 0 ? nextIndex : 0;
      final active = updated[safeIndex];
      final kSpec = active.parameterByName('kernelSize');
      final iSpec = active.parameterByName('intensity');
      setState(() {
        _filters = updated;
        _selectedFilterIndex = safeIndex;
        _kernelSize = kSpec != null
            ? (_kernelSize ?? kSpec.defaultValue.round())
                .clamp(kSpec.min.round(), kSpec.max.round())
            : null;
        _intensity = iSpec != null
            ? (_intensity ?? iSpec.defaultValue).clamp(iSpec.min, iSpec.max)
            : null;
      });
    } catch (_) {
      // Mantiene el catálogo de respaldo si el servicio aún no responde.
    }
  }

  void _selectFilter(int index) {
    final option = _filters[index];
    final kSpec = option.parameterByName('kernelSize');
    final iSpec = option.parameterByName('intensity');
    setState(() {
      _selectedFilterIndex = index;
      _kernelSize = kSpec?.defaultValue.round();
      _intensity = iSpec?.defaultValue;
      _processedJob = null;
    });
    if (_imageBytes != null && option.code != 'ORIGINAL') {
      _applyGpuFilter();
    }
  }

  void _scheduleAutoApplyGpu() {
    _autoApplyDebounce?.cancel();
    if (_imageBytes == null || !_isGpuFilterSelected) return;
    _autoApplyDebounce = Timer(const Duration(milliseconds: 220), () {
      if (mounted && _imageBytes != null && _isGpuFilterSelected) {
        _applyGpuFilter();
      }
    });
  }

  Future<bool> _applyGpuFilter() async {
    final bytes = _imageBytes;
    if (bytes == null || !_isGpuFilterSelected) return false;

    final requestId = ++_gpuRequestSeq;
    final kSpec = _currentFilter.parameterByName('kernelSize');
    final iSpec = _currentFilter.parameterByName('intensity');
    int? safeKernel;
    if (kSpec != null) {
      final rawK = (_kernelSize ?? kSpec.defaultValue.round())
          .clamp(kSpec.min.round(), kSpec.max.round());
      final allowed = kSpec.allowedValues;
      if (allowed != null && allowed.isNotEmpty) {
        safeKernel = allowed
            .map((v) => v.round())
            .reduce((a, b) => (a - rawK).abs() <= (b - rawK).abs() ? a : b);
      } else {
        safeKernel = rawK;
      }
    }
    final double? safeIntensity = iSpec != null
        ? (_intensity ?? iSpec.defaultValue).clamp(iSpec.min, iSpec.max)
        : null;
    final filterCode = _currentFilter.code;

    // Mismo filtro y parámetros sobre la misma imagen: se reutiliza el
    // resultado ya procesado en vez de enviar otro trabajo a la GPU. El
    // incremento de _gpuRequestSeq (arriba) invalida cualquier solicitud
    // anterior que siga en curso, así que también se apaga el indicador.
    final cached = _gpuResults.get(
      filterCode: filterCode,
      kernelSize: safeKernel,
      intensity: safeIntensity,
    );
    if (cached != null) {
      setState(() {
        _processedJob = cached;
        _isProcessingGpu = false;
      });
      return true;
    }

    setState(() => _isProcessingGpu = true);
    try {
      final job = await widget.processingRepository.processImage(
        imageBytes: bytes,
        fileExtension: _fileExtension,
        filterCode: filterCode,
        kernelSize: safeKernel,
        intensity: safeIntensity,
      );
      // Se guarda aunque el usuario ya haya cambiado de filtro: si vuelve a
      // este, el resultado estará listo sin reprocesar. Solo si la imagen
      // sigue siendo la misma que se envió.
      if (identical(bytes, _imageBytes)) {
        _gpuResults.put(
          filterCode: filterCode,
          kernelSize: safeKernel,
          intensity: safeIntensity,
          job: job,
        );
      }
      if (!mounted || requestId != _gpuRequestSeq) return false;
      setState(() => _processedJob = job);
      return true;
    } on Failure catch (failure) {
      if (!mounted || requestId != _gpuRequestSeq) return false;
      _showError(failure.message);
      return false;
    } catch (_) {
      if (!mounted || requestId != _gpuRequestSeq) return false;
      _showError('No se pudo aplicar el filtro en este momento.');
      return false;
    } finally {
      if (mounted && requestId == _gpuRequestSeq) {
        setState(() => _isProcessingGpu = false);
      }
    }
  }

  Future<void> _continueToCaption() async {
    if (_imageBytes == null || _isProcessingGpu) return;
    if (_isGpuFilterSelected && _processedJob == null) {
      final ok = await _applyGpuFilter();
      if (!ok || !mounted) return;
    }
    setState(() => _isCaptionStep = true);
  }

  Future<void> _publish() async {
    final bytes = _imageBytes;
    if (bytes == null || _isPublishing) return;

    setState(() => _isPublishing = true);
    try {
      final caption = _captionController.text.trim();
      final job = _processedJob;
      if (widget.mode == CaptureMode.story) {
        final createdStory = await widget.feedRepository.createStory(
          userId: widget.currentUserId,
          imageBytes: job == null ? bytes : null,
          fileExtension: _fileExtension,
          preUploadedImageUrl: job?.processedImageUrl,
          processingRequestId: job?.id,
          caption: caption.isEmpty ? null : caption,
        );
        if (!mounted) return;
        Navigator.of(context).pop(createdStory);
      } else {
        final created = await widget.feedRepository.createPost(
          userId: widget.currentUserId,
          imageBytes: job == null ? bytes : null,
          fileExtension: _fileExtension,
          preUploadedImageUrl: job?.processedImageUrl,
          processingRequestId: job?.id,
          caption: caption.isEmpty ? null : caption,
        );
        if (!mounted) return;
        Navigator.of(context).pop(created);
      }
    } on Failure catch (failure) {
      if (!mounted) return;
      _showError(failure.message);
    } catch (_) {
      if (!mounted) return;
      _showError(
        widget.mode == CaptureMode.story
            ? 'No se pudo compartir la historia.'
            : 'No se pudo publicar la foto.',
      );
    } finally {
      if (mounted) {
        setState(() => _isPublishing = false);
      }
    }
  }

  void _retake() {
    setState(() {
      _imageBytes = null;
      _processedJob = null;
      _gpuResults.clear();
      _isCaptionStep = false;
    });
    if (_cameraController == null && _cameras.isNotEmpty) {
      _startCameraAt(_cameraIndex);
    }
  }

  void _showError(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(content: Text(message), backgroundColor: AppColors.error),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isCaptionStep) return _buildCaptionScreen();
    if (_imageBytes != null) return _buildCapturedReviewScreen();
    return _buildLiveCameraScreen();
  }

  Widget _buildLiveCameraScreen() {
    final controller = _cameraController;
    final hasParams = _currentFilter.parameterByName('kernelSize') != null ||
        _currentFilter.parameterByName('intensity') != null;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (controller != null && controller.value.isInitialized)
            LiveFilterPreview(
              filterCode: _currentFilter.code,
              kernelSize: _kernelSize,
              intensity: _intensity,
              shaderProgram: _liveFilterProgram,
              child: FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: controller.value.previewSize?.height ?? 1080,
                  height: controller.value.previewSize?.width ?? 1920,
                  child: CameraPreview(controller),
                ),
              ),
            )
          else if (_isInitializingCamera)
            const UpsGlamBackdrop(
              child: Center(
                child: CircularProgressIndicator(color: AppColors.gold),
              ),
            )
          else
            _buildCameraFallback(),

          // Barra superior flotante
          SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _circleGlassButton(
                      icon: Icons.close_rounded,
                      tooltip: 'Cerrar',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: AppColors.borderSubtle),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            filterIcon(_currentFilter.code),
                            size: 14,
                            color: AppColors.gold,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            filterShortLabel(_currentFilter),
                            style: const TextStyle(
                              color: AppColors.champagneLight,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_cameras.length > 1)
                      _circleGlassButton(
                        icon: Icons.cameraswitch_rounded,
                        tooltip: 'Voltear cámara',
                        onPressed: _switchCamera,
                      )
                    else
                      const SizedBox(width: 44),
                  ],
                ),
              ),
            ),
          ),

          // Controles inferiores: sliders en vivo + carrusel + disparo
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              padding: const EdgeInsets.fromLTRB(0, 18, 0, 22),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.78),
                  ],
                ),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_isGpuFilterSelected && hasParams)
                      Container(
                        margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.48),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: AppColors.borderSubtle,
                            width: 0.8,
                          ),
                        ),
                        child: _buildSliders(),
                      ),
                    FilterCarousel(
                      filters: _filters,
                      selectedIndex: _selectedFilterIndex,
                      onSelect: _selectFilter,
                    ),
                    const SizedBox(height: 16),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _circleGlassButton(
                            icon: Icons.photo_library_outlined,
                            tooltip: 'Galería',
                            size: 50,
                            onPressed: _pickFromGallery,
                          ),
                          GestureDetector(
                            onTap: (controller != null &&
                                    controller.value.isInitialized &&
                                    !_isCapturing)
                                ? _captureFromLiveCamera
                                : _pickFromGallery,
                            child: Container(
                              width: 78,
                              height: 78,
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: AppColors.champagneLight,
                                  width: 3.5,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color:
                                        AppColors.gold.withValues(alpha: 0.35),
                                    blurRadius: 18,
                                  ),
                                ],
                              ),
                              child: Container(
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: AppGradients.goldButton,
                                ),
                                child: _isCapturing
                                    ? const Padding(
                                        padding: EdgeInsets.all(20),
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                          color: AppColors.midnightDeep,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.camera_alt_rounded,
                                        color: AppColors.midnightDeep,
                                        size: 28,
                                      ),
                              ),
                            ),
                          ),
                          _circleGlassButton(
                            icon: Icons.cameraswitch_rounded,
                            tooltip: 'Cambiar cámara',
                            size: 50,
                            onPressed:
                                _cameras.length > 1 ? _switchCamera : null,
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

  Widget _buildCameraFallback() {
    return UpsGlamBackdrop(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: ViewfinderCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.camera_alt_outlined,
                  size: 48,
                  color: AppColors.champagneLight,
                ),
                const SizedBox(height: 12),
                Text(
                  _cameraError ?? 'Cámara no disponible',
                  style: Theme.of(context).textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 18),
                if (!kIsWeb) ...[
                  GoldGradientButton(
                    label: _permissionPermanentlyDenied
                        ? 'Abrir ajustes de cámara'
                        : 'Permitir cámara',
                    icon: Icons.camera_alt_rounded,
                    onPressed: _permissionPermanentlyDenied
                        ? () async {
                            await openAppSettings();
                            if (mounted) _initCamera();
                          }
                        : _initCamera,
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _pickFromGallery,
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('Elegir de galería'),
                  ),
                ] else
                  GoldGradientButton(
                    label: 'Elegir de galería',
                    icon: Icons.photo_library_outlined,
                    onPressed: _pickFromGallery,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCapturedReviewScreen() {
    return Scaffold(
      backgroundColor: AppColors.midnightDeep,
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Tomar otra foto',
          icon: const Icon(Icons.replay_rounded),
          onPressed: _retake,
        ),
        title: Text(filterShortLabel(_currentFilter)),
        actions: [
          if (_canCompare)
            IconButton(
              key: const Key('compare-toggle'),
              tooltip: _isComparing ? 'Ver solo el resultado' : 'Comparar con la original',
              isSelected: _isComparing,
              icon: const Icon(Icons.compare_rounded),
              selectedIcon: const Icon(Icons.compare_rounded, color: AppColors.gold),
              onPressed: () => setState(() => _isComparing = !_isComparing),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: IconButton.filled(
              tooltip: 'Continuar',
              style: IconButton.styleFrom(
                backgroundColor: AppColors.gold,
                foregroundColor: AppColors.midnightDeep,
              ),
              icon: _isProcessingGpu
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.midnightDeep,
                      ),
                    )
                  : const Icon(Icons.check_rounded),
              onPressed: _isProcessingGpu ? null : _continueToCaption,
            ),
          ),
        ],
      ),
      body: UpsGlamBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(22),
                        child: Container(
                          color: Colors.black,
                          child: _isComparing && _canCompare
                              ? _buildCompareWidget()
                              : _buildCapturedImageWidget(),
                        ),
                      ),
                      if (_isProcessingGpu)
                        Positioned(
                          top: 14,
                          left: 0,
                          right: 0,
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.72),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: AppColors.borderSubtle,
                                ),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: AppColors.gold,
                                    ),
                                  ),
                                  SizedBox(width: 8),
                                  Text(
                                    'Aplicando filtro...',
                                    style: TextStyle(
                                      color: AppColors.champagneLight,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(0, 10, 0, 12),
                decoration: const BoxDecoration(
                  color: AppColors.midnightSurface,
                  border: Border(
                    top: BorderSide(color: AppColors.borderSubtle, width: 0.8),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_isGpuFilterSelected) _buildSliders(),
                    FilterCarousel(
                      filters: _filters,
                      selectedIndex: _selectedFilterIndex,
                      onSelect: _selectFilter,
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          TextButton.icon(
                            onPressed: _pickFromGallery,
                            icon: const Icon(
                              Icons.photo_library_outlined,
                              size: 20,
                            ),
                            label: const Text('Galería'),
                          ),
                          TextButton.icon(
                            onPressed: _retake,
                            icon: const Icon(
                              Icons.camera_alt_outlined,
                              size: 20,
                            ),
                            label: const Text('Cámara'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCaptionScreen() {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: AppColors.midnightDeep,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: _isPublishing
              ? null
              : () => setState(() => _isCaptionStep = false),
        ),
        title: Text(
          widget.mode == CaptureMode.story ? 'Tu historia' : 'Nueva publicación',
        ),
      ),
      body: UpsGlamBackdrop(
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: ViewfinderCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: AspectRatio(
                          aspectRatio: 4 / 3,
                          child: Container(
                            color: Colors.black,
                            child: _buildCapturedImageWidget(fit: BoxFit.cover),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Icon(
                            filterIcon(_currentFilter.code),
                            size: 16,
                            color: AppColors.gold,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Filtro: ${filterShortLabel(_currentFilter)}',
                              style: textTheme.bodySmall?.copyWith(
                                color: AppColors.champagneLight,
                              ),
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
                        decoration: InputDecoration(
                          labelText: widget.mode == CaptureMode.story
                              ? 'Texto'
                              : 'Descripción',
                          hintText: widget.mode == CaptureMode.story
                              ? 'Agrega un texto a tu historia...'
                              : 'Escribe una descripción...',
                        ),
                      ),
                      const SizedBox(height: 16),
                      GoldGradientButton(
                        label: widget.mode == CaptureMode.story
                            ? 'Compartir historia'
                            : 'Publicar',
                        icon: Icons.check_circle_outline_rounded,
                        isLoading: _isPublishing,
                        onPressed: _isPublishing ? null : _publish,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSliders() {
    return FilterSlidersPanel(
      filter: _currentFilter,
      kernelSize: _kernelSize,
      intensity: _intensity,
      onKernelSizeChanged: (next) {
        setState(() {
          _kernelSize = next;
          _processedJob = null;
        });
        _scheduleAutoApplyGpu();
      },
      onIntensityChanged: (next) {
        setState(() {
          _intensity = next;
          _processedJob = null;
        });
        _scheduleAutoApplyGpu();
      },
    );
  }

  /// Hay resultado GPU listo para la imagen actual y se puede comparar.
  bool get _canCompare =>
      _imageBytes != null &&
      !_isProcessingGpu &&
      (_processedJob?.processedImageUrl?.isNotEmpty ?? false);

  Widget _buildCompareWidget() {
    return BeforeAfterCompare(
      original: Image.memory(_imageBytes!, fit: BoxFit.contain),
      result: Image.network(
        _processedJob!.processedImageUrl!,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => Image.memory(_imageBytes!, fit: BoxFit.contain),
      ),
      resultLabel: filterShortLabel(_currentFilter),
    );
  }

  Widget _buildCapturedImageWidget({BoxFit fit = BoxFit.contain}) {
    final processedUrl = _processedJob?.processedImageUrl;
    if (processedUrl != null && processedUrl.isNotEmpty) {
      return Image.network(
        processedUrl,
        fit: fit,
        loadingBuilder: (context, child, progress) {
          if (progress == null) return child;
          return const Center(
            child: CircularProgressIndicator(color: AppColors.gold),
          );
        },
        errorBuilder: (_, _, _) => Image.memory(_imageBytes!, fit: fit),
      );
    }
    return LiveFilterPreview(
      filterCode: _currentFilter.code,
      kernelSize: _kernelSize,
      intensity: _intensity,
      shaderProgram: _liveFilterProgram,
      child: Image.memory(_imageBytes!, fit: fit),
    );
  }

  Widget _circleGlassButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
    double size = 44,
  }) {
    return SizedBox(
      width: size,
      height: size,
      child: IconButton(
        tooltip: tooltip,
        style: IconButton.styleFrom(
          backgroundColor: Colors.black.withValues(alpha: 0.52),
          side: const BorderSide(color: AppColors.borderSubtle),
          foregroundColor: AppColors.champagneLight,
        ),
        icon: Icon(icon, size: size * 0.48),
        onPressed: onPressed,
      ),
    );
  }
}
