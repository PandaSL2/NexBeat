const { contextBridge, ipcRenderer, webUtils } = require('electron');

contextBridge.exposeInMainWorld('nexbeat', {
  // Window controls
  minimize: () => ipcRenderer.send('window:minimize'),
  maximize: () => ipcRenderer.send('window:maximize'),
  close: () => ipcRenderer.send('window:close'),
  getPlatformInfo: () => ipcRenderer.invoke('window:platform'),
  onMaximizedChange: (cb) => ipcRenderer.on('window:maximized', (_e, val) => cb(val)),
  onMediaKey: (cb) => ipcRenderer.on('media:key', (_e, action) => cb(action)),

  // Persistence
  loadStore: () => ipcRenderer.invoke('store:load'),
  saveStore: (data) => ipcRenderer.invoke('store:save', data),

  // Music engine
  getHomeFeed: (history, liked, forceFresh = false) => ipcRenderer.invoke('music:home', { history, liked, forceFresh }),
  getMoodFeed: (mood) => ipcRenderer.invoke('music:mood', mood),
  searchSongs: (query) => ipcRenderer.invoke('music:search', query),
  getSearchSuggestions: (query) => ipcRenderer.invoke('music:suggestions', query),
  startRadio: (track) => ipcRenderer.invoke('music:startRadio', track),
  buildInstantMix: (history, liked) => ipcRenderer.invoke('music:instantMix', { history, liked }),
  getLyrics: (title, artist, durationSec, videoId) => ipcRenderer.invoke('music:lyrics', { title, artist, durationSec, videoId }),
  getStreamUrl: (track) => ipcRenderer.invoke('music:streamUrl', track),
  downloadTrack: (track) => ipcRenderer.invoke('music:download', track),
  onDownloadProgress: (cb) => ipcRenderer.on('download:progress', (_e, info) => cb(info)),

  // Local Drag & Drop & File Picker
  getPathForFile: (file) => {
    try {
      return webUtils.getPathForFile(file);
    } catch {
      return file.path || '';
    }
  },
  scanPaths: (pathsList) => ipcRenderer.invoke('music:scanPaths', pathsList),
  pickLocalFiles: () => ipcRenderer.invoke('music:pickLocalFiles'),

  // System & Updates
  openExternal: (url) => ipcRenderer.invoke('app:openExternal', url),
  openDownloadsFolder: () => ipcRenderer.invoke('app:openDownloadsFolder'),
  checkUpdate: () => ipcRenderer.invoke('app:checkUpdate'),
  downloadUpdate: (downloadUrl, assetName) => ipcRenderer.invoke('app:downloadUpdate', { downloadUrl, assetName }),
  onUpdateProgress: (cb) => ipcRenderer.on('update:progress', (_e, info) => cb(info)),
});
