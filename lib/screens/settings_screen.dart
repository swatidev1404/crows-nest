import 'device_backup.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:crows_nest/providers/calendar_provider.dart';
import 'package:crows_nest/providers/theme_provider.dart';
import 'package:crows_nest/models/weather_tag.dart';
import 'package:crows_nest/models/weather_tag_rule.dart';
import 'package:crows_nest/screens/export_import_dialog.dart';
import 'package:crows_nest/services/sound_service.dart';
import 'package:intl/intl.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({Key? key}) : super(key: key);

  void _showAddEditDialog(BuildContext context, CalendarProvider provider, {WeatherTag? tag}) {
    showDialog(
      context: context,
      builder: (context) => _WeatherTagDialog(provider: provider, tag: tag),
    );
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
      ),
      body: Consumer<CalendarProvider>(
        builder: (context, provider, child) {
          return ListView(
            padding: const EdgeInsets.all(16.0),
            children: [
              // Theme Section
              Row(
                children: [
                  Icon(Icons.palette_rounded, color: colorScheme.primary, size: 22),
                  const SizedBox(width: 8),
                  Text('Appearance & Themes', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                ],
              ),
              const SizedBox(height: 12),
              _buildThemeOptionCard(
                context: context,
                mode: AppThemeMode.oceanicDark,
                title: 'Midnight Oceanic',
                subtitle: 'Deep nautical navy with gold & cyan accents',
                icon: Icons.nights_stay_rounded,
                colors: const [Color(0xFF0A1128), Color(0xFF38B6FF), Color(0xFFF6AE2D)],
                isSelected: themeProvider.currentThemeMode == AppThemeMode.oceanicDark,
                onTap: () => themeProvider.setTheme(AppThemeMode.oceanicDark),
              ),
              const SizedBox(height: 8),
              _buildThemeOptionCard(
                context: context,
                mode: AppThemeMode.cyberTwilight,
                title: 'Cyber Horizon',
                subtitle: 'Synthwave twilight obsidian with neon purple & electric cyan',
                icon: Icons.auto_awesome_rounded,
                colors: const [Color(0xFF0F0E17), Color(0xFF8C52FF), Color(0xFF00E5FF)],
                isSelected: themeProvider.currentThemeMode == AppThemeMode.cyberTwilight,
                onTap: () => themeProvider.setTheme(AppThemeMode.cyberTwilight),
              ),
              const SizedBox(height: 8),
              _buildThemeOptionCard(
                context: context,
                mode: AppThemeMode.nordicLight,
                title: 'Nordic Sea Mist',
                subtitle: 'Crisp sea mist alabaster with marine teal & ocean slate',
                icon: Icons.wb_sunny_rounded,
                colors: const [Color(0xFFF4F7FB), Color(0xFF0D9488), Color(0xFF0284C7)],
                isSelected: themeProvider.currentThemeMode == AppThemeMode.nordicLight,
                onTap: () => themeProvider.setTheme(AppThemeMode.nordicLight),
              ),
              const SizedBox(height: 8),
              _buildThemeOptionCard(
                context: context,
                mode: AppThemeMode.crimsonCorsair,
                title: 'Crimson Corsair',
                subtitle: 'Bold obsidian with pirate crimson red & burnished gold accents',
                icon: Icons.local_fire_department_rounded,
                colors: const [Color(0xFF140D0F), Color(0xFFFF3366), Color(0xFFFFB703)],
                isSelected: themeProvider.currentThemeMode == AppThemeMode.crimsonCorsair,
                onTap: () => themeProvider.setTheme(AppThemeMode.crimsonCorsair),
              ),
              const SizedBox(height: 8),
              _buildThemeOptionCard(
                context: context,
                mode: AppThemeMode.emeraldAbyss,
                title: 'Emerald Abyss',
                subtitle: 'Deep sea abyss with bioluminescent emerald & mint neon glow',
                icon: Icons.water_drop_rounded,
                colors: const [Color(0xFF071411), Color(0xFF00F5D4), Color(0xFF70E000)],
                isSelected: themeProvider.currentThemeMode == AppThemeMode.emeraldAbyss,
                onTap: () => themeProvider.setTheme(AppThemeMode.emeraldAbyss),
              ),
              const SizedBox(height: 8),
              _buildThemeOptionCard(
                context: context,
                mode: AppThemeMode.goldenDune,
                title: 'Golden Dune',
                subtitle: 'Warm sunlit ivory with desert sand & terracotta sunset accents',
                icon: Icons.wb_twilight_rounded,
                colors: const [Color(0xFFFAF6EE), Color(0xFFD97706), Color(0xFFEA580C)],
                isSelected: themeProvider.currentThemeMode == AppThemeMode.goldenDune,
                onTap: () => themeProvider.setTheme(AppThemeMode.goldenDune),
              ),
              const SizedBox(height: 8),
              _buildThemeOptionCard(
                context: context,
                mode: AppThemeMode.autoChronometer,
                title: 'Chronometer Shift ⏱️ (Auto 2h)',
                subtitle: 'Automatically cycles through all 6 themes every 2 hours with the nautical watch',
                icon: Icons.timelapse_rounded,
                colors: const [Color(0xFF38B6FF), Color(0xFF8C52FF), Color(0xFFFF3366), Color(0xFF00F5D4), Color(0xFFD97706)],
                isSelected: themeProvider.currentThemeMode == AppThemeMode.autoChronometer,
                onTap: () => themeProvider.setTheme(AppThemeMode.autoChronometer),
              ),
              const SizedBox(height: 8),
              _buildThemeOptionCard(
                context: context,
                mode: AppThemeMode.solarCircadian,
                title: 'Solar Tides ☀️ (Custom Day Schedule)',
                subtitle: '5am-5pm (Nordic) ➔ 5pm-7pm (Golden) ➔ 7pm-12am (Midnight) ➔ 12am-2am (Cyber) ➔ 2am-3:30am (Crimson) ➔ 3:30am-5am (Emerald)',
                icon: Icons.wb_sunny_outlined,
                colors: const [Color(0xFF0D9488), Color(0xFFD97706), Color(0xFF0F1E36), Color(0xFF8C52FF), Color(0xFFFF3366), Color(0xFF00F5D4)],
                isSelected: themeProvider.currentThemeMode == AppThemeMode.solarCircadian,
                onTap: () => themeProvider.setTheme(AppThemeMode.solarCircadian),
              ),
              const SizedBox(height: 24),
              const Divider(),
              const SizedBox(height: 12),

              // Audio & Nautical Sound Effects Section
              Consumer<SoundService>(
                builder: (context, soundService, _) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.volume_up_rounded, color: colorScheme.primary, size: 22),
                          const SizedBox(width: 8),
                          Text('Audio & Sound Effects', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Card(
                        child: SwitchListTile(
                          title: const Text('Crow & Ocean Sounds 🦜🌊', style: TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: const Text('Crow caw and sea wave ambiance on app launch and interactive taps'),
                          secondary: CircleAvatar(
                            backgroundColor: colorScheme.primaryContainer,
                            child: Icon(
                              soundService.soundEnabled ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                              color: colorScheme.onPrimaryContainer,
                              size: 20,
                            ),
                          ),
                          value: soundService.soundEnabled,
                          onChanged: (val) => soundService.setSoundEnabled(val),
                        ),
                      ),
                      const SizedBox(height: 24),
                      const Divider(),
                      const SizedBox(height: 12),
                    ],
                  );
                },
              ),

              // Weather Tags Section
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(Icons.wb_cloudy_rounded, color: colorScheme.secondary, size: 22),
                      const SizedBox(width: 8),
                      Text('Weather Tags', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                    ],
                  ),
                  IconButton.filledTonal(
                    icon: const Icon(Icons.add),
                    onPressed: () => _showAddEditDialog(context, provider),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (provider.weatherTags.isEmpty)
                Card(
                  child: const Padding(
                    padding: EdgeInsets.all(20.0),
                    child: Center(
                      child: Text(
                        'No weather tags defined. Add some to chart your days!',
                        style: TextStyle(color: Colors.grey),
                      ),
                    ),
                  ),
                ),
              ...provider.weatherTags.map((tag) {
                final rule = tag.rule;
                final isAuto = rule.type != WeatherRuleType.none;
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: isAuto ? colorScheme.primaryContainer : colorScheme.surfaceContainerHighest,
                      child: Icon(_getIconData(tag.icon), color: isAuto ? colorScheme.onPrimaryContainer : colorScheme.onSurfaceVariant, size: 20),
                    ),
                    title: Row(
                      children: [
                        Expanded(child: Text(tag.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                        if (isAuto)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: colorScheme.primary.withOpacity(0.12),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: colorScheme.primary.withOpacity(0.3)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.bolt_rounded, size: 12, color: colorScheme.primary),
                                const SizedBox(width: 2),
                                Text(
                                  'Smart Rule',
                                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: colorScheme.primary),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 3.0),
                      child: Text(
                        rule.description,
                        style: TextStyle(
                          fontSize: 12,
                          color: isAuto ? colorScheme.primary : colorScheme.onSurfaceVariant,
                          fontWeight: isAuto ? FontWeight.w500 : FontWeight.normal,
                        ),
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.edit_outlined),
                          tooltip: 'Edit Rule',
                          onPressed: () => _showAddEditDialog(context, provider, tag: tag),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                          tooltip: 'Delete Tag',
                          onPressed: () => provider.deleteWeatherTag(tag.id!),
                        ),
                      ],
                    ),
                  ),
                );
              }),
              const SizedBox(height: 24),
              const Divider(),
              const SizedBox(height: 12),

              // Data & Backup Section
              Row(
                children: [
                  Icon(Icons.storage_rounded, color: colorScheme.primary, size: 22),
                  const SizedBox(width: 8),
                  Text('Backup & restore', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                ],
              ),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Back up settings, chats, schedules, tasks, history and notes before updating.',
                        style: TextStyle(fontSize: 13, height: 1.35),
                      ),
                      const SizedBox(height: 14),
                      const DeviceBackup(),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.tonalIcon(
                              onPressed: () {
                                showDialog(
                                  context: context,
                                  builder: (_) => const ExportImportDialog(),
                                );
                              },
                              icon: const Icon(Icons.import_export_rounded),
                              label: const Text('Clipboard export / import'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
            ],
          );
        },
      ),
    );
  }

  Widget _buildThemeOptionCard({
    required BuildContext context,
    required AppThemeMode mode,
    required String title,
    required String subtitle,
    required IconData icon,
    required List<Color> colors,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final colorScheme = Theme.of(context).colorScheme;

    return Card(
      elevation: isSelected ? 4 : 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isSelected ? colorScheme.primary : colorScheme.outline.withOpacity(0.4),
          width: isSelected ? 2 : 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: isSelected ? colorScheme.primary.withOpacity(0.15) : colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: isSelected ? colorScheme.primary : colorScheme.onSurfaceVariant, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                            fontSize: 15,
                          ),
                        ),
                        if (isSelected) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: colorScheme.primary,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'ACTIVE',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                color: Colors.black,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // Swatch circles
              Row(
                mainAxisSize: MainAxisSize.min,
                children: colors.map((c) {
                  return Container(
                    width: 16,
                    height: 16,
                    margin: const EdgeInsets.only(left: 3),
                    decoration: BoxDecoration(
                      color: c,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white24, width: 1),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  IconData _getIconData(String iconName) {
    switch (iconName.toLowerCase()) {
      case 'sunny':
        return Icons.wb_sunny_rounded;
      case 'cloudy':
        return Icons.wb_cloudy_rounded;
      case 'rain':
        return Icons.water_drop_rounded;
      case 'snow':
        return Icons.ac_unit_rounded;
      case 'wind':
        return Icons.air_rounded;
      case 'star':
        return Icons.star_rounded;
      default:
        return Icons.label_rounded;
    }
  }
}

class _WeatherTagDialog extends StatefulWidget {
  final CalendarProvider provider;
  final WeatherTag? tag;

  const _WeatherTagDialog({Key? key, required this.provider, this.tag}) : super(key: key);

  @override
  State<_WeatherTagDialog> createState() => _WeatherTagDialogState();
}

class _WeatherTagDialogState extends State<_WeatherTagDialog> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameController;
  late String _selectedIcon;

  // Smart Rule State
  late WeatherRuleType _ruleType;
  late MonthPeriodType _periodType;
  int _periodParamN = 3;
  int _periodStartDay = 1;
  int _periodEndDay = 7;
  List<int> _selectedMonthDays = [];
  bool _isLastDayOfMonth = false;
  List<int> _selectedWeekdays = [1, 2, 3, 4, 5];
  int _ordinal = 1;
  int _nthWeekday = 1;
  int _intervalWeeks = 2;

  final List<String> _iconOptions = [
    'tag',
    'sunny',
    'cloudy',
    'rain',
    'snow',
    'wind',
    'star',
    'attach_money',
    'home',
    'work',
    'beach_access',
    'fitness_center',
    'school',
    'local_mall',
  ];

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.tag?.name ?? '');
    _selectedIcon = _iconOptions.contains(widget.tag?.icon) ? widget.tag!.icon : 'tag';

    final initialRule = widget.tag?.rule ?? const WeatherTagRule(type: WeatherRuleType.none);
    _ruleType = initialRule.type;
    _periodType = initialRule.periodType ?? MonthPeriodType.lastWeek;
    _periodParamN = initialRule.periodParamN ?? 3;
    _periodStartDay = initialRule.periodStartDay ?? 1;
    _periodEndDay = initialRule.periodEndDay ?? 7;
    _selectedMonthDays = List<int>.from(initialRule.specificDays);
    _isLastDayOfMonth = initialRule.isLastDayOfMonth;
    _selectedWeekdays = initialRule.weekdays.isNotEmpty
        ? List<int>.from(initialRule.weekdays)
        : [1, 2, 3, 4, 5];
    _ordinal = initialRule.ordinal ?? 1;
    _nthWeekday = initialRule.nthWeekday ?? 1;
    _intervalWeeks = initialRule.intervalWeeks ?? 2;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  WeatherTagRule _buildCurrentRule() {
    switch (_ruleType) {
      case WeatherRuleType.none:
        return const WeatherTagRule(type: WeatherRuleType.none);

      case WeatherRuleType.monthPeriod:
        return WeatherTagRule(
          type: WeatherRuleType.monthPeriod,
          periodType: _periodType,
          periodParamN: _periodParamN,
          periodStartDay: _periodStartDay,
          periodEndDay: _periodEndDay,
        );

      case WeatherRuleType.monthDays:
        return WeatherTagRule(
          type: WeatherRuleType.monthDays,
          specificDays: _selectedMonthDays,
          isLastDayOfMonth: _isLastDayOfMonth,
        );

      case WeatherRuleType.weekdays:
        return WeatherTagRule(
          type: WeatherRuleType.weekdays,
          weekdays: _selectedWeekdays,
        );

      case WeatherRuleType.nthWeekday:
        return WeatherTagRule(
          type: WeatherRuleType.nthWeekday,
          ordinal: _ordinal,
          nthWeekday: _nthWeekday,
        );

      case WeatherRuleType.intervalWeeks:
        return WeatherTagRule(
          type: WeatherRuleType.intervalWeeks,
          intervalWeeks: _intervalWeeks,
          anchorDate: DateTime.now(),
          weekdays: _selectedWeekdays,
        );

      case WeatherRuleType.quarterly:
        return WeatherTagRule(
          type: WeatherRuleType.quarterly,
          specificDays: _selectedMonthDays,
        );
    }
  }

  void _submit() {
    if (_formKey.currentState!.validate()) {
      final rule = _buildCurrentRule();
      final tag = WeatherTag(
        id: widget.tag?.id,
        name: _nameController.text.trim(),
        icon: _selectedIcon,
        recurrenceRule: rule.toJson(),
      );

      if (widget.tag == null) {
        widget.provider.addWeatherTag(tag);
      } else {
        widget.provider.updateWeatherTag(tag);
      }
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final currentRule = _buildCurrentRule();
    final nextOccurrences = currentRule.getNextOccurrences(count: 5);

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
                // Tag Name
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

                // Icon Dropdown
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

                // Smart Scheduling Rule Section
                Row(
                  children: [
                    Icon(Icons.bolt_rounded, color: colorScheme.primary, size: 20),
                    const SizedBox(width: 6),
                    Text(
                      'Smart Scheduling Rule',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: colorScheme.primary),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Program when this weather tag automatically applies (e.g. Salary review in last week of month, Rent received in first week).',
                  style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 10),

                // Rule Type Dropdown
                DropdownButtonFormField<WeatherRuleType>(
                  value: _ruleType,
                  decoration: const InputDecoration(
                    labelText: 'Rule Pattern',
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: WeatherRuleType.none,
                      child: Text('Manual only (No auto-rule)'),
                    ),
                    DropdownMenuItem(
                      value: WeatherRuleType.monthPeriod,
                      child: Text('📅 Month Period (First/Last Week, Mid-Month)'),
                    ),
                    DropdownMenuItem(
                      value: WeatherRuleType.monthDays,
                      child: Text('📌 Specific Days of Month (1st, 15th, Last)'),
                    ),
                    DropdownMenuItem(
                      value: WeatherRuleType.weekdays,
                      child: Text('⚓ Weekday Pattern (Mon-Fri, Weekends)'),
                    ),
                    DropdownMenuItem(
                      value: WeatherRuleType.nthWeekday,
                      child: Text('🧭 N-th Weekday (1st Monday, Last Friday)'),
                    ),
                    DropdownMenuItem(
                      value: WeatherRuleType.intervalWeeks,
                      child: Text('🌊 Every N Weeks (Bi-weekly)'),
                    ),
                    DropdownMenuItem(
                      value: WeatherRuleType.quarterly,
                      child: Text('🏆 Quarterly (Jan, Apr, Jul, Oct)'),
                    ),
                  ],
                  onChanged: (val) => setState(() => _ruleType = val!),
                ),
                const SizedBox(height: 12),

                // Parameters based on chosen Rule Type
                if (_ruleType == WeatherRuleType.monthPeriod) ...[
                  DropdownButtonFormField<MonthPeriodType>(
                    value: _periodType,
                    decoration: const InputDecoration(
                      labelText: 'Month Window Preset',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: MonthPeriodType.lastWeek,
                        child: Text('💰 Last Week of Month (Last 7 Days)'),
                      ),
                      DropdownMenuItem(
                        value: MonthPeriodType.firstWeek,
                        child: Text('🏠 First Week of Month (Days 1–7)'),
                      ),
                      DropdownMenuItem(
                        value: MonthPeriodType.midMonth,
                        child: Text('🗓️ Mid-Month (Days 10–20)'),
                      ),
                      DropdownMenuItem(
                        value: MonthPeriodType.lastNDays,
                        child: Text('⏳ Last N Days of Month'),
                      ),
                      DropdownMenuItem(
                        value: MonthPeriodType.firstNDays,
                        child: Text('🌅 First N Days of Month'),
                      ),
                    ],
                    onChanged: (val) => setState(() => _periodType = val!),
                  ),
                  if (_periodType == MonthPeriodType.lastNDays || _periodType == MonthPeriodType.firstNDays) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const Text('Number of days (N):', style: TextStyle(fontSize: 12)),
                        const Spacer(),
                        IconButton(
                          icon: const Icon(Icons.remove_circle_outline),
                          onPressed: _periodParamN > 1 ? () => setState(() => _periodParamN--) : null,
                        ),
                        Text('$_periodParamN days', style: const TextStyle(fontWeight: FontWeight.bold)),
                        IconButton(
                          icon: const Icon(Icons.add_circle_outline),
                          onPressed: _periodParamN < 15 ? () => setState(() => _periodParamN++) : null,
                        ),
                      ],
                    ),
                  ],
                ] else if (_ruleType == WeatherRuleType.monthDays) ...[
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Matches Last Day of Month (28/30/31)', style: TextStyle(fontSize: 12)),
                    value: _isLastDayOfMonth,
                    onChanged: (val) => setState(() => _isLastDayOfMonth = val),
                  ),
                  const SizedBox(height: 6),
                  const Text('Select Specific Calendar Days:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: List.generate(31, (index) {
                      final dayNum = index + 1;
                      final isSelected = _selectedMonthDays.contains(dayNum);
                      return FilterChip(
                        visualDensity: VisualDensity.compact,
                        label: Text('$dayNum', style: const TextStyle(fontSize: 11)),
                        selected: isSelected,
                        onSelected: (selected) {
                          setState(() {
                            if (selected) {
                              _selectedMonthDays.add(dayNum);
                              _selectedMonthDays.sort();
                            } else {
                              _selectedMonthDays.remove(dayNum);
                            }
                          });
                        },
                      );
                    }),
                  ),
                ] else if (_ruleType == WeatherRuleType.weekdays) ...[
                  Row(
                    children: [
                      ActionChip(
                        label: const Text('Weekdays (M-F)', style: TextStyle(fontSize: 11)),
                        onPressed: () => setState(() => _selectedWeekdays = [1, 2, 3, 4, 5]),
                      ),
                      const SizedBox(width: 6),
                      ActionChip(
                        label: const Text('Weekends (S-S)', style: TextStyle(fontSize: 11)),
                        onPressed: () => setState(() => _selectedWeekdays = [6, 7]),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 4,
                    children: [
                      _buildWeekdayChip(1, 'Mon'),
                      _buildWeekdayChip(2, 'Tue'),
                      _buildWeekdayChip(3, 'Wed'),
                      _buildWeekdayChip(4, 'Thu'),
                      _buildWeekdayChip(5, 'Fri'),
                      _buildWeekdayChip(6, 'Sat'),
                      _buildWeekdayChip(7, 'Sun'),
                    ],
                  ),
                ] else if (_ruleType == WeatherRuleType.nthWeekday) ...[
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          value: _ordinal,
                          decoration: const InputDecoration(labelText: 'Occurrence', border: OutlineInputBorder()),
                          items: const [
                            DropdownMenuItem(value: 1, child: Text('1st')),
                            DropdownMenuItem(value: 2, child: Text('2nd')),
                            DropdownMenuItem(value: 3, child: Text('3rd')),
                            DropdownMenuItem(value: 4, child: Text('4th')),
                            DropdownMenuItem(value: -1, child: Text('Last')),
                          ],
                          onChanged: (val) => setState(() => _ordinal = val!),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          value: _nthWeekday,
                          decoration: const InputDecoration(labelText: 'Day', border: OutlineInputBorder()),
                          items: const [
                            DropdownMenuItem(value: 1, child: Text('Monday')),
                            DropdownMenuItem(value: 2, child: Text('Tuesday')),
                            DropdownMenuItem(value: 3, child: Text('Wednesday')),
                            DropdownMenuItem(value: 4, child: Text('Thursday')),
                            DropdownMenuItem(value: 5, child: Text('Friday')),
                            DropdownMenuItem(value: 6, child: Text('Saturday')),
                            DropdownMenuItem(value: 7, child: Text('Sunday')),
                          ],
                          onChanged: (val) => setState(() => _nthWeekday = val!),
                        ),
                      ),
                    ],
                  ),
                ] else if (_ruleType == WeatherRuleType.intervalWeeks) ...[
                  Row(
                    children: [
                      const Text('Interval: Every', style: TextStyle(fontSize: 12)),
                      const SizedBox(width: 8),
                      DropdownButton<int>(
                        value: _intervalWeeks,
                        items: const [
                          DropdownMenuItem(value: 1, child: Text('1 week')),
                          DropdownMenuItem(value: 2, child: Text('2 weeks (Bi-weekly)')),
                          DropdownMenuItem(value: 3, child: Text('3 weeks')),
                          DropdownMenuItem(value: 4, child: Text('4 weeks')),
                        ],
                        onChanged: (val) => setState(() => _intervalWeeks = val!),
                      ),
                    ],
                  ),
                ],

                const SizedBox(height: 14),

                // Live Forecast Preview Box
                if (_ruleType != WeatherRuleType.none) ...[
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
                          const Text('No upcoming dates found matching rule.', style: TextStyle(fontSize: 11, color: Colors.grey))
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

  Widget _buildWeekdayChip(int day, String label) {
    final isSelected = _selectedWeekdays.contains(day);
    return FilterChip(
      visualDensity: VisualDensity.compact,
      label: Text(label, style: const TextStyle(fontSize: 11)),
      selected: isSelected,
      onSelected: (selected) {
        setState(() {
          if (selected) {
            _selectedWeekdays.add(day);
            _selectedWeekdays.sort();
          } else {
            if (_selectedWeekdays.length > 1) {
              _selectedWeekdays.remove(day);
            }
          }
        });
      },
    );
  }

  IconData _getIconForOption(String opt) {
    switch (opt) {
      case 'sunny':
        return Icons.wb_sunny_rounded;
      case 'cloudy':
        return Icons.wb_cloudy_rounded;
      case 'rain':
        return Icons.water_drop_rounded;
      case 'snow':
        return Icons.ac_unit_rounded;
      case 'wind':
        return Icons.air_rounded;
      case 'star':
        return Icons.star_rounded;
      case 'attach_money':
        return Icons.attach_money_rounded;
      case 'home':
        return Icons.home_rounded;
      case 'work':
        return Icons.work_rounded;
      case 'beach_access':
        return Icons.beach_access_rounded;
      case 'fitness_center':
        return Icons.fitness_center_rounded;
      case 'school':
        return Icons.school_rounded;
      case 'local_mall':
        return Icons.local_mall_rounded;
      default:
        return Icons.label_rounded;
    }
  }
}
