import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format/money.dart';
import '../../core/mode/app_mode.dart';
import '../../core/providers.dart';
import '../../core/routing/app_router.dart';
import '../../l10n/app_localizations.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_dimensions.dart';
import '../../theme/app_text_styles.dart';
import '../booking/booking_labels.dart';
import '../booking/data/booking_models.dart';
import '../booking/widgets/booking_widgets.dart';
import '../rider/rider_labels.dart';
import 'data/order_models.dart';
import 'data/orders_repository.dart';
import 'order_labels.dart';

/// The history loaded so far: pages fetched newest first, the cursor for the next (older) page,
/// and the state of a "load more" in flight.
class OrderHistory {
  const OrderHistory({
    required this.orders,
    this.nextBefore,
    this.loadingMore = false,
    this.loadMoreFailed = false,
  });

  final List<Order> orders;
  final String? nextBefore;
  final bool loadingMore;
  final bool loadMoreFailed;

  bool get hasMore => nextBefore != null;
}

final orderHistoryProvider = AsyncNotifierProvider.autoDispose
    .family<OrderHistoryController, OrderHistory, AppMode>(
      OrderHistoryController.new,
      retry: (_, _) => null,
    );

/// One side's order history, fetched a page at a time (GET /orders or /riders/me/orders).
class OrderHistoryController extends AsyncNotifier<OrderHistory> {
  OrderHistoryController(this.side);

  final AppMode side;

  Future<OrderPage> _page(OrdersRepository repo, String? before) =>
      side == AppMode.rider
      ? repo.riderOrders(before: before)
      : repo.senderOrders(before: before);

  @override
  Future<OrderHistory> build() async {
    final page = await _page(ref.watch(ordersRepositoryProvider), null);
    return OrderHistory(orders: page.orders, nextBefore: page.nextBefore);
  }

  /// Appends the next page. A failure keeps what is shown and offers a retry at the list's end.
  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || !current.hasMore || current.loadingMore) return;
    state = AsyncData(
      OrderHistory(
        orders: current.orders,
        nextBefore: current.nextBefore,
        loadingMore: true,
      ),
    );
    try {
      final page = await _page(
        ref.read(ordersRepositoryProvider),
        current.nextBefore,
      );
      if (!ref.mounted) return;
      final seen = {for (final o in current.orders) o.id};
      state = AsyncData(
        OrderHistory(
          orders: [
            ...current.orders,
            ...page.orders.where((o) => !seen.contains(o.id)),
          ],
          nextBefore: page.nextBefore,
        ),
      );
    } catch (_) {
      if (!ref.mounted) return;
      state = AsyncData(
        OrderHistory(
          orders: current.orders,
          nextBefore: current.nextBefore,
          loadMoreFailed: true,
        ),
      );
    }
  }
}

/// Past and current orders for one side, newest first.
class OrderHistoryScreen extends ConsumerWidget {
  const OrderHistoryScreen({super.key, required this.side});

  final AppMode side;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final history = ref.watch(orderHistoryProvider(side));
    final orders = history.whenData((h) => h.orders);
    Widget body;
    if (orders.hasError && !orders.hasValue) {
      body = MessageView(
        key: const Key('history.error'),
        icon: Icons.wifi_off,
        title: l.historyLoadFailed,
        actionLabel: l.retryButton,
        actionKey: const Key('history.retry'),
        onAction: () => ref.invalidate(orderHistoryProvider(side)),
      );
    } else if (!orders.hasValue) {
      body = const LoadingView();
    } else if (orders.value!.isEmpty) {
      body = MessageView(
        key: const Key('history.empty'),
        icon: Icons.receipt_long_outlined,
        title: l.historyEmpty,
      );
    } else {
      final list = [...orders.value!]
        ..sort(
          (a, b) => (b.createdAt ?? DateTime(0)).compareTo(
            a.createdAt ?? DateTime(0),
          ),
        );
      final state = history.value!;
      final controller = ref.read(orderHistoryProvider(side).notifier);
      body = RefreshIndicator(
        onRefresh: () => ref.refresh(orderHistoryProvider(side).future),
        child: ListView.separated(
          padding: const EdgeInsets.all(AppLayout.screenPadding),
          // The extra last item fetches the next page when it scrolls into view.
          itemCount: list.length + (state.hasMore ? 1 : 0),
          separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.s3),
          itemBuilder: (context, i) {
            if (i == list.length) {
              return _LoadMore(
                failed: state.loadMoreFailed,
                onLoad: controller.loadMore,
              );
            }
            return HistoryRow(
              order: list[i],
              onTap: () => context.push(
                AppRoutes.orderDetailFor(
                  list[i].id,
                  asRider: side == AppMode.rider,
                ),
              ),
            );
          },
        ),
      );
    }
    return Scaffold(
      key: const Key('screen.history'),
      appBar: AppBar(
        title: Text(
          side == AppMode.rider ? l.historyRiderTitle : l.historyTitle,
        ),
      ),
      body: SafeArea(child: body),
    );
  }
}

/// The list's last item while older orders remain: a spinner that loads them as soon as it is
/// shown, or a retry button after a failed load.
class _LoadMore extends StatefulWidget {
  const _LoadMore({required this.failed, required this.onLoad});

  final bool failed;
  final Future<void> Function() onLoad;

  @override
  State<_LoadMore> createState() => _LoadMoreState();
}

class _LoadMoreState extends State<_LoadMore> {
  @override
  void initState() {
    super.initState();
    if (!widget.failed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.onLoad());
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.failed) {
      return Center(
        child: TextButton(
          key: const Key('history.loadMore.retry'),
          onPressed: widget.onLoad,
          child: Text(AppLocalizations.of(context).retryButton),
        ),
      );
    }
    return const Center(
      key: Key('history.loadMore'),
      child: Padding(
        padding: EdgeInsets.all(AppSpacing.s4),
        child: CircularProgressIndicator(),
      ),
    );
  }
}

class HistoryRow extends StatelessWidget {
  const HistoryRow({super.key, required this.order, required this.onTap});

  final Order order;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = context.colors;
    final o = order;
    final created = o.createdAt;
    return SurfaceCard(
      padding: EdgeInsets.zero,
      child: InkWell(
        key: Key('history.order.${o.id}'),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppLayout.minTapTarget),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.s4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: AppSpacing.s10,
                  height: AppSpacing.s10,
                  decoration: BoxDecoration(
                    color: serviceTint(c, o.serviceType),
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Icon(
                    serviceIcon(o.serviceType),
                    color: serviceAccent(c, o.serviceType),
                  ),
                ),
                const SizedBox(width: AppSpacing.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        o.dropoffAddress,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.labelLg.copyWith(color: c.ink),
                      ),
                      Text(
                        l.historyFrom(o.pickupAddress),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.bodySm.copyWith(color: c.inkMuted),
                      ),
                      const SizedBox(height: AppSpacing.s2),
                      Wrap(
                        spacing: AppSpacing.s2,
                        runSpacing: AppSpacing.s1,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          StatusChip(order: o),
                          if (created != null)
                            Text(
                              formatDateTime(l, created),
                              style: AppTextStyles.labelSm.copyWith(
                                color: c.inkFaint,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (o.agreedPrice != null) ...[
                  const SizedBox(width: AppSpacing.s2),
                  Text(
                    formatKes(o.agreedPrice!),
                    key: Key('history.price.${o.id}'),
                    style: AppTextStyles.mono.copyWith(color: c.ink),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
