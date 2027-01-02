import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../data/capture_device.dart';
import '../data/draft_api.dart';
import '../data/quote_api.dart';
import '../data/naira_input.dart';
import '../l10n/app_copy.dart';
import '../navigation/capture_route_observer.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import 'quote_screens.dart';

const _removeItem = _RemoveItem();

String _uploadMessage(Object error, [String source = 'words']) =>
    error is UploadFailure ? error.messageFor(source) : AppCopy.uploadFailed;

class _RemoveItem {
  const _RemoveItem();
}

Future<int?> choosePriceLine(BuildContext context, List<DraftItem> items) =>
    showModalBottomSheet<int>(
      context: context,
      backgroundColor: AppColors.paper,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                'Choose line to fix',
                style: AppTheme.text(
                  22,
                  color: AppColors.ink,
                  weight: FontWeight.w800,
                ),
              ),
            ),
            for (final entry in items.asMap().entries)
              ListTile(
                title: Text(
                  entry.value.description ?? 'Item ${entry.key + 1}',
                  style: AppTheme.text(16, color: AppColors.ink),
                ),
                subtitle: Text(
                  money(entry.value.lineTotal ?? entry.value.amount),
                ),
                onTap: () => Navigator.of(sheet).pop(entry.key),
              ),
          ],
        ),
      ),
    );

String money(int? value) => value == null
    ? '—'
    : '₦${value.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',')}';

class CheckScreen extends StatefulWidget {
  const CheckScreen({
    super.key,
    required this.draft,
    required this.gateway,
    required this.device,
  });
  final DraftData draft;
  final DraftGateway gateway;
  final CaptureDevice device;
  @override
  State<CheckScreen> createState() => _CheckScreenState();
}

class _CheckScreenState extends State<CheckScreen>
    with WidgetsBindingObserver, RouteAware {
  late DraftData _draft = widget.draft;
  bool _busy = false;
  String? _message;
  bool _recording = false;
  bool _appActive = true;
  bool _routeVisible = true;
  String? _voicePath;
  ModalRoute<dynamic>? _route;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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
    if (!_appActive && _recording) unawaited(_holdVoice());
  }

  @override
  void didPushNext() {
    _routeVisible = false;
    if (_recording) unawaited(_holdVoice());
  }

  @override
  void didPopNext() {
    _routeVisible = true;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    captureRouteObserver.unsubscribe(this);
    if (_recording) unawaited(widget.device.stopRecording());
    super.dispose();
  }

  Future<void> _holdVoice() async {
    if (!_recording) return;
    _recording = false;
    try {
      final path = await widget.device.stopRecording();
      if (mounted) {
        setState(() {
          _voicePath = path;
          _message = 'Recording saved. Send it when ready.';
        });
      }
    } catch (_) {
      if (mounted) setState(() => _message = 'Could not save recording.');
    }
  }

  Future<void> _sendVoice(String path) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final next = await widget.gateway.answerFile(_draft.id, path);
      try {
        await File(path).delete();
      } catch (_) {}
      if (mounted) {
        setState(() {
          _draft = next;
          _voicePath = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() => _message = _uploadMessage(error, 'recording'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changeByVoice() async {
    if (_busy) return;
    if (!_recording) {
      setState(() => _busy = true);
      try {
        await widget.device.startRecording();
        if (mounted) setState(() => _recording = true);
        if (!_appActive || !_routeVisible) await _holdVoice();
      } on CapturePermissionDenied {
        if (mounted) {
          setState(
            () => _message =
                'Microphone permission was refused. Tap a line to edit.',
          );
        }
      } catch (_) {
        if (mounted) setState(() => _message = 'Could not start recording.');
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    } else {
      _recording = false;
      final path = await widget.device.stopRecording();
      if (path != null) {
        _voicePath = path;
        await _sendVoice(path);
      }
    }
  }

  Future<void> _update(Map<String, dynamic> fields) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final updated = await widget.gateway.patch(_draft.id, fields);
      if (mounted) setState(() => _draft = updated);
    } catch (error) {
      if (mounted) setState(() => _message = _uploadMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirm() async {
    if (_busy || !_draft.ready || _draft.questions.isNotEmpty) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final quote = await widget.gateway.confirmWithDetails(_draft.id);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => SuccessScreen(
            number: quote.number,
            quoteId: quote.id,
            device: widget.device,
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _message = _uploadMessage(error);
        });
      }
    }
  }

  Future<void> _edit(
    String title,
    String value,
    Future<Map<String, dynamic>> Function(String) fields, {
    TextInputType keyboard = TextInputType.text,
  }) async {
    final answer = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.paper,
      builder: (_) => _EditSheet(
        title: title,
        value: value,
        keyboard: keyboard,
        moneyField: keyboard == TextInputType.number,
      ),
    );
    if (answer != null) await _update(await fields(answer));
  }

  Future<void> _editItem(int index) async {
    final item = _draft.items[index];
    final result = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.paper,
      builder: (_) => _ItemSheet(item: item),
    );
    if (result == null) return;
    final items = [..._draft.items];
    if (result == _removeItem) {
      items.removeAt(index);
    } else {
      items[index] = result as DraftItem;
    }
    await _update({'items': items.map((e) => e.toJson()).toList()});
  }

  Future<void> _fixPrice() async {
    final index = await choosePriceLine(context, _draft.items);
    if (index != null && mounted) await _editItem(index);
  }

  Future<void> _speak() async {
    final total = _draft.total;
    if (total == null) return;
    try {
      await widget.device.speakTotal(total);
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _message = 'No English speech voice is available on this device.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          _TopBar(
            title: AppCopy.checkTitle,
            onBack: () => Navigator.of(context).pop(),
            designCheck: true,
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              children: [
                Text(
                  AppCopy.checkHint,
                  style: AppTheme.text(15, color: AppColors.mutedOnDeep),
                ),
                const SizedBox(height: 18),
                _LightCard(
                  children: [
                    _EditableRow(
                      label: 'Customer',
                      value: _draft.customerName ?? 'Add customer name',
                      onTap: () => _edit(
                        'Customer name',
                        _draft.customerName ?? '',
                        (v) async => {'customer_name': v},
                      ),
                    ),
                    _EditableRow(
                      label: 'Customer address',
                      stacked: true,
                      value: _draft.customerAddress?.isNotEmpty == true
                          ? _draft.customerAddress!
                          : 'Add address',
                      onTap: () => _edit(
                        'Customer address',
                        _draft.customerAddress ?? '',
                        (v) async => {
                          'customer_address': v.trim().isEmpty
                              ? null
                              : v.trim(),
                        },
                      ),
                    ),
                    _EditableRow(
                      label: 'Project title',
                      stacked: true,
                      value: _draft.projectTitle?.isNotEmpty == true
                          ? _draft.projectTitle!
                          : 'Add project title',
                      onTap: () => _edit(
                        'Project title',
                        _draft.projectTitle ?? '',
                        (v) async => {
                          'project_title': v.trim().isEmpty ? null : v.trim(),
                        },
                      ),
                    ),
                    ..._draft.items.asMap().entries.map(
                      (entry) => _EditableRow(
                        label:
                            entry.value.description ?? 'Item ${entry.key + 1}',
                        value: money(
                          entry.value.lineTotal ?? entry.value.amount,
                        ),
                        subtitle: [
                          if (entry.value.quantity != null)
                            '${entry.value.quantity} ${entry.value.unit ?? ''}'
                                .trim(),
                          if (entry.value.detail?.isNotEmpty == true)
                            entry.value.detail!,
                        ].join(' · '),
                        onTap: () => _editItem(entry.key),
                      ),
                    ),
                    _EditableRow(
                      label: 'Workmanship',
                      value: money(_draft.workmanship),
                      onTap: () => _edit(
                        'Workmanship',
                        _draft.workmanship?.toString() ?? '',
                        (v) async => {
                          'workmanship': v.trim().isEmpty ? null : int.parse(v),
                        },
                        keyboard: TextInputType.number,
                      ),
                    ),
                    _EditableRow(
                      label: 'Transport',
                      value: money(_draft.transport),
                      onTap: () => _edit(
                        'Transport',
                        _draft.transport?.toString() ?? '',
                        (v) async => {
                          'transport': v.trim().isEmpty ? null : int.parse(v),
                        },
                        keyboard: TextInputType.number,
                      ),
                    ),
                    _EditableRow(
                      label: 'Materials and finish',
                      stacked: true,
                      value: _draft.materialsAndFinish.join(', ').isEmpty
                          ? 'Add details'
                          : _draft.materialsAndFinish.join(', '),
                      onTap: () => _edit(
                        'Materials and finish',
                        _draft.materialsAndFinish.join(', '),
                        (v) async => {
                          'materials_and_finish': v
                              .split(',')
                              .map((e) => e.trim())
                              .where((e) => e.isNotEmpty)
                              .toList(),
                        },
                      ),
                    ),
                    _EditableRow(
                      label: 'Add item',
                      stacked: true,
                      value: 'Add another job line',
                      onTap: () async {
                        final result = await showModalBottomSheet<DraftItem>(
                          context: context,
                          isScrollControlled: true,
                          backgroundColor: AppColors.paper,
                          builder: (_) => const _ItemSheet(
                            canDelete: false,
                            item: DraftItem(
                              description: null,
                              quantity: null,
                              unit: null,
                              unitPrice: null,
                              amount: null,
                            ),
                          ),
                        );
                        if (result != null) {
                          await _update({
                            'items': [
                              ..._draft.items,
                              result,
                            ].map((e) => e.toJson()).toList(),
                          });
                        }
                      },
                    ),
                    const Divider(),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                AppCopy.total,
                                style: AppTheme.text(
                                  14,
                                  color: AppColors.muted,
                                ),
                              ),
                              Text(
                                money(_draft.total),
                                style: AppTheme.text(
                                  30,
                                  weight: FontWeight.w800,
                                  color: AppColors.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: _speak,
                          tooltip: 'Hear total',
                          icon: const Icon(
                            Icons.volume_up_rounded,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (_draft.statedTotal != null &&
                    _draft.total != null &&
                    _draft.statedTotal != _draft.total) ...[
                  _Notice(
                    title:
                        'The stated total differs from the calculated total.',
                    detail:
                        '${money(_draft.statedTotal)} stated · ${money(_draft.total)} calculated',
                  ),
                  const SizedBox(height: 8),
                  AppButton(
                    label: AppCopy.useCalculatedTotal,
                    height: 50,
                    onPressed: _busy
                        ? null
                        : () => _update({'stated_total': _draft.total}),
                  ),
                  const SizedBox(height: 8),
                  AppButton(
                    label: AppCopy.fixPrice,
                    height: 50,
                    style: AppButtonStyle.outline,
                    onPressed: _busy || _draft.items.isEmpty ? null : _fixPrice,
                  ),
                ],
                if (_draft.questions.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  ..._draft.questions.map((q) => _Notice(title: q.message)),
                  AppButton(
                    label: AppCopy.saveAnswer,
                    onPressed: () => Navigator.of(context).pushReplacement(
                      MaterialPageRoute<void>(
                        builder: (_) => MissingScreen(
                          draft: _draft,
                          gateway: widget.gateway,
                          device: widget.device,
                        ),
                      ),
                    ),
                  ),
                ],
                if (_draft.suggestions.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    AppCopy.suggestions,
                    style: AppTheme.text(17, weight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  ..._draft.suggestions.map((s) => _Notice(title: s.message)),
                ],
                if (_message != null)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      _message!,
                      style: AppTheme.text(15, color: AppColors.focus),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
            child: Column(
              children: [
                AppButton(
                  label: AppCopy.correct,
                  onPressed:
                      _busy || !_draft.ready || _draft.questions.isNotEmpty
                      ? null
                      : _confirm,
                ),
                const SizedBox(height: 8),
                AppButton(
                  label: _recording
                      ? 'Stop and send change'
                      : AppCopy.changeByVoice,
                  style: AppButtonStyle.outline,
                  height: 52,
                  onPressed: _busy ? null : _changeByVoice,
                ),
                if (_voicePath != null) ...[
                  const SizedBox(height: 8),
                  AppButton(
                    label: 'Retry voice change',
                    height: 52,
                    onPressed: _busy ? null : () => _sendVoice(_voicePath!),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class MissingScreen extends StatefulWidget {
  const MissingScreen({
    super.key,
    required this.draft,
    required this.gateway,
    required this.device,
  });
  final DraftData draft;
  final DraftGateway gateway;
  final CaptureDevice device;
  @override
  State<MissingScreen> createState() => _MissingScreenState();
}

class _MissingScreenState extends State<MissingScreen>
    with WidgetsBindingObserver, RouteAware {
  late DraftData _draft = widget.draft;
  final _answer = TextEditingController();
  bool _busy = false;
  bool _recording = false;
  String? _answerPath;
  String? _message;
  bool _appActive = true;
  bool _routeVisible = true;
  ModalRoute<dynamic>? _route;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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
    if (!_appActive && _recording) unawaited(_pauseRecording());
  }

  @override
  void didPushNext() {
    _routeVisible = false;
    if (_recording) unawaited(_pauseRecording());
  }

  @override
  void didPopNext() {
    _routeVisible = true;
  }

  Future<void> _pauseRecording() async {
    if (!_recording) return;
    _recording = false;
    try {
      final path = await widget.device.stopRecording();
      if (mounted) {
        setState(() {
          _answerPath = path;
          _message = path == null
              ? 'Could not save recording.'
              : 'Recording saved. Retry voice answer.';
        });
      }
    } catch (_) {
      if (mounted) setState(() => _message = 'Could not save recording.');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    captureRouteObserver.unsubscribe(this);
    if (_recording) unawaited(widget.device.stopRecording());
    _answer.dispose();
    super.dispose();
  }

  Future<void> _submit(Future<DraftData> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final next = await action();
      if (!mounted) return;
      if (next.questions.isEmpty) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => CheckScreen(
              draft: next,
              gateway: widget.gateway,
              device: widget.device,
            ),
          ),
        );
      } else {
        setState(() {
          final sameQuestion =
              _draft.questions.isNotEmpty &&
              next.questions.first.field == _draft.questions.first.field &&
              next.questions.first.message == _draft.questions.first.message;
          _draft = next;
          if (sameQuestion) {
            _message =
                'I still need this answer. Try again or tap Fill am myself.';
          } else {
            _answer.clear();
          }
        });
      }
    } on UnresolvedAnswer {
      if (mounted) {
        setState(
          () => _message =
              'I could not place that answer. Try again or tap Fill am myself.',
        );
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _message = _uploadMessage(
            error,
            _answerPath != null ? 'recording' : 'words',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<DraftData> _sendAnswerFile(String path) async {
    final updated = await widget.gateway.answerFile(
      _draft.id,
      path,
      _draft.questions.first.field,
    );
    try {
      await File(path).delete();
    } catch (_) {}
    _answerPath = null;
    return updated;
  }

  Future<void> _voice() async {
    if (_busy) return;
    if (!_recording) {
      setState(() => _busy = true);
      try {
        await widget.device.startRecording();
        if (mounted) setState(() => _recording = true);
        if (!_appActive || !_routeVisible) await _pauseRecording();
      } on CapturePermissionDenied {
        if (mounted) {
          setState(
            () => _message =
                'Microphone permission was refused. Type your answer.',
          );
        }
      } catch (_) {
        if (mounted) setState(() => _message = 'Could not start recording.');
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    } else {
      setState(() => _recording = false);
      final path = await widget.device.stopRecording();
      if (path == null) return;
      _answerPath = path;
      await _submit(() => _sendAnswerFile(path));
    }
  }

  Future<String?> _manualField() => showModalBottomSheet<String>(
    context: context,
    backgroundColor: AppColors.paper,
    builder: (sheet) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              'Where does this belong?',
              style: AppTheme.text(
                22,
                color: AppColors.ink,
                weight: FontWeight.w800,
              ),
            ),
          ),
          for (final (field, label) in [
            ('item', 'Job item'),
            ('customer_name', 'Customer name'),
            ('customer_address', 'Customer address'),
            ('project_title', 'Project title'),
            ('workmanship', 'Workmanship'),
            ('transport', 'Transport'),
            ('materials_and_finish', 'Materials and finish'),
            ('ignore', 'I checked this note; ignore it'),
          ])
            ListTile(
              title: Text(
                label,
                style: AppTheme.text(16, color: AppColors.ink),
              ),
              onTap: () => Navigator.of(sheet).pop(field),
            ),
        ],
      ),
    ),
  );

  Future<void> _manual() async {
    if (_busy || _draft.questions.isEmpty) return;
    final question = _draft.questions.first;
    var field = question.field;
    final unclear = [..._draft.unclear];
    final unclearIndex = field.startsWith('unclear.')
        ? int.tryParse(field.split('.')[1])
        : null;
    if (unclearIndex != null) {
      final selected = await _manualField();
      if (selected == null || !mounted) return;
      field = selected;
      if (unclearIndex >= unclear.length) {
        if (mounted) {
          setState(() => _message = 'This note is no longer available.');
        }
        return;
      }
      unclear.removeAt(unclearIndex);
    }
    final patch = <String, dynamic>{};
    if (unclearIndex != null) patch['unclear'] = unclear;
    if (field == 'ignore') {
      await _submit(() => widget.gateway.patch(_draft.id, patch));
      return;
    }
    if (field == 'items' || field == 'item' || field.startsWith('items.')) {
      final match = RegExp(r'^items\.(\d+)').firstMatch(field);
      final index = match == null ? null : int.tryParse(match.group(1)!);
      final existing = index != null && index < _draft.items.length
          ? _draft.items[index]
          : null;
      final item = await showModalBottomSheet<DraftItem>(
        context: context,
        isScrollControlled: true,
        backgroundColor: AppColors.paper,
        builder: (_) => _ItemSheet(
          canDelete: false,
          item:
              existing ??
              const DraftItem(
                description: null,
                quantity: null,
                unit: null,
                unitPrice: null,
                amount: null,
              ),
        ),
      );
      if (item == null || !mounted) return;
      final items = [..._draft.items];
      if (existing == null) {
        items.add(item);
      } else {
        items[index!] = item;
      }
      patch['items'] = items.map((e) => e.toJson()).toList();
    } else if (field == 'customer_name' ||
        field == 'customer_address' ||
        field == 'project_title' ||
        field == 'workmanship' ||
        field == 'transport' ||
        field == 'materials_and_finish') {
      final numeric = field == 'workmanship' || field == 'transport';
      final value = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        backgroundColor: AppColors.paper,
        builder: (_) => _EditSheet(
          title: field.replaceAll('_', ' '),
          value: '',
          keyboard: numeric ? TextInputType.number : TextInputType.text,
          moneyField: numeric,
          requiredText: true,
        ),
      );
      if (value == null || !mounted) return;
      if (field == 'materials_and_finish') {
        patch[field] = [..._draft.materialsAndFinish, value];
      } else {
        patch[field] = numeric ? parseNaira(value) : value;
      }
    } else {
      if (mounted) {
        setState(() => _message = 'Type or talk the answer for this question.');
      }
      return;
    }
    await _submit(() => widget.gateway.patch(_draft.id, patch));
  }

  Future<DraftData> _typedAnswer() {
    final answer = _answer.text.trim();
    final field = _draft.questions.first.field;
    if (field == 'customer_name') {
      if (RegExp(
        r'^(my\s+(business|company)|business\s+name)\b',
        caseSensitive: false,
      ).hasMatch(answer)) {
        throw const UnresolvedAnswer();
      }
      final looksLikeName =
          answer.length <= 80 &&
          !RegExp(r'\d').hasMatch(answer) &&
          answer.split(RegExp(r'\s+')).length <= 5 &&
          !RegExp(
            r'\b(for|cost|price|website|work|build)\b',
            caseSensitive: false,
          ).hasMatch(answer);
      if (looksLikeName) {
        return widget.gateway.patch(_draft.id, {'customer_name': answer});
      }
    }
    if (RegExp(r'^₦?\s*[0-9][0-9,.\s]*$').hasMatch(answer)) {
      int amount;
      try {
        amount = parseNaira(answer);
      } on FormatException {
        throw const UnresolvedAnswer();
      }
      if (amount <= 0) throw const UnresolvedAnswer();
      if (field == 'workmanship' || field == 'transport') {
        return widget.gateway.patch(_draft.id, {field: amount});
      }
      final itemField = RegExp(r'^items\.(\d+)\.(amount|unit_price)$')
          .firstMatch(field);
      if (itemField != null) {
        final index = int.parse(itemField.group(1)!);
        if (index < _draft.items.length) {
          final items = _draft.items.map((item) => item.toJson()).toList();
          items[index][itemField.group(2)!] = amount;
          return widget.gateway.patch(_draft.id, {'items': items});
        }
      }
    }
    return widget.gateway.answerText(_draft.id, answer, field);
  }

  @override
  Widget build(BuildContext context) {
    final question = _draft.questions.isEmpty ? null : _draft.questions.first;
    final mismatch = question?.field == 'stated_total' && _draft.total != null;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _TopBar(
              title: AppCopy.missingTitle,
              onBack: () => Navigator.of(context).pop(),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    '${_draft.questions.length} ${_draft.questions.length == 1 ? 'answer' : 'answers'} left',
                    style: AppTheme.text(
                      14,
                      color: AppColors.highlight,
                      weight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (question != null) _Notice(title: question.message),
                  if (question?.field == 'customer_name')
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Your business name is saved separately. Enter the customer name for this quote.',
                        style: AppTheme.text(14, color: AppColors.mutedOnDeep),
                      ),
                    ),
                  if (_draft.transcript?.trim().isNotEmpty == true)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        'I heard: ${_draft.transcript!.trim()}',
                        style: AppTheme.text(14, color: AppColors.mutedOnDeep),
                      ),
                    ),
                  const SizedBox(height: 18),
                  if (mismatch) ...[
                    Text(
                      'You said ${money(_draft.statedTotal)}. Your quote adds up to ${money(_draft.total)}.',
                      style: AppTheme.text(
                        16,
                        color: AppColors.paper,
                        weight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 16),
                    AppButton(
                      label: AppCopy.useCalculatedTotal,
                      onPressed: _busy
                          ? null
                          : () => _submit(
                              () => widget.gateway.patch(_draft.id, {
                                'stated_total': _draft.total,
                              }),
                            ),
                    ),
                    const SizedBox(height: 10),
                    AppButton(
                      label: AppCopy.fixPrice,
                      style: AppButtonStyle.outline,
                      height: 52,
                      onPressed: _busy || _draft.items.isEmpty
                          ? null
                          : () async {
                              final index = await choosePriceLine(
                                context,
                                _draft.items,
                              );
                              if (index == null || !context.mounted) return;
                              final item = _draft.items[index];
                              final result =
                                  await showModalBottomSheet<DraftItem>(
                                    context: context,
                                    isScrollControlled: true,
                                    backgroundColor: AppColors.paper,
                                    builder: (_) => _ItemSheet(
                                      item: item,
                                      canDelete: false,
                                    ),
                                  );
                              if (result == null) return;
                              final items = [..._draft.items]..[index] = result;
                              await _submit(
                                () => widget.gateway.patch(_draft.id, {
                                  'items': items
                                      .map((e) => e.toJson())
                                      .toList(),
                                }),
                              );
                            },
                    ),
                    const SizedBox(height: 18),
                  ],
                  if (!mismatch) ...[
                    TextField(
                      controller: _answer,
                      maxLines: 4,
                      minLines: 3,
                      onChanged: (_) => setState(() {}),
                      style: AppTheme.text(17, color: AppColors.ink),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: AppColors.paper,
                        hintText: 'Type your answer',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    AppButton(
                      label: AppCopy.saveAnswer,
                      onPressed: _busy || _answer.text.trim().isEmpty
                          ? null
                          : () => _submit(_typedAnswer),
                    ),
                    const SizedBox(height: 10),
                    AppButton(
                      label: 'Fill am myself',
                      style: AppButtonStyle.outline,
                      height: 52,
                      onPressed: _busy ? null : _manual,
                    ),
                    const SizedBox(height: 10),
                    AppButton(
                      label: _recording
                          ? 'Stop and send answer'
                          : AppCopy.talkAnswer,
                      style: AppButtonStyle.outline,
                      height: 52,
                      onPressed: _busy ? null : _voice,
                    ),
                    if (_answerPath != null) ...[
                      const SizedBox(height: 10),
                      AppButton(
                        label: 'Retry voice answer',
                        onPressed: _busy
                            ? null
                            : () =>
                                  _submit(() => _sendAnswerFile(_answerPath!)),
                      ),
                    ],
                  ],
                  if (_message != null)
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: Text(
                        _message!,
                        style: AppTheme.text(15, color: AppColors.focus),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SuccessScreen extends StatefulWidget {
  const SuccessScreen({
    super.key,
    required this.number,
    this.quoteId,
    this.device,
    this.quoteGateway,
    this.sharer,
  });
  final int number;
  final String? quoteId;
  final CaptureDevice? device;
  final QuoteGateway? quoteGateway;
  final PdfSharer? sharer;

  @override
  State<SuccessScreen> createState() => _SuccessScreenState();
}

class _SuccessScreenState extends State<SuccessScreen> {
  late final QuoteGateway _gateway = widget.quoteGateway ?? HttpQuoteGateway();

  @override
  void dispose() {
    if (widget.quoteGateway == null && _gateway is HttpQuoteGateway) {
      _gateway.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const Spacer(),
            const Icon(
              Icons.check_circle_rounded,
              size: 96,
              color: AppColors.bright,
            ),
            const SizedBox(height: 20),
            Text(
              AppCopy.quoteCreated,
              style: AppTheme.text(30, weight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            Text('Quote #${widget.number}', style: AppTheme.text(21)),
            const Spacer(),
            if (widget.quoteId != null && widget.device != null) ...[
              AppButton(
                label: 'View and share quote',
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => QuoteScreen(
                      quoteId: widget.quoteId!,
                      gateway: _gateway,
                      device: widget.device!,
                      sharer: widget.sharer ?? AndroidPdfSharer(),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            AppButton(
              label: AppCopy.returnHome,
              style: AppButtonStyle.outline,
              height: 52,
              onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
            ),
          ],
        ),
      ),
    ),
  );
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.onBack,
    this.designCheck = false,
  });
  final String title;
  final VoidCallback onBack;
  final bool designCheck;
  @override
  Widget build(BuildContext context) => designCheck
      ? Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextButton(
                onPressed: onBack,
                child: Text(
                  AppCopy.back,
                  style: AppTheme.text(14, weight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 12),
              Text(title, style: AppTheme.text(29, weight: FontWeight.w800)),
            ],
          ),
        )
      : Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 20, 8),
          child: Row(
            children: [
              IconButton(
                onPressed: onBack,
                icon: const Icon(
                  Icons.arrow_back_rounded,
                  color: AppColors.paper,
                ),
              ),
              Expanded(
                child: Text(
                  title,
                  style: AppTheme.text(25, weight: FontWeight.w800),
                ),
              ),
            ],
          ),
        );
}

class _LightCard extends StatelessWidget {
  const _LightCard({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: AppColors.paper,
      borderRadius: BorderRadius.circular(24),
    ),
    child: Column(children: children),
  );
}

class _EditableRow extends StatelessWidget {
  const _EditableRow({
    required this.label,
    required this.value,
    required this.onTap,
    this.subtitle,
    this.stacked = false,
  });
  final String label;
  final String value;
  final VoidCallback onTap;
  final String? subtitle;
  final bool stacked;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 54),
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: AppTheme.text(15, color: AppColors.ink)),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: AppTheme.text(13, color: AppColors.muted),
                  ),
                if (stacked)
                  Text(
                    value,
                    style: AppTheme.text(14, color: AppColors.muted),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          if (!stacked)
            Flexible(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: AppTheme.text(
                  16,
                  weight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _Notice extends StatelessWidget {
  const _Notice({required this.title, this.detail});
  final String title;
  final String? detail;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.questionGold,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: AppTheme.text(
            15,
            weight: FontWeight.w700,
            color: AppColors.darkQuestionText,
          ),
        ),
        if (detail != null)
          Text(
            detail!,
            style: AppTheme.text(13, color: AppColors.darkQuestionText),
          ),
      ],
    ),
  );
}

class _EditSheet extends StatefulWidget {
  const _EditSheet({
    required this.title,
    required this.value,
    required this.keyboard,
    this.moneyField = false,
    this.requiredText = false,
  });
  final String title;
  final String value;
  final TextInputType keyboard;
  final bool moneyField;
  final bool requiredText;
  @override
  State<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends State<_EditSheet> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value,
  );
  String? _error;

  void _save() {
    var value = _controller.text.trim();
    if (widget.requiredText && value.isEmpty) {
      setState(() => _error = 'Enter a value before saving');
      return;
    }
    if (widget.moneyField) {
      try {
        value = parseNaira(value).toString();
      } on FormatException catch (error) {
        setState(() => _error = error.message);
        return;
      }
    }
    Navigator.of(context).pop(value);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      20,
      22,
      20,
      MediaQuery.viewInsetsOf(context).bottom + 24,
    ),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.title,
            style: AppTheme.text(
              23,
              weight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _controller,
            keyboardType: widget.title == 'Customer address'
                ? TextInputType.multiline
                : widget.keyboard,
            maxLines: widget.title == 'Customer address' ? 3 : 1,
            maxLength: widget.title == 'Customer address'
                ? 500
                : widget.title == 'Project title'
                ? 200
                : null,
            autofocus: true,
            style: AppTheme.text(17, color: AppColors.ink),
            decoration: const InputDecoration(border: OutlineInputBorder()),
          ),
          if (_error != null)
            Text(_error!, style: AppTheme.text(14, color: AppColors.danger)),
          const SizedBox(height: 18),
          AppButton(label: AppCopy.saveChange, onPressed: _save),
          if (widget.moneyField)
            TextButton(
              onPressed: () => Navigator.of(context).pop(''),
              child: Text(
                'Remove charge',
                style: AppTheme.text(15, color: AppColors.danger),
              ),
            ),
        ],
      ),
    ),
  );
}

class _ItemSheet extends StatefulWidget {
  const _ItemSheet({required this.item, this.canDelete = true});
  final DraftItem item;
  final bool canDelete;
  @override
  State<_ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends State<_ItemSheet> {
  late final _description = TextEditingController(
    text: widget.item.description,
  );
  late final _detail = TextEditingController(text: widget.item.detail);
  late final _quantity = TextEditingController(text: widget.item.quantity);
  late final _unit = TextEditingController(text: widget.item.unit);
  late final _price = TextEditingController(
    text: widget.item.unitPrice?.toString(),
  );
  late final _amount = TextEditingController(
    text: widget.item.amount?.toString(),
  );
  bool _removePrice = false;
  bool _removeAmount = false;
  String? _error;

  void _save() {
    try {
      final priceText = _price.text.trim();
      final amountText = _amount.text.trim();
      if (priceText.isEmpty && widget.item.unitPrice != null && !_removePrice) {
        throw const FormatException(
          'Enter the unit price or tap Remove unit price',
        );
      }
      if (amountText.isEmpty && widget.item.amount != null && !_removeAmount) {
        throw const FormatException('Enter the amount or tap Remove amount');
      }
      final price = _removePrice || priceText.isEmpty
          ? null
          : parseNaira(priceText);
      final amount = _removeAmount || amountText.isEmpty
          ? null
          : parseNaira(amountText);
      Navigator.of(context).pop(
        DraftItem(
          description: _description.text.trim().isEmpty
              ? null
              : _description.text.trim(),
          detail: _detail.text.trim().isEmpty ? null : _detail.text.trim(),
          quantity: _quantity.text.trim().isEmpty
              ? null
              : _quantity.text.trim(),
          unit: _unit.text.trim().isEmpty ? null : _unit.text.trim(),
          unitPrice: price,
          amount: amount,
        ),
      );
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  void dispose() {
    for (final c in [
      _description,
      _detail,
      _quantity,
      _unit,
      _price,
      _amount,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      20,
      22,
      20,
      MediaQuery.viewInsetsOf(context).bottom + 20,
    ),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            AppCopy.fixLine,
            style: AppTheme.text(
              23,
              weight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 12),
          for (final (label, controller, numeric) in [
            ('Description', _description, false),
            ('Item detail (optional)', _detail, false),
            ('Quantity', _quantity, true),
            ('Unit', _unit, false),
            ('Unit price', _price, true),
            ('Amount', _amount, true),
          ]) ...[
            TextField(
              controller: controller,
              onChanged: (_) {
                if (controller == _price) _removePrice = false;
                if (controller == _amount) _removeAmount = false;
                if (_error != null) setState(() => _error = null);
              },
              keyboardType: numeric ? TextInputType.number : TextInputType.text,
              maxLines: controller == _detail ? 3 : 1,
              maxLength: controller == _detail ? 1000 : null,
              style: AppTheme.text(16, color: AppColors.ink),
              decoration: InputDecoration(labelText: label),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 14),
          if (_error != null)
            Text(_error!, style: AppTheme.text(14, color: AppColors.danger)),
          AppButton(label: AppCopy.saveChange, onPressed: _save),
          if (widget.item.unitPrice != null)
            TextButton(
              onPressed: () => setState(() {
                _removePrice = true;
                _price.clear();
              }),
              child: Text(
                'Remove unit price',
                style: AppTheme.text(14, color: AppColors.danger),
              ),
            ),
          if (widget.item.amount != null)
            TextButton(
              onPressed: () => setState(() {
                _removeAmount = true;
                _amount.clear();
              }),
              child: Text(
                'Remove amount',
                style: AppTheme.text(14, color: AppColors.danger),
              ),
            ),
          if (widget.canDelete) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.of(context).pop(_removeItem),
              child: Text(
                AppCopy.deleteLine,
                style: AppTheme.text(
                  15,
                  color: AppColors.danger,
                  weight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}
