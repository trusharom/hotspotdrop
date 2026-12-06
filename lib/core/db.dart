import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// SQLite store: FIFO outbox queue (offline sync) + received inbox.
/// Schema follows the HotspotDrop blueprint (outbox with retry/status).
class HdDb {
  Database? _db;

  Future<Database> get db async {
    if (_db != null) return _db!;
    if (Platform.isWindows || Platform.isLinux) {
      sqfliteFfiInit();
    }
    final factory = databaseFactoryFfi;
    final dir = await getApplicationSupportDirectory();
    final path = '${dir.path}/hotspotdrop.db';
    _db = await factory.openDatabase(path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) async {
            await db.execute('''
              CREATE TABLE outbox(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                kind TEXT NOT NULL,            -- link | text | file
                payload TEXT,                  -- url or text body
                file_path TEXT,                -- local file for kind=file
                file_name TEXT,
                file_size INTEGER DEFAULT 0,
                status TEXT NOT NULL DEFAULT 'queued',  -- queued|sending|sent|failed
                attempts INTEGER NOT NULL DEFAULT 0,
                last_error TEXT,
                created_at INTEGER NOT NULL
              )''');
            await db.execute('''
              CREATE TABLE inbox(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                kind TEXT NOT NULL,            -- link | text | file
                payload TEXT,
                file_path TEXT,
                file_name TEXT,
                file_size INTEGER DEFAULT 0,
                from_name TEXT,
                received_at INTEGER NOT NULL
              )''');
            await db.execute('''
              CREATE TABLE activity(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                message TEXT NOT NULL,
                at INTEGER NOT NULL
              )''');
          },
        ));
    return _db!;
  }

  // ---- Outbox ----
  Future<int> enqueue({required String kind, String? payload, String? filePath, String? fileName, int fileSize = 0}) async {
    final d = await db;
    return d.insert('outbox', {
      'kind': kind,
      'payload': payload,
      'file_path': filePath,
      'file_name': fileName,
      'file_size': fileSize,
      'status': 'queued',
      'attempts': 0,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<List<Map<String, dynamic>>> queued() async {
    final d = await db;
    return d.query('outbox', where: "status IN ('queued','failed')", orderBy: 'created_at ASC');
  }

  Future<List<Map<String, dynamic>>> outboxAll() async {
    final d = await db;
    return d.query('outbox', orderBy: 'created_at DESC', limit: 100);
  }

  Future<Map<String, dynamic>?> outboxItem(int id) async {
    final d = await db;
    final rows = await d.query('outbox', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  Future<void> setOutboxStatus(int id, String status, {String? error, bool bumpAttempt = false}) async {
    final d = await db;
    final values = <String, dynamic>{'status': status, 'last_error': error};
    if (bumpAttempt) {
      final rows = await d.query('outbox', columns: ['attempts'], where: 'id=?', whereArgs: [id]);
      if (rows.isNotEmpty) values['attempts'] = (rows.first['attempts'] as int) + 1;
    }
    await d.update('outbox', values, where: 'id=?', whereArgs: [id]);
  }

  Future<void> deleteOutbox(int id) async {
    final d = await db;
    await d.delete('outbox', where: 'id=?', whereArgs: [id]);
  }

  Future<void> clearSent() async {
    final d = await db;
    await d.delete('outbox', where: "status='sent'");
  }

  // ---- Inbox ----
  Future<int> addInbox({required String kind, String? payload, String? filePath, String? fileName, int fileSize = 0, String? fromName}) async {
    final d = await db;
    return d.insert('inbox', {
      'kind': kind,
      'payload': payload,
      'file_path': filePath,
      'file_name': fileName,
      'file_size': fileSize,
      'from_name': fromName,
      'received_at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<List<Map<String, dynamic>>> inboxAll() async {
    final d = await db;
    return d.query('inbox', orderBy: 'received_at DESC', limit: 200);
  }

  Future<void> deleteInbox(int id) async {
    final d = await db;
    await d.delete('inbox', where: 'id=?', whereArgs: [id]);
  }

  // ---- Activity log ----
  Future<void> log(String message) async {
    final d = await db;
    await d.insert('activity', {'message': message, 'at': DateTime.now().millisecondsSinceEpoch});
    await d.delete('activity', where: 'id NOT IN (SELECT id FROM activity ORDER BY at DESC LIMIT 60)');
  }

  Future<List<Map<String, dynamic>>> activityAll() async {
    final d = await db;
    return d.query('activity', orderBy: 'at DESC', limit: 60);
  }
}
