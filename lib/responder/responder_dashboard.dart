import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

  static const sosButton = RadialGradient(
    center: Alignment(-0.24, -0.36),
    radius: 0.85,
    colors: [RapidGuardColors.redLight, RapidGuardColors.red, RapidGuardColors.redDark],
    stops: [0.0, 0.50, 1.0],
  );
}

class RapidGuardShadows {
  static List<BoxShadow> sosGlow = [
    BoxShadow(color: RapidGuardColors.red.withOpacity(0.35), blurRadius: 28, spreadRadius: 8),
    BoxShadow(color: RapidGuardColors.red.withOpacity(0.18), blurRadius: 60, spreadRadius: 20),
    BoxShadow(color: RapidGuardColors.red.withOpacity(0.08), blurRadius: 90, spreadRadius: 40),
  ];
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

  int activeIncidents = 0;
  int assignedIncidents = 0;
  int resolvedToday = 0;
  int successfulIncidents = 0;
  int unsuccessfulIncidents = 0;
  bool _isRequestingBackup = false;

  List<Map<String, dynamic>> nearbyIncidents = [];
  Timer? _locationTimer;
  StreamSubscription<QuerySnapshot>? _notificationSubscription;
  List<Map<String, dynamic>> _notifications = [];

  late AnimationController _bellAnimationController;
  late Animation<double> _bellAnimation;

  LatLng? _responderPosition;
  LatLng? _incidentPosition;
  String? _selectedIncidentId;
  Map<String, dynamic>? _selectedIncident;
  List<Marker> _markers = [];
  List<Polyline> _polylines = [];

  String _placeName = 'Fetching location...';
  bool _isLoadingPlaceName = false;
  Map<String, String> _placeNameCache = {};

  @override
  void initState() {
    super.initState();
    _loadResponderData();
    _loadStats();
    _startLocationTracking();
    _getCurrentLocation();
    _listenForNotifications();

    _bellAnimationController = AnimationController(
      duration: const Duration(milliseconds: 500),
      vsync: this,
    );
    _bellAnimation = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _bellAnimationController, curve: Curves.easeInOut),
    );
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
        .listen((snapshot) {
      setState(() {
        _notifications = snapshot.docs.map((doc) {
          return {
            'id': doc.id,
            ...doc.data(),
          };
        }).toList();
      });

      for (var notification in _notifications) {
        if (notification['read'] == false && notification['title']?.contains('BACKUP') == true) {
          _bellAnimationController.repeat(reverse: true);
          _showSnackBar('🔔 ${notification['title']}: ${notification['message']}', RapidGuardColors.red);
          FirebaseFirestore.instance
              .collection('users')
              .doc(user.uid)
              .collection('notifications')
              .doc(notification['id'])
              .update({'read': true});
        }
      }

      if (_notifications.where((n) => n['read'] == false && n['title']?.contains('BACKUP') == true).isEmpty) {
        _bellAnimationController.stop();
      }
    });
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
      final incidentDoc = await FirebaseFirestore.instance.collection('incidents').doc(incidentId).get();
      if (incidentDoc.exists && incidentDoc.data()?['backupRequested'] == true) {
        _showSnackBar('Backup already requested for this incident', RapidGuardColors.warning);
        setState(() => _isRequestingBackup = false);
        return;
      }

      final responders = await FirebaseFirestore.instance
          .collection('users')
          .where('role', isEqualTo: 'responder')
          .get();

      final currentUser = FirebaseAuth.instance.currentUser;
      final currentUserId = currentUser?.uid;
      final currentLocation = _responderPosition;

      int notifiedCount = 0;
      List<Map<String, dynamic>> nearbyResponders = [];

      for (var responder in responders.docs) {
        final responderId = responder.id;
        if (responderId != currentUserId) {
          final responderLat = responder.data()['latitude'] ?? 0.0;
          final responderLng = responder.data()['longitude'] ?? 0.0;

          double distance = double.infinity;
          if (currentLocation != null && responderLat != 0.0 && responderLng != 0.0) {
            distance = _calculateDistanceBetween(
                currentLocation.latitude,
                currentLocation.longitude,
                responderLat,
                responderLng
            );
          }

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
          'message': '$backupType backup needed at incident ${incidentId.substring(0, 8)}',
          'incidentId': incidentId,
          'backupType': backupType,
          'timestamp': FieldValue.serverTimestamp(),
          'read': false,
          'location': {
            'lat': incidentLocation.latitude,
            'lng': incidentLocation.longitude,
          },
          'locationAddress': incidentData['locationAddress'] ?? _placeName,
          'distance': responder['distance'],
        });
        notifiedCount++;
      }

      await FirebaseFirestore.instance.collection('incidents').doc(incidentId).update({
        'backupRequested': true,
        'backupType': backupType,
        'backupRequestedAt': FieldValue.serverTimestamp(),
        'backupRespondersCount': notifiedCount,
        'updates': FieldValue.arrayUnion([
          {
            'status': 'backup_requested',
            'message': '$backupType backup requested. $notifiedCount nearby responders notified.',
            'timestamp': DateTime.now().toIso8601String(),
          }
        ]),
      });

      _showSnackBar('✅ $backupType backup requested! $notifiedCount nearby responders notified.', RapidGuardColors.success);
    } catch (e) {
      print('Error requesting backup: $e');
      _showSnackBar('Error requesting backup: $e', RapidGuardColors.red);
    } finally {
      setState(() => _isRequestingBackup = false);
    }
  }

  void _showBackupDialog(String incidentId, LatLng incidentLocation, Map<String, dynamic> incidentData) {
    final List<Map<String, dynamic>> backupOptions = [
      {'type': '🚨 RapidGuard Backup', 'icon': Icons.people, 'color': RapidGuardColors.navyLight, 'description': 'Notify nearby responders'},
      {'type': '🚑 Ambulance', 'icon': Icons.local_hospital, 'color': RapidGuardColors.red, 'number': '10177'},
      {'type': '👮 Police', 'icon': Icons.local_police, 'color': RapidGuardColors.info, 'number': '10111'},
      {'type': '🔥 Fire Department', 'icon': Icons.fire_truck, 'color': RapidGuardColors.warning, 'number': '10177'},
      {'type': '🔧 Road Assistance', 'icon': Icons.car_repair, 'color': RapidGuardColors.success, 'number': '0800123456'},
    ];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      backgroundColor: RapidGuardColors.shieldDark,
      builder: (context) => SafeArea(
        child: Container(
          height: MediaQuery.of(context).size.height * 0.6,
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
              const SizedBox(height: 8),
              Text('Select backup type', style: GoogleFonts.poppins(fontSize: 14, color: RapidGuardColors.textGrey)),
              const SizedBox(height: 20),
              Expanded(
                child: ListView(
                  shrinkWrap: true,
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
                        ? Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: RapidGuardColors.success.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Icon(Icons.phone, color: RapidGuardColors.success, size: 20),
                    )
                        : Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: RapidGuardColors.info.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Icon(Icons.notification_add, color: RapidGuardColors.info, size: 20),
                    ),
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
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openCamera(String incidentId) async {
    try {
      final ImagePicker picker = ImagePicker();
      final XFile? photo = await picker.pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.rear,
        imageQuality: 80,
      );

      if (photo != null) {
        final bytes = await photo.readAsBytes();
        final base64Image = base64Encode(bytes);

        await FirebaseFirestore.instance.collection('incidents').doc(incidentId).update({
          'photos': FieldValue.arrayUnion([
            {
              'image': base64Image,
              'timestamp': DateTime.now().toIso8601String(),
            }
          ]),
          'updates': FieldValue.arrayUnion([
            {
              'status': 'photo_added',
              'message': 'Photo evidence captured',
              'timestamp': DateTime.now().toIso8601String(),
            }
          ]),
        });
        _showSnackBar('📸 Photo captured and saved', RapidGuardColors.success);
      }
    } catch (e) {
      _showSnackBar('Error opening camera: $e', RapidGuardColors.red);
    }
  }

  Future<void> _addNote(String incidentId) async {
    final TextEditingController noteController = TextEditingController();
    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add Action Note'),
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
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: RapidGuardColors.shieldRim),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (noteController.text.isNotEmpty) {
                await FirebaseFirestore.instance.collection('incidents').doc(incidentId).update({
                  'updates': FieldValue.arrayUnion([
                    {
                      'status': 'action_taken',
                      'message': noteController.text,
                      'timestamp': DateTime.now().toIso8601String(),
                    }
                  ]),
                  'actionsTaken': FieldValue.arrayUnion([noteController.text]),
                });
                _showSnackBar('📝 Note added', RapidGuardColors.success);
                Navigator.pop(context);
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: RapidGuardColors.success),
            child: const Text('Add'),
          ),
        ],
      ),
    );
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
        String displayName = data['display_name'] ?? '';
        String placeName = '';

        if (data['address'] != null) {
          final address = data['address'];
          List<String> parts = [];
          if (address['road'] != null) parts.add(address['road']);
          if (address['suburb'] != null) parts.add(address['suburb']);
          if (address['city'] != null) parts.add(address['city']);
          if (address['town'] != null) parts.add(address['town']);
          if (address['state'] != null) parts.add(address['state']);
          placeName = parts.isNotEmpty ? parts.join(', ') : displayName.split(',').take(3).join(',').trim();
        } else {
          placeName = displayName.split(',').take(3).join(',').trim();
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
    } catch (e) {
      print('Error getting location: $e');
      setState(() {
        responderLat = -1.286389;
        responderLng = 36.817223;
        _responderPosition = LatLng(-1.286389, 36.817223);
        _placeName = 'Nairobi, Kenya';
        _isLoadingPlaceName = false;
      });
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
        final savedPlaceName = doc.data()?['placeName'];
        if (savedPlaceName != null && savedPlaceName.isNotEmpty) {
          setState(() => _placeName = savedPlaceName);
        } else {
          setState(() => _isLoadingPlaceName = true);
          _getPlaceNameFromCoordinates(responderLat!, responderLng!).then((name) {
            if (mounted) setState(() { _placeName = name; _isLoadingPlaceName = false; });
          });
        }
      }
    }
  }

  void _startLocationTracking() {
    _locationTimer = Timer.periodic(const Duration(seconds: 30), (timer) async {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        await _getCurrentLocation();
        if (responderStatus == 'available') {
          await _findNearbyIncidents(responderLat!, responderLng!);
        }
      }
    });
  }

  Future<void> _findNearbyIncidents(double lat, double lng) async {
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
        final distance = _calculateDistanceBetween(lat, lng, incidentLat, incidentLng);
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

  double _calculateDistance(double lat1, double lng1, double lat2, double lng2) {
    const R = 6371;
    final dLat = _toRadians(lat2 - lat1);
    final dLng = _toRadians(lng2 - lng1);
    final a = sin(dLat / 2) * sin(dLat / 2) + cos(_toRadians(lat1)) * cos(_toRadians(lat2)) * sin(dLng / 2) * sin(dLng / 2);
    final c = 2 * atan2(sqrt(a), sqrt(1 - a));
    return R * c;
  }

  double _toRadians(double degrees) => degrees * pi / 180;
  String _formatDistance(double km) => km < 1 ? '${(km * 1000).toInt()} m' : '${km.toStringAsFixed(1)} km';

  Future<void> _loadStats() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      assignedIncidents = 0;
      activeIncidents = 0;
      resolvedToday = 0;
      successfulIncidents = 0;
      unsuccessfulIncidents = 0;

      final incidentsSnapshot = await FirebaseFirestore.instance
          .collection('incidents')
          .get();

      for (var doc in incidentsSnapshot.docs) {
        final data = doc.data();
        final status = data['status'] ?? '';
        final assignedTo = data['assignedResponder'] ?? '';

        if (assignedTo == user.uid && status == 'inProgress') {
          assignedIncidents++;
        }

        if (status == 'open') {
          activeIncidents++;
        }

        if (assignedTo == user.uid && status == 'resolved') {
          final timestamp = data['timestamp'] as Timestamp?;
          if (timestamp != null) {
            final today = DateTime.now();
            final startOfDay = DateTime(today.year, today.month, today.day);
            if (timestamp.toDate().isAfter(startOfDay)) {
              resolvedToday++;
            }
          }
          final outcome = data['outcome'] ?? '';
          if (outcome == 'successful') {
            successfulIncidents++;
          } else if (outcome == 'unsuccessful') {
            unsuccessfulIncidents++;
          }
        }
      }

      setState(() {});
    } catch (e) {
      print('Error loading stats: $e');
    }
  }

  Future<void> _acceptAssignment(String incidentId, double distance, LatLng incidentLocation, Map<String, dynamic> incidentData) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    await FirebaseFirestore.instance.collection('users').doc(user.uid).update({ 'status': 'busy' });
    await FirebaseFirestore.instance.collection('incidents').doc(incidentId).update({
      'status': 'inProgress',
      'assignedResponder': user.uid,
      'distanceToIncident': distance,
      'acceptedAt': FieldValue.serverTimestamp(),
      'updates': FieldValue.arrayUnion([{
        'status': 'accepted',
        'message': 'Responder ${user.email} accepted the assignment',
        'timestamp': DateTime.now().toIso8601String(),
      }]),
    });

    setState(() {
      responderStatus = 'busy';
      _selectedIncidentId = incidentId;
      _selectedIncident = incidentData;
      _incidentPosition = incidentLocation;
    });

    _showSnackBar('✅ Assignment accepted! Status changed to Busy.', RapidGuardColors.success);
    _loadStats();
    _showFullMapWithRoute(incidentLocation, incidentData);
  }

  void _showFullMapWithRoute(LatLng? incidentLocation, Map<String, dynamic>? incidentData) {
    if (_responderPosition == null) {
      _showSnackBar('Getting your location...', RapidGuardColors.warning);
      return;
    }

    if (incidentLocation == null) {
      _showSnackBar('Incident location not available', RapidGuardColors.red);
      return;
    }

    _markers.clear();
    _polylines.clear();

    _markers.add(Marker(
      point: _responderPosition!,
      width: 50,
      height: 50,
      child: Container(
        decoration: BoxDecoration(color: RapidGuardColors.info, shape: BoxShape.circle, border: Border.all(color: RapidGuardColors.white, width: 2)),
        child: const Icon(Icons.my_location, color: Colors.white, size: 24),
      ),
    ));

    _markers.add(Marker(
      point: incidentLocation,
      width: 50,
      height: 50,
      child: Container(
        decoration: BoxDecoration(color: RapidGuardColors.red, shape: BoxShape.circle, border: Border.all(color: RapidGuardColors.white, width: 2)),
        child: const Icon(Icons.location_on, color: Colors.white, size: 24),
      ),
    ));

    _polylines.add(Polyline(
      points: [_responderPosition!, incidentLocation],
      color: RapidGuardColors.info,
      strokeWidth: 5,
    ));

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      backgroundColor: RapidGuardColors.shieldDark,
      builder: (context) => Container(
        height: MediaQuery.of(context).size.height * 0.8,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(width: 40, height: 4, decoration: BoxDecoration(color: RapidGuardColors.textMuted, borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 20),
            Text(incidentData?['incidentType'] ?? 'Incident Location', style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
            const SizedBox(height: 10),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(15),
                child: FlutterMap(
                  options: MapOptions(
                    initialCenter: _responderPosition!,
                    initialZoom: 13,
                  ),
                  children: [
                    TileLayer(
                      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.example.app',
                    ),
                    MarkerLayer(markers: _markers),
                    PolylineLayer(polylines: _polylines),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: RapidGuardColors.info.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.straighten, color: RapidGuardColors.info),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Distance to Incident', style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: RapidGuardColors.textGreyLight)),
                              Text(
                                _formatDistance(_calculateDistanceBetween(
                                  _responderPosition!.latitude,
                                  _responderPosition!.longitude,
                                  incidentLocation.latitude,
                                  incidentLocation.longitude,
                                )),
                                style: GoogleFonts.poppins(fontSize: 16, color: RapidGuardColors.info, fontWeight: FontWeight.bold),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () {
                            final url = 'https://www.google.com/maps/dir/${_responderPosition!.latitude},${_responderPosition!.longitude}/${incidentLocation.latitude},${incidentLocation.longitude}';
                            launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
                          },
                          icon: const Icon(Icons.navigation),
                          label: const Text('Open Google Maps'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: RapidGuardColors.success,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.close),
                          label: const Text('Close'),
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: RapidGuardColors.textGrey),
                            foregroundColor: RapidGuardColors.textGrey,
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
          ],
        ),
      ),
    );
  }

  void _showDeclineDialog(String incidentId) {
    final TextEditingController reasonController = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: RapidGuardColors.shieldDark,
        title: Text('Decline Assignment', style: GoogleFonts.poppins(color: RapidGuardColors.white)),
        content: TextField(
          controller: reasonController,
          maxLines: 3,
          style: GoogleFonts.poppins(color: RapidGuardColors.white),
          decoration: InputDecoration(
            hintText: 'Please state your reason for declining...',
            hintStyle: GoogleFonts.poppins(color: RapidGuardColors.textGrey),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: RapidGuardColors.shieldRim),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: RapidGuardColors.shieldRim),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              if (reasonController.text.isNotEmpty) {
                _declineAssignment(incidentId, reasonController.text);
                Navigator.pop(context);
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: RapidGuardColors.red),
            child: const Text('Decline'),
          ),
        ],
      ),
    );
  }

  Future<void> _declineAssignment(String incidentId, String reason) async {
    await FirebaseFirestore.instance.collection('incidents').doc(incidentId).update({
      'updates': FieldValue.arrayUnion([{ 'status': 'declined', 'message': 'Responder declined: $reason', 'timestamp': DateTime.now().toIso8601String() }]),
    });
    _showSnackBar('Assignment declined', RapidGuardColors.warning);
  }

  Future<void> _resolveIncident(String incidentId, bool success, String summary) async {
    final user = FirebaseAuth.instance.currentUser;
    await FirebaseFirestore.instance.collection('incidents').doc(incidentId).update({
      'status': 'resolved',
      'outcome': success ? 'successful' : 'unsuccessful',
      'resolutionSummary': summary,
      'resolvedAt': FieldValue.serverTimestamp(),
      'updates': FieldValue.arrayUnion([{ 'status': 'resolved', 'message': 'Incident resolved - $summary', 'timestamp': DateTime.now().toIso8601String() }]),
    });
    if (user != null) {
      await FirebaseFirestore.instance.collection('users').doc(user.uid).update({ 'status': 'available' });
    }
    setState(() {
      responderStatus = 'available';
      _selectedIncidentId = null;
      _selectedIncident = null;
      _incidentPosition = null;
      _markers.clear();
      _polylines.clear();
    });
    _showSnackBar('Incident marked as ${success ? "✅ Successful" : "❌ Unsuccessful"}', RapidGuardColors.success);
    _loadStats();
  }

  void _showResolutionDialog(String incidentId) {
    final TextEditingController summaryController = TextEditingController();
    bool isSuccessful = true;
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: RapidGuardColors.shieldDark,
          title: Text('Incident Resolution', style: GoogleFonts.poppins(color: RapidGuardColors.white)),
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
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: const Text('Successful'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => setDialogState(() => isSuccessful = false),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: !isSuccessful ? RapidGuardColors.red : RapidGuardColors.shieldDark,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: const Text('Unsuccessful'),
                  ),
                ),
              ]),
              const SizedBox(height: 20),
              TextField(
                controller: summaryController,
                maxLines: 3,
                style: GoogleFonts.poppins(color: RapidGuardColors.white),
                decoration: InputDecoration(
                  labelText: 'Outcome Summary',
                  hintText: 'Describe the resolution...',
                  hintStyle: GoogleFonts.poppins(color: RapidGuardColors.textGrey),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: RapidGuardColors.shieldRim),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: RapidGuardColors.shieldRim),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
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

  Widget _buildActionButtons(String incidentId, String incidentType, LatLng incidentLocation, Map<String, dynamic> incidentData) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 16),
          child: _isRequestingBackup
              ? const Center(child: CircularProgressIndicator())
              : ElevatedButton.icon(
            onPressed: () => _showBackupDialog(incidentId, incidentLocation, incidentData),
            icon: const Icon(Icons.people, size: 22),
            label: const Text('Request Backup', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            style: ElevatedButton.styleFrom(
              backgroundColor: RapidGuardColors.navyLight,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
        Text('REPORTS', style: GoogleFonts.poppins(fontSize: 11, fontWeight: FontWeight.w600, color: RapidGuardColors.textMuted, letterSpacing: 1)),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: () => _openCamera(incidentId),
                icon: const Icon(Icons.camera_alt, size: 20),
                label: const Text('Photo'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: RapidGuardColors.navyLight,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: () => _addNote(incidentId),
                icon: const Icon(Icons.note_add, size: 20),
                label: const Text('Notes'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: RapidGuardColors.info,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text('NAVIGATION', style: GoogleFonts.poppins(fontSize: 11, fontWeight: FontWeight.w600, color: RapidGuardColors.textMuted, letterSpacing: 1)),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: () => _showFullMapWithRoute(incidentLocation, incidentData),
            icon: const Icon(Icons.map, size: 20),
            label: const Text('View Map & Route'),
            style: ElevatedButton.styleFrom(
              backgroundColor: RapidGuardColors.warning,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ),
      ],
    );
  }

  Future<String> _getIncidentLocationAddress(Map<String, dynamic> incidentData) async {
    String? storedAddress = incidentData['locationAddress'];
    if (storedAddress != null && storedAddress.isNotEmpty && !storedAddress.contains(RegExp(r'^-?\d+\.\d+,\s*-?\d+\.\d+$'))) {
      return storedAddress;
    }
    final lat = incidentData['location']?['lat'] ?? 0.0;
    final lng = incidentData['location']?['lng'] ?? 0.0;
    if (lat != 0.0 && lng != 0.0) {
      return await _getPlaceNameFromCoordinates(lat, lng);
    }
    return storedAddress ?? 'Unknown location';
  }

  Widget _buildIncidentCard(String id, Map<String, dynamic> data, {double? distance, LatLng? incidentLocation}) {
    Color statusColor;
    String status = data['status'] ?? 'open';
    switch (status) {
      case 'open': statusColor = RapidGuardColors.warning; break;
      case 'inProgress': statusColor = RapidGuardColors.info; break;
      case 'resolved': statusColor = RapidGuardColors.success; break;
      default: statusColor = RapidGuardColors.textGrey;
    }

    int riskScore = data['riskScore'] ?? 3;
    final incidentLat = data['location']?['lat'] ?? 0.0;
    final incidentLng = data['location']?['lng'] ?? 0.0;
    final location = incidentLocation ?? LatLng(incidentLat, incidentLng);
    bool backupRequested = data['backupRequested'] ?? false;

    return FutureBuilder<String>(
      future: _getIncidentLocationAddress(data),
      builder: (context, snapshot) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        color: RapidGuardColors.shieldDark,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        child: ExpansionTile(
          backgroundColor: RapidGuardColors.shieldDark,
          collapsedBackgroundColor: RapidGuardColors.shieldDark,
          leading: CircleAvatar(
            backgroundColor: riskScore >= 4 ? RapidGuardColors.red.withOpacity(0.2) : RapidGuardColors.warning.withOpacity(0.2),
            child: Text('$riskScore', style: TextStyle(color: riskScore >= 4 ? RapidGuardColors.red : RapidGuardColors.warning, fontWeight: FontWeight.bold)),
          ),
          title: Text(data['incidentType'] ?? 'Unknown', style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('ID: ${id.substring(0, id.length > 8 ? 8 : id.length)}', style: GoogleFonts.poppins(color: RapidGuardColors.textGrey)),
              if (distance != null) Text('Distance: ${_formatDistance(distance)}', style: GoogleFonts.poppins(color: RapidGuardColors.info, fontWeight: FontWeight.w500)),
              if (backupRequested) Text('⚠️ Backup requested', style: GoogleFonts.poppins(color: RapidGuardColors.red, fontWeight: FontWeight.w500)),
              Text(_formatDate(data['timestamp']), style: GoogleFonts.poppins(fontSize: 11, color: RapidGuardColors.textGrey)),
            ],
          ),
          trailing: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: statusColor.withOpacity(0.15),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              status.toUpperCase(),
              style: GoogleFonts.poppins(fontSize: 11, color: statusColor, fontWeight: FontWeight.bold),
            ),
          ),
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildDetailRow('Location', snapshot.data ?? 'Loading...'),
                  const Divider(height: 12, color: RapidGuardColors.shieldRim),
                  _buildDetailRow('Reported By', data['userEmail'] ?? 'Unknown'),
                  const Divider(height: 12, color: RapidGuardColors.shieldRim),
                  _buildDetailRow('Priority', (data['priority'] ?? 'normal').toUpperCase()),
                  const SizedBox(height: 16),
                  if (status == 'open' && responderStatus == 'available')
                    Row(children: [
                      Expanded(child: ElevatedButton(onPressed: () => _acceptAssignment(id, distance ?? 0, location, data), style: ElevatedButton.styleFrom(backgroundColor: RapidGuardColors.success, padding: const EdgeInsets.symmetric(vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))), child: const Text('Accept Assignment'))),
                      const SizedBox(width: 12),
                      Expanded(child: OutlinedButton(onPressed: () => _showDeclineDialog(id), style: OutlinedButton.styleFrom(side: BorderSide(color: RapidGuardColors.red), foregroundColor: RapidGuardColors.red, padding: const EdgeInsets.symmetric(vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))), child: const Text('Decline'))),
                    ]),
                  if (status == 'inProgress' && data['assignedResponder'] == FirebaseAuth.instance.currentUser?.uid) ...[
                    _buildActionButtons(id, data['incidentType'] ?? '', location, data),
                    const SizedBox(height: 16),
                    SizedBox(width: double.infinity, child: ElevatedButton(onPressed: () => _showResolutionDialog(id), style: ElevatedButton.styleFrom(backgroundColor: RapidGuardColors.success, padding: const EdgeInsets.symmetric(vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))), child: const Text('Resolve Incident'))),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 90, child: Text(label, style: GoogleFonts.poppins(fontWeight: FontWeight.w600, color: RapidGuardColors.textGrey))),
        Expanded(child: Text(value, style: GoogleFonts.poppins(color: RapidGuardColors.textGreyLight))),
      ],
    ),
  );

  String _formatDate(dynamic timestamp) {
    if (timestamp == null) return 'Unknown';
    try {
      DateTime date = timestamp is Timestamp ? timestamp.toDate() : timestamp as DateTime;
      return DateFormat('MMM dd, HH:mm').format(date);
    } catch (e) { return 'Unknown'; }
  }

  void _showSnackBar(String message, Color color) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message), backgroundColor: color, duration: const Duration(seconds: 3), behavior: SnackBarBehavior.floating),
  );

  Future<void> _logout() async {
    _locationTimer?.cancel();
    _notificationSubscription?.cancel();
    await FirebaseAuth.instance.signOut();
    if (mounted) Navigator.pushReplacementNamed(context, '/');
  }

  @override
  void dispose() {
    _locationTimer?.cancel();
    _notificationSubscription?.cancel();
    _bellAnimationController.dispose();
    super.dispose();
  }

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
                      onPressed: _showNotificationsDialog,
                      tooltip: 'Notifications',
                    ),
                  );
                },
              ),
              if (_notifications.where((n) => n['read'] == false && n['title']?.contains('BACKUP') == true).isNotEmpty)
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
                      '${_notifications.where((n) => n['read'] == false && n['title']?.contains('BACKUP') == true).length}',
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
          IconButton(icon: const Icon(Icons.logout), onPressed: _logout, tooltip: 'Logout'),
        ],
      ),
      drawer: Drawer(
        backgroundColor: RapidGuardColors.shieldDark,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              width: double.infinity,
              decoration: BoxDecoration(
                gradient: RapidGuardGradients.shield,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: RapidGuardColors.white.withOpacity(0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.emergency, size: 40, color: RapidGuardColors.red),
                  ),
                  const SizedBox(height: 12),
                  Text(responderName ?? 'Responder', style: GoogleFonts.poppins(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text('Emergency Responder', style: GoogleFonts.poppins(color: RapidGuardColors.textGrey, fontSize: 12)),
                ],
              ),
            ),
            _buildDrawerItem(Icons.dashboard, 'Dashboard', 0),
            _buildDrawerItem(Icons.location_on, 'Nearby Incidents', 1),
            _buildDrawerItem(Icons.assignment, 'My Assignments', 2),
            _buildDrawerItem(Icons.assessment, 'Performance', 3),
            const Divider(color: RapidGuardColors.shieldRim),
            _buildDrawerItem(Icons.logout, 'Logout', -1, isLogout: true),
          ],
        ),
      ),
      body: Container(
        decoration: BoxDecoration(
          gradient: RapidGuardGradients.background,
        ),
        child: _selectedIndex == 0 ? _buildDashboard() : _selectedIndex == 1 ? _buildNearbyIncidents() : _selectedIndex == 2 ? _buildMyAssignments() : _buildPerformance(),
      ),
    );
  }

  void _showNotificationsDialog() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      backgroundColor: RapidGuardColors.shieldDark,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.7,
        minChildSize: 0.5,
        maxChildSize: 0.9,
        expand: false,
        builder: (_, controller) => Container(
          padding: const EdgeInsets.all(16),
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
              Text('Notifications', style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
              const SizedBox(height: 16),
              Expanded(
                child: _notifications.isEmpty
                    ? Center(child: Text('No notifications yet', style: GoogleFonts.poppins(color: RapidGuardColors.textGrey)))
                    : ListView.builder(
                  controller: controller,
                  itemCount: _notifications.length,
                  itemBuilder: (context, index) {
                    final notification = _notifications[index];
                    final incidentId = notification['incidentId'];
                    final backupLocation = notification['location'];

                    return Card(
                      color: RapidGuardColors.backgroundMid,
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: Icon(
                          notification['title']?.contains('BACKUP') == true ? Icons.notification_important : Icons.notifications,
                          color: notification['read'] == false ? RapidGuardColors.red : RapidGuardColors.textGrey,
                        ),
                        title: Text(notification['title'] ?? 'Notification', style: GoogleFonts.poppins(fontWeight: FontWeight.w600, color: RapidGuardColors.white)),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(notification['message'] ?? '', style: GoogleFonts.poppins(color: RapidGuardColors.textGreyLight)),
                            if (notification['locationAddress'] != null)
                              Text('📍 ${notification['locationAddress']}', style: GoogleFonts.poppins(fontSize: 11, color: RapidGuardColors.textGrey)),
                            if (notification['distance'] != null)
                              Text('📏 Distance: ${_formatDistance(notification['distance'])}', style: GoogleFonts.poppins(fontSize: 11, color: RapidGuardColors.info)),
                            Text(_formatDate(notification['timestamp']), style: GoogleFonts.poppins(fontSize: 10, color: RapidGuardColors.textGrey)),
                          ],
                        ),
                        isThreeLine: true,
                        onTap: () {
                          Navigator.pop(context);
                          if (backupLocation != null) {
                            final lat = backupLocation['lat'] ?? 0.0;
                            final lng = backupLocation['lng'] ?? 0.0;
                            if (lat != 0.0 && lng != 0.0) {
                              _showFullMapWithRoute(
                                LatLng(lat, lng),
                                {
                                  'incidentType': notification['backupType'] ?? 'Backup Request',
                                  'locationAddress': notification['locationAddress'] ?? 'Location',
                                },
                              );
                            }
                          } else if (incidentId != null) {
                            for (var inc in nearbyIncidents) {
                              if (inc['id'] == incidentId) {
                                final incData = inc['data'] as Map<String, dynamic>;
                                final incLat = incData['location']?['lat'] ?? 0.0;
                                final incLng = incData['location']?['lng'] ?? 0.0;
                                if (incLat != 0.0 && incLng != 0.0) {
                                  _showFullMapWithRoute(LatLng(incLat, incLng), incData);
                                }
                                break;
                              }
                            }
                          }
                        },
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

  Widget _buildDrawerItem(IconData icon, String title, int index, {bool isLogout = false}) => ListTile(
    leading: Icon(icon, color: isLogout ? RapidGuardColors.red : RapidGuardColors.textGreyLight),
    title: Text(title, style: GoogleFonts.poppins(color: isLogout ? RapidGuardColors.red : RapidGuardColors.white, fontWeight: _selectedIndex == index ? FontWeight.bold : null)),
    selected: _selectedIndex == index && !isLogout,
    selectedTileColor: RapidGuardColors.info.withOpacity(0.2),
    onTap: () {
      if (isLogout) {
        _logout();
      } else {
        setState(() => _selectedIndex = index);
        Navigator.pop(context);
      }
    },
  );

  Widget _buildDashboard() => RefreshIndicator(
    color: RapidGuardColors.red,
    onRefresh: _loadStats,
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Location Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: RapidGuardGradients.shield,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: RapidGuardColors.shieldRim, width: 0.5),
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
                      Text('Current Location', style: GoogleFonts.poppins(fontSize: 12, color: RapidGuardColors.textMuted, fontWeight: FontWeight.w500)),
                      const SizedBox(height: 4),
                      _isLoadingPlaceName
                          ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(_placeName, style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600, color: RapidGuardColors.white), maxLines: 2, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.refresh, color: RapidGuardColors.red),
                  onPressed: _getCurrentLocation,
                  tooltip: 'Refresh location',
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
              _buildStatCard('Resolved Today', resolvedToday.toString(), Icons.check_circle, RapidGuardColors.success),
              _buildStatCard('Status', responderStatus?.toUpperCase() ?? 'UNKNOWN', Icons.circle, responderStatus == 'available' ? RapidGuardColors.success : RapidGuardColors.warning),
            ],
          ),
          if (nearbyIncidents.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Nearest Incident', style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
            const SizedBox(height: 8),
            Card(
              color: RapidGuardColors.backgroundMid,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              child: ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: RapidGuardColors.warning.withOpacity(0.15), borderRadius: BorderRadius.circular(10)),
                  child: Icon(Icons.warning_amber, color: RapidGuardColors.warning),
                ),
                title: Text(nearbyIncidents.first['data']['incidentType'] ?? 'Unknown', style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
                subtitle: Text('Distance: ${nearbyIncidents.first['distanceText']}', style: GoogleFonts.poppins(color: RapidGuardColors.textGrey)),
                trailing: ElevatedButton(
                  onPressed: () => _acceptAssignment(
                    nearbyIncidents.first['id'],
                    nearbyIncidents.first['distance'],
                    nearbyIncidents.first['location'],
                    nearbyIncidents.first['data'] as Map<String, dynamic>,
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: RapidGuardColors.success,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  ),
                  child: const Text('Accept'),
                ),
              ),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _buildNearbyIncidents() => nearbyIncidents.isEmpty
      ? Center(
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.check_circle, size: 64, color: RapidGuardColors.success),
        const SizedBox(height: 16),
        Text('No nearby incidents', style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
        Text('You\'re all caught up!', style: GoogleFonts.poppins(color: RapidGuardColors.textGrey)),
      ],
    ),
  )
      : ListView.builder(
    padding: const EdgeInsets.all(12),
    itemCount: nearbyIncidents.length,
    itemBuilder: (context, index) => _buildIncidentCard(
      nearbyIncidents[index]['id'],
      nearbyIncidents[index]['data'] as Map<String, dynamic>,
      distance: nearbyIncidents[index]['distance'],
      incidentLocation: nearbyIncidents[index]['location'],
    ),
  );

  Widget _buildMyAssignments() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return const Center(child: Text('Not logged in'));
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('incidents').where('assignedResponder', isEqualTo: user.uid).snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) return Center(child: Text('Error: ${snapshot.error}'));
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        var incidents = snapshot.data!.docs.toList();
        incidents.sort((a, b) {
          final aTime = (a.data() as Map<String, dynamic>)['timestamp'] as Timestamp?;
          final bTime = (b.data() as Map<String, dynamic>)['timestamp'] as Timestamp?;
          if (aTime == null && bTime == null) return 0;
          if (aTime == null) return 1;
          if (bTime == null) return -1;
          return bTime.toDate().compareTo(aTime.toDate());
        });
        if (incidents.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.assignment, size: 64, color: RapidGuardColors.textGrey),
                const SizedBox(height: 16),
                Text('No assignments yet', style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
                Text('Incidents assigned to you will appear here', style: GoogleFonts.poppins(color: RapidGuardColors.textGrey)),
              ],
            ),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: incidents.length,
          itemBuilder: (context, index) {
            final data = incidents[index].data() as Map<String, dynamic>;
            final incidentLat = data['location']?['lat'] ?? 0.0;
            final incidentLng = data['location']?['lng'] ?? 0.0;
            return _buildIncidentCard(incidents[index].id, data, incidentLocation: LatLng(incidentLat, incidentLng));
          },
        );
      },
    );
  }

  Widget _buildPerformance() {
    final total = successfulIncidents + unsuccessfulIncidents;
    final successRate = total > 0 ? (successfulIncidents / total * 100).toInt() : 0;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Performance Summary', style: GoogleFonts.poppins(fontSize: 24, fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
          const SizedBox(height: 20),
          Card(
            color: RapidGuardColors.shieldDark,
            elevation: 4,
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
                      _buildPerformanceStat('Successful', successfulIncidents.toString(), RapidGuardColors.success),
                      _buildPerformanceStat('Unsuccessful', unsuccessfulIncidents.toString(), RapidGuardColors.red),
                      _buildPerformanceStat('Total', total.toString(), RapidGuardColors.info),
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

  Widget _buildPerformanceStat(String label, String value, Color color) => Column(
    children: [
      Text(value, style: GoogleFonts.poppins(fontSize: 28, fontWeight: FontWeight.bold, color: color)),
      const SizedBox(height: 4),
      Text(label, style: GoogleFonts.poppins(color: RapidGuardColors.textGrey, fontSize: 12)),
    ],
  );

  Widget _buildStatCard(String title, String value, IconData icon, Color color) => Card(
    color: RapidGuardColors.shieldDark,
    elevation: 0,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
    child: Container(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 32, color: color),
          const SizedBox(height: 8),
          Text(value, style: GoogleFonts.poppins(fontSize: 24, fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
          const SizedBox(height: 4),
          Text(title, style: GoogleFonts.poppins(color: RapidGuardColors.textGrey, fontSize: 12), textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}