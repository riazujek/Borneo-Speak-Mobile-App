import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

const Color _accent = Color(0xFFC06C50);

/// Saved words, kept on the phone in their own small database so they survive
/// closing the app. (Clearing the app's storage in Android settings or
/// uninstalling the app still removes them, like any app's data.)
class BookmarkManager {
  /// In-memory copy used by the screens. Filled by [load].
  static final List<Map<String, String>> savedWords = [];

  static Database? _db;

  static Future<Database> _open() async {
    if (_db != null) return _db!;
    final path = p.join(await getDatabasesPath(), 'bookmarks.db');
    _db = await openDatabase(
      path,
      version: 1,
      onCreate: (db, v) => db.execute(
        'CREATE TABLE saved (id INTEGER PRIMARY KEY AUTOINCREMENT, '
        'iban TEXT UNIQUE NOT NULL, english TEXT NOT NULL)',
      ),
    );
    return _db!;
  }

  /// Call once at start-up, before runApp.
  static Future<void> load() async {
    try {
      final db = await _open();
      final rows = await db.query('saved', orderBy: 'id DESC');
      savedWords
        ..clear()
        ..addAll(
          rows.map(
            (r) => {
              'iban': (r['iban'] ?? '').toString(),
              'english': (r['english'] ?? '').toString(),
            },
          ),
        );
    } catch (_) {
      // If storage fails the app still works; words just won't persist.
    }
  }

  /// Returns true if added, false if it was already saved.
  static Future<bool> add(String iban, String english) async {
    if (savedWords.any((w) => w['iban'] == iban)) return false;
    savedWords.insert(0, {'iban': iban, 'english': english});
    try {
      final db = await _open();
      await db.insert('saved', {
        'iban': iban,
        'english': english,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    } catch (_) {}
    return true;
  }

  static Future<void> remove(String iban) async {
    savedWords.removeWhere((w) => w['iban'] == iban);
    try {
      final db = await _open();
      await db.delete('saved', where: 'iban = ?', whereArgs: [iban]);
    } catch (_) {}
  }
}

// ==========================================
// SCREEN 4: SAVED DICTIONARY
// ==========================================
class SavedDictionaryScreen extends StatefulWidget {
  const SavedDictionaryScreen({Key? key}) : super(key: key);

  @override
  State<SavedDictionaryScreen> createState() => _SavedDictionaryScreenState();
}

class _SavedDictionaryScreenState extends State<SavedDictionaryScreen> {
  final Set<String> _expanded = {};

  @override
  Widget build(BuildContext context) {
    final words = BookmarkManager.savedWords;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.grey),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'S A V E D  D I C T I O N A R Y',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            letterSpacing: 2,
            color: Colors.grey,
          ),
        ),
        centerTitle: true,
      ),
      body: words.isEmpty
          ? const Center(
              child: Text(
                'No words saved yet.',
                style: TextStyle(color: Colors.grey, fontSize: 16),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              itemCount: words.length,
              separatorBuilder: (context, index) =>
                  const Divider(color: Colors.white24, height: 28),
              itemBuilder: (context, index) {
                final w = words[index];
                final iban = w['iban'] ?? '';
                final english = w['english'] ?? '';
                final open = _expanded.contains(iban);
                final long = english.length > 60;
                return InkWell(
                  onTap: long
                      ? () => setState(() {
                          if (open) {
                            _expanded.remove(iban);
                          } else {
                            _expanded.add(iban);
                          }
                        })
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                iban,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                english,
                                maxLines: open ? null : 2,
                                overflow: open
                                    ? TextOverflow.visible
                                    : TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 16,
                                  height: 1.3,
                                  color: _accent,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              if (long)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    open ? 'Show less' : 'Tap to read more',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Remove',
                          icon: const Icon(
                            Icons.delete_outline,
                            color: Colors.grey,
                          ),
                          onPressed: () async {
                            await BookmarkManager.remove(iban);
                            if (mounted) setState(() {});
                          },
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
