import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:latlong2/latlong.dart';
import 'package:local_auth/local_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../widgets/theme_toggle_button.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  static const _kRememberEmailKey = 'remembered_email';
  static const _kBiometricEnabledKey = 'biometric_login_enabled';
  // Saved in the phone's secure storage (Android Keystore) only if the user
  // turns on fingerprint login. Logging out does NOT delete them, so the
  // fingerprint still works after a logout.
  static const _kSavedEmailKey = 'biometric_saved_email';
  static const _kSavedPasswordKey = 'biometric_saved_password';

  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  final _localAuth = LocalAuthentication();
  final _secureStorage = const FlutterSecureStorage();

  bool _isRegisterMode = false;
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _rememberMe = true;
  bool _biometricAvailable = false;
  bool _biometricEnabled = false;

  SupabaseClient get _supabase => Supabase.instance.client;

  bool get _supportsBiometricsOnPlatform {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS;
  }

  @override
  void initState() {
    super.initState();
    _initAuthPreferences();
  }

  Future<void> _initAuthPreferences() async {
    try {
      final savedEmail = await _secureStorage.read(key: _kRememberEmailKey);
      final bioEnabledRaw =
          await _secureStorage.read(key: _kBiometricEnabledKey);

      bool bioAvailable = false;
      if (_supportsBiometricsOnPlatform) {
        final canCheck = await _localAuth.canCheckBiometrics;
        final isSupported = await _localAuth.isDeviceSupported();
        bioAvailable = canCheck || isSupported;
      }

      if (!mounted) return;
      setState(() {
        if (savedEmail != null && savedEmail.isNotEmpty) {
          _emailController.text = savedEmail;
          _rememberMe = true;
        }
        _biometricAvailable = bioAvailable;
        _biometricEnabled = bioAvailable && (bioEnabledRaw == 'true');
      });
    } catch (_) {
      // Ignore storage/capability errors on unsupported platforms
    }
  }

  Future<void> _persistRememberMe() async {
    if (_rememberMe && _emailController.text.trim().isNotEmpty) {
      await _secureStorage.write(
        key: _kRememberEmailKey,
        value: _emailController.text.trim(),
      );
    } else {
      await _secureStorage.delete(key: _kRememberEmailKey);
    }
  }

  void _goToHome() {
    if (!mounted) return;
    Navigator.pushReplacementNamed(context, '/home');
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Theme.of(context).colorScheme.error : null,
      ),
    );
  }

  Future<void> _submit() async {
    final isValid = _formKey.currentState?.validate() ?? false;
    if (!isValid) return;

    setState(() => _isLoading = true);

    final email = _emailController.text.trim();
    final password = _passwordController.text;

    try {
      if (_isRegisterMode) {
        final response = await _supabase.auth.signUp(
          email: email,
          password: password,
        );
        await _persistRememberMe();

        if (!mounted) return;
        if (response.session != null) {
          _showMessage('Account created. Welcome to OptiRoutesLeb!');
          _goToHome();
        } else {
          setState(() => _isRegisterMode = false);
          _showMessage(
            'Registration successful. Check your email to confirm your account, then sign in.',
          );
        }
      } else {
        await _supabase.auth.signInWithPassword(
          email: email,
          password: password,
        );

        await _persistRememberMe();

        if (_biometricAvailable && !_biometricEnabled) {
          await _promptEnableBiometrics(email, password);
        } else if (_biometricEnabled) {
          // Keep the saved login up to date (e.g. after a password change).
          await _saveBiometricCredentials(email, password);
        }

        _goToHome();
      }
    } on AuthException catch (error) {
      _showMessage(error.message, isError: true);
    } catch (error) {
      _showMessage('Authentication failed: $error', isError: true);
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _saveBiometricCredentials(String email, String password) async {
    await _secureStorage.write(key: _kSavedEmailKey, value: email);
    await _secureStorage.write(key: _kSavedPasswordKey, value: password);
  }

  Future<void> _promptEnableBiometrics(String email, String password) async {
    if (!mounted || !_biometricAvailable) return;
    final enable = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Enable Fingerprint / Biometrics?'),
        content: const Text(
          'Use your device biometrics for faster sign-in on this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Not Now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Enable'),
          ),
        ],
      ),
    );

    if (enable == true) {
      await _saveBiometricCredentials(email, password);
      await _secureStorage.write(key: _kBiometricEnabledKey, value: 'true');
      if (mounted) setState(() => _biometricEnabled = true);
    }
  }

  Future<void> _loginWithBiometrics() async {
    if (!_biometricAvailable) {
      _showMessage('Biometrics are not available on this device.', isError: true);
      return;
    }

    setState(() => _isLoading = true);
    try {
      final authenticated = await _localAuth.authenticate(
        localizedReason: 'Authenticate to access OptiRoutesLeb',
      );

      if (!authenticated) {
        _showMessage('Biometric verification was cancelled or failed.');
        return;
      }

      // 1. Already logged in (the app was only locked): go straight in.
      final current = _supabase.auth.currentSession;
      if (current != null && !current.isExpired) {
        _goToHome();
        return;
      }

      // 2. After a logout: sign in again with the login saved on this phone.
      final savedEmail = await _secureStorage.read(key: _kSavedEmailKey);
      final savedPassword = await _secureStorage.read(key: _kSavedPasswordKey);

      if (savedEmail == null || savedPassword == null) {
        _showMessage(
          'Please sign in once with email and password to turn fingerprint login on.',
        );
        return;
      }

      await _supabase.auth.signInWithPassword(
        email: savedEmail,
        password: savedPassword,
      );

      _goToHome();
    } on AuthException catch (e) {
      if (e.message.toLowerCase().contains('invalid')) {
        // The saved password is no longer valid (it was changed).
        await _secureStorage.delete(key: _kSavedPasswordKey);
        await _secureStorage.delete(key: _kBiometricEnabledKey);
        if (mounted) setState(() => _biometricEnabled = false);
        _showMessage(
          'Your password has changed. Sign in with it once to turn fingerprint login on again.',
          isError: true,
        );
      } else {
        _showMessage(e.message, isError: true);
      }
    } on LocalAuthException catch (e) {
      _showMessage(
        'Biometric error (${e.code.name}): ${e.description ?? ''}',
        isError: true,
      );
    } catch (e) {
      _showMessage('Biometric sign-in failed: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _showForgotPasswordDialog() async {
    final resetEmailController =
        TextEditingController(text: _emailController.text.trim());

    final emailToReset = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset Password'),
        content: TextField(
          controller: resetEmailController,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'Account Email',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(ctx, resetEmailController.text.trim()),
            child: const Text('Send Code'),
          ),
        ],
      ),
    );

    if (emailToReset == null || emailToReset.isEmpty) return;

    try {
      await _supabase.auth.resetPasswordForEmail(emailToReset);
    } on AuthException catch (e) {
      _showMessage(e.message, isError: true);
      return;
    } catch (e) {
      _showMessage('Could not send the code: $e', isError: true);
      return;
    }

    if (!mounted) return;
    _showMessage('We sent a code to $emailToReset.');

    final newPassword = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _ResetCodeDialog(email: emailToReset),
    );

    if (newPassword == null || !mounted) return;

    _emailController.text = emailToReset;
    await _persistRememberMe();

    if (_biometricEnabled) {
      await _saveBiometricCredentials(emailToReset, newPassword);
    }

    _showMessage('Password changed. You are logged in.');
    _goToHome();
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final titleText = _isRegisterMode ? 'Create Account' : 'Welcome Back';
    final submitLabel = _isRegisterMode ? 'Register' : 'Login';

    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;

    final tiles = TileLayer(
      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      userAgentPackageName: 'com.example.opti_routes_leb',
    );

    return Scaffold(
      body: Stack(
        children: [
          // Map in the background (not interactive).
          Positioned.fill(
            child: IgnorePointer(
              child: FlutterMap(
                options: const MapOptions(
                  initialCenter: LatLng(34.4367, 35.8497),
                  initialZoom: 14,
                  interactionOptions: InteractionOptions(
                    flags: InteractiveFlag.none,
                  ),
                ),
                children: [
                  isDark ? darkModeTilesContainerBuilder(context, tiles) : tiles,
                ],
              ),
            ),
          ),

          // Colour wash so the form is easy to read.
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    scheme.primary.withValues(alpha: 0.55),
                    scheme.surface.withValues(alpha: 0.85),
                  ],
                ),
              ),
            ),
          ),

          SafeArea(
            child: Stack(
              children: [
                Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Card(
                        elevation: 8,
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Form(
              key: _formKey,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.route, size: 68),
                  const SizedBox(height: 16),
                  Text(
                    titleText,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _isRegisterMode
                        ? 'Sign up to save routes and preferences for North Lebanon'
                        : 'Sign in to OptiRoutesLeb',
                    style: Theme.of(context).textTheme.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment<bool>(
                        value: false,
                        label: Text('Sign In'),
                        icon: Icon(Icons.login),
                      ),
                      ButtonSegment<bool>(
                        value: true,
                        label: Text('Register'),
                        icon: Icon(Icons.person_add),
                      ),
                    ],
                    selected: {_isRegisterMode},
                    onSelectionChanged: _isLoading
                        ? null
                        : (selection) {
                            setState(() {
                              _isRegisterMode = selection.first;
                            });
                          },
                  ),
                  const SizedBox(height: 20),
                  TextFormField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(
                      labelText: 'Email',
                      prefixIcon: Icon(Icons.email_outlined),
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) {
                      final trimmed = value?.trim() ?? '';
                      if (trimmed.isEmpty) return 'Email is required';
                      if (!trimmed.contains('@') || !trimmed.contains('.')) {
                        return 'Enter a valid email address';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _passwordController,
                    obscureText: _obscurePassword,
                    autofillHints: _isRegisterMode
                        ? const [AutofillHints.newPassword]
                        : const [AutofillHints.password],
                    decoration: InputDecoration(
                      labelText: 'Password',
                      prefixIcon: const Icon(Icons.lock_outline),
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility
                              : Icons.visibility_off,
                        ),
                        onPressed: () {
                          setState(() => _obscurePassword = !_obscurePassword);
                        },
                      ),
                    ),
                    validator: (value) {
                      final pwd = value ?? '';
                      if (pwd.isEmpty) return 'Password is required';
                      if (_isRegisterMode && pwd.length < 6) {
                        return 'Use at least 6 characters';
                      }
                      return null;
                    },
                  ),
                  if (_isRegisterMode) ...[
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _confirmPasswordController,
                      obscureText: _obscureConfirm,
                      decoration: InputDecoration(
                        labelText: 'Confirm Password',
                        prefixIcon: const Icon(Icons.lock_reset),
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscureConfirm
                                ? Icons.visibility
                                : Icons.visibility_off,
                          ),
                          onPressed: () {
                            setState(() => _obscureConfirm = !_obscureConfirm);
                          },
                        ),
                      ),
                      validator: (value) {
                        if (!_isRegisterMode) return null;
                        if (value != _passwordController.text) {
                          return 'Passwords do not match';
                        }
                        return null;
                      },
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Checkbox(
                            value: _rememberMe,
                            onChanged: _isLoading
                                ? null
                                : (val) async {
                                    setState(() => _rememberMe = val ?? false);
                                    await _persistRememberMe();
                                  },
                          ),
                          const Text('Remember me'),
                        ],
                      ),
                      if (!_isRegisterMode)
                        TextButton(
                          onPressed: _isLoading ? null : _showForgotPasswordDialog,
                          child: const Text('Forgot password?'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 48,
                    child: FilledButton(
                      onPressed: _isLoading ? null : _submit,
                      child: _isLoading
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2.5),
                            )
                          : Text(submitLabel),
                    ),
                  ),
                  if (!_isRegisterMode &&
                      _biometricAvailable &&
                      _biometricEnabled) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 48,
                      child: OutlinedButton.icon(
                        onPressed: _isLoading ? null : _loginWithBiometrics,
                        icon: const Icon(Icons.fingerprint),
                        label: const Text('Sign in with Fingerprint / Biometrics'),
                      ),
                    ),
                  ],
                ],
              ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const Positioned(
                  top: 4,
                  right: 8,
                  child: ThemeToggleButton(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Second step of "Forgot password": the code from the email + a new password.
/// Pops with the new password when it worked.
class _ResetCodeDialog extends StatefulWidget {
  const _ResetCodeDialog({required this.email});

  final String email;

  @override
  State<_ResetCodeDialog> createState() => _ResetCodeDialogState();
}

class _ResetCodeDialogState extends State<_ResetCodeDialog> {
  final codeController = TextEditingController();
  final passwordController = TextEditingController();
  final confirmController = TextEditingController();

  bool obscure = true;
  bool busy = false;
  String? error;

  @override
  void dispose() {
    codeController.dispose();
    passwordController.dispose();
    confirmController.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final code = codeController.text.trim();
    final password = passwordController.text;

    if (code.isEmpty) {
      setState(() => error = 'Enter the code from the email.');
      return;
    }

    if (password.length < 6) {
      setState(() => error = 'Use at least 6 characters.');
      return;
    }

    if (password != confirmController.text) {
      setState(() => error = 'The passwords do not match.');
      return;
    }

    setState(() {
      busy = true;
      error = null;
    });

    try {
      final auth = Supabase.instance.client.auth;

      await auth.verifyOTP(
        type: OtpType.recovery,
        email: widget.email,
        token: code,
      );
      await auth.updateUser(UserAttributes(password: password));

      if (!mounted) return;
      Navigator.pop(context, password);
    } on AuthException catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = e.message;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'Something went wrong: $e';
        });
      }
    }
  }

  Future<void> resend() async {
    try {
      await Supabase.instance.client.auth.resetPasswordForEmail(widget.email);

      if (mounted) {
        setState(() => error = 'A new code was sent to ${widget.email}.');
      }
    } catch (e) {
      if (mounted) {
        setState(() => error = 'Could not send the code: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Enter your code'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('We sent a code to ${widget.email}.'),
            const SizedBox(height: 12),
            TextField(
              controller: codeController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Code from the email',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: passwordController,
              obscureText: obscure,
              decoration: InputDecoration(
                labelText: 'New password',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: Icon(obscure ? Icons.visibility : Icons.visibility_off),
                  onPressed: () => setState(() => obscure = !obscure),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: confirmController,
              obscureText: obscure,
              decoration: const InputDecoration(
                labelText: 'Confirm new password',
                border: OutlineInputBorder(),
              ),
            ),
            if (error != null) ...[
              const SizedBox(height: 12),
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: busy ? null : resend,
                child: const Text('Send the code again'),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: busy ? null : save,
          child: busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Set password'),
        ),
      ],
    );
  }
}
