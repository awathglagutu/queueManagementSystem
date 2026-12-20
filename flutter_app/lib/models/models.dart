// Data models mapped from the API's JSON responses.

int _int(dynamic v) => v is int ? v : int.tryParse('$v') ?? 0;
String? _str(dynamic v) => v?.toString();

class AppUser {
  final int id;
  final String fullName;
  final String email;
  final String role;

  AppUser({required this.id, required this.fullName, required this.email, required this.role});

  bool get isOperator => role == 'operator';

  factory AppUser.fromJson(Map<String, dynamic> j) => AppUser(
        id: _int(j['id']),
        fullName: j['full_name'] ?? '',
        email: j['email'] ?? '',
        role: j['role'] ?? 'user',
      );

  Map<String, dynamic> toJson() => {'id': id, 'full_name': fullName, 'email': email, 'role': role};
}

class ServiceCounter {
  final int id;
  final String code;
  final String name;
  final String? description;
  final int avgServiceMinutes;
  final bool isOpen;
  final bool isActive;
  final int waitingCount;
  final String? nowServing;
  final int lastNumber;
  final int estimatedWaitMin;

  ServiceCounter({
    required this.id,
    required this.code,
    required this.name,
    this.description,
    required this.avgServiceMinutes,
    required this.isOpen,
    required this.isActive,
    required this.waitingCount,
    this.nowServing,
    required this.lastNumber,
    required this.estimatedWaitMin,
  });

  factory ServiceCounter.fromJson(Map<String, dynamic> j) => ServiceCounter(
        id: _int(j['id']),
        code: j['code'] ?? '',
        name: j['name'] ?? '',
        description: _str(j['description']),
        avgServiceMinutes: _int(j['avg_service_minutes']),
        isOpen: j['is_open'] == true,
        isActive: j['is_active'] == true,
        waitingCount: _int(j['waiting_count']),
        nowServing: _str(j['now_serving']),
        lastNumber: _int(j['last_number']),
        estimatedWaitMin: _int(j['estimated_wait_min']),
      );

  String get nextTicketPreview => '$code-${(lastNumber + 1).toString().padLeft(3, '0')}';
}

class QueueTicket {
  final int id;
  final String ticketCode;
  final int queueNumber;
  final String ticketDate;
  final String status;
  final String? note;
  final int counterId;
  final String counterCode;
  final String counterName;
  final int userId;
  final String userName;
  final String userEmail;
  final String? servedBy;
  final int peopleAhead;
  final int estimatedWaitMin;
  final String createdAt;
  final String? calledAt;
  final String? completedAt;
  final String? cancelledAt;

  QueueTicket({
    required this.id,
    required this.ticketCode,
    required this.queueNumber,
    required this.ticketDate,
    required this.status,
    this.note,
    required this.counterId,
    required this.counterCode,
    required this.counterName,
    required this.userId,
    required this.userName,
    required this.userEmail,
    this.servedBy,
    required this.peopleAhead,
    required this.estimatedWaitMin,
    required this.createdAt,
    this.calledAt,
    this.completedAt,
    this.cancelledAt,
  });

  factory QueueTicket.fromJson(Map<String, dynamic> j) {
    final c = (j['counter'] as Map?)?.cast<String, dynamic>() ?? {};
    final u = (j['user'] as Map?)?.cast<String, dynamic>() ?? {};
    return QueueTicket(
      id: _int(j['id']),
      ticketCode: j['ticket_code'] ?? '',
      queueNumber: _int(j['queue_number']),
      ticketDate: j['ticket_date'] ?? '',
      status: j['status'] ?? 'waiting',
      note: _str(j['note']),
      counterId: _int(c['id']),
      counterCode: c['code'] ?? '',
      counterName: c['name'] ?? '',
      userId: _int(u['id']),
      userName: u['full_name'] ?? '',
      userEmail: u['email'] ?? '',
      servedBy: _str(j['served_by']),
      peopleAhead: _int(j['people_ahead']),
      estimatedWaitMin: _int(j['estimated_wait_min']),
      createdAt: j['created_at'] ?? '',
      calledAt: _str(j['called_at']),
      completedAt: _str(j['completed_at']),
      cancelledAt: _str(j['cancelled_at']),
    );
  }

  bool get isActive => status == 'waiting' || status == 'called' || status == 'serving';
  bool get canUserCancel => status == 'waiting' || status == 'called';
  bool get canUserEdit => status == 'waiting';
}

/// Status changes the server accepts from an operator (mirrors STATUS_TRANSITIONS in PHP).
const Map<String, List<String>> operatorTransitions = {
  'waiting': ['called', 'cancelled'],
  'called': ['serving', 'completed', 'no_show', 'waiting'],
  'serving': ['completed'],
};
