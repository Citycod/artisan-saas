import 'dart:async';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/auth_api.dart';
import '../data/session_profile_model.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

enum AuthStep { phone, code, passwordSetup, forgot, business, privacy }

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
  final _otherWork = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  late AuthStep _step = widget.initialStep;
  String? _trade;
  String? _logoPath;
  bool _useEmail = true;
  bool _registeringEmail = false;
  bool _useOldPassword = false;
  bool _resetSent = false;
  bool _phoneAvailable = false;
  bool _emailAvailable = true;
  String? _verifiedEmail;
  bool _agreed = false;
  bool _keepMedia = false;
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
    _otherWork.dispose();
    _email.dispose();
    _password.dispose();
    _confirmPassword.dispose();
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
      if (!_registeringEmail) {
        final profileComplete = _useOldPassword
            ? await widget.gateway.loginWithLegacyPassword(
                email,
                _password.text,
              )
            : await widget.gateway.loginWithPin(email, _password.text);
        widget.sessionProfile?.signedInNow();
        if (!mounted) return;
        final profile = await widget.gateway.profile();
        if (!mounted) return;
        _password.clear();
        widget.sessionProfile?.profile = profile;
        if (profile['has_pin'] == false) {
          _useOldPassword = false;
          setState(() => _step = AuthStep.passwordSetup);
        } else if (!profileComplete) {
          setState(() => _step = AuthStep.business);
        } else if (profile['consented'] == true) {
          widget.onComplete();
        } else {
          setState(() => _step = AuthStep.privacy);
        }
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
    if (_useEmail) {
      setState(() => _step = AuthStep.passwordSetup);
    } else if (profileComplete) {
      final profile = await widget.gateway.profile();
      if (!mounted) return;
      if (profile['consented'] == true) {
        widget.onComplete();
      } else {
        setState(() => _step = AuthStep.privacy);
      }
    } else {
      setState(() => _step = AuthStep.business);
    }
  });

  Future<void> _savePassword() => _perform(() async {
    if (!RegExp(r'^[0-9]{4}$').hasMatch(_password.text)) {
      setState(() => _error = 'Use exactly four numbers for your PIN.');
      return;
    }
    if (_password.text != _confirmPassword.text) {
      setState(() => _error = 'PINs do not match.');
      return;
    }
    final profile = await widget.gateway.setPinAndReturnProfile(_password.text);
    _password.clear();
    _confirmPassword.clear();
    widget.sessionProfile?.profile = profile;
    if (!mounted) return;
    if (profile['business_name'] == null || profile['trade'] == null) {
      setState(() => _step = AuthStep.business);
    } else if (profile['consented'] != true) {
      setState(() => _step = AuthStep.privacy);
    } else {
      widget.onComplete();
    }
  });

  Future<void> _requestReset() => _perform(() async {
    final email = _email.text.trim();
    if (!email.contains('@') || !email.contains('.')) {
      setState(() => _error = 'Enter a valid email address.');
      return;
    }
    await widget.gateway.requestPasswordReset(email);
    if (mounted) setState(() => _resetSent = true);
  });

  Future<void> _saveBusiness() => _perform(() async {
    final name = _business.text.trim();
    final work = _trade == 'Another work' ? _otherWork.text.trim() : _trade;
    if (name.isEmpty || work == null || work.isEmpty) {
      setState(() => _error = 'Enter your business name and work.');
      return;
    }
    final profile = await widget.gateway.saveProfileAndReturn(name, work);
    widget.sessionProfile?.profile = profile;
    var optionalStepFailed = false;
    if (_logoPath != null) {
      try {
        await widget.gateway.uploadLogo(_logoPath!);
      } catch (_) {
        optionalStepFailed = true;
      }
    }
    if (!mounted) return;
    if (_email.text.trim().isNotEmpty && _email.text.trim() != _verifiedEmail) {
      try {
        await showEmailVerification(
          context,
          widget.gateway,
          _email.text.trim(),
        );
      } catch (_) {
        optionalStepFailed = true;
      }
    }
    if (!mounted) return;
    setState(() => _step = AuthStep.privacy);
    if (optionalStepFailed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Business saved. Add logo or email later in Your business.',
          ),
        ),
      );
    }
  });

  Future<void> _savePrivacy() => _perform(() async {
    if (!_agreed) {
      setState(() => _error = 'Please agree before continuing.');
      return;
    }
    await widget.gateway.savePrivacy(keepMedia: _keepMedia);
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
                                  _step = switch (_step) {
                                    AuthStep.forgot => AuthStep.phone,
                                    AuthStep.passwordSetup => AuthStep.phone,
                                    AuthStep.privacy => AuthStep.business,
                                    AuthStep.business when !_useEmail =>
                                      AuthStep.code,
                                    _ => AuthStep.phone,
                                  };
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
                                ? _registeringEmail
                                      ? 'Create your account'
                                      : 'Welcome back'
                                : 'Enter your phone\nnumber',
                          AuthStep.code => 'Enter the code',
                          AuthStep.passwordSetup => 'Create a 4-digit PIN',
                          AuthStep.forgot => 'Reset PIN',
                          AuthStep.business => 'Your business',
                          AuthStep.privacy => 'Your information',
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
                          AuthStep.phone =>
                            _useEmail && !_registeringEmail
                                ? _useOldPassword
                                      ? 'Sign in once with your old password, then create a PIN.'
                                      : 'Sign in with your email and 4-digit PIN.'
                                : 'We go send you code.',
                          AuthStep.code =>
                            _useEmail
                                ? 'We send am to ${_email.text.trim()}'
                                : 'We send am to +$_fullPhone',
                          AuthStep.passwordSetup =>
                            'Use this PIN next time you sign in. Keep am safe.',
                          AuthStep.forgot =>
                            _resetSent
                                ? 'If this email has an account, a reset link is on its way. Check your inbox and spam.'
                                : 'We will email you a one-time reset link.',
                          AuthStep.business =>
                            'This one go show for your quote.',
                          AuthStep.privacy =>
                            'Choose how we use and keep your inputs.',
                        },
                        style: const TextStyle(
                          color: AppColors.mutedOnDeep,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 20),
                      if (_step == AuthStep.phone) ...[
                        if (_useEmail) _emailLoginFields() else _phoneFields(),
                        if (_useEmail && !_registeringEmail) ...[
                          const SizedBox(height: 18),
                          _passwordField(
                            _password,
                            _useOldPassword
                                ? 'Existing password'
                                : '4-digit PIN',
                            AutofillHints.password,
                            pinOnly: !_useOldPassword,
                          ),
                          TextButton(
                            onPressed: () => setState(() {
                              _useOldPassword = !_useOldPassword;
                              _password.clear();
                              _error = null;
                            }),
                            child: Text(
                              _useOldPassword
                                  ? 'Use PIN instead'
                                  : 'Use existing password',
                              style: const TextStyle(color: AppColors.bright),
                            ),
                          ),
                          TextButton(
                            onPressed: () => setState(() {
                              _step = AuthStep.forgot;
                              _error = null;
                            }),
                            child: const Text(
                              'Forgot PIN?',
                              style: TextStyle(color: AppColors.bright),
                            ),
                          ),
                        ],
                        if (_useEmail)
                          TextButton(
                            onPressed: () => setState(() {
                              _registeringEmail = !_registeringEmail;
                              _password.clear();
                              _error = null;
                            }),
                            child: Text(
                              _registeringEmail
                                  ? 'Already have a PIN? Sign in'
                                  : 'Create account or set PIN for an existing account',
                              style: const TextStyle(color: AppColors.bright),
                            ),
                          ),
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
                      if (_step == AuthStep.passwordSetup) ...[
                        _passwordField(
                          _password,
                          '4-digit PIN',
                          AutofillHints.newPassword,
                          pinOnly: true,
                        ),
                        const SizedBox(height: 16),
                        _passwordField(
                          _confirmPassword,
                          'Confirm PIN',
                          AutofillHints.newPassword,
                          pinOnly: true,
                        ),
                      ],
                      if (_step == AuthStep.forgot) _emailLoginFields(),
                      if (_step == AuthStep.business) _businessFields(),
                      if (_step == AuthStep.privacy) _privacyFields(),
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
                          AuthStep.passwordSetup => _savePassword,
                          AuthStep.forgot =>
                            _resetSent
                                ? () => setState(() {
                                    _step = AuthStep.phone;
                                    _resetSent = false;
                                  })
                                : _requestReset,
                          AuthStep.business => _saveBusiness,
                          AuthStep.privacy => _savePrivacy,
                        },
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.paper,
                    shape: const StadiumBorder(),
                  ),
                  child: _busy
                      ? const CircularProgressIndicator(color: AppColors.paper)
                      : Text(
                          switch (_step) {
                            AuthStep.phone =>
                              _useEmail && !_registeringEmail
                                  ? 'Sign in'
                                  : 'Send code',
                            AuthStep.code => 'Continue',
                            AuthStep.passwordSetup => 'Save PIN',
                            AuthStep.forgot =>
                              _resetSent
                                  ? 'Back to sign in'
                                  : 'Send reset link',
                            AuthStep.business => 'Finish',
                            AuthStep.privacy => 'Agree and continue',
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
        style: AppTheme.inputText,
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

  Widget _passwordField(
    TextEditingController controller,
    String label,
    String hint, {
    bool pinOnly = false,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(color: AppColors.mutedOnDeep)),
      const SizedBox(height: 12),
      TextField(
        controller: controller,
        obscureText: true,
        keyboardType: pinOnly ? TextInputType.number : TextInputType.text,
        inputFormatters: pinOnly
            ? [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(4),
              ]
            : null,
        autofillHints: [hint],
        style: AppTheme.inputText,
        decoration: InputDecoration(
          hintText: label,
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
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppColors.ink,
              ),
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
              style: AppTheme.text(
                18,
                weight: FontWeight.bold,
                color: AppColors.ink,
              ),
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
        style: AppTheme.inputText,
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
            'Electrician',
            'Tiler',
            'Bricklayer',
            'Roofer',
            'POP Installer',
            'Furniture Maker',
            'Upholsterer',
            'Aluminium Fabricator',
            'Glass Installer',
            'Solar Installer',
            'AC Technician',
            'Generator Technician',
            'Mechanic',
            'Auto Electrician',
            'Phone Repairer',
            'Appliance Repairer',
            'Shoemaker',
            'Hairdresser',
            'Barber',
            'Caterer',
            'Baker',
            'Photographer',
            'Event Decorator',
            'Cleaner',
            'Another work',
          ])
            ChoiceChip(
              label: Text(work),
              selected: _trade == work,
              onSelected: (_) => setState(() => _trade = work),
              selectedColor: AppColors.primary,
              backgroundColor: AppColors.deep,
              labelStyle: TextStyle(color: AppColors.paper),
              side: const BorderSide(color: AppColors.outlineOnDeep),
            ),
        ],
      ),
      if (_trade == 'Another work') ...[
        const SizedBox(height: 12),
        TextField(
          controller: _otherWork,
          textCapitalization: TextCapitalization.words,
          style: AppTheme.inputText,
          maxLength: 100,
          decoration: const InputDecoration(
            labelText: 'Write your work',
            hintText: 'e.g. Sign maker',
            filled: true,
            fillColor: AppColors.paper,
          ),
        ),
      ],
      const SizedBox(height: 22),
      TextField(
        controller: _email,
        enabled: _verifiedEmail == null,
        keyboardType: TextInputType.emailAddress,
        style: AppTheme.inputText,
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

  Widget _privacyFields() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Your voice notes, photos, typed words and customer details are sent to our server and Google Gemini to prepare a quote. We save the confirmed quote for you. Only you can open your saved inputs in this app.',
        style: TextStyle(color: AppColors.paper, fontSize: 16, height: 1.5),
      ),
      const SizedBox(height: 22),
      const Text(
        'Keep uploaded voice notes and images',
        style: TextStyle(color: AppColors.paper, fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 10,
        runSpacing: 8,
        children: [
          ChoiceChip(
            label: const Text('Delete after 30 days'),
            selected: !_keepMedia,
            onSelected: (_) => setState(() => _keepMedia = false),
            selectedColor: AppColors.primary,
            backgroundColor: AppColors.surface,
            labelStyle: const TextStyle(color: AppColors.paper),
          ),
          ChoiceChip(
            label: const Text('Keep until I delete'),
            selected: _keepMedia,
            onSelected: (_) => setState(() => _keepMedia = true),
            selectedColor: AppColors.primary,
            backgroundColor: AppColors.surface,
            labelStyle: const TextStyle(color: AppColors.paper),
          ),
        ],
      ),
      const SizedBox(height: 12),
      const Text(
        'You can change this choice later in Your business and delete individual uploads from a quote.',
        style: TextStyle(color: AppColors.mutedOnDeep),
      ),
      const SizedBox(height: 20),
      CheckboxListTile(
        value: _agreed,
        onChanged: (value) => setState(() => _agreed = value ?? false),
        activeColor: AppColors.bright,
        checkColor: AppColors.deep,
        controlAffinity: ListTileControlAffinity.leading,
        contentPadding: EdgeInsets.zero,
        title: const Text(
          'I agree to this use of my inputs and customer details.',
          style: TextStyle(color: AppColors.paper),
        ),
      ),
      const Text(
        'Questions or deletion requests: uplix28@gmail.com',
        style: TextStyle(color: AppColors.mutedOnDeep),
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
  bool _keepMedia = false;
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
        _keepMedia = profile['keep_media'] as bool? ?? false;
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
      await widget.gateway.savePrivacy(keepMedia: _keepMedia);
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
                              style: TextButton.styleFrom(
                                foregroundColor: AppColors.paper,
                              ),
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
                            style: AppTheme.inputText,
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
                            style: AppTheme.inputText,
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
                            style: AppTheme.inputText,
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
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.paper,
                            ),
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
                              style: AppTheme.inputText,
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
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.paper,
                              side: const BorderSide(
                                color: AppColors.mutedOnDeep,
                              ),
                            ),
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
                              style: TextButton.styleFrom(
                                foregroundColor: AppColors.paper,
                              ),
                              child: const Text('Log out'),
                            ),
                          const SizedBox(height: 20),
                          const Text(
                            'Uploaded voice notes and images',
                            style: TextStyle(
                              color: AppColors.paper,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              ChoiceChip(
                                label: const Text('Delete after 30 days'),
                                selected: !_keepMedia,
                                onSelected: (_) =>
                                    setState(() => _keepMedia = false),
                                selectedColor: AppColors.primary,
                                backgroundColor: AppColors.surface,
                                labelStyle: const TextStyle(
                                  color: AppColors.paper,
                                ),
                              ),
                              ChoiceChip(
                                label: const Text('Keep until I delete'),
                                selected: _keepMedia,
                                onSelected: (_) =>
                                    setState(() => _keepMedia = true),
                                selectedColor: AppColors.primary,
                                backgroundColor: AppColors.surface,
                                labelStyle: const TextStyle(
                                  color: AppColors.paper,
                                ),
                              ),
                            ],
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
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.paper,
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
                    style: AppTheme.inputText,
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
