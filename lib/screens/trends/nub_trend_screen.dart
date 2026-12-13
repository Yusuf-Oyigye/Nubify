import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../models/trends/nub_trend.dart';
import '../../services/trends/nub_trend_service.dart';
import 'nub_trend_details_screen.dart';
import '../../widgets/common/app_guide.dart';
import '../../widgets/profile/person_picture.dart';

//===================================================
// NUB TREND: the Top 50 on campus
//
// One university-wide list. The server re-ranks every 10
// minutes (pull down to rank now). While you scroll, a new
// order waits behind a small "Updated" button instead of
// moving the rows under your finger.
//===================================================

const Color _sky = Color(0xFF29B6F6);
const Color _up = Color(0xFF22B567);
const Color _down = Color(0xFFE5484D);

class NubTrendScreen extends StatefulWidget {
  const NubTrendScreen({super.key, this.service});

  final NubTrendService? service;

  @override
  State<NubTrendScreen> createState() => _NubTrendScreenState();
}

class _NubTrendScreenState extends State<NubTrendScreen> {
  late final NubTrendService _service = widget.service ?? NubTrendService();
  final ScrollController _scroll = ScrollController();
  final TextEditingController _search = TextEditingController();
  StreamSubscription<List<NubTrend>>? _sub;
  Timer? _debounce;

  List<NubTrend>? _shown;
  List<NubTrend>? _waiting;
  String? _error;
  DateTime? _updatedAt;
  String _query = '';
  Future<List<NubTrend>>? _results;

  @override
  void initState() {
    super.initState();
    _listen();

    // First visit: a short guide to this screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        AppGuide.showOnce(context, 'trend');
      }
    });
  }

  void _listen() {
    _sub?.cancel();
    _sub = _service.watchTop50().listen(
      (List<NubTrend> list) {
        if (!mounted) return;
        final bool reading = _scroll.hasClients && _scroll.offset > 80;
        if (_shown == null || !reading || _sameOrder(_shown!, list)) {
          _apply(list);
        } else {
          setState(() => _waiting = list);
        }
      },
      onError: (Object error) {
        debugPrint('NUB Trend: $error');
        if (mounted) setState(() => _error = 'Could not load NUB Trend.');
      },
    );
  }

  bool _sameOrder(List<NubTrend> a, List<NubTrend> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i].topicId != b[i].topicId) return false;
    }
    return true;
  }

  void _apply(List<NubTrend> list) {
    setState(() {
      _shown = list;
      _waiting = null;
      _error = null;
      _updatedAt = DateTime.now();
    });
  }

  Future<void> _refresh() async {
    await _service.refresh();
    if (_waiting != null) _apply(_waiting!);
  }

  void _onSearch(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      setState(() {
        _query = value.trim();
        _results = _query.length < 2 ? null : _service.searchTopics(_query);
      });
    });
  }

  void _open(NubTrend trend) {
    // A trending person opens their profile.
    if (trend.isPerson) {
      Navigator.of(context).pushNamed('/profile', arguments: trend.personUid);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => NubTrendDetailsScreen(topicId: trend.topicId, displayName: trend.displayName, service: _service),
      ),
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    _debounce?.cancel();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  String _updatedText(BuildContext context) {
    final DateTime? at = _updatedAt;
    if (at == null) return '';
    final int minutes = DateTime.now().difference(at).inMinutes;
    return minutes < 1 ? context.tr('Updated just now') : context.tr('Updated {count} min ago', <String, Object>{'count': minutes});
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final List<NubTrend>? shown = _shown;
    final List<Widget> rows = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: TextField(
          controller: _search,
          onChanged: _onSearch,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: context.tr('Search topics'),
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () {
                      _search.clear();
                      _onSearch('');
                    },
                  ),
            isDense: true,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
      ),
    ];

    if (_query.length >= 2) {
      rows.add(
        FutureBuilder<List<NubTrend>>(
          future: _results,
          builder: (BuildContext context, AsyncSnapshot<List<NubTrend>> snap) {
            if (!snap.hasData) {
              return const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()));
            }
            if (snap.data!.isEmpty) {
              return _Message(icon: Icons.search_off_rounded, text: context.tr('No topic found. Try other words.'));
            }
            return Column(children: <Widget>[for (final NubTrend t in snap.data!) _TrendRow(trend: t, onTap: () => _open(t))]);
          },
        ),
      );
    } else {
      rows.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Expanded(
                child: Text(
                  context.tr('See what everyone on campus is talking about right now.'),
                  style: TextStyle(
                    color: colors.onSurface,
                    fontSize: 15,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(_updatedText(context), style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12)),
            ],
          ),
        ),
      );
      if (_error != null && shown == null) {
        rows.add(
          _Message(
            icon: Icons.wifi_off_rounded,
            text: context.tr(_error!),
            action: TextButton(onPressed: _listen, child: Text(context.tr('Try again'))),
          ),
        );
      } else if (shown == null) {
        rows.add(const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())));
      } else if (shown.isEmpty) {
        rows.add(
          _Message(
            icon: Icons.insights_rounded,
            text: context.tr('Nothing is trending yet. When students post, comment and react, the topics they talk about will appear here.'),
          ),
        );
      } else {
        rows.addAll(<Widget>[for (final NubTrend t in shown) _TrendRow(trend: t, onTap: () => _open(t))]);
      }
    }

    return Scaffold(
      appBar: AppBar(title: Text(context.tr('NUB Trend'))),
      body: Stack(
        children: <Widget>[
          RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 40),
              children: rows,
            ),
          ),
          if (_waiting != null)
            Positioned(
              top: 10,
              left: 0,
              right: 0,
              child: Center(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: _sky, shape: const StadiumBorder()),
                  onPressed: () {
                    _apply(_waiting!);
                    _scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
                  },
                  icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                  label: Text(context.tr('NUB Trend updated')),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TrendRow extends StatelessWidget {
  const _TrendRow({required this.trend, required this.onTap});

  final NubTrend trend;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final int? rank = trend.rank;
    final String label = rank == null
        ? context.tr('Not in the Top 50')
        : '#$rank · ${context.tr(trend.isRising ? 'Rising' : 'Trending')}';
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 44,
              child: Text(
                rank == null ? '–' : '#$rank',
                style: TextStyle(
                  fontSize: rank != null && rank <= 3 ? 20 : 17,
                  fontWeight: FontWeight.w900,
                  color: rank != null && rank <= 3 ? _sky : colors.onSurface,
                ),
              ),
            ),
            // A trending person: their picture.
            if (trend.isPerson)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 10),
                child: PersonCircle(uid: trend.personUid, radius: 20),
              ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(label, style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12)),
                  const SizedBox(height: 2),
                  Text(
                    trend.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    trend.isPerson
                        ? context.tr('{count} mentions', <String, Object>{'count': nubTrendCount(trend.mentionCount)})
                        : context.tr('{count} posts', <String, Object>{'count': nubTrendCount(trend.postCount)}),
                    style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12.5),
                  ),
                ],
              ),
            ),
            if (rank != null) _MoveBadge(trend: trend),
          ],
        ),
      ),
    );
  }
}

class _MoveBadge extends StatelessWidget {
  const _MoveBadge({required this.trend});

  final NubTrend trend;

  @override
  Widget build(BuildContext context) {
    final int? places = trend.places;
    return switch (trend.moveAt(DateTime.now())) {
      NubTrendMove.isNew => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: _sky.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(10)),
        child: Text(context.tr('NEW'), style: const TextStyle(color: _sky, fontWeight: FontWeight.w900, fontSize: 11.5)),
      ),
      NubTrendMove.up => Text(
        places == null ? '↑' : '↑ $places',
        semanticsLabel: context.tr('Rising'),
        style: const TextStyle(color: _up, fontWeight: FontWeight.w800),
      ),
      NubTrendMove.down => Text(
        '↓ ${places == null ? '' : -places}',
        semanticsLabel: context.tr('Falling'),
        style: const TextStyle(color: _down, fontWeight: FontWeight.w800),
      ),
      NubTrendMove.stable => Text(
        '—',
        semanticsLabel: context.tr('Stable'),
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontWeight: FontWeight.w800),
      ),
    };
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text, this.action});

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 40, 32, 20),
      child: Column(
        children: <Widget>[
          Icon(icon, size: 42, color: Theme.of(context).colorScheme.onSurfaceVariant),
          const SizedBox(height: 10),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(height: 1.4)),
          if (action != null) ...<Widget>[const SizedBox(height: 8), action!],
        ],
      ),
    );
  }
}
