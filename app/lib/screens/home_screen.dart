import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../l10n/app_copy.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import '../widgets/receipt_card.dart';
import '../widgets/talk_orb.dart';

enum HomeVisualState { idle, listening, recorded, printed }

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.initialState = HomeVisualState.idle});

  final HomeVisualState initialState;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late HomeVisualState _state = widget.initialState;

  void _showComingSoon(String feature) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$feature is coming in the capture build.'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final viewport = MediaQuery.sizeOf(context);
    final compact = viewport.height <= 700;
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, bounds) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: bounds.maxHeight),
              child: IntrinsicHeight(
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                      child: Column(
                        children: [
                          const _HomeHeader(),
                          SizedBox(height: compact ? 16 : 28),
                          Text(
                            _title,
                            textAlign: TextAlign.center,
                            style: AppTheme.text(
                              compact ? 27 : 30,
                              weight: FontWeight.w800,
                            ),
                          ),
                          if (_state == HomeVisualState.printed)
                            _printedContent(bounds.maxHeight, compact)
                          else
                            _orbContent(bounds.maxHeight, compact),
                        ],
                      ),
                    ),
                    if (_state == HomeVisualState.idle) ...[
                      SizedBox(height: compact ? 8 : 22),
                      const Spacer(),
                      _QuotesPreview(
                        onSeeAll: () => _showComingSoon('See all'),
                      ),
                    ] else
                      const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String get _title => switch (_state) {
    HomeVisualState.idle => AppCopy.talkTheJob,
    HomeVisualState.listening => AppCopy.listening,
    HomeVisualState.recorded => AppCopy.sendPrompt,
    HomeVisualState.printed => AppCopy.readyPrompt,
  };

  Widget _orbContent(double availableHeight, bool compact) {
    final orbSize = math.min(
      292.0,
      math.max(220.0, availableHeight * (compact ? 0.34 : 0.36)),
    );
    return Column(
      children: [
        SizedBox(height: compact ? 10 : 18),
        TalkOrb(
          size: orbSize,
          label: switch (_state) {
            HomeVisualState.idle => AppCopy.tapToTalk,
            HomeVisualState.listening => AppCopy.done,
            _ => AppCopy.saved,
          },
          semanticLabel: switch (_state) {
            HomeVisualState.idle => 'Preview talk capture',
            HomeVisualState.listening => 'Stop capture preview',
            _ => 'Capture preview saved',
          },
          icon: switch (_state) {
            HomeVisualState.idle => Icons.mic_none_rounded,
            HomeVisualState.listening => Icons.stop_rounded,
            _ => null,
          },
          recording: _state == HomeVisualState.listening,
          onTap: _state == HomeVisualState.idle
              ? () => setState(() => _state = HomeVisualState.listening)
              : _state == HomeVisualState.listening
              ? () => setState(() => _state = HomeVisualState.recorded)
              : null,
        ),
        SizedBox(height: compact ? 8 : 16),
        if (_state == HomeVisualState.idle) ...[
          Row(
            children: [
              _CaptureChip(
                'Snap',
                Icons.camera_alt_outlined,
                () => _showComingSoon('Snap'),
              ),
              const SizedBox(width: 8),
              _CaptureChip(
                'Type',
                Icons.edit_outlined,
                () => _showComingSoon('Type'),
              ),
              const SizedBox(width: 8),
              _CaptureChip(
                'Screenshot',
                Icons.image_outlined,
                () => _showComingSoon('Screenshot'),
              ),
            ],
          ),
        ],
        if (_state == HomeVisualState.listening) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Text(
              AppCopy.recordingTip,
              textAlign: TextAlign.center,
              style: AppTheme.text(18, weight: FontWeight.w700, height: 1.5),
            ),
          ),
          SizedBox(height: math.max(40, availableHeight * 0.18)),
          Text(
            AppCopy.finishRecording,
            textAlign: TextAlign.center,
            style: AppTheme.text(14, color: AppColors.mutedOnDeep),
          ),
          const SizedBox(height: 8),
          const _PreviewLabel(),
        ],
        if (_state == HomeVisualState.recorded) ...[
          AppButton(
            label: 'Hear am',
            icon: Icons.play_arrow_rounded,
            style: AppButtonStyle.outline,
            onPressed: () => _showComingSoon('Playback'),
          ),
          const SizedBox(height: 12),
          AppButton(
            label: AppCopy.sendAm,
            style: AppButtonStyle.paper,
            onPressed: () => setState(() => _state = HomeVisualState.printed),
          ),
          const SizedBox(height: 12),
          AppButton(
            label: AppCopy.talkAgain,
            style: AppButtonStyle.outline,
            height: 52,
            onPressed: () => setState(() => _state = HomeVisualState.idle),
          ),
          const SizedBox(height: 10),
          const _PreviewLabel(),
        ],
      ],
    );
  }

  Widget _printedContent(double availableHeight, bool compact) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return Column(
      children: [
        SizedBox(height: compact ? 12 : 20),
        Container(
          height: 16,
          decoration: BoxDecoration(
            color: AppColors.slot,
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 1600),
          curve: const _StepCurve(),
          builder: (context, value, child) => ClipRect(
            child: Align(
              alignment: Alignment.topCenter,
              heightFactor: math.max(0.01, value),
              child: child,
            ),
          ),
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12),
            child: ReceiptCard(
              customer: 'Mr A',
              isExample: true,
              rows: [
                ReceiptRow('Cabinets and wood', '₦3,900,000'),
                ReceiptRow('Fittings', '₦500,000'),
                ReceiptRow('Workmanship', '₦500,000'),
                ReceiptRow('Transport', '₦100,000'),
              ],
              total: '₦5,000,000',
            ),
          ),
        ),
        SizedBox(
          height: math.max(24, availableHeight * (compact ? 0.12 : 0.19)),
        ),
        AppButton(
          label: AppCopy.checkAm,
          onPressed: () => _showComingSoon('Check'),
        ),
        const SizedBox(height: 12),
        AppButton(
          label: AppCopy.talkAgain,
          style: AppButtonStyle.outline,
          height: 52,
          onPressed: () => setState(() => _state = HomeVisualState.idle),
        ),
        const SizedBox(height: 10),
        const _PreviewLabel(),
      ],
    );
  }
}

class _StepCurve extends Curve {
  const _StepCurve();
  @override
  double transformInternal(double t) => (t * 14).floor() / 14;
}

class _HomeHeader extends StatelessWidget {
  const _HomeHeader();
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 48,
        height: 48,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          color: AppColors.highlight,
          shape: BoxShape.circle,
        ),
        child: Text('You', style: AppTheme.text(13, color: AppColors.deep)),
      ),
      const SizedBox(width: 12),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'How far,',
            style: AppTheme.text(13, color: AppColors.mutedOnDeep),
          ),
          Text('Artisan', style: AppTheme.text(16, weight: FontWeight.w800)),
        ],
      ),
    ],
  );
}

class _CaptureChip extends StatelessWidget {
  const _CaptureChip(this.label, this.icon, this.onTap);
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Expanded(
    child: Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(28),
      child: InkWell(
        borderRadius: BorderRadius.circular(28),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  children: [
                    Icon(icon, size: 18, color: AppColors.paper),
                    const SizedBox(width: 5),
                    Text(
                      label,
                      maxLines: 1,
                      style: AppTheme.text(13, weight: FontWeight.w700),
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

class _QuotesPreview extends StatelessWidget {
  const _QuotesPreview({required this.onSeeAll});
  final VoidCallback onSeeAll;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
    decoration: const BoxDecoration(
      color: AppColors.mint,
      borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
    ),
    child: Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                AppCopy.yourQuotes,
                style: AppTheme.text(
                  17,
                  weight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
            ),
            TextButton(
              onPressed: onSeeAll,
              child: Text(
                AppCopy.seeAll,
                style: AppTheme.text(
                  14,
                  weight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Stack(
          children: [
            Positioned(
              left: 8,
              right: 8,
              top: 0,
              child: Transform.rotate(
                angle: -0.025,
                child: Container(
                  height: 100,
                  decoration: BoxDecoration(
                    color: AppColors.highlight,
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 9),
              child: ClipPath(
                clipper: const _QuoteTornEdge(),
                child: Container(
                  width: double.infinity,
                  color: AppColors.paper,
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Mrs Adeyemi',
                              style: AppTheme.text(
                                14,
                                weight: FontWeight.w800,
                                color: AppColors.ink,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.highlight,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              'Sent',
                              style: AppTheme.text(
                                11,
                                weight: FontWeight.w800,
                                color: AppColors.deep,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        'Kitchen cabinets',
                        style: AppTheme.text(12, color: AppColors.muted),
                      ),
                      const SizedBox(height: 9),
                      Container(height: 1, color: AppColors.line),
                      const SizedBox(height: 8),
                      Text(
                        '₦5,000,000',
                        style: AppTheme.text(
                          23,
                          weight: FontWeight.w800,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 9),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          decoration: BoxDecoration(
            color: AppColors.paper,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Mr Okafor · Wardrobe',
                  style: AppTheme.text(
                    12,
                    weight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
              ),
              Text(
                '₦850,000',
                style: AppTheme.text(
                  13,
                  weight: FontWeight.w800,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _QuoteTornEdge extends CustomClipper<Path> {
  const _QuoteTornEdge();
  @override
  Path getClip(Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height - 6);
    for (double x = size.width; x > 0; x -= 10) {
      path.lineTo((x - 5).clamp(0, size.width), size.height);
      path.lineTo((x - 10).clamp(0, size.width), size.height - 6);
    }
    return path..close();
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

class _PreviewLabel extends StatelessWidget {
  const _PreviewLabel();
  @override
  Widget build(BuildContext context) => Text(
    'Design preview · no recording or quote saved',
    textAlign: TextAlign.center,
    style: AppTheme.text(12, color: AppColors.mutedOnDeep),
  );
}
