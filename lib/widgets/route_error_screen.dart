// Simple fallback screen displayed when a route is missing required navigation data.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use

// Centers a plain error message when a route cannot be opened.
class RouteErrorScreen extends StatelessWidget {
  const RouteErrorScreen({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(message, textAlign: TextAlign.center),
      ),
    ),
  );
}
