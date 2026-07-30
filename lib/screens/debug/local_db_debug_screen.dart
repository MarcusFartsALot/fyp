// lib/screens/debug/local_db_debug_screen.dart
//
// Dev-only screen: dumps every row currently in the local `folders` table,
// with no user_id or deleted_at filtering, so you can see exactly what's on
// disk — including any orphaned rows tagged with a stale/incorrect user_id.
//
// This is a temporary debugging tool, not a shipped feature. Reach it via
// the debug-only icon added to Home's AppBar (kDebugMode only), or just
// Navigator.push it directly from anywhere while testing.

import 'package:flutter/material.dart';
import '../../data/folder_model.dart';
import '../../local/local_database.dart';

class LocalDbDebugScreen extends StatefulWidget {
  const LocalDbDebugScreen({super.key});

  @override
  State<LocalDbDebugScreen> createState() => _LocalDbDebugScreenState();
}

class _LocalDbDebugScreenState extends State<LocalDbDebugScreen> {
  late Future<List<Folder>> _future;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() {
    setState(() {
      _future = LocalDatabase.instance.getAllFoldersDebug();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Local DB — folders (raw)'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _refresh),
        ],
      ),
      body: FutureBuilder<List<Folder>>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final folders = snapshot.data!;
          if (folders.isEmpty) {
            return const Center(child: Text('No rows in local folders table.'));
          }
          return ListView.separated(
            itemCount: folders.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final f = folders[i];
              return ListTile(
                leading: CircleAvatar(
                  backgroundColor: f.displayColor.withOpacity(0.15),
                  child: Icon(f.displayIcon, color: f.displayColor, size: 18),
                ),
                title: Text(f.folderName),
                subtitle: Text(
                  'id: ${f.id}\n'
                      'user_id: ${f.userId}\n'
                      'sync_status: ${f.syncStatus.value}\n'
                      'deleted_at: ${f.deletedAt ?? "-"}\n'
                      'updated_at: ${f.updatedAt}',
                  style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                ),
                isThreeLine: true,
              );
            },
          );
        },
      ),
    );
  }
}