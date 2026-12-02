import 'package:data/auth/repository/auth_repository.dart';
import 'package:data/get_involved/data_source/get_involved_data_source.dart';
import 'package:data/get_involved/models/contact_person.dart';
import 'package:data/get_involved/models/document_type.dart';
import 'package:data/get_involved/models/get_involved_submission.dart';
import 'package:data/get_involved/models/picked_document.dart';
import 'package:data/get_involved/models/business_profile.dart';
import 'package:data/get_involved/models/profile_switch_state.dart';
import 'package:data/get_involved/models/submission_document.dart';
import 'package:data/utils/eesup_exception.dart';
import 'package:either_dart/either.dart';

class GetInvolvedRepository {
  final AuthRepository authRepository;
  final GetInvolvedDataSource dataSource;

  GetInvolvedRepository({
    required this.authRepository,
    required this.dataSource,
  });

  Future<Either<EESUpException, GetInvolvedSubmission>> submitApplication(
    GetInvolvedSubmission submission,
  ) async {
    final result = authRepository.executeFutureWithAuth((id) {
      return dataSource.createSubmission(submission.copyWith(userId: id));
    });
    return result;
  }

  /// Updates an existing submission, e.g. to opt into KasiLift after the
  /// fact (see [GetInvolvedSubmission.isKasilift]).
  Future<Either<EESUpException, GetInvolvedSubmission>> updateSubmission(
    GetInvolvedSubmission submission,
  ) async {
    final result = authRepository.executeFutureWithAuth((_) {
      return dataSource.updateSubmission(submission);
    });
    return result;
  }

  /// Uploads a single supporting document to private storage (scoped under
  /// the current user's own folder) and records it against [submissionId].
  Future<Either<EESUpException, SubmissionDocument>> uploadDocument({
    required String submissionId,
    required DocumentType documentType,
    required PickedDocument document,
  }) async {
    final result = authRepository.executeFutureWithAuth((id) async {
      final ext = document.extension;
      final path =
          '$id/$submissionId/${documentType}_${DateTime.now().millisecondsSinceEpoch}.$ext';
      final storedPath =
          await dataSource.uploadDocumentFile(path, document.bytes);
      if (storedPath == null) {
        throw EESUpException(message: 'Could not upload the document.');
      }
      return dataSource.attachDocument(
        SubmissionDocument(
          submissionId: submissionId,
          documentType: documentType,
          filePath: storedPath,
        ),
      );
    });
    return result;
  }

  /// Records the contact persons (up to 3) for a submission in one batch
  /// insert.
  Future<Either<EESUpException, List<ContactPerson>>> saveContactPersons({
    required String submissionId,
    required List<ContactPerson> contactPersons,
  }) async {
    final result = authRepository.executeFutureWithAuth((_) {
      return dataSource.attachContactPersons(submissionId, contactPersons);
    });
    return result;
  }

  Future<Either<EESUpException, List<GetInvolvedSubmission>>>
      fetchMySubmissions() async {
    final result = authRepository.executeFutureWithAuth((id) {
      return dataSource.fetchSubmissionsByUser(id);
    });
    return result;
  }

  /// Becomes a Kasipromoter. Not allowed unless the user is a KasiLift
  /// Organisation; then [message] holds the server's exact explanation.
  Future<Either<EESUpException, ({bool ok, String? message})>>
      becomeKasipromoter() async {
    return authRepository.executeFutureWithAuth((_) {
      return dataSource.becomeKasipromoter();
    });
  }

  Future<Either<EESUpException, ({bool ok, String? message})>>
      kasipromoterEligibility() async {
    return authRepository.executeFutureWithAuth((_) {
      return dataSource.kasipromoterEligibility();
    });
  }

  Future<Either<EESUpException, ProfileSwitchState>> profileSwitchState() {
    return authRepository.executeFutureWithAuth((_) {
      return dataSource.profileSwitchState();
    });
  }

  /// Gets the business account ready in the background (see
  /// [GetInvolvedDataSource.prepareBusinessProfile]); failures are ignored.
  Future<void> prepareBusinessProfile() async {
    await authRepository.executeFutureWithAuth((_) {
      return dataSource.prepareBusinessProfile();
    });
  }

  /// Switches between the Individual and Business profile. The server only
  /// allows the Business profile after an approved Get Involved application.
  Future<Either<EESUpException, ProfileSwitchState>> switchProfile({
    required bool toBusiness,
    String? businessId,
    bool fromBusiness = false,
  }) {
    return authRepository.executeFutureWithAuth((_) {
      return dataSource.switchProfile(
        toBusiness: toBusiness,
        businessId: businessId,
        fromBusiness: fromBusiness,
      );
    });
  }

  /// The approved business (name, referral code and the details typed in at
  /// registration), or null when there is none.
  Future<Either<EESUpException, BusinessProfile?>> businessProfile() {
    return authRepository.executeFutureWithAuth((_) {
      return dataSource.businessProfile();
    });
  }
}
