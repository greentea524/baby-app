// Assembles the standalone static marketing site for public Firebase Hosting
// (#67, Option A: root marketing site `a-baby-app.web.app` + PWA `a-babyapp.web.app`).
//
// Run from repo root:
//   dart run tool/build_marketing_site.dart \
//     --out=build/marketing \
//     --site-url=https://a-baby-app.web.app \
//     --app-url=https://a-babyapp.web.app
import 'dart:io';

const _privateOrigin = 'https://baby-6f5b0.web.app';

/// Rewrites `web/website.html` for a target marketing [siteUrl] and [appUrl].
///
/// Legal links become root-relative (`/privacy.html`, `/terms.html`), `og:image`
/// stays absolute on [siteUrl], and app CTA links point to [appUrl]. When
/// [publicRelease] is true, the invite-only footer callout is replaced with
/// open self-serve wording.
String renderMarketingHtml(
  String template, {
  required String siteUrl,
  required String appUrl,
  bool publicRelease = true,
}) {
  final cleanSite = siteUrl.replaceFirst(RegExp(r'/+$'), '');
  final cleanApp = appUrl.replaceFirst(RegExp(r'/+$'), '');

  var html = template
      .replaceAll(
        '$_privateOrigin/icons/Icon-512.png',
        '$cleanSite/icons/Icon-512.png',
      )
      // The share picture and screenshots are the marketing site's files.
      .replaceAll('$_privateOrigin/screenshots/', '$cleanSite/screenshots/')
      .replaceAll(
        '$_privateOrigin/privacy.html#delete-account',
        '/privacy.html#delete-account',
      )
      .replaceAll('$_privateOrigin/privacy.html', '/privacy.html')
      .replaceAll('$_privateOrigin/terms.html', '/terms.html')
      .replaceAll(_privateOrigin, cleanApp);

  if (publicRelease) {
    final inviteLine = RegExp(
      r'<p class="micro dark-micro">Access is by invitation\.[^<]*<a [^>]+>[^<]+</a>\.</p>',
    );
    if (!inviteLine.hasMatch(html)) {
      throw StateError(
        'Expected invite-only dark-micro paragraph in web/website.html',
      );
    }
    html = html.replaceFirst(
      inviteLine,
      '<p class="micro dark-micro">Use on your own device with no account, or '
      'sign in with Google for cloud sync across caregivers. Questions? '
      '<a href="mailto:mybabyapp.support@gmail.com">'
      'mybabyapp.support@gmail.com</a>.</p>',
    );
  }

  // Search engines: index this copy, at its own address. The template keeps
  // the private copy (served beside the family app) out of search results,
  // so the two do not compete as duplicates.
  final noindex = RegExp(
    r'<!-- seo:private-noindex -->.*?<!-- /seo:private-noindex -->\n?',
  );
  if (!noindex.hasMatch(html)) {
    throw StateError('Expected the seo:private-noindex marker in website.html');
  }
  html = html.replaceFirst(noindex, '');
  const canonical = '<!-- seo:canonical -->';
  if (!html.contains(canonical)) {
    throw StateError('Expected the seo:canonical marker in website.html');
  }
  html = html.replaceFirst(
    canonical,
    '<link rel="canonical" href="$cleanSite/">\n'
    '<meta property="og:url" content="$cleanSite/">',
  );

  if (html.contains(_privateOrigin)) {
    throw StateError('Private origin $_privateOrigin still present in output.');
  }
  return html;
}

/// `robots.txt` for the marketing site at [siteUrl]: everything may be
/// crawled, and the sitemap is here.
String robotsTxt(String siteUrl) {
  final site = siteUrl.replaceFirst(RegExp(r'/+$'), '');
  return 'User-agent: *\nAllow: /\n\nSitemap: $site/sitemap.xml\n';
}

/// `sitemap.xml` for the marketing site at [siteUrl]: its three pages,
/// stamped with [built] as their last change.
String sitemapXml(String siteUrl, DateTime built) {
  final site = siteUrl.replaceFirst(RegExp(r'/+$'), '');
  final day = built.toUtc().toIso8601String().substring(0, 10);
  String url(String path, String priority) =>
      '  <url>\n'
      '    <loc>$site$path</loc>\n'
      '    <lastmod>$day</lastmod>\n'
      '    <priority>$priority</priority>\n'
      '  </url>\n';
  return '<?xml version="1.0" encoding="UTF-8"?>\n'
      '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
      '${url('/', '1.0')}'
      '${url('/privacy.html', '0.3')}'
      '${url('/terms.html', '0.3')}'
      '</urlset>\n';
}

void _copyDir(Directory src, Directory dst) {
  if (!dst.existsSync()) dst.createSync(recursive: true);
  for (final entity in src.listSync(recursive: false)) {
    final name = entity.uri.pathSegments.where((s) => s.isNotEmpty).last;
    if (entity is File) {
      entity.copySync('${dst.path}${Platform.pathSeparator}$name');
    } else if (entity is Directory) {
      _copyDir(entity, Directory('${dst.path}${Platform.pathSeparator}$name'));
    }
  }
}

void main(List<String> args) {
  var outPath = 'build/marketing';
  var siteUrl = 'https://a-baby-app.web.app';
  var appUrl = 'https://a-babyapp.web.app';
  var publicRelease = true;

  for (final arg in args) {
    if (arg.startsWith('--out=')) {
      outPath = arg.substring('--out='.length);
    } else if (arg.startsWith('--site-url=')) {
      siteUrl = arg.substring('--site-url='.length);
    } else if (arg.startsWith('--app-url=')) {
      appUrl = arg.substring('--app-url='.length);
    } else if (arg == '--private') {
      publicRelease = false;
    } else if (arg == '--public') {
      publicRelease = true;
    }
  }

  final webDir = Directory('web');
  final websiteFile = File('${webDir.path}/website.html');
  if (!websiteFile.existsSync()) {
    stderr.writeln(
      'Missing ${websiteFile.path}; run from the repository root.',
    );
    exit(1);
  }

  final outDir = Directory(outPath);
  if (outDir.existsSync()) outDir.deleteSync(recursive: true);
  outDir.createSync(recursive: true);

  final rendered = renderMarketingHtml(
    websiteFile.readAsStringSync(),
    siteUrl: siteUrl,
    appUrl: appUrl,
    publicRelease: publicRelease,
  );
  File('${outDir.path}/index.html').writeAsStringSync(rendered);
  File('${outDir.path}/robots.txt').writeAsStringSync(robotsTxt(siteUrl));
  File(
    '${outDir.path}/sitemap.xml',
  ).writeAsStringSync(sitemapXml(siteUrl, DateTime.now()));

  for (final name in ['privacy.html', 'terms.html', 'favicon.png']) {
    final src = File('${webDir.path}/$name');
    if (src.existsSync()) {
      src.copySync('${outDir.path}/$name');
    }
  }
  for (final dirName in ['icons', 'screenshots']) {
    final src = Directory('${webDir.path}/$dirName');
    if (src.existsSync()) {
      _copyDir(src, Directory('${outDir.path}/$dirName'));
    }
  }

  stdout.writeln(
    'Marketing site built at ${outDir.path} (site: $siteUrl, app: $appUrl).',
  );
}
