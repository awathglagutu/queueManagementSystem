import 'package:flutter_test/flutter_test.dart';
import 'package:queue_app/models/models.dart';

void main() {
  test('QueueTicket parses API JSON', () {
    final t = QueueTicket.fromJson({
      'id': 7,
      'ticket_code': 'A-004',
      'queue_number': 4,
      'ticket_date': '2026-12-05',
      'status': 'waiting',
      'note': null,
      'counter': {'id': 1, 'code': 'A', 'name': 'Customer Service'},
      'user': {'id': 2, 'full_name': 'Ali Demo', 'email': 'user@queue.test'},
      'people_ahead': 2,
      'estimated_wait_min': 10,
      'created_at': '2026-12-05 09:00:00',
    });
    expect(t.ticketCode, 'A-004');
    expect(t.isActive, isTrue);
    expect(t.canUserCancel, isTrue);
    expect(t.counterName, 'Customer Service');
  });

  test('Next ticket preview is zero-padded', () {
    final c = ServiceCounter.fromJson({
      'id': 1, 'code': 'B', 'name': 'Payments', 'avg_service_minutes': 3,
      'is_open': true, 'is_active': true, 'waiting_count': 0, 'last_number': 9, 'estimated_wait_min': 0,
    });
    expect(c.nextTicketPreview, 'B-010');
  });
}
