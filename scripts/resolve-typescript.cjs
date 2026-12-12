'use strict';

const fs = require('node:fs');
const path = require('node:path');

const RELATIVE_TS = path.join(
  'tools', 'hvigor', 'hvigor', 'node_modules', 'typescript', 'lib', 'typescript.js'
);

function findDevEcoContentsCandidates() {
  const candidates = [];
  if (process.env.DEVECO_ROOT) {
    candidates.push(process.env.DEVECO_ROOT);
  }
  candidates.push(
    '/Applications/DevEco-Studio.app/Contents',
    '/Applications/DevEco-Studio-26-Beta.app/Contents'
  );
  if (fs.existsSync('/Volumes')) {
    try {
      for (const vol of fs.readdirSync('/Volumes')) {
        const appsDir = path.join('/Volumes', vol, 'Applications');
        if (!fs.existsSync(appsDir)) continue;
        for (const entry of fs.readdirSync(appsDir)) {
          if (/^DevEco-Studio.*\.app$/.test(entry)) {
            candidates.push(path.join(appsDir, entry, 'Contents'));
          }
        }
      }
    } catch (_) {
      // Ignore unreadable mount points.
    }
  }
  return candidates;
}

function resolveTypeScript() {
  if (process.env.VPN_TYPESCRIPT_PATH && fs.existsSync(process.env.VPN_TYPESCRIPT_PATH)) {
    return require(process.env.VPN_TYPESCRIPT_PATH);
  }
  for (const contentsDir of findDevEcoContentsCandidates()) {
    const tsPath = path.join(contentsDir, RELATIVE_TS);
    if (fs.existsSync(tsPath)) {
      return require(tsPath);
    }
  }
  try {
    return require('typescript');
  } catch (_) {
    throw new Error(
      'Unable to locate TypeScript compiler. Set VPN_TYPESCRIPT_PATH or DEVECO_ROOT.'
    );
  }
}

module.exports = resolveTypeScript();
