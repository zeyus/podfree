/// Where fetching the ad detector stands.
enum DetectorPhase {
  /// Looking whether it's here already.
  checking,

  /// Not fetched; the listener can ask for it.
  missing,
  fetching,

  /// Fetched, loading the model.
  starting,
  ready,
  failed,

  /// This site was built without it.
  absent,
}

class DetectorStatus {
  const DetectorStatus(this.phase, {this.done = 0, this.total = 0, this.error});

  final DetectorPhase phase;

  /// Bytes fetched, and to fetch in all.
  final int done, total;
  final String? error;

  double? get progress => total > 0 ? done / total : null;
}

/// The ad detector as a separate download. The web version works without it, so
/// the page opens quickly, and fetches it when the listener asks; from then on
/// it's kept in browser storage. The apps have it built in.
abstract interface class DetectorDownload {
  DetectorStatus get status;
  Stream<DetectorStatus> get changes;

  /// Fetches it (or tries again) and starts it.
  Future<void> fetch();
}
