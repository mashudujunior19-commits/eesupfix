import 'dart:async';
import 'dart:io';
import 'package:data/eesupools/data_source/eesupool_data_source.dart';
import 'package:data/eesupools/models/chat_message.dart';
import 'package:data/eesupools/models/chat_message_reaction.dart';
import 'package:data/eesupools/models/eesupool.dart';
import 'package:data/eesupools/models/eesupool_event.dart';
import 'package:data/eesupools/models/eesupool_issue.dart';
import 'package:data/eesupools/models/eesupool_level.dart';
import 'package:data/eesupools/models/eesupool_member.dart';
import 'package:data/eesupools/models/eesupool_order.dart';
import 'package:data/eesupools/models/consolidation_candidate.dart';
import 'package:data/eesupools/models/eesupool_request.dart';
import 'package:data/eesupools/models/eesupool_type.dart';
import 'package:data/eesupools/models/media_file.dart';
import 'package:data/eesupools/models/receiver_role.dart';
import 'package:data/orders/models/order_product.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/eesupool_settings.dart';

class EESUpoolSupabaseImp implements EESUpoolDataSource {
  final SupabaseClient client;
  EESUpoolSupabaseImp({required this.client});

  @override
  Future<int?> createEESUpool({
    required String sessionId,
    required String name,
    String? description,
    int? parent,
    EESUpoolLevel? level,
    required EESUpoolType type,
  }) async {
    final response =
        await client.schema('communities').rpc('create_new_eesupool', params: {
      'admin_id': sessionId,
      'name': name,
      'description': description,
      'level': level?.toString(),
      'parent_id': parent,
      'type': type.toString(),
    });
    return response;
  }

  @override
  Future<bool> deleteMember(int poolId, String userId,
      {bool? asBusiness}) async {
    try {
      final business = await _profileOf(userId, asBusiness);
      var member = client
          .schema('communities')
          .from('eesupool_member')
          .delete()
          .eq('user_id', userId)
          .eq('eesupool_id', poolId);
      if (business != null) member = member.eq('as_business', business);
      await member;
      var request = client
          .schema('communities')
          .from('eesupool_request')
          .delete()
          .eq('user_id', userId)
          .eq('eesupool_id', poolId);
      if (business != null) request = request.eq('as_business', business);
      await request;
      return true;
    } catch (e) {
      print(e);
      return false;
    }
  }

  @override
  Future<String?> removeMember(int poolId, String userId,
      {bool? asBusiness}) async {
    final res = await client.schema('communities').rpc('remove_pool_member',
        params: {
          'p_pool_id': poolId,
          'p_user_id': userId,
          if (asBusiness != null) 'p_as_business': asBusiness,
        });
    if (res is Map && res['ok'] == true) return null;
    return (res is Map ? res['reason'] as String? : null) ??
        'Failed to remove the member';
  }

  @override
  Future<String?> memberRemovalBlocker(int poolId, String userId,
      {bool? asBusiness}) async {
    final res = await client.schema('communities').rpc(
        'member_removal_blockers',
        params: {
          'p_pool_id': poolId,
          'p_user_id': userId,
          if (asBusiness != null) 'p_as_business': asBusiness,
        });
    if (res is! Map) return null;
    if (res['has_role'] == true) {
      return 'This member has a role assigned on an order that is not '
          'finished. Remove their role first.';
    }
    if (((res['open_orders'] as num?) ?? 0) > 0) {
      return 'This member has an order that has not been completed. Wait '
          'until it is collected or cancelled.';
    }
    return null;
  }

  @override
  Future<void> updatePool(EESUpool pool) async {
    await client
        .schema('communities')
        .from('eesupool')
        .update(pool.toJson())
        .eq('id', pool.eesupoolId ?? 0);
  }

  @override
  Future<List<EESUpool>> fetchEESUpools(
    String sessionId,
    EESUpoolType type,
  ) async {
    final res = await client.schema('communities').rpc(
      'get_user_eesupools_v2',
      params: {
        'id': sessionId,
        'limit_to': 100,
        'pool_type': type.toString(),
      },
    );
    return (res as List).map((e) => EESUpool.fromJson(e)).toList();
  }

  @override
  Future<List<ChatMessage>> getPoolMessages(
    int poolId,
    int limit,
    bool approved,
  ) async {
    final res = await client.schema('communities').rpc('get_eesupool_messages',
        params: {'pool_id': poolId, 'limit_to': limit});

    List<ChatMessage> list =
        (res as List).map((e) => ChatMessage.fromJson(e)).toList();
    return list;
  }

  @override
  Future<List<ChatMessage>> getUnApprovedPoolMessages(
      int poolId, int limit) async {
    final res = await client
        .schema('communities')
        .rpc('get_eesupool_messages',
            params: {'pool_id': poolId, 'limit_to': limit})
        .eq('is_approved', false)
        .eq('is_deleted', false);

    List<ChatMessage> list =
        (res as List).map((e) => ChatMessage.fromJson(e)).toList();
    return list;
  }

  @override
  Future<ChatMessage> getPoolMessageById(int id) async {
    final res =
        await client.schema('communities').rpc('get_message_by_id', params: {
      'm_id': id,
    }).single();
    return ChatMessage.fromJson(res);
  }

  @override
  Stream<List<ChatMessage>> streamPoolMessages(int poolId, int limit) async* {
    // Realtime is only used as a "something changed" signal; the list itself is
    // always re-fetched. The stream is re-opened if the socket drops, so a
    // chat that lost its connection keeps receiving messages instead of going
    // silent until the screen is reopened.
    while (true) {
      try {
        // Newest first, so a freshly inserted message is the row the stream
        // emits (without an order the limit keeps an arbitrary older row).
        final stream = client
            .schema('communities')
            .from('message')
            .stream(primaryKey: ['id'])
            .eq('eesupool_id', poolId)
            .order('created_at', ascending: false)
            .limit(1);
        await for (final _ in stream) {
          try {
            yield await getPoolMessages(poolId, limit, true);
          } catch (e) {
            // A failed re-fetch must not end the subscription; the next
            // event (or the periodic refresh) will bring the list up to date.
            print('Chat refresh failed: $e');
          }
        }
      } catch (e) {
        print('Chat stream error: $e');
      }
      await Future<void>.delayed(const Duration(seconds: 3));
    }
  }

  @override
  Future<({int id, bool isApproved, String moderationStatus})> sendChatMessage({
    required int poolId,
    required String authorId,
    required String? content,
    required String plainText,
    int? replyOnId,
    List<MediaFile>? media,
    List<String>? hashTags,
    List<EESUpoolLevel>? broadcastTo,
    required bool isApproved,
  }) async {
    // Errors propagate: the sender must know when a message was not sent.
    final res =
        await client.schema('communities').rpc('send_chat_message', params: {
      'p_pool_id': poolId,
      'p_author_id': authorId,
      'p_content': content,
      'p_plain_text': plainText,
      'p_reply_on_id': replyOnId,
      'p_attachments': media?.map((e) => e.toJson()).toList(),
      'p_hash_tags': hashTags,
      'p_broadcast_to': broadcastTo?.map((e) => e.toString()).toList(),
      'p_is_approved': isApproved,
    });
    final row = (res as List).first as Map<String, dynamic>;
    return (
      id: row['id'] as int,
      isApproved: row['is_approved'] as bool,
      moderationStatus: row['moderation_status'] as String,
    );
  }

  @override
  Future<String?> uploadFile(File file) async {
    final path = '${DateTime.now().millisecondsSinceEpoch.toString()}.png';
    const options = FileOptions(cacheControl: '3600', upsert: false);
    await client.storage
        .from('message_attachments')
        .upload(path, file, fileOptions: options);

    final url = client.storage.from('message_attachments').getPublicUrl(path);
    return url;
  }

  @override
  Future<List<ChatMessage>> searchPoolMessages(
      int poolId, String query, int limit) async {
    final res = await client.rpc('search_eesupool_chat_messages', params: {
      'pool_id': poolId,
      'query': query,
      'limit_to': limit,
    });
    List<ChatMessage> list =
        (res as List).map((e) => ChatMessage.fromJson(e)).toList();
    return list;
  }

  @override
  Future<void> addChatMessageReaction(ChatMessageReaction reaction) async {
    await client.schema('communities').rpc('add_or_delete_reaction', params: {
      '_message_id': reaction.messageId,
      '_member_id': reaction.memberId,
      '_liked': reaction.liked,
    });
  }

  @override
  Future<List<ChatMessage>> getPoolMessagesByHashTags(
      int poolId, String hastTag, int limit) async {
    final res = await client
        .schema('communities')
        .rpc('get_eesupool_messages_by_hash_tag', params: {
      'pool_id': poolId,
      'limit_to': limit,
      'hash_tag': hastTag,
    });

    List<ChatMessage> list =
        (res as List).map((e) => ChatMessage.fromJson(e)).toList();
    return list;
  }

  @override
  Future<EESUpool> fetchEESUpool(int poolId, String userId) async {
    final res = await client.rpc('get_eesupool_by_id', params: {
      '_user_id': userId,
      '_pool_id': poolId,
    }).single();
    return EESUpool.fromJson(res);
  }

  @override
  Future<void> deleteChatMessage(int messageId) async {
    await client
        .schema('communities')
        .from('message')
        .delete()
        .eq('id', messageId);
  }

  @override
  Future<void> softDeleteChatMessage(int messageId) async {
    await client
        .schema('communities')
        .from('message')
        .update({'is_deleted': true}).eq('id', messageId);
  }

  @override
  Future<List<EESUpoolMember>> fetchEESUpoolMembers(
    int poolId,
    int limit,
  ) async {
    final result =
        await client.schema('communities').rpc('get_eesupool_members', params: {
      'pool_id': poolId,
      'limit_to': limit,
    });
    return (result as List).map((e) => EESUpoolMember.fromJson(e)).toList();
  }

  @override
  Future<void> updatePoolMember(EESUpoolMember member) async {
    await client
        .schema('communities')
        .from('eesupool_member')
        .update(member.toJson())
        .eq('id', member.memberId);
  }

  @override
  Future<List<EESUpoolIssue>> fetchIssues(int poolId, int limit) async {
    final result =
        await client.schema('communities').rpc('get_eesupool_issues', params: {
      'pool_id': poolId,
      'limit_to': limit,
    });
    return (result as List).map((e) => EESUpoolIssue.fromJson(e)).toList();
  }

  @override
  Future<void> markIssueAsResolved(String issueId, DateTime? date) async {
    await client
        .schema('communities')
        .from('eesupool_issue')
        .update({'resolved_at': date?.toIso8601String()}).eq('id', issueId);
  }

  @override
  Future<void> reportIssue(EESUpoolIssue issue) async {
    await client
        .schema('communities')
        .from('eesupool_issue')
        .insert(issue.toJson());
  }

  @override
  Future<void> createEESUpoolEvent(EESUpoolEvent event) async {
    await client.schema('communities').from('event').insert(event.toJson());
  }

  @override
  Future<List<EESUpoolEvent>> fetchEESUpoolEvents(int poolId, int limit) async {
    final result =
        await client.schema('communities').rpc('get_eesupool_events', params: {
      'pool_id': poolId,
    });
    return (result as List).map((e) => EESUpoolEvent.fromJson(e)).toList();
  }

  @override
  Future<void> updateEESUpoolEvent(EESUpoolEvent event) async {
    await client
        .schema('communities')
        .from('event')
        .update(event.toJson())
        .eq('id', event.id);
  }

  @override
  Future<void> subscribeToEvent(String eventId, String membershipId) async {
    await client.schema('communities').from('event_attendee').insert({
      'event_id': eventId,
      'member_id': membershipId,
    });
  }

  @override
  Future<void> unsubscribeFromEvent(String eventId, String membershipId) async {
    await client
        .schema('communities')
        .from('event_attendee')
        .delete()
        .eq('event_id', eventId)
        .eq('member_id', membershipId);
  }

  @override
  Future<void> approveChatMessage(int messageId) async {
    await client.schema('communities').rpc('review_message', params: {
      'p_message_id': messageId,
      'p_approve': true,
    });
  }

  @override
  Future<void> rejectChatMessage(int messageId) async {
    await client.schema('communities').rpc('review_message', params: {
      'p_message_id': messageId,
      'p_approve': false,
    });
  }

  @override
  Future<void> flagChatMessage(int messageId, String? reason) async {
    await client.schema('communities').rpc('flag_message', params: {
      'p_message_id': messageId,
      'p_reason': reason,
    });
  }

  @override
  Future<void> updateEvent(EESUpoolEvent event) async {
    await client
        .schema('communities')
        .from('event')
        .update(event.toJson())
        .eq('id', event.id);
  }

  @override
  Future<List<EESUpoolRequest>> fetchEESUpoolRequests({
    int? poolId,
    String? userId,
    required String type,
    required int limit,
  }) async {
    final res = await client
        .schema('communities')
        .rpc('get_eesupool_requests_and_invites', params: {
      'pool_id': poolId,
      'p_user_id': userId,
      'p_type': type,
      'limit_to': limit,
    });

    return (res as List).map((e) => EESUpoolRequest.fromJson(e)).toList();
  }

  @override
  Future<dynamic> searchProfilesForInvites({
    required int poolId,
    required String query,
    required int limit,
  }) async {
    final results = await client
        .schema('communities')
        .rpc('search_profiles_for_eesupool_invites', params: {
      'pool_id': poolId,
      'query_str': query,
      'limit_to': limit,
    });

    return results;
  }

  @override
  Future<void> createEESUpoolRequest(
    String userId,
    int poolId,
    String type, {
    bool? asBusiness,
  }) async {
    // Without as_business the database picks the profile (see
    // communities.stamp_as_business).
    await client.schema('communities').from('eesupool_request').insert({
      'user_id': userId,
      'eesupool_id': poolId,
      'type': type,
      if (asBusiness != null) 'as_business': asBusiness,
    });
  }

  @override
  Future<void> deleteInviteOrRequest(String userId, int poolId,
      {bool? asBusiness}) async {
    final business = await _profileOf(userId, asBusiness);
    var query = client
        .schema('communities')
        .from('eesupool_request')
        .delete()
        .eq('user_id', userId)
        .eq('eesupool_id', poolId);
    if (business != null) query = query.eq('as_business', business);
    await query;
  }

  @override
  Future<void> updateEESUpoolRequest(String userId, int poolId, String status,
      {bool? asBusiness}) async {
    final business = await _profileOf(userId, asBusiness);
    // Errors propagate so callers can tell the user the update failed
    // instead of silently treating it as done.
    var query = client
        .schema('communities')
        .from('eesupool_request')
        .update({'status': status})
        .eq('user_id', userId)
        .eq('eesupool_id', poolId);
    if (business != null) query = query.eq('as_business', business);
    await query;
  }

  /// Which of [userId]'s profiles (Individual or Business) a membership or
  /// request row belongs to: [asBusiness] when the caller knows it, the
  /// profile in use for the signed-in user, otherwise unknown (null).
  Future<bool?> _profileOf(String userId, bool? asBusiness) async {
    if (asBusiness != null) return asBusiness;
    if (userId != client.auth.currentUser?.id) return null;
    final active =
        await client.schema('communities').rpc('my_business_mode');
    return active == true;
  }

  @override
  Stream<void> poolRequestChanges(int poolId) {
    late final StreamController<void> controller;
    RealtimeChannel? channel;
    controller = StreamController<void>(
      onListen: () {
        channel = client
            .channel('eesupool_request_$poolId')
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'communities',
              table: 'eesupool_request',
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'eesupool_id',
                value: poolId,
              ),
              callback: (_) => controller.add(null),
            )
            .subscribe();
      },
      onCancel: () async {
        final c = channel;
        if (c != null) await client.removeChannel(c);
      },
    );
    return controller.stream;
  }

  @override
  Future<bool> createEESUpoolOrder(EESUpoolOrder order) async {
    try {
      Map<String, dynamic> ord = order.toJson();
      ord.addAll(
        {'receivers': order.receivers?.map((e) => e.memberId).toList()},
      );
      await client.schema('communities').from('eesupool_order').insert(ord);
      return true;
    } catch (e) {
      return false;
    }
  }

  @override
  Future<List<EESUpoolOrder>> fetchEESUpoolOrders(int poolId, int limit) async {
    final res = await client.schema('communities').rpc(
      'get_eesupool_orders',
      params: {
        'pool_id': poolId,
        'limit_to': limit,
      },
    );
    return (res as List).map((e) => EESUpoolOrder.fromJson(e)).toList();
  }

  @override
  Future<List<EESUpoolOrder>> fetchUserOpenEESUpoolOrders(String userId) async {
    final res = await client.schema('communities').rpc(
      'get_open_eesupool_orders',
      params: {'_user_id': userId, '_eesupool_id': null, '_limit_to': 500},
    );
    return (res as List).map((e) => EESUpoolOrder.fromJson(e)).toList();
  }

  @override
  Future<Set<String>> fetchRoleIneligibleMemberIds(int poolId) async {
    final res = await client
        .schema('communities')
        .rpc('get_role_ineligible_members', params: {'_eesupool_id': poolId});
    return (res as List? ?? const []).map((e) => '$e').toSet();
  }

  @override
  Future<void> closePoolOrder(int orderId) async {
    await client
        .schema('communities')
        .rpc('close_pool_order', params: {'_order_id': orderId});
  }

  @override
  Future<bool> updateEESUpoolOrder(EESUpoolOrder order) async {
    // Receivers and their roles are owned by addOrderReceiver /
    // removeOrderReceiver / updateOrderReceiverRoles. Leaving them out here stops a stale copy
    // of the order (e.g. "Close order" after editing receivers) from
    // overwriting roles that were just saved.
    final payload = order.toJson()
      ..remove('receivers')
      ..remove('receiver_roles');
    await client
        .schema('communities')
        .from('eesupool_order')
        .update(payload)
        .eq('id', order.id);
    return true;
  }

  @override
  Future<dynamic> searchPoolsByType(
    String query,
    String userId,
    EESUpoolType type,
    int limit,
  ) async {
    final res = await client.schema('communities').rpc(
      'search_for_eesupools_by_type',
      params: {
        'query_str': query,
        '_user_id': userId,
        '_type': type.toString(),
        'limit_to': limit,
      },
    );

    return res;
  }

  @override
  Future<dynamic> searchKasiPools(
    String query,
    String userId,
    int limit, {
    double? lat,
    double? lng,
  }) async {
    return client.schema('communities').rpc(
      'search_kasi_pools',
      params: {
        'query_str': query,
        '_user_id': userId,
        'lat': lat,
        'lng': lng,
        'limit_to': limit,
      },
    );
  }

  @override
  Future<dynamic> searchTradePools(
      double lat, double lng, String userId, String query, int limit) async {
    final res = await client.schema('communities').rpc(
      'search_for_trade_eesupools',
      params: {
        'query_str': query,
        '_user_id': userId,
        'limit_to': limit,
        'lat': lat,
        'lng': lng,
      },
    ).order('distance', ascending: true);

    return res;
  }

  @override
  Future<bool> joinKasi(String userId, int poolId) async {
    try {
      await client.schema('communities').from('eesupool_member').insert({
        'user_id': userId,
        'eesupool_id': poolId,
        'role': EESUpoolMemberRole.member.toString(),
      });
      return true;
    } catch (e) {
      return false;
    }
  }

  @override
  Future kasiStreetsSearch({
    required int parentId,
    required String userId,
    required int limit,
  }) async {
    final res = await client.schema('communities').rpc(
      'get_eesupools_descendants_streets_for_requests',
      params: {
        'parent_pool_id': parentId,
        '_user_id': userId,
        'limit_to': limit,
      },
    ).order('name', ascending: true);

    return res;
  }

  @override
  Future<List<EESUpool>> fetchEESUpoolDescendants({
    required int poolId,
    required String userId,
    required int limit,
  }) async {
    final res = await client
        .schema('communities')
        .rpc('get_eesupools_descendants', params: {
      '_user_id': userId,
      'parent_pool_id': poolId,
      'limit_to': limit
    });
    return (res as List).map((e) => EESUpool.fromJson(e)).toList();
  }

  @override
  Future<List<EESUpool>> searchEESUpoolDescendants({
    required String query,
    required int poolId,
    required String userId,
    required int limit,
  }) async {
    final res = await client
        .schema('communities')
        .rpc('search_eesupools_descendants', params: {
      '_user_id': userId,
      'parent_pool_id': poolId,
      'limit_to': limit,
      'query_str': query,
    });
    return (res as List).map((e) => EESUpool.fromJson(e)).toList();
  }

  @override
  Future<bool> transferMember(
      {required String memberId,
      required int newPoolId,
      required EESUpoolMemberRole role}) async {
    try {
      await client.schema('communities').from('eesupool_member').update({
        'eesupool_id': newPoolId,
        'role': role.toString(),
      }).eq(
        'id',
        memberId,
      );
      return true;
    } catch (e) {
      print(e);
      return false;
    }
  }

  @override
  Future<bool> addMessageSeens(String memberId, int messageId) async {
    try {
      await client
          .schema('communities')
          .from('message_seen')
          .insert({'message_id': messageId, 'member_id': memberId});
      return true;
    } catch (e) {
      if (kDebugMode) {
        print('====>$e<=====');
      }
      return false;
    }
  }

  @override
  Future<List<EESUpool>> searchUserEESUpools({
    required String query,
    required String userId,
    required EESUpoolType type,
    required int limit,
  }) async {
    final res = await client
        .schema('communities')
        .rpc('search_user_eesupools', params: {
      '_user_id': userId,
      'query_str': query,
      '_type': type.toString(),
      'limit_to': limit,
    });
    return (res as List).map((e) => EESUpool.fromJson(e)).toList();
  }

  @override
  Future<int> countEESUpoolByType(String userId, EESUpoolType type) async {
    final count = await client.schema('communities').rpc(
        'count_user_eesupools_by_type',
        params: {'_id': userId, '_type': type.toString()});
    return count;
  }

  @override
  Future<EESUpoolOrder?> fetchEESUpoolOpenOrder(int poolId) async {
    try {
      final order = await client
          .schema('communities')
          .rpc('get_open_eesupool_order', params: {'pool_id': poolId}).single();
      return EESUpoolOrder.fromJson(order);
    } catch (e) {
      return null;
    }
  }

  @override
  Future<EESUpoolOrder?> fetchEESUpoolOrderById(int orderId) async {
    try {
      final order = await client
          .schema('communities')
          .rpc('get_eesupool_order_by_id', params: {'order_id': orderId}).single();
      return EESUpoolOrder.fromJson(order);
    } catch (e) {
      return null;
    }
  }

  @override
  Future<bool> updateMemberOrderAssignments(
    List<MemberOrderAssignment> assignment,
    int orderId,
  ) async {
    // Saved atomically (and validated) server-side: replacing the rows with
    // a client-side delete-then-insert lost every role if the insert failed.
    await client.schema('communities').rpc(
      'set_order_assignments',
      params: {
        '_order_id': orderId,
        '_assignments': assignment
            .map((e) => {
                  'member_id': e.memberId,
                  'privilage': e.privilage.toString(),
                })
            .toList(),
      },
    );
    return true;
  }

  @override
  Future<List<EESUpoolMember>> fetchMembersByIdList(List<String> ids) async {
    final results = await client.schema('communities').rpc(
        'get_eesupool_members_by_id_array',
        params: {'members': ids.toList()});
    return (results as List).map((e) => EESUpoolMember.fromJson(e)).toList();
  }

  @override
  Future<bool> addOrderReceiver(int orderId, String memberId) async {
    // Errors propagate so the caller can show the server's message.
    await client.schema('communities').rpc('add_order_receiver', params: {
      'p_order_id': orderId,
      'p_member_id': memberId,
    });
    return true;
  }

  @override
  Future<bool> removeOrderReceiver(int orderId, String memberId) async {
    await client.schema('communities').rpc('remove_order_receiver', params: {
      'p_order_id': orderId,
      'p_member_id': memberId,
    });
    return true;
  }

  @override
  Future<List<ConsolidationCandidate>> fetchConsolidationCandidates(
    int orderId,
  ) async {
    final res = await client
        .schema('communities')
        .rpc('get_consolidation_candidates', params: {'p_order_id': orderId});
    return (res as List)
        .map((e) => ConsolidationCandidate.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> consolidateOrders(int orderId, int targetOrderId) async {
    await client.schema('communities').rpc('consolidate_orders', params: {
      'p_order_id': orderId,
      'p_target_order_id': targetOrderId,
    });
  }

  @override
  Future<bool> updateOrderReceiverRoles(
    int orderId,
    Map<String, ReceiverRole> roles,
  ) async {
    // Validated server-side: known roles only, receivers of this order only.
    await client.schema('communities').rpc('update_order_receiver_roles',
        params: {
          'p_order_id': orderId,
          'p_roles': const ReceiverRolesConverter().toJson(roles),
        });
    return true;
  }

  @override
  Future<List<OrderProduct>> fetchPoolOrderProducts(int orderId) async {
    final res =
        await client.schema('sales').rpc('get_pool_order_products', params: {
      'ord_id': orderId,
    });
    return (res as List).map((e) => OrderProduct.fromJson(e)).toList();
  }

  @override
  Future<EESUpoolSettings?> getEesupoolSettings(String userId) async {
    try {
      final result = await client.schema('communities').rpc(
        'get_eesupool_info',
        params: {'user_uuid': userId},
      );

      print('Raw result: $result'); // Print raw result to understand structure

      if (result is List && result.isNotEmpty) {
        print('Raw result list: $result');
        for (var entry in result) {
          print('Entry: $entry'); // Check each entry for issues
        }

        // Find the first valid entry with a non-null user_count
        final filteredResult = result.firstWhere(
          (entry) => entry['user_count'] != null,
          orElse: () => result.first, // Default to first if none found
        );

        print('Filtered result: $filteredResult'); // Check filtered result

        // Explicitly handle the user_count value to ensure it's always a number
        var userCountValue = filteredResult['user_count'];

        if (userCountValue == null || userCountValue == 0) {
          userCountValue = 0.0; // Default to 0.0 if it's null or 0
        } else {
          // Ensure it's cast to double if necessary
          userCountValue = (userCountValue as num).toDouble();
        }

        filteredResult['user_count'] = userCountValue;

        print('user_count type: ${filteredResult['user_count']}');
        print('user_count value: ${filteredResult['user_count']}');

        print('settings: $filteredResult');
        EESUpoolSettings settings = EESUpoolSettings.fromJson(filteredResult);
        print('EESUpoolSettings: $settings'); // Print created settings object

        return settings;
      } else {
        print('No settings found');
        return null;
      }
    } catch (e) {
      if (kDebugMode) {
        print("Error fetching EESUpoolSettings: $e");
      }
      return null;
    }
  }

  // @override
  // Future<EESUpoolSettings?> getEesupoolSettings(String userId) async {
  //   try {
  //     final result = await client.schema('communities').rpc(
  //       'get_eesupool_info',
  //       params: {'user_uuid': userId},
  //     );
  //     print('Raw result: $result');
  //     if (result is List && result.isNotEmpty) {
  //       final filteredResult = result.firstWhere(
  //         (entry) => entry['user_count'] != null,
  //         orElse: () => result.first,
  //       );

  //       print('settings: $filteredResult');
  //       return EESUpoolSettings.fromJson(filteredResult);
  //     } else {
  //       print('No settings found');
  //       return null;
  //     }
  //   } catch (e) {
  //     if (kDebugMode) {
  //       print("Error fetching EESUpoolSettings: $e");
  //     }
  //     return null;
  //   }
  // }

  @override
  Future<bool> updateMemberCount(int poolId, String userId, num count) async {
    try {
      await client.schema('communities').rpc('update_member_count', params: {
        'p_eesupool_id': poolId,
        'p_user_id': userId,
        'p_count': count,
      });
      return true;
    } catch (e) {
      print('Error updating member count: $e');
      return false;
    }
  }

  @override
  Future<bool> removeAdmin(int poolId, String userId) async {
    try {
      await client.schema('communities').rpc('remove_admin', params: {
        'p_eesupool_id': poolId,
        'p_user_id': userId,
      });
      return true;
    } catch (e) {
      print('Error removing admin: $e');
      return false;
    }
  }
}
