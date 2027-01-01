
const {
  app,
  BrowserWindow,
  shell,
  dialog
} = require('electron');

const path = require('path');
const { autoUpdater } = require('electron-updater');

let mainWindow;
let updateCheckStarted = false;

autoUpdater.autoDownload = true;
autoUpdater.autoInstallOnAppQuit = true;

function createWindow() {
  mainWindow = new BrowserWindow({
    width: 1440,
    height: 940,
    minWidth: 900,
    minHeight: 650,
    title: 'نور الهداية',
    icon: path.join(__dirname, 'nour-alhidaya.ico'),
    autoHideMenuBar: true,
    webPreferences: {
      contextIsolation: true,
      nodeIntegration: false,
      autoplayPolicy: 'no-user-gesture-required'
    }
  });

  const filter = {
    urls: [
      'https://www.youtube.com/*',
      'https://youtube.com/*',
      'https://www.youtube-nocookie.com/*',
      'https://youtube-nocookie.com/*',
      'https://*.googlevideo.com/*'
    ]
  };

  mainWindow.webContents.session.webRequest.onBeforeSendHeaders(
    filter,
    (details, callback) => {
      const headers = { ...details.requestHeaders };
      headers['Referer'] = 'https://nour-alhidaya-dz.netlify.app/';
      callback({ requestHeaders: headers });
    }
  );

  mainWindow.loadFile(path.join(__dirname, 'index.html'));

  mainWindow.webContents.setWindowOpenHandler(({ url }) => {
    if (url.startsWith('https://') || url.startsWith('http://')) {
      shell.openExternal(url);
      return { action: 'deny' };
    }

    return { action: 'allow' };
  });

  mainWindow.on('closed', () => {
    mainWindow = null;
  });
}

function setupAutoUpdater() {
  if (!app.isPackaged || updateCheckStarted) return;

  updateCheckStarted = true;

  autoUpdater.on('checking-for-update', () => {
    console.log('نور الهداية: جاري البحث عن تحديث...');
  });

  autoUpdater.on('update-available', (info) => {
    console.log('تم العثور على تحديث:', info.version);
  });

  autoUpdater.on('update-not-available', () => {
    console.log('نور الهداية محدّث إلى آخر إصدار.');
  });

  autoUpdater.on('download-progress', (progress) => {
    console.log(
      `تحميل التحديث: ${Math.round(progress.percent)}%`
    );
  });

  autoUpdater.on('update-downloaded', async (info) => {
    const result = await dialog.showMessageBox({
      type: 'info',
      title: 'تحديث نور الهداية',
      message: 'تم تحميل إصدار جديد من نور الهداية.',
      detail: `الإصدار الجديد: ${info.version}\nهل تريد إعادة تشغيل البرنامج وتثبيت التحديث الآن؟`,
      buttons: ['تثبيت وإعادة التشغيل', 'لاحقاً'],
      defaultId: 0,
      cancelId: 1
    });

    if (result.response === 0) {
      autoUpdater.quitAndInstall();
    }
  });

  autoUpdater.on('error', (error) => {
    console.error('خطأ في التحديث التلقائي:', error.message);
  });

  autoUpdater.checkForUpdates().catch((error) => {
    console.error('تعذر فحص التحديثات:', error.message);
  });
}

app.whenReady().then(() => {
  createWindow();

  setupAutoUpdater();

  app.on('activate', () => {
    if (BrowserWindow.getAllWindows().length === 0) {
      createWindow();
    }
  });
});

app.on('window-all-closed', () => {
  if (process.platform !== 'darwin') {
    app.quit();
  }
});
