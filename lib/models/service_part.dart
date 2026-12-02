import 'package:flutter/material.dart';

class ServicePart {
  final String id;
  final String name;
  final double intervalKm;
  final IconData icon;
  double lastResetKm;

  ServicePart({
    required this.id,
    required this.name,
    required this.intervalKm,
    required this.icon,
    this.lastResetKm = 0.0,
  });
}