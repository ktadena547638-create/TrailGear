// Notification bell button with unread badge and slide-up alert feed sheet.
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../providers/auth_state_provider.dart';
import '../providers/notification_service_provider.dart';
import '../services/notification_service.dart';
import '../theme/app_colors.dart';

/// AppBar bell icon with an unread badge that opens the system notifications sheet.
class NotificationsBellButton extends ConsumerWidget {
  const NotificationsBellButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (Firebase.apps.isEmpty) {
      return const SizedBox.shrink();
    }
    final uid =
        ref.watch(authStateProvider).asData?.value?.uid ??
        FirebaseAuth.instance.currentUser?.uid ??
        '';
    if (uid.isEmpty) {
      return const SizedBox.shrink();
    }

    final service = ref.watch(notificationServiceProvider);
    ref.listen<AsyncValue<List<Map<String, dynamic>>>>(
      systemNotificationsProvider,
      (previous, next) {
        final items = next.asData?.value;
        if (items == null) return;
        final freshPopups = NotificationService.collectNewUnreadPopups(
          uid,
          items,
        );
        for (final item in freshPopups) {
          final id = item['id'] as String? ?? '';
          final title = item['title'] as String? ?? 'TrailGear update';
          final message = item['message'] as String? ?? '';
          unawaited(
            service.showInstantNotification(
              id: id,
              title: title,
              body: message,
            ),
          );
        }
      },
    );

    final latestItems =
        ref.watch(systemNotificationsProvider).asData?.value ?? const [];
    final unreadCount = latestItems.where((item) {
      final readBy = item['readBy'] as List<dynamic>? ?? const [];
      return !readBy.contains(uid);
    }).length;

    return IconButton(
      tooltip: 'Notifications',
      onPressed: () => showNotificationsSheet(context, uid: uid),
      icon: Badge(
        isLabelVisible: unreadCount > 0,
        label: Text(unreadCount > 99 ? '99+' : '$unreadCount'),
        child: const Icon(Icons.notifications_outlined),
      ),
    );
  }
}

/// Opens the system notifications feed modal sheet.
Future<void> showNotificationsSheet(
  BuildContext context, {
  required String uid,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: kPureWhite,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.68,
      minChildSize: 0.45,
      maxChildSize: 0.92,
      builder: (_, scrollController) {
        return Consumer(
          builder: (context, ref, _) {
            final service = ref.read(notificationServiceProvider);
            final notificationsAsync = ref.watch(systemNotificationsProvider);
            final items =
                notificationsAsync.asData?.value ??
                const <Map<String, dynamic>>[];
            final unreadIds = items
                .where((item) {
                  final readBy = item['readBy'] as List<dynamic>? ?? const [];
                  return !readBy.contains(uid);
                })
                .map((item) => item['id'] as String)
                .toList();

            return SafeArea(
              top: false,
              child: Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: kStoneBorder,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.notifications_active_outlined,
                          color: kPineGreen,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Notifications',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: kTrailCharcoal,
                            ),
                          ),
                        ),
                        if (unreadIds.isNotEmpty)
                          TextButton(
                            onPressed: () =>
                                service.markAllAsRead(unreadIds, uid),
                            child: const Text('Mark all as read'),
                          ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: kStoneBorder),
                  Expanded(
                    child:
                        notificationsAsync.isLoading &&
                            !notificationsAsync.hasValue
                        ? const Center(child: CircularProgressIndicator())
                        : items.isEmpty
                        ? const Center(
                            child: Padding(
                              padding: EdgeInsets.all(24),
                              child: Text(
                                'No notifications available',
                                style: TextStyle(color: kSlateMoss),
                              ),
                            ),
                          )
                        : ListView.separated(
                            controller: scrollController,
                            padding: const EdgeInsets.all(16),
                            itemCount: items.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final item = items[index];
                              final readBy =
                                  item['readBy'] as List<dynamic>? ?? const [];
                              final isRead = readBy.contains(uid);
                              final title =
                                  item['title'] as String? ?? 'System update';
                              final message = item['message'] as String? ?? '';
                              final ts = item['createdAt'];
                              final timeText = ts is Timestamp
                                  ? DateFormat('MMM d · h:mm a')
                                      .format(ts.toDate())
                                  : 'Just now';

                              final id = item['id'] as String? ?? '';
                              return Material(
                                color: isRead ? kPureWhite : kLightGreen,
                                borderRadius: BorderRadius.circular(12),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () {
                                    if (!isRead && id.isNotEmpty) {
                                      service.markAsRead(id, uid);
                                    }
                                    _showNotificationDetailsSheet(
                                      context,
                                      item,
                                    );
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: isRead
                                            ? kStoneBorder
                                            : kPineGreen.withValues(alpha: 0.35),
                                      ),
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Container(
                                          margin: const EdgeInsets.only(top: 4),
                                          width: 8,
                                          height: 8,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: isRead
                                                ? Colors.transparent
                                                : kPineGreen,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: Text(
                                                      title,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontWeight: isRead
                                                            ? FontWeight.w600
                                                            : FontWeight.bold,
                                                        fontSize: 13.5,
                                                        color: kTrailCharcoal,
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Text(
                                                    timeText,
                                                    maxLines: 1,
                                                    softWrap: false,
                                                    style: const TextStyle(
                                                      fontSize: 11,
                                                      color: kSlateMoss,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              if (message.isNotEmpty) ...[
                                                const SizedBox(height: 4),
                                                Text(
                                                  message,
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 12.5,
                                                    color: kSlateMoss,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        const Icon(
                                          Icons.chevron_right,
                                          size: 18,
                                          color: kSlateMoss,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    ),
  );
}

String _scopeLabel(String raw) {
  return switch (raw.trim().toLowerCase()) {
    'admin_only' || 'admin' => 'Admin Only',
    'admin_staff' || 'staff' || 'vendor' => 'Admin & Staff',
    'all' || 'admin_staff_renter' => 'All Users',
    'staff_renter' => 'Staff & Renter',
    'renter_only' || 'renter' => 'Personal',
    _ => 'System',
  };
}

String _categoryLabel(String raw) {
  return raw
      .replaceAll('_', ' ')
      .split(' ')
      .where((p) => p.isNotEmpty)
      .map((p) => '${p[0].toUpperCase()}${p.substring(1)}')
      .join(' ');
}

void _showNotificationDetailsSheet(
  BuildContext context,
  Map<String, dynamic> item,
) {
  final title = item['title'] as String? ?? 'System update';
  final message = item['message'] as String? ?? '';
  final type = item['type'] as String? ?? 'system';
  final scope = item['targetRole'] as String? ?? 'all';
  final relatedId = (item['relatedId'] as String? ?? '').trim();
  final hubId = (item['hubId'] as String? ?? '').trim();
  final ts = item['createdAt'];
  final timeText = ts is Timestamp
      ? DateFormat('MMM d, yyyy · h:mm a').format(ts.toDate())
      : 'Just now';

  showModalBottomSheet<void>(
    context: context,
    backgroundColor: kPureWhite,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: kStoneBorder,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                Chip(
                  label: Text(_scopeLabel(scope)),
                  backgroundColor: kLightGreen,
                  side: BorderSide.none,
                  labelStyle: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: kPineGreen,
                  ),
                ),
                Chip(
                  label: Text(_categoryLabel(type)),
                  backgroundColor: kChalkWhite,
                  side: const BorderSide(color: kStoneBorder),
                  labelStyle: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: kTrailCharcoal,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              title,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: kTrailCharcoal,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              timeText,
              style: const TextStyle(fontSize: 12, color: kSlateMoss),
            ),
            if (message.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                message,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: kTrailCharcoal,
                ),
              ),
            ],
            if (relatedId.isNotEmpty || hubId.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: kChalkWhite,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: kStoneBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (relatedId.isNotEmpty)
                      Text(
                        'Reference ID: $relatedId',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: kTrailCharcoal,
                        ),
                      ),
                    if (hubId.isNotEmpty) ...[
                      if (relatedId.isNotEmpty) const SizedBox(height: 4),
                      Text(
                        'Hub ID: $hubId',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: kSlateMoss,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              height: 44,
              child: FilledButton(
                onPressed: () => Navigator.pop(sheetContext),
                child: const Text('Close'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
