class PostingAccountSnapshot {
  const PostingAccountSnapshot({
    required this.id,
    required this.isPostable,
    this.deletedAt,
  });

  final String id;
  final bool isPostable;
  final DateTime? deletedAt;

  bool get canReceivePosting =>
      id.trim().isNotEmpty && isPostable && deletedAt == null;
}

class AccountPolicy {
  const AccountPolicy();

  void requirePostable(PostingAccountSnapshot account) {
    if (!account.canReceivePosting) {
      throw StateError(
        'The selected account is unavailable for new entries.',
      );
    }
  }
}
