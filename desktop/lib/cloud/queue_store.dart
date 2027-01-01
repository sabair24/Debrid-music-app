/// The queue, in Firestore.
///
/// Split from `queue.dart` on purpose: the rules about claiming, leases and how often progress may
/// be written are the part worth testing, and they should not need a Firebase project to run.
library;

import 'firestore.dart';
import 'queue.dart';

class FirestoreQueue implements QueueBackend {
  /// Een vaste [Firestore] (toetsen), of [vers]: per handeling een met een sleutel die nú geldt. Firebase-sleutels
  /// verlopen na ongeveer een uur; met één vaste viel dit na een uur stil uit tot de app herstartte (controle 06-12-2026).
  FirestoreQueue({Firestore? db, Future<Firestore?> Function()? vers, required this.uid})
      : _vast = db,
        _vers = vers;

  final Firestore? _vast;
  final Future<Firestore?> Function()? _vers;

  Future<Firestore> _db() async {
    final d = _vers == null ? _vast : await _vers();
    if (d == null) throw StateError('niet (meer) ingelogd bij de cloud');
    return d;
  }
  final String uid;

  String get _collection => 'users/$uid/queue';

  /// Alles van een opdracht behalve de inhoud (`payload`): die kan 1 MB zijn, en deze lijst wordt elke minuut gelezen.
  /// Op 01-01-2027 haalde de pc zo elke minuut 12 MB op, voor twaalf opdrachten die al lang klaar waren.
  static const _kort = [
    'kind', 'title', 'status', 'claimedBy', 'leaseUntil', 'progress', 'detail', 'requestedBy', 'requestedAt', //
    'attempts',
  ];

  @override
  Future<List<QueueItem>> list() async {
    final docs = await (await _db()).list(_collection, velden: _kort);
    final items = <QueueItem>[];
    for (final d in docs) {
      final item = QueueItem.fromFields(d.id, d.data);
      if (item != null) items.add(item);
    }
    // Time-ordered ids, so this is also request order.
    items.sort((a, b) => a.id.compareTo(b.id));
    return items;
  }

  @override
  Future<QueueItem?> get(String id) async {
    final doc = await (await _db()).get('$_collection/$id');
    return doc == null ? null : QueueItem.fromFields(doc.id, doc.data);
  }

  @override
  Future<void> put(QueueItem item) async => (await _db()).set('$_collection/${item.id}', item.toFields());

  @override
  Future<void> patch(String id, Map<String, dynamic> fields) async =>
      (await _db()).set('$_collection/$id', fields);

  @override
  Future<void> remove(String id) async => (await _db()).delete('$_collection/$id');
}
