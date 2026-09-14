import 'dart:convert';
import 'package:crows_nest/models/weather_tag_rule.dart';

class WeatherTag {
  final int? id;
  final String name;
  final String icon;
  final String recurrenceRule; // JSON string

  WeatherTag({
    this.id,
    required this.name,
    this.icon = 'tag',
    required this.recurrenceRule,
  });

  List<WeatherTagRule> get rules {
    if (recurrenceRule.isEmpty) return [];
    try {
      final decoded = jsonDecode(recurrenceRule);
      if (decoded is List) {
        return decoded.map((e) => WeatherTagRule.fromMap(e as Map<String, dynamic>)).toList();
      } else if (decoded is Map<String, dynamic>) {
        return [WeatherTagRule.fromMap(decoded)];
      }
    } catch (_) {}
    return [];
  }

  bool matches(DateTime date) {
    final rs = rules;
    if (rs.isEmpty) return false;
    return rs.any((r) => r.matches(date));
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'icon': icon,
      'recurrenceRule': recurrenceRule,
    };
  }

  factory WeatherTag.fromMap(Map<String, dynamic> map) {
    return WeatherTag(
      id: map['id'],
      name: map['name'],
      icon: map['icon'] ?? 'tag',
      recurrenceRule: map['recurrenceRule'] ?? '{}',
    );
  }

  WeatherTag copyWith({
    int? id,
    String? name,
    String? icon,
    String? recurrenceRule,
  }) {
    return WeatherTag(
      id: id ?? this.id,
      name: name ?? this.name,
      icon: icon ?? this.icon,
      recurrenceRule: recurrenceRule ?? this.recurrenceRule,
    );
  }
}
