import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../components/doka_components.dart';
import '../components/pin_components.dart';
import '../design/tokens.dart';
import '../i18n/strings.dart';
import '../state/app_controller.dart';
import '../state/auth_state.dart';

class PinScreen extends StatefulWidget {
  final AppController controller;
  final ScreenId screenId;
  const PinScreen({super.key, required this.controller, required this.screenId});

  @override
  State<PinScreen> createState() => _PinScreenState();
}

class _PinScreenState extends State<PinScreen> {
  String _pin = '';
  bool _submitting = false;
  Timer? _submitTimer;
  bool _bioEnabledSetting = false;

  PinMode get _mode => pinModeOf(widget.screenId);

  @override
  void initState() {
    super.initState();
    _loadBioSetting();
  }

  Future<void> _loadBioSetting() async {
    final v = await widget.controller.isBiometricSettingEnabled();
    if (!mounted) return;
    setState(() => _bioEnabledSetting = v);
  }

  @override
  void didUpdateWidget(covariant PinScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.screenId != widget.screenId) {
      // reset when switching between pin modes/screens
      _pin = '';
      _submitting = false;
      _submitTimer?.cancel();
    }
  }

  @override
  void dispose() {
    _submitTimer?.cancel();
    super.dispose();
  }

  void _onDigit(String d) {
    if (_submitting) return;
    if (_pin.length >= 6) return;
    widget.controller.clearPinMessage();
    setState(() {
      _pin += d;
    });
    if (_pin.length == 6) {
      _submitTimer?.cancel();
      _submitTimer = Timer(const Duration(milliseconds: 250), _submit);
    }
  }

  void _onBackspace() {
    if (_submitting) return;
    _submitTimer?.cancel();
    if (_pin.isEmpty) return;
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
    });
  }

  Future<void> _submit() async {
    if (_submitting || _pin.length != 6) return;
    setState(() => _submitting = true);
    // light haptic on submit attempt? spec says haptic on wrong/mismatch only.
    await widget.controller.submitPin(_pin);
    if (!mounted) return;
    // If we stayed on same screen (wrong pin), clear dots and show error
    final stayedOnSame = widget.controller.screen == widget.screenId;
    if (stayedOnSame) {
      HapticFeedback.lightImpact();
      setState(() {
        _pin = '';
        _submitting = false;
      });
    } else {
      // moved away; reset local state for safety
      setState(() {
        _pin = '';
        _submitting = false;
      });
    }
  }

  void _onBiometric() {
    if (_mode != PinMode.login) return;
    if (!widget.controller.state.pin.enabled) return;
    if (!_bioEnabledSetting) {
      // refresh setting once in case it changed
      _loadBioSetting();
    }
    widget.controller.biometricLogin();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        final firstName = c.state.user?.firstName ?? 'User';
        String title;
        String subtitle;
        switch (_mode) {
          case PinMode.login:
            title = S.pinLoginTitle(firstName);
            subtitle = S.pinLoginSub;
            break;
          case PinMode.create:
            title = S.pinCreateTitle;
            subtitle = S.pinCreateSub;
            break;
          case PinMode.confirm:
            title = S.pinConfirmTitle;
            subtitle = S.pinConfirmSub;
            break;
        }

        final error = c.state.message;
        final showError = error != null && error.isNotEmpty;
        final subtitleWidget = Text(
          showError ? error : subtitle,
          key: ValueKey(showError ? 'err:$error' : 'sub:${widget.screenId}'),
          style: TextStyle(
            color: showError ? DColor.danger : DColor.textMuted,
            fontSize: DFontSize.body,
            fontWeight: showError ? FontWeight.w600 : FontWeight.w400,
          ),
          textAlign: TextAlign.center,
        );

        return DScreen(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                padding: EdgeInsets.only(bottom: MediaQuery.of(context).padding.bottom + 16),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        children: [
                          SizedBox(height: constraints.maxHeight * 0.08),
                          const DLogo(),
                          const SizedBox(height: 24),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: Text(
                              title,
                              style: const TextStyle(
                                color: DColor.text,
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 20),
                              child: Center(child: subtitleWidget),
                            ),
                          ),
                          const SizedBox(height: 18),
                          DPinDots(filled: _pin.length),
                        ],
                      ),
                      const SizedBox(height: 20),
                      DPinKeypad(
                        onDigit: _onDigit,
                        onBackspace: _onBackspace,
                        onBiometric: _onBiometric,
                        biometricEnabled: _mode == PinMode.login && c.state.pin.enabled && _bioEnabledSetting,
                      ),
                      const SizedBox(height: 16),
                      if (_mode == PinMode.login)
                        DPillActions(
                          leftLabel: S.pinSwitchAccount,
                          rightLabel: S.pinForgot,
                          onLeft: () async {
                            final confirm = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: Text(S.pinSwitchAccount),
                                content: Text(S.langCode == 'en' ? 'This will disable PIN and sign you out. Continue?' : 'Ini akan menonaktifkan PIN dan keluar dari sesi. Lanjutkan?'),
                                actions: [
                                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(S.cancel)),
                                  TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(S.langCode == 'en' ? 'Yes' : 'Ya')),
                                ],
                              ),
                            );
                            if (confirm == true) {
                              await c.switchAccount();
                            }
                          },
                          onRight: c.forgotPin,
                        )
                      else
                        const SizedBox(height: 82),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}
