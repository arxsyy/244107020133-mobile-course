import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/network/api_errors.dart';
import '../../../../messaging/push_service.dart';
import '../../../../routes.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../providers/push_provider.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  bool _subscribed = true;

  Future<void> _toggleTopic(bool value) async {
    try {
      value ? await subscribeTopic() : await unsubscribeTopic();
      setState(() => _subscribed = value);
    } catch (e) {
      _snack('Gagal ubah langganan: ${friendlyErrorMessage(e)}');
    }
  }

  void _snack(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final push = ref.watch(pushSetupProvider);
    final ready = push.value == PushStatus.ready;

    // ✅ State API dikelola oleh CheckApiNotifier — build() bebas dari logika bisnis.
    final apiCheck = ref.watch(checkApiProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Pengumuman Kampus'),
        actions: [
          IconButton(
            tooltip: 'Keluar',
            icon: const Icon(Icons.logout),
            onPressed: () => ref.read(authStateProvider.notifier).logout(),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final id in ['1', '2', '3'])
            Card(
              child: ListTile(
                leading: const Icon(Icons.campaign_outlined),
                title: Text('Pengumuman #$id'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push(Routes.announcementOf(id)),
              ),
            ),
          const SizedBox(height: 16),
          Text('Debug', style: Theme.of(context).textTheme.titleMedium),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Status FCM: ${push.when(
                    data: (s) => switch (s) {
                      PushStatus.ready => 'siap',
                      PushStatus.permissionDenied => 'izin notifikasi ditolak',
                      PushStatus.firebaseNotConfigured =>
                        'Firebase belum dikonfigurasi',
                    },
                    loading: () => 'menyiapkan...',
                    error: (e, _) => 'gagal: ${friendlyErrorMessage(e)}',
                  )}'),
                  const SizedBox(height: 4),
                  // Token ditampilkan terpotong: jangan pernah tampil penuh.
                  ValueListenableBuilder<String?>(
                    valueListenable: latestFcmToken,
                    builder: (_, token, _) =>
                        Text('FCM token: ${maskToken(token)}'),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Topik $topicPengumuman'),
                    value: _subscribed,
                    onChanged: ready ? _toggleTopic : null,
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: () => ref.invalidate(pushSetupProvider),
                        child: const Text('Ulangi setup FCM'),
                      ),
                      // ✅ Widget cukup trigger notifier — tidak ada Dio di sini.
                      OutlinedButton(
                        onPressed: apiCheck.isLoading
                            ? null
                            : () =>
                                ref.read(checkApiProvider.notifier).check(),
                        child: const Text('Tes API (401/offline)'),
                      ),
                    ],
                  ),
                  if (!apiCheck.isLoading && checkApiMessage(apiCheck).isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text('API: ${checkApiMessage(apiCheck)}'),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

