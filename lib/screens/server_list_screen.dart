import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_slidable/flutter_slidable.dart';

import '../services/server_manager.dart';
import '../utils/app_theme.dart';
import '../widgets/ios_ui.dart';
import 'add_server_screen.dart';

class ServerListScreen extends ConsumerWidget {
  const ServerListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final serverState = ref.watch(serverStateProvider).value ??
        ref.read(serverManagerProvider).state;
    final servers = serverState.servers;
    final activeId = serverState.activeServer?.id;
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            IosSheetHeader(
              title: 'Выбор сервера',
              subtitle: 'Адрес управляющей организации',
              icon: Icons.dns_rounded,
              iconColor: AppTheme.accent(context),
              onClose: () => Navigator.pop(context),
            ),
            Expanded(
              child: servers.isEmpty
                  ? const IosEmptyState(
                      icon: Icons.dns_outlined,
                      title: 'Нет сохранённых серверов',
                      subtitle:
                          'Добавьте сервер организации для входа в личный кабинет',
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      itemCount: servers.length,
                      itemBuilder: (context, index) {
                        final server = servers[index];
                        final isActive = server.id == activeId;
                        return _ServerTile(
                          server: server,
                          isActive: isActive,
                          onTap: () {
                            ref
                                .read(serverManagerProvider)
                                .selectServer(server.id);
                            Navigator.pop(context);
                          },
                          onDelete: () =>
                              _confirmDelete(context, ref, server),
                          onEdit: () => _openEditServer(context, server),
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton.icon(
                  onPressed: () => _openAddServer(context),
                  icon: const Icon(Icons.add_rounded, size: 22),
                  label: const Text(
                    'Добавить сервер',
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openAddServer(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const AddServerScreen()),
    );
  }

  void _openEditServer(BuildContext context, ServerEntry server) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AddServerScreen(editingServer: server),
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    ServerEntry server,
  ) async {
    final ok = await showIosConfirmDialog(
      context,
      title: 'Удалить сервер?',
      message: '«${server.name}» будет удалён из списка.',
      confirmLabel: 'Удалить',
      isDestructive: true,
      icon: Icons.delete_outline_rounded,
    );
    if (ok) {
      ref.read(serverManagerProvider).deleteServer(server.id);
    }
  }
}

class _ServerTile extends StatelessWidget {
  final ServerEntry server;
  final bool isActive;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final VoidCallback onEdit;

  const _ServerTile({
    required this.server,
    required this.isActive,
    required this.onTap,
    required this.onDelete,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final green = AppTheme.green(context);
    final accent = AppTheme.accent(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppTheme.cardCornerRadius),
        child: Slidable(
          key: ValueKey(server.id),
          endActionPane: ActionPane(
            motion: const BehindMotion(),
            extentRatio: 0.48,
            children: [
              CustomSlidableAction(
                onPressed: (_) => onEdit(),
                backgroundColor: AppTheme.orange(context),
                foregroundColor: Colors.white,
                child: const Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.edit_rounded, size: 20),
                    SizedBox(height: 3),
                    Text('Изменить',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              CustomSlidableAction(
                onPressed: (_) => onDelete(),
                backgroundColor: AppTheme.red(context),
                foregroundColor: Colors.white,
                child: const Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.delete_rounded, size: 20),
                    SizedBox(height: 3),
                    Text('Удалить',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ],
          ),
          child: IosGlassCard(
            tintColor: isActive ? accent : null,
            onTap: onTap,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                IosSquircleIcon(
                  icon: Icons.dns_rounded,
                  color: isActive ? green : accent,
                  size: 38,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        server.name,
                        style: TextStyle(
                          color: cs.onSurface,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        server.displayURL,
                        style: TextStyle(
                          color: cs.onSurface.withAlpha(135),
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                if (isActive)
                  Icon(Icons.check_circle_rounded, color: green, size: 22),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
