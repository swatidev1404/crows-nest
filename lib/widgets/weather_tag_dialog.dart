import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:crows_nest/models/weather_tag.dart';
import 'package:crows_nest/models/weather_tag_rule.dart';
import 'package:crows_nest/providers/calendar_provider.dart';

class WeatherTagDialog extends StatefulWidget {
  final CalendarProvider provider;
  final WeatherTag? tag;

  const WeatherTagDialog({Key? key, required this.provider, this.tag}) : super(key: key);

  @override
  State<WeatherTagDialog> createState() => _WeatherTagDialogState();
}

class _WeatherTagDialogState extends State<WeatherTagDialog> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameController;
  late String _selectedIcon;

  List<WeatherTagRule> _rules = [];

  final List<String> _iconOptions = [
    'tag', 'sunny', 'cloudy', 'rain', 'snow', 'wind', 'star',
    'attach_money', 'home', 'work', 'beach_access', 'fitness_center', 'school', 'local_mall'
  ];

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.tag?.name ?? '');
    _selectedIcon = _iconOptions.contains(widget.tag?.icon) ? widget.tag!.icon : 'tag';

    if (widget.tag != null) {
      _rules = List.from(widget.tag!.rules);
    }
    if (_rules.isEmpty) {
      _rules = [const WeatherTagRule(type: WeatherRuleType.none)];
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState!.validate()) {
      var finalRules = _rules.where((r) => r.type != WeatherRuleType.none).toList();
      if (finalRules.isEmpty) {
        finalRules = [const WeatherTagRule(type: WeatherRuleType.none)];
      }

      final tag = WeatherTag(
        id: widget.tag?.id,
        name: _nameController.text.trim(),
        icon: _selectedIcon,
        recurrenceRule: '[\n' + finalRules.map((r) => r.toJson()).join(',\n') + '\n]',
      );

      if (widget.tag == null) {
        widget.provider.addWeatherTag(tag);
      } else {
        widget.provider.updateWeatherTag(tag);
      }
      Navigator.of(context).pop();
    }
  }

  IconData _getIconForOption(String opt) {
    switch (opt) {
      case 'sunny': return Icons.wb_sunny_rounded;
      case 'cloudy': return Icons.wb_cloudy_rounded;
      case 'rain': return Icons.water_drop_rounded;
      case 'snow': return Icons.ac_unit_rounded;
      case 'wind': return Icons.air_rounded;
      case 'star': return Icons.star_rounded;
      case 'attach_money': return Icons.attach_money_rounded;
      case 'home': return Icons.home_rounded;
      case 'work': return Icons.work_rounded;
      case 'beach_access': return Icons.beach_access_rounded;
      case 'fitness_center': return Icons.fitness_center_rounded;
      case 'school': return Icons.school_rounded;
      case 'local_mall': return Icons.local_mall_rounded;
      default: return Icons.label_rounded;
    }
  }

  Widget _buildRuleBlock(int index, WeatherTagRule rule, ColorScheme colorScheme) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withOpacity(0.3),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colorScheme.outline.withOpacity(0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.rule_rounded, size: 16),
              const SizedBox(width: 6),
              Text('Condition ${index + 1}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              const Spacer(),
              if (_rules.length > 1)
                InkWell(
                  onTap: () {
                    setState(() => _rules.removeAt(index));
                  },
                  child: const Icon(Icons.close, size: 18, color: Colors.red),
                )
            ],
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<WeatherRuleType>(
            value: rule.type,
            decoration: const InputDecoration(
              labelText: 'Rule Pattern',
              border: OutlineInputBorder(),
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
            items: const [
              DropdownMenuItem(value: WeatherRuleType.none, child: Text('Manual only (No auto-rule)')),
              DropdownMenuItem(value: WeatherRuleType.monthPeriod, child: Text('📅 Month Period')),
              DropdownMenuItem(value: WeatherRuleType.monthDays, child: Text('📌 Specific Days of Month')),
              DropdownMenuItem(value: WeatherRuleType.weekdays, child: Text('⚓ Weekday Pattern')),
              DropdownMenuItem(value: WeatherRuleType.nthWeekday, child: Text('🧭 N-th Weekday')),
              DropdownMenuItem(value: WeatherRuleType.intervalWeeks, child: Text('🌊 Every N Weeks')),
              DropdownMenuItem(value: WeatherRuleType.quarterly, child: Text('🏆 Quarterly')),
              DropdownMenuItem(value: WeatherRuleType.specificDates, child: Text('🎯 Exact Dates (Holidays)')),
              DropdownMenuItem(value: WeatherRuleType.dateRange, child: Text('🗓️ Date Range (Summer Off)')),
            ],
            onChanged: (val) {
              setState(() {
                _rules[index] = rule.copyWith(type: val);
              });
            },
          ),
          const SizedBox(height: 12),
          _buildRuleParameters(index, rule, colorScheme),
        ],
      ),
    );
  }

  Widget _buildRuleParameters(int index, WeatherTagRule rule, ColorScheme colorScheme) {
    if (rule.type == WeatherRuleType.monthPeriod) {
      return Column(
        children: [
          DropdownButtonFormField<MonthPeriodType>(
            value: rule.periodType ?? MonthPeriodType.lastWeek,
            decoration: const InputDecoration(labelText: 'Month Window Preset', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: MonthPeriodType.lastWeek, child: Text('Last Week of Month')),
              DropdownMenuItem(value: MonthPeriodType.firstWeek, child: Text('First Week of Month')),
              DropdownMenuItem(value: MonthPeriodType.midMonth, child: Text('Mid-Month (Days 10–20)')),
              DropdownMenuItem(value: MonthPeriodType.lastNDays, child: Text('Last N Days of Month')),
              DropdownMenuItem(value: MonthPeriodType.firstNDays, child: Text('First N Days of Month')),
            ],
            onChanged: (val) => setState(() => _rules[index] = rule.copyWith(periodType: val)),
          ),
          if (rule.periodType == MonthPeriodType.lastNDays || rule.periodType == MonthPeriodType.firstNDays) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Text('Number of days (N):', style: TextStyle(fontSize: 12)),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: (rule.periodParamN ?? 3) > 1 
                      ? () => setState(() => _rules[index] = rule.copyWith(periodParamN: (rule.periodParamN ?? 3) - 1)) : null,
                ),
                Text('${rule.periodParamN ?? 3} days', style: const TextStyle(fontWeight: FontWeight.bold)),
                IconButton(
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: (rule.periodParamN ?? 3) < 15 
                      ? () => setState(() => _rules[index] = rule.copyWith(periodParamN: (rule.periodParamN ?? 3) + 1)) : null,
                ),
              ],
            ),
          ],
        ],
      );
    } else if (rule.type == WeatherRuleType.monthDays) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextFormField(
            initialValue: rule.specificDays.join(', '),
            decoration: const InputDecoration(
              labelText: 'Days (comma separated)',
              hintText: 'e.g. 1, 15, -1, -2',
              helperText: 'Use negatives for end of month (e.g. -1 is last day)',
              border: OutlineInputBorder(),
            ),
            onChanged: (val) {
              final parsed = val.split(',').map((s) => int.tryParse(s.trim())).where((n) => n != null).cast<int>().toList();
              setState(() => _rules[index] = rule.copyWith(specificDays: parsed));
            },
          ),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text('Matches Last Day of Month', style: TextStyle(fontSize: 12)),
            value: rule.isLastDayOfMonth,
            onChanged: (val) => setState(() => _rules[index] = rule.copyWith(isLastDayOfMonth: val)),
          ),
        ],
      );
    } else if (rule.type == WeatherRuleType.weekdays) {
      final w = List<int>.from(rule.weekdays);
      if (w.isEmpty) w.addAll([1,2,3,4,5]);
      return Wrap(
        spacing: 4,
        children: List.generate(7, (i) {
          final day = i + 1;
          final names = ['Mon','Tue','Wed','Thu','Fri','Sat','Sun'];
          return FilterChip(
            label: Text(names[i]),
            selected: w.contains(day),
            onSelected: (val) {
              setState(() {
                if (val) w.add(day);
                else w.remove(day);
                _rules[index] = rule.copyWith(weekdays: w);
              });
            },
          );
        }),
      );
    } else if (rule.type == WeatherRuleType.dateRange) {
      return Column(
        children: [
          ListTile(
            title: const Text('Start Date'),
            subtitle: Text(rule.dateRangeStart != null ? DateFormat('MMM d, yyyy').format(rule.dateRangeStart!) : 'Not set'),
            trailing: const Icon(Icons.calendar_today),
            onTap: () async {
              final d = await showDatePicker(context: context, initialDate: rule.dateRangeStart ?? DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime(2100));
              if (d != null) setState(() => _rules[index] = rule.copyWith(dateRangeStart: d));
            },
          ),
          ListTile(
            title: const Text('End Date'),
            subtitle: Text(rule.dateRangeEnd != null ? DateFormat('MMM d, yyyy').format(rule.dateRangeEnd!) : 'Not set'),
            trailing: const Icon(Icons.calendar_today),
            onTap: () async {
              final d = await showDatePicker(context: context, initialDate: rule.dateRangeEnd ?? DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime(2100));
              if (d != null) setState(() => _rules[index] = rule.copyWith(dateRangeEnd: d));
            },
          ),
        ],
      );
    } else if (rule.type == WeatherRuleType.specificDates) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ElevatedButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Add Date'),
            onPressed: () async {
              final d = await showDatePicker(context: context, initialDate: DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime(2100));
              if (d != null) {
                final ex = List<DateTime>.from(rule.exactDates)..add(d);
                setState(() => _rules[index] = rule.copyWith(exactDates: ex));
              }
            },
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            children: rule.exactDates.map((d) {
              return Chip(
                label: Text(DateFormat('MMM d, yyyy').format(d)),
                onDeleted: () {
                  final ex = List<DateTime>.from(rule.exactDates)..remove(d);
                  setState(() => _rules[index] = rule.copyWith(exactDates: ex));
                },
              );
            }).toList(),
          )
        ],
      );
    }
    return const SizedBox();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    final Set<DateTime> agg = {};
    for (var rule in _rules) {
      agg.addAll(rule.getNextOccurrences(count: 5));
    }
    final sortedOccurrences = agg.toList()..sort();
    final nextOccurrences = sortedOccurrences.take(5).toList();

    return AlertDialog(
      title: Text(widget.tag == null ? 'Add Smart Weather Tag' : 'Edit Smart Weather Tag'),
      content: SizedBox(
        width: MediaQuery.of(context).size.width * 0.9,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _nameController,
                  decoration: const InputDecoration(
                    labelText: 'Tag Name',
                    hintText: 'e.g. Salary Week, Rent Due, Weekend',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.label_rounded),
                  ),
                  validator: (val) => val == null || val.isEmpty ? 'Required' : null,
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  value: _selectedIcon,
                  decoration: const InputDecoration(
                    labelText: 'Tag Icon',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.palette_outlined),
                  ),
                  items: _iconOptions.map((iconStr) {
                    return DropdownMenuItem(
                      value: iconStr,
                      child: Row(
                        children: [
                          Icon(_getIconForOption(iconStr), size: 18, color: colorScheme.primary),
                          const SizedBox(width: 8),
                          Text(iconStr),
                        ],
                      ),
                    );
                  }).toList(),
                  onChanged: (val) => setState(() => _selectedIcon = val!),
                ),
                const SizedBox(height: 18),
                const Divider(),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(Icons.bolt_rounded, color: colorScheme.primary, size: 20),
                    const SizedBox(width: 6),
                    Text(
                      'Conditions (Match ANY)',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: colorScheme.primary),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                for (int i = 0; i < _rules.length; i++)
                  _buildRuleBlock(i, _rules[i], colorScheme),
                OutlinedButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('Add Another Condition'),
                  onPressed: () {
                    setState(() {
                      _rules.add(const WeatherTagRule(type: WeatherRuleType.monthPeriod));
                    });
                  },
                ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest.withOpacity(0.4),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: colorScheme.outline.withOpacity(0.15)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.auto_awesome_rounded, size: 13, color: colorScheme.primary),
                          const SizedBox(width: 4),
                          Text(
                            'Next 5 Forecast Occurrences:',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: colorScheme.primary),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      if (nextOccurrences.isEmpty)
                        const Text('No upcoming dates found matching rules.', style: TextStyle(fontSize: 11, color: Colors.grey))
                      else
                        Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: nextOccurrences.map((d) {
                            return Chip(
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              label: Text(DateFormat('EEE, MMM d').format(d), style: const TextStyle(fontSize: 10)),
                            );
                          }).toList(),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        ElevatedButton.icon(
          icon: const Icon(Icons.check, size: 16),
          label: const Text('Save Smart Tag'),
          onPressed: _submit,
        ),
      ],
    );
  }
}
