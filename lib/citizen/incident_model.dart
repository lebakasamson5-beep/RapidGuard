import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class IncidentModel {
  final String id;
  final String userId;
  final String userEmail;
  final String incidentType;
  final int riskScore;
  final String status;
  final Map<String, dynamic> location;
  final String locationAddress;
  final DateTime timestamp;
  final String description;
  final String priority;
  final String? assignedResponder;
  final List<Map<String, dynamic>> updates;

  IncidentModel({
    required this.id,
    required this.userId,
    required this.userEmail,
    required this.incidentType,
    required this.riskScore,
    required this.status,
    required this.location,
    required this.locationAddress,
    required this.timestamp,
    required this.description,
    required this.priority,
    this.assignedResponder,
    required this.updates,
  });

  factory IncidentModel.fromMap(String id, Map<String, dynamic> map) {
    // Handle timestamp conversion safely
    DateTime timestamp;
    if (map['timestamp'] is Timestamp) {
      timestamp = (map['timestamp'] as Timestamp).toDate();
    } else if (map['timestamp'] is DateTime) {
      timestamp = map['timestamp'] as DateTime;
    } else {
      timestamp = DateTime.now();
    }

    return IncidentModel(
      id: id,
      userId: map['userId'] ?? '',
      userEmail: map['userEmail'] ?? '',
      incidentType: map['incidentType'] ?? 'Unknown',
      riskScore: map['riskScore'] ?? 3,
      status: map['status'] ?? 'open',
      location: Map<String, dynamic>.from(map['location'] ?? {'lat': 0.0, 'lng': 0.0}),
      locationAddress: map['locationAddress'] ?? 'Unknown location',
      timestamp: timestamp,
      description: map['description'] ?? '',
      priority: map['priority'] ?? 'normal',
      assignedResponder: map['assignedResponder'],
      updates: List<Map<String, dynamic>>.from(map['updates'] ?? []),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'userId': userId,
      'userEmail': userEmail,
      'incidentType': incidentType,
      'riskScore': riskScore,
      'status': status,
      'location': location,
      'locationAddress': locationAddress,
      'timestamp': timestamp,
      'description': description,
      'priority': priority,
      'assignedResponder': assignedResponder,
      'updates': updates,
    };
  }

  String getStatusIcon() {
    switch (status) {
      case 'open':
        return '🟡';
      case 'assigned':
        return '🔵';
      case 'resolved':
        return '🟢';
      case 'closed':
        return '⚫';
      default:
        return '⚪';
    }
  }

  String getStatusText() {
    return status.toUpperCase();
  }

  Color getStatusColor() {
    switch (status) {
      case 'open':
        return Colors.orange;
      case 'assigned':
        return Colors.blue;
      case 'resolved':
        return Colors.green;
      case 'closed':
        return Colors.grey;
      default:
        return Colors.grey;
    }
  }
}