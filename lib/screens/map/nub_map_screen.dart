// The NUB Map screen (Menu > NUB Map).

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/nubify_text.dart';
import '../../services/admin/admin_service.dart';
import '../../widgets/common/app_guide.dart';

//===================================================
// NUB MAP
//
// A free satellite map of the campus (Esri World Imagery:
// no Google account, no billing). The places on it come
// from Firestore (campusPlaces):
//   everyone signed in   sees them, searches them, taps a
//                         pin for details and directions
//   the map owner only   long-presses the map to add a
//                         place, and can edit or delete one
//===================================================

//---------------------------------------------------
// 1. YOUR CAMPUS CENTRE (from Google Maps: long-press
//    the university, copy the two numbers it shows).
//---------------------------------------------------
const LatLng kCampusCenter = LatLng(29.0493, 31.1181);

//---------------------------------------------------
// 2. YOUR FIREBASE USER UID (Firebase console ->
//    Authentication -> Users). Only this account can
//    add, edit or delete places.
//---------------------------------------------------
const String kMapOwnerUid = 'kLMNyzE7q9eoatfHuZrXZ7sb7vb2';

//===================================================
// KINDS OF PLACE (icon and colour of the pin)
//===================================================

class PlaceKind {
  const PlaceKind(this.id, this.label, this.icon, this.color);

  final String id;
  final String label;
  final IconData icon;
  final Color color;
}

const List<PlaceKind> kPlaceKinds = <PlaceKind>[
  PlaceKind('faculty', 'Faculty', Icons.school_rounded, Color(0xFF3B82F6)),
  PlaceKind('library', 'Library', Icons.local_library_rounded, Color(0xFF8B5CF6)),
  PlaceKind('food', 'Food & drinks', Icons.restaurant_rounded, Color(0xFFF59E0B)),
  PlaceKind('mosque', 'Mosque', Icons.mosque_rounded, Color(0xFF10B981)),
  PlaceKind('gate', 'Gate', Icons.door_front_door_rounded, Color(0xFF64748B)),
  PlaceKind('parking', 'Parking', Icons.local_parking_rounded, Color(0xFF0EA5E9)),
  PlaceKind('clinic', 'Clinic', Icons.local_hospital_rounded, Color(0xFFEF4444)),
  PlaceKind('sports', 'Sports', Icons.sports_soccer_rounded, Color(0xFF22C55E)),
  PlaceKind('office', 'Office', Icons.business_rounded, Color(0xFF6366F1)),
  PlaceKind('other', 'Other', Icons.place_rounded, Color(0xFFEC4899)),
];

PlaceKind placeKindOf(String id) => kPlaceKinds.firstWhere(
      (PlaceKind kind) => kind.id == id,
  orElse: () => kPlaceKinds.last,
);

//===================================================
// ONE PLACE ON THE MAP
//===================================================

class CampusPlace {
  const CampusPlace({
    required this.id,
    required this.name,
    required this.kind,
    required this.description,
    required this.point,
  });

  final String id;
  final String name;
  final String kind;
  final String description;
  final LatLng point;

  static CampusPlace fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final Map<String, dynamic> data = doc.data();
    double number(Object? value) => value is num ? value.toDouble() : 0;
    return CampusPlace(
      id: doc.id,
      name: (data['name'] ?? '').toString(),
      kind: (data['kind'] ?? 'other').toString(),
      description: (data['description'] ?? '').toString(),
      point: LatLng(number(data['lat']), number(data['lng'])),
    );
  }
}

//===================================================
// THE SCREEN
//===================================================

class NubMapScreen extends StatefulWidget {
  const NubMapScreen({super.key});

  @override
  State<NubMapScreen> createState() => _NubMapScreenState();
}

class _NubMapScreenState extends State<NubMapScreen> {
  final MapController _map = MapController();

  final TextEditingController _search = TextEditingController();

  final CollectionReference<Map<String, dynamic>> _placesRef = FirebaseFirestore
      .instance
      .collection('campusPlaces');

  late final Stream<QuerySnapshot<Map<String, dynamic>>> _places = _placesRef
      .orderBy('name')
      .snapshots();

  String _query = '';

  LatLng? _me;

  bool _locating = false;

  // The Super Admin and Campus Map Managers (map.add /
  // map.edit / map.delete) manage places; the database
  // rules check the exact permission for each change.
  bool get _isOwner => AdminService.current.value.canAny(<String>['map.add', 'map.edit', 'map.delete']);

  @override
  void initState() {
    super.initState();

    // First visit: a short guide to this screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        AppGuide.showOnce(context, 'map');
      }
    });
  }

  @override
  void dispose() {
    _search.dispose();
    _map.dispose();
    super.dispose();
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  //===================================================
  // MY LOCATION
  //===================================================

  Future<void> _goToMe() async {
    if (_locating) {
      return;
    }
    setState(() => _locating = true);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (mounted) {
          _toast(context.tr('Turn on your phone location (GPS) first.'));
        }
        return;
      }
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) {
          _toast(context.tr('Allow location to see where you are on the map.'));
        }
        return;
      }
      final Position position = await Geolocator.getCurrentPosition();
      final LatLng me = LatLng(position.latitude, position.longitude);
      if (!mounted) {
        return;
      }
      setState(() => _me = me);
      _map.move(me, 18);
    } catch (error) {
      debugPrint('NUB Map location error: $error');
      if (mounted) {
        _toast(context.tr('Your location could not be found. Please try again.'));
      }
    } finally {
      if (mounted) {
        setState(() => _locating = false);
      }
    }
  }

  //===================================================
  // ADD / EDIT / DELETE (map owner only)
  //===================================================

  Future<void> _addPlace(LatLng point) async {
    final Map<String, String>? form = await _openForm();
    if (form == null) {
      return;
    }
    try {
      await _placesRef.add(<String, dynamic>{
        'name': form['name'],
        'kind': form['kind'],
        'description': form['description'],
        'lat': point.latitude,
        'lng': point.longitude,
        'createdBy': FirebaseAuth.instance.currentUser?.uid ?? '',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (mounted) {
        _toast(context.tr('{name} was added to the map.', {'name': form['name']!}));
      }
    } catch (error) {
      debugPrint('NUB Map add error: $error');
      if (mounted) {
        _toast(context.tr('The place could not be saved. Please try again.'));
      }
    }
  }

  Future<void> _editPlace(CampusPlace place) async {
    final Map<String, String>? form = await _openForm(place: place);
    if (form == null) {
      return;
    }
    try {
      await _placesRef.doc(place.id).update(<String, dynamic>{
        'name': form['name'],
        'kind': form['kind'],
        'description': form['description'],
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (error) {
      debugPrint('NUB Map edit error: $error');
      if (mounted) {
        _toast(context.tr('The place could not be saved. Please try again.'));
      }
    }
  }

  Future<void> _deletePlace(CampusPlace place) async {
    final bool? sure = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(context.tr('Delete {name}?', {'name': place.name})),
        content: Text(context.tr('It will be removed from the map for everyone.')),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.tr('Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              context.tr('Delete'),
              style: const TextStyle(color: Colors.redAccent),
            ),
          ),
        ],
      ),
    );
    if (sure != true) {
      return;
    }
    try {
      await _placesRef.doc(place.id).delete();
    } catch (error) {
      debugPrint('NUB Map delete error: $error');
      if (mounted) {
        _toast(context.tr('The place could not be deleted. Please try again.'));
      }
    }
  }

  Future<Map<String, String>?> _openForm({CampusPlace? place}) {
    return showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => _PlaceForm(place: place),
    );
  }

  //===================================================
  // TAP A PIN
  //===================================================

  void _showPlace(CampusPlace place) {
    final PlaceKind kind = placeKindOf(place.kind);
    final LatLng? me = _me;
    final String? distance = me == null
        ? null
        : _distanceText(const Distance().as(LengthUnit.Meter, me, place.point));

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: kind.color,
                    child: Icon(kind.icon, color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          place.name,
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          distance == null
                              ? context.tr(kind.label)
                              : '${context.tr(kind.label)} · $distance',
                          style: TextStyle(color: Colors.grey.shade500),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (place.description.trim().isNotEmpty) ...<Widget>[
                const SizedBox(height: 14),
                Text(place.description, style: const TextStyle(fontSize: 15, height: 1.4)),
              ],
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: () {
                  Navigator.pop(sheetContext);
                  _directions(place);
                },
                icon: const Icon(Icons.directions_walk_rounded),
                label: Text(context.tr('Directions')),
              ),
              if (_isOwner) ...<Widget>[
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(sheetContext);
                          _editPlace(place);
                        },
                        icon: const Icon(Icons.edit_rounded),
                        label: Text(context.tr('Edit')),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(sheetContext);
                          _deletePlace(place);
                        },
                        icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
                        label: Text(
                          context.tr('Delete'),
                          style: const TextStyle(color: Colors.redAccent),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _distanceText(double meters) => meters < 1000
      ? context.tr('{count} m away', {'count': meters.round()})
      : context.tr('{count} km away', {'count': (meters / 1000).toStringAsFixed(1)});

  /// Walking directions in the phone's maps app (free).
  Future<void> _directions(CampusPlace place) async {
    final Uri uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1'
          '&destination=${place.point.latitude},${place.point.longitude}'
          '&travelmode=walking',
    );
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (error) {
      debugPrint('NUB Map directions error: $error');
      if (mounted) {
        _toast(context.tr('Directions could not be opened.'));
      }
    }
  }

  //===================================================
  // BUILD
  //===================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          context.tr('NUB Map'),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _places,
        builder: (
            BuildContext context,
            AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snapshot,
            ) {
          final List<CampusPlace> places =
              snapshot.data?.docs.map(CampusPlace.fromDoc).toList() ??
                  const <CampusPlace>[];
          final List<CampusPlace> matches = _query.isEmpty
              ? const <CampusPlace>[]
              : places
              .where((CampusPlace p) => p.name.toLowerCase().contains(_query))
              .take(6)
              .toList();

          return Stack(
            children: <Widget>[
              FlutterMap(
                mapController: _map,
                options: MapOptions(
                  initialCenter: kCampusCenter,
                  initialZoom: 17,
                  minZoom: 5,
                  maxZoom: 20,
                  onLongPress: _isOwner
                      ? (TapPosition tapPosition, LatLng point) => _addPlace(point)
                      : null,
                ),
                children: <Widget>[
                  // Satellite photos (free, Esri World Imagery).
                  TileLayer(
                    urlTemplate:
                    'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
                    userAgentPackageName: 'com.nubify.app',
                    maxNativeZoom: 18,
                  ),
                  // Road and town names on top of the photos.
                  TileLayer(
                    urlTemplate:
                    'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}',
                    userAgentPackageName: 'com.nubify.app',
                    maxNativeZoom: 18,
                  ),
                  MarkerLayer(
                    markers: <Marker>[
                      for (final CampusPlace place in places)
                        Marker(
                          point: place.point,
                          width: 140,
                          height: 96,
                          child: _Pin(place: place, onTap: () => _showPlace(place)),
                        ),
                      if (_me != null)
                        Marker(
                          point: _me!,
                          width: 26,
                          height: 26,
                          child: const _MeDot(),
                        ),
                    ],
                  ),
                  // The photo credit Esri asks for (keep it visible).
                  SimpleAttributionLayer.singleLink(
                    text: 'Esri, Maxar, Earthstar Geographics',
                    alignment: Alignment.bottomLeft,
                  ),
                ],
              ),

              //===============================================
              // SEARCH
              //===============================================
              Positioned(
                left: 12,
                right: 12,
                top: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Material(
                      elevation: 4,
                      borderRadius: BorderRadius.circular(16),
                      child: TextField(
                        controller: _search,
                        onChanged: (String value) =>
                            setState(() => _query = value.trim().toLowerCase()),
                        decoration: InputDecoration(
                          hintText: context.tr('Search places on campus'),
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: _query.isEmpty
                              ? null
                              : IconButton(
                            onPressed: () {
                              _search.clear();
                              setState(() => _query = '');
                            },
                            icon: const Icon(Icons.close_rounded),
                          ),
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ),
                    if (_query.isNotEmpty)
                      Material(
                        elevation: 4,
                        borderRadius: BorderRadius.circular(16),
                        child: Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: matches.isEmpty
                              ? ListTile(title: Text(context.tr('No places found.')))
                              : Column(
                            children: <Widget>[
                              for (final CampusPlace place in matches)
                                ListTile(
                                  leading: Icon(
                                    placeKindOf(place.kind).icon,
                                    color: placeKindOf(place.kind).color,
                                  ),
                                  title: Text(place.name),
                                  onTap: () {
                                    FocusScope.of(context).unfocus();
                                    _search.clear();
                                    setState(() => _query = '');
                                    _map.move(place.point, 18.5);
                                    _showPlace(place);
                                  },
                                ),
                            ],
                          ),
                        ),
                      ),
                    if (_isOwner && _query.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.6),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              context.tr('Long-press the map to add a place'),
                              style: const TextStyle(color: Colors.white, fontSize: 12.5),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          FloatingActionButton.small(
            heroTag: 'nub-map-campus',
            tooltip: context.tr('Back to campus'),
            onPressed: () => _map.move(kCampusCenter, 17),
            child: const Icon(Icons.school_rounded),
          ),
          const SizedBox(height: 10),
          FloatingActionButton(
            heroTag: 'nub-map-me',
            tooltip: context.tr('My location'),
            onPressed: _goToMe,
            child: _locating
                ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            )
                : const Icon(Icons.my_location_rounded),
          ),
        ],
      ),
    );
  }
}

//===================================================
// A PIN: round icon on the spot, name underneath
//===================================================

class _Pin extends StatelessWidget {
  const _Pin({required this.place, required this.onTap});

  final CampusPlace place;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final PlaceKind kind = placeKindOf(place.kind);
    // 26 + 44 (icon) + 4 + label: the icon's centre is the
    // middle of the marker, so it sits exactly on the spot.
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: <Widget>[
          const SizedBox(height: 26),
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: kind.color,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 3),
              boxShadow: const <BoxShadow>[
                BoxShadow(color: Color(0x88000000), blurRadius: 8, offset: Offset(0, 3)),
              ],
            ),
            child: Icon(kind.icon, color: Colors.white, size: 22),
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              place.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MeDot extends StatelessWidget {
  const _MeDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF29B6F6),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x6629B6F6), blurRadius: 12, spreadRadius: 6),
        ],
      ),
    );
  }
}

//===================================================
// ADD / EDIT FORM (returns name, kind and description)
//===================================================

class _PlaceForm extends StatefulWidget {
  const _PlaceForm({this.place});

  final CampusPlace? place;

  @override
  State<_PlaceForm> createState() => _PlaceFormState();
}

class _PlaceFormState extends State<_PlaceForm> {
  late final TextEditingController _name = TextEditingController(
    text: widget.place?.name ?? '',
  );

  late final TextEditingController _description = TextEditingController(
    text: widget.place?.description ?? '',
  );

  late String _kind = widget.place?.kind ?? 'faculty';

  // The form owns its text boxes, so they are only thrown
  // away after the sheet has fully closed.
  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  void _save() {
    final String name = _name.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('Give the place a name.'))),
      );
      return;
    }
    Navigator.pop(context, <String, String>{
      'name': name,
      'kind': _kind,
      'description': _description.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                widget.place == null ? context.tr('Add a place') : context.tr('Edit place'),
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: context.tr('Name'),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final PlaceKind kind in kPlaceKinds)
                    ChoiceChip(
                      selected: _kind == kind.id,
                      onSelected: (_) => setState(() => _kind = kind.id),
                      avatar: Icon(kind.icon, size: 18, color: kind.color),
                      label: Text(context.tr(kind.label)),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _description,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: context.tr('Description (optional)'),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.check_rounded),
                label: Text(context.tr('Save')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}