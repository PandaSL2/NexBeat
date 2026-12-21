/* NexBeat Desktop Renderer v4.6.8 (Opus Streaming, Live Search, Playlists, Sleep Timer, Tempo, Radio, 5-Band EQ) */

const EQ_FREQS = [60, 230, 910, 3600, 14000];
const EQ_PRESETS = {
  Flat: [0, 0, 0, 0, 0],
  'Bass Boost': [7, 4, 0, 1, 2],
  Vocal: [-2, 1, 5, 4, 1],
  Electronic: [5, 2, -1, 3, 5],
  Chill: [3, 1, 0, -2, -1],
};

const WAVEFORM_WEIGHTS = [
  0.34, 0.56, 0.78, 0.44, 0.90, 0.62, 0.38, 0.84, 0.95, 0.52,
  0.68, 0.42, 0.88, 0.74, 0.48, 0.96, 0.64, 0.40, 0.80, 0.58,
  0.92, 0.70, 0.46, 0.85, 0.60, 0.36, 0.76, 0.94, 0.50, 0.66,
  0.42, 0.86, 0.72, 0.48, 0.90, 0.58, 0.38, 0.78, 0.54, 0.40,
];

const state = {
  store: {
    liked: [],
    history: [],
    downloads: [],
    localTracks: [],
    playlists: [],
    searchHistory: [],
    volume: 0.85,
    shuffle: false,
    repeat: 'off',
    playbackRate: 1.0,
    crossfade: false,
    christmasMode: true,
    eqPreset: 'Flat',
    eqBands: [0, 0, 0, 0, 0],
  },
  queue: [],
  currentIndex: -1,
  currentTrack: null,
  activeMood: null,
  activeLibTab: 'liked',
  activePlaylistId: null,
  lyrics: { synced: [], plain: '' },
  activeLyricIdx: -1,
  audioCtx: null,
  eqFilters: [],
  sleepEndTime: 0,
  sleepEndOfTrack: false,
  sleepInterval: null,
  consecutiveErrors: 0,
  isRefreshingHome: false,
  pendingUpdate: null,
};

const audio = document.getElementById('audio-el');

function fmtTime(sec) {
  if (!Number.isFinite(sec) || sec < 0) return '0:00';
  const m = Math.floor(sec / 60);
  const s = Math.floor(sec % 60);
  return `${m}:${s.toString().padStart(2, '0')}`;
}

let toastTimer = null;
function showToast(msg) {
  const el = document.getElementById('toast');
  el.textContent = msg;
  el.classList.remove('hidden');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => el.classList.add('hidden'), 2600);
}

function escapeHtml(str) {
  return String(str || '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function saveStore() {
  window.nexbeat.saveStore(state.store);
  updateCounts();
}

function updateCounts() {
  document.getElementById('count-liked').textContent = `${state.store.liked.length} songs`;
  document.getElementById('count-downloads').textContent = `${state.store.downloads.length} offline`;
  document.getElementById('count-playlists').textContent = `${(state.store.playlists || []).length} playlists`;
  document.getElementById('count-local').textContent = state.store.localTracks.length
    ? `${state.store.localTracks.length} local tracks`
    : 'Drop audio here';
}

// Web Audio 5-Band EQ
function ensureAudioGraph() {
  if (state.audioCtx) {
    if (state.audioCtx.state === 'suspended') state.audioCtx.resume().catch(() => {});
    return;
  }
  try {
    const AudioCtx = window.AudioContext || window.webkitAudioContext;
    const ctx = new AudioCtx();
    const src = ctx.createMediaElementSource(audio);
    let prev = src;
    state.eqFilters = EQ_FREQS.map((freq, i) => {
      const f = ctx.createBiquadFilter();
      f.type = i === 0 ? 'lowshelf' : i === EQ_FREQS.length - 1 ? 'highshelf' : 'peaking';
      f.frequency.value = freq;
      f.Q.value = 1.0;
      f.gain.value = state.store.eqBands[i] || 0;
      prev.connect(f);
      prev = f;
      return f;
    });
    prev.connect(ctx.destination);
    state.audioCtx = ctx;
  } catch {
    // Fallback to direct HTML5 audio
  }
}

function applyEqBands(bands, presetName = 'Custom') {
  state.store.eqBands = [...bands];
  state.store.eqPreset = presetName;
  state.eqFilters.forEach((f, i) => { f.gain.value = bands[i] || 0; });
  document.querySelectorAll('#eq-sliders input').forEach((inp, i) => { inp.value = bands[i] || 0; });
  document.querySelectorAll('#eq-presets .mood-chip').forEach((btn) => {
    btn.classList.toggle('active', btn.dataset.preset === presetName);
  });
  saveStore();
}

function applyPlaybackRate(rate) {
  const clamped = Math.max(0.5, Math.min(2.0, Number(rate) || 1.0));
  state.store.playbackRate = clamped;
  audio.playbackRate = clamped;
  document.getElementById('speed-slider').value = clamped;
  document.getElementById('speed-label').textContent = `${clamped.toFixed(2).replace(/\.00$/, '.0')}x`;
  document.getElementById('btn-fp-speed').textContent = `Speed: ${clamped.toFixed(2).replace(/\.00$/, '.0')}x`;
  saveStore();
}

// Sleep Timer
function setSleepTimer(val) {
  clearInterval(state.sleepInterval);
  state.sleepInterval = null;
  state.sleepEndTime = 0;
  state.sleepEndOfTrack = false;
  const badge = document.getElementById('sleep-badge');
  const status = document.getElementById('sleep-status-text');

  if (val === '0' || !val) {
    badge.classList.add('hidden');
    status.textContent = 'Sleep timer is off.';
    return;
  }
  if (val === 'track') {
    state.sleepEndOfTrack = true;
    badge.textContent = 'Sleep: End of track';
    badge.classList.remove('hidden');
    status.textContent = 'Playback will pause after this track finishes.';
    showToast('Sleep timer set: End of track');
    return;
  }
  const mins = parseInt(val, 10);
  if (mins > 0) {
    state.sleepEndTime = Date.now() + mins * 60_000;
    badge.classList.remove('hidden');
    const tick = () => {
      const rem = Math.max(0, state.sleepEndTime - Date.now());
      if (rem <= 0) {
        clearInterval(state.sleepInterval);
        audio.pause();
        badge.classList.add('hidden');
        status.textContent = 'Sleep timer finished.';
        document.getElementById('sleep-timer-select').value = '0';
        showToast('Sleep timer paused playback');
        return;
      }
      const m = Math.ceil(rem / 60_000);
      badge.textContent = `Sleep: ${m}m`;
      status.textContent = `Playback will pause in ${m} minute${m > 1 ? 's' : ''}.`;
    };
    tick();
    state.sleepInterval = setInterval(tick, 10_000);
    showToast(`Sleep timer set for ${mins} minutes`);
  }
}

// Smooth Full Player open/close + auto-close on navigation
function openFullPlayer() {
  document.getElementById('full-player')?.classList.add('open');
}

function closeFullPlayer() {
  document.getElementById('full-player')?.classList.remove('open');
}

function toggleFullPlayer() {
  document.getElementById('full-player')?.classList.toggle('open');
}

// Lightweight GPU Christmas Snowflakes (18 gentle flakes, zero JS animation loop!)
function initChristmasSnow() {
  const container = document.getElementById('snow-flakes');
  if (!container || container.childElementCount > 0) return;
  const flakes = [];
  for (let i = 0; i < 18; i++) {
    const size = 2.5 + (i % 4) * 1.3;
    const left = ((i * 5.7 + (i % 3) * 2.1) % 98).toFixed(1);
    const dur = (11 + (i % 6) * 2.4).toFixed(1);
    const delay = (-1 * (i * 1.3)).toFixed(1);
    flakes.push(
      `<div class="snow-flake" style="width:${size}px;height:${size}px;left:${left}%;animation-duration:${dur}s;animation-delay:${delay}s;"></div>`
    );
  }
  container.innerHTML = flakes.join('');
}

function applyChristmasMode(enabled) {
  state.store.christmasMode = !!enabled;
  const layer = document.getElementById('christmas-layer');
  if (layer) layer.classList.toggle('off', !enabled);
  const toggle = document.getElementById('christmas-toggle');
  if (toggle) toggle.checked = !!enabled;
  if (enabled) initChristmasSnow();
}

// Navigation (always smoothly slides down Full Player so the visited page is visible!)
function switchView(viewName) {
  closeFullPlayer();
  document.getElementById('queue-drawer')?.classList.add('hidden');
  document.querySelectorAll('.view').forEach((v) => v.classList.remove('active'));
  document.getElementById(`view-${viewName}`)?.classList.add('active');
  document.querySelectorAll('.nav-pill').forEach((b) => b.classList.toggle('active', b.dataset.view === viewName));
  if (viewName === 'library') renderLibrary();
  if (viewName === 'search') {
    renderSearchHistory();
    const topVal = document.getElementById('top-search-input').value.trim();
    const mainInp = document.getElementById('main-search-input');
    if (topVal && mainInp.value.trim() !== topVal) {
      mainInp.value = topVal;
      doSearch(topVal);
    }
  }
}

function initWaveform() {
  const container = document.getElementById('waveform-seekbar');
  container.innerHTML = WAVEFORM_WEIGHTS.map(
    (w, i) => `<div class="wf-bar" style="height:${Math.round(w * 34)}px;animation-delay:${((i % 7) * 0.11).toFixed(2)}s"></div>`
  ).join('');
  container.addEventListener('click', (e) => {
    if (!audio.duration) return;
    const rect = container.getBoundingClientRect();
    const ratio = Math.max(0, Math.min(1, (e.clientX - rect.left) / rect.width));
    audio.currentTime = ratio * audio.duration;
  });
}

// Track Playback
async function playTrackAt(index) {
  if (index < 0 || index >= state.queue.length) return;
  state.currentIndex = index;
  const track = state.queue[index];
  state.currentTrack = track;

  ensureAudioGraph();
  updateNowPlayingUI(track);
  renderQueue();

  state.store.history = [track, ...state.store.history.filter((t) => t.id !== track.id)].slice(0, 60);
  saveStore();

  loadLyricsForTrack(track);

  try {
    const streamUrl = await window.nexbeat.getStreamUrl(track);
    if (state.currentTrack?.id !== track.id) return;

    audio.src = streamUrl;
    audio.playbackRate = state.store.playbackRate || 1.0;

    if (state.store.crossfade) {
      audio.volume = 0.05;
      await audio.play();
      const target = state.store.volume ?? 0.85;
      let step = 0;
      const fade = setInterval(() => {
        step++;
        audio.volume = Math.min(target, 0.05 + (target - 0.05) * (step / 12));
        if (step >= 12) clearInterval(fade);
      }, 60);
    } else {
      audio.volume = state.store.volume ?? 0.85;
      await audio.play();
    }
    state.consecutiveErrors = 0;
    updatePlayButtons(true);
  } catch (err) {
    state.consecutiveErrors++;
    showToast(`Could not play "${track.title}"`);
    if (state.queue.length > 1 && state.consecutiveErrors < 3) {
      setTimeout(() => playNext(true), 900);
    }
  }
}

function playQueue(tracks, startIndex = 0, label = 'NexBeat Queue') {
  if (!tracks || !tracks.length) return;
  state.consecutiveErrors = 0;
  state.queue = [...tracks];
  document.getElementById('fp-queue-label').textContent = label;
  playTrackAt(startIndex);
}

function playNext(auto = false) {
  if (auto && state.sleepEndOfTrack) {
    state.sleepEndOfTrack = false;
    setSleepTimer('0');
    document.getElementById('sleep-timer-select').value = '0';
    audio.pause();
    updatePlayButtons(false);
    showToast('Sleep timer paused playback');
    return;
  }
  if (!state.queue.length) return;
  if (auto && state.store.repeat === 'one') {
    audio.currentTime = 0;
    audio.play().catch(() => {});
    return;
  }
  if (state.store.shuffle && state.queue.length > 1) {
    let nextIdx = state.currentIndex;
    while (nextIdx === state.currentIndex) {
      nextIdx = Math.floor(Math.random() * state.queue.length);
    }
    playTrackAt(nextIdx);
    return;
  }
  const next = state.currentIndex + 1;
  if (next < state.queue.length) playTrackAt(next);
  else if (state.store.repeat === 'all') playTrackAt(0);
  else updatePlayButtons(false);
}

function playPrev() {
  if (!state.queue.length) return;
  if (audio.currentTime > 3) {
    audio.currentTime = 0;
    return;
  }
  const prev = state.currentIndex - 1;
  playTrackAt(prev >= 0 ? prev : state.queue.length - 1);
}

function togglePlayPause() {
  if (!state.currentTrack) {
    if (state.queue.length) playTrackAt(0);
    return;
  }
  ensureAudioGraph();
  if (audio.paused) audio.play().catch(() => {});
  else audio.pause();
}

function isLiked(id) {
  return state.store.liked.some((t) => t.id === id);
}

function toggleLike(track) {
  if (!track) return;
  if (isLiked(track.id)) {
    state.store.liked = state.store.liked.filter((t) => t.id !== track.id);
    showToast('Removed from Liked');
  } else {
    state.store.liked = [track, ...state.store.liked];
    showToast('Added to Liked');
  }
  saveStore();
  updateLikeButtons();
  if (document.getElementById('view-library').classList.contains('active')) renderLibrary();
}

function updateLikeButtons() {
  const liked = state.currentTrack && isLiked(state.currentTrack.id);
  const mini = document.getElementById('btn-like-mini');
  mini.textContent = liked ? '♥' : '♡';
  mini.classList.toggle('liked', !!liked);
  const fp = document.getElementById('btn-fp-like');
  fp.textContent = liked ? '♥ Liked' : '♡ Like';
}

function updateNowPlayingUI(track) {
  const art = track.thumbnail || 'icon.png';
  document.getElementById('mini-art').src = art;
  document.getElementById('fp-art').src = art;
  document.getElementById('mini-title').textContent = track.title;
  document.getElementById('mini-artist').textContent = track.artist;
  document.getElementById('fp-title').textContent = track.title;
  document.getElementById('fp-artist').textContent = track.artist;
  const dlBtn = document.getElementById('btn-fp-download');
  if (dlBtn) {
    const isSaved = state.store.downloads.some((d) => d.id === track.id);
    dlBtn.textContent = isSaved ? '✓ Saved' : '↓ Download';
  }
  document.title = `${track.title} · ${track.artist} — NexBeat`;
  updateLikeButtons();
}

function updatePlayButtons(playing) {
  const iconSvg = playing
    ? '<path fill="currentColor" d="M6 19h4V5H6v14zm8-14v14h4V5h-4z"/>'
    : '<path fill="currentColor" d="M8 5v14l11-7z"/>';
  document.getElementById('icon-play').innerHTML = iconSvg;
  document.getElementById('fp-btn-play').innerHTML = playing ? '&#10074;&#10074;' : '&#9654;';
  document.getElementById('waveform-seekbar')?.classList.toggle('playing', !!playing);
}

// 3-Dot Context Menu (Play Next, Add to Queue, Start Radio, Add to Playlist, Download, Copy Link)
function hideContextMenu() {
  document.getElementById('context-menu').classList.add('hidden');
}

function openTrackMenu(track, x, y) {
  if (!track) return;
  const menu = document.getElementById('context-menu');
  const playlists = state.store.playlists || [];
  const plItems = playlists.map((p) =>
    `<button class="ctx-item" data-act="addpl" data-plid="${escapeHtml(p.id)}">+ Add to "${escapeHtml(p.name)}"</button>`
  ).join('');

  menu.innerHTML = `
    <button class="ctx-item" data-act="playnext">&#9197; Play Next</button>
    <button class="ctx-item" data-act="addqueue">&#9776; Add to Queue</button>
    <button class="ctx-item" data-act="radio">&#128251; Start Radio</button>
    <div class="ctx-sep"></div>
    <button class="ctx-item" data-act="like">${isLiked(track.id) ? '♥ Remove Like' : '♡ Add to Liked'}</button>
    <button class="ctx-item" data-act="download">&#8595; Download Offline</button>
    <button class="ctx-item" data-act="copylink">&#128279; Copy Share Link</button>
    ${plItems ? `<div class="ctx-sep"></div>${plItems}` : ''}
  `;

  menu.classList.remove('hidden');
  const mw = 220;
  const mh = menu.offsetHeight || 260;
  menu.style.left = `${Math.min(window.innerWidth - mw - 12, Math.max(12, x - mw + 24))}px`;
  menu.style.top = `${Math.min(window.innerHeight - mh - 90, Math.max(60, y))}px`;

  menu.querySelectorAll('.ctx-item').forEach((btn) => {
    btn.addEventListener('click', async () => {
      const act = btn.dataset.act;
      hideContextMenu();
      if (act === 'playnext') {
        const pos = Math.max(0, state.currentIndex + 1);
        state.queue.splice(pos, 0, track);
        renderQueue();
        showToast(`Playing "${track.title}" next`);
      } else if (act === 'addqueue') {
        state.queue.push(track);
        renderQueue();
        showToast(`Added "${track.title}" to queue`);
      } else if (act === 'radio') {
        showToast(`Starting radio for "${track.title}"...`);
        const radio = await window.nexbeat.startRadio(track);
        if (radio.length) playQueue(radio, 0, `${track.title} Radio`);
      } else if (act === 'like') {
        toggleLike(track);
      } else if (act === 'download') {
        handleDownload(track);
      } else if (act === 'copylink') {
        const url = track.source === 'youtube' ? `https://music.youtube.com/watch?v=${track.id}` : track.title;
        navigator.clipboard?.writeText(url).catch(() => {});
        showToast('Share link copied to clipboard!');
      } else if (act === 'addpl') {
        const pl = state.store.playlists.find((p) => p.id === btn.dataset.plid);
        if (pl) {
          if (!pl.tracks.some((t) => t.id === track.id)) pl.tracks.push(track);
          saveStore();
          showToast(`Added to "${pl.name}"`);
        }
      }
    });
  });
}

// Synced Lyrics (Multi-Provider: LRCLIB -> YouTube Music -> Timed Captions)
async function loadLyricsForTrack(track) {
  state.lyrics = { synced: [], plain: '' };
  state.activeLyricIdx = -1;
  const container = document.getElementById('lyrics-container');
  const badge = document.getElementById('lyrics-source-badge');
  container.innerHTML = '<p class="lyric-empty">Searching synced lyrics...</p>';
  badge.textContent = 'SEARCHING';

  const res = await window.nexbeat.getLyrics(track.title, track.artist, track.durationSec, track.id);
  if (state.currentTrack?.id !== track.id) return;

  state.lyrics = res || { synced: [], plain: '', source: '' };
  badge.textContent = state.lyrics.source || 'LYRICS';

  if (state.lyrics.synced.length > 0) {
    container.innerHTML = state.lyrics.synced
      .map((l, idx) => `<div class="lyric-line" data-idx="${idx}" data-time="${l.time}">${escapeHtml(l.text)}</div>`)
      .join('');
    container.querySelectorAll('.lyric-line').forEach((el) => {
      el.addEventListener('click', () => { audio.currentTime = parseFloat(el.dataset.time) || 0; });
    });
  } else if (state.lyrics.plain) {
    container.innerHTML = state.lyrics.plain
      .split('\n')
      .map((line) => `<div class="lyric-line active" style="font-size:15px;opacity:0.88">${escapeHtml(line)}</div>`)
      .join('');
  } else {
    container.innerHTML = '<p class="lyric-empty">No lyrics available for this track.</p>';
  }
}

function syncLyricsToTime(currentTime) {
  if (!state.lyrics.synced.length) return;
  let idx = -1;
  for (let i = 0; i < state.lyrics.synced.length; i++) {
    if (currentTime + 0.15 >= state.lyrics.synced[i].time) idx = i;
    else break;
  }
  if (idx !== state.activeLyricIdx && idx >= 0) {
    state.activeLyricIdx = idx;
    const container = document.getElementById('lyrics-container');
    container.querySelectorAll('.lyric-line').forEach((el, i) => {
      el.classList.toggle('active', i === idx);
      if (i === idx) el.scrollIntoView({ behavior: 'smooth', block: 'center' });
    });
  }
}

// Rendering
function renderSpeedDial(tracks) {
  const grid = document.getElementById('speed-dial-grid');
  const cards = tracks.slice(0, 8).map(
    (t, i) => `
    <div class="dial-card" data-idx="${i}">
      <img src="${escapeHtml(t.thumbnail || 'icon.png')}" alt="" loading="lazy" />
      <div class="dial-overlay">
        <div class="dial-title">${escapeHtml(t.title)}</div>
        <div class="dial-artist">${escapeHtml(t.artist)}</div>
      </div>
    </div>`
  ).join('');

  grid.innerHTML = cards + `<div class="dial-card dial-shuffle" id="dial-shuffle-tile"><span style="font-size:26px">&#x1F500;</span><span>SHUFFLE</span></div>`;

  grid.querySelectorAll('.dial-card[data-idx]').forEach((el) => {
    el.addEventListener('click', () => playQueue(tracks, parseInt(el.dataset.idx, 10), 'Speed Dial'));
  });
  document.getElementById('dial-shuffle-tile')?.addEventListener('click', () => {
    state.store.shuffle = true;
    updateShuffleRepeatUI();
    playQueue([...tracks].sort(() => Math.random() - 0.5), 0, 'Speed Dial Shuffle');
  });
}

function renderCardGrid(containerId, tracks, label) {
  const el = document.getElementById(containerId);
  if (!tracks.length) {
    el.innerHTML = '<p class="muted">No tracks loaded yet.</p>';
    return;
  }
  el.innerHTML = tracks.map(
    (t, i) => `
    <div class="music-card" data-idx="${i}">
      <img src="${escapeHtml(t.thumbnail || 'icon.png')}" alt="" loading="lazy" />
      <div class="music-card-title">${escapeHtml(t.title)}</div>
      <div class="music-card-sub">${escapeHtml(t.artist)}</div>
    </div>`
  ).join('');

  el.querySelectorAll('.music-card').forEach((card) => {
    card.addEventListener('click', () => playQueue(tracks, parseInt(card.dataset.idx, 10), label));
    card.addEventListener('contextmenu', (e) => {
      e.preventDefault();
      openTrackMenu(tracks[parseInt(card.dataset.idx, 10)], e.clientX, e.clientY);
    });
  });
}

function renderTrackList(containerId, tracks, label) {
  const el = document.getElementById(containerId);
  if (!tracks.length) {
    el.innerHTML = '<p class="muted" style="padding:16px 4px;">No songs here yet. Search, like, or drag &amp; drop local audio files onto NexBeat.</p>';
    return;
  }
  el.innerHTML = tracks.map((t, i) => {
    const active = state.currentTrack?.id === t.id ? 'playing' : '';
    const liked = isLiked(t.id) ? 'liked' : '';
    return `
      <div class="track-row ${active}" data-idx="${i}">
        <img src="${escapeHtml(t.thumbnail || 'icon.png')}" alt="" loading="lazy" />
        <div class="track-row-info">
          <div class="track-row-title">${escapeHtml(t.title)}</div>
          <div class="track-row-artist">${escapeHtml(t.artist)}</div>
        </div>
        <span class="track-row-dur">${escapeHtml(t.duration || '--:--')}</span>
        <div class="track-row-actions">
          <button class="icon-btn ${liked}" data-action="like" data-idx="${i}" title="Like">${liked ? '♥' : '♡'}</button>
          <button class="icon-btn" data-action="download" data-idx="${i}" title="Download Offline">&#8595;</button>
          <button class="icon-btn" data-action="more" data-idx="${i}" title="More">&#8942;</button>
        </div>
      </div>`;
  }).join('');

  el.querySelectorAll('.track-row').forEach((row) => {
    row.addEventListener('click', (e) => {
      if (e.target.closest('button')) return;
      playQueue(tracks, parseInt(row.dataset.idx, 10), label);
    });
  });
  el.querySelectorAll('button[data-action="like"]').forEach((btn) => {
    btn.addEventListener('click', () => toggleLike(tracks[parseInt(btn.dataset.idx, 10)]));
  });
  el.querySelectorAll('button[data-action="download"]').forEach((btn) => {
    btn.addEventListener('click', () => handleDownload(tracks[parseInt(btn.dataset.idx, 10)]));
  });
  el.querySelectorAll('button[data-action="more"]').forEach((btn) => {
    btn.addEventListener('click', (e) => {
      e.stopPropagation();
      const rect = btn.getBoundingClientRect();
      openTrackMenu(tracks[parseInt(btn.dataset.idx, 10)], rect.right, rect.bottom);
    });
  });
}

function renderLibrary() {
  document.querySelectorAll('.lib-tab').forEach((b) => b.classList.toggle('active', b.dataset.tab === state.activeLibTab));
  const container = document.getElementById('library-track-list');

  if (state.activeLibTab === 'playlists') {
    const playlists = state.store.playlists || [];
    if (state.activePlaylistId) {
      const pl = playlists.find((p) => p.id === state.activePlaylistId);
      if (pl) {
        container.innerHTML = `
          <div class="section-header" style="margin-bottom:12px;">
            <div>
              <span class="section-eyebrow">PLAYLIST</span>
              <h2>${escapeHtml(pl.name)} (${pl.tracks.length})</h2>
            </div>
            <div style="display:flex;gap:8px;">
              <button id="btn-pl-playall" class="primary-btn">&#9654; Play All</button>
              <button id="btn-pl-back" class="ghost-btn">All Playlists</button>
              <button id="btn-pl-delete" class="ghost-btn">Delete</button>
            </div>
          </div>
          <div id="pl-inner-tracks" class="track-list"></div>`;
        document.getElementById('btn-pl-back').addEventListener('click', () => { state.activePlaylistId = null; renderLibrary(); });
        document.getElementById('btn-pl-playall').addEventListener('click', () => playQueue(pl.tracks, 0, pl.name));
        document.getElementById('btn-pl-delete').addEventListener('click', () => {
          state.store.playlists = state.store.playlists.filter((x) => x.id !== pl.id);
          state.activePlaylistId = null;
          saveStore();
          renderLibrary();
        });
        renderTrackList('pl-inner-tracks', pl.tracks, pl.name);
        return;
      }
      state.activePlaylistId = null;
    }

    if (!playlists.length) {
      container.innerHTML = '<p class="muted" style="padding:16px 4px;">No playlists yet. Click "+ New Playlist" to create one, then use the 3-dot menu on any song to add it.</p>';
      return;
    }
    container.innerHTML = `<div class="playlist-grid">${playlists.map((p) => `
      <div class="playlist-card" data-plid="${escapeHtml(p.id)}">
        <strong>${escapeHtml(p.name)}</strong>
        <span class="muted">${p.tracks.length} song${p.tracks.length === 1 ? '' : 's'}</span>
      </div>`).join('')}</div>`;
    container.querySelectorAll('.playlist-card').forEach((card) => {
      card.addEventListener('click', () => { state.activePlaylistId = card.dataset.plid; renderLibrary(); });
    });
    return;
  }

  state.activePlaylistId = null;
  const map = {
    liked: state.store.liked,
    downloads: state.store.downloads,
    history: state.store.history,
    local: state.store.localTracks,
  };
  renderTrackList('library-track-list', map[state.activeLibTab] || [], state.activeLibTab.toUpperCase());
}

function renderQueue() {
  const list = document.getElementById('queue-list');
  if (!state.queue.length) {
    list.innerHTML = '<p class="muted">Queue is empty.</p>';
    return;
  }
  list.innerHTML = state.queue.map((t, i) => `
    <div class="track-row ${i === state.currentIndex ? 'playing' : ''}" data-qidx="${i}">
      <img src="${escapeHtml(t.thumbnail || 'icon.png')}" alt="" />
      <div class="track-row-info">
        <div class="track-row-title">${escapeHtml(t.title)}</div>
        <div class="track-row-artist">${escapeHtml(t.artist)}</div>
      </div>
    </div>`).join('');
  list.querySelectorAll('.track-row').forEach((r) => {
    r.addEventListener('click', () => playTrackAt(parseInt(r.dataset.qidx, 10)));
  });
}

function renderSearchHistory() {
  const wrap = document.getElementById('search-history-wrap');
  const chips = document.getElementById('search-history-chips');
  const hist = state.store.searchHistory || [];
  if (!hist.length) {
    wrap.classList.add('hidden');
    return;
  }
  wrap.classList.remove('hidden');
  chips.innerHTML = hist.map((q) => `<button class="mood-chip" data-q="${escapeHtml(q)}">${escapeHtml(q)}</button>`).join('');
  chips.querySelectorAll('button').forEach((b) => {
    b.addEventListener('click', () => doSearch(b.dataset.q));
  });
}

const activeDownloads = new Set();
async function handleDownload(track) {
  if (!track) return;
  if (activeDownloads.has(track.id)) {
    showToast(`Already downloading "${track.title}"...`);
    return;
  }
  activeDownloads.add(track.id);
  const fpBtn = document.getElementById('btn-fp-download');
  if (state.currentTrack?.id === track.id && fpBtn) fpBtn.textContent = '↓ 0%';
  showToast(`Downloading "${track.title}" in background...`);
  try {
    const res = await window.nexbeat.downloadTrack(track);
    const saved = { ...track, localPath: res.savedPath };
    state.store.downloads = [saved, ...state.store.downloads.filter((d) => d.id !== track.id)];
    saveStore();
    if (state.currentTrack?.id === track.id && fpBtn) fpBtn.textContent = '✓ Saved';
    showToast(`Saved offline: ${track.title}`);
  } catch (err) {
    if (state.currentTrack?.id === track.id && fpBtn) fpBtn.textContent = '↓ Download';
    showToast(`Download failed: ${err.message || 'Unknown error'}`);
  } finally {
    activeDownloads.delete(track.id);
  }
}

async function loadHomeFeed(forceFresh = false) {
  if (state.isRefreshingHome) return;
  state.isRefreshingHome = true;
  const refreshBtn = document.getElementById('btn-refresh-home');
  if (refreshBtn) {
    refreshBtn.disabled = true;
    refreshBtn.textContent = 'Refreshing...';
  }
  if (!forceFresh) {
    document.getElementById('speed-dial-grid').innerHTML = '<p class="muted">Loading your Speed Dial...</p>';
  }
  try {
    const feed = await window.nexbeat.getHomeFeed(state.store.history, state.store.liked, forceFresh);
    renderSpeedDial(feed.speedDial || []);
    renderCardGrid('trending-grid', feed.trending || [], 'Trending Now');
    renderCardGrid('chill-grid', feed.chill || [], 'Ambient & Chill');
    if (forceFresh) showToast('Refreshed with new tracks!');
  } catch {
    if (!forceFresh) {
      document.getElementById('speed-dial-grid').innerHTML = '<p class="muted">Offline mode — drop local audio files or check your connection.</p>';
    } else {
      showToast('Could not refresh — check internet connection');
    }
  } finally {
    state.isRefreshingHome = false;
    if (refreshBtn) {
      refreshBtn.disabled = false;
      refreshBtn.textContent = 'Refresh';
    }
  }
}

async function handleMoodClick(mood) {
  if (state.activeMood === mood) {
    state.activeMood = null;
    document.querySelectorAll('#mood-bar .mood-chip').forEach((c) => c.classList.remove('active'));
    document.getElementById('mood-results-section').classList.add('hidden');
    document.getElementById('home-default-feed').classList.remove('hidden');
    return;
  }

  state.activeMood = mood;
  document.querySelectorAll('#mood-bar .mood-chip').forEach((c) => c.classList.toggle('active', c.dataset.mood === mood));
  document.getElementById('home-default-feed').classList.add('hidden');
  document.getElementById('mood-results-section').classList.remove('hidden');
  document.getElementById('mood-results-title').textContent = `${mood} · Top Tracks`;
  document.getElementById('mood-tracks-grid').innerHTML = `<p class="muted">Loading ${mood} tracks...</p>`;

  const res = await window.nexbeat.getMoodFeed(mood);
  renderCardGrid('mood-tracks-grid', res.tracks || [], `${mood} Mix`);
}

let searchReqId = 0;
async function doSearch(query) {
  const q = (query || '').trim();
  if (!q) return;
  const reqId = ++searchReqId;

  // Switch to Search view without re-triggering & slide down Full Player
  closeFullPlayer();
  document.querySelectorAll('.view').forEach((v) => v.classList.remove('active'));
  document.getElementById('view-search').classList.add('active');
  document.querySelectorAll('.nav-pill').forEach((b) => b.classList.toggle('active', b.dataset.view === 'search'));

  document.getElementById('top-search-input').value = q;
  document.getElementById('main-search-input').value = q;
  document.getElementById('search-suggestions').classList.add('hidden');
  document.getElementById('search-status').textContent = `Searching "${q}"...`;

  state.store.searchHistory = [q, ...(state.store.searchHistory || []).filter((x) => x.toLowerCase() !== q.toLowerCase())].slice(0, 10);
  saveStore();
  renderSearchHistory();

  try {
    const tracks = await window.nexbeat.searchSongs(q);
    if (reqId !== searchReqId) return;
    document.getElementById('search-status').textContent = tracks.length
      ? `Found ${tracks.length} playable tracks for "${q}"`
      : `No results found for "${q}"`;
    renderTrackList('search-results-list', tracks, `Search: ${q}`);
  } catch (err) {
    if (reqId !== searchReqId) return;
    document.getElementById('search-status').textContent = `Search error: ${err.message || 'Check internet connection'}`;
  }
}

let suggestTimer = null;
function handleLiveSuggest(val) {
  clearTimeout(suggestTimer);
  const q = (val || '').trim();
  const box = document.getElementById('search-suggestions');
  if (q.length < 2) {
    box.classList.add('hidden');
    return;
  }
  suggestTimer = setTimeout(async () => {
    const sugg = await window.nexbeat.getSearchSuggestions(q);
    if (!sugg.length) {
      box.classList.add('hidden');
      return;
    }
    box.classList.remove('hidden');
    box.innerHTML = sugg.map((s) => `<button class="mood-chip" data-s="${escapeHtml(s)}">${escapeHtml(s)}</button>`).join('');
    box.querySelectorAll('button').forEach((b) => {
      b.addEventListener('click', () => doSearch(b.dataset.s));
    });
  }, 260);
}

function updateShuffleRepeatUI() {
  for (const id of ['btn-shuffle', 'fp-btn-shuffle']) {
    document.getElementById(id)?.classList.toggle('active', state.store.shuffle);
  }
  const repActive = state.store.repeat !== 'off';
  for (const id of ['btn-repeat', 'fp-btn-repeat']) {
    const el = document.getElementById(id);
    if (el) {
      el.classList.toggle('active', repActive);
      el.title = `Repeat: ${state.store.repeat.toUpperCase()}`;
    }
  }
}

function addLocalTracksAndPlay(newTracks) {
  if (!newTracks || !newTracks.length) {
    showToast('No supported audio files found.');
    return;
  }
  const merged = [...newTracks, ...state.store.localTracks.filter((x) => !newTracks.some((n) => n.id === x.id))];
  state.store.localTracks = merged;
  saveStore();
  showToast(`Added ${newTracks.length} local track${newTracks.length > 1 ? 's' : ''}`);
  playQueue(newTracks, 0, 'Local Music');
}

async function boot() {
  initWaveform();
  window.addEventListener('click', (e) => {
    if (!e.target.closest('#context-menu') && !e.target.closest('[data-action="more"]') && !e.target.closest('#btn-fp-more')) {
      hideContextMenu();
    }
  });

  const platformInfo = await window.nexbeat.getPlatformInfo();
  const verLabel = `v${platformInfo.version}`;
  document.getElementById('about-version').textContent = verLabel;
  const changelogVer = document.getElementById('changelog-version');
  if (changelogVer) changelogVer.textContent = verLabel;
  if (platformInfo.platform === 'darwin') {
    document.getElementById('titlebar').classList.add('is-mac');
    document.getElementById('win-controls').classList.add('hidden');
    const badge = document.querySelector('.brand-badge');
    if (badge) badge.textContent = 'MAC';
  }

  const loaded = await window.nexbeat.loadStore();
  state.store = { ...state.store, ...loaded };
  audio.volume = state.store.volume ?? 0.85;
  document.getElementById('volume-slider').value = audio.volume;
  document.getElementById('crossfade-toggle').checked = !!state.store.crossfade;
  applyChristmasMode(state.store.christmasMode !== false);
  applyEqBands(state.store.eqBands || [0, 0, 0, 0, 0], state.store.eqPreset || 'Flat');
  applyPlaybackRate(state.store.playbackRate || 1.0);
  updateShuffleRepeatUI();
  updateCounts();

  // Window controls
  document.getElementById('btn-min').addEventListener('click', () => window.nexbeat.minimize());
  document.getElementById('btn-max').addEventListener('click', () => window.nexbeat.maximize());
  document.getElementById('btn-close').addEventListener('click', () => window.nexbeat.close());

  // Navigation
  document.querySelectorAll('.nav-pill').forEach((btn) => {
    btn.addEventListener('click', () => switchView(btn.dataset.view));
  });
  document.querySelectorAll('.quick-card').forEach((card) => {
    card.addEventListener('click', () => {
      state.activeLibTab = card.dataset.libtab;
      switchView('library');
    });
  });
  document.querySelectorAll('.lib-tab').forEach((tab) => {
    tab.addEventListener('click', () => {
      state.activeLibTab = tab.dataset.tab;
      renderLibrary();
    });
  });

  // Playlists modal
  document.getElementById('btn-new-playlist').addEventListener('click', () => {
    document.getElementById('playlist-name-input').value = '';
    document.getElementById('playlist-modal').classList.remove('hidden');
    document.getElementById('playlist-name-input').focus();
  });
  document.getElementById('btn-pl-cancel').addEventListener('click', () => {
    document.getElementById('playlist-modal').classList.add('hidden');
  });
  document.getElementById('btn-pl-create').addEventListener('click', () => {
    const name = document.getElementById('playlist-name-input').value.trim();
    if (!name) return;
    state.store.playlists = state.store.playlists || [];
    state.store.playlists.unshift({ id: `pl_${Date.now()}`, name, tracks: [] });
    saveStore();
    document.getElementById('playlist-modal').classList.add('hidden');
    state.activeLibTab = 'playlists';
    renderLibrary();
    showToast(`Created playlist "${name}"`);
  });

  // Moods
  document.querySelectorAll('#mood-bar .mood-chip').forEach((chip) => {
    chip.addEventListener('click', () => handleMoodClick(chip.dataset.mood));
  });
  document.getElementById('btn-clear-mood').addEventListener('click', () => handleMoodClick(state.activeMood));

  // Home actions
  document.getElementById('btn-refresh-home').addEventListener('click', () => loadHomeFeed(true));
  document.getElementById('btn-instant-mix').addEventListener('click', async () => {
    showToast('Building your 20+ song Instant Mix...');
    const mix = await window.nexbeat.buildInstantMix(state.store.history, state.store.liked);
    if (mix.length) {
      playQueue(mix, 0, 'Instant Mix · For You');
      showToast(`Playing ${mix.length}-song Instant Mix!`);
    } else {
      showToast('Could not build mix — check internet connection.');
    }
  });

  const pickLocal = async () => {
    const tracks = await window.nexbeat.pickLocalFiles();
    if (tracks.length) addLocalTracksAndPlay(tracks);
  };
  document.getElementById('btn-add-local-home').addEventListener('click', pickLocal);
  document.getElementById('btn-pick-local').addEventListener('click', pickLocal);
  document.getElementById('btn-open-downloads').addEventListener('click', () => window.nexbeat.openDownloadsFolder());

  // Search (both inputs synced + Enter + live debounce + suggestions!)
  let autoSearchTimer = null;
  const topInput = document.getElementById('top-search-input');
  const mainInput = document.getElementById('main-search-input');

  topInput.addEventListener('keydown', (e) => {
    if (e.key === 'Enter') {
      clearTimeout(autoSearchTimer);
      doSearch(topInput.value);
    }
  });
  topInput.addEventListener('input', () => {
    mainInput.value = topInput.value;
    clearTimeout(autoSearchTimer);
    if (topInput.value.trim().length >= 3) {
      autoSearchTimer = setTimeout(() => doSearch(topInput.value), 550);
    }
  });

  mainInput.addEventListener('keydown', (e) => {
    if (e.key === 'Enter') {
      clearTimeout(autoSearchTimer);
      doSearch(mainInput.value);
    }
  });
  mainInput.addEventListener('input', () => {
    topInput.value = mainInput.value;
    handleLiveSuggest(mainInput.value);
  });
  document.getElementById('btn-do-search').addEventListener('click', () => {
    doSearch(mainInput.value || topInput.value);
  });
  document.getElementById('btn-clear-search-history').addEventListener('click', () => {
    state.store.searchHistory = [];
    saveStore();
    renderSearchHistory();
  });

  // Playback controls
  document.getElementById('btn-play').addEventListener('click', togglePlayPause);
  document.getElementById('fp-btn-play').addEventListener('click', togglePlayPause);
  document.getElementById('btn-next').addEventListener('click', () => playNext(false));
  document.getElementById('fp-btn-next').addEventListener('click', () => playNext(false));
  document.getElementById('btn-prev').addEventListener('click', playPrev);
  document.getElementById('fp-btn-prev').addEventListener('click', playPrev);

  const toggleShuffle = () => {
    state.store.shuffle = !state.store.shuffle;
    updateShuffleRepeatUI();
    saveStore();
  };
  document.getElementById('btn-shuffle').addEventListener('click', toggleShuffle);
  document.getElementById('fp-btn-shuffle').addEventListener('click', toggleShuffle);

  const cycleRepeat = () => {
    const order = ['off', 'all', 'one'];
    state.store.repeat = order[(order.indexOf(state.store.repeat) + 1) % order.length];
    updateShuffleRepeatUI();
    saveStore();
    showToast(`Repeat: ${state.store.repeat.toUpperCase()}`);
  };
  document.getElementById('btn-repeat').addEventListener('click', cycleRepeat);
  document.getElementById('fp-btn-repeat').addEventListener('click', cycleRepeat);

  document.getElementById('btn-like-mini').addEventListener('click', () => toggleLike(state.currentTrack));
  document.getElementById('btn-fp-like').addEventListener('click', () => toggleLike(state.currentTrack));
  document.getElementById('btn-fp-download').addEventListener('click', () => handleDownload(state.currentTrack));
  document.getElementById('btn-fp-radio').addEventListener('click', async () => {
    if (!state.currentTrack) return;
    showToast(`Starting radio for "${state.currentTrack.title}"...`);
    const radio = await window.nexbeat.startRadio(state.currentTrack);
    if (radio.length) playQueue(radio, 0, `${state.currentTrack.title} Radio`);
  });
  document.getElementById('btn-fp-share').addEventListener('click', () => {
    if (!state.currentTrack) return;
    const url = state.currentTrack.source === 'youtube' ? `https://music.youtube.com/watch?v=${state.currentTrack.id}` : state.currentTrack.title;
    navigator.clipboard?.writeText(url).catch(() => {});
    showToast('Share link copied to clipboard!');
  });
  document.getElementById('btn-fp-speed').addEventListener('click', () => {
    const speeds = [0.75, 1.0, 1.25, 1.5, 2.0];
    const next = speeds[(speeds.indexOf(state.store.playbackRate) + 1) % speeds.length] || 1.0;
    applyPlaybackRate(next);
    showToast(`Playback speed: ${next}x`);
  });
  document.getElementById('btn-fp-more').addEventListener('click', (e) => {
    e.stopPropagation();
    const rect = e.currentTarget.getBoundingClientRect();
    openTrackMenu(state.currentTrack, rect.right, rect.bottom);
  });

  document.getElementById('volume-slider').addEventListener('input', (e) => {
    const v = parseFloat(e.target.value);
    audio.volume = v;
    state.store.volume = v;
    saveStore();
  });

  document.getElementById('mini-progress-track').addEventListener('click', (e) => {
    if (!audio.duration) return;
    const rect = e.currentTarget.getBoundingClientRect();
    audio.currentTime = ((e.clientX - rect.left) / rect.width) * audio.duration;
  });

  document.getElementById('mini-track-trigger').addEventListener('click', toggleFullPlayer);
  document.getElementById('btn-lyrics-open').addEventListener('click', toggleFullPlayer);
  document.getElementById('btn-fp-close').addEventListener('click', closeFullPlayer);

  document.getElementById('btn-queue-toggle').addEventListener('click', () => {
    document.getElementById('queue-drawer').classList.toggle('hidden');
    renderQueue();
  });
  document.getElementById('btn-queue-close').addEventListener('click', () => {
    document.getElementById('queue-drawer').classList.add('hidden');
  });

  // EQ & Playback Settings
  document.querySelectorAll('#eq-presets .mood-chip').forEach((btn) => {
    btn.addEventListener('click', () => applyEqBands(EQ_PRESETS[btn.dataset.preset] || [0, 0, 0, 0, 0], btn.dataset.preset));
  });
  document.querySelectorAll('#eq-sliders input').forEach((inp) => {
    inp.addEventListener('input', () => {
      const bands = [...document.querySelectorAll('#eq-sliders input')].map((x) => parseFloat(x.value));
      applyEqBands(bands, 'Custom');
    });
  });
  document.getElementById('speed-slider').addEventListener('input', (e) => applyPlaybackRate(parseFloat(e.target.value)));
  document.getElementById('sleep-timer-select').addEventListener('change', (e) => setSleepTimer(e.target.value));
  document.getElementById('crossfade-toggle').addEventListener('change', (e) => {
    state.store.crossfade = e.target.checked;
    saveStore();
    showToast(e.target.checked ? 'Smooth crossfade enabled' : 'Crossfade disabled');
  });
  document.getElementById('christmas-toggle')?.addEventListener('change', (e) => {
    applyChristmasMode(e.target.checked);
    saveStore();
    showToast(e.target.checked ? 'Christmas Snow & Santa enabled 🎄' : 'Christmas theme disabled');
  });

  // OS-Specific In-App Update Modal Helpers
  const showUpdateModal = (upd) => {
    state.pendingUpdate = upd;
    const osLabel = upd.platform === 'darwin' ? `macOS (${upd.arch})` : 'Windows PC';
    document.getElementById('upd-modal-title').textContent = `NexBeat v${upd.latestVersion} (${osLabel})`;
    document.getElementById('upd-modal-desc').textContent = `A new ${osLabel} installer (${upd.assetName}) is ready. Click below to download and install automatically.`;
    document.getElementById('upd-progress-wrap').classList.add('hidden');
    document.getElementById('btn-upd-install').disabled = false;
    document.getElementById('btn-upd-install').textContent = 'Download & Install';
    document.getElementById('update-modal').classList.remove('hidden');
  };

  document.getElementById('btn-upd-later')?.addEventListener('click', () => {
    document.getElementById('update-modal').classList.add('hidden');
  });

  document.getElementById('btn-upd-install')?.addEventListener('click', async () => {
    const upd = state.pendingUpdate;
    if (!upd || !upd.downloadUrl) return;
    const btn = document.getElementById('btn-upd-install');
    btn.disabled = true;
    btn.textContent = 'Downloading...';
    document.getElementById('upd-progress-wrap').classList.remove('hidden');
    try {
      await window.nexbeat.downloadUpdate(upd.downloadUrl, upd.assetName);
      btn.textContent = 'Installer Opened!';
      showToast('Update installer opened!');
      setTimeout(() => document.getElementById('update-modal').classList.add('hidden'), 1500);
    } catch (err) {
      btn.disabled = false;
      btn.textContent = 'Open on GitHub';
      window.nexbeat.openExternal(upd.releaseUrl);
    }
  });

  window.nexbeat.onUpdateProgress(({ pct }) => {
    const fill = document.getElementById('upd-progress-fill');
    const txt = document.getElementById('upd-progress-text');
    if (fill) fill.style.width = `${pct}%`;
    if (txt) txt.textContent = pct >= 100 ? 'Opening installer...' : `Downloading update... ${pct}%`;
  });

  // GitHub Updates & Developer Links
  document.getElementById('btn-github-profile')?.addEventListener('click', () => {
    window.nexbeat.openExternal('https://github.com/PandaSL2');
  });
  document.getElementById('btn-github-releases')?.addEventListener('click', () => {
    window.nexbeat.openExternal('https://github.com/PandaSL2/NexBeat/releases');
  });
  document.getElementById('btn-kofi-support')?.addEventListener('click', () => {
    window.nexbeat.openExternal('https://ko-fi.com/theekshanadinujaya');
  });
  document.getElementById('btn-check-update').addEventListener('click', async () => {
    const status = document.getElementById('update-status-text');
    status.textContent = 'Checking GitHub Releases for your OS...';
    const res = await window.nexbeat.checkUpdate();
    if (res.hasUpdate && res.downloadUrl) {
      status.innerHTML = `New version <strong>v${escapeHtml(res.latestVersion)}</strong> (${escapeHtml(res.assetName)}) is available!`;
      showUpdateModal(res);
    } else {
      status.textContent = `You're up to date on NexBeat v${res.currentVersion}.`;
    }
  });

  // Automatic silent OS-specific update check 2.5s after launch
  setTimeout(async () => {
    try {
      const res = await window.nexbeat.checkUpdate();
      if (res.hasUpdate && res.downloadUrl) {
        showUpdateModal(res);
      }
    } catch {}
  }, 2500);

  // Guard audio element errors cleanly without crashing UI
  audio.addEventListener('error', () => {
    updatePlayButtons(false);
  });

  // Audio events
  audio.addEventListener('play', () => updatePlayButtons(true));
  audio.addEventListener('pause', () => updatePlayButtons(false));
  audio.addEventListener('ended', () => playNext(true));
  audio.addEventListener('timeupdate', () => {
    const curr = audio.currentTime || 0;
    const dur = audio.duration || 0;
    const ratio = dur > 0 ? Math.min(1, curr / dur) : 0;

    document.getElementById('mini-progress-fill').style.width = `${ratio * 100}%`;
    document.getElementById('mini-ring-arc').style.strokeDashoffset = String(132 * (1 - ratio));
    document.getElementById('mini-time').textContent = `${fmtTime(curr)} / ${fmtTime(dur)}`;
    document.getElementById('fp-time-curr').textContent = fmtTime(curr);
    document.getElementById('fp-time-dur').textContent = fmtTime(dur);

    const bars = document.querySelectorAll('#waveform-seekbar .wf-bar');
    const litCount = Math.round(ratio * bars.length);
    bars.forEach((b, i) => b.classList.toggle('played', i < litCount));

    syncLyricsToTime(curr);
  });

  // Global Media Keys & Keyboard Shortcuts
  window.nexbeat.onMediaKey((action) => {
    if (action === 'playpause') togglePlayPause();
    else if (action === 'next') playNext(false);
    else if (action === 'prev') playPrev();
    else if (action === 'stop') audio.pause();
  });

  window.addEventListener('keydown', (e) => {
    const inInput = ['INPUT', 'TEXTAREA', 'SELECT'].includes(document.activeElement?.tagName);
    if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'f') {
      e.preventDefault();
      switchView('search');
      mainInput.focus();
      return;
    }
    if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'l') {
      e.preventDefault();
      toggleFullPlayer();
      return;
    }
    if (inInput) return;
    if (e.code === 'Space') {
      e.preventDefault();
      togglePlayPause();
    } else if (e.key === 'ArrowRight') {
      audio.currentTime = Math.min(audio.duration || 0, audio.currentTime + 5);
    } else if (e.key === 'ArrowLeft') {
      audio.currentTime = Math.max(0, audio.currentTime - 5);
    }
  });

  // Global Drag & Drop
  let dragDepth = 0;
  const overlay = document.getElementById('drop-overlay');
  window.addEventListener('dragenter', (e) => {
    e.preventDefault();
    dragDepth++;
    overlay.classList.remove('hidden');
  });
  window.addEventListener('dragover', (e) => e.preventDefault());
  window.addEventListener('dragleave', () => {
    dragDepth = Math.max(0, dragDepth - 1);
    if (dragDepth === 0) overlay.classList.add('hidden');
  });
  window.addEventListener('drop', async (e) => {
    e.preventDefault();
    dragDepth = 0;
    overlay.classList.add('hidden');
    const files = Array.from(e.dataTransfer?.files || []);
    const paths = files.map((f) => window.nexbeat.getPathForFile(f)).filter(Boolean);
    if (paths.length) {
      const scanned = await window.nexbeat.scanPaths(paths);
      addLocalTracksAndPlay(scanned);
    }
  });

  // Live background download progress
  window.nexbeat.onDownloadProgress(({ id, pct }) => {
    const fpBtn = document.getElementById('btn-fp-download');
    if (state.currentTrack?.id === id && fpBtn) {
      fpBtn.textContent = pct >= 100 ? '✓ Saved' : `↓ ${pct}%`;
    }
  });

  loadHomeFeed();
}

boot();
