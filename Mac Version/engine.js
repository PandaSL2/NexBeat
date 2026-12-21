/*
 * NexBeat Desktop Core Engine (Zero-dependency Node.js)
 * Handles YouTube Music InnerTube search, ANDROID_VR stream resolution,
 * local Range-supporting audio proxy, LRCLIB synced lyrics, Instant Mix,
 * Jamendo fallback, offline downloads, and local Drag & Drop audio files.
 */

const http = require('http');
const fs = require('fs');
const path = require('path');
const { URL } = require('url');
const { Readable } = require('stream');
const { pipeline } = require('stream/promises');

const AUDIO_EXTENSIONS = new Set(['.mp3', '.flac', '.wav', '.m4a', '.ogg', '.opus', '.aac', '.webm']);

const WEB_REMIX_CONTEXT = {
  client: {
    clientName: 'WEB_REMIX',
    clientVersion: '1.20250310.01.00',
    hl: 'en',
    gl: 'US',
  },
};

const STREAM_CLIENTS = [
  {
    name: 'VISIONOS',
    clientId: '101',
    userAgent: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15',
    context: {
      client: {
        clientName: 'VISIONOS',
        clientVersion: '0.1',
        hl: 'en',
        gl: 'US',
      },
    },
  },
  {
    name: 'IOS',
    clientId: '5',
    userAgent: 'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_2 like Mac OS X;)',
    context: {
      client: {
        clientName: 'IOS',
        clientVersion: '20.10.4',
        deviceMake: 'Apple',
        deviceModel: 'iPhone16,2',
        osName: 'iOS',
        osVersion: '18.2.0',
        hl: 'en',
        gl: 'US',
      },
    },
  },
  {
    name: 'ANDROID_VR',
    clientId: '28',
    userAgent: 'com.google.android.apps.youtube.vr.oculus/1.61.48 (Linux; U; Android 12; en_US; Quest 3; Build/SQ3A.220605.009.A1; Cronet/132.0.6808.3)',
    context: {
      client: {
        clientName: 'ANDROID_VR',
        clientVersion: '1.61.48',
        deviceMake: 'Oculus',
        deviceModel: 'Quest 3',
        osName: 'Android',
        osVersion: '12',
        androidSdkVersion: 32,
        hl: 'en',
        gl: 'US',
      },
    },
  },
];

let cachedVisitorData = '';
let visitorDataExpiresAt = 0;

async function getVisitorData(forceRefresh = false) {
  if (!forceRefresh && cachedVisitorData && visitorDataExpiresAt > Date.now()) {
    return cachedVisitorData;
  }
  try {
    const res = await fetch('https://music.youtube.com/youtubei/v1/visitor_id?prettyPrint=false', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36',
      },
      body: JSON.stringify({
        context: {
          client: {
            clientName: 'WEB_REMIX',
            clientVersion: '1.20260114.01.00',
            hl: 'en',
            gl: 'US',
          },
        },
      }),
      signal: AbortSignal.timeout(8000),
    });
    if (res.ok) {
      const data = await res.json();
      const vd = data?.responseContext?.visitorData || '';
      if (vd) {
        cachedVisitorData = vd;
        visitorDataExpiresAt = Date.now() + 2 * 60 * 60 * 1000;
        return vd;
      }
    }
  } catch {
    // Ignore
  }
  return cachedVisitorData;
}

// Stream URL cache: videoId -> { url, mimeType, userAgent, expiresAt }
const streamCache = new Map();
// Allowed local file registry for secure local proxy playback
const localFileRegistry = new Map();

function parseDurationToSeconds(text) {
  if (!text || typeof text !== 'string') return 0;
  const parts = text.trim().split(':').map((n) => parseInt(n, 10));
  if (parts.some((n) => Number.isNaN(n))) return 0;
  if (parts.length === 2) return parts[0] * 60 + parts[1];
  if (parts.length === 3) return parts[0] * 3600 + parts[1] * 60 + parts[2];
  return 0;
}

function formatSeconds(sec) {
  const s = Math.max(0, Math.floor(sec || 0));
  const m = Math.floor(s / 60);
  const rem = s % 60;
  return `${m}:${rem.toString().padStart(2, '0')}`;
}

function upgradeThumbnail(url) {
  if (!url) return '';
  return url
    .replace(/=w\d+-h\d+-[^&?]*/g, '=w544-h544-l90-rj')
    .replace(/\/hqdefault\.jpg/g, '/hqdefault.jpg');
}

function extractSongsFromYouTubeMusic(json) {
  const results = [];
  const seen = new Set();

  function walk(node) {
    if (!node || typeof node !== 'object') return;
    if (Array.isArray(node)) {
      for (const item of node) walk(item);
      return;
    }

    if (node.musicResponsiveListItemRenderer) {
      const r = node.musicResponsiveListItemRenderer;
      const videoId =
        r.playlistItemData?.videoId ||
        r.overlay?.musicItemThumbnailOverlayRenderer?.content?.musicPlayButtonRenderer?.playNavigationEndpoint?.watchEndpoint?.videoId;

      if (videoId && !seen.has(videoId)) {
        const cols = r.flexColumns || [];
        const titleRuns = cols[0]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs || [];
        const subRuns = cols[1]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs || [];
        const title = titleRuns.map((x) => x.text).join('').trim();
        const subParts = subRuns.map((x) => x.text.trim()).filter((t) => t && t !== '•' && t !== '·');

        let duration = '';
        let durationSec = 0;
        const artistParts = [];
        for (const p of subParts) {
          if (/^\d{1,2}:\d{2}(:\d{2})?$/.test(p)) {
            duration = p;
            durationSec = parseDurationToSeconds(p);
          } else if (!/^(Song|Video|Single|EP|Album|[\d.,]+[KMB]?\s*plays?)$/i.test(p)) {
            artistParts.push(p);
          }
        }

        const thumbs = r.thumbnail?.musicThumbnailRenderer?.thumbnail?.thumbnails || [];
        const thumbUrl = upgradeThumbnail(thumbs[thumbs.length - 1]?.url || `https://i.ytimg.com/vi/${videoId}/hqdefault.jpg`);

        if (title) {
          seen.add(videoId);
          results.push({
            id: videoId,
            title,
            artist: artistParts.slice(0, 2).join(', ') || 'Unknown Artist',
            thumbnail: thumbUrl,
            duration: duration || '3:30',
            durationSec: durationSec || 210,
            source: 'youtube',
          });
        }
      }
    }

    if (node.musicTwoRowItemRenderer) {
      const r = node.musicTwoRowItemRenderer;
      const videoId = r.navigationEndpoint?.watchEndpoint?.videoId;
      if (videoId && !seen.has(videoId)) {
        const title = (r.title?.runs || []).map((x) => x.text).join('').trim();
        const artist = (r.subtitle?.runs || [])
          .map((x) => x.text.trim())
          .filter((t) => t && t !== '•' && t !== 'Song')
          .slice(0, 2)
          .join(', ');
        const thumbs = r.thumbnailRenderer?.musicThumbnailRenderer?.thumbnail?.thumbnails || [];
        const thumbUrl = upgradeThumbnail(thumbs[thumbs.length - 1]?.url || `https://i.ytimg.com/vi/${videoId}/hqdefault.jpg`);
        if (title) {
          seen.add(videoId);
          results.push({
            id: videoId,
            title,
            artist: artist || 'Unknown Artist',
            thumbnail: thumbUrl,
            duration: '3:30',
            durationSec: 210,
            source: 'youtube',
          });
        }
      }
    }

    for (const key of Object.keys(node)) {
      walk(node[key]);
    }
  }

  walk(json);
  return results;
}

async function searchJamendo(query, limit = 16) {
  try {
    const url = `https://api.jamendo.com/v3.0/tracks/?client_id=56d30c95&format=json&limit=${limit}&audioformat=mp32&search=${encodeURIComponent(query)}`;
    const res = await fetch(url, { signal: AbortSignal.timeout(10000) });
    if (!res.ok) return [];
    const data = await res.json();
    return (data.results || [])
      .filter((t) => t.audio)
      .map((t) => ({
        id: `jamendo_${t.id}`,
        title: t.name || 'Untitled',
        artist: t.artist_name || 'Jamendo Artist',
        thumbnail: t.album_image || t.image || '',
        duration: formatSeconds(t.duration),
        durationSec: t.duration || 180,
        directUrl: t.audio,
        source: 'jamendo',
      }));
  } catch {
    return [];
  }
}

async function searchSongs(query, limit = 24) {
  const trimmed = (query || '').trim();
  if (!trimmed) return [];

  try {
    const res = await fetch('https://music.youtube.com/youtubei/v1/search?prettyPrint=false', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36',
        Origin: 'https://music.youtube.com',
        Referer: 'https://music.youtube.com/',
      },
      body: JSON.stringify({
        context: WEB_REMIX_CONTEXT,
        query: trimmed,
        params: 'EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D',
      }),
      signal: AbortSignal.timeout(12000),
    });

    if (res.ok) {
      const json = await res.json();
      const tracks = extractSongsFromYouTubeMusic(json);
      if (tracks.length > 0) return tracks.slice(0, limit);
    }
  } catch {
    // Fall through to Jamendo
  }

  return await searchJamendo(trimmed, limit);
}

async function probeAudioUrl(url, userAgent) {
  try {
    const res = await fetch(url, {
      headers: {
        'User-Agent': userAgent,
        Range: 'bytes=0-1023',
      },
      signal: AbortSignal.timeout(5000),
    });
    const ok = res.status === 200 || res.status === 206;
    if (res.body) res.body.cancel().catch(() => {});
    return ok;
  } catch {
    return false;
  }
}

async function resolveStreamUrl(videoId, forceRefresh = false) {
  if (!forceRefresh) {
    const cached = streamCache.get(videoId);
    if (cached && cached.expiresAt > Date.now()) {
      return cached;
    }
  }

  const vd = await getVisitorData(forceRefresh);

  for (const client of STREAM_CLIENTS) {
    try {
      const headers = {
        'Content-Type': 'application/json',
        'User-Agent': client.userAgent,
        'X-YouTube-Client-Name': client.clientId,
        'X-YouTube-Client-Version': client.context.client.clientVersion,
      };
      if (vd) headers['X-Goog-Visitor-Id'] = vd;

      const clientCtx = { ...client.context.client };
      if (vd) clientCtx.visitorData = vd;

      const res = await fetch('https://youtubei.googleapis.com/youtubei/v1/player?prettyPrint=false', {
        method: 'POST',
        headers,
        body: JSON.stringify({
          context: { client: clientCtx },
          videoId,
          contentCheckOk: true,
          racyCheckOk: true,
        }),
        signal: AbortSignal.timeout(10000),
      });

      if (!res.ok) continue;
      const data = await res.json();
      const formats = data?.streamingData?.adaptiveFormats || [];
      const audioFormats = formats
        .filter((f) => f.url && f.mimeType && f.mimeType.startsWith('audio/'))
        .sort((a, b) => {
          // Stock Electron Chromium natively decodes Opus/WebM (NOT proprietary AAC/mp4)!
          const aIsWebm = a.mimeType.includes('audio/webm') || a.mimeType.includes('opus');
          const bIsWebm = b.mimeType.includes('audio/webm') || b.mimeType.includes('opus');
          const aScore = (aIsWebm ? 10000000 : 100000) + (a.bitrate || 0);
          const bScore = (bIsWebm ? 10000000 : 100000) + (b.bitrate || 0);
          return bScore - aScore;
        });

      for (const candidate of audioFormats.slice(0, 3)) {
        const works = await probeAudioUrl(candidate.url, client.userAgent);
        if (works) {
          const entry = {
            url: candidate.url,
            mimeType: candidate.mimeType.split(';')[0],
            userAgent: client.userAgent,
            expiresAt: Date.now() + 3.5 * 60 * 60 * 1000,
          };
          streamCache.set(videoId, entry);
          return entry;
        }
      }
    } catch {
      // Try next client
    }
  }

  throw new Error('Could not resolve playable audio stream for this track.');
}

async function getHomeFeed(history = [], liked = [], forceFresh = false) {
  const freshPools = [
    ['global top hits 2026', 'trending pop hits music', 'viral songs 2026'],
    ['indie chill vibes music', 'acoustic hits songs', 'late night drive music'],
    ['hip hop top tracks 2026', 'r&b soul hits', 'electronic dance hits'],
    ['sinhala new songs 2026', 'bollywood trending hits', 'latin pop hits 2026'],
    ['christmas holiday classics music', 'winter cozy lofi beats', 'feel good acoustic songs'],
  ];
  const pick = (arr) => arr[Math.floor(Math.random() * arr.length)];
  const historyArtists = [...new Set([...history, ...liked].map((t) => t.artist).filter((a) => a && a !== 'Unknown Artist' && a !== 'Local File'))];

  let speedQuery;
  let trendQuery;
  let chillQuery;

  if (forceFresh) {
    const artistSeed = historyArtists.length > 0 ? pick(historyArtists.slice(0, 8)) : pick(freshPools[0]);
    speedQuery = `${artistSeed} songs mix`;
    trendQuery = pick(freshPools[Math.floor(Math.random() * freshPools.length)]);
    chillQuery = pick(['cozy winter lofi beats', 'chill ambient study music', 'soft acoustic coffeehouse', 'midnight synthwave chill', 'christmas lo-fi chill beats']);
  } else {
    const seed = historyArtists[0] || 'top hits 2026';
    speedQuery = `${seed} popular songs`;
    trendQuery = 'global top hits music 2026';
    chillQuery = 'chill lofi ambient vibes music';
  }

  const [speedDial, trending, chill] = await Promise.all([
    searchSongs(speedQuery, 14),
    searchSongs(trendQuery, 16),
    searchSongs(chillQuery, 14),
  ]);

  const shuffleLight = (arr) => (forceFresh ? [...arr].sort(() => Math.random() - 0.5) : arr);
  const sd = shuffleLight(speedDial.length ? speedDial : trending).slice(0, 8);
  const tr = shuffleLight(trending).slice(0, 12);
  const ch = shuffleLight(chill).slice(0, 12);

  return {
    speedDial: sd,
    trending: tr,
    chill: ch,
  };
}

async function getMoodFeed(mood) {
  const queries = {
    Relax: 'relaxing chill acoustic music songs',
    Energize: 'energetic upbeat pop dance hits',
    'Feel good': 'feel good happy upbeat songs',
    Sleep: 'deep sleep ambient piano rain music',
    Sad: 'emotional sad ballad acoustic songs',
    Romance: 'romantic love songs acoustic r&b',
    Workout: 'high energy workout gym hip hop edm',
  };
  const q = queries[mood] || `${mood} music songs`;
  const tracks = await searchSongs(q, 24);
  return {
    mood,
    tracks,
  };
}

async function buildInstantMix(history = [], liked = []) {
  const pool = [...liked.slice(0, 6), ...history.slice(0, 10)];
  const artists = [...new Set(pool.map((t) => t.artist).filter((a) => a && a !== 'Unknown Artist' && a !== 'Local File'))].slice(0, 4);

  const queries = artists.length > 0
    ? artists.map((a) => `${a} similar songs mix`)
    : ['trending pop hits 2026', 'best electronic chill hits', 'top indie vibes songs'];

  const discoveredArrays = await Promise.all(queries.map((q) => searchSongs(q, 10)));
  const discovered = discoveredArrays.flat();

  const seen = new Set();
  const mix = [];

  // Interleave ~60% fresh discoveries with ~40% user favorites/history
  const fresh = discovered.filter((t) => !pool.some((p) => p.id === t.id));
  const favs = [...pool].sort(() => Math.random() - 0.5);

  let fi = 0;
  let hi = 0;
  while (mix.length < 24 && (fi < fresh.length || hi < favs.length)) {
    for (let k = 0; k < 3 && fi < fresh.length && mix.length < 24; k++) {
      const t = fresh[fi++];
      if (!seen.has(t.id)) {
        seen.add(t.id);
        mix.push(t);
      }
    }
    for (let k = 0; k < 2 && hi < favs.length && mix.length < 24; k++) {
      const t = favs[hi++];
      if (!seen.has(t.id)) {
        seen.add(t.id);
        mix.push(t);
      }
    }
  }

  // Top up if fewer than 20
  for (const t of discovered) {
    if (mix.length >= 24) break;
    if (!seen.has(t.id)) {
      seen.add(t.id);
      mix.push(t);
    }
  }

  return mix;
}

function parseLrc(lrcText) {
  if (!lrcText) return [];
  const lines = [];
  const regex = /\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]\s*(.*)/;
  for (const raw of lrcText.split(/\r?\n/)) {
    const match = raw.match(regex);
    if (match) {
      const min = parseInt(match[1], 10);
      const sec = parseInt(match[2], 10);
      const msRaw = match[3] || '0';
      const ms = parseInt(msRaw.padEnd(3, '0').slice(0, 3), 10);
      const text = (match[4] || '').trim();
      if (text) {
        lines.push({ time: min * 60 + sec + ms / 1000, text });
      }
    }
  }
  return lines.sort((a, b) => a.time - b.time);
}

function isMeaningfulLyricsLines(lines) {
  const noiseRe = /^\[?(?:music|applause|laughter|cheering|singing|instrumental|foreign|audio|sound|silence)\]?$/i;
  const meaningful = lines.filter((l) => {
    const t = (l.text || l || '').trim();
    if (!t) return false;
    if (noiseRe.test(t)) return false;
    if (/^[♪♫🎵\[\]\s]+$/.test(t)) return false;
    return true;
  });
  return meaningful.length >= 2 && meaningful.length * 2 >= lines.length;
}

async function getYouTubeMusicLyrics(videoId) {
  if (!videoId || videoId.startsWith('local_') || videoId.startsWith('jamendo_')) return null;
  try {
    const nextRes = await fetch('https://music.youtube.com/youtubei/v1/next?prettyPrint=false', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
        Origin: 'https://music.youtube.com',
      },
      body: JSON.stringify({ context: WEB_REMIX_CONTEXT, videoId }),
      signal: AbortSignal.timeout(7000),
    });
    if (!nextRes.ok) return null;
    const nextJson = await nextRes.json();

    // Find lyrics browseId in tabs
    let lyricsBrowseId = null;
    const findBrowse = (node) => {
      if (!node || typeof node !== 'object' || lyricsBrowseId) return;
      if (node.tabRenderer?.endpoint?.browseEndpoint?.browseId?.startsWith('MPLYt')) {
        lyricsBrowseId = node.tabRenderer.endpoint.browseEndpoint.browseId;
        return;
      }
      if (Array.isArray(node)) node.forEach(findBrowse);
      else Object.values(node).forEach(findBrowse);
    };
    findBrowse(nextJson);
    if (!lyricsBrowseId) return null;

    const browseRes = await fetch('https://music.youtube.com/youtubei/v1/browse?prettyPrint=false', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
        Origin: 'https://music.youtube.com',
      },
      body: JSON.stringify({ context: WEB_REMIX_CONTEXT, browseId: lyricsBrowseId }),
      signal: AbortSignal.timeout(7000),
    });
    if (!browseRes.ok) return null;
    const browseJson = await browseRes.json();

    let plainText = '';
    const findText = (node) => {
      if (!node || typeof node !== 'object' || plainText) return;
      if (node.musicDescriptionShelfRenderer?.description?.runs) {
        plainText = node.musicDescriptionShelfRenderer.description.runs.map((r) => r.text).join('').trim();
        return;
      }
      if (Array.isArray(node)) node.forEach(findText);
      else Object.values(node).forEach(findText);
    };
    findText(browseJson);
    if (plainText && plainText.length >= 20) {
      return { synced: [], plain: plainText, source: 'YouTube Music' };
    }
  } catch {}
  return null;
}

async function getYouTubeCaptionsLyrics(videoId) {
  if (!videoId || videoId.startsWith('local_') || videoId.startsWith('jamendo_')) return null;
  try {
    const vd = await getVisitorData();
    const res = await fetch('https://youtubei.googleapis.com/youtubei/v1/player?prettyPrint=false', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'User-Agent': STREAM_CLIENTS[0].userAgent,
        'X-YouTube-Client-Name': STREAM_CLIENTS[0].clientId,
        'X-YouTube-Client-Version': STREAM_CLIENTS[0].context.client.clientVersion,
        ...(vd ? { 'X-Goog-Visitor-Id': vd } : {}),
      },
      body: JSON.stringify({
        context: { client: { ...STREAM_CLIENTS[0].context.client, ...(vd ? { visitorData: vd } : {}) } },
        videoId,
      }),
      signal: AbortSignal.timeout(7000),
    });
    if (!res.ok) return null;
    const data = await res.json();
    const tracks = data?.captions?.playerCaptionsTracklistRenderer?.captionTracks || [];
    if (!tracks.length) return null;
    // Prefer manual captions over ASR auto-generated
    const track = tracks.find((t) => t.kind !== 'asr') || tracks[0];
    if (!track?.baseUrl) return null;

    const capRes = await fetch(`${track.baseUrl}&fmt=json3`, { signal: AbortSignal.timeout(6000) });
    if (!capRes.ok) return null;
    const capJson = await capRes.json();
    const synced = [];
    for (const ev of capJson.events || []) {
      if (typeof ev.tStartMs !== 'number' || !Array.isArray(ev.segs)) continue;
      const text = ev.segs.map((s) => s.utf8 || '').join('').replace(/\s+/g, ' ').trim();
      if (text) synced.push({ time: ev.tStartMs / 1000, text });
    }
    if (synced.length >= 2 && isMeaningfulLyricsLines(synced)) {
      return { synced, plain: '', source: 'Synced Captions' };
    }
  } catch {}
  return null;
}

async function getLyrics(title, artist, durationSec, videoId = '') {
  const cleanTitle = (title || '').replace(/\s*[\(\[].*?[\)\]]/g, '').trim();
  const cleanArtist = (artist || '').split(',')[0].trim();

  // 1. LRCLIB exact match
  if (cleanTitle) {
    try {
      const exactUrl = `https://lrclib.net/api/get?track_name=${encodeURIComponent(cleanTitle)}&artist_name=${encodeURIComponent(cleanArtist)}${durationSec ? `&duration=${Math.round(durationSec)}` : ''}`;
      const exactRes = await fetch(exactUrl, {
        headers: { 'User-Agent': 'NexBeat Desktop/4.7.0 (https://github.com/PandaSL2/NexBeat)' },
        signal: AbortSignal.timeout(6000),
      });
      if (exactRes.ok) {
        const data = await exactRes.json();
        const synced = parseLrc(data.syncedLyrics);
        if (synced.length >= 2 || data.plainLyrics) {
          return { synced, plain: data.plainLyrics || '', source: 'LRCLIB' };
        }
      }
    } catch {}

    // 2. LRCLIB fuzzy search
    try {
      const searchUrl = `https://lrclib.net/api/search?q=${encodeURIComponent(`${cleanTitle} ${cleanArtist}`)}`;
      const res = await fetch(searchUrl, {
        headers: { 'User-Agent': 'NexBeat Desktop/4.7.0 (https://github.com/PandaSL2/NexBeat)' },
        signal: AbortSignal.timeout(6000),
      });
      if (res.ok) {
        const arr = await res.json();
        if (Array.isArray(arr) && arr.length > 0) {
          const best = arr.find((x) => x.syncedLyrics) || arr[0];
          const synced = parseLrc(best.syncedLyrics);
          if (synced.length >= 2 || best.plainLyrics) {
            return { synced, plain: best.plainLyrics || '', source: 'LRCLIB' };
          }
        }
      }
    } catch {}
  }

  // 3. YouTube Music native lyrics tab
  const ytm = await getYouTubeMusicLyrics(videoId);
  if (ytm) return ytm;

  // 4. YouTube timed captions (filtered for real lyrics, no [Music] noise)
  const cap = await getYouTubeCaptionsLyrics(videoId);
  if (cap) return cap;

  return { synced: [], plain: '', source: '' };
}

function scanLocalPaths(pathsList = []) {
  const tracks = [];
  const walk = (target) => {
    try {
      const stat = fs.statSync(target);
      if (stat.isDirectory()) {
        for (const entry of fs.readdirSync(target)) {
          walk(path.join(target, entry));
        }
      } else if (stat.isFile()) {
        const ext = path.extname(target).toLowerCase();
        if (AUDIO_EXTENSIONS.has(ext)) {
          const base = path.basename(target, ext);
          let artist = 'Local File';
          let title = base;
          if (base.includes(' - ')) {
            const idx = base.indexOf(' - ');
            artist = base.slice(0, idx).trim() || 'Local File';
            title = base.slice(idx + 3).trim() || base;
          }
          const id = `local_${Buffer.from(target).toString('base64url').slice(0, 32)}`;
          localFileRegistry.set(id, target);
          tracks.push({
            id,
            title,
            artist,
            thumbnail: '',
            duration: '--:--',
            durationSec: 0,
            localPath: target,
            source: 'local',
          });
        }
      }
    } catch {
      // Skip unreadable paths
    }
  };

  for (const p of pathsList) walk(p);
  return tracks;
}

function registerLocalTrack(track) {
  if (track && track.id && track.localPath && fs.existsSync(track.localPath)) {
    localFileRegistry.set(track.id, track.localPath);
  }
}

async function downloadTrack(track, downloadsDir, onProgress = null) {
  await fs.promises.mkdir(downloadsDir, { recursive: true });
  const safeName = `${track.artist || 'Unknown'} - ${track.title || 'Track'}`
    .replace(/[<>:"/\\|?*]/g, '')
    .trim()
    .slice(0, 120);

  let streamUrl = track.directUrl;
  let userAgent = 'Mozilla/5.0';
  let ext = '.webm';

  if (track.source === 'local' && track.localPath && fs.existsSync(track.localPath)) {
    return track.localPath;
  }

  if (!streamUrl) {
    const resolved = await resolveStreamUrl(track.id);
    streamUrl = resolved.url;
    userAgent = resolved.userAgent;
    if (resolved.mimeType && resolved.mimeType.includes('mp4')) ext = '.m4a';
    else if (resolved.mimeType && resolved.mimeType.includes('mpeg')) ext = '.mp3';
  } else if (streamUrl.includes('.mp3')) {
    ext = '.mp3';
  }

  const outPath = path.join(downloadsDir, `${safeName}${ext}`);
  const tempPath = `${outPath}.part`;
  const CHUNK_SIZE = 2 * 1024 * 1024; // 2MB Range chunks bypass YouTube single-stream throttling!

  const writeStream = fs.createWriteStream(tempPath);
  try {
    // First probe chunk to get total size via Content-Range
    const firstRes = await fetch(streamUrl, {
      headers: { 'User-Agent': userAgent, Range: `bytes=0-${CHUNK_SIZE - 1}` },
      signal: AbortSignal.timeout(20000),
    });
    if (!firstRes.ok || !firstRes.body) throw new Error(`Download failed (${firstRes.status})`);

    const contentRange = firstRes.headers.get('content-range') || '';
    const totalMatch = contentRange.match(/\/(\d+)$/);
    const totalBytes = totalMatch ? parseInt(totalMatch[1], 10) : parseInt(firstRes.headers.get('content-length') || '0', 10);

    const writeChunk = async (resBody) => {
      const reader = resBody.getReader();
      while (true) {
        const { done, value } = await reader.read();
        if (done) break;
        const ok = writeStream.write(Buffer.from(value));
        if (!ok) await new Promise((r) => writeStream.once('drain', r));
        downloadedBytes += value.byteLength;
        if (onProgress && totalBytes > 0) {
          const pct = Math.min(99, Math.round((downloadedBytes / totalBytes) * 100));
          if (pct !== lastPct) {
            lastPct = pct;
            onProgress(pct);
          }
        }
      }
    };

    let downloadedBytes = 0;
    let lastPct = -1;
    await writeChunk(firstRes.body);

    // Fetch remaining 2MB chunks if server supports Range and more bytes remain
    if (firstRes.status === 206 && totalBytes > downloadedBytes) {
      while (downloadedBytes < totalBytes) {
        const start = downloadedBytes;
        const end = Math.min(totalBytes - 1, start + CHUNK_SIZE - 1);
        const chunkRes = await fetch(streamUrl, {
          headers: { 'User-Agent': userAgent, Range: `bytes=${start}-${end}` },
          signal: AbortSignal.timeout(20000),
        });
        if (!chunkRes.ok || !chunkRes.body) throw new Error(`Chunk failed (${chunkRes.status})`);
        await writeChunk(chunkRes.body);
      }
    }

    await new Promise((resolve, reject) => {
      writeStream.end((err) => (err ? reject(err) : resolve()));
    });
    await fs.promises.rename(tempPath, outPath);
    if (onProgress) onProgress(100);
    localFileRegistry.set(track.id, outPath);
    return outPath;
  } catch (err) {
    writeStream.destroy();
    fs.promises.unlink(tempPath).catch(() => {});
    throw err;
  }
}

function startAudioProxyServer() {
  return new Promise((resolve) => {
    const corsHeaders = {
      'Access-Control-Allow-Origin': '*',
      'Access-Control-Allow-Methods': 'GET, HEAD, OPTIONS',
      'Access-Control-Allow-Headers': 'Range, Content-Type',
      'Access-Control-Expose-Headers': 'Content-Length, Content-Range, Accept-Ranges, Content-Type',
    };

    const server = http.createServer(async (req, res) => {
      // Prevent EPIPE / ECONNRESET from ever crashing the Electron main process
      req.on('error', () => {});
      res.on('error', () => {});

      try {
        if (req.method === 'OPTIONS') {
          res.writeHead(204, corsHeaders);
          res.end();
          return;
        }
        const reqUrl = new URL(req.url, 'http://127.0.0.1');

        if (reqUrl.pathname === '/local') {
          const id = reqUrl.searchParams.get('id');
          const filePath = localFileRegistry.get(id);
          if (!filePath || !fs.existsSync(filePath)) {
            res.writeHead(404, corsHeaders);
            res.end('File not found');
            return;
          }
          const stat = fs.statSync(filePath);
          const ext = path.extname(filePath).toLowerCase();
          const mimeMap = {
            '.mp3': 'audio/mpeg',
            '.m4a': 'audio/mp4',
            '.wav': 'audio/wav',
            '.flac': 'audio/flac',
            '.ogg': 'audio/ogg',
            '.opus': 'audio/opus',
            '.webm': 'audio/webm',
            '.aac': 'audio/aac',
          };
          const contentType = mimeMap[ext] || 'audio/mpeg';
          const range = req.headers.range;
          let readStream;
          if (range) {
            const parts = range.replace(/bytes=/, '').split('-');
            const start = Math.max(0, parseInt(parts[0], 10) || 0);
            const end = parts[1] ? Math.min(stat.size - 1, parseInt(parts[1], 10)) : stat.size - 1;
            res.writeHead(206, {
              ...corsHeaders,
              'Content-Range': `bytes ${start}-${end}/${stat.size}`,
              'Accept-Ranges': 'bytes',
              'Content-Length': Math.max(0, end - start + 1),
              'Content-Type': contentType,
            });
            readStream = fs.createReadStream(filePath, { start, end });
          } else {
            res.writeHead(200, {
              ...corsHeaders,
              'Content-Length': stat.size,
              'Content-Type': contentType,
              'Accept-Ranges': 'bytes',
            });
            readStream = fs.createReadStream(filePath);
          }
          readStream.on('error', () => {
            if (!res.writableEnded) res.end();
          });
          req.on('close', () => {
            try { readStream.destroy(); } catch {}
          });
          readStream.pipe(res);
          return;
        }

        if (reqUrl.pathname === '/stream') {
          const id = reqUrl.searchParams.get('id');
          if (!id) {
            res.writeHead(400, corsHeaders);
            res.end('Missing id');
            return;
          }

          // If already downloaded locally, stream straight from disk!
          const localHit = localFileRegistry.get(id);
          if (localHit && fs.existsSync(localHit)) {
            req.url = `/local?id=${encodeURIComponent(id)}`;
            server.emit('request', req, res);
            return;
          }

          let resolved = await resolveStreamUrl(id);
          const upstreamHeaders = {
            'User-Agent': resolved.userAgent,
          };
          if (req.headers.range) {
            upstreamHeaders.Range = req.headers.range;
          }

          const abortCtrl = new AbortController();
          req.on('close', () => {
            try { abortCtrl.abort(); } catch {}
          });

          let upstream = await fetch(resolved.url, {
            headers: upstreamHeaders,
            signal: abortCtrl.signal,
          });
          if (upstream.status === 403) {
            resolved = await resolveStreamUrl(id, true);
            upstreamHeaders['User-Agent'] = resolved.userAgent;
            upstream = await fetch(resolved.url, {
              headers: upstreamHeaders,
              signal: abortCtrl.signal,
            });
          }

          const responseHeaders = {
            ...corsHeaders,
            'Content-Type': upstream.headers.get('content-type') || resolved.mimeType || 'audio/webm',
            'Accept-Ranges': 'bytes',
          };
          const contentLength = upstream.headers.get('content-length');
          const contentRange = upstream.headers.get('content-range');
          if (contentLength) responseHeaders['Content-Length'] = contentLength;
          if (contentRange) responseHeaders['Content-Range'] = contentRange;

          if (res.writableEnded || req.destroyed) return;
          res.writeHead(upstream.status, responseHeaders);
          if (upstream.body) {
            const reader = upstream.body.getReader();
            const pump = async () => {
              try {
                while (true) {
                  if (res.writableEnded || req.destroyed) {
                    reader.cancel().catch(() => {});
                    break;
                  }
                  const { done, value } = await reader.read();
                  if (done) {
                    if (!res.writableEnded) res.end();
                    break;
                  }
                  if (!res.writableEnded) {
                    const ok = res.write(Buffer.from(value));
                    if (!ok) {
                      await new Promise((r) => res.once('drain', r));
                    }
                  }
                }
              } catch {
                if (!res.writableEnded) {
                  try { res.end(); } catch {}
                }
              }
            };
            pump();
          } else {
            res.end();
          }
          return;
        }

        res.writeHead(404, corsHeaders);
        res.end('Not Found');
      } catch (err) {
        if (!res.headersSent && !res.writableEnded) {
          try {
            res.writeHead(502, corsHeaders);
            res.end(String(err.message || err));
          } catch {}
        }
      }
    });

    server.on('error', () => {});

    server.listen(0, '127.0.0.1', () => {
      const addr = server.address();
      resolve({ server, port: addr.port });
    });
  });
}

async function getSearchSuggestions(query) {
  const q = (query || '').trim();
  if (!q) return [];
  try {
    const url = `https://suggestqueries.google.com/complete/search?client=firefox&ds=yt&q=${encodeURIComponent(q)}`;
    const res = await fetch(url, { signal: AbortSignal.timeout(4000) });
    if (!res.ok) return [];
    const data = await res.json();
    return Array.isArray(data[1]) ? data[1].slice(0, 8) : [];
  } catch {
    return [];
  }
}

async function startRadioForTrack(track) {
  if (!track) return [];
  const q = `${track.title} ${track.artist} similar songs mix`;
  const tracks = await searchSongs(q, 24);
  const seen = new Set([track.id]);
  const radio = [track];
  for (const t of tracks) {
    if (!seen.has(t.id)) {
      seen.add(t.id);
      radio.push(t);
    }
  }
  return radio;
}

function pickPlatformAsset(assets = [], platform = process.platform, arch = process.arch) {
  if (!Array.isArray(assets)) return null;
  if (platform === 'win32') {
    return (
      assets.find((a) => /\.exe$/i.test(a.name || '') && !/uninstaller/i.test(a.name || '')) ||
      null
    );
  }
  if (platform === 'darwin') {
    const isArm = arch === 'arm64';
    return (
      assets.find((a) => /\.dmg$/i.test(a.name || '') && (isArm ? /arm64/i.test(a.name) : /(x64|intel)/i.test(a.name))) ||
      assets.find((a) => /\.dmg$/i.test(a.name || '')) ||
      null
    );
  }
  return null;
}

async function checkLatestRelease(currentVersion, platform = process.platform, arch = process.arch) {
  try {
    const res = await fetch('https://api.github.com/repos/PandaSL2/NexBeat/releases?per_page=10', {
      headers: {
        Accept: 'application/vnd.github+json',
        'User-Agent': `NexBeat-Desktop/${currentVersion}`,
        'Cache-Control': 'no-cache',
      },
      signal: AbortSignal.timeout(10000),
    });
    if (!res.ok) return { hasUpdate: false, currentVersion };
    const releases = await res.json();
    if (!Array.isArray(releases)) return { hasUpdate: false, currentVersion };

    // Only consider releases that actually contain an installer for THIS OS & architecture!
    for (const rel of releases) {
      if (rel.draft || rel.prerelease) continue;
      const asset = pickPlatformAsset(rel.assets, platform, arch);
      if (!asset) continue;

      const rawTag = (rel.tag_name || '').replace(/^(desktop-)?v/i, '');
      const cleanVer = rawTag.match(/\d+\.\d+(?:\.\d+)?/)?.[0] || rawTag;
      const isNewer = cleanVer && compareSemver(cleanVer, currentVersion) > 0;
      return {
        hasUpdate: isNewer,
        currentVersion,
        latestVersion: cleanVer || currentVersion,
        releaseUrl: rel.html_url || 'https://github.com/PandaSL2/NexBeat/releases',
        downloadUrl: asset.browser_download_url,
        assetName: asset.name,
        assetSize: asset.size || 0,
        notes: rel.body || '',
        platform,
        arch,
      };
    }
    return { hasUpdate: false, currentVersion };
  } catch {
    return { hasUpdate: false, currentVersion };
  }
}

async function downloadInstallerFile(downloadUrl, fileName, targetDir, onProgress = null) {
  await fs.promises.mkdir(targetDir, { recursive: true });
  const safeName = (fileName || 'NexBeat-Update').replace(/[<>:"/\\|?*]/g, '');
  const outPath = path.join(targetDir, safeName);
  const tempPath = `${outPath}.part`;

  const res = await fetch(downloadUrl, {
    headers: { 'User-Agent': 'NexBeat-Desktop/4.8.0' },
  });
  if (!res.ok || !res.body) throw new Error(`Update download failed (${res.status})`);

  const totalBytes = parseInt(res.headers.get('content-length') || '0', 10);
  let downloaded = 0;
  let lastPct = -1;
  const writeStream = fs.createWriteStream(tempPath);

  try {
    const reader = res.body.getReader();
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      const ok = writeStream.write(Buffer.from(value));
      if (!ok) await new Promise((r) => writeStream.once('drain', r));
      downloaded += value.byteLength;
      if (onProgress && totalBytes > 0) {
        const pct = Math.min(99, Math.round((downloaded / totalBytes) * 100));
        if (pct !== lastPct) {
          lastPct = pct;
          onProgress(pct);
        }
      }
    }
    await new Promise((resolve, reject) => writeStream.end((e) => (e ? reject(e) : resolve())));
    await fs.promises.rename(tempPath, outPath);
    if (onProgress) onProgress(100);
    return outPath;
  } catch (err) {
    writeStream.destroy();
    fs.promises.unlink(tempPath).catch(() => {});
    throw err;
  }
}

function compareSemver(a, b) {
  const pa = a.split('.').map((x) => parseInt(x, 10) || 0);
  const pb = b.split('.').map((x) => parseInt(x, 10) || 0);
  for (let i = 0; i < Math.max(pa.length, pb.length); i++) {
    const diff = (pa[i] || 0) - (pb[i] || 0);
    if (diff !== 0) return diff;
  }
  return 0;
}

module.exports = {
  searchSongs,
  resolveStreamUrl,
  getHomeFeed,
  getMoodFeed,
  buildInstantMix,
  getLyrics,
  scanLocalPaths,
  registerLocalTrack,
  downloadTrack,
  startAudioProxyServer,
  checkLatestRelease,
  downloadInstallerFile,
  getSearchSuggestions,
  startRadioForTrack,
};
