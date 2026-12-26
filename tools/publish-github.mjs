#!/usr/bin/env node
// 一键发布：建仓库 → 上传全部文件 → 触发 Actions → 等构建 → 下载 .deb
// 用法：GITHUB_TOKEN=xxx node tools/publish-github.mjs [仓库名]
// 令牌需要权限：repo（经典）或 Contents/Administration/Actions/Workflows 读写（细粒度）

import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';
import { fileURLToPath } from 'node:url';

const TOKEN = process.env.GITHUB_TOKEN || process.env.GH_TOKEN || '';
if (!TOKEN) {
  console.error('缺少 GITHUB_TOKEN 环境变量');
  process.exit(1);
}

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const REPO_NAME = process.argv[2] || 'CMCCLedger';
const API = 'https://api.github.com';

const headers = {
  Authorization: `Bearer ${TOKEN}`,
  Accept: 'application/vnd.github+json',
  'X-GitHub-Api-Version': '2022-11-28',
  'User-Agent': 'CMCCLedger-publisher',
};

async function api(method, url, body) {
  const res = await fetch(url.startsWith('http') ? url : API + url, {
    method,
    headers: body ? { ...headers, 'Content-Type': 'application/json' } : headers,
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  let data = null;
  try { data = text ? JSON.parse(text) : null; } catch { data = text; }
  if (!res.ok) {
    const err = new Error(`${method} ${url} -> ${res.status}: ${text.slice(0, 300)}`);
    err.status = res.status;
    err.data = data;
    throw err;
  }
  return data;
}

const SKIP_DIRS = new Set(['.git', '.theos', 'packages', 'out', 'node_modules']);
const SKIP_FILES = new Set(['.DS_Store']);

function collectFiles(dir, base = '') {
  const out = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const rel = base ? `${base}/${entry.name}` : entry.name;
    if (entry.isDirectory()) {
      if (SKIP_DIRS.has(entry.name)) continue;
      out.push(...collectFiles(path.join(dir, entry.name), rel));
    } else {
      if (SKIP_FILES.has(entry.name)) continue;
      if (rel === 'tools/capture-check.js') continue; // 自检产物，不入库
      out.push(rel);
    }
  }
  return out;
}

async function main() {
  const me = await api('GET', '/user');
  const owner = me.login;
  console.log(`登录身份：${owner}`);

  // 1. 建仓库（已存在则复用）
  let repo;
  try {
    repo = await api('POST', '/user/repos', {
      name: REPO_NAME,
      private: false,
      auto_init: false,
      description: '中国移动话费券/流量领取账本（越狱 iOS App）',
    });
    console.log(`已新建仓库：${repo.full_name}`);
  } catch (e) {
    if (e.status !== 422) throw e;
    repo = await api('GET', `/repos/${owner}/${REPO_NAME}`);
    console.log(`仓库已存在，复用：${repo.full_name}`);
  }

  // 2. 空仓库无法直接建 blob：先用 Contents API 初始化一个提交
  let existingSha = null;
  try {
    const ref = await api('GET', `/repos/${owner}/${REPO_NAME}/git/ref/heads/main`);
    existingSha = ref.object.sha;
  } catch { /* 空仓库 */ }
  if (!existingSha) {
    try {
      await api('PUT', `/repos/${owner}/${REPO_NAME}/contents/.init`, {
        message: 'init',
        content: Buffer.from('CMCCLedger\n').toString('base64'),
      });
      console.log('已初始化仓库');
      const ref = await api('GET', `/repos/${owner}/${REPO_NAME}/git/ref/heads/main`);
      existingSha = ref.object.sha;
    } catch (e) {
      console.log('初始化仓库失败（可能已存在分支）：', e.message);
    }
  }

  // 3. 上传全部文件（Git Data API，单次提交）
  const files = collectFiles(ROOT);
  console.log(`待上传 ${files.length} 个文件`);

  const tree = [];
  for (const rel of files) {
    const content = fs.readFileSync(path.join(ROOT, rel));
    const blob = await api('POST', `/repos/${owner}/${REPO_NAME}/git/blobs`, {
      content: content.toString('base64'),
      encoding: 'base64',
    });
    tree.push({ path: rel, mode: '100644', type: 'blob', sha: blob.sha });
  }

  const treeRes = await api('POST', `/repos/${owner}/${REPO_NAME}/git/trees`, { tree });

  // 已有分支时取父提交
  let parents = [];
  if (existingSha) {
    parents = [existingSha];
  }

  const commit = await api('POST', `/repos/${owner}/${REPO_NAME}/git/commits`, {
    message: 'CMCCLedger: 首次提交（含 GitHub Actions 构建）',
    tree: treeRes.sha,
    parents,
  });

  if (existingSha) {
    await api('PATCH', `/repos/${owner}/${REPO_NAME}/git/refs/heads/main`, { sha: commit.sha, force: true });
  } else {
    await api('POST', `/repos/${owner}/${REPO_NAME}/git/refs`, { ref: 'refs/heads/main', sha: commit.sha });
  }
  console.log(`已推送提交 ${commit.sha.slice(0, 7)}`);

  // 3. 触发 Actions
  await api('POST', `/repos/${owner}/${REPO_NAME}/actions/workflows/build.yml/dispatches`, { ref: 'main' });
  console.log('已触发 Actions 构建，等待运行...');

  // 4. 轮询运行结果
  let run = null;
  for (let i = 0; i < 60; i++) {
    await new Promise((r) => setTimeout(r, 10000));
    const runs = await api('GET', `/repos/${owner}/${REPO_NAME}/actions/runs?branch=main&per_page=5`);
    run = runs.workflow_runs.find((r) => r.name === 'Build CMCCLedger') || runs.workflow_runs[0];
    if (run && run.status === 'completed') break;
    process.stdout.write(`  ${run ? run.status : 'queued'}...\n`);
  }
  if (!run || run.status !== 'completed') {
    console.error('构建超时，请到 Actions 页面查看');
    process.exit(2);
  }
  console.log(`构建结束：${run.conclusion}  ${run.html_url}`);
  if (run.conclusion !== 'success') {
    console.error('构建失败，请查看上面的日志链接');
    process.exit(3);
  }

  // 5. 下载 artifact
  const artifacts = await api('GET', `/repos/${owner}/${REPO_NAME}/actions/runs/${run.id}/artifacts`);
  const artifact = artifacts.artifacts[0];
  if (!artifact) {
    console.error('没有找到 artifact');
    process.exit(4);
  }
  const dl = await fetch(artifact.archive_download_url, {
    headers: { Authorization: `Bearer ${TOKEN}`, 'User-Agent': headers['User-Agent'] },
    redirect: 'follow',
  });
  if (!dl.ok) {
    console.error(`artifact 下载失败：${dl.status} ${dl.statusText}`);
    console.error(`可手动下载：${run.html_url}`);
    process.exit(5);
  }
  const zipBuf = Buffer.from(await dl.arrayBuffer());
  const outDir = path.join(ROOT, 'out');
  fs.mkdirSync(outDir, { recursive: true });
  const zipPath = path.join(outDir, 'CMCCLedger-deb.zip');
  fs.writeFileSync(zipPath, zipBuf);
  console.log(`已下载 artifact：${zipPath} (${zipBuf.length} 字节)`);

  // 6. 解压 zip（只取 .deb）
  const entries = extractZip(zipBuf);
  for (const [name, data] of Object.entries(entries)) {
    if (name.endsWith('.deb')) {
      const target = path.join(outDir, path.basename(name));
      fs.writeFileSync(target, data);
      console.log(`已解出：${target}`);
    }
  }
}

/// 最小 zip 解析：读中央目录，支持 stored(0) 与 deflate(8)。
function extractZip(buf) {
  const out = {};
  const eocdSig = 0x06054b50;
  let eocd = -1;
  for (let i = buf.length - 22; i >= 0 && i > buf.length - 65557; i--) {
    if (buf.readUInt32LE(i) === eocdSig) { eocd = i; break; }
  }
  if (eocd < 0) return out;
  const count = buf.readUInt16LE(eocd + 10);
  let ptr = buf.readUInt32LE(eocd + 16);
  for (let n = 0; n < count; n++) {
    if (buf.readUInt32LE(ptr) !== 0x02014b50) break;
    const method = buf.readUInt16LE(ptr + 10);
    const compSize = buf.readUInt32LE(ptr + 20);
    const nameLen = buf.readUInt16LE(ptr + 28);
    const extraLen = buf.readUInt16LE(ptr + 30);
    const commentLen = buf.readUInt16LE(ptr + 32);
    const localOffset = buf.readUInt32LE(ptr + 42);
    const name = buf.toString('utf8', ptr + 46, ptr + 46 + nameLen);
    const localNameLen = buf.readUInt16LE(localOffset + 26);
    const localExtraLen = buf.readUInt16LE(localOffset + 28);
    const dataStart = localOffset + 30 + localNameLen + localExtraLen;
    const compressed = buf.subarray(dataStart, dataStart + compSize);
    try {
      out[name] = method === 0 ? Buffer.from(compressed)
                : method === 8 ? zlib.inflateRawSync(compressed)
                : Buffer.alloc(0);
    } catch { /* 跳过坏条目 */ }
    ptr += 46 + nameLen + extraLen + commentLen;
  }
  return out;
}

main().catch((e) => {
  console.error('失败：', e.message);
  process.exit(1);
});
