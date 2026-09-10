import 'package:flutter/material.dart';

class JMErrorBanner extends StatelessWidget {
  final String? message;
  final String title;
  final VoidCallback onDismiss;

  const JMErrorBanner({
    super.key,
    required this.message,
    this.title = 'Action Required',
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedSize(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeInOut,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child:
            message == null
                ? const SizedBox.shrink()
                : Container(
                  key: ValueKey<String>(message!),
                  margin: const EdgeInsets.only(bottom: 24),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer,
                    border: Border.all(
                      color: scheme.error.withValues(alpha: 0.35),
                    ),
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.10),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: scheme.onErrorContainer,
                        ),
                        child: Center(
                          child: Icon(
                            Icons.priority_high_rounded,
                            color: scheme.errorContainer,
                            size: 14,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),

                      // ── Title & Message Block ────────────────────────────────
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              title,
                              style: TextStyle(
                                color: scheme.onErrorContainer,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.1,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              message!,
                              style: TextStyle(
                                color: scheme.onErrorContainer,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w400,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),

                      // ── Dismiss Close Button ─────────────────────────────────
                      IconButton(
                        icon: const Icon(Icons.close_rounded, size: 16),
                        color: scheme.onErrorContainer,
                        tooltip: 'Dismiss message',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        splashRadius: 16,
                        onPressed: onDismiss,
                      ),
                    ],
                  ),
                ),
      ),
    );
  }
}
