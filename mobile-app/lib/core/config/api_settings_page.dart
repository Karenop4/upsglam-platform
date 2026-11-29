import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/brand_widgets.dart';
import 'api_config.dart';

/// Capa: Presentation (Core Settings UI)
/// Responsabilidad: Pantalla para visualizar, probar (`/actuator/health`) y
///   actualizar en caliente la URL base del API Gateway.
class ApiSettingsPage extends StatefulWidget {
  final ApiConfig apiConfig;
  final Dio? healthDio;

  const ApiSettingsPage({
    super.key,
    required this.apiConfig,
    this.healthDio,
  });

  @override
  State<ApiSettingsPage> createState() => _ApiSettingsPageState();
}

class _ApiSettingsPageState extends State<ApiSettingsPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _urlController;
  bool _isTesting = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(text: widget.apiConfig.baseUrl);
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  bool get _isBusy => _isTesting || _isSaving;

  Future<void> _testConnection() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final baseUrl = ApiConfig.normalizeAndValidate(_urlController.text);
    final healthUrl = '$baseUrl/actuator/health';

    setState(() => _isTesting = true);
    try {
      final dio = widget.healthDio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 5),
              receiveTimeout: const Duration(seconds: 5),
              headers: const {'Accept': 'application/json'},
            ),
          );

      final response = await dio.get<Object?>(healthUrl);
      if (!mounted) return;

      final data = response.data;
      final status = data is Map ? data['status']?.toString() : null;
      if (response.statusCode == 200) {
        final label = status != null ? '200 OK ($status)' : '200 OK';
        _showSnackBar('Conexión exitosa: $label', isError: false);
      } else {
        _showSnackBar(
          'Respuesta inesperada (${response.statusCode}) en $healthUrl',
          isError: true,
        );
      }
    } on DioException catch (e) {
      if (!mounted) return;
      final status = e.response?.statusCode;
      final detail = status != null
          ? 'HTTP $status'
          : (e.type == DioExceptionType.connectionTimeout ||
                  e.type == DioExceptionType.receiveTimeout)
              ? 'Tiempo de espera agotado'
              : 'No se pudo conectar';
      _showSnackBar('Error al probar $healthUrl: $detail', isError: true);
    } catch (e) {
      if (!mounted) return;
      _showSnackBar('Error inesperado: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() => _isTesting = false);
      }
    }
  }

  Future<void> _saveUrl() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _isSaving = true);
    try {
      await widget.apiConfig.setBaseUrl(_urlController.text);
      if (!mounted) return;
      _urlController.text = widget.apiConfig.baseUrl;
      _showSnackBar(
        'URL guardada: ${widget.apiConfig.baseUrl}',
        isError: false,
      );
    } on ArgumentError catch (e) {
      if (!mounted) return;
      _showSnackBar(e.message.toString(), isError: true);
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  void _showSnackBar(String message, {required bool isError}) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.error : AppColors.success,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('Servidor API'),
      ),
      body: UpsGlamBackdrop(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: ViewfinderCard(
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Conexión al API Gateway',
                          style: textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Emulador Android: http://10.0.2.2:8080\n'
                          'Teléfono en red local: http://192.168.x.x:8080',
                          style: textTheme.bodySmall,
                        ),
                        const SizedBox(height: 20),
                        TextFormField(
                          controller: _urlController,
                          enabled: !_isBusy,
                          keyboardType: TextInputType.url,
                          autocorrect: false,
                          decoration: const InputDecoration(
                            labelText: 'URL Base',
                            hintText: 'http://10.0.2.2:8080',
                            prefixIcon: Icon(Icons.dns_outlined),
                          ),
                          validator: (value) {
                            if (value == null || value.trim().isEmpty) {
                              return 'Ingresa la URL del API Gateway';
                            }
                            try {
                              ApiConfig.normalizeAndValidate(value);
                              return null;
                            } on ArgumentError catch (e) {
                              return e.message.toString();
                            }
                          },
                        ),
                        const SizedBox(height: 20),
                        OutlinedButton.icon(
                          onPressed: _isBusy ? null : _testConnection,
                          icon: _isTesting
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: AppColors.champagneLight,
                                  ),
                                )
                              : const Icon(Icons.health_and_safety_outlined),
                          label: Text(
                            _isTesting
                                ? 'Probando conexión...'
                                : 'Probar conexión',
                          ),
                        ),
                        const SizedBox(height: 12),
                        GoldGradientButton(
                          label: 'Guardar',
                          icon: Icons.save_outlined,
                          isLoading: _isSaving,
                          onPressed: _isBusy ? null : _saveUrl,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
