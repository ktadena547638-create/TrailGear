// Streams local payment, return, and adjustment receipts for the signed-in renter.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use

import '../config/env.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';

// Lists itemized receipts from Firestore's test_inbox collection newest first.
class ReceiptInboxScreen extends StatelessWidget {
  const ReceiptInboxScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      return const Scaffold(
        body: Center(child: Text('Sign in to view receipts.')),
      );
    }

    // Query only receipts belonging to the signed-in renter.
    final receipts = FirebaseFirestore.instance
        .collection('test_inbox')
        .where('renterUid', isEqualTo: uid)
        .snapshots();

    return Scaffold(
      appBar: AppBar(title: const Text('Receipt inbox')),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: receipts,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(
              child: Text('Receipts could not be loaded from the local inbox.'),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final documents = [...snapshot.data!.docs]
            ..sort((left, right) {
              final leftTime = left.data()['createdAt'];
              final rightTime = right.data()['createdAt'];
              final leftMillis = leftTime is Timestamp
                  ? leftTime.millisecondsSinceEpoch
                  : 0;
              final rightMillis = rightTime is Timestamp
                  ? rightTime.millisecondsSinceEpoch
                  : 0;
              return rightMillis.compareTo(leftMillis);
            });
          if (documents.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Paid and returned rental receipts will appear here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: kSlateMoss),
                ),
              ),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: documents.length,
            itemBuilder: (context, index) {
              final data = documents[index].data();
              final type = data['type'] == 'return'
                  ? 'Return receipt'
                  : data['type'] == 'adjustment'
                  ? 'Local adjustment simulation'
                  : Env.useSimulatedPayments || data['noMoneyMoved'] == true
                  ? 'Simulated payment receipt'
                  : 'Payment receipt';
              final items = data['items'] as List<dynamic>? ?? const [];
              return Card(
                color: kPureWhite,
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.receipt_long, color: kPineGreen),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              type,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                          ),
                          Text(
                            formatPhp((data['total'] as num? ?? 0)),
                            style: const TextStyle(
                              color: kPineGreen,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${data['gearName'] ?? 'Gear'} · ${data['hubName'] ?? 'Hub'}',
                        style: const TextStyle(color: kSlateMoss),
                      ),
                      if (data['billingUnit'] is String)
                        Text(
                          '${data['rentalUnits'] ?? ''} ${data['billingUnit'] == 'daily' ? 'day(s)' : 'hour(s)'} · agreed rate ${formatPhp((data['agreedRate'] as num? ?? 0))}',
                          style: const TextStyle(color: kSlateMoss),
                        ),
                      if (Env.useSimulatedPayments || data['noMoneyMoved'] == true)
                        const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: Text(
                            'Simulated transaction — no real money moved.',
                            style: TextStyle(color: kSlateMoss, fontSize: 12),
                          ),
                        ),
                      const Divider(height: 20),
                      for (final item in items)
                        if (item is Map)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${item['description'] ?? 'Rental'}'
                                    '${item['quantity'] == null ? '' : ' × ${item['quantity']}'}',
                                  ),
                                ),
                                Text(formatPhp((item['amount'] as num? ?? 0))),
                              ],
                            ),
                          ),
                      Text(
                        'Booking ${data['bookingId'] ?? ''}',
                        style: const TextStyle(color: kSlateMoss, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
