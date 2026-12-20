import '../models/models.dart';
import 'api_client.dart';

/// One method per API endpoint.
class QueueApi {
  static final ApiClient _c = ApiClient.instance;

  // ---- Auth
  static Future<(String, AppUser)> login(String email, String password) async {
    final r = await _c.post('auth/login', {'email': email, 'password': password});
    return (r.data['token'] as String, AppUser.fromJson(r.data['user']));
  }

  static Future<(String, AppUser)> register(String name, String email, String password) async {
    final r = await _c.post('auth/register', {'full_name': name, 'email': email, 'password': password});
    return (r.data['token'] as String, AppUser.fromJson(r.data['user']));
  }

  static Future<void> logout() => _c.post('auth/logout');

  // ---- Counters
  static Future<List<ServiceCounter>> counters({bool includeInactive = false}) async {
    final r = await _c.get('counters', query: includeInactive ? {'include_inactive': '1'} : null);
    return (r.data as List).map((e) => ServiceCounter.fromJson(e)).toList();
  }

  static Future<ServiceCounter> counter(int id) async =>
      ServiceCounter.fromJson((await _c.get('counters/$id')).data);

  static Future<ApiResult> createCounter(Map<String, dynamic> body) => _c.post('counters', body);
  static Future<ApiResult> updateCounter(int id, Map<String, dynamic> body) => _c.put('counters/$id', body);
  static Future<ApiResult> deactivateCounter(int id) => _c.delete('counters/$id');

  static Future<(QueueTicket, String)> callNext(int counterId) async {
    final r = await _c.post('counters/$counterId/call-next');
    return (QueueTicket.fromJson(r.data), r.message);
  }

  // ---- Tickets
  static Future<List<QueueTicket>> tickets({int? counterId, String? date, String? status}) async {
    final q = <String, String>{
      if (counterId != null) 'counter_id': '$counterId',
      if (date != null) 'date': date,
      if (status != null) 'status': status,
    };
    final r = await _c.get('tickets', query: q);
    return (r.data as List).map((e) => QueueTicket.fromJson(e)).toList();
  }

  static Future<QueueTicket> ticket(int id) async => QueueTicket.fromJson((await _c.get('tickets/$id')).data);

  static Future<(QueueTicket, String)> takeTicket(int counterId, String note) async {
    final r = await _c.post('tickets', {'counter_id': counterId, 'note': note});
    return (QueueTicket.fromJson(r.data), r.message);
  }

  static Future<QueueTicket> updateNote(int id, String note) async =>
      QueueTicket.fromJson((await _c.put('tickets/$id', {'note': note})).data);

  static Future<QueueTicket> cancelTicket(int id) async =>
      QueueTicket.fromJson((await _c.put('tickets/$id/cancel')).data);

  static Future<(QueueTicket, String)> setStatus(int id, String status) async {
    final r = await _c.put('tickets/$id/status', {'status': status});
    return (QueueTicket.fromJson(r.data), r.message);
  }
}
