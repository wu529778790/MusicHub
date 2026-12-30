/// 歌曲行 —— 与 HTTP 源协议（docs/源协议草案.md）的字段一一对应。
///
/// 旧版对应关系：Leno 行协议 11 段（songrow.leno）→ struct。
/// `src` 在壳子侧会被改写成命名空间 id（`remote:<base>:<id>`），见 source_client.dart。
class Song {
  final String id;
  final String name;
  final String artist;
  final String album;
  final String duration;
  final String ext;
  final String sizeText;
  final int bytes;
  final String src;
  final String url;
  final String cover;

  const Song({
    required this.id,
    this.name = '',
    this.artist = '',
    this.album = '',
    this.duration = '',
    this.ext = '',
    this.sizeText = '',
    this.bytes = 0,
    this.src = '',
    this.url = '',
    this.cover = '',
  });

  /// 搜索已带回直链（下载时可直接用，不必再 /direct）。
  bool get hasUrl => url.isNotEmpty;
  bool get hasSize => bytes > 0;

  factory Song.fromJson(Map<String, dynamic> j) => Song(
        id: _s(j['id']),
        name: _s(j['name']),
        artist: _s(j['artist']),
        album: _s(j['album']),
        duration: _s(j['duration']),
        ext: _s(j['ext']),
        sizeText: _s(j['sizeText']),
        bytes: _i(j['bytes']),
        src: _s(j['src']),
        url: _s(j['url']),
        cover: _s(j['cover']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'artist': artist,
        'album': album,
        'duration': duration,
        'ext': ext,
        'sizeText': sizeText,
        'bytes': bytes,
        'src': src,
        'url': url,
        'cover': cover,
      };

  Song copyWith({String? url, String? ext, int? bytes}) => Song(
        id: id,
        name: name,
        artist: artist,
        album: album,
        duration: duration,
        ext: ext ?? this.ext,
        sizeText: sizeText,
        bytes: bytes ?? this.bytes,
        src: src,
        url: url ?? this.url,
        cover: cover,
      );

  static String _s(dynamic v) => (v ?? '').toString();
  static int _i(dynamic v) => v is int ? v : int.tryParse('$v') ?? 0;
}
