import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../data/capture_device.dart';
import '../data/draft_api.dart';
import '../l10n/app_copy.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import 'upload_flow.dart';

class TypeScreen extends StatefulWidget {
  const TypeScreen({
    super.key,
    required this.gateway,
    required this.device,
    this.initialText = '',
  });
  final DraftGateway gateway;
  final CaptureDevice device;
  final String initialText;
  @override
  State<TypeScreen> createState() => _TypeScreenState();
}

class _TypeScreenState extends State<TypeScreen> {
  late final _controller = TextEditingController(text: widget.initialText);
  bool _sending = false;
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _send() {
    if (_sending || _controller.text.trim().isEmpty) return;
    setState(() => _sending = true);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => UploadScreen(
          job: UploadJob.text(_controller.text.trim()),
          gateway: widget.gateway,
          device: widget.device,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: LayoutBuilder(
          builder: (context, bounds) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: bounds.maxHeight),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(AppCopy.back, style: AppTheme.text(14)),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      AppCopy.typeJob,
                      style: AppTheme.text(30, weight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      AppCopy.typeHint,
                      style: AppTheme.text(16, color: AppColors.mutedOnDeep),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      AppCopy.jobCustomerPrices,
                      style: AppTheme.text(14, color: AppColors.mutedOnDeep),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      height: 300,
                      decoration: BoxDecoration(
                        color: AppColors.paper,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: TextField(
                        controller: _controller,
                        expands: true,
                        maxLines: null,
                        minLines: null,
                        keyboardType: TextInputType.multiline,
                        maxLength: 5000,
                        textAlignVertical: TextAlignVertical.top,
                        onChanged: (_) => setState(() {}),
                        style: AppTheme.text(17, color: AppColors.ink),
                        decoration: const InputDecoration(
                          contentPadding: EdgeInsets.all(20),
                          border: InputBorder.none,
                          hintText: 'Describe the job, name and prices',
                        ),
                      ),
                    ),
                    const Spacer(),
                    AppButton(
                      label: AppCopy.makeQuote,
                      onPressed: _sending || _controller.text.trim().isEmpty
                          ? null
                          : _send,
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

class SnapScreen extends StatefulWidget {
  const SnapScreen({
    super.key,
    required this.gateway,
    required this.device,
    this.initialPath,
  });
  final DraftGateway gateway;
  final CaptureDevice device;
  final String? initialPath;
  @override
  State<SnapScreen> createState() => _SnapScreenState();
}

class _SnapScreenState extends State<SnapScreen> {
  bool _picking = false;
  late String? _selected = widget.initialPath;

  Future<void> _pick({required bool camera}) async {
    if (_picking) return;
    setState(() => _picking = true);
    try {
      final path = camera
          ? await widget.device.pickCamera()
          : await widget.device.pickGallery();
      if (path != null && mounted) setState(() => _selected = path);
    } on CapturePermissionDenied {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Camera permission was refused. You can use Gallery.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not prepare image. Try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _send() {
    final path = _selected;
    if (_picking || path == null) return;
    setState(() => _picking = true);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => UploadScreen(
          job: UploadJob.file(path, deleteAfterSuccess: true),
          gateway: widget.gateway,
          device: widget.device,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: LayoutBuilder(
          builder: (context, bounds) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: bounds.maxHeight),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(AppCopy.back, style: AppTheme.text(14)),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      AppCopy.snapPriceList,
                      style: AppTheme.text(29, weight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      AppCopy.makeWritingClear,
                      style: AppTheme.text(16, color: AppColors.mutedOnDeep),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      height: 390,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: AppColors.bright, width: 3),
                      ),
                      child: _selected == null
                          ? const Center(
                              child: Icon(
                                Icons.camera_alt_outlined,
                                color: AppColors.highlight,
                                size: 82,
                              ),
                            )
                          : ClipRRect(
                              borderRadius: BorderRadius.circular(20),
                              child: Image.file(
                                File(_selected!),
                                fit: BoxFit.contain,
                              ),
                            ),
                    ),
                    const Spacer(),
                    if (_selected == null)
                      Row(
                        children: [
                          Expanded(
                            child: AppButton(
                              label: AppCopy.gallery,
                              style: AppButtonStyle.outline,
                              height: 52,
                              onPressed: _picking
                                  ? null
                                  : () => _pick(camera: false),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: AppButton(
                              label: 'Camera',
                              onPressed: _picking
                                  ? null
                                  : () => _pick(camera: true),
                            ),
                          ),
                        ],
                      )
                    else ...[
                      AppButton(
                        label: AppCopy.makeQuote,
                        onPressed: _picking ? null : _send,
                      ),
                      const SizedBox(height: 10),
                      AppButton(
                        label: 'Choose another',
                        style: AppButtonStyle.outline,
                        height: 52,
                        onPressed: _picking ? null : () => _pick(camera: false),
                      ),
                    ],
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
