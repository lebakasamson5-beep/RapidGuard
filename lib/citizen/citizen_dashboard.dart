import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import '../services/incident_service.dart';
import '../services/location_service.dart';
import 'incident_model.dart';

// ── RapidGuard Color System ────────────────────────────────────────────────
class RapidGuardColors {
  static const backgroundDark   = Color(0xFF060E20);
  static const backgroundMid    = Color(0xFF0D1B3D);
  static const shieldDark       = Color(0xFF0A1628);
  static const shieldMid        = Color(0xFF112244);
  static const shieldRim        = Color(0xFF1A3A6E);
  static const navyLight        = Color(0xFF1A3464);
  static const outerEdge        = Color(0xFF03070F);

  static const red              = Color(0xFFE63946);
  static const redHot           = Color(0xFFFF4D5A);
  static const redLight         = Color(0xFFFF6B6B);
  static const redDark          = Color(0xFFB02730);

  static const white            = Color(0xFFFFFFFF);
  static const white70          = Color(0xB3FFFFFF);
  static const textGrey         = Color(0xFF8A9BBF);
  static const textGreyLight    = Color(0xFFC5CFE8);
  static const textMuted        = Color(0x66FFFFFF);

  static const success          = Color(0xFF2ECC71);
  static const warning          = Color(0xFFF39C12);
  static const ringColor        = Color(0xFF1A4080);
  static const blue             = Color(0xFF1E88E5);  // Added for responder car
  static const navy             = Color(0xFF0D47A1);  // Added for info
}

// ── Gradients ──────────────────────────────────────────────────────────────
class RapidGuardGradients {
  static const background = RadialGradient(
    center: Alignment.center,
    radius: 1.0,
    colors: [Color(0xFF0D1B3D), Color(0xFF060E20)],
    stops: [0.0, 0.70],
  );

  static const shield = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF1A3464), Color(0xFF0A1628), Color(0xFF060E1A)],
    stops: [0.0, 0.60, 1.0],
  );

  static const sosButton = RadialGradient(
    center: Alignment(-0.24, -0.36),
    radius: 0.85,
    colors: [Color(0xFFFF6B6B), Color(0xFFE63946), Color(0xFFB02730)],
    stops: [0.0, 0.50, 1.0],
  );
}

// ─── Emergency Service Types ────────────────────────────────────────────────
class _EmergencyType {
  final String name;
  final IconData icon;
  final int risk;
  final Color bg;
  final Color color;
  final String description;
  final bool requireCurrentLocation;
  const _EmergencyType(
      this.name,
      this.icon,
      this.risk,
      this.bg,
      this.color,
      this.description,
      this.requireCurrentLocation,
      );
}

final List<_EmergencyType> _emergencyTypes = [
  _EmergencyType('Crime', Icons.gavel, 4, RapidGuardColors.shieldDark.withOpacity(0.5), RapidGuardColors.warning, 'Report criminal activity or suspicious behavior', false),
  _EmergencyType('Accident', Icons.car_crash, 3, RapidGuardColors.shieldDark.withOpacity(0.5), RapidGuardColors.textGreyLight, 'Vehicle collision or injury accident', true),
  _EmergencyType('Fire', Icons.local_fire_department, 5, RapidGuardColors.shieldDark.withOpacity(0.5), RapidGuardColors.red, 'Fire outbreak or burning emergency', false),
  _EmergencyType('Medical', Icons.medical_services, 4, RapidGuardColors.shieldDark.withOpacity(0.5), RapidGuardColors.success, 'Health emergency or injury requiring medical attention', false),
];

// ─── Safety Tips Data ───────────────────────────────────────────────────────
final List<Map<String, String>> _safetyTips = [
  {'title': 'Stay Aware', 'description': 'Always be aware of your surroundings and trust your instincts.', 'icon': '👁️'},
  {'title': 'Emergency Contacts', 'description': 'Keep emergency contacts saved and accessible on your phone.', 'icon': '📞'},
  {'title': 'Safe Routes', 'description': 'Plan your route and share your location with trusted contacts.', 'icon': '🗺️'},
  {'title': 'Emergency Kit', 'description': 'Keep a basic emergency kit at home and in your car.', 'icon': '🎒'},
  {'title': 'Stay Calm', 'description': 'In an emergency, stay calm and assess the situation before acting.', 'icon': '🧘'},
  {'title': 'Know Exits', 'description': 'Always identify emergency exits when entering buildings.', 'icon': '🚪'},
];

// ─── Main Widget ─────────────────────────────────────────────────────────────
class CitizenDashboard extends StatefulWidget {
  const CitizenDashboard({super.key});

  @override
  State<CitizenDashboard> createState() => _CitizenDashboardState();
}

class _CitizenDashboardState extends State<CitizenDashboard>
    with SingleTickerProviderStateMixin {

  // Navigation
  int _currentIndex = 0;

  // Incident Filter for Incidents Tab
  String _incidentFilter = 'All';
  final List<String> _incidentFilters = ['All', 'Fire', 'Medical', 'Crime', 'Accident'];

  // SOS
  final IncidentService _incidentService = IncidentService();
  _EmergencyType? _selectedEmergency;
  bool _sending = false;
  List<IncidentModel> _incidents = [];
  bool _isProfileComplete = false;
  bool _isLoadingProfile = true;
  bool _isLoadingLocation = false;

  // Flag to check if user has an open OR in-progress incident
  bool _hasActiveIncident = false;

  // Animation
  late AnimationController _pulseController;
  late Animation<double> _pulseAnim;
  late Animation<double> _pulseRing1Anim;
  late Animation<double> _pulseRing2Anim;
  late Animation<double> _pulseRing3Anim;

  // Search & Filter
  String _searchQuery = '';
  String _filterStatus = 'All';
  final _searchCtrl = TextEditingController();

  // Profile data - stored locally and synced with Firebase
  String _name = '';
  String _surname = '';
  String _province = '';
  String _town = '';
  String _address = '';
  String _suburb = '';
  GeoPoint? _savedLocation;

  // Controllers for profile form - KEEP them to prevent data loss
  TextEditingController? _nameCtrl;
  TextEditingController? _surnameCtrl;
  TextEditingController? _provinceCtrl;
  TextEditingController? _townCtrl;
  TextEditingController? _addressCtrl;
  TextEditingController? _suburbCtrl;

  // Map for Maps Tab
  LatLng? _currentPosition;
  LatLng? _nearestIncidentPosition;
  List<Marker> _mapMarkers = [];
  double? _estimatedArrivalTime;
  Timer? _locationTimer;

  // Responder location tracking
  LatLng? _responderPosition;
  List<LatLng> _responderRoutePoints = [];
  bool _isLoadingRoute = false;
  Timer? _responderTrackingTimer;
  String? _assignedIncidentId;

  @override
  void initState() {
    super.initState();
    _setupPulse();
    _loadIncidents();
    _checkProfileCompletion();
    _getCurrentLocationForMap();
    _startLocationTracking();
    _checkForActiveIncident();
    _startResponderTracking();
  }

  void _setupPulse() {
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat(reverse: true);
    _pulseAnim = Tween<double>(begin: 1.0, end: 1.08).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
    _pulseRing1Anim = Tween<double>(begin: 1.0, end: 1.25).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeOut),
    );
    _pulseRing2Anim = Tween<double>(begin: 1.0, end: 1.45).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeOut),
    );
    _pulseRing3Anim = Tween<double>(begin: 1.0, end: 1.65).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeOut),
    );
  }

  void _startLocationTracking() {
    _locationTimer = Timer.periodic(const Duration(seconds: 10), (timer) {
      _getCurrentLocationForMap();
      _findNearestIncident();
    });
  }

  void _startResponderTracking() {
    _responderTrackingTimer = Timer.periodic(const Duration(seconds: 5), (timer) {
      _trackResponderLocation();
    });
  }

  Future<void> _trackResponderLocation() async {
    if (_assignedIncidentId == null && _hasActiveIncident) {
      // Check if there's an assigned responder for the active incident
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        final incidents = await FirebaseFirestore.instance
            .collection('incidents')
            .where('userId', isEqualTo: user.uid)
            .where('status', whereIn: ['inprogress', 'assigned'])
            .get();

        if (incidents.docs.isNotEmpty) {
          final incident = incidents.docs.first;
          final assignedResponder = incident['assignedResponder'];
          if (assignedResponder != null) {
            _assignedIncidentId = incident.id;
          }
        }
      }
    }

    if (_assignedIncidentId != null) {
      // Get responder's live location
      final responders = await FirebaseFirestore.instance
          .collection('users')
          .where('role', isEqualTo: 'responder')
          .get();

      for (var responder in responders.docs) {
        final responderLat = responder.data()['latitude'];
        final responderLng = responder.data()['longitude'];
        if (responderLat != null && responderLng != null) {
          setState(() {
            _responderPosition = LatLng(responderLat, responderLng);
          });
          await _fetchResponderRoute();
          break;
        }
      }
    }
  }

  Future<void> _fetchResponderRoute() async {
    if (_responderPosition == null || _nearestIncidentPosition == null) return;

    setState(() {
      _isLoadingRoute = true;
    });

    try {
      final url = 'https://router.project-osrm.org/route/v1/driving/${_responderPosition!.longitude},${_responderPosition!.latitude};${_nearestIncidentPosition!.longitude},${_nearestIncidentPosition!.latitude}?overview=full&geometries=geojson';

      final response = await http.get(Uri.parse(url));

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['routes'] != null && data['routes'].isNotEmpty) {
          final geometry = data['routes'][0]['geometry'];
          final coordinates = geometry['coordinates'] as List;

          _responderRoutePoints = coordinates.map((coord) {
            return LatLng(coord[1], coord[0]);
          }).toList();

          // Calculate estimated arrival time
          final distance = _calculateDistance(
              _responderPosition!.latitude,
              _responderPosition!.longitude,
              _nearestIncidentPosition!.latitude,
              _nearestIncidentPosition!.longitude
          );
          final estimatedMinutes = (distance / 40) * 60; // Assuming 40 km/h average
          setState(() {
            _estimatedArrivalTime = estimatedMinutes;
          });
        }
      }
    } catch (e) {
      print('Error fetching responder route: $e');
    } finally {
      setState(() {
        _isLoadingRoute = false;
      });
    }
  }

  Future<void> _getCurrentLocationForMap() async {
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) await Geolocator.openLocationSettings();

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();

      Position position = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);

      setState(() {
        _currentPosition = LatLng(position.latitude, position.longitude);
      });

      _updateMapMarkers();
    } catch (e) {
      print('Error getting location for map: $e');
      setState(() {
        _currentPosition = const LatLng(-1.286389, 36.817223);
      });
    }
  }

  Future<void> _findNearestIncident() async {
    try {
      final incidents = await FirebaseFirestore.instance
          .collection('incidents')
          .where('status', isEqualTo: 'open')
          .get();

      if (_currentPosition == null) return;

      double minDistance = double.infinity;
      LatLng? nearestLocation;
      String? nearestIncidentId;

      for (var doc in incidents.docs) {
        final data = doc.data();
        final lat = data['location']?['lat'] ?? 0.0;
        final lng = data['location']?['lng'] ?? 0.0;

        if (lat != 0.0 && lng != 0.0) {
          final distance = _calculateDistance(
              _currentPosition!.latitude,
              _currentPosition!.longitude,
              lat,
              lng
          );

          if (distance < minDistance) {
            minDistance = distance;
            nearestLocation = LatLng(lat, lng);
            nearestIncidentId = doc.id;

            // Check if this incident has an assigned responder
            final assignedResponder = data['assignedResponder'];
            if (assignedResponder != null) {
              _assignedIncidentId = nearestIncidentId;
            }
          }
        }
      }

      setState(() {
        _nearestIncidentPosition = nearestLocation;
      });

      // Calculate estimated arrival time based on distance
      if (nearestLocation != null && _currentPosition != null) {
        final distance = _calculateDistance(
            _currentPosition!.latitude,
            _currentPosition!.longitude,
            nearestLocation.latitude,
            nearestLocation.longitude
        );
        final estimatedMinutes = (distance / 40) * 60; // 40 km/h average speed
        setState(() {
          _estimatedArrivalTime = estimatedMinutes;
        });
      }

      _updateMapMarkers();
    } catch (e) {
      print('Error finding nearest incident: $e');
    }
  }

  double _calculateDistance(double lat1, double lng1, double lat2, double lng2) {
    const R = 6371;
    final dLat = _toRadians(lat2 - lat1);
    final dLng = _toRadians(lng2 - lng1);
    final a = sin(dLat / 2) * sin(dLat / 2) +
        cos(_toRadians(lat1)) * cos(_toRadians(lat2)) * sin(dLng / 2) * sin(dLng / 2);
    final c = 2 * atan2(sqrt(a), sqrt(1 - a));
    return R * c;
  }

  double _toRadians(double degrees) => degrees * pi / 180;

  void _updateMapMarkers() {
    setState(() {
      _mapMarkers.clear();

      if (_currentPosition != null) {
        _mapMarkers.add(
          Marker(
            point: _currentPosition!,
            width: 50,
            height: 50,
            child: Container(
              decoration: BoxDecoration(
                color: RapidGuardColors.success,
                shape: BoxShape.circle,
                border: Border.all(color: RapidGuardColors.white, width: 2),
                boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 4)],
              ),
              child: const Icon(Icons.my_location, color: Colors.white, size: 24),
            ),
          ),
        );
      }

      if (_nearestIncidentPosition != null) {
        _mapMarkers.add(
          Marker(
            point: _nearestIncidentPosition!,
            width: 60,
            height: 60,
            child: Container(
              decoration: BoxDecoration(
                color: RapidGuardColors.red,
                shape: BoxShape.circle,
                border: Border.all(color: RapidGuardColors.white, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: RapidGuardColors.red.withOpacity(0.6),
                    blurRadius: 12,
                    spreadRadius: 4,
                  ),
                ],
              ),
              child: const Icon(Icons.location_on, color: Colors.white, size: 28),
            ),
          ),
        );
      }

      // Add responder car marker if available - using blue color
      if (_responderPosition != null && _hasActiveIncident) {
        _mapMarkers.add(
          Marker(
            point: _responderPosition!,
            width: 50,
            height: 50,
            child: Container(
              decoration: BoxDecoration(
                color: RapidGuardColors.blue,
                shape: BoxShape.circle,
                border: Border.all(color: RapidGuardColors.white, width: 2),
                boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 4)],
              ),
              child: const Icon(Icons.directions_car, color: Colors.white, size: 24),
            ),
          ),
        );
      }
    });
  }

  Future<void> _checkProfileCompletion() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();

      if (doc.exists) {
        final data = doc.data() as Map<String, dynamic>;
        setState(() {
          _isProfileComplete = data['profileCompleted'] ?? false;
          _name = data['Name'] ?? '';
          _surname = data['Surname'] ?? '';
          _province = data['Province'] ?? '';
          _town = data['Town'] ?? '';
          _address = data['address'] ?? '';
          _suburb = data['suburb'] ?? '';
          _savedLocation = data['current location'] as GeoPoint?;
          _isLoadingProfile = false;
        });

        // Initialize controllers with existing data
        _initializeControllers();
      } else {
        setState(() {
          _isProfileComplete = false;
          _isLoadingProfile = false;
        });
        _initializeControllers();
      }
    } catch (e) {
      print('Error checking profile: $e');
      setState(() {
        _isProfileComplete = false;
        _isLoadingProfile = false;
      });
      _initializeControllers();
    }
  }

  void _initializeControllers() {
    _nameCtrl = TextEditingController(text: _name);
    _surnameCtrl = TextEditingController(text: _surname);
    _provinceCtrl = TextEditingController(text: _province);
    _townCtrl = TextEditingController(text: _town);
    _addressCtrl = TextEditingController(text: _address);
    _suburbCtrl = TextEditingController(text: _suburb);
  }

  /// Checks if the current user has any open OR in-progress incident
  Future<void> _checkForActiveIncident() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      final querySnapshot = await FirebaseFirestore.instance
          .collection('incidents')
          .where('userId', isEqualTo: user.uid)
          .where('status', whereIn: ['open', 'inprogress', 'assigned'])
          .get();

      setState(() {
        _hasActiveIncident = querySnapshot.docs.isNotEmpty;
        if (_hasActiveIncident && querySnapshot.docs.isNotEmpty) {
          _assignedIncidentId = querySnapshot.docs.first.id;
        }
      });
    } catch (e) {
      print('Error checking for active incident: $e');
      setState(() {
        _hasActiveIncident = false;
      });
    }
  }

  Future<void> _saveProfileToDatabase(Map<String, dynamic> profileData) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
      'Name': profileData['Name'],
      'Surname': profileData['Surname'],
      'Province': profileData['Province'],
      'Town': profileData['Town'],
      'address': profileData['address'],
      'suburb': profileData['suburb'],
      'profileCompleted': true,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  void _loadIncidents() {
    _incidentService.getUserIncidents().listen((list) {
      if (mounted) {
        setState(() => _incidents = list);
        _checkForActiveIncident();
      }
    });
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _searchCtrl.dispose();
    _locationTimer?.cancel();
    _responderTrackingTimer?.cancel();
    _nameCtrl?.dispose();
    _surnameCtrl?.dispose();
    _provinceCtrl?.dispose();
    _townCtrl?.dispose();
    _addressCtrl?.dispose();
    _suburbCtrl?.dispose();
    super.dispose();
  }

  List<IncidentModel> get _filteredIncidents {
    var list = _incidents;

    if (_incidentFilter != 'All') {
      list = list.where((i) => i.incidentType == _incidentFilter).toList();
    }

    if (_filterStatus != 'All') {
      list = list.where((i) => i.status == _filterStatus.toLowerCase()).toList();
    }

    if (_searchQuery.isNotEmpty) {
      final q = _searchQuery.toLowerCase();
      list = list.where((i) => i.incidentType.toLowerCase().contains(q) || i.id.toLowerCase().contains(q)).toList();
    }

    return list;
  }

  // ─── SOS Methods ─────────────────────────────────────────────────────────
  Future<void> _showSOSBottomSheet() async {
    if (_hasActiveIncident) {
      _showActiveIncidentWarning();
      return;
    }

    HapticFeedback.heavyImpact();

    final selected = await showModalBottomSheet<_EmergencyType>(
      context: context,
      isScrollControlled: true,
      backgroundColor: RapidGuardColors.shieldDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => Container(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        decoration: BoxDecoration(
          gradient: RapidGuardGradients.shield,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: RapidGuardColors.textMuted,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 20),
            const Row(
              children: [
                Icon(Icons.emergency, color: RapidGuardColors.red, size: 24),
                SizedBox(width: 12),
                Text(
                  'Emergency SOS',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: RapidGuardColors.white,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Select the type of emergency to alert responders immediately',
              style: TextStyle(fontSize: 13, color: RapidGuardColors.textGrey),
            ),
            const SizedBox(height: 24),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1.3,
              ),
              itemCount: _emergencyTypes.length,
              itemBuilder: (context, index) {
                final emergency = _emergencyTypes[index];
                return _EmergencyServiceCard(
                  emergency: emergency,
                  onTap: () => Navigator.pop(context, emergency),
                );
              },
            ),
            const SizedBox(height: 16),
            TextButton(
              onPressed: () => Navigator.pop(context, null),
              style: TextButton.styleFrom(
                foregroundColor: RapidGuardColors.textGrey,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );

    if (selected != null) {
      _selectedEmergency = selected;
      _proceedWithSOS();
    }
  }

  void _showActiveIncidentWarning() {
    showModalBottomSheet(
      context: context,
      backgroundColor: RapidGuardColors.shieldDark,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 40, height: 4, decoration: BoxDecoration(color: RapidGuardColors.textMuted, borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 20),
            Icon(Icons.warning_amber_rounded, color: RapidGuardColors.warning, size: 48),
            const SizedBox(height: 14),
            const Text(
              'Active Incident In Progress',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: RapidGuardColors.white),
            ),
            const SizedBox(height: 8),
            const Text(
              'You already have an open or in-progress incident. Please wait for it to be resolved before reporting a new one.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: RapidGuardColors.textGrey, height: 1.5),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(context),
                style: ElevatedButton.styleFrom(
                  backgroundColor: RapidGuardColors.red,
                  foregroundColor: RapidGuardColors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
                child: const Text('Got it', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _proceedWithSOS() async {
    if (_selectedEmergency == null) return;

    final requiresCurrentOnly = _selectedEmergency!.requireCurrentLocation;

    String? locationType;

    if (requiresCurrentOnly) {
      locationType = 'current';
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Accident reports require your current location'),
            backgroundColor: RapidGuardColors.red,
            duration: Duration(seconds: 2),
          ),
        );
      }
    } else {
      locationType = await _showLocationTypeDialog();
      if (locationType == null) {
        _selectedEmergency = null;
        return;
      }
    }

    final confirmed = await _showConfirmSheet();
    if (!confirmed) {
      _selectedEmergency = null;
      return;
    }

    setState(() => _sending = true);

    try {
      _showProgressSheet();

      String locationAddress;
      Map<String, double> locMap;

      if (locationType == 'current') {
        setState(() => _isLoadingLocation = true);

        final loc = await LocationService.getCurrentLocation();

        setState(() => _isLoadingLocation = false);

        locMap = {
          'lat': loc['latitude'] as double,
          'lng': loc['longitude'] as double,
        };
        locationAddress = loc['address'];

        final user = FirebaseAuth.instance.currentUser;
        if (user != null) {
          await FirebaseFirestore.instance.collection('users').doc(user.uid).update({
            'current location': GeoPoint(loc['latitude'], loc['longitude']),
          });
          setState(() {
            _savedLocation = GeoPoint(loc['latitude'], loc['longitude']);
          });
        }
      } else {
        if (_address.isEmpty) {
          if (mounted) Navigator.of(context).pop();
          setState(() => _sending = false);
          _showInfoSheet(
            icon: Icons.location_off,
            iconColor: RapidGuardColors.red,
            title: 'No Saved Location',
            message: 'Please save your home address in your profile first.',
          );
          _selectedEmergency = null;
          return;
        }
        locMap = {
          'lat': -1.286389,
          'lng': 36.817223,
        };
        locationAddress = '$_address, $_suburb, $_town, $_province';
      }

      final emergency = _selectedEmergency!;

      final incidentId = await _incidentService.createIncident(
        incidentType: emergency.name,
        riskScore: emergency.risk,
        location: locMap,
        description: 'Emergency SOS alert from citizen',
        priority: emergency.risk >= 4 ? 'critical' : 'normal',
        locationAddress: locationAddress,
      );

      if (mounted) Navigator.of(context).pop();

      setState(() {
        _selectedEmergency = null;
        _sending = false;
        _hasActiveIncident = true;
      });

      await _showSuccessSheet(incidentId, emergency.name);
    } catch (e) {
      print('Error sending SOS: $e');
      if (mounted) Navigator.of(context).pop();
      setState(() {
        _selectedEmergency = null;
        _sending = false;
      });
      _showInfoSheet(
        icon: Icons.error_outline,
        iconColor: RapidGuardColors.red,
        title: 'Failed to Send',
        message: 'Could not send SOS. Please check your connection.\n\nError: $e',
      );
    }
  }

  Future<String?> _showLocationTypeDialog() async {
    return await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return AlertDialog(
          backgroundColor: RapidGuardColors.shieldDark,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('Choose Location', style: TextStyle(color: RapidGuardColors.white)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.my_location, color: RapidGuardColors.red),
                title: const Text('Current Location', style: TextStyle(color: RapidGuardColors.white)),
                subtitle: const Text('Use your real-time GPS location', style: TextStyle(color: RapidGuardColors.textGrey)),
                onTap: () => Navigator.pop(context, 'current'),
              ),
              const Divider(color: RapidGuardColors.textMuted),
              ListTile(
                leading: const Icon(Icons.home, color: RapidGuardColors.success),
                title: const Text('Home Location', style: TextStyle(color: RapidGuardColors.white)),
                subtitle: Text(_address.isNotEmpty ? _address : 'Saved home address', style: const TextStyle(color: RapidGuardColors.textGrey)),
                onTap: () => Navigator.pop(context, 'home'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, null),
              child: const Text('Cancel', style: TextStyle(color: RapidGuardColors.textGrey)),
            ),
          ],
        );
      },
    );
  }

  Future<bool> _showConfirmSheet() async {
    final emergency = _selectedEmergency!;
    return await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: RapidGuardColors.shieldDark,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 40, height: 4, decoration: BoxDecoration(color: RapidGuardColors.textMuted, borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 20),
            const Text('Confirm SOS Alert', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: RapidGuardColors.white)),
            const SizedBox(height: 4),
            const Text('This will alert emergency responders immediately.', style: TextStyle(fontSize: 13, color: RapidGuardColors.textGrey), textAlign: TextAlign.center),
            const SizedBox(height: 20),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: emergency.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: emergency.color.withOpacity(0.3))),
              child: Row(
                children: [
                  Icon(emergency.icon, color: emergency.color, size: 20),
                  const SizedBox(width: 8),
                  Text(emergency.name, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: emergency.color)),
                  const Spacer(),
                  Text('Risk ${emergency.risk}/5', style: const TextStyle(fontSize: 12, color: RapidGuardColors.textGrey)),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context, false), style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13), side: const BorderSide(color: RapidGuardColors.textMuted)), child: const Text('Cancel', style: TextStyle(color: RapidGuardColors.textGrey)))),
                const SizedBox(width: 10),
                Expanded(flex: 2, child: ElevatedButton(onPressed: () => Navigator.pop(context, true), style: ElevatedButton.styleFrom(backgroundColor: RapidGuardColors.red, foregroundColor: RapidGuardColors.white, padding: const EdgeInsets.symmetric(vertical: 13)), child: const Text('Send SOS', style: TextStyle(fontWeight: FontWeight.w600)))),
              ],
            ),
          ],
        ),
      ),
    ) ?? false;
  }

  void _showProgressSheet() {
    showModalBottomSheet(
      context: context,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: RapidGuardColors.shieldDark,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 48),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 40, height: 4, decoration: BoxDecoration(color: RapidGuardColors.textMuted, borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 32),
            const CircularProgressIndicator(color: RapidGuardColors.red, strokeWidth: 2.5),
            const SizedBox(height: 20),
            const Text('Sending SOS Alert…', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: RapidGuardColors.white)),
            const SizedBox(height: 6),
            const Text('Alerting responders', style: TextStyle(fontSize: 13, color: RapidGuardColors.textGrey)),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  Future<void> _showSuccessSheet(String incidentId, String emergencyType) async {
    await showModalBottomSheet(
      context: context,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: RapidGuardColors.shieldDark,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 40, height: 4, decoration: BoxDecoration(color: RapidGuardColors.textMuted, borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 24),
            Container(width: 64, height: 64, decoration: BoxDecoration(color: RapidGuardColors.success.withOpacity(0.2), shape: BoxShape.circle), child: const Icon(Icons.check_rounded, color: RapidGuardColors.success, size: 32)),
            const SizedBox(height: 16),
            const Text('SOS Sent!', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: RapidGuardColors.white)),
            const SizedBox(height: 4),
            Text('$emergencyType emergency reported.', style: const TextStyle(fontSize: 13, color: RapidGuardColors.textGrey)),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(color: RapidGuardColors.backgroundDark, borderRadius: BorderRadius.circular(8), border: Border.all(color: RapidGuardColors.textMuted.withOpacity(0.3))),
              child: Text('#${incidentId.substring(0, 8).toUpperCase()}', style: const TextStyle(fontFamily: 'monospace', fontSize: 13, color: RapidGuardColors.textGreyLight)),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).pop(),
                style: ElevatedButton.styleFrom(backgroundColor: RapidGuardColors.red, foregroundColor: RapidGuardColors.white, padding: const EdgeInsets.symmetric(vertical: 13)),
                child: const Text('Done', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showInfoSheet({required IconData icon, required Color iconColor, required String title, required String message}) {
    showModalBottomSheet(
      context: context,
      backgroundColor: RapidGuardColors.shieldDark,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 40, height: 4, decoration: BoxDecoration(color: RapidGuardColors.textMuted, borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 20),
            Icon(icon, color: iconColor, size: 40),
            const SizedBox(height: 14),
            Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: RapidGuardColors.white)),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: RapidGuardColors.textGrey, height: 1.5)),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(onPressed: () => Navigator.pop(context), style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13), side: const BorderSide(color: RapidGuardColors.textMuted)), child: const Text('Got it', style: TextStyle(color: RapidGuardColors.textGrey))),
            ),
          ],
        ),
      ),
    );
  }

  void _showIncidentDetail(IncidentModel incident) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: RapidGuardColors.shieldDark,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        minChildSize: 0.4,
        maxChildSize: 0.9,
        expand: false,
        builder: (_, ctrl) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: RapidGuardColors.textMuted, borderRadius: BorderRadius.circular(2)))),
              const SizedBox(height: 20),
              Row(
                children: [
                  Container(width: 46, height: 46, decoration: BoxDecoration(color: incident.riskScore >= 4 ? RapidGuardColors.red.withOpacity(0.2) : RapidGuardColors.warning.withOpacity(0.2), borderRadius: BorderRadius.circular(10)), child: Icon(incident.riskScore >= 4 ? Icons.local_fire_department : Icons.warning_amber_rounded, color: incident.riskScore >= 4 ? RapidGuardColors.red : RapidGuardColors.warning, size: 22)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(incident.incidentType, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: RapidGuardColors.white)),
                        const SizedBox(height: 4),
                        _StatusPill(status: incident.status),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Expanded(
                child: ListView(
                  controller: ctrl,
                  children: [
                    Container(
                      decoration: BoxDecoration(color: RapidGuardColors.backgroundDark, borderRadius: BorderRadius.circular(10)),
                      child: Column(children: [
                        _DetailRow('Incident ID', '#${incident.id.substring(0, 8).toUpperCase()}'),
                        const Divider(height: 1, color: RapidGuardColors.textMuted),
                        _DetailRow('Risk Score', '${incident.riskScore}/5'),
                        const Divider(height: 1, color: RapidGuardColors.textMuted),
                        _DetailRow('Priority', incident.priority.toUpperCase()),
                        const Divider(height: 1, color: RapidGuardColors.textMuted),
                        _DetailRow('Location', incident.locationAddress),
                        const Divider(height: 1, color: RapidGuardColors.textMuted),
                        _DetailRow('Reported', _formatDate(incident.timestamp)),
                        if (incident.assignedResponder != null) ...[
                          const Divider(height: 1, color: RapidGuardColors.textMuted),
                          _DetailRow('Assigned To', incident.assignedResponder!),
                        ],
                      ]),
                    ),
                    if (incident.updates.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      const Text('Timeline', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: RapidGuardColors.white)),
                      const SizedBox(height: 10),
                      ...incident.updates.map((u) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(width: 28, height: 28, decoration: BoxDecoration(color: RapidGuardColors.red.withOpacity(0.2), shape: BoxShape.circle), child: const Icon(Icons.update, size: 14, color: RapidGuardColors.red)),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(u['message'] ?? 'Update', style: const TextStyle(fontSize: 13, color: RapidGuardColors.white)),
                                  if (u['timestamp'] != null) Text(_formatDateTimeString(u['timestamp'].toString()), style: const TextStyle(fontSize: 11, color: RapidGuardColors.textMuted)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      )),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatDate(dynamic dt) {
    try {
      final d = dt is Timestamp ? dt.toDate() : dt as DateTime;
      return DateFormat('dd MMM yyyy • HH:mm').format(d);
    } catch (_) {
      return 'Unknown';
    }
  }

  String _formatDateTimeString(String dateTimeString) {
    try {
      final dt = DateTime.parse(dateTimeString);
      return DateFormat('dd MMM, HH:mm').format(dt);
    } catch (_) {
      return dateTimeString;
    }
  }

  void _showProfileDialog() {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          backgroundColor: RapidGuardColors.shieldDark,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('Edit Profile', style: TextStyle(color: RapidGuardColors.white)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(leading: const Icon(Icons.person, color: RapidGuardColors.red), title: const Text('Name', style: TextStyle(color: RapidGuardColors.textGrey)), subtitle: Text('$_name $_surname', style: const TextStyle(color: RapidGuardColors.white))),
                const Divider(color: RapidGuardColors.textMuted),
                TextField(
                  controller: _provinceCtrl,
                  style: const TextStyle(color: RapidGuardColors.white),
                  decoration: const InputDecoration(
                    labelText: 'Province',
                    labelStyle: TextStyle(color: RapidGuardColors.textGrey),
                    prefixIcon: Icon(Icons.location_city, color: RapidGuardColors.textGrey),
                    border: OutlineInputBorder(),
                    enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: RapidGuardColors.textMuted)),
                    focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: RapidGuardColors.red)),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _townCtrl,
                  style: const TextStyle(color: RapidGuardColors.white),
                  decoration: const InputDecoration(
                    labelText: 'Town/City',
                    labelStyle: TextStyle(color: RapidGuardColors.textGrey),
                    prefixIcon: Icon(Icons.location_city, color: RapidGuardColors.textGrey),
                    border: OutlineInputBorder(),
                    enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: RapidGuardColors.textMuted)),
                    focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: RapidGuardColors.red)),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _addressCtrl,
                  style: const TextStyle(color: RapidGuardColors.white),
                  decoration: const InputDecoration(
                    labelText: 'Address',
                    labelStyle: TextStyle(color: RapidGuardColors.textGrey),
                    prefixIcon: Icon(Icons.home, color: RapidGuardColors.textGrey),
                    border: OutlineInputBorder(),
                    enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: RapidGuardColors.textMuted)),
                    focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: RapidGuardColors.red)),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _suburbCtrl,
                  style: const TextStyle(color: RapidGuardColors.white),
                  decoration: const InputDecoration(
                    labelText: 'Suburb',
                    labelStyle: TextStyle(color: RapidGuardColors.textGrey),
                    prefixIcon: Icon(Icons.location_on, color: RapidGuardColors.textGrey),
                    border: OutlineInputBorder(),
                    enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: RapidGuardColors.textMuted)),
                    focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: RapidGuardColors.red)),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel', style: TextStyle(color: RapidGuardColors.textGrey))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: RapidGuardColors.red),
              onPressed: () async {
                await _updateProfileFields(
                  _provinceCtrl?.text ?? '',
                  _townCtrl?.text ?? '',
                  _addressCtrl?.text ?? '',
                  _suburbCtrl?.text ?? '',
                );
                if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Profile updated!'), backgroundColor: RapidGuardColors.success));
                Navigator.pop(context);
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _updateProfileFields(String province, String town, String address, String suburb) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    await FirebaseFirestore.instance.collection('users').doc(user.uid).update({
      'Province': province,
      'Town': town,
      'address': address,
      'suburb': suburb,
      'updatedAt': FieldValue.serverTimestamp(),
    });

    setState(() {
      _province = province;
      _town = town;
      _address = address;
      _suburb = suburb;
    });
  }

  void _showSafetyTips() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: RapidGuardColors.shieldDark,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.7,
        minChildSize: 0.5,
        maxChildSize: 0.9,
        expand: false,
        builder: (_, ctrl) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: RapidGuardColors.textMuted, borderRadius: BorderRadius.circular(2)))),
              const SizedBox(height: 20),
              const Row(
                children: [
                  Icon(Icons.lightbulb, color: RapidGuardColors.warning, size: 24),
                  SizedBox(width: 12),
                  Text('Safety Tips', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: RapidGuardColors.white)),
                ],
              ),
              const SizedBox(height: 8),
              const Text('Essential safety guidelines to help you stay protected', style: TextStyle(fontSize: 13, color: RapidGuardColors.textGrey)),
              const SizedBox(height: 24),
              Expanded(
                child: ListView.separated(
                  controller: ctrl,
                  itemCount: _safetyTips.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (_, index) {
                    final tip = _safetyTips[index];
                    return Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        gradient: RapidGuardGradients.shield,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: RapidGuardColors.textMuted.withOpacity(0.2)),
                      ),
                      child: Row(
                        children: [
                          Text(tip['icon']!, style: const TextStyle(fontSize: 32)),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(tip['title']!, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: RapidGuardColors.white)),
                                const SizedBox(height: 4),
                                Text(tip['description']!, style: const TextStyle(fontSize: 12, color: RapidGuardColors.textGrey)),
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
          ),
        ),
      ),
    );
  }

  void _showAllIncidents() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: RapidGuardColors.shieldDark,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.8,
        minChildSize: 0.5,
        maxChildSize: 0.9,
        expand: false,
        builder: (_, ctrl) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: RapidGuardColors.textMuted, borderRadius: BorderRadius.circular(2)))),
              const SizedBox(height: 16),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                const Text('All Incidents', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: RapidGuardColors.white)),
                Text('${_incidents.length} total', style: const TextStyle(fontSize: 12, color: RapidGuardColors.textGrey)),
              ]),
              const SizedBox(height: 16),
              Expanded(
                child: _incidents.isEmpty
                    ? const Center(child: Text('No incidents yet', style: TextStyle(color: RapidGuardColors.textMuted, fontSize: 13)))
                    : ListView.separated(
                  controller: ctrl,
                  itemCount: _incidents.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) => _IncidentCard(
                    incident: _incidents[i],
                    onTap: () {
                      Navigator.pop(context);
                      Future.delayed(const Duration(milliseconds: 200), () => _showIncidentDetail(_incidents[i]));
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProfileSetup() {
    if (_nameCtrl == null) {
      _initializeControllers();
    }

    bool localLoading = false;

    return Scaffold(
      backgroundColor: RapidGuardColors.backgroundDark,
      appBar: AppBar(
        title: const Text('Complete Your Profile'),
        backgroundColor: RapidGuardColors.shieldDark,
        foregroundColor: RapidGuardColors.white,
        elevation: 0,
      ),
      body: Container(
        decoration: BoxDecoration(gradient: RapidGuardGradients.background),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Center(child: Icon(Icons.person_add, size: 80, color: RapidGuardColors.red)),
              const SizedBox(height: 20),
              const Text('Welcome! Please complete your profile to continue.', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
              const SizedBox(height: 10),
              const Text('This information helps emergency services locate you faster.', textAlign: TextAlign.center, style: TextStyle(color: RapidGuardColors.textGrey)),
              const SizedBox(height: 30),
              Card(
                elevation: 4,
                color: RapidGuardColors.shieldDark,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(children: [
                    TextField(
                      controller: _nameCtrl,
                      style: const TextStyle(color: RapidGuardColors.white),
                      decoration: const InputDecoration(
                        labelText: 'Name *',
                        labelStyle: TextStyle(color: RapidGuardColors.textGrey),
                        prefixIcon: Icon(Icons.person, color: RapidGuardColors.textGrey),
                        border: OutlineInputBorder(),
                        enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: RapidGuardColors.textMuted)),
                        focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: RapidGuardColors.red)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _surnameCtrl,
                      style: const TextStyle(color: RapidGuardColors.white),
                      decoration: const InputDecoration(
                        labelText: 'Surname *',
                        labelStyle: TextStyle(color: RapidGuardColors.textGrey),
                        prefixIcon: Icon(Icons.person_outline, color: RapidGuardColors.textGrey),
                        border: OutlineInputBorder(),
                        enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: RapidGuardColors.textMuted)),
                        focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: RapidGuardColors.red)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _provinceCtrl,
                      style: const TextStyle(color: RapidGuardColors.white),
                      decoration: const InputDecoration(
                        labelText: 'Province *',
                        labelStyle: TextStyle(color: RapidGuardColors.textGrey),
                        prefixIcon: Icon(Icons.location_city, color: RapidGuardColors.textGrey),
                        border: OutlineInputBorder(),
                        enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: RapidGuardColors.textMuted)),
                        focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: RapidGuardColors.red)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _townCtrl,
                      style: const TextStyle(color: RapidGuardColors.white),
                      decoration: const InputDecoration(
                        labelText: 'Town/City *',
                        labelStyle: TextStyle(color: RapidGuardColors.textGrey),
                        prefixIcon: Icon(Icons.location_city, color: RapidGuardColors.textGrey),
                        border: OutlineInputBorder(),
                        enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: RapidGuardColors.textMuted)),
                        focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: RapidGuardColors.red)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _addressCtrl,
                      style: const TextStyle(color: RapidGuardColors.white),
                      decoration: const InputDecoration(
                        labelText: 'Address *',
                        labelStyle: TextStyle(color: RapidGuardColors.textGrey),
                        prefixIcon: Icon(Icons.home, color: RapidGuardColors.textGrey),
                        border: OutlineInputBorder(),
                        enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: RapidGuardColors.textMuted)),
                        focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: RapidGuardColors.red)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _suburbCtrl,
                      style: const TextStyle(color: RapidGuardColors.white),
                      decoration: const InputDecoration(
                        labelText: 'Suburb',
                        labelStyle: TextStyle(color: RapidGuardColors.textGrey),
                        prefixIcon: Icon(Icons.location_on, color: RapidGuardColors.textGrey),
                        border: OutlineInputBorder(),
                        enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: RapidGuardColors.textMuted)),
                        focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: RapidGuardColors.red)),
                      ),
                    ),
                  ]),
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: localLoading ? null : () async {
                    if (_nameCtrl!.text.isEmpty || _surnameCtrl!.text.isEmpty || _provinceCtrl!.text.isEmpty || _townCtrl!.text.isEmpty || _addressCtrl!.text.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please fill all required fields'), backgroundColor: RapidGuardColors.red));
                      return;
                    }

                    setState(() => localLoading = true);

                    try {
                      await _saveProfileToDatabase({
                        'Name': _nameCtrl!.text,
                        'Surname': _surnameCtrl!.text,
                        'Province': _provinceCtrl!.text,
                        'Town': _townCtrl!.text,
                        'address': _addressCtrl!.text,
                        'suburb': _suburbCtrl!.text,
                      });

                      setState(() {
                        _name = _nameCtrl!.text;
                        _surname = _surnameCtrl!.text;
                        _province = _provinceCtrl!.text;
                        _town = _townCtrl!.text;
                        _address = _addressCtrl!.text;
                        _suburb = _suburbCtrl!.text;
                        _isProfileComplete = true;
                        _isLoadingProfile = false;
                      });
                    } catch (e) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e'), backgroundColor: RapidGuardColors.red));
                    } finally {
                      setState(() => localLoading = false);
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: RapidGuardColors.red,
                    foregroundColor: RapidGuardColors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: localLoading ? const CircularProgressIndicator(color: RapidGuardColors.white) : const Text('Save Profile'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: RapidGuardColors.shieldDark,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Logout', style: TextStyle(color: RapidGuardColors.white)),
        content: const Text('Are you sure you want to logout?', style: TextStyle(color: RapidGuardColors.textGrey)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel', style: TextStyle(color: RapidGuardColors.textGrey))),
          ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: RapidGuardColors.red, foregroundColor: RapidGuardColors.white), onPressed: () => Navigator.pop(context, true), child: const Text('Logout')),
        ],
      ),
    );
    if (ok == true) {
      await FirebaseAuth.instance.signOut();
      if (mounted) Navigator.pushReplacementNamed(context, '/');
    }
  }

  // ─── Home Tab ─────────────────────────────────────────────────────────────
  Widget _buildHomeTab() {
    final user = FirebaseAuth.instance.currentUser;
    final username = _name.isNotEmpty ? '$_name $_surname' : (user?.email?.split('@').first ?? 'Citizen');

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 20,
        title: RichText(
          text: const TextSpan(
            children: [
              TextSpan(text: 'Rapid', style: TextStyle(color: RapidGuardColors.white, fontSize: 20, fontWeight: FontWeight.w700)),
              TextSpan(text: 'Guard', style: TextStyle(color: RapidGuardColors.red, fontSize: 20, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: RapidGuardColors.textMuted.withOpacity(0.3)),
        ),
        actions: [
          Container(
            margin: const EdgeInsets.symmetric(vertical: 10),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: RapidGuardColors.success.withOpacity(0.2),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: RapidGuardColors.success.withOpacity(0.3)),
            ),
            child: Row(
              children: [
                Container(width: 6, height: 6, decoration: const BoxDecoration(color: RapidGuardColors.success, shape: BoxShape.circle)),
                const SizedBox(width: 5),
                const Text('Active', style: TextStyle(color: RapidGuardColors.success, fontSize: 11, fontWeight: FontWeight.w500)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            icon: const Icon(Icons.article_outlined, color: RapidGuardColors.textGrey),
            onPressed: _showAllIncidents,
            tooltip: 'All Incidents',
          ),
          IconButton(
            icon: const Icon(Icons.lightbulb_outline, color: RapidGuardColors.textGrey),
            onPressed: _showSafetyTips,
            tooltip: 'Safety Tips',
          ),
          IconButton(
            icon: const Icon(Icons.person, color: RapidGuardColors.textGrey),
            onPressed: _showProfileDialog,
            tooltip: 'Profile',
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.logout, color: RapidGuardColors.textGrey),
            color: RapidGuardColors.shieldDark,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            onSelected: (v) { if (v == 'logout') _logout(); },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'logout',
                child: Row(
                  children: [
                    Icon(Icons.logout, color: RapidGuardColors.red, size: 18),
                    SizedBox(width: 10),
                    Text('Logout', style: TextStyle(fontSize: 14, color: RapidGuardColors.white)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: _sending || _isLoadingLocation
          ? const Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [CircularProgressIndicator(color: RapidGuardColors.red), SizedBox(height: 16), Text('Sending SOS Alert…', style: TextStyle(color: RapidGuardColors.textGrey, fontSize: 14))]))
          : SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: _showProfileDialog,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  gradient: RapidGuardGradients.shield,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: RapidGuardColors.textMuted.withOpacity(0.2)),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: RapidGuardColors.backgroundDark,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: RapidGuardColors.textMuted.withOpacity(0.2)),
                      ),
                      child: const Icon(Icons.person, color: RapidGuardColors.textGrey, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(username, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: RapidGuardColors.white)),
                          Text('$_town, $_province', style: const TextStyle(fontSize: 12, color: RapidGuardColors.textGrey)),
                        ],
                      ),
                    ),
                    const Icon(Icons.edit, color: RapidGuardColors.textMuted, size: 18),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),

            Center(
              child: Column(
                children: [
                  if (_hasActiveIncident)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: RapidGuardColors.warning.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: RapidGuardColors.warning.withOpacity(0.5)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.warning_amber_rounded, color: RapidGuardColors.warning, size: 14),
                          const SizedBox(width: 6),
                          Text(
                            'Active incident in progress',
                            style: TextStyle(color: RapidGuardColors.warning, fontSize: 11, fontWeight: FontWeight.w500),
                          ),
                        ],
                      ),
                    ),
                  AnimatedBuilder(
                    animation: _pulseController,
                    builder: (context, child) {
                      return Stack(
                        alignment: Alignment.center,
                        children: [
                          Transform.scale(
                            scale: _hasActiveIncident ? 1.0 : _pulseRing3Anim.value,
                            child: Container(
                              width: 200,
                              height: 200,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: _hasActiveIncident ? Colors.grey.withOpacity(0.08) : RapidGuardColors.red.withOpacity(0.08),
                              ),
                            ),
                          ),
                          Transform.scale(
                            scale: _hasActiveIncident ? 1.0 : _pulseRing2Anim.value,
                            child: Container(
                              width: 180,
                              height: 180,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: _hasActiveIncident ? Colors.grey.withOpacity(0.15) : RapidGuardColors.red.withOpacity(0.18),
                              ),
                            ),
                          ),
                          Transform.scale(
                            scale: _hasActiveIncident ? 1.0 : _pulseRing1Anim.value,
                            child: Container(
                              width: 160,
                              height: 160,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: _hasActiveIncident ? Colors.grey.withOpacity(0.3) : RapidGuardColors.red.withOpacity(0.35),
                              ),
                            ),
                          ),
                          Transform.scale(
                            scale: _hasActiveIncident ? 1.0 : _pulseAnim.value,
                            child: GestureDetector(
                              onTap: _showSOSBottomSheet,
                              child: Container(
                                width: 120,
                                height: 120,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: _hasActiveIncident
                                      ? LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [Colors.grey.shade700, Colors.grey.shade900],
                                  )
                                      : RapidGuardGradients.sosButton,
                                  boxShadow: _hasActiveIncident
                                      ? null
                                      : [
                                    BoxShadow(
                                      color: RapidGuardColors.red.withOpacity(0.5),
                                      blurRadius: 28,
                                      spreadRadius: 8,
                                    ),
                                    BoxShadow(
                                      color: RapidGuardColors.red.withOpacity(0.3),
                                      blurRadius: 60,
                                      spreadRadius: 20,
                                    ),
                                  ],
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                        _hasActiveIncident ? Icons.block : Icons.warning_amber_rounded,
                                        color: _hasActiveIncident ? Colors.grey.shade400 : RapidGuardColors.white,
                                        size: 32
                                    ),
                                    SizedBox(height: 4),
                                    Text(
                                      _hasActiveIncident ? 'UNAVAILABLE' : 'SOS',
                                      style: TextStyle(
                                          color: _hasActiveIncident ? Colors.grey.shade400 : RapidGuardColors.white,
                                          fontSize: _hasActiveIncident ? 14 : 20,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 2
                                      ),
                                    ),
                                    if (!_hasActiveIncident) ...[
                                      SizedBox(height: 2),
                                      Text('Tap for Emergency', style: TextStyle(color: RapidGuardColors.white70, fontSize: 9)),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 20),
                  Text(
                    _hasActiveIncident
                        ? 'You have an active incident. A responder has been dispatched and is on their way.'
                        : 'Tap SOS to select emergency type',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: _hasActiveIncident ? RapidGuardColors.success : RapidGuardColors.textMuted,
                        fontSize: 12,
                        height: 1.5
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),

            Container(
              height: 1,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Colors.transparent, RapidGuardColors.ringColor.withOpacity(0.3), Colors.transparent],
                ),
              ),
            ),
            const SizedBox(height: 20),

            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  const Text('Recent Incidents', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.8, color: RapidGuardColors.textGrey)),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(color: RapidGuardColors.backgroundDark, borderRadius: BorderRadius.circular(20), border: Border.all(color: RapidGuardColors.textMuted.withOpacity(0.2))),
                    child: Text('${_incidents.length}', style: const TextStyle(fontSize: 11, fontFamily: 'monospace', color: RapidGuardColors.textGreyLight)),
                  ),
                ]),
                const SizedBox(height: 12),
                _incidents.isEmpty
                    ? Container(padding: const EdgeInsets.symmetric(vertical: 48), alignment: Alignment.center, child: Column(children: [Icon(Icons.article_outlined, size: 48, color: RapidGuardColors.textMuted), const SizedBox(height: 12), const Text('No incidents found', style: TextStyle(fontSize: 13, color: RapidGuardColors.textMuted))]))
                    : ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _incidents.length > 3 ? 3 : _incidents.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) => _IncidentCard(
                    incident: _incidents[i],
                    onTap: () => _showIncidentDetail(_incidents[i]),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ─── Maps Tab with Accurate Responder Tracking ─────────────────────────────────────────────
  Widget _buildMapsTab() {
    return Container(
      decoration: BoxDecoration(gradient: RapidGuardGradients.background),
      child: Column(
        children: [
          Expanded(
            flex: 2,
            child: _currentPosition == null
                ? const Center(child: CircularProgressIndicator(color: RapidGuardColors.red))
                : FlutterMap(
              options: MapOptions(
                initialCenter: _currentPosition!,
                initialZoom: 13,
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.rapidguard.app',
                ),
                MarkerLayer(markers: _mapMarkers),
                if (_responderRoutePoints.isNotEmpty && _hasActiveIncident)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: _responderRoutePoints,
                        color: RapidGuardColors.blue,
                        strokeWidth: 4,
                      ),
                    ],
                  ),
              ],
            ),
          ),

          Container(
            margin: const EdgeInsets.all(16),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: RapidGuardGradients.shield,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: RapidGuardColors.textMuted.withOpacity(0.2)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Icon(Icons.access_time, color: RapidGuardColors.red, size: 24),
                    const SizedBox(width: 12),
                    const Text(
                      'Estimated Responder Arrival',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: RapidGuardColors.white),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_estimatedArrivalTime != null)
                  Text(
                    '${_estimatedArrivalTime!.toInt()} minutes',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      color: RapidGuardColors.red,
                    ),
                  )
                else
                  const Text(
                    'No active incidents nearby',
                    style: TextStyle(fontSize: 16, color: RapidGuardColors.textGrey),
                  ),
                const SizedBox(height: 8),
                Text(
                  _hasActiveIncident
                      ? 'Responder is en route to your location'
                      : 'Green marker: Your location | Red marker: Nearest incident',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: RapidGuardColors.textGrey),
                ),
                if (_responderPosition != null && _hasActiveIncident)
                  const SizedBox(height: 8),
                if (_responderPosition != null && _hasActiveIncident)
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: RapidGuardColors.blue.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.directions_car, color: RapidGuardColors.blue, size: 16),
                        const SizedBox(width: 8),
                        const Text(
                          'Responder vehicle is on the map (blue car icon)',
                          style: TextStyle(fontSize: 11, color: RapidGuardColors.textGreyLight),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ─── Incidents Tab ────────────────────────────────────────────────────────
  Widget _buildIncidentsTab() {
    return Container(
      decoration: BoxDecoration(gradient: RapidGuardGradients.background),
      child: Column(
        children: [
          Container(
            margin: const EdgeInsets.all(16),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              gradient: RapidGuardGradients.shield,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: RapidGuardColors.textMuted.withOpacity(0.2)),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _incidentFilter,
                style: const TextStyle(fontSize: 16, color: RapidGuardColors.white),
                dropdownColor: RapidGuardColors.shieldDark,
                isExpanded: true,
                items: _incidentFilters.map((filter) {
                  return DropdownMenuItem(
                    value: filter,
                    child: Row(
                      children: [
                        Icon(
                          filter == 'Fire' ? Icons.local_fire_department :
                          filter == 'Medical' ? Icons.medical_services :
                          filter == 'Crime' ? Icons.gavel :
                          filter == 'Accident' ? Icons.car_crash :
                          Icons.list,
                          color: filter == 'Fire' ? RapidGuardColors.red :
                          filter == 'Medical' ? RapidGuardColors.success :
                          filter == 'Crime' ? RapidGuardColors.warning :
                          filter == 'Accident' ? RapidGuardColors.textGreyLight :
                          RapidGuardColors.textGrey,
                          size: 20,
                        ),
                        const SizedBox(width: 12),
                        Text(filter),
                      ],
                    ),
                  );
                }).toList(),
                onChanged: (value) {
                  setState(() {
                    _incidentFilter = value!;
                  });
                },
              ),
            ),
          ),

          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: RapidGuardGradients.shield,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: RapidGuardColors.textMuted.withOpacity(0.2)),
                    ),
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: (v) => setState(() => _searchQuery = v),
                      style: const TextStyle(fontSize: 13, color: RapidGuardColors.white),
                      decoration: const InputDecoration(
                        hintText: 'Search incidents…',
                        hintStyle: TextStyle(fontSize: 13, color: RapidGuardColors.textMuted),
                        prefixIcon: Icon(Icons.search, size: 18, color: RapidGuardColors.textMuted),
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    gradient: RapidGuardGradients.shield,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: RapidGuardColors.textMuted.withOpacity(0.2)),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _filterStatus,
                      style: const TextStyle(fontSize: 12, color: RapidGuardColors.white),
                      dropdownColor: RapidGuardColors.shieldDark,
                      items: ['All', 'Open', 'Assigned', 'Resolved', 'Closed'].map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                      onChanged: (v) => setState(() => _filterStatus = v!),
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          Expanded(
            child: _filteredIncidents.isEmpty
                ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.history, size: 64, color: RapidGuardColors.textMuted),
                  const SizedBox(height: 16),
                  Text('No incidents found', style: TextStyle(color: RapidGuardColors.textGrey)),
                ],
              ),
            )
                : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _filteredIncidents.length,
              itemBuilder: (context, index) {
                return _IncidentCard(
                  incident: _filteredIncidents[index],
                  onTap: () => _showIncidentDetail(_filteredIncidents[index]),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // ─── Tips Tab ─────────────────────────────────────────────────────────────
  Widget _buildTipsTab() {
    return Container(
      decoration: BoxDecoration(gradient: RapidGuardGradients.background),
      child: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: _safetyTips.length,
        itemBuilder: (context, index) {
          final tip = _safetyTips[index];
          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: RapidGuardGradients.shield,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: RapidGuardColors.textMuted.withOpacity(0.2)),
            ),
            child: Row(
              children: [
                Text(tip['icon']!, style: const TextStyle(fontSize: 40)),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tip['title']!, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: RapidGuardColors.white)),
                      const SizedBox(height: 4),
                      Text(tip['description']!, style: const TextStyle(fontSize: 12, color: RapidGuardColors.textGrey)),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoadingProfile) {
      return const Scaffold(
        backgroundColor: RapidGuardColors.backgroundDark,
        body: Center(child: CircularProgressIndicator(color: RapidGuardColors.red)),
      );
    }

    if (!_isProfileComplete) {
      return _buildProfileSetup();
    }

    return Scaffold(
      backgroundColor: RapidGuardColors.backgroundDark,
      body: IndexedStack(
        index: _currentIndex,
        children: [
          _buildHomeTab(),
          _buildMapsTab(),
          _buildIncidentsTab(),
          _buildTipsTab(),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          gradient: RapidGuardGradients.shield,
          boxShadow: [
            BoxShadow(
              color: RapidGuardColors.backgroundDark.withOpacity(0.5),
              blurRadius: 10,
              offset: const Offset(0, -2),
            ),
          ],
        ),
        child: BottomNavigationBar(
          type: BottomNavigationBarType.fixed,
          backgroundColor: Colors.transparent,
          elevation: 0,
          selectedItemColor: RapidGuardColors.red,
          unselectedItemColor: RapidGuardColors.textGrey,
          selectedLabelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          unselectedLabelStyle: const TextStyle(fontSize: 12),
          currentIndex: _currentIndex,
          onTap: (index) {
            setState(() {
              _currentIndex = index;
            });
          },
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.home_outlined),
              activeIcon: Icon(Icons.home),
              label: 'Home',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.map_outlined),
              activeIcon: Icon(Icons.map),
              label: 'Maps',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.list_alt_outlined),
              activeIcon: Icon(Icons.list_alt),
              label: 'Incidents',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.lightbulb_outline),
              activeIcon: Icon(Icons.lightbulb),
              label: 'Tips',
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Emergency Service Card Widget ─────────────────────────────────────────
class _EmergencyServiceCard extends StatelessWidget {
  final _EmergencyType emergency;
  final VoidCallback onTap;

  const _EmergencyServiceCard({
    required this.emergency,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          gradient: RapidGuardGradients.shield,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: emergency.color.withOpacity(0.3), width: 1.5),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(emergency.icon, color: emergency.color, size: 36),
            const SizedBox(height: 8),
            Text(
              emergency.name,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: emergency.color,
              ),
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                emergency.description,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 10, color: emergency.color.withOpacity(0.8)),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Incident Card Widget ───────────────────────────────────────────────────
class _IncidentCard extends StatelessWidget {
  final IncidentModel incident;
  final VoidCallback onTap;
  const _IncidentCard({required this.incident, required this.onTap});

  IconData get _icon {
    switch (incident.incidentType.toLowerCase()) {
      case 'fire': return Icons.local_fire_department;
      case 'medical': return Icons.medical_services;
      case 'crime': return Icons.gavel;
      case 'accident': return Icons.car_crash;
      default: return Icons.warning_amber_rounded;
    }
  }

  Color get _iconBg => incident.riskScore >= 4 ? RapidGuardColors.red.withOpacity(0.2) : RapidGuardColors.warning.withOpacity(0.2);
  Color get _iconColor => incident.riskScore >= 4 ? RapidGuardColors.red : RapidGuardColors.warning;

  String _formatTime(dynamic dt) {
    try {
      final d = dt is Timestamp ? dt.toDate() : dt as DateTime;
      return DateFormat('dd MMM • HH:mm').format(d);
    } catch (_) {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: RapidGuardGradients.shield,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: RapidGuardColors.textMuted.withOpacity(0.2)),
        ),
        child: Row(
          children: [
            Container(width: 40, height: 40, decoration: BoxDecoration(color: _iconBg, borderRadius: BorderRadius.circular(12)), child: Icon(_icon, color: _iconColor, size: 20)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [Text(incident.incidentType, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: RapidGuardColors.white)), const SizedBox(width: 6), _StatusPill(status: incident.status)]),
                  const SizedBox(height: 2),
                  Text('#${incident.id.substring(0, 8).toUpperCase()}', style: const TextStyle(fontSize: 11, fontFamily: 'monospace', color: RapidGuardColors.textMuted)),
                  Text(_formatTime(incident.timestamp), style: const TextStyle(fontSize: 11, color: RapidGuardColors.textMuted)),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: incident.riskScore >= 4 ? RapidGuardColors.red.withOpacity(0.2) : RapidGuardColors.warning.withOpacity(0.2), borderRadius: BorderRadius.circular(8)),
              child: Text('${incident.riskScore}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: incident.riskScore >= 4 ? RapidGuardColors.red : RapidGuardColors.warning)),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Status Pill ──────────────────────────────────────────────────────────────
class _StatusPill extends StatelessWidget {
  final String status;
  const _StatusPill({required this.status});

  Color get _bg {
    switch (status.toLowerCase()) {
      case 'open': return RapidGuardColors.warning.withOpacity(0.2);
      case 'assigned': return RapidGuardColors.success.withOpacity(0.2);
      case 'inprogress': return RapidGuardColors.ringColor.withOpacity(0.3);
      case 'resolved': return RapidGuardColors.ringColor.withOpacity(0.3);
      default: return RapidGuardColors.textMuted.withOpacity(0.2);
    }
  }

  Color get _fg {
    switch (status.toLowerCase()) {
      case 'open': return RapidGuardColors.warning;
      case 'assigned': return RapidGuardColors.success;
      case 'inprogress': return RapidGuardColors.textGreyLight;
      case 'resolved': return RapidGuardColors.textGreyLight;
      default: return RapidGuardColors.textGrey;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: _bg, borderRadius: BorderRadius.circular(20)),
      child: Text(status.toUpperCase(), style: TextStyle(fontSize: 9, fontWeight: FontWeight.w600, color: _fg)),
    );
  }
}

// ─── Detail Row ─────────────────────────────────────────────────────────────
class _DetailRow extends StatelessWidget {
  final String label;
  final String value;
  const _DetailRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(label, style: const TextStyle(fontSize: 13, color: RapidGuardColors.textGrey)),
        Flexible(child: Text(value, textAlign: TextAlign.right, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: RapidGuardColors.white))),
      ]),
    );
  }
}