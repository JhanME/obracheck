import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../data/models/work.dart';
import '../shared/widgets.dart';
import '../shared/works_map.dart';
import '../work_detail/work_detail_view.dart';
import 'explore_viewmodel.dart';

class ExploreView extends StatefulWidget {
  const ExploreView({super.key});

  @override
  State<ExploreView> createState() => _ExploreViewState();
}

class _ExploreViewState extends State<ExploreView> {
  final _map = MapController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<ExploreViewModel>().init());
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ExploreViewModel>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Obras cerca de ti'),
        actions: [
          IconButton(
            tooltip: vm.showMap ? 'Ver lista' : 'Ver mapa',
            icon: Icon(vm.showMap ? Icons.list : Icons.map),
            onPressed: vm.toggleView,
          ),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: SearchBar(
            hintText: 'Buscar por nombre, CUI o entidad',
            leading: const Icon(Icons.search),
            onChanged: vm.setQuery,
            trailing: [
              IconButton(
                tooltip: 'Filtros',
                icon: Badge(
                  isLabelVisible: vm.hasFilters,
                  child: const Icon(Icons.tune),
                ),
                onPressed: () => _showFilters(context),
              ),
            ],
          ),
        ),
        if (vm.locationMessage != null)
          NoticeBanner('${vm.locationMessage!} Te mostramos las obras de Lima.', icon: Icons.location_off),
        if (vm.farFromWorks)
          const NoticeBanner('No hay obras registradas cerca de tu ubicación. Te mostramos Lima.',
              icon: Icons.travel_explore),
        Expanded(child: _body(context, vm)),
      ]),
    );
  }

  Widget _body(BuildContext context, ExploreViewModel vm) {
    if (vm.loading) return const LoadingView(message: 'Cargando obras…');
    if (vm.error != null) return ErrorView(message: vm.error!, onRetry: vm.load);
    if (vm.filtered.isEmpty) {
      return EmptyView(
        icon: Icons.search_off,
        message: 'No encontramos obras con esos criterios.',
        action: vm.hasFilters
            ? TextButton(onPressed: vm.clearFilters, child: const Text('Quitar filtros'))
            : null,
      );
    }
    if (vm.showMap) {
      final nearby = vm.nearby;
      return Stack(children: [
        WorksMap(
          controller: _map,
          works: vm.mapWorks,
          center: vm.mapCenter,
          zoom: vm.mapZoom,
          userLocation: vm.userLocation,
          circleCenter: vm.userLocation != null && !vm.farFromWorks ? vm.userLocation : null,
          circleRadiusKm: vm.userLocation != null && !vm.farFromWorks ? ExploreViewModel.nearbyRadiusKm : null,
          onWorkTap: (w) => _showPreview(context, w),
        ),
        if (vm.hiddenFromMap > 0)
          Positioned(
            top: 8,
            left: 12,
            child: ActionChip(
              avatar: const Icon(Icons.location_off, size: 18),
              label: Text('${vm.hiddenFromMap} sin ubicación verificada'),
              onPressed: vm.toggleView,
            ),
          ),
        Positioned(
          right: 12,
          bottom: nearby.isEmpty ? 24 : 150,
          child: FloatingActionButton(
            heroTag: 'locate',
            tooltip: 'Cerca de mí',
            onPressed: vm.locating
                ? null
                : () async {
                    final p = await vm.locate();
                    if (p != null) _map.move(p, vm.mapZoom);
                  },
            child: vm.locating
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.my_location),
          ),
        ),
        if (nearby.isNotEmpty)
          Positioned(
            left: 0,
            right: 0,
            bottom: 12,
            height: 128,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: nearby.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (_, i) => _NearbyCard(
                work: nearby[i],
                distance: vm.distanceLabel(nearby[i]),
                onTap: () {
                  _map.move(nearby[i].point!, 16);
                  _showPreview(context, nearby[i]);
                },
              ),
            ),
          ),
      ]);
    }
    return RefreshIndicator(
      onRefresh: vm.load,
      child: ListView.separated(
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: vm.filtered.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (_, i) => WorkTile(
          work: vm.filtered[i],
          trailing: vm.distanceLabel(vm.filtered[i]),
          onTap: () => Navigator.push(context, WorkDetailView.route(vm.filtered[i].id)),
        ),
      ),
    );
  }

  void _showPreview(BuildContext context, Work w) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetCtx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(w.name, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Row(children: [
            StatusChip(w.status),
            const SizedBox(width: 8),
            Expanded(child: Text(w.district ?? Fmt.noData)),
          ]),
          const SizedBox(height: 12),
          InfoRow('Avance físico', Fmt.percent(w.physicalActual)),
          InfoRow('Programado', Fmt.percent(w.physicalPlanned)),
          InfoRow('Fin vigente', Fmt.date(w.endDate)),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () {
                Navigator.pop(sheetCtx);
                Navigator.push(context, WorkDetailView.route(w.id));
              },
              child: const Text('Ver ficha de la obra'),
            ),
          ),
        ]),
      ),
    );
  }

  void _showFilters(BuildContext context) {
    final vm = context.read<ExploreViewModel>();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => ChangeNotifierProvider.value(
        value: vm,
        child: Consumer<ExploreViewModel>(
          builder: (_, vm, _) => SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Estado', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 4, children: [
                  for (final s in WorkStatus.values.where((s) => s != WorkStatus.desconocido))
                    FilterChip(
                      label: Text(s.label),
                      selected: vm.selectedStatuses.contains(s),
                      onSelected: (_) => vm.toggleStatus(s),
                    ),
                ]),
                const SizedBox(height: 16),
                Text('Distrito', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 4, children: [
                  for (final d in vm.districts)
                    FilterChip(
                      label: Text(d),
                      selected: vm.selectedDistricts.contains(d),
                      onSelected: (_) => vm.toggleDistrict(d),
                    ),
                ]),
                const SizedBox(height: 16),
                Row(children: [
                  TextButton(onPressed: vm.clearFilters, child: const Text('Limpiar')),
                  const Spacer(),
                  FilledButton(
                      onPressed: () => Navigator.pop(context), child: const Text('Aplicar')),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class WorkTile extends StatelessWidget {
  const WorkTile({super.key, required this.work, required this.onTap, this.trailing = ''});
  final Work work;
  final VoidCallback onTap;
  final String trailing;

  @override
  Widget build(BuildContext context) => ListTile(
        onTap: onTap,
        leading: Icon(statusIcon(work.status), color: statusColor(work.status)),
        title: Text(work.name, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(
            '${work.district ?? Fmt.noData} · ${work.status.label}'
            '${work.hasValidLocation ? '' : ' · Sin ubicación verificada'}'),
        trailing: trailing.isEmpty ? const Icon(Icons.chevron_right) : Text(trailing),
      );
}

/// Tarjeta del carrusel de obras cercanas.
class _NearbyCard extends StatelessWidget {
  const _NearbyCard({required this.work, required this.distance, required this.onTap});
  final Work work;
  final String distance;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return SizedBox(
      width: 260,
      child: Card(
        elevation: 3,
        margin: EdgeInsets.zero,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(work.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.titleSmall),
              const Spacer(),
              Row(children: [
                StatusChip(work.status),
                const Spacer(),
                Icon(Icons.near_me, size: 16, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 2),
                Text(distance, style: t.labelLarge),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}
