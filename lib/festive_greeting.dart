import 'dart:async';
import 'dart:math' as math;
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Immutable configuration for an active dashboard festive greeting & animation.
class FestiveGreetingConfig {
  final String id;
  final String title;
  final String message;
  final String target; // 'all', 'student', 'admin'
  final String animationType; // 'fireworks', 'confetti', 'sparkles'
  final int expiresAtMs;
  final bool active;

  const FestiveGreetingConfig({
    required this.id,
    required this.title,
    required this.message,
    required this.target,
    required this.animationType,
    required this.expiresAtMs,
    required this.active,
  });

  /// Built-in New Year 2027 greeting valid strictly on 01/01/2027 until 12:00 AM.
  static FestiveGreetingConfig? builtInForDate(DateTime now) {
    if (now.year == 2027 && now.month == 1 && now.day == 1) {
      final int midnightMs =
          now.millisecondsSinceEpoch +
          Duration(
            hours: 23 - now.hour,
            minutes: 59 - now.minute,
            seconds: 59 - now.second,
            milliseconds: 1000 - now.millisecond,
          ).inMilliseconds;
      return FestiveGreetingConfig(
        id: 'new_year_2027_0101',
        title: 'Happy New Year 2027! 🎉',
        message: 'Wishing you joy, health & great meals all year! — GEC Patan Hostel Mess',
        target: 'all',
        animationType: 'fireworks',
        expiresAtMs: midnightMs,
        active: true,
      );
    }
    return null;
  }

  static FestiveGreetingConfig? resolveActive(
    dynamic raw,
    DateTime now,
    String role,
  ) {
    final normalizedRole = role.trim().toLowerCase();
    final nowMs = now.millisecondsSinceEpoch;

    if (raw is Map) {
      final bool isActive = raw['active'] == true;
      final bool suppressNewYear =
          raw['suppressBuiltInNewYear2027'] == true ||
          raw['id']?.toString() == 'new_year_2027_0101';

      if (!isActive) {
        if (suppressNewYear) return null;
        return builtInForDate(now);
      }

      final targetVal = (raw['target'] ?? 'all').toString().trim().toLowerCase();
      final matchesRole =
          targetVal == 'all' ||
          targetVal == 'both' ||
          targetVal == normalizedRole;
      if (!matchesRole) return null;

      final expiresAtMs =
          int.tryParse((raw['expiresAtMs'] ?? '0').toString()) ?? 0;
      if (expiresAtMs > 0 && nowMs >= expiresAtMs) {
        return null;
      }

      final id = (raw['id'] ?? 'festive_custom').toString().trim();
      final title = (raw['title'] ?? 'Happy New Year 2027! 🎉').toString().trim();
      final message = (raw['message'] ??
              'Wishing you joy, health & great meals all year! — GEC Patan Hostel Mess')
          .toString()
          .trim();
      final animationType = (raw['animationType'] ?? 'fireworks')
          .toString()
          .trim()
          .toLowerCase();

      return FestiveGreetingConfig(
        id: id.isEmpty ? 'festive_custom' : id,
        title: title.isEmpty ? 'Happy New Year 2027! 🎉' : title,
        message: message,
        target: targetVal,
        animationType: animationType,
        expiresAtMs: expiresAtMs,
        active: true,
      );
    }

    return builtInForDate(now);
  }
}

/// Shared listener & one-time animation gate across Student and Admin dashboards.
class FestiveGreetingService extends ChangeNotifier {
  FestiveGreetingService._();
  static final FestiveGreetingService instance = FestiveGreetingService._();

  DateTime Function() _nowProvider = DateTime.now;
  StreamSubscription<DatabaseEvent>? _sub;
  Timer? _expiryTimer;
  dynamic _lastRawConfig;
  bool _initialized = false;

  final Map<String, FestiveGreetingConfig?> _activeByRole = {};
  final Map<String, bool> _showOverlayByRole = {};
  final Map<String, bool> _bannerClosedByRole = {};
  final Set<String> _evaluatedKeys = {};

  void ensureInitialized(DateTime Function() nowProvider, String role) {
    _nowProvider = nowProvider;
    if (!_initialized) {
      _initialized = true;
      _listenRemote();
      _expiryTimer?.cancel();
      _expiryTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        _recomputeAllRoles();
      });
    }
    _evaluateForRole(role);
  }

  void _listenRemote() {
    _sub?.cancel();
    _sub = FirebaseDatabase.instance
        .ref('system_config/festival_greeting')
        .onValue
        .listen(
          (event) {
            _lastRawConfig = event.snapshot.value;
            _recomputeAllRoles();
          },
          onError: (_) {},
        );
  }

  void _recomputeAllRoles() {
    final roles = <String>{..._activeByRole.keys, 'student', 'admin'};
    for (final r in roles) {
      _evaluateForRole(r);
    }
  }

  Future<void> _evaluateForRole(String role) async {
    final now = _nowProvider();
    final cfg = FestiveGreetingConfig.resolveActive(_lastRawConfig, now, role);
    final prevCfg = _activeByRole[role];
    _activeByRole[role] = cfg;

    if (cfg == null) {
      final hadOverlay = _showOverlayByRole[role] == true;
      _showOverlayByRole[role] = false;
      if (prevCfg != null || hadOverlay) {
        notifyListeners();
      }
      return;
    }

    final evalKey = '${role}_${cfg.id}';
    if (_evaluatedKeys.contains(evalKey)) {
      if (prevCfg?.id != cfg.id ||
          prevCfg?.title != cfg.title ||
          prevCfg?.message != cfg.message) {
        notifyListeners();
      }
      return;
    }
    _evaluatedKeys.add(evalKey);

    try {
      final prefs = await SharedPreferences.getInstance();
      final seenAnimKey = 'festive_anim_seen_${role}_${cfg.id}';
      final closedKey = 'festive_banner_closed_${role}_${cfg.id}';

      final bool alreadySeenAnim = prefs.getBool(seenAnimKey) ?? false;
      final bool alreadyClosedBanner = prefs.getBool(closedKey) ?? false;

      _bannerClosedByRole[role] = alreadyClosedBanner;
      if (!alreadySeenAnim) {
        // Persist immediately so the one-time burst never repeats on subsequent opens.
        await prefs.setBool(seenAnimKey, true);
        _showOverlayByRole[role] = true;
      } else {
        _showOverlayByRole[role] = false;
      }
    } catch (_) {
      _showOverlayByRole[role] = false;
    }

    notifyListeners();
  }

  FestiveGreetingConfig? activeConfigFor(String role) {
    final now = _nowProvider();
    final cfg = _activeByRole[role];
    if (cfg == null) return null;
    if (cfg.expiresAtMs > 0 && now.millisecondsSinceEpoch >= cfg.expiresAtMs) {
      return null;
    }
    return cfg;
  }

  bool shouldShowBanner(String role) {
    final cfg = activeConfigFor(role);
    if (cfg == null) return false;
    return _bannerClosedByRole[role] != true;
  }

  bool shouldShowOverlay(String role) {
    final cfg = activeConfigFor(role);
    if (cfg == null) return false;
    return _showOverlayByRole[role] == true;
  }

  void completeOverlay(String role) {
    if (_showOverlayByRole[role] == true) {
      _showOverlayByRole[role] = false;
      notifyListeners();
    }
  }

  Future<void> dismissBanner(String role) async {
    final cfg = _activeByRole[role];
    _bannerClosedByRole[role] = true;
    notifyListeners();
    if (cfg != null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('festive_banner_closed_${role}_${cfg.id}', true);
      } catch (_) {}
    }
  }
}

/// Top dashboard festive message banner shown until expiry (midnight 12:00 AM).
class FestiveGreetingBanner extends StatefulWidget {
  final String role;
  final DateTime Function() nowProvider;

  const FestiveGreetingBanner({
    super.key,
    required this.role,
    required this.nowProvider,
  });

  @override
  State<FestiveGreetingBanner> createState() => _FestiveGreetingBannerState();
}

class _FestiveGreetingBannerState extends State<FestiveGreetingBanner> {
  @override
  void initState() {
    super.initState();
    FestiveGreetingService.instance.ensureInitialized(
      widget.nowProvider,
      widget.role,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: FestiveGreetingService.instance,
      builder: (context, _) {
        if (!FestiveGreetingService.instance.shouldShowBanner(widget.role)) {
          return const SizedBox.shrink();
        }
        final cfg = FestiveGreetingService.instance.activeConfigFor(widget.role);
        if (cfg == null) return const SizedBox.shrink();

        return Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF1E1B4B), Color(0xFF7C2D12), Color(0xFFD97706)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFFCD34D), width: 1.2),
            boxShadow: [
              BoxShadow(
                color: Colors.amber.withValues(alpha: 0.28),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.22),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.celebration_rounded,
                  color: Color(0xFFFDE68A),
                  size: 22,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      cfg.title,
                      style: const TextStyle(
                        color: Color(0xFFFEF3C7),
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.2,
                      ),
                    ),
                    if (cfg.message.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        cfg.message,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, color: Color(0xFFFDE68A), size: 18),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                tooltip: 'Dismiss',
                onPressed: () =>
                    FestiveGreetingService.instance.dismissBanner(widget.role),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Non-blocking full-screen fireworks + confetti overlay played ONCE per greeting ID.
class FestiveOverlayLayer extends StatefulWidget {
  final String role;
  final DateTime Function() nowProvider;

  const FestiveOverlayLayer({
    super.key,
    required this.role,
    required this.nowProvider,
  });

  @override
  State<FestiveOverlayLayer> createState() => _FestiveOverlayLayerState();
}

class _FestiveOverlayLayerState extends State<FestiveOverlayLayer> {
  @override
  void initState() {
    super.initState();
    FestiveGreetingService.instance.ensureInitialized(
      widget.nowProvider,
      widget.role,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: FestiveGreetingService.instance,
      builder: (context, _) {
        if (!FestiveGreetingService.instance.shouldShowOverlay(widget.role)) {
          return const SizedBox.shrink();
        }
        final cfg = FestiveGreetingService.instance.activeConfigFor(widget.role);
        if (cfg == null) return const SizedBox.shrink();

        return _FestiveFireworksBurstWidget(
          key: ValueKey('festive_burst_${widget.role}_${cfg.id}'),
          title: cfg.title,
          message: cfg.message,
          animationType: cfg.animationType,
          onDone: () => FestiveGreetingService.instance.completeOverlay(widget.role),
        );
      },
    );
  }
}

class _FestiveFireworksBurstWidget extends StatefulWidget {
  final String title;
  final String message;
  final String animationType;
  final VoidCallback onDone;

  const _FestiveFireworksBurstWidget({
    super.key,
    required this.title,
    required this.message,
    required this.animationType,
    required this.onDone,
  });

  @override
  State<_FestiveFireworksBurstWidget> createState() =>
      _FestiveFireworksBurstWidgetState();
}

class _FestiveFireworksBurstWidgetState
    extends State<_FestiveFireworksBurstWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4800),
    );
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        widget.onDone();
      }
    });
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: true,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final double t = _controller.value;
          final double cardOpacity = t < 0.12
              ? (t / 0.12)
              : (t > 0.78 ? math.max(0.0, (1.0 - t) / 0.22) : 1.0);
          final double cardScale = t < 0.15
              ? (0.82 + 0.18 * Curves.easeOutBack.transform(t / 0.15))
              : 1.0;

          return Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(
                painter: _FireworkAndConfettiPainter(
                  progress: t,
                  animationType: widget.animationType,
                ),
              ),
              Center(
                child: Opacity(
                  opacity: cardOpacity.clamp(0.0, 1.0),
                  child: Transform.scale(
                    scale: cardScale,
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 28),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 18,
                      ),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [
                            Color(0xEE1E1B4B),
                            Color(0xEE7C2D12),
                            Color(0xEEB45309),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: const Color(0xFFFDE047),
                          width: 2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.amber.withValues(alpha: 0.45),
                            blurRadius: 24,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('🎆🎊✨', style: TextStyle(fontSize: 32)),
                          const SizedBox(height: 8),
                          Text(
                            widget.title,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Color(0xFFFEF08A),
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              decoration: TextDecoration.none,
                            ),
                          ),
                          if (widget.message.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              widget.message,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                decoration: TextDecoration.none,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _FireworkAndConfettiPainter extends CustomPainter {
  final double progress;
  final String animationType;

  _FireworkAndConfettiPainter({
    required this.progress,
    required this.animationType,
  });

  static const List<Color> _palette = [
    Color(0xFFFDE047),
    Color(0xFFFB7185),
    Color(0xFF38BDF8),
    Color(0xFF4ADE80),
    Color(0xFFC084FC),
    Color(0xFFFB923C),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final fadeOut = progress > 0.80 ? math.max(0.0, (1.0 - progress) / 0.20) : 1.0;
    if (fadeOut <= 0) return;

    // 1. Confetti falling across the screen
    final rng = math.Random(2027);
    final confettiCount = animationType == 'sparkles' ? 32 : 58;
    for (int i = 0; i < confettiCount; i++) {
      final startX = rng.nextDouble() * size.width;
      final speed = 0.65 + rng.nextDouble() * 0.85;
      final drift = (rng.nextDouble() - 0.5) * 80;
      final y = ((-0.15 + progress * speed * 1.3) * size.height);
      if (y < -20 || y > size.height + 20) continue;
      final x = startX + math.sin(progress * 8 + i) * 18 + drift * progress;
      final color = _palette[i % _palette.length].withValues(alpha: 0.9 * fadeOut);
      final paint = Paint()..color = color;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(progress * (4 + i % 5) + i);
      final w = 6.0 + (i % 4) * 2.0;
      final h = 4.0 + (i % 3) * 1.5;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: w, height: h),
          const Radius.circular(1.5),
        ),
        paint,
      );
      canvas.restore();
    }

    if (animationType == 'confetti') return;

    // 2. Staggered firework bursts
    const bursts = [
      (0.22, 0.22, 0.00, 0),
      (0.78, 0.20, 0.12, 1),
      (0.50, 0.16, 0.24, 2),
      (0.24, 0.42, 0.36, 3),
      (0.76, 0.40, 0.48, 4),
      (0.50, 0.28, 0.60, 5),
    ];

    for (final b in bursts) {
      final localT = (progress - b.$3) / 0.38;
      if (localT <= 0 || localT >= 1.0) continue;
      final cx = size.width * b.$1;
      final cy = size.height * b.$2;
      final maxRadius = math.min(size.width, size.height) * 0.24;
      final ease = 1.0 - math.pow(1.0 - localT, 3).toDouble();
      final burstAlpha = (1.0 - localT) * fadeOut;
      final baseColor = _palette[b.$4 % _palette.length];

      const sparks = 22;
      for (int s = 0; s < sparks; s++) {
        final angle = (2 * math.pi / sparks) * s + (b.$4 * 0.3);
        final dist = maxRadius * ease * (0.75 + (s % 3) * 0.15);
        final gravity = localT * localT * 26;
        final sx = cx + math.cos(angle) * dist;
        final sy = cy + math.sin(angle) * dist + gravity;
        final tx = cx + math.cos(angle) * (dist * 0.72);
        final ty = cy + math.sin(angle) * (dist * 0.72) + gravity * 0.7;

        final linePaint = Paint()
          ..color = baseColor.withValues(alpha: burstAlpha * 0.75)
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(tx, ty), Offset(sx, sy), linePaint);

        final dotPaint = Paint()
          ..color = Colors.white.withValues(alpha: burstAlpha);
        canvas.drawCircle(Offset(sx, sy), 2.5, dotPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FireworkAndConfettiPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.animationType != animationType;
}
