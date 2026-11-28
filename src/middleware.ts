/**
 * Auth gate for the staff area. Runs only for /dep/* (the worker maps team.pkumongolia.com/* there).
 * The session is re-validated against the database on every request, so removing someone,
 * changing their role or letting their term lapse takes effect immediately.
 */
import { defineMiddleware } from 'astro:middleware';
import { cleanStaffPath, STAFF_PREFIX } from './lib/hosts';
import { currentUser } from './lib/session';
import { navCounts } from './lib/nav';

const OPEN = [/^\/dep\/nevtreh\/?$/, /^\/dep\/urilga\/[A-Za-z0-9_-]+\/?$/];

export const onRequest = defineMiddleware(async (ctx, next) => {
  ctx.locals.user = null;
  const path = ctx.url.pathname;
  if (!(path === STAFF_PREFIX || path.startsWith(STAFF_PREFIX + '/'))) return next();

  ctx.locals.user = await currentUser(ctx.cookies, ctx.url);
  if (!ctx.locals.user && !OPEN.some((r) => r.test(path))) {
    const back = cleanStaffPath(path) + ctx.url.search;
    return ctx.redirect(back === '/' ? '/nevtreh' : `/nevtreh?next=${encodeURIComponent(back)}`);
  }
  // The menu counts start now, alongside the page's own queries, instead of after them when the layout
  // renders. Each database trip is a round trip to D1's region, so this saves one on every staff page.
  // Only for page loads (not photos, receipts or form posts).
  const user = ctx.locals.user;
  if (user && ctx.request.method === 'GET' && (ctx.request.headers.get('accept') ?? '').includes('text/html')) {
    const counts = navCounts(user);
    counts.catch(() => {}); // a page that redirects never awaits it; the layout still sees the error
    ctx.locals.navCounts = counts;
  }
  return next();
});
