import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'ui.dart';

/// The sign of a gas or petrol company: a coloured circle with its short name, or the picture that the admin uploaded.
/// The colours and letters are our own. They are no logos.
class Company {
  const Company._(this.key, this.short, this.color, [this.ink = C.white]);
  final String key, short;
  final Color color, ink;

  static const none = Company._('', '', Color(0xFF3D4750));
  static const _all = [
    Company._('adani', 'AG', Color(0xFF6A3FA0)), Company._('gujarat', 'GG', Color(0xFF1C6FB8)), Company._('torrent', 'TG', Color(0xFFC2541B)), Company._('sabarmati', 'SG', Color(0xFF0E7C86)), Company._('charotar', 'CG', Color(0xFF7A5B12)),
    Company._('vadodara', 'VG', Color(0xFF9A2F6B)), Company._('irm', 'IRM', Color(0xFF2F6E3B)), Company._('igl', 'IGL', Color(0xFF2E7D32)), Company._('mgl', 'MGL', Color(0xFF00695C)), Company._('mngl', 'MN', Color(0xFF5D4037)),
    Company._('gail', 'GAIL', Color(0xFFA33A00)), Company._('megha', 'MG', Color(0xFF284B9B)), Company._('think', 'TH', Color(0xFF00796B)), Company._('green', 'GR', Color(0xFF388E3C)), Company._('agp', 'AGP', Color(0xFF37508C)),
    Company._('hcg', 'HCG', Color(0xFF8A4B08)), Company._('bgl', 'BGL', Color(0xFF4A6B1F)), Company._('iocl', 'IOC', Color(0xFFD9531E)), Company._('hp', 'HP', Color(0xFF14316E)), Company._('bpcl', 'BPC', Color(0xFFF2C300), C.ink),
    Company._('jio', 'JIO', Color(0xFF0B5D3B)), Company._('nayara', 'NY', Color(0xFF1F4E9C)), Company._('shell', 'SH', Color(0xFFF6C915), C.ink),
  ];
  static final _byKey = {for (final c in _all) c.key: c};
  static Company of(String key) => _byKey[key] ?? none;

  /// Names and pictures as the server sent them last.
  static final names = <String, String>{};
  static final pictures = <String, ui.Image>{};
  static final _files = <String, String>{};
  String get name => names[key] ?? '';
  ui.Image? get picture => pictures[key];

  /// Loads the pictures of the admin once. [done] runs when a new one is there.
  static void take(AppState app, Json j, VoidCallback done) {
    for (final e in j.entries) {
      final v = obj(e.value), file = v['logo'] as String?;
      names[e.key] = v['name'] as String? ?? '';
      if (file == _files[e.key]) continue;
      if (file == null) {
        _files.remove(e.key);
        pictures.remove(e.key);
        continue;
      }
      _files[e.key] = file;
      unawaited(() async {
        try {
          final codec = await ui.instantiateImageCodec(await app.backend.file(file), targetWidth: 160);
          pictures[e.key] = (await codec.getNextFrame()).image;
          done();
        } catch (_) {
          _files.remove(e.key); // The short name stays. The next look tries again.
        }
      }());
    }
  }

  /// Draws the sign into a circle, also for the pins on the map.
  void paint(Canvas canvas, Offset m, double r) {
    final pic = picture;
    if (pic != null) {
      final side = pic.width < pic.height ? pic.width.toDouble() : pic.height.toDouble();
      canvas
        ..drawCircle(m, r, Paint()..color = C.white)
        ..save()
        ..clipPath(Path()..addOval(Rect.fromCircle(center: m, radius: r)))
        ..drawImageRect(pic, Rect.fromCenter(center: Offset(pic.width / 2, pic.height / 2), width: side, height: side), Rect.fromCircle(center: m, radius: r), Paint()..filterQuality = FilterQuality.medium)
        ..restore();
      return;
    }
    canvas.drawCircle(m, r, Paint()..color = color);
    final t = TextPainter(
      text: short.isEmpty
          ? TextSpan(text: String.fromCharCode(PhF.fuel.codePoint), style: TextStyle(fontFamily: PhF.fuel.fontFamily, fontSize: r * 1.15, color: ink))
          : TextSpan(text: short, style: TextStyle(fontFamily: 'Overpass', fontWeight: FontWeight.w800, letterSpacing: -.3, height: 1, fontSize: r * switch (short.length) { 2 => .95, 3 => .74, _ => .58 }, color: ink)),
      textDirection: TextDirection.ltr,
    )..layout();
    t.paint(canvas, m - Offset(t.width / 2, t.height / 2 - (short.isEmpty ? 0 : r * .07)));
  }
}

class CompanySign extends StatelessWidget {
  const CompanySign(this.company, {super.key, required this.size});
  final Company company;
  final double size;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(child: CustomPaint(size: Size.square(size), painter: _SignPaint(company, company.picture)));
}

class _SignPaint extends CustomPainter {
  const _SignPaint(this.c, this.picture);
  final Company c;
  final ui.Image? picture;
  @override
  void paint(Canvas canvas, Size size) {
    final m = size.center(Offset.zero), r = size.width / 2;
    c.paint(canvas, m, r);
    if (picture != null) canvas.drawCircle(m, r - .5, Paint()..style = PaintingStyle.stroke..color = C.line);
  }

  @override
  bool shouldRepaint(_SignPaint old) => old.c != c || old.picture != picture;
}
