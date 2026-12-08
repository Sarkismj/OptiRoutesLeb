import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  static const _kRememberEmailKey = 'remembered_email';
  static const _kBiometricEnabledKey = 'biometric_login_enabled';
  static const _kRefreshTokenKey = 'supabase_refresh_token';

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

        final refreshToken = _supabase.auth.currentSession?.refreshToken;
        if (refreshToken != null) {
          await _secureStorage.write(key: _kRefreshTokenKey, value: refreshToken);
        }

        await _persistRememberMe();

        if (_biometricAvailable && !_biometricEnabled) {
          await _promptEnableBiometrics();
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

  Future<void> _promptEnableBiometrics() async {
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

      // 1. Check if Supabase already has an active session in memory
      final current = _supabase.auth.currentSession;
      if (current != null && !current.isExpired) {
        _goToHome();
        return;
      }

      // 2. Otherwise restore using the securely stored refresh token
      final savedRefreshToken =
          await _secureStorage.read(key: _kRefreshTokenKey);
      if (savedRefreshToken != null && savedRefreshToken.isNotEmpty) {
        final response = await _supabase.auth.setSession(savedRefreshToken);
        final newRefreshToken = response.session?.refreshToken;
        if (newRefreshToken != null) {
          await _secureStorage.write(
            key: _kRefreshTokenKey,
            value: newRefreshToken,
          );
        }
        if (response.session != null) {
          _goToHome();
          return;
        }
      }

      _showMessage(
        'Biometrics verified. Please sign in once with email and password to link your session.',
      );
    } on AuthException catch (e) {
      _showMessage('Session expired (${e.message}). Please sign in once with password.', isError: true);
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
            child: const Text('Send Link'),
          ),
        ],
      ),
    );

    resetEmailController.dispose();

    if (emailToReset == null || emailToReset.isEmpty) return;

    try {
      await _supabase.auth.resetPasswordForEmail(emailToReset);
      _showMessage('Password reset email sent to $emailToReset.');
    } on AuthException catch (e) {
      _showMessage(e.message, isError: true);
    } catch (e) {
      _showMessage('Could not send reset email: $e', isError: true);
    }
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

    return Scaffold(
      appBar: AppBar(
        title: const Text('OptiRoutesNorth'),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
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
    );
  }
}