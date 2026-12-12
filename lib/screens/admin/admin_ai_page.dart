import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../services/admin/admin_service.dart';
import '../../utils/common/cairo_time.dart';
import '../../utils/faculties/faculty_catalog.dart';
import '../../widgets/admin/admin_ui.dart';
import 'admin_moderation_pages.dart' show AdminTrendPanel, adminLastDays;

//===================================================
// NUBi: usage analytics and settings
//
// NUBi writes one nubiUsage record per AI request (feature,
// model, real tokens from Groq, estimated cost, faculty,
// Cairo day) and keeps monthly totals in nubiSpend/{month}.
// Settings live in platformConfig/nubiAi and are read by
// NUBi on the server. API keys are never here: they stay a
// server secret.
//===================================================

class AdminAiPage extends StatelessWidget {
  const AdminAiPage({super.key, required this.access});

  final AdminAccess access;

  @override
  Widget build(BuildContext context) {
    if (!access.canAny(<String>['ai.analytics', 'ai.configure'])) {
      return const AdminMessage(icon: Icons.lock_rounded, title: AdminService.notAuthorized);
    }
    final CollectionReference<Map<String, dynamic>> usage = FirebaseFirestore.instance.collection('nubiUsage');
    Future<int?> feature(String f) => AdminService.count(usage.where('feature', isEqualTo: f));
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
      children: <Widget>[
        const AdminPanel(
          title: 'NUBi',
          child: Text(
            'Every NUBi request is counted with the real tokens Groq reports: questions, lecture outlines and picture descriptions. Tap a number to see its records.',
          ),
        ),
        if (access.can('ai.analytics')) ...<Widget>[
          AdminGroup(
            title: 'Usage',
            children: <Widget>[
              AdminKpiCard(label: 'AI requests (all)', icon: Icons.auto_awesome_rounded, color: AdminColors.violet, load: () => AdminService.count(usage), records: usage,),
              AdminKpiCard(label: 'Study sessions (tutor)', icon: Icons.school_rounded, load: () => feature('tutor'), records: usage.where('feature', isEqualTo: 'tutor')),
              AdminKpiCard(label: 'Pictures described', icon: Icons.image_search_rounded, load: () => feature('vision'), records: usage.where('feature', isEqualTo: 'vision')),
              AdminKpiCard(label: 'Files processed', icon: Icons.upload_file_rounded, load: () => feature('import'), records: usage.where('feature', isEqualTo: 'import')),
            ],
          ),
          AdminGroup(
            title: 'Tokens',
            children: <Widget>[
              AdminKpiCard(label: 'Input tokens', icon: Icons.input_rounded, load: () => AdminService.total(usage, 'inputTokens'), records: usage,),
              AdminKpiCard(label: 'Output tokens', icon: Icons.output_rounded, load: () => AdminService.total(usage, 'outputTokens'), records: usage,),
              AdminKpiCard(label: 'Total tokens', icon: Icons.data_usage_rounded, color: AdminColors.violet, load: () => AdminService.total(usage, 'totalTokens'), records: usage,),
              AdminKpiCard(
                label: 'Tokens today',
                icon: Icons.today_rounded,
                load: () => AdminService.total(usage.where('day', isEqualTo: CairoTime.dayKey(DateTime.now())), 'totalTokens'), records: usage.where('day', isEqualTo: CairoTime.dayKey(DateTime.now())),
              ),
            ],
          ),
          AdminTrendPanel(
            title: 'AI requests',
            color: AdminColors.violet,
            load: (int days) => adminLastDays(
              days,
              (DateTime start, DateTime end) => AdminService.count(usage.where('day', isEqualTo: CairoTime.dayKey(start))),
            ),
          ),
          AdminTrendPanel(
            title: 'Requests by faculty',
            color: AdminColors.amber,
            ranged: false,
            load: (int _) async {
              final List<AdminChartPoint> points = await Future.wait(<Future<AdminChartPoint>>[
                for (final NubifyFaculty f in NubifyFacultyCatalog.all)
                  AdminService.count(usage.where('faculty', isEqualTo: f.name)).then(
                    (int? n) => AdminChartPoint(f.name.replaceFirst('Faculty of ', '').split(' ').first, (n ?? 0).toDouble()),
                  ),
              ]);
              return points.where((AdminChartPoint p) => p.value > 0).toList();
            },
          ),
          _SpendPanel(access: access),
          _RecentRequests(showNames: access.can('ai.individual')),
          if (access.can('ai.individual')) const _StudentUsage(),
        ],
        if (access.can('ai.configure')) const _AiSettings(),
      ],
    );
  }
}

/// One student's NUBi usage (ai.individual only).
class _StudentUsage extends StatefulWidget {
  const _StudentUsage();

  @override
  State<_StudentUsage> createState() => _StudentUsageState();
}

class _StudentUsageState extends State<_StudentUsage> {
  final TextEditingController _username = TextEditingController();
  Future<List<num?>>? _result;
  String _name = '';

  @override
  void dispose() {
    _username.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    final String q = _username.text.trim();
    if (q.isEmpty) return;
    // By username or full name (the closest match).
    final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs = await AdminService.searchUsers(q, limit: 5);
    if (!mounted) return;
    final ({List<QueryDocumentSnapshot<Map<String, dynamic>>> docs}) found = (docs: docs);
    if (found.docs.isEmpty) {
      adminSnack(context, 'No account with that name or username.');
      return;
    }
    final Query<Map<String, dynamic>> mine =
        FirebaseFirestore.instance.collection('nubiUsage').where('uid', isEqualTo: found.docs.first.id);
    setState(() {
      _name = (found.docs.first.data()['fullName'] ?? q).toString();
      _result = Future.wait(<Future<num?>>[
        AdminService.count(mine),
        AdminService.count(mine.where('feature', isEqualTo: 'tutor')),
        AdminService.total(mine, 'totalTokens'),
      ]);
    });
  }

  @override
  Widget build(BuildContext context) {
    return AdminPanel(
      title: 'One student',
      subtitle: 'Individual usage. Viewing it is recorded only in your session; do not share it.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          TextField(
            controller: _username,
            onSubmitted: (_) => _find(),
            decoration: InputDecoration(
              hintText: context.tr('Search by name or @username'),
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: IconButton(icon: const Icon(Icons.arrow_forward_rounded), onPressed: _find),
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
          if (_result != null)
            FutureBuilder<List<num?>>(
              future: _result,
              builder: (BuildContext context, AsyncSnapshot<List<num?>> snap) {
                if (!snap.hasData) return const Padding(padding: EdgeInsets.all(12), child: AdminSkeleton(height: 14));
                final List<num?> v = snap.data!;
                return Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    '$_name: ${adminNumber(v[0])} ${context.tr('requests')} · ${adminNumber(v[1])} ${context.tr('study sessions')} · ${adminNumber(v[2])} ${context.tr('tokens')}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

/// This month's NUBi spending (nubiSpend/{month}), kept
/// up to date by NUBi on the server after every request.
class _SpendPanel extends StatelessWidget {
  const _SpendPanel({required this.access});

  final AdminAccess access;

  static String _usd(num? value) {
    final double v = (value ?? 0).toDouble();
    return v < 1 ? '\$${v.toStringAsFixed(4)}' : '\$${v.toStringAsFixed(2)}';
  }

  @override
  Widget build(BuildContext context) {
    final String today = CairoTime.dayKey(DateTime.now());
    final String month = today.substring(0, 7);
    final DocumentReference<Map<String, dynamic>> spendRef =
        FirebaseFirestore.instance.collection('nubiSpend').doc(month);
    final DocumentReference<Map<String, dynamic>> configRef =
        FirebaseFirestore.instance.collection('platformConfig').doc('nubiAi');

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: configRef.snapshots(),
      builder: (BuildContext context, AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> configSnap) {
        final double budget = ((configSnap.data?.data() ?? <String, dynamic>{})['monthlyBudgetUsd'] as num?)?.toDouble() ?? 0;
        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: spendRef.snapshots(),
          builder: (BuildContext context, AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> snap) {
            if (snap.hasError) {
              return const AdminPanel(title: 'Spending this month', child: Text('Could not load spending.'));
            }
            if (!snap.hasData) {
              return const AdminPanel(title: 'Spending this month', child: AdminSkeleton(height: 60));
            }
            final Map<String, dynamic> d = snap.data!.data() ?? <String, dynamic>{};
            final double cost = (d['costUsd'] as num?)?.toDouble() ?? 0;
            final Map<String, dynamic> days = (d['days'] as Map<String, dynamic>?) ?? <String, dynamic>{};
            final Map<String, dynamic> todayData = (days[today] as Map<String, dynamic>?) ?? <String, dynamic>{};
            List<MapEntry<String, dynamic>> sorted(String key) {
              final Map<String, dynamic> m = (d[key] as Map<String, dynamic>?) ?? <String, dynamic>{};
              return m.entries.toList()
                ..sort((MapEntry<String, dynamic> a, MapEntry<String, dynamic> b) =>
                    ((b.value as Map)['costUsd'] as num? ?? 0).compareTo((a.value as Map)['costUsd'] as num? ?? 0));
            }

            Widget row(String label, String value, {Color? color}) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: <Widget>[
                      Expanded(child: Text(label)),
                      Text(value, style: TextStyle(fontWeight: FontWeight.w700, color: color)),
                    ],
                  ),
                );

            final double share = budget > 0 ? cost / budget : 0;
            return AdminPanel(
              title: 'Spending this month',
              subtitle: 'Estimated from the token counts Groq reports and the prices in the settings. '
                  'Your Groq bill is the final number.',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  row('Cost so far ($month)', _usd(cost), color: AdminColors.violet),
                  if (budget > 0) ...<Widget>[
                    row('Monthly budget', '${_usd(budget)} · ${(share * 100).toStringAsFixed(0)}% used',
                        color: share >= 1 ? AdminColors.red : share >= 0.8 ? AdminColors.amber : AdminColors.green),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: LinearProgressIndicator(
                        value: share.clamp(0, 1).toDouble(),
                        color: share >= 1 ? AdminColors.red : share >= 0.8 ? AdminColors.amber : AdminColors.green,
                      ),
                    ),
                  ],
                  row('Today', '${_usd(todayData['costUsd'] as num?)} · ${adminNumber(todayData['requests'] as num?)} requests'),
                  row('Requests', adminNumber(d['requests'] as num?)),
                  row('Input tokens', adminNumber(d['inputTokens'] as num?)),
                  row('Output tokens (incl. thinking)', adminNumber(d['outputTokens'] as num?)),
                  row('Thinking tokens', adminNumber(d['reasoningTokens'] as num?)),
                  row('Fallback model used', adminNumber(d['fallbackRequests'] as num?)),
                  row('Failed requests', adminNumber(d['errors'] as num?)),
                  if (((d['unpricedRequests'] as num?) ?? 0) > 0)
                    row('Requests with no price set', adminNumber(d['unpricedRequests'] as num?), color: AdminColors.amber),
                  const Divider(height: 22),
                  const Text('By feature', style: TextStyle(fontWeight: FontWeight.w800)),
                  for (final MapEntry<String, dynamic> f in sorted('features'))
                    row(f.key, '${_usd((f.value as Map)['costUsd'] as num?)} · ${adminNumber((f.value as Map)['requests'] as num?)}'),
                  const Divider(height: 22),
                  const Text('By model', style: TextStyle(fontWeight: FontWeight.w800)),
                  for (final MapEntry<String, dynamic> m in sorted('models'))
                    row(m.key, '${_usd((m.value as Map)['costUsd'] as num?)} · ${adminNumber((m.value as Map)['requests'] as num?)}'),
                  if (access.can('ai.individual')) ...<Widget>[
                    const Divider(height: 22),
                    const Text('Students who used the most', style: TextStyle(fontWeight: FontWeight.w800)),
                    _TopStudents(month: month),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _TopStudents extends StatelessWidget {
  const _TopStudents({required this.month});

  final String month;

  Future<List<({String name, num cost, num requests})>> _load() async {
    final QuerySnapshot<Map<String, dynamic>> top = await FirebaseFirestore.instance
        .collection('nubiSpend')
        .doc(month)
        .collection('students')
        .orderBy('costUsd', descending: true)
        .limit(10)
        .get();
    return Future.wait(top.docs.map((QueryDocumentSnapshot<Map<String, dynamic>> doc) async {
      final DocumentSnapshot<Map<String, dynamic>> user =
          await FirebaseFirestore.instance.collection('users').doc(doc.id).get();
      return (
        name: (user.data()?['fullName'] ?? doc.id).toString(),
        cost: (doc.data()['costUsd'] as num?) ?? 0,
        requests: (doc.data()['requests'] as num?) ?? 0,
      );
    }));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<({String name, num cost, num requests})>>(
      future: _load(),
      builder: (BuildContext context, AsyncSnapshot<List<({String name, num cost, num requests})>> snap) {
        if (snap.hasError) return const Text('Could not load.');
        if (!snap.hasData) return const AdminSkeleton(height: 30);
        if (snap.data!.isEmpty) return const Text('No requests yet this month.');
        return Column(
          children: <Widget>[
            for (final ({String name, num cost, num requests}) s in snap.data!)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: <Widget>[
                    Expanded(child: Text(s.name, overflow: TextOverflow.ellipsis)),
                    Text('${_SpendPanel._usd(s.cost)} · ${adminNumber(s.requests)}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _AiSettings extends StatefulWidget {
  const _AiSettings();

  @override
  State<_AiSettings> createState() => _AiSettingsState();
}

class _AiSettingsState extends State<_AiSettings> {
  static const Map<String, String> _features = <String, String>{
    'tutor': 'Tutor (questions and answers)',
    'import': 'Lesson outlines for uploaded files',
    'vision': 'Describe picture (picture model)',
  };

  static const Map<String, String> _policies = <String, String>{
    'warn': 'Only alert me',
    'limit': 'Lower each student\'s daily limit',
    'essential': 'Keep questions, pause picture reading',
  };

  final TextEditingController _model = TextEditingController();
  final TextEditingController _fallback = TextEditingController();
  final TextEditingController _vision = TextEditingController();
  final TextEditingController _global = TextEditingController();
  final TextEditingController _maxTokens = TextEditingController();
  final TextEditingController _budget = TextEditingController();
  final TextEditingController _budgetDaily = TextEditingController();
  final TextEditingController _prices = TextEditingController();
  final Map<String, bool> _on = <String, bool>{for (final String f in _features.keys) f: true};
  // Daily NUBi requests per student, and new lecture files
  // and photos per student per day.
  static const List<int> _requestOptions = <int>[10, 20, 30, 40, 50];
  static const List<int> _uploadOptions = <int>[1, 2, 3, 5, 10];
  int _perStudent = 30;
  int _files = 3;
  int _photos = 3;
  String _policy = 'warn';
  bool _fallbackForWeak = true;
  bool _loaded = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    FirebaseFirestore.instance.collection('platformConfig').doc('nubiAi').get().then((DocumentSnapshot<Map<String, dynamic>> doc) {
      final Map<String, dynamic> d = doc.data() ?? <String, dynamic>{};
      if (!mounted) return;
      setState(() {
        final String model = (d['model'] ?? '').toString();
        _model.text = model.isEmpty || model.startsWith('gemini') ? 'openai/gpt-oss-20b' : model;
        _fallback.text = (d['fallbackModel'] ?? '').toString();
        _vision.text = d.containsKey('visionModel') ? (d['visionModel'] ?? '').toString() : 'qwen/qwen3.6-27b';
        _perStudent = (d['perStudentDailyLimit'] as num?)?.toInt() ?? 30;
        _files = (d['dailyFileUploads'] as num?)?.toInt() ?? 3;
        _photos = (d['dailyPhotoUploads'] as num?)?.toInt() ?? 3;
        _global.text = '${d['globalDailyLimit'] ?? 2000}';
        _maxTokens.text = '${d['maxOutputTokens'] ?? 2500}';
        _budget.text = '${d['monthlyBudgetUsd'] ?? 0}';
        _budgetDaily.text = '${d['budgetDailyLimit'] ?? 5}';
        _prices.text = ((d['prices'] as List?) ?? <dynamic>[])
            .whereType<Map>()
            .map((Map p) => '${p['model']} = ${p['input']}, ${p['output']}')
            .join('\n');
        _policy = _policies.containsKey(d['budgetPolicy']) ? d['budgetPolicy'] as String : 'warn';
        _fallbackForWeak = d['fallbackOnLowSupport'] != false;
        final Map<String, dynamic> features = (d['features'] as Map<String, dynamic>?) ?? <String, dynamic>{};
        for (final String f in _features.keys) {
          _on[f] = features[f] != false;
        }
        _loaded = true;
      });
    }).catchError((Object _) {
      if (mounted) setState(() => _loaded = true);
    });
  }

  @override
  void dispose() {
    for (final TextEditingController c in <TextEditingController>[
      _model, _fallback, _vision, _global, _maxTokens, _budget, _budgetDaily, _prices,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  // "model = input, output" per line (US dollars per 1M tokens).
  List<Map<String, dynamic>> _readPrices() {
    final List<Map<String, dynamic>> out = <Map<String, dynamic>>[];
    for (final String line in _prices.text.split('\n')) {
      final List<String> sides = line.split('=');
      if (sides.length != 2) continue;
      final List<String> numbers = sides[1].split(',');
      if (numbers.length != 2) continue;
      final double? input = double.tryParse(numbers[0].trim());
      final double? output = double.tryParse(numbers[1].trim());
      if (input == null || output == null) continue;
      out.add(<String, dynamic>{'model': sides[0].trim(), 'input': input, 'output': output});
    }
    return out;
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await AdminService().run('saveAiConfig', <String, dynamic>{
        'config': <String, dynamic>{
          'provider': 'groq',
          'model': _model.text.trim(),
          'fallbackModel': _fallback.text.trim(),
          'visionModel': _vision.text.trim(),
          'fallbackOnLowSupport': _fallbackForWeak,
          'perStudentDailyLimit': _perStudent,
          'dailyFileUploads': _files,
          'dailyPhotoUploads': _photos,
          'globalDailyLimit': int.tryParse(_global.text.trim()) ?? 2000,
          'maxOutputTokens': int.tryParse(_maxTokens.text.trim()) ?? 2500,
          'monthlyBudgetUsd': double.tryParse(_budget.text.trim()) ?? 0,
          'budgetPolicy': _policy,
          'budgetDailyLimit': int.tryParse(_budgetDaily.text.trim()) ?? 5,
          'prices': _readPrices(),
          'features': _on,
        },
      });
      if (mounted) adminSnack(context, 'NUBi settings saved.');
    } catch (error) {
      if (mounted) adminSnack(context, adminError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(TextEditingController c, String label, {bool number = false, String? hint, int lines = 1}) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      controller: c,
      minLines: lines,
      maxLines: lines,
      keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
      decoration: InputDecoration(
        labelText: context.tr(label),
        helperText: hint,
        helperMaxLines: 3,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
    ),
  );

  Widget _choice(String label, String value, Map<String, String> options, ValueChanged<String> onChanged) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), isDense: true),
      items: <DropdownMenuItem<String>>[
        for (final MapEntry<String, String> o in options.entries)
          DropdownMenuItem<String>(value: o.key, child: Text(o.value, overflow: TextOverflow.ellipsis)),
      ],
      onChanged: (String? v) {
        if (v != null) setState(() => onChanged(v));
      },
    ),
  );

  // A dropdown of numbers. A saved value that is not one of
  // the choices (set before) is still shown.
  Widget _numbers(String label, int value, List<int> options, String Function(int) text, ValueChanged<int> onChanged) {
    final List<int> all = <int>{...options, value}.toList()..sort();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DropdownButtonFormField<int>(
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), isDense: true),
        items: <DropdownMenuItem<int>>[
          for (final int n in all) DropdownMenuItem<int>(value: n, child: Text(text(n))),
        ],
        onChanged: (int? v) {
          if (v != null) setState(() => onChanged(v));
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AdminPanel(
      title: 'NUBi settings',
      subtitle: 'Read by NUBi on the server within a minute. The Groq key is not here and never leaves the server.',
      child: !_loaded
          ? const AdminSkeletonList(rows: 3, avatar: false)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _field(_model, 'AI model', hint: 'Groq model name, e.g. openai/gpt-oss-20b'),
                _field(_fallback, 'Fallback model (used if the main one fails)',
                    hint: 'Optional, e.g. openai/gpt-oss-120b. Also used for answers that could not be matched to the lecture.'),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: _fallbackForWeak,
                  onChanged: (bool v) => setState(() => _fallbackForWeak = v),
                  title: const Text('Use the fallback model for answers that do not match the lecture'),
                ),
                _field(_vision, 'Picture model (empty = off)', hint: 'Reads photos only when a student taps Describe picture, e.g. qwen/qwen3.6-27b'),
                _numbers('NUBi requests per student per day', _perStudent, _requestOptions,
                    (int n) => '$n requests a day', (int v) => _perStudent = v),
                _numbers('New lecture files per student per day', _files, _uploadOptions,
                    (int n) => n == 1 ? '1 file a day' : '$n files a day', (int v) => _files = v),
                _numbers('New photos per student per day', _photos, _uploadOptions,
                    (int n) => n == 1 ? '1 photo a day' : '$n photos a day', (int v) => _photos = v),
                _field(_global, 'Requests for everyone per day', number: true),
                _field(_maxTokens, 'Most output tokens per answer', number: true),
                const Divider(height: 26),
                _field(_budget, 'Monthly budget in US dollars (0 = no budget)', number: true,
                    hint: 'Alerts at 50%, 80% and 100% go to the Super Admin.'),
                _choice('When the budget is used up', _policy, _policies, (String v) => _policy = v),
                if (_policy == 'limit')
                  _field(_budgetDaily, 'Daily limit per student after the budget', number: true),
                _field(_prices, 'Prices (US\$ per 1 million tokens)', lines: 3,
                    hint: 'One model per line: model = input, output. Example: openai/gpt-oss-120b = 0.15, 0.60. '
                        'GPT-OSS 20B is \$0.075 in and \$0.30 out unless you change it here. Check console.groq.com.'),
                const Divider(height: 26),
                for (final MapEntry<String, String> f in _features.entries)
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: _on[f.key] ?? true,
                    onChanged: (bool v) => setState(() => _on[f.key] = v),
                    title: Text(context.tr(f.value)),
                  ),
                const SizedBox(height: 6),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: AdminColors.sky),
                  onPressed: _saving ? null : _save,
                  icon: const Icon(Icons.save_rounded),
                  label: Text(context.tr('Save settings')),
                ),
              ],
            ),
    );
  }
}

/// The latest NUBi requests, one line each: when, who (with
/// ai.individual), what, which model, real tokens, cost and
/// result. Read straight from nubiUsage.
class _RecentRequests extends StatelessWidget {
  const _RecentRequests({required this.showNames});

  final bool showNames;

  static const Map<String, String> _what = <String, String>{
    'tutor': 'Question',
    'tutorRetry': 'Second try (answer did not match)',
    'import': 'Lecture outline',
    'vision': 'Describe picture',
  };

  Future<List<Map<String, dynamic>>> _load() async {
    final QuerySnapshot<Map<String, dynamic>> snap = await FirebaseFirestore.instance
        .collection('nubiUsage')
        .orderBy('createdAt', descending: true)
        .limit(30)
        .get();
    final List<Map<String, dynamic>> rows = snap.docs.map((QueryDocumentSnapshot<Map<String, dynamic>> d) => d.data()).toList();
    if (!showNames) return rows;
    final Set<String> uids = rows.map((Map<String, dynamic> r) => (r['uid'] ?? '').toString()).where((String u) => u.isNotEmpty).toSet();
    final Map<String, String> names = <String, String>{};
    await Future.wait(uids.map((String uid) async {
      final DocumentSnapshot<Map<String, dynamic>> u = await FirebaseFirestore.instance.collection('users').doc(uid).get();
      names[uid] = (u.data()?['fullName'] ?? uid).toString();
    }));
    for (final Map<String, dynamic> r in rows) {
      r['name'] = names[(r['uid'] ?? '').toString()] ?? '';
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    return AdminPanel(
      title: 'Latest NUBi requests',
      subtitle: 'The last 30, newest first. Tokens are the real counts Groq reports.',
      child: FutureBuilder<List<Map<String, dynamic>>>(
        future: _load(),
        builder: (BuildContext context, AsyncSnapshot<List<Map<String, dynamic>>> snap) {
          if (snap.hasError) return const Text('Could not load the requests.');
          if (!snap.hasData) return const AdminSkeletonList(rows: 3, avatar: false);
          if (snap.data!.isEmpty) return const Text('No NUBi requests yet.');
          return Column(
            children: <Widget>[
              for (final Map<String, dynamic> r in snap.data!) _line(context, r),
            ],
          );
        },
      ),
    );
  }

  Widget _line(BuildContext context, Map<String, dynamic> r) {
    final String status = (r['status'] ?? '').toString();
    final bool ok = status == 'ok';
    final num? cost = r['estimatedCostUsd'] as num?;
    final String who = showNames
        ? '${r['name'] ?? ''}${(r['faculty'] ?? '').toString().isEmpty ? '' : ' · ${r['faculty']}'}'
        : (r['faculty'] ?? '').toString();
    final List<String> details = <String>[
      (r['model'] ?? '').toString(),
      '${adminNumber(r['inputTokens'] as num?)} in',
      '${adminNumber(r['outputTokens'] as num?)} out',
      if (((r['reasoningTokens'] as num?) ?? 0) > 0) '${adminNumber(r['reasoningTokens'] as num?)} thinking',
      cost == null ? 'no price set' : '\$${cost.toStringAsFixed(6)}',
      if (r['fallbackUsed'] == true) 'fallback model',
      if (!ok) 'result: ${status.isEmpty ? 'unknown' : status}${(r['errorCode'] ?? '').toString().isEmpty ? '' : ' (${r['errorCode']})'}',
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(ok ? Icons.check_circle_rounded : Icons.error_outline_rounded,
              size: 18, color: ok ? AdminColors.green : AdminColors.red),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '${_what[r['feature']] ?? (r['feature'] ?? '').toString()} · ${adminDate((r['createdAt'] as Timestamp?)?.toDate(), withTime: true)}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (who.isNotEmpty) Text(who, style: TextStyle(color: AdminColors.muted(context), fontSize: 12.5)),
                Text(details.join(' · '), style: TextStyle(color: AdminColors.muted(context), fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
