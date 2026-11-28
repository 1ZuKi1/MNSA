/**
 * Worker entry. One Worker serves both hostnames:
 *
 *   pkumongolia.com        public site   — prerendered pages; events pages rendered per request + edge-cached
 *   team.pkumongolia.com    staff site    — every page rendered per request behind a login
 *
 * Staff pages live in src/pages/dep/ but are served at clean URLs on the staff host
 * (team.pkumongolia.com/barimt → /dep/barimt internally). On the public host, /dep does not exist.
 */
import { handle } from '@astrojs/cloudflare/handler';
import { isAppFile, isLocalHost, isStaffHost, publicCacheSeconds, shouldPrefixStaffPath, STAFF_PREFIX } from './lib/hosts';

const COMMON_HEADERS: Record<string, string> = {
  'X-Content-Type-Options': 'nosniff',
  'Referrer-Policy': 'strict-origin-when-cross-origin',
};

const STAFF_HEADERS: Record<string, string> = {
  ...COMMON_HEADERS,
  'X-Robots-Tag': 'noindex, nofollow',
  'X-Frame-Options': 'DENY',
};

/**
 * Staff pages: private, and checked with the server on every visit (`no-cache`) — but not `no-store`, which
 * also stops the browser keeping the page for Back and Forward and made every Back a full reload. The page
 * script reloads a page brought back by Back if anything was saved or someone logged out since (Staff.astro).
 * Responses that ask for no-store themselves (the stamp, receipts, push) keep it.
 */
const STAFF_CACHE = 'private, no-cache';

/**
 * Test deployment only (TEST_MODE=1 on a *.workers.dev host): mark every public page as a test —
 * a red banner and noindex — including pages that were prerendered at build time.
 */
/**
 * The workers.dev deployment is kept out of search engines until the real domain is attached. It used to
 * carry a red «Туршилтын хувилбар» ribbon too; that went when the real team moved onto it (2026-09-26) —
 * this IS the association's site now, just on a temporary address.
 */
function markAsTest(res: Response): Response {
  const marked = new Response(res.body, res);
  marked.headers.set('X-Robots-Tag', 'noindex, nofollow');
  return marked;
}

function withHeaders(res: Response, headers: Record<string, string>): Response {
  const out = new Response(res.body, res);
  for (const [k, v] of Object.entries(headers)) if (!out.headers.has(k) || k === 'Cache-Control') out.headers.set(k, v);
  return out;
}

export default {
  async fetch(request, env, ctx): Promise<Response> {
    const url = new URL(request.url);
    // Browsers ask for /favicon.ico on their own (a PDF opened on its own, for one); the icon is an SVG.
    if (url.pathname === '/favicon.ico') return Response.redirect(new URL('/favicon.svg', url).toString(), 301);
    // www.pkumongolia.com → pkumongolia.com: one address for the public site, whatever people type.
    if (url.hostname.startsWith('www.')) {
      url.hostname = url.hostname.slice(4);
      return Response.redirect(url.toString(), 301);
    }

    // ── staff host ──────────────────────────────────────────────────────────
    if (env.SITE_MODE === 'staff' || isStaffHost(url.hostname, env.STAFF_HOST)) {
      let req = request;
      if (shouldPrefixStaffPath(url.pathname)) {
        url.pathname = STAFF_PREFIX + (url.pathname === '/' ? '' : url.pathname);
        req = new Request(url.toString(), request) as typeof request;
      }
      const started = Date.now();
      const res = await handle(req, env, ctx);
      const took = Date.now() - started;
      // Static assets and photos keep their own caching; everything else is private and uncached.
      const isAsset = /^\/(_astro|brand|media)\//.test(url.pathname);
      const out = withHeaders(res, isAsset ? COMMON_HEADERS : STAFF_HEADERS);
      if (!isAsset && !/no-store/i.test(out.headers.get('Cache-Control') ?? '')) out.headers.set('Cache-Control', STAFF_CACHE);
      // How long the server took (database included), for the browser's Network → Timing tab. Wall time only:
      // Workers freeze the clock during CPU work, so this is mostly waiting on D1.
      out.headers.set('Server-Timing', `app;dur=${took}`);
      // The manifest is fetched by the browser itself; the content type makes iOS and Chrome read it as one.
      if (url.pathname === '/manifest.webmanifest') out.headers.set('Content-Type', 'application/manifest+json; charset=utf-8');
      return out;
    }

    // ── public host ─────────────────────────────────────────────────────────
    // The app files (service worker, manifest) belong to the staff site only.
    if (isAppFile(url.pathname) || url.pathname === STAFF_PREFIX || url.pathname.startsWith(STAFF_PREFIX + '/')) {
      return new Response('Not found', { status: 404, headers: { 'content-type': 'text/plain; charset=utf-8' } });
    }

    const test = env.TEST_MODE === '1' && url.hostname.endsWith('.workers.dev');
    const finish = (r: Response) => (test ? markAsTest(r) : r);

    const ttl = request.method === 'GET' && !isLocalHost(url.hostname) ? publicCacheSeconds(url.pathname) : null;
    if (ttl) {
      // Edge cache: a traffic spike costs one database read per 5 minutes per Cloudflare location, not one per visitor.
      const cache = (caches as unknown as { default: Cache }).default;
      const key = new Request(url.toString(), { method: 'GET' });
      const hit = await cache.match(key);
      if (hit) return finish(hit);
      const res = await handle(request, env, ctx);
      if (res.status !== 200) return finish(withHeaders(res, COMMON_HEADERS));
      const cacheControl = ttl > 3600 ? `public, max-age=${ttl}, immutable` : `public, max-age=60, s-maxage=${ttl}`;
      const out = withHeaders(res, { ...COMMON_HEADERS, 'Cache-Control': cacheControl });
      ctx.waitUntil(cache.put(key, out.clone()));
      return finish(out);
    }

    return finish(withHeaders(await handle(request, env, ctx), COMMON_HEADERS));
  },
} satisfies ExportedHandler<Env>;
