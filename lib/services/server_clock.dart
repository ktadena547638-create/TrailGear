// Synchronizes a local stopwatch against Firestore server time for rental countdowns.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

// Estimates current server time using a Firestore timestamp anchor and local stopwatch.
class ServerClock {
  ServerClock({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _firestore = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;
  DateTime? _serverAnchor;
  Stopwatch? _elapsed;

  // Writes and reads a server timestamp in _clock/{uid} to anchor the local stopwatch.
  Future<void> synchronize() async {
    DateTime resolved = DateTime.now();
    final uid = _auth.currentUser?.uid;
    if (uid != null) {
      try {
        final ref = _firestore.collection('_clock').doc(uid);
        await ref.set({'ts': FieldValue.serverTimestamp()});
        final snapshot = await ref.get(const GetOptions(source: Source.server));
        final ts = snapshot.data()?['ts'];
        if (ts is Timestamp) {
          resolved = ts.toDate();
        }
      } catch (_) {
        // Fall back to local device clock when offline or unauthenticated.
      }
    }
    _serverAnchor = resolved;
    _elapsed = Stopwatch()..start();
  }

  // Returns the estimated current server time by adding elapsed stopwatch time to the anchor.
  DateTime get now {
    final anchor = _serverAnchor;
    final elapsed = _elapsed;
    if (anchor == null || elapsed == null) {
      throw StateError('The server clock has not been synchronized.');
    }
    return anchor.add(elapsed.elapsed);
  }

  DateTime rentalDeadline(DateTime activatedAt, int rentalHours) =>
      activatedAt.add(Duration(hours: rentalHours));
}
