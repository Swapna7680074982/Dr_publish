import 'package:flutter/material.dart';

import '../core/constants/api_constants.dart';
import '../core/theme/app_theme.dart';
import '../core/utils/responsive.dart';
import '../state/app_controller.dart';
import '../widgets/auto_launch_setup_dialog.dart';
import '../widgets/dr_publish_logo.dart';
import 'home_screen.dart';
import 'player_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _obscurePassword = true;
  bool _submitting = false;
  bool _settingsOpen = false;
  String? _errorMessage;

  Future<void> _openSettings() async {
    if (_settingsOpen || !mounted) return;
    _settingsOpen = true;
    try {
      await AutoLaunchSetupDialog.showSettings(context, widget.controller);
    } finally {
      _settingsOpen = false;
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    await widget.controller.refreshDeviceInfo();
    if (!mounted) return;
    setState(() => _errorMessage = null);
    if (_usernameController.text.trim().isNotEmpty &&
        _passwordController.text.isNotEmpty) {
      await _submit();
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    final response = await widget.controller.login(
      username: _usernameController.text,
      password: _passwordController.text,
    );

    if (!mounted) return;
    setState(() => _submitting = false);

    if (response.isSuccess && widget.controller.isAuthenticated) {
      await widget.controller.checkPairingAndSyncForLaunch();
      if (!mounted) return;
      final Widget nextScreen = widget.controller.isDevicePaired
          ? PlayerScreen(controller: widget.controller)
          : HomeScreen(controller: widget.controller);
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => nextScreen),
      );
    } else {
      setState(() {
        _errorMessage = response.message.isNotEmpty
            ? response.message
            : 'Unable to sign in. Please check your credentials.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final padding = Responsive.pagePadding(context);

    return PopScope(
      canPop:
          !widget.controller.isDefaultLauncher || Navigator.of(context).canPop(),
      child: Scaffold(
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onDoubleTap: _openSettings,
        child: Container(
          color: AppColors.background,
          child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 860;
              final isShort = constraints.maxHeight < 560;
              final minHeight = (constraints.maxHeight - padding.vertical)
                  .clamp(0.0, double.infinity);

              final headerBlock = Column(
                crossAxisAlignment: isWide
                    ? CrossAxisAlignment.start
                    : CrossAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  DrPublishLogo(
                    size: isShort ? 64 : 84,
                    borderRadius: isShort ? 16 : 22,
                  ),
                  SizedBox(height: isShort ? 14 : 20),
                  Text(
                    'Welcome Back',
                    textAlign: isWide ? TextAlign.left : TextAlign.center,
                    style: TextStyle(
                      fontSize: isWide ? 34 : (isShort ? 24 : 28),
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Sign in to your dr_publish CMS account to register and manage screens.',
                    textAlign: isWide ? TextAlign.left : TextAlign.center,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.45,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              );

              final formCard = Container(
                padding: EdgeInsets.all(isShort ? 16 : 20),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      controller: _usernameController,
                      textInputAction: TextInputAction.next,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: 'Username',
                        hintText: 'Enter CMS username',
                        prefixIcon: Icon(Icons.person_outline_rounded),
                      ),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) {
                          return 'Username is required';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _passwordController,
                      obscureText: _obscurePassword,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: 'Password',
                        hintText: 'Enter password',
                        prefixIcon: const Icon(Icons.lock_outline_rounded),
                        suffixIcon: IconButton(
                          onPressed: () {
                            setState(() {
                              _obscurePassword = !_obscurePassword;
                            });
                          },
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                      validator: (val) {
                        if (val == null || val.isEmpty) {
                          return 'Password is required';
                        }
                        return null;
                      },
                    ),
                    if (_errorMessage != null) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.error.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppColors.error.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.error_outline_rounded,
                              color: AppColors.error,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _errorMessage!,
                                style: const TextStyle(
                                  color: AppColors.error,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    GradientActionButton(
                      label: 'Sign In',
                      icon: Icons.login_rounded,
                      isLoading: _submitting,
                      onPressed: _submit,
                    ),
                    const SizedBox(height: 14),
                    Builder(
                      builder: (context) {
                        final info = widget.controller.deviceInfo;
                        final host =
                            Uri.tryParse(ApiConstants.baseUrl)?.host ?? '';
                        final parts = [
                          if (info != null && info.displayModel.isNotEmpty)
                            info.displayModel,
                          if (info != null && info.packageName.isNotEmpty)
                            info.packageName,
                          if (info != null &&
                              info.displayAppVersion.isNotEmpty)
                            'v${info.displayAppVersion}',
                          if (host.isNotEmpty) host,
                        ];
                        return Text(
                          parts.isNotEmpty
                              ? parts.join(' • ')
                              : 'Authenticated via X-API-Token',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textMuted,
                          ),
                        );
                      },
                    ),
                  ],
                ),
              );

              return RefreshIndicator(
                onRefresh: _refresh,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: padding,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: minHeight),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: isWide ? 920 : 440,
                      ),
                      child: Form(
                        key: _formKey,
                        child: isWide
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(flex: 4, child: headerBlock),
                                  const SizedBox(width: 40),
                                  Expanded(flex: 5, child: formCard),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  headerBlock,
                                  SizedBox(height: isShort ? 18 : 26),
                                  formCard,
                                ],
                              ),
                      ),
                    ),
                  ),
                ),
              ),
              );
            },
          ),
        ),
        ),
      ),
    ),
    );
  }
}
