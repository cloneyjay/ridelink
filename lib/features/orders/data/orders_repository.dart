import '../../../core/api/api_client.dart';
import '../../payments/data/payment_models.dart';
import 'order_models.dart';

/// Order calls shared by both sides: details, history, ratings, receiver link.
abstract class OrdersRepository {
  Future<OrderDetails> details(String orderId);

  /// GET /orders (orders I sent): one page, older than [before] when given.
  Future<OrderPage> senderOrders({String? before});

  /// GET /riders/me/orders (orders I rode): one page, older than [before] when given.
  Future<OrderPage> riderOrders({String? before});

  Future<List<Rating>> ratings(String orderId);

  /// Throws ApiException 409 `already_rated` when this party has rated already.
  Future<Rating> submitRating(
    String orderId, {
    required int score,
    String? comment,
  });

  Future<ReceiverLink> createReceiverLink(String orderId);

  /// GET /orders/{id}/payment. The sender gets it only while `payment_requested`
  /// (422 `payment_details_hidden` otherwise); the assigned rider at any active status.
  Future<OrderPayment> payment(String orderId);
}

class ApiOrdersRepository implements OrdersRepository {
  ApiOrdersRepository(this._api);

  final ApiClient _api;

  static Map<String, dynamic> _map(Object? data) =>
      (data as Map).cast<String, dynamic>();

  Future<OrderPage> _page(String path, String? before) async =>
      OrderPage.fromJson(
        _map(
          await _api.get(
            path,
            query: before == null ? null : {'before': before},
          ),
        ),
      );

  @override
  Future<OrderDetails> details(String orderId) async =>
      OrderDetails.fromJson(_map(await _api.get('orders/$orderId')));

  @override
  Future<OrderPage> senderOrders({String? before}) => _page('orders', before);

  @override
  Future<OrderPage> riderOrders({String? before}) =>
      _page('riders/me/orders', before);

  @override
  Future<List<Rating>> ratings(String orderId) async => [
    for (final r
        in (_map(await _api.get('orders/$orderId/ratings'))['ratings']
                as List? ??
            const []))
      Rating.fromJson(_map(r)),
  ];

  @override
  Future<Rating> submitRating(
    String orderId, {
    required int score,
    String? comment,
  }) async => Rating.fromJson(
    _map(
      await _api.post(
        'orders/$orderId/rating',
        data: {'score': score, 'comment': ?comment},
      ),
    ),
  );

  @override
  Future<ReceiverLink> createReceiverLink(String orderId) async =>
      ReceiverLink.fromJson(
        _map(await _api.post('orders/$orderId/receiver-link')),
      );

  @override
  Future<OrderPayment> payment(String orderId) async =>
      OrderPayment.fromJson(_map(await _api.get('orders/$orderId/payment')));
}
