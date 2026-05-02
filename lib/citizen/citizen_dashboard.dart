import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import '../services/incident_service.dart';
import '../services/location_service.dart';
import 'incident_model.dart';

// ─── Palette ────────────────────────────────────────────────────────────────
const _bgPage = Color(0xFFF5F4F0);
const _bgCard = Colors.white;
const _border = Color(0xFFE8E6E0);
const _textPrimary = Color(0xFF1A1A1A);
const _textSecondary = Color(0xFF888888);
const _textHint = Color(0xFFBBBBBB);
const _red = Color(0xFFC0392B);
const _redLight = Color(0xFFFDE8E8);
const _greenBg = Color(0xFFEBF8EE);
const _greenText = Color(0xFF276749);
const _amberBg = Color(0xFFFEF6E4);
const _amberText = Color(0xFFB7791F);
const _blueBg = Color(0xFFE6F1FB);
const _blueText = Color(0xFF185FA5);

// ─── Emergency Service Types ────────────────────────────────────────────────
class _EmergencyType {
  final String name;
  final IconData icon;
  final int risk;
  final Color bg;
  final Color color;
  final String description;
  final bool requireCurrentLocation; // NEW: flag for location restriction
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

const _emergencyTypes = [
  _EmergencyType('Crime', Icons.gavel, 4, _amberBg, _amberText, 'Report criminal activity or suspicious behavior', false),
  _EmergencyType('Accident', Icons.car_crash, 3, _blueBg, _blueText, 'Vehicle collision or injury accident', true), // Requires current location only
  _EmergencyType('Fire', Icons.local_fire_department, 5, _redLight, _red, 'Fire outbreak or burning emergency', false),
  _EmergencyType('Medical', Icons.medical_services, 4, _greenBg, _greenText, 'Health emergency or injury requiring medical attention', false),
];

// ─── Main Widget ─────────────────────────────────────────────────────────────
class CitizenDashboard extends StatefulWidget {
  const CitizenDashboard({super.key});

  @override
  State<CitizenDashboard> createState() => _CitizenDashboardState();
}

class _CitizenDashboardState extends State<CitizenDashboard>
    with SingleTickerProviderStateMixin {
  final IncidentService _incidentService = IncidentService();

  _EmergencyType? _selectedEmergency;
  bool _sending = false;
  List<IncidentModel> _incidents = [];
  bool _isProfileComplete = false;
  bool _isLoadingProfile = true;
  bool _isLoadingLocation = false;

  late AnimationController _pulseController;
  late Animation<double> _pulseAnim;

  String _searchQuery = '';
  String _filterStatus = 'All';
  final _searchCtrl = TextEditingController();

  // Profile data
  String _name = '';
  String _surname = '';
  String _province = '';
  String _town = '';
  String _address = '';
  String _suburb = '';
  GeoPoint? _savedLocation;

  @override
  void initState() {
    super.initState();
    _setupPulse();
    _loadIncidents();
    _checkProfileCompletion();
  }

  void _setupPulse() {
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);
    _pulseAnim = Tween<double>(begin: 1.0, end: 1.12).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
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
      } else {
        setState(() {
          _isProfileComplete = false;
          _isLoadingProfile = false;
        });
      }
    } catch (e) {
      print('Error checking profile: $e');
      setState(() {
        _isProfileComplete = false;
        _isLoadingProfile = false;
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

  Future<void> _updateProfileFields(String province, String town, String address) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    await FirebaseFirestore.instance.collection('users').doc(user.uid).update({
      'Province': province,
      'Town': town,
      'address': address,
      'updatedAt': FieldValue.serverTimestamp(),
    });

    setState(() {
      _province = province;
      _town = town;
      _address = address;
    });
  }

  void _loadIncidents() {
    _incidentService.getUserIncidents().listen((list) {
      if (mounted) setState(() => _incidents = list);
    });
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  List<IncidentModel> get _filtered {
    var list = _incidents;
    if (_filterStatus != 'All') {
      list = list.where((i) => i.status == _filterStatus.toLowerCase()).toList();
    }
    if (_searchQuery.isNotEmpty) {
      final q = _searchQuery.toLowerCase();
      list = list.where((i) => i.incidentType.toLowerCase().contains(q) || i.id.toLowerCase().contains(q)).toList();
    }
    return list;
  }

  // ─── SOS Bottom Sheet with Emergency Services ─────────────────────────────
  Future<void> _showSOSBottomSheet() async {
    HapticFeedback.heavyImpact();

    final selected = await showModalBottomSheet<_EmergencyType>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => Container(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Drag handle
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: _border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 20),
            // Header
            const Row(
              children: [
                Icon(Icons.emergency, color: _red, size: 24),
                SizedBox(width: 12),
                Text(
                  'Emergency SOS',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: _textPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Select the type of emergency to alert responders immediately',
              style: TextStyle(fontSize: 13, color: _textSecondary),
            ),
            const SizedBox(height: 24),
            // Emergency Services Grid
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1.4,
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
            // Cancel button
            TextButton(
              onPressed: () => Navigator.pop(context, null),
              style: TextButton.styleFrom(
                foregroundColor: _textSecondary,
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

  Future<void> _proceedWithSOS() async {
    if (_selectedEmergency == null) return;

    // Check if this emergency type requires current location only
    final requiresCurrentOnly = _selectedEmergency!.requireCurrentLocation;

    String? locationType;

    if (requiresCurrentOnly) {
      // For Accident, automatically use current location
      locationType = 'current';

      // Show a brief info message that current location is required
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Accident reports require your current location'),
            backgroundColor: _blueText,
            duration: Duration(seconds: 2),
          ),
        );
      }
    } else {
      // For other emergencies, ask for location type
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
        // Use saved home location (only for non-accident emergencies)
        if (_address.isEmpty) {
          if (mounted) Navigator.of(context).pop();
          setState(() => _sending = false);
          _showInfoSheet(
            icon: Icons.location_off,
            iconColor: _red,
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
        iconColor: _red,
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
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('Choose Location'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.my_location, color: Colors.blue),
                title: const Text('Current Location'),
                subtitle: const Text('Use your real-time GPS location'),
                onTap: () => Navigator.pop(context, 'current'),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.home, color: Colors.green),
                title: const Text('Home Location'),
                subtitle: Text(_address.isNotEmpty ? _address : 'Saved home address'),
                onTap: () => Navigator.pop(context, 'home'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, null),
              child: const Text('Cancel'),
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
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 40, height: 4, decoration: BoxDecoration(color: _border, borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 20),
            const Text('Confirm SOS Alert', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: _textPrimary)),
            const SizedBox(height: 4),
            const Text('This will alert emergency responders immediately.', style: TextStyle(fontSize: 13, color: _textSecondary), textAlign: TextAlign.center),
            const SizedBox(height: 20),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: emergency.bg, borderRadius: BorderRadius.circular(10)),
              child: Row(
                children: [
                  Icon(emergency.icon, color: emergency.color, size: 20),
                  const SizedBox(width: 8),
                  Text(emergency.name, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: emergency.color)),
                  const Spacer(),
                  Text('Risk ${emergency.risk}/5', style: const TextStyle(fontSize: 12, color: _textSecondary)),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context, false), style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13), side: const BorderSide(color: _border)), child: const Text('Cancel'))),
                const SizedBox(width: 10),
                Expanded(flex: 2, child: ElevatedButton(onPressed: () => Navigator.pop(context, true), style: ElevatedButton.styleFrom(backgroundColor: _red, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 13)), child: const Text('Send SOS', style: TextStyle(fontWeight: FontWeight.w600)))),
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
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 48),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 40, height: 4, decoration: BoxDecoration(color: _border, borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 32),
            const CircularProgressIndicator(color: _red, strokeWidth: 2.5),
            const SizedBox(height: 20),
            const Text('Sending SOS Alert…', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: _textPrimary)),
            const SizedBox(height: 6),
            const Text('Alerting responders', style: TextStyle(fontSize: 13, color: _textSecondary)),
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
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 40, height: 4, decoration: BoxDecoration(color: _border, borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 24),
            Container(width: 64, height: 64, decoration: BoxDecoration(color: _greenBg, shape: BoxShape.circle), child: const Icon(Icons.check_rounded, color: _greenText, size: 32)),
            const SizedBox(height: 16),
            const Text('SOS Sent!', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: _textPrimary)),
            const SizedBox(height: 4),
            Text('$emergencyType emergency reported.', style: const TextStyle(fontSize: 13, color: _textSecondary)),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(color: _bgPage, borderRadius: BorderRadius.circular(8)),
              child: Text('#${incidentId.substring(0, 8).toUpperCase()}', style: const TextStyle(fontFamily: 'monospace', fontSize: 13, color: _textSecondary)),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).pop(),
                style: ElevatedButton.styleFrom(backgroundColor: _textPrimary, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 13)),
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
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 40, height: 4, decoration: BoxDecoration(color: _border, borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 20),
            Icon(icon, color: iconColor, size: 40),
            const SizedBox(height: 14),
            Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: _textPrimary)),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: _textSecondary, height: 1.5)),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(onPressed: () => Navigator.pop(context), style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13)), child: const Text('Got it')),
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
              Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: _border, borderRadius: BorderRadius.circular(2)))),
              const SizedBox(height: 20),
              Row(
                children: [
                  Container(width: 46, height: 46, decoration: BoxDecoration(color: incident.riskScore >= 4 ? _redLight : _amberBg, borderRadius: BorderRadius.circular(10)), child: Icon(incident.riskScore >= 4 ? Icons.local_fire_department : Icons.warning_amber_rounded, color: incident.riskScore >= 4 ? _red : _amberText, size: 22)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(incident.incidentType, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: _textPrimary)),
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
                      decoration: BoxDecoration(color: _bgPage, borderRadius: BorderRadius.circular(10)),
                      child: Column(children: [
                        _DetailRow('Incident ID', '#${incident.id.substring(0, 8).toUpperCase()}'),
                        const Divider(height: 1, color: _border),
                        _DetailRow('Risk Score', '${incident.riskScore}/5'),
                        const Divider(height: 1, color: _border),
                        _DetailRow('Priority', incident.priority.toUpperCase()),
                        const Divider(height: 1, color: _border),
                        _DetailRow('Location', incident.locationAddress),
                        const Divider(height: 1, color: _border),
                        _DetailRow('Reported', _formatDate(incident.timestamp)),
                        if (incident.assignedResponder != null) ...[
                          const Divider(height: 1, color: _border),
                          _DetailRow('Assigned To', incident.assignedResponder!),
                        ],
                      ]),
                    ),
                    if (incident.updates.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      const Text('Timeline', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _textPrimary)),
                      const SizedBox(height: 10),
                      ...incident.updates.map((u) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(width: 28, height: 28, decoration: const BoxDecoration(color: _blueBg, shape: BoxShape.circle), child: const Icon(Icons.update, size: 14, color: _blueText)),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(u['message'] ?? 'Update', style: const TextStyle(fontSize: 13, color: _textPrimary)),
                                  if (u['timestamp'] != null) Text(_formatDateTimeString(u['timestamp'].toString()), style: const TextStyle(fontSize: 11, color: _textHint)),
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

  void _showAllIncidents() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.8,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        expand: false,
        builder: (_, ctrl) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: Column(
            children: [
              Container(width: 40, height: 4, decoration: BoxDecoration(color: _border, borderRadius: BorderRadius.circular(2))),
              const SizedBox(height: 16),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                const Text('All Incidents', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: _textPrimary)),
                Text('${_incidents.length} total', style: const TextStyle(fontSize: 12, color: _textSecondary)),
              ]),
              const SizedBox(height: 16),
              Expanded(
                child: _incidents.isEmpty
                    ? const Center(child: Text('No incidents yet', style: TextStyle(color: _textHint, fontSize: 13)))
                    : ListView.separated(
                  controller: ctrl,
                  itemCount: _incidents.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) => _IncidentCard(incident: _incidents[i], onTap: () {
                    Navigator.pop(context);
                    Future.delayed(const Duration(milliseconds: 200), () => _showIncidentDetail(_incidents[i]));
                  }),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showProfileDialog() {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        TextEditingController provinceCtrl = TextEditingController(text: _province);
        TextEditingController townCtrl = TextEditingController(text: _town);
        TextEditingController addressCtrl = TextEditingController(text: _address);

        return AlertDialog(
          title: const Text('Edit Profile'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(leading: const Icon(Icons.person), title: const Text('Name'), subtitle: Text('$_name $_surname')),
                const Divider(),
                TextField(controller: provinceCtrl, decoration: const InputDecoration(labelText: 'Province', prefixIcon: Icon(Icons.location_city), border: OutlineInputBorder())),
                const SizedBox(height: 12),
                TextField(controller: townCtrl, decoration: const InputDecoration(labelText: 'Town/City', prefixIcon: Icon(Icons.location_city), border: OutlineInputBorder())),
                const SizedBox(height: 12),
                TextField(controller: addressCtrl, decoration: const InputDecoration(labelText: 'Address', prefixIcon: Icon(Icons.home), border: OutlineInputBorder())),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            ElevatedButton(onPressed: () async {
              await _updateProfileFields(provinceCtrl.text, townCtrl.text, addressCtrl.text);
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Profile updated!'), backgroundColor: Colors.green));
              Navigator.pop(context);
            }, child: const Text('Save')),
          ],
        );
      },
    );
  }

  Widget _buildProfileSetup() {
    TextEditingController nameCtrl = TextEditingController();
    TextEditingController surnameCtrl = TextEditingController();
    TextEditingController provinceCtrl = TextEditingController();
    TextEditingController townCtrl = TextEditingController();
    TextEditingController addressCtrl = TextEditingController();
    TextEditingController suburbCtrl = TextEditingController();
    bool localLoading = false;

    return Scaffold(
      backgroundColor: _bgPage,
      appBar: AppBar(title: const Text('Complete Your Profile'), backgroundColor: _red, foregroundColor: Colors.white, elevation: 0),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Center(child: Icon(Icons.person_add, size: 80, color: _red)),
            const SizedBox(height: 20),
            const Text('Welcome! Please complete your profile to continue.', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            const Text('This information helps emergency services locate you faster.', textAlign: TextAlign.center, style: TextStyle(color: _textSecondary)),
            const SizedBox(height: 30),
            Card(elevation: 4, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)), child: Padding(padding: const EdgeInsets.all(20), child: Column(children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Name *', prefixIcon: Icon(Icons.person), border: OutlineInputBorder())),
              const SizedBox(height: 16),
              TextField(controller: surnameCtrl, decoration: const InputDecoration(labelText: 'Surname *', prefixIcon: Icon(Icons.person_outline), border: OutlineInputBorder())),
              const SizedBox(height: 16),
              TextField(controller: provinceCtrl, decoration: const InputDecoration(labelText: 'Province *', prefixIcon: Icon(Icons.location_city), border: OutlineInputBorder())),
              const SizedBox(height: 16),
              TextField(controller: townCtrl, decoration: const InputDecoration(labelText: 'Town/City *', prefixIcon: Icon(Icons.location_city), border: OutlineInputBorder())),
              const SizedBox(height: 16),
              TextField(controller: addressCtrl, decoration: const InputDecoration(labelText: 'Address *', prefixIcon: Icon(Icons.home), border: OutlineInputBorder())),
              const SizedBox(height: 16),
              TextField(controller: suburbCtrl, decoration: const InputDecoration(labelText: 'Suburb', prefixIcon: Icon(Icons.location_on), border: OutlineInputBorder())),
            ]))),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: localLoading ? null : () async {
                  if (nameCtrl.text.isEmpty || surnameCtrl.text.isEmpty || provinceCtrl.text.isEmpty || townCtrl.text.isEmpty || addressCtrl.text.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please fill all required fields'), backgroundColor: Colors.red));
                    return;
                  }

                  setState(() => localLoading = true);

                  try {
                    await _saveProfileToDatabase({
                      'Name': nameCtrl.text,
                      'Surname': surnameCtrl.text,
                      'Province': provinceCtrl.text,
                      'Town': townCtrl.text,
                      'address': addressCtrl.text,
                      'suburb': suburbCtrl.text,
                    });

                    setState(() {
                      _name = nameCtrl.text;
                      _surname = surnameCtrl.text;
                      _province = provinceCtrl.text;
                      _town = townCtrl.text;
                      _address = addressCtrl.text;
                      _suburb = suburbCtrl.text;
                      _isProfileComplete = true;
                      _isLoadingProfile = false;
                    });
                  } catch (e) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red));
                  } finally {
                    setState(() => localLoading = false);
                  }
                },
                style: ElevatedButton.styleFrom(backgroundColor: _red, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                child: localLoading ? const CircularProgressIndicator(color: Colors.white) : const Text('Save Profile'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)), title: const Text('Logout'), content: const Text('Are you sure you want to logout?'), actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: _red, foregroundColor: Colors.white), onPressed: () => Navigator.pop(context, true), child: const Text('Logout')),
      ]),
    );
    if (ok == true) {
      await FirebaseAuth.instance.signOut();
      if (mounted) Navigator.pushReplacementNamed(context, '/');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoadingProfile) {
      return const Scaffold(backgroundColor: _bgPage, body: Center(child: CircularProgressIndicator(color: _red)));
    }

    if (!_isProfileComplete) {
      return _buildProfileSetup();
    }

    final user = FirebaseAuth.instance.currentUser;
    final username = _name.isNotEmpty ? '$_name $_surname' : (user?.email?.split('@').first ?? 'Citizen');

    return Scaffold(
      backgroundColor: _bgPage,
      appBar: AppBar(
        backgroundColor: _bgCard,
        foregroundColor: _textPrimary,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 20,
        title: RichText(text: const TextSpan(children: [TextSpan(text: 'Rapid', style: TextStyle(color: _textPrimary, fontSize: 17, fontWeight: FontWeight.w600)), TextSpan(text: 'Guard', style: TextStyle(color: _red, fontSize: 17, fontWeight: FontWeight.w600))])),
        bottom: PreferredSize(preferredSize: const Size.fromHeight(1), child: Container(height: 1, color: _border)),
        actions: [
          Container(margin: const EdgeInsets.symmetric(vertical: 10), padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(color: _greenBg, borderRadius: BorderRadius.circular(20)), child: Row(children: [Container(width: 6, height: 6, decoration: const BoxDecoration(color: _greenText, shape: BoxShape.circle)), const SizedBox(width: 5), const Text('Active', style: TextStyle(color: _greenText, fontSize: 11, fontWeight: FontWeight.w500))])),
          const SizedBox(width: 8),
          IconButton(icon: const Icon(Icons.segment_rounded, color: _textSecondary), onPressed: _showAllIncidents, tooltip: 'All Incidents'),
          IconButton(icon: const Icon(Icons.person, color: _textSecondary), onPressed: _showProfileDialog, tooltip: 'Profile'),
          PopupMenuButton<String>(icon: const Icon(Icons.more_vert, color: _textSecondary), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)), onSelected: (v) { if (v == 'logout') _logout(); }, itemBuilder: (_) => [const PopupMenuItem(value: 'logout', child: Row(children: [Icon(Icons.logout, color: _red, size: 18), SizedBox(width: 10), Text('Logout', style: TextStyle(fontSize: 14))]))]),
          const SizedBox(width: 4),
        ],
      ),
      body: _sending || _isLoadingLocation
          ? const Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [CircularProgressIndicator(color: _red), SizedBox(height: 16), Text('Sending SOS Alert…', style: TextStyle(color: _textSecondary, fontSize: 14))]))
          : RefreshIndicator(
        color: _red,
        onRefresh: () async {},
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Profile card
              GestureDetector(
                onTap: _showProfileDialog,
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: _bgCard, borderRadius: BorderRadius.circular(12), border: Border.all(color: _border)),
                  child: Row(
                    children: [
                      Container(width: 40, height: 40, decoration: BoxDecoration(color: _bgPage, borderRadius: BorderRadius.circular(10)), child: const Icon(Icons.person, color: _textSecondary, size: 22)),
                      const SizedBox(width: 12),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(username, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _textPrimary)), Text('$_town, $_province', style: const TextStyle(fontSize: 12, color: _textSecondary))])),
                      const Icon(Icons.edit, color: _textHint, size: 18),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),

              // SOS BUTTON
              Center(
                child: Column(
                  children: [
                    ScaleTransition(
                      scale: _pulseAnim,
                      child: GestureDetector(
                        onTap: _showSOSBottomSheet,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Container(width: 160, height: 160, decoration: BoxDecoration(shape: BoxShape.circle, color: _red.withOpacity(0.08))),
                            Container(width: 136, height: 136, decoration: BoxDecoration(shape: BoxShape.circle, color: _red.withOpacity(0.13))),
                            Container(
                              width: 110, height: 110,
                              decoration: BoxDecoration(shape: BoxShape.circle, color: _red, boxShadow: [BoxShadow(color: _red.withOpacity(0.35), blurRadius: 24, spreadRadius: 2, offset: const Offset(0, 4))]),
                              child: const Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                Icon(Icons.warning_amber_rounded, color: Colors.white, size: 32),
                                SizedBox(height: 2),
                                Text('SOS', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: 2)),
                                SizedBox(height: 1),
                                Text('Tap for Emergency', style: TextStyle(color: Colors.white70, fontSize: 9)),
                              ]),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Tap SOS to select emergency type',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: _textHint, fontSize: 12, height: 1.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 32),

              Container(height: 1, color: _border),
              const SizedBox(height: 20),

              // Incidents Section
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    const Text('Recent Incidents', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.8, color: _textHint)),
                    Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3), decoration: BoxDecoration(color: _bgPage, borderRadius: BorderRadius.circular(20)), child: Text('${_incidents.length}', style: const TextStyle(fontSize: 11, fontFamily: 'monospace', color: _textSecondary))),
                  ]),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(color: _bgCard, borderRadius: BorderRadius.circular(8), border: Border.all(color: _border)),
                          child: TextField(
                            controller: _searchCtrl,
                            onChanged: (v) => setState(() => _searchQuery = v),
                            style: const TextStyle(fontSize: 13, color: _textPrimary),
                            decoration: const InputDecoration(hintText: 'Search incidents…', hintStyle: TextStyle(fontSize: 13, color: _textHint), prefixIcon: Icon(Icons.search, size: 18, color: _textHint), border: InputBorder.none, contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(color: _bgCard, borderRadius: BorderRadius.circular(8), border: Border.all(color: _border)),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            value: _filterStatus,
                            style: const TextStyle(fontSize: 12, color: _textPrimary),
                            items: ['All', 'Open', 'Assigned', 'Resolved', 'Closed'].map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                            onChanged: (v) => setState(() => _filterStatus = v!),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _filtered.isEmpty
                      ? Container(padding: const EdgeInsets.symmetric(vertical: 48), alignment: Alignment.center, child: Column(children: [Icon(Icons.article_outlined, size: 48, color: Colors.grey.shade300), const SizedBox(height: 12), const Text('No incidents found', style: TextStyle(fontSize: 13, color: _textHint))]))
                      : ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) => _IncidentCard(incident: _filtered[i], onTap: () => _showIncidentDetail(_filtered[i])),
                  ),
                ],
              ),
            ],
          ),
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
          color: emergency.bg,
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

  Color get _iconBg => incident.riskScore >= 4 ? _redLight : _amberBg;
  Color get _iconColor => incident.riskScore >= 4 ? _red : _amberText;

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
        decoration: BoxDecoration(color: _bgCard, borderRadius: BorderRadius.circular(10), border: Border.all(color: _border)),
        child: Row(
          children: [
            Container(width: 40, height: 40, decoration: BoxDecoration(color: _iconBg, borderRadius: BorderRadius.circular(9)), child: Icon(_icon, color: _iconColor, size: 20)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [Text(incident.incidentType, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _textPrimary)), const SizedBox(width: 6), _StatusPill(status: incident.status)]),
                  const SizedBox(height: 2),
                  Text('#${incident.id.substring(0, 8).toUpperCase()}', style: const TextStyle(fontSize: 11, fontFamily: 'monospace', color: _textHint)),
                  Text(_formatTime(incident.timestamp), style: const TextStyle(fontSize: 11, color: _textHint)),
                ],
              ),
            ),
            Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: incident.riskScore >= 4 ? _redLight : _amberBg, borderRadius: BorderRadius.circular(6)), child: Text('${incident.riskScore}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: incident.riskScore >= 4 ? _red : _amberText))),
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
      case 'open': return _amberBg;
      case 'assigned': return _greenBg;
      case 'resolved': return _blueBg;
      default: return _bgPage;
    }
  }

  Color get _fg {
    switch (status.toLowerCase()) {
      case 'open': return _amberText;
      case 'assigned': return _greenText;
      case 'resolved': return _blueText;
      default: return _textSecondary;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2), decoration: BoxDecoration(color: _bg, borderRadius: BorderRadius.circular(20)), child: Text(status.toUpperCase(), style: TextStyle(fontSize: 9, fontWeight: FontWeight.w600, color: _fg)));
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
        Text(label, style: const TextStyle(fontSize: 13, color: _textSecondary)),
        Flexible(child: Text(value, textAlign: TextAlign.right, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: _textPrimary))),
      ]),
    );
  }
}