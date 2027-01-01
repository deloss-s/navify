import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../api/api_error.dart';
import '../api/server_config.dart';
import '../app_info.dart';
import '../state/session.dart';
import 'theme.dart';
import 'top_bar.dart';
import 'widgets/common.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _url = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _connecting = false;
  bool _showPassword = false;
  String? _error;
  bool _canRetry = false;

  @override
  void initState() {
    super.initState();
    _error = ref.read(sessionProvider).message;
    _url.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _url.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    if (_connecting) return;
    final url = normalizeServerUrl(_url.text);
    if (url == null) return _fail('Enter a server address.');
    if (_username.text.trim().isEmpty) return _fail('Enter your username.');
    if (_password.text.isEmpty) return _fail('Enter your password.');
    setState(() {
      _connecting = true;
      _error = null;
    });
    try {
      final warning = await ref
          .read(sessionProvider.notifier)
          .signIn(
            ServerConfig(
              url: url,
              username: _username.text.trim(),
              password: _password.text,
            ),
          );
      if (warning != null) showMessage(warning);
    } on ApiError catch (error) {
      _fail(error.message, retry: error.isNetwork);
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  void _fail(String message, {bool retry = false}) {
    if (!mounted) return;
    setState(() {
      _error = message;
      _canRetry = retry;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final insecure = normalizeServerUrl(_url.text)?.scheme == 'http';
    return Scaffold(
      body: Column(
        children: [
          const WindowDragArea(
            child: SizedBox(height: TopBar.height, width: double.infinity),
          ),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  24,
                  0,
                  24,
                  context.isTv ? _tvKeyboard : TopBar.height,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 360),
                  child: AutofillGroup(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          appName,
                          textAlign: TextAlign.center,
                          style: theme.displaySmall,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Connect to your Navidrome server',
                          textAlign: TextAlign.center,
                          style: theme.bodySmall!.copyWith(fontSize: 14),
                        ),
                        const SizedBox(height: 32),
                        _Field(
                          label: 'Server URL',
                          controller: _url,
                          hint: 'https://music.example.com',
                          // On a phone the keyboard would cover the rest.
                          autofocus: !context.isTouch,
                          keyboardType: TextInputType.url,
                        ),
                        if (insecure)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.lock_open_rounded,
                                  size: 16,
                                  color: context.accent,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'This connection is not encrypted. Use it '
                                    'only in a network you trust.',
                                    style: theme.bodySmall,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        const SizedBox(height: 16),
                        _Field(
                          label: 'Username',
                          controller: _username,
                          autofillHints: const [AutofillHints.username],
                        ),
                        const SizedBox(height: 16),
                        _Field(
                          label: 'Password',
                          controller: _password,
                          obscured: !_showPassword,
                          autofillHints: const [AutofillHints.password],
                          onSubmitted: () => unawaited(_connect()),
                          suffix: IconButton(
                            tooltip: _showPassword
                                ? 'Hide password'
                                : 'Show password',
                            onPressed: () =>
                                setState(() => _showPassword = !_showPassword),
                            icon: Icon(
                              _showPassword
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                            ),
                          ),
                        ),
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 16),
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                _error!,
                                style: theme.bodyMedium!.copyWith(
                                  color: AppColors.error,
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(height: 24),
                        FilledButton(
                          onPressed: _connecting
                              ? null
                              : () => unawaited(_connect()),
                          child: _connecting
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(
                                  _error != null && _canRetry
                                      ? 'Retry'
                                      : 'Connect',
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The keyboard of a TV floats over the lower half and does not tell. What is
/// typed must stay above it.
const _tvKeyboard = 320.0;

class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.controller,
    this.hint,
    this.autofocus = false,
    this.obscured = false,
    this.keyboardType,
    this.autofillHints,
    this.onSubmitted,
    this.suffix,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;
  final bool autofocus;
  final bool obscured;
  final TextInputType? keyboardType;
  final List<String>? autofillHints;
  final VoidCallback? onSubmitted;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ExcludeSemantics(
        child: Text(label, style: Theme.of(context).textTheme.titleSmall),
      ),
      const SizedBox(height: 8),
      Semantics(
        label: label,
        child: TextField(
          controller: controller,
          autofocus: autofocus,
          obscureText: obscured,
          scrollPadding: context.isTv
              ? const EdgeInsets.only(top: 40, bottom: _tvKeyboard)
              : const EdgeInsets.all(20),
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: keyboardType,
          autofillHints: autofillHints,
          textInputAction: onSubmitted == null
              ? TextInputAction.next
              : TextInputAction.done,
          onSubmitted: onSubmitted == null ? null : (_) => onSubmitted!(),
          decoration: InputDecoration(hintText: hint, suffixIcon: suffix),
        ),
      ),
    ],
  );
}
