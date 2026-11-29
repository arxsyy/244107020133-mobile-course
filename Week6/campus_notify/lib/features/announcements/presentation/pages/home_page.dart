import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/network/api_errors.dart';
import '../../../../messaging/push_service.dart';
import '../../../../routes.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../providers/push_provider.dart';

const _announcementIds = ['1', '2', '3'];

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
      body: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: _announcementIds.length + 3,
        itemBuilder: (context, index) {
          if (index < _announcementIds.length) {
            return _AnnouncementTile(id: _announcementIds[index]);
          }
          if (index == _announcementIds.length) {
            return const SizedBox(height: 16);
          }
          if (index == _announcementIds.length + 1) {
            return Text(
              'Debug',
              style: Theme.of(context).textTheme.titleMedium,
            );
          }
          return const _DebugPanel();
        },
      ),
    );
  }
}

class _AnnouncementTile extends StatelessWidget {
  const _AnnouncementTile({required this.id});

  final String id;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.campaign_outlined),
        title: Text('Pengumuman #$id'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.push(Routes.announcementOf(id)),
      ),
    );
  }
}

class _DebugPanel extends ConsumerWidget {
  const _DebugPanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _PushStatusLabel(),
            const SizedBox(height: 4),
            ValueListenableBuilder<String?>(
              valueListenable: latestFcmToken,
              builder: (_, token, _) => Text('FCM token: ${maskToken(token)}'),
            ),
            const _TopicSubscriptionSwitch(),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () => ref.invalidate(pushSetupProvider),
                  child: const Text('Ulangi setup FCM'),
                ),
                const _ApiCheckButton(),
              ],
            ),
            const _ApiCheckMessage(),
          ],
        ),
      ),
    );
  }
}

class _PushStatusLabel extends ConsumerWidget {
  const _PushStatusLabel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(
      pushSetupProvider.select(
        (push) => push.when(
          data: (value) => switch (value) {
            PushStatus.ready => 'siap',
            PushStatus.permissionDenied => 'izin notifikasi ditolak',
            PushStatus.firebaseNotConfigured => 'Firebase belum dikonfigurasi',
          },
          loading: () => 'menyiapkan...',
          error: (error, _) => 'gagal: ${friendlyErrorMessage(error)}',
        ),
      ),
    );

    return Text('Status FCM: $status');
  }
}

class _TopicSubscriptionSwitch extends ConsumerStatefulWidget {
  const _TopicSubscriptionSwitch();

  @override
  ConsumerState<_TopicSubscriptionSwitch> createState() =>
      _TopicSubscriptionSwitchState();
}

class _TopicSubscriptionSwitchState
    extends ConsumerState<_TopicSubscriptionSwitch> {
  bool _subscribed = true;

  Future<void> _toggleTopic(bool value) async {
    try {
      if (value) {
        await subscribeTopic();
      } else {
        await unsubscribeTopic();
      }
      if (mounted) setState(() => _subscribed = value);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Gagal ubah langganan: ${friendlyErrorMessage(error)}',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = ref.watch(
      pushSetupProvider.select((push) => push.value == PushStatus.ready),
    );

    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('Topik $topicPengumuman'),
      value: _subscribed,
      onChanged: ready ? _toggleTopic : null,
    );
  }
}

class _ApiCheckButton extends ConsumerWidget {
  const _ApiCheckButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isLoading = ref.watch(
      checkApiProvider.select((state) => state.isLoading),
    );
    return OutlinedButton(
      onPressed: isLoading
          ? null
          : () => ref.read(checkApiProvider.notifier).check(),
      child: const Text('Tes API (401/offline)'),
    );
  }
}

class _ApiCheckMessage extends ConsumerWidget {
  const _ApiCheckMessage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final message = ref.watch(
      checkApiProvider.select(
        (state) => state.isLoading ? null : checkApiMessage(state),
      ),
    );

    if (message == null || message.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text('API: $message'),
    );
  }
}
