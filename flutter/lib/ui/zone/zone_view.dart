import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:provider/provider.dart';

import '../../config/app_config.dart';
import '../../core/catalogs.dart';
import '../../data/models/subscription.dart';
import '../shared/widgets.dart';
import '../shared/works_map.dart';
import 'zone_viewmodel.dart';

class ZoneView extends StatefulWidget {
  const ZoneView({super.key});

  @override
  State<ZoneView> createState() => _ZoneViewState();
}

class _ZoneViewState extends State<ZoneView> {
  final _map = MapController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<ZoneViewModel>().load());
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ZoneViewModel>();
    final s = vm.draft;
    return Scaffold(
      appBar: AppBar(title: const Text('Mi zona de vigilancia')),
      body: vm.loading
          ? const LoadingView()
          : vm.error != null
              ? ErrorView(message: vm.error!, onRetry: vm.load)
              : ListView(padding: const EdgeInsets.only(bottom: 100), children: [
                  SwitchListTile(
                    title: const Text('Recibir alertas'),
                    subtitle: const Text('Desactívalo para pausar todas las alertas.'),
                    value: s.enabled,
                    onChanged: vm.setEnabled,
                  ),
                  // --- Radio
                  SectionCard(title: 'Zona por radio', icon: Icons.radar, children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Vigilar alrededor de un punto'),
                      value: s.radiusEnabled,
                      onChanged: vm.setRadiusEnabled,
                    ),
                    Text('Toca el mapa para elegir el centro. No hacemos seguimiento continuo de tu ubicación.',
                        style: Theme.of(context).textTheme.bodySmall),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 260,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: WorksMap(
                          controller: _map,
                          works: vm.mapWorks,
                          center: s.center ?? AppConfig.limaCenter,
                          zoom: 12,
                          circleCenter: s.center,
                          circleRadiusKm: s.radiusEnabled ? s.radiusKm.toDouble() : null,
                          onMapTap: vm.setCenter,
                        ),
                      ),
                    ),
                    if (vm.locationMessage != null) ...[
                      const SizedBox(height: 8),
                      Text(vm.locationMessage!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ],
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      icon: vm.locating
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.my_location),
                      label: const Text('Usar mi ubicación actual'),
                      onPressed: vm.locating
                          ? null
                          : () async {
                              final p = await vm.useMyLocation();
                              if (p != null) _map.move(p, 13);
                            },
                    ),
                    const SizedBox(height: 12),
                    SegmentedButton<int>(
                      segments: [
                        for (final km in AppConfig.zoneRadiiKm)
                          ButtonSegment(value: km, label: Text('$km km')),
                      ],
                      selected: {s.radiusKm},
                      onSelectionChanged: (v) => vm.setRadius(v.first),
                    ),
                    const SizedBox(height: 8),
                    Text(s.center == null
                        ? 'Aún no eliges un centro.'
                        : vm.counting || vm.radiusCount == null
                            ? 'Contando obras…'
                            : '${vm.radiusCount} obra(s) dentro de ${s.radiusKm} km.'),
                  ]),
                  // --- Distritos
                  SectionCard(title: 'Distritos', icon: Icons.location_city, children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Vigilar distritos completos'),
                      subtitle: s.districts.isEmpty ? null : Text('${vm.worksInDistricts} obra(s) en total'),
                      value: s.districtsEnabled,
                      onChanged: vm.setDistrictsEnabled,
                    ),
                    Wrap(spacing: 8, runSpacing: 4, children: [
                      for (final d in vm.districts)
                        FilterChip(
                          label: Text(d.worksCount == null ? d.name : '${d.name} (${d.worksCount})'),
                          selected: s.districts.contains(d.name),
                          onSelected: (_) => vm.toggleDistrict(d.name),
                        ),
                    ]),
                  ]),
                  // --- Seguimiento
                  SectionCard(title: 'Obras que sigues', icon: Icons.bookmark, children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Alertas de obras seguidas (${s.workIds.length})'),
                      subtitle: const Text('Sigue obras desde su ficha.'),
                      value: s.followEnabled,
                      onChanged: vm.setFollowEnabled,
                    ),
                  ]),
                  // --- Categorías
                  SectionCard(title: 'Tipos de alerta', icon: Icons.notifications_active_outlined, children: [
                    Row(children: [
                      TextButton(onPressed: () => vm.setAllCategories(true), child: const Text('Todas')),
                      TextButton(onPressed: () => vm.setAllCategories(false), child: const Text('Ninguna')),
                    ]),
                    Wrap(spacing: 8, runSpacing: 4, children: [
                      for (final c in AlertCategory.values)
                        FilterChip(
                          avatar: Icon(c.icon, size: 18),
                          label: Text(c.label),
                          selected: s.categories.contains(c),
                          onSelected: (_) => vm.toggleCategory(c),
                        ),
                    ]),
                  ]),
                  // --- Canales y frecuencia
                  SectionCard(title: 'Cómo y cuándo avisarte', icon: Icons.send_outlined, children: [
                    for (final ch in Channel.values)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(ch.label),
                        value: s.channels.contains(ch),
                        onChanged: (_) => vm.toggleChannel(ch),
                      ),
                    const SizedBox(height: 8),
                    SegmentedButton<Frequency>(
                      showSelectedIcon: false,
                      segments: [
                        for (final f in Frequency.values)
                          ButtonSegment(value: f, label: Text(f.label, textAlign: TextAlign.center)),
                      ],
                      selected: {s.frequency},
                      onSelectionChanged: (v) => vm.setFrequency(v.first),
                    ),
                  ]),
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Recibirás una alerta si el cambio ocurre en una obra que sigues, dentro de tu radio '
                      'o en tus distritos, y además es de un tipo que elegiste. '
                      'Si coincide por varias razones, te llega una sola vez.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ]),
      floatingActionButton: vm.dirty
          ? FloatingActionButton.extended(
              icon: vm.saving
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save),
              label: const Text('Guardar'),
              onPressed: vm.saving
                  ? null
                  : () async {
                      final msg = await vm.save();
                      if (context.mounted) showSnack(context, msg);
                    },
            )
          : null,
    );
  }
}
