final _mbidPattern = RegExp(
  r'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$',
  caseSensitive: false,
);

bool isMusicBrainzId(String value) => _mbidPattern.hasMatch(value);

class DiscographyArtist {
  const DiscographyArtist(
      this.id, this.name, this.disambiguation, this.country);

  final String id, name, disambiguation, country;

  static DiscographyArtist? fromJson(Map value) {
    final id = value['id'];
    final name = value['name'];
    if (id is! String ||
        !isMusicBrainzId(id) ||
        name is! String ||
        name.trim().isEmpty) {
      return null;
    }
    return DiscographyArtist(id, name, value['disambiguation'] as String? ?? '',
        value['country'] as String? ?? '');
  }
}

class DiscographyRelease {
  const DiscographyRelease(this.id, this.title, this.type, this.date);

  final String id, title, type, date;

  String get category => switch (type) {
        'Album' => 'Álbum',
        'Single' => 'Single',
        'EP' => 'EP',
        _ => 'Lançamento',
      };

  static DiscographyRelease? fromJson(Map value) {
    final id = value['id'];
    final title = value['title'];
    if (id is! String ||
        !isMusicBrainzId(id) ||
        title is! String ||
        title.trim().isEmpty) {
      return null;
    }
    return DiscographyRelease(
      id,
      title,
      value['primary-type'] as String? ?? '',
      value['first-release-date'] as String? ?? '',
    );
  }
}

class DiscographyPage {
  const DiscographyPage({required this.releases, required this.nextOffset});

  final List<DiscographyRelease> releases;
  final int? nextOffset;

  factory DiscographyPage.fromJson(Map<String, dynamic> data) =>
      DiscographyPage(
        releases: ((data['release-groups'] as List?) ?? const [])
            .whereType<Map>()
            .map(DiscographyRelease.fromJson)
            .whereType<DiscographyRelease>()
            .toList(),
        nextOffset: data['next_offset'] as int?,
      );
}
