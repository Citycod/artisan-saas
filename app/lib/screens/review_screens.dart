import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../data/capture_device.dart';
import '../data/draft_api.dart';
import '../l10n/app_copy.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';

const _removeItem = _RemoveItem();

class _RemoveItem {
  const _RemoveItem();
}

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

class _CheckScreenState extends State<CheckScreen> {
  late DraftData _draft = widget.draft;
  bool _busy = false;
  String? _message;

  Future<void> _update(Map<String, dynamic> fields) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final updated = await widget.gateway.patch(_draft.id, fields);
      if (mounted) setState(() => _draft = updated);
    } catch (_) {
      if (mounted) setState(() => _message = AppCopy.uploadFailed);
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
      final number = await widget.gateway.confirm(_draft.id);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => SuccessScreen(number: number)),
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _message = AppCopy.uploadFailed;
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
      builder: (_) =>
          _EditSheet(title: title, value: value, keyboard: keyboard),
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
                    ..._draft.items.asMap().entries.map(
                      (entry) => _EditableRow(
                        label:
                            entry.value.description ?? 'Item ${entry.key + 1}',
                        value: money(entry.value.amount),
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
                          'workmanship': v.trim().isEmpty
                              ? null
                              : int.tryParse(v.replaceAll(',', '')),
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
                          'transport': v.trim().isEmpty
                              ? null
                              : int.tryParse(v.replaceAll(',', '')),
                        },
                        keyboard: TextInputType.number,
                      ),
                    ),
                    _EditableRow(
                      label: 'Materials and finish',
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
                      label: 'Stated total',
                      value: money(_draft.statedTotal),
                      onTap: () => _edit(
                        'Stated total',
                        _draft.statedTotal?.toString() ?? '',
                        (v) async => {
                          'stated_total': v.trim().isEmpty
                              ? null
                              : int.tryParse(v.replaceAll(',', '')),
                        },
                        keyboard: TextInputType.number,
                      ),
                    ),
                    _EditableRow(
                      label: 'Original words',
                      value: _draft.transcript ?? 'Add words',
                      onTap: () => _edit(
                        'Original words',
                        _draft.transcript ?? '',
                        (v) async => {'transcript': v},
                      ),
                    ),
                    _EditableRow(
                      label: 'Unclear notes',
                      value: _draft.unclear.join(', ').isEmpty
                          ? 'None'
                          : _draft.unclear.join(', '),
                      onTap: () => _edit(
                        'Unclear notes',
                        _draft.unclear.join(', '),
                        (v) async => {
                          'unclear': v
                              .split(',')
                              .map((e) => e.trim())
                              .where((e) => e.isNotEmpty)
                              .toList(),
                        },
                      ),
                    ),
                    _EditableRow(
                      label: 'Add item',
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
                          child: Text(
                            AppCopy.total,
                            style: AppTheme.text(
                              16,
                              weight: FontWeight.w800,
                              color: AppColors.ink,
                            ),
                          ),
                        ),
                        Text(
                          money(_draft.total),
                          style: AppTheme.text(
                            26,
                            weight: FontWeight.w800,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextButton.icon(
                  onPressed: _speak,
                  icon: const Icon(Icons.volume_up_rounded),
                  label: const Text('Hear total'),
                ),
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
                    onPressed: _busy || _draft.items.isEmpty
                        ? null
                        : () => _editItem(0),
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
            child: AppButton(
              label: AppCopy.correct,
              onPressed: _busy || !_draft.ready || _draft.questions.isNotEmpty
                  ? null
                  : _confirm,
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

class _MissingScreenState extends State<MissingScreen> {
  late DraftData _draft = widget.draft;
  final _answer = TextEditingController();
  bool _busy = false;
  bool _recording = false;
  String? _answerPath;
  String? _message;
  @override
  void dispose() {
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
          _draft = next;
          _answer.clear();
        });
      }
    } catch (_) {
      if (mounted) setState(() => _message = AppCopy.uploadFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<DraftData> _sendAnswerFile(String path) async {
    final updated = await widget.gateway.answerFile(_draft.id, path);
    try {
      await File(path).delete();
    } catch (_) {}
    _answerPath = null;
    return updated;
  }

  Future<void> _voice() async {
    if (_busy) return;
    if (!_recording) {
      try {
        await widget.device.startRecording();
        if (mounted) setState(() => _recording = true);
      } on CapturePermissionDenied {
        if (mounted) {
          setState(
            () => _message =
                'Microphone permission was refused. Type your answer.',
          );
        }
      } catch (_) {
        if (mounted) setState(() => _message = 'Could not start recording.');
      }
    } else {
      setState(() => _recording = false);
      final path = await widget.device.stopRecording();
      if (path == null) return;
      _answerPath = path;
      await _submit(() => _sendAnswerFile(path));
    }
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
                  if (question != null) _Notice(title: question.message),
                  const SizedBox(height: 18),
                  if (mismatch) ...[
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
                              final item = _draft.items.first;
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
                              final items = [..._draft.items]..[0] = result;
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
                        : () => _submit(
                            () => widget.gateway.answerText(
                              _draft.id,
                              _answer.text.trim(),
                            ),
                          ),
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
                          : () => _submit(() => _sendAnswerFile(_answerPath!)),
                    ),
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

class SuccessScreen extends StatelessWidget {
  const SuccessScreen({super.key, required this.number});
  final int number;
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
            Text('Quote #$number', style: AppTheme.text(21)),
            const Spacer(),
            AppButton(
              label: AppCopy.returnHome,
              onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
            ),
          ],
        ),
      ),
    ),
  );
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.title, required this.onBack});
  final String title;
  final VoidCallback onBack;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 20, 8),
    child: Row(
      children: [
        IconButton(
          onPressed: onBack,
          icon: const Icon(Icons.arrow_back_rounded, color: AppColors.paper),
        ),
        Expanded(
          child: Text(title, style: AppTheme.text(25, weight: FontWeight.w800)),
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
  });
  final String label;
  final String value;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: AppTheme.text(
                    15,
                    weight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                Text(
                  value,
                  style: AppTheme.text(14, color: AppColors.muted),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const Icon(Icons.edit_outlined, color: AppColors.primary, size: 20),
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
  });
  final String title;
  final String value;
  final TextInputType keyboard;
  @override
  State<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends State<_EditSheet> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value,
  );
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
          keyboardType: widget.keyboard,
          autofocus: true,
          style: AppTheme.text(17, color: AppColors.ink),
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        const SizedBox(height: 18),
        AppButton(
          label: AppCopy.saveChange,
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
        ),
      ],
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
  late final _quantity = TextEditingController(text: widget.item.quantity);
  late final _unit = TextEditingController(text: widget.item.unit);
  late final _price = TextEditingController(
    text: widget.item.unitPrice?.toString(),
  );
  late final _amount = TextEditingController(
    text: widget.item.amount?.toString(),
  );
  @override
  void dispose() {
    for (final c in [_description, _quantity, _unit, _price, _amount]) {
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
            ('Quantity', _quantity, true),
            ('Unit', _unit, false),
            ('Unit price', _price, true),
            ('Amount', _amount, true),
          ]) ...[
            TextField(
              controller: controller,
              keyboardType: numeric ? TextInputType.number : TextInputType.text,
              style: AppTheme.text(16, color: AppColors.ink),
              decoration: InputDecoration(labelText: label),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 14),
          AppButton(
            label: AppCopy.saveChange,
            onPressed: () => Navigator.of(context).pop(
              DraftItem(
                description: _description.text.trim().isEmpty
                    ? null
                    : _description.text.trim(),
                quantity: _quantity.text.trim().isEmpty
                    ? null
                    : _quantity.text.trim(),
                unit: _unit.text.trim().isEmpty ? null : _unit.text.trim(),
                unitPrice: int.tryParse(_price.text.replaceAll(',', '')),
                amount:
                    _price.text != (widget.item.unitPrice?.toString() ?? '') &&
                        _amount.text == (widget.item.amount?.toString() ?? '')
                    ? null
                    : int.tryParse(_amount.text.replaceAll(',', '')),
              ),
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
