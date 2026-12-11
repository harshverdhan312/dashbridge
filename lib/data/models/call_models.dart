enum CallState {
  ringing('ringing'),
  connecting('connecting'),
  active('active'),
  ended('ended'),
  error('error');

  const CallState(this.wireValue);
  final String wireValue;

  static CallState fromWire(String? value) {
    return CallState.values.firstWhere(
      (s) => s.wireValue == value,
      orElse: () => CallState.ended,
    );
  }

  bool get isOngoing =>
      this == CallState.ringing ||
      this == CallState.connecting ||
      this == CallState.active;
}

class IncomingCall {
  const IncomingCall({
    required this.callSessionId,
    this.callerName,
    this.phoneNumber,
    this.canAnswerRemotely = true,
    required this.receivedAtMs,
  });

  final String callSessionId;
  final String? callerName;
  final String? phoneNumber;
  final bool canAnswerRemotely;
  final int receivedAtMs;

  String get displayTitle =>
      (callerName != null && callerName!.trim().isNotEmpty)
          ? callerName!
          : (phoneNumber != null && phoneNumber!.trim().isNotEmpty)
              ? phoneNumber!
              : 'Unknown Caller';
}

class CallSession {
  const CallSession({
    required this.callSessionId,
    this.callerName,
    this.phoneNumber,
    required this.state,
    this.canAnswerRemotely = true,
    this.startedAtMs,
    this.endedAtMs,
    this.endReason,
    this.statusMessage,
  });

  final String callSessionId;
  final String? callerName;
  final String? phoneNumber;
  final CallState state;
  final bool canAnswerRemotely;
  final int? startedAtMs;
  final int? endedAtMs;
  final String? endReason;
  final String? statusMessage;

  String get displayTitle =>
      (callerName != null && callerName!.trim().isNotEmpty)
          ? callerName!
          : (phoneNumber != null && phoneNumber!.trim().isNotEmpty)
              ? phoneNumber!
              : 'Unknown Caller';

  CallSession copyWith({
    String? callerName,
    String? phoneNumber,
    CallState? state,
    bool? canAnswerRemotely,
    int? startedAtMs,
    int? endedAtMs,
    String? endReason,
    String? statusMessage,
    bool clearStatusMessage = false,
  }) {
    return CallSession(
      callSessionId: callSessionId,
      callerName: callerName ?? this.callerName,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      state: state ?? this.state,
      canAnswerRemotely: canAnswerRemotely ?? this.canAnswerRemotely,
      startedAtMs: startedAtMs ?? this.startedAtMs,
      endedAtMs: endedAtMs ?? this.endedAtMs,
      endReason: endReason ?? this.endReason,
      statusMessage: clearStatusMessage
          ? null
          : (statusMessage ?? this.statusMessage),
    );
  }
}
