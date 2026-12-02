import 'package:data/auth/models/user_role.dart';
import 'package:data/partners/data_source/partner_data_source.dart';
import 'package:data/partners/models/partner.dart';
import 'package:data/partners/models/partner_application.dart';
import 'package:data/surveys/models/survey.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class PartnerSupabaseImpl implements PartnerDataSource {
  final SupabaseClient _client;

  PartnerSupabaseImpl(this._client);

  @override
  Future<List<Partner>> fetchPartnerships(UserRole role) async {
    final response = await _client
        .schema('services')
        .rpc('get_available_partnerships', params: {
      'role': role.toString(),
    });
    return (response as List).map((e) => Partner.fromJson(e)).toList();
  }

  @override
  Future<List<Survey>> fetchPartnerShipSurveys(
    String userId,
    List<String> surveys,
  ) async {
    final response = await _client.schema('services').rpc(
      'get_partnership_surveys',
      params: {
        '_user_id': userId,
        '_surveys': surveys,
      },
    );
    return (response as List).map((e) => Survey.fromJson(e)).toList();
  }

  @override
  Future<List<PartnerApplication>> fetchPartnerApplications(
    String userId,
    String partnerId,
  ) async {
    final response = await _client
        .schema('services')
        .from('partner_application')
        .select()
        .eq('partner_id', partnerId)
        .eq('user_id', userId);
    return response.map((e) => PartnerApplication.fromJson(e)).toList();
  }

  @override
  Future<int> createPartnerApplications(String userId, String partnerId) async {
    // A failure here used to come back as "1" (a made-up application number),
    // so the app carried on as if the application had been created (Pack
    // BUG-089). Let the real error reach the user instead.
    final res = await _client
        .schema('services')
        .rpc('create_new_partner_application', params: {
      '_partner_id': partnerId,
      '_user_id': userId,
    });
    return res;
  }

  @override
  Future<bool> updatePartnerApplications(PartnerApplication application) async {
    try {
      // .select() returns the rows that were really changed. When the row is
      // locked or not the member's own, nothing changes and no error is raised,
      // which used to be reported as a successful save.
      final updated = await _client
          .schema('services')
          .from('partner_application')
          .update({'survey_responses': application.surveyResponses})
          .eq('id', application.id)
          .select('id');
      return updated.isNotEmpty;
    } catch (e) {
      return false;
    }
  }

  @override
  Future<({bool eligible, String? reason})> fetchEligibility(
      String partnerId) async {
    final res = await _client
        .schema('services')
        .rpc('get_partner_eligibility', params: {'_partner_id': partnerId});
    final rows = res as List;
    if (rows.isEmpty) return (eligible: true, reason: null);
    final row = Map<String, dynamic>.from(rows.first as Map);
    return (
      eligible: (row['eligible'] as bool?) ?? false,
      reason: row['reason'] as String?,
    );
  }
}
