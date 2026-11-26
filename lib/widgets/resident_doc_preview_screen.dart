import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../services/file_export_helper.dart';
import '../utils/app_theme.dart';
import '../utils/private_doc_web_viewer.dart';
import '../widgets/ios_ui.dart';

/// Просмотр своего загруженного документа (изображения с зумом, PDF — встроенно на Web или экспорт).
class ResidentDocPreviewScreen extends StatefulWidget {
  final String title;
  final String filename;
  final String mimeType;
  final Future<Uint8List> Function() loadBytes;

  const ResidentDocPreviewScreen({
    super.key,
    required this.title,
    required this.filename,
    required this.mimeType,
    required this.loadBytes,
  });

  @override
  State<ResidentDocPreviewScreen> createState() =>
      _ResidentDocPreviewScreenState();
}

class _ResidentDocPreviewScreenState extends State<ResidentDocPreviewScreen> {
  Uint8List? _bytes;
  bool _loading = true;
  String? _error;

  bool get _isPdf => widget.mimeType == 'application/pdf';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.loadBytes();
      if (!mounted) return;
      setState(() {
        _bytes = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _saveOrShare() async {
    final data = _bytes;
    if (data == null) return;
    try {
      await FileExportHelper.exportBytes(
        bytes: data,
        fileName: widget.filename,
        mimeType: widget.mimeType,
        subject: widget.title,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Файл «${widget.filename}» сохранён'),
          backgroundColor: AppTheme.green(context),
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Не удалось сохранить файл: $e'),
          backgroundColor: AppTheme.red(context),
        ));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (_bytes != null) ...[
            IosCircleIconButton(
              icon: Icons.download_rounded,
              tooltip: 'Сохранить файл',
              onPressed: _saveOrShare,
            ),
            const SizedBox(width: 10),
          ],
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? IosEmptyState(
                  icon: Icons.error_outline_rounded,
                  iconColor: AppTheme.red(context),
                  title: 'Не удалось открыть файл',
                  subtitle: _error!,
                  action: FilledButton.icon(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Повторить'),
                  ),
                )
              : _buildBody(),
    );
  }

  Widget _buildBody() {
    final data = _bytes!;
    if (_isPdf) {
      if (kIsWeb) {
        return WebPdfBlobPreview(bytes: data, fileName: widget.filename);
      }
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: IosGlassCard(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                IosSquircleIcon(
                  icon: Icons.picture_as_pdf_rounded,
                  color: AppTheme.red(context),
                  size: 56,
                ),
                const SizedBox(height: 14),
                Text(
                  widget.filename,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'PDF-документ (${(data.length / 1024).toStringAsFixed(0)} КБ)',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface.withAlpha(150),
                  ),
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: _saveOrShare,
                  icon: const Icon(Icons.open_in_new_rounded, size: 18),
                  label: const Text('Открыть / Сохранить PDF'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      color: Colors.black,
      alignment: Alignment.center,
      child: InteractiveViewer(
        minScale: 0.5,
        maxScale: 5.0,
        child: Image.memory(data, fit: BoxFit.contain),
      ),
    );
  }
}
