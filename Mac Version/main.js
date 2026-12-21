/*
 * NexBeat Desktop - macOS Edition (Electron Main Process)
 * Native macOS hiddenInset traffic-light titlebar, native Menu Bar,
 * Dock reopen behavior, Drag & Drop, Media Keys, and local Range proxy.
 */

const { app, BrowserWindow, ipcMain, dialog, shell, globalShortcut, Menu } = require('electron');
const path = require('path');
const fs = require('fs');
const engine = require('./engine');

const APP_VERSION = require('./package.json').version;
let mainWindow = null;
let proxyServer = null;
let proxyPort = 0;

// Prevent unhandled socket/stream exceptions from crashing the desktop app
process.on('uncaughtException', (err) => {
  console.error('[NexBeat Mac] Handled uncaughtException:', err && err.message ? err.message : err);
});
process.on('unhandledRejection', (reason) => {
  console.error('[NexBeat Mac] Handled unhandledRejection:', reason);
});

// Keep memory usage low and smooth
app.commandLine.appendSwitch('js-flags', '--max-old-space-size=256');

function getStorePath() {
  return path.join(app.getPath('userData'), 'nexbeat-data.json');
}

function getDownloadsDir() {
  return path.join(app.getPath('music'), 'NexBeat Downloads');
}

function loadStore() {
  try {
    const p = getStorePath();
    if (fs.existsSync(p)) {
      const data = JSON.parse(fs.readFileSync(p, 'utf8'));
      (data.downloads || []).forEach(engine.registerLocalTrack);
      (data.localTracks || []).forEach(engine.registerLocalTrack);
      return data;
    }
  } catch {}
  return {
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
  };
}

let saveTimer = null;
function saveStore(data) {
  clearTimeout(saveTimer);
  saveTimer = setTimeout(() => {
    fs.promises.writeFile(getStorePath(), JSON.stringify(data, null, 2), 'utf8').catch(() => {});
  }, 180);
}

function buildMacMenu() {
  const template = [
    {
      label: app.name,
      submenu: [
        { role: 'about' },
        { type: 'separator' },
        { role: 'hide' },
        { role: 'hideOthers' },
        { role: 'unhide' },
        { type: 'separator' },
        { role: 'quit' },
      ],
    },
    {
      label: 'Edit',
      submenu: [
        { role: 'undo' },
        { role: 'redo' },
        { type: 'separator' },
        { role: 'cut' },
        { role: 'copy' },
        { role: 'paste' },
        { role: 'selectAll' },
      ],
    },
    {
      label: 'Playback',
      submenu: [
        { label: 'Play / Pause', accelerator: 'Space', click: () => mainWindow?.webContents.send('media:key', 'playpause') },
        { label: 'Next Track', accelerator: 'Cmd+Right', click: () => mainWindow?.webContents.send('media:key', 'next') },
        { label: 'Previous Track', accelerator: 'Cmd+Left', click: () => mainWindow?.webContents.send('media:key', 'prev') },
      ],
    },
    {
      label: 'Window',
      submenu: [
        { role: 'minimize' },
        { role: 'zoom' },
        { type: 'separator' },
        { role: 'front' },
      ],
    },
    {
      label: 'Help',
      submenu: [
        { label: 'NexBeat Releases on GitHub', click: () => shell.openExternal('https://github.com/PandaSL2/NexBeat/releases') },
      ],
    },
  ];
  Menu.setApplicationMenu(Menu.buildFromTemplate(template));
}

function createWindow() {
  mainWindow = new BrowserWindow({
    width: 1220,
    height: 780,
    minWidth: 420,
    minHeight: 620,
    backgroundColor: '#070F0B',
    titleBarStyle: 'hiddenInset',
    trafficLightPosition: { x: 16, y: 18 },
    vibrancy: 'under-window',
    visualEffectState: 'active',
    icon: path.join(__dirname, 'build', 'icon.png'),
    show: false,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: false,
      spellcheck: false,
    },
  });

  mainWindow.loadFile(path.join(__dirname, 'renderer', 'index.html'));
  mainWindow.once('ready-to-show', () => mainWindow.show());
  mainWindow.on('closed', () => { mainWindow = null; });
}

app.whenReady().then(async () => {
  const started = await engine.startAudioProxyServer();
  proxyServer = started.server;
  proxyPort = started.port;

  buildMacMenu();
  createWindow();

  try {
    globalShortcut.register('MediaPlayPause', () => mainWindow?.webContents.send('media:key', 'playpause'));
    globalShortcut.register('MediaNextTrack', () => mainWindow?.webContents.send('media:key', 'next'));
    globalShortcut.register('MediaPreviousTrack', () => mainWindow?.webContents.send('media:key', 'prev'));
  } catch {}
});

app.on('activate', () => {
  if (BrowserWindow.getAllWindows().length === 0) createWindow();
});

app.on('will-quit', () => {
  globalShortcut.unregisterAll();
  if (proxyServer) {
    try { proxyServer.close(); } catch {}
  }
});

app.on('window-all-closed', () => {
  if (process.platform !== 'darwin') app.quit();
});

// IPC Handlers
ipcMain.on('window:minimize', () => mainWindow?.minimize());
ipcMain.on('window:maximize', () => {
  if (!mainWindow) return;
  if (mainWindow.isMaximized()) mainWindow.unmaximize();
  else mainWindow.maximize();
});
ipcMain.on('window:close', () => mainWindow?.close());
ipcMain.handle('window:platform', () => ({ platform: process.platform, version: APP_VERSION, proxyPort }));

ipcMain.handle('store:load', () => loadStore());
ipcMain.handle('store:save', (_e, data) => { saveStore(data); return true; });

ipcMain.handle('music:home', async (_e, { history, liked, forceFresh }) => engine.getHomeFeed(history, liked, !!forceFresh));
ipcMain.handle('music:mood', async (_e, mood) => engine.getMoodFeed(mood));
ipcMain.handle('music:search', async (_e, query) => engine.searchSongs(query, 28));
ipcMain.handle('music:suggestions', async (_e, query) => engine.getSearchSuggestions(query));
ipcMain.handle('music:startRadio', async (_e, track) => engine.startRadioForTrack(track));
ipcMain.handle('music:instantMix', async (_e, { history, liked }) => engine.buildInstantMix(history, liked));
ipcMain.handle('music:lyrics', async (_e, { title, artist, durationSec, videoId }) => engine.getLyrics(title, artist, durationSec, videoId));

ipcMain.handle('music:streamUrl', async (_e, track) => {
  if (!track) throw new Error('No track provided');
  if (track.source === 'local' || (track.localPath && fs.existsSync(track.localPath))) {
    engine.registerLocalTrack(track);
    return `http://127.0.0.1:${proxyPort}/local?id=${encodeURIComponent(track.id)}`;
  }
  if (track.directUrl) return track.directUrl;
  await engine.resolveStreamUrl(track.id);
  return `http://127.0.0.1:${proxyPort}/stream?id=${encodeURIComponent(track.id)}`;
});

ipcMain.handle('music:download', async (_e, track) => {
  const savedPath = await engine.downloadTrack(track, getDownloadsDir(), (pct) => {
    mainWindow?.webContents.send('download:progress', { id: track.id, title: track.title, pct });
  });
  return { savedPath, downloadsDir: getDownloadsDir() };
});

ipcMain.handle('music:scanPaths', (_e, pathsList) => engine.scanLocalPaths(pathsList));

ipcMain.handle('music:pickLocalFiles', async () => {
  const result = await dialog.showOpenDialog(mainWindow, {
    title: 'Add Local Music Files to NexBeat',
    properties: ['openFile', 'multiSelections'],
    filters: [{ name: 'Audio Files', extensions: ['mp3', 'flac', 'wav', 'm4a', 'ogg', 'opus', 'aac', 'webm'] }],
  });
  if (result.canceled || !result.filePaths.length) return [];
  return engine.scanLocalPaths(result.filePaths);
});

ipcMain.handle('app:openExternal', (_e, url) => {
  if (url && /^https?:\/\//i.test(url)) shell.openExternal(url);
});

ipcMain.handle('app:openDownloadsFolder', () => {
  const dir = getDownloadsDir();
  fs.mkdirSync(dir, { recursive: true });
  shell.openPath(dir);
});

ipcMain.handle('app:checkUpdate', async () => engine.checkLatestRelease(APP_VERSION, process.platform, process.arch));

ipcMain.handle('app:downloadUpdate', async (_e, { downloadUrl, assetName }) => {
  const targetDir = app.getPath('downloads');
  const savedPath = await engine.downloadInstallerFile(downloadUrl, assetName, targetDir, (pct) => {
    mainWindow?.webContents.send('update:progress', { pct, assetName });
  });
  await shell.openPath(savedPath);
  return { savedPath };
});
