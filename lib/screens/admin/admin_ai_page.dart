import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../services/admin/admin_service.dart';
import '../../utils/common/cairo_time.dart';
import '../../utils/faculties/faculty_catalog.dart';
import '../../widgets/admin/admin_ui.dart';
import 'admin_moderation_pages.dart' show AdminTrendPanel, adminLastDays;

//===================================================
// NUBI AI: usage analytics and settings
//
// NUBI writes one nubiUsage record per AI request (feature,
// tokens, faculty, Cairo day). Settings live in
// platformConfig/nubiAi and are read by NUBI on the server.
// API keys are never here: they stay a server secret.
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
          title: 'NUBI AI',
          child: Text(
            'Every NUBI AI request is counted from the moment NUBI AI is live on the server. Until then the numbers stay at zero.',
          ),
        ),
        if (access.can('ai.analytics')) ...<Widget>[
          AdminGroup(
            title: 'Usage',
            children: <Widget>[
              AdminKpiCard(label: 'AI requests (all)', icon: Icons.auto_awesome_rounded, color: AdminColors.violet, load: () => AdminService.count(usage), records: usage,),
              AdminKpiCard(label: 'Study sessions (tutor)', icon: Icons.school_rounded, load: () => feature('tutor'), records: usage.where('feature', isEqualTo: 'tutor')),
              AdminKpiCard(label: 'Question sets generated', icon: Icons.quiz_rounded, load: () => feature('quiz'), records: usage.where('feature', isEqualTo: 'quiz')),
              AdminKpiCard(label: 'Flashcard sets generated', icon: Icons.style_rounded, load: () => feature('flashcards'), records: usage.where('feature', isEqualTo: 'flashcards')),
              AdminKpiCard(label: 'Files processed', icon: Icons.upload_file_rounded, load: () => feature('import'), records: usage.where('feature', isEqualTo: 'import')),
              AdminKpiCard(label: 'MindRush games', icon: Icons.bolt_rounded, load: () => feature('mindrush'), records: usage.where('feature', isEqualTo: 'mindrush')),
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
          if (access.can('ai.individual')) const _StudentUsage(),
        ],
        if (access.can('ai.configure')) const _AiSettings(),
      ],
    );
  }
}

/// One student's NUBI usage (ai.individual only).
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

class _AiSettings extends StatefulWidget {
  const _AiSettings();

  @override
  State<_AiSettings> createState() => _AiSettingsState();
}

class _AiSettingsState extends State<_AiSettings> {
  static const Map<String, String> _features = <String, String>{
    'tutor': 'Tutor (questions and answers)',
    'quiz': 'Quizzes and checkpoints',
    'flashcards': 'Flashcards',
    'import': 'Reading uploaded files',
    'mindrush': 'MindRush games',
  };

  final TextEditingController _model = TextEditingController();
  final TextEditingController _fallback = TextEditingController();
  final TextEditingController _perStudent = TextEditingController();
  final TextEditingController _global = TextEditingController();
  final TextEditingController _maxTokens = TextEditingController();
  final Map<String, bool> _on = <String, bool>{for (final String f in _features.keys) f: true};
  bool _loaded = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    FirebaseFirestore.instance.collection('platformConfig').doc('nubiAi').get().then((DocumentSnapshot<Map<String, dynamic>> doc) {
      final Map<String, dynamic> d = doc.data() ?? <String, dynamic>{};
      if (!mounted) return;
      setState(() {
        _model.text = (d['model'] ?? 'gemini-3.5-flash-lite').toString();
        _fallback.text = (d['fallbackModel'] ?? '').toString();
        _perStudent.text = '${d['perStudentDailyLimit'] ?? 30}';
        _global.text = '${d['globalDailyLimit'] ?? 2000}';
        _maxTokens.text = '${d['maxOutputTokens'] ?? 8192}';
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
    for (final TextEditingController c in <TextEditingController>[_model, _fallback, _perStudent, _global, _maxTokens]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await AdminService().run('saveAiConfig', <String, dynamic>{
        'config': <String, dynamic>{
          'model': _model.text.trim(),
          'fallbackModel': _fallback.text.trim(),
          'perStudentDailyLimit': int.tryParse(_perStudent.text.trim()) ?? 30,
          'globalDailyLimit': int.tryParse(_global.text.trim()) ?? 2000,
          'maxOutputTokens': int.tryParse(_maxTokens.text.trim()) ?? 8192,
          'features': _on,
        },
      });
      if (mounted) adminSnack(context, 'NUBI AI settings saved.');
    } catch (error) {
      if (mounted) adminSnack(context, adminError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(TextEditingController c, String label, {bool number = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      controller: c,
      keyboardType: number ? TextInputType.number : TextInputType.text,
      decoration: InputDecoration(labelText: context.tr(label), border: const OutlineInputBorder(), isDense: true),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return AdminPanel(
      title: 'NUBI AI settings',
      subtitle: 'Read by NUBI on the server within a minute. The API key is not here and never leaves the server.',
      child: !_loaded
          ? const AdminSkeletonList(rows: 3, avatar: false)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _field(_model, 'AI model'),
                _field(_fallback, 'Fallback model (used if the main one fails)'),
                _field(_perStudent, 'Requests per student per day', number: true),
                _field(_global, 'Requests for everyone per day', number: true),
                _field(_maxTokens, 'Most output tokens per answer', number: true),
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
