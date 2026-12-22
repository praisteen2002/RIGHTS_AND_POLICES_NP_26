// REST client of the Attribute and the Hierarchy and Attribute Grouping screens, hosted in the Rights & Policies console.
// The screen's modules (ported unchanged from HIERARCHY_CONFIG_NP6) keep calling the source's URLs
// ("/api/attributes", "/api/lookups/groups", ...) with api.get / post / put / del; this file maps each of them to the console's
// Data/Attribute* endpoint (GET = query string, POST = JSON body + the X-RP-Client header, cookie sign-in as Scripts/rp-app.js).
// Errors keep the shape the screen expects: ApiError { message, status, errors:{field:message} }.

/** Base of the console's Data/ endpoints, as Scripts/rp-app.js reads it (#app[data-api]); '/Data/' when the page has none. */
function dataBase() {
  const app = document.getElementById('app');
  const v = app && app.getAttribute('data-api');
  return v || '/Data/';
}

export class ApiError extends Error {
  constructor(message, status, errors) {
    super(message);
    this.status = status;
    this.errors = errors || null;
  }
}

export function qs(params) {
  const p = new URLSearchParams();
  for (const [k, v] of Object.entries(params || {})) {
    if (v === undefined || v === null || v === '') continue;
    p.append(k, v);
  }
  const s = p.toString();
  return s ? '?' + s : '';
}

const ID = '([^/]+)';
/**
 * Source URL + verb → console endpoint. `id` of the path moves into the query (GET) or the body (POST).
 * Returns { path, method, params | body }.
 */
function route(method, url, params, body) {
  let m;
  if (url === '/api/attributes/meta') return { path: 'AttributeMeta' };
  if (url === '/api/attributes/names') return { path: 'AttributeNames' };
  if (url === '/api/attributes/check-name') return { path: 'AttributeCheckName' };
  if (url === '/api/attributes/export') return { path: 'AttributesExport' };
  if (url === '/api/attributes') return method === 'POST' ? { path: 'AttributeSave', post: true, body } : { path: 'Attributes' };
  if ((m = new RegExp('^/api/attributes/' + ID + '/dependencies$').exec(url))) return { path: 'AttributeDependencies', extra: { id: decodeURIComponent(m[1]) } };
  if ((m = new RegExp('^/api/attributes/' + ID + '$').exec(url))) {
    const id = decodeURIComponent(m[1]);
    if (method === 'GET') return { path: 'AttributeGet', extra: { id } };
    if (method === 'PUT') return { path: 'AttributeSave', post: true, body: { ...(body || {}), id } };
    if (method === 'DELETE') return { path: 'AttributeDelete', post: true, body: { id } };
  }
  if ((m = /^\/api\/lookups\/(groups|corporates|groupings|attributes)$/.exec(url))) return { path: 'AttributeLookups', extra: { kind: m[1] } };
  if (url === '/api/attribute-mapping-rules/meta') return { path: 'AttributeMappingMeta' };
  if (url === '/api/attribute-mapping-rules/changes') return { path: 'AttributeMappingChanges', post: true, body };
  if (url === '/api/attribute-mapping-rules/corporate-options') return { path: 'AttributeMappingCorporateOptions' };
  if (url === '/api/attribute-mapping-rules') return { path: 'AttributeMappings' };
  // Hierarchy and Attribute Grouping screen (pages/grouping.js): the list (page, pageSize, sortBy, sortDir) and the one-transaction save
  if (url === '/api/groupings') return { path: 'Groupings' };
  if (url === '/api/groupings/save') return { path: 'GroupingsSave', post: true, body };
  throw new ApiError('This action is not available.', 404);
}

function signInNeeded() {
  // No (or an expired) CBT sign-in: go to the page that takes the CBT token (as Scripts/rp-app.js does).
  window.location.href = dataBase().replace(/Data\/?$/, 'Session');
  return new ApiError('Sign in to CBT first.', 401);
}

async function request(method, url, params, body, { signal } = {}) {
  const r = route(method, url, params, body);
  const post = !!r.post;
  const target = dataBase() + r.path + (post ? '' : qs({ ...(params || {}), ...(r.extra || {}) }));
  const headers = { Accept: 'application/json' };
  if (post) { headers['Content-Type'] = 'application/json'; headers['X-RP-Client'] = '1'; }   // the server rejects POSTs without it
  let res;
  try {
    res = await fetch(target, { method: post ? 'POST' : 'GET', signal, headers, body: post ? JSON.stringify(r.body === undefined ? {} : r.body) : undefined, credentials: 'same-origin' });
  } catch (e) {
    if (e.name === 'AbortError') throw e;
    throw new ApiError('Unable to reach the server. Check your connection and try again.', 0);
  }
  if (res.status === 401) throw signInNeeded();
  let data = null;
  const text = await res.text();
  if (text) { try { data = JSON.parse(text); } catch { data = null; } }
  if (!res.ok || (data && data.error)) {
    const msg = (data && data.error) || (res.status === 404 ? 'The requested resource was not found.' : 'Request failed (' + res.status + ').');
    throw new ApiError(msg, res.status, data && data.errors);
  }
  return data;
}

export const api = {
  get: (url, params, opts) => request('GET', url, params, undefined, opts),
  post: (url, body = {}) => request('POST', url, undefined, body),
  put: (url, body = {}) => request('PUT', url, undefined, body),
  del: (url) => request('DELETE', url),

  /** Downloads a server-generated file; surfaces JSON errors instead of saving them. */
  async download(url, params) {
    const r = route('GET', url);
    let res;
    try { res = await fetch(dataBase() + r.path + qs(params), { credentials: 'same-origin' }); }
    catch { throw new ApiError('Unable to reach the server. Check your connection and try again.', 0); }
    if (res.status === 401) throw signInNeeded();
    if (!res.ok) {
      let msg = 'Download failed (' + res.status + ').';
      try { const d = await res.json(); if (d.error) msg = d.error; } catch { /* ignore */ }
      throw new ApiError(msg, res.status);
    }
    const blob = await res.blob();
    const cd = res.headers.get('Content-Disposition') || '';
    const m = /filename\*?=(?:UTF-8'')?"?([^";]+)"?/i.exec(cd);
    const name = m ? decodeURIComponent(m[1]) : 'download';
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = name;
    document.body.appendChild(a);
    a.click();
    setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 1500);
    return name;
  },
};

// small cache for reference lookups (groups, corporates, groupings…)
const cache = new Map();
export function cached(key, loader, ttlMs = 60_000) {
  const hit = cache.get(key);
  if (hit && Date.now() - hit.t < ttlMs) return hit.p;
  const p = loader().catch((e) => { cache.delete(key); throw e; });
  cache.set(key, { t: Date.now(), p });
  return p;
}
export function invalidate(prefix) {
  for (const k of [...cache.keys()]) if (k.startsWith(prefix)) cache.delete(k);
}

/**
 * Tells the screens that list grouping names (Attribute, Hierarchy and Attribute Grouping) that a grouping name was saved. The channel
 * also reaches a second browser tab with one of those screens, which refreshes its Grouping Name list.
 */
export const groupingsChanged = {
  notify() { invalidate('groupings'); const ch = new BroadcastChannel('rp-attr-groupings'); ch.postMessage(1); ch.close(); },
  /** fn runs after every save; returns the function that stops listening */
  on(fn) { const ch = new BroadcastChannel('rp-attr-groupings'); ch.onmessage = () => { invalidate('groupings'); fn(); }; return () => ch.close(); },
};

export const lookups = {
  groups: () => cached('groups', () => api.get('/api/lookups/groups')),
  corporates: (groupId) => cached('corporates:' + (groupId || 'all'), () => api.get('/api/lookups/corporates', { groupId })),
  // the Mapping tab lists only what the mapping endpoint can serve (scope=mapping)
  mappingGroups: () => cached('groups:mapping', () => api.get('/api/lookups/groups', { scope: 'mapping' })),
  mappingCorporates: (groupId) => cached('corporates:mapping:' + (groupId || 'all'), () => api.get('/api/lookups/corporates', { groupId, scope: 'mapping' })),
  groupings: (type) => cached('groupings:' + (type || 'all'), () => api.get('/api/lookups/groupings', { type })),
  attributes: () => cached('attributes', () => api.get('/api/lookups/attributes')),
  attributeMeta: () => cached('attributeMeta', () => api.get('/api/attributes/meta'), 3_600_000),
  attributeMappingMeta: () => cached('attributeMappingMeta', () => api.get('/api/attribute-mapping-rules/meta'), 3_600_000),
};
