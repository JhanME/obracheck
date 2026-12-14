import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../data/models/media.dart';
import '../shared/widgets.dart';
import 'work_media_viewmodel.dart';

/// "En los medios" + redes sociales (aparte, colapsadas y "No verificado").
/// Las menciones son solo referencias: no son hechos ni generan alertas.
class WorkMediaSection extends StatelessWidget {
  const WorkMediaSection({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<WorkMediaViewModel>();
    if (vm.phase == MediaPhase.unavailable) return const SizedBox.shrink();
    return Column(children: [
      SectionCard(title: 'En los medios', icon: Icons.newspaper, children: _news(context, vm)),
      if (vm.showSocial) _SocialCard(vm: vm),
    ]);
  }

  List<Widget> _news(BuildContext context, WorkMediaViewModel vm) {
    final t = Theme.of(context).textTheme;
    switch (vm.phase) {
      case MediaPhase.searching:
        return const [
          Row(children: [
            SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            SizedBox(width: 12),
            Expanded(child: Text('Buscando noticias y reportajes sobre esta obra…')),
          ]),
        ];
      case MediaPhase.failed:
        return [
          Text(vm.message ?? 'La búsqueda en medios no está disponible en este momento.'),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
                onPressed: vm.load, icon: const Icon(Icons.refresh), label: const Text('Reintentar')),
          ),
        ];
      case MediaPhase.unavailable:
        return const [];
      case MediaPhase.done:
        final m = vm.media!;
        return [
          if (vm.news.isEmpty)
            const Text('No encontramos notas de prensa ni reportajes sobre esta obra.')
          else ...[
            for (final n in vm.featuredNews) _FeaturedNewsCard(mention: n),
            if (vm.moreNews.isNotEmpty) ...[
              if (vm.showAllNews)
                for (final n in vm.moreNews) _CompactNewsTile(mention: n),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('news_more'),
                  onPressed: vm.toggleMoreNews,
                  icon: Icon(vm.showAllNews ? Icons.expand_less : Icons.expand_more),
                  label: Text(vm.showAllNews ? 'Ver menos' : 'Ver más (${vm.moreNews.length})'),
                ),
              ),
            ],
          ],
          const SizedBox(height: 8),
          if (m.aiChecked)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('Gemma revisó que estos titulares se refieran a esta obra.', style: t.bodySmall),
            ),
          if (m.newsDisclaimer != null) Text(m.newsDisclaimer!, style: t.bodySmall),
          if (m.searchedAt != null)
            Text('Búsqueda: ${Fmt.instant(m.searchedAt)}', style: t.bodySmall),
        ];
    }
  }
}

/// Noticia destacada: portada 16:9 arriba, medio · fecha relativa, título (3 líneas).
class _FeaturedNewsCard extends StatelessWidget {
  const _FeaturedNewsCard({required this.mention});
  final MediaMention mention;

  @override
  Widget build(BuildContext context) {
    final n = mention;
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        child: InkWell(
          onTap: n.url == null ? null : () => openUrl(n.url!),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AspectRatio(aspectRatio: 16 / 9, child: NewsCover(mention: n)),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text('${n.sourceLabel} · ${Fmt.relative(n.publishedAt)}', style: t.bodySmall),
                  if (n.sourceType == MediaSourceType.oficial) const _Tag('Fuente oficial'),
                  if (!n.highRelevance) const _Tag('Posible relación'),
                ]),
                const SizedBox(height: 4),
                Text(n.title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Portada de una noticia. Si no hay imagen, no carga o es http en iOS:
/// bloque de color con el nombre del medio (nunca rompe el layout).
class NewsCover extends StatelessWidget {
  const NewsCover({super.key, required this.mention});
  final MediaMention mention;

  /// iOS bloquea http (ATS): esas portadas no se cargan, se muestra el bloque.
  static bool canLoad(String? url, {TargetPlatform? platform}) {
    if (url == null || url.isEmpty) return false;
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http')) return false;
    final p = platform ?? defaultTargetPlatform;
    if (uri.scheme == 'http' && p == TargetPlatform.iOS) return false;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final url = mention.imageUrl;
    final placeholder = _SourceBlock(name: mention.sourceLabel);
    if (!canLoad(url)) return placeholder;
    return CachedNetworkImage(
      imageUrl: url!,
      fit: BoxFit.cover,
      fadeInDuration: const Duration(milliseconds: 200),
      placeholder: (_, _) => placeholder,
      errorWidget: (_, _, _) => placeholder,
    );
  }
}

class _SourceBlock extends StatelessWidget {
  const _SourceBlock({required this.name});
  final String name;

  @override
  Widget build(BuildContext context) {
    // Color estable por medio, a partir de su nombre.
    final hue = (name.codeUnits.fold<int>(0, (a, c) => (a * 31 + c) & 0xffff) % 360).toDouble();
    final bg = HSLColor.fromAHSL(1, hue, 0.35, 0.35).toColor();
    return ColoredBox(
      color: bg,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            name,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }
}

/// Noticia en lista compacta (sin imagen): medio · fecha y título en 2 líneas.
class _CompactNewsTile extends StatelessWidget {
  const _CompactNewsTile({required this.mention});
  final MediaMention mention;

  @override
  Widget build(BuildContext context) {
    final n = mention;
    final t = Theme.of(context).textTheme;
    return InkWell(
      onTap: n.url == null ? null : () => openUrl(n.url!),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 6, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text('${n.sourceLabel} · ${Fmt.relative(n.publishedAt)}', style: t.bodySmall),
                if (!n.highRelevance) const _Tag('Posible relación'),
              ]),
              const SizedBox(height: 2),
              Text(n.title, maxLines: 2, overflow: TextOverflow.ellipsis),
            ]),
          ),
          if (n.url != null)
            Padding(
              padding: const EdgeInsets.only(left: 6, top: 2),
              child: Icon(Icons.open_in_new, size: 16, color: Theme.of(context).colorScheme.outline),
            ),
        ]),
      ),
    );
  }
}

class _MentionTile extends StatelessWidget {
  const _MentionTile({required this.mention, this.social = false});
  final MediaMention mention;
  final bool social;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final n = mention;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: n.url == null ? null : () => _open(context),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(top: 2, right: 10),
            child: Icon(
              switch (n.sourceType) {
                MediaSourceType.oficial => Icons.account_balance,
                MediaSourceType.redSocial => Icons.forum_outlined,
                MediaSourceType.medio => Icons.article_outlined,
              },
              size: 20,
              color: cs.primary,
            ),
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(n.title, style: const TextStyle(fontWeight: FontWeight.w600)),
              if (social && n.snippet != null) ...[
                const SizedBox(height: 2),
                Text(n.snippet!, maxLines: 3, overflow: TextOverflow.ellipsis),
              ],
              const SizedBox(height: 4),
              Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text('${n.sourceLabel} · ${n.publishedAt == null ? 'Sin fecha' : Fmt.date(Fmt.toLima(n.publishedAt!))}',
                    style: Theme.of(context).textTheme.bodySmall),
                if (n.sourceType == MediaSourceType.oficial) const _Tag('Fuente oficial'),
                if (!n.highRelevance) const _Tag('Posible relación'),
                if (social) _Tag('No verificado', color: cs.error),
              ]),
              if (n.containsAllegations) ...[
                const SizedBox(height: 4),
                Row(children: [
                  Icon(Icons.warning_amber, size: 16, color: cs.error),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text('Contiene acusaciones sin verificar',
                        style: TextStyle(color: cs.error, fontSize: 12, fontWeight: FontWeight.w600)),
                  ),
                ]),
              ],
            ]),
          ),
          if (n.url != null)
            Padding(
              padding: const EdgeInsets.only(left: 6, top: 2),
              child: Icon(Icons.open_in_new, size: 18, color: cs.outline),
            ),
        ]),
      ),
    );
  }

  Future<void> _open(BuildContext context) async {
    if (social) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          icon: const Icon(Icons.warning_amber),
          title: const Text('Publicación no verificada'),
          content: const Text(
              'Vas a abrir una publicación de redes sociales. Su contenido no ha sido verificado y '
              'puede ser falso. No la tomes como un hecho.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Abrir')),
          ],
        ),
      );
      if (ok != true) return;
    }
    await openUrl(mention.url!);
  }
}

class _SocialCard extends StatelessWidget {
  const _SocialCard({required this.vm});
  final WorkMediaViewModel vm;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final m = vm.media!;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ListTile(
          onTap: vm.toggleSocial,
          leading: Icon(Icons.forum_outlined, color: cs.error),
          title: Row(children: [
            const Flexible(child: Text('Redes sociales')),
            const SizedBox(width: 8),
            _Tag('No verificado', color: cs.error),
          ]),
          // El aviso queda visible aunque la sección esté colapsada.
          subtitle: Text(m.socialDisclaimer ??
              'Publicaciones en redes sociales NO verificadas. Pueden contener información falsa.'),
          trailing: Icon(vm.socialExpanded ? Icons.expand_less : Icons.expand_more),
        ),
        if (vm.socialExpanded)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (m.socialReason != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text('Se revisaron redes porque: ${m.socialReason}',
                      style: Theme.of(context).textTheme.bodySmall),
                ),
              for (final s in m.social) _MentionTile(mention: s, social: true),
            ]),
          ),
      ]),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.secondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(text, style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.w700)),
    );
  }
}
