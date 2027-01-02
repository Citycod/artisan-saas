import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../data/capture_device.dart';
import '../data/draft_api.dart';
import '../l10n/app_copy.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import 'review_screens.dart';
import 'home_screen.dart';
import 'type_snap_screens.dart';

enum UploadSource { text, image, voice }

class UploadJob {
  const UploadJob.text(this.text)
    : path = null,
      deleteAfterSuccess = false,
      source = UploadSource.text;
  const UploadJob.file(
    this.path, {
    this.deleteAfterSuccess = false,
    this.source = UploadSource.image,
  }) : text = null;
  final String? text;
  final String? path;
  final bool deleteAfterSuccess;
  final UploadSource source;
}

class UploadScreen extends StatefulWidget {
  const UploadScreen({
    super.key,
    required this.job,
    required this.gateway,
    required this.device,
    this.onUploaded,
  });
  final UploadJob job;
  final DraftGateway gateway;
  final CaptureDevice device;
  final VoidCallback? onUploaded;

  @override
  State<UploadScreen> createState() => _UploadScreenState();
}

class _UploadScreenState extends State<UploadScreen> {
  bool _busy = false;
  bool _failed = false;
  UploadFailure _failure = const UploadFailure();
  DraftData? _unheardDraft;

  String get _sourceName => switch (widget.job.source) {
    UploadSource.voice => 'recording',
    UploadSource.image => 'photo',
    UploadSource.text => 'words',
  };

  void _later() {
    final destination = switch (widget.job.source) {
      UploadSource.text => TypeScreen(
        gateway: widget.gateway,
        device: widget.device,
        initialText: widget.job.text!,
      ),
      UploadSource.image => SnapScreen(
        gateway: widget.gateway,
        device: widget.device,
        initialPath: widget.job.path,
      ),
      UploadSource.voice => null,
    };
    if (destination == null) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(
        context,
      ).pushReplacement(MaterialPageRoute<void>(builder: (_) => destination));
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _upload());
  }

  Future<void> _upload() async {
    if (_busy || !mounted) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final draft = widget.job.text != null
          ? await widget.gateway.createText(widget.job.text!)
          : await widget.gateway.createFile(widget.job.path!);
      if (widget.job.source == UploadSource.voice && draft.items.isEmpty) {
        if (mounted) {
          setState(() {
            _busy = false;
            _unheardDraft = draft;
          });
        }
        return;
      }
      _finishWithDraft(draft);
    } on UploadFailure catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _failed = true;
          _failure = error;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _failed = true;
          _failure = const UploadFailure();
        });
      }
    }
  }

  void _finishWithDraft(DraftData draft) {
    if (!mounted) return;
    setState(() => _busy = true);
    if (widget.job.deleteAfterSuccess && widget.job.path != null) {
      unawaited(
        File(widget.job.path!)
            .delete()
            .then<void>((_) {}, onError: (Object _) {}),
      );
    }
    widget.onUploaded?.call();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => draft.questions.isEmpty
            ? HomeResultScreen(
                draft: draft,
                gateway: widget.gateway,
                device: widget.device,
              )
            : MissingScreen(
                draft: draft,
                gateway: widget.gateway,
                device: widget.device,
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _busy ? null : _later,
                  child: Text(AppCopy.back, style: AppTheme.text(14)),
                ),
              ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        Icon(
                          _failed
                              ? Icons.wifi_off_rounded
                              : _unheardDraft != null
                              ? Icons.mic_off_rounded
                              : Icons.receipt_long_rounded,
                          size: 92,
                          color: _failed
                              ? AppColors.focus
                              : AppColors.highlight,
                        ),
                        const SizedBox(height: 22),
                        Text(
                          _failed
                              ? _failure.headline
                              : _unheardDraft != null
                              ? 'Could not hear the job'
                              : AppCopy.workingTitle,
                          textAlign: TextAlign.center,
                          style: AppTheme.text(29, weight: FontWeight.w800),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _failed
                              ? _failure.explanation(_sourceName)
                              : _unheardDraft != null
                              ? 'The recording reached us, but the work and prices did not come through. Your recording is still here. Listen again, record again, or fill the items yourself.'
                              : AppCopy.workingSubtitle,
                          textAlign: TextAlign.center,
                          style: AppTheme.text(
                            16,
                            color: AppColors.mutedOnDeep,
                          ),
                        ),
                        if (!_failed && _unheardDraft == null) ...[
                          const SizedBox(height: 28),
                          const CircularProgressIndicator(
                            color: AppColors.bright,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              if (_unheardDraft != null) ...[
                AppButton(
                  label: AppCopy.hearAm,
                  icon: Icons.play_arrow_rounded,
                  onPressed: () async {
                    try {
                      await widget.device.play(widget.job.path!);
                    } catch (_) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Could not play recording.'),
                          ),
                        );
                      }
                    }
                  },
                ),
                const SizedBox(height: 10),
                AppButton(
                  label: AppCopy.talkAgain,
                  style: AppButtonStyle.outline,
                  height: 52,
                  onPressed: _later,
                ),
                const SizedBox(height: 10),
                AppButton(
                  label: 'Fill am myself',
                  style: AppButtonStyle.outline,
                  height: 52,
                  onPressed: () => _finishWithDraft(_unheardDraft!),
                ),
              ] else if (_failed) ...[
                AppButton(
                  label: AppCopy.retry,
                  onPressed: _busy ? null : _upload,
                ),
                const SizedBox(height: 10),
                AppButton(
                  label: AppCopy.later,
                  style: AppButtonStyle.outline,
                  height: 52,
                  onPressed: _later,
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
