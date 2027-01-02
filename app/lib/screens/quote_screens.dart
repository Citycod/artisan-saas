import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../data/capture_device.dart';
import '../data/draft_api.dart';
import '../data/quote_api.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import 'review_screens.dart' show money;

String _revisionError(Object error, String source, String fallback) =>
    error is UploadFailure ? error.messageFor(source) : fallback;

String quoteDate(DateTime date) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final local = date.toLocal();
  return '${local.day} ${months[local.month - 1]} ${local.year}';
}

class MyQuotesScreen extends StatefulWidget {
  const MyQuotesScreen({
    super.key,
    required this.gateway,
    required this.device,
    required this.sharer,
  });
  final QuoteGateway gateway;
  final CaptureDevice device;
  final PdfSharer sharer;
  @override
  State<MyQuotesScreen> createState() => _MyQuotesScreenState();
}

class _MyQuotesScreenState extends State<MyQuotesScreen> {
  List<QuoteData>? _quotes;
  bool _loading = true;
  bool _error = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = false;
    });
    try {
      final quotes = await widget.gateway.list();
      if (mounted) {
        setState(() {
          _quotes = quotes;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = _quotes
        ?.where(
          (quote) =>
              quote.customerName.toLowerCase().contains(_query.toLowerCase()),
        )
        .toList();
    return Scaffold(
      backgroundColor: AppColors.mint,
      body: SafeArea(
        child: Column(
          children: [
            _Back(onTap: () => Navigator.of(context).pop()),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                  children: [
                    Text(
                      'My quotes',
                      style: AppTheme.text(
                        30,
                        color: AppColors.ink,
                        weight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Find customer',
                      style: AppTheme.text(14, color: AppColors.muted),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      onChanged: (value) => setState(() => _query = value),
                      style: AppTheme.inputText,
                      decoration: InputDecoration(
                        hintText: 'Name',
                        filled: true,
                        fillColor: AppColors.paper,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(28),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_loading)
                      const Center(child: CircularProgressIndicator())
                    else if (_error)
                      _StateMessage('Could not load quotes.', onRetry: _load)
                    else if (_quotes!.isEmpty)
                      const _StateMessage('No quotes yet.')
                    else if (visible!.isEmpty)
                      const _StateMessage('No matching customer.')
                    else
                      ...visible.map(
                        (quote) => Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: QuoteListCard(
                            quote: quote,
                            onTap: () async {
                              await Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => QuoteScreen(
                                    quoteId: quote.id,
                                    gateway: widget.gateway,
                                    device: widget.device,
                                    sharer: widget.sharer,
                                  ),
                                ),
                              );
                              if (mounted) _load();
                            },
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class QuoteListCard extends StatelessWidget {
  const QuoteListCard({super.key, required this.quote, required this.onTap});
  final QuoteData quote;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.paper,
    borderRadius: BorderRadius.circular(22),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    quote.customerName,
                    style: AppTheme.text(
                      16,
                      color: AppColors.ink,
                      weight: FontWeight.w800,
                    ),
                  ),
                ),
                _Status(quote.status),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Q-${quote.number.toString().padLeft(4, '0')} · ${quoteDate(quote.createdAt)}',
              style: AppTheme.text(13, color: AppColors.muted),
            ),
            const SizedBox(height: 14),
            const Divider(color: AppColors.line),
            Text(
              money(quote.current.total),
              style: AppTheme.text(
                23,
                color: AppColors.ink,
                weight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Status extends StatelessWidget {
  const _Status(this.status);
  final String status;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: status == 'sent' ? AppColors.highlight : AppColors.questionGold,
      borderRadius: BorderRadius.circular(9),
    ),
    child: Text(
      status == 'sent' ? 'Sent' : 'Ready',
      style: AppTheme.text(12, color: AppColors.ink, weight: FontWeight.w800),
    ),
  );
}

class _Back extends StatelessWidget {
  const _Back({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton(
      onPressed: onTap,
      child: Text(
        'Back',
        style: AppTheme.text(
          14,
          color: AppColors.primary,
          weight: FontWeight.w800,
        ),
      ),
    ),
  );
}

class _StateMessage extends StatelessWidget {
  const _StateMessage(this.message, {this.onRetry});
  final String message;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 30),
    child: Column(
      children: [
        Text(message, style: AppTheme.text(16, color: AppColors.muted)),
        if (onRetry != null)
          TextButton(onPressed: onRetry, child: const Text('Try again')),
      ],
    ),
  );
}

class QuoteScreen extends StatefulWidget {
  const QuoteScreen({
    super.key,
    required this.quoteId,
    required this.gateway,
    required this.device,
    required this.sharer,
    this.versionId,
  });
  final String quoteId;
  final QuoteGateway gateway;
  final CaptureDevice device;
  final PdfSharer sharer;
  final String? versionId;
  @override
  State<QuoteScreen> createState() => _QuoteScreenState();
}

class _QuoteScreenState extends State<QuoteScreen> {
  QuoteData? _quote;
  bool _loading = true;
  bool _busy = false;
  bool _error = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = false;
    });
    try {
      final quote = await widget.gateway.get(widget.quoteId);
      if (mounted) {
        setState(() {
          _quote = quote;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = true;
        });
      }
    }
  }

  Future<void> _share({bool invoice = false}) async {
    if (_busy || _quote == null) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final quote = _quote!;
      late final List<int> bytes;
      late final String filename;
      if (invoice) {
        final created = await widget.gateway.makeInvoice(quote.id);
        bytes = await widget.gateway.invoicePdf(created.pdfUrl);
        filename = '${created.number}.pdf';
      } else {
        final version = widget.versionId == null
            ? quote.current
            : quote.versions.firstWhere((v) => v.id == widget.versionId);
        bytes = await widget.gateway.quotePdf(
          quote.id,
          versionId: widget.versionId,
        );
        filename =
            'Q-${quote.number.toString().padLeft(4, '0')}-V${version.number}.pdf';
      }
      await widget.sharer.share(bytes, filename);
      if (!mounted) return;
      final sent = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Did you send it?'),
          content: const Text(
            'Mark as sent only if you sent the PDF to the customer.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Not yet'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Yes, mark sent'),
            ),
          ],
        ),
      );
      if (sent == true) {
        final updated = await widget.gateway.markSent(quote.id);
        if (mounted) setState(() => _quote = updated);
      }
    } catch (_) {
      if (mounted) setState(() => _message = 'Could not share PDF. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revise() async {
    if (_busy || _quote == null) return;
    final updated = await Navigator.of(context).push<QuoteData>(
      MaterialPageRoute(
        builder: (_) => ReviseScreen(
          quote: _quote!,
          gateway: widget.gateway,
          device: widget.device,
        ),
      ),
    );
    if (updated != null && mounted) setState(() => _quote = updated);
  }

  @override
  Widget build(BuildContext context) {
    final quote = _quote;
    final version = quote == null
        ? null
        : widget.versionId == null
        ? quote.current
        : quote.versions.firstWhere((v) => v.id == widget.versionId);
    return Scaffold(
      backgroundColor: AppColors.mint,
      body: SafeArea(
        child: Column(
          children: [
            _Back(onTap: () => Navigator.of(context).pop()),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error
                  ? _StateMessage('Could not load quote.', onRetry: _load)
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                      children: [
                        Text(
                          'Quote Q-${quote!.number.toString().padLeft(4, '0')}',
                          style: AppTheme.text(
                            29,
                            color: AppColors.ink,
                            weight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Version ${version!.number} · ${quoteDate(version.createdAt)}',
                                style: AppTheme.text(
                                  14,
                                  color: AppColors.muted,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            _Status(quote.status),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _QuoteReceipt(quote: quote, version: version),
                        const SizedBox(height: 15),
                        TextButton(
                          onPressed: () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => VersionHistoryScreen(
                                  quote: quote,
                                  gateway: widget.gateway,
                                  device: widget.device,
                                  sharer: widget.sharer,
                                ),
                              ),
                            );
                            if (mounted) _load();
                          },
                          child: const Text('Version history'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => SourceListScreen(
                                quoteId: quote.id,
                                gateway: widget.gateway,
                              ),
                            ),
                          ),
                          child: const Text('View uploaded inputs'),
                        ),
                        if (_message != null) _StateMessage(_message!),
                      ],
                    ),
            ),
            if (!_loading && !_error && quote != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
                child: Column(
                  children: [
                    AppButton(
                      label: _busy ? 'Please wait...' : 'Send on WhatsApp',
                      style: AppButtonStyle.primary,
                      onPressed: _busy ? null : _share,
                    ),
                    const SizedBox(height: 8),
                    AppButton(
                      label: 'Make an invoice',
                      style: AppButtonStyle.outlineLight,
                      height: 52,
                      onPressed: _busy ? null : () => _share(invoice: true),
                    ),
                    const SizedBox(height: 8),
                    AppButton(
                      label: 'Change by voice or text',
                      style: AppButtonStyle.outlineLight,
                      height: 52,
                      onPressed: _busy ? null : _revise,
                    ),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => ReportWrongQuoteScreen(
                                  quote: quote,
                                  gateway: widget.gateway,
                                ),
                              ),
                            ),
                      child: const Text('Report wrong quote'),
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

class SourceListScreen extends StatefulWidget {
  const SourceListScreen({
    super.key,
    required this.quoteId,
    required this.gateway,
  });
  final String quoteId;
  final QuoteGateway gateway;
  @override
  State<SourceListScreen> createState() => _SourceListScreenState();
}

class _SourceListScreenState extends State<SourceListScreen> {
  List<SourceData>? _sources;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _sources = null;
      _error = false;
    });
    try {
      final sources = await widget.gateway.sources(widget.quoteId);
      if (mounted) setState(() => _sources = sources);
    } catch (_) {
      if (mounted) setState(() => _error = true);
    }
  }

  Future<void> _delete(SourceData source) async {
    final agreed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Delete this upload?'),
        content: const Text(
          'You will still have the quote, but this original input cannot be restored.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (agreed != true) return;
    try {
      await widget.gateway.deleteSource(source.id);
      if (mounted) _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not delete upload. Try again.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.mint,
    appBar: AppBar(title: const Text('Uploaded inputs')),
    body: _error
        ? _StateMessage('Could not load uploads.', onRetry: _load)
        : _sources == null
        ? const Center(child: CircularProgressIndicator())
        : _sources!.isEmpty
        ? const Center(child: Text('No uploaded voice notes or images saved.'))
        : ListView(
            padding: const EdgeInsets.all(20),
            children: [
              for (final source in _sources!)
                Card(
                  child: ListTile(
                    leading: Icon(
                      source.isImage
                          ? Icons.image_outlined
                          : Icons.mic_none_rounded,
                    ),
                    title: Text(source.isImage ? 'Image' : 'Voice note'),
                    subtitle: Text(
                      source.deleteAfter == null
                          ? 'Kept until you delete it'
                          : 'Deletes ${quoteDate(source.deleteAfter!)}',
                    ),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => SourcePreviewScreen(
                          sourceId: source.id,
                          gateway: widget.gateway,
                        ),
                      ),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: 'Delete upload',
                      onPressed: () => _delete(source),
                    ),
                  ),
                ),
            ],
          ),
  );
}

class SourcePreviewScreen extends StatefulWidget {
  const SourcePreviewScreen({
    super.key,
    required this.sourceId,
    required this.gateway,
  });
  final String sourceId;
  final QuoteGateway gateway;
  @override
  State<SourcePreviewScreen> createState() => _SourcePreviewScreenState();
}

class _SourcePreviewScreenState extends State<SourcePreviewScreen> {
  final _player = AudioPlayer();
  SourceData? _source;
  Uint8List? _bytes;
  bool _error = false;
  bool _playing = false;

  @override
  void initState() {
    super.initState();
    _load();
    _player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playing = false);
    });
  }

  Future<void> _load() async {
    setState(() {
      _error = false;
      _bytes = null;
    });
    try {
      final source = await widget.gateway.source(widget.sourceId);
      final response = await http
          .get(Uri.parse(source.url))
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) throw const QuoteFailure();
      if (mounted) {
        setState(() {
          _source = source;
          _bytes = response.bodyBytes;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = true);
    }
  }

  Future<void> _toggle() async {
    if (_bytes == null) return;
    try {
      if (_playing) {
        await _player.stop();
      } else {
        await _player.play(BytesSource(_bytes!));
      }
      if (mounted) setState(() => _playing = !_playing);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not play voice note.')),
        );
      }
    }
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.mint,
    appBar: AppBar(
      title: Text(_source?.isImage == true ? 'Image' : 'Voice note'),
    ),
    body: _error
        ? _StateMessage('Could not load this upload.', onRetry: _load)
        : _bytes == null
        ? const Center(child: CircularProgressIndicator())
        : Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: _source!.isImage
                  ? Image.memory(_bytes!, fit: BoxFit.contain)
                  : FilledButton.icon(
                      onPressed: _toggle,
                      icon: Icon(
                        _playing
                            ? Icons.stop_rounded
                            : Icons.play_arrow_rounded,
                      ),
                      label: Text(_playing ? 'Stop' : 'Hear am'),
                    ),
            ),
          ),
  );
}

class _QuoteReceipt extends StatelessWidget {
  const _QuoteReceipt({required this.quote, required this.version});
  final QuoteData quote;
  final QuoteVersion version;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: AppColors.paper,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Quotation for ${quote.customerName}',
          style: AppTheme.text(
            18,
            weight: FontWeight.w800,
            color: AppColors.ink,
          ),
        ),
        if (version.customerAddress?.isNotEmpty == true)
          Text(
            version.customerAddress!,
            style: AppTheme.text(14, color: AppColors.muted),
          ),
        if (version.projectTitle?.isNotEmpty == true) ...[
          const SizedBox(height: 10),
          Text(
            'Project: ${version.projectTitle}',
            style: AppTheme.text(
              15,
              weight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
        ],
        const Divider(color: AppColors.line),
        for (final item in version.items)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _AmountRow(
                item.description ?? 'Item',
                money(item.lineTotal ?? item.amount),
              ),
              if (item.detail?.isNotEmpty == true)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    item.detail!,
                    style: AppTheme.text(13, color: AppColors.muted),
                  ),
                ),
            ],
          ),
        if (version.workmanship != null)
          _AmountRow('Workmanship', money(version.workmanship)),
        if (version.transport != null)
          _AmountRow('Transport', money(version.transport)),
        const Divider(color: AppColors.line),
        Text('Total', style: AppTheme.text(14, color: AppColors.muted)),
        Text(
          money(version.total),
          style: AppTheme.text(
            32,
            color: AppColors.primary,
            weight: FontWeight.w800,
          ),
        ),
        if (version.materialsAndFinish.isNotEmpty)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 15),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.inset,
              borderRadius: BorderRadius.circular(15),
            ),
            child: Text(
              'Materials and finish: ${version.materialsAndFinish.join(', ')}',
              style: AppTheme.text(14, color: AppColors.ink),
            ),
          ),
      ],
    ),
  );
}

class _AmountRow extends StatelessWidget {
  const _AmountRow(this.label, this.value);
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: AppTheme.text(15, color: AppColors.ink)),
        ),
        Text(
          value,
          style: AppTheme.text(
            15,
            color: AppColors.ink,
            weight: FontWeight.w800,
          ),
        ),
      ],
    ),
  );
}

class VersionHistoryScreen extends StatelessWidget {
  const VersionHistoryScreen({
    super.key,
    required this.quote,
    required this.gateway,
    required this.device,
    required this.sharer,
  });
  final QuoteData quote;
  final QuoteGateway gateway;
  final CaptureDevice device;
  final PdfSharer sharer;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.mint,
    body: SafeArea(
      child: Column(
        children: [
          _Back(onTap: () => Navigator.of(context).pop()),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
              children: [
                Text(
                  quote.customerName,
                  style: AppTheme.text(
                    30,
                    color: AppColors.ink,
                    weight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'All the changes dey here.',
                  style: AppTheme.text(15, color: AppColors.muted),
                ),
                const SizedBox(height: 18),
                for (final version in quote.versions.reversed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Material(
                      color: AppColors.paper,
                      borderRadius: BorderRadius.circular(20),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => QuoteScreen(
                              quoteId: quote.id,
                              versionId: version.id,
                              gateway: gateway,
                              device: device,
                              sharer: sharer,
                            ),
                          ),
                        ),
                        child: Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            border: version.id == quote.currentVersionId
                                ? Border.all(
                                    color: AppColors.primary,
                                    width: 1.5,
                                  )
                                : null,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Version ${version.number}'
                                      '${version.id == quote.currentVersionId ? ' (now)' : ''}',
                                      style: AppTheme.text(
                                        14,
                                        color: AppColors.ink,
                                        weight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    quoteDate(version.createdAt),
                                    style: AppTheme.text(
                                      12,
                                      color: AppColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 5),
                              Text(
                                money(version.total),
                                style: AppTheme.text(
                                  24,
                                  color: AppColors.ink,
                                  weight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                version.number == 1
                                    ? 'First quote'
                                    : version.changes.isEmpty
                                    ? 'Revised quote'
                                    : '${_changeLabel(version.changes.first.field)} '
                                          '${_changeValue(version.changes.first.oldValue, version.changes.first.field)} '
                                          'to ${_changeValue(version.changes.first.newValue, version.changes.first.field)}',
                                style: AppTheme.text(
                                  13,
                                  color: AppColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
            child: AppButton(
              label: 'Change by voice or text',
              style: AppButtonStyle.primary,
              onPressed: () async {
                final updated = await Navigator.of(context).push<QuoteData>(
                  MaterialPageRoute(
                    builder: (_) => ReviseScreen(
                      quote: quote,
                      gateway: gateway,
                      device: device,
                    ),
                  ),
                );
                if (updated != null && context.mounted) {
                  Navigator.of(context).pop();
                }
              },
            ),
          ),
        ],
      ),
    ),
  );
}

class ReviseScreen extends StatefulWidget {
  const ReviseScreen({
    super.key,
    required this.quote,
    required this.gateway,
    required this.device,
  });
  final QuoteData quote;
  final QuoteGateway gateway;
  final CaptureDevice device;
  @override
  State<ReviseScreen> createState() => _ReviseScreenState();
}

class _ReviseScreenState extends State<ReviseScreen>
    with WidgetsBindingObserver {
  final _text = TextEditingController();
  bool _busy = false;
  bool _recording = false;
  String? _voicePath;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _recording) {
      unawaited(_stop(send: false));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_recording) unawaited(widget.device.stopRecording());
    _text.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.device.startRecording();
      if (mounted) setState(() => _recording = true);
    } on CapturePermissionDenied {
      if (mounted) {
        setState(
          () => _error = 'Microphone permission was refused. Type the change.',
        );
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not start recording.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop({bool send = true}) async {
    if (!_recording) return;
    _recording = false;
    try {
      final path = await widget.device.stopRecording();
      if (mounted) setState(() => _voicePath = path);
      if (path != null && send) await _submit(path: path);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not save recording.');
    }
  }

  Future<void> _submit({String? path}) async {
    if (_busy || (path == null && _text.text.trim().isEmpty)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final draft = path == null
          ? await widget.gateway.reviseText(widget.quote.id, _text.text.trim())
          : await widget.gateway.reviseFile(widget.quote.id, path);
      if (path != null) {
        unawaited(
          File(path).delete().then<void>((_) {}, onError: (Object _) {}),
        );
        _voicePath = null;
      }
      if (!mounted) return;
      final updated = await Navigator.of(context).push<QuoteData>(
        MaterialPageRoute(
          builder: (_) => RevisionReviewScreen(
            quote: widget.quote,
            draft: draft,
            gateway: widget.gateway,
            device: widget.device,
            instructionText: path == null ? _text.text.trim() : null,
          ),
        ),
      );
      if (updated != null && mounted) Navigator.of(context).pop(updated);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = _revisionError(
            error,
            path == null ? 'words' : 'recording',
            'Could not prepare change. Try again.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.deep,
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Back(onTap: () => Navigator.of(context).pop()),
            Text(
              'Change the quote',
              style: AppTheme.text(29, weight: FontWeight.w800),
            ),
            const SizedBox(height: 14),
            Text(
              'Tell us exactly what should change for ${widget.quote.customerName}.',
              style: AppTheme.text(15, color: AppColors.mutedOnDeep),
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _text,
              maxLines: 4,
              onChanged: (_) => setState(() {}),
              style: AppTheme.inputText,
              decoration: const InputDecoration(
                filled: true,
                fillColor: AppColors.paper,
                hintText: 'e.g. Make workmanship 400 000',
              ),
            ),
            const SizedBox(height: 12),
            AppButton(
              label: _busy ? 'Please wait...' : 'Check the change',
              onPressed: _busy || _text.text.trim().isEmpty ? null : _submit,
            ),
            const SizedBox(height: 12),
            AppButton(
              label: _recording ? 'Stop and check' : 'Talk the change',
              style: AppButtonStyle.outline,
              onPressed: _busy ? null : () => _recording ? _stop() : _start(),
            ),
            if (_voicePath != null)
              TextButton(
                onPressed: _busy ? null : () => _submit(path: _voicePath),
                child: const Text('Retry voice change'),
              ),
            if (_error != null)
              Text(_error!, style: AppTheme.text(14, color: AppColors.focus)),
          ],
        ),
      ),
    ),
  );
}

String _changeLabel(String field) {
  if (field.startsWith('items.')) {
    final parts = field.split('.');
    final index = int.tryParse(parts[1]);
    final suffix = parts.length > 2 ? parts[2].replaceAll('_', ' ') : 'item';
    return 'Item ${(index ?? 0) + 1} $suffix';
  }
  return field.replaceAll('_', ' ');
}

String _changeValue(Object? value, String field) {
  if (value == null) return 'Removed';
  if (value is int &&
      (field.contains('price') ||
          field == 'workmanship' ||
          field == 'transport' ||
          field == 'stated_total' ||
          field.endsWith('.amount'))) {
    return money(value);
  }
  if (value is List) return value.join(', ');
  if (value is Map) return (value['description'] ?? 'Item').toString();
  return value.toString();
}

class RevisionReviewScreen extends StatefulWidget {
  const RevisionReviewScreen({
    super.key,
    required this.quote,
    required this.draft,
    required this.gateway,
    required this.device,
    this.instructionText,
  });
  final QuoteData quote;
  final DraftData draft;
  final QuoteGateway gateway;
  final CaptureDevice device;
  final String? instructionText;
  @override
  State<RevisionReviewScreen> createState() => _RevisionReviewScreenState();
}

class _RevisionReviewScreenState extends State<RevisionReviewScreen> {
  late DraftData _draft = widget.draft;
  final _answer = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _answer.dispose();
    super.dispose();
  }

  Future<void> _answerQuestion() async {
    if (_busy || _answer.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final updated = await widget.gateway.answerRevisionText(
        _draft.id,
        _answer.text.trim(),
      );
      if (mounted) {
        setState(() {
          _draft = updated;
          _answer.clear();
        });
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = _revisionError(
            error,
            'words',
            'Could not save answer. Try again.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirm() async {
    if (_busy || !_draft.ready || _draft.changes.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final quote = await widget.gateway.confirmRevision(
        widget.quote.id,
        _draft.id,
      );
      if (mounted) Navigator.of(context).pop(quote);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = _revisionError(
            error,
            'words',
            'Could not confirm change. Try again.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.deep,
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 38, 24, 16),
              children: [
                Text(
                  'Check the change',
                  textAlign: TextAlign.center,
                  style: AppTheme.text(29, weight: FontWeight.w800),
                ),
                const SizedBox(height: 28),
                if (widget.instructionText != null &&
                    widget.instructionText!.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Text(
                      widget.instructionText!,
                      style: AppTheme.text(19, weight: FontWeight.w800),
                    ),
                  ),
                const SizedBox(height: 24),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppColors.paper,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_draft.changes.isEmpty)
                        Text(
                          'No clear change yet.',
                          style: AppTheme.text(15, color: AppColors.ink),
                        ),
                      for (final change in _draft.changes)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _changeLabel(change.field),
                                style: AppTheme.text(
                                  13,
                                  color: AppColors.muted,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Wrap(
                                spacing: 9,
                                runSpacing: 3,
                                children: [
                                  Text(
                                    _changeValue(change.oldValue, change.field),
                                    style:
                                        AppTheme.text(
                                          16,
                                          color: AppColors.muted,
                                          weight: FontWeight.w700,
                                        ).copyWith(
                                          decoration:
                                              TextDecoration.lineThrough,
                                        ),
                                  ),
                                  Text(
                                    _changeValue(change.newValue, change.field),
                                    style: AppTheme.text(
                                      19,
                                      color: AppColors.primary,
                                      weight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      const Divider(color: AppColors.line),
                      _AmountRow('New total', money(_draft.total)),
                    ],
                  ),
                ),
                if (_draft.questions.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Text(
                    _draft.questions.first.message,
                    style: AppTheme.text(16, color: AppColors.paper),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _answer,
                    onChanged: (_) => setState(() {}),
                    style: AppTheme.inputText,
                    decoration: const InputDecoration(
                      filled: true,
                      fillColor: AppColors.paper,
                      hintText: 'Type the answer',
                    ),
                  ),
                  const SizedBox(height: 8),
                  AppButton(
                    label: 'Save answer',
                    onPressed: _busy || _answer.text.trim().isEmpty
                        ? null
                        : _answerQuestion,
                  ),
                ],
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      _error!,
                      style: AppTheme.text(14, color: AppColors.focus),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
            child: Column(
              children: [
                AppButton(
                  label: 'E correct',
                  onPressed: _busy || !_draft.ready || _draft.changes.isEmpty
                      ? null
                      : _confirm,
                ),
                const SizedBox(height: 10),
                AppButton(
                  label: 'Talk or type again',
                  style: AppButtonStyle.outline,
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                ),
                TextButton(
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class ReportWrongQuoteScreen extends StatefulWidget {
  const ReportWrongQuoteScreen({
    super.key,
    required this.quote,
    required this.gateway,
  });
  final QuoteData quote;
  final QuoteGateway gateway;
  @override
  State<ReportWrongQuoteScreen> createState() => _ReportWrongQuoteScreenState();
}

class _ReportWrongQuoteScreenState extends State<ReportWrongQuoteScreen> {
  late final _input = TextEditingController(
    text: widget.quote.current.fields['transcript'] as String? ?? '',
  );
  final _correction = TextEditingController();
  bool _agreed = false;
  bool _busy = false;
  bool _saved = false;
  String? _error;

  @override
  void dispose() {
    _input.dispose();
    _correction.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy ||
        !_agreed ||
        _input.text.trim().isEmpty ||
        _correction.text.trim().isEmpty) {
      return;
    }
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Send this report?'),
        content: const Text(
          'Your original input and correction will be saved for review.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('I agree, send'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.gateway.reportWrongQuote(
        widget.quote.id,
        _input.text.trim(),
        _correction.text.trim(),
      );
      if (mounted) setState(() => _saved = true);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not save report. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.mint,
    body: SafeArea(
      child: Column(
        children: [
          _Back(onTap: () => Navigator.of(context).pop()),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
              child: _saved
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Report saved',
                          style: AppTheme.text(
                            29,
                            color: AppColors.ink,
                            weight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Thank you. Your correction is saved for review.',
                          style: AppTheme.text(15, color: AppColors.muted),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Report wrong quote',
                          style: AppTheme.text(
                            29,
                            color: AppColors.ink,
                            weight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Tell us what you sent and how it should read. Nothing is saved until you agree to send this report.',
                          style: AppTheme.text(15, color: AppColors.muted),
                        ),
                        const SizedBox(height: 22),
                        Text(
                          'Original input',
                          style: AppTheme.text(
                            15,
                            color: AppColors.ink,
                            weight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _input,
                          maxLines: 4,
                          maxLength: 5000,
                          onChanged: (_) => setState(() {}),
                          style: AppTheme.inputText,
                          decoration: const InputDecoration(
                            filled: true,
                            fillColor: AppColors.paper,
                            hintText: 'What did you say or send?',
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Correct version',
                          style: AppTheme.text(
                            15,
                            color: AppColors.ink,
                            weight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _correction,
                          maxLines: 4,
                          maxLength: 5000,
                          onChanged: (_) => setState(() {}),
                          style: AppTheme.inputText,
                          decoration: const InputDecoration(
                            filled: true,
                            fillColor: AppColors.paper,
                            hintText: 'What should it say?',
                          ),
                        ),
                        CheckboxListTile(
                          value: _agreed,
                          onChanged: _busy
                              ? null
                              : (value) =>
                                    setState(() => _agreed = value ?? false),
                          title: Text(
                            'I agree to send this input and correction for review.',
                            style: AppTheme.text(14, color: AppColors.ink),
                          ),
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding: EdgeInsets.zero,
                        ),
                        if (_error != null)
                          Text(
                            _error!,
                            style: AppTheme.text(14, color: AppColors.danger),
                          ),
                        const SizedBox(height: 12),
                        AppButton(
                          label: _busy ? 'Saving...' : 'Send report',
                          style: AppButtonStyle.primary,
                          onPressed:
                              _busy ||
                                  !_agreed ||
                                  _input.text.trim().isEmpty ||
                                  _correction.text.trim().isEmpty
                              ? null
                              : _submit,
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    ),
  );
}
