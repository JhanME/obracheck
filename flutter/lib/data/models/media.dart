import '../../core/json.dart';

enum MediaSearchStatus {
  pending,
  running,
  done,
  failed,
  disabled;

  static MediaSearchStatus fromCode(String? c) =>
      values.firstWhere((s) => s.name == c, orElse: () => failed);

  bool get inProgress => this == pending || this == running;
}

enum MediaSourceType {
  medio,
  oficial,
  redSocial;

  static MediaSourceType fromCode(String? c) => switch (c) {
        'oficial' => oficial,
        'red_social' => redSocial,
        _ => medio,
      };
}

/// Una nota de prensa/TV o publicación en redes sobre la obra.
class MediaMention {
  const MediaMention({
    required this.id,
    required this.title,
    this.sourceType = MediaSourceType.medio,
    this.sourceName,
    this.sourceDomain,
    this.snippet,
    this.url,
    this.imageUrl,
    this.publishedAt,
    this.highRelevance = true,
    this.containsAllegations = false,
    this.verified = false,
  });

  final String id;
  final String title;
  final MediaSourceType sourceType;
  final String? sourceName;
  final String? sourceDomain;
  final String? snippet;
  final String? url;

  /// Portada del artículo (og:image). Puede ser null.
  final String? imageUrl;
  final DateTime? publishedAt;

  /// `alta` → coincidencia fuerte; `media` → "posible relación".
  final bool highRelevance;
  final bool containsAllegations;
  final bool verified;

  String get sourceLabel => sourceName ?? sourceDomain ?? 'Fuente desconocida';

  factory MediaMention.fromJson(Map<String, dynamic> j) => MediaMention(
        id: j['id']?.toString() ?? '',
        title: asString(j['title']) ?? 'Sin título',
        sourceType: MediaSourceType.fromCode(asString(j['source_type'])),
        sourceName: asString(j['source_name']),
        sourceDomain: asString(j['source_domain']),
        snippet: asString(j['snippet']),
        url: asString(j['url']),
        imageUrl: asString(j['image_url']),
        publishedAt: asDate(j['published_at']),
        highRelevance: asString(j['relevance']) != 'media',
        containsAllegations: j['contains_allegations'] == true,
        verified: j['verified'] == true,
      );
}

/// `GET /works/{id}/media`
class WorkMedia {
  const WorkMedia({
    required this.status,
    this.searchedAt,
    this.aiChecked = false,
    this.news = const [],
    this.newsDisclaimer,
    this.social = const [],
    this.socialChecked = false,
    this.socialReason,
    this.socialDisclaimer,
  });

  final MediaSearchStatus status;
  final DateTime? searchedAt;
  final bool aiChecked;
  final List<MediaMention> news;
  final String? newsDisclaimer;
  final List<MediaMention> social;
  final bool socialChecked;
  final String? socialReason;
  final String? socialDisclaimer;

  /// Spec: `social` vacío y `social_checked: false` ⇒ no mostrar redes.
  bool get showSocial => socialChecked && social.isNotEmpty;

  factory WorkMedia.fromJson(Map<String, dynamic> j) => WorkMedia(
        status: MediaSearchStatus.fromCode(asString(j['status'])),
        searchedAt: asDate(j['searched_at']),
        aiChecked: j['ai_checked'] == true,
        news: asList(j['news'], MediaMention.fromJson),
        newsDisclaimer: asString(j['news_disclaimer']),
        social: asList(j['social'], MediaMention.fromJson),
        socialChecked: j['social_checked'] == true,
        socialReason: asString(j['social_reason']),
        socialDisclaimer: asString(j['social_disclaimer']),
      );
}
