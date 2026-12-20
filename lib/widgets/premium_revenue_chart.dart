import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../config/app_theme.dart';

/// Grafik pendapatan dengan TIGA seri dalam satu chart:
/// - Rental & Harian — biru/ungu neon
/// - Member — hijau
/// - Makanan — oranye
///
/// Titik bisa di-hover (desktop) atau di-tap (HP) untuk melihat rincian
/// pendapatan pada tanggal tersebut.
class PremiumRevenueChart extends StatefulWidget {
  /// Seri pendapatan rental (sewa konsol + rental harian).
  final List<double> rental;

  /// Seri penjualan membership.
  final List<double> membership;

  /// Seri pendapatan makanan/minuman.
  final List<double> food;

  /// Tanggal untuk setiap titik (format bebas, biasanya yyyy-MM-dd).
  final List<String> labels;

  /// Jumlah sesi per titik.
  final List<int> sessions;

  const PremiumRevenueChart({
    super.key,
    required this.rental,
    this.membership = const [],
    this.food = const [],
    this.labels = const [],
    this.sessions = const [],
  });

  static const Color _foodColor = Color(0xFFF97316);
  static const Color _foodColor2 = Color(0xFFF59E0B);
  static const Color _memberColor = Color(0xFF10B981);
  static const Color _memberColor2 = Color(0xFF059669);

  @override
  State<PremiumRevenueChart> createState() => _PremiumRevenueChartState();
}

class _PremiumRevenueChartState extends State<PremiumRevenueChart> {
  int? _hoverIndex;
  int? _selectedIndex;
  int? get _activeIndex => _hoverIndex ?? _selectedIndex;

  int get _count => math.max(widget.rental.length,
      math.max(widget.membership.length, widget.food.length));

  int _indexAt(Offset position, Size size) {
    if (_count <= 0) return 0;
    final chartW = math.max(size.width - 40, 1.0);
    final stepX = _count > 1 ? chartW / (_count - 1) : chartW;
    final raw = (position.dx - 20) / (stepX == 0 ? 1 : stepX);
    return raw.round().clamp(0, _count - 1);
  }

  void _onHover(Offset position, Size size) {
    final idx = _indexAt(position, size);
    if (_hoverIndex != idx) setState(() => _hoverIndex = idx);
  }

  void _onTap(Offset position, Size size) {
    final idx = _indexAt(position, size);
    setState(() => _selectedIndex = _selectedIndex == idx ? null : idx);
  }

  double _valueAt(List<double> data, int index) =>
      index >= 0 && index < data.length ? data[index] : 0;

  String _labelAt(int index) {
    if (index >= 0 && index < widget.labels.length) {
      final raw = widget.labels[index];
      final parsed = DateTime.tryParse(raw);
      if (parsed != null) return DateFormat('dd MMM yyyy', 'id').format(parsed);
      if (raw.isNotEmpty) return raw;
    }
    return 'Hari ${index + 1}';
  }

  String _shortLabelAt(int index) {
    if (index >= 0 && index < widget.labels.length) {
      final raw = widget.labels[index];
      final parsed = DateTime.tryParse(raw);
      if (parsed != null) return DateFormat('dd/MM', 'id').format(parsed);
      if (raw.isNotEmpty) return raw;
    }
    return '${index + 1}';
  }

  @override
  Widget build(BuildContext context) {
    double max = 0;
    for (final v in widget.rental) {
      max = math.max(max, v);
    }
    for (final v in widget.membership) {
      max = math.max(max, v);
    }
    for (final v in widget.food) {
      max = math.max(max, v);
    }
    if (max <= 0) max = 1;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF13131F),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withAlpha(10), width: 0.6),
        boxShadow: [
          BoxShadow(
            color: kPrimaryBlue.withAlpha(8),
            blurRadius: 24,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [kPrimaryBlue, kAccentPurple],
                  ),
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: [
                    BoxShadow(color: kPrimaryBlue.withAlpha(50), blurRadius: 8),
                  ],
                ),
                child: const Icon(Icons.trending_up_rounded,
                    color: Colors.white, size: 18),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('GRAFIK PENDAPATAN',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w700)),
                    Text('7 Hari Terakhir • arahkan/tap titik untuk rincian',
                        style: TextStyle(color: kTextSecondary, fontSize: 11)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              _LegendDot(
                  colors: [kPrimaryBlue, kAccentPurple],
                  label: 'Rental & Harian'),
              _LegendDot(colors: [
                PremiumRevenueChart._memberColor,
                PremiumRevenueChart._memberColor2
              ], label: 'Member'),
              _LegendDot(colors: [
                PremiumRevenueChart._foodColor,
                PremiumRevenueChart._foodColor2
              ], label: 'Makanan'),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = Size(constraints.maxWidth, constraints.maxHeight);
                return MouseRegion(
                  onHover: (event) => _onHover(event.localPosition, size),
                  onExit: (_) {
                    if (_hoverIndex != null) {
                      setState(() => _hoverIndex = null);
                    }
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (details) => _onTap(details.localPosition, size),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        CustomPaint(
                          size: size,
                          painter: _ChartPainter(
                            rental: widget.rental,
                            membership: widget.membership,
                            food: widget.food,
                            maxValue: max,
                            activeIndex: _activeIndex,
                            labels: List<String>.generate(
                                _count, (i) => _shortLabelAt(i)),
                          ),
                        ),
                        if (_activeIndex != null)
                          _buildTooltip(size, _activeIndex!, max),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTooltip(Size size, int index, double chartMax) {
    final fmt = NumberFormat('#,###', 'id');
    final rental = _valueAt(widget.rental, index);
    final member = _valueAt(widget.membership, index);
    final food = _valueAt(widget.food, index);
    final total = rental + member + food;
    final sessions = index >= 0 && index < widget.sessions.length
        ? widget.sessions[index]
        : 0;
    final n = _count;
    final chartW = math.max(size.width - 40, 1.0);
    final chartH = math.max(size.height - 30, 1.0);
    final stepX = n > 1 ? chartW / (n - 1) : chartW;
    final pointX = 20 + index * stepX;
    final double pointValue =
        math.max(rental, math.max(member, food)).toDouble();
    final pointY = 10 +
        chartH -
        ((pointValue / math.max(chartMax, 1)).clamp(0.0, 1.0) * chartH);

    const tooltipW = 196.0;
    const tooltipH = 154.0;
    // Jangan pakai clamp dengan batas atas negatif: pada chart pendek (HP),
    // size.height - tooltipH bisa < 0 dan membuat tap melempar ArgumentError
    // sehingga grafik tampak blank.
    final maxLeft = math.max(0.0, size.width - tooltipW);
    final maxTop = math.max(0.0, size.height - tooltipH);
    final left = (pointX - tooltipW / 2).clamp(0.0, maxLeft);
    final top = (pointY - tooltipH - 8).clamp(0.0, maxTop);

    Widget row(String label, double value, Color color) => Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(label,
                    style:
                        const TextStyle(color: kTextSecondary, fontSize: 10)),
              ),
              Text('Rp ${fmt.format(value.toInt())}',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w600)),
            ],
          ),
        );

    return Positioned(
      left: left,
      top: top,
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: tooltipW,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xF21A1A2E),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: kPrimaryBlue.withAlpha(90)),
            boxShadow: [
              BoxShadow(
                  color: Colors.black.withAlpha(120),
                  blurRadius: 16,
                  offset: const Offset(0, 6)),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_labelAt(index),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700)),
              Text('$sessions sesi',
                  style: const TextStyle(color: kTextSecondary, fontSize: 9)),
              const SizedBox(height: 4),
              row('Rental & Harian', rental, kPrimaryBlue),
              row('Member', member, PremiumRevenueChart._memberColor),
              row('Makanan', food, PremiumRevenueChart._foodColor),
              const Divider(color: kBorderColor, height: 10),
              Row(
                children: [
                  const Expanded(
                    child: Text('Total',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w700)),
                  ),
                  Text('Rp ${fmt.format(total.toInt())}',
                      style: const TextStyle(
                          color: kSuccessColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w800)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  final List<Color> colors;
  final String label;
  const _LegendDot({required this.colors, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(colors: colors),
          ),
        ),
        const SizedBox(width: 6),
        Text(label,
            style: const TextStyle(color: kTextSecondary, fontSize: 11)),
      ],
    );
  }
}

class _ChartPainter extends CustomPainter {
  final List<double> rental;
  final List<double> membership;
  final List<double> food;
  final double maxValue;
  final int? activeIndex;
  final List<String> labels;
  _ChartPainter({
    required this.rental,
    required this.membership,
    required this.food,
    required this.maxValue,
    this.activeIndex,
    this.labels = const [],
  });

  static const Color _foodColor = Color(0xFFF97316);
  static const Color _foodColor2 = Color(0xFFF59E0B);
  static const Color _memberColor = Color(0xFF10B981);
  static const Color _memberColor2 = Color(0xFF059669);

  @override
  void paint(Canvas canvas, Size size) {
    final n = math.max(rental.length, math.max(membership.length, food.length));
    if (n == 0) return;

    final chartW = math.max(size.width - 40, 1.0);
    final chartH = math.max(size.height - 30, 1.0);
    final stepX = n > 1 ? chartW / (n - 1) : chartW;
    Offset pointFor(int i, List<double> data) {
      final value = i < data.length ? data[i] : 0;
      final x = 20 + i * stepX;
      final normalizedY =
          maxValue > 0 ? (value / maxValue).clamp(0.0, 1.0) : 0.0;
      return Offset(x, 10 + chartH - normalizedY * chartH);
    }

    // Grid lines
    final gridPaint = Paint()
      ..color = Colors.white.withAlpha(8)
      ..strokeWidth = 0.5;
    for (int i = 0; i <= 4; i++) {
      final y = 10 + chartH * i / 4;
      canvas.drawLine(Offset(20, y), Offset(20 + chartW, y), gridPaint);
    }

    // Label tanggal di bawah chart.
    for (int i = 0; i < n; i++) {
      final label = i < labels.length ? labels[i] : '${i + 1}';
      final tp = TextPainter(
        text: TextSpan(
            text: label,
            style: TextStyle(color: Colors.white.withAlpha(120), fontSize: 8)),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      final x = 20 + i * stepX - tp.width / 2;
      tp.paint(
          canvas, Offset(x.clamp(0, size.width - tp.width), 10 + chartH + 6));
    }

    // Vertical guide saat titik aktif.
    if (activeIndex != null && activeIndex! >= 0 && activeIndex! < n) {
      final x = 20 + activeIndex! * stepX;
      canvas.drawLine(
          Offset(x, 10),
          Offset(x, 10 + chartH),
          Paint()
            ..color = Colors.white.withAlpha(45)
            ..strokeWidth = 1);
    }

    // Gambar makanan lebih dulu (latar), lalu rental di atasnya.
    _drawSeries(
      canvas,
      size: size,
      data: food,
      stepX: stepX,
      chartH: chartH,
      lineColors: const [_foodColor, _foodColor2],
      fillColor: _foodColor.withAlpha(28),
      dotColor: _foodColor,
      activeIndex: activeIndex,
      pointFor: pointFor,
    );
    _drawSeries(
      canvas,
      size: size,
      data: membership,
      stepX: stepX,
      chartH: chartH,
      lineColors: const [_memberColor, _memberColor2],
      fillColor: _memberColor.withAlpha(28),
      dotColor: _memberColor,
      activeIndex: activeIndex,
      pointFor: pointFor,
    );
    _drawSeries(
      canvas,
      size: size,
      data: rental,
      stepX: stepX,
      chartH: chartH,
      lineColors: const [kPrimaryBlue, kAccentPurple, kNeonPink],
      fillColor: kPrimaryBlue.withAlpha(38),
      dotColor: kPrimaryBlue,
      activeIndex: activeIndex,
      pointFor: pointFor,
    );
  }

  void _drawSeries(
    Canvas canvas, {
    required Size size,
    required List<double> data,
    required double stepX,
    required double chartH,
    required List<Color> lineColors,
    required Color fillColor,
    required Color dotColor,
    required int? activeIndex,
    required Offset Function(int, List<double>) pointFor,
  }) {
    if (data.isEmpty) return;

    final points = <Offset>[];
    for (int i = 0; i < data.length; i++) {
      points.add(pointFor(i, data));
    }

    if (points.length >= 2) {
      final fillPath = Path()..moveTo(points.first.dx, 10 + chartH);
      for (final p in points) {
        fillPath.lineTo(p.dx, p.dy);
      }
      fillPath.lineTo(points.last.dx, 10 + chartH);
      fillPath.close();

      final fillPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [fillColor, fillColor.withAlpha(0)],
        ).createShader(Rect.fromLTWH(0, 10, size.width, chartH));
      canvas.drawPath(fillPath, fillPaint);

      final linePath = Path()..moveTo(points.first.dx, points.first.dy);
      for (int i = 1; i < points.length; i++) {
        final prev = points[i - 1];
        final curr = points[i];
        final cx = (prev.dx + curr.dx) / 2;
        linePath.quadraticBezierTo(
            prev.dx, prev.dy, cx, (prev.dy + curr.dy) / 2);
      }
      linePath.lineTo(points.last.dx, points.last.dy);

      final linePaint = Paint()
        ..shader = LinearGradient(colors: lineColors)
            .createShader(Rect.fromLTWH(0, 0, size.width, size.height))
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(linePath, linePaint);
    }

    for (int i = 0; i < points.length; i++) {
      final p = points[i];
      final active = activeIndex == i;
      canvas.drawCircle(p, active ? 9 : 6,
          Paint()..color = dotColor.withAlpha(active ? 55 : 30));
      canvas.drawCircle(p, active ? 5 : 3.5, Paint()..color = dotColor);
      canvas.drawCircle(p, active ? 2.2 : 1.5, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(covariant _ChartPainter oldDelegate) =>
      rental != oldDelegate.rental ||
      membership != oldDelegate.membership ||
      food != oldDelegate.food ||
      maxValue != oldDelegate.maxValue ||
      activeIndex != oldDelegate.activeIndex ||
      labels != oldDelegate.labels;
}
