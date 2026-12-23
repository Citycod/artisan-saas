import 'package:material_ui/material_ui.dart';

import '../l10n/app_copy.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

class ReceiptRow {
  const ReceiptRow(this.label, this.amount);
  final String label;
  final String amount;
}

class ReceiptCard extends StatelessWidget {
  const ReceiptCard({
    super.key,
    required this.customer,
    required this.rows,
    required this.total,
    required this.isExample,
  });

  final String customer;
  final List<ReceiptRow> rows;
  final String total;
  final bool isExample;

  @override
  Widget build(BuildContext context) {
    return ClipPath(
      clipper: const _ReceiptClipper(),
      child: Container(
        width: double.infinity,
        color: AppColors.paper,
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'For $customer',
                    style: AppTheme.text(13, color: AppColors.muted),
                  ),
                ),
                Text(
                  isExample ? AppCopy.exampleQuote : AppCopy.notSavedYet,
                  style: AppTheme.text(
                    13,
                    weight: FontWeight.w700,
                    color: AppColors.warning,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const _DashedDivider(),
            const SizedBox(height: 12),
            ...rows.map(
              (row) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        row.label,
                        style: AppTheme.text(15, color: AppColors.ink),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      row.amount,
                      style: AppTheme.text(
                        15,
                        weight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            const _DashedDivider(),
            const SizedBox(height: 14),
            Text('Total', style: AppTheme.text(13, color: AppColors.muted)),
            const SizedBox(height: 2),
            Text(
              total,
              style: AppTheme.text(
                34,
                weight: FontWeight.w800,
                color: AppColors.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashedDivider extends StatelessWidget {
  const _DashedDivider();

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 1,
    width: double.infinity,
    child: CustomPaint(painter: _DashPainter()),
  );
}

class _DashPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.line
      ..strokeWidth = 1.5;
    for (double x = 0; x < size.width; x += 10) {
      canvas.drawLine(
        Offset(x, 0),
        Offset((x + 6).clamp(0, size.width), 0),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ReceiptClipper extends CustomClipper<Path> {
  const _ReceiptClipper();

  @override
  Path getClip(Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height - 7);
    var x = size.width;
    while (x > 0) {
      x = (x - 5).clamp(0, size.width);
      path.lineTo(x, size.height);
      x = (x - 5).clamp(0, size.width);
      path.lineTo(x, size.height - 7);
    }
    return path
      ..lineTo(0, 0)
      ..close();
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}
