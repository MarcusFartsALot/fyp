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
    return AnimatedSize(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeInOut,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child: message == null
            ? const SizedBox.shrink()
            : Container(
          key: ValueKey<String>(message!),
          margin: const EdgeInsets.only(bottom: 24),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF0D0D0D),
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.15),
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
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xFFE59834),
                ),
                child: const Center(
                  child: Icon(
                    Icons.priority_high_rounded,
                    color: Colors.black,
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
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.1,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      message!,
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.85),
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
                color: Colors.white.withOpacity(0.4),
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