import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/theme/app_theme.dart';
import '../controllers/face_verification_controller.dart';
import '../widgets/shared_widget.dart';

class FaceVerificationScreen extends StatelessWidget {
  const FaceVerificationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<FaceVerificationController>();

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // ── Layer 1: Camera preview or captured still ───────────────────
          _CameraLayer(ctrl: ctrl),

          // ── Layer 2: Dark gradient overlays ────────────────────────────
          _GradientOverlay(),

          // ── Layer 3: Scan line (animated while processing) ──────────────
          Obx(() => ScanLineOverlay(active: ctrl.isProcessing)),

          // ── Layer 4: Face guide (hidden after capture) ──────────────────
          Obx(() {
            if (ctrl.isDone || ctrl.hasError) return const SizedBox.shrink();
            return const Center(child: FaceGuideOval());
          }),

          // ── Layer 5: UI chrome ──────────────────────────────────────────
          SafeArea(
            child: Column(
              children: [
                _Header(),
                const Spacer(),
                _BottomPanel(ctrl: ctrl),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Sub-widgets ───────────────────────────────────────────────────────────────

class _CameraLayer extends StatelessWidget {
  final FaceVerificationController ctrl;
  const _CameraLayer({required this.ctrl});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (ctrl.isDone && ctrl.capturedPath.isNotEmpty) {
        return Image.file(File(ctrl.capturedPath), fit: BoxFit.cover);
      }
      return GetBuilder<FaceVerificationController>(
        id: 'camera',
        builder: (c) {
          if (!c.isCameraReady) {
            return const ColoredBox(
              color: Colors.black,
              child: Center(
                child: CircularProgressIndicator(color: AppTheme.primary),
              ),
            );
          }
          return CameraPreview(c.cameraController!);
        },
      );
    });
  }
}

class _GradientOverlay extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Top
        Container(
          height: 180,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.black.withOpacity(0.75), Colors.transparent],
            ),
          ),
        ),
        const Spacer(),
        // Bottom
        Container(
          height: 360,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [Colors.black.withOpacity(0.92), Colors.transparent],
            ),
          ),
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      child: Column(
        children: [
          const StepIndicator(currentStep: 1, totalSteps: 2),
          const SizedBox(height: 16),
          Obx(() {
            final ctrl = Get.find<FaceVerificationController>();
            return Text(
              ctrl.isDone
                  ? 'Face Captured'
                  : ctrl.isProcessing
                  ? ctrl.statusMessage
                  : 'Centre your face in the oval',
              style: const TextStyle(
                color: AppTheme.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.3,
              ),
              textAlign: TextAlign.center,
            );
          }),
        ],
      ),
    );
  }
}

class _BottomPanel extends StatelessWidget {
  final FaceVerificationController ctrl;
  const _BottomPanel({required this.ctrl});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
      child: Obx(() {
        // ── Error state ───────────────────────────────────────────────────
        if (ctrl.hasError) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ErrorCard(message: ctrl.statusMessage),
              const SizedBox(height: 16),
              ActionButton(
                label: 'Try Again',
                icon: Icons.refresh_rounded,
                onPressed: ctrl.retake,
                backgroundColor: AppTheme.accent,
                foregroundColor: Colors.white,
              ),
            ],
          );
        }

        // ── Processing state ──────────────────────────────────────────────
        if (ctrl.isProcessing) {
          return GlassCard(
            child: Row(
              children: [
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: AppTheme.primary,
                  ),
                ),
                const SizedBox(width: 14),
                Text(
                  ctrl.statusMessage,
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          );
        }

        // ── Done state ────────────────────────────────────────────────────
        if (ctrl.isDone) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlassCard(
                // borderColor: AppTheme.primary.withOpacity(0.4),
                child: Column(
                  children: [
                    const Text(
                      'Detected Gender',
                      style: TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1.1,
                      ),
                    ),
                    const SizedBox(height: 12),
                    StatusBadge(
                      label: ctrl.detectedGender,
                      color: ctrl.detectedGender == 'Male'
                          ? const Color(0xFF4FC3F7)
                          : const Color(0xFFF48FB1),
                      icon: ctrl.detectedGender == 'Male'
                          ? Icons.male_rounded
                          : Icons.female_rounded,
                    ),
                    const SizedBox(height: 14),
                    const Row(
                      children: [
                        Icon(
                          Icons.check_circle_rounded,
                          color: AppTheme.success,
                          size: 16,
                        ),
                        SizedBox(width: 6),
                        Text(
                          'Face signature generated',
                          style: TextStyle(
                            color: AppTheme.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    flex: 1,
                    child: _OutlineBtn(
                      label: 'Retake',
                      icon: Icons.refresh_rounded,
                      onPressed: ctrl.retake,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: ActionButton(
                      label: 'Next',
                      icon: Icons.arrow_forward_rounded,
                      onPressed: ctrl.goToUploadScreen,
                    ),
                  ),
                ],
              ),
            ],
          );
        }

        // ── Idle state: capture button ────────────────────────────────────
        return _CaptureButton(onPressed: ctrl.captureAndProcess);
      }),
    );
  }
}

class _CaptureButton extends StatelessWidget {
  final VoidCallback onPressed;
  const _CaptureButton({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onPressed,
      child: Center(
        child: Container(
          width: 80,
          height: 80,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: AppTheme.primary, width: 3),
            color: AppTheme.primary.withOpacity(0.1),
            boxShadow: [
              BoxShadow(
                color: AppTheme.primary.withOpacity(0.25),
                blurRadius: 20,
                spreadRadius: 2,
              ),
            ],
          ),
          child: Center(
            child: Container(
              width: 58,
              height: 58,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: AppTheme.primary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OutlineBtn extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  const _OutlineBtn({
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 56,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 18, color: AppTheme.textSecondary),
        label: Text(
          label,
          style: const TextStyle(color: AppTheme.textSecondary),
        ),
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: AppTheme.border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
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
            child: Text(
              message,
              style: const TextStyle(
                color: AppTheme.textPrimary,
                fontSize: 14,
              ),
            ),
          ),
        ],
      ),
    );
  }
}