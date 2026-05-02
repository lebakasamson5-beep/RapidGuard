import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../citizen/incident_model.dart';

class IncidentService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  // Get current user
  User? getCurrentUser() {
    return _auth.currentUser;
  }

  // Create new incident
  Future<String> createIncident({
    required String incidentType,
    required int riskScore,
    required Map<String, double> location,
    required String description,
    required String priority,
    required String locationAddress,
  }) async {
    try {
      final user = getCurrentUser();
      if (user == null) throw Exception('User not logged in');

      final now = DateTime.now();

      final incidentData = {
        'userId': user.uid,
        'userEmail': user.email,
        'incidentType': incidentType,
        'riskScore': riskScore,
        'status': 'open',
        'location': {
          'lat': location['lat'],
          'lng': location['lng'],
        },
        'locationAddress': locationAddress,
        'timestamp': Timestamp.fromDate(now),
        'description': description,
        'priority': priority,
        'assignedResponder': null,
        'updates': [
          {
            'status': 'open',
            'message': 'Alert sent to dispatch',
            'timestamp': now.toIso8601String(),
          }
        ],
      };

      DocumentReference docRef = await _firestore.collection('incidents').add(incidentData);
      print('Incident created with ID: ${docRef.id}');
      return docRef.id;
    } catch (e) {
      print('Error creating incident: $e');
      throw Exception('Failed to create incident: $e');
    }
  }

  // Get user's incidents
  Stream<List<IncidentModel>> getUserIncidents() {
    final user = getCurrentUser();
    if (user == null) return Stream.value([]);

    return _firestore
        .collection('incidents')
        .where('userId', isEqualTo: user.uid)
        .orderBy('timestamp', descending: true)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs.map((doc) {
        return IncidentModel.fromMap(doc.id, doc.data());
      }).toList();
    });
  }

  // Get single incident by ID
  Future<IncidentModel?> getIncidentById(String incidentId) async {
    try {
      DocumentSnapshot doc = await _firestore.collection('incidents').doc(incidentId).get();
      if (doc.exists) {
        return IncidentModel.fromMap(doc.id, doc.data() as Map<String, dynamic>);
      }
      return null;
    } catch (e) {
      print('Error getting incident: $e');
      return null;
    }
  }

  // Update incident status
  Future<void> updateIncidentStatus(String incidentId, String newStatus, String message) async {
    try {
      final incidentRef = _firestore.collection('incidents').doc(incidentId);

      await incidentRef.update({
        'status': newStatus,
        'updates': FieldValue.arrayUnion([
          {
            'status': newStatus,
            'message': message,
            'timestamp': DateTime.now().toIso8601String(),
          }
        ]),
      });
    } catch (e) {
      print('Error updating incident: $e');
      throw Exception('Failed to update incident: $e');
    }
  }

  // Get incident types
  List<Map<String, dynamic>> getIncidentTypes() {
    return [
      {'name': '🔥 Fire', 'icon': Icons.fire_hydrant, 'color': Colors.red, 'risk': 5},
      {'name': '🚑 Medical', 'icon': Icons.medical_services, 'color': Colors.green, 'risk': 4},
      {'name': '🚨 Crime', 'icon': Icons.gavel, 'color': Colors.purple, 'risk': 5},
      {'name': '🚗 Accident', 'icon': Icons.car_crash, 'color': Colors.orange, 'risk': 4},
      {'name': '⚠️ Other', 'icon': Icons.warning, 'color': Colors.amber, 'risk': 3},
    ];
  }

  // Get risk level description
  String getRiskDescription(int riskScore) {
    switch (riskScore) {
      case 5:
        return 'Critical - Immediate action required';
      case 4:
        return 'High - Respond quickly';
      case 3:
        return 'Medium - Monitor situation';
      case 2:
        return 'Low - Non-emergency';
      default:
        return 'Unknown';
    }
  }
}