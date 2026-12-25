import 'package:flutter/material.dart';

import 'rdesk_ui.dart';

/// Branded dark splash screen shown while RDesk initializes secure storage
/// and checks version/update status.
class RDeskSplashScreen extends StatefulWidget {
  const RDeskSplashScreen({super.key});

  @override
  State<RDeskSplashScreen> createState() => _RDeskSplashScreenState();
}

class _RDeskSplashScreenState extends State<RDeskSplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  );
  late final Animation<double> _fade = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );
  late final Animation<double> _scale = Tween<double>(begin: 0.90, end: 1.0)
      .animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutBack));

  @override
  void initState() {
    super.initState();
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final logo = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 84,
          height: 84,
          decoration: BoxDecoration(
            color: RDeskTokens.accentDeep,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: RDeskTokens.accent.withValues(alpha: 0.45),
              width: 1.4,
            ),
            boxShadow: [
              BoxShadow(
                color: RDeskTokens.accent.withValues(alpha: 0.18),
                blurRadius: 32,
                spreadRadius: 2,
              ),
            ],
          ),
          child: const Icon(
            Icons.desktop_windows_rounded,
            size: 42,
            color: RDeskTokens.accent,
          ),
        ),
        const SizedBox(height: 20),
        const Text(
          'RDesk',
          style: TextStyle(
            color: RDeskTokens.foreground,
            fontSize: 32,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.9,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Encrypted remote access',
          style: TextStyle(
            color: RDeskTokens.muted,
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
            letterSpacing: 0.2,
          ),
        ),
      ],
    );

    return Scaffold(
      backgroundColor: RDeskTokens.background,
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: reduceMotion
                  ? logo
                  : FadeTransition(
                      opacity: _fade,
                      child: ScaleTransition(scale: _scale, child: logo),
                    ),
            ),
            const Positioned(
              left: 0,
              right: 0,
              bottom: 44,
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: RDeskTokens.accent,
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

class _TutorialSlide {
  const _TutorialSlide({
    required this.eyebrow,
    required this.title,
    required this.description,
    required this.icon,
    required this.color,
    required this.highlights,
    this.tip,
  });

  final String eyebrow;
  final String title;
  final String description;
  final IconData icon;
  final Color color;
  final List<String> highlights;
  final String? tip;
}

const _slides = <_TutorialSlide>[
  _TutorialSlide(
    eyebrow: 'STEP 1 OF 6 · IDENTITY',
    title: 'Your private 9-digit ID',
    description:
        'RDesk creates a cryptographic identity right on your phone—no account, email, or password needed. Use your 9-digit ID to receive encrypted sessions.',
    icon: Icons.fingerprint_rounded,
    color: RDeskTokens.accent,
    highlights: [
      'End-to-end encrypted WebRTC connections',
      'Share your ID for one-time access without pairing',
      'Rename saved devices anytime inside Device Details',
    ],
  ),
  _TutorialSlide(
    eyebrow: 'STEP 2 OF 6 · PAIRING',
    title: 'Pair trusted devices in seconds',
    description:
        'Pair phones you use regularly so you can save permissions, check location, and reconnect cleanly without repeating setup.',
    icon: Icons.qr_code_2_rounded,
    color: RDeskTokens.watch,
    highlights: [
      'Phone A: Open Devices and tap Generate a pairing code',
      'Phone B: Enter Phone A’s ID and code, then Verify and pair',
      'Confirm the matching security number on both screens',
    ],
    tip: 'Pairing only links identities—it never turns on screen or camera access by itself.',
  ),
  _TutorialSlide(
    eyebrow: 'STEP 3 OF 6 · PERMISSIONS',
    title: 'Trust works independently on each phone',
    description:
        'Under "What this device may do on your phone," you choose what the other person can do on YOUR phone. They do the same on theirs.',
    icon: Icons.verified_user_outlined,
    color: RDeskTokens.control,
    highlights: [
      'Screen Watch and Screen Control are separate switches',
      'To access a peer, they must enable access on their phone',
      'Disallowed requests are rejected automatically',
    ],
    tip: 'If you see "They have to approve", ask the other phone’s owner to enable your permissions under Devices.',
  ),
  _TutorialSlide(
    eyebrow: 'STEP 4 OF 6 · ANDROID SETUP',
    title: 'Enable Screen Control safely',
    description:
        'Watching a screen works right away. To let a trusted peer tap, swipe, or type, turn on the RDesk Accessibility service once.',
    icon: Icons.touch_app_rounded,
    color: RDeskTokens.control,
    highlights: [
      'Open More → Security & permissions → Accessibility',
      'Android 13+: First go to Settings → Apps → RDesk → ⋮ → Allow restricted settings',
      'Tap Start now whenever Android asks to share the screen',
    ],
    tip: 'Android requires its own screen-sharing confirmation dialog for security—no standard app can skip it.',
  ),
  _TutorialSlide(
    eyebrow: 'STEP 5 OF 6 · WAKE-UP & CAMERA',
    title: 'Wake-up alerts, camera & voice',
    description:
        'RDesk wakes closed phones with a high-priority notification and lets you share live camera, GPS location, and two-way voice.',
    icon: Icons.notifications_active_outlined,
    color: RDeskTokens.accent,
    highlights: [
      'If the app is closed, tap the wake-up notification to come online',
      'Once trusted, Camera and Location connect without an RDesk prompt',
      'Flip front/back cameras, mute voice, or press Back to minimize live streams',
    ],
    tip: 'Android blocks cameras from starting while an app is fully closed—keep RDesk open or tap the alert first.',
  ),
  _TutorialSlide(
    eyebrow: 'STEP 6 OF 6 · FILES & AUDIT',
    title: 'Encrypted files & full transparency',
    description:
        'Transfer files directly between devices and review every connection, permission change, and system event in one place.',
    icon: Icons.folder_outlined,
    color: RDeskTokens.watch,
    highlights: [
      'Send files up to 25 MB during any active session',
      'Hash-verified downloads are saved inside the Files tab',
      'Check past sessions and the Security audit log under Session & More',
    ],
  ),
];

/// First-run interactive onboarding tutorial with Skip and progress indicator.
class RDeskTutorialPage extends StatefulWidget {
  const RDeskTutorialPage({super.key, required this.onFinish});

  final VoidCallback onFinish;

  @override
  State<RDeskTutorialPage> createState() => _RDeskTutorialPageState();
}

class _RDeskTutorialPageState extends State<RDeskTutorialPage> {
  final PageController _controller = PageController();
  int _index = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _next() {
    if (_index >= _slides.length - 1) {
      widget.onFinish();
      return;
    }
    _controller.nextPage(
      duration: RDeskTokens.motionStandard,
      curve: Curves.easeOutCubic,
    );
  }

  void _back() {
    if (_index <= 0) return;
    _controller.previousPage(
      duration: RDeskTokens.motionStandard,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLast = _index == _slides.length - 1;
    final colors = Theme.of(context).colorScheme;
    final progress = (_index + 1) / _slides.length;

    return Scaffold(
      backgroundColor: RDeskTokens.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: RDeskTokens.accentDeep,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: RDeskTokens.accent.withValues(alpha: 0.35),
                          ),
                        ),
                        child: const Icon(
                          Icons.desktop_windows_rounded,
                          size: 18,
                          color: RDeskTokens.accent,
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Text(
                        'RDesk Guide',
                        style: TextStyle(
                          color: RDeskTokens.foreground,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: widget.onFinish,
                        child: const Text(
                          'Skip',
                          style: TextStyle(
                            color: RDeskTokens.muted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 3,
                      backgroundColor: RDeskTokens.surfaceRaised,
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        RDeskTokens.accent,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: PageView.builder(
                    controller: _controller,
                    itemCount: _slides.length,
                    onPageChanged: (value) => setState(() => _index = value),
                    itemBuilder: (context, i) => _SlideView(slide: _slides[i]),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(_slides.length, (i) {
                          final active = i == _index;
                          return AnimatedContainer(
                            duration: RDeskTokens.motionFast,
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            width: active ? 22 : 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: active
                                  ? RDeskTokens.accent
                                  : colors.outlineVariant,
                              borderRadius: BorderRadius.circular(99),
                            ),
                          );
                        }),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          if (_index > 0)
                            Expanded(
                              child: OutlinedButton(
                                onPressed: _back,
                                child: const Text('Back'),
                              ),
                            )
                          else
                            const Spacer(),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: _index > 0 ? 2 : 1,
                            child: FilledButton(
                              onPressed: _next,
                              child: Text(isLast ? 'Get Started' : 'Next'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SlideView extends StatelessWidget {
  const _SlideView({required this.slide});

  final _TutorialSlide slide;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 96,
              height: 96,
              margin: const EdgeInsets.only(top: 6, bottom: 22),
              decoration: BoxDecoration(
                color: slide.color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(26),
                border: Border.all(
                  color: slide.color.withValues(alpha: 0.35),
                  width: 1.3,
                ),
              ),
              child: Icon(slide.icon, size: 46, color: slide.color),
            ),
          ),
          Text(
            slide.eyebrow,
            style: textTheme.labelSmall?.copyWith(
              color: slide.color,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.3,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            slide.title,
            style: textTheme.headlineSmall?.copyWith(
              color: RDeskTokens.foreground,
              fontWeight: FontWeight.w800,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            slide.description,
            style: textTheme.bodyMedium?.copyWith(
              color: RDeskTokens.muted,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: RDeskTokens.surface,
              borderRadius: BorderRadius.circular(RDeskTokens.radiusLarge),
              border: Border.all(color: RDeskTokens.stroke),
            ),
            child: Column(
              children: [
                for (var i = 0; i < slide.highlights.length; i++) ...[
                  if (i > 0) const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(
                          Icons.check_circle_rounded,
                          size: 17,
                          color: slide.color,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          slide.highlights[i],
                          style: textTheme.bodyMedium?.copyWith(
                            color: RDeskTokens.foreground,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (slide.tip != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: slide.color.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: slide.color.withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.info_outline_rounded,
                      size: 17,
                      color: slide.color,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      slide.tip!,
                      style: textTheme.bodySmall?.copyWith(
                        color: RDeskTokens.foreground.withValues(alpha: 0.9),
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}