import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../controllers/upload_controller.dart';
import '../widgets/app_widget.dart';
import '../widgets/shared_widget.dart' hide GlassCard, StepIndicator;

/// ---------------------------------------------------------------------------
/// UploadScreen
/// ---------------------------------------------------------------------------
/// GetX "improper use" rules obeyed throughout:
///
///  1. NEVER nest Obx inside another Obx.
///  2. NEVER read a non-observable (plain getter that computes from .value)
///     outside of an Obx/GetBuilder — it won't react to changes.
///  3. NEVER use `if (ctrl.someGetter)` in the static build() body to
///     conditionally show/hide widgets — wrap the condition inside Obx.
///  4. Every Obx callback MUST actually read at least one .obs field
///     (directly via ctrl._field.value or via a getter that reads .value).
///     An Obx that reads zero observables triggers the warning.
///
/// Pattern used here: one top-level GetX<UploadController> wraps the whole
/// body so all child widgets can call `controller.xxx` and react correctly,
/// with targeted Obx blocks only where subtree granularity is needed.
/// ---------------------------------------------------------------------------
class UploadScreen extends StatelessWidget {
  const UploadScreen({super.key});

  @override
  Widget build(BuildContext context) {
    // GetX<T> rebuilds this subtree whenever update() is called OR when any
    // Obx inside reads an observable that changes.
    return GetX<UploadController>(
      builder: (ctrl) {
        return Scaffold(
          backgroundColor: AppTheme.background,
          appBar: AppBar(
            title: const Text('Upload & Verify'),
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new_rounded),
              onPressed: Get.back,
            ),
            bottom: const PreferredSize(
              preferredSize: Size.fromHeight(1),
              child: Divider(height: 1, thickness: 1, color: AppTheme.border),
            ),
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── Step indicator ────────────────────────────────────────
                  const Center(
                    child: StepIndicator(currentStep: 2, totalSteps: 2),
                  ),
                  const SizedBox(height: 28),

                  // ── Reference face (static — capturedPath never changes) ──
                  const _SectionLabel(label: 'REFERENCE FACE'),
                  const SizedBox(height: 10),
                  _FaceCard(
                    imagePath: ctrl.capturedPath,
                    label: 'Captured',
                    labelColor: AppTheme.primary,
                  ),
                  const SizedBox(height: 28),

                  // ── Comparison image ──────────────────────────────────────
                  const _SectionLabel(label: 'COMPARISON IMAGE'),
                  const SizedBox(height: 10),

                  // Reads ctrl.uploadedPath (.obs), ctrl.isMatched, ctrl.isMismatched
                  // — all backed by the same _status.obs / _uploadedPath.obs,
                  // so this single GetX rebuild covers them correctly.
                  if (ctrl.uploadedPath.isNotEmpty)
                    Column(
                      children: [
                        _FaceCard(
                          imagePath: ctrl.uploadedPath,
                          label: ctrl.isMatched
                              ? '✓ Matched'
                              : ctrl.isMismatched
                              ? '✗ No Match'
                              : 'Uploaded',
                          labelColor: ctrl.isMatched
                              ? AppTheme.success
                              : ctrl.isMismatched
                              ? AppTheme.accent
                              : AppTheme.warning,
                        ),
                        const SizedBox(height: 12),
                      ],
                    )
                  else
                    _EmptyImageSlot(onTap: ctrl.pickImage),

                  const SizedBox(height: 12),

                  // ── Pick / Change image button ────────────────────────────
                  SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: OutlinedButton.icon(
                      onPressed: ctrl.isProcessing ? null : ctrl.pickImage,
                      icon: const Icon(Icons.photo_library_outlined, size: 20),
                      label: Text(
                        ctrl.uploadedPath.isNotEmpty
                            ? 'Change Image'
                            : 'Choose from Gallery',
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.primary,
                        side: const BorderSide(
                            color: AppTheme.primary, width: 1.5),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 28),

                  // ── Status / result card ──────────────────────────────────
                  if (ctrl.isProcessing)
                    _ProcessingCard(message: ctrl.statusMessage)
                  else if (ctrl.isMatched || ctrl.isMismatched)
                    _ResultCard(
                      matched: ctrl.isMatched,
                      similarity: ctrl.similarity,
                    )
                  else if (ctrl.hasError)
                      _ErrorCard(message: ctrl.statusMessage),

                  if (ctrl.isProcessing ||
                      ctrl.isMatched ||
                      ctrl.isMismatched ||
                      ctrl.hasError)
                    const SizedBox(height: 20),

                  // ── Verify button ─────────────────────────────────────────
                  ActionButton(
                    label: ctrl.isProcessing ? 'Verifying…' : 'Verify Faces',
                    icon: Icons.verified_user_rounded,
                    isLoading: ctrl.isProcessing,
                    onPressed: ctrl.uploadedPath.isNotEmpty && !ctrl.isProcessing
                        ? ctrl.verifyFaces
                        : null,
                  ),

                  // ── Reset button (only after a result or error) ───────────
                  if (ctrl.isMatched || ctrl.isMismatched || ctrl.hasError) ...[
                    const SizedBox(height: 12),
                    ActionButton(
                      label: 'Reset',
                      icon: Icons.refresh_rounded,
                      onPressed: ctrl.reset,
                      backgroundColor: AppTheme.surfaceAlt,
                      foregroundColor: AppTheme.textPrimary,
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

// ── Pure display widgets (no GetX dependency — receive plain values) ──────────

class _SectionLabel extends StatelessWidget {
  final String label;
  const _SectionLabel({super.key, required this.label});

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: const TextStyle(
        color: AppTheme.textSecondary,
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.4,
      ),
    );
  }
}

class _FaceCard extends StatelessWidget {
  final String imagePath;
  final String label;
  final Color labelColor;

  const _FaceCard({
    super.key,
    required this.imagePath,
    required this.label,
    required this.labelColor,
  });

  @override
  Widget build(BuildContext context) {
    if (imagePath.isEmpty) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      height: 220,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: labelColor.withOpacity(0.4), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: labelColor.withOpacity(0.08),
            blurRadius: 20,
            spreadRadius: 2,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(17),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.file(File(imagePath), fit: BoxFit.cover),
            CustomPaint(painter: CornerBracketPainter(color: labelColor)),
            Positioned(
              top: 12,
              left: 12,
              child: Container(
                padding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: labelColor.withOpacity(0.9),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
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

class _EmptyImageSlot extends StatelessWidget {
  final VoidCallback onTap;
  const _EmptyImageSlot({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        height: 160,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppTheme.border, width: 1.5),
          color: AppTheme.surface.withOpacity(0.5),
        ),
        child: const Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.add_photo_alternate_outlined,
                color: AppTheme.textSecondary, size: 40),
            SizedBox(height: 10),
            Text(
              'Tap to select an image',
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProcessingCard extends StatelessWidget {
  final String message;
  const _ProcessingCard({required this.message});

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      child: Row(
        children: [
          const SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
                strokeWidth: 2.5, color: AppTheme.primary),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                  color: AppTheme.textPrimary, fontSize: 15),
            ),
          ),
        ],
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  final bool matched;
  final double similarity;
  const _ResultCard({
    required this.matched,
    required this.similarity,
  });

  @override
  Widget build(BuildContext context) {
    final color = matched ? AppTheme.success : AppTheme.accent;
    final icon  = matched ? Icons.check_circle_rounded : Icons.cancel_rounded;
    final title = matched ? 'Identity Confirmed' : 'Identity Mismatch';
    final body  = matched
        ? 'The uploaded face matches the verified face.'
        : 'The uploaded face does not match. Upload rejected.';
    final thresholdPct =
    (MLConstants.cosineThreshold * 100).toStringAsFixed(0);
    final relation = matched ? 'above' : 'below';

    return GlassCard(
      // borderColor: color.withOpacity(0.4),
      child: Column(
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: TextStyle(
                            color: color,
                            fontSize: 17,
                            fontWeight: FontWeight.w700)),
                    const SizedBox(height: 3),
                    Text(body,
                        style: const TextStyle(
                            color: AppTheme.textSecondary,
                            fontSize: 13,
                            height: 1.4)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          SimilarityMeter(similarity: similarity),
          const SizedBox(height: 8),
          Text(
            'Threshold: $thresholdPct%  ($relation threshold)',
            style: const TextStyle(
                color: AppTheme.textSecondary, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  final String message;
  const _ErrorCard({required this.message});

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      // borderColor: AppTheme.accent.withOpacity(0.5),
      child: Row(
        children: [
          const Icon(Icons.warning_amber_rounded,
              color: AppTheme.accent, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Text(message,
                style: const TextStyle(
                    color: AppTheme.textPrimary, fontSize: 14)),
          ),
        ],
      ),
    );
  }
}