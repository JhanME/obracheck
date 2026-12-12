import '../../core/json.dart';

class Source {
  const Source({
    required this.id,
    this.institution,
    this.url,
    this.publishedAt,
    this.fetchedAt,
  });

  final String id;
  final String? institution;
  final String? url;
  final DateTime? publishedAt;
  final DateTime? fetchedAt;

  factory Source.fromJson(Map<String, dynamic> j) => Source(
        id: j['id'].toString(),
        institution: asString(j['institution']),
        url: asString(j['url']),
        publishedAt: asDate(j['published_at']),
        fetchedAt: asDate(j['fetched_at']),
      );
}
