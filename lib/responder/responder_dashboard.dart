import 'dart:async';
import 'dart:convert';
import 'dart:math';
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

// ── Colors ────────────────────────────────────────────────────────────────
class RapidGuardColors {
  static const backgroundDark  = Color(0xFF060E20);
  static const backgroundMid   = Color(0xFF0D1B3D);
  static const shieldDark      = Color(0xFF0A1628);
  static const shieldMid       = Color(0xFF112244);
  static const shieldRim       = Color(0xFF1A3A6E);
  static const navyLight       = Color(0xFF1A3464);
  static const red             = Color(0xFFE63946);
  static const white           = Color(0xFFFFFFFF);
  static const textGrey        = Color(0xFF8A9BBF);
  static const textGreyLight   = Color(0xFFC5CFE8);
  static const textMuted       = Color(0x66FFFFFF);
  static const success         = Color(0xFF2ECC71);
  static const warning         = Color(0xFFF39C12);
  static const info            = Color(0xFF1A4080);
}

class RapidGuardGradients {
  static const background = RadialGradient(
    center: Alignment.center, radius: 1.0,
    colors: [RapidGuardColors.backgroundMid, RapidGuardColors.backgroundDark],
    stops: [0.0, 0.70],
  );
  static const shield = LinearGradient(
    begin: Alignment.topLeft, end: Alignment.bottomRight,
    colors: [Color(0xFF1A3464), RapidGuardColors.shieldDark, Color(0xFF060E1A)],
    stops: [0.0, 0.60, 1.0],
  );
}

// ── Incident Type Helper ──────────────────────────────────────────────────
class IncidentTypeHelper {
  static IconData getIcon(String? t) {
    final s = (t ?? '').toLowerCase();
    if (s.contains('fire')) return Icons.local_fire_department;
    if (s.contains('medical') || s.contains('ambulance') || s.contains('health')) return Icons.medical_services;
    if (s.contains('crime') || s.contains('robbery') || s.contains('assault') || s.contains('theft')) return Icons.security;
    if (s.contains('accident') || s.contains('crash') || s.contains('vehicle')) return Icons.car_crash;
    if (s.contains('flood') || s.contains('water')) return Icons.water;
    if (s.contains('gas') || s.contains('hazmat') || s.contains('chemical')) return Icons.warning_amber;
    if (s.contains('missing') || s.contains('person')) return Icons.person_search;
    if (s.contains('domestic')) return Icons.home;
    if (s.contains('riot') || s.contains('civil')) return Icons.groups;
    return Icons.emergency;
  }

  static Color getColor(String? t) {
    final s = (t ?? '').toLowerCase();
    if (s.contains('fire')) return const Color(0xFFFF4500);
    if (s.contains('medical') || s.contains('ambulance') || s.contains('health')) return const Color(0xFF2ECC71);
    if (s.contains('crime') || s.contains('robbery') || s.contains('assault')) return const Color(0xFFE63946);
    if (s.contains('accident') || s.contains('crash')) return const Color(0xFFF39C12);
    if (s.contains('flood') || s.contains('water')) return const Color(0xFF3498DB);
    if (s.contains('gas') || s.contains('hazmat')) return const Color(0xFF9B59B6);
    if (s.contains('missing')) return const Color(0xFF1ABC9C);
    return const Color(0xFFE63946);
  }

  static String getEmoji(String? t) {
    final s = (t ?? '').toLowerCase();
    if (s.contains('fire')) return '🔥';
    if (s.contains('medical') || s.contains('ambulance')) return '🏥';
    if (s.contains('crime') || s.contains('robbery')) return '🚨';
    if (s.contains('accident') || s.contains('crash')) return '🚗';
    if (s.contains('flood')) return '🌊';
    if (s.contains('gas') || s.contains('hazmat')) return '☣️';
    if (s.contains('missing')) return '🔍';
    return '🆘';
  }
}

// ── Address Resolver ──────────────────────────────────────────────────────
class AddressResolver {
  static final Map<String, String> _cache = {};

  static Future<String> resolve(double lat, double lng) async {
    final key = '${lat.toStringAsFixed(5)},${lng.toStringAsFixed(5)}';
    if (_cache.containsKey(key)) return _cache[key]!;
    try {
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse?format=json&lat=$lat&lon=$lng&zoom=18&addressdetails=1',
      );
      final res = await http.get(uri, headers: {'User-Agent': 'RapidGuardApp/2.0'});
      if (res.statusCode == 200) {
        final d = json.decode(res.body);
        final addr = d['address'] as Map<String, dynamic>?;
        if (addr != null) {
          final parts = <String>[];
          final houseNumber = addr['house_number']?.toString() ?? '';
          final road = addr['road']?.toString() ?? '';
          if (road.isNotEmpty) {
            parts.add(houseNumber.isNotEmpty ? '$houseNumber $road' : road);
          }
          final suburb = addr['suburb']?.toString() ?? addr['neighbourhood']?.toString() ?? '';
          if (suburb.isNotEmpty) parts.add(suburb);
          final city = addr['city']?.toString() ?? addr['town']?.toString() ?? addr['village']?.toString() ?? '';
          if (city.isNotEmpty) parts.add(city);
          final province = addr['state']?.toString() ?? '';
          if (province.isNotEmpty) parts.add(province);
          if (parts.isNotEmpty) {
            final result = parts.join(', ');
            _cache[key] = result;
            return result;
          }
        }
        final display = (d['display_name'] as String?)?.split(',').take(4).join(', ') ?? 'Unknown location';
        _cache[key] = display;
        return display;
      }
    } catch (_) {}
    return 'Location unavailable';
  }

  static Future<String> fromMap(Map<String, dynamic>? locationMap) async {
    if (locationMap == null) return 'Location unavailable';
    final lat = (locationMap['lat'] ?? locationMap['latitude'])?.toDouble();
    final lng = (locationMap['lng'] ?? locationMap['longitude'])?.toDouble();
    if (lat == null || lng == null || (lat == 0.0 && lng == 0.0)) return 'Location unavailable';
    return resolve(lat, lng);
  }
}

// ── Incoming Call Alert Widget ────────────────────────────────────────────
// Self-contained widget with its own AnimationController — no parent
// controller needed, so no lifecycle mismatch errors.
class _IncomingCallAlert extends StatefulWidget {
  final String incidentType;
  final String location;
  final bool isBackup;
  final String requesterName;
  final LatLng? responderPosition;
  final LatLng incidentLocation;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  const _IncomingCallAlert({
    required this.incidentType,
    required this.location,
    required this.isBackup,
    required this.requesterName,
    required this.responderPosition,
    required this.incidentLocation,
    required this.onAccept,
    required this.onDecline,
  });

  @override
  State<_IncomingCallAlert> createState() => _IncomingCallAlertState();
}

class _IncomingCallAlertState extends State<_IncomingCallAlert>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _pulse;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      duration: const Duration(milliseconds: 900),
      vsync: this,
    )..repeat(reverse: true);

    _pulse = Tween<double>(begin: 1.0, end: 1.05).animate(
      CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut),
    );
    _fade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _ctrl,
        curve: const Interval(0.0, 0.35, curve: Curves.easeOut),
      ),
    );
    _slide = Tween<Offset>(begin: const Offset(0, 0.07), end: Offset.zero).animate(
      CurvedAnimation(
        parent: _ctrl,
        curve: const Interval(0.0, 0.4, curve: Curves.easeOut),
      ),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Color get _accent => IncidentTypeHelper.getColor(widget.incidentType);
  String get _emoji => IncidentTypeHelper.getEmoji(widget.incidentType);

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(
        position: _slide,
        child: ScaleTransition(
          scale: _pulse,
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              gradient: RapidGuardGradients.shield,
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: _accent.withOpacity(0.75), width: 2.5),
              boxShadow: [
                BoxShadow(color: _accent.withOpacity(0.45), blurRadius: 48, spreadRadius: 6),
                BoxShadow(color: Colors.black.withOpacity(0.6), blurRadius: 24, offset: const Offset(0, 8)),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // ── Header band ──────────────────────────────────────
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
                    color: _accent.withOpacity(0.13),
                    child: Column(children: [
                      // Pulsing ring + emoji
                      AnimatedBuilder(
                        animation: _pulse,
                        builder: (_, __) => Container(
                          width: 96 * _pulse.value,
                          height: 96 * _pulse.value,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _accent.withOpacity(0.18),
                            border: Border.all(color: _accent.withOpacity(0.55), width: 2),
                          ),
                          child: Center(
                            child: Text(_emoji, style: const TextStyle(fontSize: 44)),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      // "Incoming alert" badge
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                        decoration: BoxDecoration(
                          color: _accent.withOpacity(0.22),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: _accent.withOpacity(0.5)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(widget.isBackup ? Icons.people : Icons.phone_in_talk, color: _accent, size: 14),
                            const SizedBox(width: 6),
                            Text(
                              widget.isBackup ? 'BACKUP REQUEST' : 'INCOMING ALERT',
                              style: GoogleFonts.poppins(
                                fontSize: 11, fontWeight: FontWeight.w900,
                                color: _accent, letterSpacing: 2,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        widget.incidentType,
                        style: GoogleFonts.poppins(
                          fontSize: 22, fontWeight: FontWeight.bold,
                          color: RapidGuardColors.white,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      if (widget.isBackup && widget.requesterName.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Requested by ${widget.requesterName}',
                          style: GoogleFonts.poppins(
                            fontSize: 13, color: RapidGuardColors.warning,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      // Location pill
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.3),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.location_on, color: RapidGuardColors.red, size: 14),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                widget.location,
                                style: GoogleFonts.poppins(fontSize: 12, color: RapidGuardColors.textGreyLight),
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ]),
                  ),

                  // ── Mini map (hidden when position unknown) ──────────
                  if (widget.responderPosition != null) ...[
                    const SizedBox(height: 2),
                    LayoutBuilder(builder: (context, constraints) {
                      final h = (MediaQuery.of(context).size.height * 0.20).clamp(120.0, 200.0);
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: SizedBox(
                            height: h,
                            child: ResponsiveMap(
                              startPoint: widget.responderPosition!,
                              endPoint: widget.incidentLocation,
                              incidentType: widget.incidentType,
                              showRoute: true,
                            ),
                          ),
                        ),
                      );
                    }),
                  ],

                  // ── Accept / Decline ─────────────────────────────────
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                    child: Row(children: [
                      Expanded(child: _AlertActionButton(
                        icon: Icons.call,
                        label: 'ACCEPT',
                        color: RapidGuardColors.success,
                        onTap: widget.onAccept,
                      )),
                      const SizedBox(width: 14),
                      Expanded(child: _AlertActionButton(
                        icon: Icons.call_end,
                        label: 'DECLINE',
                        color: RapidGuardColors.red,
                        outlined: true,
                        onTap: widget.onDecline,
                      )),
                    ]),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Alert Action Button ───────────────────────────────────────────────────
class _AlertActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final bool outlined;
  final VoidCallback onTap;

  const _AlertActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    this.outlined = false,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          color: outlined ? Colors.transparent : color,
          borderRadius: BorderRadius.circular(14),
          border: outlined ? Border.all(color: color, width: 2) : null,
          boxShadow: outlined ? null : [BoxShadow(color: color.withOpacity(0.45), blurRadius: 14)],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: outlined ? color : Colors.white, size: 30),
          const SizedBox(height: 6),
          Text(label, style: GoogleFonts.poppins(
            fontWeight: FontWeight.bold, fontSize: 13,
            color: outlined ? color : Colors.white,
          )),
        ]),
      ),
    );
  }
}

// ── Responder Chat Screen ─────────────────────────────────────────────────
class ResponderChatScreen extends StatefulWidget {
  final String incidentId;
  final String currentUserId;
  final String currentUserName;
  final String otherUserId;
  final String otherUserName;
  final String incidentType;

  const ResponderChatScreen({
    super.key,
    required this.incidentId,
    required this.currentUserId,
    required this.currentUserName,
    required this.otherUserId,
    required this.otherUserName,
    required this.incidentType,
  });

  @override
  State<ResponderChatScreen> createState() => _ResponderChatScreenState();
}

class _ResponderChatScreenState extends State<ResponderChatScreen> {
  final TextEditingController _ctrl = TextEditingController();
  final ScrollController _scroll = ScrollController();

  String get _chatId {
    final ids = [widget.currentUserId, widget.otherUserId]..sort();
    return '${ids[0]}_${ids[1]}_${widget.incidentId}';
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send(String text) async {
    if (text.trim().isEmpty) return;
    _ctrl.clear();
    await FirebaseFirestore.instance
        .collection('responderChats').doc(_chatId).collection('messages')
        .add({
      'senderId': widget.currentUserId,
      'senderName': widget.currentUserName,
      'message': text.trim(),
      'timestamp': FieldValue.serverTimestamp(),
      'incidentId': widget.incidentId,
      'read': false,
    });
    await FirebaseFirestore.instance
        .collection('users').doc(widget.otherUserId).collection('notifications')
        .add({
      'title': '💬 ${widget.currentUserName}',
      'message': text.trim(),
      'incidentId': widget.incidentId,
      'type': 'chat',
      'chatId': _chatId,
      'timestamp': FieldValue.serverTimestamp(),
      'read': false,
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  static const _quickReplies = [
    '🚗 En route', '📍 On scene', '✅ Situation controlled',
    '🆘 Need more backup', '🏥 Casualty confirmed', '🔥 Fire spreading',
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: RapidGuardColors.backgroundDark,
      appBar: AppBar(
        backgroundColor: RapidGuardColors.shieldDark,
        leading: IconButton(icon: const Icon(Icons.arrow_back, color: RapidGuardColors.white), onPressed: () => Navigator.pop(context)),
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('💬 ${widget.otherUserName}', style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
          Text('${IncidentTypeHelper.getEmoji(widget.incidentType)} ${widget.incidentType}', style: GoogleFonts.poppins(fontSize: 11, color: RapidGuardColors.textGrey)),
        ]),
        actions: [
          Container(
            margin: const EdgeInsets.all(8),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: RapidGuardColors.success.withOpacity(0.2),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: RapidGuardColors.success.withOpacity(0.4)),
            ),
            child: Row(children: [
              Container(width: 6, height: 6, decoration: const BoxDecoration(color: RapidGuardColors.success, shape: BoxShape.circle)),
              const SizedBox(width: 4),
              Text('SECURE', style: GoogleFonts.poppins(fontSize: 10, color: RapidGuardColors.success, fontWeight: FontWeight.bold)),
            ]),
          ),
        ],
      ),
      body: Column(children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          color: IncidentTypeHelper.getColor(widget.incidentType).withOpacity(0.15),
          child: Row(children: [
            Icon(IncidentTypeHelper.getIcon(widget.incidentType), color: IncidentTypeHelper.getColor(widget.incidentType), size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text('Incident Channel: ${widget.incidentType}', style: GoogleFonts.poppins(fontSize: 12, color: RapidGuardColors.textGreyLight, fontWeight: FontWeight.w500))),
            Text('🔒 Secure', style: GoogleFonts.poppins(fontSize: 10, color: RapidGuardColors.textGrey)),
          ]),
        ),
        SizedBox(
          height: 42,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            children: _quickReplies.map((msg) => GestureDetector(
              onTap: () => _send(msg),
              child: Container(
                margin: const EdgeInsets.only(right: 8),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: RapidGuardColors.shieldMid,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: RapidGuardColors.shieldRim),
                ),
                child: Text(msg, style: GoogleFonts.poppins(fontSize: 11, color: RapidGuardColors.textGreyLight)),
              ),
            )).toList(),
          ),
        ),
        Expanded(
          child: StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance
                .collection('responderChats').doc(_chatId).collection('messages')
                .orderBy('timestamp').snapshots(),
            builder: (context, snap) {
              if (!snap.hasData) return const Center(child: CircularProgressIndicator(color: RapidGuardColors.red));
              final msgs = snap.data!.docs;
              if (msgs.isEmpty) return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.chat_bubble_outline, size: 48, color: RapidGuardColors.textGrey),
                const SizedBox(height: 12),
                Text('Start coordinating', style: GoogleFonts.poppins(color: RapidGuardColors.textGrey)),
              ]));
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
              });
              return ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.all(12),
                itemCount: msgs.length,
                itemBuilder: (context, i) {
                  final data = msgs[i].data() as Map<String, dynamic>;
                  final isMe = data['senderId'] == widget.currentUserId;
                  final ts = data['timestamp'] as Timestamp?;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      mainAxisAlignment: isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (!isMe) ...[
                          CircleAvatar(radius: 14, backgroundColor: RapidGuardColors.info, child: Text((data['senderName'] ?? 'R')[0].toUpperCase(), style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold))),
                          const SizedBox(width: 6),
                        ],
                        Flexible(child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: isMe ? RapidGuardColors.info : RapidGuardColors.shieldMid,
                            borderRadius: BorderRadius.only(
                              topLeft: const Radius.circular(16),
                              topRight: const Radius.circular(16),
                              bottomLeft: isMe ? const Radius.circular(16) : const Radius.circular(4),
                              bottomRight: isMe ? const Radius.circular(4) : const Radius.circular(16),
                            ),
                            border: Border.all(color: isMe ? RapidGuardColors.info.withOpacity(0.3) : RapidGuardColors.shieldRim),
                          ),
                          child: Column(crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
                            Text(data['message'] ?? '', style: GoogleFonts.poppins(color: RapidGuardColors.white, fontSize: 13)),
                            const SizedBox(height: 4),
                            Text(ts != null ? DateFormat('HH:mm').format(ts.toDate()) : '', style: GoogleFonts.poppins(fontSize: 10, color: RapidGuardColors.textMuted)),
                          ]),
                        )),
                        if (isMe) ...[
                          const SizedBox(width: 6),
                          CircleAvatar(radius: 14, backgroundColor: RapidGuardColors.red, child: Text(widget.currentUserName[0].toUpperCase(), style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold))),
                        ],
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
          decoration: BoxDecoration(
            color: RapidGuardColors.shieldDark,
            border: Border(top: BorderSide(color: RapidGuardColors.shieldRim)),
          ),
          child: SafeArea(top: false, child: Row(children: [
            Expanded(child: Container(
              decoration: BoxDecoration(
                color: RapidGuardColors.shieldMid,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: RapidGuardColors.shieldRim),
              ),
              child: TextField(
                controller: _ctrl,
                style: GoogleFonts.poppins(color: RapidGuardColors.white, fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'Message ${widget.otherUserName}...',
                  hintStyle: GoogleFonts.poppins(color: RapidGuardColors.textGrey, fontSize: 13),
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                ),
                onSubmitted: _send,
                maxLines: null,
              ),
            )),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: () => _send(_ctrl.text),
              child: Container(width: 48, height: 48, decoration: const BoxDecoration(color: RapidGuardColors.red, shape: BoxShape.circle), child: const Icon(Icons.send, color: Colors.white, size: 20)),
            ),
          ])),
        ),
      ]),
    );
  }
}

// ── Responsive Map ────────────────────────────────────────────────────────
class ResponsiveMap extends StatefulWidget {
  final LatLng startPoint;
  final LatLng endPoint;
  final bool showRoute;
  final String? incidentType;
  final VoidCallback? onRouteLoaded;
  final Function(String)? onVoiceInstruction;

  const ResponsiveMap({
    super.key,
    required this.startPoint,
    required this.endPoint,
    this.showRoute = true,
    this.incidentType,
    this.onRouteLoaded,
    this.onVoiceInstruction,
  });

  @override
  State<ResponsiveMap> createState() => _ResponsiveMapState();
}

class _ResponsiveMapState extends State<ResponsiveMap> {
  List<LatLng> _route = [];
  bool _loading = false;
  List<Map<String, dynamic>> _instructions = [];
  int _instrIdx = 0;
  bool _voiceOn = true;
  bool _satellite = false;
  double _totalKm = 0;
  int _estMin = 0;
  final MapController _map = MapController();
  final FlutterTts _tts = FlutterTts();

  static const _street = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const _sat = 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';
  static const _satLabels = 'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}';

  @override
  void initState() {
    super.initState();
    _tts.setLanguage('en-US');
    _tts.setSpeechRate(0.5);
    _fetchRoute();
  }

  @override
  void dispose() { _tts.stop(); super.dispose(); }

  Future<void> _speak(String t) async {
    if (_voiceOn) { await _tts.speak(t); widget.onVoiceInstruction?.call(t); }
  }

  Future<void> _fetchRoute() async {
    if (!widget.showRoute) return;
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final url = 'https://router.project-osrm.org/route/v1/driving/'
          '${widget.startPoint.longitude},${widget.startPoint.latitude};'
          '${widget.endPoint.longitude},${widget.endPoint.latitude}'
          '?overview=full&geometries=geojson&steps=true&alternatives=true';
      final res = await http.get(Uri.parse(url));
      if (!mounted) return;
      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        if (data['routes'] != null && (data['routes'] as List).isNotEmpty) {
          final routes = List.from(data['routes'])
            ..sort((a, b) => (a['distance'] as num).compareTo(b['distance'] as num));
          final best = routes[0];
          _totalKm = (best['distance'] as num) / 1000;
          _estMin = ((best['duration'] as num) / 60).round();
          _route = (best['geometry']['coordinates'] as List)
              .map((c) => LatLng(c[1].toDouble(), c[0].toDouble()))
              .toList();
          _instructions = [];
          final steps = best['legs']?[0]?['steps'] as List? ?? [];
          for (final step in steps) {
            final man = step['maneuver'] as Map?;
            final instr = _buildInstr(man, step as Map);
            if (instr.isNotEmpty) {
              _instructions.add({
                'instruction': instr,
                'distance': step['distance'] ?? 0,
                'type': man?['type'] ?? '',
                'modifier': man?['modifier'] ?? '',
              });
            }
          }
          if (mounted) setState(() {});
          widget.onRouteLoaded?.call();
          if (_instructions.isNotEmpty) {
            _speak('Navigating. ${_fmt(_totalKm)} to destination. ${_instructions[0]['instruction']}');
          }
        }
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _buildInstr(Map? man, Map step) {
    if (man == null) return '';
    final type = man['type'] as String? ?? '';
    final mod  = man['modifier'] as String? ?? '';
    final name = step['name'] as String? ?? '';
    switch (type) {
      case 'depart':     return 'Head ${mod.isNotEmpty ? mod : 'forward'}${name.isNotEmpty ? ' on $name' : ''}';
      case 'arrive':     return 'You have arrived';
      case 'turn':       return 'Turn ${mod.contains('left') ? 'left' : mod.contains('right') ? 'right' : mod}${name.isNotEmpty ? ' onto $name' : ''}';
      case 'continue':   return 'Continue straight${name.isNotEmpty ? ' on $name' : ''}';
      case 'roundabout': return 'Enter roundabout${name.isNotEmpty ? ', exit onto $name' : ''}';
      case 'merge':      return 'Merge ${mod.isNotEmpty ? mod : 'ahead'}${name.isNotEmpty ? ' onto $name' : ''}';
      case 'fork':       return 'Keep ${mod.contains('left') ? 'left' : mod.contains('right') ? 'right' : 'straight'}${name.isNotEmpty ? ' on $name' : ''}';
      default:           return name.isNotEmpty ? 'Continue on $name' : '';
    }
  }

  String _fmt(double km) => km < 1 ? '${(km * 1000).toInt()} m' : '${km.toStringAsFixed(1)} km';

  IconData _manIcon(String type, String mod) {
    switch (type) {
      case 'turn':        return mod.contains('left') ? Icons.turn_left : mod.contains('right') ? Icons.turn_right : Icons.straight;
      case 'arrive':      return Icons.location_on;
      case 'depart':      return Icons.navigation;
      case 'roundabout':  return Icons.roundabout_left;
      case 'merge':       return Icons.merge;
      case 'fork':        return mod.contains('left') ? Icons.fork_left : Icons.fork_right;
      default:            return Icons.straight;
    }
  }

  Widget _btn({required IconData icon, required Color color, required VoidCallback onTap, required String tip}) =>
      Tooltip(
        message: tip,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 40, height: 40,
            decoration: BoxDecoration(
              color: RapidGuardColors.shieldDark.withOpacity(0.92),
              shape: BoxShape.circle,
              border: Border.all(color: color.withOpacity(0.5), width: 1.5),
              boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 6)],
            ),
            child: Icon(icon, color: color, size: 20),
          ),
        ),
      );

  Widget _incidentMarker() {
    final c = IncidentTypeHelper.getColor(widget.incidentType);
    final e = IncidentTypeHelper.getEmoji(widget.incidentType);
    return SizedBox(width: 64, height: 64, child: Stack(alignment: Alignment.center, children: [
      Container(width: 64, height: 64, decoration: BoxDecoration(color: c.withOpacity(0.3), shape: BoxShape.circle)),
      Container(
        width: 48, height: 48,
        decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2), boxShadow: [BoxShadow(color: c.withOpacity(0.8), blurRadius: 12, spreadRadius: 4)]),
        child: Center(child: Text(e, style: const TextStyle(fontSize: 22))),
      ),
    ]));
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      FlutterMap(
        mapController: _map,
        options: MapOptions(initialCenter: widget.startPoint, initialZoom: 14, interactionOptions: const InteractionOptions(enableMultiFingerGestureRace: false)),
        children: [
          TileLayer(urlTemplate: _satellite ? _sat : _street, userAgentPackageName: 'com.rapidguard.app', tileProvider: CancellableNetworkTileProvider()),
          if (_satellite) TileLayer(urlTemplate: _satLabels, userAgentPackageName: 'com.rapidguard.app', tileProvider: CancellableNetworkTileProvider()),
          if (_route.isNotEmpty && !_loading) PolylineLayer(polylines: [
            Polyline(points: _route, color: Colors.black.withOpacity(0.25), strokeWidth: 8),
            Polyline(points: _route, color: const Color(0xFF2196F3), strokeWidth: 5, borderColor: Colors.white, borderStrokeWidth: 1),
          ]),
          MarkerLayer(markers: [
            Marker(point: widget.startPoint, width: 52, height: 52, child: Container(
              decoration: BoxDecoration(color: const Color(0xFF1A4080), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2.5), boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 6)]),
              child: const Icon(Icons.directions_car, color: Colors.white, size: 26),
            )),
            Marker(point: widget.endPoint, width: 64, height: 64, child: _incidentMarker()),
          ]),
        ],
      ),
      if (_loading) Container(color: Colors.black54, child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const CircularProgressIndicator(color: RapidGuardColors.red),
        const SizedBox(height: 12),
        Text('Calculating shortest route...', style: GoogleFonts.poppins(color: Colors.white, fontSize: 13)),
      ]))),
      if (_instructions.isNotEmpty && !_loading) Positioned(top: 12, left: 12, right: 12, child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: RapidGuardColors.shieldDark.withOpacity(0.95), borderRadius: BorderRadius.circular(12), border: Border.all(color: RapidGuardColors.shieldRim), boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 8)]),
        child: Column(children: [
          Row(children: [
            Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: const Color(0xFF2196F3).withOpacity(0.2), borderRadius: BorderRadius.circular(8)),
                child: Icon(_manIcon(_instructions[_instrIdx]['type'] as String, _instructions[_instrIdx]['modifier'] as String), color: const Color(0xFF2196F3), size: 22)),
            const SizedBox(width: 10),
            Expanded(child: Text(_instructions[_instrIdx]['instruction'] as String, style: GoogleFonts.poppins(color: RapidGuardColors.white, fontSize: 13, fontWeight: FontWeight.w600), maxLines: 2, overflow: TextOverflow.ellipsis)),
          ]),
          if (_instructions.length > 1) ...[
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              TextButton.icon(onPressed: () { if (_instrIdx > 0) { setState(() => _instrIdx--); _speak(_instructions[_instrIdx]['instruction'] as String); } }, icon: const Icon(Icons.chevron_left, size: 16, color: RapidGuardColors.textGrey), label: Text('Prev', style: GoogleFonts.poppins(fontSize: 11, color: RapidGuardColors.textGrey)), style: TextButton.styleFrom(minimumSize: Size.zero, padding: EdgeInsets.zero)),
              Text('${_instrIdx + 1} / ${_instructions.length}', style: GoogleFonts.poppins(fontSize: 11, color: RapidGuardColors.textGrey)),
              TextButton.icon(onPressed: () { if (_instrIdx < _instructions.length - 1) { setState(() => _instrIdx++); _speak(_instructions[_instrIdx]['instruction'] as String); } }, icon: Text('Next', style: GoogleFonts.poppins(fontSize: 11, color: RapidGuardColors.textGrey)), label: const Icon(Icons.chevron_right, size: 16, color: RapidGuardColors.textGrey), style: TextButton.styleFrom(minimumSize: Size.zero, padding: EdgeInsets.zero)),
            ]),
          ],
        ]),
      )),
      Positioned(bottom: 16, left: 12, child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(color: RapidGuardColors.shieldDark.withOpacity(0.93), borderRadius: BorderRadius.circular(10), border: Border.all(color: RapidGuardColors.shieldRim)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.straighten, size: 14, color: Color(0xFF2196F3)),
            const SizedBox(width: 4),
            Text(_fmt(_totalKm), style: GoogleFonts.poppins(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
            const SizedBox(width: 12),
            const Icon(Icons.timer, size: 14, color: RapidGuardColors.warning),
            const SizedBox(width: 4),
            Text('~$_estMin min', style: GoogleFonts.poppins(color: RapidGuardColors.warning, fontSize: 12)),
          ]),
          if (widget.incidentType != null) Row(children: [
            Text(IncidentTypeHelper.getEmoji(widget.incidentType), style: const TextStyle(fontSize: 12)),
            const SizedBox(width: 4),
            Text(widget.incidentType!, style: GoogleFonts.poppins(color: RapidGuardColors.textGrey, fontSize: 11)),
          ]),
        ]),
      )),
      Positioned(bottom: 16, right: 12, child: Column(children: [
        _btn(icon: _voiceOn ? Icons.volume_up : Icons.volume_off, color: _voiceOn ? RapidGuardColors.success : RapidGuardColors.shieldRim, onTap: () { setState(() => _voiceOn = !_voiceOn); if (!_voiceOn) _tts.stop(); }, tip: 'Voice'),
        const SizedBox(height: 8),
        _btn(icon: _satellite ? Icons.map : Icons.satellite, color: _satellite ? RapidGuardColors.warning : RapidGuardColors.navyLight, onTap: () => setState(() => _satellite = !_satellite), tip: _satellite ? 'Street View' : 'Satellite'),
        const SizedBox(height: 8),
        _btn(icon: Icons.my_location, color: RapidGuardColors.info, onTap: () => _map.move(widget.startPoint, 16), tip: 'My Location'),
        const SizedBox(height: 8),
        _btn(icon: Icons.fit_screen, color: RapidGuardColors.shieldMid, onTap: () {
          if (_route.isEmpty) return;
          final lats = _route.map((p) => p.latitude).toList();
          final lngs = _route.map((p) => p.longitude).toList();
          _map.fitCamera(CameraFit.bounds(bounds: LatLngBounds(LatLng(lats.reduce(min), lngs.reduce(min)), LatLng(lats.reduce(max), lngs.reduce(max))), padding: const EdgeInsets.all(40)));
        }, tip: 'Fit Route'),
      ])),
      if (_satellite) Positioned(top: _instructions.isNotEmpty ? 120 : 12, right: 60, child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(6)),
        child: Row(children: [
          const Icon(Icons.satellite_alt, color: RapidGuardColors.warning, size: 12),
          const SizedBox(width: 4),
          Text('SATELLITE', style: GoogleFonts.poppins(color: RapidGuardColors.warning, fontSize: 9, fontWeight: FontWeight.bold, letterSpacing: 1)),
        ]),
      )),
    ]);
  }
}

// ── Incident Report Model ─────────────────────────────────────────────────
class IncidentReport {
  final String id;
  final String incidentType;
  final String location;
  final String responderName;
  final String reportedByEmail;
  final List<String> photoUrls;
  final List<String> notes;
  final DateTime timestamp;
  final String status;
  final String outcome;
  final LatLng? latLng;

  IncidentReport({
    required this.id, required this.incidentType, required this.location,
    required this.responderName, required this.reportedByEmail,
    required this.photoUrls, required this.notes, required this.timestamp,
    required this.status, required this.outcome, this.latLng,
  });

  static Future<IncidentReport> fromMap(String id, Map<String, dynamic> map) async {
    final photos = ((map['responderPhotos'] as List?) ?? []).map((p) => p['image'] as String).toList();
    final notesList = ((map['responderActions'] as List?) ?? []).map((n) => n['note'] as String).toList();
    final lat = map['location']?['lat']?.toDouble();
    final lng = map['location']?['lng']?.toDouble();

    String address = map['locationAddress'] as String? ?? '';
    if (address.isEmpty || address.contains(',') && _looksLikeCoords(address)) {
      address = await AddressResolver.fromMap(map['location'] as Map<String, dynamic>?);
    }

    return IncidentReport(
      id: id, incidentType: map['incidentType'] ?? 'Unknown',
      location: address.isNotEmpty ? address : 'Location unavailable',
      responderName: map['responderName'] ?? 'Unknown',
      reportedByEmail: map['userEmail'] ?? '',
      photoUrls: photos, notes: notesList,
      timestamp: (map['timestamp'] as Timestamp?)?.toDate() ?? DateTime.now(),
      status: map['status'] ?? 'unknown',
      outcome: map['outcome'] ?? 'unknown',
      latLng: (lat != null && lng != null) ? LatLng(lat, lng) : null,
    );
  }

  static bool _looksLikeCoords(String s) => RegExp(r'^-?\d+\.\d+').hasMatch(s.trim());
}

// ── Main Dashboard ────────────────────────────────────────────────────────
class ResponderDashboard extends StatefulWidget {
  const ResponderDashboard({super.key});
  @override
  State<ResponderDashboard> createState() => _ResponderDashboardState();
}

class _ResponderDashboardState extends State<ResponderDashboard> with TickerProviderStateMixin {
  int _selectedIndex = 0;
  String? responderName;
  String? responderStatus = 'available';
  LatLng? _pos;
  String _placeName = 'Fetching...';
  bool _loadingPlace = false;

  int _assignedCount = 0, _resolvedToday = 0, _successCount = 0, _failCount = 0;
  bool _requestingBackup = false, _alertActive = false;

  Timer? _locationTimer;
  StreamSubscription<QuerySnapshot>? _notifSub;
  StreamSubscription<DocumentSnapshot>? _incidentSub;
  List<Map<String, dynamic>> _notifications = [];
  List<Map<String, dynamic>> _nearbyIncidents = [];

  String? _currentIncidentId;
  Map<String, dynamic>? _currentIncident;
  LatLng? _incidentPos;
  bool _liveTracking = false, _uploading = false;
  bool _isBackupResponder = false;
  String? _backupRequesterId, _backupRequesterName;

  List<Map<String, dynamic>> _localPhotos = [];
  List<Map<String, dynamic>> _localNotes = [];

  String _searchQuery = '', _filterStatus = 'all', _timeFilter = 'today';

  final Map<String, String> _placeCache = {};
  final _notifPlugin = FlutterLocalNotificationsPlugin();
  final _tts = FlutterTts();

  // ── Bell animation only (pulse moved into _IncomingCallAlert) ──
  late AnimationController _bellCtrl;
  late Animation<double> _bellAnim;

  @override
  void initState() {
    super.initState();
    _bellCtrl = AnimationController(duration: const Duration(milliseconds: 500), vsync: this);
    _bellAnim = Tween<double>(begin: 0, end: 1).animate(CurvedAnimation(parent: _bellCtrl, curve: Curves.easeInOut));

    _tts.setLanguage('en-US');
    _tts.setSpeechRate(0.5);
    _initNotifPlugin();
    _loadResponderData();
    _loadStats();
    _startLocTracking();
    _getCurrentLocation();
    _listenNotifications();
    _findNearbyIncidents();
  }

  @override
  void dispose() {
    _bellCtrl.dispose();
    _locationTimer?.cancel();
    _notifSub?.cancel();
    _incidentSub?.cancel();
    _tts.stop();
    super.dispose();
  }

  Future<void> _initNotifPlugin() async {
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings();
    await _notifPlugin.initialize(const InitializationSettings(android: android, iOS: ios));
  }

  Future<void> _pushOsNotification(String title, String body) async {
    const androidDetails = AndroidNotificationDetails(
      'rapidguard_alerts', 'RapidGuard Alerts',
      channelDescription: 'Emergency incident alerts',
      importance: Importance.max, priority: Priority.high,
      fullScreenIntent: true, playSound: true,
      sound: RawResourceAndroidNotificationSound('alert'),
      enableVibration: true,
    );
    const iosDetails = DarwinNotificationDetails(presentAlert: true, presentBadge: true, presentSound: true);
    await _notifPlugin.show(
      DateTime.now().millisecondsSinceEpoch % 100000,
      title, body,
      const NotificationDetails(android: androidDetails, iOS: iosDetails),
    );
  }

  Future<void> _speak(String t) => _tts.speak(t);

  // ── FIXED: Call-style alert dialog ───────────────────────────────────
  Future<void> _showCallAlert({
    required String incidentId,
    required String incidentType,
    required String location,
    required LatLng incidentLocation,
    required Map<String, dynamic> incidentData,
    bool isBackup = false,
    String requesterName = '',
    String requesterId = '',
  }) async {
    if (_alertActive) return;
    if (!mounted) return;

    setState(() => _alertActive = true);
    HapticFeedback.heavyImpact();

    final emoji = IncidentTypeHelper.getEmoji(incidentType);

    // Fire-and-forget so the dialog appears immediately without waiting
    unawaited(_speak(isBackup
        ? 'Backup request! $emoji $incidentType at $location. Requested by $requesterName.'
        : 'Emergency alert! $emoji $incidentType incident at $location.'));

    unawaited(_pushOsNotification(
      isBackup ? '🚨 BACKUP REQUESTED by $requesterName' : '🚨 NEW INCIDENT',
      '$emoji $incidentType — $location',
    ));

    try {
      await showDialog(
        context: context,
        barrierDismissible: false,
        barrierColor: Colors.black87,
        builder: (ctx) => PopScope(
          canPop: false,
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: _IncomingCallAlert(
                    incidentType: incidentType,
                    location: location,
                    isBackup: isBackup,
                    requesterName: requesterName,
                    responderPosition: _pos,
                    incidentLocation: incidentLocation,
                    onAccept: () {
                      Navigator.of(ctx).pop();
                      if (isBackup) {
                        _acceptBackup(incidentId, incidentLocation, incidentData, requesterId, requesterName);
                      } else {
                        _acceptAssignment(incidentId, incidentLocation, incidentData);
                      }
                    },
                    onDecline: () {
                      Navigator.of(ctx).pop();
                      if (!isBackup) _declineAssignment(incidentId, 'Declined');
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    } finally {
      // Always reset flag + stop bell animation, even if an error occurred
      if (mounted) {
        setState(() => _alertActive = false);
        _bellCtrl.stop();
        _bellCtrl.reset();
      }
    }
  }

  // ── Listen for notifications ──────────────────────────────────────────
  void _listenNotifications() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    _notifSub = FirebaseFirestore.instance
        .collection('users').doc(user.uid).collection('notifications')
        .orderBy('timestamp', descending: true)
        .snapshots().listen((snap) async {
      final fresh = snap.docs.map((d) => {'id': d.id, ...d.data()}).toList();
      if (mounted) setState(() => _notifications = fresh);
      for (final n in fresh) {
        if (n['read'] != false) continue;
        final incidentId = n['incidentId'] as String?;
        final type = n['type'] as String? ?? '';
        if (type == 'backup' && incidentId != null && !_alertActive) {
          final doc = await FirebaseFirestore.instance.collection('incidents').doc(incidentId).get();
          if (doc.exists && mounted) {
            final d = doc.data()!;
            final lat = (d['location']?['lat'] ?? 0.0).toDouble();
            final lng = (d['location']?['lng'] ?? 0.0).toDouble();
            if (lat != 0.0 && lng != 0.0) {
              final addr = n['locationAddress'] as String? ?? await AddressResolver.resolve(lat, lng);
              if (mounted) {
                _showCallAlert(incidentId: incidentId, incidentType: d['incidentType'] ?? 'Emergency', location: addr, incidentLocation: LatLng(lat, lng), incidentData: d, isBackup: true, requesterName: n['requesterName'] ?? 'A responder', requesterId: n['requesterId'] ?? '');
              }
            }
          }
        } else if (type != 'backup' && type != 'chat' && incidentId != null && !_alertActive && _currentIncidentId == null) {
          final doc = await FirebaseFirestore.instance.collection('incidents').doc(incidentId).get();
          if (doc.exists && mounted) {
            final d = doc.data()!;
            final lat = (d['location']?['lat'] ?? 0.0).toDouble();
            final lng = (d['location']?['lng'] ?? 0.0).toDouble();
            if (lat != 0.0 && lng != 0.0) {
              final addr = n['locationAddress'] as String? ?? await AddressResolver.resolve(lat, lng);
              if (mounted) {
                _showCallAlert(incidentId: incidentId, incidentType: d['incidentType'] ?? 'Emergency', location: addr, incidentLocation: LatLng(lat, lng), incidentData: d);
              }
            }
          }
        }
        // Animate bell
        if (mounted) {
          _bellCtrl.repeat(reverse: true);
          _snack('🔔 ${n['title']}: ${n['message']}', type == 'backup' ? RapidGuardColors.warning : RapidGuardColors.red);
        }
        await FirebaseFirestore.instance
            .collection('users').doc(user.uid).collection('notifications')
            .doc(n['id'] as String).update({'read': true});
      }
    });
  }

  Future<void> _acceptBackup(String incidentId, LatLng loc, Map<String, dynamic> data, String requesterId, String requesterName) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    await FirebaseFirestore.instance.collection('users').doc(user.uid).update({'status': 'busy'});
    await FirebaseFirestore.instance.collection('incidents').doc(incidentId).update({'backupAccepted': true, 'backupResponderId': user.uid, 'backupResponderName': responderName, 'backupAcceptedAt': FieldValue.serverTimestamp()});
    setState(() {
      responderStatus = 'busy'; _currentIncidentId = incidentId; _currentIncident = data;
      _incidentPos = loc; _liveTracking = true; _isBackupResponder = true;
      _backupRequesterId = requesterId; _backupRequesterName = requesterName;
      _localPhotos = []; _localNotes = [];
    });
    await _speak('Backup accepted. Navigating to ${data['incidentType'] ?? 'incident'} location.');
    _snack('✅ Backup accepted! Chat with $requesterName now open.', RapidGuardColors.success);
    _incidentSub = FirebaseFirestore.instance.collection('incidents').doc(incidentId).snapshots().listen((s) {
      if (s.exists && s.data()?['status'] == 'resolved') _closeBackupView();
    });
    _showActiveIncidentSheet(backupMode: true, requesterId: requesterId, requesterName: requesterName);
  }

  Future<void> _closeBackupView() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) await FirebaseFirestore.instance.collection('users').doc(user.uid).update({'status': 'available'});
    setState(() { responderStatus = 'available'; _currentIncidentId = null; _currentIncident = null; _incidentPos = null; _liveTracking = false; _isBackupResponder = false; _backupRequesterId = null; _backupRequesterName = null; });
    _incidentSub?.cancel();
    if (mounted && Navigator.canPop(context)) Navigator.pop(context);
    _snack('Incident resolved. You are now available.', RapidGuardColors.success);
    await _speak('Incident resolved. You are now available.');
    _loadStats(); _findNearbyIncidents();
  }

  Future<void> _acceptAssignment(String incidentId, LatLng loc, Map<String, dynamic> data) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    await FirebaseFirestore.instance.collection('users').doc(user.uid).update({'status': 'busy'});
    await FirebaseFirestore.instance.collection('incidents').doc(incidentId).update({'status': 'inProgress', 'assignedResponder': user.uid, 'responderName': responderName, 'acceptedAt': FieldValue.serverTimestamp()});
    setState(() { responderStatus = 'busy'; _currentIncidentId = incidentId; _currentIncident = data; _incidentPos = loc; _liveTracking = true; _isBackupResponder = false; _localPhotos = []; _localNotes = []; });
    _snack('✅ Assignment accepted!', RapidGuardColors.success);
    await _speak('Incident accepted. Navigating to location.');
    _loadStats();
    _incidentSub = FirebaseFirestore.instance.collection('incidents').doc(incidentId).snapshots().listen((s) {
      if (s.exists && s.data()?['status'] == 'resolved') {
        if (mounted) setState(() { _currentIncidentId = null; _currentIncident = null; _incidentPos = null; _liveTracking = false; responderStatus = 'available'; _localPhotos = []; _localNotes = []; });
        _incidentSub?.cancel(); _loadStats(); _findNearbyIncidents();
        _speak('Incident resolved. You are now available.');
      }
    });
    _showActiveIncidentSheet();
  }

  Future<void> _declineAssignment(String incidentId, String reason) async {
    await FirebaseFirestore.instance.collection('incidents').doc(incidentId).update({'updates': FieldValue.arrayUnion([{'status': 'declined', 'message': reason}])});
    _snack('Assignment declined', RapidGuardColors.warning);
  }

  Future<void> _resolveIncident(String incidentId, bool success, String summary) async {
    if (_localPhotos.isEmpty || _localNotes.isEmpty) {
      _snack('Please add photos and notes before resolving', RapidGuardColors.warning);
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
    if (user != null) await FirebaseFirestore.instance.collection('users').doc(user.uid).update({'status': 'available'});
    setState(() { responderStatus = 'available'; _currentIncidentId = null; _currentIncident = null; _incidentPos = null; _liveTracking = false; _localPhotos = []; _localNotes = []; });
    _incidentSub?.cancel();
    if (Navigator.canPop(context)) Navigator.pop(context);
    _snack(success ? '✅ Incident resolved successfully' : '❌ Incident closed as unsuccessful', success ? RapidGuardColors.success : RapidGuardColors.red);
    await _speak(success ? 'Incident resolved successfully.' : 'Incident closed as unsuccessful.');
    _loadStats(); _findNearbyIncidents();
  }

  void _showResolutionDialog(String incidentId) {
    final ctrl = TextEditingController();
    bool success = true;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) => AlertDialog(
        backgroundColor: RapidGuardColors.shieldDark,
        title: Text('Resolve Incident', style: GoogleFonts.poppins(color: RapidGuardColors.white, fontWeight: FontWeight.bold)),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Was the response successful?', style: GoogleFonts.poppins(color: RapidGuardColors.textGreyLight)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: GestureDetector(onTap: () => setS(() => success = true), child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(color: success ? RapidGuardColors.success.withOpacity(0.2) : RapidGuardColors.shieldMid, borderRadius: BorderRadius.circular(10), border: Border.all(color: success ? RapidGuardColors.success : RapidGuardColors.shieldRim, width: success ? 2 : 1)),
              child: Column(children: [const Icon(Icons.check_circle, color: RapidGuardColors.success), const SizedBox(height: 4), Text('Successful', style: GoogleFonts.poppins(color: RapidGuardColors.success, fontSize: 12, fontWeight: FontWeight.w600))]),
            ))),
            const SizedBox(width: 12),
            Expanded(child: GestureDetector(onTap: () => setS(() => success = false), child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(color: !success ? RapidGuardColors.red.withOpacity(0.2) : RapidGuardColors.shieldMid, borderRadius: BorderRadius.circular(10), border: Border.all(color: !success ? RapidGuardColors.red : RapidGuardColors.shieldRim, width: !success ? 2 : 1)),
              child: Column(children: [const Icon(Icons.cancel, color: RapidGuardColors.red), const SizedBox(height: 4), Text('Unsuccessful', style: GoogleFonts.poppins(color: RapidGuardColors.red, fontSize: 12, fontWeight: FontWeight.w600))]),
            ))),
          ]),
          const SizedBox(height: 16),
          TextField(controller: ctrl, maxLines: 3, style: GoogleFonts.poppins(color: RapidGuardColors.white, fontSize: 13), decoration: InputDecoration(labelText: 'Resolution Summary', labelStyle: GoogleFonts.poppins(color: RapidGuardColors.textGrey), hintText: 'What happened?', hintStyle: GoogleFonts.poppins(color: RapidGuardColors.textMuted, fontSize: 12), border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: RapidGuardColors.shieldRim)), enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: RapidGuardColors.shieldRim)))),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Cancel', style: GoogleFonts.poppins(color: RapidGuardColors.textGrey))),
          ElevatedButton(onPressed: () { if (ctrl.text.trim().isNotEmpty) { _resolveIncident(incidentId, success, ctrl.text.trim()); Navigator.pop(ctx); } else { _snack('Please provide a resolution summary', RapidGuardColors.warning); } }, style: ElevatedButton.styleFrom(backgroundColor: RapidGuardColors.success), child: Text('Submit', style: GoogleFonts.poppins(fontWeight: FontWeight.bold))),
        ],
      )),
    );
  }

  Future<void> _requestBackup(String incidentId, String backupType, LatLng loc, Map<String, dynamic> incidentData) async {
    if (_requestingBackup) { _snack('Backup already requested', RapidGuardColors.warning); return; }
    setState(() => _requestingBackup = true);
    try {
      final me = FirebaseAuth.instance.currentUser?.uid;
      final responders = await FirebaseFirestore.instance.collection('users').where('role', isEqualTo: 'responder').where('status', isEqualTo: 'available').get();
      final nearby = <Map<String, dynamic>>[];
      for (final r in responders.docs) {
        if (r.id == me) continue;
        final rLat = (r.data()['latitude'] ?? 0.0).toDouble(), rLng = (r.data()['longitude'] ?? 0.0).toDouble();
        final dist = _dist(loc.latitude, loc.longitude, rLat, rLng);
        if (dist <= 20) nearby.add({'id': r.id, 'distance': dist, 'name': r.data()['name'] ?? 'Responder'});
      }
      nearby.sort((a, b) => (a['distance'] as double).compareTo(b['distance'] as double));
      final targets = nearby.take(5).toList();
      for (final r in targets) {
        await FirebaseFirestore.instance.collection('users').doc(r['id'] as String).collection('notifications').add({
          'title': '🚨 BACKUP REQUESTED', 'message': '$backupType backup at ${incidentData['locationAddress'] ?? _placeName}',
          'incidentId': incidentId, 'backupType': backupType, 'type': 'backup',
          'timestamp': FieldValue.serverTimestamp(), 'read': false,
          'requesterId': me, 'requesterName': responderName ?? 'A responder',
          'location': {'lat': loc.latitude, 'lng': loc.longitude},
          'locationAddress': incidentData['locationAddress'] ?? _placeName,
        });
      }
      await FirebaseFirestore.instance.collection('incidents').doc(incidentId).update({'backupRequested': true, 'backupType': backupType, 'backupRequestedAt': FieldValue.serverTimestamp(), 'backupRespondersCount': targets.length, 'backupRequesterId': me, 'backupRequesterName': responderName});
      _snack('✅ $backupType backup sent to ${targets.length} available responders', RapidGuardColors.success);
      await _speak('Backup requested. ${targets.length} available responders notified.');
    } catch (e) { _snack('Error: $e', RapidGuardColors.red); }
    finally { if (mounted) setState(() => _requestingBackup = false); }
  }

  void _showBackupSheet(String incidentId, LatLng loc, Map<String, dynamic> data) {
    final options = [
      {'type': 'RapidGuard Backup', 'icon': Icons.people, 'color': RapidGuardColors.navyLight, 'desc': 'Notify nearby AVAILABLE responders'},
      {'type': 'Ambulance', 'icon': Icons.local_hospital, 'color': RapidGuardColors.red, 'number': '10177', 'desc': 'Emergency medical services'},
      {'type': 'Police', 'icon': Icons.local_police, 'color': RapidGuardColors.info, 'number': '10111', 'desc': 'South African Police Service'},
      {'type': 'Fire Department', 'icon': Icons.fire_truck, 'color': RapidGuardColors.warning, 'number': '10177', 'desc': 'Fire & rescue services'},
    ];
    showModalBottomSheet(
      context: context, isScrollControlled: true, backgroundColor: RapidGuardColors.shieldDark,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 40, height: 4, decoration: BoxDecoration(color: RapidGuardColors.textMuted, borderRadius: BorderRadius.circular(2))),
          const SizedBox(height: 16),
          Text('Request Backup', style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
          Container(margin: const EdgeInsets.only(top: 8, bottom: 16), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), decoration: BoxDecoration(color: RapidGuardColors.success.withOpacity(0.1), borderRadius: BorderRadius.circular(8), border: Border.all(color: RapidGuardColors.success.withOpacity(0.3))),
              child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.check_circle, color: RapidGuardColors.success, size: 14), const SizedBox(width: 6), Text('Only AVAILABLE responders notified', style: GoogleFonts.poppins(fontSize: 11, color: RapidGuardColors.success))])),
          ...options.map((o) => ListTile(
            leading: Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: (o['color'] as Color).withOpacity(0.1), borderRadius: BorderRadius.circular(12)), child: Icon(o['icon'] as IconData, color: o['color'] as Color, size: 24)),
            title: Text(o['type'] as String, style: GoogleFonts.poppins(fontWeight: FontWeight.w600, color: RapidGuardColors.white)),
            subtitle: Text(o['desc'] as String, style: GoogleFonts.poppins(fontSize: 12, color: RapidGuardColors.textGrey)),
            trailing: Icon(o.containsKey('number') ? Icons.phone : Icons.notification_add, color: o.containsKey('number') ? RapidGuardColors.success : RapidGuardColors.info, size: 20),
            onTap: () {
              Navigator.pop(ctx);
              if (o.containsKey('number')) { launchUrl(Uri(scheme: 'tel', path: o['number'] as String)); }
              else { _requestBackup(incidentId, o['type'] as String, loc, data); }
            },
          )),
        ]),
      )),
    );
  }

  double _dist(double lat1, double lng1, double lat2, double lng2) {
    const R = 6371;
    final dLat = (lat2 - lat1) * pi / 180, dLng = (lng2 - lng1) * pi / 180;
    final a = sin(dLat / 2) * sin(dLat / 2) + cos(lat1 * pi / 180) * cos(lat2 * pi / 180) * sin(dLng / 2) * sin(dLng / 2);
    return R * 2 * atan2(sqrt(a), sqrt(1 - a));
  }

  String _fmtDist(double km) => km < 1 ? '${(km * 1000).toInt()} m' : '${km.toStringAsFixed(1)} km';

  Future<void> _getCurrentLocation() async {
    if (_loadingPlace) return;
    try {
      bool svc = await Geolocator.isLocationServiceEnabled();
      if (!svc) await Geolocator.openLocationSettings();
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      final pos = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);
      if (!mounted) return;
      setState(() { _pos = LatLng(pos.latitude, pos.longitude); _loadingPlace = true; });
      final addr = await AddressResolver.resolve(pos.latitude, pos.longitude);
      if (!mounted) return;
      setState(() { _placeName = addr; _loadingPlace = false; });
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        await FirebaseFirestore.instance.collection('users').doc(user.uid).update({'latitude': pos.latitude, 'longitude': pos.longitude, 'lastUpdated': FieldValue.serverTimestamp(), 'placeName': addr});
      }
      if (_liveTracking && _currentIncidentId != null) {
        await FirebaseFirestore.instance.collection('incidents').doc(_currentIncidentId).update({'responderLocation': {'lat': pos.latitude, 'lng': pos.longitude, 'timestamp': FieldValue.serverTimestamp()}});
      }
      _findNearbyIncidents();
    } catch (_) { if (mounted) setState(() => _loadingPlace = false); }
  }

  void _startLocTracking() { _locationTimer = Timer.periodic(const Duration(seconds: 30), (_) => _getCurrentLocation()); }

  Future<void> _loadResponderData() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final doc = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
    if (doc.exists && mounted) {
      setState(() {
        responderName = doc.data()?['name'] ?? 'Responder';
        responderStatus = doc.data()?['status'] ?? 'available';
        final lat = doc.data()?['latitude']?.toDouble() ?? -29.8587;
        final lng = doc.data()?['longitude']?.toDouble() ?? 31.0218;
        _pos = LatLng(lat, lng);
      });
    }
  }

  Future<void> _loadStats() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final snap = await FirebaseFirestore.instance.collection('incidents').where('assignedResponder', isEqualTo: user.uid).get();
    final today = DateTime.now();
    if (!mounted) return;
    setState(() {
      _assignedCount = snap.docs.where((d) => d['status'] == 'inProgress').length;
      _resolvedToday = snap.docs.where((d) {
        final ts = d['resolvedAt'] as Timestamp?;
        if (ts == null) return false;
        final dt = ts.toDate();
        return d['status'] == 'resolved' && dt.year == today.year && dt.month == today.month && dt.day == today.day;
      }).length;
      _successCount = snap.docs.where((d) => d['outcome'] == 'successful').length;
      _failCount = snap.docs.where((d) => d['outcome'] == 'unsuccessful').length;
    });
  }

  Future<void> _findNearbyIncidents() async {
    if (_pos == null) return;
    final snap = await FirebaseFirestore.instance.collection('incidents').where('status', isEqualTo: 'open').get();
    final nearby = <Map<String, dynamic>>[];
    for (final doc in snap.docs) {
      final d = doc.data();
      final lat = (d['location']?['lat'] ?? 0.0).toDouble(), lng = (d['location']?['lng'] ?? 0.0).toDouble();
      final distance = _dist(_pos!.latitude, _pos!.longitude, lat, lng);
      if (distance <= 10) {
        final addr = d['locationAddress'] as String? ?? await AddressResolver.resolve(lat, lng);
        nearby.add({'id': doc.id, 'data': {...d, 'locationAddress': addr}, 'distance': distance, 'distanceText': _fmtDist(distance), 'location': LatLng(lat, lng)});
      }
    }
    nearby.sort((a, b) => (a['distance'] as double).compareTo(b['distance'] as double));
    if (mounted) setState(() => _nearbyIncidents = nearby);
  }

  Future<void> _addPhoto(String incidentId) async {
    if (_isBackupResponder) { _snack('Backup responders cannot add photos', RapidGuardColors.warning); return; }
    if (_uploading) { _snack('Please wait...', RapidGuardColors.warning); return; }
    try {
      final picker = ImagePicker();
      final photo = await picker.pickImage(source: ImageSource.camera, imageQuality: 60);
      if (photo != null && mounted) {
        setState(() => _uploading = true);
        final bytes = await photo.readAsBytes();
        final b64 = base64Encode(bytes);
        final newPhoto = {'image': b64, 'timestamp': DateTime.now().toIso8601String(), 'responderName': responderName, 'responderId': FirebaseAuth.instance.currentUser?.uid};
        setState(() => _localPhotos.add(newPhoto));
        await FirebaseFirestore.instance.collection('incidents').doc(incidentId).update({'responderPhotos': FieldValue.arrayUnion([newPhoto])});
        _snack('📸 Photo saved!', RapidGuardColors.success);
      }
    } catch (e) { _snack('Error: $e', RapidGuardColors.red); }
    finally { if (mounted) setState(() => _uploading = false); }
  }

  Future<void> _addNote(String incidentId) async {
    if (_isBackupResponder) { _snack('Backup responders cannot add notes', RapidGuardColors.warning); return; }
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: RapidGuardColors.shieldDark,
        title: Text('Add Note', style: GoogleFonts.poppins(color: RapidGuardColors.white, fontWeight: FontWeight.bold)),
        content: TextField(controller: ctrl, maxLines: 4, style: GoogleFonts.poppins(color: RapidGuardColors.white, fontSize: 13), decoration: InputDecoration(hintText: 'Describe actions taken...', hintStyle: GoogleFonts.poppins(color: RapidGuardColors.textGrey, fontSize: 12), border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: RapidGuardColors.shieldRim)), enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: RapidGuardColors.shieldRim)))),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), ElevatedButton(onPressed: () => Navigator.pop(ctx, true), style: ElevatedButton.styleFrom(backgroundColor: RapidGuardColors.success), child: const Text('Add'))],
      ),
    );
    if (ok == true && ctrl.text.trim().isNotEmpty && mounted) {
      final note = {'note': ctrl.text.trim(), 'timestamp': DateTime.now().toIso8601String(), 'responderName': responderName, 'responderId': FirebaseAuth.instance.currentUser?.uid};
      setState(() => _localNotes.add(note));
      await FirebaseFirestore.instance.collection('incidents').doc(incidentId).update({'responderActions': FieldValue.arrayUnion([note])});
      _snack('📝 Note added', RapidGuardColors.success);
    }
  }

  Future<void> _viewPhoto(String b64) async {
    try {
      final bytes = base64Decode(b64);
      await showDialog(context: context, builder: (ctx) => Dialog(backgroundColor: Colors.black, insetPadding: EdgeInsets.zero, child: Stack(children: [
        Center(child: InteractiveViewer(minScale: 0.5, maxScale: 4.0, child: Image.memory(bytes, fit: BoxFit.contain, width: double.infinity, height: double.infinity))),
        Positioned(top: 40, right: 20, child: IconButton(icon: const Icon(Icons.close, color: Colors.white, size: 30), onPressed: () => Navigator.pop(ctx))),
      ])));
    } catch (_) { _snack('Error loading image', RapidGuardColors.red); }
  }

  void _snack(String msg, Color color) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg, style: GoogleFonts.poppins(fontSize: 13)), backgroundColor: color, behavior: SnackBarBehavior.floating, duration: const Duration(seconds: 3)));
  }

  Future<void> _logout() async {
    _locationTimer?.cancel(); _notifSub?.cancel(); _incidentSub?.cancel(); await _tts.stop();
    await FirebaseAuth.instance.signOut();
    if (mounted) Navigator.pushReplacementNamed(context, '/');
  }

  void _showActiveIncidentSheet({bool backupMode = false, String? requesterId, String? requesterName}) {
    if (_currentIncidentId == null || _incidentPos == null || _pos == null) return;
    showModalBottomSheet(
      context: context, isScrollControlled: true, isDismissible: false, enableDrag: true,
      backgroundColor: RapidGuardColors.shieldDark,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: backupMode ? 0.8 : 0.95, minChildSize: 0.4, maxChildSize: 0.97, expand: false,
        builder: (ctx2, scrollCtrl) => StatefulBuilder(builder: (ctx3, setM) => Column(children: [
          const SizedBox(height: 10),
          Container(width: 40, height: 4, decoration: BoxDecoration(color: RapidGuardColors.textMuted, borderRadius: BorderRadius.circular(2))),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Text(IncidentTypeHelper.getEmoji(_currentIncident?['incidentType']), style: const TextStyle(fontSize: 24)),
              const SizedBox(width: 8),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(backupMode ? 'BACKUP RESPONDER' : 'ACTIVE INCIDENT', style: GoogleFonts.poppins(fontSize: 11, fontWeight: FontWeight.w900, color: backupMode ? RapidGuardColors.warning : RapidGuardColors.red, letterSpacing: 1.5)),
                Text(_currentIncident?['incidentType'] ?? 'Emergency', style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
              ])),
              if (backupMode && requesterId != null)
                IconButton(icon: const Icon(Icons.chat, color: RapidGuardColors.success, size: 26), onPressed: () {
                  final user = FirebaseAuth.instance.currentUser;
                  if (user == null) return;
                  Navigator.push(ctx3, MaterialPageRoute(builder: (_) => ResponderChatScreen(incidentId: _currentIncidentId!, currentUserId: user.uid, currentUserName: responderName ?? 'Me', otherUserId: requesterId, otherUserName: requesterName!, incidentType: _currentIncident?['incidentType'] ?? '')));
                }),
              if (!backupMode)
                StreamBuilder<DocumentSnapshot>(
                  stream: FirebaseFirestore.instance.collection('incidents').doc(_currentIncidentId).snapshots(),
                  builder: (_, snap) {
                    if (!snap.hasData) return const SizedBox.shrink();
                    final d = snap.data!.data() as Map<String, dynamic>?;
                    final bId = d?['backupResponderId'] as String?;
                    final bName = d?['backupResponderName'] as String?;
                    if (bId == null) return const SizedBox.shrink();
                    return IconButton(icon: Stack(children: [const Icon(Icons.chat, color: RapidGuardColors.warning, size: 26), Positioned(right: 0, top: 0, child: Container(width: 8, height: 8, decoration: const BoxDecoration(color: RapidGuardColors.success, shape: BoxShape.circle)))]), onPressed: () {
                      final user = FirebaseAuth.instance.currentUser;
                      if (user == null) return;
                      Navigator.push(ctx3, MaterialPageRoute(builder: (_) => ResponderChatScreen(incidentId: _currentIncidentId!, currentUserId: user.uid, currentUserName: responderName ?? 'Me', otherUserId: bId, otherUserName: bName ?? 'Backup', incidentType: _currentIncident?['incidentType'] ?? '')));
                    });
                  },
                ),
            ]),
          ),
          const SizedBox(height: 8),
          Expanded(flex: backupMode ? 4 : 3, child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: ClipRRect(borderRadius: BorderRadius.circular(16), child: ResponsiveMap(startPoint: _pos!, endPoint: _incidentPos!, incidentType: _currentIncident?['incidentType'], showRoute: true, onVoiceInstruction: _speak)),
          )),
          Expanded(flex: backupMode ? 1 : 2, child: SingleChildScrollView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            child: backupMode ? Column(children: [
              Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: RapidGuardColors.info.withOpacity(0.15), borderRadius: BorderRadius.circular(12), border: Border.all(color: RapidGuardColors.info.withOpacity(0.3))),
                  child: Row(children: [const Icon(Icons.info_outline, color: RapidGuardColors.info, size: 18), const SizedBox(width: 8), Expanded(child: Text('You are backup. This view closes automatically when the incident is resolved.', style: GoogleFonts.poppins(fontSize: 12, color: RapidGuardColors.textGreyLight)))])),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: OutlinedButton.icon(onPressed: () { _closeBackupView(); Navigator.pop(ctx2); }, icon: const Icon(Icons.close, size: 18), label: Text('Close', style: GoogleFonts.poppins()), style: OutlinedButton.styleFrom(foregroundColor: RapidGuardColors.red, side: const BorderSide(color: RapidGuardColors.red), padding: const EdgeInsets.symmetric(vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))))),
                const SizedBox(width: 12),
                Expanded(child: ElevatedButton.icon(onPressed: () {
                  final user = FirebaseAuth.instance.currentUser;
                  if (user == null || requesterId == null) return;
                  Navigator.push(ctx3, MaterialPageRoute(builder: (_) => ResponderChatScreen(incidentId: _currentIncidentId!, currentUserId: user.uid, currentUserName: responderName ?? 'Me', otherUserId: requesterId, otherUserName: requesterName!, incidentType: _currentIncident?['incidentType'] ?? '')));
                }, icon: const Icon(Icons.chat, size: 18), label: Text('Chat', style: GoogleFonts.poppins()), style: ElevatedButton.styleFrom(backgroundColor: RapidGuardColors.success, padding: const EdgeInsets.symmetric(vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))))),
              ]),
            ]) : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text('📸 Photos (${_localPhotos.length})', style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: RapidGuardColors.textGreyLight, fontSize: 14)),
                if (_uploading) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: RapidGuardColors.info)),
              ]),
              const SizedBox(height: 8),
              _localPhotos.isEmpty ? _emptyPh(Icons.photo_camera, 'No photos yet', 'Tap camera button below') : SizedBox(height: 90, child: ListView.builder(scrollDirection: Axis.horizontal, itemCount: _localPhotos.length, itemBuilder: (_, i) => GestureDetector(onTap: () => _viewPhoto(_localPhotos[i]['image'] as String), child: Container(margin: const EdgeInsets.only(right: 8), child: ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.memory(base64Decode(_localPhotos[i]['image'] as String), width: 90, height: 90, fit: BoxFit.cover)))))),
              const SizedBox(height: 12),
              Text('📝 Notes (${_localNotes.length})', style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: RapidGuardColors.textGreyLight, fontSize: 14)),
              const SizedBox(height: 8),
              _localNotes.isEmpty ? _emptyPh(Icons.note, 'No notes yet', 'Tap note button below') : Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: RapidGuardColors.backgroundMid, borderRadius: BorderRadius.circular(12)), child: Column(children: _localNotes.map((n) => Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [const Icon(Icons.note, size: 14, color: RapidGuardColors.info), const SizedBox(width: 8), Expanded(child: Text(n['note'] as String, style: GoogleFonts.poppins(fontSize: 12, color: RapidGuardColors.textGreyLight)))]))).toList())),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: ElevatedButton.icon(onPressed: _uploading ? null : () => _addPhoto(_currentIncidentId!), icon: Icon(_uploading ? Icons.hourglass_empty : Icons.camera_alt, size: 18), label: Text(_uploading ? 'Wait...' : 'Photo', style: GoogleFonts.poppins(fontSize: 13)), style: ElevatedButton.styleFrom(backgroundColor: RapidGuardColors.navyLight, padding: const EdgeInsets.symmetric(vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))))),
                const SizedBox(width: 8),
                Expanded(child: ElevatedButton.icon(onPressed: () => _addNote(_currentIncidentId!), icon: const Icon(Icons.note_add, size: 18), label: Text('Note', style: GoogleFonts.poppins(fontSize: 13)), style: ElevatedButton.styleFrom(backgroundColor: RapidGuardColors.info, padding: const EdgeInsets.symmetric(vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))))),
                const SizedBox(width: 8),
                Expanded(child: ElevatedButton.icon(onPressed: () => _showBackupSheet(_currentIncidentId!, _incidentPos!, _currentIncident!), icon: const Icon(Icons.people, size: 18), label: Text('Backup', style: GoogleFonts.poppins(fontSize: 13)), style: ElevatedButton.styleFrom(backgroundColor: RapidGuardColors.warning, padding: const EdgeInsets.symmetric(vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))))),
              ]),
              const SizedBox(height: 12),
              SizedBox(width: double.infinity, child: ElevatedButton.icon(
                onPressed: (_localPhotos.isNotEmpty && _localNotes.isNotEmpty && !_uploading) ? () => _showResolutionDialog(_currentIncidentId!) : null,
                icon: const Icon(Icons.check_circle),
                label: Text(_localPhotos.isNotEmpty && _localNotes.isNotEmpty ? 'RESOLVE INCIDENT' : 'Add ${_localPhotos.isEmpty ? "Photos" : ""}${_localPhotos.isEmpty && _localNotes.isEmpty ? " & " : ""}${_localNotes.isEmpty ? "Notes" : ""} First', style: GoogleFonts.poppins(fontWeight: FontWeight.bold, fontSize: 13)),
                style: ElevatedButton.styleFrom(backgroundColor: (_localPhotos.isNotEmpty && _localNotes.isNotEmpty && !_uploading) ? RapidGuardColors.success : RapidGuardColors.textGrey, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
              )),
            ]),
          )),
        ])),
      ),
    );
  }

  Widget _emptyPh(IconData icon, String t, String sub) => Container(
    padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
    decoration: BoxDecoration(color: RapidGuardColors.backgroundMid, borderRadius: BorderRadius.circular(12)),
    child: Row(children: [Icon(icon, size: 28, color: RapidGuardColors.textGrey), const SizedBox(width: 12), Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t, style: GoogleFonts.poppins(color: RapidGuardColors.textGrey, fontSize: 13)), Text(sub, style: GoogleFonts.poppins(fontSize: 11, color: RapidGuardColors.textMuted))])]),
  );

  Widget _buildReportsPage() {
    return FutureBuilder<QuerySnapshot>(
      future: FirebaseFirestore.instance.collection('incidents').where('assignedResponder', isEqualTo: FirebaseAuth.instance.currentUser?.uid).where('status', isEqualTo: 'resolved').get(),
      builder: (context, snap) {
        if (snap.hasError) return Center(child: Text('Error: ${snap.error}', style: const TextStyle(color: Colors.white)));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator(color: RapidGuardColors.red));
        return FutureBuilder<List<IncidentReport>>(
          future: Future.wait(snap.data!.docs.map((d) => IncidentReport.fromMap(d.id, d.data() as Map<String, dynamic>))),
          builder: (context, reportsSnap) {
            if (!reportsSnap.hasData) return const Center(child: CircularProgressIndicator(color: RapidGuardColors.red));
            var reports = reportsSnap.data!;
            if (_searchQuery.isNotEmpty) reports = reports.where((r) => r.location.toLowerCase().contains(_searchQuery.toLowerCase()) || r.incidentType.toLowerCase().contains(_searchQuery.toLowerCase())).toList();
            if (_filterStatus != 'all') reports = reports.where((r) => r.outcome == _filterStatus).toList();
            if (reports.isEmpty) return Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [const Icon(Icons.assignment, size: 64, color: RapidGuardColors.textGrey), const SizedBox(height: 16), Text('No reports yet', style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.bold, color: RapidGuardColors.white))]));
            return Column(children: [
              Padding(padding: const EdgeInsets.all(12), child: Column(children: [
                TextField(style: GoogleFonts.poppins(color: RapidGuardColors.white, fontSize: 14), decoration: InputDecoration(hintText: 'Search incidents...', hintStyle: GoogleFonts.poppins(color: RapidGuardColors.textGrey), prefixIcon: const Icon(Icons.search, color: RapidGuardColors.textGrey), filled: true, fillColor: RapidGuardColors.shieldDark, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none)), onChanged: (v) => setState(() => _searchQuery = v)),
                const SizedBox(height: 8),
                SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [_chip('All', 'all'), const SizedBox(width: 8), _chip('Successful', 'successful'), const SizedBox(width: 8), _chip('Unsuccessful', 'unsuccessful')])),
              ])),
              Expanded(child: ListView.builder(padding: const EdgeInsets.fromLTRB(12, 0, 12, 24), itemCount: reports.length, itemBuilder: (context, i) {
                final r = reports[i];
                final c = IncidentTypeHelper.getColor(r.incidentType);
                final isSuccess = r.outcome == 'successful';
                return Card(margin: const EdgeInsets.only(bottom: 12), color: RapidGuardColors.shieldDark, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                  child: InkWell(borderRadius: BorderRadius.circular(15), onTap: () => _showReportDetail(r),
                    child: Padding(padding: const EdgeInsets.all(14), child: Row(children: [
                      Container(width: 48, height: 48, decoration: BoxDecoration(color: c.withOpacity(0.15), shape: BoxShape.circle), child: Center(child: Text(IncidentTypeHelper.getEmoji(r.incidentType), style: const TextStyle(fontSize: 22)))),
                      const SizedBox(width: 12),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(r.incidentType, style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: RapidGuardColors.white, fontSize: 14)),
                        const SizedBox(height: 2),
                        Text(r.location, style: GoogleFonts.poppins(fontSize: 11, color: RapidGuardColors.textGreyLight), maxLines: 2, overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 2),
                        Text(DateFormat('dd MMM yyyy, HH:mm').format(r.timestamp), style: GoogleFonts.poppins(fontSize: 10, color: RapidGuardColors.textGrey)),
                      ])),
                      Column(children: [
                        Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: (isSuccess ? RapidGuardColors.success : RapidGuardColors.red).withOpacity(0.15), borderRadius: BorderRadius.circular(8)), child: Text(isSuccess ? '✅ OK' : '❌ Fail', style: GoogleFonts.poppins(fontSize: 10, color: isSuccess ? RapidGuardColors.success : RapidGuardColors.red, fontWeight: FontWeight.bold))),
                        const SizedBox(height: 6),
                        const Icon(Icons.arrow_forward_ios, color: RapidGuardColors.textGrey, size: 14),
                      ]),
                    ])),
                  ),
                );
              })),
            ]);
          },
        );
      },
    );
  }

  void _showReportDetail(IncidentReport r) {
    showModalBottomSheet(
      context: context, isScrollControlled: true, backgroundColor: RapidGuardColors.shieldDark,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => DraggableScrollableSheet(initialChildSize: 0.95, minChildSize: 0.5, maxChildSize: 0.97, expand: false, builder: (ctx2, sc) => Column(children: [
        const SizedBox(height: 12),
        Container(width: 40, height: 4, decoration: BoxDecoration(color: RapidGuardColors.textMuted, borderRadius: BorderRadius.circular(2))),
        const SizedBox(height: 12),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Row(children: [
          Text(IncidentTypeHelper.getEmoji(r.incidentType), style: const TextStyle(fontSize: 32)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r.incidentType, style: GoogleFonts.poppins(fontWeight: FontWeight.bold, fontSize: 18, color: RapidGuardColors.white)),
            Text(DateFormat('EEEE, dd MMMM yyyy • HH:mm').format(r.timestamp), style: GoogleFonts.poppins(fontSize: 11, color: RapidGuardColors.textGrey)),
          ])),
          Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), decoration: BoxDecoration(color: (r.outcome == 'successful' ? RapidGuardColors.success : RapidGuardColors.red).withOpacity(0.15), borderRadius: BorderRadius.circular(10), border: Border.all(color: (r.outcome == 'successful' ? RapidGuardColors.success : RapidGuardColors.red).withOpacity(0.4))), child: Text(r.outcome == 'successful' ? '✅ Successful' : '❌ Unsuccessful', style: GoogleFonts.poppins(fontSize: 11, color: r.outcome == 'successful' ? RapidGuardColors.success : RapidGuardColors.red, fontWeight: FontWeight.bold))),
        ])),
        const SizedBox(height: 12),
        Expanded(child: SingleChildScrollView(controller: sc, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _reportSection('📍 Location', child: Row(children: [
            const Icon(Icons.location_on, color: RapidGuardColors.red, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text(r.location, style: GoogleFonts.poppins(color: RapidGuardColors.textGreyLight, fontSize: 13))),
          ])),
          const SizedBox(height: 12),
          if (r.latLng != null && _pos != null) ...[
            Text('🗺️ Incident Location', style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: RapidGuardColors.white, fontSize: 14)),
            const SizedBox(height: 8),
            ClipRRect(borderRadius: BorderRadius.circular(14), child: SizedBox(height: 220, child: ResponsiveMap(startPoint: _pos!, endPoint: r.latLng!, incidentType: r.incidentType, showRoute: false))),
            const SizedBox(height: 16),
          ],
          _reportSection('📸 Evidence Photos (${r.photoUrls.length})', child: r.photoUrls.isEmpty
              ? Text('No photos captured', style: GoogleFonts.poppins(color: RapidGuardColors.textGrey, fontSize: 12))
              : SizedBox(height: 110, child: ListView.builder(scrollDirection: Axis.horizontal, itemCount: r.photoUrls.length, itemBuilder: (_, i) => GestureDetector(onTap: () => _viewPhoto(r.photoUrls[i]), child: Container(margin: const EdgeInsets.only(right: 10), decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: RapidGuardColors.shieldRim)), child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.memory(base64Decode(r.photoUrls[i]), width: 110, height: 110, fit: BoxFit.cover))))))),
          const SizedBox(height: 16),
          _reportSection('📝 Responder Notes (${r.notes.length})', child: r.notes.isEmpty
              ? Text('No notes recorded', style: GoogleFonts.poppins(color: RapidGuardColors.textGrey, fontSize: 12))
              : Column(children: r.notes.asMap().entries.map((e) => Container(margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: RapidGuardColors.backgroundMid, borderRadius: BorderRadius.circular(10), border: Border.all(color: RapidGuardColors.shieldRim)), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: RapidGuardColors.info.withOpacity(0.3), borderRadius: BorderRadius.circular(6)), child: Text('${e.key + 1}', style: GoogleFonts.poppins(fontSize: 10, color: RapidGuardColors.info, fontWeight: FontWeight.bold))),
            const SizedBox(width: 10),
            Expanded(child: Text(e.value, style: GoogleFonts.poppins(fontSize: 13, color: RapidGuardColors.textGreyLight))),
          ]))).toList()),
          ),
        ]))),
      ])),
    );
  }

  Widget _reportSection(String title, {required Widget child}) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(title, style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: RapidGuardColors.white, fontSize: 14)),
    const SizedBox(height: 8),
    child,
  ]);

  Widget _chip(String label, String value) => FilterChip(
    label: Text(label, style: GoogleFonts.poppins(color: _filterStatus == value ? Colors.white : RapidGuardColors.textGrey, fontSize: 12)),
    selected: _filterStatus == value,
    onSelected: (_) => setState(() => _filterStatus = value),
    backgroundColor: RapidGuardColors.shieldDark,
    selectedColor: RapidGuardColors.info,
    checkmarkColor: Colors.white,
  );

  Widget _buildDashboard() => RefreshIndicator(
    color: RapidGuardColors.red,
    onRefresh: () async { await _findNearbyIncidents(); await _loadStats(); },
    child: SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(gradient: RapidGuardGradients.shield, borderRadius: BorderRadius.circular(20)), child: Row(children: [
          Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: RapidGuardColors.white.withOpacity(0.05), borderRadius: BorderRadius.circular(12)), child: const Icon(Icons.location_on, color: RapidGuardColors.red, size: 26)),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('My Location', style: GoogleFonts.poppins(fontSize: 11, color: RapidGuardColors.textMuted)),
            const SizedBox(height: 2),
            _loadingPlace ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2, color: RapidGuardColors.red)) : Text(_placeName, style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w600, color: RapidGuardColors.white), maxLines: 2),
          ])),
          IconButton(icon: const Icon(Icons.refresh, color: RapidGuardColors.red), onPressed: _getCurrentLocation),
        ])),
        const SizedBox(height: 20),
        Text('Overview', style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
        const SizedBox(height: 12),
        GridView.count(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisCount: 2, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 1.15, children: [
          _statCard('Nearby', _nearbyIncidents.length.toString(), Icons.location_on, RapidGuardColors.warning),
          _statCard('Assigned', _assignedCount.toString(), Icons.assignment, RapidGuardColors.info),
          _statCard('Resolved Today', _resolvedToday.toString(), Icons.check_circle, RapidGuardColors.success),
          _statCard('Status', responderStatus?.toUpperCase() ?? 'AVAILABLE', Icons.circle, responderStatus == 'available' ? RapidGuardColors.success : RapidGuardColors.warning),
        ]),
        const SizedBox(height: 20),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('Nearby Incidents', style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
          if (_nearbyIncidents.isNotEmpty) Text('${_nearbyIncidents.length} found', style: GoogleFonts.poppins(fontSize: 12, color: RapidGuardColors.textGrey)),
        ]),
        const SizedBox(height: 12),
        _nearbyIncidents.isEmpty
            ? Container(padding: const EdgeInsets.all(24), decoration: BoxDecoration(color: RapidGuardColors.shieldDark, borderRadius: BorderRadius.circular(16)), child: Center(child: Column(children: [const Icon(Icons.check_circle_outline, size: 44, color: RapidGuardColors.success), const SizedBox(height: 8), Text('All clear — no nearby incidents', style: GoogleFonts.poppins(color: RapidGuardColors.textGrey, fontSize: 13))])))
            : ListView.builder(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), itemCount: _nearbyIncidents.length > 5 ? 5 : _nearbyIncidents.length, itemBuilder: (_, i) {
          final inc = _nearbyIncidents[i];
          final type = inc['data']['incidentType'] as String?;
          final addr = inc['data']['locationAddress'] as String? ?? '';
          return Card(margin: const EdgeInsets.only(bottom: 10), color: RapidGuardColors.shieldDark, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), child: Padding(padding: const EdgeInsets.fromLTRB(12, 10, 12, 10), child: Row(children: [
            Container(width: 44, height: 44, decoration: BoxDecoration(color: IncidentTypeHelper.getColor(type).withOpacity(0.15), shape: BoxShape.circle), child: Center(child: Text(IncidentTypeHelper.getEmoji(type), style: const TextStyle(fontSize: 20)))),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(type ?? 'Incident', style: GoogleFonts.poppins(color: RapidGuardColors.white, fontWeight: FontWeight.w600, fontSize: 13)),
              if (addr.isNotEmpty) Text(addr, style: GoogleFonts.poppins(color: RapidGuardColors.textGrey, fontSize: 11), maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(inc['distanceText'] as String, style: GoogleFonts.poppins(color: RapidGuardColors.textGrey, fontSize: 11)),
            ])),
            ElevatedButton(onPressed: () => _acceptAssignment(inc['id'] as String, inc['location'] as LatLng, inc['data'] as Map<String, dynamic>), style: ElevatedButton.styleFrom(backgroundColor: RapidGuardColors.success, minimumSize: const Size(64, 34), padding: const EdgeInsets.symmetric(horizontal: 10), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))), child: Text('Accept', style: GoogleFonts.poppins(fontSize: 12))),
          ])));
        }),
      ]),
    ),
  );

  Widget _statCard(String title, String value, IconData icon, Color color) => Card(
    color: RapidGuardColors.shieldDark, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
    child: Padding(padding: const EdgeInsets.all(14), child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      Icon(icon, size: 28, color: color),
      const SizedBox(height: 6),
      FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.bold, color: RapidGuardColors.white))),
      Text(title, style: GoogleFonts.poppins(color: RapidGuardColors.textGrey, fontSize: 11), textAlign: TextAlign.center, maxLines: 2),
    ])),
  );

  Widget _buildAssignments() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return const Center(child: Text('Not logged in', style: TextStyle(color: Colors.white)));
    return Column(children: [
      Container(margin: const EdgeInsets.all(16), padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12), decoration: BoxDecoration(gradient: RapidGuardGradients.shield, borderRadius: BorderRadius.circular(14)),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text('Total Assignments', style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w600, color: RapidGuardColors.white)),
            StreamBuilder<QuerySnapshot>(stream: FirebaseFirestore.instance.collection('incidents').where('assignedResponder', isEqualTo: user.uid).snapshots(), builder: (_, s) => Container(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6), decoration: BoxDecoration(color: RapidGuardColors.red, borderRadius: BorderRadius.circular(20)), child: Text('${s.data?.docs.length ?? 0}', style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18)))),
          ])),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Row(children: [_tChip('Today', 'today'), const SizedBox(width: 8), _tChip('Week', 'week'), const SizedBox(width: 8), _tChip('Month', 'month')])),
      const SizedBox(height: 12),
      Expanded(child: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance.collection('incidents').where('assignedResponder', isEqualTo: user.uid).snapshots(),
        builder: (_, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator(color: RapidGuardColors.red));
          final now = DateTime.now();
          final incidents = snap.data!.docs.where((d) {
            final ts = d['acceptedAt'] as Timestamp?;
            if (ts == null) return false;
            final dt = ts.toDate();
            switch (_timeFilter) {
              case 'today': return dt.year == now.year && dt.month == now.month && dt.day == now.day;
              case 'week': return dt.isAfter(now.subtract(const Duration(days: 7)));
              case 'month': return dt.isAfter(now.subtract(const Duration(days: 30)));
              default: return true;
            }
          }).toList();
          if (incidents.isEmpty) return Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [const Icon(Icons.assignment, size: 64, color: RapidGuardColors.textGrey), const SizedBox(height: 16), Text('No assignments', style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.bold, color: RapidGuardColors.white))]));
          return ListView.builder(padding: const EdgeInsets.fromLTRB(12, 0, 12, 80), itemCount: incidents.length, itemBuilder: (_, i) {
            final data = incidents[i].data() as Map<String, dynamic>;
            final status = data['status'] as String?;
            final outcome = data['outcome'] as String?;
            final color = status == 'inProgress' ? RapidGuardColors.warning : (outcome == 'successful' ? RapidGuardColors.success : RapidGuardColors.red);
            final label = status == 'inProgress' ? 'IN PROGRESS' : (outcome == 'successful' ? 'RESOLVED ✅' : 'RESOLVED ❌');
            return Card(margin: const EdgeInsets.only(bottom: 10), color: RapidGuardColors.shieldDark, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), child: ListTile(
              leading: Container(width: 44, height: 44, decoration: BoxDecoration(color: IncidentTypeHelper.getColor(data['incidentType'] as String?).withOpacity(0.15), shape: BoxShape.circle), child: Center(child: Text(IncidentTypeHelper.getEmoji(data['incidentType'] as String?), style: const TextStyle(fontSize: 20)))),
              title: Text(data['incidentType'] as String? ?? 'Unknown', style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: RapidGuardColors.white, fontSize: 14)),
              subtitle: FutureBuilder<String>(
                future: AddressResolver.fromMap(data['location'] as Map<String, dynamic>?),
                builder: (_, s) => Text(s.data ?? data['locationAddress'] as String? ?? 'Loading...', style: GoogleFonts.poppins(fontSize: 11, color: RapidGuardColors.textGreyLight), maxLines: 2),
              ),
              trailing: Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: color.withOpacity(0.15), borderRadius: BorderRadius.circular(20)), child: Text(label, style: GoogleFonts.poppins(fontSize: 9, color: color, fontWeight: FontWeight.bold))),
            ));
          });
        },
      )),
    ]);
  }

  Widget _tChip(String label, String value) => FilterChip(
    label: Text(label, style: GoogleFonts.poppins(color: _timeFilter == value ? Colors.white : RapidGuardColors.textGrey, fontSize: 12)),
    selected: _timeFilter == value,
    onSelected: (_) => setState(() => _timeFilter = value),
    backgroundColor: RapidGuardColors.shieldDark,
    selectedColor: RapidGuardColors.info,
    checkmarkColor: Colors.white,
  );

  Widget _buildPerformance() {
    final total = _successCount + _failCount;
    final rate = total > 0 ? (_successCount / total * 100).toInt() : 0;
    return SingleChildScrollView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(16, 16, 16, 80), child: Column(children: [
      Text('Performance', style: GoogleFonts.poppins(fontSize: 24, fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
      const SizedBox(height: 20),
      Card(color: RapidGuardColors.shieldDark, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)), child: Padding(padding: const EdgeInsets.all(24), child: Column(children: [
        Text('Success Rate', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w600, color: RapidGuardColors.textGreyLight)),
        const SizedBox(height: 20),
        Stack(alignment: Alignment.center, children: [
          SizedBox(height: 130, width: 130, child: CircularProgressIndicator(value: total > 0 ? _successCount / total : 0, strokeWidth: 14, backgroundColor: RapidGuardColors.red.withOpacity(0.2), valueColor: const AlwaysStoppedAnimation<Color>(RapidGuardColors.success))),
          Text('$rate%', style: GoogleFonts.poppins(fontSize: 30, fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
        ]),
        const SizedBox(height: 24),
        Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          _smallStat('Successful', _successCount.toString(), RapidGuardColors.success),
          Container(width: 1, height: 40, color: RapidGuardColors.shieldRim),
          _smallStat('Unsuccessful', _failCount.toString(), RapidGuardColors.red),
          Container(width: 1, height: 40, color: RapidGuardColors.shieldRim),
          _smallStat('Total', total.toString(), RapidGuardColors.info),
        ]),
      ]))),
    ]));
  }

  Widget _smallStat(String l, String v, Color c) => Column(children: [
    Text(v, style: GoogleFonts.poppins(fontSize: 22, fontWeight: FontWeight.bold, color: c)),
    Text(l, style: GoogleFonts.poppins(color: RapidGuardColors.textGrey, fontSize: 11), textAlign: TextAlign.center),
  ]);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: RapidGuardColors.backgroundDark,
      appBar: AppBar(
        backgroundColor: Colors.transparent, elevation: 0,
        title: RichText(text: TextSpan(children: [
          TextSpan(text: 'Rapid', style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.w800, color: RapidGuardColors.white)),
          TextSpan(text: 'Guard', style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.w800, color: RapidGuardColors.red)),
        ])),
        actions: [
          AnimatedBuilder(
            animation: _bellAnim,
            builder: (_, child) => Transform.scale(scale: 1 + _bellAnim.value * 0.2, child: Stack(children: [
              IconButton(
                icon: Icon(Icons.notifications, color: _bellCtrl.isAnimating ? RapidGuardColors.red : RapidGuardColors.white, size: 26),
                onPressed: _showNotificationsPanel,
              ),
              if (_notifications.any((n) => n['read'] == false))
                Positioned(right: 8, top: 8, child: Container(
                  padding: const EdgeInsets.all(2),
                  constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                  decoration: BoxDecoration(color: RapidGuardColors.red, borderRadius: BorderRadius.circular(10)),
                  child: Text('${_notifications.where((n) => n['read'] == false).length}', style: const TextStyle(color: Colors.white, fontSize: 10), textAlign: TextAlign.center),
                )),
            ])),
          ),
          Container(
            margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: responderStatus == 'busy' ? RapidGuardColors.warning.withOpacity(0.2) : Colors.white.withOpacity(0.1), borderRadius: BorderRadius.circular(20)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 7, height: 7, decoration: BoxDecoration(color: responderStatus == 'available' ? RapidGuardColors.success : RapidGuardColors.warning, shape: BoxShape.circle)),
              const SizedBox(width: 5),
              Text(responderStatus?.toUpperCase() ?? 'AVAILABLE', style: GoogleFonts.poppins(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
            ]),
          ),
          IconButton(icon: const Icon(Icons.logout, color: RapidGuardColors.white, size: 22), onPressed: _logout),
        ],
      ),
      body: (_currentIncidentId != null && responderStatus == 'busy' && !_isBackupResponder)
          ? Container(
        decoration: const BoxDecoration(gradient: RapidGuardGradients.background),
        child: SafeArea(child: Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          const CircularProgressIndicator(color: RapidGuardColors.red),
          const SizedBox(height: 20),
          Text('Active Incident', style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
          const SizedBox(height: 6),
          Text('${IncidentTypeHelper.getEmoji(_currentIncident?['incidentType'])} ${_currentIncident?['incidentType'] ?? 'Emergency'}', style: GoogleFonts.poppins(fontSize: 14, color: RapidGuardColors.textGreyLight)),
          const SizedBox(height: 24),
          ElevatedButton.icon(onPressed: _showActiveIncidentSheet, icon: const Icon(Icons.map), label: const Text('View Incident Map'), style: ElevatedButton.styleFrom(backgroundColor: RapidGuardColors.info, padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14))),
        ]))),
      )
          : IndexedStack(index: _selectedIndex, children: [_buildDashboard(), _buildAssignments(), _buildPerformance(), _buildReportsPage()]),
      bottomNavigationBar: BottomNavigationBar(
        type: BottomNavigationBarType.fixed,
        backgroundColor: RapidGuardColors.shieldDark,
        selectedItemColor: RapidGuardColors.red,
        unselectedItemColor: RapidGuardColors.textGrey,
        selectedLabelStyle: GoogleFonts.poppins(fontSize: 11, fontWeight: FontWeight.w600),
        unselectedLabelStyle: GoogleFonts.poppins(fontSize: 11),
        currentIndex: _selectedIndex,
        onTap: (i) => setState(() => _selectedIndex = i),
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home_outlined), activeIcon: Icon(Icons.home), label: 'Home'),
          BottomNavigationBarItem(icon: Icon(Icons.assignment_outlined), activeIcon: Icon(Icons.assignment), label: 'Jobs'),
          BottomNavigationBarItem(icon: Icon(Icons.bar_chart_outlined), activeIcon: Icon(Icons.bar_chart), label: 'Stats'),
          BottomNavigationBarItem(icon: Icon(Icons.map_outlined), activeIcon: Icon(Icons.map), label: 'Reports'),
        ],
      ),
    );
  }

  void _showNotificationsPanel() {
    showModalBottomSheet(
      context: context, backgroundColor: RapidGuardColors.shieldDark, isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => DraggableScrollableSheet(initialChildSize: 0.5, minChildSize: 0.3, maxChildSize: 0.85, expand: false, builder: (_, sc) => Column(children: [
        const SizedBox(height: 12),
        Container(width: 40, height: 4, decoration: BoxDecoration(color: RapidGuardColors.textMuted, borderRadius: BorderRadius.circular(2))),
        const SizedBox(height: 16),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('Notifications', style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.bold, color: RapidGuardColors.white)),
          if (_notifications.isNotEmpty) TextButton(onPressed: () async {
            final user = FirebaseAuth.instance.currentUser;
            if (user == null) return;
            for (final n in _notifications) {
              await FirebaseFirestore.instance.collection('users').doc(user.uid).collection('notifications').doc(n['id'] as String).update({'read': true});
            }
            if (ctx.mounted) Navigator.pop(ctx);
          }, child: Text('Clear all', style: GoogleFonts.poppins(color: RapidGuardColors.textGrey, fontSize: 12))),
        ])),
        const SizedBox(height: 8),
        Expanded(child: _notifications.isEmpty
            ? Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [const Icon(Icons.notifications_none, size: 48, color: RapidGuardColors.textGrey), const SizedBox(height: 12), Text('No notifications', style: GoogleFonts.poppins(color: RapidGuardColors.textGrey))]))
            : ListView.builder(controller: sc, padding: const EdgeInsets.fromLTRB(12, 0, 12, 24), itemCount: _notifications.length, itemBuilder: (_, i) {
          final n = _notifications[i];
          final type = n['type'] as String? ?? '';
          final isUnread = n['read'] == false;
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: isUnread ? RapidGuardColors.info.withOpacity(0.1) : RapidGuardColors.shieldDark,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: isUnread ? RapidGuardColors.info.withOpacity(0.3) : RapidGuardColors.shieldRim),
            ),
            child: ListTile(
              leading: Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: (type == 'backup' ? RapidGuardColors.warning : type == 'chat' ? RapidGuardColors.success : RapidGuardColors.red).withOpacity(0.15), shape: BoxShape.circle), child: Icon(type == 'backup' ? Icons.people : type == 'chat' ? Icons.chat : Icons.emergency, color: type == 'backup' ? RapidGuardColors.warning : type == 'chat' ? RapidGuardColors.success : RapidGuardColors.red, size: 20)),
              title: Text(n['title'] as String? ?? '', style: GoogleFonts.poppins(color: RapidGuardColors.white, fontSize: 13, fontWeight: isUnread ? FontWeight.bold : FontWeight.normal)),
              subtitle: Text(n['message'] as String? ?? '', style: GoogleFonts.poppins(color: RapidGuardColors.textGrey, fontSize: 11), maxLines: 2),
              trailing: isUnread ? Container(width: 8, height: 8, decoration: const BoxDecoration(color: RapidGuardColors.red, shape: BoxShape.circle)) : null,
            ),
          );
        }),
        ),
      ])),
    );
    _bellCtrl.stop();
    _bellCtrl.reset();
  }
}