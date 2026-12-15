import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';

import '../utils/logger.dart';
import 'backend_client.dart';

/// The project identity carried by `manifest.json`: the URL-friendly slug
/// (`id`) plus, once linked, the backend UUID (`appId`).
///
/// The manifest is the single committed source of identity — `krom init`
/// (connected) and `krom link` write `appId` right after `id`, so a fresh
/// `git clone` is fully linked with no local state. `.krom/project.json` is
/// only a disposable cache on top of this.
class ManifestRef {
  ManifestRef._(this.path, this._json);

  final String path;
  final Map<String, dynamic> _json;

  static ManifestRef load(String path) {
    final file = File(path);
    if (!file.existsSync()) {
      throw const FileSystemException('Manifest not found');
    }
    final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    return ManifestRef._(path, json);
  }

  String? get slug {
    final v = _json['id']?.toString();
    return (v == null || v.isEmpty) ? null : v;
  }

  /// The backend UUID, or null when the project was never linked (or the
  /// value doesn't look like a UUID — a hand-edited manifest shouldn't be
  /// able to send us to a bogus endpoint).
  String? get appId {
    final v = _json['appId']?.toString();
    return (v != null && looksLikeUuid(v)) ? v : null;
  }

  String? get name => _json['name']?.toString();
  String? get description => _json['description']?.toString();
  String get version => _json['version']?.toString() ?? '0.0.0';

  String get projectDir => File(path).parent.path;

  /// Writes [appId] into the manifest, inserted right after `id` (or updated
  /// in place), preserving the key order of the file.
  void writeAppId(String appId) {
    if (_json.containsKey('appId')) {
      _json['appId'] = appId;
    } else {
      final entries = _json.entries.toList();
      _json.clear();
      for (final e in entries) {
        _json[e.key] = e.value;
        if (e.key == 'id') _json['appId'] = appId;
      }
      _json.putIfAbsent('appId', () => appId);
    }
    File(path).writeAsStringSync(
        '${const JsonEncoder.withIndent('  ').convert(_json)}\n');
  }

  /// Rewrites the manifest `version` in place (same key order, 2-space
  /// indent) — the publish `--bump` path.
  void writeVersion(String version) {
    _json['version'] = version;
    File(path).writeAsStringSync(
        '${const JsonEncoder.withIndent('  ').convert(_json)}\n');
  }

  /// `1.2.3` → `1.2.4` (any `-pre`/`+build` suffix is dropped). Null when
  /// [version] isn't x.y.z-shaped — the caller should fail loudly instead of
  /// guessing.
  static String? bumpPatch(String version) {
    final m = RegExp(r'^(\d+)\.(\d+)\.(\d+)').firstMatch(version.trim());
    if (m == null) return null;
    return '${m[1]}.${m[2]}.${int.parse(m[3]!) + 1}';
  }

  static final _uuid = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');
  static bool looksLikeUuid(String v) => _uuid.hasMatch(v);
}

/// Resolves the backend app for [manifest], self-healing the committed
/// `appId`:
///
/// 1. A manifest `appId` is trusted first (one `GET /apps/{id}`) — as long as
///    that app's slug is the manifest `id`. A renamed `id`, or an `appId`
///    copied from another project, throws: the version would be published
///    under the other app's slug, and the SDK refuses a package whose `id`
///    differs from the slug it is served under.
/// 2. When it is absent or stale — the backend answers 404 for unknown ids
///    AND for apps of other tenants — fall back to the slug: find (and with
///    [createIfMissing], create) the app, then write its UUID back into the
///    manifest so the next run hits rule 1. A created app takes the manifest
///    `appId` when the backend accepts it, and the manifest stays unchanged.
///
/// Returns null only when the app doesn't exist and [createIfMissing] is
/// false. Network/auth failures bubble up as [BackendException].
Future<BackendApp?> resolveProjectApp({
  required BackendClient client,
  required ManifestRef manifest,
  bool createIfMissing = true,
}) async {
  final slug = manifest.slug;
  if (slug == null) {
    throw BackendException('manifest.json has no "id" (the app slug).');
  }

  final declared = manifest.appId;
  if (declared != null) {
    final app = await client.getApp(declared);
    if (app != null) {
      if (app.slug != slug) {
        throw BackendException(
            'manifest.json "id" is "$slug", but its appId $declared is the '
            'app "${app.slug}" on the backend. Restore "id": "${app.slug}", '
            'or remove "appId" to publish "$slug" as a new app.');
      }
      return app;
    }
    Logger.warn('appId $declared is unknown to this backend — '
        're-linking via slug "$slug".');
  }

  final bySlug = await client.findAppBySlug(slug);
  BackendApp? app = bySlug;
  if (app == null) {
    if (!createIfMissing) return null;
    app = await _createApp(client, manifest, slug, declared);
    Logger.success('Created app "$slug" on the backend (${app.id}).');
  }

  if (declared != app.id) {
    manifest.writeAppId(app.id);
    Logger.info('Wrote appId ${app.id} to ${manifest.path}.');
  }
  return app;
}

/// Creates the app under the manifest's appId, so the manifest stays the same
/// on every backend. Falls back to a generated id when that one is taken.
Future<BackendApp> _createApp(
    BackendClient client, ManifestRef manifest, String slug, String? id) async {
  Future<BackendApp> create(String? id) => client.createApp(
        name: manifest.name ?? slug,
        slug: slug,
        description: manifest.description,
        id: id,
      );
  if (id == null) return create(null);
  try {
    return await create(id);
  } on BackendException catch (e) {
    if (e.statusCode != 409) rethrow;
    Logger.warn('appId $id is already used on this backend — creating '
        '"$slug" under a new appId.');
    return create(null);
  }
}

/// Throws when the package [zipBytes] would not open once published to [app].
///
/// The SDK (kmini_program ≥ 1.15.0) loads a mini-app under its slug and
/// refuses a package whose `app.json` declares another `id`: that id names the
/// mini-app's storage and consents on the device. Checked on the package
/// itself, since `--no-build` or `krom deploy -f` can send an older one.
void ensurePackageMatchesApp(BackendApp app, List<int> zipBytes) {
  final id = _packageManifest(zipBytes)?['id']?.toString();
  if (id == null) {
    throw BackendException('The package has no app.json "id". Rebuild it '
        'with "krom build".');
  }
  if (id != app.slug) {
    throw BackendException('The package declares "id": "$id", but would be '
        'published as the app "${app.slug}". The SDK refuses to open a '
        'package whose id differs from its slug.');
  }
}

/// The decoded `app.json` of a package ZIP, or null when it has none.
Map<String, dynamic>? _packageManifest(List<int> zipBytes) {
  try {
    for (final f in ZipDecoder().decodeBytes(zipBytes)) {
      if (f.isFile && f.name == 'app.json') {
        final json = jsonDecode(utf8.decode(f.content as List<int>));
        return json is Map<String, dynamic> ? json : null;
      }
    }
  } catch (_) {
    // A corrupt archive has no readable manifest.
  }
  return null;
}
