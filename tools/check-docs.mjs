#!/usr/bin/env node
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const errors = [];
const warnings = [];

const checkFiles = [
  'AGENTS.md',
  'docs/requirements.md',
  'docs/ai/STATE.md',
  'docs/ai/CHANGELOG.md',
  'docs/command-failure-playbook.md',
  'docs/plans/_template.md',
  'docs/adr/0000-template.md',
  'flutter_app/TESTING.md',
];

for (const rel of checkFiles) {
  if (!fs.existsSync(path.join(root, rel))) {
    errors.push(`${rel}: missing required document`);
  }
}

function walkMarkdown(dir) {
  const out = [];
  if (!fs.existsSync(dir)) return out;
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      out.push(...walkMarkdown(full));
    } else if (entry.isFile() && entry.name.endsWith('.md')) {
      out.push(path.relative(root, full).replaceAll('\\', '/'));
    }
  }
  return out;
}

const skillFiles = walkMarkdown(path.join(root, '.agents', 'skills'));
const allFiles = [...new Set([...checkFiles, ...skillFiles])].filter((f) =>
  fs.existsSync(path.join(root, f))
);

// 1. Forbidden stale references (allow explicit deprecation notice lines)
const stalePatterns = [
  { regex: /D:\\Code\\Project\\vibe\\test\\/i, label: 'deprecated path D:\\Code\\Project\\vibe\\test\\' },
  { regex: /xf94666\/test\b/i, label: 'stale repo slug xf94666/test' },
];

for (const rel of allFiles) {
  const abs = path.join(root, rel);
  const content = fs.readFileSync(abs, 'utf8');
  const lines = content.split(/\r?\n/);

  // 2. Skill frontmatter check
  if (rel.startsWith('.agents/skills/') && rel.endsWith('/SKILL.md')) {
    const fm = content.match(/^---\r?\n([\s\S]*?)\r?\n---/);
    if (!fm) {
      errors.push(`${rel}: missing YAML frontmatter`);
    } else {
      if (!/^name:\s*\S+/m.test(fm[1])) errors.push(`${rel}: frontmatter missing name`);
      if (!/^description:\s*\S+/m.test(fm[1])) errors.push(`${rel}: frontmatter missing description`);
    }
  }

  // 3. Stale paths and consecutive duplicate non-empty lines
  let prev = null;
  lines.forEach((line, idx) => {
    const lineNo = idx + 1;
    for (const p of stalePatterns) {
      if (p.regex.test(line) && !/已废弃|已不存在|勿再使用/.test(line)) {
        errors.push(`${rel}:${lineNo}: contains ${p.label}`);
      }
    }
    const trimmed = line.trim();
    if (trimmed.length >= 25 && trimmed === prev && !trimmed.startsWith('|')) {
      warnings.push(`${rel}:${lineNo}: consecutive duplicate line`);
    }
    prev = trimmed.length > 0 ? trimmed : null;
  });

  // 4. Relative markdown links check
  const linkRe = /\[[^\]]+\]\(([^)#]+)(?:#[^)]+)?\)/g;
  for (const m of content.matchAll(linkRe)) {
    const target = m[1].trim();
    if (/^[a-z][a-z0-9+.-]*:/i.test(target) || target.startsWith('#')) continue;
    const resolved = path.resolve(path.dirname(abs), target);
    if (!fs.existsSync(resolved)) {
      errors.push(`${rel}: broken relative link -> ${target}`);
    }
  }
}

console.log(`check-docs: scanned ${allFiles.length} markdown files`);
for (const w of warnings) console.warn(`WARN: ${w}`);
for (const e of errors) console.error(`ERROR: ${e}`);

if (errors.length > 0) {
  console.error(`check-docs: FAILED (${errors.length} errors, ${warnings.length} warnings)`);
  process.exit(1);
}
console.log(`check-docs: PASSED (0 errors, ${warnings.length} warnings)`);
