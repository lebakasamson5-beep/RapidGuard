import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_map_cancellable_tile_provider/flutter_map_cancellable_tile_provider.dart';
import 'package:flutter_tts/flutter_tts.dart';

// ── RapidGuard Theme Colors ────────────────────────────────────────────────
class RapidGuardColors {
  static const backgroundDark   = Color(0xFF060E20);
  static const backgroundMid    = Color(0xFF0D1B3D);
  static const shieldDark       = Color(0xFF0A1628);
  static const shieldMid        = Color(0xFF112244);
  static const shieldRim        = Color(0xFF1A3A6E);
  static const navyLight        = Color(0xFF1A3464);

  static const red              = Color(0xFFE63946);
  static const redHot           = Color(0xFFFF4D5A);
  static const redLight         = Color(0xFFFF6B6B);
  static const redDark          = Color(0xFFB02730);

  static const white            = Color(0xFFFFFFFF);
  static const textGrey         = Color(0xFF8A9BBF);
  static const textGreyLight    = Color(0xFFC5CFE8);
  static const textMuted        = Color(0x66FFFFFF);

  static const success          = Color(0xFF2ECC71);
  static const warning          = Color(0xFFF39C12);
  static const info             = Color(0xFF1A4080);
}

class RapidGuardGradients {
  static const background = RadialGradient(
    center: Alignment.center,
    radius: 1.0,
    colors: [RapidGuardColors.backgroundMid, RapidGuardColors.backgroundDark],
    stops: [0.0, 0.70],
  );

  static const shield = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF1A3464), RapidGuardColors.shieldDark, Color(0xFF060E1A)],
    stops: [0.0, 0.60, 1.0],
  );
}

// ─── Map Widget with Voice Navigation ─────────────────────────────────
class ResponsiveMap extends StatefulWidget {
  final LatLng startPoint;
  final LatLng endPoint;
  final bool showRoute;
  final VoidCallback? onRouteLoaded;
  final Function(String)? onVoiceInstruction;

  const ResponsiveMap({
    super.key,
    required this.startPoint,
    required this.endPoint,
    this.showRoute = true,
    this.onRouteLoaded,
    this.onVoiceInstruction,
  });

  @override
  State<ResponsiveMap> createState() => _ResponsiveMapState();
}

class _ResponsiveMapState extends State<ResponsiveMap> {
  List<LatLng> routePoints = [];
  bool isLoadingRoute = false;
  double currentZoom = 14;
  List<Map<String, dynamic>> routeInstructions = [];
  final FlutterTts _flutterTts = FlutterTts();
  bool isVoiceEnabled = true;

  @override
  void initState() {
    super.initState();
    _initTts();
    _fetchOSRMRoute();
  }

  Future<void> _initTts() async {
    await _flutterTts.setLanguage("en-US");
    await _flutterTts.setSpeechRate(0.5);
    await _flutterTts.setPitch(1.0);
  }

  Future<void> _speakInstruction(String instruction) async {
    if (isVoiceEnabled && widget.onVoiceInstruction != null) {
      await _flutterTts.speak(instruction);
      widget.onVoiceInstruction!(instruction);
    }
  }

  Future<void> _fetchOSRMRoute() async {
    if (!widget.showRoute) return;

    setState(() {
      isLoadingRoute = true;
    });

    try {
      final url = 'https://router.project-osrm.org/route/v1/driving/${widget.startPoint.longitude},${widget.startPoint.latitude};${widget.endPoint.longitude},${widget.endPoint.latitude}?overview=full&geometries=geojson&steps=true';

      final response = await http.get(Uri.parse(url));

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['routes'] != null && data['routes'].isNotEmpty) {
          final geometry = data['routes'][0]['geometry'];
          final coordinates = geometry['coordinates'] as List;

          // Parse route instructions
          final legs = data['routes'][0]['legs'];
          if (legs != null && legs.isNotEmpty) {
            final steps = legs[0]['steps'];
            if (steps != null) {
              for (var step in steps) {
                final instruction = step['maneuver']['instruction'] ?? '';
                final distance = step['distance'] ?? 0;
                if (instruction.isNotEmpty) {
                  routeInstructions.add({
                    'instruction': instruction,
                    'distance': distance,
                  });
                }
              }
            }
          }

          routePoints = coordinates.map((coord) {
            return LatLng(coord[1], coord[0]);
          }).toList();

          setState(() {});
          widget.onRouteLoaded?.call();

          // Speak first instruction
          if (routeInstructions.isNotEmpty) {
            _speakInstruction("Starting navigation. ${routeInstructions[0]['instruction']}");
          }
        }
      }
    } catch (e) {
      print('Error fetching OSRM route: $e');
    } finally {
      setState(() {
        isLoadingRoute = false;
      });
    }
  }

  double _calculateRouteDistance() {
    if (routePoints.isEmpty) return 0;
    double distance = 0;
    for (int i = 0; i < routePoints.length - 1; i++) {
      distance += _calculateDistanceBetween(
        routePoints[i].latitude,
        routePoints[i].longitude,
        routePoints[i + 1].latitude,
        routePoints[i + 1].longitude,
      );
    }
    return distance;
  }

  double _calculateDistanceBetween(double lat1, double lng1, double lat2, double lng2) {
    const R = 6371;
    final dLat = _toRadians(lat2 - lat1);
    final dLng = _toRadians(lng2 - lng1);
    final a = sin(dLat / 2) * sin(dLat / 2) +
        cos(_toRadians(lat1)) * cos(_toRadians(lat2)) * sin(dLng / 2) * sin(dLng / 2);
    final c = 2 * atan2(sqrt(a), sqrt(1 - a));
    return R * c;
  }

  double _toRadians(double degrees) => degrees * pi / 180;
  String _formatDistance(double km) => km < 1 ? '${(km * 1000).toInt()} m' : '${km.toStringAsFixed(1)} km';

  void _toggleVoice() {
    setState(() {
      isVoiceEnabled = !isVoiceEnabled;
    });
    if (!isVoiceEnabled) {
      _flutterTts.stop();
    }
  }

  @override
  void dispose() {
    _flutterTts.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        FlutterMap(
          options: MapOptions(
            initialCenter: widget.startPoint,
            initialZoom: currentZoom,
            interactionOptions: const InteractionOptions(
              enableMultiFingerGestureRace: false,
              pinchMoveThreshold: 1.0,
            ),
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.rapidguard.app',
              tileProvider: CancellableNetworkTileProvider(),
              additionalOptions: const {
                'attribution': '© OpenStreetMap contributors',
              },
            ),
            MarkerLayer(
              markers: [
                Marker(
                  point: widget.startPoint,
                  width: 60,
                  height: 60,
                  child: Container(
                    decoration: BoxDecoration(
                      color: RapidGuardColors.info,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                      boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 4)],
                    ),
                    child: const Icon(Icons.directions_car, color: Colors.white, size: 32),
                  ),
                ),
                Marker(
                  point: widget.endPoint,
                  width: 70,
                  height: 70,
                  child: Container(
                    decoration: BoxDecoration(
                      color: RapidGuardColors.red,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                      boxShadow: [
                        BoxShadow(
                          color: RapidGuardColors.red.withOpacity(0.8),
                          blurRadius: 12,
                          spreadRadius: 4,
                        ),
                      ],
                    ),
                    child: const Icon(Icons.emergency, color: Colors.white, size: 36),
                  ),
                ),
              ],
            ),
            if (routePoints.isNotEmpty && !isLoadingRoute)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: routePoints,
                    color: RapidGuardColors.info,
                    strokeWidth: 5,
                  ),
                ],
              ),
          ],
        ),
        if (isLoadingRoute)
          Container(
            color: Colors.black54,
            child: const Center(child: CircularProgressIndicator()),
          ),
        Positioned(
          bottom: 16,
          right: 16,
          child: Column(
            children: [
              FloatingActionButton.small(
                onPressed: _toggleVoice,
                backgroundColor: isVoiceEnabled ? RapidGuardColors.success : RapidGuardColors.shieldDark,
                child: Icon(isVoiceEnabled ? Icons.volume_up : Icons.volume_off, size: 20),
              ),
              const SizedBox(height: 8),
              FloatingActionButton.small(
                onPressed: () {
                  setState(() {
                    currentZoom = currentZoom == 14 ? 18 : 14;
                  });
                },
                backgroundColor: RapidGuardColors.shieldDark,
                child: const Icon(Icons.zoom_in, size: 20),
              ),
            ],
          ),
        ),
        Positioned(
          bottom: 16,
          left: 16,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Distance: ${_formatDistance(_calculateRouteDistance())}',
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
                if (routeInstructions.isNotEmpty)
                  Text(
                    'Next: ${routeInstructions[0]['instruction']}',
                    style: const TextStyle(color: Colors.white70, fontSize: 10),
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ─── Report Model ─────────────────────────────────
class IncidentReport {
  final String id;
  final String incidentType;
  final String location;
  final String responderName;
  final String reportedByEmail;
  final List<String> photoUrls;
  final String notes;
  final DateTime timestamp;
  final String status;
  final String outcome;

  IncidentReport({
    required this.id,
    required this.incidentType,
    required this.location,
    required this.responderName,
    required this.reportedByEmail,
    required this.photoUrls,
    required this.notes,
    required this.timestamp,
    required this.status,
    required this.outcome,
  });

  factory IncidentReport.fromMap(String id, Map<String, dynamic> map) {
    List<String> responderPhotos = [];
    final responderPhotosList = map['responderPhotos'] as List?;
    if (responderPhotosList != null) {
      responderPhotos = responderPhotosList.map((p) => p['image'] as String).toList();
    }

    List<String> responderNotes = [];
    final responderActionsList = map['responderActions'] as List?;
    if (responderActionsList != null) {
      responderNotes = responderActionsList.map((n) => n['note'] as String).toList();
    }

    return IncidentReport(
      id: id,
      incidentType: map['incidentType'] ?? 'Unknown',
      location: map['locationAddress'] ?? 'Unknown',
      responderName: map['responderName'] ?? 'Unknown',
      reportedByEmail: map['userEmail'] ?? 'Unknown',
      photoUrls: responderPhotos,
      notes: responderNotes.isNotEmpty ? responderNotes.join('\n') : 'No notes added',
      timestamp: (map['timestamp'] as Timestamp?)?.toDate() ?? DateTime.now(),
      status: map['status'] ?? 'unknown',
      outcome: map['outcome'] ?? 'unknown',
    );
  }
}

class ResponderDashboard extends StatefulWidget {
  const ResponderDashboard({super.key});

  @override
  State<ResponderDashboard> createState() => _ResponderDashboardState();
}

class _ResponderDashboardState extends State<ResponderDashboard> with SingleTickerProviderStateMixin {
  int _selectedIndex = 0;
  String? responderName;
  String? responderStatus = 'available';
  double? responderLat;
  double? responderLng;

  int assignedIncidents = 0;
  int resolvedToday = 0;
  int successfulIncidents = 0;
  int unsuccessfulIncidents = 0;
  bool _isRequestingBackup = false;
  bool _callAlertActive = false;
  Timer? _locationTimer;
  StreamSubscription<QuerySnapshot>? _notificationSubscription;
  List<Map<String, dynamic>> _notifications = [];
  StreamSubscription<DocumentSnapshot>? _incidentSubscription;

  late AnimationController _bellAnimationController;
  late Animation<double> _bellAnimation;

  LatLng? _responderPosition;
  String? _currentIncidentId;
  Map<String, dynamic>? _currentIncident;
  LatLng? _incidentPosition;
  bool _isLiveTracking = false;
  bool _isUploading = false;

  List<Map<String, dynamic>> nearbyIncidents = [];

  String _placeName = 'Fetching location...';
  bool _isLoadingPlaceName = false;
  Map<String, String> _placeNameCache = {};

  String _searchQuery = '';
  String _filterStatus = 'all';
  String _timeFilter = 'today';

  // Local storage for photos and notes
  List<Map<String, dynamic>> _localPhotos = [];
  List<Map<String, dynamic>> _localNotes = [];

  final FlutterLocalNotificationsPlugin _flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();
  final FlutterTts _flutterTts = FlutterTts();

  @override
  void initState() {
    super.initState();
    _initTts();
    _initNotifications();
    _loadResponderData();
    _loadStats();
    _startLocationTracking();
    _getCurrentLocation();
    _listenForNotifications();
    _findNearbyIncidents();

    _bellAnimationController = AnimationController(
      duration: const Duration(milliseconds: 500),
      vsync: this,
    );
    _bellAnimation = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _bellAnimationController, curve: Curves.easeInOut),
    );
  }

  Future<void> _initTts() async {
    await _flutterTts.setLanguage("en-US");
    await _flutterTts.setSpeechRate(0.5);
  }

  Future<void> _speakNavigation(String instruction) async {
    await _flutterTts.speak(instruction);
  }

  Future<void> _initNotifications() async {
    const AndroidInitializationSettings androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const DarwinInitializationSettings iosSettings = DarwinInitializationSettings();
    const InitializationSettings settings = InitializationSettings(android: androidSettings, iOS: iosSettings);
    await _flutterLocalNotificationsPlugin.initialize(settings);
  }

  Future<void> _showCallAlert(String incidentType, String location, String incidentId, Map<String, dynamic> incidentData, LatLng incidentLocation) async {
    if (_callAlertActive) return;

    setState(() {
      _callAlertActive = true;
    });

    HapticFeedback.heavyImpact();
    await _speakNavigation("Emergency alert! New $incidentType incident reported at $location");

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => WillPopScope(
        onWillPop: () async => false,
        child: Dialog(
          backgroundColor: RapidGuardColors.shieldDark,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              gradient: RapidGuardGradients.shield,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.emergency, size: 64, color: RapidGuardColors.red),
                const SizedBox(height: 16),
                Text(
                  '🚨 EMERGENCY ALERT',
                  style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.bold, color: RapidGuardColors.red),
                ),
                const SizedBox(height: 12),
                Text(
                  'New Incident: $incidentType',
                  style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.w600, color: RapidGuardColors.white),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  location,
                  style: GoogleFonts.poppins(fontSize: 14, color: RapidGuardColors.textGreyLight),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () {
                          Navigator.pop(context);
                          _acceptAssignment(incidentId, incidentLocation, incidentData);
                        },
                        icon: const Icon(Icons.check_circle),
                        label: const Text('ACCEPT'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: RapidGuardColors.success,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(context);
                          _declineAssignment(incidentId, 'Responder declined call alert');
                          setState(() {
                            _callAlertActive = false;
                          });
                        },
                        icon: const Icon(Icons.close),
                        label: const Text('DECLINE'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: RapidGuardColors.red,
                          side: const BorderSide(color: RapidGuardColors.red),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ).then((_) {
      setState(() {
        _callAlertActive = false;
      });
    });
  }

  void _listenForNotifications() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    _notificationSubscription = FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .collection('notifications')
        .orderBy('timestamp', descending: true)
        .snapshots()
        .listen((snapshot) async {
      final newNotifications = snapshot.docs.map((doc) {
        return {
          'id': doc.id,
          ...doc.data(),
        };
      }).toList();

      setState(() {
        _notifications = newNotifications;
      });

      for (var notification in newNotifications) {
        if (notification['read'] == false &&
            (notification['title']?.contains('INCIDENT') == true ||
                notification['title']?.contains('URGENT') == true ||
                notification['title']?.contains('NEW') == true)) {

          final incidentId = notification['incidentId'];
          if (incidentId != null && !_callAlertActive && _currentIncidentId == null) {
            final incidentDoc = await FirebaseFirestore.instance.collection('incidents').doc(incidentId).get();
            if (incidentDoc.exists) {
              final incidentData = incidentDoc.data()!;
              final lat = incidentData['location']?['lat'] ?? 0.0;
              final lng = incidentData['location']?['lng'] ?? 0.0;
              if (lat != 0.0 && lng != 0.0) {
                final locationName = notification['locationAddress'] ?? await _getPlaceNameFromCoordinates(lat, lng);
                _showCallAlert(
                  incidentData['incidentType'] ?? 'Emergency',
                  locationName,
                  incidentId,
                  incidentData,
                  LatLng(lat, lng),
                );
              }
            }
          }

          _bellAnimationController.repeat(reverse: true);
          _showSnackBar('🔔 ${notification['title']}: ${notification['message']}', RapidGuardColors.red);

          await FirebaseFirestore.instance
              .collection('users')
              .doc(user.uid)
              .collection('notifications')
              .doc(notification['id'])
              .update({'read': true});
        }
      }
    });
  }

  Future<void> _findNearbyIncidents() async {
    if (_responderPosition == null) return;

    try {
      final incidents = await FirebaseFirestore.instance
          .collection('incidents')
          .where('status', isEqualTo: 'open')
          .get();

      final nearby = <Map<String, dynamic>>[];

      for (var doc in incidents.docs) {
        final data = doc.data();
        final incidentLat = data['location']?['lat'] ?? 0.0;
        final incidentLng = data['location']?['lng'] ?? 0.0;
        final distance = _calculateDistanceBetween(
            _responderPosition!.latitude,
            _responderPosition!.longitude,
            incidentLat,
            incidentLng
        );
        if (distance <= 10) {
          nearby.add({
            'id': doc.id,
            'data': data,
            'distance': distance,
            'distanceText': _formatDistance(distance),
            'location': LatLng(incidentLat, incidentLng),
          });
        }
      }
      nearby.sort((a, b) => a['distance'].compareTo(b['distance']));
      setState(() => nearbyIncidents = nearby);
    } catch (e) {
      print('Error finding nearby incidents: $e');
    }
  }

  Future<void> _makePhoneCall(String phoneNumber) async {
    final Uri uri = Uri(scheme: 'tel', path: phoneNumber.replaceAll(' ', ''));
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        _showSnackBar('Could not launch phone dialer', RapidGuardColors.red);
      }
    } catch (e) {
      _showSnackBar('Error making call: $e', RapidGuardColors.red);
    }
  }

  double _calculateDistanceBetween(double lat1, double lng1, double lat2, double lng2) {
    const R = 6371;
    final dLat = _toRadians(lat2 - lat1);
    final dLng = _toRadians(lng2 - lng1);
    final a = sin(dLat / 2) * sin(dLat / 2) +
        cos(_toRadians(lat1)) * cos(_toRadians(lat2)) * sin(dLng / 2) * sin(dLng / 2);
    final c = 2 * atan2(sqrt(a), sqrt(1 - a));
    return R * c;
  }

  Future<void> _requestBackup(String incidentId, String backupType, LatLng incidentLocation, Map<String, dynamic> incidentData) async {
    if (_isRequestingBackup) {
      _showSnackBar('Backup already requested. Please wait...', RapidGuardColors.warning);
      return;
    }

    setState(() {
      _isRequestingBackup = true;
    });

    try {
      final responders = await FirebaseFirestore.instance
          .collection('users')
          .where('role', isEqualTo: 'responder')
          .get();

      final currentUser = FirebaseAuth.instance.currentUser;
      final currentUserId = currentUser?.uid;

      int notifiedCount = 0;
      List<Map<String, dynamic>> nearbyResponders = [];

      for (var responder in responders.docs) {
        final responderId = responder.id;
        if (responderId != currentUserId) {
          final responderLat = responder.data()['latitude'] ?? 0.0;
          final responderLng = responder.data()['longitude'] ?? 0.0;

          double distance = _calculateDistanceBetween(
            incidentLocation.latitude,
            incidentLocation.longitude,
            responderLat,
            responderLng,
          );

          if (distance <= 20) {
            nearbyResponders.add({
              'id': responderId,
              'distance': distance,
              'data': responder.data(),
            });
          }
        }
      }

      nearbyResponders.sort((a, b) => a['distance'].compareTo(b['distance']));
      final closestResponders = nearbyResponders.take(5).toList();

      for (var responder in closestResponders) {
        final responderId = responder['id'];
        await FirebaseFirestore.instance
            .collection('users')
            .doc(responderId)
            .collection('notifications')
            .add({
          'title': '🚨 BACKUP REQUESTED',
          'message': '$backupType backup needed at incident location',
          'incidentId': incidentId,
          'backupType': backupType,
          'timestamp': FieldValue.serverTimestamp(),
          'read': false,
          'location': {
            'lat': incidentLocation.latitude,
            'lng': incidentLocation.longitude,
          },
          'locationAddress': incidentData['locationAddress'] ?? _placeName,
        });
        notifiedCount++;
      }

      await FirebaseFirestore.instance.collection('incidents').doc(incidentId).update({
        'backupRequested': true,
        'backupType': backupType,
        'backupRequestedAt': FieldValue.serverTimestamp(),
        'backupRespondersCount': notifiedCount,
      });

      _showSnackBar('✅ $backupType backup requested! $notifiedCount nearby responders notified.', RapidGuardColors.success);
      await _speakNavigation("Backup requested. $notifiedCount responders have been notified.");
    } catch (e) {
      _showSnackBar('Error requesting backup: $e', RapidGuardColors.red);
    } finally {
      setState(() => _isRequestingBackup = false);
    }
  }

  void _showBackupDialog(String incidentId, LatLng incidentLocation, Map<String, dynamic> incidentData) {
    final List<Map<String, dynamic>> backupOptions = [
      {'type': 'RapidGuard Backup', 'icon': Icons.people, 'color': RapidGuardColors.navyLight, 'description': 'Notify nearby responders'},
      {'type': 'Ambulance', 'icon': Icons.local_hospital, 'color': RapidGuardColors.red, 'number': '10177'},
      {'type': 'Police', 'icon': Icons.local_police, 'color': RapidGuardColors.info, 'number': '10111'},
      {'type': 'Fire Department', 'icon': Icons.fire_truck, 'color': RapidGuardColors.warning, 'number': '10177'},
    ];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      backgroundColor: RapidGuardColors.shieldDark,
      builder: (context) => SafeArea(
        child: Container(
          height: MediaQuery.of(context).size.height * 0.5,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: RapidGuardColors.textMuted,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text('Request Backup', style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
              const SizedBox(height: 20),
              Expanded(
                child: ListView(
                  children: backupOptions.map((option) => ListTile(
                    leading: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: (option['color'] as Color).withOpacity(0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(option['icon'] as IconData, color: option['color'] as Color, size: 24),
                    ),
                    title: Text(option['type'] as String, style: GoogleFonts.poppins(fontWeight: FontWeight.w600, color: RapidGuardColors.white)),
                    subtitle: Text(option['description'] as String? ?? 'Emergency service', style: GoogleFonts.poppins(fontSize: 12, color: RapidGuardColors.textGrey)),
                    trailing: option.containsKey('number')
                        ? Icon(Icons.phone, color: RapidGuardColors.success, size: 20)
                        : Icon(Icons.notification_add, color: RapidGuardColors.info, size: 20),
                    onTap: () {
                      Navigator.pop(context);
                      if (option.containsKey('number')) {
                        _makePhoneCall(option['number'] as String);
                      } else {
                        _requestBackup(incidentId, option['type'] as String, incidentLocation, incidentData);
                      }
                    },
                  )).toList(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _viewPhotoFullScreen(String base64Image) async {
    try {
      final bytes = base64Decode(base64Image);
      await showDialog(
        context: context,
        builder: (context) => Dialog(
          backgroundColor: Colors.black,
          insetPadding: EdgeInsets.zero,
          child: Stack(
            children: [
              Center(
                child: InteractiveViewer(
                  minScale: 0.5,
                  maxScale: 4.0,
                  child: Image.memory(
                    bytes,
                    fit: BoxFit.contain,
                    width: double.infinity,
                    height: double.infinity,
                  ),
                ),
              ),
              Positioned(
                top: 40,
                right: 20,
                child: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white, size: 30),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
            ],
          ),
        ),
      );
    } catch (e) {
      _showSnackBar('Error loading image', RapidGuardColors.red);
    }
  }

  Future<void> _addResponderPhoto(String incidentId) async {
    if (_isUploading) {
      _showSnackBar('Please wait, uploading...', RapidGuardColors.warning);
      return;
    }

    try {
      final ImagePicker picker = ImagePicker();
      final XFile? photo = await picker.pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.rear,
        imageQuality: 60,
      );

      if (photo != null && mounted) {
        setState(() => _isUploading = true);
        _showSnackBar('Processing photo...', RapidGuardColors.info);

        final bytes = await photo.readAsBytes();
        final base64Image = base64Encode(bytes);

        final newPhoto = {
          'image': base64Image,
          'timestamp': DateTime.now().toIso8601String(),
          'responderName': responderName,
          'responderId': FirebaseAuth.instance.currentUser?.uid,
        };

        // Add to local state immediately
        setState(() {
          _localPhotos.add(newPhoto);
        });

        // Upload to Firebase in background
        await FirebaseFirestore.instance.collection('incidents').doc(incidentId).update({
          'responderPhotos': FieldValue.arrayUnion([newPhoto]),
        });

        _showSnackBar('📸 Photo saved!', RapidGuardColors.success);
      }
    } catch (e) {
      _showSnackBar('Error: ${e.toString()}', RapidGuardColors.red);
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  Future<void> _addResponderNote(String incidentId) async {
    final TextEditingController noteController = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add Note'),
        backgroundColor: RapidGuardColors.shieldDark,
        content: TextField(
          controller: noteController,
          maxLines: 4,
          style: GoogleFonts.poppins(color: RapidGuardColors.white),
          decoration: InputDecoration(
            hintText: 'Describe actions taken...',
            hintStyle: GoogleFonts.poppins(color: RapidGuardColors.textGrey),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: RapidGuardColors.shieldRim),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: RapidGuardColors.success),
            child: const Text('Add'),
          ),
        ],
      ),
    );

    if (result == true && noteController.text.isNotEmpty && mounted) {
      final newNote = {
        'note': noteController.text,
        'timestamp': DateTime.now().toIso8601String(),
        'responderName': responderName,
        'responderId': FirebaseAuth.instance.currentUser?.uid,
      };

      setState(() {
        _localNotes.add(newNote);
      });

      await FirebaseFirestore.instance.collection('incidents').doc(incidentId).update({
        'responderActions': FieldValue.arrayUnion([newNote]),
      });

      _showSnackBar('📝 Note added', RapidGuardColors.success);
    }
  }

  Future<String> _getPlaceNameFromCoordinates(double lat, double lng) async {
    final cacheKey = '${lat.toStringAsFixed(4)},${lng.toStringAsFixed(4)}';
    if (_placeNameCache.containsKey(cacheKey)) {
      return _placeNameCache[cacheKey]!;
    }

    try {
      final url = 'https://nominatim.openstreetmap.org/reverse?format=json&lat=$lat&lon=$lng&zoom=18&addressdetails=1';
      final response = await http.get(Uri.parse(url), headers: {'User-Agent': 'EmergencyResponderApp/1.0'});

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        String placeName = '';
        if (data['address'] != null) {
          final address = data['address'];
          List<String> parts = [];
          if (address['road'] != null) parts.add(address['road']);
          if (address['suburb'] != null) parts.add(address['suburb']);
          if (address['city'] != null) parts.add(address['city']);
          if (address['town'] != null) parts.add(address['town']);
          placeName = parts.isNotEmpty ? parts.join(', ') : data['display_name']?.split(',').take(3).join(',') ?? 'Location';
        }
        _placeNameCache[cacheKey] = placeName;
        return placeName;
      }
    } catch (e) {
      print('Error getting place name: $e');
    }
    return 'Location found';
  }

  Future<void> _getCurrentLocation() async {
    if (_isLoadingPlaceName) return;

    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) await Geolocator.openLocationSettings();

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();

      Position position = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);

      setState(() {
        responderLat = position.latitude;
        responderLng = position.longitude;
        _responderPosition = LatLng(position.latitude, position.longitude);
        _isLoadingPlaceName = true;
      });

      final placeName = await _getPlaceNameFromCoordinates(position.latitude, position.longitude);
      setState(() {
        _placeName = placeName;
        _isLoadingPlaceName = false;
      });

      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        await FirebaseFirestore.instance.collection('users').doc(user.uid).update({
          'latitude': position.latitude,
          'longitude': position.longitude,
          'lastUpdated': FieldValue.serverTimestamp(),
          'placeName': placeName,
        });
      }

      if (_isLiveTracking && _currentIncidentId != null) {
        await FirebaseFirestore.instance.collection('incidents').doc(_currentIncidentId).update({
          'responderLocation': {
            'lat': position.latitude,
            'lng': position.longitude,
            'timestamp': FieldValue.serverTimestamp(),
          },
        });
      }

      await _findNearbyIncidents();
    } catch (e) {
      print('Error getting location: $e');
    }
  }

  Future<void> _loadResponderData() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      final doc = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
      if (doc.exists) {
        setState(() {
          responderName = doc.data()?['name'] ?? 'Responder';
          responderStatus = doc.data()?['status'] ?? 'available';
          responderLat = doc.data()?['latitude'] ?? -1.286389;
          responderLng = doc.data()?['longitude'] ?? 36.817223;
          _responderPosition = LatLng(responderLat!, responderLng!);
        });
      }
    }
  }

  void _startLocationTracking() {
    _locationTimer = Timer.periodic(const Duration(seconds: 30), (timer) async {
      await _getCurrentLocation();
    });
  }

  Future<void> _loadStats() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final incidentsSnapshot = await FirebaseFirestore.instance
        .collection('incidents')
        .where('assignedResponder', isEqualTo: user.uid)
        .get();

    assignedIncidents = incidentsSnapshot.docs.where((doc) => doc['status'] == 'inProgress').length;
    resolvedToday = incidentsSnapshot.docs.where((doc) {
      final timestamp = doc['resolvedAt'] as Timestamp?;
      if (timestamp == null) return false;
      final today = DateTime.now();
      return doc['status'] == 'resolved' &&
          timestamp.toDate().year == today.year &&
          timestamp.toDate().month == today.month &&
          timestamp.toDate().day == today.day;
    }).length;
    successfulIncidents = incidentsSnapshot.docs.where((doc) => doc['outcome'] == 'successful').length;
    unsuccessfulIncidents = incidentsSnapshot.docs.where((doc) => doc['outcome'] == 'unsuccessful').length;

    setState(() {});
  }

  Future<void> _acceptAssignment(String incidentId, LatLng incidentLocation, Map<String, dynamic> incidentData) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    await FirebaseFirestore.instance.collection('users').doc(user.uid).update({ 'status': 'busy' });
    await FirebaseFirestore.instance.collection('incidents').doc(incidentId).update({
      'status': 'inProgress',
      'assignedResponder': user.uid,
      'responderName': responderName,
      'acceptedAt': FieldValue.serverTimestamp(),
    });

    setState(() {
      responderStatus = 'busy';
      _currentIncidentId = incidentId;
      _currentIncident = incidentData;
      _incidentPosition = incidentLocation;
      _isLiveTracking = true;
      _localPhotos = [];
      _localNotes = [];
    });

    _showSnackBar('✅ Assignment accepted!', RapidGuardColors.success);
    await _speakNavigation("Incident accepted. Navigating to location.");
    _loadStats();

    _incidentSubscription = FirebaseFirestore.instance
        .collection('incidents')
        .doc(incidentId)
        .snapshots()
        .listen((snapshot) {
      if (snapshot.exists && snapshot.data()?['status'] == 'resolved') {
        setState(() {
          _currentIncidentId = null;
          _currentIncident = null;
          _incidentPosition = null;
          _isLiveTracking = false;
          responderStatus = 'available';
          _localPhotos = [];
          _localNotes = [];
        });
        _incidentSubscription?.cancel();
        _loadStats();
        _findNearbyIncidents();
        _speakNavigation("Incident has been resolved. Returning to available status.");
      }
    });

    _showActiveIncidentScreen();
  }

  Future<void> _declineAssignment(String incidentId, String reason) async {
    await FirebaseFirestore.instance.collection('incidents').doc(incidentId).update({
      'updates': FieldValue.arrayUnion([{ 'status': 'declined', 'message': 'Responder declined: $reason' }]),
    });
    _showSnackBar('Assignment declined', RapidGuardColors.warning);
  }

  Future<void> _resolveIncident(String incidentId, bool success, String summary) async {
    if (_localPhotos.isEmpty || _localNotes.isEmpty) {
      _showSnackBar('Please add photos and notes before resolving', RapidGuardColors.warning);
      return;
    }

    final user = FirebaseAuth.instance.currentUser;

    await FirebaseFirestore.instance.collection('incidents').doc(incidentId).update({
      'status': 'resolved',
      'outcome': success ? 'successful' : 'unsuccessful',
      'resolutionSummary': summary,
      'resolvedAt': FieldValue.serverTimestamp(),
      'responderName': responderName,
    });

    if (user != null) {
      await FirebaseFirestore.instance.collection('users').doc(user.uid).update({ 'status': 'available' });
    }
    setState(() {
      responderStatus = 'available';
      _currentIncidentId = null;
      _currentIncident = null;
      _incidentPosition = null;
      _isLiveTracking = false;
      _localPhotos = [];
      _localNotes = [];
    });
    _incidentSubscription?.cancel();
    if (Navigator.canPop(context)) Navigator.pop(context);
    _showSnackBar('Incident marked as ${success ? "✅ Successful" : "❌ Unsuccessful"}', RapidGuardColors.success);
    await _speakNavigation("Incident resolved and marked as ${success ? "successful" : "unsuccessful"}.");
    _loadStats();
    _findNearbyIncidents();
  }

  void _showResolutionDialog(String incidentId) {
    final TextEditingController summaryController = TextEditingController();
    bool isSuccessful = true;
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: RapidGuardColors.shieldDark,
          title: Text('Resolution', style: GoogleFonts.poppins(color: RapidGuardColors.white)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Was the response successful?', style: GoogleFonts.poppins(color: RapidGuardColors.textGreyLight)),
              const SizedBox(height: 12),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => setDialogState(() => isSuccessful = true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isSuccessful ? RapidGuardColors.success : RapidGuardColors.shieldDark,
                    ),
                    child: const Text('Yes'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => setDialogState(() => isSuccessful = false),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: !isSuccessful ? RapidGuardColors.red : RapidGuardColors.shieldDark,
                    ),
                    child: const Text('No'),
                  ),
                ),
              ]),
              const SizedBox(height: 20),
              TextField(
                controller: summaryController,
                maxLines: 3,
                style: GoogleFonts.poppins(color: RapidGuardColors.white),
                decoration: InputDecoration(
                  labelText: 'Summary',
                  hintText: 'Describe the resolution...',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                if (summaryController.text.isNotEmpty) {
                  _resolveIncident(incidentId, isSuccessful, summaryController.text);
                  Navigator.pop(context);
                }
              },
              style: ElevatedButton.styleFrom(backgroundColor: RapidGuardColors.success),
              child: const Text('Submit'),
            ),
          ],
        ),
      ),
    );
  }

  void _showActiveIncidentScreen() {
    if (_currentIncidentId == null || _incidentPosition == null || _responderPosition == null) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      backgroundColor: RapidGuardColors.shieldDark,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.95,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        expand: false,
        builder: (context, scrollController) {
          return StatefulBuilder(
            builder: (context, setModalState) {
              return Container(
                child: Column(
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: RapidGuardColors.textMuted,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text('ACTIVE INCIDENT', style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.bold, color: RapidGuardColors.red)),
                    const SizedBox(height: 8),
                    Text(_currentIncident?['incidentType'] ?? 'Emergency', style: GoogleFonts.poppins(fontSize: 16, color: RapidGuardColors.white)),
                    const SizedBox(height: 16),
                    Expanded(
                      flex: 2,
                      child: ResponsiveMap(
                        startPoint: _responderPosition!,
                        endPoint: _incidentPosition!,
                        showRoute: true,
                        onVoiceInstruction: (instruction) => _speakNavigation(instruction),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: SingleChildScrollView(
                        controller: scrollController,
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: [
                            // Photos section
                            Container(
                              width: double.infinity,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text('Photos (${_localPhotos.length})', style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: RapidGuardColors.textGreyLight)),
                                      if (_isUploading)
                                        const SizedBox(
                                          height: 20,
                                          width: 20,
                                          child: CircularProgressIndicator(strokeWidth: 2),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  if (_localPhotos.isEmpty)
                                    Container(
                                      padding: const EdgeInsets.all(20),
                                      decoration: BoxDecoration(
                                        color: RapidGuardColors.backgroundMid,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Center(
                                        child: Column(
                                          children: [
                                            Icon(Icons.photo_camera, size: 40, color: RapidGuardColors.textGrey),
                                            const SizedBox(height: 8),
                                            Text('No photos yet', style: GoogleFonts.poppins(color: RapidGuardColors.textGrey)),
                                            Text('Tap camera to add evidence', style: GoogleFonts.poppins(fontSize: 12, color: RapidGuardColors.textMuted)),
                                          ],
                                        ),
                                      ),
                                    )
                                  else
                                    SizedBox(
                                      height: 100,
                                      child: ListView.builder(
                                        scrollDirection: Axis.horizontal,
                                        itemCount: _localPhotos.length,
                                        itemBuilder: (context, i) => GestureDetector(
                                          onTap: () => _viewPhotoFullScreen(_localPhotos[i]['image']),
                                          child: Container(
                                            margin: const EdgeInsets.only(right: 8),
                                            child: ClipRRect(
                                              borderRadius: BorderRadius.circular(8),
                                              child: Image.memory(
                                                base64Decode(_localPhotos[i]['image']),
                                                width: 100,
                                                height: 100,
                                                fit: BoxFit.cover,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),

                            // Notes section
                            Container(
                              width: double.infinity,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Notes (${_localNotes.length})', style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: RapidGuardColors.textGreyLight)),
                                  const SizedBox(height: 8),
                                  if (_localNotes.isEmpty)
                                    Container(
                                      padding: const EdgeInsets.all(20),
                                      decoration: BoxDecoration(
                                        color: RapidGuardColors.backgroundMid,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Center(
                                        child: Column(
                                          children: [
                                            Icon(Icons.note, size: 40, color: RapidGuardColors.textGrey),
                                            const SizedBox(height: 8),
                                            Text('No notes yet', style: GoogleFonts.poppins(color: RapidGuardColors.textGrey)),
                                            Text('Tap note to add observations', style: GoogleFonts.poppins(fontSize: 12, color: RapidGuardColors.textMuted)),
                                          ],
                                        ),
                                      ),
                                    )
                                  else
                                    Container(
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: RapidGuardColors.backgroundMid,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: ListView.builder(
                                        shrinkWrap: true,
                                        physics: const NeverScrollableScrollPhysics(),
                                        itemCount: _localNotes.length,
                                        itemBuilder: (context, i) => Padding(
                                          padding: const EdgeInsets.symmetric(vertical: 4),
                                          child: Row(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Icon(Icons.note, size: 16, color: RapidGuardColors.info),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  _localNotes[i]['note'],
                                                  style: GoogleFonts.poppins(fontSize: 12, color: RapidGuardColors.textGreyLight),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),

                            // Distance info
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: RapidGuardColors.info.withOpacity(0.15),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.straighten, color: RapidGuardColors.info, size: 20),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text('Distance', style: GoogleFonts.poppins(fontSize: 11, fontWeight: FontWeight.bold, color: RapidGuardColors.textGreyLight)),
                                        Text(
                                          _formatDistance(_calculateDistanceBetween(
                                            _responderPosition!.latitude, _responderPosition!.longitude,
                                            _incidentPosition!.latitude, _incidentPosition!.longitude,
                                          )),
                                          style: GoogleFonts.poppins(fontSize: 14, color: RapidGuardColors.info, fontWeight: FontWeight.bold),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),

                            // Action buttons
                            Row(
                              children: [
                                Expanded(
                                  child: ElevatedButton.icon(
                                    onPressed: _isUploading ? null : () => _addResponderPhoto(_currentIncidentId!),
                                    icon: Icon(_isUploading ? Icons.hourglass_empty : Icons.camera_alt, size: 18),
                                    label: Text(_isUploading ? 'Processing...' : 'Photo'),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: RapidGuardColors.navyLight,
                                      padding: const EdgeInsets.symmetric(vertical: 12),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: ElevatedButton.icon(
                                    onPressed: () => _addResponderNote(_currentIncidentId!),
                                    icon: const Icon(Icons.note_add, size: 18),
                                    label: const Text('Note'),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: RapidGuardColors.info,
                                      padding: const EdgeInsets.symmetric(vertical: 12),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: ElevatedButton.icon(
                                    onPressed: () => _showBackupDialog(_currentIncidentId!, _incidentPosition!, _currentIncident!),
                                    icon: const Icon(Icons.people, size: 18),
                                    label: const Text('Backup'),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: RapidGuardColors.warning,
                                      padding: const EdgeInsets.symmetric(vertical: 12),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),

                            // Resolve button
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                onPressed: (_localPhotos.isNotEmpty && _localNotes.isNotEmpty && !_isUploading)
                                    ? () => _showResolutionDialog(_currentIncidentId!)
                                    : null,
                                icon: const Icon(Icons.check_circle),
                                label: Text(
                                  (_localPhotos.isNotEmpty && _localNotes.isNotEmpty)
                                      ? 'RESOLVE INCIDENT'
                                      : 'Add ${_localPhotos.isEmpty ? "Photos" : ""}${_localPhotos.isEmpty && _localNotes.isEmpty ? " & " : ""}${_localNotes.isEmpty ? "Notes" : ""} First',
                                  style: GoogleFonts.poppins(fontWeight: FontWeight.bold),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: (_localPhotos.isNotEmpty && _localNotes.isNotEmpty && !_isUploading)
                                      ? RapidGuardColors.success
                                      : RapidGuardColors.textGrey,
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  String _formatDate(dynamic timestamp) {
    if (timestamp == null) return 'Unknown';
    try {
      DateTime date = timestamp is Timestamp ? timestamp.toDate() : timestamp as DateTime;
      return DateFormat('MMM dd, yyyy HH:mm').format(date);
    } catch (e) { return 'Unknown'; }
  }

  String _formatDistance(double km) => km < 1 ? '${(km * 1000).toInt()} m' : '${km.toStringAsFixed(1)} km';
  double _toRadians(double degrees) => degrees * pi / 180;

  void _showSnackBar(String message, Color color) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: color, duration: const Duration(seconds: 2), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _logout() async {
    _locationTimer?.cancel();
    _notificationSubscription?.cancel();
    _incidentSubscription?.cancel();
    await _flutterTts.stop();
    await FirebaseAuth.instance.signOut();
    if (mounted) Navigator.pushReplacementNamed(context, '/');
  }

  @override
  void dispose() {
    _locationTimer?.cancel();
    _notificationSubscription?.cancel();
    _incidentSubscription?.cancel();
    _bellAnimationController.dispose();
    _flutterTts.stop();
    super.dispose();
  }

  // Reports Page
  Widget _buildReportsPage() {
    return FutureBuilder<QuerySnapshot>(
      future: FirebaseFirestore.instance
          .collection('incidents')
          .where('assignedResponder', isEqualTo: FirebaseAuth.instance.currentUser?.uid)
          .where('status', isEqualTo: 'resolved')
          .get(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text('Error: ${snapshot.error}', style: const TextStyle(color: Colors.white)));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        List<IncidentReport> reports = snapshot.data!.docs.map((doc) {
          return IncidentReport.fromMap(doc.id, doc.data() as Map<String, dynamic>);
        }).toList();

        if (_searchQuery.isNotEmpty) {
          reports = reports.where((report) =>
          report.location.toLowerCase().contains(_searchQuery.toLowerCase()) ||
              report.reportedByEmail.toLowerCase().contains(_searchQuery.toLowerCase()) ||
              report.incidentType.toLowerCase().contains(_searchQuery.toLowerCase())
          ).toList();
        }
        if (_filterStatus != 'all') {
          reports = reports.where((report) => report.outcome == _filterStatus).toList();
        }

        if (reports.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.assignment, size: 64, color: RapidGuardColors.textGrey),
                const SizedBox(height: 16),
                Text('No reports', style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
              ],
            ),
          );
        }

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  TextField(
                    style: GoogleFonts.poppins(color: RapidGuardColors.white),
                    decoration: InputDecoration(
                      hintText: 'Search...',
                      hintStyle: GoogleFonts.poppins(color: RapidGuardColors.textGrey),
                      prefixIcon: const Icon(Icons.search, color: RapidGuardColors.textGrey),
                      filled: true,
                      fillColor: RapidGuardColors.shieldDark,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onChanged: (value) => setState(() => _searchQuery = value),
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _buildFilterChip('All', 'all'),
                        const SizedBox(width: 8),
                        _buildFilterChip('Successful', 'successful'),
                        const SizedBox(width: 8),
                        _buildFilterChip('Unsuccessful', 'unsuccessful'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: reports.length,
                itemBuilder: (context, index) {
                  final report = reports[index];
                  return Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    color: RapidGuardColors.shieldDark,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                    child: ExpansionTile(
                      title: Text(report.incidentType, style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
                      subtitle: Text(report.location, style: GoogleFonts.poppins(fontSize: 12, color: RapidGuardColors.textGreyLight)),
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Date: ${DateFormat('MMM dd, yyyy HH:mm').format(report.timestamp)}', style: GoogleFonts.poppins(color: RapidGuardColors.textGreyLight)),
                              const SizedBox(height: 8),
                              Text('Outcome: ${report.outcome}', style: GoogleFonts.poppins(color: report.outcome == 'successful' ? RapidGuardColors.success : RapidGuardColors.red)),
                              const SizedBox(height: 8),
                              Text('Notes:', style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
                              Text(report.notes, style: GoogleFonts.poppins(color: RapidGuardColors.textGreyLight)),
                              if (report.photoUrls.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Text('Photos:', style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
                                const SizedBox(height: 8),
                                SizedBox(
                                  height: 100,
                                  child: ListView.builder(
                                    scrollDirection: Axis.horizontal,
                                    itemCount: report.photoUrls.length,
                                    itemBuilder: (context, i) => GestureDetector(
                                      onTap: () => _viewPhotoFullScreen(report.photoUrls[i]),
                                      child: Padding(
                                        padding: const EdgeInsets.only(right: 8),
                                        child: ClipRRect(
                                          borderRadius: BorderRadius.circular(8),
                                          child: Image.memory(
                                            base64Decode(report.photoUrls[i]),
                                            width: 100,
                                            height: 100,
                                            fit: BoxFit.cover,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildFilterChip(String label, String value) {
    return FilterChip(
      label: Text(label, style: GoogleFonts.poppins(color: _filterStatus == value ? Colors.white : RapidGuardColors.textGrey)),
      selected: _filterStatus == value,
      onSelected: (selected) => setState(() => _filterStatus = value),
      backgroundColor: RapidGuardColors.shieldDark,
      selectedColor: RapidGuardColors.info,
    );
  }

  // My Assignments Page
  Widget _buildMyAssignments() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return const Center(child: Text('Not logged in'));

    return Column(
      children: [
        Container(
          margin: const EdgeInsets.all(16),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            gradient: RapidGuardGradients.shield,
            borderRadius: BorderRadius.circular(15),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Total Assignments', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w600, color: RapidGuardColors.white)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: RapidGuardColors.red,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance
                      .collection('incidents')
                      .where('assignedResponder', isEqualTo: user.uid)
                      .snapshots(),
                  builder: (context, snapshot) {
                    if (!snapshot.hasData) return const Text('0', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold));
                    return Text(
                      '${snapshot.data!.docs.length}',
                      style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
                    );
                  },
                ),
              ),
            ],
          ),
        ),

        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              _buildTimeFilterChip('Today', 'today'),
              const SizedBox(width: 8),
              _buildTimeFilterChip('Week', 'week'),
              const SizedBox(width: 8),
              _buildTimeFilterChip('Month', 'month'),
            ],
          ),
        ),

        const SizedBox(height: 12),

        Expanded(
          child: StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance
                .collection('incidents')
                .where('assignedResponder', isEqualTo: user.uid)
                .snapshots(),
            builder: (context, snapshot) {
              if (snapshot.hasError) return Center(child: Text('Error: ${snapshot.error}'));
              if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());

              var incidents = snapshot.data!.docs.where((doc) {
                final acceptedAt = doc['acceptedAt'] as Timestamp?;
                if (acceptedAt == null) return false;
                final incidentDate = acceptedAt.toDate();
                final now = DateTime.now();

                switch (_timeFilter) {
                  case 'today':
                    return incidentDate.year == now.year &&
                        incidentDate.month == now.month &&
                        incidentDate.day == now.day;
                  case 'week':
                    return incidentDate.isAfter(now.subtract(const Duration(days: 7)));
                  case 'month':
                    return incidentDate.isAfter(now.subtract(const Duration(days: 30)));
                  default:
                    return true;
                }
              }).toList();

              if (incidents.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.assignment, size: 64, color: RapidGuardColors.textGrey),
                      const SizedBox(height: 16),
                      Text('No assignments', style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
                    ],
                  ),
                );
              }

              return ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: incidents.length,
                itemBuilder: (context, index) {
                  final data = incidents[index].data() as Map<String, dynamic>;
                  final status = data['status'];
                  final outcome = data['outcome'];

                  Color statusColor = status == 'inProgress' ? RapidGuardColors.warning : RapidGuardColors.success;
                  String statusText = status == 'inProgress' ? 'IN PROGRESS' : 'RESOLVED';
                  if (status == 'resolved' && outcome == 'unsuccessful') statusColor = RapidGuardColors.red;

                  return Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    color: RapidGuardColors.shieldDark,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: statusColor.withOpacity(0.2),
                        child: Icon(status == 'inProgress' ? Icons.microwave : Icons.check_circle, color: statusColor),
                      ),
                      title: Text(data['incidentType'] ?? 'Unknown', style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
                      subtitle: Text(data['locationAddress'] ?? 'Unknown', style: GoogleFonts.poppins(fontSize: 12, color: RapidGuardColors.textGreyLight)),
                      trailing: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: statusColor.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(statusText, style: GoogleFonts.poppins(fontSize: 10, color: statusColor, fontWeight: FontWeight.bold)),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildTimeFilterChip(String label, String value) {
    return FilterChip(
      label: Text(label, style: GoogleFonts.poppins(color: _timeFilter == value ? Colors.white : RapidGuardColors.textGrey)),
      selected: _timeFilter == value,
      onSelected: (selected) => setState(() => _timeFilter = value),
      backgroundColor: RapidGuardColors.shieldDark,
      selectedColor: RapidGuardColors.info,
    );
  }

  // Dashboard
  Widget _buildDashboard() {
    return RefreshIndicator(
      color: RapidGuardColors.red,
      onRefresh: () async {
        await _findNearbyIncidents();
        await _loadStats();
      },
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: RapidGuardGradients.shield,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: RapidGuardColors.white.withOpacity(0.05),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(Icons.location_on, color: RapidGuardColors.red, size: 28),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Location', style: GoogleFonts.poppins(fontSize: 12, color: RapidGuardColors.textMuted)),
                        const SizedBox(height: 4),
                        _isLoadingPlaceName
                            ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            : Text(_placeName, style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600, color: RapidGuardColors.white)),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.refresh, color: RapidGuardColors.red),
                    onPressed: _getCurrentLocation,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Text('Overview', style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
            const SizedBox(height: 12),
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.1,
              children: [
                _buildStatCard('Nearby', nearbyIncidents.length.toString(), Icons.location_on, RapidGuardColors.warning),
                _buildStatCard('Assigned', assignedIncidents.toString(), Icons.assignment, RapidGuardColors.info),
                _buildStatCard('Resolved', resolvedToday.toString(), Icons.check_circle, RapidGuardColors.success),
                _buildStatCard('Status', responderStatus?.toUpperCase() ?? 'UNKNOWN', Icons.circle, responderStatus == 'available' ? RapidGuardColors.success : RapidGuardColors.warning),
              ],
            ),
            const SizedBox(height: 20),
            Text('Nearby Incidents', style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
            const SizedBox(height: 12),
            nearbyIncidents.isEmpty
                ? Center(child: Text('No nearby incidents', style: GoogleFonts.poppins(color: RapidGuardColors.textGrey)))
                : ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: nearbyIncidents.length > 3 ? 3 : nearbyIncidents.length,
              itemBuilder: (context, index) {
                final incident = nearbyIncidents[index];
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  color: RapidGuardColors.shieldDark,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                  child: ListTile(
                    leading: const Icon(Icons.warning, color: RapidGuardColors.red),
                    title: Text(incident['data']['incidentType'] ?? 'Incident', style: GoogleFonts.poppins(color: RapidGuardColors.white)),
                    subtitle: Text('${incident['distanceText']} away', style: GoogleFonts.poppins(color: RapidGuardColors.textGrey)),
                    trailing: ElevatedButton(
                      onPressed: () => _acceptAssignment(
                        incident['id'],
                        incident['location'],
                        incident['data'],
                      ),
                      style: ElevatedButton.styleFrom(backgroundColor: RapidGuardColors.success),
                      child: const Text('Accept'),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatCard(String title, String value, IconData icon, Color color) => Card(
    color: RapidGuardColors.shieldDark,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
    child: Container(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 32, color: color),
          const SizedBox(height: 8),
          Text(value, style: GoogleFonts.poppins(fontSize: 24, fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
          Text(title, style: GoogleFonts.poppins(color: RapidGuardColors.textGrey, fontSize: 12), textAlign: TextAlign.center),
        ],
      ),
    ),
  );

  Widget _buildPerformance() {
    final total = successfulIncidents + unsuccessfulIncidents;
    final successRate = total > 0 ? (successfulIncidents / total * 100).toInt() : 0;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Text('Performance', style: GoogleFonts.poppins(fontSize: 24, fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
          const SizedBox(height: 20),
          Card(
            color: RapidGuardColors.shieldDark,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Text('Success Rate', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w600, color: RapidGuardColors.textGreyLight)),
                  const SizedBox(height: 16),
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox(
                        height: 120,
                        width: 120,
                        child: CircularProgressIndicator(
                          value: total > 0 ? successfulIncidents / total : 0,
                          strokeWidth: 12,
                          backgroundColor: RapidGuardColors.red.withOpacity(0.2),
                          valueColor: const AlwaysStoppedAnimation<Color>(RapidGuardColors.success),
                        ),
                      ),
                      Text('$successRate%', style: GoogleFonts.poppins(fontSize: 28, fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _buildStatSmall('Successful', successfulIncidents.toString(), RapidGuardColors.success),
                      _buildStatSmall('Unsuccessful', unsuccessfulIncidents.toString(), RapidGuardColors.red),
                      _buildStatSmall('Total', total.toString(), RapidGuardColors.info),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatSmall(String label, String value, Color color) => Column(
    children: [
      Text(value, style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.bold, color: color)),
      Text(label, style: GoogleFonts.poppins(color: RapidGuardColors.textGrey, fontSize: 11)),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: RapidGuardColors.backgroundDark,
      appBar: AppBar(
        title: RichText(
          text: TextSpan(
            children: [
              TextSpan(text: 'Rapid', style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.w800, color: RapidGuardColors.white)),
              TextSpan(text: 'Guard', style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.w800, color: RapidGuardColors.red)),
            ],
          ),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          Stack(
            children: [
              AnimatedBuilder(
                animation: _bellAnimation,
                builder: (context, child) {
                  return Transform.scale(
                    scale: 1 + _bellAnimation.value * 0.2,
                    child: IconButton(
                      icon: Icon(
                        Icons.notifications,
                        color: _bellAnimationController.isAnimating ? RapidGuardColors.red : RapidGuardColors.white,
                      ),
                      onPressed: () {
                        showDialog(
                          context: context,
                          builder: (context) => AlertDialog(
                            backgroundColor: RapidGuardColors.shieldDark,
                            title: Text('Notifications', style: GoogleFonts.poppins(color: RapidGuardColors.white)),
                            content: Container(
                              height: 300,
                              child: _notifications.isEmpty
                                  ? Center(child: Text('No notifications', style: GoogleFonts.poppins(color: RapidGuardColors.textGrey)))
                                  : ListView.builder(
                                itemCount: _notifications.length,
                                itemBuilder: (context, index) => ListTile(
                                  title: Text(_notifications[index]['title'] ?? '', style: GoogleFonts.poppins(color: RapidGuardColors.white)),
                                  subtitle: Text(_notifications[index]['message'] ?? '', style: GoogleFonts.poppins(color: RapidGuardColors.textGrey)),
                                ),
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(context),
                                child: const Text('Close'),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
              if (_notifications.where((n) => n['read'] == false).isNotEmpty)
                Positioned(
                  right: 8,
                  top: 8,
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: RapidGuardColors.red,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                    child: Text(
                      '${_notifications.where((n) => n['read'] == false).length}',
                      style: const TextStyle(color: Colors.white, fontSize: 10),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
            ],
          ),
          Container(
            margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: responderStatus == 'busy' ? RapidGuardColors.warning : RapidGuardColors.white.withOpacity(0.1),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(children: [
              Container(width: 8, height: 8, decoration: BoxDecoration(color: responderStatus == 'available' ? RapidGuardColors.success : RapidGuardColors.warning, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Text(responderStatus?.toUpperCase() ?? 'AVAILABLE', style: GoogleFonts.poppins(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
            ]),
          ),
          IconButton(icon: const Icon(Icons.logout), onPressed: _logout),
        ],
      ),
      body: _currentIncidentId != null && responderStatus == 'busy'
          ? Container(
        decoration: BoxDecoration(gradient: RapidGuardGradients.background),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CircularProgressIndicator(color: RapidGuardColors.red),
              const SizedBox(height: 20),
              Text(
                'Active Incident',
                style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.bold, color: RapidGuardColors.white),
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: _showActiveIncidentScreen,
                icon: const Icon(Icons.map),
                label: const Text('View Incident'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: RapidGuardColors.info,
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                ),
              ),
            ],
          ),
        ),
      )
          : IndexedStack(
        index: _selectedIndex,
        children: [
          _buildDashboard(),
          _buildMyAssignments(),
          _buildPerformance(),
          _buildReportsPage(),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        type: BottomNavigationBarType.fixed,
        backgroundColor: RapidGuardColors.shieldDark,
        selectedItemColor: RapidGuardColors.red,
        unselectedItemColor: RapidGuardColors.textGrey,
        currentIndex: _selectedIndex,
        onTap: (index) => setState(() => _selectedIndex = index),
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Home'),
          BottomNavigationBarItem(icon: Icon(Icons.assignment), label: 'Jobs'),
          BottomNavigationBarItem(icon: Icon(Icons.assessment), label: 'Stats'),
          BottomNavigationBarItem(icon: Icon(Icons.report), label: 'Reports'),
        ],
      ),
    );
  }
}