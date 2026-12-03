import 'dart:io';

import 'package:data/orders/models/order.dart';
import 'package:data/orders/models/order_ticket.dart';

import '../models/order_product.dart';

abstract class OrdersDataSource {
  ///Create an order and returns the order id and the outstanding amount
  ///if any
  ///Outstanding amount is used to pay with eft while the other amount is settled
  ///with the retail wallet
  Future<OrderResponse> createOrder(Order order);

  Stream<List<Order>> streamCustomerOrders({
    required String userId,
    required List<OrderStatus> statuses,
    required int limit,
  });

  Stream<List<Order>> streamEESUpreneurOrders({
    required String shopId,
    required List<OrderStatus> statuses,
    required int limit,
  });

  Stream<Order> streamOrderChanges({required int orderId});

  Stream<List<Order>> streamEESUpoolMemberOrders({
    required int poolOrderId,
    required List<OrderStatus> statuses,
    required int limit,
  });

  Future<List<Order>> fetchOrders({
    String? userId,
    String? shopId,
    int? poolOrderId,
    required List<OrderStatus> statuses,
    required int limit,
  });

  Future<Order> fetchOrderById({required int orderId});

  Future<bool> saveOrderStatus(Order order);

  Future<String?> uploadTicketImage(String name, File file);

  Future<bool> saveOrderTicket(OrderTicket ticket);

  Future<List<OrderTicket>> fetchOrderTickets(int orderId);

  Future<List<OrderProduct>> fetchOrderProducts(int orderId);

  Future<bool> updateOrderStatus(int orderId, OrderStatus status);

  /// Cancels an order that is still waiting for an online payment that failed
  /// or was abandoned (BUG-031). False if it can no longer be cancelled.
  Future<bool> cancelUnpaidOrder(int orderId);
}
