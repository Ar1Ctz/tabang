import 'dart:convert';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/models.dart';
import '../theme.dart';
import 'common.dart';
import 'photo.dart';

String avatarPath(int index) =>
    'assets/images/avatars/avatar_${index.toString().padLeft(3, '0')}.png';

/// Re-encode only a small square of pixels. The original file name, GPS
/// metadata and full-size image never become part of the account.
Future<String?> pickAvatar(
  BuildContext context,
  AppUser user, {
  String? initial,
}) async {
  final first = user.role.isAdminSide ? 37 : 1;
  var selected = initial ?? user.photoAsset ?? avatarPath(first);
  String? issue;
  var busy = false;
  return showDialog<String>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (context, update) {
        Future<void> upload() async {
          final proceed = await showDialog<bool>(
            context: context,
            builder: (warning) => TabangDialog(
              title: 'Upload your own photo?',
              icon: Icons.photo_camera_front_outlined,
              maxWidth: 420,
              actions: TabangDialogActions(
                leading: [
                  TextButton(
                    onPressed: () => Navigator.pop(warning, false),
                    child: const Text('Cancel'),
                  ),
                ],
                trailing: [
                  FilledButton(
                    onPressed: () => Navigator.pop(warning, true),
                    child: const Text('Proceed anyway'),
                  ),
                ],
              ),
              child: Text(
                'A real photo can identify you. Other members will see it '
                'beside your nickname across the app, so only upload a picture '
                'you are comfortable sharing. A built-in avatar keeps your '
                'identity private.',
                style: TextStyle(
                  fontSize: 15,
                  height: 1.5,
                  color: warning.textMuted,
                ),
              ),
            ),
          );
          if (proceed != true || !context.mounted) return;
          update(() {
            busy = true;
            issue = null;
          });
          try {
            final file = await FilePicker.pickFile(
              type: FileType.custom,
              allowedExtensions: const ['jpg', 'jpeg', 'png'],
            );
            if (file == null) return;
            if ((await file.length() ?? 0) > 5 * 1024 * 1024) {
              throw const FormatException();
            }
            final buffer = await ui.ImmutableBuffer.fromUint8List(
              await file.readAsBytes(),
            );
            final descriptor = await ui.ImageDescriptor.encoded(buffer);
            try {
              if (descriptor.width * descriptor.height > 24000000) {
                throw const FormatException();
              }
              final codec = await descriptor.instantiateCodec(
                targetWidth: descriptor.width <= descriptor.height ? 256 : null,
                targetHeight: descriptor.height < descriptor.width ? 256 : null,
              );
              final image = (await codec.getNextFrame()).image;
              codec.dispose();
              final recorder = ui.PictureRecorder();
              final canvas = Canvas(recorder);
              canvas.drawImage(
                image,
                Offset((256 - image.width) / 2, (256 - image.height) / 2),
                Paint(),
              );
              final picture = recorder.endRecording();
              final square = await picture.toImage(256, 256);
              picture.dispose();
              image.dispose();
              final bytes = await square.toByteData(
                format: ui.ImageByteFormat.png,
              );
              square.dispose();
              if (bytes == null) throw const FormatException();
              selected =
                  'data:image/png;base64,${base64Encode(bytes.buffer.asUint8List())}';
            } finally {
              descriptor.dispose();
              buffer.dispose();
            }
          } catch (_) {
            issue = 'Choose a JPG or PNG up to 5 MB and 24 megapixels.';
          } finally {
            if (context.mounted) update(() => busy = false);
          }
        }

        return TabangDialog(
          title: 'Choose a picture',
          maxWidth: 440,
          actions: TabangDialogActions(
            leading: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Cancel'),
              ),
            ],
            trailing: [
              FilledButton(
                onPressed: busy ? null : () => Navigator.pop(dialog, selected),
                child: Text(initial == null ? 'Update picture' : 'Use picture'),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: TabangColors.crimson.withValues(alpha: 0.35),
                      width: 2,
                    ),
                  ),
                  child: ClipOval(
                    child: TabangPhoto(selected, width: 92, height: 92),
                  ),
                ),
              ),
              const SizedBox(height: TabangSpace.sm),
              Center(
                child: OutlinedButton.icon(
                  onPressed: busy ? null : upload,
                  icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                  label: const Text('Upload photo'),
                ),
              ),
              if (busy) ...[
                const SizedBox(height: TabangSpace.sm),
                const LinearProgressIndicator(),
              ],
              if (issue != null) ...[
                const SizedBox(height: TabangSpace.sm),
                Text(
                  issue!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ],
              const SizedBox(height: TabangSpace.md),
              const Divider(),
              const SizedBox(height: TabangSpace.md),
              Wrap(
                spacing: 4,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: [
                  for (var i = first; i <= (first == 1 ? 36 : 48); i++)
                    Semantics(
                      label: 'Avatar $i',
                      selected: selected == avatarPath(i),
                      button: true,
                      child: InkWell(
                        onTap: busy
                            ? null
                            : () => update(() => selected = avatarPath(i)),
                        borderRadius: BorderRadius.circular(30),
                        child: Container(
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              width: 2.5,
                              color: selected == avatarPath(i)
                                  ? TabangColors.crimson
                                  : Colors.transparent,
                            ),
                          ),
                          child: ClipOval(
                            child: TabangPhoto(
                              avatarPath(i),
                              width: 48,
                              height: 48,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    ),
  );
}
