import 'package:flutter/material.dart';

import '../theme/app_fonts.dart';
import '../theme/app_palette.dart';

/// How the user chose to create an account or sign in.
enum SignUpChoice { google, apple, email, signIn }

// Always the light-mode brand look: a Teal screen with Sand highlights.
const _navy = BrandColors.teal;
const _navyMid = BrandColors.tealDeep;
const _cream = BrandColors.white;
const _creamSoft = Color(0xFFDCE7E6);
const _orange = BrandColors.sand;
const _line = Color(0xFF3B7C81);

/// Full-screen "choose how to sign up" screen, shown when the user taps
/// Sign Up. Pops with the chosen [SignUpChoice], or null for "Not now".
class SignUpChoicePage extends StatelessWidget {
  const SignUpChoicePage({super.key});

  static Future<SignUpChoice?> show(BuildContext context) =>
      Navigator.of(context).push<SignUpChoice>(
        PageRouteBuilder(
          fullscreenDialog: true,
          transitionDuration: const Duration(milliseconds: 320),
          pageBuilder: (_, __, ___) => const SignUpChoicePage(),
          transitionsBuilder: (_, animation, __, child) => FadeTransition(
            opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
            child: SlideTransition(
              position: Tween(begin: const Offset(0, 0.04), end: Offset.zero)
                  .animate(CurvedAnimation(
                      parent: animation, curve: Curves.easeOutCubic)),
              child: child,
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    void choose(SignUpChoice choice) => Navigator.of(context).pop(choice);

    return Scaffold(
      backgroundColor: _navy,
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [_navy, _navyMid, _navy],
            stops: [0, 0.52, 1],
          ),
        ),
        child: Stack(
          children: [
            const Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(0.7, -0.6),
                      radius: 1.1,
                      colors: [Color(0x55E0D4A9), Color(0x00E0D4A9)],
                    ),
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(28, 8, 28, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: () => Navigator.of(context).pop(),
                            style: TextButton.styleFrom(
                                foregroundColor: _creamSoft),
                            child: const Text('Not now'),
                          ),
                        ),
                        const Spacer(flex: 2),
                        Container(
                          width: 76,
                          height: 76,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _orange.withAlpha(36),
                            border: Border.all(color: _orange, width: 2),
                          ),
                          child: const Icon(Icons.schedule_rounded,
                              color: _orange, size: 40),
                        ),
                        const SizedBox(height: 22),
                        const Text(
                          'TIMEME',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: _cream,
                            fontFamily: AppFonts.logo,
                            letterSpacing: 2,
                            fontSize: 44,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Text(
                          "Don't just travel",
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: _orange,
                            fontFamily: AppFonts.display,
                            fontSize: 26,
                            fontStyle: FontStyle.italic,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'Create an account to sync your trips across '
                          'devices and get travel-time alerts.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: _creamSoft, fontSize: 14, height: 1.45),
                        ),
                        const Spacer(flex: 3),
                        _ChoiceButton(
                          label: 'Continue with Google',
                          leading: const _LetterBadge('G'),
                          background: _cream,
                          foreground: BrandColors.tealNight,
                          onPressed: () => choose(SignUpChoice.google),
                        ),
                        const SizedBox(height: 12),
                        _ChoiceButton(
                          label: 'Continue with Apple',
                          leading: const Icon(Icons.apple, size: 22),
                          background: Colors.black,
                          foreground: Colors.white,
                          border: _line,
                          onPressed: () => choose(SignUpChoice.apple),
                        ),
                        const SizedBox(height: 12),
                        _ChoiceButton(
                          label: 'Continue with email',
                          leading: const Icon(Icons.mail_outline, size: 21),
                          background: _orange,
                          foreground: BrandColors.tealNight,
                          onPressed: () => choose(SignUpChoice.email),
                        ),
                        const SizedBox(height: 22),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Text('Already have an account?',
                                style: TextStyle(color: _creamSoft)),
                            TextButton(
                              onPressed: () => choose(SignUpChoice.signIn),
                              style: TextButton.styleFrom(
                                  foregroundColor: _cream),
                              child: const Text('Sign in',
                                  style:
                                      TextStyle(fontWeight: FontWeight.w800)),
                            ),
                          ],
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
    );
  }
}

class _ChoiceButton extends StatelessWidget {
  const _ChoiceButton({
    required this.label,
    required this.leading,
    required this.background,
    required this.foreground,
    required this.onPressed,
    this.border,
  });

  final String label;
  final Widget leading;
  final Color background;
  final Color foreground;
  final Color? border;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: background,
          foregroundColor: foreground,
          minimumSize: const Size.fromHeight(54),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(30),
            side: border == null ? BorderSide.none : BorderSide(color: border!),
          ),
          textStyle: const TextStyle(
              fontFamily: AppFonts.ui, fontSize: 15, fontWeight: FontWeight.w600),
        ),
        child: Row(
          children: [
            SizedBox(width: 28, child: Center(child: leading)),
            Expanded(child: Text(label, textAlign: TextAlign.center)),
            const SizedBox(width: 28),
          ],
        ),
      );
}

class _LetterBadge extends StatelessWidget {
  const _LetterBadge(this.letter);
  final String letter;

  @override
  Widget build(BuildContext context) => Text(
        letter,
        style: const TextStyle(
          fontFamily: 'Arial',
          fontSize: 20,
          fontWeight: FontWeight.w900,
          color: Color(0xFF4285F4),
        ),
      );
}
