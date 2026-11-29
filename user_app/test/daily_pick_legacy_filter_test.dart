import 'package:flutter_test/flutter_test.dart';
import 'package:football_viewer/models/daily_pick.dart';

void main() {
  test('DailyPick parses and serializes is_legacy accurately', () {
    final legacy = DailyPick.fromJson({
      'id': 'leg-1',
      'match': 'Team A vs Team B',
      'league': 'Premier League',
      'pick': 'Team A Win (1)',
      'odds': 1.85,
      'confidence': 72,
      'status': 'settled',
      'result': 'won',
      'is_legacy': true,
    });
    final clean = DailyPick.fromJson({
      'id': 'cln-1',
      'match': 'Team C vs Team D',
      'league': 'NBA',
      'pick': 'Team C ML (Win)',
      'odds': 1.75,
      'confidence': 74,
      'status': 'settled',
      'result': 'won',
      'is_legacy': false,
    });
    final omitted = DailyPick.fromJson({
      'id': 'cln-2',
      'match': 'Team E vs Team F',
      'league': 'Serie A',
      'pick': 'DC 1X',
      'odds': 1.42,
      'confidence': 78,
    });

    expect(legacy.isLegacy, isTrue);
    expect(legacy.toJson()['is_legacy'], isTrue);
    expect(clean.isLegacy, isFalse);
    expect(clean.toJson()['is_legacy'], isFalse);
    expect(omitted.isLegacy, isFalse);

    final filtered = [legacy, clean, omitted].where((p) => !p.isLegacy).toList();
    expect(filtered.map((p) => p.id), ['cln-1', 'cln-2']);
  });
}
