import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../core/models.dart';
import '../../core/repository.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../../widgets/digos_vector_map.dart';
import '../../widgets/layout.dart';
import '../../widgets/map_location_picker.dart';
import '../../widgets/map_places.dart';

/// The public map lists only published locations. Proposals stay here until
/// the chapter administrator has reviewed the label and location together.
class FacilityManagementPage extends StatefulWidget {
  const FacilityManagementPage({
    super.key,
    required this.user,
    required this.onOpenMap,
  });
  final AppUser user;
  final ValueChanged<DigosFacilityPin> onOpenMap;

  @override
  State<FacilityManagementPage> createState() => _FacilityManagementPageState();
}

class _FacilityManagementPageState extends State<FacilityManagementPage> {
  final repo = TabangRepository.instance;
  AppUser get user => widget.user;
  @override
  void initState() {
    super.initState();
    repo.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    repo.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _review(BuildContext context, FacilityRequest item) async {
    final decision = await showDialog<bool>(
      context: context,
      builder: (_) => MapLocationPicker(
        initial: DigosVectorMap.toMapFrame(LatLng(item.lat, item.lng)),
        review: item,
        canReview: user.role.canManageStaff,
      ),
    );
    if (!context.mounted || decision == null) return;
    final success = TabangRepository.instance.reviewFacility(
      item.id,
      actorId: user.id,
      approve: decision,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      TabangSnackBar(
        content: Text(
          !success
              ? 'This request is no longer available.'
              : decision
              ? 'Facility approved for both maps.'
              : 'Facility request rejected.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pad = context.pagePadding;
    final pending = repo.pendingFacilities;
    final pins = publishedFacilityPins();
    return ListView(
      padding: pad,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: TabangSpace.sm,
          runSpacing: TabangSpace.sm,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Facilities',
                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    color: context.textColor,
                  ),
                ),
                const SizedBox(width: TabangSpace.sm),
                const HelpTip(
                  title: 'Facilities',
                  message: 'Staff can suggest a hospital or clinic in Digos City. An administrator checks the name and pin before it appears on both maps.\n\nOnly use sample locations. Do not include names of people or contact details.',
                ),
              ],
            ),
            if (user.role.isAdminSide)
              FilledButton.icon(
                key: const ValueKey('requestFacility'),
                onPressed: () async {
                  final submitted = await showDialog<bool>(
                    context: context,
                    builder: (_) => _FacilityForm(user: user),
                  );
                  if (context.mounted && submitted == true) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const TabangSnackBar(
                        content: Text(
                          'Pin requested. An administrator can now review it.',
                        ),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.add_location_alt_outlined, size: 18),
                label: const Text('Request pin'),
              ),
          ],
        ),
        const SizedBox(height: TabangSpace.lg),
        if (pending.isNotEmpty) ...[
          SectionLabel('Awaiting approval (${pending.length})'),
          for (final item in pending)
            Padding(
              padding: const EdgeInsets.only(bottom: TabangSpace.sm),
              child: SurfaceCard(
                key: ValueKey('pendingFacility-${item.id}'),
                padding: const EdgeInsets.all(TabangSpace.md),
                onTap: () => _review(context, item),
                child: Row(
                  children: [
                    Icon(Icons.location_on_outlined, color: context.textMuted),
                    const SizedBox(width: TabangSpace.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            item.note,
                            style: TextStyle(
                              fontSize: 13,
                              color: context.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: TabangSpace.sm),
                    TextButton(
                      onPressed: () => _review(context, item),
                      child: Text(
                        user.role.canManageStaff ? 'Review' : 'View pin',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: TabangSpace.sm),
        ],
        SectionLabel('On the map (${pins.length})'),
        for (final pin in pins)
          Padding(
            padding: const EdgeInsets.only(bottom: TabangSpace.sm),
            child: FacilityMapCard(
              pin: pin,
              selected: false,
              onTap: () => widget.onOpenMap(pin),
            ),
          ),
      ],
    );
  }
}

class _FacilityForm extends StatefulWidget {
  const _FacilityForm({required this.user});
  final AppUser user;
  @override
  State<_FacilityForm> createState() => _FacilityFormState();
}

class _FacilityFormState extends State<_FacilityForm> {
  final _key = GlobalKey<FormState>();
  String _kind = 'hospital', _name = '', _note = '';
  MapLocation? _location;
  String? _error;

  Future<void> _pick() async {
    FocusScope.of(context).unfocus();
    final result = await showDialog<MapLocation>(
      context: context,
      builder: (_) =>
          MapLocationPicker(initial: _location?.point, facility: true),
    );
    if (mounted && result != null) {
      setState(() {
        _location = result;
        _error = null;
      });
    }
  }

  void _send() {
    if (!_key.currentState!.validate()) return;
    if (_location == null) {
      setState(() => _error = 'Choose a location inside Digos City.');
      return;
    }
    final point = DigosVectorMap.fromMapFrame(_location!.point);
    final ok = TabangRepository.instance.requestFacility(
      actorId: widget.user.id,
      name: _name.trim(),
      note: _note.trim(),
      kind: _kind,
      lat: point.latitude,
      lng: point.longitude,
    );
    if (ok) {
      Navigator.pop(context, true);
      return;
    }
    setState(
      () => _error = 'Check for a duplicate facility, an invalid location or personal contact details.',
    );
  }

  @override
  Widget build(BuildContext context) => TabangDialog(
    title: 'Request facility pin',
    icon: Icons.add_location_alt_outlined,
    subtitle: 'Use a sample location. Approved details appear on both maps.',
    actions: TabangDialogActions(
      leading: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
      trailing: [
        FilledButton(
          key: const ValueKey('submitFacility'),
          onPressed: _send,
          child: const Text('Send request'),
        ),
      ],
    ),
    child: Form(
      key: _key,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'hospital', label: Text('Hospital')),
              ButtonSegment(value: 'clinic', label: Text('Clinic')),
            ],
            selected: {_kind},
            onSelectionChanged: (v) => setState(() => _kind = v.first),
          ),
          const SizedBox(height: TabangSpace.lg),
          TextFormField(
            key: const ValueKey('facilityName'),
            maxLength: 80,
            decoration: const InputDecoration(labelText: 'Facility name'),
            onChanged: (v) => _name = v,
            validator: (v) =>
                (v ?? '').trim().length < 3 ? 'Enter the facility name.' : null,
          ),
          const SizedBox(height: TabangSpace.sm),
          TextFormField(
            key: const ValueKey('facilityNote'),
            maxLength: 140,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Address or landmark',
              helperText: 'No personal names or contact details.',
              helperMaxLines: 2,
            ),
            onChanged: (v) => _note = v,
            validator: (v) => (v ?? '').trim().length < 3
                ? 'Enter an address or landmark.'
                : null,
          ),
          const SizedBox(height: TabangSpace.md),
          OutlinedButton.icon(
            key: const ValueKey('pickFacilityLocation'),
            onPressed: _pick,
            icon: const Icon(Icons.place_outlined),
            label: Text(
              _location == null
                  ? 'Choose on map'
                  : 'Change pin · ${_location!.barangay}',
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: TabangSpace.sm),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
  );
}
