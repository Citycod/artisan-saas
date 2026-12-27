import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../data/capture_device.dart';
import '../data/draft_api.dart';
import '../data/quote_api.dart';
import '../l10n/app_copy.dart';
import '../navigation/capture_route_observer.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import '../widgets/talk_orb.dart';
import '../widgets/receipt_card.dart';
import 'review_screens.dart';
import 'type_snap_screens.dart';
import 'upload_flow.dart';
import 'quote_screens.dart';

enum HomeVisualState { idle, listening, recorded, printed }

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.initialState = HomeVisualState.idle,
    this.gateway,
    this.device,
    this.quoteGateway,
    this.pdfSharer,
    this.initialRecordingPath,
    this.businessName,
    this.onLogout,
    this.onProfile,
  });
  final HomeVisualState initialState;
  final DraftGateway? gateway;
  final CaptureDevice? device;
  final QuoteGateway? quoteGateway;
  final PdfSharer? pdfSharer;
  final String? initialRecordingPath;
  final String? businessName;
  final Future<void> Function()? onLogout;
  final VoidCallback? onProfile;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with WidgetsBindingObserver, RouteAware {
  late HomeVisualState _state = widget.initialState;
  late final DraftGateway _gateway = widget.gateway ?? HttpDraftGateway();
  late final CaptureDevice _device = widget.device ?? PhoneCaptureDevice();
  late final QuoteGateway _quotes = widget.quoteGateway ?? HttpQuoteGateway();
  late final PdfSharer _sharer = widget.pdfSharer ?? AndroidPdfSharer();
  List<QuoteData>? _recent;
  bool _quotesLoading = true;
  bool _quotesError = false;
  StreamSubscription<double>? _levels;
  double _level = 0;
  late String? _path = widget.initialRecordingPath;
  bool _busy = false;
  bool _appActive = true;
  bool _routeVisible = true;
  ModalRoute<dynamic>? _route;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.gateway == null || widget.quoteGateway != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadRecent());
    } else {
      _quotesLoading = false;
      _recent = [];
    }
  }

  Future<void> _loadRecent() async {
    if (!mounted) return;
    setState(() {
      _quotesLoading = true;
      _quotesError = false;
    });
    try {
      final quotes = await _quotes.list();
      if (mounted) {
        setState(() {
          _recent = quotes.take(2).toList();
          _quotesLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _quotesLoading = false;
          _quotesError = true;
        });
      }
    }
  }

  Future<void> _seeAll() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            MyQuotesScreen(gateway: _quotes, device: _device, sharer: _sharer),
      ),
    );
    if (mounted) _loadRecent();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null && route != _route) {
      captureRouteObserver.unsubscribe(this);
      _route = route;
      captureRouteObserver.subscribe(this, route);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appActive = state == AppLifecycleState.resumed;
    if (!_appActive && _state == HomeVisualState.listening) unawaited(_stop());
  }

  @override
  void didPushNext() {
    _routeVisible = false;
    if (_state == HomeVisualState.listening) unawaited(_stop());
  }

  @override
  void didPopNext() {
    _routeVisible = true;
    if (_state == HomeVisualState.idle) unawaited(_loadRecent());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    captureRouteObserver.unsubscribe(this);
    if (_state == HomeVisualState.listening && !_busy) {
      unawaited(_device.stopRecording());
    }
    _levels?.cancel();
    if (widget.device == null) _device.dispose();
    if (widget.gateway == null && _gateway is HttpDraftGateway) {
      _gateway.dispose();
    }
    if (widget.quoteGateway == null && _quotes is HttpQuoteGateway) {
      _quotes.dispose();
    }
    super.dispose();
  }

  void _notice(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _start() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (_path != null) {
        final previous = _path!;
        _path = null;
        unawaited(
          File(previous).delete().then<void>((_) {}, onError: (Object _) {}),
        );
      }
      await _device.startRecording();
      if (!_appActive || !_routeVisible) {
        _path = await _device.stopRecording();
        if (mounted) setState(() => _state = HomeVisualState.recorded);
        return;
      }
      _levels = _device.microphoneLevel.listen((v) {
        if (mounted) setState(() => _level = v);
      });
      if (mounted) setState(() => _state = HomeVisualState.listening);
    } on CapturePermissionDenied {
      _notice(
        'Microphone permission was refused. You can Type or Snap instead.',
      );
    } catch (_) {
      _notice('Could not start recording. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final path = await _device.stopRecording();
      _levels?.cancel();
      _levels = null;
      if (path == null) {
        throw StateError('No recording');
      }
      if (mounted) {
        setState(() {
          _path = path;
          _state = HomeVisualState.recorded;
        });
      }
    } catch (_) {
      _notice('Could not save recording. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _send() {
    if (_busy || _path == null) return;
    final path = _path!;
    setState(() => _busy = true);
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => UploadScreen(
              job: UploadJob.file(
                path,
                deleteAfterSuccess: true,
                source: UploadSource.voice,
              ),
              gateway: _gateway,
              device: _device,
              onUploaded: () {
                _path = null;
                _state = HomeVisualState.idle;
              },
            ),
          ),
        )
        .then((_) {
          if (mounted) setState(() => _busy = false);
        });
  }

  Future<void> _screenshot() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final path = await _device.pickGallery();
      if (path != null && mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => UploadScreen(
              job: UploadJob.file(path, deleteAfterSuccess: true),
              gateway: _gateway,
              device: _device,
            ),
          ),
        );
      }
    } catch (_) {
      _notice('Could not prepare image. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).height <= 700;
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
                          _Header(
                            businessName: widget.businessName,
                            onLogout: widget.onLogout,
                            onProfile: widget.onProfile,
                          ),
                          SizedBox(height: compact ? 16 : 28),
                          Text(
                            switch (_state) {
                              HomeVisualState.idle => AppCopy.talkTheJob,
                              HomeVisualState.listening => AppCopy.listening,
                              HomeVisualState.recorded => AppCopy.sendPrompt,
                              HomeVisualState.printed => AppCopy.readyPrompt,
                            },
                            textAlign: TextAlign.center,
                            style: AppTheme.text(
                              compact ? 27 : 30,
                              weight: FontWeight.w800,
                            ),
                          ),
                          SizedBox(height: compact ? 10 : 18),
                          TalkOrb(
                            size: math.min(
                              292,
                              math.max(
                                220,
                                bounds.maxHeight * (compact ? .34 : .36),
                              ),
                            ),
                            label: switch (_state) {
                              HomeVisualState.idle => AppCopy.tapToTalk,
                              HomeVisualState.listening => AppCopy.done,
                              _ => AppCopy.saved,
                            },
                            semanticLabel: switch (_state) {
                              HomeVisualState.idle => 'Start recording',
                              HomeVisualState.listening => 'Stop recording',
                              _ => 'Recording saved',
                            },
                            icon: switch (_state) {
                              HomeVisualState.idle => Icons.mic_none_rounded,
                              HomeVisualState.listening => Icons.stop_rounded,
                              _ => null,
                            },
                            recording: _state == HomeVisualState.listening,
                            microphoneLevel: _state == HomeVisualState.listening
                                ? _level
                                : null,
                            onTap: _busy
                                ? null
                                : switch (_state) {
                                    HomeVisualState.idle => _start,
                                    HomeVisualState.listening => _stop,
                                    _ => null,
                                  },
                          ),
                          SizedBox(height: compact ? 8 : 16),
                          if (_state == HomeVisualState.idle)
                            Row(
                              children: [
                                _Chip(
                                  AppCopy.snap,
                                  Icons.camera_alt_outlined,
                                  () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => SnapScreen(
                                        gateway: _gateway,
                                        device: _device,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                _Chip(
                                  AppCopy.type,
                                  Icons.edit_outlined,
                                  () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => TypeScreen(
                                        gateway: _gateway,
                                        device: _device,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                _Chip(
                                  AppCopy.screenshot,
                                  Icons.image_outlined,
                                  _screenshot,
                                ),
                              ],
                            ),
                          if (_state == HomeVisualState.listening) ...[
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: AppColors.surface,
                                borderRadius: BorderRadius.circular(24),
                              ),
                              child: Text(
                                AppCopy.recordingTip,
                                textAlign: TextAlign.center,
                                style: AppTheme.text(
                                  18,
                                  weight: FontWeight.w700,
                                  height: 1.5,
                                ),
                              ),
                            ),
                            SizedBox(
                              height: math.max(30, bounds.maxHeight * .14),
                            ),
                            Text(
                              AppCopy.finishRecording,
                              style: AppTheme.text(
                                14,
                                color: AppColors.mutedOnDeep,
                              ),
                            ),
                          ],
                          if (_state == HomeVisualState.recorded) ...[
                            AppButton(
                              label: AppCopy.hearAm,
                              icon: Icons.play_arrow_rounded,
                              style: AppButtonStyle.outline,
                              onPressed: _busy || _path == null
                                  ? null
                                  : () async {
                                      try {
                                        await _device.play(_path!);
                                      } catch (_) {
                                        _notice('Could not play recording.');
                                      }
                                    },
                            ),
                            const SizedBox(height: 12),
                            AppButton(
                              label: AppCopy.sendAm,
                              style: AppButtonStyle.paper,
                              onPressed: _busy ? null : _send,
                            ),
                            const SizedBox(height: 12),
                            AppButton(
                              label: AppCopy.talkAgain,
                              style: AppButtonStyle.outline,
                              height: 52,
                              onPressed: _busy ? null : _start,
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (_state == HomeVisualState.idle) ...[
                      SizedBox(height: compact ? 8 : 22),
                      const Spacer(),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
                        decoration: const BoxDecoration(
                          color: AppColors.mint,
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(30),
                          ),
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
                                  onPressed: _seeAll,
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
                            const SizedBox(height: 16),
                            if (_quotesLoading)
                              const Center(child: CircularProgressIndicator())
                            else if (_quotesError)
                              TextButton(
                                onPressed: _loadRecent,
                                child: const Text(
                                  'Could not load quotes. Try again',
                                ),
                              )
                            else if (_recent!.isEmpty)
                              Text(
                                'Your quotes will appear here.',
                                style: AppTheme.text(
                                  15,
                                  color: AppColors.muted,
                                ),
                              )
                            else
                              ..._recent!.map(
                                (quote) => Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: QuoteListCard(
                                    quote: quote,
                                    onTap: () async {
                                      await Navigator.of(context).push(
                                        MaterialPageRoute<void>(
                                          builder: (_) => QuoteScreen(
                                            quoteId: quote.id,
                                            gateway: _quotes,
                                            device: _device,
                                            sharer: _sharer,
                                          ),
                                        ),
                                      );
                                      if (mounted) _loadRecent();
                                    },
                                  ),
                                ),
                              ),
                          ],
                        ),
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
}

class _Header extends StatelessWidget {
  const _Header({this.businessName, this.onLogout, this.onProfile});
  final String? businessName;
  final Future<void> Function()? onLogout;
  final VoidCallback? onProfile;
  @override
  Widget build(BuildContext context) {
    final name = businessName?.trim();
    return Row(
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
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'How far,',
                style: AppTheme.text(13, color: AppColors.mutedOnDeep),
              ),
              Text(
                name == null || name.isEmpty ? 'Artisan' : name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.text(16, weight: FontWeight.w800),
              ),
            ],
          ),
        ),
        if (onLogout != null || onProfile != null) ...[
          PopupMenuButton<String>(
            tooltip: 'Account',
            icon: const Icon(
              Icons.account_circle_outlined,
              color: AppColors.paper,
            ),
            onSelected: (value) {
              if (value == 'logout') onLogout!();
              if (value == 'profile') onProfile!();
            },
            itemBuilder: (_) => [
              if (onProfile != null)
                const PopupMenuItem(
                  value: 'profile',
                  child: Text('Your business'),
                ),
              if (onLogout != null)
                const PopupMenuItem(value: 'logout', child: Text('Log out')),
            ],
          ),
        ],
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.label, this.icon, this.onTap);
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

class HomeResultScreen extends StatelessWidget {
  const HomeResultScreen({
    super.key,
    required this.draft,
    required this.gateway,
    required this.device,
  });
  final DraftData draft;
  final DraftGateway gateway;
  final CaptureDevice device;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.of(context).disableAnimations;
    final rows = <ReceiptRow>[
      for (final item in draft.items)
        ReceiptRow(
          item.description ?? 'Item',
          money(item.lineTotal ?? item.amount),
        ),
      if (draft.workmanship != null)
        ReceiptRow('Workmanship', money(draft.workmanship)),
      if (draft.transport != null)
        ReceiptRow('Transport', money(draft.transport)),
    ];
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, bounds) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: bounds.maxHeight),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                child: Column(
                  children: [
                    const _Header(),
                    const SizedBox(height: 26),
                    Text(
                      AppCopy.readyPrompt,
                      style: AppTheme.text(28, weight: FontWeight.w800),
                    ),
                    const SizedBox(height: 22),
                    Container(
                      height: 16,
                      decoration: BoxDecoration(
                        color: AppColors.slot,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: reduced
                          ? Duration.zero
                          : const Duration(milliseconds: 1600),
                      builder: (context, value, child) => ClipRect(
                        child: Align(
                          alignment: Alignment.topCenter,
                          heightFactor: math.max(.01, value),
                          child: child,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: ReceiptCard(
                          customer: draft.customerName ?? 'Customer',
                          rows: rows,
                          total: money(draft.total),
                          isExample: false,
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    AppButton(
                      label: AppCopy.checkAm,
                      onPressed: () => Navigator.of(context).pushReplacement(
                        MaterialPageRoute<void>(
                          builder: (_) => CheckScreen(
                            draft: draft,
                            gateway: gateway,
                            device: device,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    AppButton(
                      label: AppCopy.talkAgain,
                      style: AppButtonStyle.outline,
                      height: 52,
                      onPressed: () =>
                          Navigator.of(context)
                              .popUntil((route) => route.isFirst),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
