import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../widgets/pages/document_workspace.dart'
    show documentTransition, documentFadeCurve;

/// Fade the routed content while the shell's navigation bar stays in place.
class LibraryFadePage extends CustomTransitionPage<void> {
  LibraryFadePage({
    required LocalKey key,
    required super.child,
    required bool reduceMotion,
  }) : super(
         key: key,
         transitionDuration: reduceMotion ? Duration.zero : documentTransition,
         reverseTransitionDuration:
             reduceMotion ? Duration.zero : documentTransition,
         transitionsBuilder:
             (context, animation, secondaryAnimation, child) => FadeTransition(
               opacity: animation.drive(CurveTween(curve: documentFadeCurve)),
               child: child,
             ),
       );
}
