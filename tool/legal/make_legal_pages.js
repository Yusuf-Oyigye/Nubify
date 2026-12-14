// Makes the public web pages Google Play asks for, from the
// app's own legal texts (lib/screens/menu/legal/
// nubify_legal_content.dart), so the website and the app
// always say the same thing.
//
// Run from the project folder:  node tool/legal/make_legal_pages.js
// Output: public/privacy.html, public/terms.html,
//         public/delete-account.html, public/index.html
const fs = require('fs');
const path = require('path');

const root = path.join(__dirname, '..', '..');
const src = fs.readFileSync(path.join(root, 'lib/screens/menu/legal/nubify_legal_content.dart'), 'utf8');

// Dart single-quoted literals ('…' '…') -> one JS string.
function joinLiterals(text) {
  const parts = text.match(/'(?:[^'\\]|\\.)*'/g) || [];
  return parts.map((p) => JSON.parse('"' + p.slice(1, -1).replace(/\\'/g, "'").replace(/"/g, '\\"') + '"')).join('');
}

function readDoc(name) {
  const start = src.indexOf(`const LegalDocument ${name} = LegalDocument(`);
  if (start < 0) throw new Error(`${name} not found`);
  const next = src.indexOf('const LegalDocument ', start + 10);
  const block = src.slice(start, next < 0 ? src.length : next);
  const title = joinLiterals(block.match(/title:\s*('(?:[^'\\]|\\.)*')/)[1]);
  const intro = joinLiterals(block.match(/intro:\s*([\s\S]*?),\n\s*glance:/)[1]);
  const glanceBlock = block.match(/glance:\s*<String>\[([\s\S]*?)\],/)[1];
  const glance = (glanceBlock.match(/'(?:[^'\\]|\\.)*'/g) || []).map((p) => joinLiterals(p));
  const sections = [];
  const re = /LegalSection\(\s*title:\s*('(?:[^'\\]|\\.)*'),[\s\S]*?body:\s*([\s\S]*?)\n\s*\),/g;
  let m;
  while ((m = re.exec(block))) sections.push({title: joinLiterals(m[1]), body: joinLiterals(m[2])});
  return {title, intro, glance, sections};
}

const esc = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');

function bodyHtml(body) {
  return body.split('\n\n').map((para) => {
    const lines = para.split('\n');
    if (lines.every((l) => l.startsWith('• '))) {
      return '<ul>' + lines.map((l) => `<li>${esc(l.slice(2))}</li>`).join('') + '</ul>';
    }
    return `<p>${esc(para).replace(/\n/g, '<br>')}</p>`;
  }).join('\n');
}

const style = `
  :root { --bg: #f6f9fc; --fg: #0d2238; --muted: #52647a; --sky: #1e88e5; --card: #ffffff; --line: #dbe5ee; }
  @media (prefers-color-scheme: dark) { :root { --bg: #0b1522; --fg: #e6eef7; --muted: #9db0c3; --sky: #4fc3f7; --card: #12202f; --line: #22364a; } }
  * { box-sizing: border-box; }
  body { margin: 0; background: var(--bg); color: var(--fg); font: 16px/1.6 "Segoe UI", Roboto, Arial, sans-serif; }
  main { max-width: 760px; margin: 0 auto; padding: 32px max(18px, env(safe-area-inset-left)) 64px; }
  .brand { color: var(--sky); font-weight: 800; letter-spacing: .12em; text-transform: uppercase; font-size: 13px; }
  h1 { font-size: 32px; line-height: 1.2; margin: 6px 0 12px; }
  h2 { font-size: 20px; margin: 28px 0 6px; }
  .glance { background: var(--card); border: 1px solid var(--line); border-radius: 14px; padding: 12px 18px; }
  a { color: var(--sky); }
  footer { margin-top: 36px; color: var(--muted); font-size: 14px; }
`;

function page(title, inner) {
  return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${title === 'Nubify' ? 'Nubify' : esc(title) + ' · Nubify'}</title>
<style>${style}</style>
</head>
<body>
<main>
<div class="brand">Nubify</div>
${inner}
<footer>Nubify, the campus social app for Nahda University Beni Suef. Contact: yusufoyigye@gmail.com · <a href="privacy.html">Privacy Policy</a> · <a href="terms.html">Terms and Conditions</a> · <a href="delete-account.html">Delete your account</a></footer>
</main>
</body>
</html>
`;
}

function docPage(doc) {
  return page(doc.title, `<h1>${esc(doc.title)}</h1>
<p>${esc(doc.intro)}</p>
<div class="glance"><b>At a glance</b><ul>${doc.glance.map((g) => `<li>${esc(g)}</li>`).join('')}</ul></div>
${doc.sections.map((s) => `<h2>${esc(s.title)}</h2>\n${bodyHtml(s.body)}`).join('\n')}`);
}

const out = path.join(root, 'public');
fs.mkdirSync(out, {recursive: true});
const privacy = readDoc('nubifyPrivacyPolicy');
const terms = readDoc('nubifyTermsAndConditions');
fs.writeFileSync(path.join(out, 'privacy.html'), docPage(privacy));
fs.writeFileSync(path.join(out, 'terms.html'), docPage(terms));
fs.writeFileSync(path.join(out, 'delete-account.html'), page('Delete your Nubify account', `<h1>Delete your Nubify account</h1>
<p>You can delete your Nubify account and its data at any time.</p>
<h2>In the app (fastest)</h2>
<ul><li>Open Nubify and sign in.</li><li>Tap <b>Menu</b>, then <b>Settings</b>.</li><li>Tap <b>Delete Account</b> and confirm.</li></ul>
<h2>Without the app</h2>
<p>Email <b>yusufoyigye@gmail.com</b> from the email address of your Nubify account, with the subject "Delete my Nubify account" and your username. Nubify confirms the deletion by email.</p>
<h2>What is deleted</h2>
<ul><li>Your profile: name, username, pictures, bio and settings.</li><li>Your posts, comments, replies, stories, NUBuzz videos, Marketplace listings and NUBi lectures.</li><li>Your private details (email and phone number) and your sign-in.</li></ul>
<h2>What may remain</h2>
<ul><li>Messages you already sent stay in the other person's conversation.</li><li>Copies in backups are removed within a limited time.</li><li>Reports and safety records are kept as long as needed to keep the community safe and to meet legal obligations.</li></ul>`));
fs.writeFileSync(path.join(out, 'index.html'), page('Nubify', `<h1>Nubify</h1>
<p>The campus social app for the students of Nahda University Beni Suef: posts and stories, chats and groups, live audio rooms, NUBi study help, Egyptian Arabic lessons, the Marketplace, games and more.</p>
<ul><li><a href="privacy.html">Privacy Policy</a></li><li><a href="terms.html">Terms and Conditions</a></li><li><a href="delete-account.html">Delete your account</a></li></ul>`));
console.log(`privacy: ${privacy.sections.length} sections, terms: ${terms.sections.length} sections`);
