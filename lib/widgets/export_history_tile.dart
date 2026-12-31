import 'package:flutter/material.dart';

import '../core/models.dart';
import '../theme.dart';
import 'common.dart';

/// The caller supplies a preview only for sources it can reopen.
class ExportHistoryTile extends StatelessWidget {
  const ExportHistoryTile({
    super.key,
    required this.record,
    this.onTap,
    this.personal = false,
  });

  final RegisterExportRecord record;
  final VoidCallback? onTap;
  final bool personal;

  @override
  Widget build(BuildContext context) {
    final (IconData icon, Tone tone) = switch (record.format) {
      RegisterExportFormat.pdf => (Icons.picture_as_pdf_outlined, Tone.danger),
      RegisterExportFormat.excel => (Icons.table_chart_outlined, Tone.success),
      RegisterExportFormat.csv => (Icons.description_outlined, Tone.info),
    };
    final fg = switch (tone) {
      Tone.danger =>
        context.isDark ? TabangColors.dangerOnDark : TabangColors.danger,
      Tone.success =>
        context.isDark ? TabangColors.successOnDark : TabangColors.success,
      _ => context.isDark ? TabangColors.infoOnDark : TabangColors.info,
    };
    final bg = switch (tone) {
      Tone.danger => context.dangerBg,
      Tone.success => context.successBg,
      _ => context.infoBg,
    };
    final register = record.source == ExportSource.register;
    final legacy = register && record.rowIds.isEmpty;
    return InkWell(
      key: ValueKey('registerExport-${record.id}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(TabangRadius.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: TabangSpace.sm,
          horizontal: 4,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(TabangRadius.sm),
              ),
              child: Icon(icon, size: 19, color: fg),
            ),
            const SizedBox(width: TabangSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    personal && !record.fileName.startsWith('tabang-')
                        ? record.source.label
                        : record.fileName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: context.textColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    register
                        ? '${record.format.label} · ${record.rowCount} '
                              '${record.rowCount == 1 ? 'row' : 'rows'} · ${record.scope}'
                        : [
                            if (!personal) record.source.label,
                            record.format.label,
                          ].join(' · '),
                    style: TextStyle(fontSize: 12, color: context.textMuted),
                  ),
                  const SizedBox(height: 2),
                  if (record.action != null ||
                      record.format == RegisterExportFormat.pdf)
                    Text(
                      [
                        if (record.action != null) record.action!.label,
                        if (record.format == RegisterExportFormat.pdf)
                          record.layoutLabel,
                      ].join(' · '),
                      style: TextStyle(fontSize: 12, color: context.textMuted),
                    ),
                  Text(
                    personal
                        ? formatDateTime(record.exportedAt)
                        : '${formatDateTime(record.exportedAt)} · ${record.exportedByAlias}',
                    style: TextStyle(fontSize: 11.5, color: context.textMuted),
                  ),
                  if (legacy) ...[
                    const SizedBox(height: 4),
                    const StatusPill(
                      'No row snapshot',
                      dense: true,
                      tone: Tone.neutral,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: TabangSpace.xs),
            if (onTap != null)
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: context.textMuted,
              ),
          ],
        ),
      ),
    );
  }
}
