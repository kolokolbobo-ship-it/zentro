// Zentro Innertube sidecar — wraps youtubei.js (YouTube.js, MIT) behind a
// tiny local HTTP API so the Flutter app can use InnerTube metadata without
// an API key or quota.
//
// Run (from repo root, after building third_party/YouTube.js — see README):
//   node tool/innertube_server/server.mjs
// Listens on 127.0.0.1:8911, so only this computer reaches it; the Android
// emulator does too, through 10.0.2.2. For a real phone set HOST=0.0.0.0 for
// that run only: there is no password, and anyone
// who can reach the port can use it.
//
// Endpoints (all JSON):
//   GET /health
//   GET /trending?region=US
//   GET /search?q=lofi&type=video|channel|playlist&page=1
//   GET /video/:id
//   GET /channel/:id
//   GET /channel/:id/videos?page=1
//   GET /playlist/:id
//   GET /playlist/:id/videos?page=1

import { createServer } from 'node:http';
import { Innertube, UniversalCache } from '../../third_party/YouTube.js/dist/src/platform/node.js';

const PORT = Number(process.env.PORT || 8911);
const HOST = process.env.HOST || '127.0.0.1';

let ytPromise = null;
function innertube() {
  if (!ytPromise) {
    const created = Innertube.create({
      cache: new UniversalCache(false),
      generate_session_locally: true,
    });
    ytPromise = Promise.race([
      created,
      new Promise((_, reject) => setTimeout(() => reject(new Error('Innertube.create timed out')), 20000)),
    ]).catch((e) => { ytPromise = null; throw e; });
  }
  return ytPromise;
}

function withTimeout(promise, ms, label) {
  return Promise.race([
    promise,
    new Promise((_, reject) => setTimeout(() => reject(new Error(`${label} timed out after ${ms}ms`)), ms)),
  ]);
}

// ---------------------------------------------------------------------------
// Normalization helpers (youtubei.js v18 node shapes -> stable JSON)
// ---------------------------------------------------------------------------

function textOf(node) {
  if (node == null) return null;
  if (typeof node === 'string') return node;
  if (typeof node.text === 'string') return node.text;
  if (typeof node.toString === 'function') {
    const s = node.toString();
    if (s && s !== '[object Object]') return s;
  }
  return null;
}

function bestThumb(thumbs) {
  if (!Array.isArray(thumbs) || thumbs.length === 0) return '';
  let best = null;
  for (const t of thumbs) {
    if (!t?.url) continue;
    if (!best || (t.width ?? 0) >= (best.width ?? 0)) best = t;
  }
  if (!best?.url) return '';
  // youtubei.js sometimes returns protocol-relative URLs ("//yt3...")
  // which image loaders cannot open without a scheme.
  return best.url.startsWith('//') ? `https:${best.url}` : best.url;
}

function parseCountText(text) {
  if (!text) return null;
  const m = String(text).replace(/,/g, '').match(/([\d.]+)\s*([KMB])?/i);
  if (!m) return null;
  const base = Number(m[1]);
  if (!Number.isFinite(base)) return null;
  const mul = { k: 1e3, m: 1e6, b: 1e9 }[(m[2] || '').toLowerCase()] ?? 1;
  return Math.round(base * mul);
}

function parseDurationText(text) {
  if (!text) return 0;
  const parts = String(text).split(':').map((p) => Number.parseInt(p, 10));
  if (parts.some(Number.isNaN)) return 0;
  if (parts.length === 2) return parts[0] * 60 + parts[1];
  if (parts.length === 3) return parts[0] * 3600 + parts[1] * 60 + parts[2];
  return 0;
}

/// "14 hours ago" / "streamed 3 days ago" -> approximate ISO date.
/// Search/channel nodes only carry relative text; absolute dates come from
/// /video (publish_date). Approximation is fine: the UI renders relative.
function relativeToIso(text) {
  if (!text) return null;
  const t = String(text).toLowerCase().replace(/^streamed\s+/, '');
  const m = t.match(/(\d+)\s+(second|minute|hour|day|week|month|year)s?\s+ago/);
  if (!m) return null;
  const n = Number(m[1]);
  const unit = m[2];
  const ms = { second: 1e3, minute: 6e4, hour: 36e5, day: 864e5, week: 6048e5, month: 2592e6, year: 31536e6 }[unit];
  if (!ms) return null;
  return new Date(Date.now() - n * ms).toISOString();
}

function lockupDurationSeconds(node) {
  const badges = node?.content_image?.overlays?.flatMap((o) => o?.badges ?? []);
  for (const b of badges ?? []) {
    const s = parseDurationText(b?.text);
    if (s > 0) return s;
  }
  return 0;
}

function lockupMetaParts(node) {
  const rows = node?.metadata?.metadata?.metadata_rows ?? [];
  const parts = [];
  for (const row of rows) {
    for (const part of row?.metadata_parts ?? []) {
      const t = textOf(part?.text);
      if (t) parts.push(t);
    }
  }
  return parts;
}

function mapVideoNode(node, channelIdHint = '') {
  if (!node) return null;
  // LockupView (channel videos, playlist search, home feed)
  if (node.content_id && node.content_type === 'VIDEO') {
    const parts = lockupMetaParts(node);
    const viewsPart = parts.find((p) => /views?$/i.test(p.trim()));
    const relPart = parts.find((p) => /ago$/i.test(p.trim()));
    return {
      id: String(node.content_id),
      title: textOf(node.metadata?.title) ?? '',
      channelId: channelIdHint,
      channelTitle: parts.find((p) => p !== viewsPart && p !== relPart) ?? '',
      thumbnailUrl: bestThumb(node.content_image?.image),
      durationSeconds: lockupDurationSeconds(node),
      viewCount: parseCountText(viewsPart),
      publishedAt: relativeToIso(relPart),
      isLive: false,
    };
  }
  // Search Video node (channel/playlist nodes mixed into video search
  // results have no video_id/title and must not become blank tiles)
  if (node.type === 'Channel' || node.type === 'Playlist') return null;
  const id = node.video_id ?? node.id;
  if (!id) return null;
  const durationSeconds = node.duration?.seconds ?? parseDurationText(node.duration?.text ?? node.length_text);
  const isLive = node.is_live === true || node.upcoming != null && node.length_text == null && !durationSeconds;
  return {
    id: String(id),
    title: textOf(node.title) ?? '',
    channelId: node.author?.id ?? channelIdHint,
    channelTitle: node.author?.name ?? '',
    channelAvatarUrl: bestThumb(node.author?.thumbnails),
    thumbnailUrl: bestThumb(node.thumbnails),
    durationSeconds: durationSeconds || 0,
    viewCount: parseCountText(textOf(node.view_count) ?? textOf(node.short_view_count)),
    publishedAt: node.is_live ? null : relativeToIso(textOf(node.published)),
    isLive: !!node.is_live,
  };
}

function mapPlaylistVideoNode(node) {
  if (!node) return null;
  if (node.content_id && node.content_type === 'VIDEO') return mapVideoNode(node);
  const id = node.video_id ?? node.id;
  if (!id) return null;
  return {
    id: String(id),
    title: textOf(node.title) ?? '',
    channelId: node.author?.id ?? '',
    channelTitle: node.author?.name ?? '',
    channelAvatarUrl: bestThumb(node.author?.thumbnails),
    thumbnailUrl: bestThumb(node.thumbnails),
    durationSeconds: node.duration?.seconds ?? parseDurationText(node.duration?.text ?? node.length_text),
    viewCount: parseCountText(textOf(node.view_count)),
    publishedAt: null,
    isLive: !!node.is_live,
  };
}

function mapChannelSearchNode(node) {
  if (!node?.id) return null;
  return {
    id: String(node.id),
    title: node.author?.name ?? textOf(node.name) ?? '',
    description: textOf(node.description_snippet) ?? '',
    avatarUrl: bestThumb(node.author?.thumbnails),
    bannerUrl: '',
    // youtubei.js swaps these two on Channel search nodes: `video_count`
    // carries "15.8M subscribers", `subscriber_count` carries the handle.
    subscriberCount: parseCountText(textOf(node.video_count)),
    customUrl: textOf(node.subscriber_count) ?? '',
  };
}

function mapPlaylistSearchNode(node) {
  if (!node) return null;
  if (node.content_id && node.content_type === 'PLAYLIST') {
    const parts = lockupMetaParts(node);
    const countPart = parts.find((p) => /(songs|videos)/i.test(p));
    return {
      id: String(node.content_id),
      title: textOf(node.metadata?.title) ?? '',
      channelTitle: parts[0] ?? '',
      channelId: '',
      thumbnailUrl: bestThumb(node.content_image?.image),
      itemCount: parseCountText(countPart),
    };
  }
  const id = node.playlist_id ?? node.id;
  if (!id) return null;
  return {
    id: String(id),
    title: textOf(node.title) ?? '',
    channelTitle: node.author?.name ?? '',
    channelId: node.author?.id ?? '',
    thumbnailUrl: bestThumb(node.thumbnails),
    itemCount: parseCountText(textOf(node.video_count)),
  };
}

async function advancePages(firstPage, page) {
  let current = firstPage;
  const target = Math.max(1, Number(page) || 1);
  for (let i = 1; i < target; i++) {
    if (!current?.has_continuation || typeof current.getContinuation !== 'function') break;
    current = await current.getContinuation();
  }
  return current;
}

function collectVideos(root, out = [], seen = new Set()) {
  if (!root || typeof root !== 'object' || seen.has(root)) return out;
  seen.add(root);
  if (Array.isArray(root)) {
    for (const item of root) collectVideos(item, out, seen);
    return out;
  }
  const mapped = mapVideoNode(root);
  if (mapped && (root.type === 'Video' || root.type === 'LockupView')) {
    out.push(mapped);
    return out;
  }
  for (const value of Object.values(root)) collectVideos(value, out, seen);
  return out;
}

// ---------------------------------------------------------------------------
// HTTP plumbing
// ---------------------------------------------------------------------------

function sendJson(res, status, body) {
  if (res.writableEnded) return;
  const data = JSON.stringify(body);
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': Buffer.byteLength(data),
  });
  res.end(data);
}

async function route(req, res) {
  const url = new URL(req.url ?? '/', 'http://localhost');
  const path = url.pathname;

  if (path === '/health') {
    return sendJson(res, 200, { ok: true, service: 'zentro-innertube', library: 'youtubei.js 18.3.0' });
  }

  const yt = await innertube();
  const segments = path.split('/').filter(Boolean).map(decodeURIComponent);

  if (path === '/trending') {
    // Anonymous InnerTube home feed is empty ("Try searching to get
    // started"), so fall back to topic searches. Real trending in the app
    // comes from the Piped/Invidious fallback chain; this keeps the
    // sidecar useful standalone.
    const feed = await yt.getHomeFeed();
    let videos = collectVideos(feed?.contents?.contents ?? feed?.contents ?? []);
    if (videos.length === 0) {
      const seen = new Set();
      for (const q of ['trending music', 'popular videos', 'trending news']) {
        const s = await yt.search(q, { type: 'video' });
        for (const n of s?.results ?? []) {
          const v = mapVideoNode(n);
          if (v && !seen.has(v.id)) { seen.add(v.id); videos.push(v); }
        }
        if (videos.length >= 30) break;
      }
    }
    return sendJson(res, 200, { items: videos.slice(0, 60), hasMore: false });
  }

  if (path === '/search') {
    const q = url.searchParams.get('q') ?? '';
    const type = url.searchParams.get('type') ?? 'video';
    const page = Number(url.searchParams.get('page') || 1);
    if (!q.trim()) return sendJson(res, 400, { error: 'q is required' });
    const searchType = type === 'channel' ? 'channel' : type === 'playlist' ? 'playlist' : 'video';
    const first = await yt.search(q, { type: searchType });
    const result = await advancePages(first, page);
    const nodes = result?.results ?? [];
    let items;
    if (searchType === 'channel') items = nodes.map(mapChannelSearchNode).filter(Boolean);
    else if (searchType === 'playlist') items = nodes.map(mapPlaylistSearchNode).filter(Boolean);
    else items = nodes.map((n) => mapVideoNode(n)).filter(Boolean);
    return sendJson(res, 200, { items, hasMore: !!result?.has_continuation });
  }

  if (segments[0] === 'video' && segments.length === 2) {
    const info = await yt.getInfo(segments[1]);
    const b = info.basic_info;
    return sendJson(res, 200, {
      id: String(b.id),
      title: b.title ?? '',
      description: b.short_description ?? '',
      channelId: b.channel_id ?? '',
      channelTitle: b.author ?? '',
      channelAvatarUrl: bestThumb(info.primary_info?.author?.thumbnails) || bestThumb(b.author_thumbnails),
      thumbnailUrl: bestThumb(b.thumbnail),
      durationSeconds: b.duration ?? 0,
      viewCount: typeof b.view_count === 'number' ? b.view_count : null,
      likeCount: typeof b.like_count === 'number' ? b.like_count : null,
      publishedAt: b.publish_date ?? null,
      category: b.category ?? '',
      tags: Array.isArray(b.keywords) ? b.keywords : [],
      isLive: !!b.is_live,
    });
  }

  if (segments[0] === 'channel' && segments.length === 2) {
    const channel = await yt.getChannel(segments[1]);
    const meta = channel.metadata ?? {};
    // vanity_channel_url is a full URL ("http://www.youtube.com/@Name");
    // the app expects a bare "@Name" handle.
    let handle = '';
    if (meta.vanity_channel_url) {
      try {
        const u = new URL(meta.vanity_channel_url);
        handle = u.pathname.split('/').filter(Boolean).pop() ?? '';
      } catch {
        handle = String(meta.vanity_channel_url);
      }
      if (handle && !handle.startsWith('@')) handle = `@${handle}`;
    }
    return sendJson(res, 200, {
      id: segments[1],
      title: meta.title ?? '',
      description: meta.description ?? '',
      avatarUrl: bestThumb(meta.avatar),
      bannerUrl: bestThumb(meta.banner?.desktop) || bestThumb(meta.banner?.mobile),
      subscriberCount: null,
      customUrl: handle,
    });
  }

  if (segments[0] === 'channel' && segments.length === 3 && segments[2] === 'videos') {
    const channelId = segments[1];
    const page = Number(url.searchParams.get('page') || 1);
    const channel = await yt.getChannel(channelId);
    const first = await channel.getVideos();
    const result = await advancePages(first, page);
    const items = (result?.videos ?? []).map((n) => mapVideoNode(n, channelId)).filter(Boolean);
    return sendJson(res, 200, { items, hasMore: !!result?.has_continuation });
  }

  if (segments[0] === 'channel' && segments.length === 3 && segments[2] === 'playlists') {
    const channel = await yt.getChannel(segments[1]);
    const result = await channel.getPlaylists();
    const items = (result?.playlists ?? []).map(mapPlaylistSearchNode).filter(Boolean);
    return sendJson(res, 200, { items, hasMore: !!result?.has_continuation });
  }

  if (segments[0] === 'playlist' && segments.length === 2) {
    const playlistId = segments[1];
    const pl = await yt.getPlaylist(playlistId);
    const items = (pl.videos ?? []).map(mapPlaylistVideoNode).filter(Boolean);
    const info = pl.info ?? {};
    const title =
      info.title ??
      pl.metadata?.title ??
      textOf(pl.header?.title) ??
      '';
    const author =
      info.author?.name ??
      pl.metadata?.author?.name ??
      textOf(pl.header?.author?.name) ??
      items[0]?.channelTitle ??
      '';
    return sendJson(res, 200, {
      id: playlistId,
      title,
      description: info.description ?? textOf(pl.header?.description) ?? '',
      channelTitle: author,
      channelId: info.author?.id ?? pl.metadata?.author?.id ?? '',
      thumbnailUrl: bestThumb(info.thumbnails) || bestThumb(pl.header?.thumbnail?.contents) || items[0]?.thumbnailUrl || '',
      itemCount: info.total_items ?? items.length ?? null,
      videos: items,
      hasMore: !!pl.has_continuation,
    });
  }

  if (segments[0] === 'playlist' && segments.length === 3 && segments[2] === 'videos') {
    const playlistId = segments[1];
    const page = Number(url.searchParams.get('page') || 1);
    const pl = await yt.getPlaylist(playlistId);
    const result = await advancePages(pl, page);
    const items = (result?.videos ?? []).map(mapPlaylistVideoNode).filter(Boolean);
    return sendJson(res, 200, { items, hasMore: !!result?.has_continuation });
  }

  return sendJson(res, 404, { error: 'not found' });
}

const server = createServer((req, res) => {
  withTimeout(route(req, res), 25000, 'request')
    .catch((error) => {
      console.error('[innertube] error:', error?.message ?? error);
      if (!res.headersSent) sendJson(res, 502, { error: String(error?.message ?? error) });
      else if (!res.writableEnded) res.end();
    });
});

server.listen(PORT, HOST, () => {
  console.log(`[innertube] Zentro sidecar listening on http://${HOST}:${PORT}`);
});
