// Top-bar cart icon button with a live item-count badge.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/rental_cart_provider.dart';

/// Displays the Rental Cart icon with a live badge whenever items are in the cart.
class CartIconButton extends ConsumerWidget {
  const CartIconButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(rentalCartProvider).length;
    return IconButton(
      tooltip: 'Rental cart ($count ${count == 1 ? 'item' : 'items'})',
      onPressed: () => context.push('/cart'),
      icon: Badge(
        label: Text(count > 99 ? '99+' : '$count'),
        isLabelVisible: count > 0,
        child: const Icon(Icons.shopping_cart_outlined),
      ),
    );
  }
}
