import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../l10n/app_copy.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import '../widgets/talk_orb.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.onStart});
  final VoidCallback onStart;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with WidgetsBindingObserver {
  static const _greetings = [
    'How far!',
    'Ẹ káàbọ̀',
    'Sannu da zuwa',
    'Nnọọ',
    'Welcome',
  ];
  Timer? _timer;
  int _greeting = 0;
  bool _appActive = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _appActive = lifecycle == null || lifecycle == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateGreetingTimer();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appActive = state == AppLifecycleState.resumed;
    _updateGreetingTimer();
  }

  void _updateGreetingTimer() {
    _timer?.cancel();
    _timer = null;
    if (_appActive &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.of(context).disableAnimations) {
      _timer = Timer.periodic(const Duration(seconds: 2), (_) {
        if (mounted) {
          setState(() => _greeting = (_greeting + 1) % _greetings.length);
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
              child: Column(
                children: [
                  SizedBox(
                    height: math.max(300, constraints.maxHeight * 0.51),
                    child: Stack(
                      children: [
                        const Positioned(
                          top: 0,
                          left: 0,
                          child: _TradeBubble('Carpenter'),
                        ),
                        const Positioned(
                          top: 32,
                          right: 0,
                          child: _TradeBubble('Tailor'),
                        ),
                        const Positioned(
                          bottom: 30,
                          left: 0,
                          child: _TradeBubble('Welder'),
                        ),
                        const Positioned(
                          bottom: 10,
                          right: 0,
                          child: _TradeBubble('Plumber'),
                        ),
                        Center(
                          child: TalkOrb(
                            size: 190,
                            icon: Icons.mic_none_rounded,
                            label: '',
                            semanticLabel: 'Artisan Quote logo',
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    AppCopy.talkYourJob,
                    textAlign: TextAlign.center,
                    style: AppTheme.text(36, weight: FontWeight.w800),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: AppColors.highlight,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      AppCopy.getYourQuote,
                      textAlign: TextAlign.center,
                      style: AppTheme.text(
                        36,
                        weight: FontWeight.w800,
                        color: AppColors.deep,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    AppCopy.forEveryArtisan,
                    style: AppTheme.text(16, color: AppColors.mutedOnDeep),
                  ),
                  const SizedBox(height: 50),
                  Text(
                    _greetings[_greeting],
                    key: const Key('splash_greeting'),
                    style: AppTheme.text(
                      26,
                      weight: FontWeight.w800,
                      color: AppColors.bright,
                    ),
                  ),
                  const SizedBox(height: 42),
                  AppButton(label: AppCopy.start, onPressed: widget.onStart),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _TradeBubble extends StatelessWidget {
  const _TradeBubble(this.trade);
  final String trade;

  @override
  Widget build(BuildContext context) => Container(
    width: 96,
    height: 96,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: AppColors.surface,
      shape: BoxShape.circle,
      border: Border.all(color: AppColors.bright, width: 3),
    ),
    child: Text(
      trade,
      style: AppTheme.text(
        13,
        weight: FontWeight.w700,
        color: AppColors.highlight,
      ),
    ),
  );
}

class StoryScreen extends StatelessWidget {
  const StoryScreen({
    super.key,
    required this.index,
    required this.onNext,
    required this.onSkip,
  });
  final int index;
  final VoidCallback onNext;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final subtitle = [
      AppCopy.storyOneSubtitle,
      AppCopy.storyTwoSubtitle,
      AppCopy.storyThreeSubtitle,
    ][index];
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: onSkip,
                  child: Text(
                    AppCopy.skip,
                    style: AppTheme.text(
                      15,
                      weight: FontWeight.w700,
                      color: AppColors.highlight,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      const SizedBox(height: 10),
                      _StoryHeadline(index: index),
                      const SizedBox(height: 10),
                      Text(
                        subtitle,
                        textAlign: TextAlign.center,
                        style: AppTheme.text(16, color: AppColors.mutedOnDeep),
                      ),
                      const SizedBox(height: 24),
                      _StoryIllustration(
                        index: index,
                        height: index == 2
                            ? math.max(205, math.min(270, size.height * 0.31))
                            : math.max(290, size.height * 0.54),
                      ),
                      if (index == 2) ...[
                        const SizedBox(height: 12),
                        const _SmallReceipt(),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  ...List.generate(
                    3,
                    (i) => Container(
                      width: i == index ? 28 : 8,
                      height: 8,
                      margin: const EdgeInsets.only(right: 6),
                      decoration: BoxDecoration(
                        color: i == index
                            ? AppColors.bright
                            : AppColors.outlineOnDeep,
                        borderRadius: BorderRadius.circular(20),
                      ),
                    ),
                  ),
                  const Spacer(),
                  SizedBox(
                    width: index == 2 ? 180 : 108,
                    child: AppButton(
                      label: index == 2 ? AppCopy.makeWeStart : AppCopy.next,
                      onPressed: onNext,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StoryIllustration extends StatelessWidget {
  const _StoryIllustration({required this.index, required this.height});
  final int index;
  final double height;

  @override
  Widget build(BuildContext context) {
    final photo = [
      'assets/photos/carpenter-generated.png',
      'assets/photos/tailor-generated.png',
      'assets/photos/welder-generated.png',
    ][index];
    return SizedBox(
      height: height,
      width: double.infinity,
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipPath(
              clipper: const _ArchClipper(),
              child: Image.asset(
                photo,
                fit: BoxFit.cover,
                alignment: index == 0 ? Alignment.centerLeft : Alignment.center,
              ),
            ),
          ),
          if (index == 0) ...[
            const Positioned(
              left: 14,
              bottom: 100,
              child: _Bubble('"Kitchen na 5 million"'),
            ),
            const Positioned(
              right: 14,
              bottom: 20,
              child: _Bubble('No breakdown?'),
            ),
          ],
          if (index == 1)
            const Positioned(left: 14, bottom: 24, child: _StoryWaveform()),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
    decoration: BoxDecoration(
      color: AppColors.paper,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Text(
      text,
      style: AppTheme.text(14, weight: FontWeight.w800, color: AppColors.ink),
    ),
  );
}

class _StoryHeadline extends StatelessWidget {
  const _StoryHeadline({required this.index});
  final int index;

  @override
  Widget build(BuildContext context) {
    final style = AppTheme.text(30, weight: FontWeight.w800, height: 1.16);
    final pillStyle = AppTheme.text(
      30,
      weight: FontWeight.w800,
      color: AppColors.deep,
    );
    Widget pill(String value) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: AppColors.highlight,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Text(value, style: pillStyle),
    );
    return Column(
      children: switch (index) {
        0 => [
          Text('Your work fine.', style: style),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              children: [
                Text('Make your ', style: style),
                pill('quote'),
              ],
            ),
          ),
          Text('fine too.', style: style),
        ],
        1 => [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              children: [
                pill('Sọ̀rọ̀,'),
                Text(' a ó kọ ọ́ sílẹ̀.', style: style),
              ],
            ),
          ),
        ],
        _ => [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('Zigara onye ahịa gị na', style: style),
          ),
          pill('WhatsApp.'),
        ],
      },
    );
  }
}

class _ArchClipper extends CustomClipper<Path> {
  const _ArchClipper();
  @override
  Path getClip(Size size) {
    final radius = size.width / 2;
    return Path()
      ..moveTo(0, radius)
      ..arcToPoint(Offset(size.width, radius), radius: Radius.circular(radius))
      ..lineTo(size.width, size.height - 28)
      ..quadraticBezierTo(size.width, size.height, size.width - 28, size.height)
      ..lineTo(28, size.height)
      ..quadraticBezierTo(0, size.height, 0, size.height - 28)
      ..close();
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

class _SmallReceipt extends StatelessWidget {
  const _SmallReceipt();
  @override
  Widget build(BuildContext context) => Container(
    width: 270,
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
    decoration: BoxDecoration(
      color: AppColors.paper,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      children: [
        for (final row in const [
          ('Cabinets, wood', '₦3,900,000'),
          ('Fittings', '₦500,000'),
          ('Workmanship', '₦500,000'),
          ('Transport', '₦100,000'),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    row.$1,
                    style: AppTheme.text(11, color: AppColors.ink),
                  ),
                ),
                Text(
                  row.$2,
                  style: AppTheme.text(
                    11,
                    weight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
              ],
            ),
          ),
        const Divider(color: AppColors.line),
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            '₦5,000,000',
            style: AppTheme.text(
              22,
              weight: FontWeight.w800,
              color: AppColors.primary,
            ),
          ),
        ),
      ],
    ),
  );
}

class _StoryWaveform extends StatefulWidget {
  const _StoryWaveform();
  @override
  State<_StoryWaveform> createState() => _StoryWaveformState();
}

class _StoryWaveformState extends State<_StoryWaveform>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;
  bool _active = true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    _sync();
  }

  void _sync() {
    final run =
        _active &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.of(context).disableAnimations;
    if (run && !_controller.isAnimating) _controller.repeat();
    if (!run && _controller.isAnimating) _controller.stop();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.paper,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => SizedBox(
            height: 54,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: List.generate(7, (i) {
                final height =
                    14 +
                    19 *
                        (1 +
                            math.sin(
                              _controller.value * 2 * math.pi + i * 0.9,
                            )) /
                        2;
                return Container(
                  width: 7,
                  height: height,
                  margin: const EdgeInsets.only(right: 5),
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(5),
                  ),
                );
              }),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Yoruba + Pidgin + English',
          style: AppTheme.text(
            13,
            weight: FontWeight.w800,
            color: AppColors.ink,
          ),
        ),
      ],
    ),
  );
}
