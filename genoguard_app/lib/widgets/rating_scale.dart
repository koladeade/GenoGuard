import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// A question with one tappable circle per rating from [min] to [max] and optional end labels.
/// Circles shrink to fit, so scales such as 0 to 10 still fit on a phone.
class RatingScale extends StatelessWidget {
  const RatingScale({
    super.key,
    required this.question,
    required this.min,
    required this.max,
    required this.value,
    required this.onChanged,
    this.lowLabel = '',
    this.highLabel = '',
  });

  final String question;
  final int min;
  final int max;
  final String lowLabel;
  final String highLabel;
  final int? value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        question,
        style: AppText.body(18, FontWeight.w700).copyWith(height: 1.35),
      ),
      const SizedBox(height: 14),
      LayoutBuilder(
        builder: (context, box) {
          final count = math.max(1, max - min + 1);
          const gap = 4.0;
          final size = math.min(
            52.0,
            (box.maxWidth - gap * (count - 1)) / count,
          );
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = min; i <= max; i++)
                Semantics(
                  button: true,
                  selected: value == i,
                  label: '$i',
                  child: GestureDetector(
                    onTap: () => onChanged(i),
                    child: Container(
                      width: size,
                      height: size,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: value == i ? AppColors.gold : AppColors.surface,
                        border: Border.all(
                          color: value == i ? AppColors.gold : AppColors.border,
                          width: 1.4,
                        ),
                      ),
                      child: Text(
                        '$i',
                        style: AppText.body(
                          size >= 44 ? 20 : 15,
                          FontWeight.w700,
                          value == i ? AppColors.onGold : AppColors.text,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
      if (lowLabel.isNotEmpty || highLabel.isNotEmpty) ...[
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                lowLabel,
                style: AppText.body(13, FontWeight.w500, AppColors.muted),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                highLabel,
                textAlign: TextAlign.right,
                style: AppText.body(13, FontWeight.w500, AppColors.muted),
              ),
            ),
          ],
        ),
      ],
    ],
  );
}
