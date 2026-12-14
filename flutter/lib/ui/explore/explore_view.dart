import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../data/models/work.dart';
import '../shared/widgets.dart';
import '../shared/works_map.dart';
import '../work_detail/work_detail_view.dart';
import 'explore_viewmodel.dart';

const approxLocationText =
    'Ubicación aproximada: el punto corresponde a la inversión registrada en GeoInvierte (MEF). '
    'Varias obras de una misma inversión pueden compartirlo.';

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
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => context.read<ExploreViewModel>().init(),
    );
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
      body: Column(
        children: [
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
            NoticeBanner(
              '${vm.locationMessage!} Te mostramos las obras de Lima.',
              icon: Icons.location_off,
            ),
          if (vm.farFromWorks)
            const NoticeBanner(
              'No hay obras registradas cerca de tu ubicación. Te mostramos Lima.',
              icon: Icons.travel_explore,
            ),
          Expanded(child: _body(context, vm)),
        ],
      ),
    );
  }

  Widget _body(BuildContext context, ExploreViewModel vm) {
    if (vm.loading) {
      return const LoadingView(message: 'Buscando obras cerca de ti…');
    }
    if (vm.showMap) return _mapBody(context, vm);
    return _listBody(context, vm);
  }

  // ------------------------------------------------------------------ mapa

  Widget _mapBody(BuildContext context, ExploreViewModel vm) {
    final nearby = vm.nearby;
    final showCircle = vm.userLocation != null && !vm.farFromWorks;
    return Stack(
      children: [
        WorksMap(
          controller: _map,
          works: vm.mapWorks,
          center: vm.mapCenter,
          zoom: vm.mapZoom,
          userLocation: vm.userLocation,
          circleCenter: showCircle ? vm.userLocation : null,
          circleRadiusKm: showCircle ? ExploreViewModel.nearbyRadiusKm : null,
          onWorkTap: (w) => _showPreview(context, w),
          onGroupTap: (ws) => _showGroup(context, ws),
          onViewportChanged: vm.onViewportChanged,
        ),
        Positioned(
          top: 8,
          left: 12,
          right: 12,
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (vm.mapLoading)
                const Chip(
                  avatar: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  label: Text('Cargando…'),
                ),
              if (vm.truncated)
                const Chip(
                  avatar: Icon(Icons.zoom_in, size: 18),
                  label: Text(
                    'Hay muchas obras aquí: acércate para verlas todas',
                  ),
                ),
              if (vm.anyApproximate)
                _MapNotice(
                  icon: Icons.info_outline,
                  text: 'Ubicaciones aproximadas',
                  onTap: () => _showApproxInfo(context),
                ),
              if (vm.hiddenFromMap > 0)
                _MapNotice(
                  icon: Icons.location_off,
                  text:
                      '${vm.hiddenFromMap} obras sin ubicación verificada; búscalas por nombre',
                  onTap: vm.toggleView,
                ),
              if (vm.mapError != null)
                ActionChip(
                  avatar: const Icon(Icons.refresh, size: 18),
                  label: Text(vm.mapError!),
                  onPressed: vm.loadMap,
                ),
            ],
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
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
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
      ],
    );
  }

  // ------------------------------------------------------------------ lista

  Widget _listBody(BuildContext context, ExploreViewModel vm) {
    if (vm.listItems.isEmpty && vm.listLoading) {
      return const LoadingView(message: 'Cargando obras…');
    }
    if (vm.listItems.isEmpty && vm.error != null) {
      return ErrorView(message: vm.error!, onRetry: vm.loadList);
    }
    if (vm.listItems.isEmpty) {
      return EmptyView(
        icon: Icons.search_off,
        message: 'No encontramos obras con esos criterios.',
        action: vm.hasFilters
            ? TextButton(
                onPressed: vm.clearFilters,
                child: const Text('Quitar filtros'),
              )
            : null,
      );
    }
    return RefreshIndicator(
      onRefresh: vm.loadList,
      child: ListView.separated(
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: vm.listItems.length + 2,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (_, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text(
                '${vm.listTotal ?? vm.listItems.length} obra(s)'
                '${vm.userLocation != null ? ' · ordenadas por cercanía' : ''}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            );
          }
          if (i == vm.listItems.length + 1) {
            if (!vm.hasMore) return const SizedBox(height: 8);
            return Padding(
              padding: const EdgeInsets.all(12),
              child: Center(
                child: vm.listLoading
                    ? const CircularProgressIndicator()
                    : OutlinedButton(
                        onPressed: () => vm.loadList(more: true),
                        child: const Text('Cargar más'),
                      ),
              ),
            );
          }
          final w = vm.listItems[i - 1];
          return WorkTile(
            work: w,
            trailing: vm.distanceLabel(w),
            onTap: () => Navigator.push(context, WorkDetailView.route(w.id)),
          );
        },
      ),
    );
  }

  // ------------------------------------------------------------------ hojas

  void _showApproxInfo(BuildContext context) => showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      icon: const Icon(Icons.info_outline),
      title: const Text('Ubicación aproximada'),
      content: const Text(approxLocationText),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('Entendido'),
        ),
      ],
    ),
  );

  void _showGroup(BuildContext context, List<Work> works) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetCtx) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.6,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text(
                '${works.length} obras en este punto',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            if (works.any((w) => w.isApproximate))
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  'Comparten la ubicación aproximada de su inversión.',
                ),
              ),
            Expanded(
              child: ListView.separated(
                itemCount: works.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, i) => WorkTile(
                  work: works[i],
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    Navigator.push(context, WorkDetailView.route(works[i].id));
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showPreview(BuildContext context, Work w) {
    // Los puntos del mapa traen pocos campos (id, nombre, estado, coordenadas):
    // solo se muestran las filas con dato; el detalle completo está en la ficha.
    final rows = <Widget>[
      if (w.physicalActual != null)
        InfoRow('Avance físico', Fmt.percent(w.physicalActual)),
      if (w.physicalPlanned != null)
        InfoRow('Programado', Fmt.percent(w.physicalPlanned)),
      if (w.endDate != null) InfoRow('Fin vigente', Fmt.date(w.endDate)),
    ];
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.7,
      ),
      builder: (sheetCtx) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      w.name,
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        StatusChip(w.status),
                        if (w.district != null) Text(w.district!),
                      ],
                    ),
                    if (w.isApproximate) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(
                            Icons.info_outline,
                            size: 16,
                            color: Theme.of(context).colorScheme.outline,
                          ),
                          const SizedBox(width: 6),
                          const Expanded(
                            child: Text(
                              'Ubicación aproximada (punto de la inversión)',
                              style: TextStyle(fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (rows.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      ...rows,
                    ],
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: FilledButton(
                onPressed: () {
                  Navigator.pop(sheetCtx);
                  Navigator.push(context, WorkDetailView.route(w.id));
                },
                child: const Text('Ver ficha de la obra'),
              ),
            ),
          ],
        ),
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
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.8,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Estado',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final s in WorkStatus.values.where(
                          (s) => s != WorkStatus.desconocido,
                        ))
                          FilterChip(
                            label: Text(s.label),
                            selected: vm.selectedStatuses.contains(s),
                            onSelected: (_) => vm.toggleStatus(s),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Distrito',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final d in vm.districts)
                          FilterChip(
                            label: Text(
                              d.worksCount == null
                                  ? d.name
                                  : '${d.name} (${d.worksCount})',
                            ),
                            selected: vm.selectedDistricts.contains(d.name),
                            onSelected: (_) => vm.toggleDistrict(d.name),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        TextButton(
                          onPressed: vm.clearFilters,
                          child: const Text('Limpiar'),
                        ),
                        const Spacer(),
                        FilledButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Aplicar'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class WorkTile extends StatelessWidget {
  const WorkTile({
    super.key,
    required this.work,
    required this.onTap,
    this.trailing = '',
  });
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
      '${work.hasValidLocation ? '' : ' · Sin ubicación verificada'}',
    ),
    trailing: trailing.isEmpty
        ? const Icon(Icons.chevron_right)
        : Text(trailing),
  );
}

/// Tarjeta del carrusel de obras cercanas.
class _NearbyCard extends StatelessWidget {
  const _NearbyCard({
    required this.work,
    required this.distance,
    required this.onTap,
  });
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  work.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: t.titleSmall,
                ),
                const Spacer(),
                Row(
                  children: [
                    StatusChip(work.status),
                    const Spacer(),
                    Icon(
                      Icons.near_me,
                      size: 16,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 2),
                    Text(
                      work.isApproximate ? '≈ $distance' : distance,
                      style: t.labelLarge,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Aviso sobre el mapa: como un chip, pero el texto puede ocupar dos líneas.
class _MapNotice extends StatelessWidget {
  const _MapNotice({required this.icon, required this.text, this.onTap});
  final IconData icon;
  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      shape: StadiumBorder(side: BorderSide(color: scheme.outlineVariant)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18),
              const SizedBox(width: 8),
              Flexible(
                child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
