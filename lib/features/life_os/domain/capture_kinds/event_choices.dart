import 'package:equatable/equatable.dart';
import 'package:solducci/features/life_os/domain/capture/capture_dates.dart';

/// What was chosen by hand about an event. The rest is read in the text.
class EventChoices extends Equatable {
  final DateTime? day;

  /// Minutes from midnight.
  final int? time;
  final String? location;

  const EventChoices({this.day, this.time, this.location});

  EventChoices copyWith({
    DateTime? Function()? day,
    int? Function()? time,
    String? Function()? location,
  }) =>
      EventChoices(
        day: day == null ? this.day : day(),
        time: time == null ? this.time : time(),
        location: location == null ? this.location : location(),
      );

  Map<String, dynamic> toJson() => {
        'day': day == null ? null : CaptureDates.format(day!),
        'time': time,
        'location': location,
      };

  factory EventChoices.fromJson(Map<String, dynamic> json) {
    final day = json['day'] as String?;
    return EventChoices(
      day: day == null ? null : DateTime.parse(day),
      time: json['time'] as int?,
      location: json['location'] as String?,
    );
  }

  @override
  List<Object?> get props => [day, time, location];
}
