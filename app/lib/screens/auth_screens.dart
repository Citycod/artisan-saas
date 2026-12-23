import 'dart:async';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/auth_api.dart';
import '../data/session_profile_model.dart';
import '../theme/app_colors.dart';

enum AuthStep { phone, code, business }

class AuthScreens extends StatefulWidget {
  const AuthScreens({
    super.key,
    required this.gateway,
    required this.onComplete,
    this.initialStep = AuthStep.phone,
    this.sessionProfile,
  });
  final AuthGateway gateway;
  final VoidCallback onComplete;
  final AuthStep initialStep;
  final SessionProfileModel? sessionProfile;

  @override
  State<AuthScreens> createState() => _AuthScreensState();
}

class _AuthScreensState extends State<AuthScreens> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  final _business = TextEditingController();
  final _email = TextEditingController();
  late AuthStep _step = widget.initialStep;
  String? _trade;
  String? _logoPath;
  bool _useEmail = true;
  bool _phoneAvailable = false;
  bool _emailAvailable = true;
  String? _verifiedEmail;
  String? _error;
  bool _busy = false;
  int _resendSeconds = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    unawaited(_loadMethods());
  }

  Future<void> _loadMethods() async {
    try {
      final methods = await widget.gateway.availableMethods();
      if (!mounted) return;
      setState(() {
        _emailAvailable = methods['email'] == true;
        _phoneAvailable = methods['phone'] == true;
        if (!_emailAvailable && _phoneAvailable) {
          _useEmail = false;
        }
      });
    } catch (_) {
      // The email form remains available to retry a temporary network failure.
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _phone.dispose();
    _code.dispose();
    _business.dispose();
    _email.dispose();
    super.dispose();
  }

  void _startTimer() {
    _timer?.cancel();
    setState(() => _resendSeconds = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      setState(() => _resendSeconds--);
      if (_resendSeconds <= 0) timer.cancel();
    });
  }

  String get _fullPhone =>
      '234${_phone.text.trim().replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^0'), '')}';

  Future<void> _perform(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on AuthFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not connect. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendCode() => _perform(() async {
    if (_useEmail) {
      final email = _email.text.trim();
      if (!email.contains('@') || !email.contains('.')) {
        setState(() => _error = 'Enter a valid email address.');
        return;
      }
      await widget.gateway.sendEmailLoginCode(email);
      if (!mounted) return;
      setState(() => _step = AuthStep.code);
      _startTimer();
      return;
    }
    if (!RegExp(r'^0?[789][01]\d{8}$').hasMatch(_phone.text.trim())) {
      setState(() => _error = 'Enter a valid mobile number.');
      return;
    }
    await widget.gateway.sendCode(_fullPhone);
    if (!mounted) return;
    setState(() => _step = AuthStep.code);
    _startTimer();
  });

  Future<void> _verify() => _perform(() async {
    if (_code.text.length != 6) {
      setState(() => _error = 'Enter all six numbers.');
      return;
    }
    final profileComplete = _useEmail
        ? await widget.gateway.verifyEmailLogin(_email.text.trim(), _code.text)
        : await widget.gateway.verify(_fullPhone, _code.text);
    if (_useEmail) _verifiedEmail = _email.text.trim();
    widget.sessionProfile?.signedInNow();
    if (!mounted) return;
    if (profileComplete) {
      widget.onComplete();
    } else {
      setState(() => _step = AuthStep.business);
    }
  });

  Future<void> _saveBusiness() => _perform(() async {
    final name = _business.text.trim();
    if (name.isEmpty || _trade == null) {
      setState(() => _error = 'Enter your business name and work.');
      return;
    }
    await widget.gateway.saveProfile(name, _trade!);
    if (_logoPath != null) await widget.gateway.uploadLogo(_logoPath!);
    if (!mounted) return;
    if (_email.text.trim().isNotEmpty && _email.text.trim() != _verifiedEmail) {
      await showEmailVerification(context, widget.gateway, _email.text.trim());
    }
    await widget.sessionProfile?.loadProfile();
    if (mounted) widget.onComplete();
  });

  @override
  Widget build(BuildContext context) {
    final small = MediaQuery.sizeOf(context).height < 700;
    return Scaffold(
      backgroundColor: AppColors.deep,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 18),
                      TextButton(
                        onPressed: _step == AuthStep.phone
                            ? () => Navigator.maybePop(context)
                            : () {
                                setState(() {
                                  _error = null;
                                  _step =
                                      _step == AuthStep.business &&
                                          widget.initialStep !=
                                              AuthStep.business
                                      ? AuthStep.code
                                      : AuthStep.phone;
                                });
                              },
                        child: const Text(
                          'Back',
                          style: TextStyle(color: AppColors.paper),
                        ),
                      ),
                      SizedBox(height: small ? 12 : 24),
                      Text(
                        switch (_step) {
                          AuthStep.phone =>
                            _useEmail
                                ? 'Enter your email\naddress'
                                : 'Enter your phone\nnumber',
                          AuthStep.code => 'Enter the code',
                          AuthStep.business => 'Your business',
                        },
                        style: const TextStyle(
                          color: AppColors.paper,
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          height: 1.17,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        switch (_step) {
                          AuthStep.phone => 'We go send you code.',
                          AuthStep.code =>
                            _useEmail
                                ? 'We send am to ${_email.text.trim()}'
                                : 'We send am to +$_fullPhone',
                          AuthStep.business =>
                            'This one go show for your quote.',
                        },
                        style: const TextStyle(
                          color: AppColors.mutedOnDeep,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 20),
                      if (_step == AuthStep.phone) ...[
                        if (_useEmail) _emailLoginFields() else _phoneFields(),
                        if ((_useEmail && _phoneAvailable) ||
                            (!_useEmail && _emailAvailable))
                          TextButton(
                            onPressed: () => setState(() {
                              _useEmail = !_useEmail;
                              _error = null;
                              _code.clear();
                            }),
                            child: Text(
                              _useEmail
                                  ? 'Use phone instead'
                                  : 'Use email instead',
                              style: const TextStyle(color: AppColors.bright),
                            ),
                          ),
                      ],
                      if (_step == AuthStep.code) _codeFields(),
                      if (_step == AuthStep.business) _businessFields(),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: Text(
                            _error!,
                            style: const TextStyle(color: AppColors.focus),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 60,
                child: FilledButton(
                  onPressed: _busy
                      ? null
                      : switch (_step) {
                          AuthStep.phone => _sendCode,
                          AuthStep.code => _verify,
                          AuthStep.business => _saveBusiness,
                        },
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.bright,
                    foregroundColor: AppColors.deep,
                    shape: const StadiumBorder(),
                  ),
                  child: _busy
                      ? const CircularProgressIndicator(color: AppColors.deep)
                      : Text(
                          switch (_step) {
                            AuthStep.phone => 'Send code',
                            AuthStep.code => 'Continue',
                            AuthStep.business => 'Finish',
                          },
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 14),
            ],
          ),
        ),
      ),
    );
  }

  Widget _emailLoginFields() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Email address',
        style: TextStyle(color: AppColors.mutedOnDeep),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _email,
        keyboardType: TextInputType.emailAddress,
        autofillHints: const [AutofillHints.email],
        decoration: InputDecoration(
          hintText: 'you@example.com',
          filled: true,
          fillColor: AppColors.paper,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    ],
  );

  Widget _phoneFields() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Phone number',
        style: TextStyle(color: AppColors.mutedOnDeep),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Container(
            height: 60,
            padding: const EdgeInsets.symmetric(horizontal: 17),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.paper,
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Text(
              '+234',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(11),
              ],
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              decoration: InputDecoration(
                hintText: '803 000 0000',
                filled: true,
                fillColor: AppColors.paper,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
        ],
      ),
    ],
  );

  Widget _codeFields() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        height: 68,
        child: Stack(
          children: [
            Row(
              children: List.generate(
                6,
                (index) => Expanded(
                  child: Container(
                    margin: EdgeInsets.only(right: index == 5 ? 0 : 9),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: index < _code.text.length
                          ? AppColors.paper
                          : AppColors.surface,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      index < _code.text.length ? _code.text[index] : '',
                      style: const TextStyle(
                        color: AppColors.ink,
                        fontSize: 27,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: Opacity(
                opacity: 0.01,
                child: TextField(
                  controller: _code,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(border: InputBorder.none),
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 20),
      _resendSeconds > 0
          ? Text(
              'Send again in 0:${_resendSeconds.toString().padLeft(2, '0')}',
              style: const TextStyle(color: AppColors.mutedOnDeep),
            )
          : TextButton(
              onPressed: _busy
                  ? null
                  : () => _perform(() async {
                      if (_useEmail) {
                        await widget.gateway.sendEmailLoginCode(
                          _email.text.trim(),
                        );
                      } else {
                        await widget.gateway.sendCode(_fullPhone);
                      }
                      if (mounted) _startTimer();
                    }),
              child: const Text(
                'Send again',
                style: TextStyle(color: AppColors.bright),
              ),
            ),
    ],
  );

  Widget _businessFields() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Business name',
        style: TextStyle(color: AppColors.mutedOnDeep),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _business,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(
          hintText: 'e.g. Musa Wood Works',
          filled: true,
          fillColor: AppColors.paper,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide.none,
          ),
        ),
      ),
      const SizedBox(height: 20),
      const Text('Your work', style: TextStyle(color: AppColors.mutedOnDeep)),
      const SizedBox(height: 12),
      Wrap(
        spacing: 9,
        runSpacing: 8,
        children: [
          for (final work in const [
            'Carpenter',
            'Tailor',
            'Welder',
            'Plumber',
            'Painter',
            'Another work',
          ])
            ChoiceChip(
              label: Text(work),
              selected: _trade == work,
              onSelected: (_) => setState(() => _trade = work),
              selectedColor: AppColors.bright,
              backgroundColor: AppColors.deep,
              labelStyle: TextStyle(
                color: _trade == work ? AppColors.deep : AppColors.paper,
              ),
              side: const BorderSide(color: AppColors.outlineOnDeep),
            ),
        ],
      ),
      const SizedBox(height: 22),
      TextField(
        controller: _email,
        enabled: _verifiedEmail == null,
        keyboardType: TextInputType.emailAddress,
        decoration: const InputDecoration(
          labelText: 'Email (optional)',
          filled: true,
          fillColor: AppColors.paper,
        ),
      ),
      const SizedBox(height: 22),
      InkWell(
        onTap: () async {
          final photo = await ImagePicker().pickImage(
            source: ImageSource.gallery,
            imageQuality: 80,
            maxWidth: 1024,
            maxHeight: 1024,
          );
          if (photo != null && mounted) setState(() => _logoPath = photo.path);
        },
        child: Row(
          children: [
            Container(
              width: 88,
              height: 88,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Text(
                'Logo',
                style: TextStyle(color: AppColors.mutedOnDeep),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                _logoPath == null
                    ? 'Add your logo if you get one'
                    : 'Logo selected',
                style: const TextStyle(color: AppColors.mutedOnDeep),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.gateway, this.onLogout});
  final AuthGateway gateway;
  final Future<void> Function()? onLogout;
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _name = TextEditingController();
  final _trade = TextEditingController();
  final _bank = TextEditingController();
  final _accountName = TextEditingController();
  final _accountNumber = TextEditingController();
  final _email = TextEditingController();
  bool _emailVerified = false;
  bool _loading = true;
  bool _busy = false;
  bool _hasLogo = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final profile = await widget.gateway.profile();
      if (!mounted) return;
      _name.text = profile['business_name'] as String? ?? '';
      _trade.text = profile['trade'] as String? ?? '';
      _bank.text = profile['bank_name'] as String? ?? '';
      _accountName.text = profile['account_name'] as String? ?? '';
      _accountNumber.text = profile['account_number'] as String? ?? '';
      _email.text = profile['email'] as String? ?? '';
      _emailVerified = profile['email_verified'] as bool? ?? false;
      setState(() {
        _hasLogo = profile['has_logo'] as bool? ?? false;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Could not load your business.';
          _loading = false;
        });
      }
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.gateway.saveBank(
        _name.text.trim(),
        _trade.text.trim(),
        _bank.text.trim(),
        _accountName.text.trim(),
        _accountNumber.text.trim(),
      );
      if (!mounted) return;
      await context.read<SessionProfileModel>().loadProfile();
      if (mounted) Navigator.pop(context);
    } on AuthFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _chooseLogo() async {
    final photo = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 80,
      maxWidth: 1024,
      maxHeight: 1024,
    );
    if (photo == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.gateway.uploadLogo(photo.path);
      if (mounted) setState(() => _hasLogo = true);
    } on AuthFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _trade.dispose();
    _bank.dispose();
    _accountName.dispose();
    _accountNumber.dispose();
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.deep,
    appBar: AppBar(
      title: const Text('Your business'),
      backgroundColor: AppColors.deep,
      foregroundColor: AppColors.paper,
    ),
    body: SafeArea(
      child: _loading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.bright),
            )
          : Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_error != null) ...[
                            Text(
                              _error!,
                              style: const TextStyle(color: AppColors.focus),
                            ),
                            TextButton(
                              onPressed: _load,
                              child: const Text('Retry'),
                            ),
                          ],
                          const SizedBox(height: 20),
                          const Text(
                            'Business name',
                            style: TextStyle(color: AppColors.mutedOnDeep),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _name,
                            decoration: const InputDecoration(
                              filled: true,
                              fillColor: AppColors.paper,
                              hintText: 'Business name',
                            ),
                          ),
                          const SizedBox(height: 20),
                          const Text(
                            'Your work',
                            style: TextStyle(color: AppColors.mutedOnDeep),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _trade,
                            decoration: const InputDecoration(
                              filled: true,
                              fillColor: AppColors.paper,
                              hintText: 'Trade',
                            ),
                          ),
                          const SizedBox(height: 20),
                          const Text(
                            'Email (optional)',
                            style: TextStyle(color: AppColors.mutedOnDeep),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _email,
                            keyboardType: TextInputType.emailAddress,
                            onChanged: (_) =>
                                setState(() => _emailVerified = false),
                            decoration: const InputDecoration(
                              filled: true,
                              fillColor: AppColors.paper,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _emailVerified ? 'Verified' : 'Not verified',
                            style: const TextStyle(
                              color: AppColors.mutedOnDeep,
                            ),
                          ),
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () async {
                                    try {
                                      final verified =
                                          await showEmailVerification(
                                            context,
                                            widget.gateway,
                                            _email.text.trim(),
                                          );
                                      if (verified && mounted) {
                                        setState(() => _emailVerified = true);
                                      }
                                    } on AuthFailure catch (failure) {
                                      if (mounted) {
                                        setState(
                                          () => _error = failure.message,
                                        );
                                      }
                                    }
                                  },
                            child: const Text('Verify email'),
                          ),
                          const SizedBox(height: 20),
                          const Text(
                            'Bank details (optional)',
                            style: TextStyle(color: AppColors.mutedOnDeep),
                          ),
                          const SizedBox(height: 8),
                          for (final field in [
                            (_bank, 'Bank name', TextInputType.text),
                            (_accountName, 'Account name', TextInputType.name),
                            (
                              _accountNumber,
                              '10-digit account number',
                              TextInputType.number,
                            ),
                          ]) ...[
                            TextField(
                              controller: field.$1,
                              keyboardType: field.$3,
                              decoration: InputDecoration(
                                filled: true,
                                fillColor: AppColors.paper,
                                hintText: field.$2,
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: _busy ? null : _chooseLogo,
                            icon: const Icon(Icons.image_outlined),
                            label: Text(_hasLogo ? 'Change logo' : 'Add logo'),
                          ),
                          if (widget.onLogout != null)
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () async {
                                      Navigator.pop(context);
                                      await widget.onLogout!();
                                    },
                              child: const Text('Log out'),
                            ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(
                    width: double.infinity,
                    height: 60,
                    child: FilledButton(
                      onPressed: _busy ? null : _save,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.bright,
                        foregroundColor: AppColors.deep,
                      ),
                      child: const Text('Save business'),
                    ),
                  ),
                ],
              ),
            ),
    ),
  );
}

Future<bool> showEmailVerification(
  BuildContext context,
  AuthGateway gateway,
  String email,
) async {
  if (email.isEmpty) return false;
  await gateway.requestEmailCode(email);
  if (!context.mounted) return false;
  final code = TextEditingController();
  String? error;
  bool busy = false;
  try {
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
              title: const Text('Verify email'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Enter the six-digit code we sent to your email.'),
                  const SizedBox(height: 12),
                  TextField(
                    controller: code,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(6),
                    ],
                    decoration: const InputDecoration(labelText: 'Code'),
                  ),
                  if (error != null) Text(error!),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: busy
                      ? null
                      : () => Navigator.pop(dialogContext, false),
                  child: const Text('Later'),
                ),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          if (code.text.length != 6) {
                            setDialogState(
                              () => error = 'Enter all six numbers.',
                            );
                            return;
                          }
                          setDialogState(() {
                            busy = true;
                            error = null;
                          });
                          try {
                            await gateway.verifyEmailCode(email, code.text);
                            if (dialogContext.mounted) {
                              Navigator.pop(dialogContext, true);
                            }
                          } on AuthFailure catch (failure) {
                            setDialogState(() => error = failure.message);
                          } finally {
                            if (dialogContext.mounted) {
                              setDialogState(() => busy = false);
                            }
                          }
                        },
                  child: const Text('Verify'),
                ),
              ],
            ),
          ),
        ) ??
        false;
  } finally {
    code.dispose();
  }
}
