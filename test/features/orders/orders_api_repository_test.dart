import 'package:flutter_test/flutter_test.dart';
import 'package:ridelink/core/api/api_client.dart';
import 'package:ridelink/core/auth/access_token_source.dart';
import 'package:ridelink/core/config/app_config.dart';
import 'package:ridelink/features/orders/data/orders_repository.dart';

import '../../support/fakes.dart';

Map<String, dynamic> _order(String id) => {
  'id': id,
  'service_type': 'delivery',
  'status': 'completed',
  'pickup_address': 'A',
  'dropoff_address': 'B',
};

void main() {
  late FakeAdapter adapter;

  ApiOrdersRepository repo(Map<String, FakeHandler> routes) {
    adapter = FakeAdapter(routeHandler(routes));
    return ApiOrdersRepository(
      ApiClient(
        AppConfig(apiBaseUrl: Uri.parse('http://test.local')),
        tokens: _StaticTokens(),
        adapter: adapter,
      ),
    );
  }

  test('history pages send ?before and read next_before', () async {
    final orders = repo({
      'riders/me/orders': (_) => jsonResponse(200, {
        'orders': [_order('o2'), _order('o1')],
        'next_before': 'o1',
      }),
    });

    final first = await orders.riderOrders();
    expect(adapter.requests.last.queryParameters, isEmpty);
    expect(first.orders.map((o) => o.id), ['o2', 'o1']);
    expect(first.nextBefore, 'o1');

    await orders.riderOrders(before: 'o1');
    expect(adapter.requests.last.queryParameters, {'before': 'o1'});
  });

  test('the last page has no next_before', () async {
    final orders = repo({
      'orders': (_) => jsonResponse(200, {'orders': [], 'next_before': null}),
    });

    final page = await orders.senderOrders();

    expect(page.orders, isEmpty);
    expect(page.nextBefore, isNull);
  });
}

class _StaticTokens implements AccessTokenSource {
  @override
  String? get accessToken => 'access-1';

  @override
  bool get hasSession => true;

  @override
  bool get accessTokenExpiresSoon => false;

  @override
  Future<bool> refresh() async => false;
}
