import 'dart:typed_data';

import 'package:data/get_involved/data_source/get_involved_data_source.dart';
import 'package:data/get_involved/models/contact_person.dart';
import 'package:data/get_involved/models/get_involved_submission.dart';
import 'package:data/get_involved/models/business_profile.dart';
import 'package:data/get_involved/models/profile_switch_state.dart';
import 'package:data/get_involved/models/submission_document.dart';
import 'package:data/utils/eesup_exception.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class GetInvolvedSupabaseImpl implements GetInvolvedDataSource {
  static const _bucket = 'get_involved_documents';

  final SupabaseClient client;

  GetInvolvedSupabaseImpl({required this.client});

  @override
  Future<GetInvolvedSubmission> createSubmission(
    GetInvolvedSubmission submission,
  ) async {
    final response = await client
        .schema('services')
        .from('get_involved_submissions')
        .insert(submission.toJson())
        .select()
        .single();
    return GetInvolvedSubmission.fromJson(response);
  }

  @override
  Future<GetInvolvedSubmission> updateSubmission(
    GetInvolvedSubmission submission,
  ) async {
    final response = await client
        .schema('services')
        .from('get_involved_submissions')
        .update(submission.toJson())
        .eq('id', submission.id!)
        .select()
        .single();
    return GetInvolvedSubmission.fromJson(response);
  }

  @override
  Future<String?> uploadDocumentFile(String path, Uint8List bytes) async {
    try {
      await client.storage.from(_bucket).uploadBinary(
            path,
            bytes,
            fileOptions: const FileOptions(cacheControl: '3600', upsert: true),
          );
      return path;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<SubmissionDocument> attachDocument(SubmissionDocument document) async {
    final response = await client
        .schema('services')
        .from('submission_documents')
        .insert(document.toJson())
        .select()
        .single();
    return SubmissionDocument.fromJson(response);
  }

  @override
  Future<List<ContactPerson>> attachContactPersons(
    String submissionId,
    List<ContactPerson> contactPersons,
  ) async {
    if (contactPersons.isEmpty) return [];
    final rows = contactPersons
        .map((c) => {
              'submission_id': submissionId,
              if (c.name != null) 'name': c.name,
              'email': c.email,
              'phone': c.phone,
              if (c.role != null) 'role': c.role.toString(),
            })
        .toList();
    final response = await client
        .schema('services')
        .from('submission_contacts')
        .insert(rows)
        .select();
    return response.map((e) => ContactPerson.fromJson(e)).toList();
  }

  @override
  Future<List<GetInvolvedSubmission>> fetchSubmissionsByUser(
    String userId,
  ) async {
    final response = await client
        .schema('services')
        .from('get_involved_submissions')
        .select()
        .eq('user_id', userId)
        .order('created_at', ascending: false);
    return response.map((e) => GetInvolvedSubmission.fromJson(e)).toList();
  }

  @override
  Future<({bool ok, String? message})> becomeKasipromoter() async {
    final res = await client.rpc('become_kasipromoter');
    return _okMessage(res);
  }

  @override
  Future<({bool ok, String? message})> kasipromoterEligibility() async {
    final res = await client.rpc('get_kasipromoter_eligibility');
    final rows = res as List;
    if (rows.isEmpty) return (ok: false, message: null);
    final row = Map<String, dynamic>.from(rows.first as Map);
    return (
      ok: (row['eligible'] as bool?) ?? false,
      message: row['message'] as String?,
    );
  }

  ({bool ok, String? message}) _okMessage(dynamic res) {
    final rows = res as List;
    if (rows.isEmpty) return (ok: false, message: null);
    final row = Map<String, dynamic>.from(rows.first as Map);
    return (
      ok: (row['ok'] as bool?) ?? false,
      message: row['message'] as String?,
    );
  }

  @override
  Future<ProfileSwitchState> profileSwitchState() async {
    try {
      final rows = await client.rpc('get_my_profiles') as List;
      return ProfileSwitchState.fromProfileRows(rows);
    } on PostgrestException catch (e) {
      // A database that doesn't have several businesses yet has no
      // get_my_profiles: fall back to its single-business answer.
      if (e.code != 'PGRST202' && e.code != '42883') rethrow;
    }
    final rows = await client.rpc('get_profile_switch_state') as List;
    if (rows.isEmpty) return ProfileSwitchState.unavailable;
    return ProfileSwitchState.fromLegacyRow(
      Map<String, dynamic>.from(rows.first as Map),
    );
  }

  /// Where the person's own session is kept while the app uses their business
  /// account, for going back when they sign in with a phone number (the
  /// switch-profile function cannot issue a sign-in for those).
  static const ownerSessionKey = 'towris_owner_refresh_token_v1';

  @override
  Future<void> prepareBusinessProfile() async {
    await client.functions.invoke('switch-profile', body: {'to': 'prepare'});
  }

  /// The business is its own account (no password). Switching asks the
  /// switch-profile edge function for a one-time sign-in to the other account
  /// and swaps the app's session, so wallets, orders, KasiPools, addresses,
  /// baskets and notifications are the business's own.
  @override
  Future<ProfileSwitchState> switchProfile({
    required bool toBusiness,
    String? businessId,
    bool fromBusiness = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final ownSession = client.auth.currentSession;

    Map<String, dynamic> answer;
    try {
      final res = await client.functions.invoke('switch-profile', body: {
        'to': toBusiness ? 'business' : 'individual',
        // An empty id comes from a database without several businesses: the
        // function then uses the first business, as it always did.
        if (toBusiness && businessId != null && businessId.isNotEmpty)
          'business_id': businessId,
      });
      answer = res.data is Map
          ? Map<String, dynamic>.from(res.data as Map)
          : <String, dynamic>{};
    } on FunctionException catch (e) {
      final details = e.details;
      final message = details is Map ? details['error'] as String? : null;
      throw EESUpException(
        message: message ?? 'Could not switch profiles. Please try again.',
        debugMessage: e.toString(),
      );
    }

    final tokenHash = answer['token_hash'] as String?;
    if (tokenHash != null) {
      // Keep the PERSON's session for the way back. Going from one business to
      // another must not replace it with the first business's session.
      if (toBusiness && !fromBusiness && ownSession?.refreshToken != null) {
        await prefs.setString(ownerSessionKey, ownSession!.refreshToken!);
      }
      await client.auth
          .verifyOTP(type: OtpType.magiclink, tokenHash: tokenHash);
    } else if (!toBusiness && answer['restore'] == true) {
      final saved = prefs.getString(ownerSessionKey);
      if (saved == null) {
        throw EESUpException(
          message: 'Please sign in again to go back to your individual '
              'profile.',
        );
      }
      await client.auth.setSession(saved);
    } else {
      throw EESUpException(
        message: answer['error'] as String? ??
            'Could not switch profiles. Please try again.',
      );
    }
    if (!toBusiness) await prefs.remove(ownerSessionKey);

    return ProfileSwitchState(available: true, businessActive: toBusiness);
  }

  @override
  Future<BusinessProfile?> businessProfile() async {
    final rows = await client.rpc('get_business_profile') as List;
    if (rows.isEmpty) return null;
    return BusinessProfile.fromJson(Map<String, dynamic>.from(rows.first as Map));
  }
}
