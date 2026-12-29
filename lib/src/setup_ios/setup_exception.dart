/// A reason to stop that the customer can act on.
class SetupException implements Exception {
  const SetupException(this.message);

  final String message;

  @override
  String toString() => message;
}
