const http = require('http');
const fs = require('fs');
const path = require('path');
const { spawn } = require('child_process');

const ROOT = __dirname;
const PORT = 3000;
const clients = new Set();

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.ico': 'image/x-icon',
};

const LIVE_RELOAD_SCRIPT = `<script>(function(){try{const es=new EventSource('/__livereload');es.onmessage=()=>{location.reload();};}catch(e){}})();</script>`;

function notifyReload() {
  for (const res of clients) {
    try { res.write('data: reload\n\n'); } catch {}
  }
}

let reloadTimer = null;
function scheduleReload() {
  clearTimeout(reloadTimer);
  reloadTimer = setTimeout(notifyReload, 250);
}

for (const target of ['index.html', 'manifest.json', 'data']) {
  const full = path.join(ROOT, target);
  if (fs.existsSync(full)) {
    try { fs.watch(full, { persistent: true }, scheduleReload); } catch {}
  }
}

// Run collect.ps1 every 5 minutes automatically
setInterval(() => {
  const p = spawn('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(ROOT, 'collect.ps1'), '-MaxOgFetchPerRun', '10'], {
    stdio: 'ignore',
    windowsHide: true,
  });
  p.on('exit', () => scheduleReload());
}, 5 * 60 * 1000);

const server = http.createServer((req, res) => {
  const reqPath = (req.url || '/').split('?')[0];
  if (reqPath === '/__livereload') {
    res.writeHead(200, {
      'Content-Type': 'text/event-stream',
      'Cache-Control': 'no-cache',
      Connection: 'keep-alive',
    });
    res.write('retry: 1000\n\n');
    clients.add(res);
    req.on('close', () => clients.delete(res));
    return;
  }

  let filePath = path.join(ROOT, reqPath === '/' ? 'index.html' : reqPath);
  if (!filePath.startsWith(ROOT)) { res.writeHead(403); res.end('Forbidden'); return; }

  fs.readFile(filePath, (err, data) => {
    if (err) {
      res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
      res.end('Not Found');
      return;
    }
    const ext = path.extname(filePath).toLowerCase();
    res.writeHead(200, {
      'Content-Type': MIME[ext] || 'application/octet-stream',
      'Cache-Control': 'no-store',
    });
    if (ext === '.html') {
      const html = data.toString('utf8').replace('</body>', `${LIVE_RELOAD_SCRIPT}</body>`);
      res.end(html);
    } else {
      res.end(data);
    }
  });
});

server.listen(PORT, '127.0.0.1', () => {
  console.log(`[체킹 뉴스데스크] 로컬 미리보기 서버 실행 중: http://localhost:${PORT}/ (라이브 리로드 + 5분 자동 수집)`);
});
